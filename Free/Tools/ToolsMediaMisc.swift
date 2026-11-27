// ToolsMediaMisc.swift —— 工具分区：媒体其他 3 个工具。
// 必应壁纸 / 多媒体工具（合成·拆分·提取帧）/ 图片水印。
// 2026-11-24，照暮光工具箱 4.1.0 调研（tools-research-2026-11-24-media-misc.md）。
// 3 个 View 的名字供 ToolsHub 按名引用，必须一字不差：
// BingWallpaperView、MediaToolsView、WatermarkView。
// 注意：
// - 必应壁纸走第三方代理 https://uapi.woobx.cn/app/bing-wallpaper（非必应官方，
//   2026-11-24 VM 实测通：HTTP 200，data.list 20 条，含 url/title/copyright；
//   随时可能挂，失败显示“加载失败，点我重试”）。
// - iOS 没有公开设壁纸 API，不做“设为壁纸”，页面小字写明保存后手动设置。
// - 保存到相册用 PHPhotoLibrary，权限键 NSPhotoLibraryAddUsageDescription
//   由协调人统一加进 Info.plist（本文件不改其他文件）。
// - PDF 只读本地导入，不联网下载；书架存在沙盒 Documents/pdfs/ + index.json。
// - 多媒体工具导出走 UIActivityViewController 分享/保存，不写 Download 目录。
import Foundation
import SwiftUI
import Photos
import PhotosUI
import AVFoundation
import PDFKit
import UniformTypeIdentifiers

// MARK: - 共享小件（本文件内 private，不与工程其他文件重名）

/// 分享单用 Identifiable 包装（.sheet(item:) 用）。
private struct MMShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

/// UIActivityViewController 的 SwiftUI 包装。
private struct MMShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// PHPicker 选一张图片（UIImage 回调到主线程；关闭由调用方把
/// showPicker 置 false，delegate 里不自行 dismiss，避免与 sheet 状态打架）。
private struct MMPhotoPicker: UIViewControllerRepresentable {
    let onPick: (UIImage) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onPick: (UIImage) -> Void

        init(onPick: @escaping (UIImage) -> Void) {
            self.onPick = onPick
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard let provider = results.first?.itemProvider else { return }
            if provider.canLoadObject(ofClass: UIImage.self) {
                provider.loadObject(ofClass: UIImage.self) { object, _ in
                    if let image = object as? UIImage {
                        DispatchQueue.main.async {
                            self.onPick(image)
                        }
                    }
                }
            }
        }
    }
}

/// UIDocumentPickerViewController 的 SwiftUI 包装（asCopy: true，拿到的
/// 是临时拷贝；delegate 里调 onPick，调用方在 onPick 里把 showPicker 置 false）。
private struct MMDocumentPicker: UIViewControllerRepresentable {
    let contentTypes: [UTType]
    let onPick: (URL) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let vc = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: true)
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void

        init(onPick: @escaping (URL) -> Void) {
            self.onPick = onPick
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first {
                onPick(url)
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {}
    }
}

/// 保存一张图到相册；回调回主线程（ok + 失败原因）。
private func mmSaveImageToPhotos(_ image: UIImage, completion: @escaping (Bool, String?) -> Void) {
    PHPhotoLibrary.shared().performChanges({
        _ = PHAssetChangeRequest.creationRequestForAsset(from: image)
    }) { success, error in
        DispatchQueue.main.async {
            completion(success, error?.localizedDescription)
        }
    }
}

/// 把图片写进临时目录，返回文件 URL（供 UIActivityViewController 分享）。
private func mmWriteTempImage(_ image: UIImage, name: String) -> URL? {
    guard let data = image.pngData() else { return nil }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
    do {
        try data.write(to: url, options: .atomic)
        return url
    } catch {
        return nil
    }
}

// MARK: - 1. 必应壁纸

/// 必应每日壁纸一条：标题 + 版权 + 图地址（https://s.cn.bing.net + 相对 url）。
private struct MMBingItem: Identifiable {
    let id = UUID()
    let title: String
    let copyright: String
    let imageURL: URL?
}

