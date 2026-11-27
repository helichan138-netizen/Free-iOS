// ToolsMediaColors.swift —— 媒体图片类 4 个颜色工具：参考色 / MD3参考色 /
// 渐变色参考 / 配色参考（ToolsHub 按下面 4 个名字引用，必须一字不差）。
// 数据全部在 ToolsColorData.swift（脚本从暮光 4.1.0 源码提取生成，禁止手改）：
// 参考色 491 条（标准 19 / 中国色 162 / 日本色 250 / 美国色 30 / 希腊色 30，
//   瑕疵照搬暮光原样：”胭脂”在中色表重复两次；”石青/群青/胭脂/青碧/琥珀”
//   跨表同名不同值；中/日/美/希只有中文名，英文为空串）；
// 渐变色 178 组（124 个不重复色对、177 个不重复名字，”Deep Blue”出现两次，
//   照搬原样，不去重）；配色参考 104 组 × 3 色 = 312 条（无分组标题、无中文名）。
// 卡片样式照抄 ToolsNetwork.swift（CARD_BG 底 + BORDER 描边 + CYAN 选中态）。
// 复制走 UIPasteboard，复制后显示“已复制 …”。
import Foundation
import SwiftUI
import UIKit

// MARK: - 共用小工具（本文件内 helper，private，不污染其他文件）

/// #RRGGBB（取低 24 位，暮光 `#%06X` 同款口径）。
private func md3HexString(_ argb: UInt32) -> String {
    String(format: "#%06X", argb & 0xFFFFFF)
}

/// #AARRGGBB。
private func md3ArgbHexString(_ argb: UInt32) -> String {
    String(format: "#%08X", argb)
}

/// 相对亮度（0~1 线性 sRGB 加权 Y）是否大于 0.5：大于用黑字，否则用白字。
/// 暮光 MD3 屏文字颜色按亮度黑白切换（d8.Y > 0.5）同款口径。
private func md3IsLightArgb(_ argb: UInt32) -> Bool {
    let r = md3Linearized01(Int((argb >> 16) & 0xFF))
    let g = md3Linearized01(Int((argb >> 8) & 0xFF))
    let b = md3Linearized01(Int(argb & 0xFF))
    let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
    return y > 0.5
}

/// 单通道线性化到 0~1（sRGB 分段公式，与 Md3ColorUtils.linearized 同式）。
private func md3Linearized01(_ component: Int) -> Double {
    let normalized = Double(component) / 255.0
    if normalized <= 0.040449936 {
        return normalized / 12.92
    }
    return pow((normalized + 0.055) / 1.055, 2.4)
}

/// 复制到剪贴板并显示“已复制 …”1.5 秒；notice 是调用方 sheet 的 @State。
private func md3CopyToClipboard(_ value: String, notice: Binding<String?>) {
    UIPasteboard.general.string = value
    notice.wrappedValue = "已复制 \(value)"
    let shown = value
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
        if notice.wrappedValue == "已复制 \(shown)" {
            notice.wrappedValue = nil
        }
    }
}

/// 详情窗里的一行“标签 + 值 + 复制”按钮。
private struct MediaCopyRow: View {
    let label: String
    let value: String
    let onCopy: (String) -> Void

    var body: some View {
        Button(action: { onCopy(value) }) {
            HStack {
                Text(label)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(SUBTITLE)
                Spacer()
                Text(value)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(TEXT)
                Text("复制")
                .font(.system(size: 13))
                .foregroundColor(CYAN)
            }
            .padding(14)
            .background(CARD_BG)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                .stroke(BORDER, lineWidth: 1)
            )
        }
    }
}

/// 顶部搜索框（深色主题样式：SURFACE 底 + BORDER 描边）。
private struct MediaSearchField: View {
    @Binding var text: String
    let placeholder: String

    var body: some View {
        TextField(placeholder, text: $text)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .font(.system(size: 15))
        .foregroundColor(TEXT)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(SURFACE)
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
            .stroke(BORDER, lineWidth: 1)
        )
    }
}

/// 横滑筛选 chip（ToolsNetwork CarRankingView 的 filterChip 同款样式）。
private func mediaFilterChip(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Text(label)
        .font(.system(size: 14, weight: selected ? .semibold : .regular))
        .foregroundColor(selected ? BG : TEXT)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(selected ? CYAN : SURFACE)
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
            .stroke(selected ? CYAN : BORDER, lineWidth: 1)
        )
    }
}

/// 列表头“共 X …”计数行。
private func mediaCountLabel(_ text: String) -> some View {
    Text(text)
    .font(.system(size: 13))
    .foregroundColor(SUBTITLE)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 16)
    .padding(.bottom, 8)
}

// MARK: - 详情窗（点色卡 / 色块弹出）

/// 详情窗要展示的一个单色（Identifiable 供 .sheet(item:) 用）。
private struct MediaSelectedColor: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let argb: UInt32
}

/// 详情窗要展示的一组渐变。
private struct MediaSelectedGradient: Identifiable {
    let id = UUID()
    let entry: ToolGradientEntry
}

/// 单色详情窗：大色块 + 色名（+ 英文名）+ #RRGGBB + #AARRGGBB + 复制。
private struct MediaColorDetailSheet: View {
    let title: String
    let subtitle: String
    let argb: UInt32
    @State private var copiedNotice: String? = nil

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    RoundedRectangle(cornerRadius: 16)
                    .fill(Color(hex: argb))
                    .frame(height: 120)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                        .stroke(BORDER, lineWidth: 1)
                    )
                    Text(title)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(TEXT)
                    if !subtitle.isEmpty {
                        Text(subtitle)
                        .font(.system(size: 15))
                        .foregroundColor(SUBTITLE)
                    }
                    MediaCopyRow(label: "HEX", value: md3HexString(argb)) { value in
                        md3CopyToClipboard(value, notice: $copiedNotice)
                    }
                    MediaCopyRow(label: "ARGB", value: md3ArgbHexString(argb)) { value in
                        md3CopyToClipboard(value, notice: $copiedNotice)
                    }
                    if let notice = copiedNotice {
                        Text(notice)
                        .font(.system(size: 13))
                        .foregroundColor(CYAN)
                    }
                }
                .padding(20)
            }
        }
    }
}

