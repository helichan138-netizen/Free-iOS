// ToolsMediaImage.swift —— 工具分区里的 5 个媒体图片工具（纯本地处理）。
// 九宫格切图 / 图片压缩 / 图片取色 / 图片主题色 / 调色板。
// 2026-11-24，按 tools-research-2026-11-24-media-image.md 实现。
// 选图统一用 PHPickerViewController（iOS 14+，只读选中图，无需整库权限）；
// 导出统一用 UIActivityViewController 分享单；iOS 没有公开 Download 目录；
// 保存到相册用 PHPhotoLibrary（权限键 NSPhotoLibraryAddUsageDescription 由
// 协调人统一加进 Info.plist，本文件不碰）。
// 注意：iOS 14+ 只支持 WebP 解码、不支持编码，所以本文件只提供 JPEG / PNG
// 导出（与安卓版的功能差异，压缩页小字有说明）。
// 图片主题色算法是暮光内嵌 Palette 翻版的移植（UIKit 没有对等物）：
// 参数见文件底部注释；报告没写清的两处按 AndroidX Palette 惯例补齐
// （黑白过滤阈值、invertDiff 评分），已在注释里标明。
import CoreImage
import Foundation
import Photos
import PhotosUI
import SwiftUI
import UIKit

// MARK: - 共用小 helpers（全部 mi 前缀，避免与其它工具文件重名）

/// 字节数格式化：B / KB / MB。
private func miFormatBytes(_ count: Int) -> String {
    if count < 1024 { return "\(count) B" }
    if count < 1024 * 1024 { return String(format: "%.1f KB", Double(count) / 1024.0) }
    return String(format: "%.2f MB", Double(count) / Double(1024 * 1024))
}

/// 毫秒时间戳（导出文件名用）。
private func miMillisTimestamp() -> Int {
    Int(Date().timeIntervalSince1970 * 1000)
}

/// 写临时文件（分享单用 URL 才能带文件名），失败回 nil。
private func miWriteTempFile(data: Data, name: String) -> URL? {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    do {
        try data.write(to: url)
        return url
    } catch {
        return nil
    }
}

/// HEX 字符串解析：接受 #RRGGBB / RRGGBB / #AARRGGBB / AARRGGBB，
/// 返回 0~1 的 RGBA 四元组；解析失败回 nil。
private func miRGBADoubles(hexString: String) -> (r: Double, g: Double, b: Double, a: Double)? {
    var hex = hexString.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    if hex.hasPrefix("#") { hex.removeFirst() }
    guard hex.count == 6 || hex.count == 8, let value = UInt32(hex, radix: 16) else { return nil }
    if hex.count == 8 {
        let a = Double((value >> 24) & 0xFF) / 255.0
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return (r, g, b, a)
    }
    let r = Double((value >> 16) & 0xFF) / 255.0
    let g = Double((value >> 8) & 0xFF) / 255.0
    let b = Double(value & 0xFF) / 255.0
    return (r, g, b, 1.0)
}

private func miColorFromHexString(_ s: String) -> Color? {
    guard let c = miRGBADoubles(hexString: s) else { return nil }
    return Color(red: c.r, green: c.g, blue: c.b, opacity: c.a)
}

/// 0~255 整数转 #RRGGBB。
private func miHexString(r: Int, g: Int, b: Int) -> String {
    String(format: "#%02X%02X%02X", r, g, b)
}

/// 相对亮度（0~1），取色放大镜描边黑白切换用（>0.5 黑，否则白）。
private func miLuminance(r: Double, g: Double, b: Double) -> Double {
    0.2126 * r + 0.7152 * g + 0.0722 * b
}

// MARK: - HSL / HSV 换算（调色板内部存 HSL，色轮走 HSV，别混）

/// HSL（h 0~360，s/l 0~1）转 RGB（0~1）。
private func miHSLToRGB(h: Double, s: Double, l: Double) -> (r: Double, g: Double, b: Double) {
    let hh = (h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60.0
    let c = (1 - abs(2 * l - 1)) * s
    let x = c * (1 - abs(hh.truncatingRemainder(dividingBy: 2) - 1))
    let m = l - c / 2
    var r = 0.0
    var g = 0.0
    var b = 0.0
    switch Int(hh) {
    case 0:
        r = c
        g = x
    case 1:
        r = x
        g = c
    case 2:
        g = c
        b = x
    case 3:
        g = x
        b = c
    case 4:
        r = x
        b = c
    default:
        r = c
        b = x
    }
    return (r + m, g + m, b + m)
}

/// RGB（0~1）转 HSL（h 0~360，s/l 0~1）。
/// 饱和度按暮光 q3.d 的公式：Δ / (1 - |2L - 1|)。
private func miRGBToHSL(r: Double, g: Double, b: Double) -> (h: Double, s: Double, l: Double) {
    let maxV = max(r, g, b)
    let minV = min(r, g, b)
    let d = maxV - minV
    let l = (maxV + minV) / 2
    guard d > 0 else { return (0, 0, l) }
    let denom = 1 - abs(2 * l - 1)
    let s = denom > 0 ? d / denom : 0
    var h = 0.0
    if maxV == r {
        h = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6)
    } else if maxV == g {
        h = 60 * ((b - r) / d + 2)
    } else {
        h = 60 * ((r - g) / d + 4)
    }
    if h < 0 { h += 360 }
    return (h, s, l)
}

/// HSV（h 0~360，s/v 0~1）转 RGB（0~1）。
private func miHSVToRGB(h: Double, s: Double, v: Double) -> (r: Double, g: Double, b: Double) {
    let hh = (h.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60.0
    let c = v * s
    let x = c * (1 - abs(hh.truncatingRemainder(dividingBy: 2) - 1))
    let m = v - c
    var r = 0.0
    var g = 0.0
    var b = 0.0
    switch Int(hh) {
    case 0:
        r = c
        g = x
    case 1:
        r = x
        g = c
    case 2:
        g = c
        b = x
    case 3:
        g = x
        b = c
    case 4:
        r = x
        b = c
    default:
        r = c
        b = x
    }
    return (r + m, g + m, b + m)
}

/// HSV → HSL：先按 HSV 得 RGB，再用 max/min 公式算（照搬暮光 q3.d）。
private func miHSVToHSL(h: Double, s: Double, v: Double) -> (h: Double, s: Double, l: Double) {
    let rgb = miHSVToRGB(h: h, s: s, v: v)
    return miRGBToHSL(r: rgb.r, g: rgb.g, b: rgb.b)
}

/// HSL → HSV（色轮标记点位置换算用）。
private func miHSLToHSV(h: Double, s: Double, l: Double) -> (h: Double, s: Double, v: Double) {
    let v = l + s * min(l, 1 - l)
    let sv = v == 0 ? 0 : 2 * (1 - l / v)
    return (h, sv, v)
}

// MARK: - 图片归一化 / 下采样 / 像素读取

/// 按 EXIF 方向纠正并展平成方向向上的图（像素尺寸 = CGImage 尺寸，
/// scale 固定 1，坐标换算不再受 orientation / Retina scale 干扰）。
private func miNormalizedImage(_ image: UIImage) -> UIImage {
    guard let cg = image.cgImage else { return image }
    let size = CGSize(width: CGFloat(cg.width), height: CGFloat(cg.height))
    var format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    let renderer = UIGraphicsImageRenderer(size: size, format: format)
    return renderer.image { _ in
        image.draw(in: CGRect(origin: .zero, size: size))
    }
}

/// 最长边压到 maxLongEdge（等比），同时做方向纠正；已经够小的直接纠正返回。
private func miDownsampledImage(_ image: UIImage, maxLongEdge: CGFloat) -> UIImage {
    guard let cg = image.cgImage else { return image }
    let w = CGFloat(cg.width)
    let h = CGFloat(cg.height)
    let longest = max(w, h)
    guard longest > maxLongEdge else { return miNormalizedImage(image) }
    let scale = maxLongEdge / longest
    let newSize = CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())
    var format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
    return renderer.image { _ in
        image.draw(in: CGRect(origin: .zero, size: newSize))
    }
}