struct BingWallpaperView: View {
    @State private var items: [MMBingItem] = []
    @State private var loading = false
    @State private var loadingMore = false
    @State private var failed = false
    @State private var didLoad = false
    @State private var currentPage = 1
    @State private var totalPages = 1
    @State private var hasMore = false
    @State private var viewerIndex = 0
    @State private var showViewer = false
    @State private var saveMessage = ""

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            if loading && items.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                    .tint(CYAN)
                    Text("加载中…")
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
                }
            } else if failed && items.isEmpty {
                Button(action: { fetch(page: 1, append: false) }) {
                    Text("加载失败，点我重试")
                    .font(.system(size: 15))
                    .foregroundColor(SUBTITLE)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 16) {
                        ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                            Button(action: {
                                viewerIndex = index
                                showViewer = true
                            }) {
                                VStack(alignment: .leading, spacing: 8) {
                                    ZStack {
                                        AsyncImage(url: item.imageURL) { image in
                                            image.resizable().scaledToFill()
                                        } placeholder: {
                                            SURFACE
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                                    .cornerRadius(12)
                                    .clipped()
                                    Text(item.title.isEmpty ? "必应壁纸" : item.title)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(TEXT)
                                    .lineLimit(1)
                                    if !item.copyright.isEmpty {
                                        Text(item.copyright)
                                        .font(.system(size: 12))
                                        .foregroundColor(SUBTITLE)
                                        .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(CARD_BG)
                                .cornerRadius(12)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                    .stroke(BORDER, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                if index == items.count - 1 {
                                    loadMore()
                                }
                            }
                        }
                        if loadingMore {
                            ProgressView()
                            .tint(CYAN)
                            .padding(.vertical, 12)
                        }
                        // 小字：iOS 不支持一键设壁纸 + 接口来源说明。
                        Text("iOS 不支持一键设壁纸，保存后请到相册或设置里手动设置。图片来源：必应每日壁纸（第三方代理接口，随时可能失效）。")
                        .font(.system(size: 12))
                        .foregroundColor(SUBTITLE)
                        .lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 16)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 16)
                }
            }
        }
        .navigationTitle("必应壁纸")
        .onAppear {
            if !didLoad {
                didLoad = true
                fetch(page: 1, append: false)
            }
        }
        .fullScreenCover(isPresented: $showViewer) {
            bingViewer
        }
    }

    /// 全屏图片查看器：可左右翻页（PageTabViewStyle），底部保存到相册。
    private var bingViewer: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button(action: { showViewer = false }) {
                        Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.white.opacity(0.2))
                        .clipShape(Circle())
                    }
                    .padding(.trailing, 16)
                    .padding(.top, 8)
                }
                TabView(selection: $viewerIndex) {
                    ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                        VStack(spacing: 12) {
                            AsyncImage(url: item.imageURL) { image in
                                image.resizable().scaledToFit()
                            } placeholder: {
                                ProgressView()
                                .tint(.white)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            Text(item.title.isEmpty ? "必应壁纸" : item.title)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                            if !item.copyright.isEmpty {
                                Text(item.copyright)
                                .font(.system(size: 12))
                                .foregroundColor(.gray)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                            }
                        }
                        .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .automatic))
                if !saveMessage.isEmpty {
                    Text(saveMessage)
                    .font(.system(size: 13))
                    .foregroundColor(.white.opacity(0.8))
                    .padding(.bottom, 8)
                }
                Button(action: {
                    if viewerIndex < items.count {
                        saveImage(at: items[viewerIndex].imageURL)
                    }
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.down")
                        Text("保存到相册")
                        .font(.system(size: 16, weight: .semibold))
                    }
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.white)
                    .cornerRadius(12)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
    }

    /// 加载下一页（已到最后一页或正在加载时不重复请求）。
    private func loadMore() {
        guard hasMore, !loading, !loadingMore else { return }
        fetch(page: currentPage + 1, append: true)
    }

    /// GET https://uapi.woobx.cn/app/bing-wallpaper?page=<页码>&size=20；
    /// 解析 data.list[]（url/title/copyright），图地址 = s.cn.bing.net + url。
    private func fetch(page: Int, append: Bool) {
        guard let url = URL(string: "https://uapi.woobx.cn/app/bing-wallpaper?page=\(page)&size=20") else { return }
        if append {
            loadingMore = true
        } else {
            loading = true
            failed = false
        }
        toolFetch(url: url) { data, code in
            loading = false
            loadingMore = false
            guard let data = data, code == 200,
            let obj = toolJsonObject(data) as? [String: Any],
            let dataObj = obj["data"] as? [String: Any],
            let list = dataObj["list"] as? [[String: Any]] else {
                if !append { failed = true }
                return
            }
            let current = toolInt(dataObj, "current", fallback: page)
            let pages = toolInt(dataObj, "pages", fallback: page)
            var parsed: [MMBingItem] = []
            for item in list {
                let urlString = toolString(item, "url")
                if urlString.isEmpty { continue }
                let fullURL = URL(string: "https://s.cn.bing.net" + urlString)
                parsed.append(MMBingItem(
                    title: toolString(item, "title"),
                    copyright: toolString(item, "copyright"),
                    imageURL: fullURL
                ))
            }
            if parsed.isEmpty {
                if !append { failed = true }
                return
            }
            failed = false
            currentPage = current
            totalPages = pages
            hasMore = current < pages
            if append {
                items.append(contentsOf: parsed)
            } else {
                items = parsed
            }
        }
    }

    /// 下载原图并保存到相册。
    private func saveImage(at url: URL?) {
        guard let url = url else {
            saveMessage = "保存失败：图片地址无效"
            return
        }
        saveMessage = "保存中…"
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data = data, let image = UIImage(data: data) else {
                DispatchQueue.main.async {
                    saveMessage = "保存失败：图片下载失败"
                }
                return
            }
            mmSaveImageToPhotos(image) { ok, err in
                saveMessage = ok ? "已保存到相册" : "保存失败：\(err ?? "未知错误")"
            }
        }.resume()
    }
}

