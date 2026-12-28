import { json } from "./http.js";
import { verifyFirebaseBearer, isOwnerAdmin } from "./firebase-auth.js";
import { firestoreClient, fieldValueIncrement } from "./firestore.js";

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
  const snap = await db.getDoc("system_config/daily_checkin");
  const data = snap && snap.exists ? snap.data || {} : {};
  return {
    enabled: data.enabled !== false,
    rewards: sanitizeRewards(data.rewards),
  };
}

export async function dailyCheckin(request, env) {
  const auth = await verifyFirebaseBearer(request, env);
  if (!auth.ok) {
    return json(request, env, { ok: false, code: auth.code || "unauthorized" }, 401);
  }
  const uid = auth.uid;
  const db = firestoreClient(env);

  let body = {};
  if (request.method === "POST") {
    try {
      body = await request.json();
    } catch (_) {
      body = {};
    }
  }
  const action = String(body.action || new URL(request.url).searchParams.get("action") || "status").trim();
  const config = await loadCheckinConfig(db);

  if (action === "get_config") {
    if (!isOwnerAdmin(uid, auth.email)) {
      return json(request, env, { ok: false, code: "forbidden" }, 403);
    }
    return json(request, env, { ok: true, config });
  }

  if (action === "save_config") {
    if (!isOwnerAdmin(uid, auth.email)) {
      return json(request, env, { ok: false, code: "forbidden" }, 403);
    }
    const nextConfig = {
      enabled: body.enabled !== false,
      rewards: sanitizeRewards(body.rewards),
      updatedAtMs: Date.now(),
      updatedBy: uid,
    };
    await db.setDoc("system_config/daily_checkin", nextConfig, { merge: true });
    return json(request, env, { ok: true, config: nextConfig });
  }

  const today = utcDateKey();
  const yesterday = yesterdayUtcKey();
  const userSnap = await db.getDoc(`users/${uid}`);
  const userData = userSnap && userSnap.exists ? userSnap.data || {} : {};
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
    const userPatch = {
      dailyCheckin: {
        lastClaimDate: today,
        streak: currentDay,
        lastClaimAtMs: nowMs,
      },
    };

    if (reward.type === "coins" && reward.amount > 0) {
      userPatch.coins = fieldValueIncrement(reward.amount);
    } else if (reward.type === "vip" && reward.vipLevel > 0) {
      const durationMs = Math.max(1, reward.days || 1) * 86400000;
      const baseExpiry = Math.max(nowMs, Number(userData.vipExpiresAtMs || 0));
      userPatch.vipLevel = Math.max(Number(userData.vipLevel || 0), reward.vipLevel);
      userPatch.vipExpiresAtMs = baseExpiry + durationMs;
    } else if (["frame", "entrance", "background"].includes(reward.type) && reward.itemId) {
      const durationMs = Math.max(1, reward.days || 1) * 86400000;
      const invPath = `users/${uid}/inventory/${reward.itemId}`;
      const invSnap = await db.getDoc(invPath);
      const invData = invSnap && invSnap.exists ? invSnap.data || {} : {};
      const baseExp = Math.max(nowMs, Number(invData.expiresAtMs || 0));
      await db.setDoc(invPath, {
        itemId: reward.itemId,
        type: reward.type,
        name: reward.itemName || reward.itemId,
        expiresAtMs: baseExp + durationMs,
        updatedAtMs: nowMs,
      }, { merge: true });
    }

    await db.setDoc(`users/${uid}`, userPatch, { merge: true });

    return json(request, env, {
      ok: true,
      claimedDay: currentDay,
      reward,
      nextDay: currentDay >= 7 ? 1 : currentDay + 1,
    });
  }

  return json(request, env, { ok: false, code: "invalid_action" }, 400);
}
