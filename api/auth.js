// Server-side customer accounts for the Macintosh customer app.
// Before this, accounts lived ONLY in the browser's localStorage
// (mc-customer-db-v1), so an account created on the Mac did not exist
// on the iPhone — sign-in there said "no account with this email".
// Now accounts live in Turso (the same macintosh-tickets database
// that already backs /api/tickets), so one email + password signs in
// from any device or browser.
//
// Tables (created automatically on first use):
//   accounts(id INTEGER PK, email TEXT UNIQUE, name TEXT, phone TEXT,
//            password_hash TEXT /* scrypt, never plain text */,
//            provider TEXT /* 'email' | 'google' */,
//            password_set INTEGER /* 0 = migrated legacy account whose
//              password was never stored locally, so the first
//              email+password login claims/sets it */,
//            created_at TEXT)
//   sessions(token TEXT PK, email TEXT, created_at TEXT, expires_at TEXT)
//   deleted_accounts(email TEXT PK, deleted_at TEXT /* tombstone so
//     other devices learn the account was deleted */)
//
// Actions (?action=, all JSON):
//   POST register       {email,name,phone,password,verifiedToken}
//                       — verifiedToken is the proof returned by
//                       /api/verify-code (purpose "register"); the OTP
//                       stays the gate for registration. Duplicate
//                       email -> 409 email_exists.
//   POST login          {email,password} -> {token, account}
//                       — a migrated account with password_set=0
//                       accepts the typed password as its new password
//                       on first login (the local app never stored
//                       passwords, so there is nothing to compare
//                       against until the owner types one).
//   GET  me             Authorization: Bearer <token> (or ?token=)
//                       -> {account}. Unknown/expired token -> 401.
//                       Token gone + email in deleted_accounts ->
//                       410 account_deleted.
//   POST logout         {token} -> session deleted.
//   POST delete         {token} -> account + all its sessions +
//                       its Turso tickets deleted, tombstone written.
//   POST reset-password {email,newPassword,verifiedToken}
//                       — verifiedToken purpose "recover"; all
//                       sessions for the email are revoked.
//   POST change-password {token,currentPassword,newPassword}
//                       — signed-in password change: the session
//                       token proves who you are, the current
//                       password must match. Other sessions for the
//                       email are revoked; the current one stays.
//   POST social         {email,name,idToken} — Google sign-in.
//                       The Google ID token is verified against
//                       Google's tokeninfo endpoint; only an EXISTING
//                       server account can sign in this way (a new
//                       account still needs OTP registration).
//   POST migrate        {accounts:[{email,name,phone}, ...]} or a single
//                       {email,name,phone} — one-time automatic
//                       migration of legacy LOCAL accounts (the app
//                       never stored their passwords, so a migrated
//                       account starts with password_set=0 and the
//                       first login sets the password). Each account
//                       is upserted on its own (INSERT OR IGNORE, so
//                       parallel migrations can never crash on a
//                       UNIQUE constraint) and answered per account:
//                       {email, status:"migrated"|"exists"|"failed",
//                       reason?, token?, account?}. A session token
//                       is returned only for an account this request
//                       just created — never for an existing one.
//                       Repeating the same request is safe
//                       (idempotent). Set env MIGRATION_ENABLED=0
//                       in Vercel to close this endpoint once the
//                       legacy accounts have migrated.
//
// Env vars (set in Vercel, never in code):
//   TURSO_DATABASE_URL / TURSO_AUTH_TOKEN — same as /api/tickets.
//   OTP_SECRET — same HMAC secret as the OTP endpoints.
// If Turso is not configured the endpoint answers 503
// auth_not_configured and the app keeps working on local accounts.
// Passwords are hashed with Node's built-in crypto.scrypt — no new
// dependencies.
import crypto from "node:crypto";
import { isValidEmail, readJson, sendJson, verifyToken } from "./_lib.js";

const SESSION_TTL_DAYS = 30;
const GOOGLE_CLIENT_ID =
  "543315964288-pn1284rd7f93ql80ph4vjra079ss2loo.apps.googleusercontent.com";
// Public OAuth client ID (not a secret) — used only to check the `aud`
// claim of a Google ID token during social sign-in.

