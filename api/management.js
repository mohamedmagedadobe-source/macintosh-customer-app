// Macintosh management-system backend (reception dashboard live switch).
//
// POST /api/management?action=<action>   JSON body, all actions.
// Auth: Authorization: Bearer <token> (DB-backed sessions, table
// mgmt_sessions, so logout / disable / password change can revoke).
// Responses: { ok:true, ... } or { ok:false, error:"code" } + HTTP status.
//
// Storage: the same Turso DB as /api/tickets + /api/auth
// (env TURSO_DATABASE_URL / TURSO_AUTH_TOKEN, set in Vercel — never in
// code). Every table is prefixed mgmt_ so nothing collides with the
// customer-app tables (accounts / sessions / tickets). If Turso env is
// missing the endpoint answers 503 management_not_configured, like
// tickets.js, instead of crashing. The @libsql/client import is dynamic
// for the same reason as tickets.js.
//
// The live link to the customer app is the merge in mergeCustomerTickets():
// it runs before every `state` response, reads the existing `tickets`
// table (written by the customer app via /api/tickets) and folds those
// rows into mgmt_tickets / mgmt_appointments idempotently.
//
// Primary admin "mohamedmaged" is seeded as a protected placeholder with
// NO password (password_hash NULL). The real password is set once through
// action=setup-primary-admin. No password is hard-coded anywhere, and the
// primary admin can never be deleted / disabled / demoted / rejected —
// not by another admin and not by themselves.
import crypto from "node:crypto";
import { sendJson } from "./_lib.js";

const ALLOWED_ORIGINS = [
  "https://macintosh-reception-app.vercel.app",
  "http://localhost:5173",
];
const SESSION_TTL_DAYS = 30;
const MAX_BODY_CHARS = 2_000_000; // inventory sheet imports can be large
const PRIMARY_ADMIN = "mohamedmaged";
const ROLES = ["admin", "reception", "engineer", "marketing"];
const REGISTER_ROLES = ["reception", "engineer", "marketing"];
const USERNAME_RE = /^[a-z0-9._-]{3,32}$/;

export const WORKFLOW_STATUSES = [
  "New Request",
  "Appointment Scheduled",
  "Device Received",
  "Under Inspection",
  "Inspection Report Ready",
  "Awaiting Customer Approval",
  "Approved",
  "Repair In Progress",
  "Repair Completed",
  "Ready for Collection",
  "Delivered",
  "Customer Rejected Repair",
  "On Hold",
  "Cancelled",
];

// Customer-app stage keys (index.html STAGES) -> management statuses.
// Aliases included defensively for older/other payload writers.
const STAGE_MAP = {
  booking_confirmed: "Appointment Scheduled",
  new_request: "New Request",
  device_received: "Device Received",
  initial_inspection: "Under Inspection",
  inspection: "Under Inspection",
  inspection_in_progress: "Under Inspection",
  technical_diagnosis: "Under Inspection",
  diagnosis: "Under Inspection",
  diagnosis_in_progress: "Under Inspection",
  inspection_report_ready: "Inspection Report Ready",
  waiting_approval: "Awaiting Customer Approval",
  awaiting_approval: "Awaiting Customer Approval",
  approved: "Approved",
  repair_in_progress: "Repair In Progress",
  quality_control: "Repair Completed",
  quality_check: "Repair Completed",
  repair_completed: "Repair Completed",
  ready_for_collection: "Ready for Collection",
  delivered: "Delivered",
  cancelled: "Cancelled",
  on_hold: "On Hold",
};

// JSON-blob collections: name -> table. All (id TEXT PK, data TEXT, updated_at TEXT).
const COLLECTIONS = {
  customers: "mgmt_customers",
  devices: "mgmt_devices",
  leads: "mgmt_leads",
  appointments: "mgmt_appointments",
  tickets: "mgmt_tickets",
  inventory: "mgmt_inventory",
  movements: "mgmt_movements",
  tasks: "mgmt_tasks",
  employees: "mgmt_employees",
};

// Server-side role enforcement per mutation action (admin = all).
// Module mapping: reception -> appointments/leads/customers/repair/inventory,
// engineer -> repair/inspection/device/inventory(out-to-ticket),
// marketing -> leads/customers/reports.
const ACTION_ROLES = {
  "save-customer": ["admin", "reception"],
  "save-device": ["admin", "reception", "engineer"],
  "save-lead": ["admin", "reception", "marketing"],
  "convert-lead": ["admin", "reception", "marketing"],
  "create-appointment": ["admin", "reception"],
  "update-appointment": ["admin", "reception"],
  "create-ticket": ["admin", "reception"],
  "update-ticket": ["admin", "reception", "engineer"],
  "ticket-status": ["admin", "reception", "engineer"],
  "ticket-approval": ["admin", "reception"],
  "assign-technician": ["admin", "reception"],
  "save-task": ["admin", "reception", "engineer"],
  "delete-task": ["admin", "reception", "engineer"],
  "inventory-save": ["admin", "reception"],
  "inventory-import": ["admin", "reception"],
  // engineer is further restricted inside the handler: type=out + ticketRef only.
  "inventory-move": ["admin", "reception", "engineer"],
};
const ADMIN_ACTIONS = new Set([
  "users-list",
  "user-add",
  "user-approve",
  "user-reject",
  "user-set-role",
  "user-disable",
  "user-enable",
  "user-delete",
]);
const PUBLIC_ACTIONS = new Set([
  "status",
  "setup-primary-admin",
  "register",
  "login",
]);
const ANY_AUTH_ACTIONS = new Set([
  "me",
  "logout",
  "set-theme",
  "change-password",
  "state",
]);

// ---------------------------------------------------------------- client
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
        console.error("[management] @libsql/client is not installed");
        return null;
      });
      if (!libsql || typeof libsql.createClient !== "function") {
        clientPromise = null;
        return null;
      }
      const client = libsql.createClient(
        token ? { url, authToken: token } : { url }
      );
      await ensureSchemaAndSeed(client);
      return client;
    } catch (err) {
      console.error("[management] Turso connect failed:", err?.message);
      clientPromise = null; // don't poison the cache on a transient failure
      return null;
    }
  })();
  return clientPromise;
}

async function ensureSchemaAndSeed(client) {
  await client.execute(
    `CREATE TABLE IF NOT EXISTS mgmt_users (
      username TEXT PRIMARY KEY,
      name TEXT,
      password_hash TEXT,
      role TEXT,
      status TEXT,
      is_primary_admin INTEGER DEFAULT 0,
      theme TEXT DEFAULT 'dark',
      created_at TEXT
    )`
  );
  await client.execute(
    `CREATE TABLE IF NOT EXISTS mgmt_sessions (
      token TEXT PRIMARY KEY,
      username TEXT,
      created_at TEXT,
      expires_at TEXT
    )`
  );
  for (const table of Object.values(COLLECTIONS)) {
    await client.execute(
      `CREATE TABLE IF NOT EXISTS ${table} (
        id TEXT PRIMARY KEY,
        data TEXT,
        updated_at TEXT
      )`
    );
  }
  await client.execute(
    `CREATE TABLE IF NOT EXISTS mgmt_audit (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      at TEXT, actor TEXT, module TEXT, action TEXT, detail TEXT
    )`
  );
  await client.execute(
    `CREATE TABLE IF NOT EXISTS mgmt_meta (
      key TEXT PRIMARY KEY,
      value TEXT
    )`
  );
  await seed(client);
}

// ---------------------------------------------------------------- helpers
function nowISO() {
  return new Date().toISOString();
}
function cleanStr(v, max = 500) {
  return typeof v === "string" ? v.slice(0, max) : "";
}
function cleanNum(v, fallback = 0) {
  const n = Number(v);
  return Number.isFinite(n) ? n : fallback;
}
function genId(prefix) {
  return `${prefix}_${crypto.randomBytes(8).toString("hex")}`;
}
function ok(extra = {}) {
  return { status: 200, json: { ok: true, ...extra } };
}
function fail(status, error, extra = {}) {
  return { status, json: { ok: false, error, ...extra } };
}

// Egyptian phone matching key: digits only, +20 / 0020 / 20… folded to 0…
function phoneKey(v) {
  let d = String(v || "").replace(/\D/g, "");
  if (d.startsWith("0020")) d = "0" + d.slice(4);
  else if (d.startsWith("20") && d.length === 12) d = "0" + d.slice(2);
  return d;
}
function emailKey(v) {
  return cleanStr(v, 200).trim().toLowerCase();
}
function nameKey(v) {
  return cleanStr(v, 200).trim().toLowerCase().replace(/\s+/g, " ");
}

