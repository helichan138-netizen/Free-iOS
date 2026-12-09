// FreeApp.swift —— @main App 入口 + ContentView 根视图
// 架构：SwiftUI 做壳（顶栏、主页、收藏/历史/我的、设置），
// WebView 做内容（单个共享 WebEngine，由模块 B 提供，见 AppState.swift）。
// 美食分区是原生界面，由 Food 模块的 FoodView 渲染；
// 网页分区放模块 B 的 WebSectionView(section:)。
import SwiftUI
import UIKit
import Combine

/// 左滑返回时的点按抑制：边缘右滑认出后 0.6 秒内、松手后 0.5 秒内忽略
/// 行/格点按。全宽卡片（吃瓜、小说行）和网格格（游戏、漫画、影视）在右滑时
/// 手指始终在可点区域内，Button 会在抬手时误触打开内容——2026-11-29
/// 诊断日志证实：游戏左滑后“开游戏”误触、吃瓜左滑后资讯闪一下。
/// UIKit 边缘手势的触摸取消拦不住它（点按在手势结束后的抬手时触发），
/// 所以用时间戳硬拦：各分区点按入口先查 EdgeSwipeTapGuard.suppressed。
enum EdgeSwipeTapGuard {
    static var suppressUntil: Date = .distantPast
    static var suppressed: Bool { Date() < suppressUntil }
    static func suppressFor(seconds: TimeInterval = 0.5) {
        suppressUntil = Date().addingTimeInterval(seconds)
    }
}

/// 全屏播放器开关标记：影视原生播放器（CinemaPlayerView）打开时置 true。
/// 边缘返回手势要认这个 —— 播放器里拖进度条经常从左边缘起手，
/// 不挡住就会被全局 UIScreenEdgePanGestureRecognizer 抢走，直接退回上一页
/// （2026-12-10 用户报「拉进度条会返回主页」）。
enum FullscreenPlayerGate {
    static var isOpen = false
}

@main
struct FreeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

/// orientationLock：供视频播放器横屏用，默认 .all（不锁方向）。
final class AppDelegate: NSObject, UIApplicationDelegate {
    static var orientationLock: UIInterfaceOrientationMask = .all

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        AppDelegate.orientationLock
    }
}

/// 左边缘右滑的 UIKit 驱动（2026-11-24 先给工具分区用：工具列表页左滑回不了主页
/// + 列表本身难滑；2026-11-29 扩到全部分区：SwiftUI 根手势是 simultaneousGesture，
/// 全宽卡片（吃瓜、小说行）在右滑时手指始终在卡片内，Button 会误触打开内容）。
///
/// 根因（工具页）：根视图的 SwiftUI DragGesture（.simultaneousGesture 挂在
/// GeometryReader 上）与工具页的 SwiftUI ScrollView 的 pan 手势在 SwiftUI
/// 手势仲裁里抢同一串触摸，且是双向、静默的——横向边缘拖动时 ScrollView
/// 的 pan 赢了，根手势被静默取消（onChanged/onEnded 全不跑），左滑没反应；
/// 纵向滚动时根手势又不定时抢走触摸，滚动起不来或断断续续，列表难滑。
///
/// 修法：左滑改走 UIKit 的 UIScreenEdgePanGestureRecognizer（挂在 key window 上，
/// 祖先级视角，和 UINavigationController 的 interactive pop 是同一机制，天然和
/// ScrollView 共存：只认贴左边缘起手、向右的拖动，纵向拖动它自己先失败，
/// 不抢滚动）。认出拖动时它会取消视图里的点按，所以全宽卡片的 Button
/// 不会在右滑时误触。SwiftUI 根手势还留着当兜底（tools 模式下不挂），
/// 两路都调 ContentView 的 edgeDragChanged/edgeDragEnded，重复触发时
/// 第二路是空操作（edgeDragActive / edgeCompleting 守卫）。去向、跟手、
/// 橡皮筋、完成条件、滑出收尾和 pressBack 都和原来一样。
final class ToolsEdgePanInstaller: NSObject, ObservableObject, UIGestureRecognizerDelegate {

