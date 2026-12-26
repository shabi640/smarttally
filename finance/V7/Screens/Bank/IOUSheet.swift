//
//  IOUSheet.swift
//  finance · v7 屏幕组 U8 钱庄 —— 37 一张欠条（弹层，盖在 20 上；钱庄页托管，见 BankPage 文件头）
//
//  稿图 37：sheet({ title: '阿明 · 欠你 £24.00', sub: 'AA · 11.22 Nando’s 晚饭 · 四人平分 · 11 天了',
//               body: iouCard({ who, amt, what, no: 'No.IOU-0012' }),
//               btns: 「收到了 £24」(lime ✓)「催一下 · 发欠条图」(paper ⤴), foot: '收了一部分 · 改金额 · 删掉这张欠条(橙)' })
//  · 「11 天了」「No.IOU-…」由 UI 现算（E3 回报）：天数 = 欠条那天到今天；编号 = 全部欠条按日子排的第几张。
//  · 收到了 = `IOUEngine.settle` 全额 → 打一张绿色小票（`.printed`）；收了一部分 = 金额层 → `settle(amount)`；
//    改金额 = 金额层 → `editIOU`；删掉 = 先摆后果单子、橙色钮 → `deleteIOU`（可撤销）；催一下 = `IOUEngine.nudgeImage` → 系统分享。
//  · 我欠别人的那张（还挂着）：稿图 96（N3，`IOUOweSheet`）—— 欠条图「我 欠 小王」、这次还三档、「取消」「还了 £100」；
//    结清了的照旧是一张小票（借的 / 还了 / 还剩）+「好」。掌柜带来的部分还款金额落在「这次还」中间那一档。
//  · 报销那张走 48（`ClaimSheet`）。
//

import SwiftUI
import SwiftData

enum IOUSheetMode: Hashable {
    case main, partial, edit, delete
}

struct IOUSheet: View {
    let id: UUID
    var close: () -> Void

    @Environment(\.modelContext) private var context

    var body: some View {
        if let row = IOUEngine.row(id, context: context) {
            if row.kind == .claim {
                ClaimSheet(id: row.iouID, close: close)
            } else {
                IOUSheetBody(row: row, close: close)
            }
        } else {
            BankGoneSheet(close: close)
        }
    }
}

/// 这张欠条已经不在了（刚被删 / 撤销）。
struct BankGoneSheet: View {
    var close: () -> Void
    var body: some View {
        STBottomSheet(title: L("这张欠条不在了", "This IOU is gone"),
                      sub: L("可能刚被删了，或者撤销了", "It may have just been deleted or undone")) {
            EmptyView()
        } buttons: {
            STButton(L("好", "OK"), style: .lime, small: true, expand: true, action: close)
        }
    }
}

private struct IOUSheetBody: View {
    let row: IOURow
    var close: () -> Void

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @State private var mode: IOUSheetMode = .main
    @State private var amount: BankAmountText
    @State private var error: String?
    /// 96「这次还」（我欠别人、没结清时的主样子）：选的哪一档、中间那一档是掌柜带来的哪个数。
    @State private var owePick: IOUOweSheetModel.Pick = .all
    @State private var owePreset: Double?

    init(row: IOURow, close: @escaping () -> Void) {
        self.row = row
        self.close = close
        _amount = State(initialValue: BankAmountText(currency: row.currency))
        // AI 接口批 C3：掌柜带来的预填（`propose_iou`：开哪一档、金额填好；取走即清，按页上的钮才写）。
        if let p = AssistantPagePrefill.takeIOU(id: row.iouID) {
            if row.direction == .iOwe, p.mode == .partial || p.mode == .main {
                // N3 · 96：我欠别人的「还」都落在主样子的「这次还」上 —— 给了比还剩少的数 = 中间那一档选中、填好；
                // 没给（一次还清）= 全部。按「还了」才记（F3-13）。改金额 / 删掉照旧开那一层。
                let model = IOUOweSheetModel(row: row, number: 0, now: StreetClock.now(),
                                             prefill: p.mode == .partial ? p.amount : nil)
                _owePreset = State(initialValue: model.preset)
                _owePick = State(initialValue: model.pick)
            } else {
                _mode = State(initialValue: p.mode)
                if let v = p.amount { _amount = State(initialValue: BankAmountText(value: v, currency: row.currency)) }
            }
        }
    }

    /// 96：我欠别人、还挂着（结清了的照旧走 37 的主样子，只有「好」）。
    private var owesOpen: Bool { row.direction == .iOwe && row.settledAt == nil && row.amount > 0 }

    private var owed: Bool { row.direction == .owedToMe }
    private var c: String { row.currency }

