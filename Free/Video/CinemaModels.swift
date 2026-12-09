// CinemaModels.swift —— macCMS V10 数据模型。
// 对应 CinemaHub 安卓版的 Movie.kt / VodResponse.kt。
//
// 为什么全是手写 init(from:)：各采集站的字段类型并不统一 ——
// `page` 有的返回数字 1、有的返回字符串 "1"；`vod_id` 有的给 int、有的给 "1007"；
// `vod_score` 有的给 "0.0"、有的给 0。用 Codable 自动合成的解码器遇到这种
// 立刻 typeMismatch 整包失败（实测 6 个源全挂），所以这里每个字段都走
// 「先试 Int，再试 String，再试 Double」的容错读取。

import Foundation

// MARK: - 容错解码

extension KeyedDecodingContainer {

    /// 尽量读成 Int：兼容 1 / "1" / 1.0。
    func flexibleInt(_ key: Key) -> Int? {
        if let v = try? decodeIfPresent(Int.self, forKey: key) { return v }
        if let s = try? decodeIfPresent(String.self, forKey: key) {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if let n = Int(t) { return n }
            if let d = Double(t) { return Int(d) }
        }
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return Int(d) }
        return nil
    }

    /// 尽量读成 String：兼容 "abc" / 123 / 1.5。
    func flexibleString(_ key: Key) -> String? {
        if let s = try? decodeIfPresent(String.self, forKey: key) { return s }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return String(i) }
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return String(d) }
        if let b = try? decodeIfPresent(Bool.self, forKey: key) { return b ? "1" : "0" }
        return nil
    }
}

// MARK: - 原始响应

/// /api.php/provide/vod/?ac=list 或 ac=videolist 的响应信封。
struct VodListResponse: Decodable {
    let code: Int?
    let msg: String?
    let page: Int?
    let pagecount: Int?
    let limit: String?
    let total: Int?
    let list: [VodItem]?
    /// ac=list 时才带分类表。
    let classes: [VodClass]?

    private enum CodingKeys: String, CodingKey {
        case code, msg, page, pagecount, limit, total, list
        case classes = "class"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = c.flexibleInt(.code)
        msg = c.flexibleString(.msg)
        page = c.flexibleInt(.page)
        pagecount = c.flexibleInt(.pagecount)
        limit = c.flexibleString(.limit)
        total = c.flexibleInt(.total)
        list = try? c.decodeIfPresent([VodItem].self, forKey: .list)
        classes = try? c.decodeIfPresent([VodClass].self, forKey: .classes)
    }
}

/// 分类一行。type_pid == 0 是一级分类，其余是二级。
struct VodClass: Decodable, Identifiable, Hashable {
    let typeID: Int?
    let typePID: Int?
    let typeName: String?

    private enum CodingKeys: String, CodingKey {
        case typeID = "type_id"
        case typePID = "type_pid"
        case typeName = "type_name"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        typeID = c.flexibleInt(.typeID)
        typePID = c.flexibleInt(.typePID)
        typeName = c.flexibleString(.typeName)
    }

    var id: Int { typeID ?? 0 }
    var name: String { typeName ?? "" }
    var isRoot: Bool { (typePID ?? 0) == 0 }
}

/// 一条影片。字段名保持 macCMS 的 vod_xxx 原样，避免 keyDecodingStrategy 把下划线改坏。
struct VodItem: Decodable, Hashable {
    let vodID: Int?
    let vodName: String?
    let vodPic: String?
    let vodRemarks: String?
    let vodYear: String?
    let vodArea: String?
    let vodLang: String?
    let vodActor: String?
    let vodDirector: String?
    let vodContent: String?
    let vodBlurb: String?
    let vodTime: String?
    let vodScore: String?
    let typeID: Int?
    let typeName: String?
    /// 线路名，$$$ 分隔，如 "feifan$$$ffm3u8"
    let playFrom: String?
    /// 剧集，$$$ 分线路，# 分集，$ 分「集名$地址」
    let playURL: String?

