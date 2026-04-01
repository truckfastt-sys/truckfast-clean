import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {defineSecret} from "firebase-functions/params";

// Secrets must be created/configured in Firebase (Secret Manager) and attached
// to this function via the `secrets: [...]` option below.
//
// Expected values:
// - PAGSEGURO_BASE_URL: e.g. https://sandbox.api.pagseguro.com
// - PAGSEGURO_TOKEN:    your PagBank/PagSeguro API token
// Note: we intentionally do NOT use an extra secret for the merchant e-mail
// to avoid Secret Manager IAM deployment failures.
const PAGSEGURO_BASE_URL = defineSecret("PAGSEGURO_BASE_URL");
const PAGSEGURO_TOKEN = defineSecret("PAGSEGURO_TOKEN");

// If the buyer email matches the merchant email, PagBank returns:
// "buyer email must not be equals to merchant email"
// Workaround requested: when it matches, replace with a safe test email.
// Keep this value aligned with the PagBank account e-mail for the token you use.
const MERCHANT_EMAIL = "truckfastt@gmail.com";
const FALLBACK_BUYER_EMAIL = "fabio@gmail.com";

type CreatePixRequest = {
  payload: unknown;
  /** Optional override for the endpoint path (defaults to /orders). */
  endpointPath?: string;
};

function extractPagBankErrorMessage(body: unknown): string | null {
  try {
    if (!body || typeof body !== "object") return null;
    const obj = body as any;

    // Common patterns seen in PagBank error payloads.
    if (typeof obj.message === "string" && obj.message.trim()) return obj.message.trim();

    if (Array.isArray(obj.error_messages) && obj.error_messages.length > 0) {
      const first = obj.error_messages[0];
      if (typeof first === "string") return first.trim();
      if (first && typeof first === "object") {
        if (typeof first.description === "string") return first.description.trim();
        if (typeof first.message === "string") return first.message.trim();
      }
    }

    if (Array.isArray(obj.errors) && obj.errors.length > 0) {
      const first = obj.errors[0];
      if (typeof first === "string") return first.trim();
      if (first && typeof first === "object") {
        if (typeof first.description === "string") return first.description.trim();
        if (typeof first.message === "string") return first.message.trim();
      }
    }

    return null;
  } catch {
    return null;
  }
}

function extractFirstPagBankError(body: unknown): {code?: string; description?: string; parameter_name?: string} | null {
  try {
    if (!body || typeof body !== "object") return null;
    const obj = body as any;
    const candidates = [obj?.error_messages, obj?.errors].filter(Array.isArray) as any[];
    for (const arr of candidates) {
      if (!arr?.length) continue;
      const first = arr[0];
      if (first && typeof first === "object") {
        return {
          code: typeof first.code === "string" ? first.code : undefined,
          description: typeof first.description === "string" ? first.description : (typeof first.message === "string" ? first.message : undefined),
          parameter_name: typeof first.parameter_name === "string" ? first.parameter_name : undefined,
        };
      }
      if (typeof first === "string") return {description: first};
    }
    return null;
  } catch {
    return null;
  }
}

function isBuyerEmailEqualsMerchantError(body: unknown): boolean {
  const err = extractFirstPagBankError(body);
  if (!err) return false;
  if (err.code === "40002") return true;
  if ((err.parameter_name ?? "").toLowerCase() === "customer.email") return true;
  const d = (err.description ?? "").toLowerCase();
  return d.includes("buyer") && d.includes("email") && d.includes("merchant");
}

