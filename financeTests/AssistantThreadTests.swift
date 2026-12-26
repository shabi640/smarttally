//
//  AssistantThreadTests.swift
//  financeTests
//
//  钉住「有界多轮对话」那台状态机（`AssistantThread` / `AssistantThreadRules`）。
//
//  ⛔ **零 `import FoundationModels`**（三处碑文明令，五门要求 0 skipped）——
//     多轮那两跳窄 schema 的模型调用不在这里测，它在 `scripts/ailab` 的 P10。
//     这里测的是**模型交活之前的那道裁定**：这一句话到底是在接着上一句说话，
//     还是一句新话 —— 而那一整道裁定是纯代码，也正是这条链路真正会出错的地方。
//
//  ⭐ 读者分组（每组各挡一类静默失败）—— 下面列的是最初那五条要点；后续批次各组的碑写在本组的
//     MARK 下面（⚠️ MARK 编号与这份要点表**不是同一套**：要点 ⑤ 是 MARK ⑥；MARK ⑦ 缺号是既有的，
//     ⛔ 别顺手补）：
//  ① **转移矩阵**：五种挂起 × 八类输入逐格断言。⭐ 这张表就是「有界」的定义 ——
//     多一格没被断言的转移，就多一条「用一句关于别的事的话去改一张卡」的路。
//  ② **换话题即弃挂起**：两道闸（说的是另一件设置 / 说的是另一种动作）各有门面句。
//     ⚠️ 失败方向是刻意选的：宁可把跟进读成新话题，⛔ 不可把新话题读成跟进。
//  ③ **一层不嵌套 + 清空时机 + 超时**：`hold` 是覆盖不是压栈；到期即失效。
//     ⭐⭐ **唯一例外**（2026-09-21）：「这笔分给谁？」那一问**自己的答话**过期照认
//     （`AssistantThread.outlivesTTL`；`ttl` 常数一个字没动）—— 读者在 ⑨ 那一组。
//  ④ **值闸**：金额那一格仍然全部代码解析（⛔ 多轮没有把已经关死的门重新打开）；
//     一句里两个数一个都不取。
//  ⑤ **词表与注册表对拍**：每条 `CapabilityKey` 都要有话题归属、
//     `soleField` 与注册表的值域逐条一致 —— 加一条能力忘登记，这里当场红。
//

import Testing
import Foundation
@testable import finance

// MARK: - 脚手架

private let testCategories = ["餐饮", "日用", "咖啡", "Dining", "Groceries"]

/// 一份最小可用的草稿（金额缺着 —— 那正是多轮最常见的起点）。
private func draft(amount: Double? = nil,
                   merchant: String? = "星巴克",
                   category: String? = nil) -> LedgerSentenceDraft {
    LedgerSentenceDraft(merchant: merchant,
                        amount: amount,
                        amountToken: amount.map { String(Int($0)) },
                        amountCandidateCount: amount == nil ? 0 : 1,
                        currency: "GBP",
                        day: .today,
                        daySaid: false,
                        category: category)
}

private func follow(_ pending: AssistantPending,
                    _ utterance: String,
                    categories: [String] = testCategories) -> AssistantFollowUp {
    AssistantThreadRules.follow(pending: pending, utterance: utterance, categories: categories)
}

private let budgetSlot = AssistantPending.slot(capability: "budgetSet", field: "budgetAmount")
private let budgetCard = AssistantPending.card(.config(capability: "budgetSet"))
private let budgetReceipt = AssistantPending.card(.receipt(key: "budgetSet"))

// MARK: - ① 转移矩阵（每个状态 × 每类输入）

@Suite("多轮状态机 · 状态 × 输入 转移矩阵")
struct AssistantThreadMatrixTests {

    /// 八种挂起形态（`.card(.config)` 取数值单格 / 词表单格 / 多格 三档）。
    /// ⭐ 2026-09-20 第八种：`draft.names` = 草稿卡在屏上且刚问过「这笔分给谁？」。
    static let states: [(name: String, pending: AssistantPending)] = [
        ("slot", budgetSlot),
        ("card.config.single", budgetCard),
        ("card.config.narrow", .card(.config(capability: "homeCurrencySet"))),
        ("card.config.multi", .card(.config(capability: "recurringAdd"))),
        ("card.draft", .card(.logDraft(draft()))),
        ("card.receipt", budgetReceipt),
        ("card.opaque", .card(.opaque)),
        ("draft.names", .draftSlot(field: .splitNames, draft: draft())),
    ]

    /// ⭐ **门面表**：每一格都是一句会真的被打出来的话。
    @Test("八种挂起 × 八类输入：转移逐格钉死")
    func transitionMatrix() {
        // (状态名, 输入, 期望 label)
        let matrix: [(state: String, input: String, expect: String)] = [
            // —— 输入类 A：「不要了」（整句相等）
            ("slot", "不要了", "dismiss"),
            ("card.config.single", "算了", "dismiss"),
            ("card.config.narrow", "不要了", "dismiss"),
            ("card.config.multi", "cancel", "dismiss"),
            ("card.draft", "不要了", "dismiss"),
            ("card.receipt", "never mind", "dismiss"),
            ("card.opaque", "取消", "dismiss"),
            // ⭐ 2026-09-21（§7-103 ④）：问句还在场时这一句回绝的是**那一问**，⛔ 不是整张卡 ——
            //   落 `.draftNames([])`（撤问句、卡留着、零写入）。回绝过 / 名单读到之后照旧 `dismiss`
            //   （`dismissAtTheQuestionRetiresOnlyTheQuestion` 那一条把三档都钉着）。
            ("draft.names", "不要了", "draftNames"),

            // —— 输入类 B：「撤销刚才那个」——⭐ 只有回执撤得动，其余一律「算了」
            ("slot", "撤销", "dismiss"),
            ("card.config.single", "撤销刚才那个", "dismiss"),
            ("card.config.narrow", "撤销", "dismiss"),
            ("card.config.multi", "undo", "dismiss"),
            ("card.draft", "撤销", "dismiss"),
            ("card.receipt", "撤销刚才那个", "undo"),
            ("card.opaque", "undo that", "dismiss"),
            // ⭐ 同上那一格：卡还没落库时「撤销」= 「算了」，而问句在场时「算了」只撤那一问。
            ("draft.names", "撤销", "draftNames"),

            // —— 输入类 C：换话题（点名另一件设置）
            ("slot", "把主要币种换成欧元", "fresh"),
            ("card.config.single", "把语言换成英文", "fresh"),
            ("card.config.narrow", "把预算改成 800", "fresh"),
            ("card.config.multi", "把预算设成 2000", "fresh"),
            ("card.draft", "把预算改成 800", "fresh"),
            ("card.receipt", "打开 App 锁", "fresh"),
            ("card.opaque", "把预算改成 800", "fresh"),
            ("draft.names", "把预算改成 800", "fresh"),

            // —— 输入类 D：换动词（一句查账 / 一句新账）
            ("slot", "这个月花了多少", "fresh"),
            ("card.config.single", "星巴克 32", "fresh"),
            ("card.config.narrow", "这个月花了多少", "fresh"),
            ("card.config.multi", "这个月花了多少", "fresh"),
            ("card.draft", "这个月花了多少", "fresh"),
            ("card.receipt", "星巴克 32", "fresh"),
            ("card.opaque", "星巴克 32", "fresh"),
            // ⭐ `ownVerb` 对这一档恒 nil —— 这一格靠 `follow` 里那条**排在名单前面**的逃生口
            //   （`hasDomainWord` 认得「花了」），⛔ 不是靠换动词闸。排在名单后面的话，
            //   这句不带空格的整段中文会被切成一段、当成一个人名吃掉（名单下限是 1）。
            ("draft.names", "这个月花了多少", "fresh"),

            // —— 输入类 E：代码读得出的值
            ("slot", "800", "slotValue"),
            ("card.config.single", "改成 900", "cardValue"),
            // 币种那一格没有代码词表 —— 一个裸数字对它什么也不是（⛔ 别硬塞）。
            ("card.config.narrow", "800", "fresh"),
            ("card.config.multi", "800", "fresh"),      // 多格能力不进多轮
            ("card.draft", "改成 900", "draftPatch"),
            ("card.receipt", "800", "fresh"),
            ("card.opaque", "800", "fresh"),
            ("draft.names", "改成 900", "draftPatch"),

            // —— 输入类 F：要走单格窄 schema 的值（自由文本 / 运行时词表）
            ("slot", "咖啡", "unresolved"),             // budgetAmount 是数值格 → 读不出
            // ⚠️ 确认卡那条路「读不出来」一律落新话题（卡已经完整了，见 `follow` 的碑）。
            ("card.config.single", "改成咖啡", "fresh"),
            ("card.config.narrow", "改成欧元", "cardNarrow"),
            ("card.config.multi", "咖啡", "fresh"),
            ("card.draft", "店名改成 Tesco", "draftPatch"),
            ("card.receipt", "咖啡", "fresh"),
            ("card.opaque", "咖啡", "fresh"),
            // ⭐⭐ 这一格钉的是「**草稿补丁先跑**」：名单先跑会把它切成两段干净的「名字」
            //    （2 段 / 无数字 / 不长 / 不在停用词表），把一次改店名静默读成两个人名。
            ("draft.names", "店名改成 Tesco", "draftPatch"),

            // —— 输入类 G：读不出值（话题没变、动词没变）
            ("slot", "我不知道", "unresolved"),
            ("card.config.single", "我不知道", "fresh"),
            ("card.config.narrow", "我不知道", "fresh"),
            ("card.config.multi", "我不知道", "fresh"),
            ("card.draft", "我不知道", "fresh"),
            ("card.receipt", "我不知道", "fresh"),
            ("card.opaque", "我不知道", "fresh"),
            // ⚠️ 与 `card.draft` 的 G（`fresh`）**刻意不同**：问过一句之后挂起要留着、如实再问；
            //    没问过就别赖着。（「我」在自称词闸里 ⇒ 不是名单 ⇒ 落 unresolved。）
            // ⚠️ 这一格 2026-09-21 **没跟着改**（本机实测 `unresolved(splitNames)`）：非答话表里
            //    收的是裸的「不知道」，而「我不知道」四个字整句不在表里、「我」也不是可剥的垫词
            //    ⇒ 走不到那一支。⛔ 别顺手把它改成 `draftNames`。
            ("draft.names", "我不知道", "unresolved"),

            // —— 输入类 H：空
            ("slot", "   ", "fresh"),
            ("card.config.single", "", "fresh"),
            ("card.config.narrow", "", "fresh"),
            ("card.config.multi", "", "fresh"),
            ("card.draft", "", "fresh"),
            ("card.receipt", "", "fresh"),
            ("card.opaque", "", "fresh"),
            ("draft.names", "", "fresh"),
        ]

        // ⭐ 每个状态都要在每一类输入里出现一次（⛔ 漏一格 = 少钉一条转移）。
        #expect(matrix.count == Self.states.count * 8)

        for row in matrix {
            guard let state = Self.states.first(where: { $0.name == row.state }) else {
                Issue.record("矩阵里的状态名 \(row.state) 不在 states 表里")
                continue
            }
            let got = follow(state.pending, row.input).label
            #expect(got == row.expect,
                    "\(row.state) + 「\(row.input)」期望 \(row.expect)，实际 \(got)")
        }
    }

    /// 没有挂起时**什么都不接**（多轮只在挂起在场时存在）。
    @Test("零挂起：任何一句都是新话题")
    func noPendingIsAlwaysFresh() {
        let thread = AssistantThread()
        for text in ["800", "不要了", "撤销刚才那个", "日期改昨天", "星巴克 32"] {
            #expect(thread.follow(text, categories: testCategories) == .fresh)
        }
    }
}

// MARK: - ② 换话题即弃挂起

@Suite("多轮状态机 · 换话题即弃挂起")
struct AssistantThreadTopicTests {

    /// ⭐ 门面句：在等「预算改成多少」时，用户改口说币种。
    @Test("点名另一件设置 → 挂起作废")
    func foreignTopicDropsPending() {
        #expect(follow(budgetSlot, "主要币种换成欧元") == .fresh)
        #expect(follow(budgetSlot, "change my main currency to EUR") == .fresh)
        #expect(follow(budgetCard, "把账单周期改成每月 5 号") == .fresh)
        // 草稿卡在场时说别的设置，同样作废。
        #expect(follow(.card(.logDraft(draft())), "打开储值卡模块") == .fresh)
    }

    /// ⭐ 第二道闸：一句话里一个话题词都没有，但它明摆着是别的动词。
    @Test("换动词 → 挂起作废（查账 / 问路 / 改账）")
    func foreignVerbDropsPending() {
        #expect(follow(budgetSlot, "这个月花了多少") == .fresh)
        #expect(follow(budgetSlot, "how much did I spend this month") == .fresh)
        #expect(follow(budgetSlot, "怎么导出账本") == .fresh)
        #expect(follow(budgetCard, "上个月所有星巴克都归到餐饮") == .fresh)
    }

    /// ⚠️ **裸金额不算换动词** —— `AssistantRouterRules.prior` 对「800 块」给的是
    /// `.log`，而那恰恰是一次填槽最标准的形状。这一条是那道闸的哨兵。
    @Test("裸金额不触发换动词闸")
    func bareAmountIsNotAnotherVerb() {
        #expect(AssistantThreadRules.namesAnotherVerb("800 块", own: .configure) == false)
        #expect(follow(budgetSlot, "800 块").label == "slotValue")
        #expect(follow(budgetSlot, "£800").label == "slotValue")
    }

    /// ⭐⭐ 草稿卡把 `category` 这个话题**占为己有**（`ownTopics`），别的卡面前照旧是换话题。
    @Test("「分类」在草稿卡面前是格子、在确认卡面前是话题")
    func categoryTopicIsOwnedByDraft() {
        #expect(follow(.card(.logDraft(draft())), "分类换咖啡").label == "draftPatch")
        #expect(follow(.card(.logDraft(draft())), "新建一个分类叫咖啡") == .fresh)
        #expect(follow(budgetCard, "分类换咖啡") == .fresh)
        #expect(follow(budgetSlot, "新建一个分类叫咖啡") == .fresh)
    }

    /// ⛔ 「取消」整句 = 撤这张卡；「取消预算」是一条能力 —— 两者必须分得开。
    /// ⚠️ 这是「短语表按整句相等判、⛔ 不按子串」那条碑的读者。
    @Test("「取消」与「取消预算」不是一回事")
    func dismissPhrasesAreWholeUtteranceOnly() {
        #expect(follow(budgetCard, "取消") == .dismiss)
        // 「取消预算」点名了 budget 话题，而挂起本身就是 budget → 不算换话题；
        // 但它也**不是**「算了」——它读不出一个数，落到再问一次 / 新话题。
        #expect(follow(budgetCard, "取消预算").label == "fresh")
        #expect(follow(.card(.logDraft(draft())), "取消预算") == .fresh)
        #expect(AssistantThreadRules.matchesPhrase("取消预算",
                                                   in: AssistantThreadRules.dismissPhrases) == false)
    }
}

// MARK: - ③ 一层不嵌套 · 清空时机 · 超时

@Suite("多轮状态机 · 有界（一层 / 清空 / 超时）")
struct AssistantThreadBoundsTests {

