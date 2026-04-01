import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {defineSecret} from "firebase-functions/params";

const PAGSEGURO_BASE_URL = defineSecret("PAGSEGURO_BASE_URL");
const PAGSEGURO_TOKEN = defineSecret("PAGSEGURO_TOKEN");

type CalculateCardFeesRequest = {
  /** Valor em centavos (mesma convenção usada em /orders). */
  value: number;
  max_installments?: number;
  max_installments_no_interest?: number;
  /** Primeiros 6 dígitos do cartão. */
  credit_card_bin: string;
};

export const calculateCardFees = onCall(
  {
    region: "southamerica-east1",
    secrets: [PAGSEGURO_BASE_URL, PAGSEGURO_TOKEN],
    cors: true,
  },
  async (request: CallableRequest<CalculateCardFeesRequest>) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Authentication is required.");

    const data = (request.data ?? {}) as Partial<CalculateCardFeesRequest>;
    const value = typeof data.value === "number" ? data.value : Number(data.value);
    const bin = (data.credit_card_bin ?? "").trim();
    const maxInstallments = typeof data.max_installments === "number" ? data.max_installments : 12;
    const maxNoInterest = typeof data.max_installments_no_interest === "number" ? data.max_installments_no_interest : 3;

    if (!Number.isFinite(value) || value <= 0) throw new HttpsError("invalid-argument", "Invalid 'value'.");
    if (!/^\d{6}$/.test(bin)) throw new HttpsError("invalid-argument", "Invalid 'credit_card_bin' (expected 6 digits).");
    if (!Number.isFinite(maxInstallments) || maxInstallments < 1 || maxInstallments > 24) {
      throw new HttpsError("invalid-argument", "Invalid 'max_installments'.");
    }
    if (!Number.isFinite(maxNoInterest) || maxNoInterest < 0 || maxNoInterest > maxInstallments) {
      throw new HttpsError("invalid-argument", "Invalid 'max_installments_no_interest'.");
    }

    const baseUrl = (PAGSEGURO_BASE_URL.value() ?? "").trim();
    const token = (PAGSEGURO_TOKEN.value() ?? "").trim();
    if (!baseUrl) throw new HttpsError("failed-precondition", "Missing secret PAGSEGURO_BASE_URL.");
    if (!token) throw new HttpsError("failed-precondition", "Missing secret PAGSEGURO_TOKEN.");

    const url = new URL("/charges/fees/calculate", baseUrl.replace(/\/+$/, "/"));
    url.searchParams.set("payment_methods", "CREDIT_CARD");
    url.searchParams.set("value", String(Math.round(value)));
    url.searchParams.set("max_installments", String(Math.round(maxInstallments)));
    url.searchParams.set("max_installments_no_interest", String(Math.round(maxNoInterest)));
    url.searchParams.set("credit_card_bin", bin);

    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 15000);
    try {
      const res = await fetch(url.toString(), {
        method: "GET",
        headers: {
          accept: "application/json",
          authorization: `Bearer ${token}`,
        },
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
        throw new HttpsError("internal", `PagBank calculate fees failed (HTTP ${res.status}).`, {
          status: res.status,
          url: url.toString(),
          response: body,
        });
      }

      return {ok: true, status: res.status, url: url.toString(), response: body};
    } catch (e: any) {
      if (e?.name === "AbortError") throw new HttpsError("deadline-exceeded", "PagBank calculate fees request timed out.");
      if (e instanceof HttpsError) throw e;
      throw new HttpsError("internal", "Unexpected error calling PagBank calculate fees.", {message: String(e)});
    } finally {
      clearTimeout(timeout);
    }
  }
);
