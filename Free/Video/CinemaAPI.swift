// CinemaAPI.swift —— macCMS V10 JSON 客户端（6 个 JSON 源共用）。
// 对应 CinemaHub 安卓版 VodApi.kt + AntiHotlinkInterceptor.kt：
// - 同一个 /api.php/provide/vod/ 接口，换 baseURL 就是换源；
// - ac=videolist 取列表/搜索，ac=detail 取详情，ac=list 取分类表；
// - 所有请求带桌面 Chrome UA + Referer（部分站做了防盗链）；
// - 失败重试一次（网络抖动），超时 12 秒（移动网下 15 秒太长，起播会干等）。

import Foundation

/// 查询参数值的允许字符集：RFC 3986 unreserved（字母数字 + -._~）。
/// 中文会被编码成 %E5%93%86 这种形式，`&` `=` `+` 空格都被编码。
extension CharacterSet {
    static let urlQueryValueAllowed: CharacterSet = {
        var set = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz")
        set.insert(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        set.insert(charactersIn: "0123456789")
        set.insert(charactersIn: "-._~")
        return set
    }()
}

/// 网络层错误（给界面显示用）。
enum CinemaAPIError: LocalizedError {
    case badURL
    case http(Int)
    case decode(String)
    case empty
    case network(String)

    var errorDescription: String? {
        switch self {
        case .badURL: return "地址不对"
        case .http(let code): return "服务器返回 \(code)"
        case .decode: return "数据解析失败，这个源可能改接口了"
        case .empty: return "这个源没返回内容"
        case .network(let msg): return msg
        }
    }
}

final class CinemaAPI {

    static let shared = CinemaAPI()

    /// 接口请求用的 UA：**iOS Safari**。
    ///
    /// 为什么不用桌面 Chrome UA（2026-12-10 踩的坑）：
    /// 最大资源 / 魔都资源都挂在 Cloudflare 后面（响应头带 cf-ray）。
    /// Cloudflare 会核对 TLS 指纹和 UA 是否自洽 —— iOS 的 URLSession 发出
    /// 的是 iOS 的 TLS 指纹，却自称 Windows Chrome，直接被判成机器人返 403。
    /// 桌面端测同一个接口全 200，真机上全 403，就是这个原因。
    static let apiUA =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) " +
        "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 " +
        "Mobile/15E148 Safari/604.1"

    /// 播放流请求用的 UA：桌面 Chrome。
    /// CDN 那边的防盗链按桌面 UA 放行，换 iOS UA 反而可能被拦。
    static let streamUA = VIDEO_UA

