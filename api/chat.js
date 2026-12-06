// POST /api/chat  { message, context? }
// Proxies the in-app assistant «مساعدك» to Google Gemini Flash
// (gemini-2.5-flash) via the Google Generative Language API, and returns
// { ok: true, reply }.
//
// The API key comes ONLY from the GEMINI_API_KEY env var (set in Vercel)
// — never hard-code it here, and never accept a key from the client.
// If the key is missing the endpoint answers clearly:
//   { ok: false, error: "not_configured" }
// so the app can fall back to its local replies and show the assistant
// as not linked.
//
// GET /api/chat is a lightweight status check — { ok, configured } —
// it does NOT call Gemini, so the app can show the linked / not-linked
// badge without spending a model call.
//
// Env vars (set in Vercel, never in code):
//   GEMINI_API_KEY — Google AI Studio key for the Macintosh customer app
import { methodGuard, readJson, sendJson } from "./_lib.js";

const MODEL = "gemini-2.5-flash";
const GEMINI_URL = `https://generativelanguage.googleapis.com/v1beta/models/${MODEL}:generateContent`;
const MAX_MESSAGE_CHARS = 2000;
const MAX_OUTPUT_TOKENS = 600;

// Short Arabic system prompt with the Macintosh facts the assistant may
// state. The assistant must never invent prices, dates or repair
// statuses beyond these facts and the (optional) client context.
function systemPrompt(context) {
  const base =
    "أنت «مساعدك»، مساعد ماكنتوش داخل التطبيق. ماكنتوش مركز صيانة أبل في الدقي، القاهرة — 73 شارع زهراء.\n" +
    "المواعيد: الأحد–الخميس 10 صباحًا–8 مساءً، مقفول جمعة وسبت.\n" +
    "رسوم الفحص: 50 جنيه، تُدفع في الفرع عبر InstaPay أو Visa أو Apple Pay أو Vodafone Cash.\n" +
    "الخدمات: صيانة أبل (آيفون/آيباد/ماك).\n" +
    "الضمان: قطع Genuine ‏12 شهرًا، قطع Copy ‏3 شهور. الضمان يبدأ تلقائيًا عند تسليم الجهاز بعد الإصلاح.\n" +
    "مقاومة الماء ليست ضد الماء بعد الإصلاح — لا تعد أبدًا بأن الجهاز مقاوم للماء بعد الإصلاح.\n" +
    "لا يبدأ أي إصلاح بدون موافقة العميل.\n" +
    "أجب باختصار وبنفس لغة العميل (عربي أو إنجليزي). لا تخترع أسعارًا أو مواعيد أو حالات إصلاح غير الحقائق أعلاه.";
  if (!context || typeof context !== "object") return base;
  const firstName =
    typeof context.firstName === "string" && context.firstName.trim()
      ? context.firstName.trim().slice(0, 60)
      : null;
  const num = (v) => (Number.isFinite(Number(v)) ? Math.max(0, Number(v)) : null);
  const active = num(context.active);
  const bookings = num(context.bookings);
  const devices = num(context.devices);
  const pending =
    context.pending && typeof context.pending === "object"
      ? context.pending
      : null;
  let extra = "\n\nسياق العميل الحالي:";
  if (firstName) extra += ` الاسم الأول: ${firstName}.`;
  if (active != null) extra += ` إصلاحات نشطة: ${active}.`;
  if (bookings != null) extra += ` حجوزات قادمة: ${bookings}.`;
  if (devices != null) extra += ` أجهزة مسجلة: ${devices}.`;
  if (
    pending &&
    typeof pending.model === "string" &&
    typeof pending.ref === "string"
  ) {
    extra += ` اقتراح إصلاح لـ ${pending.model.slice(0, 80)} (${pending.ref.slice(0, 40)}) بانتظار موافقة العميل.`;
  }
  return extra === "\n\nسياق العميل الحالي:" ? base : base + extra;
}

function extractReply(json) {
  const parts =
    json &&
    json.candidates &&
    json.candidates[0] &&
    json.candidates[0].content &&
    json.candidates[0].content.parts;
  if (!Array.isArray(parts)) return "";
  return parts
    .map((p) => (p && typeof p.text === "string" ? p.text : ""))
    .join("")
    .trim();
}

export default async function handler(req, res) {
  // Status check: no Gemini call, just reports whether the key is set.
  if (req.method === "GET") {
    const configured = Boolean(process.env.GEMINI_API_KEY);
    return sendJson(res, 200, {
      ok: configured,
      configured,
      ...(configured ? {} : { error: "not_configured" }),
    });
  }

  if (!methodGuard(req, res)) return;
  const body = await readJson(req);
  if (!body) return sendJson(res, 400, { ok: false, error: "bad_json" });

  const message = String(body.message || "").trim();
  if (!message) {
    return sendJson(res, 400, { ok: false, error: "invalid_input" });
  }
  if (message.length > MAX_MESSAGE_CHARS) {
    return sendJson(res, 400, { ok: false, error: "message_too_long" });
  }

  const apiKey = process.env.GEMINI_API_KEY;
  if (!apiKey) {
    console.error("[chat] GEMINI_API_KEY is not configured");
    return sendJson(res, 503, { ok: false, error: "not_configured" });
  }

  let geminiRes;
  try {
    geminiRes = await fetch(GEMINI_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-goog-api-key": apiKey,
      },
      body: JSON.stringify({
        system_instruction: { parts: [{ text: systemPrompt(body.context) }] },
        contents: [{ parts: [{ text: message }] }],
        generationConfig: { maxOutputTokens: MAX_OUTPUT_TOKENS, temperature: 0.7 },
      }),
    });
  } catch (err) {
    console.error("[chat] Gemini request failed:", err?.message);
    return sendJson(res, 502, { ok: false, error: "gemini_unreachable" });
  }

  let json = null;
  try {
    json = await geminiRes.json();
  } catch {
    json = null;
  }
  if (!geminiRes.ok) {
    const status = geminiRes.status;
    console.error("[chat] Gemini error:", status, json?.error?.message || "");
    if (status === 400 || status === 401 || status === 403) {
      return sendJson(res, 502, { ok: false, error: "gemini_auth_failed" });
    }
    if (status === 429) {
      return sendJson(res, 429, { ok: false, error: "rate_limited" });
    }
    return sendJson(res, 502, { ok: false, error: "gemini_error" });
  }

  const reply = extractReply(json);
  if (!reply) {
    return sendJson(res, 502, { ok: false, error: "empty_reply" });
  }
  return sendJson(res, 200, { ok: true, reply });
}
