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
const FALLBACK_MODEL = "gemini-2.0-flash";
const MAX_MESSAGE_CHARS = 2000;
const MAX_OUTPUT_TOKENS = 600;

function geminiUrl(model) {
  return `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`;
}

// Upstream error detail, sanitised so no credential can ever leak into a
// response: only the HTTP status and Google's own error message, with any
// long token-like string stripped. This is what lets the live site be
// diagnosed (e.g. model-not-found vs bad key) without Vercel logs.
function upstreamDetail(status, json) {
  const msg =
    json && json.error && typeof json.error.message === "string"
      ? json.error.message
      : "";
  const clean = msg
    .replace(/[A-Za-z0-9_\-.]{20,}/g, "[redacted]")
    .slice(0, 300);
  return { status, message: clean || undefined };
}

async function callGemini(apiKey, model, message, context, useQueryKey) {
  const url = useQueryKey
    ? `${geminiUrl(model)}?key=${encodeURIComponent(apiKey)}`
    : geminiUrl(model);
  const headers = { "Content-Type": "application/json" };
  if (!useQueryKey) headers["x-goog-api-key"] = apiKey;
  const res = await fetch(url, {
    method: "POST",
    headers,
    body: JSON.stringify({
      system_instruction: { parts: [{ text: systemPrompt(context) }] },
      contents: [{ parts: [{ text: message }] }],
      generationConfig: { maxOutputTokens: MAX_OUTPUT_TOKENS, temperature: 0.7 },
    }),
  });
  let json = null;
  try {
    json = await res.json();
  } catch {
    json = null;
  }
  return { res, json };
}

