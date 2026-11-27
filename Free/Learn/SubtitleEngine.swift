// SubtitleEngine.swift —— 听力双语字幕的数据类型。
// 语音识别转写引擎已随 VOA 一起删掉（2026-11-20 用户要求彻底删 VOA）：
// 识别字幕是单词碎片、中文按比例切出来是乱的，VOA 在国内也经常播不了。
// 现在字幕只来自新概念 LRC（课本原文+译文，带精确时间戳），直接取，不识别。
// SubtitleSegment 留在这里：新概念 LRC 解析和字幕缓存都用它。
import Foundation

/// 双语字幕一段：英文原文 + 中文译文 + 开始时间 + 持续时间。
struct SubtitleSegment: Codable, Equatable {
    /// 英文原文（LRC 里的英文行）。
    let text: String
    /// 中文译文（LRC 里的中文行，没有中文时为空）。
    var zh: String?
    /// 在音频里的开始时间（秒）。
    let start: Double
    /// 持续时间（秒）。
    let duration: Double
}
