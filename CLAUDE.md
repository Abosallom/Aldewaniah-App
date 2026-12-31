# Aldewaniah App — project brief for Claude

Bilingual (Arabic-default/RTL, English) private members' club app ("الديوانية").
Two front-ends share ONE backend (Firebase project `aldewaniah-45158` + Cloudflare Workers):

- **Web app** (repo root: `index.html`, `js/`, `css/`) — live at app.aldewaniah.com (GitHub Pages). Service-worker versioned (`sw.js`).
- **Native iOS app** (`AldewaniahNative/`) — full SwiftUI rewrite, ~30 files. THIS is the active codebase; it replaced the old Capacitor wrapper (`mobile/`, now legacy).
- `whitelabel/` = config-driven rebrandable copy (demo brand "Majlis"). `worker/` = Cloudflare Workers source.

Theme (aldewaniah.com): cream #F5F0E6, navy #1A2744, maroon #722F37, gold #C2A050, ink #1D1E20. Font: Cairo (bundled in `AldewaniahNative/AldewaniahNative/Fonts/`, PostScript names `Cairo-Regular`/`Cairo-Bold`).

## Current state (2026-12-30)

- **App Store: version 1.2 is LIVE** (since 2026-07-16). Bundle `com.aldewaniah.app`, App ID 6785237885, Team 84U5WFJU67 (individual acct, Apple ID abosallom911@gmail.com). It requires iOS 26.5 (an Xcode default nobody chose), so older iPhones can't install it.
- **Version 1.3 (build 4) was uploaded for TestFlight on 2026-12-30, NOT released on the App Store** (a build 3 already existed there): minimum iOS 17, push notifications (`PushService.swift`), admin check-in log (`AttendanceLog.swift`), pause screen, live approval, home-server support, 6 AM check-in rollover fix, Arabic alignment fixes.
- **Push needs the `aldewaniah-push` Cloudflare Worker, which is not deployed** (404 as of 2026-12-30). Steps: `SETUP-PUSH.md`. Until then sends fail silently.
- `deploy.yml` publishes ONLY the listed site files; a new top-level web file must be added to its copy list.
- The repo is PUBLIC: never write passwords or test codes in any file. Reviewer login is reviewer@aldewaniah.com; its password lives in App Store Connect → App Review.
- `ios-release.yml` still builds the OLD Capacitor wrapper: don't run it for the native app.
- Baloot GAME (web, ~4,600 lines) intentionally hidden from Sections — future native rebuild.
- Buzzer/Members/everything else is native now; NO WebScreen fallbacks remain in normal flows except legacy routes.

## Home server (server/) — replaces Firestore + Workers, NOT live yet (2026-12-30)

- Aziz's choice (2026-12-31): move everything to Oracle Always Free in Saudi Arabia (app, data, small AI model) plus the home PC (strong AI, hourly copy of the data, later the smart devices). Login codes stay by SMS through Firebase; WhatsApp is also fine with them. Zero dependencies, Node 24+. Setup (`server/setup-linux.sh`) and go-live steps: `server/README.md`.
- Private data lives in `~/AldewaniahData`, never in this public repo.
- Web app: `js/backend.js` swaps `firebase.firestore()` for the server only when `window.BACKEND` is set (the server injects it). On GitHub Pages it does nothing.
- Firebase stays for login (SMS) and push delivery only. `server/rules.js` mirrors `firestore.rules`; change both.
- **Native app switches by itself:** `Backend.swift` is the ONLY file that imports FirebaseFirestore. At launch it asks
  `app.aldewaniah.com/health`; the home server answers `server: "aldewaniah"` → everything goes there; GitHub Pages' 404 → Firestore + Workers.
  So pointing the domain at the PC is the whole switch, and pointing it back undoes it (from the next app launch).
- Buzzer: website and iPhone share `buzzer/{code}`. Members open rooms; website visitors (anonymous login) can join and buzz. Realtime Database is no longer used.
- Tests: `server/README.md` → Tests (server, website connector, iPhone data layer, iPhone walkthrough).

## Native app architecture (AldewaniahNative/)

