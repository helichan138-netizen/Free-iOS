// NewsStore.swift —— 新闻分区状态（原生界面，不走 WebView）。
// 数据源（2026-11-20 实测，详见 ~/workspace/free-ios/news-sources-2026-11-20.md）：
//  头条：中新网即时 RSS + 新浪 RSS（两个都取，合并去重，按时间排）；
//  热榜：NewsNow 演示站 /api/s?id=（主）→ hot.baiwumm.com/api/（备）
//        → 一手接口（百度 / B站 / 微博 ajax；知乎走 RSSHub 社区实例；
//        抖音没有实测可用的一手接口）；
//  科技：IT之家 RSS；国际：中新网国际 RSS + 新浪国际 RSS（中文来源）。
//  娱乐：B站娱乐分区排行 rid=5（明星/娱乐杂谈）；娱乐 RSS 全死（中新网
//  ent.xml 0 条、新浪 hot_roll 0 条、网易/搜狐/凤凰/腾讯 404 或跳转）。
// 全部免费免 Key；每个请求 15 秒超时；失败回退 + 本地缓存（先显示缓存再刷新）。
// 各源只展示标题 + 来源 + 跳转原文链接，不存全文、不搬运正文。
import Foundation

// MARK: - 数据模型

/// 一条新闻/热榜：标题 + 来源 + 原文链接 + 显示时间 + 热度（热榜才有）。
struct NewsItem: Identifiable, Codable {
    /// 用原文链接当 id（唯一）；没链接时用来源+标题拼。
    var id: String { url.isEmpty ? "\(source)|\(title)" : url }
    let title: String
    let source: String
    let url: String
    /// 显示用的时间（如 11-20 00:13；热榜一般没有时间，空着）。
    let time: String
    /// 热度（如“7.5万”/“3378 万热度”/“123 points”；RSS 新闻没有，nil）。
    let heat: String?
    /// 排序用的时间戳（pubDate 解析出来的；解析失败或没有时间记 0，排后面）。
    let sortDate: TimeInterval
    /// 配图（RSS 的 enclosure / media:thumbnail / description 里第一张图；
    /// 没有就 nil，列表用来源色块代替——中新网/新浪 RSS 实测不带图）。
    let imageUrl: String?

    /// 显式初始化器：Codable 结构体加带默认值的字段后，合成初始化器
    /// 不认这个参数（2026-11-23 构建报 extra argument 'imageUrl'），
    /// 必须显式写出来；imageUrl 默认为 nil，老调用点不用改。
    init(title: String, source: String, url: String, time: String, heat: String?, sortDate: TimeInterval, imageUrl: String? = nil) {
        self.title = title
        self.source = source
        self.url = url
        self.time = time
        self.heat = heat
        self.sortDate = sortDate
        self.imageUrl = imageUrl
    }
}

// MARK: - RSS 解析

/// 最小 RSS 解析器：只取 item 的 title / link / pubDate（新闻分区用）。
/// XMLParser + buffer + CDATA 的写法，不引第三方库；description 只用来
/// 找第一张图（没有就留空，列表用来源色块代替）。
private final class NewsRssParser: NSObject, XMLParserDelegate {
    private let source: String
    private var items: [NewsItem] = []
    private var inItem = false
    private var currentElement = ""
    private var currentTitle = ""
    private var currentLink = ""
    private var currentDate = ""
    private var currentImage = ""
    private var buffer = ""

    init(source: String) { self.source = source }

