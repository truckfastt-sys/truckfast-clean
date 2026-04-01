import { onDocumentUpdated } from 'firebase-functions/v2/firestore';
import * as logger from 'firebase-functions/logger';
import * as admin from 'firebase-admin';

if (!admin.apps.length) admin.initializeApp();

function normalizeStatus(v: unknown): string {
  return String(v ?? '').trim().toLowerCase();
}

function isFinalPaymentStatus(status: string): boolean {
  if (!status) return false;
  return status === 'confirmed' || status === 'paid' || status === 'approved' || status === 'completed';
}

function parseItems(raw: unknown): Record<string, number> {
  const out: Record<string, number> = {};
  if (!raw || typeof raw !== 'object') return out;
  for (const [k, v] of Object.entries(raw as Record<string, unknown>)) {
    const key = String(k ?? '').trim();
    if (!key) continue;
    const n = typeof v === 'number' ? v : typeof v === 'string' ? Number(v) : NaN;
    if (!Number.isFinite(n)) continue;
    const qty = Math.floor(n);
    if (qty <= 0) continue;
    out[key] = qty;
  }
  return out;
}

/**
 * Debits inventory exactly once when an order transitions into a final/paid state.
 *
 * Idempotency:
 * - Uses order.inventoryDebitedAt (timestamp) and/or inventoryDebited=true to avoid double debit.
 *
 * Collections:
 * - orders/{orderId}
 * - parts/{partId} with optional numeric field `stock` (null/absent = unlimited)
 */
export const debitInventoryOnPaymentConfirmed = onDocumentUpdated(
  {
    document: 'orders/{orderId}',
    region: 'southamerica-east1',
  },
  async (event) => {
    const before = event.data?.before.data() as Record<string, unknown> | undefined;
    const after = event.data?.after.data() as Record<string, unknown> | undefined;
    const orderId = event.params.orderId;
    if (!after) return;

    const beforeStatus = isFinalPaymentStatus(normalizeStatus(before?.paymentStatus));
    const afterStatusRaw = normalizeStatus(after.paymentStatus);
    const afterStatus = isFinalPaymentStatus(afterStatusRaw);

    // Only act on transition -> final.
    if (beforeStatus || !afterStatus) return;

    const db = admin.firestore();
    const orderRef = db.collection('orders').doc(orderId);

    try {
      await db.runTransaction(async (txn) => {
        const fresh = await txn.get(orderRef);
        const data = (fresh.data() ?? {}) as Record<string, unknown>;

        const alreadyDebited = Boolean(data.inventoryDebited) || Boolean(data.inventoryDebitedAt);
        if (alreadyDebited) {
          logger.info('debitInventoryOnPaymentConfirmed: already debited; skipping', { orderId });
          return;
        }

        const items = parseItems(data.items);
        const partIds = Object.keys(items);
        if (!partIds.length) {
          // Nothing to debit; mark as debited to avoid reprocessing.
          txn.set(orderRef, {
            inventoryDebited: true,
            inventoryDebitedAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          }, { merge: true });
          logger.warn('debitInventoryOnPaymentConfirmed: order has no items; marked debited', { orderId });
          return;
        }

        // Read all parts first.
        const partRefs = partIds.map((id) => db.collection('parts').doc(id));
        const partSnaps = await Promise.all(partRefs.map((r) => txn.get(r)));

        // Validate.
        for (let i = 0; i < partSnaps.length; i++) {
          const snap = partSnaps[i];
          const partId = partIds[i];
          const qty = items[partId] ?? 0;
          const p = (snap.data() ?? {}) as Record<string, unknown>;
          const stockVal = p.stock;
          if (stockVal === null || stockVal === undefined) continue; // unlimited
          const stock = typeof stockVal === 'number' ? stockVal : typeof stockVal === 'string' ? Number(stockVal) : NaN;
          if (!Number.isFinite(stock)) continue;
          if (Math.floor(stock) < qty) {
            throw new Error(`insufficient_stock:${partId}:${stock}->${qty}`);
          }
        }

        // Apply updates.
        for (let i = 0; i < partSnaps.length; i++) {
          const snap = partSnaps[i];
          const partId = partIds[i];
          const qty = items[partId] ?? 0;
          const p = (snap.data() ?? {}) as Record<string, unknown>;
          const stockVal = p.stock;
          if (stockVal === null || stockVal === undefined) continue; // unlimited
          const stock = typeof stockVal === 'number' ? stockVal : typeof stockVal === 'string' ? Number(stockVal) : NaN;
          if (!Number.isFinite(stock)) continue;
          const newStock = Math.max(0, Math.floor(stock) - qty);
          txn.set(snap.ref, { stock: newStock, updatedAt: admin.firestore.FieldValue.serverTimestamp() }, { merge: true });
        }

        txn.set(orderRef, {
          inventoryDebited: true,
          inventoryDebitedAt: admin.firestore.FieldValue.serverTimestamp(),
          inventoryDebitedBy: 'debitInventoryOnPaymentConfirmed',
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });

        logger.info('debitInventoryOnPaymentConfirmed: debited', { orderId, itemsCount: partIds.length });
      });
    } catch (e) {
      logger.error('debitInventoryOnPaymentConfirmed: failed', { orderId, error: String(e) });
      try {
        await orderRef.set({
          inventoryDebitError: String(e),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
      } catch (inner) {
        logger.error('debitInventoryOnPaymentConfirmed: failed to write error back', { orderId, error: String(inner) });
      }
    }
  }
);
