// ToolsMetal.swift —— 金属探测器（磁力计）。
// 对应暮光工具箱的金属探测器：安卓用 Sensor.TYPE_MAGNETIC_FIELD，
// 显示值 = 磁场强度模长 sqrt(x²+y²+z²)，单位 μT。
// iOS 用 CoreMotion 磁力计（CMMotionManager），无第三方库。
// 注意：磁力计只有真机才有数据；模拟器上 isMagnetometerAvailable 为 false，
// 会走无传感器提示，这是正常的。
// 权限说明 NSMotionUsageDescription 由导航 agent 统一加到 project.yml，本文件不碰。
import CoreMotion
import SwiftUI

/// 磁力计状态持有者：一个 manager 实例复用到底，不每次调用都新建。
/// 回调只更新 @Published 数值，不做耗时操作。
final class MetalDetector: ObservableObject {
    private let manager = CMMotionManager()

    @Published var isAvailable = false
    @Published var x: Double = 0
    @Published var y: Double = 0
    @Published var z: Double = 0
    @Published var magnitude: Double = 0

    /// 初始化时用同一个 manager 实例查一次可用性，避免真机首帧先闪一下无传感器提示。
    init() {
        isAvailable = manager.isMagnetometerAvailable
    }

    /// 开始采样（约 10 Hz）。无磁力计时只把 isAvailable 置 false，不启动、不崩溃。
    func start() {
        guard manager.isMagnetometerAvailable else {
            isAvailable = false
            return
        }
        isAvailable = true
        guard !manager.isMagnetometerActive else { return }
        manager.magnetometerUpdateInterval = 0.1
        manager.startMagnetometerUpdates(to: .main) { [weak self] data, _ in
            guard let self = self, let data = data else { return }
            let field = data.magneticField
            self.x = field.x
            self.y = field.y
            self.z = field.z
            self.magnitude = (field.x * field.x + field.y * field.y + field.z * field.z).squareRoot()
        }
    }

    /// 停止采样，视图消失时调用，防止后台空转。
    func stop() {
        if manager.isMagnetometerActive {
            manager.stopMagnetometerUpdates()
        }
    }
}

struct MetalDetectorView: View {
    @StateObject private var detector = MetalDetector()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("金属探测器")
                    .font(.display(22))
                    .foregroundColor(TEXT)
                Text("靠近金属物体时，磁场强度会明显上升")
                    .font(.system(size: 13))
                    .foregroundColor(SUBTITLE)

                if !detector.isAvailable {
                    VStack(spacing: 12) {
                        Text("🧲")
                            .font(.system(size: 44))
                        Text("当前设备没有磁力计，无法使用金属探测器")
                            .font(.system(size: 15))
                            .foregroundColor(TEXT)
                            .multilineTextAlignment(.center)
                        Text("磁力计只在真机上有，模拟器上不可用")
                            .font(.system(size: 13))
                            .foregroundColor(SUBTITLE)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .background(CARD_BG)
                    .cornerRadius(16)
                } else {
                    // 大字磁场强度模长。
                    VStack(spacing: 4) {
                        Text(String(format: "%.1f", detector.magnitude))
                            .font(.display(56))
                            .foregroundColor(strengthColor)
                        Text("μT · 磁场强度")
                            .font(.system(size: 13))
                            .foregroundColor(SUBTITLE)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(CARD_BG)
                    .cornerRadius(16)

                    // 强度条：模长 0–200 μT 线性映射宽度，颜色随强度变化。
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("强度")
                                .font(.system(size: 13))
                                .foregroundColor(SUBTITLE)
                            Spacer()
                            Text(statusText)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(strengthColor)
                        }
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(DOT_OFF)
                                    .frame(height: 10)
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(strengthColor)
                                    .frame(
                                        width: geometry.size.width * barRatio,
                                        height: 10
                                    )
                            }
                        }
                        .frame(height: 10)
                        HStack {
                            Text("0")
                            Spacer()
                            Text("200 μT")
                        }
                        .font(.system(size: 11))
                        .foregroundColor(SUBTITLE)
                    }
                    .padding(16)
                    .background(CARD_BG)
                    .cornerRadius(16)

                    // 三轴数值。
                    VStack(spacing: 0) {
                        axisRow(label: "X 轴", value: detector.x)
                        Divider().background(BORDER)
                        axisRow(label: "Y 轴", value: detector.y)
                        Divider().background(BORDER)
                        axisRow(label: "Z 轴", value: detector.z)
                    }
                    .padding(.horizontal, 16)
                    .background(CARD_BG)
                    .cornerRadius(16)
                }
            }
            .padding(16)
        }
        .background(BG)
        .onAppear { detector.start() }
        .onDisappear { detector.stop() }
    }

    /// 强度条比例：模长 0–200 μT 线性映射，超过 200 按满格算。
    private var barRatio: CGFloat {
        CGFloat(min(max(detector.magnitude / 200.0, 0), 1))
    }

    /// 强度颜色：<60 μT 电光青，60–120 μT 琥珀橙，>120 μT 红。
    private var strengthColor: Color {
        if detector.magnitude > 120 {
            return Color(hex: 0xFFEF4444)
        } else if detector.magnitude >= 60 {
            return AMBER
        } else {
            return CYAN
        }
    }

    /// 状态文案（阈值写死）。
    private var statusText: String {
        if detector.magnitude > 120 {
            return "强磁场！"
        } else if detector.magnitude >= 60 {
            return "附近可能有金属"
        } else {
            return "环境磁场正常"
        }
    }

    private func axisRow(label: String, value: Double) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 15))
                .foregroundColor(TEXT)
            Spacer()
            Text(String(format: "%.1f μT", value))
                .font(.system(size: 15, weight: .medium, design: .monospaced))
                .foregroundColor(SUBTITLE)
        }
        .padding(.vertical, 12)
    }
}
