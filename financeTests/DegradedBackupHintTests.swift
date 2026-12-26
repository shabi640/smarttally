//
//  DegradedBackupHintTests.swift
//  financeTests
//
//  钉住降级页那句**备份指路牌**的三态判据
//  （`LedgerAutoBackup.hint(dirListing:currentName:)`，消费点是
//  `ContentView.backupHintText`）。
//
//  为什么这条必须有自动读者：降级页是数据库打不开时用户**唯一**能看到的界面，
//  而它原来**无条件**说「你最近一次的完整备份在……的 SmartTally-LatestBackup.json」。
//  那句话在两种真实情况下是假的：
//    ① 从旧版升级上来、第一次成功落库之前数据库就打不开 —— 降级态**永不补写**备份
//       （`LedgerAutoBackup.write` 的第一条守卫），盘上躺着的是改名前那份
//       `PayLog-LatestBackup.json`。灾难现场的指路牌指向空处，而能救命的那份就在旁边；
//    ② 全新安装首启即降级 —— 盘上一份备份都没有，整句话都是假的。
//  这一半在改名之前就成立（那时印的是旧名，同样不存在）；改名只是造出了最坏的那个实例。
//
//  ⚠️ **本组一律写字面量、⛔ 不用 `LedgerAutoBackup.fileName` 插值** ——
//     理由同 `LedgerAutoBackupTests.swift` 里 `LedgerBackupFileNameTests` 那块碑：
//     拿常量去拼期望值意味着常量改错时实现和断言一起错，测试照样绿。
//     判据要钉的恰恰是「哪个名字算数」，只能反过来写死期望值。
//  ⚠️ 纯函数测试：一个字节都不碰磁盘，也不碰 `UserDefaults`。
//

import Testing
import Foundation
@testable import finance

@Suite("降级页备份指路牌 · 三态判据")
struct DegradedBackupHintTests {

    /// 当前那个名字（与 `LedgerAutoBackup.fileName` 逐字同形，⛔ 刻意不插值）。
    private let currentName = "SmartTally-LatestBackup.json"
    /// 改名前那个名字 —— 升级上来的设备盘上真实存在的那份孤儿文件。
    private let legacyName = "PayLog-LatestBackup.json"

    @Test("盘上有当前名字 ⇒ .named（常态，说今天那句原话）")
    func currentNameWins() {
        let listing = [currentName, "SmartTally-2026-08-24.json"]
        #expect(LedgerAutoBackup.hint(dirListing: listing, currentName: currentName)
                == .named(currentName))
    }

    @Test("两个名字都在 ⇒ 仍然 .named（新名字优先，旧那份不抢话）")
    func currentNameWinsOverLegacy() {
        #expect(LedgerAutoBackup.hint(dirListing: [legacyName, currentName],
                                      currentName: currentName)
                == .named(currentName))
    }

    @Test("只有改名前那份 ⇒ .foundUnderOtherName，印的是真的列到的那个名字")
    func legacyBackupIsFoundUnderItsRealName() {
        let listing = [legacyName, "SmartTally-Tax-2026.csv"]
        #expect(LedgerAutoBackup.hint(dirListing: listing, currentName: currentName)
                == .foundUnderOtherName(legacyName))
    }

    @Test("一份备份都没有 ⇒ .none（⛔ 一个字都不许断言备份存在）")
    func emptyDirectoryClaimsNothing() {
        #expect(LedgerAutoBackup.hint(dirListing: [], currentName: currentName) == .none)
        // 目录里有别的东西、但没有任何 *-LatestBackup.json：同样是 .none。
        #expect(LedgerAutoBackup.hint(dirListing: ["SmartTally-2026-08-24.json", "readme.txt"],
                                      currentName: currentName) == .none)
    }

    @Test("认不准指哪个（两份以上孤儿）⇒ .none，而不是随便挑一个")
    func ambiguousOrphansFallBackToNone() {
        #expect(LedgerAutoBackup.hint(dirListing: [legacyName, "Foo-LatestBackup.json"],
                                      currentName: currentName) == .none)
    }

    @Test("判据只认后缀、⛔ 不认牌子（下次再改品牌名不必回来改判据）")
    func suffixIsTheOnlyCriterion() {
        // 一个谁也没见过的牌子，照样能被认成「旧版本留下的备份」。
        #expect(LedgerAutoBackup.hint(dirListing: ["Whatever-LatestBackup.json"],
                                      currentName: currentName)
                == .foundUnderOtherName("Whatever-LatestBackup.json"))
        // 后缀差一点就不算（⛔ 别放宽成 contains("LatestBackup")）。
        #expect(LedgerAutoBackup.hint(dirListing: ["PayLog-LatestBackup.json.bak"],
                                      currentName: currentName) == .none)
    }

    @Test("默认实参就是今天那个名字（生产调用点走的是这一支）")
    func defaultCurrentNameIsTheShippingOne() {
        #expect(LedgerAutoBackup.hint(dirListing: ["SmartTally-LatestBackup.json"])
                == .named("SmartTally-LatestBackup.json"))
        // 反过来：只有旧名时，默认实参下必须落到第二态。
        #expect(LedgerAutoBackup.hint(dirListing: ["PayLog-LatestBackup.json"])
                == .foundUnderOtherName("PayLog-LatestBackup.json"))
    }
}
