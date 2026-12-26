//
//  AASplitTests.swift
//  financeTests
//
//  模块「AA 计算器」的算术（`AASplit`，2026-08-18 轮 R-H）。
//
//  ⭐ 这个文件真正钉的只有一条不变量，其余全是它的实例：
//     **每个人那份加起来，逐个最小货币单位等于总额。**
//  这条不成立时屏幕上会出现一个「四个人 AA £10，每人 £2.50，加起来 £10.00」
//  之下悄悄少一分的账 —— 而少的那一分谁都不会发现，直到有人真的去对账。
//
//  ⚠️ 另一条同样重要、且**浮点写法结构上做不到**的：**我的那份永远 ≥ 0**。
//     反例见 `tinyTotalManyPeopleNeverGoesNegative`（£0.05 分给 10 个人）。
//
//  ⭐ 2026-08-31 添两族（用户拍板）：
//  · 「谁垫的钱」两态 —— `AASplit.myShare(payerIsMe:)` 只是从同一个等式里拿走
//    不同的一项，两条不变量在两态下都得照旧成立（`MyShare` 那组）；
//  · 欠账桥 —— `AASplitIOUBridge` 委托 `TransactionManager` 记的行必须是
//    「借出借入」页认得的形状（`AASplitIOUBridgeTests`，三判据：极性/档位/**计入支出**）。
//
//  ⚠️ 2026-09-09 用户改判（D-H 翻半边）之后桥这一族的口径变了两处，⛔ 别照旧句子读：
//  · 第三判据从「不计入支出」翻成「**计入**支出」（借出本金 = 钱出了手 = 支出）；
//  · 「留空 = 跳过」没有了 —— **N−1 份每一份都落库**，留空的那 k 格合成一行「其他人」。
//
//  ⚠️ 2026-09-12 用户又改判一次（2B）：**「借出借入」关着时「我垫」也照记**。
//     改前 `AASplitSheet.commitUse` 的门是「我垫 **且** 模块开着」，关着那一档一份都不记、
//     屏上只印一句指路。这一族今天钉它的**两半**：
//     · **判据**（`bridgeGateIsOnlyThePayer`）—— 门抽成了纯函数
//       `AASplitIOUBridge.shouldLog(payerIsMe:)`，入参只剩一个，那一条连签名一起钉；
//     · **落点**（`bridgeWritesWithTheModuleNeverTurnedOn`）—— 一本长得像「模块从没开过」
//       的账（无种子分类）里桥的落点仍与开着时**逐字同一形状**。
//     ⚠️ 还差的是**接线**（`commitUse` 真的调了那条判据）：它是视图里的一句 `if`，
//       单测够不着，⛔ 但那不是「做不到」—— UI 用例够得着（怎么做写在
//       `bridgeGateIsOnlyThePayer` 的碑上），今天**没做**。
//     ⚠️ 「无种子 ⇒ 从没开过」这个反向推不成立（见那一条头上的碑），⛔ 别把它当证据。
//     桥本身从来不读模块开关，⛔ 别为了这条改判去给桥加一个开关参数。
//
//  ⭐⭐ 2026-09-22 用户点名补的第三条不变量（读者在**两处**、有意重叠：`AASplitIOUBridgeTests`
//     末尾 `⭐ 欠账行的日期` 那个 MARK 下的两条，+ 文件末尾的 `AASplitOwedRowDateTests` 四条；
//     改日期那一格时两族都要跑）：
//     **每一行欠账都落在那笔账那一天**，⛔ 不是「现在」。改前 `AASplitSheet` 根本不知道
//     这笔账是哪天的、`logOwedShares` 于是吃下 `Date()` ⇒ 补记一顿上个月的饭时，表单那一笔
//     在上个月、K 行欠账在这个月 —— 同一次掏钱劈进两个月的合计（`loanOut` 计入支出，见上一段）。
//     ⚠️ 这一条连着钉住「**幂等守卫没被这改动关掉**」：守卫锚在 `createdAt`（落库那一刻），
//     ⛔ 不锚在交易日期 —— 关掉它 = 每按一次「用这个数」多记一份钱。
//     ⚠️ `log(...)` **这个夹具**不看日期：2026-10-01 起递固定的 `fixtureDay`（`logOwedShares` 的 `= Date()`
//     默认值去掉了，PROJECT.md §7-118 ①）；真正钉日期的用例都自己摆日期、不经它。
//

import Testing
import Foundation
import SwiftData
@testable import finance

struct AASplitTests {

    /// 合成：我的那份 + 其他 (n-1) 份，按最小单位相加。
    /// ⚠️ 在**最小单位**上加，⛔ 不在 Double 上加 —— 后者会把浮点尾巴混进判据里，
    ///    于是测试通过与否取决于二进制小数，而不是取决于代码对不对。
    private func totalOfEveryone(_ total: Double, _ n: Int, _ code: String) -> Double {
        let mine = MoneyRounding.toMinorUnits(AASplit.share(total: total, n: n, code: code),
                                              code: code)
        let others = MoneyRounding.toMinorUnits(AASplit.othersShare(total: total, n: n, code: code),
                                                code: code)
        return mine + others * Double(n - 1)
    }

    // MARK: 分得匀的那一档

    @Test("除得尽：每个人都一样多")
    func evenSplit() {
        #expect(AASplit.share(total: 120, n: 3, code: "GBP") == 40)
        #expect(AASplit.othersShare(total: 120, n: 3, code: "GBP") == 40)
        #expect(AASplit.isEven(total: 120, n: 3, code: "GBP"))
        #expect(AASplit.share(total: 10, n: 4, code: "GBP") == 2.5)
        #expect(AASplit.isEven(total: 10, n: 4, code: "GBP"))
    }

    // MARK: ⭐ 余数归谁（本轮裁定）

    /// £10 ÷ 3 = 3.333…：**垫钱的那个人**吃掉那一分。
    @Test("除不尽：零头归垫钱的人（£10 ÷ 3 → 我 3.34、其他人各 3.33）")
    func remainderGoesToThePayer() {
        #expect(AASplit.share(total: 10, n: 3, code: "GBP") == 3.34)
        #expect(AASplit.othersShare(total: 10, n: 3, code: "GBP") == 3.33)
        #expect(!AASplit.isEven(total: 10, n: 3, code: "GBP"))
        // ⭐ 加起来逐分等于总额。
        #expect(totalOfEveryone(10, 3, "GBP") == 1000)
    }

    /// 余数可能不止一分：£10 ÷ 6 = 1.666…，向下取整 1.66，余 4 分全归我。
    /// ⚠️ 这一档我的那份**比别人多 4 分**（1.70 vs 1.66）—— 那正是裁定要的形状，
    ///    而它同时说明「我的那份 = 就近取整」是错的（就近会给出 1.67，加起来 10.02）。
    @Test("余数不止一分：£10 ÷ 6 → 我 1.70、其他人各 1.66，合计仍是 10.00")
    func multiUnitRemainder() {
        #expect(AASplit.share(total: 10, n: 6, code: "GBP") == 1.70)
        #expect(AASplit.othersShare(total: 10, n: 6, code: "GBP") == 1.66)
        #expect(totalOfEveryone(10, 6, "GBP") == 1000)
    }

    /// ⭐⭐ **浮点写法在这里会算出负数。**
    /// 「每人就近取整 = 0.01，我 = 0.05 − 9 × 0.01 = **−0.04**」——
    /// 一个负数进金额框，表单的保存闸门会把人挡在原地而且不说为什么。
    /// 整数写法（floor + 余数全给我）结构上不可能为负。
    @Test("零碎总额、很多人：我的那份永远 ≥ 0（£0.05 ÷ 10）")
    func tinyTotalManyPeopleNeverGoesNegative() {
        #expect(AASplit.share(total: 0.05, n: 10, code: "GBP") == 0.05)
        #expect(AASplit.othersShare(total: 0.05, n: 10, code: "GBP") == 0)
        #expect(totalOfEveryone(0.05, 10, "GBP") == 5)
        // 穷举一遍：1 分到 2 元、2 到 50 个人，谁都不许为负，且合计必须逐分吻合。
        for minor in 1...200 {
            let total = Double(minor) / 100
            for n in 2...AASplit.maxPeople {
                #expect(AASplit.share(total: total, n: n, code: "GBP") >= 0,
                        "£\(total) 分给 \(n) 个人算出了负数")
                #expect(totalOfEveryone(total, n, "GBP") == Double(minor),
                        "£\(total) 分给 \(n) 个人之后加不回总额")
            }
        }
    }

    // MARK: ⭐ 两态「谁垫的钱」（2026-08-31 用户拍板；本意不变 —— 多担零头的是垫钱的人）

    /// 两态只是从「加起来逐分等于总额」的等式里拿走不同的一项：
    /// 我垫 → `share`（基数 + 零头）；别人垫 → `othersShare`（整除基数，
    /// 零头归垫付者、**不进我的金额框**）。⛔ 没有第三份除法。
    @Test("两态取数：£10 ÷ 3 → 我垫 3.34、别人垫 3.33（零头跟着垫付者走）")
    func myShareFollowsThePayer() {
        #expect(AASplit.myShare(total: 10, n: 3, code: "GBP", payerIsMe: true) == 3.34)
        #expect(AASplit.myShare(total: 10, n: 3, code: "GBP", payerIsMe: false) == 3.33)
        // 分得匀时两态同数：谁垫都不改变每人那份。
        #expect(AASplit.myShare(total: 120, n: 3, code: "GBP", payerIsMe: true) == 40)
        #expect(AASplit.myShare(total: 120, n: 3, code: "GBP", payerIsMe: false) == 40)
    }

    /// JPY 零小数档：¥100 ÷ 3 的零头是整整 1 円 —— 两态下都归垫付者。
    @Test("两态 × 零位小数币：¥100 ÷ 3 → 我垫 34、别人垫 33")
    func myShareZeroDecimalBothStates() {
        #expect(AASplit.myShare(total: 100, n: 3, code: "JPY", payerIsMe: true) == 34)
        #expect(AASplit.myShare(total: 100, n: 3, code: "JPY", payerIsMe: false) == 33)
    }

    /// 「别人垫 + 就我一个」是矛盾配置（垫付者不在桌上）：回 0 = 「算不出来」，
    /// sheet 的 `canUse` 拿它把「用这个数」按灰。我垫 + 1 人照旧全额（不分）。
    @Test("别人垫 + n == 1：回 0（矛盾配置不给数）")
    func payerElseWithOnePerson() {
        #expect(AASplit.myShare(total: 87.65, n: 1, code: "GBP", payerIsMe: false) == 0)
        #expect(AASplit.myShare(total: 87.65, n: 1, code: "GBP", payerIsMe: true) == 87.65)
    }

    /// 两条既有不变量在「别人垫」档照旧：我的那份永远 ≥ 0（floor 结构上非负；
    /// £0.05 ÷ 10 → 非垫付者各 0，回 0 就是「没有我的份」，`canUse` 随之按灰）。
    /// 加总那条不用重钉：两态没改 `share`/`othersShare` 本身，
    /// `totalOfEveryone` 的穷举扫过的就是「垫付者份 + (n−1) × 非垫付者份」。
    @Test("别人垫的不变量：我的那份永远 ≥ 0（穷举 1 分〜2 元 × 2〜50 人）")
    func myShareNeverNegativeWhenPayerIsSomeoneElse() {
        #expect(AASplit.myShare(total: 0.05, n: 10, code: "GBP", payerIsMe: false) == 0)
        for minor in 1...200 {
            let total = Double(minor) / 100
            for n in 2...AASplit.maxPeople {
                if AASplit.myShare(total: total, n: n, code: "GBP", payerIsMe: false) < 0 {
                    Issue.record("£\(total) ÷ \(n)（别人垫）算出了负数")
                }
            }
        }
    }

    // MARK: 人数的边界

    @Test("1 个人 = 全额（不分）")
    func onePerson() {
        #expect(AASplit.share(total: 87.65, n: 1, code: "GBP") == 87.65)
        // 「其他人」在 n == 1 时不存在 —— 回 0，⛔ 不回总额。
        #expect(AASplit.othersShare(total: 87.65, n: 1, code: "GBP") == 0)
        #expect(AASplit.isEven(total: 87.65, n: 1, code: "GBP"))
    }

    @Test("0 人 / 负数人：算不出来就回 0，⛔ 不许除零")
    func zeroOrNegativePeople() {
        #expect(AASplit.share(total: 120, n: 0, code: "GBP") == 0)
        #expect(AASplit.share(total: 120, n: -3, code: "GBP") == 0)
        #expect(AASplit.othersShare(total: 120, n: 0, code: "GBP") == 0)
    }

    @Test("总额 ≤ 0 / 非有限：一律回 0")
    func nonPositiveTotal() {
        #expect(AASplit.share(total: 0, n: 3, code: "GBP") == 0)
        #expect(AASplit.share(total: -50, n: 3, code: "GBP") == 0)
        #expect(AASplit.share(total: .nan, n: 3, code: "GBP") == 0)
        #expect(AASplit.share(total: .infinity, n: 3, code: "GBP") == 0)
    }

    // MARK: 币种的最小单位（⛔ 不许写死两位）

    /// JPY 的最小单位是 **1 日元**：¥100 ÷ 3 不该出现小数。
    @Test("零位小数币（JPY）：整币分，零头归我")
    func zeroDecimalCurrency() {
        #expect(MoneyRounding.minorUnits("JPY") == 0)
        #expect(AASplit.share(total: 100, n: 3, code: "JPY") == 34)
        #expect(AASplit.othersShare(total: 100, n: 3, code: "JPY") == 33)
        #expect(totalOfEveryone(100, 3, "JPY") == 100)
    }

    /// KWD 的最小单位是 **0.001**：分账要分到第三位。
    @Test("三位小数币（KWD）：分到千分位")
    func threeDecimalCurrency() {
        #expect(MoneyRounding.minorUnits("KWD") == 3)
        #expect(AASplit.share(total: 1, n: 3, code: "KWD") == 0.334)
        #expect(AASplit.othersShare(total: 1, n: 3, code: "KWD") == 0.333)
        #expect(totalOfEveryone(1, 3, "KWD") == 1000)
    }

    // MARK: 巨额

    /// 本仓的金额上界是 1e12（`CapabilityGuard.amountCeiling` / `saveTransaction`）。
    /// 折成 2 位小数币的最小单位是 1e14 —— 仍在 Double 能精确表示整数的范围内。
    @Test("巨额：上界附近仍然逐分吻合")
    func hugeTotals() {
        let total = 999_999_999_999.99
        #expect(AASplit.share(total: total, n: 7, code: "GBP") > 0)
        #expect(totalOfEveryone(total, 7, "GBP")
                == MoneyRounding.toMinorUnits(total, code: "GBP"))
    }

    /// 超出「Double 能精确表示整数」的范围时 `toMinorUnits` 回 0（⛔ 不返回一个悄悄
    /// 丢了精度的数），于是分账也回 0 —— **算不出来就说算不出来**。
    @Test("超出精确范围：回 0，⛔ 不给一个悄悄错掉的数")
    func beyondExactRange() {
        let absurd = 1e18
        #expect(MoneyRounding.toMinorUnits(absurd, code: "GBP") == 0)
        #expect(AASplit.share(total: absurd, n: 3, code: "GBP") == 0)
    }

    // MARK: 最小单位坐标本身

    @Test("toMinorUnits / fromMinorUnits 是一对（按币种定位数）")
    func minorUnitRoundTrip() {
        #expect(MoneyRounding.toMinorUnits(12.34, code: "GBP") == 1234)
        #expect(MoneyRounding.toMinorUnits(1234, code: "JPY") == 1234)
        #expect(MoneyRounding.toMinorUnits(1.234, code: "KWD") == 1234)
        #expect(MoneyRounding.fromMinorUnits(1234, code: "GBP") == 12.34)
        #expect(MoneyRounding.fromMinorUnits(1234, code: "JPY") == 1234)
        #expect(MoneyRounding.fromMinorUnits(1234, code: "KWD") == 1.234)
        // 取整模式仍然是全仓那一种（就近、远离零）：£12.125 → 1213，⛔ 不是半偶的 1212。
        #expect(MoneyRounding.toMinorUnits(12.125, code: "GBP") == 1213)
    }
}

