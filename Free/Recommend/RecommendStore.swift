// RecommendStore.swift —— 每日推荐分区数据层（电影 / 综艺 / 电视剧）。
// 每日轮换：每天用当天日期做种子，从拉到的池子里确定性打乱取 12 条，
// 同一天内是同一份，第二天换一批；第 1 条即“今日主推”。
// 数据源全部照 ~/workspace/free-ios-daily-recommend-sources.md 的实测组合
// （2026-11-20 VM curl 实测，免 Key、国内直连；每个请求 15 秒超时）。
// 回退链：主源失败 → 备源；备源也失败 → 有缓存显示缓存并提示，没缓存才报错。
// 不用 TMDB（要 Key，不嵌进客户端）；豆瓣只作评分补充，不当主源。
import Foundation
import Combine

/// 推荐条目：榜单里的一行（电影 / 综艺 / 电视剧）。
struct RecommendItem: Identifiable, Codable {
    /// id：优先用“平台-平台内 id”，没有平台 id 时用“类型+标题”拼。
    var id: String
    var title: String
    /// 第二行文案：类型 / 主演 / 更新情况。
    var subtitle: String
    var coverURL: String?
    /// 热度 / 评分文案，如“播放 1897万”“想看 72.7万”“9.2分”。
    var heat: String?
    /// 详情页地址（电影 / 综艺 / 电视剧点开用 SFSafariViewController 打开）。
    var url: String
    var kind: RecommendKind
    /// 简介（2026-11-23）：影视类每条自己的简介，像豆瓣那样。
    /// 爱奇艺列表自带 description；豆瓣电影走 subject_abstract
    /// （导演/主演/短评）；B 站 PGC 走 season 详情的 evaluate。
    /// 老缓存里没有这个字段时解码为 nil。
    var synopsis: String? = nil
    /// 电影结构化信息（2026-11-23 用户定：电影版式按豆瓣那样分行，
    /// 剧情简介放封面图下面）：plot 是完整剧情简介，releaseLine 是
    /// “上架时间 · 地区 · 类型”一行，castLine 是“主演：…”一行，
    /// directorLine 是“导演：…”一行；没取到就是 nil、不占行。
    /// 电影/综艺/电视剧都用（电影是豆瓣详情，综艺/电视剧是爱奇艺
    /// 列表或 B 站 PGC 详情）。
    var plot: String? = nil
    var releaseLine: String? = nil
    var castLine: String? = nil
    var directorLine: String? = nil
}

enum RecommendKind: String, Codable {
    case movie
    case variety
    case tv
}

/// 一份 tab 的缓存：条目 + 存入时间（UserDefaults 里按 tab 分 key 存）。
private struct RecommendCacheEntry: Codable {
    var items: [RecommendItem]
    var savedAt: Double
}

/// 确定性随机数（SplitMix64），给每日轮换做种子打乱用。
private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

final class RecommendStore: ObservableObject {
    static let tabs = ["电影", "综艺", "电视剧"]

    /// 0电影 / 1综艺 / 2电视剧。切 tab 走 selectTab(_:)（会按需加载）。
    @Published var selectedTab = 0

    @Published var movieItems: [RecommendItem] = []
    @Published var varietyItems: [RecommendItem] = []
    @Published var tvItems: [RecommendItem] = []

    @Published var movieLoading = false
    @Published var varietyLoading = false
    @Published var tvLoading = false

    @Published var movieError: String?
    @Published var varietyError: String?
    @Published var tvError: String?

    /// 已加载过的 tab（切回来不再重复请求；刷新走 refresh()）。
    private var loadedTabs = Set<Int>()
    /// 正在请求中的 tab（防重复请求）。
    private var fetchingTabs = Set<Int>()

    // MARK: - 对外入口

    /// 第一次进分区时调：先显示缓存，再后台刷新当前 tab。
    func ensureReady() {
        loadTab(selectedTab)
    }

    /// 切 tab：没数据才加载（先缓存、再后台刷新）。
    func selectTab(_ tab: Int) {
        guard Self.tabs.indices.contains(tab) else { return }
        selectedTab = tab
        if !loadedTabs.contains(tab) {
            loadTab(tab)
        }
    }

