import { corsHeaders, json } from "./http.js";
import { configureLegacyEnv, getAuth, getFirestore, FieldValue } from "./legacy-firebase-admin-shim.js";

const DEFAULT_REWARDS = [
  { day: 1, type: "coins", amount: 5000, itemId: "", itemName: "", days: 0, vipLevel: 0 },
  { day: 2, type: "coins", amount: 6000, itemId: "", itemName: "", days: 0, vipLevel: 0 },
  { day: 3, type: "coins", amount: 7000, itemId: "", itemName: "", days: 0, vipLevel: 0 },
  { day: 4, type: "coins", amount: 7500, itemId: "", itemName: "", days: 0, vipLevel: 0 },
  { day: 5, type: "coins", amount: 8000, itemId: "", itemName: "", days: 0, vipLevel: 0 },
  { day: 6, type: "coins", amount: 9000, itemId: "", itemName: "", days: 0, vipLevel: 0 },
  { day: 7, type: "coins", amount: 10000, itemId: "", itemName: "", days: 0, vipLevel: 0 },
];

function utcDateKey(ms = Date.now()) {
  return new Date(ms).toISOString().slice(0, 10);
}

function yesterdayUtcKey(ms = Date.now()) {
  return new Date(ms - 86400000).toISOString().slice(0, 10);
}

function isOwnerUser(userData) {
  const role = String(userData?.role || "").toLowerCase();
  return role === "owner" || userData?.isOwner === true || userData?.superAdmin === true;
}

function sanitizeRewards(rawList) {
  const list = Array.isArray(rawList) ? rawList : [];
  return DEFAULT_REWARDS.map((def, idx) => {
    const src = list[idx] && typeof list[idx] === "object" ? list[idx] : {};
    const type = ["coins", "frame", "entrance", "background", "vip"].includes(String(src.type || ""))
      ? String(src.type)
      : def.type;
    return {
      day: idx + 1,
      type,
      amount: Math.max(0, Math.floor(Number(src.amount ?? def.amount) || 0)),
      itemId: String(src.itemId || "").trim(),
      itemName: String(src.itemName || "").trim(),
      days: Math.max(0, Math.floor(Number(src.days || 0) || 0)),
      vipLevel: Math.min(10, Math.max(0, Math.floor(Number(src.vipLevel || 0) || 0))),
    };
  });
}

async function loadCheckinConfig(db) {
  const snap = await db.collection("system_config").doc("daily_checkin").get();
  const data = snap.exists ? snap.data() || {} : {};
  return {
    enabled: data.enabled !== false,
    rewards: sanitizeRewards(data.rewards),
  };
}