// MARK: - 欠账桥（写入委托）

/// `AASplitIOUBridge`（2026-08-31 用户拍板「AA → 欠账桥」；2026-09-09 用户改判扩成
/// 「每一份都记」）：「我垫付」档把**这一桌 N−1 份**记成 `loanOut` 账 ——
/// 填了名字的一人一行，留空的那 k 格合成一行「其他人」。
/// 这里钉的是**桥生成的行必须是「借出借入」页认得的形状**：
///
/// · **三判据**（spec 点名）：极性（正数 = 钱出去了，`IOULedger` 勘定⑧）、
///   档位（`entryKind == "loanOut"`）、⭐ **计入支出**（2026-09-09 改判：钱出了手就是
///   我的支出，回款把它抵回去）。⚠️ 改判前这一条写的是「⛔ 不计入支出（宪章⑨：
///   别人欠的钱不是我的消费）」——那是 D-H 权责发生制下的话，今天是假的；
/// · 分类落「借还款」种子**此刻的名字**；种子不在就走 `save` 的默认链
///   （⚠️ 那条链先过商户规则，无规则时才落哨兵 —— 这里的库是空的，所以落哨兵）；
/// · 边界：留空的份**合成一行**（⛔ 不是跳过、⛔ 也不是 k 行）、同名**只按大小写/空白**
///   去重（⛔ 不是 `normalizeMerchant`）、手打的占位名并入合成行、
///   每份基数为 0 时零写入、重试撞幂等守卫免重；
/// · ⭐ 撞守卫的那几条必须**带金额**交回调用方（`hitGuard`），两种命中靠 `contested` 分开；
/// · ⭐ **2026-09-10（§7-96 结清）+ 2026-09-11（空计划订正 + 记忆收成值类型）**：
///   一次呈现里那行合成行**已经写下去**之后用户又改了表 —— `unnamedDrift` 分出**四种**
///   答案：「留空的份被具名了」那一支由 sheet 删掉它自己刚写的那一行
///   （`OwedLog.unnamedRow` → `TransactionManager.delete`），「这一趟一条计划都算不出来」
///   那一支（`.planGone`）放行、不问、不删。这里钉的是判据每一支的答案、删与不删两条路
///   各自的库存形状（Σ 回到 (N−1) × base vs 留下三行），以及空计划那一趟的**零写入**。
/// · ⭐ **2026-09-12（2B 改判）**：「借出借入」关着时「我垫」也照记。这里钉两样 ——
///   **判据**（`bridgeGateIsOnlyThePayer`：门收成了纯函数 `AASplitIOUBridge.shouldLog`，
///   入参只剩「谁垫的钱」一个，那一条连签名一起钉）与**落点**
///   （`bridgeWritesWithTheModuleNeverTurnedOn`：一本**无种子分类**的账 ——
///   模块从没开过时必然长成的样子 —— 里具名行与合成行照样落库、形状逐字不变）。
///   ⚠️ 够不着的只剩**接线**那一句 `if`（在 `AASplitSheet.commitUse` 里，视图状态进不了
///   单测）：⛔ 别读成「做不到」，UI 用例够得着、今天没做（那条碑上写了怎么做）。
/// · ⭐ **sheet 那半边的记忆**（`AASplitIOUBridge.SheetMemory`）：三格记忆的合并与清除
///   规则原来写在两颗 alert 按钮的闭包里 —— SwiftUI 视图状态进不了单测，那几行谁都
///   够不着，而每一行都能把一条兜底静默关掉。收进值类型之后逐条钉在这里：
///   `absorb` 的 nil ⛔ 不清空 / 真写了新合成行才覆盖 / `replacingUnnamed` 移键 + 清行 /
///   `keepBoth` 只关掉问话、⛔ 不关掉 `.amountChanged` 那条老兜底。
///
/// ⚠️ UserDefaults 一律注入（`seededCategoryNames` 读 `manager.defaults`，
/// ⛔ 不许让测试摸 `.standard`）；容器是内存库（`LedgerSchemaV8`，同 `SavingsDepositTests`）。
@MainActor
struct AASplitIOUBridgeTests {

    private func makeManager(_ label: String = #function) throws -> TransactionManager {
        let suite = "AASplitIOUBridgeTests.\(label).\(UUID().uuidString)"
        UserDefaults.standard.removePersistentDomain(forName: suite)
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        return TransactionManager(context: ModelContext(container),
                                  defaults: UserDefaults(suiteName: suite)!)
    }

    private func rows(_ m: TransactionManager) -> [Transaction] {
        m.rangeTransactions(from: .distantPast, to: .distantFuture)
    }

    /// 屏上那 N−1 格 → 这一趟的计划（纯函数那一半）。
    /// ⚠️ 默认占位名写死中文那一个：`othersName(preferring:manager:)` 的冻结那一半
    /// 由 `othersNameFreezes…` 那两条单独钉，别的条目不该跟着界面语言漂。
    /// ⚠️ 2026-09-21：`shares` 多了一个**显式行数** `rows`（生产签名上刻意不给默认值）。
    ///   默认值放在这个夹具里：`rows` 默认 `people - 1` = 老路 / 名单含我 / 我不在名单里但算一份
    ///   那一档 ⇒ **既有全部断言逐字节不变**；「我只垫钱、不算一份」那一档显式传 `rows: people`。
    private func plan(_ names: [String], _ total: Double, _ people: Int,
                      rows: Int? = nil,
                      code: String = "GBP",
                      others: String = "其他人") -> [AASplitIOUBridge.OwedShare] {
        AASplitIOUBridge.shares(names: names, total: total, people: people,
                                rows: rows ?? max(0, people - 1),
                                code: code, othersName: others)
    }

    /// 这个 suite 里「不关心日期」的落库一律落这一天（2026-10-01，PROJECT.md §7-118 ①）：
    /// `logOwedShares` 的 `date` 去掉了默认值（改前是 `= Date()`），夹具得自己递一个。
    /// ⚠️ **固定时刻，⛔ 不用 `Date()`**（同 `AASplitOwedRowDateTests.billDay` 那条碑：相对日期会跟着跑测试那天漂；
    ///   取的是同一个数，UTC 落在 2026-05-09）。这个夹具写入的行具有固定交易日期；
    ///   createdAt仍为各自落库时刻。免重还要求候选行日期同日且createdAt在60秒内，
    ///   不能由fixtureDay推断整个用例中的所有行恒满足守卫（用例也可能另写行或改日期）。
    private static let fixtureDay = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// 生产路径那两步（计划 → 落库）—— `AASplitSheet.logOwed` 走的就是它们。
    /// 日期行为的专用读者包括本suite末尾loggedRowsCarryTheGivenDate/theGuardAlsoLooksAtTheDay
    /// 和文件末尾AASplitOwedRowDateTests；其他用例仍可能读取或修改日期，不作“全不看日期”的断言。
    /// 这个夹具2026-10-01起显式递fixtureDay，改前使用生产方法的Date()默认值。
    @discardableResult
    private func log(_ m: TransactionManager,
                     _ names: [String], _ total: Double, _ people: Int,
                     rows: Int? = nil,
                     code: String = "GBP",
                     others: String = "其他人",
                     allowDuplicate: Bool = false) throws -> AASplitIOUBridge.OwedLog {
        try AASplitIOUBridge.logOwedShares(
            plan(names, total, people, rows: rows, code: code, others: others),
            code: code, date: Self.fixtureDay, allowDuplicate: allowDuplicate, splitSource: nil, manager: m)
    }

    /// 一批行的合计，**在最小单位上加**（⛔ 不在 Double 上加，同本文件 `totalOfEveryone`）。
    private func minorSum(_ items: [Transaction], _ code: String = "GBP") -> Double {
        // ⚠️ 这里数的是**桥这一趟写了多少钱**（不变量 Σ ≡ (N−1) × base），
        // ⛔ 不是「这个月花了多少」—— 它刻意含全部行；「算不算进合计」那一族的读者
        // 是 `DealingsSpendingBasisTests`。
        items.reduce(0.0) { $0 + MoneyRounding.toMinorUnits($1.amount, code: code) }
    }

    /// ⭐ **2026-09-12 那道门（2B 改判）的机器读者** —— 终验发现
    /// `aa-gate-change-has-no-machine-reader` 的落点。
    ///
    /// 改判前 `AASplitSheet.commitUse` 那一句是「我垫 **且** 模块开着」，今天只剩「我垫」。
    /// ⚠️ 而改判那一版**没有任何测试读得到这个改动**：这一族的端到端断言（含
    /// `bridgeWritesWithTheModuleNeverTurnedOn`）钉的是**桥**，桥从来不读模块开关 ⇒
    /// 改判前后逐字同样绿；两条 UI 用例又同批被拨到「别人垫」那一档 ⇒ 结构上一次都不进
    /// 那一支。⇒ 判据抽成了纯函数 `AASplitIOUBridge.shouldLog(payerIsMe:)`（同本仓
    /// `AddTransactionFormView.shouldRememberRule` / `relationsRevocation` 那条
    /// 「抽出来才钉得住」的先例）。
    ///
    /// ⚠️ **这一条钉住的不止两个答案，还有「入参只有一个」**：`gate` 那一行的显式类型
    ///    `(Bool) -> Bool` 是一次**编译期**断言 —— Swift 的未应用函数引用不认默认值
    ///    （本机实测：给判据加一个带默认值的第二参，这一行报 `no member`）⇒ 谁把模块
    ///    开关（或任何第二个条件）加回这条判据，这一行当场编译不过。两句 `#expect`
    ///    钉的是那一个入参的两个答案：我垫 ⇒ 记（⛔ 不再看任何开关）、别人垫 ⇒ 不记。
    /// ⚠️ **钉不到的那一半如实记**：`commitUse` 真的**调了**这条判据 —— 那是 SwiftUI
    ///    视图里的一句 `if`，单测结构上够不着（同 C1 那一跳：接线住在闭包里）。
    ///    ⛔ 别把这句读成「机器读者做不到」：够得着它的是 **UI 用例** —— payer 留默认
    ///    「我」、发一个本族独有的总额（⛔ 别与共享标那两条重号）、按完「用这个数」
    ///    去账单页断言「其他人 · £X」那一行真的落了库，并**显式接住**可能的 contested
    ///    弹窗（⛔ 不靠「间隔够 60 秒」）。⇒ 今天是**没做**（本批只落了判据这一半），
    ///    ⛔ 不是做不到。
    @Test("门只剩「谁垫的钱」一条：我垫 ⇒ 记欠账、别人垫 ⇒ 不记")
    func bridgeGateIsOnlyThePayer() {
        // 显式类型 = 「这条判据只有一个入参」的编译期断言，理由见上面那块碑。
        let gate: (Bool) -> Bool = AASplitIOUBridge.shouldLog(payerIsMe:)
        #expect(gate(true))
        #expect(!gate(false))
    }

    /// spec 的三判据一次钉齐。分类这一格：库里没有「借还款」分类 ⇒ 走 `save` 的默认链
    /// （种子被删时**不复活**，碑在 `AASplitIOUBridge`）。⚠️ 落哨兵是因为**这个内存库
    /// 里一条商户规则都没有** —— 默认链的第一步是 `suggestCategory` 的三级规则匹配，
    /// ⛔ 别把这条绿读成「桥恒落哨兵」。
    ///
    /// ⚠️ 两格都填满 ⇒ k = 0 ⇒ 这一趟没有合成行（合成行那几条在下面）。
    /// ⚠️ 「没有种子分类」是「借出借入」**从没开过**时必然长成的样子（种子在开模块那一刻
    ///    种下）—— 2026-09-12 改判之后那一档也照记，所以这一条今天同时是**它**的读者。
    ///    ⛔ 但别把这句话倒过来读：`seededCategoryNames` 为空**不等于**模块没开过（开过之后
    ///    把那个分类删掉或改名，它同样为空 —— 那个函数的两条路最后都要
    ///    `existingCategoryName(matching:)` 落得着才算数）。
    ///    合成行在那一档的形状由 `bridgeWritesWithTheModuleNeverTurnedOn` 单钉。
    @Test("三判据：正数极性 + loanOut 档 + 计入支出（无种子时分类落哨兵）")
    func bridgeRowsCarryTheLoanShape() throws {
        let m = try makeManager()
        let result = try log(m, ["张三", "李四"], 10, 3)
        #expect(result.logged == 2)
        let all = rows(m)
        #expect(all.count == 2)
        for row in all {
            #expect(row.amount == 3.33)
            #expect(row.currencyCode == "GBP")
            #expect(row.entryKind == "loanOut")
            // v7（总纲 §7b / DATA-NOTES ⑥-1）：往来族不算花掉 —— 1.0 2026-09-09 那批改判（垫出去的钱算支出）在 v7 作废。
            #expect(!row.countsTowardSpending)
            #expect(row.category == "Uncategorized")
        }
        #expect(Set(all.map(\.merchant)) == ["张三", "李四"])
    }