/// 渐变详情窗：大渐变预览 + 英文名 + 起止两端 hex + 复制。
private struct MediaGradientDetailSheet: View {
    let entry: ToolGradientEntry
    @State private var copiedNotice: String? = nil

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    LinearGradient(
                        colors: [Color(hex: entry.startArgb), Color(hex: entry.endArgb)],
                        startPoint: .leading, endPoint: .trailing
                    )
                    .frame(height: 140)
                    .cornerRadius(16)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                        .stroke(BORDER, lineWidth: 1)
                    )
                    Text(entry.name)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(TEXT)
                    MediaCopyRow(label: "起色", value: md3HexString(entry.startArgb)) { value in
                        md3CopyToClipboard(value, notice: $copiedNotice)
                    }
                    MediaCopyRow(label: "止色", value: md3HexString(entry.endArgb)) { value in
                        md3CopyToClipboard(value, notice: $copiedNotice)
                    }
                    if let notice = copiedNotice {
                        Text(notice)
                        .font(.system(size: 13))
                        .foregroundColor(CYAN)
                    }
                }
                .padding(20)
            }
        }
    }
}

// MARK: - MD3 引擎（material-color-utilities 的 Swift 移植，真实现，非近似）
//
// 对照上游 typescript/main（2026-11-24 网上核对原文）：
// hct/hct.ts、hct/cam16.ts、hct/viewing_conditions.ts、hct/hct_solver.ts、
// utils/color_utils.ts、utils/math_utils.ts、palettes/tonal_palette.ts、
// dynamiccolor/dynamic_scheme.ts 的 SPEC_2021 TONAL_SPOT 分支。
// 另与暮光 4.1.0 反编译核对一致：求解器常量（SCALED_DISCOUNT、
// LINRGB_FROM_SCALED_DISCOUNT、CRITICAL_PLANES 255 个值）与 d38.java
// 字面值逐项相同；TonalPalette tone 99 特殊处理与 qya.java 一致
//（hue 105 <= h < 125 时取 tone 98 与 tone 100 的平均色）。
// 类型名前加 Md3 前缀，避免与工程其他代码或未来引入的同名库冲突。
// 只移植了本工具需要的部分：Cam16 只保留 fromInt（正变换，由 ARGB 算
// hue/chroma）；HctSolver 内联了逆变换，不依赖 Cam16.viewed / fromXyz，
// 故那两处未移植。
//
// 自检（Python 直译核对脚本 /tmp/mcu_check.py，2026-11-24）：
// CAM16 锚点红 27.41 / 绿 142.14 / 蓝 282.79 与已知值一致；
// 种子 #6750A4 时 Primary tone 40 = #65558F，不是 #6750A4 本身——
// 这不是移植错误：种子色 chroma 47.86，高于 TONAL_SPOT 主色板固定
// chroma 36，tone 40 是同 hue 低 chroma 的颜色；用种子自身 hue/chroma
// 建板（fromHct）时 tone 40 精确回到 #6750A4。回测 tone 误差 ≤ 0.18，
// hue 误差在 tone 10~95 区间 ≤ 约 1°（近白/近黑端 chroma 本就塌掉，
// 是算法本身的行为，不是 bug）。

/// JS Math.round：.5 向 +∞ 取整（Swift .rounded() 在负数上行为不同，
// 这里用 floor(x + 0.5) 逐字对应）。
private func md3JsRound(_ value: Double) -> Double {
    floor(value + 0.5)
}

private func md3Signum(_ num: Double) -> Double {
    if num < 0 {
        return -1.0
    }
    if num == 0 {
        return 0.0
    }
    return 1.0
}

private func md3Lerp(_ start: Double, _ stop: Double, _ amount: Double) -> Double {
    (1.0 - amount) * start + amount * stop
}

private func md3ClampInt(_ min: Int, _ max: Int, _ input: Int) -> Int {
    if input < min {
        return min
    }
    if input > max {
        return max
    }
    return input
}

private func md3SanitizeDegreesDouble(_ degrees: Double) -> Double {
    var result = degrees.truncatingRemainder(dividingBy: 360.0)
    if result < 0 {
        result += 360.0
    }
    return result
}

private func md3MatrixMultiply(_ row: [Double], _ matrix: [[Double]]) -> [Double] {
    let a = row[0] * matrix[0][0] + row[1] * matrix[0][1] + row[2] * matrix[0][2]
    let b = row[0] * matrix[1][0] + row[1] * matrix[1][1] + row[2] * matrix[1][2]
    let c = row[0] * matrix[2][0] + row[1] * matrix[2][1] + row[2] * matrix[2][2]
    return [a, b, c]
}

// MARK: 颜色工具（color_utils.ts）

private enum Md3ColorUtils {
    static let srgbToXyz: [[Double]] = [
        [0.41233895, 0.35762064, 0.18051042],
        [0.2126, 0.7152, 0.0722],
        [0.01932141, 0.11916382, 0.95034478],
    ]

    static let whitePointD65: [Double] = [95.047, 100.0, 108.883]

    /// 线性化：输入 0~255 的通道值（criticalPlanes 生成时传 i + 0.5 的 Double），
    /// 输出 0~100 的线性值。
    static func linearized(_ rgbComponent: Double) -> Double {
        let normalized = rgbComponent / 255.0
        if normalized <= 0.040449936 {
            return normalized / 12.92 * 100.0
        }
        return pow((normalized + 0.055) / 1.055, 2.4) * 100.0
    }

    /// 去线性化：输入 0~100 的线性值，输出 0~255 的通道整数。
    static func delinearized(_ rgbComponent: Double) -> Int {
        let normalized = rgbComponent / 100.0
        let value: Double
        if normalized <= 0.0031308 {
            value = normalized * 12.92
        } else {
            value = 1.055 * pow(normalized, 1.0 / 2.4) - 0.055
        }
        let rounded = md3JsRound(value * 255.0)
        if rounded.isNaN {
            return 0
        }
        return md3ClampInt(0, 255, Int(rounded))
    }

    static func argbFromRgb(_ red: Int, _ green: Int, _ blue: Int) -> UInt32 {
        0xFF000000 | (UInt32(red & 0xFF) << 16) | (UInt32(green & 0xFF) << 8) | UInt32(blue & 0xFF)
    }

    static func argbFromLinrgb(_ linrgb: [Double]) -> UInt32 {
        argbFromRgb(delinearized(linrgb[0]), delinearized(linrgb[1]), delinearized(linrgb[2]))
    }

    static func redFromArgb(_ argb: UInt32) -> Int {
        Int((argb >> 16) & 0xFF)
    }

    static func greenFromArgb(_ argb: UInt32) -> Int {
        Int((argb >> 8) & 0xFF)
    }

    static func blueFromArgb(_ argb: UInt32) -> Int {
        Int(argb & 0xFF)
    }

