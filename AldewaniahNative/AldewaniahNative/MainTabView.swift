//  MainTabView.swift
//  Native tab bar. Home is fully native; the other tabs render the existing web
//  app inside a WebScreen for now, and get migrated to native one phase at a time.

import SwiftUI

struct MainTabView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang
    @State private var tab = 0
    @State private var showAI = false
    @ObservedObject private var push = PushService.shared

    var body: some View {
        TabView(selection: $tab) {
            HomeView()
                .tabItem { Label(lang.t("tab_home"), systemImage: "house.fill") }.tag(0)

            // Chat is a member-only feature — hidden for guests.
            if session.isApproved {
                ChatView()
                    .tabItem { Label(lang.t("tab_chat"), systemImage: "bubble.left.and.bubble.right.fill") }.tag(1)
            }

            SectionsView()
                .tabItem { Label(lang.t("tab_sections"), systemImage: "square.grid.2x2.fill") }.tag(2)

            if session.isAdmin {
                AdminView()
                    .tabItem { Label(lang.t2("المشرف", "Admin"), systemImage: "shield.fill") }.tag(3)
            }

            SettingsView()
                .tabItem { Label(lang.t("tab_more"), systemImage: "ellipsis") }.tag(4)
        }
        .tint(Theme.gold)
        .preferredColorScheme(.light)   // fixed light UI on cream — no white-on-cream text
        .overlay(alignment: .bottomTrailing) {
            if !session.isApproved {
                // Sign-in call to action for guests — only on Sections; Home and
                // More already show a sign-in card (no duplicate buttons).
                if tab == 2 {
                    FloatingSignIn { session.showLogin = true }
                        .padding(.trailing, 16).padding(.bottom, 62)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            } else if tab != 1 {
                // Members: AI assistant, hidden on the Chat tab (avoids the send button).
                FloatingAIButton { showAI = true }
                    .padding(.trailing, 16).padding(.bottom, 62)
            }
        }
        .fullScreenCover(isPresented: $session.showLogin) {
            LoginView(embedded: true)
                .onChange(of: session.state) { st in
                    if st == .approved || st == .pending { session.showLogin = false }
                }
        }
        .sheet(isPresented: $showAI) { AIAssistantView() }
        // Tapped notification -> Chat tab. On a cold start the Chat tab only
        // exists once membership resolves, so check again at that point.
        .onAppear { openChatFromPush() }
        .onChange(of: push.openTarget) { _, _ in openChatFromPush() }
        .onChange(of: session.state) { _, _ in openChatFromPush() }
    }
}

extension MainTabView {
    private func openChatFromPush() {
        if push.openTarget != nil, session.isApproved { tab = 1 }
    }
}

/// Floating assistant button (members). Opens the native AI chat.
struct FloatingAIButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            // The Dewaniah mark, not `sparkles` — the stock symbol says "AI"
            // in general and nothing about this app. See AssistantMark.swift.
            AssistantMark()
                .foregroundStyle(.white)
                .frame(width: 27, height: 27)
                .frame(width: 54, height: 54)
                .background(LinearGradient(colors: [Theme.navy, Theme.maroon],
                                           startPoint: .top, endPoint: .bottom))
                .clipShape(Circle())
                .shadow(color: Theme.navy.opacity(0.35), radius: 10, y: 4)
        }
    }
}