/// 单点采样（无插值、无平均）：从归一化 CGImage 里裁 1×1 再读像素。
private func miSamplePixel(cgImage: CGImage, x: Int, y: Int) -> (r: Int, g: Int, b: Int)? {
    let px = min(max(x, 0), cgImage.width - 1)
    let py = min(max(y, 0), cgImage.height - 1)
    guard let cropped = cgImage.cropping(to: CGRect(x: CGFloat(px), y: CGFloat(py), width: 1, height: 1)) else { return nil }
    guard let ctx = CGContext(
        data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    guard let data = ctx.data else { return nil }
    let p = data.bindMemory(to: UInt8.self, capacity: 4)
    return (Int(p[0]), Int(p[1]), Int(p[2]))
}

/// 以 (centerX, centerY) 为中心裁 size×size 区域（放大镜用），贴边时 clamp。
private func miCropRegion(cgImage: CGImage, centerX: Int, centerY: Int, size: Int) -> UIImage? {
    let half = size / 2
    let w = min(size, cgImage.width)
    let h = min(size, cgImage.height)
    let x = min(max(centerX - half, 0), max(0, cgImage.width - w))
    let y = min(max(centerY - half, 0), max(0, cgImage.height - h))
    guard let cropped = cgImage.cropping(to: CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(w), height: CGFloat(h))) else { return nil }
    return UIImage(cgImage: cropped)
}

// MARK: - PHPicker / 分享单 / 存相册

/// PHPicker 选一张图（只读选中图，无需整库权限），回调回主线程。
private struct MiPhotoPicker: UIViewControllerRepresentable {
    var onPick: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onPick: (UIImage?) -> Void

        init(onPick: @escaping (UIImage?) -> Void) {
            self.onPick = onPick
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard let provider = results.first?.itemProvider,
                  provider.canLoadObject(ofClass: UIImage.self) else {
                onPick(nil)
                return
            }
            provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
                DispatchQueue.main.async {
                    self?.onPick(object as? UIImage)
                }
            }
        }
    }
}

/// UIActivityViewController 分享单（iPad 要给 popover 一个 sourceView）。
private struct MiShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let pop = vc.popoverPresentationController {
            pop.sourceView = vc.view
            pop.sourceRect = CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        return vc
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// 保存一张图到相册（addOnly 权限；回调回主线程：成功 / 失败原因）。
private func miSaveImageToPhotos(_ image: UIImage, completion: @escaping (Bool, String?) -> Void) {
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
        guard status == .authorized || status == .limited else {
            DispatchQueue.main.async { completion(false, "没有相册权限，无法保存") }
            return
        }
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        }) { success, error in
            DispatchQueue.main.async {
                if success {
                    completion(true, nil)
                } else {
                    completion(false, error?.localizedDescription ?? "保存失败")
                }
            }
        }
    }
}

/// 工具页通用样式：深色卡片。
private struct MiCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(CARD_BG)
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(BORDER, lineWidth: 1))
    }
}

/// 工具页通用主按钮（CYAN 底 + 深字，与 ToolsNetwork 的换一句按钮一致）。
private struct MiPrimaryButton: View {
    let title: String
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(BG)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(disabled ? DOT_OFF : CYAN)
                .cornerRadius(12)
        }
        .disabled(disabled)
    }
}

// MARK: - 1. 九宫格切图

/// 选一张图，拖动 + 双指缩放对齐九宫格参考线，导出 9 张正方形小图。
/// 裁剪边长取预览尺寸换算后向下取整到 3 的倍数（不小于 3），左上角按
/// 缩放 / 偏移算出并 clamp 在图内；逐块 CGImage 裁剪，PNG 写出。
struct GridCutView: View {
    @State private var image: UIImage? = nil
    @State private var showPicker = false
    @State private var scale: Double = 1.0
    @State private var baseScale: Double = 1.0
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero
    @State private var previewSide: CGFloat = 300
    @State private var exporting = false
    @State private var shareItems: [Any]? = nil
    @State private var showShare = false
    @State private var alertMessage: String? = nil
    @State private var showAlert = false

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    if let image = image {
                        gridPreview(image: image)
                        Text("拖动移动画面，双指缩放对齐九宫格线")
                            .font(.system(size: 13))
                            .foregroundColor(SUBTITLE)
                        HStack(spacing: 12) {
                            Button(action: { resetTransform() }) {
                                Text("重置位置")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(TEXT)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .background(SURFACE)
                                    .cornerRadius(10)
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(BORDER, lineWidth: 1))
                            }
                            Button(action: { showPicker = true }) {
                                Text("换一张图")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(TEXT)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .background(SURFACE)
                                    .cornerRadius(10)
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(BORDER, lineWidth: 1))
                            }
                        }
                        MiPrimaryButton(
                            title: exporting ? "导出中…" : "导出 9 张图",
                            disabled: exporting,
                            action: { exportTiles() }
                        )
                    } else {
                        VStack(spacing: 12) {
                            Text("把一张图切成九宫格")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(TEXT)
                            Text("选图后拖动、双指缩放，让画面与九宫格线对齐再导出。")
                                .font(.system(size: 14))
                                .foregroundColor(SUBTITLE)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.top, 40)
                        MiPrimaryButton(title: "选择图片", disabled: false, action: { showPicker = true })
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
        }
        .navigationTitle("九宫格切图")
        .sheet(isPresented: $showPicker) {
            MiPhotoPicker { picked in
                showPicker = false
                if let picked = picked {
                    // 大图先下采样到最长边 2048 再裁。
                    image = miDownsampledImage(picked, maxLongEdge: 2048)
                    resetTransform()
                }
            }
        }
        .sheet(isPresented: $showShare) {
            if let items = shareItems {
                MiShareSheet(items: items)
            } else {
                EmptyView()
            }
        }
        .alert("提示", isPresented: $showAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    /// 预览区：正方形，图按 fit 摆、再按 scale/offset 变，上面画九宫格线。
    private func gridPreview(image: UIImage) -> some View {
        GeometryReader { geo in
            let side = min(geo.size.width, 400)
            let dims = displayDims(image: image, previewSide: side)
            ZStack {
                SURFACE
                Image(uiImage: image)
                    .resizable()
                    .frame(width: dims.width, height: dims.height)
                    .offset(offset)
                    .clipped()
                Path { p in
                    p.move(to: CGPoint(x: side / 3, y: 0))
                    p.addLine(to: CGPoint(x: side / 3, y: side))
                    p.move(to: CGPoint(x: side * 2 / 3, y: 0))
                    p.addLine(to: CGPoint(x: side * 2 / 3, y: side))
                    p.move(to: CGPoint(x: 0, y: side / 3))
                    p.addLine(to: CGPoint(x: side, y: side / 3))
                    p.move(to: CGPoint(x: 0, y: side * 2 / 3))
                    p.addLine(to: CGPoint(x: side, y: side * 2 / 3))
                }
                .stroke(Color.white.opacity(0.85), lineWidth: 1)
            }
            .frame(width: side, height: side)
            .clipped()
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(BORDER, lineWidth: 1))
            .frame(maxWidth: .infinity, alignment: .center)
            .simultaneousGesture(
                DragGesture()
                    .onChanged { value in
                        let next = CGSize(
                            width: baseOffset.width + value.translation.width,
                            height: baseOffset.height + value.translation.height
                        )
                        offset = clampedOffset(next, scale: scale, previewSide: side, image: image)
                    }
                    .onEnded { _ in
                        baseOffset = offset
                    }
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { value in
                        scale = min(6.0, max(1.0, baseScale * value))
                        offset = clampedOffset(offset, scale: scale, previewSide: side, image: image)
                    }
                    .onEnded { _ in
                        baseScale = scale
                        baseOffset = offset
                    }
            )
            .onAppear {
                previewSide = side
            }
            .onChange(of: geo.size) { newSize in
                previewSide = min(newSize.width, 400)
            }
        }
        .frame(height: previewSide)
    }

    /// 图在预览里的显示尺寸（fit 进正方形，再乘缩放）。
    private func displayDims(image: UIImage, previewSide: CGFloat) -> (width: CGFloat, height: CGFloat) {
        guard let cg = image.cgImage else { return (previewSide, previewSide) }
        let fit = min(previewSide / CGFloat(cg.width), previewSide / CGFloat(cg.height))
        return (CGFloat(cg.width) * fit * CGFloat(scale), CGFloat(cg.height) * fit * CGFloat(scale))
    }

    /// 偏移夹在图内：图盖不住预览时不许移出。
    private func clampedOffset(_ value: CGSize, scale: Double, previewSide: CGFloat, image: UIImage) -> CGSize {
        let dims = displayDims(image: image, previewSide: previewSide)
        let maxX = max(0, (dims.width - previewSide) / 2)
        let maxY = max(0, (dims.height - previewSide) / 2)
        return CGSize(
            width: min(max(value.width, -maxX), maxX),
            height: min(max(value.height, -maxY), maxY)
        )
    }

    private func resetTransform() {
        scale = 1.0
        baseScale = 1.0
        offset = .zero
        baseOffset = .zero
    }

    private func exportTiles() {
        guard let source = image else { return }
        exporting = true
        let scaleValue = scale
        let offsetValue = offset
        let side = previewSide
        DispatchQueue.global(qos: .userInitiated).async {
            let urls = Self.buildTiles(image: source, previewSide: side, scale: scaleValue, offset: offsetValue)
            DispatchQueue.main.async {
                exporting = false
                if let urls = urls, !urls.isEmpty {
                    shareItems = urls
                    showShare = true
                } else {
                    alertMessage = "导出失败，图片太小或裁剪区域无效"
                    showAlert = true
                }
            }
        }
    }

    /// 按预览换算裁剪：边长 = 预览宽换算到原图像素后向下取整到 3 的倍数
    ///（不小于 3）；左上角按缩放 / 偏移算出并 clamp 在图内；逐块裁 PNG。
    private static func buildTiles(image: UIImage, previewSide: CGFloat, scale: Double, offset: CGSize) -> [URL]? {
        guard let cg = image.cgImage else { return nil }
        let imgW = cg.width
        let imgH = cg.height
        let fit = min(previewSide / CGFloat(imgW), previewSide / CGFloat(imgH))
        let dw = CGFloat(imgW) * fit * CGFloat(scale)
        let dh = CGFloat(imgH) * fit * CGFloat(scale)
        let ox = (previewSide - dw) / 2 + offset.width
        let oy = (previewSide - dh) / 2 + offset.height
        var side = Int((previewSide / dw) * CGFloat(imgW))
        side = (side / 3) * 3
        side = max(3, side)
        side = min(side, (imgW / 3) * 3, (imgH / 3) * 3)
        guard side >= 3 else { return nil }
        var ix = Int(((0 - ox) / dw) * CGFloat(imgW))
        var iy = Int(((0 - oy) / dh) * CGFloat(imgH))
        ix = min(max(ix, 0), imgW - side)
        iy = min(max(iy, 0), imgH - side)
        let tile = side / 3
        let stamp = miMillisTimestamp()
        var urls: [URL] = []
        for row in 0..<3 {
            for col in 0..<3 {
                let rect = CGRect(x: CGFloat(ix + col * tile), y: CGFloat(iy + row * tile), width: CGFloat(tile), height: CGFloat(tile))
                guard let piece = cg.cropping(to: rect) else { return nil }
                let tileImage = UIImage(cgImage: piece)
                guard let data = tileImage.pngData() else { return nil }
                let name = "gridcut_\(stamp)_\(row * 3 + col + 1).png"
                guard let url = miWriteTempFile(data: data, name: name) else { return nil }
                urls.append(url)
            }
        }
        return urls
    }
}

