// MeteorBackground.swift —— 流星雨 + 闪烁星星 + 声波（HomeUi.kt）
// 流星雨背景（主页）：7 颗错峰的渐变流星，白星头晕开到各自分区色再淡出，
// 统一朝左下，一轮 10–16 秒、速度慢。只在背景层，不挡滑动和点击。
// 画法与预览一致：细拖尾（2px）+ 白头渐变 + 星头光晕；运动沿着流星自己的
// 长轴（-32°），不是横着漂；透明度按键帧（0–7% 淡入、7–42% 最亮、
// 42–58% 淡出、58–100% 隐身待命）；用一个共享时钟 + 各自相位，
// 一打开就已经错峰在飞，不用等第一轮 delay 走完，流动感才连续。
// 星星闪烁：小亮点点缀，渐亮 8 秒后熄灭，再在其他位置随机生成，一直循环。
import SwiftUI

private struct MeteorSpec {
    let startX: CGFloat
    let startY: CGFloat
    let travelX: CGFloat
    let travelY: CGFloat
    let durationMs: Double
    let phase: Double // 0–1，相当于预览 animation-delay 的负值（打开时已在途中）
    let accent: Color
    let length: CGFloat // 拖尾长度 pt
    let peak: Double // 最高亮度 0–1
    let size: CGFloat // 大小倍率 0.7–1.4：星头光晕和拖尾粗细跟着缩放
}

private let meteors: [MeteorSpec] = [
    MeteorSpec(startX: 209, startY: 42, travelX: 320, travelY: 200, durationMs: 13000, phase: 0.154, accent: CYAN, length: 120, peak: 1.0, size: 1.3),
    MeteorSpec(startX: 281, startY: 98, travelX: 300, travelY: 188, durationMs: 15000, phase: 0.533, accent: VIOLET, length: 90, peak: 0.9, size: 0.8),
    MeteorSpec(startX: 108, startY: 14, travelX: 340, travelY: 213, durationMs: 11000, phase: 0.455, accent: PINK, length: 100, peak: 1.0, size: 1.1),
    MeteorSpec(startX: 317, startY: 154, travelX: 320, travelY: 200, durationMs: 16000, phase: 0.688, accent: VIOLET, length: 130, peak: 0.9, size: 1.4),
    MeteorSpec(startX: 29, startY: 70, travelX: 280, travelY: 175, durationMs: 12000, phase: 0.583, accent: MINT, length: 80, peak: 0.85, size: 0.7),
    MeteorSpec(startX: 230, startY: 210, travelX: 310, travelY: 194, durationMs: 14000, phase: 0.857, accent: CYAN, length: 95, peak: 1.0, size: 1.0),
    MeteorSpec(startX: 158, startY: 126, travelX: 290, travelY: 181, durationMs: 10000, phase: 0.3, accent: PINK, length: 70, peak: 0.85, size: 0.9),
]

private struct TwinkleSpec {
    let phase: Double // 0–1，错峰
    let sizeDp: CGFloat // 星点大小 pt
    let maxAlpha: Double
}

private let twinkleStars: [TwinkleSpec] = [
    TwinkleSpec(phase: 0.00, sizeDp: 7.2, maxAlpha: 0.9),
    TwinkleSpec(phase: 0.12, sizeDp: 4.8, maxAlpha: 0.8),
    TwinkleSpec(phase: 0.25, sizeDp: 9.6, maxAlpha: 1.0),
    TwinkleSpec(phase: 0.38, sizeDp: 6.0, maxAlpha: 0.85),
    TwinkleSpec(phase: 0.51, sizeDp: 8.4, maxAlpha: 0.9),
    TwinkleSpec(phase: 0.64, sizeDp: 4.8, maxAlpha: 0.75),
    TwinkleSpec(phase: 0.77, sizeDp: 7.2, maxAlpha: 0.95),
    TwinkleSpec(phase: 0.90, sizeDp: 6.0, maxAlpha: 0.8),
]

private let twinkleCycleMs: Double = 12000 // 每颗星一个周期 12 秒
private let twinkleOnMs: Double = 8000 // 前 8 秒亮（渐亮 7 秒 + 淡出 1 秒），后 4 秒熄灭

/// 确定性伪随机 0–1：由种子决定，同一颗星同一周期位置固定，换周期就换位置。
private func hash01(_ seed: Int) -> Double {
    var h = seed &* 374761393 &+ 668265263
    h = (h ^ (h >> 13)) &* 1274126177
    h = h ^ (h >> 16)
    return Double(h & 0x7FFFFFFF) / Double(0x7FFFFFFF)
}