    func parse(data: Data) -> [NewsItem] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        _ = parser.parse()
        return items
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "item" {
            inItem = true
            currentTitle = ""
            currentLink = ""
            currentDate = ""
            currentImage = ""
        }
        // 配图：enclosure / media:thumbnail / media:content 的 url 属性。
        if inItem, currentImage.isEmpty,
           (elementName == "enclosure" || elementName == "media:thumbnail" || elementName == "media:content"),
           let u = attributeDict["url"], !u.isEmpty {
            currentImage = u
        }
        currentElement = elementName
        buffer = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let s = String(data: CDATABlock, encoding: .utf8) { buffer += s }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        guard inItem else { return }
        switch elementName {
        case "title": currentTitle += buffer
        case "link": currentLink += buffer
        case "pubDate": currentDate += buffer
        case "description":
            // description 里第一张 <img src="..."> 也算配图。
            if currentImage.isEmpty, let u = Self.firstImageURL(in: buffer) {
                currentImage = u
            }
        case "item":
            inItem = false
            let link = currentLink.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = currentTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !link.isEmpty && !title.isEmpty {
                let rawDate = currentDate.trimmingCharacters(in: .whitespacesAndNewlines)
                let (display, stamp) = Self.formatPubDate(rawDate)
                let img = currentImage.trimmingCharacters(in: .whitespacesAndNewlines)
                items.append(NewsItem(title: title, source: source, url: link, time: display, heat: nil, sortDate: stamp, imageUrl: img.isEmpty ? nil : img))
            }
        default: break
        }
        buffer = ""
    }

    /// 从一段 HTML 里找第一张 <img src="...">（双引号为主，单引号也认）。
    static func firstImageURL(in html: String) -> String? {
        // 2026-11-23（科技 IT之家无图）：描述里的 <img> 是 HTML 转义过
        // 的（&lt;img src=&quot;…&quot;），直接找 src=" 找不到；先反转义
        // 再找。&amp; 最后换，避免 &amp;lt; 被两次解开。
        let unescaped = html
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
        for quote in ["\"", "'"] {
            if let r = unescaped.range(of: "src=\(quote)") {
                let rest = unescaped[r.upperBound...]
                if let end = rest.firstIndex(of: Character(quote)) {
                    let u = String(rest[..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !u.isEmpty { return u }
                }
            }
        }
        return nil
    }

    /// pubDate 是 RFC 822（如 Fri, 20 Nov 2026 00:13:45 +0800）：显示成 MM-dd HH:mm，
    /// 同时留时间戳给头条合并排序用；解析失败就原样显示、时间戳记 0。
    /// DateFormatter 创建很贵（约毫秒级），原来每条新闻都新建两个，
    /// 头条三源并行能到上百条；只建一次共用（解析都在主线程跑，共享安全）。
    private static let rssInputFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return f
    }()
    private static let rssOutputFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    static func formatPubDate(_ raw: String) -> (String, TimeInterval) {
        guard !raw.isEmpty else { return ("", 0) }
        if let date = rssInputFormatter.date(from: raw) {
            return (rssOutputFormatter.string(from: date), date.timeIntervalSince1970)
        }
        return (raw, 0)
    }
}

// MARK: - 新闻状态

final class NewsStore: ObservableObject {
    private let defaults = UserDefaults.standard

    /// 标签页：0 头条 / 1 热榜 / 2 科技 / 3 国际 / 4 娱乐。
    /// 默认 4（娱乐）：用户 2026-11-20 20:11 要求娱乐放第一位，进分区就先看娱乐。
    @Published var selectedTab = 4
    /// 热榜子源：weibo / zhihu / bilibili / douyin / baidu（默认微博）。
    @Published var hotSource = "weibo"

    @Published var headlineItems: [NewsItem] = []
    @Published var hotItems: [NewsItem] = []
    @Published var techItems: [NewsItem] = []
    @Published var intlItems: [NewsItem] = []
    @Published var entItems: [NewsItem] = []

    @Published var headlineLoading = false
    @Published var hotLoading = false
    @Published var techLoading = false
    @Published var intlLoading = false
    @Published var entLoading = false

    @Published var headlineError: String?
    @Published var hotError: String?
    @Published var techError: String?
    @Published var intlError: String?
    @Published var entError: String?

    /// 正在显示缓存时的小字提示（上次更新时间 / 刷新失败）。
    @Published var headlineCacheNote: String?
    @Published var hotCacheNote: String?
    @Published var techCacheNote: String?
    @Published var intlCacheNote: String?
    @Published var entCacheNote: String?

    private var ready = false
    /// 正在加载的 tab（防重复拉）；热榜切子源时先清掉再重拉。
    private var loadingTabs: Set<Int> = []
    /// 热榜加载代次：切子源时 +1，旧链路的回调对不上代次就丢弃，
    /// 不会把旧子源的结果写进新子源的列表。
    private var hotGen = 0