    /// ⭐⭐ **`hold` 是覆盖，不是压栈。** 这一条就是「一层，不嵌套」的全部实现。
    @Test("挂起只有一层：新的覆盖旧的，⛔ 不压栈")
    func holdReplacesNeverStacks() {
        var thread = AssistantThread()
        thread.hold(budgetSlot)
        #expect(thread.pending == budgetSlot)
        thread.hold(.card(.config(capability: "appLanguageSet")))
        #expect(thread.pending == .card(.config(capability: "appLanguageSet")))
        // ⛔ 没有任何一条路能把 budgetSlot 再拿回来。
        thread.clear()
        #expect(thread.pending == nil)
    }

    @Test("清空之后一切归零")
    func clearResetsEverything() {
        var thread = AssistantThread()
        thread.hold(budgetSlot)
        thread.clear()
        #expect(thread.pending == nil)
        #expect(thread.isExpired() == false)   // 没有挂起就谈不上过期
        #expect(thread.follow("800") == .fresh)
    }

    /// ⭐ 超时：挂起有保质期。到期 = 当作新话题，⛔ 不是报错。
    /// ⚠️ 这条测试名是**全称句**，而 2026-09-21 起它有一个例外：等名单那一档自己的答话
    ///   过期照认（`AssistantThread.outlivesTTL`，读者在 ⑨ 那一组）。这里钉的是缺槽追问那一档。
    @Test("超过 TTL 的挂起当作不存在（等名单那一档的答话除外，见 ⑨）")
    func pendingExpires() {
        var thread = AssistantThread()
        let held = Date()
        thread.hold(budgetSlot, at: held)

        let justInside = held.addingTimeInterval(AssistantThread.ttl - 1)
        #expect(thread.isExpired(justInside) == false)
        #expect(thread.follow("800", now: justInside).label == "slotValue")

        let justOutside = held.addingTimeInterval(AssistantThread.ttl + 1)
        #expect(thread.isExpired(justOutside) == true)
        #expect(thread.follow("800", now: justOutside) == .fresh)
        // ⚠️ 过期不清挂起（`follow` 是 nonmutating）—— 清空由调用方按结论走。
        #expect(thread.pending == budgetSlot)
    }

    @Test("TTL 是 5 分钟（改它 = 改判据，评测台要重录）")
    func ttlIsFiveMinutes() {
        #expect(AssistantThread.ttl == 300)
    }
}

// MARK: - ④ 值闸（金额仍然全部代码解析）

@Suite("多轮状态机 · 缺槽追问的值闸")
struct AssistantThreadValueTests {

    @Test("数值格：一句里恰好一个数才算数")
    func numericSlotNeedsExactlyOneAmount() {
        #expect(follow(budgetSlot, "800") == .slotValue(field: "budgetAmount", value: "800"))
        #expect(follow(budgetSlot, "改成 800") == .slotValue(field: "budgetAmount", value: "800"))
        #expect(follow(budgetSlot, "800.50") == .slotValue(field: "budgetAmount", value: "800.50"))
        // ⛔ 两个数一个都不取（同 `.multipleAmounts` 那条碑：别挑一个）。
        #expect(follow(budgetSlot, "800 或者 1000") == .unresolved(field: "budgetAmount"))
    }

    /// ⭐ 封闭词表那一族：整句就是那个值，或者一句里恰好一个在词表里的数。
    @Test("封闭词表格：代码先试一次，试不出才交给窄 schema")
    func fixedSlotTriesCodeFirst() {
        let periodSlot = AssistantPending.slot(capability: "monthPeriodSet",
                                               field: "monthPeriodDay")
        #expect(follow(periodSlot, "5") == .slotValue(field: "monthPeriodDay", value: "5"))
        #expect(follow(periodSlot, "改成 5") == .slotValue(field: "monthPeriodDay", value: "5"))
        // v7（E1：`MonthPeriod.customDays` 放到 2…31）：29 现在是合法档，代码直接读出（1.0 这里断言交窄 schema）；
        // 词表外的例子换成 32 → 代码读不出 → 交给 anyOf（模型编不出词表外的值）
        #expect(follow(periodSlot, "29") == .slotValue(field: "monthPeriodDay", value: "29"))
        #expect(follow(periodSlot, "32") == .slotNarrow(field: "monthPeriodDay"))

        let densitySlot = AssistantPending.slot(capability: "rowDensitySet", field: "rowDensity")
        #expect(follow(densitySlot, "compact") == .slotValue(field: "rowDensity", value: "compact"))
        #expect(follow(densitySlot, "紧一点") == .slotNarrow(field: "rowDensity"))
    }

    /// 自由文本格（新分类名）直接交给单格窄 schema —— ⛔ 代码不猜名字。
    @Test("自由文本格：交给单格窄 schema")
    func freeTextSlotGoesToModel() {
        let slot = AssistantPending.slot(capability: "categoryCreate", field: "newCategoryName")
        #expect(follow(slot, "咖啡") == .slotNarrow(field: "newCategoryName"))
        #expect(follow(slot, "叫「宠物」") == .slotNarrow(field: "newCategoryName"))
    }

    /// ⭐⭐ 这条链路上最贵的一种错：卡还在屏幕上时用户打了一句新账。
    @Test("「星巴克 32」永远不会变成「把预算改成 32」")
    func newSentenceIsNeverASlotValue() {
        #expect(follow(budgetSlot, "星巴克 32") == .fresh)
        #expect(follow(budgetCard, "星巴克 32") == .fresh)
        #expect(follow(budgetCard, "Tesco 12.40") == .fresh)
    }

    /// 值闸的判据表本身。
    @Test("代码解析的只有那三格数值格")
    func numericFieldsAreExactlyThree() {
        #expect(AssistantThreadRules.numericFields == ["budgetAmount", "savingsGoalAmount", "amount"])
    }

    /// ⭐⭐ 「模型把当前值原样抄回来」那道闸（模拟器实测打出来的那条）。
    /// ⛔ 删了它，一句「Change my monthly budget」会得到一句假话：「已经是这样了」。
    @Test("一个数都没说时，`没有变化` 不算数")
    func noValueSaidMeansNotReallyNoChange() {
        #expect(AssistantThreadRules.namedNoValue(capability: "budgetSet",
                                                  field: "budgetAmount",
                                                  utterance: "Change my monthly budget"))
        #expect(AssistantThreadRules.namedNoValue(capability: "budgetSet",
                                                  field: "budgetAmount",
                                                  utterance: "把预算改一下"))
        // 用户真的说了一个数 → 那就是一次货真价实的「已经是这样了」。
        #expect(!AssistantThreadRules.namedNoValue(capability: "budgetSet",
                                                   field: "budgetAmount",
                                                   utterance: "把预算设成 800"))
        // ⛔ 不推广到自由文本 / 词表格：「换成英文」里的「英文」是个值，只是代码读不了。
        #expect(!AssistantThreadRules.namedNoValue(capability: "appLanguageSet",
                                                   field: "appLanguage",
                                                   utterance: "把语言换成英文"))
        #expect(!AssistantThreadRules.namedNoValue(capability: "categoryCreate",
                                                   field: "newCategoryName",
                                                   utterance: "新建一个分类"))
    }
}

// MARK: - ⑤ 草稿逐句补丁

@Suite("多轮状态机 · 草稿逐句补丁")
struct AssistantThreadDraftPatchTests {

    private func patch(_ text: String) -> AssistantDraftPatch {
        AssistantThreadRules.draftPatch(utterance: text, categories: testCategories)
    }

    @Test("日期：「日期改昨天」只动日期那一格")
    func datePatch() {
        let p = patch("日期改昨天")
        #expect(p.day == .daysAgo(1))
        #expect(p.amountToken == nil)
        #expect(p.category == nil)
        #expect(p.touched == ["day"])
    }

    @Test("分类：「分类换咖啡」只动分类那一格")
    func categoryPatch() {
        let p = patch("分类换咖啡")
        #expect(p.category == "咖啡")
        #expect(p.touched == ["category"])
        // 词表里没有的名字读不出来 → 空补丁（⛔ 不凭空造一个分类）。
        #expect(patch("分类换宠物").isEmpty)
    }

    @Test("金额：「改成 900」只动金额那一格")
    func amountPatch() {
        let p = patch("改成 900")
        #expect(p.amountToken == "900")
        #expect(p.touched == ["amount"])
        #expect(patch("900").amountToken == "900")
    }

    @Test("档位：「这是充值」走代码侧词表（⛔ 模型不碰）")
    func kindPatch() {
        #expect(patch("这是充值").kind == .topUp)
        #expect(patch("其实是垫付的").kind == .reimbursable)
    }

    @Test("商户独占一档：有店名标记就只出商户（走单格窄 schema）")
    func merchantPatchIsExclusive() {
        let p = patch("店名改成 Tesco")
        // 2026-10-31 v30：整句「店名改成 X」由代码直接切出店名（assistant-2 `82ba6462`（商户与金额复合跟进；读者 `AssistantThreadMerchantFollowUpEvidenceTests`））；商户独占一档照旧（下两行）。
        #expect(p.merchant == "Tesco")
        #expect(!p.merchantNeedsModel)
        #expect(p.amountToken == nil)
        #expect(p.touched == ["merchant"])
        #expect(patch("merchant is Tesco").merchantNeedsModel)
    }

    @Test("一句可以同时动两格")
    func multiFieldPatch() {
        let p = patch("昨天 32")
        #expect(p.day == .daysAgo(1))
        #expect(p.amountToken == "32")
        #expect(p.touched == ["amount", "day"])
    }

    /// ⭐⭐ **残余闸**：剪光认出来的东西之后还有内容 = 这是一句新话，不是补丁。
    @Test("残余闸：一句新账不是补丁")
    func residueGateRejectsNewSentences() {
        #expect(patch("星巴克 32").isEmpty)
        #expect(patch("昨天在星巴克花了 32").isEmpty)
        #expect(patch("Tesco 12.40").isEmpty)
    }

    /// 补丁打上去之后的语义。⚠️ 三条：日期跟着置 `daySaid`、金额跟着置
    /// `amountCandidateCount = 1`、没说的格子一个都不动。
    @Test("补丁只动它说了的那几格")
    func patchAppliesNarrowly() {
        let base = draft(amount: nil, merchant: "星巴克", category: "餐饮")
        let patched = patch("改成 900").applied(to: base)
        #expect(patched.amount == 900)
        #expect(patched.amountToken == "900")
        #expect(patched.amountCandidateCount == 1)   // 否则草稿卡会继续报「一句话好几笔」
        #expect(patched.merchant == "星巴克")          // ⛔ 没说的格子不动
        #expect(patched.category == "餐饮")
        #expect(patched.daySaid == false)

        let dated = patch("日期改昨天").applied(to: base)
        #expect(dated.day == .daysAgo(1))
        #expect(dated.daySaid == true)               // ⛔ 不许把默认值渲染成「识别到的」
        #expect(dated.amount == nil)
    }

    /// 三句连改：⭐ 场景 3 的门面链路（每一句都是独立的一层挂起，⛔ 不嵌套）。
    @Test("连续三句：星巴克 32 → 日期改昨天 → 分类换咖啡")
    func threeTurnChain() {
        var current = draft(amount: 32, merchant: "星巴克")
        let first = follow(.card(.logDraft(current)), "日期改昨天")
        guard case .draftPatch(let p1) = first else {
            Issue.record("第二句该是一份补丁，实际 \(first.label)")
            return
        }
        current = p1.applied(to: current)
        #expect(current.day == .daysAgo(1))

        let second = follow(.card(.logDraft(current)), "分类换咖啡")
        guard case .draftPatch(let p2) = second else {
            Issue.record("第三句该是一份补丁，实际 \(second.label)")
            return
        }
        current = p2.applied(to: current)
        #expect(current.category == "咖啡")
        // ⭐ 前两句的结果都还在（补丁是叠加的，⛔ 不是每次重新抽整句）。
        #expect(current.amount == 32)
        #expect(current.merchant == "星巴克")
        #expect(current.day == .daysAgo(1))
    }
}

// MARK: - ⑥ 词表与注册表对拍（会红的读者）

@Suite("多轮状态机 · 词表与注册表对拍")
struct AssistantThreadTableTests {

    /// ⭐⭐ **加一条能力忘登记话题，这里当场红。**
    /// 忘登记的后果不是编译错误，是「这条能力的确认卡在多轮里读不出换话题」——
    /// 一句关于别的事的话会被读成改它的值。
    @Test("每条 CapabilityKey 都有话题归属（featureGuide 除外，理由在案）")
    func everyCapabilityHasATopic() {
        /// 刻意没有话题的那几条，理由紧跟。
        ///
        /// ⚠️⚠️ **判据是「这条能力会不会摆出一张身上带着值的确认卡」**，
        /// ⛔ 不是「零写入」—— 2026-09-02 波 4 订正（原来这段写的是后者，
        /// 而那只是当时四条豁免恰好都成立的一个**巧合**）：
        /// `assistantUndoLast` 不是 `.noWrite`（它是 `.interactive`），却同样
        /// **结构上摆不出 `.proposal`** —— `SmartSettingsView.resolveConfigure`
        /// 在 `extract` 之前就把它分岔走了，落屏的是那一条记录**自己**的撤销卡
        /// （`.card(.opaque)` 那一档）。给它一个话题只会让「换话题即弃挂起」
        /// 那道闸在一张本来就什么都不挂的卡上空转。
        let exempt: [CapabilityKey: String] = [
            .featureGuide: "档 1.5 指路，零写入，压根不会摆出一张可以被改值的卡",
            .settingsRead: "波 1 · 读设置：零写入，落的是读卡",
            .capabilityIndex: "波 1 ·「你能做什么」：零写入，落的是读卡",
            .assistantLogRead: "波 1 · 流水只读：零写入，落的是读卡",
            .assistantUndoLast:
                "波 4 ·「撤销你刚才那步」：它自己零写入（preview 只读、apply 抛 "
                + ".interactiveOnly），落屏的是那一条记录自己的撤销卡 ⇒ 没有一格值可以被改",
            // ⭐ 波 5（2026-09-02 · B5-01）：导航零写入，落的是一张**导航卡** ——
            //   它身上唯一那颗按钮是「带我去」，没有一格值可以被下一句话改掉。
            //   ⚠️ 次数卡那三条**不在这里**：它们摆的是真确认卡（一份名单可以被
            //   下一句话改掉），所以各有自己的话题（`tallyCounter`）。
            .navigateTo: "波 5 · 导航：零写入，落的是导航卡（只有一颗「带我去」）",
        ]
        for key in CapabilityKey.allCases {
            let topic = AssistantThreadRules.topic(forCapability: key.rawValue)
            if exempt[key] != nil {
                #expect(topic == nil, "\(key.rawValue) 在豁免里却登记了话题")
                continue
            }
            #expect(topic != nil, "\(key.rawValue) 没有话题归属")
        }
        // v7（T）：反向那半（豁免名单 == `CapabilityRegistry.readOnlyKeys` ∪ 撤销）删了 —— 能力注册表在 v7 是 shim，没有那张表。
    }

    /// 话题名必须真的出现在词表里（登记了一个没有词的话题 = 那条能力的闸门是空的）。
    @Test("每个话题名都在 topics 词表里有词")
    func everyTopicHasMarkers() {
        let declared = Set(AssistantThreadRules.topics.map(\.topic))
        for key in CapabilityKey.allCases {
            guard let topic = AssistantThreadRules.topic(forCapability: key.rawValue) else { continue }
            #expect(declared.contains(topic), "话题 \(topic) 没有对应的词表条目")
        }
        for entry in AssistantThreadRules.topics {
            #expect(!entry.markers.isEmpty)
        }
    }

