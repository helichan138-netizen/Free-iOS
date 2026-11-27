//  MBTIData.swift
//  Free
//
//  MBTI 题库与 16 型解读，数据全部由脚本从暮光工具箱 4.1.0 的 JADX 源码解析生成，
//  未手抄：题库见 defpackage/fw5.java，16 型解读见 defpackage/dw5.java。
//
//  题量三档（答题界面按 mbtiQuestions 分组取前 N 实现，不由本文件切片）：
//    精简 28 题 ＝ 每维度前 7 道；标准 60 题 ＝ 每维度前 15 道；
//    完整 93 题 ＝ 全部（EI 24、SN 23、TF 23、JP 23）。
//  三档取数与暮光 fw5.java 静态块一致：按版本序数取每维度前 7 / 15 / 24 道
//  （完整档取 24 时按实际题数截断，EI 24、其余三维度各 23，共 93 道）。
//
//  计分映射（源码实测确认，不是假设）：
//    选项 A 计入维度的第一极（E / S / T / J），选项 B 计入第二极（I / N / F / P）；
//    每维度先计 A 数与 B 数，得分高者取胜，平局取第一极。
//    证据链（暮光 defpackage）：
//    · yv5.java：EI('E','I')、SN('S','N')、TF('T','F')、JP('J','P'),
//      字段 a 为第一极字符、b 为第二极字符；
//    · xx3.java case 17：选项按钮显示 wv5 == wv5.b(A) ? ew5.d(optionA) : ew5.e(optionB)；
//    · c43.java case 25：点按后把该 wv5（A 或 B）存入答卷；
//    · jb5.java u()：每维度 firstCount ＝ 选 A 的题数，secondCount ＝ 选 B 的题数；
//    · bb5.java case 27：类型码取 firstCount >= secondCount ? yv5.a : yv5.b。
//  因此下面所有题目的 optionAIsFirstPole 均为 true。
//
//  注意：本测试为自测娱乐性质，结果页须自声明非官方量表，不宣称官方 MBTI 结果。

enum MBTIDimension: String, CaseIterable {
    case EI, SN, TF, JP
}

struct MBTIQuestion {
    let dimension: MBTIDimension
    let text: String
    let optionA: String
    let optionB: String
    /// 选项 A 是否对应维度的第一极（E/S/T/J）。若源码未找到映射，此值全为 true（即假设 A=第一极）。
    let optionAIsFirstPole: Bool
}

