//  PushService.swift
//  Real push notifications (chat + private messages) for the native app.
//  - Receiving: this device's FCM token is saved in fcmTokens/{uid}.tokens — the
//    same collection the web app uses — and removed again on sign-out.
//  - Sending: after a message is saved we ask the push Worker to notify the other
//    members (it re-checks that the caller is an approved member).
//  Firebase swizzling is OFF, so AppDelegate hands us the APNs token itself.

import Foundation
import Combine
import UIKit
import UserNotifications
import FirebaseAuth
import FirebaseMessaging

final class PushService: NSObject, ObservableObject {
    static let shared = PushService()
    private static let worker = "https://aldewaniah-push.mulhaqdb.workers.dev"

    enum Target { case group, direct }
    /// Set when the member taps a notification; the tab bar + chat react to it.
    @Published var openTarget: Target?
    /// Which chat is on screen — no banner for the conversation being read.
    var visible: Target?

    private var uid: String?
    private var token: String?

    /// Call after FirebaseApp.configure() and before launch finishes, so a tap
    /// that cold-starts the app is delivered too.
    func configure() {
        UNUserNotificationCenter.current().delegate = self
        Messaging.messaging().delegate = self
    }

    // MARK: This device's token

    func memberSignedIn(uid: String) {
        self.uid = uid
        if token != nil { return saveToken() }
        // After a sign-out the old token was destroyed — ask for a fresh one.
        guard Messaging.messaging().apnsToken != nil else { return }   // arrives via the delegate
        Messaging.messaging().token { [weak self] fresh, _ in
            guard let self, let fresh else { return }
            self.token = fresh
            self.saveToken()
        }
    }

    /// Detach this phone from the member BEFORE signing out (the rules need the
    /// signed-in user), so their private messages stop arriving here.
    func memberWillSignOut() {
        if let uid, let token {
            Firestore.firestore().collection("fcmTokens").document(uid)
                .updateData(["tokens": FieldValue.arrayRemove([token])])
        }
        uid = nil
        // Also kills the token itself, in case the write above never got through.
        Messaging.messaging().deleteToken { _ in }
        token = nil
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    private func saveToken() {
        guard let uid, let token else { return }
        Firestore.firestore().collection("fcmTokens").document(uid).setData([
            "uid": uid,
            "tokens": FieldValue.arrayUnion([token]),
            "updatedAt": FieldValue.serverTimestamp()], merge: true)
    }

    // MARK: Notify the others (fire & forget)

    func notifyGroup(from name: String, preview: String) {
        send(["kind": "chat", "title": "الديوانية — الدردشة", "body": "\(name): \(preview)"])
    }

    func notifyDirect(to other: String, from name: String, preview: String) {
        send(["kind": "dm", "toUid": other, "title": "✉️ رسالة خاصة — \(name)", "body": preview])
    }

    private func send(_ payload: [String: String]) {
        guard let user = Auth.auth().currentUser,
              let url = URL(string: "\(Self.worker)/notify") else { return }
        Task {
            // The home server notifies by itself as soon as the message is saved.
            guard await !Backend.usesHomeServer(), let idToken = try? await user.getIDToken() else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
            _ = try? await URLSession.shared.data(for: req)
        }
    }

    private static func target(of note: UNNotification) -> Target? {
        switch note.request.content.userInfo["kind"] as? String {
        case "dm": return .direct
        case "chat", "announce": return .group
        default: return nil
        }
    }
}

extension PushService: MessagingDelegate {
    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        token = fcmToken
        saveToken()
    }
}

extension PushService: UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        let target = Self.target(of: notification)
        done(target != nil && target == visible ? [] : [.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        openTarget = Self.target(of: response.notification)
        done()
    }
}
