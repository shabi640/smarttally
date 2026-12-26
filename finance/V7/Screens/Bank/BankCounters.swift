//
//  BankCounters.swift
//  finance · v7 屏幕组 U8 钱庄 —— 三个柜台的内容（20 借还 / 42 进账 / 43 金库）
//
//  每个柜台自己包一层 STFlow（kit.css 外边距：.blk 14、.sec 20 / 8、.rc 10、.goal 10、.sk 12 在里面折叠）；
//  外面那层 STFlow 只看到一整块，和上面胶囊（.streets margin-bottom 0）之间的距离 = 黑块自己的 14，和稿图一样。
//

import SwiftUI

// MARK: - 20 借还

/// 20 屏：黑块 → 别人欠我（4 张 · 点一行：收到了 / 催一下）→ 我欠别人 → 收回来的（本月）。
struct BankIOUsCounter: View {
    let model: BankIOUsModel
    var onRow: (BankRowTarget) -> Void

    var body: some View {
        STFlow {
            BankBlockView(block: model.block)
            STSectionHeader(L("别人欠我", "Owed to me"),
                            right: L("\(model.owedCount) 张 · 点一行：收到了 / 催一下",
                                     "\(BankCopy.plural(model.owedCount, "IOU")) · tap a row: received / nudge"))
            if model.owed.isEmpty {
                STNote(L("没有欠条。借出去的钱、AA 的那几份、等报销的垫付都在这儿。",
                         "No IOUs. Money you lent, split shares and claims waiting to be paid show up here."))
            } else {
                ForEach(model.owed) { g in BankReceiptView(group: g, onRow: onRow) }
            }
            if model.oweCount > 0 {
                STSectionHeader(L("我欠别人", "I owe"),
                                right: L("\(model.oweCount) 张欠条", BankCopy.plural(model.oweCount, "IOU")))
                ForEach(model.owe) { g in BankReceiptView(group: g, onRow: onRow) }
            }
            if model.receivedCount > 0 {
                STSectionHeader(L("收回来的", "Received"),
                                right: L("本月 \(model.receivedCount) 张", "\(model.receivedCount) this month"))
                ForEach(model.received) { g in BankReceiptView(group: g, onRow: onRow) }
            }
        }
    }
}

// MARK: - 42 进账

/// 42 屏：黑块 → 本月进账（3 张 · 发工资那天钱庄亮灯）一张小票 → 掌柜一句（发工资那天的电力建议）。
struct BankIncomeCounter: View {
    let model: BankIncomeModel
    var onRow: (BankRowTarget) -> Void

    var body: some View {
        STFlow {
            BankBlockView(block: model.block)
            STSectionHeader(L("本月进账", "This month's income"),
                            right: L("\(model.count) 张 · 发工资那天钱庄亮灯", "\(model.count) · the Bank lights up on payday"))
            if let r = model.receipt {
                BankReceiptView(group: r, onRow: onRow)
            } else {
                STNote(L("这个月还没有进账。工资、转账、利息、卖东西，点底下「记一笔进账」。",
                         "No income yet this month. Salary, transfers, interest, things sold: tap “Log income” below."))
            }
            if let k = model.keeper {
                STKeeperBubble(k.text, bold: k.bold)
            }
        }
    }
}

// MARK: - 43 金库

/// 43 屏：黑块 → 目标（2 个 · 右上 ＋ 加一个）一张一卡 → 本月存取一张小票。点目标卡 = 往这个目标存（44）。
struct BankVaultCounter: View {
    let model: BankVaultModel
    var onRow: (BankRowTarget) -> Void
    var onGoal: (UUID) -> Void

    var body: some View {
        STFlow {
            BankBlockView(block: model.block)
            STSectionHeader(L("目标", "Goals"),
                            right: L("\(model.goals.count) 个 · 右上 ＋ 加一个", "\(model.goals.count) · ＋ top right to add one"))
            if model.goals.isEmpty {
                STNote(L("还没有目标。右上 ＋ 开一个，不急的就不填日期。", "No goals yet. ＋ top right to add one; no rush, no date."))
            } else {
                ForEach(model.goals, id: \.id) { g in
                    Button { onGoal(g.id) } label: {
                        STGoalCard(name: g.card.name, by: g.card.by, have: g.card.have, want: g.card.want, on: g.card.on,
                                   left: g.card.left, pace: g.card.pace, done: g.card.done)
                    }
                    .buttonStyle(STPressStyle())
                    .stMargin(top: 10)
                }
            }
            STSectionHeader(L("本月存取", "This month"),
                            right: L("\(model.rowCount) 张", BankCopy.plural(model.rowCount, "receipt")))
            if let r = model.receipt {
                BankReceiptView(group: r, onRow: onRow)
            } else {
                STNote(L("这个月还没存、也没取。", "Nothing saved or taken out this month."))
            }
        }
    }
}
