//
//  AW4FixesTests.swift
//  financeTests
//
//  **AI-waves part 3c（2026-11-01）三条修复的会红读者**（协调者已逐条裁定，证据目录
//  `docs/validation/release-followup-2026-10-11/round2-2026-10-18/ai-waves/aw4-fixes-20261101/`）。
//
//  ⭐ 这个文件**只用 037bd532 上已经有的入口**（`singleEntryPlan` / `applySingleEntry` / `undoSingleEntry` /
//  `settleIOU` / `undoIOUSettle` / `bulkEditPlan` / `AssistantActionRecord` / `AssistantActionLog` /
//  `AssistantRouterRules.decideWithEvidence` / `LedgerEditRules.resolve` / `EntryEditRules.resolve` /
//  `LedgerQueryRules.resolve` / `counterpartyPriorCJK` / `LedgerQueryEngine.run`）—— 修前那棵树上它编得过，
//  改了行为的每一条都红在断言上；对照 / 反面那几条修前修后一样绿（红绿对照在证据 README）。
//
//  ㉓ AW5-F01 门 A：卡上的 N = 这一批真盖章的行 = 回执上的数；撤不回来那一档判在同一批行上（`AW4DoorACountTests`）
//  ㉔ AW5-F02 保修拒绝卡教的那一句照着说一遍就到保修卡；葡语裸短语⛔ 再也不是记账草稿（`AW4WarrantyExampleTests`）
//  ㉕ AW5-F06 中文欠款问句里锚点前面的拉丁 / 字母数字名字是对手方（`AW4LatinCounterpartyTests`）
//  ㉖ golden 预跑 P10 `slot-period-zh` t2：「从几号开始」答「每月 5 号 / 5 日」是填槽（`AW4DaySuffixSlotTests`）
//  ㉗ golden 预跑 P9 `s-quantifier`：「买了 … 花了 N」是同一个人买、同一个人花（`AW4PurchaseThenSpendTests`）
//  ㉘ golden 复核 P8 `e-amount-between`：金额区间是筛选条件、新值不是数 ⇒ 不是改金额（`AW4AmountRangeFilterTests`）
//
//  ⚠️ UserDefaults 一律**注入**（`UserDefaults(suiteName:)`）—— ⛔ 永远不碰 `.standard`。
//  ⚠️ 零 `import FoundationModels`、零模型：路由只走代码先验那一路（`decideWithEvidence`），改 / 查两跳的模型那一格传空。
//  ⚠️ `#expect` 第二参只收单个字面量（本仓碑）—— 要带上下文一律走 `Issue.record("…\(x)…")`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 脚手架

private func makeDefaults(_ label: String = #function) -> (defaults: UserDefaults, suite: String) {
    let suite = "AW4FixesTests.\(label).\(UUID().uuidString)"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    return (UserDefaults(suiteName: suite)!, suite)
}

private func dropDefaults(_ suite: String) {
    UserDefaults.standard.removePersistentDomain(forName: suite)
}

@MainActor
private func makeManager(_ defaults: UserDefaults) throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container), defaults: defaults)
}

@MainActor
private func allRows(_ manager: TransactionManager) throws -> [Transaction] {
    try manager.context.fetch(FetchDescriptor<Transaction>())
}

/// 整本账的逐格快照（按 id 排序）—— 「撤销回到原样」比的就是它（含结清时刻、档位、日期）。
@MainActor
private func ledgerSnapshot(_ manager: TransactionManager) throws -> [EntryRowSnapshot] {
    try allRows(manager).map(EntryRowSnapshot.init)
        .sorted { ($0.id?.uuidString ?? "") < ($1.id?.uuidString ?? "") }
}

// MARK: - ㉓ AW5-F01：门 A 的卡、落库与回执数同一批行

@MainActor
struct AW4DoorACountTests {

    /// 一个人一格（GBP）`count` 笔未结清的借贷，每笔 £1；`sign` 定方向：
    /// +1 = 欠你（借出档，门 A 叫「钱到手了」）、−1 = 你欠（借入那一档记成负数的 `loanRepay`，门 A 叫「钱还清了」，
    /// 形状同 `IOUSettleDoorWriteTests.moneyBackDoorHandlesNegativeBalance`）。
    private func seedBucket(_ manager: TransactionManager, person: String,
                            count: Int, sign: Double) throws {
        let kind: LedgerEntryKind = sign > 0 ? .loanOut : .loanRepay
        for i in 0..<count {
            let date = Calendar.current.date(byAdding: .day, value: -(1 + i % 300), to: Date()) ?? Date()
            _ = try manager.save(amount: sign, currency: "GBP", merchant: person, date: date,
                                 category: "借还款", allowDuplicate: true,
                                 entryKind: kind.rawValue, consultsMerchantRules: false)
        }
    }

