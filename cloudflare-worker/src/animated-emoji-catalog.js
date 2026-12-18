const clean = (value) => String(value ?? "").trim();

const ITEMS = Object.freeze([
  {
    id: "heart",
    labelAr: "حب",
    assetKey: "emoji.heart.animation",
    minVipLevel: 0,
    fallbackGlyph: "❤️",
  },
  {
    id: "laugh",
    labelAr: "ضحك",
    assetKey: "emoji.laugh.animation",
    minVipLevel: 0,
    fallbackGlyph: "😂",
  },
  {
    id: "fire",
    labelAr: "نار",
    assetKey: "emoji.fire.animation",
    minVipLevel: 0,
    fallbackGlyph: "🔥",
  },
  {
    id: "clap",
    labelAr: "تصفيق",
    assetKey: "emoji.clap.animation",
    minVipLevel: 0,
    fallbackGlyph: "👏",
  },
  {
    id: "kiss",
    labelAr: "بوسة",
    assetKey: "emoji.kiss.animation",
    minVipLevel: 0,
    fallbackGlyph: "😘",
  },
  {
    id: "rose",
    labelAr: "وردة",
    assetKey: "emoji.rose.animation",
    minVipLevel: 0,
    fallbackGlyph: "🌹",
  },
  {
    id: "party",
    labelAr: "احتفال",
    assetKey: "emoji.party.animation",
    minVipLevel: 0,
    fallbackGlyph: "🎉",
  },
  {
    id: "cry",
    labelAr: "دموع",
    assetKey: "emoji.cry.animation",
    minVipLevel: 0,
    fallbackGlyph: "😭",
  },
  {
    id: "angry",
    labelAr: "غضب",
    assetKey: "emoji.angry.animation",
    minVipLevel: 0,
    fallbackGlyph: "😡",
  },
  {
    id: "cool",
    labelAr: "فخامة",
    assetKey: "emoji.cool.animation",
    minVipLevel: 0,
    fallbackGlyph: "😎",
  },
  {
    id: "music",
    labelAr: "طرب",
    assetKey: "emoji.music.animation",
    minVipLevel: 0,
    fallbackGlyph: "🎵",
  },
  {
    id: "rocket",
    labelAr: "انطلاق",
    assetKey: "emoji.rocket.animation",
    minVipLevel: 0,
    fallbackGlyph: "🚀",
  },
  {
    id: "vip_star",
    labelAr: "نجمة",
    assetKey: "emoji.vip_star.animation",
    minVipLevel: 0,
    fallbackGlyph: "⭐",
  },
  {
    id: "vip_crown",
    labelAr: "تاج",
    assetKey: "emoji.vip_crown.animation",
    minVipLevel: 0,
    fallbackGlyph: "👑",
  },
  {
    id: "vip_diamond",
    labelAr: "ألماسة",
    assetKey: "emoji.vip_diamond.animation",
    minVipLevel: 0,
    fallbackGlyph: "💎",
  },
  {
    id: "vip_shadow",
    labelAr: "شادو",
    assetKey: "emoji.vip_shadow.animation",
    minVipLevel: 0,
    fallbackGlyph: "👻",
  },
]);

const BY_ID = new Map(ITEMS.map((item) => [item.id, item]));

export function animatedEmojiById(value) {
  return BY_ID.get(clean(value)) || null;
}

export function validateAnimatedEmojiForVip(value, vipLevel = 0) {
  const id = clean(value);
  if (!id) return null;
  const item = animatedEmojiById(id);
  if (!item) {
    const error = new Error("invalid_animated_emoji");
    error.code = "invalid_animated_emoji";
    throw error;
  }
  return { ...item };
}

export function animatedEmojiCatalog() {
  return ITEMS.map((item) => ({ ...item }));
}
