// CinemaStore.swift —— 影视分区状态中心（对应 CinemaHub 安卓版 HomeViewModel）。
//
// 并发模型（关键，别改坏）：
// - 所有对外方法都在主线程被调用（SwiftUI 事件 / onAppear）；
// - 方法体前半段直接改 @Published（此时确定在主线程）；
// - 网络在 Task 里跑，结果用 await MainActor.run 写回；
// - async 辅助函数只做网络，不读也不写任何 @Published —— 需要的值全部由
//   调用方在主线程先取好、当参数传进来。
// 这样不需要 @MainActor 类（会跟 AppStore 的属性初始化器打架），也不会在
// 后台线程改 UI 状态。

import Combine
import Foundation

final class CinemaStore: ObservableObject {

    // MARK: - 发布状态

    @Published private(set) var source: CinemaSource = CinemaSource.builtIn[0]
    @Published var searchText: String = ""
    @Published private(set) var searchActive = false

    @Published private(set) var items: [CinemaItem] = []
    @Published private(set) var loading = false
    @Published private(set) var loadingMore = false
    @Published private(set) var errorText: String?
    @Published private(set) var hasMore = false

    @Published private(set) var selectedTypeID: Int?
    @Published private(set) var classes: [VodClass] = []
    /// 一级分类（电影片 / 连续剧 / 综艺片 / 动漫片），只当分组用。
    @Published private(set) var rootClasses: [VodClass] = []

    /// 当前选中的分组（一级分类 id）；nil = 最新。
    var selectedTypeGroupID: Int? {
        guard let typeID = selectedTypeID else { return nil }
        return classes.first(where: { $0.id == typeID })?.typePID
    }

    /// 当前分组下的二级分类。
    var childClasses: [VodClass] {
        guard let groupID = selectedTypeGroupID else { return [] }
        return classes.filter { ($0.typePID ?? 0) == groupID }
    }

    @Published private(set) var detailItem: CinemaItem?
    @Published private(set) var detail: CinemaDetail?
    @Published private(set) var detailLoading = false
    @Published private(set) var detailError: String?

    /// 播放请求（非 nil 时上层弹全屏播放器）。
    @Published var playbackRequest: CinemaPlaybackRequest?

    // MARK: - 内部

    private var page = 1
    private var homeToken = 0
    private var searchToken = 0
    private var detailToken = 0
    private var didBootstrap = false

    private struct CacheEntry {
        let items: [CinemaItem]
        let hasMore: Bool
        let at: Date
    }
    private var cache: [String: CacheEntry] = [:]
    private static let cacheTTL: TimeInterval = 300

    private var searchTask: Task<Void, Never>?
    private var searchCancellable: AnyCancellable?

    private static let sourceKey = "cinema_source_id"

    init() {}

    deinit {
        searchCancellable?.cancel()
        searchTask?.cancel()
    }

    // MARK: - 启动

    /// 首次进分区时调（onAppear）：恢复上次源 + 绑搜索防抖 + 拉首页。
    func ensureLoaded() {
        if !didBootstrap {
            didBootstrap = true
            let savedID = UserDefaults.standard.string(forKey: Self.sourceKey) ?? ""
            if let saved = CinemaSource.source(withID: savedID) {
                source = saved
            }
            bindSearch()
        }
        guard items.isEmpty, !loading else { return }
        startFirstPageLoad()
    }

    /// 搜索框 debounce：停止输入 400ms 才真正搜。
    private func bindSearch() {
        searchCancellable = $searchText
            .removeDuplicates()
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .sink { [weak self] text in
                guard let self = self else { return }
                let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if q.isEmpty {
                    if self.searchActive { self.exitSearch() }
                } else {
                    self.startSearch(q)
                }
            }
    }

    // MARK: - 源切换

    /// 换源：清空当前状态，重拉首页。
    func selectSource(_ newSource: CinemaSource) {
        guard newSource.id != source.id else { return }
        source = newSource
        UserDefaults.standard.set(newSource.id, forKey: Self.sourceKey)
        searchToken += 1
        searchTask?.cancel()
        searchText = ""
        searchActive = false
        selectedTypeID = nil
        classes = []
        items = []
        errorText = nil
        loading = false
        loadingMore = false
        closeDetail()
        startFirstPageLoad()
        startClassLoad()
    }

    /// 下拉刷新 / 错误页重试。
    func refresh() {
        if searchActive {
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !q.isEmpty { startSearch(q) }
        } else {
            cache.removeValue(forKey: cacheKey())
            startFirstPageLoad()
        }
    }

    // MARK: - 分类

