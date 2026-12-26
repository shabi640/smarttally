//
//  KeeperRestoreElsewhereTests.swift
//  financeTests · v7 掌柜（文110）
//
//  没联网时问「恢复备份 / 导入备份」：掌柜回的是恢复页的去处（设置 · 从备份恢复），不再回「导出在设置 · 导出 / 备份」。
//  走的是没联网时真的那条路：`KeeperEngine.handle` → `resolve` → 规则层路由 `.configure` → `configureReply`
//  → `AssistantCapabilityMatcher.options`（认出 `importLedger`）→ `KeeperRules.elsewhere(forCapability:)` → `KeeperCopy.elsewhere`。
//  认词：原来的几种在 `AssistantRouter`（不归这一批改）；2026-12-15 起「还原备份」「怎么恢复备份」这类由掌柜自己那层认（`KeeperRules.asksToRestoreBackup`）。
//  这里钉归类和回话，说「导出 / 报税」的照旧回导出那句、两边不串。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial)
@MainActor
struct KeeperRestoreElsewhereTests {

    private let restoreZh = "恢复备份在设置 · 从备份恢复。"
    private let restoreEn = "Restore a backup in Settings · Restore from backup."
    private let exportZh = "导出在设置 · 导出 / 备份；报税的小票在账本 · 鞋盒。"
    private let exportEn = "Export is under Settings · Export / backup; tax receipts are in Ledger · Shoebox."

    // MARK: - 归类与回话（不走引擎）

    @Test func importLedgerHasItsOwnPlaceAndExportStaysOnExport() {
        #expect(KeeperRules.elsewhere(forCapability: "importLedger") == .restore)
        #expect(KeeperRules.elsewhere(forCapability: "exportLedger") == .export)
        #expect(KeeperRules.elsewhere(forCapability: "exportTaxYear") == .export)
        // 两个去处不是同一个，回话也不是同一句。
        #expect(KeeperRules.Elsewhere.restore != KeeperRules.Elsewhere.export)
        #expect(KeeperCopy.elsewhere(.restore, "zh-Hans") != KeeperCopy.elsewhere(.export, "zh-Hans"))
    }

    @Test func restoreLineIsTheApprovedOneInBothLanguages() {
        #expect(KeeperCopy.elsewhere(.restore, "zh-Hans") == restoreZh)
        #expect(KeeperCopy.elsewhere(.restore, "en") == restoreEn)
    }

    @Test func exportLineIsUnchangedInBothLanguages() {
        #expect(KeeperCopy.elsewhere(.export, "zh-Hans") == exportZh)
        #expect(KeeperCopy.elsewhere(.export, "en") == exportEn)
    }

    // MARK: - 没联网时一句话走到哪（引擎）

    /// 题 450 A（2026-12-15）：「还原备份」「把备份还原一下」「怎么恢复备份」「怎么导入备份」也回恢复页那一句（掌柜自己那层认，`KeeperRules.asksToRestoreBackup`）。
    @Test(arguments: ["恢复备份", "导入备份", "把备份导进来", "我想导入备份",
                      "还原备份", "把备份还原一下", "怎么恢复备份", "怎么导入备份", "备份怎么还原", "我想还原一下备份"])
    func chineseRestorePhrasesGetTheRestorePointer(_ said: String) async throws {
        let w = try KeeperWorld()
        let out = await w.say(said)
        let line = out.sayText
        #expect(line == restoreZh)
        #expect(line != exportZh)
    }

    /// 英文「import a backup」「restore my backup」命中两条能力（importLedger + exportLedger：`backup` 是导出那一族的宽词）：
    /// 说的是导入 ⇒ 恢复那一句，不等模型挑（没模型时原来会落「设置在掌柜页右上角的齿轮里」）。
    @Test(arguments: ["restore my backup", "import a backup", "import my backup", "restore from backup", "bring my backup back",
                      "how do I restore a backup", "how to import a backup", "recover my backup"])
    func englishRestorePhrasesGetTheRestorePointer(_ said: String) async throws {
        let w = try KeeperWorld(lang: "en")
        let out = await w.say(said)
        let line = out.sayText
        #expect(line == restoreEn)
        #expect(line != exportEn)
    }