    private enum CodingKeys: String, CodingKey {
        case vodID = "vod_id"
        case vodName = "vod_name"
        case vodPic = "vod_pic"
        case vodRemarks = "vod_remarks"
        case vodYear = "vod_year"
        case vodArea = "vod_area"
        case vodLang = "vod_lang"
        case vodActor = "vod_actor"
        case vodDirector = "vod_director"
        case vodContent = "vod_content"
        case vodBlurb = "vod_blurb"
        case vodTime = "vod_time"
        case vodScore = "vod_score"
        case typeID = "type_id"
        case typeName = "type_name"
        case playFrom = "vod_play_from"
        case playURL = "vod_play_url"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        vodID = c.flexibleInt(.vodID)
        vodName = c.flexibleString(.vodName)
        vodPic = c.flexibleString(.vodPic)
        vodRemarks = c.flexibleString(.vodRemarks)
        vodYear = c.flexibleString(.vodYear)
        vodArea = c.flexibleString(.vodArea)
        vodLang = c.flexibleString(.vodLang)
        vodActor = c.flexibleString(.vodActor)
        vodDirector = c.flexibleString(.vodDirector)
        vodContent = c.flexibleString(.vodContent)
        vodBlurb = c.flexibleString(.vodBlurb)
        vodTime = c.flexibleString(.vodTime)
        vodScore = c.flexibleString(.vodScore)
        typeID = c.flexibleInt(.typeID)
        typeName = c.flexibleString(.typeName)
        playFrom = c.flexibleString(.playFrom)
        playURL = c.flexibleString(.playURL)
    }
}

// MARK: - 界面模型

/// 一集。
struct CinemaEpisode: Identifiable, Hashable {
    let name: String
    let url: String
    var id: String { name + "|" + url }
}

/// 一条线路（一个播放源）。
struct CinemaLine: Identifiable, Hashable {
    let name: String
    let episodes: [CinemaEpisode]
    var id: String { name + "|" + String(episodes.count) }
}

/// 列表里的一张卡片。
struct CinemaItem: Identifiable, Hashable {
    let id: String
    let title: String
    let poster: String?
    let note: String?
    let year: String?
    let area: String?
    let typeName: String?
    let score: String?
    /// 来源站点 id（换源后仍能认出是哪条数据）。
    let sourceID: String
}

/// 详情页数据。
struct CinemaDetail: Hashable {
    let id: String
    let title: String
    let poster: String?
    let note: String?
    let year: String?
    let area: String?
    let typeName: String?
    let score: String?
    let director: String?
    let actors: String?
    let synopsis: String
    let lines: [CinemaLine]
    let sourceID: String

    /// 第一条有剧集的线路（默认播放用）。
    var firstLine: CinemaLine? { lines.first(where: { !$0.episodes.isEmpty }) }
}

// MARK: - 源定义

/// 源的类型：JSON 走 macCMS 接口，HTML 走正则解析。
enum CinemaSourceKind: String, Hashable {
    case macCMS
    case qianqian
    case fanke
}

/// 一个影视源。
struct CinemaSource: Identifiable, Hashable {
    let id: String
    let name: String
    let baseURL: String
    let kind: CinemaSourceKind
    /// 站点首页（Referer 兜底 + 「在浏览器打开」用）。
    let homeURL: String