export const createPix = onCall(
  {
    region: "southamerica-east1",
    secrets: [PAGSEGURO_BASE_URL, PAGSEGURO_TOKEN],
    cors: true,
  },
  async (request: CallableRequest<CreatePixRequest>) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Authentication is required.");
    }

    const data = (request.data ?? {}) as Partial<CreatePixRequest>;
    if (!data.payload || typeof data.payload !== "object") {
      throw new HttpsError("invalid-argument", "Missing or invalid 'payload'.");
    }

    const baseUrl = (PAGSEGURO_BASE_URL.value() ?? "").trim();
    const token = (PAGSEGURO_TOKEN.value() ?? "").trim();

    if (!baseUrl) {
      throw new HttpsError("failed-precondition", "Missing secret PAGSEGURO_BASE_URL.");
    }
    if (!token) {
      throw new HttpsError("failed-precondition", "Missing secret PAGSEGURO_TOKEN.");
    }

    // PagBank PIX order creation uses the /orders endpoint.
    // We keep this override to support future endpoints without changing the Flutter payload.
    const endpointPath = (data.endpointPath ?? "/orders").trim() || "/orders";
    const url = new URL(endpointPath.replace(/^\/*/, "/"), baseUrl.replace(/\/+$/, "/"));

    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 20000);

    try {
      // Workaround for PagBank validation:
      // "buyer email must not be equals to merchant email"
      // If the incoming payload has the same customer.email as the merchant email,
      // we override it to a safe value.
      const effectivePayload: any = structuredClone(data.payload);

      // Automatically attach webhook notification URL if the client didn't provide it.
      // This ensures server-side confirmation can happen even if Flutter payload uses an empty list.
      try {
        const projectId = (process.env.GCLOUD_PROJECT ?? "").trim();
        if (projectId) {
          const webhookUrl = `https://southamerica-east1-${projectId}.cloudfunctions.net/pagbank_webhook`;
          const current = effectivePayload?.notification_urls;
          if (!Array.isArray(current) || current.length === 0) {
            effectivePayload.notification_urls = [webhookUrl];
          }
        }
      } catch {
        // ignore
      }
      const buyerEmail = effectivePayload?.customer?.email;
      const normalizeEmail = (v: unknown) => (typeof v === "string" ? v.trim().toLowerCase() : "");
      if (normalizeEmail(buyerEmail) && normalizeEmail(buyerEmail) === normalizeEmail(MERCHANT_EMAIL)) {
        effectivePayload.customer.email = FALLBACK_BUYER_EMAIL;
      }

      const res = await fetch(url.toString(), {
        method: "POST",
        headers: {
          "content-type": "application/json; charset=utf-8",
          authorization: `Bearer ${token}`,
        },
        body: JSON.stringify(effectivePayload),
        signal: controller.signal,
      });

      const contentType = res.headers.get("content-type") ?? "";
      const rawText = await res.text();

      let body: unknown = rawText;
      if (contentType.includes("application/json")) {
        try {
          body = rawText ? JSON.parse(rawText) : null;
        } catch (e) {
          body = {parseError: String(e), rawText};
        }
      }

      if (!res.ok) {
        const pagBankMessage = extractPagBankErrorMessage(body) ?? "";
        const normalized = pagBankMessage.toLowerCase();

        // PagBank validation: buyer email must not be equal to the merchant email.
        // When this happens, returning invalid-argument makes the Flutter side show a user-fixable error.
        if (normalized.includes("buyer") && normalized.includes("email") && normalized.includes("merchant")) {
          throw new HttpsError(
            "invalid-argument",
            "E-mail do comprador (customer.email) não pode ser igual ao e-mail do merchant da conta PagBank. Use um e-mail diferente no cadastro do cliente.",
            {status: res.status, url: url.toString(), response: body}
          );
        }

        // Fallback adicional: alguns payloads retornam code=40002 / parameter_name=customer.email.
        // Nesses casos, tentamos 1 retry forçando FALLBACK_BUYER_EMAIL.
        if (isBuyerEmailEqualsMerchantError(body)) {
          const retryPayload: any = structuredClone(effectivePayload);
          retryPayload.customer = {...(retryPayload.customer ?? {}), email: FALLBACK_BUYER_EMAIL};
          const retryRes = await fetch(url.toString(), {
            method: "POST",
            headers: {
              "content-type": "application/json; charset=utf-8",
              authorization: `Bearer ${token}`,
            },
            body: JSON.stringify(retryPayload),
            signal: controller.signal,
          });

          const retryContentType = retryRes.headers.get("content-type") ?? "";
          const retryRawText = await retryRes.text();
          let retryBody: unknown = retryRawText;
          if (retryContentType.includes("application/json")) {
            try {
              retryBody = retryRawText ? JSON.parse(retryRawText) : null;
            } catch (e) {
              retryBody = {parseError: String(e), rawText: retryRawText};
            }
          }

          if (retryRes.ok) return {ok: true, status: retryRes.status, url: url.toString(), response: retryBody};

          throw new HttpsError(
            "invalid-argument",
            "E-mail do comprador (customer.email) não pode ser igual ao e-mail do merchant da conta PagBank. Use um e-mail diferente no cadastro do cliente.",
            {status: retryRes.status, url: url.toString(), response: retryBody}
          );
        }

        throw new HttpsError(
          "internal",
          `PagBank API request failed (HTTP ${res.status}).`,
          {status: res.status, url: url.toString(), response: body}
        );
      }

      return {ok: true, status: res.status, url: url.toString(), response: body};
    } catch (e: any) {
      if (e?.name === "AbortError") {
        throw new HttpsError("deadline-exceeded", "PagBank API request timed out.");
      }

      if (e instanceof HttpsError) {
        throw e;
      }

      throw new HttpsError("internal", "Unexpected error calling PagBank API.", {
        message: String(e),
      });
    } finally {
      clearTimeout(timeout);
    }
  }
);
