// HostPolicy —— 分区域名判定（照 AppConfig.java 搬运）
// 规则与安卓版一字一致：内置域名不改；自定义源读 UserDefaults
// "<prefix>_custom_count" / "<prefix>_custom_<i>_url"
// （安卓是 SharedPreferences 文件 "moontv"，iOS 用 UserDefaults standard 承接）。
// 另含 ImageRefererPolicy.java 的 Swift 等价物（见文件末尾）。
// 注意：iOS 上 WKWebView 的图片请求由站点自己带 Referer，网络层抓图
// （SafeWebViewClient.shouldInterceptRequest 那套）没有等价物；
// 防盗链的等价实现是 WebJS.hookJS 里的 fixBrokenImage + referrerPolicy
// 注入（见 WebJS.swift 注释），这里只保留纯判定逻辑供其他地方复用。

import Foundation

enum HostPolicy {

    /// 基础地址（MoonTV 站点），默认 https://moontv-92w.pages.dev/。
    /// 安卓 AppConfig.getBaseUrl：保证带协议前缀、结尾带 /。
    static var baseURL: String {
        let raw = UserDefaults.standard.string(forKey: "base_url")
            ?? "https://moontv-92w.pages.dev/"
        var url = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if url.isEmpty { url = "https://moontv-92w.pages.dev/" }
        if !url.hasPrefix("http://") && !url.hasPrefix("https://") {
            url = "https://" + url
        }
        if !url.hasSuffix("/") { url += "/" }
        return url
    }

    /// 基础地址的 host（小写），供 isTrusted 兜底用。
    static var trustedHost: String {
        hostOf(baseURL) ?? ""
    }

    // MARK: - 通用辅助

    static func hostOf(_ url: String?) -> String? {
        guard let url = url, let host = URL(string: url)?.host else { return nil }
        return host.lowercased()
    }

    /// host == domain 或是 domain 的子域。
    static func hostMatches(_ host: String, _ domain: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }

    /// 逐个检查自定义源（<prefix>_custom_count 条，键 <prefix>_custom_<i>_url）。
    static func matchesCustom(_ host: String, prefix: String) -> Bool {
        let count = UserDefaults.standard.integer(forKey: prefix + "_custom_count")
        for i in 0..<count {
            let url = UserDefaults.standard.string(forKey: "\(prefix)_custom_\(i)_url") ?? ""
            if url.isEmpty { continue }
            if let h = hostOf(url), hostMatches(host, h) { return true }
        }
        return false
    }

    // MARK: - isTrusted

    /// 链接是否允许在应用内打开：about:/data:/blob:/javascript: 一律放行；
    /// 否则 host 属于任一分区（含自定义源）或等于基础地址 host 才算可信。
    static func isTrusted(url: String?) -> Bool {
        guard let url = url else { return false }
        if url.hasPrefix("about:") || url.hasPrefix("data:")
            || url.hasPrefix("blob:") || url.hasPrefix("javascript:") {
            return true
        }
        guard let host = hostOf(url) else { return false }
        let trusted = trustedHost
        if isMangaHost(host) || isVideoHost(host, trustedHost: trusted)
            || isNovelHost(host) || isGameHost(host) {
            return true
        }
        if !trusted.isEmpty {
            return host == trusted || host.hasSuffix("." + trusted)
        }
        return false
    }

    // MARK: - 各分区 host（内置 + 自定义）

    /// 漫画：MyComic、Komiic、漫本漫画（2026-11-30 加回网页版）
    /// + 包子漫画/追光影视（cn.baozimh.com / cn.twbzmg.com）与 G站漫画
    /// （godamh.com，仅作 trusted-host 保留，默认源里已删除，不要加回默认列表）。
    static func isMangaHost(_ host: String?) -> Bool {
        guard let host = host else { return false }
        if hostMatches(host, "mycomic.com") { return true }
        if hostMatches(host, "komiic.cc") { return true }
        if hostMatches(host, "manben.com") { return true }
        if hostMatches(host, "cn.baozimh.com") { return true }
        if hostMatches(host, "cn.twbzmg.com") { return true }
        if hostMatches(host, "godamh.com") { return true }
        return matchesCustom(host, prefix: "manga")
    }

    static func isMangaUrl(_ url: String?) -> Bool {
        guard let host = hostOf(url) else { return false }
        return isMangaHost(host)
    }

    /// 影视：千千影视、凡客影视（2026-12-09 精简后只剩这两个网页源；
    /// 6 个 macCMS JSON 源走原生网络层，不需要 WebView）。
    /// 保留 gazes.top / kankanya.me / z02.zgtv.online 仅作 trusted-host，
    /// 默认源里已删除，不要加回默认列表。
    static func isVideoHost(_ host: String?) -> Bool {
        isVideoHost(host, trustedHost: trustedHost)
    }

