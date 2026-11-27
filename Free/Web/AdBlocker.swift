// AdBlocker —— 游戏/漫画区广告拦截（照 AppConfig.java 搬运）
// AD_HOSTS 31 个域名一字未动；iOS 的 WKWebView 没有 shouldInterceptRequest，
// 拦截分两层实现（见 WebEngine.swift）：
// ① WKContentRuleList：buildContentBlockerJSON() 编出的规则，启动时编译并挂到
//    userContentController，对广告域名及其子域的全部子资源返回空；
// ② decidePolicyFor：拦顶层导航到广告域（WebEngine 里做）。
// 同域广告（AppConfig.isSameDomainAdUrl）：content blocker 的 url-filter
// 本身是正则，路径包含可以写，但“流地址（.m3u8/.mp4/.ts）和含 video/play/hls
// 的路径不拦”这种否定排除写不进 content blocker 规则，所以同域广告那层
// 仍由 decidePolicyFor 兜底；这里只加一条以分区 host 为 if-top-url 的
// 路径规则作第一道，真正的排除判断在 WebEngine。

import Foundation

enum AdBlocker {

    /// 31 个广告/统计域名（AppConfig.AD_HOSTS，一字未动）。
    static let adHosts: [String] = [
        "1wm.top", "adcash.com", "adnxs.com", "adservice.google.com", "adsrvr.org",
        "adsterra.com", "advertising.com", "amazon-adsystem.com",
        "cb.baidu.com", "cpro.baidu.com", "criteo.com",
        "doubleclick.net", "doubleverify.com", "exoclick.com",
        "google-analytics.com", "googleadservices.com",
        "googlesyndication.com", "googletagmanager.com",
        "googletagservices.com", "moatads.com", "onclickads.net",
        "outbrain.com", "popads.net", "popcash.net", "pos.baidu.com",
        "propellerads.com", "quantserve.com", "runative-syndicate.com",
        "scorecardresearch.com",
        "taboola.com", "tsyndicate.com"
    ]

    /// 同域名广告路径（AppConfig.SAME_DOMAIN_AD_PATHS，一字未动）。
    static let sameDomainAdPaths: [String] = [
        "/ads/", "/ad/", "/advert/", "/advertisement/",
        "/popup", "/popunder", "/sponsor/"
    ]

    static func isAdHost(_ host: String?) -> Bool {
        guard let host = host else { return false }
        let h = host.lowercased()
        return adHosts.contains { HostPolicy.hostMatches(h, $0) }
    }

    static func isAdUrl(_ url: String?) -> Bool {
        guard let host = HostPolicy.hostOf(url) else { return false }
        return isAdHost(host)
    }

    /// 同域名广告：只拦路径明确是广告的、且 host 属于影视/游戏/漫画站的
    /// 子资源；流地址（.m3u8/.mp4/.ts）和含 video/play/hls 的正常路径一律不拦。
    static func isSameDomainAdUrl(_ url: String?) -> Bool {
        guard let url = url else { return false }
        let lower = url.lowercased()
        if lower.contains(".m3u8") || lower.contains(".mp4") || lower.contains(".ts") {
            return false
        }
        guard let host = HostPolicy.hostOf(url) else { return false }
        if !HostPolicy.isVideoHost(host) && !HostPolicy.isGameHost(host)
            && !HostPolicy.isMangaHost(host) {
            return false
        }
        guard let path = URL(string: url)?.path.lowercased() else { return false }
        if path.contains("video") || path.contains("play") || path.contains("hls") {
            return false
        }
        return sameDomainAdPaths.contains { path.contains($0) }
    }

    // MARK: - WKContentRuleList JSON

    /// 把 AD_HOSTS 编成 WKContentRuleList JSON。
    /// 每条广告域名一条规则：对该域名及其子域的全部资源类型 block。
    /// 另加一条同域广告路径规则：url-filter 匹配广告路径，if-top-url
    /// 限定顶层页属于影视/游戏/漫画站；流地址与 video/play/hls 路径的
    /// 排除写不进 content blocker，仍由 decidePolicyFor 兜底（见文件头注释）。
    static func buildContentBlockerJSON() -> String {
        var rules: [[String: Any]] = []

        for host in adHosts {
            // 匹配该域名及其子域的全部 http(s) 资源。
            let escaped = NSRegularExpression.escapedPattern(for: host)
            let filter = ".*://([^/]*\\.)?" + escaped + "([/?#:]|$)"
            rules.append([
                "trigger": ["url-filter": filter],
                "action": ["type": "block"]
            ])
        }

        // 同域广告路径规则（第一道；排除判断见 decidePolicyFor）。
        let adPathAlternatives = sameDomainAdPaths
            .map { NSRegularExpression.escapedPattern(for: $0) }
            .joined(separator: "|")
        let sectionHosts = [
            "gazes.top", "www.qqys01.com", "www.kankanya.me", "fktv.me",
            "z02.zgtv.online",
            "mycomic.com", "komiic.cc", "cn.baozimh.com", "cn.twbzmg.com",
            "manben.com", "kzo.moe", "godamh.com",
            "www.yikm.net", "game.haiyong.site", "classicjoy.games",
            "flash.homes", "miyeji.cn"
        ]
        let hostAlternatives = sectionHosts
            .map { NSRegularExpression.escapedPattern(for: $0) }
            .joined(separator: "|")
        let topURLFilter = ".*://([^/]*\\.)?(" + hostAlternatives + ")(/|$)"
        rules.append([
            "trigger": [
                "url-filter": ".*(" + adPathAlternatives + ").*",
                "if-top-url": [topURLFilter]
            ],
            "action": ["type": "block"]
        ])

        guard let data = try? JSONSerialization.data(withJSONObject: rules, options: []),
              let json = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return json
    }
}
