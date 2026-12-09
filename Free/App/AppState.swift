// AppState.swift —— 全部共享模型与 AppStore（模块 A / B / C / D 共用的合同层）
// 行为对齐 MainActivity.kt（Compose 重做版，v39）；
// UserDefaults 键名照 AppConfig.java 的 K_ 前缀，用标准 UserDefaults
//（安卓 SharedPreferences 文件名 "moontv"，iOS 没有同名文件概念，键名保持一致）。
// 注意：AppStore init 里不调 webEngine.load；启动恢复走 restoreOnLaunch()，
// 由 FreeApp.swift 在 onAppear 调用。
import Combine
import Foundation
import SwiftUI
import UIKit

// MARK: - 分区 / 模式

/// MODE 常量与 MainActivity 完全一致：0 主页 / 1 影视 / 2 漫画 / 3 小说 /
// 4 游戏 / 5 收藏 / 6 历史 / 7 音乐 / 8 学习 / 11 我的 / 12 工具。
// 2026-11-19 用户决定：星座运势 / 宠物治愈 / 塔罗三个分区删除，
// 改成学习分区（模式 8）；旧 8/9/10 不再使用。
enum AppMode: Int {
    case home = 0
    case movie = 1
    case manga = 2
    case novel = 3
    case game = 4
    case favorites = 5
    case history = 6
    case food = 7
    case learn = 8
    case news = 9
    case recommend = 10
    case mine = 11
    case tools = 12
}

// MARK: - 源与分区定义

/// 一个源：内置源（builtinIndex >= 0）或自定义源（customIndex >= 0）。
struct SourceItem: Identifiable, Codable, Equatable {
    var id: String { url }
    let name: String
    let url: String
    let isCustom: Bool
    let builtinIndex: Int
    let customIndex: Int
}

/// 一个分区的静态定义。
/// label 是栏目标题；selectorLabel 是选择器前缀；keepOneToast 是
/// 硬编码的删除提示（各分区一句，不按 label 拼接）；addLabel 是添加按钮文案。
struct SectionDef {
    let prefix: String
    let label: String
    let selectorLabel: String
    let keepOneToast: String
    let addLabel: String
    let names: [String]
    let urls: [String]
}

/// 六个分区：0 影视 / 1 漫画 / 2 小说 / 3 游戏 / 4 音乐 / 5 学习。
/// 名字 / 地址照抄 MainActivity.kt 的 sections 数组，一字未改。
/// 包子漫画、追光影视已从默认中删除（用户要求），不要加回来。
let sectionDefs: [SectionDef] = [
    SectionDef(
        prefix: "video", label: "影视", selectorLabel: "影视源",
        keepOneToast: "至少保留一个影视源", addLabel: "＋ 添加源",
        // 影视分区全原生（CinemaStore 管），这里留空数组：
        // 源清单在 CinemaSource.builtIn（6 个 macCMS JSON + 千千 + 凡客）。
        names: [], urls: []
    ),
    SectionDef(
        prefix: "manga", label: "漫画", selectorLabel: "漫画源",
        keepOneToast: "至少保留一个漫画源", addLabel: "＋ 添加源",
        names: ["MyComic", "Komiic", "漫本漫画"],
        urls: [
            "https://mycomic.com/",
            "https://komiic.cc/",
            "https://www.manben.com/",
        ]
    ),
    SectionDef(
        prefix: "novel", label: "小说", selectorLabel: "小说源",
        keepOneToast: "至少保留一个小说源", addLabel: "＋ 添加源",
        names: ["owlook小说", "言情小说", "笔趣阁1", "笔趣阁"],
        urls: [
            "https://www.owlook.com.cn/",
            "https://www.xs8.cn/",
            "https://www.bqquge.com/",
            "https://shu9999.com/",
        ]
    ),
    SectionDef(
        prefix: "game", label: "游戏", selectorLabel: "游戏源",
        keepOneToast: "至少保留一个游戏源", addLabel: "＋ 添加源",
        names: ["yikm游戏", "海拥游戏", "classicjoy", "flash保存计划", "迷页集"],
        urls: [
            "https://www.yikm.net/",
            "https://game.haiyong.site/",
            "https://classicjoy.games/zh/consoles",
            "https://flash.homes/",
            "https://miyeji.cn/games",
        ]
    ),
    // 美食分区：原生界面（不走 WebView），这里留空数组；
    // 城市招牌菜内置在 FoodData，菜谱走 HowToCook。
    SectionDef(
        prefix: "food", label: "美食", selectorLabel: "美食",
        keepOneToast: "", addLabel: "",
        names: [], urls: []
    ),
    // 学习分区：原生界面（不走 WebView），这里留空数组；
    // 词库和听力内容在 Learn 模块内部加载。
    SectionDef(
        prefix: "learn", label: "学习", selectorLabel: "学习",
        keepOneToast: "", addLabel: "",
        names: [], urls: []
    ),
    // 吃瓜分区：原生界面（不走 WebView），这里留空数组；
    // 头条/热榜/科技/国际内容在 News 模块内部加载。
    SectionDef(
        prefix: "news", label: "吃瓜", selectorLabel: "吃瓜",
        keepOneToast: "", addLabel: "",
        names: [], urls: []
    ),
    // 精选分区：原生界面（不走 WebView），这里留空数组；
    // 音乐/电影/综艺/电视剧内容在 Recommend 模块内部加载。
    SectionDef(
        prefix: "recommend", label: "精选", selectorLabel: "精选",
        keepOneToast: "", addLabel: "",
        names: [], urls: []
    ),
]

// MARK: - 收藏 / 历史 / 断点

/// 收藏的源：所属分区、源名、地址。
struct FavoriteSource: Codable, Equatable {
    let section: Int
    let name: String
    let url: String
}

/// 最近打开的源（追更提醒）：所属分区、源名、地址、打开时间（毫秒）。
struct RecentSource: Codable, Equatable {
    let section: Int
    let name: String
    let url: String
    let timeMillis: Int64
}

/// 断点续看：上次网页播视频的位置 / 时长（秒）+ 当时页面地址。
/// 位置和时长来自 UserDefaults last_pos / last_dur（单槽位，只记最近一次）。
struct LastWatch {
    let posSec: Float
    let durSec: Float
    let pageUrl: String

    /// 没看完：有时长且还剩 10 秒以上，或没时长但看了 5 秒以上。
    func isUnfinished() -> Bool {
        if durSec > 10 { return posSec < durSec - 10 } else { return posSec > 5 }
    }
}

/// 网格一格：分区名、副标题、分区专属色、所属分区。
/// 副标题由 AppStore 填成分区当前源数，如 "5 个源"。
struct HomeGridItem {
    let label: String
    let subtitle: String
    let accent: Color
    let section: Int
}

/// AI 精选一行：所属分区、分区名、当前源名、分区专属色。
struct AiPick {
    let section: Int
    let sectionLabel: String
    let sourceName: String
    let accent: Color
}

/// 随机盲盒抽到的片名：所属分区、标题（打开时在该分区当前源里搜它，出搜索结果）。
struct BlindPick {
    let section: Int
    let title: String
}

/// 原生播放器请求：点站内全屏才开播放器时传给视频模块。
/// nextPageURL 由模块 B 的 probeNextEpisode 异步补——B 完成探测后
/// 经 webEngine.onNativePlayerRequest 直接给 nativePlayerRequest
/// 赋值（不走单独的构造方法），这里只接收完整请求。
struct NativePlayerRequest: Identifiable {
    let id = UUID()
    let streamURL: String
    let pageURL: String
    let title: String
    let nextPageURL: String?
    let referer: String
}

// MARK: - 小工具（MainActivity / HomeUi 里的同名逻辑）

