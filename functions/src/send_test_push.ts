import { onCall, HttpsError } from "firebase-functions/v2/https";
import * as admin from "firebase-admin";

// Initialize Admin SDK once.
try {
  admin.app();
} catch (_) {
  admin.initializeApp();
}

/**
 * Callable function used by the app to send a test push to a specific FCM token.
 * This is intended for internal QA only.
 */
export const send_test_push = onCall({ region: "southamerica-east1" }, async (request) => {
  try {
    const token = String(request.data?.token ?? "").trim();
    const title = String(request.data?.title ?? "TruckFast").trim();
    const body = String(request.data?.body ?? "Notificação de teste").trim();
    const route = String(request.data?.route ?? "/notifications").trim();

    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Authentication required.");
    }
    if (!token) {
      throw new HttpsError("invalid-argument", "Missing FCM token.");
    }

    const message: admin.messaging.Message = {
      token,
      notification: { title, body },
      data: {
        route,
        // Keep all data as strings (FCM requirement).
        sentAt: new Date().toISOString(),
      },
      apns: {
        payload: {
          aps: {
            // Ensure iOS treats this as a visible notification (banner/lock screen).
            alert: { title, body },
            sound: "default",
            badge: 1,
          },
        },
        headers: {
          // High priority for iOS.
          "apns-priority": "10",
          // Required to avoid APNs treating the push as a background update.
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
    return { ok: true, messageId };
  } catch (e: any) {
    // Map unknown errors to internal.
    if (e instanceof HttpsError) throw e;
    throw new HttpsError("internal", e?.message ?? "Unknown error");
  }
});
