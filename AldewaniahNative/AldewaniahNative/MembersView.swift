//  MembersView.swift
//  Native member directory (الأعضاء) — same Firestore `directory` collection as
//  the web app: directory/{uid} = { name, photo?, saying?, hobbies?, bio? }.
//  Members edit their own card; admins can edit/delete any. Tap opens a brief
//  with message (DM) / edit / report.

import SwiftUI
import Combine
import FirebaseFirestore

struct DirMember: Identifiable {
    var id: String        // uid
    var name: String
    var photo: String?
    var saying: String?
    var hobbies: String?
    var bio: String?
}

@MainActor
final class MembersService: ObservableObject {
    @Published var members: [DirMember] = []
    @Published var loading = true
    private let db = Firestore.firestore()

    func load(myUid: String) {
        loading = true
        db.collection("directory").getDocuments { [weak self] snap, _ in
            guard let self else { return }
            Task { @MainActor in
                self.loading = false
                var rows: [DirMember] = []
                for d in snap?.documents ?? [] {
                    let m = d.data()
                    rows.append(DirMember(
                        id: d.documentID,
                        name: m["name"] as? String ?? "—",
                        photo: m["photo"] as? String,
                        saying: m["saying"] as? String,
                        hobbies: m["hobbies"] as? String,
                        bio: m["bio"] as? String))
                }
                // Me first, then alphabetical.
                rows.sort {
                    if $0.id == myUid { return true }; if $1.id == myUid { return false }
                    return $0.name < $1.name
                }
                self.members = rows
            }
        }
    }

    func save(uid: String, name: String, saying: String, hobbies: String, bio: String) {
        db.collection("directory").document(uid).setData([
            "name": name, "saying": saying, "hobbies": hobbies, "bio": bio], merge: true)
    }

    func delete(_ uid: String) {
        db.collection("directory").document(uid).delete()
    }
}