    /// 兼容旧调用点（原来只有 UA 一个常量）。
    static let UA = apiUA

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        config.httpMaximumConnectionsPerHost = 4
        // 列表页 5 分钟内复用，翻回上一页不重新拉
        config.requestCachePolicy = .useProtocolCachePolicy
        config.urlCache = URLCache(
            memoryCapacity: 12 * 1024 * 1024,
            diskCapacity: 80 * 1024 * 1024,
            diskPath: "cinema_api"
        )
        session = URLSession(configuration: config)
    }

    // MARK: - 请求

    /// 拉一个 URL 并解码成 T。
    /// 双重 UA 回退：先用 iOS UA（Cloudflare 认这个），403 就换桌面 UA 再试。
    private func request<T: Decodable>(
        _ type: T.Type,
        url: URL,
        referer: String?,
        retry: Bool = true
    ) async throws -> T {
        var lastError: Error = CinemaAPIError.empty

        for (attempt, ua) in [Self.apiUA, Self.streamUA].enumerated() {
            do {
                let data = try await fetch(url: url, referer: referer, userAgent: ua)
                guard !data.isEmpty else { throw CinemaAPIError.empty }
                do {
                    return try JSONDecoder().decode(T.self, from: data)
                } catch {
                    // 解码失败不换 UA（换 UA 也救不了结构问题）
                    throw CinemaAPIError.decode(String(describing: error))
                }
            } catch let e as CinemaAPIError {
                lastError = e
                if case .http(403) = e, attempt == 0, retry {
                    AppLog.log("403，换桌面 UA 重试")
                    continue
                }
                if case .network = e, attempt == 0, retry {
                    try? await Task.sleep(nanoseconds: 400_000_000)
                    continue
                }
                throw e
            } catch {
                lastError = error
                throw CinemaAPIError.network("网络不通，检查连接后重试")
            }
        }
        throw lastError
    }

    /// 裸取字节。
    private func fetch(url: URL, referer: String?, userAgent: String) async throws -> Data {
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("zh-Hans-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        if let referer = referer, !referer.isEmpty {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        do {
            let (data, response) = try await session.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if !(200...299).contains(code) {
                // 把状态码和响应体开头打进日志：403 时能看出是 Cloudflare
                // 挑战页还是源站拒绝，否则只能看到 "http(403)" 无从下手。
                let preview = String(data: data.prefix(200), encoding: .utf8) ?? ""
                AppLog.log("接口 \(code) url=\(url.absoluteString.prefix(140))")
                AppLog.log("  响应=\(preview.replacingOccurrences(of: "\n", with: " "))")
                throw CinemaAPIError.http(code)
            }
            return data
        } catch let e as CinemaAPIError {
            throw e
        } catch {
            let ns = error as NSError
            AppLog.log("网络错误 code=\(ns.code) domain=\(ns.domain) url=\(url.absoluteString.prefix(120))")
            throw CinemaAPIError.network("网络不通，检查连接后重试")
        }
    }

    /// 拼接口地址。macCMS 的路径固定是 api.php/provide/vod/，
    /// baseURL 末尾有没有 / 都认。
    ///
    /// 不用 URLComponents + URLQueryItem：它会按 RFC 3986 重排参数顺序、
    /// 还会把已经百分号编码的 `%` 再转义成 `%25`，实测导致搜索接口返 403
    /// （2026-12-10 用户报「搜不了」）。这里手工拼，只对值做一次
    /// addingPercentEncoding，顺序固定。
    private func endpoint(_ source: CinemaSource, query: [String: String]) -> URL? {
        var base = source.baseURL
        if !base.hasSuffix("/") { base += "/" }
        var parts: [String] = []
        // 固定顺序：ac 在最前，其余按名字排序（服务端对顺序不敏感，但固定更好排查）
        let ordered = query.keys.sorted { a, b in
            if a == "ac" { return true }
            if b == "ac" { return false }
            return a < b
        }
        for key in ordered {
            guard let value = query[key] else { continue }
            let encoded = value.addingPercentEncoding(
                withAllowedCharacters: .urlQueryValueAllowed
            ) ?? value
            parts.append("\(key)=\(encoded)")
        }
        let queryString = parts.joined(separator: "&")
        let full = base + "api.php/provide/vod/" + (queryString.isEmpty ? "" : "?" + queryString)
        return URL(string: full)
    }

    // MARK: - 分享页解析（非凡资源专用）

    /// 非凡资源的 vod_play_url 里有一半是 `/share/{id}` 这种分享页，
    /// 返回的是 HTML 不是流。真正的 m3u8 藏在页面里的
    /// `const url = "/xxx/index.m3u8?sign=..."`，**且带时效签名**。
    ///
    /// 所以这里要先拉一次页面再抠地址。注意签名跟 IP 绑：
    /// WiFi 下解析出的地址，切到蜂窝网就会失效（403）——
    /// 这就是「WiFi 和流量表现不一样」的原因，不是 bug。
    ///
    /// 返回 nil 表示不是分享页 / 解析失败，调用方走原地址。
    func resolveSharePage(_ urlString: String, referer: String?) async -> String? {
        guard urlString.contains("/share/") else { return nil }
        guard let url = URL(string: urlString) else { return nil }
        do {
            let data = try await fetch(url: url, referer: referer, userAgent: Self.streamUA)
            guard let html = String(data: data, encoding: .utf8) else { return nil }
            // 优先找 const url = "..."
            let patterns = [
                "const\\s+url\\s*=\\s*\"([^\"]+)\"",
                "const\\s+url\\s*=\\s*'([^']+)'",
                "https?://[^\\s\"'<>]+\\.m3u8[^\\s\"'<>]*",
            ]
            for pattern in patterns {
                guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
                let range = NSRange(html.startIndex..., in: html)
                guard let m = regex.firstMatch(in: html, range: range) else { continue }
                let groupIndex = m.numberOfRanges > 1 ? 1 : 0
                guard let r = Range(m.range(at: groupIndex), in: html) else { continue }
                let raw = String(html[r]).trimmingCharacters(in: .whitespacesAndNewlines)
                if raw.isEmpty { continue }
                // 相对地址按页面域名补全
                if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
                    return raw
                }
                if raw.hasPrefix("/") {
                    if let host = url.host {
                        return "https://\(host)\(raw)"
                    }
                }
            }
            return nil
        } catch {
            return nil
        }
    }

    // MARK: - 列表

    /// 最新更新（不带分类）。page 从 1 开始。
    func latest(source: CinemaSource, page: Int) async throws -> (items: [CinemaItem], hasMore: Bool) {
        try await list(source: source, page: page, typeID: nil, keyword: nil)
    }

    /// 分类列表。
    func byType(source: CinemaSource, typeID: Int, page: Int) async throws -> (items: [CinemaItem], hasMore: Bool) {
        try await list(source: source, page: page, typeID: typeID, keyword: nil)
    }

    /// 搜索。macCMS 的搜索也走 videolist + wd 参数。
    func search(source: CinemaSource, keyword: String, page: Int) async throws -> (items: [CinemaItem], hasMore: Bool) {
        try await list(source: source, page: page, typeID: nil, keyword: keyword)
    }

    private func list(
        source: CinemaSource,
        page: Int,
        typeID: Int?,
        keyword: String?
    ) async throws -> (items: [CinemaItem], hasMore: Bool) {
        var query: [String: String] = [
            "ac": "videolist",
            "pg": String(max(1, page)),
        ]
        if let typeID = typeID { query["t"] = String(typeID) }
        if let keyword = keyword, !keyword.isEmpty { query["wd"] = keyword }

        guard let url = endpoint(source, query: query) else { throw CinemaAPIError.badURL }
        let resp = try await request(VodListResponse.self, url: url, referer: source.homeURL)

        let raw = resp.list ?? []
        let items = raw.compactMap { CinemaParser.toItem($0, sourceID: source.id) }
        // page 有的站返回字符串 "1"，已经由容错解码器处理；这里兜底用请求页
        let current = resp.page ?? page
        let total = resp.pagecount ?? 1
        return (items, current < total)
    }

    /// 分类表（设置页/分类栏用）。
    func classes(source: CinemaSource) async throws -> [VodClass] {
        guard let url = endpoint(source, query: ["ac": "list"]) else { throw CinemaAPIError.badURL }
        let resp = try await request(VodListResponse.self, url: url, referer: source.homeURL)
        return (resp.classes ?? []).filter { !$0.name.isEmpty }
    }

    // MARK: - 详情

    /// 详情：ac=detail&ids=。返回第一条的完整数据（含线路和剧集）。
    func detail(source: CinemaSource, vodID: String) async throws -> CinemaDetail {
        guard let url = endpoint(source, query: ["ac": "detail", "ids": vodID]) else {
            throw CinemaAPIError.badURL
        }
        let resp = try await request(VodListResponse.self, url: url, referer: source.homeURL)
        guard let first = resp.list?.first else { throw CinemaAPIError.empty }
        guard let detail = CinemaParser.toDetail(first, sourceID: source.id) else {
            throw CinemaAPIError.decode("详情字段不完整")
        }
        return detail
    }
}