    /// 拉分类表。
    ///
    /// 关键：macCMS 的**一级分类（电影片/连续剧/综艺片/动漫片）是空壳**，
    /// 用它筛列表返回 0 条；真正有数据的是二级分类（动作片/国产剧/韩国剧…）。
    /// 实测（2026-12-10）：
    ///   t=1(电影片) → 0 条、t=2(连续剧) → 0 条、t=3 → 0 条
    ///   t=6(动作片) → 4612 条、t=13(国产剧) → 8469 条
    /// 所以这里只取二级分类，按父分类分组排序，名字前面不加前缀。
    func startClassLoad() {
        guard classes.isEmpty, source.kind == .macCMS else { return }
        let currentSource = source
        Task { [weak self] in
            do {
                let list = try await CinemaAPI.shared.classes(source: currentSource)
                await MainActor.run {
                    guard let self = self, self.source.id == currentSource.id else { return }
                    // 一级分类只当分组锚点（筛出来是空壳），二级分类才是真有数据的。
                    self.rootClasses = list.filter { $0.isRoot }
                    let children = list.filter { !$0.isRoot }
                    if !children.isEmpty {
                        let rootOrder = self.rootClasses.map { $0.id }
                        self.classes = children.sorted { a, b in
                            let ia = rootOrder.firstIndex(of: a.typePID ?? 0) ?? 999
                            let ib = rootOrder.firstIndex(of: b.typePID ?? 0) ?? 999
                            if ia != ib { return ia < ib }
                            return (a.typeID ?? 0) < (b.typeID ?? 0)
                        }
                    } else {
                        // 万一某个源没给二级分类，退回一级（总比空列表强）
                        self.classes = self.rootClasses
                    }
                }
            } catch {
                // 分类拉不到不影响主流程
            }
        }
    }

    /// 切分类：nil = 最新更新。
    func selectType(_ typeID: Int?) {
        guard typeID != selectedTypeID else { return }
        selectedTypeID = typeID
        items = []
        errorText = nil
        startFirstPageLoad()
    }

    /// 点一级分类：跳到该组第一个二级分类（一级本身筛出来是空的）。
    func selectGroup(_ rootID: Int) {
        guard let first = classes.first(where: { ($0.typePID ?? 0) == rootID }) else { return }
        selectType(first.id)
    }

    // MARK: - 列表加载

    private func cacheKey() -> String {
        "\(source.id)-\(selectedTypeID.map(String.init) ?? "all")"
    }

    /// 拉第一页。调用前必须在主线程（SwiftUI 事件回调满足）。
    private func startFirstPageLoad() {
        homeToken += 1
        let token = homeToken
        let key = cacheKey()
        let currentSource = source
        let currentType = selectedTypeID
        page = 1
        errorText = nil

        // 缓存命中直接用，不闪加载态
        if let entry = cache[key], Date().timeIntervalSince(entry.at) < Self.cacheTTL {
            items = entry.items
            hasMore = entry.hasMore
            loading = false
            return
        }

        loading = true
        items = []

        Task { [weak self] in
            do {
                let result = try await Self.fetchPage(
                    source: currentSource, typeID: currentType, page: 1
                )
                await MainActor.run {
                    guard let self = self, token == self.homeToken else { return }
                    self.items = result.items
                    self.hasMore = result.hasMore
                    self.cache[key] = CacheEntry(
                        items: result.items, hasMore: result.hasMore, at: Date()
                    )
                    self.loading = false
                }
            } catch {
                await MainActor.run {
                    guard let self = self, token == self.homeToken else { return }
                    self.loading = false
                    self.errorText = (error as? CinemaAPIError)?.errorDescription
                        ?? "加载失败，检查网络后重试"
                    AppLog.log("影视首页失败 source=\(currentSource.name) err=\(error)")
                }
            }
        }
    }

    /// 滚到底部触发。已加载完 / 正在加载时不重复。
    func loadMoreIfNeeded(currentItem: CinemaItem) {
        guard !loading, !loadingMore, hasMore, !searchActive else { return }
        guard let last = items.last, last.id == currentItem.id else { return }

        homeToken += 1
        let token = homeToken
        let key = cacheKey()
        let currentSource = source
        let currentType = selectedTypeID
        let next = page + 1
        loadingMore = true

        Task { [weak self] in
            do {
                let result = try await Self.fetchPage(
                    source: currentSource, typeID: currentType, page: next
                )
                await MainActor.run {
                    guard let self = self, token == self.homeToken else { return }
                    self.page = next
                    self.items.append(contentsOf: result.items)
                    self.hasMore = result.hasMore
                    self.cache[key] = CacheEntry(
                        items: self.items, hasMore: result.hasMore, at: Date()
                    )
                    self.loadingMore = false
                }
            } catch {
                await MainActor.run {
                    guard let self = self, token == self.homeToken else { return }
                    self.loadingMore = false
                }
            }
        }
    }