    /// UIKit 边缘手势发来的拖动进行中通知（userInfo: dx, dy，都是 Double）。
    static let changedNotification = Notification.Name("ToolsEdgePanChanged")
    /// UIKit 边缘手势发来的拖动结束通知
    ///（userInfo: dx, predictedDx, cancelled，Double/Double/Bool）。
    static let endedNotification = Notification.Name("ToolsEdgePanEnded")

    /// 当前是否应该响应边缘手势（由 ContentView 在 onAppear 里接上）。
    var isActive: (() -> Bool)?

    private var edgePan: UIScreenEdgePanGestureRecognizer?
    private var installed = false

    /// 找到 key window 就把边缘手势加上；窗口还没好就 0.5 秒后重试，只装一次。
    func installIfNeeded() {
        guard !installed else { return }
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap({ $0.windows })
            .first(where: { $0.isKeyWindow }) else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.installIfNeeded()
            }
            return
        }
        let pan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.edges = .left
        pan.delegate = self
        window.addGestureRecognizer(pan)
        edgePan = pan
        installed = true
    }

    // MARK: UIGestureRecognizerDelegate

    /// 不在工具分区时根本不开始认手势，别处不受任何影响。
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        isActive?() ?? false
    }

    /// 允许和 ScrollView 的 pan 同时识别：纵向滚动时边缘手势自己失败，
    /// 滚动不受影响（和系统导航返回手势同一做法）。
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    // MARK: 手势回调

    @objc private func handlePan(_ recognizer: UIScreenEdgePanGestureRecognizer) {
        let translation = recognizer.translation(in: recognizer.view)
        switch recognizer.state {
        case .began, .changed:
            NotificationCenter.default.post(
                name: Self.changedNotification,
                object: nil,
                userInfo: ["dx": Double(translation.x), "dy": Double(translation.y)]
            )
        case .ended:
            let velocity = recognizer.velocity(in: recognizer.view)
            // 预判落点 = 当前位移 + 速度 × 0.25 秒（和 SwiftUI 那路的
            // predictedEndTranslation 对应，快甩也算完成）。
            let predictedDx = Double(translation.x) + Double(velocity.x) * 0.25
            NotificationCenter.default.post(
                name: Self.endedNotification,
                object: nil,
                userInfo: ["dx": Double(translation.x), "predictedDx": predictedDx, "cancelled": false]
            )
        case .cancelled, .failed:
            NotificationCenter.default.post(
                name: Self.endedNotification,
                object: nil,
                userInfo: ["dx": Double(translation.x), "predictedDx": Double(translation.x), "cancelled": true]
            )
        default:
            break
        }
    }
}

/// 只在 enabled 时挂 simultaneousGesture：关闭时手势识别器根本不进视图层级，
/// 不参与手势仲裁。只在 onChanged 里提前 return 是不够的——识别器还在场，
/// 照样会和子 ScrollView 抢触摸。
extension View {
    @ViewBuilder
    func simultaneousGestureIfEnabled<G: Gesture>(_ gesture: G, enabled: Bool) -> some View {
        if enabled {
            self.simultaneousGesture(gesture)
        } else {
            self
        }
    }
}

struct ContentView: View {
    @StateObject private var store = AppStore()
    @State private var showingSettings = false

