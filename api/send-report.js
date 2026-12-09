// POST /api/send-report  { to, ticketRef, customerName, model, stage, issue,
//                          checklist, diagnosis, fee }
// Sends the inspection report / result to the customer BY EMAIL (Arabic,
// Macintosh-branded) — the temporary channel until the WhatsApp number is
// sorted. Called by the reception dashboard's «Send» button on a ticket
// report. Uses the SAME Gmail SMTP setup as /api/send-code — no new
// credentials, no new config.
//
// Env vars (set in Vercel, never in code):
//   GMAIL_USER         — sender mailbox (mohamedmagedadobe@gmail.com)
//   GMAIL_APP_PASSWORD — Gmail App Password named "Macintosh"
// If they are missing the endpoint answers:
//   { ok: false, error: "email_not_configured" }
// so the dashboard can show «failed» instead of pretending it sent.
import nodemailer from "nodemailer";
import { isValidEmail, readJson, sendJson } from "./_lib.js";

function cleanStr(v, max = 1000) {
  return typeof v === "string" ? v.slice(0, max) : "";
}

function esc(s) {
  return String(s ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;");
}

function mailHtml(d) {
  const rows = (d.checklist || [])
    .map(
      (c) =>
        `<tr><td style="padding:8px 10px;border-bottom:1px solid #eee">${esc(c.item)}</td><td style="padding:8px 10px;border-bottom:1px solid #eee">${esc(c.result)}</td><td style="padding:8px 10px;border-bottom:1px solid #eee">${esc(c.note || "—")}</td></tr>`
    )
    .join("");
  return `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"></head>
<body style="margin:0;font-family:Arial,sans-serif;background:#f4f4f6;padding:24px">
<div style="max-width:520px;margin:0 auto;background:#fff;border-radius:16px;padding:28px">
<p style="font-size:22px;font-weight:bold;color:#17181c;margin:0 0 8px">Mac<span style="color:#F47A20">intosh</span></p>
<h1 style="font-size:18px;color:#17181c;margin:16px 0 8px">تقرير فحص جهازك — ${esc(d.ticketRef)}</h1>
<p style="font-size:14px;color:#55565e;line-height:1.8">أهلاً ${esc(d.customerName)}،<br>دي نتيجة فحص جهازك في ماكنتوش:</p>
<table style="width:100%;font-size:14px;color:#17181c;border-collapse:collapse;margin:12px 0">
<tr><td style="padding:6px 0;color:#83848b">الجهاز</td><td style="padding:6px 0"><b>${esc(d.model)}</b></td></tr>
<tr><td style="padding:6px 0;color:#83848b">الحالة</td><td style="padding:6px 0">${esc(d.stage)}</td></tr>
<tr><td style="padding:6px 0;color:#83848b">المشكلة</td><td style="padding:6px 0">${esc(d.issue || "—")}</td></tr>
${d.diagnosis ? `<tr><td style="padding:6px 0;color:#83848b">التشخيص</td><td style="padding:6px 0">${esc(d.diagnosis)}</td></tr>` : ""}
${d.fee ? `<tr><td style="padding:6px 0;color:#83848b">رسوم الفحص</td><td style="padding:6px 0">${esc(d.fee)}</td></tr>` : ""}
</table>
${rows ? `<h2 style="font-size:15px;color:#17181c;margin:18px 0 8px">نتيجة الفحص</h2><table style="width:100%;font-size:13px;border-collapse:collapse"><thead><tr><th style="text-align:start;padding:8px 10px;background:#f4f4f6">البند</th><th style="text-align:start;padding:8px 10px;background:#f4f4f6">النتيجة</th><th style="text-align:start;padding:8px 10px;background:#f4f4f6">ملاحظات</th></tr></thead><tbody>${rows}</tbody></table>` : ""}
<p style="font-size:13px;color:#55565e;line-height:1.8;margin-top:20px">لو عندك أي سؤال، تعالى فرعنا في الدقي — 73 شارع الزهراء، من الأحد للخميس، 10 الصبح لـ 8 بالليل.</p>
<p style="font-size:12px;color:#83848b;margin-top:20px">Macintosh — 73 Zahraa Street, Dokki</p>
</div></body></html>`;
}

export default async function handler(req, res) {
  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    return sendJson(res, 405, { ok: false, error: "method_not_allowed" });
  }
  const body = await readJson(req);
  if (!body) {
    if (req.bodyTooLarge) {
      return sendJson(res, 413, { ok: false, error: "payload_too_large" });
    }
    return sendJson(res, 400, { ok: false, error: "bad_json" });
  }

  const to = cleanStr(body.to, 200).toLowerCase();
  const ticketRef = cleanStr(body.ticketRef, 50);
  if (!isValidEmail(to)) {
    return sendJson(res, 400, { ok: false, error: "invalid_email" });
  }
  if (!/^MC-\d+$/.test(ticketRef)) {
    return sendJson(res, 400, { ok: false, error: "invalid_ref" });
  }
  const d = {
    to,
    ticketRef,
    customerName: cleanStr(body.customerName, 200) || "عميلنا العزيز",
    model: cleanStr(body.model, 200) || "—",
    stage: cleanStr(body.stage, 200) || "—",
    issue: cleanStr(body.issue, 1000),
    diagnosis: cleanStr(body.diagnosis, 2000),
    fee: cleanStr(body.fee, 200),
    checklist: Array.isArray(body.checklist)
      ? body.checklist.slice(0, 60).map((c) => ({
          item: cleanStr(c?.item, 200),
          result: cleanStr(c?.result, 100),
          note: cleanStr(c?.note, 500),
        }))
      : [],
  };

  const gmailUser = process.env.GMAIL_USER;
  const gmailPass = process.env.GMAIL_APP_PASSWORD;
  if (!gmailUser || !gmailPass) {
    console.error("[send-report] Gmail env vars are not configured");
    return sendJson(res, 503, { ok: false, error: "email_not_configured" });
  }

  try {
    const transporter = nodemailer.createTransport({
      host: "smtp.gmail.com",
      port: 465,
      secure: true,
      auth: { user: gmailUser, pass: gmailPass },
    });
    await transporter.sendMail({
      from: `"Macintosh" <${gmailUser}>`,
      to: d.to,
      subject: `تقرير فحص جهازك — ${d.ticketRef} | ماكنتوش`,
      text:
        `أهلاً ${d.customerName}،\n\nدي نتيجة فحص جهازك ${d.model} في ماكنتوش (${d.ticketRef}):\n` +
        `الحالة: ${d.stage}\nالمشكلة: ${d.issue || "—"}\n` +
        (d.diagnosis ? `التشخيص: ${d.diagnosis}\n` : "") +
        (d.fee ? `رسوم الفحص: ${d.fee}\n` : "") +
        `\nفرعنا في الدقي — 73 شارع الزهراء، من الأحد للخميس، 10 الصبح لـ 8 بالليل.`,
      html: mailHtml(d),
    });
  } catch (err) {
    console.error("[send-report] SMTP send failed:", err?.message);
    return sendJson(res, 502, { ok: false, error: "send_failed" });
  }
  return sendJson(res, 200, { ok: true, sentTo: d.to, ticketRef: d.ticketRef });
}
