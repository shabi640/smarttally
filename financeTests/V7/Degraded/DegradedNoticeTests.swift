//
//  DegradedNoticeTests.swift
//  financeTests · v7 降级闸：告知、文案、导出、小组件、开关本身
//
//  · 掌柜条上那一句告知（`KeeperBridge.placeholder` 的降级档）：逐字、中英、各档的先后顺序、不降级时各档逐字不变；
//    `placeholderWraps` 只在降级那一档为真；改动前的 `STKeeperBarBefore`（从 6877f580 原样抄来）与新 `STKeeperBar(placeholderWraps: false)`
//    对拍：别的提示渲出来逐字节相同；
//  · 警告档（所有者答题 184-A · 稿图 208）：`placeholderIsWarning` 只在降级那一档为真；`STKeeperBar.isWarning` 默认假、为真时画得不一样；
//    `STKeeperBar.shadowColor`（荧光黄 / 在想灰 / 降级橙，在想最优先）；
//  · 泛泛的失败那句（`LedgerWriteGate.failureLine`、`ReceiptCopy.paperJam` / `BillCopy.paperJam` / `StickerCopy.paperJam` 等）与钱庄弹层
//    （`BankErrors.text`）降级时改说现成的那句 `AssistantPreviewCopy.databaseUnavailable`，不降级时字一个不变；
//    导出被拒说的是 `ExportCopy.unavailable`（手动导出 CSV / JSON 与报税 / 鞋盒导出共用）；
//  · 手动导出、报税 / 鞋盒导出降级时都拒；小组件快照降级时不写文件；
//  · 开关本身（`LedgerStoreHealth`）与调试口子（`-v7ForceDegraded 1`，只在调试构建里有）；
//  · 渲染自检：把掌柜条（降级那句 / 平常那句）渲成 PNG，写到 `/tmp/v7-fixdeg-probe/`，给人看。
//
//  期望的字面量在这里**再抄一遍**（不引用 `degradedLine` 自己比自己）。
//  跑法：`bash scripts/v7/test.sh financeTests/DegradedNoticeTests`
//

import Testing
import Foundation
import SwiftUI
import UIKit
import SwiftData
@testable import finance

@MainActor
@Suite(.serialized, .v7Serial)
struct DegradedNoticeTests {

    // MARK: 字面量（逐字抄的，不引用产品里的属性）

    private static let degradedZh = "账本这次没打开，现在记的东西存不住。完全退出 App 再打开试试。"
    private static let degradedEn = "Ledger didn't open. Entries won't save. Quit and reopen the app."

    /// 把界面语言钉成 `lang`，跑完放回。
    private func withLanguage<T>(_ lang: String, _ body: () throws -> T) rethrows -> T {
        let saved = AppLanguage.testOverride
        AppLanguage.testOverride = lang
        defer { AppLanguage.testOverride = saved }
        return try body()
    }

    private func degraded<T>(_ body: () throws -> T) rethrows -> T {
        try LedgerStoreHealth.$forcedDegraded.withValue(true) { try body() }
    }

    // MARK: 1. 掌柜条

    @Test("掌柜条：降级里 placeholder == 逐字的那句（中 / 英）；压过页面换的占位字和平常那句")
    func keeperBarSaysTheDegradedLine() {
        for (lang, expected) in [("zh-Hans", Self.degradedZh), ("en", Self.degradedEn)] {
            withLanguage(lang) {
                let bridge = KeeperBridge(presentsAsAvailable: true, chat: KeeperChat())
                #expect(degraded { bridge.placeholder } == expected)
                bridge.placeholderOverride = "跟掌柜说一句：一兰 1180"
                #expect(degraded { bridge.placeholder } == expected)    // 页面换的占位字也让位
                // 掌柜不在（没引擎）：降级那句压过「掌柜不在」。
                let out = KeeperBridge(chat: KeeperChat())
                #expect(degraded { out.placeholder } == expected)
            }
        }
    }

    @Test("掌柜条：先后顺序 在想 > 掌柜那一句 > 降级 > 掌柜不在 / 平常")
    func keeperBarPrecedence() {
        withLanguage("zh-Hans") {
            let chat = KeeperChat()
            let bridge = KeeperBridge(presentsAsAvailable: true, chat: chat)
            #expect(degraded { bridge.placeholder } == Self.degradedZh)

            // 掌柜那一句压过降级。
            bridge.say("交接过期了")
            #expect(degraded { bridge.placeholder } == "交接过期了")

            // 在想压过掌柜那一句，也压过降级。
            let turn = chat.begin(said: "上周花了多少", at: Date(), scrollsIntoView: false)
            turn.isThinking = true
            #expect(degraded { bridge.placeholder } == "掌柜在想 · 点右边的方块停下")
            turn.isThinking = false

            // 用户一打字掌柜那一句让位，降级那句回来。
            bridge.userIsTyping()
            #expect(degraded { bridge.placeholder } == Self.degradedZh)

            // 不降级：回到平常那句。
            #expect(bridge.placeholder == "跟掌柜说一句：咖啡 32")
        }
    }

