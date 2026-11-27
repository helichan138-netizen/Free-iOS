// MineView.swift —— 我的页（MineUi.kt）
// 氛围色 / 换肤 / 氛围灯 / 时光胶囊 / 观影足迹 / 彩蛋。
// 氛围色、换肤、氛围灯改了立刻写回 UserDefaults，主页回来就跟变，不用等 onPause。
// 时光胶囊存在本机，不上传。
import Combine
import SwiftUI
import WebKit

struct MineScreen: View {
    @ObservedObject var store: AppStore

    @State private var capsuleText = ""
    @State private var capsuleDate = ""
    @State private var capsuleSaved = ""
    /// 存了胶囊后输入区收起来（只显示已存的胶囊）；点“写新的胶囊”再打开。
    @State private var showCapsuleForm = true
    /// 保存时的校验提示（内容为空 / 日期格式不对）。
    @State private var capsuleError = ""
    /// 保存成功后闪一下“已保存 ✓”。
    @State private var capsuleSavedFlash = false
    @State private var eggClicks = 0
    @State private var eggShow = false
    /// 小鲸鱼彩蛋：彩蛋弹出来后，点小鲸鱼换一句随机祝福；下次再触发时回到默认那句。
    @State private var whaleMessage = "咕一下，烦恼都飘走～"

    private static let whaleMessages = [
        "咕一下，烦恼都飘走～",
        "今天也要开开心心～",
        "宝藏就在你手里～",
        "咕鲸给你打气：加油～",
        "好运正在赶来的路上～",
        "今天也要元气满满～",
    ]
    /// 我的页分项缓存（每行一个标题+大小），进页和清完后刷新。
    @State private var cacheBreakdown: [(label: String, sizeText: String)] = []
    /// 刚清完缓存时显示“已清理”，3 秒后自动收掉。
    @State private var cacheCleared = false

    /// 时光胶囊输入框焦点：聚焦时把输入框滚到键盘上方，不用手动拉。
    @FocusState private var focusedCapsuleField: CapsuleField?
    /// 键盘高度：弹起时给内容底部加同样高的留白，否则输入框滚不到键盘上方。
    @State private var keyboardHeight: CGFloat = 0

    private enum CapsuleField: Hashable {
        case text
        case date
    }

    private let defaults = UserDefaults.standard