    /// ⭐ **「借出借入」从没开过的那一档**（2026-09-12 用户改判 2B 的落点）。
    ///
    /// 改前 `AASplitSheet.commitUse` 的门是「我垫 **且** 模块开着」：关着时一份都不记。
    /// 今天只要「我垫」+ 人数 ≥ 2 就照记，而**落点与开着时逐字同一形状** —— 这一条钉的
    /// 正是那句「逐字同一形状」：一本**无种子分类**的账里，具名行**和**合成行都照样落库、
    /// 都是 `loanOut`、都计入支出、Σ 仍然 ≡ (N−1) × base。
    /// ⚠️ **夹具与结论的距离如实记**：空的 `seededCategoryNames` 是「模块从没开过」必然
    ///    长成的样子（这本全新内存库里没有任何能被那几个种子名认出来的分类，
    ///    记在案的名字与六语兜底两条路都落空），⛔ 反过来不成立 —— 开过之后把「借还款」
    ///    删掉或改名，它同样为空。这一条要的只是**那个方向**：从没开过的人按「用这个数」时，
    ///    桥手里就是这样一本账。
    /// ⚠️ ⛔ 别把这条绿读成「门已经撤了」的证明 —— 它证的是**门撤掉之后写下去的东西
    ///    是对的**。门那条判据自己的读者是 `bridgeGateIsOnlyThePayer`（2026-09-12 终验
    ///    之后才有；在那之前 2B 那条改判唯一的行为改动一个机器读者都没有），还差的**接线**
    ///    那一半写在它的碑上。
    /// ⚠️ **与 `bridgeRowsCarryTheLoanShape` 的重合面如实记**：具名行那五格断言的**形状**
    ///    两条相同（金额 / 币种 / 档位 / 计入支出 / 分类），只有金额那一格的数不同
    ///    （那边 £10 ÷ 3 人 ⇒ £3.33，这边 £120 ÷ 3 人 ⇒ £40）；这一条独有的是
    ///    **合成行那一半**（留空的那一格也落库、Σ ≡ (N−1) × base、`unnamedRow` 交回
    ///    调用方）与「`seededCategoryNames` 为空」那句前置断言。
    /// ⚠️ 分类落哨兵是因为**这个内存库里一条商户规则都没有**（默认链第一步是
    ///    `suggestCategory` 的三级规则匹配），⛔ 别读成「桥恒落哨兵」。
    @Test("无种子（模块从没开过时的样子）：具名行 + 合成行照样落库，分类走默认链落哨兵")
    func bridgeWritesWithTheModuleNeverTurnedOn() throws {
        let m = try makeManager()
        // 从没开过的人手里那本账：没记过种子名，库里也没有能被种子名认出来的分类
        // （⛔ 反过来不成立 —— 删掉/改名过的那本账也长这样，见上面那条碑）。
        #expect(ModuleRegistry.seededCategoryNames(.iouLedger, in: m).isEmpty)
        // £120 分给 3 个人、一格填名一格留空 ⇒ 具名行 £40 + 合成行 £40。
        let result = try log(m, ["张三", ""], 120, 3)
        #expect(result.logged == 2)
        let all = rows(m)
        #expect(all.count == 2)
        for row in all {
            #expect(row.amount == 40)
            #expect(row.currencyCode == "GBP")
            #expect(row.entryKind == "loanOut")
            #expect(!row.countsTowardSpending)   // v7：往来族不算花掉（同上）
            #expect(row.category == "Uncategorized")
        }
        #expect(Set(all.map(\.merchant)) == ["张三", "其他人"])
        // Σ ≡ (N−1) × base = 2 × £40 = 8000 分 —— 与模块开着时逐字同一个数。
        #expect(minorSum(all) == 8000)
        // 合成行那一格照样交回调用方（sheet 的兜底记忆架在它上面）。
        #expect(result.unnamedRow?.merchant == "其他人")
    }

    /// JPY 零小数档：¥100 ÷ 3 → 每份 ¥33，留空那一格合成的也是 ¥33（k = 1）。
    /// ⛔ 不带小数尾巴，⛔ 合成行也不许写成 33.333…。
    @Test("JPY 档：¥100 ÷ 3 → Ken 欠 ¥33、留空那份合成 ¥33")
    func zeroDecimalBridgeShares() throws {
        let m = try makeManager()
        _ = try log(m, ["Ken", ""], 100, 3, code: "JPY")
        let all = rows(m)
        #expect(all.count == 2)
        let ken = all.first { $0.merchant == "Ken" }
        let others = all.first { $0.merchant == "其他人" }
        #expect(ken?.amount == 33)
        #expect(others?.amount == 33)
        #expect(ken?.currencyCode == "JPY")
        // Σ ≡ (N−1) × base = 2 × 33（零小数币的最小单位就是 1 円）。
        #expect(minorSum(all, "JPY") == 66)
    }

    // MARK: ⭐ 留空的那几格（2026-09-09 用户改判：**每一份都落库**）

    /// 留空一格 ⇒ 那一份记在「其他人」名下 —— ⛔ 不再跳过。
    @Test("留空一格：张三 £40 + 其他人 £40（£120 · 3 人）")
    func oneBlankCellBecomesTheOthersRow() throws {
        let m = try makeManager()
        let result = try log(m, ["张三", ""], 120, 3)
        #expect(result.logged == 2)
        let all = rows(m)
        let zhang = all.first { $0.merchant == "张三" }
        let others = all.first { $0.merchant == "其他人" }
        #expect(all.count == 2)
        #expect(zhang?.amount == 40)
        #expect(others?.amount == 40)
        // Σ ≡ (N−1) × base = 2 × 4000 分。
        #expect(minorSum(all) == 8000)
    }

    /// 全部留空 ⇒ **一行** k × 每份，⛔ 不是 k 行。
    /// k 行同名同额会互相撞 60 秒幂等守卫（第二行起静默消失），用 `allowDuplicate`
    /// 绕开又会在「落库失败后重试」那条路上把已写的行再写一遍。
    @Test("全部留空：一行「其他人 £80」，⛔ 不是两行 £40")
    func everyCellBlankBecomesASingleRow() throws {
        let m = try makeManager()
        let result = try log(m, ["", "  "], 120, 3)
        #expect(result.logged == 1)
        let all = rows(m)
        #expect(all.count == 1)
        #expect(all.first?.merchant == "其他人")
        #expect(all.first?.amount == 80)
        #expect(all.first?.entryKind == "loanOut")
        // 合成行这一趟真写下去了 ⇒ sheet 那格记忆（`SheetMemory.absorb`）拿得到那一行本身。
        #expect(result.unnamedRow?.amount == 80)
    }

    /// 重名多出来的份归「其他人」：k = (N−1) − |去重后的具名|。
    /// 「Tom」「tom」是同一次重复输入（`key(_:)` 只折大小写与首尾空白）。
    @Test("重名多出来的份归「其他人」：£12 · 5 人 · [Tom, 空, tom, 空] → Tom £2.40 + 其他人 £7.20")
    func duplicateNamesLeaveTheirSharesToTheOthersRow() throws {
        let m = try makeManager()
        let result = try log(m, ["Tom", "  ", "tom", ""], 12, 5)
        #expect(result.logged == 2)
        let all = rows(m)
        let tom = all.first { $0.merchant == "Tom" }
        let others = all.first { $0.merchant == "其他人" }
        #expect(all.count == 2)
        #expect(tom?.amount == 2.40)
        #expect(others?.amount == 7.20)
        // Σ ≡ (N−1) × base = 4 × 240 分 —— 改判前这一趟只写 £2.40，另外三份根本不进账本。
        #expect(minorSum(all) == 960)
    }

    /// 用户**手打**占位名：不单独落行，那一份并入合成行（份数已经在 k 里）。
    /// ⚠️ 归一只折大小写与首尾空白，所以英文档的「others」认得出「Others」。
    @Test("手打「其他人」并入合成行：⛔ 不落两行同名的账")
    func typedPlaceholderNameMergesIntoTheOthersRow() throws {
        let m = try makeManager()
        _ = try log(m, ["其他人", "张三"], 120, 3)
        let all = rows(m)
        let zhang = all.first { $0.merchant == "张三" }
        let others = all.first { $0.merchant == "其他人" }
        #expect(all.count == 2)
        #expect(zhang?.amount == 40)
        #expect(others?.amount == 40)

        // 英文档同理（占位名是 "Others"，用户打的是 " others "）。
        let en = try makeManager("typedPlaceholderNameMergesIntoTheOthersRow.en")
        _ = try log(en, [" others ", "Ann"], 120, 3, others: "Others")
        let enRows = rows(en)
        let enOthers = enRows.first { $0.merchant == "Others" }
        #expect(enRows.count == 2)
        #expect(enOthers?.amount == 40)
        #expect(Set(enRows.map(\.merchant)) == ["Ann", "Others"])
    }

    /// ⭐ **发射顺序钉死：具名行先、合成行最后。**
    ///
    /// 它买到的东西：「合成行已写入」⟹「这一趟具名行**全部处理过**」（写进去了，
    /// 或者撞了 60 秒幂等守卫）。⛔ **买不到「那一趟必然成功并 dismiss」** ——
    /// 撞守卫的那条若不是这张 sheet 自己刚写的，`AASplitSheet.logOwed` 会 `return false`，
    /// sheet 停在 contested 弹窗上而合成行已经落库；兜底（`AASplitIOUBridge.SheetMemory`
    /// 记住那一行 + 判据 `AASplitIOUBridge.unnamedDrift`）管的正是这一档。
    /// ⛔ 别按人名排序、⛔ 别把合成行提到前面。
    @Test("发射顺序：具名行按输入序在前，合成行恒在最后一条")
    func namedSharesAreEmittedBeforeTheSynthesizedOne() {
        let shares = plan(["张三", "", "李四", ""], 120, 5)
        #expect(shares.map(\.name) == ["张三", "李四", "其他人"])
        #expect(shares.map(\.isUnnamed) == [false, false, true])
        // k = 4 − 2 = 2 ⇒ 合成行 = 2 × £24 = £48（£120 ÷ 5 = £24）。
        #expect(shares.last?.amount == 48)
    }

    /// ⭐⭐ **不变量：桥这一趟的金额之和 ≡ (N−1) × base**（逐个最小货币单位）。
    ///
    /// 穷举人数 2…50 × 留空格数 0…N−1，两种位数的币各扫一遍。
    /// ⚠️ 比较在**最小单位整数**上做（Double 上加会把浮点尾巴混进判据）；
    /// ⚠️ 失败要带上下文 ⇒ 走 `Issue.record`（`#expect` 第二参只收单个字面量）。
    @Test("不变量：Σ ≡ (N−1) × base（2…50 人 × 0…N−1 格留空 × GBP/JPY）")
    func totalOfEveryBridgeTripEqualsAllButMyShare() {
        // 第三格（JPY 1 円）刻意让 base 落到 0 —— 那一档整趟零写入，而 (N−1) × 0 也是 0。
        for (code, total) in [("GBP", 100.0), ("JPY", 100.0), ("JPY", 1.0)] {
            let totalMinor = MoneyRounding.toMinorUnits(total, code: code)
            for n in 2...AASplit.maxPeople {
                let base = (totalMinor / Double(n)).rounded(.down)
                for blanks in 0...(n - 1) {
                    let named = (n - 1) - blanks
                    // ⚠️ 闭包标返回类型：本仓那条「没标类型的表达式撞上约束求解器预算」
                    //    的首选修法（CLAUDE.md）。
                    let names = (0..<named).map { (i: Int) -> String in "P\(i)" }
                        + Array(repeating: "", count: blanks)
                    let shares = plan(names, total, n, code: code)
                    let sum = shares.reduce(0.0) {
                        $0 + MoneyRounding.toMinorUnits($1.amount, code: code)
                    }
                    // base 为 0 时整趟零写入 —— 那也正好是 (N−1) × 0。
                    if sum != Double(n - 1) * base {
                        Issue.record("\(code) \(total) ÷ \(n) 人、留空 \(blanks) 格：Σ = \(sum)，期望 \(Double(n - 1) * base)")
                    }
                    // 合成行至多一条，且恒在最后。
                    if shares.filter(\.isUnnamed).count > 1 {
                        Issue.record("\(code) \(total) ÷ \(n) 人、留空 \(blanks) 格：合成行不止一条")
                    }
                }
            }
        }
    }

