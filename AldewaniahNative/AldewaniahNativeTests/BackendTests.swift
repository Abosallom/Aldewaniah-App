//  BackendTests.swift
//  Runs the app's data layer for real.
//  Home server: start `node server/test/native-host.js`, then run the tests with
//  TEST_RUNNER_HOME_SERVER=<base> and TEST_RUNNER_HOME_TOKEN=<Sara's token>.
//  Without them, the Google side is tested instead (Firestore kept offline).

import Foundation
import Testing
import FirebaseFirestore
@testable import AldewaniahNative

private let onHome = ProcessInfo.processInfo.environment["HOME_SERVER"] != nil
private typealias DB = AldewaniahNative.Firestore
private typealias Value = AldewaniahNative.FieldValue
private typealias Time = AldewaniahNative.Timestamp

/// Waits until `check` is true (or 8 seconds pass).
@MainActor private func eventually(_ check: () -> Bool) async -> Bool {
    for _ in 0..<160 { if check() { return true }; try? await Task.sleep(for: .milliseconds(50)) }
    return check()
}

@MainActor @Suite(.serialized, .enabled(if: onHome))
struct HomeServerTests {
    let db = DB.firestore()
    let id = UUID().uuidString

    @Test func valuesSurviveTheTrip() async throws {
        let ref = db.collection("polls").document(id)
        let date = Date(timeIntervalSince1970: 1_798_600_000.123)
        try await ref.setData(["byUid": "S", "q": "سؤال 🌙", "options": ["أ", "ب"], "votes": [:], "closed": false, "n": 1,
                               "price": 12.5, "none": Double?.none as Any, "when": Time(date: date), "at": Value.serverTimestamp()])
        try await ref.setData(["votes": ["S": 1], "n": Value.increment(Int64(2)), "options": Value.arrayUnion(["ج"])], merge: true)
        try await ref.updateData(["closed": true, "price": Value.delete()])
        let d = try #require(try await ref.getDocument().data())
        #expect(d["q"] as? String == "سؤال 🌙")
        #expect(d["options"] as? [String] == ["أ", "ب", "ج"])
        #expect(d["votes"] as? [String: Int] == ["S": 1])
        #expect(d["closed"] as? Bool == true)
        #expect(d["n"] as? Int == 3)
        #expect(d["price"] == nil)
        #expect(abs(try #require(d["when"] as? Time).dateValue().timeIntervalSince(date)) < 0.002)
        #expect(abs(try #require(d["at"] as? Time).dateValue().timeIntervalSinceNow) < 60)
        try await ref.delete()
        #expect(try await ref.getDocument().exists == false)
    }

    @Test func chatIsLiveAndSurvivesALostConnection() async throws {
        var texts: [String] = []
        let live = db.collection("messages").order(by: "at", descending: true).limit(to: 150).addSnapshotListener { snap, _ in
            texts = (snap?.documents ?? []).map { $0.data()["text"] as? String ?? "" }
        }
        #expect(await eventually { texts.contains("مساء الخير يا جماعة") })
        try await db.collection("messages").addDocument(data: ["text": id, "uid": "S", "name": "سارة", "at": Value.serverTimestamp()])
        #expect(await eventually { texts.first == id })
        try await db.collection("messages").addDocument(data: ["text": "DROP", "uid": "S", "name": "سارة", "at": Value.serverTimestamp()])
        try await Task.sleep(for: .milliseconds(400))
        try await db.collection("messages").addDocument(data: ["text": "after " + id, "uid": "S", "name": "سارة", "at": Value.serverTimestamp()])
        #expect(await eventually { texts.first == "after " + id })
        live.remove()
        let seen = texts
        try await db.collection("messages").addDocument(data: ["text": "unseen", "uid": "S", "name": "سارة", "at": Value.serverTimestamp()])
        try await Task.sleep(for: .milliseconds(500))
        #expect(texts == seen)
        // Opening the chat again shows the remembered messages at once.
        var first: Bool?
        let again = db.collection("messages").order(by: "at", descending: true).limit(to: 150).addSnapshotListener { snap, _ in
            if first == nil { first = snap?.documents.isEmpty == false }
        }
        await Task.yield(); await Task.yield()
        #expect(await eventually { first == true })
        again.remove()
    }

    @Test func aNewPrivateChatWorksInOneGo() async throws {
        // Same calls, same order, no waiting in between — as DMService does.
        let thread = db.collection("dms").document("O_S")
        func open() { thread.setData(["members": ["O", "S"], "names": ["S": "سارة", "O": "عمر"]], merge: true) }
        func send() {
            thread.collection("msgs").addDocument(data: ["text": id, "uid": "S", "name": "سارة", "at": Value.serverTimestamp()])
            thread.setData(["last": ["text": id, "uid": "S", "at": Value.serverTimestamp()], "unread": ["O": Value.increment(Int64(1))]], merge: true)
        }
        open()
        var texts: [String] = [], failed = false
        let live = thread.collection("msgs").order(by: "at", descending: true).limit(to: 100).addSnapshotListener { snap, error in
            texts = (snap?.documents ?? []).map { $0.data()["text"] as? String ?? "" }
            if error != nil { failed = true }
        }
        send()
        #expect(await eventually { texts.first == id })
        #expect(!failed)
        let mine = try await db.collection("dms").whereField("members", arrayContains: "S").getDocuments()
        let unread = mine.documents.first { $0.documentID == "O_S" }?.data()["unread"] as? [String: Int]
        #expect((unread?["O"] ?? 0) >= 1)
        live.remove()
    }