let clientPromise = null;
function getClient() {
  if (clientPromise) return clientPromise;
  const url = process.env.TURSO_DATABASE_URL;
  const token = process.env.TURSO_AUTH_TOKEN;
  if (!url) {
    clientPromise = Promise.resolve(null);
    return clientPromise;
  }
  const needsToken = !url.startsWith("file:");
  if (needsToken && !token) {
    clientPromise = Promise.resolve(null);
    return clientPromise;
  }
  clientPromise = (async () => {
    try {
      const libsql = await import("@libsql/client").catch(function () {
        console.error("[auth] @libsql/client is not installed");
        return null;
      });
      if (!libsql || typeof libsql.createClient !== "function") {
        clientPromise = null;
        return null;
      }
      const client = libsql.createClient(
        token ? { url, authToken: token } : { url }
      );
      await client.execute(
        `CREATE TABLE IF NOT EXISTS accounts (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          email TEXT NOT NULL UNIQUE,
          name TEXT NOT NULL,
          phone TEXT,
          password_hash TEXT,
          provider TEXT NOT NULL DEFAULT 'email',
          password_set INTEGER NOT NULL DEFAULT 1,
          created_at TEXT NOT NULL
        )`
      );
      await client.execute(
        `CREATE TABLE IF NOT EXISTS sessions (
          token TEXT PRIMARY KEY,
          email TEXT NOT NULL,
          created_at TEXT NOT NULL,
          expires_at TEXT NOT NULL
        )`
      );
      await client.execute(
        `CREATE TABLE IF NOT EXISTS deleted_accounts (
          email TEXT PRIMARY KEY,
          deleted_at TEXT NOT NULL
        )`
      );
      return client;
    } catch (err) {
      console.error("[auth] Turso connect failed:", err?.message);
      clientPromise = null;
      return null;
    }
  })();
  return clientPromise;
}

function cleanStr(v, max = 500) {
  return typeof v === "string" ? v.slice(0, max) : "";
}

function publicAccount(row) {
  return {
    id: row.id,
    email: row.email,
    name: row.name,
    phone: row.phone || "",
    provider: row.provider || "email",
    passwordSet: row.password_set === 1,
    createdAt: row.created_at,
  };
}

// ---- Password hashing (Node built-in scrypt, no new dependency) ----
// Stored format: scrypt$v1$<salt hex>$<hash hex>
function hashPassword(password) {
  const salt = crypto.randomBytes(16);
  const hash = crypto.scryptSync(password, salt, 64, {
    N: 16384,
    r: 8,
    p: 1,
  });
  return `scrypt$v1$${salt.toString("hex")}$${hash.toString("hex")}`;
}

function verifyPassword(password, stored) {
  try {
    if (typeof stored !== "string") return false;
    const parts = stored.split("$");
    if (parts.length !== 4 || parts[0] !== "scrypt" || parts[1] !== "v1")
      return false;
    const salt = Buffer.from(parts[2], "hex");
    const expected = Buffer.from(parts[3], "hex");
    const actual = crypto.scryptSync(password, salt, 64, {
      N: 16384,
      r: 8,
      p: 1,
    });
    return (
      expected.length === actual.length &&
      crypto.timingSafeEqual(expected, actual)
    );
  } catch {
    return false;
  }
}

function passwordStrong(p) {
  return (
    typeof p === "string" && p.length >= 8 && /[A-Za-z]/.test(p) && /\d/.test(p)
  );
}

async function createSession(client, email) {
  const token = crypto.randomBytes(32).toString("hex");
  const now = new Date();
  const expires = new Date(now.getTime() + SESSION_TTL_DAYS * 86400_000);
  await client.execute({
    sql: "INSERT INTO sessions (token, email, created_at, expires_at) VALUES (?, ?, ?, ?)",
    args: [token, email, now.toISOString(), expires.toISOString()],
  });
  return token;
}

async function findAccount(client, email) {
  const out = await client.execute({
    sql: "SELECT * FROM accounts WHERE email = ? LIMIT 1",
    args: [email],
  });
  return out.rows[0] || null;
}

async function findSession(client, token) {
  const out = await client.execute({
    sql: "SELECT * FROM sessions WHERE token = ? LIMIT 1",
    args: [token],
  });
  return out.rows[0] || null;
}

function bearerToken(req) {
  const h = req.headers && req.headers.authorization;
  if (typeof h === "string" && h.toLowerCase().startsWith("bearer ")) {
    return h.slice(7).trim();
  }
  return "";
}

