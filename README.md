# Macintosh — Native Customer App

A native SwiftUI customer app for **Macintosh** (Apple repair & service,
Dokki branch: 73 Zahraa Street, open Sunday–Thursday 10:00 AM–8:00 PM),
for iPhone, iPad, Mac and iMac. One project, two targets (iOS + macOS),
following the same structure as the Macintosh intake project.

> **Platforms:** iPhone, iPad, Mac (MacBook + iMac) only. No other Apple
> device family is a platform or a catalog entry for this app.

> **The reception dashboard is a separate website and is NOT in this repo.**
> This repo is the customer-facing native app only.

## What it is

- **Customer app** — book a repair in 6 steps, track it through 9 stages,
  keep a Device Passport per device, approve repairs, and chat with the
  AI assistant.
- **Home** — services, offers, branch info, quick booking.
- **Bookings** — upcoming and past bookings with status.
- **My Devices / Device Passport** — each device's repair history,
  inspection reports, and condition photos.
- **Tracking** — 9-stage live repair progress with notifications.
- **Repair approval** — review the diagnosis and quote, approve or decline.
- **AI assistant** — floating robot mascot, powered by Google Gemini Flash
  (see setup below); answers without an API key in simulated mode.
- **Auth** — email/phone/username login, Google/Apple sign-in, guest mode.
  Staff accounts are created by the owner admin only, in
  Profile → Admin — Staff Account Approvals; a new staff account stays
  Pending until the owner admin approves it. There is no staff sign-up
  link on the login screen.
- **Arabic / English**, light / dark mode (default: light).
- **Admin approval (staff only)** — customers are auto-approved: they
  register, verify the OTP, and enter the app immediately. A new staff
  account is Pending until the owner admin (Mohamed Maged) approves it;
  pending/rejected staff cannot sign in. The admin signs in with his
  demo username + password (labelled DEMO constants in `AppStore.swift`
  — the real backend replaces them later) and approves/rejects in
  Profile → Admin — Staff Account Approvals.

## Brand

- Black + orange. Accent orange: **#F47A20** (`AccentColor` in the asset catalog).
- Logos in `Macintosh/Assets.xcassets`: `LogoLight` (black "intosh", for
  light backgrounds) and `LogoDark` (white "intosh", for dark backgrounds),
  plus the `RobotAssistant` mascot image.
- **App icon: placeholder included.** `AppIcon.appiconset` ships a
  placeholder icon generated from the `LogoDark` wordmark (white "intosh"
  on black, 1024×1024 + all required sizes). Replace it with the real
  brand mark in Xcode before the App Store submission.

## Project structure

```
macintosh-native-app/
├── README.md
├── .gitignore
├── Macintosh/                      # iOS + macOS app target sources
│   ├── Info.plist
│   ├── Macintosh.entitlements      # Mac sandbox entitlements
│   ├── PrivacyInfo.xcprivacy
│   ├── Assets.xcassets/
│   │   ├── AppIcon.appiconset/     # Placeholder icon (LogoDark wordmark on black) — replace with the real brand mark before submission
│   │   ├── AccentColor.colorset/   # #F47A20
│   │   ├── LogoLight.imageset/     # Artboard_2.png (black "intosh")
│   │   ├── LogoDark.imageset/      # Artboard_1.png (white "intosh")
│   │   └── RobotAssistant.imageset/ # robot mascot
│   ├── *.swift                     # app entry, models, services
│   └── Views/                      # screens
└── Macintosh.xcodeproj/            # Xcode project: iOS + macOS targets only
```

> The `.swift` files under `Macintosh/` and `Macintosh/Views/` are the app
> sources; this repo also provides the plist / entitlements / privacy /
> assets / docs. Device families are iPhone, iPad and Mac only.

## How to open in Xcode (on a Mac)

1. Copy this whole folder to the Mac (AirDrop, USB, or `git clone` if it
   is pushed to a repo).
2. Open `Macintosh.xcodeproj` in Xcode — the project already contains the
   iOS target (`Macintosh-iOS`) and the Mac target (`Macintosh-Mac`);
   do **not** create a new project. (The Mac target is a native macOS
   destination sharing the same SwiftUI code, like the intake project —
   Mac Catalyst is *not* used.)
3. **Signing:** select the project → target → Signing & Capabilities →
   tick "Automatically manage signing", pick your team.
   - A **free Apple ID** works for running on your own devices (7-day
     provisioning, a few devices).
   - An **Apple Developer Program membership ($99/year)** is required to
     distribute on the App Store and to use TestFlight.
4. Pick the scheme (iOS device/simulator or "My Mac"), then **⌘R** to
   build and run. First build on a real Mac: expect a handful of fixes
   (see "Not verified" below) — fix, rebuild, repeat.

