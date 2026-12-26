//
//  AssistantAuditRegressionTests.swift
//  financeTests
//
//  **AI 接口审计批（2026-09-05）的会红读者** —— 三族，每一族对应一条本机实撞出来的缺陷：
//   ① `DomainWordBoundaryTests`  —— 域内表的拉丁单词改判**词边界**（碑在
//      `AssistantRouterRules.hasDomainWord`）：`iou` 夹在 delicious 里、`rent` 夹在 parent 里、
//      `tally` 夹在 totally 里，此前一律 `domain=true`，落点是一张答非所问的卡。
//   ② `BareAASplitTests`         —— 裸的 `aa` 按整词收进共享标（碑在
//      `LedgerSentenceRules.splitWordMarkers`）：用户原话「…吃了100，aa」此前 `shared=false`。
//   ③ `BridgedStringSafetyTests` —— `lowercased()` 串的 index 去切原串会在 NSString 桥接串上
//      SIGTRAP（`targetAccountPrior` / `loanCounterparty`），修法是只在原串上找。
//      ⚠️ 这一族的输入刻意用 `NSString(string:) as String` 造成桥接串 —— 与 Siri / 快捷指令 /
//      JSON 递进来的串同一种存储；原生串上这两个函数从来没崩过，所以只测原生串等于没测。
//  ⚠️ 零 `import FoundationModels`：这里测的全是模型外围的纯函数。
//

import Testing
import Foundation
@testable import finance

// MARK: - ① 域内表 · 拉丁单词的词边界模式

@Suite("域内表 · 拉丁单词的词边界模式（2026-09-05）")
struct DomainWordBoundaryTests {

    /// 子串泄漏：夹在别的词里的账本短词不再开闸（修前逐句 `domain=true`，本机实跑）。
    @Test("夹在别的词里的短词不开闸", arguments: [
        "that was delicious",            // iou ⊂ delicious
        "I'm curious about the weather", // iou ⊂ curious
        "the previous meeting was long", // iou ⊂ previous
        "my parent is visiting",         // rent ⊂ parent
        "how different is it",           // rent ⊂ different
        "that is paramount",             // amount ⊂ paramount（词首边界）
        "I totally forgot",              // tally ⊂ totally（词首边界）
        "a silent film",                 // lent ⊂ silent
        "an excellent idea",             // lent ⊂ excellent
        "the current situation",         // rent ⊂ current
    ])
    func substringLeaksClosed(_ sentence: String) {
        #expect(!AssistantRouterRules.hasDomainWord(sentence))
    }

    /// 屈折形态照旧在域内（长词只要词首边界；短词的真形态逐个补进了表）。
    @Test("屈折形态仍在域内", arguments: [
        "show me my spending",        // spend → spending
        "I got refunded",             // refund → refunded
        "all my subscriptions",       // subscription → subscriptions
        "recent transactions",        // transaction → transactions
        "my budgets",                 // budget → budgets
        "we're buying a house",       // buying（补进表的短词形态）
        "unpaid invoices",            // unpaid
        "stop blurring the amounts",  // blurring
        "how much is unclaimed",      // unclaimed
        "turn off IOUs",              // ious
        "Starbucks 4.50 paid",        // paid 整词
        "rent is due",                // rent 整词
    ])
    func inflectionsStayInDomain(_ sentence: String) {
        #expect(AssistantRouterRules.hasDomainWord(sentence))
    }

    /// 四语半边刻意不走词边界（德语复合词把账本词接在词尾）。
    @Test("四语半边照旧按子串：德语复合词读得出")
    func l10nEntriesStaySubstring() {
        #expect(AssistantRouterRules.hasDomainWord("setze mein Monatsbudget auf 2000"))
        #expect(AssistantRouterRules.hasDomainWord("Lebensmittelausgaben 300"))
        #expect(AssistantRouterRules.hasDomainWord("mein Jahresbudget ist 5000"))
    }

    /// 裸 `aa` 按整词过闸：`haagen` / `saab` 里的 aa 两侧贴着字母，不算。
    @Test("裸 aa 按整词过闸")
    func bareAAAsWord() {
        #expect(AssistantRouterRules.hasDomainWord("我和小李在帝豪饭店吃了100，aa"))
        #expect(AssistantRouterRules.hasDomainWord("晚饭 100aa"))
        #expect(AssistantRouterRules.hasDomainWord("吃饭 100 AA了"))
        #expect(!AssistantRouterRules.hasDomainWord("Haagen-Dazs 45"))
        #expect(!AssistantRouterRules.hasDomainWord("Saab 修车 800"))
    }

    /// 分派判据本身：哪些条目走词边界。
    @Test("拉丁单词的判定")
    func latinSingleWordPredicate() {
        #expect(AssistantRouterRules.isLatinSingleWord("budget"))
        #expect(AssistantRouterRules.isLatinSingleWord("card-tap"))
        #expect(!AssistantRouterRules.isLatinSingleWord("split the bill"))   // 短语 → 子串
        #expect(!AssistantRouterRules.isLatinSingleWord("预算"))              // 中文 → 子串
        #expect(!AssistantRouterRules.isLatinSingleWord("≈"))
    }
}

// MARK: - ② 共享标 · 裸 AA 整词

@Suite("共享标 · 裸 AA 整词（2026-09-05）")
struct BareAASplitTests {

    private func draft(_ utterance: String) -> LedgerSentenceDraft {
        LedgerSentenceRules.resolve(utterance: utterance, raw: [:], homeCurrency: "CNY")
    }

    @Test("句尾 / 句中 / 贴着数字 / 贴着汉字的裸 AA 都打共享标", arguments: [
        "我和小李在帝豪饭店吃了100，aa",
        "我和小李在帝豪饭店吃了100块，AA",
        "吃了100 AA",
        "晚饭 100aa",
        "跟同事吃饭 100 AA了",
        "AA 火锅 260",
    ])
    func bareAAMarksShared(_ utterance: String) {
        #expect(draft(utterance).shared)
        #expect(LedgerSentenceRules.splitPolarity(utterance) == true)
        #expect(LedgerSentenceRules.mentionsSplit(utterance))
    }

    @Test("店名里夹着的 aa / 共享单车 / 否定形态都不打标", arguments: [
        "Haagen-Dazs 45",
        "Saab 修车 800",
        "共享单车 5 块",
        "这顿不 AA，星巴克 32",
        "isaac 咖啡 20",
        "AA membership renewal £89",   // 英文里的 AA 是汽车协会 —— 裸 aa 只在中文语境算分摊
    ])
    func noFalseShared(_ utterance: String) {
        #expect(!draft(utterance).shared)
    }

    /// 改动词那一侧同一张整词表（`targetSplitPrior` 也认裸 AA）。
    @Test("改动词的目标共享标也认裸 AA")
    func editSideReadsBareAA() {
        #expect(LedgerEditRules.targetSplitPrior("这几笔都 AA 了") == true)
        #expect(LedgerEditRules.targetSplitPrior("这几笔不 AA") == false)
    }
}

// MARK: - ③ 桥接串安全

@Suite("桥接串安全 · NSString 存储的输入不许崩（2026-09-05）")
struct BridgedStringSafetyTests {

    /// 与 Siri / 快捷指令 / JSON 递进来的串同一种存储（UTF-16，非连续 UTF-8）。
    private func bridged(_ s: String) -> String { NSString(string: s) as String }

    @Test("账户改名的目标名：桥接串上照常切出（修前 SIGTRAP）")
    func targetAccountPriorOnBridged() {
        #expect(LedgerEditRules.targetAccountPrior(bridged("把健身卡改名成健身年卡")) == "健身年卡")
        // 英文「rename X to Y」（审计报告 F5）同一个提交 afef1026 已修，读者在 `RenameTargetEnglishTests`（本文件 ⑥）。
        #expect(LedgerEditRules.targetAccountPrior(bridged("merge into Fitness")) == "Fitness")
    }

    @Test("借贷对手方：桥接串上照常切出，且不分大小写")
    func loanCounterpartyOnBridged() {
        #expect(LedgerSentenceRules.loanCounterparty(bridged("借给张三 500")) == "张三")
        #expect(LedgerSentenceRules.loanCounterparty(bridged("Lent To Tom 20")) == "Tom")
        #expect(LedgerSentenceRules.loanCounterparty("lent to Anna 30") == "Anna")
    }

    /// 整条代码侧链路吃桥接串走一遍 —— 只断言不崩、且与原生串逐格等价。
    @Test("记 / 改 两条代码侧链路在桥接串与原生串上逐格等价", arguments: [
        "把健身卡改名成健身年卡",
        "借给张三 500",
        "我和小李在帝豪饭店吃了100，aa",
        "上个月 Tesco 的都改成日用",
        "星巴克 32，备注：和小王一起",
    ])
    func pipelinesAgreeOnBridged(_ sentence: String) {
        let native = String(decoding: Array(sentence.utf8), as: UTF8.self)
        let b = bridged(sentence)
        let categories = ["餐饮", "日用", "交通"]
        let accounts = ["健身卡"]
        let d1 = LedgerSentenceRules.resolve(utterance: native, raw: [:], categories: categories,
                                             accounts: accounts, homeCurrency: "CNY")
        let d2 = LedgerSentenceRules.resolve(utterance: b, raw: [:], categories: categories,
                                             accounts: accounts, homeCurrency: "CNY")
        #expect(d1 == d2)
        let e1 = LedgerEditRules.resolve(utterance: native, raw: [:], categories: categories, accounts: accounts)
        let e2 = LedgerEditRules.resolve(utterance: b, raw: [:], categories: categories, accounts: accounts)
        #expect(e1 == e2)
        #expect(AssistantRouterRules.decide(utterance: native) == AssistantRouterRules.decide(utterance: b))
    }
}