    /// ⭐ 去重键**只折大小写与空白**，⛔ 不是 `normalizeMerchant`（碑在桥的「边界」段）。
    /// 「Tom #1」「Tom #2」在商户归一下会折成同一个键 `tom`，只落一行 ——
    /// 而这是两个**真的不同的人**，少的那一行是钱不是行。变音符那一档同理。
    @Test("两个不同的人不许被商户归一折成一个（Tom #1 / Tom #2、Ana / Aná 各记一笔）")
    func differentPeopleAreNotFoldedByMerchantNormalization() throws {
        // 先钉住前提：商户归一确实会把这两对折成同一个键（判据不是我们臆想的）。
        #expect(TransactionManager.normalizeMerchant("Tom #1")
                == TransactionManager.normalizeMerchant("Tom #2"))
        #expect(TransactionManager.normalizeMerchant("Ana")
                == TransactionManager.normalizeMerchant("Aná"))
        let m = try makeManager()
        let result = try log(m, ["Tom #1", "Tom #2", "Ana", "Aná"], 12, 5)
        #expect(result.logged == 4)
        let all = rows(m)
        // 四个人四行、各一份 £2.40 —— ⛔ 不是折成两行的两份。四格填满 ⇒ k = 0，没有合成行。
        #expect(all.count == 4)
        #expect(Set(all.map(\.merchant)) == ["Tom #1", "Tom #2", "Ana", "Aná"])
        #expect(minorSum(all) == 960)
    }

    /// 每份基数为 0 = 没有欠款，零写入 —— ⛔ 不让 0 走到 `save` 的金额闸门上
    /// 换一个 `invalidAmount`（£0.05 ÷ 10 → 每份 0 ⇒ 合成行也是 0）。
    @Test("每份基数为 0 → 零写入（合成行也不写）")
    func zeroShareWritesNothing() throws {
        let m = try makeManager()
        let result = try log(m, ["Tom", "", "", ""], 0.05, 10)
        #expect(result.logged == 0)
        #expect(rows(m).isEmpty)
        // ⭐ 一行都没写 ⇒ `hitGuard` 必须是空的：否则 sheet 会弹出一句
        //   「这几笔欠账已经记过了」—— 屏幕说假话。
        #expect(result.hitGuard.isEmpty)
        #expect(result.unnamedRow == nil)
    }

    /// 落库失败重试的免重后盾（碑在 `AASplitIOUBridge` 边界段）：同一桌再提交一遍，
    /// 具名行与合成行**双双**撞 `save` 的 60 秒幂等守卫 —— 返回值不数它、库里也不多行。
    @Test("重试免重：同一桌再提交一遍 → 零新增（具名行与合成行都撞守卫）")
    func retryHitsTheIdempotencyGuard() throws {
        let m = try makeManager()
        let first = try log(m, ["Tom", ""], 10, 3)
        #expect(first.logged == 2)
        let second = try log(m, ["Tom", ""], 10, 3)
        #expect(second.logged == 0)
        #expect(rows(m).count == 2)
        // ⭐ 撞守卫的那几条必须**交回调用方**（碑在 `TransactionManager.SaveOutcome`）：
        //   咽掉它，第二笔真欠账就会静默消失。顺序照发射序（具名先、合成最后）。
        #expect(second.hitGuard.map(\.name) == ["Tom", "其他人"])
        #expect(second.loggedKeys.isEmpty)
        #expect(second.unnamedRow == nil)
    }

    // MARK: ⭐ 两种「撞守卫」怎么分开（2026-08-31：别再把 `wasDuplicate` 咽掉）

    /// 判据是「**是不是这张 sheet 自己刚写的**」，⛔ 不是「少记了几笔」。
    /// 归一只折大小写与空白，所以「tom」认得出刚写的「Tom」。
    /// ⭐ 2026-09-09 起记忆键**带金额**：同名不同额（合成行 vs 具名行）不算同一条。
    @Test("contested：自己刚写过的不问，库里本来就有的要问；同名不同额也要问")
    func contestedOnlyFlagsSharesThisSheetDidNotWrite() {
        let tom = AASplitIOUBridge.OwedShare(name: "Tom", amount: 3.33)
        let mine: Set<String> = [AASplitIOUBridge.loggedKey(tom, code: "GBP")]
        func contested(_ shares: [AASplitIOUBridge.OwedShare]) -> [AASplitIOUBridge.OwedShare] {
            AASplitIOUBridge.contested(hitGuard: shares, alreadyLoggedKeys: mine, code: "GBP")
        }
        #expect(contested([tom]).isEmpty)
        #expect(contested([.init(name: "tom", amount: 3.33)]).isEmpty)
        #expect(contested([.init(name: "  Tom ", amount: 3.33)]).isEmpty)
        let ann = AASplitIOUBridge.OwedShare(name: "Ann", amount: 3.33)
        #expect(contested([ann]) == [ann])
        // 部分命中：只把没写过的那个交上去（弹窗要点名，且确认后只重记它）。
        #expect(contested([tom, ann]) == [ann])
        // ⭐ 同名**不同额**：合成行「Tom £6.66」不是刚写下的「Tom £3.33」，必须问。
        let bigTom = AASplitIOUBridge.OwedShare(name: "Tom", amount: 6.66)
        #expect(contested([bigTom]) == [bigTom])
        // 一次都没写过（第一趟就撞守卫 = 库里本来就有）→ 全部要问。
        #expect(AASplitIOUBridge.contested(hitGuard: [tom],
                                           alreadyLoggedKeys: [], code: "GBP") == [tom])
    }

    /// **停在 contested 弹窗上之后再按一次**那条路整趟走一遍（⚠️ 只钉桥这一层的
    /// `contested` 那道闸）：第一趟写了 Tom 与合成行，第二趟用户补上 Ann 再按一次 ——
    /// Tom 必然撞守卫，但它在 `loggedKeys` 里，所以那道闸 ⛔ 不打扰用户。
    /// ⚠️ 第二趟两格都填满 ⇒ k = 0 ⇒ 计划里没有合成行，库里那一行照旧只有一条。
    /// ⚠️⚠️ **sheet 那一层这一趟今天答案不同**（2026-09-10 起）：第一趟真写了合成行
    ///    （`first.logged == 2` 就是那半句），第二趟 k 归零 ⇒ `unnamedDrift` 给
    ///    `.replacedByNames` ⇒ 屏上**会**举「「其他人」那一行已经记过了」问一次
    ///    （那一档由下面 §7-96 那几条钉）。⛔ 别读成「这一趟全程不打扰用户」。
    /// ⚠️ 夹具**不是**「落库失败后重试」：合成行恒在最后一条发射，`logged == 2` 说明
    ///    这一趟一次都没抛错（真抛错那一趟只会留下 Tom 一行）。真抛错那一趟由下面
    ///    `aThrowingTripHandsBackTheKeysItAlreadyWrote` 钉 —— 那一条注入一次失败，
    ///    钉的正是「抛错那一趟写下去的键有没有回来」这半句。
    @Test("重试整趟：撞守卫的 Tom 是自己刚写的 → 零争议，Ann 补上")
    func retryPathDoesNotBotherTheUser() throws {
        let m = try makeManager()
        var mine = Set<String>()
        let first = try log(m, ["Tom", ""], 10, 3)
        mine.formUnion(first.loggedKeys)
        #expect(first.logged == 2)
        let second = try log(m, ["Tom", "Ann"], 10, 3)
        mine.formUnion(second.loggedKeys)
        #expect(second.logged == 1)
        #expect(second.hitGuard.map(\.name) == ["Tom"])
        #expect(AASplitIOUBridge.contested(hitGuard: second.hitGuard,
                                           alreadyLoggedKeys: mine, code: "GBP").isEmpty)
        #expect(rows(m).count == 3)
        #expect(Set(rows(m).map(\.merchant)) == ["Tom", "Ann", "其他人"])
    }

    /// ⭐⭐ **抛错那一趟已经写下去的那几条，它们的键必须跟着错一起回来**
    /// （2026-09-11 结清的一笔行为债）。
    ///
    /// 可达序列全在同一次呈现里：屏上 Tom + 一格留空、£10 ÷ 3 人。第一趟先把 Tom
    /// 写成（`save` **每一条各自提交**，`saveOrRollback` 只撤这一次没提交成的改动
    /// ⇒ Tom 那一行**留在库里**），写第二条时抛错。补上这条之前，整个 `OwedLog`
    /// 连同它的 `loggedKeys` 随 `throw` 一起丢了 —— 用户按「好」再按一次「用这个数」，
    /// Tom 必然撞 60 秒幂等守卫，而 `contested` 的判据是「撞守卫的那几条是不是这张
    /// sheet 自己刚写的」⇒ 键丢了就判成争议 ⇒ 屏上问「账本里已经有这几条欠账：Tom」，
    /// 用户答「确实要记两笔」便把 Tom **真的记成两笔**，那一桌的桥 Σ 超过 (N−1) × base。
    ///
    /// ⚠️ **注入失败的手法**：手拼一条撞 `save` 金额闸门（`abs(amount) < 1e12`）的入参 ——
    ///    `shares(names:…)` 结构上产不出它，正是 `logOwedShares` 那道 `amount > 0`
    ///    guard 的注释说的「别处手拼的入参」。⚠️ 它与生产里真会发生的那种失败
    ///    （`context.save()` 存不下去）**落点不同**：金额闸门在 insert **之前**抛，
    ///    存盘失败在 insert **之后**抛并回滚那一条 —— 但这一条钉的形状两边逐字相同
    ///    （「中途抛错，之前那几条已经提交」），⛔ 别把这半句读成「生产里就是这么错的」。
    /// ⚠️ sheet 那一层的那一步（catch 里先 `memory.absorb(partial)` 再上屏）仍是
    ///    视图代码，单测够不着；这里钉的是桥交回来的东西 + `contested` 的后果。
    @Test("抛错那一趟：已写下去的键跟着错回来 ⇒ 重试那一趟零争议")
    func aThrowingTripHandsBackTheKeysItAlreadyWrote() throws {
        let m = try makeManager()
        var memory = AASplitIOUBridge.SheetMemory()
        let tom = AASplitIOUBridge.OwedShare(name: "Tom", amount: 3.33)
        // 第二条撞金额闸门 ⇒ 这一趟走到它时抛错（Tom 那一条已经提交）。
        let doomed = AASplitIOUBridge.OwedShare(name: "Ann", amount: 1e13)
        var thrown: Error?
        do {
            _ = try AASplitIOUBridge.logOwedShares([tom, doomed], code: "GBP",
                                                   date: Self.fixtureDay, splitSource: nil, manager: m)
            Issue.record("撞金额闸门那一条没抛错 —— 这条夹具的注入点失效了")
        } catch {
            thrown = error
        }
        let failure = try #require(thrown as? AASplitIOUBridge.PartialLogFailure)
        // ⭐ 真正的那个错⛔ 不许被裹丢：屏上那句话按它分档。
        // （`LedgerIntentError` 不是 Equatable —— 带关联值，只能 `if case` 认。）
        var wrappedIsInvalidAmount = false
        if let intent = failure.underlying as? LedgerIntentError,
           case .invalidAmount = intent {
            wrappedIsInvalidAmount = true
        }
        #expect(wrappedIsInvalidAmount, "裹在 PartialLogFailure 里的不是那道金额闸门的错")

        // Tom 那一行**留在库里**（各条 `save` 各自提交，⛔ 不会跟着这一次抛错回滚）。
        #expect(rows(m).map(\.merchant) == ["Tom"])
        #expect(failure.partial.logged == 1)
        #expect(failure.partial.unnamedRow == nil)
        let tomKey = AASplitIOUBridge.loggedKey(tom, code: "GBP")
        #expect(failure.partial.loggedKeys == [tomKey])
        // sheet 在 catch 里做的就是这一句。
        memory.absorb(failure.partial)

        // 用户按「好」，再按一次「用这个数」：Tom 撞守卫，Ann 这回写得下去。
        let retry = try AASplitIOUBridge.logOwedShares(
            [tom, AASplitIOUBridge.OwedShare(name: "Ann", amount: 3.33)],
            code: "GBP", date: Self.fixtureDay, splitSource: nil, manager: m)
        #expect(retry.logged == 1)
        #expect(retry.hitGuard.map(\.name) == ["Tom"])
        // ⭐⭐ 这一句就是那笔债：键回来了 ⇒ 零争议 ⇒ 屏上一个字都不问。
        #expect(AASplitIOUBridge.contested(hitGuard: retry.hitGuard,
                                           alreadyLoggedKeys: memory.loggedKeys,
                                           code: "GBP").isEmpty,
                "键丢了就会问「账本里已经有这几条欠账：Tom」，答一声「是」Tom 记两笔")
        let all = rows(m)
        #expect(all.count == 2)
        #expect(Set(all.map(\.merchant)) == ["Tom", "Ann"])
        #expect(minorSum(all) == 666)
    }

    /// ⭐ **重试路不重记合成行**：用户答过「确实要记两笔」之后，sheet 交上来的是
    /// **争议的那几条**（`logOwed(allowDuplicate:only:)`），⛔ 不是重新算一遍的整桌计划 ——
    /// 后者会把留空的份数再推一遍，凭空多一行「其他人」。
    @Test("重试路只重记争议的那几条 —— 合成行⛔ 不会被再推一遍")
    func retryOnlyRelogsContestedShares() throws {
        let m = try makeManager()
        let first = try log(m, ["张三", ""], 120, 3)
        #expect(first.logged == 2)

        let again = try AASplitIOUBridge.logOwedShares(
            [AASplitIOUBridge.OwedShare(name: "张三", amount: 40)],
            code: "GBP", date: Self.fixtureDay, allowDuplicate: true, splitSource: nil, manager: m)
        #expect(again.logged == 1)
        #expect(again.unnamedRow == nil, "这一趟一条合成行都没有，那一格必须是 nil")

        let all = rows(m)
        let othersRows = all.filter { $0.merchant == "其他人" }
        let zhangRows = all.filter { $0.merchant == "张三" }
        #expect(all.count == 3)
        #expect(othersRows.count == 1,
                "合成行被重推了一遍 —— 那一桌凭空多出一份欠账")
        #expect(zhangRows.count == 2)
    }

    /// 用户答过「确实要记两笔」之后那一趟：`allowDuplicate: true` 真的多出一行。
    /// ⚠️ 用 2 个人（k = 0）把合成行排除在外 —— 这一条问的只有「守卫绕不绕得开」。
    @Test("allowDuplicate: true → 同一个人第二笔真的记下来")
    func allowDuplicateLogsItTwice() throws {
        let m = try makeManager()
        _ = try log(m, ["Tom"], 10, 2)
        let again = try log(m, ["Tom"], 10, 2, allowDuplicate: true)
        #expect(again.logged == 1)
        #expect(again.hitGuard.isEmpty)
        #expect(rows(m).count == 2)
    }

    // MARK: ⭐ 留空的份被具名之后（§7-96，2026-09-10 结清）

    /// `unnamedDrift` 的四种答案（纯函数那一半）。为什么要分四支、每支屏上问什么，
    /// 整段写在它自己那块碑上 —— 这里只钉答案。
    /// ⚠️ `written` 是**最小单位**金额（£40 = 4000）：判据刻意不在 Double 上比。
    /// ⚠️ 「没漂移」那一格叫 `.unchanged` **不叫 `.none`**（2026-09-11 改名，理由是
    ///    `TransactionManager.RuleConflict` 那块碑：`Optional.none` 与它在 `if case`
    ///    里长得一模一样）—— ⛔ 改回去之前先读那块碑。
    @Test("unnamedDrift 每一支：没写过 / 同额 / 变额 / 被具名替掉 / 空计划")
    func unnamedDriftAnswers() {
        // 张三 £40 + 其他人 £40（k = 1）；两格填满那一份 k = 0，没有合成行。
        let withUnnamed = plan(["张三", ""], 120, 3)
        let allNamed = plan(["张三", "李四"], 120, 3)
        // ① 这一次呈现还没写过合成行 ⇒ 一律放行（⛔ 别在没写过的时候拦住用户）。
        #expect(AASplitIOUBridge.unnamedDrift(written: nil, planned: withUnnamed,
                                              code: "GBP") == .unchanged)
        // ② 写过 £40、这一趟算出来还是 £40 ⇒ 照常写（「落库失败后重试」走的就是这一档）。
        #expect(AASplitIOUBridge.unnamedDrift(written: 4000, planned: withUnnamed,
                                              code: "GBP") == .unchanged)
        // ③ 写过 £80（那一趟人更多）、这一趟只剩 £40 ⇒ 金额变了，带回**这一趟**那一条。
        let again = AASplitIOUBridge.OwedShare(name: "其他人", amount: 40, isUnnamed: true)
        #expect(AASplitIOUBridge.unnamedDrift(written: 8000, planned: withUnnamed,
                                              code: "GBP") == .amountChanged(again))
        // ④ 写过 £40、这一趟一行合成行都没有了（最后一格空名字被补上，k 归零）。
        //    ⚠️ 这一支的前提是**具名行还在**（allNamed 有张三、李四两条）。
        #expect(!allNamed.isEmpty)
        #expect(AASplitIOUBridge.unnamedDrift(written: 4000, planned: allNamed,
                                              code: "GBP") == .replacedByNames)
        // ⑤ 写过 £40，而这一趟的计划**整个是空的**（人数被 Stepper 拨回 1 ⇒ `shares`
        //    的 `n >= 2` guard 回空）⇒ `.planGone`，⛔ 不是上面那一支：这一趟**一条要
        //    落库的行都算不出来**，「换成这几个人」真做的是只删不换。
        //    ⚠️ 这一条走的是「人数拨回 1」那条空路 —— 它**恰好**屏上也没有人名格
        //    （`owedSection` 的闸门是 `people >= 2`）；⛔ 别把那句话当成 `.planGone`
        //    的理由，下面 ⑥ 那条空路上它就是假的。
        let shrunk = plan([], 120, 1)
        #expect(shrunk.isEmpty)
        #expect(AASplitIOUBridge.unnamedDrift(written: 4000, planned: shrunk,
                                              code: "GBP") == .planGone)
        // ⑥ 空计划的第二条路：每份基数为 0（£0.05 分给 10 个人 ⇒ floor(5 / 10) = 0 分）
        //    ⇒ 一条要落库的行都算不出来 —— 这才是 `.planGone` 的理由。
        //    ⚠️ ⛔ **不是**「屏上没有人名」：这一趟 people = 10 ≥ 2，`owedSection` 整节
        //    照渲染，9 个人名格全在屏上、第一格还填着「张三」（下一行就是它）；
        //    消失的只有那行只读合成行。
        let noBase = plan(["张三", ""], 0.05, 10)
        #expect(noBase.isEmpty)
        #expect(AASplitIOUBridge.unnamedDrift(written: 4000, planned: noBase,
                                              code: "GBP") == .planGone)
        // ⑦ 没写过 + 空计划 ⇒ 仍然 `.unchanged`：`written == nil` 那条 guard 在最前面，
        //    没写过就一律放行（⛔ 别在没写过的时候拿空计划拦人）。
        #expect(AASplitIOUBridge.unnamedDrift(written: nil, planned: [],
                                              code: "GBP") == .unchanged)
    }

    /// ⭐⭐ 「换成这几个人」整趟走一遍 —— **按生产那条路驱动 `SheetMemory`**
    /// （那颗按钮对记忆做的每一件事都在这条里）。
    ///
    /// 形状：第一趟留空一格 ⇒ 写下「张三 £40 + 其他人 £40」（sheet 此刻可能停在
    /// contested 弹窗上，合成行却已经落库）；用户回头把空格填成「李四」⇒ 判据给
    /// `.replacedByNames` 且这一支还没被答过 ⇒ 屏上问一句；按「换成这几个人」⇒
    /// `replacingUnnamed` 交出那一行 + 删成功之后的记忆，删走唯一入口
    /// `TransactionManager.delete`，再照常记这一趟。
    /// ⇒ 库里只剩 张三 £40 + 李四 £40，桥 Σ 回到 (N−1) × base = 8000 分。
    @Test("换成这几个人：删掉那行「其他人」之后，桥 Σ 回到 (N−1) × base")
    func replacingTheUnnamedRowKeepsTheBridgeSumExact() throws {
        let m = try makeManager()
        var memory = AASplitIOUBridge.SheetMemory()
        let first = try log(m, ["张三", ""], 120, 3)
        memory.absorb(first)
        #expect(first.logged == 2)
        // ⭐ 桥交回来的是**那一行本身**：光有金额删不动它。
        let unnamed = try #require(first.unnamedRow)
        #expect(unnamed.merchant == "其他人")
        #expect(unnamed.amount == 40)
        // 判据的入参读的是**库里那一行自己的金额**（⛔ 不是拿计划重算一遍）。
        #expect(memory.writtenUnnamedMinor(code: "GBP") == 4000)

        // 用户把最后一格补成「李四」⇒ 这一趟一行合成行都没有了。
        #expect(AASplitIOUBridge.unnamedDrift(written: memory.writtenUnnamedMinor(code: "GBP"),
                                              planned: plan(["张三", "李四"], 120, 3),
                                              code: "GBP") == .replacedByNames)
        // 还没答过 ⇒ 这一支要停下来问（答过之后放行那一半在「都留着」那条里钉）。
        #expect(memory.shouldAskBeforeReplacing)

        // 「换成这几个人」的前半步：交出要删的那一行 + 删成功之后该换上的记忆。
        let staleKey = AASplitIOUBridge.loggedKey(
            AASplitIOUBridge.OwedShare(name: "其他人", amount: 40, isUnnamed: true),
            code: "GBP")
        #expect(memory.loggedKeys.contains(staleKey))
        let replacement = try #require(memory.replacingUnnamed(code: "GBP"))
        #expect(replacement.row === unnamed)
        #expect(replacement.next.unnamedRow == nil)
        #expect(!replacement.next.loggedKeys.contains(staleKey))
        // 别的键⛔ 不许被顺手带走（张三那把还在）。
        #expect(replacement.next.loggedKeys.count == memory.loggedKeys.count - 1)

        try m.delete(replacement.row)
        // ⚠️⚠️ 钉住一条**环境事实**（2026-09-11 本机实测，内存库与磁盘库同答案）：
        //   一次**成功的** delete + save 之后 `isDeleted` 会**回到 false**，那一行的
        //   字段还读得出快照值。⇒ ⛔ 别拿它当「这一行还在不在库里」的判据，
        //   `SheetMemory.liveUnnamedRow` 那个 guard 挡的只是「标记了删除、save 还没成功」
        //   那一瞬。这一句红了 = 那块碑该改了。
        #expect(!replacement.row.isDeleted)
        // ⇒ 把兜底解除的是**换上的那份记忆**（⛔ 不是上面那个 guard）。
        memory = replacement.next
        #expect(memory.liveUnnamedRow == nil)
        #expect(memory.writtenUnnamedMinor(code: "GBP") == nil)

        let second = try log(m, ["张三", "李四"], 120, 3)
        memory.absorb(second)
        #expect(second.logged == 1)
        // 张三 撞守卫，但它是这张 sheet 自己刚写的 ⇒ 零争议，⛔ 不打扰用户。
        #expect(second.hitGuard.map(\.name) == ["张三"])
        #expect(AASplitIOUBridge.contested(hitGuard: second.hitGuard,
                                           alreadyLoggedKeys: memory.loggedKeys,
                                           code: "GBP").isEmpty)
        #expect(second.unnamedRow == nil)
        // ⭐ 移键那一步的**真后果**：这把作废的键走了之后，同一次呈现里再撞上一条
        //   同名同额的**真**欠账（库里本来就有的「其他人 £40」）仍会被判成争议 ——
        //   键留着的话 `contested` 会把它误判成「自己刚写的」而不问用户。
        let ghost = AASplitIOUBridge.OwedShare(name: "其他人", amount: 40, isUnnamed: true)
        #expect(AASplitIOUBridge.contested(hitGuard: [ghost],
                                           alreadyLoggedKeys: memory.loggedKeys,
                                           code: "GBP") == [ghost])

        let all = rows(m)
        #expect(all.count == 2)
        #expect(Set(all.map(\.merchant)) == ["张三", "李四"])
        // ⭐ (N−1) × base = 2 × 4000 分 —— §7-96 那笔债的判据就是这一句。
        #expect(minorSum(all) == 8000)
    }

    /// 阴性对照 —— 「都留着」那颗按钮之后的库存形状（**也正是 §7-96 那笔债的形状**）。
    ///
    /// 同样两趟，但那一行「其他人」**不删**：库里留下三行，桥 Σ = 12000 分（£120），
    /// 而 (N−1) × base 只有 8000 分（£80）—— 再加上表单里「我的那份」£40，
    /// £120 的一顿饭记成了 £160。
    /// ⚠️ 这一条钉的是「**不删就是这个数**」这件事本身，⛔ 不是「只有按过『都留着』
    ///    才长得出三行」：**关掉 sheet 再开一次**也长得出同样三行且一句都不问
    ///    （记忆射程只有一次呈现 ⇒ 重开后是全新的空记忆 ⇒ `unnamedDrift` 恒给
    ///    `.unchanged`；屏上那句「这几笔欠账已经记过了」问的是**张三**，从没问过
    ///    那一行「其他人」）—— 跨呈现那一档今天仍是剩余债。
    /// ⚠️ 债的实体是「**没有那句问话**」：改判前判据在 k 归零那一支短路，同一次呈现里
    ///    这三行是**静默**长出来的；今天同一次呈现里它必须是用户逐字答过「都留着」的结果。
    @Test("都留着：那行「其他人」留在原地 ⇒ 库里三行、Σ = 12000 分")
    func keepingBothLeavesTheStaleUnnamedRow() throws {
        let m = try makeManager()
        var memory = AASplitIOUBridge.SheetMemory()
        let first = try log(m, ["张三", ""], 120, 3)
        memory.absorb(first)
        #expect(first.logged == 2)
        // 按下之前：判据给 `.replacedByNames`、而且这一支还没被答过 ⇒ 屏上要问。
        #expect(AASplitIOUBridge.unnamedDrift(written: memory.writtenUnnamedMinor(code: "GBP"),
                                              planned: plan(["张三", "李四"], 120, 3),
                                              code: "GBP") == .replacedByNames)
        #expect(memory.shouldAskBeforeReplacing)

        // ⭐ 「都留着」对记忆做的**全部**事情：只记下「问过了」。
        memory.keepBoth()
        #expect(!memory.shouldAskBeforeReplacing)
        #expect(memory.unnamedRow != nil, "「都留着」⛔ 不许清掉那一行：它是下一条断言的输入")

        let second = try log(m, ["张三", "李四"], 120, 3)
        memory.absorb(second)
        #expect(second.logged == 1)

        let all = rows(m)
        #expect(all.count == 3)
        #expect(Set(all.map(\.merchant)) == ["张三", "李四", "其他人"])
        #expect(minorSum(all) == 12000)

        // ⭐⭐ 「都留着」只关掉**这一支的问话**，⛔ 不关掉 `.amountChanged` 那条老兜底：
        //   同一次呈现里用户接着把总额改成 £240（这一趟仍算得出合成行、金额 £80 ≠ £40）
        //   ⇒ 判据照样开火。上一版（2026-09-10）那颗按钮是把整格记忆清成 nil 来放行的，
        //   清掉之后这一句会变成 `.unchanged` —— 同名不同额静默多写一行合成行。
        let bigger = AASplitIOUBridge.OwedShare(name: "其他人", amount: 80, isUnnamed: true)
        #expect(AASplitIOUBridge.unnamedDrift(written: memory.writtenUnnamedMinor(code: "GBP"),
                                              planned: plan(["张三", ""], 240, 3),
                                              code: "GBP") == .amountChanged(bigger))
    }

    /// ⭐ **记忆的合并规则**（`SheetMemory.absorb`）：整个兜底的命脉。
    ///
    /// 为什么要单独钉它：把这一句写成无条件赋值（`unnamedRow = log.unnamedRow`）
    /// 会**原样复发 §7-96**，而库存形状那几条全绿 —— 可达序列全在同一次呈现里：
    /// ① 第一趟写下「张三 + 其他人」但某条具名行撞上库里本来就有的真欠账 ⇒ 停在
    /// contested 弹窗上；② 用户不改表直接再按一次 ⇒ 两条双双撞守卫 ⇒ 这一趟
    /// `unnamedRow == nil` ⇒ 无条件赋值把记忆清成 nil；③ 用户这才把最后一格补上名字
    /// ⇒ 判据拿到 `written: nil` ⇒ `.unchanged` ⇒ 兜底不开火，「其他人」留在原地、
    /// 具名行照写 = £120 的一顿饭记出 £160。
    @Test("记忆合并：撞守卫那一趟的 nil ⛔ 不清空；真写了新合成行才覆盖")
    func absorbKeepsTheRememberedRowWhenATripWritesNone() throws {
        let m = try makeManager()
        var memory = AASplitIOUBridge.SheetMemory()
        let first = try log(m, ["张三", ""], 120, 3)
        memory.absorb(first)
        let remembered = try #require(memory.unnamedRow)
        #expect(remembered.amount == 40)

        // 整桌原样再提交一遍 ⇒ 两条都撞守卫 ⇒ 这一趟一行合成行都没写。
        let again = try log(m, ["张三", ""], 120, 3)
        #expect(again.unnamedRow == nil)
        memory.absorb(again)
        #expect(memory.unnamedRow === remembered, "nil 清空记忆 = §7-96 原样复发")

        // 换个人数（£120 ÷ 4 ⇒ 每份 £30、k = 2 ⇒ 合成行 £60）：这一趟**真写下**
        // 一行新的合成行（金额不同，撞不上守卫）⇒ 记忆换成新的那一行。
        let wider = try log(m, ["张三", ""], 120, 4)
        let fresh = try #require(wider.unnamedRow)
        #expect(fresh.amount == 60)
        memory.absorb(wider)
        #expect(memory.unnamedRow === fresh)
        #expect(memory.writtenUnnamedMinor(code: "GBP") == 6000)
    }

    /// ⭐ **空计划不是「k 归零」**（2026-09-11 订正的那条债）。
    ///
    /// 形状：第一趟写下「张三 £40 + 其他人 £40」（sheet 手里于是有那一行）；用户回头把
    /// Stepper 从 3 拨回 1 —— 这一趟的计划整个是空的，而「用这个数」仍然可按
    /// （`AASplit.share` 在 n = 1 上回整额 £120 > 0）。⇒ 判据必须给 `.planGone`：
    /// 订正之前它给 `.replacedByNames`，屏上就会举起那张「现在名字补上了，要把那一行
    /// 换成这几个人吗」—— 而这一趟**一条要落库的行都算不出来**，那颗按钮真做的是
    /// **只删不换**（删掉那一行之后这一趟写不出任何东西替上去）。
    /// ⚠️ 这个夹具走的是「人数拨回 1」那条空路，它**恰好**屏上也没有人名格
    ///    （`AASplitSheet.owedSection` 的闸门是 `people >= 2`）；⛔ 别把这半句当成
    ///    `.planGone` 的理由 —— 另一条空路（每份基数为 0）上 people ≥ 2、人名格还在、
    ///    还可能填着字，那里这句话逐字为假（`unnamedDriftAnswers` 的 ⑥ 就是它）。
    /// 后半段钉的是放行之后那一趟的**零写入**：空计划在 `logOwedShares` 的第一道 guard
    /// 上早退，库里仍是第一趟那两行、Σ 仍是那一趟的 8000 分（N = 3 时的 (N−1) × base）。
    @Test("空计划（人数拨回 1）⇒ planGone；放行那一趟零写入")
    func anEmptyPlanIsNotTheBlanksBeingNamed() throws {
        let m = try makeManager()
        var memory = AASplitIOUBridge.SheetMemory()
        let first = try log(m, ["张三", ""], 120, 3)
        memory.absorb(first)
        #expect(first.logged == 2)
        let unnamed = try #require(first.unnamedRow)
        #expect(unnamed.merchant == "其他人")

        // 人数 3 → 1：这一趟的计划整个是空的（⛔ 不是「只剩具名行」）。
        let shrunk = plan([], 120, 1)
        #expect(shrunk.isEmpty)
        #expect(AASplitIOUBridge.unnamedDrift(written: memory.writtenUnnamedMinor(code: "GBP"),
                                              planned: shrunk,
                                              code: "GBP") == .planGone)

        // 放行那一趟真跑一遍：零写入、零争议，⛔ 也没有第二行「其他人」。
        let second = try log(m, [], 120, 1)
        #expect(second.logged == 0)
        #expect(second.hitGuard.isEmpty)
        #expect(second.unnamedRow == nil)

        let all = rows(m)
        #expect(all.count == 2)
        #expect(Set(all.map(\.merchant)) == ["张三", "其他人"])
        #expect(minorSum(all) == 8000)
    }

    /// 撞守卫那一趟**⛔ 不交出**那一行：库里那一行不是这一趟写的，
    /// 交出去等于让 sheet 去删用户别处记的账（碑在 `OwedLog.unnamedRow`）。
    @Test("撞守卫那一趟：unnamedRow 为 nil（⛔ 不交出库里那一行）")
    func unnamedRowIsNilWhenTheSynthesizedRowHitsTheGuard() throws {
        let m = try makeManager()
        let first = try log(m, ["张三", ""], 120, 3)
        #expect(first.unnamedRow != nil)
        // 整桌原样再提交一遍 ⇒ 具名行与合成行双双撞 60 秒幂等守卫。
        let second = try log(m, ["张三", ""], 120, 3)
        #expect(second.logged == 0)
        #expect(second.hitGuard.map(\.name) == ["张三", "其他人"])
        #expect(second.unnamedRow == nil)
        #expect(rows(m).count == 2)
    }

    // MARK: ⭐ 占位名（按数据冻结 + 桶代表守卫）

    /// ⭐⭐ **占位名必须过得了 `merchantBuckets` 那道 `count >= 3` 的桶代表守卫。**
    ///
    /// 过不了的后果：IOU 页把「其他人」按拼写裂成好几行、好几个余额，而屏幕上
    /// 没有任何东西解释为什么。⇒ 六语候选逐个钉：`normalizeMerchant` 之后非空且 ≥3 字符。
    /// ⚠️ `normalizeMerchant` 会把纯标点/纯数字的名字整段抹掉 —— 非空这一半钉的是它。
    @Test("六语占位名：normalizeMerchant 后非空且 ≥3 字符（桶代表守卫过得去）")
    func placeholderCandidatesSurviveMerchantBucketing() {
        let candidates = AASplitIOUBridge.othersNameCandidates
        #expect(!candidates.isEmpty)
        for name in candidates {
            let normalized = TransactionManager.normalizeMerchant(name)
            if normalized.isEmpty {
                Issue.record("占位名「\(name)」被商户归一整段抹掉了 —— 它在 IOU 页上查无此人")
            }
            if normalized.count < 3 {
                Issue.record("占位名「\(name)」归一后只有 \(normalized.count) 个字符 —— 撞上 merchantBuckets 的 count >= 3 守卫")
            }
        }
        // 中/英两档逐字钉住（其余四语的译文在 part66，⛔ 这里不钉具体串）。
        #expect(candidates.contains("其他人"))
        #expect(candidates.contains("Others"))
    }

    /// ⭐ **占位名按数据冻结**：库里已经有一种拼写就沿用它，⛔ 不按当前界面语言取值。
    /// 病灶：换过语言的账本会长出最多六个互不合桶的「其他人 / Others / Autres …」。
    @Test("占位名冻结：库里已有「Others」时，中文界面也沿用它")
    func othersNameFreezesToTheSpellingAlreadyInTheLedger() throws {
        let m = try makeManager()
        // 空账本 ⇒ 用当前界面语言那一个。
        #expect(AASplitIOUBridge.othersName(preferring: "zh-Hans", manager: m) == "其他人")
        #expect(AASplitIOUBridge.othersName(preferring: "en", manager: m) == "Others")

        _ = try m.save(amount: 40, currency: "GBP", merchant: "Others",
                       category: "其他", entryKind: LedgerEntryKind.loanOut.rawValue)
        #expect(AASplitIOUBridge.othersName(preferring: "zh-Hans", manager: m) == "Others",
                "换过语言的账本长出了第二种拼写 —— IOU 页上那堆钱会裂成两行")
        // 落库那一趟也跟着冻结后的那个串走（屏上写什么就落什么）。
        _ = try AASplitIOUBridge.logOwedShares(
            plan(["", ""], 120, 3, others: AASplitIOUBridge.othersName(preferring: "zh-Hans",
                                                                       manager: m)),
            code: "GBP", date: Self.fixtureDay, splitSource: nil, manager: m)
        let after = rows(m)
        let frozen = after.filter { $0.merchant == "Others" }
        let stale = after.filter { $0.merchant == "其他人" }
        #expect(frozen.count == 2)
        #expect(stale.isEmpty, "落库用的不是屏上那个冻结后的拼写")
    }

    /// 冻结那一趟只认**借贷行**：一笔叫「Others」的普通消费⛔ 不算数
    /// （判据走 `LedgerQueryKind.loan.matches(stored:)`，⛔ 不是字符串比较）。
    @Test("占位名冻结：只认借贷档的行，普通消费同名不算数")
    func othersNameFreezeOnlyLooksAtLoanRows() throws {
        let m = try makeManager()
        _ = try m.save(amount: 12, currency: "GBP", merchant: "Others", category: "餐饮")
        #expect(AASplitIOUBridge.othersName(preferring: "zh-Hans", manager: m) == "其他人",
                "一笔同名的普通消费把占位名冻住了 —— 判据接的不是借贷档")
        // 借贷档的回款行（`loanRepay`）同样算数：`.loan` 一档对两档。
        _ = try m.save(amount: -12, currency: "GBP", merchant: "Others", category: "餐饮",
                       entryKind: LedgerEntryKind.loanRepay.rawValue)
        #expect(AASplitIOUBridge.othersName(preferring: "zh-Hans", manager: m) == "Others")
    }

    // MARK: ⭐ 欠账行的日期 = 这一笔的日期（2026-09-22 用户拍板）

    /// ⭐⭐ 「每次这样 AI 记 AA 账的时候都把日期记下来，一定要有」。
    ///
    /// 改动前 `AASplitSheet` 的调用点**不递日期**，`logOwedShares` 吃自己那个
    /// `date: Date = Date()` 默认值 ⇒ 借出借入页上那几行印的恒是**按下按钮那一刻**，
    /// 句子里说的「昨天 / 上周六」、用户在表单日期格里亲手挑的那一天全都没跟过来 ——
    /// 同一顿饭的「我那份」和「别人欠我的那几份」于是分在两天上。
    /// ⚠️ 这一条钉的是**桥那一半**；接线那一句（`AASplitSheet` 的 `date` 透传）在视图里，
    ///   单测够不着，如实登记（同这个 suite 里 `commitUse` 那道门的接线）。
    @Test("⭐ 欠账行的日期就是传进去的那一天，⛔ 不是「现在」")
    func loggedRowsCarryTheGivenDate() throws {
        let m = try makeManager()
        // 2026-09-13 12:00 Europe/London（固定锚点，⛔ 别用 `Date()` —— 期望值会随日子漂）。
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        let spendDay = try #require(calendar.date(
            from: DateComponents(year: 2026, month: 9, day: 13, hour: 12)))

        _ = try AASplitIOUBridge.logOwedShares(plan(["小王", "浜哥"], 120, 4),
                                               code: "GBP", date: spendDay, splitSource: nil, manager: m)
        let written = rows(m)
        #expect(written.count == 3, "具名两行 + 合成行「其他人」")
        for row in written where row.date != spendDay {
            Issue.record("「\(row.merchant)」那行欠账落的是 \(row.date)，不是这一笔的日期")
        }
        // 反证：那几行不是「现在」—— 否则这条断言在改动前也会绿。
        for row in written where calendar.isDate(row.date, inSameDayAs: Date()) {
            Issue.record("「\(row.merchant)」那行欠账落在今天 —— 日期没跟过来")
        }
        // `createdAt` 照旧是**记账时刻**（⛔ 不跟着 `date` 走，它是幂等守卫的锚）。
        for row in written where !calendar.isDate(row.createdAt, inSameDayAs: Date()) {
            Issue.record("「\(row.merchant)」那行的 createdAt 被日期带跑了")
        }
    }

    /// ⭐ 60 秒幂等守卫与这一格日期的关系（**实读 `TransactionManager.save` 的谓词，⛔ 不猜**）。
    ///
    /// 那道守卫是**合取**：60 秒的窗口锚在 `createdAt`（记账时刻，恒是落库那一刻），
    /// 但它**同时**要求两行的 `date` 落在同一个自然日。⇒
    /// · 同一批人、同一天，60 秒内再记一次 ⇒ 照旧撞守卫，一行都不多；
    /// · 换成另一天 ⇒ **不撞**，真落第二批行 —— 只在真是另一天的另一顿时这才对（同一顿改过日期
    ///   后 60 秒内原样重录也不撞，那是 `SheetMemory` 跨呈现没有兜底那条旧债，碑在 `AASplitSheet.date`）。
    /// ⚠️ 这一条钉的是守卫那两条**行为**（同日撞、异日不撞）；碑的措辞不归它管。
    @Test("⭐ 同一批人换个日期再记：不撞 60 秒守卫（守卫还要求同一个自然日）")
    func theGuardAlsoLooksAtTheDay() throws {
        let m = try makeManager()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        let firstDay = try #require(calendar.date(
            from: DateComponents(year: 2026, month: 9, day: 13, hour: 12)))
        let secondDay = try #require(calendar.date(byAdding: .day, value: 1, to: firstDay))

        let first = try AASplitIOUBridge.logOwedShares(plan(["小王"], 120, 3),
                                                       code: "GBP", date: firstDay, splitSource: nil, manager: m)
        #expect(first.logged == 2)
        // 同一天原地重跑：两行全部撞守卫，库里一行都不多。
        let again = try AASplitIOUBridge.logOwedShares(plan(["小王"], 120, 3),
                                                       code: "GBP", date: firstDay, splitSource: nil, manager: m)
        #expect(again.logged == 0)
        #expect(again.hitGuard.count == 2)
        #expect(rows(m).count == 2)
        // 换一天：`date` 那一维不再同日 ⇒ 谓词不成立 ⇒ 真落第二批。
        let nextDay = try AASplitIOUBridge.logOwedShares(plan(["小王"], 120, 3),
                                                         code: "GBP", date: secondDay, splitSource: nil, manager: m)
        #expect(nextDay.logged == 2)
        #expect(nextDay.hitGuard.isEmpty)
        #expect(rows(m).count == 4)
    }
}

