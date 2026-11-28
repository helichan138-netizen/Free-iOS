// VideoStore.swift —— 影视分区原生浏览状态（不走 WebView）。
// 数据来源：五个影视源的 HTML / RSC 解析（2026-11-28 从本机实测）：
// - 千千影视 (MacCMS)：首页 / 搜索 / 详情全是服务端渲染，解析最稳；
//   列表是 <a href="/voddetail{id}.html" title="片名">，内含 data-original 海报
//   与 module-item-note 更新文案；详情 <h1> 片名、module-info-introduction-content
//   简介、module-play-list-link 选集（/vodplay/{id}-{源}-{集}.html）。
// - 凡客影视 (Next.js)：列表在 RSC（self.__next_f）转义 JSON 里，字段
//   canonical_path / movie_name / img_x_source；详情标题走 <title>，海报走
//   JSON-LD thumbnailUrl，简介走 meta description，选集是 episodeBtn 按钮
//   里的数字（01 / 02…），点选集没有直达播放地址，播放走详情页兜底。
// - MoonTV (Next.js + 登录)：首页重定向 /login，/api/* 一律 401，原生抓不到，
//   解析失败时报错，由父代理回落 WebView（WebView 里自动登录能进）。
// - 注视影视 / 看看鸭影视：curl 和 iPhone UA 都只拿到“访问验证 / 人机验证”
//   挑战页，URLSession 过不了 JS 验证，原生抓不到，同上回落 WebView。
// 播放页直链：千千 / 凡客的播放页 HTML 里都没有裸 .m3u8 / .mp4（播放器是 JS
//   运行时再向解析服务要地址），extractStreamURL 只能抓到极少数直接嵌流地址
//   的站，抓不到返回 nil——父代理再用 WebView 探流兜底，不要在这里硬编地址。
// 搜索地址照 AppState.searchURL 的映射（origin = scheme + host，不是源首页地址）。
import Foundation

// MARK: - 模型

/// 影片一行：片名 + 详情页地址 + 海报 + 更新文案（“更新至第 X 集 / 已完结”）。
struct VideoItem: Identifiable, Codable, Hashable {
    let title: String
    let detailURL: String
    let posterURL: String?
    let note: String?
    var id: String { detailURL }
}

/// 一集：集名 + 播放页地址（千千是 /vodplay/… 直达地址；凡客没有直达地址时
/// 用详情页地址，父代理打开 WebView 让用户在网页里点选集）。
struct VideoEpisode: Identifiable, Codable, Hashable {
    let name: String
    let playURL: String
    var id: String { playURL + "|" + name }
}

/// 影片详情：片名 + 详情页地址 + 海报 + 简介 + 选集列表。
struct VideoDetail: Codable, Hashable {
    let title: String
    let detailURL: String
    let posterURL: String?
    let synopsis: String
    let episodes: [VideoEpisode]
}

/// 一个影视源：名字 + 首页地址。
struct VideoSource: Identifiable, Hashable {
    let name: String
    let baseURL: String
    var id: String { baseURL }
}

// MARK: - 状态

final class VideoStore: ObservableObject {

    /// 五个影视源（照抄 AppState.sectionDefs[0] 的名字 / 地址；自定义源暂不
    /// 在这里出现——父代理以后想接自定义源时，把 sources 改成注入式再传进来）。
    static let sources: [VideoSource] = [
        VideoSource(name: "MoonTV", baseURL: "https://moontv-92w.pages.dev/"),
        VideoSource(name: "注视影视", baseURL: "https://gazes.top/filter"),
        VideoSource(name: "千千影视", baseURL: "https://www.qqys01.com/"),
        VideoSource(name: "看看鸭影视", baseURL: "https://www.kankanya.me/"),
        VideoSource(name: "凡客影视", baseURL: "https://fktv.me/"),
    ]

    private let defaults = UserDefaults.standard

    /// 当前源序号（存 video_native_source）。
    @Published var selectedSourceIndex = 0

