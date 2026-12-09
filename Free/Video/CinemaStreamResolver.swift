// CinemaStreamResolver.swift —— 播放页 → 直链 的解析器（只给千千/凡客用）。
// 这两个站的选集地址是播放页（HTML + JS 播放器），没有裸 .m3u8。
// 做法：起一个不可见的 WKWebView，加载播放页，等页面里的 <video> 真正拿到
// currentSrc，再取出来交给 AVPlayer。6 个 JSON 源不走这里（它们直接给 m3u8）。
// 超时 12 秒；拿到非流地址或超时都回 nil，由播放器显示错误。
//
// 线程模型：WebView 操作全部在 main，回调统一回 main，不做 actor 隔离
// （避免 @MainActor 类实现 WKNavigationDelegate 时的隔离冲突）。

import Foundation
import WebKit

final class CinemaStreamResolver: NSObject {

    static let shared = CinemaStreamResolver()

    /// 正在解析的任务（同一个页面并发请求时复用，不重复起 WebView）。
    private var running: [String: [(String?) -> Void]] = [:]

    /// 解析播放页拿直链。回调在主线程，最多调一次。
    func resolve(pageURL: String, completion: @escaping (String?) -> Void) {
        // 已经是直链就不用探
        if VideoStreamProbe.isStreamUrl(pageURL) {
            DispatchQueue.main.async { completion(pageURL) }
            return
        }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else {
                completion(nil)
                return
            }
            if self.running[pageURL] != nil {
                self.running[pageURL]?.append(completion)
                return
            }
            self.running[pageURL] = [completion]
            let session = ResolveSession(pageURL: pageURL) { [weak self] url in
                guard let self = self else { return }
                let callbacks = self.running[pageURL] ?? []
                self.running.removeValue(forKey: pageURL)
                for cb in callbacks { cb(url) }
            }
            // 持有 session 直到它自己结束（否则会被立刻释放）
            self.sessions.append(session)
            session.start()
        }
    }

    /// 活着的会话（解析结束自己移除）。
    private var sessions: [ResolveSession] = []

    fileprivate func drop(_ session: ResolveSession) {
        sessions.removeAll { $0 === session }
    }
}

// MARK: - 单次解析会话

private final class ResolveSession: NSObject, WKNavigationDelegate {

    private let pageURL: String
    private let completion: (String?) -> Void
    private var webView: WKWebView?
    private var finished = false
    private var timer: Timer?
    private var attempts = 0
    private var timeoutWork: DispatchWorkItem?

    /// 页面加载完后最多探这么多次（每次 700ms）。
    private static let maxAttempts = 16

    init(pageURL: String, completion: @escaping (String?) -> Void) {
        self.pageURL = pageURL
        self.completion = completion
        super.init()
    }

    func start() {
        guard let url = URL(string: pageURL) else {
            finish(nil)
            return
        }

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        // 不持久化 cookie：探完就扔，不污染主 WebView 的会话
        config.websiteDataStore = .nonPersistent()

        let web = WKWebView(
            frame: CGRect(x: 0, y: 0, width: 390, height: 220),
            configuration: config
        )
        web.navigationDelegate = self
        web.isHidden = true
        web.customUserAgent = CinemaAPI.UA
        webView = web

        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue(CinemaAPI.UA, forHTTPHeaderField: "User-Agent")
        web.load(req)

        // 硬超时 12 秒
        let work = DispatchWorkItem { [weak self] in
            self?.finish(nil)
        }
        timeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: work)
    }

    // MARK: 轮询

    private func startPolling() {
        timer?.invalidate()
        attempts = 0
        timer = Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] t in
            guard let self = self, !self.finished else {
                t.invalidate()
                return
            }
            self.attempts += 1
            if self.attempts > Self.maxAttempts {
                t.invalidate()
                self.finish(nil)
                return
            }
            self.probeOnce()
        }
    }

    private func probeOnce() {
        guard let web = webView else { return }
        web.evaluateJavaScript(WebJS.streamProbeJS) { [weak self] value, _ in
            guard let self = self, !self.finished else { return }
            guard let raw = value as? String else { return }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, VideoStreamProbe.isStreamUrl(trimmed) else { return }
            self.finish(trimmed)
        }
    }

    // MARK: 收尾

    private func finish(_ url: String?) {
        guard !finished else { return }
        finished = true
        timer?.invalidate()
        timer = nil
        timeoutWork?.cancel()
        timeoutWork = nil
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView = nil
        CinemaStreamResolver.shared.drop(self)
        completion(url)
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // 加载完先探一次，再开始轮询
        probeOnce()
        startPolling()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        // 子资源失败不算致命，继续轮询（很多站有 404 的广告脚本）
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        // 主文档都没加载成功才放弃
        let code = (error as NSError).code
        if code == NSURLErrorTimedOut || code == NSURLErrorCannotFindHost
            || code == NSURLErrorCannotConnectToHost || code == NSURLErrorNotConnectedToInternet {
            finish(nil)
        }
    }
}