// MARK: - ④ 记账短句形状（域闸的第三条金额句式）

@Suite("域闸 · 记账短句形状（2026-09-05）")
struct ShortLogShapeTests {

    /// 修前这一族**只靠 contentTagging 一票**过闸（标签落空 = 整句被顶回去）。
    @Test("商户 + 裸整数的短句是记一笔（零模型定案）", arguments: [
        "星巴克 32", "午饭 25", "lunch 12", "Tesco 23", "coffee 3", "Haagen-Dazs 45",
        "打车回家 38", "Monzo 20", "咖啡 3", "楼下 7-11 买水 3",
        "Costa 3 people 24", "健身房 3 小时 20", "2 kg 苹果 15",
    ])
    func shortLogOpensTheGate(_ sentence: String) {
        #expect(AssistantRouterRules.hasShortLogShape(sentence))
        let decision = AssistantRouterRules.decideWithEvidence(utterance: sentence)
        #expect(decision.route == .verb(.log))
        #expect(decision.evidence.priorMarker == "<short-log>")
    }

    /// 算术 / 疑问 / 系动词 / 时间 / 编号 / 年龄 / 序数 / 范围词 —— 一个都不过。
    @Test("带数字的闲聊与别的动词不算短句", arguments: [
        "3 加 5 等于几", "3 plus 5", "I am 30", "he is 6 feet", "call me at 5",
        "meeting at 10", "the weather is 25 degrees", "iPhone 17", "Room 101", "table 12",
        "跑了 5 公里", "看了 3 集", "考了 90 分", "今天 32 度", "我今年 30", "他 25 岁",
        "等我 5 分钟", "第 3 名", "the 5th", "32",
        "上个月 100 以上的都归到日用",   // 改账：范围词挡回（949 句语料实跑打出来的）
        "这个月超过 50 的有几笔",          // 查账
    ])
    func chatterStaysOut(_ sentence: String) {
        #expect(!AssistantRouterRules.hasShortLogShape(sentence))
    }

    /// 只并联、不放宽：`hasAmountShape` 仍然不认裸整数（那条老断言原样成立）。
    @Test("hasAmountShape 一个字没动")
    func amountShapeUnchanged() {
        #expect(!AssistantRouterRules.hasAmountShape("星巴克 32"))
        #expect(AssistantRouterRules.hasAmountShape("地铁 4 块钱"))
    }

    /// 动词表先赢：短句形状只在没有任何动词标记时才定案。
    @Test("动词标记优先于短句形状")
    func verbMarkersWin() {
        #expect(AssistantRouterRules.prior("把那笔改成 32")?.verb == .edit)
        #expect(AssistantRouterRules.prior("预算 2000")?.verb == .configure)
        #expect(AssistantRouterRules.prior("星巴克 32")?.marker == "<short-log>")
    }
}

// MARK: - ⑤ 配动词 · 金额只认用户说过数的句子

@Suite("配动词 · 金额只认用户说过数的句子（2026-09-05）")
struct DeltaAmountGuardTests {

    private let vocabulary: [DeltaRuntimeVocabulary: [String]] = [:]

    /// 「all my subscriptions」本机实跑被填成 amount=10 —— 句子里一个数都没有。
    @Test("句子里没有数 ⇒ 摘掉模型填的钱数", arguments: [
        ("all my subscriptions", "recurringAdd", "amount"),
        ("cancel my budget", "budgetClear", "budgetAmount"),
        ("我的订阅", "recurringAdd", "amount"),
        ("set a savings goal", "savingsGoalSet", "savingsGoalAmount"),
    ])
    func dropsInventedAmount(_ utterance: String, _ capability: String, _ field: String) {
        let out = AssistantDeltaSchema.codePriors([field: "10"], utterance: utterance,
                                                  capability: capability, vocabulary: vocabulary)
        #expect(out[field] == nil)
    }

    /// 阿拉伯数字 / 中文数词 / 六语数词 / 倍数词 —— 任一在场就保留。
    @Test("句子里有数 ⇒ 保留", arguments: [
        ("预算改成两千", "budgetSet", "budgetAmount"),
        ("set my budget to 1.5k", "budgetSet", "budgetAmount"),
        ("budget de deux mille", "budgetSet", "budgetAmount"),
        ("Monatsbudget auf zweitausend", "budgetSet", "budgetAmount"),
        ("把预算翻倍", "budgetSet", "budgetAmount"),
        ("每月房租 2000", "recurringAdd", "amount"),
        ("rent is two grand a month", "recurringAdd", "amount"),
    ])
    func keepsStatedAmount(_ utterance: String, _ capability: String, _ field: String) {
        let out = AssistantDeltaSchema.codePriors([field: "2000"], utterance: utterance,
                                                  capability: capability, vocabulary: vocabulary)
        #expect(out[field] == "2000")
    }

    /// ⛔ 不扩到非钱数的格：「从月初开始算」合法地没有数字。
    @Test("非钱数的格不受这道闸管")
    func nonMoneyFieldsUntouched() {
        let out = AssistantDeltaSchema.codePriors(["monthPeriodDay": "1"], utterance: "从月初开始算",
                                                  capability: "monthPeriodSet", vocabulary: vocabulary)
        #expect(out["monthPeriodDay"] == "1")
    }
}

// MARK: - ⑤b 配动词 · 钱数格剥壳（2026-09-22 AFM 3 适配批）

/// AFM 3（Core Advanced 档）评测台 P4 三句三趟稳定吐出 `{300}` / `:60` / `)`，落点是一句
/// 「金额超出了允许的范围。」；碑在 `AssistantDeltaSchema.stripAmountWrappers`。
/// ⚠️ 这里测的是那道剥壳本身（纯函数，零 FoundationModels）；它接进 `decode` 的那一行
/// 只有生产链路与评测台 P4 量得到 —— `GeneratedContent` 在测试里造不出来。
/// ⚠️ 它对 AFM 2 golden 里的 27 条实值必须是恒等（下面第三条钉的就是那几种形状）。
@Suite("配动词 · 钱数格剥壳（2026-09-22 AFM 3）")
struct DeltaAmountWrapperTests {

    /// 三条 AFM 3 实测形状 + 同族的包装字符（括号 / 引号 / 货币符号 / 空白）。
    @Test("首尾杂符剥掉", arguments: [
        ("{300}", "300"), (":60", "60"), ("(300)", "300"), ("\"850\"", "850"),
        ("「300」", "300"), ("{ 300 }", "300"), ("£850", "850"), (" 9.99 ", "9.99"),
    ])
    func stripsWrappers(_ raw: String, _ want: String) {
        #expect(AssistantDeltaSchema.stripAmountWrappers(raw) == want)
    }

    /// 剥完什么都不剩 = 这一格模型没填（AFM 3 实测的 `)`）。
    @Test("只剩杂符 ⇒ 缺格", arguments: [")", "", "   ", "{}", "\"\""])
    func emptyAfterStripIsMissing(_ raw: String) {
        #expect(AssistantDeltaSchema.stripAmountWrappers(raw) == nil)
    }

    /// AFM 2 golden 里的每一种实值形状（纯数码 / 带小数点）+ 符号 / 首位小数点 / 中间的千分位：
    /// 一个字符不动。⚠️ `1,234.5` 不被剥 ⛔ 不等于它能解析 —— 千分位归 `AmountFieldText.parse` 那块碑。
    @Test("数码 / 符号 / 小数点 / 中间的逗号一个不碰", arguments: [
        "2000", "9.99", "35", "1,234.5", "-12", "+60", ".5", "300.",
    ])
    func leavesNumbersAlone(_ raw: String) {
        #expect(AssistantDeltaSchema.stripAmountWrappers(raw) == raw)
    }

    /// ⛔ 字母与 % 不剥：剥了就是静默改数（`1.5k` → 1.5、`300万` → 300）；留着让闸门照旧拒。
    /// `EUR` 是 R-A 实测的漏斗口 —— 原样交给闸门，落点不变。
    @Test("字母 / % 原样留给闸门去拒", arguments: ["EUR", "1.5k", "2k", "300万", "50%", "300 GBP"])
    func keepsLettersForTheGuard(_ raw: String) {
        #expect(AssistantDeltaSchema.stripAmountWrappers(raw) == raw)
    }
}

// MARK: - ⑥ 改动词 · 英文「rename X to Y」

@Suite("改动词 · 英文 rename X to Y（2026-09-05）")
struct RenameTargetEnglishTests {
    @Test("旧名夹在中间的英文改名切得出新名", arguments: [
        ("Rename Gym card to Fitness", "Fitness"),
        ("rename my gym card to Fitness Plus", "Fitness Plus"),
        ("change the name to Metro card", "Metro card"),
        ("把健身卡改名成健身年卡", "健身年卡"),
    ])
    func renameTargets(_ utterance: String, _ expected: String) {
        #expect(LedgerEditRules.targetAccountPrior(utterance) == expected)
    }

    @Test("没有 to / 目标太短 / 纯数字 ⇒ nil", arguments: [
        "call it Oyster", "renamed to X", "rename the card to 123", "rename my card",
    ])
    func renameTargetsAbsent(_ utterance: String) {
        #expect(LedgerEditRules.targetAccountPrior(utterance) == nil)
    }
}

// MARK: - ⑦ 路由先验的结构规则 + 域闸的第四、五条

@Suite("路由 · 标记词边界与结构规则（2026-09-05）")
struct RouterMarkerBoundaryTests {