    var body: some View {
        switch mode {
        case .main where owesOpen:
            IOUOweSheet(model: oweModel, error: error,
                        onPick: { owePick = $0; error = nil },
                        onCustom: { switchTo(.partial, prefill: nil) },
                        onPay: { settle(oweModel.payAmount) },
                        onCancel: close,
                        onEdit: { switchTo(.edit, prefill: row.original) },
                        onDelete: { switchTo(.delete, prefill: nil) })
        case .main:
            IOUMainSheet(row: row, number: BankIOUsModel.number(of: row.iouID, context: context), now: StreetClock.now(),
                         error: error, onSettle: settleAll, onNudge: nudge,
                         onPartial: { switchTo(.partial, prefill: nil) },
                         onEdit: { switchTo(.edit, prefill: row.original) },
                         onDelete: { switchTo(.delete, prefill: nil) }, onDone: close)
        case .partial:
            BankAmountLayer(title: owed ? L("收了一部分 · \(row.who)", "Partly paid · \(row.who)")
                                        : L("还了一部分 · \(row.who)", "Repaid part · \(row.who)"),
                            sub: owed ? L("还欠 \(BankMoney.exact(row.amount, c)) · 收到多少记多少，剩下的接着挂",
                                          "\(BankMoney.exact(row.amount, c)) left · log what came in, the rest stays")
                                      : L("还欠 \(BankMoney.exact(row.amount, c)) · 还了多少记多少，剩下的接着挂",
                                          "\(BankMoney.exact(row.amount, c)) left · log what you paid, the rest stays"),
                            label: BankCopy.currencyLabel(c) + (owed ? L(" · 收了", " · RECEIVED") : L(" · 还了", " · REPAID")),
                            chips: partialChips, amount: $amount, error: error,
                            confirmTitle: { v in
                                let m = v.map { " " + BankMoney.compact($0, c) } ?? ""
                                return owed ? L("就收\(m)", "Receive\(m)") : L("就还\(m)", "Repay\(m)")
                            },
                            isValid: { v in BankKit.minor(v, c) > 0 && BankKit.minor(v, c) <= BankKit.minor(row.amount, c) },
                            onCancel: { switchTo(.main, prefill: nil) },
                            onConfirm: settle)
        case .edit:
            BankAmountLayer(title: L("改金额 · \(row.who)", "Edit amount · \(row.who)"),
                            sub: L("现在 \(BankMoney.exact(row.original, c)) · 已还 \(BankMoney.exact(row.repaid, c)) · 改了不打小票",
                                   "Now \(BankMoney.exact(row.original, c)) · repaid \(BankMoney.exact(row.repaid, c)) · no receipt for edits"),
                            label: BankCopy.currencyLabel(c) + L(" · 改成", " · NEW AMOUNT"),
                            chips: [.init(id: "now", title: L("\(BankMoney.compact(row.original, c)) · 现在", "\(BankMoney.compact(row.original, c)) · now"),
                                          value: row.original)],
                            amount: $amount, error: error,
                            confirmTitle: { v in v.map { L("改成 \(BankMoney.compact($0, c))", "Set \(BankMoney.compact($0, c))") } ?? L("改成", "Set") },
                            isValid: { v in BankKit.minor(v, c) > 0 && BankKit.minor(v, c) >= BankKit.minor(row.repaid, c) },
                            onCancel: { switchTo(.main, prefill: nil) },
                            onConfirm: edit)
        case .delete:
            STBottomSheet(title: L("删掉这张欠条？", "Delete this IOU?"),
                          sub: "\(row.who) · \(BankMoney.exact(row.original, c)) · \(BankDates.md(row.date))") {
                STReceipt(lines: BankCopy.deleteLines(row))
                if let error { STNote(error, color: ST.Color.orange) }
            } buttons: {
                STButton(L("取消", "Cancel"), style: .paper, small: true, expand: true) { switchTo(.main, prefill: nil) }
                STButton(L("删掉", "Delete"), icon: "x", style: .orange, small: true, expand: true, action: delete)
            }
        }
    }

    private var oweModel: IOUOweSheetModel {
        var m = IOUOweSheetModel(row: row, number: BankIOUsModel.number(of: row.iouID, context: context),
                                 now: StreetClock.now(), prefill: owePreset)
        if m.preset != nil { m.pick = owePick }
        return m
    }

    private var partialChips: [BankAmountLayer.Chip] {
        let halfMinor = (BankKit.minor(row.amount, c) / 2).rounded(.down)
        var chips: [BankAmountLayer.Chip] = []
        if halfMinor > 0 {
            let half = BankKit.fromMinor(halfMinor, c)
            chips.append(.init(id: "half", title: L("一半 \(BankMoney.compact(half, c))", "half \(BankMoney.compact(half, c))"), value: half))
        }
        chips.append(.init(id: "all", title: L("全部 \(BankMoney.compact(row.amount, c))", "all \(BankMoney.compact(row.amount, c))"),
                           value: row.amount))
        return chips
    }

    // MARK: - 动作

    private func switchTo(_ m: IOUSheetMode, prefill: Double?) {
        error = nil
        amount = prefill.map { BankAmountText(value: $0, currency: c) } ?? BankAmountText(currency: c)
        mode = m
    }

    private func settleAll() { settle(row.amount) }

    private func settle(_ value: Double) {
        do {
            let record = try IOUEngine.settle(row.iouID, amount: value, context: context)
            close()
            if let receipt = record.entityIDs.first { router.show(.printed(receiptID: receipt)) }
        } catch {
            self.error = BankErrors.text(error, currency: c, limit: row.amount)
        }
    }

