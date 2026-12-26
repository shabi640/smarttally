#if DEBUG
// ⚠️ 整个文件只在 Debug 编：它挂的 `LedgerExtractionVocabulary.debugObserver` 是 `#if DEBUG` 才有的槽，
//   Release 优化门（ENABLE_TESTABILITY=YES）里不能引用它（2026-10-14 审查打出的编译红）。
//
//  LedgerExtractionIsolationTests.swift
//  financeTests
//
//  N-C1（2026-10-14）的线程读者：查 / 改 / 记三条抽取与「记 · 补店名」那一跳，**读库那一段只在主线程上**、
//  读的就是调用方给的那份 context（生产里是视图的 mainContext）；读出来的名单与改前逐路同口径。
//
//  背景（碑在 `LedgerExtractionVocabulary`）：四条抽取都是非隔离 async（Swift 5、无默认 actor 隔离 ⇒ SE-0338，
//  一进去就落到全局执行器上），改前读库那几行就在全局执行器上碰 mainContext。2026-10-14 临时探针实测：
//  自建 27.0 / 26.1 模拟器上、调用方在主 actor、manager 绑 mainContext，改前的读库探针点全部 `onMain=false`
//  （证据 docs/validation/release-followup-2026-10-11/checks-and-tests-r2/n-c1-verify/）。
//  改法：读库那一段收进 `LedgerExtractionVocabulary.read`（`@MainActor`），三条抽取拆成两层、读完之后那一层的
//  签名里没有 manager。本文件是它的读者：
//  · ① 三条抽取的入口（主 actor 上调，与 SmartSettingsView / LogSentenceIntent 同形）各读**恰好一次**库、
//    在主线程上、读的是 mainContext。每条抽取跑在一个**先取消掉**的子任务里；读库在模型那一跳之前，照样跑。
//    ⚠️ 预取消不是强制模型 OFF：入口仍可能创建 LanguageModelSession / 调用 respond，取消交给下游 API 处理。
//    2026-10-14 历史实测三条耗时：27.0 为 97.0 / 18.0 / 12.8 ms，26.1 为 8 759.6 / 101.0 / 150.5 ms；
//    耗时只作当时观测，不能据此证明零推理，也不外推当前 runtime 的模型可用性。
//    本条没有模型 opt-in 闸门；完整全量运行须占用串行模型窗口，不能因 PAYLOG_PERF=0 就称它为零模型入口。
//  · ② 从全局执行器上直接调 `read`（四个 site）：照样跳回主线程（线程断言），读的是传进来的那份 context。
//  · ③ 逐路口径：`read` 给出的每一份名单与改前那几行内联读法逐项相同（1.0 跑储值模块开 / 关两档；v7 储值卡已砍、恒关，只跑关）。
//  · ④（`PAYLOG_PERF=1` 才跑，要叫真模型）补店名那一跳：分类名单在模型那一跳**成功之后**才读（与改前同序）
//    ⇒ 只有模型真回了话才走得到读库 —— 默认门里测不到，单列。
//
//  ⛔ 这里只钉「在哪个线程读、读了什么」；耗时与心跳在 `MerchantCandidatesCostTests`（B056 量具）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// ④ 要叫真模型 ⇒ 与 B056 的重量具同一个开关（`PAYLOG_PERF=1`，命令行 `TEST_RUNNER_PAYLOG_PERF=1`）。
enum LedgerExtractionModelGate {
    static var enabled: Bool { MerchantCandidatesPerfGate.enabled }
}

/// 装在 `LedgerExtractionVocabulary.debugObserver` 上的记录器（主 actor）。
@MainActor
final class LedgerExtractionReadRecorder {
    struct Entry: Equatable {
        let site: LedgerExtractionVocabulary.Site
        let onMainThread: Bool
        let context: ObjectIdentifier
    }

    private(set) var entries: [Entry] = []

    func install() {
        LedgerExtractionVocabulary.debugObserver = { [weak self] site, onMain, context in
            self?.entries.append(Entry(site: site, onMainThread: onMain, context: context))
        }
    }

    func uninstall() {
        LedgerExtractionVocabulary.debugObserver = nil
    }

    /// 只看这一份 context 的读（别的测试并发跑抽取时，它们的读也会经过同一个观察点）。
    func entries(for context: ObjectIdentifier) -> [Entry] {
        entries.filter { $0.context == context }
    }
}

@Suite("抽取那一跳的读库段只在主线程上（N-C1）", .serialized)
@MainActor
struct LedgerExtractionIsolationTests {

