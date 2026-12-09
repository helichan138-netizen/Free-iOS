// CinemaSection.swift —— 影视分区的接线层（替换原来的 VideoView + VideoStore）。
// 职责：
// - 持有 CinemaStore（每个 AppStore 一个实例）；
// - 首页 ↔ 详情 ↔ 播放器 三层的呈现与返回；
// - 全屏播放器用 fullScreenCover，切集时换 request 不关窗口。
//
// 与 Free 原实现的差异（重要）：
// - 不再有「解析失败回落 WebView」这条兜底 —— 6 个 JSON 源不会失败，
//   千千/凡客的播放页由 CinemaStreamResolver 探直链，探不到就报错让用户换源；
// - 不再有 MoonTV / 注视影视 / 看看鸭影视；
// - webModeSections 对影视分区不再生效（影视全原生）。

import SwiftUI

struct CinemaSection: View {
    @ObservedObject var store: CinemaStore
    let onHomeClick: () -> Void

    @State private var showSettings = false
    @State private var playerRequest: CinemaPlaybackRequest?

    var body: some View {
        CinemaHomeView(
            store: store,
            onHomeClick: onHomeClick,
            onOpenSettings: { showSettings = true },
            onPlay: { request in
                playerRequest = request
            }
        )
        .sheet(isPresented: $showSettings) {
            CinemaSettingsView(store: store)
        }
        .fullScreenCover(item: $playerRequest) { request in
            CinemaPlayerView(
                request: request,
                onExit: {
                    FullscreenPlayerGate.isOpen = false
                    playerRequest = nil
                },
                onSwitch: { next in
                    // 切集：换 request，播放器内部靠 .id 重建
                    playerRequest = next
                }
            )
            .id(request.id)
            .onAppear { FullscreenPlayerGate.isOpen = true }
            .onDisappear { FullscreenPlayerGate.isOpen = false }
        }
    }
}
