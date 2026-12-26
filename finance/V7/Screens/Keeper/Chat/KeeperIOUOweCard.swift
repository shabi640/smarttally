//
//  KeeperIOUOweCard.swift
//  finance · v7 AI 接口批 · 第二轮 N5：「我还欠谁钱」的答案卡（稿图 94；UI-SPEC §3.18「答案卡」、§7「94」）
//
//  钱庄的答案卡标题写方向：「IOU · 我欠别人」、大数（主币种还欠多少）、「**2 张欠条** · 别人欠我 £286」、
//  小灰字「逐张算，不和别人欠我的相抵」；下面的小票一张欠条一行（不是 84 那种一张小票一行）：
//  日子 · 名字〔AA / 借入〕〔我欠〕· 小字（「Nando's 晚饭 · 他付的」/「借的 £500 · 还了 £200」）· **还剩多少**；点一行开那张欠条的弹层（96）。
//  卡底「去钱庄 · 借还 ›」。两个方向各算各的（`IOUEngine.iOwe` / `owedToMe`，钱庄页同一份），⛔ 不相抵、不跨币种相加。
//  别人欠我那一种（84）不走这里，照旧是 `KeeperBankAnswers` 那张。
//  谁用：`get_bank(show: true, dir: "i_owe")`（`AssistantToolGetBank.present`）、稿图屏 94。
//

import Foundation
import SwiftData

@MainActor
enum KeeperIOUOweCard {

    /// 主币种（没有就取第一张欠条的币种）还挂着的「我欠别人」，新的在上（稿图 94：11.22 小李在 11.02 小王上面）。
    static func open(context: ModelContext, home: String) -> (code: String, rows: [IOURow], others: [IOURow]) {
        let all = IOUEngine.iOwe(context: context).filter { $0.kind != .claim }
        let homeCode = IOUEngine.code(home)
        let code = all.contains { $0.currency == homeCode } ? homeCode : (all.first?.currency ?? homeCode)
        let mine = all.filter { $0.currency == code }.sorted { $0.date != $1.date ? $0.date > $1.date : $0.who < $1.who }
        return (code, mine, all.filter { $0.currency != code })
    }

    /// 那张卡。没有欠谁的 ⇒ nil（调用方照旧用钱庄的那张「你不欠谁的钱」）。
    /// 别的币种（第五轮 R5A · 稿图 187，UI-SPEC §3.24 第 1–4 条「对所有答案卡都一样」）：大数和张数只算主币种；别的币种的欠条
    /// 大数下面单起一行「另有 €15 · 1 张 · 不和英镑相加」、行排在主币种后面（改之前这张卡只列主币种的，别的币种在卡上哪儿都看不见）。
    static func card(context: ModelContext, now: Date, lang: String, home: String) -> KeeperAnswerCardModel? {
        let book = open(context: context, home: home)
        guard !book.rows.isEmpty else { return nil }
        let code = book.code
        let total = BankKit.sum(book.rows.map(\.amount), code)
        let owed = IOUEngine.owedToMe(context: context).filter { $0.currency == code }
        let owedTotal = BankKit.sum(owed.map(\.amount), code)
        let count = L("\(book.rows.count) 张欠条", book.rows.count == 1 ? "1 IOU" : "\(book.rows.count) IOUs", lang)
        let text = L("\(count) · 别人欠我 \(STMoney.compact(owedTotal, code))",
                     "\(count) · owed to me \(STMoney.compact(owedTotal, code))", lang)
        let foreign = AssistantAnswerCurrencies.mainFirst(
            book.others.sorted { $0.date != $1.date ? $0.date > $1.date : $0.who < $1.who }, main: code, currency: \.currency)
        let ids = Array((book.rows + foreign).map(\.iouID).prefix(AssistantLimits.readMaxRows))
        return KeeperAnswerCardModel(
            k: KeeperBankCopy.totalsTitle(.iOwe, lang), big: STMoney.compact(total, code),
            text: KeeperSay(text, bold: [count]),
            note: L("逐张算，不和别人欠我的相抵", "Counted one by one; never netted against what I'm owed", lang),
            receiptIDs: ids, total: ids.count,
            more: KeeperCardLink(L("去钱庄 · 借还 ›", "To the Bank · IOUs ›", lang), .route(.bank(.ious), channel: .street)),
            chips: chips(book.rows, code: code, home: home, lang: lang).map { KeeperChip($0) },
            rowKind: .iOweIOUs,
            others: KeeperBankAnswers.iouOthers(book.others, main: code))
    }