    /// 助手门 A 那张卡（`singleEntryPlan` 的门 A 那一支，与 `SmartSettingsView.resolveEdit` 同一个入口）。
    private func doorACard(_ manager: TransactionManager, person: String) throws -> SingleEntryPlan {
        let request = EntryEditRequest(action: .settleWithRepayment, person: person)
        guard case .ready(let plan) = manager.singleEntryPlan(request, utterance: "") else {
            Issue.record("「\(person)」那一格算不出门 A 的卡")
            throw AW4FixtureError.missingPlan
        }
        return plan
    }

    /// 落库之后流水里那一条（形状逐字照 `SmartSettingsView.applySingle`）。
    private func receipt(_ landed: (payload: SingleEntryPayload, bulk: BulkActionPayload?)) -> AssistantActionRecord {
        AssistantActionRecord(key: AssistantActionRecord.singleEntryKey,
                              changes: [], undo: nil, bulk: landed.bulk, single: landed.payload)
    }

    private func person(_ sign: Double) -> String { sign > 0 ? "老王" : "李四" }

    /// 病例（part 3c W4-18.01c-200）：恰好 200 笔未结清（= `BulkEditLimits.undoCap`）时卡上没有「超过 200 笔…不提供撤销」，
    /// 落库却圈了 201 笔、整条撤不回来，回执「…并归档 201 笔」。
    @Test("AW5-F01 N = undoCap：卡上不说撤不回来、回执归档 undoCap 笔、给撤销、撤得回来（两个方向）",
          arguments: [1.0, -1.0])
    func exactlyTheUndoCap(_ sign: Double) throws {
        let (defaults, suite) = makeDefaults()
        defer { dropDefaults(suite) }
        let manager = try makeManager(defaults)
        let name = person(sign)
        let count = BulkEditLimits.undoCap
        try seedBucket(manager, person: name, count: count, sign: sign)
        let before = try ledgerSnapshot(manager)

        let card = try doorACard(manager, person: name)
        #expect(card.archiveCount == count)
        #expect(!card.archiveUndoTruncated, "卡上说撤不回来，而这一批恰好在上限内")

        let landed = try manager.applySingleEntry(card, lang: "zh-Hans")
        let record = receipt(landed)
        if landed.payload.archivedCount != count || landed.bulk?.restore.count != count || landed.bulk?.truncated != false {
            Issue.record("「\(name)」回执归档 \(landed.payload.archivedCount ?? -1) 笔、还原凭据 \(landed.bulk?.restore.count ?? -1) 条、truncated=\(landed.bulk?.truncated.description ?? "nil")；卡上 \(count) 笔")
        }
        if !record.title("zh-Hans").hasSuffix("并归档 \(count) 笔") {
            Issue.record("回执标题：\(record.title("zh-Hans"))")
        }
        #expect(record.isUndoable, "卡上没说撤不回来，回执却不给撤销")

        try manager.undoSingleEntry(landed.payload, bulk: landed.bulk)
        if try ledgerSnapshot(manager) != before {
            Issue.record("「\(name)」\(count) 笔撤销之后账本没回到原样（现在 \(try allRows(manager).count) 行）")
        }
    }

