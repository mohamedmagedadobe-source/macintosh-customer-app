// Shared ticket store for the Macintosh customer app + reception dashboard.
// POST /api/tickets  { ticket }  — upsert one ticket by its ref (MC-…)
// GET  /api/tickets  — list tickets, newest first (max 200)
//
// Storage is Turso (libsql) so the two Vercel apps — different domains,
// separate localStorage — finally share live data. The customer app pushes
// a ticket here when a check/ticket finishes; the reception dashboard polls
// GET every 10s and merges new/changed tickets into its view.
//
// Env vars (set in Vercel, never in code):
//   TURSO_DATABASE_URL  — e.g. libsql://macintosh-xxxx.turso.io
//   TURSO_AUTH_TOKEN    — Turso database token (not needed for local
//                         file: URLs, which are used by the local tests)
// If they are missing the endpoint answers clearly instead of breaking:
//   { ok: false, error: "tickets_not_configured", configured: false }
// and both apps keep working on local sync only.
// The @libsql/client import is dynamic (see getClient): if the package
// is missing from the deployed install, the endpoint answers the same
// clear 503 instead of crashing the function (FUNCTION_INVOCATION_FAILED).
// Payloads over 200,000 chars are rejected with 413 payload_too_large
// (never silently truncated — truncation would store corrupt JSON).
//
// Table (created automatically on first use):
//   tickets(ref TEXT PRIMARY KEY, customer_email TEXT, customer_name TEXT,
//           model TEXT, category TEXT, stage TEXT, issue TEXT,
//           payload TEXT /* full ticket JSON */, updated_at TEXT)
import { isValidEmail, readJson, sendJson } from "./_lib.js";

const MAX_TICKETS = 200;
const MAX_PAYLOAD_CHARS = 200_000;