    /// ⚠️ 中英同批 —— 这条纪律在本仓已经翻过六次车。每个话题两半都要有。
    @Test("每个话题的词表中英两半都在")
    func topicsAreBilingual() {
        for entry in AssistantThreadRules.topics {
            let hasCJK = entry.markers.contains { $0.contains { $0.unicodeScalars.contains { $0.value > 0x2E80 } } }
            let hasLatin = entry.markers.contains { $0.allSatisfy { $0.isASCII } }
            #expect(hasCJK, "话题 \(entry.topic) 缺中文那半")
            #expect(hasLatin, "话题 \(entry.topic) 缺英文那半")
        }
    }

    /// 词表里不许有重复（重复 = 有人抄了两遍，改一处漏一处）。
    @Test("词表无重复")
    func tablesHaveNoDuplicates() {
        let all = AssistantThreadRules.topics.flatMap(\.markers)
            .map(AssistantRouterRules.normalize)
        #expect(Set(all).count == all.count, "topics 有重复词")

        let dismiss = AssistantThreadRules.dismissPhrases.map(AssistantRouterRules.normalize)
        #expect(Set(dismiss).count == dismiss.count)
        let undo = AssistantThreadRules.undoPhrases.map(AssistantRouterRules.normalize)
        #expect(Set(undo).count == undo.count)
        // ⛔ 两张短语表不许交叉（同一句话不能既是「算了」又是「撤销」）。
        #expect(Set(dismiss).isDisjoint(with: Set(undo)))
    }

    /// ⚠️ 多格能力**结构上进不了多轮**（这是「有界」的一部分，不是遗漏）。
    @Test("多格能力不进多轮")
    func multiFieldCapabilitiesStayOut() {
        for key in [CapabilityKey.recurringAdd, .recurringUpdate, .ruleUpsert, .categoryRename] {
            #expect(AssistantThreadRules.soleField(of: key.rawValue) == nil)
            #expect(follow(.card(.config(capability: key.rawValue)), "改成 900") == .fresh)
        }
    }

    /// 挂起的 `label` 里**只有技术标识符**（它进日志 —— ⛔ 用户数据永不进）。
    @Test("挂起的 label 零用户数据")
    func pendingLabelCarriesNoUserData() {
        let sensitive = AssistantPending.card(.logDraft(draft(amount: 4.5, merchant: "星巴克")))
        #expect(sensitive.label == "card:draft")
        #expect(!sensitive.label.contains("星巴克"))
        #expect(!sensitive.label.contains("4.5"))
        #expect(budgetSlot.label == "slot:budgetSet.budgetAmount")
        #expect(budgetReceipt.label == "card:receipt:budgetSet")
        // ⭐ 等名单那一档（2026-09-20）：两段式结构名，草稿那一半一个字都不进。
        let names = AssistantPending.draftSlot(field: .splitNames,
                                               draft: draft(amount: 4.5, merchant: "星巴克"))
        #expect(names.label == "draftSlot:splitNames")
        #expect(!names.label.contains("星巴克"))
        #expect(!names.label.contains("4.5"))
    }
}

// MARK: - ⑧ 「这笔分给谁？」—— 等名单那一档（2026-09-20）

/// 助手读出一笔说了 AA 的账之后，卡下面问一句「这笔分给谁？」；用户下一句粘一份名单。
///
/// ⭐ 名单**零模型调用**：`LedgerSentenceRules.splitNames` 是纯函数，`value(for:)` 一步都不走。
/// ⭐ 结论里**只交个数**（`detail == "names=N"`）：这一格装的是用户朋友的真名。
/// ⚠️ 名单一律用合成名，⛔ 不把真人名字抄进仓。
/// ⭐⭐ **一整个名字本身就是话题词 / 域内词**这一族（Grace / Tally / Gaston / 阿蚊）2026-09-22
///    修复批收掉大半，判据与理由在 `AssistantThreadRules.splitNameLikeMarkers` 上面那段碑，
///    读者在本文件末尾那个 suite。⛔ 仍在案四类（照旧 `.fresh`）：单行只用空格隔开且撞的不是
///    豁免词（`Gaston Tom` / `阿蚊 小王`）、中文多字昵称（`口袋`）、两人都撞词的逗号句
///    （`Gaston, Payet`）、带句读被切段器整份拒掉的写法（`Tom, Grace, Ben.`）。
/// ⚠️ 落 `.fresh` 的代价如实写（2026-09-21 审查订正，第一版写轻了）：挂起被清（问句随之撤下）、
///    整份名单送去路由；之后再贴也进不了名单 —— 只能到 AA 计算器里手填，或把原句重说一遍。
///    草稿卡本身不撤（`.fresh` 只 `clearThread()`，⛔ 不 `drop`），「去确认」照样按得下。
///    ⛔ 别去改 `topics` 那张表（改一个词评测台 golden 要重录）。
///    ⭐ **跨名字拼出来的词**（`Karen David` ⊃「a renda」）是另一条判据：名单那一档两道闸逐段判，
///    见 `AssistantThreadRules.markerWithinNames`。
@Suite("多轮状态机 · 等名单那一档")
struct AssistantThreadSplitNamesTests {

    private let asking = AssistantPending.draftSlot(field: .splitNames, draft: draft(amount: 110))
    private let roster = "小王 浜哥 宇馳 鑫楠 振業 Tony 小彭 明洲 昕恩 Hugo Karine Alena "
        + "Yuhan Roddy Davina 威力 雲昊 Shubhankar 博文 冉寶 Ocean 譚添 BBB 星豪"

    @Test("⭐ 粘一整份名单 ⇒ 读成名单，个数是 24（⛔ 不是 25）")
    func rosterIsReadAsNames() {
        let f = follow(asking, roster)
        // 2026-09-20 用户明令「不用在代码里默认多加一个『我』」在多轮这一侧的机器读者。
        #expect(f.canonical == "draftNames(names=24)")
        guard case .draftNames(let names) = f else {
            Issue.record("没读成名单：\(f.canonical)")
            return
        }
        #expect(names.first == "小王")
        #expect(names.last == "星豪")
    }

    @Test("一个名字也是合法答话（我 + 他两个人的 AA）")
    func singleNameIsAnAnswer() {
        #expect(follow(asking, "小王").canonical == "draftNames(names=1)")
    }

    @Test("⭐ 结论里只交个数，零人名（进日志的那两个串都查一遍）")
    func followUpCarriesNoNames() {
        let f = follow(asking, roster)
        #expect(f.label == "draftNames")
        #expect(f.detail == "names=24")
        #expect(!f.detail.contains("小王"))
    }

    @Test("⭐ 口径修饰句 / 带标签头 ⇒ 不是名单，挂起留着、如实再问")
    func qualifiersAreNotNames() {
        // ⛔ 「我在不在这份名单里」不由句子读出 —— 落点是 AA 计算器上那一格。
        #expect(follow(asking, "小王 浜哥 我不在这份名单里").label == "unresolved")
        #expect(follow(asking, "People: 小王 浜哥").label == "unresolved")
    }

    @Test("⭐ 逃生口：一句新账 / 一句查账 ⇒ 交路由（⛔ 别赖在名单这一问上）")
    func newTopicsEscape() {
        #expect(follow(asking, "星巴克 32").label == "fresh")
        #expect(follow(asking, "这个月花了多少").label == "fresh")
    }

    /// ⭐⭐ 2026-09-21 审查修复：两道换话题闸原来判在「删掉空白后的整串」上，相邻两个名字能拼出一个词
    /// （审查按源码原样抽出两张词表复刻：常见英国名随机抽 20 人约 8% 至少撞一次），撞上就整份送去路由。
    @Test("⭐⭐ 相邻名字拼出来的词⛔ 不算命中（名单那一档逐段判）")
    func adjacentNamesDoNotSpellKeywords() {
        #expect(follow(asking, "Karen David Tom").canonical == "draftNames(names=3)")   // ⊃ 葡语 a renda
        #expect(follow(asking, "Jamie Terry").canonical == "draftNames(names=2)")       // ⊃ 德语 miete
        #expect(follow(asking, "Willow Esme").canonical == "draftNames(names=2)")       // ⊃ owes me
        #expect(follow(asking, "Pierre Capucine").canonical == "draftNames(names=2)")   // ⊃ 话题词 recap
        // 多词条目按**词边界**找：「owes megan」里⛔ 截不出「owes me」。
        #expect(follow(asking, "Joe Owes Megan").canonical == "draftNames(names=3)")
    }

    @Test("⭐ 逐段判之后，该交路由的照旧交路由")
    func perSegmentGatesStillRoute() {
        #expect(follow(asking, "打开 App 锁").label == "fresh")        // 多词条目原样出现在句子里
        #expect(follow(asking, "turn on app lock").label == "fresh")
        #expect(follow(asking, "把预算改成八百").label == "fresh")     // 一整段里含话题词
        #expect(follow(asking, "诊断").label == "fresh")              // 单独一个话题词
        // 普通草稿卡那一档逐字照旧整串判（名单那一套只在等名单那一档生效）。
        #expect(follow(.card(.logDraft(draft(amount: 110))), "Karen David Tom").label == "fresh")
    }

    /// ⭐ 2026-09-21 审查修复：数字逃生口第一版排在名单**前面**，接龙里的序号一律把整句送去路由。
    @Test("⭐ 接龙贴进来 ⇒ 读成名单（数字逃生口排在名单后面）")
    func numberedRosterIsReadNotRouted() {
        #expect(follow(asking, "1. 小王 2. 小李 3. 小张").canonical == "draftNames(names=3)")
        #expect(follow(asking, "1. 小王\n2. 小李").canonical == "draftNames(names=2)")
        // 裸数字照旧交路由；改金额照旧被草稿补丁先接住。
        #expect(follow(asking, "4个人").label == "fresh")
        #expect(follow(asking, "改成 120").label == "draftPatch")
    }

    @Test("没被问过时粘一份名单 ⇒ 新话题（⛔ 不许被草稿卡顺手抓走）")
    func rosterWithoutAskingIsFresh() {
        #expect(follow(.card(.logDraft(draft(amount: 110))), roster).label == "fresh")
    }

    /// ⭐⭐ 2026-09-21 审查打回第一版：先回一句「稍等」被读成一人名单之后，挂起退回了普通草稿卡，
    /// 接着贴的真名单被当成新话题送去路由。今天读到名单后挂起**留在等名单那一档**，再贴就覆盖。
    ///
    /// ⚠️ **本条同日第二次改口**（§7-103 ④）：「稍等」今天落 `.draftNamesLater`（问句留在屏上），
    ///   ⛔ 不再是一人名单 —— 那一半的读者是下面 ⑫ 那个 suite。这里钉的仍是原来那件事：
    ///   **先回过一句什么、再贴真名单，真名单覆盖得上去**。举例换成一句表外漏网的客气话
    ///   （「得嘞」）—— 它照旧被读成一人名单，正是这条路要接住的那一档。
    @Test("⭐ 先回一句表外的客气话、再贴真名单 ⇒ 真名单覆盖上去（⛔ 不许被送去路由）")
    func laterRosterReplacesEarlierAnswer() {
        #expect(follow(asking, "得嘞").canonical == "draftNames(names=1)")
        var answered = draft(amount: 110)
        answered.splitNames = ["得嘞"]
        let stillAsking = AssistantPending.draftSlot(field: .splitNames, draft: answered)
        #expect(follow(stillAsking, roster).canonical == "draftNames(names=24)")
        // 「稍等」那一档同样接得住（问句留着，挂起没动）。
        #expect(follow(asking, "稍等").canonical == "draftNamesLater")
        #expect(follow(asking, "稍等").label != "draftNames")
    }

    @Test("名单已经读到过：读不出的一句按草稿卡老规矩当新话题（⛔ 不再追问）")
    func answeredDraftDoesNotNag() {
        var answered = draft(amount: 110)
        answered.splitNames = ["小王", "浜哥"]
        let stillAsking = AssistantPending.draftSlot(field: .splitNames, draft: answered)
        #expect(follow(stillAsking, "我不知道").label == "fresh")
        // 草稿补丁照旧接得住。
        #expect(follow(stillAsking, "改成 120").label == "draftPatch")
    }

    @Test("问句的判据：说了 AA、金额读出来了、还没给名单")
    func needsSplitNamesGate() {
        var d = draft(amount: 110)
        d.shared = true
        #expect(d.needsSplitNames)
        d.splitNames = ["小王"]
        #expect(d.needsSplitNames == false, "问过一次、答过了就别再问")
        var noAmount = draft(amount: nil)
        noAmount.shared = true
        #expect(noAmount.needsSplitNames == false, "金额都没读出来时该问的是金额")
        #expect(draft(amount: 110).needsSplitNames == false, "没说 AA 就不问")
    }
}

// MARK: - ⑨ 「这笔分给谁？」那一问自己的答话⛔ 不随 5 分钟过期（2026-09-21，§7-103 ①）

/// **问句没有时间属性。** 它在屏上的寿命只由两个带事件的出口决定
/// （`SmartSettingsView.retireQuestion` 挂在 `syncThread` 换轮与 `clearThread` 两处），
/// 而 TTL 到期是随时间静默发生的 —— 没有事件可挂。于是修前到了第 5 分钟，屏幕承诺「在听」、
/// 状态机已经不听：用户照着问句去群里复制名单，回来粘进去，整段名单被当成新话题送去路由
/// （裸名单实测落域外），挂起还被清掉，再贴也回不去。
///
/// ⭐ 修法是让**问句承诺的那一部分**不看钟（`AssistantThread.outlivesTTL`），其余读法照旧看钟。
///   ⛔ 没有计时器、⛔ 不看 `scenePhase`、`ttl` 常数一个字没动。
///
/// ⚠️ 这一组钉的是**实例层**（`AssistantThread.follow`）；评测台 P10 直接调
///   `AssistantThreadRules.follow`、不经这一层，所以 golden 按构造不变。
///
/// ⚠️ **在案代价**（都由下面的用例钉着，⛔ 别当成缺陷顺手「修」掉；问句在场时的非答话 / 回绝过期后
///   同样 `.fresh`、说过「稍等」之后 ① 那道闸被续期重新打开 —— 两条写在 `outlivesTTL` 的 ①⑤）：
///  · 两人 AA 只粘**一个**名字、且翻群超过 5 分钟 ⇒ 那一句送路由（落点看得见：
///    卡还在、「去确认」照样按得下，重说一遍原句即可）；
///  · 名单已经在卡上时过期后**只认更长的一份** ⇒ 改正一个名字、有人退出那两种更新盖不上去；
///  · 读不出名单、但整段**长得像名单**的那一句过期后照旧如实再问（零写入、问句留着）。
@Suite("多轮状态机 · 等名单那一档的答话不随 TTL 过期")
struct AssistantThreadSplitNamesTTLTests {

    /// 挂起那一刻钉死的线程（⛔ 不读 `Date()`）。
    /// ⚠️ 叫 `held` 不叫 `thread` —— 免得 `let thread = thread(...)` 撞名。
    private func held(_ pending: AssistantPending) -> AssistantThread {
        var out = AssistantThread()
        out.hold(pending, at: anchor)
        return out
    }
    private let anchor = Date(timeIntervalSince1970: 1_700_000_000)
    private var inside: Date { anchor.addingTimeInterval(AssistantThread.ttl - 1) }
    private var late: Date { anchor.addingTimeInterval(AssistantThread.ttl + 1) }
    private var nextDay: Date { anchor.addingTimeInterval(86400) }

