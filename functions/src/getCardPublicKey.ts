import {CallableRequest, HttpsError, onCall} from "firebase-functions/v2/https";
import {defineSecret} from "firebase-functions/params";

const PAGSEGURO_BASE_URL = defineSecret("PAGSEGURO_BASE_URL");
const PAGSEGURO_TOKEN = defineSecret("PAGSEGURO_TOKEN");

export const getCardPublicKey = onCall(
  {
    region: "southamerica-east1",
    secrets: [PAGSEGURO_BASE_URL, PAGSEGURO_TOKEN],
    cors: true,
  },
  async (request: CallableRequest) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Authentication is required.");

    const baseUrl = (PAGSEGURO_BASE_URL.value() ?? "").trim();
    const token = (PAGSEGURO_TOKEN.value() ?? "").trim();
    if (!baseUrl) throw new HttpsError("failed-precondition", "Missing secret PAGSEGURO_BASE_URL.");
    if (!token) throw new HttpsError("failed-precondition", "Missing secret PAGSEGURO_TOKEN.");

    const url = new URL("/public-keys", baseUrl.replace(/\/+$/, "/"));
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 20000);

    try {
      const res = await fetch(url.toString(), {
        method: "POST",
        headers: {
          "content-type": "application/json; charset=utf-8",
          accept: "application/json",
          authorization: `Bearer ${token}`,
        },
        body: JSON.stringify({type: "card"}),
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
        throw new HttpsError("internal", `PagBank public-keys request failed (HTTP ${res.status}).`, {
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
