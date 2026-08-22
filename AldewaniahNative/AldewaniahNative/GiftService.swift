//  GiftService.swift
//  Native gift-codes admin — same Firestore model as js/modules/admin.js.
//  giftcodes/{id} = { code, status:'available'|'assigned', at, toName?, toPhone?, toUid? }
//  giftcodes/_template = { text }   (the message members receive above their code)
//  Distribute sends each approved member without a code ONE official admin DM
//  (dms/{tid} + msgs, admin:true), looking up their uid via uidmap/{phone}.

import Foundation
import Combine
import FirebaseFirestore

struct GiftCode: Identifiable {
    let id: String
    var code: String
    var status: String
    var toName: String?
    var toPhone: String?
    var toUid: String?
    var at: Date?
    var available: Bool { status == "available" }
}

@MainActor
final class GiftService: ObservableObject {
    @Published var codes: [GiftCode] = []
    @Published var template = GiftService.defaultMsg
    @Published var loading = true
    @Published var working = false
    @Published var status: String?

    static let reviewerPhone = "+966555555555"
    static let defaultMsg =
        "اشتراك طِرا لمدة شهر مقدمة من تطبيق طِرا بقيادة إبراهيم الحامد\n" +
        "A month subscription for Tira App, powered by Ebrahim Alhamed"

    private let db = Firestore.firestore()

    var available: [GiftCode] { codes.filter { $0.available } }
    var assigned: [GiftCode] { codes.filter { !$0.available } }

    private func giftText(_ code: String) -> String {
        template + "\n\n🎁 كود الاشتراك / Your code:\n" + code
    }

    func load() {
        loading = true
        db.collection("giftcodes").getDocuments { [weak self] snap, _ in
            guard let self else { return }
            Task { @MainActor in
                self.loading = false
                var rows: [GiftCode] = []
                for d in snap?.documents ?? [] {
                    if d.documentID == "_template" {
                        self.template = (d.data()["text"] as? String) ?? Self.defaultMsg; continue
                    }
                    let m = d.data()
                    rows.append(GiftCode(
                        id: d.documentID,
                        code: m["code"] as? String ?? "",
                        status: m["status"] as? String ?? "available",
                        toName: m["toName"] as? String,
                        toPhone: m["toPhone"] as? String,
                        toUid: m["toUid"] as? String,
                        at: (m["at"] as? Timestamp)?.dateValue()))
                }
                rows.sort { ($0.at ?? .distantPast) < ($1.at ?? .distantPast) }
                self.codes = rows
            }
        }
    }

    func saveTemplate(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        template = t.isEmpty ? Self.defaultMsg : t
        db.collection("giftcodes").document("_template").setData(
            ["text": template, "updatedAt": FieldValue.serverTimestamp()], merge: true)
        status = "✓"
    }

    func importCodes(_ raw: String) {
        let existing = Set(codes.map { $0.code })
        let parsed = raw.split(whereSeparator: { " ,;\n\t".contains($0) })
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { $0.count >= 6 }
        var added = 0
        for c in parsed where !existing.contains(c) {
            db.collection("giftcodes").addDocument(data: [
                "code": c, "status": "available", "at": FieldValue.serverTimestamp()])
            added += 1
        }
        status = added > 0 ? "أُضيف \(added)" : "—"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.load() }
    }

    func delete(_ id: String) {
        db.collection("giftcodes").document(id).delete { [weak self] _ in
            Task { @MainActor in self?.load() }
        }
    }

    /// Send an official admin DM (same shape as DM module) with the code.
    private func sendGiftDM(me: String, myName: String, toUid: String, toName: String, code: String) async {
        let tid = me < toUid ? "\(me)_\(toUid)" : "\(toUid)_\(me)"
        let text = giftText(code)
        let ref = db.collection("dms").document(tid)
        try? await ref.setData([
            "members": [me, toUid].sorted(),
            "names": [me: myName, toUid: toName],
            "admins": [me: true],
            "last": ["text": text.components(separatedBy: "\n").first ?? "🎁",
                     "at": FieldValue.serverTimestamp(), "uid": me],
            "unread": [toUid: FieldValue.increment(Int64(1))]], merge: true)
        _ = try? await ref.collection("msgs").addDocument(data: [
            "text": text, "uid": me, "name": myName, "admin": true,
            "at": FieldValue.serverTimestamp()])
    }

    private func uidForPhone(_ phone: String) async -> String? {
        let doc = try? await db.collection("uidmap").document(phone).getDocument()
        return doc?.data()?["uid"] as? String
    }

    /// Give each approved member (without a code yet) one available code by DM.
    func distribute(myUid: String, myName: String) {
        working = true; status = "جارٍ الإرسال…"
        Task {
            defer { working = false }
            guard let ms = try? await db.collection("members").getDocuments() else { status = "خطأ"; return }
            let given = Set(codes.compactMap { $0.toPhone })
            var targets: [(phone: String, name: String)] = []
            for d in ms.documents {
                let m = d.data()
                let ok = (m["status"] as? String == "approved") || (m["approved"] as? Bool == true)
                let phone = d.documentID
                guard ok, phone != Self.reviewerPhone, !given.contains(phone) else { continue }
                targets.append((phone, m["name"] as? String ?? ""))
            }
            var pool = available
            guard !pool.isEmpty else { status = "لا توجد أكواد متاحة"; return }
            var sent = 0
            for t in targets {
                guard sent < pool.count else { break }
                guard let uid = await uidForPhone(t.phone) else { continue }  // no account yet — skip
                let code = pool[sent]
                await sendGiftDM(me: myUid, myName: myName, toUid: uid, toName: t.name, code: code.code)
                try? await db.collection("giftcodes").document(code.id).updateData([
                    "status": "assigned", "toName": t.name, "toPhone": t.phone, "toUid": uid,
                    "sentDM": true, "assignedAt": FieldValue.serverTimestamp()])
                sent += 1
                status = "تم الإرسال \(sent)/\(targets.count)"
            }
            status = "✅ أُرسلت \(sent) كود"
            load()
        }
    }

    /// Return an assigned code to the pool (and remove its gift messages).
    func withdraw(_ code: GiftCode, myUid: String) {
        working = true
        Task {
            defer { working = false }
            if let toUid = code.toUid {
                let tid = myUid < toUid ? "\(myUid)_\(toUid)" : "\(toUid)_\(myUid)"
                if let snap = try? await db.collection("dms").document(tid).collection("msgs")
                    .order(by: "at", descending: true).limit(to: 80).getDocuments() {
                    for d in snap.documents {
                        let t = d.data()["text"] as? String ?? ""
                        if t.contains(code.code) || t.contains("Tira") || t.contains("طِرا") {
                            try? await d.reference.delete()
                        }
                    }
                }
            }
            try? await db.collection("giftcodes").document(code.id).updateData([
                "status": "available",
                "toName": FieldValue.delete(), "toPhone": FieldValue.delete(),
                "toUid": FieldValue.delete(), "sentDM": FieldValue.delete(),
                "assignedAt": FieldValue.delete()])
            load()
        }
    }
}
