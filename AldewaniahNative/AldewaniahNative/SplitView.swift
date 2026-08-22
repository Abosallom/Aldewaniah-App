//  SplitView.swift
//  Native "قطّة" expense splitter — Firestore `splits`. Enhanced: pick the members
//  in the split and choose how to divide (equally or a custom amount each). Each
//  member marks their share paid.
//  New docs: { title, total, byUid, byName, at, parts:[{uid,name,amount,paid}] }
//  Legacy docs (from the web): { title, total, count, paid:[{name,uid}] } still show.

import SwiftUI
import Combine
import FirebaseFirestore

fileprivate struct SplitPart: Identifiable {
    var id: String { uid }
    var uid: String
    var name: String
    var amount: Double
    var paid: Bool
}

fileprivate struct Split: Identifiable {
    let id: String
    var title: String
    var total: Double
    var byUid: String
    var byName: String
    var parts: [SplitPart]
    // legacy fallback
    var legacyCount: Int
    var legacyPaid: Int

    var usesParts: Bool { !parts.isEmpty }
    var paidCount: Int { usesParts ? parts.filter(\.paid).count : legacyPaid }
    var peopleCount: Int { usesParts ? parts.count : legacyCount }
    var perPerson: Double { usesParts ? (parts.first?.amount ?? 0) : (legacyCount > 0 ? total / Double(legacyCount) : 0) }
    var remaining: Double {
        usesParts ? parts.filter { !$0.paid }.reduce(0) { $0 + $1.amount }
                  : Double(max(0, legacyCount - legacyPaid)) * perPerson
    }
}

@MainActor
fileprivate final class SplitService: ObservableObject {
    @Published var items: [Split] = []
    @Published var loaded = false
    @Published var directory: [DirMember] = []
    private let db = Firestore.firestore()
    private var listener: ListenerRegistration?

    func start() {
        guard listener == nil else { return }
        listener = db.collection("splits").order(by: "at", descending: true).limit(to: 50)
            .addSnapshotListener { [weak self] snap, _ in
                guard let self else { return }
                var out: [Split] = []
                for d in snap?.documents ?? [] {
                    let m = d.data()
                    let partsRaw = m["parts"] as? [[String: Any]] ?? []
                    let parts = partsRaw.map { p in
                        SplitPart(uid: p["uid"] as? String ?? "", name: p["name"] as? String ?? "—",
                                  amount: p["amount"] as? Double ?? 0, paid: p["paid"] as? Bool ?? false)
                    }
                    let paidRaw = m["paid"] as? [[String: Any]] ?? []
                    out.append(Split(
                        id: d.documentID,
                        title: m["title"] as? String ?? "—",
                        total: m["total"] as? Double ?? 0,
                        byUid: m["byUid"] as? String ?? "",
                        byName: m["byName"] as? String ?? "—",
                        parts: parts,
                        legacyCount: m["count"] as? Int ?? 0,
                        legacyPaid: paidRaw.count))
                }
                self.items = out; self.loaded = true
            }
    }
    func stop() { listener?.remove(); listener = nil }

    func loadDirectory() {
        db.collection("directory").getDocuments { [weak self] snap, _ in
            var rows: [DirMember] = []
            for d in snap?.documents ?? [] {
                rows.append(DirMember(id: d.documentID, name: d.data()["name"] as? String ?? "—",
                                      photo: nil, saying: nil, hobbies: nil, bio: nil))
            }
            rows.sort { $0.name < $1.name }
            Task { @MainActor in self?.directory = rows }
        }
    }

    /// Create a split with explicit member parts.
    func create(title: String, total: Double, parts: [(uid: String, name: String, amount: Double)],
                uid: String, name: String) {
        let partDicts = parts.map { ["uid": $0.uid, "name": $0.name, "amount": $0.amount, "paid": false] as [String: Any] }
        db.collection("splits").addDocument(data: [
            "title": title, "total": total, "parts": partDicts,
            "byUid": uid, "byName": name, "at": FieldValue.serverTimestamp()])
    }

    func togglePaid(_ id: String, uid: String) {
        let ref = db.collection("splits").document(id)
        db.runTransaction({ tx, _ in
            guard let snap = try? tx.getDocument(ref), var parts = snap.data()?["parts"] as? [[String: Any]] else { return nil }
            for i in parts.indices where (parts[i]["uid"] as? String) == uid {
                parts[i]["paid"] = !((parts[i]["paid"] as? Bool) ?? false)
            }
            tx.updateData(["parts": parts], forDocument: ref)
            return nil
        }, completion: { _, _ in })
    }

    func delete(_ id: String) { db.collection("splits").document(id).delete() }
}

