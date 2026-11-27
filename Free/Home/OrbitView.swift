// OrbitView.swift —— 轨道分区按钮（HomeUi.kt）
// 6 个圆形按钮，两排，每排 3 个，各带轨道环 + 倾斜 + 高光。
// 轨道环（C 版分区钮外圈）：分区色半透明底环 + 一段约 160° 的渐变亮弧
// 绕圈转动（不满圆，转到哪儿一眼看得清）。纯装饰，不代表真实进度。
import SwiftUI
import UIKit

/// 分区钮主题装饰（画在圆的背景层，即文字底下）：
/// 全部是小元素、半透明（0.35），绝不压住中间的分区名。
/// 位置全分区统一：主元素在右上角、副元素在左下角，圆心正中永远留给分区名。
/// 0 影视=胶片孔+播放角标 / 1 漫画=对话框+网点 / 2 小说=书签+文字行 /
// 3 游戏=街机按键+十字键 / 4 音乐=唱片纹+音符 / 5 学习=翻开的书+铅笔。
/// 安卓版是精细手绘，这里按同一构图做了简化版 Canvas 实现。
private struct SectionDeco: View {
    let section: Int
    let accent: Color

    var body: some View {
        Canvas { context, size in
            let c = accent.opacity(0.35)
            let w = size.width
            let h = size.height
            let s = min(w, h)
            let u = s * 0.055
            // 装饰整体往中心缩，全部落在圆内、不再贴边被裁。
            let scale: CGFloat = 0.72
            let cx = w / 2
            let cy = h / 2
            func pt(_ fx: CGFloat, _ fy: CGFloat) -> CGPoint {
                CGPoint(x: cx + (w * fx - cx) * scale, y: cy + (h * fy - cy) * scale)
            }
            func len(_ v: CGFloat) -> CGFloat { v * scale }
            // 统一锚点：所有分区的小图标都落在同一对位置上——
            // 主元素在右上角、副元素在左下角，圆心正中永远留给分区名。
            let mainAnchor = pt(0.84, 0.14)
            let subAnchor = pt(0.14, 0.84)
            switch section {
            case 0:
                // 胶片孔：右上角一排三个小方孔（主元素）。
                for i in 0...2 {
                    let x = mainAnchor.x + len(u * CGFloat(i - 1) * 1.2) - len(u * 0.45)
                    let y = mainAnchor.y - len(u * 0.45)
                    context.fill(Path(CGRect(x: x, y: y, width: len(u * 0.9), height: len(u * 0.9))), with: .color(c))
                }
                // 播放角标：左下角小三角（副元素）。
                let triCenter = subAnchor
                let r = len(u * 1.4)
                var tri = Path()
                tri.move(to: CGPoint(x: triCenter.x - r * 0.6, y: triCenter.y - r))
                tri.addLine(to: CGPoint(x: triCenter.x - r * 0.6, y: triCenter.y + r))
                tri.addLine(to: CGPoint(x: triCenter.x + r, y: triCenter.y))
                tri.closeSubpath()
                context.fill(tri, with: .color(c))
            case 1:
                // 对话框：右上角小圆角框（主元素）。
                let p = CGPoint(x: mainAnchor.x - len(u * 1.6), y: mainAnchor.y - len(u * 1.1))
                context.fill(
                    Path(roundedRect: CGRect(x: p.x, y: p.y, width: len(u * 3.2), height: len(u * 2.2)), cornerRadius: len(u)),
                    with: .color(c)
                )
                // 网点：左下角三个小圆点（副元素）。
                for (dx, dy) in [(CGFloat(-0.9), CGFloat(0.5)), (CGFloat(0), CGFloat(-0.5)), (CGFloat(0.9), CGFloat(0.5))] {
                    let q = CGPoint(x: subAnchor.x + len(u * dx), y: subAnchor.y + len(u * dy))
                    context.fill(Path(ellipseIn: CGRect(x: q.x - len(u * 0.55), y: q.y - len(u * 0.55), width: len(u * 1.1), height: len(u * 1.1))), with: .color(c))
                }
            case 2:
                // 书签：右上角小书签（主元素）。
                let p0 = CGPoint(x: mainAnchor.x - len(u * 0.5), y: mainAnchor.y - len(u * 0.9))
                let p1 = CGPoint(x: mainAnchor.x + len(u * 0.5), y: mainAnchor.y + len(u * 0.9))
                var bm = Path()
                bm.move(to: p0)
                bm.addLine(to: CGPoint(x: p1.x, y: p0.y))
                bm.addLine(to: p1)
                bm.addLine(to: CGPoint(x: (p0.x + p1.x) / 2, y: p1.y - (p1.y - p0.y) * 0.3))
                bm.addLine(to: CGPoint(x: p0.x, y: p1.y))
                bm.closeSubpath()
                context.fill(bm, with: .color(c))
                // 文字行：左下角三条短横线（副元素）。
                for i in 0...2 {
                    let y = subAnchor.y + len(u * CGFloat(i - 1) * 0.7)
                    let w = len(u * (i == 1 ? 1.4 : 1.9))
                    var line = Path()
                    line.move(to: CGPoint(x: subAnchor.x - w / 2, y: y))
                    line.addLine(to: CGPoint(x: subAnchor.x + w / 2, y: y))
                    context.stroke(line, with: .color(c), lineWidth: len(u * 0.5))
                }
            case 3:
                // 十字键：左下角十字（竖条 + 横条），加粗一点免得看不清发糊（副元素）。
                context.fill(Path(roundedRect: CGRect(x: subAnchor.x - len(u * 0.75), y: subAnchor.y - len(u * 1.8), width: len(u * 1.5), height: len(u * 3.6)), cornerRadius: len(u * 0.75)), with: .color(c))
                context.fill(Path(roundedRect: CGRect(x: subAnchor.x - len(u * 1.8), y: subAnchor.y - len(u * 0.75), width: len(u * 3.6), height: len(u * 1.5)), cornerRadius: len(u * 0.75)), with: .color(c))
                // 街机按键：右上角两颗小圆钮，加大一点（主元素）。
                for (dx, dy) in [(CGFloat(-0.8), CGFloat(0.6)), (CGFloat(0.8), CGFloat(-0.6))] {
                    let q = CGPoint(x: mainAnchor.x + len(u * dx), y: mainAnchor.y + len(u * dy))
                    context.fill(Path(ellipseIn: CGRect(x: q.x - len(u * 1.0), y: q.y - len(u * 1.0), width: len(u * 2.0), height: len(u * 2.0))), with: .color(c))
                }
            case 4:
                // 碗 + 筷子：右上角一只碗（椭圆轮廓）+ 两根斜筷子（主元素）。
                let q = mainAnchor
                let bowl = Path(ellipseIn: CGRect(x: q.x - len(u * 1.6), y: q.y - len(u * 0.4), width: len(u * 3.2), height: len(u * 1.8)))
                context.stroke(bowl, with: .color(c), lineWidth: len(u * 0.45))
                // 筷子：两根平行斜线，从碗沿伸向右上。
                var chop1 = Path()
                chop1.move(to: CGPoint(x: q.x - len(u * 0.5), y: q.y - len(u * 0.4)))
                chop1.addLine(to: CGPoint(x: q.x + len(u * 1.6), y: q.y - len(u * 2.2)))
                context.stroke(chop1, with: .color(c), lineWidth: len(u * 0.45))
                var chop2 = Path()
                chop2.move(to: CGPoint(x: q.x + len(u * 0.3), y: q.y - len(u * 0.4)))
                chop2.addLine(to: CGPoint(x: q.x + len(u * 2.0), y: q.y - len(u * 1.8)))
                context.stroke(chop2, with: .color(c), lineWidth: len(u * 0.45))
                // 左下角热气：两条短竖线（副元素）。
                let n = subAnchor
                var steam1 = Path()
                steam1.move(to: CGPoint(x: n.x - len(u * 0.5), y: n.y + len(u * 0.9)))
                steam1.addLine(to: CGPoint(x: n.x - len(u * 0.5), y: n.y - len(u * 0.9)))
                context.stroke(steam1, with: .color(c), lineWidth: len(u * 0.45))
                var steam2 = Path()
                steam2.move(to: CGPoint(x: n.x + len(u * 0.5), y: n.y + len(u * 0.9)))
                steam2.addLine(to: CGPoint(x: n.x + len(u * 0.5), y: n.y - len(u * 0.9)))
                context.stroke(steam2, with: .color(c), lineWidth: len(u * 0.45))
            case 5:
                // 翻开的书：左右两页（圆角框描边）+ 中间书脊竖线 + 每页两行文字。
                // 书放在右上角统一锚点，不压正中间的“学习”两个字（旧位置正好压字，看着错位）。
                let bookW = len(u * 3.0)
                let bookH = len(u * 2.4)
                let center = mainAnchor
                let bx = center.x - bookW / 2
                let by = center.y - bookH / 2
                var leftPage = Path(roundedRect: CGRect(x: bx, y: by, width: bookW / 2, height: bookH), cornerRadius: len(u * 0.3))
                context.stroke(leftPage, with: .color(c), lineWidth: len(u * 0.45))
                leftPage = Path()
                leftPage.move(to: CGPoint(x: bx + len(u * 0.4), y: by + len(u * 0.9)))
                leftPage.addLine(to: CGPoint(x: bx + bookW / 2 - len(u * 0.4), y: by + len(u * 0.9)))
                leftPage.move(to: CGPoint(x: bx + len(u * 0.4), y: by + len(u * 1.6)))
                leftPage.addLine(to: CGPoint(x: bx + bookW / 2 - len(u * 0.4), y: by + len(u * 1.6)))
                context.stroke(leftPage, with: .color(c), lineWidth: len(u * 0.35))
                var rightPage = Path(roundedRect: CGRect(x: bx + bookW / 2, y: by, width: bookW / 2, height: bookH), cornerRadius: len(u * 0.3))
                context.stroke(rightPage, with: .color(c), lineWidth: len(u * 0.45))
                rightPage = Path()
                rightPage.move(to: CGPoint(x: bx + bookW / 2 + len(u * 0.4), y: by + len(u * 0.9)))
                rightPage.addLine(to: CGPoint(x: bx + bookW - len(u * 0.4), y: by + len(u * 0.9)))
                rightPage.move(to: CGPoint(x: bx + bookW / 2 + len(u * 0.4), y: by + len(u * 1.6)))
                rightPage.addLine(to: CGPoint(x: bx + bookW - len(u * 0.4), y: by + len(u * 1.6)))
                context.stroke(rightPage, with: .color(c), lineWidth: len(u * 0.35))
                // 铅笔：左下角一支斜铅笔（副元素）。
                var pencil = Path()
                pencil.move(to: CGPoint(x: subAnchor.x - len(u * 0.9), y: subAnchor.y + len(u * 0.9)))
                pencil.addLine(to: CGPoint(x: subAnchor.x + len(u * 0.9), y: subAnchor.y - len(u * 0.9)))
                context.stroke(pencil, with: .color(c), lineWidth: len(u * 0.5))
                var tip = Path()
                tip.move(to: CGPoint(x: subAnchor.x - len(u * 0.9), y: subAnchor.y + len(u * 0.9)))
                tip.addLine(to: CGPoint(x: subAnchor.x - len(u * 0.2), y: subAnchor.y + len(u * 0.4)))
                tip.addLine(to: CGPoint(x: subAnchor.x - len(u * 0.4), y: subAnchor.y + len(u * 0.2)))
                tip.closeSubpath()
                context.fill(tip, with: .color(c))
            case 6:
                // 西瓜片：右上角半圆片（主元素），瓜籽在左下角（副元素）。
                var slice = Path()
                slice.addArc(center: mainAnchor, radius: len(u * 1.8), startAngle: .degrees(180), endAngle: .degrees(360), clockwise: true)
                slice.closeSubpath()
                context.fill(slice, with: .color(c))
                // 瓜籽：左下角一颗竖着的小籽。
                context.fill(Path(ellipseIn: CGRect(x: subAnchor.x - len(u * 0.5), y: subAnchor.y - len(u * 0.8), width: len(u), height: len(u * 1.6))), with: .color(c))
            case 7:
                // 五角星：右上角精选星（主元素），顶点朝上。
                var star = Path()
                let outerR = len(u * 1.9)
                let innerR = len(u * 0.85)
                for i in 0..<10 {
                    let angle = -Double.pi / 2 + Double(i) * Double.pi / 5
                    let r = (i % 2 == 0) ? outerR : innerR
                    let p = CGPoint(x: mainAnchor.x + CGFloat(cos(angle)) * r,
                                    y: mainAnchor.y + CGFloat(sin(angle)) * r)
                    if i == 0 { star.move(to: p) } else { star.addLine(to: p) }
                }
                star.closeSubpath()
                context.fill(star, with: .color(c))
                // 小闪光：左下角四角星（副元素）。
                var sparkle = Path()
                let s = len(u * 1.2)
                sparkle.move(to: CGPoint(x: subAnchor.x, y: subAnchor.y - s))
                sparkle.addLine(to: CGPoint(x: subAnchor.x + s * 0.35, y: subAnchor.y - s * 0.35))
                sparkle.addLine(to: CGPoint(x: subAnchor.x + s, y: subAnchor.y))
                sparkle.addLine(to: CGPoint(x: subAnchor.x + s * 0.35, y: subAnchor.y + s * 0.35))
                sparkle.addLine(to: CGPoint(x: subAnchor.x, y: subAnchor.y + s))
                sparkle.addLine(to: CGPoint(x: subAnchor.x - s * 0.35, y: subAnchor.y + s * 0.35))
                sparkle.addLine(to: CGPoint(x: subAnchor.x - s, y: subAnchor.y))
                sparkle.addLine(to: CGPoint(x: subAnchor.x - s * 0.35, y: subAnchor.y - s * 0.35))
                sparkle.closeSubpath()
                context.fill(sparkle, with: .color(c))
            default:
                break
            }
        }
    }
}