    /// 追问贴纸（RULINGS F7-29，用户原话：「带数字，但填全额：「还清小王 £300」「还清小李 £24」」）：欠得最多的两位、
    /// 每人一颗、数 = 那人在这个币种上还欠的全额（账上真有的数）。点了 = 说这句话 → 联网的掌柜开那张欠条的弹层、金额填全部（`propose_iou` settle）。
    /// 规则那条路的「我欠谁」也是这张卡（`KeeperChatMapper`），贴纸同一套。
    static func chips(_ rows: [IOURow], code: String, home: String, lang: String) -> [String] {
        KeeperBankAnswers.byPerson(rows, code: code, lang).prefix(2).map { p in
            payOffChip(p.name, amount: STMoney.compact(p.total, code), lang)
        }
    }

    /// 「还清小王 £300」/ "Pay Wang £300 in full"（英文照新稿 i18n-en-7「还清小王 #」；第三轮 S5 改，原来是 "Pay off Wang £300"。
    /// 规则层的放手判据 `KeeperIOUPhrases.namedRepay` 认这两种说法，贴纸点下去照样交给联网的掌柜）。
    static func payOffChip(_ who: String, amount: String, _ lang: String) -> String {
        L("还清\(who) \(amount)", "Pay \(who) \(amount) in full", lang)
    }

    /// 掌柜那一句（稿图 94「你欠着 2 张，一共 £324：小王 £300，小李 £24。」；掌柜引擎那条路和稿图屏用，带工具那条路是模型自己说）。
    /// 名字按钱数从多到少（同一个人几张合起来）。
    /// 别的币种（第五轮 R5A · UI-SPEC §3.24 第 5 条；卡上现在列着它们）：句末按人点名、说主币种的名字 ——
    /// 「另有 Lucas €15.00，不和英镑相加。」（同 `KeeperBankAnswers.totals` 那一句的写法 `othersByNameClause`）。
    static func say(context: ModelContext, lang: String, home: String) -> String? {
        let book = open(context: context, home: home)
        guard !book.rows.isEmpty else { return nil }
        let code = book.code
        let total = STMoney.compact(BankKit.sum(book.rows.map(\.amount), code), code)
        let people = KeeperBankAnswers.byPerson(book.rows, code: code, lang)
        let list = people.map { "\($0.name) \(STMoney.compact($0.total, code))" }
        let n = book.rows.count
        let others = KeeperBankCopy.othersByNameClause(KeeperBankAnswers.otherNames(book.others, lang), code: code, lang)
        return L("你欠着 \(n) 张，一共 \(total)：\(list.joined(separator: "，"))。",
                 "You owe on \(n == 1 ? "1 IOU" : "\(n) IOUs"), \(total) in total: \(list.joined(separator: ", ")).", lang) + others
    }

    // MARK: - 行

    /// 一张欠条一行：日子（借的那天）· 名字〔种类〕〔我欠〕· 小字 · 还剩多少（不带号的数）。
    static func rows(ids: [UUID], context: ModelContext, lang: String) -> [STReceiptRowModel] {
        ids.compactMap { IOUEngine.row($0, context: context) }.map { row($0, lang: lang) }
    }

    static func row(_ r: IOURow, lang: String) -> STReceiptRowModel {
        STReceiptRowModel(id: r.iouID.uuidString, tm: STDates.md(r.date), n: r.who, s: sub(r, lang: lang),
                          amount: BankMoney.bare(r.remaining, r.currency), tag: BankCopy.kindTag(r.kind, lang: lang),
                          dir: r.direction == .iOwe ? .iOwe : .owedToMe)
    }

    /// 小字（稿图 94）：
    /// · AA（别人付的那一份）：「Nando's 晚饭 · 小李付的」= 欠条备注里不是把标签再说一遍的那几段 +「<谁>付的」（F7-31 不用代词）；
    /// · 借入：「借的 £500 · 还了 £200」（备注有就印在前面）；
    /// 还了一部分的 AA 后面再接「还了 £10」。
    static func sub(_ r: IOURow, lang: String) -> String? {
        let c = r.currency
        var parts: [String] = []
        if let note = KeeperIOUNote.trimmed(r.note, kind: r.kind) { parts.append(note) }
        switch r.kind {
        case .split:
            parts.append(L("\(r.who)付的", "\(r.who) paid", lang))      // F7-31：写名字，不用「他」
        case .borrowed, .lent:
            parts.append(L("借的 \(BankMoney.compact(r.original, c))", "borrowed \(BankMoney.compact(r.original, c))", lang))
        case .claim:
            break
        }
        if r.repaid > 0 {
            parts.append(L("还了 \(BankMoney.compact(r.repaid, c))", "repaid \(BankMoney.compact(r.repaid, c))", lang))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// 点一行：开那张欠条的弹层（96），压在掌柜频道上（同 `propose_iou` 带去的那一层）。
    static func open(_ row: STReceiptRowModel) {
        guard let id = UUID(uuidString: row.id) else { return }
        KeeperChatActions.shared.perform(.route(.iou(id), channel: nil))
    }
}