    static func xyzFromArgb(_ argb: UInt32) -> [Double] {
        let r = linearized(Double(redFromArgb(argb)))
        let g = linearized(Double(greenFromArgb(argb)))
        let b = linearized(Double(blueFromArgb(argb)))
        return md3MatrixMultiply([r, g, b], srgbToXyz)
    }

    static func labF(_ t: Double) -> Double {
        let e = 216.0 / 24389.0
        let kappa = 24389.0 / 27.0
        if t > e {
            return pow(t, 1.0 / 3.0)
        }
        return (kappa * t + 16) / 116
    }

    static func labInvf(_ ft: Double) -> Double {
        let e = 216.0 / 24389.0
        let kappa = 24389.0 / 27.0
        let ft3 = ft * ft * ft
        if ft3 > e {
            return ft3
        }
        return (116 * ft - 16) / kappa
    }

    static func yFromLstar(_ lstar: Double) -> Double {
        100.0 * labInvf((lstar + 16.0) / 116.0)
    }

    static func lstarFromArgb(_ argb: UInt32) -> Double {
        let y = xyzFromArgb(argb)[1]
        return 116.0 * labF(y / 100.0) - 16.0
    }

    static func argbFromLstar(_ lstar: Double) -> UInt32 {
        let y = yFromLstar(lstar)
        let component = delinearized(y)
        return argbFromRgb(component, component, component)
    }
}

// MARK: 观察条件（viewing_conditions.ts）

private struct Md3ViewingConditions {
    let n: Double
    let aw: Double
    let nbb: Double
    let ncb: Double
    let c: Double
    let nc: Double
    let rgbD: [Double]
    let fl: Double
    let fLRoot: Double
    let z: Double

    /// sRGB 式默认观察条件（D65 白点、适应亮度 200 lux、背景 L* 50、平均环绕）。
    static let standard: Md3ViewingConditions = Md3ViewingConditions.make()

    static func make(
        whitePoint: [Double] = Md3ColorUtils.whitePointD65,
        adaptingLuminance: Double? = nil,
        backgroundLstar: Double = 50.0,
        surround: Double = 2.0,
        discountingIlluminant: Bool = false
    ) -> Md3ViewingConditions {
        let adaptingLuminance = adaptingLuminance ?? (200.0 / Double.pi) * Md3ColorUtils.yFromLstar(50.0) / 100.0
        let xyz = whitePoint
        let rW = xyz[0] * 0.401288 + xyz[1] * 0.650173 + xyz[2] * -0.051461
        let gW = xyz[0] * -0.250268 + xyz[1] * 1.204414 + xyz[2] * 0.045854
        let bW = xyz[0] * -0.002079 + xyz[1] * 0.048952 + xyz[2] * 0.953127
        let f = 0.8 + surround / 10.0
        let c = f >= 0.9 ? md3Lerp(0.59, 0.69, (f - 0.9) * 10.0) : md3Lerp(0.525, 0.59, (f - 0.8) * 10.0)
        var d = discountingIlluminant ? 1.0 : f * (1.0 - (1.0 / 3.6) * exp((-adaptingLuminance - 42.0) / 92.0))
        if d > 1.0 {
            d = 1.0
        }
        if d < 0.0 {
            d = 0.0
        }
        let nc = f
        let rgbD = [
            d * (100.0 / rW) + 1.0 - d,
            d * (100.0 / gW) + 1.0 - d,
            d * (100.0 / bW) + 1.0 - d,
        ]
        let k = 1.0 / (5.0 * adaptingLuminance + 1.0)
        let k4 = k * k * k * k
        let k4F = 1.0 - k4
        let fl = k4 * adaptingLuminance + 0.1 * k4F * k4F * cbrt(5.0 * adaptingLuminance)
        let n = Md3ColorUtils.yFromLstar(backgroundLstar) / whitePoint[1]
        let z = 1.48 + sqrt(n)
        let nbb = 0.725 / pow(n, 0.2)
        let ncb = nbb
        let rgbAFactors = [
            pow((fl * rgbD[0] * rW) / 100.0, 0.42),
            pow((fl * rgbD[1] * gW) / 100.0, 0.42),
            pow((fl * rgbD[2] * bW) / 100.0, 0.42),
        ]
        let rgbA = [
            (400.0 * rgbAFactors[0]) / (rgbAFactors[0] + 27.13),
            (400.0 * rgbAFactors[1]) / (rgbAFactors[1] + 27.13),
            (400.0 * rgbAFactors[2]) / (rgbAFactors[2] + 27.13),
        ]
        let aw = (2.0 * rgbA[0] + rgbA[1] + 0.05 * rgbA[2]) * nbb
        return Md3ViewingConditions(n: n, aw: aw, nbb: nbb, ncb: ncb, c: c, nc: nc, rgbD: rgbD, fl: fl, fLRoot: pow(fl, 0.25), z: z)
    }
}

// MARK: CAM16 正变换（cam16.ts 的 fromInt 部分）

private struct Md3Cam16 {
    let hue: Double
    let chroma: Double
    let j: Double
    let q: Double
    let m: Double
    let s: Double
    let jstar: Double
    let astar: Double
    let bstar: Double

