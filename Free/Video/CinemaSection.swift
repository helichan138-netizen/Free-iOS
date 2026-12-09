// CinemaSection.swift —— 影视分区的接线层（替换原来的 VideoView + VideoStore）。
// 职责：
// - 持有 CinemaStore（每个 AppStore 一个实例）；
// - 首页 ↔ 详情 ↔ 播放器 三层的呈现与返回；
// - 全屏播放器用 fullScreenCover，切集时换 request 不关窗口。
//
// 播放分流（重要）：
// - macCMS 源（最大/360/魔都/非凡/百度）：拿到的就是 m3u8，走原生 AVPlayer；
// - 千千 / 凡客：播放页没有裸流地址（千千是 base64 编码的腾讯链接，
//   凡客是 JS 签名的 signed_lines），只能把播放页交给网页版分区自己播。
//
// 与 Free 原实现的差异：
// - 不再有 MoonTV / 注视影视 / 看看鸭影视；
// - webModeSections 对影视分区只在「千千/凡客播放」时临时生效。

import SwiftUI

struct CinemaSection: View {
    @ObservedObject var store: CinemaStore
    let onHomeClick: () -> Void
    /// 千千 / 凡客 播放：交给网页版分区（WebSectionView）打开播放页。
    let onOpenWeb: (String) -> Void

    @State private var showSettings = false
    @State private var playerRequest: CinemaPlaybackRequest?

    var body: some View {
        CinemaHomeView(
            store: store,
            onHomeClick: onHomeClick,
            onOpenSettings: { showSettings = true },
            onPlay: { request in
                // 千千 / 凡客 只能网页播
                if request.needsWebPlayer {
                    AppLog.log("千千/凡客播放，转网页版 url=\(request.streamURL.prefix(100))")
                    onOpenWeb(request.streamURL)
                    return
                }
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