/// A gently pulsing gold pill that invites guests to sign in, shown on every tab.
struct FloatingSignIn: View {
    @EnvironmentObject var lang: Lang
    let action: () -> Void
    @State private var pulse = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "person.crop.circle.badge.plus").font(.system(size: 17, weight: .bold))
                Text(lang.t2("تسجيل الدخول", "Sign in")).font(Theme.font(15, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(
                LinearGradient(colors: [Theme.gold, Theme.maroon], startPoint: .leading, endPoint: .trailing)
            )
            .clipShape(Capsule())
            .shadow(color: Theme.maroon.opacity(0.35), radius: 10, y: 4)
            .scaleEffect(pulse ? 1.05 : 1.0)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

/// A web fallback tab with a themed native title bar on top.
struct WebTab: View {
    let route: String
    let title: String
    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(Theme.font(17, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Theme.navy)
            WebScreen(route: route)
        }
        .ignoresSafeArea(edges: .bottom)
    }
}

struct SettingsView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang
    @Environment(\.openURL) private var openURL

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "v\(v) (\(b))"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Guest: prompt to sign in. Members see their card below instead.
                if !session.isApproved {
                    Card {
                        VStack(spacing: 12) {
                            Text(lang.t2("سجّل دخولك للوصول إلى ميزات الأعضاء",
                                         "Sign in to unlock member features"))
                                .font(Theme.font(14)).foregroundStyle(Theme.text)
                                .multilineTextAlignment(.center)
                            Button(lang.t2("تسجيل الدخول", "Sign in")) { session.showLogin = true }
                                .buttonStyle(PrimaryButtonStyle(fill: Theme.navy))
                        }
                    }
                }

                // Member card with avatar
                if let m = session.member {
                    Card {
                        HStack(spacing: 14) {
                            Text(initials(m.name))
                                .font(Theme.font(20, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 56, height: 56).background(Theme.gold).clipShape(Circle())
                            VStack(alignment: .leading, spacing: 3) {
                                Text(m.name).font(Theme.font(19, weight: .bold)).foregroundStyle(Theme.navy)
                                Text(m.admin ? lang.t2("مشرف", "Admin") : lang.t2("عضو", "Member"))
                                    .font(Theme.font(12, weight: .bold)).foregroundStyle(Theme.gold)
                                    .padding(.horizontal, 8).padding(.vertical, 2)
                                    .background(Theme.gold.opacity(0.15)).clipShape(Capsule())
                            }
                            Spacer()
                        }
                    }
                }

                // Preferences
                Card {
                    row(icon: "globe", title: lang.t2("اللغة", "Language"),
                        trailing: lang.code == "ar" ? "العربية" : "English") { lang.toggle() }
                    Divider()
                    row(icon: "lock.shield", title: lang.t2("سياسة الخصوصية", "Privacy Policy")) {
                        open("https://app.aldewaniah.com/privacy.html")
                    }
                    Divider()
                    row(icon: "doc.text", title: lang.t2("الشروط والأحكام", "Terms & Conditions")) {
                        open("https://app.aldewaniah.com/terms.html")
                    }
                }

                // Sign out (only when actually signed in)
                if session.state != .signedOut {
                    Card {
                        Button(lang.t("signout")) { session.signOut() }
                            .buttonStyle(PrimaryButtonStyle(fill: Theme.maroon))
                    }
                }

                Text("الديوانية · \(appVersion)")
                    .font(Theme.font(11)).foregroundStyle(Theme.muted)
                    .padding(.top, 6)
            }
            .padding(16)
        }
        .background(Theme.bg)
    }

    private func row(icon: String, title: String, trailing: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 17)).foregroundStyle(Theme.navy).frame(width: 24)
                Text(title).font(Theme.font(15)).foregroundStyle(Theme.text)
                Spacer()
                if let trailing { Text(trailing).font(Theme.font(13)).foregroundStyle(Theme.muted) }
                Image(systemName: lang.isRTL ? "chevron.left" : "chevron.right")
                    .font(.system(size: 13)).foregroundStyle(Theme.muted)
            }
            .padding(.vertical, 6)
        }
    }

    private func open(_ s: String) { if let u = URL(string: s) { openURL(u) } }

    private func initials(_ name: String) -> String {
        let p = name.split(separator: " ")
        return ((p.first.map { String($0.prefix(1)) } ?? "") +
                (p.dropFirst().first.map { String($0.prefix(1)) } ?? "")).uppercased()
    }
}
