//  MainTabView.swift
//  Native tab bar. Home is fully native; the other tabs render the existing web
//  app inside a WebScreen for now, and get migrated to native one phase at a time.

import SwiftUI

struct MainTabView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang

    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label(lang.t("tab_home"), systemImage: "house.fill") }

            WebTab(route: "chat", title: lang.t("tab_chat"))
                .tabItem { Label(lang.t("tab_chat"), systemImage: "bubble.left.and.bubble.right.fill") }

            SectionsView()
                .tabItem { Label(lang.t("tab_sections"), systemImage: "square.grid.2x2.fill") }

            SettingsView()
                .tabItem { Label(lang.t("tab_more"), systemImage: "ellipsis") }
        }
        .tint(Theme.gold)
        .preferredColorScheme(.light)   // fixed light UI on cream — no white-on-cream text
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
                // Member card with avatar
                if let m = session.member {
                    Card {
                        HStack(spacing: 14) {
                            Text(initials(m.name))
                                .font(Theme.font(20, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 56, height: 56).background(Theme.gold).clipShape(Circle())
                            VStack(alignment: lang.isRTL ? .trailing : .leading, spacing: 3) {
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

                // Sign out
                Card {
                    Button(lang.t("signout")) { session.signOut() }
                        .buttonStyle(PrimaryButtonStyle(fill: Theme.maroon))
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