    /// 刷新当前 tab（右上角刷新按钮 / 重试调；旧数据一直留着，刷出来再换）。
    func refresh() {
        fetchTab(selectedTab, keepExisting: true)
    }

    // MARK: - 加载 / 缓存

    private func loadTab(_ tab: Int) {
        let cached = loadCache(for: tab)
        if !cached.isEmpty {
            setItems(cached, for: tab)
        }
        loadedTabs.insert(tab)
        fetchTab(tab, keepExisting: !cached.isEmpty)
    }

    private func fetchTab(_ tab: Int, keepExisting: Bool) {
        guard !fetchingTabs.contains(tab) else { return }
        fetchingTabs.insert(tab)
        setLoading(true, for: tab)
        if !keepExisting { setError(nil, for: tab) }
        let completion: ([RecommendItem]?) -> Void = { [weak self] items in
            guard let self = self else { return }
            DispatchQueue.main.async {
                self.fetchingTabs.remove(tab)
                self.setLoading(false, for: tab)
                if let items = items, !items.isEmpty {
                    // 每日轮换：只留今天这 12 条（第 1 条是今日主推），再存缓存、补简介。
                    let daily = Self.dailySelection(items)
                    self.setItems(daily, for: tab)
                    self.saveCache(daily, for: tab)
                    self.setError(nil, for: tab)
                    // 简介后台补（豆瓣电影 / B 站 PGC），列表先显示。
                    self.enrichSynopses(items: daily, for: tab)
                } else {
                    // 刷新失败：有旧数据就继续显示，只提示；没数据才报错。
                    if self.items(for: tab).isEmpty {
                        self.setError("加载失败，点一下重试", for: tab)
                    } else {
                        self.setError("刷新失败，显示的是上次缓存的内容", for: tab)
                    }
                }
            }
        }
        switch tab {
        case 0: fetchMovies(completion: completion)
        case 1: fetchVariety(completion: completion)
        default: fetchTV(completion: completion)
        }
    }

    /// 当天日期 key（yyyyMMdd，本地时区）：缓存按天存，新的一天 key 不同，
    /// 昨天的列表自然失效；当天内重复打开读同一天缓存。
    /// DateFormatter 只建一次共用（每次调 todayKey 都新建一个很浪费）。
    private static let todayKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private static func todayKey() -> String {
        todayKeyFormatter.string(from: Date())
    }

    private func cacheKey(for tab: Int) -> String { "recommend_cache_\(tab)_\(Self.todayKey())" }

    private func loadCache(for tab: Int) -> [RecommendItem] {
        guard let data = UserDefaults.standard.data(forKey: cacheKey(for: tab)),
              let entry = try? JSONDecoder().decode(RecommendCacheEntry.self, from: data) else { return [] }
        return entry.items
    }

    private func saveCache(_ items: [RecommendItem], for tab: Int) {
        let key = cacheKey(for: tab)
        let entry = RecommendCacheEntry(items: items, savedAt: Date().timeIntervalSince1970)
        if let data = try? JSONEncoder().encode(entry) {
            UserDefaults.standard.set(data, forKey: key)
        }
        // 删掉同栏其他日期的旧缓存，免得 UserDefaults 堆积。
        let prefix = "recommend_cache_\(tab)_"
        for k in UserDefaults.standard.dictionaryRepresentation().keys where k.hasPrefix(prefix) && k != key {
            UserDefaults.standard.removeObject(forKey: k)
        }
    }

    /// 每日轮换：用当天日期做种子，从拉到的池子里确定性打乱，取前 12 条。
    /// 同一天内种子不变，所以同一天打开永远是同一份；第二天种子变，换一批。
    /// 池子不够 12 条时全留（只换顺序）；第 1 条即“今日主推”。
    static let dailyCount = 12
    private static func daySeed() -> UInt64 {
        let cal = Calendar.current
        let now = Date()
        let year = cal.component(.year, from: now)
        let dayOfYear = cal.ordinality(of: .day, in: .year, for: now) ?? 1
        return UInt64(year * 1000 + dayOfYear)
    }
    private static func dailySelection(_ pool: [RecommendItem]) -> [RecommendItem] {
        guard pool.count > dailyCount else { return pool }
        var rng = SplitMix64(seed: daySeed())
        return Array(pool.shuffled(using: &rng).prefix(dailyCount))
    }

