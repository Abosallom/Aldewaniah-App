//  RouletteView.swift
//  Native Lucky Roulette — mirrors js/modules/roulette.js.
//  Add options, spin the wheel, it lands on a random one. Saved locally.

import SwiftUI
import Combine

private struct RouletteState: Codable {
    var items: [String] = ["أحمد", "سعود", "فهد", "عبدالله"]
    var removeWinner = false
}

final class RouletteVM: ObservableObject {
    private let key = "aldewaniah.roulette.v1"
    @Published var items: [String]
    @Published var removeWinner: Bool { didSet { persist() } }

    init() {
        let s = Persist.load("aldewaniah.roulette.v1", RouletteState.self, default: RouletteState())
        items = s.items
        removeWinner = s.removeWinner
    }
    private func persist() { Persist.save(key, RouletteState(items: items, removeWinner: removeWinner)) }

    func add(_ v: String) {
        let t = v.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        items.append(t); persist()
    }
    func remove(at i: Int) { guard items.indices.contains(i) else { return }; items.remove(at: i); persist() }
    func removeWinnerAt(_ i: Int) { remove(at: i) }
}

struct RouletteView: View {
    @EnvironmentObject var lang: Lang
    @StateObject private var vm = RouletteVM()
    @State private var rotation: Double = 0
    @State private var spinning = false
    @State private var winnerText: String?
    @State private var draft = ""

    private let colors: [Color] = [
        Color(hex: "1A2744"), Color(hex: "722F37"), Color(hex: "C2A050"),
        Color(hex: "2e7d5b"), Color(hex: "34506e"), Color(hex: "a8863c")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                wheel
                if let w = winnerText {
                    Text("🎉 \(lang.t2("الفائز", "Winner")): \(w)")
                        .font(Theme.font(18, weight: .bold)).foregroundStyle(Theme.navy)
                }
                Button(spinning ? lang.t2("يدور…", "Spinning…") : "🎯 " + lang.t2("دوّر", "Spin")) { spin() }
                    .buttonStyle(PrimaryButtonStyle(fill: Theme.gold))
                    .disabled(spinning || vm.items.count < 2)
                editor
            }
            .padding(16)
        }
        .background(Theme.bg)
        .navigationTitle(lang.t2("عجلة الحظ", "Roulette"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var wheel: some View {
        ZStack {
            Circle().fill(Color(hex: "fffdf8"))
            if vm.items.count >= 2 {
                ForEach(Array(vm.items.enumerated()), id: \.offset) { i, label in
                    WheelSegment(index: i, count: vm.items.count)
                        .fill(colors[i % colors.count])
                        .overlay(WheelSegment(index: i, count: vm.items.count).stroke(Color(hex: "fffdf8"), lineWidth: 1.5))
                    segmentLabel(label, i: i, count: vm.items.count)
                }
            }
            Circle().fill(Theme.cream).frame(width: 46, height: 46)
                .overlay(Circle().stroke(Theme.gold, lineWidth: 3))
        }
        .frame(width: 300, height: 300)
        .rotationEffect(.degrees(rotation))
        .overlay(alignment: .top) {
            Triangle().fill(Theme.maroon).frame(width: 22, height: 26).offset(y: -6)
        }
        .opacity(vm.items.count < 2 ? 0.5 : 1)
        .onTapGesture { spin() }
    }

    private func segmentLabel(_ text: String, i: Int, count: Int) -> some View {
        let seg = 360.0 / Double(count)
        let mid = Double(i) * seg + seg / 2
        let col = colors[i % colors.count]
        let dark = !(col == Color(hex: "C2A050") || col == Color(hex: "a8863c"))
        let shown = text.count > 11 ? String(text.prefix(10)) + "…" : text
        return Text(shown)
            .font(Theme.font(14, weight: .bold))
            .foregroundStyle(dark ? Theme.cream : Theme.navy)
            .rotationEffect(.degrees(mid > 90 && mid < 270 ? mid + 180 : mid))
            .offset(x: sin(mid * .pi / 180) * 93, y: -cos(mid * .pi / 180) * 93)
    }

    private var editor: some View {
        Card {
            Text(lang.t2("الخيارات", "Options"))
                .font(Theme.font(16, weight: .bold)).frame(maxWidth: .infinity, alignment: lang.isRTL ? .trailing : .leading)
                .foregroundStyle(Theme.navy)
            HStack {
                TextField(lang.t2("اكتب خياراً…", "Type an option…"), text: $draft)
                    .padding(10).background(Theme.bg).clipShape(RoundedRectangle(cornerRadius: 10))
                    .onSubmit { vm.add(draft); draft = "" }
                Button(lang.t2("أضف", "Add")) { vm.add(draft); draft = "" }
                    .buttonStyle(SmallCtrl(fill: Theme.navy)).frame(width: 70)
            }
            FlexWrap(vm.items) { i, item in
                HStack(spacing: 4) {
                    Text(item).font(Theme.font(14))
                    Button { vm.remove(at: i) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted) }
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Theme.bg).clipShape(Capsule())
            }
            Toggle(lang.t2("احذف الفائز بعد الدوران", "Remove winner after spin"), isOn: $vm.removeWinner)
                .font(Theme.font(14)).tint(Theme.gold)
        }
    }

    private func spin() {
        let n = vm.items.count
        guard !spinning, n >= 2 else { return }
        spinning = true; winnerText = nil
        let seg = 360.0 / Double(n)
        let win = Int.random(in: 0..<n)
        let center = Double(win) * seg + seg / 2
        let targetMod = (360 - center).truncatingRemainder(dividingBy: 360)
        let currentMod = (rotation.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        var delta = (targetMod - currentMod + 360).truncatingRemainder(dividingBy: 360)
        let jitter = (Double.random(in: 0...1) - 0.5) * seg * 0.5
        delta += 5 * 360 + jitter
        withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 4.6)) {
            rotation += delta
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.7) {
            spinning = false
            winnerText = vm.items[win]
            let gen = UINotificationFeedbackGenerator(); gen.notificationOccurred(.success)
            if vm.removeWinner && vm.items.count > 2 {
                vm.removeWinnerAt(win)
                rotation = rotation.truncatingRemainder(dividingBy: 360)
            }
        }
    }
}

/// A single pie-slice shape for segment `index` of `count`.
private struct WheelSegment: Shape {
    let index: Int
    let count: Int
    func path(in rect: CGRect) -> Path {
        let seg = 360.0 / Double(count)
        // -90 so 0° is at the top, matching the web wheel.
        let start = Angle(degrees: Double(index) * seg - 90)
        let end = Angle(degrees: Double(index + 1) * seg - 90)
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path()
        p.move(to: c)
        p.addArc(center: c, radius: rect.width / 2, startAngle: start, endAngle: end, clockwise: false)
        p.closeSubpath()
        return p
    }
}

private struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

/// Minimal wrapping layout for the option chips.
struct FlexWrap<Content: View>: View {
    let items: [String]
    let content: (Int, String) -> Content
    init(_ items: [String], @ViewBuilder content: @escaping (Int, String) -> Content) {
        self.items = items; self.content = content
    }
    var body: some View {
        let cols = [GridItem(.adaptive(minimum: 84), spacing: 8)]
        LazyVGrid(columns: cols, alignment: .leading, spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in content(i, item) }
        }
    }
}
