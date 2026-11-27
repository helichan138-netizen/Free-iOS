// LearnCache.swift —— 学习音频磁盘缓存管理
// 从 Free/Music/CacheManager.swift 拆出来：音乐分区已删，但学习分区（新概念/日常英语）
// 的音频缓存、1G 自动清理和我的页分项缓存展示还要用。只留学习音频 + 网络缓存，
// 音乐流缓存（Caches/music）和已下载的歌（Application Support/music）已随音乐分区删掉。

import Foundation

enum LearnCache {

    /// 磁盘缓存上限 1GB（2026-11-17 用户定：1G）。
    static let maxBytes: Int64 = 1024 * 1024 * 1024

    /// 新概念音频目录：Caches/nce-audio。
    static func nceAudioDirectory() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("nce-audio", isDirectory: true)
    }

    /// 日常英语音频目录：Caches/esl-audio。
    static func eslAudioDirectory() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("esl-audio", isDirectory: true)
    }

    /// 指定目录下所有文件的总字节数（递归）。
    static func sizeOfDirectory(_ dir: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: dir, includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey]),
                  values.isDirectory != true else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }

    /// 新概念音频总大小（Caches/nce-audio）。
    static func nceAudioSizeBytes() -> Int64 {
        return sizeOfDirectory(nceAudioDirectory())
    }

    /// 日常英语音频总大小（Caches/esl-audio）。
    static func eslAudioSizeBytes() -> Int64 {
        return sizeOfDirectory(eslAudioDirectory())
    }

    /// 网络层共享缓存大小（URLCache.shared，系统管理）。
    static func urlCacheSizeBytes() -> Int64 {
        return Int64(URLCache.shared.currentDiskUsage)
    }

    /// 可清理的缓存总量（新概念 + 日常英语 + 网络）：1G 上限针对这个数。
    static func totalCacheSizeBytes() -> Int64 {
        return nceAudioSizeBytes() + eslAudioSizeBytes() + urlCacheSizeBytes()
    }

    /// 总缓存（新概念 + 日常英语 + 网络）超 1G 时自动清理。
    /// 只清可重新下载的学习音频（新概念/日常英语），按最后访问时间从旧到新删，
    /// 直到回到 1G 内。网络缓存由系统管理，这里不逐条删（它本身很小）。
    static func pruneTotalIfNeeded() {
        var total = totalCacheSizeBytes()
        guard total > maxBytes else { return }
        var files: [(url: URL, accessDate: Date, size: Int64)] = []
        for dir in [nceAudioDirectory(), eslAudioDirectory()] {
            guard let items = try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.contentAccessDateKey, .fileSizeKey],
                options: [.skipsHiddenFiles]) else { continue }
            for url in items {
                guard let values = try? url.resourceValues(forKeys: [.contentAccessDateKey, .fileSizeKey, .isDirectoryKey]),
                      values.isDirectory != true else { continue }
                files.append((url, values.contentAccessDate ?? .distantPast, Int64(values.fileSize ?? 0)))
            }
        }
        files.sort { $0.accessDate < $1.accessDate }
        for file in files {
            guard total > maxBytes else { break }
            if (try? FileManager.default.removeItem(at: file.url)) != nil {
                total -= file.size
            }
        }
    }

    /// 清空学习音频缓存（新概念 + 日常英语），“清理缓存”按钮用。
    static func clearLearnAudioCache() {
        for dir in [nceAudioDirectory(), eslAudioDirectory()] {
            guard let items = try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: nil, options: []) else { continue }
            for item in items {
                try? FileManager.default.removeItem(at: item)
            }
        }
    }

    /// 防抖的清理检查：每次下载完调一次，1 分钟内又有下载就重新等 1 分钟，
    /// 所以一口气下很多首也只查一次；检查在后台线程跑，不卡界面。
    /// 1 分钟是用户定的（2026-11-20）。
    private static var pendingPruneWork: DispatchWorkItem?
    static func schedulePruneCheck() {
        // 调度本身走主线程串行化，避免多线程同时改 pendingPruneWork；
        // 真正的清理在后台线程跑。
        DispatchQueue.main.async {
            pendingPruneWork?.cancel()
            let work = DispatchWorkItem {
                pruneTotalIfNeeded()
            }
            pendingPruneWork = work
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 60, execute: work)
        }
    }

    /// 字节数格式化（B / KB / MB / GB）。
    static func formatCacheSize(_ bytes: Int64) -> String {
        if bytes >= 1024 * 1024 * 1024 {
            return String(format: "%.1f GB", Double(bytes) / (1024.0 * 1024 * 1024))
        } else if bytes >= 1024 * 1024 {
            return String(format: "%.1f MB", Double(bytes) / (1024.0 * 1024))
        } else if bytes >= 1024 {
            return String(format: "%.0f KB", Double(bytes) / 1024.0)
        } else {
            return "\(bytes) B"
        }
    }

    /// 我的页分项缓存：新概念 / 日常英语 / 网络缓存 / 总计。
    static func breakdownRows() -> [(label: String, sizeText: String)] {
        let nce = nceAudioSizeBytes()
        let esl = eslAudioSizeBytes()
        let net = urlCacheSizeBytes()
        let total = nce + esl + net
        return [
            ("新概念", formatCacheSize(nce)),
            ("日常英语", formatCacheSize(esl)),
            ("网络缓存", formatCacheSize(net)),
            ("总计", formatCacheSize(total)),
        ]
    }

    /// 分项缓存的异步版：目录枚举放后台线程算，算完回主线程交结果。
    /// 我的页进页 / 清完缓存时调这个，免得几百个文件的 stat 堵主线程。
    static func loadBreakdownRows(completion: @escaping ([(label: String, sizeText: String)]) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let rows = breakdownRows()
            DispatchQueue.main.async { completion(rows) }
        }
    }
}
