//  PerfUtils.swift
//  Shared performance helpers: cached DateFormatters (rebuilding them per row was
//  the main source of list jank), an image cache + cached-image view (so photos
//  aren't re-downloaded/re-decoded on every scroll), and an off-main JPEG resizer.

import SwiftUI
import UIKit
import AVFoundation

/// Reused formatters — allocating a DateFormatter per row/frame is expensive.
enum Fmt {
    /// "HH:mm" — locale-independent, safe to share.
    static let hm: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()
    /// "d MMM HH:mm"
    static let dMonthHM: DateFormatter = { let f = DateFormatter(); f.dateFormat = "d MMM HH:mm"; return f }()
    /// "yyyy-MM-dd" fixed (POSIX) — for date keys.
    static let ymd: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f
    }()

    /// A locale-aware formatter for a given pattern, cached per (pattern, locale).
    private static var cache: [String: DateFormatter] = [:]
    static func localized(_ pattern: String, _ localeCode: String) -> DateFormatter {
        let key = pattern + "|" + localeCode
        if let f = cache[key] { return f }
        let f = DateFormatter()
        f.locale = Locale(identifier: localeCode)
        f.dateFormat = pattern
        cache[key] = f
        return f
    }
}

/// In-memory decoded-image cache shared across the app.
enum ImageCache {
    static let shared: NSCache<NSURL, UIImage> = {
        let c = NSCache<NSURL, UIImage>(); c.countLimit = 300; return c
    }()
}

/// A drop-in replacement for AsyncImage that caches the decoded UIImage, so
/// scrolling a list of photos doesn't re-download / re-decode every reappearance.
struct CachedImage<Placeholder: View>: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
            } else {
                placeholder()
            }
        }
        .task(id: url) { await load() }
    }

    private func load() async {
        guard let url else { return }
        if let cached = ImageCache.shared.object(forKey: url as NSURL) { image = cached; return }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let ui = UIImage(data: data) else { return }
        ImageCache.shared.setObject(ui, forKey: url as NSURL)
        image = ui
    }
}

/// A poster frame for a remote video URL, generated once and cached. Shows a dark
/// placeholder until the first frame is ready.
struct VideoThumb: View {
    let url: URL?
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Rectangle().fill(Color.black.opacity(0.65))
            }
        }
        .task(id: url) { await load() }
    }

    private func load() async {
        guard let url else { return }
        let key = ("vthumb:" + url.absoluteString) as NSString
        if let cached = ImageCache.shared.object(forKey: NSURL(string: key as String) ?? (url as NSURL)) {
            image = cached; return
        }
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 400, height: 400)
        let time = CMTime(seconds: 0.1, preferredTimescale: 600)
        if let cg = try? await gen.image(at: time).image {
            let ui = UIImage(cgImage: cg)
            if let k = NSURL(string: key as String) { ImageCache.shared.setObject(ui, forKey: k) }
            image = ui
        }
    }
}

/// Resize + JPEG-encode off the main thread (the encode of a ~1100px image was
/// stalling the UI on every photo send).
func downscaleJPEG(_ image: UIImage, maxDim: CGFloat = 1100, quality: CGFloat = 0.72) async -> Data? {
    await Task.detached(priority: .userInitiated) {
        let s = min(1, maxDim / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * s, height: image.size.height * s)
        let r = UIGraphicsImageRenderer(size: size)
        return r.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            .jpegData(compressionQuality: quality)
    }.value
}
