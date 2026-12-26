//
//  MerchantCandidatesCostTests.swift
//  financeTests
//
//  台账 P2 / 待办组 B056（2026-10-13）：商户候选全表扫描的**量具** + `merchantCandidates` 的**契约读者**
//  + 3 万字长输入的「不往外抛」条件。
//
//  · 量具三档账本（内存 SwiftData，`LedgerSchemaV9`）：
//      A = `UITestLaunchHooks.perfThousandSeed`（1000 行 / 约 40 家，生产种子原样播）；
//      B = 20 000 行 / 40 家（与 perf1000 同一张商户表、同一种幂律）；
//      C = 20 000 行 / 2 000 家（50 个形容词 × 40 个名词，归一化后两两不同）。
//    逐段计时：取数（`rangeTransactions` 全表）/ 逐行归一化去重 / 排序（旧比较器：每比一次重算两遍
//    `normalizeMerchant`；带键排序：用循环里已算好的键）/ 生产函数总耗时，打印
//    `MERCHANT-CANDIDATES …` 一行并挂成附件。⛔ 不设耗时阈值断言（机器与负载一变就假红）——
//    数字进证据目录，判断由人做。B / C 两档与线程那条**默认不跑**（`PAYLOG_PERF=1` 才跑，理由在
//    `MerchantCandidatesPerfGate`）；A 档、契约、长输入（40 家名单一趟）每次都跑。
//  · 契约（此前零读者）：保留第一次见到的拼写（按 `rangeTransactions` 的返回序）；`Tesco` 与
//    `Tesco Express` 都留；归一化后为空的名字跳过；按归一化键升序；旧比较器与带键排序逐项相等。
//  · 线程：`LedgerQueryExtractor.extract` 是非隔离 async（工程 Swift 5、无默认 actor 隔离）。
//    ⭐ 2026-10-14 起（N-C1）读库那一段收进 `LedgerExtractionVocabulary.read`（`@MainActor`）——
//    改前它在全局执行器上碰视图的 mainContext（数据竞争隐患，碑在 `LedgerExtractionVocabulary`）。
//    ⇒ 主线程**设计上**要付「取数」那一段（分类 / 币种 / 活卡 / 商户原串），去重 / 归一化 / 排序照旧在全局执行器上。
//    这里用「主 actor 心跳」黑盒量一次：extract 跑着时主线程最长被卡多久，对照同一本账上
//    ① 主线程直调整个 `merchantCandidates`、② 主线程直调 `read` 各要多久；读库那一跳的落点另有观察点核对。
//    ⚠️ extract 里有一次真模型调用（27.0 模拟器走宿主模型；26.x 模拟器上 respond 会抛错、
//    走先验兜底）——耗时只量、不判红。
//  · 长输入：`这个月在星巴克花了多少钱，` × 2311 = 30 043 字（2026-09-22 实拍那条
//    `contextSizeExceeded(8192, 20512)` 的同形输入）。断言 `aggregatePrior` / `periodPrior` 都不是 nil
//    （模型那一跳抛错时 extract 只在两个先验都落空才往外抛），且 `resolve(raw: [:])` 落 total / thisPeriod；
//    并量 40 家与 2 000 家名单下 `resolve` 的耗时（`knownMerchantPrior` 对名单里每一家在整段话上找一遍）。
//
//  2026-10-13 实测（HEAD 2f05dfef 生产代码；Debug；宿主 M3 / macOS 27；**单独跑这一组**；证据
//  docs/validation/release-followup-2026-10-11/checks-and-tests/ 的 B056 段）：
//    · 5 次单独跑（26.1 两台机 2 次、27.0 两台机 3 次）：C 档总耗时 1032–1364 ms，其中旧比较器排序 624–814 ms、
//      带键排序重放 2.5–6.1 ms；B 档 386–474 ms；A 档（perf1000）26–43 ms。
//    · extract 期间主线程最长间隔：4 次 6.6–10.7 ms、1 次 264.5 ms；同一本账主线程直调要 1.1–1.3 s ⇒
//      这遍扫描不在主线程上（在的话间隔至少 1.1 s）；那一次 264.5 ms 的来源没追。
//      ⚠️ 2026-10-14 订正这条的读法：「不在主线程」不是优点 —— 它在全局执行器上读的是视图的 mainContext（N-C1）。
//    · 30 043 字 resolve：40 家 2.3–2.9 s、2 000 家 4.6–5.8 s。
//    · ⚠️ 放进全量 financeTests 里跑，逐行与排序两段慢 10–20 倍（C 档总 14–15 s），两个运行时一样 ——
//      对进程状态很敏感，这正是不设耗时阈值的理由。
//
//  2026-10-14 N-C1（读库跳回主 actor）+ N-C2（带键排序）改前 / 改后，同一天、同一对自建机（27.0 `322CC33C` / 26.1 `6CA6C36F`）、
//  `PAYLOG_PERF=1` 单独跑这一组各一趟（Debug；⚠️ 宿主同时有别的单元在编译，load average 54–196，绝对值偏高、只看前后比；
//  证据 docs/validation/release-followup-2026-10-11/checks-and-tests-r2/b056-remeasure/）：
//    · C 档生产函数总耗时：27.0 1135.0 → 405.4 ms、26.1 1687.4 → 703.8 ms（旧比较器排序重放 702–1001 ms，带键排序重放 2.8–8.5 ms；
//      三份输出逐项相等）。
//    · 线程：extract 期间主线程最长间隔 27.0 7.6 → 314.8 ms、26.1 16.0 → 322.8 ms —— 涨上来的就是**设计上**挪回主线程的取数那一段
//      （同一本账主线程直调 `LedgerExtractionVocabulary.read` 291.1 / 385.3 ms）；去重 / 归一化 / 排序不在主线程上
//      （主线程直调整个 `merchantCandidates` 已降到 460.2 / 677.9 ms，心跳间隔没有到那么长）。20 000 行是量具档，
//      A 档（perf1000，1 000 行）取数 15.0 / 19.3 ms。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 重的那三条（B / C 两档 2 万行账本、线程那条还要叫一次真模型）默认不跑：全量 financeTests 里它们一共占过
/// 138–160 s（2026-10-13，两个运行时各一趟），量出来的数又比单独跑慢 10–20 倍、不能当成本用；
/// 而在 27.0 模拟器上叫模型，会和别的单元的模型活儿撞车（memory「模型活儿三者别并发」）。
/// ⇒ 要量就设 `PAYLOG_PERF=1`（命令行 `TEST_RUNNER_PAYLOG_PERF=1`）单独跑这一组。
enum MerchantCandidatesPerfGate {
    static var enabled: Bool { ProcessInfo.processInfo.environment["PAYLOG_PERF"] == "1" }
}

