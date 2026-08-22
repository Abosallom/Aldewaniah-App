//  CalendarView.swift
//  Native "التقويم" shared events — same Firestore `events` collection as the web.
//  event = { title, date:"YYYY-MM-DD", time, note, byUid, byName, at }

import SwiftUI
import Combine
import FirebaseFirestore

fileprivate struct Event: Identifiable {
    let id: String
    var title: String
    var date: String
    var time: String
    var note: String
    var byUid: String
    var byName: String
}

@MainActor
fileprivate final class EventService: ObservableObject {
    @Published var items: [Event] = []
    @Published var loaded = false
    private let db = Firestore.firestore()
    private var listener: ListenerRegistration?

    static func todayStr() -> String { Fmt.ymd.string(from: Date()) }

    func start() {
        guard listener == nil else { return }
        listener = db.collection("events").order(by: "date").limit(to: 200)
            .addSnapshotListener { [weak self] snap, _ in
                guard let self else { return }
                let today = Self.todayStr()
                var out: [Event] = []
                for d in snap?.documents ?? [] {
                    let m = d.data()
                    let date = m["date"] as? String ?? ""
                    if date < today { continue }
                    out.append(Event(
                        id: d.documentID,
                        title: m["title"] as? String ?? "—",
                        date: date,
                        time: m["time"] as? String ?? "",
                        note: m["note"] as? String ?? "",
                        byUid: m["byUid"] as? String ?? "",
                        byName: m["byName"] as? String ?? "—"))
                }
                self.items = out; self.loaded = true
            }
    }
    func stop() { listener?.remove(); listener = nil }

    func add(title: String, date: String, time: String, note: String, uid: String, name: String) {
        db.collection("events").addDocument(data: [
            "title": title, "date": date, "time": time, "note": note,
            "byUid": uid, "byName": name, "at": FieldValue.serverTimestamp()])
    }
    func delete(_ id: String) { db.collection("events").document(id).delete() }
}

struct CalendarView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang
    @StateObject private var svc = EventService()

    @State private var title = ""
    @State private var date = Date()
    @State private var time = Date()
    @State private var useTime = false
    @State private var note = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Card {
                    Text(lang.t2("إضافة مناسبة", "Add event")).font(Theme.font(16, weight: .bold))
                        .frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(Theme.navy)
                    tf(lang.t2("العنوان (مثال: عشاء الديوانية)", "Title (e.g. Dewaniah dinner)"), $title)
                    DatePicker(lang.t2("التاريخ", "Date"), selection: $date, displayedComponents: .date)
                        .font(Theme.font(14))
                    Toggle(lang.t2("تحديد وقت", "Set a time"), isOn: $useTime).font(Theme.font(14)).tint(Theme.gold)
                    if useTime {
                        DatePicker(lang.t2("الوقت", "Time"), selection: $time, displayedComponents: .hourAndMinute)
                            .font(Theme.font(14))
                    }
                    tf(lang.t2("تفاصيل (اختياري)", "Details (optional)"), $note)
                    Button(lang.t2("إضافة", "Add")) {
                        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                        svc.add(title: title.trimmingCharacters(in: .whitespaces),
                                date: dateStr(date), time: useTime ? timeStr(time) : "",
                                note: note.trimmingCharacters(in: .whitespaces),
                                uid: session.uid, name: session.myName)
                        Haptics.success(); title = ""; note = ""; useTime = false
                    }
                    .buttonStyle(BouncyButtonStyle(fill: Theme.navy))
                }

                if svc.loaded && svc.items.isEmpty {
                    Text(lang.t2("لا توجد مناسبات قادمة", "No upcoming events"))
                        .font(Theme.font(14)).foregroundStyle(Theme.muted).padding(.top, 20)
                }
                ForEach(svc.items) { e in card(e) }
            }
            .padding(16)
        }
        .background(Theme.bg)
        .navigationTitle(lang.t2("التقويم", "Calendar"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { svc.start() }
        .onDisappear { svc.stop() }
    }

    private func card(_ e: Event) -> some View {
        let canDelete = session.isAdmin || e.byUid == session.uid
        let isToday = e.date == EventService.todayStr()
        return Card {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 2) {
                    Text(String(e.date.suffix(2))).font(Theme.font(20, weight: .bold))
                        .foregroundStyle(isToday ? .white : Theme.navy)
                    Text(isToday ? lang.t2("اليوم", "Today") : monthShort(e.date))
                        .font(Theme.font(10, weight: .bold)).foregroundStyle(isToday ? .white : Theme.muted)
                }
                .frame(width: 56, height: 56)
                .background(isToday ? Theme.maroon : Theme.gold.opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 12))

                VStack(alignment: .leading, spacing: 3) {
                    Text(e.title).font(Theme.font(16, weight: .bold)).foregroundStyle(Theme.navy)
                    Text(prettyDate(e.date) + (e.time.isEmpty ? "" : " • \(e.time)"))
                        .font(Theme.font(12)).foregroundStyle(Theme.muted)
                    if !e.note.isEmpty { Text(e.note).font(Theme.font(13)).foregroundStyle(Theme.text) }
                    Text(lang.t2("أضافها", "by") + " \(e.byName)").font(Theme.font(11)).foregroundStyle(Theme.muted)
                }
                Spacer()
                if canDelete {
                    Button { svc.delete(e.id); Haptics.warning() } label: {
                        Image(systemName: "trash").foregroundStyle(Theme.maroon)
                    }
                }
            }
        }
    }

    private func tf(_ ph: String, _ text: Binding<String>) -> some View {
        TextField(ph, text: text).font(Theme.font(15)).padding(12).background(Theme.bg)
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }
    private func dateStr(_ d: Date) -> String { Fmt.ymd.string(from: d) }
    private func timeStr(_ d: Date) -> String { Fmt.hm.string(from: d) }
    private func monthShort(_ s: String) -> String {
        guard let d = parse(s) else { return "" }
        return Fmt.localized("MMM", lang.code == "ar" ? "ar" : "en").string(from: d)
    }
    private func prettyDate(_ s: String) -> String {
        guard let d = parse(s) else { return s }
        return Fmt.localized("EEEE d MMMM", lang.code == "ar" ? "ar" : "en_GB").string(from: d)
    }
    private func parse(_ s: String) -> Date? { Fmt.ymd.date(from: s) }
}
