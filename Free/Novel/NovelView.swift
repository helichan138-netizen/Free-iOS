// NovelView.swift —— 小说分区原生界面（笔趣阁 / owlook小说 / 言情小说 / 笔趣阁1）。
// 顶栏照 FoodView：返回箭头 40x40 + 标题，右上角刷新和房子键；
// 房子键和顶栏返回都调 onHomeClick 回主页（在详情/阅读器态时返回键先退一层）。
// 视图三态全由 store 的状态驱动，不用 sheet（避免嵌套 present 的坑）：
//   阅读器（readingChapter != nil）→ 详情（selectedBook != nil）→ 首页/搜索。
// 小说专属色 MINT（SECTION_COLORS[2]，#34F5C5）；底色 BG。
import SwiftUI

private let NOVEL_ACCENT = SECTION_COLORS[2]

struct NovelView: View {
    @ObservedObject var store: NovelStore
    let onHomeClick: () -> Void
    /// 解析失败时“用网页版打开”走 App 内 WebView（父代理接线，不传则只显示 Safari）。
    let onOpenWeb: ((String) -> Void)?
    @Environment(\.openURL) private var openURL

    init(store: NovelStore, onHomeClick: @escaping () -> Void, onOpenWeb: ((String) -> Void)? = nil) {
        self.store = store
        self.onHomeClick = onHomeClick
        self.onOpenWeb = onOpenWeb
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if let chapter = store.readingChapter {
                readerView(chapter: chapter)
            } else if let book = store.selectedBook {
                detailView(book: book)
            } else {
                homeView
            }
        }
        .background(BG)
        .onAppear { store.ensureReady() }
    }

    // MARK: - 顶栏

    /// 标题：阅读器显示章节名，详情显示书名，首页显示“小说”。
    private var topTitle: String {
        if let chapter = store.readingChapter { return chapter.title }
        if let book = store.selectedBook { return book.title }
        return "小说"
    }

    private var topBar: some View {
        HStack {
            Button(action: backAction) {
                Image(systemName: "arrow.backward")
                    .font(.system(size: 20))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            Text(topTitle)
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(TEXT)
                .lineLimit(1)
            Spacer()
            Button(action: refreshAction) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 18))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            Button(action: onHomeClick) {
                Image(systemName: "house")
                    .font(.system(size: 18))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
    }

    /// 返回键：阅读器 → 回详情；详情 → 回首页；首页 → 回主页。
    private func backAction() {
        if store.readingChapter != nil {
            store.closeReader()
        } else if store.selectedBook != nil {
            store.closeDetail()
        } else {
            onHomeClick()
        }
    }

    /// 刷新键：阅读器重拉当前章；其他态走 store.refresh()。
    private func refreshAction() {
        if store.readingChapter != nil {
            if let idx = store.readingIndex { store.openChapter(index: idx) }
        } else {
            store.refresh()
        }
    }

    // MARK: - 首页

    private var homeView: some View {
        VStack(spacing: 0) {
            sourceSwitch
                .padding(.horizontal, 16)
                .padding(.top, 8)
            searchBar
                .padding(.horizontal, 16)
                .padding(.top, 10)
            homeContent
        }
    }

    /// 源切换：笔趣阁 / owlook小说 / 言情小说 / 笔趣阁1（选中态用小说薄荷色）。
    private var sourceSwitch: some View {
        HStack(spacing: 8) {
            ForEach(0..<NovelStore.sourceNames.count, id: \.self) { i in
                Button(action: { store.selectSource(i) }) {
                    Text(NovelStore.sourceNames[i])
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(store.selectedSource == i ? Color(hex: 0xFF05060F) : TEXT)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(store.selectedSource == i ? NOVEL_ACCENT : SURFACE)
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// 搜索框：回车或点“搜索”触发；有字时显示清除键；搜索态显示“取消”。
    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(SUBTITLE)
                TextField("搜书名，如：斗破苍穹", text: $store.searchQuery)
                    .foregroundColor(TEXT)
                    .submitLabel(.search)
                    .onSubmit { store.search(store.searchQuery) }
                if !store.searchQuery.isEmpty {
                    Button(action: { store.searchQuery = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(SUBTITLE)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(SURFACE)
            .cornerRadius(10)
            if store.isSearching {
                Button(action: { store.clearSearch() }) {
                    Text("取消")
                        .font(.system(size: 15))
                        .foregroundColor(NOVEL_ACCENT)
                }
                .buttonStyle(.plain)
            } else {
                Button(action: { store.search(store.searchQuery) }) {
                    Text("搜索")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Color(hex: 0xFF05060F))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(NOVEL_ACCENT)
                        .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var homeContent: some View {
        ScrollView {
            VStack(spacing: 12) {
                if store.isSearching {
                    searchContent
                } else if store.selectedSource == 0 {
                    shu9999HomeContent
                } else if store.selectedSource == 1 {
                    owlookHomeContent
                } else {
                    searchOnlyHomeContent
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
    }

    /// 搜索结果：加载中转圈；失败给错误 + 重试；有结果显示书单。
    private var searchContent: some View {
        Group {
            if store.searchLoading {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: NOVEL_ACCENT))
                    .padding(.top, 32)
            } else if let err = store.searchError {
                errorView(message: err, retry: { store.search(store.searchQuery) }, safariURL: nil)
            } else {
                ForEach(store.searchResults) { book in
                    bookRow(book)
                }
            }
        }
    }

    /// 笔趣阁首页：最近更新书单（分类 + 书名 + 最新章节）。
    private var shu9999HomeContent: some View {
        Group {
            if store.homeLoading && store.homeBooks.isEmpty {
                skeletonView
            } else if let err = store.homeError, store.homeBooks.isEmpty {
                errorView(message: err, retry: { store.refresh() }, safariURL: NovelStore.shu9999Host)
            } else {
                HStack {
                    Text("最近更新")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(TEXT)
                    Spacer()
                }
                ForEach(store.homeBooks) { book in
                    bookRow(book)
                }
                if store.homeLoading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: NOVEL_ACCENT))
                        .padding(.top, 8)
                }
            }
        }
    }

    /// owlook 首页：搜索排行热搜榜（点书名直接搜）+ 一句说明。
    private var owlookHomeContent: some View {
        Group {
            if store.homeLoading && store.hotSearches.isEmpty {
                skeletonView
            } else if let err = store.homeError, store.hotSearches.isEmpty {
                errorView(message: err, retry: { store.refresh() }, safariURL: NovelStore.owlookHost)
            } else {
                Text("owlook 是小说搜索引擎：输入书名搜索，全网找书；下面是大家正在搜的热书，点一下直接搜。")
                    .font(.system(size: 13))
                    .foregroundColor(SUBTITLE)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(Array(store.hotSearches.enumerated()), id: \.offset) { rank, title in
                    Button(action: { store.search(title) }) {
                        HStack {
                            Text("\(rank + 1)")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(rank < 3 ? NOVEL_ACCENT : SUBTITLE)
                                .frame(width: 24, alignment: .leading)
                            Text(title)
                                .font(.system(size: 16))
                                .foregroundColor(TEXT)
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13))
                                .foregroundColor(SUBTITLE)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .background(CARD_BG)
                        .cornerRadius(12)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// 言情小说 / 笔趣阁1 首页：没有榜单，搜索是主入口。
    private var searchOnlyHomeContent: some View {
        Group {
            Text("\(NovelStore.sourceNames[store.selectedSource])没有首页榜单：上方输入书名搜索。")
                .font(.system(size: 13))
                .foregroundColor(SUBTITLE)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 加载骨架：转圈 + 6 条灰色占位行。
    private var skeletonView: some View {
        VStack(spacing: 12) {
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: NOVEL_ACCENT))
                .padding(.top, 16)
            ForEach(0..<6, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 12)
                    .fill(CARD_BG)
                    .frame(height: 76)
            }
        }
    }

    /// 书行：封面（有图显示图，没图显示书名首字）+ 书名/作者/最新章节/分类。
    private func bookRow(_ book: NovelBook) -> some View {
        Button(action: { if EdgeSwipeTapGuard.suppressed { return }; store.openBook(book) }) {
            HStack(alignment: .top, spacing: 12) {
                bookCover(book, width: 52, height: 70)
                VStack(alignment: .leading, spacing: 4) {
                    Text(book.title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(TEXT)
                        .lineLimit(1)
                    if !book.author.isEmpty {
                        Text(book.author)
                            .font(.system(size: 13))
                            .foregroundColor(SUBTITLE)
                            .lineLimit(1)
                    }
                    if let latest = book.latestChapter {
                        Text("最新：" + latest)
                            .font(.system(size: 13))
                            .foregroundColor(SUBTITLE)
                            .lineLimit(1)
                    }
                    if let category = book.category {
                        Text(category)
                            .font(.system(size: 12))
                            .foregroundColor(NOVEL_ACCENT)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13))
                    .foregroundColor(SUBTITLE)
                    .padding(.top, 6)
            }
            .padding(12)
            .background(CARD_BG)
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }

    /// 封面：有封面 URL 时 AsyncImage 加载（失败自动回首字占位），没图直接首字占位。
    private func bookCover(_ book: NovelBook, width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(SURFACE)
            Text(String(book.title.prefix(1)))
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(NOVEL_ACCENT)
            if let cover = book.coverURL, let url = URL(string: cover) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color.clear
                    }
                }
                .frame(width: width, height: height)
                .clipped()
                .cornerRadius(6)
            }
        }
        .frame(width: width, height: height)
        .cornerRadius(6)
    }

    /// 错误态：提示 + 重试 + 可选的“在 Safari 中打开”。
    private func errorView(message: String, retry: @escaping () -> Void, safariURL: String?) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 36))
                .foregroundColor(AMBER)
            Text(message)
                .font(.system(size: 15))
                .foregroundColor(TEXT)
                .multilineTextAlignment(.center)
            Button(action: retry) {
                Text("重试")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Color(hex: 0xFF05060F))
                    .padding(.horizontal, 24)
                    .padding(.vertical, 10)
                    .background(NOVEL_ACCENT)
                    .cornerRadius(8)
            }
            .buttonStyle(.plain)
            if let safariURL = safariURL, let url = URL(string: safariURL) {
                Button(action: { openURL(url) }) {
                    Text("在 Safari 中打开")
                        .font(.system(size: 14))
                        .foregroundColor(NOVEL_ACCENT)
                }
                .buttonStyle(.plain)
            }
            if let onOpenWeb = onOpenWeb, let safariURL = safariURL {
                Button(action: { onOpenWeb(safariURL) }) {
                    Text("用网页版打开")
                        .font(.system(size: 14))
                        .foregroundColor(NOVEL_ACCENT)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(24)
    }

    // MARK: - 详情（章节列表）

    private func detailView(book: NovelBook) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                detailHeader(book: book)
                chapterToolbar(book: book)
                if store.detailLoading && store.detailChapters.isEmpty {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: NOVEL_ACCENT))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 24)
                } else if let err = store.detailError, store.detailChapters.isEmpty {
                    errorView(message: err, retry: { store.openBook(book, forceRefresh: true) }, safariURL: book.detailURL)
                        .frame(maxWidth: .infinity)
                } else {
                    chapterList(book)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
    }

    /// 详情头：封面 + 书名/作者/分类/章节数/最新章节/点击 + 简介 + 继续阅读。
    private func detailHeader(book: NovelBook) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                bookCover(book, width: 75, height: 100)
                VStack(alignment: .leading, spacing: 5) {
                    Text(book.title)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundColor(TEXT)
                        .lineLimit(2)
                    if !book.author.isEmpty {
                        Text("作者：" + book.author)
                            .font(.system(size: 14))
                            .foregroundColor(SUBTITLE)
                    }
                    if let category = book.category {
                        Text("分类：" + category)
                            .font(.system(size: 13))
                            .foregroundColor(SUBTITLE)
                    }
                    if let count = book.chapterCount {
                        Text("共 \(count) 章")
                            .font(.system(size: 13))
                            .foregroundColor(SUBTITLE)
                    }
                    if let latest = book.latestChapter {
                        Text("最新：" + latest)
                            .font(.system(size: 13))
                            .foregroundColor(SUBTITLE)
                            .lineLimit(1)
                    }
                    if let hot = book.hot {
                        Text(hot)
                            .font(.system(size: 13))
                            .foregroundColor(SUBTITLE)
                    }
                }
            }
            if let intro = book.intro, !intro.isEmpty {
                Text(intro)
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
                    .lineLimit(4)
            }
            HStack(spacing: 10) {
                Button(action: { continueReading(book: book) }) {
                    Text(continueReadingLabel(book: book))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Color(hex: 0xFF05060F))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(NOVEL_ACCENT)
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
                if let url = URL(string: book.detailURL) {
                    Button(action: { openURL(url) }) {
                        Text("在 Safari 中打开")
                            .font(.system(size: 14))
                            .foregroundColor(NOVEL_ACCENT)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(NOVEL_ACCENT, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// “继续阅读”文案：读过显示“继续阅读 第 X 章”，没读过显示“开始阅读”。
    private func continueReadingLabel(book: NovelBook) -> String {
        let progress = store.readProgress(bookId: book.id)
        if progress >= 0 {
            return "继续阅读 第 \(progress + 1) 章"
        }
        return "开始阅读"
    }

    /// 继续阅读：打开上次读到的章节（没读过从第 1 章开始；章节还没拉到时不动作）。
    private func continueReading(book: NovelBook) {
        let progress = store.readProgress(bookId: book.id)
        if progress >= 0 && progress < store.detailChapters.count {
            store.openChapter(index: progress)
        } else if !store.detailChapters.isEmpty {
            store.openChapter(index: 0)
        }
    }

    /// 章节工具条：共几章 + 已读到第几章 + 正序/倒序切换。
    private func chapterToolbar(book: NovelBook) -> some View {
        let progress = store.readProgress(bookId: book.id)
        return HStack {
            Text("共 \(store.detailChapters.count) 章")
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(TEXT)
            if progress >= 0 {
                Text("已读到第 \(progress + 1) 章")
                    .font(.system(size: 13))
                    .foregroundColor(NOVEL_ACCENT)
            }
            Spacer()
            Button(action: { store.chaptersReversed.toggle() }) {
                Text(store.chaptersReversed ? "正序" : "倒序")
                    .font(.system(size: 14))
                    .foregroundColor(NOVEL_ACCENT)
            }
            .buttonStyle(.plain)
        }
    }

    private func chapterList(_ book: NovelBook) -> some View {
        let progress = store.readProgress(bookId: book.id)
        return LazyVStack(spacing: 0) {
            ForEach(store.orderedChapters) { chapter in
                chapterRow(chapter: chapter, progress: progress)
                Divider().background(BORDER)
            }
        }
    }

    /// 章节行：标题 + 字数；读过的打勾，正在读的高亮“读到这里”。
    /// 点按时按 id 换算回正序序号再打开（倒序显示时序号是反的）。
    private func chapterRow(chapter: NovelChapter, progress: Int) -> some View {
        let isCurrent = chapter.index == progress
        let isRead = chapter.index < progress
        return Button(action: {
            if let idx = store.detailChapters.firstIndex(where: { $0.id == chapter.id }) {
                store.openChapter(index: idx)
            }
        }) {
            HStack {
                Text(chapter.title)
                    .font(.system(size: 15))
                    .foregroundColor(isCurrent ? NOVEL_ACCENT : TEXT)
                    .lineLimit(1)
                Spacer()
                if isCurrent {
                    Text("读到这里")
                        .font(.system(size: 12))
                        .foregroundColor(NOVEL_ACCENT)
                } else if isRead {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12))
                        .foregroundColor(SUBTITLE)
                }
                if let len = chapter.length {
                    Text("\(len)字")
                        .font(.system(size: 12))
                        .foregroundColor(SUBTITLE)
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 4)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 阅读器

    private func readerView(chapter: NovelChapter) -> some View {
        VStack(spacing: 0) {
            if store.readingLoading && store.readingParagraphs.isEmpty {
                ProgressView("正在加载正文…")
                    .progressViewStyle(CircularProgressViewStyle(tint: NOVEL_ACCENT))
                    .padding(.top, 48)
                Spacer()
            } else if let err = store.readingError, store.readingParagraphs.isEmpty {
                errorView(message: err, retry: {
                    if let idx = store.readingIndex { store.openChapter(index: idx) }
                }, safariURL: chapter.url)
                Spacer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(chapter.title)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(TEXT)
                        // 按序号做 id：正文里可能有重复段落，用段落本身做 id 会撞车。
                        ForEach(Array(store.readingParagraphs.enumerated()), id: \.offset) { _, para in
                            Text(para)
                                .font(.system(size: store.readerFontSize))
                                .lineSpacing(store.readerLineSpacing)
                                .foregroundColor(TEXT)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }
                .textSelection(.enabled)
                readerBottomBar
            }
        }
    }

    /// 阅读器底栏：上一章 / 字号三档切换 / 下一章（到头时置灰）。
    private var readerBottomBar: some View {
        HStack(spacing: 0) {
            Button(action: { store.prevChapter() }) {
                Text("上一章")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(canPrevChapter ? NOVEL_ACCENT : SUBTITLE)
            }
            .buttonStyle(.plain)
            .disabled(!canPrevChapter)
            Spacer()
            Button(action: { store.setFontSizeIndex((store.fontSizeIndex + 1) % 3) }) {
                Text("字号·" + ["小", "中", "大"][store.fontSizeIndex])
                    .font(.system(size: 15))
                    .foregroundColor(TEXT)
            }
            .buttonStyle(.plain)
            Spacer()
            Button(action: { store.nextChapter() }) {
                Text("下一章")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(canNextChapter ? NOVEL_ACCENT : SUBTITLE)
            }
            .buttonStyle(.plain)
            .disabled(!canNextChapter)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(SURFACE)
    }

    private var canPrevChapter: Bool {
        guard let idx = store.readingIndex else { return false }
        return idx > 0
    }

    private var canNextChapter: Bool {
        guard let idx = store.readingIndex else { return false }
        return idx + 1 < store.detailChapters.count
    }
}
