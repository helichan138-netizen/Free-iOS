// ToolsMBTI.swift —— MBTI 测试（答题流程 + 结果页）。
// 数据与计分约定见 MBTIData.swift（并行生成，本文件只按约定 API 引用，不改名）：
//   mbtiQuestions: [MBTIQuestion]（93 道，按 EI、SN、TF、JP 分组，每组内保持源码顺序）
//   mbtiTypes: [MBTITypeInfo]（16 型，code / name / description / strengths / growth / careers / relationship）
//   MBTIQuestion: dimension / text / optionA / optionB / optionAIsFirstPole
// 计分：按 optionAIsFirstPole 字段，不硬编码 A=第一极；每维度多数极定一位字母，
// 平局按“多则第一极、否则第二极”（即第一极不严格多于第二极时取第二极）。
// 答题进度只放 @State，测完即弃，不写 UserDefaults。
import SwiftUI

struct MBTITestView: View {

    // MARK: - 阶段

    private enum Phase {
        case tier
        case quiz
        case result
    }

    // MARK: - 档位

    private enum MBTITier: Int, CaseIterable {
        case short = 28
        case standard = 60
        case full = 93

        /// 每维度取的题数；nil 表示该维度全取（完整版）。
        var perDimension: Int? {
            switch self {
            case .short: return 7
            case .standard: return 15
            case .full: return nil
            }
        }

        var title: String {
            switch self {
            case .short: return "精简版"
            case .standard: return "标准版"
            case .full: return "完整版"
            }
        }

        var detail: String {
            switch self {
            case .short: return "约 5 分钟，快速了解自己的偏好倾向。"
            case .standard: return "约 10 分钟，兼顾速度与准确性，推荐大多数人选择。"
            case .full: return "约 15 分钟，全部题目，结果最稳定。"
            }
        }
    }

    // MARK: - 状态

    @State private var phase: Phase = .tier
    @State private var selectedTier: MBTITier = .standard
    @State private var questions: [MBTIQuestion] = []
    @State private var currentIndex: Int = 0
    /// 题 index → 选了 0 = A 或 1 = B。
    @State private var answers: [Int: Int] = [:]
    @State private var resultCode: String = ""
    @State private var resultInfo: MBTITypeInfo? = nil

    private static let disclaimer = "简化人格偏好测验，仅供自我探索。不是官方 MBTI 量表或心理诊断"

    var body: some View {
        ZStack {
            BG.ignoresSafeArea()
            switch phase {
            case .tier:
                tierView
            case .quiz:
                quizView
            case .result:
                resultView
            }
        }
    }

    // MARK: - 1. 档位选择页

    private var tierView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("MBTI测试")
                    .font(.display(26))
                    .foregroundColor(TEXT)
                Text("凭第一感觉选择更符合你的选项，没有对错之分。")
                    .font(.system(size: 14))
                    .foregroundColor(SUBTITLE)

                ForEach(MBTITier.allCases, id: \.self) { tier in
                    Button(action: { startTest(tier: tier) }) {
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Text(tier.title)
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundColor(TEXT)
                                    Text("\(tier.rawValue) 题")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(CYAN)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(CYAN.opacity(0.12))
                                        .cornerRadius(8)
                                }
                                Text(tier.detail)
                                    .font(.system(size: 14))
                                    .foregroundColor(SUBTITLE)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer()
                            Text("›")
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundColor(SUBTITLE)
                        }
                        .padding(16)
                        .background(CARD_BG)
                        .cornerRadius(16)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .stroke(BORDER, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }

