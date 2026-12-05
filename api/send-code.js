// POST /api/send-code  { email, purpose: "register" | "recover" }
// Generates a 6-digit code, emails it via Gmail SMTP, and returns a signed
// token (the code itself is NEVER returned). The client then shows the OTP
// screen and calls /api/verify-code with { token, code }.
// Env vars (set in Vercel, never in code):
//   GMAIL_USER         — sender mailbox (mohamedmagedadobe@gmail.com)
//   GMAIL_APP_PASSWORD — Gmail App Password named "Macintosh"
//   OTP_SECRET         — HMAC secret for the tokens
import crypto from "node:crypto";
import nodemailer from "nodemailer";
import {
  CODE_TTL_SECONDS,
  hashCode,
  isValidEmail,
  methodGuard,
  rateLimitCheck,
  readJson,
  sendJson,
  signToken,
} from "./_lib.js";

const PURPOSES = { register: "registration", recover: "password recovery" };

function mailHtml(code, purpose) {
  const what =
    purpose === "register"
      ? "تأكيد إنشاء حسابك في ماكنتوش"
      : "إعادة تعيين كلمة المرور الخاصة بك في ماكنتوش";
  return `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"></head>
<body style="margin:0;font-family:Arial,sans-serif;background:#f4f4f6;padding:24px">
<div style="max-width:480px;margin:0 auto;background:#fff;border-radius:16px;padding:28px">
<p style="font-size:22px;font-weight:bold;color:#17181c;margin:0 0 8px">Mac<span style="color:#F47A20">intosh</span></p>
<h1 style="font-size:18px;color:#17181c;margin:16px 0 8px">${what}</h1>
<p style="font-size:14px;color:#55565e;line-height:1.7">كود التحقق الخاص بك هو:</p>
<p dir="ltr" style="font-size:36px;font-weight:bold;letter-spacing:.35em;text-align:center;color:#F47A20;margin:16px 0">${code}</p>
<p style="font-size:13px;color:#55565e;line-height:1.7">الكود صالح لمدة 10 دقائق فقط. إذا لم تطلب هذا الكود، تجاهل هذه الرسالة.</p>
<p style="font-size:12px;color:#83848b;margin-top:20px">Macintosh — 73 Zahraa Street, Dokki</p>
</div></body></html>`;
}

export default async function handler(req, res) {
  if (!methodGuard(req, res)) return;
  const body = await readJson(req);
  if (!body) return sendJson(res, 400, { ok: false, error: "bad_json" });

  const email = String(body.email || "").trim().toLowerCase();
  const purpose = body.purpose === "recover" ? "recover" : "register";
  if (!isValidEmail(email)) {
    return sendJson(res, 400, { ok: false, error: "invalid_email" });
  }
  const limit = rateLimitCheck(email);
  if (!limit.ok) {
    return sendJson(res, 429, {
      ok: false,
      error: limit.error,
      retryAfter: limit.retryAfter,
    });
  }

  const gmailUser = process.env.GMAIL_USER;
  const gmailPass = process.env.GMAIL_APP_PASSWORD;
  if (!gmailUser || !gmailPass) {
    console.error("[send-code] Gmail env vars are not configured");
    return sendJson(res, 503, { ok: false, error: "email_not_configured" });
  }

  const code = String(crypto.randomInt(100000, 1000000));
  try {
    const transporter = nodemailer.createTransport({
      host: "smtp.gmail.com",
      port: 465,
      secure: true,
      auth: { user: gmailUser, pass: gmailPass },
    });
    await transporter.sendMail({
      from: `"Macintosh" <${gmailUser}>`,
      to: email,
      subject:
        purpose === "register"
          ? "كود التحقق — إنشاء حساب ماكنتوش"
          : "كود التحقق — إعادة تعيين كلمة المرور | ماكنتوش",
      text: `كود التحقق الخاص بك في ماكنتوش هو: ${code}\nالكود صالح لمدة 10 دقائق.`,
      html: mailHtml(code, purpose),
    });
  } catch (err) {
    console.error("[send-code] SMTP send failed:", err?.message);
    return sendJson(res, 502, { ok: false, error: "send_failed" });
  }

  const exp = Math.floor(Date.now() / 1000) + CODE_TTL_SECONDS;
  const token = signToken({
    email,
    purpose,
    codeHash: hashCode(email, code),
    exp,
  });
  return sendJson(res, 200, { ok: true, token, expiresIn: CODE_TTL_SECONDS });
}