    /// 内置源清单：6 个 JSON + 千千 + 凡客。
    /// 顺序就是设置页里的顺序，第一个是默认源。
    /// 排序依据（2026-12-09 实测）：前四个的 m3u8 直连可播；
    /// 非凡 / 百度的 CDN 对大陆 IP 返 403，放后面当备选。
    static let builtIn: [CinemaSource] = [
        CinemaSource(
            id: "wujin", name: "无尽资源",
            baseURL: "https://api.wujinapi.me/",
            kind: .macCMS,
            homeURL: "https://www.wujinzy.com/"
        ),
        CinemaSource(
            id: "zuidazy", name: "最大资源",
            baseURL: "https://api.zuidapi.com/",
            kind: .macCMS,
            homeURL: "https://www.zuidazy.com/"
        ),
        CinemaSource(
            id: "360zy", name: "360 资源",
            baseURL: "https://www.360zy.com/",
            kind: .macCMS,
            homeURL: "https://www.360zy.com/"
        ),
        CinemaSource(
            id: "modu", name: "魔都资源",
            baseURL: "https://caiji.moduapi.cc/",
            kind: .macCMS,
            homeURL: "https://www.moduapi.cc/"
        ),
        CinemaSource(
            id: "ffzy", name: "非凡资源",
            baseURL: "https://api.ffzyapi.com/",
            kind: .macCMS,
            homeURL: "https://www.ffzyapi.com/"
        ),
        CinemaSource(
            id: "bdzy", name: "百度资源",
            baseURL: "https://api.apibdzy.com/",
            kind: .macCMS,
            homeURL: "https://www.apibdzy.com/"
        ),
        CinemaSource(
            id: "qianqian", name: "千千影视",
            baseURL: "https://www.qqys01.com/",
            kind: .qianqian,
            homeURL: "https://www.qqys01.com/"
        ),
        CinemaSource(
            id: "fanke", name: "凡客影视",
            baseURL: "https://fktv.me/",
            kind: .fanke,
            homeURL: "https://fktv.me/"
        ),
    ]

    static func source(withID id: String) -> CinemaSource? {
        builtIn.first { $0.id == id }
    }
}

// MARK: - 解析

enum CinemaParser {

    /// 清理 macCMS 常见的脏值："null" / "undefined" / 前后空白。
    static func clean(_ raw: String?) -> String {
        let v = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if v.lowercased() == "null" || v.lowercased() == "undefined" { return "" }
        return v
    }

