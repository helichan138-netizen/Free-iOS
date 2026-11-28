// NovelStore.swift —— 小说分区原生数据层（笔趣阁 / owlook小说）。
// 2026-11-28 VM curl 实测（两个站都能从本机抓到 200）：
// 全站 HTML 包在 html_b="..." base64 壳里，先解壳再解析；
// 首页 GET https://shu9999.com/（跟随重定向到品牌首页，如 /AU文学/）→ “最近更新”表格；
// 搜索 GET /<brand>/searchword?q=<关键词> → #book_list 里的 <li>；
// 详情 GET /<brand>/<分类>/<id>/ → 嵌的 book={...} JSON（书名/作者/简介/章节数/点击量/url_cover/book_yun_path）；
// 章节列表 GET /show_jsload_book_info/<book_yun_path> → JS 里 dstr="..."（base64 包百分号编码 JSON，
// 解法：base64 解码 → percent-decode → JSON，chapter_list[{file_name, name, len}]，2025 章已验）；
// 章节页 = 详情页 URL + file_name，正文在 <div class="entry-content"> 的 <p> 里（第 2088 章全文已验）。
// 搜索 /search?wd=<关键词> →.result_item（“源名--书名--作者” + 源站 host）；
// 章节列表 /chapter?url=<源书URL>&novels_name=<书名> → 隐藏 input #content_url/#url/#novels_name，
// 章节在 <dd><a href="<相对路径>"> 里；正文 /owllook_content?url=<源站host+相对路径>&name=<章名>&chapter_url=<书URL>&novels_name=<书名>，
// 正文在 <div id="content"> 里，段落以 <br/> 分隔，开头有.read-tentp CSS 噪音行要过滤（第 273 章全文已验）。
// 注意：源站（如 95dushu.info）从 VM 直连不通（000），但 owlook 服务端能抓到；App 里正文一律走
// owllook_content，不直连源站。
// 两个站都可能改版：解析失败时置 error、不崩；详情和阅读器失败时 View 给“在 Safari 中打开”兜底。
import Foundation
import Combine

/// 小说：一本书（首页列表 / 搜索结果 / 详情共用）。
struct NovelBook: Identifiable, Codable, Equatable {
    /// id：笔趣阁用详情页 URL；owlook 用章节列表页 URL（/chapter?url=...）。
    var id: String
    var title: String
    var author: String
    var coverURL: String?
    var category: String?
    /// 最新章节名（首页最近更新 / 详情页 last_chapter_name）。
    var latestChapter: String?
    var chapterCount: Int?
    /// 详情页地址（笔趣阁详情页；owlook 为章节列表页）。
    var detailURL: String
    /// 0 笔趣阁 / 1 owlook小说。
    var source: Int
    var intro: String?
    /// 点击量文案（如“6202202次”），没有就是 nil。
    var hot: String?
}

/// 小说的一章。
struct NovelChapter: Identifiable, Codable, Equatable {
    /// id：书 id + 章节序号。
    var id: String
    var index: Int
    var title: String
    /// 章节正文页 URL（笔趣阁直接 URL；owlook 为 owllook_content URL）。
    var url: String
    /// 字数（笔趣阁 chapter_list 自带 len；owlook 没有）。
    var length: Int?
}

/// 章节列表缓存（UserDefaults 里按书存，7 天有效）。
private struct NovelChapterCache: Codable {
    var chapters: [NovelChapter]
    var savedAt: Double
}

/// 搜索框里 & = 等字符必须编码：urlQueryAllowed 会放过 &，单独减掉。
private let novelQueryValueAllowed: CharacterSet = {
    var set = CharacterSet.urlQueryAllowed
    set.remove(charactersIn: "&=+?")
    return set
}()

final class NovelStore: ObservableObject {
    static let sourceNames = ["笔趣阁", "owlook小说"]
    static let shu9999Host = "https://shu9999.com"
    static let owlookHost = "https://www.owlook.com.cn"
    /// iPhone UA（和 RecommendStore 同款；两个站都认这个）。
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1"

    /// 0 笔趣阁 / 1 owlook小说，存 UserDefaults（novel_source）。
    @Published var selectedSource: Int = UserDefaults.standard.integer(forKey: "novel_source")

    // MARK: - 首页

    /// 笔趣阁首页：最近更新书单；owlook 首页不用这个（用 hotSearches）。
    @Published var homeBooks: [NovelBook] = []
    /// owlook 首页：搜索排行热搜书名，点一下直接搜。
    @Published var hotSearches: [String] = []
    @Published var homeLoading = false
    @Published var homeError: String?

    // MARK: - 搜索

    @Published var searchQuery = ""
    @Published var isSearching = false
    @Published var searchResults: [NovelBook] = []
    @Published var searchLoading = false
    @Published var searchError: String?

    // MARK: - 详情（章节列表）

    @Published var selectedBook: NovelBook?
    @Published var detailChapters: [NovelChapter] = []
    @Published var detailLoading = false
    @Published var detailError: String?
    /// 章节列表正序 / 倒序（详情页切换）。
    @Published var chaptersReversed = false

    // MARK: - 阅读器

    @Published var readingChapter: NovelChapter?
    @Published var readingParagraphs: [String] = []
    @Published var readingLoading = false
    @Published var readingError: String?
    /// 字号三档：0 小 / 1 中 / 2 大，存 UserDefaults（novel_font_size），默认 1。
    @Published var fontSizeIndex: Int = {
        // 没存过默认 1（中）；直接 integer(forKey:) 会把“没存过”也读成 0（小）。
        if UserDefaults.standard.object(forKey: "novel_font_size") == nil { return 1 }
        let v = UserDefaults.standard.integer(forKey: "novel_font_size")
        return (0...2).contains(v) ? v : 1
    }()

