// WebEngine —— 共享 WKWebView 封装（照 MainActivity + SafeWebViewClient +
// PlayerHelper + PlayerChromeClient + NativeBridge 搬运）
// 全 App 只有一个 WKWebView（复刻安卓单个共享 WebView），由 AppStore 持有，
// FreeWebView 只负责把它挂进 SwiftUI 层级。
//
// iOS 与安卓的差异（有注释处为准）：
// - iOS 没有 mixed content 开关，WKWebView 默认行为即可；
// - iOS 没有 WebView.pauseTimers()：pauseTimers() 的等价物是 JS 停掉全部
//   video（pauseAllVideos）并记 timersPaused 标志；
// - iOS 没有 shouldInterceptRequest：广告拦截分两层——WKContentRuleList
//  （AdBlocker.buildContentBlockerJSON，启动时编译挂载）+ decidePolicyFor
//   拦顶层导航到广告域；
// - 图片防盗链没有网络层等价物：由 WebJS.hookJS 的 fixBrokenImage +
//   referrerPolicy=no-referrer 注入实现（见 WebJS.swift）；
// - iOS 没有 onShowCustomView：站内全屏按钮的点击经 hook 的 touchstart
//   上报 requestNativeFullscreen（与安卓同一路）；WKWebView 自身的全屏
//   呈现 iOS 不提供拦截回调，见 maybeLaunchNativePlayer 注释；
// - 画中画：allowsPictureInPictureMediaPlayback=false，是否允许画中画由
//   播放器层控制（用户规则：视频不后台播、不画中画）。

import Foundation
import UIKit
import WebKit

final class WebEngine: NSObject, ObservableObject {

    // MARK: - 共享 WebView

    let webView: WKWebView

    // MARK: - 发布的状态

    @Published var currentURL: String = ""
    @Published var pageTitle: String = ""
    @Published var scrollY: Int = 0
    @Published var loadFailed: Bool = false
    @Published var loadErrorMessage: String = ""

    // MARK: - 回调（由模块 A 的 AppStore 在 init 里接上，名字一字不差）

    /// 页面加载完成（url, title）。
    var onPageFinished: ((String, String?) -> Void)?
    /// 加载失败（url, error）。
    var onLoadError: ((String, String) -> Void)?
    /// 收到完整原生播放器请求才回调（流探测与下一集探测由这里完成）。
    var onNativePlayerRequest: ((NativePlayerRequest) -> Void)?
    /// 自动登录是否允许（url 含 /login 且是影视站时由 AppStore 返回 true）。
    var autoLoginAllowed: ((String) -> Bool)?
    /// 当前是不是影视分区。
    var isMovieSection: () -> Bool = { false }

    // MARK: - 内部状态

    /// 当前页地址（UI 线程记，拦截判定只读它，不调 webView.url——
    /// 复刻 SafeWebViewClient 的 currentPageUrl 规则）。
    private(set) var currentPageURL: String = ""

    /// 当前页是不是游戏页 / 漫画页（load / onPageFinished 时按 URL 设置，
    /// decidePolicyFor 只读这两个布尔值；复刻 AppConfig.gamePage/mangaPage）。
    private var gamePage = false
    private var mangaPage = false

    /// 氛围色网页染色状态（AppStore 同步过来）：开关 + 当前颜色 hex。
    /// 每页加载完 handlePageFinished 按这里重上色；开关/颜色变化时 AppStore
    /// 调 applyAmbienceTintNow() 立即更新当前页。
    var ambienceTintEnabled = false
    var ambienceTintHex = "#00E5FF"

    /// hook 上报的播放器状态（复刻 PlayerHelper 的 jsFullscreen /
    /// videoActive / videoPlaying，供手势门控用）。
    private(set) var jsFullscreen = false
    private(set) var videoActive = false
    private(set) var videoPlaying = false

    /// 原生播放器门控（复刻 MainActivity.nativeLaunchPending /
    /// nativePlayerActive：两路异步探测可能同时找到同一条流，只开一个）。
    private var nativeLaunchPending = false
    private var nativePlayerActive = false

    /// 上次开原生播放器的流地址（退出全屏后 seekWebVideoToNativeResume 用）。
    private var lastNativeStreamURL = ""

