//
//  AssistantAnswerSplit.swift
//  finance · v7 AI 接口批 · 第四轮 W12：答案卡里钱两个方向都有时分开印（RULINGS H4-97；稿图 174-chat-both-ways；UI-SPEC §3.23「一张建议稿（174）」）
//  第五轮新稿 R5A（UI-SPEC §3.24「两个方向以上的答案卡」，稿图 188 / 189 / 190；RULINGS H5-116）改了四处，见下面带「R5A」的几条。
//
//  · 几栏、各多少只从 `AssistantReceiptHits.byDir` 来（= 返回里的 `by_dir`，`AssistantDirTotal.split`；调用方算一次、两处共用），⛔ 不另算：
//    一栏 = 一个方向（顺序同 `AssistantDir.allCases`：出去 · 进来 · 存进金库 · 从金库取出）；栏里的大数 = 这个方向排第一的币种（主币种在前，
//    同 `by_dir`；一个方向只有外币时那一栏的大数就是外币）。
//  · R5A（188）：一个方向上有几个币种时，栏下那行「N 笔」只数大数那个币种的，别的币种在栏下**另起一行**「另有 ¥5,000 · 1 笔」，
//    笔数各算各的（原来并成一句「2 笔 · 另有 ¥600」，读起来像 £24 是两笔）。字在 `KeeperAnswerCurrencyCopy.columnAlso`。
//  · 栏的小标题照这个方向上是哪一类钱起名（`AssistantAnswerFamily`，判据只看 `SearchEngine.kind(of:)` 与 `AssistantDir.flow`）：
//    | 会出两个方向的问法（例） | 出去那栏 | 进来那栏 |
//    |---|---|---|
//    | 这个月的还款（稿图 174） | 还出去 · 1 笔 · 我欠的 | 收回来 · 1 笔 · 欠我的 |
//    | 这个月的欠条 / 借还（借出 + 借入，稿图 190） | 欠我的 · 4 张 · 借出 1 · AA 3 | 我欠的 · 1 张 · 借入 |
//    | 跟小李的（借给他 + 他还我） | 欠我的 · 1 张 · 借出 | 收回来 · 1 笔 · 欠我的 |
//    | 报销（垫付 + 到账的绿色回款） | 垫出去 | 报销到账 |
//    | 金库（存 + 取） | 存进金库 | 从金库取 |
//    | 某家店 / 某商户带退款（Tesco） | 花出去 · N 张 | 退回来 · N 张 |
//    | 不筛资金类型（某一天的全部、这个月的全部）—— 一个方向上混着几类 | 出去的 | 进来的 |
//    一个方向上混着几类就用笼统的「出去的 / 进来的」；金库两栏只会是金库的钱。
//  · R5A（190，RULINGS H5-116「照设计的建议」）：欠条那两栏不叫「借出去 / 借进来」（AA 带出来的欠条不是借出去的钱），叫「欠我的 / 我欠的」
//    （和方向标同一组字）；是哪几类写在栏下：「4 张 · 借出 1 · AA 3」「1 张 · 借入」（只有一类就只写那一类）。返回给模型的 `by_dir` 一格没动。
//  · R5A（189）：张数怎么说照稿图 —— 小票论「张」（花出去 3 张；退回来也是小票，稿图没画、照同类），进账、金库论「笔」（英文 1 entry），
//    还款论「笔」（payment），欠条论「张」（IOU）；报销照旧「笔」（claim）。见 `KeeperAnswerUnit`。
//    后半「我欠的 / 欠我的」只在还款那两类有（欠条那两栏的栏名已经说了方向）。
//  · 三栏、四栏（不筛资金类型时一个币种里四个方向都可能有）：两栏一排往下排，单出来的一栏占左半、右半空着（稿图 189）；
//    底下那行小字两栏是「两个方向各算各的，不相加也不相抵」，三栏以上说「几个方向」。
//  · 只有一个方向（`by_dir` 空）= nil：卡照旧（大数 + 那一句 + 口径小字，79 / 84 的样子）。
//

import Foundation
import SwiftData

/// 答案卡黑块里分开印的那几栏（视图只管画，字都在这里拼好）。
struct KeeperAnswerSplit: Equatable, Sendable {
    struct Column: Equatable, Sendable {
        /// 小标题（「还出去」/ "Paid back"）。
        var title: String
        /// 大数（这个方向排第一的币种，`STMoney.compact`：稿图「£200」「£24」）。
        var big: String
        /// 栏下那行小字（「1 笔 · 我欠的」/「4 张 · 借出 1 · AA 3」），只数大数那个币种的。
        var sub: String
        /// 这个方向上别的币种，一个币种一行（188「另有 ¥5,000 · 1 笔」，`i.also`）。R5A 加的。
        var also: [String] = []
        /// `big` 印的那个数与它的币种（`by_dir` 里这个方向排第一的那一格）、`sub` 开头印的笔数：拼字时顺手存下的原值。
        /// 视图不读；无界面评测报告（W9 跟进三）照卡上这一份出数，⛔ 不另算。
        var amount: Double = 0
        var currency = ""
        var count = 0
    }