struct SplitView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang
    @StateObject private var svc = SplitService()
    @State private var showNew = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Button {
                    svc.loadDirectory(); showNew = true
                } label: {
                    HStack { Image(systemName: "plus.circle.fill"); Text(lang.t2("قطّة جديدة", "New split")) }
                        .font(Theme.font(15, weight: .bold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 13)
                        .background(Theme.navy).clipShape(RoundedRectangle(cornerRadius: 14))
                }

                if svc.loaded && svc.items.isEmpty {
                    Text(lang.t2("لا توجد قطّات — أنشئ واحدة", "No splits yet — create one"))
                        .font(Theme.font(14)).foregroundStyle(Theme.muted).padding(.top, 20)
                }
                ForEach(svc.items) { s in card(s) }
            }
            .padding(16)
        }
        .background(Theme.bg)
        .navigationTitle(lang.t2("قطّة", "Split"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { svc.start() }
        .onDisappear { svc.stop() }
        .sheet(isPresented: $showNew) {
            NewSplitSheet(svc: svc, lang: lang, myUid: session.uid, myName: session.myName)
        }
    }

    private func card(_ s: Split) -> some View {
        let canDelete = session.isAdmin || s.byUid == session.uid
        return Card {
            HStack {
                Text(s.title).font(Theme.font(17, weight: .bold)).foregroundStyle(Theme.navy)
                Spacer()
                if canDelete {
                    Button { svc.delete(s.id); Haptics.warning() } label: {
                        Image(systemName: "trash").foregroundStyle(Theme.maroon)
                    }
                }
            }
            HStack {
                stat(money(s.total), lang.t2("الكلي", "Total"))
                stat("\(s.paidCount)/\(s.peopleCount)", lang.t2("دفعوا", "paid"))
                stat(money(s.remaining), lang.t2("المتبقّي", "Left"))
            }
            if s.usesParts {
                VStack(spacing: 6) {
                    ForEach(s.parts) { p in
                        HStack {
                            Image(systemName: p.paid ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(p.paid ? Color.green : Theme.muted)
                            Text(p.name + (p.uid == session.uid ? " (\(lang.t2("أنت", "You")))" : ""))
                                .font(Theme.font(14, weight: p.uid == session.uid ? .bold : .regular))
                                .foregroundStyle(Theme.text)
                            Spacer()
                            Text(money(p.amount)).font(Theme.font(13, weight: .bold)).foregroundStyle(Theme.navy)
                            if p.uid == session.uid || session.isAdmin {
                                Button(p.paid ? lang.t2("تراجع", "Undo") : lang.t2("دفعت", "Paid")) {
                                    svc.togglePaid(s.id, uid: p.uid); Haptics.tap()
                                }
                                .font(Theme.font(11, weight: .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(p.paid ? Theme.muted : Theme.gold).clipShape(Capsule())
                            }
                        }
                    }
                }
            } else {
                Text(lang.t2("نصيب الفرد", "Per person") + ": \(money(s.perPerson))")
                    .font(Theme.font(13)).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(lang.t2("أنشأها", "by") + " \(s.byName)").font(Theme.font(11)).foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func stat(_ v: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.navy)
            Text(label).font(Theme.font(10)).foregroundStyle(Theme.muted)
        }.frame(maxWidth: .infinity)
    }

    private func money(_ n: Double) -> String {
        let r = (n * 100).rounded() / 100
        let s = r == r.rounded() ? String(Int(r)) : String(format: "%.2f", r)
        return s + " " + lang.t2("ريال", "SAR")
    }
}

// MARK: - New split sheet (pick members + method)

private struct NewSplitSheet: View {
    @ObservedObject var svc: SplitService
    let lang: Lang
    let myUid: String
    let myName: String
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var total = ""
    @State private var selected: Set<String> = []
    @State private var equal = true
    @State private var custom: [String: String] = [:]   // uid -> amount text

    private var totalValue: Double { Double(total) ?? 0 }
    private var chosen: [DirMember] { svc.directory.filter { selected.contains($0.id) } }

    var body: some View {
        NavigationStack {
            Form {
                Section(lang.t2("التفاصيل", "Details")) {
                    TextField(lang.t2("الوصف (مثال: عشاء الخميس)", "Description (e.g. Thursday dinner)"), text: $title)
                    TextField(lang.t2("المبلغ الكلي", "Total amount"), text: $total).keyboardType(.decimalPad)
                }
                Section(lang.t2("المشاركون", "Who's in")) {
                    ForEach(svc.directory) { m in
                        Button {
                            if selected.contains(m.id) { selected.remove(m.id) } else { selected.insert(m.id) }
                        } label: {
                            HStack {
                                Image(systemName: selected.contains(m.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected.contains(m.id) ? Theme.gold : Theme.muted)
                                Text(m.name + (m.id == myUid ? " (\(lang.t2("أنت", "You")))" : "")).foregroundStyle(Theme.text)
                                Spacer()
                                if !equal && selected.contains(m.id) {
                                    TextField("0", text: Binding(
                                        get: { custom[m.id] ?? "" }, set: { custom[m.id] = $0 }))
                                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 70)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                Section {
                    Picker(lang.t2("طريقة التقسيم", "Split method"), selection: $equal) {
                        Text(lang.t2("بالتساوي", "Equally")).tag(true)
                        Text(lang.t2("مبلغ لكل شخص", "Custom each")).tag(false)
                    }.pickerStyle(.segmented)
                    if equal && !selected.isEmpty && totalValue > 0 {
                        Text(lang.t2("نصيب الفرد", "Per person") + ": " +
                             String(format: "%.2f", totalValue / Double(selected.count)))
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
            .navigationTitle(lang.t2("قطّة جديدة", "New split"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(lang.t2("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(lang.t2("إنشاء", "Create")) { createSplit() }.disabled(!canCreate)
                }
            }
        }
    }

    private var canCreate: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty && totalValue > 0 && !selected.isEmpty
    }

    private func createSplit() {
        let members = chosen
        let parts: [(uid: String, name: String, amount: Double)]
        if equal {
            let share = totalValue / Double(members.count)
            parts = members.map { (uid: $0.id, name: $0.name, amount: (share * 100).rounded() / 100) }
        } else {
            parts = members.map { (uid: $0.id, name: $0.name, amount: Double(custom[$0.id] ?? "") ?? 0) }
        }
        let computedTotal = equal ? totalValue : parts.reduce(0) { $0 + $1.amount }
        svc.create(title: title.trimmingCharacters(in: .whitespaces), total: computedTotal,
                   parts: parts, uid: myUid, name: myName)
        Haptics.success(); dismiss()
    }
}
