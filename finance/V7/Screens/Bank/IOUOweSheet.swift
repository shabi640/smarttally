//
//  IOUOweSheet.swift
//  finance · v7 AI 接口批 · 第二轮 · 单元 N3 —— 稿图 96 一张欠条（我欠别人）· 弹层（盖在 20 上；`IOUSheet` 按方向分过来）
//
//  稿图 96（screens.html '96-iou-owe'）：
//  sheet({ title: '你欠小王 £300.00', sub: '借入 · 11.02 借的 £500 · 11.15 还了 £200 · 22 天了',
//          body: iouCard({ who: '小王', dir: 'owe', amt: '£300.00', what: '借的 £500 · 还了 £200 · 还剩 £300', no, foot: '自己记着 · 不催' })
//                + filters「这次还」全部 £300 / £100(on) / 自己填 + rc({ lines: 还了之后 / 算不算花掉 }),
//          btns: 「取消」(paper)「✓ 还了 £100」(lime), foot: '改金额 · 删掉这张欠条(橙)' })。没有「催一下」。
//  英文 i18n-en-5：You owe Wang # · "Borrowed # on # · repaid # on # · # days ago" · "borrowed # · repaid # · # left" ·
//  for my own record · This time · all # · custom · After paying · "a receipt prints · still owe Wang #" · Spending? ·
//  no · not in power · Paid back # · Edit amount · Delete this IOU。
//
//  行为（简报 N3 §3 / RULINGS F3-13）：
//  · 「还了」= `IOUEngine.settle`（一次还清也得在这里按，没有不经按钮的写入）→ 打一张小票（`.printed`）；还钱不算花掉、不进电力（引擎口径）。
//  · 「这次还」三档：全部（默认）/ 中间那一档 = 掌柜带来的那个数（聊天里「先还小王 100」：`propose_iou` settle 的部分还款预填）/
//    自己填 = 进现成的「还了一部分」金额层（`IOUSheetBody` 的 `.partial`）。没有预填时中间那一档不出（N3-NOTES「要问用户的事」①）。
//  · 「取消」= 关掉弹层；「改金额」「删掉这张欠条」= 现成的两层（与 37 同一套）。
//  · AA 的那种我欠（小李 · AA）同一层；结清了的照旧走 37 的主样子（只有「好」）。
//

import SwiftUI

/// 96 的样子（纯数据，单测读）。
struct IOUOweSheetModel: Equatable {

    enum Pick: Hashable { case all, preset }

    let row: IOURow
    let number: Int
    let now: Date
    /// 中间那一档（掌柜带来的部分还款金额）；nil = 不出这一档。
    let preset: Double?
    var pick: Pick

    /// `prefill` = 掌柜带来的金额：等于还剩的 ⇒ 选「全部」；比还剩的少 ⇒ 中间那一档、选中；没有 / 不合法 ⇒ 全部。
    init(row: IOURow, number: Int, now: Date, prefill: Double?) {
        self.row = row
        self.number = number
        self.now = now
        let c = row.currency
        if let p = prefill, p.isFinite, BankKit.minor(p, c) > 0, BankKit.minor(p, c) < BankKit.minor(row.amount, c) {
            preset = BankKit.fromMinor(BankKit.minor(p, c), c)
            pick = .preset
        } else {
            preset = nil
            pick = .all
        }
    }

    private var c: String { row.currency }

    /// 这次还多少（按下「还了」写的数）。
    var payAmount: Double { pick == .preset ? (preset ?? row.amount) : row.amount }

    /// 还了这一下就结清。
    var finishes: Bool { BankKit.minor(payAmount, c) >= BankKit.minor(row.amount, c) }

    // MARK: 字

    func title(lang: String = AppLanguage.current) -> String { BankCopy.iouTitle(row, lang: lang) }

    /// 「借入 · 11.02 借的 £500 · 11.15 还了 £200 · 22 天了」/ "Borrowed £500 on 11.02 · repaid £200 on 11.15 · 22 days ago"。
    /// AA 的那种我欠（小李 · AA）照 37 的写法（「AA · 11.22 Nando's · 4 人 AA · 2 天了」）。
    func sub(lang: String = AppLanguage.current) -> String {
        guard row.kind == .borrowed else { return BankCopy.iouSub(row, now: now, lang: lang) }
        let ago = BankDates.ago(BankDates.daysBetween(row.date, now), lang: lang)
        let borrowed = BankMoney.compact(row.original, c)
        if zh(lang) {
            var parts = ["借入", "\(BankDates.md(row.date)) 借的 \(borrowed)"]
            parts += row.repayments.map { "\(BankDates.md($0.date)) 还了 \(BankMoney.compact($0.amount, c))" }
            return (parts + [ago]).joined(separator: " · ")
        }
        var parts = ["Borrowed \(borrowed) on \(BankDates.md(row.date))"]
        parts += row.repayments.map { "repaid \(BankMoney.compact($0.amount, c)) on \(BankDates.md($0.date))" }
        return (parts + [ago]).joined(separator: " · ")
    }

