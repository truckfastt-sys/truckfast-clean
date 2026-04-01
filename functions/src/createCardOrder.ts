import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {defineSecret} from "firebase-functions/params";

const PAGSEGURO_BASE_URL = defineSecret("PAGSEGURO_BASE_URL");
const PAGSEGURO_TOKEN = defineSecret("PAGSEGURO_TOKEN");
// Opcional: usado para evitar erro do PagBank quando buyer.email == merchant.email.

const FALLBACK_BUYER_EMAIL = "fabio@gmail.com";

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

type CreateCardOrderRequest = {
  payload: unknown;
};

export const createCardOrder = onCall(
  {
    region: "southamerica-east1",
    secrets: [PAGSEGURO_BASE_URL, PAGSEGURO_TOKEN],
    cors: true,
  },
  async (request: CallableRequest<CreateCardOrderRequest>) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Authentication is required.");
    const data = (request.data ?? {}) as Partial<CreateCardOrderRequest>;
    if (!data.payload || typeof data.payload !== "object") {
      throw new HttpsError("invalid-argument", "Missing or invalid 'payload'.");
    }

    const baseUrl = (PAGSEGURO_BASE_URL.value() ?? "").trim();
    const token = (PAGSEGURO_TOKEN.value() ?? "").trim();
    if (!baseUrl) throw new HttpsError("failed-precondition", "Missing secret PAGSEGURO_BASE_URL.");
    if (!token) throw new HttpsError("failed-precondition", "Missing secret PAGSEGURO_TOKEN.");

    // Normaliza payload e aplica ajuste de e-mail quando necessário.
    // Importante: PagBank pode retornar 40002 se buyer email == merchant email.
    const merchantEmail = ("truckfastt@gmail.com").trim().toLowerCase();
    const originalPayload = data.payload as Record<string, any>;
    const normalizeEmail = (v: unknown) => (typeof v === "string" ? v.trim().toLowerCase() : "");

    const buildEffectivePayload = (fallbackIfNeeded: boolean) => {
      const effective: any = structuredClone(originalPayload);

      // Automatically attach webhook notification URL if the client didn't provide it.
      try {
        const projectId = (process.env.GCLOUD_PROJECT ?? "").trim();
        if (projectId) {
          const webhookUrl = `https://southamerica-east1-${projectId}.cloudfunctions.net/pagbank_webhook`;
          const current = effective?.notification_urls;
          if (!Array.isArray(current) || current.length === 0) {
            effective.notification_urls = [webhookUrl];
          }
        }
      } catch {
        // ignore
      }

      const customerEmail = normalizeEmail(effective?.customer?.email);
      if (fallbackIfNeeded) {
        effective.customer = {...(effective.customer ?? {}), email: FALLBACK_BUYER_EMAIL};
      } else if (merchantEmail && customerEmail && customerEmail === normalizeEmail(merchantEmail)) {
        effective.customer = {...(effective.customer ?? {}), email: FALLBACK_BUYER_EMAIL};
      }
      return effective;
    };

    const url = new URL("/orders", baseUrl.replace(/\/+$/, "/"));
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 20000);

    try {
      const doRequest = async (fallbackEmail: boolean) => {
        const res = await fetch(url.toString(), {
          method: "POST",
          headers: {
            "content-type": "application/json; charset=utf-8",
            authorization: `Bearer ${token}`,
          },
          body: JSON.stringify(buildEffectivePayload(fallbackEmail)),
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
        return {res, body};
      };

      // 1) Tenta com o payload "normal" (aplica fallback apenas se merchant secret estiver configurado e bater)
      // 2) Se vier o erro 40002 (ou equivalente), tenta 1 retry forçando FALLBACK_BUYER_EMAIL.
      let {res, body} = await doRequest(false);
      if (!res.ok && isBuyerEmailEqualsMerchantError(body)) {
        ({res, body} = await doRequest(true));
      }

      if (!res.ok) {
        if (isBuyerEmailEqualsMerchantError(body)) {
          throw new HttpsError(
            "invalid-argument",
            "E-mail do comprador (customer.email) não pode ser igual ao e-mail do merchant da conta PagBank. Use um e-mail diferente no cadastro do cliente.",
            {status: res.status, url: url.toString(), response: body}
          );
        }

        throw new HttpsError("internal", `PagBank API request failed (HTTP ${res.status}).`, {
          status: res.status,
          url: url.toString(),
          response: body,
        });
      }

      return {ok: true, status: res.status, url: url.toString(), response: body};
    } catch (e: any) {
      if (e?.name === "AbortError") throw new HttpsError("deadline-exceeded", "PagBank API request timed out.");
      if (e instanceof HttpsError) throw e;
      throw new HttpsError("internal", "Unexpected error calling PagBank API.", {message: String(e)});
    } finally {
      clearTimeout(timeout);
    }
  }
);
