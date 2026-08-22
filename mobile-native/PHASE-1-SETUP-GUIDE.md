# Phase 1 Setup Guide — Native SwiftUI app

This walks you through creating the native app project and getting the Phase 1 code running on your iPhone/simulator. It's a **fresh, separate Xcode project** (so we don't fight the old Capacitor one). It won't touch the current App Store app or the website — it's a clean starting point we build up.

Take it slowly; each step is a few clicks. Paste me any red error and I'll fix it.

---

## What you'll end up with

A native app that: opens on a native login, signs you in with **email/password** (same as the reviewer account), and shows a **native Home / Check-in screen** (real, not a web page) plus Chat/Sections tabs that still load the web app for now. This proves the native + Firebase + web-fallback foundation works.

---

## Step 1 — Create the Xcode project

1. Open **Xcode** → **File ▸ New ▸ Project…**
2. A row of blue icons appears at the top. Make sure **iOS** is selected in that top row, then click the **App** icon (it's a white square). Click **Next** (bottom-right).
3. Now you get a form with several fields. Fill them in exactly like this:
   - **Product Name:** type `AldewaniahNative` (no spaces).
   - **Team:** click the dropdown and pick your Apple account — it shows as **Abdulaziz Alsaloom (Personal Team)** or similar. (If it's empty, that's fine for now — you can set it later; it won't block building on the simulator.)
   - **Organization Identifier:** type `com.aldewaniah` exactly.
   - **Bundle Identifier:** this one is **greyed out / automatic** — Xcode fills it in itself as `com.aldewaniah.AldewaniahNative` by combining the two fields above. You don't type here; just check it reads that.
   - **Interface:** click the dropdown, choose **SwiftUI**.
   - **Language:** click the dropdown, choose **Swift**.
   - **Storage / Testing System:** if you see options like "Storage" or checkboxes for "Include Tests / Core Data", leave them at the defaults / unchecked.
   - Click **Next**.
4. A **save dialog** (a Finder window) opens asking *where* to save the project. Navigate to your project folder — the one that contains the `mobile/` folder — and save it there. (Ignore the "Create Git repository" checkbox.) Click **Create**.
   - Xcode then opens showing your new project. You'll see a file list on the left; that left panel is called the **sidebar** (I refer to it in later steps).

## Step 2 — Add my Swift files

1. In Finder, open the folder I created: `mobile-native/AldewaniahNative/` — it has all the `.swift` files (Phase 1 + a Phase 2 starter: 14 files).
2. In Xcode's left sidebar, delete the auto-created `ContentView.swift` (right-click ▸ Delete ▸ **Move to Trash**). Also delete the auto-created `AldewaniahNativeApp.swift` (mine, `AldewaniahApp.swift`, replaces it).
3. Drag **all my `.swift` files** from Finder into the Xcode sidebar (drop them under the yellow project folder). In the dialog: tick **Copy items if needed** and make sure **Add to target: AldewaniahNative** is checked. **Finish.**

_(The Phase 2 starter is already included: the **Sections** tab is native, and its **Baloot Calculator** and **Lucky Roulette** cards open fully-native screens. Everything else in Sections still opens the web app until migrated.)_

## Step 3 — Add Firebase (Swift Package Manager)

Swift Package Manager is built into Xcode — nothing to install.

1. **File ▸ Add Package Dependencies…**
2. In the search box top-right paste: `https://github.com/firebase/firebase-ios-sdk`
3. Press Enter, wait for it to resolve, click **Add Package**.
4. A checklist of products appears. Tick **FirebaseAuth** and **FirebaseFirestore** (just those two for Phase 1). Make sure the target is **AldewaniahNative**. Click **Add Package**. (This download takes a few minutes.)

## Step 4 — Register the iOS app in Firebase & get the config file

**Why:** the app needs a small file called `GoogleService-Info.plist` that tells it which Firebase project to talk to. Our Firebase only has a *website* app registered so far — we need to add an *iPhone* app to get that file. This is a one-time thing.

1. In your web browser, open [console.firebase.google.com](https://console.firebase.google.com) and sign in. Click the project tile named **aldewaniah-45158** (or **Al Dewaniah**).
2. Top-left, click the **gear/⚙️ icon** next to "Project Overview" ▸ choose **Project settings**.
3. Stay on the **General** tab and scroll down to the **Your apps** section. You'll see your existing web app there. Next to it is a row of small buttons to add a new app — click the one with the **Apple logo** (labelled **iOS+**). This opens a 4-step wizard.
4. **Step 1 of the wizard — "Register app":**
   - **Apple bundle ID** (required): type exactly `com.aldewaniah.AldewaniahNative` — it must match the Bundle Identifier from Step 1 of this guide, character for character.
   - **App nickname** (optional): type `Aldewaniah Native`.
   - Leave **App Store ID** blank.
   - Click the blue **Register app** button.
5. **Step 2 of the wizard — "Download config file":** click the **Download GoogleService-Info.plist** button. The file lands in your Mac's **Downloads** folder. (Now just click **Next** on the wizard through steps 3 and 4 — you can ignore everything they show about adding SDKs and init code; my Swift code already handles that. Click **Continue to console** at the end.)
6. **Add the file to Xcode:** open a **Finder** window, go to **Downloads**, and find `GoogleService-Info.plist`. Drag it from Finder onto the **Xcode sidebar** (the left panel), dropping it onto the yellow **AldewaniahNative** folder — the same place your Swift files are.
7. A small dialog appears: **tick "Copy items if needed"**, and under "Add to targets" make sure **AldewaniahNative** is checked. Click **Finish**. Done — the file now shows in your sidebar.

## Step 5 — Add the logo image + (optional) Arabic font

**Logo:** the login screen shows an image named `HeroLockup`.
1. In Xcode open **Assets** (Assets.xcassets) in the sidebar.
2. Drag `assets/ALDEWANYAar.png` (from your web project's `assets/` folder) into the assets area.
3. Rename that image set to **HeroLockup** (single-click its name).

**Font (optional but recommended for the real look):**
1. Download **Tajawal** (Regular + Bold) `.ttf` files from Google Fonts, or tell me and I'll prepare them.
2. Drag `Tajawal-Regular.ttf` and `Tajawal-Bold.ttf` into the Xcode sidebar (target checked).
3. Open **Info** (the Info.plist for the target) ▸ add a key **"Fonts provided by application"** (raw name `UIAppFonts`), an array with two string items: `Tajawal-Regular.ttf` and `Tajawal-Bold.ttf`.
   - If you skip the font, the app still runs — it just uses the system font.

## Step 6 — Add the location permission text

Home's check-in can use a geofence, so iOS needs a purpose string.
1. Open **Info** for the target ▸ add key **"Privacy - Location When In Use Usage Description"** (raw `NSLocationWhenInUseUsageDescription`).
2. Value (English, to match Apple's localization rule): `Used to confirm you are at the Dewaniah when you check in.`

## Step 7 — Run it

1. Pick a simulator (e.g. iPhone 15) or your plugged-in iPhone in the top toolbar.
2. Click **▶ Run**.
3. The app should build and open on the **login screen**.
4. Sign in with the reviewer/member email account (e.g. `reviewer@aldewaniah.com` / its password). You should land on the **native Home / Check-in** screen with the live attendee list. Chat and Sections tabs load the web app.

---

## If something goes red

Copy the **first** red error (click the red ❗ in the left ribbon to see the message) and paste it to me — Swift errors cascade, so the first one is usually the real one. Common ones I'll handle: a missing import, a package that didn't finish resolving, or the plist not being in the target.

## What Phase 1 deliberately does NOT do yet

- **Single sign-on to the web tabs.** For now, if a web tab (Chat/Sections) asks you to log in, log in there once — it sticks. Real shared login between native and web is the next hardening task.
- **Phone login in the app** (still website-only until the APNs phase).
- Only Home is native; everything else is the web app in a native frame. That's the whole point of Phase 1 — prove the foundation, then convert screens one by one.
