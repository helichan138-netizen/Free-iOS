// CinemaPlayerView.swift —— 全屏播放器（对应 CinemaHub 安卓版 PlayerScreen.kt）。
// 跟 Free 原有 NativePlayerView 的区别：
// - 请求换成 CinemaPlaybackRequest（带整条线路，能自己切集）；
// - 加选集抽屉（安卓版有，原来的播放器没有）；
// - 加自动下一集倒计时；
// - 续播 key 用「片名|集名」而不是流地址（m3u8 地址带时效签名，换一次就变）；
// - 手势层照搬安卓版：左半屏上下滑=亮度，右半屏上下滑=音量，
//   左右滑=进度，长按=2 倍速，单击=显隐控制条。
//
// 亮度/音量：iOS 没有直接改系统音量的公开 API（MPVolumeView 是私有滑块），
// 这里音量用 MPVolumeView 的滑块桥接，亮度用 UIScreen.main.brightness。

import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit

struct CinemaPlayerView: View {
    let request: CinemaPlaybackRequest
    let onExit: () -> Void
    /// 切集时回调（父层把请求换掉，播放器跟着换源）。
    let onSwitch: (CinemaPlaybackRequest) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var player = AVPlayer()
    @State private var currentItem: AVPlayerItem?
    @State private var isPlaying = false
    @State private var positionSeconds: Double = 0
    @State private var durationSeconds: Double = 0
    @State private var buffering = true
    @State private var errorText: String?
    @State private var resolvingStream = false

    @State private var showControls = true
    @State private var showEpisodes = false
    @State private var speed: Float = 1
    @State private var showSpeedPanel = false

    @State private var indicatorText = ""
    @State private var indicatorLevel: Double?
    @State private var indicatorVisible = false

    @State private var scrubPosition: Double?
    @State private var viewSize: CGSize = .zero

    // 手势
    @State private var gestureLock = 0            // 0 未定 / 1 垂直 / 2 横向
    @State private var gestureStart: CGPoint = .zero
    @State private var gestureSeekBase: Double = 0
    @State private var gestureBrightnessBase: CGFloat = 0
    @State private var gestureVolumeBase: CGFloat = 0
    @State private var gestureVerticalX: CGFloat = 0

    // 长按倍速
    @State private var longPressActive = false
    @State private var speedBeforeLongPress: Float = 1

    // 续播
    @State private var resumeApplied = false
    @State private var lastSaveAt: TimeInterval = 0

    // 自动下一集
    @State private var autoNextCountdown: Int? = nil

    @State private var pollTask: Task<Void, Never>?
    @State private var hideControlsTask: Task<Void, Never>?
    @State private var hideIndicatorTask: Task<Void, Never>?
    @State private var autoNextTask: Task<Void, Never>?

    private let accent = Color(red: 0, green: 0.898, blue: 1.0)

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()

                PlayerLayerRepresentable(player: player)
                    .ignoresSafeArea()

                // 手势层（最底，控制条在上）
                gestureLayer(in: geo.size)

                if buffering && errorText == nil {
                    bufferingView
                }

                if resolvingStream {
                    resolvingView
                }

                if let error = errorText {
                    errorView(error)
                }

                if indicatorVisible {
                    indicatorView
                }

                if showControls {
                    controlsOverlay(in: geo.size)
                }

