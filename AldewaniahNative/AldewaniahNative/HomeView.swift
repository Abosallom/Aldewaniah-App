//  HomeView.swift
//  Native Check-in screen — behaves identically to js/modules/home.js:
//  - "diwaniya day" runs 6:00 AM -> 5:59 AM (check-ins reset at 6 AM)
//  - doc id = uid_day (one check-in per member per day; no phone stored)
//  - live list of today's attendees via a Firestore snapshot listener
//  - optional admin geofence (config/checkin): must be within radius to check in
//  - undo marks {removed:true} instead of deleting, so admins keep the record

import SwiftUI
import Combine
import CoreLocation
import FirebaseFirestore

struct Attendee: Identifiable {
    let id: String
    let name: String
    let at: Date?
}

final class HomeVM: ObservableObject {
    @Published var attendees: [Attendee] = []
    @Published var mineIn = false
    @Published var busy = false
    @Published var errorText: String?

    private lazy var db = Firestore.firestore()
    private var listener: ListenerRegistration?
    private let loc = LocationManager()

    // Geofence config
    private var geoEnabled = false
    private var geoLat: Double?
    private var geoLng: Double?
    private var geoRadius: Double = 100
    @Published var geoLabel: String?
    @Published var geoActive = false
    var geoRadiusM: Int { Int(geoRadius) }

    private var uid = ""
    private var name = ""
    private var day = ""
    private var docId = ""
    private var started = false

    /// "diwaniya day": shift the clock back 6 hours, then take the calendar date.
    static func todayKey() -> String {
        let shifted = Date().addingTimeInterval(-6 * 3600)
        let c = Calendar.current.dateComponents([.year, .month, .day], from: shifted)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    private func set(_ block: @escaping () -> Void) {
        if Thread.isMainThread { block() } else { DispatchQueue.main.async(execute: block) }
    }

    func start(uid: String, name: String) {
        // Already running — unless the 6 AM rollover passed while the app was left
        // open (a check-in would be filed under yesterday) or the member changed.
        if started, uid == self.uid, day == Self.todayKey() { return }
        started = true
        self.uid = uid
        self.name = name
        self.day = Self.todayKey()
        self.docId = "\(uid)_\(day)"

        // Load geofence config once.
        db.collection("config").document("checkin").getDocument { [weak self] snap, _ in
            guard let self, let d = snap?.data() else { return }
            self.geoLat = d["lat"] as? Double
            self.geoLng = d["lng"] as? Double
            self.geoRadius = d["radius"] as? Double ?? 100
            let enabled = d["enabled"] as? Bool ?? false
            let label = d["label"] as? String
            self.set { self.geoEnabled = enabled; self.geoActive = enabled; self.geoLabel = label }
        }

        // Live list of today's check-ins.
        listener?.remove()
        listener = db.collection("checkins").whereField("day", isEqualTo: day)
            .addSnapshotListener { [weak self] snap, _ in
                guard let self, let docs = snap?.documents else { return }
                var rows: [Attendee] = []
                var mine = false
                for doc in docs {
                    let v = doc.data()
                    let removed = v["removed"] as? Bool ?? false
                    if doc.documentID == self.docId { mine = !removed }
                    if !removed {
                        let ts = (v["at"] as? Timestamp)?.dateValue()
                        rows.append(Attendee(id: doc.documentID, name: v["name"] as? String ?? "—", at: ts))
                    }
                }
                rows.sort { ($0.at ?? .distantPast) < ($1.at ?? .distantPast) }
                self.set { self.attendees = rows; self.mineIn = mine }
            }
    }

    func stop() { listener?.remove(); listener = nil; started = false }

    func checkIn() {
        guard !busy, !docId.isEmpty else { return }
        set { self.errorText = nil }
        if geoEnabled, let gLat = geoLat, let gLng = geoLng {
            set { self.busy = true }
            loc.requestOnce { [weak self] location in
                guard let self else { return }
                guard let location else {
                    self.set { self.busy = false; self.errorText = Lang.shared.t("home_loc_denied") }
                    return
                }
                let dist = LocationManager.distance(location.coordinate.latitude, location.coordinate.longitude, gLat, gLng)
                if dist > self.geoRadius {
                    self.set { self.busy = false; self.errorText = Lang.shared.t("home_loc_far") + " (~\(Int(dist)) m)" }
                    return
                }
                self.write()
            }
        } else {
            write()
        }
    }

    private func write() {
        db.collection("checkins").document(docId).setData([
            "uid": uid, "name": name, "day": day,
            "at": FieldValue.serverTimestamp()
        ]) { [weak self] err in
            self?.set { self?.busy = false; if err != nil { self?.errorText = Lang.shared.t("home_err") } }
        }
    }

    func undo() {
        db.collection("checkins").document(docId).setData([
            "uid": uid, "name": name, "day": day,
            "removed": true, "removedAt": FieldValue.serverTimestamp()
        ], merge: true)
    }
}

struct HomeView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang
    @StateObject private var vm = HomeVM()
    @Environment(\.scenePhase) private var scenePhase

