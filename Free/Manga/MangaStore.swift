// MangaStore.swift —— 漫画分区数据层（原生浏览 + 原生图片阅读器）。
// 四个源的解析办法（2026-11-28 VM 实测）：
// - Komiic（komiic.cc）：GraphQL /api/query，全程 JSON，已验通：
//   首页 hotComics（orderBy DATE_UPDATED）、搜索 searchComicsAndAuthors、
//   详情 comicById、章节 chaptersByComicId、图片 imageTicketsByChapterId
//   （每张图带 url + X-Image-Ticket，15 分钟过期；无 ticket 回 401）。
// - 漫本（manben.com）：服务端渲染 HTML，已验通：首页 /mh-xxx/ 列表、
//   详情页 class="cover"/"title"/"subtitle" + /m数字/ 章节；章节图片在
//   打包 JS（Dean Edwards packer）里，运行时解包取签名图链
//   （带 hkey + t 过期）。搜索接口没找到（doSearch 定义不在可抓的 JS 里），
//   走尽力而为，失败给 Safari 兜底。
// - Kindle漫画（kzo.moe）：首页 disp_divinfo(...) 嵌数据，已验通；
//   详情页 og:image，已验通；是下载站（mobi/epub，可推送 Kindle），
//   没有在线章节；搜索要登录，不支持。
// - MyComic（mycomic.com）：VM 上 Cloudflare 403，只能靠文本抓取确认
//   地址形态（/comics/{id}、/chapters/{id}、/comics?sort=-update），
//   解析用多套通用特征兜底，未在 VM 上验过 HTML，手机实测为准。
// 解析失败一律置 error，不崩；失败时界面给“在 Safari 中打开”兜底。
// 章节列表和阅读进度存 UserDefaults；首页列表也做缓存，先显示缓存再刷新。
import Foundation
import Combine

// MARK: - 数据模型

/// 一部漫画（首页 / 搜索 / 详情共用）。
struct MangaItem: Identifiable, Codable {
    /// 跨源唯一 id：源前缀 + 源内 id，如 "komiic:915"、"manben:/mh-xxx/"。
    var id: String
    var title: String
    var coverURL: String?
    var author: String?
    /// 最新章节文案，如“更新至第143話”“更新至：第1287回”。
    var latestChapter: String?
    var synopsis: String?
    /// 详情页地址（Safari 兜底用）。
    var detailURL: String
    /// 源序号：0 MyComic / 1 Komiic / 2 漫本 / 3 Kindle漫画。
    var source: Int

    /// Kindle漫画是下载站，没有在线章节，详情页只给下载说明 + Safari 入口。
    var isDownloadOnly: Bool { source == 3 }
}

/// 一话（章节）。
struct MangaChapter: Identifiable, Codable {
    /// 源内章节 id（Komiic 是数字 id，漫本是 /m数字/，MyComic 是数字 id）。
    var id: String
    var title: String
    /// 章节页地址（Safari 兜底用）。
    var url: String
    /// 阅读顺序（0 起，按站内正序排：Komiic 按 serial，漫本按第1回起）。
    var order: Int
}

/// 一页图。
struct MangaPageImage: Identifiable, Codable {
    var id: String
    var url: String
    /// Komiic 图片票据：取图时要带 X-Image-Ticket 请求头，否则 401。
    var ticket: String?
    /// 取图时要带的 Referer（漫本 CDN 用；Komiic 不用）。
    var referer: String?
    var width: Int?
    var height: Int?
}

// MARK: - 源定义

enum MangaSource: Int, CaseIterable {
    case mycomic = 0
    case komiic = 1
    case manben = 2
    case kzo = 3

    static let names = ["MyComic", "Komiic", "漫本漫画", "Kindle漫画"]
    static let baseURLs = [
        "https://mycomic.com",
        "https://komiic.cc",
        "https://www.manben.com",
        "https://kzo.moe",
    ]
    static let homeURLs = [
        "https://mycomic.com/",
        "https://komiic.cc/",
        "https://www.manben.com/",
        "https://kzo.moe/",
    ]

    var name: String { Self.names[rawValue] }
    var baseURL: String { Self.baseURLs[rawValue] }
    var homeURL: String { Self.homeURLs[rawValue] }
}

// MARK: - Komiic GraphQL 响应

private struct GraphQLResponse<T: Decodable>: Decodable {
    var data: T?
    var errors: [GraphQLError]?
}

private struct GraphQLError: Decodable {
    var message: String?
}

private struct KomiicComic: Decodable {
    var id: String
    var title: String
    var imageUrl: String?
    var description: String?
    var authors: [KomiicAuthor]?
}

private struct KomiicAuthor: Decodable {
    var name: String?
}

private struct KomiicHotData: Decodable {
    var hotComics: [KomiicComic]?
}

private struct KomiicSearchData: Decodable {
    var searchComicsAndAuthors: KomiicSearchResult?
}

private struct KomiicSearchResult: Decodable {
    var comics: [KomiicComic]?
}

private struct KomiicDetailData: Decodable {
    var comicById: KomiicComic?
}

private struct KomiicChapterItem: Decodable {
    var id: String
    var serial: String?
    var type: String?
    var size: Int?
}

private struct KomiicChaptersData: Decodable {
    var chaptersByComicId: [KomiicChapterItem]?
}

private struct KomiicTicketItem: Decodable {
    var url: String
    var ticket: String?
    var kid: String?
    var width: Int?
    var height: Int?
    var expiresAt: String?
}

private struct KomiicTicketsData: Decodable {
    var imageTicketsByChapterId: [KomiicTicketItem]?
}

// MARK: - Store

final class MangaStore: ObservableObject {

    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1"

    // ---- 源与首页 ----
    @Published var selectedSource = 1
    @Published var homeItems: [MangaItem] = []
    @Published var homeLoading = false
    @Published var homeError: String?

