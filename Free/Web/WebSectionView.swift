// WebSectionView —— 网页分区页（照 SectionUi.kt 的 SectionBar /
// SourcePanel / AddSourcePanel + MainActivity 的分区页结构搬运）
// 内容：分区栏 + 源下拉面板 + 添加源面板 + FreeWebView 全屏区域。
// 错误页由根视图处理，这里不画。
//
// 与模块 A（AppStore）的接线约定（AppStore 由 A 定义，这里只按合同名调用，
// 不在 B 里重定义；若 A 的名字不同，以 A 为准改这里的调用点）：
// - store.sectionDef(_:) -> SectionDef（label / selectorLabel /
//   keepOneToast / addLabel）
// - store.sources(for:) -> [SourceItem]（name / url）
// - store.currentSourceIndex(for:) -> Int
// - store.selectSource(section:index:)（切源：记最近源、直接开新源首页；
//   不要搜上一个源正在播的视频——用户明确删了这个功能）
// - store.deleteSource(section:index:)（只剩 1 个时按 keepOneToast 提示不删）
// - store.isFavorite(section:source:) / store.toggleFavorite(section:source:)
// - store.saveCustomSource(section:name:url:)（空地址/格式/最多 6 个/查重
//   的校验在 AppStore 里做，与安卓 saveCustomSource 一致）
// - store.showHome()（回主页）
// - store.webEngine（共享 WebEngine）
// - store.mangaFullscreen / store.gameFullscreen（漫画/游戏全屏时隐藏分区栏）

import SwiftUI

struct WebSectionView: View {
    var section: Int
    @ObservedObject var store: AppStore

    /// 面板开关状态存在 AppStore（panelSection / addPanelSection），
    /// 这样 pressBack 才能从外面关面板；这里只读，不再本地存。
    private var panelOpen: Bool { store.panelSection == section }
    private var addPanelOpen: Bool { store.addPanelSection == section }
    @State private var addName = ""
    @State private var addURL = ""

    /// 分区专属色（安卓 SECTION_COLORS；影视青/漫画紫/小说绿/游戏蓝，
    /// 其余分区沿用概念色，不重新设计）。
    private var accent: Color {
        switch section {
        case 0: return Color(red: 0.0, green: 0.898, blue: 1.0)      // 影视 #00E5FF
        case 1: return Color(red: 0.545, green: 0.361, blue: 0.965)  // 漫画 #8B5CF6
        case 2: return Color(red: 0.204, green: 0.961, blue: 0.773)  // 小说 #34F5C5
        case 3: return Color(red: 0.302, green: 0.486, blue: 0.996)  // 游戏 #4D7CFE
        case 4: return Color(red: 0.965, green: 0.65, blue: 0.122)   // 音乐琥珀
        case 5: return Color(red: 0.49, green: 0.83, blue: 0.99)    // 学习冰川蓝
        default: return Color(red: 0.49, green: 0.83, blue: 0.99)   // 学习冰川蓝
        }
    }

    /// 漫画/游戏全屏时隐藏分区栏（读 store.mangaFullscreen/gameFullscreen）。
    private var barHidden: Bool {
        (section == 1 && store.mangaFullscreen) || (section == 3 && store.gameFullscreen)
    }

    private var def: SectionDef { store.sectionDef(section) }
    private var sources: [SourceItem] { store.sources(for: section) }
    private var currentIndex: Int { store.currentSourceIndex(for: section) }

    private var currentSourceName: String {
        guard !sources.isEmpty else { return "" }
        let index = min(max(currentIndex, 0), sources.count - 1)
        return sources[index].name
    }

    var body: some View {
        VStack(spacing: 0) {
            if !barHidden {
                sectionBar
                if panelOpen {
                    sourcePanel
                }
                if addPanelOpen {
                    addSourcePanel
                }
            }
            ZStack {
                FreeWebView(engine: store.webEngine)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                // 浏览区描边光晕（B3）：氛围灯和分区跟随都开才画；漫画/游戏全屏时
                // 藏起来，不挡全屏体验。不挡点击。
                if store.ambienceLight && store.ambienceSectionFollow && !barHidden {
                    Rectangle()
                        .strokeBorder(store.sectionAmbienceColor.opacity(0.55), lineWidth: 2)
                        .shadow(color: store.sectionAmbienceColor.opacity(0.5), radius: 6)
                        .allowsHitTesting(false)
                }
            }
        }
        .background(Color(red: 0.02, green: 0.023, blue: 0.06))
    }