    /// 笔趣阁品牌（首页重定向后的路径段，如 AU文学；默认 AU文学，首页加载后更新）。
    private var shu9999Brand = "AU文学"
    private var homeLoadedSource = -1
    private var fetchingHome = false
    /// 正在加载首页的源（切源后旧请求的回调直接丢弃）。
    private var fetchingHomeSource = -1

    // MARK: - 对外入口

    /// 第一次进分区时调：没加载过当前源首页就加载。
    func ensureReady() {
        if homeLoadedSource != selectedSource {
            loadHome()
        }
    }

    /// 切源：存选择、清空搜索态、加载该源首页。
    func selectSource(_ source: Int) {
        guard source == 0 || source == 1, source != selectedSource else { return }
        selectedSource = source
        UserDefaults.standard.set(source, forKey: "novel_source")
        clearSearch()
        loadHome()
    }

    /// 刷新：首页态刷新首页；搜索态重搜；详情态重拉章节列表。
    func refresh() {
        if selectedBook != nil {
            if let book = selectedBook { openBook(book, forceRefresh: true)}
        } else if isSearching {
            search(searchQuery)
        } else {
            loadHome()
        }
    }

    /// 退出搜索态，回首页列表。
    func clearSearch() {
        isSearching = false
        searchResults = []
        searchError = nil
        searchQuery = ""
    }

    // MARK: - 首页

    private func loadHome() {
        if fetchingHome && fetchingHomeSource == selectedSource { return }
        fetchingHome = true
        fetchingHomeSource = selectedSource
        homeLoading = true
        homeError = nil
        let source = selectedSource
        if source == 0 {
            getText(Self.shu9999Host + "/") { [weak self] html, finalURL in
                guard let self = self else { return }
                DispatchQueue.main.async {
                    guard self.selectedSource == source else { return }
                    self.fetchingHome = false
                    self.homeLoading = false
                    guard let html = html else {
                        AppLog.log("小说首页失败 source=笔趣阁 url=\(Self.shu9999Host)/")
                        self.homeError = "首页加载失败，点一下重试"
                        return
                    }
                    if let finalURL = finalURL { self.updateShu9999Brand(from: finalURL)}
                    let books = Self.parseShu9999Home(html)
                    if books.isEmpty {
                        AppLog.log("小说首页解析空 source=笔趣阁")
                        self.homeError = "首页解析失败，可能是站点改版了"
                    } else {
                        self.homeBooks = books
                        self.homeLoadedSource = 0
                    }
                }
            }
        } else {
            getText(Self.owlookHost + "/") { [weak self] html, _ in
                guard let self = self else { return }
                DispatchQueue.main.async {
                    guard self.selectedSource == source else { return }
                    self.fetchingHome = false
                    self.homeLoading = false
                    guard let html = html else {
                        AppLog.log("小说首页失败 source=owlook url=\(Self.owlookHost)/")
                        self.homeError = "首页加载失败，点一下重试"
                        return
                    }
                    let hot = Self.parseOwlookHot(html)
                    if hot.isEmpty {
                        AppLog.log("小说首页解析空 source=owlook")
                        self.homeError = "首页解析失败，可能是站点改版了"
                    } else {
                        self.hotSearches = hot
                        self.homeLoadedSource = 1
                    }
                }
            }
        }
    }

    /// 从首页重定向后的最终 URL 取品牌段（如 https://shu9999.com/AU文学/ → AU文学）。
    private func updateShu9999Brand(from finalURL: String) {
        guard let url = URL(string: finalURL) else { return }
        let parts = url.path.split(separator: "/").map { String($0)}
        if let first = parts.first, !first.isEmpty {
            shu9999Brand = first
        }
    }

    // MARK: - 搜索

    /// 按当前源搜书名；空关键词直接回首页态。
    func search(_ keyword: String) {
        let q = keyword.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !q.isEmpty else {
            clearSearch()
            return
        }
        searchQuery = q
        isSearching = true
        searchLoading = true
        searchError = nil
        searchResults = []
        guard let encoded = q.addingPercentEncoding(withAllowedCharacters: novelQueryValueAllowed) else {
            searchLoading = false
            searchError = "关键词编码失败"
            return
        }
        if selectedSource == 0 {
            let url = Self.shu9999Host + "/" + shu9999Brand + "/searchword?q=" + encoded
            getText(url) { [weak self] html, _ in
                guard let self = self else { return }
                DispatchQueue.main.async {
                    guard self.isSearching && self.searchQuery == q else { return }
                    self.searchLoading = false
                    guard let html = html else {
                        AppLog.log("小说搜索失败 source=笔趣阁 q=\(q)")
                        self.searchError = "搜索失败，点一下重试"
                        return
                    }
                    let books = Self.parseShu9999Search(html)
                    if books.isEmpty {
                        AppLog.log("小说搜索无结果 source=笔趣阁 q=\(q)")
                        self.searchError = "没搜到“\(q)”"
                    } else {
                        self.searchResults = books
                    }
                }
            }
        } else {
            let url = Self.owlookHost + "/search?wd=" + encoded
            getText(url) { [weak self] html, _ in
                guard let self = self else { return }
                DispatchQueue.main.async {
                    guard self.isSearching && self.searchQuery == q else { return }
                    self.searchLoading = false
                    guard let html = html else {
                        self.searchError = "搜索失败，点一下重试"
                        return
                    }
                    let books = Self.parseOwlookSearch(html)
                    if books.isEmpty {
                        self.searchError = "没搜到“\(q)”"
                    } else {
                        self.searchResults = books
                    }
                }
            }
        }
    }