    private var timeFmt: DateFormatter {
        Fmt.localized("HH:mm", lang.code == "ar" ? "ar" : "en_GB")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Hero
                VStack(spacing: 6) {
                    Text(session.isApproved
                         ? "\(lang.t("home_hi")) \(session.member?.name ?? "")"
                         : lang.t2("حيّاك الله في الديوانية", "Welcome to Al Dewaniah"))
                        .font(Theme.font(24, weight: .bold))
                        .foregroundStyle(Theme.navy)
                    Text(session.isApproved
                         ? lang.t("home_checkin_sub")
                         : lang.t2("تصفّح التطبيق، وسجّل دخولك للوصول إلى ميزات الأعضاء",
                                   "Browse the app — sign in to unlock member features"))
                        .font(Theme.font(14))
                        .foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, 8)

                // Guest prompt (member check-in is hidden until approved)
                if !session.isApproved {
                    Card {
                        VStack(spacing: 12) {
                            Text(lang.t2("سجّل الدخول لتسجيل حضورك والدردشة",
                                         "Sign in to check in and chat"))
                                .font(Theme.font(14)).foregroundStyle(Theme.text)
                                .multilineTextAlignment(.center)
                            Button(lang.t2("تسجيل الدخول", "Sign in")) { session.showLogin = true }
                                .buttonStyle(PrimaryButtonStyle(fill: Theme.navy))
                        }
                    }
                }

                // Check-in card (members only)
                if session.isApproved {
                Card {
                    Text(lang.t("home_checkin_title"))
                        .font(Theme.font(19, weight: .bold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(Theme.text)

                    if vm.geoActive {
                        Text("📍 \(lang.t("home_loc_req"))" + (vm.geoLabel.map { " — \($0)" } ?? "") + " · \(vm.geoRadiusM) m")
                            .font(Theme.font(12))
                            .foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if vm.mineIn {
                        Text(lang.t("home_checked"))
                            .font(Theme.font(17, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Theme.maroon)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                        Button(lang.t("home_undo")) { vm.undo() }
                            .font(Theme.font(15))
                            .foregroundStyle(Theme.muted)
                    } else {
                        Button(action: { vm.checkIn() }) {
                            Text(vm.busy ? "📍  \(lang.t("home_loc_check"))" : "✋  \(lang.t("home_checkin_btn"))")
                        }
                        .buttonStyle(PrimaryButtonStyle(fill: Theme.navy))
                        .disabled(vm.busy)
                    }

                    if let err = vm.errorText {
                        Text(err).font(Theme.font(13)).foregroundStyle(Theme.maroon)
                    }
                }

                // Today's attendees
                Card {
                    Text("\(lang.t("home_today")) · \(vm.attendees.count)")
                        .font(Theme.font(16, weight: .bold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(Theme.navy)

                    if vm.attendees.isEmpty {
                        Text(lang.t("home_nobody"))
                            .font(Theme.font(14))
                            .foregroundStyle(Theme.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(vm.attendees) { a in
                            HStack(spacing: 10) {
                                Text(initials(a.name))
                                    .font(Theme.font(13, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                                    .background(Theme.gold)
                                    .clipShape(Circle())
                                Text(a.name).font(Theme.font(15)).foregroundStyle(Theme.text)
                                Spacer()
                                if let at = a.at {
                                    Text(timeFmt.string(from: at))
                                        .font(Theme.font(13)).foregroundStyle(Theme.muted)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                } // end members-only (check-in + attendees)
            }
            .padding(16)
        }
        .background(Theme.bg)
        .onAppear { sync() }
        .onDisappear { vm.stop() }
        .onChange(of: session.state) { _, _ in sync() }          // signed in/out while Home is open
        .onChange(of: scenePhase) { _, p in if p == .active { sync() } }
    }

    /// Follow the signed-in member and today's diwaniya day.
    private func sync() {
        if session.isApproved { vm.start(uid: session.uid, name: session.member?.name ?? "") }
        else { vm.stop() }
    }

    private func initials(_ name: String) -> String {
        let parts = name.split(separator: " ")
        let first = parts.first.map { String($0.prefix(1)) } ?? ""
        let second = parts.dropFirst().first.map { String($0.prefix(1)) } ?? ""
        return (first + second).uppercased()
    }
}
