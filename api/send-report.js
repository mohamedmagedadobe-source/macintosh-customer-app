// POST /api/send-report  { to, ticketRef, customerName, model, stage, issue,
//                          checklist, diagnosis, fee, notes, signature }
// Sends a nicely designed inspection report to the customer BY EMAIL
// (Arabic, Macintosh-branded) with a matching PDF attached — the temporary
// channel until the WhatsApp number is sorted. Called by the reception
// dashboard's «Send» button on a ticket report. Uses the SAME Gmail SMTP
// setup as /api/send-code — no new credentials, no new config.
//
// The paper form's fields are all here: date (generated, Cairo),
// customer name, model, notes (free-form notes incl. the liquid-item
// note) and signature (signed-by name, optional). `notes` and
// `signature` are OPTIONAL — older callers that don't send them still
// work exactly as before. Checklist results may also be "na" /
// "Not applicable" (paper items that don't apply to the device family);
// those render as a neutral grey badge, never green or red.
//
// PDF: pdfkit + embedded Noto Naskh Arabic (Regular/Bold) for Arabic text
// and built-in Helvetica for Latin/digits. Arabic is shaped
// (arabic-reshaper) and reordered (bidi-js, RTL paragraph), then drawn with
// per-run font switching, so letters stay connected and RTL order is
// correct. (Noto Kufi Arabic and Noto Sans Arabic were tested and rejected:
// Kufi has no Arabic Presentation Forms, Sans Arabic has no Latin letters.)
// Fonts live in api/fonts/ and are bundled via vercel.json includeFiles.
//
// Env vars (set in Vercel, never in code):
//   GMAIL_USER         — sender mailbox (mohamedmagedadobe@gmail.com)
//   GMAIL_APP_PASSWORD — Gmail App Password named "Macintosh"
// Missing env -> { ok:false, error:"email_not_configured" }
// PDF build failure -> { ok:false, error:"pdf_failed" } (nothing is sent)
import nodemailer from "nodemailer";
import PDFDocument from "pdfkit";
import path from "node:path";
import { fileURLToPath } from "node:url";
import reshaper from "arabic-reshaper";
import bidiFactory from "bidi-js";
import { isValidEmail, readJson, sendJson } from "./_lib.js";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const FONT_AR = path.join(__dirname, "fonts", "NotoNaskhArabic-Regular.ttf");
const FONT_AR_BOLD = path.join(
  __dirname,
  "fonts",
  "NotoNaskhArabic-Bold.ttf"
);

const INK = "#17181c";
const DIM = "#55565e";
const MUTE = "#83848b";
const ORANGE = "#F47A20";
const BRANCH_LINE =
  "فرعنا في الدقي — 73 شارع الزهراء، من الأحد للخميس، 10 الصبح لـ 8 بالليل.";

function cleanStr(v, max = 1000) {
  return typeof v === "string" ? v.slice(0, max) : "";
}

