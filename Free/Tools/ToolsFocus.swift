// ToolsFocus.swift —— 专注力训练：红球记忆追踪
// 搬自暮光工具箱（com.twilight.toolsapp 4.1.0，x7.java 的 n()/m()、xt3/vt3/yt3/wt3、ft3/bt3、nu3）。
// 与原版核对过的参数：
//   - 阶段文案照原版：Revealing「记住红色球的位置！」/ Moving「保持注视，追踪它们…」/
//     Selecting「点出原来的红色球（已选 N）」/ Result「命中 X / N」「全中！专注力满分」
//     （nu3.java：全中「太厉害了，你锁定了全部红色目标球！」，
//      否则「本轮共 N 颗红色目标球，你找到了 X 颗。」）。
//   - 移动倒计时照原版：从 5.0 秒起，格式 "%.1fs"（如 "4.2s"）。
//   - 原版默认 12 球 3 红（x7.java n() 里 hb3.f(12, …) / hb3.f(3, …)）；
//     iOS 版按任务指定固定一档 8 球 3 红，不做难度选择页。
// 与原版不同的地方（有意简化，见回报）：
//   - 展示阶段：原版从待机（zt3）进 Revealing，JADX 未反编译出展示时长；
//     iOS 版不设 3 秒自动计时，改为用户点「开始追踪」按钮再进移动阶段。
//   - 移动方式：原版是速度矢量 + 碰墙反弹物理（ft3.a()）；
//     iOS 版按任务要求用 withAnimation + 随机目标位置 + Timer（每 0.9 秒换一次目标）。
//   - 结果：原版是弹窗（nu3）+ 关闭后在场上看红绿标记；
//     iOS 版不用弹窗，结果直接在页内展示，标记画在球上。
//   - 历史最佳照原版 nu3 的「历史最佳：X 颗」记在 UserDefaults（focus_best_correct）。
// 颜色沿用 Theme.swift（BG / CARD_BG / TEXT / SUBTITLE / CYAN / BORDER / MINT / AMBER）。
import SwiftUI

struct FocusTrainingView: View {
    /// 四个阶段，对应暮光 xt3 / vt3 / yt3 / wt3。
    private enum Phase {
        case revealing
        case moving
        case selecting
        case result
    }

    private struct FocusBall: Identifiable {
        let id: Int
        let isRed: Bool
        var position: CGPoint
    }

    // MARK: - 固定难度（8 球 3 红）

    private let ballCount = 8
    private let redCount = 3
    /// 移动阶段总时长（秒），照原版 5.0。
    private let moveDuration: Double = 5.0
    private let ballDiameter: CGFloat = 46
    /// 每隔多久给每个球换一个随机目标位置（秒），与动画时长一致以保证连续移动。
    private let moveStep: TimeInterval = 0.9

    // MARK: - 状态

    @State private var phase: Phase = .revealing
    @State private var balls: [FocusBall] = []
    @State private var selected: Set<Int> = []
    @State private var remaining: Double = 5.0
    @State private var areaSize: CGSize = .zero
    @State private var didSetup = false
    @State private var countdownTimer: Timer?
    @State private var moveTimer: Timer?
    @State private var bestCorrect: Int = UserDefaults.standard.integer(forKey: "focus_best_correct")

    // MARK: - 派生值

    private var correctCount: Int {
        balls.filter { $0.isRed && selected.contains($0.id) }.count
    }

    private var headerText: String {
        switch phase {
        case .revealing:
            return "记住红色球的位置！"
        case .moving:
            return "保持注视，追踪它们…"
        case .selecting:
            return "点出原来的红色球（已选 \(selected.count)）"
        case .result:
            return correctCount == redCount ? "全中！专注力满分" : "命中 \(correctCount) / \(redCount)"
        }
    }

    private var resultDetail: String {
        if correctCount == redCount {
            return "太厉害了，你锁定了全部红色目标球！"
        }
        return "本轮共 \(redCount) 颗红色目标球，你找到了 \(correctCount) 颗。"
    }

