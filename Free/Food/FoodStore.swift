// FoodStore.swift —— 美食分区状态（原生界面，不走 WebView）。
// 推荐页：内置招牌菜数据（FoodData），城市默认广州、存 UserDefaults food_city。
// 学做菜页：HowToCook（Anduin2017/HowToCook，Unlicense，374 道菜，
// 10 个分类：荤菜/素菜/主食/汤与粥/早餐/水产/甜品/饮品/半成品加工/酱料）。
// 内置数据离线优先：索引见 HowToCookBundled.swift（374 道）、详情见
// howtocook-details.json（按 path 索引），进分区直接显示，不再等网络；
// 网络只做后台刷新（jsDelivr 主、raw 兜底，15 秒超时 + iPhone UA），
// 刷新失败也不报错，只提示显示内置数据；索引本地缓存（先显示缓存再刷新）。
// 菜谱路径不手拼，从 README 链接里解析（两种形态：
// dishes/<分类>/<菜名>.md 和 dishes/<分类>/<菜名>/<菜名>.md 文件夹形态）。
// 单菜格式：预估烹饪难度（★）、预估卡路里、## 必备原料和工具（-/* bullet）、
// ## 计算、## 操作（编号步骤）、## 附加内容。
// “学做法”联动只挂确认有的 29 个菜名，其他菜名不挂、不硬凑。
import Foundation

// MARK: - HowToCook 模型

/// HowToCook 菜谱索引条目：菜名 + 分类 + README 链接里的相对路径。
/// id 用路径（唯一）；Codable 只编解码三个存储字段。
struct HowToCookRecipe: Identifiable, Codable, Hashable {
    let name: String
    let category: String
    let path: String
    var id: String { path }
}

/// 单菜解析结果：难度（★ 个数，0 = 没解析到）、卡路里原文、原料、编号步骤。
/// Codable：内置 howtocook-details.json 直接解码成它。
struct HowToCookDetail: Codable {
    let difficulty: Int
    let calories: String
    let ingredients: [String]
    let steps: [String]
}

// MARK: - 美食状态

final class FoodStore: ObservableObject {
    private let defaults = UserDefaults.standard

    /// 顶栏页签：0 推荐 / 1 学做菜。
    @Published var selectedTab = 0

    /// 推荐页：城市（默认广州，存 food_city）/ 分类（默认推荐）。
    @Published var selectedCity = "广州"
    @Published var selectedCategory = "推荐"

    /// 学做菜页：HowToCook 分类筛选（默认全部）/ 菜名搜索。
    @Published var recipeCategory = "全部"
    @Published var recipeQuery = ""

    /// HowToCook 索引（README 解析出来的全部菜谱）。
    @Published var recipes: [HowToCookRecipe] = []
    @Published var indexLoading = false
    @Published var indexError: String?
    @Published var indexCacheNote: String?

    /// 菜谱详情页（sheet）：当前打开的菜谱 + 解析结果 + 加载态。
    @Published var selectedRecipe: HowToCookRecipe?
    @Published var selectedDetail: HowToCookDetail?
    @Published var detailLoading = false

    /// HowToCook 10 个分类（README 路径第二段就是分类名，只认这 10 个）。
    static let recipeCategories = ["荤菜", "素菜", "主食", "汤与粥", "早餐", "水产", "甜品", "饮品", "半成品加工", "酱料"]

    /// README 路径第二段是英文目录名，映射到中文分类。
    /// 原代码直接按中文过滤，英文目录名一个都对不上，解析结果恒为空——这是
    /// “学做菜打不开”的第二个根因（第一个是手机网络拉不到 jsDelivr/raw）。
    static let englishCategoryMap: [String: String] = [
        "meat_dish": "荤菜", "vegetable_dish": "素菜", "staple": "主食",
        "soup": "汤与粥", "breakfast": "早餐", "aquatic": "水产",
        "dessert": "甜品", "drink": "饮品", "semi-finished": "半成品加工",
        "condiment": "酱料",
    ]