    private var asking: AssistantPending {
        var d = draft(amount: 110)
        d.shared = true
        return .draftSlot(field: .splitNames, draft: d)
    }
    private func onCard(_ names: [String]) -> AssistantPending {
        var d = draft(amount: 110)
        d.shared = true
        d.splitNames = names
        return .draftSlot(field: .splitNames, draft: d)
    }
    private let roster = "小王 浜哥 宇馳 鑫楠 振業 Tony 小彭 明洲 昕恩 Hugo Karine Alena "
        + "Yuhan Roddy Davina 威力 雲昊 Shubhankar 博文 冉寶 Ocean 譚添 BBB 星豪"

    /// ⭐⭐ 问句还在：翻群超过 5 分钟再粘整份名单 ⇒ 照样落到那张卡上。
    @Test("⭐⭐ 问句在屏上：过期后粘一份名单照样落到那张卡上")
    func rosterPastTTLLandsOnTheQuestion() {
        let thread = held(asking)
        #expect(thread.isExpired(late))
        #expect(thread.follow(roster, now: late).canonical == "draftNames(names=24)")
        #expect(thread.follow("1. 小王 2. 小李 3. 小张", now: late).canonical == "draftNames(names=3)")
        #expect(thread.follow("Tom Jerry", now: late).canonical == "draftNames(names=2)")
        // ⛔ 没有第二道时限：翻了一整天回来照样落卡。
        #expect(thread.follow(roster, now: nextDay).canonical == "draftNames(names=24)")
        // ⚠️ **在案代价**：单个名字（两人 AA）过期后送路由 —— 一段不带标点的零散话
        //    （「地铁两镑八」这类带记账先验的新账）也只切得出一段，两者在这一层分不开。
        //    ⇒ 判据是「≥ 2 个名字，或整段长得像名单」。5 分钟之内照旧收下（下面那一行）。
        #expect(thread.follow("小王", now: late) == .fresh)
        // ⑤ 等一下族：问句在屏上时过期照认（卡重摆、问句留着）；名单已在卡上时照旧到期。
        #expect(thread.follow("稍等", now: late).canonical == "draftNamesLater")
        #expect(held(onCard(["小王", "小李"])).follow("稍等", now: late) == .fresh)
        #expect(held(onCard([])).follow("稍等", now: late) == .fresh)
        #expect(thread.follow("小王", now: inside).canonical == "draftNames(names=1)")
        #expect(thread.follow("地铁两镑八", now: late) == .fresh)
    }

    /// ⭐ 问句还在：过期后读不出名单、但整段长得像一份粘进来的名单 ⇒ 如实再问（⛔ 不送路由）。
    @Test("⭐ 问句在屏上：过期后原样粘的群通知⛔ 不丢，如实再问")
    func unreadablePastTTLReasks() {
        let thread = held(asking)
        // 群通知原样带着换行 ⇒ 名单形状成立（`:` 让它切不出名单）。
        #expect(thread.follow("People:\n小王\n浜哥", now: late).canonical == "unresolved(splitNames)")
        // ⚠️ 同一句删掉换行就够不着「名单形状」那三条判据 ⇒ 过期后按新话题送路由。
        //    5 分钟之内两句都照旧再问（下面两行是对照，⛔ 不是空转）。
        #expect(thread.follow("People: 小王 浜哥", now: late) == .fresh)
        #expect(thread.follow("People: 小王 浜哥", now: inside).canonical == "unresolved(splitNames)")
        #expect(thread.follow("People:\n小王\n浜哥", now: inside).canonical == "unresolved(splitNames)")
    }

    /// ⭐⭐ 过期后**只有**这一问自己的答话作数：补丁 / 「算了」/ 新账 / 查账照旧当新话题。
    @Test("⭐⭐ 过期后只有名单那一问自己的答话作数")
    func onlyNamesAnswersOutliveTTL() {
        let thread = held(asking)
        // 先确认这组断言不是空转：5 分钟之内它们各有各的读法。
        #expect(thread.follow("改成 120", now: inside).label == "draftPatch")
        // ⚠️ 问句在场时「算了」回绝的是这一问（§7-103 ④ 同批收口：`.draftNames([])`，卡留着），
        //    ⛔ 不再是撤整张卡的 `.dismiss`；过期后它照旧落 `.fresh`（空名单够不着豁免）。
        #expect(thread.follow("算了", now: inside).canonical == "draftNames(names=0)")
        for line in ["改成 120", "800", "日期改昨天", "算了", "星巴克 32",
                     "这个月花了多少", "把预算改成八百",
                     // ⛔ 「我不知道 / how does this work?」这类话过期后不许被**无限期**再问：
                     //    每再问一次 `heldAt` 还会重置，那等于一条永不过期的挂起。
                     "我不知道", "how does this work?",
                     // ⛔ 带确定性记账先验的新账（`log/<amount>`）⛔ 不许被一张旧 AA 卡吃成人名
                     //    （⚠️ 说过一句「稍等」之后的 5 分钟内例外 —— 续期把 ① 那道闸重新打开，见 ⑤）。
                     "地铁两镑八", "打车二十"] where thread.follow(line, now: late) != .fresh {
            Issue.record("过期后不该作数：\(line) → \(thread.follow(line, now: late).canonical)")
        }
    }

    /// ⛔ 回绝过的那张卡（草稿名单是空数组）屏上既没有问句也没有名单行 ⇒ 照旧 5 分钟到期。
    /// ⚠️ 今天的规则层产不出空名单，这一档是为「稍等 / one sec 读成回绝」那一批留的入口：
    ///   `[]` 是**值**不是 case，`outlivesTTL` 的穷举 switch 挡不住它。
    @Test("⛔ 回绝过的卡照旧 5 分钟到期（屏上没问，状态机就不许在听）")
    func declinedCardExpires() {
        let thread = held(onCard([]))
        #expect(thread.follow("你好", now: late) == .fresh)
        #expect(thread.follow(roster, now: late) == .fresh)
        #expect(thread.follow("小王 小李", now: late) == .fresh)
        // 5 分钟之内照旧收（这一档的本意是「再贴一份就覆盖」）。
        #expect(thread.follow(roster, now: inside).canonical == "draftNames(names=24)")
    }

    /// ⛔ 名单已经在卡上：过期之后一份**不更长**的盖不上去（零散话 / 同样长的再贴一份）。
    @Test("⛔ 名单已在卡上：过期后只认更长的一份")
    func notLongerDoesNotReplacePastTTL() {
        let full = held(onCard(roster.split(separator: " ").map(String.init)))
        #expect(full.follow("谢谢", now: late) == .fresh)
        #expect(full.follow("好的 谢谢", now: late) == .fresh)
        #expect(full.follow(roster, now: late) == .fresh)          // 同样长 ⇒ 盖不上
        #expect(held(onCard(["小王"])).follow("谢谢", now: late) == .fresh)
        #expect(held(onCard(["小王", "小李", "小张"])).follow("小王 小李", now: late) == .fresh)
        // ⚠️ **在案代价**：改正一个名字 / 有人退出（份数不增）过期后一律送路由 ——
        //    要改名单就到 AA 计算器的人名格里改，名字都摆在那一屏。
        #expect(held(onCard(["小王", "小李"])).follow("Tom Jerry", now: late) == .fresh)
        // 更长的一份照样盖得上（先回一句占位话、再去群里复制回来粘整份）。
        #expect(held(onCard(["稍等"])).follow(roster, now: late).canonical == "draftNames(names=24)")
        #expect(held(onCard(["hold", "on"])).follow(roster, now: late).canonical == "draftNames(names=24)")
        // 没过期时「再贴一份就覆盖」逐字照旧。⚠️ 例句用一句**表外**的客气话（「得嘞」）：
        //    「谢谢」已进非答话表（§7-103 ④），名单读到之后它当新话题、不再覆盖。
        #expect(held(onCard(["小王"])).follow("得嘞", now: inside).canonical == "draftNames(names=1)")
        #expect(full.follow(roster, now: inside).canonical == "draftNames(names=24)")
    }

    /// 其余每一种挂起照旧 5 分钟：过期后任何一句都是新话题。
    @Test("其余挂起的 TTL 一个字没变")
    func otherPendingsKeepTheirTTL() {
        let others: [(String, AssistantPending)] = [
            ("slot", budgetSlot),
            ("card.config", budgetCard),
            ("card.receipt", budgetReceipt),
            ("card.opaque", .card(.opaque)),
            ("card.config.narrow", .card(.config(capability: "homeCurrencySet"))),
            ("card.draft", .card(.logDraft(draft(amount: 110)))),
        ]
        // 先确认不是空转。
        #expect(held(budgetSlot).follow("800", now: inside).label == "slotValue")
        #expect(held(budgetCard).follow("改成 900", now: inside).label == "cardValue")
        #expect(held(budgetReceipt).follow("撤销刚才那个", now: inside).label == "undo")
        #expect(held(.card(.logDraft(draft(amount: 110)))).follow("改成 120", now: inside).label == "draftPatch")
        for (name, pending) in others {
            for line in ["800", "改成 120", "改成 900", "不要了", "撤销刚才那个", roster, "小王"]
            where held(pending).follow(line, now: late) != .fresh {
                Issue.record("别的挂起过期后还在收：\(name) / \(line)")
            }
        }
    }

    /// ⭐⭐ 过期⛔ 不新增读法：没过期 == 规则层；过期后 ∈ { 规则层, fresh }。
    @Test("⭐⭐ 过期只会把一句读成 fresh，永不多出一种读法")
    func expiryNeverAddsAReading() {
        var pendings = AssistantThreadMatrixTests.states.map(\.pending)
        pendings.append(asking)
        pendings.append(onCard(["稍等"]))
        pendings.append(onCard(["小王", "小李"]))
        pendings.append(onCard([]))
        let lines = ["800", "改成 120", "算了", "撤销刚才那个", "不要了", roster, "小王",
                     "Tom Jerry", "我不知道", "People:\n小王\n浜哥", "星巴克 32",
                     "这个月花了多少", "你好", "稍等", "hold on"]
        for pending in pendings {
            for line in lines {
                let rule = follow(pending, line)
                let thread = held(pending)
                if thread.follow(line, now: inside) != rule {
                    Issue.record("没过期时与规则层不同：\(pending.label) / \(line)")
                }
                let after = thread.follow(line, now: late)
                if after != rule, after != .fresh {
                    Issue.record("过期后多出一种读法：\(pending.label) / \(line) → \(after.canonical)")
                }
            }
        }
    }

    /// `outlivesTTL` 逐格（纯函数）。⚠️ 判据吃三样东西：这一句读成了什么、挂起是哪一档、
    /// 以及**整段话本身**（名单形状那道判据要看它）。
    @Test("outlivesTTL 逐格：问句档要么 ≥2 个名字要么像名单；名单已在卡上只认更长；别的挂起一格不放")
    func outlivesTTLCells() {
        var asked = draft(amount: 110)
        asked.shared = true
        let askPending = AssistantPending.draftSlot(field: .splitNames, draft: asked)

        // ① 问句在屏上。
        #expect(AssistantThread.outlivesTTL(.draftNames(["小王", "小李"]),
                                            pending: askPending, utterance: "小王 小李"))
        #expect(AssistantThread.outlivesTTL(.draftNames(["小王"]),
                                            pending: askPending, utterance: "小王") == false)
        // 「小王、」切出来只有一截 ⇒ 名单形状不成立 ⇒ 一个名字照旧过期。
        #expect(AssistantThread.outlivesTTL(.draftNames(["小王"]),
                                            pending: askPending, utterance: "小王、") == false)
        // 两个名字就不必看形状（「≥ 2 个名字」那一半单独成立）。
        #expect(AssistantThread.outlivesTTL(.draftNames(["Tom", "Jerry"]),
                                            pending: askPending, utterance: "Tom Jerry"))
        #expect(AssistantThread.outlivesTTL(.unresolved(field: "splitNames"),
                                            pending: askPending, utterance: "People:\n小王"))
        #expect(AssistantThread.outlivesTTL(.unresolved(field: "splitNames"),
                                            pending: askPending, utterance: "我不知道") == false)

        // ⑤ 等一下族：问句在屏上时过期照认；名单已在卡上 / 回绝过时照旧到期。
        //    前三格单独就能杀掉两个方向的变异（第一格杀 `return false`，后两格杀 `return true`），
        //    第四格钉外层的 `guard case .draftSlot`。
        #expect(AssistantThread.outlivesTTL(.draftNamesLater, pending: askPending, utterance: "稍等"))
        #expect(AssistantThread.outlivesTTL(.draftNamesLater, pending: onCard([]), utterance: "稍等") == false)
        #expect(AssistantThread.outlivesTTL(.draftNamesLater,
                                            pending: onCard(["小王", "小李"]), utterance: "稍等") == false)
        #expect(AssistantThread.outlivesTTL(.draftNamesLater,
                                            pending: budgetSlot, utterance: "稍等") == false)

        // ② 回绝过（空名单）一格不放。
        #expect(AssistantThread.outlivesTTL(.draftNames(["小王", "小李"]),
                                            pending: onCard([]), utterance: "小王 小李") == false)
        #expect(AssistantThread.outlivesTTL(.unresolved(field: "splitNames"),
                                            pending: onCard([]), utterance: "People:\n小王") == false)

        // ③ 名单已在卡上：只认更长。
        #expect(AssistantThread.outlivesTTL(.draftNames(["小王", "小李"]),
                                            pending: onCard(["稍等"]), utterance: "小王 小李"))
        #expect(AssistantThread.outlivesTTL(.draftNames(["谢谢"]),
                                            pending: onCard(["稍等"]), utterance: "谢谢") == false)
        #expect(AssistantThread.outlivesTTL(.draftNames(["a", "b", "c"]),
                                            pending: onCard(["x", "y", "z"]), utterance: "a b c") == false)
        #expect(AssistantThread.outlivesTTL(.draftNames(["a", "b", "c", "d"]),
                                            pending: onCard(["x", "y", "z"]), utterance: "a b c d"))
        // 名单已在卡上时⛔ 不再放行「读不出」（那一问已经答过了）。
        #expect(AssistantThread.outlivesTTL(.unresolved(field: "splitNames"),
                                            pending: onCard(["小王"]), utterance: "People:\n小王") == false)

        // ④ 其余读法、其余挂起一格不放（缺槽追问的「再问一次」照旧 5 分钟）。
        let patch = AssistantDraftPatch(amountToken: "120")
        let otherReads: [AssistantFollowUp] = [
            .fresh,
            .dismiss,
            .undo(key: "budgetSet"),
            .draftPatch(patch),
            .slotValue(field: "budgetAmount", value: "800"),
            .slotNarrow(field: "merchant"),
            .cardValue(capability: "budgetSet", field: "budgetAmount", value: "800"),
            .cardNarrow(capability: "budgetSet", field: "budgetAmount"),
        ]
        for read in otherReads
        where AssistantThread.outlivesTTL(read, pending: askPending, utterance: roster) {
            Issue.record("问句档放行了别的读法：\(read.canonical)")
        }
        #expect(AssistantThread.outlivesTTL(.draftNames(["小王", "小李"]),
                                            pending: .card(.logDraft(asked)), utterance: "小王 小李") == false)
        #expect(AssistantThread.outlivesTTL(.unresolved(field: "budgetAmount"),
                                            pending: budgetSlot, utterance: "People:\n小王") == false)
        #expect(AssistantThread.outlivesTTL(.slotValue(field: "budgetAmount", value: "800"),
                                            pending: budgetSlot, utterance: "800") == false)
        #expect(AssistantThread.outlivesTTL(.undo(key: "budgetSet"),
                                            pending: budgetReceipt, utterance: "撤销刚才那个") == false)
    }
}

