import { onRequest } from "firebase-functions/v2/https";
import { defineSecret } from "firebase-functions/params";
import * as logger from "firebase-functions/logger";
import * as admin from "firebase-admin";

if (!admin.apps.length) admin.initializeApp();

const PAGSEGURO_BASE_URL = defineSecret("PAGSEGURO_BASE_URL");
const PAGSEGURO_TOKEN = defineSecret("PAGSEGURO_TOKEN");

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, GET, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Authorization",
  "Access-Control-Max-Age": "86400",
};

function safeStr(v: unknown) {
  return String(v ?? "").trim();
}

function normalizeStatusToPaymentStatus(input: unknown): string | null {
  const s = safeStr(input).toLowerCase();
  if (!s) return null;
  // Common “paid” markers.
  if (["paid", "pago", "confirmed", "approved", "completed", "success", "succeeded"].includes(s)) return "confirmed";
  if (s.includes("paid") || s.includes("pago") || s.includes("confirm") || s.includes("approv") || s.includes("complet")) return "confirmed";
  if (s.includes("cancel") || s.includes("canceled") || s.includes("cancelled")) return "cancelled";
  if (s.includes("pend") || s.includes("await") || s.includes("waiting")) return "pending";
  return s;
}

function extractReferenceId(payload: any): string {
  // We expect reference_id (as we set it in PixPaymentPage).
  const direct = safeStr(payload?.reference_id || payload?.referenceId || payload?.reference);
  if (direct) return direct;

  // Some webhooks nest data.
  const nested = payload?.data ?? payload?.notification ?? payload?.order ?? payload?.charge;
  const nestedRef = safeStr(nested?.reference_id || nested?.referenceId || nested?.reference);
  if (nestedRef) return nestedRef;

  // Last resort: scan object for a key exactly named reference_id.
  try {
    if (payload && typeof payload === "object") {
      for (const [k, v] of Object.entries(payload)) {
        if (k === "reference_id" && typeof v === "string") return v.trim();
      }
    }
  } catch {
    // ignore
  }
  return "";
}

function extractOrderOrChargeId(payload: any): string {
  // Common patterns: id, order_id, charge_id.
  const direct = safeStr(payload?.id || payload?.order_id || payload?.orderId || payload?.charge_id || payload?.chargeId);
  if (direct) return direct;
  const nested = payload?.data ?? payload?.notification ?? payload?.order ?? payload?.charge;
  return safeStr(nested?.id || nested?.order_id || nested?.orderId || nested?.charge_id || nested?.chargeId);
}

