// ToolsNetwork.swift —— 工具分区里的 2 个联网工具。
// 历史上的今天 / 每日早报。
// 2026-11-23 用户删了毒鸡汤 / 笑话语录 / 脑筋急转弯 / 随机诗经 /
// 随机名言 5 个文案工具（其中 pearapi.ai 三个接口从 VM 实测返回为空）。
// 联网范式照抄 NewsStore.fetchData：15 秒超时 + iPhone UA，回调回主线程。
// 全部免费免 Key；接口状态（2026-11-23 VM 实测）：历史/早报已实测通；
// 失败显示“加载失败，点我重试”。2026-11-24 用户删了生活常识；2026-11-24 23:26 用户删了汽车销量排行。
// 注意：不要把任何令牌、Key 写进本文件。
import Foundation
import SwiftUI

// MARK: - 通用请求（本文件内 helper，不引入新网络层）

/// 15 秒超时 + iPhone UA；回调统一回主线程（解析和状态更新都在主线程）。
private func toolsFetch(url: URL, completion: @escaping (Data?, Int?) -> Void) {
    var req = URLRequest(url: url, timeoutInterval: 15)
    req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
    URLSession.shared.dataTask(with: req) { data, response, _ in
        let code = (response as? HTTPURLResponse)?.statusCode
        DispatchQueue.main.async {
            completion(data, code)
        }
    }.resume()
}

/// JSON 解析（JSONSerialization，和 NewsStore 同一套写法）。
private func toolsJsonObject(_ data: Data) -> Any? {
    try? JSONSerialization.jsonObject(with: data)
}

/// 字典里的值转字符串：String / NSNumber（Int、Double）都认，缺失或
/// 其它类型回 ""，不崩。
private func toolsString(_ dict: [String: Any], _ key: String) -> String {
    if let s = dict[key] as? String { return s }
    if let n = dict[key] as? NSNumber { return n.stringValue }
    return ""
}

/// 字典里的值转整数：NSNumber / 数字字符串都认，解析失败回 fallback。
private func toolsInt(_ dict: [String: Any], _ key: String, fallback: Int) -> Int {
    if let n = dict[key] as? NSNumber { return n.intValue }
    if let s = dict[key] as? String, let v = Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) { return v }
    return fallback
}

/// 字典里的值转 64 位整数（销量 righttitle 是数字字符串，如 "12345"）。
private func toolsInt64(_ dict: [String: Any], _ key: String, fallback: Int64) -> Int64 {
    if let n = dict[key] as? NSNumber { return n.int64Value }
    if let s = dict[key] as? String, let v = Int64(s.trimmingCharacters(in: .whitespacesAndNewlines)) { return v }
    return fallback
}

/// 销量格式化：>= 10000 显示“x.x万”（暮光 ua1.g 同款口径），其余原样。
private func toolsFormatWan(_ value: Int64) -> String {
    if value >= 10000 {
        let v = Double(value) / 10000.0
        if v.truncatingRemainder(dividingBy: 1) == 0 { return "\(Int(v))万" }
        return String(format: "%.1f万", v)
    }
    return "\(value)"
}


// MARK: - 历史上的今天

/// 一条历史事件：年份 + 标题 + 描述 + 标签。
private struct HistoryEvent: Identifiable {
    let id = UUID()
    let year: String
    let title: String
    let description: String
    let tags: String
}

struct HistoryTodayView: View {
    @State private var events: [HistoryEvent] = []
    @State private var loading = false
    @State private var failed = false
    @State private var didLoad = false