    /// 纯网络：不碰任何 UI 状态，可在任意线程跑。
    private static func fetchPage(
        source: CinemaSource,
        typeID: Int?,
        page: Int
    ) async throws -> (items: [CinemaItem], hasMore: Bool) {
        switch source.kind {
        case .macCMS:
            if let typeID = typeID {
                return try await CinemaAPI.shared.byType(
                    source: source, typeID: typeID, page: page
                )
            }
            return try await CinemaAPI.shared.latest(source: source, page: page)
        case .qianqian, .fanke:
            return try await LegacyScraper.shared.list(source: source, page: page)
        }
    }

    // MARK: - 搜索

    private func startSearch(_ keyword: String) {
        searchToken += 1
        let token = searchToken
        let currentSource = source
        searchActive = true
        errorText = nil
        loading = true
        items = []
        page = 1

        searchTask?.cancel()
        searchTask = Task { [weak self] in
            do {
                let result: (items: [CinemaItem], hasMore: Bool)
                switch currentSource.kind {
                case .macCMS:
                    result = try await CinemaAPI.shared.search(
                        source: currentSource, keyword: keyword, page: 1
                    )
                case .qianqian, .fanke:
                    result = try await LegacyScraper.shared.search(
                        source: currentSource, keyword: keyword
                    )
                }
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self = self, token == self.searchToken else { return }
                    self.items = result.items
                    self.hasMore = result.hasMore
                    self.loading = false
                    if result.items.isEmpty {
                        self.errorText = "没搜到「\(keyword)」，换个关键词试试"
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self = self, token == self.searchToken else { return }
                    self.loading = false
                    self.errorText = (error as? CinemaAPIError)?.errorDescription
                        ?? "搜索失败，检查网络后重试"
                    AppLog.log("影视搜索失败 q=\(keyword) err=\(error)")
                }
            }
        }
    }

    /// 退出搜索态，回首页列表。
    func exitSearch() {
        searchToken += 1
        searchTask?.cancel()
        searchText = ""
        searchActive = false
        items = []
        errorText = nil
        startFirstPageLoad()
    }

    // MARK: - 详情

    /// 打开详情。从列表项里取 vodID（id 形如 "ffzy-1007"）。
    func openDetail(_ item: CinemaItem) {
        detailItem = item
        detail = nil
        detailError = nil
        detailLoading = true
        detailToken += 1
        let token = detailToken
        let currentSource = source
        let vodID = Self.vodID(from: item.id)

        Task { [weak self] in
            do {
                let detail: CinemaDetail
                switch currentSource.kind {
                case .macCMS:
                    detail = try await CinemaAPI.shared.detail(
                        source: currentSource, vodID: vodID
                    )
                case .qianqian, .fanke:
                    detail = try await LegacyScraper.shared.detail(
                        source: currentSource, item: item
                    )
                }
                await MainActor.run {
                    guard let self = self, token == self.detailToken else { return }
                    self.detail = detail
                    self.detailLoading = false
                }
            } catch {
                await MainActor.run {
                    guard let self = self, token == self.detailToken else { return }
                    self.detailLoading = false
                    self.detailError = (error as? CinemaAPIError)?.errorDescription
                        ?? "详情加载失败，重试一次"
                    AppLog.log("影视详情失败 id=\(item.id) err=\(error)")
                }
            }
        }
    }

    func retryDetail() {
        guard let item = detailItem else { return }
        openDetail(item)
    }

    func closeDetail() {
        detailToken += 1
        detail = nil
        detailItem = nil
        detailError = nil
        detailLoading = false
    }

    /// 系统返回 / 左滑返回：退了一层返回 true。
    func goBack() -> Bool {
        if detailItem != nil || detail != nil || detailLoading || detailError != nil {
            closeDetail()
            return true
        }
        if searchActive {
            exitSearch()
            return true
        }
        return false
    }

    var canGoBack: Bool {
        detailItem != nil || detail != nil || detailLoading || detailError != nil || searchActive
    }

    // MARK: - 播放

