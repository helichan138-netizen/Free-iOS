// LearnStore.swift —— 学习分区状态（原生界面，不走 WebView）。
// 词库：六级 5407 词（ECDICT cet6 标签，按词频从高到低排，释义/音标来自 ECDICT，
// Free Dictionary API 例句补到前 1200 高频词），打包在 Bundle 的 words-daily.json 里。
// 听力：新概念英语（wychl/nce，双语 LRC + mp3 直链）+ 日常英语 ESL Lab
//（195 课对话，音频先下载再播）；AVPlayer 播放。
// VOA 已彻底删掉（2026-11-20 用户要求）：国内打不开、识别字幕是碎片。
// 进度全部存本地 UserDefaults（learn_*），不登录、不联网同步。
import AVFoundation
import Combine
import Foundation

// MARK: - 数据模型

struct LearnWord: Codable, Identifiable, Equatable {
    var id: String { word }
    let word: String
    let phonetic: String
    let gloss: String
    let example: String
}

/// 每日一句：按一年中的第几天轮换，今日页和翻译页共用。
let DAILY_SENTENCES: [(en: String, zh: String)] = [
    ("The best time to plant a tree was twenty years ago. The second best time is now.", "种一棵树最好的时间是二十年前，其次是现在。"),
    ("It does not matter how slowly you go as long as you do not stop.", "走得慢没关系，只要不停下来。"),
    ("A journey of a thousand miles begins with a single step.", "千里之行，始于足下。"),
    ("The only way to do great work is to love what you do.", "做出伟大工作的唯一方法，是热爱你所做的事。"),
    ("Don't watch the clock; do what it does. Keep going.", "不要盯着时钟；要像它一样，不停地走。"),
    ("Success is not final, failure is not fatal: it is the courage to continue that counts.", "成功不是终点，失败也不是末日，继续前进的勇气才最重要。"),
    ("The future depends on what you do today.", "未来取决于你今天做了什么。"),
    ("Believe you can and you're halfway there.", "相信自己能行，你就已经成功了一半。"),
    ("It always seems impossible until it's done.", "事情在完成之前，总看起来不可能。"),
    ("Learning is a treasure that will follow its owner everywhere.", "学习是一笔财富，无论走到哪里都会跟着你。"),
    ("Where there is a will, there is a way.", "有志者，事竟成。"),
    ("No pain, no gain.", "不劳无获。"),
    ("Practice makes perfect.", "熟能生巧。"),
    ("Every day is a new beginning.", "每一天都是新的开始。"),
]

/// 听力一集：新概念和日常英语共用（标题 + 音频直链 + 字幕来源 + 全文稿）。
struct ListenEpisode: Identifiable, Codable {
    let id: String
    let title: String
    /// 音频地址（新概念/ESL 都是直链；ESL 没音频的课为空）。
    var audioURL: String
    /// 字幕来源地址（新概念是 LRC 地址，ESL 是 script 页；也是字幕缓存的 key）。
    let subtitleURL: String
    /// 全文稿（ESL Lab 是取到的对话原文，播的时候现填；新概念是 LRC 课文）。
    var transcript: String
    let pubDate: String

    /// 全文稿按句切分（ESL 对话没有时间戳，点句子只能按比例估算位置，
    /// 不能做到逐句精确定位——界面上不承诺“跟读定位”，只说“点句子跳到大概位置”）。
    var sentences: [String] {
        var out: [String] = []
        var current = ""
        var i = transcript.startIndex
        while i < transcript.endIndex {
            let ch = transcript[i]
            current.append(ch)
            if ch == "." || ch == "!" || ch == "?" {
                let next = transcript.index(after: i)
                if next == transcript.endIndex || transcript[next] == " " || transcript[next] == "\n" {
                    let s = current.trimmingCharacters(in: .whitespacesAndNewlines)
                    if s.count > 3 { out.append(s) }
                    current = ""
                }
            }
            i = transcript.index(after: i)
        }
        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if tail.count > 3 { out.append(tail) }
        return out
    }
}

// MARK: - 新概念英语（wychl/nce，GitHub 开源）
// 2026-11-20 用户要求：VOA 识别字幕碎成单词、中文按比例切出来是乱的
// （"我是 J"/"ohn"），VOA 在国内也经常播不了；改用有真实文本的源。
// wychl/nce（2026-05 建，2026-11-11 更新）：data.json 目录 + 每课一个
// 双语 LRC（[mm:ss.xx]英文 | 中文，课本原文+译文、带精确时间戳）+ mp3，
// 音频在 raw.githubusercontent.com 上（国内一般能打开，支持 Range、
// 可拖进度；已实测 200 + Range 206）。美音 276 课、英音 283 课，
// NCE1 零基础 → NCE4 流利。目录 84KB 打包在 Bundle（nce-catalog.json），
// LRC 和 mp3 按课现取。注意：NCE 是商业教材（外研社/Longman），
// GitHub 上是用户上传，个人自用没问题，不是官方授权源。
// MARK: - 日常英语 ESL Lab（Randall's ESL Cyber Listening Lab）
// 2026-11-20 用户选定：195 课日常生活对话（Easy 65 / Intermediate 73 /
// Difficult 57），咖啡店、租房、书店等生活场景。音频在 esllab.b-cdn.net
//（BunnyCDN，带 Referer 才给 206、不带回 403，所以先下载到本地缓存再播）；
// 原文对话在每课的 -script 页（英文、无时间戳、无中文，点句子只能按比例
// 估算位置）。目录 43KB 打包在 Bundle（esl-catalog.json），音频和原文现取。
// 4 课没有音频（网站那边缺失：easy/bookstore-shopping、easy/homestay、
// intermediate/college-roommates、intermediate/family-history），
// catalog 里 audio 为 null，点开直接报“这课没有音频”。
/// ESL Lab 一课：级别 + 标题 + 音频/原文地址（Bundle 的 esl-catalog.json）。
struct EslLesson: Identifiable, Decodable {
    var id: String { level + "/" + slug }
    let level: String
    let title: String
    let slug: String
    /// 音频直链（esllab.b-cdn.net）；4 课缺失为 null。
    let audio: String?
    /// 原文对话页（/{level}/{slug}-script/）。
    let script: String
}

