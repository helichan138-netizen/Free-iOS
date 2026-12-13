// FoodStore.swift —— 美食分区状态。
// 原 HowToCook / 招牌菜功能已全部移除；现在是暮光工具箱菜谱功能的原生 SwiftUI 移植：
// - 榜单：收藏 / 收藏榜 / 日榜 / 周榜 / 月榜，数字 rankType 1...4（API 不再认英文 day/week/month）。
// - 搜索：关键词分页搜索。
// - 详情：newstext HTML -> 食材 / 步骤 / 小贴士 / 步骤图。
// - 收藏：UserDefaults 持久化。
// - 缓存：榜单首页 + 详情 JSON + 图片本地缓存，断网优先显示缓存。
import Foundation

// MARK: - Models

struct CookbookItem: Identifiable, Codable, Hashable {
    let id: String
    let title: String
    let desc: String
    let cover: String
    let views: String
    let classid: String

    enum CodingKeys: String, CodingKey {
        case id, title, cover, views, classid, smalltext
        case desc = "ftitle"
    }

    init(id: String, title: String, desc: String, cover: String, views: String, classid: String = "") {
        self.id = id
        self.title = title
        self.desc = desc
        self.cover = cover
        self.views = views
        self.classid = classid
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        let ftitle = try c.decodeIfPresent(String.self, forKey: .desc) ?? ""
        cover = try c.decodeIfPresent(String.self, forKey: .cover) ?? ""
        views = try c.decodeIfPresent(String.self, forKey: .views) ?? "0"
        classid = try c.decodeIfPresent(String.self, forKey: .classid) ?? ""
        // smalltext 是旧字段，ftitle 为空时用它兜底。
        let alt = try c.decodeIfPresent(String.self, forKey: .smalltext) ?? ""
        desc = ftitle.isEmpty ? alt : ftitle
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(desc, forKey: .desc)
        try c.encode(cover, forKey: .cover)
        try c.encode(views, forKey: .views)
        try c.encode(classid, forKey: .classid)
    }
}

struct CookbookStep: Identifiable, Codable, Hashable {
    let id: String
    let text: String
    let images: [String]
    init(id: String = UUID().uuidString, text: String, images: [String] = []) {
        self.id = id
        self.text = text
        self.images = images
    }
}

struct CookbookDetail: Codable, Hashable {
    let id: String
    let title: String
    let cover: String
    let desc: String
    let ingredients: [String]
    let steps: [CookbookStep]
    let tips: [String]

    var isEmpty: Bool { ingredients.isEmpty && steps.isEmpty && tips.isEmpty }
}

// MARK: - API response

private struct CookbookListResponse: Decodable {
    let success: Int
    let data: [CookbookItem]?
}

private struct CookbookDetailResponse: Decodable {
    let success: Int
    let data: DetailRaw?
}

struct DetailRaw: Decodable {
    let id: String?
    let title: String?
    let ftitle: String?
    let smalltext: String?
    let titlepic: String?
    let newstext: String?
}

// MARK: - Store

final class FoodStore: ObservableObject {
    private let defaults = UserDefaults.standard
    private let session = URLSession.shared

    private static let base = "https://www.cookbooksoft.com/e/extend/api/index.php"
    private static let common = "&versition=3.3.2&appid=com.jingrui.cookbook&key=28e263a957c4c&versionCode=30320"

    /// 暮光原版 4 个榜单 tab + 本地收藏 tab。
    /// rankType 实测 API 只认数字 1/2/3/4，传入 day/week/month 返回 data:false。
    static let rankTabs: [(label: String, rankType: String)] = [
        ("收藏", "fav"),
        ("收藏榜", "1"),
        ("日榜", "2"),
        ("周榜", "3"),
        ("月榜", "4"),
    ]

    @Published var selectedTab = 0
    @Published var rankItems: [CookbookItem] = []
    @Published var rankLoading = false
    @Published var rankLoadingMore = false
    @Published var rankError: String?
    @Published var rankPage = 1
    @Published var rankHasMore = true
    @Published var rankCacheNote: String?

