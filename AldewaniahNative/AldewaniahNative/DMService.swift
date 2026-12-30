//  DMService.swift
//  Native 1:1 private messages — same Firestore model as the web `DM` module.
//  dms/{tid} = { members:[a,b], names:{uid:name}, admins:{uid:true},
//               last:{text,at,uid}, unread:{uid:n} }   (tid = sorted "uidA_uidB")
//  dms/{tid}/msgs = { text|imageKey, uid, name, admin?, at }
//  directory/{uid} = { name, photo? }  (member picker; no phone numbers)

import Foundation
import Combine
import FirebaseAuth
import FirebaseFirestore
import UIKit

struct DMThread: Identifiable {
    let id: String          // tid
    var otherUid: String
    var otherName: String
    var official: Bool      // the other side is an admin
    var lastText: String
    var lastMine: Bool
    var lastAt: Date?
    var unread: Int
}

struct DirEntry: Identifiable {
    var id: String          // uid
    var name: String
}

struct DMMessage: Identifiable {
    let id: String
    var text: String
    var uid: String
    var admin: Bool         // official (rules-verified) admin stamp
    var imageKey: String?
    var at: Date?
}

@MainActor
final class DMService: ObservableObject {
    @Published var threads: [DMThread] = []
    @Published var directory: [DirEntry] = []
    @Published var totalUnread = 0

    // active thread
    @Published var messages: [DMMessage] = []
    @Published var signed: [String: URL] = [:]
    @Published var otherName = "—"
    @Published var sending = false

    static let worker = "https://aldewaniah-media.mulhaqdb.workers.dev"
    private let db = Firestore.firestore()
    private var listList: ListenerRegistration?
    private var listThread: ListenerRegistration?

    static func tid(_ a: String, _ b: String) -> String { a < b ? "\(a)_\(b)" : "\(b)_\(a)" }

    // MARK: Thread list

    func startList(myUid: String) {
        guard listList == nil, !myUid.isEmpty else { return }
        listList = db.collection("dms").whereField("members", arrayContains: myUid)
            .addSnapshotListener { [weak self] snap, _ in
                guard let self else { return }
                var rows: [DMThread] = []
                var unread = 0
                let blocked = self.blocked
                for d in snap?.documents ?? [] {
                    let t = d.data()
                    let members = t["members"] as? [String] ?? []
                    let other = members.first { $0 != myUid } ?? ""
                    if blocked.contains(other) { continue }
                    let names = t["names"] as? [String: String] ?? [:]
                    let admins = t["admins"] as? [String: Bool] ?? [:]
                    let last = t["last"] as? [String: Any] ?? [:]
                    let un = (t["unread"] as? [String: Int])?[myUid] ?? 0
                    unread += un
                    rows.append(DMThread(
                        id: d.documentID,
                        otherUid: other,
                        otherName: names[other] ?? "—",
                        official: admins[other] == true,
                        lastText: last["text"] as? String ?? "",
                        lastMine: (last["uid"] as? String) == myUid,
                        lastAt: (last["at"] as? Timestamp)?.dateValue(),
                        unread: un))
                }
                rows.sort { ($0.lastAt ?? .distantPast) > ($1.lastAt ?? .distantPast) }
                self.threads = rows
                self.totalUnread = unread
            }
    }
    func stopList() { listList?.remove(); listList = nil }

    func loadDirectory(myUid: String) {
        db.collection("directory").getDocuments { [weak self] snap, _ in
            var rows: [DirEntry] = []
            for d in snap?.documents ?? [] where d.documentID != myUid {
                rows.append(DirEntry(id: d.documentID, name: d.data()["name"] as? String ?? "—"))
            }
            rows.sort { $0.name < $1.name }
            Task { @MainActor in self?.directory = rows }
        }
    }

    /// Create (or touch) a thread and return its id.
    func openThread(myUid: String, myName: String, isAdmin: Bool, other: DirEntry) -> String {
        let id = Self.tid(myUid, other.id)
        var patch: [String: Any] = [
            "members": [myUid, other.id].sorted(),
            "names": [myUid: myName, other.id: other.name]]
        if isAdmin { patch["admins"] = [myUid: true] }
        db.collection("dms").document(id).setData(patch, merge: true)
        return id
    }

    // MARK: One thread

    private var lastReadMsgId = ""

