// VideoStreamProbe —— 视频流探测（照 MainActivity.resolveFullscreenStream /
// probeNextEpisode 与 SafeWebViewClient.isStreamUrl、NativePlayerActivity
// 的 NativeResumeStore 搬运）。
// 注意：SHA-256 用系统框架 CryptoKit（无第三方库），与安卓
// MessageDigest("SHA-256") 的输出一字一致（前 8 字节转小写 hex）。

import CryptoKit
import Foundation

enum VideoStreamProbe {

    /// 流地址判定：去掉 ? 查询串 / # 锚点后以 .m3u8 或 .mp4 结尾。
    /// 只做纯字符串判断，不碰 WebView。
    static func isStreamUrl(_ url: String) -> Bool {
        let path = ImageRefererPolicy.stripQueryAndFragment(url.lowercased())
        return path.hasSuffix(".m3u8") || path.hasSuffix(".mp4")
    }

    /// 探全屏要播的流地址：只探 video 元素本身的 currentSrc（页面现在
    /// 真正在放的那条流）。800ms 超时，只回调一次；拿不到返回 ""，
    /// 调用方留在站内全屏，不兜底（用户明确：不要乱加兜底规则）。
    /// 拿到的地址须过 isStreamUrl 校验，否则也返回 ""。
    static func resolveFullscreenStream(engine: WebEngine, completion: @escaping (String) -> Void) {
        var fired = false
        let done: (String) -> Void = { url in
            if !fired {
                fired = true
                completion(url)
            }
        }
        engine.evaluateJS(WebJS.streamProbeJS) { result in
            let url = (result ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !url.isEmpty && isStreamUrl(url) {
                done(url)
            } else {
                done("")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            done("")
        }
    }

    /// 在网页里找“下一集”链接（只认字面）。800ms 超时，只回调一次；
    /// URL 须 http 开头且 isTrusted，否则返回 nil。
    static func probeNextEpisode(engine: WebEngine, completion: @escaping (String?) -> Void) {
        var fired = false
        let done: (String?) -> Void = { url in
            if !fired {
                fired = true
                completion(url)
            }
        }
        engine.evaluateJS(WebJS.probeNextEpisodeJS) { result in
            let url = (result ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if url.hasPrefix("http") && HostPolicy.isTrusted(url: url) {
                done(url)
            } else {
                done(nil)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            done(nil)
        }
    }
}

// MARK: - NativeResumeStore（照 NativePlayerActivity.kt:101 的 keyFor，一字不改）

/// 原生播放器断点续看的键：SHA-256(流地址 UTF-8) 前 8 字节转小写 hex，
/// 前缀 "native_resume_"。断点值是毫秒数（字符串存 UserDefaults）。
/// 播不到 5 秒或已播完的没有断点（写/读两侧各自按此规则）。
enum NativeResumeStore {

    static func keyFor(_ streamURL: String) -> String {
        let digest = SHA256.hash(data: Data(streamURL.utf8))
        let hex = digest.prefix(8).map { String(format: "%02x", Int($0)) }.joined()
        return "native_resume_\(hex)"
    }

    /// 读断点毫秒数（没有返回 0）。
    static func resumeMs(for streamURL: String) -> Int64 {
        let raw = UserDefaults.standard.string(forKey: keyFor(streamURL)) ?? ""
        return Int64(raw) ?? 0
    }

}
