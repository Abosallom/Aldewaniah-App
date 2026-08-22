//  TrixCalcView.swift
//  Native Trix (kingdoms) score sheet — mirrors js/modules/trix.js.
//  Roll to pick a starter, each player plays 5 contracts (their kingdom),
//  4 kingdoms × 5 = 20 rounds. Gulf scoring.

import SwiftUI
import Combine

private struct TrixRound: Codable, Identifiable {
    var id = UUID()
    var owner: Int
    var contract: String
    var label: String
    var deltas: [Int]
}
private struct TrixState: Codable {
    var players: [String] = ["", "", "", ""]
    var starter: Int?
    var rounds: [TrixRound] = []
    var setup = false
}

final class TrixVM: ObservableObject {
    private let key = "aldewaniah.trix.v2"
    @Published fileprivate var s: TrixState { didSet { Persist.save(key, s) } }
    init() { s = Persist.load("aldewaniah.trix.v2", TrixState.self, default: TrixState()) }

    var players: [String] { s.players }
    var setup: Bool { s.setup }
    var starter: Int? { s.starter }
    fileprivate var rounds: [TrixRound] { s.rounds }
    var totals: [Int] { var t = [0,0,0,0]; for r in s.rounds { for i in 0..<4 { t[i] += r.deltas[i] } }; return t }

    var kingdomIndex: Int { s.rounds.count / 5 }
    var within: Int { s.rounds.count % 5 }
    var owner: Int? { s.starter == nil ? nil : (s.starter! + kingdomIndex) % 4 }
    var over: Bool { s.rounds.count >= 20 }
    var used: [String] { Array(s.rounds.suffix(from: kingdomIndex * 5)).map { $0.contract } }

    func setNames(_ v: [String]) { s.players = v; s.setup = true }
    func editNames() { s.setup = false }
    func roll() { s.starter = Int.random(in: 0..<4) }
    func rename(_ i: Int, _ v: String) { let t = v.trimmingCharacters(in: .whitespaces); if !t.isEmpty { s.players[i] = t } }
    func addRound(contract: String, label: String, deltas: [Int], owner: Int) {
        s.rounds.append(TrixRound(owner: owner, contract: contract, label: label, deltas: deltas))
    }
    func undo() { if !s.rounds.isEmpty { s.rounds.removeLast() } }
    func newSamePlayers() { s.rounds = []; s.starter = nil; s.setup = true }
    func newPlayers() { s.rounds = []; s.starter = nil; s.setup = false; s.players = ["","","",""] }
}

struct TrixCalcView: View {
    @EnvironmentObject var lang: Lang
    @StateObject private var vm = TrixVM()
    @State private var nameDrafts = ["", "", "", ""]
    @State private var contract: String?          // presented contract sheet
    @State private var confirmNew = false

