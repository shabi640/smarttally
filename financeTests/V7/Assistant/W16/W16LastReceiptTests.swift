//
//  W16LastReceiptTests.swift
//  financeTests · v7 AI 接口批 · 第五批 W16：「刚才那笔」落盘、当天有效（RULINGS H5-110 ⑧）+ 没联网新判据的纯函数
//
//  ⑧ 记 id 在 App 组的 UserDefaults（测试宿主里换成本进程自己的 suite，`.v7Serial` 每个用例开跑前清掉）；读的时候核：今天记的、那张还在、是主小票。
//  工具那条路的 `ref: "last"` 读同一处（`AssistantTargets.receipt`）。改前 `KeeperEngine.lastWrittenReceiptID` 只在内存里：重启就空、隔天也照认。
//  跑法：`bash scripts/v7/test.sh financeTests/W16LastReceiptTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W16LastReceiptTests {

    private func pay(_ merchant: String, _ amount: Double, _ w: KeeperWorld) throws -> UUID {
        let coffee = try #require(ShopNaming.resolve("Coffee", context: w.context))
        return try ReceiptWriter.pay(ReceiptDraft(shopID: coffee.id, merchant: merchant, amount: amount, currencyCode: "GBP",
                                                  date: KeeperWorld.now, source: ReceiptSource.manual),
                                     shop: coffee, learn: false, context: w.context, now: KeeperWorld.now).receiptID
    }

    // MARK: ⑧ 落盘

    @Test func theLastReceiptIsWrittenToDisk() throws {
        let w = try KeeperWorld()
        KeeperEngine.install()
        let id = try pay("星巴克", 4.6, w)
        #expect(KeeperLastReceipt.store.string(forKey: KeeperLastReceipt.idKey) == id.uuidString)
        #expect(KeeperLastReceipt.store.object(forKey: KeeperLastReceipt.atKey) is Date)
        // 「重启」：内存里什么都不留（`lastWrittenReceiptID` 每次现读），只靠落盘那两格也认得出。
        #expect(KeeperEngine.lastWrittenReceiptID == id)
        #expect(KeeperLastReceipt.current(context: w.context) == id)
    }

    @Test func productionStoreIsTheAppGroup() {
        // App 里落在 App 组那一份（`StreetSettings.defaults` = `UserDefaults(suiteName: "group.personal.finance")`）；测试宿主里是自己的 suite。
        #expect(KeeperLastReceipt.store !== StreetSettings.defaults)
        #expect(WidgetSnapshotStore.appGroupID == "group.personal.finance")
    }

    @Test func aSecondInstanceOfTheSameSuiteReadsIt() throws {
        // 模拟重启：同一个 suite 另开一个 UserDefaults 实例读回来。
        let name = "paylog.tests.w16-restart"
        let first = try #require(UserDefaults(suiteName: name))
        first.removePersistentDomain(forName: name)
        let saved = KeeperLastReceipt.store
        defer { KeeperLastReceipt.store = saved; first.removePersistentDomain(forName: name) }
        KeeperLastReceipt.store = first
        let id = UUID()
        KeeperLastReceipt.record(id)
        KeeperLastReceipt.store = try #require(UserDefaults(suiteName: name))
        #expect(KeeperLastReceipt.currentID() == id)
    }

    // MARK: ⑧ 当天有效 / 还在 / 是主小票

    @Test func onlyTodayCounts() throws {
        let id = UUID()
        let now = StreetClock.now()
        let cal = StreetClock.calendar
        let startOfToday = cal.startOfDay(for: now)
        KeeperLastReceipt.record(id, at: startOfToday)                                      // 今天 0:00 记的
        #expect(KeeperLastReceipt.currentID(now: now) == id)
        KeeperLastReceipt.record(id, at: startOfToday.addingTimeInterval(-1))               // 昨天 23:59:59 记的
        #expect(KeeperLastReceipt.currentID(now: now) == nil)
        #expect(KeeperEngine.lastWrittenReceiptID == nil)
        // 今天记的、到了明天 0:00 就不认。
        KeeperLastReceipt.record(id, at: now)
        let tomorrow = try #require(cal.date(byAdding: .day, value: 1, to: startOfToday))
        #expect(KeeperLastReceipt.currentID(now: tomorrow) == nil)
        #expect(KeeperLastReceipt.currentID(now: tomorrow.addingTimeInterval(-1)) == id)
    }

    @Test func aDeletedOrCompanionReceiptDoesNotCount() throws {
        let w = try KeeperWorld()
        KeeperLastReceipt.record(UUID())                                                    // 账上没有这一张
        #expect(KeeperLastReceipt.current(context: w.context) == nil)
        let all = try w.context.fetch(FetchDescriptor<Transaction>())
        let row = try #require(all.first { !KeeperEngine.isCompanionRow($0) })
        KeeperLastReceipt.record(row.id)
        #expect(KeeperLastReceipt.current(context: w.context) == row.id)
        row.source = ReceiptSource.autoSave                                                 // 变成伴行（自动存）
        #expect(KeeperLastReceipt.current(context: w.context) == nil)
    }

    @Test func yesterdaysReceiptIsNotThatLastOne() async throws {
        let w = try KeeperWorld()
        let row = try #require(try w.context.fetch(FetchDescriptor<Transaction>()).first { !KeeperEngine.isCompanionRow($0) })
        let yesterday = StreetClock.calendar.startOfDay(for: StreetClock.now()).addingTimeInterval(-60)
        KeeperLastReceipt.record(row.id, at: yesterday)
        let r = await w.engine.reply("刚才那笔改成 30", context: w.context)
        #expect(r.outcome.sayText == KeeperCopy.noLastReceipt("zh-Hans"), "\(r.outcome.shape)")
        #expect(r.outcome.sayText == "今天还没记过。你说的是哪家店的那张？")
    }

    @Test func theEngineEditsTodaysPersistedReceipt() async throws {
        // 「重启」之后（新的引擎、内存里什么都没有）：落盘的那张照样是「刚才那笔」。
        let w = try KeeperWorld()
        KeeperEngine.install()
        let id = try pay("星巴克", 4.6, w)
        let all = try w.context.fetch(FetchDescriptor<Transaction>())
        let row = try #require(all.first { $0.id == id })
        row.createdAt = (all.map(\.createdAt).max() ?? KeeperWorld.now).addingTimeInterval(60)   // 稿图夹具的记账时刻在真时钟之后（同 W1bRecentReceiptTests）
        try w.context.save()
        let fresh = KeeperEngine(model: RulesOnlyKeeperModel(), actions: SpyKeeperActions(), readiness: { true },
                                 clock: { MockupFixture.now }, lang: { "zh-Hans" })
        let r = await fresh.reply("刚才那笔改成 30", context: w.context)
        guard case .proposal(let p) = r.outcome, case .edit(let target, _) = p.kind else { Issue.record("\(r.outcome.shape)"); return }
        #expect(target == id)
    }

    // MARK: ⑧ 工具那条路的 ref: "last" 用同一处

    @Test func refLastFollowsTheSameRule() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let row = try #require(try w.context.fetch(FetchDescriptor<Transaction>()).first { !KeeperEngine.isCompanionRow($0) })
        KeeperLastReceipt.record(row.id)
        let today = AssistantTargets.receipt(["ref": "last"], ctx: w.ctx())
        #expect((try? today?.get())?.id == row.id)
        KeeperLastReceipt.record(row.id, at: StreetClock.calendar.startOfDay(for: StreetClock.now()).addingTimeInterval(-60))
        let yesterday = AssistantTargets.receipt(["ref": "last"], ctx: w.ctx())
        guard case .failure(let error)? = yesterday else { Issue.record("昨天记的不该还指得到"); return }
        #expect(error.code == .notFound)
        #expect(error.message.hasPrefix("ref: last 只指今天记下、还在账上的那张"), "\(error.message)")
        // 记下的那张删掉了：同样指不到。
        KeeperLastReceipt.record(UUID())
        guard case .failure? = AssistantTargets.receipt(["ref": "last"], ctx: w.ctx()) else { Issue.record("删掉的不该还指得到"); return }
    }

    @Test func eachTestStartsWithNothingRemembered() {
        // `.v7Serial` 每个用例开跑前清掉（上面几条都记过东西）。
        #expect(KeeperLastReceipt.currentID() == nil)
    }

    // MARK: 纯函数（① ② ③ ⑤ ⑩ 的判据）

    @Test func cardRepaymentsAndTheirLookalikes() {
        for s in ["还信用卡 2000", "还花呗 300", "还了白条 500", "还借呗 1000", "还了招行信用卡 2000", "花呗还款 300", "信用卡还了 2000",
                  "paid off my credit card 500", "Pay the credit card 300", "Credit card repayment 200", "credit card bill 450"] {
            #expect(KeeperOfflineRules.repaysACard(s), "\(s)")
        }
        for s in ["还房贷 5000", "还车贷 2000", "信用卡利息 23.5", "刷信用卡买了鞋 300", "还在用信用卡付了 30", "还小王 100",
                  "Paid £45 with my credit card at Boots", "credit card interest 15.40", "paid by credit card 30"] {
            #expect(!KeeperOfflineRules.repaysACard(s), "\(s)")
        }
    }

    @Test func itemSegments() {
        #expect(KeeperOfflineRules.segment(for: 15, in: "午饭 15，咖啡 3.5") == "午饭 15")
        #expect(KeeperOfflineRules.segment(for: 3.5, in: "午饭 15，咖啡 3.5") == "咖啡 3.5")
        #expect(KeeperOfflineRules.segment(for: 3.5, in: "Lunch 15 coffee 3.5") == "coffee 3.5")
        #expect(KeeperOfflineRules.segment(for: 12, in: "星巴克 32 和 Tesco 12") == "Tesco 12")
        #expect(KeeperOfflineRules.segment(for: 7, in: "午饭 15，咖啡 3.5") == nil)          // 说的数不在句子里
        #expect(KeeperOfflineRules.itemSegments("咖啡 3 块 5").isEmpty)                      // 一样东西
        #expect(KeeperOfflineRules.itemSegments("coffee 3 x 2").isEmpty)
        #expect(KeeperOfflineRules.itemSegments("奶茶 15 一杯").isEmpty)
    }

    @Test func yenHelpers() {
        #expect(KeeperOfflineRules.yenAmountText("拉面 ¥1180") == "1180")
        #expect(KeeperOfflineRules.yenAmountText("拉面 1,180￥") == "1,180")
        #expect(KeeperOfflineRules.yenRewritten("拉面 ¥1180", code: "JPY") == "拉面 1180 JPY")
        #expect(KeeperOfflineRules.yenRewritten("拉面 1180¥ 好吃", code: "CNY") == "拉面 1180 CNY 好吃")
        for s in ["¥ 日元", "日元", "yen", "¥ Yen", "JPY", "円"] { #expect(KeeperOfflineRules.yenAnswer(s) == "JPY", "\(s)") }
        for s in ["¥ 人民币", "人民币", "RMB", "¥ Yuan", "元", "cny"] { #expect(KeeperOfflineRules.yenAnswer(s) == "CNY", "\(s)") }
        for s in ["1200", "拉面", "日元 1200", "算了"] { #expect(KeeperOfflineRules.yenAnswer(s) == nil, "\(s)") }
    }

    @Test func moneyFromAPerson() {
        let none: () -> [String] = { [] }
        for s in ["200 from Mum", "£50 from my brother", "got 30 from Dad", "100 from the in-laws", "£20 from my mate"] {
            #expect(KeeperOfflineRules.saysMoneyFromAPerson(s, people: none), "\(s)")
        }
        #expect(KeeperOfflineRules.saysMoneyFromAPerson("£20 from Tom", people: { ["Tom"] }))
        for s in ["coffee from Starbucks 4.5", "Lunch from Pret 8", "Flowers from Mum's shop 18", "£20 from Tom", "妈妈转了 200"] {
            #expect(!KeeperOfflineRules.saysMoneyFromAPerson(s, people: none), "\(s)")
        }
    }

    @Test func bankHelpQuestionJudgement() {
        for s in ["钱庄能删掉吗？", "欠条能写备注吗？", "AA的欠条算章吗？", "删掉 AA 支出后朋友的欠条还在吗？", "Does the total include money I lent out?",
                  "钱庄招牌上的数字是什么意思？", "怎么记欠条", "Can I rename the Bank?", "删掉会收回几个章？", "金库下次自动存是什么时候",
                  "Widget showing who owes me", "Hide old goals?", "删 AA 那笔会把朋友欠我的也删掉吗？"] {
            #expect(KeeperOfflineRules.isBankHelpQuestion(s), "\(s)")
        }
        for s in ["谁还欠我钱", "我欠谁", "金库有多少", "这个月进账多少", "阿明还了吗", "Who owes me?", "Vault total?", "Income this month?",
                  "欠条", "钱庄怎么样", "Does Sam owe me anything?", "Do I owe anyone?", "阿明还欠我钱吗", "工资什么时候到", "Can you show who owes me?"] {
            #expect(!KeeperOfflineRules.isBankHelpQuestion(s), "\(s)")
        }
    }
}