    @Test func theServerSaysNo() async throws {
        await #expect(throws: BackendError.self) { try await db.collection("giftcodes").getDocuments() }
        await #expect(throws: BackendError.self) {
            try await db.collection("messages").addDocument(data: ["text": "x", "uid": "O", "name": "عمر", "at": Value.serverTimestamp()])
        }
        var refused = false
        let live = db.collection("members").addSnapshotListener { _, error in if error != nil { refused = true } }
        #expect(await eventually { refused })
        live.remove()
    }

    @Test func tickingPaidTwiceAtOnceLosesNothing() async throws {
        let ref = db.collection("splits").document(id)
        try await ref.setData(["byUid": "S", "title": "قهوة", "total": 20, "at": Value.serverTimestamp(),
                               "parts": [["uid": "S", "amount": 10, "paid": false], ["uid": "O", "amount": 10, "paid": false]]])
        for who in ["S", "O"] {
            ref.change { d in
                guard var parts = d["parts"] as? [[String: Any]] else { return nil }
                for i in parts.indices where parts[i]["uid"] as? String == who { parts[i]["paid"] = true }
                return ["parts": parts]
            }
        }
        let parts = try await ref.getDocument().data()?["parts"] as? [[String: Any]]
        #expect(parts?.map { $0["paid"] as? Bool } == [true, true])
    }

    @Test func photosGoUpAndComeBack() async throws {
        let bytes = Data([0xFF, 0xD8, 0xFF, 0xE0] + (0..<5000).map { UInt8($0 % 251) })
        let up = await Backend.call(.media, "/upload?dir=chat", file: bytes, headers: ["X-File-Type": "image/jpeg", "X-File-Name": "chat.jpg"])
        let key = try #require(up?["key"] as? String)
        let signed = await Backend.call(.media, "/sign", json: ["keys": [key]])?["urls"] as? [String: String]
        let url = try #require(signed?[key].flatMap(URL.init(string:)))
        #expect(try await URLSession.shared.data(from: url).0 == bytes)
        #expect(await Backend.call(.media, "/list", method: "GET")?["items"] is [[String: Any]])
        #expect(await Backend.call(.media, "/delete", json: ["key": key]) == nil)      // members can't delete
    }
}

@MainActor @Suite(.serialized, .enabled(if: !onHome))
struct GoogleTests {
    @Test func stillWorksWithFirestoreBeforeTheMove() async throws {
        #expect(await Backend.usesHomeServer() == false)       // asks the real app.aldewaniah.com
        let google = FirebaseFirestore.Firestore.firestore()
        try await google.disableNetwork()                       // nothing below leaves this simulator
        let ref = DB.firestore().collection("polls").document("local-test")
        let date = Date(timeIntervalSince1970: 1_798_600_000)
        func save() {
            ref.setData(["byUid": "S", "q": "سؤال", "options": ["أ"], "n": 1, "gone": 1, "none": Double?.none as Any,
                         "when": Time(date: date), "parts": [["uid": "S", "at": Time(date: date)]], "at": Value.serverTimestamp()])
            ref.setData(["votes": ["S": 1], "n": Value.increment(Int64(2)), "options": Value.arrayUnion(["ب"])], merge: true)
            ref.updateData(["gone": Value.delete()])
        }
        save()
        var d: [String: Any]?, cached = false
        let live = ref.addSnapshotListener { snap, _ in d = snap?.data(); cached = snap?.isFromCache == true }
        #expect(await eventually { d?["n"] as? Int == 3 })
        #expect(cached)
        #expect(d?["options"] as? [String] == ["أ", "ب"])
        #expect(d?["votes"] as? [String: Int] == ["S": 1])
        #expect(d?["gone"] == nil)
        #expect((d?["when"] as? Time)?.dateValue() == date)
        #expect(((d?["parts"] as? [[String: Any]])?.first?["at"] as? Time)?.dateValue() == date)
        live.remove()
        var ids: [String] = []
        let list = DB.firestore().collection("polls").whereField("byUid", isEqualTo: "S").order(by: "q").limit(to: 5)
            .addSnapshotListener { snap, _ in ids = (snap?.documents ?? []).map(\.documentID) }
        #expect(await eventually { ids == ["local-test"] })
        list.remove()
        try await google.terminate()
        try await google.clearPersistence()                     // forget the made-up writes for good
    }
}
