// ToolsOffline.swift —— 1 个纯离线工具（屏幕尺子）。
// 不联网、不调任何接口、不写任何令牌/Key。
// 2026-11-23 用户删了进制转换 / 摩斯电码 / 万年历，只剩屏幕尺子
//（进制转换的 BigInteger 思路、摩斯码表、万年历的农历逻辑随视图一起删了）。
import Foundation
import SwiftUI
import UIKit

// MARK: - 尺子用的机型表（全部 toolsOffline 前缀，避免与工程其他文件重名）

/// 查不到的机型 fallback 460，并在页面小字注明。
private let toolsOfflinePPIByModel: [String: Int] = [
    // 460 PPI：iPhone 12 / 13 / 14 / 15 / 16（含 Pro，不含 Pro Max / mini）。
    "iPhone13,2": 460, "iPhone13,3": 460, "iPhone13,4": 458,   // 12 / 12 Pro / 12 Pro Max
    "iPhone14,5": 460, "iPhone14,4": 476, "iPhone14,2": 460, "iPhone14,3": 460, // 13 / 13 mini / 13 Pro / 13 Pro Max
    "iPhone14,7": 460, "iPhone14,8": 458, "iPhone15,2": 460, "iPhone15,3": 460, // 14 / 14 Plus / 14 Pro / 14 Pro Max
    "iPhone15,4": 460, "iPhone15,5": 460, "iPhone16,1": 460, "iPhone16,2": 460, // 15 / 15 Plus / 15 Pro / 15 Pro Max
    "iPhone17,1": 460, "iPhone17,2": 460, "iPhone17,3": 460, "iPhone17,4": 460, "iPhone17,5": 460, // 16 Pro / 16 Pro Max / 16 / 16 Plus / 16e
    // 458 PPI：iPhone X / XS / XS Max / 11 Pro / 11 Pro Max。
    "iPhone10,3": 458, "iPhone10,6": 458, "iPhone11,2": 458, "iPhone11,4": 458, "iPhone11,6": 458,
    "iPhone12,3": 458, "iPhone12,5": 458,
    // 476 PPI：iPhone 12 mini / 13 mini。
    "iPhone13,1": 476,
    // 401 PPI：Plus 机型（6s Plus / 7 Plus / 8 Plus）。
    "iPhone8,2": 401, "iPhone9,2": 401, "iPhone9,4": 401, "iPhone10,2": 401, "iPhone10,5": 401,
    // 326 PPI：iPhone 6s / SE / 7 / 8 / XR / 11 / SE 2 / SE 3。
    "iPhone8,1": 326, "iPhone8,4": 326, "iPhone9,1": 326, "iPhone9,3": 326,
    "iPhone10,1": 326, "iPhone10,4": 326, "iPhone11,8": 326, "iPhone12,1": 326,
    "iPhone12,8": 326, "iPhone14,6": 326,
]

/// 机型标识 → 显示名（PPI 表里有的机型才有名字，未知机型直接显示标识）。
private let toolsOfflineModelNames: [String: String] = [
    "iPhone8,1": "iPhone 6s", "iPhone8,2": "iPhone 6s Plus", "iPhone8,4": "iPhone SE",
    "iPhone9,1": "iPhone 7", "iPhone9,2": "iPhone 7 Plus", "iPhone9,3": "iPhone 7", "iPhone9,4": "iPhone 7 Plus",
    "iPhone10,1": "iPhone 8", "iPhone10,2": "iPhone 8 Plus", "iPhone10,3": "iPhone X", "iPhone10,4": "iPhone 8",
    "iPhone10,5": "iPhone 8 Plus", "iPhone10,6": "iPhone X",
    "iPhone11,2": "iPhone XS", "iPhone11,4": "iPhone XS Max", "iPhone11,6": "iPhone XS Max", "iPhone11,8": "iPhone XR",
    "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max", "iPhone12,8": "iPhone SE (2代)",
    "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
    "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max", "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13",
    "iPhone14,6": "iPhone SE (3代)", "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
    "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max", "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
    "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
    "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max", "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus",
    "iPhone17,5": "iPhone 16e",
]