    /// 当天日期（M/D 传整数，不补零）。
    private var month: Int {
        Calendar.current.component(.month, from: Date())
    }
    private var day: Int {
        Calendar.current.component(.day, from: Date())
    }

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            if loading && events.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                    .tint(CYAN)
                    Text("加载中…")
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
                }
            } else if failed && events.isEmpty {
                Button(action: { fetch()}) {
                    Text("加载失败，点我重试")
                    .font(.system(size: 15))
                    .foregroundColor(SUBTITLE)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        Text("\(month)月\(day)日 · 历史上的今天")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(SUBTITLE)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                        ForEach(events) { event in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(event.year)
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundColor(CYAN)
                                    Text(event.title)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(TEXT)
                                }
                                if !event.description.isEmpty {
                                    Text(event.description)
                                    .font(.system(size: 14))
                                    .foregroundColor(SUBTITLE)
                                    .lineSpacing(4)
                                }
                                if !event.tags.isEmpty {
                                    Text(event.tags)
                                    .font(.system(size: 12))
                                    .foregroundColor(DOT_OFF)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(CARD_BG)
                            .cornerRadius(12)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                .stroke(BORDER, lineWidth: 1)
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
        }
        .navigationTitle("历史上的今天")
        .onAppear {
            if !didLoad {
                didLoad = true
                fetch()
            }
        }
    }

    /// GET https://uapis.cn/api/v1/history/programmer?month={M}&day={D}；
    /// 解析 JSON 的 events[]（year/title/description/tags），最多 50 条。
    private func fetch() {
        guard let url = URL(string: "https://uapis.cn/api/v1/history/programmer?month=\(month)&day=\(day)") else {
            failed = true
            return
        }
        loading = true
        failed = false
        toolsFetch(url: url) { data, code in
            loading = false
            guard let data = data, code == 200,
            let obj = toolsJsonObject(data) as? [String: Any] else {
                failed = true
                return
            }
            // events[] 在顶层；没有就试 data.events[]。
            var rawEvents: [[String: Any]]? = obj["events"] as? [[String: Any]]
            if rawEvents == nil, let d = obj["data"] as? [String: Any] {
                rawEvents = d["events"] as? [[String: Any]]
            }
            guard let list = rawEvents, !list.isEmpty else {
                failed = true
                return
            }
            var parsed: [HistoryEvent] = []
            for item in list.prefix(50) {
                let title = toolsString(item, "title")
                if title.isEmpty { continue}
                var tags = ""
                if let arr = item["tags"] as? [String] {
                    tags = arr.joined(separator: " · ")
                } else {
                    tags = toolsString(item, "tags")
                }
                parsed.append(HistoryEvent(
                        year: toolsString(item, "year"),
                        title: title,
                        description: toolsString(item, "description"),
                        tags: tags
                ))
            }
            if parsed.isEmpty {
                failed = true
            } else {
                failed = false
                events = parsed
            }
        }
    }
}

// MARK: - 每日早报

struct DailyBriefingView: View {
    @State private var dateText = ""
    @State private var news: [String] = []
    @State private var weiyu = ""
    @State private var loading = false
    @State private var failed = false
    @State private var didLoad = false

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            if loading && news.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                    .tint(CYAN)
                    Text("加载中…")
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
                }
            } else if failed && news.isEmpty {
                Button(action: { fetch()}) {
                    Text("加载失败，点我重试")
                    .font(.system(size: 15))
                    .foregroundColor(SUBTITLE)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if !dateText.isEmpty {
                            Text(dateText)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(CYAN)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                        }
                        ForEach(Array(news.enumerated()), id: \.offset) { index, item in
                            HStack(alignment: .top, spacing: 10) {
                                Text("\(index + 1)")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(CYAN)
                                .frame(width: 22, alignment: .center)
                                Text(item)
                                .font(.system(size: 15))
                                .foregroundColor(TEXT)
                                .lineSpacing(5)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(CARD_BG)
                            .cornerRadius(12)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                .stroke(BORDER, lineWidth: 1)
                            )
                        }
                        // 微语放底部单独卡片。
                        if !weiyu.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("微语")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(SUBTITLE)
                                Text(weiyu)
                                .font(.system(size: 15))
                                .foregroundColor(TEXT)
                                .lineSpacing(5)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(SURFACE)
                            .cornerRadius(12)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                .stroke(BORDER, lineWidth: 1)
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
        }
        .navigationTitle("每日早报")
        .onAppear {
            if !didLoad {
                didLoad = true
                fetch()
            }
        }
    }

    /// GET https://api.zxki.cn/api/mrzb；解析 data.date（日期标题）、
    /// data.news[]（字符串数组，序号前缀用正则剥掉）、data.weiyu（微语）。
    private func fetch() {
        guard let url = URL(string: "https://api.zxki.cn/api/mrzb") else {
            failed = true
            return
        }
        loading = true
        failed = false
        toolsFetch(url: url) { data, code in
            loading = false
            guard let data = data, code == 200,
            let obj = toolsJsonObject(data) as? [String: Any] else {
                failed = true
                return
            }
            // data 在顶层 data 字段里；没有就试顶层本身。
            var d = obj["data"] as? [String: Any]
            if d == nil { d = obj}
            guard let dataObj = d else {
                failed = true
                return
            }
            var cleaned: [String] = []
            if let rawNews = dataObj["news"] as? [String] {
                for item in rawNews {
                    // 剥掉每条前面的序号前缀："1、"、"1."、"【1】"这类。
                    let stripped = item.replacingOccurrences(
                        of: "^\\s*(【\\d+】|\\d+[、.．]\\s*)",
                        with: "",
                        options: .regularExpression
                    ).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !stripped.isEmpty { cleaned.append(stripped) }
                }
            }
            if cleaned.isEmpty {
                failed = true
                return
            }
            failed = false
            dateText = toolsString(dataObj, "date")
            news = cleaned
            weiyu = toolsString(dataObj, "weiyu")
        }
    }
}

