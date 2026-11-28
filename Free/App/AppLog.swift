// AppLog.swift —— 诊断日志（2026-11-29 用户要求）。
// 记录关键事件（进分区、返回、左滑、WebView、播放、加载失败），写进一个 TXT 文件；
// 出问题时在设置页把这个文件分享到微信发给小慕，就能精准定位，不用再靠猜。
// 写文件走串行队列不卡 UI；文件超过 200KB 时从头截掉一半再写。
import Foundation

enum AppLog {
    /// 单文件上限 200KB。
    static let maxBytes = 200 * 1024

    /// 日志文件：Caches 下的 Free-诊断日志.txt（分享时直接当附件发）。
    static var fileURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Free-诊断日志.txt")
    }

    private static let queue = DispatchQueue(label: "dev.pages.free.applog")

    private static var dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    /// 记一行（时间 + 内容）。任何线程都能调，写文件在串行队列里做。
    static func log(_ message: String) {
        queue.async {
            let line = "[\(dateFormatter.string(from: Date()))] \(message)\n"
            append(line)
        }
    }

    private static func append(_ line: String) {
        let url = fileURL
        if !FileManager.default.fileExists(atPath: url.path) {
            let header = "Free 诊断日志（出问题时在设置页分享这个文件到微信发给小慕）\n"
            try? header.write(to: url, atomically: true, encoding: .utf8)
        }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? NSNumber, size.intValue > maxBytes {
            trim()
        }
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            if let data = line.data(using: .utf8) { handle.write(data) }
            try? handle.close()
        }
    }

    /// 超了从头截掉一半（按行截，不断行）。
    private static func trim() {
        guard let data = try? Data(contentsOf: fileURL),
              let text = String(data: data, encoding: .utf8) else { return }
        let lines = text.components(separatedBy: "\n")
        guard lines.count > 20 else { return }
        let kept = lines.dropFirst(lines.count / 2).joined(separator: "\n")
        try? kept.write(to: fileURL, atomically: true, encoding: .utf8)
    }

    /// 读全文（设置页预览用）。
    static func readText() -> String {
        var text = "（暂无日志）"
        queue.sync {
            text = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? "（暂无日志）"
        }
        return text
    }

    /// 文件大小（设置页显示用，如 "12 KB"）。
    static func fileSizeText() -> String {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let size = attrs[.size] as? NSNumber else { return "0 KB" }
        let kb = Double(size.intValue) / 1024.0
        if kb < 1 { return "\(size.intValue) B" }
        return String(format: "%.0f KB", kb)
    }

    /// 清空（删文件，下次记日志时重建）。
    static func clear() {
        queue.async {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    /// 分享前确保文件存在（没记过日志时也给个带头的文件，不发空附件）。
    static func ensureFile() {
        queue.sync {
            if !FileManager.default.fileExists(atPath: fileURL.path) {
                let header = "Free 诊断日志（出问题时在设置页分享这个文件到微信发给小慕）\n"
                try? header.write(to: fileURL, atomically: true, encoding: .utf8)
            }
        }
    }
}