struct MembersView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang
    @StateObject private var svc = MembersService()
    @State private var selected: DirMember?

    private let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            if svc.loading {
                ProgressView().padding(.top, 40)
            } else if svc.members.isEmpty {
                Text(lang.t2("لا يوجد أعضاء بعد", "No members yet"))
                    .font(Theme.font(14)).foregroundStyle(Theme.muted).padding(.top, 40)
            } else {
                LazyVGrid(columns: cols, spacing: 12) {
                    ForEach(svc.members) { m in
                        card(m).pressable().onTapGesture { selected = m }
                    }
                }
                .padding(16)
            }
        }
        .background(Theme.bg)
        .navigationTitle(lang.t2("الأعضاء", "Members"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { svc.load(myUid: session.uid) }
        .sheet(item: $selected) { m in
            MemberBrief(member: m, isMe: m.id == session.uid, isAdmin: session.isAdmin, lang: lang,
                        onSaved: { svc.load(myUid: session.uid) },
                        onDeleted: { svc.delete(m.id); svc.load(myUid: session.uid) })
                .environmentObject(session).environmentObject(lang)
        }
    }

    private func card(_ m: DirMember) -> some View {
        VStack(spacing: 8) {
            avatar(m, size: 64)
            Text(m.name + (m.id == session.uid ? " (\(lang.t2("أنت", "You")))" : ""))
                .font(Theme.font(14, weight: .bold)).foregroundStyle(Theme.navy)
                .multilineTextAlignment(.center).lineLimit(2)
            if let s = m.saying, !s.isEmpty {
                Text("“\(s)”").font(Theme.font(11)).foregroundStyle(Theme.muted)
                    .italic().multilineTextAlignment(.center).lineLimit(2)
            }
            if let h = m.hobbies, !h.isEmpty {
                Text("🎯 \(h)").font(Theme.font(11)).foregroundStyle(Theme.gold).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 150)
        .padding(14)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
    }

    @ViewBuilder
    private func avatar(_ m: DirMember, size: CGFloat) -> some View {
        if let p = m.photo, let url = URL(string: p) {
            CachedImage(url: url) { Circle().fill(Theme.gold) }
                .frame(width: size, height: size).clipShape(Circle())
        } else {
            Text(initials(m.name)).font(Theme.font(size * 0.32, weight: .bold)).foregroundStyle(.white)
                .frame(width: size, height: size).background(Theme.gold).clipShape(Circle())
        }
    }

    private func initials(_ name: String) -> String {
        let p = name.split(separator: " ")
        return ((p.first.map { String($0.prefix(1)) } ?? "") +
                (p.dropFirst().first.map { String($0.prefix(1)) } ?? "")).uppercased()
    }
}

// MARK: - Member brief + edit

private struct MemberBrief: View {
    let member: DirMember
    let isMe: Bool
    let isAdmin: Bool
    let lang: Lang
    let onSaved: () -> Void
    let onDeleted: () -> Void

    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @StateObject private var svc = MembersService()
    @State private var editing = false
    @State private var name = ""
    @State private var saying = ""
    @State private var hobbies = ""
    @State private var bio = ""
    @State private var goDM = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let p = member.photo, let url = URL(string: p) {
                        CachedImage(url: url) { Circle().fill(Theme.gold) }
                            .frame(width: 100, height: 100).clipShape(Circle())
                    } else {
                        Text(initials(member.name)).font(Theme.font(36, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 100, height: 100).background(Theme.gold).clipShape(Circle())
                    }
                    Text(member.name + (isMe ? " (\(lang.t2("أنت", "You")))" : ""))
                        .font(Theme.font(20, weight: .bold)).foregroundStyle(Theme.navy)

                    if editing {
                        editForm
                    } else {
                        details
                        actions
                    }
                }
                .padding(20)
            }
            .background(Theme.bg)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(lang.t2("إغلاق", "Close")) { dismiss() }
                }
            }
            .navigationDestination(isPresented: $goDM) {
                DMThreadView(tid: DMService.tid(session.uid, member.id),
                             otherUid: member.id, otherName: member.name)
            }
        }
        .onAppear {
            name = member.name; saying = member.saying ?? ""
            hobbies = member.hobbies ?? ""; bio = member.bio ?? ""
        }
    }

    @ViewBuilder private var details: some View {
        VStack(spacing: 10) {
            if let s = member.saying, !s.isEmpty {
                Text("“\(s)”").font(Theme.font(15)).italic().foregroundStyle(Theme.text)
            }
            if let h = member.hobbies, !h.isEmpty {
                Text("🎯  \(h)").font(Theme.font(14)).foregroundStyle(Theme.navy)
            }
            if let b = member.bio, !b.isEmpty {
                Text(b).font(Theme.font(14)).foregroundStyle(Theme.text).multilineTextAlignment(.center)
            }
            if (member.saying ?? "").isEmpty && (member.hobbies ?? "").isEmpty && (member.bio ?? "").isEmpty {
                Text(lang.t2("لا توجد معلومات بعد", "No info yet")).font(Theme.font(13)).foregroundStyle(Theme.muted)
            }
        }
    }

    @ViewBuilder private var actions: some View {
        VStack(spacing: 10) {
            if !isMe {
                Button(lang.t2("✉️  مراسلة", "✉️  Message")) { goDM = true }
                    .buttonStyle(BouncyButtonStyle(fill: Theme.gold))
            }
            if isMe || isAdmin {
                Button(lang.t2("✏️  تعديل", "✏️  Edit")) { editing = true }
                    .buttonStyle(BouncyButtonStyle(fill: Theme.navy))
            }
            if isAdmin && !isMe {
                Button(lang.t2("🗑️  حذف", "🗑️  Delete"), role: .destructive) { onDeleted(); dismiss() }
                    .buttonStyle(BouncyButtonStyle(fill: Theme.maroon))
            }
        }
    }

    @ViewBuilder private var editForm: some View {
        VStack(spacing: 12) {
            tf(lang.t2("الاسم", "Name"), $name)
            tf(lang.t2("عبارة", "A saying"), $saying)
            tf(lang.t2("هواياتك", "Hobbies"), $hobbies)
            tf(lang.t2("نبذة عنك", "About you"), $bio)
            HStack(spacing: 10) {
                Button(lang.t2("إلغاء", "Cancel")) { editing = false }
                    .buttonStyle(BouncyButtonStyle(fill: Theme.muted))
                Button(lang.t2("حفظ", "Save")) {
                    svc.save(uid: member.id, name: name.trimmingCharacters(in: .whitespaces),
                             saying: saying, hobbies: hobbies, bio: bio)
                    Haptics.success(); onSaved(); dismiss()
                }
                .buttonStyle(BouncyButtonStyle(fill: Theme.navy))
            }
        }
    }

    private func tf(_ ph: String, _ text: Binding<String>) -> some View {
        TextField(ph, text: text, axis: .vertical)
            .font(Theme.font(15)).padding(12).background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: 10)).lineLimit(1...4)
    }

    private func initials(_ name: String) -> String {
        let p = name.split(separator: " ")
        return ((p.first.map { String($0.prefix(1)) } ?? "") +
                (p.dropFirst().first.map { String($0.prefix(1)) } ?? "")).uppercased()
    }
}
