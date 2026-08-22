//  BalootCalcView.swift
//  Native Baloot score sheet — mirrors js/modules/baloot.js.
//  Two totals with a dealer arrow, two entry fields (لنا/لهم) + احسب,
//  kaboot helper, undo, new game, rename, stats, target. First to 152 wins.

import SwiftUI
import Combine

private struct BalootState: Codable {
    var usName = ""
    var themName = ""
    var target = 152
    var dealer = "us"            // "us" | "them"
    var rounds: [[String: Int]] = []   // [{"us":x,"them":y}]
    var winsUs = 0
    var winsThem = 0
    var concluded = false
}

final class BalootVM: ObservableObject {
    private let key = "aldewaniah.baloot.v1"
    @Published fileprivate var s: BalootState { didSet { Persist.save(key, s) } }
    @Published var eUs = ""
    @Published var eThem = ""

    init() { s = Persist.load("aldewaniah.baloot.v1", BalootState.self, default: BalootState()) }

    var usTotal: Int { s.rounds.reduce(0) { $0 + ($1["us"] ?? 0) } }
    var themTotal: Int { s.rounds.reduce(0) { $0 + ($1["them"] ?? 0) } }
    var dealer: String { s.dealer }
    var concluded: Bool { s.concluded }
    var target: Int { s.target }
    var winsUs: Int { s.winsUs }
    var winsThem: Int { s.winsThem }
    var rounds: [[String: Int]] { s.rounds }
    var canUndo: Bool { !s.rounds.isEmpty }

    func nameUs(_ lang: Lang) -> String { s.usName.isEmpty ? lang.t2("لنا", "Us") : s.usName }
    func nameThem(_ lang: Lang) -> String { s.themName.isEmpty ? lang.t2("لهم", "Them") : s.themName }

    func flipDealer() { s.dealer = s.dealer == "us" ? "them" : "us" }

    func commit() {
        let u = max(0, Int(eUs) ?? 0)
        let t = max(0, Int(eThem) ?? 0)
        if u == 0 && t == 0 { return }
        s.rounds.append(["us": u, "them": t])
        eUs = ""; eThem = ""
        checkWin()
    }

    private func checkWin() {
        let u = usTotal, t = themTotal
        if !s.concluded && (u >= s.target || t >= s.target) && u != t {
            s.concluded = true
            if u > t { s.winsUs += 1 } else { s.winsThem += 1 }
        }
    }

    func kaboot(winner: String) {
        if winner == "us" { eThem = "0" } else { eUs = "0" }
    }

    func undo() {
        guard !s.rounds.isEmpty else { return }
        if s.concluded {
            let u = usTotal, t = themTotal
            if u > t { s.winsUs = max(0, s.winsUs - 1) } else { s.winsThem = max(0, s.winsThem - 1) }
            s.concluded = false
        }
        s.rounds.removeLast()
    }

    func newGame() {
        s.rounds = []; s.concluded = false; eUs = ""; eThem = ""
        s.dealer = s.dealer == "us" ? "them" : "us"
    }

    func setName(us: Bool, _ v: String) {
        if us { s.usName = v.trimmingCharacters(in: .whitespaces) }
        else { s.themName = v.trimmingCharacters(in: .whitespaces) }
    }
    func setTarget(_ v: Int) { if v > 0 { s.target = v } }
    func resetStats() { s.winsUs = 0; s.winsThem = 0 }
}

struct BalootCalcView: View {
    @EnvironmentObject var lang: Lang
    @StateObject private var vm = BalootVM()
    @FocusState private var focus: Side?
    @State private var showStats = false
    @State private var showKaboot = false
    @State private var confirmNew = false
    @State private var renameSide: Side?
    @State private var nameDraft = ""