    /// “学做法”联动只挂确认有的 29 个菜名（HowToCook 索引里确实有）。
    static let learnableDishes: Set<String> = [
        "麻婆豆腐", "回锅肉", "宫保鸡丁", "鱼香肉丝", "水煮鱼", "地三鲜",
        "糖醋排骨", "可乐鸡翅", "西红柿炒鸡蛋", "紫菜蛋花汤", "西红柿鸡蛋汤",
        "蛋炒饭", "葱油拌面", "热干面", "炸酱面", "凉皮", "冰粉",
        "干锅花菜", "手撕包菜", "酸辣土豆丝", "凉拌木耳", "皮蛋豆腐",
        "玉米排骨汤", "皮蛋瘦肉粥", "小米粥", "杨枝甘露", "龟苓膏",
        "螺蛳粉", "炒河粉",
    ]

    private static let indexJsDelivrURL = "https://cdn.jsdelivr.net/gh/Anduin2017/HowToCook@master/README.md"
    private static let indexRawURL = "https://raw.githubusercontent.com/Anduin2017/HowToCook/master/README.md"

    private var ready = false
    private var indexLoadingNow = false
    /// “学做法”点的菜名：索引还没拉到时先记下，索引到后再打开。
    private var pendingLearnName: String?
    /// 单菜详情内存缓存（path → 解析结果），同一菜谱不重复拉。
    private var detailCache: [String: HowToCookDetail] = [:]

    init() {
        if let saved = defaults.string(forKey: "food_city"),
           FoodData.cities.contains(saved) {
            selectedCity = saved
        }
        if let cached = readIndexCache() {
            recipes = cached.recipes
            indexCacheNote = cacheNoteText(savedAt: cached.savedAt)
        }
        if recipes.isEmpty {
            // 内置索引兜底：离线也能看，不再报“打不开”。
            recipes = HowToCookBundled.recipes
        }
    }

    // MARK: 推荐页

    /// 当前城市 + 分类下的招牌菜（推荐 = 该城全部 55 道）。
    var dishes: [FoodDish] {
        FoodData.dishes(for: selectedCity, category: selectedCategory)
    }

    func selectCity(_ city: String) {
        guard city != selectedCity else { return }
        selectedCity = city
        defaults.set(city, forKey: "food_city")
    }

    func selectCategory(_ category: String) {
        guard category != selectedCategory else { return }
        selectedCategory = category
    }

    func selectTab(_ tab: Int) {
        guard tab != selectedTab else { return }
        selectedTab = tab
    }

    // MARK: 学做菜页

