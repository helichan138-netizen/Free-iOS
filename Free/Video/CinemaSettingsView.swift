// CinemaSettingsView.swift —— 影视设置（对应 CinemaHub 安卓版 SettingsScreen.kt）。
// 内容：源列表（8 个，点一下切换）/ 播放缓存管理 / 关于。
// 安卓版有「清空播放缓存」，iOS 这边 AVPlayer 走系统缓存，
// 我们能清的是海报图缓存 + API 缓存，这里如实标注。

import SwiftUI

struct CinemaSettingsView: View {
    @ObservedObject var store: CinemaStore
    @Environment(\.dismiss) private var dismiss

    private let accent = SECTION_COLORS[0]

    @State private var cacheSizeText = "计算中…"
    @State private var showClearAlert = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    sourceSection
                    cacheSection
                    aboutSection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .background(BG)
            .navigationTitle("影视设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                        .foregroundColor(accent)
                }
            }
            .onAppear(perform: refreshCacheSize)
            .alert("清空缓存？", isPresented: $showClearAlert) {
                Button("清空", role: .destructive) { clearCache() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将删除海报图和接口数据的本地缓存，不影响收藏和设置。")
            }
        }
    }

    // MARK: - 源

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("片源")

            VStack(spacing: 8) {
                ForEach(CinemaSource.builtIn) { source in
                    Button(action: {
                        store.selectSource(source)
                    }) {
                        HStack(spacing: 12) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 12))
                                .foregroundColor(source.id == store.source.id ? accent : SUBTITLE)
                                .frame(width: 16)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(source.name)
                                    .font(.system(size: 14.5, weight: source.id == store.source.id ? .semibold : .regular))
                                    .foregroundColor(source.id == store.source.id ? accent : TEXT)
                                Text(source.baseURL)
                                    .font(.system(size: 11))
                                    .foregroundColor(SUBTITLE)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 0)

                            if source.id == store.source.id {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 17))
                                    .foregroundColor(accent)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(
                            source.id == store.source.id
                                ? accent.opacity(0.12)
                                : CARD_BG
                        )
                        .cornerRadius(10)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 缓存

    private var cacheSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("缓存")

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "internaldrive")
                        .font(.system(size: 17))
                        .foregroundColor(accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("已缓存 \(cacheSizeText)")
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundColor(TEXT)
                        Text("海报图和接口数据。视频流走系统缓存，由 iOS 自动管理。")
                            .font(.system(size: 11.5))
                            .foregroundColor(SUBTITLE)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }

                Button(action: { showClearAlert = true }) {
                    HStack(spacing: 6) {
                        Image(systemName: "trash")
                            .font(.system(size: 12))
                        Text("清空缓存")
                            .font(.system(size: 13.5, weight: .medium))
                    }
                    .foregroundColor(Color(red: 0.95, green: 0.35, blue: 0.35))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color(red: 0.95, green: 0.35, blue: 0.35).opacity(0.15))
                    .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }
            .padding(14)
            .background(CARD_BG)
            .cornerRadius(10)
        }
    }

    // MARK: - 关于

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("关于")

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: "film")
                        .font(.system(size: 17))
                        .foregroundColor(accent)
                    Text("CinemaHub for iOS")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundColor(TEXT)
                }
                Text("SwiftUI 原生实现，数据来自第三方采集接口。\n6 个 JSON 源（macCMS V10）+ 千千影视 / 凡客影视。\nApp 本身不存储任何视频内容。")
                    .font(.system(size: 11.5))
                    .foregroundColor(SUBTITLE)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CARD_BG)
            .cornerRadius(10)
        }
    }

    // MARK: - 工具

    private func sectionHeader(_ text: String) -> some View {
        HStack(spacing: 6) {
            Rectangle()
                .fill(accent)
                .frame(width: 3, height: 14)
                .cornerRadius(1.5)
            Text(text)
                .font(.system(size: 14.5, weight: .bold))
                .foregroundColor(TEXT)
        }
    }

    private func refreshCacheSize() {
        let bytes = CinemaCacheManager.currentSize()
        cacheSizeText = CinemaCacheManager.format(bytes)
    }

    private func clearCache() {
        CinemaCacheManager.clear()
        refreshCacheSize()
        store.refresh()
    }
}

// MARK: - 缓存管理

enum CinemaCacheManager {

    /// 海报缓存目录（与 CoverImageCache 共用）。
    private static var coverDir: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("recommend-covers", isDirectory: true)
    }

    /// 接口缓存目录（URLCache 的磁盘部分）。
    private static var apiCacheDir: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("cinema_api", isDirectory: true)
    }

    private static var legacyCacheDir: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("cinema_legacy", isDirectory: true)
    }

    static func currentSize() -> Int64 {
        var total: Int64 = 0
        for dir in [coverDir, apiCacheDir, legacyCacheDir] {
            total += directorySize(dir)
        }
        return total
    }

    private static func directorySize(_ dir: URL) -> Int64 {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total: Int64 = 0
        for file in files {
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
        return total
    }

    static func clear() {
        CoverImageCache.memory.removeAllObjects()
        for dir in [coverDir, apiCacheDir, legacyCacheDir] {
            guard let files = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }
            for file in files {
                try? FileManager.default.removeItem(at: file)
            }
        }
        URLCache.shared.removeAllCachedResponses()
    }

    static func format(_ bytes: Int64) -> String {
        if bytes < 1024 { return "\(bytes) B" }
        let kb = Double(bytes) / 1024
        if kb < 1024 { return String(format: "%.0f KB", kb) }
        let mb = kb / 1024
        if mb < 1024 { return String(format: "%.1f MB", mb) }
        return String(format: "%.2f GB", mb / 1024)
    }
}