    @Published var searchText = ""
    @Published var searchItems: [CookbookItem] = []
    @Published var searchLoading = false
    @Published var searchLoadingMore = false
    @Published var searchError: String?
    @Published var searchPage = 1
    @Published var searchHasMore = true
    @Published var hasSearched = false

    @Published var favoriteIds: [String] = []
    @Published var favoriteItems: [CookbookItem] = []

    @Published var selectedDetailItem: CookbookItem?
    @Published var selectedDetail: CookbookDetail?
    @Published var detailLoading = false
    @Published var detailError: String?

    private var ready = false
    private var detailCache: [String: CookbookDetail] = [:]

    init() {
        favoriteIds = defaults.stringArray(forKey: "cookbook.favoriteIds") ?? []
        loadFavorites()
        loadRankCache()
    }

    // MARK: Entry

    func ensureReady() {
        if ready { return }
        ready = true
        refresh()
    }

    func selectTab(_ tab: Int) {
        guard tab != selectedTab else { return }
        selectedTab = tab
        rankError = nil
        let type = Self.rankTabs[tab].rankType
        if type == "fav" {
            loadFavorites()
            rankItems = favoriteItems
            rankCacheNote = nil
        } else {
            loadRankCache()
            refresh()
        }
    }

    func refresh() {
        if selectedTab == 0 {
            loadFavorites()
            rankItems = favoriteItems
            return
        }
        loadRank(page: 1, append: false)
    }

    func loadMoreRank() {
        guard selectedTab > 0, rankHasMore, !rankLoadingMore else { return }
        loadRank(page: rankPage + 1, append: true)
    }

    // MARK: Rank

    private func rankURL(page: Int) -> URL? {
        let type = Self.rankTabs[selectedTab].rankType
        return URL(string: "\(Self.base)?m=cookbook&c=rank&rankType=\(type)&page=\(page)\(Self.common)")
    }

    private func loadRank(page: Int, append: Bool) {
        guard let url = rankURL(page: page) else { return }
        if append { rankLoadingMore = true } else { rankLoading = true; rankError = nil }
        fetchDecoded(CookbookListResponse.self, url: url) { [weak self] result in
            guard let self = self else { return }
            DispatchQueue.main.async {
                if append { self.rankLoadingMore = false } else { self.rankLoading = false }
                switch result {
                case .success(let resp):
                    guard resp.success == 0, let items = resp.data else {
                        self.rankError = "榜单暂时不可用，点一下重试"
                        return
                    }
                    if append {
                        var seen = Set(self.rankItems.map(\.id))
                        self.rankItems.append(contentsOf: items.filter { seen.insert($0.id).inserted })
                    } else {
                        self.rankItems = items
                    }
                    self.rankPage = page
                    self.rankHasMore = !items.isEmpty
                    self.rankError = nil
                    self.rankCacheNote = nil
                    if page == 1 { self.saveRankCache(items) }
                case .failure:
                    self.rankError = self.rankItems.isEmpty ? "菜谱加载失败，点一下重试" : nil
                    self.rankCacheNote = "刷新失败，显示缓存"
                }
            }
        }
    }

    // MARK: Search

    func submitSearch() {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        hasSearched = true
        searchPage = 1
        searchItems = []
        searchHasMore = true
        searchError = nil
        searchLoading = true
        loadSearch(query: q, page: 1, append: false)
    }

    func loadMoreSearch() {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, searchHasMore, !searchLoadingMore else { return }
        loadSearch(query: q, page: searchPage + 1, append: true)
    }

