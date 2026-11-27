// HomeComponents.swift —— 共享小控件（FreeUi.kt / HomeUi.kt 里的共用件）
// FreeButton / SectionTitle / LabelText / HintText / RadioRow / SwitchRow
// 照抄 FreeUi.kt；HomeSectionHeader / HomeListRow / HomeBottomNav /
// ThinProgressBar / TiltCard 照抄 HomeUi.kt；formatMmSs / relativeTime 同源。
import SwiftUI

// MARK: - 时间格式

/// 相对时间：刚刚 / x 分钟前 / x 小时前 / 昨天 / x 天前。
func relativeTime(_ millis: Int64) -> String {
    let diff = Int64(Date().timeIntervalSince1970 * 1000) - millis
    if diff < 60_000 { return "刚刚" }
    if diff < 3_600_000 { return "\(diff / 60_000) 分钟前" }
    if diff < 86_400_000 { return "\(diff / 3_600_000) 小时前" }
    if diff < 172_800_000 { return "昨天" }
    return "\(diff / 86_400_000) 天前"
}

// MARK: - FreeUi 共用小控件

/// 深色玻璃小按钮（v32 里代码创建的 Button 的等价外观）。
/// accent 有值时边框与文字用该分区色（当前源行、选中态用）。
struct FreeButton: View {
    let text: String
    let onClick: () -> Void
    var accent: Color? = nil
    var fillContentWidth = false
    var textAlignment: TextAlignment = .center

    var body: some View {
        Button(action: onClick) {
            Text(verbatim: text)
                .font(.system(size: 14))
                .multilineTextAlignment(textAlignment)
                .frame(maxWidth: fillContentWidth ? .infinity : nil)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .background(SURFACE)
        .foregroundColor(accent ?? TEXT)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(accent ?? BORDER, lineWidth: 1)
        )
        .cornerRadius(10)
    }
}

/// 设置页与我的页共用的小控件标题（粉色小标题）。
struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 14, weight: .bold))
            .foregroundColor(PINK)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 24)
    }
}

struct LabelText: View {
    let text: String
    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 14))
            .foregroundColor(TEXT)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 10)
    }
}

struct HintText: View {
    let text: String
    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 12))
            .foregroundColor(SUBTITLE)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 6)
    }
}

struct RadioRow: View {
    let text: String
    let selected: Bool
    let onClick: () -> Void
    var body: some View {
        Button(action: onClick) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .stroke(selected ? PINK : SUBTITLE, lineWidth: 1.5)
                        .frame(width: 20, height: 20)
                    if selected {
                        Circle()
                            .fill(PINK)
                            .frame(width: 10, height: 10)
                    }
                }
                Text(text)
                    .font(.system(size: 14))
                    .foregroundColor(TEXT)
                Spacer()
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
    }
}

struct SwitchRow: View {
    let text: String
    let checked: Bool
    let onCheckedChange: (Bool) -> Void
    var body: some View {
        HStack {
            Text(text)
                .font(.system(size: 14))
                .foregroundColor(TEXT)
            Spacer()
            Toggle("", isOn: Binding(
                get: { checked },
                set: { onCheckedChange($0) }
            ))
            .labelsHidden()
        }
        .padding(.top, 10)
    }
}

// MARK: - HomeUi 共用件

/// 内容区小标题：◆ + 标题 + 右侧小字。
/// watermark：可选大数字水印（如收藏/历史页的数量），显示在标题行右侧。
struct HomeSectionHeader: View {
    let mark: String
    let markColor: Color
    let title: String
    let hint: String
    var watermark: String? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            Text(mark).font(.system(size: 12)).foregroundColor(markColor)
            Text(title)
                .font(.display(17))
                .foregroundColor(TEXT)
                .padding(.leading, 6)
            Spacer()
            if let watermark = watermark {
                Text(watermark)
                    .font(.display(36))
                    .foregroundColor(TEXT.opacity(0.10))
                    .padding(.trailing, 8)
            }
            Text(hint).font(.system(size: 12)).foregroundColor(SUBTITLE)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }
}

