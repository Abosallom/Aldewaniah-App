//  PollsView.swift
//  Native "التصويت" polls — same Firestore `polls` collection as the web.
//  poll = { q, options:[String], votes:{uid:idx}, closed, byUid, byName, at }

import SwiftUI
import Combine
import FirebaseFirestore

fileprivate struct Poll: Identifiable {
    let id: String
    var q: String
    var options: [String]
    var votes: [String: Int]
    var closed: Bool
    var byUid: String
    var byName: String

    func counts() -> ([Int], Int) {
        var c = Array(repeating: 0, count: options.count); var total = 0
        for v in votes.values where v >= 0 && v < c.count { c[v] += 1; total += 1 }
        return (c, total)
    }
    func myChoice(_ uid: String) -> Int? { votes[uid] }
}

@MainActor
fileprivate final class PollService: ObservableObject {
    @Published var items: [Poll] = []
    @Published var loaded = false
    private let db = Firestore.firestore()
    private var listener: ListenerRegistration?

    func start() {
        guard listener == nil else { return }
        listener = db.collection("polls").order(by: "at", descending: true).limit(to: 50)
            .addSnapshotListener { [weak self] snap, _ in
                guard let self else { return }
                var out: [Poll] = []
                for d in snap?.documents ?? [] {
                    let m = d.data()
                    out.append(Poll(
                        id: d.documentID,
                        q: m["q"] as? String ?? "—",
                        options: m["options"] as? [String] ?? [],
                        votes: m["votes"] as? [String: Int] ?? [:],
                        closed: m["closed"] as? Bool ?? false,
                        byUid: m["byUid"] as? String ?? "",
                        byName: m["byName"] as? String ?? "—"))
                }
                self.items = out; self.loaded = true
            }
    }
    func stop() { listener?.remove(); listener = nil }

    func create(q: String, options: [String], uid: String, name: String) {
        db.collection("polls").addDocument(data: [
            "q": q, "options": options, "votes": [:], "closed": false,
            "byUid": uid, "byName": name, "at": FieldValue.serverTimestamp()])
    }
    func vote(_ id: String, idx: Int, uid: String) {
        db.collection("polls").document(id).setData(["votes": [uid: idx]], merge: true)
    }
    func toggleClose(_ id: String, closed: Bool) {
        db.collection("polls").document(id).updateData(["closed": !closed])
    }
    func delete(_ id: String) { db.collection("polls").document(id).delete() }
}

struct PollsView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang
    @StateObject private var svc = PollService()

    @State private var question = ""
    @State private var options: [String] = ["", ""]

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Card {
                    Text(lang.t2("استطلاع جديد", "New poll")).font(Theme.font(16, weight: .bold))
                        .frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(Theme.navy)
                    tf(lang.t2("السؤال (مثال: وين نتعشّى؟)", "Question (e.g. Where to eat?)"), $question)
                    ForEach(options.indices, id: \.self) { i in
                        tf(lang.t2("خيار", "Option") + " \(i + 1)", $options[i])
                    }
                    if options.count < 5 {
                        Button(lang.t2("+ إضافة خيار", "+ Add option")) { options.append(""); Haptics.tap() }
                            .font(Theme.font(13, weight: .bold)).foregroundStyle(Theme.navy)
                    }
                    Button(lang.t2("نشر الاستطلاع", "Post poll")) {
                        let opts = options.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        guard !question.trimmingCharacters(in: .whitespaces).isEmpty, opts.count >= 2 else { return }
                        svc.create(q: question.trimmingCharacters(in: .whitespaces), options: Array(opts.prefix(5)),
                                   uid: session.uid, name: session.myName)
                        Haptics.success(); question = ""; options = ["", ""]
                    }
                    .buttonStyle(BouncyButtonStyle(fill: Theme.navy))
                }

                if svc.loaded && svc.items.isEmpty {
                    Text(lang.t2("لا توجد استطلاعات — أنشئ واحدًا", "No polls yet — create one"))
                        .font(Theme.font(14)).foregroundStyle(Theme.muted).padding(.top, 20)
                }
                ForEach(svc.items) { p in card(p) }
            }
            .padding(16)
        }
        .background(Theme.bg)
        .navigationTitle(lang.t2("التصويت", "Polls"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { svc.start() }
        .onDisappear { svc.stop() }
    }

    private func card(_ p: Poll) -> some View {
        let (counts, total) = p.counts()
        let mine = p.myChoice(session.uid)
        let canManage = session.isAdmin || p.byUid == session.uid
        return Card {
            HStack {
                Text((p.closed ? "🔒 " : "") + p.q).font(Theme.font(16, weight: .bold)).foregroundStyle(Theme.navy)
                Spacer()
                if canManage {
                    Button { svc.delete(p.id); Haptics.warning() } label: {
                        Image(systemName: "trash").foregroundStyle(Theme.maroon)
                    }
                }
            }
            ForEach(p.options.indices, id: \.self) { i in
                let pct = total > 0 ? Int((Double(counts[i]) / Double(total) * 100).rounded()) : 0
                Button { if !p.closed { svc.vote(p.id, idx: i, uid: session.uid); Haptics.tap() } } label: {
                    ZStack(alignment: .leading) {
                        GeometryReader { geo in
                            RoundedRectangle(cornerRadius: 10).fill(Theme.gold.opacity(mine == i ? 0.35 : 0.18))
                                .frame(width: max(0, geo.size.width * CGFloat(pct) / 100))
                        }
                        HStack {
                            Text((mine == i ? "✓ " : "") + p.options[i])
                                .font(Theme.font(14, weight: mine == i ? .bold : .regular)).foregroundStyle(Theme.text)
                            Spacer()
                            Text("\(pct)%").font(Theme.font(13, weight: .bold)).foregroundStyle(Theme.muted)
                        }.padding(.horizontal, 12)
                    }
                    .frame(height: 42).background(Theme.bg).clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
            HStack {
                Text(total > 0 ? "\(total) " + lang.t2("صوت", "votes") : lang.t2("لا أصوات بعد", "No votes yet"))
                    .font(Theme.font(11)).foregroundStyle(Theme.muted)
                Spacer()
                if canManage {
                    Button(p.closed ? lang.t2("إعادة فتح", "Reopen") : lang.t2("إغلاق", "Close")) {
                        svc.toggleClose(p.id, closed: p.closed); Haptics.tap()
                    }.font(Theme.font(12, weight: .bold)).foregroundStyle(Theme.navy)
                }
            }
        }
    }

    private func tf(_ ph: String, _ text: Binding<String>) -> some View {
        TextField(ph, text: text)
            .font(Theme.font(15)).padding(12).background(Theme.bg)
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
