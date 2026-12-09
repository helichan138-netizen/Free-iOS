// CinemaDetailView.swift —— 影片详情（对应 CinemaHub 安卓版 DetailScreen.kt）。
// 结构（照安卓版）：顶部大图（海报模糊背景）→ 海报 + 片名 + 元信息 + 备注角标
// → 导演/主演 → 剧情简介（可展开）→ 立即播放按钮 → 线路切换 → 选集网格。
// 线路切换很关键：macCMS 一般给 2–3 条线路（feifan / ffm3u8 等），
// 某条播不动时换线路是唯一解法。

import SwiftUI
import UIKit

struct CinemaDetailView: View {
    @ObservedObject var store: CinemaStore
    let accent: Color
    let onPlay: (CinemaPlaybackRequest) -> Void

    @State private var expandedSynopsis = false
    @State private var selectedLineIndex = 0

    private let episodeColumns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: 8),
        count: 4
    )

    var body: some View {
        Group {
            if store.detailLoading {
                loadingView
            } else if let error = store.detailError {
                errorView(error)
            } else if let detail = store.detail {
                detailBody(detail)
            } else {
                Color.clear
            }
        }
        .background(BG)
    }

    // MARK: - 加载 / 错误

    private var loadingView: some View {
        VStack(spacing: 12) {
            ProgressView().tint(accent)
            Text("加载详情…")
                .font(.system(size: 13))
                .foregroundColor(SUBTITLE)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 26))
                .foregroundColor(SUBTITLE.opacity(0.8))
            Text(message)
                .font(.system(size: 14))
                .foregroundColor(SUBTITLE)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)
            HStack(spacing: 10) {
                Button(action: { store.retryDetail() }) {
                    Text("重试")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 9)
                        .background(accent)
                        .cornerRadius(9)
                }
                .buttonStyle(.plain)
                Button(action: { store.closeDetail() }) {
                    Text("返回")
                        .font(.system(size: 14))
                        .foregroundColor(TEXT)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 9)
                        .background(CARD_BG)
                        .cornerRadius(9)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 主体

    private func detailBody(_ detail: CinemaDetail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header(detail)
                infoBlock(detail)
                synopsisBlock(detail)
                playButtons(detail)
                if detail.lines.count > 1 {
                    lineSelector(detail)
                }
                episodeBlock(detail)
            }
            .padding(.bottom, 28)
        }
    }

    // MARK: - 顶部大图 + 海报

    private func header(_ detail: CinemaDetail) -> some View {
        ZStack(alignment: .bottomLeading) {
            // 背景：海报放大模糊，营造氛围（安卓版同款做法）
            GeometryReader { geo in
                CinemaPosterImage(urlString: detail.poster)
                    .frame(width: geo.size.width, height: 320)
                    .blur(radius: 26)
                    .overlay(
                        LinearGradient(
                            colors: [.clear, BG.opacity(0.6), BG],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .clipped()
            }
            .frame(height: 320)

            HStack(alignment: .bottom, spacing: 14) {
                CinemaPosterImage(urlString: detail.poster)
                    .frame(width: 104, height: 156)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.white.opacity(0.12), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.5), radius: 10, y: 4)

                VStack(alignment: .leading, spacing: 7) {
                    Text(detail.title)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(TEXT)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)

                    if let meta = metaLine(detail) {
                        Text(meta)
                            .font(.system(size: 12.5))
                            .foregroundColor(SUBTITLE)
                            .lineLimit(1)
                    }

                    if let note = detail.note, !note.isEmpty {
                        Text(note)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(.black)
                            .lineLimit(1)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(accent)
                            .cornerRadius(4)
                    }
                }
                .padding(.bottom, 4)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }

    /// 元信息：「2026 · 中国大陆 · 国产剧 · 8.2分」
    private func metaLine(_ detail: CinemaDetail) -> String? {
        var parts: [String] = []
        if let year = detail.year, !year.isEmpty { parts.append(year) }
        if let area = detail.area, !area.isEmpty { parts.append(area) }
        if let type = detail.typeName, !type.isEmpty { parts.append(type) }
        if let score = detail.score, !score.isEmpty, score != "0.0" {
            parts.append("\(score) 分")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    // MARK: - 导演 / 主演

    private func infoBlock(_ detail: CinemaDetail) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if let director = detail.director, !director.isEmpty {
                infoRow(label: "导演", value: director)
            }
            if let actors = detail.actors, !actors.isEmpty {
                infoRow(label: "主演", value: actors)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundColor(SUBTITLE)
                .frame(width: 32, alignment: .leading)
            Text(value)
                .font(.system(size: 12.5))
                .foregroundColor(TEXT.opacity(0.9))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    // MARK: - 简介

    @ViewBuilder
    private func synopsisBlock(_ detail: CinemaDetail) -> some View {
        if !detail.synopsis.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Rectangle()
                        .fill(accent)
                        .frame(width: 3, height: 14)
                        .cornerRadius(1.5)
                    Text("剧情简介")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundColor(TEXT)
                }

                Text(detail.synopsis)
                    .font(.system(size: 13.5))
                    .foregroundColor(TEXT.opacity(0.82))
                    .lineSpacing(4)
                    .lineLimit(expandedSynopsis ? nil : 4)
                    .fixedSize(horizontal: false, vertical: true)

                Button(action: { withAnimation(.easeInOut(duration: 0.2)) { expandedSynopsis.toggle() } }) {
                    Text(expandedSynopsis ? "收起" : "展开")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(accent)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
        }
    }

    // MARK: - 播放按钮

    @ViewBuilder
    private func playButtons(_ detail: CinemaDetail) -> some View {
        let line = currentLine(detail)
        if let line = line, !line.episodes.isEmpty {
            HStack(spacing: 10) {
                Button(action: {
                    startPlay(line: line, index: 0, detail: detail)
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 13))
                        Text("立即播放")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(accent)
                    .cornerRadius(10)
                }
                .buttonStyle(.plain)

                Button(action: {
                    startPlay(line: line, index: 0, detail: detail)
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 12))
                        Text("全屏观看")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .foregroundColor(TEXT)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(CARD_BG)
                    .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
        }
    }

    // MARK: - 线路切换

    private func lineSelector(_ detail: CinemaDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("线路")
                .font(.system(size: 12.5))
                .foregroundColor(SUBTITLE)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(detail.lines.enumerated()), id: \.offset) { index, line in
                        let selected = index == selectedLineIndex
                        Button(action: {
                            selectedLineIndex = index
                        }) {
                            Text("\(line.name)（\(line.episodes.count)）")
                                .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                                .foregroundColor(selected ? .black : TEXT.opacity(0.9))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(selected ? accent : CARD_BG)
                                .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
    }

    // MARK: - 选集

    @ViewBuilder
    private func episodeBlock(_ detail: CinemaDetail) -> some View {
        let line = currentLine(detail)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Rectangle()
                    .fill(accent)
                    .frame(width: 3, height: 14)
                    .cornerRadius(1.5)
                Text("选集（\(line?.episodes.count ?? 0)）")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundColor(TEXT)
            }

            if let line = line, !line.episodes.isEmpty {
                LazyVGrid(columns: episodeColumns, spacing: 8) {
                    ForEach(Array(line.episodes.enumerated()), id: \.offset) { index, episode in
                        Button(action: {
                            startPlay(line: line, index: index, detail: detail)
                        }) {
                            Text(episode.name)
                                .font(.system(size: 12.5))
                                .foregroundColor(TEXT)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(CARD_BG)
                                .cornerRadius(7)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .stroke(BORDER, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                Text("这个源没有解析到选集，换个源或线路试试。")
                    .font(.system(size: 13))
                    .foregroundColor(SUBTITLE)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
    }

    // MARK: - 工具

    /// 点播放：统一入口，带日志（排查「点了没反应」用）。
    private func startPlay(line: CinemaLine, index: Int, detail: CinemaDetail) {
        if EdgeSwipeTapGuard.suppressed {
            AppLog.log("点播放被边缘手势防误触拦下（0.5s 内），忽略")
            return
        }
        AppLog.log("点播放 片=\(detail.title) 线路=\(line.name) 集索引=\(index)")
        guard let req = store.play(
            line: line,
            episodeIndex: index,
            title: detail.title,
            poster: detail.poster
        ) else {
            AppLog.log("  构造播放请求失败（索引越界？）")
            return
        }
        AppLog.log("  请求已构造，弹播放器")
        onPlay(req)
    }

    /// 当前选中的线路；越界时回落到第一条有剧集的。
    private func currentLine(_ detail: CinemaDetail) -> CinemaLine? {
        if selectedLineIndex >= 0, selectedLineIndex < detail.lines.count {
            let line = detail.lines[selectedLineIndex]
            if !line.episodes.isEmpty { return line }
        }
        return detail.firstLine
    }
}
