// MangaView.swift —— 漫画分区原生界面（深色底 + 漫画紫 #8B5CF6）。
// 三层：首页网格（源切换 + 搜索）→ 详情（章节列表）→ 原生图片阅读器。
// 图片不用 AsyncImage：Komiic 图要带 X-Image-Ticket 请求头，漫本图要带
// Referer，所以走自带的 MangaRemoteImage（URLSession + 内存/磁盘缓存）。
// Kindle漫画是下载站：详情页只给下载说明 + Safari 入口，没有章节列表。
import SwiftUI

private let MANGA_ACCENT = SECTION_COLORS[1]

private let mangaGridColumns = [
    GridItem(.flexible(), spacing: 10),
    GridItem(.flexible(), spacing: 10),
    GridItem(.flexible(), spacing: 10),
]

// MARK: - 图片缓存（封面进磁盘，章节页只进内存）

enum MangaImageCache {
    /// 内存缓存：最多 40 张、共 120MB——一话上百页全尺寸图不设上限会把内存撑爆。
    static let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 40
        cache.totalCostLimit = 120 * 1024 * 1024
        return cache
    }()

    static let coverDir: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("manga-covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static func fileURL(for urlString: String) -> URL {
        coverDir.appendingPathComponent(fnvHex(urlString))
    }

    /// 稳定哈希（不用 String.hashValue，它每次启动随机，磁盘缓存会对不上）。
    private static func fnvHex(_ s: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in s.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x100000001b3
        }
        return String(format: "%016llx", hash)
    }

    static func load(urlString: String) -> UIImage? {
        if let img = memory.object(forKey: urlString as NSString) { return img }
        let file = fileURL(for: urlString)
        guard let data = try? Data(contentsOf: file), let img = UIImage(data: data) else { return nil }
        memory.setObject(img, forKey: urlString as NSString, cost: imageCost(img))
        return img
    }

    static func save(_ image: UIImage, urlString: String, toDisk: Bool) {
        memory.setObject(image, forKey: urlString as NSString, cost: imageCost(image))
        if toDisk, let data = image.jpegData(compressionQuality: 0.9) {
            try? data.write(to: fileURL(for: urlString), options: .atomic)
        }
    }

    /// 一张图解码后的内存占用估算（像素数 × 4 字节），给 NSCache 做驱逐依据。
    private static func imageCost(_ image: UIImage) -> Int {
        let width = Int(image.size.width * image.scale)
        let height = Int(image.size.height * image.scale)
        return max(1, width * height * 4)
    }

    /// 取一张图：先读内存/磁盘缓存，没有就下载（带 UA、Referer、自定义请求头）。
    static func fetch(urlString: String, headers: [String: String] = [:], referer: String? = nil, cacheToDisk: Bool = false, completion: @escaping (UIImage?) -> Void) {
        if let cached = load(urlString: urlString) {
            completion(cached)
            return
        }
        guard let url = URL(string: urlString) else {
            completion(nil)
            return
        }
        // Komiic 封面/章节图在 public.komiic.com 上、漫本封面/章节图在
        // *.cdndm5.com 上：用户手机分流代理连不上这两个域名（日志 status=0，
        // 连 HTTP 响应都没有），封面全挂。改走 images.weserv.nl 图片代理
        // （VM 实测 200，可正常出图）；缓存 key 仍用原始 urlString，图本身不变。
        var fetchURL = url
        let blockedImageHost = url.host == "public.komiic.com" || (url.host?.hasSuffix(".cdndm5.com") == true)
        if blockedImageHost,
           let proxy = URL(string: "https://images.weserv.nl/?url=" + url.host! + url.path) {
            fetchURL = proxy
        }
        // 失败重试一次（手机网络抖动/代理慢时首发常超时），仍失败记日志方便定位。
        attemptFetch(url: fetchURL, headers: headers, referer: referer, cacheToDisk: cacheToDisk, urlString: urlString, retriesLeft: 1, completion: completion)
    }

    private static func attemptFetch(url: URL, headers: [String: String], referer: String?, cacheToDisk: Bool, urlString: String, retriesLeft: Int, completion: @escaping (UIImage?) -> Void) {
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue(MangaStore.userAgent, forHTTPHeaderField: "User-Agent")
        if let referer = referer {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        for (key, value) in headers {
            req.setValue(value, forHTTPHeaderField: key)
        }
        URLSession.shared.dataTask(with: req) { data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let data = data, (200..<300).contains(status), let img = UIImage(data: data) {
                save(img, urlString: urlString, toDisk: cacheToDisk)
                DispatchQueue.main.async { completion(img) }
                return
            }
            if retriesLeft > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    attemptFetch(url: url, headers: headers, referer: referer, cacheToDisk: cacheToDisk, urlString: urlString, retriesLeft: retriesLeft - 1, completion: completion)
                }
                return
            }
            AppLog.log("漫画图加载失败 url=\(url.host ?? urlString) status=\(status)")
            DispatchQueue.main.async { completion(nil) }
        }.resume()
    }

    /// 预加载（只进内存缓存，不写磁盘；失败静默）。
    static func prefetch(urlString: String, headers: [String: String] = [:], referer: String? = nil) {
        if load(urlString: urlString) != nil { return }
        fetch(urlString: urlString, headers: headers, referer: referer, cacheToDisk: false) { _ in }
    }
}