private let ESL_REFERER = "https://www.esl-lab.com/"

private let NCE_RAW_BASE = "https://raw.githubusercontent.com/wychl/nce/main/"
/// jsDelivr 镜像：同一仓库、同一路径，国内一般比 raw.githubusercontent.com 更通。
/// raw 打不开时走它兜底（音频和 LRC 都走）。
private let NCE_JSDELIVR_BASE = "https://cdn.jsdelivr.net/gh/wychl/nce@main/"

/// 新概念一课：标题 + 课号 + LRC/音频地址（raw.githubusercontent.com）。
struct NceLesson: Identifiable {
    /// 用 LRC 地址当 id（唯一；也是字幕缓存的 key）。
    var id: String { lrcURL }
    let title: String
    /// 课号，如 "001&002"（slug 前缀；新概念两课合一课是它的排法）。
    let lessonLabel: String
    let lrcURL: String
    let audioURL: String
}

/// data.json 结构：us_books / uk_books → 每册 bookName + units。
private struct NceCatalog: Decodable {
    let us_books: [NceBook]
    let uk_books: [NceBook]
    struct NceBook: Decodable {
        let bookName: String
        let units: [NceUnit]
    }
    struct NceUnit: Decodable {
        let title: String
        let slug: String
        let lrc: String
        let audio: String
    }
}

// MARK: - 学习状态

final class LearnStore: ObservableObject {
    // 艾宾浩斯间隔（天）：认识后 level+1，下次复习推后这么多天；
    // 不认识回 0 级，第二天再见。
    static let intervals = [1, 2, 4, 7, 15, 30]
    static let dailyGoalWords = 10

    private let defaults = UserDefaults.standard
    private let synth = AVSpeechSynthesizer()

    @Published var words: [LearnWord] = []
    @Published var todayWords: [LearnWord] = []
    @Published var reviewWords: [LearnWord] = []
    /// 背词队列：今日/复习各一份，点“认识/不认识”队列明确往前走一位，
    /// 计数器跟着动；不要用 todayWords 的缩水来推位置（旧 bug：计数永远 1/10）。
    @Published var todayQueue: [LearnWord] = []
    @Published var todayIndex = 0
    @Published var reviewQueue: [LearnWord] = []
    @Published var reviewIndex = 0
    @Published var learnedToday: Set<String> = []
    @Published var learnedEver: Set<String> = []
    @Published var unknownWords: Set<String> = []
    @Published var levels: [String: Int] = [:]
    @Published var dueDates: [String: String] = [:]
    @Published var quizDoneToday = false
    @Published var listenedToday = false
    @Published var streak = 0
    @Published var totalListenedMinutes = 0
    /// 学过习的日期（yyyy-MM-dd），我的页 7 天日历用。
    @Published var learnedDates: Set<String> = []
    @Published var selectedTab = 0
    @Published var wordMode = 0  // 单词页：0 今日 / 1 复习 / 2 生词本

    // 听力播放器状态
    @Published var currentEpisode: ListenEpisode?
    @Published var isResolvingAudio = false
    @Published var audioError: String?
    @Published var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var playbackRate: Double = 1.0
    @Published var loopA: Double?
    @Published var loopB: Double?
    // 双语字幕状态（新概念 LRC 双语字幕，带精确时间戳）。
    @Published var subtitleSegments: [SubtitleSegment] = []
    /// 字幕显示模式：0 英文，1 双语，2 中文（默认双语）。
    @Published var subtitleMode = 1
    @Published var subtitleLoading = false
    @Published var subtitleError: String?

    // 新概念英语状态（听力默认源）。
    /// 新概念口音：0 美音 US，1 英音 UK（存 learn_nce_accent）。
    @Published var nceAccent: Int = 0
    /// 当前口音的册名（["NCE1","NCE2","NCE3","NCE4"]）。
    @Published var nceBooks: [String] = []
    /// 当前选中的册（bookName，如 "NCE1"）。
    @Published var selectedNceBook: String?
    /// 当前册的课列表。
    @Published var nceLessons: [NceLesson] = []
    @Published var nceLoading = false
    @Published var nceError: String?
    /// 新概念目录（Bundle 的 nce-catalog.json，美音+英音都在里面）。
    private var nceCatalog: NceCatalog?
    private var nceCatalogLoaded = false

    // 日常英语 ESL Lab 状态（新标签页；目录 Bundle 的 esl-catalog.json）。
    /// ESL 级别：0 初级 Easy，1 中级 Intermediate，2 高级 Difficult（存 learn_esl_level）。
    @Published var eslLevel: Int = 0
    /// 当前级别的课列表。
    @Published var eslLessons: [EslLesson] = []
    @Published var eslLoading = false
    @Published var eslError: String?
    /// ESL 目录（Bundle 的 esl-catalog.json，195 课全在里面）。
    private var eslCatalog: [EslLesson]?
    private var eslCatalogLoaded = false
    /// ESL 音频本地缓存（音频地址 → 本地文件地址），存本地；下次点同一课直接播缓存。
    private var eslAudioCache: [String: URL] = [:]
    /// 正在下载的 ESL 音频（防重复下）。
    private var eslDownloading: Set<String> = []
    /// 新概念音频本地缓存（音频地址 → 本地文件地址）：直链 mp3 先下到
    /// Caches/nce-audio/ 再播本地文件——直接用 AVPlayer 播远程 mp3，
    /// 网络一慢就卡在 0:00/0:00 不动（用户 2026-11-20 16:40 报“播不了”），
    /// 先下载能看到“正在取音频”进度、下好立刻播，失败也报得清楚。
    private var nceAudioCache: [String: URL] = [:]
    /// 正在下载的新概念音频（防重复下）。
    private var nceDownloading: Set<String> = []