    private func edit(_ value: Double) {
        do {
            try IOUEngine.editIOU(row.iouID, amount: value, context: context)
            switchTo(.main, prefill: nil)
        } catch {
            self.error = BankErrors.text(error, currency: c, limit: nil)
        }
    }

    private func delete() {
        do {
            try IOUEngine.deleteIOU(row.iouID, context: context)
            close()
        } catch {
            self.error = BankErrors.text(error, currency: c, limit: nil)
        }
    }

    private func nudge() {
        let image = IOUEngine.nudgeImage(row.iouID, context: context)
        BankShare.present([image, BankCopy.nudgeText(row)])
    }
}

/// 37 的主样子：标题 / 副标题 → 欠条图（我欠别人的换成一张小票）→ 两颗钮 → 底下一行小字。
private struct IOUMainSheet: View {
    let row: IOURow
    let number: Int
    let now: Date
    var error: String?
    var onSettle: () -> Void
    var onNudge: () -> Void
    var onPartial: () -> Void
    var onEdit: () -> Void
    var onDelete: () -> Void
    var onDone: () -> Void

    private var owed: Bool { row.direction == .owedToMe }
    private var settled: Bool { row.settledAt != nil || row.amount <= 0 }

    var body: some View {
        STBottomSheet(title: BankCopy.iouTitle(row), sub: BankCopy.iouSub(row, now: now)) {
            if owed {
                let f = BankCopy.cardFields(row, number: number)
                STIOUCard(who: f.who, amount: f.amount, what: f.what, no: f.no)
            } else {
                STReceipt(lines: BankCopy.oweLines(row))
            }
            if let error { STNote(error, color: ST.Color.orange) }
            STButtonRow { buttons }
            if !settled { BankFoot(items: footItems) }
        }
    }

    @ViewBuilder private var buttons: some View {
        let money = BankMoney.compact(row.amount, row.currency)
        if settled {
            STButton(L("好", "OK"), style: .lime, small: true, expand: true, action: onDone)
        } else if owed {
            STButton(L("收到了 \(money)", "Received \(money)"), icon: "check", style: .lime, small: true, expand: true, action: onSettle)
            STButton(L("催一下 · 发欠条图", "Nudge · send IOU card"), icon: "export", style: .paper, small: true, expand: true, action: onNudge)
        } else {
            STButton(L("还了 \(money)", "Repaid \(money)"), icon: "check", style: .lime, small: true, expand: true, action: onSettle)
            STButton(L("还了一部分", "Repaid part"), style: .paper, small: true, expand: true, action: onPartial)
        }
    }

    private var footItems: [BankFootItem] {
        var items: [BankFootItem] = []
        if owed { items.append(BankFootItem(title: L("收了一部分", "Partly paid"), action: onPartial)) }
        items.append(BankFootItem(title: L("改金额", "Edit amount"), action: onEdit))
        items.append(BankFootItem(title: L("删掉这张欠条", "Delete this IOU"), danger: true, action: onDelete))
        return items
    }
}

// MARK: - 引擎拒了 → 一句人话

enum BankErrors {
    /// 引擎抛的拒绝 → 弹层里那行橙字。`limit` = 这一下最多能填多少（收 / 还 / 取）。
    static func text(_ error: Error, currency c: String, limit: Double?, lang: String = AppLanguage.current) -> String {
        switch error {
        case IOUEngine.Refusal.overpaid:
            if let limit { return L("比欠的多了 · 最多 \(BankMoney.compact(limit, c))", "More than what’s left · \(BankMoney.compact(limit, c)) at most", lang) }
            return L("不能比已经还的还少", "Can’t go below what’s already repaid", lang)
        case IOUEngine.Refusal.alreadySettled, ExpenseClaimLedger.Refusal.alreadySettled:
            return L("这张已经结清了", "Already settled", lang)
        case IOUEngine.Refusal.notFound, VaultEngine.Refusal.noSuchGoal:
            return L("找不到了，可能刚被删了", "Not found; it may have just been deleted", lang)
        case VaultEngine.Refusal.insufficientFunds:
            if let limit { return L("最多取 \(BankMoney.compact(limit, c))", "\(BankMoney.compact(limit, c)) at most", lang) }
            return L("金库里没这么多", "Not that much in the vault", lang)
        case VaultEngine.Refusal.invalidTarget, LedgerIntentError.invalidAmount:
            return L("金额不对，再看一眼", "Check the amount", lang)
        case LedgerIntentError.emptyInput:
            return L("名字还空着", "The name is empty", lang)
        case LedgerIntentError.databaseUnavailable:
            return AssistantPreviewCopy.databaseUnavailable(lang)
        default:
            if let claim = error as? ExpenseClaimLedger.Refusal, claim != .alreadySettled {
                return L("比垫的多了 · 收不了", "More than you paid · can’t take it", lang)
            }
            return L("没记上，再试一次", "Didn’t save, try again", lang)
        }
    }
}