    /// 版本号：改版名不用再手写两处。
    private var versionName: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.7"
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // 语录日签（2026-11-23 从主页移过来）：每天一句，按日期轮换，
                // 点一下换一句；边框和标题色跟氛围色走，和主页原来一样。
                QuoteCard(tint: store.ambienceLight ? store.ambienceColor : nil)
                    .padding(.top, 12)
                    .padding(.bottom, 4)
                SectionTitle(text: "氛围色（主页光晕）")
                // 8 个氛围色点，两排，每排 4 个；点一下切换主页光晕色。
                ForEach(0..<2, id: \.self) { rowIdx in
                    HStack(spacing: 0) {
                        ForEach(0..<4, id: \.self) { colIdx in
                            let idx = rowIdx * 4 + colIdx
                            if let entry = AMBIENCE_COLORS[safe: idx] {
                                Button(action: { store.setAmbienceIndex(idx) }) {
                                    VStack(spacing: 4) {
                                        Circle()
                                            .fill(entry.1)
                                            .frame(width: 36, height: 36)
                                            .overlay(
                                                Circle().stroke(
                                                    store.ambienceIndex == idx ? Color.white : BORDER,
                                                    lineWidth: store.ambienceIndex == idx ? 2 : 1
                                                )
                                            )
                                        Text(entry.0)
                                            .font(.system(size: 12, weight: store.ambienceIndex == idx ? .bold : .regular))
                                            .foregroundColor(store.ambienceIndex == idx ? TEXT : SUBTITLE)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(2)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.top, 10)
                }
                LabelText(text: "换肤")
                ForEach(SKIN_NAMES.indices, id: \.self) { i in
                    RadioRow(
                        text: SKIN_NAMES[i] + (i == 1 ? "（冰蓝 + 银白 + 薄荷）" : ""),
                        selected: store.skinIndex == i,
                        onClick: { store.setSkinIndex(i) }
                    )
                }
                SwitchRow(text: "氛围灯（主页光晕开关）", checked: store.ambienceLight) { on in
                    store.setAmbienceLight(on)
                }
                HintText(text: "当前状态：" + (store.ambienceLight
                    ? "开，主页整页都有「\(AMBIENCE_COLORS[safe: store.ambienceIndex]?.0 ?? "")」氛围色"
                    : "关，主页不显示氛围色"))
                SwitchRow(text: "分区浏览也跟随氛围色", checked: store.ambienceSectionFollow) { on in
                    store.setAmbienceSectionFollow(on)
                }
                HintText(text: "开：分区顶栏、源面板和浏览区描边也染上氛围色；关：分区保持原来的样子")
                SwitchRow(text: "网页也染上氛围色", checked: store.ambiencePageTint) { on in
                    store.setAmbiencePageTint(on)
                }
                HintText(text: "开：网页上盖一层很淡的氛围色，全屏看视频时自动隐藏；默认关，需要先开“分区浏览跟随”")

                SectionTitle(text: "时光胶囊")
                HintText(text: "写一段话给未来的自己，设个开启日期，到期才能打开；只存在本机，不上传。")
                // 没存过胶囊、或点了“写新的胶囊”时才显示输入区；
                // 存好就清空表单、收起输入区，不再把刚存的内容留在输入框里。
                if capsuleSaved.isEmpty || showCapsuleForm {
                    TextField("写给未来的自己…", text: $capsuleText, axis: .vertical)
                        .font(.system(size: 14))
                        .foregroundColor(TEXT)
                        .padding(10)
                        .background(SURFACE)
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(BORDER, lineWidth: 1))
                        .padding(.top, 8)
                        .id(CapsuleField.text)
                        .focused($focusedCapsuleField, equals: .text)
                        // 高优先级空点按：挡住下面 ScrollView 上的“点空白收键盘”，
                        // 否则点输入框也会触发收键盘、刚聚焦就被收掉；
                        // 输入框自己的聚焦是 UIKit 层处理的，不受这个手势影响。
                        .highPriorityGesture(TapGesture().onEnded { _ in })
                    TextField("开启日期，如 2027-01-01", text: $capsuleDate)
                        .font(.system(size: 14))
                        .foregroundColor(TEXT)
                        .padding(10)
                        .background(SURFACE)
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(BORDER, lineWidth: 1))
                        .padding(.top, 8)
                        .id(CapsuleField.date)
                        .focused($focusedCapsuleField, equals: .date)
                        // 同上：点日期框不触发收键盘。
                        .highPriorityGesture(TapGesture().onEnded { _ in })
                    if !capsuleError.isEmpty {
                        Text(capsuleError)
                            .font(.system(size: 13))
                            .foregroundColor(Color(hex: 0xFFE11D48))
                            .padding(.top, 6)
                    }
                    FreeButton(
                        text: "保存胶囊",
                        onClick: {
                            let date = capsuleDate.trimmingCharacters(in: .whitespaces)
                            let content = capsuleText.trimmingCharacters(in: .whitespaces)
                            if content.isEmpty {
                                capsuleError = "先写点内容再保存"
                                return
                            }
                            guard Self.isValidCapsuleDate(date) else {
                                capsuleError = "日期写成 2026-11-22 这样（年-月-日）"
                                return
                            }
                            capsuleError = ""
                            capsuleSaved = "\(date)|\(content)"
                            defaults.set(capsuleSaved, forKey: "time_capsule")
                            // 存好就清空表单、收起键盘、收起输入区。
                            capsuleText = ""
                            capsuleDate = ""
                            focusedCapsuleField = nil
                            showCapsuleForm = false
                            capsuleSavedFlash = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                                capsuleSavedFlash = false
                            }
                        },
                        accent: PINK
                    )
                    .padding(.top, 10)
                }
                if !capsuleSaved.isEmpty {
                    let datePart = String(capsuleSaved.split(separator: "|", maxSplits: 1).first ?? "")
                    let contentPart = capsuleSaved.contains("|")
                        ? String(capsuleSaved.split(separator: "|", maxSplits: 1).last ?? "")
                        : ""
                    let daysLeft = Self.daysUntil(datePart)
                    LabelText(text: "已存的胶囊")
                    if capsuleSavedFlash {
                        Text("已保存 ✓")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Color(hex: 0xFF34D399))
                            .padding(.top, 6)
                    }
                    HintText(text: "开启日期：\(datePart)")
                    if let days = daysLeft, days > 0 {
                        Text("还有 \(days) 天开启")
                            .font(.system(size: 14))
                            .foregroundColor(TEXT)
                            .padding(.top, 6)
                        // 到期前不显示任何内容（连摘要也不给看）：胶囊就是要到日子才能打开。
                        Text("🔒 内容已封存，到期才能打开")
                            .font(.system(size: 14))
                            .foregroundColor(SUBTITLE)
                            .padding(.top, 6)
                    } else {
                        Text(daysLeft == 0 ? "今天就能打开了" : "已到开启时间")
                            .font(.system(size: 14))
                            .foregroundColor(TEXT)
                            .padding(.top, 6)
                        Text(contentPart)
                            .font(.system(size: 14))
                            .foregroundColor(TEXT)
                            .padding(.top, 6)
                    }
                    HStack(spacing: 10) {
                        FreeButton(
                            text: "写新的胶囊",
                            onClick: {
                                capsuleText = ""
                                capsuleDate = ""
                                capsuleError = ""
                                showCapsuleForm = true
                            },
                            accent: PINK
                        )
                        FreeButton(
                            text: "删除胶囊",
                            onClick: {
                                capsuleSaved = ""
                                defaults.removeObject(forKey: "time_capsule")
                                showCapsuleForm = true
                            },
                            accent: SUBTITLE
                        )
                    }
                    .padding(.top, 10)
                }