    /// 认词只认「备份 + 恢复动词」：说了导出的、带金额的记账句、单说「还原 / 恢复」的都不算（别让「还原」误伤记账句）。
    @Test func restorePhraseJudgeDoesNotStealOtherSentences() {
        for said in ["还原备份", "把备份还原一下", "怎么恢复备份", "怎么导入备份", "how do I restore a backup", "import a backup"] {
            #expect(KeeperRules.asksToRestoreBackup(said), "\(said)")
        }
        for said in ["导出备份", "备份一下", "把备份导出来", "导出备份再导入", "export my backup", "back up my ledger",
                     "还原 50 块的药费", "恢复默认", "还原这一笔", "restore 20 pounds to Sam", "备份盘 120", "restore my default settings"] {
            #expect(!KeeperRules.asksToRestoreBackup(said), "\(said)")
        }
    }

    @Test func candidatesThatPointToTheSamePlaceKeepTheirPlace() {
        #expect(KeeperRules.elsewhere(forCandidates: ["importLedger"], text: "导入备份") == .restore)
        #expect(KeeperRules.elsewhere(forCandidates: ["exportLedger", "exportTaxYear"], text: "导出报税用的小票") == .export)
        #expect(KeeperRules.elsewhere(forCandidates: ["recurringAdd", "recurringUpdate"], text: "每月房租 800") == .bills)
        // 说不清的混合照旧交模型挑；空 / 不指路的能力 ⇒ nil。
        #expect(KeeperRules.elsewhere(forCandidates: ["exportLedger", "monthPeriodSet"], text: "导出") == nil)
        #expect(KeeperRules.elsewhere(forCandidates: ["importLedger", "exportTaxYear"], text: "导入") == nil)
        #expect(KeeperRules.elsewhere(forCandidates: ["savingsGoalSet", "homeCurrencySet"], text: "存钱") == nil)
        #expect(KeeperRules.elsewhere(forCandidates: [], text: "") == nil)
        #expect(KeeperRules.elsewhere(forCandidates: ["budgetSet"], text: "预算") == nil)
    }

    /// 导入 + 导出一起命中：句子里说了「导出」或英文单词 export ⇒ 导出；没说 ⇒ 导入（恢复）。顺序不影响结果。
    @Test func importPlusExportLooksAtTheSentence() {
        let both = ["importLedger", "exportLedger"]
        for text in ["把备份导出来", "把备份导出一份发给自己", "导出备份再导入", "export my backup, then import it", "Export the backup", "EXPORT backup"] {
            #expect(KeeperRules.elsewhere(forCandidates: both, text: text) == .export)
            #expect(KeeperRules.elsewhere(forCandidates: both.reversed(), text: text) == .export)
        }
        for text in ["restore my backup", "import a backup", "import my backup", "restore from backup", "bring my backup back", "把备份导进来", "我想导入备份"] {
            #expect(KeeperRules.elsewhere(forCandidates: both, text: text) == .restore)
            #expect(KeeperRules.elsewhere(forCandidates: both.reversed(), text: text) == .restore)
        }
        // 按词：exports / exporter 不算 export。
        #expect(!KeeperRules.saysExport("restore my exporter backup"))
        #expect(!KeeperRules.saysExport("bring my exports back"))
        #expect(KeeperRules.saysExport("export"))
        #expect(KeeperRules.saysExport("导出"))
        #expect(!KeeperRules.saysExport("导入备份"))
    }

    @Test(arguments: ["导出账本", "导出报税用的小票", "导出备份", "备份一下", "把备份导出来", "把备份导出一份发给自己", "导出备份再导入"])
    func chineseExportPhrasesStillGetTheExportPointer(_ said: String) async throws {
        let w = try KeeperWorld()
        let out = await w.say(said)
        let line = out.sayText
        #expect(line == exportZh)
        #expect(line != restoreZh)
    }

    @Test(arguments: ["export my ledger", "export my backup", "back up my ledger"])
    func englishExportPhrasesStillGetTheExportPointer(_ said: String) async throws {
        let w = try KeeperWorld(lang: "en")
        let out = await w.say(said)
        let line = out.sayText
        #expect(line == exportEn)
        #expect(line != restoreEn)
    }
}