    private func loadSearch(query: String, page: Int, append: Bool) {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        guard let url = URL(string: "\(Self.base)?m=cookbook&c=search&keyword=\(encoded)&page=\(page)\(Self.common)") else { return }
        if append { searchLoadingMore = true } else { searchLoading = true; searchError = nil }
        fetchDecoded(CookbookListResponse.self, url: url) { [weak self] result in
            guard let self = self else { return }
            DispatchQueue.main.async {
                if append { self.searchLoadingMore = false } else { self.searchLoading = false }
                switch result {
                case .success(let resp):
                    guard resp.success == 0, let items = resp.data else {
                        self.searchError = "搜索失败，换个关键词试试"
                        return
                    }
                    if append {
                        var seen = Set(self.searchItems.map(\.id))
                        self.searchItems.append(contentsOf: items.filter { seen.insert($0.id).inserted })
                    } else {
                        self.searchItems = items
                    }
                    self.searchPage = page
                    self.searchHasMore = !items.isEmpty
                    self.searchError = nil
                case .failure:
                    self.searchError = "网络异常，点一下重试"
                }
            }
        }
    }

    // MARK: Detail

    func openDetail(_ item: CookbookItem) {
        selectedDetailItem = item
        detailError = nil
        if let cached = detailCache[item.id] {
            selectedDetail = cached
            detailLoading = false
            return
        }
        if let cached = loadDetailCache(id: item.id) {
            detailCache[item.id] = cached
            selectedDetail = cached
            detailLoading = false
            return
        }
        selectedDetail = nil
        detailLoading = true
        guard let url = URL(string: "\(Self.base)?m=cookbook&c=detail&id=\(item.id)\(Self.common)") else {
            detailLoading = false
            detailError = "菜谱地址异常"
            return
        }
        fetchDecoded(CookbookDetailResponse.self, url: url) { [weak self] result in
            guard let self = self else { return }
            DispatchQueue.main.async {
                self.detailLoading = false
                switch result {
                case .success(let resp):
                    guard resp.success == 0, let raw = resp.data else {
                        self.detailError = "这道菜暂时打不开"
                        return
                    }
                    let detail = CookbookParser.parseDetail(raw: raw)
                    self.detailCache[item.id] = detail
                    self.selectedDetail = detail
                    self.saveDetailCache(detail)
                case .failure:
                    self.detailError = "网络异常，点一下重试"
                }
            }
        }
    }

    func closeDetail() {
        selectedDetailItem = nil
        selectedDetail = nil
        detailError = nil
    }

    // MARK: Favorite

    func isFavorite(_ id: String) -> Bool { favoriteIds.contains(id) }

    func toggleFavorite(_ item: CookbookItem) {
        if let i = favoriteIds.firstIndex(of: item.id) {
            favoriteIds.remove(at: i)
            favoriteItems.removeAll { $0.id == item.id }
        } else {
            favoriteIds.insert(item.id, at: 0)
            var items = favoriteItems
            if !items.contains(where: { $0.id == item.id }) {
                items.insert(item, at: 0)
            }
            favoriteItems = items
        }
        defaults.set(favoriteIds, forKey: "cookbook.favoriteIds")
        saveFavorites()
        if selectedTab == 0 { rankItems = favoriteItems }
    }

    private func loadFavorites() {
        favoriteIds = defaults.stringArray(forKey: "cookbook.favoriteIds") ?? []
        var items: [CookbookItem] = []
        for id in favoriteIds {
            if let d = loadDetailCache(id: id) {
                items.append(CookbookItem(id: id, title: d.title, desc: d.desc, cover: d.cover, views: ""))
            }
        }
        favoriteItems = items
    }

    private func saveFavorites() {
        var all = favoriteItems
        for id in favoriteIds where !all.contains(where: { $0.id == id }) {
            all.append(CookbookItem(id: id, title: "已收藏菜谱 \(id)", desc: "", cover: "", views: ""))
        }
        favoriteItems = all
    }

    // MARK: Cache

    private func cacheDir() -> URL? {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        return base?.appendingPathComponent("cookbook", isDirectory: true)
    }