                // 选集抽屉（在控制条之上）
                if showEpisodes {
                    episodeSheet
                }
            }
            .onAppear {
                viewSize = geo.size
                loadStream()
                startPolling()
            }
            .onDisappear {
                saveResume()
                teardown()
            }
            .onChange(of: scenePhase) { phase in
                if phase != .active {
                    saveResume()
                }
            }
            .statusBarHidden(true)
            .persistentSystemOverlays(.hidden)
        }
    }

    // MARK: - 加载

    private func loadStream() {
        errorText = nil
        buffering = true
        resumeApplied = false
        AppLog.log("播放开始 源=\(request.source.name) 线路=\(request.lineName) 集=\(request.currentEpisode?.name ?? "?")")
        AppLog.log("  地址=\(request.streamURL.prefix(120))")

        // 1) 非凡资源的 /share/ 分享页：拉页面抠出带签名的 m3u8
        if request.streamURL.contains("/share/") {
            resolvingStream = true
            let pageURL = request.streamURL
            let referer = request.source.homeURL
            AppLog.log("  分享页，开始解析")
            // CinemaPlayerView 是 struct，闭包里不能 [weak self]。
            Task {
                let resolved = await CinemaAPI.shared.resolveSharePage(pageURL, referer: referer)
                DispatchQueue.main.async {
                    resolvingStream = false
                    guard let resolved = resolved, !resolved.isEmpty else {
                        buffering = false
                        errorText = "这个分享页没解析出播放地址，换个线路试试"
                        AppLog.log("  分享页解析失败")
                        return
                    }
                    AppLog.log("  分享页解析成功=\(resolved.prefix(120))")
                    attachPlayer(urlString: resolved)
                }
            }
            return
        }

        // 2) macCMS 源给的地址就是直链，直接喂 AVPlayer
        if !request.needsStreamProbe {
            attachPlayer(urlString: request.streamURL)
            return
        }

        // 3) 千千/凡客的选集地址是播放页，要用隐藏 WebView 探直链
        resolvingStream = true
        AppLog.log("  播放页，开始探流")
        CinemaStreamResolver.shared.resolve(pageURL: request.streamURL) { resolved in
            DispatchQueue.main.async {
                resolvingStream = false
                guard let resolved = resolved, !resolved.isEmpty else {
                    buffering = false
                    errorText = "这个源没解析出播放地址，换个线路或换个源试试"
                    AppLog.log("  探流失败")
                    return
                }
                AppLog.log("  探流成功=\(resolved.prefix(120))")
                attachPlayer(urlString: resolved)
            }
        }
    }

    private func attachPlayer(urlString: String) {
        guard let url = URL(string: urlString) else {
            buffering = false
            errorText = "播放地址不合法"
            AppLog.log("  播放地址不合法: \(urlString.prefix(120))")
            return
        }
        AppLog.log("  喂 AVPlayer: \(urlString.prefix(120))")

        var headers: [String: String] = ["User-Agent": CinemaAPI.streamUA]
        headers["Referer"] = request.source.homeURL

        let asset = AVURLAsset(
            url: url,
            options: ["AVURLAssetHTTPHeaderFields": headers]
        )
        let item = AVPlayerItem(asset: asset)
        // 缓冲调优（照安卓版 DefaultLoadControl 的参数换算）：
        // 最多预缓冲 15 秒，够快起播又不吃太多内存。
        // 注意别设太大：360 这类源的 m3u8 有 1800+ 个 AES-128 加密分片，
        // 预缓冲拉太多会拖慢 seek。
        item.preferredForwardBufferDuration = 10
        item.canUseNetworkResourcesForLiveStreamingWhilePaused = false

        currentItem = item
        player.replaceCurrentItem(with: item)
        player.actionAtItemEnd = .pause
        player.automaticallyWaitsToMinimizeStalling = true

        player.play()
        isPlaying = true
        scheduleHideControls()
    }

    /// seek 统一入口：加容差重试。
    /// 360 源那种 1800 分片的 m3u8，seek 到远处会重新索引整条流，
    /// 零容差 seek 容易失败，这里失败后放宽精度再试一次。
    ///
    /// 注意：CinemaPlayerView 是 struct，闭包里不能写 [weak self]，
    /// player 是引用类型、由 @State 持有，直接捕获就行。
    private func performSeek(to seconds: Double, completion: (() -> Void)? = nil) {
        let target = min(max(seconds, 0), max(durationSeconds, 0))
        let time = CMTime(seconds: target, preferredTimescale: 600)
        positionSeconds = target

        let currentPlayer = player
        currentPlayer.seek(
            to: time,
            toleranceBefore: .zero,
            toleranceAfter: .zero
        ) { finished in
            if !finished {
                currentPlayer.seek(
                    to: time,
                    toleranceBefore: CMTime(seconds: 2, preferredTimescale: 600),
                    toleranceAfter: CMTime(seconds: 2, preferredTimescale: 600)
                ) { _ in
                    DispatchQueue.main.async { completion?() }
                }
            } else {
                DispatchQueue.main.async { completion?() }
            }
        }
    }

    private func teardown() {
        pollTask?.cancel()
        hideControlsTask?.cancel()
        hideIndicatorTask?.cancel()
        autoNextTask?.cancel()
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    // MARK: - 手势层

    private func gestureLayer(in size: CGSize) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        handleDragChanged(value, size: size)
                    }
                    .onEnded { value in
                        handleDragEnded(value)
                    }
            )
            .simultaneousGesture(
                TapGesture(count: 2).onEnded {
                    togglePlayPause()
                }
            )
            .simultaneousGesture(
                TapGesture(count: 1).onEnded {
                    if showEpisodes { return }
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showControls.toggle()
                    }
                    scheduleHideControls()
                }
            )
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.45)
                    .onEnded { _ in
                        beginLongPressSpeed()
                    }
            )
            .onLongPressGesture(minimumDuration: 0.45, pressing: { pressing in
                if !pressing { endLongPressSpeed() }
            }, perform: {})
    }

    private func handleDragChanged(_ value: DragGesture.Value, size: CGSize) {
        if gestureStart == .zero {
            gestureStart = value.startLocation
            gestureVerticalX = value.startLocation.x
            gestureSeekBase = positionSeconds
            gestureBrightnessBase = UIScreen.main.brightness
            gestureVolumeBase = CGFloat(SystemVolume.current())
        }

        let dx = value.translation.width
        let dy = value.translation.height

        // 方向锁定：一次手势只定一次方向，避免中途翻向
        if gestureLock == 0 {
            if abs(dx) > abs(dy) * 1.2 {
                gestureLock = 2
            } else if abs(dy) > abs(dx) * 1.2 {
                gestureLock = 1
            } else {
                return
            }
        }

        if gestureLock == 2 {
            // 横向：快进快退。每秒 90pt，最多跳到片尾
            let delta = Double(dx) / 90.0
            let target = min(max(gestureSeekBase + delta, 0), max(durationSeconds, 0))
            scrubPosition = target
            showIndicator(
                text: "\(formatTime(target)) / \(formatTime(durationSeconds))",
                level: durationSeconds > 0 ? target / durationSeconds : nil,
                hideAfter: 1.2
            )
        } else {
            // 纵向：左半屏亮度，右半屏音量
            let delta = Double(-dy) / 220.0
            if gestureVerticalX < size.width / 2 {
                let target = min(max(gestureBrightnessBase + CGFloat(delta), 0.05), 1.0)
                UIScreen.main.brightness = target
                showIndicator(
                    text: "亮度 \(Int(target * 100))%",
                    level: Double(target),
                    hideAfter: 1.2
                )
            } else {
                let target = min(max(gestureVolumeBase + CGFloat(delta), 0.0), 1.0)
                SystemVolume.set(target)
                showIndicator(
                    text: "音量 \(Int(target * 100))%",
                    level: Double(target),
                    hideAfter: 1.2
                )
            }
        }
    }

    private func handleDragEnded(_ value: DragGesture.Value) {
        if gestureLock == 2, let target = scrubPosition {
            performSeek(to: target)
        }
        scrubPosition = nil
        gestureLock = 0
        gestureStart = .zero
    }

    private func beginLongPressSpeed() {
        guard !longPressActive else { return }
        longPressActive = true
        speedBeforeLongPress = speed
        player.defaultRate = 2.0
        if isPlaying { player.rate = 2.0 }
        showIndicator(text: "2 倍速播放中", level: nil, hideAfter: 3)
    }

    private func endLongPressSpeed() {
        guard longPressActive else { return }
        longPressActive = false
        player.defaultRate = speedBeforeLongPress
        if isPlaying { player.rate = speedBeforeLongPress }
    }

    // MARK: - 控制条

    private func controlsOverlay(in size: CGSize) -> some View {
        VStack(spacing: 0) {
            // 顶部：返回 + 标题 + 线路名
            HStack(spacing: 10) {
                Button(action: exitPlayer) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 40, height: 40)
                        .background(Color.black.opacity(0.35))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 2) {
                    Text(request.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    if let ep = request.currentEpisode {
                        Text("\(ep.name) · \(request.lineName)")
                            .font(.system(size: 11.5))
                            .foregroundColor(.white.opacity(0.65))
                            .lineLimit(1)
                    }
                }
                Spacer()
                if let countdown = autoNextCountdown {
                    Button(action: { cancelAutoNext(); openNext() }) {
                        Text("\(countdown) 秒后下一集")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(.black)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(accent)
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)

            Spacer()

            // 底部：进度条 + 按钮行
            VStack(spacing: 12) {
                progressBar

                HStack(spacing: 26) {
                    Button(action: { seekBy(-10) }) {
                        Image(systemName: "gobackward.10")
                            .font(.system(size: 22))
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)

                    Button(action: togglePlayPause) {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 30))
                            .foregroundColor(.white)
                            .frame(width: 52, height: 52)
                    }
                    .buttonStyle(.plain)

                    Button(action: { seekBy(10) }) {
                        Image(systemName: "goforward.10")
                            .font(.system(size: 22))
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 0)

                    Button(action: { showSpeedPanel.toggle() }) {
                        Text(speedLabel)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.15))
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)

                    Button(action: { showEpisodes = true; cancelAutoNext() }) {
                        HStack(spacing: 4) {
                            Image(systemName: "list.bullet")
                                .font(.system(size: 13))
                            Text("选集")
                                .font(.system(size: 13))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.15))
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)

                    if request.hasNext {
                        Button(action: openNext) {
                            HStack(spacing: 4) {
                                Text("下一集")
                                    .font(.system(size: 13))
                                Image(systemName: "forward.end.fill")
                                    .font(.system(size: 12))
                            }
                            .foregroundColor(.black)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(accent)
                            .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)

                if showSpeedPanel {
                    speedPanel
                }
            }
            .padding(.bottom, 18)
            .background(
                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.75)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 200)
                .allowsHitTesting(false),
                alignment: .bottom
            )
        }
        .transition(.opacity)
    }

    private var progressBar: some View {
        let total = max(durationSeconds, 0.001)
        let current = scrubPosition ?? positionSeconds
        return VStack(spacing: 5) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.22))
                        .frame(height: 4)
                    Capsule()
                        .fill(accent)
                        .frame(width: geo.size.width * CGFloat(min(max(current / total, 0), 1)), height: 4)
                    Circle()
                        .fill(accent)
                        .frame(width: 11, height: 11)
                        .offset(x: geo.size.width * CGFloat(min(max(current / total, 0), 1)) - 5.5)
                }
                .frame(height: 14)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let ratio = min(max(value.location.x / geo.size.width, 0), 1)
                            scrubPosition = Double(ratio) * durationSeconds
                        }
                        .onEnded { value in
                            let ratio = min(max(value.location.x / geo.size.width, 0), 1)
                            let target = Double(ratio) * durationSeconds
                            performSeek(to: target)
                            scrubPosition = nil
                            scheduleHideControls()
                        }
                )
            }
            .frame(height: 14)

            HStack {
                Text(formatTime(current))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.8))
                Spacer()
                Text(formatTime(durationSeconds))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.55))
            }
            .padding(.horizontal, 16)
        }
    }

    private var speedPanel: some View {
        HStack(spacing: 10) {
            ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { value in
                Button(action: {
                    speed = Float(value)
                    player.defaultRate = Float(value)
                    if isPlaying { player.rate = Float(value) }
                    showSpeedPanel = false
                }) {
                    Text(speedText(value))
                        .font(.system(size: 12.5, weight: speed == Float(value) ? .bold : .regular))
                        .foregroundColor(speed == Float(value) ? .black : .white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(speed == Float(value) ? accent : Color.white.opacity(0.15))
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - 选集抽屉

    private var episodeSheet: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.5)
                .ignoresSafeArea()
                .onTapGesture { showEpisodes = false }

            VStack(spacing: 0) {
                HStack {
                    Text("选集（\(request.episodes.count)）")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(TEXT)
                    Spacer()
                    Button(action: { showEpisodes = false }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(SUBTITLE)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Divider().background(BORDER)

                ScrollView {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4),
                        spacing: 8
                    ) {
                        ForEach(Array(request.episodes.enumerated()), id: \.offset) { index, episode in
                            let selected = index == request.index
                            Button(action: {
                                showEpisodes = false
                                guard let next = request.jumping(to: index) else { return }
                                saveResume()
                                onSwitch(next)
                            }) {
                                Text(episode.name)
                                    .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                                    .foregroundColor(selected ? .black : TEXT)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(selected ? accent : CARD_BG)
                                    .cornerRadius(7)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                }
                .frame(maxHeight: 340)
            }
            .background(SURFACE)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: - 覆盖层

    private var bufferingView: some View {
        ProgressView()
            .progressViewStyle(.circular)
            .tint(accent)
            .scaleEffect(1.3)
    }

    private var resolvingView: some View {
        VStack(spacing: 10) {
            ProgressView().tint(accent)
            Text("正在解析播放地址…")
                .font(.system(size: 13))
                .foregroundColor(.white.opacity(0.8))
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .background(Color.black.opacity(0.6))
        .cornerRadius(14)
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 26))
                .foregroundColor(.white.opacity(0.75))
            Text(message)
                .font(.system(size: 13.5))
                .foregroundColor(.white.opacity(0.85))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            if !request.otherLines.isEmpty {
                Text("这个源这条线路拉不到流，换一条试试")
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.55))
            }
            HStack(spacing: 10) {
                Button(action: loadStream) {
                    Text("重试")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 9)
                        .background(accent)
                        .cornerRadius(9)
                }
                .buttonStyle(.plain)

                if let nextLine = request.otherLines.first {
                    Button(action: {
                        guard let switched = request.switching(to: nextLine) else { return }
                        saveResume()
                        onSwitch(switched)
                    }) {
                        Text("换线路（\(nextLine.name)）")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .overlay(
                                RoundedRectangle(cornerRadius: 9)
                                    .stroke(accent.opacity(0.7), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }

                Button(action: exitPlayer) {
                    Text("返回")
                        .font(.system(size: 14))
                        .foregroundColor(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 9)
                        .overlay(
                            RoundedRectangle(cornerRadius: 9)
                                .stroke(Color.white.opacity(0.35), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var indicatorView: some View {
        VStack(spacing: 8) {
            Text(indicatorText)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white)
            if let level = indicatorLevel {
                ProgressView(value: level)
                    .progressViewStyle(.linear)
                    .tint(accent)
                    .frame(width: 130)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color(red: 0.07, green: 0.08, blue: 0.12).opacity(0.9))
        .cornerRadius(16)
    }

    // MARK: - 轮询与续播

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 400_000_000)
                if Task.isCancelled { break }
                tick()
            }
        }
    }

    private func tick() {
        guard let item = currentItem else { return }
        let pos = player.currentTime().seconds
        let dur = item.duration.seconds
        if pos.isFinite && pos >= 0 { positionSeconds = pos }
        if dur.isFinite && dur > 0 { durationSeconds = dur }

        let playing = player.timeControlStatus == .playing
        isPlaying = playing
        buffering = player.timeControlStatus == .waitingToPlayAtSpecifiedRate && errorText == nil

        if item.status == .failed && errorText == nil {
            let raw = item.error?.localizedDescription ?? "播放失败"
            // 把 AVFoundation 的底层错误码也写进日志，方便定位
            if let err = item.error as NSError? {
                AppLog.log("播放失败 code=\(err.code) domain=\(err.domain)")
                AppLog.log("  描述=\(err.localizedDescription)")
                if let underlying = err.userInfo[NSUnderlyingErrorKey] as? NSError {
                    AppLog.log("  底层 code=\(underlying.code) domain=\(underlying.domain)")
                    AppLog.log("  底层描述=\(underlying.localizedDescription)")
                }
            }
            if raw.contains("403") || raw.contains("401") || raw.contains("forbidden")
                || raw.contains("Forbidden") {
                errorText = "播放地址失效（换了网络或过了有效期），点「重试」会重新获取"
            } else if raw.contains("Cannot Decode") || raw.contains("decode") {
                errorText = "这个源的视频编码不支持，换个源试试"
            } else {
                errorText = raw
            }
        }

        if !resumeApplied { applyResume() }

        if playing {
            if Date().timeIntervalSince1970 - lastSaveAt > 5 {
                saveResume()
            }
            // 播到剩 15 秒，起自动下一集倒计时
            if request.hasNext, durationSeconds > 0,
               durationSeconds - positionSeconds < 15,
               autoNextCountdown == nil {
                startAutoNext()
            }
            if durationSeconds > 0 && positionSeconds >= durationSeconds - 1 {
                clearResume()
                if request.hasNext, autoNextCountdown == nil {
                    startAutoNext()
                }
            }
        }
    }

    private func applyResume() {
        let savedMs = CinemaResumeStore.resumeMs(for: request)
        guard savedMs > 5_000 else {
            resumeApplied = true
            return
        }
        guard durationSeconds > 0 else { return }
        resumeApplied = true
        if Double(savedMs) < (durationSeconds - 10) * 1000 {
            let target = Double(savedMs) / 1000
            performSeek(to: target)
            showIndicator(text: "已从 \(formatTime(target)) 继续播放", level: nil, hideAfter: 2)
        }
    }

    private func saveResume() {
        let pos = positionSeconds
        let dur = durationSeconds
        if pos < 5 { return }
        if dur > 0 && pos >= dur - 5 {
            CinemaResumeStore.clear(for: request)
            return
        }
        CinemaResumeStore.save(ms: Int64(pos * 1000), for: request)
        lastSaveAt = Date().timeIntervalSince1970
    }

    private func clearResume() {
        CinemaResumeStore.clear(for: request)
    }

    // MARK: - 自动下一集

    private func startAutoNext() {
        guard request.hasNext, autoNextTask == nil else { return }
        autoNextCountdown = 6
        autoNextTask = Task { @MainActor in
            for remaining in stride(from: 5, through: 0, by: -1) {
                if Task.isCancelled { return }
                autoNextCountdown = remaining
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            if Task.isCancelled { return }
            autoNextCountdown = nil
            autoNextTask = nil
            openNext()
        }
    }

    private func cancelAutoNext() {
        autoNextTask?.cancel()
        autoNextTask = nil
        autoNextCountdown = nil
    }

    // MARK: - 操作

    private func togglePlayPause() {
        if isPlaying {
            player.pause()
        } else {
            player.play()
        }
        isPlaying.toggle()
        scheduleHideControls()
    }

    private func seekBy(_ seconds: Double) {
        let target = min(max(positionSeconds + seconds, 0), max(durationSeconds, 0))
        performSeek(to: target)
        scheduleHideControls()
    }

    private func openNext() {
        cancelAutoNext()
        guard let next = request.next() else { return }
        saveResume()
        onSwitch(next)
    }

    private func exitPlayer() {
        saveResume()
        teardown()
        onExit()
        dismiss()
    }

    private func scheduleHideControls() {
        hideControlsTask?.cancel()
        guard showControls, isPlaying, !showEpisodes else { return }
        hideControlsTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                showControls = false
            }
        }
    }

    private func showIndicator(text: String, level: Double?, hideAfter seconds: Double) {
        hideIndicatorTask?.cancel()
        indicatorText = text
        indicatorLevel = level
        withAnimation(.easeOut(duration: 0.12)) { indicatorVisible = true }
        hideIndicatorTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.18)) { indicatorVisible = false }
        }
    }

    // MARK: - 格式化

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "00:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    private var speedLabel: String {
        speed == 1.0 ? "倍速" : "\(speedText(Double(speed)))x"
    }

    /// 0.5 → "0.5"，0.75 → "0.75"，1.25 → "1.25"，2.0 → "2"。
    private func speedText(_ value: Double) -> String {
        if value == floor(value) { return String(Int(value)) }
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }
}

// MARK: - AVPlayerLayer 包装

/// SwiftUI 里放 AVPlayerLayer（VideoPlayer 会带系统控件，这里要全自绘）。
struct PlayerLayerRepresentable: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.backgroundColor = .black
        view.attach(player: player)
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        uiView.attach(player: player)
    }
}