// MARK: - 2. 图片压缩

private enum MiCompressMode: String, CaseIterable {
    case quality
    case resize
    case target

    var title: String {
        switch self {
        case .quality: return "质量压缩"
        case .resize: return "尺寸缩放"
        case .target: return "按文件大小"
        }
    }
}

private enum MiImageFormat: String, CaseIterable {
    case jpeg
    case png

    var title: String {
        switch self {
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        }
    }

    var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .png: return "png"
        }
    }
}

private struct MiCompressResult {
    let data: Data?
    let width: Int
    let height: Int
    let quality: Int
    let exceededTarget: Bool
    let note: String
}

/// 选一张图，三种模式压缩，实时显示原始 / 压缩大小、压缩率、输出尺寸。
/// iOS 版不支持导出 WebP（iOS 14+ 只支持 WebP 解码不支持编码），
/// 所以格式只提供 JPEG / PNG。
/// 另可选“清晰度增强（本地锐化）”：先 Core Image 锐化、再按所选模式压缩；
/// 是本地锐化、不是 AI 超分，不能恢复已丢失的细节。
struct ImageCompressView: View {
    @State private var image: UIImage? = nil
    @State private var showPicker = false
    @State private var mode: MiCompressMode = .quality
    @State private var format: MiImageFormat = .jpeg
    @State private var quality: Double = 80
    @State private var ratio: Double = 50
    @State private var targetKB: Double = 200
    @State private var compressedData: Data? = nil
    @State private var outWidth = 0
    @State private var outHeight = 0
    @State private var usedQuality = 0
    @State private var exceededTarget = false
    @State private var computing = false
    @State private var computeToken = 0
    @State private var shareItems: [Any]? = nil
    @State private var showShare = false
    @State private var alertMessage: String? = nil
    @State private var showAlert = false
    // 原始大小缓存：pngData() 是全图 PNG 编码，相机照片要几百毫秒到几秒，
    // 绝不能放在 body 里每遍算——主线程卡在编码里时，点按和滑动全没反应。
    // 只在换图时后台算一次，跟压缩结果一起回主线程。
    @State private var originalSizeCache: Int = 0
    @State private var originalSizeImageID: ObjectIdentifier? = nil
    // 清晰度增强（本地锐化）：默认关，关掉时行为与原来完全一致。
    @State private var enhanceEnabled = false
    @State private var enhanceStrength: Double = 50
    @State private var enhancedPreview: UIImage? = nil
    @State private var previewShowsEnhanced = true
    @State private var enhanceApplied = false

    private var originalSize: Int {
        originalSizeCache
    }

    private var compressedSize: Int {
        compressedData?.count ?? 0
    }

    /// 预览图：增强开着、增强结果已算好、又选了“增强后”时显示增强图，否则原图。
    private var previewImage: UIImage? {
        if enhanceEnabled, previewShowsEnhanced, let enhanced = enhancedPreview {
            return enhanced
        }
        return image
    }