    /// 借出借入页那扇门（`IOUView.requestDoor` → `confirmDoor`）走的是同一个 `settleIOU`：卡上的 N 是 `requestDoor` 那一份 Plan，
    /// 撤销条给不给看的是落库凭据的 `canUndo`。⭐ 这一页 09-28 起不印落库后的数（`IOUView.undoBannerText`），这条只比两边的数。
    @Test("借出借入页那扇门同一条不变量：卡上的 N = 落库那一批；恰好 undoCap 笔时给撤销、撤得回来")
    func iouPageDoorSharesTheInvariant() throws {
        for count in [1, BulkEditLimits.undoCap, BulkEditLimits.undoCap + 1] {
            let (defaults, suite) = makeDefaults()
            defer { dropDefaults(suite) }
            let manager = try makeManager(defaults)
            try seedBucket(manager, person: "老王", count: count, sign: 1)
            let before = try ledgerSnapshot(manager)
            let bucket = try #require(IOULedger.buckets(try allRows(manager)).first)
            let cardCount = try #require(manager.bulkEditPlan(IOUView.settleRequest(for: bucket))).matchedCount
            let landed = try manager.settleIOU(door: .moneyBack,
                                               request: IOUView.settleRequest(for: bucket),
                                               balance: bucket.balance,
                                               currency: bucket.currency,
                                               merchant: bucket.display,
                                               category: IOUSettleLedger.repaymentCategory(bucket.items))
            if landed.plan.matchedCount != cardCount || cardCount != count {
                Issue.record("借出借入页 \(count) 笔：卡上 \(cardCount)、落库那一批 \(landed.plan.matchedCount)")
            }
            let undoable = count <= BulkEditLimits.undoCap
            if landed.payload.canUndo != undoable {
                Issue.record("借出借入页 \(count) 笔：撤销条 canUndo=\(landed.payload.canUndo)，应为 \(undoable)")
            }
            if undoable, landed.payload.canUndo {
                try manager.undoIOUSettle(landed)
                if try ledgerSnapshot(manager) != before {
                    Issue.record("借出借入页 \(count) 笔撤销之后账本没回到原样")
                }
            }
        }
    }

    /// 卡停在屏幕上的时候，那几笔在别处全收进了已结清（借出借入页按了门 B「算了」—— 余额不变，卡上那道余额闸拦不住）。
    /// 修前：还款那一行照写、它自己成了「这一批」的那 1 笔；修后它生来就结清、不进这一批 ⇒ 照写就是一行没有撤销凭据的还款，
    /// 所以一个字都不写、说「这些账已经都收进已结清了」（与预览那一侧的 `.alreadyFiled` 同一句）。
    @Test("卡停在屏幕上时那几笔在别处全归档了 ⇒ 门 A 一个字都不写，说的是「已经都收进已结清」")
    func staleCardWithNothingLeftToFileWritesNothing() throws {
        let (defaults, suite) = makeDefaults()
        defer { dropDefaults(suite) }
        let manager = try makeManager(defaults)
        try seedBucket(manager, person: "老王", count: 1, sign: 1)
        let card = try doorACard(manager, person: "老王")

        let bucket = try #require(IOULedger.buckets(try allRows(manager)).first)
        _ = try manager.settleIOU(door: .letGo, request: IOUView.settleRequest(for: bucket),
                                  balance: bucket.balance, currency: bucket.currency,
                                  merchant: bucket.display, category: nil)
        let before = try ledgerSnapshot(manager)

        do {
            let landed = try manager.applySingleEntry(card, lang: "zh-Hans")
            Issue.record("这一批一笔都圈不到，门 A 还是写了还款（回执归档 \(landed.payload.archivedCount ?? -1) 笔）")
        } catch let refusal as IOUSettleLedger.Refusal {
            #expect(refusal.rawValue == "nothingToFile")
            #expect(IOUSettleLedger.Refusal.text(refusal, lang: "zh-Hans")
                        == EntryRefusalCopy.entryEdit(.alreadyFiled, lang: "zh-Hans"))
        } catch {
            Issue.record("抛错不对：\(error)")
        }
        if try ledgerSnapshot(manager) != before {
            Issue.record("拒绝那一趟动了账本（现在 \(try allRows(manager).count) 行）")
        }
    }
}

private enum AW4FixtureError: Error { case missingPlan }

// MARK: - ㉔ AW5-F02：保修拒绝卡教的那一句

@MainActor
struct AW4WarrantyExampleTests {

    private let fixtureCategories = ["餐饮", "交通", "购物", "日用", "娱乐",
                                     "Dining", "Groceries", "Transport"]

    /// W4-10 的上下文：助手刚存下一笔（回执那一笔），购买日 = 昨天。
    private func justSaved(_ manager: TransactionManager) throws -> Transaction {
        let date = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
        return try manager.save(amount: 45, currency: "GBP", merchant: "WaveRuntimeTarget",
                                date: date, category: "购物", allowDuplicate: true).transaction
    }

