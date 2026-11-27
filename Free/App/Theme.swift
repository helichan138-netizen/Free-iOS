// Theme.swift —— 主题色 / 皮肤 / 语录 / 心情 / 盲盒池
// 照抄 FreeUi.kt（Concept 4.0「全息轨道」深色主题，2026-11-16 用户定版）。
// 颜色值一字未改；顺序与 MainActivity.sections 对应。
import SwiftUI

/// ARGB 8 位十六进制转 Color，例如 0xFF05060F、0x22FFB020（含透明度）。
extension Color {
    init(hex: UInt32) {
        let a = Double((hex >> 24) & 0xFF) / 255.0
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, opacity: a)
    }
}

let BG = Color(hex: 0xFF05060F)
let SURFACE = Color(hex: 0xFF0A0C1E)
let CARD_BG = Color(hex: 0xFF10142E)
let TEXT = Color(hex: 0xFFEEF2FF)
let SUBTITLE = Color(hex: 0xFF8B93B8)
let CYAN = Color(hex: 0xFF00E5FF)
let VIOLET = Color(hex: 0xFF8B5CF6)
let MINT = Color(hex: 0xFF34F5C5)
let BLUE = Color(hex: 0xFF4D7CFE)
let PINK = Color(hex: 0xFFFF2E93)
let BORDER = Color(hex: 0xFF232946)
let DOT_OFF = Color(hex: 0xFF2A2F4A)
let AMBER = Color(hex: 0xFFFFB020)
/// 分区专属色，顺序与 sectionDefs 对应：
/// 影视 / 漫画 / 小说 / 游戏 / 美食 / 学习（冰川蓝）/ 新闻（新闻红）/ 每日推荐（推荐粉）。
let SECTION_COLORS: [Color] = [CYAN, VIOLET, MINT, BLUE, Color(hex: 0xFFFF7A1A), Color(hex: 0xFF7DD3FC), Color(hex: 0xFFEF4444), Color(hex: 0xFFEC4899)]

/// 分区名，顺序与 sectionDefs 对应。
let SECTION_LABELS = ["影视", "漫画", "小说", "游戏", "美食", "学习", "吃瓜", "精选"]

/// 品牌全息渐变：电光青 → 紫罗兰 → 脉冲粉（标题、主卡、选中态用）。
let BRAND_GRADIENT_COLORS: [Color] = [CYAN, VIOLET, PINK]

/// 氛围色（我的页可选，点一下切换主页光晕色，存 UserDefaults）：
/// 极光 / 落日 / 深海 / 朱砂 / 冰川蓝 / 薄荷绿 / 月光银 / 极光紫。
let AMBIENCE_COLORS: [(String, Color)] = [
    ("极光", CYAN),
    ("落日", Color(hex: 0xFFFF9A3C)),
    ("深海", Color(hex: 0xFF2563EB)),
    ("朱砂", Color(hex: 0xFFE11D48)),
    ("冰川蓝", Color(hex: 0xFF7DD3FC)),
    ("薄荷绿", Color(hex: 0xFF34D399)),
    ("月光银", Color(hex: 0xFFE2E8F0)),
    ("极光紫", Color(hex: 0xFFA78BFA)),
]

/// 氛围色 hex（与 AMBIENCE_COLORS 一一对应，供网页染色 JS 用）。
let AMBIENCE_HEX = ["#00E5FF", "#FF9A3C", "#2563EB", "#E11D48", "#7DD3FC", "#34D399", "#E2E8F0", "#A78BFA"]

/// 换肤（我的页可切换）：0 全息（现有，电光青→紫罗兰→脉冲粉）；
/// 1 冰川（新增冷色系，冰蓝→银白→薄荷）。
let SKIN_NAMES = ["全息", "冰川"]
let SKIN_GRADIENTS: [[Color]] = [
    BRAND_GRADIENT_COLORS,
    [Color(hex: 0xFF7DD3FC), Color(hex: 0xFFE2E8F0), Color(hex: 0xFF6EE7B7)],
]

/// 换肤改整个主页配色（2026-11-16 用户定版）：每套皮肤一套主页主题色。
/// 全息 = 现有深色全息；冰川 = 深海冰蓝（冷色深底，流星/冰川照片都看得见）。
struct HomeTheme {
    let bg: Color
    let surface: Color
    let cardBg: Color
    let text: Color
    let subtitle: Color
    let border: Color
}

