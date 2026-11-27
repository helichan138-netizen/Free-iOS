// ToolsQuery2.swift —— 工具分区第二批查询类工具（2026-11-24）。
// 3 个 view，名字供 ToolsHub 按名引用，必须一字不差：
// ChinaBoxOfficeView / NovelHotListView。
// 2026-11-24 用户删了高速路况、公众号图集（本文件 §1/§6 已删）；2026-11-24 23:26 用户删了收视率排行（§7 已删）。
// 联网范式与 ToolsCommon 一致：15 秒超时，回调回主线程；失败态一律
// “加载失败，点我重试”。iOS 16 可用 API；`??` 前后留空格；不 force unwrap 联网数据。
// 接口实测（2026-11-24 VM curl）：
// - zgdypf.zgdypw.cn/getYearData?year=1 / 2026 均通，rankList 首条为哪吒之魔童闹海 / 飞驰人生3。
// - 小说热榜接的是番茄小说公开榜单页（见 NovelHotListView 注释）：
//   GET fanqienovel.com/rank/{频道}_{榜单}_{分类}，解析 __INITIAL_STATE__，
//   字体混淆文本用 FanqieFontDecode 解码；暮光的接口拿不到（sd2.v 反编译失败），
//   追书神器已下线。2026-11-24 VM 实测：男女频 × 阅读/新书 4 个榜均出 Top 10。
import Foundation
import SwiftUI
import UIKit

// MARK: - 本文件共用小 helpers

/// 筛选 chip：选中 CYAN 底 + 深字，未选中 SURFACE 底 + 描边（与 ToolsNetwork 同款式）。
private func q2FilterChip(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Text(label)
        .font(.system(size: 14, weight: selected ? .semibold : .regular))
        .foregroundColor(selected ? BG : TEXT)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(selected ? CYAN : SURFACE)
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
            .stroke(selected ? CYAN : BORDER, lineWidth: 1)
        )
    }
}

/// 加载中菊花圈（与 ToolsNetwork 同款式）。
private struct Q2LoadingView: View {
    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
            .tint(CYAN)
            Text("加载中…")
            .font(.system(size: 14))
            .foregroundColor(SUBTITLE)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 失败态按钮（与 ToolsNetwork 同款式）。
private struct Q2FailedView: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text("加载失败，点我重试")
            .font(.system(size: 15))
            .foregroundColor(SUBTITLE)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 卡片容器（与 ToolsNetwork 同款式）。
private func q2Card<Content: View>(_ content: Content) -> some View {
    content
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14)
    .background(CARD_BG)
    .cornerRadius(12)
    .overlay(
        RoundedRectangle(cornerRadius: 12)
        .stroke(BORDER, lineWidth: 1)
    )
}

/// 数字加千分位逗号，最多 2 位小数（票房 salesInWan 用）。
private func q2GroupedNumber(_ value: Double) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.groupingSeparator = ","
    formatter.maximumFractionDigits = 2
    formatter.minimumFractionDigits = 0
    return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
}

// MARK: - 4. 中国票房总榜

/// 票房总榜一条：名次 / 片名 / 票房（万）/ 均价 / 上映日期。
private struct Q2BoxOfficeItem: Identifiable {
    let id = UUID()
    let rank: Int
    let name: String
    let salesInWan: Double
    let avgPrice: String
    let premiereDate: String
}

/// 票房行补的豆瓣详情（2026-11-24，复用精选 RecommendStore 的豆瓣取数：
/// search_subjects 按片名搜 + subject_suggest 兜底 + subject_abstract +
/// 手机页 subject-intro 剧情；取数逻辑与 RecommendStore.fetchDoubanAbstract
/// / extractDoubanPlot 同款，那边在手机端已验证可用）。
/// 任一字段取不到就是 nil、不占行；整条取不到行保持原来的票房行样式。
private struct Q2BoxOfficeDetail {
    /// 豆瓣评分（0 = 无评分）。
    var rate: Double = 0
    var coverURL: String? = nil
    var plot: String? = nil
    var releaseLine: String? = nil
    var castLine: String? = nil
    var directorLine: String? = nil
    /// 有任一可用字段（含封面）才走结构化版式。
    var hasAny: Bool {
        rate > 0 || coverURL != nil || plot != nil || releaseLine != nil || castLine != nil || directorLine != nil
    }
}

/// 豆瓣 GET（复用精选 getDouban 的重试：403 反爬时隔 1 秒重试，最多 2 次）。
/// toolFetch 回调在主线程；重试等待走后台队列。
private func q2GetDouban(_ url: URL, retries: Int = 2, completion: @escaping (Data?) -> Void) {
    toolFetch(url: url) { data, code in
        if code == 403, retries > 0 {
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.0) {
                q2GetDouban(url, retries: retries - 1, completion: completion)
            }
            return
        }
        guard let data = data, code == 200 else {
            completion(nil)
            return
        }
        completion(data)
    }
}