// MARK: - ⭐ 外部预填（三档 · 归属 · 放行闸）—— 2026-09-21

/// 「记账助手」里粘一份名单 → 名单跟着草稿进表单 → 表单开这张 sheet 时递进来。
///
/// ⭐ 这一族钉的是 `AASplitPrefill` 的几支纯函数与 `AASplit.payerOnlyRemainder`。
/// 抽成纯函数正是为了让它们有机器读者：`plannedShares` / `owedSection` 都是 View 里的私有件，
/// 单测结构上够不着（`shouldLog` 头上那块碑记着「改判唯一的行为改动一个机器读者都没有」那次实栽）。
///
/// ⭐⭐ 用户的三条口径各有一条会红的断言：
///   · 名单默认含我 ⇒ `seed(24 个名字).people == 24`，**不是 25**；
///   · 名单里没有我的两档都表达得了 ⇒ `peopleValue` 的「算我一份」= K + 1、「不算」= K；
///   · 手点 AA 那条老路不变 ⇒ `.notSeeded` 档逐字等于旧写法，人数 1…50 穷举。
struct AASplitPrefillTests {

    private let names24: [String] = (0..<24).map { (i: Int) -> String in "P\(i)" }

    /// 一批份额的合计，**在最小单位上加**（⛔ 不在 Double 上加）。
    private func minor(_ shares: [AASplitIOUBridge.OwedShare], _ code: String = "GBP") -> Double {
        shares.reduce(0.0) { $0 + MoneyRounding.toMinorUnits($1.amount, code: code) }
    }