    // MARK: - 详情（章节列表）

    /// 点书进详情：拉章节列表（先读缓存，显示缓存再后台刷新）。
    func openBook(_ book: NovelBook, forceRefresh: Bool = false) {
        selectedBook = book
        chaptersReversed = false
        detailChapters = []
        detailError = nil
        readingChapter = nil
        readingParagraphs = []
        readingError = nil
        if !forceRefresh, let cached = loadChapterCache(bookId: book.id), !cached.isEmpty {
            detailChapters = cached
        }
        fetchChapters(for: book)
    }

    /// 关闭详情回首页（同时关掉阅读器）。
    func closeDetail() {
        selectedBook = nil
        detailChapters = []
        detailError = nil
        readingChapter = nil
        readingParagraphs = []
        readingError = nil
    }

    private func fetchChapters(for book: NovelBook) {
        detailLoading = true
        if detailChapters.isEmpty { detailError = nil}
        if book.source == 0 {
            // 笔趣阁：详情页 → book_yun_path → 章节列表 JS。
            getText(book.detailURL) { [weak self] html, finalURL in
                guard let self = self else { return }
                guard let html = html else {
                    DispatchQueue.main.async {
                        guard self.selectedBook?.id == book.id else { return }
                        self.detailLoading = false
                        if self.detailChapters.isEmpty { self.detailError = "详情加载失败，点一下重试"}
                    }
                    return
                }
                let detailURL = finalURL ?? book.detailURL
                let parsed = Self.parseShu9999Detail(html, detailURL: detailURL)
                if let updated = parsed.book {
                    DispatchQueue.main.async {
                        // 只合并字段，不换 id：id 是进度/缓存的 key，必须稳定（详情页重定向后 URL 会变品牌）。
                        if var current = self.selectedBook, current.id == book.id {
                            current.intro = updated.intro
                            current.latestChapter = updated.latestChapter ?? current.latestChapter
                            current.chapterCount = updated.chapterCount ?? current.chapterCount
                            current.hot = updated.hot ?? current.hot
                            current.coverURL = updated.coverURL ?? current.coverURL
                            if !updated.author.isEmpty { current.author = updated.author }
                            current.category = updated.category ?? current.category
                            self.selectedBook = current
                        }
                    }
                }
                guard let yunPath = parsed.yunPath else {
                    DispatchQueue.main.async {
                        guard self.selectedBook?.id == book.id else { return }
                        self.detailLoading = false
                        if self.detailChapters.isEmpty { self.detailError = "章节列表解析失败，可能是站点改版了"}
                    }
                    return
                }
                let jsURL = Self.shu9999Host + "/show_jsload_book_info/" + yunPath
                self.getText(jsURL) { [weak self] js, _ in
                    guard let self = self else { return }
                    DispatchQueue.main.async {
                        guard self.selectedBook?.id == book.id else { return }
                        self.detailLoading = false
                        guard let js = js else {
                            if self.detailChapters.isEmpty { self.detailError = "章节列表加载失败，点一下重试"}
                            return
                        }
                        let chapters = Self.parseShu9999ChapterList(js, book: book, detailURL: detailURL)
                        if chapters.isEmpty {
                            if self.detailChapters.isEmpty { self.detailError = "章节列表解析失败，可能是站点改版了"}
                        } else {
                            self.detailChapters = chapters
                            self.saveChapterCache(bookId: book.id, chapters: chapters)
                        }
                    }
                }
            }
        } else {
            // owlook：detailURL 本身就是章节列表页。
            getText(book.detailURL) { [weak self] html, _ in
                guard let self = self else { return }
                DispatchQueue.main.async {
                    guard self.selectedBook?.id == book.id else { return }
                    self.detailLoading = false
                    guard let html = html else {
                        if self.detailChapters.isEmpty { self.detailError = "章节列表加载失败，点一下重试"}
                        return
                    }
                    let chapters = Self.parseOwlookChapterList(html, book: book)
                    if chapters.isEmpty {
                        if self.detailChapters.isEmpty { self.detailError = "章节列表解析失败，可能是站点改版了"}
                    } else {
                        self.detailChapters = chapters
                        self.saveChapterCache(bookId: book.id, chapters: chapters)
                    }
                }
            }
        }
    }

    // MARK: - 阅读器

    /// 点章节进阅读器：拉正文，成功后保存进度（章节序号）。
    func openChapter(index: Int) {
        // index 永远是正序列表里的序号（详情页倒序显示时 View 先换算回正序再调）。
        let chapters = detailChapters
        guard chapters.indices.contains(index) else { return }
        let chapter = chapters[index]
        readingChapter = chapter
        readingParagraphs = []
        readingError = nil
        readingLoading = true
        fetchChapterText(chapter: chapter)
    }

    /// 详情页显示用的章节列表（倒序切换后反过来）。
    var orderedChapters: [NovelChapter] {
        chaptersReversed ? Array(detailChapters.reversed()) : detailChapters
    }

    /// 当前在读章节在正序列表里的序号（上下章按钮和进度用）。
    var readingIndex: Int? {
        guard let chapter = readingChapter else { return nil }
        return detailChapters.firstIndex(where: { $0.id == chapter.id})
    }

    func nextChapter() {
        guard let idx = readingIndex, idx + 1 < detailChapters.count else { return }
        openChapter(index: idx + 1)
    }

    func prevChapter() {
        guard let idx = readingIndex, idx - 1 >= 0 else { return }
        openChapter(index: idx - 1)
    }

    /// 关闭阅读器回详情（进度已在打开章节时保存）。
    func closeReader() {
        readingChapter = nil
        readingParagraphs = []
        readingError = nil
    }