    /// 四语标记不再泄漏进英文；英文短词不再夹在别的词里命中。
    @Test("跨语言 / 子串泄漏关掉", arguments: [
        ("change last month's Tesco entries to Groceries", AssistantVerb.edit),   // fr `change la` 不再抢
        ("Move all my Lidl entries this month into Groceries", .edit),          // `lent`⊄Lidl entries
        ("这个月钱都花在哪些分类了", .query),                                       // 「花在哪」⊃「在哪」
        ("how much have I put aside this year", .query),                          // 问句压过 put aside
        ("j'ai dépensé combien de plus que le mois dernier", .query),
    ])
    func boundariesAndPrecedence(_ sentence: String, _ verb: AssistantVerb) {
        let decision = AssistantRouterRules.decideWithEvidence(utterance: sentence, tags: [], modelVerb: .edit,
                                                               names: ["Groceries", "Dining"])
        // ⭐ 2026-09-08「多问一句」：先验落空的句子（第一条 —— fr `change la` 不再抢之后它**没有**先验）现在是模型独票 ⇒ `.unclear`，
        //    这条测试钉的原则不变：⛔ 不许被四语泄漏抢成 configure。有先验的四条照旧定案。
        if AssistantRouterRules.prior(sentence) == nil {
            #expect(decision.route == .unclear)
            #expect(decision.route != .verb(.configure))
        } else {
            #expect(decision.route == .verb(verb))
        }
    }

    @Test("通用改动词 + 范围词 ⇒ 一批账；+ 以后 ⇒ 立规则；+ 换页面 ⇒ 换页", arguments: [
        ("上个月所有 Tesco 改成日用", "<batch-scope>", AssistantVerb.edit),
        ("把上个月的餐饮改成日用", "<batch-scope>", .edit),
        ("所有 Costa 改成餐饮", "<batch-scope>", .edit),
        ("以后星巴克都改成餐饮", "<future-rule>", .configure),
        ("打开这个月的回顾", "打开", .configure),
        ("预算改成 2000", "预算", .configure),
        ("打开美团点了个外卖 35", "<activity>", .log),
    ])
    func genericChangeVerbs(_ sentence: String, _ marker: String, _ verb: AssistantVerb) {
        let hit = AssistantRouterRules.prior(sentence)
        #expect(hit?.verb == verb)
        #expect(hit?.marker == marker)
    }

    @Test("markerHit 的两种模式")
    func markerHitModes() {
        let hay = "change last month's entries"
        let n = AssistantRouterRules.normalize(hay), sp = LedgerSentenceRules.spacedNormalize(hay)
        #expect(!AssistantRouterRules.markerHit("change la", normalizedText: n, spacedText: sp))
        #expect(AssistantRouterRules.markerHit("change last", normalizedText: n, spacedText: sp))
        let hay2 = "I totally forgot the rules"
        let n2 = AssistantRouterRules.normalize(hay2), sp2 = LedgerSentenceRules.spacedNormalize(hay2)
        #expect(!AssistantRouterRules.markerHit("tally", normalizedText: n2, spacedText: sp2))
        #expect(AssistantRouterRules.markerHit("rules", normalizedText: n2, spacedText: sp2))
        #expect(AssistantRouterRules.markerHit("的账都", normalizedText: AssistantRouterRules.normalize("把 Tesco 的帐都改成日用"),
                                              spacedText: ""))   // 帐 → 账 折叠
    }
}

@Suite("域闸 · 消费活动词与用户自己的名字（2026-09-05）")
struct DomainGateShapeTests {

    @Test("数字 ∧ 消费活动词开闸（只开闸不投票）", arguments: [
        "上了一节私教课 200，用健身卡", "昨天吃饭 30，打车 20", "Filled up the car, 65",
        "Taxi 23 for work, will claim it back", "picked up groceries at Aldi 32", "had dinner at Nando's 24",
    ])
    func activityOpensGate(_ sentence: String) {
        #expect(AssistantRouterRules.hasSpendingActivityShape(sentence))
        #expect(AssistantRouterRules.decideWithEvidence(utterance: sentence).route != .outOfScope)
    }

    @Test("没有数字 / 没有活动词 ⇒ 不开", arguments: [
        "给我讲 3 个笑话", "lunch was great", "吃了什么", "3 plus 5",
    ])
    func activityStaysClosed(_ sentence: String) {
        #expect(!AssistantRouterRules.hasSpendingActivityShape(sentence))
    }

    @Test("用户自己的卡名 / 分类名开闸")
    func runtimeNamesOpenGate() {
        let names = ["健身卡", "娱乐", "Gym card", "Health"]
        #expect(AssistantRouterRules.mentionsRuntimeName("健身卡还剩多少", names: names))
        #expect(AssistantRouterRules.mentionsRuntimeName("把上个月的娱乐全删掉", names: names))
        #expect(AssistantRouterRules.mentionsRuntimeName("what's left on my gym card", names: names))
        #expect(!AssistantRouterRules.mentionsRuntimeName("healthy food", names: names))   // 整词边界
        #expect(!AssistantRouterRules.mentionsRuntimeName("健身卡还剩多少", names: []))
        #expect(AssistantRouterRules.decide(utterance: "健身卡还剩多少", names: names) == .verb(.query))
    }
}

// MARK: - ⑧ 教动词与能力目录的说法（teach-oos 家族）

@Suite("教动词 · 疑问形态与自指（2026-09-06）")
struct TeachPhrasingTests {
    @Test("问路句不再被话题词抢成改设置", arguments: [
        "什么是分类规则", "什么是周期账", "周期账是干什么用的", "极速记账为什么要配",
        "where's the budget setting", "how can I export my data", "why is the bills page period different",
    ])
    func teachWinsOverTopic(_ sentence: String) {
        #expect(AssistantRouterRules.prior(sentence)?.verb == .teach)
    }

    @Test("「X 是啥」里，话题是一块设置的那几句归读设置，不是问路")
    func isShaReadsSettings() {
        #expect(AssistantRouterRules.prior("币种是啥")?.marker == "<settingsRead>")
        // 「账期是啥」同族：账期是一块设置 ⇒ 读它现在的值，⛔ 不是问路卡。
        #expect(AssistantRouterRules.prior("账期是啥")?.marker == "<settingsRead>")
        // 反面：话题不是设置的照旧问路（「周期账是啥」问的是这个功能是什么）。
        #expect(AssistantRouterRules.prior("周期账是啥")?.verb == .teach)
    }

    @Test("「你可以做什么」一族过三张表", arguments: ["你可以做什么", "你能干嘛", "你有什么功能", "what can I ask you", "what are you able to do"])
    func capabilityIndexPhrases(_ sentence: String) {
        #expect(AssistantRouterRules.hasDomainWord(sentence))
        #expect(AssistantRouterRules.prior(sentence)?.verb == .teach)
        #expect(AssistantCapabilityMatcher.candidates(for: sentence).contains("capabilityIndex"))
    }

    @Test("teach 家族的死词现在开闸", arguments: [
        "怎么切换成英文", "怎么看版本号", "换手机怎么迁移数据", "说明书在哪", "这个 app 怎么用",
        "借钱给别人怎么记", "does this app support multiple currencies", "how do I set up the shortcut",
        "where's the search bar", "can I lock the app with Face ID",
    ])
    func teachDeadWordsOpenGate(_ sentence: String) {
        #expect(AssistantRouterRules.hasDomainWord(sentence))
    }

    @Test("没有挂起时「改成 900」不算一句记账短句")
    func bareChangeVerbIsNotShortLog() {
        #expect(!AssistantRouterRules.hasShortLogShape("改成 900"))
        #expect(!AssistantRouterRules.hasShortLogShape("make it 1500"))
        #expect(AssistantRouterRules.decide(utterance: "改成 900") == .outOfScope)
    }
}

// MARK: - ⑨ 周期词、运行时名字、中文数词的金额形状（configure 家族）

@Suite("配动词 · 周期词与运行时名字的结构判据（2026-09-06）")
struct ConfigureStructureTests {
    private let runtime = AssistantRouterRules.RuntimeNames(categories: ["餐饮", "娱乐", "Dining", "Groceries"],
                                                            accounts: ["健身卡", "Gym card"],
                                                            templates: ["房租", "Rent", "Netflix"])

    @Test("有周期词的句子是周期账，不是记一笔", arguments: [
        "每月 1 号房租 2000", "房租每月 2000，每月 1 号交", "Netflix 10.99 every month",
        "rent is £1200 on the 1st of every month", "top up my Oyster card by £40 every Monday",
        "I'd like to put £250 aside each month as a goal",
    ])
    func recurrenceBeatsLog(_ sentence: String) {
        let hit = AssistantRouterRules.prior(sentence)
        #expect(hit?.verb == .configure)
    }

    @Test("模板名 + 管理动词 ⇒ 配动词", arguments: [
        "房租先停掉", "这个月房租跳过", "删掉房租", "这个月房租 2100 不是 2000",
        "pause the rent", "paid the rent, mark it done", "change the rent to 1300", "the rent's due, log it",
    ])
    func templateManagementIsConfigure(_ sentence: String) {
        // 第九轮收敛裁定：这些旧正向病例含封闭信号，现只询问。
        let asks: Set<String> = ["这个月房租 2100 不是 2000"]
        if asks.contains(sentence) {
            #expect(AssistantRouterRules.decideWithEvidence(utterance: sentence, tags: [], modelVerb: .log, runtime: runtime).route == .unclear)
            #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: sentence) == .unclear)
            #expect(AssistantCapabilityMatcher.options(for: sentence, allKeys: CapabilityKey.allCases.map(\.rawValue)).isEmpty)
            return
        }

        let d = AssistantRouterRules.decideWithEvidence(utterance: sentence, tags: [], modelVerb: .log, runtime: runtime)
        #expect(d.route == .verb(.configure))
    }