    // ---- 搜索 ----
    /// 当前生效的搜索词（空 = 不在搜索态，显示首页网格）。
    @Published var searchKeyword = ""
    @Published var searchItems: [MangaItem] = []
    @Published var searching = false
    @Published var searchError: String?

    // ---- 详情 ----
    @Published var selectedManga: MangaItem?
    @Published var detailChapters: [MangaChapter] = []
    @Published var detailLoading = false
    @Published var detailError: String?

    // ---- 阅读器 ----
    @Published var readingChapter: MangaChapter?
    @Published var pageImages: [MangaPageImage] = []
    @Published var readerLoading = false
    @Published var readerError: String?

    /// 阅读进度：漫画 id → 最后读到的章节 order（UserDefaults 持久化）。
    @Published var readProgress: [String: Int] = [:]

    private var loadedSources = Set<Int>()
    private let defaults = UserDefaults.standard

    init() {
        if let data = defaults.data(forKey: "manga_read_progress"),
           let saved = try? JSONDecoder().decode([String: Int].self, from: data) {
            readProgress = saved
        }
    }

    // MARK: - 对外入口

    func ensureReady() {
        loadHome(source: selectedSource)
    }

    func selectSource(_ index: Int) {
        guard MangaSource.names.indices.contains(index) else { return }
        // 同源重复点按不重复请求；但当前列表是空的（上次失败）时允许重试。
        if index == selectedSource && loadedSources.contains(index) && !homeItems.isEmpty { return }
        selectedSource = index
        clearSearch()
        loadHome(source: index)
    }

    func refresh() {
        fetchHome(source: selectedSource, keepExisting: true)
    }

    func clearSearch() {
        searchKeyword = ""
        searchItems = []
        searchError = nil
        searching = false
    }

    func search(keyword: String) {
        let q = keyword.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else {
            clearSearch()
            return
        }
        searchKeyword = q
        searchItems = []
        searchError = nil
        searching = true
        fetchSearch(source: selectedSource, keyword: q)
    }

    func openManga(_ item: MangaItem) {
        selectedManga = item
        detailChapters = loadCachedChapters(for: item.id)
        detailError = nil
        detailLoading = true
        fetchDetail(item: item)
    }

    func closeDetail() {
        selectedManga = nil
        detailChapters = []
        detailError = nil
        detailLoading = false
        closeReader()
    }

    func openChapter(_ chapter: MangaChapter) {
        guard let manga = selectedManga else { return }
        readingChapter = chapter
        pageImages = []
        readerError = nil
        readerLoading = true
        saveProgress(mangaId: manga.id, order: chapter.order)
        fetchPageImages(manga: manga, chapter: chapter)
    }

    func closeReader() {
        readingChapter = nil
        pageImages = []
        readerError = nil
        readerLoading = false
    }

    /// 系统返回键/左滑返回用：阅读器→详情→首页，退了一层返回 true。
    func goBack() -> Bool {
        if readingChapter != nil { closeReader(); return true }
        if selectedManga != nil { closeDetail(); return true }
        return false
    }

    /// 是否还有内层可退（左滑返回预判用）。
    var canGoBack: Bool { readingChapter != nil || selectedManga != nil }

    /// 上一话（order 更小的一话），没有返回 nil。
    func prevChapter() -> MangaChapter? {
        guard let current = readingChapter else { return nil }
        return detailChapters.filter { $0.order < current.order }.max(by: { $0.order < $1.order })
    }

    /// 下一话（order 更大的一话），没有返回 nil。
    func nextChapter() -> MangaChapter? {
        guard let current = readingChapter else { return nil }
        return detailChapters.filter { $0.order > current.order }.min(by: { $0.order < $1.order })
    }

    /// 某部漫画读到的章节 order（没有读过返回 nil）。
    func readOrder(for mangaId: String) -> Int? {
        readProgress[mangaId]
    }

    /// 当前源首页地址（Safari 兜底用）。
    var currentHomeURL: String {
        MangaSource.homeURLs[selectedSource]
    }

    /// 当前源搜索页地址（Safari 兜底用）。
    var currentSearchURL: String {
        switch selectedSource {
        case 0: return "https://mycomic.com/comics?sort=-update"
        case 1: return "https://komiic.cc/"
        case 2: return "https://www.manben.com/search/"
        default: return "https://kzo.moe/"
        }
    }

    // MARK: - 阅读进度持久化

    private func saveProgress(mangaId: String, order: Int) {
        readProgress[mangaId] = order
        if let data = try? JSONEncoder().encode(readProgress) {
            defaults.set(data, forKey: "manga_read_progress")
        }
    }

    // MARK: - 首页

    private func loadHome(source: Int) {
        let cached = loadCachedHome(source: source)
        // 切源先换缓存，不留旧源的列表。
        homeItems = cached
        homeError = nil
        if loadedSources.contains(source) {
            // 本次会话已加载过：有缓存就只显示缓存；没缓存（上次失败）再请求一次。
            if cached.isEmpty {
                fetchHome(source: source, keepExisting: false)
            }
            return
        }
        loadedSources.insert(source)
        fetchHome(source: source, keepExisting: !cached.isEmpty)
    }