    /// 病例（part 3c W4-10.01–.04）：拒绝卡教的裸短语照着打一遍 —— fr / de / es 落 chips，pt 落一张 £3 的记账草稿；
    /// 修前 zh「保修 3 年」与 en “3 year warranty” 零模型同样落 chips。
    /// ⭐ 句子从**本地化串里现抠**（`WaveFourAuditTests.quotedPhrases`，⛔ 不在测试里另抄一份 —— 抄了就会跟着译文漂）。
    @Test("AW5-F02：保修拒绝卡教的每一句照着说 ⇒ 先验定成改动词（模型那一票碰不到）⇒ 对着刚存下的那一笔出保修卡；「3 年」那一句从购买日起算 36 个月（六语）",
          arguments: ["zh-Hans", "en", "fr", "de", "es", "pt"])
    func refusalExampleReachesTheWarrantyCard(_ lang: String) throws {
        let card = EntryRefusalCopy.entryEdit(.warrantyDateUnclear, lang: lang)
        let phrases = WaveFourAuditTests.quotedPhrases(in: card)
        var sawThreeYears = false
        for phrase in phrases {
            // ① 路由：代码先验定案。
            let voted = AssistantRouterRules.decideWithEvidence(utterance: phrase)
            if voted.route != .verb(.edit) || voted.evidence.prior != .edit {
                Issue.record("\(lang)「\(phrase)」零模型落 \(voted.route)，先验 \(voted.evidence.prior?.rawValue ?? "nil")/\(voted.evidence.priorMarker ?? "-")，应由先验落改动词")
            }
            // 「模型那一票碰不到」：标签票与 anyOf 那一票投什么都一样。
            for vote in AssistantVerb.allCases {
                let route = AssistantRouterRules.decideWithEvidence(utterance: phrase,
                                                                    tags: ["shopping", "purchase"],
                                                                    modelVerb: vote).route
                if route != .verb(.edit) {
                    Issue.record("\(lang)「\(phrase)」模型投 \(vote.rawValue) 时落 \(route)")
                }
            }

            // ② 改动词那一跳（模型那一格传空）+ 单笔分岔，对着刚存下的那一笔（同 `SmartSettingsView.resolveEdit` 的顺序）。
            let (defaults, suite) = makeDefaults()
            defer { dropDefaults(suite) }
            let manager = try makeManager(defaults)
            let saved = try justSaved(manager)
            if let refusal = LedgerEditRules.refusal(for: phrase),
               !EntryEditRules.overridesRefusal(refusal, utterance: phrase) {
                Issue.record("\(lang)「\(phrase)」在措辞那一跳就被拒：\(refusal.rawValue)")
                continue
            }
            let request = LedgerEditRules.resolve(utterance: phrase, raw: [:],
                                                  categories: fixtureCategories, accounts: [])
            #expect(!request.hasCrossClauseScope)
            guard let entry = EntryEditRules.resolve(utterance: phrase, request: request,
                                                     receiptID: saved.id) else {
                Issue.record("\(lang)「\(phrase)」单笔那一层没接手")
                continue
            }
            #expect(entry.action == .setWarranty)
            guard case .ready(let plan) = manager.singleEntryPlan(entry, utterance: phrase) else {
                Issue.record("\(lang)「\(phrase)」算不出保修卡：\(manager.singleEntryPlan(entry, utterance: phrase))")
                continue
            }
            #expect(plan.action == .setWarranty)
            #expect(plan.entryID == saved.id)
            if case .relative(let months) = entry.warranty {
                #expect(months == 36)
                #expect(plan.warrantyAfter == WarrantyTerm.relative(months: 36).resolve(anchor: saved.date))
                sawThreeYears = true
            }
        }
        if !sawThreeYears {
            Issue.record("\(lang) 的拒绝卡没教「3 年」那一句（引号里抠出：\(phrases)）")
        }
    }

    /// 葡语那一半的写入方向：裸短语照样有人打（卡上修前就教它）—— ⛔ 不许是一张可确认的记账草稿。
    /// 落点与法 / 德 / 西的同一句相同（chips）。
    @Test("葡语裸短语「garantia de 3 anos」⛔ 不再是记账草稿：落 chips，与法 / 德 / 西的同一句同一个落点")
    func portugueseBarePhraseIsNeverALogDraft() {
        for text in ["garantia de 3 anos", "garantia 3 anos", "3 anos de garantia", "garantia de 1 ano"] {
            let voted = AssistantRouterRules.decideWithEvidence(utterance: text)
            if voted.route != .unclear || voted.evidence.prior != nil {
                Issue.record("「\(text)」落 \(voted.route)，先验 \(voted.evidence.prior?.rawValue ?? "nil")/\(voted.evidence.priorMarker ?? "-")，应落 chips")
            }
            if AssistantRouterRules.hasShortLogShape(text) {
                Issue.record("「\(text)」仍算记账短句形状")
            }
        }
        // 对照：法 / 德 / 西的同一句修前就落 chips（靠拦截词里的单位词）。
        for text in ["garantie 3 ans", "3 Jahre Garantie", "garantía de 3 años"] {
            let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
            if route != .unclear { Issue.record("对照「\(text)」落 \(route)") }
        }
    }