// MARK: - ⑩ 「说了 AA、又补一句借出」那张自相矛盾的草稿（2026-09-21）

/// ⭐⭐ **AA 赢**：草稿已经说了 AA（`shared`）时，把档位打成借贷的那一格**不生效** ——
/// 档位保持补丁前的值，`shared` 与 `splitNames` 原样留着（判据 `LedgerSentenceDraft.kindAllowsShare`，
/// 落点在 `AssistantDraftPatch.applied(to:)`）。
///
/// ⚠️ 修前这里造得出「借贷档 + 共享 + 名单」：`needsSplitNames` ① 那句
/// 「借出借入那一档结构上不进来」因此**修前是假的**（PROJECT.md §7-103 ⑥）。
/// ⛔ **别改成「借出赢」**（摘掉 `shared` / `splitNames`）：那是对用户亲手贴进来的
/// 那份名单做一次**不可逆删除**，还会把整笔 £110 记成借给商户格那家场馆的欠账。
/// ⚠️ 代价如实记：一张说了 AA 的草稿⛔ 没法靠一句「借出」改成借贷档（取消后把原句重说一遍）；
/// 2026-10-02：「不是借出」由同小句否定闸跳过，不再构成借贷档位补丁。
@Suite("多轮状态机 · 档位补丁撞上 AA")
struct AssistantThreadLoanPatchTests {

    /// 说了 AA、金额读出来了、**还没给名单**（问句正挂着）。
    private static func askingDraft() -> LedgerSentenceDraft {
        var d = draft(amount: 110, merchant: "羽毛球场地费")
        d.shared = true
        return d
    }

    /// 说了 AA、名单**已经贴进来了**。
    private static func answeredDraft() -> LedgerSentenceDraft {
        var d = askingDraft()
        d.splitNames = ["小王", "小李", "小张", "我"]
        return d
    }

    /// 明确把档位打成借贷的那几句；否定式由另一条读者验证。
    private static let loanSayings = ["借出", "欠我", "owes me", "lent", "改成借出"]

    @Test("⭐⭐ 说了 AA 之后补一句「借出」⇒ 档位那一格不生效，名单与共享标原样留着")
    func loanPatchLosesToTheRoster() {
        for before in [Self.askingDraft(), Self.answeredDraft()] {
            let pending = AssistantPending.draftSlot(field: .splitNames, draft: before)
            for saying in Self.loanSayings {
                let f = follow(pending, saying)
                guard case .draftPatch(let patch) = f else {
                    Issue.record("「\(saying)」该被草稿补丁接住，实得 \(f.label)")
                    continue
                }
                // 补丁本身照旧说「借贷」——「不生效」那一步在 `applied(to:)` 里判**产物**。
                #expect(patch.kind == .loan)
                let after = patch.applied(to: before)
                if after.kind != before.kind {
                    Issue.record("「\(saying)」把档位改成了 \(String(describing: after.kind))")
                }
                if !after.shared { Issue.record("「\(saying)」抹掉了共享标") }
                if after.splitNames != before.splitNames {
                    Issue.record("「\(saying)」动了名单：\(String(describing: after.splitNames))")
                }
                if after.needsSplitNames != before.needsSplitNames {
                    Issue.record("「\(saying)」改了「还要不要问名单」这件事")
                }
                // 钱与店名一格都不许动。
                #expect(after.amount == 110)
                #expect(after.merchant == "羽毛球场地费")
            }
        }
    }

    @Test("别的档位照旧改得动，名单照留（⛔ 别把这条纪律推广出去）")
    func otherKindsStillApplyAndKeepTheRoster() {
        let before = Self.answeredDraft()
        let pending = AssistantPending.draftSlot(field: .splitNames, draft: before)
        for (saying, expected) in [("是报销", LedgerQueryKind.reimbursable),
                                   ("这是充值", .topUp),
                                   ("存入", .savingsDeposit)] {
            guard case .draftPatch(let patch) = follow(pending, saying) else {
                Issue.record("「\(saying)」没被草稿补丁接住")
                continue
            }
            let after = patch.applied(to: before)
            if after.kind != expected {
                Issue.record("「\(saying)」的档位落成了 \(String(describing: after.kind))")
            }
            if !after.shared || after.splitNames != before.splitNames {
                Issue.record("「\(saying)」不该动共享标与名单")
            }
        }
    }

    @Test("不碰档位的补丁（改金额 / 改日期）⇒ 共享标与名单一格不动")
    func nonKindPatchesKeepTheRoster() {
        let before = Self.answeredDraft()
        let pending = AssistantPending.draftSlot(field: .splitNames, draft: before)
        guard case .draftPatch(let amountPatch) = follow(pending, "改成 120") else {
            Issue.record("「改成 120」没被草稿补丁接住")
            return
        }
        let amended = amountPatch.applied(to: before)
        #expect(amended.amount == 120)
        #expect(amended.shared)
        #expect(amended.splitNames == before.splitNames)
        guard case .draftPatch(let dayPatch) = follow(pending, "日期改昨天") else {
            Issue.record("「日期改昨天」没被草稿补丁接住")
            return
        }
        let redated = dayPatch.applied(to: before)
        #expect(redated.daySaid, "日期那一格要真的落下去")
        #expect(redated.shared)
        #expect(redated.splitNames == before.splitNames)
    }

    @Test("没说 AA 的草稿补一句「借出」⇒ 照旧落成借贷档")
    func loanPatchOnAPlainDraftStillApplies() {
        let before = draft(amount: 110, merchant: "羽毛球场地费")
        guard case .draftPatch(let patch) = follow(.card(.logDraft(before)), "借出") else {
            Issue.record("「借出」没被草稿补丁接住")
            return
        }
        let after = patch.applied(to: before)
        #expect(after.kind == .loan)
        #expect(after.shared == false)
        #expect(after.splitNames == nil)
    }

    /// ⭐ 判据只有一份：`resolve` 与多轮补丁读的是同一个 `kindAllowsShare`。
    @Test("⭐ 一句话合成与多轮补丁共用同一条判据")
    func resolveAndPatchShareOneJudgment() {
        #expect(LedgerSentenceDraft.kindAllowsShare(.loan) == false)
        #expect(LedgerSentenceDraft.kindAllowsShare(nil))
        #expect(LedgerSentenceDraft.kindAllowsShare(.reimbursable))
        #expect(LedgerSentenceDraft.kindAllowsShare(.topUp))
        #expect(LedgerSentenceDraft.kindAllowsShare(.savingsDeposit))
        // 一句话说「借给小王 200 AA」：落借贷档、⛔ 不打共享标（2026-09-07 起的老行为）。
        let sentence = LedgerSentenceRules.resolve(utterance: "借给小王 200 AA",
                                                   raw: [:],
                                                   categories: testCategories,
                                                   homeCurrency: "GBP")
        #expect(sentence.kind == .loan)
        #expect(sentence.shared == false)
    }
}


// MARK: - ⑪ 整个名字本身就是表词（2026-09-22 修复批，PROJECT.md §7-103 ②）

/// 名单这一档的两道闸原来**不分证据强弱**：一整段名字本身等于或含着一个表词就当场 `.fresh`，
/// 整份名单被送去路由、挂起被清。修复批两条收法叠在一起（判据与在案边界的碑写在
/// `AssistantThreadRules.splitNameLikeMarkers` 上面那段）：
///  ⓐ `grace` / `tally` 这两个词整个本身就是常见人名 ⇒ 逐段判时不算命中；
///  ⓑ 其余弱命中（不带空白、≥ 3 个字母的拉丁单词或单个汉字，草稿格子名除外）**只在排版像名单时**让路。
/// ⚠️ 两个方向都要钉：名单读得回来（①②），命令照旧交路由（③）；在案残余也钉住（④），
///    免得哪天被「顺手放宽」掉而没人发现。
/// ⛔ `topics` / `domainLexicon` 一个字没改 —— 改词表评测台 golden 要重录。
@Suite("多轮状态机 · 等名单那一档 · 整名撞词")
struct AssistantThreadSplitNameCollisionTests {

    private let asking = AssistantPending.draftSlot(field: .splitNames, draft: draft(amount: 110))
    private let roster = "小王 浜哥 宇馳 鑫楠 振業 Tony 小彭 明洲 昕恩 Hugo Karine Alena "
        + "Yuhan Roddy Davina 威力 雲昊 Shubhankar 博文 冉寶 Ocean 譚添 BBB 星豪"

    /// ⓐ：`Grace` 是英语世界的常见女名、本仓的 App 锁「宽限」标记；`Tally` 是中文圈常见的
    /// 英文昵称、本仓「次数统计」的旧英文名。任何写法（单说 / 混排 / 全小写 / 中英混写 / 排版）都读成名单。
    @Test("⭐⭐ ⓐ 整个词本身就是常见名：grace / tally 的任何写法都读成名单")
    func tableWordNamesStayNames() {
        let groups: [(Int, [String])] = [
            (1, ["Grace", "Tally"]),
            (2, ["Tom Grace", "Grace Tally", "Gracey Tom", "Tally-Ann Ben",
                 "小Grace 浜哥", "Grace姐 小王"]),
            (3, ["Tom Grace Ben", "Grace Tom Ben", "tom grace ben", "小王 Grace 浜哥",
                 "Tom, Grace, Ben", "Tom\nGrace\nBen", "1. Tom 2. Grace 3. Ben", "Tom Tally Ben"]),
        ]
        for (count, sentences) in groups {
            for sentence in sentences {
                let f = follow(asking, sentence)
                if f.canonical != "draftNames(names=\(count))" {
                    Issue.record("「\(sentence)」该读成 \(count) 个人的名单，实得 \(f.canonical)")
                }
            }
        }
        // 已经答过一份名单时，带豁免词的第二份照旧覆盖上去（⛔ 不许被送去路由）。
        var answered = draft(amount: 110)
        answered.splitNames = ["小王", "浜哥"]
        let stillAsking = AssistantPending.draftSlot(field: .splitNames, draft: answered)
        #expect(follow(stillAsking, "Tom Grace Ben").canonical == "draftNames(names=3)")
    }

    /// ⓑ：群里整段粘进来的名单 —— 分行 / 逗号 / 顿号 / 接龙四种排版。
    /// 撞的是 `Gaston` ⊃ 西语 gasto、`Payet` ⊃ 法语 paye、`阿蚊` / `蚊仔` ⊃「蚊」、姓 `Ledger`。
    @Test("⭐⭐ ⓑ 排版像名单时，撞了表词的名字也留在卡上")
    func listShapedCollisionsStayNames() {
        let sentences = ["Tom\nGaston\nBen", "Tom, Payet, Ben", "阿蚊、小王、小李",
                         "1. Tom 2. Ledger 3. Ben", "1. 小王\n2. 蚊仔\n3. Hugo"]
        for sentence in sentences {
            let f = follow(asking, sentence)
            if f.canonical != "draftNames(names=3)" {
                Issue.record("「\(sentence)」该读成 3 个人的名单，实得 \(f.canonical)")
            }
        }
        // 主场景：24 人一行一个粘进来，末尾多一个撞词的名字。
        let stacked = roster.split(separator: " ").joined(separator: "\n") + "\nGaston"
        #expect(follow(asking, stacked).canonical == "draftNames(names=25)")
    }

    /// 反方向的护栏：放宽之后，该交路由的一句都不能被吃成名字。
    /// ⚠️ 这一条改动前后都必须绿 —— 它是回归护栏，⛔ 不是修复的读者。
    @Test("⭐⭐ 放宽之后命令照旧交路由（回归护栏）")
    func collisionFixKeepsCommandsRouting() {
        let routed = [
            // 任务单点名的那几句
            "打开 App 锁", "turn on app lock", "导出", "诊断", "这个月花了多少",
            "把预算改成八百", "星巴克 32",
            // 单词命令与 Title Case（输入框会把句首自动大写 ⇒ ⛔ 大小写当不了判据）
            "show recap", "open budget", "export csv", "Show Recap", "Open Budget",
            "Budget", "Export", "recap", "budget", "no, show recap", "ok, open budget",
            // 排版像名单，但每一截都是表词，或者带强命中（多词条目 / `aa` / 草稿格子名）
            "Export, CSV", "导出、备份", "小王、预算", "小王\n这个月花了多少",
            "Tom, AA", "Tom, category", "Tom\n口袋\nBen",
            // 多词条目照旧按词边界认（`tally card` 归一化后不等于 `tally`）
            "tally card", "把宽限改成 5 分钟", "set grace to 5 minutes",
            // 单段：切得出一段名单，但那一段整个是表词
            "Gaston",
            // 语料里的德语序数：命中两次接龙正则，但序号不是 1…n
            "mein Abrechnungszeitraum beginnt am 25.",
        ]
        for sentence in routed {
            let f = follow(asking, sentence)
            if f.label != "fresh" {
                Issue.record("「\(sentence)」该交路由，实得 \(f.canonical)")
            }
        }
        // 草稿补丁照旧先接住（它排在两道闸前面）。
        #expect(follow(asking, "改成 900").label == "draftPatch")
        #expect(follow(asking, "分类换咖啡").label == "draftPatch")
        #expect(follow(asking, "店名改成 Tesco").label == "draftPatch")
    }

    /// 在案残余（PROJECT.md §7-103 ②）：它们与真命令在代码侧逐字同形，不猜就分不开。
    /// ⚠️ 这一条钉的是**边界**，⛔ 不是「应该这样」——哪天有了可靠信号，改判要连它一起改。
    @Test("⭐ 在案残余：这四类名单照旧交路由")
    func residualCollisionShapesStillRoute() {
        // ① 单行、只用空格隔开、撞的不是豁免词（与 `open budget` 逐字同形）
        // ② 中文多字昵称（与「打开口袋」同形，多字汉字条目恒为强命中）
        // ③ 两人都撞词的逗号句（与 `Export, CSV` 同形）
        // ④ 带句读被切段器整份拒掉的写法
        let residual = ["Gaston Tom", "阿蚊 小王", "Tom Ledger Ben",
                        "口袋 小王", "口袋、小王", "Gaston, Payet", "Tom, Grace, Ben."]
        for sentence in residual {
            let f = follow(asking, sentence)
            if f.label != "fresh" {
                Issue.record("在案残余「\(sentence)」的落点变了：\(f.canonical)")
            }
        }
    }

    /// 作用域：新判据只在**等名单那一档**生效，别的挂起一个字节不动。
    @Test("⭐ 新判据只在等名单那一档生效")
    func collisionFixIsScopedToNamesSlot() {
        // 预算数值格：`Grace` / `Tally` 走的是整串话题闸 —— 闸要是没了，它们会落 unresolved。
        #expect(follow(budgetSlot, "Grace").label == "fresh")
        #expect(follow(budgetSlot, "Tally").label == "fresh")
        #expect(follow(budgetSlot, "Tom\nGaston").label == "fresh")
        // 普通草稿卡：没被问过名单，一份名单照旧是新话题。
        #expect(follow(.card(.logDraft(draft(amount: 110))), "Tom Grace Ben").label == "fresh")
    }