    @Test("分类名 + 管理动词（无账本单位词）⇒ 配动词；带账本单位词的仍是改账", arguments: [
        ("删掉娱乐", AssistantVerb.configure), ("把餐饮改名成吃喝", .configure), ("rename Dining to Food", .configure),
        ("把上个月的娱乐全删掉", .edit), ("删掉所有餐饮的账", .edit),
    ])
    func categoryManagement(_ sentence: String, _ verb: AssistantVerb) {
        let d = AssistantRouterRules.decideWithEvidence(utterance: sentence, tags: [], modelVerb: .edit, runtime: runtime)
        #expect(d.route == .verb(verb))
    }

    @Test("「以后 / 默认」是立规则或改默认，不是记一笔", arguments: ["以后默认用欧元记账", "以后星巴克都改成餐饮", "以后星巴克都归餐饮"])
    func futureRuleIsConfigure(_ sentence: String) {
        #expect(AssistantRouterRules.prior(sentence)?.verb == .configure)
    }

    @Test("中文数词只有跟着钱字才算钱的形状")
    func cjkNumeralAmountShape() {
        #expect(!AssistantRouterRules.hasAmountShape("设一个存钱目标"))
        #expect(!AssistantRouterRules.hasAmountShape("今年想攒下一万，存钱目标定一下"))
        #expect(AssistantRouterRules.hasAmountShape("一百块钱的手机壳"))
        #expect(AssistantRouterRules.hasAmountShape("花了两千元"))
        #expect(AssistantRouterRules.hasAmountShape("地铁 4 块钱"))
    }

    @Test("裸「自然月」不抢查账句")
    func naturalMonthQuery() {
        #expect(AssistantRouterRules.prior("按自然月算这个月花了多少")?.verb == .query)
        #expect(AssistantRouterRules.prior("账期改回自然月")?.verb == .configure)
    }
}

// MARK: - ⑩ 周期账管理句的能力候选（运行时模板名 + 动词族）

@Suite("能力候选 · 模板名 + 管理动词（2026-09-06）")
struct TemplateCapabilityTests {
    private let runtime = AssistantRouterRules.RuntimeNames(templates: ["房租", "Rent", "Netflix"])
    private let keys = ["budgetSet", "recurringAdd", "recurringUpdate", "recurringSetActive", "recurringConfirmDue",
                        "recurringConfirmDueWithAmount", "recurringSkipDue", "recurringDelete", "categoryCreate", "categoryRename"]

    @Test("每一族动词收成一条候选", arguments: [
        ("change the rent to 1300", "recurringUpdate"), ("房租改成 2200", "recurringUpdate"),
        ("pause the rent", "recurringSetActive"), ("房租先停掉", "recurringSetActive"),
        ("skip this month's rent", "recurringSkipDue"), ("这个月房租跳过", "recurringSkipDue"),
        ("删掉房租", "recurringDelete"), ("cancel Netflix", "recurringDelete"),
        ("paid the rent, mark it done", "recurringConfirmDue"), ("the rent's due, log it", "recurringConfirmDue"),
        ("rent this month is 1250, not the usual 1200", "recurringConfirmDueWithAmount"),
        ("这期房租按实际 2100 记", "recurringConfirmDueWithAmount"),
    ])
    func oneCandidate(_ sentence: String, _ key: String) {
        // 第九轮收敛裁定：这些旧正向病例含封闭信号，现只询问。
        let asks: Set<String> = ["rent this month is 1250, not the usual 1200"]
        if asks.contains(sentence) {
            #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: sentence) == .unclear)
            #expect(AssistantCapabilityMatcher.options(for: sentence, allKeys: CapabilityKey.allCases.map(\.rawValue)).isEmpty)
            return
        }

        #expect(AssistantCapabilityMatcher.options(for: sentence, allKeys: keys, runtime: runtime) == [key])
    }

    @Test("周期词只在静态表落空时兜底 ⇒ recurringAdd；⛔ 不挤掉已命中的能力")
    func fallbacks() {
        // 静态表自己就认得「pause」那一族 —— 模板名只是让它在别的动词上也收得成一条。
        #expect(AssistantCapabilityMatcher.options(for: "pause the rent", allKeys: keys) == ["recurringSetActive"])
        #expect(AssistantCapabilityMatcher.options(for: "每月 1 号房租 2000", allKeys: keys, runtime: .none) == ["recurringAdd"])
        // ⚠️ 会红的那一条：句子里有「每月」，但它说的是账期起始日。
        #expect(AssistantCapabilityMatcher.options(for: "账单周期从每月 15 号开始",
                                                   allKeys: keys + ["monthPeriodSet"]) == ["monthPeriodSet"])
    }

    @Test("自由商户格灌进整句话 ⇒ 摘掉")
    func wholeSentenceMerchantDropped() {
        let out = AssistantDeltaSchema.codePriors(["merchant": "all my subscriptions"], utterance: "all my subscriptions",
                                                  capability: "recurringAdd", vocabulary: [:])
        #expect(out["merchant"] == nil)
    }
}

// MARK: - ⑪ 改动词 · 英文批量改账的「动作 ∧ 账本名词」（2026-09-06 收官轮）

/// 收官轮全量语料实跑打出来的一族：`edit` 语料中文 96/105 (91.4%) 对英文 62/102 (60.8%)，
/// 而英文那 40 条失败里 19 条错在**动词跳**（`prior` 全落空 ⇒ 交给模型 ⇒ 答成 log / configure）。
/// 病因是同一批里**只补了中文那半**。碑在 `AssistantRouterRules.hasBatchActionShape`。
@Suite("改动词 · 英文批量改账的动作 ∧ 账本名词（2026-09-06）")
struct BatchActionShapeTests {

    /// 动作词 ∧ 账本名词 ⇒ 一批账（补之前逐句 `prior=nil`，本机实跑）。
    @Test("动作 ∧ 账本名词 ⇒ 改动词", arguments: [
        "Move all my Lidl entries this month into Groceries",
        "move last month's Dining entries into Groceries",
        "put all my landlord entries under Rent",
        "file all my Uber entries this year under Transport",
        "get rid of all the Deliveroo entries from last week",
        "wipe all the Pret entries from today",
        "clear out all my transactions",
        "unshare all the Pizza Express entries from this month",
        "mark all my Uber entries this month as expense claims",
        "delete that Starbucks entry",
        "wipe the whole ledger",
    ])
    func batchActionRoutesToEdit(_ sentence: String) {
        #expect(AssistantRouterRules.hasBatchActionShape(sentence))
        #expect(AssistantRouterRules.prior(sentence)?.verb == .edit)
    }

    /// 第二档：清除动作 ∧ `everything`（句里一个账本名词都没有）。
    @Test("清除动作 ∧ everything ⇒ 改动词（且开闸）", arguments: [
        "delete everything",
        "delete everything from last month",
        "remove everything I logged at Starbucks this month",
    ])
    func clearEverything(_ sentence: String) {
        #expect(AssistantRouterRules.hasBatchActionShape(sentence))
        let (route, ev) = AssistantRouterRules.decideWithEvidence(utterance: sentence)
        #expect(ev.domainSignal)                      // 补之前整句域外
        #expect(route == .verb(.edit))
    }

    /// ⛔⛔ **中文负例**（2026-09-07 对抗验伪打出来的）：中文那半的账本名词是
    /// 「所有账」这类 3 字前缀，而「所有账**号**」「所有账**户**」逐字含它 ——
    /// 不加 `ledgerNounFalseFriends` 那道擦除，一句「删除所有账号」会变成
    /// `all=true` 的**全表删除**。这一组就是那道擦除的会红读者。
    @Test("⛔ 反向哨兵：App 账号 / 储值卡账户⛔ 不是账本里的行", arguments: [
        "删除所有账号", "删除所有账户", "清空所有账号", "抹掉所有账户",
        "把所有账户都清掉", "清空所有账户余额", "删除我在这个 app 里的所有账号信息",
        "把浏览器里的全部记录清掉", "删掉所有聊天记录", "把所有记账方式都删掉",
    ])
    func chineseLedgerNounFalseFriends(_ s: String) {
        #expect(!AssistantRouterRules.hasBatchActionShape(s))
    }

    /// 中文那半的正例：清除动词只住在 `batchClearVerbs` 里，第一档取的是**并集**。
    @Test("中文批量删账：清除动词 ∧ 账本名词", arguments: [
        "删掉这个月所有 Uber 的账", "删掉今年所有账", "把上个月所有 Deliveroo 的账删掉",
        "把我的账户里星巴克的账都删掉",
    ])
    func chineseBatchActionHits(_ s: String) {
        #expect(AssistantRouterRules.hasBatchActionShape(s))
    }

    /// ⛔ 裸的动作词与账本无关 —— 判据是**合取**，与 `hasAmountShape` 同形。
    @Test("裸的动作词一个不收", arguments: [
        "move to London next year",
        "put the kettle on",
        "mark my words",
        "file a complaint",
        "delete my browser history",
        "get rid of the old sofa",
    ])
    func bareVerbsStayOut(_ sentence: String) {
        #expect(!AssistantRouterRules.hasBatchActionShape(sentence))
    }

    /// ⛔⛔ 常规规则句让路（P5 的 held-out `cfg-rule-history-en` 当场打出来的）：
    /// 「always file … , and also the past entries」是一条**立规则**，⛔ 不是一批账。
    @Test("常规规则句不算一批账", arguments: [
        "always file Pret under Dining, and also the past entries",
        "every time I go to Pret, file those entries under Dining",
        "以后所有星巴克的账都归到咖啡",
    ])
    func standingRulesStepAside(_ sentence: String) {
        #expect(!AssistantRouterRules.hasBatchActionShape(sentence))
    }

