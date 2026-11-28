// GameStore.swift —— 游戏分区状态（原生列表，不走 WebView 浏览）。
// 五个源（AppState sectionDefs 游戏分区同名同址）：
//   yikm游戏 https://www.yikm.net/ —— 首页两种卡片：热门FC（<a><img>名</a>）和
//     卡片区（图在 <a> 里，名在随后 <h4 class="card-caption"> 里；街机链接带额外参数），
//     两份列表去重后 27 款；/nes 列表页只有 10 款且结构不同，不用。
//   海拥游戏 https://game.haiyong.site/ —— 首页服务端渲染卡片：
//     <a class="gc" href="游戏地址" data-name="游戏名">…<img data-cover="封面" src="缩略图">，
//     首页约 195 款。
//   classicjoy https://classicjoy.games/zh/consoles —— Next.js 卡片：
//     <a href="/zh/games/<slug>">…<img alt="中文名" …>，图两种形态：
//     srcSet 的 /_next/image?url=<编码原图>（拼 w=384）、直链 file.classicjoy.games；
//     首页 92 款。
//   flash保存计划 https://flash.homes/flash —— 注意首页是落地页、没有列表，
//     列表在 /flash（第 1 页 16 款，共 244612 款 15289 页）：
//     <a href="/flash/<编号>">…<img src="截图">…<span data-work-title>标题</span>。
//   迷页集 https://miyeji.cn/games —— Next.js 卡片：
//     <a href="/games/<slug>">…<img src="封面" alt="游戏名 - 作品封面 - 谜页集">，
//     首页 18 款。
// 搜索是本地过滤已加载列表（各站都没有可直接调的搜索接口）。
// 游戏本身是 HTML5，只能 WebView 跑：点游戏只把 url/title 交给 onPlayGame，
// 由父代理接全屏 WebView，本文件不建 WebView。
// 解析说明：站改版会断——解析不到时置 error，不崩；
// 各源都留了一套宽松兜底正则，仍为空才报错。
// 列表按源缓存在 UserDefaults（game_list_<源号>），进分区先显示缓存。
import Foundation

// MARK: - 游戏模型

/// 原生游戏列表条目：标题 + 点开即玩的地址 + 图标地址（可空）。
/// id 用 url（同一源内唯一）；Codable：列表可缓存进 UserDefaults。
struct GameItem: Identifiable, Codable, Hashable {
    let title: String
    let url: String
    let iconURL: String?
    var id: String { url }
}

/// 五个游戏源：展示名 + 列表页地址（flash 用 /flash 列表页，不用首页）。
struct GameSource {
    let name: String
    let listURL: String
}

final class GameStore: ObservableObject {
    static let sources: [GameSource] = [
        GameSource(name: "yikm游戏", listURL: "https://www.yikm.net/"),
        GameSource(name: "海拥游戏", listURL: "https://game.haiyong.site/"),
        GameSource(name: "classicjoy", listURL: "https://classicjoy.games/zh/consoles"),
        GameSource(name: "flash保存计划", listURL: "https://flash.homes/flash"),
        GameSource(name: "迷页集", listURL: "https://miyeji.cn/games"),
    ]

    @Published var selectedSource = 0
    @Published var query = ""
    @Published var games: [GameItem] = []
    @Published var loading = false
    @Published var error: String?

    /// 当前源的列表页地址（GameView 失败态“在 Safari 中打开”用）。
    var currentSourceURL: String {
        Self.sources[selectedSource].listURL
    }

    /// 游戏列表是单层，没有内层可退；系统返回键直接回主页。
    func goBack() -> Bool { false }

    /// 是否还有内层可退（左滑返回预判用）。
    var canGoBack: Bool { false }