                SectionTitle(text: "观影足迹")
                // 从 recent_sources 计数：已点亮的不同源数 + 覆盖的分区数 + 最近打开。
                let litSources = Set(store.recent.map { $0.url }).count
                let litSections = Set(store.recent.map { $0.section }).count
                Text(store.recent.isEmpty
                    ? "还没有足迹，进一个分区后开始点亮"
                    : "已点亮 \(litSources) 个源 · 覆盖 \(litSections) 个分区")
                    .font(.system(size: 14))
                    .foregroundColor(TEXT)
                    .padding(.top, 6)
                if let latest = store.recent.first {
                    HintText(text: "最近打开：\(latest.name) · \(SECTION_LABELS[safe: latest.section] ?? "") · \(relativeTime(latest.timeMillis))")
                }

                SectionTitle(text: "清理缓存")
                ForEach(cacheBreakdown.indices, id: \.self) { i in
                    HStack {
                        Text(cacheBreakdown[i].label)
                            .font(.system(size: 14))
                            .foregroundColor(TEXT)
                        Spacer()
                        Text(cacheBreakdown[i].sizeText)
                            .font(.system(size: 14))
                            .foregroundColor(TEXT)
                    }
                    .padding(.top, 6)
                    .fontWeight(cacheBreakdown[i].label == "总计" ? .bold : .regular)
                }
                HintText(text: "清理学习音频、网页和网络缓存，不会退出已登录的账号。")
                FreeButton(
                    text: "清理缓存",
                    onClick: {
                        // 可重新下载的学习音频缓存都清掉。
                        LearnCache.clearLearnAudioCache()
                        // 网页缓存：只清磁盘/内存缓存，不清 Cookie 和本地存储，
                        // 所以各分区里已登录的账号不会掉。
                        let types: Set<String> = [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache]
                        WKWebsiteDataStore.default().removeData(ofTypes: types, modifiedSince: .distantPast) { }
                        // 应用网络层共用的缓存也清掉。
                        URLCache.shared.removeAllCachedResponses()
                        LearnCache.loadBreakdownRows { cacheBreakdown = $0 }
                        cacheCleared = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                            cacheCleared = false
                        }
                    }
                )
                .padding(.top, 10)
                if cacheCleared {
                    HintText(text: "已清理 ✓")
                }

                SectionTitle(text: "彩蛋")
                HintText(text: "彩蛋提示：连点下方版本号 5 下，会掉出一只吹泡泡的小鲸鱼。")
                Button(action: {
                    eggClicks += 1
                    if eggClicks >= 5 {
                        eggClicks = 0
                        whaleMessage = "咕一下，烦恼都飘走～"
                        eggShow = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                            eggShow = false
                        }
                    }
                }) {
                    HStack {
                        Text("版本 \(versionName)")
                            .font(.system(size: 14))
                            .foregroundColor(TEXT)
                        Spacer()
                        Text(eggClicks > 0 ? "已点 \(eggClicks) 下" : "连点 5 下试试")
                            .font(.system(size: 12))
                            .foregroundColor(SUBTITLE)
                    }
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                if eggShow {
                    VStack(spacing: 0) {
                        Text("🐳")
                            .font(.system(size: 48))
                            // 点小鲸鱼换一句祝福。
                            .onTapGesture {
                                whaleMessage = Self.whaleMessages.randomElement() ?? whaleMessage
                            }
                        Text(whaleMessage)
                            .font(.system(size: 14))
                            .foregroundColor(TEXT)
                            .padding(.top, 8)
                        MineEggBubbles()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .background(CARD_BG)
                    .cornerRadius(16)
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(BORDER, lineWidth: 1))
                    .id("eggContent")
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16 + keyboardHeight)
            }
            .background(BG)
            // 点空白处收键盘：输入框自己有高优先级手势挡着，点输入框不会误触；
            // 点按钮也会收键盘（本来点别处就该收），不影响按钮自己的动作。
            .onTapGesture {
                focusedCapsuleField = nil
            }
            .onAppear {
                capsuleSaved = defaults.string(forKey: "time_capsule") ?? ""
                // 存过胶囊就收起输入区，只显示已存的胶囊；没存过才显示输入区。
                showCapsuleForm = capsuleSaved.isEmpty
                // 进我的页就刷新一次分项缓存，免得显示的是旧数。
                LearnCache.loadBreakdownRows { cacheBreakdown = $0 }
            }
            // 聚焦哪个输入框，就把它滚到可见位置（键盘动画起步后再滚，免得被顶回去）。
            .onChange(of: focusedCapsuleField) { field in
                guard let field else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    withAnimation { proxy.scrollTo(field, anchor: .top) }
                }
            }
            // 键盘弹起：记下高度（底部留白用），正聚焦输入框时再滚一次，确保它在键盘上方。
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
                if let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
                    keyboardHeight = frame.height
                }
                if let field = focusedCapsuleField {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        withAnimation { proxy.scrollTo(field, anchor: .top) }
                    }
                }
            }
            // 键盘收起：清掉底部留白。
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                keyboardHeight = 0
            }
            // 彩蛋弹出来时自动滚到它那儿，不用手动往下拉。
            .onChange(of: eggShow) { show in
                guard show else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    withAnimation { proxy.scrollTo("eggContent", anchor: .bottom) }
                }
            }
        }
    }

    /// 胶囊日期必须是 yyyy-MM-dd 的真实日期。
    /// 时光胶囊日期格式（yyyy-MM-dd）：DateFormatter 创建很贵（约毫秒级），
    /// 原来两个函数每次调用都新建一个，放在 body 求值路径上；改成一个
    /// 共享的 static，只建一次。
    private static let capsuleDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.isLenient = false
        return f
    }()

    private static func isValidCapsuleDate(_ s: String) -> Bool {
        guard s.count == 10 else { return false }
        return capsuleDateFormatter.date(from: s) != nil
    }

    /// 到开启日期还剩几天（今天 = 0，过了 = 负数，解析不出 = nil）。
    private static func daysUntil(_ dateString: String) -> Int? {
        guard let date = capsuleDateFormatter.date(from: dateString) else { return nil }
        let start = Calendar.current.startOfDay(for: Date())
        let target = Calendar.current.startOfDay(for: date)
        return Calendar.current.dateComponents([.day], from: start, to: target).day
    }
}

/// 彩蛋气泡：6 个小泡泡轮流往上飘、渐渐变淡（连点版本号 5 下触发）。
/// 注意：这个视图必须存在——安卓清理时误删它导致编译报错
///（Unresolved reference 'MineEggBubbles'），不要删。
struct MineEggBubbles: View {
    @State private var progress: CGFloat = 0

    var body: some View {
        HStack(spacing: 10) {
            ForEach(0..<6, id: \.self) { i in
                Circle()
                    .fill(Color.white.opacity(0.5))
                    .frame(width: CGFloat(8 + i * 2), height: CGFloat(8 + i * 2))
                    .offset(y: -90 * progress)
                    .opacity(max(0, 1 - progress))
                    .animation(
                        .linear(duration: Double(1400 + i * 150) / 1000.0)
                            .delay(Double(i) * 0.2)
                            .repeatForever(autoreverses: false),
                        value: progress
                    )
            }
        }
        .padding(.top, 8)
        .onAppear { progress = 1 }
    }
}