// MARK: - 2. 多媒体工具（合成 / 拆分 / 提取帧）

/// 多媒体工具：本地音视频处理，全部 AVFoundation，后台线程处理，
/// 导出走 UIActivityViewController 分享/保存（不写 Download 目录）。
/// - 合成：视频轨 + 音频轨 → AVMutableComposition → MP4，
///   优先 Passthrough（近似不重编码），失败回退重编码；
/// - 拆分：同一套 Composition 按 CMTimeRange 裁剪，保留方向；
/// - 提取帧：AVAssetImageGenerator.copyCGImage(at:actualTime:)。
struct MediaToolsView: View {
    @State private var mode = 0
    @State private var videoURL: URL? = nil
    @State private var videoName = ""
    @State private var audioURL: URL? = nil
    @State private var audioName = ""
    @State private var videoDuration: Double = 0
    @State private var startSeconds: Double = 0
    @State private var endSeconds: Double = 0
    @State private var frameSeconds: Double = 0
    @State private var frameImage: UIImage? = nil
    @State private var processing = false
    @State private var statusMessage = ""
    @State private var showVideoPicker = false
    @State private var showAudioPicker = false
    @State private var shareItem: MMShareItem? = nil

    private var modeTitles = ["合成", "拆分", "提取帧"]

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("", selection: $mode) {
                        ForEach(0..<modeTitles.count, id: \.self) { index in
                            Text(modeTitles[index]).tag(index)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.top, 4)

                    if mode == 0 {
                        mergeSection
                    } else if mode == 1 {
                        trimSection
                    } else {
                        frameSection
                    }

                    if processing {
                        HStack(spacing: 10) {
                            ProgressView()
                            .tint(CYAN)
                            Text("处理中…")
                            .font(.system(size: 14))
                            .foregroundColor(SUBTITLE)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if !statusMessage.isEmpty {
                        Text(statusMessage)
                        .font(.system(size: 14))
                        .foregroundColor(SUBTITLE)
                        .lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Text("只处理本机文件，不上传。合成优先不重编码导出（Passthrough），轨道编码不兼容时自动回退重编码。")
                    .font(.system(size: 12))
                    .foregroundColor(SUBTITLE)
                    .lineSpacing(4)
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
        }
        .navigationTitle("多媒体工具")
        .sheet(isPresented: $showVideoPicker) {
            MMDocumentPicker(contentTypes: [UTType.video, UTType.movie]) { url in
                showVideoPicker = false
                pickVideo(url: url)
            }
        }
        .sheet(isPresented: $showAudioPicker) {
            MMDocumentPicker(contentTypes: [UTType.audio]) { url in
                showAudioPicker = false
                pickAudio(url: url)
            }
        }
        .sheet(item: $shareItem) { item in
            MMShareSheet(activityItems: [item.url])
        }
    }

    // MARK: 合成

    private var mergeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("把一个视频的画面和另一个音频的声音合成为一个 MP4。")
            .font(.system(size: 14))
            .foregroundColor(SUBTITLE)
            .lineSpacing(4)
            fileRow(label: "视频", fileName: videoName, buttonTitle: "选择视频") {
                showVideoPicker = true
            }
            fileRow(label: "音频", fileName: audioName, buttonTitle: "选择音频") {
                showAudioPicker = true
            }
            actionButton(title: processing ? "合成中…" : "开始合成", enabled: videoURL != nil && audioURL != nil && !processing) {
                merge()
            }
        }
    }

    // MARK: 拆分

