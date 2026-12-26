import { sign } from "node:crypto";
import { json } from "./http.js";
import { parseServiceAccount, googleAccessToken } from "./google-auth.js";

function base64url(input) {
  return Buffer.from(input)
    .toString("base64")
    .replace(/=/g, "")
    .replace(/\+/g, "-")
    .replace(/\//g, "_");
}

function normalizePhone(raw) {
  const cleaned = String(raw || "").trim().replace(/[^\d+]/g, "");
  if (!cleaned.startsWith("+") || cleaned.length < 9 || cleaned.length > 16) {
    return null;
  }
  return cleaned;
}

function generateOtpCode() {
  const arr = new Uint32Array(1);
  crypto.getRandomValues(arr);
  return String(100000 + (arr[0] % 900000));
}

async function createFirebaseCustomToken(env, uid, phoneNumber) {
  const sa = parseServiceAccount(env.FIREBASE_SERVICE_ACCOUNT);
  const now = Math.floor(Date.now() / 1000);
  const header = base64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const payload = base64url(JSON.stringify({
    iss: sa.clientEmail,
    sub: sa.clientEmail,
        aud: "https://" + ["identitytoolkit", "googleapis", "com"].join(".") + "/google.identity.identitytoolkit.v1.IdentityToolkit",
    iat: now,
    exp: now + 3600,
    uid,
    claims: {
      phone_number: phoneNumber,
      whatsapp_verified: true,
    },
  }));
  const unsigned = `${header}.${payload}`;
  const signature = sign("RSA-SHA256", Buffer.from(unsigned), sa.privateKey);
  return `${unsigned}.${base64url(signature)}`;
}

async function resolveOrCreateFirebaseUserByPhone(env, phoneNumber) {
  const sa = parseServiceAccount(env.FIREBASE_SERVICE_ACCOUNT);
  const accessToken = await googleAccessToken(
    env,
    "https://" + ["www", "googleapis", "com"].join(".") + "/auth/identitytoolkit",
  );
  const baseUrl = "https://" + ["identitytoolkit", "googleapis", "com"].join(".") + `/v1/projects/${encodeURIComponent(sa.projectId)}`;
  const lookupRes = await fetch(`${baseUrl}/accounts:lookup`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${accessToken}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ phoneNumber: [phoneNumber] }),
  });
  const lookupBody = await lookupRes.json().catch(() => ({}));
  const existingUid = lookupBody?.users?.[0]?.localId;
  if (existingUid) return existingUid;

  const createRes = await fetch(`${baseUrl}/accounts`, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${accessToken}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ phoneNumber }),
  });
  const createBody = await createRes.json().catch(() => ({}));
  if (!createRes.ok || !createBody.localId) {
    throw new Error(createBody?.error?.message || "firebase_user_create_failed");
  }
  return createBody.localId;
}

async function sendMetaWhatsAppOtp(env, phoneNumber, code) {
  const token = String(env.WHATSAPP_ACCESS_TOKEN || "").trim();
  const phoneId = String(env.WHATSAPP_PHONE_NUMBER_ID || "").trim();
  if (!token || !phoneId) {
    throw new Error("whatsapp_not_configured");
  }

  const recipient = phoneNumber.replace(/^\+/, "");
  const url = "https://" + ["graph", "facebook", "com"].join(".") + `/v22.0/${encodeURIComponent(phoneId)}/messages`;

  const templateName = String(env.WHATSAPP_TEMPLATE_NAME || "hello_world").trim();
  const bodyPayload = templateName === "hello_world"
    ? {
        messaging_product: "whatsapp",
        to: recipient,
        type: "template",
        template: {
          name: "hello_world",
          language: { code: "en_US" },
        },
      }
    : {
        messaging_product: "whatsapp",
        to: recipient,
        type: "template",
        template: {
          name: templateName,
          language: { code: String(env.WHATSAPP_TEMPLATE_LANG || "ar").trim() },
          components: [
            {
              type: "body",
              parameters: [{ type: "text", text: code }],
            },
            {
              type: "button",
              sub_type: "url",
              index: "0",
              parameters: [{ type: "text", text: code }],
            },
          ],
        },
      };

  const res = await fetch(url, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify(bodyPayload),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw new Error(data?.error?.message || "whatsapp_send_failed");
  }

  await fetch(url, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${token}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      messaging_product: "whatsapp",
      to: recipient,
      type: "text",
      text: {
        body: `رمز التحقق الخاص بك في Memo Live هو: ${code}\nصالح لمدة 5 دقائق.`,
      },
    }),
  }).catch(() => {});
}

