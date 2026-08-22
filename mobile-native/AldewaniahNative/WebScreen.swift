//  WebScreen.swift
//  Fallback for screens not yet migrated to native SwiftUI. Loads the live web
//  app (https origin, so phone login/reCAPTCHA works here too) at a given hash
//  route, e.g. WebScreen(route: "chat"). Uses the default persistent data store
//  so a web sign-in sticks across launches.
//
//  Phase 1 note: web screens keep their own web login for now. True single
//  sign-on (native login also authenticates these web screens) is the auth-bridge
//  task we implement once the scaffold builds — likely a small Worker endpoint
//  that mints a Firebase custom token from the native user's verified ID token.

import SwiftUI
import WebKit

struct WebScreen: UIViewRepresentable {
    let route: String   // hash route, e.g. "chat", "sections", "admin"
    private let base = "https://app.aldewaniah.com/"

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()          // persist cookies/localStorage
        config.allowsInlineMediaPlayback = true
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.scrollView.backgroundColor = UIColor(Theme.bg)
        web.isOpaque = false
        web.backgroundColor = UIColor(Theme.bg)
        if let url = URL(string: base + "#" + route) {
            web.load(URLRequest(url: url))
        }
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        // Navigate to the route if it changed (single shared WKWebView per tab).
        let target = base + "#" + route
        if web.url?.absoluteString != target, let url = URL(string: target) {
            web.evaluateJavaScript("location.hash = '\(route)'") { _, err in
                if err != nil { web.load(URLRequest(url: url)) }
            }
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        // Keep navigation inside the web app; open external links in Safari.
        func webView(_ web: WKWebView, decidePolicyFor nav: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if let url = nav.request.url,
               nav.navigationType == .linkActivated,
               !url.absoluteString.hasPrefix("https://app.aldewaniah.com") {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