    private func ensureCacheDir() -> URL? {
        guard let dir = cacheDir() else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func rankCacheKey() -> String { "cookbook.rank.\(Self.rankTabs[selectedTab].rankType).page1" }

    private func loadRankCache() {
        guard let data = defaults.data(forKey: rankCacheKey()),
              let items = try? JSONDecoder().decode([CookbookItem].self, from: data),
              !items.isEmpty else { return }
        rankItems = items
        rankCacheNote = "已缓存 · 进入后自动刷新"
    }

    private func saveRankCache(_ items: [CookbookItem]) {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: rankCacheKey())
        }
    }

    private func detailCacheURL(id: String) -> URL? {
        let safe = id.isEmpty ? "unknown" : id
        return ensureCacheDir()?.appendingPathComponent("detail-\(safe).json")
    }

    private func saveDetailCache(_ detail: CookbookDetail) {
        guard let url = detailCacheURL(id: detail.id),
              let data = try? JSONEncoder().encode(detail) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func loadDetailCache(id: String) -> CookbookDetail? {
        guard let url = detailCacheURL(id: id),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CookbookDetail.self, from: data)
    }

    // MARK: Networking

    private func fetchDecoded<T: Decodable>(_ type: T.Type, url: URL, completion: @escaping (Result<T, Error>) -> Void) {
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        session.dataTask(with: req) { data, response, error in
            if let error = error { completion(.failure(error)); return }
            guard let data = data,
                  (response as? HTTPURLResponse)?.statusCode == 200 else {
                completion(.failure(NSError(domain: "cookbook.http", code: -1)))
                return
            }
            do {
                let value = try JSONDecoder().decode(T.self, from: data)
                completion(.success(value))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }

    static func imageURL(_ string: String) -> URL? {
        var s = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("http://") {
            s = "https://" + String(s.dropFirst("http://".count))
        }
        guard let encoded = s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: encoded) else { return nil }
        return url
    }
}

// MARK: - HTML parser

enum CookbookParser {
    static func parseDetail(raw: DetailRaw) -> CookbookDetail {
        let html = raw.newstext ?? ""
        let text = html.replacingOccurrences(of: "\\\"", with: "\"")
        let blocks = extractBlocks(from: text)
        var ingredients: [String] = []
        var steps: [CookbookStep] = []
        var tips: [String] = []

        for block in blocks {
            let line = clean(block.text)
            guard !line.isEmpty else { continue }
            let imgSources = block.images.compactMap { FoodStore.imageURL($0)?.absoluteString }

            if match(line, patterns: ["^食材[:：]?", "^主料[:：]?", "^用料[:：]?", "^原料[:：]?", "^配料[:：]?", "^食材准备[:：]?", "^准备食材[:：]?"]) {
                let value = valueAfterLabel(line)
                if !value.isEmpty, imgSources.isEmpty { ingredients.append(value) }
            } else if match(line, patterns: ["^小贴士[:：]?", "^温馨提示[:：]?", "^烹饪技巧[:：]?", "^烹饪小贴士[:：]?", "^小诀窍[:：]?"]) {
                let value = valueAfterLabel(line)
                if !value.isEmpty { tips.append(value) }
            } else if isStepHeader(line) || !imgSources.isEmpty || !steps.isEmpty {
                if isStepHeader(line) {
                    let value = valueAfterLabel(line)
                    if !value.isEmpty {
                        steps.append(CookbookStep(text: value, images: imgSources))
                    } else if !imgSources.isEmpty {
                        steps.append(CookbookStep(text: "", images: imgSources))
                    }
                } else {
                    var last = steps.removeLast()
                    if !line.isEmpty {
                        last = CookbookStep(id: last.id, text: last.text.isEmpty ? line : last.text + " " + line, images: last.images)
                    }
                    if !imgSources.isEmpty {
                        last = CookbookStep(id: last.id, text: last.text, images: last.images + imgSources)
                    }
                    steps.append(last)
                }
            } else if ingredients.isEmpty {
                ingredients.append(line)
            } else if !steps.isEmpty {
                var last = steps.removeLast()
                last = CookbookStep(id: last.id, text: last.text + " " + line, images: last.images)
                steps.append(last)
            }
        }

        // 兜底：完全没解析出来时，用 smalltext 里的“步骤1...”粗切。
        if ingredients.isEmpty && steps.isEmpty,
           let small = raw.smalltext, !small.isEmpty {
            let pieces = small.components(separatedBy: .decimalDigits)
            steps = pieces.map { clean($0) }.filter { $0.count > 3 }.enumerated().map {
                CookbookStep(id: "fallback-\($0.offset)", text: $0.element)
            }
        }

        return CookbookDetail(
            id: raw.id ?? "",
            title: raw.title ?? "",
            cover: raw.titlepic ?? "",
            desc: (raw.ftitle?.isEmpty == false ? raw.ftitle : raw.smalltext) ?? "",
            ingredients: dedupe(ingredients),
            steps: steps,
            tips: dedupe(tips)
        )
    }