    // MARK: 入口

    /// 进新闻分区时调一次（NewsView.onAppear 调）。
    func ensureReady() {
        if ready { return }
        ready = true
        loadTab(selectedTab)
    }

    /// 刷新当前 tab（右上角刷新按钮 / 失败重试）。
    func refresh() {
        loadTab(selectedTab, force: true)
    }

    /// 切标签页：没数据才加载（有数据直接显示，不重复拉）。
    func selectTab(_ tab: Int) {
        guard tab != selectedTab else { return }
        selectedTab = tab
        loadTab(tab)
    }

    /// 切热榜子源：清空当前列表、显示新子源的缓存、重新加载。
    func selectHotSource(_ source: String) {
        guard source != hotSource else { return }
        hotSource = source
        hotItems = []
        hotError = nil
        hotCacheNote = nil
        hotGen += 1
        loadingTabs.remove(1)
        loadTab(1)
    }

    private func loadTab(_ tab: Int, force: Bool = false) {
        switch tab {
        case 0:
            if !force && !headlineItems.isEmpty { return }
            loadHeadlines()
        case 1:
            if !force && !hotItems.isEmpty { return }
            loadHot()
        case 2:
            if !force && !techItems.isEmpty { return }
            loadTech()
        case 3:
            if !force && !intlItems.isEmpty { return }
            loadIntl()
        default:
            if !force && !entItems.isEmpty { return }
            loadEntertainment()
        }
    }

    // MARK: 通用请求

    /// 15 秒超时 + iPhone UA；回调统一回主线程（解析和状态更新都在主线程）。
    private func fetchData(url: URL, headers: [String: String] = [:], completion: @escaping (Data?, Int?) -> Void) {
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        for (key, value) in headers {
            req.setValue(value, forHTTPHeaderField: key)
        }
        URLSession.shared.dataTask(with: req) { data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode
            DispatchQueue.main.async {
                completion(data, code)
            }
        }.resume()
    }

    private static func jsonObject(_ data: Data) -> Any? {
        try? JSONSerialization.jsonObject(with: data)
    }

    /// 热度数字格式化：75246 → “7.5万”，120000 → “12万”，74043 → “7.4万”。
    private static func formatHeat(_ n: Double) -> String {
        if n >= 10000 {
            let v = n / 10000
            if v.truncatingRemainder(dividingBy: 1) == 0 {
                return "\(Int(v))万"
            }
            return String(format: "%.1f万", v)
        }
        return "\(Int(n))"
    }

    /// 热榜子源 id → 显示名（NewsNow 和 baiwumm 两边都用同一个 id）。
    private static func hotSourceLabel(_ source: String) -> String {
        switch source {
        case "weibo": return "微博"
        case "zhihu": return "知乎"
        case "bilibili": return "B站"
        case "douyin": return "抖音"
        case "baidu": return "百度"
        default: return source
        }
    }

    /// 取一个 RSS 源的新闻列表（非 200 或解析为空都回 []，调用方决定回退）。
    private func fetchRSS(urlString: String, source: String, completion: @escaping ([NewsItem]) -> Void) {
        guard let url = URL(string: urlString) else { completion([]); return }
        fetchData(url: url) { data, code in
            guard let data = data, code == 200 else { completion([]); return }
            completion(NewsRssParser(source: source).parse(data: data))
        }
    }