    /// 纯函数逐条钉死（判据抽出来就是为了能在这里钉）。
    @Test("⭐ 强 / 弱与排版判据逐条钉死")
    func collisionFixPureFunctions() {
        // 弱 = 一个人名可能长成这样。
        for entry in ["gasto", "rückblick", "app-sperre", "蚊", "spend"] {
            if !AssistantThreadRules.isNamesSlotWeakEntry(entry) {
                Issue.record("「\(entry)」该判成弱证据")
            }
        }
        // 强 = 多词条目 / 多字汉字词 / 两个字母以内 / 没有字母 / 草稿格子名。
        for entry in ["aa", "花了", "口袋", "app锁", "app lock", "≈", "category", "merchant"] {
            if AssistantThreadRules.isNamesSlotWeakEntry(entry) {
                Issue.record("「\(entry)」该判成强证据")
            }
        }
        // 排版：分行 / 接龙 / 每截一个词的逗号顿号串。
        for sentence in ["Paul\nTony", "tom, gaston, ben", "阿蚊、小王", "1. tom 2. gaston", "Tom, Gaston"] {
            if !AssistantThreadRules.isListShaped(sentence) {
                Issue.record("「\(sentence)」该判成名单的排版")
            }
        }
        for sentence in ["Tom Gaston Ben", "no, show recap", "Gaston,",
                         "mein Abrechnungszeitraum beginnt am 25."] {
            if AssistantThreadRules.isListShaped(sentence) {
                Issue.record("「\(sentence)」⛔ 不是名单的排版")
            }
        }
        // 接龙序号要正好是 1…n（德语日期句 `vom 1. bis 25.` 也命中两次，但它不是接龙）。
        #expect(AssistantThreadRules.hasCountedListMarkers("1. 小王 2. 小李"))
        #expect(AssistantThreadRules.hasCountedListMarkers("vom 1. bis 25.") == false)
        #expect(AssistantThreadRules.hasCountedListMarkers("am 25.") == false)
        #expect(AssistantThreadRules.hasCountedListMarkers("1. tom 3. ben") == false)
        // 至少一段干净（豁免词不算撞）。
        #expect(AssistantThreadRules.namesHaveCleanSegment(["Tom", "Gaston"]))
        #expect(AssistantThreadRules.namesHaveCleanSegment(["Grace", "Gaston"]))
        #expect(AssistantThreadRules.namesHaveCleanSegment(["Export", "CSV"]) == false)
        #expect(AssistantThreadRules.namesHaveCleanSegment(["Gaston", "Payet"]) == false)
    }

    /// 漂移读者：豁免表里每个词都必须**真的**在词表里 —— 词表哪天删了这个词，
    /// 这里就成了一条谁也用不上的空豁免，而碑上还写着它是豁免。
    @Test("⭐ 豁免词必须真的是表词（词表漂移读者）")
    func nameLikeMarkersAreRealTableWords() {
        #expect(!AssistantThreadRules.splitNameLikeMarkers.isEmpty)
        for marker in AssistantThreadRules.splitNameLikeMarkers {
            if AssistantRouterRules.normalize(marker) != marker {
                Issue.record("豁免词「\(marker)」不是归一化形态，逐段判那一步永远比不上")
            }
            let inTopics = AssistantThreadRules.topics.contains { entry in
                entry.markers.contains { AssistantRouterRules.normalize($0) == marker }
            }
            let inDomain = AssistantRouterRules.domainLexicon.contains {
                AssistantRouterRules.normalize($0) == marker
            }
            if !inTopics && !inDomain {
                Issue.record("豁免词「\(marker)」已经不在任何一张表里了，这条豁免是空的")
            }
        }
        // 去掉豁免词的那一份域内表**只**少了真在表里的那几个（今天是 `tally` 一条）。
        let removed = AssistantRouterRules.domainLexicon.count
            - AssistantThreadRules.domainLexiconWithinNames.count
        #expect(removed >= 1)
    }

    /// 预归一化静态表的漂移读者（§7-104 性能那一批）：每张都必须与它的原表**一一对应** ——
    /// 顺序、条数、逐条的值。右侧**照判据原文现算**（⛔ 不调被测的建表代码），
    /// 哪天有人往静态表里加了一道新判断、或者换了来源表，这里当场红。
    @Test("⭐ 预归一化静态表与原表逐条一致（漂移读者）")
    func prenormalizedTablesMirrorTheirSources() {
        func spelledOut(_ entry: String) -> AssistantRouterRules.DomainNeedle {
            let needle = AssistantRouterRules.normalize(entry)
            return AssistantRouterRules.DomainNeedle(
                needle: needle,
                wordMode: !needle.isEmpty && AssistantRouterRules.isLatinSingleWord(entry)
                    && !AssistantRouterRules.domainL10nKeys.contains(needle),
                needsTail: needle.filter(\.isLetter).count <= AssistantRouterRules.latinShortWordMax)
        }
        // ① 全表那一份（`hasDomainWord` 读它）。
        let all = AssistantRouterRules.domainLexicon
        #expect(AssistantRouterRules.domainLexiconNeedles.count == all.count)
        for (entry, pre) in zip(all, AssistantRouterRules.domainLexiconNeedles) where pre != spelledOut(entry) {
            Issue.record("域内词「\(entry)」的预归一化漂了：\(pre)")
        }
        // ② 名单那一份：顺序、条数与 `domainLexiconWithinNames` 一一对应，强弱逐条照现算。
        let within = AssistantThreadRules.domainLexiconWithinNames
        let needles = AssistantThreadRules.domainNeedlesWithinNames
        #expect(needles.count == within.count)
        for (entry, pre) in zip(within, needles)
        where pre.needle != spelledOut(entry) || pre.weak != AssistantThreadRules.isNamesSlotWeakEntry(entry) {
            Issue.record("名单档域内词「\(entry)」的预归一化漂了")
        }
        // ③ 多词条目：取的是全表里自带空白的那几条。
        #expect(AssistantThreadRules.multiWordDomainSpaced
                == all.filter { $0.contains(where: \.isWhitespace) }
                    .map { " " + LedgerSentenceRules.spacedNormalize($0) + " " })
        // ④ 话题词：话题与标记逐个对齐。
        let topics = AssistantThreadRules.topics
        #expect(AssistantThreadRules.topicNeedles.count == topics.count)
        for (entry, pre) in zip(topics, AssistantThreadRules.topicNeedles) {
            if pre.topic != entry.topic || pre.markers.map(\.marker) != entry.markers {
                Issue.record("话题「\(entry.topic)」的标记表漂了")
                continue
            }
            for m in pre.markers {
                let spaced = m.marker.contains(where: \.isWhitespace)
                    ? " " + LedgerSentenceRules.spacedNormalize(m.marker) + " " : nil
                if m.needle != AssistantRouterRules.normalize(m.marker) || m.spaced != spaced
                    || m.weak != AssistantThreadRules.isNamesSlotWeakEntry(m.marker) {
                    Issue.record("话题标记「\(m.marker)」的预归一化漂了")
                }
            }
        }
        #expect(!AssistantThreadRules.domainNeedlesWithinNames.isEmpty)
    }

    /// 100 个通用常见名（六语 + 中文圈的英文昵称与中英混写）逐个单独过两道闸。
    /// ⚠️ 这一条只认它自己列出来的这 100 个 —— 往词表里加一个不在这张单子上的人名，它不会红。
    /// ⛔ 在案残余那几个名字（Gaston / 阿蚊 / 口袋 …）刻意不放进来：它们今天就该撞，钉在上一条。
    @Test("⭐ 常见名逐个过两道闸（漂移读者）")
    func commonNamesPassBothGates() {
        let names = [
            // en
            "Tom", "Ben", "Oliver", "George", "Harry", "Jack", "Charlie", "Noah", "Leo", "Arthur",
            "Oscar", "Henry", "Theo", "Freddie", "Archie", "Jacob", "Alfie", "Thomas", "Isaac",
            "William", "Olivia", "Amelia", "Isla", "Ava", "Ivy", "Freya", "Lily", "Florence",
            "Mia", "Willow", "Rosie",
            // fr
            "Gabriel", "Raphael", "Louis", "Adam", "Lina", "Jade", "Louise", "Ambre", "Agathe", "Juliette",
            // de
            "Matthias", "Lukas", "Jonas", "Finn", "Emil", "Paul", "Elias", "Felix", "Mats", "Moritz",
            // es
            "Mateo", "Hugo", "Martin", "Pablo", "Alvaro", "Diego", "Javier", "Sergio", "Marco", "Nicolas",
            // pt
            "Miguel", "Joao", "Pedro", "Tiago", "Rafael", "Gustavo", "Matheus", "Felipe", "Ricardo", "Bernardo",
            // zh
            "小王", "小李", "小张", "小陈", "浜哥", "阿明", "阿强", "阿伟", "大刘", "老周",
            // 中文圈的英文昵称与中英混写（ⓐ 收掉的那一族在这里）
            "Grace", "Tally", "Gracey", "Gracelyn", "Graceanne", "Tally-Ann", "小Grace", "Grace姐",
            "小Tally", "Tally仔", "Vivian", "Cindy", "Kelly", "Fiona", "Jason", "Kevin", "Eric", "Vincent",
            "Rachel",
        ]
        #expect(names.count == 100)
        for name in names {
            let topicHit = AssistantThreadRules.namesForeignTopic(name, own: [], names: [name])
            let domainHit = AssistantThreadRules.hasDomainWordWithinNames([name], utterance: name)
            if topicHit || domainHit {
                Issue.record("常见名「\(name)」撞了表：话题闸 \(topicHit) / 域内词闸 \(domainHit)")
            }
        }
    }
}


// MARK: - ⑫ 「这笔分给谁？」面前那一句不是名单（2026-09-21，§7-103 ④）

/// 名单下限是 1 个名字（「我 + 小王」两人 AA 是合法答话）⇒ 一句不带标点的短应答在**形状**上
/// 与一个名字分不开。改动前实测（基线 `ed593c7`，生产源码编进 macOS 探针）：好的 / 谢谢 /
/// 不用 / ok / thanks / no / oui / merci / ja / danke / vale / gracias / sim / obrigado 一律
/// `draftNames(names=1)`；`hold on` 是 2、`let me check` 是 3；而名单读到之后挂起**仍留在
/// 这一档**（为了「再贴一份就覆盖」），于是一句「谢谢」能把 24 人的名单整份盖成一个人。
///
/// 今天两张**整句表**在多轮层把它们截下（⛔ 不进切段器，碑在 `LedgerSentenceRules.splitNames`）：
/// · `splitNamesNonAnswers`（应答 / 谢谢 / 不用·没人·不知道 / 办完了）⇒ `.draftNames([])`
///   —— 撤问句、卡留着、**零写入**，挂起仍在等名单那一档；
/// · `splitNamesWaitReplies`（稍等 / hold on / 还没）⇒ `.draftNamesLater` —— 问句**留在屏上**。
///
/// ⚠️ 在案代价（⛔ 不修，写进 §7-103 ④）：几条应答同时是真实教名 / 昵称 —— 本机逐条过闸实测到
///   fr `Parfait`、es `Vale` / `Claro` / `Perfecto`、pt `Sim`、`No`，另有 es `si` 撞英文昵称 Si
///   （⛔ 人工过表得来、不是穷举）—— 单独贴这一个名字进不了名单，要到 AA 计算器里手填。反向的漏网（表外的
///   一句客气话）照旧读成一人名单：卡上印出那个词本身、再贴一份就覆盖。两个方向都**零写入**。
@Suite("多轮状态机 · 等名单那一档不是名单的那一句")
struct AssistantThreadNonNameReplyTests {

    private let asking = AssistantPending.draftSlot(field: .splitNames, draft: draft(amount: 110))

    /// 问过、用户回绝了（`[]`）—— 挂起仍在这一档。
    private var declined: AssistantPending {
        var d = draft(amount: 110)
        d.splitNames = []
        return .draftSlot(field: .splitNames, draft: d)
    }

    /// 两人名单已经在卡上（还没到结构夹那道门槛）。
    private var answeredTwo: AssistantPending {
        var d = draft(amount: 110)
        d.splitNames = ["小王", "浜哥"]
        return .draftSlot(field: .splitNames, draft: d)
    }

    /// 三人名单已经在卡上（结构夹的门槛就是 3）。
    private var answeredThree: AssistantPending {
        var d = draft(amount: 110)
        d.splitNames = ["小王", "浜哥", "小李"]
        return .draftSlot(field: .splitNames, draft: d)
    }

    // MARK: 表本身

    /// 四张整句表**两两不许有交集**：同一句话只许有一个落点。
    /// ⚠️ 比的是归一后的键（`matchesPhrase` 拿的就是这个），⛔ 不是原始拼写。
    @Test("⭐ 四张整句表两两无交集，表内也不许自我重复")
    func tablesHaveNoDuplicates() {
        func keys(_ table: [String]) -> Set<String> {
            Set(table.map(AssistantRouterRules.normalize))
        }
        let tables: [(name: String, keys: Set<String>)] = [
            ("splitNamesNonAnswers", keys(AssistantThreadRules.splitNamesNonAnswers)),
            ("splitNamesWaitReplies", keys(AssistantThreadRules.splitNamesWaitReplies)),
            ("dismissPhrases", keys(AssistantThreadRules.dismissPhrases)),
            ("undoPhrases", keys(AssistantThreadRules.undoPhrases)),
        ]
        for i in tables.indices {
            for j in tables.indices where j > i {
                let shared = tables[i].keys.intersection(tables[j].keys)
                if !shared.isEmpty {
                    Issue.record("\(tables[i].name) 与 \(tables[j].name) 撞了：\(shared.sorted())")
                }
            }
        }
        // 表内自查重（六语合并之后最容易长出来的东西）。
        let own: [(String, [String])] = [
            ("splitNamesNonAnswers", AssistantThreadRules.splitNamesNonAnswers),
            ("splitNamesWaitReplies", AssistantThreadRules.splitNamesWaitReplies),
        ]
        for (name, table) in own {
            let normalized = Set(table.map(AssistantRouterRules.normalize))
            if normalized.count != table.count {
                Issue.record("\(name)：\(table.count) 条归一后只剩 \(normalized.count) 条")
            }
        }
    }

    /// ⭐ **逐条过闸**：非答话表里的每一条，单独说出来都要落 `.draftNames([])`。
    /// ⛔ 漏一条 = 那一条在屏上仍然是一个叫「谢谢」的人。
    @Test("⭐ 非答话表逐条：问句在场时全部落 draftNames(names=0)")
    func everyTableEntryIsANonAnswer() {
        for word in AssistantThreadRules.splitNamesNonAnswers {
            let got = follow(asking, word).canonical
            if got != "draftNames(names=0)" {
                Issue.record("非答话「\(word)」落了 \(got)，不是 draftNames(names=0)")
            }
        }
    }

    /// ⭐ **等一下族逐条**：问句在场时全部落 `.draftNamesLater`（问句留在屏上）。
    /// ⚠️ 它同时是「⛔ 不撞话题词 / 域内词」的读者 —— 撞上就会落 `fresh` 而不是这一档。
    @Test("⭐ 等一下族逐条：问句在场时全部落 draftNamesLater")
    func everyWaitEntryKeepsTheQuestion() {
        for word in AssistantThreadRules.splitNamesWaitReplies {
            let got = follow(asking, word).canonical
            if got != "draftNamesLater" {
                Issue.record("等一下族「\(word)」落了 \(got)，不是 draftNamesLater")
            }
        }
    }

    // MARK: 落点

    /// 六语门面句：一句应答 ⇒ 问句撤下、卡留着、**零写入**（草稿那一格记 `[]`）。
    @Test("⭐ 六语应答 ⇒ 撤问句（draftNames(names=0)），⛔ 不是一人名单")
    func nonAnswersRetireTheQuestion() {
        let samples = ["好的", "嗯", "收到", "谢谢", "不用", "没人", "记好了",
                       "ok", "thanks", "no need", "just me", "already logged",
                       "d'accord", "merci", "pas besoin",
                       "alles klar", "danke", "niemand",
                       "vale", "gracias", "no hace falta",
                       "beleza", "obrigado", "ninguém"]
        for s in samples {
            let f = follow(asking, s)
            if f.canonical != "draftNames(names=0)" {
                Issue.record("「\(s)」落了 \(f.canonical)，期望 draftNames(names=0)")
                continue
            }
            guard case .draftNames(let names) = f else { continue }
            #expect(names.isEmpty)
        }
    }