    private var ratioText: String {
        guard originalSize > 0, compressedSize > 0 else { return "—" }
        let saved = (1 - Double(compressedSize) / Double(originalSize)) * 100
        return String(format: "%.1f%%", saved)
    }

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    if let image = image {
                        Image(uiImage: previewImage ?? image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 240)
                            .cornerRadius(12)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(BORDER, lineWidth: 1))
                        Button(action: { showPicker = true }) {
                            Text("换一张图")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(TEXT)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(SURFACE)
                                .cornerRadius(10)
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(BORDER, lineWidth: 1))
                        }
                        if enhanceEnabled {
                            Picker("预览", selection: $previewShowsEnhanced) {
                                Text("原图").tag(false)
                                Text("增强后").tag(true)
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 260)
                        }
                        MiCard {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("压缩模式")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(TEXT)
                                Picker("压缩模式", selection: $mode) {
                                    ForEach(MiCompressMode.allCases, id: \.self) { m in
                                        Text(m.title).tag(m)
                                    }
                                }
                                .pickerStyle(.segmented)
                                Text("输出格式")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(TEXT)
                                Picker("输出格式", selection: $format) {
                                    ForEach(MiImageFormat.allCases, id: \.self) { f in
                                        Text(f.title).tag(f)
                                    }
                                }
                                .pickerStyle(.segmented)
                                Text("iOS 版不支持导出 WebP（系统只支持 WebP 解码，不支持编码）。")
                                    .font(.system(size: 12))
                                    .foregroundColor(SUBTITLE)
                                switch mode {
                                case .quality:
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("质量：\(Int(quality))")
                                            .font(.system(size: 14))
                                            .foregroundColor(TEXT)
                                        Slider(value: $quality, in: 1...100, step: 1)
                                            .tint(CYAN)
                                    }
                                    if format == .png {
                                        Text("PNG 为无损格式，质量滑杆不起作用。")
                                            .font(.system(size: 12))
                                            .foregroundColor(SUBTITLE)
                                    }
                                case .resize:
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("缩放比例：\(Int(ratio))%")
                                            .font(.system(size: 14))
                                            .foregroundColor(TEXT)
                                        Slider(value: $ratio, in: 10...100, step: 1)
                                            .tint(CYAN)
                                        Text("缩放后按质量 90 编码。")
                                            .font(.system(size: 12))
                                            .foregroundColor(SUBTITLE)
                                    }
                                case .target:
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("目标大小：\(Int(targetKB)) KB")
                                            .font(.system(size: 14))
                                            .foregroundColor(TEXT)
                                        Slider(value: $targetKB, in: 10...5000, step: 10)
                                            .tint(CYAN)
                                        if format == .png {
                                            Text("PNG 为无损格式，质量参数无效，该模式对 PNG 基本不起作用。")
                                                .font(.system(size: 12))
                                                .foregroundColor(SUBTITLE)
                                        }
                                    }
                                }
                                Toggle("清晰度增强（本地锐化）", isOn: $enhanceEnabled)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(TEXT)
                                    .tint(CYAN)
                                if enhanceEnabled {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("增强强度：\(Int(enhanceStrength))%")
                                            .font(.system(size: 14))
                                            .foregroundColor(TEXT)
                                        Slider(value: $enhanceStrength, in: 0...100, step: 1)
                                            .tint(CYAN)
                                    }
                                }
                                Text("本地锐化增强，让模糊照片看起来更清晰；不是 AI 超分，无法恢复已丢失的细节。")
                                    .font(.system(size: 12))
                                    .foregroundColor(SUBTITLE)
                            }
                        }
                        MiCard {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("压缩结果")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(TEXT)
                                if computing {
                                    HStack(spacing: 8) {
                                        ProgressView()
                                            .tint(CYAN)
                                        Text("计算中…")
                                            .font(.system(size: 14))
                                            .foregroundColor(SUBTITLE)
                                    }
                                } else if let _ = compressedData {
                                    resultRow("原始大小", miFormatBytes(originalSize))
                                    resultRow("压缩大小", miFormatBytes(compressedSize))
                                    resultRow("压缩率", ratioText)
                                    resultRow("输出尺寸", "\(outWidth) × \(outHeight)")
                                    if enhanceEnabled {
                                        resultRow("清晰度增强", enhanceApplied ? "已开启 · 强度 \(Int(enhanceStrength))%" : "未生效，已用原图压缩")
                                    }
                                    if mode == .target && format == .jpeg {
                                        resultRow("实际质量", "\(usedQuality)")
                                    }
                                    if exceededTarget {
                                        Text("已达最低质量，仍超过目标大小。")
                                            .font(.system(size: 12))
                                            .foregroundColor(Color(hex: 0xFFFFB020))
                                    }
                                } else {
                                    Text("压缩失败，请换一张图重试。")
                                        .font(.system(size: 14))
                                        .foregroundColor(SUBTITLE)
                                }
                            }
                        }
                        MiPrimaryButton(
                            title: "导出",
                            disabled: compressedData == nil || computing,
                            action: { exportCompressed() }
                        )
                    } else {
                        VStack(spacing: 12) {
                            Text("图片压缩")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(TEXT)
                            Text("质量压缩、尺寸缩放、按文件大小三种模式，支持 JPEG / PNG，另可开启清晰度增强（本地锐化）。")
                                .font(.system(size: 14))
                                .foregroundColor(SUBTITLE)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.top, 40)
                        MiPrimaryButton(title: "选择图片", disabled: false, action: { showPicker = true })
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
        }
        .navigationTitle("图片压缩")
        .sheet(isPresented: $showPicker) {
            MiPhotoPicker { picked in
                showPicker = false
                if let picked = picked {
                    image = picked
                    enhancedPreview = nil
                    enhanceApplied = false
                    previewShowsEnhanced = true
                    refreshCompressed()
                }
            }
        }
        .sheet(isPresented: $showShare) {
            if let items = shareItems {
                MiShareSheet(items: items)
            } else {
                EmptyView()
            }
        }
        .alert("提示", isPresented: $showAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        .onChange(of: mode) { _ in refreshCompressed() }
        .onChange(of: format) { _ in refreshCompressed() }
        .onChange(of: quality) { _ in refreshCompressed() }
        .onChange(of: ratio) { _ in refreshCompressed() }
        .onChange(of: targetKB) { _ in refreshCompressed() }
        .onChange(of: enhanceEnabled) { _ in
            if enhanceEnabled { previewShowsEnhanced = true }
            refreshCompressed()
        }
        .onChange(of: enhanceStrength) { _ in refreshCompressed() }
    }

    private func resultRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 14))
                .foregroundColor(SUBTITLE)
            Spacer()
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(TEXT)
        }
    }

    /// 目标大小模式的每次完整编码放后台线程；用 token 丢弃过期结果。
    private func refreshCompressed() {
        guard let source = image else { return }
        computeToken += 1
        let token = computeToken
        let modeValue = mode
        let formatValue = format
        let qualityValue = quality
        let ratioValue = ratio
        let targetBytes = Int(targetKB) * 1024
        let enhanceOn = enhanceEnabled
        let enhanceStrengthValue = enhanceStrength
        // 换图才重算原始大小（后台一次 PNG 编码）；滑杆/切模式只重算压缩结果。
        let needOriginalSize = (originalSizeImageID != ObjectIdentifier(source))
        computing = true
        DispatchQueue.global(qos: .userInitiated).async {
            // 先增强、再按所选模式压缩；增强失败回原图，不崩。
            // 原始大小仍按原图算（不按增强图），“原始大小”语义不变。
            let enhanced: UIImage? = enhanceOn ? Self.enhanceImage(image: source, strength: enhanceStrengthValue) : nil
            let workImage = enhanced ?? source
            let result = Self.computeCompressed(
                image: workImage, mode: modeValue, format: formatValue,
                quality: qualityValue, ratio: ratioValue, targetBytes: targetBytes
            )
            let originalCount: Int? = needOriginalSize ? source.pngData()?.count : nil
            DispatchQueue.main.async {
                guard token == computeToken else { return }
                computing = false
                enhancedPreview = enhanced
                enhanceApplied = enhanced != nil
                if let originalCount = originalCount {
                    originalSizeCache = originalCount
                    originalSizeImageID = ObjectIdentifier(source)
                }
                compressedData = result.data
                outWidth = result.width
                outHeight = result.height
                usedQuality = result.quality
                exceededTarget = result.exceededTarget
            }
        }
    }

    /// 本地锐化增强（不是 AI 超分）：CIUnsharpMask 接 CISharpenLuminance。
    /// 两个滤镜名与参数均按 Apple《Core Image Filter Reference》核对：
    /// CIUnsharpMask：inputRadius（默认 2.5）、inputIntensity（默认 0.5），
    ///   iOS 6.0+ 可用；
    /// CISharpenLuminance：inputSharpness（默认 0.40，只作用于亮度、不动色度），
    ///   iOS 6.0+ 可用；该滤镜在 Apple 文档里只列了这两个参数，
    ///   所以不设文档没列的 inputRadius。
    /// 只在后台线程调用；任一步失败回 nil，调用方用原图继续。
    private static func enhanceImage(image: UIImage, strength: Double) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let s = min(max(strength / 100.0, 0), 1)
        let input = CIImage(cgImage: cg)
        guard let unsharp = CIFilter(name: "CIUnsharpMask") else { return nil }
        unsharp.setValue(input, forKey: kCIInputImageKey)
        unsharp.setValue(2.5, forKey: kCIInputRadiusKey)
        unsharp.setValue(0.15 + 0.6 * s, forKey: kCIInputIntensityKey)
        guard let sharpened = unsharp.outputImage else { return nil }
        guard let sharpen = CIFilter(name: "CISharpenLuminance") else { return nil }
        sharpen.setValue(sharpened, forKey: kCIInputImageKey)
        sharpen.setValue(0.1 + 0.5 * s, forKey: kCIInputSharpnessKey)
        guard let output = sharpen.outputImage else { return nil }
        let context = CIContext(options: nil)
        // 按输入 extent 渲染：卷积类滤镜的输出 extent 可能大于输入，
        // 用输入 extent 保证输出尺寸与原图一致。
        guard let outCG = context.createCGImage(output, from: input.extent) else { return nil }
        return UIImage(cgImage: outCG, scale: image.scale, orientation: image.imageOrientation)
    }

    private static func computeCompressed(
        image: UIImage, mode: MiCompressMode, format: MiImageFormat,
        quality: Double, ratio: Double, targetBytes: Int
    ) -> MiCompressResult {
        guard let cg = image.cgImage else {
            return MiCompressResult(data: nil, width: 0, height: 0, quality: 0, exceededTarget: false, note: "")
        }
        let w = cg.width
        let h = cg.height
        switch mode {
        case .quality:
            let data = encode(image: image, format: format, quality: quality)
            return MiCompressResult(data: data, width: w, height: h, quality: Int(quality), exceededTarget: false, note: "")
        case .resize:
            let newW = max(1, Int((Double(w) * ratio / 100.0).rounded()))
            let newH = max(1, Int((Double(h) * ratio / 100.0).rounded()))
            var rendererFormat = UIGraphicsImageRendererFormat()
            rendererFormat.scale = 1
            let scaled = UIGraphicsImageRenderer(
                size: CGSize(width: CGFloat(newW), height: CGFloat(newH)), format: rendererFormat
            ).image { _ in
                image.draw(in: CGRect(x: 0, y: 0, width: CGFloat(newW), height: CGFloat(newH)))
            }
            let data = encode(image: scaled, format: format, quality: 90)
            return MiCompressResult(data: data, width: newW, height: newH, quality: 90, exceededTarget: false, note: "")
        case .target:
            if format == .png {
                let data = image.pngData()
                return MiCompressResult(data: data, width: w, height: h, quality: 100, exceededTarget: false, note: "")
            }
            guard let data100 = image.jpegData(compressionQuality: 1.0) else {
                return MiCompressResult(data: nil, width: w, height: h, quality: 0, exceededTarget: false, note: "")
            }
            if data100.count <= targetBytes {
                return MiCompressResult(data: data100, width: w, height: h, quality: 100, exceededTarget: false, note: "")
            }
            // 二分查找 1~100 内能压进目标的最大 quality。
            var lo = 1
            var hi = 100
            var bestData: Data? = nil
            var bestQ = 1
            while lo <= hi {
                let mid = (lo + hi) / 2
                guard let data = image.jpegData(compressionQuality: Double(mid) / 100.0) else { break }
                if data.count <= targetBytes {
                    bestData = data
                    bestQ = mid
                    lo = mid + 1
                } else {
                    hi = mid - 1
                }
            }
            if let bestData = bestData {
                return MiCompressResult(data: bestData, width: w, height: h, quality: bestQ, exceededTarget: false, note: "")
            }
            let minData = image.jpegData(compressionQuality: 0.01)
            return MiCompressResult(data: minData, width: w, height: h, quality: 1, exceededTarget: true, note: "")
        }
    }

    private static func encode(image: UIImage, format: MiImageFormat, quality: Double) -> Data? {
        switch format {
        case .jpeg:
            return image.jpegData(compressionQuality: quality / 100.0)
        case .png:
            return image.pngData()
        }
    }

    private func exportCompressed() {
        guard let data = compressedData else { return }
        let name = "compress_\(miMillisTimestamp()).\(format.fileExtension)"
        guard let url = miWriteTempFile(data: data, name: name) else {
            alertMessage = "导出失败，无法写入临时文件"
            showAlert = true
            return
        }
        shareItems = [url]
        showShare = true
    }
}