@Suite("商户候选全表扫描 · 量具与契约（P2）", .serialized)
@MainActor
struct MerchantCandidatesCostTests {

    // MARK: - 账本

    /// perf1000 那张商户表（`applyPerfThousandSeed` 里的私有常量，跨不出函数，这里照抄一份；
    /// 只用于 B 档的形状，与那本种子是否改名无关）。
    static let fortyMerchants: [String] = [
        "Tesco", "Sainsburys", "Pret A Manger", "TfL", "Amazon", "Boots", "Greggs",
        "Costa", "Waitrose", "Aldi", "Lidl", "M&S", "Deliveroo", "Uber", "Zara",
        "H&M", "IKEA", "Argos", "Currys", "Spotify", "Netflix", "EE", "Octopus Energy",
        "Thames Water", "Co-op", "Superdrug", "Nando's", "Wagamama", "Five Guys",
        "Caffè Nero", "WHSmith", "Holland & Barrett", "Decathlon", "Uniqlo",
        "Carrefour", "Deutsche Bahn", "REWE", "Monoprix", "Zabka", "Mercadona",
    ]

    /// 2 000 家：形容词 × 名词，全是字母 ⇒ `normalizeMerchant` 之后两两不同（数字门牌会被它剥掉，所以不用编号）。
    static let twoThousandMerchants: [String] = {
        let adjectives = ["Amber", "Azure", "Bold", "Bright", "Brisk", "Calm", "Cedar", "Clever", "Coral", "Cosy",
                          "Crimson", "Daring", "Eager", "Ember", "Fable", "Fern", "Gentle", "Golden", "Grand", "Hazel",
                          "Honest", "Ivory", "Jolly", "Keen", "Lively", "Lucky", "Maple", "Merry", "Misty", "Noble",
                          "Olive", "Open", "Pearl", "Plum", "Quiet", "Rapid", "Royal", "Ruby", "Sage", "Silver",
                          "Snug", "Solar", "Sunny", "Swift", "Tidy", "Urban", "Velvet", "Vivid", "Willow", "Zesty"]
        let nouns = ["Bakery", "Bistro", "Books", "Brew", "Cafe", "Cellar", "Corner", "Deli", "Diner", "Drugstore",
                     "Emporium", "Fitness", "Florist", "Garage", "Garden", "Grill", "Grocer", "Hardware", "Kitchen",
                     "Laundry", "Market", "Noodles", "Optics", "Outlet", "Pantry", "Pharmacy", "Pizza", "Pub", "Salon",
                     "Shoes", "Spa", "Store", "Studio", "Sushi", "Tailor", "Taxis", "Tea", "Toys", "Travel", "Wines"]
        var out: [String] = []
        for a in adjectives { for n in nouns { out.append("\(a) \(n)") } }
        return out
    }()

