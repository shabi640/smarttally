//
//  ScreenshotLandingTests.swift
//  financeTests · v7 · 截图记账「落点」（`SmartLedgerImageIntent.land`）：从 `perform()` 第 2 步之后原样抽出来的那一段
//  （拿到结果 → 日期接地 → 收拾商家 / 卡名 → 币种议会 → 规则压过 AI 的分类 → 审计 → 上标便士的反向候选）。
//
//  两件事：
//   ① **把手机模型那条路今天的行为钉住**（抽出来之前没有任何单测碰得到这一段，因为它整个埋在 `perform()` 里）：
//      日期接地丢掉编出来的日期、币种议会不听 AI、你的规则压过 AI 的分类、AI 失败走本机草稿、哨兵 `none`、反向候选；
//   ② 掌柜 AI 读出来的那份（`readBy: .keeperAI`）和手机模型读出来的**同一份结果**走出来的草稿 / 审计一模一样，只差「谁读的」。
//
//  ③ 掌柜 AI 读的那一路，面包屑（UserDefaults + 系统日志）里不放模型自由写的值（独立审查 P1-1）：币种被议会改了时只说「被改了」，手机模型那一路的原句一字不动。
//
//  内存库 + 默认九家店。⚠️ 商家名一律「品类名」的假名，不用真连锁店名。
//  ⚠️ 币种投票走真的系统数据识别（`DraftAudit.appleCurrencyVotes`），所以币种那几条只挑「符号唯一」或「完全没有符号」的页，不依赖投票的细节。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 世界

