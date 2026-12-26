//
//  AW6FixesTests.swift
//  financeTests
//
//  **AW6 ㊱（2026-11-02，D-50）的会红读者**：AW5 ㉛ 带进来的回归 —— 名字里贴着拉丁字母的那串数码（U77Ben 的 77）
//  被当成这句话的金额 ⇒ 单笔定位的商户维被 `EntryEditRules.scopeMerchant` 摘掉 ⇒ 一维不剩 ⇒ 回执那一路。
//  病例：整合头 `e48ad79f` 最终门 UI 全量里唯一一红（`AssistantAAUndoRefusalUITests`：「把 U77Ben 那笔删了」答
//  「这次对话里还没记过账。你说的是哪家店的那笔？」）。证据目录
//  `docs/validation/release-followup-2026-10-11/round2-2026-10-18/ai-waves/aw6-fixes-20261102/`。
//
//  **AW6 ㊲（同日，D-51）**：同一个根落在 AW3-F02 的周期账金额兜底上 —— `AssistantDeltaSchema.saidAmount` 把名字里的数码当成
//  「原话里恰好一个钱数」⇒「每月给 U77Ben 转钱」在模型金额格缺时补成 77，一张能确认的周期账卡（`AW6RecurringAmountNameDigitsTests`）。
//
//  ⭐ 这个文件**只用 e48ad79f 上已经有的入口**（`EntryEditRules.scopeMerchant` / `buildScope` / `hasAnyDimension` / `resolve` /
//  `LedgerEditRules.resolve` / `LedgerQueryExtractor.merchantCandidates` / `TransactionManager.save` / `singleEntryPlan` /
//  `AssistantDeltaSchema.saidAmount` / `codePriors` / `AssistantDeltaExtractor.input` / `CapabilityRegistry.capability(_:).preview` /
//  `CapabilityContext`）—— 修前那棵树上它编得过，改了行为的每一条都红在断言上；㉛ 原样、不带名字的周期账、贴着写的钱那几条
//  修前修后一样绿（红绿对照在证据 README）。⛔ 不直接调 ㊲ 新挪出来的 `LedgerSentenceRules.digitsBelongToLatinName`（修前没有它）。
//  ⚠️ UserDefaults 一律**注入**（`UserDefaults(suiteName:)`）—— ⛔ 永远不碰 `.standard`。
//  ⚠️ 零 `import FoundationModels`、零模型：「模型那一格」一律是读者手填的。
//  ⚠️ `#expect` 第二参只收单个字面量（本仓碑）—— 要带上下文一律走 `Issue.record("…\(x)…")`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 脚手架