    private nonisolated static func makeContainer() throws -> ModelContainer {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        return try ModelContainer(for: schema,
                                  configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    /// 一本小账：两个分类、三种币种、一张卡、四家店（归一化后两两不同 ⇒ 名单与取数顺序无关）。
    private nonisolated static func seed(_ context: ModelContext) throws {
        context.insert(TransactionCategory(name: "餐饮"))
        context.insert(TransactionCategory(name: "交通"))
        let base = Date(timeIntervalSince1970: 1_790_000_000)
        let rows: [(merchant: String, currency: String, account: String?)] = [
            ("Starbucks", "GBP", nil), ("Tesco Express", "EUR", "Gym card"),
            ("Pret A Manger", "GBP", nil), ("Uber", "USD", nil),
        ]
        for (i, row) in rows.enumerated() {
            context.insert(Transaction(amount: Double(i + 1) * 3.5, currencyCode: row.currency, merchant: row.merchant,
                                       date: base.addingTimeInterval(Double(i) * 3600), category: "餐饮",
                                       accountName: row.account))
        }
        try context.save()
    }

    private nonisolated static func makeDefaults(storedValueOn: Bool) throws -> (UserDefaults, String) {
        let suite = "LedgerExtractionIsolationTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (defaults, suite)
    }

    private static func ms(_ d: Duration) -> Double {
        let c = d.components
        return Double(c.seconds) * 1000 + Double(c.attoseconds) / 1e15
    }

    // MARK: - ① 入口：主 actor 上调，各读恰好一次、在主线程上、读的是 mainContext

    @Test("① 查 / 改 / 记三条抽取的入口：各读恰好一次库、在主线程上、读的是调用方那份 mainContext（预取消不保证零推理）")
    func entriesReadOnceOnMainThread() async throws {
        let container = try Self.makeContainer()
        let main = container.mainContext
        try Self.seed(main)
        let (defaults, suite) = try Self.makeDefaults(storedValueOn: true)
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let manager = TransactionManager(context: main, defaults: defaults)
        let recorder = LedgerExtractionReadRecorder()
        recorder.install()
        defer { recorder.uninstall() }
        let clock = ContinuousClock()

        // 预取消后读库仍须执行；下游可能调用模型 API，本条不对 respond 次数作零次保证。
        let query = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            _ = try? await LedgerQueryExtractor.extract(utterance: "这个月在星巴克花了多少钱", manager: manager,
                                                        today: "2026-10-14")
        }
        let tQuery = Self.ms(await clock.measure { await query.value })
        let edit = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            _ = try? await LedgerEditExtractor.extract(utterance: "把上个月所有星巴克改成餐饮", manager: manager,
                                                       today: "2026-10-14")
        }
        let tEdit = Self.ms(await clock.measure { await edit.value })
        let sentence = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            _ = try? await LedgerSentenceExtractor.extract(utterance: "星巴克 4.5", manager: manager,
                                                           homeCurrency: "GBP")
        }
        let tSentence = Self.ms(await clock.measure { await sentence.value })