    private func makeManager(_ label: String) throws -> TransactionManager {
        let suite = "MerchantCandidatesCostTests.\(label).\(UUID().uuidString)"
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        return TransactionManager(context: ModelContext(container),
                                  defaults: try #require(UserDefaults(suiteName: suite)))
    }

    /// 确定性发生器（与 perf1000 同族的 SplitMix64）。
    private struct SplitMix64 {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// 播 `rows` 行：先每家一行（保证 distinct = 商户数），余下按幂律（均匀数平方取下标，头部几家占大多数）。
    /// ⚠️ 直接 `insert` + 一次 `save`（同 `SaveInsightTests` 的里程碑那组）：量的是读路径，
    /// 逐笔 `save` 的去重守卫与备份写盘只会把播种拖到分钟级，与被量的东西无关。
    private func seed(_ manager: TransactionManager, rows: Int, merchants: [String], seed: UInt64) throws {
        var rng = SplitMix64(state: seed)
        let now = Date()
        let categories = ["餐饮", "交通", "购物", "日用", "订阅"]
        for i in 0 ..< rows {
            let merchant: String
            if i < merchants.count {
                merchant = merchants[i]
            } else {
                let u = Double(rng.next() % 1000) / 1000.0
                merchant = merchants[min(Int(u * u * Double(merchants.count)), merchants.count - 1)]
            }
            let date = now.addingTimeInterval(-Double(1 + rng.next() % (364 * 86_400)))
            let amount = Double(100 + rng.next() % 14_900) / 100.0
            manager.context.insert(Transaction(amount: amount,
                                               currencyCode: rng.next() % 10 == 0 ? "EUR" : "GBP",
                                               merchant: merchant, date: date,
                                               category: categories[Int(rng.next() % 5)]))
        }
        try manager.context.save()
    }

    // MARK: - 计时

    private nonisolated static func ms(_ d: Duration) -> Double {
        let c = d.components
        return Double(c.seconds) * 1000 + Double(c.attoseconds) / 1e15
    }

    private nonisolated static func fmt(_ value: Double) -> String { String(format: "%.1f", value) }

    /// 一档账本的分段计时（各段取 `reps` 次里的最小值 —— 最小值最接近「这段代码本身要多久」）。
    private struct TierCost {
        var rows = 0, distinct = 0
        var fetch = Double.infinity, loop = Double.infinity
        var sortOld = Double.infinity, sortKeyed = Double.infinity, total = Double.infinity
        var line: String {
            "rows=\(rows) distinct=\(distinct) fetch=\(fmt(fetch))ms loop=\(fmt(loop))ms "
                + "sortOld=\(fmt(sortOld))ms sortKeyed=\(fmt(sortKeyed))ms total=\(fmt(total))ms"
        }
    }

    /// 按生产函数体逐段重放（取数 / 逐行 / 两种排序），再量一次生产函数本身；顺带核对三份输出逐项相等。
    private func measure(_ manager: TransactionManager, reps: Int) -> (TierCost, [String], [String], [String]) {
        let clock = ContinuousClock()
        var cost = TierCost()
        var production: [String] = []
        var oldSorted: [String] = []
        var keyedSorted: [String] = []
        for _ in 0 ..< reps {
            var rows: [Transaction] = []
            cost.fetch = min(cost.fetch, Self.ms(clock.measure {
                rows = manager.rangeTransactions(from: .distantPast, to: .distantFuture)
            }))
            cost.rows = rows.count
            var seen = Set<String>()
            var names: [String] = []
            var pairs: [(key: String, name: String)] = []
            cost.loop = min(cost.loop, Self.ms(clock.measure {
                seen.removeAll(keepingCapacity: true)
                names.removeAll(keepingCapacity: true)
                pairs.removeAll(keepingCapacity: true)
                for txn in rows {
                    let name = txn.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { continue }
                    let key = TransactionManager.normalizeMerchant(name)
                    guard !key.isEmpty, seen.insert(key).inserted else { continue }
                    names.append(name)
                    pairs.append((key, name))
                }
            }))
            cost.distinct = names.count
            cost.sortOld = min(cost.sortOld, Self.ms(clock.measure {
                oldSorted = names.sorted {
                    TransactionManager.normalizeMerchant($0) < TransactionManager.normalizeMerchant($1)
                }
            }))
            cost.sortKeyed = min(cost.sortKeyed, Self.ms(clock.measure {
                keyedSorted = pairs.sorted { $0.key < $1.key }.map { $0.name }
            }))
            cost.total = min(cost.total, Self.ms(clock.measure {
                production = LedgerQueryExtractor.merchantCandidates(manager)
            }))
        }
        return (cost, production, oldSorted, keyedSorted)
    }

    private func report(_ tier: String, _ cost: TierCost) {
        let line = "MERCHANT-CANDIDATES tier=\(tier) \(cost.line)"
        print(line)
        Attachment.record(line + "\n", named: "merchant-candidates-\(tier).txt")
    }

    // MARK: - 量具（三档）

    #if DEBUG
    #endif

    @Test("B 档：20 000 行 / 40 家 —— 分段计时，三份输出逐项相等",
          .enabled(if: MerchantCandidatesPerfGate.enabled, "量具：设 PAYLOG_PERF=1 才跑"))
    func tierBTwentyThousandForty() throws {
        let manager = try makeManager("B")
        try seed(manager, rows: 20_000, merchants: Self.fortyMerchants, seed: 0xB0B0)
        let (cost, production, oldSorted, keyedSorted) = measure(manager, reps: 2)
        report("B", cost)
        #expect(cost.rows == 20_000)
        #expect(cost.distinct == Self.fortyMerchants.count)
        #expect(production == oldSorted)
        #expect(production == keyedSorted)
    }

    @Test("C 档：20 000 行 / 2 000 家 —— 分段计时，三份输出逐项相等",
          .enabled(if: MerchantCandidatesPerfGate.enabled, "量具：设 PAYLOG_PERF=1 才跑"))
    func tierCTwentyThousandTwoThousand() throws {
        let manager = try makeManager("C")
        try seed(manager, rows: 20_000, merchants: Self.twoThousandMerchants, seed: 0xC0C0)
        let (cost, production, oldSorted, keyedSorted) = measure(manager, reps: 2)
        report("C", cost)
        #expect(cost.rows == 20_000)
        #expect(cost.distinct == 2_000)
        #expect(production == oldSorted)
        #expect(production == keyedSorted)
    }

    // MARK: - 线程（黑盒：主 actor 心跳）

    /// 主 actor 上每 5 ms 醒一次的心跳；记录相邻两次醒来的最大间隔 = 主线程被同步工作卡住的最长时间。
    @MainActor
    private final class MainHeartbeat {
        private(set) var maxGap: Duration = .zero
        private(set) var beats = 0
        private var last: ContinuousClock.Instant?
        private var task: Task<Void, Never>?

        func start() {
            let clock = ContinuousClock()
            last = clock.now
            task = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(5))
                    guard let self else { return }
                    let now = clock.now
                    if let last = self.last { self.maxGap = max(self.maxGap, now - last) }
                    self.last = now
                    self.beats += 1
                }
            }
        }