    private func fetchHome(source: Int, keepExisting: Bool) {
        if !keepExisting {
            homeLoading = true
            homeError = nil
        }
        let done: ([MangaItem]?, String?) -> Void = { [weak self] items, error in
            guard let self = self else { return }
            // 用户已切到别的源时，旧响应直接丢弃，不覆盖新源的列表。
            guard self.selectedSource == source else { return }
            DispatchQueue.main.async {
                self.homeLoading = false
                if let items = items, !items.isEmpty {
                    self.homeItems = items
                    self.homeError = nil
                    self.saveCachedHome(items, source: source)
                } else if self.homeItems.isEmpty {
                    let name = (source >= 0 && source < MangaSource.names.count) ? MangaSource.names[source] : "源\(source)"
                    AppLog.log("漫画首页失败 source=\(name) error=\(error ?? "-")")
                    self.homeError = error ?? "没有找到内容，源可能改版了"
                } else {
                    // 有缓存时刷新失败不清空列表，只记一条弱提示（首页不挡路）。
                    self.homeError = nil
                }
            }
        }
        switch source {
        case 1:
            fetchKomiicHome(completion: done)
        case 2:
            fetchText(MangaSource.homeURLs[2], referer: nil) { [weak self] result in
                guard let self = self else { return }
                switch result {
                case .success(let html):
                    done(self.parseManbenHome(html), nil)
                case .failure(let error):
                    done(nil, self.fetchErrorText(error))
                }
            }
        case 3:
            fetchText(MangaSource.homeURLs[3], referer: nil) { [weak self] result in
                guard let self = self else { return }
                switch result {
                case .success(let html):
                    done(self.parseKzoHome(html), nil)
                case .failure(let error):
                    done(nil, self.fetchErrorText(error))
                }
            }
        default:
            fetchText(MangaSource.homeURLs[0], referer: nil) { [weak self] result in
                guard let self = self else { return }
                switch result {
                case .success(let html):
                    done(self.parseMyComicHome(html), nil)
                case .failure(let error):
                    done(nil, self.fetchErrorText(error))
                }
            }
        }
    }

    private func loadCachedHome(source: Int) -> [MangaItem] {
        guard let data = defaults.data(forKey: "manga_home_\(source)"),
              let items = try? JSONDecoder().decode([MangaItem].self, from: data) else { return [] }
        return items
    }

