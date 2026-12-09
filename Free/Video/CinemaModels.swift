// CinemaModels.swift —— macCMS V10 数据模型。
// 对应 CinemaHub 安卓版的 Movie.kt / VodResponse.kt：
// 字段全部 Optional 容错，因为各采集站返回的字段并不一致（有的缺 vod_blurb，
// 有的 vod_year 是空字符串，有的 vod_play_url 直接是裸 URL 没有集名）。

import Foundation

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
    let `class`: [VodClass]?
}

/// 分类一行。type_pid == 0 是一级分类，其余是二级。
struct VodClass: Decodable, Identifiable, Hashable {
    let type_id: Int?
    let type_pid: Int?
    let type_name: String?

    var id: Int { type_id ?? 0 }
    var name: String { type_name ?? "" }
    var isRoot: Bool { (type_pid ?? 0) == 0 }
}

/// 一条影片。macCMS 的字段名全是 vod_xxx，这里保持原名不重命名，
/// 免得 Decodable 的 keyDecodingStrategy 把下划线改坏。
struct VodItem: Decodable, Hashable {
    let vod_id: Int?
    let vod_name: String?
    let vod_pic: String?
    let vod_remarks: String?
    let vod_year: String?
    let vod_area: String?
    let vod_lang: String?
    let vod_actor: String?
    let vod_director: String?
    let vod_content: String?
    let vod_blurb: String?
    let vod_time: String?
    let vod_score: String?
    let type_id: Int?
    let type_name: String?
    /// 线路名，$$$ 分隔，如 "feifan$$$ffm3u8"
    let vod_play_from: String?
    /// 剧集，$$$ 分线路，# 分集，$ 分「集名$地址」
    let vod_play_url: String?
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
    static let builtIn: [CinemaSource] = [
        CinemaSource(
            id: "ffzy", name: "非凡资源",
            baseURL: "https://api.ffzyapi.com/",
            kind: .macCMS,
            homeURL: "https://www.ffzyapi.com/"
        ),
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
            id: "bdzy", name: "百度资源",
            baseURL: "https://api.apibdzy.com/",
            kind: .macCMS,
            homeURL: "https://www.apibdzy.com/"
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
        // 连续空白压成单个换行/空格，保留段落感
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

    /// 集名归一化："第01集" → "第1集"，"更新至第12集" → "第12集"。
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
                    let url = clean(parts[1])
                    if url.isEmpty { continue }
                    var name = clean(parts[0])
                    if name.isEmpty { name = "第\(epIndex + 1)集" }
                    episodes.append(CinemaEpisode(name: name, url: url))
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
        let title = clean(raw.vod_name)
        guard !title.isEmpty else { return nil }
        let id = raw.vod_id.map(String.init) ?? title
        return CinemaItem(
            id: "\(sourceID)-\(id)",
            title: title,
            poster: clean(raw.vod_pic).isEmpty ? nil : clean(raw.vod_pic),
            note: clean(raw.vod_remarks).isEmpty ? nil : clean(raw.vod_remarks),
            year: clean(raw.vod_year).isEmpty ? nil : clean(raw.vod_year),
            area: clean(raw.vod_area).isEmpty ? nil : clean(raw.vod_area),
            typeName: clean(raw.type_name).isEmpty ? nil : clean(raw.type_name),
            score: clean(raw.vod_score).isEmpty ? nil : clean(raw.vod_score),
            sourceID: sourceID
        )
    }

    /// VodItem → 详情。
    static func toDetail(_ raw: VodItem, sourceID: String) -> CinemaDetail? {
        let title = clean(raw.vod_name)
        guard !title.isEmpty else { return nil }
        let id = raw.vod_id.map(String.init) ?? title
        var synopsis = plainText(raw.vod_content)
        if synopsis.isEmpty { synopsis = plainText(raw.vod_blurb) }
        return CinemaDetail(
            id: "\(sourceID)-\(id)",
            title: title,
            poster: clean(raw.vod_pic).isEmpty ? nil : clean(raw.vod_pic),
            note: clean(raw.vod_remarks).isEmpty ? nil : clean(raw.vod_remarks),
            year: clean(raw.vod_year).isEmpty ? nil : clean(raw.vod_year),
            area: clean(raw.vod_area).isEmpty ? nil : clean(raw.vod_area),
            typeName: clean(raw.type_name).isEmpty ? nil : clean(raw.type_name),
            score: clean(raw.vod_score).isEmpty ? nil : clean(raw.vod_score),
            director: clean(raw.vod_director).isEmpty ? nil : clean(raw.vod_director),
            actors: clean(raw.vod_actor).isEmpty ? nil : clean(raw.vod_actor),
            synopsis: synopsis,
            lines: parseLines(from: raw.vod_play_from, url: raw.vod_play_url),
            sourceID: sourceID
        )
    }
}
