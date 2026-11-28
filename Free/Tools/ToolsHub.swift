// ToolsHub.swift —— 工具分区首页（21 个小工具的入口；2026-11-23 用户删了
// 万年历 / 进制转换 / 摩斯电码 / 毒鸡汤 / 笑话语录 / 脑筋急转弯 /
// 随机诗经 / 随机名言 / 天气 9 个，只剩 8 个；2026-11-24 用户又加了
// 暮光里的 23 个（去掉提取桌面壁纸、提取锁屏壁纸、配音生成器 3 个），
// 现共 21 个：查询 4 / 媒体 12 / 生活 5；2026-11-24 用户又删了 BMI 指数、文案审查、
// 生活常识、纯色图制作、带壳截图、PDF阅读器 6 个，文本工具组随之撤掉；2026-11-24 23:26 用户又删了汽车销量排行、收视率排行 2 个）。
// 点某工具时全屏覆盖式打开该工具 view（条件渲染，不用 NavigationStack /
// NavigationLink）；顶部返回按钮把 store.selectedTool 置 nil 回到工具列表。
// 各工具 view 的名字按并行分工的约定引用（不要自改）：
// MBTITestView / HistoryTodayView /
// ChinaBoxOfficeView /
// NovelHotListView /
// DailyBriefingView / ScreenRulerView /
// FocusTrainingView / MetalDetectorView / BasicCalculatorView /
// BingWallpaperView / MediaToolsView / GridCutView / ImageCompressView /
// ImageColorPickerView / ImageThemeColorView /
// ReferenceColorView / Md3ColorView / GradientReferenceView /
// ColorPaletteView / ColorPickerToolView /
// WatermarkView。
import SwiftUI

/// 21 个工具的标识（顺序与工具列表的分组顺序一致）。
enum ToolID: String, CaseIterable {
    case mbti, historyToday
    case boxOffice, novelHot
    case bingWallpaper, mediaTools, gridCut, imageCompress
    case imagePicker, themeColor, referenceColor, md3Color, gradientRef
    case paletteRef, colorPicker, watermark
    case briefing, ruler, focus, metal, calculator

    /// 卡片主标题。
    var title: String {
        switch self {
        case .mbti: return "MBTI测试"
        case .historyToday: return "历史上的今天"
        case .boxOffice: return "中国票房总榜"
        case .novelHot: return "小说热榜"
        case .bingWallpaper: return "必应壁纸"
        case .mediaTools: return "多媒体工具"
        case .gridCut: return "九宫格切图"
        case .imageCompress: return "图片压缩"
        case .imagePicker: return "图片取色"
        case .themeColor: return "图片主题色"
        case .referenceColor: return "参考色"
        case .md3Color: return "MD3参考色"
        case .gradientRef: return "渐变色参考"
        case .paletteRef: return "配色参考"
        case .colorPicker: return "调色板"
        case .watermark: return "图片水印"
        case .briefing: return "每日早报"
        case .ruler: return "屏幕尺子"
        case .focus: return "专注力训练"
        case .metal: return "金属探测器"
        case .calculator: return "计算器"
        }
    }

    /// 卡片副标题。
    var subtitle: String {
        switch self {
        case .mbti: return "93 道题，测测你的人格类型"
        case .historyToday: return "今天发生过什么大事"
        case .boxOffice: return "历年票房排行"
        case .novelHot: return "热门小说榜单"
        case .bingWallpaper: return "每天一张必应壁纸"
        case .mediaTools: return "视频合成/拆分/取帧"
        case .gridCut: return "一张图切成九宫格"
        case .imageCompress: return "压小图片体积"
        case .imagePicker: return "点一点取图片颜色"
        case .themeColor: return "提取图片主题色"
        case .referenceColor: return "491 个标准色卡"
        case .md3Color: return "Material 3 配色板"
        case .gradientRef: return "178 组渐变配色"
        case .paletteRef: return "104 组三色方案"
        case .colorPicker: return "HSL 色轮取色"
        case .watermark: return "给图片加水印"
        case .briefing: return "每天早上的一份简报"
        case .ruler: return "量一量屏幕上的长度"
        case .focus: return "练一练注意力和反应"
        case .metal: return "测测周围的磁场强度"
        case .calculator: return "算算术"
        }
    }
}