    static func fromInt(_ argb: UInt32) -> Md3Cam16 {
        let red = (argb & 0x00FF0000) >> 16
        let green = (argb & 0x0000FF00) >> 8
        let blue = argb & 0x000000FF
        let redL = Md3ColorUtils.linearized(Double(red))
        let greenL = Md3ColorUtils.linearized(Double(green))
        let blueL = Md3ColorUtils.linearized(Double(blue))
        let x = 0.41233895 * redL + 0.35762064 * greenL + 0.18051042 * blueL
        let y = 0.2126 * redL + 0.7152 * greenL + 0.0722 * blueL
        let z = 0.01932141 * redL + 0.11916382 * greenL + 0.95034478 * blueL
        let rC = 0.401288 * x + 0.650173 * y - 0.051461 * z
        let gC = -0.250268 * x + 1.204414 * y + 0.045854 * z
        let bC = -0.002079 * x + 0.048952 * y + 0.953127 * z
        let vc = Md3ViewingConditions.standard
        let rD = vc.rgbD[0] * rC
        let gD = vc.rgbD[1] * gC
        let bD = vc.rgbD[2] * bC
        let rAF = pow((vc.fl * abs(rD)) / 100.0, 0.42)
        let gAF = pow((vc.fl * abs(gD)) / 100.0, 0.42)
        let bAF = pow((vc.fl * abs(bD)) / 100.0, 0.42)
        let rA = (md3Signum(rD) * 400.0 * rAF) / (rAF + 27.13)
        let gA = (md3Signum(gD) * 400.0 * gAF) / (gAF + 27.13)
        let bA = (md3Signum(bD) * 400.0 * bAF) / (bAF + 27.13)
        let a = (11.0 * rA + -12.0 * gA + bA) / 11.0
        let b = (rA + gA - 2.0 * bA) / 9.0
        let u = (20.0 * rA + 20.0 * gA + 21.0 * bA) / 20.0
        let p2 = (40.0 * rA + 20.0 * gA + bA) / 20.0
        let atan2Value = atan2(b, a)
        let atanDegrees = (atan2Value * 180.0) / Double.pi
        let hue = md3SanitizeDegreesDouble(atanDegrees)
        let hueRadians = (hue * Double.pi) / 180.0
        let ac = p2 * vc.nbb
        let j = 100.0 * pow(ac / vc.aw, vc.c * vc.z)
        let q = (4.0 / vc.c) * sqrt(j / 100.0) * (vc.aw + 4.0) * vc.fLRoot
        let huePrime = hue < 20.14 ? hue + 360 : hue
        let eHue = 0.25 * (cos((huePrime * Double.pi) / 180.0 + 2.0) + 3.8)
        let p1 = (50000.0 / 13.0) * eHue * vc.nc * vc.ncb
        let t = (p1 * sqrt(a * a + b * b)) / (u + 0.305)
        let alpha = pow(t, 0.9) * pow(1.64 - pow(0.29, vc.n), 0.73)
        let c = alpha * sqrt(j / 100.0)
        let m = c * vc.fLRoot
        let s = 50.0 * sqrt((alpha * vc.c) / (vc.aw + 4.0))
        let jstar = ((1.0 + 100.0 * 0.007) * j) / (1.0 + 0.007 * j)
        let mstar = (1.0 / 0.0228) * log(1.0 + 0.0228 * m)
        let astar = mstar * cos(hueRadians)
        let bstar = mstar * sin(hueRadians)
        return Md3Cam16(hue: hue, chroma: c, j: j, q: q, m: m, s: s, jstar: jstar, astar: astar, bstar: bstar)
    }
}

// MARK: HCT（hct.ts）

private struct Md3Hct {
    let hue: Double
    let chroma: Double
    let tone: Double
    let argb: UInt32

    static func from(_ hue: Double, _ chroma: Double, _ tone: Double) -> Md3Hct {
        Md3Hct(argb: Md3HctSolver.solveToInt(hue, chroma, tone))
    }

    static func fromInt(_ argb: UInt32) -> Md3Hct {
        Md3Hct(argb: argb)
    }

    /// 黄色区：105 <= hue < 125（TonalPalette tone 99 特殊处理用）。
    static func isYellow(_ hue: Double) -> Bool {
        hue >= 105.0 && hue < 125.0
    }

    private init(argb: UInt32) {
        let cam = Md3Cam16.fromInt(argb)
        self.hue = cam.hue
        self.chroma = cam.chroma
        self.tone = Md3ColorUtils.lstarFromArgb(argb)
        self.argb = argb
    }
}

// MARK: HCT 求解器（hct_solver.ts，自动生成的求解器结构）

private enum Md3HctSolver {
    static let scaledDiscountFromLinrgb: [[Double]] = [
        [0.001200833568784504, 0.002389694492170889, 0.0002795742885861124],
        [0.0005891086651375999, 0.0029785502573438758, 0.0003270666104008398],
        [0.00010146692491640572, 0.0005364214359186694, 0.0032979401770712076],
    ]

    static let linrgbFromScaledDiscount: [[Double]] = [
        [1373.2198709594231, -1100.4251190754821, -7.278681089101213],
        [-271.815969077903, 559.6580465940733, -32.46047482791194],
        [1.9622899599665666, -57.173814538844006, 308.7233197812385],
    ]

    static let yFromLinrgb: [Double] = [0.2126, 0.7152, 0.0722]

    /// 临界面 = linearized(i + 0.5)，i = 0..<255（共 255 个）。
    /// 上游字面值已抽查 6 处（首/中/末）与该生成式逐位相同，故程序生成，
    /// 不手抄 255 个 double。
    static let criticalPlanes: [Double] = (0..<255).map { Md3ColorUtils.linearized(Double($0) + 0.5) }

    static func solveToInt(_ hueDegrees: Double, _ chroma: Double, _ lstar: Double) -> UInt32 {
        if chroma < 0.0001 || lstar < 0.0001 || lstar > 99.9999 {
            return Md3ColorUtils.argbFromLstar(lstar)
        }
        let hueDegrees = md3SanitizeDegreesDouble(hueDegrees)
        let hueRadians = hueDegrees / 180 * Double.pi
        let y = Md3ColorUtils.yFromLstar(lstar)
        if let exactAnswer = findResultByJ(hueRadians, chroma, y) {
            return exactAnswer
        }
        let linrgb = bisectToLimit(y, hueRadians)
        return Md3ColorUtils.argbFromLinrgb(linrgb)
    }

    private static func sanitizeRadians(_ angle: Double) -> Double {
        (angle + Double.pi * 8).truncatingRemainder(dividingBy: Double.pi * 2)
    }

    private static func trueDelinearized(_ rgbComponent: Double) -> Double {
        let normalized = rgbComponent / 100.0
        let value: Double
        if normalized <= 0.0031308 {
            value = normalized * 12.92
        } else {
            value = 1.055 * pow(normalized, 1.0 / 2.4) - 0.055
        }
        return value * 255.0
    }

    private static func chromaticAdaptation(_ component: Double) -> Double {
        let af = pow(abs(component), 0.42)
        return md3Signum(component) * 400.0 * af / (af + 27.13)
    }

    private static func hueOf(_ linrgb: [Double]) -> Double {
        let scaledDiscount = md3MatrixMultiply(linrgb, scaledDiscountFromLinrgb)
        let rA = chromaticAdaptation(scaledDiscount[0])
        let gA = chromaticAdaptation(scaledDiscount[1])
        let bA = chromaticAdaptation(scaledDiscount[2])
        let a = (11.0 * rA + -12.0 * gA + bA) / 11.0
        let b = (rA + gA - 2.0 * bA) / 9.0
        return atan2(b, a)
    }

    private static func areInCyclicOrder(_ a: Double, _ b: Double, _ c: Double) -> Bool {
        let deltaAB = sanitizeRadians(b - a)
        let deltaAC = sanitizeRadians(c - a)
        return deltaAB < deltaAC
    }