    /// 约束（协调者）：真的保修**购买**（带币种的金额）一句都不许换落点。
    @Test("带币种的保修购买照旧记账：先验 <amount>、金额 49、可确认", arguments: [
        "garantia estendida 49 €", "extension de garantie 49 €", "Garantieverlängerung 49 €",
        "garantía extendida 49 €", "extended warranty £49", "延保 49 元",
    ])
    func warrantyPurchasesKeepTheirLanding(_ text: String) {
        let voted = AssistantRouterRules.decideWithEvidence(utterance: text)
        if voted.route != .verb(.log) || voted.evidence.priorMarker != "<amount>" {
            Issue.record("「\(text)」落 \(voted.route) / \(voted.evidence.priorMarker ?? "-")，应照旧 log/<amount>")
        }
        let draft = LedgerSentenceRules.resolve(utterance: text, raw: [:],
                                                categories: fixtureCategories,
                                                currencies: ["GBP", "EUR", "CNY"],
                                                accounts: [], homeCurrency: "GBP")
        if draft.amount != 49 || !draft.canConfirm {
            Issue.record("「\(text)」草稿 amount=\(draft.amount.map { "\($0)" } ?? "nil") canConfirm=\(draft.canConfirm)")
        }
    }

    /// 邻居照旧：欧葡的生日（anos ⛔ 不是拦截词，AW3 ⑳）、不带币种的保修购买、葡语年龄句。
    @Test("邻居照旧：bolo / festa de anos、不带币种的 garantia estendida 49 记账；tenho 30 anos 域外")
    func neighboursKeepTheirLanding() {
        for text in ["bolo de anos 25", "festa de anos 50", "garantia estendida 49", "garantía extendida 49"] {
            let route = AssistantRouterRules.decideWithEvidence(utterance: text).route
            if route != .verb(.log) { Issue.record("「\(text)」落 \(route)，应照旧记账") }
        }
        #expect(AssistantRouterRules.decideWithEvidence(utterance: "tenho 30 anos").route == .outOfScope)
    }
}

// MARK: - ㉕ AW5-F06：拉丁 / 字母数字名字 + 欠我

struct AW4LatinCounterpartyTests {

    /// 病例（part 3c W4-18.01 set-up）：「Person201还欠我多少」答的是**所有人**的欠款，过滤行一个人名都不印。
    @Test("AW5-F06：锚点前面紧挨着的拉丁 / 字母数字名字是对手方 ⇒ 商户那一维（借贷档的对手方）点名那个人", arguments: [
        ("Person201还欠我多少", "Person201"), ("Tom还欠我多少", "Tom"), ("Tom 还欠我多少", "Tom"),
        ("这个月Tom还欠我多少", "Tom"), ("Anna欠我多少钱", "Anna"), ("O'Brien还欠我多少", "O'Brien"),
    ])
    func latinNameBeforeTheAnchor(_ text: String, _ expected: String) {
        let cut = LedgerQueryRules.counterpartyPriorCJK(text)
        let query = LedgerQueryRules.resolve(utterance: text, raw: [:])
        if cut != expected || query.merchant != expected {
            Issue.record("「\(text)」切出 \(cut ?? "nil")、查询商户 \(query.merchant ?? "nil")，应是 \(expected)")
        }
        #expect(query.kind == .loan)
        // 过滤行逐维印 `activeFilters`（`SmartSettingsView.filterLine`）——对手方在商户那一维。
        #expect(query.activeFilters.contains(.merchant))
        #expect(AssistantRouterRules.decideWithEvidence(utterance: text).route == .verb(.query))
    }

