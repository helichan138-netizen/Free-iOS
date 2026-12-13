// FoodView.swift —— 美食分区（暮光工具箱菜谱功能完整移植）。
// 原「推荐 / 学做菜 / HowToCook / 城市招牌菜」全部移除。
// 现在就是菜谱：收藏、收藏榜、日榜、周榜、月榜、搜索、详情、食材、步骤图、小贴士。
import SwiftUI

private let FOOD_ACCENT = SECTION_COLORS[4]

struct FoodView: View {
    @ObservedObject var store: FoodStore
    let onHomeClick: () -> Void

    @State private var showingSearch = false

    init(store: FoodStore, onHomeClick: @escaping () -> Void) {
        self.store = store
        self.onHomeClick = onHomeClick
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            tabBar
            content
            Spacer()
        }
        .background(BG)
        .onAppear { store.ensureReady() }
        .sheet(isPresented: $showingSearch) {
            CookbookSearchView(store: store)
        }
        .sheet(item: $store.selectedDetailItem) { item in
            CookbookDetailView(store: store, item: item)
        }
    }

    private var topBar: some View {
        HStack {
            Button(action: onHomeClick) {
                Image(systemName: "arrow.backward")
                    .font(.system(size: 20))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            Text("菜谱")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(TEXT)
            Spacer()
            Button(action: { showingSearch = true }) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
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

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(0..<FoodStore.rankTabs.count, id: \.self) { tab in
                    Button {
                        store.selectTab(tab)
                    } label: {
                        VStack(spacing: 6) {
                            Text(FoodStore.rankTabs[tab].label)
                                .font(.display(15))
                                .foregroundColor(store.selectedTab == tab ? FOOD_ACCENT : SUBTITLE)
                            Rectangle()
                                .fill(store.selectedTab == tab ? FOOD_ACCENT : Color.clear)
                                .frame(height: 2)
                        }
                    }
                    .frame(width: 86)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .background(BG)
    }

    @ViewBuilder
    private var content: some View {
        if let note = store.rankCacheNote, !note.isEmpty, !store.rankItems.isEmpty {
            Text(note)
                .font(.system(size: 12))
                .foregroundColor(.orange)
                .padding(.horizontal, 16)
                .padding(.top, 6)
        }

        if store.selectedTab == 0 {
            if store.favoriteItems.isEmpty {
                emptyState("还没有收藏", "在菜谱详情里点收藏，之后会显示在这里")
            } else {
                cookbookList(items: store.favoriteItems, showLoadMore: false)
            }
        } else if store.rankLoading && store.rankItems.isEmpty {
            ProgressView("正在加载菜谱…")
                .padding(.top, 40)
        } else if let err = store.rankError, store.rankItems.isEmpty {
            errorState(err)
        } else if store.rankItems.isEmpty {
            emptyState("这里暂时没有菜谱", "换个榜单或下拉刷新")
        } else {
            cookbookList(items: store.rankItems, showLoadMore: true)
        }
    }

    private func cookbookList(items: [CookbookItem], showLoadMore: Bool) -> some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(items) { item in
                    cookbookRow(item)
                }
                if showLoadMore && store.rankHasMore {
                    Button {
                        store.loadMoreRank()
                    } label: {
                        if store.rankLoadingMore {
                            ProgressView()
                        } else {
                            Text("加载更多")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(FOOD_ACCENT)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private func cookbookRow(_ item: CookbookItem) -> some View {
        Button { store.openDetail(item) } label: {
            HStack(spacing: 12) {
                CookbookThumb(url: FoodStore.imageURL(item.cover))
                    .frame(width: 88, height: 66)
                    .background(SURFACE)
                    .cornerRadius(10)

                VStack(alignment: .leading, spacing: 5) {
                    Text(item.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(TEXT)
                        .lineLimit(2)
                    Text(item.desc.isEmpty ? "点击查看做法" : item.desc)
                        .font(.system(size: 12))
                        .foregroundColor(SUBTITLE)
                        .lineLimit(2)
                    HStack(spacing: 8) {
                        if !item.views.isEmpty {
                            HStack(spacing: 3) {
                                Image(systemName: "eye")
                                Text(item.views)
                            }
                            .font(.system(size: 11))
                            .foregroundColor(SUBTITLE)
                        }
                        if store.isFavorite(item.id) {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 11))
                                .foregroundColor(FOOD_ACCENT)
                        }
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(SUBTITLE)
            }
            .padding(10)
            .background(CARD_BG)
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }

    private func emptyState(_ title: String, _ hint: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "book.closed")
                .font(.system(size: 36))
                .foregroundColor(SUBTITLE)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(TEXT)
            Text(hint)
                .font(.system(size: 12))
                .foregroundColor(SUBTITLE)
        }
        .padding(.top, 60)
    }

    private func errorState(_ message: String) -> some View {
        VStack(spacing: 12) {
            Text(message)
                .font(.system(size: 14))
                .foregroundColor(SUBTITLE)
                .multilineTextAlignment(.center)
            Button("点一下重试") { store.refresh() }
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(FOOD_ACCENT)
        }
        .padding(.top, 50)
        .padding(.horizontal, 30)
    }
}

// MARK: - Search

private struct CookbookSearchView: View {
    @ObservedObject var store: FoodStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("搜菜名，如 西红柿", text: $store.searchText)
                    .font(.system(size: 15))
                    .foregroundColor(TEXT)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .submitLabel(.search)
                    .onSubmit { store.submitSearch() }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(SURFACE)
                    .cornerRadius(10)

                Button("搜索") { store.submitSearch() }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(FOOD_ACCENT)

                Button("关闭") { dismiss() }
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(BG)

            if store.searchLoading && store.searchItems.isEmpty {
                ProgressView("正在搜索…").padding(.top, 40)
                Spacer()
            } else if let err = store.searchError {
                VStack(spacing: 12) {
                    Text(err)
                        .font(.system(size: 14))
                        .foregroundColor(SUBTITLE)
                    Button("重试") { store.submitSearch() }
                        .foregroundColor(FOOD_ACCENT)
                }
                .padding(.top, 40)
                Spacer()
            } else if store.searchItems.isEmpty {
                Text(store.hasSearched ? "没找到相关菜谱" : "输入菜名搜索")
                    .font(.system(size: 13))
                    .foregroundColor(SUBTITLE)
                    .padding(.top, 60)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(store.searchItems) { item in
                            Button { store.openDetail(item) } label: {
                                HStack(spacing: 12) {
                                    CookbookThumb(url: FoodStore.imageURL(item.cover))
                                        .frame(width: 76, height: 58)
                                        .background(SURFACE)
                                        .cornerRadius(9)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.title)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundColor(TEXT)
                                            .lineLimit(1)
                                        Text(item.desc.isEmpty ? "点击查看做法" : item.desc)
                                            .font(.system(size: 12))
                                            .foregroundColor(SUBTITLE)
                                            .lineLimit(2)
                                    }
                                    Spacer()
                                }
                                .padding(10)
                                .background(CARD_BG)
                                .cornerRadius(12)
                            }
                            .buttonStyle(.plain)
                        }
                        if store.searchHasMore {
                            Button {
                                store.loadMoreSearch()
                            } label: {
                                if store.searchLoadingMore {
                                    ProgressView()
                                } else {
                                    Text("加载更多")
                                        .foregroundColor(FOOD_ACCENT)
                                }
                            }
                            .padding(.vertical, 10)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
        }
        .background(BG)
    }
}

// MARK: - Detail

private struct CookbookDetailView: View {
    @ObservedObject var store: FoodStore
    let item: CookbookItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(store.selectedDetail?.title ?? item.title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(TEXT)
                    .lineLimit(1)
                Spacer()
                Button {
                    store.toggleFavorite(item)
                } label: {
                    Image(systemName: store.isFavorite(item.id) ? "heart.fill" : "heart")
                        .font(.system(size: 18))
                        .foregroundColor(store.isFavorite(item.id) ? FOOD_ACCENT : SUBTITLE)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(TEXT)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(BG)

            if store.detailLoading {
                ProgressView("正在加载菜谱…").padding(.top, 40)
                Spacer()
            } else if let err = store.detailError {
                VStack(spacing: 12) {
                    Text(err)
                        .font(.system(size: 14))
                        .foregroundColor(SUBTITLE)
                    Button("重试") { store.openDetail(item) }
                        .foregroundColor(FOOD_ACCENT)
                }
                .padding(.top, 50)
                Spacer()
            } else if let d = store.selectedDetail {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if !d.cover.isEmpty {
                            CookbookThumb(url: FoodStore.imageURL(d.cover))
                                .frame(maxWidth: .infinity)
                                .frame(height: 180)
                                .cornerRadius(14)
                        }
                        if !d.desc.isEmpty {
                            Text(d.desc)
                                .font(.system(size: 13))
                                .foregroundColor(SUBTITLE)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        section(title: "食材", items: d.ingredients, bullet: "•")

                        if !d.steps.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("做法")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(TEXT)
                                ForEach(Array(d.steps.enumerated()), id: \.offset) { idx, step in
                                    VStack(alignment: .leading, spacing: 6) {
                                        if !step.text.isEmpty {
                                            HStack(alignment: .top, spacing: 8) {
                                                Text("\(idx + 1).")
                                                    .foregroundColor(FOOD_ACCENT)
                                                Text(step.text)
                                                    .foregroundColor(TEXT)
                                            }
                                            .font(.system(size: 14))
                                        }
                                        if !step.images.isEmpty {
                                           ScrollView(.horizontal, showsIndicators: false) {
                                                HStack(spacing: 8) {
                                                    ForEach(step.images, id: \.self) { url in
                                                        CookbookThumb(url: FoodStore.imageURL(url))
                                                            .frame(width: 120, height: 90)
                                                            .background(SURFACE)
                                                            .cornerRadius(8)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        section(title: "小贴士", items: d.tips, bullet: "✦")

                        if d.isEmpty {
                            Text("这道菜的菜谱暂时解析不出来，可能是源站格式变了")
                                .font(.system(size: 14))
                                .foregroundColor(SUBTITLE)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            } else {
                Text("暂无菜谱内容")
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
                    .padding(.top, 50)
                Spacer()
            }
        }
        .background(BG)
        .onAppear { store.openDetail(item) }
        .onDisappear { store.closeDetail() }
    }

    private func section(title: String, items: [String], bullet: String) -> some View {
        Group {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(TEXT)
                    ForEach(items, id: \.self) { text in
                        HStack(alignment: .top, spacing: 8) {
                            Text(bullet)
                                .foregroundColor(FOOD_ACCENT)
                            Text(text)
                                .foregroundColor(TEXT)
                        }
                        .font(.system(size: 14))
                    }
                }
            }
        }
    }
}

// MARK: - Thumbnail with in-memory + disk cache

private struct CookbookThumb: View {
    let url: URL?
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    SURFACE
                    Image(systemName: "fork.knife")
                        .foregroundColor(SUBTITLE)
                }
            }
        }
        .clipped()
        .onAppear { load() }
    }

    private func load() {
        guard let url = url, image == nil else { return }
        let key = url.absoluteString
        if let cached = CookbookImageCache.shared.image(for: key) {
            image = cached
            return
        }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data = data, let img = UIImage(data: data) else { return }
            CookbookImageCache.shared.store(img, key: key)
            DispatchQueue.main.async { image = img }
        }.resume()
    }
}

private final class CookbookImageCache {
    static let shared = CookbookImageCache()
    private let lock = NSLock()
    private var images: [String: UIImage] = [:]
    func image(for key: String) -> UIImage? {
        lock.lock(); defer { lock.unlock() }
        return images[key]
    }
    func store(_ image: UIImage, key: String) {
        lock.lock(); defer { lock.unlock() }
        images[key] = image
    }
}
