// HomeTabs.swift —— 追更 / AI精选 / 心情标签页 + 语录日签 / 心情卡 / 盲盒卡
//（HomeUi.kt 的 HomeFollowTab / HomeAiTab / HomeMoodTab /
// QuoteCard / MoodCard / BlindBoxCard）
import SwiftUI

/// 追更标签页：最近打开的源（最多 20 条，第一条带声波律动）。
struct HomeFollowTab: View {
    let recent: [RecentSource]
    let lastWatch: LastWatch?
    let onRecentClick: (RecentSource) -> Void

    /// 断点续看：没看完的视频源置顶——把和上次看的视频同一站的影视条目
    /// 挪到第一位（已经是第一位就不动）。
    private var shown: [RecentSource] {
        var list = Array(recent.prefix(20))
        if let watch = lastWatch, watch.isUnfinished() {
            let resumeHost = URL(string: watch.pageUrl)?.host
            if let resumeHost = resumeHost {
                let idx = list.firstIndex {
                    $0.section == 0 && URL(string: $0.url)?.host == resumeHost
                }
                if let idx = idx, idx > 0 {
                    let item = list.remove(at: idx)
                    list.insert(item, at: 0)
                }
            }
        }
        return list
    }

    var body: some View {
        VStack(spacing: 0) {
            HomeSectionHeader(mark: "◆", markColor: PINK, title: "追更提醒", hint: "最近打开的源")
            VStack(spacing: 0) {
                if recent.isEmpty {
                    Text("还没有记录，进一个分区后会出现在这里")
                        .font(.system(size: 14))
                        .foregroundColor(SUBTITLE)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                } else {
                    let resumeWatch = lastWatch?.isUnfinished() == true ? lastWatch : nil
                    ForEach(shown.indices, id: \.self) { index in
                        let item = shown[index]
                        // 该行就是没看完的那条：副标题改成“上次看到 mm:ss”，
                        // 下面再画一条细的真实进度条（有时长才画）。
                        let isResumeRow = resumeWatch != nil && item.section == 0 &&
                            sameHost(item.url, resumeWatch!.pageUrl)
                        VStack(spacing: 0) {
                            if index == 0 {
                                HomeListRow(
                                    dotColor: SECTION_COLORS[safe: item.section] ?? SECTION_COLORS[0],
                                    title: item.name,
                                    subtitle: isResumeRow
                                        ? "上次看到 \(formatMmSs(resumeWatch!.posSec)) · \(relativeTime(item.timeMillis))"
                                        : relativeTime(item.timeMillis),
                                    onClick: { onRecentClick(item) }
                                ) {
                                    SoundWave(color: SECTION_COLORS[safe: item.section] ?? SECTION_COLORS[0])
                                }
                            } else {
                                HomeListRow(
                                    dotColor: SECTION_COLORS[safe: item.section] ?? SECTION_COLORS[0],
                                    title: item.name,
                                    subtitle: isResumeRow
                                        ? "上次看到 \(formatMmSs(resumeWatch!.posSec)) · \(relativeTime(item.timeMillis))"
                                        : relativeTime(item.timeMillis),
                                    onClick: { onRecentClick(item) }
                                )
                            }
                            if isResumeRow, let resumeWatch = resumeWatch, resumeWatch.durSec > 10 {
                                ThinProgressBar(
                                    fraction: resumeWatch.posSec / resumeWatch.durSec,
                                    color: SECTION_COLORS[safe: item.section] ?? SECTION_COLORS[0]
                                )
                                .padding(.horizontal, 16)
                                .padding(.bottom, 10)
                            }
                            if index < shown.count - 1 {
                                Rectangle()
                                    .fill(BORDER)
                                    .frame(height: 1)
                                    .padding(.horizontal, 16)
                            }
                        }
                    }
                }
            }
            .background(CARD_BG)
            .cornerRadius(16)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(BORDER, lineWidth: 1))
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 16)
        }
    }
}

/// AI精选标签页：各分区当前源，点一下直接打开。
struct HomeAiTab: View {
    let aiPicks: [AiPick]
    let onAiPickClick: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HomeSectionHeader(mark: "◆", markColor: CYAN, title: "AI 精选", hint: "按最近看的和收藏排序 · 点一下直接打开")
            VStack(spacing: 0) {
                ForEach(aiPicks.indices, id: \.self) { index in
                    let pick = aiPicks[index]
                    VStack(spacing: 0) {
                        HomeListRow(
                            dotColor: pick.accent,
                            title: pick.sectionLabel,
                            subtitle: pick.sourceName,
                            onClick: { onAiPickClick(pick.section) }
                        )
                        if index < aiPicks.count - 1 {
                            Rectangle()
                                .fill(BORDER)
                                .frame(height: 1)
                                .padding(.horizontal, 16)
                        }
                    }
                }
            }
            .background(CARD_BG)
            .cornerRadius(16)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(BORDER, lineWidth: 1))
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 16)
        }
    }
}