    /// 照旧：中文名那一支一个字没动；金额 / 币种码与币种名 / 缩写 ⛔ 不是人（失败落点 = 答一个更宽的问题）。
    @Test("照旧：中文名照切；金额、币种码 / 币种名、AA 这种缩写、没点名的句子切不出人", arguments: [
        ("老王还欠我多少", "老王"), ("小李欠我多少钱", "小李"),
        ("GBP还欠我多少", nil), ("300还欠我多少", nil), ("gbp还欠我多少", nil), ("300GBP还欠我多少", nil),
        ("£300还欠我多少", nil), ("pounds还欠我多少", nil), ("AA的钱还欠我多少", nil),
        ("这个月还欠我多少", nil), ("他还欠我多少", nil),
    ] as [(String, String?)])
    func nonNamesStayOut(_ text: String, _ expected: String?) {
        let cut = LedgerQueryRules.counterpartyPriorCJK(text)
        let query = LedgerQueryRules.resolve(utterance: text, raw: [:])
        if cut != expected || query.merchant != expected {
            Issue.record("「\(text)」切出 \(cut ?? "nil")、查询商户 \(query.merchant ?? "nil")，应是 \(expected ?? "nil")")
        }
    }

    /// 英文那一路（`counterpartyPriorLatin`）一个字没动。
    @Test("英文那一路照旧")
    func englishPathUnchanged() {
        #expect(LedgerQueryRules.resolve(utterance: "how much does Tom owe me", raw: [:]).merchant == "Tom")
        #expect(LedgerQueryRules.resolve(utterance: "how much does Anna still owe me", raw: [:]).merchant == "Anna")
        #expect(LedgerQueryRules.resolve(utterance: "who owes me money", raw: [:]).merchant == nil)
        #expect(LedgerQueryRules.counterpartyPriorCJK("how much does Tom owe me") == nil)
    }
}

// MARK: - ㉖ P10 `slot-period-zh` t2：日号贴着「号 / 日」

struct AW4DaySuffixSlotTests {

    private let periodSlot = AssistantPending.slot(capability: "monthPeriodSet", field: "monthPeriodDay")

    private func follow(_ pending: AssistantPending, _ utterance: String) -> String {
        AssistantThreadRules.follow(pending: pending, utterance: utterance, categories: []).canonical
    }

    /// 病例（golden 预跑，037bd532）：「把月周期改一下」⇒ 挂起日号格；答「每月 5 号」⇒ `.fresh`（v30 `d0e2fc5f` 之前是 `slotNarrow`）——
    /// ②' 从日期跨度里读出了 5，形态闸剪掉 5 之后剩一个「号」，被当成新话。⭐ 落点：代码读出 5、填槽（同 `from the 25th`）。
    @Test("「从几号开始」答「每月 5 号 / 5 号 / 5号 / 从 5 号开始 / 每月 5 日」⇒ 代码读出 5、填槽（不交窄 schema、不当新话）",
          arguments: ["每月 5 号", "5 号", "5号", "从 5 号开始", "每月 5 日"])
    func cjkDaySuffixFillsTheSlot(_ text: String) {
        let got = follow(periodSlot, text)
        if got != "slotValue(monthPeriodDay=5)" {
            Issue.record("「\(text)」落 \(got)，应是 slotValue(monthPeriodDay=5)")
        }
    }

    /// 照旧（`AssistantThreadTests.fixedSlotTriesCodeFirst` / `AiAuditThreadEdgeFillerTests` 那几条的同族）：
    /// 带别的内容的回答照旧是新话；词表外的日号照旧交窄 schema；预算卡上那句改账期照旧是新话；「号 / 日」没变成全局剪刀。
    /// v7（T）：E1 把 `MonthPeriod.customDays` 放到 2…31（29–31 短月钳到月底）⇒ 29 现在填槽；词表外的例子换成 32。
    @Test("照旧：5 / 改成 5 / from the 25th / 29（v7）填槽，32 交窄 schema，带内容的回答是新话，预算卡上改账期是新话")
    func neighboursUnchanged() {
        #expect(follow(periodSlot, "5") == "slotValue(monthPeriodDay=5)")
        #expect(follow(periodSlot, "改成 5") == "slotValue(monthPeriodDay=5)")
        #expect(follow(periodSlot, "from the 25th") == "slotValue(monthPeriodDay=25)")
        #expect(follow(periodSlot, "29") == "slotValue(monthPeriodDay=29)")
        #expect(follow(periodSlot, "29 号") == "slotValue(monthPeriodDay=29)")
        #expect(follow(periodSlot, "32") == "slotNarrow(monthPeriodDay)")
        #expect(follow(periodSlot, "32 号") == "slotNarrow(monthPeriodDay)")
        for text in ["每月 5 号交房租", "5 号买的咖啡", "每月 5 号发工资"] {
            let got = follow(periodSlot, text)
            if got != "fresh" { Issue.record("「\(text)」落 \(got)，应照旧是新话") }
        }
        #expect(follow(.card(.config(capability: "budgetSet")), "把账单周期改成每月 5 号") == "fresh")
        #expect(!AssistantThreadRules.fillerWords.map(AssistantRouterRules.normalize).contains("号"))
        #expect(!AssistantThreadRules.fillerWords.map(AssistantRouterRules.normalize).contains("日"))
        #expect(AssistantThreadRules.hasContentBeyondTokens("5 号线", removing: ["5"]))
        #expect(AssistantThreadRules.ordinalVariants(of: "餐饮").isEmpty)
    }
}