    /// 左边缘右滑返回（B 跟手版）：当前页跟手的横向位移（pt）。
    @State private var edgeDragOffset: CGFloat = 0
    /// 正在进行一次边缘拖动。
    @State private var edgeDragActive = false
    /// 本次拖动预判的返回去向（拖动开始时按 pressBack 的顺序算一次，拖动中不变）。
    @State private var edgeDragDestination: EdgeBackDestination = .none
    /// 正在执行“滑出屏幕再返回”的收尾（asyncAfter 等着调 pressBack）。
    /// 这段时间里 onEnded 的兜底复位不能动位移——那是正在完成的返回，
    /// 位移本来到一屏宽，asyncAfter 里会复位（2026-11-23 卡住修法）。
    @State private var edgeCompleting = false
    /// 工具分区左边缘右滑的 UIKit 驱动（挂在 key window 上的边缘手势，
    /// 见 ToolsEdgePanInstaller；工具模式下 SwiftUI 根手势不挂）。
    @StateObject private var edgePanInstaller = ToolsEdgePanInstaller()

    var body: some View {
        let theme = SKIN_THEMES[store.skinIndex]
        ZStack {
            theme.bg.ignoresSafeArea()
            // 顶栏顶部留白：实测截图（2026-11-20 22:01）顶栏顶边在 y≈100pt，
            // 约等于 2 倍安全区高度——GeometryReader 本身已被系统按安全区
            // 下移（VStack 起点已在状态栏下），再加 geo.safeAreaInsets.top
            // 等高上边距等于安全区算了两次，顶栏被多推下去约一个状态栏高度，
            // 状态栏和顶栏之间空出一大块黑。去掉手动上边距即可，
            // GeometryReader 的起点已在安全区下，顶栏正好贴在状态栏下面。
            // （2026-11-20 e6d99c9f 加的手动上边距是修顶栏和状态栏重叠，
            // 当时没发现 GeometryReader 自身已被下移。）
            // 左边缘右滑返回（B 跟手版）：去向是主页时，当前页滑出、底下露主页。
            // 预览层不接手势（纯展示）；顶栏标题写死 "Free"（主页标题），
            // 否则 TopBarView 会读当前分区的标题（"影视 · 源名"）。
            // 条件里不加 edgeDragActive：松手后滑出动画里手指已离开，
            // 预览必须继续露着，否则页面滑出时底下只剩黑底、闪一下黑屏
            //（2026-11-22 黑闪教训）；位移回 0 后预览自然消失。
            if edgeDragDestination == .home && edgeDragOffset > 0 {
                VStack(spacing: 0) {
                    // 2026-11-22：预览顶栏不画“返回”按钮——主界面顶栏滑走时
                    // 也带着一个“返回”，两个叠在一起就成截图里那样（一个被切一半）。
                    // 占位还在（标题保持居中），只是按钮透明 + 不可点。
                    TopBarView(
                        store: store,
                        onSettings: { showingSettings = true },
                        titleOverride: "Free",
                        showBackButton: false
                    )
                    HomeScreen(store: store)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // 预览就是主页，底部导航也要有：否则从分区/音乐页滑回时，
                    // 当前页没底栏、预览也没有，整段滑动里底栏是空的
                    //（2026-11-22 用户报“手势返回底部栏会消失”）。
                    // 预览层不接手势，这里只是视觉占位，activeTab 固定 0（主页）。
                    HomeBottomNav(
                        activeTab: 0,
                        onHome: {
                            store.showHome()
                            store.homeScrollToTopRequest += 1
                        },
                        onFavorites: { store.showFavorites() },
                        onTools: { store.showTools() },
                        onMine: { store.showMine() },
                        accent: store.ambienceLight ? store.ambienceColor : CYAN
                    )
                }
                .allowsHitTesting(false)
            }
            GeometryReader { _ in
                VStack(spacing: 0) {
                    // 顶栏：漫画/游戏全屏时藏。
                    if store.topBarVisible {
                        TopBarView(
                            store: store,
                            onSettings: { showingSettings = true }
                        )
                    }
                    contentView
                    // 底部导航：只在主导航页（首页/收藏/历史/我的）显示，分区里不显示。
                    if store.isMainTab {
                        HomeBottomNav(
                            activeTab: {
                                switch store.mode {
                                case .favorites: return 1
                                case .tools: return 2
                                case .mine: return 3
                                default: return 0
                                }
                            }(),
                            onHome: {
                                store.showHome()
                                store.homeScrollToTopRequest += 1
                            },
                            onFavorites: { store.showFavorites() },
                            onTools: { store.showTools() },
                            onMine: { store.showMine() },
                            // 底部导航选中项跟氛围色走（氛围灯关了用原来的青）。
                            // 注意：Swift 按声明顺序排初始化参数，accent 声明在最后，
                            // 调用时也必须放最后。
                            accent: store.ambienceLight ? store.ambienceColor : CYAN
                        )
                    }
                }
            }
            // 左边缘右滑返回（B 跟手版）：当前页跟手横移；左侧缝影跟手出现。
            // 缝影纯展示，不接手势（否则 16pt 宽的条会挡住左边缘的点按）。
            .offset(x: edgeDragOffset)
            .overlay(alignment: .leading) {
                LinearGradient(
                    colors: [.black.opacity(0.35), .black.opacity(0)],
                    startPoint: .leading, endPoint: .trailing
                )
                .frame(width: 16)
                .opacity(min(edgeDragOffset / 40, 1))
                .allowsHitTesting(false)
            }
            // simultaneousGesture：不抢滚动和点按，只在边缘起手才跟手。
            // 工具分区不挂它（enabled: false）：SwiftUI 根手势和工具页的
            // ScrollView 抢触摸，既吞左滑又拖累纵向滚动；工具页的左滑由
            // UIKit 边缘手势接管（ToolsEdgePanInstaller），滚动不再有竞争者。
            // 只在列表页拆会让开关随 selectedTool 翻转、列表滚动位置丢掉，
            // 所以整个 tools 模式统一不挂（见 ToolsEdgePanInstaller 的注释）。
            // 全屏播放器打开时也不挂：拖进度条不能触发返回。
            .simultaneousGestureIfEnabled(
                edgeSwipeGesture,
                enabled: store.mode != .tools && !FullscreenPlayerGate.isOpen
            )
            // 启动画面：首屏完成前显示。
            if store.splashVisible {
                ZStack {
                    theme.bg.ignoresSafeArea()
                    Text("Free")
                        .font(.display(32))
                        .foregroundColor(PINK)
                }
            }
            // 错误页：加载失败时显示。
            if store.errorVisible && !store.splashVisible {
                VStack(spacing: 0) {
                    Text(verbatim: store.errorMessage)
                        .font(.system(size: 15))
                        .foregroundColor(theme.text)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    HStack(spacing: 8) {
                        FreeButton(text: "重试", onClick: {
                            store.hideError()
                            store.webEngine.reload()
                        })
                        FreeButton(text: "看缓存版", onClick: {
                            store.hideError()
                            // 弱网容错：只读缓存重载同一地址。
                            // iOS 的 WKWebView 没有安卓 LOAD_CACHE_ONLY 的等价物，
                            // 模块 B 的 WebEngine 只暴露 reload()，这里先走 reload()
                            //（离线时 WKWebView 会按缓存策略回缓存）；如需真只读缓存，
                            // 需模块 B 在 WebEngine 里加缓存策略入口。
                            store.webEngine.reload()
                        })
                    }
                    .padding(.top, 16)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(theme.bg)
            }
            // 轻提示（安卓 Toast 的等价物）。
            if let notice = store.noticeMessage {
                VStack {
                    Spacer()
                    Text(notice)
                        .font(.system(size: 13))
                        .foregroundColor(Color.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.8))
                        .cornerRadius(8)
                        .padding(.bottom, 80)
                }
            }
        }
        // 回顶部悬浮钮：分区页向下滚超过 300 才显示；
        // 点一下平滑回顶（JS 平滑滚动为主）。
        // 深色小玻璃圆钮，亮底白底的页面上也看得见。
        .overlay(alignment: .bottomTrailing) {
            if !store.isMainTab && !store.errorVisible && !store.splashVisible && store.webEngine.scrollY > 300 {
                Button(action: {
                    store.webEngine.evaluateJS("window.scrollTo({top:0,behavior:'smooth'})")
                }) {
                    Text("↑")
                        .font(.system(size: 20))
                        .foregroundColor(Color.white)
                        .frame(width: 44, height: 44)
                        .background(Color.black.opacity(0.55))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .padding(16)
            }
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView()
        }
        .onAppear {
            store.restoreOnLaunch()
            // 左滑返回由 UIKit 边缘手势接管（全部分区，不只 tools）：
            // UIScreenEdgePanGestureRecognizer 认出左边缘拖动时会取消
            // 视图里的点按，全宽卡片（吃瓜、小说行）在右滑时手指不出界、
            // Button 会误触的问题就是这么修的（2026-11-29 吃瓜左滑闪资讯）。
            // SwiftUI 根手势还留着当兜底：两路调同一套
            // edgeDragChanged/edgeDragEnded，重复触发时第二路是空操作。
            edgePanInstaller.isActive = { [weak store] in
                guard let store = store else { return false }
                return store.mode != .home
                    && store.nativePlayerRequest == nil
                    && !FullscreenPlayerGate.isOpen
                    && !store.splashVisible
                    && !store.settingsOpen
            }
            edgePanInstaller.installIfNeeded()
        }
        .onChange(of: showingSettings) { store.settingsOpen = $0 }
        .onChange(of: store.mode) { _ in
            // 模式一变就清掉边缘拖动状态：按返回键 / 切页和手势返回抢跑时，
            // 拖动可能中途被打断、onEnded 没跑复位，页面会卡在半路
            //（2026-11-23 用户报返回后页面卡在约 35pt 处不动）。模式变了，
            // 这次拖动本来也没意义了，直接复位。
            edgeDragActive = false
            edgeDragOffset = 0
            edgeDragDestination = .none
            edgeCompleting = false
        }
        // UIKit 边缘手势（工具分区左滑）的通知入口：和 SwiftUI 根手势调
        // 同一套 edgeDragChanged/edgeDragEnded，逻辑完全一致。
        .onReceive(NotificationCenter.default.publisher(for: ToolsEdgePanInstaller.changedNotification)) { note in
            guard let dx = note.userInfo?["dx"] as? Double,
                  let dy = note.userInfo?["dy"] as? Double else { return }
            // startX 恒为 0：边缘手势只认贴左边缘起手的触摸。
            edgeDragChanged(dx: CGFloat(dx), dy: CGFloat(dy), startX: 0)
        }
        .onReceive(NotificationCenter.default.publisher(for: ToolsEdgePanInstaller.endedNotification)) { note in
            guard let dx = note.userInfo?["dx"] as? Double,
                  let predictedDx = note.userInfo?["predictedDx"] as? Double,
                  let cancelled = note.userInfo?["cancelled"] as? Bool else { return }
            edgeDragEnded(dx: CGFloat(dx), predictedDx: CGFloat(predictedDx), cancelled: cancelled)
        }
        // 原生播放器：站内播放器全屏按钮触发（store.nativePlayerRequest），
        // 直接横屏全屏（NativePlayerView 内锁横屏）；关掉后通知 WebEngine
        //（noteNativePlayerClosed），免得 WebView 还以为在全屏。
        .fullScreenCover(
            item: $store.nativePlayerRequest,
            onDismiss: { store.webEngine.noteNativePlayerClosed() }
        ) { request in
            NativePlayerView(request: request, store: store)
        }
    }

    /// 左边缘右滑的共用驱动（SwiftUI 根手势和 UIKit 边缘手势都调它，
    /// 逻辑完全一致；去向在拖动开始时按 pressBack 的顺序预判一次，拖动中不变）。
    /// dx / dy：相对起手的位移（pt）；startX：起手横坐标（pt，UIKit 那路恒为 0，
    /// 边缘手势只认贴左边缘起手的触摸）。
    private func edgeDragChanged(dx: CGFloat, dy: CGFloat, startX: CGFloat) {
        // 主页没有上一层，不响应。
        guard store.mode != .home else { return }
        // 只认从最左侧边缘（24pt 内）起手的滑动。
        guard startX <= 24 else { return }
        // 只认向右、且横向明显大于纵向的滑动；方向不对就取消跟随。
        guard dx > 0, abs(dx) > abs(dy) * 1.5 else {
            if edgeDragActive {
                edgeDragActive = false
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    edgeDragOffset = 0
                }
            }
            return
        }
        // 第一次认出是边缘右滑：按 pressBack 的顺序预判去向（拖动中不变）。
        if !edgeDragActive {
            edgeDragActive = true
            edgeDragDestination = store.edgeBackDestination()
            AppLog.log("左滑开始 mode=\(store.mode) 目标=\(edgeDragDestination)")
            // 新拖动接管：之前那次滑出收尾作废（它的 asyncAfter
            // 会因 edgeDragActive 为真而跳过 pressBack），清掉
            // 标志，免得后面的兜底复位被它挡住。
            edgeCompleting = false
        }
        // 左滑认出后忽略点按（慢拖时每次 onChanged 都续期，免得 0.6 秒过期）。
        EdgeSwipeTapGuard.suppressFor(seconds: 0.6)
        switch edgeDragDestination {
        case .home:
            // 全跟手，不超过一屏宽。
            edgeDragOffset = min(dx, UIScreen.main.bounds.width)
        case .webBack, .closeLayer:
            // 橡皮筋：只跟 35%，最多 100pt（页内后退 / 关一层不离场）。
            edgeDragOffset = min(dx * 0.35, 100)
        case .none:
            edgeDragOffset = 0
        }
    }

