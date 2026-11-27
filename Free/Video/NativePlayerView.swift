// NativePlayerView —— 视频原生播放器（模块 D）
// 对照安卓 NativePlayerActivity.kt 的 NativePlayerScreen，用 AVPlayer：
// 直接横屏全屏打开；AVPlayer 播 request.streamURL（Referer + VIDEO_UA）；
// 断点续看（NativeResumeStore.keyFor 的键，> 5 秒才续播）；控制条
// （播 / 停、进度条、时间、倍速 0.5–2、长按 2x、下一集、全屏键 / 返回键）；
// 控制条播 3 秒后自动藏、点画面回来；手势（左右滑快进快退、上下滑调
// 亮度 / 音量，照 GesturePolicy 门控：竖滑只在视频在播时接管，左半屏
// 亮度、右半屏音量，方向一次锁定）；旋转和切后台不丢进度（进度实时写
// 断点键）；退出时保存断点、让站内退出网页全屏、把网页 video 拨到退出位置。
// 不做的五项（用户明确）：后台播放、画中画、全局搜索、源站健康检测、投屏。
// 播失败只显示错误，不自动换源。
import SwiftUI
import AVFoundation
import UIKit

/// 视频流请求用的桌面版 Chrome UA（原先定义在已删的音乐运行时里，
/// 现在只剩视频播放器在用，挪到这里；值没变）。
let VIDEO_UA =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
    "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

struct NativePlayerView: View {
    let request: NativePlayerRequest
    @ObservedObject var store: AppStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var player: AVPlayer
    @State private var isPlaying = false
    @State private var positionSeconds: Double = 0
    @State private var durationSeconds: Double = 0
    @State private var buffering = true
    @State private var errorText: String? = nil
    @State private var showControls = true
    @State private var speed: Float = 1
    @State private var showSpeedPanel = false
    @State private var indicatorText = ""
    @State private var indicatorVisible = false
    @State private var indicatorLevel: Double? = nil
    @State private var showNext = false
    @State private var scrubPosition: Double? = nil
    @State private var viewSize: CGSize = .zero

    // 断点续看（安卓 applyResume / saveResume / clearResume 同款规则）。
    @State private var resumeDone = false
    @State private var lastSaveAt: TimeInterval = 0

    // 长按倍速（按住画面 0.5 秒切 2x，松开恢复原来倍速）。
    @State private var longPressActive = false
    @State private var speedBeforeLongPress: Float = 1

    // 手势跟踪（GesturePolicy + 方向锁定同款）：0 未定，1 竖直（亮度 / 音量），
    // 2 横向（快进）。一次手势只定一次方向，手指斜着晃也不会中途翻向。
    @State private var gestureActive = false
    @State private var gestureIgnored = false
    @State private var gestureLock = 0
    @State private var gestureStart: CGPoint = .zero
    @State private var gestureLastY: CGFloat = 0
    @State private var gestureSeekBase: Double = 0
    @State private var seekActive = false
    @State private var lastSeekAt: TimeInterval = 0

    @State private var wasPlayingBeforePause = false
    @State private var pollTask: Task<Void, Never>? = nil
    @State private var hideControlsTask: Task<Void, Never>? = nil
    @State private var hideIndicatorTask: Task<Void, Never>? = nil

    init(request: NativePlayerRequest, store: AppStore) {
        self.request = request
        self.store = store
        _player = State(initialValue: AVPlayer(
            playerItem: Self.makePlayerItem(request: request)
        ))
    }

    // MARK: - 界面

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.ignoresSafeArea()
                PlayerLayerView(player: player)
                    .ignoresSafeArea()

                if buffering && errorText == nil {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(Color(red: 0, green: 229 / 255, blue: 255 / 255))
                        .scaleEffect(1.2)
                }

