import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { admin, db } from './admin';

type Fields = Record<string, unknown>;

async function isAdminCaller(uid: string, email: string | undefined): Promise<boolean> {
  const normalizedEmail = (email ?? '').trim().toLowerCase();
  if (normalizedEmail === 'truckfastt@gmail.com') return true;
  try {
    const snap = await db.collection('users').doc(uid).get();
    const data = snap.data() as Record<string, unknown> | undefined;
    return Boolean(data?.isAdmin);
  } catch {
    return false;
  }
}

function pickAllowedFields(raw: Fields): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(raw)) {
    switch (k) {
      case 'shippingStatus':
      case 'trackingCode':
      case 'shippingPaymentType':
      case 'shippingPaymentRef':
      case 'shippingPaid':
      case 'paymentStatus':
      case 'paymentApprovedBy':
        out[k] = v;
        break;
      case 'shippingCost':
        if (typeof v === 'number' && Number.isFinite(v)) out[k] = v;
        break;
      case 'shippingChargeCreatedAt':
        if (v === 'now') out[k] = admin.firestore.FieldValue.serverTimestamp();
        break;
      case 'paymentApprovedAt':
        if (v === 'now') out[k] = admin.firestore.FieldValue.serverTimestamp();
        break;
      default:
        break;
    }
  }
  // Always touch updatedAt for auditability.
  if (Object.keys(out).length) out.updatedAt = admin.firestore.FieldValue.serverTimestamp();
  return out;
}

export const adminUpdateOrder = onCall(async (req) => {
  const auth = req.auth;
  if (!auth) throw new HttpsError('unauthenticated', 'Authentication required.');
  const uid = auth.uid;
  const email = auth.token.email as string | undefined;
  const ok = await isAdminCaller(uid, email);
  if (!ok) throw new HttpsError('permission-denied', 'Admin privileges required.');

  const orderId = String((req.data?.orderId ?? '') as any).trim();
  const fieldsRaw = (req.data?.fields ?? {}) as Fields;
  if (!orderId) throw new HttpsError('invalid-argument', 'Missing orderId.');

  const fields = pickAllowedFields(fieldsRaw);
  if (!Object.keys(fields).length) return { ok: true, updated: false };

  await db.collection('orders').doc(orderId).set(fields, { merge: true });
  return { ok: true, updated: true };
});
