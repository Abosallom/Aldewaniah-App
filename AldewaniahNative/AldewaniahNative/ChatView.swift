//  ChatView.swift
//  Native members' group chat. Same Firestore `messages` collection as the web
//  app — history and live messages are shared. Text + photo send; view existing
//  photos, voice notes and videos; admin can delete; anyone can report/block.

import SwiftUI
import PhotosUI
import AVKit

struct ChatView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang
    @StateObject private var chat = ChatService()

    @StateObject private var voice = VoiceRecorder()
    @State private var draft = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var mediaURL: URL?          // audio/video presented in a sheet
    @State private var lightbox: URL?          // full-screen image
    @State private var reportTarget: ChatMessage?
    @State private var showVideo = false
    @State private var cancelHint = false
    @State private var privateMode = false
    @ObservedObject private var push = PushService.shared

    var body: some View {
        VStack(spacing: 0) {
            header
            segmented
            if privateMode {
                DMListView()
            } else {
                messagesList
                inputBar
            }
        }
        .background(Theme.bg)
        .onAppear { chat.start(); openFromPush(); push.visible = privateMode ? .direct : .group }
        .onDisappear { chat.stop(); push.visible = nil }
        .onChange(of: privateMode) { _, dm in push.visible = dm ? .direct : .group }
        .onChange(of: push.openTarget) { _, _ in openFromPush() }
        .sheet(item: sheetURL) { wrap in MediaSheet(url: wrap.url) }
        .fullScreenCover(item: lightboxWrap) { wrap in
            ImageLightbox(url: wrap.url) { lightbox = nil }
        }
        .fullScreenCover(isPresented: $showVideo) {
            VideoCapture { url in
                showVideo = false
                if let url { chat.sendVideo(url, name: session.myName, uid: session.uid) }
            }
            .ignoresSafeArea()
        }
        .confirmationDialog(lang.t2("خيارات", "Options"),
                            isPresented: reportPresented, titleVisibility: .visible) {
            if let m = reportTarget {
                Button(lang.t2("إبلاغ عن الرسالة", "Report message")) {
                    chat.report(m, byName: session.myName, byPhone: session.member?.phone ?? "")
                }
                Button(lang.t2("حظر هذا العضو", "Block this member"), role: .destructive) {
                    chat.block(m.uid)
                }
                Button(lang.t2("إلغاء", "Cancel"), role: .cancel) {}
            }
        }
    }

    /// A tapped notification opens the matching side: group or private.
    private func openFromPush() {
        guard let target = push.openTarget else { return }
        privateMode = target == .direct
        push.openTarget = nil
    }

    private var header: some View {
        Text(lang.t2("الدردشة", "Chat"))
            .font(Theme.font(17, weight: .bold)).foregroundStyle(.white)
            .frame(maxWidth: .infinity).padding(.vertical, 12)
            .background(Theme.navy)
    }

    private var segmented: some View {
        HStack(spacing: 0) {
            seg(lang.t2("المجموعة", "Group"), active: !privateMode) { privateMode = false }
            seg(lang.t2("الخاص", "Private"), active: privateMode) { privateMode = true }
        }
        .padding(4).background(Theme.card)
    }

    private func seg(_ label: String, active: Bool, _ action: @escaping () -> Void) -> some View {
        Button { withAnimation(.easeInOut(duration: 0.15)) { action() }; Haptics.tap() } label: {
            Text(label).font(Theme.font(14, weight: .bold))
                .foregroundStyle(active ? .white : Theme.muted)
                .frame(maxWidth: .infinity).padding(.vertical, 8)
                .background(active ? Theme.navy : Color.clear)
                .clipShape(Capsule())
        }
    }

    private var messagesList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    if chat.loaded && chat.messages.isEmpty {
                        Text(lang.t2("لا توجد رسائل بعد — ابدأ المحادثة", "No messages yet — say hi"))
                            .font(Theme.font(14)).foregroundStyle(Theme.muted)
                            .padding(.top, 40)
                    }
                    ForEach(Array(chat.messages.enumerated()), id: \.element.id) { i, m in
                        MessageRow(
                            m: m,
                            prev: i > 0 ? chat.messages[i - 1] : nil,
                            mine: m.uid == session.uid,
                            isAdmin: session.isAdmin,
                            signed: chat.signed,
                            isRTL: lang.isRTL,
                            onImage: { lightbox = $0 },
                            onMedia: { mediaURL = $0 },
                            onDelete: { chat.deleteMessage(m.id) },
                            onReport: { reportTarget = m })
                        .id(m.id)
                    }
                    Color.clear.frame(height: 1).id("BOTTOM")
                }
                .padding(.horizontal, 10).padding(.vertical, 10)
            }
            .onChange(of: chat.messages.count) { _ in
                withAnimation { proxy.scrollTo("BOTTOM", anchor: .bottom) }
            }
            .onChange(of: chat.loaded) { _ in
                proxy.scrollTo("BOTTOM", anchor: .bottom)
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder private var inputBar: some View {
        if voice.recording {
            recordingBar
        } else {
            HStack(spacing: 8) {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Image(systemName: "photo").font(.system(size: 19))
                        .foregroundStyle(Theme.navy).frame(width: 36, height: 36)
                        .background(Theme.card).clipShape(Circle())
                }
                .onChange(of: photoItem) { item in
                    guard let item else { return }
                    Task {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let img = UIImage(data: data) {
                            chat.sendPhoto(img, name: session.myName, uid: session.uid)
                        }
                        photoItem = nil
                    }
                }

                Button { showVideo = true } label: {
                    Image(systemName: "video.fill").font(.system(size: 17))
                        .foregroundStyle(Theme.navy).frame(width: 36, height: 36)
                        .background(Theme.card).clipShape(Circle())
                }

                TextField(lang.t2("اكتب رسالة…", "Type a message…"), text: $draft, axis: .vertical)
                    .font(Theme.font(15)).foregroundStyle(Theme.text)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Theme.card).clipShape(Capsule())
                    .lineLimit(1...4)

                if draft.trimmingCharacters(in: .whitespaces).isEmpty {
                    micButton
                } else {
                    Button {
                        chat.sendText(draft, name: session.myName, uid: session.uid)
                        draft = ""; Haptics.tap()
                    } label: {
                        Image(systemName: "arrow.up").font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white).frame(width: 38, height: 38)
                            .background(Theme.gold).clipShape(Circle())
                    }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(Theme.bg)
        }
    }

    // Hold to record; slide up to cancel.
    private var micButton: some View {
        Image(systemName: "mic.fill").font(.system(size: 18))
            .foregroundStyle(.white).frame(width: 38, height: 38)
            .background(Theme.maroon).clipShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if !voice.recording { voice.start(); Haptics.medium() }
                        cancelHint = v.translation.height < -80
                    }
                    .onEnded { v in
                        let cancel = v.translation.height < -80
                        cancelHint = false
                        if cancel { voice.cancel() }
                        else if let (url, dur) = voice.stop() {
                            chat.sendVoice(url, dur: dur, name: session.myName, uid: session.uid)
                        }
                    }
            )
    }

    private var recordingBar: some View {
        HStack(spacing: 12) {
            Circle().fill(Theme.maroon).frame(width: 12, height: 12)
                .opacity(0.5).overlay(Circle().fill(Theme.maroon).frame(width: 12, height: 12).opacity(0.9))
            Text(String(format: "%d:%02d", voice.seconds / 60, voice.seconds % 60))
                .font(Theme.font(15, weight: .bold)).foregroundStyle(Theme.maroon)
            Spacer()
            Text(cancelHint ? lang.t2("أفلت للإلغاء", "Release to cancel")
                            : lang.t2("اسحب لأعلى للإلغاء ⬆", "Slide up to cancel ⬆"))
                .font(Theme.font(12)).foregroundStyle(cancelHint ? Theme.maroon : Theme.muted)
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
        .background(Theme.bg)
    }

    // Identifiable wrappers so .sheet(item:)/.fullScreenCover(item:) work with URLs
    private struct URLBox: Identifiable { let id = UUID(); let url: URL }
    private var sheetURL: Binding<URLBox?> {
        Binding(get: { mediaURL.map { URLBox(url: $0) } }, set: { mediaURL = $0?.url })
    }
    private var lightboxWrap: Binding<URLBox?> {
        Binding(get: { lightbox.map { URLBox(url: $0) } }, set: { lightbox = $0?.url })
    }
    private var reportPresented: Binding<Bool> {
        Binding(get: { reportTarget != nil }, set: { if !$0 { reportTarget = nil } })
    }
}

