// LearnView.swift —— 学习分区原生界面（今日 / 单词 / 听力 / 翻译 / 我的）。
// 参考多邻国（打卡/连胜/每日目标）、不背单词（卡片背词 + 艾宾浩斯复习）、
// 每日英语听力（精听：变速、AB 循环、点句子跟读）、苹果翻译（语言下拉 + 互译）。
// 全部免费、无账号；进度存本地。
import SwiftUI
import UIKit

private let LEARN_ACCENT = Color(hex: 0xFF7DD3FC)

/// 收起键盘（点空白处 / 点翻译时调用）。全 App 共用（音乐搜索也用它）。
func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

struct LearnView: View {
    @ObservedObject var store: LearnStore
    let onHomeClick: () -> Void

    private let tabs = ["今日", "单词", "听力", "翻译", "日常英语", "我的"]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(tabs.indices, id: \.self) { i in
                    Button {
                        store.selectedTab = i
                    } label: {
                        VStack(spacing: 6) {
                            Text(tabs[i])
                                .font(.display(15))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .foregroundColor(store.selectedTab == i ? LEARN_ACCENT : SUBTITLE)
                            Rectangle()
                                .fill(store.selectedTab == i ? LEARN_ACCENT : Color.clear)
                                .frame(height: 2)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .background(BG)

            switch store.selectedTab {
            case 0: TodayTab(store: store)
            case 1: WordTab(store: store)
            case 2: ListeningTab(store: store)
            case 3: TranslateTab(store: store)
            case 4: EslTab(store: store)
            default: MyTab(store: store)
            }
        }
        .background(BG)
        .onAppear { store.ensureLoaded() }
    }
}

// MARK: - 小组件

private struct LearnCard<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CARD_BG)
            .cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(BORDER, lineWidth: 1))
    }
}

private struct LearnPrimaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.display(16))
                .foregroundColor(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(LEARN_ACCENT)
                .cornerRadius(12)
        }
    }
}

private func fmtTime(_ seconds: Double) -> String {
    guard seconds.isFinite && seconds >= 0 else { return "0:00" }
    let total = Int(seconds)
    return String(format: "%d:%02d", total / 60, total % 60)
}

// MARK: - 今日

private struct TodayTab: View {
    @ObservedObject var store: LearnStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                LearnCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("今日打卡")
                                .font(.display(18))
                                .foregroundColor(TEXT)
                            Spacer()
                            Text("🔥 连续 \(store.streak) 天")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.orange)
                        }
                        Text(LearnStore.dayString())
                            .font(.system(size: 13))
                            .foregroundColor(SUBTITLE)
                        if store.todayGoalDone {
                            Text("今日目标已完成 ✓ 明天继续保持")
                                .font(.system(size: 15))
                                .foregroundColor(LEARN_ACCENT)
                        } else {
                            Text("今日目标：10 个词 + 1 次听力 + 1 次测验")
                                .font(.system(size: 15))
                                .foregroundColor(SUBTITLE)
                        }
                    }
                }

                LearnCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("今日进度")
                            .font(.display(16))
                            .foregroundColor(TEXT)
                        GoalRow(label: "单词", done: store.learnedToday.count, total: LearnStore.dailyGoalWords, doneFlag: store.learnedToday.count >= LearnStore.dailyGoalWords)
                        GoalRow(label: "听力", done: store.listenedToday ? 1 : 0, total: 1, doneFlag: store.listenedToday)
                        GoalRow(label: "测验", done: store.quizDoneToday ? 1 : 0, total: 1, doneFlag: store.quizDoneToday)
                    }
                }

                // 每日一句：每天换一句，点一下去翻译页翻这句。
                let sentence = LearnStore.dailySentence()
                Button {
                    store.selectedTab = 3
                } label: {
                    LearnCard {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("每日一句")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(SUBTITLE)
                            Text(sentence.en)
                                .font(.system(size: 15))
                                .foregroundColor(TEXT)
                            Text(sentence.zh)
                                .font(.system(size: 13))
                                .foregroundColor(SUBTITLE)
                        }
                    }
                }

                // 今日单词预览：10 个词点一下跳到单词页对应位置。
                if !store.todayQueue.isEmpty {
                    LearnCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("今日单词 · \(store.todayQueue.count) 个")
                                .font(.display(16))
                                .foregroundColor(TEXT)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Array(store.todayQueue.enumerated()), id: \.offset) { idx, w in
                                        Button {
                                            store.jumpToTodayWord(idx)
                                        } label: {
                                            Text((store.learnedToday.contains(w.word) ? "✓ " : "") + w.word)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundColor(idx == store.todayIndex ? .black : TEXT)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .background(idx == store.todayIndex ? LEARN_ACCENT : SURFACE)
                                                .cornerRadius(14)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                if store.dueCount > 0 {
                    LearnCard {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("待复习 \(store.dueCount) 个词")
                                    .font(.display(16))
                                    .foregroundColor(TEXT)
                                Text("按艾宾浩斯曲线，该复习了")
                                    .font(.system(size: 13))
                                    .foregroundColor(SUBTITLE)
                            }
                            Spacer()
                            Button("去复习") {
                                store.wordMode = 1
                                store.selectedTab = 1
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(LEARN_ACCENT)
                        }
                    }
                }

                LearnPrimaryButton(title: "开始今日学习") {
                    store.wordMode = 0
                    store.selectedTab = 1
                }
            }
            .padding(16)
        }
    }
}

private struct GoalRow: View {
    let label: String
    let done: Int
    let total: Int
    let doneFlag: Bool

    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 15))
                .foregroundColor(TEXT)
            ProgressView(value: Double(done), total: Double(max(total, 1)))
                .tint(LEARN_ACCENT)
            Text(doneFlag ? "✓" : "\(done)/\(total)")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(doneFlag ? LEARN_ACCENT : SUBTITLE)
                .frame(width: 44, alignment: .trailing)
        }
    }
}