    /// pauseTimers 的 iOS 等价物标志（见文件头注释）。
    private(set) var timersPaused = false

    private var pendingRestoreScrollY = 0
    private var pendingRestoreURL = ""

    private var contentRuleList: WKContentRuleList?

    /// 键盘通知观察者（AppState 同款 block 写法）：键盘弹起时给 WebView
    /// 底部留出键盘高度，免得网页里的输入框被键盘盖住（owlook 搜索，
    /// 5f04be9 的 JS scrollIntoView 在真机上没生效——没调 contentInset 时
    /// scrollIntoView 的“中间”是含键盘区的整页中间，仍可能落在键盘后；
    /// 原生 contentInset 是标准做法，与 JS 互补）。
    private var keyboardShowObserver: NSObjectProtocol?
    private var keyboardHideObserver: NSObjectProtocol?

    // MARK: - 初始化

    override init() {
        let configuration = WKWebViewConfiguration()
        // JavaScript 开启（iOS 14+ 用 WKWebpagePreferences）。
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        // mediaPlaybackRequiresUserAction=false：视频可自动播。
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.allowsInlineMediaPlayback = true
        // 画中画由播放器层控制，这里不开。
        configuration.allowsPictureInPictureMediaPlayback = false
        // 安卓 UA 是原 UA + " MoonTV/1.1.7"；iOS 用 applicationNameForUserAgent 追加。
        configuration.applicationNameForUserAgent = "MoonTV/1.1.7"
        // iOS 没有 mixed content 开关，WKWebView 默认行为即可。

        let contentController = WKUserContentController()
        configuration.userContentController = contentController
        // MoonTV 自动登录常驻监听：登录页是 Next.js SPA，跳 /login 常是
        // 客户端路由（不触发 didFinish，handlePageFinished 里的 autoLoginJS
        // 跑不到），靠 MutationObserver 盯密码框（只在 moontv 域名 + /login 生效）。
        if !Secrets.autoLoginPassword.isEmpty {
            let loginObserver = WKUserScript(source: WebJS.autoLoginObserverJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true)
            contentController.addUserScript(loginObserver)
        }
        // 通用网页修复：被拦图床（*.cdndm5.com / public.komiic.com）经
        // images.weserv.nl 绕过 + 输入框获焦时滚到可视区（键盘不挡输入框）。
        // forMainFrameOnly=false：iframe 里的图和输入框也覆盖；与 MoonTV
        // 登录监听互不干扰（各管各的域名/元素）。
        let webFix = WKUserScript(source: WebJS.blockedImageProxyJS, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        contentController.addUserScript(webFix)

        self.webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        contentController.add(self, name: "moonTVNative")

        // 键盘弹起/收起：调 WebView 滚动区的底部留白（MineView 同款通知名，
        // 键盘高度取 keyboardFrameEndUserInfoKey）。
        keyboardShowObserver = NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self = self else { return }
            if let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
                let height = frame.height
                self.webView.scrollView.contentInset.bottom = height
                self.webView.scrollView.verticalScrollIndicatorInsets.bottom = height
            }
        }
        keyboardHideObserver = NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.webView.scrollView.contentInset.bottom = 0
            self?.webView.scrollView.verticalScrollIndicatorInsets.bottom = 0
        }

        // 广告拦截第 ① 层：编译 WKContentRuleList 并挂载。
        let json = AdBlocker.buildContentBlockerJSON()
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "FreeAdBlock",
            encodedContentRuleList: json
        ) { [weak self] list, _ in
            guard let self = self, let list = list else { return }
            self.contentRuleList = list
            self.webView.configuration.userContentController.add(list)
        }
    }

    deinit {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "moonTVNative")
        if let list = contentRuleList {
            webView.configuration.userContentController.remove(list)
        }
        if let keyboardShowObserver = keyboardShowObserver {
            NotificationCenter.default.removeObserver(keyboardShowObserver)
        }
        if let keyboardHideObserver = keyboardHideObserver {
            NotificationCenter.default.removeObserver(keyboardHideObserver)
        }
    }

    // MARK: - 对外方法

    /// 加载地址；restoreScrollY>0 时加载完 300ms 后滚回该位置
    /// （URL 不一致不滚；复刻 MainActivity.onPageFinished 的恢复逻辑）。
    func load(_ url: String, restoreScrollY: Int = 0) {
        guard let nsURL = URL(string: url) else {
            loadFailed = true
            loadErrorMessage = "网址不对，请检查"
            onLoadError?(url, loadErrorMessage)
            return
        }
        pendingRestoreScrollY = restoreScrollY
        pendingRestoreURL = url
        loadFailed = false
        loadErrorMessage = ""
        currentPageURL = url
        currentURL = url
        gamePage = HostPolicy.isGameUrl(url)
        mangaPage = HostPolicy.isMangaUrl(url)
        webView.load(URLRequest(url: nsURL))
    }

    /// 执行 JS；结果是字符串时原样回，数字转字符串，其余回 nil。
    func evaluateJS(_ js: String, completion: ((String?) -> Void)? = nil) {
        evaluateJSRaw(js) { result in
            if let text = result as? String {
                completion?(text)
            } else if let number = result as? NSNumber {
                completion?(number.stringValue)
            } else {
                completion?(nil)
            }
        }
    }

    /// 执行 JS，返回原始结果（供内部需要数字/布尔结果的地方用）。
    private func evaluateJSRaw(_ js: String, completion: ((Any?) -> Void)? = nil) {
        webView.evaluateJavaScript(js) { result, _ in
            completion?(result)
        }
    }

    /// 氛围色网页染色（B2）：按 ambienceTintEnabled/ambienceTintHex 给当前页
    /// 上色或摘罩。开：盖一层 0.06 透明度的氛围色（不挡点击，全屏视频时
    /// JS 自己隐藏）；关：摘掉。颜色变化时重新调用即更新同一层。
    func applyAmbienceTintNow() {
        if ambienceTintEnabled {
            evaluateJS(WebJS.ambienceTintJS(hex: ambienceTintHex), completion: nil)
        } else {
            evaluateJS(WebJS.ambienceTintRemoveJS, completion: nil)
        }
    }

    /// 网页能不能后退（只判断，不执行；左边缘右滑手势预判去向用）。
    var canGoBack: Bool { webView.canGoBack }

    /// 后退栈顶（按返回会去到的上一页地址）：分区共用一个 WebView，
    /// 进分区会把上个分区的地址压进历史栈；AppStore 用它拦跨分区后退。
    var backItemURL: String? { webView.backForwardList.backItem?.url.absoluteString }

    /// 后退；能退返回 true（复刻安卓返回键先调 webView.goBack 的逻辑）。
    @discardableResult
    func goBack() -> Bool {
        if webView.canGoBack {
            webView.goBack()
            return true
        }
        return false
    }

    func reload() {
        webView.reload()
    }

    /// iOS 没有 pauseTimers：等价物是 JS 停掉全部 video 并记 timersPaused
    /// 标志（回分区页时 resumeTimers() 清标志；视频由用户点播恢复）。
    func pauseTimers() {
        timersPaused = true
        pauseAllVideos()
    }

    func resumeTimers() {
        timersPaused = false
    }

    /// 停掉页面里所有 video（PlayerHelper.pauseAllVideos）。
    func pauseAllVideos() {
        webView.evaluateJavaScript(WebJS.pauseAllVideosJS, completionHandler: nil)
    }

    /// 退出网页全屏（MainActivity.exitWebFullscreen）：
    /// 先走 exitFullscreenJS，500ms 后还没退就走 forceExitFullscreenJS 硬退。
    func exitWebFullscreen() {
        webView.evaluateJavaScript(WebJS.exitFullscreenJS, completionHandler: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.webView.evaluateJavaScript(WebJS.forceExitFullscreenJS, completionHandler: nil)
        }
    }

    /// 从全屏回来：把网页里暂停的 video 拨到原生播放器退出的位置
    /// （MainActivity.seekWebVideoToNativeResume；断点 <=5 秒不拨）。
    func seekWebVideoToNativeResume() {
        guard !lastNativeStreamURL.isEmpty else { return }
        let ms = NativeResumeStore.resumeMs(for: lastNativeStreamURL)
        guard ms > 5000 else { return }
        webView.evaluateJavaScript(WebJS.seekWebVideoJS(ms: ms), completionHandler: nil)
    }

    /// 原生播放器已关闭（由 AppStore 在播放器返回时调，复刻
    /// MainActivity.onActivityResult 里 nativePlayerActive=false）。
    func noteNativePlayerClosed() {
        nativePlayerActive = false
        seekWebVideoToNativeResume()
        exitWebFullscreen()
    }

    /// 网页播放的进度保存（MainActivity.saveWebVideoProgress）：
    /// 只在影视分区读正在播的 video，记进 last_src/pos/dur 与 last_page。
    func saveWebVideoProgress() {
        guard isMovieSection() else { return }
        let pageURL = currentPageURL
        evaluateJS(WebJS.webVideoProgressJS) { result in
            guard let raw = result, !raw.isEmpty else { return }
            let parts = raw.split(separator: "|").map(String.init)
            guard parts.count >= 3 else { return }
            let t = Float(parts[0]) ?? 0
            let d = Float(parts[1]) ?? 0
            let src = parts[2]
            if !src.isEmpty && t > 1 {
                UserDefaults.standard.set(src, forKey: "last_src")
                UserDefaults.standard.set(t, forKey: "last_pos")
                UserDefaults.standard.set(d, forKey: "last_dur")
                if !pageURL.isEmpty {
                    UserDefaults.standard.set(pageURL, forKey: "last_page")
                }
            }
        }
    }

    // MARK: - 播放器状态（PlayerHelper.isPlayerActive / isGestureActive）

    /// 只有视频真的在播/全屏时才为真（手势与 D-pad 门控用）。
    var isPlayerActive: Bool {
        jsFullscreen || videoActive
    }

    /// 手势接管判定：视频要在播才接管竖滑；暂停后不接管，滑页面就是滚动。
    var isGestureActive: Bool {
        (jsFullscreen && videoPlaying) || (videoActive && videoPlaying)
    }

    // MARK: - 原生播放器发起

    /// 收到 setPlayerFullscreen(true) / setWebFullscreen(true) /
    /// requestNativeFullscreen 时调：只在影视分区、且没有正在开的播放器时
    /// 探流；拿到流才开，拿不到留在站内全屏（不兜底）。
    private func maybeLaunchNativePlayer() {
        guard isMovieSection() else { return }
        guard !nativePlayerActive, !nativeLaunchPending else { return }
        nativeLaunchPending = true
        VideoStreamProbe.resolveFullscreenStream(engine: self) { [weak self] stream in
            guard let self = self else { return }
            guard !stream.isEmpty else {
                // 流拿不到，留在站内全屏里，不开播放器。
                self.nativeLaunchPending = false
                return
            }
            self.launchNativePlayer(streamURL: stream)
        }
    }

    /// 开原生播放器（MainActivity.launchNativePlayer）：
    /// 先停网页视频（免得两边同时出声），先让页面退出真全屏（免得站内
    /// 播放器还以为在全屏，下个视频点全屏就不发请求），再读网页视频
    /// 现在真正播到的位置写进原生断点，最后预取下一集地址再回调。
    /// 两路异步探测可能同时找到同一条流，nativeLaunchPending 门控只开一个。
    private func launchNativePlayer(streamURL: String) {
        pauseAllVideos()
        // 先让页面真正退出全屏（安卓 handleShowCustomView 同款处理）。
        webView.evaluateJavaScript(
            "(function(){try{if(document.exitFullscreen)document.exitFullscreen();}catch(e){}})();",
            completionHandler: nil
        )
        let pageURL = currentPageURL.isEmpty ? currentURL : currentPageURL
        let referer = pageURL
        let title = pageTitle

        var posFired = false
        let proceed: (Int64) -> Void = { [weak self] liveMs in
            guard let self = self, !posFired else { return }
            posFired = true
            self.seedNativeResume(streamURL: streamURL, liveMs: liveMs)
            var nextFired = false
            let launchWithNext: (String?) -> Void = { [weak self] nextURL in
                guard let self = self, !nextFired else { return }
                nextFired = true
                self.nativeLaunchPending = false
                self.nativePlayerActive = true
                self.lastNativeStreamURL = streamURL
                let request = NativePlayerRequest(
                    streamURL: streamURL,
                    pageURL: pageURL,
                    title: title,
                    nextPageURL: nextURL,
                    referer: referer
                )
                self.onNativePlayerRequest?(request)
            }
            VideoStreamProbe.probeNextEpisode(engine: self, completion: launchWithNext)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                launchWithNext(nil)
            }
        }

        evaluateJSRaw(WebJS.livePositionJS) { result in
            let ms: Int64
            if let number = result as? NSNumber {
                ms = number.int64Value
            } else if let text = result as? String {
                ms = Int64(text) ?? -1
            } else {
                ms = -1
            }
            proceed(ms)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            proceed(-1)
        }
    }

    /// 把进全屏时的位置写进原生断点（MainActivity.seedNativeResume）：
    /// liveMs>5 秒直接写盖掉旧断点；读不到现位置时用存下来的网页进度兜底，
    /// 只在原生断点没有时写，免得旧进度盖掉新断点。
    private func seedNativeResume(streamURL: String, liveMs: Int64) {
        let key = NativeResumeStore.keyFor(streamURL)
        if liveMs > 5000 {
            UserDefaults.standard.set(String(liveMs), forKey: key)
            return
        }
        let existing = NativeResumeStore.resumeMs(for: streamURL)
        if existing > 0 { return }
        let webSrc = UserDefaults.standard.string(forKey: "last_src") ?? ""
        let webPos = UserDefaults.standard.float(forKey: "last_pos")
        if webSrc == streamURL && webPos > 5 {
            UserDefaults.standard.set(String(Int64(webPos * 1000)), forKey: key)
        }
    }

    /// 执行一次滚动恢复：JS 滚窗口 + 内层滚动容器，Native 再拨一下 scrollView。
    private func applyScrollRestore(y: Int) {
        webView.evaluateJavaScript(WebJS.scrollRestoreJS(y: y), completionHandler: nil)
        webView.scrollView.setContentOffset(CGPoint(x: 0, y: CGFloat(y)), animated: false)
    }

    // MARK: - 页面完成处理

    private func handlePageFinished(url: String) {
        let title = webView.title
        pageTitle = title ?? ""
        currentPageURL = url
        currentURL = url
        gamePage = HostPolicy.isGameUrl(url)
        mangaPage = HostPolicy.isMangaUrl(url)

        // 注入 hook；漫画页才注 mangaPopupFix（按 isMangaUrl 判定）。
        // 只对可信站点注入（复刻 PlayerHelper.inject 的 isTrusted 门）。
        if HostPolicy.isTrusted(url: url) {
            webView.evaluateJavaScript(WebJS.hookJS, completionHandler: nil)
            if mangaPage {
                webView.evaluateJavaScript(WebJS.mangaPopupFixJS, completionHandler: nil)
            }
        }
        // 500ms scroll 上报（安卓是 setOnScrollChangeListener，见 WebJS.scrollWatchJS）。
        webView.evaluateJavaScript(WebJS.scrollWatchJS, completionHandler: nil)

        // 氛围色网页染色（B2）：每页加载完按当前开关重上色；关了就摘掉。
        applyAmbienceTintNow()

        // 恢复滚动位置：300ms 后、URL 没变才滚（复刻 onPageFinished）。
        // 补滚一次：章节页广告/图片后加载会把内容撑高，300ms 那下可能
        // 滚不到位；1.5 秒后页面还在顶部附近（用户没自己动）就再滚一次
        //（2026-11-24 小说进度“一下可以一下不可以”的修法之一）。
        if pendingRestoreScrollY > 0 {
            let y = pendingRestoreScrollY
            let loadedURL = url
            pendingRestoreScrollY = 0
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self = self else { return }
                if !Self.sameURL(self.currentPageURL, loadedURL) { return }
                self.applyScrollRestore(y: y)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                    guard let self = self else { return }
                    if !Self.sameURL(self.currentPageURL, loadedURL) { return }
                    // 用户正在拖动/惯性滚动时不补滚，免得跟手指抢位置。
                    if self.webView.scrollView.isDragging || self.webView.scrollView.isDecelerating { return }
                    self.evaluateJS(WebJS.currentScrollJS) { current in
                        guard let current = current, let cur = Int(current), cur < 100, y > 200 else { return }
                        self.applyScrollRestore(y: y)
                    }
                }
            }
        }

        // 自动登录：mode 由 AppStore 通过 autoLoginAllowed 判定
        // （url 含 /login 且是影视站），密码用 Secrets.autoLoginPassword。
        if autoLoginAllowed?(url) == true && !Secrets.autoLoginPassword.isEmpty {
            webView.evaluateJavaScript(WebJS.autoLoginJS, completionHandler: nil)
        }

        onPageFinished?(url, title)
    }

    /// 两地址是否同一页：去尾斜杠比对（复刻 MainActivity.sameUrl）。
    static func sameURL(_ a: String?, _ b: String) -> Bool {
        guard let a = a, !a.isEmpty else { return false }
        return a.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/").union(.whitespacesAndNewlines))
            == b.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/").union(.whitespacesAndNewlines))
    }

    // MARK: - 顶层导航判定（SafeWebViewClient.handleUrl）

    /// 返回 true 表示 WebEngine 自己处理了（取消本次导航），
    /// false 表示放行给 WKWebView。
    private func handleURL(_ urlString: String, isMainFrame: Bool) -> Bool {
        if urlString.hasPrefix("about:") || urlString.hasPrefix("data:")
            || urlString.hasPrefix("blob:") || urlString.hasPrefix("javascript:") {
            return false
        }
        if urlString.hasPrefix("http://") || urlString.hasPrefix("https://") {
            // 游戏/漫画页跳广告域名直接取消（吞掉，不进 WebView 也不抛外部浏览器）。
            if (gamePage || mangaPage) && AdBlocker.isAdUrl(urlString) {
                return true
            }
            // 同域广告路径那层仍由这里兜底（content blocker 写不进排除条件）。
            if (gamePage || mangaPage) && AdBlocker.isSameDomainAdUrl(urlString) && !isMainFrame {
                return true
            }
            if HostPolicy.isTrusted(url: urlString) { return false }
            // 不可信链接：主框架交给外部浏览器；子框架直接取消，不抛外部。
            if isMainFrame {
                openExternally(urlString)
            }
            return true
        }
        // 其余 scheme：主框架交给外部浏览器，子框架取消。
        if isMainFrame {
            openExternally(urlString)
        }
        return true
    }

    private func openExternally(_ urlString: String) {
        guard let url = URL(string: urlString),
              UIApplication.shared.canOpenURL(url) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    private func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            if let window = scene.windows.first(where: { $0.isKeyWindow }) {
                var top = window.rootViewController
                while let presented = top?.presentedViewController {
                    top = presented
                }
                return top
            }
        }
        return nil
    }
}

