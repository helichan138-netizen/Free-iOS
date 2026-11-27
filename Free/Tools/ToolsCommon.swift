// ToolsCommon.swift —— 工具分区新工具共用的联网 helpers（internal，供新文件用）。
// 注意：ToolsNetwork.swift 里已有一套同语义的 private helpers（toolsFetch /
// toolsJsonObject / toolsString / toolsInt / toolsInt64 / toolsFormatWan），
// 它们是 private，只能在那个文件内用；这里用 tool 前缀另起一套，避免重名冲突，
// 也不要去动 ToolsNetwork.swift。
// 联网范式与现有工具一致：15 秒超时 + iPhone UA，回调回主线程。
import Foundation

/// 15 秒超时 + iPhone UA；回调统一回主线程。
func toolFetch(url: URL, completion: @escaping (Data?, Int?) -> Void) {
    var req = URLRequest(url: url, timeoutInterval: 15)
    req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
    URLSession.shared.dataTask(with: req) { data, response, _ in
        let code = (response as? HTTPURLResponse)?.statusCode
        DispatchQueue.main.async {
            completion(data, code)
        }
    }.resume()
}

/// 带自定义请求头的 GET（高速路况抓 HTML 要用 Android UA；其余工具走 toolFetch）。
func toolFetchWithHeaders(url: URL, headers: [String: String], completion: @escaping (Data?, Int?) -> Void) {
    var req = URLRequest(url: url, timeoutInterval: 15)
    for (k, v) in headers {
        req.setValue(v, forHTTPHeaderField: k)
    }
    URLSession.shared.dataTask(with: req) { data, response, _ in
        let code = (response as? HTTPURLResponse)?.statusCode
        DispatchQueue.main.async {
            completion(data, code)
        }
    }.resume()
}

/// JSON 解析（JSONSerialization，和 NewsStore / ToolsNetwork 同一套写法）。
func toolJsonObject(_ data: Data) -> Any? {
    try? JSONSerialization.jsonObject(with: data)
}

/// 字典里的值转字符串：String / NSNumber（Int、Double）都认，缺失或其它类型回 ""，不崩。
func toolString(_ dict: [String: Any], _ key: String) -> String {
    if let s = dict[key] as? String { return s }
    if let n = dict[key] as? NSNumber { return n.stringValue }
    return ""
}

/// 字典里的值转整数：NSNumber / 数字字符串都认，解析失败回 fallback。
func toolInt(_ dict: [String: Any], _ key: String, fallback: Int) -> Int {
    if let n = dict[key] as? NSNumber { return n.intValue }
    if let s = dict[key] as? String, let v = Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) { return v }
    return fallback
}

/// 字典里的值转 64 位整数。
func toolInt64(_ dict: [String: Any], _ key: String, fallback: Int64) -> Int64 {
    if let n = dict[key] as? NSNumber { return n.int64Value }
    if let s = dict[key] as? String, let v = Int64(s.trimmingCharacters(in: .whitespacesAndNewlines)) { return v }
    return fallback
}
