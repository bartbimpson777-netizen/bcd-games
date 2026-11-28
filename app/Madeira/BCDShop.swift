// SPDX-License-Identifier: GPL-3.0-or-later
// Fork addition (2026-11-28): the Store tab, the Steam and GOG shops in a web view.
// The web view keeps its own cookies: the player signs in once on the store's page.
// The app's saved sign-in tokens are never read or handed to the page.

import SwiftUI
import WebKit

enum BCDShop: String, CaseIterable, Identifiable {
    case steam, gog
    var id: String { rawValue }
    var title: String { self == .steam ? "Steam" : "GOG" }
    var home: URL { URL(string: self == .steam ? "https://store.steampowered.com/" : "https://www.gog.com/")! }
}

/// Holds the page while the player is on another tab.
@MainActor final class BCDShopModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published private(set) var shop = BCDShop.steam
    @Published private(set) var host = ""
    @Published private(set) var loading = false
    @Published private(set) var failed = false
    private var view: WKWebView?
    private var watches: [NSKeyValueObservation] = []

    var web: WKWebView {
        if let view { return view }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let made = WKWebView(frame: .zero, configuration: configuration)
        made.navigationDelegate = self
        made.uiDelegate = self
        made.allowsBackForwardNavigationGestures = true
        watches = [
            made.observe(\.url) { [weak self] web, _ in
                MainActor.assumeIsolated { self?.host = web.url?.host() ?? "" }
            },
            made.observe(\.isLoading) { [weak self] web, _ in
                MainActor.assumeIsolated { self?.loading = web.isLoading }
            },
        ]
        view = made
        made.load(URLRequest(url: shop.home))
        return made
    }

    func open(_ next: BCDShop) {
        shop = next
        failed = false
        view?.load(URLRequest(url: next.home))
    }
    func back() { view?.goBack() }
    func reload() {
        failed = false
        if view?.url == nil { view?.load(URLRequest(url: shop.home)) } else { view?.reload() }
    }
    /// A game gets the page's memory; the cookies stay.
    func release() {
        watches = []
        view?.stopLoading()
        view = nil
    }

    /// Only secure pages: no plain http and no jumps into other apps.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        let scheme = action.request.url?.scheme?.lowercased()
        decisionHandler(scheme == "https" || scheme == "about" ? .allow : .cancel)
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { failed = false }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { failed = true }
    }
    /// Links that ask for a new window open in the same one.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil, action.request.url?.scheme == "https" { webView.load(action.request) }
        return nil
    }
}

private struct BCDShopPage: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> UIView {
        let holder = UIView()
        web.frame = holder.bounds
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        holder.addSubview(web)
        return holder
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

struct BCDShopView: View {
    @ObservedObject var model: BCDShopModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                button("chevron.left", "Back") { model.back() }
                button("arrow.clockwise", "Reload") { model.reload() }
                ForEach(BCDShop.allCases) { shop in
                    Button { model.open(shop) } label: {
                        Text(shop.title)
                            .font(BCDStyle.label(13))
                            .padding(.horizontal, 12).frame(height: 30)
                            .foregroundStyle(model.shop == shop ? BCDStyle.ground : BCDStyle.textSoft)
                            .background { if model.shop == shop { Capsule().fill(BCDStyle.text) } }
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 8)
                if model.loading { ProgressView() }
                // The real address, so a sign-in or payment page can be checked.
                Label(model.host, systemImage: "lock.fill")
                    .font(BCDStyle.label(11)).foregroundStyle(BCDStyle.textSoft).lineLimit(1)
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            if model.failed {
                Text("The page did not load. Check the connection and tap Reload.")
                    .font(BCDStyle.label(13)).foregroundStyle(BCDStyle.amber).padding(8)
            }
            BCDShopPage(web: model.web)
        }
    }

    private func button(_ symbol: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 32, height: 30)
                .background(BCDStyle.surfaceRaised, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}