/// 列表一行：彩色圆点 + 标题 + 副标题 + ›。
/// trailing：行尾可选小组件（比如声波律动），放在 › 之前。
struct HomeListRow<trailingContent: View>: View {
    let dotColor: Color
    let title: String
    let subtitle: String
    let onClick: () -> Void
    let trailing: (() -> trailingContent)?

    init(dotColor: Color, title: String, subtitle: String, onClick: @escaping () -> Void, @ViewBuilder trailing: @escaping () -> trailingContent) {
        self.dotColor = dotColor
        self.title = title
        self.subtitle = subtitle
        self.onClick = onClick
        self.trailing = trailing
    }

    init(dotColor: Color, title: String, subtitle: String, onClick: @escaping () -> Void) where trailingContent == EmptyView {
        self.dotColor = dotColor
        self.title = title
        self.subtitle = subtitle
        self.onClick = onClick
        self.trailing = nil
    }

    var body: some View {
        Button(action: onClick) {
            HStack(spacing: 0) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 8, height: 8)
                Text(verbatim: title)
                    .font(.system(size: 15))
                    .foregroundColor(TEXT)
                    .padding(.leading, 10)
                Text(verbatim: subtitle)
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 10)
                if let trailing = trailing {
                    trailing()
                    Spacer().frame(width: 8)
                }
                Text("›").font(.system(size: 16)).foregroundColor(SUBTITLE)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
        }
        .buttonStyle(.plain)
    }
}

/// 3dp 细进度条（主卡断点续看 / 正在听 / 追更页续看进度共用）。
struct ThinProgressBar: View {
    let fraction: Float
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.white.opacity(0.25))
                RoundedRectangle(cornerRadius: 2)
                    .fill(color)
                    .frame(width: geo.size.width * CGFloat(min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 3)
    }
}

/// 底部导航：首页 / 收藏 / 工具 / 我的（只在主导航页显示，分区里不显示）。
/// activeTab：0 首页、1 收藏、2 工具、3 我的。
/// accent：选中项的颜色（氛围灯开时传氛围色，关了传原来的 CYAN）。
struct HomeBottomNav: View {
    let activeTab: Int
    let onHome: () -> Void
    let onFavorites: () -> Void
    let onTools: () -> Void
    let onMine: () -> Void
    var accent: Color = CYAN

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(BORDER)
                .frame(height: 1)
            HStack(spacing: 0) {
                HomeBottomNavItem(label: "首页", active: activeTab == 0, onClick: onHome, accent: accent)
                HomeBottomNavItem(label: "收藏", active: activeTab == 1, onClick: onFavorites, accent: accent)
                HomeBottomNavItem(label: "工具", active: activeTab == 2, onClick: onTools, accent: accent)
                HomeBottomNavItem(label: "我的", active: activeTab == 3, onClick: onMine, accent: accent)
            }
            .background(SURFACE)
            .padding(.vertical, 8)
        }
    }
}

private struct HomeBottomNavItem: View {
    let label: String
    let active: Bool
    let onClick: () -> Void
    var accent: Color = CYAN

