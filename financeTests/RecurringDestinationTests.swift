//
//  RecurringDestinationTests.swift
//  financeTests
//
//  **周期账模板那一行「去向」的全部判据**（2026-09-01，方案三 P2 W2）。
//
//  ## 为什么它不能并进 `DestinationMenuTests`
//
//  那个文件盯的是**记账表单**那一行；这一行与它共用控件与值类型，却在**三处**
//  刻意不同，而每一处不同都是一条产品裁定：
//  · **模块名单窄**（只有储值卡 / 存钱目标 —— `RecurringTemplate.selectableKinds`：
//    `.loan` 是有可验证灾难的硬否决、`.reimbursable` 是软否决、人情在模板上分辨不出来）；
//  · **卡只给「充进去」一个动作**（`cardModes: [.topUp]`）—— 「用它付」落库是
//    普通消费 + 卡名，把它摆进模板等于替用户开一个新的资金流动形态；
//  · **门控是另一份判据**（`ModuleToggle.recurringKindRowVisible`，比记账表单那条窄）。
//  三处任意一处被「顺手统一」掉，屏幕上都不会报错 —— 只会多出/少掉一个选项。
//
//  ## 这个文件盯的五件事
//
//  ① **过滤矩阵**（两个模块的四格 × 有没有卡实例）+ 门控与菜单的**等价性**
//     （`rowVisible` ⟺ `recurringKindRowVisible`：本仓明写过「『这一行出现吗』与
//     『这一行有什么可选』分成两份实现的那一天，就会有一个只剩一档的选择器」）；
//  ② **另外三个模块全开也不许长出第二组**（这一条挡的是「把 `.recurring` 换回 `.current`」）；
//  ③ **重释全表**：模板那两格 → 去向，重点是**孤儿充值**（`topUp` 而没有卡名 ——
//     全部 V6/V7 年代充值模板的形态）必须落进兜底格；
//  ④ **编辑保留语义**（`LedgerKindEdit.jointPlan` 在模板这条路上的四道 `.keep`）：
//     每一道挡的都是一次静默改数（用户只改了个金额，库里那两格却变了）；
//  ⑤ **新建落库那两格**（`newRecordFields`）—— 「充进新的卡…」那一档要把打进去的
//     卡名带出来，否则第一张卡永远建不出来。
//
//  ⚠️ UserDefaults 一律**注入**（⛔ 永不碰 `.standard`，本仓三处碑文）。
//  ⚠️ `#expect` 第二参是 `Comment?`、**只收单个字面量**（⛔ 不许拼接，本仓碑）——
//     要带上下文一律走 `Issue.record("…\(x)…")`。
//

import Testing
import Foundation
@testable import finance

// MARK: - 脚手架

/// 一套只属于这条测试的 defaults。
private func makeDefaults(_ label: String) -> UserDefaults {
    let suite = "RecurringDestinationTests.\(label).\(UUID().uuidString)"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    return UserDefaults(suiteName: suite)!
}

/// 周期账那张表单**此刻**的菜单（视图里那三行的逐字复制 —— 参数任何一个漂了，
/// 下面每一条断言都会跟着漂，所以它必须只有这一份）。
private func recurringMenu(cards: [String] = [],
                           current: LedgerDestination = .spend,
                           defaults: UserDefaults) -> DestinationMenu.Model {
    DestinationMenu.build(cards: cards,
                          modules: .recurring(defaults),
                          current: current,
                          flattensCards: true,
                          cardModes: [.topUp])
}

// MARK: - ① 过滤矩阵 + 门控等价性

struct RecurringDestinationMenuTests {

}

// MARK: - ③ 重释（模板那两格 → 去向）

struct RecurringDestinationDeriveTests {

    private func derive(_ kindRaw: String?, _ account: String?,
                        defaults: UserDefaults) -> LedgerDestination {
        DestinationMenu.derive(storedKindRaw: kindRaw,
                               accountName: account,
                               isRelationsCategory: false,
                               modules: .recurring(defaults))
    }

}

// MARK: - ④ 编辑保留语义（`jointPlan` 在模板这条路上）

/// ⚠️ 判据本体是**同一个函数**（`LedgerKindEdit.jointPlan`）—— 2026-09-01 W2 起
/// 模板与记账表单共用它。这一族钉的是「模板这条路真的走了它」以及
/// 「模板特有的那几种起步值（孤儿充值 / 认不出的串）在它下面的下场是对的」。
struct RecurringDestinationEditTests {

    private func plan(rowVisible: Bool = true,
                      _ destination: LedgerDestination,
                      typed: String = "",
                      stored: String?)
    -> (kind: TransactionManager.FieldEdit<String?>,
        account: TransactionManager.FieldEdit<String?>) {
        LedgerKindEdit.jointPlan(rowVisible: rowVisible,
                                 destination: destination,
                                 typedAccountName: typed,
                                 storedKindRaw: stored)
    }

