# Native SwiftUI Migration Plan — Aldewaniah iOS App

_Last updated: 2026-07-14_

## Goal

Turn the iOS app from a web app running inside a WKWebView (the current Capacitor setup) into a **genuinely native app**, where every screen is built with Apple's SwiftUI and native iOS controls. Motivation: it should *feel* like a real app, perform well, and be unmistakably native (not a "web wrapper").

## The approach: phased migration, not a big-bang rewrite

We rebuild **one screen at a time in SwiftUI**, while the screens we haven't migrated yet keep working inside a WKWebView. On day one the app is mostly web with a native shell; by the end it's fully native, with no WebView left. This lets us **ship continuously and prove the approach before betting months on it**, instead of disappearing for half a year and hoping it compiles.

```
  Today                Phase 1            Phase 3            Final
 ┌───────────┐       ┌───────────┐      ┌───────────┐     ┌───────────┐
 │  WKWebView │       │  Native   │      │  Native   │     │  Native   │
 │  (whole    │  -->  │  shell +  │ -->  │  shell +  │ --> │  100%     │
 │   app is   │       │  1 native │      │  ~half    │     │  SwiftUI  │
 │   web)     │       │  screen   │      │  native   │     │  no web   │
 └───────────┘       └───────────┘      └───────────┘     └───────────┘
```

## What stays exactly the same (this is the good news)

The **entire backend is reused, untouched**:

- **Firebase Auth** — same phone/email login, same users. Native uses the Firebase iOS SDK.
- **Firestore** — same collections, same documents, the same `firestore.rules`. Native uses the Firestore iOS SDK, which talks to the same database. A screen rebuilt in SwiftUI reads/writes the identical data the web screen did.
- **The two Cloudflare Workers** (R2 media, AI assistant) — unchanged; called from Swift with `URLSession` instead of `fetch`.
- **The website** — the existing web app keeps serving `app.aldewaniah.com` as before. Nothing about the website changes.

So the only things being rebuilt are the **UI** and the **Baloot game engine** (a pure-logic port). Everything data-related is stable.

## What changes / the honest costs

- **You lose "one codebase = website + app" for the app.** Today the website *is* the app. After this, the website (web) and the iOS app (SwiftUI) are two separate front-ends over the same backend. A new feature has to be built twice: once in web, once in Swift. This is the fundamental trade you're making for a native feel.
- **Two-tab-bars problem during migration.** For a short while the app has native chrome wrapping web screens; we design so the seams don't show (shared theme, native tab bar always).
- **My working limits, stated plainly:**
  - I can **write** all the Swift/SwiftUI code and save it to your project folder.
  - I **cannot compile or run Swift** in my sandbox — there's no Xcode toolchain here. So I can't catch every compile error myself; you build in Xcode and paste me any errors, I fix them. This loop is slower than how we iterate on the web app.
  - I can **click** in Xcode (build ▶, Archive, Upload) but **cannot type** into it or Terminal (security tier). So `pod install`, `npm`, and typing into the editor happen on your Mac; I drive the click-only parts and write the files.
- **App Store:** each phase can ship as a normal update to your existing app (build 1.1(x)). Because more of the app becomes native each release, the Guideline 4.2 "web wrapper" risk *drops* over time.

## Technical architecture

**Project:** we evolve the existing `mobile/ios/App` Xcode project. SwiftUI's `App` + `TabView` becomes the root and owns navigation. Capacitor is retired gradually (kept only as long as any web screen remains, to serve the bundled web assets + its plugins).

**The bridge (most important piece):** un-migrated screens render in a reusable `WebScreen` — a `UIViewRepresentable` wrapping `WKWebView` that loads the corresponding section of the web app. The tricky part is **auth continuity**: native screens sign in with the Firebase iOS SDK, but the web screens also need a signed-in Firebase user. Plan: native owns the login; we hand the WebView a session (via a Firebase custom-token / `signInWithCredential` handshake injected into the page) so both sides share the same authenticated user. This bridge is built and hardened in Phase 1 before anything else depends on it.

**Theming (native):** a `Theme` file with the brand palette from aldewaniah.com — cream `#F5F0E6`, navy `#1A2744`, maroon `#722F37`, gold `#C2A050`, ink `#1D1E20` — plus the **Tajawal** Arabic font, and app-wide right-to-left via `.environment(\.layoutDirection, .rightToLeft)`. Every native screen uses these so it matches the website and reads correctly in Arabic.

## Migration order (easiest + highest-payoff first, hardest last)

**Phase 1 — Foundation (prove the pattern, then ship).**
Native SwiftUI shell + native tab bar; Theme (colors/font/RTL); Firebase iOS SDK (Auth + Firestore) wired up; the `WebScreen` WebView bridge with auth continuity so **every current tab still works**; and **one fully-native screen — Home / Check-in** (Firestore attendance list + geolocation gate) to prove native↔Firestore↔Workers end-to-end. Ship this as a normal build.

**Phase 2 — The calculators & tools (fast native wins, near-zero risk).**
Baloot calculator, Trix calculator, Roulette, and Times/Prayer-times/Qibla. These are self-contained local logic — ideal early native screens, big "feels native" payoff, and they don't touch the auth bridge much.

**Phase 3 — Chat + Direct Messages (biggest everyday feel win).**
Native chat with Firestore real-time listeners, media (photos/voice/video) via the R2 Worker, native message bubbles, keyboard handling that a WebView can't match.

**Phase 4 — Community screens.**
Sections hub, Members directory + Profiles, Gallery, Split (قطّة), Calendar, Polls, Buzzer.

**Phase 5 — Admin.**
The full admin console (member management, maintenance/pause, reports, suggestions, geofence, directory). Large, so it gets its own phase.

**Phase 6 — Auth + assistants, fully native.**
Native login UI, plus **native phone/SMS login via APNs (no reCAPTCHA)** — already scoped in `SETUP-NATIVE-PHONE-AUTH.md`, this phase finishes it. AI assistant + maintenance page. After this, the auth bridge can be removed.

**Phase 7 — The Baloot game (the crown jewel, saved for last).**
~4,600 lines today. Two parts: (a) **port the deterministic engine** (`baloot-engine.js`) to Swift — it's pure, seeded, and already has a 10,000-game test harness, so we can verify the Swift port produces identical games; (b) rebuild the card table/animations natively (SpriteKit or SwiftUI Canvas). This is the hardest and highest-performance-payoff piece, done last when we have the most runway and a proven native foundation under it.

When Phase 7 lands, the WKWebView is deleted and the app is 100% native.

## How we'll work each phase

1. I write the SwiftUI files into `mobile/ios/App` (and a plan for that phase).
2. You open Xcode, run it on the simulator / your iPhone, and tell me what's wrong (paste errors or screenshots).
3. I fix; we iterate until the screen looks and behaves right.
4. We ship it as a normal App Store update, then start the next phase.

## Open decisions before Phase 1

- **Confirm the toolchain on your Mac is current** (Xcode installed — yes, you've been archiving builds; we'll add the Firebase iOS SDK via Swift Package Manager).
- **Font file:** we need the Tajawal `.ttf` added to the app bundle (I'll fetch/prepare it).
- Everything else (backend, data, Workers) is already in place.

---

_This plan supersedes the interim "load the live site over https" idea — that was the opposite direction (more web). We're going native._
