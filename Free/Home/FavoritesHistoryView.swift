// FavoritesHistoryView.swift —— 收藏页 / 历史页（HomeUi.kt 的
// FavoritesScreen / HistoryScreen）
import SwiftUI

/// 收藏页：点一行打开该源，点 ★ 取消收藏。大标题带数量水印。
struct FavoritesScreen: View {
    @ObservedObject var store: AppStore

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                HomeSectionHeader(
                    mark: "◆", markColor: CYAN, title: "收藏", hint: "点一行直接打开",
                    watermark: "\(store.favorites.count)"
                )
                // 收藏最多 50 条：LazyVStack 只建可见行，VStack 会一次全建出来。
                LazyVStack(spacing: 0) {
                    if store.favorites.isEmpty {
                        Text("还没有收藏，进分区后在源下拉里点 ★ 收藏")
                            .font(.system(size: 14))
                            .foregroundColor(SUBTITLE)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                    } else {
                        ForEach(store.favorites.indices, id: \.self) { index in
                            let item = store.favorites[index]
                            VStack(spacing: 0) {
                                HStack(spacing: 0) {
                                    Button(action: {
                                        store.enterSection(item.section, urlOverride: item.url)
                                    }) {
                                        HStack(spacing: 0) {
                                            Circle()
                                                .fill(SECTION_COLORS[safe: item.section] ?? SECTION_COLORS[0])
                                                .frame(width: 8, height: 8)
                                            Text(verbatim: item.name)
                                                .font(.system(size: 15))
                                                .foregroundColor(TEXT)
                                                .padding(.leading, 10)
                                            Text(SECTION_LABELS[safe: item.section] ?? SECTION_LABELS[0])
                                                .font(.system(size: 14))
                                                .foregroundColor(SUBTITLE)
                                                .lineLimit(1)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .padding(.leading, 10)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    Button(action: {
                                        store.toggleFavorite(section: item.section, name: item.name, url: item.url)
                                    }) {
                                        Text("★")
                                            .font(.system(size: 16))
                                            .foregroundColor(CYAN)
                                            .padding(.leading, 8)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                                if index < store.favorites.count - 1 {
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
}

/// 历史页：最近打开的源（最多 20 条），点一行打开；右上角「清空」。
/// 大标题带数量水印；空状态是带边框的提示框。
struct HistoryScreen: View {
    @ObservedObject var store: AppStore

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                HomeSectionHeader(
                    mark: "◆", markColor: PINK, title: "历史", hint: "点一行直接打开",
                    watermark: "\(store.recent.count)"
                )
                if !store.recent.isEmpty {
                    HStack {
                        Spacer()
                        Button(action: { store.clearHistory() }) {
                            Text("清空")
                                .font(.system(size: 14))
                                .foregroundColor(PINK)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                }
                // 历史最多 20 条：同上，LazyVStack 只建可见行。
                LazyVStack(spacing: 0) {
                    if store.recent.isEmpty {
                        // 空状态提示框（带边框 + ○ 标记）。
                        VStack(alignment: .leading, spacing: 0) {
                            Text("○ 还没有历史记录")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(TEXT)
                            Text("进一个分区后会出现在这里，最多保留 20 条")
                                .font(.system(size: 13))
                                .foregroundColor(SUBTITLE)
                                .padding(.top, 6)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(BORDER, lineWidth: 1))
                        .padding(16)
                    } else {
                        ForEach(store.recent.indices, id: \.self) { index in
                            let item = store.recent[index]
                            VStack(spacing: 0) {
                                HomeListRow(
                                    dotColor: SECTION_COLORS[safe: item.section] ?? SECTION_COLORS[0],
                                    title: item.name,
                                    subtitle: relativeTime(item.timeMillis),
                                    onClick: { store.enterSection(item.section, urlOverride: item.url) }
                                )
                                if index < store.recent.count - 1 {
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
}

/// 收藏 + 历史合并页：底部导航只剩一个收藏入口时用，分段切换收藏/历史。
/// initialTab：0 = 默认选中收藏（从收藏入口进），1 = 默认选中历史
///（从历史入口进）；contentView 在 view 后挂 .id(store.mode.rawValue)，
/// 从底部栏切过来时整个 view 重建，selectedTab 跟着入口走。
/// 下方直接复用 FavoritesScreen / HistoryScreen，不重写列表逻辑。
struct FavoritesHistoryMergedView: View {
    let store: AppStore
    let initialTab: Int
    @State private var selectedTab: Int

    init(store: AppStore, initialTab: Int) {
        self.store = store
        self.initialTab = initialTab
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: 0) {
            // 分段切换：收藏 | 历史，选中态用 CYAN 文字 + 下划线高亮。
            HStack(spacing: 0) {
                mergedTabButton(title: "收藏", index: 0)
                mergedTabButton(title: "历史", index: 1)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            if selectedTab == 0 {
                FavoritesScreen(store: store)
            } else {
                HistoryScreen(store: store)
            }
        }
    }

    private func mergedTabButton(title: String, index: Int) -> some View {
        let selected = selectedTab == index
        return Button(action: { selectedTab = index }) {
            VStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 16, weight: selected ? .bold : .regular))
                    .foregroundColor(selected ? CYAN : SUBTITLE)
                Rectangle()
                    .fill(selected ? CYAN : Color.clear)
                    .frame(height: 2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}
