import { onCall, HttpsError } from "firebase-functions/v2/https";
import { db } from "./admin";

const REGION = "southamerica-east1" as const;

export const clearDailyDeal = onCall({ region: REGION }, async (req) => {
  const auth = req.auth;
  if (!auth) throw new HttpsError("unauthenticated", "Authentication required");

  // Minimal authorization: allow any authenticated user. Adjust to your needs

  try {
    await db.collection("app_config").doc("daily_deal").delete();
  } catch (e: any) {
    // If the doc doesn't exist, consider it cleared (idempotent)
    if (!(e && e.code === 5)) { // 5 = NOT_FOUND
      console.error("clearDailyDeal failed", e);
      throw new HttpsError("internal", "Failed to clear daily deal");
    }
  }
  return { ok: true };
});