// MARK: - ㉗ P9 `s-quantifier`：「买了 … 花了 N」

struct AW4PurchaseThenSpendTests {

    private let categories = ["餐饮", "日用", "交通", "购物", "娱乐", "Dining", "Groceries", "Transport"]

    private func draft(_ text: String, home: String) -> LedgerSentenceDraft {
        LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: categories,
                                    currencies: ["GBP", "EUR", "CNY"], accounts: [], homeCurrency: home)
    }

    /// 病例（golden 预跑，037bd532）：「买了 2 杯咖啡花了 16」金额清空、草稿不可确认（r8 是 16）——
    /// 「买了 / 花了」都算付款谓词，一个带钱单元里两个谓词 ⇒「先确认最终金额」。
    @Test("「买了 2 杯咖啡花了 16」「买了一本书花了 45」⇒ 同一个人买、同一个人花，金额可确认（主币种 GBP / CNY 两档）",
          arguments: [("买了 2 杯咖啡花了 16", 16.0), ("买了一本书花了 45", 45.0)])
    func purchaseThenSpendIsOneActor(_ text: String, _ amount: Double) {
        for home in ["GBP", "CNY"] {
            let landed = draft(text, home: home)
            if landed.amount != amount || !landed.canConfirm {
                Issue.record("[\(home)]「\(text)」金额 \(landed.amount.map { "\($0)" } ?? "nil")、canConfirm=\(landed.canConfirm)，应是 \(amount) 且可确认")
            }
        }
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text, categories: categories))
    }

    /// 照旧问：两个付款人（`LedgerSentenceTests.multiplePaymentPredicatesAskWhichFinalAmount` 那两句）、
    /// 两个谓词之间或句首夹着另一个人。
    @Test("照旧问：两个付款人、两个谓词之间夹着另一个人、买的人不是自己")
    func explicitSecondPayerStillAsks() {
        for text in ["我付了自己那份 小王付了25元", "I paid my share Alice paid £25",
                     "小王买了咖啡我花了 16", "买了咖啡小王花了 16", "买了咖啡王芳花了 16", "买了咖啡他花了 16",
                     "小王买了 2 杯咖啡花了 16", "买了咖啡，是小王花了 16", "给妈妈买了药，花了 50"] {
            let landed = draft(text, home: "GBP")
            if landed.canConfirm || landed.amount != nil {
                Issue.record("「\(text)」落成金额 \(landed.amount.map { "\($0)" } ?? "nil")、canConfirm=\(landed.canConfirm)，应照旧问")
            }
            if !LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text, categories: categories) {
                Issue.record("「\(text)」不再问付款人")
            }
        }
    }

    /// NF-v27-2「买退烧药花了 32 元」走的是另一条（单个付款谓词 + 句首交易动作 = 本人，v28 `isElidedSubjectActivity`）——
    /// 037bd532 上就已经按本人记；这一批没碰它，这条只钉住它没被带歪。
    @Test("NF-v27-2「买退烧药花了 32 元」照旧按本人记（不是这一条管的）")
    func elidedSubjectPurchaseUnchanged() {
        let landed = draft("买退烧药花了 32 元", home: "CNY")
        #expect(landed.amount == 32)
        #expect(landed.canConfirm)
    }
}

// MARK: - ㉘ P8 `e-amount-between`：金额区间是筛选条件

struct AW4AmountRangeFilterTests {

    private let categories = ["餐饮", "日用", "交通", "购物", "娱乐", "Dining", "Groceries", "Transport",
                              "Restauration", "Courses"]

    private func request(_ text: String) -> LedgerEditRequest {
        LedgerEditRules.resolve(utterance: text, raw: [:], categories: categories, accounts: [])
    }