    /// 系统返回键/左滑返回用：阅读器→详情→首页，退了一层返回 true。
    func goBack() -> Bool {
        if readingChapter != nil { closeReader(); return true }
        if selectedBook != nil { closeDetail(); return true }
        return false
    }

    /// 是否还有内层可退（左滑返回预判用）。
    var canGoBack: Bool { readingChapter != nil || selectedBook != nil }

    private func fetchChapterText(chapter: NovelChapter) {
        getText(chapter.url) { [weak self] html, _ in
            guard let self = self else { return }
            DispatchQueue.main.async {
                // 用户可能已经切到别的章节了，只处理当前在读这章的回调。
                guard self.readingChapter?.id == chapter.id else { return }
                self.readingLoading = false
                guard let html = html else {
                    self.readingError = "正文加载失败，点一下重试"
                    return
                }
                let paragraphs: [String]
                if let book = self.selectedBook, book.source == 0 {
                    paragraphs = Self.parseShu9999Chapter(html)
                } else {
                    paragraphs = Self.parseOwlookContent(html)
                }
                if paragraphs.isEmpty {
                    self.readingError = "正文解析失败，可能是站点改版了"
                } else {
                    self.readingParagraphs = paragraphs
                    if let book = self.selectedBook, let idx = self.readingIndex {
                        self.saveProgress(bookId: book.id, chapterIndex: idx)
                    }
                }
            }
        }
    }

    // MARK: - 字号

    func setFontSizeIndex(_ index: Int) {
        guard (0...2).contains(index) else { return }
        fontSizeIndex = index
        UserDefaults.standard.set(index, forKey: "novel_font_size")
    }

    /// 字号三档：16 / 19 / 22；行距 8 / 10 / 12。
    var readerFontSize: CGFloat {
        [16, 19, 22][fontSizeIndex]
    }

    var readerLineSpacing: CGFloat {
        [8, 10, 12][fontSizeIndex]
    }

    // MARK: - 阅读进度 / 章节缓存（UserDefaults）

    /// 读到第几章（正序序号；没读过返回 -1）。
    func readProgress(bookId: String) -> Int {
        let v = UserDefaults.standard.integer(forKey: progressKey(bookId: bookId))
        return UserDefaults.standard.object(forKey: progressKey(bookId: bookId)) == nil ? -1 : v
    }

    private func saveProgress(bookId: String, chapterIndex: Int) {
        UserDefaults.standard.set(chapterIndex, forKey: progressKey(bookId: bookId))
    }

    private func loadChapterCache(bookId: String) -> [NovelChapter]? {
        guard let data = UserDefaults.standard.data(forKey: chapterCacheKey(bookId: bookId)),
        let entry = try? JSONDecoder().decode(NovelChapterCache.self, from: data) else { return nil }
        // 7 天有效，过期不用（书会更新章节）。
        if Date().timeIntervalSince1970 - entry.savedAt > 7 * 24 * 3600 { return nil }
        return entry.chapters
    }

    private func saveChapterCache(bookId: String, chapters: [NovelChapter]) {
        let entry = NovelChapterCache(chapters: chapters, savedAt: Date().timeIntervalSince1970)
        if let data = try? JSONEncoder().encode(entry) {
            UserDefaults.standard.set(data, forKey: chapterCacheKey(bookId: bookId))
        }
    }

    /// 书 id 含 URL 字符又长：djb2 哈希转短 key，免得 UserDefaults key 臃肿。
    private func keyHash(_ s: String) -> String {
        var h: UInt64 = 5381
        for b in s.utf8 { h = ((h << 5) &+ h) &+ UInt64(b)}
        return String(format: "%08x", h & 0xFFFFFFFF)
    }

    private func progressKey(bookId: String) -> String { "novel_progress_" + keyHash(bookId)}
    private func chapterCacheKey(bookId: String) -> String { "novel_chapters_" + keyHash(bookId)}
}

// MARK: - 网络 / HTML 小工具