    var body: some View {
        Button(action: onClick) {
            VStack(spacing: 4) {
                Circle()
                    .fill(active ? accent : DOT_OFF)
                    .frame(width: 6, height: 6)
                Text(label)
                    .font(.system(size: 13, weight: active ? .bold : .regular))
                    .foregroundColor(active ? accent : SUBTITLE)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - TiltCard

/// 3D 倾斜 + 高光跟随卡片（C 版「全息轨道」的核心交互）：
/// 手指按住卡片时，卡片朝手指方向倾斜（最大 13°/10°，带 1.06 倍浮起），
/// 白色高光实时跟随手指位置；松手后用弹性曲线回正。
/// 注意：手机上没有鼠标悬停，倾斜只在手指按住时生效；首页是可滚动的，
/// 手指一滑动页面就接管滚动，倾斜只在按住的瞬间可见——这是正常现象。
/// 透视与预览一致（900px，换算成设备 px 由 rotation3DEffect 的 perspective 承担）。
struct TiltCard<Content: View>: View {
    let maxTiltX: CGFloat
    let maxTiltY: CGFloat
    let onClick: () -> Void
    let content: Content
    /// true = 同时手势（轨道分区钮：没有内层控件，且滑动要能从钮上发起）；
    /// false = 普通手势（主卡：内层有播放/上一首/下一首按钮和可拉进度条，
    /// 普通手势让内层控件优先触发，不会点一下按钮又同时触发整卡）。
    var useSimultaneousDrag: Bool = true

    @State private var cardSize: CGSize = .zero
    @State private var pointerPos: CGPoint = .zero
    @State private var pressed = false

    init(maxTiltX: CGFloat = 13, maxTiltY: CGFloat = 10, onClick: @escaping () -> Void, useSimultaneousDrag: Bool = true, @ViewBuilder content: () -> Content) {
        self.maxTiltX = maxTiltX
        self.maxTiltY = maxTiltY
        self.onClick = onClick
        self.useSimultaneousDrag = useSimultaneousDrag
        self.content = content()
    }

    private var targetRotX: CGFloat {
        guard pressed, cardSize.height > 0 else { return 0 }
        return ((pointerPos.y / cardSize.height) - 0.5) * 2 * maxTiltX
    }

    private var targetRotY: CGFloat {
        guard pressed, cardSize.width > 0 else { return 0 }
        return ((pointerPos.x / cardSize.width) - 0.5) * -2 * maxTiltY
    }

    /// 按压倾斜 + 点按判定共用一个拖动手势。
    /// 点按不能走 .onTapGesture：DragGesture(minimumDistance: 0) 会先认出触摸，
    /// onTapGesture 收不到点按（实机验证：主卡/分区钮点按无反应），所以在 onEnded
    /// 里按位移自己判点按；同时不要再加 .onTapGesture，免得重复触发。
    private func pressGesture() -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                pointerPos = value.location
                pressed = true
            }
            .onEnded { value in
                pressed = false
                if abs(value.translation.width) < 10 && abs(value.translation.height) < 10 {
                    onClick()
                }
            }
    }

    var body: some View {
        GeometryReader { geo in
            if useSimultaneousDrag {
                cardContent(geo: geo)
                    .simultaneousGesture(pressGesture())
            } else {
                cardContent(geo: geo)
                    .gesture(pressGesture())
            }
        }
    }

    private func cardContent(geo: GeometryProxy) -> some View {
        ZStack {
            content
            // 高光跟随：以手指位置为中心的径向渐变。
            if pressed, cardSize.width > 0, cardSize.height > 0 {
                Rectangle()
                    .fill(
                        RadialGradient(
                            colors: [Color.white.opacity(0.28), Color.clear],
                            center: UnitPoint(
                                x: pointerPos.x / cardSize.width,
                                y: pointerPos.y / cardSize.height
                            ),
                            startRadius: 0,
                            endRadius: max(cardSize.width, cardSize.height) * 0.9
                        )
                    )
            }
        }
        .rotation3DEffect(
            .degrees(Double(targetRotX)),
            axis: (x: 1, y: 0, z: 0),
            perspective: 0.4
        )
        .rotation3DEffect(
            .degrees(Double(targetRotY)),
            axis: (x: 0, y: 1, z: 0),
            perspective: 0.4
        )
        .scaleEffect(pressed ? 1.06 : 1.0)
        .animation(.spring(response: 0.4, dampingFraction: 0.6), value: pressed)
        .animation(.spring(response: 0.4, dampingFraction: 0.6), value: targetRotX)
        .animation(.spring(response: 0.4, dampingFraction: 0.6), value: targetRotY)
        .onAppear { cardSize = geo.size }
        .onChange(of: geo.size) { newSize in cardSize = newSize }
    }
}
