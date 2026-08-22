//  RootView.swift
//  Routes on auth state and applies app-wide RTL + Arabic default.

import SwiftUI

struct RootView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang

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
        .environment(\.layoutDirection, lang.isRTL ? .rightToLeft : .leftToRight)
        .animation(.easeInOut(duration: 0.2), value: session.state)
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