extension NovelStore {
    /// 15 秒超时的 GET；非 2xx 或没数据算失败。回调给 data 和重定向后的最终 URL。
    /// URLSession 会自动处理 gzip 解压和重定向跟随。
    private func get(_ urlString: String, retriesLeft: Int = 1, completion: @escaping (Data?, String?) -> Void) {
        guard let url = URL(string: urlString) else {
            completion(nil, nil)
            return
        }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
            if error == nil,
               let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
               let data = data {
                completion(data, response?.url?.absoluteString)
                return
            }
            // 手机网络抖动/代理慢时首发常失败，0.5 秒后重试一次。
            if retriesLeft > 0, let self = self {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self.get(urlString, retriesLeft: retriesLeft - 1, completion: completion)
                }
                return
            }
            completion(nil, nil)
        }.resume()
    }

    /// GET 后按 UTF-8 解成文本（解不出时按 GBK 再试一次，部分老站是 GBK）。
    private func getText(_ urlString: String, completion: @escaping (String?, String?) -> Void) {
        get(urlString) { data, finalURL in
            guard let data = data else {
                completion(nil, nil)
                return
            }
            if let text = String(data: data, encoding: .utf8) {
                completion(text, finalURL)
                return
            }
            let gbk = String.Encoding(rawValue: 0x80000632) // kCFStringEncodingGB_18030_2000
            if let text = String(data: data, encoding: gbk) {
                completion(text, finalURL)
                return
            }
            completion(nil, finalURL)
        }
    }

    /// 笔趣阁全站包在 html_b="..." base64 壳里：提出来解码；不是壳就原样返回。
    static func unwrapShu9999(_ html: String) -> String {
        guard let start = html.range(of: "html_b=\"") else { return html }
        let after = html[start.upperBound...]
        guard let end = after.firstIndex(of: "\"") else { return html }
        let b64 = String(after[after.startIndex..<end])
        if let decoded = decodeBase64Tolerant(b64), !decoded.isEmpty {
            return decoded
        }
        return html
    }

    /// 容错 base64 解码：去空白、补 =，解出 UTF-8 文本。
    static func decodeBase64Tolerant(_ s: String) -> String? {
        var cleaned = s.replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: " ", with: "")
        let remainder = cleaned.count % 4
        if remainder > 0 {
            cleaned += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: cleaned, options: .ignoreUnknownCharacters) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// 去掉 HTML 注释（免得解析抓到注释里的旧链接）。
    static func stripHTMLComments(_ html: String) -> String {
        guard let re = try? NSRegularExpression(pattern: "<!--[\\s\\S]*?-->", options: []) else { return html }
        return re.stringByReplacingMatches(in: html, options: [], range: NSRange(html.startIndex..., in: html), withTemplate: "")
    }

    /// 去掉全部标签（<br> 先换成换行，免得段落粘在一起）。
    static func stripTags(_ s: String) -> String {
        var text = s
        text = text.replacingOccurrences(of: "<br />", with: "\n")
        text = text.replacingOccurrences(of: "<br/>", with: "\n")
        text = text.replacingOccurrences(of: "<br>", with: "\n")
        guard let re = try? NSRegularExpression(pattern: "<[^>]+>", options: []) else { return text }
        text = re.stringByReplacingMatches(in: text, options: [], range: NSRange(text.startIndex..., in: text), withTemplate: "")
        return decodeHTMLEntities(text)
    }

    /// 解 HTML 实体：数字实体 &#19978; 和 &nbsp; &amp; &quot; &lt; &gt; &#39;。
    static func decodeHTMLEntities(_ s: String) -> String {
        var text = s
        if let re = try? NSRegularExpression(pattern: "&#(\\d+);", options: []) {
            let matches = re.matches(in: text, options: [], range: NSRange(text.startIndex..., in: text))
            let ns = text as NSString
            for m in matches.reversed() {
                let numRange = m.range(at: 1)
                let numStr = ns.substring(with: numRange)
                if let code = Int(numStr), let scalar = UnicodeScalar(code) {
                    text = (text as NSString).replacingCharacters(in: m.range, with: String(Character(scalar)))
                }
            }
        }
        text = text.replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
        return text
    }

    /// 正则取全部匹配，每条是捕获组数组（组 0 是整段，不含在内）。
    static func regexGroups(_ html: String, pattern: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }
        let ns = html as NSString
        let matches = re.matches(in: html, options: [], range: NSRange(html.startIndex..., in: html))
        var out: [[String]] = []
        for m in matches {
            var groups: [String] = []
            for i in 1..<m.numberOfRanges {
                let r = m.range(at: i)
                if r.location != NSNotFound {
                    groups.append(ns.substring(with: r))
                } else {
                    groups.append("")
                }
            }
            out.append(groups)
        }
        return out
    }

    /// 正则取第一个匹配的第 group 组（默认第 1 组）。
    static func regexFirst(_ html: String, pattern: String, group: Int = 1) -> String? {
        let rows = regexGroups(html, pattern: pattern)
        guard let first = rows.first, first.indices.contains(group - 1) else { return nil }
        let v = first[group - 1]
        return v.isEmpty ? nil : v
    }

    /// 从指定位置起做花括号配对，提一段 JSON（跳过字符串里的括号和转义）。
    static func extractJSONObject(from text: String, startingAt start: String.Index) -> String? {
        var depth = 0
        var inString = false
        var escaped = false
        var i = start
        while i < text.endIndex {
            let c = text[i]
            if inString {
                if escaped {
                    escaped = false
                } else if c == "\\" {
                    escaped = true
                } else if c == "\"" {
                    inString = false
                }
            } else {
                if c == "\"" {
                    inString = true
                } else if c == "{" {
                    depth += 1
                } else if c == "}" {
                    depth -= 1
                    if depth == 0 {
                        return String(text[start...i])
                    }
                }
            }
            i = text.index(after: i)
        }
        return nil
    }

    /// 按 id 提一个 <div> 的 innerHTML（配对计数，里面有嵌套 div 也不怕）。
    static func extractDivById(_ html: String, id: String) -> String? {
        guard let idRange = html.range(of: "id=\"" + id + "\"") else { return nil }
        guard let openStart = html.range(of: "<div", options: .backwards, range: html.startIndex..<idRange.lowerBound) else { return nil }
        guard let openEnd = html.range(of: ">", range: idRange.upperBound..<html.endIndex) else { return nil }
        _ = openStart
        var depth = 1
        var cursor = openEnd.upperBound
        while depth > 0 {
            let nextOpen = html.range(of: "<div", range: cursor..<html.endIndex)
            let nextClose = html.range(of: "</div>", range: cursor..<html.endIndex)
            if let close = nextClose, (nextOpen == nil || close.lowerBound < nextOpen!.lowerBound) {
                depth -= 1
                if depth == 0 {
                    return String(html[openEnd.upperBound..<close.lowerBound])
                }
                cursor = close.upperBound
            } else if let open = nextOpen {
                depth += 1
                cursor = open.upperBound
            } else {
                return nil
            }
        }
        return nil
    }

    /// 取两个标记之间的内容（找不到返回 nil）。
    static func between(_ html: String, startMarker: String, endMarker: String) -> String? {
        guard let s = html.range(of: startMarker) else { return nil }
        guard let e = html.range(of: endMarker, range: s.upperBound..<html.endIndex) else { return nil }
        return String(html[s.upperBound..<e.lowerBound])
    }

    /// 相对链接拼成绝对 URL（以 / 开头拼 host，否则拼当前目录）。
    static func absoluteURL(_ href: String, base: String) -> String {
        if href.hasPrefix("http://") || href.hasPrefix("https://") { return href }
        guard let baseURL = URL(string: base) else { return href }
        if href.hasPrefix("/") {
            let host = (baseURL.scheme ?? "https") + "://" + (baseURL.host ?? "")
            return host + href
        }
        var dir = base
        if !dir.hasSuffix("/") {
            if let slash = dir.lastIndex(of: "/") {
                dir = String(dir[dir.startIndex...slash])
            } else {
                dir += "/"
            }
        }
        return dir + href
    }
}