    static func isVideoHost(_ host: String?, trustedHost trusted: String) -> Bool {
        guard let host = host else { return false }
        if hostMatches(host, "www.qqys01.com") { return true }
        if hostMatches(host, "fktv.me") { return true }
        if hostMatches(host, "gazes.top") { return true }
        if hostMatches(host, "www.kankanya.me") { return true }
        if hostMatches(host, "z02.zgtv.online") { return true }
        if !trusted.isEmpty && hostMatches(host, trusted) { return true }
        return matchesCustom(host, prefix: "video")
    }

    static func isVideoUrl(_ url: String?) -> Bool {
        guard let host = hostOf(url) else { return false }
        return isVideoHost(host)
    }

    /// 小说：owlook、言情小说（xs8）、笔趣阁1（bqquge）。
    static func isNovelHost(_ host: String?) -> Bool {
        guard let host = host else { return false }
        if hostMatches(host, "www.owlook.com.cn") { return true }
        if hostMatches(host, "xs8.cn") { return true }
        if hostMatches(host, "bqquge.com") { return true }
        if hostMatches(host, "shu9999.com") { return true }
        return matchesCustom(host, prefix: "novel")
    }

    static func isNovelUrl(_ url: String?) -> Bool {
        guard let host = hostOf(url) else { return false }
        return isNovelHost(host)
    }

    /// 游戏：yikm、海拥、classicjoy、flash 保存计划、迷页集。
    static func isGameHost(_ host: String?) -> Bool {
        guard let host = host else { return false }
        if hostMatches(host, "www.yikm.net") { return true }
        if hostMatches(host, "game.haiyong.site") { return true }
        if hostMatches(host, "classicjoy.games") { return true }
        if hostMatches(host, "flash.homes") { return true }
        if hostMatches(host, "miyeji.cn") { return true }
        return matchesCustom(host, prefix: "game")
    }

    static func isGameUrl(_ url: String?) -> Bool {
        guard let host = hostOf(url) else { return false }
        return isGameHost(host)
    }

    // MARK: - 页面形态判定（MainActivity.isReadingUrl / isGamePlayingUrl）

    /// 漫画仅章节页全屏（/chapter 或 /read/）。
    static func isReadingUrl(_ url: String?) -> Bool {
        guard let url = url else { return false }
        return url.contains("/chapter") || url.contains("/read/")
    }

    /// 游戏是否正在玩（不是在浏览列表页）：地址比游戏源首页更深才算在玩；
    /// 任一游戏源的首页地址都是列表页，不算在玩。
    static func isGamePlayingUrl(_ url: String, homeURLs: [String]) -> Bool {
        if !isGameUrl(url) { return false }
        let normalized = normalizedNoTrailingSlash(url)
        let homes = homeURLs.map { normalizedNoTrailingSlash($0) }
        if homes.contains(normalized) { return false }
        return true
    }

    /// 去查询串/锚点、去末尾斜杠（不碰 "://" 里的斜杠）。
    private static func normalizedNoTrailingSlash(_ url: String) -> String {
        var u = url.split(separator: "#", maxSplits: 1).first.map(String.init) ?? url
        u = u.split(separator: "?", maxSplits: 1).first.map(String.init) ?? u
        u = u.trimmingCharacters(in: .whitespacesAndNewlines)
        while u.hasSuffix("/") { u.removeLast() }
        return u
    }
}

// MARK: - ImageRefererPolicy（照 ImageRefererPolicy.java 搬运）

/// 图片请求的 Referer 策略（纯判定部分）。
/// 安卓版由 SafeWebViewClient 用 HttpURLConnection 自行抓图并带 Referer；
/// iOS 上 WKWebView 没有 shouldInterceptRequest，抓图这一步没有等价物，
/// 防盗链改由 WebJS.hookJS 的 fixBrokenImage（img 代理重试 +
/// referrerPolicy=no-referrer）实现；这里只留 stripQueryAndFragment
///（VideoStreamProbe.isStreamUrl 在用）。
enum ImageRefererPolicy {

    /// 去掉 URL 的 ? 查询串和 # 锚点。
    static func stripQueryAndFragment(_ url: String?) -> String {
        guard let url = url else { return "" }
        var cut = url.endIndex
        if let q = url.firstIndex(of: "?"), q < cut { cut = q }
        if let h = url.firstIndex(of: "#"), h < cut { cut = h }
        return String(url[..<cut])
    }

}