                if indicatorVisible {
                    VStack(spacing: 10) {
                        Text(indicatorText)
                            .font(.system(size: 15))
                            .foregroundColor(.white)
                        if let level = indicatorLevel {
                            ProgressView(value: level)
                                .progressViewStyle(.linear)
                                .tint(Color(red: 0, green: 229 / 255, blue: 255 / 255))
                                .frame(width: 140)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(Color(red: 17 / 255, green: 19 / 255, blue: 31 / 255).opacity(0.85))
                    .cornerRadius(20)
                }

                if let error = errorText {
                    VStack(spacing: 8) {
                        Text("播放失败")
                            .font(.system(size: 16))
                            .foregroundColor(.white)
                        Text(error)
                            .font(.system(size: 13))
                            .foregroundColor(Color(red: 139 / 255, green: 147 / 255, blue: 184 / 255))
                            .multilineTextAlignment(.center)
                        HStack(spacing: 8) {
                            Button(action: retryPlayback) {
                                Text("重试")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .stroke(Color.white.opacity(0.4), lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                            Button(action: exitPlayer) {
                                Text("回网页播放")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 8)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .stroke(Color.white.opacity(0.4), lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 8)
                    }
                    .padding(24)
                    .background(Color.black.opacity(0.8))
                    .cornerRadius(12)
                }

                if showControls && errorText == nil {
                    VStack(spacing: 0) {
                        // 顶部栏：渐变遮罩 + 玻璃圆返回按钮 + 标题。
                        HStack {
                            Button(action: exitPlayer) {
                                Image(systemName: "arrow.backward")
                                    .font(.system(size: 20))
                                    .foregroundColor(.white)
                                    .frame(width: 40, height: 40)
                                    .background(Color.white.opacity(0.14))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("返回")
                            Text(titleText)
                                .font(.system(size: 14))
                                .foregroundColor(.white)
                                .lineLimit(1)
                                .padding(.leading, 12)
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 10)
                        .padding(.bottom, 20)
                        .background(
                            LinearGradient(
                                colors: [Color.black.opacity(0.65), Color.clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        Spacer()
                        // 底部控制条：渐变遮罩，进度行 + 一行小按钮。
                        VStack(spacing: 0) {
                            HStack {
                                Text(formatTimeSeconds(scrubPosition ?? positionSeconds))
                                    .font(.system(size: 11))
                                    .foregroundColor(.white.opacity(0.9))
                                Slider(
                                    value: Binding(
                                        get: { scrubPosition ?? positionSeconds },
                                        set: { scrubPosition = $0 }
                                    ),
                                    in: 0...max(durationSeconds, 1),
                                    onEditingChanged: { editing in
                                        if !editing {
                                            let target = (scrubPosition ?? positionSeconds)
                                                .rounded()
                                            scrubPosition = nil
                                            seekTo(target)
                                        }
                                    }
                                )
                                .tint(.white)
                                .padding(.horizontal, 10)
                                Text(formatTimeSeconds(durationSeconds))
                                    .font(.system(size: 11))
                                    .foregroundColor(.white.opacity(0.9))
                            }
                            if showSpeedPanel {
                                HStack(spacing: 8) {
                                    ForEach([0.5, 1.0, 1.25, 1.5, 2.0], id: \.self) { value in
                                        let speedValue = Float(value)
                                        PlayerChip(
                                            text: speedValue == 1 ? "1x" : "\(speedValue)x",
                                            selected: speed == speedValue,
                                            action: { applySpeed(speedValue) }
                                        )
                                    }
                                    Spacer()
                                }
                                .padding(.top, 4)
                                .padding(.bottom, 10)
                            }
                            // 一行小按钮：播放圆钮 + 倍速药丸 + 下一集（有才显示）+ 全屏圆钮。
                            HStack {
                                Button(action: togglePlayPause) {
                                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                        .font(.system(size: 22))
                                        .foregroundColor(.white)
                                        .frame(width: 44, height: 44)
                                        .background(Color.white.opacity(0.14))
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(isPlaying ? "暂停" : "播放")
                                PlayerChip(
                                    text: "倍速 \(speed == 1 ? "1x" : "\(speed)x")",
                                    selected: showSpeedPanel,
                                    action: { showSpeedPanel.toggle() }
                                )
                                .padding(.leading, 10)
                                Spacer()
                                if showNext {
                                    PlayerChip(
                                        text: "下一集",
                                        selected: true,
                                        action: openNextEpisode
                                    )
                                    .padding(.trailing, 10)
                                }
                                Button(action: exitPlayer) {
                                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                                        .font(.system(size: 20))
                                        .foregroundColor(.white)
                                        .frame(width: 44, height: 44)
                                        .background(Color.white.opacity(0.14))
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("退出全屏")
                            }
                            .padding(.top, 6)
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 24)
                        .padding(.bottom, 8)
                        .background(
                            LinearGradient(
                                colors: [Color.clear, Color.black.opacity(0.75)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                }
            }
            // 点按区：单击显 / 藏控制条，双击播放 / 暂停。
            // 手势拖动（亮度 / 音量 / 快进）与长按倍速走下面的手势。
            .onTapGesture(count: 2, perform: togglePlayPause)
            .onTapGesture(count: 1, perform: toggleControls)
            .simultaneousGesture(dragGesture)
            .simultaneousGesture(longPressGesture)
            .onAppear {
                viewSize = geometry.size
                // 播放器只在全屏时开：进来就直接横屏全屏。
                AppDelegate.orientationLock = .landscape
                UIDevice.current.setValue(
                    UIInterfaceOrientation.landscapeLeft.rawValue,
                    forKey: "orientation"
                )
                UIViewController.attemptRotationToDeviceOrientation()
                player.play()
                scheduleHideControls()
                startPolling()
            }
            .onDisappear {
                pollTask?.cancel()
                hideControlsTask?.cancel()
                hideIndicatorTask?.cancel()
                player.pause()
                saveResume()
                AppDelegate.orientationLock = .all
                UIDevice.current.setValue(
                    UIInterfaceOrientation.portrait.rawValue,
                    forKey: "orientation"
                )
                UIViewController.attemptRotationToDeviceOrientation()
            }
            .onChange(of: geometry.size) { viewSize = $0 }
            .onChange(of: showControls) { _ in scheduleHideControls() }
            .onChange(of: isPlaying) { _ in scheduleHideControls() }
            .onChange(of: scenePhase) { phase in
                switch phase {
                case .background:
                    // 切后台即暂停（不拉后台播放、不建 MediaSession）。
                    wasPlayingBeforePause = isPlaying
                    player.pause()
                    saveResume()
                case .active:
                    if wasPlayingBeforePause && errorText == nil {
                        player.play()
                    }
                    wasPlayingBeforePause = false
                default:
                    break
                }
            }
        }
        .ignoresSafeArea()
    }

    // MARK: - 播放器搭建

    /// 标题：空标题时显示“正在播放”（安卓 titleText 为空时同款回落）。
    private var titleText: String {
        let title = request.title
        return title.isEmpty ? "正在播放" : title
    }

    private static func makePlayerItem(request: NativePlayerRequest) -> AVPlayerItem {
        var headers: [String: String] = ["User-Agent": VIDEO_UA]
        let referer = request.referer
        if !referer.isEmpty {
            headers["Referer"] = referer
        }
        let url = URL(string: request.streamURL) ?? URL(string: "about:blank")!
        let asset = AVURLAsset(
            url: url,
            // AVURLAssetHTTPHeaderFieldsKey 这个常量 Swift 侧找不到（Xcode 16.4 报错 cannot find in scope），
            // 直接用它的字面值 "AVURLAssetHTTPHeaderFields" 当 key，效果与常量完全相同。
            options: ["AVURLAssetHTTPHeaderFields": headers]
        )
        return AVPlayerItem(asset: asset)
    }

    private func retryPlayback() {
        errorText = nil
        resumeDone = false
        player.replaceCurrentItem(with: Self.makePlayerItem(request: request))
        player.play()
    }

    private func togglePlayPause() {
        if isPlaying {
            player.pause()
        } else {
            player.play()
        }
        isPlaying = !isPlaying
    }

    private func seekTo(_ seconds: Double) {
        let target = min(max(seconds, 0), max(durationSeconds, 0))
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        positionSeconds = target
    }

    private func applySpeed(_ newSpeed: Float) {
        speed = newSpeed
        player.defaultRate = newSpeed
        if isPlaying {
            player.rate = newSpeed
        }
        showSpeedPanel = false
    }

    private func toggleControls() {
        showControls.toggle()
        scheduleHideControls()
    }

    // MARK: - 位置轮询与断点续看

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                if Task.isCancelled { break }
                tick()
            }
        }
    }

    /// 位置轮询：播的时候每 500ms 读一次位置 / 时长；每 5 秒存一次断点；
    /// 剩不到 60 秒且有下一集地址时，亮出下一集按钮。
    private func tick() {
        guard let item = player.currentItem else { return }
        let pos = player.currentTime().seconds
        let dur = item.duration.seconds
        if pos.isFinite && pos >= 0 { positionSeconds = pos }
        if dur.isFinite && dur > 0 { durationSeconds = dur }
        let playing = player.timeControlStatus == .playing
        isPlaying = playing
        buffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
            && errorText == nil
        if item.status == .failed && errorText == nil {
            // 播失败不再自动换源，停在报错框里（重试 / 回网页播放），由用户自己决定。
            errorText = item.error?.localizedDescription ?? "播放失败"
        }
        if !resumeDone { applyResume() }
        if playing {
            if Date().timeIntervalSince1970 - lastSaveAt > 5 {
                saveResume()
            }
            if !showNext, request.nextPageURL != nil, durationSeconds > 0,
               durationSeconds - positionSeconds < 60 {
                showNext = true
            }
            if durationSeconds > 0 && positionSeconds >= durationSeconds - 1 {
                // 播完清除断点（下次从头看）；有下一集就亮出下一集按钮。
                clearResume()
                if request.nextPageURL != nil { showNext = true }
            }
        }
    }

    /// 断点续看：只在时长拿到后才续（时长未知时不置真，轮询里再重试）；
    /// 真短视频（<= 10 秒）没有断点可续，直接置真；存的位置 <= 5 秒不续；
    /// 存的位置离片尾不到 10 秒也不续。
    private func applyResume() {
        guard !resumeDone else { return }
        let savedMs = readResumeMs()
        if savedMs <= 5_000 {
            resumeDone = true
            return
        }
        let dur = durationSeconds
        guard dur > 0 else { return }
        if dur <= 10 {
            resumeDone = true
            return
        }
        resumeDone = true
        if Double(savedMs) < (dur - 10) * 1000 {
            let target = Double(savedMs) / 1000
            player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
            positionSeconds = target
            showIndicator(
                text: "已从 \(formatTimeMs(savedMs)) 继续播放",
                level: nil,
                hideAfter: 1.5
            )
        }
    }

    private var resumeKey: String {
        NativeResumeStore.keyFor(request.streamURL)
    }

    private func readResumeMs() -> Int64 {
        guard let saved = UserDefaults.standard.string(forKey: resumeKey) else { return 0 }
        return Int64(saved) ?? 0
    }

    private func saveResume() {
        let pos = positionSeconds
        let dur = durationSeconds
        if pos < 5 { return }
        if dur > 0 && pos >= dur - 5 {
            clearResume()
            return
        }
        UserDefaults.standard.set(String(Int64(pos * 1000)), forKey: resumeKey)
        lastSaveAt = Date().timeIntervalSince1970
    }

    private func clearResume() {
        UserDefaults.standard.removeObject(forKey: resumeKey)
    }

    // MARK: - 退出 / 下一集

    private func exitPlayer() {
        saveResume()
        store.webEngine.evaluateJS(WebJS.exitFullscreenJS)
        store.webEngine.evaluateJS(
            WebJS.seekWebVideoJS(ms: Int64(positionSeconds * 1000))
        )
        dismiss()
    }

    private func openNextEpisode() {
        guard let next = request.nextPageURL else { return }
        saveResume()
        store.webEngine.load(next)
        dismiss()
    }

    // MARK: - 控制条自动隐藏与指示条

    /// 3 秒无操作自动藏控制条（播的时候才藏）。
    private func scheduleHideControls() {
        hideControlsTask?.cancel()
        guard showControls && isPlaying else { return }
        hideControlsTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            showControls = false
        }
    }

    private func showIndicator(text: String, level: Double?, hideAfter seconds: Double) {
        hideIndicatorTask?.cancel()
        indicatorText = text
        indicatorLevel = level
        indicatorVisible = true
        hideIndicatorTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            indicatorVisible = false
        }
    }

    /// 按住期间一直显示的指示条（松手再藏，不走自动隐藏）。
    private func showIndicatorSticky(text: String, level: Double?) {
        hideIndicatorTask?.cancel()
        indicatorText = text
        indicatorLevel = level
        indicatorVisible = true
    }

    // MARK: - 手势（GesturePolicy 同款）

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .local)
            .onChanged { value in handleDragChanged(value) }
            .onEnded { _ in handleDragEnded() }
    }

    private var longPressGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.5)
            .onChanged { _ in beginLongPressSpeed() }
            .onEnded { _ in endLongPressSpeed() }
    }

    private func handleDragChanged(_ value: DragGesture.Value) {
        if gestureIgnored { return }
        if !gestureActive {
            // 按下时才判断落点：控制条显示时，顶部栏 / 底部控制条留给
            // 按钮和进度条，不吃手势。一旦接管，整次手势都走手势逻辑，
            // 不再按每步的 y 重新判断落点。
            let start = value.startLocation
            if showControls && (start.y < 60 || start.y > viewSize.height - 130) {
                gestureIgnored = true
                return
            }
            gestureActive = true
            gestureStart = start
            gestureLastY = start.y
            gestureSeekBase = positionSeconds
            gestureLock = 0
            seekActive = false
        }
        let dx = value.translation.width
        let dy = value.translation.height
        let adx = abs(dx)
        let ady = abs(dy)
        if gestureLock == 0 {
            // 未定：等方向够明确再锁定，斜 45° 左右的晃动先吞掉不动作，
            // 既不调亮度也不快进，避免手指一抖就跳进度。
            let lockSlop: CGFloat = 15
            if ady > lockSlop && ady > adx * 1.5 {
                // 竖直占优：只在视频在播时接管竖滑（亮度 / 音量）。
                guard isPlaying else {
                    gestureIgnored = true
                    gestureActive = false
                    return
                }
                gestureLock = 1
                applyVerticalDrag(value)
            } else if adx > lockSlop && adx > ady * 1.5 {
                gestureLock = 2
                seekActive = true
                applyHorizontalSeek(dx: dx)
            }
        } else if gestureLock == 1 {
            applyVerticalDrag(value)
        } else if gestureLock == 2 {
            applyHorizontalSeek(dx: dx)
        }
    }

    private func handleDragEnded() {
        if longPressActive { endLongPressSpeed() }
        gestureLock = 0
        gestureActive = false
        gestureIgnored = false
        seekActive = false
    }

    /// 竖直手势：左半屏上下滑调亮度，右半屏上下滑调音量。
    /// 亮度走 UIScreen（系统亮度）；音量走 AVPlayer 自身音量，不动系统音量。
    private func applyVerticalDrag(_ value: DragGesture.Value) {
        let height = max(1, viewSize.height)
        let delta = Double((gestureLastY - value.location.y) / height)
        gestureLastY = value.location.y
        if gestureStart.x < viewSize.width / 2 {
            let level = min(max(Double(UIScreen.main.brightness) + delta, 0.02), 1.0)
            UIScreen.main.brightness = CGFloat(level)
            showIndicator(text: "亮度  \(Int(level * 100))%", level: level, hideAfter: 1.5)
        } else {
            let level = min(max(Double(player.volume) + delta, 0.02), 1.0)
            player.volume = Float(level)
            showIndicator(text: "音量  \(Int(level * 100))%", level: level, hideAfter: 1.5)
        }
    }

    /// 横向手势：横移占屏宽 × 120 秒快进 / 快退，80ms 节流一次。
    private func applyHorizontalSeek(dx: CGFloat) {
        let now = Date().timeIntervalSince1970
        guard now - lastSeekAt >= 0.08 else { return }
        lastSeekAt = now
        let width = max(1, viewSize.width)
        let target = min(
            max(gestureSeekBase + Double(dx / width) * 120, 0),
            max(durationSeconds, 0)
        )
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        positionSeconds = target
        showIndicator(
            text: formatTimeSeconds(target) + " / " + formatTimeSeconds(durationSeconds),
            level: nil,
            hideAfter: 1.0
        )
    }

    // MARK: - 长按倍速

    /// 长按倍速：按住画面 0.5 秒切 2x，松开恢复原来倍速。
    private func beginLongPressSpeed() {
        guard errorText == nil, isPlaying, !longPressActive else { return }
        speedBeforeLongPress = speed
        longPressActive = true
        if speed != 2 {
            speed = 2
            player.rate = 2
        }
        showIndicatorSticky(text: "2x 快进中", level: nil)
    }

    private func endLongPressSpeed() {
        guard longPressActive else { return }
        longPressActive = false
        speed = speedBeforeLongPress
        if isPlaying {
            player.rate = speedBeforeLongPress
        }
        indicatorVisible = false
    }

    // MARK: - 时间格式化

    private func formatTimeSeconds(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    private func formatTimeMs(_ ms: Int64) -> String {
        formatTimeSeconds(Double(ms) / 1000)
    }
}

// MARK: - 播放器专用小组件

/// 播放器里的 AVPlayerLayer 容器（SwiftUI 没有裸 AVPlayerLayer，
/// 用 UIViewRepresentable 包一层；不用 AVPlayerViewController，
/// 控制条全部自己画）。
private struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.player = player
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        uiView.player = player
    }

    final class PlayerContainerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }

        var player: AVPlayer? {
            get { (layer as? AVPlayerLayer)?.player }
            set { (layer as? AVPlayerLayer)?.player = newValue }
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            (layer as? AVPlayerLayer)?.videoGravity = .resizeAspect
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }
    }
}

/// 播放器专用药丸按钮（倍速 / 下一集），不用大方块描边按钮。
private struct PlayerChip: View {
    let text: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 12))
                .foregroundColor(selected ? .black : .white)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    selected
                        ? Color(red: 0, green: 229 / 255, blue: 255 / 255)
                        : Color.white.opacity(0.14)
                )
                .cornerRadius(20)
        }
        .buttonStyle(.plain)
    }
}