/// 豆瓣 search_subjects 按片名搜（tag=片名，sort=recommend，最多 5 条）。
private func q2DoubanSearchURL(name: String) -> URL? {
    var c = URLComponents(string: "https://movie.douban.com/j/search_subjects")
    c?.queryItems = [
        URLQueryItem(name: "type", value: "movie"),
        URLQueryItem(name: "tag", value: name),
        URLQueryItem(name: "sort", value: "recommend"),
        URLQueryItem(name: "page_limit", value: "5"),
        URLQueryItem(name: "page_start", value: "0"),
    ]
    return c?.url
}

/// 豆瓣 subject_suggest 按片名联想（q=片名），search_subjects 搜不到时兜底。
private func q2DoubanSuggestURL(name: String) -> URL? {
    var c = URLComponents(string: "https://movie.douban.com/j/subject_suggest")
    c?.queryItems = [URLQueryItem(name: "q", value: name)]
    return c?.url
}

/// search_subjects 的 rate 可能是字符串（"9.2"）或数字，三种都认。
private func q2DoubanRate(_ v: Any?) -> Double {
    if let d = v as? Double { return d }
    if let i = v as? Int { return Double(i) }
    if let n = v as? NSNumber { return n.doubleValue }
    if let s = v as? String { return Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0 }
    return 0
}

/// search_subjects 返回：subjects[]（title / rate / cover / id）。
/// 优先片名完全一致的，找不到取第一条；返回（id， 评分， 封面）。
private func q2ParseDoubanSearch(_ data: Data, name: String) -> (id: String, rate: Double, cover: String?)? {
    guard let obj = toolJsonObject(data) as? [String: Any],
          let list = obj["subjects"] as? [[String: Any]], !list.isEmpty else { return nil }
    let target = name.trimmingCharacters(in: .whitespacesAndNewlines)
    var first: (id: String, rate: Double, cover: String?)?
    for m in list {
        guard let title = m["title"] as? String, !title.isEmpty,
              let id = m["id"] as? String, !id.isEmpty else { continue }
        let hit = (id: id, rate: q2DoubanRate(m["rate"]), cover: (m["cover"] as? String).flatMap { $0.isEmpty ? nil : $0 })
        if first == nil { first = hit }
        if title.trimmingCharacters(in: .whitespacesAndNewlines) == target { return hit }
    }
    return first
}

/// subject_suggest 返回：数组（id / title / cover / type）。
/// 只要 type 是电影且片名完全一致的；返回（id， 封面）。
private func q2ParseDoubanSuggest(_ data: Data, name: String) -> (id: String, cover: String?)? {
    guard let list = toolJsonObject(data) as? [[String: Any]] else { return nil }
    let target = name.trimmingCharacters(in: .whitespacesAndNewlines)
    for m in list {
        guard let title = m["title"] as? String, !title.isEmpty,
              let id = m["id"] as? String, !id.isEmpty else { continue }
        if let type = m["type"] as? String, !type.isEmpty, type != "movie" { continue }
        if title.trimmingCharacters(in: .whitespacesAndNewlines) == target {
            return (id: id, cover: (m["cover"] as? String).flatMap { $0.isEmpty ? nil : $0 })
        }
    }
    return nil
}

/// 评分：9.0 → “9分”，9.2 → “9.2分”（与精选 formatScore 同款）。
private func q2FormatScore(_ s: Double) -> String {
    if s.truncatingRemainder(dividingBy: 1) == 0 { return "\(Int(s))分" }
    return "\(s)分"
}

/// 票房显示（暮光 zh1.b 口径）：千分位逗号，≥10000 万显示为亿元。
private func q2BoxOfficeSalesText(_ salesInWan: Double) -> String {
    if salesInWan >= 10000 {
        let yi = salesInWan / 10000.0
        var text = String(format: "%.2f", yi)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return "\(text)亿"
    }
    return "\(q2GroupedNumber(salesInWan))万"
}