    var columns: [Column]
    /// 黑块底下那行小字（「两个方向各算各的，不相加也不相抵」）。
    var note: String
    /// 欠条那两栏（190：一栏「欠我的」、一栏「我欠的」）。出卡的一方拿它决定小标题要不要换成「IOU · 11 月新挂的」。
    var isIOUs = false
}

/// 一个方向上的钱是哪一类（栏的小标题、「我欠的 / 欠我的」、张数怎么说都跟着它）。
enum AssistantAnswerFamily: Hashable, CaseIterable, Sendable {
    case spend, refund, income, lent, borrowed, repaidByMe, repaidToMe, claimOut, claimIn, toVault, fromVault

    /// 一张小票是哪一类；资金类型与方向对不上的（金额符号反常的老数据）= nil，那一栏就用笼统的叫法。
    static func of(_ t: Transaction) -> AssistantAnswerFamily? {
        guard let dir = AssistantDir.flow(of: t) else { return nil }
        switch (SearchEngine.kind(of: t), dir) {
        case (.spend, .out), (.bill, .out): return .spend
        case (.refund, .in): return .refund
        case (.income, .in): return .income
        case (.lent, .out): return .lent
        case (.borrowed, .in): return .borrowed
        case (.repayment, .out): return .repaidByMe
        case (.repayment, .in): return .repaidToMe
        case (.claim, .out): return .claimOut
        case (.claim, .in): return .claimIn
        case (.vault, .toVault): return .toVault
        case (.vault, .fromVault): return .fromVault
        default: return nil
        }
    }

    func title(_ lang: String) -> String {
        switch self {
        case .spend: return L("花出去", "Spent", lang)
        case .refund: return L("退回来", "Refunded", lang)
        case .income: return L("进账", "Income", lang)
        // R5A · 190（H5-116）：欠条那两栏用方向标那一组字，不带「借」（英文照 i18n-en-9.js）。
        case .lent: return L("欠我的", "Owed to me", lang)
        case .borrowed: return L("我欠的", "I owe", lang)
        case .repaidByMe: return L("还出去", "Paid back", lang)
        case .repaidToMe: return L("收回来", "Got back", lang)
        case .claimOut: return L("垫出去", "Paid upfront", lang)
        case .claimIn: return L("报销到账", "Claim paid", lang)
        case .toVault: return L("存进金库", "Into the Vault", lang)
        case .fromVault: return L("从金库取", "From the Vault", lang)
        }
    }

    /// 「我欠的 / 欠我的」：还款那两类才接在栏下（稿图 174「1 笔 · 我欠的」「1 笔 · 欠我的」）；
    /// 欠条那两栏的栏名本身就是「欠我的 / 我欠的」（190），不再重复。
    func whose(_ lang: String) -> String? {
        switch self {
        case .repaidByMe: return L("我欠的", "I owed", lang)
        case .repaidToMe: return L("欠我的", "owed me", lang)
        default: return nil
        }
    }

    /// 张数怎么说（稿图 189：小票「3 张」、进账 / 金库「1 笔」/ "1 entry"；174 还款 payment；190 欠条「4 张」/ IOU）。
    var unit: KeeperAnswerUnit {
        switch self {
        case .spend: return .receipts
        case .refund: return .refunds
        case .income, .toVault, .fromVault: return .entries
        case .lent, .borrowed: return .ious
        case .repaidByMe, .repaidToMe: return .payments
        case .claimOut, .claimIn: return .claims
        }
    }

    /// 欠条那两栏才有：这几张是哪几类（`IOUEngine.kind`：借出 / 借入 / AA）。
    var isIOU: Bool { self == .lent || self == .borrowed }
}

@MainActor
enum AssistantAnswerSplit {

    /// `byDir` 是 `AssistantReceiptHits.byDir`（返回里 `by_dir` 的同一份）；`rows` 是命中的全部行（数每个方向几笔、看是哪一类钱）。
    /// 少于两个方向 = nil（卡照旧）。
    static func make(rows: [Transaction], byDir: [AssistantDirTotal], lang: String) -> KeeperAnswerSplit? {
        var columns: [KeeperAnswerSplit.Column] = []
        var families: [AssistantAnswerFamily?] = []
        for dir in AssistantDir.allCases {
            let money = byDir.filter { $0.dir == dir }
            guard let first = money.first else { continue }
            let mine = rows.filter { AssistantDir.flow(of: $0) == dir }
            let kinds = Set(mine.map { AssistantAnswerFamily.of($0) })
            let family: AssistantAnswerFamily? = kinds.count == 1 ? kinds.first ?? nil : nil
            let unit = family?.unit ?? .entries
            // 笔数各算各的（188）：栏下那行只数大数那个币种的，别的币种一个一行。
            let main = mine.filter { AssistantAnswerCurrencies.code($0.currencyCode) == first.cur }
            let also = money.dropFirst().map { other -> String in
                let n = mine.filter { AssistantAnswerCurrencies.code($0.currencyCode) == other.cur }.count
                return KeeperAnswerCurrencyCopy.columnAlso(STMoney.compact(other.total, other.cur), count: n, unit: unit, lang)
            }
            families.append(family)
            columns.append(.init(title: family?.title(lang) ?? genericTitle(dir, lang),
                                 big: STMoney.compact(first.total, first.cur),
                                 sub: sub(main, family: family, unit: unit, lang: lang),
                                 also: also,
                                 amount: first.total, currency: first.cur, count: main.count))
        }
        guard columns.count > 1 else { return nil }
        let iou = families.allSatisfy { $0?.isIOU == true }
        return KeeperAnswerSplit(columns: columns, note: note(columns.count, lang), isIOUs: iou)
    }

