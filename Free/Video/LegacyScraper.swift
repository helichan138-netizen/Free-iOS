// LegacyScraper.swift —— 千千影视 / 凡客影视的 HTML 抓取解析（保留这两个源）。
// 这两个站没有 macCMS JSON 接口（实测 api.php/provide/vod/ 全部返回 "closed"），
// 所以列表和详情只能解析 HTML：
// - 千千 (MacCMS 服务端渲染)：/voddetail{id}.html + /vodplay/{id}-{源}-{集}.html
// - 凡客 (Next.js)：数据在 RSC 的 self.__next_f 转义 JSON 里，详情页选集是
//   episodeBtn 按钮；播放地址要 JS 运行时才算，这里拿不到直链，
//   交给 VideoStreamProbe 用隐藏 WebView 探。
// 解析规则从 Free 原有 VideoStore.swift 迁移过来（那些正则是实测过的，不改）。

import Foundation

final class LegacyScraper {

    static let shared = LegacyScraper()

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        config.urlCache = URLCache(
            memoryCapacity: 8 * 1024 * 1024,
            diskCapacity: 40 * 1024 * 1024,
            diskPath: "cinema_legacy"
        )
        session = URLSession(configuration: config)
    }

    // MARK: - 列表

    /// 首页列表。千千/凡客都是单页 SSR，没有真正的分页 —— page > 1 返回空，
    /// 让上层 hasMore = false，避免无限触发加载更多。
    func list(source: CinemaSource, page: Int) async throws -> (items: [CinemaItem], hasMore: Bool) {
        guard page == 1 else { return ([], false) }
        let html = try await fetchText(urlString: source.baseURL, referer: nil)
        let items: [CinemaItem]
        switch source.kind {
        case .qianqian:
            items = Self.parseQianqianList(html: html, baseURL: source.baseURL, sourceID: source.id)
        case .fanke:
            items = Self.parseFankeList(html: html, baseURL: source.baseURL, sourceID: source.id)
        case .macCMS:
            return ([], false)
        }
        if items.isEmpty {
            throw CinemaAPIError.decode("这个源暂时解析不到内容（可能改版了）")
        }
        return (items, false)
    }

    // MARK: - 搜索

    /// 搜索。两个站的搜索地址规律照原 VideoStore.searchURL。
    func search(source: CinemaSource, keyword: String) async throws -> (items: [CinemaItem], hasMore: Bool) {
        let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        let url: String
        switch source.kind {
        case .qianqian:
            url = "https://www.qqys01.com/vodsearch.html?wd=\(encoded)"
        case .fanke:
            url = "https://fktv.me/channel?keywords=\(encoded)"
        case .macCMS:
            return ([], false)
        }
        let html = try await fetchText(urlString: url, referer: source.baseURL)
        let items: [CinemaItem]
        switch source.kind {
        case .qianqian:
            items = Self.parseQianqianList(html: html, baseURL: source.baseURL, sourceID: source.id)
        case .fanke:
            items = Self.parseFankeList(html: html, baseURL: source.baseURL, sourceID: source.id)
        case .macCMS:
            items = []
        }
        return (items, false)
    }

    // MARK: - 详情

    /// 详情。千千有真正的选集页地址（/vodplay/...），凡客只有集名没有直链，
    /// 播放地址先用详情页地址占位，播放时由探针解析。
    func detail(source: CinemaSource, item: CinemaItem) async throws -> CinemaDetail {
        let detailURL = Self.detailURL(from: item, source: source)
        let html = try await fetchText(urlString: detailURL, referer: source.baseURL)

        switch source.kind {
        case .qianqian:
            return Self.parseQianqianDetail(html: html, detailURL: detailURL, item: item, sourceID: source.id)
        case .fanke:
            return Self.parseFankeDetail(html: html, detailURL: detailURL, item: item, sourceID: source.id)
        case .macCMS:
            throw CinemaAPIError.badURL
        }
    }

    /// item.id 形如 "qianqian-351" / "fanke-/movie/xxx/yyy"。
    /// 千千用数字 id 拼 /voddetail{id}.html，凡客的 id 直接就是路径。
    static func detailURL(from item: CinemaItem, source: CinemaSource) -> String {
        let raw = item.id
        guard let dash = raw.firstIndex(of: "-") else { return source.baseURL }
        let rest = String(raw[raw.index(after: dash)...])
        if rest.hasPrefix("/") {
            return source.homeURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + rest
        }
        if source.kind == .qianqian {
            return "https://www.qqys01.com/voddetail\(rest).html"
        }
        return rest
    }

    // MARK: - 网络

    private func fetchText(urlString: String, referer: String?) async throws -> String {
        guard let url = URL(string: urlString) else { throw CinemaAPIError.badURL }
        var req = URLRequest(url: url)
        req.setValue(CinemaAPI.UA, forHTTPHeaderField: "User-Agent")
        if let referer = referer, !referer.isEmpty {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        do {
            let (data, response) = try await session.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw CinemaAPIError.http(http.statusCode)
            }
            guard let text = String(data: data, encoding: .utf8) else {
                throw CinemaAPIError.decode("页面编码不认识")
            }
            if let reason = Self.blockedReason(html: text) {
                throw CinemaAPIError.network(reason)
            }
            return text
        } catch let e as CinemaAPIError {
            throw e
        } catch {
            throw CinemaAPIError.network("打不开这个源，检查网络后重试")
        }
    }

    /// 拦住人机验证挑战页。
    static func blockedReason(html: String) -> String? {
        if html.contains("访问验证") || html.contains("人机验证") {
            return "该源要人机验证，原生打不开，请用网页版"
        }
        return nil
    }

    // MARK: - 千千影视解析（MacCMS 服务端渲染）

    /// 列表：`<a href="/voddetail{id}.html" title="片名">` 内含 data-original 海报
    /// 与 module-item-note 更新文案；移动端变体（v-title / v-ins）也认。
    static func parseQianqianList(html: String, baseURL: String, sourceID: String) -> [CinemaItem] {
        let pattern = "(<a[^>]*href=\"(/voddetail\\d+\\.html)\"[^>]*>)(.*?)</a>"
        var out: [CinemaItem] = []
        var seen = Set<String>()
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
            title = CinemaParser.decodeEntities(title).trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { continue }

            // /voddetail351.html → id 取 351
            let digits = href.filter { $0.isNumber }
            guard !digits.isEmpty else { continue }
            let id = "\(sourceID)-\(digits)"
            guard seen.insert(id).inserted else { continue }

            var poster = capture(pattern: "data-original=\"([^\"]+)\"", in: inner)
            if poster == nil {
                poster = capture(pattern: "src=\"([^\"]+\\.(?:jpg|jpeg|png|webp)[^\"]*)\"", in: inner)
            }
            let note = capture(pattern: "module-item-note\">([^<]+)<", in: inner)
                ?? capture(pattern: "v-ins\">\\s*<p>([^<]+)</p>", in: inner, options: [.dotMatchesLineSeparators])

            out.append(CinemaItem(
                id: id,
                title: title,
                poster: poster.map { resolveURL($0, base: baseURL) },
                note: note.map { CinemaParser.decodeEntities($0).trimmingCharacters(in: .whitespacesAndNewlines) },
                year: nil,
                area: nil,
                typeName: nil,
                score: nil,
                sourceID: sourceID
            ))
        }
        return Array(out.prefix(60))
    }

    /// 详情：`<h1>` 片名、module-info-introduction-content 简介、
    /// 第一个 data-original 海报、module-play-list-link 选集。
    static func parseQianqianDetail(
        html: String,
        detailURL: String,
        item: CinemaItem,
        sourceID: String
    ) -> CinemaDetail {
        var title = capture(pattern: "<h1[^>]*>([^<]+)</h1>", in: html) ?? item.title
        title = CinemaParser.decodeEntities(title).trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { title = item.title }

        let poster = capture(pattern: "data-original=\"([^\"]+)\"", in: html)
            .map { resolveURL($0, base: detailURL) } ?? item.poster

        var synopsis = ""
        if let raw = capture(
            pattern: "module-info-introduction-content\"[^>]*>\\s*<p>([^<]{0,3000})</p>",
            in: html,
            options: [.dotMatchesLineSeparators]
        ) {
            synopsis = CinemaParser.decodeEntities(CinemaParser.stripTags(raw))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var episodes: [CinemaEpisode] = []
        var seenNames = Set<String>()
        let epPatterns = [
            "<a[^>]*href=\"(/vodplay/\\d+-\\d+-\\d+\\.html)\"[^>]*>\\s*<span>([^<]{1,30})</span>\\s*</a>",
            "<a[^>]*href=\"(/vodplay/\\d+-\\d+-\\d+\\.html)\"[^>]*>([^<]{1,30})</a>",
        ]
        for epPattern in epPatterns {
            for groups in captures(pattern: epPattern, in: html, options: [.dotMatchesLineSeparators]) {
                guard groups.count >= 3 else { continue }
                let rawName = CinemaParser.decodeEntities(groups[2])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let name = CinemaParser.normalizeEpisodeName(rawName)
                guard !name.isEmpty, name != "立即播放", !name.contains("\u{FFFD}"),
                      seenNames.insert(name).inserted else { continue }
                episodes.append(CinemaEpisode(name: name, url: resolveURL(groups[1], base: detailURL)))
            }
        }

        let line = CinemaLine(name: "千千线路", episodes: episodes)
        return CinemaDetail(
            id: item.id,
            title: title,
            poster: poster,
            note: item.note,
            year: nil,
            area: nil,
            typeName: nil,
            score: nil,
            director: nil,
            actors: nil,
            synopsis: synopsis,
            lines: episodes.isEmpty ? [] : [line],
            sourceID: sourceID
        )
    }

    // MARK: - 凡客影视解析（Next.js RSC）

    /// 列表：RSC 里的转义 JSON，字段 canonical_path / movie_name / img_x_source。
    /// 窗口截到下一个 canonical_path 为止，不串到下一条。
    static func parseFankeList(html: String, baseURL: String, sourceID: String) -> [CinemaItem] {
        var out: [CinemaItem] = []
        var seen = Set<String>()

        let pattern = "\\\\\"canonical_path\\\\\":\\\\\"(/movie/[0-9a-f]+/[^\\\\\"]+)\\\\\""
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let range = NSRange(html.startIndex..., in: html)
            let found = regex.matches(in: html, range: range)
            for (idx, m) in found.enumerated() {
                guard m.numberOfRanges >= 2,
                      let pathRange = Range(m.range(at: 1), in: html),
                      let matchRange = Range(m.range, in: html) else { continue }
                let path = String(html[pathRange])
                let id = "\(sourceID)-\(path)"
                guard seen.insert(id).inserted else { continue }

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
                title = CinemaParser.decodeEntities(unescapeRSC(title))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if title.isEmpty { continue }

                out.append(CinemaItem(
                    id: id,
                    title: title,
                    poster: poster.map { resolveURL(unescapeRSC($0), base: baseURL) },
                    note: nil,
                    year: nil,
                    area: nil,
                    typeName: nil,
                    score: nil,
                    sourceID: sourceID
                ))
            }
        }

        // 锚点兜底（热门块只有标题没海报）
        let anchorPattern = "<a[^>]*href=\"(/movie/[0-9a-f]+/[^\"]+)\"[^>]*title=\"([^\"]*)\""
        for groups in captures(pattern: anchorPattern, in: html) {
            guard groups.count >= 3 else { continue }
            let path = groups[1]
            let id = "\(sourceID)-\(path)"
            guard seen.insert(id).inserted else { continue }
            let title = CinemaParser.decodeEntities(groups[2])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { continue }
            out.append(CinemaItem(
                id: id,
                title: title,
                poster: nil,
                note: nil,
                year: nil,
                area: nil,
                typeName: nil,
                score: nil,
                sourceID: sourceID
            ))
        }
        return Array(out.prefix(60))
    }

    /// 详情：标题走 `<title>`（取第一个 " - " 之前）；海报走 JSON-LD thumbnailUrl，
    /// 兜底 og:image；简介走 meta description；选集是 episodeBtn 里的数字。
    static func parseFankeDetail(
        html: String,
        detailURL: String,
        item: CinemaItem,
        sourceID: String
    ) -> CinemaDetail {
        var title = capture(pattern: "<title>([^<]+)</title>", in: html) ?? ""
        if title.isEmpty {
            title = metaContent(html: html, attribute: "property", value: "og:title") ?? ""
        }
        title = title.components(separatedBy: " - ").first ?? title
        title = CinemaParser.decodeEntities(title).trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { title = item.title }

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
        synopsis = CinemaParser.decodeEntities(CinemaParser.stripTags(synopsis))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // 年份 / 地区：详情页 RSC 里带 release_at 与 language，抓不到就用 nil
        let year = capture(pattern: "\\\\\"release_at\\\\\":\\\\\"(\\d{4})\\\\\"", in: html)
        let area = capture(pattern: "\\\\\"language\\\\\":\\\\\"([^\\\\\"]{1,12})\\\\\"", in: html)

        var episodes: [CinemaEpisode] = []
        var seenNames = Set<String>()
        let epPattern = "episodeBtn[^>]*>\\s*<span[^>]*>([^<]+)</span>"
        for groups in captures(pattern: epPattern, in: html, options: [.dotMatchesLineSeparators]) {
            guard groups.count >= 2 else { continue }
            let raw = groups[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.isEmpty { continue }
            let name: String
            if raw.contains("第") {
                name = CinemaParser.normalizeEpisodeName(raw)
            } else if let n = Int(raw) {
                name = "第\(n)集"
            } else {
                name = raw
            }
            guard seenNames.insert(name).inserted else { continue }
            // 凡客没有直达播放地址，先用详情页地址占位；
            // 播放时 CinemaPlayerView 会用探针解析真实直链。
            episodes.append(CinemaEpisode(name: name, url: detailURL))
        }

        let line = CinemaLine(name: "凡客线路", episodes: episodes)
        return CinemaDetail(
            id: item.id,
            title: title,
            poster: poster.map { resolveURL($0, base: detailURL) } ?? item.poster,
            note: item.note,
            year: year,
            area: area,
            typeName: nil,
            score: nil,
            director: nil,
            actors: nil,
            synopsis: synopsis,
            lines: episodes.isEmpty ? [] : [line],
            sourceID: sourceID
        )
    }

    // MARK: - 正则小工具（与 VideoStore 同实现，迁移过来）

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

    static func metaContent(html: String, attribute: String, value: String) -> String? {
        let first = "<meta[^>]*\(attribute)=\"\(value)\"[^>]*content=\"([^\"]+)\""
        if let found = capture(pattern: first, in: html) { return found }
        let second = "<meta[^>]*content=\"([^\"]+)\"[^>]*\(attribute)=\"\(value)\""
        return capture(pattern: second, in: html)
    }

    static func resolveURL(_ raw: String, base: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return "" }
        if t.hasPrefix("http://") || t.hasPrefix("https://") { return t }
        if t.hasPrefix("//") { return "https:" + t }
        guard let baseURL = URL(string: base),
              let resolved = URL(string: t, relativeTo: baseURL) else { return t }
        return resolved.absoluteString
    }

    static func unescapeRSC(_ s: String) -> String {
        s.replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }
}