    // MARK: 算术：只垫钱、不算一份

    @Test("只垫钱那一档：零头 + n × 每份 逐分等于总额，且零头恒 ≥ 0")
    func payerOnlyRemainderSumsToTotal() {
        for code in ["GBP", "JPY"] {
            for total in [110.0, 120.0, 100.0, 0.05, 999.99] {
                for n in 1...AASplit.maxPeople {
                    let r = AASplit.payerOnlyRemainder(total: total, n: n, code: code)
                    let base = MoneyRounding.toMinorUnits(total, code: code) / Double(n)
                    let each = base.rounded(.down)
                    let sum = MoneyRounding.toMinorUnits(r, code: code) + Double(n) * each
                    if sum != MoneyRounding.toMinorUnits(total, code: code) {
                        Issue.record("零头 + n × 每份 ≠ 总额：\(code) \(total) ÷ \(n)")
                    }
                    if r < 0 { Issue.record("零头为负：\(code) \(total) ÷ \(n)") }
                }
            }
        }
    }

    @Test("除得尽时零头就是 0 —— 那是正确答案，⛔ 不是「算不出来」")
    func payerOnlyRemainderIsZeroWhenEven() {
        #expect(AASplit.payerOnlyRemainder(total: 120, n: 24, code: "GBP") == 0)
        // £110 ÷ 24：每份 458 便士，24 × 458 = 10992，零头 8 便士。
        #expect(MoneyRounding.toMinorUnits(AASplit.payerOnlyRemainder(total: 110, n: 24, code: "GBP"),
                                           code: "GBP") == 8)
    }

    @Test("⭐ 只垫钱那一档落 n 行（⛔ 不是 n − 1），满格时没有合成行")
    func abstainLogsEveryNameOnce() {
        for n in 1...AASplitPrefill.maxSeedNames {
            let names = (0..<n).map { (i: Int) -> String in "P\(i)" }
            let s = AASplitIOUBridge.shares(names: names, total: 110, people: n, rows: n,
                                            code: "GBP", othersName: "其他人")
            let base = (MoneyRounding.toMinorUnits(110, code: "GBP") / Double(n)).rounded(.down)
            if base > 0 {
                if s.count != n { Issue.record("n = \(n) 时落了 \(s.count) 行，应为 n 行") }
                if minor(s) != Double(n) * base { Issue.record("n = \(n) 时 Σ ≠ n × base") }
                if s.contains(where: \.isUnnamed) { Issue.record("n = \(n) 满格时不该有合成行") }
            }
        }
    }

    /// ⚠️ 既有那条穷举（`blanks ∈ 0...(n−1)` ⇒ `named ≤ n−1`）结构上扫不到 `named == rows == n`
    /// 那一档 —— 「只垫钱」正是它的盲区，所以在这里另起一层。
    @Test("⭐ 只垫钱那一档清空一格 / 重名：仍是 n 行、Σ 不变（⛔ 不许静默少记一份）")
    func abstainWithBlankOrDuplicateKeepsEveryShare() {
        let base = (MoneyRounding.toMinorUnits(110, code: "GBP") / 24.0).rounded(.down)
        var blank = names24
        blank[23] = ""
        let a = AASplitIOUBridge.shares(names: blank, total: 110, people: 24, rows: 24,
                                        code: "GBP", othersName: "其他人")
        #expect(a.count == 24)
        #expect(minor(a) == 24 * base)
        #expect(a.last?.isUnnamed == true)
        // 重名：去重之后具名只剩 23 个 —— 旧公式 `k = (n−1) − named` 在这里是 0，
        // 会**静默少记一份钱**且没有合成行把它显出来。显式 rows 之后多一行可见的「其他人」。
        var dup = names24
        dup[23] = "P0"
        let b = AASplitIOUBridge.shares(names: dup, total: 110, people: 24, rows: 24,
                                        code: "GBP", othersName: "其他人")
        #expect(b.count == 24)
        #expect(minor(b) == 24 * base, "重名时少记了一份 —— rows 没接上")
        #expect(b.last?.isUnnamed == true)
    }

    @Test("三档各自逐分加成总额")
    func everyAttributionSumsToTotal() {
        let code = "GBP"
        let totalMinor = MoneyRounding.toMinorUnits(110, code: code)
        for k in 1...AASplitPrefill.maxSeedNames {
            // 名单含我：people = K
            let n1 = k
            if n1 >= 2 {
                let sum = MoneyRounding.toMinorUnits(AASplit.share(total: 110, n: n1, code: code), code: code)
                    + Double(n1 - 1) * MoneyRounding.toMinorUnits(AASplit.othersShare(total: 110, n: n1, code: code), code: code)
                if sum != totalMinor { Issue.record("名单含我 K = \(k) 加不成总额") }
            }
            // 我不在名单里但算一份：people = K + 1
            let n2 = k + 1
            let sum2 = MoneyRounding.toMinorUnits(AASplit.share(total: 110, n: n2, code: code), code: code)
                + Double(n2 - 1) * MoneyRounding.toMinorUnits(AASplit.othersShare(total: 110, n: n2, code: code), code: code)
            if sum2 != totalMinor { Issue.record("算我一份 K = \(k) 加不成总额") }
            // 我只垫钱：n = K，K 份全是欠账
            let each = (totalMinor / Double(k)).rounded(.down)
            let sum3 = MoneyRounding.toMinorUnits(AASplit.payerOnlyRemainder(total: 110, n: k, code: code), code: code)
                + Double(k) * each
            if sum3 != totalMinor { Issue.record("只垫钱 K = \(k) 加不成总额") }
        }
    }

    // MARK: 播种

    @Test("⭐⭐ 名单默认含我：24 个名字 ⇒ 人数 24（⛔ 不是 25）")
    func seedPeopleIsListLength() {
        let s = AASplitPrefill.seed(names: names24, fallbackPeople: nil)
        // 2026-09-20 用户明令的机器读者：「不用在代码里默认多加一个『我』」。
        #expect(s.people == 24, "名单长度就是人数 —— ⛔ 不许默认多加一个「我」")
        #expect(s.people != 25)
        #expect(s.nameCount == 24)
        #expect(s.attribution == .undecided, "起手必须是未裁定 —— App 不许替用户猜谁是他")
        #expect(Array(s.fields.prefix(24)) == names24)
        #expect(s.fields.count == AASplitPrefill.slots)
    }

    @Test("播种：一个名字合法（下限 1）；超上限 / 空名单整份作废退回老路")
    func seedBounds() {
        let one = AASplitPrefill.seed(names: ["小王"], fallbackPeople: nil)
        #expect(one.people == 1)
        #expect(one.attribution == .undecided)
        let fifty = (0..<50).map { (i: Int) -> String in "P\(i)" }
        let over = AASplitPrefill.seed(names: fifty, fallbackPeople: nil)
        #expect(over.attribution == .notSeeded, "超上限要整份作废，⛔ 不截断")
        #expect(over.nameCount == 0)
        let empty = AASplitPrefill.seed(names: ["  ", ""], fallbackPeople: nil)
        #expect(empty.attribution == .notSeeded)
        #expect(empty.people == 2, "没递名单时起手 2 个人（sheet 那块碑）")
        // ⛔ 不去重：重名留着，K 不变。
        let dup = AASplitPrefill.seed(names: ["小王", "小王", "浜哥"], fallbackPeople: nil)
        #expect(dup.people == 3)
    }

    /// 2026-09-30 合并后运行时实拍打出来的（F-02）：带名单半屏起手时，必须先点的归属那一节整节在折线以下，
    /// 「用这个数」灰着、屏上看不出为什么。判据只认 `seed` 给的那一档 —— 名单不合格整份退回老路时跟着半屏。
    @Test("⭐ 起手档：带名单满屏；老路（没递名单 / 名单不合格退回老路）照旧半屏")
    func opensFullHeightOnlyWhenSeeded() {
        let rosterOf24 = AASplitPrefill.seed(names: names24, fallbackPeople: nil)
        #expect(AASplitPrefill.opensFullHeight(rosterOf24.attribution), "带名单必须满屏起手")
        let rosterOfOne = AASplitPrefill.seed(names: ["小王"], fallbackPeople: nil)
        #expect(AASplitPrefill.opensFullHeight(rosterOfOne.attribution), "一个名字也是名单（下限 1）")
        let noRoster = AASplitPrefill.seed(names: [], fallbackPeople: 3)
        #expect(AASplitPrefill.opensFullHeight(noRoster.attribution) == false, "老路照旧半屏起手")
        let blanks = AASplitPrefill.seed(names: ["  ", ""], fallbackPeople: nil)
        #expect(AASplitPrefill.opensFullHeight(blanks.attribution) == false, "空名单退回老路，跟着半屏")
        let fifty = (0..<50).map { (i: Int) -> String in "P\(i)" }
        let over = AASplitPrefill.seed(names: fifty, fallbackPeople: nil)
        #expect(AASplitPrefill.opensFullHeight(over.attribution) == false, "超上限退回老路，跟着半屏")
    }

    // MARK: 老路一个像素不变（裁定二的机器读者）

    @Test("⭐⭐ 老路：屏上格数 / 进计划的名字 / 落库行数 逐字等于旧写法（人数 1…50 穷举）")
    func oldPathIsUnchanged() {
        let fields = (0..<AASplitPrefill.slots).map { (i: Int) -> String in "N\(i)" }
        for people in 1...AASplit.maxPeople {
            let visible = AASplitPrefill.visibleRowCount(people: people, attribution: .notSeeded,
                                                         slots: AASplitPrefill.slots)
            if visible != max(0, people - 1) { Issue.record("老路 people = \(people) 格数变了") }
            let planned = AASplitPrefill.plannedNames(fields: fields, people: people,
                                                      attribution: .notSeeded, slots: AASplitPrefill.slots)
            if planned != Array(fields.prefix(max(0, people - 1))) {
                Issue.record("老路 people = \(people) 进计划的名字变了")
            }
            if AASplitPrefill.plannedRowCount(people: people, attribution: .notSeeded) != max(0, people - 1) {
                Issue.record("老路 people = \(people) 行数变了")
            }
        }
        #expect(AASplitPrefill.isSettled(.notSeeded), "老路那一档在闸上零变化")
    }

    // MARK: 三档的格数、计划与闸

    @Test("格数：未裁定 / 含我 / 只垫钱 = people；算我一份 = people − 1；恒 ≤ 槽数")
    func visibleRowCountPerAttribution() {
        let slots = AASplitPrefill.slots
        #expect(AASplitPrefill.visibleRowCount(people: 24, attribution: .undecided, slots: slots) == 24)
        #expect(AASplitPrefill.visibleRowCount(people: 24, attribution: .row(3), slots: slots) == 24)
        #expect(AASplitPrefill.visibleRowCount(people: 24, attribution: .notInListAbstain, slots: slots) == 24)
        #expect(AASplitPrefill.visibleRowCount(people: 25, attribution: .notInListSharing, slots: slots) == 24)
        // 越界就是 `$owedNames[index]` 真机崩 —— 人数被拖到 50 也不许超出槽数。
        for people in 1...AASplit.maxPeople {
            for a in [AASplitPrefill.MeAttribution.undecided, .row(0), .notInListAbstain, .notInListSharing] {
                if AASplitPrefill.visibleRowCount(people: people, attribution: a, slots: slots) > slots {
                    Issue.record("people = \(people) 时屏上格数超出槽数")
                }
            }
        }
    }

    @Test("⭐ 未裁定 ⇒ 结构上没有计划（⛔ 不靠按钮灰着）")
    func undecidedHasNoPlan() {
        #expect(AASplitPrefill.plannedRowCount(people: 24, attribution: .undecided) == 0)
        let fields = names24 + Array(repeating: "", count: AASplitPrefill.slots - 24)
        #expect(AASplitPrefill.plannedNames(fields: fields, people: 24, attribution: .undecided,
                                            slots: AASplitPrefill.slots).isEmpty)
        #expect(AASplitPrefill.isSettled(.undecided) == false)
    }

    @Test("⭐ 名单含我：点中的那一格被摘掉（我不欠我自己），落 K − 1 行")
    func rowAttributionDropsMe() {
        let fields = names24 + Array(repeating: "", count: AASplitPrefill.slots - 24)
        let planned = AASplitPrefill.plannedNames(fields: fields, people: 24, attribution: .row(7),
                                                  slots: AASplitPrefill.slots)
        #expect(planned.count == 23)
        #expect(planned.contains("P7") == false, "点成「我」的那一格落进了欠账")
        #expect(AASplitPrefill.plannedRowCount(people: 24, attribution: .row(7)) == 23)
    }

    @Test("⭐ 任何一档：进计划的名字数 ≤ 行数（⛔ 不许静默多记钱）")
    func plannedNamesNeverExceedRows() {
        let fields = (0..<AASplitPrefill.slots).map { (i: Int) -> String in "N\(i)" }
        let all: [AASplitPrefill.MeAttribution] = [.notSeeded, .undecided, .row(0), .row(10),
                                                   .notInListSharing, .notInListAbstain]
        for people in 1...AASplit.maxPeople {
            for raw in all {
                let a = AASplitPrefill.normalized(raw, people: people, slots: AASplitPrefill.slots)
                let names = AASplitPrefill.plannedNames(fields: fields, people: people, attribution: a,
                                                        slots: AASplitPrefill.slots)
                let rows = AASplitPrefill.plannedRowCount(people: people, attribution: a)
                if names.count > rows {
                    Issue.record("people = \(people) 时名字 \(names.count) > 行数 \(rows)")
                }
            }
        }
    }

    @Test("选档后的人数：算我一份 = K + 1（全仓唯一一处 +1，来自用户亲手选）；其余 = K")
    func peopleValuePerAttribution() {
        #expect(AASplitPrefill.peopleValue(nameCount: 24, attribution: .row(0)) == 24)
        #expect(AASplitPrefill.peopleValue(nameCount: 24, attribution: .notInListAbstain) == 24)
        #expect(AASplitPrefill.peopleValue(nameCount: 24, attribution: .notInListSharing) == 25)
        // 上限：49 个名字「算我一份」= 50 = Stepper 上界，刚好成立。
        #expect(AASplitPrefill.peopleValue(nameCount: 49, attribution: .notInListSharing) == 50)
        // 一个名字「算我一份」= 两个人的 AA（下限 1 的正当理由）。
        #expect(AASplitPrefill.peopleValue(nameCount: 1, attribution: .notInListSharing) == 2)
        #expect(AASplitPrefill.peopleValue(nameCount: 24, attribution: .undecided) == nil)
        #expect(AASplitPrefill.peopleValue(nameCount: 24, attribution: .notSeeded) == nil)
    }

    @Test("人数被拨小后「我那一行」越界 ⇒ 折回未裁定（闸重新关上），⛔ 不静默夹到最后一行")
    func normalizedFoldsOutOfRangeRow() {
        let slots = AASplitPrefill.slots
        #expect(AASplitPrefill.normalized(.row(20), people: 24, slots: slots) == .row(20))
        #expect(AASplitPrefill.normalized(.row(20), people: 10, slots: slots) == .undecided)
        #expect(AASplitPrefill.normalized(.notInListAbstain, people: 3, slots: slots) == .notInListAbstain)
    }

    @Test("结果行：只垫钱那一档看总额；其余每一档（含老路）逐字等于 canUse")
    func resultValueJudgment() {
        // 只垫钱：我的那份是零头、可能是 0 —— 总额填着就印（印 £0.00 是真话）。
        #expect(AASplitPrefill.showsResultValue(total: 120, canUse: false, attribution: .notInListAbstain))
        #expect(AASplitPrefill.showsResultValue(total: 0, canUse: false, attribution: .notInListAbstain) == false)
        // ⭐⭐ 老路一个像素不变（2026-09-21 审查打回第一版）：判据逐字是 canUse。
        //   「别人垫 + 就我一个」总额填着、我的那份 0 ⇒ 照旧印占位「—」（分叉时是「先填总额」，主干 2026-09-28 删成「—」），⛔ 不改印 £0.00。
        #expect(AASplit.myShare(total: 120, n: 1, code: "GBP", payerIsMe: false) == 0)
        for canUse in [true, false] {
            for a in [AASplitPrefill.MeAttribution.notSeeded, .undecided, .row(0), .notInListSharing] {
                if AASplitPrefill.showsResultValue(total: 120, canUse: canUse, attribution: a) != canUse {
                    Issue.record("非「只垫钱」档的结果行判据偏离了 canUse")
                }
            }
        }
    }

    @Test("⭐ 选档只改「我和名单的关系」：没拨过人数时得 K / K + 1")
    func peopleAfterPickDefaults() {
        #expect(AASplitPrefill.peopleAfterPick(people: 24, from: .undecided, to: .row(3), nameCount: 24) == 24)
        #expect(AASplitPrefill.peopleAfterPick(people: 24, from: .undecided, to: .notInListAbstain, nameCount: 24) == 24)
        #expect(AASplitPrefill.peopleAfterPick(people: 24, from: .undecided, to: .notInListSharing, nameCount: 24) == 25)
        // 「算我一份」与「含我」来回切：人数一增一减，不多出空格、也不多出「其他人」。
        #expect(AASplitPrefill.peopleAfterPick(people: 25, from: .notInListSharing, to: .row(0), nameCount: 24) == 24)
        #expect(AASplitPrefill.peopleAfterPick(people: 24, from: .row(0), to: .notInListSharing, nameCount: 24) == 25)
        // 顶破上限 ⇒ nil（调用方什么都不做、⛔ 不夹）。
        #expect(AASplitPrefill.peopleAfterPick(people: 49, from: .undecided, to: .notInListSharing, nameCount: 49) == 50)
        #expect(AASplitPrefill.peopleAfterPick(people: 50, from: .undecided, to: .notInListSharing, nameCount: 49) == nil)
        #expect(AASplitPrefill.peopleAfterPick(people: 24, from: .undecided, to: .undecided, nameCount: 24) == nil)
    }

    @Test("⭐ 选档不吞手拨出来的格子（审查打回第一版：点「这是我」会把人数顶回 K）")
    func peopleAfterPickKeepsManualRows() {
        // 3 个名字、手拨到 5、在第 4 / 5 格手填了人 ⇒ 选任何一档都不许把那两格收掉。
        #expect(AASplitPrefill.peopleAfterPick(people: 5, from: .undecided, to: .row(0), nameCount: 3) == 5)
        #expect(AASplitPrefill.peopleAfterPick(people: 5, from: .undecided, to: .notInListAbstain, nameCount: 3) == 5)
        #expect(AASplitPrefill.peopleAfterPick(people: 5, from: .undecided, to: .notInListSharing, nameCount: 3) == 6)
        // 拨小的照旧回到名单长度（名单里的人不许因为拨小而消失）。
        #expect(AASplitPrefill.peopleAfterPick(people: 2, from: .undecided, to: .row(0), nameCount: 3) == 3)
    }

    // MARK: 跨模块

    /// ⭐⭐ 切段器的上限、预填的上限、屏上人名格数 —— 必须是同一个事实。
    @Test("⭐⭐ 三处上限同源：切段器 == 预填 == 屏上格数 == maxPeople − 1")
    func ceilingsAgree() {
        #expect(AASplitPrefill.slots == AASplit.maxPeople - 1)
        #expect(AASplitPrefill.maxSeedNames == AASplitPrefill.slots)
        #expect(LedgerSentenceRules.maxSplitNames == AASplitPrefill.maxSeedNames)
    }
}

