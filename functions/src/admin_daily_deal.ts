import { onCall, CallableRequest, onRequest } from "firebase-functions/v2/https";
import { admin, db } from "./admin";

async function isAdmin(req: CallableRequest<any>): Promise<boolean> {
  const auth = req.auth;
  if (!auth) return false;
  const uid = auth.uid;
  const token: any = auth.token || {};
  if (token.admin === true) return true;
  const email: string = (token.email as string | undefined)?.toLowerCase() || "";
  if (email === "truckfastt@gmail.com") return true;
  try {
    const userDoc = await db.collection("users").doc(uid).get();
    if (userDoc.exists) {
      const data = userDoc.data() as any;
      if (data && data.isAdmin === true) return true;
    }
  } catch (e) {
    console.error("isAdmin Firestore check failed:", e);
  }
  return false;
}

// Variant for HTTP onRequest (ID token from Authorization header)
async function isAdminFromToken(decoded: admin.auth.DecodedIdToken | null): Promise<boolean> {
  if (!decoded) return false;
  if ((decoded as any).admin === true) return true;
  const email: string = (decoded.email?.toLowerCase() ?? "");
  if (email === "truckfastt@gmail.com") return true;
  try {
    const userDoc = await db.collection("users").doc(decoded.uid).get();
    if (userDoc.exists) {
      const data = userDoc.data() as any;
      if (data && data.isAdmin === true) return true;
    }
  } catch (e) {
    console.error("isAdminFromToken Firestore check failed:", e);
  }
  return false;
}

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Authorization",
};

export const setDailyDeal = onCall({ region: "southamerica-east1" }, async (req) => {
  if (!req.auth) throw new Error("unauthenticated");
  const allowed = await isAdmin(req);
  if (!allowed) throw new Error("permission-denied");

  const partIdRaw = (req.data?.partId ?? "");
  const partId = typeof partIdRaw === "string" ? partIdRaw.trim() : "";
  if (!partId) throw new Error("invalid-argument: partId required");

  await db.collection("app_config").doc("daily_deal").set(
    {
      partId,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedBy: req.auth!.uid,
    },
    { merge: true }
  );
  return { ok: true, partId };
});

export const clearDailyDeal = onCall({ region: "southamerica-east1" }, async (req) => {
  if (!req.auth) throw new Error("unauthenticated");
  const allowed = await isAdmin(req);
  if (!allowed) throw new Error("permission-denied");
  await db.collection("app_config").doc("daily_deal").delete();
  return { ok: true };
});

export const getDailyDeal = onCall({ region: "southamerica-east1" }, async (_req) => {
  const ref = db.collection("app_config").doc("daily_deal");
  const snap = await ref.get();
  if (!snap.exists) return { partId: null };
  const data = snap.data() as any;
  const partId = (data?.partId as string | undefined)?.trim() || null;
  if (!partId) return { partId: null };
  try {
    const partDoc = await db.collection("parts").doc(partId).get();
    if (partDoc.exists) {
      const p = partDoc.data() as any;
      const part = {
        id: partDoc.id,
        title: p?.title || "",
        description: p?.description || "",
        price: typeof p?.price === "number" ? p.price : Number(p?.price) || 0,
        imageUrl: p?.imageUrl || "",
        sellerName: p?.sellerName || "Vendedor",
        condition: p?.condition || "used",
        category: p?.category || "Outros",
        stock: typeof p?.stock === "number" ? p.stock : (typeof p?.stock === "string" ? Number(p?.stock) : undefined),
      };
      return { partId, part };
    }
  } catch (e) {
    console.error("getDailyDeal fetch part failed:", e);
  }
  return { partId };
});

