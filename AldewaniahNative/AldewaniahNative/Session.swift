//  Session.swift
//  Firebase Auth state + member resolution, mirroring the web app's auth.js.
//  members/{phone E.164} = { name, status: 'pending'|'approved', admin: Bool }
//  We resolve the signed-in user's phone (from user.phoneNumber or the ID-token
//  phone_number claim) then read their member doc.
//
//  Plain ObservableObject (no @MainActor) with all @Published mutations marshalled
//  onto the main queue — avoids Swift strict-concurrency compile friction.

import Foundation
import FirebaseAuth
import Combine

struct Member {
    var phone: String
    var name: String
    var status: String   // "pending" | "approved"
    var admin: Bool
}

final class Session: ObservableObject {
    enum State { case loading, signedOut, pending, approved }

    @Published var state: State = .loading
    @Published var member: Member?
    @Published var uid: String = ""
    @Published var signInError: String?
    @Published var showLogin = false   // guest taps "sign in" -> present LoginView

    /// Approved member (full access). Guests and pending users browse public tabs.
    var isApproved: Bool { state == .approved }

    // Phone (SMS) login flow
    @Published var codeSent = false
    @Published var sendingCode = false
    private var verificationID: String?

    private var handle: AuthStateDidChangeListenerHandle?
    private lazy var db = Firestore.firestore()
    private var memberListener: ListenerRegistration?
    private var welcomed = ""          // uid whose sign-in chores are done