// MARK: - 笔趣阁解析（shu9999.com）

extension NovelStore {
    /// 首页“最近更新”表格：每行 = 分类 / 书名+详情链接 / 最新章节名。
    /// 行样例：<td><a class="type" href="/AU文学/轻/">「轻」</a></td>
    ///   <td class="book-title-cell"><a href="/AU文学/轻/427389/">《宅魔女》</a></td>
    ///   <td><a class="chapter hidden-xs" href="...">1564.婚前密谋</a></td>
    static func parseShu9999Home(_ rawHtml: String) -> [NovelBook] {
        let html = stripHTMLComments(unwrapShu9999(rawHtml))
        let rows = regexGroups(html, pattern: #"<td><a class="type"[^>]*>「([^<]*)」</a></td>[\s\S]*?<td class="book-title-cell"><a href="([^"]+)">《([^<]*)》</a></td>[\s\S]*?<td><a class="chapter[^>]*>([^<]*)</a></td>"#)
        var books: [NovelBook] = []
        var seen = Set<String>()
        for g in rows {
            guard g.count >= 4 else { continue }
            let category = g[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let href = g[1]
            let title = g[2].trimmingCharacters(in: .whitespacesAndNewlines)
            let latest = g[3].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { continue }
            let detailURL = absoluteURL(href, base: shu9999Host + "/")
            if seen.contains(detailURL) { continue }
            seen.insert(detailURL)
            books.append(NovelBook(
                id: detailURL,
                title: title,
                author: "",
                coverURL: nil,
                category: category.isEmpty ? nil : category,
                latestChapter: latest.isEmpty ? nil : latest,
                chapterCount: nil,
                detailURL: detailURL,
                source: 0,
                intro: nil,
                hot: nil
            ))
        }
        return books
    }

    /// 搜索页 #book_list 的 <li>：封面 / 书名 / 作者 / 点击量 / 章节数量 / 详情链接。
    /// 块样例：<div class="book-img"><a href="/笔趣阁1/女生频道/757549/">
    ///   <img width="75" height="100" alt="仙逆" src="/img_io_read/biziqu/757549/cover.jpg.css"></a></div>
    ///   <div class="book-info"><h3><a href="...">《仙逆》</a></h3>
    ///   <p class="author">作者：<span class="class_author">耳根</span></p>
    ///   <p class="author">点击量：6167060</p><p class="author">章节数量：2164</p>
    static func parseShu9999Search(_ rawHtml: String) -> [NovelBook] {
        let html = stripHTMLComments(unwrapShu9999(rawHtml))
        guard let listHTML = between(html, startMarker: "id=\"book_list\"", endMarker: "</ul>") else { return [] }
        let items = regexGroups(listHTML, pattern: #"(<li>[\s\S]*?</li>)"#)
        var books: [NovelBook] = []
        var seen = Set<String>()
        for item in items {
            guard let block = item.first else { continue }
            guard let href = regexFirst(block, pattern: #"<div class="book-img">[\s\S]*?<a href="([^"]+)""#),
                  let titleRaw = regexFirst(block, pattern: #"《([^<]{1,60})》"#) else { continue }
            let title = titleRaw.trimmingCharacters(in: .whitespacesAndNewlines)
            let detailURL = absoluteURL(href, base: shu9999Host + "/")
            if seen.contains(detailURL) { continue }
            seen.insert(detailURL)
            let author = regexFirst(block, pattern: #"作者：<span class="class_author">([^<]*)</span>"#) ?? ""
            let coverRel = regexFirst(block, pattern: #"<img[^>]*src="([^"]+)""#)
            let coverURL = coverRel.map { absoluteURL($0, base: shu9999Host + "/") }
            var chapterCount: Int? = nil
            if let n = regexFirst(block, pattern: #"章节数量：(\d+)"#) { chapterCount = Int(n) }
            let hot = regexFirst(block, pattern: #"点击量：(\d+)"#).map { $0 + "次点击" }
            let category = regexFirst(block, pattern: #"<a style="border: 1px solid[^>]*>([^<]+)</a>"#)
            books.append(NovelBook(
                id: detailURL,
                title: title,
                author: author,
                coverURL: coverURL,
                category: category,
                latestChapter: nil,
                chapterCount: chapterCount,
                detailURL: detailURL,
                source: 0,
                intro: nil,
                hot: hot
            ))
            if books.count >= 50 { break }
        }
        return books
    }

    /// 详情页：嵌的 book={...} JSON（书名/作者/简介/章节数/点击量/url_cover/book_yun_path）。
    /// 返回更新后的书和章节列表 JS 用的 yunPath（形如 auwxw/403796/book.json）。
    static func parseShu9999Detail(_ rawHtml: String, detailURL: String) -> (book: NovelBook?, yunPath: String?) {
        let html = stripHTMLComments(unwrapShu9999(rawHtml))
        guard let bookRange = html.range(of: "book={"),
              let braceStart = html.range(of: "{", range: bookRange.upperBound..<html.endIndex),
              let jsonText = extractJSONObject(from: html, startingAt: braceStart.lowerBound),
              let jsonData = jsonText.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: jsonData, options: [])) as? [String: Any] else {
            return (nil, nil)
        }
        let title = (obj["book_name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return (nil, nil) }
        let author = (obj["author"] as? String) ?? ""
        let intro = (obj["intro"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let chapterCount = obj["chapter_count"] as? Int
        var hot: String? = nil
        if let h = obj["hot"] as? Int, h > 0 { hot = "\(h)次点击" }
        let category = obj["type_name"] as? String
        let latest = obj["last_chapter_name"] as? String
        var coverURL: String? = nil
        if let imgSrc = regexFirst(html, pattern: #"<img width="150"[^>]*src="([^"]+)""#) {
            coverURL = absoluteURL(imgSrc, base: shu9999Host + "/")
        } else if let cover = obj["url_cover"] as? String, !cover.isEmpty {
            coverURL = shu9999Host + "/img_io_read/" + cover + ".css"
        }
        let book = NovelBook(
            id: detailURL,
            title: title,
            author: author,
            coverURL: coverURL,
            category: category,
            latestChapter: latest,
            chapterCount: chapterCount,
            detailURL: detailURL,
            source: 0,
            intro: (intro ?? "").isEmpty ? nil : intro,
            hot: hot
        )
        let yunPath = obj["book_yun_path"] as? String
        return (book, yunPath)
    }

    /// 章节列表 JS：dstr="..." → base64 解码 → percent-decode → JSON，
    /// chapter_list[{file_name, name, len}]；章节 URL = 详情页 URL + file_name。
    /// JS 尾部原样：window['book_data']= JSON.parse(decodeURIComponent(window.atob(dstr)));
    static func parseShu9999ChapterList(_ js: String, book: NovelBook, detailURL: String) -> [NovelChapter] {
        guard let b64 = regexFirst(js, pattern: #"dstr="([^"]+)""#),
              let pct = decodeBase64Tolerant(b64),
              let jsonText = pct.removingPercentEncoding,
              let jsonData = jsonText.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: jsonData, options: [])) as? [String: Any],
              let list = obj["chapter_list"] as? [[String: Any]] else { return [] }
        var base = detailURL
        if !base.hasSuffix("/") { base += "/" }
        var chapters: [NovelChapter] = []
        for (i, c) in list.enumerated() {
            guard let fileName = c["file_name"] as? String, !fileName.isEmpty,
                  let name = c["name"] as? String, !name.isEmpty else { continue }
            chapters.append(NovelChapter(
                id: book.id + "#\(i)",
                index: i,
                title: name,
                url: base + fileName,
                length: c["len"] as? Int
            ))
        }
        return chapters
    }

    /// 章节正文页：<div class="entry-content"> 里的 <p> 段落。
    /// 兜底：entry-content 找不到时试 id="content" / class="showtxt"。
    static func parseShu9999Chapter(_ rawHtml: String) -> [String] {
        let html = stripHTMLComments(unwrapShu9999(rawHtml))
        var inner: String? = nil
        if let entry = between(html, startMarker: "<div class=\"entry-content\">", endMarker: "</div>") {
            inner = entry
        } else if let content = extractDivById(html, id: "content") {
            inner = content
        } else if let show = between(html, startMarker: "class=\"showtxt\"", endMarker: "</div>") {
            inner = show
        }
        guard let body = inner else { return [] }
        let paras = regexGroups(body, pattern: #"<p[^>]*>([\s\S]*?)</p>"#)
        var out: [String] = []
        for g in paras {
            guard let raw = g.first else { continue }
            let text = stripTags(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            out.append(text)
        }
        // 有的章用 <br> 分段、没有 <p>：退回按 <br> 切。
        if out.isEmpty {
            let text = stripTags(body)
            out = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        return out
    }
}

// MARK: - owlook 解析（owlook.com.cn）

extension NovelStore {
    /// 首页“搜索排行”：/search?wd=<书名> 链接的文本，去重。
    static func parseOwlookHot(_ html: String) -> [String] {
        // 热搜锚点里书名包在 <span> 里：<a href="/search?wd=大奉打更人"><span ...>大奉打更人</span></a>。
        let rows = regexGroups(html, pattern: #"<a[^>]*href="/search\?wd=([^"]+)"[^>]*>(?:<span[^>]*>)?([^<]{1,40})(?:</span>)?</a>"#)
        var out: [String] = []
        var seen = Set<String>()
        for g in rows {
            guard g.count >= 2 else { continue }
            let name = g[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty || name == "更多" || seen.contains(name) { continue }
            seen.insert(name)
            out.append(name)
            if out.count >= 40 { break }
        }
        return out
    }

    /// 搜索页 .result_item：<a href="/chapter?url=<源书URL>&novels_name=<书名>">源名--书名--作者</a> + <i>源站 host</i>。
    static func parseOwlookSearch(_ html: String) -> [NovelBook] {
        let clean = stripHTMLComments(html)
        let items = regexGroups(clean, pattern: #"(<div class="result_item[^"]*">[\s\S]*?</li>)"#)
        var books: [NovelBook] = []
        var seen = Set<String>()
        for item in items {
            guard let block = item.first else { continue }
            guard let href = regexFirst(block, pattern: #"<a[^>]*href="(/chapter\?url=[^"]+)"[^>]*>([^<]+)</a>"#, group: 1),
                  let label = regexFirst(block, pattern: #"<a[^>]*href="/chapter\?url=[^"]+"[^>]*>([^<]+)</a>"#) else { continue }
            let parts = label.split(separator: "-", omittingEmptySubsequences: false).map { String($0) }
            // 格式：源名--书名--作者（split 按单个 - 切，-- 会产出空段，过滤掉）。
            let fields = parts.filter { !$0.isEmpty }
            let title = fields.count >= 2 ? fields[1] : label
            let author = fields.count >= 3 ? fields[2] : ""
            let detailURL = owlookHost + href
            if seen.contains(detailURL) { continue }
            seen.insert(detailURL)
            let host = regexFirst(block, pattern: #"<i>([^<]{3,60})</i>"#)
            books.append(NovelBook(
                id: detailURL,
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                author: author.trimmingCharacters(in: .whitespacesAndNewlines),
                coverURL: nil,
                category: nil,
                latestChapter: nil,
                chapterCount: nil,
                detailURL: detailURL,
                source: 1,
                intro: nil,
                hot: host
            ))
            if books.count >= 60 { break }
        }
        return books
    }

    /// 章节列表页：隐藏 input #content_url（源站 host）/#url（书 URL）/#novels_name，
    /// 章节在 <dd><a href="<相对路径>">章名</a></dd> 里。
    /// 正文 URL 按站内 list.js 的规则拼，再包成 owllook_content 链接。
    static func parseOwlookChapterList(_ html: String, book: NovelBook) -> [NovelChapter] {
        let clean = stripHTMLComments(html)
        let contentHost = regexFirst(clean, pattern: #"<input id="content_url"[^>]*value="([^"]*)""#) ?? ""
        let bookURL = regexFirst(clean, pattern: #"<input id="url"[^>]*value="([^"]*)""#) ?? ""
        let bookTitle = regexFirst(clean, pattern: #"<input id="novels_name"[^>]*value="([^"]*)""#) ?? book.title
        let rows = regexGroups(clean, pattern: #"<(?:dd|li)><a href="([^"]+)"[^>]*>([^<]{1,120})</a></(?:dd|li)>"#)
        var chapters: [NovelChapter] = []
        var seen = Set<String>()
        for (i, g) in rows.enumerated() {
            guard g.count >= 2 else { continue }
            let rel = g[0]
            let title = g[1].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, !seen.contains(rel) else { continue }
            seen.insert(rel)
            let full = joinOwlookChapterURL(rel: rel, contentHost: contentHost, bookURL: bookURL)
            guard let urlEnc = full.addingPercentEncoding(withAllowedCharacters: novelQueryValueAllowed),
                  let nameEnc = title.addingPercentEncoding(withAllowedCharacters: novelQueryValueAllowed),
                  let bookURLEnc = bookURL.addingPercentEncoding(withAllowedCharacters: novelQueryValueAllowed),
                  let bookTitleEnc = bookTitle.addingPercentEncoding(withAllowedCharacters: novelQueryValueAllowed) else { continue }
            let contentURL = owlookHost + "/owllook_content?url=" + urlEnc
                + "&name=" + nameEnc
                + "&chapter_url=" + bookURLEnc
                + "&novels_name=" + bookTitleEnc
            chapters.append(NovelChapter(
                id: book.id + "#\(i)",
                index: i,
                title: title,
                url: contentURL,
                length: nil
            ))
        }
        return chapters
    }

    /// 按 list.js 的规则拼章节原文地址：
    /// content_url 为 "1" → 相对路径本身就是完整地址；为 "0"/"-1" → 用书 URL 拼；
    /// 否则 content_url 就是源站 host，直接拼相对路径；相对路径本身是 http 开头就直接用。
    static func joinOwlookChapterURL(rel: String, contentHost: String, bookURL: String) -> String {
        if rel.hasPrefix("http://") || rel.hasPrefix("https://") { return rel }
        if contentHost == "1" { return rel }
        if contentHost == "0" || contentHost == "-1" {
            return joinPath(base: bookURL, rel: rel)
        }
        if !contentHost.isEmpty {
            return joinPath(base: contentHost, rel: rel)
        }
        return joinPath(base: bookURL, rel: rel)
    }

    /// 拼 base + rel：两边斜杠去重（base 以 / 结尾、rel 以 / 开头时只留一个）。
    static func joinPath(base: String, rel: String) -> String {
        if rel.hasPrefix("/") {
            var b = base
            while b.hasSuffix("/") { b.removeLast() }
            return b + rel
        }
        var b = base
        if !b.hasSuffix("/") { b += "/" }
        return b + rel
    }

    /// 正文页 <div id="content">：段落以 <br/> 分隔；开头有 .read-tentp CSS 噪音行和
    /// <div id="center_tip">，都要过滤；隐藏的 <cite> 也去掉。
    static func parseOwlookContent(_ html: String) -> [String] {
        guard var inner = extractDivById(html, id: "content") else { return [] }
        if let re = try? NSRegularExpression(pattern: #"<div id="center_tip">[\s\S]*?</div>"#, options: []) {
            inner = re.stringByReplacingMatches(in: inner, options: [], range: NSRange(inner.startIndex..., in: inner), withTemplate: "")
        }
        if let re = try? NSRegularExpression(pattern: #"<cite>[\s\S]*?</cite>"#, options: []) {
            inner = re.stringByReplacingMatches(in: inner, options: [], range: NSRange(inner.startIndex..., in: inner), withTemplate: "")
        }
        let text = stripTags(inner)
        var out: [String] = []
        for line in text.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { continue }
            // CSS 噪音行：.read-tentp*{...} 这类以 . 开头且含 { } 的行。
            if t.hasPrefix(".") && t.contains("{") { continue }
            out.append(t)
        }
        return out
    }
}