// HTTP variants (useful for dashboards/tools and visibility in panels)
export const setDailyDealHttp = onRequest({ region: "southamerica-east1", cors: false }, async (req, res) => {
  if (req.method === "OPTIONS") { res.set(corsHeaders).status(204).send(""); return; }
  try {
    const authHeader = (req.headers["authorization"] as string | undefined) ?? "";
    const token = authHeader.startsWith("Bearer ") ? authHeader.substring(7) : "";
    if (!token) { res.set(corsHeaders).status(401).json({ ok: false, error: "unauthenticated" }); return; }
    let decoded: admin.auth.DecodedIdToken | null = null;
    try { decoded = await admin.auth().verifyIdToken(token); } catch (_) { decoded = null; }
    const allowed = await isAdminFromToken(decoded);
    if (!allowed) { res.set(corsHeaders).status(403).json({ ok: false, error: "permission-denied" }); return; }

    const body = typeof req.body === "object" && req.body ? req.body : {};
    const raw = (body.partId ?? "");
    const partId = typeof raw === "string" ? raw.trim() : "";
    if (!partId) { res.set(corsHeaders).status(400).json({ ok: false, error: "invalid-argument: partId required" }); return; }

    await db.collection("app_config").doc("daily_deal").set({
      partId,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedBy: decoded!.uid,
    }, { merge: true });

    res.set(corsHeaders).status(200).json({ ok: true, partId });
  } catch (e) {
    console.error("setDailyDealHttp error:", e);
    res.set(corsHeaders).status(500).json({ ok: false, error: String(e) });
  }
});

export const clearDailyDealHttp = onRequest({ region: "southamerica-east1", cors: false }, async (req, res) => {
  if (req.method === "OPTIONS") { res.set(corsHeaders).status(204).send(""); return; }
  try {
    const authHeader = (req.headers["authorization"] as string | undefined) ?? "";
    const token = authHeader.startsWith("Bearer ") ? authHeader.substring(7) : "";
    if (!token) { res.set(corsHeaders).status(401).json({ ok: false, error: "unauthenticated" }); return; }
    let decoded: admin.auth.DecodedIdToken | null = null;
    try { decoded = await admin.auth().verifyIdToken(token); } catch (_) { decoded = null; }
    const allowed = await isAdminFromToken(decoded);
    if (!allowed) { res.set(corsHeaders).status(403).json({ ok: false, error: "permission-denied" }); return; }

    await db.collection("app_config").doc("daily_deal").delete();
    res.set(corsHeaders).status(200).json({ ok: true });
  } catch (e) {
    console.error("clearDailyDealHttp error:", e);
    res.set(corsHeaders).status(500).json({ ok: false, error: String(e) });
  }
});

export const getDailyDealHttp = onRequest({ region: "southamerica-east1", cors: false }, async (_req, res) => {
  try {
    const ref = db.collection("app_config").doc("daily_deal");
    const snap = await ref.get();
    if (!snap.exists) { res.set(corsHeaders).status(200).json({ partId: null }); return; }
    const data = snap.data() as any;
    const partId = (data?.partId as string | undefined)?.trim() || null;
    if (!partId) { res.set(corsHeaders).status(200).json({ partId: null }); return; }
    try {
      const partDoc = await db.collection("parts").doc(partId).get();
      if (partDoc.exists) {
        const p = partDoc.data() as any;
        const part = {
          id: partDoc.id,
          title: p?.title || "",
          description: p?.description || "",
          price: typeof p?.price === "number" ? p.price : Number(p?.price) || 0,
          imageUrl: p?.imageUrl || "",
          sellerName: p?.sellerName || "Vendedor",
          condition: p?.condition || "used",
          category: p?.category || "Outros",
          stock: typeof p?.stock === "number" ? p.stock : (typeof p?.stock === "string" ? Number(p?.stock) : undefined),
        };
        res.set(corsHeaders).status(200).json({ partId, part });
        return;
      }
    } catch (e) {
      console.error("getDailyDealHttp fetch part failed:", e);
    }
    res.set(corsHeaders).status(200).json({ partId });
  } catch (e) {
    console.error("getDailyDealHttp error:", e);
    res.set(corsHeaders).status(500).json({ ok: false, error: String(e) });
  }
});