    enum Side: Hashable { case us, them }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                totals
                if vm.concluded {
                    let winnerUs = vm.usTotal >= vm.themTotal
                    Text("🏆 \(winnerUs ? vm.nameUs(lang) : vm.nameThem(lang)) \(lang.t2("كسب الصكة", "won the game"))")
                        .font(Theme.font(18, weight: .bold)).foregroundStyle(Theme.gold)
                        .padding().frame(maxWidth: .infinity).background(Theme.navy)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    Button(lang.t2("صكة جديدة", "New game")) { vm.newGame() }
                        .buttonStyle(PrimaryButtonStyle(fill: Theme.navy))
                } else {
                    entryRow
                    controls
                }
                sheet
            }
            .padding(16)
        }
        .background(Theme.bg)
        .navigationTitle(lang.t2("حاسبة بلوت", "Baloot"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showStats = true } label: { Image(systemName: "chart.bar.fill") }
                    .tint(Theme.gold)
            }
        }
        .confirmationDialog(lang.t2("مين دقّ الولد؟", "Who took all?"), isPresented: $showKaboot, titleVisibility: .visible) {
            Button(vm.nameUs(lang)) { vm.kaboot(winner: "us") }
            Button(vm.nameThem(lang)) { vm.kaboot(winner: "them") }
        }
        .confirmationDialog(lang.t2("بدء صكة جديدة؟ ستُصفّر النقاط الحالية.", "Start a new game? Points will be cleared."), isPresented: $confirmNew, titleVisibility: .visible) {
            Button(lang.t2("صكة جديدة", "New game"), role: .destructive) { vm.newGame() }
        }
        .alert(lang.t2("تغيير الاسم", "Rename"), isPresented: Binding(get: { renameSide != nil }, set: { if !$0 { renameSide = nil } })) {
            TextField(lang.t2("الاسم", "Name"), text: $nameDraft)
            Button(lang.t2("حفظ", "Save")) {
                if let side = renameSide { vm.setName(us: side == .us, nameDraft) }
                renameSide = nil
            }
            Button(lang.t2("إلغاء", "Cancel"), role: .cancel) { renameSide = nil }
        }
        .sheet(isPresented: $showStats) { statsSheet }
    }

    private var totals: some View {
        HStack(spacing: 8) {
            teamSide(.us)
            Button { vm.flipDealer() } label: {
                Image(systemName: "arrow.left")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(vm.dealer == "them" ? Theme.maroon : Theme.gold)
                    .clipShape(Circle())
                    .rotationEffect(.degrees(vm.dealer == "them" ? 180 : 0))
            }
            teamSide(.them)
        }
    }

    private func teamSide(_ side: Side) -> some View {
        let isUs = side == .us
        let lead = vm.concluded && (isUs ? vm.usTotal >= vm.themTotal : vm.themTotal > vm.usTotal)
        return VStack(spacing: 4) {
            Button {
                nameDraft = isUs ? vm.nameUs(lang) : vm.nameThem(lang)
                renameSide = side
            } label: {
                Text(isUs ? vm.nameUs(lang) : vm.nameThem(lang))
                    .font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.muted)
            }
            Text("\(isUs ? vm.usTotal : vm.themTotal)")
                .font(Theme.font(40, weight: .bold))
                .foregroundStyle(lead ? Theme.gold : Theme.navy)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var entryRow: some View {
        HStack(spacing: 10) {
            circle(.us, text: $vm.eUs)
            Button(lang.t2("احسب", "Add")) { vm.commit(); focus = nil }
                .font(Theme.font(18, weight: .bold)).foregroundStyle(.white)
                .frame(width: 84, height: 84).background(Theme.gold).clipShape(Circle())
            circle(.them, text: $vm.eThem)
        }
    }

    private func circle(_ side: Side, text: Binding<String>) -> some View {
        TextField("0", text: text)
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .font(Theme.font(26, weight: .bold))
            .frame(width: 84, height: 84)
            .background(Theme.card)
            .clipShape(Circle())
            .overlay(Circle().stroke(Theme.navy.opacity(0.25), lineWidth: 2))
            .focused($focus, equals: side)
            .onChange(of: text.wrappedValue) { _, v in
                let digits = String(v.filter(\.isNumber).prefix(3))
                if digits != v { text.wrappedValue = digits }
                if digits.count >= 2 {                       // auto-jump like the web app
                    focus = (side == .us) ? .them : .us
                }
            }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Button(lang.t2("صكة جديدة", "New")) {
                if vm.canUndo { confirmNew = true } else { vm.newGame() }
            }.buttonStyle(SmallCtrl(fill: Theme.navy))
            Button(lang.t2("دق الولد ♣", "Kaboot ♣")) { showKaboot = true }
                .buttonStyle(SmallCtrl(fill: Theme.maroon))
            Button(lang.t2("تراجع", "Undo")) { vm.undo() }
                .buttonStyle(SmallCtrl(fill: Theme.ink))
                .disabled(!vm.canUndo)
        }
    }

    private var sheet: some View {
        Card {
            HStack {
                Text(vm.nameUs(lang)).frame(maxWidth: .infinity)
                Text(vm.nameThem(lang)).frame(maxWidth: .infinity)
            }.font(Theme.font(14, weight: .bold)).foregroundStyle(Theme.navy)
            ForEach(Array(vm.rounds.enumerated()), id: \.offset) { _, r in
                HStack {
                    Text("\(r["us"] ?? 0)").frame(maxWidth: .infinity)
                    Text("\(r["them"] ?? 0)").frame(maxWidth: .infinity)
                }.font(Theme.font(15)).foregroundStyle(Theme.text)
            }
        }
    }

    private var statsSheet: some View {
        VStack(spacing: 18) {
            Text(lang.t2("الإحصائيات", "Stats")).font(Theme.font(20, weight: .bold)).padding(.top, 24)
            Text("\(vm.nameUs(lang))  \(vm.winsUs)  —  \(vm.winsThem)  \(vm.nameThem(lang))")
                .font(Theme.font(18, weight: .bold)).foregroundStyle(Theme.navy)
            Button(lang.t2("تبديل الموزّع", "Switch dealer")) { vm.flipDealer() }
                .buttonStyle(PrimaryButtonStyle(fill: Theme.navy))
            Button(lang.t2("تصفير الإحصائيات", "Reset stats")) { vm.resetStats() }
                .buttonStyle(PrimaryButtonStyle(fill: Theme.maroon))
            Spacer()
        }.padding(20).presentationDetents([.medium])
    }
}

/// Small pill control used by the calculators.
struct SmallCtrl: ButtonStyle {
    var fill: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(14, weight: .bold)).foregroundStyle(.white)
            .frame(maxWidth: .infinity).padding(.vertical, 11)
            .background(fill.opacity(configuration.isPressed ? 0.85 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
