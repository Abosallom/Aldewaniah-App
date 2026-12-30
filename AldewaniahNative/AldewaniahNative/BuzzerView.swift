//  BuzzerView.swift
//  Native quiz buzzer (البازر) — cloud-based via Firestore (no WebRTC/webview).
//  Host creates a room (4-char code); players join by code + name. The host arms
//  a round; everyone races to tap BUZZ. Buzzes are ordered by the server's receive
//  time (a single clock), so the ranking is fair.
//
//  buzzer/{code} = { hostUid, hostName, phase:"idle"|"armed", round, players:{uid:name} }
//  buzzer/{code}/buzzes/{autoid} = { uid, name, round, at:serverTimestamp }

import SwiftUI
import Combine

fileprivate struct Buzz: Identifiable {
    let id: String
    var uid: String
    var name: String
    var round: Int
    var at: Date?
}

@MainActor
fileprivate final class BuzzerService: ObservableObject {
    @Published var code = ""
    @Published var phase = "idle"
    @Published var round = 0
    @Published var isHost = false
    @Published var players: [String: String] = [:]
    @Published var order: [Buzz] = []          // current-round buzzes, fastest first
    @Published var joined = false
    @Published var error: String?

    private let db = Firestore.firestore()
    private var roomListener: ListenerRegistration?
    private var buzzListener: ListenerRegistration?
    private var myUid = ""
    private var myName = ""

    private static let chars = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
    private static func code4() -> String { String((0..<4).map { _ in chars.randomElement()! }) }

    func createRoom(uid: String, name: String) {
        myUid = uid; myName = name; isHost = true; error = nil
        let c = Self.code4()
        db.collection("buzzer").document(c).setData([
            "hostUid": uid, "hostName": name, "phase": "idle", "round": 0,
            "players": [uid: name], "at": FieldValue.serverTimestamp()
        ]) { [weak self] err in
            Task { @MainActor in
                if err != nil { self?.error = "تعذّر إنشاء الغرفة"; return }
                self?.code = c; self?.joined = true; self?.listen(c)
            }
        }
    }

    func join(code raw: String, uid: String, name: String) {
        myUid = uid; myName = name; isHost = false; error = nil
        let c = raw.uppercased().trimmingCharacters(in: .whitespaces)
        db.collection("buzzer").document(c).getDocument { [weak self] snap, _ in
            guard let self else { return }
            Task { @MainActor in
                guard snap?.exists == true else { self.error = "لا توجد غرفة بهذا الرمز"; return }
                self.db.collection("buzzer").document(c)
                    .setData(["players": [uid: name]], merge: true)
                self.code = c; self.joined = true; self.isHost = (snap?.data()?["hostUid"] as? String == uid)
                self.listen(c)
            }
        }
    }

    private func listen(_ c: String) {
        roomListener = db.collection("buzzer").document(c).addSnapshotListener { [weak self] snap, _ in
            guard let self, let snap else { return }
            let d = snap.data() ?? [:]
            let players = d["players"] as? [String: String] ?? [:]
            guard players[self.myUid] != nil else {
                if snap.isFromCache { return }
                self.players = players          // the host closed the room, or removed me
                self.leave()
                self.error = Lang.shared.t2("انتهت الغرفة", "The room has ended")
                return
            }
            Task { @MainActor in
                self.phase = d["phase"] as? String ?? "idle"
                self.round = d["round"] as? Int ?? 0
                self.players = players
            }
        }
        buzzListener = db.collection("buzzer").document(c).collection("buzzes")
            .order(by: "at").addSnapshotListener { [weak self] snap, _ in
                guard let self else { return }
                Task { @MainActor in
                    let all = (snap?.documents ?? []).map { doc -> Buzz in
                        let m = doc.data()
                        return Buzz(id: doc.documentID, uid: m["uid"] as? String ?? "",
                                    name: m["name"] as? String ?? "—", round: m["round"] as? Int ?? 0,
                                    at: (m["at"] as? Timestamp)?.dateValue())
                    }
                    self.order = all.filter { $0.round == self.round }
                }
            }
    }

    // Host controls
    func arm() {
        guard isHost else { return }
        let ref = db.collection("buzzer").document(code)
        ref.collection("buzzes").getDocuments { snap, _ in
            snap?.documents.forEach { $0.reference.delete() }
        }
        ref.updateData(["phase": "armed", "round": round + 1])
    }
    func reset() { guard isHost else { return }; db.collection("buzzer").document(code).updateData(["phase": "idle"]) }

    func buzz() {
        guard phase == "armed", !order.contains(where: { $0.uid == myUid }) else { return }
        db.collection("buzzer").document(code).collection("buzzes").addDocument(data: [
            "uid": myUid, "name": myName, "round": round, "at": FieldValue.serverTimestamp()])
    }

    var iBuzzed: Bool { order.contains { $0.uid == myUid } }
    var myRank: Int? { order.firstIndex { $0.uid == myUid }.map { $0 + 1 } }

    func leave() {
        roomListener?.remove(); buzzListener?.remove()
        roomListener = nil; buzzListener = nil
        if !code.isEmpty {
            let room = db.collection("buzzer").document(code)
            if isHost { room.delete() } else if players[myUid] != nil { room.updateData(["players.\(myUid)": FieldValue.delete()]) }
        }
        code = ""; joined = false; phase = "idle"; round = 0; order = []; players = [:]
    }
}