    /// 首页：影片列表 / 加载态 / 错误文案。
    @Published var homeItems: [VideoItem] = []
    @Published var homeLoading = false
    @Published var homeError: String?

    /// 搜索：搜索框文字 / 是否在看搜索结果 / 结果列表 / 加载态 / 错误文案。
    @Published var searchQuery = ""
    @Published var searchActive = false
    @Published var searchItems: [VideoItem] = []
    @Published var searching = false
    @Published var searchError: String?
    /// 上次搜过的地址（错误页“在 Safari 中打开”用）。
    @Published var lastSearchURL: String?

    /// 详情：当前打开的影片 / 解析结果 / 加载态 / 错误文案。
    @Published var detailItem: VideoItem?
    @Published var detail: VideoDetail?
    @Published var detailLoading = false
    @Published var detailError: String?

    private var ready = false
    /// 飞行中的请求序号：切源 / 重搜 / 重开详情时旧回调直接丢弃，不盖新数据。
    private var homeToken = 0
    private var searchToken = 0
    private var detailToken = 0

    init() {
        let saved = defaults.integer(forKey: "video_native_source")
        if saved >= 0 && saved < Self.sources.count {
            selectedSourceIndex = saved
        }
    }

    /// 当前源（带钳制）。
    var currentSource: VideoSource {
        Self.sources[selectedSourceIndex.coerceIn(0, Self.sources.count - 1)]
    }

    /// 浏览区现在该显示的列表 / 加载态 / 错误（搜索态显示搜索结果，否则显示首页）。
    var displayedItems: [VideoItem] { searchActive ? searchItems : homeItems }
    var displayedLoading: Bool { searchActive ? searching : homeLoading }
    var displayedError: String? { searchActive ? searchError : homeError }
    /// 错误页“在 Safari 中打开”的地址：搜索态是搜索页，否则是当前源首页。
    var displayedSafariURL: String? { searchActive ? lastSearchURL : currentSource.baseURL }

    /// 地址对应的源名（详情页“来源：”用；未知站显示 host）。
    static func sourceName(for urlString: String) -> String {
        let host = URL(string: urlString)?.host ?? ""
        for source in sources {
            if let h = URL(string: source.baseURL)?.host, h == host {
                return source.name
            }
        }
        return host
    }

    // MARK: 入口

    /// 进影视分区时调一次（VideoView.onAppear 调）：只拉一次首页。
    func ensureReady() {
        if ready { return }
        ready = true
        loadHome()
    }

    /// 切源：清搜索、关详情、存序号、重拉首页。
    func selectSource(_ index: Int) {
        guard index >= 0 && index < Self.sources.count else { return }
        guard index != selectedSourceIndex else { return }
        clearSearch()
        closeDetail()
        selectedSourceIndex = index
        defaults.set(index, forKey: "video_native_source")
        loadHome()
    }

    /// 选 MoonTV 但不拉原生首页（MoonTV 只能走网页版自动登录，原生永远
    /// 是“要先登录”死胡同）：只记序号、清搜索/详情，返回 MoonTV 首页地址
    /// 供 VideoView 直接进网页版；网页版自动登录，不用手动输密码。
    func selectMoonTV() -> String {
        clearSearch()
        closeDetail()
        selectedSourceIndex = 0
        defaults.set(0, forKey: "video_native_source")
        return Self.sources[0].baseURL
    }

    /// 刷新当前页：搜索态重搜，否则重拉首页。
    func refreshCurrent() {
        if searchActive {
            search()
        } else {
            loadHome()
        }
    }

    // MARK: 首页

