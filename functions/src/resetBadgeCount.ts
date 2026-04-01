import { onCall, HttpsError } from "firebase-functions/v2/https";
import * as admin from "firebase-admin";

// Initialize Admin SDK once.
try {
  admin.app();
} catch (_) {
  admin.initializeApp();
}

/**
 * Resets the current user's badgeCount to zero.
 * Called by the app when the user opens the Notifications screen.
 */
export const reset_badge_count = onCall({ region: "southamerica-east1" }, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Authentication required.");
  const uid = request.auth.uid;
  try {
    await admin.firestore().collection("users").doc(uid).set({
      badgeCount: 0,
      badgeUpdatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    return { ok: true, badgeCount: 0 };
  } catch (e: any) {
    throw new HttpsError("internal", e?.message ?? "Failed to reset badge count");
  }
});
