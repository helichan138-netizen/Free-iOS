// NewsView.swift —— 新闻分区原生界面（头条 / 热榜 / 科技 / 国际 / 娱乐）。
// 数据源见 NewsStore（中新网+新浪 RSS、NewsNow 热榜聚合、IT之家 RSS、中新网国际+新浪国际 RSS、B站娱乐分区排行），
// 全部免费免 Key；点一条在 App 内用 SFSafariViewController 打开原文，不搬运正文。
// 顶栏/标签栏/列表样式照 LearnView，选中态用新闻红 SECTION_COLORS[6]。
import SwiftUI
import SafariServices

private let NEWS_ACCENT = SECTION_COLORS[6]

struct NewsView: View {
    @ObservedObject var store: NewsStore
    let onHomeClick: () -> Void

    private let tabs = ["头条", "热榜", "科技", "国际", "娱乐"]
    // 展示顺序：娱乐放第一位（用户 2026-11-20 20:11 要求）。
    // 存的是内部 tab 号（0 头条 / 1 热榜 / 2 科技 / 3 国际 / 4 娱乐），
    // 内部编号不动，缓存 key 和加载逻辑都不用改。
    private let tabOrder = [4, 0, 1, 2, 3]
    private let hotSources: [(id: String, label: String)] = [
        ("weibo", "微博"),
        ("zhihu", "知乎"),
        ("bilibili", "B站"),
        ("douyin", "抖音"),
        ("baidu", "百度"),
    ]
    @State private var safariItem: SafariItem?

    var body: some View {
        VStack(spacing: 0) {
            topBar
            tabBar
            if store.selectedTab == 1 {
                hotSourceChips
            }
            switch store.selectedTab {
            case 0:
                tabContent(items: store.headlineItems, loading: store.headlineLoading, error: store.headlineError, cacheNote: store.headlineCacheNote) { store.refresh() }
            case 1:
                tabContent(items: store.hotItems, loading: store.hotLoading, error: store.hotError, cacheNote: store.hotCacheNote) { store.refresh() }
            case 2:
                tabContent(items: store.techItems, loading: store.techLoading, error: store.techError, cacheNote: store.techCacheNote) { store.refresh() }
            case 3:
                tabContent(items: store.intlItems, loading: store.intlLoading, error: store.intlError, cacheNote: store.intlCacheNote) { store.refresh() }
            default:
                tabContent(items: store.entItems, loading: store.entLoading, error: store.entError, cacheNote: store.entCacheNote) { store.refresh() }
            }
            Spacer()
        }
        .background(BG)
        .onAppear { store.ensureReady() }
        .sheet(item: $safariItem) { item in
            SafariView(url: item.url)
        }
    }

