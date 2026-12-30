//  SectionsView.swift
//  Native Sections hub — grouped categories with gradient icon cards. Migrated
//  sections open native SwiftUI screens; the rest fall back to WebScreen.
//
//  Perf: the item/group data + colors are STATIC (built once, no per-render hex
//  parsing), the grid is lazy, and card presses use a lightweight ButtonStyle
//  instead of a per-card long-press gesture (which was delaying navigation).

import SwiftUI

struct SectionsView: View {
    @EnvironmentObject var lang: Lang
    @EnvironmentObject var session: Session

    fileprivate struct Item: Identifiable {
        let id: String
        let ar: String
        let en: String
        let symbol: String
        let native: Bool
        let webRoute: String
        let tintA: Color
        let tintB: Color
        var memberOnly = false
    }

    fileprivate struct Group: Identifiable {
        let id: String
        let ar: String
        let en: String
        let items: [Item]
    }

    // Brand accent pairs (parsed once).
    private static let navyA = Color(hex: "1A2744"), navyB = Color(hex: "2E4372")
    private static let maroonA = Color(hex: "722F37"), maroonB = Color(hex: "A34450")
    private static let goldA = Color(hex: "C2A050"), goldB = Color(hex: "E0C070")
    private static let greenA = Color(hex: "2E7D6B"), greenB = Color(hex: "3FA890")
    private static let purpleA = Color(hex: "5A3E85"), purpleB = Color(hex: "7B57B0")

    // Built once — not re-created on every body pass.
    fileprivate static let allGroups: [Group] = [
        Group(id: "tools", ar: "أدوات وحسابات", en: "Tools & Calculators", items: [
            Item(id: "baloot",   ar: "حاسبة بلوت", en: "Baloot Calculator", symbol: "suit.club.fill",          native: true, webRoute: "sections/baloot",   tintA: navyA,   tintB: navyB),
            Item(id: "trix",     ar: "حاسبة تركس", en: "Trix Calculator",   symbol: "rectangle.stack.fill",    native: true, webRoute: "sections/trix",     tintA: maroonA, tintB: maroonB),
            Item(id: "roulette", ar: "عجلة الحظ",  en: "Lucky Roulette",    symbol: "circle.hexagongrid.fill", native: true, webRoute: "sections/roulette", tintA: goldA,   tintB: goldB),
            Item(id: "times",    ar: "الأوقات",    en: "Prayer Times",      symbol: "clock.fill",              native: true, webRoute: "sections/times",    tintA: greenA,  tintB: greenB)
        ]),
        Group(id: "community", ar: "المجتمع", en: "Community", items: [
            Item(id: "gallery",  ar: "المعرض",  en: "Gallery",  symbol: "photo.on.rectangle.angled", native: true,  webRoute: "sections/gallery",  tintA: purpleA, tintB: purpleB, memberOnly: true),
            Item(id: "split",    ar: "قطّة",    en: "Split",    symbol: "dollarsign.circle.fill",    native: true,  webRoute: "sections/split",    tintA: greenA,  tintB: greenB,  memberOnly: true),
            Item(id: "calendar", ar: "التقويم", en: "Calendar", symbol: "calendar",                  native: true,  webRoute: "sections/calendar", tintA: navyA,   tintB: navyB,   memberOnly: true),
            Item(id: "polls",    ar: "التصويت", en: "Polls",    symbol: "chart.bar.fill",            native: true,  webRoute: "sections/polls",    tintA: goldA,   tintB: goldB,   memberOnly: true),
            Item(id: "profile",  ar: "الأعضاء", en: "Members",  symbol: "person.2.fill",             native: true,  webRoute: "sections/profile",  tintA: maroonA, tintB: maroonB, memberOnly: true)
        ]),
        Group(id: "games", ar: "ألعاب", en: "Games", items: [
            Item(id: "buzzer",  ar: "البازر", en: "Buzzer", symbol: "bell.fill", native: true, webRoute: "sections/buzzer", tintA: goldA, tintB: goldB, memberOnly: true)
        ])
        // Baloot game hidden for now — to be rebuilt natively later.
    ]

    private static let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    hero
                    ForEach(Self.allGroups) { group in
                        let items = session.isApproved ? group.items : group.items.filter { !$0.memberOnly }
                        if !items.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(lang.code == "ar" ? group.ar : group.en)
                                    .font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.navy)
                                    .padding(.horizontal, 4)
                                LazyVGrid(columns: Self.cols, spacing: 12) {
                                    ForEach(items) { item in
                                        NavigationLink { destination(for: item) } label: { SectionCard(item: item, ar: lang.code == "ar") }
                                            .buttonStyle(SectionCardStyle())
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Theme.bg)
            .navigationTitle(lang.t("tab_sections"))
        }
    }

    private var hero: some View {
        HStack(spacing: 14) {
            Image(systemName: "square.grid.2x2.fill").font(.system(size: 26)).foregroundStyle(Theme.gold)
            VStack(alignment: .leading, spacing: 3) {
                Text(lang.t2("الأقسام", "Sections")).font(Theme.font(20, weight: .bold)).foregroundStyle(.white)
                Text(lang.t2("أدوات وألعاب ومجتمع الديوانية", "Tools, games & community"))
                    .font(Theme.font(12)).foregroundStyle(Theme.cream.opacity(0.85))
            }
            Spacer()
        }
        .padding(16)
        .background(LinearGradient(colors: [Color(hex: "0E1A31"), Theme.navy], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder
    private func destination(for item: Item) -> some View {
        switch (item.native, item.id) {
        case (true, "baloot"):   BalootCalcView()
        case (true, "roulette"): RouletteView()
        case (true, "trix"):     TrixCalcView()
        case (true, "times"):    TimesView()
        case (true, "gallery"):  GalleryView()
        case (true, "split"):    SplitView()
        case (true, "calendar"): CalendarView()
        case (true, "polls"):    PollsView()
        case (true, "profile"):  MembersView()
        case (true, "buzzer"):   BuzzerView()
        default:
            WebScreen(route: item.webRoute)
                .navigationTitle(lang.code == "ar" ? item.ar : item.en)
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// Static card view (no gestures) — cheap to build; press feel comes from the style.
private struct SectionCard: View {
    let item: SectionsView.Item
    let ar: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(LinearGradient(colors: [item.tintA, item.tintB], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 54, height: 54)
                Image(systemName: item.symbol).font(.system(size: 24, weight: .semibold)).foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(ar ? item.ar : item.en)
                    .font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                if item.native {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.seal.fill").font(.system(size: 10))
                        Text(ar ? "أصلي" : "Native").font(Theme.font(10, weight: .bold))
                    }
                    .foregroundStyle(Theme.gold)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 130, alignment: .leading)
        .padding(14)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
    }
}

/// Lightweight press effect for the section cards — springs + haptic, no extra
/// gesture recognizer (so navigation stays instant).
private struct SectionCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.6), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { p in if p { Haptics.tap() } }
    }
}