// MARK: - WKNavigationDelegate

extension WebEngine: WKNavigationDelegate {

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        let urlString = url.absoluteString
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        if isMainFrame {
            currentPageURL = urlString
            currentURL = urlString
            gamePage = HostPolicy.isGameUrl(urlString)
            mangaPage = HostPolicy.isMangaUrl(urlString)
        }
        if handleURL(urlString, isMainFrame: isMainFrame) {
            decisionHandler(.cancel)
        } else {
            decisionHandler(.allow)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        // 主框架 HTTP 错误 >=400 才报加载失败；但 403 且 URL 属于任一分区时不报
        // （那是站点的 JS 门禁页，不是加载失败）。复刻 onReceivedHttpError。
        if navigationResponse.isForMainFrame,
           let httpResponse = navigationResponse.response as? HTTPURLResponse {
            let code = httpResponse.statusCode
            if code >= 400 {
                let urlString = navigationResponse.response.url?.absoluteString ?? currentPageURL
                if code == 403 && (HostPolicy.isMangaUrl(urlString)
                    || HostPolicy.isVideoUrl(urlString)
                    || HostPolicy.isNovelUrl(urlString)
                    || HostPolicy.isGameUrl(urlString)) {
                    // 不报，继续加载。
                } else {
                    loadFailed = true
                    loadErrorMessage = "HTTP \(code)"
                    onLoadError?(urlString, loadErrorMessage)
                }
            }
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if let url = webView.url?.absoluteString {
            currentPageURL = url
            currentURL = url
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let url = webView.url?.absoluteString ?? currentPageURL
        // 已报加载失败的不在这里清掉（复刻 onPageFinished 的 if (!loadFailed) hideError())。
        if !loadFailed {
            loadErrorMessage = ""
        }
        handlePageFinished(url: url)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let nsError = error as NSError
        // 用户取消/重复导航不算失败。
        if nsError.code == NSURLErrorCancelled { return }
        let url = webView.url?.absoluteString ?? currentPageURL
        loadFailed = true
        loadErrorMessage = error.localizedDescription
        onLoadError?(url, loadErrorMessage)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        let url = webView.url?.absoluteString ?? currentPageURL
        loadFailed = true
        loadErrorMessage = error.localizedDescription
        onLoadError?(url, loadErrorMessage)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // 内容进程被系统杀掉：重新加载当前页（安卓无此回调，iOS 常规恢复）。
        webView.reload()
    }
}

// MARK: - WKUIDelegate（PlayerChromeClient 的对应物）

extension WebEngine: WKUIDelegate {

    /// 新窗口请求（target=_blank / window.open）：漫画页由 mangaPopupFixJS
    /// 改成本页打开；小说等其他页没有这个 JS，旧写法直接返回 nil 会导致
    /// 点小说章节链接完全没反应（2026-11-19 用户报小说区点看小说没反应）。
    /// 改成：广告地址仍吞掉；可信站点的地址在本页打开（与 decidePolicyFor
    /// 的放行口径一致）；不可信地址不加载、不另开窗口。
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = navigationAction.request.url else { return nil }
        let urlString = url.absoluteString
        if AdBlocker.isAdUrl(urlString) || AdBlocker.isSameDomainAdUrl(urlString) { return nil }
        if HostPolicy.isTrusted(url: urlString) {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: "提示", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler() })
        topViewController()?.present(alert, animated: true, completion: nil)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: "提示", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        topViewController()?.present(alert, animated: true, completion: nil)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let alert = UIAlertController(title: "提示", message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
            completionHandler(alert.textFields?.first?.text)
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
        topViewController()?.present(alert, animated: true, completion: nil)
    }
}

// MARK: - WKScriptMessageHandler（NativeBridge 的对应物：名字 "moonTVNative"）

extension WebEngine: WKScriptMessageHandler {

