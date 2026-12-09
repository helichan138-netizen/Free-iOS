// CinemaHomeView.swift —— 影视首页（对应 CinemaHub 安卓版 HomeScreen.kt）。
// 结构：顶栏（标题 + 当前源 + 刷新 + 设置）→ 分类 chip → 搜索框 → 3 列海报网格。
// 性能要点（照安卓版）：
// - LazyVGrid 只渲染可见格子，滚动不卡；
// - 卡片 id 稳定（sourceID-vodID），翻页插入新数据时只移动不重建；
// - 海报走 CachedCoverImage（磁盘缓存，重复进不重新下载）；
// - 滚到最后一个格子才触发加载更多。

import Foundation
import SwiftUI
import UIKit

struct CinemaHomeView: View {
    @ObservedObject var store: CinemaStore
    let onHomeClick: () -> Void
    let onOpenSettings: () -> Void
    let onPlay: (CinemaPlaybackRequest) -> Void
    private let accent = SECTION_COLORS[0]
    private let gridColumns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: 10),
        count: 3
    )

    @State private var showSourceSheet = false
    @FocusState private var searchFocused: Bool

    private var isDetail: Bool {
        store.detailItem != nil || store.detail != nil || store.detailLoading || store.detailError != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            if isDetail {
                CinemaDetailView(store: store, accent: accent, onPlay: onPlay)
            } else {
                topBar
                categoryBar
                searchBar
                content
            }
        }
        .background(BG)
        .onAppear {
            store.ensureLoaded()
            store.startClassLoad()
        }
        .sheet(isPresented: $showSourceSheet) {
            CinemaSourceSheet(store: store, isPresented: $showSourceSheet)
        }
    }

    // MARK: - 顶栏

    private var topBar: some View {
        HStack(spacing: 10) {
            Button(action: onHomeClick) {
                Image(systemName: "arrow.backward")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundColor(TEXT)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)

            Button(action: { showSourceSheet = true }) {
                HStack(spacing: 5) {
                    Text(store.source.name)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(TEXT)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(SUBTITLE)
                }
            }
            .buttonStyle(.plain)

            Spacer()

            Button(action: { store.refresh() }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(TEXT)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)

            Button(action: onOpenSettings) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(TEXT)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 2)
    }

    // MARK: - 分类 chip
    //
    // macCMS 的一级分类（电影片/连续剧/综艺片/动漫片）是空壳，筛出来 0 条；
    // 真正有数据的是二级分类（动作片/国产剧/韩国剧…），共 30 来个。
    // 所以这里画两行：上行是一级分类做「分组锚点」，下行是该组下的二级分类。

    @ViewBuilder
    private var categoryBar: some View {
        if store.source.kind == .macCMS && !store.classes.isEmpty {
            VStack(spacing: 6) {
                // 第一行：最新 + 一级分类（点一级 = 跳到该组第一个二级分类）
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        categoryChip(title: "最新", selected: store.selectedTypeID == nil) {
                            store.selectType(nil)
                        }
                        ForEach(store.rootClasses) { root in
                            let isInThisGroup = store.selectedTypeGroupID == root.id
                            categoryChip(
                                title: root.name,
                                selected: isInThisGroup,
                                style: isInThisGroup ? .primary : .normal
                            ) {
                                store.selectGroup(root.id)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }

                // 第二行：当前组下的二级分类
                if !store.childClasses.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.childClasses) { child in
                                categoryChip(
                                    title: child.name,
                                    selected: store.selectedTypeID == child.id,
                                    style: .small
                                ) {
                                    store.selectType(child.id)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.vertical, 8)
        }
    }

    private enum ChipStyle {
        case primary
        case normal
        case small
    }

    private func categoryChip(
        title: String,
        selected: Bool,
        style: ChipStyle = .normal,
        action: @escaping () -> Void
    ) -> some View {
        let fontSize: CGFloat = style == .small ? 12 : 13
        let hPad: CGFloat = style == .small ? 10 : 12
        let vPad: CGFloat = style == .small ? 5 : 6
        return Button(action: action) {
            Text(title)
                .font(.system(size: fontSize, weight: selected ? .semibold : .regular))
                .foregroundColor(selected ? .black : SUBTITLE)
                .padding(.horizontal, hPad)
                .padding(.vertical, vPad)
                .background(selected ? accent : CARD_BG)
                .cornerRadius(13)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 搜索框

    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
                TextField("搜索片名、演员、导演", text: $store.searchText)
                    .font(.system(size: 14))
                    .foregroundColor(TEXT)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if !store.searchText.isEmpty {
                    Button(action: { store.exitSearch(); searchFocused = false }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(SUBTITLE)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(CARD_BG)
            .cornerRadius(10)

            if store.searchActive {
                Button(action: { store.exitSearch(); searchFocused = false }) {
                    Text("取消")
                        .font(.system(size: 14))
                        .foregroundColor(SUBTITLE)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    // MARK: - 内容区

    @ViewBuilder
    private var content: some View {
        if store.loading && store.items.isEmpty {
            skeleton
        } else if let error = store.errorText, store.items.isEmpty {
            errorView(message: error)
        } else if store.items.isEmpty {
            emptyView
        } else {
            grid
        }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: gridColumns, spacing: 16) {
                ForEach(store.items) { item in
                    CinemaPosterCard(item: item, accent: accent) {
                        if EdgeSwipeTapGuard.suppressed { return }
                        store.openDetail(item)
                    }
                    .onAppear {
                        store.loadMoreIfNeeded(currentItem: item)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 24)

            if store.loadingMore {
                HStack(spacing: 8) {
                    ProgressView().tint(accent).scaleEffect(0.85)
                    Text("加载更多…")
                        .font(.system(size: 12))
                        .foregroundColor(SUBTITLE)
                }
                .padding(.vertical, 16)
            } else if !store.hasMore && !store.items.isEmpty {
                Text("— 已经到底了 —")
                    .font(.system(size: 12))
                    .foregroundColor(SUBTITLE.opacity(0.6))
                    .padding(.vertical, 16)
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var skeleton: some View {
        ScrollView {
            LazyVGrid(columns: gridColumns, spacing: 16) {
                ForEach(0..<9, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(CARD_BG)
                            .aspectRatio(2.0 / 3.0, contentMode: .fit)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(CARD_BG)
                            .frame(height: 12)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(CARD_BG.opacity(0.6))
                            .frame(height: 10)
                            .padding(.trailing, 20)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
        }
        .allowsHitTesting(false)
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "film.stack")
                .font(.system(size: 30))
                .foregroundColor(SUBTITLE.opacity(0.7))
            Text("这个源暂时没有内容")
                .font(.system(size: 14))
                .foregroundColor(SUBTITLE)
            Button(action: { store.refresh() }) {
                Text("重试")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 9)
                    .background(accent)
                    .cornerRadius(9)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorView(message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 28))
                .foregroundColor(SUBTITLE.opacity(0.8))
            Text(message)
                .font(.system(size: 14))
                .foregroundColor(SUBTITLE)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
            HStack(spacing: 10) {
                Button(action: { store.refresh() }) {
                    Text("重试")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 9)
                        .background(accent)
                        .cornerRadius(9)
                }
                .buttonStyle(.plain)

                Button(action: { showSourceSheet = true }) {
                    Text("换个源")
                        .font(.system(size: 14))
                        .foregroundColor(TEXT)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 9)
                        .background(CARD_BG)
                        .cornerRadius(9)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 海报卡片

/// 3 列网格里的一格：海报 2:3 + 角标（更新文案）+ 片名 + 副信息。
struct CinemaPosterCard: View {
    let item: CinemaItem
    let accent: Color
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 5) {
                ZStack(alignment: .topLeading) {
                    CinemaPosterImage(urlString: item.poster)
                        .aspectRatio(2.0 / 3.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 8))

                    if let note = item.note, !note.isEmpty {
                        Text(note)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.65))
                            .cornerRadius(4)
                            .padding(4)
                    }
                }

                Text(item.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(TEXT)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if let sub = subtitleLine {
                    Text(sub)
                        .font(.system(size: 10.5))
                        .foregroundColor(SUBTITLE)
                        .lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
    }

    /// 副信息：分类 · 年份，缺一个就只显示另一个。
    private var subtitleLine: String? {
        let parts = [item.typeName, item.year].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

// MARK: - 海报图

/// 海报：走影视专用图片缓存（与推荐分区共用磁盘目录，但请求头不同），
/// 失败显示胶片占位。不用 AsyncImage —— 它每次滚出滚回都会重新下载。
struct CinemaPosterImage: View {
    let urlString: String?

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            CARD_BG
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else if !failed {
                ProgressView()
                    .tint(SUBTITLE.opacity(0.6))
                    .scaleEffect(0.7)
            } else {
                Image(systemName: "film")
                    .font(.system(size: 20))
                    .foregroundColor(SUBTITLE.opacity(0.45))
            }
        }
        .clipped()
        .onAppear(perform: loadIfNeeded)
    }

    private func loadIfNeeded() {
        guard image == nil, !failed else { return }
        guard let raw = urlString, !raw.isEmpty else {
            failed = true
            return
        }
        CinemaImageCache.fetch(urlString: raw) { img in
            if let img = img {
                image = img
            } else {
                failed = true
            }
        }
    }
}

// MARK: - 影视图片缓存

/// 影视海报专用缓存。跟推荐分区那套分开的理由：
/// 采集站的图床（360 的 www.imgzy360.com:7788 等）对 UA / Referer 挑剔，
/// 推荐分区那套发的是 iOS UA + 豆瓣 Referer，拿 403。
/// 这里统一发桌面 Chrome UA + 源站 Referer，并落同一份磁盘缓存。
enum CinemaImageCache {

    static let memory = NSCache<NSString, UIImage>()

    static let dir: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        let d = base.appendingPathComponent("cinema-posters", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    static func fileURL(for urlString: String) -> URL {
        // 用稳定哈希：Swift 的 hashValue 每次启动都变，不能用
        var hash: UInt64 = 1469598103934665603
        for byte in urlString.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return dir.appendingPathComponent(String(hash, radix: 16))
    }

    static func load(urlString: String) -> UIImage? {
        if let img = memory.object(forKey: urlString as NSString) { return img }
        let f = fileURL(for: urlString)
        guard let data = try? Data(contentsOf: f), let img = UIImage(data: data) else { return nil }
        memory.setObject(img, forKey: urlString as NSString)
        return img
    }

    static func save(_ image: UIImage, urlString: String) {
        memory.setObject(image, forKey: urlString as NSString)
        let f = fileURL(for: urlString)
        if let data = image.jpegData(compressionQuality: 0.85) {
            try? data.write(to: f, options: .atomic)
        }
    }

    /// 取图：先读缓存，没有就下载。桌面 UA + 源站 Referer。
    static func fetch(urlString: String, completion: @escaping (UIImage?) -> Void) {
        if let cached = load(urlString: urlString) {
            completion(cached)
            return
        }
        guard let url = URL(string: urlString) else {
            completion(nil)
            return
        }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue(CinemaAPI.streamUA, forHTTPHeaderField: "User-Agent")
        req.setValue("image/webp,image/apng,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
        if let host = url.host {
            req.setValue("https://\(host)/", forHTTPHeaderField: "Referer")
        }
        URLSession.shared.dataTask(with: req) { data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data = data, (200...299).contains(code), let img = UIImage(data: data) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            save(img, urlString: urlString)
            DispatchQueue.main.async { completion(img) }
        }.resume()
    }

    /// 清缓存（设置页用）。
    static func clear() {
        memory.removeAllObjects()
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ) else { return }
        for f in files { try? FileManager.default.removeItem(at: f) }
    }

    /// 当前占用字节数。
    static func size() -> Int64 {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total: Int64 = 0
        for f in files {
            total += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }
}

// MARK: - 源切换面板

/// 底部弹出的源列表：8 个源，点一行就换。
struct CinemaSourceSheet: View {
    @ObservedObject var store: CinemaStore
    @Binding var isPresented: Bool

    private let accent = SECTION_COLORS[0]

    var body: some View {
        NavigationStack {
            List {
                ForEach(CinemaSource.builtIn) { source in
                    Button(action: {
                        store.selectSource(source)
                        isPresented = false
                    }) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(source.name)
                                    .font(.system(size: 15, weight: source.id == store.source.id ? .semibold : .regular))
                                    .foregroundColor(source.id == store.source.id ? accent : TEXT)
                                Text(source.baseURL)
                                    .font(.system(size: 11))
                                    .foregroundColor(SUBTITLE)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if source.id == store.source.id {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .listStyle(.plain)
            .navigationTitle("选择影视源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { isPresented = false }
                        .foregroundColor(accent)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
