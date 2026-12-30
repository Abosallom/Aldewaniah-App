//  DMView.swift
//  Native private-messages UI: a thread list + member picker, and a 1:1 thread.
//  Admin messages render in an "official" maroon/gold style with an الإدارة tag.

import SwiftUI
import PhotosUI

struct DMListView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang
    @StateObject private var svc = DMService()
    @State private var showPicker = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    Button { svc.loadDirectory(myUid: session.uid); showPicker = true } label: {
                        HStack {
                            Image(systemName: "square.and.pencil")
                            Text(lang.t2("رسالة جديدة", "New message")).font(Theme.font(15, weight: .bold))
                        }
                        .foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Theme.navy).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .padding(12)

                    if svc.threads.isEmpty {
                        Text(lang.t2("لا توجد محادثات خاصة بعد", "No private chats yet"))
                            .font(Theme.font(14)).foregroundStyle(Theme.muted).padding(.top, 30)
                    }
                    ForEach(svc.threads) { t in
                        NavigationLink {
                            DMThreadView(tid: t.id, otherUid: t.otherUid, otherName: t.otherName)
                        } label: { row(t) }
                        .buttonStyle(.plain).pressable()
                        Divider().padding(.leading, 68)
                    }
                }
            }
            .background(Theme.bg)
            .navigationTitle(lang.t2("الرسائل الخاصة", "Private messages"))
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showPicker) { picker }
        }
        .onAppear { svc.startList(myUid: session.uid) }
        .onDisappear { svc.stopList() }
    }

    private func row(_ t: DMThread) -> some View {
        HStack(spacing: 12) {
            Text(t.official ? "★" : initials(t.otherName))
                .font(Theme.font(16, weight: .bold)).foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(t.official ? Theme.maroon : Theme.gold).clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(t.otherName + (t.official ? " · " + lang.t2("الإدارة", "Admin") : ""))
                    .font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.navy)
                Text((t.lastMine ? lang.t2("أنت", "You") + ": " : "") + t.lastText)
                    .font(Theme.font(13)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer()
            if t.unread > 0 {
                Text(t.unread > 9 ? "9+" : "\(t.unread)")
                    .font(Theme.font(11, weight: .bold)).foregroundStyle(.white)
                    .frame(minWidth: 20).padding(4).background(Theme.maroon).clipShape(Circle())
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private var picker: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    if svc.directory.isEmpty {
                        Text(lang.t2("لا يوجد أعضاء آخرون بعد", "No other members yet"))
                            .font(Theme.font(14)).foregroundStyle(Theme.muted).padding(.top, 30)
                    }
                    ForEach(svc.directory) { p in
                        Button {
                            _ = svc.openThread(myUid: session.uid, myName: session.myName,
                                               isAdmin: session.isAdmin, other: p)
                            showPicker = false
                        } label: {
                            HStack(spacing: 12) {
                                Text(initials(p.name)).font(Theme.font(14, weight: .bold)).foregroundStyle(.white)
                                    .frame(width: 38, height: 38).background(Theme.gold).clipShape(Circle())
                                Text(p.name).font(Theme.font(15)).foregroundStyle(Theme.text)
                                Spacer()
                            }
                            .padding(.horizontal, 16).padding(.vertical, 10)
                        }
                        .buttonStyle(.plain)
                        Divider().padding(.leading, 60)
                    }
                }
            }
            .background(Theme.bg)
            .navigationTitle(lang.t2("اختر عضوًا", "Pick a member"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func initials(_ name: String) -> String {
        let p = name.split(separator: " ")
        return ((p.first.map { String($0.prefix(1)) } ?? "") +
                (p.dropFirst().first.map { String($0.prefix(1)) } ?? "")).uppercased()
    }
}

struct DMThreadView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang
    @StateObject private var svc = DMService()

    let tid: String
    let otherUid: String
    let otherName: String

    @State private var draft = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var lightbox: URL?
    @State private var askAdmin = false
    @State private var pendingText = ""
    @State private var showMod = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            messages
            inputBar
        }
        .background(Theme.bg)
        .navigationTitle(otherName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showMod = true } label: { Image(systemName: "flag") }.tint(Theme.maroon)
            }
        }
        .confirmationDialog(lang.t2("خيارات", "Options"), isPresented: $showMod, titleVisibility: .visible) {
            Button(lang.t2("إبلاغ عن المحادثة", "Report conversation")) {
                svc.report(tid: tid, otherName: otherName, byName: session.myName, byPhone: session.member?.phone ?? "")
            }
            Button(lang.t2("حظر هذا العضو", "Block this member"), role: .destructive) {
                svc.block(otherUid); dismiss()
            }
            Button(lang.t2("إلغاء", "Cancel"), role: .cancel) {}
        }
        .onAppear { svc.startThread(tid, myUid: session.uid) }
        .onDisappear { svc.stopThread() }
        .fullScreenCover(item: lightboxWrap) { w in
            ZStack {
                Color.black.ignoresSafeArea()
                AsyncImage(url: w.url) { i in i.resizable().scaledToFit() } placeholder: { ProgressView().tint(.white) }
            }.onTapGesture { lightbox = nil }
        }
        .confirmationDialog(lang.t2("إرسال الرسالة بصفة…", "Send this message as…"),
                            isPresented: $askAdmin, titleVisibility: .visible) {
            Button(lang.t2("الإدارة (رسالة رسمية)", "Admin (official message)")) { doSend(asAdmin: true) }
            Button(lang.t2("عضو", "Member") + " (\(session.myName))") { doSend(asAdmin: false) }
            Button(lang.t2("إلغاء", "Cancel"), role: .cancel) { pendingText = "" }
        }
    }

    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    if svc.messages.isEmpty {
                        Text(lang.t2("ابدأ المحادثة 👋", "Say hi 👋"))
                            .font(Theme.font(14)).foregroundStyle(Theme.muted).padding(.top, 40)
                    }
                    ForEach(Array(svc.messages.enumerated()), id: \.element.id) { i, m in
                        bubble(m, prev: i > 0 ? svc.messages[i - 1] : nil).id(m.id)
                    }
                    Color.clear.frame(height: 1).id("B")
                }
                .padding(.horizontal, 10).padding(.vertical, 10)
            }
            .onChange(of: svc.messages.count) { _ in withAnimation { proxy.scrollTo("B", anchor: .bottom) } }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func bubble(_ m: DMMessage, prev: DMMessage?) -> some View {
        let mine = m.uid == session.uid
        let official = m.admin
        return HStack {
            if mine { Spacer(minLength: 40) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
                if official { Text("★ " + lang.t2("الإدارة", "Admin"))
                    .font(Theme.font(10, weight: .bold)).foregroundStyle(official ? Theme.gold : Theme.muted) }
                VStack(alignment: mine ? .trailing : .leading, spacing: 6) {
                    if let key = m.imageKey, let url = svc.signed[key] {
                        CachedImage(url: url) { Rectangle().fill(Theme.muted.opacity(0.2)) }
                            .frame(width: 180, height: 180).clipped().clipShape(RoundedRectangle(cornerRadius: 12))
                            .onTapGesture { lightbox = url }
                    }
                    if !m.text.isEmpty {
                        Text(m.text).font(Theme.font(15))
                            .foregroundStyle(official ? .white : (mine ? .white : Theme.text))
                    }
                    Text(time(m.at)).font(Theme.font(10))
                        .foregroundStyle((official || mine) ? Color.white.opacity(0.7) : Theme.muted)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(official ? Theme.maroon : (mine ? Theme.navy : Theme.card))
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(official ? Theme.gold : .clear, lineWidth: 1.5))
            }
            if !mine { Spacer(minLength: 40) }
        }
        .padding(.top, (prev?.uid == m.uid) ? 1 : 6)
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            PhotosPicker(selection: $photoItem, matching: .images) {
                Image(systemName: "photo").font(.system(size: 19)).foregroundStyle(Theme.navy)
                    .frame(width: 36, height: 36).background(Theme.card).clipShape(Circle())
            }
            .onChange(of: photoItem) { item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                        if session.isAdmin { pendingImage = img; askAdmin = true }
                        else { svc.sendPhoto(tid, image: img, myUid: session.uid, myName: session.myName, other: otherUid, asAdmin: false) }
                    }
                    photoItem = nil
                }
            }
            TextField(lang.t2("اكتب رسالة…", "Type a message…"), text: $draft, axis: .vertical)
                .font(Theme.font(15)).foregroundStyle(Theme.text)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(Theme.card).clipShape(Capsule()).lineLimit(1...4)
            Button {
                let t = draft.trimmingCharacters(in: .whitespaces)
                guard !t.isEmpty else { return }
                if session.isAdmin { pendingText = t; askAdmin = true }
                else { svc.sendText(tid, text: t, myUid: session.uid, myName: session.myName, other: otherUid, asAdmin: false); draft = "" }
                Haptics.tap()
            } label: {
                Image(systemName: "arrow.up").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 38, height: 38).background(Theme.gold).clipShape(Circle())
            }
            .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, 10).padding(.vertical, 8).background(Theme.bg)
    }

    @State private var pendingImage: UIImage?
    private func doSend(asAdmin: Bool) {
        if let img = pendingImage {
            svc.sendPhoto(tid, image: img, myUid: session.uid, myName: session.myName, other: otherUid, asAdmin: asAdmin)
            pendingImage = nil
        } else if !pendingText.isEmpty {
            svc.sendText(tid, text: pendingText, myUid: session.uid, myName: session.myName, other: otherUid, asAdmin: asAdmin)
            pendingText = ""; draft = ""
        }
    }

    private struct URLBox: Identifiable { let id = UUID(); let url: URL }
    private var lightboxWrap: Binding<URLBox?> {
        Binding(get: { lightbox.map { URLBox(url: $0) } }, set: { lightbox = $0?.url })
    }
    private func time(_ d: Date?) -> String {
        guard let d else { return "" }
        return Fmt.hm.string(from: d)
    }
}