let mbtiQuestions: [MBTIQuestion] = [
    MBTIQuestion(dimension: .EI, text: "走进一个不太熟悉的聚会，你通常怎样开始？", optionA: "找个人聊起来，再逐渐认识其他人", optionB: "先和认识的人待在一起，慢慢适应", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "忙碌了一整天，你更想怎样恢复精神？", optionA: "约人碰面或一起活动", optionB: "留一段安静、不被打扰的时间", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "遇到难题时，哪种方式更能帮你理清头绪？", optionA: "说出来，在交流中找到方向", optionB: "先自己想清楚，再听取意见", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "在一个新群体里，你较常处于哪种状态？", optionA: "愿意先发起话题", optionB: "等待合适的话题再加入", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "什么样的工作氛围更适合你？", optionA: "能随时与他人交流协作", optionB: "有完整的独立思考时间", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "一件开心的事发生后，你通常会？", optionA: "马上找人分享这个时刻", optionB: "先细细体会，再告诉少数人", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "说起交友，你更接近哪种情况？", optionA: "喜欢不断扩展认识的人", optionB: "更珍惜少量稳定而深入的关系", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "第一次参加兴趣小组，你更倾向于？", optionA: "通过主动交流熟悉成员", optionB: "通过观察和共同活动慢慢熟悉", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "生活中碰到一个疑问，你的第一反应是？", optionA: "找个人一起讨论看看", optionB: "自己查找资料或想一想", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "在集体讨论里，你的想法通常如何形成？", optionA: "发言的过程中越来越清楚", optionB: "想得比较清楚以后才表达", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "压力大时，哪种支持对你更直接？", optionA: "有人陪着聊聊、一起面对", optionB: "先给我独自调整的空间", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "工作陷入停滞时，你较常怎样做？", optionA: "尽早与同伴交换思路", optionB: "先独立尝试一轮再寻求帮助", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "同样一件事，哪种沟通方式让你更自在？", optionA: "通话或当面聊，及时互动", optionB: "文字沟通，给自己一点组织时间", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "独处一阵子以后，你常常觉得？", optionA: "该找人互动一下了", optionB: "这样的状态很舒服，还想继续", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "别人初次认识你时，更容易看到哪一面？", optionA: "比较健谈，容易熟络", optionB: "比较安静，熟悉后才展开", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "和很多人相处数小时后，你通常？", optionA: "仍愿意继续聊或安排下个活动", optionB: "想暂时退开，安静地恢复精力", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "表达一个尚未成形的想法，你更习惯？", optionA: "边讲边梳理", optionB: "先在心里整理好", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "原本的独处时间被朋友临时来访打断，你通常？", optionA: "很容易切换到一起活动的状态", optionB: "需要一点时间，才愿意切换状态", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "面对一个新机会，你更容易被什么吸引？", optionA: "接触新的人与外部体验", optionB: "独立研究和深入投入的空间", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "团队休息时，你更可能选择？", optionA: "和大家聊点工作之外的事", optionB: "自己放松一会儿再回到团队", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "需要向许多人介绍自己时，你通常？", optionA: "能在现场互动中逐渐进入状态", optionB: "喜欢提前准备，减少临场的不确定", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "安排周末时，你更偏好？", optionA: "有一些共同活动和见面安排", optionB: "留有充足的个人时间", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "与陌生人沟通的任务落到你身上时，你觉得？", optionA: "可以直接开始，聊着就熟悉了", optionB: "最好先了解情况再开口", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .EI, text: "一天中最让你感到充电的时刻，往往是？", optionA: "与合得来的人热烈交流", optionB: "一个人沉浸在喜欢的事情里", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "学习一项新技能，你更希望先得到什么？", optionA: "清楚的步骤和可操作的示例", optionB: "整体原理和它能带来的可能性", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "描述一段经历时，你更自然地关注？", optionA: "发生过的细节、场景和顺序", optionB: "它意味着什么，以及让你想到什么", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "面对新任务，你更愿意从哪里入手？", optionA: "已有资料、明确要求和实际情况", optionB: "尝试不同思路，设想新的做法", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "评价一个方案时，你首先留意？", optionA: "它是否可行，细节是否站得住", optionB: "它是否有新意，能否打开局面", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "哪类话题更容易让你投入？", optionA: "具体经验、日常见闻和实用技巧", optionB: "抽象概念、未来趋势和假设", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "处理熟悉的问题时，你通常？", optionA: "先采用经过验证的方法", optionB: "愿意试试不一样的解决方式", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "阅读一份资料，你更容易记住？", optionA: "明确的数据和具体例子", optionB: "核心观点及观点之间的联系", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "别人交代工作时，你更希望听到？", optionA: "具体要做什么，标准是什么", optionB: "为什么要做，整体目标是什么", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "观察一个新环境，你先注意到？", optionA: "能看到、听到的实际细节", optionB: "整体氛围与隐藏的关联", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "做决定时，哪类信息让你更有把握？", optionA: "亲身经历和可核实的事实", optionB: "对整体模式的理解与直觉", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "讨论一项改进，你更常提出？", optionA: "怎样把现有流程做扎实", optionB: "能否换一个出发点重新设计", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "解释复杂概念时，你比较喜欢？", optionA: "用具体事例逐步说明", optionB: "用类比、模型和整体框架说明", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "做一个长期规划，你更倾向于？", optionA: "先立足现有资源和现实约束", optionB: "先描绘理想图景，再寻找路径", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "面对一条新消息，你较常追问？", optionA: "证据和具体细节是什么", optionB: "它背后的趋势和意义是什么", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "哪种创作任务更吸引你？", optionA: "把真实对象准确而细致地呈现", optionB: "构想现实中还不存在的东西", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "在工作里，你更享受哪类过程？", optionA: "将明确的事项一步步做好", optionB: "把模糊的想法连成新的方案", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "看完一本书，你更愿意与人分享？", optionA: "书里的具体内容和实用收获", optionB: "引发的联想和新的问题", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "接到模糊的要求时，你倾向于？", optionA: "把条件和细节逐一问清", optionB: "先尝试推测意图并探索可能", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "对未来的考虑，你更常想到？", optionA: "眼前行动会产生的实际结果", optionB: "多种尚未发生的可能路线", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "在团队里，你较常提醒大家？", optionA: "别漏掉现实中的关键细节", optionB: "别忽略新的方向和机会", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "选择学习材料时，你更看重？", optionA: "内容实在，能直接应用", optionB: "启发思考，帮助形成新理解", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "遇到没有先例的问题，你更愿意？", optionA: "寻找相近经验并谨慎验证", optionB: "大胆提出假设再逐步探索", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .SN, text: "你更认同哪种做事起点？", optionA: "先把已知的事情弄准确", optionB: "先想想还有哪些未知可能", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "两种方案发生冲突时，你首先比较？", optionA: "逻辑、证据与统一的判断标准", optionB: "对相关人的影响与各自的需要", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "朋友诉说烦恼时，你自然的第一反应是？", optionA: "分析原因，帮忙寻找解决方法", optionB: "先理解他的感受，让他被听见", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "给他人反馈时，你更重视？", optionA: "直接指出问题，保证信息准确", optionB: "选择合适的表达，照顾对方感受", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "团队做一个艰难决定，你倾向于？", optionA: "按照原则评估，即使结论不讨喜", optionB: "兼顾关系与处境，寻找大家能接受的方式", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "你更容易被哪种论证说服？", optionA: "条理严密，经得起检验", optionB: "体现价值立场，也理解人的处境", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "讨论中出现分歧，你更容易关注？", optionA: "谁的推理与事实更可靠", optionB: "各方在意什么，如何互相理解", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "评价一件工作时，你更先看到？", optionA: "目标是否达成，方法是否有效", optionB: "投入是否被尊重，合作是否良好", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "当朋友需要一个不容易听到的意见，你会？", optionA: "坦诚给出自己的客观判断", optionB: "先考虑怎样表达才不会伤害关系", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "制定共同规则时，你更强调？", optionA: "标准清楚，对所有人一视同仁", optionB: "考虑不同背景，保留体谅的余地", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "你希望别人认可你更多的是？", optionA: "判断能力和解决问题的实力", optionB: "理解他人和建立连接的能力", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "面对一个人的失误，你首先想了解？", optionA: "事情为什么出错，怎样防止再次发生", optionB: "他当时的处境，需要什么支持", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "发生争论后，你较常先做什么？", optionA: "梳理争论本身，判断哪些观点成立", optionB: "修复不舒服的感受与关系", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "帮助他人选择时，你更倾向于？", optionA: "列出利弊，让决定更合理", optionB: "了解他真正重视什么，让选择更贴合他", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "一项安排效率高但让人不舒服，你更倾向于？", optionA: "先确认是否有必要，再解释其合理性", optionB: "先调整人的体验，再权衡效率", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "你对批评的第一理解通常是？", optionA: "它提供了可以改进的信息", optionB: "它也传递着对人与关系的态度", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "在一个紧急任务里，你更容易优先？", optionA: "聚焦关键目标，迅速分清轻重", optionB: "关注成员状态，确保大家得到支持", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "看一段有争议的故事，你更想讨论？", optionA: "行为是否合理，论据是否充分", optionB: "人物的动机、感受与价值冲突", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "哪种情况更容易令你不满？", optionA: "论证不清，处理方式前后矛盾", optionB: "缺乏尊重，人的需求被忽略", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "做重要决定，你希望自己做到？", optionA: "尽量不受一时情绪影响", optionB: "不违背内心价值与对人的关怀", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "协助解决矛盾时，你更擅长？", optionA: "把事实与争议点分开说清楚", optionB: "让双方感受到理解并愿意靠近", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "选择合作伙伴时，你更先看重？", optionA: "能力、可靠的判断与清楚的分工", optionB: "价值观契合与相互支持的关系", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "与人沟通一个结论时，你更在意？", optionA: "结论本身是否准确而一致", optionB: "结论怎样影响对方以及彼此关系", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .TF, text: "当原则与特殊处境冲突，你较常选择？", optionA: "先维护清楚一致的标准", optionB: "先理解具体的人，再灵活处理", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "一个任务确定后，你更喜欢？", optionA: "先列好步骤和时间安排", optionB: "先着手尝试，再根据情况调整", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "面对截止日期，你通常？", optionA: "尽早完成，让后面的时间更从容", optionB: "随着期限靠近，逐渐集中精力", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "整理个人物品时，你更倾向于？", optionA: "让它们各有固定的位置", optionB: "保持自己用起来方便的摆放方式", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "准备一次旅行时，你更愿意？", optionA: "出发前把关键行程安排好", optionB: "定好大方向，途中再决定细节", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "原定计划临时有变，你的第一反应往往是？", optionA: "希望尽快重新确定安排", optionB: "愿意看看变化会带来什么", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "需要做选择时，你通常更希望？", optionA: "及时定下来，进入执行", optionB: "再留一点时间，看看其他可能", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "面对一项大型任务，你更习惯？", optionA: "拆成阶段，按进度推进", optionB: "根据灵感和实际情况灵活推进", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "去商店买东西，你更接近？", optionA: "带着需要购买的清单", optionB: "边逛边决定，接受意外发现", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "加入一个新项目，你首先想确定？", optionA: "职责、里程碑和交付时间", optionB: "探索空间以及可以尝试的方向", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "对于现有流程，你更倾向于？", optionA: "明确遵循，保证行动有序", optionB: "视情况调整，不被流程限制", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "你的文件通常怎样管理？", optionA: "有清楚的分类，定期整理", optionB: "随用随存，需要时再查找", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "一件事情还没有结论时，你通常？", optionA: "希望尽快把它解决", optionB: "可以先放着，等更多信息出现", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "同时出现几件要做的事，你倾向于？", optionA: "排好次序，一项项完成", optionB: "灵活切换，按当下状态推进", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "平常的生活节奏，你更喜欢？", optionA: "比较规律，有可预期的安排", optionB: "留有弹性，不必每天一样", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "一个长假即将到来，你通常？", optionA: "提前把重要活动定下来", optionB: "临近时再决定，保留自由", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "收到一项新工作，你更可能？", optionA: "先确认步骤再开始", optionB: "先做一些，再逐步形成步骤", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "实际进展偏离安排时，你会？", optionA: "主动校正，让任务回到轨道", optionB: "重新观察，必要时改变原来的轨道", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "完成一件事情后，你更常有的感觉是？", optionA: "已经告一段落，可以安心收尾", optionB: "还可以再试试别的做法", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "面对许多备选方案，你更希望？", optionA: "缩小范围，尽快作出选择", optionB: "多留几个，避免过早失去机会", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "与朋友商量见面，你更愿意？", optionA: "事先约好时间与地点", optionB: "临近时再商量，随当时情况决定", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "你更喜欢哪种一天？", optionA: "重要事项都有安排，节奏清楚", optionB: "可以顺着兴趣与变化自然展开", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "处理工作时，哪种优势更像你？", optionA: "有序推进，让交付稳定可预期", optionB: "快速适应，在变化中找到办法", optionAIsFirstPole: true),
    MBTIQuestion(dimension: .JP, text: "突然多出半天空闲，你更可能？", optionA: "安排一件原本想完成的事", optionB: "暂时不安排，看看当时想做什么", optionAIsFirstPole: true),
]