// MARK: - 单词

private struct WordTab: View {
    @ObservedObject var store: LearnStore
    @State private var revealed = false
    @State private var showQuiz = false
    @State private var detailWord: LearnWord?

    private let modes = ["今日新词", "复习", "生词本"]

    /// 背词走 store 里的队列：点“认识/不认识”队列明确往前走，计数器跟着动。
    /// 旧写法用 cardIndex 但从来没 +1，计数永远停在 1/10。
    private var list: [LearnWord] {
        switch store.wordMode {
        case 1: return store.reviewQueue
        case 2: return store.unknownWordList
        default: return store.todayQueue
        }
    }

    private var queueIndex: Int {
        store.wordMode == 1 ? store.reviewIndex : store.todayIndex
    }

    private var current: LearnWord? {
        let l = list
        guard !l.isEmpty else { return nil }
        guard queueIndex < l.count else { return nil }
        return l[queueIndex]
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(modes.indices, id: \.self) { i in
                    Button {
                        store.wordMode = i
                        revealed = false
                    } label: {
                        Text(modes[i])
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(store.wordMode == i ? .black : SUBTITLE)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(store.wordMode == i ? LEARN_ACCENT : SURFACE)
                            .cornerRadius(16)
                    }
                }
                Spacer()
                if store.wordMode != 2 {
                    Button("测验") { showQuiz = true }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(LEARN_ACCENT)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            // 计数头行：固定在卡片上方，不跟卡片一起滚，位置不再错位。
            if store.wordMode != 2, !list.isEmpty {
                HStack(spacing: 8) {
                    Text("第 \(min(queueIndex + 1, list.count)) / \(list.count) 个")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(TEXT)
                    ProgressView(value: Double(min(queueIndex, list.count)), total: Double(max(list.count, 1)))
                        .tint(LEARN_ACCENT)
                    Text("\(min(queueIndex, list.count))/\(list.count)")
                        .font(.system(size: 12))
                        .foregroundColor(SUBTITLE)
                }
                .padding(.horizontal, 16)
                .padding(.top, 2)
                .padding(.bottom, 8)
            }

            if store.wordMode == 2 {
                // 生词本：列表，点开看详情。
                // LazyVStack：生词本可能几百条，VStack 会一次全建出来。
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if list.isEmpty {
                            Text("生词本还是空的\n背词时点“不认识”，词会自动进来")
                                .font(.system(size: 15))
                                .foregroundColor(SUBTITLE)
                                .multilineTextAlignment(.center)
                                .padding(.top, 40)
                        } else {
                            ForEach(list) { w in
                                Button { detailWord = w } label: {
                                    HStack {
                                        Text(w.word)
                                            .font(.display(16))
                                            .foregroundColor(TEXT)
                                        Spacer()
                                        Text(w.gloss)
                                            .font(.system(size: 13))
                                            .foregroundColor(SUBTITLE)
                                            .lineLimit(1)
                                    }
                                    .padding(14)
                                    .background(CARD_BG)
                                    .cornerRadius(12)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            } else if let word = current {
                ScrollView {
                    VStack(spacing: 16) {
                        LearnCard {
                            VStack(alignment: .leading, spacing: 14) {
                                HStack(alignment: .top) {
                                    Text(word.word)
                                        .font(.display(34))
                                        .foregroundColor(TEXT)
                                    Spacer()
                                    Button {
                                        store.speak(word.word)
                                    } label: {
                                        Text("🔊")
                                            .font(.system(size: 22))
                                            .frame(width: 44, height: 44)
                                            .background(SURFACE)
                                            .cornerRadius(22)
                                    }
                                }
                                if !word.phonetic.isEmpty {
                                    Text("/\(word.phonetic)/")
                                        .font(.system(size: 15))
                                        .foregroundColor(SUBTITLE)
                                }
                                if revealed {
                                    Text(word.gloss)
                                        .font(.system(size: 17))
                                        .foregroundColor(TEXT)
                                    if !word.example.isEmpty {
                                        Text(word.example)
                                            .font(.system(size: 14))
                                            .foregroundColor(SUBTITLE)
                                            .italic()
                                    }
                                } else {
                                    Button("看释义") { revealed = true }
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(LEARN_ACCENT)
                                }
                            }
                        }
                        HStack(spacing: 12) {
                            Button {
                                if store.wordMode == 1 {
                                    store.markReviewWord(word.word, known: false)
                                } else {
                                    store.markTodayWord(word.word, known: false)
                                }
                                revealed = false
                            } label: {
                                Text("不认识")
                                    .font(.display(16))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(Color(hex: 0xFFE11D48))
                                    .cornerRadius(12)
                            }
                            Button {
                                if store.wordMode == 1 {
                                    store.markReviewWord(word.word, known: true)
                                } else {
                                    store.markTodayWord(word.word, known: true)
                                }
                                revealed = false
                            } label: {
                                Text("认识")
                                    .font(.display(16))
                                    .foregroundColor(.black)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(LEARN_ACCENT)
                                    .cornerRadius(12)
                            }
                        }
                        Text("认识：下次复习推后；不认识：明天再见，进生词本")
                            .font(.system(size: 12))
                            .foregroundColor(SUBTITLE)
                            .multilineTextAlignment(.center)
                        // 今日词单：点一下跳到对应位置，学过的打 ✓。
                        if store.wordMode == 0, !store.todayQueue.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("今日词单")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(SUBTITLE)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(Array(store.todayQueue.enumerated()), id: \.offset) { idx, w in
                                            Button {
                                                store.todayIndex = idx
                                                revealed = false
                                            } label: {
                                                Text((store.learnedToday.contains(w.word) ? "✓ " : "") + w.word)
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundColor(idx == queueIndex ? .black : TEXT)
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 6)
                                                    .background(idx == queueIndex ? LEARN_ACCENT : SURFACE)
                                                    .cornerRadius(14)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            } else {
                ScrollView {
                    VStack(spacing: 14) {
                        Text(store.wordMode == 1 ? "没有到期要复习的词 ✓" : "今日单词学完啦 ✓")
                            .font(.display(18))
                            .foregroundColor(TEXT)
                            .padding(.top, 40)
                        Text(store.wordMode == 1 ? "艾宾浩斯曲线说你今天不用复习" : "10 个词都过了一遍，记得去测验巩固一下")
                            .font(.system(size: 14))
                            .foregroundColor(SUBTITLE)
                        LearnPrimaryButton(title: "去测验") { showQuiz = true }
                            .padding(.horizontal, 16)
                        // 词单：学完后列出来，点开看详情。
                        if !list.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(store.wordMode == 1 ? "复习词单" : "今日词单")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(SUBTITLE)
                                ForEach(list) { w in
                                    Button { detailWord = w } label: {
                                        HStack {
                                            Text(w.word)
                                                .font(.display(16))
                                                .foregroundColor(TEXT)
                                            Spacer()
                                            Text(w.gloss)
                                                .font(.system(size: 13))
                                                .foregroundColor(SUBTITLE)
                                                .lineLimit(1)
                                        }
                                        .padding(14)
                                        .background(CARD_BG)
                                        .cornerRadius(12)
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 16)
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showQuiz) {
            QuizView(store: store)
        }
        .sheet(item: $detailWord) { w in
            WordDetailSheet(word: w, store: store)
        }
    }
}

private struct WordDetailSheet: View {
    let word: LearnWord
    @ObservedObject var store: LearnStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(word.word)
                        .font(.display(28))
                        .foregroundColor(TEXT)
                    Button { store.speak(word.word) } label: {
                        Text("🔊").font(.system(size: 20))
                    }
                    Spacer()
                }
                if !word.phonetic.isEmpty {
                    Text("/\(word.phonetic)/")
                        .font(.system(size: 15))
                        .foregroundColor(SUBTITLE)
                }
                Text(word.gloss)
                    .font(.system(size: 17))
                    .foregroundColor(TEXT)
                if !word.example.isEmpty {
                    Text(word.example)
                        .font(.system(size: 14))
                        .foregroundColor(SUBTITLE)
                        .italic()
                }
                Spacer()
            }
            .padding(20)
            .background(BG)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 测验

private struct QuizView: View {
    @ObservedObject var store: LearnStore
    @Environment(\.dismiss) private var dismiss
    @State private var questions: [(word: LearnWord, options: [String], correct: Int)] = []
    @State private var index = 0
    @State private var picked: Int?
    @State private var score = 0
    @State private var finished = false

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                if questions.isEmpty {
                    Text("今天还没学词，先去背几个再来测验")
                        .font(.system(size: 15))
                        .foregroundColor(SUBTITLE)
                        .padding(.top, 40)
                } else if finished {
                    Text("测验完成")
                        .font(.display(22))
                        .foregroundColor(TEXT)
                        .padding(.top, 40)
                    Text("答对 \(score) / \(questions.count) 个")
                        .font(.system(size: 18))
                        .foregroundColor(LEARN_ACCENT)
                    Text(score == questions.count ? "满分，太厉害了" : score * 2 >= questions.count ? "不错，错的词明天会再出现" : "多复习几遍，明天再来一次")
                        .font(.system(size: 14))
                        .foregroundColor(SUBTITLE)
                    LearnPrimaryButton(title: "完成") { dismiss() }
                        .padding(.horizontal, 16)
                } else {
                    let q = questions[index]
                    Text("第 \(index + 1) / \(questions.count) 题")
                        .font(.system(size: 13))
                        .foregroundColor(SUBTITLE)
                    HStack {
                        Text(q.word.word)
                            .font(.display(30))
                            .foregroundColor(TEXT)
                        Button { store.speak(q.word.word) } label: {
                            Text("🔊").font(.system(size: 20))
                        }
                        Spacer()
                    }
                    ForEach(q.options.indices, id: \.self) { i in
                        Button {
                            guard picked == nil else { return }
                            picked = i
                            if i == q.correct {
                                score += 1
                            }
                        } label: {
                            HStack {
                                Text(q.options[i])
                                    .font(.system(size: 15))
                                    .foregroundColor(picked == nil ? TEXT : (i == q.correct ? .white : (i == picked ? .white : TEXT)))
                                    .lineLimit(2)
                                Spacer()
                            }
                            .padding(14)
                            .background(
                                picked == nil ? CARD_BG
                                    : i == q.correct ? Color(hex: 0xFF34D399)
                                    : i == picked ? Color(hex: 0xFFE11D48)
                                    : CARD_BG
                            )
                            .cornerRadius(12)
                        }
                    }
                    if picked != nil {
                        LearnPrimaryButton(title: index + 1 == questions.count ? "看结果" : "下一题") {
                            if index + 1 == questions.count {
                                finished = true
                                store.markQuizDone()
                            } else {
                                index += 1
                                picked = nil
                            }
                        }
                        .padding(.horizontal, 0)
                    }
                    Spacer()
                }
            }
            .padding(16)
            .background(BG)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear { buildQuestions() }
        }
    }

    private func buildQuestions() {
        // 题库：今天实际学过的词（learnedToday）最优先，不够用今日队列、
        // 复习队列补，最多 10 题；选项 = 正确释义 + 3 个随机词的释义。
        // 注意不能用 todayWords：学完后 rebuildPlan 会把它重算成下一批新词，
        // 测的就不是今天学的了（用户报：学习的和测验的不是同一套）。
        var seen = Set<String>()
        var pool: [LearnWord] = []
        for w in store.words where store.learnedToday.contains(w.word) {
            if seen.insert(w.word).inserted { pool.append(w) }
        }
        for w in store.todayQueue where pool.count < 10 {
            if seen.insert(w.word).inserted { pool.append(w) }
        }
        for w in store.reviewQueue where pool.count < 10 {
            if seen.insert(w.word).inserted { pool.append(w) }
        }
        pool.shuffle()
        var qs: [(word: LearnWord, options: [String], correct: Int)] = []
        for w in pool.prefix(10) {
            var others = store.words.filter { $0.word != w.word }.shuffled().prefix(3).map { $0.gloss }
            others.append(w.gloss)
            others.shuffle()
            let correct = others.firstIndex(of: w.gloss) ?? 0
            qs.append((word: w, options: Array(others), correct: correct))
        }
        questions = qs
    }
}

// MARK: - 听力

private struct ListeningTab: View {
    @ObservedObject var store: LearnStore

    var body: some View {
        VStack(spacing: 0) {
            // 播放器卡（新概念、ESL Lab 共用：读 currentEpisode + subtitleSegments）。
            if let ep = store.currentEpisode {
                PlayerCard(store: store, episode: ep)
            }

            nceSection
            Spacer()
        }
        .onAppear {
            store.ensureNceReady()
        }
    }

    // MARK: 新概念英语区
    private var nceSection: some View {
        VStack(spacing: 0) {
            // 口音切换：美音 / 英音。
            HStack(spacing: 8) {
                ForEach([(0, "美音"), (1, "英音")], id: \.0) { value, label in
                    Button(label) { store.selectNceAccent(value) }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(store.nceAccent == value ? .black : TEXT)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(store.nceAccent == value ? LEARN_ACCENT : SURFACE)
                        .cornerRadius(10)
                }
                Text("课本原文 + 译文，带精确时间戳")
                    .font(.system(size: 12))
                    .foregroundColor(SUBTITLE)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            // 册横向选择。
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(store.nceBooks, id: \.self) { book in
                        Button {
                            store.selectNceBook(book)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(book)
                                    .font(.system(size: 13, weight: .semibold))
                                Text(nceBookLevel(book))
                                    .font(.system(size: 11))
                            }
                            .foregroundColor(store.selectedNceBook == book ? .black : TEXT)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(store.selectedNceBook == book ? LEARN_ACCENT : SURFACE)
                            .cornerRadius(12)
                        }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 10)

            if store.nceLoading {
                ProgressView("正在加载新概念目录…")
                    .padding(.top, 30)
            } else if let err = store.nceError {
                VStack(spacing: 12) {
                    Text(err)
                        .font(.system(size: 14))
                        .foregroundColor(SUBTITLE)
                        .multilineTextAlignment(.center)
                    Button("重试") { store.ensureNceReady() }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(LEARN_ACCENT)
                }
                .padding(.top, 30)
                .padding(.horizontal, 24)
            } else if store.nceLessons.isEmpty {
                Text("选一册，看看这册有什么课")
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
                    .padding(.top, 30)
            } else {
                // 新概念课列表：每册约 70 课，VStack 一次全建出来会掉帧，改懒加载。
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(store.nceLessons) { lesson in
                            Button { store.playNceLesson(lesson) } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Text(store.currentEpisode?.id == lesson.id && store.isPlaying ? "⏸" : "▶️")
                                        .font(.system(size: 15))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(lesson.title)
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundColor(store.currentEpisode?.id == lesson.id ? LEARN_ACCENT : TEXT)
                                            .lineLimit(2)
                                        Text("第 \(lesson.lessonLabel) 课")
                                            .font(.system(size: 12))
                                            .foregroundColor(SUBTITLE)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                            }
                            .buttonStyle(.plain)
                            .contentShape(Rectangle())
                            Divider().background(BORDER)
                        }
                    }
                    .padding(.bottom, 16)
                }
            }
        }
    }

    private func nceBookLevel(_ book: String) -> String {
        switch book {
        case "NCE1": return "入门 · 零基础"
        case "NCE2": return "初级 · 实践"
        case "NCE3": return "中级 · 提高"
        case "NCE4": return "高级 · 流利"
        default: return ""
        }
    }
}

// MARK: - 播放器卡（听力 / 日常英语共用）
// 从 ListeningTab 里抽出来：读 currentEpisode + subtitleSegments；
// ESL Lab 也用它（对话原文走 ep.sentences 兜底，按句子跳大概位置）。
private struct PlayerCard: View {
    @ObservedObject var store: LearnStore
    let episode: ListenEpisode
    @State private var sliderValue: Double = 0
    @State private var dragging = false
    private let rates = [0.5, 0.75, 1.0, 1.25, 1.5]

    var body: some View {
        // 对话句子走 store 的缓存：episode.sentences 是全量扫 transcript 的
        // 计算属性，body 每 0.5 秒 tick 求值一次时每次都重算。
        let sentences = store.sentences(for: episode)
    VStack(alignment: .leading, spacing: 10) {
        Text(episode.title)
            .font(.system(size: 15, weight: .semibold))
            .foregroundColor(TEXT)
            .lineLimit(2)
        if store.isResolvingAudio {
            Text("正在取音频…")
                .font(.system(size: 13))
                .foregroundColor(SUBTITLE)
        }
        if let aerr = store.audioError {
            Text(aerr)
                .font(.system(size: 13))
                .foregroundColor(Color(hex: 0xFFE11D48))
        }
        HStack(spacing: 16) {
            Button { store.togglePlay() } label: {
                Text(store.isPlaying ? "⏸ 暂停" : "▶️ 播放")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(LEARN_ACCENT)
                    .cornerRadius(20)
            }
            Text("\(fmtTime(store.currentTime)) / \(fmtTime(store.duration))")
                .font(.system(size: 13))
                .foregroundColor(SUBTITLE)
            Spacer()
            Button("AB 循环") { store.toggleLoopPoint() }
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor((store.loopA != nil) ? LEARN_ACCENT : SUBTITLE)
        }
        Slider(
            value: Binding(
                get: { dragging ? sliderValue : store.currentTime },
                set: { sliderValue = $0 }
            ),
            in: 0...max(store.duration, 1),
            onEditingChanged: { editing in
                dragging = editing
                if !editing { store.seek(to: sliderValue) }
            }
        )
        .tint(LEARN_ACCENT)
        .onChange(of: store.currentTime) { newValue in
            if !dragging { sliderValue = newValue }
        }
        HStack(spacing: 8) {
            Text("倍速")
                .font(.system(size: 13))
                .foregroundColor(SUBTITLE)
            ForEach(rates, id: \.self) { r in
                Button("\(r == 1.0 ? "1" : String(format: "%g", r))x") {
                    store.setRate(r)
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(store.playbackRate == r ? .black : SUBTITLE)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(store.playbackRate == r ? LEARN_ACCENT : SURFACE)
                .cornerRadius(12)
            }
            Spacer()
            if let a = store.loopA {
                Text(store.loopB == nil ? "A: \(fmtTime(a))…" : "循环 \(fmtTime(a))–\(fmtTime(store.loopB!))")
                    .font(.system(size: 12))
                    .foregroundColor(LEARN_ACCENT)
            }
        }
        // 双语字幕：新概念 LRC 课本原文 + 译文，逐句对照；点句子跳到那句开头。
        // 显示模式：英文 / 双语 / 中文（仿 NCE-Flow 三态切换）。
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("双语字幕")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(SUBTITLE)
                Spacer()
                ForEach([("英文", 0), ("双语", 1), ("中文", 2)], id: \.1) { label, mode in
                    Button(label) { store.setSubtitleMode(mode) }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(store.subtitleMode == mode ? .black : SUBTITLE)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(store.subtitleMode == mode ? LEARN_ACCENT : SURFACE)
                        .cornerRadius(10)
                }
            }
            if store.subtitleLoading {
                Text("正在取字幕（课本 LRC，马上就好）…")
                    .font(.system(size: 13))
                    .foregroundColor(SUBTITLE)
            } else if let serr = store.subtitleError {
                Text(serr)
                    .font(.system(size: 13))
                    .foregroundColor(Color(hex: 0xFFE11D48))
            } else if !store.subtitleSegments.isEmpty {
                Text("点句子跳到那句开头（课本原文 + 译文，时间精确）")
                    .font(.system(size: 12))
                    .foregroundColor(SUBTITLE)
                // currentSubtitleIndex 是线性扫分段的计算属性：原来在 ForEach
                // 每行里各调一次（行数×段数），提到外面一次算好再比。
                // LazyVStack：字幕几十行，一次全建出来会掉帧。
                let currentIdx = store.currentSubtitleIndex
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(store.subtitleSegments.enumerated()), id: \.offset) { idx, seg in
                            Button {
                                store.seekToSubtitle(idx)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    if store.subtitleMode != 2 {
                                        Text(seg.text)
                                            .font(.system(size: 14))
                                            .foregroundColor(TEXT)
                                            .multilineTextAlignment(.leading)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    if store.subtitleMode != 0, let zh = seg.zh {
                                        Text(zh)
                                            .font(.system(size: 13))
                                            .foregroundColor(SUBTITLE)
                                            .multilineTextAlignment(.leading)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(currentIdx == idx ? LEARN_ACCENT.opacity(0.18) : Color.clear)
                                .cornerRadius(8)
                            }
                        }
                    }
                }
                // 固定高度：maxHeight 会让 ScrollView 在这层嵌套布局里缩到 0，
                // 字幕明明生成了却看不见（用户 01:15 截图）。定高后一定看得见、可滚。
                .frame(height: 280)
            } else if !sentences.isEmpty {
                Text("对话原文：点句子跳到大概位置（对话没有逐句时间戳，只能按比例估算）")
                    .font(.system(size: 12))
                    .foregroundColor(SUBTITLE)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(sentences.enumerated()), id: \.offset) { idx, s in
                            Button {
                                store.seekToSentence(idx, total: sentences.count)
                            } label: {
                                Text(s)
                                    .font(.system(size: 14))
                                    .foregroundColor(TEXT)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                // 与字幕区同高：固定高度，避免嵌套布局里被压扁。
                .frame(height: 280)
            }
        }
    }
    .padding(14)
    .background(CARD_BG)
    .cornerRadius(14)
    .overlay(RoundedRectangle(cornerRadius: 14).stroke(BORDER, lineWidth: 1))
    .padding(.horizontal, 16)
    .padding(.bottom, 10)
    }
}

// MARK: - 日常英语 ESL Lab

/// 日常英语标签页：ESL Lab 195 课（Easy 65 / Intermediate 73 / Difficult 57），
/// 日常生活对话。音频带 Referer 下载到本地缓存再播；原文对话现取 script 页，
/// 播放器卡里按句子显示（点句子跳大概位置）。4 课没有音频（网站缺失），打“无音频”。
private struct EslTab: View {
    @ObservedObject var store: LearnStore

    var body: some View {
        VStack(spacing: 0) {
            // 级别切换：初级 / 中级 / 高级。
            HStack(spacing: 8) {
                ForEach([(0, "初级"), (1, "中级"), (2, "高级")], id: \.0) { value, label in
                    Button(label) { store.selectEslLevel(value) }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(store.eslLevel == value ? .black : TEXT)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(store.eslLevel == value ? LEARN_ACCENT : SURFACE)
                        .cornerRadius(12)
                }
                Text("日常生活对话，边听边看原文")
                    .font(.system(size: 12))
                    .foregroundColor(SUBTITLE)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 6)

            // 播放器卡（和听力页共用 PlayerCard）。
            if let ep = store.currentEpisode, ep.id.hasPrefix("esl-") {
                PlayerCard(store: store, episode: ep)
            }

            if store.eslLoading {
                ProgressView("正在加载日常英语目录…")
                    .padding(.top, 30)
            } else if let err = store.eslError {
                VStack(spacing: 12) {
                    Text(err)
                        .font(.system(size: 14))
                        .foregroundColor(SUBTITLE)
                        .multilineTextAlignment(.center)
                    Button("重试") { store.ensureEslReady() }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(LEARN_ACCENT)
                }
                .padding(.top, 30)
                .padding(.horizontal, 24)
            } else if store.eslLessons.isEmpty {
                Text("选一个级别，看看有什么课")
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
                    .padding(.top, 30)
            } else {
                // ESL 课列表：每级 57–73 课，VStack 一次全建出来会掉帧，改懒加载。
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(store.eslLessons) { lesson in
                            Button { store.playEslLesson(lesson) } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Text(store.currentEpisode?.id == "esl-" + lesson.id && store.isPlaying ? "⏸" : "▶️")
                                        .font(.system(size: 15))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(lesson.title)
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundColor(store.currentEpisode?.id == "esl-" + lesson.id ? LEARN_ACCENT : TEXT)
                                            .lineLimit(2)
                                        if lesson.audio == nil {
                                            Text("无音频")
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundColor(Color(hex: 0xFFE11D48))
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                            }
                            Divider().background(BORDER)
                        }
                    }
                    .padding(.bottom, 16)
                }
            }
            Spacer()
        }
        .onAppear {
            store.ensureEslReady()
        }
    }
}