// MARK: - 带请求头的远程图片

struct MangaRemoteImage: View {
    let urlString: String
    var headers: [String: String] = [:]
    var referer: String? = nil
    var cacheToDisk: Bool = false
    var contentMode: ContentMode = .fit
    /// 已知宽高比时（Komiic 票据带 width/height）先按比例占位，图出来不跳动。
    var aspect: CGFloat? = nil

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image = image {
                if contentMode == .fill {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            } else if failed {
                ZStack {
                    Color.white.opacity(0.05)
                    VStack(spacing: 6) {
                        Image(systemName: "photo")
                            .foregroundColor(.gray)
                        Text("图片加载失败，点按重试")
                            .font(.system(size: 12))
                            .foregroundColor(.gray)
                    }
                }
                .onTapGesture {
                    failed = false
                    image = nil
                    load()
                }
            } else {
                ZStack {
                    Color.white.opacity(0.05)
                    ProgressView().tint(.gray)
                }
            }
        }
        .aspectRatio(aspect, contentMode: .fit)
        .onAppear { load() }
    }

    private func load() {
        if image != nil || failed { return }
        MangaImageCache.fetch(urlString: urlString, headers: headers, referer: referer, cacheToDisk: cacheToDisk) { img in
            if let img = img {
                image = img
            } else {
                failed = true
            }
        }
    }
}

// MARK: - 通用错误态（重试 + 在 Safari 中打开）