    private static func intercept(_ source: Double, _ mid: Double, _ target: Double) -> Double {
        (mid - source) / (target - source)
    }

    private static func lerpPoint(_ source: [Double], _ t: Double, _ target: [Double]) -> [Double] {
        [
            source[0] + (target[0] - source[0]) * t,
            source[1] + (target[1] - source[1]) * t,
            source[2] + (target[2] - source[2]) * t,
        ]
    }

    private static func setCoordinate(_ source: [Double], _ coordinate: Double, _ target: [Double], _ axis: Int) -> [Double] {
        let t = intercept(source[axis], coordinate, target[axis])
        return lerpPoint(source, t, target)
    }

    private static func isBounded(_ x: Double) -> Bool {
        0.0 <= x && x <= 100.0
    }

    private static func nthVertex(_ y: Double, _ n: Int) -> [Double] {
        let kR = yFromLinrgb[0]
        let kG = yFromLinrgb[1]
        let kB = yFromLinrgb[2]
        let coordA = n % 4 <= 1 ? 0.0 : 100.0
        let coordB = n % 2 == 0 ? 0.0 : 100.0
        if n < 4 {
            let g = coordA
            let b = coordB
            let r = (y - g * kG - b * kB) / kR
            if isBounded(r) {
                return [r, g, b]
            }
            return [-1.0, -1.0, -1.0]
        } else if n < 8 {
            let b = coordA
            let r = coordB
            let g = (y - r * kR - b * kB) / kG
            if isBounded(g) {
                return [r, g, b]
            }
            return [-1.0, -1.0, -1.0]
        } else {
            let r = coordA
            let g = coordB
            let b = (y - r * kR - g * kG) / kB
            if isBounded(b) {
                return [r, g, b]
            }
            return [-1.0, -1.0, -1.0]
        }
    }

    private static func bisectToSegment(_ y: Double, _ targetHue: Double) -> [[Double]] {
        var left = [-1.0, -1.0, -1.0]
        var right = left
        var leftHue = 0.0
        var rightHue = 0.0
        var initialized = false
        var uncut = true
        for n in 0..<12 {
            let mid = nthVertex(y, n)
            if mid[0] < 0 {
                continue
            }
            let midHue = hueOf(mid)
            if !initialized {
                left = mid
                right = mid
                leftHue = midHue
                rightHue = midHue
                initialized = true
                continue
            }
            if uncut || areInCyclicOrder(leftHue, midHue, rightHue) {
                uncut = false
                if areInCyclicOrder(leftHue, targetHue, midHue) {
                    right = mid
                    rightHue = midHue
                } else {
                    left = mid
                    leftHue = midHue
                }
            }
        }
        return [left, right]
    }

    private static func midpoint(_ a: [Double], _ b: [Double]) -> [Double] {
        [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2, (a[2] + b[2]) / 2]
    }

    private static func criticalPlaneBelow(_ x: Double) -> Int {
        Int(floor(x - 0.5))
    }

    private static func criticalPlaneAbove(_ x: Double) -> Int {
        Int(ceil(x - 0.5))
    }

    private static func bisectToLimit(_ y: Double, _ targetHue: Double) -> [Double] {
        let segment = bisectToSegment(y, targetHue)
        var left = segment[0]
        var leftHue = hueOf(left)
        var right = segment[1]
        for axis in 0..<3 {
            if left[axis] != right[axis] {
                var lPlane = -1
                var rPlane = 255
                if left[axis] < right[axis] {
                    lPlane = criticalPlaneBelow(trueDelinearized(left[axis]))
                    rPlane = criticalPlaneAbove(trueDelinearized(right[axis]))
                } else {
                    lPlane = criticalPlaneAbove(trueDelinearized(left[axis]))
                    rPlane = criticalPlaneBelow(trueDelinearized(right[axis]))
                }
                for _ in 0..<8 {
                    if abs(rPlane - lPlane) <= 1 {
                        break
                    }
                    let mPlane = Int(floor(Double(lPlane + rPlane) / 2.0))
                    let midPlaneCoordinate = criticalPlanes[mPlane]
                    let mid = setCoordinate(left, midPlaneCoordinate, right, axis)
                    let midHue = hueOf(mid)
                    if areInCyclicOrder(leftHue, targetHue, midHue) {
                        right = mid
                        rPlane = mPlane
                    } else {
                        left = mid
                        leftHue = midHue
                        lPlane = mPlane
                    }
                }
            }
        }
        return midpoint(left, right)
    }

    private static func inverseChromaticAdaptation(_ adapted: Double) -> Double {
        let adaptedAbs = abs(adapted)
        let base = max(0, 27.13 * adaptedAbs / (400.0 - adaptedAbs))
        return md3Signum(adapted) * pow(base, 1.0 / 0.42)
    }

    /// 返回 nil 对应上游的 0（失败哨兵）：解算失败时 solveToInt 走二分兜底。
    private static func findResultByJ(_ hueRadians: Double, _ chroma: Double, _ y: Double) -> UInt32? {
        var j = sqrt(y) * 11.0
        let vc = Md3ViewingConditions.standard
        let tInnerCoeff = 1 / pow(1.64 - pow(0.29, vc.n), 0.73)
        let eHue = 0.25 * (cos(hueRadians + 2.0) + 3.8)
        let p1 = eHue * (50000.0 / 13.0) * vc.nc * vc.ncb
        let hSin = sin(hueRadians)
        let hCos = cos(hueRadians)
        for iterationRound in 0..<5 {
            let jNormalized = j / 100.0
            let alpha = chroma == 0.0 || j == 0.0 ? 0.0 : chroma / sqrt(jNormalized)
            let t = pow(alpha * tInnerCoeff, 1.0 / 0.9)
            let ac = vc.aw * pow(jNormalized, 1.0 / vc.c / vc.z)
            let p2 = ac / vc.nbb
            let gamma = 23.0 * (p2 + 0.305) * t / (23.0 * p1 + 11 * t * hCos + 108.0 * t * hSin)
            let a = gamma * hCos
            let b = gamma * hSin
            let rA = (460.0 * p2 + 451.0 * a + 288.0 * b) / 1403.0
            let gA = (460.0 * p2 - 891.0 * a - 261.0 * b) / 1403.0
            let bA = (460.0 * p2 - 220.0 * a - 6300.0 * b) / 1403.0
            let rCScaled = inverseChromaticAdaptation(rA)
            let gCScaled = inverseChromaticAdaptation(gA)
            let bCScaled = inverseChromaticAdaptation(bA)
            let linrgb = md3MatrixMultiply([rCScaled, gCScaled, bCScaled], linrgbFromScaledDiscount)
            if linrgb[0] < 0 || linrgb[1] < 0 || linrgb[2] < 0 {
                return nil
            }
            let kR = yFromLinrgb[0]
            let kG = yFromLinrgb[1]
            let kB = yFromLinrgb[2]
            let fnj = kR * linrgb[0] + kG * linrgb[1] + kB * linrgb[2]
            if fnj <= 0 {
                return nil
            }
            if iterationRound == 4 || abs(fnj - y) < 0.002 {
                if linrgb[0] > 100.01 || linrgb[1] > 100.01 || linrgb[2] > 100.01 {
                    return nil
                }
                return Md3ColorUtils.argbFromLinrgb(linrgb)
            }
            j = j - (fnj - y) * j / (2 * fnj)
        }
        return nil
    }
}