export async function dailyCheckin(request, env) {
  if (request.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders(request, env) });
  }
  if (request.method !== "POST") {
    return json(request, env, { ok: false, code: "method_not_allowed" }, 405);
  }

  try {
    configureLegacyEnv(env);
    const authHeader = String(request.headers.get("authorization") || "").trim();
    const token = authHeader.toLowerCase().startsWith("bearer ") ? authHeader.slice(7).trim() : "";
    if (!token) {
      return json(request, env, { ok: false, code: "unauthorized" }, 401);
    }
    const decoded = await getAuth().verifyIdToken(token);
    if (!decoded?.uid) {
      return json(request, env, { ok: false, code: "unauthorized" }, 401);
    }

    const uid = decoded.uid;
    const db = getFirestore();
    const body = await request.json().catch(() => ({}));
    const action = String(body?.action || "status").trim();
    const config = await loadCheckinConfig(db);

    if (action === "get_config") {
      const adminSnap = await db.collection("users").doc(uid).get();
      if (!adminSnap.exists || !isOwnerUser(adminSnap.data())) {
        return json(request, env, { ok: false, code: "forbidden" }, 403);
      }
      return json(request, env, { ok: true, config });
    }

    if (action === "save_config") {
      const adminSnap = await db.collection("users").doc(uid).get();
      if (!adminSnap.exists || !isOwnerUser(adminSnap.data())) {
        return json(request, env, { ok: false, code: "forbidden" }, 403);
      }
      const nextConfig = {
        enabled: body?.enabled !== false,
        rewards: sanitizeRewards(body?.rewards),
        updatedAtMs: Date.now(),
        updatedBy: uid,
      };
      await db.collection("system_config").doc("daily_checkin").set(nextConfig, { merge: true });
      return json(request, env, { ok: true, config: nextConfig });
    }

    const today = utcDateKey();
    const yesterday = yesterdayUtcKey();
    const userRef = db.collection("users").doc(uid);
    const userSnap = await userRef.get();
    const userData = userSnap.exists ? userSnap.data() || {} : {};
    const state = userData.dailyCheckin && typeof userData.dailyCheckin === "object" ? userData.dailyCheckin : {};

    const lastDate = String(state.lastClaimDate || "");
    const savedStreak = Math.max(0, Math.min(7, Number(state.streak || 0)));

    let currentDay = 1;
    let claimedToday = false;

    if (lastDate === today) {
      claimedToday = true;
      currentDay = savedStreak || 1;
    } else if (lastDate === yesterday) {
      currentDay = savedStreak >= 7 ? 1 : savedStreak + 1;
    } else {
      currentDay = 1;
    }

    if (action === "status") {
      return json(request, env, {
        ok: true,
        enabled: config.enabled,
        currentDay,
        claimedToday,
        canClaim: config.enabled && !claimedToday,
        rewards: config.rewards,
      });
    }

    if (action === "claim") {
      if (!config.enabled) {
        return json(request, env, { ok: false, code: "daily_checkin_disabled" }, 400);
      }
      if (claimedToday) {
        return json(request, env, { ok: false, code: "already_claimed_today" }, 400);
      }

      const reward = config.rewards[currentDay - 1] || config.rewards[0];
      const nowMs = Date.now();

      await db.runTransaction(async (tx) => {
        const freshSnap = await tx.get(userRef);
        const freshData = freshSnap.exists ? freshSnap.data() || {} : {};
        const freshState = freshData.dailyCheckin && typeof freshData.dailyCheckin === "object" ? freshData.dailyCheckin : {};
        if (String(freshState.lastClaimDate || "") === today) {
          throw new Error("already_claimed_today");
        }

        const patch = {
          dailyCheckin: {
            lastClaimDate: today,
            streak: currentDay,
            lastClaimAtMs: nowMs,
          },
          updatedAt: FieldValue.serverTimestamp(),
        };

        if (reward.type === "coins" && reward.amount > 0) {
          const prevCoins = Number(freshData.coins || freshData.balance || 0);
          const nextCoins = prevCoins + reward.amount;
          patch.coins = nextCoins;
          patch.balance = nextCoins;
        } else if (reward.type === "vip" && reward.vipLevel > 0) {
          const durationMs = Math.max(1, reward.days || 1) * 86400000;
          const baseExpiry = Math.max(nowMs, Number(freshData.vipExpiresAtMs || 0));
          patch.vipLevel = Math.max(Number(freshData.vipLevel || 0), reward.vipLevel);
          patch.vipExpiresAtMs = baseExpiry + durationMs;
        } else if (["frame", "entrance", "background"].includes(reward.type) && reward.itemId) {
          const durationMs = Math.max(1, reward.days || 1) * 86400000;
          const invRef = userRef.collection("inventory").doc(reward.itemId);
          const invSnap = await tx.get(invRef);
          const invData = invSnap.exists ? invSnap.data() || {} : {};
          const baseExp = Math.max(nowMs, Number(invData.expiresAtMs || 0));
          tx.set(
            invRef,
            {
              itemId: reward.itemId,
              type: reward.type,
              name: reward.itemName || reward.itemId,
              expiresAtMs: baseExp + durationMs,
              updatedAtMs: nowMs,
            },
            { merge: true }
          );
        }

        tx.set(userRef, patch, { merge: true });

        const ledgerRef = db.collection("financial_ledger").doc();
        tx.set(ledgerRef, {
          type: "daily_checkin_reward",
          actorUid: uid,
          day: currentDay,
          rewardType: reward.type,
          amount: reward.amount || 0,
          createdAtMs: nowMs,
          createdAt: FieldValue.serverTimestamp(),
        });
      });

      return json(request, env, {
        ok: true,
        claimedDay: currentDay,
        reward,
        nextDay: currentDay >= 7 ? 1 : currentDay + 1,
      });
    }

    return json(request, env, { ok: false, code: "invalid_action" }, 400);
  } catch (err) {
    const msg = String(err?.message || err || "error");
    return json(request, env, { ok: false, code: msg }, msg === "already_claimed_today" ? 400 : 500);
  }
}