    /// 拉当前源首页并解析成影片列表。
    func loadHome() {
        homeToken += 1
        let token = homeToken
        homeLoading = true
        homeError = nil
        let source = currentSource
        fetchText(urlString: source.baseURL) { [weak self] html in
            guard let self = self, token == self.homeToken else { return }
            self.homeLoading = false
            guard let html = html else {
                AppLog.log("影视首页失败 source=\(source.name) url=\(source.baseURL)")
                self.homeError = "打不开这个源，检查网络后重试"
                return
            }
            if let reason = Self.blockedReason(html: html) {
                AppLog.log("影视首页被拦截 source=\(source.name) reason=\(reason)")
                self.homeError = reason
                return
            }
            let items = Self.parseItems(html: html, baseURL: source.baseURL)
            if items.isEmpty {
                AppLog.log("影视首页解析空 source=\(source.name)")
                self.homeError = "这个源暂时解析不到内容（可能改版了），可以在 Safari 里打开"
            } else {
                self.homeItems = items
            }
        }
    }

    // MARK: 搜索

    /// 按搜索框文字在当前源里搜（地址规律照 AppState.searchURL）。
    func search() {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            clearSearch()
            return
        }
        searchToken += 1
        let token = searchToken
        searchActive = true
        searching = true
        searchError = nil
        searchItems = []
        let url = Self.searchURL(for: currentSource, query: q)
        lastSearchURL = url
        fetchText(urlString: url) { [weak self] html in
            guard let self = self, token == self.searchToken else { return }
            self.searching = false
            guard let html = html else {
                AppLog.log("影视搜索失败 url=\(url)")
                self.searchError = "搜索打不开，检查网络后重试"
                return
            }
            if let reason = Self.blockedReason(html: html) {
                AppLog.log("影视搜索被拦截 reason=\(reason)")
                self.searchError = reason
                return
            }
            let items = Self.parseItems(html: html, baseURL: self.currentSource.baseURL)
            if items.isEmpty {
                AppLog.log("影视搜索无结果 q=\(q)")
                self.searchError = "没搜到相关影片，换个关键词试试"
            } else {
                self.searchItems = items
            }
        }
    }

    /// 清掉搜索态（搜索框清空 / 切源时调），回首页列表。
    func clearSearch() {
        searchQuery = ""
        searchActive = false
        searchItems = []
        searchError = nil
        lastSearchURL = nil
    }

    // MARK: 详情

    /// 打开影片详情：拉详情页并解析简介 + 选集。
    func openDetail(_ item: VideoItem) {
        detailItem = item
        detail = nil
        detailError = nil
        detailLoading = true
        detailToken += 1
        let token = detailToken
        fetchText(urlString: item.detailURL) { [weak self] html in
            guard let self = self, token == self.detailToken else { return }
            self.detailLoading = false
            guard let html = html else {
                self.detailError = "详情打不开，检查网络后重试"
                return
            }
            if let reason = Self.blockedReason(html: html) {
                self.detailError = reason
                return
            }
            guard let parsed = Self.parseDetail(html: html, detailURL: item.detailURL) else {
                self.detailError = "详情解析不到内容（可能改版了），可以在 Safari 里打开"
                return
            }
            self.detail = parsed
        }
    }

    /// 详情失败时重试（用记下的 detailItem 重开）。
    func reopenDetail() {
        guard let item = detailItem else { return }
        openDetail(item)
    }

    /// 关详情回列表。
    func closeDetail() {
        detailToken += 1
        detail = nil
        detailError = nil
        detailLoading = false
        detailItem = nil
    }

    /// 系统返回键/左滑返回用：详情→列表，退了一层返回 true。
    func goBack() -> Bool {
        if detailItem != nil || detail != nil || detailLoading || detailError != nil {
            closeDetail()
            return true
        }
        return false
    }

    /// 是否还有内层可退（左滑返回预判用）。
    var canGoBack: Bool { detailItem != nil || detail != nil || detailLoading || detailError != nil }

    // MARK: 播放页直链抽取

    /// 从播放页 HTML 里找直链（.m3u8 / .mp4）：找到返回直链，找不到返回 nil，
    /// 父代理再回落 WebView 探流。注意：千千 / 凡客的播放页 HTML 里本来就
    /// 没有裸流地址（播放器是 JS 运行时再要的），这里抓不到是正常的，不是 bug。
    func extractStreamURL(pageURL: String, completion: @escaping (String?) -> Void) {
        fetchText(urlString: pageURL) { html in
            guard let html = html else {
                completion(nil)
                return
            }
            completion(Self.findStreamURL(in: html, pageURL: pageURL))
        }
    }

    /// 在 HTML 里找第一条能播的直链（先 .m3u8 再 .mp4；相对地址按播放页补全；
    /// 过 VideoStreamProbe.isStreamUrl 校验才认）。
    static func findStreamURL(in html: String, pageURL: String) -> String? {
        let text = html.replacingOccurrences(of: "\\/", with: "/")
        let patterns = [
            "(https?://[^\\s\"'<>]*\\.m3u8[^\\s\"'<>]*)",
            "(https?://[^\\s\"'<>]*\\.mp4[^\\s\"'<>]*)",
            "(?:src|data-url|data-src|data-play-url)\\s*=\\s*\"([^\"]+\\.(?:m3u8|mp4)[^\"]*)\"",
            "(?:src|data-url|data-src|data-play-url)\\s*=\\s*'([^']+\\.(?:m3u8|mp4)[^']*)'",
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(text.startIndex..., in: text)
            for m in regex.matches(in: text, range: range) {
                guard m.numberOfRanges >= 2, let r = Range(m.range(at: 1), in: text) else { continue }
                var candidate = decodeHTMLEntities(String(text[r]))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                candidate = candidate.trimmingCharacters(in: CharacterSet(charactersIn: "\"'<>"))
                if candidate.isEmpty { continue }
                let resolved = resolveURL(candidate, base: pageURL)
                if VideoStreamProbe.isStreamUrl(resolved) { return resolved }
            }
        }
        return nil
    }

    // MARK: 搜索地址（照 AppState.searchURL）

    /// 各站搜索地址：MoonTV /search?q=；注视影视 /filter?search=；
    /// 千千影视 /vodsearch.html?wd=；看看鸭 /search/-------------.html?wd=
    ///（.html 前 13 个连字符，别数错）；凡客影视 /channel?keywords=。
    /// origin 是 scheme + host，不是源首页地址（注视的源首页本身就是 /filter）。
    static func searchURL(for source: VideoSource, query: String) -> String {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        guard let url = URL(string: source.baseURL), let host = url.host else {
            return source.baseURL
        }
        let origin = "\(url.scheme ?? "https")://\(host)"
        if host.contains("gazes.top") { return "\(origin)/filter?search=\(q)" }
        if host.contains("qqys01.com") { return "\(origin)/vodsearch.html?wd=\(q)" }
        if host.contains("kankanya.me") { return "\(origin)/search/-------------.html?wd=\(q)" }
        if host.contains("fktv.me") { return "\(origin)/channel?keywords=\(q)" }
        return "\(origin)/search?q=\(q)"
    }

    // MARK: 通用请求

    /// 15 秒超时 + 桌面 Chrome UA（VIDEO_UA，NativePlayerView 里那个）；
    /// 回调统一回主线程。失败（无数据 / 非 200）回 nil。
    private func fetchText(urlString: String, completion: @escaping (String?) -> Void) {
        guard let url = URL(string: urlString) else {
            completion(nil)
            return
        }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue(VIDEO_UA, forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode
            var text: String?
            if let data = data, code == 200 {
                text = String(data: data, encoding: .utf8)
            }
            DispatchQueue.main.async { completion(text) }
        }.resume()
    }

    // MARK: 解析入口

    /// 首页 / 搜索页解析：千千列表 + 凡客列表都试，按详情地址去重，最多 60 条。
    /// 同一影片出现多次时，有海报的版本优先（凡客首页的热门块只有标题没海报，
    /// 先占位的那条不能把后面带海报的版本挤掉）。
    static func parseItems(html: String, baseURL: String) -> [VideoItem] {
        var items: [VideoItem] = []
        var indexByURL: [String: Int] = [:]
        func add(_ item: VideoItem) {
            if let idx = indexByURL[item.detailURL] {
                if items[idx].posterURL == nil, item.posterURL != nil {
                    items[idx] = item
                }
                return
            }
            indexByURL[item.detailURL] = items.count
            items.append(item)
        }
        parseQQYSItems(html: html, baseURL: baseURL).forEach(add)
        parseFktvItems(html: html, baseURL: baseURL).forEach(add)
        return Array(items.prefix(60))
    }

    /// 详情页解析：按 host 分发，千千 / 凡客各有专用解析，未知站先试千千、
    /// 再试凡客、最后通用（标题 + 海报 + 简介，无选集）。
    static func parseDetail(html: String, detailURL: String) -> VideoDetail? {
        let host = URL(string: detailURL)?.host ?? ""
        if host.contains("qqys01.com") {
            return parseQQYSDetail(html: html, detailURL: detailURL)
        }
        if host.contains("fktv.me") {
            return parseFktvDetail(html: html, detailURL: detailURL)
        }
        if let parsed = parseQQYSDetail(html: html, detailURL: detailURL) {
            return parsed
        }
        if let parsed = parseFktvDetail(html: html, detailURL: detailURL) {
            return parsed
        }
        return parseGenericDetail(html: html, detailURL: detailURL)
    }

    /// 拦住原生解析的页面：人机验证挑战页、MoonTV 登录页。
    /// 返回具体的错误文案，没拦住返回 nil。
    static func blockedReason(html: String) -> String? {
        if html.contains("访问验证") || html.contains("人机验证") {
            return "该源要人机验证，原生打不开，请在 Safari 里打开"
        }
        if html.contains("MoonTV") && html.contains("/login") {
            return "MoonTV 要先登录，原生打不开，请在 Safari 里打开"
        }
        return nil
    }

    // MARK: 千千影视解析（MacCMS，服务端渲染）

    /// 列表：<a href="/voddetail{id}.html" title="片名"> 内含 data-original
    /// 海报与 module-item-note 更新文案；移动端变体（v-title / v-ins）也认。
    static func parseQQYSItems(html: String, baseURL: String) -> [VideoItem] {
        let pattern = "(<a[^>]*href=\"(/voddetail\\d+\\.html)\"[^>]*>)(.*?)</a>"
        var out: [VideoItem] = []
        for groups in captures(pattern: pattern, in: html, options: [.dotMatchesLineSeparators]) {
            guard groups.count >= 4 else { continue }
            let tag = groups[1]
            let href = groups[2]
            let inner = groups[3]
            var title = capture(pattern: "title=\"([^\"]*)\"", in: tag) ?? ""
            if title.isEmpty {
                title = capture(pattern: "module-poster-item-title\">([^<]+)<", in: inner) ?? ""
            }
            if title.isEmpty {
                title = capture(pattern: "v-title\">\\s*<span>([^<]+)</span>", in: inner, options: [.dotMatchesLineSeparators]) ?? ""
            }
            if title.isEmpty {
                title = capture(pattern: "alt=\"([^\"]*)\"", in: inner) ?? ""
            }
            title = decodeHTMLEntities(title).trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { continue }
            var poster = capture(pattern: "data-original=\"([^\"]+)\"", in: inner)
            if poster == nil {
                poster = capture(pattern: "src=\"([^\"]+\\.(?:jpg|jpeg|png|webp)[^\"]*)\"", in: inner)
            }
            let note = capture(pattern: "module-item-note\">([^<]+)<", in: inner)
                ?? capture(pattern: "v-ins\">\\s*<p>([^<]+)</p>", in: inner, options: [.dotMatchesLineSeparators])
            out.append(VideoItem(
                title: title,
                detailURL: resolveURL(href, base: baseURL),
                posterURL: poster.map { resolveURL($0, base: baseURL) },
                note: note.map { decodeHTMLEntities($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            ))
        }
        return out
    }

    /// 详情：<h1> 片名、module-info-introduction-content 简介、第一个
    /// data-original 海报、module-play-list-link 选集（按集名去重，只留第一组源）。
    static func parseQQYSDetail(html: String, detailURL: String) -> VideoDetail? {
        guard let rawTitle = capture(pattern: "<h1[^>]*>([^<]+)</h1>", in: html) else { return nil }
        let title = decodeHTMLEntities(rawTitle).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let poster = capture(pattern: "data-original=\"([^\"]+)\"", in: html)
            .map { resolveURL($0, base: detailURL) }
        var synopsis = ""
        if let raw = capture(
            pattern: "module-info-introduction-content\"[^>]*>\\s*<p>([^<]{0,3000})</p>",
            in: html,
            options: [.dotMatchesLineSeparators]
        ) {
            synopsis = decodeHTMLEntities(stripTags(raw)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var episodes: [VideoEpisode] = []
        var seenNames = Set<String>()
        let epPatterns = [
            "<a[^>]*href=\"(/vodplay/\\d+-\\d+-\\d+\\.html)\"[^>]*>\\s*<span>([^<]{1,30})</span>\\s*</a>",
            "<a[^>]*href=\"(/vodplay/\\d+-\\d+-\\d+\\.html)\"[^>]*>([^<]{1,30})</a>",
        ]
        for epPattern in epPatterns {
            for groups in captures(pattern: epPattern, in: html, options: [.dotMatchesLineSeparators]) {
                guard groups.count >= 3 else { continue }
                let rawName = decodeHTMLEntities(groups[2]).trimmingCharacters(in: .whitespacesAndNewlines)
                let name = normalizeEpisodeName(rawName)
                guard !name.isEmpty, name != "立即播放", !name.contains("\u{FFFD}"),
                      seenNames.insert(name).inserted else { continue }
                episodes.append(VideoEpisode(
                    name: name,
                    playURL: resolveURL(groups[1], base: detailURL)
                ))
            }
        }
        return VideoDetail(
            title: title,
            detailURL: detailURL,
            posterURL: poster,
            synopsis: synopsis,
            episodes: episodes
        )
    }

    // MARK: 凡客影视解析（Next.js，RSC 转义 JSON）

    /// 列表：RSC（self.__next_f）里的转义 JSON 对象，字段 canonical_path /
    /// movie_name / img_x_source；窗口截到下一个 canonical_path 为止，不串到
    /// 下一条；再加普通 HTML 锚点兜底（热门搜索块，有标题无海报）。
    static func parseFktvItems(html: String, baseURL: String) -> [VideoItem] {
        var out: [VideoItem] = []
        let pattern = "\\\\\"canonical_path\\\\\":\\\\\"(/movie/[0-9a-f]+/[^\\\\\"]+)\\\\\""
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(html.startIndex..., in: html)
        let found = regex.matches(in: html, range: range)
        for (idx, m) in found.enumerated() {
            guard m.numberOfRanges >= 2,
                  let pathRange = Range(m.range(at: 1), in: html),
                  let matchRange = Range(m.range, in: html) else { continue }
            let path = String(html[pathRange])
            let windowStart = matchRange.upperBound
            let nextStart: String.Index
            if idx + 1 < found.count, let nr = Range(found[idx + 1].range, in: html) {
                nextStart = nr.lowerBound
            } else {
                nextStart = html.endIndex
            }
            let windowEnd = html.index(windowStart, offsetBy: 2500, limitedBy: nextStart) ?? nextStart
            let window = String(html[windowStart..<windowEnd])
            var title = capture(pattern: "\\\\\"movie_name\\\\\":\\\\\"([^\\\\\"]+)\\\\\"", in: window) ?? ""
            if title.isEmpty {
                title = capture(pattern: "\\\\\"name\\\\\":\\\\\"([^\\\\\"]+)\\\\\"", in: window) ?? ""
            }
            var poster = capture(pattern: "\\\\\"img_x_source\\\\\":\\\\\"([^\\\\\"]+)\\\\\"", in: window)
            if poster == nil {
                poster = capture(pattern: "\\\\\"img_y_source\\\\\":\\\\\"([^\\\\\"]+)\\\\\"", in: window)
            }
            title = decodeHTMLEntities(unescapeRSC(title)).trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { continue }
            out.append(VideoItem(
                title: title,
                detailURL: resolveURL(path, base: baseURL),
                posterURL: poster.map { resolveURL(unescapeRSC($0), base: baseURL) },
                note: nil
            ))
        }
        let anchorPattern = "<a[^>]*href=\"(/movie/[0-9a-f]+/[^\"]+)\"[^>]*title=\"([^\"]*)\""
        for groups in captures(pattern: anchorPattern, in: html) {
            guard groups.count >= 3 else { continue }
            let title = decodeHTMLEntities(groups[2]).trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { continue }
            out.append(VideoItem(
                title: title,
                detailURL: resolveURL(groups[1], base: baseURL),
                posterURL: nil,
                note: nil
            ))
        }
        return out
    }

    /// 详情：标题走 <title>（取第一个“ - ”之前）；海报走 JSON-LD thumbnailUrl，
    /// 兜底 og:image；简介走 meta description，去掉开头的《片名》…在线观看
    /// 与“凡客TV | 凡客影视”标记；选集是 episodeBtn 按钮里的数字（01 / 02…），
    /// 转成“第 N 集”，播放地址用详情页（父代理走 WebView 兜底）。
    static func parseFktvDetail(html: String, detailURL: String) -> VideoDetail? {
        var title = capture(pattern: "<title>([^<]+)</title>", in: html) ?? ""
        if title.isEmpty {
            title = metaContent(html: html, attribute: "property", value: "og:title") ?? ""
        }
        title = title.components(separatedBy: " - ").first ?? title
        title = decodeHTMLEntities(title).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        var poster = capture(pattern: "thumbnailUrl\":\\[\"([^\"]+)\"\\]", in: html)
        if poster == nil {
            poster = metaContent(html: html, attribute: "property", value: "og:image")
        }
        var synopsis = metaContent(html: html, attribute: "name", value: "description") ?? ""
        if let cut = synopsis.range(of: "在线观看，") {
            synopsis = String(synopsis[cut.upperBound...])
        }
        synopsis = synopsis
            .replacingOccurrences(of: "凡客TV | 凡客影视", with: "")
            .replacingOccurrences(of: "凡客TV", with: "")
        synopsis = decodeHTMLEntities(stripTags(synopsis)).trimmingCharacters(in: .whitespacesAndNewlines)
        var episodes: [VideoEpisode] = []
        var seenNames = Set<String>()
        let epPattern = "episodeBtn[^>]*>\\s*<span[^>]*>([^<]+)</span>"
        for groups in captures(pattern: epPattern, in: html, options: [.dotMatchesLineSeparators]) {
            guard groups.count >= 2 else { continue }
            let raw = groups[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.isEmpty { continue }
            let name: String
            if raw.contains("第") {
                name = raw
            } else if let n = Int(raw) {
                name = "第\(n)集"
            } else {
                name = raw
            }
            guard seenNames.insert(name).inserted else { continue }
            episodes.append(VideoEpisode(name: name, playURL: detailURL))
        }
        return VideoDetail(
            title: title,
            detailURL: detailURL,
            posterURL: poster.map { resolveURL($0, base: detailURL) },
            synopsis: synopsis,
            episodes: episodes
        )
    }

    /// 通用详情：标题走 <title>，海报走 og:image，简介走 meta description，无选集。
    static func parseGenericDetail(html: String, detailURL: String) -> VideoDetail? {
        guard let rawTitle = capture(pattern: "<title>([^<]+)</title>", in: html) else { return nil }
        var title = rawTitle.components(separatedBy: " - ").first ?? rawTitle
        title = decodeHTMLEntities(title).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let poster = metaContent(html: html, attribute: "property", value: "og:image")
            .map { resolveURL($0, base: detailURL) }
        let synopsis = decodeHTMLEntities(
            metaContent(html: html, attribute: "name", value: "description") ?? ""
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        return VideoDetail(
            title: title,
            detailURL: detailURL,
            posterURL: poster,
            synopsis: synopsis,
            episodes: []
        )
    }

    // MARK: 小工具

    /// 选集名归一化：“第01集”→“第1集”，“第40集完结 / 已完结”→“第40集”，
    /// 这样多源重复的选集能按集名去重，只留第一组源的地址；不带“第 N 集”
    /// 的名字（正片、20260905期等）原样返回。
    static func normalizeEpisodeName(_ raw: String) -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = try? NSRegularExpression(pattern: "第\\s*0*(\\d+)\\s*集") else { return name }
        let range = NSRange(name.startIndex..., in: name)
        guard let m = regex.firstMatch(in: name, range: range),
              m.numberOfRanges >= 2,
              let r = Range(m.range(at: 1), in: name),
              let n = Int(name[r]) else { return name }
        return "第\(n)集"
    }

    /// 取正则第一个匹配的第 1 组；没有返回 nil。
    static func capture(
        pattern: String,
        in text: String,
        options: NSRegularExpression.Options = []
    ) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let m = regex.firstMatch(in: text, range: range),
              m.numberOfRanges >= 2,
              let r = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }

    /// 取正则全部匹配（每组返回 [整个匹配, 第 1 组, 第 2 组, …]，没命中的组是 ""）。
    static func captures(
        pattern: String,
        in text: String,
        options: NSRegularExpression.Options = []
    ) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).map { m in
            (0..<m.numberOfRanges).map { i in
                if let r = Range(m.range(at: i), in: text) {
                    return String(text[r])
                }
                return ""
            }
        }
    }

    /// 取 <meta …> 的 content：先试 attribute 在前、再试 content 在前两种写法。
    static func metaContent(html: String, attribute: String, value: String) -> String? {
        let first = "<meta[^>]*\(attribute)=\"\(value)\"[^>]*content=\"([^\"]+)\""
        if let found = capture(pattern: first, in: html) { return found }
        let second = "<meta[^>]*content=\"([^\"]+)\"[^>]*\(attribute)=\"\(value)\""
        return capture(pattern: second, in: html)
    }

    /// 相对地址按基准地址补全（/ 开头、// 开头、http 开头都认）。
    static func resolveURL(_ raw: String, base: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return "" }
        if t.hasPrefix("http://") || t.hasPrefix("https://") { return t }
        if t.hasPrefix("//") { return "https:" + t }
        guard let baseURL = URL(string: base),
              let resolved = URL(string: t, relativeTo: baseURL) else { return t }
        return resolved.absoluteString
    }

    /// 去掉 HTML 标签（简介里残留的标签用）。
    static func stripTags(_ s: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "<[^>]+>") else { return s }
        let range = NSRange(s.startIndex..., in: s)
        return regex.stringByReplacingMatches(in: s, range: range, withTemplate: "")
    }

    /// 解常见的 HTML 实体（&amp; 最后解，避免二次解码）。
    static func decodeHTMLEntities(_ s: String) -> String {
        var out = s
        out = out.replacingOccurrences(of: "&quot;", with: "\"")
        out = out.replacingOccurrences(of: "&#39;", with: "'")
        out = out.replacingOccurrences(of: "&apos;", with: "'")
        out = out.replacingOccurrences(of: "&lt;", with: "<")
        out = out.replacingOccurrences(of: "&gt;", with: ">")
        out = out.replacingOccurrences(of: "&nbsp;", with: " ")
        out = out.replacingOccurrences(of: "&amp;", with: "&")
        return out
    }

    /// RSC 转义 JSON 里的 \" 与 \\ 还原。
    static func unescapeRSC(_ s: String) -> String {
        s.replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }
}
