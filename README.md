# Macintosh Customer App — live site + email OTP backend

Live: https://macintosh-customer-app.vercel.app/
Repo: https://github.com/mohamedmagedadobe-source/macintosh-customer-app

## What is in this folder

- `index.html` — the customer app (single-file export of the Macintosh Smart
  Repair Experience). Registration / forgot-password now send a **real**
  6-digit code by email instead of the old demo code `123456`.
- `api/send-code.js` — `POST /api/send-code` `{ email, purpose }` → sends the
  code via Gmail SMTP and returns a signed HMAC token (the code is never
  returned). Code valid 10 minutes. Rate limit: 5 sends/hour per email,
  min 30 seconds between sends.
- `api/verify-code.js` — `POST /api/verify-code` `{ token, code }` → checks
  the code against the token. No database: the token carries the code hash
  + expiry.
- `api/_lib.js` — shared HMAC token helpers + rate limiting.
- `package.json` — only dependency is `nodemailer`.
- `vercel.json` — serverless-function config.

## Deploy (Git-connected, so the API functions run)

The old Vercel Drop deployment was static-only and cannot run `/api/*`.
Deploy this folder from Git instead:

1. Push this folder to the repo `mohamedmagedadobe-source/macintosh-customer-app`
   (branch `main`, root of the repo).
2. In Vercel (same account/team **Maged**): **Add New → Project → Import**
   the repo. Framework preset: **Other**. Build command: *(leave empty)*.
   Output directory: *(leave empty / root)*. Deploy.
3. The site stays on the same domain `macintosh-customer-app.vercel.app`
   (the Drop deployment is replaced by the Git deployment).

## Environment variables (Vercel → Project → Settings → Environment Variables)

Set these in the Vercel dashboard from Mohamed's own browser. **Never put
them in code, in Git, or in chat.**

| Variable | Value |
|---|---|
| `GMAIL_USER` | `mohamedmagedadobe@gmail.com` (the sender mailbox) |
| `GMAIL_APP_PASSWORD` | The Gmail App Password named **Macintosh** created on that account (16 characters, no spaces). Create/rotate it at Google Account → Security → App passwords. |
| `OTP_SECRET` | A long random secret for signing the OTP tokens, e.g. generated with `openssl rand -hex 32`. Changing it invalidates outstanding codes. |

After adding/changing env vars, **redeploy** the project in Vercel.

## Test

1. Open the live site → Create Account with a real email → a 6-digit code
   must arrive in that inbox within a minute.
2. Forgot Password with the same email → code arrives, entering it opens
   the reset screen.
3. Wrong/expired code → clear error, no access.
4. If the API is not configured, the app shows "email service unavailable"
   instead of any demo code.

## Notes / limits

- The app itself is still a static single-page app: it stores no passwords
  server-side and login accepts the typed password for a known email (as
  before). The OTP gate is the real security step for registration and
  password reset; a real password store needs a proper backend + database.
- Rate limiting is in-memory per function instance (best-effort on Vercel).
- Apple Sign-In still needs its Service ID; Google Sign-In is already live
  with the real Client ID embedded in `index.html`.