    /// 简介：去 HTML 标签、解实体、压空白。
    static func plainText(_ raw: String?) -> String {
        var s = clean(raw)
        if s.isEmpty { return "" }
        s = s.replacingOccurrences(of: "<br>", with: "\n")
        s = s.replacingOccurrences(of: "<br/>", with: "\n")
        s = s.replacingOccurrences(of: "<br />", with: "\n")
        s = s.replacingOccurrences(of: "</p>", with: "\n")
        s = stripTags(s)
        s = decodeEntities(s)
        s = s.replacingOccurrences(of: "\u{00A0}", with: " ")
        while s.contains("\n\n\n") {
            s = s.replacingOccurrences(of: "\n\n\n", with: "\n\n")
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func stripTags(_ s: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: "<[^>]+>") else { return s }
        let range = NSRange(s.startIndex..., in: s)
        return regex.stringByReplacingMatches(in: s, range: range, withTemplate: "")
    }

    static func decodeEntities(_ s: String) -> String {
        var out = s
        out = out.replacingOccurrences(of: "&quot;", with: "\"")
        out = out.replacingOccurrences(of: "&#39;", with: "'")
        out = out.replacingOccurrences(of: "&apos;", with: "'")
        out = out.replacingOccurrences(of: "&lt;", with: "<")
        out = out.replacingOccurrences(of: "&gt;", with: ">")
        out = out.replacingOccurrences(of: "&nbsp;", with: " ")
        out = out.replacingOccurrences(of: "&ldquo;", with: "\u{201C}")
        out = out.replacingOccurrences(of: "&rdquo;", with: "\u{201D}")
        out = out.replacingOccurrences(of: "&mdash;", with: "\u{2014}")
        out = out.replacingOccurrences(of: "&hellip;", with: "\u{2026}")
        out = out.replacingOccurrences(of: "&amp;", with: "&")
        return out
    }

    /// 集名归一化："第01集" → "第1集"。
    /// 没有「第 N 集」的（正片 / 20260905期 / 预告）原样返回。
    static func normalizeEpisodeName(_ raw: String) -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return "" }
        guard let regex = try? NSRegularExpression(pattern: "第\\s*0*(\\d+)\\s*集") else { return name }
        let range = NSRange(name.startIndex..., in: name)
        guard let m = regex.firstMatch(in: name, range: range),
              m.numberOfRanges >= 2,
              let r = Range(m.range(at: 1), in: name),
              let n = Int(name[r]) else { return name }
        return "第\(n)集"
    }

    /// 拆 vod_play_url：`线路1集名$地址#集名$地址$$$线路2...`
    /// 返回与 vod_play_from 对齐的线路数组。
    static func parseLines(from: String?, url: String?) -> [CinemaLine] {
        let fromNames = clean(from)
            .components(separatedBy: "$$$")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let groups = clean(url)
            .components(separatedBy: "$$$")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var lines: [CinemaLine] = []
        for (index, group) in groups.enumerated() {
            let rawEpisodes = group.components(separatedBy: "#")
            var episodes: [CinemaEpisode] = []
            for (epIndex, raw) in rawEpisodes.enumerated() {
                let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty { continue }
                let parts = text.components(separatedBy: "$")
                if parts.count >= 2 {
                    let link = clean(parts[1])
                    if link.isEmpty { continue }
                    var name = clean(parts[0])
                    if name.isEmpty { name = "第\(epIndex + 1)集" }
                    episodes.append(CinemaEpisode(name: name, url: link))
                } else if parts.count == 1, text.hasPrefix("http") {
                    // 整条线路只有裸地址，没集名
                    episodes.append(CinemaEpisode(name: "正片", url: text))
                }
            }
            if episodes.isEmpty { continue }
            var lineName = index < fromNames.count ? fromNames[index] : ""
            if lineName.isEmpty { lineName = "线路\(index + 1)" }
            lines.append(CinemaLine(name: lineName, episodes: episodes))
        }
        return lines
    }

    /// VodItem → 列表卡片。
    static func toItem(_ raw: VodItem, sourceID: String) -> CinemaItem? {
        let title = clean(raw.vodName)
        guard !title.isEmpty else { return nil }
        let id = raw.vodID.map(String.init) ?? title
        return CinemaItem(
            id: "\(sourceID)-\(id)",
            title: title,
            poster: clean(raw.vodPic).isEmpty ? nil : clean(raw.vodPic),
            note: clean(raw.vodRemarks).isEmpty ? nil : clean(raw.vodRemarks),
            year: clean(raw.vodYear).isEmpty ? nil : clean(raw.vodYear),
            area: clean(raw.vodArea).isEmpty ? nil : clean(raw.vodArea),
            typeName: clean(raw.typeName).isEmpty ? nil : clean(raw.typeName),
            score: clean(raw.vodScore).isEmpty ? nil : clean(raw.vodScore),
            sourceID: sourceID
        )
    }

    /// VodItem → 详情。
    static func toDetail(_ raw: VodItem, sourceID: String) -> CinemaDetail? {
        let title = clean(raw.vodName)
        guard !title.isEmpty else { return nil }
        let id = raw.vodID.map(String.init) ?? title
        var synopsis = plainText(raw.vodContent)
        if synopsis.isEmpty { synopsis = plainText(raw.vodBlurb) }
        return CinemaDetail(
            id: "\(sourceID)-\(id)",
            title: title,
            poster: clean(raw.vodPic).isEmpty ? nil : clean(raw.vodPic),
            note: clean(raw.vodRemarks).isEmpty ? nil : clean(raw.vodRemarks),
            year: clean(raw.vodYear).isEmpty ? nil : clean(raw.vodYear),
            area: clean(raw.vodArea).isEmpty ? nil : clean(raw.vodArea),
            typeName: clean(raw.typeName).isEmpty ? nil : clean(raw.typeName),
            score: clean(raw.vodScore).isEmpty ? nil : clean(raw.vodScore),
            director: clean(raw.vodDirector).isEmpty ? nil : clean(raw.vodDirector),
            actors: clean(raw.vodActor).isEmpty ? nil : clean(raw.vodActor),
            synopsis: synopsis,
            lines: parseLines(from: raw.playFrom, url: raw.playURL),
            sourceID: sourceID
        )
    }
}
