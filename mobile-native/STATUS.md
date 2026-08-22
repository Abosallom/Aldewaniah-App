# Native rewrite — status

_Updated: 2026-07-14_

## Where we are

The native SwiftUI app now has **Phase 1** + a **Phase 2 starter**, all written and ready for you to build. Nothing here is on the App Store yet — it's a separate `AldewaniahNative` project you build locally. Your website and current App Store app are untouched.

### What's built (native, real SwiftUI)

- **App foundation** — Firebase wiring, brand theme (navy/gold/cream, RTL, Tajawal), auth routing (loading / login / pending / approved).
- **Login** — native email/password.
- **Home / Check-in** — fully native: 6 AM reset, live attendee list, admin geofence, undo. Identical behaviour to the website.
- **Sections tab** — native hub. Two cards are fully native:
  - **Baloot Calculator** — score sheet to 152, dealer arrow, kaboot, undo, stats, rename.
  - **Lucky Roulette** — spinning wheel, add/remove options, remove-winner toggle.
- **Chat + the other Sections** — still open the web app inside a native frame (migrated later).

## Your next action

Follow **PHASE-1-SETUP-GUIDE.md** to create the Xcode project, drop in the Swift files, add Firebase (SPM), register the iOS app in Firebase for the config file, and Run.

Because I write Swift without being able to compile it here, **expect a few red errors on the first build.** Paste me the **first** red error each time and I'll fix it — that loop is normal and quick.

## What's next after it builds (in order)

1. **Verify Phase 1 + the two calculators** run on your device, fix any compile errors.
2. **Auth bridge** — real single sign-on so the web tabs are logged in from the native login (small Worker that mints a Firebase custom token).
3. **Phase 2 rest** — Trix calculator + Prayer times / Qibla, native.
4. **Phase 3** — native Chat + DMs.
5. Then community screens → admin → native phone login → the Baloot game last.

I'm holding off on writing Phases 3+ blind until Phase 1/2 actually compiles on your machine — stacking more untested Swift on top would just create a big debugging pile. Once you've run it and we've cleared the first errors, I'll keep converting screens one phase at a time.

## Files (in `mobile-native/AldewaniahNative/`)

`AldewaniahApp.swift` · `RootView.swift` · `Theme.swift` · `Localization.swift` · `Session.swift` · `LocationManager.swift` · `Persist.swift` · `HomeView.swift` · `LoginView.swift` · `MainTabView.swift` · `WebScreen.swift` · `SectionsView.swift` · `BalootCalcView.swift` · `RouletteView.swift`