// MARK: - 我的

private struct MyTab: View {
    @ObservedObject var store: LearnStore

    /// 最近 7 天（今天在最右）。
    private var last7Days: [Date] {
        (0..<7).map { Calendar.current.date(byAdding: .day, value: -6 + $0, to: Date()) ?? Date() }
    }

    /// 星期几格式化器：DateFormatter 创建很贵，MyTab 的 body 每次求值
    /// 都调 7 次 weekdayString，每次都新建一个；只建一次共用。
    private static let weekdayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "EE"
        return f
    }()

    private func weekdayString(_ date: Date) -> String {
        Self.weekdayFormatter.string(from: date)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                LearnCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("学习统计")
                            .font(.display(16))
                            .foregroundColor(TEXT)
                        HStack(spacing: 0) {
                            StatCell(value: "\(store.streak)", label: "连续打卡（天）")
                            StatCell(value: "\(store.learnedEver.count)", label: "累计单词（个）")
                            StatCell(value: "\(store.totalListenedMinutes)", label: "听力（分钟）")
                            StatCell(value: "\(store.words.count)", label: "词库（个）")
                        }
                    }
                }

                // 本周打卡：最近 7 天，学过打 ✓，今天描边。
                LearnCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("本周打卡")
                                .font(.display(16))
                                .foregroundColor(TEXT)
                            Spacer()
                            Text("本周学了 \(last7Days.filter { store.learnedDates.contains(LearnStore.dayString($0)) }.count) 天")
                                .font(.system(size: 13))
                                .foregroundColor(SUBTITLE)
                        }
                        HStack(spacing: 0) {
                            ForEach(last7Days, id: \.self) { date in
                                let key = LearnStore.dayString(date)
                                let done = store.learnedDates.contains(key)
                                let isToday = Calendar.current.isDateInToday(date)
                                VStack(spacing: 6) {
                                    Text(weekdayString(date))
                                        .font(.system(size: 11))
                                        .foregroundColor(isToday ? LEARN_ACCENT : SUBTITLE)
                                    ZStack {
                                        Circle()
                                            .fill(done ? LEARN_ACCENT : SURFACE)
                                            .frame(width: 34, height: 34)
                                            .overlay(Circle().stroke(isToday ? LEARN_ACCENT : Color.clear, lineWidth: 1.5))
                                        Text(done ? "✓" : "\(Calendar.current.component(.day, from: date))")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(done ? .black : TEXT)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                    }
                }

                LearnCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Button {
                            store.wordMode = 2
                            store.selectedTab = 1
                        } label: {
                            HStack {
                                Text("生词本")
                                    .font(.system(size: 15))
                                    .foregroundColor(TEXT)
                                Spacer()
                                Text("\(store.unknownWords.count) 个词 ›")
                                    .font(.system(size: 14))
                                    .foregroundColor(SUBTITLE)
                            }
                        }
                        Divider().background(BORDER)
                        Button {
                            store.wordMode = 1
                            store.selectedTab = 1
                        } label: {
                            HStack {
                                Text("待复习")
                                    .font(.system(size: 15))
                                    .foregroundColor(TEXT)
                                Spacer()
                                Text("\(store.dueCount) 个词 ›")
                                    .font(.system(size: 14))
                                    .foregroundColor(SUBTITLE)
                            }
                        }
                    }
                }

                LearnCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("关于词库和听力")
                            .font(.display(16))
                            .foregroundColor(TEXT)
                        Text("词库：六级 5407 词（ECDICT cet6 标签，按词频从高到低排），释义和音标来自 ECDICT，前 1200 高频词带 Free Dictionary API 例句；全部打包在 App 里，不用联网也能背。")
                            .font(.system(size: 13))
                            .foregroundColor(SUBTITLE)
                        Text("听力：新概念英语（GitHub wychl/nce，双语 LRC 课本原文+译文、带精确时间戳，mp3 直链，点句子跳到那句开头）；日常英语 ESL Lab（195 课生活对话，音频先下载再播，对话原文按句子显示、点句子跳到大概位置，因为没有逐句时间戳）。")
                            .font(.system(size: 13))
                            .foregroundColor(SUBTITLE)
                    }
                }
            }
            .padding(16)
        }
    }
}