    /// 分类筛选 + 菜名搜索后的菜谱列表（搜索框输入即时过滤，374 条全量过滤不卡）。
    var filteredRecipes: [HowToCookRecipe] {
        var list = recipes
        if recipeCategory != "全部" {
            list = list.filter { $0.category == recipeCategory }
        }
        let q = recipeQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            list = list.filter { $0.name.contains(q) }
        }
        return list
    }

    func selectRecipeCategory(_ category: String) {
        guard category != recipeCategory else { return }
        recipeCategory = category
    }

    /// 这道招牌菜能不能挂“学做法”（只认 29 个确认有的菜名）。
    func canLearn(_ dishName: String) -> Bool {
        Self.learnableDishes.contains(dishName)
    }

    /// 推荐页“学做法”：切到学做菜页、搜索框预填菜名，索引里找到就直接打开菜谱；
    /// 索引还没拉到就先记下，等索引到了再打开。
    func learnRecipe(_ dishName: String) {
        selectedTab = 1
        recipeCategory = "全部"
        recipeQuery = dishName
        if let recipe = recipes.first(where: { $0.name == dishName }) {
            openRecipe(recipe)
            return
        }
        pendingLearnName = dishName
        // 索引还没拉到（或之前拉失败了）：强制重拉，到了就开菜谱；
        // 索引已在加载中时 loadIndex 会直接返回，飞行的那次回调仍会处理 pendingLearnName。
        if recipes.isEmpty {
            refresh()
        }
    }

    /// 打开菜谱详情（sheet）：内存有缓存直接用，没有就拉单菜 md（jsDelivr 主、raw 兜底）。
    func openRecipe(_ recipe: HowToCookRecipe) {
        selectedRecipe = recipe
        if let cached = detailCache[recipe.path] {
            selectedDetail = cached
            detailLoading = false
            return
        }
        // 内置详情优先：命中直接显示，离线也能打开菜谱。
        if let bundled = loadBundledDetails()[recipe.path] {
            detailCache[recipe.path] = bundled
            selectedDetail = bundled
            detailLoading = false
            return
        }
        selectedDetail = nil
        detailLoading = true
        let encodedPath = recipe.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? recipe.path
        let primary = "https://cdn.jsdelivr.net/gh/Anduin2017/HowToCook@master/\(encodedPath)"
        let fallback = "https://raw.githubusercontent.com/Anduin2017/HowToCook/master/\(encodedPath)"
        fetchText(urlString: primary) { [weak self] text in
            guard let self = self else { return }
            if let text = text {
                self.finishDetail(recipe: recipe, text: text)
                return
            }
            self.fetchText(urlString: fallback) { text2 in
                if let text2 = text2 {
                    self.finishDetail(recipe: recipe, text: text2)
                } else {
                    self.detailLoading = false
                }
            }
        }
    }

    private func finishDetail(recipe: HowToCookRecipe, text: String) {
        let detail = Self.parseDetail(markdown: text)
        detailCache[recipe.path] = detail
        detailLoading = false
        // 详情回来时用户可能已经关了 sheet，只在还是当前菜时才写进展示位。
        if recipe.path == selectedRecipe?.path {
            selectedDetail = detail
        }
    }

    // MARK: 入口

    /// 进美食分区时调一次（FoodView.onAppear 调）：先显示缓存索引，后台刷新。
    func ensureReady() {
        if ready { return }
        ready = true
        loadIndex()
    }

    /// 刷新（右上角刷新按钮 / 失败重试）：强制重拉 HowToCook 索引。
    func refresh() {
        loadIndex(force: true)
    }

    private func loadIndex(force: Bool = false) {
        if indexLoadingNow { return }
        if !force, !recipes.isEmpty { return }
        indexLoadingNow = true
        indexLoading = recipes.isEmpty
        indexError = nil
        fetchText(urlString: Self.indexJsDelivrURL) { [weak self] text in
            guard let self = self else { return }
            if let text = text {
                self.finishIndex(text: text)
                return
            }
            self.fetchText(urlString: Self.indexRawURL) { text2 in
                if let text2 = text2 {
                    self.finishIndex(text: text2)
                } else {
                    self.indexLoadingNow = false
                    self.indexLoading = false
                    if self.recipes.isEmpty {
                        self.indexError = "菜谱加载失败：HowToCook 打不开，点一下重试"
                    } else {
                        // 内置索引已在，刷新失败只提示，不报错。
                        self.indexCacheNote = "刷新失败，显示内置数据"
                    }
                }
            }
        }
    }

    private func finishIndex(text: String) {
        let parsed = Self.parseIndex(markdown: text)
        indexLoadingNow = false
        indexLoading = false
        if parsed.isEmpty {
            if recipes.isEmpty {
                indexError = "菜谱加载失败：索引解析不到菜，点一下重试"
            } else {
                indexCacheNote = "刷新失败，显示缓存"
            }
            return
        }
        recipes = parsed
        indexError = nil
        indexCacheNote = nil
        saveIndexCache(recipes: parsed)
        // “学做法”挂起的菜名：索引到了就打开。
        if let name = pendingLearnName {
            pendingLearnName = nil
            if let recipe = parsed.first(where: { $0.name == name }) {
                openRecipe(recipe)
            }
        }
    }

    // MARK: 内置详情（howtocook-details.json，按 path 索引，懒加载一次）

    private var bundledDetails: [String: HowToCookDetail]?
    private var bundledDetailsLoaded = false

    private func loadBundledDetails() -> [String: HowToCookDetail] {
        if bundledDetailsLoaded { return bundledDetails ?? [:] }
        bundledDetailsLoaded = true
        guard let url = Bundle.main.url(forResource: "howtocook-details", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([String: HowToCookDetail].self, from: data) else {
            bundledDetails = [:]
            return [:]
        }
        bundledDetails = decoded
        return decoded
    }

    // MARK: 通用请求

    /// 15 秒超时 + iPhone UA；回调统一回主线程。失败（无数据 / 非 200 / 解码失败）回 nil。
    private func fetchText(urlString: String, completion: @escaping (String?) -> Void) {
        guard let url = URL(string: urlString) else { completion(nil); return }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode
            var text: String?
            if let data = data, code == 200 {
                text = String(data: data, encoding: .utf8)
            }
            DispatchQueue.main.async { completion(text) }
        }.resume()
    }

    // MARK: 索引缓存（UserDefaults，food_howtocook_index，带时间戳）

    private struct RecipeIndexCache: Codable {
        let savedAt: Double
        let recipes: [HowToCookRecipe]
    }

    private func readIndexCache() -> RecipeIndexCache? {
        guard let d = defaults.data(forKey: "food_howtocook_index"),
              let c = try? JSONDecoder().decode(RecipeIndexCache.self, from: d) else { return nil }
        return c
    }

    private func saveIndexCache(recipes: [HowToCookRecipe]) {
        let c = RecipeIndexCache(savedAt: Date().timeIntervalSince1970, recipes: recipes)
        if let d = try? JSONEncoder().encode(c) {
            defaults.set(d, forKey: "food_howtocook_index")
        }
    }

    private func cacheNoteText(savedAt: Double) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return "已缓存 · 上次更新 \(f.string(from: Date(timeIntervalSince1970: savedAt)))"
    }

    // MARK: README 索引解析

    /// 从 README 里抓所有 `[菜名](dishes/<分类>/....md)` 链接：
    /// 分类取路径第二段，只认 10 个已知分类；同路径去重。
    /// 两种形态都认：dishes/<分类>/<菜名>.md 和
    /// dishes/<分类>/<菜名>/<菜名>.md（文件夹形态）。
    static func parseIndex(markdown: String) -> [HowToCookRecipe] {
        let pattern = "\\[([^\\]]+)\\]\\((dishes/[^)\\s]+\\.md)\\)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(markdown.startIndex..., in: markdown)
        var out: [HowToCookRecipe] = []
        var seen = Set<String>()
        for m in regex.matches(in: markdown, range: range) {
            guard m.numberOfRanges == 3,
                  let nameRange = Range(m.range(at: 1), in: markdown),
                  let pathRange = Range(m.range(at: 2), in: markdown) else { continue }
            let name = String(markdown[nameRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let path = String(markdown[pathRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = path.split(separator: "/")
            guard parts.count >= 3 else { continue }
            let dirName = String(parts[1])
            guard let category = Self.englishCategoryMap[dirName] else { continue }
            guard !name.isEmpty, seen.insert(path).inserted else { continue }
            out.append(HowToCookRecipe(name: name, category: category, path: path))
        }
        return out
    }

    // MARK: 单菜解析

    /// 解析单菜 md：全文件扫难度和卡路里；原料取“## 必备原料和工具”下的
    /// -/* bullet；步骤取“## 操作”下的非空行（编号前缀去掉）。
    static func parseDetail(markdown: String) -> HowToCookDetail {
        let lines = markdown.components(separatedBy: .newlines)
        var difficulty = 0
        var calories = ""
        var ingredients: [String] = []
        var steps: [String] = []
        var section = ""
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") {
                section = line
                continue
            }
            if difficulty == 0, line.contains("预估烹饪难度") {
                difficulty = line.filter { $0 == "★" }.count
            }
            if calories.isEmpty, line.contains("预估卡路里") {
                calories = valueAfterColon(line)
            }
            if section.hasPrefix("## 必备原料和工具") {
                if line.hasPrefix("- ") || line.hasPrefix("* ") {
                    let item = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                    if !item.isEmpty { ingredients.append(item) }
                }
            } else if section.hasPrefix("## 操作") {
                if line.isEmpty || line.hasPrefix("!") || line.hasPrefix("[") { continue }
                let step = stripStepNumber(line)
                if !step.isEmpty { steps.append(step) }
            }
        }
        return HowToCookDetail(difficulty: difficulty, calories: calories, ingredients: ingredients, steps: steps)
    }

    /// 取“：”或“:”后面的值（如“预估卡路里：610 大卡”→“610 大卡”）。
    private static func valueAfterColon(_ line: String) -> String {
        if let idx = line.firstIndex(of: "：") {
            return String(line[line.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
        }
        if let idx = line.firstIndex(of: ":") {
            return String(line[line.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
        }
        return ""
    }

    /// 去掉步骤行开头的编号（如“1. ”“2、”），没编号的原样返回。
    private static func stripStepNumber(_ line: String) -> String {
        var idx = line.startIndex
        while idx < line.endIndex, line[idx].isNumber {
            idx = line.index(after: idx)
        }
        if idx > line.startIndex {
            while idx < line.endIndex, line[idx] == "." || line[idx] == "、" || line[idx] == " " {
                idx = line.index(after: idx)
            }
            return String(line[idx...]).trimmingCharacters(in: .whitespaces)
        }
        return line
    }
}
