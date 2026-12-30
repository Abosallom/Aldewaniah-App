//  Backend.swift
//  One door to the data, so the same app works before and after the move from
//  Google to the home server (server/ in this repo):
//  - At launch we ask app.aldewaniah.com/health who answers. The home server says
//    so → everything goes there. GitHub Pages answers 404 → Firestore + Workers.
//  - The types below keep Firestore's names and calls (Firestore.firestore(),
//    collection, document, setData…), so the screens don't know the difference.
//    This is the only file that imports FirebaseFirestore.
//  - Login (FirebaseAuth) and push delivery stay with Firebase either way.
//  The wire format matches js/backend.js.

import Foundation
import CryptoKit
import FirebaseAuth
import FirebaseFirestore
import UIKit

struct BackendError: Error { let code: String }

// MARK: - Which backend?

enum Backend {
    enum Service: String {
        case media = "https://aldewaniah-media.mulhaqdb.workers.dev"
        case ai = "https://aldewaniah-ai.mulhaqdb.workers.dev"
    }

    private static let address = URL(string: "https://app.aldewaniah.com")!
    private static let movedKey = "aldewaniah.homeServer"
    private static var decided = false, asking = false
    private static var server: HomeServer?
    private static var waiting: [(HomeServer?) -> Void] = []

    /// Runs `job` with the home server, or nil while Google is still the backend.
    /// Jobs asked for before the answer is known run afterwards, in order.
    fileprivate static func run(_ job: @escaping (HomeServer?) -> Void) {
        if decided { return job(server) }
        waiting.append(job)
        guard !asking else { return }
        asking = true
        Task {
            server = await locate().map(HomeServer.init)
            decided = true
            let jobs = waiting
            waiting = []
            jobs.forEach { $0(server) }
        }
    }

    fileprivate static func home() async -> HomeServer? {
        await withCheckedContinuation { c in run { c.resume(returning: $0) } }
    }

    #if DEBUG
    /// Development only: act as this member on a local test server (no SMS login).
    static let testUser: (uid: String, phone: String)? = {
        guard let part = ProcessInfo.processInfo.environment["HOME_TOKEN"]?.split(separator: ".").dropFirst().first else { return nil }
        var b64 = part.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        b64 += String(repeating: "=", count: (4 - b64.count % 4) % 4)
        guard let d = Data(base64Encoded: b64), let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let uid = j["sub"] as? String, let phone = j["phone_number"] as? String else { return nil }
        return (uid, phone)
    }()
    #endif
    fileprivate static var uid: String? {
        #if DEBUG
        if let testUser { return testUser.uid }
        #endif
        return Auth.auth().currentUser?.uid
    }

    static func usesHomeServer() async -> Bool { await home() != nil }

    private static func locate() async -> URL? {
        #if DEBUG
        if let test = ProcessInfo.processInfo.environment["HOME_SERVER"] { return URL(string: test) }
        #endif
        if UserDefaults.standard.bool(forKey: movedKey) {
            // Already moved: don't wait. If the move is ever undone, the next launch follows.
            Task { if await homeAnswers() == false { UserDefaults.standard.set(false, forKey: movedKey) } }
            return address
        }
        guard await homeAnswers() == true else { return nil }
        UserDefaults.standard.set(true, forKey: movedKey)
        return address
    }

    /// true = home server, false = the old website, nil = nobody reachable.
    private static func homeAnswers() async -> Bool? {
        var req = URLRequest(url: address.appending(path: "health"))
        req.timeoutInterval = 4
        req.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let status = (resp as? HTTPURLResponse)?.statusCode else { return nil }
        if status == 404 { return false }
        let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return j?["server"] as? String == "aldewaniah" ? true : nil
    }

    /// nil only when nobody is signed in; throws if the token can't be fetched.
    fileprivate static func token(_ user: User?) async throws -> String? {
        #if DEBUG
        if let test = ProcessInfo.processInfo.environment["HOME_TOKEN"] { return test }
        #endif
        guard let user else { return nil }
        return try await user.getIDToken()
    }