// MARK: - 欠账那几行的日期（2026-09-22 用户点名）

/// ⭐⭐ 用户原话：「**每次这样 AI 记 AA 账的时候都把日期记下来，一定要有**」。
///
/// **病灶**（改动前）：`AASplitSheet` 根本不知道这笔账是哪天的，`AASplitIOUBridge.logOwedShares`
/// 于是吃下自己那个 `date: Date = Date()` ⇒ 说「上周五我垫了 110 镑羽毛球场地费，AA」时，
/// 表单那一笔落在**上周五**（草稿的日期一路播到表单那一格），桥写的 K 行欠账却全落在**今天**
/// —— 同一次掏钱被劈成两天；跨月时还会被劈进两个月的合计
/// （`loanOut.countsTowardSpending == true`）。那正是宪章⑨「同一数据两处显示必须同口径」。
///
/// **修法**：`AASplitSheet` 多一格**必填**的 `date`（表单日期那一格的现值，⛔ 无默认值 ——
/// 漏传当场编译红，同 `shares(names:…)` 的 `rows:` 那条先例），原样传给桥。
/// ⚠️ 桥那一格的 `= Date()` 当时**留着**（只服务于手拼夹具）——「一定要有」这件事不靠它，靠的是 sheet 那一道
///   编译红 + 下面这几条断言。2026-10-01 起那个默认值也去掉了（PROJECT.md §7-118 ①：留着它，照旧碑把
///   调用点的 `date: date` 当多余实参删掉照样编得过）⇒ 桥这一侧漏传同样当场编译红。
///
/// ⚠️ 这里钉的是**桥这一侧**（纯粹的写入路径，单测够得着）。表单那一格 → sheet 那一格
///   的接线是一句 View 里的实参（`AddTransactionFormView.aaSplitSheet`），SwiftUI 的视图
///   状态进不了单测 —— 那半句如实登记为未覆盖，⛔ 别假装钉住了。
@MainActor
struct AASplitOwedRowDateTests {