// MARK: - 4. 图片取色

private struct MiPickedColor: Identifiable {
    let id = UUID()
    let hex: String
    let r: Int
    let g: Int
    let b: Int
}

/// 相册选图，图上拖动准星（1~8 倍双指缩放）读取任意一点颜色。
/// 坐标换算照搬暮光：按 fit 算缩放、居中偏移，触摸点换算回原图坐标
/// clamp 后单点采样（无插值、无平均）。
struct ImageColorPickerView: View {
    @State private var image: UIImage? = nil
    @State private var showPicker = false
    @State private var zoom: Double = 1.0
    @State private var baseZoom: Double = 1.0
    @State private var crossPoint: CGPoint? = nil
    @State private var currentHex: String? = nil
    @State private var currentRGB: (r: Int, g: Int, b: Int)? = nil
    @State private var magnifierImage: UIImage? = nil
    @State private var history: [MiPickedColor] = []
    @State private var copiedNote = ""
    @State private var pickerSize: CGSize = .zero

    private var currentColor: Color {
        guard let rgb = currentRGB else { return Color.clear }
        return Color(red: Double(rgb.r) / 255.0, green: Double(rgb.g) / 255.0, blue: Double(rgb.b) / 255.0)
    }

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    if let image = image {
                        pickerArea(image: image)
                        if let hex = currentHex, let rgb = currentRGB {
                            MiCard {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 12) {
                                        if let mag = magnifierImage {
                                            Image(uiImage: mag)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 72, height: 72)
                                                .clipShape(Circle())
                                                .overlay(
                                                    Circle()
                                                        .stroke(magnifierBorderColor(), lineWidth: 2)
                                                )
                                        }
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text(hex)
                                                .font(.system(size: 18, weight: .bold))
                                                .foregroundColor(TEXT)
                                            Text("rgb(\(rgb.r), \(rgb.g), \(rgb.b))")
                                                .font(.system(size: 14))
                                                .foregroundColor(SUBTITLE)
                                        }
                                        Spacer()
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(currentColor)
                                            .frame(width: 44, height: 44)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8)
                                                    .stroke(BORDER, lineWidth: 1)
                                            )
                                    }
                                    Button(action: { copyText(hex) }) {
                                        Text("复制 HEX")
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundColor(CYAN)
                                    }
                                }
                            }
                        }
                        if !history.isEmpty {
                            MiCard {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("最近取色")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(TEXT)
                                    ForEach(history) { item in
                                        Button(action: { copyText(item.hex) }) {
                                            HStack(spacing: 10) {
                                                RoundedRectangle(cornerRadius: 6)
                                                    .fill(Color(
                                                        red: Double(item.r) / 255.0,
                                                        green: Double(item.g) / 255.0,
                                                        blue: Double(item.b) / 255.0
                                                    ))
                                                    .frame(width: 28, height: 28)
                                                Text(item.hex)
                                                    .font(.system(size: 14, weight: .medium))
                                                    .foregroundColor(TEXT)
                                                Text("rgb(\(item.r), \(item.g), \(item.b))")
                                                    .font(.system(size: 13))
                                                    .foregroundColor(SUBTITLE)
                                                Spacer()
                                                Text("复制")
                                                    .font(.system(size: 13))
                                                    .foregroundColor(CYAN)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        if !copiedNote.isEmpty {
                            Text(copiedNote)
                                .font(.system(size: 13))
                                .foregroundColor(CYAN)
                        }
                        Button(action: { showPicker = true }) {
                            Text("换一张图")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(TEXT)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(SURFACE)
                                .cornerRadius(10)
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(BORDER, lineWidth: 1))
                        }
                    } else {
                        VStack(spacing: 12) {
                            Text("图片取色")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(TEXT)
                            Text("选一张图，拖动准星读取任意一点的颜色，双指可放大 1~8 倍。")
                                .font(.system(size: 14))
                                .foregroundColor(SUBTITLE)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.top, 40)
                        MiPrimaryButton(title: "选择图片", disabled: false, action: { showPicker = true })
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
        }
        .navigationTitle("图片取色")
        .sheet(isPresented: $showPicker) {
            MiPhotoPicker { picked in
                showPicker = false
                if let picked = picked {
                    // 取样图先下采样到最长边 2048 并纠正方向，坐标按这张图算。
                    image = miDownsampledImage(picked, maxLongEdge: 2048)
                    zoom = 1.0
                    baseZoom = 1.0
                    history = []
                    copiedNote = ""
                    if pickerSize.width > 0 {
                        crossPoint = CGPoint(x: pickerSize.width / 2, y: pickerSize.height / 2)
                        sample(at: crossPoint, in: pickerSize)
                    } else {
                        crossPoint = nil
                        currentHex = nil
                        currentRGB = nil
                        magnifierImage = nil
                    }
                }
            }
        }
    }

    /// 取色区：图按 fit 居中、再乘缩放；拖动移准星，双指缩放 1~8 倍。
    private func pickerArea(image: UIImage) -> some View {
        GeometryReader { geo in
            let viewSize = geo.size
            let dims = displayDims(image: image, viewSize: viewSize)
            ZStack {
                SURFACE
                Image(uiImage: image)
                    .resizable()
                    .frame(width: dims.width, height: dims.height)
                    .position(x: viewSize.width / 2, y: viewSize.height / 2)
                    .clipped()
                if let point = crossPoint {
                    ZStack {
                        Circle()
                            .stroke(Color.white, lineWidth: 2)
                            .frame(width: 28, height: 28)
                        Circle()
                            .fill(Color.white)
                            .frame(width: 4, height: 4)
                    }
                    .position(point)
                }
            }
            .frame(width: viewSize.width, height: viewSize.height)
            .clipped()
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(BORDER, lineWidth: 1))
            .simultaneousGesture(
                DragGesture()
                    .onChanged { value in
                        let point = value.location
                        crossPoint = point
                        sample(at: point, in: viewSize)
                    }
                    .onEnded { _ in
                        addCurrentToHistory()
                    }
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { value in
                        zoom = min(8.0, max(1.0, baseZoom * value))
                        if let point = crossPoint {
                            sample(at: point, in: viewSize)
                        }
                    }
                    .onEnded { _ in
                        baseZoom = zoom
                    }
            )
            .onAppear {
                pickerSize = viewSize
                if crossPoint == nil {
                    let center = CGPoint(x: viewSize.width / 2, y: viewSize.height / 2)
                    crossPoint = center
                    sample(at: center, in: viewSize)
                }
            }
            .onChange(of: geo.size) { newSize in
                pickerSize = newSize
            }
        }
        .frame(height: 340)
    }

    private func displayDims(image: UIImage, viewSize: CGSize) -> (width: CGFloat, height: CGFloat) {
        guard let cg = image.cgImage else { return (viewSize.width, viewSize.height) }
        let fit = min(viewSize.width / CGFloat(cg.width), viewSize.height / CGFloat(cg.height))
        return (
            CGFloat(cg.width) * fit * CGFloat(zoom),
            CGFloat(cg.height) * fit * CGFloat(zoom)
        )
    }

    /// 触摸点换算回原图坐标：fit 缩放 + 居中偏移 + 当前缩放，clamp 到图内。
    /// 取样图已按 EXIF 纠正方向，所以这里不再另算 orientation。
    private func sample(at point: CGPoint?, in viewSize: CGSize) {
        guard let image = image, let cg = image.cgImage, let point = point else { return }
        let dims = displayDims(image: image, viewSize: viewSize)
        let ox = (viewSize.width - dims.width) / 2
        let oy = (viewSize.height - dims.height) / 2
        var ix = Int(((point.x - ox) / dims.width) * CGFloat(cg.width))
        var iy = Int(((point.y - oy) / dims.height) * CGFloat(cg.height))
        ix = min(max(ix, 0), cg.width - 1)
        iy = min(max(iy, 0), cg.height - 1)
        guard let rgb = miSamplePixel(cgImage: cg, x: ix, y: iy) else { return }
        currentRGB = rgb
        currentHex = miHexString(r: rgb.r, g: rgb.g, b: rgb.b)
        magnifierImage = miCropRegion(cgImage: cg, centerX: ix, centerY: iy, size: 48)
    }

    /// 放大镜描边：所取颜色亮度 >0.5 用黑，否则用白。
    private func magnifierBorderColor() -> Color {
        guard let rgb = currentRGB else { return Color.white }
        let lum = miLuminance(r: Double(rgb.r) / 255.0, g: Double(rgb.g) / 255.0, b: Double(rgb.b) / 255.0)
        return lum > 0.5 ? Color.black : Color.white
    }

    /// 新色插队首、按色值去重、上限 6 个。
    private func addCurrentToHistory() {
        guard let hex = currentHex, let rgb = currentRGB else { return }
        var next = history.filter { $0.hex != hex }
        next.insert(MiPickedColor(hex: hex, r: rgb.r, g: rgb.g, b: rgb.b), at: 0)
        if next.count > 6 {
            next = Array(next.prefix(6))
        }
        history = next
    }

    private func copyText(_ text: String) {
        UIPasteboard.general.string = text
        copiedNote = "已复制 \(text)"
    }
}