// Password hashing: same scrypt format as auth.js (scrypt$v1$salt$hash).
function hashPassword(password) {
  const salt = crypto.randomBytes(16);
  const hash = crypto.scryptSync(password, salt, 64, { N: 16384, r: 8, p: 1 });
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
function passwordOk(p) {
  return typeof p === "string" && p.length >= 8;
}

// ------------------------------------------------------------ blob store
async function listBlob(client, collection) {
  const table = COLLECTIONS[collection];
  const out = await client.execute(`SELECT id, data FROM ${table} ORDER BY rowid`);
  const rows = [];
  for (const row of out.rows) {
    try {
      rows.push(JSON.parse(row.data));
    } catch {
      /* skip corrupt row */
    }
  }
  return rows;
}
async function getBlob(client, collection, id) {
  if (!id) return null;
  const out = await client.execute({
    sql: `SELECT data FROM ${COLLECTIONS[collection]} WHERE id = ? LIMIT 1`,
    args: [String(id)],
  });
  if (!out.rows.length) return null;
  try {
    return JSON.parse(out.rows[0].data);
  } catch {
    return null;
  }
}
async function putBlob(client, collection, obj) {
  const id = String(obj.id || obj.ref || obj.bookingRef);
  await client.execute({
    sql: `INSERT INTO ${COLLECTIONS[collection]} (id, data, updated_at)
          VALUES (?, ?, ?)
          ON CONFLICT(id) DO UPDATE SET data=excluded.data, updated_at=excluded.updated_at`,
    args: [id, JSON.stringify(obj), nowISO()],
  });
  return obj;
}
async function putBlobIgnore(client, collection, obj) {
  const id = String(obj.id || obj.ref || obj.bookingRef);
  await client.execute({
    sql: `INSERT OR IGNORE INTO ${COLLECTIONS[collection]} (id, data, updated_at) VALUES (?, ?, ?)`,
    args: [id, JSON.stringify(obj), nowISO()],
  });
}
async function deleteBlob(client, collection, id) {
  const out = await client.execute({
    sql: `DELETE FROM ${COLLECTIONS[collection]} WHERE id = ?`,
    args: [String(id)],
  });
  return out.rowsAffected > 0;
}

async function audit(client, actor, module, action, detail) {
  try {
    await client.execute({
      sql: "INSERT INTO mgmt_audit (at, actor, module, action, detail) VALUES (?, ?, ?, ?, ?)",
      args: [
        nowISO(),
        cleanStr(actor, 100),
        cleanStr(module, 100),
        cleanStr(action, 100),
        cleanStr(detail, 2000),
      ],
    });
  } catch (err) {
    console.error("[management] audit failed:", err?.message);
  }
}

async function getMeta(client, key) {
  const out = await client.execute({
    sql: "SELECT value FROM mgmt_meta WHERE key = ? LIMIT 1",
    args: [key],
  });
  return out.rows.length ? out.rows[0].value : null;
}
async function setMeta(client, key, value) {
  await client.execute({
    sql: `INSERT INTO mgmt_meta (key, value) VALUES (?, ?)
          ON CONFLICT(key) DO UPDATE SET value=excluded.value`,
    args: [key, String(value)],
  });
}

// Next BK-/MC- reference from the counters. Skips numbers that already
// exist (seeded refs like MC-59705 sit above the counter on purpose).
async function nextRef(client, kind) {
  const key = kind === "booking" ? "next_booking_ref" : "next_ticket_ref";
  const prefix = kind === "booking" ? "BK-" : "MC-";
  const collection = kind === "booking" ? "appointments" : "tickets";
  for (let i = 0; i < 10000; i++) {
    const out = await client.execute({
      sql: `UPDATE mgmt_meta SET value = CAST(value AS INTEGER) + 1
            WHERE key = ? RETURNING value`,
      args: [key],
    });
    if (!out.rows.length) {
      await setMeta(client, key, kind === "booking" ? 10529 : 10503);
      continue;
    }
    const candidate = Number(out.rows[0].value) - 1;
    const ref = prefix + candidate;
    const existing = await getBlob(client, collection, ref);
    if (!existing) return ref;
  }
  throw new Error("counter_exhausted");
}

// ------------------------------------------------------------- customers
function matchCustomer(customers, { name, phone, email, guest }) {
  const pk = phoneKey(phone);
  if (pk) {
    const hit = customers.find((c) => phoneKey(c.phone) === pk);
    if (hit) return hit;
  }
  const ek = emailKey(email);
  if (ek) {
    const hit = customers.find((c) => emailKey(c.email) === ek);
    if (hit) return hit;
  }
  if (guest || nameKey(name) === "guest") {
    return customers.find((c) => c.guest) || null;
  }
  return null;
}

async function ensureCustomer(client, input) {
  const customers = await listBlob(client, "customers");
  let customer = matchCustomer(customers, input);
  if (customer) {
    // Fill blanks only — never overwrite what staff already recorded.
    let changed = false;
    if (!customer.phone && input.phone) { customer.phone = input.phone; changed = true; }
    if (!customer.email && input.email) { customer.email = input.email; changed = true; }
    if ((!customer.name || customer.name === "Guest") && input.name && !input.guest) {
      customer.name = input.name; changed = true;
    }
    if (changed) {
      customer.updatedAt = nowISO();
      await putBlob(client, "customers", customer);
    }
    return { customer, created: false };
  }
  customer = {
    id: genId("cust"),
    name: cleanStr(input.name, 200).trim() || "Guest",
    phone: cleanStr(input.phone, 50).trim(),
    email: emailKey(input.email),
    guest: !!input.guest || nameKey(input.name) === "guest",
    notes: "",
    createdAt: nowISO(),
    updatedAt: nowISO(),
  };
  await putBlob(client, "customers", customer);
  return { customer, created: true };
}

async function ensureDevice(client, customer, model, category, extra = {}) {
  const cleanModel = cleanStr(model, 200).trim();
  if (!cleanModel) return null;
  const devices = await listBlob(client, "devices");
  const existing = devices.find(
    (d) =>
      d.customerId === customer.id &&
      nameKey(d.model) === nameKey(cleanModel)
  );
  if (existing) return existing;
  const device = {
    id: genId("dev"),
    customerId: customer.id,
    customerName: customer.name,
    category: cleanStr(category, 100).trim() || inferCategory(cleanModel),
    model: cleanModel,
    serialNumber: cleanStr(extra.serialNumber, 100),
    color: cleanStr(extra.color, 100),
    createdAt: nowISO(),
    updatedAt: nowISO(),
  };
  await putBlob(client, "devices", device);
  return device;
}

function inferCategory(model) {
  const m = String(model || "").toLowerCase();
  if (m.includes("macbook") || m.includes("imac") || m.includes("mac ")) return "MacBook";
  if (m.includes("iphone")) return "iPhone";
  if (m.includes("ipad")) return "iPad";
  if (m.includes("watch")) return "Apple Watch";
  if (m.includes("airpods")) return "AirPods";
  return "";
}

function timelineEntry(actor, text) {
  return { at: nowISO(), actor: cleanStr(actor, 100) || "system", text: cleanStr(text, 1000) };
}

function newTicket(fields) {
  const now = nowISO();
  return {
    ref: fields.ref,
    customerId: fields.customerId || null,
    customerName: fields.customerName || "",
    phone: fields.phone || "",
    email: fields.email || "",
    deviceId: fields.deviceId || null,
    deviceCategory: fields.deviceCategory || "",
    model: fields.model || "",
    problem: fields.problem || "",
    source: fields.source || "manual",
    bookingRef: fields.bookingRef || null,
    appointmentId: fields.appointmentId || null,
    status: fields.status || "New Request",
    technician: fields.technician || "",
    receivedAt: fields.receivedAt || null,
    createdAt: fields.createdAt || now,
    updatedAt: now,
    approval: fields.approval || null,
    selfCheck: fields.selfCheck || null,
    assessment: fields.assessment || null,
    internalNotes: fields.internalNotes || "",
    color: fields.color || "",
    accessories: fields.accessories || "",
    condition: fields.condition || "",
    serialNumber: fields.serialNumber || "",
    guest: !!fields.guest,
    timeline: fields.timeline || [],
  };
}

// ------------------------------------------------------------------ seed
async function seed(client) {
  const now = nowISO();
  // Primary admin placeholder + counters: always INSERT OR IGNORE so a
  // partially-seeded DB heals, and a set password is never clobbered.
  await client.execute({
    sql: `INSERT OR IGNORE INTO mgmt_users
            (username, name, password_hash, role, status, is_primary_admin, theme, created_at)
          VALUES (?, ?, NULL, 'admin', 'active', 1, 'dark', ?)`,
    args: [PRIMARY_ADMIN, "Mohamed Maged", now],
  });
  await client.execute({
    sql: "INSERT OR IGNORE INTO mgmt_meta (key, value) VALUES ('next_booking_ref', '10529')",
  });
  await client.execute({
    sql: "INSERT OR IGNORE INTO mgmt_meta (key, value) VALUES ('next_ticket_ref', '10503')",
  });

  if ((await getMeta(client, "seeded")) === "1") return;

  const customers = [
    { id: "cust_mohamed_maged", name: "Mohamed Maged", email: "mohamedmagedadobe@gmail.com", phone: "", guest: false },
    { id: "cust_sara_nabil", name: "Sara Nabil", email: "", phone: "", guest: false },
    { id: "cust_omar_adel", name: "Omar Adel", email: "", phone: "", guest: false },
    { id: "cust_guest", name: "Guest", email: "", phone: "", guest: true },
    { id: "cust_test_customer", name: "Test Customer", email: "", phone: "", guest: false },
  ];
  for (const c of customers) {
    await putBlobIgnore(client, "customers", {
      ...c, notes: "", createdAt: now, updatedAt: now,
    });
  }
  const custByName = Object.fromEntries(customers.map((c) => [c.name, c]));

  const deviceDefs = [
    ["Mohamed Maged", "MacBook Pro 14-inch"],
    ["Mohamed Maged", "iPhone"],
    ["Mohamed Maged", "iPhone 17 Pro Max"],
    ["Sara Nabil", "iPhone 15 Pro"],
    ["Omar Adel", "iPad Pro 11-inch"],
    ["Guest", "MacBook Pro 14-inch"],
    ["Test Customer", "iPhone 14"],
  ];
  const deviceByKey = {};
  for (const [owner, model] of deviceDefs) {
    const id =
      "dev_" +
      (owner + "_" + model).toLowerCase().replace(/[^a-z0-9]+/g, "_").replace(/^_|_$/g, "");
    const device = {
      id,
      customerId: custByName[owner].id,
      customerName: owner,
      category: inferCategory(model),
      model,
      serialNumber: "",
      color: "",
      createdAt: now,
      updatedAt: now,
    };
    deviceByKey[owner + "|" + model] = device;
    await putBlobIgnore(client, "devices", device);
  }
  const dev = (owner, model) => deviceByKey[owner + "|" + model];

  const seedTicket = (t) => {
    const cust = custByName[t.customerName];
    const device = dev(t.customerName, t.model);
    return newTicket({
      ...t,
      customerId: cust ? cust.id : null,
      email: cust ? cust.email : "",
      phone: cust ? cust.phone : "",
      deviceId: device ? device.id : null,
      deviceCategory: inferCategory(t.model),
      guest: !!(cust && cust.guest),
      timeline: t.timeline || [
        { at: t.createdAt || now, actor: "system", text: "تم إنشاء التذكرة" },
      ],
    });
  };

  const tickets = [
    seedTicket({
      ref: "MC-10312", customerName: "Sara Nabil", model: "iPhone 15 Pro",
      problem: "Cracked front screen after a drop.", source: "manual",
      status: "Delivered", technician: "Omar Mahmoud",
      createdAt: "2026-10-19T10:00:00.000Z", receivedAt: "2026-10-19T10:00:00.000Z",
      approval: { decision: "approved", at: "2026-10-20T10:00:00.000Z", by: "system", method: "recorded in branch", note: "seed" },
    }),
    seedTicket({
      ref: "MC-10482", customerName: "Mohamed Maged", model: "MacBook Pro 14-inch",
      problem: "Battery drains quickly and the device runs hot under load.",
      source: "manual", status: "Repair In Progress", technician: "Omar Mahmoud",
      createdAt: "2026-12-20T10:00:00.000Z", receivedAt: "2026-12-20T10:00:00.000Z",
      approval: { decision: "approved", at: "2026-12-21T10:00:00.000Z", by: "system", method: "recorded in branch", note: "seed" },
    }),
    seedTicket({
      ref: "MC-10497", customerName: "Omar Adel", model: "iPad Pro 11-inch",
      problem: "Charges very slowly and sometimes stops charging.",
      source: "manual", status: "Awaiting Customer Approval",
      createdAt: "2026-12-21T10:00:00.000Z", receivedAt: "2026-12-21T10:00:00.000Z",
    }),
    seedTicket({
      ref: "MC-59705", customerName: "Test Customer", model: "iPhone 14",
      problem: "فحص شامل", source: "app", status: "Device Received",
      createdAt: "2026-12-22T10:00:00.000Z", receivedAt: "2026-12-22T10:00:00.000Z",
    }),
    seedTicket({
      ref: "MC-10499", customerName: "Guest", model: "MacBook Pro 14-inch",
      problem: "فحص شامل", source: "app", status: "Appointment Scheduled",
      createdAt: "2026-12-22T10:00:00.000Z",
    }),
    seedTicket({
      ref: "MC-10498", customerName: "Mohamed Maged", model: "MacBook Pro 14-inch",
      problem: "فحص شامل", source: "app", status: "Appointment Scheduled",
      createdAt: "2026-12-22T10:00:00.000Z",
    }),
    seedTicket({
      ref: "MC-10500", customerName: "Mohamed Maged", model: "MacBook Pro 14-inch",
      problem: "فحص شامل", source: "app", status: "Appointment Scheduled",
      bookingRef: "BK-10527", appointmentId: "BK-10527",
      createdAt: "2026-12-15T10:00:00.000Z",
    }),
    seedTicket({
      ref: "MC-10501", customerName: "Mohamed Maged", model: "iPhone 17 Pro Max",
      problem: "فحص شامل", source: "app", status: "Appointment Scheduled",
      bookingRef: "BK-10528", appointmentId: "BK-10528",
      createdAt: "2026-12-22T09:00:00.000Z",
    }),
    seedTicket({
      ref: "MC-10502", customerName: "Mohamed Maged", model: "iPhone",
      problem: "فحص شامل", source: "app", status: "Appointment Scheduled",
      createdAt: "2026-12-22T10:00:00.000Z",
      timeline: [
        { at: "2026-12-22T10:00:00.000Z", actor: "system", text: "وصل من تطبيق العميل — فحص ذاتي 18/19" },
      ],
    }),
  ];
  for (const t of tickets) {
    t.id = t.ref;
    await putBlobIgnore(client, "tickets", t);
  }

  const appointments = [
    {
      id: "BK-10526", bookingRef: "BK-10526", clientRequestId: null,
      customerId: custByName["Guest"].id, customerName: "Guest", phone: "", email: "",
      deviceId: null, deviceCategory: "Apple Watch", model: "Apple Watch Series 9",
      service: "فحص شامل", problem: "", date: "2026-12-08", time: "13:00",
      source: "manual", status: "confirmed", notes: "", ticketRef: null,
      createdAt: now, updatedAt: now,
    },
    {
      id: "BK-10527", bookingRef: "BK-10527", clientRequestId: null,
      customerId: custByName["Mohamed Maged"].id, customerName: "Mohamed Maged",
      phone: "", email: "mohamedmagedadobe@gmail.com",
      deviceId: dev("Mohamed Maged", "MacBook Pro 14-inch").id,
      deviceCategory: "MacBook", model: "MacBook Pro 14-inch",
      service: "فحص شامل", problem: "", date: "2026-12-17", time: "17:00",
      source: "app", status: "confirmed", notes: "", ticketRef: "MC-10500",
      createdAt: now, updatedAt: now,
    },
    {
      id: "BK-10528", bookingRef: "BK-10528", clientRequestId: null,
      customerId: custByName["Mohamed Maged"].id, customerName: "Mohamed Maged",
      phone: "", email: "mohamedmagedadobe@gmail.com",
      deviceId: dev("Mohamed Maged", "iPhone 17 Pro Max").id,
      deviceCategory: "iPhone", model: "iPhone 17 Pro Max",
      service: "فحص شامل", problem: "", date: "2026-12-22", time: "11:00",
      source: "app", status: "confirmed", notes: "", ticketRef: "MC-10501",
      createdAt: now, updatedAt: now,
    },
  ];
  for (const a of appointments) await putBlobIgnore(client, "appointments", a);

  const employees = [
    { id: "emp_mohamed_essam", name: "Mohamed Essam", title: "Hardware Manager", role: "engineer", status: "active" },
    { id: "emp_omar_mahmoud", name: "Omar Mahmoud", title: "Hardware Engineer", role: "engineer", status: "active" },
    { id: "emp_mohamed_maged", name: "Mohamed Maged", title: "Management", role: "admin", status: "active" },
  ];
  for (const e of employees) {
    await putBlobIgnore(client, "employees", { ...e, createdAt: now, updatedAt: now });
  }

  // Inventory / leads / tasks start EMPTY on purpose.
  await audit(client, "system", "system", "seed", "Management system seeded");
  await setMeta(client, "seeded", "1");
}

// ------------------------------------------------------------------ users
async function findUser(client, username) {
  const out = await client.execute({
    sql: "SELECT * FROM mgmt_users WHERE username = ? LIMIT 1",
    args: [username],
  });
  return out.rows[0] || null;
}
function publicUser(row) {
  return {
    username: row.username,
    name: row.name || "",
    role: row.role,
    status: row.status,
    isPrimaryAdmin: Number(row.is_primary_admin) === 1,
    theme: row.theme || "dark",
    createdAt: row.created_at,
  };
}
async function createSession(client, username) {
  const token = crypto.randomBytes(32).toString("hex");
  const now = new Date();
  const expires = new Date(now.getTime() + SESSION_TTL_DAYS * 86400_000);
  await client.execute({
    sql: "INSERT INTO mgmt_sessions (token, username, created_at, expires_at) VALUES (?, ?, ?, ?)",
    args: [token, username, now.toISOString(), expires.toISOString()],
  });
  return token;
}
async function authUser(client, token) {
  if (!token) return null;
  const out = await client.execute({
    sql: "SELECT * FROM mgmt_sessions WHERE token = ? LIMIT 1",
    args: [token],
  });
  const session = out.rows[0];
  if (!session) return null;
  if (new Date(session.expires_at).getTime() < Date.now()) {
    await client.execute({
      sql: "DELETE FROM mgmt_sessions WHERE token = ?",
      args: [token],
    });
    return null;
  }
  const user = await findUser(client, session.username);
  if (!user || user.status !== "active") return null;
  return { user, token };
}

// ------------------------------------------- customer-app ticket merge
function normalizeSelfCheck(v) {
  if (!v) return null;
  if (Array.isArray(v)) return v;
  if (Array.isArray(v.items)) return v.items;
  return null;
}
function normalizeAssessment(v) {
  if (!v) return null;
  if (typeof v === "string") return v || null;
  if (typeof v === "object") {
    return cleanStr(v.summary || v.text || v.assessment, 2000) || JSON.stringify(v).slice(0, 2000);
  }
  return null;
}

async function mergeCustomerTickets(client) {
  let rows;
  try {
    const exists = await client.execute(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='tickets' LIMIT 1"
    );
    if (!exists.rows.length) return;
    const out = await client.execute(
      "SELECT ref, payload, updated_at FROM tickets ORDER BY updated_at DESC LIMIT 200"
    );
    rows = out.rows;
  } catch (err) {
    console.error("[management] merge read failed:", err?.message);
    return;
  }

  for (const row of rows) {
    try {
      let p;
      try {
        p = JSON.parse(row.payload);
      } catch {
        continue;
      }
      if (!p || typeof p !== "object") continue;
      const ref = cleanStr(p.ref || row.ref, 50);
      if (!/^MC-\d+$/.test(ref)) continue;

      const guest = !!p.guest || !!p.guestName || nameKey(p.customerName || p.name) === "guest";
      const customerName =
        cleanStr(p.customerName || p.name || p.guestName, 200).trim() ||
        (guest ? "Guest" : "");
      const email = emailKey(p.customerEmail || p.email);
      const phone = cleanStr(p.customerPhone || p.phone, 50).trim();
      const model = cleanStr(p.model, 200).trim();
      const category = cleanStr(p.category || p.deviceCategory, 100).trim();
      const problem = cleanStr(
        p.issue || p.problem || p.issueDescription || p.issueSummary, 2000
      ).trim();
      const bookingRef = cleanStr(p.bookingRef, 50).trim() || null;
      const appointmentDate = cleanStr(p.appointmentDate, 20).trim();
      const appointmentTime = cleanStr(p.appointmentTime, 20).trim();
      const selfCheck = normalizeSelfCheck(p.selfCheck);
      const assessment = normalizeAssessment(p.assessment);
      const mappedStatus = STAGE_MAP[cleanStr(p.stage || p.status, 100).trim()] || null;

      let ticket = await getBlob(client, "tickets", ref);

      if (ticket) {
        // Refresh customer-owned fields only. Staff workflow status,
        // technician, approval and timeline are never overwritten.
        let changed = false;
        const setIf = (field, value) => {
          if (value && ticket[field] !== value) { ticket[field] = value; changed = true; }
        };
        setIf("customerName", customerName);
        setIf("email", email);
        setIf("phone", phone);
        setIf("model", model);
        if (selfCheck && JSON.stringify(ticket.selfCheck) !== JSON.stringify(selfCheck)) {
          ticket.selfCheck = selfCheck; changed = true;
        }
        if (assessment && ticket.assessment !== assessment) {
          ticket.assessment = assessment; changed = true;
        }
        if (bookingRef && !ticket.bookingRef) { ticket.bookingRef = bookingRef; changed = true; }
        // Advance only from an early staff status, only forwards.
        if (
          mappedStatus &&
          (ticket.status === "New Request" || ticket.status === "Appointment Scheduled") &&
          WORKFLOW_STATUSES.indexOf(mappedStatus) > WORKFLOW_STATUSES.indexOf(ticket.status)
        ) {
          ticket.status = mappedStatus;
          if (mappedStatus !== "Appointment Scheduled" && !ticket.receivedAt) {
            ticket.receivedAt = nowISO();
          }
          ticket.timeline = ticket.timeline || [];
          ticket.timeline.push(timelineEntry("system", `تحديث من تطبيق العميل: ${mappedStatus}`));
          changed = true;
        }
        if (changed) {
          ticket.updatedAt = nowISO();
          ticket.id = ticket.ref;
          await putBlob(client, "tickets", ticket);
        }
      } else {
        // New ticket from the customer app.
        let customer = null;
        const customers = await listBlob(client, "customers");
        customer = matchCustomer(customers, { name: customerName, phone, email, guest });
        if (!customer && customerName && !guest) {
          const byName = customers.find(
            (c) => !c.guest && nameKey(c.name) === nameKey(customerName)
          );
          customer = byName || null;
        }
        if (!customer) {
          const ensured = await ensureCustomer(client, {
            name: customerName || "Guest", phone, email, guest,
          });
          customer = ensured.customer;
        }
        const device = model
          ? await ensureDevice(client, customer, model, category, {
              serialNumber: cleanStr(p.serialNumber, 100),
            })
          : null;
        const status = mappedStatus || (bookingRef ? "Appointment Scheduled" : "Device Received");
        ticket = newTicket({
          ref,
          customerId: customer.id,
          customerName: customerName || customer.name,
          phone: phone || customer.phone || "",
          email: email || customer.email || "",
          deviceId: device ? device.id : null,
          deviceCategory: category || inferCategory(model),
          model,
          problem,
          source: "app",
          bookingRef,
          status,
          receivedAt:
            status !== "Appointment Scheduled" && status !== "New Request"
              ? nowISO()
              : null,
          selfCheck,
          assessment,
          serialNumber: cleanStr(p.serialNumber, 100),
          guest,
          timeline: [timelineEntry("system", "وصل من تطبيق العميل")],
        });
        ticket.id = ticket.ref;
        await putBlob(client, "tickets", ticket);
        await audit(client, "system", "repair", "merge-ticket", `${ref} وصل من تطبيق العميل`);
      }

      // Appointment side: dedupe strictly by bookingRef.
      if (bookingRef && appointmentDate) {
        const appointments = await listBlob(client, "appointments");
        const existingAppt = appointments.find(
          (a) => a.bookingRef === bookingRef || a.id === bookingRef
        );
        if (!existingAppt) {
          const appt = {
            id: bookingRef,
            bookingRef,
            clientRequestId: null,
            customerId: ticket.customerId,
            customerName: ticket.customerName,
            phone: ticket.phone || "",
            email: ticket.email || "",
            deviceId: ticket.deviceId,
            deviceCategory: ticket.deviceCategory || category,
            model: ticket.model || model,
            service: problem || "فحص شامل",
            problem,
            date: appointmentDate,
            time: appointmentTime,
            source: "app",
            status: "confirmed",
            notes: "",
            ticketRef: ref,
            createdAt: nowISO(),
            updatedAt: nowISO(),
          };
          await putBlob(client, "appointments", appt);
          if (!ticket.appointmentId) {
            ticket.appointmentId = bookingRef;
            ticket.updatedAt = nowISO();
            ticket.id = ticket.ref;
            await putBlob(client, "tickets", ticket);
          }
        } else if (!ticket.appointmentId) {
          ticket.appointmentId = existingAppt.id;
          if (!ticket.bookingRef) ticket.bookingRef = bookingRef;
          ticket.updatedAt = nowISO();
          ticket.id = ticket.ref;
          await putBlob(client, "tickets", ticket);
        }
      }
    } catch (err) {
      // One bad row must never break state for everyone.
      console.error("[management] merge row failed:", err?.message);
    }
  }
}

// ------------------------------------------------------- booking -> ticket
async function bookingToTicket(client, actor, input) {
  const clientRequestId = cleanStr(input.clientRequestId, 200).trim() || null;
  if (clientRequestId) {
    const appointments = await listBlob(client, "appointments");
    const dup = appointments.find((a) => a.clientRequestId === clientRequestId);
    if (dup) {
      const ticket = dup.ticketRef
        ? await getBlob(client, "tickets", dup.ticketRef)
        : null;
      const customer = dup.customerId
        ? await getBlob(client, "customers", dup.customerId)
        : null;
      const device = dup.deviceId
        ? await getBlob(client, "devices", dup.deviceId)
        : null;
      return { appointment: dup, ticket, customer, device, duplicate: true };
    }
  }

  const name = cleanStr(input.name, 200).trim();
  const phone = cleanStr(input.phone, 50).trim();
  const email = emailKey(input.email);
  const model = cleanStr(input.model, 200).trim();
  const deviceCategory =
    cleanStr(input.deviceCategory || input.category, 100).trim() ||
    inferCategory(model);
  const service = cleanStr(input.service, 500).trim();
  const problem = cleanStr(input.problem, 2000).trim();
  const source = ["website", "app", "manual"].includes(input.source)
    ? input.source
    : "manual";

  const { customer } = await ensureCustomer(client, { name, phone, email });
  const device = model
    ? await ensureDevice(client, customer, model, deviceCategory)
    : null;

  const bookingRef = await nextRef(client, "booking");
  const ticketRef = await nextRef(client, "ticket");
  const now = nowISO();

  const appointment = {
    id: bookingRef,
    bookingRef,
    clientRequestId,
    customerId: customer.id,
    customerName: customer.name,
    phone: phone || customer.phone || "",
    email: email || customer.email || "",
    deviceId: device ? device.id : null,
    deviceCategory,
    model,
    service: service || problem || "فحص شامل",
    problem,
    date: cleanStr(input.date, 20).trim(),
    time: cleanStr(input.time, 20).trim(),
    source,
    status: source === "manual" ? "confirmed" : "pending",
    notes: cleanStr(input.notes, 2000),
    ticketRef,
    createdAt: now,
    updatedAt: now,
  };
  await putBlob(client, "appointments", appointment);

  const ticket = newTicket({
    ref: ticketRef,
    customerId: customer.id,
    customerName: customer.name,
    phone: appointment.phone,
    email: appointment.email,
    deviceId: device ? device.id : null,
    deviceCategory,
    model,
    problem: problem || service,
    source,
    bookingRef,
    appointmentId: bookingRef,
    status: "Appointment Scheduled",
    guest: !!customer.guest,
    timeline: [
      timelineEntry(actor, `تم إنشاء حجز ${bookingRef} وتذكرة ${ticketRef}`),
    ],
  });
  ticket.id = ticket.ref;
  await putBlob(client, "tickets", ticket);
  await audit(
    client, actor, "appointments", "create-appointment",
    `${bookingRef} -> ${ticketRef} (${customer.name})`
  );
  return { appointment, ticket, customer, device };
}

// ------------------------------------------------------------------ state
async function buildState(client, userRow) {
  await mergeCustomerTickets(client);
  const role = userRow.role;
  const [customers, devices, leads, appointments, tickets, inventory, movements, tasks, employees] =
    await Promise.all([
      listBlob(client, "customers"),
      listBlob(client, "devices"),
      listBlob(client, "leads"),
      listBlob(client, "appointments"),
      listBlob(client, "tickets"),
      listBlob(client, "inventory"),
      listBlob(client, "movements"),
      listBlob(client, "tasks"),
      listBlob(client, "employees"),
    ]);

  const byStatus = (s) => tickets.filter((t) => t.status === s).length;
  const stats = {
    totalBookings: appointments.length,
    activeTickets: tickets.filter(
      (t) => !["Delivered", "Cancelled", "Customer Rejected Repair"].includes(t.status)
    ).length,
    awaitingInspection: byStatus("Device Received") + byStatus("Under Inspection"),
    awaitingApproval: byStatus("Awaiting Customer Approval"),
    inProgress: byStatus("Repair In Progress"),
    readyForCollection: byStatus("Ready for Collection"),
    totalPayments: 0,
    totalExpenses: 0,
    lowStock: inventory.filter(
      (i) => cleanNum(i.qty) <= cleanNum(i.minStock)
    ).length,
  };

  // Role-filtered collections. Denied collections are returned as empty
  // arrays (no data leaks, frontend can render uniformly); users/audit
  // are omitted entirely for non-admins.
  const access = {
    admin: ["customers", "devices", "leads", "appointments", "tickets", "inventory", "movements", "tasks", "employees"],
    reception: ["customers", "devices", "leads", "appointments", "tickets", "inventory", "movements", "tasks", "employees"],
    engineer: ["customers", "devices", "tickets", "inventory", "movements", "tasks", "employees"],
    marketing: ["customers", "leads"],
  }[role] || [];
  const all = { customers, devices, leads, appointments, tickets, inventory, tasks, employees };
  const state = {
    user: publicUser(userRow),
    stats,
    customers: [], devices: [], leads: [], appointments: [], tickets: [],
    inventory: [], movements: [], tasks: [], employees: [],
    serverTime: nowISO(),
  };
  for (const key of access) {
    if (key === "movements") {
      state.movements = movements.slice(-200).reverse();
    } else {
      state[key] = all[key];
    }
  }
  if (role === "admin") {
    const usersOut = await client.execute(
      "SELECT * FROM mgmt_users ORDER BY created_at, username"
    );
    state.users = usersOut.rows.map((r) => ({
      username: r.username,
      name: r.name || "",
      role: r.role,
      status: r.status,
      isPrimaryAdmin: Number(r.is_primary_admin) === 1,
      createdAt: r.created_at,
    }));
    const auditOut = await client.execute(
      "SELECT * FROM mgmt_audit ORDER BY id DESC LIMIT 200"
    );
    state.audit = auditOut.rows.map((r) => ({
      id: Number(r.id), at: r.at, actor: r.actor,
      module: r.module, action: r.action, detail: r.detail,
    }));
  }
  return state;
}

// ---------------------------------------------------------------- actions
async function handleAction(action, body, token) {
  body = body && typeof body === "object" ? body : {};
  const client = await getClient();
  if (!client) {
    return fail(503, "management_not_configured", { configured: false });
  }
  try {
    // ---------------- public ----------------
    if (action === "status") {
      const primary = await findUser(client, PRIMARY_ADMIN);
      return ok({
        configured: true,
        primaryAdminNeedsSetup: !primary || !primary.password_hash,
      });
    }

    if (action === "setup-primary-admin") {
      const password = String(body.password || "");
      if (!passwordOk(password)) return fail(400, "weak_password");
      const primary = await findUser(client, PRIMARY_ADMIN);
      if (!primary) return fail(404, "not_found");
      if (primary.password_hash) return fail(409, "already_setup");
      const updated = await client.execute({
        sql: `UPDATE mgmt_users SET password_hash = ?
              WHERE username = ? AND password_hash IS NULL`,
        args: [hashPassword(password), PRIMARY_ADMIN],
      });
      if (updated.rowsAffected !== 1) return fail(409, "already_setup");
      await audit(client, PRIMARY_ADMIN, "users", "setup-primary-admin", "Primary admin password set");
      const fresh = await findUser(client, PRIMARY_ADMIN);
      const sessionToken = await createSession(client, PRIMARY_ADMIN);
      return ok({ token: sessionToken, user: publicUser(fresh) });
    }

    if (action === "register") {
      const name = cleanStr(body.name, 200).trim();
      const username = cleanStr(body.username, 50).trim().toLowerCase();
      const password = String(body.password || "");
      const role = cleanStr(body.role, 30).trim();
      if (
        name.length < 2 ||
        !USERNAME_RE.test(username) ||
        !passwordOk(password) ||
        !REGISTER_ROLES.includes(role)
      ) {
        return fail(400, "invalid_input");
      }
      if (await findUser(client, username)) return fail(409, "username_exists");
      await client.execute({
        sql: `INSERT INTO mgmt_users
                (username, name, password_hash, role, status, is_primary_admin, theme, created_at)
              VALUES (?, ?, ?, ?, 'pending', 0, 'dark', ?)`,
        args: [username, name, hashPassword(password), role, nowISO()],
      });
      await audit(client, username, "users", "register", `${name} (${role}) pending approval`);
      return ok({ username, status: "pending" });
    }

    if (action === "login") {
      const username = cleanStr(body.username, 50).trim().toLowerCase();
      const password = String(body.password || "");
      if (!username || !password) return fail(400, "invalid_input");
      const user = await findUser(client, username);
      if (!user || !user.password_hash || !verifyPassword(password, user.password_hash)) {
        return fail(401, "invalid_credentials");
      }
      if (user.status === "pending") return fail(403, "pending_approval");
      if (user.status === "disabled") return fail(403, "disabled");
      if (user.status !== "active") return fail(403, "disabled");
      const sessionToken = await createSession(client, username);
      return ok({ token: sessionToken, user: publicUser(user) });
    }

    // ---------------- authenticated ----------------
    const known =
      ANY_AUTH_ACTIONS.has(action) ||
      ADMIN_ACTIONS.has(action) ||
      Object.prototype.hasOwnProperty.call(ACTION_ROLES, action);
    if (!known) return fail(400, "unknown_action");

    const auth = await authUser(client, token);
    if (!auth) return fail(401, "unauthorized");
    const actor = auth.user.username;
    const role = auth.user.role;

    if (ADMIN_ACTIONS.has(action) && role !== "admin") {
      return fail(403, "forbidden");
    }
    if (ACTION_ROLES[action] && !ACTION_ROLES[action].includes(role)) {
      return fail(403, "forbidden");
    }

    switch (action) {
      case "me":
        return ok({ user: publicUser(auth.user) });

      case "logout":
        await client.execute({
          sql: "DELETE FROM mgmt_sessions WHERE token = ?",
          args: [auth.token],
        });
        return ok({});

      case "set-theme": {
        const theme = cleanStr(body.theme, 20).trim();
        if (!["dark", "light"].includes(theme)) return fail(400, "invalid_input");
        await client.execute({
          sql: "UPDATE mgmt_users SET theme = ? WHERE username = ?",
          args: [theme, actor],
        });
        const fresh = await findUser(client, actor);
        return ok({ user: publicUser(fresh) });
      }

      case "change-password": {
        const current = String(body.currentPassword || "");
        const next = String(body.newPassword || "");
        if (!passwordOk(next)) return fail(400, "weak_password");
        if (!auth.user.password_hash || !verifyPassword(current, auth.user.password_hash)) {
          return fail(401, "invalid_credentials");
        }
        await client.execute({
          sql: "UPDATE mgmt_users SET password_hash = ? WHERE username = ?",
          args: [hashPassword(next), actor],
        });
        await client.execute({
          sql: "DELETE FROM mgmt_sessions WHERE username = ? AND token != ?",
          args: [actor, auth.token],
        });
        await audit(client, actor, "users", "change-password", "Password changed, other sessions revoked");
        return ok({});
      }

      case "state":
        return ok(await buildState(client, auth.user));

      // ---------------- customers / devices / leads ----------------
      case "save-customer": {
        const input = body.customer;
        if (!input || typeof input !== "object") return fail(400, "invalid_input");
        const existing = input.id ? await getBlob(client, "customers", input.id) : null;
        const customer = {
          ...(existing || {}),
          ...input,
          id: existing ? existing.id : cleanStr(input.id, 100) || genId("cust"),
          name: cleanStr(input.name ?? existing?.name, 200).trim(),
          phone: cleanStr(input.phone ?? existing?.phone, 50).trim(),
          email: emailKey(input.email ?? existing?.email),
          guest: !!(input.guest ?? existing?.guest),
          createdAt: existing?.createdAt || nowISO(),
          updatedAt: nowISO(),
        };
        if (!customer.name) return fail(400, "invalid_input");
        await putBlob(client, "customers", customer);
        await audit(client, actor, "customers", "save-customer", `${customer.name} (${customer.id})`);
        return ok({ customer });
      }

      case "save-device": {
        const input = body.device;
        if (!input || typeof input !== "object") return fail(400, "invalid_input");
        const existing = input.id ? await getBlob(client, "devices", input.id) : null;
        const device = {
          ...(existing || {}),
          ...input,
          id: existing ? existing.id : cleanStr(input.id, 100) || genId("dev"),
          model: cleanStr(input.model ?? existing?.model, 200).trim(),
          category:
            cleanStr(input.category ?? existing?.category, 100).trim() ||
            inferCategory(input.model ?? existing?.model),
          createdAt: existing?.createdAt || nowISO(),
          updatedAt: nowISO(),
        };
        if (!device.model) return fail(400, "invalid_input");
        await putBlob(client, "devices", device);
        await audit(client, actor, "devices", "save-device", `${device.model} (${device.id})`);
        return ok({ device });
      }

      case "save-lead": {
        const input = body.lead;
        if (!input || typeof input !== "object") return fail(400, "invalid_input");
        const existing = input.id ? await getBlob(client, "leads", input.id) : null;
        const lead = {
          ...(existing || {}),
          ...input,
          id: existing ? existing.id : cleanStr(input.id, 100) || genId("lead"),
          name: cleanStr(input.name ?? existing?.name, 200).trim(),
          phone: cleanStr(input.phone ?? existing?.phone, 50).trim(),
          email: emailKey(input.email ?? existing?.email),
          status: cleanStr(input.status ?? existing?.status, 50).trim() || "new",
          createdAt: existing?.createdAt || nowISO(),
          updatedAt: nowISO(),
        };
        if (!lead.name && !lead.phone) return fail(400, "invalid_input");
        await putBlob(client, "leads", lead);
        await audit(client, actor, "leads", "save-lead", `${lead.name || lead.phone} (${lead.id})`);
        return ok({ lead });
      }

      case "convert-lead": {
        const leadId = cleanStr(body.leadId, 100);
        const mode = body.mode === "appointment" ? "appointment" : "customer";
        const lead = await getBlob(client, "leads", leadId);
        if (!lead) return fail(404, "not_found");
        if (lead.status === "converted" && lead.customerId) {
          const customer = await getBlob(client, "customers", lead.customerId);
          const appointment = lead.appointmentId
            ? await getBlob(client, "appointments", lead.appointmentId)
            : null;
          const ticket = lead.ticketRef
            ? await getBlob(client, "tickets", lead.ticketRef)
            : null;
          return ok({ customer, appointment, ticket, lead, duplicate: true });
        }
        const { customer } = await ensureCustomer(client, {
          name: lead.name, phone: lead.phone, email: lead.email,
        });
        let appointment = null;
        let ticket = null;
        if (mode === "appointment") {
          const apptInput = body.appointment || {};
          const result = await bookingToTicket(client, actor, {
            clientRequestId: `lead-convert-${lead.id}`,
            name: lead.name,
            phone: lead.phone,
            email: lead.email,
            deviceCategory: lead.deviceCategory || lead.category,
            model: lead.model || lead.deviceModel,
            service: apptInput.service || lead.service || lead.interest,
            problem: lead.problem || lead.notes,
            date: apptInput.date,
            time: apptInput.time,
            source: "manual",
            notes: apptInput.notes || lead.notes,
          });
          appointment = result.appointment;
          ticket = result.ticket;
        }
        lead.status = "converted";
        lead.customerId = customer.id;
        lead.appointmentId = appointment ? appointment.id : null;
        lead.ticketRef = ticket ? ticket.ref : null;
        lead.convertedAt = nowISO();
        lead.updatedAt = nowISO();
        await putBlob(client, "leads", lead);
        await audit(client, actor, "leads", "convert-lead", `${lead.id} -> ${customer.id} (${mode})`);
        return ok({ customer, appointment, ticket, lead });
      }

      // ---------------- appointments / tickets ----------------
      case "create-appointment": {
        const name = cleanStr(body.name, 200).trim();
        const date = cleanStr(body.date, 20).trim();
        const time = cleanStr(body.time, 20).trim();
        if (!name || !date || !time) return fail(400, "invalid_input");
        const result = await bookingToTicket(client, actor, body);
        return ok(result);
      }

      case "update-appointment": {
        const id = cleanStr(body.id, 100);
        const patch = body.patch && typeof body.patch === "object" ? body.patch : {};
        let appointment = await getBlob(client, "appointments", id);
        if (!appointment) {
          const all = await listBlob(client, "appointments");
          appointment = all.find((a) => a.bookingRef === id) || null;
        }
        if (!appointment) return fail(404, "not_found");
        const allowedStatus = ["pending", "confirmed", "rescheduled", "cancelled", "arrived", "converted"];
        if (patch.status !== undefined && !allowedStatus.includes(patch.status)) {
          return fail(400, "invalid_status");
        }
        const prevStatus = appointment.status;
        for (const field of ["status", "date", "time", "notes", "service"]) {
          if (patch[field] !== undefined) appointment[field] = cleanStr(patch[field], 2000);
        }
        appointment.updatedAt = nowISO();
        await putBlob(client, "appointments", appointment);

        let ticket = appointment.ticketRef
          ? await getBlob(client, "tickets", appointment.ticketRef)
          : null;
        if (
          ticket &&
          (appointment.status === "arrived" || appointment.status === "converted") &&
          ["New Request", "Appointment Scheduled"].includes(ticket.status)
        ) {
          ticket.status = "Device Received";
          if (!ticket.receivedAt) ticket.receivedAt = nowISO();
          ticket.timeline = ticket.timeline || [];
          ticket.timeline.push(
            timelineEntry(actor, `وصل العميل — تم استلام الجهاز (${appointment.bookingRef})`)
          );
          ticket.updatedAt = nowISO();
          ticket.id = ticket.ref;
          await putBlob(client, "tickets", ticket);
        }
        await audit(
          client, actor, "appointments", "update-appointment",
          `${appointment.bookingRef}: ${prevStatus} -> ${appointment.status}`
        );
        return ok({ appointment, ticket });
      }

      case "create-ticket": {
        const name = cleanStr(body.name, 200).trim();
        const model = cleanStr(body.model, 200).trim();
        if (!name || !model) return fail(400, "invalid_input");
        const phone = cleanStr(body.phone, 50).trim();
        const email = emailKey(body.email);
        const { customer } = await ensureCustomer(client, { name, phone, email });
        const deviceCategory =
          cleanStr(body.deviceCategory || body.category, 100).trim() ||
          inferCategory(model);
        const device = await ensureDevice(client, customer, model, deviceCategory, {
          serialNumber: cleanStr(body.serialNumber, 100),
          color: cleanStr(body.color, 100),
        });
        const ref = await nextRef(client, "ticket");
        const ticket = newTicket({
          ref,
          customerId: customer.id,
          customerName: customer.name,
          phone: phone || customer.phone || "",
          email: email || customer.email || "",
          deviceId: device ? device.id : null,
          deviceCategory,
          model,
          problem: cleanStr(body.problem, 2000).trim(),
          source: ["walk-in", "manual"].includes(body.source) ? body.source : "walk-in",
          status: "Device Received",
          receivedAt: nowISO(),
          color: cleanStr(body.color, 100),
          accessories: cleanStr(body.accessories, 500),
          condition: cleanStr(body.condition, 1000),
          serialNumber: cleanStr(body.serialNumber, 100),
          guest: !!customer.guest,
          timeline: [timelineEntry(actor, "تم استلام الجهاز في الفرع")],
        });
        ticket.id = ticket.ref;
        await putBlob(client, "tickets", ticket);
        await audit(client, actor, "repair", "create-ticket", `${ref} (${customer.name}, ${model})`);
        return ok({ ticket, customer, device });
      }

      case "update-ticket": {
        const ref = cleanStr(body.ref, 50);
        const patch = body.patch && typeof body.patch === "object" ? body.patch : {};
        const ticket = await getBlob(client, "tickets", ref);
        if (!ticket) return fail(404, "not_found");
        const changes = [];

        // Linked customer / device edits.
        if (patch.customer && typeof patch.customer === "object" && ticket.customerId) {
          const customer = await getBlob(client, "customers", ticket.customerId);
          if (customer) {
            for (const field of ["name", "phone", "email", "notes"]) {
              if (patch.customer[field] !== undefined) {
                const next = field === "email"
                  ? emailKey(patch.customer[field])
                  : cleanStr(patch.customer[field], 500).trim();
                if (customer[field] !== next) {
                  changes.push(`customer.${field}: ${customer[field] || "—"} -> ${next || "—"}`);
                  customer[field] = next;
                }
              }
            }
            customer.updatedAt = nowISO();
            await putBlob(client, "customers", customer);
            ticket.customerName = customer.name;
            ticket.phone = customer.phone || "";
            ticket.email = customer.email || "";
          }
        }
        if (patch.device && typeof patch.device === "object" && ticket.deviceId) {
          const device = await getBlob(client, "devices", ticket.deviceId);
          if (device) {
            for (const field of ["model", "category", "serialNumber", "color"]) {
              if (patch.device[field] !== undefined) {
                const next = cleanStr(patch.device[field], 200).trim();
                if (device[field] !== next) {
                  changes.push(`device.${field}: ${device[field] || "—"} -> ${next || "—"}`);
                  device[field] = next;
                }
              }
            }
            device.updatedAt = nowISO();
            await putBlob(client, "devices", device);
            ticket.model = device.model;
            ticket.deviceCategory = device.category;
          }
        }

        // Direct ticket fields (ref/approval/timeline/ids are protected;
        // status goes through the approval rule if supplied here).
        const protectedFields = new Set([
          "id", "ref", "customerId", "deviceId", "bookingRef", "appointmentId",
          "approval", "timeline", "createdAt", "customer", "device", "status",
        ]);
        for (const [field, value] of Object.entries(patch)) {
          if (protectedFields.has(field)) continue;
          if (JSON.stringify(ticket[field]) !== JSON.stringify(value)) {
            changes.push(`${field}: ${ticket[field] ?? "—"} -> ${value ?? "—"}`);
            ticket[field] = value;
          }
        }
        if (patch.status !== undefined && patch.status !== ticket.status) {
          if (!WORKFLOW_STATUSES.includes(patch.status)) return fail(400, "invalid_status");
          if (
            patch.status === "Repair In Progress" &&
            (!ticket.approval || ticket.approval.decision !== "approved")
          ) {
            return fail(422, "approval_required");
          }
          changes.push(`status: ${ticket.status} -> ${patch.status}`);
          ticket.status = patch.status;
          if (patch.status === "Device Received" && !ticket.receivedAt) {
            ticket.receivedAt = nowISO();
          }
        }

        ticket.timeline = ticket.timeline || [];
        ticket.timeline.push(
          timelineEntry(
            actor,
            cleanStr(body.auditNote, 1000).trim() ||
              (changes.length ? `تعديل: ${changes.join("؛ ")}` : "تحديث التذكرة")
          )
        );
        ticket.updatedAt = nowISO();
        ticket.id = ticket.ref;
        await putBlob(client, "tickets", ticket);
        await audit(client, actor, "repair", "update-ticket", `${ref}: ${changes.join("; ") || "no field changes"}`);
        return ok({ ticket });
      }

      case "ticket-status": {
        const ref = cleanStr(body.ref, 50);
        const status = cleanStr(body.status, 100).trim();
        const note = cleanStr(body.note, 1000).trim();
        if (!WORKFLOW_STATUSES.includes(status)) return fail(400, "invalid_status");
        const ticket = await getBlob(client, "tickets", ref);
        if (!ticket) return fail(404, "not_found");
        if (
          status === "Repair In Progress" &&
          (!ticket.approval || ticket.approval.decision !== "approved")
        ) {
          return fail(422, "approval_required");
        }
        const prev = ticket.status;
        ticket.status = status;
        if (status === "Device Received" && !ticket.receivedAt) {
          ticket.receivedAt = nowISO();
        }
        ticket.timeline = ticket.timeline || [];
        ticket.timeline.push(
          timelineEntry(actor, `الحالة: ${prev} -> ${status}${note ? ` — ${note}` : ""}`)
        );
        ticket.updatedAt = nowISO();
        ticket.id = ticket.ref;
        await putBlob(client, "tickets", ticket);
        await audit(client, actor, "repair", "ticket-status", `${ref}: ${prev} -> ${status}${note ? ` (${note})` : ""}`);
        return ok({ ticket });
      }

      case "ticket-approval": {
        const ref = cleanStr(body.ref, 50);
        const decision = body.decision;
        if (!["approved", "rejected"].includes(decision)) {
          return fail(400, "invalid_input");
        }
        const ticket = await getBlob(client, "tickets", ref);
        if (!ticket) return fail(404, "not_found");
        ticket.approval = {
          decision,
          at: nowISO(),
          by: actor,
          method: cleanStr(body.method, 200).trim() || "recorded in branch",
          note: cleanStr(body.note, 1000).trim(),
        };
        const prev = ticket.status;
        ticket.status = decision === "approved" ? "Approved" : "Customer Rejected Repair";
        ticket.timeline = ticket.timeline || [];
        ticket.timeline.push(
          timelineEntry(
            actor,
            decision === "approved"
              ? `وافق العميل على الإصلاح (${ticket.approval.method})`
              : "رفض العميل الإصلاح"
          )
        );
        ticket.updatedAt = nowISO();
        ticket.id = ticket.ref;
        await putBlob(client, "tickets", ticket);
        await audit(client, actor, "repair", "ticket-approval", `${ref}: ${decision} (${prev} -> ${ticket.status})`);
        return ok({ ticket });
      }

      case "assign-technician": {
        const ref = cleanStr(body.ref, 50);
        const raw = body.technician;
        const technician =
          typeof raw === "object" && raw !== null
            ? cleanStr(raw.name || raw.id, 200).trim()
            : cleanStr(raw, 200).trim();
        if (!technician) return fail(400, "invalid_input");
        const ticket = await getBlob(client, "tickets", ref);
        if (!ticket) return fail(404, "not_found");
        const prev = ticket.technician || "—";
        ticket.technician = technician;
        if (typeof raw === "object" && raw !== null && raw.id) {
          ticket.technicianId = cleanStr(raw.id, 100);
        }
        ticket.timeline = ticket.timeline || [];
        ticket.timeline.push(timelineEntry(actor, `تعيين فني: ${prev} -> ${technician}`));
        ticket.updatedAt = nowISO();
        ticket.id = ticket.ref;
        await putBlob(client, "tickets", ticket);
        await audit(client, actor, "repair", "assign-technician", `${ref}: ${prev} -> ${technician}`);
        return ok({ ticket });
      }

      // ---------------- tasks ----------------
      case "save-task": {
        const input = body.task;
        if (!input || typeof input !== "object") return fail(400, "invalid_input");
        const existing = input.id ? await getBlob(client, "tasks", input.id) : null;
        const task = {
          ...(existing || {}),
          ...input,
          id: existing ? existing.id : cleanStr(input.id, 100) || genId("task"),
          title: cleanStr(input.title ?? existing?.title, 500).trim(),
          status: cleanStr(input.status ?? existing?.status, 50).trim() || "open",
          createdAt: existing?.createdAt || nowISO(),
          updatedAt: nowISO(),
        };
        if (!task.title) return fail(400, "invalid_input");
        await putBlob(client, "tasks", task);
        await audit(client, actor, "tasks", "save-task", `${task.title} (${task.id})`);
        return ok({ task });
      }

      case "delete-task": {
        const id = cleanStr(body.id, 100);
        const removed = await deleteBlob(client, "tasks", id);
        if (!removed) return fail(404, "not_found");
        await audit(client, actor, "tasks", "delete-task", id);
        return ok({ deleted: id });
      }

      // ---------------- inventory ----------------
      case "inventory-save": {
        const input = body.item;
        if (!input || typeof input !== "object") return fail(400, "invalid_input");
        const existing = input.id ? await getBlob(client, "inventory", input.id) : null;
        const item = normalizeInventoryItem(input, existing);
        if (!item.name) return fail(400, "invalid_input");
        await putBlob(client, "inventory", item);
        await audit(client, actor, "inventory", "inventory-save", `${item.name} (${item.id}) qty=${item.qty}`);
        return ok({ item });
      }

      case "inventory-import": {
        const items = Array.isArray(body.items) ? body.items : null;
        if (!items) return fail(400, "invalid_input");
        let created = 0;
        let updated = 0;
        const saved = [];
        for (const input of items) {
          if (!input || typeof input !== "object") continue;
          const name = cleanStr(input.name, 300).trim();
          if (!name) continue;
          const all = await listBlob(client, "inventory");
          const sku = cleanStr(input.sku, 100).trim();
          const existing = sku
            ? all.find((i) => cleanStr(i.sku, 100).trim().toLowerCase() === sku.toLowerCase())
            : all.find(
                (i) =>
                  nameKey(i.name) === nameKey(name) &&
                  nameKey(i.category) === nameKey(input.category)
              );
          const item = normalizeInventoryItem(input, existing);
          await putBlob(client, "inventory", item);
          if (existing) updated += 1;
          else created += 1;
          saved.push(item);
        }
        await audit(client, actor, "inventory", "inventory-import", `created=${created} updated=${updated}`);
        return ok({ created, updated, items: saved });
      }

      case "inventory-move": {
        const itemId = cleanStr(body.itemId, 100);
        const type = body.type;
        const qty = cleanNum(body.qty, NaN);
        const reason = cleanStr(body.reason, 1000).trim();
        const ticketRef = cleanStr(body.ticketRef, 50).trim() || null;
        if (!["in", "out", "adjust"].includes(type) || !Number.isFinite(qty)) {
          return fail(400, "invalid_input");
        }
        if (role === "engineer" && !(type === "out" && ticketRef)) {
          return fail(403, "forbidden");
        }
        if (type !== "adjust" && qty <= 0) return fail(400, "invalid_input");
        if (type === "adjust" && qty < 0) return fail(400, "invalid_input");
        const item = await getBlob(client, "inventory", itemId);
        if (!item) return fail(404, "not_found");
        const before = cleanNum(item.qty);
        let after;
        if (type === "in") after = before + qty;
        else if (type === "adjust") after = qty;
        else {
          if (qty > before) return fail(422, "insufficient_stock");
          after = before - qty;
        }
        item.qty = after;
        item.updatedAt = nowISO();
        await putBlob(client, "inventory", item);
        const movement = {
          id: genId("mov"),
          itemId: item.id,
          itemName: item.name,
          type,
          qty,
          before,
          after,
          reason,
          ticketRef,
          actor,
          at: nowISO(),
        };
        await putBlob(client, "movements", movement);
        await audit(
          client, actor, "inventory", "inventory-move",
          `${item.name}: ${type} ${qty} (${before} -> ${after})${ticketRef ? ` ticket=${ticketRef}` : ""}${reason ? ` ${reason}` : ""}`
        );
        return ok({ item, movement });
      }

      // ---------------- admin: users ----------------
      case "users-list": {
        const out = await client.execute(
          "SELECT * FROM mgmt_users ORDER BY created_at, username"
        );
        return ok({
          users: out.rows.map((r) => ({
            username: r.username,
            name: r.name || "",
            role: r.role,
            status: r.status,
            isPrimaryAdmin: Number(r.is_primary_admin) === 1,
            createdAt: r.created_at,
          })),
        });
      }

      case "user-add": {
        const name = cleanStr(body.name, 200).trim();
        const username = cleanStr(body.username, 50).trim().toLowerCase();
        const password = String(body.password || "");
        const role2 = cleanStr(body.role, 30).trim();
        if (
          name.length < 2 ||
          !USERNAME_RE.test(username) ||
          !passwordOk(password) ||
          !ROLES.includes(role2)
        ) {
          return fail(400, "invalid_input");
        }
        if (await findUser(client, username)) return fail(409, "username_exists");
        await client.execute({
          sql: `INSERT INTO mgmt_users
                  (username, name, password_hash, role, status, is_primary_admin, theme, created_at)
                VALUES (?, ?, ?, ?, 'active', 0, 'dark', ?)`,
          args: [username, name, hashPassword(password), role2, nowISO()],
        });
        await audit(client, actor, "users", "user-add", `${username} (${role2})`);
        const fresh = await findUser(client, username);
        return ok({ user: publicUser(fresh) });
      }

      case "user-approve":
      case "user-reject":
      case "user-set-role":
      case "user-disable":
      case "user-enable":
      case "user-delete": {
        const username = cleanStr(body.username, 50).trim().toLowerCase();
        if (!username) return fail(400, "invalid_input");
        // Primary admin protection comes first and is absolute.
        if (
          username === PRIMARY_ADMIN &&
          ["user-reject", "user-set-role", "user-disable", "user-delete"].includes(action)
        ) {
          return fail(403, "primary_admin_protected");
        }
        if (action === "user-delete" && username === actor) {
          return fail(403, "cannot_delete_self");
        }
        const target = await findUser(client, username);
        if (!target) return fail(404, "not_found");
        if (Number(target.is_primary_admin) === 1 &&
            ["user-reject", "user-set-role", "user-disable", "user-delete"].includes(action)) {
          return fail(403, "primary_admin_protected");
        }

        if (action === "user-approve") {
          await client.execute({
            sql: "UPDATE mgmt_users SET status = 'active' WHERE username = ?",
            args: [username],
          });
        } else if (action === "user-reject") {
          if (target.status !== "pending") return fail(409, "not_pending");
          await client.execute({
            sql: "DELETE FROM mgmt_users WHERE username = ?",
            args: [username],
          });
        } else if (action === "user-set-role") {
          const newRole = cleanStr(body.role, 30).trim();
          if (!ROLES.includes(newRole)) return fail(400, "invalid_input");
          await client.execute({
            sql: "UPDATE mgmt_users SET role = ? WHERE username = ?",
            args: [newRole, username],
          });
        } else if (action === "user-disable") {
          await client.execute({
            sql: "UPDATE mgmt_users SET status = 'disabled' WHERE username = ?",
            args: [username],
          });
          await client.execute({
            sql: "DELETE FROM mgmt_sessions WHERE username = ?",
            args: [username],
          });
        } else if (action === "user-enable") {
          await client.execute({
            sql: "UPDATE mgmt_users SET status = 'active' WHERE username = ?",
            args: [username],
          });
        } else if (action === "user-delete") {
          await client.execute({
            sql: "DELETE FROM mgmt_sessions WHERE username = ?",
            args: [username],
          });
          await client.execute({
            sql: "DELETE FROM mgmt_users WHERE username = ?",
            args: [username],
          });
        }
        await audit(client, actor, "users", action, username);
        const fresh = await findUser(client, username);
        return ok({ user: fresh ? publicUser(fresh) : null, username });
      }

      default:
        return fail(400, "unknown_action");
    }
  } catch (err) {
    console.error("[management] failed:", action, err?.message);
    return fail(502, "management_unavailable");
  }
}

function normalizeInventoryItem(input, existing) {
  const pick = (field, fallback = "") =>
    input[field] !== undefined ? input[field] : existing?.[field] ?? fallback;
  return {
    ...(existing || {}),
    ...input,
    id: existing ? existing.id : cleanStr(input.id, 100) || genId("inv"),
    name: cleanStr(pick("name"), 300).trim(),
    category: cleanStr(pick("category"), 100).trim(),
    compatibleDevices: Array.isArray(pick("compatibleDevices", []))
      ? pick("compatibleDevices", [])
      : cleanStr(pick("compatibleDevices"), 500)
          .split(",")
          .map((s) => s.trim())
          .filter(Boolean),
    sku: cleanStr(pick("sku"), 100).trim(),
    qty: cleanNum(pick("qty", 0)),
    minStock: cleanNum(pick("minStock", 0)),
    costPrice: cleanNum(pick("costPrice", 0)),
    sellingPrice: cleanNum(pick("sellingPrice", 0)),
    supplier: cleanStr(pick("supplier"), 200).trim(),
    location: cleanStr(pick("location"), 200).trim(),
    createdAt: existing?.createdAt || nowISO(),
    updatedAt: nowISO(),
  };
}

// ------------------------------------------------------------- HTTP layer
function readBody(req) {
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
        req.bodyTooLarge = true;
        if (typeof req.destroy === "function") req.destroy();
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
    req.on("close", () => done(null));
    req.on("error", () => done(null));
  });
}

