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

function formatMoneyBRL(v: unknown): string {
  const n = typeof v === 'number' ? v : typeof v === 'string' ? Number(v) : NaN;
  if (!Number.isFinite(n)) return 'R$ 0,00';
  return new Intl.NumberFormat('pt-BR', { style: 'currency', currency: 'BRL' }).format(n);
}

function safeString(v: unknown): string {
  return String(v ?? '').trim();
}

function itemsSummary(raw: unknown): string {
  if (!raw || typeof raw !== 'object') return '';
  const entries = Object.entries(raw as Record<string, unknown>)
    .map(([k, v]) => {
      const id = String(k ?? '').trim();
      if (!id) return null;
      const n = typeof v === 'number' ? v : typeof v === 'string' ? Number(v) : NaN;
      if (!Number.isFinite(n)) return null;
      const qty = Math.floor(n);
      if (qty <= 0) return null;
      return `- ${id}: ${qty}`;
    })
    .filter(Boolean) as string[];
  return entries.length ? entries.join('\n') : '';
}

/**
 * Sends (via ext-firestore-send-email) an automatic confirmation email when an order
 * transitions into a final/paid state.
 *
 * Idempotency:
 * - Uses order.confirmationEmailSentAt / confirmationEmailSent to avoid duplicates.
 *
 * Extension:
 * - Writes to the default outbox collection: `mail`
 * - Payload shape: { to, message: { subject, text } }
 */
export const sendOrderFinalizedEmailOnPaymentConfirmed = onDocumentUpdated(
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

        const alreadySent = Boolean(data.confirmationEmailSent) || Boolean(data.confirmationEmailSentAt);
        if (alreadySent) {
          logger.info('sendOrderFinalizedEmailOnPaymentConfirmed: already sent; skipping', { orderId });
          return;
        }

        const to = safeString(data.userEmail);
        if (!to) {
          // Mark as attempted to avoid infinite retries; store error for visibility.
          txn.set(orderRef, {
            confirmationEmailSent: false,
            confirmationEmailError: 'missing_userEmail',
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          }, { merge: true });
          logger.warn('sendOrderFinalizedEmailOnPaymentConfirmed: missing userEmail', { orderId });
          return;
        }

        const orderNumber = safeString(data.orderNumber);
        const title = safeString(data.orderTitle) || 'Sua compra';
        const qty = typeof data.quantity === 'number' ? Math.floor(data.quantity) : Number.isFinite(Number(data.quantity)) ? Math.floor(Number(data.quantity)) : null;
        const total = formatMoneyBRL(data.total);
        const paymentLabel = safeString(data.paymentLabel) || safeString(data.paymentType) || safeString(data.paymentProvider);
        const shippingStatus = safeString(data.shippingStatus);
        const trackingCode = safeString(data.trackingCode);

        const endereco = safeString(data.endereco);
        const numero = safeString(data.numero);
        const complemento = safeString(data.complemento);
        const bairro = safeString(data.bairro);
        const cidade = safeString(data.cidade);
        const estado = safeString(data.estado);
        const cep = safeString(data.cep);

        const itemsText = itemsSummary(data.items);
        const addressLines = [
          [endereco, numero].filter(Boolean).join(', '),
          complemento,
          [bairro, cidade].filter(Boolean).join(' - '),
          [estado, cep].filter(Boolean).join(' - '),
        ].filter((s) => String(s ?? '').trim().length > 0);

        const subject = orderNumber ? `Compra finalizada com sucesso (#${orderNumber})` : 'Compra finalizada com sucesso';

        const textLines: string[] = [
          'Olá!',
          '',
          'Sua compra foi finalizada com sucesso.',
          '',
          'Resumo do pedido:',
          orderNumber ? `- Número: ${orderNumber}` : null,
          `- Título: ${title}`,
          qty != null ? `- Quantidade: ${qty}` : null,
          `- Total: ${total}`,
          paymentLabel ? `- Pagamento: ${paymentLabel}` : null,
          '',
          itemsText ? 'Itens:' : null,
          itemsText || null,
          '',
          addressLines.length ? 'Endereço de entrega:' : null,
          ...(addressLines.length ? addressLines : []),
          '',
          shippingStatus ? `Status do envio: ${shippingStatus}` : null,
          trackingCode ? `Código de rastreio: ${trackingCode}` : null,
          '',
          'Se precisar de ajuda, responda este e-mail ou fale conosco pelo app.',
          '',
          'Obrigado!',
        ].filter((v) => v !== null && String(v).trim().length > 0) as string[];

        const mailRef = db.collection('mail').doc();
        txn.set(mailRef, {
          to,
          message: {
            subject,
            text: textLines.join('\n'),
          },
          // Metadata for debugging
          orderId,
          type: 'order_payment_confirmed',
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });

        txn.set(orderRef, {
          confirmationEmailSent: true,
          confirmationEmailSentAt: admin.firestore.FieldValue.serverTimestamp(),
          confirmationEmailOutboxId: mailRef.id,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });

        logger.info('sendOrderFinalizedEmailOnPaymentConfirmed: enqueued', { orderId, to, mailId: mailRef.id });
      });
    } catch (e) {
      logger.error('sendOrderFinalizedEmailOnPaymentConfirmed: failed', { orderId, error: String(e) });
      try {
        await orderRef.set({
          confirmationEmailError: String(e),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
      } catch (inner) {
        logger.error('sendOrderFinalizedEmailOnPaymentConfirmed: failed to write error back', { orderId, error: String(inner) });
      }
    }
  }
);
