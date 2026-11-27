// TranslationService.swift —— 学习分区翻译：多国互译，仿苹果翻译的语言下拉。
// 引擎链（界面上标明用的是哪个）：
//   0. 百度通用翻译 API（高级版，每月 100 万字符免费；用户自己填 APP ID +
//      密钥才启用，填了就优先用它，国内直连最稳；失败再走下面的免费链）
//   1. 有道词典 jsonapi（免 key，国内直连最快；中英互译，词和常用短语准，
//      长句没有 web_trans 时回 nil，不硬翻）
//   2. Google 翻译 gtx（免 key，支持 30+ 种语言，质量最好；国内直连可能被拦）
//   3. MyMemory（免 key，到处都能通；常见句子准，生僻长句一般）
// 有道和 Google 并行跑、先回先用（之前是 Google 12 秒超时后再试 MyMemory，
// 国内 Google 不通时每次都要等 12 秒才出结果，这就是“翻译太慢”的原因）；
// 两个都没通再试 MyMemory。
//   4. 本地词典：单个英文单词先查六级词库，离线也有释义。
// 都不通时报清楚，让用户检查网络/代理。翻译记录只存本机，最多 20 条。
import AVFoundation
import CryptoKit
import Foundation

struct TranslateLanguage: Identifiable, Equatable {
    var id: String { code }
    let code: String
    let name: String
}

struct TranslateRecord: Codable, Identifiable {
    var id = UUID()
    let fromName: String
    let toName: String
    let source: String
    let result: String
    let engine: String
    let time: Date
}

final class TranslationService: ObservableObject {
    static let Languages: [TranslateLanguage] = [
        TranslateLanguage(code: "zh-CN", name: "中文（简体）"),
        TranslateLanguage(code: "zh-TW", name: "中文（繁體）"),
        TranslateLanguage(code: "en", name: "英语"),
        TranslateLanguage(code: "ja", name: "日语"),
        TranslateLanguage(code: "ko", name: "韩语"),
        TranslateLanguage(code: "fr", name: "法语"),
        TranslateLanguage(code: "de", name: "德语"),
        TranslateLanguage(code: "es", name: "西班牙语"),
        TranslateLanguage(code: "it", name: "意大利语"),
        TranslateLanguage(code: "pt", name: "葡萄牙语"),
        TranslateLanguage(code: "ru", name: "俄语"),
        TranslateLanguage(code: "ar", name: "阿拉伯语"),
        TranslateLanguage(code: "pl", name: "波兰语"),
        TranslateLanguage(code: "nl", name: "荷兰语"),
        TranslateLanguage(code: "th", name: "泰语"),
        TranslateLanguage(code: "tr", name: "土耳其语"),
        TranslateLanguage(code: "id", name: "印度尼西亚语"),
        TranslateLanguage(code: "vi", name: "越南语"),
        TranslateLanguage(code: "ms", name: "马来语"),
        TranslateLanguage(code: "hi", name: "印地语"),
        TranslateLanguage(code: "uk", name: "乌克兰语"),
        TranslateLanguage(code: "sv", name: "瑞典语"),
        TranslateLanguage(code: "da", name: "丹麦语"),
        TranslateLanguage(code: "fi", name: "芬兰语"),
        TranslateLanguage(code: "el", name: "希腊语"),
        TranslateLanguage(code: "cs", name: "捷克语"),
        TranslateLanguage(code: "hu", name: "匈牙利语"),
        TranslateLanguage(code: "ro", name: "罗马尼亚语"),
    ]