/// 按片名补豆瓣详情：search_subjects（拿 id/评分/封面）→ 搜不到用
/// subject_suggest 兜底（拿 id/封面）→ 并行取 subject_abstract +
/// 手机页剧情。任一步失败都回 nil（行保持原样，不编数据）。
private func q2FetchDoubanDetail(name: String, completion: @escaping (Q2BoxOfficeDetail?) -> Void) {
    guard let searchURL = q2DoubanSearchURL(name: name) else {
        completion(nil)
        return
    }
    q2GetDouban(searchURL) { data in
        var subjectId: String?
        var detail = Q2BoxOfficeDetail()
        if let data = data, let hit = q2ParseDoubanSearch(data, name: name) {
            subjectId = hit.id
            detail.rate = hit.rate
            detail.coverURL = hit.cover
        }
        if subjectId != nil {
            q2FillDoubanAbstract(subjectId: subjectId, detail: detail, completion: completion)
            return
        }
        guard let suggestURL = q2DoubanSuggestURL(name: name) else {
            completion(nil)
            return
        }
        q2GetDouban(suggestURL) { data in
            guard let data = data, let hit = q2ParseDoubanSuggest(data, name: name) else {
                completion(nil)
                return
            }
            if detail.coverURL == nil { detail.coverURL = hit.cover }
            q2FillDoubanAbstract(subjectId: hit.id, detail: detail, completion: completion)
        }
    }
}

/// 取 subject_abstract（导演/主演/上架/地区/类型/短评）+ 手机页剧情，
/// 并行取完拼成详情（与 RecommendStore.fetchDoubanAbstract 同款）；
/// 剧情取不到时回落短评名句。id 为空时直接回传入的 detail（可能只有
/// 评分/封面）——不拦行显示。
private func q2FillDoubanAbstract(subjectId: String?, detail: Q2BoxOfficeDetail, completion: @escaping (Q2BoxOfficeDetail?) -> Void) {
    guard let subjectId = subjectId, !subjectId.isEmpty else {
        completion(detail.hasAny ? detail : nil)
        return
    }
    let group = DispatchGroup()
    var abstract: [String: Any]?
    var plot: String?
    group.enter()
    if let url = URL(string: "https://movie.douban.com/j/subject_abstract?subject_id=\(subjectId)") {
        q2GetDouban(url) { data in
            if let data = data, let obj = toolJsonObject(data) as? [String: Any] {
                abstract = obj["subject"] as? [String: Any]
            }
            group.leave()
        }
    } else {
        group.leave()
    }
    group.enter()
    if let url = URL(string: "https://m.douban.com/movie/subject/\(subjectId)/") {
        q2GetDouban(url) { data in
            if let data = data, let html = String(data: data, encoding: .utf8) {
                plot = q2ExtractDoubanPlot(html)
            }
            group.leave()
        }
    } else {
        group.leave()
    }
    group.notify(queue: .main) {
        var result = detail
        if let plot = plot, !plot.isEmpty {
            result.plot = plot
        } else if let s = abstract,
                  let sc = s["short_comment"] as? [String: Any],
                  let content = sc["content"] as? String, !content.isEmpty {
            result.plot = content
        }
        if let s = abstract {
            var line1: [String] = []
            if let year = s["release_year"] as? String, !year.isEmpty { line1.append("上架：\(year)") }
            if let region = s["region"] as? String, !region.isEmpty { line1.append(region) }
            if let types = s["types"] as? [String], !types.isEmpty { line1.append(types.joined(separator: " / ")) }
            if !line1.isEmpty { result.releaseLine = line1.joined(separator: " · ") }
            if let directors = s["directors"] as? [String], !directors.isEmpty {
                result.directorLine = "导演：" + directors.prefix(2).joined(separator: "、")
            }
            if let actors = s["actors"] as? [String], !actors.isEmpty {
                result.castLine = "主演：" + actors.prefix(3).joined(separator: "、")
            }
        }
        completion(result.hasAny ? result : nil)
    }
}