        let mine = recorder.entries(for: ObjectIdentifier(main))
        let line = "EXTRACT-READS caller=mainActor sites=\(mine.map(\.site.rawValue)) "
            + "onMainThread=\(mine.map(\.onMainThread)) "
            + "elapsedMs(query/edit/sentence)=\(String(format: "%.1f/%.1f/%.1f", tQuery, tEdit, tSentence))"
        print(line)
        Attachment.record(line + "\n", named: "extract-reads-entries.txt")
        #expect(mine.map(\.site) == [.query, .edit, .sentence])
        let allOnMainThread = mine.allSatisfy { $0.onMainThread }
        #expect(allOnMainThread)
    }

    // MARK: - ② 从全局执行器上直接调 read：照样跳回主线程

    @Test("② 从全局执行器上调 `read`（四个 site）：照样跳回主线程、读的是传进来的那份 context")
    nonisolated func readHopsToMainThreadFromNonisolatedCaller() async throws {
        let container = try Self.makeContainer()
        let context = ModelContext(container)
        try Self.seed(context)
        let (defaults, suite) = try Self.makeDefaults(storedValueOn: true)
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let manager = TransactionManager(context: context, defaults: defaults)
        let callerOnMain = pthread_main_np() != 0
        // 读者强度：调用方必须真的在主线程之外，否则「跳回主线程」这一断言是空转（2026-10-14 审查补）。
        #expect(!callerOnMain)
        let recorder = await LedgerExtractionReadRecorder()
        await recorder.install()
        for site in LedgerExtractionVocabulary.Site.allCases {
            _ = await LedgerExtractionVocabulary.read(manager, for: site)
        }
        let mine = await recorder.entries(for: ObjectIdentifier(context))
        await recorder.uninstall()
        let line = "EXTRACT-READS caller=nonisolated callerOnMainThread=\(callerOnMain) "
            + "sites=\(mine.map(\.site.rawValue)) onMainThread=\(mine.map(\.onMainThread))"
        print(line)
        Attachment.record(line + "\n", named: "extract-reads-nonisolated.txt")
        #expect(mine.map(\.site) == LedgerExtractionVocabulary.Site.allCases)
        let allOnMainThread = mine.allSatisfy { $0.onMainThread }
        #expect(allOnMainThread)
    }

    // MARK: - ③ 逐路口径：与改前那几行内联读法逐项相同

    /// v7（T）：储值卡已砍，`ModuleToggle.isOn(.storedValue)` 恒 false（shim，不读 defaults）⇒ 「开」那一档不存在了，只跑「关」。
    @Test("③ `read` 逐路给出的名单 = 改前内联读法（v7：储值模块恒关）", arguments: [false])
    func readMatchesFormerInlineReads(storedValueOn: Bool) throws {
        let container = try Self.makeContainer()
        let main = container.mainContext
        try Self.seed(main)
        let (defaults, suite) = try Self.makeDefaults(storedValueOn: storedValueOn)
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let manager = TransactionManager(context: main, defaults: defaults)

        // 改前三条抽取各自开头那几行（照当时的读法逐字写一遍）。
        let categories = manager.getAllCategoryNames()
        let gatedAccounts = ModuleToggle.sessionCountRowVisible(manager.defaults)
            ? LedgerKindFootprint.accountNames(in: manager) : []
        let allAccounts = LedgerKindFootprint.accountNames(in: manager)
        let merchants = LedgerQueryExtractor.merchantCandidates(manager)

        let query = LedgerExtractionVocabulary.read(manager, for: .query)
        #expect(query.categories == categories)
        #expect(query.currencies == LedgerQueryExtractor.currencyCandidates(manager))
        #expect(query.accounts == gatedAccounts)
        #expect(LedgerQueryExtractor.merchantCandidates(fromNames: query.merchantNames) == merchants)

        let edit = LedgerExtractionVocabulary.read(manager, for: .edit)
        #expect(edit.categories == categories)
        #expect(edit.currencies.isEmpty)
        #expect(edit.accounts == allAccounts)          // 改那一路不看模块开关
        #expect(LedgerQueryExtractor.merchantCandidates(fromNames: edit.merchantNames) == merchants)

        let sentence = LedgerExtractionVocabulary.read(manager, for: .sentence)
        #expect(sentence.categories == categories)
        #expect(sentence.currencies == manager.recentCurrencies(limit: 6))
        #expect(sentence.accounts == gatedAccounts)
        #expect(sentence.merchantNames.isEmpty)

        let followUp = LedgerExtractionVocabulary.read(manager, for: .sentenceFollowUp)
        #expect(followUp.categories == categories)
        #expect(followUp.currencies.isEmpty && followUp.accounts.isEmpty && followUp.merchantNames.isEmpty)

        // 这本账上两档确实分得开（否则上面的「开 / 关」比较什么都没证明）。
        #expect(Set(categories) == ["交通", "餐饮"])
        #expect(allAccounts == ["Gym card"])
        #expect(gatedAccounts == (storedValueOn ? ["Gym card"] : []))
        #expect(!ModuleToggle.sessionCountRowVisible(manager.defaults))   // v7：恒关
        #expect(merchants == ["Pret A Manger", "Starbucks", "Tesco Express", "Uber"])
    }

    // MARK: - ④ 补店名那一跳（要真模型）

    @Test("④ 补店名：模型那一跳成功之后才读分类 —— 读在主线程上、读的是 mainContext（PAYLOG_PERF=1，要真模型）",
          .enabled(if: LedgerExtractionModelGate.enabled, "要叫真模型：设 PAYLOG_PERF=1 才跑"))
    func followUpReadsOnMainThreadAfterModel() async throws {
        let container = try Self.makeContainer()
        let main = container.mainContext
        try Self.seed(main)
        let (defaults, suite) = try Self.makeDefaults(storedValueOn: false)
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let manager = TransactionManager(context: main, defaults: defaults)
        let recorder = LedgerExtractionReadRecorder()
        recorder.install()
        defer { recorder.uninstall() }
        let merchant = await LedgerSentenceExtractor.followUpMerchant(reply: "店名改成 Costa", manager: manager)
        let mine = recorder.entries(for: ObjectIdentifier(main))
        let line = "EXTRACT-READS followUp merchant=\(merchant ?? "nil") sites=\(mine.map(\.site.rawValue)) "
            + "onMainThread=\(mine.map(\.onMainThread))"
        print(line)
        Attachment.record(line + "\n", named: "extract-reads-followup.txt")
        if merchant == nil {
            // 模型那一跳没回话（模拟器上模型没就绪 / 26.x）：按设计走不到读库，如实记录、不判红。
            #expect(mine.isEmpty)
        } else {
            #expect(mine.map(\.site) == [.sentenceFollowUp])
            let allOnMainThread = mine.allSatisfy { $0.onMainThread }
            #expect(allOnMainThread)
        }
    }
}
#endif
