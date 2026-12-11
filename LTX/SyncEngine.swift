import Foundation
import WebKit
import SwiftUI

// MARK: - 采集引擎：在 WKWebView 里过验证，再用页面内的同一套加密客户端拉全量

struct PageResponse: Codable {
    var total: Int?
    var offset: Int?
    var limit: Int?
    var updated_at: Int64?
    var statusCounts: [String: Int]?
    var actors: [NameCount]?
    var actorTotals: [NameCount]?
    var genreTotals: [NameCount]?
    var genres: [String: [String]]?
    var makerCounts: [String: Int]?
    var avatars: [String: String]?
    var items: [WorkItem]?
}

@MainActor
final class SyncEngine: NSObject, ObservableObject {
    @Published var status: String = "正在打开源站…"
    @Published var progress: Double = 0
    @Published var verified: Bool = false
    @Published var running: Bool = false
    @Published var finished: Bool = false
    @Published var errorText: String?
    @Published var pageInfo: String = ""

    private var pollTask: Task<Void, Never>?
    private var syncTask: Task<Void, Never>?

    static let home = URL(string: "https://ltxlib.dpdns.org/")!

    /// WKWebView 必须在主线程创建，所以做成惰性属性（首次访问发生在 SwiftUI 主线程）
    lazy var webView: WKWebView = {
        let cfg = WKWebViewConfiguration()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        cfg.websiteDataStore = .default()
        cfg.allowsInlineMediaPlayback = true
        let w = WKWebView(frame: .zero, configuration: cfg)
        w.navigationDelegate = self
        w.allowsBackForwardNavigationGestures = true
        if #available(iOS 16.4, *) { w.isInspectable = true }
        return w
    }()

    nonisolated override init() {
        super.init()
    }

    func load() {
        status = "正在打开源站，请在页面点『已满 18 岁，同意进入』"
        webView.load(URLRequest(url: Self.home))
        startPolling()
    }

    func reload() {
        stopAll()
        errorText = nil
        finished = false
        progress = 0
        verified = false
        load()
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            guard let self else { return }
            for _ in 0..<120 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                let n = await self.probeCards()
                if n > 0 {
                    self.verified = true
                    self.status = "验证通过，可以开始同步"
                    _ = try? await self.webView.evaluateJavaScript(Self.collectorSource())
                    return
                }
                self.status = "等待人机验证…（在页面上同意进入后会自动继续）"
            }
            self.status = "验证超时，可点重新加载再试"
        }
    }

    private func probeCards() async -> Int {
        await withCheckedContinuation { (cont: CheckedContinuation<Int, Never>) in
            webView.evaluateJavaScript("document.querySelectorAll('[data-code]').length") { v, _ in
                cont.resume(returning: (v as? NSNumber)?.intValue ?? 0)
            }
        }
    }

    static func collectorSource() -> String {
        if let url = Bundle.main.url(forResource: "collector", withExtension: "js"),
           let s = try? String(contentsOf: url, encoding: .utf8) {
            return s
        }
        return ""
    }

    // MARK: 同步

    func startSync() {
        guard !running, verified else { return }
        running = true
        errorText = nil
        finished = false
        progress = 0
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            guard let self else { return }
            do {
                // 再注入一次，确保页面内采集器就绪（SPA 重载后可能丢失）
                _ = try? await self.webView.evaluateJavaScript(Self.collectorSource())
                try await self.runSync()
            } catch {
                self.errorText = (error as NSError).localizedDescription
                self.status = "同步失败"
            }
            self.running = false
        }
    }

    private func fetchPage(offset: Int, limit: Int) async throws -> PageResponse {
        let any = try await webView.callAsyncJavaScript(
            "return await window.__ltx.fetchPage(offset, limit)",
            arguments: ["offset": offset, "limit": limit],
            in: nil,
            contentWorld: .page
        )
        guard let text = any as? String, let data = text.data(using: .utf8) else {
            throw NSError(domain: "LTX", code: 1, userInfo: [NSLocalizedDescriptionKey: "页面返回数据为空"])
        }
        return try JSONDecoder().decode(PageResponse.self, from: data)
    }

    private func runSync() async throws {
        let limit = 100
        var items: [WorkItem] = []
        var meta = Meta()
        var total = 0
        var offset = 0

        while true {
            var page: PageResponse?
            var lastErr: String = ""
            for attempt in 0..<4 {
                do {
                    page = try await fetchPage(offset: offset, limit: limit)
                    break
                } catch {
                    lastErr = (error as NSError).localizedDescription
                    let wait = 4.0 * Double(attempt + 1)
                    status = "第 \(offset / limit + 1) 页失败，\(Int(wait)) 秒后重试…"
                    try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                }
            }
            guard let p = page else { throw NSError(domain: "LTX", code: 2, userInfo: [NSLocalizedDescriptionKey: lastErr]) }

            total = p.total ?? total
            if meta.genres == nil {
                meta.total = p.total
                meta.updated_at = p.updated_at
                meta.statusCounts = p.statusCounts
                meta.actors = p.actors
                meta.genreTotals = p.genreTotals
                meta.genres = p.genres
                meta.makerCounts = p.makerCounts
                meta.avatars = p.avatars
            }
            items.append(contentsOf: p.items ?? [])
            let got = p.items?.count ?? 0
            offset += got
            progress = total > 0 ? min(1, Double(items.count) / Double(total)) : 0
            status = "已拉取 \(items.count)/\(total > 0 ? String(total) : "?") 部"
            pageInfo = "第 \(offset / limit) 页"
            if got < limit || (total > 0 && offset >= total) { break }
            try? await Task.sleep(nanoseconds: 1_600_000_000)
        }

        // 去重
        var seen = Set<String>()
        var unique: [WorkItem] = []
        for it in items where !seen.contains(it.code) {
            seen.insert(it.code)
            unique.append(it)
        }
        unique.sort { ($0.added_at ?? 0) > ($1.added_at ?? 0) }

        meta.total = total > 0 ? total : unique.count
        if meta.updated_at == nil { meta.updated_at = Int64(Date().timeIntervalSince1970 * 1000) }

        try Store.shared.save(items: unique, meta: meta)

        status = "同步完成：\(unique.count) 部"
        progress = 1
        finished = true
    }

    func stopAll() {
        pollTask?.cancel()
        syncTask?.cancel()
        syncTask = nil
    }
}

extension SyncEngine: WKNavigationDelegate {
    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            if !self.verified { self.status = "页面已加载，请在页面上点击『已满 18 岁，同意进入』" }
        }
    }
    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let msg = error.localizedDescription
        Task { @MainActor in self.status = "页面加载失败：\(msg)" }
    }
}

// MARK: - WKWebView 的 SwiftUI 包装

struct WebViewBox: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
