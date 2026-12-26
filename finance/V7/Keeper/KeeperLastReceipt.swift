//
//  KeeperLastReceipt.swift
//  PayLog · v7 掌柜 · 第五批 W16（RULINGS H5-110 ⑧ ⑨）
//
//  「刚才那笔」指哪一张 —— 落盘、只在当天有效。
//  · 记：`KeeperEngine.install()` 监听 `receiptWritten`，伴行（`KeeperEngine.isCompanionRow`）不记、后台自动补打的固定账单不记（⑨，见下）；
//    记下 id 和记下的那一刻（`StreetClock.now()`）到 App 组 `group.personal.finance` 的 UserDefaults（`StreetSettings.defaults` 那一份）。
//    ⇒ App 重启之后还认（⑧；改前只在内存里，重启就是空的）。
//  · 读（`current(context:)`）：记下的那一刻是今天（本地日 0:00–24:00，`StreetClock.dayKey`）；给了库就再核那张还在、是主小票（不是伴行）。
//    过了今天不认（⑧：隔天再说「刚才那笔」多半不是指昨天那张）。
//  · ⑨：后台自动打出来的固定账单（`BillsEngine.runDue` 打的）不算 ——「先问我」的账单由用户按了才打的那张（`BillsEngine.post`：50 屏「打这张」、
//    掌柜「电费 68」、工具那条路的 propose_bill post）算，那是他自己记的。分法：`runDue` 跑着的那一段里发出来的 `receiptWritten` 不记
//    （`BillsEngine.isAutoPosting`；事件只在主线程同步投递，`StreetMaintenance` 也在主线程跑 —— `StreetEvents.post` 文件头）。
//  · 单测隔离：跑在测试宿主里时不碰 App 组那一份，用一份本进程自己的 suite（第一次用时清空）；`.v7Serial` 每个用例开跑前 `resetForTests()`。
//

import Foundation
import SwiftData

@MainActor
enum KeeperLastReceipt {

    static let idKey = "v7.keeper.lastReceipt.id"
    static let atKey = "v7.keeper.lastReceipt.at"

    /// 落在哪一份 UserDefaults（App 里 = App 组那一份；测试宿主 = 本进程自己的 suite，单测还能换成自己的）。
    static var store: UserDefaults = defaultStore()

    private static func defaultStore() -> UserDefaults {
        guard isRunningTests else { return StreetSettings.defaults }
        // 隐私清单机检只认字面量 suite（见 `scripts/check-privacy-manifest.py` 断言 4），所以这里别换回变量；两处字面量逐字相同。
        let suite = UserDefaults(suiteName: "paylog.tests.keeper-last-receipt") ?? .standard
        suite.removePersistentDomain(forName: "paylog.tests.keeper-last-receipt")
        return suite
    }

    private static var isRunningTests: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["XCTestConfigurationFilePath"] != nil || env["XCTestBundlePath"] != nil
    }

    /// 记下一张（监听器调；伴行与自动补打的账单由调用方先筛掉）。
    static func record(_ id: UUID, at now: Date = StreetClock.now()) {
        store.set(id.uuidString, forKey: idKey)
        store.set(now, forKey: atKey)
    }

    /// 记下的那一张（只看 id 和日子，不读库）：今天记下的才算，过了今天 nil。
    static func currentID(now: Date = StreetClock.now()) -> UUID? {
        guard let raw = store.string(forKey: idKey), let id = UUID(uuidString: raw),
              let at = store.object(forKey: atKey) as? Date,
              StreetClock.dayKey(at) == StreetClock.dayKey(now) else { return nil }
        return id
    }

    /// 记下的那一张，再核一遍库：那张还在、是主小票（不是伴行）。
    static func current(context: ModelContext, now: Date = StreetClock.now()) -> UUID? {
        guard let id = currentID(now: now) else { return nil }
        let descriptor = FetchDescriptor<Transaction>(predicate: #Predicate { $0.id == id })
        guard let row = (try? context.fetch(descriptor))?.first, !KeeperEngine.isCompanionRow(row) else { return nil }
        return id
    }

    /// 单测用：清掉记下的那一张（`.v7Serial` 每个用例开跑前调，免得上一条测试记下的串过来）。
    static func resetForTests() {
        store.removeObject(forKey: idKey)
        store.removeObject(forKey: atKey)
    }
}