struct BuzzerView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang
    @StateObject private var svc = BuzzerService()
    @State private var joinCode = ""

    var body: some View {
        Group {
            if svc.joined { room } else { lobby }
        }
        .background(Theme.bg)
        .navigationTitle(lang.t2("البازر", "Buzzer"))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { svc.leave() }
    }

    // MARK: Lobby

    private var lobby: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text(lang.t2("لعبة الضغط — جميع اللاعبين في نفس الغرفة",
                             "Tap-to-buzz — everyone in the same room"))
                    .font(Theme.font(13)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)

                Card {
                    Button(lang.t2("أنشئ غرفة (مقدّم)", "Create room (host)")) {
                        svc.createRoom(uid: session.uid, name: session.myName); Haptics.medium()
                    }
                    .buttonStyle(BouncyButtonStyle(fill: Theme.gold))
                }
                Card {
                    Text(lang.t2("انضم بغرفة", "Join a room")).font(Theme.font(15, weight: .bold))
                        .frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(Theme.navy)
                    TextField("ABCD", text: $joinCode)
                        .font(Theme.font(22, weight: .bold)).multilineTextAlignment(.center)
                        .textInputAutocapitalization(.characters).autocorrectionDisabled()
                        .padding(12).background(Theme.bg).clipShape(RoundedRectangle(cornerRadius: 10))
                    Button(lang.t2("انضمام", "Join")) {
                        svc.join(code: joinCode, uid: session.uid, name: session.myName); Haptics.medium()
                    }
                    .buttonStyle(BouncyButtonStyle(fill: Theme.navy))
                    .disabled(joinCode.trimmingCharacters(in: .whitespaces).count != 4)
                }
                if let e = svc.error { Text(e).font(Theme.font(13)).foregroundStyle(Theme.maroon) }
            }
            .padding(16)
        }
    }

    // MARK: Room

    private var room: some View {
        ScrollView {
            VStack(spacing: 18) {
                // Code header
                VStack(spacing: 4) {
                    Text(lang.t2("رمز الغرفة", "Room code")).font(Theme.font(12)).foregroundStyle(Theme.cream.opacity(0.8))
                    Text(svc.code).font(Theme.font(40, weight: .bold)).foregroundStyle(Theme.gold)
                        .tracking(8)
                    Text("\(lang.t2("الجولة", "Round")) \(svc.round)").font(Theme.font(12)).foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 16)
                .background(LinearGradient(colors: [Color(hex: "0E1A31"), Theme.navy], startPoint: .top, endPoint: .bottom))
                .clipShape(RoundedRectangle(cornerRadius: 18))

                // Host controls
                if svc.isHost {
                    HStack(spacing: 10) {
                        Button(lang.t2("ابدأ الجولة", "Start round")) { svc.arm(); Haptics.success() }
                            .buttonStyle(BouncyButtonStyle(fill: Theme.gold))
                        Button(lang.t2("إيقاف", "Stop")) { svc.reset(); Haptics.tap() }
                            .buttonStyle(BouncyButtonStyle(fill: Theme.muted))
                    }
                }

                // The big buzzer
                buzzButton

                // Ranking
                if !svc.order.isEmpty {
                    Card {
                        Text(lang.t2("الترتيب", "Order")).font(Theme.font(15, weight: .bold))
                            .frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(Theme.navy)
                        ForEach(Array(svc.order.enumerated()), id: \.element.id) { i, b in
                            HStack {
                                Text("\(i + 1)").font(Theme.font(15, weight: .bold))
                                    .foregroundStyle(i == 0 ? Theme.gold : Theme.muted).frame(width: 26)
                                Text(b.name + (b.uid == session.uid ? " (\(lang.t2("أنت", "You")))" : ""))
                                    .font(Theme.font(15, weight: i == 0 ? .bold : .regular)).foregroundStyle(Theme.text)
                                Spacer()
                                Text(gap(i, b)).font(Theme.font(12)).foregroundStyle(Theme.muted)
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }

                // Players
                Card {
                    Text("\(lang.t2("اللاعبون", "Players")) · \(svc.players.count)")
                        .font(Theme.font(14, weight: .bold)).frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(Theme.navy)
                    ForEach(svc.players.sorted(by: { $0.value < $1.value }), id: \.key) { _, name in
                        Text(name).font(Theme.font(14)).foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                Button(lang.t2("مغادرة", "Leave")) { svc.leave() }
                    .font(Theme.font(14, weight: .bold)).foregroundStyle(Theme.maroon)
            }
            .padding(16)
        }
    }

    private var buzzButton: some View {
        let armed = svc.phase == "armed"
        let mine = svc.iBuzzed
        return Button {
            svc.buzz(); Haptics.medium()
        } label: {
            Text(mine ? (svc.myRank == 1 ? lang.t2("الأول! 🎉", "First! 🎉") : "#\(svc.myRank ?? 0)")
                      : (armed ? lang.t2("اضغـط!", "BUZZ!") : lang.t2("بانتظار الجولة…", "Waiting…")))
                .font(Theme.font(30, weight: .bold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 160)
                .background(RoundedRectangle(cornerRadius: 24).fill(buzzFill(armed: armed, mine: mine)))
                .shadow(color: armed && !mine ? Theme.maroon.opacity(0.4) : .clear, radius: 14, y: 6)
        }
        .buttonStyle(BouncyCircleStyle())
        .disabled(!armed || mine)
    }

    private func buzzFill(armed: Bool, mine: Bool) -> AnyShapeStyle {
        if mine { return AnyShapeStyle(Theme.navy) }
        if armed { return AnyShapeStyle(LinearGradient(colors: [Theme.maroon, Color(hex: "9C3D48")], startPoint: .top, endPoint: .bottom)) }
        return AnyShapeStyle(Theme.muted.opacity(0.4))
    }

    private func gap(_ i: Int, _ b: Buzz) -> String {
        guard i > 0, let first = svc.order.first?.at, let t = b.at else { return i == 0 ? "" : "" }
        let ms = Int(t.timeIntervalSince(first) * 1000)
        return "+\(ms) \(lang.t2("مللي", "ms"))"
    }
}