// MARK: - 5. 图片主题色

private struct MiThemeSwatch: Identifiable {
    let id = UUID()
    let name: String
    let hex: String
    let r: Int
    let g: Int
    let b: Int
    let share: Double
}

/// 6 档目标（与 AndroidX Palette Target 默认值一致，见文件底部注释）。
private struct MiPaletteTarget {
    let name: String
    let minSat: Double
    let targetSat: Double
    let maxSat: Double
    let minLight: Double
    let targetLight: Double
    let maxLight: Double
}

private let miPaletteTargets: [MiPaletteTarget] = [
    MiPaletteTarget(name: "鲜艳", minSat: 0.35, targetSat: 0.5, maxSat: 1.0, minLight: 0.3, targetLight: 0.5, maxLight: 0.7),
    MiPaletteTarget(name: "亮鲜艳", minSat: 0.35, targetSat: 0.5, maxSat: 1.0, minLight: 0.55, targetLight: 0.74, maxLight: 1.0),
    MiPaletteTarget(name: "暗鲜艳", minSat: 0.35, targetSat: 0.5, maxSat: 1.0, minLight: 0.0, targetLight: 0.26, maxLight: 0.45),
    MiPaletteTarget(name: "柔和", minSat: 0.0, targetSat: 0.3, maxSat: 0.4, minLight: 0.3, targetLight: 0.5, maxLight: 0.7),
    MiPaletteTarget(name: "亮柔和", minSat: 0.0, targetSat: 0.3, maxSat: 0.4, minLight: 0.55, targetLight: 0.74, maxLight: 1.0),
    MiPaletteTarget(name: "暗柔和", minSat: 0.0, targetSat: 0.3, maxSat: 0.4, minLight: 0.0, targetLight: 0.26, maxLight: 0.45),
]

/// 量化后的一个颜色桶（每通道 5 bit，0~31）。
private struct MiQuantColor {
    var r: Int
    var g: Int
    var b: Int
    var count: Int
}

/// 中位切分的一个颜色盒。
private struct MiColorBox {
    var colors: [MiQuantColor]

    var population: Int {
        colors.reduce(0) { $0 + $1.count }
    }

    func channelValue(_ color: MiQuantColor, channel: Int) -> Int {
        switch channel {
        case 0: return color.r
        case 1: return color.g
        default: return color.b
        }
    }

    func range(channel: Int) -> (min: Int, max: Int) {
        var lo = Int.max
        var hi = Int.min
        for c in colors {
            let v = channelValue(c, channel: channel)
            if v < lo { lo = v }
            if v > hi { hi = v }
        }
        return (lo, hi)
    }

    func isSplittable() -> Bool {
        guard colors.count > 1 else { return false }
        for ch in 0..<3 {
            let rg = range(channel: ch)
            if rg.max > rg.min { return true }
        }
        return false
    }

    /// 盒内加权平均色：5 bit 值先扩回 8 bit（取 bin 中点 q*8+4）再按人口加权。
    func averageColor() -> (r: Int, g: Int, b: Int) {
        var rSum = 0
        var gSum = 0
        var bSum = 0
        var total = 0
        for c in colors {
            rSum += (c.r * 8 + 4) * c.count
            gSum += (c.g * 8 + 4) * c.count
            bSum += (c.b * 8 + 4) * c.count
            total += c.count
        }
        guard total > 0 else { return (0, 0, 0) }
        return (rSum / total, gSum / total, bSum / total)
    }
}

/// 选一张图，提取 6 档主题色 + 1 个主色调。
struct ImageThemeColorView: View {
    @State private var image: UIImage? = nil
    @State private var showPicker = false
    @State private var swatches: [MiThemeSwatch] = []
    @State private var extracting = false
    @State private var selected: MiThemeSwatch? = nil
    @State private var alertMessage: String? = nil
    @State private var showAlert = false

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    if let image = image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 240)
                            .cornerRadius(12)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(BORDER, lineWidth: 1))
                        Button(action: { showPicker = true }) {
                            Text("换一张图")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(TEXT)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(SURFACE)
                                .cornerRadius(10)
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(BORDER, lineWidth: 1))
                        }
                        if extracting {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .tint(CYAN)
                                Text("提取主题色…")
                                    .font(.system(size: 14))
                                    .foregroundColor(SUBTITLE)
                            }
                            .padding(.top, 8)
                        } else if !swatches.isEmpty {
                            MiCard {
                                VStack(alignment: .leading, spacing: 4) {
                                    ForEach(swatches) { swatch in
                                        Button(action: { selected = swatch }) {
                                            HStack(spacing: 12) {
                                                RoundedRectangle(cornerRadius: 8)
                                                    .fill(Color(
                                                        red: Double(swatch.r) / 255.0,
                                                        green: Double(swatch.g) / 255.0,
                                                        blue: Double(swatch.b) / 255.0
                                                    ))
                                                    .frame(width: 36, height: 36)
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 8)
                                                            .stroke(BORDER, lineWidth: 1)
                                                    )
                                                Text(swatch.name)
                                                    .font(.system(size: 15, weight: .medium))
                                                    .foregroundColor(TEXT)
                                                Spacer()
                                                Text(String(format: "%.1f%%", swatch.share * 100))
                                                    .font(.system(size: 14))
                                                    .foregroundColor(SUBTITLE)
                                            }
                                            .padding(.vertical, 8)
                                        }
                                        if swatches.count > 1 {
                                            Divider().background(BORDER)
                                        }
                                    }
                                }
                            }
                            if let selected = selected {
                                MiCard {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(selected.name)
                                            .font(.system(size: 16, weight: .bold))
                                            .foregroundColor(TEXT)
                                        HStack(spacing: 12) {
                                            RoundedRectangle(cornerRadius: 10)
                                                .fill(Color(
                                                    red: Double(selected.r) / 255.0,
                                                    green: Double(selected.g) / 255.0,
                                                    blue: Double(selected.b) / 255.0
                                                ))
                                                .frame(width: 56, height: 56)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 10)
                                                        .stroke(BORDER, lineWidth: 1)
                                                )
                                            VStack(alignment: .leading, spacing: 4) {
                                                detailRow("色值", selected.hex)
                                                detailRow("RGB", "rgb(\(selected.r), \(selected.g), \(selected.b))")
                                                detailRow("占比", String(format: "%.1f%%", selected.share * 100))
                                            }
                                        }
                                        Button(action: {
                                            UIPasteboard.general.string = selected.hex
                                        }) {
                                            Text("复制色值 \(selected.hex)")
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundColor(CYAN)
                                        }
                                    }
                                }
                            }
                        }
                    } else {
                        VStack(spacing: 12) {
                            Text("图片主题色")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(TEXT)
                            Text("选一张图，提取 6 档主题色和主色调，点一行看详情。")
                                .font(.system(size: 14))
                                .foregroundColor(SUBTITLE)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.top, 40)
                        MiPrimaryButton(title: "选择图片", disabled: false, action: { showPicker = true })
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
        }
        .navigationTitle("图片主题色")
        .sheet(isPresented: $showPicker) {
            MiPhotoPicker { picked in
                showPicker = false
                if let picked = picked {
                    image = picked
                    selected = nil
                    extractColors()
                }
            }
        }
        .alert("提示", isPresented: $showAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 14))
                .foregroundColor(SUBTITLE)
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(TEXT)
        }
    }

    private func extractColors() {
        guard let source = image else { return }
        extracting = true
        swatches = []
        DispatchQueue.global(qos: .userInitiated).async {
            let result = miExtractThemeColors(from: source)
            DispatchQueue.main.async {
                extracting = false
                swatches = result
                if result.isEmpty {
                    alertMessage = "未能提取到主题色"
                    showAlert = true
                }
            }
        }
    }
}