    private func saveCachedHome(_ items: [MangaItem], source: Int) {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: "manga_home_\(source)")
        }
    }

    // MARK: - 搜索

    private func fetchSearch(source: Int, keyword: String) {
        let done: ([MangaItem]?, String?) -> Void = { [weak self] items, error in
            guard let self = self else { return }
            // 搜索词已变时，旧响应直接丢弃（连续搜索只认最后一次）。
            guard self.searchKeyword == keyword else { return }
            DispatchQueue.main.async {
                self.searching = false
                if let items = items, !items.isEmpty {
                    self.searchItems = items
                    self.searchError = nil
                } else {
                    self.searchItems = []
                    self.searchError = error ?? "没有搜到相关漫画"
                }
            }
        }
        switch source {
        case 1:
            fetchKomiicSearch(keyword: keyword, completion: done)
        case 2:
            let q = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
            fetchText("https://www.manben.com/search/?keyword=\(q)", referer: "https://www.manben.com/search/") { [weak self] result in
                guard let self = self else { return }
                switch result {
                case .success(let html):
                    let items = self.parseManbenHome(html)
                    if items.isEmpty {
                        done(nil, "漫本搜索暂不可用，可以在 Safari 里搜")
                    } else {
                        done(items, nil)
                    }
                case .failure(let error):
                    done(nil, self.fetchErrorText(error))
                }
            }
        case 3:
            // kzo 搜索要登录账号，App 内不支持。
            done(nil, "Kindle漫画搜索需要登录账号，请在 Safari 里搜")
        default:
            fetchMyComicSearch(keyword: keyword, completion: done)
        }
    }

    // MARK: - 详情

    private func fetchDetail(item: MangaItem) {
        let done: ([MangaChapter], MangaItem, String?) -> Void = { [weak self] chapters, enriched, error in
            guard let self = self else { return }
            // 用户已点开别的漫画时，旧响应直接丢弃。
            guard self.selectedManga?.id == item.id else { return }
            DispatchQueue.main.async {
                self.detailLoading = false
                self.selectedManga = enriched
                if !chapters.isEmpty {
                    self.detailChapters = chapters
                    self.detailError = nil
                    self.saveCachedChapters(chapters, for: item.id)
                } else if self.detailChapters.isEmpty {
                    // Kindle漫画没有章节，不算加载失败。
                    self.detailError = enriched.isDownloadOnly ? nil : (error ?? "章节列表加载失败")
                } else {
                    // 有缓存章节时刷新失败：留着缓存，记一条弱提示。
                    self.detailError = "刷新失败，显示的是缓存章节"
                }
            }
        }
        switch item.source {
        case 1:
            fetchKomiicDetail(item: item, completion: done)
        case 2:
            fetchText(item.detailURL, referer: "https://www.manben.com/") { [weak self] result in
                guard let self = self else { return }
                switch result {
                case .success(let html):
                    let parsed = self.parseManbenDetail(html, item: item)
                    done(parsed.chapters, parsed.item, parsed.chapters.isEmpty ? "章节列表解析失败，源可能改版了" : nil)
                case .failure(let error):
                    done([], item, self.fetchErrorText(error))
                }
            }
        case 3:
            fetchText(item.detailURL, referer: "https://kzo.moe/") { [weak self] result in
                guard let self = self else { return }
                switch result {
                case .success(let html):
                    let enriched = self.parseKzoDetail(html, item: item)
                    done([], enriched, nil)
                case .failure(let error):
                    done([], item, self.fetchErrorText(error))
                }
            }
        default:
            fetchText(item.detailURL, referer: "https://mycomic.com/") { [weak self] result in
                guard let self = self else { return }
                switch result {
                case .success(let html):
                    let parsed = self.parseMyComicDetail(html, item: item)
                    done(parsed.chapters, parsed.item, parsed.chapters.isEmpty ? "章节列表解析失败，源可能改版了" : nil)
                case .failure(let error):
                    done([], item, self.fetchErrorText(error))
                }
            }
        }
    }

    private func loadCachedChapters(for mangaId: String) -> [MangaChapter] {
        guard let data = defaults.data(forKey: "manga_chapters_\(mangaId)"),
              let chapters = try? JSONDecoder().decode([MangaChapter].self, from: data) else { return [] }
        return chapters
    }

    private func saveCachedChapters(_ chapters: [MangaChapter], for mangaId: String) {
        if let data = try? JSONEncoder().encode(chapters) {
            defaults.set(data, forKey: "manga_chapters_\(mangaId)")
        }
    }

    // MARK: - 章节图片

    private func fetchPageImages(manga: MangaItem, chapter: MangaChapter) {
        let done: ([MangaPageImage]?, String?) -> Void = { [weak self] images, error in
            guard let self = self else { return }
            // 用户已切到别的话时，旧响应直接丢弃。
            guard self.readingChapter?.id == chapter.id else { return }
            DispatchQueue.main.async {
                self.readerLoading = false
                if let images = images, !images.isEmpty {
                    self.pageImages = images
                    self.readerError = nil
                } else {
                    self.pageImages = []
                    self.readerError = error ?? "图片列表加载失败"
                }
            }
        }
        switch manga.source {
        case 1:
            fetchKomiicTickets(chapterId: chapter.id, completion: done)
        case 2:
            fetchText(chapter.url, referer: "https://www.manben.com/") { [weak self] result in
                guard let self = self else { return }
                switch result {
                case .success(let html):
                    let urls = self.parseManbenChapterImages(html)
                    if urls.isEmpty {
                        done(nil, "图片列表解析失败，源可能改版了")
                    } else {
                        done(urls.enumerated().map { MangaPageImage(id: "manben-\($0.offset)", url: $0.element, ticket: nil, referer: "https://www.manben.com/", width: nil, height: nil) }, nil)
                    }
                case .failure(let error):
                    done(nil, self.fetchErrorText(error))
                }
            }
        default:
            fetchText(chapter.url, referer: manga.source == 0 ? "https://mycomic.com/" : nil) { [weak self] result in
                guard let self = self else { return }
                switch result {
                case .success(let html):
                    let urls = self.parseMyComicChapterImages(html, base: MangaSource.baseURLs[manga.source])
                    if urls.isEmpty {
                        done(nil, "图片列表解析失败，源可能改版了")
                    } else {
                        done(urls.enumerated().map { MangaPageImage(id: "mycomic-\($0.offset)", url: $0.element, ticket: nil, referer: "https://mycomic.com/", width: nil, height: nil) }, nil)
                    }
                case .failure(let error):
                    done(nil, self.fetchErrorText(error))
                }
            }
        }
    }

    // MARK: - Komiic GraphQL

    private func fetchKomiicHome(completion: @escaping ([MangaItem]?, String?) -> Void) {
        let query = "query hotComics($pagination: Pagination!) { hotComics(pagination: $pagination) { id title imageUrl authors { name } } }"
        let variables: [String: Any] = ["pagination": ["limit": 30, "offset": 0, "orderBy": "DATE_UPDATED", "asc": false]]
        komiicQuery(query, variables: variables) { (result: Result<GraphQLResponse<KomiicHotData>, Error>) in
            switch result {
            case .success(let resp):
                if let message = resp.errors?.first?.message, resp.data == nil {
                    completion(nil, message)
                    return
                }
                let items = (resp.data?.hotComics ?? []).map { c in
                    MangaItem(id: "komiic:\(c.id)", title: c.title, coverURL: c.imageUrl, author: c.authors?.first?.name, latestChapter: nil, synopsis: nil, detailURL: "https://komiic.cc/comic/\(c.id)", source: 1)
                }
                completion(items, items.isEmpty ? "没有找到内容" : nil)
            case .failure(let error):
                completion(nil, error.localizedDescription)
            }
        }
    }

    private func fetchKomiicSearch(keyword: String, completion: @escaping ([MangaItem]?, String?) -> Void) {
        let query = "query searchComicAndAuthorQuery($keyword: String!) { searchComicsAndAuthors(keyword: $keyword) { comics { id title imageUrl authors { name } } } }"
        komiicQuery(query, variables: ["keyword": keyword]) { (result: Result<GraphQLResponse<KomiicSearchData>, Error>) in
            switch result {
            case .success(let resp):
                if let message = resp.errors?.first?.message, resp.data == nil {
                    completion(nil, message)
                    return
                }
                let items = (resp.data?.searchComicsAndAuthors?.comics ?? []).map { c in
                    MangaItem(id: "komiic:\(c.id)", title: c.title, coverURL: c.imageUrl, author: c.authors?.first?.name, latestChapter: nil, synopsis: nil, detailURL: "https://komiic.cc/comic/\(c.id)", source: 1)
                }
                completion(items, items.isEmpty ? "没有搜到相关漫画" : nil)
            case .failure(let error):
                completion(nil, error.localizedDescription)
            }
        }
    }

    private func fetchKomiicDetail(item: MangaItem, completion: @escaping ([MangaChapter], MangaItem, String?) -> Void) {
        let comicId = item.id.replacingOccurrences(of: "komiic:", with: "")
        let detailQuery = "query comicById($comicId: ID!) { comicById(comicId: $comicId) { id title imageUrl description authors { name } } }"
        komiicQuery(detailQuery, variables: ["comicId": comicId]) { (result: Result<GraphQLResponse<KomiicDetailData>, Error>) in
            switch result {
            case .success(let resp):
                var enriched = item
                if let comic = resp.data?.comicById {
                    enriched.title = comic.title
                    enriched.coverURL = comic.imageUrl ?? item.coverURL
                    enriched.author = comic.authors?.first?.name ?? item.author
                    enriched.synopsis = comic.description
                }
                let chaptersQuery = "query chapterByComicId($comicId: ID!) { chaptersByComicId(comicId: $comicId) { id serial type size } }"
                self.komiicQuery(chaptersQuery, variables: ["comicId": comicId]) { (chaptersResult: Result<GraphQLResponse<KomiicChaptersData>, Error>) in
                    switch chaptersResult {
                    case .success(let chaptersResp):
                        let list = chaptersResp.data?.chaptersByComicId ?? []
                        var seen = Set<String>()
                        var chapters: [MangaChapter] = []
                        for (index, ch) in list.enumerated() {
                            guard !seen.contains(ch.id) else { continue }
                            seen.insert(ch.id)
                            let serial = ch.serial ?? "\(index)"
                            let title: String
                            if ch.type == "book" {
                                title = "单行本 \(serial)"
                            } else {
                                title = "第\(serial)话"
                            }
                            chapters.append(MangaChapter(id: ch.id, title: title, url: "https://komiic.cc/comic/\(comicId)/chapter/\(ch.id)", order: index))
                        }
                        completion(chapters, enriched, chapters.isEmpty ? "章节列表为空" : nil)
                    case .failure(let error):
                        completion([], enriched, error.localizedDescription)
                    }
                }
            case .failure(let error):
                completion([], item, error.localizedDescription)
            }
        }
    }

    private func fetchKomiicTickets(chapterId: String, completion: @escaping ([MangaPageImage]?, String?) -> Void) {
        let query = "query imageTicketsByChapterId($chapterId: ID!) { imageTicketsByChapterId(chapterId: $chapterId) { url ticket kid width height expiresAt } }"
        komiicQuery(query, variables: ["chapterId": chapterId]) { (result: Result<GraphQLResponse<KomiicTicketsData>, Error>) in
            switch result {
            case .success(let resp):
                if let message = resp.errors?.first?.message, resp.data == nil {
                    completion(nil, message)
                    return
                }
                let images = (resp.data?.imageTicketsByChapterId ?? []).enumerated().map { (index, t) in
                    MangaPageImage(id: t.kid ?? "komiic-\(index)", url: t.url, ticket: t.ticket, referer: nil, width: t.width, height: t.height)
                }
                completion(images, images.isEmpty ? "这一话没有图片" : nil)
            case .failure(let error):
                completion(nil, error.localizedDescription)
            }
        }
    }

    /// Komiic GraphQL POST：https://komiic.cc/api/query。
    private func komiicQuery<T: Decodable>(_ query: String, variables: [String: Any], completion: @escaping (Result<GraphQLResponse<T>, Error>) -> Void) {
        guard let url = URL(string: "https://komiic.cc/api/query") else {
            completion(.failure(NSError(domain: "MangaStore", code: -1, userInfo: [NSLocalizedDescriptionKey: "地址无效"])))
            return
        }
        guard let body = try? JSONSerialization.data(withJSONObject: ["query": query, "variables": variables], options: []) else {
            completion(.failure(NSError(domain: "MangaStore", code: -1, userInfo: [NSLocalizedDescriptionKey: "请求编码失败"])))
            return
        }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.httpBody = body
        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let data = data else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                completion(.failure(NSError(domain: "MangaStore", code: code, userInfo: [NSLocalizedDescriptionKey: "Komiic 请求失败（HTTP \(code)）"])))
                return
            }
            do {
                let decoded = try JSONDecoder().decode(GraphQLResponse<T>.self, from: data)
                completion(.success(decoded))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }

    // MARK: - MyComic 解析（通用特征兜底；VM 上 Cloudflare 403，未验过 HTML）

    /// 首页：抓 /comics/{id} 链接当条目；标题取链接文字，取不到就取附近图片的 alt/title。
    private func parseMyComicHome(_ html: String) -> [MangaItem] {
        var items: [MangaItem] = []
        var seen = Set<String>()
        let links = regexGroups(#"<a[^>]+href="/comics/(\d+)"[^>]*>(.*?)</a>"#, in: html, options: [.dotMatchesLineSeparators, .caseInsensitive])
        for groups in links {
            guard groups.count >= 3 else { continue }
            let comicId = groups[1]
            guard !seen.contains(comicId) else { continue }
            seen.insert(comicId)
            var title = stripTags(groups[2]).trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty {
                // 链接里是封面图时，取 img 的 alt / title
                if let alt = regexFirst(#"<a[^>]+href="/comics/\#(comicId)"[^>]*>.*?<img[^>]+(?:alt|title)="([^"]+)"#, in: html, options: [.dotMatchesLineSeparators, .caseInsensitive]) {
                    title = decodeEntities(alt[1])
                }
            }
            if title.isEmpty { continue }
            let cover = myComicCoverNear(html: html, comicId: comicId)
            items.append(MangaItem(id: "mycomic:\(comicId)", title: decodeEntities(title), coverURL: cover, author: nil, latestChapter: nil, synopsis: nil, detailURL: "https://mycomic.com/comics/\(comicId)", source: 0))
            if items.count >= 60 { break }
        }
        return items
    }

    /// 在某部漫画链接附近找封面图（同一行/附近 1500 字符内的 img）。
    private func myComicCoverNear(html: String, comicId: String) -> String? {
        guard let anchorRange = html.range(of: "/comics/\(comicId)") else { return nil }
        let start = html.index(anchorRange.lowerBound, offsetBy: -1500, limitedBy: html.startIndex) ?? html.startIndex
        let end = html.index(anchorRange.upperBound, offsetBy: 1500, limitedBy: html.endIndex) ?? html.endIndex
        let window = String(html[start..<end])
        let imgs = regexGroups(#"<img[^>]+src="([^"]+)""#, in: window, options: [.caseInsensitive])
        for groups in imgs {
            guard groups.count >= 2 else { continue }
            let src = groups[1]
            let lower = src.lowercased()
            if lower.contains("logo") || lower.contains("icon") || lower.contains("avatar") || lower.hasSuffix(".svg") { continue }
            return absolutize(src, base: "https://mycomic.com")
        }
        return nil
    }

    private func fetchMyComicSearch(keyword: String, completion: @escaping ([MangaItem]?, String?) -> Void) {
        let q = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        let candidates = [
            "https://mycomic.com/comics?search=\(q)",
            "https://mycomic.com/search?q=\(q)",
        ]
        fetchMyComicSearchURL(candidates, index: 0, completion: completion)
    }

    private func fetchMyComicSearchURL(_ urls: [String], index: Int, completion: @escaping ([MangaItem]?, String?) -> Void) {
        guard index < urls.count else {
            completion(nil, "MyComic 搜索暂不可用，可以在 Safari 里搜")
            return
        }
        fetchText(urls[index], referer: "https://mycomic.com/") { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .success(let html):
                let items = self.parseMyComicHome(html)
                if items.isEmpty {
                    self.fetchMyComicSearchURL(urls, index: index + 1, completion: completion)
                } else {
                    completion(items, nil)
                }
            case .failure:
                self.fetchMyComicSearchURL(urls, index: index + 1, completion: completion)
            }
        }
    }

    private func parseMyComicDetail(_ html: String, item: MangaItem) -> (chapters: [MangaChapter], item: MangaItem) {
        var enriched = item
        if let titleGroups = regexFirst(#"<meta[^>]+property="og:title"[^>]+content="([^"]+)""#, in: html, options: [.caseInsensitive]) {
            var title = decodeEntities(titleGroups[1])
            // og:title 常带 " - MYCOMIC - 我的漫畫" 后缀，去掉。
            if let range = title.range(of: " - MYCOMIC") {
                title = String(title[..<range.lowerBound])
            }
            enriched.title = title.trimmingCharacters(in: .whitespaces)
        } else if let titleGroups = regexFirst(#"<title>([^<]+?)\s*-\s*MYCOMIC"#, in: html, options: [.caseInsensitive]) {
            enriched.title = decodeEntities(titleGroups[1].trimmingCharacters(in: .whitespaces))
        }
        if let coverGroups = regexFirst(#"<meta[^>]+property="og:image"[^>]+content="([^"]+)""#, in: html, options: [.caseInsensitive]) {
            enriched.coverURL = absolutize(coverGroups[1], base: "https://mycomic.com")
        }
        if let descGroups = regexFirst(#"<meta[^>]+name="description"[^>]+content="([^"]+)""#, in: html, options: [.caseInsensitive]) {
            enriched.synopsis = decodeEntities(descGroups[1])
        }
        let chapterLinks = regexGroups(#"<a[^>]+href="/chapters/(\d+)"[^>]*>(.*?)</a>"#, in: html, options: [.dotMatchesLineSeparators, .caseInsensitive])
        var seen = Set<String>()
        var chapters: [MangaChapter] = []
        for groups in chapterLinks {
            guard groups.count >= 3 else { continue }
            let chapterId = groups[1]
            guard !seen.contains(chapterId) else { continue }
            seen.insert(chapterId)
            var title = stripTags(groups[2]).trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { title = "第\(chapters.count + 1)话" }
            chapters.append(MangaChapter(id: chapterId, title: decodeEntities(title), url: "https://mycomic.com/chapters/\(chapterId)", order: chapters.count))
        }
        return (chapters, enriched)
    }

    private func parseMyComicChapterImages(_ html: String, base: String) -> [String] {
        var urls: [String] = []
        var seen = Set<String>()
        let imgs = regexGroups(#"<img[^>]+(?:data-src|src)="([^"]+)""#, in: html, options: [.caseInsensitive])
        for groups in imgs {
            guard groups.count >= 2 else { continue }
            let raw = groups[1]
            let lower = raw.lowercased()
            if lower.contains("logo") || lower.contains("icon") || lower.contains("avatar") || lower.hasSuffix(".svg") || lower.hasSuffix(".gif") { continue }
            let abs = absolutize(raw, base: base)
            guard !seen.contains(abs) else { continue }
            seen.insert(abs)
            urls.append(abs)
        }
        // 兜底：页里嵌的 JSON 图链
        if urls.isEmpty {
            let jsonImgs = regexGroups(#"https?://[^\s"'<>]+\.(?:jpg|jpeg|png|webp)(?:\?[^\s"'<>]*)?"#, in: html, options: [.caseInsensitive])
            for groups in jsonImgs {
                guard groups.count >= 1 else { continue }
                let abs = groups[0]
                let lower = abs.lowercased()
                if lower.contains("logo") || lower.contains("icon") { continue }
                guard !seen.contains(abs) else { continue }
                seen.insert(abs)
                urls.append(abs)
            }
        }
        return urls
    }

    // MARK: - 漫本解析（已验通）

    /// 首页：<li><div class="item"><a href="/mh-xxx/"><img class="halfImg" src="封面" title="书名">…<p>书名</p>
    private func parseManbenHome(_ html: String) -> [MangaItem] {
        var items: [MangaItem] = []
        var seen = Set<String>()
        // 逐个锚点往后看 600 字符找封面和书名
        let ns = html as NSString
        guard let anchorRegex = try? NSRegularExpression(pattern: #"<a\s+href="(/mh-[^"]+/)"[^>]*>"#, options: [.caseInsensitive]) else { return [] }
        let matches = anchorRegex.matches(in: html, options: [], range: NSRange(location: 0, length: ns.length))
        for m in matches {
            let hrefRange = m.range(at: 1)
            guard hrefRange.location != NSNotFound else { continue }
            let href = ns.substring(with: hrefRange)
            guard !seen.contains(href) else { continue }
            seen.insert(href)
            let windowStart = m.range.location + m.range.length
            let windowLength = min(600, ns.length - windowStart)
            guard windowLength > 0 else { continue }
            let window = ns.substring(with: NSRange(location: windowStart, length: windowLength))
            var title = ""
            var cover: String? = nil
            if let img = regexFirst(#"<img[^>]+src="([^"]+)"[^>]*title="([^"]*)""#, in: window, options: [.caseInsensitive]) {
                cover = img[1]
                title = img[2]
            } else if let img = regexFirst(#"<img[^>]+title="([^"]*)"[^>]*src="([^"]+)""#, in: window, options: [.caseInsensitive]) {
                title = img[1]
                cover = img[2]
            } else if let img = regexFirst(#"<img[^>]+src="([^"]+)""#, in: window, options: [.caseInsensitive]) {
                cover = img[1]
            }
            if title.isEmpty {
                if let p = regexFirst(#"<p>([^<]+)</p>"#, in: window) {
                    title = p[1]
                }
            }
            title = decodeEntities(title.trimmingCharacters(in: .whitespacesAndNewlines))
            if title.isEmpty {
                // 用地址 slug 当标题兜底
                title = href.replacingOccurrences(of: "/mh-", with: "").replacingOccurrences(of: "/", with: "")
            }
            let detailURL = absolutize(href, base: "https://www.manben.com")
            items.append(MangaItem(id: "manben:\(href)", title: title, coverURL: cover.map { absolutize($0, base: "https://www.manben.com") }, author: nil, latestChapter: nil, synopsis: nil, detailURL: detailURL, source: 2))
        }
        return items
    }

    private func parseManbenDetail(_ html: String, item: MangaItem) -> (chapters: [MangaChapter], item: MangaItem) {
        var enriched = item
        if let cover = regexFirst(#"<img class="cover" src="([^"]+)" alt="([^"]*)""#, in: html, options: [.caseInsensitive]) {
            enriched.coverURL = absolutize(cover[1], base: "https://www.manben.com")
            if !cover[2].isEmpty { enriched.title = decodeEntities(cover[2]) }
        }
        if let t = regexFirst(#"class="title">\s*([^<]+)"#, in: html) {
            enriched.title = decodeEntities(t[1].trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if let a = regexFirst(#"作者：\s*([^<\n]+)"#, in: html) {
            enriched.author = decodeEntities(a[1].trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if let latest = regexFirst(#"更新至：([^\s<]+)"#, in: html) {
            enriched.latestChapter = "更新至：" + latest[1]
        }
        let chapterLinks = regexGroups(#"<a href="(/m\d+/)"[^>]*>([^<]+)"#, in: html)
        var seen = Set<String>()
        var chapters: [MangaChapter] = []
        for groups in chapterLinks {
            guard groups.count >= 3 else { continue }
            let path = groups[1]
            guard !seen.contains(path) else { continue }
            seen.insert(path)
            let title = decodeEntities(groups[2].trimmingCharacters(in: .whitespacesAndNewlines))
            chapters.append(MangaChapter(id: path, title: title, url: absolutize(path, base: "https://www.manben.com"), order: chapters.count))
        }
        return (chapters, enriched)
    }

    /// 章节页图片：先解包内嵌的 Dean Edwards packer 取签名图链，失败再找直链 img。
    private func parseManbenChapterImages(_ html: String) -> [String] {
        if let unpacked = unpackManbenPacker(html) {
            let urls = regexGroups(#"https?://[^\s"'<>]+\.(?:jpg|jpeg|png|webp)(?:\?[^\s"'<>]*)?"#, in: unpacked, options: [.caseInsensitive])
                .map { $0[0] }
                .filter { $0.lowercased().contains("cdndm5") }
            var deduped: [String] = []
            var seen = Set<String>()
            for u in urls {
                guard !seen.contains(u) else { continue }
                seen.insert(u)
                deduped.append(u)
            }
            if !deduped.isEmpty { return deduped }
        }
        // 兜底：页里直链的漫画图（排除 UI 素材站 css122us）
        let imgs = regexGroups(#"<img[^>]+(?:data-src|src)="([^"]+)""#, in: html, options: [.caseInsensitive])
        var urls: [String] = []
        var seen = Set<String>()
        for groups in imgs {
            guard groups.count >= 2 else { continue }
            let raw = groups[1]
            let lower = raw.lowercased()
            if lower.contains("css122us") || lower.contains("logo") || lower.hasSuffix(".svg") { continue }
            let abs = absolutize(raw, base: "https://www.manben.com")
            guard !seen.contains(abs) else { continue }
            seen.insert(abs)
            urls.append(abs)
        }
        return urls
    }

    /// 解开漫本章节页里的 Dean Edwards packer：
    /// eval(function(p,a,c,k,e,d){...}('PAYLOAD',基数,个数,'词1|词2|...'.split('|'),0,{}))
    /// payload 里的单词是 36 进制下标，查字典还原。
    private func unpackManbenPacker(_ html: String) -> String? {
        guard html.contains("eval(function(p,a,c,k,e,d)") else { return nil }
        guard let groups = regexFirst(#"\}\('(.*?)',\d+,\d+,'([^']*)'\.split\('\|'\)"#, in: html, options: [.dotMatchesLineSeparators]) else { return nil }
        let payload = groups[1].replacingOccurrences(of: "\\'", with: "'")
        let dict = groups[2].components(separatedBy: "|")
        guard !dict.isEmpty else { return nil }
        guard let regex = try? NSRegularExpression(pattern: #"\b[A-Za-z0-9_$]+\b"#, options: []) else { return nil }
        let ns = payload as NSString
        let matches = regex.matches(in: payload, options: [], range: NSRange(location: 0, length: ns.length))
        var out = ""
        var cursor = 0
        for match in matches {
            let r = match.range
            if r.location > cursor {
                out += ns.substring(with: NSRange(location: cursor, length: r.location - cursor))
            }
            let token = ns.substring(with: r)
            if let n = Int(token, radix: 36), n < dict.count {
                // 注意：字典里可能有空串（如索引 1），标准解包器照样用空串替换，
                // 不能跳过——漫本的图链里 type= 的值就是空串，写成 type=1 会验签失败。
                out += dict[n]
            } else {
                out += token
            }
            cursor = r.location + r.length
        }
        if cursor < ns.length {
            out += ns.substring(from: cursor)
        }
        return out
    }

    // MARK: - Kindle漫画解析（已验通首页/详情；下载站，无在线章节）

    /// 首页：disp_divinfo("div_info_"+"N", 书地址, 封面, 边框, 标签…, 评分, 书名, 作者, …)
    private func parseKzoHome(_ html: String) -> [MangaItem] {
        var items: [MangaItem] = []
        var seen = Set<String>()
        let calls = regexGroups(#"disp_divinfo\(.*?\)"#, in: html, options: [.dotMatchesLineSeparators])
        for groups in calls {
            guard groups.count >= 1 else { continue }
            let call = groups[0]
            let quoted = regexGroups(#""([^"]*)""#, in: call)
            // quoted[0]="div_info_" [1]=序号 [2]=书地址 [3]=封面 [9]=评分 [10]=书名 [11]=作者
            guard quoted.count >= 12 else { continue }
            let bookURL = quoted[2][1]
            guard !bookURL.isEmpty, !seen.contains(bookURL) else { continue }
            seen.insert(bookURL)
            let title = decodeEntities(quoted[10][1])
            guard !title.isEmpty else { continue }
            let author = decodeEntities(quoted[11][1])
            let score = quoted[9][1]
            items.append(MangaItem(id: "kzo:\(bookURL)", title: title, coverURL: quoted[3][1], author: author.isEmpty ? nil : author, latestChapter: score.isEmpty ? nil : score + "分", synopsis: nil, detailURL: bookURL, source: 3))
        }
        return items
    }

    /// 详情页：标题 "书名 : 作者 [Kindle漫畫|epub漫畫] [kzo.moe]"，封面走 og:image。
    private func parseKzoDetail(_ html: String, item: MangaItem) -> MangaItem {
        var enriched = item
        if let t = regexFirst(#"<title>([^<]+?)\s*\[Kindle"#, in: html, options: [.caseInsensitive]) {
            let full = decodeEntities(t[1].trimmingCharacters(in: .whitespacesAndNewlines))
            let parts = full.components(separatedBy: " : ")
            if parts.count >= 2 {
                enriched.title = parts[0].trimmingCharacters(in: .whitespaces)
                enriched.author = parts[1].trimmingCharacters(in: .whitespaces)
            } else {
                enriched.title = full
            }
        }
        if let cover = regexFirst(#"<meta[^>]+property="og:image"[^>]+content="([^"]+)""#, in: html, options: [.caseInsensitive]) {
            enriched.coverURL = cover[1]
        }
        return enriched
    }

    // MARK: - 通用网络 / 文本工具

    /// 抓一个页面全文（浏览器 UA，15 秒超时；可选 Referer）。
    private func fetchText(_ urlString: String, referer: String?, completion: @escaping (Result<String, Error>) -> Void) {
        guard let url = URL(string: urlString) else {
            completion(.failure(NSError(domain: "MangaStore", code: -1, userInfo: [NSLocalizedDescriptionKey: "地址无效"])))
            return
        }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        if let referer = referer {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error = error {
                completion(.failure(error))
                return
            }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let data = data else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if code == 403 {
                    completion(.failure(NSError(domain: "MangaStore", code: 403, userInfo: [NSLocalizedDescriptionKey: "源拒绝访问（403），可能被风控拦截"])))
                } else {
                    completion(.failure(NSError(domain: "MangaStore", code: code, userInfo: [NSLocalizedDescriptionKey: "请求失败（HTTP \(code)）"])))
                }
                return
            }
            let text = String(decoding: data, as: UTF8.self)
            completion(.success(text))
        }.resume()
    }

    /// 网络错误转中文提示（403 单独说明，超时单独说明）。
    private func fetchErrorText(_ error: Error) -> String {
        let nsError = error as NSError
        if nsError.code == 403 { return "源拒绝访问（403），可能被风控拦截" }
        if nsError.code == NSURLErrorTimedOut { return "请求超时，请检查网络后重试" }
        if nsError.code == NSURLErrorNotConnectedToInternet { return "没有网络连接" }
        let desc = error.localizedDescription
        if desc.isEmpty { return "加载失败" }
        return desc
    }

    // MARK: - 正则 / 文本小工具

    /// 返回每处匹配的分组数组（[0] 是整段，[1...] 是捕获组；没匹配到的组给 ""）。
    private func regexGroups(_ pattern: String, in text: String, options: NSRegularExpression.Options = []) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let ns = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        return matches.map { m in
            (0..<m.numberOfRanges).map { i in
                let r = m.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
        }
    }

    /// 返回第一处匹配的分组数组，没有返回 nil。
    private func regexFirst(_ pattern: String, in text: String, options: NSRegularExpression.Options = []) -> [String]? {
        regexGroups(pattern, in: text, options: options).first
    }

    private func stripTags(_ s: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "<[^>]+>", options: []) else { return s }
        let range = NSRange(location: 0, length: (s as NSString).length)
        return regex.stringByReplacingMatches(in: s, options: [], range: range, withTemplate: "")
    }

    private func decodeEntities(_ s: String) -> String {
        var out = s
        let table: [(String, String)] = [
            ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""),
            ("&#39;", "'"), ("&#x27;", "'"), ("&nbsp;", " "), ("&hellip;", "…"), ("&mdash;", "—"),
        ]
        for (key, value) in table {
            out = out.replacingOccurrences(of: key, with: value)
        }
        return out
    }

    private func absolutize(_ href: String, base: String) -> String {
        let h = href.trimmingCharacters(in: .whitespaces)
        if h.hasPrefix("http://") || h.hasPrefix("https://") { return h }
        if h.hasPrefix("//") { return "https:" + h }
        guard let baseURL = URL(string: base), let url = URL(string: h, relativeTo: baseURL) else { return h }
        return url.absoluteURL.absoluteString
    }
}