let clientPromise = null;
function getClient() {
  if (clientPromise) return clientPromise;
  const url = process.env.TURSO_DATABASE_URL;
  const token = process.env.TURSO_AUTH_TOKEN;
  if (!url) {
    clientPromise = Promise.resolve(null);
    return clientPromise;
  }
  // Local file: URLs (libsql embedded, used for local tests) need no
  // token. Remote libsql:// URLs do — without one auth will fail.
  const needsToken = !url.startsWith("file:");
  if (needsToken && !token) {
    clientPromise = Promise.resolve(null);
    return clientPromise;
  }
  clientPromise = (async () => {
    try {
      // Dynamic import on purpose: if @libsql/client is not installed
      // (e.g. package.json was deployed without it) the function must
      // answer "tickets_not_configured" instead of crashing at import
      // time — Vercel surfaces an import crash as FUNCTION_INVOCATION_FAILED
      // and the client would wait forever with no error.
      const libsql = await import("@libsql/client").catch(function () {
        console.error("[tickets] @libsql/client is not installed — add it to package.json, reinstall and redeploy");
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
        `CREATE TABLE IF NOT EXISTS tickets (
          ref TEXT PRIMARY KEY,
          customer_email TEXT,
          customer_name TEXT,
          model TEXT,
          category TEXT,
          stage TEXT,
          issue TEXT,
          payload TEXT,
          updated_at TEXT
        )`
      );
      return client;
    } catch (err) {
      console.error("[tickets] Turso connect failed:", err?.message);
      // Don't poison the cache: a transient failure must not make every
      // later request in this instance answer "not configured" forever.
      clientPromise = null;
      return null;
    }
  })();
  return clientPromise;
}

function cleanStr(v, max = 500) {
  return typeof v === "string" ? v.slice(0, max) : "";
}

export default async function handler(req, res) {
  // CORS: the reception dashboard runs on a different Vercel domain and
  // polls GET /api/tickets from the browser. Without
  // Access-Control-Allow-Origin the browser blocks reading the response
  // (the API itself answers fine — curl proves it), so the dashboard
  // falls back to local-only demo data with a "live sync failed" banner.
  // Only the dashboard origin is allowed to read tickets cross-origin;
  // the customer app calls this same-origin and is unaffected.
  res.setHeader(
    "Access-Control-Allow-Origin",
    "https://macintosh-reception-app.vercel.app"
  );
  res.setHeader("Vary", "Origin");
  if (req.method === "OPTIONS") {
    res.setHeader("Access-Control-Allow-Methods", "GET, POST, OPTIONS");
    res.setHeader("Access-Control-Allow-Headers", "Content-Type");
    res.setHeader("Access-Control-Max-Age", "86400");
    return sendJson(res, 200, { ok: true });
  }

  if (req.method === "GET") {
    const client = await getClient();
    if (!client) {
      return sendJson(res, 503, {
        ok: false,
        error: "tickets_not_configured",
        configured: false,
      });
    }
    try {
      const out = await client.execute({
        sql: "SELECT payload FROM tickets ORDER BY updated_at DESC LIMIT ?",
        args: [MAX_TICKETS],
      });
      const tickets = [];
      for (const row of out.rows) {
        try {
          tickets.push(JSON.parse(row.payload));
        } catch {
          /* skip a corrupt row, keep the rest */
        }
      }
      return sendJson(res, 200, { ok: true, configured: true, tickets });
    } catch (err) {
      console.error("[tickets] GET failed:", err?.message);
      return sendJson(res, 502, { ok: false, error: "tickets_unavailable" });
    }
  }

  if (req.method !== "POST") {
    res.setHeader("Allow", "GET, POST");
    return sendJson(res, 405, { ok: false, error: "method_not_allowed" });
  }

  const body = await readJson(req);
  if (!body) {
    // Oversized body (see _lib.js MAX_BODY_CHARS) is rejected, not
    // silently truncated or stored.
    if (req.bodyTooLarge) {
      return sendJson(res, 413, { ok: false, error: "payload_too_large" });
    }
    return sendJson(res, 400, { ok: false, error: "bad_json" });
  }
  if (typeof body.ticket !== "object" || !body.ticket) {
    return sendJson(res, 400, { ok: false, error: "bad_json" });
  }
  const t = body.ticket;
  const ref = cleanStr(t.ref, 50);
  if (!/^MC-\d+$/.test(ref)) {
    return sendJson(res, 400, { ok: false, error: "invalid_ref" });
  }
  const email = cleanStr(t.customerEmail, 200).toLowerCase();
  if (email && !isValidEmail(email)) {
    return sendJson(res, 400, { ok: false, error: "invalid_email" });
  }
  // Reject oversized payloads instead of silently truncating them —
  // a truncated JSON string would be stored corrupt and then skipped
  // (unparseable) on every GET, losing the ticket without any error.
  const payload = JSON.stringify(t);
  if (payload.length > MAX_PAYLOAD_CHARS) {
    return sendJson(res, 413, { ok: false, error: "payload_too_large" });
  }
  const updatedAt = new Date().toISOString();

  const client = await getClient();
  if (!client) {
    return sendJson(res, 503, {
      ok: false,
      error: "tickets_not_configured",
      configured: false,
    });
  }
  try {
    await client.execute({
      sql: `INSERT INTO tickets
              (ref, customer_email, customer_name, model, category, stage, issue, payload, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(ref) DO UPDATE SET
              customer_email=excluded.customer_email,
              customer_name=excluded.customer_name,
              model=excluded.model,
              category=excluded.category,
              stage=excluded.stage,
              issue=excluded.issue,
              payload=excluded.payload,
              updated_at=excluded.updated_at`,
      args: [
        ref,
        email,
        cleanStr(t.customerName),
        cleanStr(t.model),
        cleanStr(t.category, 100),
        cleanStr(t.stage, 100),
        cleanStr(t.issue, 1000),
        payload,
        updatedAt,
      ],
    });
    return sendJson(res, 200, { ok: true, ref, updatedAt });
  } catch (err) {
    console.error("[tickets] POST failed:", err?.message);
    return sendJson(res, 502, { ok: false, error: "tickets_unavailable" });
  }
}