export default async function handler(req, res) {
  const origin = req.headers && req.headers.origin;
  if (origin && ALLOWED_ORIGINS.includes(origin)) {
    res.setHeader("Access-Control-Allow-Origin", origin);
  }
  res.setHeader("Vary", "Origin");
  res.setHeader("Access-Control-Allow-Methods", "POST, OPTIONS");
  res.setHeader("Access-Control-Allow-Headers", "Content-Type, Authorization");
  if (req.method === "OPTIONS") {
    res.statusCode = 204;
    return res.end();
  }
  if (req.method !== "POST") {
    res.setHeader("Allow", "POST, OPTIONS");
    return sendJson(res, 405, { ok: false, error: "method_not_allowed" });
  }
  const url = new URL(req.url || "/api/management", "http://localhost");
  const action = url.searchParams.get("action") || "";
  const body = await readBody(req);
  if (!body) {
    if (req.bodyTooLarge) {
      return sendJson(res, 413, { ok: false, error: "payload_too_large" });
    }
    return sendJson(res, 400, { ok: false, error: "bad_json" });
  }
  const authHeader = req.headers && req.headers.authorization;
  const token =
    typeof authHeader === "string" &&
    authHeader.toLowerCase().startsWith("bearer ")
      ? authHeader.slice(7).trim()
      : "";
  const result = await handleAction(action, body, token);
  return sendJson(res, result.status, result.json);
}

// Exported for the local test harness (and only used there).
export { handleAction };
export const __internals = { getClient, WORKFLOW_STATUSES, STAGE_MAP };
