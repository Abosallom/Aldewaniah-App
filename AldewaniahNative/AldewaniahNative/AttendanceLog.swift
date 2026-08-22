//  AttendanceLog.swift
//  Native check-in / attendance log (سجل الحضور) for admins — mirrors the web
//  admin log. Reads the `checkins` collection { day, name, uid, at, removed },
//  groups by day (newest first) and lists who attended each day + the time.

import SwiftUI
import Combine
import FirebaseFirestore

private struct CheckinEntry: Identifiable {
    let id: String
    var name: String
    var at: Date?
    var removed: Bool
}

private struct CheckinDay: Identifiable {
    var id: String { day }
    var day: String
    var entries: [CheckinEntry]
    var active: Int { entries.filter { !$0.removed }.count }
}

@MainActor
private final class AttendanceService: ObservableObject {
    @Published var days: [CheckinDay] = []
    @Published var loading = true
    private let db = Firestore.firestore()

    static func dayNum(_ d: String) -> Int {
        let p = d.split(separator: "-").map { Int($0) ?? 0 }
        guard p.count == 3 else { return 0 }
        return p[0] * 10000 + p[1] * 100 + p[2]
    }

    func load() {
        loading = true
        db.collection("checkins").getDocuments { [weak self] snap, _ in
            guard let self else { return }
            Task { @MainActor in
                self.loading = false
                var byDay: [String: [CheckinEntry]] = [:]
                for d in snap?.documents ?? [] {
                    let m = d.data()
                    let day = m["day"] as? String ?? "—"
                    let e = CheckinEntry(
                        id: d.documentID,
                        name: m["name"] as? String ?? "—",
                        at: (m["at"] as? Timestamp)?.dateValue(),
                        removed: m["removed"] as? Bool ?? false)
                    byDay[day, default: []].append(e)
                }
                self.days = byDay.map { day, entries in
                    CheckinDay(day: day, entries: entries.sorted {
                        ($0.at ?? .distantPast) < ($1.at ?? .distantPast)
                    })
                }.sorted { Self.dayNum($0.day) > Self.dayNum($1.day) }
            }
        }
    }
}

struct AttendanceLogSection: View {
    let lang: Lang
    @StateObject private var svc = AttendanceService()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(lang.t2("سجل الحضور", "Check-in log")).font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.text)
                Spacer()
                Button { svc.load(); Haptics.tap() } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 14)).foregroundStyle(Theme.navy)
                }
            }
            if svc.loading {
                ProgressView().frame(maxWidth: .infinity)
            } else if svc.days.isEmpty {
                Text(lang.t2("لا يوجد حضور مسجّل بعد", "No check-ins recorded yet"))
                    .font(Theme.font(13)).foregroundStyle(Theme.muted)
            } else {
                ForEach(svc.days) { d in
                    Card {
                        HStack {
                            Text(fmtDay(d.day)).font(Theme.font(14, weight: .bold)).foregroundStyle(Theme.navy)
                            Spacer()
                            Text("\(d.active) \(lang.t2("حاضر", "present"))")
                                .font(Theme.font(11, weight: .bold)).foregroundStyle(Theme.gold)
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(Theme.gold.opacity(0.15)).clipShape(Capsule())
                        }
                        ForEach(d.entries) { e in
                            HStack(spacing: 10) {
                                Text(initials(e.name)).font(Theme.font(12, weight: .bold)).foregroundStyle(.white)
                                    .frame(width: 32, height: 32)
                                    .background(e.removed ? Theme.muted : Theme.gold).clipShape(Circle())
                                Text(e.name).font(Theme.font(14))
                                    .foregroundStyle(e.removed ? Theme.muted : Theme.text)
                                    .strikethrough(e.removed)
                                if e.removed {
                                    Text(lang.t2("ألغى الحضور", "Cancelled"))
                                        .font(Theme.font(10, weight: .bold)).foregroundStyle(Theme.maroon)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Theme.maroon.opacity(0.12)).clipShape(Capsule())
                                }
                                Spacer()
                                Text(e.at.map { Fmt.hm.string(from: $0) } ?? "")
                                    .font(Theme.font(12)).foregroundStyle(Theme.muted)
                            }
                        }
                    }
                }
            }
        }
        .onAppear { svc.load() }
    }

    private func fmtDay(_ d: String) -> String {
        let p = d.split(separator: "-").map { Int($0) ?? 0 }
        guard p.count == 3 else { return d }
        let cal = Calendar.current
        let todayC = cal.dateComponents([.year, .month, .day], from: Date())
        if p[0] == todayC.year && p[1] == todayC.month && p[2] == todayC.day {
            return lang.t2("اليوم", "Today")
        }
        var c = DateComponents(); c.year = p[0]; c.month = p[1]; c.day = p[2]
        guard let date = cal.date(from: c) else { return d }
        return Fmt.localized("EEE d MMM", lang.code == "ar" ? "ar" : "en_GB").string(from: date)
    }

    private func initials(_ name: String) -> String {
        let p = name.split(separator: " ")
        return ((p.first.map { String($0.prefix(1)) } ?? "") +
                (p.dropFirst().first.map { String($0.prefix(1)) } ?? "")).uppercased()
    }
}