    /// 点某一集开始播。把整条线路和当前集索引一起带过去，播放器才能切集。
    /// 返回构造好的请求（调用方直接拿去弹播放器）。
    @discardableResult
    func play(
        line: CinemaLine,
        episodeIndex: Int,
        title: String,
        poster: String?
    ) -> CinemaPlaybackRequest? {
        guard episodeIndex >= 0, episodeIndex < line.episodes.count else { return nil }
        let episode = line.episodes[episodeIndex]
        let request = CinemaPlaybackRequest(
            title: title,
            poster: poster,
            lineName: line.name,
            episodes: line.episodes,
            index: episodeIndex,
            streamURL: episode.url,
            source: source,
            otherLines: (detail?.lines ?? []).filter { $0.name != line.name }
        )
        playbackRequest = request
        return request
    }

    // MARK: - 工具

    /// "ffzy-1007" → "1007"；也兼容直接传纯数字 id。
    static func vodID(from composite: String) -> String {
        guard let dash = composite.firstIndex(of: "-") else { return composite }
        return String(composite[composite.index(after: dash)...])
    }
}

// MARK: - 播放请求

/// 传给全屏播放器的请求：整条线路 + 当前集索引，这样播放器能自己切下一集。
struct CinemaPlaybackRequest: Identifiable {
    let id = UUID()
    let title: String
    let poster: String?
    let lineName: String
    let episodes: [CinemaEpisode]
    let index: Int
    let streamURL: String
    let source: CinemaSource
    /// 同一部片的其他线路（播放失败时换线路用）。
    let otherLines: [CinemaLine]

    init(
        title: String,
        poster: String?,
        lineName: String,
        episodes: [CinemaEpisode],
        index: Int,
        streamURL: String,
        source: CinemaSource,
        otherLines: [CinemaLine] = []
    ) {
        self.title = title
        self.poster = poster
        self.lineName = lineName
        self.episodes = episodes
        self.index = index
        self.streamURL = streamURL
        self.source = source
        self.otherLines = otherLines
    }

    var currentEpisode: CinemaEpisode? {
        guard index >= 0, index < episodes.count else { return nil }
        return episodes[index]
    }

    var hasNext: Bool { index + 1 < episodes.count }
    var hasPrevious: Bool { index > 0 }

    /// macCMS 源给的 vod_play_url 一定是直链（m3u8 / mp4 / 分享路径），
    /// 不需要 WebView 探流；千千 / 凡客的选集地址是播放页，才要探。
    var needsStreamProbe: Bool {
        switch source.kind {
        case .macCMS: return false
        case .qianqian, .fanke: return !VideoStreamProbe.isStreamUrl(streamURL)
        }
    }

    /// 千千 / 凡客的播放页没有任何裸流地址（实测 2026-12-10）：
    /// - 千千：player_data.url 是 base64→urlencode 的腾讯视频链接，不是流；
    /// - 凡客：signed_lines 模式，地址由 JS 运行时算，HTML 里只有集数按钮。
    /// 这两站只能把播放页塞进 WebView 让页面自己播。
    var needsWebPlayer: Bool {
        switch source.kind {
        case .macCMS: return false
        case .qianqian, .fanke: return true
        }
    }

    /// 播放器里显示的主标题：「片名 第N集」。
    var displayTitle: String {
        guard let ep = currentEpisode else { return title }
        return "\(title) \(ep.name)"
    }

    /// 切到下一集的新请求。
    func next() -> CinemaPlaybackRequest? {
        guard hasNext else { return nil }
        let nextIndex = index + 1
        return CinemaPlaybackRequest(
            title: title,
            poster: poster,
            lineName: lineName,
            episodes: episodes,
            index: nextIndex,
            streamURL: episodes[nextIndex].url,
            source: source,
            otherLines: otherLines
        )
    }

    /// 切到指定集。
    func jumping(to newIndex: Int) -> CinemaPlaybackRequest? {
        guard newIndex >= 0, newIndex < episodes.count, newIndex != index else { return nil }
        return CinemaPlaybackRequest(
            title: title,
            poster: poster,
            lineName: lineName,
            episodes: episodes,
            index: newIndex,
            streamURL: episodes[newIndex].url,
            source: source,
            otherLines: otherLines
        )
    }

    /// 换到另一条线路的同一集（该线路集数不够就取最后一集）。
    func switching(to line: CinemaLine) -> CinemaPlaybackRequest? {
        guard !line.episodes.isEmpty else { return nil }
        let target = min(max(index, 0), line.episodes.count - 1)
        return CinemaPlaybackRequest(
            title: title,
            poster: poster,
            lineName: line.name,
            episodes: line.episodes,
            index: target,
            streamURL: line.episodes[target].url,
            source: source,
            otherLines: otherLines.filter { $0.name != line.name }
        )
    }
}