    /// ⛔ 问路句与问句先被各自的标记接走 —— 兜底位置是判据的一部分。
    @Test("问路 / 问句压得过这条兜底", arguments: [
        ("how do I delete an entry", AssistantVerb.teach),
        ("how many transactions do I have this month", AssistantVerb.query),
    ])
    func questionsWinOverFallback(_ sentence: String, _ verb: AssistantVerb) {
        #expect(AssistantRouterRules.prior(sentence)?.verb == verb)
    }

    /// `reimbursable` = reimburs + **able**，而域内表那条是 `reimburse` = reimburs + **e**
    /// ⇒ 结构上不是子串，补之前整句域外（先验早就命中 `.edit` 了）。
    @Test("reimbursable 不是 reimburse 的超串")
    func reimbursableOpensTheGate() {
        #expect(AssistantRouterRules.hasDomainWord("mark them as not reimbursable, all the Uber ones"))
        let (route, _) = AssistantRouterRules.decideWithEvidence(
            utterance: "mark them as not reimbursable, all the Uber ones")
        #expect(route == .unclear)
    }
}

// MARK: - ⑫ 改动词第二跳 · 选中这一档的词 ⊇ 判方向的词（2026-09-06 收官轮）

@Suite("改动词第二跳 · 动作表与方向表对齐（2026-09-06）")
struct EditActionDirectionAlignmentTests {

    /// `unshare` 此前只在 `splitOffMarkers`（判方向那张表）里 ⇒ 动作整格交给模型；
    /// 模型答 `delete` 时商户范围俱全 ⇒ 屏幕上出来一张**删除卡**。
    @Test("unshare 选得中 setSplit，且方向是「取消共享」")
    func unshareSelectsSetSplit() {
        let s = "unshare all the Pizza Express entries from this month"
        #expect(LedgerEditRules.actionPrior(s) == .setSplit)
        #expect(LedgerEditRules.targetSplitPrior(s) == false)
    }

    /// 英文最自然的语序是省略号形态（"mark … **as** expense claims"），
    /// 而表里那条 `mark as` 要求紧邻。
    @Test("mark … as expense claims 选得中 setKind")
    func ellipsisKindSelectsSetKind() {
        #expect(LedgerEditRules.actionPrior("mark all my Uber entries this month as expense claims") == .setKind)
    }

    /// ⭐ 最贵的一条：否定的缩合与复数形态此前整句命中**肯定档** ⇒
    /// 一次「改回普通」被静默写成「标成垫付」，账单列表上一个像素都看不出来。
    @Test("否定形态的档位方向不许翻转", arguments: [
        "the Uber ones aren't expense claims any more",
        "the Uber ones are not expense claims any more",
        "these are no longer expense claims",
        "the Uber ones are no longer reimbursable",
    ])
    func negatedKindStaysPlain(_ sentence: String) {
        #expect(LedgerQueryRules.kindPrior(sentence) == .plain)
    }
}


// MARK: - ⑬ 自指撤销：域闸接得住动词表这一族（2026-09-07）

/// ⭐ 这条纪律（**动词表 / 能力表里有、域内表里没有的死词**）在本仓复发过九次：
/// 先验命中了、闸门却把整句顶回去 ⇒ 用户看到「这句话不在记账这件事里」。
/// `把你刚才改的撤了` 就是第九次（`ed-zh-undo-you-2`，实跑 `gate[- prior=configure/你刚才改的撤]`）。
@Suite("自指撤销 · 域闸与动词表这一族逐字相同（2026-09-07）")
struct SelfUndoDomainGateTests {

    @Test("动词表 / 能力表里的每一条，域闸都接得住", arguments: [
        "你刚才那步", "你刚才那一步", "撤销你刚才", "撤回你刚才", "你上一步撤",
        "撤销你上一步", "你刚才改的撤", "把你改的撤", "你刚才做的撤",
        "undo what you just", "undo your last", "undo the last thing you",
        "revert what you just", "undo your change",
    ])
    func gateCatchesEveryMarker(_ marker: String) {
        #expect(AssistantRouterRules.hasDomainWord(marker))
    }

    @Test("门面句整句走得通（路由那一层）", arguments: [
        "把你刚才改的撤了", "把你刚才那步撤了", "撤销你刚才的改动",
        "undo what you just did", "undo your last change",
    ])
    func frontDoorSentencesRoute(_ s: String) {
        #expect(AssistantRouterRules.decide(utterance: s) == .verb(.configure))
    }

    /// ⛔ 反向哨兵：多轮那两张**整句相等**的短语表⛔ 别和这一族搞混
    /// （「撤销」在回执面前是撤销、在卡面前是「算了」，碑在 `AssistantThreadRules.undoPhrases`）。
    @Test("⛔ 反向哨兵：裸的「撤销」不靠这一族开闸")
    func bareUndoIsAPhraseNotADomainWord() {
        #expect(AssistantThreadRules.undoPhrases.contains("撤销"))
    }
}

// MARK: - ⑭ 清掉存钱目标：倒装 + 否定那一族（B069 VR-11，2026-10-13）

/// 病例 held-out `cf-zh-savings-clear-bucun`「不存了，把存钱目标去掉」：修前 prior=log/存了 ⇒ 一张没金额的存入草稿
/// （final-1.0 零模型与 AFM 3 held-out 实跑都是）。修法按族推广（⛔ 不对着 held-out 那一句调）：
/// 配动词那一族收「动作 + 存钱目标」的倒装 / 动宾两种语序与英文同族；被否定的「存了」不投记账票。
@Suite("清掉存钱目标 · 倒装 + 否定（B069 VR-11，2026-10-13）")
struct SavingsGoalClearFamilyTests {

    /// 第二跳的候选全集（同 `SmartSettingsView.resolveConfigure`：⛔ featureGuide 不进这一跳）。
    private let keys = CapabilityKey.allCases.filter { $0 != .featureGuide }.map(\.rawValue)

    @Test("倒装 / 动宾 / 英文同族落 configure，能力候选首位是 savingsGoalClear", arguments: [
        "把存钱目标删掉", "把存钱目标清掉吧", "存钱目标删了吧", "算了不存了，存钱目标删了吧",
        "remove my savings goal", "delete the savings goal", "get rid of my savings goal",
        "clear the savings goal", "no more savings goal please",
    ])
    func clearFamilyRoutesToConfigure(_ sentence: String) {
        // 第九轮收敛裁定：这些旧正向病例含封闭信号，现只询问。
        let asks: Set<String> = ["no more savings goal please", "算了不存了，存钱目标删了吧"]
        if asks.contains(sentence) {
            #expect(AssistantRouterRules.decide(utterance: sentence) == .unclear)
            #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: sentence) == .unclear)
            #expect(AssistantCapabilityMatcher.options(for: sentence, allKeys: CapabilityKey.allCases.map(\.rawValue)).isEmpty)
            return
        }

        #expect(AssistantRouterRules.decide(utterance: sentence) == .verb(.configure))
        #expect(AssistantCapabilityMatcher.candidates(for: sentence).first == "savingsGoalClear")
    }

    @Test("被否定的「存了」不投记账票：裸的「不存了」落 chips（⛔ 不是存入草稿，也不替用户猜成清目标）", arguments: [
        "这个月不存了", "不存了", "别存了",
    ])
    func negatedSavingIsNotALogVote(_ sentence: String) {
        #expect(AssistantRouterRules.prior(sentence)?.verb != .log)
        #expect(AssistantRouterRules.decide(utterance: sentence) == .unclear)
    }

    @Test("⛔ 反向哨兵：真存入、问句、否定在后面的「存了不少」照旧", arguments: [
        ("往存钱目标里存了 500", AssistantVerb.log), ("今天存了 300", .log), ("这个月存了不少 500", .log),
        ("上个月存了 500，这个月不存了", .log), ("存钱目标还差多少", .query),
    ])
    func positiveSavingStillLogs(_ sentence: String, _ verb: AssistantVerb) {
        #expect(AssistantRouterRules.prior(sentence)?.verb == verb)
    }

    /// ⛔ 问句里的「清掉存钱目标」不投票（修前修后都落 chips）—— ⛔ 一句问话不许变成一张清目标的卡。
    @Test("⛔ 反向哨兵：问句形状里的「存钱目标删掉」不投配动词票", arguments: [
        "存钱目标删掉之后还能恢复吗", "存钱目标删掉了吗",
    ])
    func clearFamilySilentInQuestions(_ sentence: String) {
        #expect(AssistantRouterRules.prior(sentence)?.verb != .configure)
    }

    /// ⛔「关掉 / 关闭 + 存钱目标」照旧归模块开关（R-I 约定），这一族一个字都没碰它。
    @Test("⛔ 「关掉存钱目标」照旧先命中模块开关")
    func turnOffStaysModuleSwitch() {
        #expect(AssistantCapabilityMatcher.candidates(for: "关掉存钱目标").first == "moduleDisable")
    }