    private var trimSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("按起止时间截取视频片段，保留原方向。")
            .font(.system(size: 14))
            .foregroundColor(SUBTITLE)
            .lineSpacing(4)
            fileRow(label: "视频", fileName: videoName, buttonTitle: "选择视频") {
                showVideoPicker = true
            }
            if videoURL != nil && videoDuration > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("起始：\(String(format: "%.1f", startSeconds)) 秒")
                    .font(.system(size: 14))
                    .foregroundColor(TEXT)
                    Slider(value: $startSeconds, in: 0...videoDuration, step: 0.1)
                    .tint(CYAN)
                    .onChange(of: startSeconds) { newValue in
                        if newValue > endSeconds {
                            endSeconds = newValue
                        }
                    }
                    Text("结束：\(String(format: "%.1f", endSeconds)) 秒（总长 \(String(format: "%.1f", videoDuration)) 秒）")
                    .font(.system(size: 14))
                    .foregroundColor(TEXT)
                    Slider(value: $endSeconds, in: 0...videoDuration, step: 0.1)
                    .tint(CYAN)
                    .onChange(of: endSeconds) { newValue in
                        if newValue < startSeconds {
                            startSeconds = newValue
                        }
                    }
                }
            }
            actionButton(title: processing ? "截取中…" : "截取片段", enabled: videoURL != nil && videoDuration > 0 && endSeconds > startSeconds && !processing) {
                trim()
            }
        }
    }

    // MARK: 提取帧

    private var frameSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("从视频指定时间点抽一帧图，导出 PNG。")
            .font(.system(size: 14))
            .foregroundColor(SUBTITLE)
            .lineSpacing(4)
            fileRow(label: "视频", fileName: videoName, buttonTitle: "选择视频") {
                showVideoPicker = true
            }
            if videoURL != nil && videoDuration > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("时间点：\(String(format: "%.1f", frameSeconds)) 秒（总长 \(String(format: "%.1f", videoDuration)) 秒）")
                    .font(.system(size: 14))
                    .foregroundColor(TEXT)
                    Slider(value: $frameSeconds, in: 0...videoDuration, step: 0.1)
                    .tint(CYAN)
                }
            }
            if let frameImage = frameImage {
                Image(uiImage: frameImage)
                .resizable()
                .scaledToFit()
                .cornerRadius(12)
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                    .stroke(BORDER, lineWidth: 1)
                )
            }
            actionButton(title: processing ? "提取中…" : "提取一帧", enabled: videoURL != nil && videoDuration > 0 && !processing) {
                extractFrame()
            }
        }
    }

    // MARK: 通用小件

    /// 文件选择行：标签 + 已选文件名 + 选择按钮。
    private func fileRow(label: String, fileName: String, buttonTitle: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Text(label)
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(TEXT)
            .frame(width: 40, alignment: .leading)
            Text(fileName.isEmpty ? "未选择" : fileName)
            .font(.system(size: 14))
            .foregroundColor(fileName.isEmpty ? SUBTITLE : TEXT)
            .lineLimit(1)
            Spacer()
            Button(action: action) {
                Text(buttonTitle)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(BG)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(CYAN)
                .cornerRadius(10)
            }
        }
        .padding(12)
        .background(CARD_BG)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
            .stroke(BORDER, lineWidth: 1)
        )
    }

    /// 主操作按钮（CYAN 底 + 深字，与工具分区其他页一致）。
    private func actionButton(title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(BG)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(enabled ? CYAN : DOT_OFF)
            .cornerRadius(12)
        }
        .disabled(!enabled)
    }

    // MARK: 选文件

    /// 选中的文件先拷到临时目录再用（DocumentPicker 的 asCopy 拷贝
    /// 随时可能被系统清理，且沙盒外 URL 需要安全作用域访问）。
    private func copyToTempMedia(_ url: URL) -> URL? {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("media-tools", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)
        do {
            try FileManager.default.copyItem(at: url, to: dest)
            return dest
        } catch {
            return nil
        }
    }

    private func pickVideo(url: URL) {
        guard let localURL = copyToTempMedia(url) else {
            statusMessage = "读取视频失败：无法复制文件"
            return
        }
        videoURL = localURL
        videoName = url.lastPathComponent
        frameImage = nil
        let asset = AVURLAsset(url: localURL)
        let duration = asset.duration.seconds
        if duration.isFinite && duration > 0 {
            videoDuration = duration
            startSeconds = 0
            endSeconds = duration
            frameSeconds = duration / 2
        } else {
            videoDuration = 0
            statusMessage = "读取视频失败：无法识别时长"
        }
    }

    private func pickAudio(url: URL) {
        guard let localURL = copyToTempMedia(url) else {
            statusMessage = "读取音频失败：无法复制文件"
            return
        }
        audioURL = localURL
        audioName = url.lastPathComponent
    }

    // MARK: 合成 / 拆分 / 提取帧

    private func merge() {
        guard let videoURL = videoURL, let audioURL = audioURL else { return }
        processing = true
        statusMessage = ""
        DispatchQueue.global(qos: .userInitiated).async {
            guard let composition = Self.buildMergeComposition(videoURL: videoURL, audioURL: audioURL) else {
                DispatchQueue.main.async {
                    processing = false
                    statusMessage = "合成失败：找不到视频轨或音频轨"
                }
                return
            }
            let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("merged-\(UUID().uuidString).mp4")
            Self.exportWithFallback(asset: composition, outputURL: outputURL) { ok, err in
                processing = false
                if ok {
                    statusMessage = "合成完成，可分享或保存到文件。"
                    shareItem = MMShareItem(url: outputURL)
                } else {
                    statusMessage = "合成失败：\(err ?? "未知错误")"
                }
            }
        }
    }

    private func trim() {
        guard let videoURL = videoURL, endSeconds > startSeconds else { return }
        let start = startSeconds
        let end = endSeconds
        processing = true
        statusMessage = ""
        DispatchQueue.global(qos: .userInitiated).async {
            guard let composition = Self.buildTrimComposition(videoURL: videoURL, start: start, end: end) else {
                DispatchQueue.main.async {
                    processing = false
                    statusMessage = "截取失败：找不到视频轨"
                }
                return
            }
            let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("trimmed-\(UUID().uuidString).mp4")
            Self.exportWithFallback(asset: composition, outputURL: outputURL) { ok, err in
                processing = false
                if ok {
                    statusMessage = "截取完成，可分享或保存到文件。"
                    shareItem = MMShareItem(url: outputURL)
                } else {
                    statusMessage = "截取失败：\(err ?? "未知错误")"
                }
            }
        }
    }

    private func extractFrame() {
        guard let videoURL = videoURL else { return }
        let seconds = frameSeconds
        processing = true
        statusMessage = ""
        DispatchQueue.global(qos: .userInitiated).async {
            let asset = AVURLAsset(url: videoURL)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            var actualTime = CMTime.zero
            let time = CMTime(seconds: seconds, preferredTimescale: 600)
            var cgImage: CGImage? = nil
            do {
                cgImage = try generator.copyCGImage(at: time, actualTime: &actualTime)
            } catch {
                cgImage = nil
            }
            guard let cgImage = cgImage else {
                DispatchQueue.main.async {
                    processing = false
                    statusMessage = "提取失败：该时间点没有可用的帧"
                }
                return
            }
            let image = UIImage(cgImage: cgImage)
            DispatchQueue.main.async {
                processing = false
                frameImage = image
                statusMessage = "已提取一帧，可分享或保存到文件。"
                if let fileURL = mmWriteTempImage(image, name: "frame-\(UUID().uuidString).png") {
                    shareItem = MMShareItem(url: fileURL)
                }
            }
        }
    }

    /// 合成用 Composition：视频轨取视频文件，音频轨取音频文件；
    /// 音频长于视频时截到视频长度，视频方向（preferredTransform）保留。
    private static func buildMergeComposition(videoURL: URL, audioURL: URL) -> AVMutableComposition? {
        let videoAsset = AVURLAsset(url: videoURL)
        let audioAsset = AVURLAsset(url: audioURL)
        guard let videoTrack = videoAsset.tracks(withMediaType: .video).first,
              let audioTrack = audioAsset.tracks(withMediaType: .audio).first else {
            return nil
        }
        let composition = AVMutableComposition()
        guard let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            return nil
        }
        compVideo.preferredTransform = videoTrack.preferredTransform
        do {
            let videoDuration = videoAsset.duration
            try compVideo.insertTimeRange(CMTimeRange(start: .zero, duration: videoDuration), of: videoTrack, at: .zero)
            let audioDuration = CMTimeMinimum(audioAsset.duration, videoDuration)
            try compAudio.insertTimeRange(CMTimeRange(start: .zero, duration: audioDuration), of: audioTrack, at: .zero)
        } catch {
            return nil
        }
        return composition
    }

    /// 拆分用 Composition：按起止时间裁剪视频 + 音频轨，保留视频方向。
    private static func buildTrimComposition(videoURL: URL, start: Double, end: Double) -> AVMutableComposition? {
        let asset = AVURLAsset(url: videoURL)
        let range = CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600),
            duration: CMTime(seconds: max(0.1, end - start), preferredTimescale: 600)
        )
        let composition = AVMutableComposition()
        let types: [AVMediaType] = [.video, .audio]
        var didInsertVideo = false
        for mediaType in types {
            guard let source = asset.tracks(withMediaType: mediaType).first else { continue }
            guard let track = composition.addMutableTrack(withMediaType: mediaType, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            if mediaType == .video {
                track.preferredTransform = source.preferredTransform
            }
            do {
                try track.insertTimeRange(range, of: source, at: .zero)
                if mediaType == .video {
                    didInsertVideo = true
                }
            } catch {
                return nil
            }
        }
        return didInsertVideo ? composition : nil
    }

    /// 先 Passthrough 导出（近似不重编码）；失败（轨道编码不兼容）
    /// 时删掉半成品，改最高画质重编码再导一次。
    private static func exportWithFallback(asset: AVAsset, outputURL: URL, completion: @escaping (Bool, String?) -> Void) {
        exportAsset(asset: asset, outputURL: outputURL, preset: AVAssetExportPresetPassthrough) { ok, _ in
            if ok {
                completion(true, nil)
                return
            }
            try? FileManager.default.removeItem(at: outputURL)
            exportAsset(asset: asset, outputURL: outputURL, preset: AVAssetExportPresetHighestQuality, completion: completion)
        }
    }

    private static func exportAsset(asset: AVAsset, outputURL: URL, preset: String, completion: @escaping (Bool, String?) -> Void) {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            DispatchQueue.main.async {
                completion(false, "无法创建导出任务")
            }
            return
        }
        session.outputURL = outputURL
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        session.exportAsynchronously {
            DispatchQueue.main.async {
                switch session.status {
                case .completed:
                    completion(true, nil)
                case .failed:
                    completion(false, session.error?.localizedDescription ?? "导出失败")
                case .cancelled:
                    completion(false, "已取消")
                default:
                    completion(false, "导出失败")
                }
            }
        }
    }
}

