// RecommendView.swift —— 每日推荐分区原生界面（电影 / 综艺 / 电视剧）。
// 样式照 LearnView：顶栏（返回 + 标题 + 刷新 + 主页键）+ 标签栏（选中态下划线）+ 列表行。
// 点影视行 → App 内 SFSafariViewController 打开详情页。
// 每日轮换：每天用当天日期做种子取 12 条，第 1 条是“今日主推”（行里 rank==1 的那条）。
import SwiftUI
import SafariServices

private let RECOMMEND_ACCENT = SECTION_COLORS[7]  // 推荐粉 0xFFEC4899

struct RecommendView: View {
    @ObservedObject var store: RecommendStore
    let onHomeClick: () -> Void

    @State private var safariItem: SafariItem?

    var body: some View {
        VStack(spacing: 0) {
            topBar
            tabBar
            tabContent
        }
        .background(BG)
        .onAppear { store.ensureReady() }
        .sheet(item: $safariItem) { item in
            SafariView(url: item.url)
        }
    }

    // MARK: - 顶栏（返回 + 标题 + 刷新 + 主页键）

    private var topBar: some View {
        HStack {
            Button(action: onHomeClick) {
                Image(systemName: "arrow.backward")
                    .font(.system(size: 20))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            Text("精选")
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
                    .font(.system(size: 18))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - 标签栏（照 LearnView：选中态文字变色 + 2pt 下划线）

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(RecommendStore.tabs.indices, id: \.self) { i in
                Button {
                    store.selectTab(i)
                } label: {
                    VStack(spacing: 6) {
                        Text(RecommendStore.tabs[i])
                            .font(.display(15))
                            .foregroundColor(store.selectedTab == i ? RECOMMEND_ACCENT : SUBTITLE)
                        Rectangle()
                            .fill(store.selectedTab == i ? RECOMMEND_ACCENT : Color.clear)
                            .frame(height: 2)
                    }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .background(BG)
    }

    // MARK: - 内容

    private var currentItems: [RecommendItem] {
        switch store.selectedTab {
        case 0: return store.movieItems
        case 1: return store.varietyItems
        default: return store.tvItems
        }
    }

    private var currentLoading: Bool {
        switch store.selectedTab {
        case 0: return store.movieLoading
        case 1: return store.varietyLoading
        default: return store.tvLoading
        }
    }

    private var currentError: String? {
        switch store.selectedTab {
        case 0: return store.movieError
        case 1: return store.varietyError
        default: return store.tvError
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        let items = currentItems
        let loading = currentLoading
        let error = currentError
        if loading && items.isEmpty {
            VStack(spacing: 12) {
                ProgressView()
                    .tint(RECOMMEND_ACCENT)
                Text("加载中…")
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = error, items.isEmpty {
            // 没数据又加载失败：错误文案 + 点一下重试（按钮和整块都能点）。
            VStack(spacing: 12) {
                Text(error)
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
                    .multilineTextAlignment(.center)
                Button("点一下重试") { store.refresh() }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(RECOMMEND_ACCENT)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 24)
            .contentShape(Rectangle())
            .onTapGesture { store.refresh() }
        } else if items.isEmpty {
            Text("今天还没有推荐，点一下刷新试试")
                .font(.system(size: 14))
                .foregroundColor(SUBTITLE)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { store.refresh() }
        } else {
            ScrollView {
                // 2026-11-23 清理：VStack 改 LazyVStack——每 tab 20 条，
                // 每条带完整剧情简介（长文本），切 tab 时 20 行全量建出
                // 并排版长文本会掉帧；只建可见行。
                LazyVStack(spacing: 0) {
                    // 有缓存时刷新失败，只在顶部提示一行，不挡列表。
                    if let error = error {
                        Text(error)
                            .font(.system(size: 12))
                            .foregroundColor(.orange)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                        RecommendRow(rank: idx + 1, item: item) {
                            tapItem(item)
                        }
                        Divider().background(BORDER)
                    }
                }
                .padding(.bottom, 16)
            }
        }
    }

    private func tapItem(_ item: RecommendItem) {
        if !item.url.isEmpty, let url = URL(string: item.url) {
            safariItem = SafariItem(url: url)
        }
    }
}

// MARK: - 列表行

private struct RecommendRow: View {
    let rank: Int
    let item: RecommendItem
    let onTap: () -> Void

    /// 影视海报是竖图。
    private var coverSize: (CGFloat, CGFloat) {
        (56, 78)
    }

    var body: some View {
        Button(action: onTap) {
            // 2026-11-23（用户定）：影视按豆瓣版式——评分下面三行信息
            // （上架·地区·类型 / 主演 / 导演），剧情简介放封面图下面
            // 全宽写。没取到详情时先按旧版式显示，取到了再切过来。
            if hasStructuredDetail {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(rank)")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(rank <= 3 ? RECOMMEND_ACCENT : SUBTITLE)
                            .frame(width: 20, alignment: .center)
                            .padding(.top, 2)
                        coverView
                        VStack(alignment: .leading, spacing: 4) {
                            if rank == 1 {
                                Text("今日主推")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(RECOMMEND_ACCENT)
                                    .cornerRadius(4)
                            }
                            Text(item.title)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(TEXT)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text(subtitleLine)
                                .font(.system(size: 12))
                                .foregroundColor(SUBTITLE)
                                .lineLimit(1)
                            if let line = item.releaseLine, !line.isEmpty {
                                Text(line)
                                    .font(.system(size: 12))
                                    .foregroundColor(SUBTITLE)
                                    .lineLimit(1)
                            }
                            if let line = item.castLine, !line.isEmpty {
                                Text(line)
                                    .font(.system(size: 12))
                                    .foregroundColor(SUBTITLE)
                                    .lineLimit(1)
                            }
                            if let line = item.directorLine, !line.isEmpty {
                                Text(line)
                                    .font(.system(size: 12))
                                    .foregroundColor(SUBTITLE)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                    }
                    // 剧情简介：从封面图下面开始写（左对齐封面左缘，
                    // 排名 20pt + 间距 10pt = 缩进 30pt）。
                    if let plot = item.plot, !plot.isEmpty {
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
                HStack(alignment: .top, spacing: 10) {
                    Text("\(rank)")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(rank <= 3 ? RECOMMEND_ACCENT : SUBTITLE)
                        .frame(width: 20, alignment: .center)
                        .padding(.top, 2)
                    coverView
                    VStack(alignment: .leading, spacing: 4) {
                        if rank == 1 {
                            Text("今日主推")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(RECOMMEND_ACCENT)
                                .cornerRadius(4)
                        }
                        Text(item.title)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(TEXT)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(subtitleLine)
                            .font(.system(size: 12))
                            .foregroundColor(SUBTITLE)
                            .lineLimit(1)
                        // 简介（2026-11-23）：走旧版式的行（没取到详情的
                        // 综艺/电视剧）在这里显示简介全文；爱奇艺是真实内容简介，
                        // 豆瓣是短评名句 + 导演/主演/年份，B 站 PGC 是剧情简介；
                        // 没取到就不占行。
                        // 2026-11-23（用户定）：简介文字全部显示，不截断，
                        // 一页条数少了可以接受，不能没质量。
                        if let synopsis = item.synopsis, !synopsis.isEmpty {
                            Text(synopsis)
                                .font(.system(size: 12))
                                .foregroundColor(SUBTITLE)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
    }

    /// 影视有结构化详情（四行里任意一行有值）才走豆瓣版式；
    /// 详情还在后台取时先按旧版式显示，取到了再切过来。
    private var hasStructuredDetail: Bool {
        item.plot != nil || item.releaseLine != nil || item.castLine != nil || item.directorLine != nil
    }

    private var subtitleLine: String {
        if let heat = item.heat, !heat.isEmpty {
            return item.subtitle + " · " + heat
        }
        return item.subtitle
    }

    @ViewBuilder
    private var coverView: some View {
        let (w, h) = coverSize
        // 2026-11-23（电影封面慢）：豆瓣图床不带 Referer 回 418，
        // AsyncImage 不发 Referer；改走带 Referer + 磁盘缓存的加载器，
        // 第二次打开直接读缓存。
        if let urlString = item.coverURL, !urlString.isEmpty {
            CachedCoverImage(urlString: urlString, width: w, height: h)
        } else {
            Rectangle()
                .fill(SURFACE)
                .frame(width: w, height: h)
                .cornerRadius(8)
        }
    }
}

// MARK: - App 内浏览器

/// App 内浏览器：SFSafariViewController 的 SwiftUI 封装。
private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

/// sheet(item:) 用的可识别包装。
private struct SafariItem: Identifiable {
    let id = UUID()
    let url: URL
}