    private let contracts: [(id: String, ar: String, en: String)] = [
        ("king", "شايب الهاص", "King ♥"), ("queens", "بنات", "Queens"),
        ("diamonds", "الديمن", "Diamonds"), ("tricks", "لطوش", "Tricks"), ("trix", "تركس", "Trix")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                board
                Text(lang.t2("شايب −٧٥ • بنت −٢٥ • ديمن −١٠ • لطشة −١٥ • تركس +٢٠٠/١٥٠/١٠٠/٥٠",
                             "King −75 • Queen −25 • Diamond −10 • Trick −15 • Trix +200/150/100/50"))
                    .font(Theme.font(11)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                flow
                actions
                history
            }
            .padding(16)
        }
        .background(Theme.bg)
        .navigationTitle(lang.t2("حاسبة تركس", "Trix"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(lang.t2("لعبة جديدة", "New game"), isPresented: $confirmNew, titleVisibility: .visible) {
            if vm.players.allSatisfy({ !$0.isEmpty }) {
                Button(lang.t2("نفس اللاعبين", "Same players")) { vm.newSamePlayers() }
            }
            Button(lang.t2("لاعبون جدد", "New players")) { vm.newPlayers() }
        }
        .sheet(item: Binding(get: { contract.map { Ident($0) } }, set: { contract = $0?.id })) { item in
            ContractSheet(contract: item.id, players: vm.players, lang: lang) { deltas, label in
                if let o = vm.owner { vm.addRound(contract: item.id, label: label, deltas: deltas, owner: o) }
                contract = nil
            }
        }
    }

    private struct Ident: Identifiable { let id: String; init(_ i: String) { id = i } }

    // Players are shown around the table in their seats (0 bottom = you, 1 right,
    // 2 top, 3 left) rather than a flat list — matching where they actually sit.
    private var board: some View {
        VStack(spacing: 10) {
            seat(2, width: 130)                     // across the table
            HStack(spacing: 10) {
                seat(3, width: 96)                  // left
                centerTable
                seat(1, width: 96)                  // right
            }
            seat(0, width: 130)                     // you (bottom)
        }
        .padding(.vertical, 4)
    }

    private func seat(_ i: Int, width: CGFloat) -> some View {
        let t = vm.totals
        let isOwner = vm.owner == i && !vm.over
        let lead = !vm.rounds.isEmpty && t[i] == (t.max() ?? 0)
        return VStack(spacing: 3) {
            Text((vm.players[i].isEmpty ? "\(lang.t2("لاعب","P")) \(i+1)" : vm.players[i]) + (isOwner ? " 👑" : ""))
                .font(Theme.font(12, weight: .bold)).foregroundStyle(isOwner ? Theme.gold : Theme.navy)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text("\(t[i])")
                .font(Theme.font(22, weight: .bold))
                .foregroundStyle(t[i] < 0 ? Theme.maroon : (t[i] > 0 ? Color(hex: "2e7d5b") : Theme.text))
                .contentTransition(.numericText())
                .animation(.spring(response: 0.4, dampingFraction: 0.7), value: t[i])
        }
        .frame(width: width).padding(.vertical, 12)
        .background(lead ? Theme.gold.opacity(0.14) : Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(isOwner ? Theme.gold : .clear, lineWidth: 2.5))
        .shadow(color: .black.opacity(0.05), radius: 5, y: 2)
    }

    private var centerTable: some View {
        VStack(spacing: 4) {
            if vm.starter != nil && !vm.over {
                Text("👑").font(.system(size: 20))
                Text("\(lang.t2("مملكة","Kingdom")) \(vm.kingdomIndex + 1)/4")
                    .font(Theme.font(12, weight: .bold)).foregroundStyle(Theme.gold)
                Text("\(lang.t2("المشروع","Hand")) \(vm.within + 1)/5")
                    .font(Theme.font(10)).foregroundStyle(Theme.cream.opacity(0.85))
            } else {
                Image(systemName: "suit.spade.fill").font(.system(size: 24)).foregroundStyle(Theme.gold)
                Text(lang.t2("تركس","Trix")).font(Theme.font(12, weight: .bold)).foregroundStyle(.white)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 92)
        .background(LinearGradient(colors: [Color(hex: "1F5C3D"), Color(hex: "154A30")],
                                   startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.gold.opacity(0.4), lineWidth: 1.5))
    }

    @ViewBuilder private var flow: some View {
        if vm.starter == nil && !vm.setup {
            Card {
                Text(lang.t2("سجّل أسماء اللاعبين الأربعة", "Enter the four player names"))
                    .font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.navy)
                ForEach(0..<4, id: \.self) { i in
                    TextField("\(lang.t2("لاعب","Player")) \(i+1)", text: Binding(
                        get: { nameDrafts[i].isEmpty ? vm.players[i] : nameDrafts[i] },
                        set: { nameDrafts[i] = $0 }))
                        .foregroundStyle(Theme.ink).padding(12).background(Theme.bg)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                Button(lang.t2("التالي", "Next")) {
                    let vals = (0..<4).map { nameDrafts[$0].isEmpty ? vm.players[$0] : nameDrafts[$0].trimmingCharacters(in: .whitespaces) }
                    if vals.allSatisfy({ !$0.isEmpty }) { vm.setNames(vals) }
                }.buttonStyle(PrimaryButtonStyle(fill: Theme.navy))
            }
        } else if vm.starter == nil {
            Card {
                Text(lang.t2("ارمِ النرد لاختيار من يبدأ", "Roll the dice to choose who starts"))
                    .font(Theme.font(15)).foregroundStyle(Theme.muted)
                Button("🎲 " + lang.t2("ارمِ النرد", "Roll dice")) { withAnimation { vm.roll() } }
                    .buttonStyle(PrimaryButtonStyle(fill: Theme.gold))
                Button(lang.t2("تعديل الأسماء", "Edit names")) { vm.editNames() }
                    .font(Theme.font(13)).foregroundStyle(Theme.gold)
            }
        } else if vm.over {
            let t = vm.totals
            let winner = (0..<4).max(by: { t[$0] < t[$1] }) ?? 0
            Card {
                Text(lang.t2("انتهت اللعبة 🎉", "Game over 🎉")).font(Theme.font(18, weight: .bold)).foregroundStyle(Theme.navy)
                Text("🏆 \(vm.players[winner]) (\(t[winner]))").font(Theme.font(16, weight: .bold)).foregroundStyle(Theme.gold)
            }
        } else {
            Card {
                HStack {
                    Text("👑 \(lang.t2("مملكة","Kingdom")) \(vm.kingdomIndex+1)/4")
                        .font(Theme.font(13, weight: .bold)).foregroundStyle(Theme.gold)
                    Text(vm.players[vm.owner ?? 0]).font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.navy)
                    Spacer()
                    Text("\(vm.within+1)/5").font(Theme.font(13)).foregroundStyle(Theme.muted)
                }
                let cols = [GridItem(.flexible()), GridItem(.flexible())]
                LazyVGrid(columns: cols, spacing: 8) {
                    ForEach(contracts, id: \.id) { c in
                        let usedUp = vm.used.contains(c.id)
                        Button { contract = c.id } label: {
                            Text(lang.code == "ar" ? c.ar : c.en)
                                .font(Theme.font(14, weight: .bold))
                                .foregroundStyle(usedUp ? Theme.muted : .white)
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                                .background(usedUp ? Theme.bg : Theme.navy)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }.disabled(usedUp)
                    }
                }
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Button("↶ " + lang.t2("تراجع", "Undo")) { vm.undo() }
                .buttonStyle(SmallCtrl(fill: Theme.ink)).disabled(vm.rounds.isEmpty)
            Button("🔄 " + lang.t2("لعبة جديدة", "New game")) { confirmNew = true }
                .buttonStyle(SmallCtrl(fill: Theme.maroon))
        }
    }

    @ViewBuilder private var history: some View {
        if !vm.rounds.isEmpty {
            Card {
                ForEach(vm.rounds.reversed()) { r in
                    HStack {
                        Text(contractLabel(r.contract) + " · " + vm.players[r.owner])
                            .font(Theme.font(12)).foregroundStyle(Theme.navy)
                        Spacer()
                        ForEach(0..<4, id: \.self) { i in
                            Text((r.deltas[i] > 0 ? "+" : "") + "\(r.deltas[i])")
                                .font(Theme.font(12)).foregroundStyle(Theme.muted).frame(width: 42)
                        }
                    }
                }
            }
        }
    }

    private func contractLabel(_ id: String) -> String {
        let c = contracts.first { $0.id == id }
        return lang.code == "ar" ? (c?.ar ?? id) : (c?.en ?? id)
    }
}

// MARK: - Contract entry sheet

private struct ContractSheet: View {
    let contract: String
    let players: [String]
    let lang: Lang
    let done: ([Int], String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var kingTaker = 0
    @State private var kingDouble = false
    @State private var queenTakers = [0, 0, 0, 0]
    @State private var queenDoubles = [false, false, false, false]
    @State private var counts = [0, 0, 0, 0]        // diamonds/tricks
    @State private var order = [1, 2, 3, 4]          // trix

    var body: some View {
        NavigationStack {
            Form {
                switch contract {
                case "king":
                    Picker(lang.t2("من أخذها؟", "Who took it?"), selection: $kingTaker) { names }
                    Toggle(lang.t2("دبل (مضاعف)", "Double"), isOn: $kingDouble)
                case "queens":
                    ForEach(0..<4, id: \.self) { q in
                        Section("\(lang.t2("البنت","Queen")) \(q+1)") {
                            Picker(lang.t2("من أخذها؟", "Taker"), selection: $queenTakers[q]) { names }
                            Toggle(lang.t2("دبل", "Double"), isOn: $queenDoubles[q])
                        }
                    }
                case "diamonds", "tricks":
                    Section(footer: Text("\(counts.reduce(0,+)) / 13").foregroundStyle(counts.reduce(0,+) == 13 ? Color(hex:"2e7d5b") : Theme.maroon)) {
                        ForEach(0..<4, id: \.self) { i in
                            Stepper("\(players[i]): \(counts[i])", value: $counts[i], in: 0...13)
                        }
                    }
                case "trix":
                    ForEach(0..<4, id: \.self) { i in
                        Picker("\(players[i])", selection: $order[i]) {
                            ForEach(1..<5, id: \.self) { Text("\($0)").tag($0) }
                        }
                    }
                default: EmptyView()
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(lang.t2("إلغاء","Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(lang.t2("إضافة","Add")) { done(computeDeltas(), title) }
                        .disabled(!valid)
                }
            }
        }
    }

    private var names: some View {
        ForEach(0..<4, id: \.self) { Text(players[$0]).tag($0) }
    }

    private var title: String {
        switch contract {
        case "king": return lang.t2("شايب الهاص", "King ♥")
        case "queens": return lang.t2("بنات", "Queens")
        case "diamonds": return lang.t2("الديمن", "Diamonds")
        case "tricks": return lang.t2("لطوش", "Tricks")
        default: return lang.t2("تركس", "Trix")
        }
    }

    private var valid: Bool {
        if contract == "diamonds" || contract == "tricks" { return counts.reduce(0,+) == 13 }
        return true
    }

    private func computeDeltas() -> [Int] {
        var d = [0, 0, 0, 0]
        switch contract {
        case "king": d[kingTaker] = kingDouble ? -150 : -75
        case "queens": for q in 0..<4 { d[queenTakers[q]] += queenDoubles[q] ? -50 : -25 }
        case "diamonds": for i in 0..<4 { d[i] = counts[i] * -10 }
        case "tricks": for i in 0..<4 { d[i] = counts[i] * -15 }
        case "trix": let pts = [200,150,100,50]; for i in 0..<4 { d[i] = pts[max(0,min(3, order[i]-1))] }
        default: break
        }
        return d
    }
}