// MARK: - 5. 图片水印

/// 图片水印：PHPicker 选一张底图，文本水印 / 图片水印两个分栏，
/// 调参数，预览，保存到相册。
/// 布局：单个（九宫格锚点放一次）/ 平铺（按间隔全图画网格）；
/// 透明度 0.1–1.0，旋转 −45°–45°。
/// 渲染用 UIGraphicsImageRenderer：文本用 NSAttributedString.draw，
/// 图片用 drawImage（缩放 + alpha），平铺加旋转用 CGContext.rotate。
struct WatermarkView: View {
    @State private var baseImage: UIImage? = nil
    @State private var watermarkImage: UIImage? = nil
    @State private var watermarkKind = 0
    @State private var watermarkText = "Free"
    @State private var textColorIndex = 0
    @State private var fontSize: Double = 72
    @State private var watermarkWidth: Double = 200
    @State private var layout = 0
    @State private var anchor = 8
    @State private var spacing: Double = 120
    @State private var opacity: Double = 0.8
    @State private var rotation: Double = 0
    @State private var showBasePicker = false
    @State private var showWatermarkPicker = false
    @State private var statusMessage = ""
    @State private var shareItem: MMShareItem? = nil

    private static let anchorNames = ["左上", "上", "右上", "左", "中", "右", "左下", "下", "右下"]
    private static let textColors: [(String, Color)] = [
        ("白", .white),
        ("黑", .black),
        ("红", .red),
        ("青", CYAN),
        ("黄", .yellow),
    ]