    private struct Block { let text: String; let images: [String] }

    private static func extractBlocks(from html: String) -> [Block] {
        var blocks: [Block] = []
        let pattern = "<(?:div|p|li)[^>]*>(.*?)</(?:div|p|li)>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        let range = NSRange(html.startIndex..., in: html)
        for m in regex.matches(in: html, range: range) {
            guard let innerRange = Range(m.range(at: 1), in: html) else { continue }
            let inner = String(html[innerRange])
            let plain = stripTags(inner)
            var images: [String] = []
            if let imgRegex = try? NSRegularExpression(pattern: "<img[^>]*src\\s*=\\s*[\"']?([^\"'>\\s]+)", options: .caseInsensitive) {
                let ir = NSRange(inner.startIndex..., in: inner)
                for im in imgRegex.matches(in: inner, range: ir) {
                    if let r = Range(im.range(at: 1), in: inner) {
                        images.append(String(inner[r]))
                    }
                }
            }
            blocks.append(Block(text: plain, images: images))
        }
        if blocks.isEmpty {
            blocks = html.components(separatedBy: .newlines).map { Block(text: $0, images: []) }
        }
        return blocks
    }

    private static func stripTags(_ s: String) -> String {
        var out = s
        if let regex = try? NSRegularExpression(pattern: "<[^>]+>", options: []) {
            let r = NSRange(out.startIndex..., in: out)
            out = regex.stringByReplacingMatches(in: out, range: r, withTemplate: "")
        }
        return clean(out)
    }

    private static func clean(_ s: String) -> String {
        var out = s
        out = out.replacingOccurrences(of: "&nbsp;", with: " ")
        out = out.replacingOccurrences(of: "&amp;", with: "&")
        out = out.replacingOccurrences(of: "&lt;", with: "<")
        out = out.replacingOccurrences(of: "&gt;", with: ">")
        out = out.replacingOccurrences(of: "&quot;", with: "\"")
        out = out.replacingOccurrences(of: "\u{00A0}", with: " ")
        out = out.replacingOccurrences(of: "\\/", with: "/")
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func match(_ line: String, patterns: [String]) -> Bool {
        for p in patterns {
            guard let regex = try? NSRegularExpression(pattern: p, options: .caseInsensitive) else { continue }
            if regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                return true
            }
        }
        return false
    }

    private static func isStepHeader(_ line: String) -> Bool {
        let p = "^(?:步骤|做法|第)\\s*\\d+\\s*步?\\s*[：:、.]?\\s*(.*)$"
        return match(line, patterns: [p])
    }

    private static func valueAfterLabel(_ line: String) -> String {
        if let i = line.firstIndex(of: "：") { return String(line[line.index(after: i)...]).trimmingCharacters(in: .whitespacesAndNewlines) }
        if let i = line.firstIndex(of: ":") { return String(line[line.index(after: i)...]).trimmingCharacters(in: .whitespacesAndNewlines) }
        if let i = line.firstIndex(of: "、") { return String(line[line.index(after: i)...]).trimmingCharacters(in: .whitespacesAndNewlines) }
        return line
    }

    private static func dedupe(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }
}
