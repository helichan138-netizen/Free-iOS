// FoodView.swift —— 美食分区原生界面（推荐 / 学做菜）。
// 顶栏照 NewsView：返回箭头 40x40 + 标题“美食”，右上角刷新和房子键，
// 房子键调 onHomeClick 回主页；选中态用美食橙 SECTION_COLORS[4]。
// 推荐页：城市选择器横向滚动 chip + 分类横条 + 招牌菜列表（菜名/介绍/
// 价格区间/推荐去处；29 个确认有的菜名挂“学做法”，点进学做菜页开菜谱）。
// 学做菜页：HowToCook 分类筛选 + 菜名搜索 + 菜谱列表，点进详情 sheet
// 看难度/卡路里/原料和编号步骤。数据见 FoodStore（内置招牌菜 + HowToCook）。
import SwiftUI

private let FOOD_ACCENT = SECTION_COLORS[4]

struct FoodView: View {
    @ObservedObject var store: FoodStore
    let onHomeClick: () -> Void

    init(store: FoodStore, onHomeClick: @escaping () -> Void) {
        self.store = store
        self.onHomeClick = onHomeClick
    }

    private let tabs = ["推荐", "学做菜"]

    var body: some View {
        VStack(spacing: 0) {
            topBar
            tabBar
            if store.selectedTab == 0 {
                recommendTab
            } else {
                cookTab
            }
            Spacer()
        }
        .background(BG)
        .onAppear { store.ensureReady() }
        .onChange(of: store.selectedRecipe) { newValue in
            if newValue == nil { store.selectedDetail = nil }
        }
        .sheet(item: $store.selectedRecipe) { recipe in
            RecipeDetailSheet(store: store, recipe: recipe)
        }
    }