    /// 病例（golden 复核，037bd532）：「这个月 20 到 50 之间的都改成餐饮」被 `amountAmendmentInPeriod`（时段 + 金额 + 改成）当成改金额，
    /// `LedgerEditRules.refusal(for:)` 第一道就拒成 `fieldEdit`（r8 是 PASS）—— 金额在这里是区间筛选、新值是一个分类。
    @Test("「这个月 20 到 50 之间的都改成餐饮」⇒ 不拒；批量改分类、本期、金额 20…50、目标餐饮")
    func rangeFilterIsABatchRecategorize() {
        let text = "这个月 20 到 50 之间的都改成餐饮"
        #expect(!AssistantRouterRules.amountAmendmentInPeriod(text))
        #expect(LedgerEditRules.refusal(for: text) == nil)
        let landed = request(text)
        #expect(landed.action == .recategorize)
        #expect(landed.period == .thisPeriod)
        #expect(landed.targetCategory == "餐饮")
        #expect(landed.amountTag == ">=20,<=50")
        #expect(LedgerEditRules.unsupported(landed) == nil)
        // 带上运行时的分类名（App 里那一份）：路由照旧落改动词。
        let route = AssistantRouterRules.decideWithEvidence(
            utterance: text, names: categories,
            runtime: .init(categories: categories, accounts: [], templates: [])).route
        #expect(route == .verb(.edit))
    }

    /// 同一条规则射得到的同族：中文的门槛写法、改为，英 / 法的区间（规则的改动词表里有 change / corrige），以及区间 + 改成档位。
    @Test("同族：每个数都是区间 / 门槛端点、新值不是数 ⇒ 不再按改金额拒，批量请求带着金额那一维", arguments: [
        "上个月 100 以上的都改成日用", "这个月 50 以下的都改成餐饮", "上个月超过 100 的都改成日用", "这个月 20 到 50 之间的改为餐饮",
        "change everything between 20 and 50 this month to Dining", "change last month's entries over 100 to Groceries",
        "change les dépenses entre 20 et 50 ce mois-ci en Restauration", "这个月 20 到 50 之间的都改成垫付",
    ])
    func rangeFilterSiblingsAreNotAmendments(_ text: String) {
        if AssistantRouterRules.amountAmendmentInPeriod(text) {
            Issue.record("「\(text)」仍被当成改金额")
        }
        if let refusal = LedgerEditRules.refusal(for: text) {
            Issue.record("「\(text)」仍被拒成 \(refusal.rawValue)")
        }
        if request(text).amountTag == nil {
            Issue.record("「\(text)」的批量请求没带金额那一维")
        }
    }

    /// 改金额（新值是一个数）照旧拒：`AssistantRouterTests.periodAmountAmendmentIsEdit` 与 `LedgerKindDimensionTests.fieldEditIsStillRefused`
    /// 的那三句，外加「区间之外还多出一个数」的两句。
    @Test("照旧拒成 fieldEdit：新值是一个数", arguments: [
        "把上上週的咖啡改成5块", "把上个月的账都改成 50", "Change the coffee from the week before last to £3",
        "把上个月超过 100 的都改成 50", "上个月 50 以上的都改成 50", "change last month's entries over 100 to 50",
    ])
    func amountAmendmentsStillRefuse(_ text: String) {
        if !AssistantRouterRules.amountAmendmentInPeriod(text) || LedgerEditRules.refusal(for: text) != .fieldEdit {
            Issue.record("「\(text)」不再按改金额拒（refusal = \(LedgerEditRules.refusal(for: text)?.rawValue ?? "nil")）")
        }
    }

    /// 收窄的边：这一条只认区间 / 门槛；金额是普通筛选（「50 块的」）时照旧（修前修后一样）；已经通过的兄弟（归到 / 标成）照旧。
    @Test("照旧：金额不是区间端点的那一句照旧拒；归到 / 标成两句照旧通过")
    func narrowEdgesUnchanged() {
        #expect(LedgerEditRules.refusal(for: "上个月那几笔 50 块的都改成餐饮") == .fieldEdit)
        #expect(LedgerEditRules.refusal(for: "这个月 20 到 50 之间的都归到餐饮") == nil)
        #expect(request("这个月 20 到 50 之间的都归到餐饮").action == .recategorize)
        #expect(LedgerEditRules.refusal(for: "这个月 20 到 50 之间的都标成垫付") == nil)
        #expect(request("这个月 20 到 50 之间的都标成垫付").action == .setKind)
    }
}