    /// 当前参数下的合成图（预览与保存共用同一渲染函数）。
    private var watermarkedImage: UIImage? {
        renderWatermarked()
    }

    /// 文本水印的属性（字体 + 颜色；尺寸由它算出）。
    private var textAttributes: [NSAttributedString.Key: Any] {
        [
            .font: UIFont.systemFont(ofSize: CGFloat(fontSize)),
            .foregroundColor: UIColor(textColor),
        ]
    }

    /// 选中的文字颜色（Color 不支持 == 比较，改按下标选）。
    private var textColor: Color {
        Self.textColors[textColorIndex].1
    }

    /// 水印在图上的绘制尺寸：文本按字体度量，图片按宽度等比缩放。
    private var watermarkDrawSize: CGSize {
        if watermarkKind == 0 {
            let text = watermarkText.isEmpty ? "水印" : watermarkText
            return (text as NSString).size(withAttributes: textAttributes)
        }
        guard let watermarkImage = watermarkImage else { return .zero }
        let width = CGFloat(watermarkWidth)
        let height = width * watermarkImage.size.height / max(watermarkImage.size.width, 1)
        return CGSize(width: width, height: height)
    }

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let watermarkedImage = watermarkedImage {
                        Image(uiImage: watermarkedImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .cornerRadius(8)
                    } else {
                        Button(action: { showBasePicker = true }) {
                            VStack(spacing: 10) {
                                Image(systemName: "photo.on.rectangle")
                                .font(.system(size: 32))
                                .foregroundColor(CYAN)
                                Text("从相册选一张底图")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(TEXT)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 48)
                            .background(CARD_BG)
                            .cornerRadius(12)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                .stroke(BORDER, lineWidth: 1)
                            )
                        }
                    }
                    if baseImage != nil {
                        Button(action: { showBasePicker = true }) {
                            Text("换一张底图")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(CYAN)
                        }
                    }

