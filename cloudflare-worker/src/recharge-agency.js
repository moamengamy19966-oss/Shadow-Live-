import { corsHeaders, json } from "./http.js";
import { configureLegacyEnv, getAuth, getFirestore, FieldValue } from "./legacy-firebase-admin-shim.js";

async function verifyCaller(request, env) {
  configureLegacyEnv(env);
  const authHeader = String(request.headers.get("authorization") || "").trim();
  const token = authHeader.toLowerCase().startsWith("bearer ") ? authHeader.slice(7).trim() : "";
  if (!token) throw new Error("unauthorized");
  const decoded = await getAuth().verifyIdToken(token);
  if (!decoded?.uid) throw new Error("unauthorized");
  return decoded;
}

async function resolveUserByPublicOrUid(db, identifier) {
  const clean = String(identifier || "").trim();
  if (!clean) return null;
  const direct = await db.collection("users").doc(clean).get();
  if (direct.exists) return { uid: direct.id, data: direct.data() || {} };
  const numId = Number(clean);
  const queries = [db.collection("users").where("publicId", "==", clean).limit(1).get()];
  if (Number.isFinite(numId) && String(numId) === clean) {
    queries.push(db.collection("users").where("publicId", "==", numId).limit(1).get());
  }
  const snaps = await Promise.all(queries);
  for (const s of snaps) {
    if (!s.empty) {
      const doc = s.docs[0];
      return { uid: doc.id, data: doc.data() || {} };
    }
  }
  return null;
}

function isOwnerUser(userData) {
  const role = String(userData?.role || "").toLowerCase();
  return role === "owner" || userData?.isOwner === true || userData?.superAdmin === true;
}