struct ToolsHubView: View {
    // 详情状态放 store.selectedTool（AppStore 的 @Published），顶栏返回和
    // 左滑返回才能先关详情回列表；原来是这里的 @State，pressBack 看不见，
    // 工具里按返回直接回了主页（2026-11-23 用户报）。
    let store: AppStore

    /// 四组工具（顺序：查询 / 文本 / 媒体 / 生活）。
    private static let toolGroups: [(title: String, tools: [ToolID])] = [
        ("查询工具", [.mbti, .historyToday, .boxOffice, .novelHot]),
        ("媒体工具", [.bingWallpaper, .mediaTools, .gridCut, .imageCompress, .imagePicker, .themeColor, .referenceColor, .md3Color, .gradientRef, .paletteRef, .colorPicker, .watermark]),
        ("生活工具", [.briefing, .ruler, .focus, .metal, .calculator]),
    ]

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    var body: some View {
        ZStack {
            ScrollView {
                VStack(spacing: 0) {
                    HomeSectionHeader(
                        mark: "◆", markColor: CYAN, title: "工具", hint: "点一张卡片打开"
                    )
                    ForEach(Self.toolGroups, id: \.title) { group in
                        SectionTitle(text: group.title)
                            .padding(.horizontal, 16)
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(group.tools, id: \.self) { tool in
                                toolCard(tool)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    Spacer()
                        .frame(height: 16)
                }
            }
            // 工具详情：全屏覆盖式条件渲染，顶部带返回按钮。
            if let tool = store.selectedTool {
                VStack(spacing: 0) {
                    HStack {
                        Button(action: { store.selectedTool = nil }) {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 13, weight: .medium))
                                Text("返回")
                                    .font(.system(size: 14, weight: .medium))
                            }
                            .foregroundColor(TEXT)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .padding(.top, 4)
                    toolView(for: tool)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(BG.ignoresSafeArea())
            }
        }
    }

    private func toolCard(_ tool: ToolID) -> some View {
        Button(action: {
            // 左滑误触：工具列表左滑回主页时，抬手可能误触卡片进详情
            //（和 2026-11-29 游戏/吃瓜误触同根因；UIKit 触摸取消拦不住
            // 抬手时触发的点按）。左滑后 0.5 秒内忽略点按。
            if EdgeSwipeTapGuard.suppressed { return }
            store.selectedTool = tool
        }) {
            VStack(alignment: .leading, spacing: 6) {
                Text(tool.title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(TEXT)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(tool.subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(SUBTITLE)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(CARD_BG)
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(BORDER, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func toolView(for tool: ToolID) -> some View {
        switch tool {
        case .mbti:
            MBTITestView()
        case .historyToday:
            HistoryTodayView()
        case .boxOffice:
            ChinaBoxOfficeView()
        case .novelHot:
            NovelHotListView()
        case .bingWallpaper:
            BingWallpaperView()
        case .mediaTools:
            MediaToolsView()
        case .gridCut:
            GridCutView()
        case .imageCompress:
            ImageCompressView()
        case .imagePicker:
            ImageColorPickerView()
        case .themeColor:
            ImageThemeColorView()
        case .referenceColor:
            ReferenceColorView()
        case .md3Color:
            Md3ColorView()
        case .gradientRef:
            GradientReferenceView()
        case .paletteRef:
            ColorPaletteView()
        case .colorPicker:
            ColorPickerToolView()
        case .watermark:
            WatermarkView()
        case .briefing:
            DailyBriefingView()
        case .ruler:
            ScreenRulerView()
        case .focus:
            FocusTrainingView()
        case .metal:
            MetalDetectorView()
        case .calculator:
            BasicCalculatorView()
        }
    }
}
