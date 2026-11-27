// HeroCard.swift —— 主卡（HomeUi.kt 的 HomeMainTab 主卡部分）
// 卡高 188pt；只剩“继续看”一种状态（音乐分区已删，正在听分支已随之删掉）。
// 继续看：副标题显示页面标题如“漫画 · 侦探漫画 第1115话”，没标题显示
// “分区 · x分钟前”，点按走 onHeroClick；没看过时显示默认主卡。
// 主卡虚线圈 104pt 稀疏（8pt 划+7pt 间隙）、右上角装饰 ▶ 34pt 在环心；
// 进度条白色流光效果 5.2 秒单向循环。
import SwiftUI

/// 主卡右上角虚线圈：外圈 104pt 虚线圆，右上角露出半个，
// 白色 0.35、1.5px 虚线，顺时针 26.7 秒一转（0.6 倍速）。
// 主卡本身裁成圆角矩形，所以只露出卡内的半环。
private struct HeroDashedRing: View {
    @State private var angle: Double = 0

    var body: some View {
        Circle()
            .stroke(Color.white.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [8, 7]))
            .frame(width: 104, height: 104)
            .rotationEffect(.degrees(angle))
            .onAppear { angle = 360 }
            .animation(.linear(duration: 26.7).repeatForever(autoreverses: false), value: angle)
    }
}

/// 主卡进度条（流光渐变）：皮肤渐变底 + 一道白光左右流动。纯装饰。
/// 标准版的效果（5.2 秒单向流光，白光宽 140pt）。
private struct HeroProgressBar: View {
    let accent: Color
    let skinGradient: [Color]

    @State private var phase: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(LinearGradient(colors: skinGradient + [accent], startPoint: .leading, endPoint: .trailing))
                // 白光 streak：固定 140pt 宽，每帧只平移位置。
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [Color.clear, Color.white.opacity(0.85), Color.clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 140)
                    .offset(x: phase * geo.size.width - 70)
            }
        }
        .frame(height: 4)
        .onAppear { phase = 1 }
        .animation(.linear(duration: 5.2).repeatForever(autoreverses: false), value: phase)
    }
}

struct HeroCard: View {
    @ObservedObject var store: AppStore

    /// 主卡副标题：记到该分区上次打开的页面标题就显示标题
    ///（比如“漫画 · 侦探漫画 第1115话”），没记到（刚装好/标题读不到）
    /// 就还是原来的“分区 · x分钟前”。
    private func heroSubtitleText(hero: RecentSource?) -> String {
        if let hero = hero {
            if let pageTitle = store.sectionLastTitles[hero.section], !pageTitle.isBlank {
                return "\(SECTION_LABELS[safe: hero.section] ?? SECTION_LABELS[0]) · \(pageTitle)"
            }
            return "\(SECTION_LABELS[safe: hero.section] ?? SECTION_LABELS[0]) · \(relativeTime(hero.timeMillis))"
        }
        return "点进影视，挑一部今晚看"
    }

    var body: some View {
        let hero = store.recent.first
        let heroAccent: Color = SECTION_COLORS[safe: hero?.section ?? 0] ?? SECTION_COLORS[0]
        let skinGradient = skinGradientColors(skin: store.skinIndex)
        let isGlacierBg = store.skinIndex == 1
        // 氛围色（氛围灯关了是 .clear）；“继续看”标签和流光进度条跟氛围色走。
        let ambience = store.ambienceColor
        let labelAccent: Color = store.ambienceLight ? ambience : heroAccent

        TiltCard(
            onClick: {
                if let hero = hero {
                    store.enterSection(hero.section, urlOverride: nil, restoreLastPage: true)
                } else {
                    store.enterSection(0, urlOverride: nil)
                }
            },
            // 主卡用普通手势：普通手势让内层控件优先，不会点一下又同时触发整卡。
            useSimultaneousDrag: false
        ) {
            ZStack {
                // 主卡背景渐变：冰川时半透明（透出照片）、阴影 16pt→6pt；
                // 全息时保持标准版不透明 + 16pt 阴影。
                RoundedRectangle(cornerRadius: 20)
                    .fill(
                        LinearGradient(
                            colors: isGlacierBg
                                ? [heroAccent.opacity(0.35), CARD_BG.opacity(0.40), (skinGradient[safe: 2] ?? heroAccent).opacity(0.20)]
                                : [heroAccent.opacity(0.55), CARD_BG, (skinGradient[safe: 2] ?? heroAccent).opacity(0.25)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                RoundedRectangle(cornerRadius: 20)
                    .stroke(heroAccent.opacity(0.6), lineWidth: 1)
                // 右上角虚线圈：104pt，右上角露出半个，26.7 秒一转。
                // 环从 130pt 缩到 104pt（0.8 倍），偏移 (21pt,-21pt)，圆心位置不变。
                HeroDashedRing()
                    .offset(x: 21, y: -21)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        Text("继续看")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(labelAccent)
                        SoundWave(color: labelAccent)
                    }
                    Spacer()
                    Text(verbatim: hero?.name ?? "影视")
                        .font(.display(24))
                        .foregroundColor(TEXT)
                        .lineLimit(1)
                    Text(verbatim: heroSubtitleText(hero: hero))
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
                    .lineLimit(1)
                    .padding(.top, 4)
                    // 断点续看：主卡是影视源、且上次看的视频就是这个站的，
                    // 才显示“上次看到 mm:ss”；有时长再画一条细的真实进度条
                    //（没有时长不画，不编比例）。下面的流光进度条是标准版装饰，原样保留不动。
                    if let hero = hero, hero.section == 0,
                       let lastWatch = store.lastWatch, sameHost(hero.url, lastWatch.pageUrl) {
                        Text("上次看到 \(formatMmSs(lastWatch.posSec))")
                            .font(.system(size: 12))
                            .foregroundColor(SUBTITLE)
                            .padding(.top, 2)
                        if lastWatch.durSec > 10 {
                            ThinProgressBar(fraction: lastWatch.posSec / lastWatch.durSec, color: heroAccent)
                                .padding(.top, 6)
                        }
                    }
                    HeroProgressBar(accent: labelAccent, skinGradient: skinGradient)
                        .padding(.top, 10)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(18)
                // 右上角装饰 ▶，放在虚线环的圆心里。
                // 34pt，圆心和虚线环圆心重合（卡片右上角往里 31pt、往下 31pt 处）。
                Text("▶")
                    .font(.system(size: 18))
                    .foregroundColor(heroAccent)
                    .frame(width: 34, height: 34)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .offset(x: -14, y: 14)
            }
        }
        .frame(height: 188)
        .shadow(color: Color.black.opacity(isGlacierBg ? 0.25 : 0.45), radius: isGlacierBg ? 6 : 16, x: 0, y: 4)
        // 主卡氛围色外光晕：氛围灯关了 ambience 是 .clear，光晕自动隐身。
        .shadow(color: ambience.opacity(0.45), radius: 18, x: 0, y: 0)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal, 16)
        // 2026-11-23：主页要一屏放得下——主卡上下边距 8/4→4/2。
        .padding(.top, 4)
        .padding(.bottom, 2)
    }
}

extension String {
    var isBlank: Bool {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