private struct StatCell: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.display(20))
                .foregroundColor(LEARN_ACCENT)
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(SUBTITLE)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 翻译（左右对照：左原文、右译文，输入后 0.8 秒自动翻 + 历史记录）

private struct TranslateTab: View {
    @ObservedObject var store: LearnStore
    @StateObject private var translator = TranslationService()
    @State private var input = ""
    @State private var sourceLang = TranslationService.Languages.first { $0.code == "zh-CN" }!
    @State private var targetLang = TranslationService.Languages.first { $0.code == "en" }!
    @State private var showSourcePicker = false
    @State private var showTargetPicker = false
    @State private var resultCopied = false
    @State private var autoTranslateTask: Task<Void, Never>?
    /// 主输入框焦点（只绑主输入框；邮箱/APP ID/密钥三个框没绑它）。
    /// 键盘上方“完成”按钮调 hideKeyboard() 全局收键盘（不用 inputFocused，
    /// 否则在那三个框里点“完成”收不回去）。
    @FocusState private var inputFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 语言栏：左源语言、右目标语言，中间互换。
                HStack(spacing: 8) {
                    Button { showSourcePicker = true } label: {
                        HStack(spacing: 4) {
                            Text(sourceLang.name)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(TEXT)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(SUBTITLE)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(CARD_BG)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(BORDER, lineWidth: 1))
                    }
                    Button { swapLanguages() } label: {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(LEARN_ACCENT)
                            .frame(width: 38, height: 38)
                            .background(CARD_BG)
                            .cornerRadius(19)
                            .overlay(Circle().stroke(BORDER, lineWidth: 1))
                    }
                    Button { showTargetPicker = true } label: {
                        HStack(spacing: 4) {
                            Text(targetLang.name)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(TEXT)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(SUBTITLE)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(CARD_BG)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(BORDER, lineWidth: 1))
                    }
                    Spacer()
                }