@MainActor
private func lgWorld() throws -> (context: ModelContext, manager: TransactionManager) {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(for: schema,
                                       configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    let ctx = ModelContext(container)
    try TransactionManager.seedDefaultCategoriesIfEmpty(context: ctx)
    try ctx.save()
    return (ctx, TransactionManager(context: ctx))
}

/// 一页：商家 + 一个总额（英镑符号唯一）。
private let lgPage = "Corner Bakery\nTotal\t£4.50"
/// 同一页，多印了一个日期。
private let lgDatedPage = "Corner Bakery\nTotal\t£4.50\n14 Mar 2026"
/// 没有任何币种符号的页。
private let lgBarePage = "Corner Bakery\nTotal\t4.50"
/// 全角的合计 / 日期（识字有可能这样出）：发给掌柜 AI 的是折成半角之后的字，所以它挑的金额、日期是照半角挑的。
private let lgFullWidthPage = "合計 ￥１，２８０\n小計 ￥1,100\n２０２６－１２－１０"
/// 取证那一页：电商页把便士印成上标，Vision 读成 `£1606`。
private let lgAmazonRaw = "Amazon.co.uk\nItem subtotal\t£1606\nOrder total\t£1606"

private func lgResult(merchant: String = "Corner Bakery", amount: Double = 4.5, currency: String = "GBP",
                      category: String = "Grocery", date: String = "none", cardName: String = "none") -> AITransactionResult {
    AITransactionResult(merchant: merchant, amount: amount, currency: currency,
                        category: category, date: date, cardName: cardName)
}

@MainActor
private func lgLand(_ manager: TransactionManager,
                    result: AITransactionResult?,
                    failure: LedgerIntentError? = nil,
                    readBy: DraftReader = .onDevice,
                    text: String,
                    rawText: String? = nil,
                    restored: Bool = false,
                    home: String = "GBP") async -> ScreenshotLanding {
    await SmartLedgerImageIntent.land(aiResult: result, aiFailure: failure, readBy: readBy,
                                      text: text, rawText: rawText ?? text, superscriptRestored: restored,
                                      glyphVote: nil, manager: manager, homeCurrency: home)
}

/// 跑一次 `land`，连同这一趟写下的面包屑步骤一起交回。面包屑真的写 UserDefaults（`LedgerDiagnostics.step` 只认「有最近一次记录」，所以先 `begin()`）：
/// 跑完把它恢复原样，别污染同一台模拟器上别的运行。key 名照抄 `LedgerDiagnostics` 那两个 private 常量（同 `LedgerDiagnosticsMutingTests`）。
@MainActor
private func lgLandWithBreadcrumbs(_ manager: TransactionManager,
                                   result: AITransactionResult?,
                                   failure: LedgerIntentError? = nil,
                                   readBy: DraftReader,
                                   text: String) async -> (landing: ScreenshotLanding, steps: [String]) {
    let recordKey = "lastLedgerRun"
    let everRanKey = "ledgerFlowEverRan"
    let defaults = UserDefaults.standard
    let savedRecord = defaults.data(forKey: recordKey)
    let savedEverRan = defaults.object(forKey: everRanKey)
    defer {
        if let savedRecord { defaults.set(savedRecord, forKey: recordKey) } else { defaults.removeObject(forKey: recordKey) }
        if let savedEverRan { defaults.set(savedEverRan, forKey: everRanKey) } else { defaults.removeObject(forKey: everRanKey) }
    }
    LedgerDiagnostics.begin()
    let landing = await lgLand(manager, result: result, failure: failure, readBy: readBy, text: text)
    return (landing, LedgerDiagnostics.last?.steps ?? [])
}

private func lgYMD(_ date: Date) -> [Int] {
    let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
    return [c.year ?? 0, c.month ?? 0, c.day ?? 0]
}

// MARK: - 套件

@Suite(.v7Serial) @MainActor
struct ScreenshotLandingTests {

    // MARK: ① 手机模型那条路今天的行为

    /// AI 报的日期原文里真有 ⇒ 记那一天；审计不为日期亮灯。
    @Test func aDateThatIsPrintedInTheTextIsKept() async throws {
        let world = try lgWorld()
        let landing = await lgLand(world.manager, result: lgResult(date: "2026-03-14"), text: lgDatedPage)

        #expect(lgYMD(landing.draft.date) == [2026, 3, 14])
        #expect(!landing.audit.isFlagged(.date))
        #expect(landing.aiFailure == nil)
        #expect(landing.readBy == .onDevice)
    }

    /// AI 编了个原文里没有的日期 ⇒ 丢掉、记今天；页上另有印着的日期时审计亮「印着日期但没读出来」。
    @Test func aDateTheTextDoesNotPrintIsDroppedAndTheAuditSaysSoWhenTheTextHasAnother() async throws {
        let world = try lgWorld()
        let landing = await lgLand(world.manager, result: lgResult(date: "2025-02-01"), text: lgDatedPage)

        #expect(Calendar.current.isDateInToday(landing.draft.date), "编出来的日期一律丢掉，退回今天")
        #expect(landing.audit.isFlagged(.date), "小票上印着日期、却没读出来 ⇒ 亮灯")
    }

    /// 页面上根本没有日期、AI 却报了一个 ⇒ 丢掉、记今天，审计不为日期亮灯（没有可疑的东西可说）。
    @Test func aDateOnAPageWithNoDateIsDroppedQuietly() async throws {
        let world = try lgWorld()
        let landing = await lgLand(world.manager, result: lgResult(date: "2025-02-01"), text: lgPage)

        #expect(Calendar.current.isDateInToday(landing.draft.date))
        #expect(!landing.audit.isFlagged(.date))
    }

    /// 币种不听 AI 的：页面上只有一种符号 `£` ⇒ 就是英镑，哪怕 AI 说欧元、主币种是美元。
    @Test func theCurrencyCouncilDoesNotListenToTheAIWhenTheSymbolIsUnique() async throws {
        let world = try lgWorld()
        let landing = await lgLand(world.manager, result: lgResult(currency: "EUR"), text: lgPage, home: "USD")

        #expect(landing.draft.currency == "GBP")
    }

    /// 你的规则压过 AI 的分类：草稿的分类是规则的店，AI 的建议降级成候选、审计为这一格亮灯。
    @Test func aRuleBeatsTheAIsCategoryAndTheAISuggestionBecomesACandidate() async throws {
        let world = try lgWorld()
        world.context.insert(CategoryRule(merchantKeyword: "Corner Bakery", category: "Grocery"))
        try world.context.save()

        let landing = await lgLand(world.manager, result: lgResult(category: "Food"), text: lgPage)

        #expect(landing.draft.categoryName == "Grocery", "规则值当确认前的默认草稿值")
        #expect(landing.audit.isFlagged(.category), "已按你的规则归类、AI 建议的不同 ⇒ 亮灯，好让用户点那个候选")
        let values = landing.audit.candidates(.category).map(\.value)
        #expect(values.first == "Grocery")
        #expect(values.contains("Food"), "AI 的答案降级成一个候选")
    }

    /// 规则指向一家已经关掉的店 ⇒ 当没命中：AI 的分类照旧是默认值。
    @Test func aRuleAtAClosedShopIsIgnored() async throws {
        let world = try lgWorld()
        world.context.insert(CategoryRule(merchantKeyword: "Corner Bakery", category: "Grocery"))
        try world.context.save()
        let shops = try world.context.fetch(FetchDescriptor<TransactionCategory>())
        shops.first { $0.name == "Grocery" }?.isClosed = true
        try world.context.save()

        let landing = await lgLand(world.manager, result: lgResult(category: "Food"), text: lgPage)
        #expect(landing.draft.categoryName == "Food")
    }

    /// 哨兵：商家 `none` ⇒ 空串（审计不许它学规则）；付款方式 `none` ⇒ nil；真有的照留。
    @Test func theNoneSentinelsAreDecoded() async throws {
        let world = try lgWorld()
        let none = await lgLand(world.manager, result: lgResult(merchant: "none", cardName: "none"), text: lgPage)
        #expect(none.draft.merchant == "")
        #expect(none.draft.cardName == nil)
        #expect(none.audit.blocksRuleLearning)

        let named = await lgLand(world.manager, result: lgResult(cardName: "Visa 4821"), text: lgPage)
        #expect(named.draft.merchant == "Corner Bakery")
        #expect(named.draft.cardName == "Visa 4821")
        #expect(!named.audit.blocksRuleLearning)
    }

    /// AI 失败（没有结果）⇒ 本机启发式草稿：分类是哨兵、审计直接进第二档；`aiFailure` 原样带回；读的人是「本机草稿」。
    @Test func aFailureLandsOnTheHeuristicDraft() async throws {
        let world = try lgWorld()
        let landing = await lgLand(world.manager, result: nil, failure: .deviceNotSupported, text: lgPage)

        if case .deviceNotSupported? = landing.aiFailure {
        } else {
            Issue.record("aiFailure 该原样带回 .deviceNotSupported")
        }
        #expect(landing.readBy == .heuristic)
        #expect(landing.draft.categoryName == "Uncategorized")
        #expect(landing.draft.amount == 4.5)
        #expect(landing.audit.tier == .two)
        #expect(landing.audit.isFlagged(.category))
    }

    /// 本机草稿的币种兜底是传进来的主币种（不是函数默认值 GBP）：页上没有任何币种符号时就是它。
    @Test(arguments: ["EUR", "USD"])
    func theHeuristicDraftFollowsTheHomeCurrencyOnAPageWithoutSymbols(_ home: String) async throws {
        let world = try lgWorld()
        let landing = await lgLand(world.manager, result: nil, failure: .modelNotReady, text: lgBarePage, home: home)
        #expect(landing.draft.currency == home)
    }

    /// 没结果、也没给原因（调用方写错了）⇒ 不崩，按「原因不明」当失败处理。
    @Test func aMissingResultWithoutAReasonStillExplainsItself() async throws {
        let world = try lgWorld()
        let landing = await lgLand(world.manager, result: nil, failure: nil, text: lgPage)
        #expect(landing.aiFailure != nil)
        #expect(landing.readBy == .heuristic)
    }

    /// 上标便士：还原过的页才有反向候选，候选从**还原之前**的原文来。
    @Test func theReverseFixesComeFromTheRawTextAndOnlyWhenRestored() async throws {
        let world = try lgWorld()
        let (text, restored) = DraftAudit.normalizeSuperscriptPrices(lgAmazonRaw)
        #expect(restored)

        let result = lgResult(merchant: "Amazon.co.uk", amount: 16.06, category: "Shopping")
        let landing = await lgLand(world.manager, result: result, text: text, rawText: lgAmazonRaw, restored: true)
        let direct = SmartLedgerImageIntent.unrestoredPenceCandidates(amount: landing.draft.amount, rawOCRText: lgAmazonRaw)
        #expect(!landing.reverseFixes.isEmpty)
        #expect(landing.reverseFixes.map(\.value) == direct.map(\.value))

        let plain = await lgLand(world.manager, result: result, text: text, rawText: lgAmazonRaw, restored: false)
        #expect(plain.reverseFixes.isEmpty, "没还原过 ⇒ 不备反向候选")
    }

    // MARK: ② 掌柜 AI 读的那份：同一份结果，同样的草稿和审计

    @Test func aKeeperAIResultLandsExactlyLikeThePhoneModelsOnTheSamePage() async throws {
        let world = try lgWorld()
        let result = lgResult(currency: "EUR", category: "Food", date: "2025-02-01", cardName: "Visa 4821")

        let phone = await lgLand(world.manager, result: result, readBy: .onDevice, text: lgDatedPage)
        // 掌柜 AI 那条路进来时 `aiFailure` 里还是手机模型当初用不了的那个原因：有结果就一律忽略它。
        let keeper = await lgLand(world.manager, result: result, failure: .appleIntelligenceNotEnabled,
                                  readBy: .keeperAI, text: lgDatedPage)

        #expect(phone.readBy == .onDevice)
        #expect(keeper.readBy == .keeperAI)
        #expect(phone.aiFailure == nil)
        #expect(keeper.aiFailure == nil, "掌柜 AI 读成功 ⇒ aiFailure 是 nil，审计里 aiFailed 是 false")

        #expect(keeper.draft.amount == phone.draft.amount)
        #expect(keeper.draft.currency == phone.draft.currency)
        #expect(keeper.draft.merchant == phone.draft.merchant)
        #expect(keeper.draft.categoryName == phone.draft.categoryName)
        #expect(keeper.draft.cardName == phone.draft.cardName)
        #expect(lgYMD(keeper.draft.date) == lgYMD(phone.draft.date))

        #expect(keeper.audit.tier == phone.audit.tier)
        #expect(keeper.audit.focus == phone.audit.focus)
        #expect(keeper.audit.blocksRuleLearning == phone.audit.blocksRuleLearning)
        let phoneSuspicions = phone.audit.suspicions.map { "\($0.field.rawValue)|\($0.score)" }
        let keeperSuspicions = keeper.audit.suspicions.map { "\($0.field.rawValue)|\($0.score)" }
        #expect(keeperSuspicions == phoneSuspicions)
        let phoneCandidates = DraftField.allCases.map { field in phone.audit.candidates(field).map(\.value) }
        let keeperCandidates = DraftField.allCases.map { field in keeper.audit.candidates(field).map(\.value) }
        #expect(keeperCandidates == phoneCandidates)
        #expect(keeper.reverseFixes.map(\.value) == phone.reverseFixes.map(\.value))
    }

    /// 掌柜 AI 读成功不会让审计走「AI 失败」那一档（那一档直接是第二档、顶上挂原因）。
    @Test func aKeeperAIResultOnACleanPageIsNotTheFailureTier() async throws {
        let world = try lgWorld()
        let landing = await lgLand(world.manager, result: lgResult(), failure: .modelNotReady, readBy: .keeperAI, text: lgPage)
        #expect(landing.audit.tier != .two)
        #expect(landing.readBy == .keeperAI)
    }

    // MARK: ③ 面包屑里不放模型的原值（审查 P1-1）

    /// 掌柜 AI 读的那一路：币种被议会改了，面包屑只说「被改了」，不带模型写的原值（`currency` 是模型自由写的一格，可能是没抹掉的短号码、店名片段、卡尾号）。
    /// 同一份结果里的商家 / 付款方式 / 日期也不会出现在这一趟的任何一行里。
    @Test func theKeeperAICurrencyIsNotWrittenToTheBreadcrumbs() async throws {
        let world = try lgWorld()
        let result = lgResult(merchant: "Corner Bakery", currency: "12345678", date: "2026-03-14", cardName: "Visa 4821")
        let run = await lgLandWithBreadcrumbs(world.manager, result: result, failure: nil, readBy: .keeperAI, text: "Total £4.50")

        #expect(run.landing.readBy == .keeperAI)
        #expect(run.steps.contains("③ 掌柜 AI 读成功"))
        let line = run.steps.first { (step: String) -> Bool in step.hasPrefix("③b") }
        #expect(line != nil, "币种被议会改了 ⇒ 有 ③b 这一行")
        #expect(line == "③b 币种由原文线索定为 \(run.landing.draft.currency)（掌柜 AI 给的币种与此不同，原值不记）")
        let all = run.steps.joined(separator: "\n")
        #expect(!all.contains("12345678"), "整趟面包屑里都没有模型写的币种原值")
        #expect(!all.contains("Corner Bakery"), "也没有商家")
        #expect(!all.contains("4821"), "也没有付款方式")
        #expect(!all.contains("2026-03-14"), "也没有日期")
    }

    /// 同一份结果、手机模型读的：那一句和今天逐字一样（带着模型的原值；手机模型那一路的输出受 schema 约束，这是今天的行为，一个字节不动）。
    @Test func thePhoneModelCurrencyLineIsUnchangedByteForByte() async throws {
        let world = try lgWorld()
        let result = lgResult(currency: "12345678")
        let run = await lgLandWithBreadcrumbs(world.manager, result: result, failure: nil, readBy: .onDevice, text: "Total £4.50")

        #expect(run.landing.readBy == .onDevice)
        #expect(run.steps.contains("③ AI 提取成功"))
        #expect(run.steps.contains("③b 币种由原文线索定为 \(run.landing.draft.currency)（AI 说的是 12345678）"))
    }

    /// 两条路议会定出的币种一样：只改了面包屑的话，不改草稿。
    @Test func theBreadcrumbChangeDoesNotChangeTheDraft() async throws {
        let world = try lgWorld()
        let result = lgResult(currency: "12345678")
        let keeper = await lgLand(world.manager, result: result, readBy: .keeperAI, text: "Total £4.50")
        let phone = await lgLand(world.manager, result: result, readBy: .onDevice, text: "Total £4.50")
        #expect(keeper.draft.currency == phone.draft.currency)
        #expect(keeper.draft.currency != "12345678")
    }

    // MARK: ④ 掌柜 AI 那一路拿折过全角的字往下走（复核 P1-C）

    /// 发出去的字抹之前做过全角转半角（`ScreenshotTextScrubber.foldFullWidth`），模型挑的金额 / 日期是照转过的字挑的；
    /// 落点要是还拿原文核，`１２８０` 解析不了 ⇒ 亮「在原文里找不到」、`２０２６－１２－１０` 接不了地 ⇒ 日期退成今天。
    /// 掌柜 AI 读的那一路：日期接地、币种议会、审计都用折过的字。
    @Test func aKeeperAIResultIsCheckedAgainstTheFoldedText() async throws {
        let world = try lgWorld()
        let result = lgResult(amount: 1280, category: "Grocery", date: "2026-12-10")
        let landing = await lgLand(world.manager, result: result, readBy: .keeperAI, text: lgFullWidthPage)

        let notGrounded = landing.audit.suspicions.contains { (suspicion: FieldSuspicion) -> Bool in
            suspicion.kind == .amountNotGrounded
        }
        #expect(!notGrounded, "折过之后原文里有 1,280 ⇒ 不亮「在原文里找不到」")
        #expect(lgYMD(landing.draft.date) == [2026, 12, 10], "折过之后原文里印着这个日期 ⇒ 接地、记这一天")
        #expect(landing.readBy == .keeperAI)
    }

    /// 反面：同一份结果、手机模型读的 ⇒ 和今天一样（拿原文核：金额找不到、日期接不了地）。钉住不变。
    @Test func thePhoneModelStillCheckedAgainstTheRawTextAsToday() async throws {
        let world = try lgWorld()
        let result = lgResult(amount: 1280, category: "Grocery", date: "2026-12-10")
        let landing = await lgLand(world.manager, result: result, readBy: .onDevice, text: lgFullWidthPage)

        let notGrounded = landing.audit.suspicions.contains { (suspicion: FieldSuspicion) -> Bool in
            suspicion.kind == .amountNotGrounded
        }
        #expect(notGrounded, "手机模型那一路拿原文核：全角的 １，２８０ 认不出来 ⇒ 亮灯（今天的行为）")
        #expect(Calendar.current.isDateInToday(landing.draft.date), "原文里的 ２０２６－１２－１０ 接不了地 ⇒ 记今天（今天的行为）")
        #expect(landing.readBy == .onDevice)
    }

    /// 本机草稿那一路（没有 AI 结果）也一个字节不变：不折。
    @Test func theHeuristicPathDoesNotFold() async throws {
        let world = try lgWorld()
        let landing = await lgLand(world.manager, result: nil, failure: .modelNotReady, readBy: .keeperAI, text: lgFullWidthPage)
        #expect(landing.readBy == .heuristic)
        #expect(landing.aiFailure != nil)
    }

    /// 折过全角只影响全角的字：半角的页面，掌柜 AI 读的那份和手机模型读的那份走出来一样（上面 `aKeeperAIResultLandsExactlyLikeThePhoneModelsOnTheSamePage` 另钉整份）。
    @Test func aPlainAsciiPageIsUnaffectedByTheFold() async throws {
        let world = try lgWorld()
        let result = lgResult(date: "2026-03-14")
        let keeper = await lgLand(world.manager, result: result, readBy: .keeperAI, text: lgDatedPage)
        let phone = await lgLand(world.manager, result: result, readBy: .onDevice, text: lgDatedPage)
        #expect(lgYMD(keeper.draft.date) == lgYMD(phone.draft.date))
        #expect(keeper.audit.suspicions.map { "\($0.field.rawValue)|\($0.score)" } == phone.audit.suspicions.map { "\($0.field.rawValue)|\($0.score)" })
    }
}
