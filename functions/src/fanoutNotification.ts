import { onDocumentWritten } from "firebase-functions/v2/firestore";
import * as admin from "firebase-admin";

// Initialize Admin SDK once.
try {
  admin.app();
} catch (_) {
  admin.initializeApp();
}

type NotificationAudience = "user" | "global" | "admin" | string;

function asString(v: unknown): string {
  if (v === null || v === undefined) return "";
  return String(v);
}

function pickRoute(data: Record<string, any>): string {
  const route = asString(data.route).trim();
  if (route) return route.startsWith("/") ? route : `/${route}`;
  return "/notifications";
}

function toStringData(data: Record<string, any>): Record<string, string> {
  const out: Record<string, string> = {};
  for (const [k, v] of Object.entries(data)) {
    if (v === undefined || v === null) continue;
    if (typeof v === "string") out[k] = v;
    else if (typeof v === "number" || typeof v === "boolean") out[k] = String(v);
    else out[k] = JSON.stringify(v);
  }
  return out;
}

async function getAndMaybeIncrementBadgeCount(params: { uid: string; increment: boolean }): Promise<number> {
  const { uid, increment } = params;
  const db = admin.firestore();
  const userRef = db.collection("users").doc(uid);
  if (!increment) {
    const s = await userRef.get();
    const current = (s.data()?.badgeCount as number | undefined) ?? 0;
    return Math.max(0, Math.min(9999, Math.trunc(current)));
  }

  // Use transaction so the pushed badge is consistent with what's stored.
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(userRef);
    const prev = (snap.data()?.badgeCount as number | undefined) ?? 0;
    const next = Math.max(0, Math.min(9999, Math.trunc(prev) + 1));
    tx.set(userRef, {
      badgeCount: next,
      badgeUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    return next;
  });
}

/**
 * Firestore -> FCM fanout for app notifications.
 *
 * Goal:
 * - Ensure iOS receives push notifications reliably.
 * - Keep app icon badge (bolinha) consistent via users/{uid}.badgeCount.
 *
 * Behavior:
 * - On notification CREATE (audience=user): increments users/{uid}.badgeCount and sends push.
 * - On notification UPDATE (e.g., title/body changed): sends push IF not sent yet.
 * - On global: sends to topic 'announcements' (no per-user badge).
 */
export const fanout_notification = onDocumentWritten(
  {
    region: "southamerica-east1",
    document: "notifications/{notificationId}",
  },
  async (event) => {
    const after = event.data?.after;
    if (!after?.exists) return;

    const before = event.data?.before;
    const isCreate = !(before?.exists ?? false);
    const notificationId = asString(event.params.notificationId);

    const data = (after.data() ?? {}) as Record<string, any>;
    const audience: NotificationAudience = asString(data.audience || "global").trim() || "global";
    const title = asString(data.title || "Nova notificação").trim() || "Nova notificação";
    const body = asString(data.body || "").trim();
    const route = pickRoute(data);

    // Idempotency guard: we set pushSentAt when we successfully send.
    // If the doc is updated later for unrelated reasons, we don't resend.
    if (data.pushSentAt) return;

    // Only send pushes for notifications that have at least a title.
    if (!title) return;

    const db = admin.firestore();
    const notifRef = db.collection("notifications").doc(notificationId);

    try {
      if (audience === "user") {
        const uid = asString(data.userId).trim();
        if (!uid) return;

        const badgeCount = await getAndMaybeIncrementBadgeCount({ uid, increment: isCreate });

        const message: admin.messaging.Message = {
          topic: `user_${uid}`,
          notification: { title, body },
          data: {
            ...toStringData(data),
            route,
            notificationId,
            badgeCount: String(badgeCount),
          },
          apns: {
            payload: {
              aps: {
                alert: { title, body },
                sound: "default",
                badge: badgeCount,
              },
            },
            headers: {
              "apns-priority": "10",
              "apns-push-type": "alert",
            },
          },
          android: {
            priority: "high",
            notification: {
              channelId: "truckfast_high_importance",
              sound: "default",
            },
          },
        };

        const messageId = await admin.messaging().send(message);

        await notifRef.set({
          pushSentAt: admin.firestore.FieldValue.serverTimestamp(),
          pushMessageId: messageId,
          pushBadgeCount: badgeCount,
        }, { merge: true });
        return;
      }

      if (audience === "global") {
        const message: admin.messaging.Message = {
          topic: "announcements",
          notification: { title, body },
          data: {
            ...toStringData(data),
            route,
            notificationId,
          },
          apns: {
            payload: {
              aps: {
                alert: { title, body },
                sound: "default",
              },
            },
            headers: {
              "apns-priority": "10",
              "apns-push-type": "alert",
            },
          },
          android: {
            priority: "high",
            notification: {
              channelId: "truckfast_high_importance",
              sound: "default",
            },
          },
        };

        const messageId = await admin.messaging().send(message);
        await notifRef.set({
          pushSentAt: admin.firestore.FieldValue.serverTimestamp(),
          pushMessageId: messageId,
        }, { merge: true });
        return;
      }

      // Audience "admin" or unknown: do nothing by default (requires a defined targeting strategy).
    } catch (e: any) {
      // Best-effort: record failure so we can diagnose without spamming retries.
      await notifRef.set({
        pushErrorAt: admin.firestore.FieldValue.serverTimestamp(),
        pushError: asString(e?.message ?? e),
      }, { merge: true });
      return;
    }
  }
);