                    // 水印类型：文本 / 图片两个分栏。
                    VStack(alignment: .leading, spacing: 8) {
                        Text("水印类型")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(TEXT)
                        Picker("", selection: $watermarkKind) {
                            Text("文本水印").tag(0)
                            Text("图片水印").tag(1)
                        }
                        .pickerStyle(.segmented)
                    }

                    if watermarkKind == 0 {
                        VStack(alignment: .leading, spacing: 12) {
                            TextField("输入水印文本…", text: $watermarkText)
                            .textFieldStyle(.roundedBorder)
                            .foregroundColor(TEXT)
                            HStack(spacing: 10) {
                                Text("文字颜色")
                                .font(.system(size: 14))
                                .foregroundColor(TEXT)
                                ForEach(0..<Self.textColors.count, id: \.self) { index in
                                    let option = Self.textColors[index]
                                    Button(action: { textColorIndex = index }) {
                                        Circle()
                                        .fill(option.1)
                                        .frame(width: 28, height: 28)
                                        .overlay(
                                            Circle()
                                            .stroke(textColorIndex == index ? CYAN : BORDER, lineWidth: textColorIndex == index ? 2 : 1)
                                        )
                                    }
                                    .accessibilityLabel(option.0)
                                }
                            }
                            sliderRow(label: "文字大小", valueText: "\(Int(fontSize))") {
                                Slider(value: $fontSize, in: 16...200, step: 1)
                                .tint(CYAN)
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 12) {
                                if let watermarkImage = watermarkImage {
                                    Image(uiImage: watermarkImage)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 64, height: 64)
                                    .cornerRadius(8)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                        .stroke(BORDER, lineWidth: 1)
                                    )
                                    Text("已选择水印图片")
                                    .font(.system(size: 14))
                                    .foregroundColor(TEXT)
                                } else {
                                    Text("未选择水印图片")
                                    .font(.system(size: 14))
                                    .foregroundColor(SUBTITLE)
                                }
                                Spacer()
                                Button(action: { showWatermarkPicker = true }) {
                                    Text(watermarkImage == nil ? "选择水印图" : "换一张")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(BG)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(CYAN)
                                    .cornerRadius(10)
                                }
                            }
                            sliderRow(label: "水印大小", valueText: "\(Int(watermarkWidth))") {
                                Slider(value: $watermarkWidth, in: 40...600, step: 1)
                                .tint(CYAN)
                            }
                        }
                    }

                    // 布局：单个 / 平铺。
                    VStack(alignment: .leading, spacing: 8) {
                        Text("布局方式")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(TEXT)
                        Picker("", selection: $layout) {
                            Text("单个").tag(0)
                            Text("平铺").tag(1)
                        }
                        .pickerStyle(.segmented)
                        if layout == 0 {
                            Text("锚点位置")
                            .font(.system(size: 14))
                            .foregroundColor(SUBTITLE)
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                                ForEach(0..<9, id: \.self) { index in
                                    Button(action: { anchor = index }) {
                                        Text(Self.anchorNames[index])
                                        .font(.system(size: 14, weight: anchor == index ? .semibold : .regular))
                                        .foregroundColor(anchor == index ? BG : TEXT)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(anchor == index ? CYAN : SURFACE)
                                        .cornerRadius(8)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                            .stroke(anchor == index ? CYAN : BORDER, lineWidth: 1)
                                        )
                                    }
                                }
                            }
                        } else {
                            sliderRow(label: "水印间隔", valueText: "\(Int(spacing))") {
                                Slider(value: $spacing, in: 40...400, step: 1)
                                .tint(CYAN)
                            }
                        }
                    }

                    sliderRow(label: "透明度", valueText: String(format: "%.2f", opacity)) {
                        Slider(value: $opacity, in: 0.1...1.0, step: 0.05)
                        .tint(CYAN)
                    }
                    sliderRow(label: "旋转", valueText: "\(Int(rotation))°") {
                        Slider(value: $rotation, in: -45...45, step: 1)
                        .tint(CYAN)
                    }

                    if baseImage != nil {
                        HStack(spacing: 12) {
                            Button(action: saveToPhotos) {
                                Text("保存到相册")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(BG)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(CYAN)
                                .cornerRadius(12)
                            }
                            Button(action: share) {
                                Text("分享")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(TEXT)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(SURFACE)
                                .cornerRadius(12)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12)
                                    .stroke(BORDER, lineWidth: 1)
                                )
                            }
                        }
                    }
                    if !statusMessage.isEmpty {
                        Text(statusMessage)
                        .font(.system(size: 14))
                        .foregroundColor(SUBTITLE)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 24)
            }
        }
        .navigationTitle("图片水印")
        .sheet(isPresented: $showBasePicker) {
            MMPhotoPicker { image in
                showBasePicker = false
                baseImage = image
                statusMessage = ""
            }
        }
        .sheet(isPresented: $showWatermarkPicker) {
            MMPhotoPicker { image in
                showWatermarkPicker = false
                watermarkImage = image
            }
        }
        .sheet(item: $shareItem) { item in
            MMShareSheet(activityItems: [item.url])
        }
    }

    /// 滑杆行：标签 + 数值 + 滑杆。
    private func sliderRow<Content: View>(label: String, valueText: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(TEXT)
                Spacer()
                Text(valueText)
                .font(.system(size: 14))
                .foregroundColor(SUBTITLE)
            }
            content()
        }
    }

    /// 渲染：先画底图，再按布局画水印。单个按九宫格锚点放一次，
    /// 平铺按间隔在全图画网格；每次绘制都平移到中心再旋转。
    private func renderWatermarked() -> UIImage? {
        guard let base = baseImage else { return nil }
        if watermarkKind == 1 && watermarkImage == nil { return base }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = base.scale
        let renderer = UIGraphicsImageRenderer(size: base.size, format: format)
        return renderer.image { ctx in
            base.draw(at: .zero)
            let cg = ctx.cgContext
            let size = watermarkDrawSize
            if size.width <= 0 || size.height <= 0 { return }
            if layout == 0 {
                let center = anchorCenter(for: size, in: base.size)
                drawWatermarkCentered(in: cg, center: center, size: size)
            } else {
                let stepX = size.width + CGFloat(spacing)
                let stepY = size.height + CGFloat(spacing)
                var y = CGFloat(spacing) / 2 + size.height / 2
                while y < base.size.height {
                    var x = CGFloat(spacing) / 2 + size.width / 2
                    while x < base.size.width {
                        drawWatermarkCentered(in: cg, center: CGPoint(x: x, y: y), size: size)
                        x += stepX
                    }
                    y += stepY
                }
            }
        }
    }

    /// 在指定中心点画一次水印：平移到中心、旋转、设透明度、居中绘制。
    private func drawWatermarkCentered(in cg: CGContext, center: CGPoint, size: CGSize) {
        cg.saveGState()
        cg.translateBy(x: center.x, y: center.y)
        cg.rotate(by: CGFloat(rotation * Double.pi / 180.0))
        cg.setAlpha(CGFloat(opacity))
        if watermarkKind == 0 {
            let text = watermarkText.isEmpty ? "水印" : watermarkText
            (text as NSString).draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2), withAttributes: textAttributes)
        } else if let watermarkImage = watermarkImage {
            watermarkImage.draw(in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
        }
        cg.restoreGState()
    }

    /// 九宫格锚点对应的水印中心点（边距 24pt，相对原图尺寸）。
    private func anchorCenter(for size: CGSize, in baseSize: CGSize) -> CGPoint {
        let margin: CGFloat = 24
        let col = anchor % 3
        let row = anchor / 3
        let x: CGFloat
        switch col {
        case 0:
            x = margin + size.width / 2
        case 1:
            x = baseSize.width / 2
        default:
            x = baseSize.width - margin - size.width / 2
        }
        let y: CGFloat
        switch row {
        case 0:
            y = margin + size.height / 2
        case 1:
            y = baseSize.height / 2
        default:
            y = baseSize.height - margin - size.height / 2
        }
        return CGPoint(x: x, y: y)
    }

    private func saveToPhotos() {
        guard let image = watermarkedImage else { return }
        mmSaveImageToPhotos(image) { ok, err in
            statusMessage = ok ? "已保存到相册" : "保存失败：\(err ?? "未知错误")"
        }
    }

    private func share() {
        guard let image = watermarkedImage,
              let fileURL = mmWriteTempImage(image, name: "watermarked-\(UUID().uuidString).png") else {
            statusMessage = "分享失败：无法生成图片"
            return
        }
        shareItem = MMShareItem(url: fileURL)
    }
}