                // 左右对照：左原文、右译文（横排，键盘弹起也盖不住译文）。
                HStack(alignment: .top, spacing: 0) {
                    // 左：原文输入。
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("原文")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(SUBTITLE)
                            Spacer()
                            if !input.isEmpty {
                                Button("清空") {
                                    input = ""
                                    translator.clearResult()
                                }
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(SUBTITLE)
                            }
                        }
                        ZStack(alignment: .topLeading) {
                            TextEditor(text: $input)
                                .font(.system(size: 16))
                                .foregroundColor(TEXT)
                                .scrollContentBackground(.hidden)
                                .focused($inputFocused)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .onChange(of: input) { newValue in
                                    // 输入后 0.8 秒自动翻：打字时右边直接出译文，
                                    // 不用再去够键盘下面的翻译按钮。
                                    autoTranslateTask?.cancel()
                                    let text = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !text.isEmpty else { translator.clearResult(); return }
                                    autoTranslateTask = Task { @MainActor in
                                        try? await Task.sleep(nanoseconds: 800_000_000)
                                        guard !Task.isCancelled else { return }
                                        translator.translate(newValue, from: sourceLang, to: targetLang)
                                    }
                                }
                            if input.isEmpty {
                                Text("输入要翻译的文字…")
                                    .font(.system(size: 16))
                                    .foregroundColor(SUBTITLE)
                                    .padding(.top, 8)
                                    .allowsHitTesting(false)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        Text("\(input.count) 字")
                            .font(.system(size: 12))
                            .foregroundColor(SUBTITLE)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                    Divider()

                    // 右：译文。
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("译文")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(SUBTITLE)
                            Spacer()
                            if let engine = translator.engineUsed {
                                Text(engine)
                                    .font(.system(size: 11))
                                    .foregroundColor(SUBTITLE)
                            }
                        }
                        if translator.isTranslating {
                            Text("翻译中…")
                                .font(.system(size: 15))
                                .foregroundColor(SUBTITLE)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        } else if let result = translator.result {
                            ScrollView {
                                Text(result)
                                    .font(.system(size: 16))
                                    .foregroundColor(TEXT)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            HStack(spacing: 16) {
                                Button {
                                    UIPasteboard.general.string = result
                                    resultCopied = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { resultCopied = false }
                                } label: {
                                    Text(resultCopied ? "已复制 ✓" : "复制")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(LEARN_ACCENT)
                                }
                                Button {
                                    translator.speak(result, language: targetLang.code)
                                } label: {
                                    Text("🔊 朗读")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(LEARN_ACCENT)
                                }
                                Spacer()
                            }
                        } else {
                            Text("译文会显示在这里")
                                .font(.system(size: 15))
                                .foregroundColor(SUBTITLE)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(height: 240)
                .background(CARD_BG)
                .cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(BORDER, lineWidth: 1))

                LearnPrimaryButton(title: translator.isTranslating ? "翻译中…" : "翻译") {
                    // 先收键盘，译文出来就不被键盘挡住了。
                    hideKeyboard()
                    autoTranslateTask?.cancel()
                    translator.translate(input, from: sourceLang, to: targetLang)
                }
                .opacity(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || translator.isTranslating ? 0.5 : 1.0)
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || translator.isTranslating)

                // MyMemory 提额邮箱：填了每天 50000 字，不填每天 5000 字（匿名）。
                // 只存本机，不上传；MyMemory 官方说明无需注册、无验证。
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text("翻译额度邮箱（可选）")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(SUBTITLE)
                        Text(translator.myMemoryEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未填：每天 5000 字" : "已填：每天 50000 字")
                            .font(.system(size: 12))
                            .foregroundColor(LEARN_ACCENT)
                    }
                    TextField("填邮箱提额到每天 50000 字", text: $translator.myMemoryEmail)
                        .font(.system(size: 14))
                        .foregroundColor(TEXT)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(CARD_BG)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(BORDER, lineWidth: 1))
                }

                // 百度翻译（高级版，每月 100 万字符免费）：去百度翻译开放平台
                // 注册、做个人认证、开高级版，把 APP ID 和密钥填进来，填了就
                // 优先用百度翻。只存本机，不进仓库、不上传。
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text("百度翻译（高级版）")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(SUBTITLE)
                        Text(translator.baiduAppId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || translator.baiduAppKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未填：用免费免 Key 翻译" : "已填：优先用百度翻")
                            .font(.system(size: 12))
                            .foregroundColor(LEARN_ACCENT)
                    }
                    TextField("百度 APP ID", text: $translator.baiduAppId)
                        .font(.system(size: 14))
                        .foregroundColor(TEXT)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(CARD_BG)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(BORDER, lineWidth: 1))
                    TextField("百度密钥", text: $translator.baiduAppKey)
                        .font(.system(size: 14))
                        .foregroundColor(TEXT)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(CARD_BG)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(BORDER, lineWidth: 1))
                }

                // 常用短语：点一下直接翻译（短语是中文，源语言切到中文）。
                VStack(alignment: .leading, spacing: 8) {
                    Text("常用短语")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(SUBTITLE)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(["你好", "谢谢", "请问洗手间在哪里", "这个多少钱", "早上好", "我爱你", "再见", "请帮帮我"], id: \.self) { phrase in
                                Button {
                                    hideKeyboard()
                                    autoTranslateTask?.cancel()
                                    input = phrase
                                    if let zh = TranslationService.Languages.first(where: { $0.code == "zh-CN" }) { sourceLang = zh }
                                    translator.translate(phrase, from: sourceLang, to: targetLang)
                                } label: {
                                    Text(phrase)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(TEXT)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(SURFACE)
                                        .cornerRadius(16)
                                }
                            }
                        }
                    }
                }

                // 每日一句：中文译文直接写在卡里，不用再点一下翻译；右上角朗读读英文。
                let sentence = LearnStore.dailySentence()
                LearnCard {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("每日一句")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(SUBTITLE)
                            Spacer()
                            Button {
                                store.speak(sentence.en)
                            } label: {
                                Text("🔊 朗读")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(LEARN_ACCENT)
                            }
                            .buttonStyle(.plain)
                        }
                        Text(sentence.en)
                            .font(.system(size: 15))
                            .foregroundColor(TEXT)
                        Text(sentence.zh)
                            .font(.system(size: 13))
                            .foregroundColor(SUBTITLE)
                    }
                }

                if let err = translator.error {
                    Text(err)
                        .font(.system(size: 13))
                        .foregroundColor(Color(hex: 0xFFE11D48))
                }

                if !translator.history.isEmpty {
                    HStack {
                        Text("最近翻译")
                            .font(.display(16))
                            .foregroundColor(TEXT)
                        Spacer()
                        Button("清空记录") { translator.clearHistory() }
                            .font(.system(size: 13))
                            .foregroundColor(SUBTITLE)
                    }
                    ForEach(translator.history) { r in
                        Button {
                            input = r.source
                            translator.result = r.result
                            translator.engineUsed = r.engine
                            translator.error = nil
                            if let from = TranslationService.Languages.first(where: { $0.name == r.fromName }) { sourceLang = from }
                            if let to = TranslationService.Languages.first(where: { $0.name == r.toName }) { targetLang = to }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(r.source)
                                    .font(.system(size: 14))
                                    .foregroundColor(TEXT)
                                    .lineLimit(2)
                                Text(r.result)
                                    .font(.system(size: 14))
                                    .foregroundColor(SUBTITLE)
                                    .lineLimit(2)
                                Text("\(r.fromName) → \(r.toName) · \(r.engine)")
                                    .font(.system(size: 11))
                                    .foregroundColor(SUBTITLE)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(CARD_BG)
                            .cornerRadius(12)
                        }
                    }
                }
            }
            .padding(16)
        }
        // 收键盘：下滑收键盘 + 键盘上方“完成”按钮。之前用背景层点空白收键盘，
        // 那层手势会抢点按、导致学习区点不动，改成 FocusState + 键盘工具栏。
        // 注意：“完成”必须调 hideKeyboard()（全局 resign），不能只清 inputFocused——
        // inputFocused 只绑了主输入框，邮箱/APP ID/密钥三个 TextField 没绑它，
        // 只清 inputFocused 的话，在那三个框里点“完成”键盘收不回去（用户 2026-11-20
        // 19:00 报“翻译那里键盘收不回去”就是这个原因）。
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { hideKeyboard() }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(LEARN_ACCENT)
            }
        }
        .sheet(isPresented: $showSourcePicker) {
            LanguagePickerSheet(title: "翻译自", languages: TranslationService.Languages, includeAuto: true, selected: sourceLang) { sourceLang = $0 }
        }
        .sheet(isPresented: $showTargetPicker) {
            LanguagePickerSheet(title: "翻译成", languages: TranslationService.Languages, includeAuto: false, selected: targetLang) { targetLang = $0 }
        }
        .onAppear { translator.ensureWordbookLoaded() }
    }

    /// 互换源语言和目标语言（自动检测时不换，得先手动选源语言）。
    private func swapLanguages() {
        guard sourceLang.code != "auto" else { return }
        let tmp = sourceLang
        sourceLang = targetLang
        targetLang = tmp
        if let r = translator.result {
            input = r
            translator.clearResult()
        }
    }
}

/// 语言选择页：可搜索的语言列表，仿苹果翻译的下拉。
private struct LanguagePickerSheet: View {
    let title: String
    let languages: [TranslateLanguage]
    let includeAuto: Bool
    let selected: TranslateLanguage
    let onPick: (TranslateLanguage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var all: [TranslateLanguage] {
        (includeAuto ? [TranslateLanguage(code: "auto", name: "自动检测")] : []) + languages
    }

    var body: some View {
        NavigationView {
            List {
                ForEach(query.isEmpty ? all : all.filter { $0.name.contains(query) }) { lang in
                    Button {
                        onPick(lang)
                        dismiss()
                    } label: {
                        HStack {
                            Text(lang.name)
                                .foregroundColor(TEXT)
                            Spacer()
                            if lang.code == selected.code {
                                Image(systemName: "checkmark")
                                    .foregroundColor(LEARN_ACCENT)
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索语言")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }
}