// Best-effort in-memory failed-login limiter (per email). Vercel
// functions are stateless across instances, so this is a soft guard;
// the scrypt cost + 30-day tokens are the real protections.
const failedLogins = new Map(); // email -> { count, windowStart }
function loginRateLimit(email) {
  const now = Date.now();
  const rec = failedLogins.get(email);
  if (!rec || now - rec.windowStart > 15 * 60_000) {
    failedLogins.set(email, { count: 0, windowStart: now });
    return { ok: true };
  }
  if (rec.count >= 10) return { ok: false };
  return { ok: true };
}
function loginFailed(email) {
  const rec = failedLogins.get(email);
  if (rec) rec.count += 1;
}
function loginSucceeded(email) {
  failedLogins.delete(email);
}

function checkVerifiedToken(verifiedToken, email, purpose) {
  if (typeof verifiedToken !== "string" || !verifiedToken) return false;
  const payload = verifyToken(verifiedToken);
  if (!payload || payload.verified !== true) return false;
  if (payload.purpose !== purpose) return false;
  if ((payload.email || "").toLowerCase() !== email) return false;
  if (payload.exp * 1000 < Date.now()) return false;
  return true;
}

async function verifyGoogleIdToken(idToken, email) {
  // Verify the Google ID token with Google's tokeninfo endpoint.
  // Returns true only when Google says the token belongs to this
  // email, the email is verified, and the audience is our client ID.
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), 5000);
  try {
    const res = await fetch(
      `https://oauth2.googleapis.com/tokeninfo?id_token=${encodeURIComponent(idToken)}`,
      { signal: ctrl.signal }
    );
    if (!res.ok) return false;
    const info = await res.json();
    return (
      (info.email || "").toLowerCase() === email &&
      info.email_verified === "true" &&
      info.aud === GOOGLE_CLIENT_ID
    );
  } catch {
    return null; // network/verification service unreachable — caller decides
  } finally {
    clearTimeout(timer);
  }
}