    /// 六语门面句：一句「稍等」⇒ 问句**留在屏上**（同一张卡重摆到这句回话下面）。
    @Test("⭐ 六语等一下族 ⇒ draftNamesLater（问句留着）")
    func waitRepliesKeepTheQuestionOnScreen() {
        let samples = ["稍等", "等一下", "马上", "还没",
                       "wait", "hold on", "one sec", "let me check", "not yet",
                       "attends", "un moment", "je vérifie",
                       "warte", "moment", "noch nicht",
                       "espera", "un momento", "déjame ver",
                       "espera aí", "um momento", "ainda não"]
        for s in samples {
            let got = follow(asking, s).canonical
            if got != "draftNamesLater" {
                Issue.record("「\(s)」落了 \(got)，期望 draftNamesLater")
            }
        }
        // `.draftNamesLater` 不带值 ⇒ canonical 就是 label（进日志那两个串都查一遍）。
        let f = follow(asking, "稍等")
        #expect(f.label == "draftNamesLater")
        #expect(f.detail.isEmpty)
        #expect(f.canonical == "draftNamesLater")
    }

    /// ⭐ 名单已经在卡上、或已经回绝过时，「稍等」**照旧**给 `.draftNamesLater`：
    /// 「稍等，我再补两个人」时撤掉问句同样是失约。
    @Test("⭐ 名单已读到 / 回绝过：「稍等」仍然留着那一问")
    func waitRepliesApplyAfterAnAnswerToo() {
        #expect(follow(answeredTwo, "稍等").canonical == "draftNamesLater")
        #expect(follow(answeredThree, "hold on").canonical == "draftNamesLater")
        #expect(follow(declined, "稍等").canonical == "draftNamesLater")
    }

    /// ⭐⭐ 问句在场时「不要了 / 算了 / 取消 / 撤销」回绝的是**那一问**，⛔ 不是整张卡。
    /// 改动前唯一的落点是 `.dismiss` ⇒ `drop(turnID:)` 整轮被删掉、**连用户那句原话一起**。
    @Test("⭐⭐ 问句在场时「算了」只撤那一问（⛔ 不撤整张卡）")
    func dismissAtTheQuestionRetiresOnlyTheQuestion() {
        for s in ["不要了", "算了", "取消", "cancel", "never mind", "撤销", "undo"] {
            let got = follow(asking, s).canonical
            if got != "draftNames(names=0)" {
                Issue.record("问句在场时「\(s)」落了 \(got)，期望 draftNames(names=0)")
            }
        }
    }

    /// ⚠️ 在案代价的另一半：问句**不在场**时（回绝过 / 名单已读到），那几句照旧撤整张卡。
    /// ⛔ 别把这一条读成「回绝一次就再也撤不掉卡了」—— 再说一次就撤得掉。
    @Test("⭐ 回绝过 / 名单已读到之后，「算了」照旧撤整张卡")
    func dismissWithoutTheQuestionStillDropsTheCard() {
        #expect(follow(declined, "算了").label == "dismiss")
        #expect(follow(declined, "撤销").label == "dismiss")
        #expect(follow(answeredTwo, "不要了").label == "dismiss")
        // 普通草稿卡那一档逐字照旧。
        #expect(follow(.card(.logDraft(draft(amount: 110))), "算了").label == "dismiss")
    }

    // MARK: 名单不许被盖掉

    /// ⭐⭐ 名单读到之后一句客气话 ⇒ 按读不出走（当新话题），⛔ 不再覆盖名单。
    /// 改动前这一句会把 24 人的名单整份盖成一个叫「谢谢」的人 —— 钱跟着 K 变。
    @Test("⭐⭐ 名单已在卡上时一句客气话⛔ 盖不掉它")
    func politeReplyNeverOverwritesARoster() {
        for s in ["谢谢", "好的", "thanks", "ok", "merci", "danke", "gracias", "obrigado"] {
            let got = follow(answeredTwo, s).label
            if got != "fresh" {
                Issue.record("名单在卡上时「\(s)」落了 \(got)，期望 fresh")
            }
        }
    }

    /// ⭐ 不靠词表的那一道**结构夹**：卡上已有三人以上的名单时，**一段**的回话覆盖不了它。
    /// ⚠️ 门槛取 3 是为了留住「两段的误读仍能被随后一个真名字改掉」这条退路 ——
    ///   代价是名单有三人以上之后想只换成**一个**人，收不进来（要到 AA 计算器里改）。
    @Test("⭐ 三人以上的名单：一段盖不掉，两段照收")
    func oneSegmentNeverOverwritesALongRoster() {
        #expect(follow(answeredThree, "得嘞").label == "fresh")       // 表外漏网的一句
        #expect(follow(answeredThree, "小李").label == "fresh")       // 一个真名字也盖不掉
        #expect(follow(answeredThree, "小李 小张").canonical == "draftNames(names=2)")
        // 两人名单还没到门槛：一段照旧覆盖得上（那条退路要留着）。
        #expect(follow(answeredTwo, "小李").canonical == "draftNames(names=1)")
    }

    /// ⭐ 回绝过（`[]`）之后改主意再贴一份名单 —— 那一份照收。
    /// ⛔ 这条路是 `SmartSettingsView.pending(for:)` 判 `splitNames != nil`
    ///   （⛔ 不是 `hasSplitRoster`）买到的。
    @Test("⭐ 回绝过之后再贴名单 ⇒ 照收")
    func declinedDraftStillTakesARoster() {
        #expect(follow(declined, "小王 小李").canonical == "draftNames(names=2)")
        // 回绝过之后再来一句客气话：当新话题，⛔ 不再落 `[]`（那一问已经了结）。
        #expect(follow(declined, "谢谢").label == "fresh")
    }

    // MARK: 射程

    /// ⭐⭐ 两张表**只在等名单那一档**被读到。别的挂起逐字照旧 ——
    /// 本机 A/B 实测（32 句 × 7 种挂起，改前改后逐格相同）在这里留一份门面。
    @Test("⭐⭐ 两张表的射程只有等名单那一档")
    func nonAnswerTableIsScopedToTheNameSlot() {
        let others: [(name: String, pending: AssistantPending, expect: String)] = [
            ("slot", budgetSlot, "unresolved"),
            ("card.config.single", budgetCard, "fresh"),
            ("card.draft", .card(.logDraft(draft(amount: 110))), "fresh"),
            ("card.receipt", budgetReceipt, "fresh"),
            ("card.opaque", .card(.opaque), "fresh"),
        ]
        for row in others {
            for s in ["稍等", "好的", "谢谢", "hold on", "let me check", "done"] {
                let got = follow(row.pending, s).label
                if got != row.expect {
                    Issue.record("\(row.name) + 「\(s)」落了 \(got)，期望 \(row.expect)")
                }
            }
        }
    }

    /// 单独礼貌短语继续询问；用户明确指出分类时才改那一格。
    @Test("礼貌短语即使与分类同名也不暗改草稿")
    func draftPatchStillWinsOverTheTables() {
        let withCheers = testCategories + ["Cheers"]
        #expect(follow(asking, "cheers", categories: withCheers).canonical == "draftNames(names=0)")
        #expect(follow(asking, "category Cheers", categories: withCheers).label == "draftPatch")
        #expect(follow(asking, "改成 120").label == "draftPatch")
        // 分类表里没有 Cheers 时它就只是一句道谢。
        #expect(follow(asking, "cheers").canonical == "draftNames(names=0)")
    }

    /// ⚠️ **在案代价，⛔ 不是期望行为**：这几个词同时是那门语言最常见的应答与真实人名。
    /// 单独贴这一个名字进不了名单 —— 到 AA 计算器里手填（§7-103 ④）。
    /// ⛔ 别拿这条测试当「可以往表里加更多名字」的先例：收词标准是「拿不准就不收」。
    @Test("⚠️ 在案代价：Vale / Claro / Perfecto / Sim / No / Parfait / Si 这几个人名被表吃掉")
    func tableCollisionsAreARecordedCost() {
        for name in ["Vale", "Claro", "Perfecto", "Sim", "No", "Parfait", "Si"] {
            let got = follow(asking, name).canonical
            if got != "draftNames(names=0)" {
                Issue.record("代价清单里的「\(name)」落了 \(got) —— 碑要跟着改口")
            }
        }
        // ⛔ 表里**没有** k / kk / skip（KK 是中文圈常见字母昵称，Skip 是英文昵称）。
        for nickname in ["k", "kk", "skip"] {
            let got = follow(asking, nickname).canonical
            if got != "draftNames(names=1)" {
                Issue.record("「\(nickname)」落了 \(got) —— 它不该进表")
            }
        }
    }

    /// ⭐ 93 个六语常见名逐条过闸：除了上面在案的那几个（这张表里恰好一个都没收），全部照旧读成一人名单。
    /// ⚠️ `Grace` 不在这张表里 —— 它是 §7-103 ② 那条**老**边界（整个名字本身是话题词），
    ///   ⛔ 不在本批的账上。
    @Test("⭐ 93 个常见名过闸：一个都不被表吃掉（在案的那几个不在这张表里）")
    func commonNamesStillReadAsNames() {
        let names = [
            "小王", "小李", "小张", "明洲", "昕恩", "博文", "振業", "宇馳", "鑫楠", "雲昊",
            "星豪", "冉寶", "譚添", "威力", "浜哥", "小彭", "张三", "李四", "王五", "赵六",
            "Tom", "Ann", "Jack", "Emma", "Oliver", "Amelia", "Harry", "Sophie",
            "Karen", "David", "Jamie", "Terry", "Willow", "Esme", "Megan", "Chloe", "Alfie", "Ruby",
            "Pierre", "Capucine", "Hugo", "Karine", "Alena", "Louis", "Camille", "Chloé", "Jules",
            "Léa", "Noé", "Inès", "Lucas", "Manon", "Enzo", "Sarah",
            "Lukas", "Hannah", "Jonas", "Mia", "Leon", "Emilia", "Finn", "Lena", "Paul", "Marie",
            "Ben", "Klara", "Moritz", "Greta",
            "Sofía", "Mateo", "Lucía", "Diego", "Valeria", "Sergio", "Marta", "Pablo",
            "Alba", "Iker", "Nuria", "Javier",
            "João", "Maria", "Tiago", "Beatriz", "Rafael", "Gonçalo", "Matilde", "Duarte",
            "Rui", "Carolina", "Bruno", "Leonor", "Vasco",
        ]
        #expect(names.count == 93)
        for name in names {
            let got = follow(asking, name).canonical
            if got != "draftNames(names=1)" {
                Issue.record("常见名「\(name)」落了 \(got)，期望 draftNames(names=1)")
            }
        }
    }

    /// ⚠️ 「应答 + 一个真名字」那一段的口径：**每一段都在表里才算不是名单**。
    /// ⛔ 改成「任一段在表里」会让「好的 小王」整句被判成不是名单 —— 一个真名字就这么没了，
    ///   而屏幕上什么都不说。混着真名字时照旧进名单（K 多 1、AA 计算器里看得见）。
    @Test("⚠️ 应答混着真名字 ⇒ 照旧进名单（在案代价：K 多 1）")
    func aPoliteWordNextToARealNameStillCounts() {
        #expect(follow(asking, "稍等 小王").canonical == "draftNames(names=2)")
        #expect(follow(asking, "好的 小王").canonical == "draftNames(names=2)")
        // 几段拼起来、每一段都在表里 ⇒ 整句不是名单。
        #expect(follow(asking, "好的，谢谢").canonical == "draftNames(names=0)")
        #expect(follow(asking, "嗯嗯 好的").canonical == "draftNames(names=0)")
        // 剥标点 / 剥一个尾缀照旧（与 `dismissPhrases` 同一个 `matchesPhrase`）。
        #expect(follow(asking, "好的！").canonical == "draftNames(names=0)")
        #expect(follow(asking, "thanks mate").canonical == "draftNames(names=0)")
    }

    // MARK: 草稿那一格的三种值

    /// ⭐ 「**有没有名单**」的唯一判据 `hasSplitRoster` —— `[]` 与 nil 在屏幕上是同一件事。
    /// ⛔ 它与 `splitNames != nil` 不是一回事：后者问的是「挂起还在不在等名单那一档」。
    @Test("⭐ hasSplitRoster：nil 与 [] 都是「没有名单」")
    func hasSplitRosterTreatsDeclinedAsNone() {
        var d = draft(amount: 110)
        d.shared = true
        #expect(d.hasSplitRoster == false)
        #expect(d.needsSplitNames)                  // 还没问过
        d.splitNames = []
        #expect(d.hasSplitRoster == false)
        #expect(d.needsSplitNames == false)         // 问过了、回绝了 ⇒ ⛔ 别再问
        d.splitNames = ["小王"]
        #expect(d.hasSplitRoster)
        #expect(d.needsSplitNames == false)
    }

    /// ⭐ 交接那一刻 `[]` 折回 nil：口径收敛（全 App 只让 `hasSplitRoster` 回答「有没有名单」）——
    /// 表单那一侧 nil 与 `[]` 本来就折到同一个 @State、`.badge(0)` 不显示，屏上与库里零差别；
    /// 这一条钉的是口径本身。非空那一份照旧原样递。
    @Test("⭐ 交接：[] 折回 nil，非空名单原样过")
    func rosterRidesTheHandoff() {
        let today = Date()
        var declinedDraft = draft(amount: 110)
        declinedDraft.splitNames = []
        #expect(declinedDraft.transactionDraft(today: today).splitNames == nil)

        var answeredDraft = draft(amount: 110)
        answeredDraft.splitNames = ["小王", "浜哥"]
        #expect(answeredDraft.transactionDraft(today: today).splitNames == ["小王", "浜哥"])

        var neverAsked = draft(amount: 110)
        neverAsked.splitNames = nil
        #expect(neverAsked.transactionDraft(today: today).splitNames == nil)
    }
}


@Suite("礼貌跟进不构造字段值")
struct AssistantThreadPoliteEvidenceTests {
    @Test("六语感谢在所有真实挂起形态均不补值或保存", arguments: [
        "谢谢你，很有帮助", "great, thanks for your help", "très bien, merci pour votre aide",
        "danke für die Übersicht", "qué bien, gracias por tu ayuda", "está bem, obrigado pela ajuda"
    ])
    func politeReplyDoesNotFillAnyField(_ text: String) {
        let states: [AssistantPending] = [
            .draftSlot(field: .splitNames, draft: draft()), .card(.logDraft(draft())),
            .slot(capability: "budgetSet", field: "budgetAmount"),
            .slot(capability: "recurringAdd", field: "recurringName"),
            .card(.config(capability: "appLanguageSet")), .card(.receipt(key: "budgetSet")), .card(.opaque)
        ]
        for state in states {
            let outcome = follow(state, text)
            switch state {
            case .draftSlot:
                #expect(outcome == .draftNames([]))
            case .card:
                // U-2, main session 2026-10-31：卡片挂起上的客气话当新话题（`.fresh`）——卡片本来就不抽值，
                //   留着挂起只会多追问一句（§7-103 ④ 的射程只在等名单那一档）。值槽照旧不补值（下一支）。
                #expect(outcome == .fresh)
            default:
                #expect(outcome == .unresolved(field: nil))
            }
        }
    }