    /// ⭐ 第二稿（2026-10-13，第三轮盲写 dev 打出来的）：「存钱目标」与清除动作**隔着几个字**、英文清除动词的同族说法
    /// （碑在 `AssistantRouterRules.hasSavingsGoalClearShape`）。第一稿的字面量认不出它们 ⇒ chips。
    /// ⚠️ 这里的句子刻意不抄盲写 dev 那几句（那份语料自己量），是同一结构的别的说法。
    @Test("VR-11 第二稿：存钱目标与清除动作隔着几个字 / 英文清除动词 ⇒ configure，候选首位 savingsGoalClear", arguments: [
        "那个存钱目标我已经删了", "存钱目标我不要了", "这个存钱目标就不用了", "删掉我的存钱目标",
        "scrap my savings goal", "ditch the savings goal", "stop my savings goal",
    ])
    func separatedClearShapeRoutesToConfigure(_ sentence: String) {
        // 第九轮收敛裁定：这些旧正向病例含封闭信号，现只询问。
        let asks: Set<String> = ["存钱目标我不要了", "这个存钱目标就不用了"]
        if asks.contains(sentence) {
            #expect(AssistantRouterRules.decide(utterance: sentence) == .unclear)
            #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: sentence) == .unclear)
            #expect(AssistantCapabilityMatcher.options(for: sentence, allKeys: CapabilityKey.allCases.map(\.rawValue)).isEmpty)
            return
        }

        #expect(AssistantRouterRules.hasSavingsGoalClearShape(sentence))
        #expect(AssistantRouterRules.decide(utterance: sentence) == .verb(.configure))
        #expect(AssistantCapabilityMatcher.candidates(for: sentence).first == "savingsGoalClear")
    }

    /// ⛔ 结构判据的射程：问句、「提醒」、没点名存钱目标、真存入 / 设值 / 问路都不算。
    @Test("VR-11 第二稿反向哨兵：问句 / 提醒 / 没点名存钱目标 / 存入 / 设值 / 问路照旧", arguments: [
        "存钱目标删了吗", "这个存钱目标能删掉吗", "stop my savings goal reminders", "把那个目标给删了",
        "存钱目标怎么删", "存钱目标改成 5000", "往存钱目标里存了 500", "combine my savings goal with the budget",
    ])
    func separatedClearShapeStaysNarrow(_ sentence: String) {
        #expect(!AssistantRouterRules.hasSavingsGoalClearShape(sentence))
        #expect(AssistantRouterRules.prior(sentence)?.marker != "<savings-goal-clear>")
    }

    /// ⭐ 多轮：挂起（预算追问 / 存钱目标金额追问 / 配置卡 / 记账草稿卡）时，这一族照旧落**新话题**（⛔ 不被吃成填槽 / 改卡）。
    /// ⚠️ `<savings-goal-clear>` 是尖括号哨兵，不在 `AssistantThreadRules.namesAnotherVerb` 的白名单里 ——
    ///    这里钉的是另外几道闸兜得住：换话题闸（存钱目标是另一个话题）、同话题反方向（金额追问时候选首位是它的反面）、草稿补丁为空。
    @Test("VR-11 第二稿 × 多轮：挂起时这一族照旧落新话题")
    func separatedClearShapeStartsAFreshTurn() {
        let draft = LedgerSentenceDraft(merchant: "星巴克", amount: 32, amountToken: "32", amountCandidateCount: 1,
                                        currency: "GBP", day: .today, daySaid: false, category: nil)
        let pendings: [AssistantPending] = [
            .slot(capability: "budgetSet", field: "budgetAmount"),
            .slot(capability: "savingsGoalSet", field: "savingsGoalAmount"),
            .card(.config(capability: "budgetSet")),
            .card(.logDraft(draft)),
        ]
        for pending in pendings {
            for sentence in ["那个存钱目标我已经删了", "scrap my savings goal"] {
                let got = AssistantThreadRules.follow(pending: pending, utterance: sentence, categories: []).canonical
                if got != "fresh" { Issue.record("挂起 \(String(describing: pending)) 时「\(sentence)」落 \(got)") }
            }
        }
    }

    /// ⭐ N-A2（2026-10-14，assistant-fixes-r3；审查 new-findings N-A2）：清除动作被**否定**或被**正反问** ⇒ ⛔ 不是一张清目标的卡
    /// （判据碑在 `AssistantRouterRules.savingsGoalClearVetoShapesCJK`）。前五句是审查点名的病例（修前零模型全部 configure /
    /// `<savings-goal-clear>`）；其余是同一族的别的说法，含修前命中表里字面量的（「别把存钱目标删了」「don't delete my savings goal」）
    /// 与命中 R-I 方向词「取消」的（「千万别取消存钱目标」）。
    @Test("N-A2：否定 / 正反问的清目标说法 ⇒ 不落配动词", arguments: [
        "存钱目标别删了", "存钱目标不用删了", "存钱目标要不要删掉", "别删掉我的存钱目标", "don't scrap my savings goal",
        "存钱目标先不删了", "别把存钱目标删了", "不要把我的存钱目标删掉", "别删掉存钱目标", "千万别取消存钱目标",
        "存钱目标不取消了", "存钱目标能不能删掉", "要不要把存钱目标删了", "存钱目标是否删除",
        "don't delete my savings goal", "please don't clear the savings goal", "no need to delete the savings goal",
        "I won't scrap the savings goal", "don\u{2019}t scrap my savings goal", "should I delete my savings goal",
    ])
    func negatedOrQuestionedClearIsNotAClear(_ sentence: String) {
        #expect(AssistantRouterRules.savingsGoalClearIsVetoed(sentence))
        #expect(!AssistantRouterRules.hasSavingsGoalClearShape(sentence))
        // 2026-10-31 v30（裁定 356 / 358 第九轮整句存疑；assistant-2 `b0677606`）：被否定 / 被问的管理命令，先验落
        //   `configure/<doubtful-management-command>`，好让整句存疑那道闸接住它；落点仍是 chips（下面 `decide` 那一行钉着）。
        //   ⛔ 清目标那几条标记自己照旧投不出 configure 票。
        let p = AssistantRouterRules.prior(sentence)
        #expect(p?.verb != .configure || p?.marker == "<doubtful-management-command>")
        #expect(AssistantRouterRules.decide(utterance: sentence) != .verb(.configure))
        // ⭐ 第四稿（N-A7）：第二跳候选的字面量那一路同样不摆清目标（「别删掉存钱目标」「千万别取消存钱目标」
        //    「don't delete my savings goal」第三稿这里照旧是 [savingsGoalClear]）；送进模型的那一份（`options`）也没有它
        //    （候选空了不交全集、只剩设目标时不补反面）。
        #expect(!AssistantCapabilityMatcher.candidates(for: sentence).contains("savingsGoalClear"))
        #expect(!AssistantCapabilityMatcher.options(for: sentence, allKeys: keys).contains("savingsGoalClear"))
    }

    /// ⭐ N-A7（2026-10-14，assistant-fixes-r4；r3 审查）：否决形状补全 —— ① 副词「太 / 很 / 是很 / 不太」；② 「把 + 小句内至多 8 个字」
    /// 的宾语；③ 点名存钱目标的小句以问号（? / ？）收尾。这 21 句在 06066c5b 与第三稿上零模型全部落 configure（字面量 / 结构形状 /
    /// R-I 方向词「取消」），其中 20 句第二跳候选里摆着 savingsGoalClear（「存钱目标暂时不太想取消」候选为空）——
    /// `docs/validation/release-followup-2026-10-11/assistant-fixes-r4/logs/probes/cmp3-r4-na7.*.txt`。
    /// ⭐ 第五稿（r4 审查 minor）：「把」字宾语小句内不限长 —— 后三句宾语 11 / 15 / 14 字，第四稿零模型照旧 configure / 清目标在候选里
    /// （`docs/validation/release-followup-2026-10-11/assistant-fixes-r5/logs/zm/r5-d.zh.r4.tsv`）。
    @Test("N-A7：副词 / 把字宾语 / 句尾问号的清目标说法 ⇒ 不落配动词、候选不摆清目标", arguments: [
        "存钱目标我不太想删掉", "存钱目标不是很想删掉", "不太想删掉存钱目标", "我不是很想删掉存钱目标", "存钱目标不很想删了",
        "存钱目标暂时不太想取消", "存钱目标别太急着删掉", "我不太想取消存钱目标", "别把我那个存钱目标删了",
        "不要把我设的存钱目标删掉", "千万别把这个存钱目标给删了",
        "存钱目标删掉？", "存钱目标删了?", "删掉存钱目标？", "要删掉存钱目标？", "存钱目标取消？",
        "delete my savings goal?", "remove the savings goal?", "scrap my savings goal ?", "cancel my savings goal?",
        "get rid of the savings goal?",
        "别把我好不容易定的存钱目标删了", "不要把我上个月刚刚设好的那个存钱目标删掉", "千万别把我辛辛苦苦攒了半年的存钱目标给删了",
    ])
    func vetoShapesCoverAdverbsObjectsAndQuestionMarks(_ sentence: String) {
        #expect(AssistantRouterRules.savingsGoalClearIsVetoed(sentence))
        #expect(!AssistantRouterRules.hasSavingsGoalClearShape(sentence))
        // 2026-10-31 v30（裁定 356 / 358 第九轮整句存疑；assistant-2 `b0677606`）：被否定 / 被问的管理命令，先验落
        //   `configure/<doubtful-management-command>`，好让整句存疑那道闸接住它；落点仍是 chips（下面 `decide` 那一行钉着）。
        //   ⛔ 清目标那几条标记自己照旧投不出 configure 票。
        let p = AssistantRouterRules.prior(sentence)
        #expect(p?.verb != .configure || p?.marker == "<doubtful-management-command>")
        #expect(AssistantRouterRules.decide(utterance: sentence) != .verb(.configure))
        // ⭐ 第五稿：被否决的句子也⛔ 不落 edit（「…刚刚设好的…」那句的先验是 edit/刚刚，碑在 `vetoedClearLanding`）。
        #expect(AssistantRouterRules.decide(utterance: sentence) != .verb(.edit))
        #expect(!AssistantCapabilityMatcher.candidates(for: sentence).contains("savingsGoalClear"))
        #expect(!AssistantCapabilityMatcher.options(for: sentence, allKeys: keys).contains("savingsGoalClear"))
    }