/// 圆形分区卡（用户 2026-11-20 22:36 定：做成圆的，所有相关元素都放进圆里，
/// 不要长方形边框；点按动效 22:46 选方案 B——水滴涟漪，0.6 倍速）：
/// 76pt 圆，分区色径向渐变底 + 对脚小图标 + 圆心分区名 + 圆内源文字，
/// 顶部高光弧 + 分区色描边 + 淡外发光。
/// 点按：从手指点的位置泛起 3 圈水波纹（每圈扩散 1.58 秒，间隔 0.3 秒，
/// 0.6 倍速），圆卡本身不缩放、不闪光晕；点按进分区。
/// 长按 0.6 秒进换位置模式（再点另一个分区换位置），和原来一致，
/// 复用 AppStore 的 moveMode 逻辑；选中的卡白边 + 稍放大 + 轻微浮动。
struct SectionCard: View {
    let item: HomeGridItem
    let section: Int
    let isSelected: Bool
    let onClick: () -> Void
    let onLongPress: (Int) -> Void

    /// 水滴涟漪的一圈波纹：起点（手指点的位置，圆内坐标 0–76）
    /// 和它开始扩散的延迟。扩散 1.58 秒（0.6 倍速），3 圈间隔 0.3 秒。
    private struct Ripple: Identifiable {
        let id = UUID()
        let origin: CGPoint
        let delay: Double
    }