- Xcode 16 synchronized folder project (`objectVersion 77`): files dropped into `AldewaniahNative/AldewaniahNative/` auto-join the target. Physical `Info.plist` at `AldewaniahNative/Info.plist` (project root, NOT the synced folder) with `GENERATE_INFOPLIST_FILE=NO`.
- Entry: `AldewaniahApp.swift` (AppDelegate: FirebaseApp.configure → AppTheme.configure → notification-auth + registerForRemoteNotifications; swizzling DISABLED via real boolean `FirebaseAppDelegateProxyEnabled=false` in Info.plist).
- `Session.swift` = auth state machine (loading/signedOut/pending/approved). Phone auth = APNs silent push (NO reCAPTCHA); `sendCode` guards on `Auth.auth().apnsToken != nil`. Members resolve via `members/{phoneE164}`; approved users self-register `directory/{uid}` + `uidmap/{phone}`.
- Firestore collections (shared with web, keep shapes IDENTICAL): `members` (doc id = +966… phone), `directory` (doc id = uid), `messages` (group chat), `dms/{tid}/msgs` (tid = sorted "uidA_uidB"), `checkins` (doc id = uid_day, day "yyyy-M-d" from 6AM-shifted clock), `splits` (new shape has `parts:[{uid,name,amount,paid}]`), `polls`, `events`, `reports`, `suggestions`, `giftcodes` (+`_template`), `buzzer/{code}/buzzes`, `config/app` (maintenance), `config/checkin` (geofence).
- Cloudflare Workers: media `https://aldewaniah-media.mulhaqdb.workers.dev` (POST /upload?dir=chat, POST /sign {keys}, GET /list, POST /delete; Bearer = Firebase ID token), AI `https://aldewaniah-ai.mulhaqdb.workers.dev/chat`.
- Perf utilities in `PerfUtils.swift`: `Fmt` (cached DateFormatters — NEVER create DateFormatter per row), `CachedImage` (NSCache-backed, use instead of AsyncImage), `VideoThumb` (AVAssetImageGenerator poster), `downscaleJPEG` (off-main encode). `Appearance.swift`: `Haptics`, `.pressable()`, `BouncyButtonStyle`, Cairo UITabBar/UINavigationBar.
- Swift gotchas hit repeatedly: services exposing model types via @Published must be `fileprivate` (not `private`); `import Combine` needed for ObservableObject+@Published; Firestore completion closures take 2 args `{ snap, _ in }`.

## Firebase / signing facts

- **SMS codes need a billing account on the Firebase project** (Google's rule since September 2024); on 2026-12-31 the project was still on the free Spark plan. Saudi Arabia is the only allowed SMS region.

- iOS Firebase app for `com.aldewaniah.app`: GOOGLE_APP_ID `1:1002479285436:ios:ddb1cf4d58d2559c3cccb9`. Phone-auth callback URL scheme in Info.plist CFBundleURLTypes must be `app-` + GOOGLE_APP_ID with `:`→`-` (already set). No OAuth client (no REVERSED_CLIENT_ID) — by design.
- APNs auth key `AuthKey_QLVF44MWFP.p8` (Key ID QLVF44MWFP) uploaded to Firebase Cloud Messaging for BOTH dev+prod slots of the com.aldewaniah.app Firebase app.
- `AldewaniahNative.entitlements` `aps-environment` is currently **production** (required for store archives). For device debug builds flip to `development`, then back before archiving.
- Old dev bundle `com.aldewaniah.AldewaniahNative` still registered in Firebase (harmless).
- Firebase console + App Store Connect + Apple Developer logins are MFA-gated — Aziz signs in himself (never type his passwords).
- CRITICAL crash lesson: `verifyPhoneNumber` fatalErrors at its first line if the callback URL scheme isn't registered — check CFBundleURLTypes whenever GOOGLE_APP_ID changes.

## Build / release workflow

- Debug to device: `xcodebuild -project AldewaniahNative/AldewaniahNative.xcodeproj -scheme AldewaniahNative -destination 'platform=iOS,name=iPhone A' build` (or open Xcode). Device "iPhone A" pairs over WiFi.
- Store release: bump `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in project.pbxproj (all app-target configs), entitlements → production, Archive (Any iOS Device arm64), Distribute → App Store Connect. dSYM "Upload Symbols Failed" warnings for Firebase frameworks are harmless.
- ASC flow: version "+" in sidebar → What's New → Add Build → export compliance = "None of the algorithms" → Save → Add for Review → Submit. Keep "Manually release this version".
- App display name = `CFBundleDisplayName` **الديوانية** in Info.plist — don't lose it.
- Past App Review rejections (all pre-fixed, don't regress): placeholder icons; demo login broken; permission strings must be plain English; UGC needs report+block everywhere (group chat AND DMs have it).

## Aziz's preferences

- Non-technical; explain simply, do the work end-to-end, verify by building/running before claiming done.
- Wants a "real app" feel: haptics, spring animations, dynamic interactions everywhere.
- Arabic-first UI; every string via `Lang.t2(ar, en)`.
- Guests browse freely; member-only features are HIDDEN (not locked): Chat tab, community sections, check-in.
