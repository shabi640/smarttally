// 文件名: WidgetModuleSnapshot.swift
//
// 快照里那两格**模块状态**（`savingsGoal` / `outstandingClaimCount`）的
// **唯一判据**（2026-08-19 轮 R-S）。
//
// **纯 Foundation**：零 SwiftUI、零 SwiftData、零 UserDefaults 直读
//（对齐 `BudgetStore` / `SavingsGoalStore` / `CurrencyConversion` 的可单测约定）。
// 取数（fetch 存入行、fetch 垫付行、读两个开关）全在 `WidgetSnapshotWriter` 那一侧，
// 这里只回答「拿到这些之后，快照里那两格该是什么」—— 于是
// **「模块关闭时置 nil」这条契约有了一个跑得起来的读者**（`WidgetModuleSnapshotTests`）。
//
// ## ⭐⭐ 这个文件存在的全部理由：⛔ 不许长出第二份判据
//
// 「存钱目标此刻该显示哪一档」在全 App 只有一个判官：`SavingsGoalStore.goalLine`
//（镜像档 / 真存入档 / 整行不渲染，判据是**数据**不是设置）。概览卡那一行走它，
// 存入流水页那一行走它，**widget 快照也必须走它** —— 否则同一个事实在手机屏幕上和
// 主屏上会给出两句话（宪章⑨「同一数据两处显示必须同口径」）。
// 报销那一格同理：待回款的判据是 `ExpenseClaimLedger.outstanding`（垫付 且 未结清），
// 调用方筛好之后把**笔数**递进来，这里只负责那道开关闸。
//
// ## ⚠️ 模块开关这道闸为什么在这里、而不是在取数那一侧
//
// 两个都行，但只有放在纯函数里它才**测得到**：`WidgetSnapshotWriter.refresh` 自带
// 「测试进程一律不写快照」的守卫（那条守卫本身是对的，⛔ 别为了可测把它拆掉）。
// ⇒ 闸在这里，取数那侧照旧「先算再交给它」——多算一趟 fetch 的代价换一条会红的读者。
// ⚠️ 反过来说：调用方**不许**在自己那侧再判一次开关（那就是两处判据）。

import Foundation

enum WidgetModuleSnapshot {

    /// 镜像档的分子及其精度语境。nil = 这一期**比不了**（多币种堆叠 / 单币种但不是主币种
    /// / 这一期没有账），判据单点是 `BudgetStore.comparableSpent` + 「预算设了没有」。
    ///
    /// ⚠️ 三格必须一起来：`surplus` 决定档位，`currency`/`approx` 决定那句话怎么印
    ///（hero 带「≈」的月份这一行也带 —— 与概览卡 `savingsGoalState` 逐条同款）。
    struct BudgetBasis: Equatable {
        /// 本期净结余 = 预算 − 本期已花（可为负：花超了）。
        let surplus: Double
        /// 印这个数用哪一枚币（折算档 = 折算目标币；单币种直比档 = 那一枚）。
        let currency: String
        /// 差额是折算合计比出来的（= hero 带「≈」）。
        let approx: Bool
    }

    /// 快照里那两格的成品。
    struct Fields: Equatable {
        let savingsGoal: OverviewWidgetSnapshot.SavingsGoalState?
        let outstandingClaimCount: Int?
    }

    /// **两格一次裁定。**
    ///
    /// - Parameter savingsGoalOn: 存钱目标模块开着吗（`ModuleToggle.isOn(.savingsGoal)`）。
    /// - Parameter goal: 目标额（`SavingsGoalStore.amount`；nil = 没设）。
    /// - Parameter deposits: `SavingsGoalStore.deposited(_:)` 的产物（按币种分好的存入合计）。
    /// - Parameter mainCurrency: 主币种（`HomeCurrency.current`）。
    /// - Parameter budget: 镜像档的分子；nil = 镜像档整行不渲染。
    /// - Parameter expenseClaimsOn: 报销账模块开着吗（`ModuleToggle.isOn(.expenseClaims)`）。
    /// - Parameter outstandingClaimCount: `ExpenseClaimLedger.outstanding(_:).count`
    ///   —— **模块关着时调用方照样可以递真数进来**，这道闸负责把它盖掉。
    static func fields(savingsGoalOn: Bool,
                       goal: Double?,
                       deposits: [(currency: String, total: Double)],
                       mainCurrency: String,
                       budget: BudgetBasis?,
                       expenseClaimsOn: Bool,
                       outstandingClaimCount: Int) -> Fields {
        Fields(savingsGoal: savingsGoalOn
                   ? savingsState(goal: goal, deposits: deposits, mainCurrency: mainCurrency,
                                  budget: budget)
                   : nil,
               // ⚠️ 关着 = nil，**不是 0**（0 的意思是「开着、但一笔都没有」）。
               outstandingClaimCount: expenseClaimsOn ? outstandingClaimCount : nil)
    }

    /// 存钱目标那一行的原始金额与已裁定档位（模块开着才会走到这里）。
    ///
    /// 三档一一对应 `SavingsGoalStore.GoalLine`，⛔ 一个字都不自己判：
    /// · `.deposited` → 「已存入 X · 目标 Y」（**没有 `approx`** 是刻意的：真存入档只统计
    ///   主币种、零折算，给它带「≈」是在撤回一个从没做出的承诺）；
    /// · `.mirror`    → 「离存钱目标还差 X」/「存钱目标够了，还多 X」，币种与「≈」
    ///   继承预算行那次裁定；
    /// · `.hidden`    → nil（App 里那一行同样不渲染）。
    private static func savingsState(goal: Double?,
                                    deposits: [(currency: String, total: Double)],
                                    mainCurrency: String,
                                    budget: BudgetBasis?) -> OverviewWidgetSnapshot.SavingsGoalState? {
        guard let goal else { return nil }
        switch SavingsGoalStore.goalLine(deposits: deposits,
                                         mainCurrency: mainCurrency,
                                         budgetSurplus: budget?.surplus,
                                         goal: goal) {
        case .deposited(let total):
            return .deposited(total: total, goal: goal, currency: mainCurrency)
        case .mirror(let progress):
            // `goalLine` 只在 `budgetSurplus` 非 nil 时才落这一档 —— 这里的 `guard`
            // 结构上永远成立，写出来只是不想给编译器一个 `!`。
            guard let budget else { return nil }
            // 档位只由 goalLine 裁定；widget 只格式化，不再判预算或存入。
            // approx 保留折算语义，是否显示符号由读取进程的当前偏好决定。
            switch progress {
            case .toGo(let amount):
                return .toGo(amount: amount, currency: budget.currency, approximate: budget.approx)
            case .covered(let amount):
                return .covered(amount: amount, currency: budget.currency, approximate: budget.approx)
            }
        case .hidden:
            return nil
        }
    }
}
