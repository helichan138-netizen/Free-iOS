// FreeWebView —— 把 WebEngine 持有的共享 WKWebView 挂进 SwiftUI 层级
// （复刻安卓 AndroidView(factory = { webView }) + GONE/VISIBLE 显隐）。
// makeUIView 返回 engine.webView 本身，不新建；updateUIView 不重建；
// dismantle 只把 webView 从层级摘掉，不销毁它（共享 WebView 的页面状态
// 要留着，切分区回来继续用）。

import SwiftUI
import WebKit

struct FreeWebView: UIViewRepresentable {
    var engine: WebEngine

    func makeUIView(context: Context) -> WKWebView {
        engine.webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        // 不重建、不重新加载；加载与状态全部由 WebEngine / AppStore 管。
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: ()) {
        // 只从层级摘掉，不销毁 webView（复刻安卓 GONE/VISIBLE）。
        uiView.removeFromSuperview()
    }
}