/// 心情标签页：心情模式 + 随机盲盒（从主页移过来，合并成一个“心情”标签页）。
struct HomeMoodTab: View {
    let onBlindTitleClick: (BlindPick) -> Void

    var body: some View {
        VStack(spacing: 0) {
            MoodCard()
            BlindBoxCard(onOpen: onBlindTitleClick)
                .padding(.bottom, 16)
        }
    }
}

/// 语录日签（主页）：每天一句真实语录，按日期轮换，点一下换一句。
/// 语录日签卡。tint：氛围色（氛围灯开时传，卡边框和标题色跟氛围色走；
/// 传 nil 时保持原来的青标题 + 灰边）。
struct QuoteCard: View {
    var tint: Color? = nil

    var body: some View {
        let dayIndex = Int((Date().timeIntervalSince1970 / 86_400) .truncatingRemainder(dividingBy: Double(DAILY_QUOTES.count)))
        QuoteCardInner(initialIndex: dayIndex, tint: tint)
    }
}

private struct QuoteCardInner: View {
    @State var index: Int
    var tint: Color? = nil

    init(initialIndex: Int, tint: Color? = nil) {
        _index = State(initialValue: initialIndex)
        self.tint = tint
    }

    var body: some View {
        let (quote, author) = DAILY_QUOTES[index]
        Button(action: { index = (index + 1) % DAILY_QUOTES.count }) {
            VStack(alignment: .leading, spacing: 0) {
                // 2026-11-23（用户定）：语录字 1.5 倍太大，改回 0.8 倍
                // （标题 18→14、正文 24→19、作者 18→14）。
                Text("语录日签 · 点我换一句")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(tint ?? CYAN)
                Text(quote)
                    .font(.system(size: 19))
                    .foregroundColor(TEXT)
                    .padding(.top, 12)
                Text("—— \(author)")
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
                    .padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .buttonStyle(.plain)
        .background(CARD_BG)
        .cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(tint?.opacity(0.55) ?? BORDER, lineWidth: 1))
        .shadow(color: tint?.opacity(0.3) ?? .clear, radius: 10, x: 0, y: 4)
        // 2026-11-23（用户定）：卡改宽、占满两边——外面本来 16+16=32pt
        // 边距，MineView 那层 16 已去掉，这里只留 8pt，几乎满宽。
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }
}

/// 心情模式（主页）：开心 / 丧 / 无聊 / 失眠，点一个显示一句对应的推荐语。
struct MoodCard: View {
    @State private var selected: Int? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("心情模式")
                .font(.display(15))
                .foregroundColor(TEXT)
            HStack(spacing: 8) {
                ForEach(MOODS.indices, id: \.self) { i in
                    FreeButton(
                        text: MOODS[i].0,
                        onClick: { selected = i },
                        accent: selected == i ? CYAN : nil
                    )
                }
                Spacer()
            }
            .padding(.top, 10)
            Text(selected.flatMap { MOODS[safe: $0]?.1 } ?? "选一个心情，看看今晚适合看什么")
                .font(.system(size: 14))
                .foregroundColor(SUBTITLE)
                .padding(.top, 10)
        }
        .padding(16)
        .background(CARD_BG)
        .cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(BORDER, lineWidth: 1))
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 4)
    }
}

/// 随机盲盒（心情标签页）：点一下随机抽一个热门片名 / 书名 / 漫名，
// 点名字直接在该分区当前源里搜它，出搜索结果（成品），
// 而不是只打开源首页再让用户自己搜。
struct BlindBoxCard: View {
    let onOpen: (BlindPick) -> Void

    @State private var pick: BlindPick? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("随机盲盒")
                .font(.display(15))
                .foregroundColor(TEXT)
            Text("不知道看什么？让 App 替你抽一个")
                .font(.system(size: 13))
                .foregroundColor(SUBTITLE)
                .padding(.top, 4)
            FreeButton(
                text: "抽一个",
                onClick: {
                    let (section, title) = BLIND_TITLES.randomElement() ?? (0, "庆余年")
                    pick = BlindPick(section: section, title: title)
                },
                accent: PINK
            )
            .padding(.top, 10)
            if let p = pick {
                Button(action: { onOpen(p) }) {
                    HStack(spacing: 0) {
                        Text("抽到了「\(p.title)」")
                            .font(.system(size: 15))
                            .foregroundColor(TEXT)
                        Text(" · \(SECTION_LABELS[safe: p.section] ?? SECTION_LABELS[0]) · 点名字去搜")
                            .font(.system(size: 13))
                            .foregroundColor(SUBTITLE)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .padding(.top, 10)
            }
        }
        .padding(16)
        .background(CARD_BG)
        .cornerRadius(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(BORDER, lineWidth: 1))
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 4)
    }
}
