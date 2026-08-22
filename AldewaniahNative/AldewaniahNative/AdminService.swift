//  AdminService.swift
//  Member management on the same Firestore `members` collection as the web admin.
//  members/{phoneE.164} = { name, status: 'pending'|'approved', admin: Bool, perms, createdAt }

import Foundation
import Combine
import CoreLocation
import FirebaseFirestore

struct AdminMember: Identifiable {
    var id: String { phone }
    var phone: String
    var name: String
    var status: String
    var admin: Bool
    var createdAt: Date?
    var approved: Bool { status == "approved" }
}

struct Report: Identifiable {
    let id: String
    var kind: String
    var targetName: String
    var by: String
    var reason: String
    var at: Date?
}

@MainActor
final class AdminService: ObservableObject {
    @Published var pending: [AdminMember] = []
    @Published var approved: [AdminMember] = []
    @Published var loading = true
    @Published var error: String?

    // Maintenance (config/app)
    @Published var paused = false
    @Published var pauseMessage = ""
    @Published var pauseUntil: Date?

    // Geofence (config/checkin)
    @Published var geoEnabled = false
    @Published var geoRadius = 100
    @Published var geoLabel = ""
    @Published var geoLat: Double?
    @Published var geoLng: Double?

    // Reports
    @Published var reports: [Report] = []

    private let db = Firestore.firestore()
    private let loc = LocationManager()

    // MARK: Members

    func load() {
        loading = true; error = nil
        db.collection("members").getDocuments { [weak self] snap, err in
            guard let self else { return }
            Task { @MainActor in
                self.loading = false
                if let err { self.error = err.localizedDescription; return }
                var pend: [AdminMember] = [], appr: [AdminMember] = []
                for d in snap?.documents ?? [] {
                    let m = d.data()
                    let statusApproved = (m["status"] as? String == "approved") || (m["approved"] as? Bool == true)
                    let member = AdminMember(
                        phone: d.documentID,
                        name: m["name"] as? String ?? "—",
                        status: statusApproved ? "approved" : (m["status"] as? String ?? "pending"),
                        admin: m["admin"] as? Bool == true,
                        createdAt: (m["createdAt"] as? Timestamp)?.dateValue())
                    if member.approved { appr.append(member) } else { pend.append(member) }
                }
                self.pending = pend.sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }
                self.approved = appr.sorted { $0.name < $1.name }
            }
        }
    }

    func approve(_ m: AdminMember) {
        db.collection("members").document(m.phone).updateData(["status": "approved"]) { [weak self] _ in
            Task { @MainActor in self?.load() }
        }
    }

    func delete(_ m: AdminMember) {
        db.collection("members").document(m.phone).delete { [weak self] _ in
            Task { @MainActor in self?.load() }
        }
    }

    func setAdmin(_ m: AdminMember, isAdmin: Bool) {
        db.collection("members").document(m.phone).updateData(["admin": isAdmin]) { [weak self] _ in
            Task { @MainActor in self?.load() }
        }
    }

    func rename(_ m: AdminMember, to name: String) {
        db.collection("members").document(m.phone).updateData(["name": name]) { [weak self] _ in
            Task { @MainActor in self?.load() }
        }
    }

    /// Normalise a Saudi local number to E.164, then add as an approved member.
    func add(localPhone: String, name: String, isAdmin: Bool) {
        let phone = Session.e164(localPhone)
        db.collection("members").document(phone).setData([
            "name": name, "status": "approved", "admin": isAdmin,
            "createdAt": FieldValue.serverTimestamp()
        ], merge: true) { [weak self] _ in
            Task { @MainActor in self?.load() }
        }
    }

    // MARK: Maintenance (config/app)

    func loadMaintenance() {
        db.collection("config").document("app").getDocument { [weak self] snap, _ in
            let d = snap?.data() ?? [:]
            Task { @MainActor in
                self?.paused = d["paused"] as? Bool ?? false
                self?.pauseMessage = d["message"] as? String ?? ""
                self?.pauseUntil = (d["until"] as? Timestamp)?.dateValue()
            }
        }
    }

    /// Pause or resume the app. `minutes` > 0 auto-resumes after that long.
    func saveMaintenance(paused: Bool, message: String, minutes: Int) {
        var data: [String: Any] = [
            "paused": paused, "message": message,
            "at": FieldValue.serverTimestamp()]
        if paused && minutes > 0 {
            data["until"] = Timestamp(date: Date().addingTimeInterval(Double(minutes) * 60))
        } else {
            data["until"] = FieldValue.delete()
        }
        db.collection("config").document("app").setData(data, merge: true) { [weak self] _ in
            Task { @MainActor in self?.loadMaintenance() }
        }
    }

    // MARK: Geofence (config/checkin)

    func loadGeo() {
        db.collection("config").document("checkin").getDocument { [weak self] snap, _ in
            let d = snap?.data() ?? [:]
            Task { @MainActor in
                self?.geoEnabled = d["enabled"] as? Bool ?? false
                self?.geoRadius = Int(d["radius"] as? Double ?? 100)
                self?.geoLabel = d["label"] as? String ?? ""
                self?.geoLat = d["lat"] as? Double
                self?.geoLng = d["lng"] as? Double
            }
        }
    }

    func saveGeo(enabled: Bool, radius: Int, label: String, lat: Double?, lng: Double?) {
        db.collection("config").document("checkin").setData([
            "enabled": enabled, "radius": max(20, radius), "label": label,
            "lat": lat as Any, "lng": lng as Any,
            "at": FieldValue.serverTimestamp()
        ], merge: true) { [weak self] _ in
            Task { @MainActor in self?.loadGeo() }
        }
    }

    /// Fill lat/lng from the admin's current location.
    func useCurrentLocation(_ done: @escaping (Double, Double) -> Void) {
        loc.requestOnce { location in
            guard let c = location?.coordinate else { return }
            done(c.latitude, c.longitude)
        }
    }

    // MARK: Reports

    func loadReports() {
        db.collection("reports").order(by: "at", descending: true).limit(to: 100)
            .getDocuments { [weak self] snap, _ in
                var rows: [Report] = []
                for d in snap?.documents ?? [] {
                    let m = d.data()
                    rows.append(Report(
                        id: d.documentID,
                        kind: m["kind"] as? String ?? "content",
                        targetName: m["targetName"] as? String ?? "—",
                        by: m["by"] as? String ?? "—",
                        reason: m["reason"] as? String ?? "",
                        at: (m["at"] as? Timestamp)?.dateValue()))
                }
                Task { @MainActor in self?.reports = rows }
            }
    }

    func deleteReport(_ r: Report) {
        db.collection("reports").document(r.id).delete { [weak self] _ in
            Task { @MainActor in self?.loadReports() }
        }
    }
}