    @Test("fresh09a的真实未保存草稿上下文保留原金额币种与挂起", arguments: [
        ("嗯，知道了，谢谢你。", 18.5, "CNY"), ("Great, cheers. That's helpful.", 42.8, "GBP"),
        ("Alles klar, danke für die Übersicht.", 14.2, "EUR"), ("Parfait, merci pour ton aide.", 7.4, "EUR"),
        ("Vale, qué bien, muchas gracias.", 15.8, "EUR"), ("Está bem, obrigado pela ajuda.", 26.4, "EUR")
    ])
    func freshPolitePendingContextStaysUnsaved(_ text: String, _ amount: Double, _ currency: String) {
        var original = draft(amount: amount, merchant: nil)
        original.amountToken = String(amount)
        original.currency = currency
        var thread = AssistantThread()
        thread.hold(.card(.logDraft(original)))
        // U-2, main session 2026-10-31：草稿卡挂起上的客气话当新话题（`.fresh`，⛔ 不再 `.unresolved` 追问一句）；
        //   草稿本身一格不动、不保存（下面三行）。
        #expect(thread.follow(text, categories: testCategories) == .fresh)
        #expect(thread.pending == .card(.logDraft(original)))
        #expect(original.amount == amount)
        #expect(original.currency == currency)
    }
}


@Suite("显式商户与金额跟进只改未保存草稿")
struct AssistantThreadMerchantFollowUpEvidenceTests {
    @Test("复合商户更正不能绕过金额原币种日期和单位守卫", arguments: [
        "Make the amount €41.80 and the shop Waterstones. Leave it on screen so I can check it.",
        "Make the amount 12 March and the shop Waterstones.",
        "Make the amount 3 days and the shop Waterstones.",
        "Make the amount £41.80 per person and the shop Waterstones."
    ])
    func compositeMerchantCannotSmuggleAnAmount(_ text: String) {
        var original = draft(amount: 42.8, merchant: nil)
        original.amountToken = "42.80"
        var thread = AssistantThread()
        thread.hold(.card(.logDraft(original)))
        let read = thread.follow(text, categories: testCategories)
        if case .draftPatch(let patch) = read {
            #expect(patch.amountToken == nil)
            let changed = patch.applied(to: original)
            #expect(changed.amount == 42.8)
            #expect(changed.currency == "GBP")
        } else {
            #expect(read != .dismiss)
            #expect(read != .undo(key: "budgetSet"))
        }
        #expect(thread.pending == .card(.logDraft(original)))
    }
    @Test("make it Pret 从原话切出店名，数字更正仍属于金额")
    func plainMerchantAmendmentIsSourceOnly() {
        let original = draft(amount: 37, merchant: "Tesco")
        let p = AssistantThreadRules.draftPatch(utterance: "make it Pret", categories: testCategories)
        #expect(p.merchant == "Pret")
        #expect(!p.merchantNeedsModel)
        let changed = p.applied(to: original)
        #expect(changed.merchant == "Pret")
        #expect(changed.amount == 37)
        #expect(AssistantThreadRules.draftPatch(utterance: "make it 27", categories: testCategories).merchant == nil)
    }

    @Test("六语同一句可明确更正商户与金额，卡仍待确认", arguments: [
        ("商户改成肯德基，金额改成十九块五，先让我再看一眼。", "肯德基", 19.5, 18.5, "CNY"),
        ("Make the amount £41.80 and the shop Waterstones. Leave it on screen so I can check it.", "Waterstones", 41.8, 42.8, "GBP"),
        ("Ändere im Entwurf den Händler auf REWE und den Betrag auf 13,20 €. Danach möchte ich noch einmal drüberschauen.", "REWE", 13.2, 14.2, "EUR"),
        ("Dans le brouillon, mets Monoprix comme commerçant et 7,10 € comme montant. Je veux encore le relire.", "Monoprix", 7.1, 7.4, "EUR"),
        ("En el borrador pon El Corte Inglés como comercio y cambia el importe a 16,80 €. Quiero verlo otra vez antes de guardarlo.", "El Corte Inglés", 16.8, 15.8, "EUR"),
        ("No rascunho, muda o comerciante para Wells e o valor para 25,40 €. Quero voltar a vê-lo antes de guardar.", "Wells", 25.4, 26.4, "EUR")
    ])
    func explicitTwoFieldAmendment(_ text: String, _ merchant: String, _ amount: Double, _ seedAmount: Double, _ currency: String) {
        var original = draft(amount: seedAmount, merchant: nil)
        original.amountToken = String(seedAmount)
        original.currency = currency
        var thread = AssistantThread()
        thread.hold(.card(.logDraft(original)))
        let outcome = thread.follow(text, categories: testCategories)
        guard case .draftPatch(let patch) = outcome else { Issue.record("明确草稿更正未进入补丁"); return }
        let changed = patch.applied(to: original)
        #expect(changed.merchant == merchant)
        #expect(changed.amount == amount)
        #expect(original.amount == seedAmount)
        #expect(changed.currency == currency)
        #expect(thread.pending == .card(.logDraft(original)))
        #expect(original.merchant == nil)
    }

    @Test("不确认的金额和每人单价不能从挂起重新变成总额", arguments: ["make it £27 per person", "amount 27, not sure", "金额27不确定", "montant27 pas sûr", "Betrag27 unklar", "valor27 não sei"])
    func pendingAmountKeepsTheSameSafetyBoundary(_ text: String) {
        #expect(AssistantThreadRules.draftPatch(utterance: text, categories: testCategories).amountToken == nil)
        #expect(AssistantThreadRules.value(for: "budgetAmount", capability: "budgetSet", utterance: text).value == nil)
    }
}


@Suite("商户内的语言词与字段外设置话题分开")
struct AssistantThreadMerchantTopicEvidenceTests {
    @Test("商号中的语言词不能吞掉字段外的语言指令")
    func externalLanguageRequestRemainsAForeignTopic() {
        var original = draft(amount: 15.8, merchant: nil)
        original.currency = "EUR"
        var thread = AssistantThread()
        thread.hold(.card(.logDraft(original)))
        let outcome = thread.follow("En el borrador pon El Corte Inglés como comercio y cambia el importe a 16,80 €. Cambia el idioma de la app a francés.", categories: testCategories)
        #expect(outcome == .fresh)
        #expect(thread.pending == .card(.logDraft(original)))
    }
}


@Suite("商户字段原始范围与拉丁话题词边界")
struct AssistantThreadMerchantFieldSpanEvidenceTests {
    @Test("同名商户只移除字段内那一处", arguments: [
        ("Make the amount £25 and the shop Budget.", false),
        ("Make the amount £25 and the shop Budget. Change the budget to £100.", true)
    ])
    func merchantSpanCannotEraseAnIndependentRequest(_ text: String, _ foreign: Bool) {
        let original = draft(amount: 42.8, merchant: nil)
        var thread = AssistantThread(); thread.hold(.card(.logDraft(original)))
        let outcome = thread.follow(text, categories: testCategories)
        if foreign { #expect(outcome == .fresh) }
        else {
            guard case .draftPatch(let patch) = outcome else { Issue.record("商户字段正对照未读出"); return }
            #expect(patch.merchant == "Budget")
            #expect(patch.applied(to: original).amount == 25)
        }
        #expect(thread.pending == .card(.logDraft(original)))
    }
    @Test("import不能从importe前缀截出，实际导入与年化词仍成立")
    func latinTopicsRequireTokensRatherThanSubstrings() {
        #expect(!AssistantThreadRules.namesForeignTopic("cambia el importe a 16,80 €", own: ["category"]))
        #expect(AssistantThreadRules.namesForeignTopic("import my backup", own: ["category"]))
        #expect(AssistantThreadRules.namesForeignTopic("annualise the fixed costs", own: ["category"]))
        #expect(AssistantThreadRules.namesForeignTopic("annualize the fixed costs", own: ["category"]))
        #expect(AssistantThreadRules.topicPrior("cambia el importe a 16,80 €") == nil)
    }
}


@Suite("商号清洗后的尾部仍保留指令语义")
struct AssistantThreadSanitizedMerchantSpanEvidenceTests {
    @Test("商户capture内被清洗丢掉的设置话语仍是字段外证据")
    func sanitizedMerchantDoesNotOwnItsDiscardedTail() {
        let text = "Make the amount £25 and the shop Budget with the app language set to French."
        if let field = AssistantThreadRules.merchantFieldEdit(text, categories: testCategories),
           let range = Range(field.range, in: text) {
            #expect(field.name == "Budget")
            #expect(String(text[range]) == "Budget")
        }
        let original = draft(amount: 42.8, merchant: nil)
        var thread = AssistantThread(); thread.hold(.card(.logDraft(original)))
        #expect(thread.follow(text, categories: testCategories) == .fresh)
        #expect(thread.pending == .card(.logDraft(original)))
    }
    @Test("无法唯一映回原文的商号不能取得遮蔽范围")
    func repeatedNameMappingDoesNotAuthorizeAMask() {
        let text = "Make the amount £25 and the shop Budget with Budget."
        #expect(AssistantThreadRules.merchantFieldEdit(text, categories: testCategories)?.name == nil)
    }
}


@Suite("完整金额字段赋值与实际单价语义分开")
struct AssistantThreadAmountAssignmentEvidenceTests {
    @Test("西语金额赋值a不再误作报价单价")
    func spanishCompoundKeepsBothExplicitFields() {
        let text = "En el borrador pon El Corte Inglés como comercio y cambia el importe a 16,80 €. Quiero verlo otra vez antes de guardarlo."
        var original = draft(amount: 15.8, merchant: nil); original.currency = "EUR"
        var thread = AssistantThread(); thread.hold(.card(.logDraft(original)))
        let outcome = thread.follow(text, categories: testCategories)
        guard case .draftPatch(let patch) = outcome else { Issue.record("明确两字段更正未读出"); return }
        #expect(patch.merchant == "El Corte Inglés")
        #expect(patch.applied(to: original).amount == 16.8)
        #expect(patch.applied(to: original).currency == "EUR")
        #expect(thread.pending == .card(.logDraft(original)))
    }
    @Test("字段名不豁免真正每人每件单价或乘数", arguments: [
        "importe a 16,80 € por persona", "importe a 16,80 €/unidad", "importe a 16,80 € cada uno",
        "importe a 16,80 € x3", "importe a 16,80 €. Record only my per-person share."
    ])
    func actualUnitPricesStillVetoTheAmount(_ text: String) {
        #expect(LedgerSentenceRules.quotesUnitPrice(AssistantThreadRules.unitPriceScanForAmountField(text)))
        let patch = AssistantThreadRules.draftPatch(utterance: "pon El Corte Inglés como comercio y cambia el " + text, categories: testCategories, currentAmountToken: "15.8", currentCurrency: "EUR")
        #expect(patch.amountToken == nil)
    }
    @Test("没有完整字段赋值不能剥单价a", arguments: ["cerveza a 16,80 €", "importe de cerveza a 16,80 €", "importe a 16,80 € la unidad"])
    func anUnprovedFieldDoesNotChangeThePriceScan(_ text: String) {
        #expect(AssistantThreadRules.unitPriceScanForAmountField(text) == text)
        #expect(LedgerSentenceRules.quotesUnitPrice(text))
    }
    @Test("字段赋值仍保留币种日期与不确定性限制", arguments: [
        "pon El Corte Inglés como comercio y cambia el importe a 16,80 £.",
        "pon El Corte Inglés como comercio y cambia el importe a 16,80 €. Fecha mañana.",
        "pon El Corte Inglés como comercio y cambia el importe a 16,80 €. No estoy seguro."
    ])
    func assignmentDoesNotBypassOtherAmountVetoes(_ text: String) {
        let patch = AssistantThreadRules.draftPatch(utterance: text, categories: testCategories, currentAmountToken: "15.8", currentCurrency: "EUR")
        #expect(patch.amountToken == nil)
    }
}


@Suite("金额字段后的单位价说明不能被赋值豁免丢掉")
struct AssistantThreadV11DetachedUnitPriceEvidenceTests {
    @Test("独立尾片仍限定唯一目标金额，沿用原单价词表", arguments: [
        "importe a 16,80 €. Por unidad.", "importe a 16,80 €; Por unidad.",
        "importe a 16,80 €\nPor unidad.", "importe a 16,80 €. Por persona.",
        "importe a 16,80 €. Per unit.", "importe a 16,80 €. La unidad.",
        "importe a 16,80 €. /unidad", "importe a 16,80 €. @ por unidad."
    ])
    func aPriceQualifierCannotDisappearAtTheFieldEnding(_ field: String) {
        let text = "pon El Corte Inglés como comercio y cambia el " + field
        var original = draft(amount: 15.8, merchant: nil); original.currency = "EUR"
        var thread = AssistantThread(); thread.hold(.card(.logDraft(original)))
        let outcome = thread.follow(text, categories: testCategories)
        #expect(LedgerSentenceRules.quotesUnitPrice(AssistantThreadRules.unitPriceScanForAmountField(field)))
        guard case .draftPatch(let patch) = outcome else { Issue.record("独立商户字段未读出"); return }
        #expect(patch.merchant == "El Corte Inglés")
        #expect(patch.amountToken == nil)
        #expect(patch.applied(to: original).amount == 15.8)
        #expect(thread.pending == .card(.logDraft(original)))
    }
    @Test("原无尾正控与完整复核句不改变明确新金额", arguments: [
        "pon El Corte Inglés como comercio y cambia el importe a 16,80 €.",
        "En el borrador pon El Corte Inglés como comercio y cambia el importe a 16,80 €. Quiero verlo otra vez antes de guardarlo."
    ])
    func anIndependentStatementIsNotRemovedToManufactureAQualifier(_ text: String) {
        var original = draft(amount: 15.8, merchant: nil); original.currency = "EUR"
        var thread = AssistantThread(); thread.hold(.card(.logDraft(original)))
        guard case .draftPatch(let patch) = thread.follow(text, categories: testCategories) else { Issue.record("明确金额字段未读出"); return }
        #expect(patch.merchant == "El Corte Inglés")
        #expect(patch.applied(to: original).amount == 16.8)
        #expect(patch.applied(to: original).currency == "EUR")
        #expect(thread.pending == .card(.logDraft(original)))
    }
}


@Suite("单位复合词在真实挂起草稿中仍是否决金额")
struct AssistantThreadV12CompoundPriceEvidenceTests {
    @Test("Per-unit与Per unit独立尾片都保留原草稿金额", arguments: [
        "Per-unit.", "Per unit.", "Per–unit.", "Per‐unit.", "Per‑unit.",
        "Par-unité.", "Pro-Stück.", "Por-unidad.", "Por-unidade.", "Per-person."
    ])
    func assignmentMaskDoesNotAuthorizeACompoundQuotedPrice(_ qualifier: String) {
        let text = "pon El Corte Inglés como comercio y cambia el importe a 16,80 €. " + qualifier
        var original = draft(amount: 15.8, merchant: nil); original.currency = "EUR"
        var thread = AssistantThread(); thread.hold(.card(.logDraft(original)))
        guard case .draftPatch(let patch) = thread.follow(text, categories: testCategories) else { Issue.record("独立商户字段未读出"); return }
        #expect(patch.amountToken == nil)
        #expect(patch.merchant == "El Corte Inglés")
        #expect(patch.applied(to: original).amount == 15.8)
        #expect(patch.applied(to: original).currency == "EUR")
        #expect(thread.pending == .card(.logDraft(original)))
    }
}