    /// 今日头条热点（2026-11-23：头条要真实新闻图片，中新/新浪 RSS
    /// 不带图、文章页也没有 og:image；今日头条 feed 自带 image_url，
    /// 15 条全有真图，source_url 是文章地址，behot_time 是时间戳）。
    /// category：news_hot（头条）/ news_world（国际）。
    private func fetchToutiaoHeadlines(category: String = "news_hot", completion: @escaping ([NewsItem]) -> Void) {
        guard let url = URL(string: "https://www.toutiao.com/api/pc/feed/?category=\(category)") else { completion([]); return }
        fetchData(url: url) { data, code in
            guard let data = data, code == 200,
                  let obj = Self.jsonObject(data) as? [String: Any],
                  let list = obj["data"] as? [[String: Any]] else { completion([]); return }
            var items: [NewsItem] = []
            let df = DateFormatter()
            df.dateFormat = "MM-dd HH:mm"
            for it in list {
                guard let title = it["title"] as? String, !title.isEmpty else { continue }
                let img = (it["image_url"] as? String) ?? ""
                let imageUrl: String? = img.isEmpty ? nil : (img.hasPrefix("http") ? img : "https:" + img)
                var link = (it["source_url"] as? String) ?? ""
                if !link.isEmpty && !link.hasPrefix("http") {
                    link = "https://www.toutiao.com" + link
                }
                let stamp = (it["behot_time"] as? TimeInterval) ?? 0
                let time = stamp > 0 ? df.string(from: Date(timeIntervalSince1970: stamp)) : ""
                let source = (it["source"] as? String) ?? "今日头条"
                items.append(NewsItem(title: title, source: source, url: link, time: time, heat: nil, sortDate: stamp, imageUrl: imageUrl))
            }
            completion(items)
        }
    }

    // MARK: 缓存（UserDefaults，news_cache_<tab>，带时间戳）

    private struct NewsCache: Codable {
        let savedAt: Double
        let items: [NewsItem]
    }

    /// 热榜按子源分开存（news_cache_1_weibo…），不然五个子源会互相覆盖。
    private func cacheKey(tab: Int, hotSource: String? = nil) -> String {
        if tab == 1, let s = hotSource { return "news_cache_1_\(s)" }
        return "news_cache_\(tab)"
    }

    private func readCache(tab: Int, hotSource: String? = nil) -> NewsCache? {
        guard let d = defaults.data(forKey: cacheKey(tab: tab, hotSource: hotSource)),
              let c = try? JSONDecoder().decode(NewsCache.self, from: d) else { return nil }
        return c
    }

    private func saveCache(tab: Int, hotSource: String? = nil, items: [NewsItem]) {
        let c = NewsCache(savedAt: Date().timeIntervalSince1970, items: items)
        if let d = try? JSONEncoder().encode(c) {
            defaults.set(d, forKey: cacheKey(tab: tab, hotSource: hotSource))
        }
    }