export default async function handler(req, res) {
  const url = new URL(req.url || "/api/auth", "http://localhost");
  const action = url.searchParams.get("action") || "";

  // ---- GET /api/auth?action=me ----
  if (action === "me") {
    if (req.method !== "GET") {
      res.setHeader("Allow", "GET");
      return sendJson(res, 405, { ok: false, error: "method_not_allowed" });
    }
    const token =
      bearerToken(req) || url.searchParams.get("token") || "";
    const emailHint = (url.searchParams.get("email") || "")
      .trim()
      .toLowerCase();
    if (!token) return sendJson(res, 401, { ok: false, error: "no_token" });
    const client = await getClient();
    if (!client)
      return sendJson(res, 503, {
        ok: false,
        error: "auth_not_configured",
        configured: false,
      });
    try {
      const session = await findSession(client, token);
      if (!session) {
        // The session is gone. If the account itself was deleted, the
        // client needs to know (410) so it can purge its local copy
        // instead of just treating this as an expired session.
        if (emailHint) {
          const tomb = await client.execute({
            sql: "SELECT email FROM deleted_accounts WHERE email = ? LIMIT 1",
            args: [emailHint],
          });
          if (tomb.rows.length) {
            return sendJson(res, 410, {
              ok: false,
              error: "account_deleted",
            });
          }
        }
        return sendJson(res, 401, { ok: false, error: "unauthorized" });
      }
      if (new Date(session.expires_at).getTime() < Date.now()) {
        await client.execute({
          sql: "DELETE FROM sessions WHERE token = ?",
          args: [token],
        });
        return sendJson(res, 401, { ok: false, error: "expired" });
      }
      const account = await findAccount(client, session.email);
      if (!account) {
        return sendJson(res, 410, { ok: false, error: "account_deleted" });
      }
      return sendJson(res, 200, { ok: true, account: publicAccount(account) });
    } catch (err) {
      console.error("[auth] me failed:", err?.message);
      return sendJson(res, 502, { ok: false, error: "auth_unavailable" });
    }
  }

  if (req.method !== "POST") {
    res.setHeader("Allow", "GET, POST");
    return sendJson(res, 405, { ok: false, error: "method_not_allowed" });
  }

  const body = await readJson(req);
  if (!body) {
    if (req.bodyTooLarge)
      return sendJson(res, 413, { ok: false, error: "payload_too_large" });
    return sendJson(res, 400, { ok: false, error: "bad_json" });
  }

  const client = await getClient();
  if (!client) {
    return sendJson(res, 503, {
      ok: false,
      error: "auth_not_configured",
      configured: false,
    });
  }

  try {
    // ---- POST ?action=register ----
    if (action === "register") {
      const email = cleanStr(body.email, 200).trim().toLowerCase();
      const name = cleanStr(body.name, 200).trim();
      const phone = cleanStr(body.phone, 50).trim();
      const password = String(body.password || "");
      if (!isValidEmail(email) || name.length < 2 || !passwordStrong(password)) {
        return sendJson(res, 400, { ok: false, error: "invalid_input" });
      }
      if (!checkVerifiedToken(body.verifiedToken, email, "register")) {
        return sendJson(res, 400, { ok: false, error: "not_verified" });
      }
      const existing = await findAccount(client, email);
      if (existing) {
        return sendJson(res, 409, { ok: false, error: "email_exists" });
      }
      const now = new Date().toISOString();
      const inserted = await client.execute({
        sql: "INSERT INTO accounts (email, name, phone, password_hash, provider, password_set, created_at) VALUES (?, ?, ?, ?, 'email', 1, ?) RETURNING id",
        args: [email, name, phone, hashPassword(password), now],
      });
      const account = await findAccount(client, email);
      const token = await createSession(client, email);
      return sendJson(res, 200, {
        ok: true,
        token,
        account: publicAccount(account),
        id: inserted.rows[0] ? inserted.rows[0].id : account.id,
      });
    }

    // ---- POST ?action=login ----
    if (action === "login") {
      const email = cleanStr(body.email, 200).trim().toLowerCase();
      const password = String(body.password || "");
      if (!isValidEmail(email) || !password) {
        return sendJson(res, 400, { ok: false, error: "invalid_input" });
      }
      const limit = loginRateLimit(email);
      if (!limit.ok) {
        return sendJson(res, 429, { ok: false, error: "too_many_attempts" });
      }
      const account = await findAccount(client, email);
      if (!account) {
        loginFailed(email);
        return sendJson(res, 404, { ok: false, error: "no_account" });
      }
      if (account.password_set === 0) {
        // Migrated legacy account: the local app never stored a
        // password, so the first email+password login claims the
        // typed password as the account password.
        if (!passwordStrong(password)) {
          loginFailed(email);
          return sendJson(res, 400, { ok: false, error: "weak_password" });
        }
        await client.execute({
          sql: "UPDATE accounts SET password_hash = ?, password_set = 1 WHERE email = ?",
          args: [hashPassword(password), email],
        });
        loginSucceeded(email);
        const token = await createSession(client, email);
        const fresh = await findAccount(client, email);
        return sendJson(res, 200, {
          ok: true,
          token,
          account: publicAccount(fresh),
          passwordClaimed: true,
        });
      }
      if (!account.password_hash || !verifyPassword(password, account.password_hash)) {
        loginFailed(email);
        return sendJson(res, 401, { ok: false, error: "wrong_password" });
      }
      loginSucceeded(email);
      const token = await createSession(client, email);
      return sendJson(res, 200, {
        ok: true,
        token,
        account: publicAccount(account),
      });
    }

    // ---- POST ?action=logout ----
    if (action === "logout") {
      const token = String(body.token || bearerToken(req) || "");
      if (token) {
        await client.execute({
          sql: "DELETE FROM sessions WHERE token = ?",
          args: [token],
        });
      }
      return sendJson(res, 200, { ok: true });
    }

    // ---- POST ?action=delete ----
    if (action === "delete") {
      const token = String(body.token || bearerToken(req) || "");
      if (!token) return sendJson(res, 401, { ok: false, error: "no_token" });
      const session = await findSession(client, token);
      if (!session) {
        return sendJson(res, 401, { ok: false, error: "unauthorized" });
      }
      const email = session.email;
      const now = new Date().toISOString();
      await client.execute({
        sql: "DELETE FROM sessions WHERE email = ?",
        args: [email],
      });
      // The tickets table is owned by /api/tickets — it may not exist
      // yet if no ticket was ever pushed. Best-effort cleanup only:
      // if there is no table there is nothing to delete.
      try {
        await client.execute({
          sql: "DELETE FROM tickets WHERE customer_email = ?",
          args: [email],
        });
      } catch (e) {
        console.warn("[auth] ticket cleanup skipped:", e?.message);
      }
      await client.execute({
        sql: "DELETE FROM accounts WHERE email = ?",
        args: [email],
      });
      await client.execute({
        sql: "INSERT OR REPLACE INTO deleted_accounts (email, deleted_at) VALUES (?, ?)",
        args: [email, now],
      });
      return sendJson(res, 200, { ok: true, deleted: email });
    }

    // ---- POST ?action=reset-password ----
    if (action === "reset-password") {
      const email = cleanStr(body.email, 200).trim().toLowerCase();
      const newPassword = String(body.newPassword || "");
      if (!isValidEmail(email) || !passwordStrong(newPassword)) {
        return sendJson(res, 400, { ok: false, error: "invalid_input" });
      }
      if (!checkVerifiedToken(body.verifiedToken, email, "recover")) {
        return sendJson(res, 400, { ok: false, error: "not_verified" });
      }
      const account = await findAccount(client, email);
      if (!account) {
        return sendJson(res, 404, { ok: false, error: "no_account" });
      }
      await client.execute({
        sql: "UPDATE accounts SET password_hash = ?, password_set = 1 WHERE email = ?",
        args: [hashPassword(newPassword), email],
      });
      // Revoke every session: the old password must stop working.
      await client.execute({
        sql: "DELETE FROM sessions WHERE email = ?",
        args: [email],
      });
      return sendJson(res, 200, { ok: true });
    }

    // ---- POST ?action=change-password (signed-in, from Privacy) ----
    if (action === "change-password") {
      const token = String(body.token || bearerToken(req) || "");
      const currentPassword = String(body.currentPassword || "");
      const newPassword = String(body.newPassword || "");
      if (!token || !currentPassword || !passwordStrong(newPassword)) {
        return sendJson(res, 400, { ok: false, error: "invalid_input" });
      }
      const session = await findSession(client, token);
      if (!session) {
        return sendJson(res, 401, { ok: false, error: "unauthorized" });
      }
      if (new Date(session.expires_at).getTime() < Date.now()) {
        await client.execute({
          sql: "DELETE FROM sessions WHERE token = ?",
          args: [token],
        });
        return sendJson(res, 401, { ok: false, error: "expired" });
      }
      const account = await findAccount(client, session.email);
      if (!account) {
        return sendJson(res, 410, { ok: false, error: "account_deleted" });
      }
      if (!account.password_hash) {
        // Google account with no password set — it has nothing to
        // verify against; the owner resets via the OTP flow instead.
        return sendJson(res, 400, { ok: false, error: "no_password" });
      }
      if (!verifyPassword(currentPassword, account.password_hash)) {
        return sendJson(res, 401, { ok: false, error: "wrong_password" });
      }
      await client.execute({
        sql: "UPDATE accounts SET password_hash = ?, password_set = 1 WHERE email = ?",
        args: [hashPassword(newPassword), session.email],
      });
      // Revoke every OTHER session; the one making this call stays valid.
      await client.execute({
        sql: "DELETE FROM sessions WHERE email = ? AND token != ?",
        args: [session.email, token],
      });
      return sendJson(res, 200, { ok: true });
    }

    // ---- POST ?action=social (Google sign-in) ----
    if (action === "social") {
      const email = cleanStr(body.email, 200).trim().toLowerCase();
      const name = cleanStr(body.name, 200).trim();
      const idToken = String(body.idToken || "");
      if (!isValidEmail(email) || !idToken) {
        return sendJson(res, 400, { ok: false, error: "invalid_input" });
      }
      const verified = await verifyGoogleIdToken(idToken, email);
      if (verified === null) {
        return sendJson(res, 502, {
          ok: false,
          error: "verification_unavailable",
        });
      }
      if (!verified) {
        return sendJson(res, 401, { ok: false, error: "invalid_google_token" });
      }
      const account = await findAccount(client, email);
      if (!account) {
        // Social sign-in never creates an account — registration
        // still needs the OTP flow. The client shows "create an
        // account first", exactly as before.
        return sendJson(res, 404, { ok: false, error: "no_account" });
      }
      const token = await createSession(client, email);
      return sendJson(res, 200, {
        ok: true,
        token,
        account: publicAccount(account),
        name: name || account.name,
      });
    }

    // ---- POST ?action=migrate (legacy local accounts) ----
    // One request may carry a batch {accounts:[...]} (what the app
    // sends on boot) or a single legacy account {email,name,phone}
    // (old clients). Every account is processed ON ITS OWN inside
    // its own try/catch and answered per account — one existing or
    // failed account can never fail the whole request, and repeating
    // the same request is safe (idempotent).
    //
    // The upsert is a single atomic INSERT OR IGNORE: the old
    // check-then-insert (findAccount, then INSERT) raced when boot
    // migration and a sign-in migration ran in parallel for the same
    // email — both found nothing, both inserted, and the second one
    // crashed the whole request with UNIQUE constraint failed. Now
    // the second insert is simply ignored and reported as "exists".
    if (action === "migrate") {
      if (process.env.MIGRATION_ENABLED === "0") {
        return sendJson(res, 403, { ok: false, error: "migration_disabled" });
      }
      const isBatch =
        Array.isArray(body.accounts) && body.accounts.length > 0;
      const list = isBatch
        ? body.accounts
        : [{ email: body.email, name: body.name, phone: body.phone }];
      if (!isBatch) {
        const email = cleanStr(body.email, 200).trim().toLowerCase();
        const name = cleanStr(body.name, 200).trim();
        if (!isValidEmail(email) || name.length < 2) {
          return sendJson(res, 400, { ok: false, error: "invalid_input" });
        }
      }
      const results = [];
      for (const item of list) {
        const email = cleanStr(item && item.email, 200)
          .trim()
          .toLowerCase();
        const name = cleanStr(item && item.name, 200).trim();
        const phone = cleanStr(item && item.phone, 50).trim();
        if (!isValidEmail(email) || name.length < 2) {
          results.push({
            email: email || "",
            status: "failed",
            reason: "invalid_input",
          });
          continue;
        }
        try {
          // A deleted account stays deleted: migration must not bring
          // it back (the owner re-registers via OTP if they want it again).
          const tomb = await client.execute({
            sql: "SELECT email FROM deleted_accounts WHERE email = ? LIMIT 1",
            args: [email],
          });
          if (tomb.rows.length) {
            results.push({
              email,
              status: "failed",
              reason: "account_deleted",
            });
            continue;
          }
          const now = new Date().toISOString();
          const inserted = await client.execute({
            sql: "INSERT OR IGNORE INTO accounts (email, name, phone, password_hash, provider, password_set, created_at) VALUES (?, ?, ?, NULL, 'email', 0, ?)",
            args: [email, name, phone, now],
          });
          const account = await findAccount(client, email);
          if (!account) {
            results.push({
              email,
              status: "failed",
              reason: "migrate_failed",
            });
            continue;
          }
          if (inserted.rowsAffected === 1) {
            // Newly created only: a session token is issued for the
            // account this request just created — never for one that
            // already existed (so nobody can steal a session for an
            // account that is not theirs).
            const token = await createSession(client, email);
            results.push({
              email,
              status: "migrated",
              token,
              account: publicAccount(account),
            });
          } else {
            results.push({
              email,
              status: "exists",
              account: publicAccount(account),
            });
          }
        } catch (err) {
          console.error("[auth] migrate failed for", email, err?.message);
          results.push({
            email,
            status: "failed",
            reason: "migrate_failed",
          });
        }
      }
      const out = { ok: true, results };
      // Backwards-compatible single-account shape (old clients):
      if (!isBatch) {
        const r0 = results[0];
        if (r0.status === "migrated") {
          out.migrated = true;
          out.token = r0.token;
          out.account = r0.account;
        } else if (r0.status === "exists") {
          out.exists = true;
          out.account = r0.account;
        } else if (r0.reason === "account_deleted") {
          return sendJson(res, 410, {
            ok: false,
            error: "account_deleted",
            results,
          });
        } else {
          return sendJson(res, 502, {
            ok: false,
            error: "migrate_failed",
            results,
          });
        }
      }
      return sendJson(res, 200, out);
    }

    return sendJson(res, 400, { ok: false, error: "unknown_action" });
  } catch (err) {
    console.error("[auth] failed:", err?.message);
    return sendJson(res, 502, { ok: false, error: "auth_unavailable" });
  }
}
