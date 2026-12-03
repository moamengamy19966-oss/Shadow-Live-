const clean = (value) => String(value ?? "").trim();

export const PUBLIC_PROFILE_PRESENTATION_MAX = 80;
export const PUBLIC_PROFILE_PRESENTATION_CONCURRENCY = 8;

export function publicProfilePresentation(uidInput, data = {}) {
  const uid = clean(uidInput);
  const effectiveVipLevel = Math.max(
    0,
    Math.min(
      10,
      Number(data.effectiveVipLevel ?? data.vipLevel ?? 0) || 0,
    ),
  );
  const rawBadges = Array.isArray(data.badges)
    ? data.badges
    : Array.isArray(data.publicBadges)
      ? data.publicBadges
      : [];
  const badges = [...new Set(rawBadges.map(clean).filter(Boolean))];
  return {
    uid,
    publicId: clean(data.publicId) || null,
    displayName:
      clean(data.displayName || data.name || data.username) ||
      "Shadow Live",
    profileImageUrl:
      clean(data.profileImageUrl || data.photoUrl || data.avatarUrl) || null,
    profileAvatarAsset: clean(data.profileAvatarAsset) || null,
    activeProfileFrameRewardId:
      clean(data.activeProfileFrameRewardId) || null,
    activeProfileFrameAssetKey:
      clean(data.activeProfileFrameAssetKey) || null,
    activeProfileFrameImageUrl:
      clean(data.activeProfileFrameImageUrl) || null,
    activeProfileFrameExpiresAtMs:
      Math.max(0, Number(data.activeProfileFrameExpiresAtMs || 0)),
    activeProfileFramePermanent:
      data.activeProfileFramePermanent === true,
    vipLevel: effectiveVipLevel,
    effectiveVipLevel,
    wealthLevel: Math.max(0, Number(data.wealthLevel || 0) || 0),
    attractionLevel: Math.max(0, Number(data.attractionLevel || 0) || 0),
    gameLevel: Math.max(0, Number(data.gameLevel || 0) || 0),
    badges,
  };
}
async function readPublicProfileSnapshot(db, uid, transaction = null) {
  if (typeof db?.get === "function") {
    return db.get("public_profiles/" + uid, transaction);
  }
  if (typeof db?.collection === "function") {
    const ref = db.collection("public_profiles").doc(uid);
    return transaction?.get ? transaction.get(ref) : ref.get();
  }
  throw new Error("unsupported_public_profile_reader");
}

function snapshotData(snapshot) {
  if (!snapshot?.exists) return {};
  if (typeof snapshot.data === "function") return snapshot.data() || {};
  return snapshot.data || {};
}

const PUBLIC_PROFILE_CACHE = new Map();
const PUBLIC_PROFILE_CACHE_TTL_MS = 120000;

export async function loadPublicProfilePresentation(
  db,
  uidInput,
  { transaction = null } = {},
) {
  const uid = clean(uidInput);
  if (!uid) return publicProfilePresentation("", {});
  if (!transaction) {
    const cached = PUBLIC_PROFILE_CACHE.get(uid);
    if (cached && cached.expiresAt > Date.now()) {
      return cached.value;
    }
  }
  const snapshot = await readPublicProfileSnapshot(db, uid, transaction);
  const result = publicProfilePresentation(uid, snapshotData(snapshot));
  if (!transaction) {
    if (PUBLIC_PROFILE_CACHE.size > 5000) PUBLIC_PROFILE_CACHE.clear();
    PUBLIC_PROFILE_CACHE.set(uid, {
      value: result,
      expiresAt: Date.now() + PUBLIC_PROFILE_CACHE_TTL_MS,
    });
  }
  return result;
}

export async function loadPublicProfilePresentations(
  db,
  uidInputs = [],
  {
    limit = PUBLIC_PROFILE_PRESENTATION_MAX,
    concurrency = PUBLIC_PROFILE_PRESENTATION_CONCURRENCY,
  } = {},
) {
  const boundedLimit = Math.max(
    1,
    Math.min(PUBLIC_PROFILE_PRESENTATION_MAX, Number(limit || 1)),
  );
  const boundedConcurrency = Math.max(
    1,
    Math.min(PUBLIC_PROFILE_PRESENTATION_CONCURRENCY, Number(concurrency || 1)),
  );
  const uids = [...new Set(
    (Array.isArray(uidInputs) ? uidInputs : [])
      .map(clean)
      .filter(Boolean),
  )].slice(0, boundedLimit);

  const result = new Map();
  if (!uids.length) return result;

  const now = Date.now();
  const missingUids = [];
  for (const uid of uids) {
    const cached = PUBLIC_PROFILE_CACHE.get(uid);
    if (cached && cached.expiresAt > now) {
      result.set(uid, cached.value);
    } else {
      missingUids.push(uid);
    }
  }
  if (!missingUids.length) return result;

  const cacheSet = (uid, value) => {
    if (PUBLIC_PROFILE_CACHE.size > 5000) PUBLIC_PROFILE_CACHE.clear();
    PUBLIC_PROFILE_CACHE.set(uid, {
      value,
      expiresAt: Date.now() + PUBLIC_PROFILE_CACHE_TTL_MS,
    });
    result.set(uid, value);
  };

  if (
    typeof db?.getAll === "function" &&
    typeof db?.collection === "function"
  ) {
    const refs = missingUids.map((uid) => db.collection("public_profiles").doc(uid));
    const snapshots = await db.getAll(...refs);
    for (let index = 0; index < missingUids.length; index += 1) {
      const uid = missingUids[index];
      cacheSet(uid, publicProfilePresentation(uid, snapshotData(snapshots[index])));
    }
    return result;
  }
  for (let offset = 0; offset < missingUids.length; offset += boundedConcurrency) {
    const batch = missingUids.slice(offset, offset + boundedConcurrency);
    const snapshots = await Promise.all(
      batch.map((uid) => readPublicProfileSnapshot(db, uid)),
    );
    for (let index = 0; index < batch.length; index += 1) {
      const uid = batch[index];
      cacheSet(uid, publicProfilePresentation(uid, snapshotData(snapshots[index])));
    }
  }

  return result;
}

export function mergePublicProfilePresentation(target = {}, profile = {}) {
  return {
    ...target,
    uid: clean(profile.uid || target.uid),
    publicId: profile.publicId ?? target.publicId ?? null,
    displayName:
      clean(profile.displayName || target.displayName) || "Shadow Live",
    profileImageUrl:
      profile.profileImageUrl ?? target.profileImageUrl ?? null,
    profileAvatarAsset:
      profile.profileAvatarAsset ?? target.profileAvatarAsset ?? null,
    activeProfileFrameRewardId:
      profile.activeProfileFrameRewardId ??
      target.activeProfileFrameRewardId ??
      null,
    activeProfileFrameAssetKey:
      profile.activeProfileFrameAssetKey ??
      target.activeProfileFrameAssetKey ??
      null,
    activeProfileFrameImageUrl:
      profile.activeProfileFrameImageUrl ??
      target.activeProfileFrameImageUrl ??
      null,
    activeProfileFrameExpiresAtMs: Math.max(
      0,
      Number(
        profile.activeProfileFrameExpiresAtMs ??
        target.activeProfileFrameExpiresAtMs ??
        0,
      ),
    ),
    activeProfileFramePermanent:
      profile.activeProfileFramePermanent === true ||
      target.activeProfileFramePermanent === true,
    effectiveVipLevel: Math.max(
      0,
      Number(
        profile.effectiveVipLevel ??
        target.effectiveVipLevel ??
        0,
      ),
    ),
  };
}