## Bundle IDs

| Target | Bundle ID |
|---|---|
| iPhone / iPad app | `com.macintosh.app` |
| Mac app | `com.macintosh.app.mac` |

Change any of these in Xcode if they are already taken.

## Gemini Flash assistant setup

The in-app AI assistant uses **Google Gemini Flash**.

1. Get an API key at [Google AI Studio](https://aistudio.google.com)
   (free tier is enough for the assistant's usage).
2. In the app: **Profile → Settings → Smart Assistant → paste your Gemini API key**.
3. The key is stored in the **Keychain** on the device only. It is never
   sent to Macintosh servers, never committed to the repo, and never
   hardcoded in source. **Never hardcode an API key in any `.swift` file.**
4. Without a key, the assistant runs in **simulated fallback mode**:
   it answers from built-in canned replies (branch hours, booking help,
   repair stages). It is clearly a demo in that mode — it does not call
   any real model.
5. With or without a key, the assistant answers from the customer's
   **real data** (their devices, repair stages, proposals, warranty, and
   the EGP 50 inspection fee) plus Macintosh facts, and it executes
   language/theme commands from the chat ("dark mode", "English",
   "الوضع الليلي").

## What is simulated (honest list)

- **Email / phone / username login** — local demo accounts only; no backend
  auth yet. Owner-admin sign-in uses the DEMO username + password in
  `AppStore.swift` (labelled as demo; replace with real auth later).
- **OTP** — demo code **`123456`** always works; no SMS is sent.
- **Google / Apple sign-in** — simulated buttons; no real OAuth flow.
- **Payments** — there is no in-app payment. Inspection fee (EGP 50) and
  repair payment happen **at the branch only** (InstaPay, Visa, Apple Pay,
  Vodafone Cash).
- **WhatsApp** — one-tap `wa.me` handoff only (opens WhatsApp with a
  prefilled message). There is **no WhatsApp Cloud API integration and
  no Cloud API keys** in this project.
- **Device diagnostics** — see "App Store limits" below.

## App Store limits (platform facts)

- **iOS cannot read the serial number, battery cycle count, or other
  hardware identifiers.** On iPhone/iPad the user (or employee) enters
  the model and serial manually, or picks the model from the built-in
  catalog.
- **Mac reads more:** on macOS the app can run `system_profiler` /
  `ioreg` to report model, chip, RAM, storage, and battery health.
  That is why the same codebase behaves differently per platform —
  by design, not by bug.
- **Camera / microphone / photos** are used only with permission, for
  intake photos and the microphone test (see `Info.plist` usage strings).

## TestFlight + App Store upload

1. In Xcode: Product → Archive (with the iOS scheme, "Any iOS Device").
2. Organizer → Distribute App → **App Store Connect** → Upload.
   (Needs the $99/year Apple Developer Program membership.)
3. App Store Connect → TestFlight → add internal testers (the Macintosh
   team) for the first builds; external testers after the first stable
   build.
4. For the Mac target: archive with the Mac scheme and upload the same
   way; the Mac App Store listing is separate from the iOS listing.
5. Fill in App Store Connect metadata before submission: description,
   screenshots (iPhone 6.5", iPad 12.9", Mac), privacy policy URL, and
   the privacy manifest (`PrivacyInfo.xcprivacy` is already in the repo).

## Branch & hours (source of truth)

- Branch: **73 Zahraa Street, Dokki**
- Hours: **Sunday–Thursday, 10:00 AM–8:00 PM**; closed Friday & Saturday
- Water-resistant ≠ waterproof: never promise waterproofing after a repair.

## Not verified — read this first

- **This project has never been compiled.** It was written on a Linux VM
  with no Xcode, so no build, no simulator run, and no device test has
  happened. A full static pass was done on 2026-12-05 (brace/paren
  balance, pbxproj completeness, plist/JSON validity, no emoji, no
  other-device references, correct brand orange #F47A20, auth-flow checks) and
  the issues it found were fixed — but only Xcode on a Mac can prove
  the build.
- The **first build on a Mac will still need checking** — expect possible
  missing imports, API availability issues, and signing/entitlement
  prompts. That is normal for a first build; fix them in Xcode and rebuild.
- The `Macintosh.xcodeproj` in this repo has two targets only
  (iOS + macOS). It has never been opened in Xcode
  on a Mac yet.
- The app icon in the repo is a **placeholder** (see Brand above) —
  replace it with the real brand mark before App Store submission.
- No real backend exists yet: login, OTP, payments, and WhatsApp are
  simulated or handoff-only as listed above.