    @State private var ripples: [Ripple] = []
    @State private var rippleToken = 0
    /// 上次手指按下的位置（圆内坐标）；DragGesture 没报上来时默认圆心。
    @State private var lastTapLocation = CGPoint(x: 38, y: 38)
    /// 换位置选中态的浮动偏移（0 ↔ -3 来回，周期 2.67 秒 = 1.6 秒 ÷ 0.6）。
    @State private var floatOffset: CGFloat = 0

    /// 点按时加 3 圈水波纹，2.6 秒后清掉（最后一圈 0.6 + 1.58 ≈ 2.2 秒扩完）。
    private func addRipples(at point: CGPoint) {
        rippleToken += 1
        let token = rippleToken
        for i in 0..<3 {
            ripples.append(Ripple(origin: point, delay: Double(i) * 0.3))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
            if token == rippleToken {
                ripples.removeAll()
            }
        }
    }

    var body: some View {
        ZStack {
            // 圆底：分区色径向渐变（分区色 0.35 → 卡底），和原来轨道钮一致。
            Circle()
                .fill(
                    RadialGradient(
                        colors: [item.accent.opacity(0.35), CARD_BG],
                        center: UnitPoint(x: 0.5, y: 0.35),
                        startRadius: 0,
                        endRadius: 100
                    )
                )
            // 对脚小图标：右上主元素 + 左下副元素，复用 SectionDeco。
            SectionDeco(section: section, accent: item.accent)
            // 顶部高光弧：圆顶一小段白亮弧，提质感。
            Circle()
                .trim(from: 0.63, to: 0.87)
                .stroke(Color.white.opacity(0.3), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .frame(width: 68, height: 68)
            // 分区名 + 源文字，全收进圆里：名在圆心偏上，源文字紧贴其下。
            VStack(spacing: 1) {
                Text(item.label)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(item.accent)
                Text(item.subtitle)
                    .font(.system(size: item.subtitle.count > 4 ? 10 : 11))
                    .foregroundColor(SUBTITLE)
                    .lineLimit(1)
            }
            .offset(y: -2)
            // 水波纹：从手指点的位置泛起，裁在圆内不溢出。
            ForEach(ripples) { ripple in
                WaterRippleRing(origin: ripple.origin, delay: ripple.delay)
            }
        }
        .frame(width: 76, height: 76)
        .clipShape(Circle())
        // 描边：平时分区色，换位置选中时变白加粗。
        .overlay(
            Circle().stroke(isSelected ? Color.white : item.accent.opacity(0.6), lineWidth: isSelected ? 2.5 : 1)
        )
        // 淡外发光：分区色柔光。
        .shadow(color: item.accent.opacity(0.25), radius: 6, x: 0, y: 2)
        .scaleEffect(isSelected ? 1.06 : 1.0)
        // 换位置选中态：轻微上下浮动，提示可以换位置。
        .offset(y: isSelected ? floatOffset : 0)
        // 只在选中时才启动 repeatForever 浮动：原来 onAppear 里 8 张卡
        // 无条件各跑一个永不停止的动画，7 张完全白跑。
        .onAppear {
            if isSelected {
                withAnimation(.easeInOut(duration: 1.335).repeatForever(autoreverses: true)) {
                    floatOffset = -3
                }
            }
        }
        .onChange(of: isSelected) { newValue in
            if newValue {
                withAnimation(.easeInOut(duration: 1.335).repeatForever(autoreverses: true)) {
                    floatOffset = -3
                }
            } else {
                floatOffset = 0
            }
        }
        .onTapGesture {
            addRipples(at: lastTapLocation)
            onClick()
        }
        // 长按 0.6 秒进换位置模式：和原来一致，松手那下点按由
        // AppStore 的 0.8 秒窗口挡掉，不会误进分区。
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.6)
                .onEnded { _ in
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    onLongPress(section)
                }
        )
        // 只记手指按下的位置（给水波纹定起点），不抢点按和滚动：
        // 导航仍走 onTapGesture，这里只在按下瞬间记一个点。
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    lastTapLocation = value.location
                }
        )
        .frame(maxWidth: .infinity)
    }
}