struct MBTITypeInfo {
    let code: String
    let name: String
    let description: String
    let strengths: [String]
    let growth: [String]
    let careers: [String]
    let relationship: String
}

let mbtiTypes: [MBTITypeInfo] = [
    MBTITypeInfo(code: "INTJ", name: "建筑师", description: "你可能习惯先理解系统，再寻找长期可行的方向。独立思考与清晰目标能给你动力，比起反复讨论，更愿意让想法形成可执行的结构。也不必要求每次决定都拥有完美的答案。", strengths: ["从复杂信息中提炼长期方向", "独立研究并持续改进方案", "在目标明确时保持专注"], growth: ["为不确定性留出试错空间", "表达结论时，也说出对他人处境的理解"], careers: ["系统设计", "研究分析", "战略规划"], relationship: "关系中可能重视可靠、真诚与独立空间。可以把关心说得具体一些，也邀请对方分享不完全理性的感受。"),
    MBTITypeInfo(code: "INTP", name: "逻辑学家", description: "你可能喜欢追问事物为什么成立，并在不同想法之间寻找联系。探索本身就能带来满足，而过早定下唯一结论可能令你失去兴趣。给想法安排一次小规模实践，能帮助它走出脑海。", strengths: ["发现问题中的逻辑缺口", "从不同角度构建解释", "愿意修正原有理解"], growth: ["用小期限把探索转成可交付的成果", "确认沟通对象此刻需要分析还是陪伴"], careers: ["理论研究", "软件开发", "数据探索"], relationship: "你可能通过交流想法建立亲近感。除了分享观点，也可以直接表达在意、感谢和需要，让对方更容易理解你。"),
    MBTITypeInfo(code: "ENTJ", name: "指挥官", description: "你可能在共同目标清楚、资源能够被组织起来时最有行动力。遇到停滞时愿意推动决策，并为结果承担责任。留意节奏不同的同伴，能让推进不只快速，也更可持续。", strengths: ["把目标拆解成行动路径", "协调资源并推动决策", "面对困难仍愿意主动承担"], growth: ["在提出方案前多听一轮不同意见", "把团队状态也纳入进度评估"], careers: ["项目统筹", "业务管理", "组织建设"], relationship: "你可能用行动解决关系里的问题。记得有时对方需要的是被理解，而不是马上被安排一个解决方案。"),
    MBTITypeInfo(code: "ENTP", name: "辩论家", description: "你可能很容易看到旧问题的新解法，并从交流、碰撞与试验中获得能量。开放的环境有助于你发挥，但不断出现的新方向也可能分散注意。选择一个值得完成的实验，会让创意更有力量。", strengths: ["快速提出多种可能", "发现惯常做法之外的路径", "在讨论中激发新的理解"], growth: ["明确哪些想法要做完，哪些暂存", "区分有趣的辩论与对方的情绪边界"], careers: ["产品创新", "商业探索", "创意策划"], relationship: "关系里你可能重视好奇心与思想交流。保持新鲜感的同时，也要让承诺和日常回应足够稳定。"),
    MBTITypeInfo(code: "INFJ", name: "提倡者", description: "你可能会把个人感受、他人的需要与长期意义联系起来。对关系中的微妙变化比较敏感，也希望行动符合内心认可的方向。不必独自消化所有人的期待，为自己设下界限同样重要。", strengths: ["关注行为背后的动机", "围绕价值建立长期目标", "认真倾听并提供支持"], growth: ["把推测与已确认的事实区分开", "在照顾他人之前辨认自己的限度"], careers: ["教育支持", "内容研究", "公益项目"], relationship: "你可能期待能深入理解彼此的关系。把需求明确说出来，通常比希望对方自动察觉更有帮助。"),
    MBTITypeInfo(code: "INFP", name: "调停者", description: "你可能重视真实的内心体验，并愿意为认可的价值投入。想象、表达和独立探索有助于你理解自己。面对现实约束时，可以把理想分成小步推进，而不必在完美与放弃之间二选一。", strengths: ["理解不同的个人体验", "围绕价值坚持投入", "用想象与表达创造连接"], growth: ["为重要想法设置可完成的小步骤", "练习表达不同意见而不否定关系"], careers: ["写作表达", "设计创作", "人文服务"], relationship: "你可能珍惜被接纳、能做自己的相处方式。尊重彼此的差异，也为期待留出讨论和协商的空间。"),
    MBTITypeInfo(code: "ENFJ", name: "主人公", description: "你可能在共同成长与人与人的合作中获得动力。擅长发现成员的需要，并帮助大家朝一个方向前进。热心支持他人时，也需要分清哪些责任真正属于自己。", strengths: ["让成员理解共同方向", "关注团队中的参与和支持", "鼓励他人表达潜能"], growth: ["允许不同的人选择不同道路", "不以所有人满意作为自己的任务标准"], careers: ["培训引导", "团队协作", "公共沟通"], relationship: "你可能自然地投入关心和陪伴。给自己保留独立需求，也让对方用自己的方式回应，而不是承担同样的照顾节奏。"),
    MBTITypeInfo(code: "ENFP", name: "竞选者", description: "你可能常从新的人、想法和体验里看到可能性。愿意尝试，也善于把兴趣传递给别人。为热情设置轻量的行动结构，有助于把短期兴奋变成值得持续的投入。", strengths: ["看到他人和事物的发展可能", "用热情带动交流", "跨越不同领域形成新联想"], growth: ["减少同时开启的任务数量", "热情下降时，重新检查承诺和资源"], careers: ["创意传播", "社区运营", "探索型项目"], relationship: "你可能喜欢开放而有活力的连接。除了共同探索，也要约定稳定的沟通方式，让自由与可靠可以同时存在。"),
    MBTITypeInfo(code: "ISTJ", name: "检查者", description: "你可能重视事实、责任与可依赖的执行。明确要求和稳定节奏能帮助你发挥，也愿意通过持续行动建立信任。面对变化时，先进行一个小试验，可能比等一切确定更轻松。", strengths: ["认真处理细节与约定", "稳定完成明确的任务", "利用经验降低行动风险"], growth: ["为新的方法留一次验证机会", "沟通标准时说明理由与弹性范围"], careers: ["质量管理", "财务流程", "技术运维"], relationship: "你可能通过守约和实际照顾表达重视。也可以主动分享感受，避免让可靠的行动成为唯一的表达方式。"),
    MBTITypeInfo(code: "ISFJ", name: "守护者", description: "你可能擅长记住与人有关的细节，并用耐心、可靠的行动支持身边的人。熟悉且相互尊重的环境能让你安心。照顾别人时，给自己的时间和精力同样明确的安排。", strengths: ["细致地察觉实际需要", "持续维护稳定的合作", "耐心完成支持性工作"], growth: ["用清楚的表达替代默默承担", "改变安排时也允许自己慢慢适应"], careers: ["服务支持", "行政协调", "教育照护"], relationship: "你可能珍惜日常相处中的体贴与稳定。不必靠不断付出来证明关系，也值得明确提出自己的需要。"),
    MBTITypeInfo(code: "ESTJ", name: "总经理", description: "你可能喜欢把责任、标准和流程说明白，让事情按约定运转。遇到混乱时愿意组织行动，重视可以观察到的成果。给具体情境留下适度弹性，会让秩序更有生命力。", strengths: ["把模糊任务落实为安排", "维护清晰标准和责任", "快速组织实际行动"], growth: ["听听流程之外的个别处境", "把效率与成员的接受程度一起考虑"], careers: ["运营管理", "工程协调", "执行统筹"], relationship: "你可能通过承担事务与兑现承诺表达关心。讨论分工之外，也为不需要马上解决的感受留些时间。"),
    MBTITypeInfo(code: "ESFJ", name: "执政官", description: "你可能关注人与人如何相处，并乐于维护一个有回应、有秩序的环境。协作与具体帮助会让你感到有价值。不同意见未必意味着不被喜欢，不必独自维持所有关系的和谐。", strengths: ["主动建立协作和支持", "留意他人的实际体验", "让共同事务有条理地进行"], growth: ["把他人的评价与自身价值分开", "允许讨论中出现短暂的不一致"], careers: ["客户服务", "活动组织", "团队支持"], relationship: "你可能重视及时的回应与彼此照顾。和对方协商表达爱的方式，而不是假设大家需要相同的陪伴频率。"),
    MBTITypeInfo(code: "ISTP", name: "鉴赏家", description: "你可能喜欢直接观察、拆解与尝试，靠实际操作理解问题。自主空间和及时反馈能帮助你投入。不确定的感受不像技术问题那样容易拆解，也可以慢慢练习表达。", strengths: ["冷静观察并定位实际问题", "在操作与试验中学习", "根据现场情况灵活应对"], growth: ["为长期目标保留持续投入的时间", "让重要的人知道你的想法与边界"], careers: ["技术实践", "故障排查", "现场工程"], relationship: "你可能喜欢轻松而互相尊重空间的关系。独立不等于无需沟通，简短而清楚的回应也能让人安心。"),
    MBTITypeInfo(code: "ISFP", name: "探险家", description: "你可能对当下体验、审美和个人价值有细腻感受，倾向于用行动或作品表达自己。自由探索的空间能带来活力。需要决定时，不妨把内心偏好和现实条件一起摆出来。", strengths: ["敏锐地感受具体体验", "用个人风格表达价值", "温和地尊重不同选择"], growth: ["提前表达不舒服与不同意", "把长期愿望转成容易执行的小安排"], careers: ["视觉创作", "手工实践", "体验服务"], relationship: "你可能珍惜自然、真诚而不过分束缚的相处。及时说出自己的喜好，会让对方更容易靠近你的世界。"),
    MBTITypeInfo(code: "ESTP", name: "企业家", description: "你可能习惯从行动中了解环境，在变化里迅速寻找下一步。具体挑战与现场互动往往比长时间设想更有吸引力。行动前留一个短暂停顿，也能帮助你看见较远的影响。", strengths: ["敏捷察觉现场机会", "在实际行动中调整方法", "面对变化敢于主动尝试"], growth: ["检查短期收益之外的长期成本", "行动之前确认他人的边界与节奏"], careers: ["现场协调", "商业拓展", "应变型工作"], relationship: "你可能喜欢一起体验生活的关系。共同活动之外，也要认真倾听对方不容易直接表现出来的需要。"),
    MBTITypeInfo(code: "ESFP", name: "表演者", description: "你可能善于感受现场气氛，用活力和具体行动让人加入其中。愉快的互动与丰富体验能激发你。为不那么有趣但重要的事项设置提醒，会让自由生活更有支撑。", strengths: ["让交流自然且有参与感", "及时回应他人的状态", "在具体体验中发现乐趣"], growth: ["为长期责任建立轻量的提醒机制", "给独处与反思也留一点空间"], careers: ["体验活动", "表达展示", "服务沟通"], relationship: "你可能通过陪伴、分享与互动传递温暖。尊重双方不同的社交能量，让热闹与安静都能成为亲近的方式。"),
]
