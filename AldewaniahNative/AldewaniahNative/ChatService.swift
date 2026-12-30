//  ChatService.swift
//  Native group chat backed by the same Firestore `messages` collection the web
//  app uses, so history and new messages are shared across web + native.
//  Message: { text, name, uid, at, imageKey?, audioKey?, videoKey?, image?, dur? }
//  Media lives in Cloudflare R2; the Worker mints short-lived signed URLs (/sign)
//  and accepts uploads (/upload). Both are authorized with the Firebase ID token.

import Foundation
import Combine
import SwiftUI
import AVFoundation
import FirebaseAuth
import FirebaseFirestore
import UIKit

struct ChatMessage: Identifiable, Equatable {
    let id: String
    var text: String
    var name: String
    var uid: String
    var at: Date?
    var imageKey: String?
    var audioKey: String?
    var videoKey: String?
    var image: String?   // legacy inline URL
    var dur: Int?

    static func == (a: ChatMessage, b: ChatMessage) -> Bool { a.id == b.id }
    var mediaKeys: [String] { [imageKey, audioKey, videoKey].compactMap { $0 } }
}

@MainActor
final class ChatService: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var signed: [String: URL] = [:]   // R2 key -> signed URL
    @Published var loaded = false
    @Published var sending = false

    static let worker = "https://aldewaniah-media.mulhaqdb.workers.dev"
    private let db = Firestore.firestore()
    private var listener: ListenerRegistration?

    private var blocked: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "aldewaniah.blocked") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "aldewaniah.blocked") }
    }

    func start() {
        guard listener == nil else { return }
        listener = db.collection("messages")
            .order(by: "at", descending: true).limit(to: 150)
            .addSnapshotListener { [weak self] snap, _ in
                guard let self, let docs = snap?.documents else { return }
                let blocked = self.blocked
                var out: [ChatMessage] = []
                for d in docs {
                    let m = d.data()
                    let uid = m["uid"] as? String ?? ""
                    if blocked.contains(uid) { continue }
                    out.append(ChatMessage(
                        id: d.documentID,
                        text: m["text"] as? String ?? "",
                        name: m["name"] as? String ?? "—",
                        uid: uid,
                        at: (m["at"] as? Timestamp)?.dateValue(),
                        imageKey: m["imageKey"] as? String,
                        audioKey: m["audioKey"] as? String,
                        videoKey: m["videoKey"] as? String,
                        image: m["image"] as? String,
                        dur: m["dur"] as? Int))
                }
                out.reverse()
                self.messages = out
                self.loaded = true
                Task { await self.signVisible() }
            }
    }

    func stop() { listener?.remove(); listener = nil }

    // MARK: - Media signing

    private func signVisible() async {
        let need = messages.flatMap { $0.mediaKeys }.filter { signed[$0] == nil }
        guard !need.isEmpty, let token = await token() else { return }
        guard let url = URL(string: "\(Self.worker)/sign") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["keys": Array(Set(need))])
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let urls = j["urls"] as? [String: String] else { return }
        for (k, v) in urls { if let u = URL(string: v) { signed[k] = u } }
    }

    private func token() async -> String? {
        await withCheckedContinuation { cont in
            guard let u = Auth.auth().currentUser else { return cont.resume(returning: nil) }
            u.getIDToken { t, _ in cont.resume(returning: t) }
        }
    }

    // MARK: - Send

    func sendText(_ raw: String, name: String, uid: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        add(["text": text], name: name, uid: uid)
    }

    func sendPhoto(_ image: UIImage, name: String, uid: String) {
        sending = true
        Task {
            defer { sending = false }
            guard let jpeg = await downscaleJPEG(image),   // encodes off the main thread
                  let key = await uploadBlob(jpeg, mime: "image/jpeg", filename: "chat.jpg") else { return }
            self.add(["imageKey": key], name: name, uid: uid)
        }
    }

    func sendVoice(_ fileURL: URL, dur: Int, name: String, uid: String) {
        sending = true
        Task {
            defer { sending = false; try? FileManager.default.removeItem(at: fileURL) }
            guard let data = try? Data(contentsOf: fileURL),
                  let key = await uploadBlob(data, mime: "audio/mp4", filename: "voice.m4a") else { return }
            self.add(["audioKey": key, "dur": dur], name: name, uid: uid)
        }
    }

    func sendVideo(_ fileURL: URL, name: String, uid: String) {
        sending = true
        Task {
            defer { sending = false }
            guard let data = try? Data(contentsOf: fileURL),
                  let key = await uploadBlob(data, mime: "video/mp4", filename: "video.mp4") else { return }
            self.add(["videoKey": key], name: name, uid: uid)
        }
    }

    /// Upload a blob to the media Worker (chat dir) and return its R2 key.
    private func uploadBlob(_ data: Data, mime: String, filename: String) async -> String? {
        guard let token = await token(),
              let url = URL(string: "\(Self.worker)/upload?dir=chat") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(mime, forHTTPHeaderField: "X-File-Type")
        req.setValue(filename, forHTTPHeaderField: "X-File-Name")
        guard let (respData, resp) = try? await URLSession.shared.upload(for: req, from: data),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
              let key = j["key"] as? String else { return nil }
        return key
    }

    private func add(_ payload: [String: Any], name: String, uid: String) {
        var doc: [String: Any] = ["text": "", "name": name, "uid": uid,
                                  "at": FieldValue.serverTimestamp()]
        payload.forEach { doc[$0.key] = $0.value }
        let text = doc["text"] as? String ?? ""
        let preview = !text.isEmpty ? text
            : doc["imageKey"] != nil ? "📷 صورة"
            : doc["audioKey"] != nil ? "🎤 رسالة صوتية" : "🎥 فيديو"
        db.collection("messages").addDocument(data: doc) { err in
            if err == nil { PushService.shared.notifyGroup(from: name, preview: preview) }
        }
    }

    // MARK: - Moderation / admin

    func deleteMessage(_ id: String) { db.collection("messages").document(id).delete() }

    func report(_ m: ChatMessage, byName: String, byPhone: String) {
        db.collection("reports").addDocument(data: [
            "kind": "message", "targetId": m.uid, "targetName": m.name, "reason": "",
            "by": byName, "phone": byPhone, "at": FieldValue.serverTimestamp()])
    }

    func block(_ uid: String) {
        guard !uid.isEmpty else { return }
        var b = blocked; b.insert(uid); blocked = b
        messages.removeAll { $0.uid == uid }
    }

}