// MARK: - 暮光取值核实（2026-11-23，sa1.java / ua1.java）
//
// typeid：不是车型！sa1.java 里 typeid = di7 状态的整数，对应 ua1.d：
// 1 = 销量排行，2 = 关注度。本文件顶部第一行筛选就是这个（销量排行/关注度）。
// levelid：车型级别，取值来自 ua1.a 的树：
// 全部 ""；轿车 微型车1/小型车2/紧凑型3/中型车4/中大型5/大型车6；
// SUV 小型16/紧凑型17/中型18/中大型19/大型20；
// 新能源 全部新能源201908/纯电202104/插混202105/增程202106；
// MPV 21；微面 11。
// 其中“中型车 4”是百度 PropertyType.PAGE_PROPERTRY 的值（dz5.java 的
// FOUR(PAGE_PROPERTRY) 佐证）；其余数字照抄 ua1.a 字面值。
// fcttypeid：ua1.c：全部 "0"（PropertyType.UID_PROPERTRY，dz5.java 的
// ZERO(UID_PROPERTRY) 佐证）、"合资"、"自主"；本文件按任务要求传空值。
// price：ua1.b："" 全部、"0-5"、"5-8"、"8-10"、"10-15"、"15-20"、
// "20-25"、"25-35"、"35-50"、"50-100"、"100-5000"；本文件按任务要求传空值。
// 返回字段（sa1.java 解析）：returncode==0，result.list[]，每项
// lefttitle（排名，字符串转整数）、seriesname、seriesid、priceinfo、
// righttitle（销量，字符串转整数）、PvCount、rightsubtitle、seriesimage、
// histoylinkurl、pricelinkurl、histoylinkname（默认“销量趋势”）、
// rightpricetitle（默认“查成交价”）、energetype。
// 注意：暮光的车型/级别是两级联动（先选车型再选该车型下的级别），不是
// “typeid=车型 + level=级别”两个独立筛选；本文件按暮光的真实结构实现，
// 与任务原文的筛选描述有出入（任务把 typeid 当车型），以暮光源码为准。
//
// 月榜 / 年榜（2026-11-24）：App 接口 carseriesrank/list 没有周期参数
// （实测 subrank/month/date 参数全被忽略，只回最新月）；改走移动站
// listresult（salerank.js 同款）：data=YYYY-MM 拉当月榜，字段与 App
// 接口一致；data=YYYY（只要年）回空列表，无年聚合。年榜 = 该年每月
// 并行拉回后按 seriesid 加总取前 50；2025 年加总前 5（星愿 465775 /
// 宏光MINIEV 435599 / Model Y 417331 / 秦PLUS 387315 / 轩逸 320000），
// 其中星愿、宏光MINIEV、秦PLUS、轩逸与汽车之家 2025 全年轿车榜文章
// 数字逐个一致。关注度仍走 App 接口，不分月/年。
