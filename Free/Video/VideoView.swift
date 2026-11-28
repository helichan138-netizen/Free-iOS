// VideoView.swift —— 影视分区原生界面（不走 WebView）。
// 顶栏照 FoodView：返回箭头 + 标题“影视” + 刷新键 + 主页键；
// 源切换横向 chip + 搜索框；首页影片网格（LazyVGrid 三列，海报 2:3）；
// 点影片进详情（海报 + 简介 + 选集）；点选集调 onPlay(playURL, "片名 第 N 集")，
// 由父代理接原生播放器或 WebView 兜底——本文件不建 WebView、不碰 NativePlayerView。
// 加载中显示骨架 + 转圈，失败显示错误 + 重试 +“在 Safari 中打开”。
import SwiftUI

private let VIDEO_ACCENT = SECTION_COLORS[0]

struct VideoView: View {
    @ObservedObject var store: VideoStore
    let onHomeClick: () -> Void
    let onPlay: (String, String) -> Void
    /// 解析失败时“用网页版打开”走 App 内 WebView（父代理接线，不传则只显示 Safari）。
    let onOpenWeb: ((String) -> Void)?

    init(store: VideoStore, onHomeClick: @escaping () -> Void, onPlay: @escaping (String, String) -> Void, onOpenWeb: ((String) -> Void)? = nil) {
        self.store = store
        self.onHomeClick = onHomeClick
        self.onPlay = onPlay
        self.onOpenWeb = onOpenWeb
    }