// MARK: - Message row

private struct MessageRow: View {
    let m: ChatMessage
    let prev: ChatMessage?
    let mine: Bool
    let isAdmin: Bool
    let signed: [String: URL]
    let isRTL: Bool
    let onImage: (URL) -> Void
    let onMedia: (URL) -> Void
    let onDelete: () -> Void
    let onReport: () -> Void

    private var grouped: Bool {
        guard let p = prev, p.uid == m.uid else { return false }
        if let a = p.at, let b = m.at { return abs(b.timeIntervalSince(a)) < 300 }
        return true
    }
    private var time: String {
        guard let d = m.at else { return "" }
        return Fmt.hm.string(from: d)
    }

    var body: some View {
        HStack {
            if mine { Spacer(minLength: 40) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
                if !mine && !grouped {
                    Text(m.name).font(Theme.font(12, weight: .bold)).foregroundStyle(Theme.gold)
                }
                bubble
            }
            if !mine { Spacer(minLength: 40) }
        }
        .padding(.top, grouped ? 1 : 6)
        .contextMenu {
            if isAdmin { Button(role: .destructive, action: onDelete) {
                Label(isRTL ? "حذف" : "Delete", systemImage: "trash") } }
            if !mine { Button(action: onReport) {
                Label(isRTL ? "إبلاغ / حظر" : "Report / Block", systemImage: "flag") } }
        }
    }