/// 暮光内嵌 Palette 翻版的移植（约 300 行算法部分在本函数及 helpers 里）：
/// 最长边压到 1024px、按 EXIF 纠向 → 缩放到总面积 ≤12544（112×112）→
/// 每通道 5 bit 量化（32768 个桶）→ 中位切分聚类最多 16 色 → 过滤不合格
/// 颜色 → 6 档目标评分 → 主色调 = 人口最大色块（与 6 档重复则不重复追加）。
private func miExtractThemeColors(from image: UIImage) -> [MiThemeSwatch] {
    let decoded = miDownsampledImage(image, maxLongEdge: 1024)
    guard let cg = decoded.cgImage else { return [] }
    let w = cg.width
    let h = cg.height
    // 缩放到总面积 ≤12544。
    let areaScale = sqrt(12544.0 / Double(w * h))
    let sw = max(1, Int((Double(w) * areaScale).rounded()))
    let sh = max(1, Int((Double(h) * areaScale).rounded()))
    guard let ctx = CGContext(
        data: nil, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: sw * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return [] }
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: CGFloat(sw), height: CGFloat(sh)))
    guard let data = ctx.data else { return [] }
    let pixelCount = sw * sh
    let bytes = data.bindMemory(to: UInt8.self, capacity: pixelCount * 4)
    // 每通道 5 bit 量化，桶 key = (r5<<10)|(g5<<5)|b5。
    var buckets: [Int: Int] = [:]
    var totalCounted = 0
    for i in 0..<pixelCount {
        let base = i * 4
        let a = bytes[base + 3]
        // 半透明像素跳过（Palette 惯例：只统计不透明像素）。
        if a < 255 { continue }
        let r5 = Int(bytes[base]) >> 3
        let g5 = Int(bytes[base + 1]) >> 3
        let b5 = Int(bytes[base + 2]) >> 3
        let key = (r5 << 10) | (g5 << 5) | b5
        buckets[key, default: 0] += 1
        totalCounted += 1
    }
    guard totalCounted > 0, !buckets.isEmpty else { return [] }
    var quantColors: [MiQuantColor] = []
    for (key, count) in buckets {
        quantColors.append(MiQuantColor(
            r: (key >> 10) & 0x1F,
            g: (key >> 5) & 0x1F,
            b: key & 0x1F,
            count: count
        ))
    }
    // 中位切分聚类，最多 16 色。
    var boxes: [MiColorBox] = [MiColorBox(colors: quantColors)]
    while boxes.count < 16 {
        var bestIndex: Int? = nil
        var bestPop = 0
        for (i, box) in boxes.enumerated() {
            if box.isSplittable() && box.population > bestPop {
                bestPop = box.population
                bestIndex = i
            }
        }
        guard let idx = bestIndex else { break }
        guard let split = miSplitBox(boxes[idx]) else { break }
        boxes.remove(at: idx)
        boxes.append(split.0)
        boxes.append(split.1)
    }
    // 每盒一个平均色；过滤不合格颜色（Palette 默认过滤：明度 ≤0.05 的黑
    // 或 ≥0.95 的白不要，见文件底部注释）。
    struct MiCandidate {
        var r: Int
        var g: Int
        var b: Int
        var population: Int
        var hsl: (h: Double, s: Double, l: Double)
    }
    var candidates: [MiCandidate] = []
    var maxPopulation = 0
    for box in boxes {
        let avg = box.averageColor()
        let hsl = miRGBToHSL(r: Double(avg.r) / 255.0, g: Double(avg.g) / 255.0, b: Double(avg.b) / 255.0)
        if hsl.l <= 0.05 || hsl.l >= 0.95 { continue }
        candidates.append(MiCandidate(r: avg.r, g: avg.g, b: avg.b, population: box.population, hsl: hsl))
        if box.population > maxPopulation { maxPopulation = box.population }
    }
    guard !candidates.isEmpty else { return [] }
    // 主色调 = 人口最大的色块。
    guard let dominant = candidates.max(by: { $0.population < $1.population }) else { return [] }
    var result: [MiThemeSwatch] = []
    var usedKeys: Set<String> = []
    for target in miPaletteTargets {
        var best: MiCandidate? = nil
        var bestScore = 0.0
        for cand in candidates {
            let score = miTargetScore(target: target, hsl: cand.hsl, population: cand.population, maxPopulation: maxPopulation)
            if score > bestScore {
                bestScore = score
                best = cand
            }
        }
        guard let chosen = best, bestScore > 0 else { continue }
        let key = "\(chosen.r)-\(chosen.g)-\(chosen.b)"
        if usedKeys.contains(key) { continue }
        usedKeys.insert(key)
        result.append(MiThemeSwatch(
            name: target.name,
            hex: miHexString(r: chosen.r, g: chosen.g, b: chosen.b),
            r: chosen.r, g: chosen.g, b: chosen.b,
            share: Double(chosen.population) / Double(totalCounted)
        ))
    }
    let dominantKey = "\(dominant.r)-\(dominant.g)-\(dominant.b)"
    if !usedKeys.contains(dominantKey) {
        result.insert(MiThemeSwatch(
            name: "主色调",
            hex: miHexString(r: dominant.r, g: dominant.g, b: dominant.b),
            r: dominant.r, g: dominant.g, b: dominant.b,
            share: Double(dominant.population) / Double(totalCounted)
        ), at: 0)
    }
    return result
}

/// 中位切分：取跨度最大的通道排序，在人口中位处切成两盒。
private func miSplitBox(_ box: MiColorBox) -> (MiColorBox, MiColorBox)? {
    var bestChannel = 0
    var bestRange = -1
    for ch in 0..<3 {
        let rg = box.range(channel: ch)
        let span = rg.max - rg.min
        if span > bestRange {
            bestRange = span
            bestChannel = ch
        }
    }
    guard bestRange > 0, box.colors.count > 1 else { return nil }
    let sorted = box.colors.sorted { box.channelValue($0, channel: bestChannel) < box.channelValue($1, channel: bestChannel) }
    let total = box.population
    var acc = 0
    var splitIndex = 0
    for (i, c) in sorted.enumerated() {
        acc += c.count
        if acc >= total / 2 {
            splitIndex = i
            break
        }
    }
    // 保证两边都非空。
    if splitIndex >= sorted.count - 1 {
        splitIndex = sorted.count - 2
    }
    let first = Array(sorted[0...splitIndex])
    let second = Array(sorted[(splitIndex + 1)...])
    return (MiColorBox(colors: first), MiColorBox(colors: second))
}

/// 目标评分：权重 {0.24, 0.52, 0.24}（饱和贴合度 / 明度贴合度 / 人口占比）。
/// 饱和/明度分量只在落在目标区间内才计分，计分用 invertDiff = 1 - |值 - 目标|。
private func miTargetScore(target: MiPaletteTarget, hsl: (h: Double, s: Double, l: Double), population: Int, maxPopulation: Int) -> Double {
    var satScore = 0.0
    if hsl.s >= target.minSat && hsl.s <= target.maxSat {
        satScore = 1.0 - abs(hsl.s - target.targetSat)
    }
    var lightScore = 0.0
    if hsl.l >= target.minLight && hsl.l <= target.maxLight {
        lightScore = 1.0 - abs(hsl.l - target.targetLight)
    }
    let popScore = maxPopulation > 0 ? Double(population) / Double(maxPopulation) : 0
    return satScore * 0.24 + lightScore * 0.52 + popScore * 0.24
}

// MARK: - 6. 调色板