// MARK: TonalPalette + KeyColor（palettes/tonal_palette.ts）

private final class Md3TonalPalette {
    let hue: Double
    let chroma: Double
    let keyColor: Md3Hct
    private var cache: [Int: UInt32] = [:]

    static func fromHct(_ hct: Md3Hct) -> Md3TonalPalette {
        Md3TonalPalette(hue: hct.hue, chroma: hct.chroma, keyColor: hct)
    }

    static func fromHueAndChroma(_ hue: Double, _ chroma: Double) -> Md3TonalPalette {
        let keyColor = Md3KeyColor(hue: hue, requestedChroma: chroma).create()
        return Md3TonalPalette(hue: hue, chroma: chroma, keyColor: keyColor)
    }

    private init(hue: Double, chroma: Double, keyColor: Md3Hct) {
        self.hue = hue
        self.chroma = chroma
        self.keyColor = keyColor
    }

    /// tone 99 特殊处理（上游 TonalPalette.java / qya.java 均有）：
    /// hue 在 105–125 绿色/黄色区时，tone 99 取 tone 98 与 tone 100
    /// 的逐通道四舍五入平均色，否则直接算。
    func tone(_ tone: Int) -> UInt32 {
        if let cached = cache[tone] {
            return cached
        }
        let color: UInt32
        if tone == 99 && Md3Hct.isYellow(hue) {
            color = Md3TonalPalette.averageArgb(self.tone(98), self.tone(100))
        } else {
            color = Md3Hct.from(hue, chroma, Double(tone)).argb
        }
        cache[tone] = color
        return color
    }

    func hct(_ tone: Double) -> Md3Hct {
        Md3Hct.from(hue, chroma, tone)
    }

    private static func averageArgb(_ argb1: UInt32, _ argb2: UInt32) -> UInt32 {
        let red1 = Int((argb1 >> 16) & 0xFF)
        let green1 = Int((argb1 >> 8) & 0xFF)
        let blue1 = Int(argb1 & 0xFF)
        let red2 = Int((argb2 >> 16) & 0xFF)
        let green2 = Int((argb2 >> 8) & 0xFF)
        let blue2 = Int(argb2 & 0xFF)
        let red = Int(md3JsRound(Double(red1 + red2) / 2.0))
        let green = Int(md3JsRound(Double(green1 + green2) / 2.0))
        let blue = Int(md3JsRound(Double(blue1 + blue2) / 2.0))
        return 0xFF000000 | (UInt32(red & 0xFF) << 16) | (UInt32(green & 0xFF) << 8) | UInt32(blue & 0xFF)
    }
}

/// TonalPalette 内部用的关键色：二分找能容纳 requestedChroma 的 tone。
private final class Md3KeyColor {
    private static let maxChromaValue = 200.0
    private let hue: Double
    private let requestedChroma: Double
    private var chromaCache: [Int: Double] = [:]

    init(hue: Double, requestedChroma: Double) {
        self.hue = hue
        self.requestedChroma = requestedChroma
    }

    func create() -> Md3Hct {
        let pivotTone = 50
        let toneStepSize = 1
        let epsilon = 0.01
        var lowerTone = 0
        var upperTone = 100
        while lowerTone < upperTone {
            let midTone = (lowerTone + upperTone) / 2
            let isAscending = maxChroma(midTone) < maxChroma(midTone + toneStepSize)
            let sufficientChroma = maxChroma(midTone) >= requestedChroma - epsilon
            if sufficientChroma {
                if abs(lowerTone - pivotTone) < abs(upperTone - pivotTone) {
                    upperTone = midTone
                } else {
                    if lowerTone == midTone {
                        return Md3Hct.from(hue, requestedChroma, Double(lowerTone))
                    }
                    lowerTone = midTone
                }
            } else {
                if isAscending {
                    lowerTone = midTone + toneStepSize
                } else {
                    upperTone = midTone
                }
            }
        }
        return Md3Hct.from(hue, requestedChroma, Double(lowerTone))
    }

    private func maxChroma(_ tone: Int) -> Double {
        if let cached = chromaCache[tone] {
            return cached
        }
        let argb = Md3Hct.from(hue, Md3KeyColor.maxChromaValue, Double(tone)).argb
        let chroma = Md3Hct.fromInt(argb).chroma
        chromaCache[tone] = chroma
        return chroma
    }
}

// MARK: SchemeTonalSpot（SPEC_2021 TONAL_SPOT，isDark=false，contrast=0.0）

/// dynamic_scheme.ts 的 DynamicSchemePalettesDelegateImpl2021 分支：
/// Primary (hue, 36) / Secondary (hue, 16) / Tertiary (hue+60, 24) /
/// Neutral (hue, 6) / NeutralVariant (hue, 8)；Error 在 2021 代理里未定义，
/// 构造器回退到 (25, 84)。暮光 y89.java 走同一 TONAL_SPOT 路径。
private struct Md3SchemeTonalSpot {
    let primaryPalette: Md3TonalPalette
    let secondaryPalette: Md3TonalPalette
    let tertiaryPalette: Md3TonalPalette
    let neutralPalette: Md3TonalPalette
    let neutralVariantPalette: Md3TonalPalette
    let errorPalette: Md3TonalPalette

    init(seedArgb: UInt32) {
        let source = Md3Hct.fromInt(seedArgb)
        primaryPalette = Md3TonalPalette.fromHueAndChroma(source.hue, 36.0)
        secondaryPalette = Md3TonalPalette.fromHueAndChroma(source.hue, 16.0)
        tertiaryPalette = Md3TonalPalette.fromHueAndChroma(md3SanitizeDegreesDouble(source.hue + 60.0), 24.0)
        neutralPalette = Md3TonalPalette.fromHueAndChroma(source.hue, 6.0)
        neutralVariantPalette = Md3TonalPalette.fromHueAndChroma(source.hue, 8.0)
        errorPalette = Md3TonalPalette.fromHueAndChroma(25.0, 84.0)
    }