/// 水滴涟漪的一圈波纹（方案 B）：从起点扩开的圆环，慢慢变淡消失。
/// 0.6 倍速：扩散 1.58 秒；delay 让 3 圈先后泛起。
private struct WaterRippleRing: View {
    let origin: CGPoint
    let delay: Double

    @State private var scale: CGFloat = 0.06
    @State private var opacity: Double = 1.0

    var body: some View {
        Circle()
            .stroke(Color.white.opacity(0.55), lineWidth: 1.5)
            .frame(width: 76, height: 76)
            .scaleEffect(scale)
            .opacity(opacity)
            .position(origin)
            .onAppear {
                withAnimation(.easeOut(duration: 1.58).delay(delay)) {
                    scale = 2.4
                    opacity = 0
                }
            }
    }
}

/// 圆形分区卡网格：8 个分区，4 列 × 2 行（正好两排）。
/// 位置按 homeOrder 排：items[position].section 才是真正的分区号。
struct SectionCardGrid: View {
    let items: [HomeGridItem]
    let selectedSection: Int?
    let onGridClick: (Int) -> Void
    let onLongPress: (Int) -> Void

    var body: some View {
        VStack(spacing: 10) {
            ForEach(0..<2, id: \.self) { rowIndex in
                HStack(spacing: 10) {
                    ForEach(0..<4, id: \.self) { colIndex in
                        let position = rowIndex * 4 + colIndex
                        if position < items.count {
                            let item = items[position]
                            SectionCard(
                                item: item,
                                section: item.section,
                                isSelected: selectedSection == item.section,
                                onClick: { onGridClick(item.section) },
                                onLongPress: onLongPress
                            )
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        // 2026-11-23：主页要一屏放得下——网格上下边距 12/8→8/4。
        .padding(.top, 8)
        .padding(.bottom, 4)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