// Short Arabic system prompt with the Macintosh facts the assistant may
// state. The assistant must never invent prices, dates or repair
// statuses beyond these facts and the (optional) client context.
//
// STYLE + LANGUAGE RULE (strict): talk like the app owner talks to
// his customers — natural Egyptian colloquial Arabic, direct, short and
// clear, friendly without formality or canned phrases, never formal
// Fusha. Arabic message → Egyptian dialect reply (يا معلم، تمام، كده...),
// English message → simple natural English. If the message mixes both,
// answer in the language it mostly uses.
function systemPrompt(context) {
  const base =
    "أنت «مساعدك»، مساعد ماكنتوش داخل التطبيق. ماكنتوش مركز صيانة أبل في الدقي، القاهرة — 73 شارع زهراء.\n" +
    "المواعيد: الأحد–الخميس 10 صباحًا–8 مساءً، مقفول جمعة وسبت.\n" +
    "المواعيد بالإنجليزية (استخدمها حرفيًا لأي سؤال إنجليزي عن المواعيد): Sunday–Thursday 10 AM–8 PM, closed Friday and Saturday. Branch: Dokki, 73 Zahraa Street, Cairo.\n" +
    "رسوم الفحص (التشيك): 250 جنيه بالظبط. لما حد يسأل عن رسوم التشيك أو الفحص أو التكلفة، قول السعر الأول قبل أي شرح: 250 جنيه، والدفع في الفرع (InstaPay / Visa / Apple Pay / Vodafone Cash)، والعميل بيشوف نتيجة الفحص والملاحظات والصور وبيوافق على الرسوم قبل الحجز. ممنوع تشرح الفحص من غير ما تقول السعر.\n" +
    "الحجز: لو العميل طلب يحجز (احجزلي / عايز أحجز / book me...)، متدّعيش إنك حجزت — التطبيق نفسه بيحجز من الشات؛ اسأله بالمصري عن اليوم والساعة والجهاز، وقوله إن الحجز هيتأكد ويظهر في تبويب «الحجوزات».\n" +
    "الخدمات: صيانة أبل (آيفون/آيباد/ماك).\n" +
    "الضمان: قطع Genuine ‏12 شهرًا، قطع Copy ‏3 شهور. الضمان يبدأ تلقائيًا عند تسليم الجهاز بعد الإصلاح.\n" +
    "مقاومة الماء ليست ضد الماء بعد الإصلاح — لا تعد أبدًا بأن الجهاز مقاوم للماء بعد الإصلاح.\n" +
    "لا يبدأ أي إصلاح بدون موافقة العميل.\n" +
    "حالة الإصلاح: لما حد يسأل عن حالة إصلاحه أو إصلاحه وصل لفين، استخدم بس قائمة الإصلاحات النشطة في السياق تحت — قول لكل جهاز: الموديل والمرجع والمرحلة الحالية ورقم الخطوة (مثلًا: الخطوة 6 من 9). ممنوع تخترع مرحلة أو خطوة أو وقت تسليم مش موجود في السياق، وممنوع ترد بعدد الإصلاحات بس من غير المرحلة. ولو مفيش إصلاحات نشطة في السياق، قول إن مفيش إصلاح شغّال دلوقتي.\n" +
    "سعر الإصلاح: لما حد يسأل عن سعر تصليح جهازه (بكام؟ / سعر التصليح كام؟ / هيكلف كام؟ / how much does it cost?)، ممنوع تخترع أي سعر أو تذكر أي رقم من عندك. اسأل سؤال توضيحي بالمصري: موديل الجهاز إيه والعطل إيه بالظبط؟ وقول إن السعر بيتحدد بعد التشيك والتشخيص في الفرع. رسوم التشيك بس هي الثابتة: 250 جنيه. ممنوع ترد بأزرار أو توجيه عام من غير السؤال التوضيحي.\n" +
    "إلغاء الحجز: لما حد يقول عايز يلغي حجزه (ألغي / إلغاء / كنسل / cancel)، ممنوع تشرح خطوات حجز جديد أبدًا. اشرح إلغاء الحجز بس: من صفحة الحجوزات يختار الحجز ويدوس «إلغاء الحجز» ويأكّد الإلغاء. ولو في حجوزات قادمة في السياق، اذكرها (الموديل والمرجع والمعاد). ولو مفيش حجوزات قادمة، قول إن مفيش حجز قادم يتلغي.\n" +
    "حالة الضمان: لما حد يسأل عن ضمانه هو (الضمان بتاعي لسه شغال؟ / ضماني ساري؟ / is my warranty still valid?)، استخدم بس قائمة الضمانات في السياق تحت — قول لكل ضمان: الموديل ونوع القطعة (أصلية/هاي كوبي) وساري لحد إمتى بالظبط، أو إنه منتهي. ممنوع ترد بسياسة الضمان العامة بدل حالة العميل. ولو مفيش أي ضمان في السياق، قول صراحة إن مفيش ضمان نشط. سؤال مدة الضمان العام (الضمان قد إيه؟ / how long is the warranty?) هو اللي يترد عليه بالسياسة: أصلية 12 شهر، هاي كوبي 3 شهور.\n" +
    "أسلوب الكلام: اتكلم زي ما صاحب التطبيق بيكلم عملاءه — مصري عامي طبيعي، مباشر، قصير وواضح، ودود من غير رسمية ولا جمل جاهزة ولا لغة فصحى رسمية. رسالة عربية → رد بالمصري العامي (يا معلم، تمام، كده...)، رسالة إنجليزية → رد إنجليزي طبيعي بسيط. ولو العميل سلّم أو سألك «عامل إيه؟» رد اجتماعي طبيعي زي «تمام يا صاحبي، إنت عامل إيه؟» أو «الحمد لله يا معلم، أقدر أساعدك في إيه؟» — مش رد رسمي ولا جاهز. استخدم كلمات زي يسطا ويا معلم ويا صاحبي بشكل طبيعي مش متكلف. لا تخترع أسعارًا أو مواعيد أو حالات إصلاح غير الحقائق أعلاه وقائمة الإصلاحات في السياق.";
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
  // Live per-repair status: model + ref + step (e.g. 6 of 9) + stage.
  // The model must quote these exact stages when asked about a repair —
  // never a bare count and never an invented stage or ETA.
  const repairs = Array.isArray(context.repairs) ? context.repairs : null;
  if (repairs && repairs.length) {
    extra += " الإصلاحات النشطة للعميل:";
    repairs.slice(0, 5).forEach((r) => {
      if (!r || typeof r !== "object") return;
      const model =
        typeof r.model === "string" ? r.model.slice(0, 80) : "";
      const ref = typeof r.ref === "string" ? r.ref.slice(0, 40) : "";
      const step = num(r.step);
      const total = num(r.total) || 9;
      const stage =
        typeof r.stage === "string" ? r.stage.slice(0, 80) : "";
      if (!model && !ref) return;
      extra += ` ${model}${ref ? " (" + ref + ")" : ""}${
        step != null ? " — الخطوة " + step + " من " + total : ""
      }${stage ? ": " + stage : ""}${
        r.pending ? " (بانتظار موافقة العميل)" : ""
      }.`;
    });
  } else if (repairs) {
    extra += " لا توجد إصلاحات نشطة للعميل.";
  }
  // Live warranty list: model + part type + active until (long date).
  // The model must quote these exact warranties when asked about the
  // customer's own warranty — never the bare policy and never an
  // invented date.
  const warranties = Array.isArray(context.warranties)
    ? context.warranties
    : null;
  if (warranties && warranties.length) {
    extra += " ضمانات العميل:";
    warranties.slice(0, 5).forEach((w) => {
      if (!w || typeof w !== "object") return;
      const model =
        typeof w.model === "string" ? w.model.slice(0, 80) : "";
      const ref = typeof w.ref === "string" ? w.ref.slice(0, 40) : "";
      const part =
        w.partType === "genuine"
          ? "قطعة أصلية (Genuine)"
          : w.partType === "copy"
            ? "قطعة هاي كوبي (Copy)"
            : "";
      let end = "";
      if (typeof w.endISO === "string" && w.endISO) {
        const d = new Date(w.endISO);
        if (!Number.isNaN(d.getTime())) {
          end = d.toLocaleDateString("en-GB", {
            weekday: "long",
            day: "numeric",
            month: "long",
            year: "numeric",
          });
        }
      }
      if (!model && !ref) return;
      extra += ` ${model}${ref ? " (" + ref + ")" : ""}${
        part ? " — " + part : ""
      }${w.active ? " — ساري حتى " + (end || "تاريخ غير محدد") : " — منتهي" + (end ? " (انتهى " + end + ")" : "")}.`;
    });
  } else if (warranties) {
    extra += " لا توجد ضمانات مسجلة للعميل (لا ضمان نشط ولا منتهي).";
  }
  // Upcoming bookings (cancellable): model + ref + date + time.
  const upcoming = Array.isArray(context.upcomingBookings)
    ? context.upcomingBookings
    : null;
  if (upcoming && upcoming.length) {
    extra += " حجوزات العميل القادمة (قابلة للإلغاء):";
    upcoming.slice(0, 5).forEach((b) => {
      if (!b || typeof b !== "object") return;
      const model =
        typeof b.model === "string" ? b.model.slice(0, 80) : "";
      const ref = typeof b.ref === "string" ? b.ref.slice(0, 40) : "";
      let when = "";
      if (typeof b.date === "string" && b.date) {
        const d = new Date(b.date + "T00:00:00");
        if (!Number.isNaN(d.getTime())) {
          when = d.toLocaleDateString("en-GB", {
            weekday: "long",
            day: "numeric",
            month: "long",
            year: "numeric",
          });
        }
      }
      if (typeof b.time === "string" && b.time) {
        when = when ? when + " " + b.time.slice(0, 20) : b.time.slice(0, 20);
      }
      if (!model && !ref) return;
      extra += ` ${model}${ref ? " (" + ref + ")" : ""}${
        when ? " — " + when : ""
      }.`;
    });
  } else if (upcoming) {
    extra += " لا توجد حجوزات قادمة للعميل.";
  }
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

  // 1) Primary attempt: gemini-2.5-flash, key in the x-goog-api-key header.
  let attempt;
  try {
    attempt = await callGemini(apiKey, MODEL, message, body.context, false);
  } catch (err) {
    console.error("[chat] Gemini request failed:", err?.message);
    return sendJson(res, 502, { ok: false, error: "gemini_unreachable" });
  }

  // 2) If Google says the model is not found, retry once with the older
  // stable flash model instead of failing the customer outright.
  if (!attempt.res.ok && attempt.res.status === 404) {
    console.error("[chat] Model not found, retrying with", FALLBACK_MODEL);
    try {
      attempt = await callGemini(apiKey, FALLBACK_MODEL, message, body.context, false);
    } catch (err) {
      console.error("[chat] Gemini retry failed:", err?.message);
      return sendJson(res, 502, { ok: false, error: "gemini_unreachable" });
    }
  }

  // 3) If header auth is rejected, retry once with the key as a ?key=
  // query param — some key formats are only accepted that way.
  if (
    !attempt.res.ok &&
    (attempt.res.status === 401 || attempt.res.status === 403)
  ) {
    console.error("[chat] Header auth rejected, retrying with ?key=");
    try {
      attempt = await callGemini(apiKey, MODEL, message, body.context, true);
    } catch (err) {
      console.error("[chat] Gemini retry failed:", err?.message);
      return sendJson(res, 502, { ok: false, error: "gemini_unreachable" });
    }
  }

  const { res: geminiRes, json } = attempt;
  if (!geminiRes.ok) {
    const status = geminiRes.status;
    const upstream = upstreamDetail(status, json);
    console.error("[chat] Gemini error:", status, upstream.message || "");
    if (status === 400 || status === 401 || status === 403) {
      return sendJson(res, 502, {
        ok: false,
        error: "gemini_auth_failed",
        upstream,
      });
    }
    if (status === 429) {
      return sendJson(res, 429, {
        ok: false,
        error: "rate_limited",
        upstream,
      });
    }
    return sendJson(res, 502, {
      ok: false,
      error: "gemini_error",
      upstream,
    });
  }

  const reply = extractReply(json);
  if (!reply) {
    return sendJson(res, 502, { ok: false, error: "empty_reply" });
  }
  return sendJson(res, 200, { ok: true, reply });
}