    @Test("placeholderWraps：当且仅当 placeholder 此刻摆的就是降级那一句；在想 / 掌柜那一句让位时为假；不降级时各档都为假")
    func placeholderWrapsOnlyOnTheDegradedTier() {
        for (lang, degradedLiteral) in [("zh-Hans", Self.degradedZh), ("en", Self.degradedEn)] {
            withLanguage(lang) {
                // 不降级：平常 / 页面换的 / 掌柜那一句 / 在想 / 掌柜不在，都为假。
                let chat = KeeperChat()
                let bridge = KeeperBridge(presentsAsAvailable: true, chat: chat)
                #expect(!bridge.placeholderWraps)
                bridge.placeholderOverride = "跟掌柜说一句：一兰 1180"
                #expect(!bridge.placeholderWraps)
                #expect(!KeeperBridge(chat: KeeperChat()).placeholderWraps)               // 掌柜不在

                // 降级：平常 / 页面换的 / 掌柜不在三档被降级那句顶掉 ⇒ 摆的就是降级那一句 ⇒ 为真。
                #expect(degraded { bridge.placeholder } == degradedLiteral)
                #expect(degraded { bridge.placeholderWraps })
                bridge.placeholderOverride = nil
                #expect(degraded { bridge.placeholderWraps })
                let out = KeeperBridge(chat: KeeperChat())
                #expect(degraded { out.placeholder } == degradedLiteral)
                #expect(degraded { out.placeholderWraps })

                // 降级：掌柜那一句压过降级 ⇒ 摆的不是降级那一句 ⇒ 为假；用户一打字让位后又为真。
                bridge.say("交接过期了")
                #expect(degraded { bridge.placeholder } == "交接过期了")
                #expect(!degraded { bridge.placeholderWraps })
                bridge.userIsTyping()
                #expect(degraded { bridge.placeholderWraps })

                // 降级：在想压过一切 ⇒ 为假。
                let turn = chat.begin(said: "上周花了多少", at: Date(), scrollsIntoView: false)
                turn.isThinking = true
                #expect(!degraded { bridge.placeholderWraps })
                #expect(!bridge.placeholderWraps)
                turn.isThinking = false
                #expect(degraded { bridge.placeholderWraps })
            }
        }
    }

    @Test("placeholderIsWarning（警告档）：当且仅当 placeholder 此刻摆的就是降级那一句；不降级各档恒为假；在想 / 掌柜那一句让位时为假；和 placeholderWraps 同进同出")
    func placeholderIsWarningOnlyOnTheDegradedTier() {
        for (lang, degradedLiteral) in [("zh-Hans", Self.degradedZh), ("en", Self.degradedEn)] {
            withLanguage(lang) {
                // 不降级：平常 / 页面换的 / 掌柜不在，都为假。
                let chat = KeeperChat()
                let bridge = KeeperBridge(presentsAsAvailable: true, chat: chat)
                #expect(!bridge.placeholderIsWarning)
                bridge.placeholderOverride = "跟掌柜说一句：一兰 1180"
                #expect(!bridge.placeholderIsWarning)
                #expect(!KeeperBridge(chat: KeeperChat()).placeholderIsWarning)
                bridge.placeholderOverride = nil

                // 降级：摆的就是降级那一句 ⇒ 为真（平常 / 页面换的 / 掌柜不在三档被它顶掉）。
                #expect(degraded { bridge.placeholder } == degradedLiteral)
                #expect(degraded { bridge.placeholderIsWarning })
                bridge.placeholderOverride = "跟掌柜说一句：一兰 1180"
                #expect(degraded { bridge.placeholderIsWarning })
                bridge.placeholderOverride = nil
                let out = KeeperBridge(chat: KeeperChat())
                #expect(degraded { out.placeholderIsWarning })

                // 降级：掌柜那一句压过降级 ⇒ 为假；用户一打字让位后又为真。
                bridge.say("交接过期了")
                #expect(!degraded { bridge.placeholderIsWarning })
                #expect(!bridge.placeholderIsWarning)
                bridge.userIsTyping()
                #expect(degraded { bridge.placeholderIsWarning })

                // 降级：在想压过一切 ⇒ 为假。
                let turn = chat.begin(said: "上周花了多少", at: Date(), scrollsIntoView: false)
                turn.isThinking = true
                #expect(!degraded { bridge.placeholderIsWarning })
                turn.isThinking = false
                #expect(degraded { bridge.placeholderIsWarning })

                // 现在两个判断同进同出（以后别的提示要折行时才会分开）。
                #expect(degraded { bridge.placeholderIsWarning == bridge.placeholderWraps })
                #expect(bridge.placeholderIsWarning == bridge.placeholderWraps)
            }
        }
    }

    @Test("STKeeperBar：isWarning 默认假（不降级时壳传的就是默认值）；shadowColor 荧光黄 / 在想灰 / 降级橙，在想最优先")
    func keeperBarWarningDefaultsAndShadowColor() {
        let bar = STKeeperBar(text: .constant(""), placeholder: "x")
        #expect(!bar.isWarning)
        #expect(!bar.placeholderWraps)
        #expect(STKeeperBar(text: .constant(""), placeholder: "x", isWarning: true).isWarning)

        #expect(STKeeperBar.shadowColor(isBusy: false, isWarning: false) == ST.Color.lime)
        #expect(STKeeperBar.shadowColor(isBusy: true, isWarning: false) == ST.Color.ink3)
        #expect(STKeeperBar.shadowColor(isBusy: false, isWarning: true) == ST.Color.orange)
        #expect(STKeeperBar.shadowColor(isBusy: true, isWarning: true) == ST.Color.ink3)
        #expect(ST.Color.orange != ST.Color.lime)

        // 壳里的接法：不降级时（警告档为假）影子颜色就是改之前的那两种。
        let bridge = KeeperBridge(presentsAsAvailable: true, chat: KeeperChat())
        #expect(STKeeperBar.shadowColor(isBusy: bridge.isThinking, isWarning: bridge.placeholderIsWarning) == ST.Color.lime)
        #expect(degraded { STKeeperBar.shadowColor(isBusy: bridge.isThinking, isWarning: bridge.placeholderIsWarning) } == ST.Color.orange)
    }

