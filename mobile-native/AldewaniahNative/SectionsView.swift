//  SectionsView.swift
//  Native Sections hub. Migrated sections open native SwiftUI screens; the rest
//  fall back to the web app (WebScreen) until they're migrated. As we port more
//  screens, we just flip a card from .web to .native here.

import SwiftUI

struct SectionsView: View {
    @EnvironmentObject var lang: Lang

    private struct Item: Identifiable {
        let id: String
        let ar: String
        let en: String
        let symbol: String
        let native: Bool          // true = has a native screen; false = web fallback
        let webRoute: String      // used when native == false
    }

    // Order roughly follows the web app. `native: true` items open SwiftUI screens.
    private let items: [Item] = [
        .init(id: "baloot",   ar: "حاسبة بلوت",  en: "Baloot Calculator", symbol: "suit.club.fill",           native: true,  webRoute: "sections/baloot"),
        .init(id: "roulette", ar: "عجلة الحظ",   en: "Lucky Roulette",    symbol: "circle.hexagongrid.fill",  native: true,  webRoute: "sections/roulette"),
        .init(id: "trix",     ar: "حاسبة تركس",  en: "Trix Calculator",   symbol: "rectangle.stack.fill",     native: true,  webRoute: "sections/trix"),
        .init(id: "times",    ar: "الأوقات",     en: "Prayer Times",      symbol: "clock.fill",               native: true,  webRoute: "sections/times"),
        .init(id: "profile",  ar: "الأعضاء",     en: "Members",           symbol: "person.2.fill",            native: false, webRoute: "sections/profile"),
        .init(id: "gallery",  ar: "المعرض",      en: "Gallery",           symbol: "photo.on.rectangle",       native: false, webRoute: "sections/gallery"),
        .init(id: "buzzer",   ar: "البازر",      en: "Buzzer",            symbol: "bell.fill",                native: false, webRoute: "sections/buzzer"),
        .init(id: "split",    ar: "قطّة",        en: "Split",             symbol: "dollarsign.circle.fill",   native: false, webRoute: "sections/split"),
        .init(id: "calendar", ar: "التقويم",     en: "Calendar",          symbol: "calendar",                 native: false, webRoute: "sections/calendar"),
        .init(id: "polls",    ar: "التصويت",     en: "Polls",             symbol: "chart.bar.fill",           native: false, webRoute: "sections/polls"),
        .init(id: "balootg",  ar: "لعبة البلوت", en: "Baloot Game",       symbol: "gamecontroller.fill",      native: false, webRoute: "sections/baloot-game")
    ]

    private let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: cols, spacing: 12) {
                    ForEach(items) { item in
                        NavigationLink { destination(for: item) } label: { card(item) }
                    }
                }
                .padding(16)
            }
            .background(Theme.bg)
            .navigationTitle(lang.t("tab_sections"))
        }
    }

    @ViewBuilder
    private func destination(for item: Item) -> some View {
        switch (item.native, item.id) {
        case (true, "baloot"):   BalootCalcView()
        case (true, "roulette"): RouletteView()
        case (true, "trix"):     TrixCalcView()
        case (true, "times"):    TimesView()
        default:
            VStack(spacing: 0) {
                WebScreen(route: item.webRoute)
            }
            .navigationTitle(lang.code == "ar" ? item.ar : item.en)
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func card(_ item: Item) -> some View {
        VStack(spacing: 10) {
            Image(systemName: item.symbol)
                .font(.system(size: 26))
                .foregroundStyle(item.native ? Theme.gold : Theme.navy.opacity(0.55))
            Text(lang.code == "ar" ? item.ar : item.en)
                .font(Theme.font(15, weight: .bold))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
            if item.native {
                Text(lang.t2("أصلي", "Native"))
                    .font(Theme.font(10, weight: .bold))
                    .foregroundStyle(Theme.gold)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Theme.gold.opacity(0.15)).clipShape(Capsule())
            }
        }
        .frame(maxWidth: .infinity, minHeight: 120)
        .padding(12)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
    }
}