final class PlayerContainerView: UIView {
    // UIView.layerClass 是 class var，必须用 override class（不能用 static）
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    private var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    func attach(player: AVPlayer) {
        if playerLayer.player !== player {
            playerLayer.player = player
        }
        playerLayer.videoGravity = .resizeAspect
    }
}

// MARK: - 系统音量桥接

/// iOS 没有公开的「设系统音量」API，只能通过 MPVolumeView 里的 UISlider 设。
/// 这个 view 必须挂在视图层级里滑块才有效，所以用 0x0 挂在窗口上。
enum SystemVolume {

    private static var volumeView: MPVolumeView?

    private static func ensureView() -> MPVolumeView {
        if let view = volumeView { return view }
        let view = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
        view.showsRouteButton = false
        view.alpha = 0.01
        if let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap({ $0.windows })
            .first(where: { $0.isKeyWindow }) {
            window.addSubview(view)
        }
        volumeView = view
        return view
    }

    static func current() -> Float {
        let view = ensureView()
        for sub in view.subviews {
            if let slider = sub as? UISlider {
                return slider.value
            }
        }
        return AVAudioSession.sharedInstance().outputVolume
    }

    static func set(_ value: CGFloat) {
        let view = ensureView()
        for sub in view.subviews {
            if let slider = sub as? UISlider {
                DispatchQueue.main.async {
                    slider.value = Float(min(max(value, 0), 1))
                }
                return
            }
        }
    }
}

// MARK: - 续播存储

/// 续播 key：用「片名|集名」而不是流地址。
/// 理由（安卓版踩过的坑）：m3u8 地址带时效签名，同一集隔天地址就变了，
/// 用地址当 key 永远记不住。
enum CinemaResumeStore {

    static func key(for request: CinemaPlaybackRequest) -> String {
        let episode = request.currentEpisode?.name ?? ""
        return "cinema_resume_\(request.title)|\(episode)"
    }

    static func resumeMs(for request: CinemaPlaybackRequest) -> Int64 {
        let raw = UserDefaults.standard.string(forKey: key(for: request)) ?? ""
        return Int64(raw) ?? 0
    }

    static func save(ms: Int64, for request: CinemaPlaybackRequest) {
        UserDefaults.standard.set(String(ms), forKey: key(for: request))
    }

    static func clear(for request: CinemaPlaybackRequest) {
        UserDefaults.standard.removeObject(forKey: key(for: request))
    }
}
