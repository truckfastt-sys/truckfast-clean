import { onSchedule } from "firebase-functions/v2/scheduler";
import * as admin from "firebase-admin";

if (!admin.apps.length) admin.initializeApp();

type AuctionDoc = {
  title?: string;
  currentBid?: number;
  endTime?: admin.firestore.Timestamp;
  imageUrl?: string;
  lastBidderId?: string;
  partId?: string;
  winnerHandled?: boolean;
};

export const processEndedAuctions = onSchedule(
  {
    schedule: "every 2 minutes",
    timeZone: "America/Sao_Paulo",
    region: "southamerica-east1",
    // Keep costs down; this function is lightweight.
    memory: "256MiB",
    timeoutSeconds: 60,
  },
  async () => {
    const db = admin.firestore();
    const now = admin.firestore.Timestamp.now();

    // Query a small window of ended auctions.
    // We avoid requiring extra fields/indexes by filtering winnerHandled in-memory.
    const snap = await db
      .collection("auctions")
      .where("endTime", "<=", now)
      .orderBy("endTime", "desc")
      .limit(50)
      .get();

    if (snap.empty) return;

    for (const doc of snap.docs) {
      const a = doc.data() as AuctionDoc;
      if (a.winnerHandled === true) continue;

      const auctionId = doc.id;
      const winnerId = (a.lastBidderId ?? "").trim();

      // If there's no winner (no bids), just mark as handled to avoid reprocessing.
      if (!winnerId) {
        await doc.ref.set({ winnerHandled: true, winnerHandledAt: now }, { merge: true });
        continue;
      }

      const title = (a.title ?? "Leilão").trim();
      const total = typeof a.currentBid === "number" ? a.currentBid : 0;
      const imageUrl = (a.imageUrl ?? "").trim();
      const partId = (a.partId ?? "").trim();

      const orderId = `auction_${auctionId}_${winnerId}`;
      const orderRef = db.collection("orders").doc(orderId);
      const notifId = `auction_win_${auctionId}_${winnerId}`;
      const notifRef = db.collection("notifications").doc(notifId);
      const mailId = `auction_win_${auctionId}_${winnerId}`;
      const mailRef = db.collection("mail").doc(mailId);

      // Critical section:
      // - Ensure we only mark an auction as handled once
      // - Ensure the winner order exists
      // NOTE: Firestore transactions require ALL reads before ANY writes.
      // Also: keep non-critical side effects (notifications/logs/mail) OUTSIDE the transaction.
      let shouldCreateWinnerNotification = false;
      let winnerEmail = "";
      await db.runTransaction(async (tx) => {
        // --- READS (all first) ---
        const auctionSnap = await tx.get(doc.ref);
        const auctionData = (auctionSnap.data() as AuctionDoc | undefined) ?? {};
        if ((auctionData.winnerHandled ?? false) === true) return;

        const orderSnap = await tx.get(orderRef);
        // Best-effort: read user email from users/{uid} (read-only, still cheap).
        const userSnap = await tx.get(db.collection("users").doc(winnerId));
        winnerEmail = (userSnap.data()?.email ?? "").toString().trim();

        // --- WRITES (only after all reads) ---
        if (!orderSnap.exists) {
          tx.set(orderRef, {
            userId: winnerId,
            userEmail: winnerEmail,
            orderTitle: `Leilão: ${title}`,
            imageUrl: imageUrl || null,
            auctionId,
            quantity: 1,
            total,
            createdAt: now,
            paymentType: "pix",
            paymentLabel: "Pix",
            paymentProvider: "pending",
            paymentProviderRef: `auction:${auctionId}`,
            paymentStatus: "awaiting_pix",
            // Required-by-UI fields (kept empty until user finalizes in Pix screen)
            nomeRazao: "",
            cpfCnpj: "",
            telefone: "",
            cep: "",
            endereco: "",
            numero: "",
            bairro: "",
            cidade: "",
            estado: "",
            shippingStatus: "aguardando_envio",
            shippingPaid: false,
            ...(partId ? { partId } : {}),
          });
        }

        tx.set(doc.ref, { winnerHandled: true, winnerHandledAt: now, winnerId, winnerOrderId: orderId }, { merge: true });

        // Communicate to outer scope that we should do best-effort side effects.
        // This is safe because we only set a local variable after writes are scheduled.
        shouldCreateWinnerNotification = true;
      });

      // Non-critical side effects (OUTSIDE transaction): create the bell-feed notification.
      if (shouldCreateWinnerNotification) {
        try {
          await notifRef.create({
            type: "auction",
            kind: "auction_won",
            audience: "user",
            userId: winnerId,
            title: "Você venceu o leilão! 🏁",
            body: `Parabéns! Você venceu \"${title}\". Toque para pagar via Pix.`,
            auctionId,
            orderId,
            route: "/pix-pay",
            payTitle: `Leilão: ${title}`,
            total,
            ...(imageUrl ? { imageUrl } : {}),
            createdAt: now,
          });
        } catch (e: any) {
          // Ignore duplicates / already exists.
          const code = String(e?.code ?? "");
          const msg = String(e?.message ?? e);
          if (code !== "already-exists" && code !== "6" && !msg.includes("ALREADY_EXISTS")) {
            // eslint-disable-next-line no-console
            console.warn("processEndedAuctions: failed to create notification", msg);
          }
        }

        // Non-critical side effect (OUTSIDE transaction): enqueue a confirmation email.
        // We keep this outside the transaction to avoid Firestore transaction read/write ordering issues.
        // This is best-effort; the transaction already ensured idempotent order + winnerHandled.
        if (winnerEmail) {
          try {
            await mailRef.create({
              to: [winnerEmail],
              message: {
                subject: "Você venceu o leilão — conclua o pagamento",
                text:
                  `Olá!\n\n` +
                  `Parabéns — você venceu o leilão "${title}".\n` +
                  `Valor do lance vencedor: R$ ${total.toFixed(2).replace(".", ",")}\n\n` +
                  `Próximo passo: abra o app e finalize o pagamento via Pix na tela do pedido.\n\n` +
                  `Pedido: ${orderId}\n` +
                  `Leilão: ${auctionId}\n\n` +
                  `Se você já pagou, pode ignorar este e-mail.`,
              },
              createdAt: now,
            });
          } catch (e: any) {
            const code = String(e?.code ?? "");
            const msg = String(e?.message ?? e);
            if (code !== "already-exists" && code !== "6" && !msg.includes("ALREADY_EXISTS")) {
              // eslint-disable-next-line no-console
              console.warn("processEndedAuctions: failed to enqueue mail", msg);
            }
          }
        }
      }
    }
  }
);