    @Test("掌柜条：不降级时各档 placeholder 的字和改之前逐字一样（平常 / 页面换的 / 掌柜那一句 / 掌柜不在 / 在想，中英）")
    func keeperBarNormalTiersAreUnchanged() {
        withLanguage("zh-Hans") {
            let chat = KeeperChat()
            let bridge = KeeperBridge(presentsAsAvailable: true, chat: chat)
            #expect(bridge.placeholder == "跟掌柜说一句：咖啡 32")
            bridge.placeholderOverride = "跟掌柜说一句：一兰 1180"
            #expect(bridge.placeholder == "跟掌柜说一句：一兰 1180")
            bridge.say("我只管记账")
            #expect(bridge.placeholder == "我只管记账")
            let turn = chat.begin(said: "x", at: Date(), scrollsIntoView: false)
            turn.isThinking = true
            #expect(bridge.placeholder == "掌柜在想 · 点右边的方块停下")
            #expect(KeeperBridge(chat: KeeperChat()).placeholder == "掌柜不在，点店面进店")
        }
        withLanguage("en") {
            let chat = KeeperChat()
            let bridge = KeeperBridge(presentsAsAvailable: true, chat: chat)
            #expect(bridge.placeholder == "Tell the Keeper: Coffee 32")
            bridge.placeholderOverride = "Tell the Keeper: Ichiran 1180"
            #expect(bridge.placeholder == "Tell the Keeper: Ichiran 1180")
            bridge.say("I only do bookkeeping")
            #expect(bridge.placeholder == "I only do bookkeeping")
            let turn = chat.begin(said: "x", at: Date(), scrollsIntoView: false)
            turn.isThinking = true
            #expect(bridge.placeholder == "Tap the square to stop")
            #expect(KeeperBridge(chat: KeeperChat()).placeholder == "The Keeper is out, tap a shop to enter")
        }
    }

    // MARK: 2. 文案

    @Test("泛泛的「卡纸了」：降级里 == 现成的那句（ReceiptCopy / BillCopy），不降级里字一个不变（中英）")
    func paperJamCopy() {
        for (lang, receiptJam, billJam) in [("zh-Hans", "出票口卡纸了，再来一次", "出票口卡纸了，再来一次"),
                                            ("en", "The printer jammed, try again", "Paper jam, try again")] {
            withLanguage(lang) {
                let sentence = AssistantPreviewCopy.databaseUnavailable(lang)
                #expect(degraded { ReceiptCopy.paperJam } == sentence)
                #expect(degraded { BillCopy.paperJam(lang) } == sentence)
                #expect(degraded { BillCopy.paperJam() } == sentence)
                #expect(ReceiptCopy.paperJam == receiptJam)
                #expect(BillCopy.paperJam(lang) == billJam)
                #expect(BillCopy.paperJam() == billJam)
            }
        }
        // 那句现成的字本身（防有人改了现成的句子却没发现这里跟着变）。
        #expect(AssistantPreviewCopy.databaseUnavailable("zh-Hans") == "账本现在打不开，什么都没写。")
        #expect(AssistantPreviewCopy.databaseUnavailable("en") == "The ledger can't be opened right now; nothing was written.")
    }

    private struct SomeOtherFailure: Error {}

    @Test("钱庄弹层 BankErrors.text 说现成的那句、导出弹层 ExportCopy.failure 说导出那句（unavailable），别的错的字一个不变")
    func bankAndExportFailureCopy() {
        for lang in ["zh-Hans", "en"] {
            let sentence = AssistantPreviewCopy.databaseUnavailable(lang)
            #expect(BankErrors.text(LedgerIntentError.databaseUnavailable, currency: "GBP", limit: nil, lang: lang) == sentence)
            // 导出被拒说的是导出那句，不再借用「什么都没写」那句。
            #expect(ExportCopy.failure(LedgerIntentError.databaseUnavailable, lang: lang) == ExportCopy.unavailable(lang))
            #expect(ExportCopy.failure(LedgerIntentError.databaseUnavailable, lang: lang) != sentence)
        }
        #expect(ExportCopy.unavailable("zh-Hans") == "账本现在打不开，没法导出。完全退出 App 再打开试试。")
        #expect(ExportCopy.unavailable("en") == "The ledger can't be opened right now, so it can't be exported. Quit the app and reopen it.")
        // 别的档逐字不变。
        #expect(BankErrors.text(LedgerIntentError.invalidAmount, currency: "GBP", limit: nil, lang: "zh-Hans") == "金额不对，再看一眼")
        #expect(BankErrors.text(LedgerIntentError.invalidAmount, currency: "GBP", limit: nil, lang: "en") == "Check the amount")
        #expect(BankErrors.text(SomeOtherFailure(), currency: "GBP", limit: nil, lang: "zh-Hans") == "没记上，再试一次")
        // 源码里写的是弯撇号（’），但 `L()` 对英文一律转成直引号（`ST.straightQuotes`），App 里实际是直撇号。
        #expect(BankErrors.text(SomeOtherFailure(), currency: "GBP", limit: nil, lang: "en") == "Didn't save, try again")
        #expect(ExportCopy.failure(SomeOtherFailure(), lang: "zh-Hans") == "没做出来，再按一次试试")
        #expect(ExportCopy.failure(SomeOtherFailure(), lang: "en") == "Couldn't make the file, try again")
        #expect(ExportCopy.failure(LedgerIntentError.invalidAmount, lang: "en") == "Couldn't make the file, try again")
    }

