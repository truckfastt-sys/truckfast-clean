import { onCall } from 'firebase-functions/v2/https';
import { admin, db } from './admin';

// Region/maxInstances are centralized via setGlobalOptions in src/index.ts.

function formatDDMMYYYY(d: Date): string {
  const dd = String(d.getDate()).padStart(2, '0');
  const mm = String(d.getMonth() + 1).padStart(2, '0');
  const yyyy = String(d.getFullYear());
  return `${dd}${mm}${yyyy}`;
}

function formatYYYYMMDD(d: Date): string {
  const dd = String(d.getDate()).padStart(2, '0');
  const mm = String(d.getMonth() + 1).padStart(2, '0');
  const yyyy = String(d.getFullYear());
  return `${yyyy}${mm}${dd}`;
}

/**
 * Callable: returns the next order number in the format DDMMYYYY-0001 (daily global sequence).
 *
 * Firestore doc used as counter:
 *   counters/orders_YYYYMMDD  { last: number, updatedAt: serverTimestamp }
 */
export const nextOrderNumberV2 = onCall(async (request) => {
  // We intentionally use server time to avoid client clock drift.
  const now = new Date();
  const ddMMyyyy = formatDDMMYYYY(now);
  const yyyymmdd = formatYYYYMMDD(now);

  const counterId = `orders_${yyyymmdd}`;
  const ref = db.collection('counters').doc(counterId);

  const nextSeq = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const last = snap.exists ? Number((snap.data() as any)?.last ?? 0) : 0;
    const next = (Number.isFinite(last) ? last : 0) + 1;
    tx.set(ref, { last: next, updatedAt: admin.firestore.FieldValue.serverTimestamp() }, { merge: true });
    return next;
  });

  const seqStr = String(nextSeq).padStart(4, '0');
  const orderNumber = `${ddMMyyyy}-${seqStr}`;
  return { orderNumber, date: ddMMyyyy, sequence: nextSeq };
});