    /// Photos, voice notes and the assistant: same paths on the home server and the
    /// Workers. Returns the JSON answer, or nil if anything went wrong.
    static func call(_ service: Service, _ path: String, method: String = "POST", json: [String: Any]? = nil,
                     file: Data? = nil, headers: [String: String] = [:]) async -> [String: Any]? {
        let base = await home()?.base.absoluteString ?? service.rawValue
        guard let url = URL(string: base + path),
              let token = try? await token(Auth.auth().currentUser) else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 100                       // the assistant may need to wake up
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        headers.forEach { req.setValue($0.value, forHTTPHeaderField: $0.key) }
        if let json {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: json)
        }
        let answer = file == nil ? try? await URLSession.shared.data(for: req)
                                 : try? await URLSession.shared.upload(for: req, from: file!)
        guard let (data, resp) = answer, (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

// MARK: - Values

nonisolated struct Timestamp {
    private let date: Date
    init(date: Date) { self.date = date }
    func dateValue() -> Date { date }
}

nonisolated enum FieldValue {
    case now, gone, plus(Int64), union([Any]), without([Any])
    static func serverTimestamp() -> FieldValue { .now }
    static func delete() -> FieldValue { .gone }
    static func increment(_ n: Int64) -> FieldValue { .plus(n) }
    static func arrayUnion(_ v: [Any]) -> FieldValue { .union(v) }
    static func arrayRemove(_ v: [Any]) -> FieldValue { .without(v) }
}

/// Translates values for the home server (JSON) and for Google.
nonisolated private enum Convert {
    static func toHome(_ v: Any) -> Any {
        switch v {
        case let t as Timestamp: return ["$ts": (t.dateValue().timeIntervalSince1970 * 1000).rounded()]
        case let f as FieldValue:
            switch f {
            case .now: return ["$op": "now"]
            case .gone: return ["$op": "delete"]
            case .plus(let n): return ["$op": "inc", "n": n]
            case .union(let a): return ["$op": "union", "v": a.map(toHome)]
            case .without(let a): return ["$op": "remove", "v": a.map(toHome)]
            }
        case let d as [String: Any]: return d.mapValues(toHome)
        case let a as [Any]: return a.map(toHome)
        default: return v
        }
    }
    static func fromHome(_ v: Any) -> Any {
        switch v {
        case let d as [String: Any]:
            if let ms = d["$ts"] as? Double { return Timestamp(date: Date(timeIntervalSince1970: ms / 1000)) }
            return d.mapValues(fromHome)
        case let a as [Any]: return a.map(fromHome)
        default: return v
        }
    }
    static func toGoogle(_ v: Any) -> Any {
        switch v {
        case let t as Timestamp: return FirebaseFirestore.Timestamp(date: t.dateValue())
        case let f as FieldValue:
            switch f {
            case .now: return FirebaseFirestore.FieldValue.serverTimestamp()
            case .gone: return FirebaseFirestore.FieldValue.delete()
            case .plus(let n): return FirebaseFirestore.FieldValue.increment(n)
            case .union(let a): return FirebaseFirestore.FieldValue.arrayUnion(a.map(toGoogle))
            case .without(let a): return FirebaseFirestore.FieldValue.arrayRemove(a.map(toGoogle))
            }
        case let d as [String: Any]: return d.mapValues(toGoogle)
        case let a as [Any]: return a.map(toGoogle)
        default: return v
        }
    }
    static func fromGoogle(_ v: Any) -> Any {
        switch v {
        case let t as FirebaseFirestore.Timestamp: return Timestamp(date: t.dateValue())
        case let d as [String: Any]: return d.mapValues(fromGoogle)
        case let a as [Any]: return a.map(fromGoogle)
        default: return v
        }
    }
}

// MARK: - Documents, queries, snapshots

struct DocumentSnapshot {
    let documentID: String
    fileprivate let fields: [String: Any]?
    /// Remembered on this phone, not yet confirmed by the server.
    let isFromCache: Bool
    var exists: Bool { fields != nil }
    func data() -> [String: Any]? { fields }
}

struct QueryDocumentSnapshot {
    let reference: DocumentReference
    fileprivate let fields: [String: Any]
    var documentID: String { reference.documentID }
    func data() -> [String: Any] { fields }
}

struct QuerySnapshot { let documents: [QueryDocumentSnapshot] }

final class ListenerRegistration {
    private var removed = false
    private var cancel: (() -> Void)?
    fileprivate func begin(_ start: () -> (() -> Void)) { if !removed { cancel = start() } }
    func remove() { removed = true; cancel?(); cancel = nil }
}

struct DocumentReference {
    let path: String
    var documentID: String { String(path.split(separator: "/").last ?? "") }
    private var google: FirebaseFirestore.DocumentReference { FirebaseFirestore.Firestore.firestore().document(path) }

    func collection(_ name: String) -> Query { Query(path: "\(path)/\(name)") }

    func getDocument(_ done: @escaping (DocumentSnapshot?, Error?) -> Void) {
        Backend.run { home in
            if let home {
                home.read(["path": path]) { answer, error in done(answer.map { fromHome($0, cached: false) }, error) }
            } else {
                google.getDocument { snap, error in done(snap.map(fromGoogle), error) }
            }
        }
    }
    func addSnapshotListener(_ next: @escaping (DocumentSnapshot?, Error?) -> Void) -> ListenerRegistration {
        let reg = ListenerRegistration()
        Backend.run { home in
            reg.begin {
                if let home {
                    return home.listen(["path": path]) { answer, cached, error in next(answer.map { fromHome($0, cached: cached) }, error) }
                }
                let live = google.addSnapshotListener { snap, error in next(snap.map(fromGoogle), error) }
                return { live.remove() }
            }
        }
        return reg
    }
    private func fromHome(_ answer: [String: Any], cached: Bool) -> DocumentSnapshot {
        DocumentSnapshot(documentID: documentID, fields: (answer["data"] as? [String: Any]).map { $0.mapValues(Convert.fromHome) }, isFromCache: cached)
    }
    private func fromGoogle(_ s: FirebaseFirestore.DocumentSnapshot) -> DocumentSnapshot {
        DocumentSnapshot(documentID: s.documentID, fields: s.data()?.mapValues(Convert.fromGoogle), isFromCache: s.metadata.isFromCache)
    }

    func setData(_ data: [String: Any], merge: Bool = false, completion: ((Error?) -> Void)? = nil) {
        Backend.run { home in
            if let home { home.write(["op": "set", "path": path, "data": Convert.toHome(data), "merge": merge], completion) }
            else { google.setData(data.mapValues(Convert.toGoogle), merge: merge, completion: completion) }
        }
    }
    func updateData(_ data: [String: Any], completion: ((Error?) -> Void)? = nil) {
        Backend.run { home in
            if let home { home.write(["op": "update", "path": path, "data": Convert.toHome(data)], completion) }
            else { google.updateData(data.mapValues(Convert.toGoogle), completion: completion) }
        }
    }
    func delete(completion: ((Error?) -> Void)? = nil) {
        Backend.run { home in
            if let home { home.write(["op": "delete", "path": path], completion) }
            else { google.delete(completion: completion) }
        }
    }

    /// Read, change and save in one safe step, even if others are changing it too.
    /// Return nil from `edit` to leave the document alone.
    func change(_ edit: @escaping @Sendable ([String: Any]) -> [String: Any]?) {
        Backend.run { home in
            if let home { return home.change(path, edit) }
            let ref = google
            FirebaseFirestore.Firestore.firestore().runTransaction({ tx, _ in
                if let now = (try? tx.getDocument(ref))?.data()?.mapValues(Convert.fromGoogle), let new = edit(now) {
                    tx.updateData(new.mapValues(Convert.toGoogle), forDocument: ref)
                }
                return nil
            }, completion: { _, _ in })
        }
    }

    // async versions
    func getDocument() async throws -> DocumentSnapshot {
        try await withCheckedThrowingContinuation { c in getDocument { s, e in c.finish(s, e) } }
    }
    func setData(_ data: [String: Any], merge: Bool = false) async throws {
        try await withCheckedThrowingContinuation { c in setData(data, merge: merge) { c.finish((), $0) } }
    }
    func updateData(_ data: [String: Any]) async throws {
        try await withCheckedThrowingContinuation { c in updateData(data) { c.finish((), $0) } }
    }
    func delete() async throws {
        try await withCheckedThrowingContinuation { c in delete { c.finish((), $0) } }
    }
}

struct Query {
    let path: String
    private var filters: [(field: String, op: String, value: Any)] = []
    private var order: (field: String, descending: Bool)?
    private var max: Int?

    fileprivate init(path: String) { self.path = path }

    func document(_ id: String? = nil) -> DocumentReference {
        let abc = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
        return DocumentReference(path: "\(path)/\(id ?? String((0..<20).map { _ in abc.randomElement()! }))")
    }
    func whereField(_ field: String, isEqualTo value: Any) -> Query { with { $0.filters.append((field, "==", value)) } }
    func whereField(_ field: String, arrayContains value: Any) -> Query { with { $0.filters.append((field, "array-contains", value)) } }
    func order(by field: String, descending: Bool = false) -> Query { with { $0.order = (field, descending) } }
    func limit(to n: Int) -> Query { with { $0.max = n } }
    private func with(_ edit: (inout Query) -> Void) -> Query { var q = self; edit(&q); return q }

    private var home: [String: Any] {
        var q: [String: Any] = ["col": path, "where": filters.map { [$0.field, $0.op, Convert.toHome($0.value)] }]
        if let order { q["order"] = [order.field, order.descending ? "desc" : "asc"] }
        if let max { q["limit"] = max }
        return q
    }
    private var google: FirebaseFirestore.Query {
        var q: FirebaseFirestore.Query = FirebaseFirestore.Firestore.firestore().collection(path)
        for f in filters {
            q = f.op == "==" ? q.whereField(f.field, isEqualTo: Convert.toGoogle(f.value))
                             : q.whereField(f.field, arrayContains: Convert.toGoogle(f.value))
        }
        if let order { q = q.order(by: order.field, descending: order.descending) }
        if let max { q = q.limit(to: max) }
        return q
    }
    private func fromHome(_ answer: [String: Any]) -> QuerySnapshot {
        QuerySnapshot(documents: (answer["docs"] as? [[String: Any]] ?? []).map {
            QueryDocumentSnapshot(reference: document($0["id"] as? String ?? ""),
                                  fields: ($0["data"] as? [String: Any] ?? [:]).mapValues(Convert.fromHome))
        })
    }
    private func fromGoogle(_ s: FirebaseFirestore.QuerySnapshot) -> QuerySnapshot {
        QuerySnapshot(documents: s.documents.map {
            QueryDocumentSnapshot(reference: document($0.documentID), fields: $0.data().mapValues(Convert.fromGoogle))
        })
    }

    func getDocuments(_ done: @escaping (QuerySnapshot?, Error?) -> Void) {
        Backend.run { server in
            if let server { server.read(home) { answer, error in done(answer.map(fromHome), error) } }
            else { google.getDocuments { snap, error in done(snap.map(fromGoogle), error) } }
        }
    }
    func getDocuments() async throws -> QuerySnapshot {
        try await withCheckedThrowingContinuation { c in getDocuments { s, e in c.finish(s, e) } }
    }
    func addSnapshotListener(_ next: @escaping (QuerySnapshot?, Error?) -> Void) -> ListenerRegistration {
        let reg = ListenerRegistration()
        Backend.run { server in
            reg.begin {
                if let server { return server.listen(home) { answer, _, error in next(answer.map(fromHome), error) } }
                let live = google.addSnapshotListener { snap, error in next(snap.map(fromGoogle), error) }
                return { live.remove() }
            }
        }
        return reg
    }
    func addDocument(data: [String: Any], completion: ((Error?) -> Void)? = nil) {
        document().setData(data, completion: completion)
    }
    func addDocument(data: [String: Any]) async throws { try await document().setData(data) }
}

final class Firestore {
    private static let shared = Firestore()
    static func firestore() -> Firestore { shared }
    func collection(_ path: String) -> Query { Query(path: path) }
}

private extension CheckedContinuation where E == Error {
    func finish(_ value: T?, _ error: Error?) {
        if let value, error == nil { resume(returning: value) }
        else { resume(throwing: error ?? BackendError(code: "internal")) }
    }
}

// MARK: - The home server

fileprivate final class HomeServer {
    let base: URL
    init(_ base: URL) { self.base = base }

    private func post(_ path: String, _ body: [String: Any], _ user: User?) async throws -> [String: Any] {
        guard JSONSerialization.isValidJSONObject(body) else { throw BackendError(code: "invalid-argument") }
        var req = URLRequest(url: base.appending(path: path))
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        if let token = try await Backend.token(user) { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let answer = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (resp as? HTTPURLResponse)?.statusCode == 200, let answer else {
            throw BackendError(code: answer?["code"] as? String ?? "unavailable")   // tunnel error pages aren't JSON
        }
        return answer
    }
    /// The server said no — asking again won't help. Anything else is a connection problem.
    private func refused(_ error: Error) -> Bool { (error as? BackendError).map { $0.code != "unavailable" } ?? false }

    // Writes go out one at a time, in order; reads wait for the writes before them.
    private var lastWrite: Task<Void, Never>?

    func read(_ query: [String: Any], _ done: @escaping ([String: Any]?, Error?) -> Void) {
        let user = Auth.auth().currentUser, before = lastWrite
        Task {
            await before?.value
            do { done(try await post("api/read", query, user), nil) } catch { done(nil, error) }
        }
    }

    func write(_ op: [String: Any], _ done: ((Error?) -> Void)?) {
        let user = Auth.auth().currentUser, before = lastWrite     // the user now: they may be signing out
        lastWrite = Task {
            await before?.value
            var failure: Error?
            for pause in [1.0, 3, 0] {
                do { _ = try await post("api/write", ["writes": [op]], user); failure = nil; break }
                catch { failure = error; if refused(error) { break } }
                try? await Task.sleep(for: .seconds(pause))
            }
            done?(failure)
        }
    }

    /// Optimistic: the server refuses ("aborted") if the document changed since we read it.
    func change(_ path: String, _ edit: @escaping @Sendable ([String: Any]) -> [String: Any]?) {
        let user = Auth.auth().currentUser, before = lastWrite
        lastWrite = Task {
            await before?.value
            for attempt in 0..<5 {
                do {
                    let now = try await post("api/read", ["path": path], user)
                    guard let data = now["data"] as? [String: Any], let new = edit(data.mapValues(Convert.fromHome)) else { return }
                    _ = try await post("api/write", ["writes": [["op": "update", "path": path, "data": Convert.toHome(new)]],
                                                     "reads": [["path": path, "v": now["v"] ?? 0]]], user)
                    return
                } catch {
                    if refused(error), (error as? BackendError)?.code != "aborted" { return }
                    try? await Task.sleep(for: .milliseconds(Int.random(in: 40...80) << attempt))
                }
            }
        }
    }

    // MARK: Live updates — one stream for the whole app

    /// answer, remembered on this phone?, error
    typealias Receive = ([String: Any]?, Bool, Error?) -> Void
    private var watched: [Int: (query: [String: Any], receive: Receive)] = [:]
    private var nextId = 1
    private var conn: String?
    private var stream: Task<Void, Never>?
    private var started = false
    private var heard = Date.distantPast

    func listen(_ query: [String: Any], _ receive: @escaping Receive) -> () -> Void {
        start()
        let id = nextId
        nextId += 1
        watched[id] = (query, receive)
        if let old = remembered(query) {
            Task { if watched[id] != nil, !answered.contains(id) { receive(old, true, nil) } }
        }
        watch(id)
        return { [self] in
            answered.remove(id)
            guard watched.removeValue(forKey: id) != nil, let conn else { return }
            let user = Auth.auth().currentUser
            Task { _ = try? await post("api/watch", ["conn": conn, "id": id, "stop": true], user) }
        }
    }
    private var answered: Set<Int> = []

    private func start() {
        guard !started else { return }
        started = true
        // Fires once now (signed in or not), then on every login and logout.
        _ = Auth.auth().addStateDidChangeListener { [weak self] _, _ in
            if Backend.uid == nil { self?.forget() }
            self?.connect()
        }
        // iOS freezes the stream while the app is in the background.
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self, Date().timeIntervalSince(self.heard) > 30 { self.connect() } }
        }
    }

    private func connect() {
        stream?.cancel()
        conn = nil
        stream = Task {
            var tries = 0
            while !Task.isCancelled {
                do {
                    var req = URLRequest(url: base.appending(path: "api/live"))
                    req.timeoutInterval = 60                    // the server speaks every 25 seconds
                    req.cachePolicy = .reloadIgnoringLocalCacheData
                    if let token = try await Backend.token(Auth.auth().currentUser) { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
                    let (bytes, resp) = try await URLSession.shared.bytes(for: req)
                    guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw BackendError(code: "unavailable") }
                    for try await line in bytes.lines {
                        if Task.isCancelled { return }
                        heard = Date()
                        guard line.hasPrefix("data: "),
                              let msg = (try? JSONSerialization.jsonObject(with: Data(line.dropFirst(6).utf8))) as? [String: Any] else { continue }
                        tries = 0
                        receive(msg)
                    }
                } catch { /* reconnect below */ }
                if Task.isCancelled { return }
                conn = nil
                try? await Task.sleep(for: .seconds(min(10, 0.5 * pow(2, Double(tries))) * .random(in: 0.7...1.3)))
                tries += 1
            }
        }
    }

    private func receive(_ msg: [String: Any]) {
        if let c = msg["conn"] as? String {
            conn = c
            watched.keys.sorted().forEach(watch)
            return
        }
        guard let id = msg["id"] as? Int, let sub = watched[id] else { return }
        answered.insert(id)
        if let code = msg["error"] as? String {
            watched[id] = nil
            remember(nil, for: sub.query)
            return sub.receive(nil, false, BackendError(code: code))
        }
        remember(msg, for: sub.query)
        sub.receive(msg, false, nil)
    }

    private func watch(_ id: Int) {
        guard let conn, let query = watched[id]?.query else { return }
        let user = Auth.auth().currentUser, before = lastWrite
        Task {
            await before?.value
            while watched[id] != nil, self.conn == conn {
                do { _ = try await post("api/watch", ["conn": conn, "id": id, "q": query], user); return }
                catch { if refused(error) { return } }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    // MARK: Last answers, kept on this phone so screens open at once, even offline.
    // Separate per member, and erased at sign-out.

    private let folder = URL.cachesDirectory.appending(path: "home-server")

    private func file(_ query: [String: Any]) -> URL? {
        guard let uid = Backend.uid,
              let key = try? JSONSerialization.data(withJSONObject: query, options: .sortedKeys) else { return nil }
        let name = SHA256.hash(data: Data(uid.utf8) + key).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: name)
    }
    private func remembered(_ query: [String: Any]) -> [String: Any]? {
        guard let f = file(query), let data = try? Data(contentsOf: f) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
    private func remember(_ answer: [String: Any]?, for query: [String: Any]) {
        guard let f = file(query) else { return }
        guard let answer, let data = try? JSONSerialization.data(withJSONObject: answer) else {
            try? FileManager.default.removeItem(at: f)
            return
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: f, options: .atomic)
    }
    private func forget() { try? FileManager.default.removeItem(at: folder) }
}
