//
//  KeeperStatementCardView.swift
//  finance · v7 AI 接口批 · 月结单卡（单元 A2；契约 docs/v7/ai/AI-CONTRACTS.md §3）
//
//  稿图 81：一张小号的月结单（`rc({ cls: 'att', head, headR, rows, total, stamp, stamp2, stampCls: 'lime', meta })`）——
//  页眉「STATEMENT · 10 月 / 31 天 · 86 张」，花得最多的 3 家，TOTAL + 「已结」「守住」两个章，
//  底下一行「比 9 月 −£350 · 收摊 31 / 31 │ 只印前 3 家」；卡底「打开月结单 ›」→ `.route(.statement(periodKey:currency:), channel: .ledger)`。
//  三行小票每一行也是按钮（所有者 2026-12-05 题 305 A 顺带补漏，UI-SPEC §3.13 第 81 行本来就这么写）：点哪一行都去同一个地方 ——
//  `KeeperStatementCardCopy.openTarget`，卡底那颗链接和三行共用这一个去处，经 `KeeperChatActions.perform` 执行；TOTAL 一行和底下的小字不是按钮。
//  数全部来自 `model.data`（`KeeperCardDataBuilder.statement`，也是 `show_statement` 返回给模型的那一份）。
//  章与 11 屏同一条规矩（`StatementPageModel.load`）：已打的才盖「已 结」；第二枚 守住 > 存到了；进行中的一期两枚都不盖。
//

import SwiftUI
import SwiftData

struct KeeperStatementCardView: View {
    let model: KeeperStatementCardModel

    @Environment(\.modelContext) private var context

    var body: some View {
        let lang = AppLanguage.current
        let d = model.data
        let prev = d.vsPrevious == nil ? nil : KeeperCardDataBuilder.previousLabel(of: d, context: context, lang: lang)
        let open = KeeperStatementCardCopy.openTarget(d)
        STFlow {
            KeeperSlip(head: KeeperStatementCardCopy.head(d, lang: lang), headR: KeeperStatementCardCopy.headRight(d, lang: lang),
                       rows: KeeperStatementCardCopy.rows(d, lang: lang),
                       total: KeeperStatementCardCopy.total(d, lang: lang),
                       meta: KeeperStatementCardCopy.meta(d, previousLabel: prev, lang: lang),
                       onTapRow: { row in
                           if let target = KeeperStatementCardCopy.rowTarget(d, rowID: row.id) { KeeperChatActions.shared.perform(target) }
                       })
                .stMargin(top: 0)
            KeeperCardFoot(right: KeeperCardLink(KeeperChatCopy.openStatement(lang), open))
            if !model.chips.isEmpty {
                KeeperCardStickers(chips: model.chips)
            }
        }
        .stDefaultMargin(top: 8)
    }
}

/// 月结单卡上的字（纯函数，单测直接喂数）。
enum KeeperStatementCardCopy {

    /// 卡底「打开月结单 ›」和三行小票点了都去的地方：这一期的月结单（C2），在账本频道里推出来。
    static func openTarget(_ d: KeeperStatementCardData) -> KeeperLinkTarget {
        .route(.statement(periodKey: d.periodKey, currency: d.currency), channel: .ledger)
    }

    /// 点了小票上的某一行（`rowID` = `rows(_:lang:)` 给的行 id）去哪：三行都去 `openTarget`；不是那三行的（TOTAL、底下的小字本来就不是行）没有去处。
    static func rowTarget(_ d: KeeperStatementCardData, rowID: String) -> KeeperLinkTarget? {
        guard d.lines.indices.contains(where: { "line-\($0)" == rowID }) else { return nil }
        return openTarget(d)
    }

    /// 「STATEMENT · 10 月」/ "STATEMENT · Oct"（页眉自己转大写）。
    static func head(_ d: KeeperStatementCardData, lang: String) -> String {
        "STATEMENT · " + PeriodEngine.label(d.periodKey, lang: lang)
    }

    /// 「31 天 · 86 张」/ "31 days · 86 receipts"；进行中的一期「到今天 · 47 张」/ "to date · 47 receipts"。
    static func headRight(_ d: KeeperStatementCardData, lang: String) -> String {
        let receipts = PeriodEngine.plural(d.count, "receipt")
        return d.isFinal ? L("\(d.days) 天 · \(d.count) 张", "\(d.days) days · \(receipts)", lang)
                         : L("到今天 · \(d.count) 张", "to date · \(receipts)", lang)
    }

    /// 3 行：左「2 张」/「×2」，店名，小字，不带号的数。
    static func rows(_ d: KeeperStatementCardData, lang: String) -> [STReceiptRowModel] {
        d.lines.enumerated().map { i, line in
            STReceiptRowModel(id: "line-\(i)", tm: StatementLogic.countText(line.count, lang: lang), n: line.name, s: line.sub,
                              amount: STMoney.bare(line.total, d.currency), kind: line.total < 0 ? .income : .normal)
        }
    }

    static func total(_ d: KeeperStatementCardData, lang: String) -> KeeperSlipTotal {
        var stamp2: String?
        if d.isFinal {
            if d.flags.contains(.held) { stamp2 = L("守 住", "HELD", lang) } else if d.flags.contains(.saved) { stamp2 = L("存 到 了", "SAVED", lang) }
        }
        return KeeperSlipTotal(label: "TOTAL", amount: STMoney.whole(d.total, d.currency),
                               stamp: d.isFinal ? L("已 结", "CLOSED", lang) : nil, stamp2: stamp2)
    }

    /// 「比 9 月 −£350 · 收摊 31 / 31」│「只印前 3 家」（店不止 3 家才印）。
    static func meta(_ d: KeeperStatementCardData, previousLabel: String?, lang: String) -> (String, String) {
        let closed = L("收摊 \(d.closedDays) / \(d.days)", "closed \(d.closedDays) / \(d.days)", lang)
        var left = closed
        if let delta = d.vsPrevious, let label = previousLabel {
            left = StatementLogic.versus(label: label, delta: delta, currency: d.currency, lang: lang) + " · " + closed
        }
        let right = d.shopCount > d.lines.count ? L("只印前 \(d.lines.count) 家", "top \(d.lines.count) only", lang) : ""
        return (left, right)
    }
}