let SKIN_THEMES: [HomeTheme] = [
    HomeTheme(bg: BG, surface: SURFACE, cardBg: CARD_BG, text: TEXT, subtitle: SUBTITLE, border: BORDER),
    HomeTheme(
        bg: Color(hex: 0xFF071A2B),
        surface: Color(hex: 0xFF0D2438),
        cardBg: Color(hex: 0xFF123049),
        text: Color(hex: 0xFFEAF6FF),
        subtitle: Color(hex: 0xFF8FB8D8),
        border: Color(hex: 0xFF1E4A6B)
    ),
]

/// 当前皮肤的横向渐变（顶栏标题、问候高亮用）。
func skinLinearGradient(skin: Int) -> LinearGradient {
    let colors = SKIN_GRADIENTS[skin.coerceIn(0, SKIN_GRADIENTS.count - 1)]
    return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
}

func skinGradientColors(skin: Int) -> [Color] {
    SKIN_GRADIENTS[skin.coerceIn(0, SKIN_GRADIENTS.count - 1)]
}

/// 语录日签（主页）：内置语录，按日期轮换，点一下换一句（古典诗词，公有领域）。
let DAILY_QUOTES: [(String, String)] = [
    ("山重水复疑无路，柳暗花明又一村。", "陆游"),
    ("长风破浪会有时，直挂云帆济沧海。", "李白"),
    ("不积跬步，无以至千里。", "《荀子》"),
    ("海内存知己，天涯若比邻。", "王勃"),
    ("纸上得来终觉浅，绝知此事要躬行。", "陆游"),
    ("沉舟侧畔千帆过，病树前头万木春。", "刘禹锡"),
    ("会当凌绝顶，一览众山小。", "杜甫"),
]

/// 心情模式（主页）：四个心情，各一句对应的推荐语。
let MOODS: [(String, String)] = [
    ("开心", "心情正好，来部喜剧或者热血番，把快乐拉满。"),
    ("丧", "丧的时候就听首舒缓的歌，或者学几个新单词，慢慢把心情拉回来。"),
    ("无聊", "无聊就开个随机盲盒，让 App 替你决定今晚看什么。"),
    ("失眠", "睡不着别刷剧了，看本小说慢慢困，或者听首舒缓的音乐。"),
]

/// 随机盲盒的抽奖池：热门片名 / 书名 / 漫名 / 游戏名（分区，标题）。
/// 抽到后直接在该分区当前源里搜这个标题，出搜索结果（成品），
/// 而不是只打开源的首页再让用户自己搜。
let BLIND_TITLES: [(Int, String)] = [
    // 影视。
    (0, "庆余年"),
    (0, "狂飙"),
    (0, "繁花"),
    (0, "甄嬛传"),
    (0, "流浪地球"),
    (0, "哪吒之魔童闹海"),
    (0, "唐朝诡事录"),
    (0, "漫长的季节"),
    (0, "去有风的地方"),
    (0, "仙剑奇侠传"),
    // 漫画。
    (1, "一人之下"),
    (1, "斗罗大陆"),
    (1, "斗破苍穹"),
    (1, "镇魂街"),
    (1, "镖人"),
    (1, "伍六七"),
    (1, "罗小黑战记"),
    (1, "鬼灭之刃"),
    // 小说。
    (2, "庆余年"),
    (2, "斗破苍穹"),
    (2, "凡人修仙传"),
    (2, "诡秘之主"),
    (2, "盗墓笔记"),
    (2, "三体"),
    (2, "活着"),
    (2, "斗罗大陆"),
    // 游戏。
    (3, "超级马里奥"),
    (3, "塞尔达传说"),
    (3, "宝可梦"),
    (3, "街头霸王"),
    (3, "拳皇"),
    (3, "合金弹头"),
    (3, "魂斗罗"),
    (3, "吃豆人"),
]

// MARK: - 字体
//
// 安卓 DISPLAY_FONT 是 Unbounded（可变字重，标题与分区名用它，正文用系统字体）。
// 本工程里没有字体文件，标题与分区名用系统加粗字体代替；
// 日后把 Unbounded 字体文件加进工程后，把 displayFont 改成 .custom("Unbounded", ...)
// 即可，调用点不用动。

extension Font {
    /// 展示字体：安卓版 Unbounded 的代替品（系统加粗字体）。
    static func display(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .default)
    }
}

extension Int {
    func coerceIn(_ lower: Int, _ upper: Int) -> Int {
        Swift.min(Swift.max(self, lower), upper)
    }
}