    // MARK: - SectionBar（分区名 + 选择器按钮 + 主页按钮）

    private var sectionBar: some View {
        HStack(spacing: 8) {
            Text(def.label)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(accent)
            Button {
                store.togglePanel(section: section)
            } label: {
                HStack {
                    Text("\(def.selectorLabel)：\(currentSourceName) ▼")
                        .font(.system(size: 14))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.08))
                .cornerRadius(8)
            }
            Button("‹ 主页") {
                store.hideAllPanels()
                store.showHome()
            }
            .font(.system(size: 14))
            .foregroundColor(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.08))
            .cornerRadius(8)
        }
        .padding(8)
        // 分区栏底色染氛围色（B1）：跟随关了 sectionAmbienceColor 是 .clear，看不见。
        .background(
            ZStack {
                Color.white.opacity(0.05)
                store.sectionAmbienceColor.opacity(0.12)
            }
        )
    }

    // MARK: - SourcePanel（源列表：点行切源、当前源标记、★ 收藏、删除、“＋ 添加源”）

    private var sourcePanel: some View {
        VStack(spacing: 0) {
            ForEach(sources.indices, id: \.self) { i in
                let source = sources[i]
                let isCurrent = (i == currentIndex)
                HStack(spacing: 4) {
                    Button {
                        store.selectSource(section: section, index: i)
                        store.hideAllPanels()
                    } label: {
                        HStack {
                            Text(source.name + (isCurrent ? " ✓" : ""))
                                .font(.system(size: 14))
                                .foregroundColor(isCurrent ? accent : .white)
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 10)
                    }
                    // ★：收藏/取消收藏（点星不进分区，只改收藏状态）。
                    Button(store.isFavorite(section: section, source: source) ? "★" : "☆") {
                        store.toggleFavorite(section: section, source: source)
                    }
                    .font(.system(size: 16))
                    .foregroundColor(store.isFavorite(section: section, source: source) ? accent : .white.opacity(0.7))
                    .padding(.horizontal, 6)
                    Button("删除") {
                        store.deleteSource(section: section, index: i)
                    }
                    .font(.system(size: 14))
                    .foregroundColor(.white.opacity(0.8))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.08))
                    .cornerRadius(6)
                }
            }
            Button(def.addLabel) {
                store.panelSection = nil
                store.addPanelSection = section
            }
            .font(.system(size: 14))
            .foregroundColor(accent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
        .background(
            ZStack {
                Color.white.opacity(0.05)
                store.sectionAmbienceColor.opacity(0.12)
            }
        )
    }

    // MARK: - AddSourcePanel（名字 + 地址 + 保存/取消）

    private var addSourcePanel: some View {
        VStack(spacing: 8) {
            TextField("源名称", text: $addName)
                .textFieldStyle(.plain)
                .padding(10)
                .background(Color.white.opacity(0.08))
                .cornerRadius(8)
                .foregroundColor(.white)
            TextField("网址，如 https://example.com", text: $addURL)
                .textFieldStyle(.plain)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .padding(10)
                .background(Color.white.opacity(0.08))
                .cornerRadius(8)
                .foregroundColor(.white)
            HStack(spacing: 8) {
                Button("保存") {
                    store.saveCustomSource(section: section, name: addName, url: addURL)
                    addName = ""
                    addURL = ""
                    store.addPanelSection = nil
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(accent)
                .cornerRadius(8)
                Button("取消") {
                    addName = ""
                    addURL = ""
                    store.addPanelSection = nil
                }
                .font(.system(size: 14))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Color.white.opacity(0.08))
                .cornerRadius(8)
            }
        }
        .padding(12)
        .background(
            ZStack {
                Color.white.opacity(0.05)
                store.sectionAmbienceColor.opacity(0.12)
            }
        )
    }
}
