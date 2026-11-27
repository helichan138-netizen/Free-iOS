// HomeView.swift —— 首页（HomeUi.kt 的 HomeScreen / HomeMainTab）
// 首页（可滚动，C 版「全息轨道」定版 2026-11-16）：
// 顶部四标签（主页 / 追更 / AI精选 / 心情，分段式，默认主页）；
// 主页标签页：问候 + 继续看主卡 + 8 个轨道分区钮（两排，每排 4 个）+ 语录日签；
// 追更标签页：最近打开的源（最多 20 条，第一条带声波）；
// AI精选标签页：各分区当前源快捷入口。
// 心情标签页：心情模式 + 随机盲盒。
// 背景是流星雨 + 氛围色光晕（只在背景层）。
// 用户决定：时段问候和时段背景图全部去掉，只保留黑夜流星背景，
// 问候改成固定的一句。
import SwiftUI

struct HomeScreen: View {
    @ObservedObject var store: AppStore

    @State private var tab = 0

    /// 主页标题彩蛋：连点主标题 5 下，掉出一只小鲸鱼 + 一句随机祝福，3 秒后收掉。
    @State private var titleEggClicks = 0
    @State private var titleEggMessage: String? = nil

    private static let titleEggMessages = [
        "咕一下，烦恼都飘走～",
        "今天也要开开心心～",
        "宝藏就在你手里～",
        "咕鲸给你打气：加油～",
        "好运正在赶来的路上～",
        "今天也要元气满满～",
    ]

