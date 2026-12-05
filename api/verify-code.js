// POST /api/verify-code  { token, code }
// Checks the 6-digit code against the signed token issued by /api/send-code.
// No database: the token carries the code hash + expiry, verified with HMAC.
// On success returns a short-lived verifiedToken the client can use as proof
// that this email was verified (e.g. to allow the reset-password screen).
import {
  hashCode,
  methodGuard,
  readJson,
  sendJson,
  signToken,
  verifyToken,
} from "./_lib.js";

export default async function handler(req, res) {
  if (!methodGuard(req, res)) return;
  const body = await readJson(req);
  if (!body) return sendJson(res, 400, { ok: false, error: "bad_json" });

  const token = String(body.token || "");
  const code = String(body.code || "").replace(/\D/g, "");
  if (!token || code.length !== 6) {
    return sendJson(res, 400, { ok: false, error: "invalid_input" });
  }

  const payload = verifyToken(token);
  if (!payload || payload.codeHash == null || !payload.email) {
    return sendJson(res, 400, { ok: false, error: "invalid_token" });
  }
  if (payload.exp * 1000 < Date.now()) {
    return sendJson(res, 400, { ok: false, error: "expired" });
  }
  // Timing-safe compare of the code hash.
  const expected = Buffer.from(payload.codeHash);
  const actual = Buffer.from(hashCode(payload.email, code));
  const ok =
    expected.length === actual.length &&
    (await import("node:crypto")).timingSafeEqual(expected, actual);
  if (!ok) {
    return sendJson(res, 400, { ok: false, error: "wrong_code" });
  }

  // Proof of verification, valid 10 more minutes (for the reset screen).
  const verifiedToken = signToken({
    email: payload.email,
    purpose: payload.purpose,
    verified: true,
    exp: Math.floor(Date.now() / 1000) + 600,
  });
  return sendJson(res, 200, {
    ok: true,
    email: payload.email,
    purpose: payload.purpose,
    verifiedToken,
  });
}