/// Hold-to-record voice notes (AVAudioRecorder), WhatsApp-style.
@MainActor
final class VoiceRecorder: ObservableObject {
    @Published var recording = false
    @Published var seconds = 0
    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private(set) var fileURL: URL?

    func start() {
        let session = AVAudioSession.sharedInstance()
        session.requestRecordPermission { [weak self] granted in
            guard granted else { return }
            DispatchQueue.main.async { self?.begin(session) }
        }
    }

    private func begin(_ session: AVAudioSession) {
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try? session.setActive(true)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("voice-\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue]
        recorder = try? AVAudioRecorder(url: url, settings: settings)
        guard recorder?.record() == true else { return }
        fileURL = url; recording = true; seconds = 0
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.seconds += 1
                if self.seconds >= 120 { _ = self.stop() }
            }
        }
    }

    /// Stops and returns the recorded file + duration (nil if too short / failed).
    @discardableResult
    func stop() -> (URL, Int)? {
        timer?.invalidate(); timer = nil
        recorder?.stop(); recording = false
        let dur = seconds
        guard let url = fileURL, dur >= 1 else { cancel(); return nil }
        fileURL = nil
        return (url, dur)
    }

    func cancel() {
        timer?.invalidate(); timer = nil
        recorder?.stop(); recording = false
        if let url = fileURL { try? FileManager.default.removeItem(at: url) }
        fileURL = nil
    }
}

/// Camera video capture via UIImagePickerController.
struct VideoCapture: UIViewControllerRepresentable {
    let onDone: (URL?) -> Void
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        p.mediaTypes = ["public.movie"]
        p.videoQuality = .typeMedium
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onDone: (URL?) -> Void
        init(onDone: @escaping (URL?) -> Void) { self.onDone = onDone }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onDone(info[.mediaURL] as? URL); picker.dismiss(animated: true)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onDone(nil); picker.dismiss(animated: true)
        }
    }
}