    @Published var result: String?
    @Published var engineUsed: String?
    @Published var error: String?
    @Published var isTranslating = false
    @Published var history: [TranslateRecord] = []
    /// MyMemory 提额邮箱：填了就传 de=邮箱，额度从匿名 5000 字/天提到 50000 字/天
    /// （MyMemory 官方文档，无需注册、无验证，只按邮箱计额度）。
    /// 不填就走匿名额度。只存本机 UserDefaults，不上传。
    @Published var myMemoryEmail: String = UserDefaults.standard.string(forKey: "mymemory_email") ?? "" {
        didSet {
            UserDefaults.standard.set(myMemoryEmail, forKey: "mymemory_email")
        }
    }
    /// 百度通用翻译 API（高级版，每月 100 万字符免费）：用户自己去百度翻译
    /// 开放平台注册、做个人认证、开高级版，把 APP ID 和密钥填到翻译页。
    /// 只存本机 UserDefaults，不进仓库、不上传。填了就优先用百度翻。
    @Published var baiduAppId: String = UserDefaults.standard.string(forKey: "baidu_appid") ?? "" {
        didSet {
            UserDefaults.standard.set(baiduAppId, forKey: "baidu_appid")
        }
    }
    @Published var baiduAppKey: String = UserDefaults.standard.string(forKey: "baidu_key") ?? "" {
        didSet {
            UserDefaults.standard.set(baiduAppKey, forKey: "baidu_key")
        }
    }

    private let defaults = UserDefaults.standard
    private let synth = AVSpeechSynthesizer()
    private var wordbook: [String: LearnWord]?
    private var wordbookLoaded = false
    private var currentTasks: [URLSessionDataTask] = []
    /// 翻译代次：每次新翻译 +1，旧翻译的晚到回调（取消后仍可能回来）
    /// 凭它认出自己已过期，不再碰界面状态。
    private var translateGeneration = 0

    init() {
        if let d = defaults.data(forKey: "translate_history"),
           let list = try? JSONDecoder().decode([TranslateRecord].self, from: d) {
            history = list
        }
    }

    func ensureWordbookLoaded() {
        guard !wordbookLoaded else { return }
        wordbookLoaded = true
        guard let url = Bundle.main.url(forResource: "words-daily", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([LearnWord].self, from: data) else { return }
        var map: [String: LearnWord] = [:]
        for w in list { map[w.word.lowercased()] = w }
        wordbook = map
    }

    func clearResult() {
        result = nil
        engineUsed = nil
        error = nil
    }

    func clearHistory() {
        history = []
        defaults.removeObject(forKey: "translate_history")
    }

    /// 朗读译文（按目标语言发音）。
    func speak(_ text: String, language code: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: code)
        utterance.rate = 0.45
        synth.stopSpeaking(at: .immediate)
        synth.speak(utterance)
    }