/// 从豆瓣手机版详情页 HTML 取剧情简介（与 RecommendStore.extractDoubanPlot
/// 同款：<section class="subject-intro">…<p>正文</p>，去标签、去实体、压空白）。
private func q2ExtractDoubanPlot(_ html: String) -> String? {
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

struct ChinaBoxOfficeView: View {
    @State private var yearIndex = 0
    @State private var items: [Q2BoxOfficeItem] = []
    @State private var titleText = ""
    @State private var updateText = ""
    @State private var loading = false
    @State private var failed = false
    @State private var didLoad = false
    /// 已补到的豆瓣详情（按片名；行出现时懒加载补，取到即切结构化版式）。
    @State private var details: [String: Q2BoxOfficeDetail] = [:]
    /// 跨年份/进出页共享的豆瓣缓存（static：同一 App 会话内每片名只查一次；
    /// 失败也记 attempted，不再重复请求；正在查的记 inflight，防重复请求）。
    private static var detailCache: [String: Q2BoxOfficeDetail] = [:]
    private static var attemptedTitles: Set<String> = []
    private static var inflightTitles: Set<String> = []

    /// 年份筛选：全部（传 year=1）、2026…2017。
    private static let years = ["全部", "2026", "2025", "2024", "2023", "2022", "2021", "2020", "2019", "2018", "2017"]

    private var yearParam: String {
        yearIndex == 0 ? "1" : Self.years[yearIndex]
    }

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            VStack(spacing: 0) {
                // 年份筛选 chips。
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(0..<Self.years.count, id: \.self) { i in
                            q2FilterChip(Self.years[i], selected: yearIndex == i) {
                                guard i != yearIndex else { return }
                                yearIndex = i
                                fetch()
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
                Divider()
                .background(BORDER)

                if loading && items.isEmpty {
                    Q2LoadingView()
                } else if failed && items.isEmpty {
                    Q2FailedView(action: { fetch() })
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            if !titleText.isEmpty || !updateText.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    if !titleText.isEmpty {
                                        Text(titleText)
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundColor(TEXT)
                                    }
                                    if !updateText.isEmpty {
                                        Text(updateText)
                                        .font(.system(size: 13))
                                        .foregroundColor(SUBTITLE)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                            }
                            ForEach(items) { item in
                                Q2BoxOfficeRow(item: item, detail: details[item.name])
                                    .onAppear { enrichIfNeeded(name: item.name) }
                                Divider()
                                .background(BORDER)
                                .padding(.leading, 56)
                            }
                        }
                        .padding(.bottom, 16)
                    }
                }
            }
        }
        .navigationTitle("中国票房总榜")
        .onAppear {
            if !didLoad {
                didLoad = true
                fetch()
            }
        }
    }

    /// 行出现时补豆瓣详情（懒加载）：已有/已试过/正在查的直接跳过；
    /// 查到先写静态缓存，再写回 @State 触发行切结构化版式。
    /// toolFetch 回调在主线程，@State 写回不用再切线程。
    private func enrichIfNeeded(name: String) {
        if details[name] != nil { return }
        if let cached = Self.detailCache[name] {
            details[name] = cached
            return
        }
        if Self.attemptedTitles.contains(name) || Self.inflightTitles.contains(name) { return }
        Self.inflightTitles.insert(name)
        q2FetchDoubanDetail(name: name) { detail in
            Self.inflightTitles.remove(name)
            Self.attemptedTitles.insert(name)
            guard let detail = detail else { return }
            Self.detailCache[name] = detail
            details[name] = detail
        }
    }

    /// GET https://zgdypf.zgdypw.cn/getYearData?year=<年份>；
    /// 解析 {rankList: [{rank, name, salesInWan, avgPrice, premiereDate}], title, updateTimeDesc}。
    /// 实测（2026-11-24 VM）：year=1 与 year=2026 均通；salesInWan / avgPrice 是数字字符串。
    private func fetch() {
        guard let url = URL(string: "https://zgdypf.zgdypw.cn/getYearData?year=\(yearParam)") else {
            failed = true
            return
        }
        loading = true
        failed = false
        toolFetch(url: url) { data, code in
            loading = false
            guard let data = data, code == 200,
                  let obj = toolJsonObject(data) as? [String: Any],
                  let list = obj["rankList"] as? [[String: Any]], !list.isEmpty else {
                failed = true
                return
            }
            var parsed: [Q2BoxOfficeItem] = []
            for item in list {
                let name = toolString(item, "name")
                if name.isEmpty { continue }
                // salesInWan 是字符串数字（如 "1544614.07"），先按字符串解析，失败再按数字取。
                var sales: Double = 0
                if let s = item["salesInWan"] as? String {
                    sales = Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
                } else if let n = item["salesInWan"] as? NSNumber {
                    sales = n.doubleValue
                }
                parsed.append(Q2BoxOfficeItem(
                    rank: toolInt(item, "rank", fallback: parsed.count + 1),
                    name: name,
                    salesInWan: sales,
                    avgPrice: toolString(item, "avgPrice"),
                    premiereDate: toolString(item, "premiereDate")
                ))
            }
            if parsed.isEmpty {
                failed = true
            } else {
                failed = false
                items = parsed
                titleText = toolString(obj, "title")
                updateText = toolString(obj, "updateTimeDesc")
            }
        }
    }
}

/// 票房行：有豆瓣详情时走精选同款结构化电影版式（排名 + 海报 + 标题/
/// 票房 / 评分 / 上架 / 主演 / 导演 + 剧情全宽在封面下），字段、字号、
/// 间距与 RecommendRow 的结构化分支一致（排名 20pt、间距 10pt、
/// 海报 56×78、标题 15、正文 12、剧情缩进 30pt）；没取到详情时
/// 保持原来的票房行（排名 28pt、无海报）。票房数字仍用 15pt 半粗体
/// CYAN，保持醒目；均价·上映日期行原样保留。
private struct Q2BoxOfficeRow: View {
    let item: Q2BoxOfficeItem
    let detail: Q2BoxOfficeDetail?