    private let gridColumns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: 12),
        count: 3
    )
    private let episodeColumns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: 10),
        count: 4
    )

    /// 是否在详情态（详情已出 / 加载中 / 加载失败都算详情态）。
    private var isDetail: Bool {
        store.detail != nil || store.detailLoading || store.detailError != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if isDetail {
                detailContent
            } else {
                sourceBar
                searchBar
                browseContent
            }
        }
        .background(BG)
        .onAppear { store.ensureReady() }
    }

    // MARK: 顶栏（详情态返回键关详情，否则回主页；刷新键刷新当前页）

    private var topBar: some View {
        HStack {
            Button(action: {
                if isDetail {
                    store.closeDetail()
                } else {
                    onHomeClick()
                }
            }) {
                Image(systemName: "arrow.backward")
                    .font(.system(size: 20))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            Text(isDetail ? (store.detail?.title ?? "详情") : "影视")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(TEXT)
                .lineLimit(1)
            Spacer()
            Button(action: {
                if isDetail {
                    store.reopenDetail()
                } else {
                    store.refreshCurrent()
                }
            }) {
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

    // MARK: 源切换（横向 chip，选中态影视青底黑字）

    private var sourceBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(VideoStore.sources.indices, id: \.self) { i in
                    let source = VideoStore.sources[i]
                    let selected = (i == store.selectedSourceIndex)
                    Button(action: {
                        if i == 0 {
                            // MoonTV 只能走网页版自动登录：原生拉不到（要登录），
                            // 点芯片直接进网页版，不闪“要先登录”错误页。
                            if let onOpenWeb = onOpenWeb {
                                onOpenWeb(store.selectMoonTV())
                            }
                        } else {
                            store.selectSource(i)
                        }
                    }) {
                        Text(source.name)
                            .font(.system(size: 14, weight: selected ? .bold : .regular))
                            .foregroundColor(selected ? .black : TEXT)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(selected ? VIDEO_ACCENT : CARD_BG)
                            .cornerRadius(16)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 10)
    }

    // MARK: 搜索框（回车或点“搜索”即搜；搜索态显示“取消”回首页）

    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15))
                    .foregroundColor(SUBTITLE)
                TextField("搜片名", text: $store.searchQuery)
                    .foregroundColor(TEXT)
                    .onSubmit {
                        hideKeyboard()
                        store.search()
                    }
                if !store.searchQuery.isEmpty {
                    Button(action: { store.clearSearch() }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundColor(SUBTITLE)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(CARD_BG)
            .cornerRadius(10)
            if store.searchActive {
                Button(action: { store.clearSearch() }) {
                    Text("取消")
                        .font(.system(size: 14))
                        .foregroundColor(SUBTITLE)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.plain)
            } else {
                Button(action: {
                    hideKeyboard()
                    store.search()
                }) {
                    Text("搜索")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(VIDEO_ACCENT)
                        .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }

    // MARK: 浏览区（首页 / 搜索结果共用：骨架 / 错误 / 空 / 网格）

    private var browseContent: some View {
        Group {
            if store.displayedLoading && store.displayedItems.isEmpty {
                skeletonView
            } else if let error = store.displayedError, store.displayedItems.isEmpty {
                errorView(
                    message: error,
                    retry: { store.refreshCurrent() },
                    safariURL: store.displayedSafariURL
                )
            } else if store.displayedItems.isEmpty {
                emptyView
            } else {
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: 16) {
                        ForEach(store.displayedItems) { item in
                            VideoCard(item: item) {
                                store.openDetail(item)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }

    // MARK: 详情（海报 + 简介 + 选集）

    private var detailContent: some View {
        Group {
            if store.detailLoading {
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(VIDEO_ACCENT)
                    Text("加载详情…")
                        .font(.system(size: 14))
                        .foregroundColor(SUBTITLE)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = store.detailError {
                errorView(
                    message: error,
                    retry: { store.reopenDetail() },
                    safariURL: store.detailItem?.detailURL
                )
            } else if let detail = store.detail {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .top, spacing: 14) {
                            PosterImage(urlString: detail.posterURL)
                                .frame(width: 120, height: 180)
                            VStack(alignment: .leading, spacing: 8) {
                                Text(detail.title)
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundColor(TEXT)
                                if let note = store.detailItem?.note, !note.isEmpty {
                                    Text(note)
                                        .font(.system(size: 13))
                                        .foregroundColor(VIDEO_ACCENT)
                                }
                                Text("来源：" + VideoStore.sourceName(for: detail.detailURL))
                                    .font(.system(size: 12))
                                    .foregroundColor(SUBTITLE)
                            }
                            .padding(.top, 4)
                        }
                        if !detail.synopsis.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("简介")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(TEXT)
                                Text(detail.synopsis)
                                    .font(.system(size: 14))
                                    .foregroundColor(TEXT.opacity(0.85))
                                    .lineSpacing(4)
                            }
                        }
                        if !detail.episodes.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("选集（\(detail.episodes.count)）")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(TEXT)
                                LazyVGrid(columns: episodeColumns, spacing: 10) {
                                    ForEach(detail.episodes) { episode in
                                        Button(action: {
                                            onPlay(episode.playURL, "\(detail.title) \(episode.name)")
                                        }) {
                                            Text(episode.name)
                                                .font(.system(size: 13))
                                                .foregroundColor(TEXT)
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 10)
                                                .background(CARD_BG)
                                                .cornerRadius(8)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 8)
                                                        .stroke(BORDER, lineWidth: 1)
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("这个详情页没有解析到选集，可以在 Safari 里打开原网页点选集。")
                                    .font(.system(size: 14))
                                    .foregroundColor(SUBTITLE)
                                if let url = URL(string: detail.detailURL) {
                                    Link("在 Safari 中打开", destination: url)
                                        .font(.system(size: 14))
                                        .foregroundColor(VIDEO_ACCENT)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                }
            }
        }
    }

    // MARK: 骨架 / 空态 / 错误

    private var skeletonView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .tint(VIDEO_ACCENT)
            ScrollView {
                LazyVGrid(columns: gridColumns, spacing: 16) {
                    ForEach(0..<6, id: \.self) { _ in
                        CARD_BG
                            .aspectRatio(2.0 / 3.0, contentMode: .fit)
                            .cornerRadius(8)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.top, 24)
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "film")
                .font(.system(size: 28))
                .foregroundColor(SUBTITLE)
            Text("这里什么都没有")
                .font(.system(size: 14))
                .foregroundColor(SUBTITLE)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorView(message: String, retry: @escaping () -> Void, safariURL: String?) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 28))
                .foregroundColor(SUBTITLE)
            Text(message)
                .font(.system(size: 14))
                .foregroundColor(SUBTITLE)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button(action: retry) {
                Text("重试")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 10)
                    .background(VIDEO_ACCENT)
                    .cornerRadius(10)
            }
            .buttonStyle(.plain)
            if let raw = safariURL, let url = URL(string: raw) {
                Link("在 Safari 中打开", destination: url)
                    .font(.system(size: 14))
                    .foregroundColor(VIDEO_ACCENT)
            }
            if let onOpenWeb = onOpenWeb, let raw = safariURL {
                Button(action: { onOpenWeb(raw) }) {
                    Text("用网页版打开")
                        .font(.system(size: 14))
                        .foregroundColor(VIDEO_ACCENT)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 小组件

/// 影片卡片：海报（2:3）+ 片名（两行）+ 更新文案。
private struct VideoCard: View {
    let item: VideoItem
    let onTap: () -> Void

    var body: some View {
        Button(action: { if EdgeSwipeTapGuard.suppressed { return }; onTap() }) {
            VStack(alignment: .leading, spacing: 6) {
                PosterImage(urlString: item.posterURL)
                    .frame(maxWidth: .infinity)
                Text(item.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(TEXT)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let note = item.note, !note.isEmpty {
                    Text(note)
                        .font(.system(size: 11))
                        .foregroundColor(SUBTITLE)
                        .lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// 海报：AsyncImage 成功显示图片（fill 裁成 2:3），失败或无地址显示胶片占位。
private struct PosterImage: View {
    let urlString: String?

    var body: some View {
        Group {
            if let raw = urlString, let url = URL(string: raw) {
                AsyncImage(url: url) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    placeholderView
                }
            } else {
                placeholderView
            }
        }
        .aspectRatio(2.0 / 3.0, contentMode: .fit)
        .clipped()
        .cornerRadius(8)
    }

    private var placeholderView: some View {
        CARD_BG.overlay(
            Image(systemName: "film")
                .font(.system(size: 22))
                .foregroundColor(SUBTITLE)
        )
    }
}
