// GameView.swift —— 游戏分区原生界面（原生列表 + 搜索，游戏本身走全屏 WebView）。
// 顶栏照 NewsView：返回箭头 40x40 + 标题“游戏”，右上角刷新和房子键，
// 房子键调 onHomeClick 回主页；选中态用游戏蓝 SECTION_COLORS[3]。
// 源切换是横向滚动 chip（5 个源）；搜索框即时过滤已加载列表。
// 游戏网格：LazyVGrid 自适应列，图标 AsyncImage 4:3 + 游戏名最多两行；
// 点游戏调 onPlayGame(url, title)，由父代理接全屏 WebView，本文件不建 WebView。
// 加载中：转圈 + 骨架格；失败：错误文案 + 重试 +“在 Safari 中打开”；
// 搜不到：提示没找到相关游戏。
import SwiftUI

private let GAME_ACCENT = SECTION_COLORS[3]

struct GameView: View {
    @ObservedObject var store: GameStore
    let onHomeClick: () -> Void
    let onPlayGame: (String, String) -> Void
    /// 解析失败时“用网页版打开”走 App 内 WebView（父代理接线，不传则只显示 Safari）。
    let onOpenWeb: ((String) -> Void)?

    init(store: GameStore, onHomeClick: @escaping () -> Void, onPlayGame: @escaping (String, String) -> Void, onOpenWeb: ((String) -> Void)? = nil) {
        self.store = store
        self.onHomeClick = onHomeClick
        self.onPlayGame = onPlayGame
        self.onOpenWeb = onOpenWeb
    }

    private let gridColumns = [
        GridItem(.adaptive(minimum: 100), spacing: 12),
    ]

    var body: some View {
        VStack(spacing: 0) {
            topBar
            sourceChips
            searchField
            content
            Spacer()
        }
        .background(BG)
        .onAppear { store.ensureReady() }
    }

    // MARK: 顶栏（返回键 + 标题“游戏” + 刷新键 + 主页键）
    private var topBar: some View {
        HStack {
            Button(action: onHomeClick) {
                Image(systemName: "arrow.backward")
                    .font(.system(size: 20))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            Text("游戏")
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

    // MARK: 源切换（横向滚动 chip，照 FoodView：选中态蓝底白字）
    private var sourceChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(0..<GameStore.sources.count, id: \.self) { index in
                    Button(GameStore.sources[index].name) {
                        store.selectSource(index)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(store.selectedSource == index ? .white : TEXT)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(store.selectedSource == index ? GAME_ACCENT : SURFACE)
                    .cornerRadius(12)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    // MARK: 搜索框（即时过滤已加载列表，清空按钮只在有字时出现）
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15))
                .foregroundColor(SUBTITLE)
            TextField("搜游戏名", text: $store.query)
                .font(.system(size: 15))
                .foregroundColor(TEXT)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            if !store.query.isEmpty {
                Button {
                    store.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundColor(SUBTITLE)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(SURFACE)
        .cornerRadius(12)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    // MARK: 内容区（骨架 / 失败 / 空结果 / 游戏网格）
    @ViewBuilder
    private var content: some View {
        if store.loading && store.games.isEmpty {
            skeletonView
        } else if let err = store.error, store.games.isEmpty {
            VStack(spacing: 14) {
                Text(err)
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
                    .multilineTextAlignment(.center)
                Button("点一下重试") { store.refresh() }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(GAME_ACCENT)
                if let url = URL(string: store.currentSourceURL) {
                    Link("在 Safari 中打开", destination: url)
                        .font(.system(size: 14))
                        .foregroundColor(GAME_ACCENT)
                }
                if let onOpenWeb = onOpenWeb {
                    Button(action: { onOpenWeb(store.currentSourceURL) }) {
                        Text("用网页版打开")
                            .font(.system(size: 14))
                            .foregroundColor(GAME_ACCENT)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 30)
            .padding(.horizontal, 24)
        } else if store.filteredGames.isEmpty {
            Text(store.query.isEmpty ? "这里暂时没有游戏" : "没找到“\(store.query)”相关游戏")
                .font(.system(size: 14))
                .foregroundColor(SUBTITLE)
                .padding(.top, 30)
        } else {
            gameGrid
        }
    }

    // MARK: 骨架（转圈 + 9 个占位格）
    private var skeletonView: some View {
        VStack(spacing: 16) {
            ProgressView {
                Text("正在加载游戏…")
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
            }
            LazyVGrid(columns: gridColumns, spacing: 16) {
                ForEach(0..<9, id: \.self) { _ in
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(SURFACE)
                            .aspectRatio(4.0 / 3.0, contentMode: .fit)
                        RoundedRectangle(cornerRadius: 4)
                            .fill(SURFACE)
                            .frame(height: 12)
                            .padding(.horizontal, 12)
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 20)
    }

    // MARK: 游戏网格（点游戏调 onPlayGame，不自己建 WebView）
    private var gameGrid: some View {
        ScrollView {
            LazyVGrid(columns: gridColumns, spacing: 16) {
                ForEach(store.filteredGames) { game in
                    Button {
                        if EdgeSwipeTapGuard.suppressed { return }
                        onPlayGame(game.url, game.title)
                    } label: {
                        VStack(spacing: 6) {
                            GameIcon(urlString: game.iconURL)
                            Text(game.title)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(TEXT)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .frame(minHeight: 30, alignment: .top)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            Text("共 \(store.filteredGames.count) 款 · 来自\(GameStore.sources[store.selectedSource].name)")
                .font(.system(size: 12))
                .foregroundColor(SUBTITLE)
                .padding(.vertical, 16)
        }
    }
}

// MARK: - 游戏图标

/// 4:3 圆角图标：AsyncImage 成功显示图，失败/无地址显示手柄占位，加载中转圈。
private struct GameIcon: View {
    let urlString: String?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(SURFACE)
            if let urlString = urlString, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure:
                        Image(systemName: "gamecontroller.fill")
                            .font(.system(size: 28))
                            .foregroundColor(SUBTITLE)
                    case .empty:
                        ProgressView()
                    @unknown default:
                        EmptyView()
                    }
                }
            } else {
                Image(systemName: "gamecontroller.fill")
                    .font(.system(size: 28))
                    .foregroundColor(SUBTITLE)
            }
        }
        .aspectRatio(4.0 / 3.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