        func reset() {
            maxGap = .zero
            beats = 0
            last = ContinuousClock().now
        }

        func stop() {
            task?.cancel()
            task = nil
        }
    }

    #if DEBUG  // 这条用例挂的 LedgerExtractionReadRecorder 只在 Debug 编（见 LedgerExtractionIsolationTests.swift 文件头）
    @Test("线程：主 actor 上 await extract 时，主线程只付取数那一段、去重 / 归一化 / 排序不占主线程（只量、不判红）",
          .enabled(if: MerchantCandidatesPerfGate.enabled, "量具：设 PAYLOG_PERF=1 才跑（会叫一次真模型）"))
    func extractRunsOffMainActor() async throws {
        let manager = try makeManager("thread")
        try seed(manager, rows: 20_000, merchants: Self.twoThousandMerchants, seed: 0xC0C0)
        let clock = ContinuousClock()
        // 对照一：同一本账在主线程上直接调一次生产函数（取数 + 去重 + 排序）要多久。
        let onMain = Self.ms(clock.measure { _ = LedgerQueryExtractor.merchantCandidates(manager) })
        // 对照二（N-C1 起）：抽取那一跳**设计上**留在主线程上的那一段 —— `LedgerExtractionVocabulary.read`
        // （分类 / 币种 / 活卡 / 商户原串）。心跳最长间隔应当落在它附近，而不是对照一那么长。
        let readOnMain = Self.ms(clock.measure { _ = LedgerExtractionVocabulary.read(manager, for: .query) })

        let recorder = LedgerExtractionReadRecorder()
        recorder.install()
        defer { recorder.uninstall() }
        let heartbeat = MainHeartbeat()
        heartbeat.start()
        try await Task.sleep(for: .milliseconds(50))
        heartbeat.reset()
        var threw = "no"
        let elapsed = await clock.measure {
            do {
                _ = try await LedgerQueryExtractor.extract(utterance: "这个月在星巴克花了多少钱",
                                                           manager: manager, today: "2026-10-13")
            } catch {
                threw = String(describing: type(of: error))
            }
        }
        try await Task.sleep(for: .milliseconds(20))
        heartbeat.stop()
        let reads = recorder.entries(for: ObjectIdentifier(manager.context))
        let line = "MERCHANT-CANDIDATES-THREAD rows=20000 distinct=2000 merchantCandidatesOnMain=\(Self.fmt(onMain))ms "
            + "readOnMain=\(Self.fmt(readOnMain))ms "
            + "extract=\(Self.fmt(Self.ms(elapsed)))ms maxMainGap=\(Self.fmt(Self.ms(heartbeat.maxGap)))ms "
            + "beats=\(heartbeat.beats) extractThrew=\(threw) "
            + "reads=\(reads.map(\.site.rawValue)) readsOnMainThread=\(reads.map(\.onMainThread))"
        print(line)
        Attachment.record(line + "\n", named: "merchant-candidates-thread.txt")
        // 只核对量具本身在工作（心跳真的跳过）与读库那一跳的落点；耗时结论由人对照数字下。
        #expect(heartbeat.beats > 0)
        #expect(reads.map(\.site) == [.query])
        let readsOnMainThread = reads.allSatisfy { $0.onMainThread }
        #expect(readsOnMainThread)
    }
    #endif

    // MARK: - 契约（此前零读者）

    @Test("契约：保留第一次见到的拼写、Tesco 与 Tesco Express 都留、归一化为空的跳过、按归一化键升序")
    func candidatesContract() throws {
        let manager = try makeManager("contract")
        let base = Date(timeIntervalSince1970: 1_790_000_000)
        let names = ["TESCO", "Tesco Express", "tesco", "Zara", "Ñandu", "   ", "#4521", "aldi", "ALDI"]
        for (i, name) in names.enumerated() {
            manager.context.insert(Transaction(amount: Double(i + 1), currencyCode: "GBP", merchant: name,
                                               date: base.addingTimeInterval(Double(i) * 3600)))
        }
        try manager.context.save()
        let rows = manager.rangeTransactions(from: .distantPast, to: .distantFuture)
        // 期望值从同一次取数推出来：「第一次见到」指的是 `rangeTransactions` 的返回序（取数不带排序描述）。
        var firstSpelling: [String: String] = [:]
        for row in rows {
            let name = row.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = TransactionManager.normalizeMerchant(name)
            if !name.isEmpty, !key.isEmpty, firstSpelling[key] == nil { firstSpelling[key] = name }
        }
        let want = firstSpelling.keys.sorted().map { firstSpelling[$0] ?? "" }
        let got = LedgerQueryExtractor.merchantCandidates(manager)
        #expect(got == want)
        #expect(Set(got.map(TransactionManager.normalizeMerchant)) == ["tesco", "tesco express", "zara", "nandu", "aldi"])
        #expect(got.count == 5)
        #expect(got.map(TransactionManager.normalizeMerchant) == ["aldi", "nandu", "tesco", "tesco express", "zara"])
    }

    // MARK: - 3 万字长输入

    /// 默认只用 40 家名单跑一趟（单独跑约 2.3 s，钉住「先验都在、落 total/thisPeriod」）；
    /// `PAYLOG_PERF=1` 时再加 2 000 家名单、各取两趟最小值。
    @Test("长输入：30 043 字 —— 两个先验都在（extract 不往外抛的条件）、resolve 落 total/thisPeriod，量 resolve 耗时")
    func longInputPriorsAndCost() throws {
        let utterance = String(repeating: "这个月在星巴克花了多少钱，", count: 2311)
        #expect(utterance.count == 30_043)
        #expect(LedgerQueryRules.aggregatePrior(utterance) != nil)
        #expect(LedgerQueryRules.periodPrior(utterance) != nil)
        let categories = ["餐饮", "交通", "购物", "日用", "订阅"]
        let clock = ContinuousClock()
        var lines: [String] = []
        let lists = MerchantCandidatesPerfGate.enabled
            ? [("40", Self.fortyMerchants), ("2000", Self.twoThousandMerchants)]
            : [("40", Self.fortyMerchants)]
        let reps = MerchantCandidatesPerfGate.enabled ? 2 : 1
        for (label, merchants) in lists {
            var query = LedgerQuery()
            var best = Double.infinity
            for _ in 0 ..< reps {
                best = min(best, Self.ms(clock.measure {
                    query = LedgerQueryRules.resolve(utterance: utterance, raw: [:], categories: categories,
                                                     currencies: ["GBP"], merchants: merchants)
                }))
            }
            #expect(query.aggregate == .total)
            #expect(query.period == .thisPeriod)
            lines.append("LONG-INPUT chars=\(utterance.count) merchants=\(label) resolve=\(Self.fmt(best))ms "
                         + "aggregate=\(query.aggregate.rawValue) period=\(query.period.rawValue) merchant=\(query.merchant ?? "nil")")
        }
        for line in lines { print(line) }
        Attachment.record(lines.joined(separator: "\n") + "\n", named: "long-input.txt")
    }
}