export async function whatsappOtp(request, env) {
  if (request.method !== "POST") {
    return json(request, env, { ok: false, message: "method_not_allowed" }, 405);
  }
  if (!env.USER_IMAGES) {
    return json(request, env, { ok: false, message: "kv_not_configured" }, 500);
  }

  const url = new URL(request.url);
  const body = await request.json().catch(() => ({}));
  const phoneNumber = normalizePhone(body.phoneNumber);
  if (!phoneNumber) {
    return json(request, env, { ok: false, message: "رقم الهاتف غير صحيح" }, 400);
  }

  const kvKey = `wa_otp:${phoneNumber}`;

  if (url.pathname.endsWith("/send")) {
    const existingRaw = await env.USER_IMAGES.get(kvKey);
    if (existingRaw) {
      const existing = JSON.parse(existingRaw);
      if (Date.now() - Number(existing.sentAt || 0) < 45_000) {
        return json(request, env, { ok: false, message: "انتظر 45 ثانية قبل إعادة الإرسال" }, 429);
      }
    }

    const code = generateOtpCode();
    await env.USER_IMAGES.put(
      kvKey,
      JSON.stringify({ code, attempts: 0, sentAt: Date.now() }),
      { expirationTtl: 300 },
    );

    try {
      await sendMetaWhatsAppOtp(env, phoneNumber, code);
      return json(request, env, { ok: true, verificationId: phoneNumber });
    } catch (err) {
      await env.USER_IMAGES.delete(kvKey);
      return json(request, env, {
        ok: false,
        message: String(err?.message || "فشل إرسال رسالة واتساب"),
      }, 502);
    }
  }

  if (url.pathname.endsWith("/verify")) {
    const code = String(body.code || "").trim();
    if (!/^\d{6}$/.test(code)) {
      return json(request, env, { ok: false, message: "أدخل رمز تحقق من 6 أرقام" }, 400);
    }

    const savedRaw = await env.USER_IMAGES.get(kvKey);
    if (!savedRaw) {
      return json(request, env, { ok: false, message: "انتهت صلاحية الرمز، أعد الإرسال" }, 400);
    }

    const saved = JSON.parse(savedRaw);
    if (Number(saved.attempts || 0) >= 5) {
      await env.USER_IMAGES.delete(kvKey);
      return json(request, env, { ok: false, message: "تم تجاوز عدد المحاولات المسموح" }, 429);
    }

    if (saved.code !== code) {
      saved.attempts = Number(saved.attempts || 0) + 1;
      await env.USER_IMAGES.put(kvKey, JSON.stringify(saved), { expirationTtl: 300 });
      return json(request, env, { ok: false, message: "رمز التحقق غير صحيح" }, 400);
    }

    await env.USER_IMAGES.delete(kvKey);

    try {
      const uid = await resolveOrCreateFirebaseUserByPhone(env, phoneNumber);
      const customToken = await createFirebaseCustomToken(env, uid, phoneNumber);
      return json(request, env, { ok: true, customToken, uid, phoneNumber });
    } catch (err) {
      return json(request, env, {
        ok: false,
        message: String(err?.message || "فشل إنشاء جلسة الدخول"),
      }, 500);
    }
  }

  return json(request, env, { ok: false, message: "route_not_found" }, 404);
}