/// 两地址是否同一页：去尾斜杠比对。
func sameUrl(_ a: String?, _ b: String) -> Bool {
    guard let a = a, !a.isEmpty else { return false }
    func stripped(_ s: String) -> String {
        var s = s.trimmingCharacters(in: .whitespaces)
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
    return stripped(a) == stripped(b)
}

/// 两地址是否同一站（按 host 比，断点续看用来认“上次看的视频是哪个源的”）。
func sameHost(_ a: String, _ b: String) -> Bool {
    guard let ha = URL(string: a)?.host, let hb = URL(string: b)?.host else { return false }
    return ha == hb
}

/// 秒数 → mm:ss（只显示位置，没有时长不编比例）。
func formatMmSs(_ seconds: Float) -> String {
    let total = max(0, Int(seconds))
    return String(format: "%02d:%02d", total / 60, total % 60)
}

/// 左边缘右滑返回（B 跟手版）的去向（只判断，不执行）。
/// home = 切回主页（页面可全屏滑出，底下露主页）；
/// webBack / closeLayer = 页内后退或关一层（页面不离场，只橡皮筋跟一点）；
/// none = 主页（没有上一层，手势不响应）。
enum EdgeBackDestination {
    case none, home, webBack, closeLayer
}

// MARK: - AppStore

final class AppStore: ObservableObject {

    // ---- 模式与导航 ----
    @Published var mode: AppMode = .home
    /// 工具分区当前打开的工具详情（nil = 在工具列表）。放 AppStore 而不是
    /// ToolsHubView 的 @State，让顶栏返回（pressBack）和左滑返回也能
    /// 先关详情回列表，而不是直接回主页（2026-11-23 用户要求：工具里
    /// 按返回要回上一层）。
    @Published var selectedTool: ToolID?
    @Published var splashVisible = true
    /// 设置页（sheet）是否打开：UIKit 边缘手势（挂在 window 上，sheet 也能收到）
    /// 要靠它判断该不该响应，免得在设置页左滑时背后切了分区。
    @Published var settingsOpen = false
    @Published var errorVisible = false
    @Published var errorMessage = ""

    // ---- 源 ----
    /// 各分区当前源序号（内存态，不持久化，与安卓一致）。
    @Published var currentIndex: [Int] = [0, 0, 0, 0, 0, 0, 0, 0]
    /// 源下拉面板 / 添加源面板当前开在哪个分区（nil = 都没开），供模块 B 的
    /// WebSectionView 渲染面板用；pressBack 先关面板。
    @Published var panelSection: Int?
    @Published var addPanelSection: Int?
    @Published var addName = ""
    @Published var addUrl = ""

    // ---- 收藏与历史 ----
    @Published var favorites: [FavoriteSource] = []
    @Published var recent: [RecentSource] = []

    // ---- 跳回正在看的页面（2026-11-19 方案B） ----
    /// 各分区上次打开的实际页面标题（变了主卡自动刷新）。
    @Published var sectionLastTitles: [Int: String] = [:]
    /// 各分区上次打开的实际地址 / 离开时的纵向滚动位置（普通属性，进分区时命令式读）。
    var sectionLastURL: [Int: String] = [:]
    var sectionLastScrollY: [Int: Int] = [:]

    // ---- 氛围 / 换肤 ----
    @Published var ambienceIndex = 0
    @Published var skinIndex = 0
    @Published var ambienceLight = true
    /// 分区浏览也跟随氛围色（默认开）：分区栏底色 + 浏览区描边光晕。
    @Published var ambienceSectionFollow = true
    /// 网页也染上氛围色（默认关）：网页上盖一层很淡的氛围色罩，全屏视频时自动隐藏。
    @Published var ambiencePageTint = false

    /// 当前氛围色（氛围灯关了返回 .clear，各处光晕/描边共用，关了就自动隐身）。
    var ambienceColor: Color {
        ambienceLight ? (AMBIENCE_COLORS[safe: ambienceIndex]?.1 ?? CYAN) : .clear
    }

    /// 分区用的氛围色（氛围灯和分区跟随都开才有色，否则 .clear）。
    var sectionAmbienceColor: Color {
        (ambienceLight && ambienceSectionFollow)
            ? (AMBIENCE_COLORS[safe: ambienceIndex]?.1 ?? CYAN) : .clear
    }

    // ---- 全屏 ----
    @Published var mangaFullscreen = false
    @Published var gameFullscreen = false

    // ---- 原生分区回落网页版 ----
    /// 正在用 WebView 显示的原生分区（0 影视 / 1 漫画 / 2 小说 / 3 游戏）：
    /// 解析失败点“用网页版打开”、或深链/继续看带明确地址时进这个模式；
    /// 回主页或切回原生入口时清掉。
    @Published var webModeSections: Set<Int> = []

    // ---- 原生播放 ----
    @Published var nativePlayerRequest: NativePlayerRequest?

    // ---- 轻提示（安卓 Toast 的等价物：删除被拦 / 源已存在等，显示后自动消失） ----
    @Published var noticeMessage: String?

    // ---- 底部导航「首页」点按时让主页滚回顶部的请求计数 ----
    @Published var homeScrollToTopRequest = 0

    // ---- 首页分区顺序（长按换位置） ----
    /// 首页 8 个分区钮的显示顺序（存本地）；默认按用户 2026-11-19 图里
    /// 换好的样子：影视 / 音乐 / 小说 / 学习 / 漫画 / 游戏
    ///（漫画↔音乐上下换，游戏↔学习左右换）。
    @Published var homeOrder: [Int] = AppStore.defaultHomeOrder
    /// 长按进的“换位置”模式：true 时点分区钮是换位置而不是进分区。
    @Published var moveMode = false
    /// 换位置模式里已选中的分区（nil = 还没选）。
    @Published var moveSelected: Int?
    /// 长按触发的时间：松手那下点按要忽略（TiltCard 的点按判在 onEnded 里，
    /// 长按松手也会走到它），0.8 秒内不响应点按。
    private var moveModeActivatedAt: Date?

    static let defaultHomeOrder = [0, 4, 2, 5, 1, 3, 6, 7]

    // ---- 其它模块提供的引擎 / 控制器（合同类型，不由本模块定义） ----
    let webEngine = WebEngine()
    /// 美食分区状态（原生界面，城市招牌菜 + HowToCook 菜谱）。
    let food = FoodStore()
    /// 学习分区状态（原生界面，词库/打卡/复习/听力进度都存在本地）。
    let learn = LearnStore()
    /// 每日推荐分区状态（原生界面，电影/综艺/电视剧榜单都存在本地缓存）。
    let recommend = RecommendStore()
    /// 新闻分区状态（原生界面，头条/热榜/科技/国际内容都存在本地缓存）。
    let news = NewsStore()
    /// 影视分区状态（原生界面，6 个 macCMS JSON 源 + 千千/凡客，全原生播放）。
    let cinema = CinemaStore()
    /// 漫画分区状态（原生界面，浏览/详情/阅读器走 MangaStore 解析）。
    let manga = MangaStore()
    /// 小说分区状态（原生界面，浏览/详情/阅读器走 NovelStore 解析）。
    let novel = NovelStore()
    /// 游戏分区状态（原生界面，游戏列表走 GameStore 解析，游戏本身走全屏 WebView）。
    let game = GameStore()

    // ---- 内部状态 ----
    /// 加载失败标志（onPageFinished 里决定是否关错误页）。
    private var loadFailed = false

    private var cancellables = Set<AnyCancellable>()
    /// 退后台通知观察者（记网页滚动位置用，AppStore 跟 App 同寿命）。
    private var backgroundObserver: NSObjectProtocol?
    private let defaults = UserDefaults.standard

    init() {
        loadFavorites()
        loadRecent()
        loadSectionLastPages()
        loadAmbience()
        loadHomeOrder()
        // 子引擎的状态变化也要让订阅 AppStore 的视图刷新
        //（WebEngine 是 ObservableObject；FoodStore 自己的视图直接订阅它）。
        webEngine.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        // 网页分区滚动位置落盘：退后台时立即记一次（App 被杀后恢复用，
        // 只靠切分区时记的话，读一半退后台再被杀就丢了）；滚动停 1 秒
        // 也记一次，读一半被杀也能回到最近位置（2026-11-24 小说进度修法）。
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.rememberSectionPosition()
        }
        webEngine.$scrollY
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.rememberSectionPosition() }
            .store(in: &cancellables)
        // WebEngine 的回调由 AppStore 在 init 里接上（不要在这里调 webEngine.load）。
        webEngine.onPageFinished = { [weak self] url, title in
            self?.handlePageFinished(url: url, title: title)
        }
        webEngine.onLoadError = { [weak self] url, error in
            self?.handleLoadError(url: url, error: error)
        }
        webEngine.onNativePlayerRequest = { [weak self] request in
            self?.nativePlayerRequest = request
        }
        // 自动登录是否允许：MoonTV 登录页出现时自动填密码提交
        //（url 含 /login 且是影视站；密码本身在模块 B 的 WebJS 里引用 Secrets）。
        webEngine.autoLoginAllowed = { [weak self] url in
            guard let self = self else { return false }
            return url.contains("/login") && self.isVideoUrl(url)
        }
        // 当前是不是影视分区（模块 B 的原生播放门控用）。
        webEngine.isMovieSection = { [weak self] in
            self?.mode == .movie
        }
    }

    deinit {
        if let observer = backgroundObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - 分区序号 ↔ mode

    /// 分区序号 ↔ mode 的映射：0-3 影视/漫画/小说/游戏 → mode 1-4；
    /// 4 音乐 → mode 7；5 学习 → mode 8；6 新闻 → mode 9；7 每日推荐 → mode 10。
    /// 不能按 section+1 算——5/6 是收藏/历史，会撞号。
    static func mode(forSection section: Int) -> AppMode {
        switch section {
        case 0: return .movie
        case 1: return .manga
        case 2: return .novel
        case 3: return .game
        case 4: return .food
        case 5: return .learn
        case 6: return .news
        case 7: return .recommend
        default: return .learn
        }
    }

    static func section(forMode mode: AppMode) -> Int {
        switch mode {
        case .movie: return 0
        case .manga: return 1
        case .novel: return 2
        case .game: return 3
        case .food: return 4
        case .learn: return 5
        case .news: return 6
        case .recommend: return 7
        default: return 0
        }
    }

    /// 是否在主导航页（首页/收藏/历史/我的/工具）：这些页不显示 WebView。
    var isMainTab: Bool {
        mode == .home || mode == .favorites || mode == .history || mode == .mine || mode == .tools
    }

    /// 顶栏是否可见：漫画/游戏全屏时藏。
    var topBarVisible: Bool { !mangaFullscreen && !gameFullscreen }

    /// 顶栏标题。
    var titleText: String {
        switch mode {
        case .home: return "Free"
        case .favorites: return "收藏"
        case .history: return "历史"
        case .mine: return "我的"
        case .tools: return "工具"
        case .food: return "美食"
        default:
            let section = AppStore.section(forMode: mode)
            let def = sectionDefs[section]
            // 原生模式：标题只显示分区名，不带源名（源在原生界面内部切换）。
            if section <= 3 && !webModeSections.contains(section) { return def.label }
            let list = sources(for: section)
            let idx = currentSourceIndex(for: section, size: list.count)
            let name = list.isEmpty ? "" : list[idx].name
            // 音乐分区删掉三个旧源后没有源名，只显示分区名（不留“音乐 · ”）。
            if name.isEmpty { return def.label }
            return def.label + " · " + name
        }
    }

    // MARK: - 源

    /// 分区定义（模块 B 的 WebSectionView 用 store.sectionDef(section) 取）。
    func sectionDef(_ section: Int) -> SectionDef {
        guard section >= 0 && section < sectionDefs.count else { return sectionDefs[0] }
        return sectionDefs[section]
    }

    /// 内置源（跳过已删 mask 位）+ 自定义源。
    func sources(for section: Int) -> [SourceItem] {
        guard section >= 0 && section < sectionDefs.count else { return [] }
        let def = sectionDefs[section]
        var list: [SourceItem] = []
        let mask = defaults.integer(forKey: def.prefix + "_deleted_mask")
        for i in def.names.indices {
            if (mask & (1 << i)) == 0 {
                list.append(SourceItem(name: def.names[i], url: def.urls[i], isCustom: false, builtinIndex: i, customIndex: -1))
            }
        }
        let count = defaults.integer(forKey: def.prefix + "_custom_count")
        for i in 0..<count {
            let name = defaults.string(forKey: def.prefix + "_custom_\(i)_name") ?? ""
            let url = defaults.string(forKey: def.prefix + "_custom_\(i)_url") ?? ""
            if !url.isEmpty {
                list.append(SourceItem(name: name.isEmpty ? url : name, url: url, isCustom: true, builtinIndex: -1, customIndex: i))
            }
        }
        return list
    }

    /// 纯读的当前源序号（带钳制，不写回；模块 B 的 WebSectionView 用单参数版）。
    func currentSourceIndex(for section: Int) -> Int {
        currentSourceIndex(for: section, size: sources(for: section).count)
    }

    /// 纯读的当前源序号（带钳制，不写回）。
    func currentSourceIndex(for section: Int, size: Int) -> Int {
        if size == 0 { return 0 }
        guard section >= 0 && section < currentIndex.count else { return 0 }
        return min(max(currentIndex[section], 0), size - 1)
    }

    /// 当前源的加载地址（空列表时返回空串，不抛异常）。
    func currentSourceURL(for section: Int) -> String {
        let list = sources(for: section)
        if list.isEmpty { return "" }
        return list[currentSourceIndex(for: section, size: list.count)].url
    }

    /// 地址对应的源名：内置/自定义源里找得到就用源名，找不到用 host。
    func sourceNameFor(section: Int, url: String) -> String {
        if let found = sources(for: section).first(where: { $0.url == url }) { return found.name }
        return URL(string: url)?.host ?? url
    }

    /// 删除一个源：至少保留 1 个，否则不删并提示；删当前源时序号回退。
    /// 模块 B 的 WebSectionView 用 deleteSource(section:index:) 调用，这里转发。
    func deleteSource(section: Int, index: Int) {
        deleteSource(section: section, position: index)
    }

    func deleteSource(section: Int, position: Int) {
        let def = sectionDefs[section]
        let list = sources(for: section)
        guard position >= 0 && position < list.count else { return }
        if list.count <= 1 {
            showNotice(def.keepOneToast)
            return
        }
        let s = list[position]
        let wasCurrent = (position == currentIndex[section])
        if s.isCustom {
            let count = defaults.integer(forKey: def.prefix + "_custom_count")
            for i in s.customIndex..<(count - 1) {
                defaults.set(defaults.string(forKey: def.prefix + "_custom_\(i + 1)_name") ?? "", forKey: def.prefix + "_custom_\(i)_name")
                defaults.set(defaults.string(forKey: def.prefix + "_custom_\(i + 1)_url") ?? "", forKey: def.prefix + "_custom_\(i + 1)_url")
            }
            defaults.set(count - 1, forKey: def.prefix + "_custom_count")
        } else {
            let mask = defaults.integer(forKey: def.prefix + "_deleted_mask")
            defaults.set(mask | (1 << s.builtinIndex), forKey: def.prefix + "_deleted_mask")
        }
        if currentIndex[section] > position { currentIndex[section] -= 1 }
        let newSize = sources(for: section).count
        currentIndex[section] = max(0, min(currentIndex[section], newSize - 1))
        if wasCurrent {
            loadSection(currentSourceURL(for: section))
        }
    }

    /// 保存一个自定义源：校验非空、去重、超 6 个不加。
    func saveCustomSource(section: Int, name: String, url: String) {
        let def = sectionDefs[section]
        var urlValue = url.trimmingCharacters(in: .whitespaces)
        let nameValue = name.trimmingCharacters(in: .whitespaces)
        if urlValue.isEmpty {
            showNotice("请填写网址")
            return
        }
        if !urlValue.contains("://") { urlValue = "https://" + urlValue }
        if !urlValue.contains(".") {
            showNotice("网址不对，请检查")
            return
        }
        let count = defaults.integer(forKey: def.prefix + "_custom_count")
        if count >= 6 {
            showNotice("最多添加 6 个自定义源")
            return
        }
        // 同一个地址原来能重复加好几次；保存前先查重（去协议头、去末尾斜杠、
        // 去查询串后比，http/https 算同一个）。
        let normUrl = normalizedURL(urlValue)
        if sources(for: section).contains(where: { normalizedURL($0.url) == normUrl }) {
            showNotice("这个源已经添加过了")
            return
        }
        let finalName: String
        if !nameValue.isEmpty {
            finalName = nameValue
        } else {
            finalName = URL(string: urlValue)?.host ?? urlValue
        }
        defaults.set(finalName, forKey: def.prefix + "_custom_\(count)_name")
        defaults.set(urlValue, forKey: def.prefix + "_custom_\(count)_url")
        defaults.set(count + 1, forKey: def.prefix + "_custom_count")
        addName = ""
        addUrl = ""
        addPanelSection = nil
    }

    private func normalizedURL(_ url: String) -> String {
        var s = url.trimmingCharacters(in: .whitespaces)
        while s.hasSuffix("/") { s.removeLast() }
        if let q = s.firstIndex(of: "?") { s = String(s[..<q]) }
        if let h = s.firstIndex(of: "#") { s = String(s[..<h]) }
        if let range = s.range(of: "://") { s = String(s[range.upperBound...]) }
        return s.lowercased()
    }

    // MARK: - 收藏 / 历史

    private func loadFavorites() {
        favorites = parseFavorites(defaults.string(forKey: "favorites") ?? "")
    }

    private func parseFavorites(_ raw: String) -> [FavoriteSource] {
        guard !raw.isEmpty else { return [] }
        return raw.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "|", omittingEmptySubsequences: false)
            guard parts.count >= 3, let section = Int(parts[0]), section >= 0 && section <= 4 else { return nil }
            return FavoriteSource(section: section, name: String(parts[1]), url: String(parts[2]))
        }
    }

    private func persistFavorites() {
        defaults.set(favorites.map { "\($0.section)|\($0.name)|\($0.url)" }.joined(separator: "\n"), forKey: "favorites")
    }

    /// 收藏/取消收藏一个源（源下拉 ★、收藏页 ★ 共用）。上限 50，超了不加。
    /// 模块 B 的 WebSectionView 用 toggleFavorite(section:source:) 调用，这里转发。
    func toggleFavorite(section: Int, source: SourceItem) {
        toggleFavorite(section: section, name: source.name, url: source.url)
    }

    /// 该源是否已收藏（模块 B 的 WebSectionView 画 ★ / ☆ 用）。
    func isFavorite(section: Int, source: SourceItem) -> Bool {
        favorites.contains { $0.section == section && $0.url == source.url }
    }

    func toggleFavorite(section: Int, name: String, url: String) {
        var list = favorites
        if let existing = list.firstIndex(where: { $0.section == section && $0.url == url }) {
            list.remove(at: existing)
        } else {
            if list.count >= 50 {
                showNotice("收藏已满 50 个")
                return
            }
            list.insert(FavoriteSource(section: section, name: name, url: url), at: 0)
        }
        favorites = list
        persistFavorites()
    }

    private func loadRecent() {
        recent = parseRecent(defaults.string(forKey: "recent_sources") ?? "")
    }

    private func parseRecent(_ raw: String) -> [RecentSource] {
        guard !raw.isEmpty else { return [] }
        return raw.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "|", omittingEmptySubsequences: false)
            guard parts.count >= 4, let section = Int(parts[0]), section >= 0 && section <= 4,
                  let time = Int64(parts[3]) else { return nil }
            return RecentSource(section: section, name: String(parts[1]), url: String(parts[2]), timeMillis: time)
        }
    }

    private func persistRecent() {
        defaults.set(recent.map { "\($0.section)|\($0.name)|\($0.url)|\($0.timeMillis)" }.joined(separator: "\n"), forKey: "recent_sources")
    }

    /// 最近打开的源：最多 20 条，去重放首位。
    /// 只在用户主动进分区（enterSection）和换源时记，恢复/旋转不记。
    func recordRecent(section: Int, url: String) {
        let name = sourceNameFor(section: section, url: url)
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let updated = ([RecentSource(section: section, name: name, url: url, timeMillis: now)] + recent.filter { $0.url != url }).prefix(20)
        recent = Array(updated)
        persistRecent()
    }

    /// 清空历史（历史页的「清空」按钮）。
    func clearHistory() {
        recent = []
        defaults.set("", forKey: "recent_sources")
    }

    // MARK: - 跳回正在看的页面（方案B）

    /// 把某分区上次打开的实际页面（地址 + 标题 + 滚动位置）存到本地，
    /// App 被杀掉也能跳回。标题空、或就是地址本身时不存（这时还要清掉
    /// 该分区旧标题）；saveScroll=false 时不写滚动位置（onPageFinished
    /// 刚加载完一般是 0，写了会把离开时记的位置冲掉）。值没变时不写。
    func saveSectionLastPage(section: Int, url: String?, title: String?, scrollY: Int, saveScroll: Bool = true) {
        guard section >= 0 && section <= 5, let url = url, !url.isEmpty else { return }
        if sectionLastURL[section] != url {
            sectionLastURL[section] = url
            defaults.set(url, forKey: "section_last_url_\(section)")
        }
        if saveScroll {
            if sectionLastScrollY[section] != scrollY {
                sectionLastScrollY[section] = scrollY
                defaults.set(scrollY, forKey: "section_last_scroll_\(section)")
            }
        }
        let t = (title ?? "").trimmingCharacters(in: .whitespaces)
        if !t.isEmpty && t != url {
            if sectionLastTitles[section] != t {
                sectionLastTitles[section] = t
                defaults.set(t, forKey: "section_last_title_\(section)")
            }
        } else {
            if sectionLastTitles.removeValue(forKey: section) != nil {
                defaults.removeObject(forKey: "section_last_title_\(section)")
            }
        }
    }

    /// 启动时把本地存的各分区上次页面读回内存（App 被杀掉也能跳回）。
    /// 2026-11-19 星座/宠物/塔罗删除：旧 5/6/7 号键（星座运势/宠物治愈/
    /// 塔罗的上次页面）先清掉再读——5 号现在是学习（原生页，不用这组键），
    /// 旧星座地址留下来会脏掉主卡“继续看”。
    func loadSectionLastPages() {
        for section in 5...7 {
            defaults.removeObject(forKey: "section_last_url_\(section)")
            defaults.removeObject(forKey: "section_last_title_\(section)")
            defaults.removeObject(forKey: "section_last_scroll_\(section)")
        }
        for section in 0...4 {
            let url = defaults.string(forKey: "section_last_url_\(section)") ?? ""
            if !url.isEmpty { sectionLastURL[section] = url }
            let title = defaults.string(forKey: "section_last_title_\(section)") ?? ""
            if !title.isEmpty { sectionLastTitles[section] = title }
            let y = defaults.integer(forKey: "section_last_scroll_\(section)")
            if y > 0 { sectionLastScrollY[section] = y }
        }
    }

    // MARK: - 氛围 / 换肤

    private func loadAmbience() {
        ambienceIndex = defaults.integer(forKey: "ambience_color").coerceIn(0, AMBIENCE_COLORS.count - 1)
        skinIndex = defaults.integer(forKey: "skin").coerceIn(0, SKIN_NAMES.count - 1)
        ambienceLight = defaults.object(forKey: "ambience_light") == nil ? true : defaults.bool(forKey: "ambience_light")
        ambienceSectionFollow = defaults.object(forKey: "ambience_section_follow") == nil ? true : defaults.bool(forKey: "ambience_section_follow")
        ambiencePageTint = defaults.object(forKey: "ambience_page_tint") == nil ? false : defaults.bool(forKey: "ambience_page_tint")
        syncAmbienceTint()
    }

    func setAmbienceIndex(_ index: Int) {
        ambienceIndex = index.coerceIn(0, AMBIENCE_COLORS.count - 1)
        defaults.set(ambienceIndex, forKey: "ambience_color")
        syncAmbienceTint()
    }

    func setSkinIndex(_ index: Int) {
        skinIndex = index.coerceIn(0, SKIN_NAMES.count - 1)
        defaults.set(skinIndex, forKey: "skin")
    }

    func setAmbienceLight(_ on: Bool) {
        ambienceLight = on
        defaults.set(on, forKey: "ambience_light")
        syncAmbienceTint()
    }

    func setAmbienceSectionFollow(_ on: Bool) {
        ambienceSectionFollow = on
        defaults.set(on, forKey: "ambience_section_follow")
        syncAmbienceTint()
    }

    func setAmbiencePageTint(_ on: Bool) {
        ambiencePageTint = on
        defaults.set(on, forKey: "ambience_page_tint")
        syncAmbienceTint()
    }

    /// 把当前氛围色染色状态同步给 WebEngine：换色/开关变化时立即更新当前页的
    /// 色罩；每页加载完 WebEngine 也会按这里存的状态重上色。
    private func syncAmbienceTint() {
        let enabled = ambienceLight && ambienceSectionFollow && ambiencePageTint
        webEngine.ambienceTintEnabled = enabled
        webEngine.ambienceTintHex = AMBIENCE_HEX[safe: ambienceIndex] ?? "#00E5FF"
        webEngine.applyAmbienceTintNow()
    }

    // MARK: - 分区进入 / 切换

    /// 离开分区前记下该分区的实际地址和滚动位置（切回来恢复用）。
    /// 主导航页不记——WebView 藏起来了，位置没意义。
    /// 美食分区不记——不走 WebView，webEngine 的地址是进美食前最后那个网页的
    /// 旧地址，记了会把美食分区（section 4）的“上次页面”写脏。
    /// 学习分区（section 5）同理，不记。
    private func rememberSectionPosition() {
        if isMainTab || mode == .food || mode == .learn { return }
        let section = AppStore.section(forMode: mode)
        guard section >= 0 && section <= 5 else { return }
        // 原生模式的 0-3 分区：WebView 没在显示，存它的地址会写脏“上次页面”。
        if section <= 3 && !webModeSections.contains(section) { return }
        saveSectionLastPage(
            section: section,
            url: webEngine.currentURL,
            title: webEngine.pageTitle,
            scrollY: webEngine.scrollY
        )
    }

    /// 点卡片/圆点/深链进入分区；urlOverride 非空时直接打开该地址（深链用）。
    /// restoreLastPage=true 时（主卡“继续看”点按）：从首页进来也恢复该分区
    /// 上次打开的实际页面（漫画章节/小说章节/影视播放页），并滚回原位置。
    func enterSection(_ section: Int, urlOverride: String?, restoreLastPage: Bool = false) {
        rememberSectionPosition()
        if mangaFullscreen { exitMangaFullscreen() }
        if gameFullscreen && section != 3 { exitGameFullscreen() }
        let wasMainTab = isMainTab
        mode = AppStore.mode(forSection: section)
        hideAllPanels()
        // 美食分区：原生界面，不走 WebView、不加载源地址；同样先停掉
        // 网页里可能在播的视频。
        if section == 4 {
            webEngine.pauseAllVideos()
            return
        }
        // 学习分区：原生界面，不走 WebView、不加载源地址；同样先停掉
        // 网页里可能在播的视频。
        if section == 5 {
            webEngine.pauseAllVideos()
            return
        }
        // 新闻分区 / 每日推荐分区：原生界面，不走 WebView、不加载源地址；
        // 同样先停掉网页里可能在播的视频。
        if section == 6 || section == 7 {
            webEngine.pauseAllVideos()
            return
        }
        // 原生网页分区（0-3）：有明确地址（深链/继续看/追更）走网页版，
        // 否则走原生界面（不碰 WebView，只停掉可能在播的视频）。
        if section <= 3 {
            // 影视分区全原生：任何入口（首页 / 盲盒 / 深链 / 搜索）都进原生界面，
            // 不再回落到 WebView。带关键词的入口转成原生搜索。
            if section == 0 {
                webModeSections.remove(0)
                webEngine.pauseAllVideos()
                if let keyword = Self.searchKeyword(from: urlOverride) {
                    cinema.searchText = keyword
                }
                AppLog.log("进分区 section=0 原生")
                return
            }
            if urlOverride != nil || restoreLastPage {
                let url = urlOverride ?? sectionLastURL[section] ?? currentSourceURL(for: section)
                guard !url.isEmpty else { return }
                let restoreY = (urlOverride == nil && restoreLastPage) ? (sectionLastScrollY[section] ?? 0) : 0
                enterWebMode(section: section, url: url, restoreScrollY: restoreY)
                return
            }
            webModeSections.remove(section)
            webEngine.pauseAllVideos()
            AppLog.log("进分区 section=\(section) 原生")
            let homeURL = currentSourceURL(for: section)
            if !homeURL.isEmpty { recordRecent(section: section, url: homeURL) }
            return
        }
        // 回分区页，恢复 WebView JS 定时器（进主导航页时 pauseTimers() 停掉了）。
        webEngine.resumeTimers()
        // 位置记忆：从别的分区切过来时，恢复该分区上次打开的实际地址
        //（漫画章节/小说章节/影视播放页都走这个机制，不回源首页）；
        // 从首页/收藏/历史进来：小说也恢复上次页面（2026-11-24 用户报
        // “退出再回去又是第一页”，就是这里每次强制回源首页），影视/
        // 漫画/游戏仍进源首页；深链/追更/搜索带了明确地址时以明确地址
        // 为准。主卡点按带 restoreLastPage，从首页进来也恢复。
        let restoredUrl: String? = (restoreLastPage || !wasMainTab || section == 2) ? sectionLastURL[section] : nil
        let url = urlOverride ?? restoredUrl ?? currentSourceURL(for: section)
        guard !url.isEmpty else { return }
        recordRecent(section: section, url: url)
        // 切分区提速：WebView 已经是这个地址就不重新加载；
        // 2 分钟内刚加载过同一地址，切回时走缓存不走网络
        if !sameUrl(webEngine.currentURL, url) {
            sectionLastURL[section] = url
            // 恢复的是上次地址才滚回原位置；新开的地址（源首页/深链/搜索）
            // 不恢复，留在顶部。没记到上次地址时也不滚。
            // 滚动恢复由 WebEngine.load(url, restoreScrollY:) 内部执行
            //（加载完 300ms 后、URL 没变才滚），这里只传值。
            let restoreY = (urlOverride == nil && restoredUrl != nil) ? (sectionLastScrollY[section] ?? 0) : 0
            loadSection(url, restoreScrollY: restoreY)
        }
    }

    private func loadSection(_ url: String, restoreScrollY: Int = 0) {
        guard !url.isEmpty else { return }
        hideError()
        webEngine.load(url, restoreScrollY: restoreScrollY)
    }

    /// 从搜索地址里抠关键词（影视分区原生搜索用）：
    /// 认 wd= / q= / search= / keywords= 四个参数名，都取不到返回 nil。
    static func searchKeyword(from urlString: String?) -> String? {
        guard let urlString = urlString,
              let url = URL(string: urlString),
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = comps.queryItems else { return nil }
        let keys = ["wd", "q", "search", "keywords"]
        for key in keys {
            if let value = items.first(where: { $0.name == key })?.value {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    /// 随机盲盒搜标题：抽到的片名直接在该分区当前源里搜，出搜索结果（成品），
    /// 而不是只打开源首页再让用户自己搜。
    func openBlindSearch(section: Int, title: String) {
        // 影视分区全原生：直接把关键词塞进原生搜索框，不走 URL 那套。
        if section == 0 {
            cinema.searchText = title
            enterSection(0, urlOverride: nil)
            return
        }
        let base = currentSourceURL(for: section)
        guard let baseURL = URL(string: base), let host = baseURL.host else {
            enterSection(section, urlOverride: searchURL(for: base, host: "", title: title))
            return
        }
        let origin = "\(baseURL.scheme ?? "https")://\(host)"
        enterSection(section, urlOverride: searchURL(for: origin, host: host, title: title))
    }

    /// 各站搜索地址（实测）：MoonTV /search?q=；注视影视 /filter?search=；
    /// 影视分区现在全原生（不走这里）；这里只服务漫画/小说/游戏等网页分区。
    /// 未知站用最常见的 /search?q=，搜不出来再单独加。
    func searchURL(for origin: String, host: String, title: String) -> String {
        let q = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? title
        let base = origin.trimmingCharacters(in: CharacterSet(charactersIn: "/").union(.whitespaces))
        if host.contains("gazes.top") { return "\(base)/filter?search=\(q)" }
        return "\(base)/search?q=\(q)"
    }

    func showHome() { showMainTab(.home) }

    /// 进收藏页（底部导航），同 showHome。
    func showFavorites() { showMainTab(.favorites) }

    /// 进历史页（底部导航），同 showHome。
    func showHistory() { showMainTab(.history) }

    /// 进我的页（底部导航），同 showHome。
    func showMine() { showMainTab(.mine) }

    /// 进工具页（底部导航），同 showHome。
    /// 每次进工具页都回到工具列表（之前打开的工具详情不保留）。
    func showTools() {
        selectedTool = nil
        showMainTab(.tools)
    }

    /// 进主导航页（首页/收藏/历史/我的）。
    /// 先暂停正在播的视频：WebView 只是藏起来，不暂停的话视频还在后台继续放，
    /// 声音一直响。再停掉 WebView 全部 JS 定时器；回分区页时 resumeTimers() 恢复。
    /// 首页是原生网格，不加载网页，不会触发 onPageFinished；启动画面必须
    /// 在这里就关掉，否则会一直盖着首页。
    private func showMainTab(_ tabMode: AppMode) {
        rememberSectionPosition()
        webEngine.pauseAllVideos()
        webEngine.pauseTimers()
        mode = tabMode
        // 回主导航页时清掉各分区的网页版标志，下次进分区默认走原生界面。
        webModeSections.removeAll()
        hideSplash()
        if mangaFullscreen { exitMangaFullscreen() }
        if gameFullscreen { exitGameFullscreen() }
        hideAllPanels()
    }

    func hideAllPanels() {
        panelSection = nil
        addPanelSection = nil
    }

    func togglePanel(section: Int) {
        if panelSection == section {
            panelSection = nil
            return
        }
        panelSection = section
        addPanelSection = nil
    }

    /// 源下拉里点一个源：切源并打开新源首页（切源不再搜上一个源正在播的视频）。
    /// 模块 B 的 WebSectionView 用 selectSource(section:index:) 调用。
    func selectSource(section: Int, index: Int) {
        let list = sources(for: section)
        guard index >= 0 && index < list.count else { return }
        currentIndex[section] = index
        panelSection = nil
        let url = currentSourceURL(for: section)
        recordRecent(section: section, url: url)
        loadSection(url)
    }

    // MARK: - 原生分区与网页版回落

    /// 某原生分区进网页版（解析失败点“用网页版打开”、深链/继续看带明确地址）：
    /// 记标志、切模式、在共享 WebView 里打开该地址。
    func enterWebMode(section: Int, url: String, restoreScrollY: Int = 0) {
        guard !url.isEmpty else { return }
        AppLog.log("进网页版 section=\(section) url=\(url)")
        webModeSections.insert(section)
        mode = AppStore.mode(forSection: section)
        hideAllPanels()
        webEngine.resumeTimers()
        recordRecent(section: section, url: url)
        // 同步源指示器：按打开的地址算出所属源，否则指示器还停在旧源上
        //（搜漫画开网页版时指示器仍显示旧源的根因，2026-11-29 修）。
        currentIndex[section] = findSourceIndex(section: section, url: url)
        if !sameUrl(webEngine.currentURL, url) {
            sectionLastURL[section] = url
            loadSection(url, restoreScrollY: restoreScrollY)
        }
    }

    /// 某原生分区退出网页版（回原生界面）。
    func exitWebMode(section: Int) {
        AppLog.log("出网页版 section=\(section)")
        webModeSections.remove(section)
    }

    /// 游戏点按：游戏本身只能在 WebView 里跑，进网页版全屏开游戏。
    func playGame(url: String, title: String) {
        AppLog.log("开游戏 url=\(url) title=\(title)")
        enterWebMode(section: 3, url: url)
    }

    /// 原生分区系统返回键：退内层（阅读器→详情→列表），退了一层返回 true。
    func nativeGoBack(for section: Int) -> Bool {
        switch section {
        case 0: return cinema.goBack()
        case 1: return manga.goBack()
        case 2: return novel.goBack()
        case 3: return game.goBack()
        default: return false
        }
    }

    /// 原生分区是否还有内层可退（左滑返回预判用）。
    func nativeCanGoBack(for section: Int) -> Bool {
        switch section {
        case 0: return cinema.canGoBack
        case 1: return manga.canGoBack
        case 2: return novel.canGoBack
        case 3: return game.canGoBack
        default: return false
        }
    }

    /// WebView 按返回会不会退到别的分区去。
    /// 四个分区共用一个 WebView，进分区会把上个分区的地址压进历史栈；
    /// 不拦的话，在影视页左滑会退回小说站（2026-11-29 用户报：影视/漫画/
    /// 游戏左滑都回到了小说页面）。只拦“上一页是别的分区源站”这种情况，
    /// 站内正常后退（同站不同页、站外链接）不受影响。
    func webBackIsOtherSection(_ section: Int) -> Bool {
        guard let backURL = webEngine.backItemURL, !backURL.isEmpty else { return false }
        guard let backHost = URL(string: backURL)?.host else { return false }
        for other in 0...3 where other != section {
            let hosts = sources(for: other).compactMap { URL(string: $0.url)?.host }
            if hosts.contains(backHost) {
                AppLog.log("拦截跨分区后退 section=\(section) backURL=\(backURL)")
                return true
            }
        }
        return false
    }

    // MARK: - 返回键（照 onBackPressed 的顺序）

    /// iOS 没有退出 Activity 的概念：主页时若 WebView 能后退则后退，否则什么都不做。
    func pressBack() {
        if mode == .manga && mangaFullscreen {
            exitMangaFullscreen()
            return
        }
        if mode == .manga {
            if panelSection == 1 || addPanelSection == 1 {
                hideAllPanels()
                return
            }
        }
        if mode == .game && gameFullscreen {
            exitGameFullscreen()
            return
        }
        if mode == .game {
            if panelSection == 3 || addPanelSection == 3 {
                hideAllPanels()
                return
            }
        }
        if mode == .movie {
            if panelSection == 0 || addPanelSection == 0 {
                hideAllPanels()
                return
            }
        }
        if mode == .novel {
            if panelSection == 2 || addPanelSection == 2 {
                hideAllPanels()
                return
            }
        }
        // 工具分区：打开了某个工具详情时，先关详情回工具列表，不直接回主页
        //（2026-11-23 用户报：工具里按返回直接回了主页，应该先回上一层）。
        if mode == .tools && selectedTool != nil {
            selectedTool = nil
            return
        }
        // 收藏/历史/我的/美食/学习/新闻/每日推荐/工具页：直接回主页，不碰 WebView（WebView 是藏着的，
        // 不能在这里 goBack，否则会在看不见的页面里后退）。
        if mode == .favorites || mode == .history || mode == .mine || mode == .food || mode == .learn || mode == .news || mode == .recommend || mode == .tools {
            AppLog.log("返回：回主页 mode=\(mode)")
            showHome()
            return
        }
        // 原生网页分区（影视/漫画/小说/游戏）：网页版先走 WebView 后退，
        // 退完回原生界面；原生版先退内层（阅读器→详情→列表），退完回主页。
        if mode == .movie || mode == .manga || mode == .novel || mode == .game {
            let section = AppStore.section(forMode: mode)
            if webModeSections.contains(section) {
                // 上一页是别的分区的站：不退 WebView，直接回原生界面
                //（否则影视页左滑会退回小说站）。
                if webBackIsOtherSection(section) {
                    AppLog.log("返回：跨分区拦截，出网页版 section=\(section)")
                    exitWebMode(section: section)
                    return
                }
                if webEngine.goBack() {
                    AppLog.log("返回：网页后退 section=\(section)")
                    return
                }
                AppLog.log("返回：出网页版 section=\(section)")
                exitWebMode(section: section)
                return
            }
            if nativeGoBack(for: section) {
                AppLog.log("返回：原生退一层 section=\(section)")
                return
            }
            AppLog.log("返回：回主页 section=\(section) 原生")
            showHome()
            return
        }
        if mode != .home {
            if webEngine.goBack() { return }
            showHome()
            return
        }
        if webEngine.goBack() { return }
        // 主页且 WebView 不能后退：什么都不做（iOS 没有退出 Activity 的概念）。
    }

    /// 预判 pressBack() 会做什么（只读状态，不改任何东西；左边缘右滑手势用）。
    /// 判断顺序与 pressBack() 完全一致，改 pressBack 时这里要同步改。
    func edgeBackDestination() -> EdgeBackDestination {
        if mode == .home { return .none }
        if mode == .manga && mangaFullscreen { return .closeLayer }
        if mode == .manga && (panelSection == 1 || addPanelSection == 1) { return .closeLayer }
        if mode == .game && gameFullscreen { return .closeLayer }
        if mode == .game && (panelSection == 3 || addPanelSection == 3) { return .closeLayer }
        if mode == .movie && (panelSection == 0 || addPanelSection == 0) { return .closeLayer }
        if mode == .novel && (panelSection == 2 || addPanelSection == 2) { return .closeLayer }
        // 工具详情打开时：先关一层回工具列表（橡皮筋跟手，松手关详情）。
        if mode == .tools && selectedTool != nil { return .closeLayer }
        // 收藏 / 历史 / 我的 / 美食 / 学习 / 吃瓜 / 精选 / 工具（列表页）：直接回主页，不碰 WebView。
        if mode == .favorites || mode == .history || mode == .mine
            || mode == .food || mode == .learn || mode == .news || mode == .recommend || mode == .tools {
            return .home
        }
        // 原生网页分区：网页版能后退先网页后退，否则回原生界面；
        // 原生版有内层可退时只关一层，否则回主页。
        if mode == .movie || mode == .manga || mode == .novel || mode == .game {
            let section = AppStore.section(forMode: mode)
            if webModeSections.contains(section) {
                // 上一页是别的分区的站：预判为关一层（回原生界面），
                // 不走 WebView 后退（否则影视页左滑会退回小说站）。
                if webBackIsOtherSection(section) { return .closeLayer }
                if webEngine.canGoBack { return .webBack }
                return .closeLayer
            }
            if nativeCanGoBack(for: section) { return .closeLayer }
            return .home
        }
        // 网页分区：能后退先网页后退，否则回主页。
        if webEngine.canGoBack { return .webBack }
        return .home
    }

    // MARK: - 全屏

    /// 漫画仅章节页全屏（/chapter 或 /read/）。
    func isReadingUrl(_ url: String?) -> Bool {
        guard let url = url else { return false }
        return url.contains("/chapter") || url.contains("/read/")
    }

    /// 游戏是否正在玩（不是在浏览列表页）：地址比游戏源首页更深才算在玩。
    func isGamePlayingUrl(_ url: String) -> Bool {
        if !isGameUrl(url) { return false }
        var u = url
        if let hash = u.firstIndex(of: "#") { u = String(u[..<hash]) }
        if let q = u.firstIndex(of: "?") { u = String(u[..<q]) }
        u = u.trimmingCharacters(in: .whitespaces)
        while u.hasSuffix("/") { u.removeLast() }
        // 任一游戏源的首页地址都是列表页，不算在玩。
        let homes = sources(for: 3).map { (s: SourceItem) -> String in
            var h = s.url.trimmingCharacters(in: .whitespaces)
            while h.hasSuffix("/") { h.removeLast() }
            return h
        }
        if homes.contains(u) { return false }
        return true
    }

    func enterMangaFullscreen() {
        if mangaFullscreen { return }
        mangaFullscreen = true
    }

    func exitMangaFullscreen() {
        if !mangaFullscreen { return }
        mangaFullscreen = false
    }

    func enterGameFullscreen() {
        if gameFullscreen { return }
        gameFullscreen = true
    }

    func exitGameFullscreen() {
        if !gameFullscreen { return }
        gameFullscreen = false
    }

    // MARK: - 页面回调（WebEngine 接到 AppStore）

    private func handlePageFinished(url: String, title: String?) {
        AppLog.log("网页加载完 url=\(url)")
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.hideSplash()
            if !self.loadFailed { self.hideError() }
            // 分区浏览位置记忆：记下当前分区实际打开的地址。
            // 滚动恢复由 WebEngine.load(url, restoreScrollY:) 内部执行
            //（加载完 300ms 后、URL 没变才滚），这里不重复滚。
            // 尽力而为：站内是内层 div 滚动时 scrollY 一直是 0，
            // window.scrollTo 也滚不动内层，这种站就滚不回去。
            if !self.isMainTab {
                let section = AppStore.section(forMode: self.mode)
                // 原生模式的 0-3 分区：WebView 没在显示，不记它的页面。
                let recordable = section >= 0 && section <= 5
                    && (section > 3 || self.webModeSections.contains(section))
                if recordable {
                    // 每打开一页就把地址 + 标题存到本地；滚动位置不记这里
                    //（刚加载完一般是 0），离开分区时再记。
                    self.saveSectionLastPage(section: section, url: url, title: title, scrollY: self.webEngine.scrollY, saveScroll: false)
                }
            }
            if self.mode == .manga {
                if self.isReadingUrl(url) {
                    self.enterMangaFullscreen()
                } else if self.mangaFullscreen {
                    self.exitMangaFullscreen()
                }
            }
            if self.mode == .game {
                if self.isGamePlayingUrl(url) {
                    self.enterGameFullscreen()
                } else if self.gameFullscreen {
                    self.exitGameFullscreen()
                }
            }
        }
    }

    private func handleLoadError(url: String, error: String) {
        AppLog.log("网页加载失败 url=\(url) error=\(error)")
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.loadFailed = true
            self.hideSplash()
            self.showError(error.isEmpty ? "加载失败" : error)
        }
    }

    private func hideSplash() {
        splashVisible = false
    }

    private func showError(_ message: String) {
        errorMessage = message
        errorVisible = true
    }

    func hideError() {
        loadFailed = false
        errorVisible = false
    }

    func showNotice(_ message: String) {
        noticeMessage = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            if self?.noticeMessage == message { self?.noticeMessage = nil }
        }
    }

    // MARK: - 断点续看

    /// 主卡 / 追更页用的上次播放进度：只在看了 5 秒以上时返回，否则 nil。
    var lastWatch: LastWatch? {
        let pos = defaults.float(forKey: "last_pos")
        if pos <= 5 { return nil }
        return LastWatch(posSec: pos, durSec: defaults.float(forKey: "last_dur"), pageUrl: defaults.string(forKey: "last_page") ?? "")
    }


    // MARK: - 原生播放


    // MARK: - 启动恢复

    /// 启动恢复逻辑（applyRestoredUrl 等价物）：启动时若 WebEngine 有恢复地址
    /// 则进对应分区，否则 showHome。由 FreeApp.swift 在 onAppear 调用。
    /// 注意：init 里不要调 webEngine.load。
    func restoreOnLaunch() {
        let url = webEngine.currentURL
        guard !url.isEmpty else {
            showHome()
            return
        }
        hideAllPanels()
        if isMangaUrl(url) {
            mode = .manga
            currentIndex[1] = findSourceIndex(section: 1, url: url)
            if isReadingUrl(url) { enterMangaFullscreen() }
        } else if isNovelUrl(url) {
            mode = .novel
            currentIndex[2] = findSourceIndex(section: 2, url: url)
        } else if isGameUrl(url) {
            mode = .game
            currentIndex[3] = findSourceIndex(section: 3, url: url)
            if isGamePlayingUrl(url) { enterGameFullscreen() }
        } else if isVideoUrl(url) {
            mode = .movie
            currentIndex[0] = findSourceIndex(section: 0, url: url)
        } else {
            // 新分区（音乐/学习）：按源地址匹配，匹配不到才回主页。
            let section = findSectionForUrl(url)
            if section >= 0 {
                mode = AppStore.mode(forSection: section)
                currentIndex[section] = findSourceIndex(section: section, url: url)
            } else {
                showHome()
                return
            }
        }
        hideSplash()
        // 恢复到分区页时 JS 定时器要处于恢复态（恢复到主页时 showHome() 里已处理）。
        if mode != .home { webEngine.resumeTimers() }
    }

    /// 新分区的地址归属：恢复与深链用。按源地址前缀或同 host 匹配，匹配不到返回 -1。
    /// 只查 4/5 号分区（音乐/学习都是原生页，没有源地址，实际查不到东西）；
    /// 0-3 号分区由调用方按当前分区处理，不走这里。
    func findSectionForUrl(_ url: String) -> Int {
        var all: [(Int, SourceItem)] = []
        for section in 4...5 {
            for s in sources(for: section) { all.append((section, s)) }
        }
        all.sort { $0.1.url.count > $1.1.url.count }
        for (section, s) in all {
            if url.hasPrefix(s.url) { return section }
        }
        guard let host = URL(string: url)?.host else { return -1 }
        for section in 4...5 {
            for s in sources(for: section) {
                if URL(string: s.url)?.host == host { return section }
            }
        }
        return -1
    }

    private func findSourceIndex(section: Int, url: String) -> Int {
        let list = sources(for: section)
        let host = URL(string: url)?.host
        for i in list.indices {
            if url.hasPrefix(list[i].url) { return i }
            if let host = host, URL(string: list[i].url)?.host == host { return i }
        }
        return 0
    }

    // MARK: - 首页派生

    /// 首页分区钮 8 个：按 homeOrder 的顺序排（默认 影视 / 音乐 / 小说 /
    /// 学习 / 漫画 / 游戏 / 吃瓜 / 精选）；副标题是各分区当前源数
    ///（美食/学习/吃瓜/精选是原生页，显示固定文案）。
    var gridItems: [HomeGridItem] {
        homeOrder.map { section in
            let subtitle: String
            switch section {
            case 0: subtitle = "\(CinemaSource.builtIn.count) 个源"
            case 4: subtitle = "今天吃什么"
            case 5: subtitle = "每天学一点"
            case 6: subtitle = "每日新鲜事"
            case 7: subtitle = "今日推荐"
            default: subtitle = "\(sources(for: section).count) 个源"
            }
            return HomeGridItem(
                label: sectionDefs[section].label,
                subtitle: subtitle,
                accent: SECTION_COLORS[section],
                section: section
            )
        }
    }

    // MARK: - 首页分区换位置（长按）

    private func loadHomeOrder() {
        if let arr = defaults.array(forKey: "home_section_order") as? [Int],
           arr.count == sectionDefs.count,
           Set(arr) == Set(sectionDefs.indices) {
            homeOrder = arr
        } else {
            homeOrder = Self.defaultHomeOrder
        }
    }

    private func saveHomeOrder() {
        defaults.set(homeOrder, forKey: "home_section_order")
    }

    /// 首页分区钮点按：换位置模式里是“选 / 换”，平时是进分区。
    func gridButtonTapped(_ section: Int) {
        if moveMode {
            // 长按松手那下点按忽略（0.8 秒内）。
            if let at = moveModeActivatedAt, Date().timeIntervalSince(at) < 0.8 { return }
            if moveSelected == section {
                moveSelected = nil
                return
            }
            if let selected = moveSelected,
               let a = homeOrder.firstIndex(of: selected),
               let b = homeOrder.firstIndex(of: section) {
                homeOrder.swapAt(a, b)
                saveHomeOrder()
                moveSelected = nil
            } else {
                moveSelected = section
            }
            return
        }
        enterSection(section, urlOverride: nil)
    }

    /// 长按分区钮：进换位置模式并选中这个分区。
    func startMoveMode(section: Int) {
        moveMode = true
        moveSelected = section
        moveModeActivatedAt = Date()
    }

    /// 退出换位置模式。
    func exitMoveMode() {
        moveMode = false
        moveSelected = nil
        moveModeActivatedAt = nil
    }

    /// AI 精选：各分区当前源（点一下直接打开该分区）。
    /// 按最近看的和收藏排前面——收藏过的分区 +2，最近打开里出现一次 +1
    ///（不新增全局搜索，也不删任何分区）。排序只换顺序，8 个分区一个不少。
    var aiPickItems: [AiPick] {
        let picks = sectionDefs.indices.map { section -> (Int, AiPick) in
            let list = sources(for: section)
            let idx = currentSourceIndex(for: section, size: list.count)
            let name: String
            switch section {
            case 5: name = "今日任务"
            case 6: name = "每日新鲜事"
            case 7: name = "今日推荐"
            default: name = list.isEmpty ? "" : list[idx].name
            }
            let score = (favorites.contains { $0.section == section } ? 2 : 0) +
                recent.filter { $0.section == section }.count
            return (score, AiPick(section: section, sectionLabel: sectionDefs[section].label, sourceName: name, accent: SECTION_COLORS[section]))
        }
        // sorted(by:) 在 Swift 里是稳定排序（同分保持原分区顺序）。
        return picks.sorted { $0.0 > $1.0 }.map { $0.1 }
    }

    // MARK: - 域名判定（AppConfig.java 的 is*Host / is*Url）

    private func hostOf(_ url: String?) -> String? {
        guard let url = url else { return nil }
        return URL(string: url)?.host?.lowercased()
    }

    private func hostMatches(_ host: String, _ domain: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }

    private func matchesCustom(host: String, prefix: String) -> Bool {
        let count = defaults.integer(forKey: prefix + "_custom_count")
        for i in 0..<count {
            let url = defaults.string(forKey: prefix + "_custom_\(i)_url") ?? ""
            if url.isEmpty { continue }
            if let h = hostOf(url), hostMatches(host, h) { return true }
        }
        return false
    }

    private func baseHost() -> String {
        let raw = defaults.string(forKey: "base_url") ?? "https://moontv-92w.pages.dev/"
        var url = raw.trimmingCharacters(in: .whitespaces)
        if url.isEmpty { url = "https://moontv-92w.pages.dev/" }
        if !url.hasPrefix("http://") && !url.hasPrefix("https://") { url = "https://" + url }
        return URL(string: url)?.host?.lowercased() ?? ""
    }

    /// 漫画 host：MyComic、Komiic
    /// + 包子漫画 / 追光影视 / G站漫画（仅作 trusted-host 保留，默认源里已删除）。
    func isMangaHost(_ host: String) -> Bool {
        let h = host.lowercased()
        if hostMatches(h, "mycomic.com") { return true }
        if hostMatches(h, "komiic.cc") { return true }
        if hostMatches(h, "cn.baozimh.com") { return true }
        if hostMatches(h, "cn.twbzmg.com") { return true }
        if hostMatches(h, "godamh.com") { return true }
        return matchesCustom(host: h, prefix: "manga")
    }

    func isMangaUrl(_ url: String) -> Bool {
        guard let host = hostOf(url) else { return false }
        return isMangaHost(host)
    }

    /// 影视 host：只剩自定义源（内置源全是 macCMS JSON，不走 WebView）。
    /// 旧的千千/凡客/注视/看看鸭 域名已清理（2026-12-10）。
    func isVideoHost(_ host: String) -> Bool {
        let h = host.lowercased()
        let trusted = baseHost()
        if !trusted.isEmpty && hostMatches(h, trusted) { return true }
        return matchesCustom(host: h, prefix: "video")
    }

    func isVideoUrl(_ url: String) -> Bool {
        guard let host = hostOf(url) else { return false }
        return isVideoHost(host)
    }

    /// 小说 host：owlook、言情小说（xs8）、笔趣阁1（bqquge）。
    func isNovelHost(_ host: String) -> Bool {
        let h = host.lowercased()
        if hostMatches(h, "www.owlook.com.cn") { return true }
        if hostMatches(h, "xs8.cn") { return true }
        if hostMatches(h, "bqquge.com") { return true }
        if hostMatches(h, "shu9999.com") { return true }
        return matchesCustom(host: h, prefix: "novel")
    }

    func isNovelUrl(_ url: String) -> Bool {
        guard let host = hostOf(url) else { return false }
        return isNovelHost(host)
    }

    /// 游戏 host：yikm、海拥、classicjoy、flash 保存计划、迷页集。
    func isGameHost(_ host: String) -> Bool {
        let h = host.lowercased()
        if hostMatches(h, "www.yikm.net") { return true }
        if hostMatches(h, "game.haiyong.site") { return true }
        if hostMatches(h, "classicjoy.games") { return true }
        if hostMatches(h, "flash.homes") { return true }
        if hostMatches(h, "miyeji.cn") { return true }
        return matchesCustom(host: h, prefix: "game")
    }

    func isGameUrl(_ url: String) -> Bool {
        guard let host = hostOf(url) else { return false }
        return isGameHost(host)
    }
}