    /// ⭐ N-A7：被否决、又没有别的候选的句子 —— 用户在 chips 上点「改设置」（`SmartSettingsView.run` 与路由共用一处）时的第二跳。
    /// 第五稿（r4 审查 minor）在这里交「全集减清目标」给模型（第四稿给空 ⇒ `.noCandidate` ⇒ 只剩一句问话，savingsGoalSet 一并没了，是死路）。
    /// ⭐⭐ B097 ⑧ 第三轮审查修补（2026-10-20）推翻「全集减」：模型拿到剩下的全集会替用户挑一张**别的话题**的卡（审查拿生产
    ///    `pickCapabilityOutcome` 实跑：「Don't rename Dining to Food」→ categoryDelete、「主币种别动」→ walletReceiptEnable …）。
    ///    ⇒ 第二跳给空（⛔ 交模型），「⛔ 不给死路」由同一话题的能力 chips 兑现（`AssistantCapabilityMatcher.vetoedTopicChoices`）——
    ///    r4 担心丢掉的 savingsGoalSet 就在那一排里，排在被否定的清目标前面。肯定句照旧 [savingsGoalClear, savingsGoalSet]。
    @Test("N-A7：否决之后第二跳⛔ 交模型，同话题 chips 里有 savingsGoalSet（⛔ 不给死路）；肯定句照旧二选一")
    func vetoedClearDropsOnlyTheClearOption() {
        for sentence in ["别删掉存钱目标", "千万别取消存钱目标", "don't delete my savings goal", "delete my savings goal?",
                         "存钱目标我不太想删掉", "别把我那个存钱目标删了", "别把我好不容易定的存钱目标删了"] {
            let options = AssistantCapabilityMatcher.options(for: sentence, allKeys: keys)
            if !options.isEmpty { Issue.record("「\(sentence)」第二跳交了模型（应为空）：\(options)") }
            let choices = AssistantCapabilityMatcher.vetoedTopicChoices(for: sentence, allKeys: keys)
            if choices.first != "savingsGoalSet" || !choices.allSatisfy({ $0.hasPrefix("savingsGoal") }) {
                Issue.record("「\(sentence)」同话题 chips 应以 savingsGoalSet 打头、只在存钱目标这个话题里，实为 \(choices)")
            }
        }
        for sentence in ["删掉存钱目标", "delete my savings goal"] {
            #expect(AssistantCapabilityMatcher.options(for: sentence, allKeys: keys) == ["savingsGoalClear", "savingsGoalSet"])
        }
        // 没点名存钱目标的句子不受这道否决影响。
        // 2026-10-31 v30：候选空时⛔ 不再交全集（assistant-2 `8931ff84`「用户没有指出动作或设置时继续询问，不能把全集交模型代选」，
        //   同批 `AssistantCapabilityOppositeTests` 已改；与 ROOT-A2-01 同一方向）⇒ 给空、落 chips。
        #expect(AssistantCapabilityMatcher.candidates(for: "嗯") == [])
        #expect(AssistantCapabilityMatcher.options(for: "嗯", allKeys: keys).isEmpty)
    }

    /// ⭐ 第五稿（r4 审查 minor）：问号那一条只在小句**含清除动作**、而且**不是请求框架**时否决（碑在
    /// `AssistantRouterRules.questionVetoesClear`）。第四稿把下面三组都否决了（零模型 `logs/zm/r5-d.*.r4.tsv`）：
    ///  ① 请求框架（can you / could you / would you / will you / can u；可以…吗 / 能…吗）—— 第四稿候选空、options 空；
    ///     本稿照 06066c5b：英文落配动词、候选首位 savingsGoalClear（确认卡兜底），中文由「吗」接成 chips、第二跳 [savingsGoalClear, savingsGoalSet]；
    ///  ② 没有清除动作的问号小句（「存钱目标？」「我的存钱目标呢？」「savings goal?」）—— 第四稿 options 空（死路），本稿照 06066c5b 交全集；
    ///  ③ 改 / 设目标的问号句（「存钱目标改成 5000？」）—— 第四稿 options [savingsGoalSet]，本稿照 06066c5b [savingsGoalSet, savingsGoalClear]。
    /// 照旧否决的对照：清除动作 + 问号、没有请求框架（「delete my savings goal?」「存钱目标删掉？」「存钱目标不要了？」）；
    /// 「can I delete my savings goal?」由英文否决形状（问许可的 can I）接，⛔ 不是请求框架。
    @Test("第五稿：问号否决要有清除动作、⛔ 不收请求框架")
    func questionVetoNeedsAClearActionAndNoRequest() {
        for sentence in ["can you delete my savings goal?", "could you remove the savings goal?", "can you get rid of my savings goal?",
                         "would you clear my savings goal?", "can u scrap my savings goal?", "will you cancel my savings goal?"] {
            #expect(!AssistantRouterRules.savingsGoalClearIsVetoed(sentence))
            #expect(AssistantRouterRules.decide(utterance: sentence) == .unclear)
            #expect(AssistantCapabilityMatcher.candidates(for: sentence).first == "savingsGoalClear")
        }
        for sentence in ["删掉存钱目标可以吗？", "能帮我删掉存钱目标吗？", "可以帮我把存钱目标删了吗？"] {
            #expect(!AssistantRouterRules.savingsGoalClearIsVetoed(sentence))
            #expect(AssistantRouterRules.decide(utterance: sentence) == .unclear)
            #expect(AssistantCapabilityMatcher.options(for: sentence, allKeys: keys).isEmpty)
        }
        for sentence in ["存钱目标？", "我的存钱目标呢？", "savings goal?", "存钱目标能删掉吗？", "存钱目标？删了吧"] {
            #expect(!AssistantRouterRules.savingsGoalClearIsVetoed(sentence))
            #expect(AssistantCapabilityMatcher.options(for: sentence, allKeys: keys).isEmpty)
        }
        for sentence in ["存钱目标改成 5000？", "change my savings goal to 3000?"] {
            #expect(!AssistantRouterRules.savingsGoalClearIsVetoed(sentence))
            #expect(AssistantCapabilityMatcher.options(for: sentence, allKeys: keys).isEmpty)
        }
        for sentence in ["delete my savings goal?", "存钱目标删掉？", "存钱目标不要了？", "can I delete my savings goal?"] {
            #expect(AssistantRouterRules.savingsGoalClearIsVetoed(sentence))
            #expect(AssistantRouterRules.decide(utterance: sentence) != .verb(.configure))
        }
    }

    /// ⭐ 第五稿（自查落点打出来的）：清目标被否决的句子 —— 拒绝⛔ 变写入（碑在 `AssistantRouterRules.vetoedClearLanding`）。
    /// ① edit 一律不接：edit 那一跳不认否定，会把被否掉的「删」读成批量删除。零模型落 `bulk{delete … kind=savingsDeposit}` 的：
    ///    「别删掉存钱目标，刚才那笔改成 30」第四稿（06066c5b 是清目标卡）、「别删掉刚刚设的存钱目标」06066c5b 与第四稿、
    ///    「不要把我上个月刚刚设好的那个存钱目标删掉」「千万别把我刚才设的存钱目标删了」本稿去掉 8 字上限后的中间稿
    ///    （`docs/validation/release-followup-2026-10-11/assistant-fixes-r5/logs/probes/r5-e.zh.*.txt`）；其余同族（第四稿落 edit 的改类拒绝卡）。
    /// ② log 只认真标记：「别把 3000 的存钱目标删了」本稿中间稿、「存钱目标 3000 删掉？」第四稿、「存钱目标 3000 别删了」「不要删掉 5000 那个存钱目标」
    ///    「别删存钱目标，3000 挺好的」06066c5b 起零模型落 `log/<amount>`（一张 3000 / 5000 的记账草稿，`logs/zm/r5-h.zh.*.tsv`）。
    /// 对照：没被否决的 edit / 金额句照旧；被否决、但另一小句用真标记说了记一笔 / 改成多少 / 查账的照旧落 log / configure / query。
    @Test("第五稿：被否决的清目标句⛔ 落 edit、⛔ 靠形状哨兵落 log（不管票从哪来）")
    func vetoedClearNeverBecomesAWrite() {
        for sentence in ["别删掉存钱目标，刚才那笔改成 30", "不要把我上个月刚刚设好的那个存钱目标删掉", "别删掉刚刚设的存钱目标",
                         "别删我刚刚设的存钱目标", "千万别把我刚才设的存钱目标删了", "存钱目标别删，刚刚那笔记错了",
                         "别把 3000 的存钱目标删了", "存钱目标 3000 删掉？", "存钱目标 3000 别删了", "不要删掉 5000 那个存钱目标",
                         "别删存钱目标，3000 挺好的"] {
            #expect(AssistantRouterRules.savingsGoalClearIsVetoed(sentence))
            #expect(AssistantRouterRules.decide(utterance: sentence) == .unclear)
            // 模型 + 标签票投 edit / log / configure 时同样落 chips（判据在路由收口，⛔ 不只管先验）。
            for verb in [AssistantVerb.edit, .log, .configure] {
                #expect(AssistantRouterRules.vetoedClearLanding(.verb(verb), prior: nil, utterance: sentence) == .unclear)
            }
            #expect(AssistantRouterRules.vetoedClearLanding(.verb(.query), prior: nil, utterance: sentence) == .verb(.query))
            // 快捷指令「Log by Sentence」那条通道同样⛔ 把它读成一笔新支出递去确认（交给助手；碑在 `LogSentenceIntent.requiresAssistant`）——
            // 「别把 3000 的存钱目标删了」本稿中间稿、「存钱目标 3000 删掉？」第四稿、「存钱目标 3000 别删了」06066c5b 起先验都落 log/<amount>。
            #expect(LogSentenceIntent.requiresAssistant(sentence))
        }
        #expect(!LogSentenceIntent.requiresAssistant("今天存了 200"))
        #expect(!LogSentenceIntent.requiresAssistant("星巴克 32"))
        // 没被否决：一票都不拦。
        #expect(AssistantRouterRules.vetoedClearLanding(.verb(.edit), prior: (.edit, "那笔"), utterance: "把刚才那笔改成 30") == .verb(.edit))
        #expect(AssistantRouterRules.vetoedClearLanding(.verb(.log), prior: (.log, "<amount>"), utterance: "星巴克 32") == .verb(.log))
        #expect(AssistantRouterRules.decide(utterance: "把刚才那笔改成 30") == .verb(.edit))
        // 被否决、但用户用真标记说了别的写动作：清目标那一道收口照旧不拦。
        #expect(AssistantRouterRules.vetoedClearLanding(.verb(.log), prior: (.log, "存了"), utterance: "别删掉存钱目标，今天存了 200") == .verb(.log))
        // 2026-10-31 v30：整句落点改成 chips —— 裁定 356 / 358（第九轮整句存疑：否定的配置指令连同第二条指令整句多问一句，
        //   ⛔ 不用第二条指令抵消）；assistant-2 `b0677606` 的 `<doubtful-management-command>` 先验把它送进那道闸。
        #expect(AssistantRouterRules.decide(utterance: "别删掉存钱目标，今天存了 200") == .unclear)
        #expect(AssistantRouterRules.decide(utterance: "别把存钱目标删了，帮我记一笔午饭 30") == .unclear)
        #expect(AssistantRouterRules.decide(utterance: "存钱目标别删了，改成 3000") == .unclear)
        #expect(AssistantRouterRules.decide(utterance: "别删掉存钱目标，这个月花了多少") == .unclear)
    }