async function fetchPagBankOrderById(orderOrChargeId: string): Promise<any | null> {
  const baseUrl = (PAGSEGURO_BASE_URL.value() ?? "").trim();
  const token = (PAGSEGURO_TOKEN.value() ?? "").trim();
  if (!baseUrl || !token) {
    logger.warn("pagbank_webhook: missing secrets; skipping PagBank fetch", { hasBaseUrl: !!baseUrl, hasToken: !!token });
    return null;
  }

  // We don't know if the id belongs to an order or a charge. Try both.
  const tryPaths = [`/orders/${encodeURIComponent(orderOrChargeId)}`, `/charges/${encodeURIComponent(orderOrChargeId)}`];
  for (const p of tryPaths) {
    const url = new URL(p.replace(/^\/*/, "/"), baseUrl.replace(/\/+$/, "/"));
    try {
      const res = await fetch(url.toString(), {
        method: "GET",
        headers: { authorization: `Bearer ${token}` },
      });
      const ct = res.headers.get("content-type") ?? "";
      const raw = await res.text();
      let body: unknown = raw;
      if (ct.includes("application/json")) {
        try {
          body = raw ? JSON.parse(raw) : null;
        } catch (e) {
          body = { parseError: String(e), rawText: raw };
        }
      }
      if (res.ok) return body;
      logger.warn("pagbank_webhook: PagBank GET failed", { path: p, status: res.status, body });
    } catch (e) {
      logger.warn("pagbank_webhook: PagBank GET threw", { path: p, error: String(e) });
    }
  }
  return null;
}

async function updateOrderByReferenceId(referenceId: string, paymentStatus: string, raw: any) {
  const db = admin.firestore();

  // We index by paymentProviderRef written by Flutter.
  const snap = await db
    .collection("orders")
    .where("paymentProvider", "==", "pagbank")
    .where("paymentProviderRef", "==", referenceId)
    .limit(2)
    .get();

  if (snap.empty) {
    logger.warn("pagbank_webhook: no order found for referenceId", { referenceId, paymentStatus });
    return { updated: false, reason: "order_not_found" };
  }

  // If multiple matches (shouldn't happen), update all safely.
  const batch = db.batch();
  for (const doc of snap.docs) {
    batch.set(
      doc.ref,
      {
        paymentStatus,
        paymentProviderRaw: raw,
        paymentConfirmedAt: paymentStatus === "confirmed" ? admin.firestore.FieldValue.serverTimestamp() : admin.firestore.FieldValue.delete(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      },
      { merge: true }
    );
  }
  await batch.commit();
  logger.info("pagbank_webhook: updated orders", { referenceId, paymentStatus, count: snap.size });
  return { updated: true, count: snap.size };
}

/**
 * HTTP Webhook endpoint for PagBank notifications.
 *
 * This function is intentionally permissive in parsing because PagBank can
 * send slightly different schemas depending on product/endpoint.
 *
 * Goal:
 * - Receive webhook
 * - Resolve reference_id (generated in Flutter)
 * - Update Firestore order.paymentStatus accordingly
 */
export const pagbank_webhook = onRequest(
  {
    region: "southamerica-east1",
    secrets: [PAGSEGURO_BASE_URL, PAGSEGURO_TOKEN],
    cors: false,
  },
  async (req, res) => {
    if (req.method === "OPTIONS") {
      res.set(corsHeaders);
      res.status(204).send("");
      return;
    }

    res.set(corsHeaders);

    try {
      const rawPayload: any = (req.body && typeof req.body === "object") ? req.body : {};
      const referenceIdFromWebhook = extractReferenceId(rawPayload) || safeStr(req.query.reference_id) || safeStr(req.query.referenceId);
      const statusFromWebhook = normalizeStatusToPaymentStatus(rawPayload?.status || rawPayload?.payment_status || rawPayload?.paymentStatus);

      // Some providers send only an "id" and you must fetch to resolve details.
      const orderOrChargeId = extractOrderOrChargeId(rawPayload) || safeStr(req.query.id) || safeStr(req.query.order_id);

      logger.info("pagbank_webhook: received", {
        method: req.method,
        referenceIdFromWebhook: referenceIdFromWebhook || undefined,
        statusFromWebhook: statusFromWebhook || undefined,
        orderOrChargeId: orderOrChargeId || undefined,
      });

      let effective = rawPayload;
      let referenceId = referenceIdFromWebhook;
      let paymentStatus = statusFromWebhook;

      if ((!referenceId || !paymentStatus) && orderOrChargeId) {
        const fetched = await fetchPagBankOrderById(orderOrChargeId);
        if (fetched) {
          effective = { webhook: rawPayload, fetched };
          referenceId = referenceId || extractReferenceId(fetched);

          // Try to infer status from different shapes.
          const guess =
            normalizeStatusToPaymentStatus((fetched as any)?.status) ||
            normalizeStatusToPaymentStatus((fetched as any)?.payment_status) ||
            normalizeStatusToPaymentStatus((fetched as any)?.charges?.[0]?.status) ||
            normalizeStatusToPaymentStatus((fetched as any)?.charges?.[0]?.payment_response?.status);

          paymentStatus = paymentStatus || guess;
        }
      }

      if (!referenceId) {
        res.status(200).json({ ok: true, updated: false, reason: "missing_reference_id" });
        return;
      }

      if (!paymentStatus) {
        // If we don't know status, keep an audit entry but don't break.
        await updateOrderByReferenceId(referenceId, "pending", effective);
        res.status(200).json({ ok: true, updated: true, paymentStatus: "pending", referenceId });
        return;
      }

      const result = await updateOrderByReferenceId(referenceId, paymentStatus, effective);
      res.status(200).json({ ok: true, ...result, paymentStatus, referenceId });
    } catch (e) {
      logger.error("pagbank_webhook: error", e as Error);
      res.status(200).json({ ok: true, updated: false, reason: "internal_error" });
    }
  }
);