    var body: some View {
        if let detail = detail, detail.hasAny {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 10) {
                    Text("\(item.rank)")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(item.rank <= 3 ? CYAN : TEXT)
                        .frame(width: 20, alignment: .center)
                        .padding(.top, 2)
                    coverView(detail: detail)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.name)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(TEXT)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(q2BoxOfficeSalesText(item.salesInWan))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(CYAN)
                        if detail.rate > 0 {
                            Text("豆瓣 \(q2FormatScore(detail.rate))")
                                .font(.system(size: 12))
                                .foregroundColor(SUBTITLE)
                                .lineLimit(1)
                        }
                        if let line = detail.releaseLine, !line.isEmpty {
                            Text(line)
                                .font(.system(size: 12))
                                .foregroundColor(SUBTITLE)
                                .lineLimit(1)
                        }
                        if let line = detail.castLine, !line.isEmpty {
                            Text(line)
                                .font(.system(size: 12))
                                .foregroundColor(SUBTITLE)
                                .lineLimit(1)
                        }
                        if let line = detail.directorLine, !line.isEmpty {
                            Text(line)
                                .font(.system(size: 12))
                                .foregroundColor(SUBTITLE)
                                .lineLimit(1)
                        }
                        if !item.avgPrice.isEmpty || !item.premiereDate.isEmpty {
                            Text([item.avgPrice.isEmpty ? "" : "均价 \(item.avgPrice) 元", item.premiereDate].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.system(size: 13))
                                .foregroundColor(SUBTITLE)
                        }
                    }
                    Spacer()
                }
                // 剧情简介：从封面图下面开始写（左对齐封面左缘，
                // 排名 20pt + 间距 10pt = 缩进 30pt，与精选一致）。
                if let plot = detail.plot, !plot.isEmpty {
                    Text(plot)
                        .font(.system(size: 12))
                        .foregroundColor(SUBTITLE)
                        .multilineTextAlignment(.leading)
                        .padding(.leading, 30)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        } else {
            HStack(alignment: .top, spacing: 12) {
                Text("\(item.rank)")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(item.rank <= 3 ? CYAN : TEXT)
                    .frame(width: 28, alignment: .center)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(TEXT)
                    Text(q2BoxOfficeSalesText(item.salesInWan))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(CYAN)
                    if !item.avgPrice.isEmpty || !item.premiereDate.isEmpty {
                        Text([item.avgPrice.isEmpty ? "" : "均价 \(item.avgPrice) 元", item.premiereDate].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.system(size: 13))
                            .foregroundColor(SUBTITLE)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    /// 封面 56×78（与精选影视海报同尺寸）：豆瓣图走带 Referer + 磁盘缓存
    /// 的 CachedCoverImage（精选同款共用组件）；没封面时用纯色占位，保持对齐。
    @ViewBuilder
    private func coverView(detail: Q2BoxOfficeDetail) -> some View {
        if let urlString = detail.coverURL, !urlString.isEmpty {
            CachedCoverImage(urlString: urlString, width: 56, height: 78)
        } else {
            Rectangle()
                .fill(SURFACE)
                .frame(width: 56, height: 78)
                .cornerRadius(8)
        }
    }
}

// MARK: - 5. 小说热榜（番茄小说公开榜单）

/// 番茄榜单里的一个分类（id 与名字都从榜单页 __INITIAL_STATE__ 里来）。
private struct Q2FanqieCategory: Identifiable, Equatable {
    let id: String
    let name: String
}

/// 番茄榜单里的一本书（书名/作者/在读数在原数据里是字体混淆文本，已解码）。
private struct Q2FanqieBook: Identifiable {
    let id: String
    let rank: Int
    let title: String
    let author: String
    let reads: String
    let status: String
    let words: String
    let intro: String
    let coverURL: String
    let pageURL: String
    let rankDiff: Int
}

struct NovelHotListView: View {
    // 频道：0 男频 / 1 女频。
    @State private var genderIndex = 0
    // 榜单类型：0 阅读榜 / 1 新书榜。
    @State private var rankIndex = 0
    // 各频道的分类（首次拉榜单页时从 rankCategoryTypeList 取到）。
    @State private var maleCategories: [Q2FanqieCategory] = []
    @State private var femaleCategories: [Q2FanqieCategory] = []
    // 当前分类下标。
    @State private var categoryIndex = 0
    @State private var books: [Q2FanqieBook] = []
    @State private var loading = false
    @State private var failed = false
    @State private var didLoad = false

    /// 榜单类型：番茄只有阅读榜 / 新书榜两种（type 2 / 1）。
    private static let rankTypes: [(String, Int)] = [("阅读榜", 2), ("新书榜", 1)]
    /// 首次拉取用的入口分类：男频 1141（西方奇幻）、女频 1139（古风世情）。
    private static let entryCategoryIDs = ["1141", "1139"]

    private var categories: [Q2FanqieCategory] {
        genderIndex == 0 ? maleCategories : femaleCategories
    }

    private var currentCategoryID: String {
        if categories.isEmpty {
            return Self.entryCategoryIDs[genderIndex]
        }
        return categories[min(categoryIndex, categories.count - 1)].id
    }

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            VStack(spacing: 0) {
                // 频道切换。
                HStack(spacing: 8) {
                    q2FilterChip("男频", selected: genderIndex == 0) { selectGender(0) }
                    q2FilterChip("女频", selected: genderIndex == 1) { selectGender(1) }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                // 分类 chips（分类从榜单页拉到，没拉到前先不显示）。
                if !categories.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(0..<categories.count, id: \.self) { i in
                                q2FilterChip(categories[i].name, selected: categoryIndex == i) {
                                    selectCategory(i)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 4)
                    }
                }
                // 榜单类型 chips。
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(0..<Self.rankTypes.count, id: \.self) { i in
                            q2FilterChip(Self.rankTypes[i].0, selected: rankIndex == i) {
                                selectRank(i)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                }
                Divider()
                .background(BORDER)
                .padding(.top, 8)

                if loading && books.isEmpty {
                    Q2LoadingView()
                } else if failed && books.isEmpty {
                    Q2FailedView(action: { fetch() })
                } else {
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            ForEach(books) { book in
                                Button(action: { openBook(book) }) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack(alignment: .top, spacing: 12) {
                                            Text("\(book.rank)")
                                                .font(.system(size: 18, weight: .bold))
                                                .foregroundColor(book.rank <= 3 ? CYAN : TEXT)
                                                .frame(width: 26, alignment: .center)
                                                .padding(.top, 2)
                                            // 封面（番茄给的是带签名的图床链接，拉榜单时刚取到，未过期）。
                                            AsyncImage(url: URL(string: book.coverURL)) { phase in
                                                if let image = phase.image {
                                                    image.resizable().scaledToFill()
                                                } else {
                                                    Rectangle().fill(SURFACE)
                                                }
                                            }
                                            .frame(width: 54, height: 72)
                                            .cornerRadius(6)
                                            VStack(alignment: .leading, spacing: 4) {
                                                HStack(spacing: 6) {
                                                    Text(book.title)
                                                        .font(.system(size: 16, weight: .semibold))
                                                        .foregroundColor(TEXT)
                                                        .lineLimit(1)
                                                    if book.rankDiff != 0 {
                                                        Text(book.rankDiff > 0 ? "▲\(book.rankDiff)" : "▼\(-book.rankDiff)")
                                                            .font(.system(size: 12, weight: .semibold))
                                                            .foregroundColor(book.rankDiff > 0 ? CYAN : SUBTITLE)
                                                    }
                                                }
                                                Text(subtitle(for: book))
                                                    .font(.system(size: 13))
                                                    .foregroundColor(SUBTITLE)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                        }
                                        // 简介全文：从封面图下面开始写（左对齐封面左缘，
                                        // 名次 26pt + 间距 12pt = 缩进 38pt，与票房行同做法）；
                                        // 番茄 book_list 的 abstract 字段本身就是完整简介，
                                        // 不再截断（原来 .lineLimit(2) 只露两行）。
                                        if !book.intro.isEmpty {
                                            Text(book.intro)
                                                .font(.system(size: 13))
                                                .foregroundColor(TEXT)
                                                .multilineTextAlignment(.leading)
                                                .lineSpacing(2)
                                                .padding(.leading, 38)
                                        }
                                    }
                                    .padding(12)
                                }
                                .buttonStyle(.plain)
                                .background(CARD_BG)
                                .cornerRadius(12)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                        .stroke(BORDER, lineWidth: 1)
                                )
                            }
                            // 来源说明。
                            Text("数据来自番茄小说公开榜单 · 每分类 Top 10")
                                .font(.system(size: 12))
                                .foregroundColor(SUBTITLE)
                                .padding(.vertical, 8)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                }
            }
        }
        .navigationTitle("小说热榜")
        .onAppear {
            if !didLoad {
                didLoad = true
                fetch()
            }
        }
    }

    /// 行副标题：作者 · 状态 · 在读 · 字数（空项跳过）。
    private func subtitle(for book: Q2FanqieBook) -> String {
        [book.author, book.status, book.reads, book.words]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private func selectGender(_ index: Int) {
        guard index != genderIndex else { return }
        genderIndex = index
        categoryIndex = 0
        fetch()
    }

    private func selectRank(_ index: Int) {
        guard index != rankIndex else { return }
        rankIndex = index
        fetch()
    }

    private func selectCategory(_ index: Int) {
        guard index != categoryIndex else { return }
        categoryIndex = index
        fetch()
    }

    private func openBook(_ book: Q2FanqieBook) {
        guard let url = URL(string: book.pageURL) else { return }
        UIApplication.shared.open(url)
    }

    /// 拉番茄榜单页：https://fanqienovel.com/rank/{频道}_{榜单}_{分类}。
    /// 频道 1=男频 / 0=女频；榜单 2=阅读榜 / 1=新书榜。
    /// 必须用桌面 UA：iPhone UA 拿到的移动版页面 __INITIAL_STATE__ 里 book_list 是 null。
    private func fetch() {
        let gender = genderIndex == 0 ? 1 : 0
        let rankType = Self.rankTypes[rankIndex].1
        let catID = currentCategoryID
        guard let url = URL(string: "https://fanqienovel.com/rank/\(gender)_\(rankType)_\(catID)") else {
            failed = true
            return
        }
        loading = true
        failed = false
        // 请求发出时的频道（闭包里用它存分类，避免快速切频道时两路回调写错一组）。
        let requestGender = genderIndex
        let headers = [
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Safari/537.36",
            "Referer": "https://fanqienovel.com/",
            "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8",
        ]
        toolFetchWithHeaders(url: url, headers: headers) { data, code in
            loading = false
            guard let data = data, code == 200,
                  let html = String(data: data, encoding: .utf8),
                  let state = Self.extractState(from: html),
                  let rank = state["rank"] as? [String: Any],
                  let rawBooks = rank["book_list"] as? [[String: Any]], !rawBooks.isEmpty else {
                failed = true
                return
            }
            // 分类：首次拉到时从 rankCategoryTypeList 取（男频 19 / 女频 18）。
            if let catMap = rank["rankCategoryTypeList"] as? [String: Any] {
                let key = requestGender == 0 ? "male" : "female"
                if let rawCats = catMap[key] as? [[String: Any]] {
                    let parsed = rawCats.compactMap { d -> Q2FanqieCategory? in
                        let id = toolString(d, "id")
                        let name = d["name"] as? String ?? ""
                        if id.isEmpty || name.isEmpty { return nil }
                        return Q2FanqieCategory(id: id, name: name)
                    }
                    if !parsed.isEmpty {
                        if requestGender == 0 { maleCategories = parsed } else { femaleCategories = parsed }
                        if categoryIndex >= parsed.count { categoryIndex = 0 }
                    }
                }
            }
            var parsed: [Q2FanqieBook] = []
            for (index, raw) in rawBooks.enumerated() {
                let bookId = Self.firstString(raw, ["book_id", "bookId"])
                let title = FanqieFontDecode.decode(Self.firstString(raw, ["book_name", "bookName", "title"]))
                if title.isEmpty { continue }
                let author = FanqieFontDecode.decode(Self.firstString(raw, ["author", "author_name", "authorName"]))
                let readsRaw = FanqieFontDecode.decode(Self.firstString(raw, ["reading_count", "readingCount", "reads", "read_count", "readCount"]))
                let intro = FanqieFontDecode.decode(Self.firstString(raw, ["abstract", "intro", "description", "brief"]))
                    .replacingOccurrences(of: "\n", with: " ")
                let cover = Self.firstString(raw, ["thumbUri", "thumb_uri", "cover_url", "coverUrl", "cover"])
                let statusRaw = Self.firstString(raw, ["creationStatus", "creation_status"])
                let status = statusRaw == "0" ? "已完结" : statusRaw == "1" ? "连载中" : ""
                let rawURL = Self.firstString(raw, ["url", "page_url", "pageUrl"])
                let pageURL = rawURL.isEmpty ? (bookId.isEmpty ? "" : "https://fanqienovel.com/page/\(bookId)") : rawURL
                parsed.append(Q2FanqieBook(
                    id: bookId.isEmpty ? UUID().uuidString : bookId,
                    rank: toolInt(raw, "currentPos", fallback: index + 1),
                    title: title,
                    author: author,
                    reads: Self.formatReads(readsRaw),
                    status: status,
                    words: Self.formatCount(Self.firstString(raw, ["wordNumber", "word_number"]), suffix: "字"),
                    intro: intro,
                    coverURL: cover,
                    pageURL: pageURL,
                    rankDiff: toolInt(raw, "rankPosDiff", fallback: 0)
                ))
            }
            if parsed.isEmpty {
                failed = true
            } else {
                failed = false
                books = parsed
            }
        }
    }

    /// 从榜单页 HTML 里抠 window.__INITIAL_STATE__ JSON（大括号配对扫描，字符串内的大括号不算）。
    private static func extractState(from html: String) -> [String: Any]? {
        guard let marker = html.range(of: "window.__INITIAL_STATE__="),
              let braceStart = html[marker.upperBound...].firstIndex(of: "{") else {
            return nil
        }
        var depth = 0
        var inString = false
        var escaped = false
        var i = braceStart
        while i < html.endIndex {
            let ch = html[i]
            if inString {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
            } else {
                if ch == "\"" {
                    inString = true
                } else if ch == "{" {
                    depth += 1
                } else if ch == "}" {
                    depth -= 1
                    if depth == 0 {
                        let jsonText = String(html[braceStart...i])
                        guard let jsonData = jsonText.data(using: .utf8),
                              let obj = toolJsonObject(jsonData) as? [String: Any] else {
                            return nil
                        }
                        return obj
                    }
                }
            }
            i = html.index(after: i)
        }
        return nil
    }

    /// 按顺序取字典里第一个非空字符串字段。
    private static func firstString(_ dict: [String: Any], _ keys: [String]) -> String {
        for key in keys {
            let value = toolString(dict, key)
            if !value.isEmpty { return value }
        }
        return ""
    }

    /// 在读数：725688 → "72.6万在读"；952 → "952在读"；解析不出 → ""。
    private static func formatReads(_ raw: String) -> String {
        guard let n = Int(raw.trimmingCharacters(in: .whitespacesAndNewlines)), n > 0 else { return "" }
        if n >= 10000 {
            let v = Double(n) / 10000.0
            let s = v.truncatingRemainder(dividingBy: 1) == 0 ? String(format: "%.0f", v) : String(format: "%.1f", v)
            return "\(s)万在读"
        }
        return "\(n)在读"
    }

    /// 数量：1234567 → "123.5万字"；8000 → "8000字"；解析不出 → ""。
    private static func formatCount(_ raw: String, suffix: String) -> String {
        guard let n = Int(raw.trimmingCharacters(in: .whitespacesAndNewlines)), n > 0 else { return "" }
        if n >= 10000 {
            let v = Double(n) / 10000.0
            let s = v.truncatingRemainder(dividingBy: 1) == 0 ? String(format: "%.0f", v) : String(format: "%.1f", v)
            return "\(s)万\(suffix)"
        }
        return "\(n)\(suffix)"
    }
}