    /// 松手收尾：cancelled = 手势中途被系统取消（UIKit 那路的 .cancelled / .failed；
    /// SwiftUI 那路恒为 false）。
    private func edgeDragEnded(dx: CGFloat, predictedDx: CGFloat, cancelled: Bool) {
        guard edgeDragActive else {
            // 保险：拖动已经不在进行中，但位移还没复位（比如手势
            // 中途被打断、或者 onChanged 里方向守卫提前关了拖动），
            // 手指抬起时直接复位，免得页面卡在半路（2026-11-23
            // 用户报返回后页面卡在约 35pt 处不动）。
            // 滑出收尾进行中（edgeCompleting）时不动——那是正在
            // 完成的返回，位移本来到一屏宽，asyncAfter 里会复位。
            if !edgeCompleting && edgeDragOffset != 0 {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    edgeDragOffset = 0
                }
            }
            return
        }
        edgeDragActive = false
        // 松手后 0.5 秒内仍忽略点按：点按在手指抬起时触发，晚于手势结束。
        EdgeSwipeTapGuard.suppressFor(seconds: 0.5)
        let width = UIScreen.main.bounds.width
        // 完成条件：滑过 1/3 屏宽，或按当前速度的预判落点过半屏（快甩也算）。
        // 被取消的手势不算完成，直接弹回。
        let shouldComplete = !cancelled && (dx > width / 3 || predictedDx > width / 2)
        AppLog.log("左滑松手 \(shouldComplete ? "完成" : "弹回") 目标=\(edgeDragDestination) dx=\(Int(dx))")
        if shouldComplete {
            switch edgeDragDestination {
            case .home:
                // 先滑出屏幕，再执行返回、复位。时长按剩余距离算
                //（2026-11-22 用户说上一页消失得再快一点：从约 1000pt/秒
                // 提到约 1600pt/秒，0.08~0.18 秒）。延迟与动画同长。
                // 延迟后才调 pressBack：期间模式没变、没有新拖动才执行，
                // 否则把页面弹回来（防延迟内点了返回键 / 又起手造成的双重返回）。
                let modeAtRelease = store.mode
                let duration = min(0.18, max(0.08, Double(width - edgeDragOffset) / 1600))
                edgeCompleting = true
                withAnimation(.easeOut(duration: duration)) {
                    edgeDragOffset = width
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
                    defer { edgeCompleting = false }
                    if !edgeDragActive && edgeDragOffset > width - 2 && store.mode == modeAtRelease {
                        store.pressBack()
                        edgeDragOffset = 0
                    } else if !edgeDragActive {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            edgeDragOffset = 0
                        }
                    }
                }
            case .webBack, .closeLayer:
                store.pressBack()
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    edgeDragOffset = 0
                }
            case .none:
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    edgeDragOffset = 0
                }
            }
        } else {
            // 没滑够：弹回原位，什么都不做。
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                edgeDragOffset = 0
            }
        }
    }

    /// 左边缘右滑返回（B 跟手版）：从屏幕最左侧边缘起手、向右、基本水平的滑动。
    /// 只在非主页启用；去向是主页时页面 1:1 跟手、底下露主页，
    /// 去向是网页后退 / 关一层时只橡皮筋跟一点（页面不离场）。
    /// minimumDistance 5：点按（移动 < 5pt）不激活手势，
    /// 触摸正常交给按钮 / 输入框 / 滚动视图；
    /// minimumDistance 0 会在手指一碰就认成拖动、取消触摸，
    /// 输入框弹不出键盘、按钮和滚动都会失灵（2026-11-22 回归教训）。
    /// 2026-11-22 用户报“不够流畅和灵敏”：10pt 起手太钝，改 5pt；
    /// 预览层不再缩放/加黑罩（0.96 缩放让露出的主页看着像个小窗口）。
    private var edgeSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 5)
            .onChanged { value in
                // 工具分区不走 SwiftUI 根手势：整个 tools 模式下它根本不挂
                //（见 simultaneousGestureIfEnabled 的调用处），这里是第二道防线；
                // 工具页的左滑由 UIKit 边缘手势接管（ToolsEdgePanInstaller）。
                guard store.mode != .tools else { return }
                edgeDragChanged(dx: value.translation.width, dy: value.translation.height, startX: value.startLocation.x)
            }
            .onEnded { value in
                guard store.mode != .tools else { return }
                edgeDragEnded(dx: value.translation.width, predictedDx: value.predictedEndTranslation.width, cancelled: false)
            }
    }

    @ViewBuilder
    private var contentView: some View {
        switch store.mode {
        case .home:
            HomeScreen(store: store)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .favorites:
            FavoritesHistoryMergedView(store: store, initialTab: 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(store.mode.rawValue)
        case .history:
            FavoritesHistoryMergedView(store: store, initialTab: 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(store.mode.rawValue)
        case .tools:
            ToolsHubView(store: store)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .mine:
            MineScreen(store: store)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .food:
            // 美食分区：原生界面（城市招牌菜 / HowToCook 菜谱），由 Food 模块渲染。
            // onHomeClick 必须传：美食顶栏返回键和房子键都靠它回主页。
            FoodView(store: store.food, onHomeClick: { store.showHome() })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .learn:
            // 学习分区：原生界面（今日 / 单词 / 听力 / 我的），由 Learn 模块渲染。
            LearnView(store: store.learn, onHomeClick: { store.showHome() })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .news:
            // 新闻分区：原生界面（头条 / 热榜 / 科技 / 国际），由 News 模块渲染。
            NewsView(store: store.news, onHomeClick: { store.showHome() })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .recommend:
            // 每日推荐分区：原生界面（电影 / 综艺 / 电视剧），由 Recommend 模块渲染。
            RecommendView(store: store.recommend, onHomeClick: { store.showHome() })
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .movie:
            // 影视：macCMS 源全原生；千千/凡客 播放时转网页版（那两个站没直链）。
            if store.webModeSections.contains(0) {
                WebSectionView(section: 0, store: store)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                CinemaSection(
                    store: store.cinema,
                    onHomeClick: { store.showHome() },
                    onOpenWeb: { url in store.enterWebMode(section: 0, url: url) }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .manga:
            // 漫画：默认原生浏览/详情/阅读器；解析失败或深链进网页版时用 WebSectionView。
            if store.webModeSections.contains(1) {
                WebSectionView(section: 1, store: store)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                MangaView(
                    store: store.manga,
                    onHomeClick: { store.showHome() },
                    onOpenWeb: { url in store.enterWebMode(section: 1, url: url) }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .novel:
            // 小说：默认原生浏览/详情/阅读器；解析失败或深链进网页版时用 WebSectionView。
            if store.webModeSections.contains(2) {
                WebSectionView(section: 2, store: store)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                NovelView(
                    store: store.novel,
                    onHomeClick: { store.showHome() },
                    onOpenWeb: { url in store.enterWebMode(section: 2, url: url) }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .game:
            // 游戏：默认原生游戏列表；点游戏或解析失败进网页版全屏跑游戏。
            if store.webModeSections.contains(3) {
                WebSectionView(section: 3, store: store)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GameView(
                    store: store.game,
                    onHomeClick: { store.showHome() },
                    onPlayGame: { url, title in store.playGame(url: url, title: title) },
                    onOpenWeb: { url in store.enterWebMode(section: 3, url: url) }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

// MARK: - 顶栏

/// 顶部栏：与 TopBar.kt 对应：「‹ 返回」+ 标题（居中）+ 「主页」+ 「设置」。
/// Concept 4.0：深色玻璃底 + 全息渐变标题；标题渐变跟皮肤走（全息 / 冰川）。
private struct TopBarView: View {
    @ObservedObject var store: AppStore
    let onSettings: () -> Void
    /// 标题覆盖（左滑返回时底下主页预览用，写死 "Free"；不传则读 store.titleText）。
    var titleOverride: String? = nil
    /// 是否画左边的“返回”按钮（预览层不画：主界面顶栏滑走时也带一个，
    /// 两个叠在一起就是截图里那样；占位还在，标题不歪）。
    var showBackButton: Bool = true

    var body: some View {
        let theme = SKIN_THEMES[store.skinIndex]
        HStack(spacing: 0) {
            TopBarButton(text: "返回", systemImage: "chevron.left") {
                store.pressBack()
            }
            .opacity(showBackButton ? 1 : 0)
            .disabled(!showBackButton)
            Text(titleOverride ?? store.titleText)
                .font(.display(18))
                .foregroundStyle(skinLinearGradient(skin: store.skinIndex))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
            TopBarButton(text: "主页", systemImage: "house") {
                store.showHome()
            }
            TopBarButton(text: "设置", systemImage: "gearshape") {
                onSettings()
            }
            .padding(.leading, 6)
        }
        .padding(8)
        // 顶栏底色也带一点氛围色（氛围灯关了 ambienceColor 是 .clear，看不见）。
        // 标题渐变不动，仍跟皮肤走。
        .background(
            ZStack {
                theme.surface
                store.ambienceColor.opacity(0.10)
            }
        )
    }
}

/// 顶部栏玻璃胶囊钮：半透明渐变底 + 青紫粉渐变边框 + 小图标 + 文字。
private struct TopBarButton: View {
    let text: String
    let systemImage: String
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .medium))
                Text(text)
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundColor(TEXT)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                LinearGradient(
                    colors: [SURFACE.opacity(0.85), SURFACE.opacity(0.45)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                in: RoundedRectangle(cornerRadius: 20)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20)
                    .stroke(
                        LinearGradient(
                            colors: [CYAN.opacity(0.55), VIOLET.opacity(0.55), PINK.opacity(0.55)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
    }
}