    /// 欠条图那一行小字：「借的 £500 · 还了 £200 · 还剩 £300」/ "borrowed £500 · repaid £200 · £300 left"；
    /// 一笔没还：只写「借的 £500」。AA 的那种：备注（「Nando's · 4 人 AA」）打头，还过才接「还了 · 还剩」。
    func cardWhat(lang: String = AppLanguage.current) -> String {
        var parts: [String] = []
        if row.kind == .borrowed {
            parts.append(L("借的 \(BankMoney.compact(row.original, c))", "borrowed \(BankMoney.compact(row.original, c))", lang))
        } else {
            parts.append(BankCopy.what(row, lang: lang) ?? BankCopy.kindWord(row.kind, lang: lang))
        }
        if BankKit.minor(row.repaid, c) > 0 {
            parts.append(L("还了 \(BankMoney.compact(row.repaid, c))", "repaid \(BankMoney.compact(row.repaid, c))", lang))
            parts.append(L("还剩 \(BankMoney.compact(row.amount, c))", "\(BankMoney.compact(row.amount, c)) left", lang))
        }
        return parts.joined(separator: " · ")
    }

    var cardAmount: String { BankMoney.exact(row.amount, c) }
    var cardNo: String { BankCopy.iouNumber(number) }
    static func cardFoot(lang: String = AppLanguage.current) -> String { L("自己记着 · 不催", "for my own record", lang) }

    /// 「这次还」那一排：标签 + 全部 £300 +（预填的那一档）+ 自己填。
    func chips(lang: String = AppLanguage.current) -> [STFilterItem] {
        var items: [STFilterItem] = [.label(L("这次还", "This time", lang)),
                                     .chip(L("全部 \(BankMoney.compact(row.amount, c))", "all \(BankMoney.compact(row.amount, c))", lang), id: "all")]
        if let preset { items.append(.chip(BankMoney.compact(preset, c), id: "preset")) }
        items.append(.chip(L("自己填", "custom", lang), id: "custom"))
        return items
    }

    var selectedChip: String { pick == .preset ? "preset" : "all" }

    /// 单子两行：还了之后 / 算不算花掉。
    func lines(lang: String = AppLanguage.current) -> [(String, String)] {
        let after: String
        if finishes {
            after = L("打一张小票 · 结清", "a receipt prints · settled", lang)
        } else {
            let left = BankMoney.compact(BankKit.fromMinor(BankKit.minor(row.amount, c) - BankKit.minor(payAmount, c), c), c)
            after = L("打一张小票 · 还欠\(row.who) \(left)", "a receipt prints · still owe \(row.who) \(left)", lang)
        }
        return [(L("还了之后", "After paying", lang), after),
                (L("算不算花掉", "Spending?", lang), L("不算 · 不进电力", "no · not in power", lang))]
    }

    /// 「还了 £100」/ "Paid back £100"。
    func payTitle(lang: String = AppLanguage.current) -> String {
        let money = BankMoney.compact(payAmount, c)
        return L("还了 \(money)", "Paid back \(money)", lang)
    }

    static func cancelTitle(lang: String = AppLanguage.current) -> String { L("取消", "Cancel", lang) }

    private func zh(_ lang: String) -> Bool { lang.hasPrefix("zh") }
}

/// 96 的主样子：标题 / 副标题 → 欠条图（我欠）→ 这次还 → 单子 → 取消 / 还了 → 改金额 · 删掉这张欠条。
struct IOUOweSheet: View {
    let model: IOUOweSheetModel
    var error: String?
    var onPick: (IOUOweSheetModel.Pick) -> Void
    var onCustom: () -> Void
    var onPay: () -> Void
    var onCancel: () -> Void
    var onEdit: () -> Void
    var onDelete: () -> Void

    var body: some View {
        STBottomSheet(title: model.title(), sub: model.sub()) {
            STIOUCard(who: model.row.who, amount: model.cardAmount, what: model.cardWhat(), no: model.cardNo,
                      direction: .iOweThem, foot: IOUOweSheetModel.cardFoot())
            STFilters(items: model.chips(), selected: [model.selectedChip]) { item in
                switch item.id {
                case "all": onPick(.all)
                case "preset": onPick(.preset)
                case "custom": onCustom()
                default: break
                }
            }
            STReceipt(lines: model.lines())
            if let error { STNote(error, color: ST.Color.orange) }
            STButtonRow {
                STButton(IOUOweSheetModel.cancelTitle(), style: .paper, small: true, expand: true, action: onCancel)
                STButton(model.payTitle(), icon: "check", style: .lime, small: true, expand: true, action: onPay)
            }
            BankFoot(items: [BankFootItem(title: L("改金额", "Edit amount"), action: onEdit),
                             BankFootItem(title: L("删掉这张欠条", "Delete this IOU"), danger: true, action: onDelete)])
        }
    }
}
