// SettingsView.swift —— 设置页（SettingsActivity.kt）
// 与安卓版一模一样的设置项，不加新项、不删原有项：
// 基础地址输入框（MoonTV 站点地址）、UA 选择、横屏策略选择、
// 左侧上下滑调亮度开关、右侧上下滑调音量开关、提示文字
//（倍速恒定 1.0x、混合内容已固定允许不再提供开关）。
// 保存时机：页面消失时写回 UserDefaults（安卓 onPause() 时写回的等价实现）。
// 删掉的项（用户明确不要）：「后台继续播放」「播放时按 Home 进入画中画」
// 两个开关；「允许 HTTP 播放源（混合内容）」开关；
// 「站外链接用系统浏览器打开」开关（假开关，全工程没有任何地方按它决策）。
import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss

    private let defaults = UserDefaults.standard

    @State private var baseUrl = ""
    @State private var uaMode = 0
    @State private var orientationMode = 0
    @State private var gestureBrightness = true
    @State private var gestureVolume = true

    private let uaEntries = ["默认（带 MoonTV 标识）", "桌面 Chrome"]
    private let orientationEntries = ["全屏时自动横屏", "跟随系统"]

    /// 版本号：改版名不用再手写两处。
    private var versionName: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.7"
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SectionTitle(text: "服务地址")
                    TextField("https://moontv-92w.pages.dev/", text: $baseUrl)
                        .font(.system(size: 14))
                        .foregroundColor(TEXT)
                        .padding(10)
                        .background(SURFACE)
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(PINK, lineWidth: 1))
                    HintText(text: "可直接填域名；域名变更后返回首页会自动生效")

                    SectionTitle(text: "播放")
                    HintText(text: "倍速恒定 1.0x：已移除手势加速，网页与手势都无法改变播放速度")
                    LabelText(text: "浏览器标识 (UA)")
                    ForEach(uaEntries.indices, id: \.self) { i in
                        RadioRow(text: uaEntries[i], selected: uaMode == i, onClick: { uaMode = i })
                    }
                    LabelText(text: "横屏策略")
                    ForEach(orientationEntries.indices, id: \.self) { i in
                        RadioRow(text: orientationEntries[i], selected: orientationMode == i, onClick: { orientationMode = i })
                    }
                    SwitchRow(text: "左侧上下滑调亮度", checked: gestureBrightness) { gestureBrightness = $0 }
                    SwitchRow(text: "右侧上下滑调音量", checked: gestureVolume) { gestureVolume = $0 }

                    SectionTitle(text: "网络与链接")
                    HintText(text: "混合内容（HTTP 播放源）已固定为允许，设置里不再提供开关。")
                    HintText(text: "提示：全屏时左侧上下滑调亮度、右侧上下滑调音量、左右滑快进；底部进度条照常拖动。遥控器上下键调亮度、左右键快退快进")

                    SectionTitle(text: "版本")
                    Text("版本 \(versionName)")
                        .font(.system(size: 14))
                        .foregroundColor(TEXT)
                        .padding(.top, 6)

                    SectionTitle(text: "免责声明")
                    Text("本软件仅供个人学习与娱乐使用，严禁用于任何商业用途。软件内所有内容均来源于互联网公开资源，版权归原作者及相关权利方所有；如有侵权，请联系删除。")
                        .font(.system(size: 12))
                        .foregroundColor(SUBTITLE)
                        .padding(.top, 6)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .background(BG)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .onAppear(perform: load)
        .onDisappear(perform: save)
    }

    private func load() {
        baseUrl = defaults.string(forKey: "base_url") ?? "https://moontv-92w.pages.dev/"
        uaMode = defaults.integer(forKey: "ua_mode").coerceIn(0, 1)
        orientationMode = defaults.integer(forKey: "orientation_mode").coerceIn(0, 1)
        gestureBrightness = defaults.object(forKey: "gesture_brightness") == nil ? true : defaults.bool(forKey: "gesture_brightness")
        gestureVolume = defaults.object(forKey: "gesture_volume") == nil ? true : defaults.bool(forKey: "gesture_volume")
    }

    private func save() {
        defaults.set(baseUrl.trimmingCharacters(in: .whitespaces), forKey: "base_url")
        defaults.set(uaMode, forKey: "ua_mode")
        defaults.set(orientationMode, forKey: "orientation_mode")
        defaults.set(gestureBrightness, forKey: "gesture_brightness")
        defaults.set(gestureVolume, forKey: "gesture_volume")
    }
}