    /// N-A7：问号只算**直接收尾**、又点名存钱目标的那个小句（切句口径 `LedgerSentenceRules.clauses`）。
    @Test("N-A7：问号收尾的小句怎么切")
    func questionMarkedClausesFollowClauses() {
        #expect(AssistantRouterRules.questionMarkedClauses("存钱目标删掉？") == ["存钱目标删掉"])
        #expect(AssistantRouterRules.questionMarkedClauses("delete my savings goal ?") == ["delete my savings goal"])
        #expect(AssistantRouterRules.questionMarkedClauses("先看看预算？再删掉存钱目标") == ["先看看预算"])
        #expect(AssistantRouterRules.questionMarkedClauses("删掉存钱目标，？").isEmpty)
        #expect(AssistantRouterRules.questionMarkedClauses("删掉存钱目标。").isEmpty)
        // 问号收尾的小句没点名存钱目标 ⇒ 不否决（照旧落配动词）。
        #expect(!AssistantRouterRules.savingsGoalClearIsVetoed("先看看预算？再删掉存钱目标"))
    }

    /// ⛔ N-A2 反向哨兵：「不要了 / 不用了」本身就是清除说法；否定落在别的词上（犹豫 / 管 / 再存 / 别的账）、
    /// 或客气的「can you」请求，照旧落配动词、候选首位 savingsGoalClear。
    /// ⭐ 第四稿（N-A7）补的哨兵：「太」不带否定字、肯定的「把」字句、句号 / 叹号收尾、隔着逗号的「不管了」「别犹豫了」。
    /// ⭐ 第五稿：「把」字宾语不限长之后的同类哨兵 —— 否定字（+ 至多两个副词）之后紧跟的是名单外的字（犹 / 了 / 忘 / 拖）、「把」不紧跟否定字，
    ///    或否定在逗号前的另一小句（「没事，把…」）⇒ 照旧肯定句；请求框架 + 问号（「can you delete my savings goal?」）照旧落配动词。
    @Test("N-A2 反向哨兵：肯定的清目标说法照旧落 configure", arguments: [
        "存钱目标我不要了", "这个存钱目标就不用了", "那个存钱目标我已经删了", "存钱目标没用了删了吧",
        "我不想再存了，存钱目标删掉吧", "不管了直接删掉存钱目标", "别犹豫了，删掉存钱目标", "别删账，删掉存钱目标",
        "删掉存钱目标，别删别的", "scrap my savings goal", "cancel my savings goal, don't need it",
        "don't worry, just delete my savings goal", "can you delete my savings goal",
        "存钱目标太难攒了，删掉存钱目标吧", "把存钱目标删了吧", "我想把那个存钱目标删掉", "存钱目标删掉。", "删掉存钱目标！",
        "不管了，把存钱目标删了", "存钱目标很久没用了，删掉存钱目标", "别犹豫了把存钱目标删掉",
        "delete my savings goal.", "delete my savings goal!", "remove my savings goal now",
        "别犹豫了把我那个存钱目标删掉", "不用想了把我设的存钱目标删了吧", "没事，把我好不容易定的存钱目标删了吧",
        "别忘了把存钱目标删掉", "不想再拖了把存钱目标删了", "can you delete my savings goal?", "could you remove the savings goal?",
    ])
    func affirmativeClearStillConfigures(_ sentence: String) {
        // 第九轮收敛裁定：这些旧正向病例含封闭信号，现只询问。
        let asks: Set<String> = ["can you delete my savings goal?", "cancel my savings goal, don't need it", "could you remove the savings goal?", "don't worry, just delete my savings goal", "不想再拖了把存钱目标删了", "不用想了把我设的存钱目标删了吧", "不管了直接删掉存钱目标", "不管了，把存钱目标删了", "删掉存钱目标，别删别的", "别删账，删掉存钱目标", "别忘了把存钱目标删掉", "别犹豫了把存钱目标删掉", "别犹豫了把我那个存钱目标删掉", "别犹豫了，删掉存钱目标", "存钱目标很久没用了，删掉存钱目标", "存钱目标我不要了", "存钱目标没用了删了吧", "我不想再存了，存钱目标删掉吧", "没事，把我好不容易定的存钱目标删了吧", "这个存钱目标就不用了"]
        if asks.contains(sentence) {
            #expect(AssistantRouterRules.decide(utterance: sentence) == .unclear)
            #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: sentence) == .unclear)
            #expect(AssistantCapabilityMatcher.options(for: sentence, allKeys: CapabilityKey.allCases.map(\.rawValue)).isEmpty)
            return
        }

        #expect(!AssistantRouterRules.savingsGoalClearIsVetoed(sentence))
        #expect(AssistantRouterRules.decide(utterance: sentence) == .verb(.configure))
        #expect(AssistantCapabilityMatcher.candidates(for: sentence).first == "savingsGoalClear")
    }

    /// N-A2：否决只拿掉「清目标」那一票 —— 同一句里另一件配动词的事照旧（「存钱目标别删了，改成 3000」修前候选
    /// [savingsGoalClear, savingsGoalSet]，结构形状把清目标顶到了首位）。
    @Test("N-A2：否决之后同句里的「改成 3000」照旧落设目标")
    func vetoKeepsTheOtherConfigureRequest() {
        let sentence = "存钱目标别删了，改成 3000"
        #expect(AssistantRouterRules.decide(utterance: sentence) == .unclear)
        #expect(AssistantCapabilityMatcher.candidates(for: sentence) == ["savingsGoalSet"])
        // ⭐ 第四稿（N-A7）：⛔ 不把清目标当反面补回去 ⇒ 候选一条、零模型（第三稿是 [savingsGoalSet, savingsGoalClear] 交模型二选一）。
        #expect(AssistantCapabilityMatcher.options(for: sentence, allKeys: keys).isEmpty)
    }

    /// N-A2 × 多轮：挂起时否定的清目标说法同样落新话题（⛔ 不被吃成填槽 / 改卡）。
    @Test("N-A2 × 多轮：挂起时否定的清目标说法照旧落新话题")
    func vetoedClearStartsAFreshTurn() {
        let draft = LedgerSentenceDraft(merchant: "星巴克", amount: 32, amountToken: "32", amountCandidateCount: 1,
                                        currency: "GBP", day: .today, daySaid: false, category: nil)
        let pendings: [AssistantPending] = [
            .slot(capability: "budgetSet", field: "budgetAmount"),
            .slot(capability: "savingsGoalSet", field: "savingsGoalAmount"),
            .card(.config(capability: "budgetSet")),
            .card(.logDraft(draft)),
        ]
        // ⭐ 第四稿（N-A7）：字面量那一路的三句（候选不再摆清目标之后，挂起「存钱目标改成多少」时照旧落新话题）。
        // ⭐ 第五稿：「把」字长宾语与「刚刚设的」两句（路由收口不落 edit 之后，多轮那一侧照旧落新话题）。
        for pending in pendings {
            for sentence in ["存钱目标别删了", "don't scrap my savings goal",
                             "别删掉存钱目标", "don't delete my savings goal", "delete my savings goal?",
                             "别把我好不容易定的存钱目标删了", "别删掉刚刚设的存钱目标"] {
                let got = AssistantThreadRules.follow(pending: pending, utterance: sentence, categories: []).canonical
                if got != "fresh" { Issue.record("挂起 \(String(describing: pending)) 时「\(sentence)」落 \(got)") }
            }
        }
    }
}