    func start() {
        guard handle == nil else { return }
        #if DEBUG
        if let test = Backend.testUser { uid = test.uid; return resolve(phone: test.phone) }
        #endif
        handle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            self?.onAuthChange(user)
        }
    }

    private func set(_ block: @escaping () -> Void) {
        if Thread.isMainThread { block() } else { DispatchQueue.main.async(execute: block) }
    }

    private func onAuthChange(_ user: User?) {
        memberListener?.remove(); memberListener = nil; welcomed = ""
        guard let user else {
            set { self.uid = ""; self.member = nil; self.state = .signedOut }
            return
        }
        set { self.uid = user.uid }
        // No answer (offline, first launch)? Let them browse; the listener catches up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            if self?.state == .loading { self?.state = .pending }
        }
        memberPhone(of: user) { [weak self] phone in
            guard let self else { return }
            guard let phone else {
                self.set { self.member = nil; self.state = .pending }
                return
            }
            self.resolve(phone: phone)
        }
    }

    /// user.phoneNumber, else the phone_number claim on the ID token.
    private func memberPhone(of user: User, _ done: @escaping (String?) -> Void) {
        if let p = user.phoneNumber, !p.isEmpty { return done(p) }
        if let p = user.providerData.compactMap({ $0.phoneNumber }).first, !p.isEmpty { return done(p) }
        user.getIDTokenResult(forcingRefresh: true) { result, _ in
            if let p = result?.claims["phone_number"] as? String, !p.isEmpty { done(p) }
            else { done(nil) }
        }
    }

    private func resolve(phone: String) {
        // Live, so an admin's approval opens the app without a restart.
        memberListener?.remove()
        memberListener = db.collection("members").document(phone).addSnapshotListener { [weak self] doc, _ in
            // "Not found" from this phone's own memory only means we're offline.
            guard let self, let doc, doc.exists || !doc.isFromCache else { return }
            let d = doc.data() ?? [:]
            let approved = (d["status"] as? String == "approved") || (d["approved"] as? Bool == true)
            let name = d["name"] as? String ?? ""
            let admin = approved && (d["admin"] as? Bool == true)
            self.set {
                self.member = Member(phone: phone, name: name,
                                     status: approved ? "approved" : (d["status"] as? String ?? "pending"),
                                     admin: admin)
                self.state = approved ? .approved : .pending
            }
            if approved, self.welcomed != self.uid {
                self.welcomed = self.uid
                self.set { PushService.shared.memberSignedIn(uid: self.uid) }
                // private phone -> uid map (admin-read only), same as web auth.js
                self.db.collection("uidmap").document(phone).setData(["uid": self.uid], merge: true)
                // Self-register in the member directory (name synced from members)
                // so the Members page + DM picker can see this member. Mirrors web.
                if !self.uid.isEmpty {
                    self.db.collection("directory").document(self.uid)
                        .setData(["name": name], merge: true)
                }
            }
        }
    }

    func signIn(email: String, password: String) {
        set { self.signInError = nil }
        Auth.auth().signIn(withEmail: email.trimmingCharacters(in: .whitespaces), password: password) { [weak self] _, error in
            if error != nil { self?.set { self?.signInError = Lang.shared.t("login_err") } }
        }
    }

    // MARK: - Phone (SMS) login

    /// Normalise a Saudi local number (e.g. "0555…", "555…") to E.164 "+9665…".
    /// Only the digits, as 0-9. An Arabic keyboard types ٠-٩, which Firebase refuses.
    static func latinDigits(_ raw: String) -> String {
        raw.compactMap(\.wholeNumberValue).filter { $0 < 10 }.map(String.init).joined()
    }

    static func e164(_ raw: String) -> String {
        var digits = latinDigits(raw)
        if digits.hasPrefix("00966") { digits = String(digits.dropFirst(5)) }
        else if digits.hasPrefix("966") { digits = String(digits.dropFirst(3)) }
        if digits.hasPrefix("0") { digits = String(digits.dropFirst()) }
        return "+966" + digits
    }

    /// Send an SMS code. In DEBUG we disable app verification so Firebase test
    /// numbers work in the Simulator (no APNs). Real numbers on a device need APNs.
    func sendCode(localPhone: String) {
        set { self.signInError = nil; self.sendingCode = true }
        #if targetEnvironment(simulator)
        // Firebase phone auth relies on APNs, which the iOS Simulator can't do —
        // calling it here crashes inside the SDK. On a real device (with APNs set
        // up) the code below runs. In the Simulator, guide the tester to email.
        set { self.sendingCode = false; self.signInError = Lang.shared.t("phone_sim") }
        return
        #else
        // We verify via the silent APNs push (not the web reCAPTCHA flow), so wait
        // for the push token to arrive before asking Firebase to send the SMS.
        if Auth.auth().apnsToken == nil {
            set { self.sendingCode = false; self.signInError = Lang.shared.t("phone_prep") }
            return
        }
        let number = Self.e164(localPhone)
        PhoneAuthProvider.provider().verifyPhoneNumber(number, uiDelegate: nil) { [weak self] vid, error in
            guard let self else { return }
            self.set {
                self.sendingCode = false
                if let vid {
                    self.verificationID = vid
                    self.codeSent = true
                } else {
                    self.signInError = Self.sendCodeMessage(error)
                }
            }
        }
        #endif
    }

    /// Says what actually went wrong. Only a bad number should ask the member to check the number.
    static func sendCodeMessage(_ error: Error?) -> String {
        let l = Lang.shared
        guard let e = error as NSError? else { return l.t("phone_err") }
        // Reasons the SDK has no code for (no billing account, blocked country) arrive as text inside the error.
        let details = "\(e.userInfo) \(e.userInfo[NSUnderlyingErrorKey] ?? "")"
        if details.contains("BILLING_NOT_ENABLED") {
            return l.t2("خدمة الرسائل متوقفة حالياً. تواصل مع المشرف أو ادخل بالبريد.",
                        "Text messages are switched off right now. Contact the admin or sign in by email.")
        }
        switch AuthErrorCode(rawValue: e.code) {
        case .invalidPhoneNumber, .missingPhoneNumber: return l.t("phone_err")
        case .networkError:
            return l.t2("لا يوجد اتصال بالإنترنت، حاول مرة أخرى.", "No internet connection, try again.")
        case .quotaExceeded, .tooManyRequests:
            return l.t2("طلبات كثيرة على الرموز. حاول بعد بضع ساعات أو ادخل بالبريد.",
                        "Too many code requests. Try again in a few hours or sign in by email.")
        default:
            return l.t2("تعذّر إرسال الرمز، حاول لاحقاً أو ادخل بالبريد", "Couldn't send the code. Try later or sign in by email")
                + " (\(e.code))"
        }
    }

    /// Confirm the 6-digit code and sign in.
    func confirmCode(_ code: String) {
        guard let vid = verificationID else { return }
        set { self.signInError = nil }
        let cred = PhoneAuthProvider.provider().credential(withVerificationID: vid,
                                                           verificationCode: Self.latinDigits(code))
        Auth.auth().signIn(with: cred) { [weak self] _, error in
            if error != nil { self?.set { self?.signInError = Lang.shared.t("code_err") } }
        }
    }

    func resetPhoneFlow() {
        set { self.codeSent = false; self.verificationID = nil; self.signInError = nil; self.sendingCode = false }
    }

    func signOut() {
        PushService.shared.memberWillSignOut()
        try? Auth.auth().signOut()
        resetPhoneFlow()
    }

    var isAdmin: Bool { member?.admin == true }
    var myName: String { member?.name ?? "" }

    /// Firebase ID token, used to authorize the media Worker (sign/upload).
    func idToken(_ done: @escaping (String?) -> Void) {
        guard let u = Auth.auth().currentUser else { return done(nil) }
        u.getIDToken { token, _ in done(token) }
    }
}