    var body: some View {
        let theme = SKIN_THEMES[store.skinIndex]
        let skinGradient = skinGradientColors(skin: store.skinIndex)
        // 氛围色（氛围灯关了就是 .clear，各处光晕共用）。
        let glowColor: Color = store.ambienceColor
        // 四标签选中态渐变：氛围灯开时跟氛围色走，关了用原来的青→紫。
        let selectedTabGradient = store.ambienceLight
            ? LinearGradient(colors: [glowColor.opacity(0.45), glowColor.opacity(0.15)], startPoint: .leading, endPoint: .trailing)
            : LinearGradient(colors: [CYAN.opacity(0.35), VIOLET.opacity(0.35)], startPoint: .leading, endPoint: .trailing)

        ZStack {
            // 底色：全息皮肤（skin 0）的整页纵向微渐变（上深青 → 中微亮 → 下 #05060F），
            // 替代平板底色——之前顶部光晕 380pt 结束、底部角光晕还没到，
            // 中间（轨道网格区）只有平板 #05060F，看着像一条黑色断层。
            if store.skinIndex == 0 {
                LinearGradient(
                    gradient: Gradient(stops: [
                        .init(color: Color(hex: 0xFF0B1A2E), location: 0),
                        .init(color: Color(hex: 0xFF12293D), location: 0.5),
                        .init(color: BG, location: 1),
                    ]),
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            }
            // 背景：换肤。
            // 全息（skin 0）= 黑夜流星背景；
            // 冰川（skin 1）= 用户上传的北极冰川照片（Resources/glacier.jpg），
            // 照片上加一层很淡的深色遮罩，保证亮照片上的白色文字清晰。
            if store.skinIndex == 1 {
                Image("glacier")
                    .resizable()
                    .scaledToFill()
                    .ignoresSafeArea()
                LinearGradient(
                    colors: [Color.black.opacity(0.28), Color.black.opacity(0.08), Color.black.opacity(0.22)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            } else if tab == 0 {
                // 流星雨只在主页标签页显示；切到追更 / AI精选 / 心情时
                // 不渲染，省电。动画本身不删，切回主页标签页立即续跑。
                // 流星拖尾染成氛围色（氛围灯关了用原来的各自分区色）。
                MeteorShower(ambienceTint: store.ambienceLight ? glowColor : nil)
            }
            // 氛围色光晕（氛围灯关了就不画）：方案 A 只留顶部一团淡光晕。
            // 之前是顶部 + 中部 + 底部三团共五团叠加，实机上拼出竖条/硬边
            //（2026-11-20 6e9466fd 只改 endRadius 没根治，用户装 Build #74 仍是竖条）。
            // 单层光晕 + 平滑底色渐变就不会再拼出竖条。强度用户定 0.4；
            // 冰川皮肤是亮照片，光晕容易被冲淡，提到 0.5。
            // 关键：RadialGradient 的 endRadius 必须 ≤ 框的一半（框宽/高 ÷ 2），
            // 渐变要在框内褪到全透明；endRadius 比框大时，渐变到框边还没褪完就被
            // 框裁掉，留下一圈硬边。
            if store.ambienceLight {
                let glowOpacity: Double = store.skinIndex == 1 ? 0.5 : 0.4
                RadialGradient(
                    colors: [glowColor.opacity(glowOpacity), Color.clear],
                    center: .center,
                    startRadius: 0,
                    endRadius: 180
                )
                .frame(height: 360)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .allowsHitTesting(false)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: 0).id("homeTop")
                        // 问候：固定一句。
                        // 主标题“一起来挖掘属于你的宝藏吧！”、
                        // 副标题“别拥有一双国宝的同款双眼~~”。
                        // 按主标题渐变规矩，“你的宝藏”四字做高亮渐变；
                        // 渐变跟皮肤走，换肤时标题渐变跟着变
                        //（全息青→紫→粉 / 冰川冰蓝→银白→薄荷），换肤一眼就能看出来。
                        HStack(spacing: 0) {
                            Text("一起来挖掘属于")
                                .font(.display(26))
                                .foregroundColor(theme.text)
                            Text("你的宝藏")
                                .font(.display(26))
                                .foregroundStyle(skinLinearGradient(skin: store.skinIndex))
                            Text("吧！")
                                .font(.display(26))
                                .foregroundColor(theme.text)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        // 2026-11-23：主页要一屏放得下、不下拉——问候顶边 12→8。
                        .padding(.top, 8)
                        // 标题彩蛋：连点主标题 5 下，小鲸鱼出来送一句祝福。
                        .onTapGesture {
                            titleEggClicks += 1
                            if titleEggClicks >= 5 {
                                titleEggClicks = 0
                                titleEggMessage = Self.titleEggMessages.randomElement()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                                    titleEggMessage = nil
                                }
                            }
                        }
                        Text("别拥有一双国宝的同款双眼~~")
                            .font(.system(size: 13))
                            .foregroundColor(theme.subtitle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.top, 4)
                            .padding(.bottom, 4)
                        if let titleEggMessage {
                            HStack(spacing: 6) {
                                Text("🐳")
                                    .font(.system(size: 20))
                                Text(titleEggMessage)
                                    .font(.system(size: 13))
                                    .foregroundColor(theme.text)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.top, 2)
                            .padding(.bottom, 4)
                        }
                        // 四标签（分段式）：主页 / 追更 / AI精选 / 心情。
                        HStack(spacing: 0) {
                            ForEach(["主页", "追更", "AI精选", "心情"].indices, id: \.self) { i in
                                let label = ["主页", "追更", "AI精选", "心情"][i]
                                Button(action: { tab = i }) {
                                    Text(label)
                                        .font(.display(14, weight: tab == i ? .bold : .regular))
                                        .foregroundColor(tab == i ? theme.text : theme.subtitle)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(
                                            tab == i
                                                ? selectedTabGradient
                                                : LinearGradient(colors: [Color.clear, Color.clear], startPoint: .leading, endPoint: .trailing),
                                            in: RoundedRectangle(cornerRadius: 12)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .background(theme.cardBg, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.border, lineWidth: 1))
                        .padding(.horizontal, 16)
                        // 2026-11-23：主页要一屏放得下——标签上下边距 8/4→4/2。
                        .padding(.top, 4)
                        .padding(.bottom, 2)

                        switch tab {
                        case 0:
                            HomeMainTab(store: store, skinGradient: skinGradient)
                        case 1:
                            HomeFollowTab(
                                recent: store.recent,
                                lastWatch: store.lastWatch,
                                onRecentClick: { item in
                                    store.enterSection(item.section, urlOverride: item.url)
                                }
                            )
                        case 2:
                            HomeAiTab(
                                aiPicks: store.aiPickItems,
                                onAiPickClick: { section in
                                    store.enterSection(section, urlOverride: nil)
                                }
                            )
                        default:
                            HomeMoodTab(
                                onBlindTitleClick: { pick in
                                    store.openBlindSearch(section: pick.section, title: pick.title)
                                }
                            )
                        }
                    }
                }
                .onChange(of: store.homeScrollToTopRequest) { _ in
                    withAnimation { proxy.scrollTo("homeTop", anchor: .top) }
                }
            }
        }
    }
}

/// 主页标签页：主卡 + 8 个轨道分区钮（两排）+ 语录日签。
private struct HomeMainTab: View {
    @ObservedObject var store: AppStore
    let skinGradient: [Color]

    var body: some View {
        VStack(spacing: 0) {
            HeroCard(store: store)
            // 圆形分区卡网格（用户 2026-11-20 22:36 定做成圆的，22:46 选方案 B
            // 水滴涟漪动效）：4 列 × 2 行圆卡，点按泛水波纹、长按换位置，
            // 都和原来一致。
            SectionCardGrid(items: store.gridItems, selectedSection: store.moveSelected, onGridClick: { section in
                store.gridButtonTapped(section)
            }, onLongPress: { section in
                store.startMoveMode(section: section)
            })
            // 换位置模式提示条：告诉用户现在点分区是换位置，点“完成”退出。
            if store.moveMode {
                HStack(spacing: 10) {
                    Text(store.moveSelected.map { "已选【\(SECTION_LABELS[safe: $0] ?? "")】，再点一个分区换位置" } ?? "点一个分区选中它，再点另一个换位置")
                        .font(.system(size: 13))
                        .foregroundColor(TEXT)
                    Spacer()
                    Button("完成") { store.exitMoveMode() }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(PINK)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(CARD_BG)
                .cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(BORDER, lineWidth: 1))
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }
            // 发财哆啦A梦图（2026-11-23 用户定：跑步 5 只删掉、语录移到
            // “我的”页，主页空位用这张图填；不改其他排版和大小）。
            // 图按原来语录卡的宽度放（左右各 16），16:9 原比例满宽，
            // 约 209pt 高，正好占掉语录 + 5 只哆啦A梦那整块；底栏上
            // 只留一点空（底边距 8），看着不挤。图是满幅插画、内容
            // 贴边，不做裁切拉高（会切到“发财”大字）。
            // 读图走 UIImage(named:)（SwiftUI Image("名") 对包里
            // 散放的图不一定找得到，会空白）。
            fortuneImage
                // 2026-11-23：主页要一屏放得下——图底边距 8→4。
                .padding(.bottom, 4)
        }
    }

    /// 发财哆啦A梦图：包根目录找不到时到 Resources/ 子目录兜底。
    private var fortuneImage: some View {
        Group {
            if let uiImage = UIImage(named: "fortune-doraemon") {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFit()
            } else if let url = Bundle.main.url(forResource: "fortune-doraemon", withExtension: "png", subdirectory: "Resources"),
                      let data = try? Data(contentsOf: url),
                      let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFit()
            }
        }
        .frame(maxWidth: .infinity)
        // 2026-11-23 晚：上次限高 180 收过头了，底下空出约 35pt（用户报
        // “留空太多”）；实测整页原来只超约 19pt，间距收的 28pt 已够，
        // 图放回 200 高（满宽约 204pt），底下只留约 12pt 空。
        // scaledToFit 不拉伸不变形，图居中放。
        .frame(height: 200)
        .padding(.horizontal, 16)
        .cornerRadius(12)
    }
}