    /// 一个方向上混着几类钱时的叫法（金库两栏只会是金库的钱，用不着）。
    static func genericTitle(_ dir: AssistantDir, _ lang: String) -> String {
        switch dir {
        case .out: return L("出去的", "Money out", lang)
        case .in: return L("进来的", "Money in", lang)
        case .toVault: return AssistantAnswerFamily.toVault.title(lang)
        case .fromVault: return AssistantAnswerFamily.fromVault.title(lang)
        }
    }

    /// 栏下那行（只数大数那个币种的 `rows`）：「1 笔 · 我欠的」「3 张」「4 张 · 借出 1 · AA 3」/ "1 payment · I owed" "4 IOUs · 1 lent · 3 split"。
    static func sub(_ rows: [Transaction], family: AssistantAnswerFamily?, unit: KeeperAnswerUnit, lang: String) -> String {
        var parts = [unit.count(rows.count, lang)]
        if family?.isIOU == true, let kinds = iouKinds(rows, lang: lang) { parts.append(kinds) }
        if let whose = family?.whose(lang) { parts.append(whose) }
        return parts.joined(separator: " · ")
    }

    /// 欠条那一栏是哪几类（190）：只有一类「借入」/ "borrowed"；几类「借出 1 · AA 3」/ "1 lent · 3 split"（借出 / 借入在前、AA 在后）。
    static func iouKinds(_ rows: [Transaction], lang: String) -> String? {
        var counts: [IOURow.Kind: Int] = [:]
        for t in rows { counts[IOUEngine.kind(of: t), default: 0] += 1 }
        let order: [IOURow.Kind] = [.lent, .borrowed, .split, .claim]
        let present = order.filter { (counts[$0] ?? 0) > 0 }
        guard !present.isEmpty else { return nil }
        if present.count == 1 { return KeeperBankCopy.kind(present[0], lang) }
        return present.map { k in
            let n = counts[k] ?? 0
            return L("\(KeeperBankCopy.kind(k, lang)) \(n)", "\(n) \(KeeperBankCopy.kind(k, lang))", lang)
        }.joined(separator: " · ")
    }

    /// 黑块底下那行小字（稿图 174 / 189；英文 i18n-en-8.js / i18n-en-9.js）。
    static func note(_ columns: Int, _ lang: String) -> String {
        columns > 2 ? L("几个方向各算各的，不相加也不相抵", "Kept apart · never added, never netted", lang)
                    : L("两个方向各算各的，不相加也不相抵", "Kept apart · never added, never netted", lang)
    }

    /// 欠条那两栏的卡的小标题（190，RULINGS H5-116）：「IOU · 11 月新挂的」/ "IOUs · NEW IN NOV" —— 说清这是这一段时间里新挂的，
    /// 不是还挂着多少。只在筛选里除了资金类型就只有一段按月 / 按年的时段时换（别的条件、别的时段照旧印筛选摘要，稿图没画那几种）；nil = 照旧。
    /// ⚠️ 只改卡上的字：返回给模型的 `title` 照旧是筛选摘要（`AssistantFilter.title`）。
    static func iouTitle(_ split: KeeperAnswerSplit?, filter: AssistantFilter, now: Date, lang: String) -> String? {
        guard split?.isIOUs == true, let period = filter.period else { return nil }
        switch period {
        case .thisPeriod, .lastPeriod, .periodBeforeLast, .thisMonth, .lastMonth, .thisYear, .lastYear: break
        default: return nil
        }
        guard filter.text == nil, filter.shopID == nil, filter.shopName == nil, filter.shopIDs.isEmpty, filter.shopNames.isEmpty,
              filter.excludeShopNames.isEmpty, filter.merchant == nil, filter.tags.isEmpty, filter.tagsAll.isEmpty,
              filter.currency == nil, filter.amountMin == nil, filter.amountMax == nil else { return nil }
        var only = AssistantFilter()
        only.period = period
        let label = only.title(lang: lang, now: now)
        return L("IOU · \(label)新挂的", "IOUs · NEW IN \(label.uppercased())", lang)
    }
}
