//  GalleryView.swift
//  Native group gallery — same Cloudflare R2 media Worker as the web app.
//  GET /list -> { items:[{key,url,type,by}] }; POST /upload; POST /delete {key}
//  All authorized with the Firebase ID token.

import SwiftUI
import Combine
import PhotosUI
import AVKit
import FirebaseAuth

fileprivate struct GalleryItem: Identifiable {
    var id: String { key }
    let key: String
    let url: String
    let type: String
    let by: String
    var isVideo: Bool { type.hasPrefix("video") }
}

@MainActor
fileprivate final class GalleryService: ObservableObject {
    @Published var items: [GalleryItem] = []
    @Published var loading = true
    @Published var uploading = false
    @Published var uploadPct = 0

    static let worker = "https://aldewaniah-media.mulhaqdb.workers.dev"

    private func token() async -> String? {
        await withCheckedContinuation { c in
            guard let u = Auth.auth().currentUser else { return c.resume(returning: nil) }
            u.getIDToken { t, _ in c.resume(returning: t) }
        }
    }

    func load() {
        Task {
            loading = true
            defer { loading = false }
            guard let tk = await token(), let url = URL(string: "\(Self.worker)/list") else { return }
            var req = URLRequest(url: url)
            req.setValue("Bearer \(tk)", forHTTPHeaderField: "Authorization")
            req.cachePolicy = .reloadIgnoringLocalCacheData
            guard let (data, _) = try? await URLSession.shared.data(for: req),
                  let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let raw = j["items"] as? [[String: Any]] else { return }
            items = raw.map { GalleryItem(
                key: $0["key"] as? String ?? UUID().uuidString,
                url: $0["url"] as? String ?? "",
                type: $0["type"] as? String ?? "image",
                by: $0["by"] as? String ?? "") }
        }
    }

    func upload(_ data: Data, mime: String, name: String) {
        Task {
            uploading = true; uploadPct = 0
            defer { uploading = false }
            guard let tk = await token(), let url = URL(string: "\(Self.worker)/upload") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(tk)", forHTTPHeaderField: "Authorization")
            req.setValue(name, forHTTPHeaderField: "X-File-Name")
            req.setValue(mime, forHTTPHeaderField: "X-File-Type")
            _ = try? await URLSession.shared.upload(for: req, from: data)
            load()
        }
    }

    func delete(_ item: GalleryItem) {
        Task {
            guard let tk = await token(), let url = URL(string: "\(Self.worker)/delete") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(tk)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["key": item.key])
            _ = try? await URLSession.shared.data(for: req)
            load()
        }
    }
}

struct GalleryView: View {
    @EnvironmentObject var session: Session
    @EnvironmentObject var lang: Lang
    @StateObject private var svc = GalleryService()
    @State private var pick: PhotosPickerItem?
    @State private var viewer: GalleryItem?
    @State private var loadedOnce = false

    private let cols = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                PhotosPicker(selection: $pick, matching: .any(of: [.images, .videos])) {
                    HStack {
                        Image(systemName: svc.uploading ? "arrow.up.circle" : "square.and.arrow.up")
                        Text(svc.uploading ? lang.t2("جارٍ الرفع…", "Uploading…")
                                            : lang.t2("رفع صورة أو فيديو", "Upload photo or video"))
                    }
                    .font(Theme.font(15, weight: .bold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 13)
                    .background(Theme.navy).clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .disabled(svc.uploading)
                .onChange(of: pick) { item in
                    guard let item else { return }
                    Task {
                        if let data = try? await item.loadTransferable(type: Data.self) {
                            let mime = item.supportedContentTypes.first?.preferredMIMEType ?? "application/octet-stream"
                            let ext = mime.hasPrefix("video") ? "mp4" : "jpg"
                            svc.upload(data, mime: mime, name: "upload.\(ext)")
                        }
                        pick = nil
                    }
                }

                if svc.loading {
                    ProgressView().padding(.top, 30)
                } else if svc.items.isEmpty {
                    Text(lang.t2("لا توجد صور بعد — كن أول من يرفع", "No photos yet — be the first"))
                        .font(Theme.font(14)).foregroundStyle(Theme.muted).padding(.top, 30)
                } else {
                    LazyVGrid(columns: cols, spacing: 6) {
                        ForEach(svc.items) { it in thumb(it).pressable().onTapGesture { viewer = it } }
                    }
                }
            }
            .padding(12)
        }
        .background(Theme.bg)
        .navigationTitle(lang.t2("المعرض", "Gallery"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if !loadedOnce { loadedOnce = true; svc.load() } }
        .refreshable { svc.load() }
        .fullScreenCover(item: $viewer) { it in GalleryViewer(item: it, isAdmin: session.isAdmin,
                                                              onDelete: { svc.delete(it); viewer = nil },
                                                              close: { viewer = nil }) }
    }

    @ViewBuilder
    private func thumb(_ it: GalleryItem) -> some View {
        ZStack {
            if it.isVideo {
                VideoThumb(url: URL(string: it.url))
                Image(systemName: "play.circle.fill").font(.system(size: 30))
                    .foregroundStyle(.white.opacity(0.95)).shadow(radius: 4)
            } else {
                CachedImage(url: URL(string: it.url)) { Rectangle().fill(Theme.muted.opacity(0.15)) }
            }
        }
        .frame(height: 115).frame(maxWidth: .infinity).clipped().clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

private struct GalleryViewer: View {
    let item: GalleryItem
    let isAdmin: Bool
    let onDelete: () -> Void
    let close: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if item.isVideo, let u = URL(string: item.url) {
                VideoPlayer(player: AVPlayer(url: u)).ignoresSafeArea()
            } else {
                AsyncImage(url: URL(string: item.url)) { img in img.resizable().scaledToFit() } placeholder: {
                    ProgressView().tint(.white)
                }
            }
            VStack {
                HStack {
                    if isAdmin {
                        Button(role: .destructive, action: onDelete) {
                            Image(systemName: "trash").font(.system(size: 22)).foregroundStyle(.white)
                        }
                    }
                    Spacer()
                    Button(action: close) {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 30)).foregroundStyle(.white.opacity(0.85))
                    }
                }.padding()
                Spacer()
            }
        }
    }
}
