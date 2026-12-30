//  RootView.swift
//  Routes on auth state and applies app-wide RTL + Arabic default.

import SwiftUI
import Combine

struct RootView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang
    @StateObject private var pause = PauseService()

    var body: some View {
        Group {
            switch session.state {
            case .loading:
                ZStack {
                    Theme.navy.ignoresSafeArea()
                    ProgressView().tint(Theme.gold)
                }
                .preferredColorScheme(.dark)
            default:
                // Guests, pending, and approved members all browse the app;
                // member-only features are hidden until approved.
                MainTabView()
            }
        }
        // While loading we don't know yet whether this is the admin.
        .overlay { if pause.active && !session.isAdmin && session.state != .loading { PausedView(pause: pause).transition(.opacity) } }
        .onAppear { pause.start() }
        .animation(.easeInOut(duration: 0.3), value: pause.active)
        .environment(\.layoutDirection, lang.isRTL ? .rightToLeft : .leftToRight)
        .animation(.easeInOut(duration: 0.2), value: session.state)
    }
}

/// The admin's "pause the app" switch (config/app), same as js/maintenance.js.
/// Admins keep using the app while it is paused.
final class PauseService: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var message = ""
    @Published private(set) var until: Date?
    private var listener: ListenerRegistration?
    private var timer: Timer?

    func start() {
        guard listener == nil else { return }
        listener = Firestore.firestore().collection("config").document("app").addSnapshotListener { [weak self] snap, _ in
            guard let self, let snap else { return }
            let d = snap.data() ?? [:]
            let until = (d["until"] as? Timestamp)?.dateValue()
            let left = until?.timeIntervalSinceNow ?? .infinity
            self.message = d["message"] as? String ?? ""
            self.until = until
            self.active = d["paused"] as? Bool == true && left > 0
            self.timer?.invalidate()
            guard self.active, left < .infinity else { return }
            self.timer = Timer.scheduledTimer(withTimeInterval: left, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.active = false }
            }
        }
    }
}

struct PausedView: View {
    @ObservedObject var pause: PauseService
    @EnvironmentObject var lang: Lang
    var body: some View {
        ZStack {
            Theme.navy.ignoresSafeArea()
            VStack(spacing: 14) {
                Text("🌙").font(.system(size: 48))
                Text(lang.t2("الديوانية", "Aldewaniah")).font(Theme.font(24, weight: .bold)).foregroundStyle(Theme.gold)
                Text(pause.message.isEmpty ? lang.t2("التطبيق متوقف مؤقتًا للصيانة. نعود قريبًا بإذن الله 🌿",
                                                     "The app is paused for maintenance. We'll be back soon 🌿")
                                           : pause.message)
                    .font(Theme.font(16)).foregroundStyle(Theme.cream)
                    .multilineTextAlignment(.center).padding(.horizontal, 32)
                if let until = pause.until {
                    HStack(spacing: 6) {
                        Text(lang.t2("يعود العمل بعد", "Back in"))
                        Text(until, style: .timer).monospacedDigit()
                    }
                    .font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.gold)
                }
            }
        }
    }
}

/// Shown when signed in but the member is still awaiting admin approval.
struct PendingView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang
    var body: some View {
        ZStack {
            Theme.navy.ignoresSafeArea()
            VStack(spacing: 14) {
                Text("⏳").font(.system(size: 48))
                Text(lang.t("pending_title")).font(Theme.font(20, weight: .bold)).foregroundStyle(.white)
                Text(lang.t("pending_sub")).font(Theme.font(14)).foregroundStyle(Theme.cream)
                    .multilineTextAlignment(.center).padding(.horizontal, 32)
                Button(lang.t("signout")) { session.signOut() }
                    .font(Theme.font(15)).foregroundStyle(Theme.gold).padding(.top, 8)
            }
        }
        .preferredColorScheme(.dark)
    }
}
