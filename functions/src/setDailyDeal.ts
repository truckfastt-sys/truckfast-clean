import { onCall, HttpsError } from "firebase-functions/v2/https";
import { admin, db } from "./admin";

const REGION = "southamerica-east1" as const;

export const setDailyDeal = onCall({ region: REGION }, async (req) => {
  const auth = req.auth;
  if (!auth) throw new HttpsError("unauthenticated", "Authentication required");

  // Minimal authorization: allow any authenticated user. Adjust to your needs
  // Example to require an admin claim:
  // if (!(auth.token as any).admin) throw new HttpsError('permission-denied', 'Admin only');

  const partId = (req.data?.partId ?? "").toString().trim();
  if (!partId) throw new HttpsError("invalid-argument", "partId is required");

  try {
    await db.collection("app_config").doc("daily_deal").set({
      partId,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
    return { ok: true, partId };
  } catch (e) {
    console.error("setDailyDeal failed", e);
    throw new HttpsError("internal", "Failed to set daily deal");
  }
});