/// utsname 取硬件型号（如 iPhone16,1）。用 Mirror 读 machine 元组，避开不安全的指针转换。
private func toolsOfflineDeviceModel() -> String {
    var sysinfo = utsname()
    uname(&sysinfo)
    var identifier = ""
    for child in Mirror(reflecting: sysinfo.machine).children {
        if let value = child.value as? Int8, value != 0 {
            identifier.append(String(UnicodeScalar(UInt8(value))))
        }
    }
    return identifier
}

struct ScreenRulerView: View {
    private var modelIdentifier: String { toolsOfflineDeviceModel() }
    private var ppi: Int { toolsOfflinePPIByModel[modelIdentifier] ?? 460 }
    private var isFallback: Bool { toolsOfflinePPIByModel[modelIdentifier] == nil }
    private var modelName: String { toolsOfflineModelNames[modelIdentifier] ?? modelIdentifier }
    private var scale: CGFloat { UIScreen.main.scale }

    /// 每厘米对应的 points 数：1 厘米 = PPI / 2.54 像素；1 point = scale 个像素。
    private var pointsPerCm: CGFloat {
        CGFloat(ppi) / 2.54 / scale
    }

    private var rulerWidth: CGFloat { pointsPerCm * 30 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("屏幕尺子")
                    .font(.display(20))
                    .foregroundColor(TEXT)
                VStack(alignment: .leading, spacing: 4) {
                    Text("机型：\(modelName)（\(modelIdentifier)）")
                        .font(.system(size: 15))
                        .foregroundColor(TEXT)
                    Text("PPI：\(ppi)" + (isFallback ? "（未识别机型，按 460 估算）" : ""))
                        .font(.system(size: 15))
                        .foregroundColor(isFallback ? Color(hex: 0xFFFFB020) : TEXT)
                    Text("每厘米 \(String(format: "%.1f", pointsPerCm)) points（屏幕 scale \(String(format: "%.1f", scale))）")
                        .font(.system(size: 13))
                        .foregroundColor(SUBTITLE)
                    Text("把实物贴在屏幕上比对。刻度按内置 PPI 表换算，未识别机型可能有误差。")
                        .font(.system(size: 13))
                        .foregroundColor(SUBTITLE)
                }

                Text("横向滑动查看 0–30 厘米")
                    .font(.system(size: 13))
                    .foregroundColor(SUBTITLE)

                ScrollView(.horizontal, showsIndicators: true) {
                    Canvas { context, size in
                        // 底板。
                        context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: size.height)),
                                     with: .color(CARD_BG))
                        // 刻度：每 1mm 一格；每 5mm 中刻度；每 1cm 长刻度 + 数字。
                        for mm in 0...300 {
                            let x = CGFloat(mm) * pointsPerCm / 10
                            let isCm = mm % 10 == 0
                            let isHalfCm = mm % 5 == 0
                            let tickHeight: CGFloat = isCm ? 34 : (isHalfCm ? 22 : 12)
                            var path = Path()
                            path.move(to: CGPoint(x: x, y: 0))
                            path.addLine(to: CGPoint(x: x, y: tickHeight))
                            context.stroke(path, with: .color(isCm ? CYAN : TEXT), lineWidth: isCm ? 2 : 1)
                            if isCm {
                                let label = Text("\(mm / 10)")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(TEXT)
                                context.draw(label, at: CGPoint(x: x, y: 52), anchor: .top)
                            }
                        }
                    }
                    .frame(width: rulerWidth, height: 72)
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(BORDER, lineWidth: 1))
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("怎么用")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(TEXT)
                    Text("1. 把要量的东西贴在屏幕刻度旁。\n2. 左右滑动尺子，把 0 刻度对到物品一端。\n3. 读另一端的厘米数（每小格 1 毫米）。")
                        .font(.system(size: 14))
                        .foregroundColor(SUBTITLE)
                }
                .padding(14)
                .background(SURFACE)
                .cornerRadius(12)
            }
            .padding(16)
        }
        .background(BG)
    }
}
