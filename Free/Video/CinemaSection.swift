// CinemaSection.swift —— 影视分区的接线层（替换原来的 VideoView + VideoStore）。
// 职责：
// - 持有 CinemaStore（每个 AppStore 一个实例）；
// - 首页 ↔ 详情 ↔ 播放器 三层的呈现与返回；
// - 全屏播放器用 fullScreenCover，切集时换 request 不关窗口。
//
// 源清单：只剩 5 个 macCMS JSON 源（最大 / 360 / 魔都 / 非凡 / 百度），
// 全部给直链 m3u8，全原生播放，不碰 WebView。
// 千千影视 / 凡客影视 已于 2026-12-10 按用户要求移除 —— 那两个站给不出直链，
// 只能网页播，体验和原生差太多。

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