function esc(s) {
  return String(s ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;");
}

// ---------------------------------------------------------------------------
// Result badges: green = working, red = not working, yellow = cannot tell.
// Order matters: "مش قادر" and "مش شغال" must be checked before "شغال".
// ---------------------------------------------------------------------------
const BADGE = {
  pass: { bg: "#dcfce7", fg: "#15803d", dot: "#16a34a" },
  fail: { bg: "#fee2e2", fg: "#b91c1c", dot: "#dc2626" },
  unknown: { bg: "#fef9c3", fg: "#a16207", dot: "#ca8a04" },
  neutral: { bg: "#ececf0", fg: "#55565e", dot: "#83848b" },
};

function badgeFor(result) {
  const r = String(result || "").trim();
  if (!r) return { label: "—", kind: "neutral" };
  if (/not applicable|لا ينطبق|^na$/i.test(r))
    return { label: r, kind: "neutral" };
  if (/مش قادر|تعذّر|تعذر|غير محدد|cannot determine|unknown|inconclusive/i.test(r))
    return { label: r, kind: "unknown" };
  if (/مش شغال|بايظ|فشل|fail|not working|broken/i.test(r))
    return { label: r, kind: "fail" };
  if (/شغال|سليم|تمام|ناجح|pass|working|\bok\b/i.test(r))
    return { label: r, kind: "pass" };
  return { label: r, kind: "neutral" };
}

function isExemptFee(fee) {
  return /معفي|exempt|free/i.test(String(fee || ""));
}

function dateAr() {
  try {
    return new Date().toLocaleDateString("ar-EG", {
      timeZone: "Africa/Cairo",
      day: "numeric",
      month: "long",
      year: "numeric",
    });
  } catch {
    return new Date().toLocaleDateString("ar", {
      day: "numeric",
      month: "long",
      year: "numeric",
    });
  }
}

// ---------------------------------------------------------------------------
// HTML email (table-based, inline styles, dir=rtl)
// ---------------------------------------------------------------------------
function badgeHtml(result) {
  const b = badgeFor(result);
  const c = BADGE[b.kind];
  return (
    `<span style="display:inline-block;background:${c.bg};color:${c.fg};` +
    `padding:4px 12px;border-radius:999px;font-size:12px;font-weight:bold;white-space:nowrap">` +
    `● ${esc(b.label)}</span>`
  );
}

function infoRow(label, value) {
  return (
    `<tr><td style="padding:7px 0;color:#83848b;font-size:13px;width:90px">${esc(label)}</td>` +
    `<td style="padding:7px 0;color:#17181c;font-size:14px"><b>${esc(value)}</b></td></tr>`
  );
}

function mailHtml(d) {
  const rows = (d.checklist || [])
    .map(
      (c) =>
        `<tr>` +
        `<td style="padding:10px 12px;border-bottom:1px solid #f0f0f2;font-size:13px;color:#17181c">${esc(c.item)}</td>` +
        `<td style="padding:10px 12px;border-bottom:1px solid #f0f0f2;text-align:center">${badgeHtml(c.result)}</td>` +
        `<td style="padding:10px 12px;border-bottom:1px solid #f0f0f2;font-size:13px;color:#55565e">${esc(c.note || "—")}</td>` +
        `</tr>`
    )
    .join("");
  const feeBlock = isExemptFee(d.fee)
    ? `<div style="background:#dcfce7;border-radius:12px;padding:14px 16px;margin:18px 0;font-size:14px;color:#15803d"><b>✓ معفي من رسوم الفحص</b> — مش هتدفع حاجة على الفحص ده.</div>`
    : d.fee
      ? `<div style="background:#f4f4f6;border-radius:12px;padding:14px 16px;margin:18px 0;font-size:14px;color:#17181c">رسوم الفحص: <b>${esc(d.fee)}</b></div>`
      : "";
  const diagBlock = d.diagnosis
    ? `<div style="background:#fff7ed;border-right:4px solid #F47A20;border-radius:8px;padding:14px 16px;margin:18px 0">` +
      `<div style="font-size:13px;color:#83848b;margin-bottom:4px">التشخيص</div>` +
      `<div style="font-size:14px;color:#17181c;line-height:1.9">${esc(d.diagnosis)}</div></div>`
    : "";
  const notesBlock = d.notes
    ? `<div style="background:#f4f4f6;border-radius:8px;padding:14px 16px;margin:18px 0">` +
      `<div style="font-size:13px;color:#83848b;margin-bottom:4px">ملاحظات</div>` +
      `<div style="font-size:14px;color:#17181c;line-height:1.9">${esc(d.notes)}</div></div>`
    : "";
  const assessmentBlock = d.assessment
    ? `<div style="background:#fff7ed;border-right:4px solid #F47A20;border-radius:8px;padding:14px 16px;margin:18px 0">` +
      `<div style="font-size:13px;color:#83848b;margin-bottom:4px">رأي مساعد ماكنتوش</div>` +
      `<div style="font-size:14px;color:#17181c;line-height:1.9">${esc(d.assessment)}</div></div>`
    : "";
  const sigBlock = d.signature
    ? `<p style="font-size:13px;color:#55565e;line-height:1.9;margin:18px 0 0">توقيع العميل: <b>${esc(d.signature)}</b></p>`
    : "";
  return `<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"></head>
<body style="margin:0;font-family:Tahoma,Arial,sans-serif;background:#f4f4f6;padding:24px 12px" dir="rtl">
<div style="max-width:600px;margin:0 auto;background:#ffffff;border-radius:16px;overflow:hidden">
<div style="background:#17181c;padding:28px 28px 24px">
<div style="font-size:28px;font-weight:bold;line-height:1"><span style="color:#ffffff">Mac</span><span style="color:#F47A20">intosh</span></div>
<div style="color:#ffffff;font-size:17px;margin-top:12px">تقرير فحص جهازك</div>
<div style="margin-top:12px"><span style="display:inline-block;border:1px solid #F47A20;color:#F47A20;border-radius:999px;padding:3px 14px;font-size:13px;font-weight:bold">${esc(d.ticketRef)}</span>
<span style="color:#b9bac2;font-size:12px;margin-right:10px">${esc(d.dateAr)}</span></div>
</div>
<div style="padding:24px 28px">
<p style="font-size:15px;color:#17181c;line-height:1.9;margin:0 0 8px">أهلاً ${esc(d.customerName)}،</p>
<p style="font-size:14px;color:#55565e;line-height:1.9;margin:0 0 16px">دي نتيجة فحص جهازك في ماكنتوش:</p>
<table style="width:100%;border-collapse:collapse;background:#f4f4f6;border-radius:12px;padding:6px 14px" cellpadding="0" cellspacing="0"><tbody>
<tr><td style="padding:6px 14px">
<table style="width:100%;border-collapse:collapse"><tbody>
${infoRow("الجهاز", d.modelDisplay)}
${infoRow("الحالة", d.stage)}
${infoRow("المشكلة", d.issue || "—")}
</tbody></table>
</td></tr>
</tbody></table>
${diagBlock}
${notesBlock}
${assessmentBlock}
${rows ? `<h2 style="font-size:15px;color:#17181c;margin:22px 0 10px">نتيجة الفحص</h2>
<table style="width:100%;border-collapse:collapse;font-size:13px" cellpadding="0" cellspacing="0">
<thead><tr style="background:#17181c;color:#ffffff"><th style="text-align:start;padding:10px 12px">البند</th><th style="text-align:center;padding:10px 12px">النتيجة</th><th style="text-align:start;padding:10px 12px">ملاحظات</th></tr></thead>
<tbody>${rows}</tbody></table>` : ""}
${feeBlock}
${sigBlock}
<p style="font-size:13px;color:#55565e;line-height:1.9;margin:18px 0 0">مرفق مع الإيميل ده نسخة PDF من التقرير تقدر تحتفظ بيها أو تطبعها.</p>
<p style="font-size:13px;color:#55565e;line-height:1.9;margin:8px 0 0">لو عندك أي سؤال، تعالى فرعنا في الدقي — 73 شارع الزهراء، من الأحد للخميس، 10 الصبح لـ 8 بالليل.</p>
</div>
<div style="background:#f4f4f6;padding:16px 28px;font-size:12px;color:#83848b;text-align:center">Macintosh — 73 Zahraa Street, Dokki</div>
</div>
</body></html>`;
}

// ---------------------------------------------------------------------------
// PDF: pdfkit + reshaped/reordered Arabic + per-run font switching
// ---------------------------------------------------------------------------
const bidi = bidiFactory();

function isArabicChar(ch) {
  const c = ch.codePointAt(0);
  return (
    (c >= 0x0600 && c <= 0x06ff) ||
    (c >= 0x0750 && c <= 0x077f) ||
    (c >= 0x08a0 && c <= 0x08ff) ||
    (c >= 0xfb50 && c <= 0xfdff) ||
    (c >= 0xfe70 && c <= 0xfeff)
  );
}

// Logical Arabic -> visual order (reshape Arabic runs, then bidi-reorder).
function toVisual(logical) {
  const s = String(logical ?? "");
  if (!s) return s;
  let reshaped = "";
  let i = 0;
  while (i < s.length) {
    const arabic = isArabicChar(s[i]);
    let j = i;
    while (j < s.length && isArabicChar(s[j]) === arabic) j++;
    const run = s.slice(i, j);
    reshaped += arabic ? reshaper.convertArabic(run) : run;
    i = j;
  }
  const levels = bidi.getEmbeddingLevels(reshaped, 1); // RTL paragraph
  return bidi.getReorderedString(reshaped, levels);
}

function splitVisualRuns(visual) {
  const runs = [];
  let i = 0;
  while (i < visual.length) {
    const arabic = isArabicChar(visual[i]);
    let j = i;
    while (j < visual.length && isArabicChar(visual[j]) === arabic) j++;
    runs.push({ text: visual.slice(i, j), arabic });
    i = j;
  }
  return runs;
}

function fontFor(doc, arabic, bold, size) {
  doc
    .font(arabic ? (bold ? "ar-bold" : "ar") : bold ? "Helvetica-Bold" : "Helvetica")
    .fontSize(size);
}

function mixedWidth(doc, logical, size, bold) {
  const runs = splitVisualRuns(toVisual(logical));
  let w = 0;
  for (const run of runs) {
    fontFor(doc, run.arabic, bold, size);
    w += doc.widthOfString(run.text);
  }
  return w;
}

// Draw a single logical line, right-aligned so its end sits at rightX.
function drawMixedRight(doc, logical, rightX, y, size, opts = {}) {
  const { bold = false, color = INK } = opts;
  const runs = splitVisualRuns(toVisual(logical));
  const widths = runs.map((run) => {
    fontFor(doc, run.arabic, bold, size);
    return doc.widthOfString(run.text);
  });
  let x = rightX - widths.reduce((a, b) => a + b, 0);
  runs.forEach((run, idx) => {
    fontFor(doc, run.arabic, bold, size);
    doc.fillColor(color).text(run.text, x, y, { lineBreak: false });
    x += widths[idx];
  });
}

// Draw a single logical line starting at x (left-aligned).
function drawMixedLeft(doc, logical, x, y, size, opts = {}) {
  const { bold = false, color = INK } = opts;
  const runs = splitVisualRuns(toVisual(logical));
  let cx = x;
  for (const run of runs) {
    fontFor(doc, run.arabic, bold, size);
    doc.fillColor(color).text(run.text, cx, y, { lineBreak: false });
    cx += doc.widthOfString(run.text);
  }
  return cx - x;
}

function wrapMixed(doc, logical, maxWidth, size, bold) {
  const words = String(logical ?? "")
    .split(/\s+/)
    .filter(Boolean);
  const lines = [];
  let cur = "";
  for (const w of words) {
    const next = cur ? cur + " " + w : w;
    if (mixedWidth(doc, next, size, bold) <= maxWidth || !cur) cur = next;
    else {
      lines.push(cur);
      cur = w;
    }
  }
  if (cur) lines.push(cur);
  return lines.length ? lines : [""];
}

function drawMixedParagraph(doc, logical, rightX, y, maxWidth, size, opts = {}) {
  const lines = wrapMixed(doc, logical, maxWidth, size, !!opts.bold);
  const lh = size * 1.55;
  lines.forEach((ln, i) =>
    drawMixedRight(doc, ln, rightX, y + i * lh, size, opts)
  );
  return lines.length * lh;
}

const PAGE_W = 595.28;
const PAGE_H = 841.89;
const MARGIN = 48;
const RIGHT_X = PAGE_W - MARGIN;
const LEFT_X = MARGIN;
const CONTENT_W = PAGE_W - MARGIN * 2;
const FOOTER_Y = PAGE_H - 62;

function ensureSpace(doc, y, needed) {
  if (y + needed > FOOTER_Y - 10) {
    doc.addPage();
    return MARGIN;
  }
  return y;
}

function drawPdfHeader(doc, d) {
  doc.rect(0, 0, PAGE_W, 108).fill(INK);
  doc.font("Helvetica-Bold").fontSize(26).fillColor("#ffffff");
  const macW = doc.widthOfString("Mac");
  doc.text("Mac", LEFT_X, 32, { lineBreak: false });
  doc.fillColor(ORANGE).text("intosh", LEFT_X + macW, 32, { lineBreak: false });
  doc
    .font("Helvetica")
    .fontSize(9)
    .fillColor("#b9bac2")
    .text("SMART REPAIR EXPERIENCE", LEFT_X, 66, { lineBreak: false });
  drawMixedRight(doc, "تقرير فحص جهازك", RIGHT_X, 28, 20, {
    bold: true,
    color: "#ffffff",
  });
  doc
    .font("Helvetica-Bold")
    .fontSize(12)
    .fillColor(ORANGE)
    .text(d.ticketRef, RIGHT_X - doc.widthOfString(d.ticketRef), 60, {
      lineBreak: false,
    });
  drawMixedRight(doc, `التاريخ: ${d.dateAr}`, RIGHT_X, 82, 10.5, {
    color: "#b9bac2",
  });
}

function drawPdfSection(doc, y, title) {
  doc.rect(RIGHT_X - 8, y + 5, 8, 8).fill(ORANGE);
  drawMixedRight(doc, title, RIGHT_X - 16, y, 14, { bold: true });
  return y + 26;
}

function drawPdfMeta(doc, y, d) {
  const rows = [
    ["الجهاز", d.modelDisplay],
    ["الحالة", d.stage],
    ["المشكلة", d.issue || "—"],
    ["العميل", d.customerName],
  ];
  const size = 11.5;
  const lh = size * 1.55;
  const heights = rows.map(([, value]) => {
    const lw = mixedWidth(doc, rows[0][0], size, true);
    const vWidth = CONTENT_W - 28 - lw - 16;
    return Math.max(24, wrapMixed(doc, value, vWidth, size, false).length * lh + 8);
  });
  const h = heights.reduce((a, b) => a + b, 0) + 12;
  doc.roundedRect(LEFT_X, y, CONTENT_W, h, 10).fill("#f4f4f6");
  let cy = y + 6;
  rows.forEach(([label, value], idx) => {
    const lw = mixedWidth(doc, label, size, true);
    drawMixedRight(doc, label, RIGHT_X - 14, cy + 4, size, {
      bold: true,
      color: DIM,
    });
    const vRight = RIGHT_X - 14 - lw - 10;
    const vWidth = vRight - LEFT_X - 14;
    const lines = wrapMixed(doc, value, vWidth, size, false);
    lines.forEach((ln, i) =>
      drawMixedRight(doc, ln, vRight, cy + 4 + i * lh, size, {})
    );
    cy += heights[idx];
  });
  return y + h;
}

function drawPdfBadge(doc, label, kind, cx, cy) {
  const c = BADGE[kind] || BADGE.neutral;
  const size = 10.5;
  const tw = mixedWidth(doc, label, size, true) + 18;
  const x = cx - tw / 2;
  doc.roundedRect(x, cy - 10, tw, 20, 10).fill(c.bg);
  const textW = mixedWidth(doc, label, size, true);
  drawMixedLeft(doc, label, x + (tw - textW) / 2, cy - size / 2 - 1, size, {
    bold: true,
    color: c.fg,
  });
}

function drawPdfResults(doc, y, checklist) {
  const colItemW = 140;
  const colBadgeW = 108;
  const noteRight = RIGHT_X - colItemW - colBadgeW;
  const noteW = noteRight - LEFT_X;
  const badgeCx = RIGHT_X - colItemW - colBadgeW / 2;
  const size = 11;
  const lh = size * 1.55;

  function headerRow(hy) {
    doc.rect(LEFT_X, hy, CONTENT_W, 28).fill(INK);
    drawMixedRight(doc, "البند", RIGHT_X - 10, hy + 7, 11.5, {
      bold: true,
      color: "#ffffff",
    });
    const bLabel = "النتيجة";
    const bw = mixedWidth(doc, bLabel, 11.5, true);
    drawMixedLeft(doc, bLabel, badgeCx - bw / 2, hy + 7, 11.5, {
      bold: true,
      color: "#ffffff",
    });
    drawMixedRight(doc, "ملاحظات", noteRight - 10, hy + 7, 11.5, {
      bold: true,
      color: "#ffffff",
    });
    return hy + 28;
  }

  let cy = headerRow(y);
  checklist.forEach((c, idx) => {
    const itemLines = wrapMixed(doc, c.item, colItemW - 20, size, true);
    const noteLines = wrapMixed(doc, c.note || "—", noteW - 20, size, false);
    const rowH = Math.max(itemLines.length, noteLines.length, 1) * lh + 14;
    cy = ensureSpace(doc, cy, rowH);
    if (cy === MARGIN) cy = headerRow(cy); // new page: repeat header
    if (idx % 2 === 1) doc.rect(LEFT_X, cy, CONTENT_W, rowH).fill("#fafafa");
    doc
      .moveTo(LEFT_X, cy + rowH)
      .lineTo(RIGHT_X, cy + rowH)
      .strokeColor("#ececf0")
      .lineWidth(0.7)
      .stroke();
    itemLines.forEach((ln, i) =>
      drawMixedRight(doc, ln, RIGHT_X - 10, cy + 7 + i * lh, size, { bold: true })
    );
    const b = badgeFor(c.result);
    drawPdfBadge(doc, b.label, b.kind, badgeCx, cy + rowH / 2);
    noteLines.forEach((ln, i) =>
      drawMixedRight(doc, ln, noteRight - 10, cy + 7 + i * lh, size, { color: DIM })
    );
    cy += rowH;
  });
  return cy;
}

function drawPdfFee(doc, y, d) {
  if (isExemptFee(d.fee)) {
    const h = 40;
    doc.roundedRect(LEFT_X, y, CONTENT_W, h, 10).fill("#dcfce7");
    drawMixedRight(
      doc,
      "معفي من رسوم الفحص — مش هتدفع حاجة على الفحص ده",
      RIGHT_X - 14,
      y + 12,
      12,
      { bold: true, color: "#15803d" }
    );
    return y + h;
  }
  if (!d.fee) return y;
  const h = 40;
  doc.roundedRect(LEFT_X, y, CONTENT_W, h, 10).fill("#f4f4f6");
  drawMixedRight(doc, `رسوم الفحص: ${d.fee}`, RIGHT_X - 14, y + 12, 12, {
    bold: true,
  });
  return y + h;
}

function drawPdfFooter(doc) {
  doc
    .moveTo(LEFT_X, FOOTER_Y)
    .lineTo(RIGHT_X, FOOTER_Y)
    .strokeColor("#d9d9de")
    .lineWidth(0.7)
    .stroke();
  drawMixedRight(doc, BRANCH_LINE, RIGHT_X, FOOTER_Y + 10, 10, { color: MUTE });
  doc
    .font("Helvetica")
    .fontSize(9)
    .fillColor(MUTE)
    .text("Macintosh — 73 Zahraa Street, Dokki", LEFT_X, FOOTER_Y + 26, {
      lineBreak: false,
    });
}

function buildReportPdf(d) {
  return new Promise((resolve, reject) => {
    try {
      const doc = new PDFDocument({
        size: "A4",
        margin: 0,
        info: { Title: `Macintosh report ${d.ticketRef}`, Author: "Macintosh" },
      });
      const chunks = [];
      doc.on("data", (c) => chunks.push(c));
      doc.on("end", () => resolve(Buffer.concat(chunks)));
      doc.on("error", reject);
      doc.registerFont("ar", FONT_AR);
      doc.registerFont("ar-bold", FONT_AR_BOLD);

      drawPdfHeader(doc, d);
      let y = 132;
      y = drawPdfSection(doc, y, "بيانات الجهاز");
      y = drawPdfMeta(doc, y + 2, d) + 18;
      if (d.diagnosis) {
        y = ensureSpace(doc, y, 60);
        y = drawPdfSection(doc, y, "التشخيص");
        y += drawMixedParagraph(doc, d.diagnosis, RIGHT_X, y + 2, CONTENT_W, 12, {}) + 18;
      }
      if (d.notes) {
        y = ensureSpace(doc, y, 60);
        y = drawPdfSection(doc, y, "ملاحظات");
        y += drawMixedParagraph(doc, d.notes, RIGHT_X, y + 2, CONTENT_W, 12, {}) + 18;
      }
      if (d.assessment) {
        y = ensureSpace(doc, y, 60);
        y = drawPdfSection(doc, y, "رأي مساعد ماكنتوش");
        y += drawMixedParagraph(doc, d.assessment, RIGHT_X, y + 2, CONTENT_W, 12, {}) + 18;
      }
      y = ensureSpace(doc, y, 90);
      y = drawPdfSection(doc, y, "نتيجة الفحص");
      y = drawPdfResults(doc, y + 2, d.checklist || []) + 18;
      y = ensureSpace(doc, y, 60);
      y = drawPdfFee(doc, y, d);
      if (d.signature) {
        y = ensureSpace(doc, y, 40);
        drawMixedRight(doc, `توقيع العميل: ${d.signature}`, RIGHT_X, y + 6, 12, {
          bold: true,
        });
      }
      drawPdfFooter(doc);
      doc.end();
    } catch (e) {
      reject(e);
    }
  });
}

// Exported for local tests (harness imports it to render a sample PDF).
export { buildReportPdf, badgeFor, mailHtml };

// ---------------------------------------------------------------------------
// Handler
// ---------------------------------------------------------------------------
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
    modelYear: body.modelYear ? cleanStr(String(body.modelYear), 10) : "",
    modelDisplay:
      (cleanStr(body.model, 200) || "—") +
      (body.modelYear ? " — " + cleanStr(String(body.modelYear), 10) : ""),
    stage: cleanStr(body.stage, 200) || "—",
    issue: cleanStr(body.issue, 1000),
    diagnosis: cleanStr(body.diagnosis, 2000),
    fee: cleanStr(body.fee, 200),
    notes: cleanStr(body.notes, 2000),
    signature: cleanStr(body.signature, 200),
    checklist: Array.isArray(body.checklist)
      ? body.checklist.slice(0, 60).map((c) => ({
          item: cleanStr(c?.item, 200),
          result: cleanStr(c?.result, 100),
          note: cleanStr(c?.note, 500),
        }))
      : [],
    dateAr: dateAr(),
  };

  const gmailUser = process.env.GMAIL_USER;
  const gmailPass = process.env.GMAIL_APP_PASSWORD;
  if (!gmailUser || !gmailPass) {
    console.error("[send-report] Gmail env vars are not configured");
    return sendJson(res, 503, { ok: false, error: "email_not_configured" });
  }

  let pdfBuffer;
  try {
    pdfBuffer = await buildReportPdf(d);
  } catch (err) {
    console.error("[send-report] PDF build failed:", err?.message);
    return sendJson(res, 502, { ok: false, error: "pdf_failed" });
  }

  const resultsText = (d.checklist || [])
    .map((c) => `- ${c.item}: ${c.result}${c.note ? ` (${c.note})` : ""}`)
    .join("\n");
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
        `أهلاً ${d.customerName}،\n\nدي نتيجة فحص جهازك ${d.modelDisplay} في ماكنتوش (${d.ticketRef}):\n` +
        `الحالة: ${d.stage}\nالمشكلة: ${d.issue || "—"}\n` +
        (d.diagnosis ? `التشخيص: ${d.diagnosis}\n` : "") +
        (d.notes ? `ملاحظات: ${d.notes}\n` : "") +
        (d.signature ? `توقيع العميل: ${d.signature}\n` : "") +
        (d.fee ? `رسوم الفحص: ${d.fee}\n` : "") +
        (resultsText ? `\nنتيجة الفحص:\n${resultsText}\n` : "") +
        `\nمرفق مع الإيميل ده نسخة PDF من التقرير.\n\nفرعنا في الدقي — 73 شارع الزهراء، من الأحد للخميس، 10 الصبح لـ 8 بالليل.`,
      html: mailHtml(d),
      attachments: [
        {
          filename: `Macintosh-Report-${d.ticketRef}.pdf`,
          content: pdfBuffer,
          contentType: "application/pdf",
        },
      ],
    });
  } catch (err) {
    console.error("[send-report] SMTP send failed:", err?.message);
    return sendJson(res, 502, { ok: false, error: "send_failed" });
  }
  return sendJson(res, 200, {
    ok: true,
    sentTo: d.to,
    ticketRef: d.ticketRef,
    pdfAttached: true,
  });
}