private func makeDefaults(_ label: String = #function) -> (defaults: UserDefaults, suite: String) {
    let suite = "AW6FixesTests.\(label).\(UUID().uuidString)"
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

/// 中英两套播种分类（同 AW5 读者那一份 part 3d 种子的形状）。
private let aw6Categories = ["餐饮", "交通", "娱乐", "咖啡", "账单", "购物", "订阅", "人情",
                             "Dining", "Groceries", "Transport", "Shopping", "Entertainment", "Bills", "Subscriptions"]

// MARK: - ㊱ 纯函数：名字里的数码 / ㉛ 原样 / 贴着写的钱

/// 名字里贴着拉丁字母的数码（修前四句都被摘成 nil —— 零模型探针与红跑原文在证据 README）。
/// ⚠️ 放在文件层（`@Test(arguments:)` 的宏展开在 actor 外面读它）。
private let aw6NamesWithDigits: [(String, String)] = [
    ("U77Ben", "把 U77Ben 那笔删了"),             // 最终门那一红的原句（前后都贴着字母）
    ("Person201", "把 Person201 那笔删了"),       // 前面贴着字母
    ("Boots No7", "Delete the Boots No7 one"),   // 前面贴着字母（多词店名）
    ("7Eleven", "Delete the 7Eleven one"),       // 后面贴着字母、又不是币种说法
    ("O2", "Delete the O2 one"),
    ("U77Ben", "把U77Ben那笔删了"),                // 中文句子不留空格
    ("U77Ben", "把 U77Ben 那笔 20 镑删了"),        // 句子里另有一个真金额（20），名字里没有它
    ("7Eleven", "Delete the 7Eleven £5 one"),
]

/// ㉛ 的五种原样摘（D-50：㉛ 的落点不变）。
private let aw6AmountMerchants: [(String, String)] = [
    ("£3 coffee", "Cancel the £3 coffee"), ("£3", "Cancel the £3 coffee"), ("12 € taxi", "cancel the 12 € taxi"),
    ("30p sweets", "Cancel the 30p sweets"), ("星巴克3镑", "把星巴克3镑那笔删了"),
]

/// 贴着写的钱：数码后面紧跟币种说法、或前面紧贴货币符号 ⇒ 照旧是金额、照旧摘（㊱ 那条判据的例外，修前修后都摘）。
private let aw6GluedMoney: [(String, String)] = [
    ("3EUR coffee", "Cancel the 3EUR coffee"), ("3eur coffee", "Cancel the 3eur coffee"),
    ("30quid sweets", "Cancel the 30quid sweets"), ("10euros taxi", "cancel the 10euros taxi"),
    ("£3coffee", "Cancel the £3coffee"),
]

struct AW6LatinNameDigitsTests {

    @Test("㊱ 名字里贴着拉丁字母的数码不是这句话的金额 ⇒ 商户维照留（修前被摘成 nil）", arguments: aw6NamesWithDigits)
    func nameDigitsKeepTheMerchant(_ merchant: String, _ sentence: String) {
        let kept = EntryEditRules.scopeMerchant(merchant, utterance: sentence)
        if kept != merchant {
            Issue.record("「\(sentence)」的商户格 \(merchant) 落成 \(kept ?? "nil")，应原样留着")
        }
    }

    @Test("㊱ ㉛ 原样：商户格里夹着这句话自己的金额 ⇒ 照旧摘", arguments: aw6AmountMerchants)
    func amountMerchantsStillDropped(_ merchant: String, _ sentence: String) {
        if let kept = EntryEditRules.scopeMerchant(merchant, utterance: sentence) {
            Issue.record("「\(sentence)」的商户格 \(merchant) 留成了 \(kept)，应摘掉（㉛）")
        }
    }

    @Test("㊱ 贴着写的钱照旧是钱：币种说法紧跟在数后面（3EUR / 30quid / 10euros）、货币符号紧贴在数前面（£3coffee）", arguments: aw6GluedMoney)
    func gluedMoneyStillDropped(_ merchant: String, _ sentence: String) {
        if let kept = EntryEditRules.scopeMerchant(merchant, utterance: sentence) {
            Issue.record("「\(sentence)」的商户格 \(merchant) 留成了 \(kept)，贴着写的钱应照旧摘")
        }
    }

    @Test("㊱ 定位那一层：「把 U77Ben 那笔删了」的定位范围里留着商户 U77Ben（修前一维不剩 ⇒ 回执那一路）")
    func scopeKeepsTheName() {
        let sentence = "把 U77Ben 那笔删了"
        for raw in [[:], ["merchant": "U77Ben"]] as [[String: String]] {
            let request = LedgerEditRules.resolve(utterance: sentence, raw: raw, categories: aw6Categories,
                                                  merchants: ["U77Ana", "U77Ben", "U77Dinner"])
            let scope = EntryEditRules.buildScope(request, utterance: sentence)
            if scope.merchant != "U77Ben" || !EntryEditRules.hasAnyDimension(scope) {
                Issue.record("模型格 \(raw)：改动词那一格商户 \(request.merchant ?? "nil")、定位范围商户 \(scope.merchant ?? "nil")，应是 U77Ben")
            }
            guard let single = EntryEditRules.resolve(utterance: sentence, request: request, receiptID: nil) else {
                Issue.record("模型格 \(raw)：没走到单笔那一层")
                continue
            }
            guard single.action == .deleteOne, case .byFilter(let filter)? = single.ref, filter.merchant == "U77Ben" else {
                Issue.record("模型格 \(raw)：单笔请求是 \(single.action) · \(String(describing: single.ref))，应是删一笔 · 按商户 U77Ben")
                continue
            }
        }
    }
}

// MARK: - ㊱ 端到端：真的 SwiftData 账本

@MainActor
struct AW6IOUSingleDeleteTests {

    /// 改动词一路走到单笔定位那一层（同 `SmartSettingsView` 的改动词分岔：`LedgerEditRules.resolve` → `EntryEditRules.resolve` → `singleEntryPlan`）。
    private func outcome(_ manager: TransactionManager, _ sentence: String,
                         raw: [String: String], receipt: UUID?) throws -> SingleEntryOutcome? {
        let names = LedgerQueryExtractor.merchantCandidates(
            fromNames: try manager.context.fetch(FetchDescriptor<Transaction>()).map(\.merchant))
        let request = LedgerEditRules.resolve(utterance: sentence, raw: raw, categories: aw6Categories, merchants: names)
        guard let single = EntryEditRules.resolve(utterance: sentence, request: request, receiptID: receipt),
              single.action == .deleteOne else { return nil }
        return manager.singleEntryPlan(single, utterance: sentence)
    }

    /// 最终门那条 UI 读者的账本形状：AA 120 ÷ 3（我垫、两格具名）⇒ 支出 U77Dinner £40 + U77Ana / U77Ben 两行未结清欠账（借出档、链着那笔支出）；
    /// 外加两行别的账（`soloMonth` 种子那一类）。返回 U77Ben 那一行。
    private func seedAASplit(_ manager: TransactionManager) throws -> Transaction {
        // 时刻取相对值：AA 那一笔是十分钟前，别的账是一天前 —— 下面回执那一条的「刚记的」恒是最新的一笔，与跑测时刻无关。
        let split = Date().addingTimeInterval(-600)
        let earlier = Date().addingTimeInterval(-86_400)
        _ = try manager.save(amount: 12, currency: "GBP", merchant: "Tesco", date: earlier,
                             category: "Groceries", allowDuplicate: true)
        _ = try manager.save(amount: 3, currency: "GBP", merchant: "coffee", date: earlier,
                             category: "咖啡", allowDuplicate: true)
        let source = UUID()
        _ = try manager.save(amount: 40, currency: "GBP", merchant: "U77Dinner", date: split,
                             category: "餐饮", allowDuplicate: true, presetID: source)
        _ = try manager.save(amount: 40, currency: "GBP", merchant: "U77Ana", date: split, allowDuplicate: true,
                             entryKind: LedgerEntryKind.loanOut.rawValue, splitSourceID: source)
        return try manager.save(amount: 40, currency: "GBP", merchant: "U77Ben", date: split, allowDuplicate: true,
                                entryKind: LedgerEntryKind.loanOut.rawValue, splitSourceID: source).transaction
    }

    @Test("㊱ 端到端：AA 拆出来的未结清欠账 U77Ben，这段对话没记过账 ⇒「把 U77Ben 那笔删了」出单笔删除卡、指着 U77Ben（修前 .noReceipt）",
          arguments: [[:], ["merchant": "U77Ben"]] as [[String: String]])
    func deletesTheIOURow(_ raw: [String: String]) throws {
        let (defaults, suite) = makeDefaults()
        defer { dropDefaults(suite) }
        let manager = try makeManager(defaults)
        let ben = try seedAASplit(manager)
        guard let result = try outcome(manager, "把 U77Ben 那笔删了", raw: raw, receipt: nil) else {
            Issue.record("模型格 \(raw)：没走到单笔删账那一层")
            return
        }
        guard case .ready(let plan) = result, plan.action == .deleteOne, plan.entryID == ben.id,
              plan.target?.merchant == "U77Ben" else {
            Issue.record("模型格 \(raw)：落 \(result)，应是删 U77Ben 那一行的单笔删除卡")
            return
        }
    }

    /// ⚠️ 修前更糟的那一面：一维不剩 ⇒ 回执那一路 ⇒ 回执若是**别的一笔**，删卡指着的就是那一笔（「把 U77Ben 那笔删了」这句话里
    /// 没有回执校验认得出的店名格式，商户否决拦不住）。
    @Test("㊱ 端到端：这段对话刚记过另一笔（回执 = 它）⇒ 删卡照旧指着 U77Ben，⛔ 不指回执那一笔",
          arguments: [[:], ["merchant": "U77Ben"]] as [[String: String]])
    func receiptOfAnotherRowDoesNotWin(_ raw: [String: String]) throws {
        let (defaults, suite) = makeDefaults()
        defer { dropDefaults(suite) }
        let manager = try makeManager(defaults)
        let ben = try seedAASplit(manager)
        let logged = try manager.save(amount: 6.5, currency: "GBP", merchant: "Pret", date: Date(),
                                      category: "餐饮", allowDuplicate: true).transaction
        guard let result = try outcome(manager, "把 U77Ben 那笔删了", raw: raw, receipt: logged.id) else {
            Issue.record("模型格 \(raw)：没走到单笔删账那一层")
            return
        }
        guard case .ready(let plan) = result, plan.entryID == ben.id else {
            Issue.record("模型格 \(raw)：落 \(result)，应是删 U77Ben 那一行（回执是 Pret）")
            return
        }
    }

    @Test("㊱ 端到端：别的名字里贴着字母的数码 ⇒ 按那个名字找到那一行（修前 .noReceipt）", arguments: [
        ("Person201", "把 Person201 那笔删了", true),
        ("Boots No7", "Delete the Boots No7 one", false),
        ("7Eleven", "Delete the 7Eleven one", false),
    ] as [(String, String, Bool)])
    func otherNamesFindTheirRow(_ name: String, _ sentence: String, _ isIOU: Bool) throws {
        let (defaults, suite) = makeDefaults()
        defer { dropDefaults(suite) }
        let manager = try makeManager(defaults)
        _ = try seedAASplit(manager)
        let row = try manager.save(amount: 20, currency: "GBP", merchant: name, date: Date(),
                                   category: isIOU ? nil : "Shopping", allowDuplicate: true,
                                   entryKind: isIOU ? LedgerEntryKind.loanOut.rawValue : nil).transaction
        guard let result = try outcome(manager, sentence, raw: ["merchant": name], receipt: nil) else {
            Issue.record("「\(sentence)」没走到单笔删账那一层")
            return
        }
        guard case .ready(let plan) = result, plan.entryID == row.id else {
            Issue.record("「\(sentence)」落 \(result)，应是删 \(name) 那一行")
            return
        }
    }
}

// MARK: - ㊲ 周期账金额兜底：名字里的数码不是原话里说的钱数

/// 修前零模型探针：「每月给 U77Ben 转钱」⇒ 77、「pay Person201 every month」⇒ 201、「pay O2 every month」⇒ 2（模型金额格缺时补进卡里）。
/// ⚠️ 实参表放在文件层（`@Test(arguments:)` 的宏展开在 actor 外面读它）。
private let aw6NameOnlyRecurring: [String] = [
    "每月给 U77Ben 转钱", "pay Person201 every month", "pay O2 every month", "每月给U77Ben转钱",
]

/// 名字旁边另说了钱数：修前两个候选 ⇒ 缺格；修后就是那个钱数。
private let aw6NameBesideAmount: [(String, String)] = [
    ("每月给 U77Ben 转 50", "50"), ("pay Person201 £30 every month", "30"), ("pay O2 £12 every month", "12"),
]

/// 不带名字的照旧（AW3-F02 的口径）：恰好一个 ⇒ 它。
private let aw6PlainRecurring: [(String, String)] = [
    ("每月给房东转 800", "800"), ("房租每月 850 英镑，下次 10 月 1 号", "850"), ("rent 850 every month", "850"),
]

/// 贴着写的钱：币种说法紧跟在数后面、货币符号紧贴在数前面 ⇒ 照旧是那个数（判据的例外）。
private let aw6GluedRecurring: [(String, String)] = [
    ("pay rent 850EUR every month", "850"), ("每月房租 £850", "850"), ("gym 30quid every month", "30"), ("Netflix £3 every month", "3"),
]

struct AW6RecurringAmountNameDigitsTests {

    @Test("㊲ 名字里贴着拉丁字母的数码不是原话说的钱数 ⇒ 兜底不补（修前补成 77 / 201 / 2 / 77）", arguments: aw6NameOnlyRecurring)
    func nameDigitsAreNotTheSaidAmount(_ text: String) {
        if let said = AssistantDeltaSchema.saidAmount(text) {
            Issue.record("「\(text)」读出原话钱数 \(said)，应是一个都没有")
        }
        let out = AssistantDeltaSchema.codePriors([:], utterance: text, capability: "recurringAdd", vocabulary: [:])
        if let amount = out["amount"] {
            Issue.record("「\(text)」模型金额格缺、兜底补成 \(amount)，应照旧缺格")
        }
    }

    @Test("㊲ 名字旁边另说了钱数 ⇒ 就是那个钱数（修前两个候选 ⇒ 缺格）", arguments: aw6NameBesideAmount)
    func nameBesideAmountGivesThatAmount(_ text: String, _ expected: String) {
        let said = AssistantDeltaSchema.saidAmount(text)
        if said != expected {
            Issue.record("「\(text)」读出 \(said ?? "nil")，应是 \(expected)")
        }
    }

    @Test("㊲ 不带名字的照旧：恰好一个钱数 ⇒ 它；零个 / 两个 ⇒ 缺格", arguments: aw6PlainRecurring)
    func plainRecurringUnchanged(_ text: String, _ expected: String) {
        let said = AssistantDeltaSchema.saidAmount(text)
        if said != expected {
            Issue.record("「\(text)」读出 \(said ?? "nil")，应是 \(expected)")
        }
        for none in ["每月给房东转钱", "房租每月 850 英镑，押金 1700"] where AssistantDeltaSchema.saidAmount(none) != nil {
            Issue.record("「\(none)」读出了一个钱数，应是缺格")
        }
    }

    @Test("㊲ 贴着写的钱照旧是那个数（币种说法紧跟在数后面 / 货币符号紧贴在数前面）", arguments: aw6GluedRecurring)
    func gluedMoneyUnchanged(_ text: String, _ expected: String) {
        let said = AssistantDeltaSchema.saidAmount(text)
        if said != expected {
            Issue.record("「\(text)」读出 \(said ?? "nil")，应是 \(expected)")
        }
    }

}