    // MARK: 顶栏（返回键 + 标题“美食” + 刷新键 + 主页键）
    private var topBar: some View {
        HStack {
            Button(action: onHomeClick) {
                Image(systemName: "arrow.backward")
                    .font(.system(size: 20))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            Text("美食")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(TEXT)
            Spacer()
            Button(action: { store.refresh() }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 18))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            Button(action: onHomeClick) {
                Image(systemName: "house")
                    .font(.system(size: 20))
                    .foregroundColor(TEXT)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: 标签栏（照 NewsView：选中态橙字 + 2pt 橙下划线）
    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(0..<tabs.count, id: \.self) { tab in
                Button {
                    store.selectTab(tab)
                } label: {
                    VStack(spacing: 6) {
                        Text(tabs[tab])
                            .font(.display(15))
                            .foregroundColor(store.selectedTab == tab ? FOOD_ACCENT : SUBTITLE)
                        Rectangle()
                            .fill(store.selectedTab == tab ? FOOD_ACCENT : Color.clear)
                            .frame(height: 2)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .background(BG)
    }

    // MARK: 通用 chip 行（照 NewsView 热榜子源 chips：选中态橙底白字）
    private func chipRow(items: [String], selected: String, onSelect: @escaping (String) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items, id: \.self) { item in
                    Button(item) { onSelect(item) }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(selected == item ? .white : TEXT)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(selected == item ? FOOD_ACCENT : SURFACE)
                        .cornerRadius(12)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    // MARK: 推荐页（城市 chip + 分类 chip + 招牌菜列表）
    private var recommendTab: some View {
        VStack(spacing: 0) {
            chipRow(items: FoodData.cities, selected: store.selectedCity) { store.selectCity($0) }
            chipRow(items: FoodData.categories, selected: store.selectedCategory) { store.selectCategory($0) }
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(store.dishes) { dish in
                        dishCard(dish)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
    }

    /// 招牌菜卡片：菜名 + 价格区间 / 介绍 / 去处 + “学做法”（只挂 29 个确认有的菜名）。
    private func dishCard(_ dish: FoodDish) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(dish.name)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(TEXT)
                Spacer()
                Text(dish.price)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(FOOD_ACCENT)
            }
            Text(dish.intro)
                .font(.system(size: 13))
                .foregroundColor(SUBTITLE)
                .lineLimit(2)
            HStack {
                Text("去处：\(dish.place)")
                    .font(.system(size: 12))
                    .foregroundColor(SUBTITLE)
                Spacer()
                if store.canLearn(dish.name) {
                    Button("学做法") { store.learnRecipe(dish.name) }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(FOOD_ACCENT)
                }
            }
        }
        .padding(12)
        .background(CARD_BG)
        .cornerRadius(12)
    }

    // MARK: 学做菜页（分类筛选 + 菜名搜索 + 菜谱列表）
    private var cookTab: some View {
        VStack(spacing: 0) {
            chipRow(items: ["全部"] + FoodStore.recipeCategories, selected: store.recipeCategory) { store.selectRecipeCategory($0) }
            searchRow
            if let note = store.indexCacheNote, !store.recipes.isEmpty {
                Text(note)
                    .font(.system(size: 12))
                    .foregroundColor(.orange)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
            }
            if store.indexLoading && store.recipes.isEmpty {
                ProgressView("正在加载菜谱…")
                    .padding(.top, 30)
            } else if let err = store.indexError, store.recipes.isEmpty {
                VStack(spacing: 12) {
                    Text(err)
                        .font(.system(size: 14))
                        .foregroundColor(SUBTITLE)
                        .multilineTextAlignment(.center)
                    Button("点一下重试") { store.refresh() }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(FOOD_ACCENT)
                }
                .padding(.top, 30)
                .padding(.horizontal, 24)
            } else if store.filteredRecipes.isEmpty {
                Text(store.recipes.isEmpty ? "这里暂时没有内容" : "没找到这道菜，换个名字试试")
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)
                    .padding(.top, 30)
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(store.filteredRecipes) { recipe in
                            Button { store.openRecipe(recipe) } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(recipe.name)
                                            .font(.system(size: 16, weight: .medium))
                                            .foregroundColor(TEXT)
                                        Text(recipe.category)
                                            .font(.system(size: 12))
                                            .foregroundColor(SUBTITLE)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(SUBTITLE)
                                }
                                .padding(12)
                                .background(CARD_BG)
                                .cornerRadius(12)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
        }
    }

    /// 菜名搜索框：输入即时过滤；有内容时显示清除键。
    private var searchRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14))
                .foregroundColor(SUBTITLE)
            TextField("搜菜名，如 麻婆豆腐", text: $store.recipeQuery)
                .font(.system(size: 14))
                .foregroundColor(TEXT)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            if !store.recipeQuery.isEmpty {
                Button {
                    store.recipeQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundColor(SUBTITLE)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(SURFACE)
        .cornerRadius(10)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }
}

// MARK: - 菜谱详情 sheet

/// 点菜谱行弹出的详情：难度（★）/ 卡路里 / 必备原料和工具 / 编号步骤。
/// 自定义头栏（标题 + 关闭键），不用 NavigationView，和 App 的自定义导航保持一致。
private struct RecipeDetailSheet: View {
    @ObservedObject var store: FoodStore
    let recipe: HowToCookRecipe
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(recipe.name)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(TEXT)
                Spacer()
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(TEXT)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            if store.detailLoading {
                ProgressView("正在加载菜谱…")
                    .padding(.top, 40)
                Spacer()
            } else if let detail = store.selectedDetail {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        metaRow(detail: detail)
                        if !detail.ingredients.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("必备原料和工具")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(TEXT)
                                ForEach(detail.ingredients, id: \.self) { item in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text("•")
                                            .foregroundColor(FOOD_ACCENT)
                                        Text(item)
                                            .foregroundColor(TEXT)
                                    }
                                    .font(.system(size: 14))
                                }
                            }
                        }
                        if !detail.steps.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("操作")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(TEXT)
                                ForEach(Array(detail.steps.enumerated()), id: \.offset) { index, step in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text("\(index + 1).")
                                            .foregroundColor(FOOD_ACCENT)
                                        Text(step)
                                            .foregroundColor(TEXT)
                                    }
                                    .font(.system(size: 14))
                                }
                            }
                        }
                        if detail.ingredients.isEmpty && detail.steps.isEmpty {
                            Text("这道菜的菜谱暂时解析不出来，可能是源文件格式变了")
                                .font(.system(size: 14))
                                .foregroundColor(SUBTITLE)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            } else {
                VStack(spacing: 12) {
                    Text("菜谱加载失败，可能是网络问题")
                        .font(.system(size: 14))
                        .foregroundColor(SUBTITLE)
                        .multilineTextAlignment(.center)
                    Button("点一下重试") { store.openRecipe(recipe) }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(FOOD_ACCENT)
                }
                .padding(.top, 40)
                .padding(.horizontal, 24)
                Spacer()
            }
        }
        .background(BG)
    }

    /// 难度（★，0 星显示“未知”）+ 预估卡路里。
    private func metaRow(detail: HowToCookDetail) -> some View {
        HStack(spacing: 16) {
            if detail.difficulty > 0 {
                Text("难度：\(String(repeating: "★", count: detail.difficulty))\(String(repeating: "☆", count: max(0, 5 - detail.difficulty)))")
            } else {
                Text("难度：未知")
            }
            if !detail.calories.isEmpty {
                Text("预估卡路里：\(detail.calories)")
            }
            Spacer()
        }
        .font(.system(size: 13))
        .foregroundColor(SUBTITLE)
    }
}