    /// 搜索框即时过滤已加载列表（本地过滤，各站无可用搜索接口）。
    var filteredGames: [GameItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return games }
        return games.filter { $0.title.localizedCaseInsensitiveContains(q) }
    }

    private var cache: [Int: [GameItem]] = [:]
    private var loadingNow = false
    private var loadingSource: Int?
    private var ready = false
    private let defaults = UserDefaults.standard

    // MARK: 入口

    /// 进游戏分区时调一次（GameView.onAppear 调）：有缓存先显示，没缓存才拉新。
    func ensureReady() {
        if ready { return }
        ready = true
        if let cached = readCache(source: selectedSource) {
            games = cached
            cache[selectedSource] = cached
        }
        loadSource(selectedSource)
    }

    /// 切源：先显示该源缓存（没有就清空），再拉新；搜索框清空。
    func selectSource(_ index: Int) {
        guard index != selectedSource, index >= 0, index < Self.sources.count else { return }
        selectedSource = index
        query = ""
        error = nil
        if let cached = cache[index] ?? readCache(source: index) {
            games = cached
            cache[index] = cached
        } else {
            games = []
        }
        loadSource(index)
    }

    /// 刷新（右上角刷新按钮 / 失败重试）：强制重拉当前源。
    func refresh() {
        loadSource(selectedSource, force: true)
    }

    // MARK: 拉取

    private func loadSource(_ index: Int, force: Bool = false) {
        if loadingNow { return }
        if !force, let cached = cache[index], !cached.isEmpty { return }
        loadingNow = true
        loadingSource = index
        loading = true
        error = nil
        fetchText(urlString: Self.sources[index].listURL) { [weak self] text in
            guard let self = self else { return }
            let finishedSource = self.loadingSource
            self.loadingNow = false
            self.loadingSource = nil
            self.loading = false
            guard let text = text else {
                if index == self.selectedSource, self.games.isEmpty {
                    self.error = "游戏列表打不开，点一下重试"
                }
                self.retrySelectedSourceIfNeeded(finishedSource: finishedSource)
                return
            }
            let parsed = Self.parse(html: text, source: index)
            if parsed.isEmpty {
                if index == self.selectedSource, self.games.isEmpty {
                    self.error = "这个源暂时解析不到游戏，可能是站改版了，点一下重试"
                }
                self.retrySelectedSourceIfNeeded(finishedSource: finishedSource)
                return
            }
            self.cache[index] = parsed
            self.saveCache(source: index, games: parsed)
            if index == self.selectedSource {
                self.games = parsed
                self.error = nil
            }
            self.retrySelectedSourceIfNeeded(finishedSource: finishedSource)
        }
    }

    /// 切源时新源可能被 loadingNow 挡住没拉到：这次拉完补拉一次。
    /// 只在拉完那次不是当前源时补（当前源失败不自动重试，避免死循环）。
    private func retrySelectedSourceIfNeeded(finishedSource: Int?) {
        if finishedSource != selectedSource,
           games.isEmpty,
           cache[selectedSource] == nil {
            loadSource(selectedSource)
        }
    }

    // MARK: 解析分发

    static func parse(html: String, source: Int) -> [GameItem] {
        switch source {
        case 0: return parseYikm(html)
        case 1: return parseHaiyong(html)
        case 2: return parseClassicJoy(html)
        case 3: return parseFlash(html)
        default: return parseMiyeji(html)
        }
    }

    // MARK: yikm 游戏

    /// 两种卡片形态都在首页：
    /// 形态一（热门FC）：<a href="…/play?id=N"><img src="图标"></img>游戏名</a>；
    /// 形态二（卡片区）：图在 <a> 里，名在随后 <h4 class="card-caption"><a>名</a></h4> 里。
    /// 两份列表去重后 27 款。
    private static func parseYikm(_ html: String) -> [GameItem] {
        let base = "https://www.yikm.net/"
        var items: [GameItem] = []
        let hot = groups(pattern: "<a[^>]*href=\"((?:https://www\\.yikm\\.net)?/play\\?id=\\d+[^\"]*)\"[^>]*>\\s*<img[^>]*src=\"([^\"]+)\"[^>]*>(?:</img>)?\\s*([^<]+?)\\s*</a>", in: html)
        for row in hot where row.count >= 4 {
            let title = decodeEntities(row[3]).trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(GameItem(title: title, url: absoluteURL(row[1], base: base), iconURL: absoluteURL(row[2], base: base)))
        }
        let cards = groups(pattern: "<a[^>]*href=\"((?:https://www\\.yikm\\.net)?/play\\?id=\\d+[^\"]*)\"[^>]*>\\s*<div[^>]*>\\s*<img[^>]*src=\"([^\"]+)\"[^>]*>[\\s\\S]{0,900}?<h4[^>]*>\\s*<a[^>]*>([^<]+)</a>", in: html)
        for row in cards where row.count >= 4 {
            let title = decodeEntities(row[3]).trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(GameItem(title: title, url: absoluteURL(row[1], base: base), iconURL: absoluteURL(row[2], base: base)))
        }
        return dedupe(items)
    }

    // MARK: 海拥游戏

    /// 主形态：<a class="gc" href="游戏地址" data-name="游戏名">…<img data-cover="封面" src="缩略图">。
    /// 卡片 inner 先抓 data-cover（原图），没有再用 src（缩略图）。
    private static func parseHaiyong(_ html: String) -> [GameItem] {
        let base = "https://game.haiyong.site/"
        let cards = groups(pattern: "<a class=\"gc\" href=\"([^\"]+)\"[^>]*data-name=\"([^\"]+)\"[^>]*>([\\s\\S]{0,1200}?)</a>", in: html)
        var items: [GameItem] = []
        for row in cards where row.count >= 4 {
            let name = decodeEntities(row[2]).trimmingCharacters(in: .whitespacesAndNewlines)
            let inner = row[3]
            var icon: String?
            if let cover = groups(pattern: "data-cover=\"([^\"]+)\"", in: inner).first, cover.count >= 2 {
                icon = absoluteURL(cover[1], base: base)
            } else if let src = groups(pattern: "<img[^>]*src=\"([^\"]+)\"", in: inner).first, src.count >= 2 {
                icon = absoluteURL(src[1], base: base)
            }
            items.append(GameItem(title: name, url: absoluteURL(row[1], base: base), iconURL: icon))
        }
        if !items.isEmpty { return dedupe(items) }
        // 兜底：任意带 data-name 的链接（图标留空）。
        let loose = groups(pattern: "<a[^>]*href=\"([^\"]+)\"[^>]*data-name=\"([^\"]+)\"", in: html)
        for row in loose where row.count >= 3 {
            let name = decodeEntities(row[2]).trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(GameItem(title: name, url: absoluteURL(row[1], base: base), iconURL: nil))
        }
        return dedupe(items)
    }

    // MARK: classicjoy

    /// 主形态：<a href="/zh/games/<slug>">…<img alt="中文名" …>。
    /// 图有两种形态：Next.js 的 srcSet（/_next/image?url=<编码原图>，拼 w=384），
    /// 和直链 src（https://file.classicjoy.games/…webp，直接用）。
    private static func parseClassicJoy(_ html: String) -> [GameItem] {
        let base = "https://classicjoy.games"
        let rows = groups(pattern: "<a href=\"(/zh/games/[^\"]+)\"[^>]*>[\\s\\S]{0,2500}?<img alt=\"([^\"]+)\"([^>]*?)>", in: html)
        var items: [GameItem] = []
        for row in rows where row.count >= 4 {
            let name = decodeEntities(row[2]).trimmingCharacters(in: .whitespacesAndNewlines)
            let attrs = row[3]
            var icon: String?
            if let enc = groups(pattern: "url=(https%3A%2F%2Ffile\\.classicjoy\\.games[^&\"]+)", in: attrs).first, enc.count >= 2 {
                icon = "https://classicjoy.games/_next/image?url=" + enc[1] + "&w=384&q=75"
            } else if let src = groups(pattern: "src=\"([^\"]+)\"", in: attrs).first, src.count >= 2 {
                icon = absoluteURL(src[1], base: base)
            }
            items.append(GameItem(title: name, url: absoluteURL(row[1], base: base), iconURL: icon))
        }
        if !items.isEmpty { return dedupe(items) }
        // 兜底：只抓卡片链接 + alt 名（图标留空）。
        let loose = groups(pattern: "<a href=\"(/zh/games/[^\"]+)\"[^>]*>[\\s\\S]{0,2500}?<img alt=\"([^\"]+)\"", in: html)
        for row in loose where row.count >= 3 {
            let name = decodeEntities(row[2]).trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(GameItem(title: name, url: absoluteURL(row[1], base: base), iconURL: nil))
        }
        return dedupe(items)
    }

    // MARK: flash 保存计划

    /// 主形态：<a href="/flash/<编号>">…<img src="截图">…<span data-work-title>标题</span>。
    /// 注意列表在 /flash（第 1 页 16 款），首页是落地页、没有列表。
    private static func parseFlash(_ html: String) -> [GameItem] {
        let base = "https://flash.homes"
        let rows = groups(pattern: "<a href=\"(/flash/[A-Z0-9-]+)\"[^>]*>[\\s\\S]{0,1500}?<img[^>]*src=\"([^\"]+)\"[^>]*>[\\s\\S]{0,1500}?<span data-work-title[^>]*>([^<]+)</span>", in: html)
        var items: [GameItem] = []
        for row in rows where row.count >= 4 {
            let title = decodeEntities(row[3]).trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(GameItem(title: title, url: absoluteURL(row[1], base: base), iconURL: absoluteURL(row[2], base: base)))
        }
        if !items.isEmpty { return dedupe(items) }
        // 兜底：只抓详情链接 + 标题（图标留空）。
        let loose = groups(pattern: "<a href=\"(/flash/[A-Z0-9-]+)\"[^>]*>[\\s\\S]{0,3000}?<span data-work-title[^>]*>([^<]+)</span>", in: html)
        for row in loose where row.count >= 3 {
            let title = decodeEntities(row[2]).trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(GameItem(title: title, url: absoluteURL(row[1], base: base), iconURL: nil))
        }
        return dedupe(items)
    }

    // MARK: 迷页集

    /// 主形态：<a href="/games/<slug>">…<img src="封面" alt="游戏名 - 作品封面 - 谜页集">。
    private static func parseMiyeji(_ html: String) -> [GameItem] {
        let base = "https://miyeji.cn"
        let rows = groups(pattern: "<a[^>]*href=\"(/games/[^\"]+)\"[^>]*>[\\s\\S]{0,1200}?<img[^>]*src=\"([^\"]+)\"[^>]*alt=\"([^\"]*?)\\s*- 作品封面", in: html)
        var items: [GameItem] = []
        for row in rows where row.count >= 4 {
            let title = decodeEntities(row[3]).trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(GameItem(title: title, url: absoluteURL(row[1], base: base), iconURL: absoluteURL(row[2], base: base)))
        }
        if !items.isEmpty { return dedupe(items) }
        // 兜底：只抓 /games/ 链接 + 附近的 alt 名（图标留空）。
        let loose = groups(pattern: "<a[^>]*href=\"(/games/[^\"]+)\"[^>]*>[\\s\\S]{0,1200}?alt=\"([^\"]*?)\\s*- 作品封面", in: html)
        for row in loose where row.count >= 3 {
            let title = decodeEntities(row[2]).trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(GameItem(title: title, url: absoluteURL(row[1], base: base), iconURL: nil))
        }
        return dedupe(items)
    }

    // MARK: 解析小工具

    /// 返回每条匹配的分组（第 0 项是全匹配，从 1 开始是捕获组），
    /// 匹配不到或正则写错返回 []。
    private static func groups(pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        var out: [[String]] = []
        for m in regex.matches(in: text, range: range) {
            var row: [String] = []
            for i in 0..<m.numberOfRanges {
                if let r = Range(m.range(at: i), in: text) {
                    row.append(String(text[r]))
                } else {
                    row.append("")
                }
            }
            out.append(row)
        }
        return out
    }

    /// 按 url 去重（空标题/空地址丢掉），最多留 300 款。
    private static func dedupe(_ items: [GameItem]) -> [GameItem] {
        var seen = Set<String>()
        var out: [GameItem] = []
        for item in items {
            guard !item.title.isEmpty, !item.url.isEmpty, seen.insert(item.url).inserted else { continue }
            out.append(item)
        }
        if out.count > 300 { out = Array(out.prefix(300)) }
        return out
    }

    /// 相对地址按列表页补全成绝对地址；已经是绝对地址的原样返回。
    private static func absoluteURL(_ href: String, base: String) -> String {
        let trimmed = href.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return trimmed
        }
        if trimmed.hasPrefix("//") {
            return "https:" + trimmed
        }
        guard let baseURL = URL(string: base) else { return trimmed }
        return URL(string: trimmed, relativeTo: baseURL)?.absoluteString ?? trimmed
    }

    /// 只解页面里实际出现的几个实体（&amp; 主要是 classicjoy 的 srcSet）。
    private static func decodeEntities(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }

    // MARK: 通用请求

    /// 15 秒超时 + iPhone UA；回调统一回主线程。失败（无数据 / 非 200）回 nil。
    private func fetchText(urlString: String, completion: @escaping (String?) -> Void) {
        guard let url = URL(string: urlString) else { completion(nil); return }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode
            var text: String?
            if let data = data, code == 200 {
                text = String(data: data, encoding: .utf8)
            }
            DispatchQueue.main.async { completion(text) }
        }.resume()
    }

    // MARK: 列表缓存（UserDefaults，game_list_<源号>，只缓存解析结果）

    private struct GameListCache: Codable {
        let savedAt: Double
        let games: [GameItem]
    }

    private func readCache(source: Int) -> [GameItem]? {
        guard let d = defaults.data(forKey: "game_list_\(source)"),
              let c = try? JSONDecoder().decode(GameListCache.self, from: d) else { return nil }
        return c.games
    }

    private func saveCache(source: Int, games: [GameItem]) {
        let c = GameListCache(savedAt: Date().timeIntervalSince1970, games: games)
        if let d = try? JSONEncoder().encode(c) {
            defaults.set(d, forKey: "game_list_\(source)")
        }
    }
}