    var allPalettes: [Md3TonalPalette] {
        [primaryPalette, secondaryPalette, tertiaryPalette, neutralPalette, neutralVariantPalette, errorPalette]
    }
}

// MARK: - 1. 参考色 ReferenceColorView

/// 5 个分类 Tab（标准/中国色/日本色/美国色/希腊色）浏览单色卡；
/// 顶部搜索框（中文名和英文名都匹配）；点卡弹出详情窗。
struct ReferenceColorView: View {
    @State private var tabIndex = 0
    @State private var searchText = ""
    @State private var selected: MediaSelectedColor? = nil

    private var currentColors: [ToolReferenceColor] {
        toolReferenceColorGroups[tabIndex].colors
    }

    private var filteredColors: [ToolReferenceColor] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return currentColors
        }
        let lower = query.lowercased()
        return currentColors.filter { $0.name.lowercased().contains(lower) || $0.english.lowercased().contains(lower) }
    }

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(0..<toolReferenceColorGroups.count, id: \.self) { i in
                            mediaFilterChip(toolReferenceColorGroups[i].title, selected: tabIndex == i) {
                                tabIndex = i
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                MediaSearchField(text: $searchText, placeholder: "搜索颜色名…")
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                mediaCountLabel("共 \(filteredColors.count) 色")
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(0..<filteredColors.count, id: \.self) { i in
                            let color = filteredColors[i]
                            Button(action: {
                                selected = MediaSelectedColor(title: color.name, subtitle: color.english, argb: color.argb)
                            }) {
                                VStack(alignment: .leading, spacing: 6) {
                                    RoundedRectangle(cornerRadius: 8)
                                    .fill(Color(hex: color.argb))
                                    .frame(height: 56)
                                    Text(color.name)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(TEXT)
                                    .lineLimit(1)
                                    Text(md3HexString(color.argb))
                                    .font(.system(size: 11))
                                    .foregroundColor(SUBTITLE)
                                    .lineLimit(1)
                                }
                                .padding(8)
                                .background(CARD_BG)
                                .cornerRadius(12)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                    .stroke(BORDER, lineWidth: 1)
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
        }
        .navigationTitle("参考色")
        .sheet(item: $selected) { item in
            MediaColorDetailSheet(title: item.title, subtitle: item.subtitle, argb: item.argb)
        }
    }
}

// MARK: - 2. MD3参考色 Md3ColorView

/// 种子色 → Material 3 六角色色板（TONAL_SPOT、SPEC_2021、浅色方案）。
/// 默认种子色取品牌绿 #1A6B52（任务说的“当前主题色”在工程里没有
/// 唯一对应的常量，取首个预设芯片的品牌绿；界面里可改）。
/// 自检提示：种子 #6750A4 时 Primary tone 40 = #65558F，不是 #6750A4
/// 本身——主色板 chroma 固定 36，低于种子色 chroma 47.86，
/// 这是 TONAL_SPOT 规范行为，不是移植错误（见文件头注释）。
struct Md3ColorView: View {
    private static let tones = [0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 95, 99, 100]
    private static let defaultSeedArgb: UInt32 = 0xFF1A6B52
    private static let presets: [(String, UInt32)] = [
        ("品牌绿", 0xFF1A6B52), ("M3紫", 0xFF6750A4), ("蓝", 0xFF4285F4), ("青", 0xFF00897B),
        ("绿", 0xFF2E7D32), ("黄", 0xFFF9A825), ("橙", 0xFFEF6C00), ("红", 0xFFD32F2F),
        ("粉", 0xFFE91E63), ("蓝灰", 0xFF607D8B),
    ]
    private static let roleNames = [
        "主色 Primary", "次要色 Secondary", "第三色 Tertiary",
        "中性色 Neutral", "中性变体 Neutral Variant", "错误色 Error",
    ]

    @State private var seedArgb: UInt32 = Md3ColorView.defaultSeedArgb
    @State private var hexInput = ""
    @State private var hexError: String? = nil
    @State private var selected: MediaSelectedColor? = nil

    /// 6 角色 × 13 tone 的 ARGB（按种子色实时算，约 170 次求解，
    /// 每求解一次几微秒，纯计算属性，不存 @State，不会过期）。
    private var palettes: [[UInt32]] {
        Md3SchemeTonalSpot(seedArgb: seedArgb).allPalettes.map { palette in
            Self.tones.map { palette.tone($0) }
        }
    }

    private var seedHctText: String {
        let hct = Md3Hct.fromInt(seedArgb)
        return String(format: "HCT H %.1f · C %.1f · T %.1f", hct.hue, hct.chroma, hct.tone)
    }

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 10)
                        .fill(Color(hex: seedArgb))
                        .frame(width: 56, height: 56)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                            .stroke(BORDER, lineWidth: 1)
                        )
                        VStack(alignment: .leading, spacing: 4) {
                            Text("种子色 \(md3HexString(seedArgb))")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(TEXT)
                            Text(seedHctText)
                            .font(.system(size: 13))
                            .foregroundColor(SUBTITLE)
                        }
                        Spacer()
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(0..<Self.presets.count, id: \.self) { i in
                                presetChip(Self.presets[i])
                            }
                        }
                    }
                    HStack(spacing: 8) {
                        TextField("#6750A4", text: $hexInput)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .font(.system(size: 15))
                        .foregroundColor(TEXT)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(SURFACE)
                        .cornerRadius(10)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                            .stroke(BORDER, lineWidth: 1)
                        )
                        Button(action: applyHexInput) {
                            Text("应用")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(BG)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(CYAN)
                            .cornerRadius(10)
                        }
                    }
                    if let error = hexError {
                        Text(error)
                        .font(.system(size: 13))
                        .foregroundColor(PINK)
                    }
                    Text("浅色方案 · TONAL_SPOT · SPEC_2021。主色板 chroma 固定为 36，种子色本身不一定出现在色板中。")
                    .font(.system(size: 12))
                    .foregroundColor(SUBTITLE)
                    ForEach(0..<Self.roleNames.count, id: \.self) { roleIndex in
                        roleSection(roleIndex: roleIndex)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
            }
        }
        .navigationTitle("MD3参考色")
        .sheet(item: $selected) { item in
            MediaColorDetailSheet(title: item.title, subtitle: item.subtitle, argb: item.argb)
        }
    }

    private func presetChip(_ preset: (String, UInt32)) -> some View {
        let isSelected = seedArgb == preset.1
        return Button(action: {
            seedArgb = preset.1
            hexInput = ""
            hexError = nil
        }) {
            HStack(spacing: 6) {
                Circle()
                .fill(Color(hex: preset.1))
                .frame(width: 16, height: 16)
                .overlay(Circle().stroke(BORDER, lineWidth: 1))
                Text(preset.0)
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .foregroundColor(isSelected ? BG : TEXT)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(isSelected ? CYAN : SURFACE)
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                .stroke(isSelected ? CYAN : BORDER, lineWidth: 1)
            )
        }
    }

    private func applyHexInput() {
        let raw = hexInput.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "#", with: "")
        .replacingOccurrences(of: "0x", with: "")
        .replacingOccurrences(of: "0X", with: "")
        let hexDigits = raw.uppercased()
        let isHex = hexDigits.allSatisfy { $0.isHexDigit }
        if isHex && hexDigits.count == 6 {
            seedArgb = 0xFF000000 | (UInt32(hexDigits, radix: 16) ?? 0)
            hexError = nil
            hexInput = ""
        } else if isHex && hexDigits.count == 8 {
            seedArgb = UInt32(hexDigits, radix: 16) ?? 0xFF000000
            hexError = nil
            hexInput = ""
        } else {
            hexError = "请输入 6 位 HEX，如 #6750A4"
        }
    }

    private func roleSection(roleIndex: Int) -> some View {
        let palette = Md3SchemeTonalSpot(seedArgb: seedArgb).allPalettes[roleIndex]
        let paletteInfo = String(format: "H %.0f · C %.0f", palette.hue, palette.chroma)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(Self.roleNames[roleIndex])
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(TEXT)
                Spacer()
                Text(paletteInfo)
                .font(.system(size: 12))
                .foregroundColor(SUBTITLE)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(0..<Self.tones.count, id: \.self) { toneIndex in
                        let tone = Self.tones[toneIndex]
                        let argb = palettes[roleIndex][toneIndex]
                        Button(action: {
                            selected = MediaSelectedColor(
                                title: "\(Self.roleNames[roleIndex]) · Tone \(tone)",
                                subtitle: md3HexString(argb),
                                argb: argb
                            )
                        }) {
                            VStack(spacing: 4) {
                                Text("\(tone)")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(md3IsLightArgb(argb) ? Color(hex: 0xFF000000) : Color(hex: 0xFFFFFFFF))
                                .frame(width: 64, height: 44)
                                .background(Color(hex: argb))
                                .cornerRadius(8)
                                Text(md3HexString(argb))
                                .font(.system(size: 9))
                                .foregroundColor(SUBTITLE)
                                .lineLimit(1)
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 3. 渐变色参考 GradientReferenceView

/// 网格浏览渐变卡片（横向线性渐变条 + 英文名 + 两端 hex）；
/// 顶部搜索框（按英文名过滤）；点卡弹出详情窗。
struct GradientReferenceView: View {
    @State private var searchText = ""
    @State private var selected: MediaSelectedGradient? = nil

    private var filteredEntries: [ToolGradientEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return toolGradientEntries
        }
        let lower = query.lowercased()
        return toolGradientEntries.filter { $0.name.lowercased().contains(lower) }
    }

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            VStack(spacing: 0) {
                MediaSearchField(text: $searchText, placeholder: "搜索渐变名…")
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                mediaCountLabel("共 \(filteredEntries.count) 组")
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(0..<filteredEntries.count, id: \.self) { i in
                            let entry = filteredEntries[i]
                            Button(action: {
                                selected = MediaSelectedGradient(entry: entry)
                            }) {
                                VStack(alignment: .leading, spacing: 6) {
                                    LinearGradient(
                                        colors: [Color(hex: entry.startArgb), Color(hex: entry.endArgb)],
                                        startPoint: .leading, endPoint: .trailing
                                    )
                                    .frame(height: 56)
                                    .cornerRadius(8)
                                    Text(entry.name)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundColor(TEXT)
                                    .lineLimit(1)
                                    Text("\(md3HexString(entry.startArgb)) → \(md3HexString(entry.endArgb))")
                                    .font(.system(size: 11))
                                    .foregroundColor(SUBTITLE)
                                    .lineLimit(1)
                                }
                                .padding(8)
                                .background(CARD_BG)
                                .cornerRadius(12)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                    .stroke(BORDER, lineWidth: 1)
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
        }
        .navigationTitle("渐变色参考")
        .sheet(item: $selected) { item in
            MediaGradientDetailSheet(entry: item.entry)
        }
    }
}

// MARK: - 4. 配色参考 ColorPaletteView

/// 网格浏览“三色一组”的配色方案卡（一行 3 个色块）；
/// 顶部搜索框（按英文名过滤，组内任一色名命中即保留整组）；
/// 点卡片里的某个单色弹出该色的详情窗（同参考色样式）。
/// 英文名是机器味短语，保留英文展示，不翻译。
struct ColorPaletteView: View {
    @State private var searchText = ""
    @State private var selected: MediaSelectedColor? = nil

    private var filteredGroups: [[ToolPaletteColor]] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return toolPaletteGroups
        }
        let lower = query.lowercased()
        return toolPaletteGroups.filter { group in
            group.contains { $0.name.lowercased().contains(lower) }
        }
    }

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            VStack(spacing: 0) {
                MediaSearchField(text: $searchText, placeholder: "搜索配色名…")
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                mediaCountLabel("共 \(filteredGroups.count) 组")
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(0..<filteredGroups.count, id: \.self) { groupIndex in
                            let group = filteredGroups[groupIndex]
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    ForEach(0..<group.count, id: \.self) { colorIndex in
                                        let color = group[colorIndex]
                                        Button(action: {
                                            selected = MediaSelectedColor(title: color.name, subtitle: "", argb: color.argb)
                                        }) {
                                            VStack(spacing: 4) {
                                                RoundedRectangle(cornerRadius: 6)
                                                .fill(Color(hex: color.argb))
                                                .frame(height: 44)
                                                Text(color.name)
                                                .font(.system(size: 9))
                                                .foregroundColor(SUBTITLE)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.center)
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(8)
                            .background(CARD_BG)
                            .cornerRadius(12)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                .stroke(BORDER, lineWidth: 1)
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
        }
        .navigationTitle("配色参考")
        .sheet(item: $selected) { item in
            MediaColorDetailSheet(title: item.title, subtitle: item.subtitle, argb: item.argb)
        }
    }
}