// MARK: - 小说热榜数据源：番茄小说公开榜单（2026-11-24 VM 实测）
//
// 暮光的能不能拿——不能。取数在 sd2.v() 里，JADX 反编译失败
// （sd2.java:290-296，"Method not decompiled"，1046 条指令），URL 拼在该方法
// 内部；全树无小说平台域名，rank_* 参数未在任何 URL 出现；工作区没有暮光 APK/
// dex/smali 备份，没法用 baksmali 重提。只拿到了请求参数（page/频道/分类/
// rank_*），接口本身拿不到。
// 追书神器也已下线：/ranking/gender 与 /ranking/{id} 均 404，
// /book/by-categories 与 /book/fuzzy-search 均回 {"ok":false,"code":"invalid id"}。
//
// 现在接的是番茄小说公开榜单页（GitHub WindXRan/fanqie-radar 同款做法，MIT）：
// GET https://fanqienovel.com/rank/{频道}_{榜单}_{分类}
// 频道 1=男频 / 0=女频；榜单 2=阅读榜 / 1=新书榜；分类 id 从页面的
// rankCategoryTypeList 取（男频 19 / 女频 18）。页面里 window.__INITIAL_STATE__
// 的 rank.book_list 就是本分类 Top 10（total_num 100，但页内只嵌前 10，
// ?page= 翻页无效，所以本工具每分类只展示 Top 10，不做分页）。
// 必须用桌面 UA：iPhone UA 拿到的移动版页面 state 里 book_list 是 null。
// 书名/作者/在读数是字体混淆文本（PUA 码点），用 FanqieFontDecode 解码
// （解码表从 fanqie-radar 的 scraper.py 原样移植，2026-11-24 真实榜单页验证通过）。
// 注意：暮光的 6 种榜单类型（热搜/好评/蹿升/完结/新书/勤更）和 14/7 分类
// 在番茄没有对应接口，本工具只保留番茄有的两种榜单 + 番茄真实分类。