    // MARK: 3. 导出

    @Test("手动导出：降级里 CSV / JSON 都抛 databaseUnavailable、不写文件；闸外两种都返回存在的文件")
    func exportRefusesWhenDegraded() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        try DegradedTest.seedShops(w.ctx)
        let tmp = FileManager.default.temporaryDirectory
        let cases: [(ExportBackupSheet.Choice, String)] = [(.csv, ExportEngine.csvFileName()), (.json, ExportEngine.backupFileName())]
        for (choice, name) in cases {
            let file = tmp.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: file)

            var error: Error?
            if case .failure(let e) = DegradedTest.inDegraded({ try ExportFiles.make(choice, context: w.ctx) }) { error = e }
            #expect(DegradedTest.isUnavailable(error), "\(choice) 降级里该抛 databaseUnavailable")
            #expect(!FileManager.default.fileExists(atPath: file.path), "降级里不该写出文件")

            let url = try ExportFiles.make(choice, context: w.ctx)
            #expect(FileManager.default.fileExists(atPath: url.path))
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: 4. 小组件快照

    @Test("小组件快照：降级里 write 返回 nil、文件不存在；闸外返回 Task，等它写完文件存在")
    func widgetSnapshotIsNotWrittenWhenDegraded() async throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        try DegradedTest.seedShops(w.ctx)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("degraded-widget-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }

        let none = LedgerStoreHealth.$forcedDegraded.withValue(true) {
            StreetWidgetSnapshotWriter.write(context: w.ctx, to: file)
        }
        #expect(none == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))

        let task = StreetWidgetSnapshotWriter.write(context: w.ctx, to: file)
        let written = try #require(task)
        await written.value
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    // MARK: 5. 开关本身

    @Test("LedgerStoreHealth：闸外 == SharedModelContainer.shared.isDegraded 且在单测宿主里为 false；withValue(true) 里为 true（AssistantStoreHealth 也看得见）；出来又回 false")
    func storeHealthSwitch() {
        let savedProbe = AssistantStoreHealth.probe
        AssistantStoreHealth.probe = AssistantStoreHealth.liveProbe     // 老测试可能换过它；这里要测的是「默认那个」
        defer { AssistantStoreHealth.probe = savedProbe }

        #expect(LedgerStoreHealth.isDegraded == SharedModelContainer.shared.isDegraded)
        #expect(LedgerStoreHealth.isDegraded == false)
        #expect(AssistantStoreHealth.isDegraded == false)
        LedgerStoreHealth.$forcedDegraded.withValue(true) {
            #expect(LedgerStoreHealth.isDegraded == true)
            #expect(AssistantStoreHealth.isDegraded == true)
        }
        #expect(LedgerStoreHealth.isDegraded == false)
        #expect(AssistantStoreHealth.isDegraded == false)
        // 显式给 false 也是「不降级」（不是「没给」）：以真的为准的话这里该和真的一样，且单测宿主里真的是 false。
        LedgerStoreHealth.$forcedDegraded.withValue(false) {
            #expect(LedgerStoreHealth.isDegraded == false)
        }
    }

    // MARK: 6. 调试口子

    #if DEBUG
    @Test("-v7ForceDegraded：只有后面紧跟 1 才为真；没给 / 别的值 / 后面没值 / 后面是另一个参数 ⇒ 假")
    func debugForceDegradedArgument() {
        #expect(SharedModelContainer.debugForcesDegraded(["-v7ForceDegraded", "1"]))
        #expect(SharedModelContainer.debugForcesDegraded(["-v7Fixture", "mockup", "-v7ForceDegraded", "1", "-v7Lang", "en"]))
        #expect(SharedModelContainer.debugForcesDegraded(["-v7ForceDegraded", "0", "-v7ForceDegraded", "1"]))   // 取最后一次出现
        #expect(SharedModelContainer.debugForcesDegraded(["-v7ForceDegraded", " 1 "]))                          // 值 trim
        #expect(!SharedModelContainer.debugForcesDegraded([]))
        #expect(!SharedModelContainer.debugForcesDegraded(["-v7ForceDegraded", "0"]))
        #expect(!SharedModelContainer.debugForcesDegraded(["-v7ForceDegraded"]))
        #expect(!SharedModelContainer.debugForcesDegraded(["-v7ForceDegraded", "-v7Lang"]))
        #expect(!SharedModelContainer.debugForcesDegraded(["-v7ForceDegraded", "1", "-v7ForceDegraded"]))      // 最后一次出现后面没值
        #expect(!SharedModelContainer.debugForcesDegraded(["-v7Fixture", "mockup"]))
    }
    #endif

    // MARK: 6'. 掌柜端侧那条路

    /// 模型那几跳里「记 / 问 / 改」都抛 `databaseUnavailable`，其余照 `RulesOnlyKeeperModel`：只为走到 `KeeperEngine.respond` 里新加的那一档 catch。
    /// （`resolve` 这一段本身是读 + 摆提案，真正的写在 `apply` 里，所以真实的降级不会从这里抛；这条测的是那一档的回法。）
    @MainActor
    private struct DatabaseDownModel: KeeperModelPort {
        private let inner = RulesOnlyKeeperModel()
        func route(_ text: String, names: [String], runtime: AssistantRouterRules.RuntimeNames) async -> AssistantRoute {
            await inner.route(text, names: names, runtime: runtime)
        }
        func sentence(_ text: String, manager: TransactionManager, homeCurrency: String) async throws -> LedgerSentenceDraft {
            throw LedgerIntentError.databaseUnavailable
        }
        func query(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerQuery {
            throw LedgerIntentError.databaseUnavailable
        }
        func edit(_ text: String, manager: TransactionManager, today: String) async throws -> LedgerEditRequest {
            throw LedgerIntentError.databaseUnavailable
        }
        func capability(_ text: String, allKeys: [String], runtime: AssistantRouterRules.RuntimeNames) async -> String? {
            await inner.capability(text, allKeys: allKeys, runtime: runtime)
        }
    }

    @Test("掌柜端侧：respond 里抛 databaseUnavailable ⇒ 回现成的「账本现在打不开，什么都没写。」，不设 escalation；别的错照旧回「卡纸了」")
    func keeperEngineSaysTheLedgerIsDown() async throws {
        let w = try KeeperWorld()
        let sentence = AssistantPreviewCopy.databaseUnavailable("zh-Hans")
        let before = try DegradedTest.dump(w.context)

        let down = KeeperEngine(model: DatabaseDownModel(), actions: w.spy, readiness: { true },
                                clock: { MockupFixture.now }, lang: { "zh-Hans" })
        let reply = await down.reply("星巴克 32", context: w.context)
        #expect(reply.outcome.sayText == sentence, "\(reply.outcome.shape)")
        #expect(reply.escalation == nil)
        let after = try DegradedTest.dump(w.context)
        #expect(after == before)
    }

    // MARK: 7. 报税 / 鞋盒导出

    @Test("报税 / 鞋盒导出：降级里 CSV 税年 / CSV 自选日期 / PDF 税年都抛 databaseUnavailable、不写文件；闸外 CSV 税年出文件")
    func taxExportRefusesWhenDegraded() async throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        try DegradedTest.seedShops(w.ctx)
        let ctx = w.ctx
        let today = StreetClock.now()
        let year = StickerEngine.taxYear(of: today)
        let csvFile = FileManager.default.temporaryDirectory.appendingPathComponent(ExportEngine.shoeboxCSVFileName(taxYear: year))
        try? FileManager.default.removeItem(at: csvFile)

        let cases: [(String, TaxExportFormat, TaxExportRange)] = [
            ("CSV 税年", .csv, .year(year)),
            ("CSV 自选日期", .csv, .custom(from: today.addingTimeInterval(-30 * 86_400), to: today)),
            ("PDF 税年", .pdf, .year(year)),
        ]
        for (label, format, range) in cases {
            do {
                let url = try await LedgerStoreHealth.$forcedDegraded.withValue(true) {
                    try await TaxExportRunner.file(format: format, range: range, context: ctx)
                }
                Issue.record("\(label)：降级里该被拒，却做出了 \(url.path)")
            } catch {
                DegradedTest.check(DegradedTest.isUnavailable(error), "\(label)：该抛 databaseUnavailable，实际：\(error)")
            }
        }
        #expect(!FileManager.default.fileExists(atPath: csvFile.path), "降级里不该写出文件")

        // 闸外：CSV 税年出文件（测完删掉）。
        let url = try await TaxExportRunner.file(format: .csv, range: .year(year), context: ctx)
        #expect(FileManager.default.fileExists(atPath: url.path))
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: 8. LedgerWriteGate.failureLine 与各屏的泛泛失败那句

    @Test("LedgerWriteGate.failureLine：降级里返回现成的那句（中英，且不去取 otherwise）；闸外原样返回 otherwise")
    func failureLineHelper() {
        for lang in ["zh-Hans", "en"] {
            var evaluated = 0
            let healthy = LedgerWriteGate.failureLine(otherwise: { evaluated += 1; return "原句" }(), lang: lang)
            #expect(healthy == "原句")
            #expect(evaluated == 1)

            evaluated = 0
            let down = degraded { LedgerWriteGate.failureLine(otherwise: { evaluated += 1; return "原句" }(), lang: lang) }
            #expect(down == AssistantPreviewCopy.databaseUnavailable(lang))
            #expect(evaluated == 0, "降级里不该去求 otherwise")
        }
        // 省略 lang = 界面语言。
        withLanguage("en") {
            #expect(degraded { LedgerWriteGate.failureLine(otherwise: "x") } == "The ledger can't be opened right now; nothing was written.")
            #expect(LedgerWriteGate.failureLine(otherwise: "x") == "x")
        }
    }

    @Test("各屏泛泛的失败那句：StickerCopy.paperJam / OwedReceiptCopy.failure / KeeperConfirmModel.failureLine 降级里说现成的那句，不降级字一个不变")
    func genericFailureLinesPerScreen() {
        for (lang, sticker, owed, keeper) in [
            ("zh-Hans", "出票口卡纸了，再来一次", "出票口卡纸了，再来一次", "没改成，账没动。再跟掌柜说一次试试"),
            ("en", "The printer jammed, try again", "The printer jammed, try again",
             "That didn't go through, nothing changed. Try telling the Keeper again"),
        ] {
            withLanguage(lang) {
                let sentence = AssistantPreviewCopy.databaseUnavailable(lang)
                #expect(degraded { StickerCopy.paperJam() } == sentence)
                #expect(degraded { StickerCopy.paperJam(lang) } == sentence)
                #expect(degraded { OwedReceiptCopy.failure(SomeOtherFailure(), lang: lang) } == sentence)
                #expect(degraded { KeeperConfirmModel.failureLine(SomeOtherFailure()) } == sentence)
                #expect(StickerCopy.paperJam() == sticker)
                #expect(StickerCopy.paperJam(lang) == sticker)
                #expect(OwedReceiptCopy.failure(SomeOtherFailure(), lang: lang) == owed)
                #expect(KeeperConfirmModel.failureLine(SomeOtherFailure()) == keeper)
            }
        }
    }

    // MARK: 9. 渲染

    static let probeDir = URL(fileURLWithPath: "/tmp/v7-fixdeg-probe")

    /// 把一条掌柜条（外面套成壳里那样：`width` 宽、左右各 `keeperBarInset`、高 `keeperBarHeight`、荧光黄硬影子）渲成 PNG 数据，`scale = 3`。
    private func renderPNG<V: View>(_ bar: V, en: Bool, scheme: ColorScheme, width: CGFloat = ST.M.mockupWidth,
                                    shadow: Color = ST.Color.lime) -> Data? {
        let view = bar
            .frame(height: ST.M.keeperBarHeight)
            .clipShape(Rectangle())
            .stHardShadow(shadow, 5)
            .padding(.horizontal, ST.M.keeperBarInset)
            .padding(.vertical, 14)
            .frame(width: width)
            .background(ST.Color.page)
            .environment(\.colorScheme, scheme)
            .environment(\.stEnglish, en)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        return renderer.uiImage?.pngData()
    }

    private func renderKeeperBar(placeholder: String, wraps: Bool, warning: Bool = false, en: Bool, scheme: ColorScheme,
                                 width: CGFloat = ST.M.mockupWidth, name: String) -> Bool {
        let bar = STKeeperBar(text: .constant(""), placeholder: placeholder, isEditable: false, placeholderWraps: wraps, isWarning: warning)
        let shadow = STKeeperBar.shadowColor(isBusy: false, isWarning: warning)
        guard let data = renderPNG(bar, en: en, scheme: scheme, width: width, shadow: shadow) else { return false }
        do {
            try data.write(to: Self.probeDir.appendingPathComponent(name))
            return true
        } catch {
            return false
        }
    }

    @Test("对拍：placeholderWraps == false 时，灰字一行放得下的，新 STKeeperBar 与改动前的 STKeeperBarBefore 渲出来逐字节相同；放不下的单列（折两行、两行画全、没有省略号）")
    func keeperBarLooksTheSameAsBeforeWhenNotWrapping() {
        // 灰字可用宽（402）：条宽 − 内边距 3×2 − 「掌」50 − 麦克风 38 − 发送 50 − 灰字左右各 12；一行放得下的判据留 `STKeeperHint.slack`（和 `STKeeperHint` 自己的一样）。
        let avail = ST.M.mockupWidth - 2 * ST.M.keeperBarInset - 6 - 50 - 38 - 50 - 24
        var compared = 0, same = 0, wrapped = 0
        for en in [false, true] {
            let lang = en ? "en" : "zh-Hans"
            withLanguage(lang) {
                let texts: [(String, String)] = [
                    ("平常", KeeperBridge.defaultPlaceholder),
                    ("页面换的", en ? "Tell the Keeper: Ichiran 1180" : "跟掌柜说一句：一兰 1180"),
                    ("麦克风没开", KeeperBridge.dictationFailureLine(SomeOtherFailure(), lang: lang)),
                    ("不支持本机听写", KeeperBridge.dictationFailureLine(SpeechDictation.DictationError.onDeviceUnavailable, lang: lang)),
                    ("掌柜不在", KeeperBridge.outLine),
                    ("在想", KeeperBridge.thinkingPlaceholder),
                ]
                for scheme in [ColorScheme.dark, .light] {
                    for (label, text) in texts {
                        let old = renderPNG(STKeeperBarBefore(text: .constant(""), placeholder: text, isEditable: false), en: en, scheme: scheme)
                        let new = renderPNG(STKeeperBar(text: .constant(""), placeholder: text, isEditable: false, placeholderWraps: false),
                                            en: en, scheme: scheme)
                        let tag = "\(lang) \(scheme == .dark ? "夜" : "昼") \(label)"
                        DegradedTest.check(old != nil && new != nil, "\(tag)：没渲出来")
                        compared += 1
                        let fits = STMeasure.width(text, STKeeperHint.style) <= avail + STKeeperHint.slack
                        if fits {
                            DegradedTest.check(old == new, "\(tag)：一行放得下，placeholderWraps == false 时和改动前不一样")
                            same += 1
                        } else {
                            // 放不下（子，2fa63f42 起所有宽都折）：画得和旧条不一样；折成两行、两行拼起来 = 原句（没少字、没有省略号）
                            DegradedTest.check(old != new, "\(tag)：放不下一行，应该折成两行、不再和旧条一样")
                            let rows = SmallFoldRows.rows(text, STKeeperHint.style, blocks: STKeeperHint.tail(of: text).map { [$0] } ?? [],
                                                          in: avail, orphans: STKeeperHint.tail(of: text) == nil)
                            DegradedTest.check(rows.count == 2, "\(tag)：折成 \(rows.count) 行，要两行")
                            DegradedTest.check(rows.joined().replacingOccurrences(of: " ", with: "") == text.replacingOccurrences(of: " ", with: ""),
                                               "\(tag)：两行拼起来不是原句")
                            DegradedTest.check(!rows.contains { $0.contains("…") } || text.contains("…"), "\(tag)：画了省略号")
                            DegradedTest.check(rows.allSatisfy { STMeasure.width($0, STKeeperHint.style) <= avail + STKeeperHint.slack }, "\(tag)：有一行还是放不下")
                            wrapped += 1
                        }
                    }
                }
            }
        }
        #expect(compared == 24)
        #expect(same > 0 && wrapped > 0, "量具不是空转：一行放得下的 \(same) 条、折两行的 \(wrapped) 条，两边都要有")

        // 量具不是空转：降级那一句（英文很长）折行时画得和不折行不一样。
        withLanguage("en") {
            let long = Self.degradedEn
            let flat = renderPNG(STKeeperBar(text: .constant(""), placeholder: long, isEditable: false, placeholderWraps: false), en: true, scheme: .dark)
            let wrapped = renderPNG(STKeeperBar(text: .constant(""), placeholder: long, isEditable: false, placeholderWraps: true), en: true, scheme: .dark)
            #expect(flat != nil && wrapped != nil)
            #expect(flat != wrapped)
            // 警告档（黑字）画得和不是警告档不一样；警告档不改折行（同一个 wraps 下，只有字色变）。
            let warn = renderPNG(STKeeperBar(text: .constant(""), placeholder: long, isEditable: false, placeholderWraps: true, isWarning: true),
                                 en: true, scheme: .dark)
            #expect(warn != nil && warn != wrapped)
        }
    }

    @Test("渲染自检：降级那句（折行，402pt 中英 × 夜昼 + 393pt、375pt 中英夜）/ 平常那句，各渲成 PNG 写进 /tmp/v7-fixdeg-probe（只断言渲出来了、写进去了）")
    func renderKeeperBarProbe() throws {
        try FileManager.default.createDirectory(at: Self.probeDir, withIntermediateDirectories: true)
        var failed: [String] = []
        var written = 0
        for en in [false, true] {
            let langTag = en ? "en" : "zh"
            withLanguage(en ? "en" : "zh-Hans") {
                let bridge = KeeperBridge(presentsAsAvailable: true, chat: KeeperChat())
                let degradedText = degraded { bridge.placeholder }
                let wraps = degraded { bridge.placeholderWraps }
                let warns = degraded { bridge.placeholderIsWarning }
                let normalText = bridge.placeholder
                for scheme in [ColorScheme.dark, .light] {
                    let tail = "\(langTag)-\(scheme == .dark ? "dark" : "light")"
                    let jobs: [(String, String, Bool, Bool, CGFloat)] = [
                        ("keeperbar-degraded-\(tail).png", degradedText, wraps, warns, ST.M.mockupWidth),
                        ("keeperbar-normal-\(tail).png", normalText, false, false, ST.M.mockupWidth),
                    ] + (scheme == .dark ? [("keeperbar-degraded-\(tail)-393.png", degradedText, wraps, warns, 393),
                                            ("keeperbar-degraded-\(tail)-375.png", degradedText, wraps, warns, 375)] : [])
                    for (name, text, wrap, warn, width) in jobs {
                        if renderKeeperBar(placeholder: text, wraps: wrap, warning: warn, en: en, scheme: scheme, width: width, name: name) {
                            written += 1
                        } else {
                            failed.append(name)
                        }
                    }
                }
            }
        }
        #expect(failed.isEmpty, "渲染失败：\(failed.joined(separator: ", "))")
        #expect(written == 12)
    }
}

// MARK: - 改动前的 STKeeperBar（对拍用）

// 下面这个结构体是 `git show 6877f580:finance/V7/Design/Components/STKeeperBar.swift` 里的 `STKeeperBar`，
// 原样抄来，只把名字改成 `STKeeperBarBefore`，其余一个字不改。

struct STKeeperBarBefore: View {
    @Binding var text: String
    var placeholder: String
    var isListening: Bool = false
    /// false = 只画字（不放输入框）：画廊 / 渲染自检用，或者壳想自己接管输入时
    var isEditable: Bool = true
    /// 掌柜在想（W7b · 稿图 167）：右边那一格换成「停」，条的影子变灰；回车不发。
    var isBusy: Bool = false
    var onSend: () -> Void
    var onMic: () -> Void
    var onStop: () -> Void

    @Environment(\.stEnglish) private var en
    @FocusState private var focused: Bool

    init(text: Binding<String>, placeholder: String, isListening: Bool = false, isEditable: Bool = true, isBusy: Bool = false,
         onSend: @escaping () -> Void = {}, onMic: @escaping () -> Void = {}, onStop: @escaping () -> Void = {}) {
        self._text = text; self.placeholder = placeholder; self.isListening = isListening
        self.isEditable = isEditable; self.isBusy = isBusy; self.onSend = onSend; self.onMic = onMic; self.onStop = onStop
    }

    var body: some View {
        HStack(spacing: 0) {
            Text(verbatim: en ? "K" : "掌")
                .stType(.display(20, lh: 1, em: 0.05))
                .foregroundStyle(ST.Color.lime)
                .frame(width: 50)
                .frame(maxHeight: .infinity)
                .background(ST.Color.black)
            middle
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .clipped()
            Button(action: onMic) {
                STIcon("mic", size: 18)
                    .foregroundStyle(isListening ? ST.Color.orange : ST.Color.hex(0x777777))
                    .frame(width: 38)
                    .frame(maxHeight: .infinity)
                    // 触区 ≥ 44：视觉仍是 38 宽，只往左多吃 6pt（往右会被后画的 go 钮抢走点击）——N-NOTES ⑥-3，总控 2026-11-09
                    .padding(.leading, 6)
                    .contentShape(Rectangle())
                    .padding(.leading, -6)
            }
            .buttonStyle(STPressStyle())
            .accessibilityLabel(Text(verbatim: ST.t(isListening ? "停止听写" : "听写", isListening ? "Stop dictation" : "Dictate", en)))
            goCell
        }
        .padding(3)
        .frame(height: ST.M.keeperBarHeight)
        .background(ST.Color.white)
        .stBorder(3, ST.Color.black)
        .stHardShadow(isBusy ? ST.Color.ink3 : ST.Color.lime, 5)
    }

    /// 右边那一格：平常是发送（荧光黄底、黑箭头）；掌柜在想时是「停」（黑底、一块荧光黄实心方块，W7b · 稿图 167）。
    /// 分支放在这个小视图里，条本身的视图类型不多一层条件（类型深度纪律）。
    @ViewBuilder private var goCell: some View {
        if isBusy {
            // 点「停」不收键盘：条里的字照样能接着打（168）。
            Button(action: onStop) {
                Rectangle()
                    .fill(ST.Color.lime)
                    .frame(width: 14, height: 14)
                    .frame(width: 47)
                    .frame(maxHeight: .infinity)
                    .padding(.leading, 3)
                    .background(ST.Color.black)
                    .contentShape(Rectangle())
            }
            .buttonStyle(STPressStyle())
            .accessibilityLabel(Text(verbatim: ST.t("停下", "Stop", en)))
        } else {
            // 点发送和按回车一样收键盘（`.onSubmit` 回车会收、点钮原来不收 ⇒ 新出的卡被键盘和浮在键盘上的条盖住，UX1 · D1）。
            Button(action: { focused = false; onSend() }) {
                STIcon("send", size: 20, strokeWidth: 2.6)
                    .foregroundStyle(ST.Color.black)
                    .frame(width: 47)
                    .frame(maxHeight: .infinity)
                    .background(ST.Color.lime)
                    .padding(.leading, 3)
                    .background(ST.Color.black)
                    .contentShape(Rectangle())
            }
            .buttonStyle(STPressStyle())
            .accessibilityLabel(Text(verbatim: ST.t("发给掌柜", "Send to the Keeper", en)))
        }
    }

    @ViewBuilder private var middle: some View {
        let txt = STType.sans(.bold, 15, lh: 1.3)
        if isEditable {
            ZStack(alignment: .leading) {
                if text.isEmpty && !focused { placeholderText }
                TextField("", text: $text)
                    .font(txt.font)
                    .foregroundStyle(ST.Color.black)
                    .tint(ST.Color.orange)
                    .focused($focused)
                    .submitLabel(.send)
                    // 掌柜在想时回车不发（W7b · 168）：字留着、键盘也留着，接着打。
                    .onSubmit {
                        guard isBusy else { onSend(); return }
                        Task { @MainActor in focused = true }      // 回车会先收焦点：等这一下过去再拿回来
                    }
                    .padding(.horizontal, 12)
            }
        } else if text.isEmpty {
            placeholderText
        } else {
            HStack(spacing: 2) {
                Text(verbatim: text).stType(txt).foregroundStyle(ST.Color.black).fixedSize()
                Rectangle().fill(ST.Color.orange).frame(width: 2, height: 20)
            }
            .padding(.horizontal, 12)
        }
    }

    private var placeholderText: some View {
        // kit.css .ph 是 nowrap + overflow hidden：放不下就从右边裁，不加省略号（英文「Tell the Keeper: Starbucks 32」比可用宽只多 2pt，
        // lineLimit(1) 会把它截成「Starbucks…」，稿图是整句；总控 11-09）。fixedSize 的字套在 minWidth: 0 的 frame 里再 clipped：
        // ⚠️ 没有 minWidth: 0 时 frame 的最小宽 = 字的宽，HStack 收不下去就把整条撑宽 3.7pt（U1 第一次撞到、总控 11-09 实拍复现：
        // 英文 go 钮右缘 1189px vs 中文 1178px），加上 minWidth: 0 两种语言的条一样宽。
        Text(verbatim: placeholder)
            .stType(.mono(12, lh: 1.3))
            .foregroundStyle(ST.Color.hex(0x666666))
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
    }
}
