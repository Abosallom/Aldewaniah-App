//  Appearance.swift
//  App-wide UIKit appearance (tab bar + nav bar) using the Cairo font and brand
//  colors, plus small haptics + a reusable "pressable" interaction for a lively,
//  real-app feel. Call `AppTheme.configure()` once at launch.

import SwiftUI
import UIKit

enum AppTheme {
    static func configure() {
        let navy = UIColor(Theme.navy)
        let gold = UIColor(Theme.gold)
        let cream = UIColor(Theme.cream)

        func cairo(_ size: CGFloat, bold: Bool = false) -> UIFont {
            UIFont(name: bold ? "Cairo-Bold" : "Cairo-Regular", size: size)
                ?? .systemFont(ofSize: size, weight: bold ? .bold : .regular)
        }

        // ---- Tab bar ----
        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = cream
        for st in [tab.stackedLayoutAppearance, tab.inlineLayoutAppearance, tab.compactInlineLayoutAppearance] {
            st.normal.titleTextAttributes = [.font: cairo(10, bold: true),
                                             .foregroundColor: UIColor(Theme.muted)]
            st.selected.titleTextAttributes = [.font: cairo(10, bold: true), .foregroundColor: gold]
            st.normal.iconColor = UIColor(Theme.muted)
            st.selected.iconColor = gold
        }
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab

        // ---- Navigation bar ----
        let nav = UINavigationBarAppearance()
        nav.configureWithOpaqueBackground()
        nav.backgroundColor = navy
        nav.titleTextAttributes = [.font: cairo(17, bold: true), .foregroundColor: UIColor.white]
        nav.largeTitleTextAttributes = [.font: cairo(30, bold: true), .foregroundColor: UIColor.white]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
        UINavigationBar.appearance().tintColor = gold
    }
}

/// Small haptic helpers — used on taps to make the app feel responsive.
enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func medium() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

/// A press interaction that scales + dims slightly and fires a light haptic.
/// Apply with `.pressable()` on any tappable card/row.
struct Pressable: ViewModifier {
    @State private var pressed = false
    func body(content: Content) -> some View {
        content
            .scaleEffect(pressed ? 0.97 : 1)
            .opacity(pressed ? 0.92 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.6), value: pressed)
            .onLongPressGesture(minimumDuration: 0, maximumDistance: 30, pressing: { p in
                if p && !pressed { Haptics.tap() }
                pressed = p
            }, perform: {})
    }
}

extension View {
    func pressable() -> some View { modifier(Pressable()) }
}

/// A lively primary button style: press scale + haptic + spring.
struct BouncyButtonStyle: ButtonStyle {
    var fill: Color = Theme.navy
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(17, weight: .bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(fill.opacity(configuration.isPressed ? 0.85 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { p in if p { Haptics.tap() } }
    }
}