export async function rechargeAgency(request, env) {
  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders(request, env) });
  }
  if (request.method !== "POST") {
    return json(request, env, { ok: false, code: "method_not_allowed" }, 405);
  }
  try {
    const caller = await verifyCaller(request, env);
    const db = getFirestore();
    const body = await request.json().catch(() => ({}));
    const action = String(body?.action || "").trim();

    if (action === "get_status") {
      const snap = await db.collection("users").doc(caller.uid).get();
      const u = snap.exists ? snap.data() || {} : {};
      const logsSnap = await db
        .collection("financial_ledger")
        .where("actorUid", "==", caller.uid)
        .where("type", "==", "recharge_agency_transfer")
        .orderBy("createdAtMs", "desc")
        .limit(20)
        .get()
        .catch(() => ({ docs: [] }));
      const history = logsSnap.docs.map((d) => ({ id: d.id, ...(d.data() || {}) }));
      return json(request, env, {
        ok: true,
        isRechargeAgent: u.isRechargeAgent === true,
        agencyRechargeBalance: Number(u.agencyRechargeBalance || 0),
        agencyBonusPercent: Number(u.agencyBonusPercent || 0),
        history,
      });
    }

    if (action === "admin_configure") {
      const adminSnap = await db.collection("users").doc(caller.uid).get();
      if (!adminSnap.exists || !isOwnerUser(adminSnap.data())) {
        return json(request, env, { ok: false, code: "forbidden", message: "صلاحية المالك مطلوبة" }, 403);
      }
      const target = await resolveUserByPublicOrUid(db, body?.targetId);
      if (!target) {
        return json(request, env, { ok: false, code: "user_not_found", message: "لم يتم العثور على المستخدم" }, 404);
      }
      const enable = body?.enable !== false;
      const addBalance = Math.max(0, Math.floor(Number(body?.addBalance || 0)));
      const bonusPercent = Math.max(0, Math.min(50, Number(body?.bonusPercent || 0)));
      const reason = String(body?.reason || "تحديث وكالة الشحن").trim().slice(0, 200);
      const nowMs = Date.now();
      await db.runTransaction(async (tx) => {
        const ref = db.collection("users").doc(target.uid);
        const snap = await tx.get(ref);
        const cur = snap.exists ? snap.data() || {} : {};
        const prevStock = Number(cur.agencyRechargeBalance || 0);
        const nextStock = prevStock + addBalance;
        tx.set(
          ref,
          {
            isRechargeAgent: enable,
            agencyRechargeBalance: nextStock,
            agencyBonusPercent: bonusPercent,
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
        const auditRef = db.collection("admin_audit_logs").doc();
        tx.set(auditRef, {
          action: "recharge_agency_configure",
          actorUid: caller.uid,
          targetUid: target.uid,
          enable,
          addBalance,
          nextStock,
          bonusPercent,
          reason,
          createdAtMs: nowMs,
          createdAt: FieldValue.serverTimestamp(),
        });
      });

      const updated = await db.collection("users").doc(target.uid).get();
      const uData = updated.data() || {};
      return json(request, env, {
        ok: true,
        targetUid: target.uid,
        publicId: String(uData.publicId || target.uid),
        username: String(uData.username || uData.displayName || ""),
        isRechargeAgent: uData.isRechargeAgent === true,
        agencyRechargeBalance: Number(uData.agencyRechargeBalance || 0),
        agencyBonusPercent: Number(uData.agencyBonusPercent || 0),
      });
    }

    if (action === "transfer") {
      const amount = Math.floor(Number(body?.amount || 0));
      if (!Number.isFinite(amount) || amount < 10 || amount > 50000000) {
        return json(request, env, { ok: false, code: "invalid_amount", message: "الكمية يجب أن تكون بين 10 و 50,000,000 عملة" }, 400);
      }
      const recipient = await resolveUserByPublicOrUid(db, body?.recipientId);
      if (!recipient) {
        return json(request, env, { ok: false, code: "recipient_not_found", message: "رقم ID المستلم غير صحيح" }, 404);
      }
      if (recipient.uid === caller.uid) {
        return json(request, env, { ok: false, code: "self_transfer_forbidden", message: "لا يمكن الشحن لحسابك الشخصي" }, 400);
      }

      const nowMs = Date.now();
      let resultPayload = null;

      await db.runTransaction(async (tx) => {
        const agentRef = db.collection("users").doc(caller.uid);
        const userRef = db.collection("users").doc(recipient.uid);
        const [agentSnap, userSnap] = await Promise.all([tx.get(agentRef), tx.get(userRef)]);
        if (!agentSnap.exists) throw new Error("agent_not_found");
        const agent = agentSnap.data() || {};
        if (agent.isRechargeAgent !== true) throw new Error("not_recharge_agent");
        const stock = Number(agent.agencyRechargeBalance || 0);
        if (stock < amount) throw new Error("insufficient_agency_balance");

        const bonusPct = Math.max(0, Math.min(50, Number(agent.agencyBonusPercent || 0)));
        const bonusCoins = Math.floor((amount * bonusPct) / 100);
        const totalCredit = amount + bonusCoins;
        const userData = userSnap.exists ? userSnap.data() || {} : {};
        const prevCoins = Number(userData.coins || userData.balance || 0);
        const nextCoins = prevCoins + totalCredit;
        const nextStock = stock - amount;

        tx.set(
          agentRef,
          { agencyRechargeBalance: nextStock, updatedAt: FieldValue.serverTimestamp() },
          { merge: true }
        );
        tx.set(
          userRef,
          {
            coins: nextCoins,
            balance: nextCoins,
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        );

        const ledgerRef = db.collection("financial_ledger").doc();
        tx.set(ledgerRef, {
          type: "recharge_agency_transfer",
          actorUid: caller.uid,
          agentPublicId: String(agent.publicId || caller.uid),
          recipientUid: recipient.uid,
          recipientPublicId: String(userData.publicId || recipient.uid),
          recipientName: String(userData.username || userData.displayName || ""),
          baseCoins: amount,
          bonusCoins,
          totalCoins: totalCredit,
          createdAtMs: nowMs,
          createdAt: FieldValue.serverTimestamp(),
        });

        resultPayload = {
          ok: true,
          remainingStock: nextStock,
          baseCoins: amount,
          bonusCoins,
          totalCoins: totalCredit,
          recipientPublicId: String(userData.publicId || recipient.uid),
          recipientName: String(userData.username || userData.displayName || ""),
        };
      });

      return json(request, env, resultPayload);
    }

    return json(request, env, { ok: false, code: "unknown_action" }, 400);
  } catch (err) {
    const msg = String(err?.message || err || "error");
    const map = {
      unauthorized: [401, "يرجى تسجيل الدخول أولاً"],
      not_recharge_agent: [403, "حسابك غير مفعّل كوكالة شحن"],
      insufficient_agency_balance: [400, "رصيد وكالة الشحن غير كافٍ"],
    };
    const [status, friendly] = map[msg] || [500, "تعذر تنفيذ العملية"];
    return json(request, env, { ok: false, code: msg, message: friendly }, status);
  }
}