struct MangaErrorView: View {
    let message: String
    let onRetry: () -> Void
    let safariURL: String?
    /// 解析失败时“用网页版打开”走 App 内 WebView（父代理接线，不传则只显示 Safari）。
    var onOpenWeb: ((String) -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 32))
                .foregroundColor(.gray)
            Text(message)
                .font(.system(size: 15))
                .foregroundColor(TEXT)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button(action: onRetry) {
                Text("重试")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 10)
                    .background(MANGA_ACCENT)
                    .cornerRadius(20)
            }
            .buttonStyle(.plain)
            if let safariURL = safariURL, let url = URL(string: safariURL) {
                Link("在 Safari 中打开", destination: url)
                    .font(.system(size: 14))
                    .foregroundColor(MANGA_ACCENT)
            }
            if let onOpenWeb = onOpenWeb, let safariURL = safariURL {
                Button(action: { onOpenWeb(safariURL) }) {
                    Text("用网页版打开")
                        .font(.system(size: 14))
                        .foregroundColor(MANGA_ACCENT)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 首页骨架

struct MangaSkeletonGrid: View {
    var body: some View {
        LazyVGrid(columns: mangaGridColumns, spacing: 16) {
            ForEach(0..<6, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 6) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color.white.opacity(0.06))
                        .aspectRatio(3.0 / 4.0, contentMode: .fill)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.white.opacity(0.06))
                        .frame(height: 14)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }
}

// MARK: - 漫画分区主界面

struct MangaView: View {
    @ObservedObject var store: MangaStore
    let onHomeClick: () -> Void
    /// 解析失败时“用网页版打开”走 App 内 WebView（父代理接线，不传则只显示 Safari）。
    let onOpenWeb: ((String) -> Void)?

    @State private var query = ""

    init(store: MangaStore, onHomeClick: @escaping () -> Void, onOpenWeb: ((String) -> Void)? = nil) {
        self.store = store
        self.onHomeClick = onHomeClick
        self.onOpenWeb = onOpenWeb
    }

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            if store.readingChapter != nil {
                MangaReaderView(store: store, onHomeClick: onHomeClick, onOpenWeb: onOpenWeb)
            } else if store.selectedManga != nil {
                VStack(spacing: 0) {
                    topBar
                    detailView
                }
            } else {
                VStack(spacing: 0) {
                    topBar
                    homeView
                }
            }
        }
        .onAppear { store.ensureReady() }
        .onChange(of: store.selectedSource) { _ in query = "" }
    }

    // MARK: 顶栏

    private var topBar: some View {
        HStack {
            Button(action: backAction) {
                Image(systemName: "arrow.backward")
                    .font(.system(size: 20))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            Text(topTitle)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(TEXT)
                .lineLimit(1)
            Spacer()
            if store.selectedManga == nil {
                Button(action: { store.refresh() }) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 18))
                        .foregroundColor(TEXT)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
            }
            Button(action: onHomeClick) {
                Image(systemName: "house")
                    .font(.system(size: 18))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
    }

    private var topTitle: String {
        if let manga = store.selectedManga {
            return manga.title
        }
        return "漫画 · \(MangaSource.names[store.selectedSource])"
    }

    private func backAction() {
        if store.selectedManga != nil {
            store.closeDetail()
        } else {
            onHomeClick()
        }
    }

    // MARK: 首页

    private var homeView: some View {
        VStack(spacing: 0) {
            sourceChips
            searchBar
            if !store.searchKeyword.isEmpty {
                searchContent
            } else {
                homeContent
            }
        }
    }

    private var sourceChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(0..<MangaSource.names.count, id: \.self) { index in
                    Button(action: { store.selectSource(index) }) {
                        Text(MangaSource.names[index])
                            .font(.system(size: 14, weight: store.selectedSource == index ? .semibold : .regular))
                            .foregroundColor(store.selectedSource == index ? .white : TEXT)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(store.selectedSource == index ? MANGA_ACCENT : Color.white.opacity(0.06))
                            .cornerRadius(16)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.gray)
            TextField("搜漫画名", text: $query)
                .foregroundColor(TEXT)
                .autocorrectionDisabled(true)
                .textInputAutocapitalization(.never)
                .onSubmit { store.search(keyword: query) }
            if !query.isEmpty {
                Button(action: {
                    query = ""
                    store.clearSearch()
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.gray)
                }
                .buttonStyle(.plain)
            }
            Button(action: { store.search(keyword: query) }) {
                Text("搜索")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(MANGA_ACCENT)
                    .cornerRadius(14)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.06))
        .cornerRadius(12)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var homeContent: some View {
        Group {
            if store.homeLoading && store.homeItems.isEmpty {
                VStack(spacing: 16) {
                    ProgressView().tint(MANGA_ACCENT)
                    MangaSkeletonGrid()
                    Spacer()
                }
            } else if let error = store.homeError, store.homeItems.isEmpty {
                MangaErrorView(message: error, onRetry: { store.refresh() }, safariURL: store.currentHomeURL, onOpenWeb: onOpenWeb)
            } else {
                ScrollView {
                    mangaGrid(items: store.homeItems)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }

    private var searchContent: some View {
        Group {
            if store.searching {
                VStack(spacing: 16) {
                    ProgressView().tint(MANGA_ACCENT)
                    Text("搜索中…")
                        .font(.system(size: 14))
                        .foregroundColor(.gray)
                    Spacer()
                }
                .padding(.top, 40)
            } else if let error = store.searchError {
                MangaErrorView(message: error, onRetry: { store.search(keyword: store.searchKeyword) }, safariURL: store.currentSearchURL, onOpenWeb: onOpenWeb)
            } else {
                ScrollView {
                    mangaGrid(items: store.searchItems)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }

    private func mangaGrid(items: [MangaItem]) -> some View {
        LazyVGrid(columns: mangaGridColumns, spacing: 16) {
            ForEach(items) { item in
                Button(action: { if EdgeSwipeTapGuard.suppressed { return }; store.openManga(item) }) {
                    VStack(alignment: .leading, spacing: 6) {
                        ZStack {
                            if let cover = item.coverURL, !cover.isEmpty {
                                MangaRemoteImage(urlString: cover, referer: refererFor(source: item.source), cacheToDisk: true, contentMode: .fill)
                            } else {
                                ZStack {
                                    Color.white.opacity(0.06)
                                    Image(systemName: "book.closed")
                                        .foregroundColor(.gray)
                                }
                            }
                        }
                        .aspectRatio(3.0 / 4.0, contentMode: .fill)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .cornerRadius(8)
                        Text(item.title)
                            .font(.system(size: 13))
                            .foregroundColor(TEXT)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if let latest = item.latestChapter, !latest.isEmpty {
                            Text(latest)
                                .font(.system(size: 11))
                                .foregroundColor(.gray)
                                .lineLimit(1)
                        } else if let author = item.author, !author.isEmpty {
                            Text(author)
                                .font(.system(size: 11))
                                .foregroundColor(.gray)
                                .lineLimit(1)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 24)
    }

    /// 各源封面图的 Referer（漫本 CDN 要，其他源带了也无害）。
    private func refererFor(source: Int) -> String? {
        switch source {
        case 0: return "https://mycomic.com/"
        case 1: return "https://komiic.cc/"
        case 2: return "https://www.manben.com/"
        case 3: return "https://kzo.moe/"
        default: return nil
        }
    }

    // MARK: 详情

    private var detailView: some View {
        Group {
            if let manga = store.selectedManga {
                VStack(spacing: 0) {
                    detailHeader(manga: manga)
                    if manga.isDownloadOnly {
                        downloadOnlyBody(manga: manga)
                    } else if store.detailLoading && store.detailChapters.isEmpty {
                        VStack(spacing: 16) {
                            ProgressView().tint(MANGA_ACCENT)
                            Text("章节加载中…")
                                .font(.system(size: 14))
                                .foregroundColor(.gray)
                            Spacer()
                        }
                        .padding(.top, 40)
                    } else if let error = store.detailError, store.detailChapters.isEmpty {
                        MangaErrorView(message: error, onRetry: { store.openManga(manga) }, safariURL: manga.detailURL, onOpenWeb: onOpenWeb)
                    } else {
                        chapterList(manga: manga)
                    }
                }
            }
        }
    }

    private func detailHeader(manga: MangaItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    if let cover = manga.coverURL, !cover.isEmpty {
                        MangaRemoteImage(urlString: cover, referer: refererFor(source: manga.source), cacheToDisk: true, contentMode: .fill)
                    } else {
                        ZStack {
                            Color.white.opacity(0.06)
                            Image(systemName: "book.closed")
                                .foregroundColor(.gray)
                        }
                    }
                }
                .frame(width: 96, height: 128)
                .clipped()
                .cornerRadius(8)
                VStack(alignment: .leading, spacing: 6) {
                    Text(manga.title)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(TEXT)
                        .lineLimit(2)
                    if let author = manga.author, !author.isEmpty {
                        Text("作者：" + author)
                            .font(.system(size: 13))
                            .foregroundColor(.gray)
                            .lineLimit(1)
                    }
                    Text("来源：" + MangaSource.names[manga.source])
                        .font(.system(size: 13))
                        .foregroundColor(.gray)
                    if let latest = manga.latestChapter, !latest.isEmpty {
                        Text(latest)
                            .font(.system(size: 13))
                            .foregroundColor(MANGA_ACCENT)
                            .lineLimit(1)
                    }
                    if let order = store.readOrder(for: manga.id),
                       order >= 0, order < store.detailChapters.count {
                        Text("已读到 " + store.detailChapters[order].title)
                            .font(.system(size: 13))
                            .foregroundColor(.gray)
                            .lineLimit(1)
                    }
                    Spacer()
                }
            }
            if let synopsis = manga.synopsis, !synopsis.isEmpty {
                Text(synopsis)
                    .font(.system(size: 14))
                    .foregroundColor(TEXT.opacity(0.8))
                    .lineLimit(3)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// Kindle漫画：下载站，没有在线章节。
    private func downloadOnlyBody(manga: MangaItem) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "arrow.down.to.line")
                .font(.system(size: 32))
                .foregroundColor(MANGA_ACCENT)
            Text("Kindle漫画是下载站，提供 mobi / epub 格式下载，可推送到 Kindle 设备，在 App 内不能在线看。")
                .font(.system(size: 15))
                .foregroundColor(TEXT)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            if let url = URL(string: manga.detailURL) {
                Link("在 Safari 中打开详情页", destination: url)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 10)
                    .background(MANGA_ACCENT)
                    .cornerRadius(20)
            }
            Spacer()
        }
        .padding(.top, 40)
    }

    private func chapterList(manga: MangaItem) -> some View {
        VStack(spacing: 0) {
            if let error = store.detailError {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundColor(.gray)
                    .padding(.vertical, 6)
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    // 最新话在最上面
                    ForEach(store.detailChapters.reversed(), id: \.id) { chapter in
                        Button(action: { if EdgeSwipeTapGuard.suppressed { return }; store.openChapter(chapter) }) {
                            HStack {
                                Text(chapter.title)
                                    .font(.system(size: 15))
                                    .foregroundColor(TEXT)
                                Spacer()
                                if let order = store.readOrder(for: manga.id), chapter.order <= order {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(MANGA_ACCENT)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12))
                                    .foregroundColor(.gray)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                        }
                        .buttonStyle(.plain)
                        Divider()
                            .background(Color.white.opacity(0.08))
                            .padding(.leading, 16)
                    }
                }
                .padding(.bottom, 24)
            }
        }
    }
}

// MARK: - 原生图片阅读器

struct MangaReaderView: View {
    @ObservedObject var store: MangaStore
    let onHomeClick: () -> Void
    var onOpenWeb: ((String) -> Void)? = nil

    @State private var currentPage = 0

    var body: some View {
        VStack(spacing: 0) {
            readerTopBar
            readerContent
            readerBottomBar
        }
        .background(BG)
        .onChange(of: store.readingChapter?.id) { _ in currentPage = 0 }
    }

    private var readerTopBar: some View {
        HStack {
            Button(action: { store.closeReader() }) {
                Image(systemName: "arrow.backward")
                    .font(.system(size: 20))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            Text(store.readingChapter?.title ?? "")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(TEXT)
                .lineLimit(1)
            Spacer()
            if !store.pageImages.isEmpty {
                Text("\(currentPage + 1) / \(store.pageImages.count)")
                    .font(.system(size: 13))
                    .foregroundColor(.gray)
            }
            Button(action: onHomeClick) {
                Image(systemName: "house")
                    .font(.system(size: 18))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
    }

    private var readerContent: some View {
        Group {
            if store.readerLoading && store.pageImages.isEmpty {
                VStack(spacing: 16) {
                    Spacer()
                    ProgressView().tint(MANGA_ACCENT)
                    Text("图片加载中…")
                        .font(.system(size: 14))
                        .foregroundColor(.gray)
                    Spacer()
                }
            } else if let error = store.readerError, store.pageImages.isEmpty {
                MangaErrorView(message: error, onRetry: {
                    if let chapter = store.readingChapter {
                        store.openChapter(chapter)
                    }
                }, safariURL: store.readingChapter?.url, onOpenWeb: onOpenWeb)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(store.pageImages.enumerated()), id: \.element.id) { index, page in
                            MangaRemoteImage(
                                urlString: page.url,
                                headers: page.ticket.map { ["X-Image-Ticket": $0] } ?? [:],
                                referer: page.referer,
                                cacheToDisk: false,
                                contentMode: .fit,
                                aspect: pageAspect(page)
                            )
                            .frame(maxWidth: .infinity)
                            .onAppear {
                                if index > currentPage {
                                    currentPage = index
                                }
                                prefetchNext(after: index)
                            }
                        }
                    }
                }
            }
        }
    }

    /// 一页图的宽高比（Komiic 票据带尺寸；没有尺寸时不预设）。
    private func pageAspect(_ page: MangaPageImage) -> CGFloat? {
        guard let width = page.width, let height = page.height,
              width > 0, height > 0 else { return nil }
        return CGFloat(width) / CGFloat(height)
    }

    /// 预加载下一张（Komiic 票据 15 分钟过期，打开话后尽快拉图）。
    private func prefetchNext(after index: Int) {
        let next = index + 1
        guard next < store.pageImages.count else { return }
        let page = store.pageImages[next]
        MangaImageCache.prefetch(
            urlString: page.url,
            headers: page.ticket.map { ["X-Image-Ticket": $0] } ?? [:],
            referer: page.referer
        )
    }

    private var readerBottomBar: some View {
        HStack(spacing: 16) {
            let prev = store.prevChapter()
            Button(action: {
                if let prev = prev {
                    store.openChapter(prev)
                }
            }) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("上一话")
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(prev == nil ? .gray : .white)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(prev == nil ? Color.white.opacity(0.06) : MANGA_ACCENT)
                .cornerRadius(20)
            }
            .buttonStyle(.plain)
            .disabled(prev == nil)
            Spacer()
            let next = store.nextChapter()
            Button(action: {
                if let next = next {
                    store.openChapter(next)
                }
            }) {
                HStack(spacing: 4) {
                    Text("下一话")
                    Image(systemName: "chevron.right")
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(next == nil ? .gray : .white)
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(next == nil ? Color.white.opacity(0.06) : MANGA_ACCENT)
                .cornerRadius(20)
            }
            .buttonStyle(.plain)
            .disabled(next == nil)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.04))
    }
}
