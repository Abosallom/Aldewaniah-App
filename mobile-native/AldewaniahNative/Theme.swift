//  Theme.swift
//  Brand palette + fonts + RTL, matching aldewaniah.com.
//  Colors: cream #F5F0E6, navy #1A2744, maroon #722F37, gold #C2A050, ink #1D1E20.

import SwiftUI

extension Color {
    init(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        let r = Double((v & 0xFF0000) >> 16) / 255
        let g = Double((v & 0x00FF00) >> 8) / 255
        let b = Double(v & 0x0000FF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}

enum Theme {
    static let cream  = Color(hex: "F5F0E6")
    static let navy   = Color(hex: "1A2744")
    static let maroon = Color(hex: "722F37")
    static let gold   = Color(hex: "C2A050")
    static let ink    = Color(hex: "1D1E20")

    static let bg      = cream
    static let card    = Color.white
    static let text    = ink
    static let muted   = Color(hex: "6B7280")

    // App font. Tajawal must be added to the bundle + Info.plist (see setup guide).
    // If Tajawal is missing, SwiftUI falls back to the system font automatically.
    static func font(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let name = weight == .bold || weight == .semibold ? "Tajawal-Bold" : "Tajawal-Regular"
        return .custom(name, size: size)
    }
}

/// A reusable rounded card, matching the web app's `.card`.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 12) { content }
            .frame(maxWidth: .infinity)
            .padding(16)
            .background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 10, y: 4)
    }
}

/// Primary green/gold action button styling used across the app.
struct PrimaryButtonStyle: ButtonStyle {
    var fill: Color = Theme.navy
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(17, weight: .bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(fill.opacity(configuration.isPressed ? 0.85 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