                Text(Self.disclaimer)
                    .font(.system(size: 12))
                    .foregroundColor(SUBTITLE)
                    .multilineTextAlignment(.leading)
                    .padding(.top, 8)
            }
            .padding(16)
        }
    }

    // MARK: - 2. 答题页

    private var quizView: some View {
        VStack(spacing: 0) {
            if !questions.isEmpty {
                // 顶部进度。
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("第 \(currentIndex + 1) / \(questions.count) 题")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(SUBTITLE)
                        Spacer()
                        Text("\(Int(Double(currentIndex + 1) / Double(questions.count) * 100))%")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(CYAN)
                    }
                    ProgressView(
                        value: Double(currentIndex + 1),
                        total: Double(questions.count)
                    )
                    .progressViewStyle(.linear)
                    .tint(CYAN)
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        // 题干。
                        Text(questions[currentIndex].text)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(TEXT)
                            .multilineTextAlignment(.leading)
                            .lineSpacing(6)
                            .padding(.top, 24)

                        // 两个选项。
                        VStack(spacing: 14) {
                            optionButton(
                                label: questions[currentIndex].optionA,
                                choice: 0
                            )
                            optionButton(
                                label: questions[currentIndex].optionB,
                                choice: 1
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                }

                // 底部“上一题”。
                HStack {
                    Button(action: goToPrevious) {
                        HStack(spacing: 4) {
                            Text("‹")
                                .font(.system(size: 18, weight: .semibold))
                            Text("上一题")
                                .font(.system(size: 15, weight: .medium))
                        }
                        .foregroundColor(currentIndex == 0 ? DOT_OFF : CYAN)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                    .disabled(currentIndex == 0)
                    Spacer()
                }
                .padding(.bottom, 8)
            }
        }
    }

    /// 单个选项按钮：CARD_BG 卡片，选中态用 CYAN 描边。
    private func optionButton(label: String, choice: Int) -> some View {
        let isSelected = answers[currentIndex] == choice
        return Button(action: { choose(choice) }) {
            HStack {
                Text(label)
                    .font(.system(size: 17))
                    .foregroundColor(TEXT)
                    .multilineTextAlignment(.leading)
                    .lineSpacing(4)
                Spacer()
            }
            .padding(18)
            .background(CARD_BG)
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(isSelected ? CYAN : BORDER, lineWidth: isSelected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3. 结果页

    private var resultView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // 类型代码 + 中文名。
                VStack(spacing: 8) {
                    Text(resultCode)
                        .font(.display(52))
                        .foregroundColor(CYAN)
                    if let info = resultInfo {
                        Text(info.name)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(TEXT)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)

                if let info = resultInfo {
                    resultSection(title: "类型描述", body: info.description)

                    resultListSection(title: "优势", items: info.strengths)
                    resultListSection(title: "成长点", items: info.growth)
                    resultListSection(title: "适合职业", items: info.careers)
                    resultSection(title: "关系建议", body: info.relationship)
                }

                // 底部两个按钮。
                VStack(spacing: 12) {
                    Button(action: resetToTier) {
                        Text("重新测试")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(BG)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(CYAN)
                            .cornerRadius(12)
                    }
                    .buttonStyle(.plain)

                    Button(action: resetToTier) {
                        Text("换一档再测")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(TEXT)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(CARD_BG)
                            .cornerRadius(12)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(BORDER, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 8)

                Text(Self.disclaimer)
                    .font(.system(size: 12))
                    .foregroundColor(SUBTITLE)
                    .multilineTextAlignment(.leading)
                    .padding(.top, 4)
            }
            .padding(16)
        }
    }

    private func resultSection(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(TEXT)
            Text(body)
                .font(.system(size: 15))
                .foregroundColor(SUBTITLE)
                .lineSpacing(5)
                .multilineTextAlignment(.leading)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CARD_BG)
        .cornerRadius(16)
    }

    private func resultListSection(title: String, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(TEXT)
            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: 8) {
                    Text("•")
                        .foregroundColor(CYAN)
                    Text(item)
                        .foregroundColor(SUBTITLE)
                        .multilineTextAlignment(.leading)
                }
                .font(.system(size: 15))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CARD_BG)
        .cornerRadius(16)
    }

    // MARK: - 流程逻辑

    /// 从 mbtiQuestions 按 dimension 分组后各取前 N（不足取全部）再拼成答题列表。
    private func startTest(tier: MBTITier) {
        selectedTier = tier
        var list: [MBTIQuestion] = []
        for dimension in MBTIDimension.allCases {
            let group = mbtiQuestions.filter { $0.dimension == dimension }
            if let count = tier.perDimension {
                list.append(contentsOf: group.prefix(count))
            } else {
                list.append(contentsOf: group)
            }
        }
        questions = list
        currentIndex = 0
        answers = [:]
        resultCode = ""
        resultInfo = nil
        phase = .quiz
    }

    /// 选完自动进下一题；答完最后一题出结果。
    private func choose(_ choice: Int) {
        guard !questions.isEmpty, currentIndex < questions.count else { return }
        answers[currentIndex] = choice
        if currentIndex + 1 < questions.count {
            currentIndex += 1
        } else {
            finishTest()
        }
    }

    /// 回退改答案（已选答案保留，选项按钮会显示 CYAN 选中态）。
    private func goToPrevious() {
        guard currentIndex > 0 else { return }
        currentIndex -= 1
    }

    /// 按 optionAIsFirstPole 计分，拼 4 位代码后在 mbtiTypes 里找对应项。
    private func finishTest() {
        var firstCounts: [MBTIDimension: Int] = [:]
        var secondCounts: [MBTIDimension: Int] = [:]
        for (index, question) in questions.enumerated() {
            guard let choice = answers[index] else { continue }
            let choseFirstPole: Bool
            if choice == 0 {
                choseFirstPole = question.optionAIsFirstPole
            } else {
                choseFirstPole = !question.optionAIsFirstPole
            }
            if choseFirstPole {
                firstCounts[question.dimension, default: 0] += 1
            } else {
                secondCounts[question.dimension, default: 0] += 1
            }
        }
        let firstLetters: [MBTIDimension: String] = [
            .EI: "E", .SN: "S", .TF: "T", .JP: "J",
        ]
        let secondLetters: [MBTIDimension: String] = [
            .EI: "I", .SN: "N", .TF: "F", .JP: "P",
        ]
        var code = ""
        for dimension in MBTIDimension.allCases {
            let first = firstCounts[dimension, default: 0]
            let second = secondCounts[dimension, default: 0]
            // 平局取第一极：暮光源码 bb5.java case 27：firstCount >= secondCount ? 第一极 : 第二极。
            if first >= second {
                code += firstLetters[dimension, default: ""]
            } else {
                code += secondLetters[dimension, default: ""]
            }
        }
        resultCode = code
        resultInfo = mbtiTypes.first(where: { $0.code == code })
        phase = .result
    }

    /// 回档位页（两个结果按钮共用）：清空答题状态。
    private func resetToTier() {
        questions = []
        currentIndex = 0
        answers = [:]
        resultCode = ""
        resultInfo = nil
        phase = .tier
    }
}