/// HSL 色轮取色。顶部当前色预览卡（点“点击精细调节”弹出完整调节页：
/// 色轮 + 明度滑条 + 透明度滑条），下方显示色相°/饱和%/明度%/透明%，
/// 颜色值区 HEX / ARGB / RGB 三行，点按复制。
/// 初值：色相 200°、饱和 0.75、明度 0.55、透明 1.0。
/// 内部存 HSL，色轮走 HSV（拖动得 HSV 后按暮光 q3.d 换算回 HSL）。
struct ColorPickerToolView: View {
    @State private var hue: Double = 200
    @State private var saturation: Double = 0.75
    @State private var lightness: Double = 0.55
    @State private var alpha: Double = 1.0
    @State private var showFineTune = false
    @State private var copiedNote = ""

    private var rgb: (r: Int, g: Int, b: Int) {
        let c = miHSLToRGB(h: hue, s: saturation, l: lightness)
        return (
            Int((c.r * 255).rounded()),
            Int((c.g * 255).rounded()),
            Int((c.b * 255).rounded())
        )
    }

    private var currentColor: Color {
        Color(
            red: Double(rgb.r) / 255.0,
            green: Double(rgb.g) / 255.0,
            blue: Double(rgb.b) / 255.0,
            opacity: alpha
        )
    }

    private var hexText: String {
        miHexString(r: rgb.r, g: rgb.g, b: rgb.b)
    }

    private var argbText: String {
        let a = Int((alpha * 255).rounded())
        return String(format: "#%02X%02X%02X%02X", a, rgb.r, rgb.g, rgb.b)
    }

    private var rgbText: String {
        "rgb(\(rgb.r), \(rgb.g), \(rgb.b))"
    }

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    // 当前色预览卡。
                    VStack(alignment: .leading, spacing: 10) {
                        RoundedRectangle(cornerRadius: 14)
                            .fill(currentColor)
                            .frame(height: 120)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(BORDER, lineWidth: 1)
                            )
                        Button(action: { showFineTune = true }) {
                            Text("点击精细调节")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(CYAN)
                        }
                    }
                    .padding(14)
                    .background(CARD_BG)
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(BORDER, lineWidth: 1))
                    // 色轮。
                    MiHSWheelView(hue: $hue, saturation: $saturation, lightness: $lightness)
                        .frame(height: 280)
                    // 数值区。
                    MiCard {
                        VStack(alignment: .leading, spacing: 8) {
                            valueRow("色相", "\(Int(hue))°")
                            valueRow("饱和度", "\(Int((saturation * 100).rounded()))%")
                            valueRow("明度", "\(Int((lightness * 100).rounded()))%")
                            valueRow("透明度", "\(Int((alpha * 100).rounded()))%")
                        }
                    }
                    // 颜色值区：点按复制。
                    MiCard {
                        VStack(alignment: .leading, spacing: 8) {
                            copyRow("HEX", hexText)
                            copyRow("ARGB", argbText)
                            copyRow("RGB", rgbText)
                            if !copiedNote.isEmpty {
                                Text(copiedNote)
                                    .font(.system(size: 13))
                                    .foregroundColor(CYAN)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
        }
        .navigationTitle("调色板")
        .sheet(isPresented: $showFineTune) {
            ZStack {
                BG.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 16) {
                        RoundedRectangle(cornerRadius: 14)
                            .fill(currentColor)
                            .frame(height: 100)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(BORDER, lineWidth: 1)
                            )
                        MiHSWheelView(hue: $hue, saturation: $saturation, lightness: $lightness)
                            .frame(height: 280)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("明度：\(Int((lightness * 100).rounded()))%")
                                .font(.system(size: 14))
                                .foregroundColor(TEXT)
                            Slider(value: $lightness, in: 0...1)
                                .tint(CYAN)
                            Text("透明度：\(Int((alpha * 100).rounded()))%")
                                .font(.system(size: 14))
                                .foregroundColor(TEXT)
                            Slider(value: $alpha, in: 0...1)
                                .tint(CYAN)
                        }
                        .padding(14)
                        .background(CARD_BG)
                        .cornerRadius(12)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(BORDER, lineWidth: 1))
                        MiPrimaryButton(title: "完成", disabled: false, action: { showFineTune = false })
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
                }
            }
        }
    }

    private func valueRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 14))
                .foregroundColor(SUBTITLE)
            Spacer()
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(TEXT)
        }
    }

    private func copyRow(_ label: String, _ value: String) -> some View {
        Button(action: {
            UIPasteboard.general.string = value
            copiedNote = "已复制 \(value)"
        }) {
            HStack {
                Text(label)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(SUBTITLE)
                    .frame(width: 52, alignment: .leading)
                Text(value)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(TEXT)
                Spacer()
                Text("复制")
                    .font(.system(size: 13))
                    .foregroundColor(CYAN)
            }
        }
    }
}

/// HSL 色轮：Canvas 自绘，conic 渐变画色相环、radial 渐变叠饱和度
///（圆心白 → 边缘透明）；拖动按 HSV 取色相 + 饱和度，再换算回 HSL。
private struct MiHSWheelView: View {
    @Binding var hue: Double
    @Binding var saturation: Double
    @Binding var lightness: Double

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let radius = size / 2
            let hsv = miHSLToHSV(h: hue, s: saturation, l: lightness)
            let angle = hue * Double.pi / 180.0
            let marker = CGPoint(
                x: center.x + cos(angle) * radius * hsv.s,
                y: center.y + sin(angle) * radius * hsv.s
            )
            ZStack {
                Canvas { context, canvasSize in
                    let c = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
                    let r = min(canvasSize.width, canvasSize.height) / 2
                    let circle = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
                    var hueColors: [Color] = []
                    for i in 0...6 {
                        hueColors.append(Color(hue: Double(i) / 6.0, saturation: 1, brightness: 1))
                    }
                    context.fill(
                        circle,
                        with: .conicGradient(Gradient(colors: hueColors), center: c, angle: .degrees(0))
                    )
                    context.fill(
                        circle,
                        with: .radialGradient(
                            Gradient(colors: [Color.white, Color.white.opacity(0)]),
                            center: c, startRadius: 0, endRadius: r
                        )
                    )
                }
                .frame(width: size, height: size)
                Circle()
                    .fill(Color.white)
                    .frame(width: 16, height: 16)
                    .overlay(Circle().stroke(Color.black.opacity(0.4), lineWidth: 1))
                    .position(marker)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let dx = value.location.x - center.x
                        let dy = value.location.y - center.y
                        let dist = sqrt(dx * dx + dy * dy)
                        var newHue = atan2(dy, dx) * 180.0 / Double.pi
                        if newHue < 0 { newHue += 360 }
                        let newSatHSV = min(1.0, dist / radius)
                        // 色轮按 HSV 工作（V=1），再换算回内部存的 HSL。
                        let hsl = miHSVToHSL(h: newHue, s: newSatHSV, v: 1.0)
                        hue = hsl.h
                        saturation = hsl.s
                        lightness = hsl.l
                    }
            )
        }
    }
}

// MARK: - 图片主题色算法取值说明（2026-11-24，调研报告 + Palette 惯例）
//
// 调研报告已写清的参数（已完整实现）：
// - 解码：最长边压到 1024px、按 EXIF 纠向（miDownsampledImage 画图时纠正）。
// - 缩放到总面积 ≤12544（112×112）；每通道 5 bit 量化（32768 个桶）。
// - 中位切分聚类最多 16 色；6 档目标区间（鲜艳 0.35~1.0 / 0.3/0.5/0.7；
//   亮鲜艳明度 0.55~0.74；暗鲜艳明度 0~0.26/0.45；柔和饱和 0~0.3/0.4、
//   明度 0.3/0.5/0.7；亮柔和；暗柔和）；评分权重 {0.24, 0.52, 0.24}。
// - 主色调 = 人口最大的色块（与 6 档重复则不重复追加）。
// 报告没写清、按 AndroidX Palette 惯例补齐的参数：
// - 6 档的目标值（target）：鲜艳/亮鲜艳/暗鲜艳饱和目标 0.5，柔和三档 0.3；
//   明度目标：鲜艳/柔和 0.5，亮档 0.74，暗档 0.26（与 Palette Target 默认一致）。
// - 过滤：明度 ≤0.05 的近黑、≥0.95 的近白不要（Palette 默认过滤阈值）。
// - 评分分量：饱和/明度只在落在目标区间内才计分，计分用
//   invertDiff = 1 - |值 - 目标值|；人口分量 = 人口 / 最大人口。
// - 半透明像素（alpha < 255）不参与统计；5 bit 值扩回 8 bit 取 bin 中点
//   q*8+4 再按人口加权平均；切分取人口最大的可切盒、在人口中位处切。