    // MARK: - 界面

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            VStack(spacing: 16) {
                header
                playArea
                bottomBar
                Spacer(minLength: 0)
            }
            .padding(16)
        }
        .onDisappear {
            stopTimers()
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Text("专注力训练")
                .font(.display(22))
                .foregroundColor(TEXT)
            Text(headerText)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(SUBTITLE)
                .multilineTextAlignment(.center)
            if phase == .moving {
                Text(String(format: "%.1fs", max(remaining, 0)))
                    .font(.system(size: 28, weight: .bold, design: .monospaced))
                    .foregroundColor(CYAN)
            }
        }
    }

    private var playArea: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .fill(CARD_BG)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(BORDER, lineWidth: 1)
                    )
                ForEach(balls) { ball in
                    Circle()
                        .fill(ballFill(for: ball))
                        .frame(width: ballDiameter, height: ballDiameter)
                        .overlay(ballRing(for: ball))
                        .position(ball.position)
                        .onTapGesture {
                            onBallTapped(ball)
                        }
                }
            }
            .onAppear {
                areaSize = geo.size
                if !didSetup {
                    didSetup = true
                    startNewRound(in: geo.size)
                } else if phase == .moving {
                    // 切走页面时 onDisappear 已停掉计时器；回来时若还停在移动阶段，
                    // 球会冻住且倒计时不走，退回展示阶段让用户重新点「开始追踪」。
                    stopTimers()
                    phase = .revealing
                }
            }
            .onChange(of: geo.size) { newSize in
                areaSize = newSize
                clampBalls(to: newSize)
            }
        }
        .frame(height: 380)
    }

    @ViewBuilder
    private var bottomBar: some View {
        switch phase {
        case .revealing:
            VStack(spacing: 10) {
                Text("记住 \(redCount) 颗红球的位置，再点「开始追踪」")
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
                Button("开始追踪") {
                    startMoving()
                }
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(BG)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(CYAN)
                .cornerRadius(12)
            }
        case .moving:
            Text("球正在移动，请用眼睛追踪红色球")
                .font(.system(size: 14))
                .foregroundColor(SUBTITLE)
        case .selecting:
            if selected.count == redCount {
                Button("确认") {
                    phase = .result
                    finishRound()
                }
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(BG)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(CYAN)
                .cornerRadius(12)
            } else {
                Text("已选 \(selected.count) / \(redCount)，再点 \(redCount - selected.count) 个")
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
            }
        case .result:
            VStack(spacing: 10) {
                Text(resultDetail)
                    .font(.system(size: 15))
                    .foregroundColor(TEXT)
                    .multilineTextAlignment(.center)
                Text("绿 = 答对　红 = 点错　黄圈 = 漏选的红球")
                    .font(.system(size: 13))
                    .foregroundColor(SUBTITLE)
                if bestCorrect > 0 {
                    Text("历史最佳：\(bestCorrect) 颗")
                        .font(.system(size: 13))
                        .foregroundColor(SUBTITLE)
                }
                Button("再玩一次") {
                    startNewRound(in: areaSize)
                }
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(BG)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(CYAN)
                .cornerRadius(12)
            }
        }
    }

    // MARK: - 球的外观

    private func ballFill(for ball: FocusBall) -> Color {
        switch phase {
        case .revealing:
            return ball.isRed ? Color(hex: 0xFFEF4444) : Color.white.opacity(0.75)
        case .moving, .selecting:
            // 移动与点选阶段所有球同一颜色，不可区分红白。
            return Color.white.opacity(0.75)
        case .result:
            if ball.isRed && selected.contains(ball.id) {
                return MINT
            }
            if !ball.isRed && selected.contains(ball.id) {
                return Color(hex: 0xFFEF4444)
            }
            return Color.white.opacity(0.5)
        }
    }

    @ViewBuilder
    private func ballRing(for ball: FocusBall) -> some View {
        if phase == .selecting && selected.contains(ball.id) {
            Circle().stroke(CYAN, lineWidth: 3)
        } else if phase == .result && ball.isRed && !selected.contains(ball.id) {
            Circle().stroke(AMBER, lineWidth: 3)
        } else if phase == .result && selected.contains(ball.id) {
            Circle().stroke(Color.white.opacity(0.6), lineWidth: 2)
        }
    }

    // MARK: - 交互

    private func onBallTapped(_ ball: FocusBall) {
        guard phase == .selecting else { return }
        if selected.contains(ball.id) {
            selected.remove(ball.id)
        } else if selected.count < redCount {
            selected.insert(ball.id)
        }
    }

    private func finishRound() {
        if correctCount > bestCorrect {
            bestCorrect = correctCount
            UserDefaults.standard.set(correctCount, forKey: "focus_best_correct")
        }
    }

    // MARK: - 回合流程

    private func startNewRound(in size: CGSize) {
        stopTimers()
        selected.removeAll()
        remaining = moveDuration
        areaSize = size
        balls = makeBalls(in: size)
        phase = .revealing
    }

    private func startMoving() {
        guard phase == .revealing else { return }
        phase = .moving
        remaining = moveDuration
        stopTimers()
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            remaining -= 0.1
            if remaining <= 0 {
                remaining = 0
                stopTimers()
                phase = .selecting
            }
        }
        moveTimer = Timer.scheduledTimer(withTimeInterval: moveStep, repeats: true) { _ in
            moveBallsRandomly()
        }
        moveBallsRandomly()
    }

    private func stopTimers() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        moveTimer?.invalidate()
        moveTimer = nil
    }

    // MARK: - 球的位置

    private func makeBalls(in size: CGSize) -> [FocusBall] {
        let radius = ballDiameter / 2
        let redIds: Set<Int> = Set((0..<ballCount).shuffled().prefix(redCount))
        var result: [FocusBall] = []
        for id in 0..<ballCount {
            var point = randomPoint(in: size, radius: radius)
            var tries = 0
            while tries < 200 && result.contains(where: { hypot($0.position.x - point.x, $0.position.y - point.y) < ballDiameter + 12 }) {
                point = randomPoint(in: size, radius: radius)
                tries += 1
            }
            result.append(FocusBall(id: id, isRed: redIds.contains(id), position: point))
        }
        return result
    }

    private func moveBallsRandomly() {
        guard !balls.isEmpty else { return }
        let radius = ballDiameter / 2
        var targets: [CGPoint] = []
        for _ in balls {
            var point = randomPoint(in: areaSize, radius: radius)
            var tries = 0
            while tries < 200 && targets.contains(where: { hypot($0.x - point.x, $0.y - point.y) < ballDiameter + 12 }) {
                point = randomPoint(in: areaSize, radius: radius)
                tries += 1
            }
            targets.append(point)
        }
        withAnimation(.easeInOut(duration: moveStep)) {
            for index in balls.indices {
                balls[index].position = targets[index]
            }
        }
    }

    private func randomPoint(in size: CGSize, radius: CGFloat) -> CGPoint {
        let minX = radius + 4
        let maxX = max(minX, size.width - radius - 4)
        let minY = radius + 4
        let maxY = max(minY, size.height - radius - 4)
        return CGPoint(x: CGFloat.random(in: minX...maxX), y: CGFloat.random(in: minY...maxY))
    }

    private func clampBalls(to size: CGSize) {
        let radius = ballDiameter / 2
        for index in balls.indices {
            var point = balls[index].position
            point.x = min(max(point.x, radius + 4), max(radius + 4, size.width - radius - 4))
            point.y = min(max(point.y, radius + 4), max(radius + 4, size.height - radius - 4))
            balls[index].position = point
        }
    }
}