    private func makeManager(_ label: String = #function) throws -> TransactionManager {
        let suite = "AASplitOwedRowDateTests.\(label).\(UUID().uuidString)"
        UserDefaults.standard.removePersistentDomain(forName: suite)
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        return TransactionManager(context: ModelContext(container),
                                  defaults: UserDefaults(suiteName: suite)!)
    }

    private func rows(_ m: TransactionManager) -> [Transaction] {
        m.rangeTransactions(from: .distantPast, to: .distantFuture)
    }

    /// 那顿饭是**上周五**：£120 · 3 人 · 我垫 · 名字 [张三, 空] ⇒ 具名行 + 合成行各一。
    private func plan() -> [AASplitIOUBridge.OwedShare] {
        AASplitIOUBridge.shares(names: ["张三", ""], total: 120, people: 3,
                                rows: 2, code: "GBP", othersName: "其他人")
    }

    /// 这顿饭那一天。⚠️ **固定时刻，⛔ 不用相对日期** —— 本仓有一条实栽的纪律：
    /// 算出来的日期会跟着跑测试那天漂（`MonthPeriodTests` 那两条就是靠钉时区才稳的）。
    /// 这个数是 2001 参考纪元后 8×10⁸ 秒（UTC 落在 2026-05-09），只要求「在过去、不跨闰秒」。
    private static let billDay = Date(timeIntervalSinceReferenceDate: 800_000_000)

    /// ⭐⭐ **每一行欠账都落在那笔账那一天**（⛔ 不是「现在」）。
    @Test("⭐⭐ 欠账行的日期 = 这笔账那一天")
    func owedRowsCarryTheEntryDate() throws {
        let m = try makeManager()
        let day = Self.billDay
        let log = try AASplitIOUBridge.logOwedShares(plan(), code: "GBP", date: day, splitSource: nil, manager: m)
        #expect(log.logged == 2)
        let all = rows(m)
        #expect(all.count == 2)
        for row in all where row.date != day {
            Issue.record("「\(row.merchant)」那一行落在 \(row.date)，不是这笔账那一天")
        }
        // ⚠️ 合成行也一样 —— 它和具名行是同一次掏钱。
        let others = all.filter { $0.merchant == "其他人" }
        #expect(others.count == 1)
        #expect(others.first?.date == day)
    }

    /// ⭐ **`createdAt` 仍然是落库那一刻** —— 它是 60 秒幂等守卫的唯一时间锚，
    /// ⛔ 不许跟着交易日期往回走（往回走会把守卫整个关掉，碑在 `TransactionManager` 导入那一段）。
    @Test("⭐ 交易日期往回走，createdAt 仍是现在（幂等守卫的锚不许动）")
    func createdAtStaysAtTheMomentOfWriting() throws {
        let m = try makeManager()
        let before = Date()
        _ = try AASplitIOUBridge.logOwedShares(plan(), code: "GBP",
                                               date: Self.billDay, splitSource: nil, manager: m)
        for row in rows(m) {
            #expect(row.date == Self.billDay)
            // ⚠️ 留 1 秒余量：这里比的是「有没有跟着交易日期往回走几个月」，⛔ 不是时钟精度。
            if row.createdAt < before.addingTimeInterval(-1) {
                Issue.record("「\(row.merchant)」的 createdAt 跟着交易日期往回走了：\(row.createdAt)")
            }
        }
    }

    /// ⭐ 守卫照旧管用：同一趟提交两遍（同一个日期）⇒ 第二遍全部撞守卫、**一行都不新增**。
    /// ⚠️ 这一条挡的是「把日期往回挪之后守卫失灵」那种最贵的回归 —— 失灵 = 每按一次多记一份钱。
    @Test("⭐ 同一天同一趟提交两遍 ⇒ 第二遍全部撞守卫，零新增")
    func theDuplicateGuardStillFiresOnAnOlderDate() throws {
        let m = try makeManager()
        let first = try AASplitIOUBridge.logOwedShares(plan(), code: "GBP",
                                                       date: Self.billDay, splitSource: nil, manager: m)
        #expect(first.logged == 2)
        let second = try AASplitIOUBridge.logOwedShares(plan(), code: "GBP",
                                                        date: Self.billDay, splitSource: nil, manager: m)
        #expect(second.logged == 0)
        #expect(second.hitGuard.count == 2)
        #expect(rows(m).count == 2)
    }

    /// ⭐ 换一天就**不是**同一笔：守卫那道谓词里「同一天」这一维还在。
    /// ⛔ 别把上面那条读成「桥永远不会重记」—— 两顿不同日子的同价饭是两笔真账。
    /// ⚠️ 隔 3 天只是**留宽**、⛔ 不是一条纪律：`billDay` 是固定常量（2026-05-09 06:13:20 UTC），
    ///   那一窗里没有任何已知时区切换 UTC 偏移，+1 天同样必定跨日；真正对回拨免疫的写法是
    ///   `Calendar.date(byAdding: .day, value: 1)`（同文件 `theGuardAlsoLooksAtTheDay`）。
    ///   ⚠️ 真撞上同一个日历日也**不是假绿**：守卫会开火 ⇒ `logged == 0` ⇒ 下面两条断言当场红。
    @Test("⭐ 换一天 ⇒ 是另一笔真账（守卫的「同一天」那一维还在）")
    func anotherDayIsAnotherEntry() throws {
        let m = try makeManager()
        _ = try AASplitIOUBridge.logOwedShares(plan(), code: "GBP",
                                               date: Self.billDay, splitSource: nil, manager: m)
        let next = try AASplitIOUBridge.logOwedShares(
            plan(), code: "GBP", date: Self.billDay.addingTimeInterval(3 * 86_400), splitSource: nil, manager: m)
        #expect(next.logged == 2)
        #expect(rows(m).count == 4)
    }
}