    func translate(_ rawText: String, from: TranslateLanguage, to: TranslateLanguage) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        currentTasks.forEach { $0.cancel() }
        currentTasks = []
        result = nil
        engineUsed = nil
        error = nil
        // 单个英文单词：先查本地六级词库，离线也有释义。
        if from.code == "en" || from.code == "auto" {
            let isSingleWord = text.range(of: "^[A-Za-z][A-Za-z\\-']*$", options: .regularExpression) != nil
            if isSingleWord {
                ensureWordbookLoaded()
                if let w = wordbook?[text.lowercased()] {
                    var r = w.gloss
                    if !w.phonetic.isEmpty { r = "/\(w.phonetic)/\n" + r }
                    if !w.example.isEmpty { r += "\n例：" + w.example }
                    finish(text: text, from: from, to: to, result: r, engine: "本地词典")
                    return
                }
            }
        }
        isTranslating = true
        translateGeneration += 1
        let gen = translateGeneration
        // 有道是中英词典接口，只当简体中文↔英文时用：源和目标都得是
        // 简体（zh-CN）或英文（en）。繁体（zh-TW）不能走有道——有道
        // 是查词典，简→繁它会直接回英文（面包→Bread，用户 2026-11-20
        // 18:06 报“要翻繁体怎么又出英文”）；简↔繁、繁→英、英→繁都走
        // Google / MyMemory（它们认 zh-TW，能正常出繁体）。
        let useYoudao = (from.code == "auto" || from.code == "en" || from.code == "zh-CN") && (to.code == "en" || to.code == "zh-CN")
        var engines: [(name: String, run: (@escaping (String?) -> Void) -> Void)] = []
        // 百度优先（用户选了百度高级版）：填了 APP ID + 密钥才启用，没填或
        // 语种不支持时 translateWithBaidu 直接回 nil，不拖慢后面的引擎。
        // 百度是国内接口，手机上一般比 Google 快，会先回先用。
        engines.append((name: "百度", run: { [weak self] cb in self?.translateWithBaidu(text, from: from, to: to, completion: cb) ?? cb(nil) }))
        if useYoudao {
            engines.append((name: "有道", run: { [weak self] cb in self?.translateWithYoudao(text, completion: cb) ?? cb(nil) }))
        }
        engines.append((name: "Google 翻译", run: { [weak self] cb in self?.translateWithGoogle(text, from: from, to: to, completion: cb) ?? cb(nil) }))
        if !useYoudao {
            engines.append((name: "MyMemory", run: { [weak self] cb in self?.translateWithMyMemory(text, from: from, to: to, completion: cb) ?? cb(nil) }))
        }
        raceEngines(engines, completion: { [weak self] r, engine in
            guard let self = self, gen == self.translateGeneration else { return }
            self.finish(text: text, from: from, to: to, result: r, engine: engine)
        }, onAllFailed: { [weak self] in
            guard let self = self, gen == self.translateGeneration else { return }
            // 有道/Google 都没通时再试 MyMemory（自动检测时按中英文字符猜源语言）。
            if useYoudao {
                let src = from.code == "auto" ? Self.detectSource(text) : from
                self.translateWithMyMemory(text, from: src, to: to) { mm in
                    DispatchQueue.main.async {
                        guard gen == self.translateGeneration else { return }
                        self.isTranslating = false
                        if let r = mm, !r.isEmpty {
                            self.finish(text: text, from: from, to: to, result: r, engine: "MyMemory")
                        } else {
                            self.error = "翻译服务暂时连不上（百度、有道、Google、MyMemory 都没通），检查网络或代理后重试"
                        }
                    }
                }
            } else {
                DispatchQueue.main.async {
                    guard gen == self.translateGeneration else { return }
                    self.isTranslating = false
                    self.error = "翻译服务暂时连不上（百度、Google 和 MyMemory 都没通），检查网络或代理后重试"
                }
            }
        })
    }

    // MARK: 引擎链共用小函数（之前被误删过，补回来；删了翻译就编不过）

    /// 出结果：记引擎、写界面、存一条翻译记录（本机最多 20 条）。
    /// 调用方保证在主线程（raceEngines 的回调已切回主线程）。
    private func finish(text: String, from: TranslateLanguage, to: TranslateLanguage, result: String, engine: String) {
        isTranslating = false
        self.result = result
        engineUsed = engine
        let record = TranslateRecord(fromName: from.name, toName: to.name, source: text, result: result, engine: engine, time: Date())
        history.insert(record, at: 0)
        if history.count > 20 { history = Array(history.prefix(20)) }
        if let data = try? JSONEncoder().encode(history) {
            defaults.set(data, forKey: "translate_history")
        }
    }

    /// 并行跑多个引擎，先回先用（第一个回非空结果的赢）；全失败调 onAllFailed。
    /// 回调切回主线程再调，finish 里直接改 @Published 没问题。
    private func raceEngines(_ engines: [(name: String, run: (@escaping (String?) -> Void) -> Void)], completion: @escaping (String, String) -> Void, onAllFailed: @escaping () -> Void) {
        guard !engines.isEmpty else {
            DispatchQueue.main.async { onAllFailed() }
            return
        }
        var done = false
        var remaining = engines.count
        let lock = NSLock()
        for engine in engines {
            engine.run { result in
                lock.lock()
                defer { lock.unlock() }
                guard !done else { return }
                if let result = result, !result.isEmpty {
                    done = true
                    DispatchQueue.main.async {
                        completion(result, engine.name)
                    }
                } else {
                    remaining -= 1
                    if remaining == 0 {
                        done = true
                        DispatchQueue.main.async {
                            onAllFailed()
                        }
                    }
                }
            }
        }
    }

    /// 自动检测源语言：有中文字符当简体中文，否则当英文（MyMemory 兜底时用，
    /// 它要明确的源语言码，不认 auto）。
    private static func detectSource(_ text: String) -> TranslateLanguage {
        let hasChinese = text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
        return hasChinese
            ? TranslateLanguage(code: "zh-CN", name: "中文（简体）")
            : TranslateLanguage(code: "en", name: "英语")
    }

    /// 去 HTML 标签（有道回的释义里带 <b> 之类的标记）。
    private static func stripHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    }

    /// MyMemory 请求参数：q + langpair（源|目标）+ 填了邮箱就带 de 提额。
    private func myMemoryQueryItems(_ text: String, from: TranslateLanguage, to: TranslateLanguage) -> [URLQueryItem] {
        var items = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "langpair", value: "\(from.code)|\(to.code)"),
        ]
        let email = myMemoryEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        if !email.isEmpty {
            items.append(URLQueryItem(name: "de", value: email))
        }
        return items
    }

    // MARK: 百度通用翻译 API（高级版，每月 100 万字符免费；用户自己填 APP ID + 密钥）
    // 接口：https://fanyi-api.baidu.com/api/trans/vip/translate
    // 签名 sign = MD5(appid + q + salt + 密钥)，32 位小写；拼签名时 q 不做
    // URL encode，发送请求时 URLComponents 会自动编码。单次 q 最长 6000 字节。
    // 成功回 trans_result[0].dst；失败回 error_code（如 54001 签名错、
    // 54004 余额不足、58001 语种不支持），一律当失败、交给别的引擎兜底。

    /// App 语言码 → 百度语种码。非常见语种（高级版调不了）回 nil，跳过百度。
    private static func baiduLangCode(_ code: String) -> String? {
        switch code {
        case "auto": return "auto"
        case "zh-CN": return "zh"
        case "zh-TW": return "cht"
        case "en": return "en"
        case "ja": return "jp"
        case "ko": return "kor"
        case "fr": return "fra"
        case "de": return "de"
        case "es": return "spa"
        case "it": return "it"
        case "pt": return "pt"
        case "ru": return "ru"
        case "ar": return "ara"
        case "pl": return "pl"
        case "nl": return "nl"
        case "th": return "th"
        case "tr": return "tr"
        case "id": return "id"
        case "vi": return "vie"
        case "ms": return "may"
        case "hi": return "hi"
        case "uk": return "uk"
        case "sv": return "swe"
        case "da": return "dan"
        case "fi": return "fin"
        case "el": return "el"
        case "cs": return "cs"
        case "hu": return "hu"
        case "ro": return "rom"
        default: return nil
        }
    }

    /// MD5 小写 hex（CryptoKit 的 Insecure.MD5，iOS 13+ 可用）。
    private static func md5Hex(_ s: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(s.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func translateWithBaidu(_ text: String, from: TranslateLanguage, to: TranslateLanguage, completion: @escaping (String?) -> Void) {
        let appId = baiduAppId.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = baiduAppKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !appId.isEmpty, !key.isEmpty else { completion(nil); return }
        guard let fromCode = Self.baiduLangCode(from.code), let toCode = Self.baiduLangCode(to.code) else {
            completion(nil); return
        }
        guard text.utf8.count <= 6000 else { completion(nil); return }
        let salt = String(Int.random(in: 100000...999999))
        let sign = Self.md5Hex(appId + text + salt + key)
        var comps = URLComponents(string: "https://fanyi-api.baidu.com/api/trans/vip/translate")!
        comps.queryItems = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "from", value: fromCode),
            URLQueryItem(name: "to", value: toCode),
            URLQueryItem(name: "appid", value: appId),
            URLQueryItem(name: "salt", value: salt),
            URLQueryItem(name: "sign", value: sign),
        ]
        guard let url = comps.url else { completion(nil); return }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        let task = URLSession.shared.dataTask(with: req) { data, response, _ in
            guard let data = data,
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = json["trans_result"] as? [[String: Any]],
                  let dst = results.first?["dst"] as? String, !dst.isEmpty else {
                completion(nil)
                return
            }
            completion(dst)
        }
        currentTasks.append(task)
        task.resume()
    }

    // MARK: 有道词典 jsonapi（免 key，国内直连快；中英互译）
    // 词典接口：词和常用短语有 web_trans 直译；长句没有 web_trans 时回 nil，
    // 交给 Google/MyMemory 去翻，不硬翻。实测（2026-11-19）：
    // Hello world → 你好世界（1.5s），你好世界 → hello world，学习 → learning；
    // "Good morning, how are you?" 这种整句无 web_trans，回 nil。
    private func translateWithYoudao(_ text: String, completion: @escaping (String?) -> Void) {
        var comps = URLComponents(string: "https://dict.youdao.com/jsonapi")!
        comps.queryItems = [URLQueryItem(name: "q", value: text)]
        guard let url = comps.url else { completion(nil); return }
        var req = URLRequest(url: url, timeoutInterval: 6)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        let task = URLSession.shared.dataTask(with: req) { data, response, _ in
            guard let data = data,
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                completion(nil)
                return
            }
            // web_trans：第一条 @same 且 key 对得上的就是直译；没有就取第一条。
            if let wt = json["web_trans"] as? [String: Any],
               let list = wt["web-translation"] as? [[String: Any]], !list.isEmpty {
                let key = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let picked = list.first { ($0["@same"] as? String) == "true" && (($0["key"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key) } ?? list[0]
                if let trans = picked["trans"] as? [[String: Any]],
                   let value = trans.first?["value"] as? String, !value.isEmpty {
                    completion(Self.stripHTML(value))
                    return
                }
            }
            // 单个词：ec 词典释义的第一条。
            if let ec = json["ec"] as? [[String: Any]],
               let word = ec.first?["word"] as? [String: Any],
               let trs = word["trs"] as? [[String: Any]],
               let tr = trs.first?["tr"] as? [String: Any],
               let l = tr["l"] as? [String: Any],
               let items = l["i"] as? [String], let first = items.first, !first.isEmpty {
                completion(Self.stripHTML(first))
                return
            }
            completion(nil)
        }
        currentTasks.append(task)
        task.resume()
    }

    // MARK: Google gtx（免 key）

    private func translateWithGoogle(_ text: String, from: TranslateLanguage, to: TranslateLanguage, completion: @escaping (String?) -> Void) {
        var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single")!
        comps.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: from.code),
            URLQueryItem(name: "tl", value: to.code),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text),
        ]
        guard let url = comps.url else { completion(nil); return }
        var req = URLRequest(url: url, timeoutInterval: 6)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        let task = URLSession.shared.dataTask(with: req) { data, response, _ in
            guard let data = data,
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [Any],
                  let segments = json.first as? [[Any]] else {
                completion(nil)
                return
            }
            let out = segments.compactMap { $0.first as? String }.joined()
            completion(out.isEmpty ? nil : out)
        }
        currentTasks.append(task)
        task.resume()
    }

    // MARK: MyMemory（免 key，匿名 500 字符以内）

    private func translateWithMyMemory(_ text: String, from: TranslateLanguage, to: TranslateLanguage, completion: @escaping (String?) -> Void) {
        guard text.count <= 450 else { completion(nil); return }
        var comps = URLComponents(string: "https://api.mymemory.translated.net/get")!
        comps.queryItems = myMemoryQueryItems(text, from: from, to: to)
        guard let url = comps.url else { completion(nil); return }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        let task = URLSession.shared.dataTask(with: req) { data, response, _ in
            guard let data = data,
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rd = json["responseData"] as? [String: Any],
                  let translated = rd["translatedText"] as? String,
                  !translated.isEmpty else {
                completion(nil)
                return
            }
            if translated.contains("QUERY LENGTH LIMIT EXCEEDED") || translated.contains("INVALID") || translated.contains("MYMEMORY WARNING") {
                completion(nil)
                return
            }
            completion(translated)
        }
        currentTasks.append(task)
        task.resume()
    }
}