    // MARK: - 按 tab 取 / 存状态

    private func items(for tab: Int) -> [RecommendItem] {
        switch tab {
        case 0: return movieItems
        case 1: return varietyItems
        default: return tvItems
        }
    }

    private func setItems(_ items: [RecommendItem], for tab: Int) {
        switch tab {
        case 0: movieItems = items
        case 1: varietyItems = items
        default: tvItems = items
        }
    }

    private func setLoading(_ loading: Bool, for tab: Int) {
        switch tab {
        case 0: movieLoading = loading
        case 1: varietyLoading = loading
        default: tvLoading = loading
        }
    }

    private func setError(_ error: String?, for tab: Int) {
        switch tab {
        case 0: movieError = error
        case 1: varietyError = error
        default: tvError = error
        }
    }

    // MARK: - 网络 / 解析小工具

    /// 15 秒超时的 GET；非 2xx 或没数据都算失败（返回 nil，交给回退链）。
    private func get(_ urlString: String, completion: @escaping (Data?) -> Void) {
        guard let url = URL(string: urlString) else {
            completion(nil)
            return
        }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, response, error in
            guard error == nil,
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let data = data else {
                completion(nil)
                return
            }
            completion(data)
        }.resume()
    }

    private func jsonObject(_ data: Data) -> [String: Any]? {
        return (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any]
    }

    /// JSON 里数字可能是 Int、Double 或字符串，三种都认。
    private func doubleValue(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let s = v as? String { return Double(s) }
        return nil
    }

    /// 播放量 / 想看数：14254042112 → “142.5亿”，18977695 → “1897.8万”。
    private func formatCount(_ n: Double) -> String {
        if n >= 100_000_000 { return String(format: "%.1f亿", n / 100_000_000) }
        if n >= 10_000 { return String(format: "%.1f万", n / 10_000) }
        return "\(Int(n))"
    }

    /// 封面 http→https（2026-11-23：爱奇艺/B 站海报是 http，
    /// 5G 下明文常被运营商干扰、加载慢甚至失败，跟音乐那次同根因）。
    private func httpsURL(_ s: String?) -> String? {
        guard let s = s, !s.isEmpty else { return nil }
        if s.hasPrefix("http://") { return "https://" + s.dropFirst(7) }
        return s
    }

    /// 评分：9.0 → “9分”，9.2 → “9.2分”。
    private func formatScore(_ s: Double) -> String {
        if s.truncatingRemainder(dividingBy: 1) == 0 { return "\(Int(s))分" }
        return "\(s)分"
    }

    // MARK: - 电影

    /// 电影：豆瓣高分（search_subjects，tag=豆瓣高分，sort=rank）为主，
    /// 失败 → 豆瓣 Top250 榜单（chart/top_list）→ B站 PGC 电影榜（season_type=2）。
    /// 豆瓣接口约 15–20% 的请求随机回 403（error code: 008，反爬拦截），
    /// 不是封 IP，紧接着再请求就回 200；getDouban 在 403 时隔 1 秒重试，最多 2 次。
    private func fetchMovies(completion: @escaping ([RecommendItem]?) -> Void) {
        Self.getDouban("https://movie.douban.com/j/search_subjects?type=movie&tag=%E8%B1%86%E7%93%A3%E9%AB%98%E5%88%86&sort=rank&page_limit=50&page_start=0") { [weak self] data in
            guard let self = self else { return }
            if let data = data, let items = self.parseDoubanSearch(data) {
                completion(items)
                return
            }
            Self.getDouban("https://movie.douban.com/j/chart/top_list?type=11&interval_id=100:90&action=&start=0&limit=50") { [weak self] data2 in
                guard let self = self else { return }
                if let data2 = data2, let items = self.parseDoubanTopList(data2) {
                    completion(items)
                } else {
                    self.fetchBilibiliPGC(seasonType: 2, kind: .movie, completion: completion)
                }
            }
        }
    }

    /// 豆瓣接口：403（error code: 008，反爬拦截）时隔 1 秒重试，最多 2 次；
    /// 不是封 IP，紧接着再请求就回 200。
    private static func getDouban(_ urlString: String, retries: Int = 2, completion: @escaping (Data?) -> Void) {
        guard let url = URL(string: urlString) else { completion(nil); return }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, response, error in
            if let http = response as? HTTPURLResponse, http.statusCode == 403, retries > 0 {
                DispatchQueue.global().asyncAfter(deadline: .now() + 1.0) {
                    Self.getDouban(urlString, retries: retries - 1, completion: completion)
                }
                return
            }
            guard error == nil,
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let data = data else {
                completion(nil)
                return
            }
            completion(data)
        }.resume()
    }

    /// 豆瓣 search_subjects：subjects[]，title / rate（字符串评分）/ cover / url / id。
    private func parseDoubanSearch(_ data: Data) -> [RecommendItem]? {
        guard let obj = jsonObject(data),
              let list = obj["subjects"] as? [[String: Any]], !list.isEmpty else { return nil }
        var items: [RecommendItem] = []
        for m in list.prefix(50) {
            guard let title = m["title"] as? String, !title.isEmpty else { continue }
            let rate = doubleValue(m["rate"]) ?? 0
            let url = (m["url"] as? String) ?? ""
            let id = (m["id"] as? String) ?? ""
            items.append(RecommendItem(
                id: "douban-\(id.isEmpty ? title : id)",
                title: title,
                subtitle: "豆瓣高分",
                coverURL: m["cover"] as? String,
                heat: rate > 0 ? formatScore(rate) : nil,
                url: url,
                kind: .movie
            ))
        }
        return items.isEmpty ? nil : items
    }

    /// 豆瓣 Top250 榜单：顶层就是数组，title / score（数字评分）/ cover_url / url / rank。
    private func parseDoubanTopList(_ data: Data) -> [RecommendItem]? {
        guard let list = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [[String: Any]], !list.isEmpty else { return nil }
        var items: [RecommendItem] = []
        for m in list.prefix(50) {
            guard let title = m["title"] as? String, !title.isEmpty else { continue }
            let score = doubleValue(m["score"]) ?? 0
            let url = (m["url"] as? String) ?? ""
            items.append(RecommendItem(
                id: "douban-top-\(title)",
                title: title,
                subtitle: "豆瓣 Top250",
                coverURL: m["cover_url"] as? String,
                heat: score > 0 ? formatScore(score) : nil,
                url: url,
                kind: .movie
            ))
        }
        return items.isEmpty ? nil : items
    }

    // MARK: - 电视剧

    /// 电视剧：爱奇艺 channel_id=2 为主（池子大，每日轮换才有得换），
    /// 失败 → B站 PGC（season_type=5）。
    private func fetchTV(completion: @escaping ([RecommendItem]?) -> Void) {
        fetchIQiyi(channelId: 2, kind: .tv) { [weak self] items in
            guard let self = self else { return }
            if let items = items, !items.isEmpty {
                completion(items)
            } else {
                self.fetchBilibiliPGC(seasonType: 5, kind: .tv, completion: completion)
            }
        }
    }

    /// B站 PGC 榜：season_type=2 电影 / 5 电视剧。result.list[]，
    /// title / cover / season_id / new_ep.index_show（更新情况）；热度优先 icon_font.text，其次 stat.view。
    private func fetchBilibiliPGC(seasonType: Int, kind: RecommendKind, completion: @escaping ([RecommendItem]?) -> Void) {
        get("https://api.bilibili.com/pgc/web/rank/list?season_type=\(seasonType)&day=3") { [weak self] data in
            guard let self = self else { return }
            guard let data = data, let obj = self.jsonObject(data),
                  let result = obj["result"] as? [String: Any],
                  let list = result["list"] as? [[String: Any]], !list.isEmpty else {
                completion(nil)
                return
            }
            var items: [RecommendItem] = []
            for e in list.prefix(20) {
                guard let title = e["title"] as? String, !title.isEmpty else { continue }
                let seasonId = (e["season_id"] as? Int) ?? 0
                var heat: String? = nil
                if let icon = e["icon_font"] as? [String: Any],
                   let text = icon["text"] as? String, !text.isEmpty {
                    heat = "播放 \(text)"
                } else if let stat = e["stat"] as? [String: Any],
                          let view = self.doubleValue(stat["view"]) {
                    heat = "播放 \(self.formatCount(view))"
                }
                if let rating = e["rating"] as? [String: Any],
                   let score = self.doubleValue(rating["score"]), score > 0 {
                    let scoreText = self.formatScore(score)
                    heat = heat == nil ? scoreText : heat! + " · " + scoreText
                }
                var subtitle = kind == .movie ? "电影" : "电视剧"
                if let newEp = e["new_ep"] as? [String: Any],
                   let indexShow = newEp["index_show"] as? String, !indexShow.isEmpty {
                    subtitle = indexShow
                }
                let url = (e["url"] as? String) ?? (seasonId > 0 ? "https://www.bilibili.com/bangumi/play/ss\(seasonId)" : "")
                items.append(RecommendItem(
                    id: "bili-pgc-\(seasonId)",
                    title: title,
                    subtitle: subtitle,
                    coverURL: httpsURL(e["cover"] as? String),
                    heat: heat,
                    url: url,
                    kind: kind
                ))
            }
            completion(items.isEmpty ? nil : items)
        }
    }

    // MARK: - 综艺

    /// 综艺：爱奇艺 channel_id=6 为主（实测 18 条正经综艺，带评分），
    /// 失败 → B站分区排行 rid=71 day=7（day=3 的榜实测只有 1 条，
    /// day=7 有 6 条；day=1 回 -400 不可用）。
    private func fetchVariety(completion: @escaping ([RecommendItem]?) -> Void) {
        fetchIQiyi(channelId: 6, kind: .variety) { [weak self] items in
            guard let self = self else { return }
            if let items = items, !items.isEmpty {
                completion(items)
            } else {
                self.get("https://api.bilibili.com/x/web-interface/ranking/region?rid=71&day=7") { [weak self] data in
                    guard let self = self else { return }
                    if let data = data, let items = self.parseBilibiliRegion(data) {
                        completion(items)
                    } else {
                        completion(nil)
                    }
                }
            }
        }
    }

    /// B站分区排行：data[]，title / pic / play / bvid / owner.name。
    private func parseBilibiliRegion(_ data: Data) -> [RecommendItem]? {
        guard let obj = jsonObject(data),
              let code = obj["code"] as? Int, code == 0,
              let list = obj["data"] as? [[String: Any]], !list.isEmpty else { return nil }
        var items: [RecommendItem] = []
        for v in list.prefix(20) {
            guard let title = v["title"] as? String, !title.isEmpty else { continue }
            let bvid = (v["bvid"] as? String) ?? ""
            let play = doubleValue(v["play"]) ?? 0
            var ownerName = ""
            if let owner = v["owner"] as? [String: Any] {
                ownerName = (owner["name"] as? String) ?? ""
            }
            items.append(RecommendItem(
                id: "bili-\(bvid.isEmpty ? title : bvid)",
                title: title,
                subtitle: ownerName.isEmpty ? "综艺" : ownerName,
                coverURL: httpsURL(v["pic"] as? String),
                heat: play > 0 ? "播放 \(formatCount(play))" : nil,
                url: bvid.isEmpty ? "" : "https://www.bilibili.com/video/\(bvid)",
                kind: .variety
            ))
        }
        return items.isEmpty ? nil : items
    }

    /// 爱奇艺推荐榜：channel_id=2 电视剧 / 6 综艺。data.list[]，
    /// name / imageUrl（海报）/ score（评分）/ pageUrl。
    private func fetchIQiyi(channelId: Int, kind: RecommendKind, completion: @escaping ([RecommendItem]?) -> Void) {
        get("https://pcw-api.iqiyi.com/search/recommend/list?channel_id=\(channelId)&data_type=1&mode=11&pageNum=1&pageSize=30") { [weak self] data in
            guard let self = self else { return }
            guard let data = data, let obj = self.jsonObject(data) else {
                completion(nil)
                return
            }
            // list 一般在 data.list 里，顶层直接给 list 的也认。
            let list: [[String: Any]]? = (obj["data"] as? [String: Any])?["list"] as? [[String: Any]]
                ?? obj["list"] as? [[String: Any]]
            guard let items0 = list, !items0.isEmpty else {
                completion(nil)
                return
            }
            var items: [RecommendItem] = []
            for e in items0.prefix(30) {
                let name = (e["name"] as? String) ?? (e["title"] as? String) ?? ""
                guard !name.isEmpty else { continue }
                let poster = (e["imageUrl"] as? String) ?? (e["posterUrl"] as? String) ?? (e["pic"] as? String)
                var heat: String? = nil
                if let s = self.doubleValue(e["score"]), s > 0 {
                    heat = self.formatScore(s)
                }
                // 2026-11-23（用户报综艺点按没反应）：爱奇艺只给 playUrl，
                // 没有 pageUrl / url，之前读不到链接就是空串，点按打不开；
                // 改读 playUrl，并升 https。
                let url = httpsURL((e["playUrl"] as? String) ?? (e["pageUrl"] as? String) ?? (e["url"] as? String) ?? "") ?? ""
                // 简介直接取列表自带的 description（真实剧情/内容简介，
                // 不用再调详情接口）；海报 http→https（5G 下快）。
                // 2026-11-23（用户定）：简介里再加主演和上架时间——
                // people.host/guest 是主持/嘉宾，period 是上架日期。
                // 2026-11-23（综艺/电视剧改电影版式）：简介拆成结构化
                // 字段（plot / castLine / releaseLine），行版式直接用。
                let desc = (e["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                var synParts: [String] = []
                if let desc = desc, !desc.isEmpty { synParts.append(desc) }
                var meta: [String] = []
                var castLine: String? = nil
                var releaseLine: String? = nil
                if let people = e["people"] as? [String: Any] {
                    var cast: [String] = []
                    for key in ["main_actor", "host", "guest"] {
                        if let arr = people[key] as? [[String: Any]] {
                            cast.append(contentsOf: arr.compactMap { $0["name"] as? String }.filter { !$0.isEmpty })
                        }
                    }
                    if !cast.isEmpty {
                        let label = kind == .variety ? "主持/嘉宾" : "主演"
                        castLine = "\(label)：\(Array(cast.prefix(5)).joined(separator: "、"))"
                        meta.append(castLine!)
                    }
                }
                if let period = e["period"] as? String, !period.isEmpty {
                    releaseLine = "上架：\(period)"
                    meta.append(releaseLine!)
                }
                if !meta.isEmpty { synParts.append(meta.joined(separator: " · ")) }
                items.append(RecommendItem(
                    id: "iqiyi-\(channelId)-\(name)",
                    title: name,
                    subtitle: kind == .tv ? "电视剧" : "综艺",
                    coverURL: httpsURL(poster),
                    heat: heat,
                    url: url,
                    kind: kind,
                    synopsis: synParts.isEmpty ? nil : synParts.joined(separator: "\n"),
                    plot: (desc ?? "").isEmpty ? nil : desc,
                    releaseLine: releaseLine,
                    castLine: castLine
                ))
            }
            completion(items.isEmpty ? nil : items)
        }
    }

    // MARK: - 简介补全（后台）

    /// 列表先出来，简介后补：豆瓣电影和 B 站 PGC 的列表接口不带简介，
    /// 各调一次详情接口取回来，逐条更新并重新存缓存。爱奇艺列表自带
    /// description，在列表里已直接填好结构化字段，不用补。失败就留空，
    /// 不挡列表显示。
    /// 影视结构化详情（2026-11-23）：剧情 + 三行信息，分开给行版式用。
    private struct MovieDetail {
        var plot: String?
        var releaseLine: String?
        var castLine: String?
        var directorLine: String?
    }

    private func enrichSynopses(items: [RecommendItem], for tab: Int) {
        for item in items {
            if item.synopsis != nil { continue }
            if item.id.hasPrefix("douban-") {
                let sid = String(item.id.dropFirst("douban-".count))
                guard !sid.isEmpty, sid != item.title else { continue }
                fetchDoubanAbstract(subjectId: sid) { [weak self] detail in
                    self?.applyMovieDetail(detail, forItemId: item.id, tab: tab)
                }
            } else if item.id.hasPrefix("bili-pgc-") {
                let sid = String(item.id.dropFirst("bili-pgc-".count))
                guard let seasonId = Int(sid), seasonId > 0 else { continue }
                fetchBilibiliEvaluate(seasonId: seasonId) { [weak self] detail in
                    self?.applyMovieDetail(detail, forItemId: item.id, tab: tab)
                }
            }
        }
    }

    /// 简介补全的写回合并：12 条详情陆续回来时，原来每条都 setItems 触发一次
    /// 整表 @Published 重算（还连带一次 UserDefaults 写缓存）；先攒进
    /// pendingDetails，0.4 秒内只 flush 一次（按 tab 各写一次）。
    /// 注意：applyMovieDetail 是从网络回调（后台线程）进来的，pendingDetails
    /// 的读写必须先切回主线程再做，和原来一样。
    private var pendingDetails: [String: (detail: MovieDetail, tab: Int)] = [:]
    private var detailFlushScheduled = false

    /// 电影详情写回：四行结构化字段 + synopsis 同步写 plot（老缓存/
    /// 跳过逻辑仍认 synopsis，电影行版式只读四个结构化字段）。
    private func applyMovieDetail(_ detail: MovieDetail, forItemId id: String, tab: Int) {
        guard detail.plot != nil || detail.releaseLine != nil || detail.castLine != nil || detail.directorLine != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            if let old = self.pendingDetails[id] {
                var merged = old.detail
                if let v = detail.plot { merged.plot = v }
                if let v = detail.releaseLine { merged.releaseLine = v }
                if let v = detail.castLine { merged.castLine = v }
                if let v = detail.directorLine { merged.directorLine = v }
                self.pendingDetails[id] = (merged, tab)
            } else {
                self.pendingDetails[id] = (detail, tab)
            }
            guard !self.detailFlushScheduled else { return }
            self.detailFlushScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self = self else { return }
                self.detailFlushScheduled = false
                let pending = self.pendingDetails
                self.pendingDetails = [:]
                var tabs = Set<Int>()
                for (_, v) in pending { tabs.insert(v.tab) }
                for t in tabs {
                    var list = self.items(for: t)
                    var changed = false
                    for (id, v) in pending where v.tab == t {
                        guard let idx = list.firstIndex(where: { $0.id == id }) else { continue }
                        // synopsis 同步写 plot，供跳过逻辑和非电影版式兜底。
                        if let plot = v.detail.plot { list[idx].plot = plot; list[idx].synopsis = plot }
                        if let line = v.detail.releaseLine { list[idx].releaseLine = line }
                        if let line = v.detail.castLine { list[idx].castLine = line }
                        if let line = v.detail.directorLine { list[idx].directorLine = line }
                        changed = true
                    }
                    if changed {
                        self.setItems(list, for: t)
                        self.saveCache(list, for: t)
                    }
                }
            }
        }
    }

    /// 豆瓣 subject_abstract：导演 / 主演 / 年份 / 地区 / 类型 + 一条短评。
    /// 2026-11-23（用户定：电影也要完整简介）：免费接口没有完整剧情简介，
    /// 再取手机版详情页 m.douban.com/movie/subject/<id>/ 的
    /// <section class="subject-intro"> 里的 <p>（完整剧情简介）。
    /// 两路并行取，返回结构化详情：剧情 + 上架·地区·类型一行 +
    /// 主演一行 + 导演一行；剧情取不到时回落短评名句。
    private func fetchDoubanAbstract(subjectId: String, completion: @escaping (MovieDetail) -> Void) {
        let group = DispatchGroup()
        var abstract: [String: Any]?
        var plot: String?
        group.enter()
        get("https://movie.douban.com/j/subject_abstract?subject_id=\(subjectId)") { [weak self] data in
            if let data = data, let obj = self?.jsonObject(data) {
                abstract = obj["subject"] as? [String: Any]
            }
            group.leave()
        }
        group.enter()
        get("https://m.douban.com/movie/subject/\(subjectId)/") { data in
            if let data = data, let html = String(data: data, encoding: .utf8) {
                plot = Self.extractDoubanPlot(html)
            }
            group.leave()
        }
        group.notify(queue: .main) {
            var detail = MovieDetail()
            if let plot = plot, !plot.isEmpty {
                detail.plot = plot
            } else if let s = abstract,
                      let sc = s["short_comment"] as? [String: Any],
                      let content = sc["content"] as? String, !content.isEmpty {
                detail.plot = content
            }
            if let s = abstract {
                var line1: [String] = []
                if let year = s["release_year"] as? String, !year.isEmpty { line1.append("上架：\(year)") }
                if let region = s["region"] as? String, !region.isEmpty { line1.append(region) }
                if let types = s["types"] as? [String], !types.isEmpty { line1.append(types.joined(separator: " / ")) }
                if !line1.isEmpty { detail.releaseLine = line1.joined(separator: " · ") }
                if let directors = s["directors"] as? [String], !directors.isEmpty {
                    detail.directorLine = "导演：" + directors.prefix(2).joined(separator: "、")
                }
                if let actors = s["actors"] as? [String], !actors.isEmpty {
                    detail.castLine = "主演：" + actors.prefix(3).joined(separator: "、")
                }
            }
            completion(detail)
        }
    }

    /// 从豆瓣手机版详情页 HTML 取剧情简介：
    /// <section class="subject-intro">…<p>正文</p>，去掉标签和多余空白。
    private static func extractDoubanPlot(_ html: String) -> String? {
        guard let secRange = html.range(of: "<section class=\"subject-intro\">"),
              let pStart = html.range(of: "<p", range: secRange.upperBound..<html.endIndex),
              let pTagEnd = html.range(of: ">", range: pStart.upperBound..<html.endIndex),
              let pEnd = html.range(of: "</p>", range: pTagEnd.upperBound..<html.endIndex) else { return nil }
        var text = String(html[pTagEnd.upperBound..<pEnd.lowerBound])
        text = text.replacingOccurrences(of: "<br/>", with: "")
            .replacingOccurrences(of: "<br />", with: "")
            .replacingOccurrences(of: "<br>", with: "")
        // 去掉残留标签
        while let r = text.range(of: "<[^>]+>", options: .regularExpression) {
            text.removeSubrange(r)
        }
        // 解常见 HTML 实体 + 压空白
        text = text.replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let joined = lines.joined(separator: "")
        return joined.isEmpty ? nil : joined
    }

    /// B 站番剧详情：evaluate 是真实剧情简介；再加主演（actors）和
    /// 上架时间（publish.pub_time_show），拼成结构化详情。
    private func fetchBilibiliEvaluate(seasonId: Int, completion: @escaping (MovieDetail) -> Void) {
        get("https://api.bilibili.com/pgc/view/web/season?season_id=\(seasonId)") { [weak self] data in
            guard let self = self, let data = data,
                  let obj = self.jsonObject(data),
                  let result = obj["result"] as? [String: Any] else {
                completion(MovieDetail())
                return
            }
            var detail = MovieDetail()
            if let ev = result["evaluate"] as? String, !ev.isEmpty {
                detail.plot = ev.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let actors = result["actors"] as? String, !actors.isEmpty {
                // actors 是多行“角色：演员”，取前 3 行拼成一行。
                let lines = actors.split(separator: "\n").map { String($0) }.filter { !$0.isEmpty }
                if !lines.isEmpty {
                    detail.castLine = "主演：" + lines.prefix(3).joined(separator: "、")
                }
            }
            if let pub = result["publish"] as? [String: Any],
               let show = pub["pub_time_show"] as? String, !show.isEmpty {
                detail.releaseLine = "上架：\(show)"
            }
            completion(detail)
        }
    }
}