/// 流星雨背景（主页）。
/// ambienceTint：氛围色（氛围灯开时传进来，7 颗流星的拖尾都染成这个色；
/// 传 nil 时用每颗流星原来的各自分区色）。
/// 画法：和安卓版一样，一次 Canvas 单遍绘制（对应 Compose 的 drawBehind +
/// 缓存 Brush + graphicsLayer 变换：逐帧只改位置/透明度，不重建视图）。
/// 之前用 TimelineView + 15 个渐变 View（RoundedRectangle/Circle）逐帧重建，
/// 每帧要重新光栅化 30 个渐变，在真机上掉帧、看着一卡一卡；
/// 改成 Canvas 后每帧只有 7 颗流星 + 8 颗星星的填充/描边，GPU 一遍画完。
/// 参数（位置/时长/相位/透明度关键帧）和安卓版一字不改。
struct MeteorShower: View {
    var ambienceTint: Color? = nil
    @State private var startDate = Date()

    var body: some View {
        // 30fps 封顶：流星周期 10–16 秒、移动很慢，120Hz 和 30Hz 肉眼
        // 无差别；原来 .animation 按屏幕刷新率（ProMotion 上 120Hz）
        // 每帧重画 23 个渐变，白白烧主线程/GPU。
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSince(startDate)
                for spec in meteors {
                    drawMeteor(&context, spec: spec, elapsed: t)
                }
                for (i, spec) in twinkleStars.enumerated() {
                    drawTwinkle(&context, index: i, spec: spec, elapsed: t, size: size)
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// 旋转 -32°（顺时针为正，y 向下）：cos(-32°) = 0.848，sin(-32°) = -0.530。
    /// 局部向量 (vx, vy) 转后 = (vx·cos - vy·sin, vx·sin + vy·cos)。
    /// 不用 context 的 translate/rotate（会跨颗累加），直接算转后的头尾坐标。
    private func drawMeteor(_ context: inout GraphicsContext, spec: MeteorSpec, elapsed: Double) {
        // 把共享时钟换算成这颗流星自己的进度：速度按 duration 缩放，再加相位偏移。
        var p = (elapsed / (spec.durationMs / 1000.0) + spec.phase).truncatingRemainder(dividingBy: 1.0)
        if p < 0 { p += 1 }
        // 预览的节奏：0–58% 划过，58–100% 隐身待命。
        let moveP = min(p / 0.58, 1.0)
        // 透明度按预览关键帧：0–7% 淡入、7–42% 最亮、42–58% 淡出、58% 后隐身。
        let alpha: Double
        if p < 0.07 {
            alpha = p / 0.07 * 0.95
        } else if p < 0.42 {
            alpha = 0.95
        } else if p < 0.58 {
            alpha = 0.95 * (1 - (p - 0.42) / 0.16)
        } else {
            alpha = 0
        }
        let a = alpha * spec.peak
        guard a > 0.001 else { return }
        // 拖尾颜色：传了氛围色就全染成氛围色，否则用这颗流星自己的分区色。
        let accent = ambienceTint ?? spec.accent
        let x = spec.startX - CGFloat(moveP) * spec.travelX
        let y = spec.startY + CGFloat(moveP) * spec.travelY
        // 盒子 (length+16)×16，中心 C = (x + (length+16)/2, y + 8)。
        // 局部坐标原点在盒子中心，x 沿流星长轴：头在左 (-half, 0)，尾在右 (+half, 0)；
        // 转 -32° 后头在左下（运动前方）、尾在右上，和安卓版一致。
        let cx = x + (spec.length + 16) / 2
        let cy = y + 8
        let half = spec.length / 2
        let cos32: CGFloat = 0.848
        let sin32: CGFloat = -0.530 // sin(-32°)
        // 头中心（局部 -half, 0）转后 → 左下。
        let hx = cx - half * cos32
        let hy = cy - half * sin32
        // 尾端（局部 +half, 0）转后 → 右上。
        let tx = cx + half * cos32
        let ty = cy + half * sin32
        let tailH = 2 * spec.size
        let headR = 6 * spec.size
        // 星头光晕：白 → 分区色 → 透明（和安卓版 headBrush 一致）。
        context.fill(
            Path(ellipseIn: CGRect(x: hx - headR, y: hy - headR, width: headR * 2, height: headR * 2)),
            with: .radialGradient(
                Gradient(stops: [
                    .init(color: .white.opacity(0.45 * a), location: 0),
                    .init(color: accent.opacity(0.25 * a), location: 0.5),
                    .init(color: .clear, location: 1),
                ]),
                center: CGPoint(x: hx, y: hy),
                startRadius: 0,
                endRadius: headR
            )
        )
        // 细拖尾：白头 → 分区色（22% 处）→ 透明；画成圆头描边，和安卓版的圆角矩形等价。
        var tailPath = Path()
        tailPath.move(to: CGPoint(x: hx, y: hy))
        tailPath.addLine(to: CGPoint(x: tx, y: ty))
        context.stroke(
            tailPath,
            with: .linearGradient(
                Gradient(stops: [
                    .init(color: .white.opacity(a), location: 0),
                    .init(color: accent.opacity(a), location: 0.22),
                    .init(color: .clear, location: 1),
                ]),
                startPoint: CGPoint(x: hx, y: hy),
                endPoint: CGPoint(x: tx, y: ty)
            ),
            style: StrokeStyle(lineWidth: tailH, lineCap: .round)
        )
    }

    private func drawTwinkle(_ context: inout GraphicsContext, index: Int, spec: TwinkleSpec, elapsed: Double, size: CGSize) {
        // 本地时间（毫秒）：星星时钟 + 相位错峰，每颗星错开亮。
        let totalMs = elapsed * 1000 + spec.phase * twinkleCycleMs
        let cycle = Int(totalMs / twinkleCycleMs)
        let localMs = totalMs.truncatingRemainder(dividingBy: twinkleCycleMs)
        // 渐亮效果：持续 8 秒后熄灭。前 7 秒慢慢变亮（线性渐亮），最后 1 秒淡出，之后熄灭。
        let alpha: Double
        if localMs < twinkleOnMs - 1000 {
            alpha = localMs / (twinkleOnMs - 1000) * spec.maxAlpha
        } else if localMs < twinkleOnMs {
            alpha = spec.maxAlpha * (1 - (localMs - (twinkleOnMs - 1000)) / 1000)
        } else {
            alpha = 0
        }
        guard alpha > 0.001 else { return }
        // 每周期换一个随机位置（星号 + 周期号哈希，确定性随机）；
        // 换位置发生在周期开始时，那时星星刚淡入，几乎看不出来跳变。
        // 位置留边：x 取 4%–96%、y 取 6%–70%，不压住底部导航和主卡。
        let xFrac = 0.04 + hash01(index * 10007 + cycle * 131) * 0.92
        let yFrac = 0.06 + hash01(index * 10007 + cycle * 131 + 1) * 0.64
        let boxSize = spec.sizeDp * 3
        let px = CGFloat(xFrac) * size.width
        let py = CGFloat(yFrac) * size.height
        // 外层淡淡光晕：很淡的白光，微微发亮。
        context.fill(
            Path(ellipseIn: CGRect(x: px - boxSize / 2, y: py - boxSize / 2, width: boxSize, height: boxSize)),
            with: .radialGradient(
                Gradient(stops: [
                    .init(color: .white.opacity(0.28 * alpha), location: 0),
                    .init(color: .white.opacity(0.10 * alpha), location: 0.5),
                    .init(color: .clear, location: 1),
                ]),
                center: CGPoint(x: px, y: py),
                startRadius: 0,
                endRadius: boxSize / 2
            )
        )
        // 星点本体：白亮核心。
        let coreR = boxSize / 6
        context.fill(
            Path(ellipseIn: CGRect(x: px - coreR, y: py - coreR, width: coreR * 2, height: coreR * 2)),
            with: .radialGradient(
                Gradient(stops: [
                    .init(color: .white.opacity(alpha), location: 0),
                    .init(color: .white.opacity(0.6 * alpha), location: 0.5),
                    .init(color: .clear, location: 1),
                ]),
                center: CGPoint(x: px, y: py),
                startRadius: 0,
                endRadius: coreR
            )
        )
    }
}

/// 声波律动（C 版）：4 根竖条，高度来回起伏，像均衡器。
/// 周期约 1.8 秒（900ms 上 + 900ms 下，错峰小一点）。
/// 用在主卡和追更提醒第一条（正在看）的行尾。
/// 高度固定 14pt，用 scaleY 伸缩（只走绘制层），不驱动布局。
struct SoundWave: View {
    let color: Color
    var barCount: Int = 4

    @State private var levels: [CGFloat] = [0.3, 0.55, 0.4, 0.75]

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<barCount, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2)
                    .fill(color)
                    .frame(width: 3, height: 14)
                    .scaleEffect(y: levels[i], anchor: .bottom)
                    .animation(
                        .easeInOut(duration: 0.9 + Double(i) * 0.06)
                            .repeatForever(autoreverses: true),
                        value: levels[i]
                    )
            }
        }
        .onAppear {
            levels = [1.0, 0.45, 0.9, 0.35]
        }
    }
}