    @ViewBuilder private var bubble: some View {
        VStack(alignment: mine ? .trailing : .leading, spacing: 6) {
            media
            if !m.text.isEmpty {
                Text(m.text).font(Theme.font(15))
                    .foregroundStyle(mine ? .white : Theme.text)
                    .multilineTextAlignment(.leading)
            }
            Text(time).font(Theme.font(10))
                .foregroundStyle(mine ? Color.white.opacity(0.7) : Theme.muted)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(mine ? Theme.navy : Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder private var media: some View {
        if let key = m.imageKey, let url = signed[key] {
            imageThumb(url)
        } else if let img = m.image, let url = URL(string: img) {
            imageThumb(url)
        } else if let key = m.audioKey, let url = signed[key] {
            mediaChip(icon: "waveform", label: m.dur.map { "\($0/60):\(String(format: "%02d", $0%60))" } ?? (isRTL ? "رسالة صوتية" : "Voice note"), url: url)
        } else if let key = m.videoKey, let url = signed[key] {
            mediaChip(icon: "play.rectangle.fill", label: isRTL ? "فيديو" : "Video", url: url)
        }
    }

    private func imageThumb(_ url: URL) -> some View {
        CachedImage(url: url) { Rectangle().fill(Theme.muted.opacity(0.2)) }
            .frame(width: 190, height: 190).clipped()
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .onTapGesture { onImage(url) }
    }

    private func mediaChip(icon: String, label: String, url: URL) -> some View {
        Button { onMedia(url) } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 18))
                Text(label).font(Theme.font(13, weight: .bold))
            }
            .foregroundStyle(mine ? .white : Theme.navy)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background((mine ? Color.white : Theme.navy).opacity(0.12))
            .clipShape(Capsule())
        }
    }
}

// MARK: - Media presenters

private struct MediaSheet: View {
    let url: URL
    var body: some View {
        VideoPlayer(player: AVPlayer(url: url)).ignoresSafeArea()
    }
}

private struct ImageLightbox: View {
    let url: URL
    let close: () -> Void
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            AsyncImage(url: url) { img in img.resizable().scaledToFit() } placeholder: {
                ProgressView().tint(.white)
            }
            VStack {
                HStack {
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 30))
                            .foregroundStyle(.white.opacity(0.85))
                    }.padding()
                }
                Spacer()
            }
        }
        .onTapGesture(perform: close)
    }
}