    /// 消息格式（WebJS.hookJS / scrollWatchJS 发来的）：
    /// {type:'setPlayerFullscreen'|'setVideoActive'|'setVideoPlaying'|
    ///  'setWebFullscreen'|'requestNativeFullscreen', value:Bool}
    /// {type:'onProgress', value:{current:Double, duration:Double, src:String}}
    /// {type:'scrollY', value:Int}
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "moonTVNative",
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }
        switch type {
        case "setPlayerFullscreen":
            jsFullscreen = (body["value"] as? Bool) ?? false
            if jsFullscreen { maybeLaunchNativePlayer() }
        case "setVideoActive":
            videoActive = (body["value"] as? Bool) ?? false
        case "setVideoPlaying":
            videoPlaying = (body["value"] as? Bool) ?? false
        case "setWebFullscreen":
            if (body["value"] as? Bool) == true { maybeLaunchNativePlayer() }
        case "requestNativeFullscreen":
            maybeLaunchNativePlayer()
        case "onProgress":
            // 复刻 NativeBridge.onProgress：有 src 就存进度。
            if let value = body["value"] as? [String: Any] {
                let src = value["src"] as? String ?? ""
                if !src.isEmpty {
                    let current = (value["current"] as? NSNumber)?.floatValue ?? 0
                    let duration = (value["duration"] as? NSNumber)?.floatValue ?? 0
                    UserDefaults.standard.set(src, forKey: "last_src")
                    UserDefaults.standard.set(current, forKey: "last_pos")
                    UserDefaults.standard.set(duration, forKey: "last_dur")
                    if current > 1 && !currentPageURL.isEmpty {
                        UserDefaults.standard.set(currentPageURL, forKey: "last_page")
                    }
                }
            }
        case "scrollY":
            if let value = body["value"] as? NSNumber {
                scrollY = value.intValue
            } else if let value = body["value"] as? Int {
                scrollY = value
            }
        default:
            break
        }
    }
}