    func startThread(_ tid: String, myUid: String) {
        stopThread()
        markRead(tid, myUid: myUid)   // clear unread once on open
        listThread = db.collection("dms").document(tid).collection("msgs")
            .order(by: "at", descending: true).limit(to: 100)
            .addSnapshotListener { [weak self] snap, _ in
                guard let self else { return }
                var out: [DMMessage] = []
                for d in snap?.documents ?? [] {
                    let m = d.data()
                    out.append(DMMessage(
                        id: d.documentID,
                        text: m["text"] as? String ?? "",
                        uid: m["uid"] as? String ?? "",
                        admin: m["admin"] as? Bool == true,
                        imageKey: m["imageKey"] as? String,
                        at: (m["at"] as? Timestamp)?.dateValue()))
                }
                out.reverse()
                self.messages = out
                // Only write markRead when a genuinely new inbound message arrives.
                if let last = out.last, last.id != self.lastReadMsgId, last.uid != myUid {
                    self.lastReadMsgId = last.id
                    self.markRead(tid, myUid: myUid)
                }
                Task { await self.sign(out.compactMap { $0.imageKey }) }
            }
    }
    func stopThread() { listThread?.remove(); listThread = nil; messages = []; signed = [:]; lastReadMsgId = "" }

    func markRead(_ tid: String, myUid: String) {
        db.collection("dms").document(tid).setData(["unread": [myUid: 0]], merge: true)
    }

    // MARK: Moderation (App Store UGC requirement)

    private var blocked: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "aldewaniah.blocked") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "aldewaniah.blocked") }
    }

    func report(tid: String, otherName: String, byName: String, byPhone: String) {
        db.collection("reports").addDocument(data: [
            "kind": "dm", "targetId": tid, "targetName": otherName, "reason": "",
            "by": byName, "phone": byPhone, "at": FieldValue.serverTimestamp()])
    }

    func block(_ uid: String) {
        guard !uid.isEmpty else { return }
        var b = blocked; b.insert(uid); blocked = b
        threads.removeAll { $0.otherUid == uid }
    }

    func sendText(_ tid: String, text: String, myUid: String, myName: String, other: String, asAdmin: Bool) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        send(tid, payload: ["text": t], preview: t, myUid: myUid, myName: myName, other: other, asAdmin: asAdmin)
    }

    func sendPhoto(_ tid: String, image: UIImage, myUid: String, myName: String, other: String, asAdmin: Bool) {
        sending = true
        Task {
            defer { sending = false }
            guard let jpeg = await downscaleJPEG(image), let key = await uploadBlob(jpeg) else { return }
            send(tid, payload: ["imageKey": key], preview: "📷", myUid: myUid, myName: myName, other: other, asAdmin: asAdmin)
        }
    }

    private func send(_ tid: String, payload: [String: Any], preview: String,
                      myUid: String, myName: String, other: String, asAdmin: Bool) {
        var msg: [String: Any] = ["text": "", "uid": myUid, "name": myName,
                                  "at": FieldValue.serverTimestamp()]
        payload.forEach { msg[$0.key] = $0.value }
        if asAdmin { msg["admin"] = true }
        let ref = db.collection("dms").document(tid)
        let text = msg["text"] as? String ?? ""
        ref.collection("msgs").addDocument(data: msg) { err in
            if err == nil {
                PushService.shared.notifyDirect(to: other, from: myName, preview: text.isEmpty ? "📷 صورة" : text)
            }
        }
        var meta: [String: Any] = [
            "members": [myUid, other].sorted(),
            "names": [myUid: myName],
            "last": ["text": preview, "at": FieldValue.serverTimestamp(), "uid": myUid],
            "unread": [other: FieldValue.increment(Int64(1))]]
        if asAdmin { meta["admins"] = [myUid: true] }
        ref.setData(meta, merge: true)
    }

    // MARK: Media signing / upload (shared Worker)

    private func token() async -> String? {
        await withCheckedContinuation { c in
            guard let u = Auth.auth().currentUser else { return c.resume(returning: nil) }
            u.getIDToken { t, _ in c.resume(returning: t) }
        }
    }

    private func sign(_ keys: [String]) async {
        let need = keys.filter { signed[$0] == nil }
        guard !need.isEmpty, let tk = await token(),
              let url = URL(string: "\(Self.worker)/sign") else { return }
        var req = URLRequest(url: url); req.httpMethod = "POST"
        req.setValue("Bearer \(tk)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["keys": Array(Set(need))])
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let urls = j["urls"] as? [String: String] else { return }
        for (k, v) in urls { if let u = URL(string: v) { signed[k] = u } }
    }

    private func uploadBlob(_ data: Data) async -> String? {
        guard let tk = await token(), let url = URL(string: "\(Self.worker)/upload?dir=chat") else { return nil }
        var req = URLRequest(url: url); req.httpMethod = "POST"
        req.setValue("Bearer \(tk)", forHTTPHeaderField: "Authorization")
        req.setValue("image/jpeg", forHTTPHeaderField: "X-File-Type")
        req.setValue("dm.jpg", forHTTPHeaderField: "X-File-Name")
        guard let (rd, resp) = try? await URLSession.shared.upload(for: req, from: data),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = try? JSONSerialization.jsonObject(with: rd) as? [String: Any],
              let key = j["key"] as? String else { return nil }
        return key
    }

}