    private func cacheNoteText(savedAt: Double) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return "已缓存 · 上次更新 \(f.string(from: Date(timeIntervalSince1970: savedAt)))"
    }

    // MARK: 头条（中新网 RSS + 新浪 RSS + 今日头条，合并去重，按时间排）

    private func loadHeadlines() {
        guard !loadingTabs.contains(0) else { return }
        loadingTabs.insert(0)
        headlineError = nil
        if headlineItems.isEmpty, let cached = readCache(tab: 0) {
            headlineItems = cached.items
            headlineCacheNote = cacheNoteText(savedAt: cached.savedAt)
        }
        headlineLoading = headlineItems.isEmpty
        let group = DispatchGroup()
        var merged: [NewsItem] = []
        group.enter()
        fetchRSS(urlString: "https://www.chinanews.com.cn/rss/scroll-news.xml", source: "中新网") { items in
            merged.append(contentsOf: items)
            group.leave()
        }
        group.enter()
        fetchRSS(urlString: "https://rss.sina.com.cn/news/china/focus15.xml", source: "新浪新闻") { items in
            merged.append(contentsOf: items)
            group.leave()
        }
        group.enter()
        fetchToutiaoHeadlines { items in
            merged.append(contentsOf: items)
            group.leave()
        }
        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            if merged.isEmpty {
                self.loadingTabs.remove(0)
                self.headlineLoading = false
                if self.headlineItems.isEmpty {
                    self.headlineError = "加载失败：头条打不开，点一下重试"
                } else {
                    self.headlineCacheNote = "刷新失败，显示缓存"
                }
                return
            }
            // 去重（按 url）+ 按时间倒序（没时间的排后面），同时间保持原顺序。
            var seen = Set<String>()
            var dedup: [NewsItem] = []
            for item in merged where seen.insert(item.url).inserted { dedup.append(item) }
            let sorted = dedup.enumerated().sorted { a, b in
                if a.element.sortDate != b.element.sortDate { return a.element.sortDate > b.element.sortDate }
                return a.offset < b.offset
            }.map { $0.element }
            self.finishHeadlines(Array(sorted.prefix(50)))
        }
    }

    private func finishHeadlines(_ items: [NewsItem]) {
        loadingTabs.remove(0)
        headlineLoading = false
        headlineItems = items
        headlineError = nil
        headlineCacheNote = nil
        saveCache(tab: 0, items: items)
    }

    // MARK: 热榜（NewsNow → baiwumm → 一手接口）

    private func loadHot() {
        guard !loadingTabs.contains(1) else { return }
        loadingTabs.insert(1)
        hotError = nil
        let source = hotSource
        let gen = hotGen
        if hotItems.isEmpty, let cached = readCache(tab: 1, hotSource: source) {
            hotItems = cached.items
            hotCacheNote = cacheNoteText(savedAt: cached.savedAt)
        }
        hotLoading = hotItems.isEmpty
        fetchHotNewsNow(source: source) { [weak self] items in
            guard let self = self, gen == self.hotGen else { return }
            if !items.isEmpty { self.finishHot(items, source: source); return }
            self.fetchHotBaiwumm(source: source) { items2 in
                guard gen == self.hotGen else { return }
                if !items2.isEmpty { self.finishHot(items2, source: source); return }
                self.fetchHotFirstHand(source: source) { items3 in
                    guard gen == self.hotGen else { return }
                    if !items3.isEmpty { self.finishHot(items3, source: source); return }
                    self.loadingTabs.remove(1)
                    self.hotLoading = false
                    if self.hotItems.isEmpty {
                        self.hotError = "加载失败：热榜打不开，点一下重试"
                    } else {
                        self.hotCacheNote = "刷新失败，显示缓存"
                    }
                }
            }
        }
    }

    private func finishHot(_ items: [NewsItem], source: String) {
        guard source == hotSource else { return }
        loadingTabs.remove(1)
        hotLoading = false
        hotItems = items
        hotError = nil
        hotCacheNote = nil
        saveCache(tab: 1, hotSource: source, items: items)
    }

    /// 热榜主源：NewsNow 演示站（66 个源聚合，免 Key）。
    /// 注意：旧文档的 /api/sources/weibo 只回 SPA 首页，要用 /api/s?id=。
    private func fetchHotNewsNow(source: String, completion: @escaping ([NewsItem]) -> Void) {
        guard let url = URL(string: "https://newsnow.busiyi.world/api/s?id=\(source)") else { completion([]); return }
        fetchData(url: url) { data, code in
            guard let data = data, code == 200,
                  let obj = Self.jsonObject(data) as? [String: Any],
                  let rawItems = obj["items"] as? [[String: Any]] else {
                completion([]); return
            }
            let sourceName = Self.hotSourceLabel(source)
            var items: [NewsItem] = []
            for raw in rawItems {
                guard let title = raw["title"] as? String, !title.isEmpty else { continue }
                guard let urlStr = (raw["url"] as? String) ?? (raw["mobileUrl"] as? String), !urlStr.isEmpty else { continue }
                var heat: String?
                if let extra = raw["extra"] as? [String: Any],
                   let info = extra["info"] as? String, !info.isEmpty {
                    heat = info
                }
                let time = (raw["pubDate"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                items.append(NewsItem(title: title, source: sourceName, url: urlStr, time: time, heat: heat, sortDate: 0))
            }
            completion(items)
        }
    }

    /// 热榜备源：hot.baiwumm.com（DailyHotApi 兼容实例，免 Key）。
    /// 注意：/api/all 回的是前端 HTML 不是接口；?format=rss 仍回 JSON。
    private func fetchHotBaiwumm(source: String, completion: @escaping ([NewsItem]) -> Void) {
        guard let url = URL(string: "https://hot.baiwumm.com/api/\(source)") else { completion([]); return }
        fetchData(url: url) { data, code in
            guard let data = data, code == 200,
                  let obj = Self.jsonObject(data) as? [String: Any],
                  let rawItems = obj["data"] as? [[String: Any]] else {
                completion([]); return
            }
            let sourceName = Self.hotSourceLabel(source)
            var items: [NewsItem] = []
            for raw in rawItems {
                guard let title = raw["title"] as? String, !title.isEmpty else { continue }
                guard let urlStr = (raw["url"] as? String) ?? (raw["mobileUrl"] as? String), !urlStr.isEmpty else { continue }
                var heat: String?
                if let h = raw["hot"] as? NSNumber {
                    heat = Self.formatHeat(h.doubleValue)
                } else if let h = raw["hot"] as? String, !h.isEmpty {
                    heat = h
                }
                items.append(NewsItem(title: title, source: sourceName, url: urlStr, time: "", heat: heat, sortDate: 0))
            }
            completion(items)
        }
    }

    /// 热榜最后回退：一手接口（按子源分流；抖音没有实测可用的一手接口）。
    private func fetchHotFirstHand(source: String, completion: @escaping ([NewsItem]) -> Void) {
        switch source {
        case "baidu": fetchBaiduHot(completion: completion)
        case "bilibili": fetchBilibiliPopular(completion: completion)
        case "weibo": fetchWeiboHot(completion: completion)
        case "zhihu": fetchRSS(urlString: "https://rsshub.rssforever.com/zhihu/hot", source: "知乎", completion: completion)
        default: completion([])
        }
    }

    /// 百度热搜官方 API：data.cards[].content[].content[] 里取 word + url。
    private func fetchBaiduHot(completion: @escaping ([NewsItem]) -> Void) {
        guard let url = URL(string: "https://top.baidu.com/api/board?platform=wise&tab=realtime") else { completion([]); return }
        fetchData(url: url) { data, code in
            guard let data = data, code == 200,
                  let obj = Self.jsonObject(data) as? [String: Any],
                  let dataObj = obj["data"] as? [String: Any],
                  let cards = dataObj["cards"] as? [[String: Any]] else {
                completion([]); return
            }
            var items: [NewsItem] = []
            for card in cards {
                guard let level1 = card["content"] as? [[String: Any]] else { continue }
                for mid in level1 {
                    guard let level2 = mid["content"] as? [[String: Any]] else { continue }
                    for leaf in level2 {
                        guard let word = leaf["word"] as? String, !word.isEmpty,
                              let urlStr = leaf["url"] as? String, !urlStr.isEmpty else { continue }
                        items.append(NewsItem(title: word, source: "百度", url: urlStr, time: "", heat: nil, sortDate: 0))
                    }
                }
            }
            completion(items)
        }
    }

    /// B站热门官方 API：data.list[] 里取 title + bvid（拼视频页）+ 播放量。
    private func fetchBilibiliPopular(completion: @escaping ([NewsItem]) -> Void) {
        guard let url = URL(string: "https://api.bilibili.com/x/web-interface/popular?ps=20&pn=1") else { completion([]); return }
        fetchData(url: url) { data, code in
            guard let data = data, code == 200,
                  let obj = Self.jsonObject(data) as? [String: Any],
                  (obj["code"] as? NSNumber)?.intValue == 0,
                  let dataObj = obj["data"] as? [String: Any],
                  let list = dataObj["list"] as? [[String: Any]] else {
                completion([]); return
            }
            var items: [NewsItem] = []
            for raw in list {
                guard let title = raw["title"] as? String, !title.isEmpty,
                      let bvid = raw["bvid"] as? String, !bvid.isEmpty else { continue }
                var heat: String?
                if let stat = raw["stat"] as? [String: Any], let view = stat["view"] as? NSNumber {
                    heat = Self.formatHeat(view.doubleValue) + "播放"
                }
                // 2026-11-23（热榜 B 站没真图）：popular 自带 pic，接上。
                let pic = (raw["pic"] as? String) ?? ""
                let img: String? = pic.isEmpty ? nil : (pic.hasPrefix("http://") ? "https://" + pic.dropFirst(7) : pic)
                items.append(NewsItem(title: title, source: "B站", url: "https://www.bilibili.com/video/\(bvid)", time: "", heat: heat, sortDate: 0, imageUrl: img))
            }
            completion(items)
        }
    }

    /// 微博热搜 ajax：必须带 Referer，否则回 403。
    /// data.realtime[] 里取 word + num（热度），链接拼微博搜索页。
    private func fetchWeiboHot(completion: @escaping ([NewsItem]) -> Void) {
        guard let url = URL(string: "https://weibo.com/ajax/side/hotSearch") else { completion([]); return }
        fetchData(url: url, headers: ["Referer": "https://weibo.com/"]) { data, code in
            guard let data = data, code == 200,
                  let obj = Self.jsonObject(data) as? [String: Any],
                  let dataObj = obj["data"] as? [String: Any],
                  let realtime = dataObj["realtime"] as? [[String: Any]] else {
                completion([]); return
            }
            var items: [NewsItem] = []
            for raw in realtime {
                guard let word = raw["word"] as? String, !word.isEmpty else { continue }
                let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?#"))
                let q = word.addingPercentEncoding(withAllowedCharacters: allowed) ?? word
                var heat: String?
                if let num = raw["num"] as? NSNumber {
                    heat = Self.formatHeat(num.doubleValue)
                }
                items.append(NewsItem(title: word, source: "微博", url: "https://s.weibo.com/weibo?q=\(q)", time: "", heat: heat, sortDate: 0))
            }
            completion(items)
        }
    }

    // MARK: 科技（IT之家 RSS）

    private func loadTech() {
        guard !loadingTabs.contains(2) else { return }
        loadingTabs.insert(2)
        techError = nil
        if techItems.isEmpty, let cached = readCache(tab: 2) {
            techItems = cached.items
            techCacheNote = cacheNoteText(savedAt: cached.savedAt)
        }
        techLoading = techItems.isEmpty
        fetchRSS(urlString: "https://www.ithome.com/rss/", source: "IT之家") { [weak self] items in
            guard let self = self else { return }
            if items.isEmpty {
                self.loadingTabs.remove(2)
                self.techLoading = false
                if self.techItems.isEmpty {
                    self.techError = "加载失败：科技新闻打不开，点一下重试"
                } else {
                    self.techCacheNote = "刷新失败，显示缓存"
                }
                return
            }
            self.finishTech(Array(items.prefix(50)))
        }
    }

    private func finishTech(_ items: [NewsItem]) {
        loadingTabs.remove(2)
        techLoading = false
        techItems = items
        techError = nil
        techCacheNote = nil
        saveCache(tab: 2, items: items)
    }

    // MARK: 国际（中新网国际 RSS + 新浪国际 RSS，合并去重，按时间排）

    private func loadIntl() {
        guard !loadingTabs.contains(3) else { return }
        loadingTabs.insert(3)
        intlError = nil
        if intlItems.isEmpty, let cached = readCache(tab: 3) {
            intlItems = cached.items
            intlCacheNote = cacheNoteText(savedAt: cached.savedAt)
        }
        intlLoading = intlItems.isEmpty
        let group = DispatchGroup()
        var merged: [NewsItem] = []
        group.enter()
        fetchRSS(urlString: "https://www.chinanews.com.cn/rss/world.xml", source: "中新网") { items in
            merged.append(contentsOf: items)
            group.leave()
        }
        group.enter()
        fetchRSS(urlString: "https://rss.sina.com.cn/news/world/focus15.xml", source: "新浪新闻") { items in
            merged.append(contentsOf: items)
            group.leave()
        }
        group.enter()
        fetchToutiaoHeadlines(category: "news_world") { items in
            merged.append(contentsOf: items)
            group.leave()
        }
        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            if merged.isEmpty {
                self.loadingTabs.remove(3)
                self.intlLoading = false
                if self.intlItems.isEmpty {
                    self.intlError = "加载失败：国际新闻打不开，点一下重试"
                } else {
                    self.intlCacheNote = "刷新失败，显示缓存"
                }
                return
            }
            // 去重（按 url）+ 按时间倒序（没时间的排后面），同时间保持原顺序。
            var seen = Set<String>()
            var dedup: [NewsItem] = []
            for item in merged where seen.insert(item.url).inserted { dedup.append(item) }
            let sorted = dedup.enumerated().sorted { a, b in
                if a.element.sortDate != b.element.sortDate { return a.element.sortDate > b.element.sortDate }
                return a.offset < b.offset
            }.map { $0.element }
            self.finishIntl(Array(sorted.prefix(50)))
        }
    }

    private func finishIntl(_ items: [NewsItem]) {
        loadingTabs.remove(3)
        intlLoading = false
        intlItems = items
        intlError = nil
        intlCacheNote = nil
        saveCache(tab: 3, items: items)
    }

    // MARK: 娱乐（B站娱乐分区排行 rid=5，明星/娱乐杂谈；RSS 娱乐源全死）

    /// B站娱乐分区排行：rid=5（明星综合/娱乐杂谈），day=3 不够再试 day=7。
    /// 娱乐 RSS 全测过、都没法用：中新网 ent.xml 回 200 但 0 条、
    /// 新浪 hot_roll 回 200 但 0 条、网易/搜狐/凤凰/腾讯 RSS 不是 404 就是跳转。
    private func loadEntertainment() {
        guard !loadingTabs.contains(4) else { return }
        loadingTabs.insert(4)
        entError = nil
        if entItems.isEmpty, let cached = readCache(tab: 4) {
            entItems = cached.items
            entCacheNote = cacheNoteText(savedAt: cached.savedAt)
        }
        entLoading = entItems.isEmpty
        fetchBilibiliEnt(day: 3) { [weak self] items in
            guard let self = self else { return }
            if !items.isEmpty { self.finishEntertainment(items); return }
            self.fetchBilibiliEnt(day: 7) { [weak self] items2 in
                guard let self = self else { return }
                if !items2.isEmpty { self.finishEntertainment(items2); return }
                self.loadingTabs.remove(4)
                self.entLoading = false
                if self.entItems.isEmpty {
                    self.entError = "加载失败：娱乐榜打不开，点一下重试"
                } else {
                    self.entCacheNote = "刷新失败，显示缓存"
                }
            }
        }
    }

    private func finishEntertainment(_ items: [NewsItem]) {
        loadingTabs.remove(4)
        entLoading = false
        entItems = items
        entError = nil
        entCacheNote = nil
        saveCache(tab: 4, items: items)
    }

    /// B站分区排行：data[] 直接是数组（和 popular 的 data.list[] 不一样），
    /// 每条 title + bvid + play（播放量）+ typename（明星综合/娱乐杂谈）。
    private func fetchBilibiliEnt(day: Int, completion: @escaping ([NewsItem]) -> Void) {
        guard let url = URL(string: "https://api.bilibili.com/x/web-interface/ranking/region?rid=5&day=\(day)") else { completion([]); return }
        fetchData(url: url) { data, code in
            guard let data = data, code == 200,
                  let obj = Self.jsonObject(data) as? [String: Any],
                  (obj["code"] as? NSNumber)?.intValue == 0,
                  let list = obj["data"] as? [[String: Any]], !list.isEmpty else {
                completion([]); return
            }
            var items: [NewsItem] = []
            for raw in list.prefix(20) {
                guard let title = raw["title"] as? String, !title.isEmpty else { continue }
                let bvid = (raw["bvid"] as? String) ?? ""
                let typename = (raw["typename"] as? String) ?? "B站"
                var heat: String?
                if let play = raw["play"] as? NSNumber, play.doubleValue > 0 {
                    heat = Self.formatHeat(play.doubleValue) + "播放"
                }
                // 2026-11-23（娱乐没真图）：B 站排行自带 pic 封面，
                // 之前没传给 imageUrl，全是色块；接上，http→https。
                let pic = (raw["pic"] as? String) ?? ""
                let img: String? = pic.isEmpty ? nil : (pic.hasPrefix("http://") ? "https://" + pic.dropFirst(7) : pic)
                items.append(NewsItem(title: title, source: typename, url: bvid.isEmpty ? "" : "https://www.bilibili.com/video/\(bvid)", time: "", heat: heat, sortDate: 0, imageUrl: img))
            }
            completion(items)
        }
    }

}
