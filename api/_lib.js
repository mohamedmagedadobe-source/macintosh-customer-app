// Shared helpers for the Macintosh customer-app email OTP endpoints.
// No database: the signed token itself carries the code hash + expiry.
// Secrets come ONLY from environment variables — never hard-code them here.
import crypto from "node:crypto";

const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
export const CODE_TTL_SECONDS = 600; // 10 minutes
export const RESEND_MIN_SECONDS = 30;
export const MAX_SENDS_PER_HOUR = 5;

// HMAC secret. Set OTP_SECRET in Vercel env vars for stable tokens across
// deploys/restarts. If it is missing we fall back to an ephemeral secret
// generated at cold start (outstanding tokens then die on restart).
let cachedSecret = null;
export function getSecret() {
  if (cachedSecret) return cachedSecret;
  if (process.env.OTP_SECRET) {
    cachedSecret = process.env.OTP_SECRET;
  } else {
    console.warn("[otp] OTP_SECRET is not set — using an ephemeral secret");
    cachedSecret = crypto.randomBytes(32).toString("hex");
  }
  return cachedSecret;
}

function b64url(buf) {
  return Buffer.from(buf).toString("base64url");
}
function unb64url(str) {
  return Buffer.from(str, "base64url");
}

export function signToken(payload) {
  const body = b64url(JSON.stringify(payload));
  const sig = b64url(
    crypto.createHmac("sha256", getSecret()).update(body).digest()
  );
  return `${body}.${sig}`;
}

export function verifyToken(token) {
  if (typeof token !== "string") return null;
  const parts = token.split(".");
  if (parts.length !== 2) return null;
  const [body, sig] = parts;
  const expected = b64url(
    crypto.createHmac("sha256", getSecret()).update(body).digest()
  );
  const a = Buffer.from(sig);
  const b = Buffer.from(expected);
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) return null;
  try {
    return JSON.parse(unb64url(body).toString("utf8"));
  } catch {
    return null;
  }
}

export function hashCode(email, code) {
  return crypto
    .createHmac("sha256", getSecret())
    .update(`${email.toLowerCase()}:${code}`)
    .digest("hex");
}

export function isValidEmail(email) {
  return typeof email === "string" && EMAIL_RE.test(email.trim());
}

// Best-effort in-memory rate limiting (per email address).
// Vercel functions are stateless across instances, so this is a soft guard;
// the 10-minute token expiry + 6-digit code are the real protections.
const sends = new Map(); // email -> { count, windowStart, lastSent }
export function rateLimitCheck(email) {
  const now = Date.now();
  const key = email.toLowerCase();
  const rec = sends.get(key);
  if (!rec) {
    sends.set(key, { count: 1, windowStart: now, lastSent: now });
    return { ok: true };
  }
  if (now - rec.windowStart > 3600_000) {
    sends.set(key, { count: 1, windowStart: now, lastSent: now });
    return { ok: true };
  }
  if (now - rec.lastSent < RESEND_MIN_SECONDS * 1000) {
    return { ok: false, error: "too_soon", retryAfter: RESEND_MIN_SECONDS };
  }
  if (rec.count >= MAX_SENDS_PER_HOUR) {
    return { ok: false, error: "too_many", retryAfter: 3600 };
  }
  rec.count += 1;
  rec.lastSent = now;
  return { ok: true };
}

export const MAX_BODY_CHARS = 300_000; // covers the 200k ticket payload + wrapper

export function readJson(req) {
  return new Promise((resolve) => {
    let raw = "";
    let settled = false;
    const done = (value) => {
      if (settled) return;
      settled = true;
      resolve(value);
    };
    req.on("data", (c) => {
      if (settled) return;
      raw += c;
      if (raw.length > MAX_BODY_CHARS) {
        // Flag it on the request so the handler can answer 413 instead
        // of a generic bad_json — then stop reading.
        req.bodyTooLarge = true;
        req.destroy();
        done(null);
      }
    });
    req.on("end", () => {
      try {
        done(JSON.parse(raw || "{}"));
      } catch {
        done(null);
      }
    });
    // A destroyed / errored stream never emits 'end' — resolve instead
    // of leaving the handler hanging until the function times out.
    req.on("close", () => done(null));
    req.on("error", () => done(null));
  });
}

export function sendJson(res, status, obj) {
  res.statusCode = status;
  res.setHeader("Content-Type", "application/json; charset=utf-8");
  res.end(JSON.stringify(obj));
}

export function methodGuard(req, res) {
  if (req.method !== "POST") {
    res.setHeader("Allow", "POST");
    sendJson(res, 405, { ok: false, error: "method_not_allowed" });
    return false;
  }
  return true;
}