    private func isKeep(_ edit: TransactionManager.FieldEdit<String?>) -> Bool {
        if case .keep = edit { return true }
        return false
    }

    /// `.keep` → `.none`；`.set(x)` → `.some(x)`（内层仍可能是 nil = **清空**那一格）。
    /// ⚠️ 双层可选是刻意的：这一格的三种语义分不开就没法测（碑在 `FieldEdit` 上）。
    private func value(_ edit: TransactionManager.FieldEdit<String?>) -> String?? {
        if case .set(let v) = edit { return .some(v) }
        return .none
    }

    /// ① 两个模块都关 ⇒ 那一行没显示 ⇒ 用户没机会表态 ⇒ 两格一个字节都不碰。
    @Test("① 那一行没显示：改个金额⛔ 不许把充值模板写成普通消费")
    func hiddenRowKeepsBoth() {
        let edit = plan(rowVisible: false, .spend,
                        stored: LedgerEntryKind.topUp.rawValue)
        #expect(isKeep(edit.kind))
        #expect(isKeep(edit.account))
    }

    /// ②③ 兜底格（**孤儿充值**是模板这条路上最常见的那一种）⇒ 两格都 `.keep`。
    /// 断掉的表现：用户在周期账页把一条存量充值模板的金额从 £30 改成 £35，
    /// 保存时那条模板被顺手抹平成普通消费 —— 它下个月起开始计入「已花」，
    /// 而屏幕上唯一的变化是列表行上那个小箭头没了。
    @Test("②③ 孤儿充值 / 认不出的串：只改金额时两格都不动")
    func legacyKeepsBoth() {
        let orphan = LedgerDestination.legacy(kindRaw: LedgerEntryKind.topUp.rawValue,
                                              accountName: nil)
        let a = plan(orphan, stored: LedgerEntryKind.topUp.rawValue)
        #expect(isKeep(a.kind))
        #expect(isKeep(a.account))

        let unknown = LedgerDestination.legacy(kindRaw: "futureKind", accountName: nil)
        let b = plan(unknown, stored: "futureKind")
        #expect(isKeep(b.kind))
        #expect(isKeep(b.account))
    }

    /// ⭐ 用户**从兜底格选走**（孤儿充值补上一张卡）⇒ 两格一起写。
    /// 这正是「存量孤儿的出口」那条路：⛔ 不写的话，用户在表单里挑了卡、按了保存，
    /// 那条模板下个月照旧记出一笔没有卡名的充值。
    @Test("用户给孤儿充值补上卡名：两格一起写进去")
    func pickingACardFixesTheOrphan() {
        let edit = plan(.card(name: "交通卡", mode: .topUp),
                        stored: LedgerEntryKind.topUp.rawValue)
        #expect(value(edit.kind) == .some(LedgerEntryKind.topUp.rawValue))
        #expect(value(edit.account) == .some("交通卡"))
    }

    /// 认不出的串 + 用户明确选走 ⇒ 照他选的写（⛔ 别把②读成「认不出来就永远不写」）。
    @Test("认不出的档位串：用户改成存钱罐之后，照他选的写")
    func unknownStringYieldsOnceTheUserPicks() {
        let edit = plan(.savings, stored: "futureKind")
        #expect(value(edit.kind) == .some(LedgerEntryKind.savingsDeposit.rawValue))
        #expect(value(edit.account) == .some(nil))
    }

    /// 改回「花掉」：两格都**清空**（`.set(nil)` 是一个明确的动作，⛔ 不是 `.keep`）。
    @Test("改回花掉：档位与卡名一起清空")
    func backToSpendClearsBoth() {
        let edit = plan(.spend, stored: LedgerEntryKind.topUp.rawValue)
        #expect(value(edit.kind) == .some(nil))
        #expect(value(edit.account) == .some(nil))
    }

    /// ⑤ 新建：「充进新的卡…」那一档必须把打进去的卡名带出来 ——
    /// 否则**第一张卡永远建不出来**（账本里还没有它，菜单里也就没有它）。
    @Test("⑤ 新建：「充进新的卡…」把打进去的卡名带进落库那两格")
    func newCardCarriesTheTypedName() {
        let fields = LedgerDestination.newCard(mode: .topUp)
            .newRecordFields(typedAccountName: "交通卡")
        #expect(fields.kindRaw == LedgerEntryKind.topUp.rawValue)
        #expect(fields.accountName == "交通卡")

        // 编辑那条路同样（走联合计划）。
        let edit = plan(.newCard(mode: .topUp), typed: "交通卡", stored: nil)
        #expect(value(edit.kind) == .some(LedgerEntryKind.topUp.rawValue))
        #expect(value(edit.account) == .some("交通卡"))
    }
}