    // MARK: 顶栏（返回键 + 标题“新闻” + 刷新键 + 主页键）
    // LearnView 本身没有顶栏（顶栏在 FreeApp 的 TopBarView 里），这里照
    // MusicView 的顶栏写法：返回箭头 40x40 + 标题，右上角刷新和房子键；
    // 分区里没有内层页面可回，返回键和主页键都调 onHomeClick 回主页。
    private var topBar: some View {
        HStack {
            Button(action: onHomeClick) {
                Image(systemName: "arrow.backward")
                    .font(.system(size: 20))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            Text("吃瓜")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(TEXT)
            Spacer()
            Button(action: { store.refresh() }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 18))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            Button(action: onHomeClick) {
                Image(systemName: "house")
                    .font(.system(size: 20))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: 标签栏（照 LearnView：选中态红字 + 2pt 红下划线）
    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(tabOrder, id: \.self) { tab in
                Button {
                    store.selectTab(tab)
                } label: {
                    VStack(spacing: 6) {
                        Text(tabs[tab])
                            .font(.display(15))
                            .foregroundColor(store.selectedTab == tab ? NEWS_ACCENT : SUBTITLE)
                        Rectangle()
                            .fill(store.selectedTab == tab ? NEWS_ACCENT : Color.clear)
                            .frame(height: 2)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .background(BG)
    }

    // MARK: 热榜子源 chips（照 EslTab 的级别切换：选中态红底白字）
    private var hotSourceChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(hotSources, id: \.0) { id, label in
                    Button(label) { store.selectHotSource(id) }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(store.hotSource == id ? .white : TEXT)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(store.hotSource == id ? NEWS_ACCENT : SURFACE)
                        .cornerRadius(12)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    // MARK: 列表（标题两行截断 + 来源·热度/时间灰色小字；点行内打开原文）
    private func tabContent(items: [NewsItem], loading: Bool, error: String?, cacheNote: String?, onRetry: @escaping () -> Void) -> some View {
        Group {
            if let note = cacheNote {
                Text(note)
                    .font(.system(size: 12))
                    .foregroundColor(.orange)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
            }
            if loading && items.isEmpty {
                ProgressView("正在加载…")
                    .padding(.top, 30)
            } else if let err = error, items.isEmpty {
                VStack(spacing: 12) {
                    Text(err)
                        .font(.system(size: 14))
                        .foregroundColor(SUBTITLE)
                        .multilineTextAlignment(.center)
                    Button("点一下重试") { onRetry() }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(NEWS_ACCENT)
                }
                .padding(.top, 30)
                .padding(.horizontal, 24)
            } else if items.isEmpty {
                Text("这里暂时没有内容")
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
                    .padding(.top, 30)
            } else {
                ScrollView {
                    // 2026-11-22 晚：头条排版太密，改卡片式——卡间距 12、
                    // 卡内边距 12、标题 16pt 最多 3 行，左边加封面；
                    // 原来是通栏列表 + 细分割线，行和行贴在一起。
                    // 2026-11-23 清理：VStack 改 LazyVStack——每 tab 最多
                    // 50 条，切 tab 时 50 张卡一次全建出来会掉帧。
                    LazyVStack(spacing: 12) {
                        ForEach(items) { item in
                            Button { open(item) } label: {
                                HStack(alignment: .top, spacing: 12) {
                                    NewsThumbnail(item: item)
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(item.title)
                                            .font(.system(size: 16, weight: .medium))
                                            .foregroundColor(TEXT)
                                            .lineLimit(3)
                                            .multilineTextAlignment(.leading)
                                        Text(subtitle(for: item))
                                            .font(.system(size: 12))
                                            .foregroundColor(SUBTITLE)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .padding(12)
                                .background(CARD_BG)
                                .cornerRadius(12)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
        }
    }

    private func subtitle(for item: NewsItem) -> String {
        var parts = [item.source]
        if let heat = item.heat, !heat.isEmpty { parts.append(heat) }
        if !item.time.isEmpty { parts.append(item.time) }
        return parts.joined(separator: " · ")
    }

    private func open(_ item: NewsItem) {
        if EdgeSwipeTapGuard.suppressed { return }
        guard let url = URL(string: item.url) else { return }
        safariItem = SafariItem(url: url)
    }
}

// MARK: - 列表封面

/// 头条/热榜行左边的封面（72×72）。
/// 有配图（RSS 的 enclosure / media:thumbnail / description 首图）就显示
/// 真图；没有（中新网/新浪 RSS 实测不带图）就用来源色块 + 来源首字，
/// 至少每行前面有个视觉锚点，列表不再是一溜纯文字。
private struct NewsThumbnail: View {
    let item: NewsItem
    /// 走统一磁盘缓存（CoverImageCache，推荐封面同一套）：原来是裸
    /// AsyncImage，行滚出滚回就重下一次图；现在第二次打开直接读缓存。
    /// 没图或下载失败时仍显示来源色块，视觉不变。
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                sourceTile
            }
        }
        .frame(width: 72, height: 72)
        .cornerRadius(10)
        .clipped()
        .onAppear {
            guard image == nil, let urlString = item.imageUrl, !urlString.isEmpty else { return }
            CoverImageCache.fetch(urlString: urlString) { img in
                image = img
            }
        }
    }

    /// 来源色块：来源首字白字粗体，底色按来源区分。
    private var sourceTile: some View {
        ZStack {
            sourceColor(for: item.source)
            Text(String(item.source.prefix(1)))
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(.white)
        }
    }

    private func sourceColor(for source: String) -> Color {
        switch source {
        case "中新网": return Color(hex: 0xFFDC2626)
        case "新浪": return Color(hex: 0xFFEA580C)
        case "IT之家": return Color(hex: 0xFF2563EB)
        case "B站": return Color(hex: 0xFFEC4899)
        case "微博": return Color(hex: 0xFFE6162D)
        case "知乎": return Color(hex: 0xFF0066FF)
        case "百度": return Color(hex: 0xFF2932E1)
        case "抖音": return Color(hex: 0xFF111111)
        default: return NEWS_ACCENT
        }
    }
}

// MARK: - App 内浏览器

/// sheet(item:) 要 Identifiable：同一条新闻点两次也要能再打开，用 UUID 当 id。
private struct SafariItem: Identifiable {
    let id = UUID()
    let url: URL
}

/// App 内打开原文（SFSafariViewController，系统自带阅读器，不跳出 App）。
private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