    private var player: AVPlayer?
    private var timeObserver: Any?
    private var listenedSecondsSession: Double = 0
    private var countedMinutesSession = 0
    /// 字幕缓存（LRC 地址 → 双语分段），存本地；同一课只取一次 LRC。
    private var subtitleCache: [String: [SubtitleSegment]] = [:]
    /// 正在取字幕的 LRC 地址（防重复跑）。
    private var subtitleWorkingKey: String?
    private var loaded = false

    /// yyyy-MM-dd 格式化器：DateFormatter 创建很贵（约毫秒级），dayString
    /// 在 body 求值路径上被反复调（今日页、我的页每周 7 天），只建一次共用。
    /// 所有调用都在主线程，共享是安全的。
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayString(_ date: Date = Date()) -> String {
        dayFormatter.string(from: date)
    }

    private static func date(byAddingDays days: Int, to date: Date = Date()) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: date) ?? date
    }

    // MARK: 加载

    /// 进学习分区时调一次（AppStore.enterSection 不直接调，LearnView.onAppear 调）。
    func ensureLoaded() {
        if loaded { return }
        loaded = true
        loadWordbook()
        loadProgress()
        refreshToday()
    }

    private func loadWordbook() {
        guard let url = Bundle.main.url(forResource: "words-daily", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([LearnWord].self, from: data) else {
            words = []
            return
        }
        words = list
    }

    private func loadProgress() {
        let today = Self.dayString()
        let savedDate = defaults.string(forKey: "learn_today_date") ?? ""
        if savedDate == today {
            learnedToday = Set(defaults.stringArray(forKey: "learn_today_words") ?? [])
            quizDoneToday = defaults.bool(forKey: "learn_quiz_done")
            listenedToday = defaults.bool(forKey: "learn_listened_done")
        } else {
            // 跨天：今日记录清零，打卡只在昨天学过才续上（断一天就重新算）。
            learnedToday = []
            quizDoneToday = false
            listenedToday = false
            defaults.set(today, forKey: "learn_today_date")
            defaults.set([], forKey: "learn_today_words")
            defaults.set(false, forKey: "learn_quiz_done")
            defaults.set(false, forKey: "learn_listened_done")
        }
        learnedEver = Set(defaults.stringArray(forKey: "learn_ever") ?? [])
        unknownWords = Set(defaults.stringArray(forKey: "learn_unknown") ?? [])
        if let d = defaults.data(forKey: "learn_levels"),
           let m = try? JSONDecoder().decode([String: Int].self, from: d) { levels = m }
        if let d = defaults.data(forKey: "learn_due"),
           let m = try? JSONDecoder().decode([String: String].self, from: d) { dueDates = m }
        streak = defaults.integer(forKey: "learn_streak")
        totalListenedMinutes = defaults.integer(forKey: "learn_total_listened_min")
        learnedDates = Set(defaults.stringArray(forKey: "learn_dates") ?? [])
        if let d = defaults.data(forKey: "learn_subtitle_cache"),
           let m = try? JSONDecoder().decode([String: [SubtitleSegment]].self, from: d) { subtitleCache = m }
        // 字幕模式默认双语（1）；没存过时 integer 会回 0，要区分“没存过”和“选了英文”。
        subtitleMode = defaults.object(forKey: "learn_subtitle_mode") == nil ? 1 : defaults.integer(forKey: "learn_subtitle_mode")
        nceAccent = defaults.integer(forKey: "learn_nce_accent")
    }

    private func persistProgress() {
        defaults.set(Array(learnedToday), forKey: "learn_today_words")
        defaults.set(Array(learnedEver), forKey: "learn_ever")
        defaults.set(Array(unknownWords), forKey: "learn_unknown")
        defaults.set(quizDoneToday, forKey: "learn_quiz_done")
        defaults.set(listenedToday, forKey: "learn_listened_done")
        defaults.set(streak, forKey: "learn_streak")
        defaults.set(totalListenedMinutes, forKey: "learn_total_listened_min")
        defaults.set(Array(learnedDates), forKey: "learn_dates")
        if let d = try? JSONEncoder().encode(levels) { defaults.set(d, forKey: "learn_levels") }
        if let d = try? JSONEncoder().encode(dueDates) { defaults.set(d, forKey: "learn_due") }
        if let d = try? JSONEncoder().encode(subtitleCache) { defaults.set(d, forKey: "learn_subtitle_cache") }
        defaults.set(subtitleMode, forKey: "learn_subtitle_mode")
    }

    // MARK: 今日计划

    /// 今日 10 个词 = 到期复习（最多 5 个）+ 顺序新词补满；队列从头建好。
    /// 进分区 / 跨天时调；背词点按后只调 rebuildPlan，不动队列位置。
    func refreshToday() {
        rebuildPlan()
        todayQueue = todayWords
        todayIndex = 0
        reviewQueue = reviewWords
        reviewIndex = 0
    }

    /// 只重算今日计划和复习列表（给测验题库和今日页计数用），不动队列。
    private func rebuildPlan() {
        let today = Self.dayString()
        let due = words.filter { w in
            guard let due = dueDates[w.word] else { return false }
            return due <= today && !learnedToday.contains(w.word)
        }
        var plan = Array(due.prefix(5))
        let planIds = Set(plan.map { $0.word })
        for w in words where plan.count < Self.dailyGoalWords {
            if learnedEver.contains(w.word) || planIds.contains(w.word) { continue }
            plan.append(w)
        }
        todayWords = plan
        reviewWords = words.filter { w in
            guard let due = dueDates[w.word] else { return false }
            return due <= today
        }
    }

    /// 今日一句：按一年中的第几天轮换。
    static func dailySentence() -> (en: String, zh: String) {
        let day = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1
        return DAILY_SENTENCES[(day - 1) % DAILY_SENTENCES.count]
    }

    /// 生词本列表：words 全量 5407 词按 unknownWords 过滤，WordTab 的 body
    /// 每次求值都跑一次（播放时每 0.5 秒 tick 也会触发重算）；unknownWords
    /// 不变时直接回缓存。words 只在启动时读一次、之后不变，所以只认 unknownWords。
    private var unknownCacheSet: Set<String> = []
    private var unknownCacheList: [LearnWord] = []
    var unknownWordList: [LearnWord] {
        if unknownCacheSet == unknownWords { return unknownCacheList }
        unknownCacheSet = unknownWords
        unknownCacheList = words.filter { unknownWords.contains($0.word) }
        return unknownCacheList
    }

    /// 对话原文按句切分：PlayerCard 的 body 每 0.5 秒 tick 求值一次，
    /// sentences 是全量扫 transcript 的计算属性，每次都重算很浪费；
    /// 按 episode id + transcript 长度缓存（原文只会从空变成全文）。
    private var sentencesCache: [String: [String]] = [:]
    private var sentencesCacheLen: [String: Int] = [:]
    func sentences(for episode: ListenEpisode) -> [String] {
        let len = episode.transcript.count
        if let cached = sentencesCache[episode.id], sentencesCacheLen[episode.id] == len { return cached }
        let s = episode.sentences
        sentencesCache[episode.id] = s
        sentencesCacheLen[episode.id] = len
        return s
    }

    var todayGoalDone: Bool {
        learnedToday.count >= Self.dailyGoalWords && quizDoneToday && listenedToday
    }

    var dueCount: Int { reviewWords.count }

    // MARK: 背词

    /// 认识：level+1（最高 5），下次复习按间隔推后；从生词本里去掉。
    func markKnown(_ word: String) {
        let level = min((levels[word] ?? 0) + 1, 5)
        levels[word] = level
        dueDates[word] = Self.dayString(Self.date(byAddingDays: Self.intervals[level]))
        unknownWords.remove(word)
        noteStudied(word)
    }

    /// 不认识：回 0 级，明天再复习；进生词本。
    func markUnknown(_ word: String) {
        levels[word] = 0
        dueDates[word] = Self.dayString(Self.date(byAddingDays: 1))
        unknownWords.insert(word)
        noteStudied(word)
    }

    private func noteStudied(_ word: String) {
        learnedEver.insert(word)
        if !learnedToday.contains(word) {
            learnedToday.insert(word)
            updateStreak()
        }
        persistProgress()
        rebuildPlan()
    }

    /// 今日队列点按：记了这个词，队列明确往前走一位（计数器跟着动）。
    func markTodayWord(_ word: String, known: Bool) {
        if known { markKnown(word) } else { markUnknown(word) }
        if todayIndex < todayQueue.count { todayIndex += 1 }
    }

    /// 今日页单词预览点按：跳到单词页的第 index 个词。
    func jumpToTodayWord(_ index: Int) {
        wordMode = 0
        todayIndex = min(max(index, 0), max(todayQueue.count - 1, 0))
        selectedTab = 1
    }

    /// 复习队列点按：同上。
    func markReviewWord(_ word: String, known: Bool) {
        if known { markKnown(word) } else { markUnknown(word) }
        if reviewIndex < reviewQueue.count { reviewIndex += 1 }
    }

    private func updateStreak() {
        let today = Self.dayString()
        learnedDates.insert(today)
        let last = defaults.string(forKey: "learn_last_date") ?? ""
        if last == today { return }
        let yesterday = Self.dayString(Self.date(byAddingDays: -1))
        streak = (last == yesterday) ? streak + 1 : 1
        defaults.set(today, forKey: "learn_last_date")
    }

    func markQuizDone() {
        quizDoneToday = true
        updateStreak()
        persistProgress()
    }

    // MARK: 发音

    func speak(_ word: String) {
        let utterance = AVSpeechUtterance(string: word)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = 0.45
        synth.stopSpeaking(at: .immediate)
        synth.speak(utterance)
    }

    // MARK: 听力

    // MARK: 新概念英语

    /// 新概念口音切换（0 美音 / 1 英音），存本地；换口音后重列书和课。
    /// 目录还没读过时先读目录（ensureNceReady 会自己调 refreshNceBooks）。
    func selectNceAccent(_ accent: Int) {
        nceAccent = accent
        defaults.set(accent, forKey: "learn_nce_accent")
        selectedNceBook = nil
        nceLessons = []
        ensureNceReady()
    }

    /// 新概念选册：列出该册的课。
    func selectNceBook(_ bookName: String) {
        guard let catalog = nceCatalog else { return }
        let books = nceAccent == 0 ? catalog.us_books : catalog.uk_books
        guard let book = books.first(where: { $0.bookName == bookName }) else { return }
        selectedNceBook = bookName
        nceError = nil
        nceLessons = book.units.map { u in
            NceLesson(title: u.title,
                      lessonLabel: u.slug.components(separatedBy: ".").first ?? u.slug,
                      lrcURL: Self.nceURL(u.lrc),
                      audioURL: Self.nceURL(u.audio))
        }
    }

    /// 新概念播一课：音频先下载到本地再播（照 ESL 的做法），不直接用
    /// AVPlayer 播远程 mp3——远程直播网络一慢就卡在 0:00/0:00 不动，
    /// 用户 2026-11-20 16:40 报“播不了”就是这个状态（LRC 字幕能出，
    /// 音频 duration 一直是 0，item 没 failed、也没 ready）。
    /// 字幕走 LRC（loadSubtitles 里按 .lrc 分支取，不走语音识别）。
    func playNceLesson(_ lesson: NceLesson) {
        // 同一课点两次 = 暂停/继续。
        if currentEpisode?.id == lesson.id, player != nil {
            togglePlay()
            return
        }
        audioError = nil
        let ep = ListenEpisode(id: lesson.id, title: lesson.title,
                            audioURL: lesson.audioURL, subtitleURL: lesson.lrcURL,
                            transcript: "", pubDate: lesson.lessonLabel)
        // 先显示课名和“正在取音频”，再去下载。
        currentEpisode = ep
        isResolvingAudio = true
        // 本地有缓存直接播；没有就下载，下好存缓存再播。
        if let localURL = nceAudioCache[lesson.audioURL] {
            isResolvingAudio = false
            startPlayer(episode: ep, audioURL: localURL.absoluteString)
            return
        }
        downloadNceAudio(lesson.audioURL) { [weak self] localURL in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isResolvingAudio = false
                guard let localURL = localURL else {
                    self.audioError = "音频下载失败（网络打不开音频地址），检查代理后重试"
                    return
                }
                // 用户中途点了别的课：旧下载的结果不再抢播放器。
                guard self.currentEpisode?.id == lesson.id else { return }
                self.nceAudioCache[lesson.audioURL] = localURL
                self.startPlayer(episode: ep, audioURL: localURL.absoluteString)
            }
        }
    }

    /// 新概念音频下载：下到 Caches/nce-audio/，已下过直接回本地地址。
    /// 文件名取地址最后三段（口音/册/文件名）拼起来——美音和英音同一课
    /// 文件名相同，只取最后一段会在缓存里撞车（切口音播到对方的音频）。
    /// 先走 raw.githubusercontent.com，失败再走 jsDelivr 镜像（同一文件、
    /// 同一路径、同一缓存文件名；raw 在国内经常打不开，镜像一般更通）。
    private func downloadNceAudio(_ audioURL: String, completion: @escaping (URL?) -> Void) {
        guard let url = URL(string: audioURL) else { completion(nil); return }
        let parts = url.pathComponents.filter { $0 != "/" }
        let tail = parts.suffix(3).joined(separator: "-")
        let fileName = tail.isEmpty ? url.lastPathComponent : tail
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("nce-audio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let localURL = dir.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: localURL.path) {
            completion(localURL)
            return
        }
        guard !nceDownloading.contains(audioURL) else {
            // 正在下：等一会儿再看有没有下好（简单轮询一次）。
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                completion(FileManager.default.fileExists(atPath: localURL.path) ? localURL : nil)
            }
            return
        }
        nceDownloading.insert(audioURL)
        downloadNceFile(from: audioURL, to: localURL) { [weak self] ok in
            if ok {
                self?.nceDownloading.remove(audioURL)
                completion(localURL)
                return
            }
            // 主源失败，试 jsDelivr 镜像。
            guard let self = self, let mirror = Self.nceMirrorURL(audioURL) else {
                self?.nceDownloading.remove(audioURL)
                completion(nil)
                return
            }
            self.downloadNceFile(from: mirror, to: localURL) { [weak self] ok2 in
                self?.nceDownloading.remove(audioURL)
                completion(ok2 ? localURL : nil)
            }
        }
    }

    /// 真正的下载动作：成功返回 true。失败不报，由上层决定要不要试镜像。
    private func downloadNceFile(from urlString: String, to localURL: URL, completion: @escaping (Bool) -> Void) {
        guard let url = URL(string: urlString) else { completion(false); return }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        URLSession.shared.downloadTask(with: req) { tempURL, response, _ in
            guard let tempURL = tempURL,
                  (response as? HTTPURLResponse)?.statusCode == 200 else {
                completion(false)
                return
            }
            try? FileManager.default.removeItem(at: localURL)
            do {
                try FileManager.default.moveItem(at: tempURL, to: localURL)
                // 下完一节课的音频就约一次清理检查（1 分钟防抖）。
                LearnCache.schedulePruneCheck()
                completion(true)
            } catch {
                completion(false)
            }
        }.resume()
    }

    /// raw.githubusercontent.com 地址换成 jsDelivr 镜像地址（同一文件、同一路径）。
    private static func nceMirrorURL(_ rawURL: String) -> String? {
        guard rawURL.hasPrefix(NCE_RAW_BASE) else { return nil }
        let path = String(rawURL.dropFirst(NCE_RAW_BASE.count))
        return NCE_JSDELIVR_BASE + path
    }

    /// 新概念目录备好（Bundle 的 nce-catalog.json）：读目录、列书、默认选第一册。
    /// 只在第一次需要时读；读不到就报错（不崩，日常英语还能用）。
    func ensureNceReady() {
        if nceCatalogLoaded { refreshNceBooks(); return }
        nceCatalogLoaded = true
        nceLoading = true
        nceError = nil
        guard let url = Bundle.main.url(forResource: "nce-catalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(NceCatalog.self, from: data) else {
            nceLoading = false
            nceError = "新概念目录打不开（文件缺失）"
            return
        }
        nceCatalog = catalog
        nceLoading = false
        refreshNceBooks()
    }

    /// 按当前口音列书；没选过册默认选第一册（NCE1）。
    private func refreshNceBooks() {
        guard let catalog = nceCatalog else { return }
        let books = nceAccent == 0 ? catalog.us_books : catalog.uk_books
        nceBooks = books.map { $0.bookName }
        if selectedNceBook == nil || !nceBooks.contains(selectedNceBook!) {
            selectedNceBook = nceBooks.first
        }
        if let book = selectedNceBook { selectNceBook(book) }
    }

    /// 新概念路径拼完整地址：路径里有空格和 &（如 "us/NCE1/001&002.Excuse Me.lrc"），
    /// 必须按段编码（整段编会把 / 编掉；不编 URL(string:) 会因为空格返回 nil）。
    /// 实测：编完的 001%26002.Excuse%20Me.lrc 在 raw.githubusercontent.com 上回 200。
    private static func nceURL(_ path: String) -> String {
        let segAllowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "&"))
        let encoded = path.split(separator: "/").map { part in
            String(part).addingPercentEncoding(withAllowedCharacters: segAllowed) ?? String(part)
        }.joined(separator: "/")
        return NCE_RAW_BASE + encoded
    }

    // MARK: 日常英语 ESL Lab

    /// ESL 级别切换（0 初级 / 1 中级 / 2 高级），存本地；换级别后重列课。
    func selectEslLevel(_ level: Int) {
        eslLevel = level
        defaults.set(level, forKey: "learn_esl_level")
        ensureEslReady()
    }

    /// ESL 目录备好（Bundle 的 esl-catalog.json，195 课）：读目录、按级别列课。
    /// 只在第一次需要时读；读不到就报错（不崩，新概念还能用）。
    func ensureEslReady() {
        if eslCatalogLoaded { refreshEslLessons(); return }
        eslCatalogLoaded = true
        eslLoading = true
        eslError = nil
        // 恢复上次选的级别。
        eslLevel = defaults.integer(forKey: "learn_esl_level")
        if eslLevel < 0 || eslLevel > 2 { eslLevel = 0 }
        guard let url = Bundle.main.url(forResource: "esl-catalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode([EslLesson].self, from: data) else {
            eslLoading = false
            eslError = "日常英语目录打不开（文件缺失），先听新概念"
            return
        }
        eslCatalog = catalog
        eslLoading = false
        refreshEslLessons()
    }

    /// 按当前级别列课（easy / intermediate / difficult）。
    private func refreshEslLessons() {
        guard let catalog = eslCatalog else { return }
        let levelName = ["easy", "intermediate", "difficult"][eslLevel]
        eslLessons = catalog.filter { $0.level == levelName }
    }

    /// ESL 播一课：音频要带 Referer 下载到本地缓存再播（不带 Referer 回 403）；
    /// 原文对话现取 script 页，塞进 transcript，播放器卡里按句子显示。
    func playEslLesson(_ lesson: EslLesson) {
        // 同一课点两次 = 暂停/继续。
        if currentEpisode?.id == "esl-" + lesson.id, player != nil {
            togglePlay()
            return
        }
        audioError = nil
        // 4 课没有音频：直接报错，不再去下载。
        guard let audioURL = lesson.audio else {
            let ep = ListenEpisode(id: "esl-" + lesson.id, title: lesson.title,
                                audioURL: "", subtitleURL: lesson.script,
                                transcript: "", pubDate: "")
            currentEpisode = ep
            audioError = "这课没有音频（网站那边缺失），换一课试试"
            return
        }
        // 先显示课名和“正在取音频”，再去下载。
        let ep = ListenEpisode(id: "esl-" + lesson.id, title: lesson.title,
                            audioURL: audioURL, subtitleURL: lesson.script,
                            transcript: "", pubDate: "")
        currentEpisode = ep
        isResolvingAudio = true
        // 本地有缓存直接播；没有就下载（带 Referer），下好存缓存再播。
        if let localURL = eslAudioCache[audioURL] {
            isResolvingAudio = false
            startPlayer(episode: ep, audioURL: localURL.absoluteString)
            return
        }
        downloadEslAudio(audioURL) { [weak self] localURL in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isResolvingAudio = false
                guard let localURL = localURL else {
                    self.audioError = "音频下载失败（网络或 CDN 不通），检查网络后重试"
                    return
                }
                self.eslAudioCache[audioURL] = localURL
                self.startPlayer(episode: ep, audioURL: localURL.absoluteString)
            }
        }
        // 原文对话后台取，取到了填进当前集的 transcript，播放器卡里显示句子。
        fetchEslScript(lesson.script) { [weak self] dialogue in
            DispatchQueue.main.async {
                guard let self = self, let dialogue = dialogue, !dialogue.isEmpty else { return }
                guard var cur = self.currentEpisode, cur.id == "esl-" + lesson.id else { return }
                cur.transcript = dialogue
                self.currentEpisode = cur
            }
        }
    }

    /// ESL 音频下载（带 Referer，否则 CDN 回 403）：下到 Caches/esl-audio/，
    /// 文件名用音频地址的最后一部分；已下过直接回本地地址。
    private func downloadEslAudio(_ audioURL: String, completion: @escaping (URL?) -> Void) {
        guard let url = URL(string: audioURL) else { completion(nil); return }
        let fileName = url.lastPathComponent
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent("esl-audio", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let localURL = dir.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: localURL.path) {
            completion(localURL)
            return
        }
        guard !eslDownloading.contains(audioURL) else {
            // 正在下：等一会儿再看有没有下好（简单轮询一次）。
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                completion(FileManager.default.fileExists(atPath: localURL.path) ? localURL : nil)
            }
            return
        }
        eslDownloading.insert(audioURL)
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.setValue(ESL_REFERER, forHTTPHeaderField: "Referer")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        URLSession.shared.downloadTask(with: req) { [weak self] tempURL, response, _ in
            self?.eslDownloading.remove(audioURL)
            guard let tempURL = tempURL,
                  (response as? HTTPURLResponse)?.statusCode == 200 else {
                completion(nil)
                return
            }
            try? FileManager.default.removeItem(at: localURL)
            do {
                try FileManager.default.moveItem(at: tempURL, to: localURL)
                // 下完一节课的音频就约一次清理检查（1 分钟防抖）。
                LearnCache.schedulePruneCheck()
                completion(localURL)
            } catch {
                completion(nil)
            }
        }.resume()
    }

    /// ESL 原文对话：取 script 页 HTML，抽出 <p> 里的“说话人：正文”行。
    /// script 页有两种格式：<strong>名字: </strong><br />正文（初级多见），
    /// 或 <b>名字</b>: 正文（中高级多见）；两种都认。取不到回 nil。
    private func fetchEslScript(_ scriptURL: String, completion: @escaping (String?) -> Void) {
        guard let url = URL(string: scriptURL) else { completion(nil); return }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue(ESL_REFERER, forHTTPHeaderField: "Referer")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, response, _ in
            guard let data = data,
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let html = String(data: data, encoding: .utf8) else {
                completion(nil)
                return
            }
            completion(Self.parseEslScript(html))
        }.resume()
    }

    /// 从 script 页 HTML 里抽对话行：找 <p> 块，块里以 <strong>/<b> 说话人开头
    /// 的就是对话行（介绍文字、Sonix 署名那些 <p> 没有粗体说话人，不会被认进来）。
    /// 每行拼成“说话人：正文”，多行按换行拼。
    private static func parseEslScript(_ html: String) -> String? {
        let ns = html as NSString
        // <p ...>...</p> 块。
        guard let blockRe = try? NSRegularExpression(pattern: "<p[^>]*>(.*?)</p>", options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return nil }
        let blockMatches = blockRe.matches(in: html, range: NSRange(location: 0, length: ns.length))
        var lines: [String] = []
        for m in blockMatches {
            let inner = ns.substring(with: m.range(at: 1))
            // 说话人：<strong>名字: </strong> 或 <b>名字</b>: 。
            var speaker: String?
            var rest = inner
            if let s = inner.range(of: "^<strong>([^<]*?):\\s*</strong>", options: [.regularExpression, .caseInsensitive]) {
                speaker = String(inner[s]).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ":", with: "")
                rest = String(inner[s.upperBound...])
            } else if let s = inner.range(of: "^<b>([^<]*)</b>:\\s*", options: [.regularExpression, .caseInsensitive]) {
                speaker = String(inner[s]).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ":", with: "")
                rest = String(inner[s.upperBound...])
            }
            guard let sp = speaker, !sp.isEmpty else { continue }
            // 正文：去 <br />、去其余标签、解 HTML 实体。
            var text = rest.replacingOccurrences(of: "<br\\s*/?>", with: " ", options: .regularExpression)
            text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            text = text.replacingOccurrences(of: "&#8217;", with: "'").replacingOccurrences(of: "&#8216;", with: "'")
                .replacingOccurrences(of: "&#8220;", with: "\"").replacingOccurrences(of: "&#8221;", with: "\"")
                .replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&nbsp;", with: " ")
                .replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&quot;", with: "\"")
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            lines.append("\(sp): \(text)")
        }
        guard !lines.isEmpty else { return nil }
        return lines.joined(separator: "\n")
    }

    private func startPlayer(episode: ListenEpisode, audioURL: String) {
        stopPlayer()
        // 音频会话设成 .playback：否则手机静音键一开，听力就没声音
        // （音乐分区有自己的 engine 设过，但只进听力不进音乐时会话还是
        // 默认的 .soloAmbient，会被静音键掐掉——这就是“有些有声音有些没”
        // 的一种可能：进过音乐就有声、没进过就没声）。
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch { }
        guard let url = URL(string: audioURL) else { return }
        currentEpisode = episode
        listenedSecondsSession = 0
        countedMinutesSession = 0
        let item = AVPlayerItem(url: url)
        let p = AVPlayer(playerItem: item)
        p.rate = Float(playbackRate)
        player = p
        timeObserver = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] _ in
            self?.tickPlayer()
        }
        p.play()
        isPlaying = true
        // 字幕：有缓存直接显示，没有就后台识别+翻译（只跑一次）。
        loadSubtitles(for: episode)
    }

    func togglePlay() {
        guard let p = player else { return }
        if isPlaying {
            p.pause()
            isPlaying = false
        } else {
            p.rate = Float(playbackRate)
            p.play()
            isPlaying = true
        }
    }

    func seek(to seconds: Double) {
        guard let p = player else { return }
        p.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        currentTime = seconds
    }

    /// 点句子跳到大概位置：全文稿没有时间戳，按句子序号占全文比例估算。
    func seekToSentence(_ index: Int, total: Int) {
        guard duration > 0, total > 0 else { return }
        seek(to: duration * Double(index) / Double(total))
    }

    // MARK: 双语字幕

    /// 当前句下标（按 currentTime 落在哪个分段里；没字幕时为空）。
    var currentSubtitleIndex: Int? {
        guard !subtitleSegments.isEmpty, duration > 0 else { return nil }
        let t = currentTime
        for (i, seg) in subtitleSegments.enumerated() {
            if t >= seg.start && t < seg.start + seg.duration { return i }
        }
        // 播到末尾：最后一段。
        if t >= (subtitleSegments.last?.start ?? 0) { return subtitleSegments.count - 1 }
        return nil
    }

    /// 点字幕句子跳到那句开头。
    func seekToSubtitle(_ index: Int) {
        guard subtitleSegments.indices.contains(index) else { return }
        seek(to: subtitleSegments[index].start)
    }

    /// 字幕模式切换（0 英文 / 1 双语 / 2 中文），存本地。
    func setSubtitleMode(_ mode: Int) {
        subtitleMode = mode
        defaults.set(mode, forKey: "learn_subtitle_mode")
    }

    /// 给当前集准备字幕：有缓存直接用；没有就取新概念 LRC（只取一次）。
    func loadSubtitles(for episode: ListenEpisode) {
        // ESL Lab：对话原文直接从 script 页取，塞进 episode.transcript，
        // 播放器卡按句子显示（ep.sentences 兜底）；没有时间戳字幕可生成。
        if episode.id.hasPrefix("esl-") {
            subtitleSegments = []
            subtitleError = nil
            subtitleLoading = false
            return
        }
        let key = episode.subtitleURL
        if let cached = subtitleCache[key], !cached.isEmpty {
            subtitleSegments = cached
            subtitleError = nil
            subtitleLoading = false
            return
        }
        // 同一集的字幕正在生成：别把正在显示的字幕清掉，直接等它跑完
        // （旧代码先清再 return，字幕区会短暂变空白；翻译慢时空白很久）。
        guard subtitleWorkingKey != key else { return }
        subtitleSegments = []
        subtitleError = nil
        subtitleLoading = false
        // 新概念英语：subtitleURL 就是 LRC 地址，LRC 是课本原文+译文、
        // 带精确时间戳的真实双语字幕，直接取，不走语音识别+机器翻译。
        if key.hasSuffix(".lrc") {
            subtitleWorkingKey = key
            subtitleLoading = true
            Self.fetchNceLrc(urlString: key) { [weak self] segments in
                DispatchQueue.main.async {
                    guard let self = self, self.subtitleWorkingKey == key else { return }
                    self.subtitleWorkingKey = nil
                    self.subtitleLoading = false
                    guard let segments = segments, !segments.isEmpty else {
                        self.subtitleError = "字幕取不到（LRC 打不开），检查网络后重试"
                        return
                    }
                    self.subtitleSegments = segments
                    self.subtitleCache[key] = segments
                    if self.subtitleCache.count > 30, let firstKey = self.subtitleCache.keys.first {
                        self.subtitleCache.removeValue(forKey: firstKey)
                    }
                    self.persistProgress()
                }
            }
            return
        }
        // 不是 ESL、也不是新概念 LRC：没有字幕可取（VOA 已删）。
    }

    /// 取新概念 LRC 文本，解析成带时间戳的双语分段。
    /// 先走 raw.githubusercontent.com，失败（或解析为空）再走 jsDelivr 镜像（同一文件）。
    private static func fetchNceLrc(urlString: String, completion: @escaping ([SubtitleSegment]?) -> Void) {
        guard let url = URL(string: urlString) else { completion(nil); return }
        URLSession.shared.dataTask(with: url) { data, _, error in
            if let data = data, error == nil,
               let text = String(data: data, encoding: .utf8) {
                let segs = parseNceLrc(text)
                if !segs.isEmpty {
                    completion(segs)
                    return
                }
            }
            // 主源失败或解析为空，试 jsDelivr 镜像。
            guard let mirror = nceMirrorURL(urlString), let mirrorURL = URL(string: mirror) else {
                completion(nil)
                return
            }
            URLSession.shared.dataTask(with: mirrorURL) { data2, _, error2 in
                guard let data2 = data2, error2 == nil,
                      let text2 = String(data: data2, encoding: .utf8) else {
                    completion(nil)
                    return
                }
                let segs = parseNceLrc(text2)
                completion(segs.isEmpty ? nil : segs)
            }.resume()
        }.resume()
    }

    /// LRC 解析：行格式 [mm:ss.xx]英文 | 中文；[al:][ar:][ti:][by:] 是标签行，跳过。
    /// duration = 下一行 start - 本行 start（最后一行给 3 秒）。
    /// 有的行没有中文（只有英文），zh 留空，界面只显示英文。
    /// 一行挂多个时间标签时取最后一个时间（正文是最后一个 ] 之后的内容）。
    private static func parseNceLrc(_ text: String) -> [SubtitleSegment] {
        var raw: [(start: Double, en: String, zh: String?)] = []
        for line in text.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("[") else { continue }
            var rest = t
            var start: Double?
            // 连续吃掉行首的 [..]：时间标签记下（取最后一个），字母标签说明是标签行、跳过。
            while rest.hasPrefix("[") {
                guard let close = rest.firstIndex(of: "]") else { break }
                let tag = String(rest[rest.index(after: rest.startIndex)..<close])
                let parts = tag.split(separator: ":")
                if parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]) {
                    start = m * 60 + s
                    rest = String(rest[rest.index(after: close)...]).trimmingCharacters(in: .whitespaces)
                } else {
                    break
                }
            }
            guard let st = start, !rest.isEmpty else { continue }
            let segs = rest.components(separatedBy: "|")
            let en = segs.first?.trimmingCharacters(in: .whitespaces) ?? ""
            let zh = segs.count > 1 ? segs[1].trimmingCharacters(in: .whitespaces) : nil
            guard !en.isEmpty else { continue }
            raw.append((start: st, en: en, zh: (zh?.isEmpty == true ? nil : zh)))
        }
        raw.sort { $0.start < $1.start }
        return raw.enumerated().map { i, r in
            let dur: Double
            if i + 1 < raw.count {
                dur = max(0.5, raw[i + 1].start - r.start)
            } else {
                dur = 3.0
            }
            return SubtitleSegment(text: r.en, zh: r.zh, start: r.start, duration: dur)
        }
    }

    func setRate(_ rate: Double) {
        playbackRate = rate
        if isPlaying { player?.rate = Float(rate) }
    }

    /// A-B 循环：点一下记 A 点，再点一下记 B 点，第三下清除。
    func toggleLoopPoint() {
        if loopA == nil {
            loopA = currentTime
        } else if loopB == nil {
            if currentTime > loopA! { loopB = currentTime } else { loopA = currentTime }
        } else {
            loopA = nil
            loopB = nil
        }
    }

    private func tickPlayer() {
        guard let p = player, let item = p.currentItem else { return }
        let t = p.currentTime().seconds
        if t.isFinite && t >= 0 {
            // A-B 循环：播到 B 点跳回 A 点。
            if let a = loopA, let b = loopB, t >= b {
                p.seek(to: CMTime(seconds: a, preferredTimescale: 600))
                currentTime = a
            } else {
                currentTime = t
            }
            listenedSecondsSession += 0.5
            let minutes = Int(listenedSecondsSession / 60)
            if minutes > countedMinutesSession {
                totalListenedMinutes += minutes - countedMinutesSession
                countedMinutesSession = minutes
                if minutes >= 1 && !listenedToday {
                    listenedToday = true
                    updateStreak()
                }
                persistProgress()
            }
        }
        let d = item.duration.seconds
        // duration 不变时别重复写 @Published：tick 每 0.5 秒跑一次，
        // 每次赋值都会触发整页重算，哪怕值根本没变。
        if d.isFinite && d > 0 && duration != d { duration = d }
        if item.status == .failed {
            isPlaying = false
            if audioError == nil {
                audioError = "这期音频播不了，可能是网络打不开音频地址，检查代理后重试"
            }
        }
    }

    func stopPlayer() {
        if let observer = timeObserver {
            player?.removeTimeObserver(observer)
            timeObserver = nil
        }
        player?.pause()
        player = nil
        isPlaying = false
        currentTime = 0
        duration = 0
        loopA = nil
        loopB = nil
        subtitleSegments = []
        subtitleLoading = false
        subtitleError = nil
        subtitleWorkingKey = nil
    }
}
