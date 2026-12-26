//
//  KeeperDraftCardCopy.swift
//  finance · v7 AI 接口批 · 草稿卡上的字（单元 A1；契约 docs/v7/ai/AI-CONTRACTS.md §2.5、§3；UI-SPEC §3.18「草稿卡」）
//
//  草稿卡上的每个字都从 `ReceiptDraft` 拼（口径同 07 掌柜带路页 / 18 AA 页：店名、金额、时间、「以后都记到」那一行的写法
//  都借 `ReceiptCopy` / `ReceiptFormat` / `STMoney`，⛔ 不另写一套）。视图只管画 `KeeperDraftCardFace`。
//  稿图对照（screens.html 73 / 78 / 85 / 93，英文 i18n-en-4.js / i18n-en-5.js）：
//  | 草稿 | 页眉右边 | 大数（下面那行小字） | 行 | 方向条 | 大钮 | 卡下小字 |
//  |---|---|---|---|---|---|---|
//  | 店里的一张（73） | 还没付款 | £32.00 | 商户 · 时间 · 备注（没写灰字「写一句…」）· 以后〔开关〕 | — | ✓ 付款 £32.00 | 「还没记上…」 |
//  | 我付的 AA（78） | AA · 4 人 · 我付的 | £96.00（我付的 · 一共） | 商户「Nando's · 11.22 19:40」 | 阿明 小周 Sam ——每人 £24——▶ 我〔欠我〕 | ✓ 付款 £96 | — |
//  | 别人付的 AA（93） | AA · 4 人 · 小李付的 | £24.00（我的那份 · 一共 £96） | 同上 | 我 ——£24——▶ 小李〔我欠〕 | ✓ 记上 £24 | — |
//  | 只知道我的那份（F3-12 · 稿图 114） | 小李付的 · 钱还没出去 | £24.00（我的那份） | 同上（没说商户：时间「今天 20:10」） | 同上 | ✓ 记上 £24 | — |
//  | 借出（78）/ 借入（93） | 借出 · 不算花掉 · 不进电力 / 借入 · 不算进账 · 不进电力 | £200.00 | （备注有才印） | 小李 ——£200——▶ 我〔欠我〕/ 我 ——£500——▶ 小王〔我欠〕 | ✓ 记上 £200 | — |
//  | 还款 / 收回 | 还款 · 不算花掉 · 不进电力 | — | 对方「小王 · 今天 19:42」 | — | ✓ 记上 £50 | — |
//  | 进账（174，第四轮 W12） | 进账 · 不算花掉 · 不进电力 | £3,200.00 | 来源「工资」· 时间「今天 15:05」· 发工资后「自动存 £300 → 日本机票」（会自动存才印） | — | ✓ 记上 £3,200 | — |
//  | 缺店（85） | 先选一家店 | £18.00 | 商户 · 时间；候选店贴纸 | — | 灰「先选一家店」 | — |
//  N5（稿图 78 / 93 改版，RULINGS F3-11 / F3-12）：牵涉到别人的四种（我付的 AA、别人付的 AA、借出、借入）多一条方向条，
//  原来 AA 那个灰底框的字搬进方向条第二行；这四种的商户和时间并成一行（稿图 78 / 93「商户 Nando's · 11.22 19:40」，日子不带星期）；
//  借出 / 借入的「对方」那一行没了（人在方向条的名牌上、时间在方向条那一句里）。73 / 85 一个字没动。
//  规矩（稿图三张卡反推出来的，写进 A1-NOTES ③）：
//  · 「备注」行：写了就印；没写时只在「店里的一张、店已定、不是 AA」时印灰字占位（73 有、78 / 85 没有）。
//  · 「以后」行：`learnRule != nil` 且店已定、商户不空才印（`learnRule == nil` 不印 —— 契约 §2.5）。
//  · 贴纸行：草稿带着 AA 以外的贴纸才印（UI-SPEC「贴纸（有才印）」；稿图三张卡都没有，字照 64 屏的贴纸名）。
//  · 金额：大号金额一律 `STMoney.exact`（「£96.00」「£200.00」）；钮上店里的一张印到分（「付款 £32.00」），AA 与钱庄的印整数可省的
//    `STMoney.compact`（「付款 £96」「记上 £200」）—— 稿图 73 / 78 原样如此。
//  · 卡下那行小字只给「店里的一张、店已定、不是 AA」的草稿（73 有；78 的两张、85 的缺店没有）；不是主币种的草稿例外，见下面 R6W5 那条。
//  · 币种（第六轮 R6B · UI-SPEC §3.25 · 稿图 197 / 198 / 199）：这一张的币种和设置里的主币种不一样才印 ——
//    大数底下、靠右一行「CNY〔黑底小标〕人民币」；AA 那行灰字（「我付的 · 一共」）排在它下面。店里的一张、AA（谁付的都算）、钱庄几种
//    （借出 / 借入 / 进账 / 还款 / 收回）、缺店的草稿一样印；主币种的草稿一个像素不变。`face` 不传 `homeCurrency` = 不比、不印。
//  · 卡下那行小字多半句（第六轮 R6W5 · RULINGS H5-121 · 稿图 197 / 199）：不是主币种（`face.currency != nil`）的草稿，小字后面多「币种不对就点「算了」，
//    再说一次、带上币种。」—— 店里的一张接在「还没记上…」后面（中文直接接、英文隔一个空格）；AA（谁付的都算）、钱庄几种、缺店的本来没有那行小字，单印这半句
//    （`cardNote`）。主币种的、不传 `homeCurrency` 的一个字不变。一步摆出几张卡时每张自己的小字不印，这半句改接在那一组共用的那一句后面
//    （`KeeperChatSteps.noteWithCurrency`，R6C 的那一句）。
//

import Foundation
import SwiftData

/// 草稿卡用到的一家店（显示名、带「铺」的叫法、图标）。
struct KeeperDraftCardShop: Equatable, Sendable {
    var id: UUID
    /// 「咖啡」/ "Coffee"（`ReceiptCopy.shopName`）。
    var name: String
    /// 「咖啡铺」/ "Coffee shop"（`ReceiptCopy.shopLabel`）。
    var label: String
    /// STIcon 名（`TransactionCategory.iconName`）。
    var icon: String
}

/// 记上这笔工资之后会顺带存进金库的一笔（草稿卡「发工资后」那一行；第四轮 W12）。
struct KeeperDraftCardAutoSave: Equatable, Sendable {
    var goal: String
    var amount: Double
}

/// 草稿卡上的方向条（`STDebtFlow` 要的那几样）。
struct KeeperDraftCardDebt: Equatable {
    var dir: STDebtDirection
    var from: [STDebtName]
    var to: STDebtName
    var amount: String
    var cap: String
    var bold: [String]
}

/// 一张草稿卡上要画的全部字（视图在 body 里现算，不存）。
struct KeeperDraftCardFace: Equatable {
    struct Line: Equatable {
        var label: String
        var value: String
        /// 灰字占位（「写一句（可不写，写了多一个章）」）。
        var placeholder: Bool = false
        /// 「以后都记到这家店」那一行：后面跟开关。
        var learn: Bool = false
    }

    struct Candidate: Equatable {
        var id: UUID
        var name: String
        var selected: Bool
    }

    var headLeft: String
    var headRight: String
    /// 店招上的名字；nil = 缺店（虚线「哪家店？」）。
    var signName: String?
    var signIcon: String
    var amount: String
    var lines: [Line]
    /// 大数下面那行小字（「我付的 · 一共」「我的那份 · 一共 £96」「我的那份」）；nil = 不印。
    var amountCap: String?
    /// 方向条（牵涉到别人的那四种）；nil = 没有。
    var debt: KeeperDraftCardDebt?
    var candidates: [Candidate]
    var payTitle: String
    var payIcon: String?
    var canPay: Bool
    /// 卡下面那行小字。
    var note: String?
    /// 大数底下那行币种（第六轮 R6B）：这一张不是主币种才有；nil = 不印。
    var currency: CurrencyTag?

    /// 「CNY」+「人民币」。`name` 为空 = 只印码（名字查不到、退成了码本身）。
    struct CurrencyTag: Equatable {
        var code: String
        var name: String
    }

    static func == (a: KeeperDraftCardFace, b: KeeperDraftCardFace) -> Bool {
        a.headLeft == b.headLeft && a.headRight == b.headRight && a.signName == b.signName && a.signIcon == b.signIcon
            && a.amount == b.amount && a.amountCap == b.amountCap && a.lines == b.lines && a.debt == b.debt
            && a.candidates == b.candidates && a.payTitle == b.payTitle && a.payIcon == b.payIcon && a.canPay == b.canPay
            && a.note == b.note && a.currency == b.currency
    }
}

enum KeeperDraftCardCopy {

    static func zh(_ lang: String) -> Bool { lang.hasPrefix("zh") }

    // MARK: - 整张卡

    /// 一张草稿卡上的字。`shop` = `draft.shopID` 解出来的店（钱庄 / 进账不看它）；`candidates` = 缺店时的候选店；
    /// `powerOn` = 电力开着且和这张同币种（AA 框里「电力只扣这个」那半句看它）；
    /// `autoSave` = 记上这笔工资之后会顺带存进金库的那几笔（第四轮 W12，`autoSaves(for:context:)`；空 = 不印「发工资后」那一行）。
    /// `homeCurrency` = 设置里的主币种（第六轮 R6B）：这张草稿的币种和它不一样才印币种那一行；nil = 不比、不印（单测、没有主币种概念的调用）。
    static func face(draft: ReceiptDraft, shop: KeeperDraftCardShop?, learnRule: Bool?, candidates: [KeeperDraftCardShop],
                     powerOn: Bool, now: Date, lang: String, autoSave: [KeeperDraftCardAutoSave] = [],
                     homeCurrency: String? = nil) -> KeeperDraftCardFace {
        let isBank = draft.entry.isBank
        let aa = splitOf(draft)
        // 别人付的：大数是我的那份（稿图 93）；我付的：一共（78）。
        let big = aa.map { $0.paidBySomeoneElse ? $0.mine : $0.total } ?? draft.amount ?? 0
        let hasShop = isBank || shop != nil
        let plain = !isBank && aa == nil && shop != nil
        let currency = currencyTag(draft: draft, home: homeCurrency, lang: lang)
        return KeeperDraftCardFace(
            headLeft: KeeperChatCopy.draftHead(lang),
            headRight: headRight(draft: draft, aa: aa, hasShop: hasShop, lang: lang),
            signName: isBank ? ReceiptCopy.shopName(canonical: DefaultShops.bankCategoryName, lang: lang) : shop?.name,
            signIcon: isBank ? "swap" : (shop?.icon ?? "unfiled"),
            amount: STMoney.exact(big, draft.currencyCode),
            lines: lines(draft: draft, shop: shop, aa: aa, learnRule: learnRule, now: now, lang: lang, autoSave: autoSave),
            amountCap: aa.map { amountCap($0, currency: draft.currencyCode, lang: lang) },
            debt: debt(draft: draft, aa: aa, shop: shop, powerOn: powerOn, now: now, lang: lang, homeCurrency: homeCurrency),
            candidates: candidates.map { .init(id: $0.id, name: $0.name, selected: $0.id == draft.shopID) },
            payTitle: payTitle(draft: draft, aa: aa, hasShop: hasShop, lang: lang),
            payIcon: hasShop && draft.canPay ? "check" : nil,
            canPay: hasShop && draft.canPay,
            note: cardNote(plain: plain, foreign: currency != nil, lang: lang),
            currency: currency)
    }

    /// 卡下面那行小字（第六轮 R6W5 · UI-SPEC §3.25「草稿卡上的币种」第 6 条）：
    /// 原来只有「店里的一张、店已定、不是 AA」（`plain`）有「还没记上…」那一句；**不是主币种**（`foreign` = 有大数底下那行币种）的草稿再多半句
    /// 「币种不对就点「算了」…」—— 店里的一张接在原句后面（中文直接接、英文隔一个空格），本来没有这行小字的（AA 谁付的都算、钱庄几种、缺店）单印这半句。
    /// 主币种的草稿、不传 `homeCurrency` 的调用（`foreign` 恒为 false）一个字不变。
    static func cardNote(plain: Bool, foreign: Bool, lang: String) -> String? {
        switch (plain, foreign) {
        case (true, false): return KeeperChatCopy.draftNote(lang)
        case (true, true): return KeeperChatCopy.appendingWrongCurrency(to: KeeperChatCopy.draftNote(lang), lang)
        case (false, true): return KeeperChatCopy.wrongCurrencyNote(lang)
        case (false, false): return nil
        }
    }

    /// 大数底下那行币种（第六轮 R6B，稿图 197 / 198）：码先归一（去空白、大写）再和主币种比；草稿的码是空的、或和主币种一样 ⇒ nil。
    /// 名字 `CurrencyCatalog.draftCardName`（中文人民币 / 日元…；英文 Chinese yuan / Japanese yen…）。
    static func currencyTag(draft: ReceiptDraft, home: String?, lang: String) -> KeeperDraftCardFace.CurrencyTag? {
        guard let home else { return nil }
        let code = CurrencyCatalog.normalized(draft.currencyCode)
        guard !code.isEmpty, code != CurrencyCatalog.normalized(home) else { return nil }
        return KeeperDraftCardFace.CurrencyTag(code: code, name: CurrencyCatalog.draftCardName(code, lang: lang))
    }

    /// 草稿上的 AA（店里的一张才有）：几个人分（≥ 2），或别人付的、只知道我的那份（F3-12，`isShareOnly`）。
    static func splitOf(_ draft: ReceiptDraft) -> AASplitDraft? {
        guard !draft.entry.isBank, let aa = draft.aa else { return nil }
        return aa.people >= 2 || aa.isShareOnly ? aa : nil
    }

    /// 牵涉到别人的那四种：AA（谁付的都算）、借出、借入 —— 卡上多一条方向条，商户和时间并成一行。
    static func involvesOthers(_ draft: ReceiptDraft) -> Bool {
        splitOf(draft) != nil || draft.entry == .lent || draft.entry == .borrowed
    }

    // MARK: - 页眉

    /// 页眉右边：缺店「先选一家店」；AA「AA · 4 人 · 我付的」；钱庄那几种「借出 · 不算花掉 · 不进电力」；其余「还没付款」。
    static func headRight(draft: ReceiptDraft, aa: AASplitDraft?, hasShop: Bool, lang: String) -> String {
        switch draft.entry {
        case .spend:
            if !hasShop { return KeeperChatCopy.pickShopFirst(lang) }
            if let aa {
                guard let payer = aa.payerName else { return L("AA · \(aa.people) 人 · 我付的", "Split · \(aa.people) people · I paid", lang) }
                // 稿图 114（只说了我的那份）：「小李付的 · 钱还没出去」。
                if aa.isShareOnly { return L("\(payer)付的 · 钱还没出去", "\(payer) paid · nothing paid yet", lang) }
                return L("AA · \(aa.people) 人 · \(payer)付的", "Split · \(aa.people) people · \(payer) paid", lang)
            }
            return KeeperChatCopy.notPaidYet(lang)
        case .income: return bankHead(L("进账", "Income", lang), lang)
        case .lent: return bankHead(L("借出", "Lent", lang), lang)
        case .borrowed: return L("借入 · 不算进账 · 不进电力", "Borrowed · not income · not power", lang)   // 稿图 93
        case .repaid: return bankHead(L("还款", "Repaid", lang), lang)
        case .gotBack: return bankHead(L("收回", "Got back", lang), lang)
        }
    }

    private static func bankHead(_ kind: String, _ lang: String) -> String {
        L("\(kind) · 不算花掉 · 不进电力", "\(kind) · not spending · not power", lang)
    }

    // MARK: - 行

    static func lines(draft: ReceiptDraft, shop: KeeperDraftCardShop?, aa: AASplitDraft?, learnRule: Bool?,
                      now: Date, lang: String, autoSave: [KeeperDraftCardAutoSave] = []) -> [KeeperDraftCardFace.Line] {
        let merchant = (draft.merchant ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let note = (draft.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let time = ReceiptFormat.relative(draft.date, now: now, lang: lang)
        var out: [KeeperDraftCardFace.Line] = []
        if draft.entry == .lent || draft.entry == .borrowed {
            // 稿图 78 / 93：人在方向条的名牌上、时间在方向条那一句里，只剩备注（写了才印）。
            if !note.isEmpty { out.append(.init(label: L("备注", "Note", lang), value: note)) }
        } else if draft.entry == .income {
            // 稿图 174（进账草稿唯一的一张稿）：「来源 工资」「时间 今天 15:05」分两行，记上之后会顺带自动存的再一行「发工资后」
            // （第四轮 W12 · RULINGS H4-97；原来照还款那样并成一行「工资 · 今天 15:05」）。
            out.append(.init(label: L("来源", "From", lang), value: incomeFrom(draft, merchant: merchant, lang: lang)))
            out.append(.init(label: L("时间", "Time", lang), value: time))
            if !note.isEmpty { out.append(.init(label: L("备注", "Note", lang), value: note)) }
            if !autoSave.isEmpty {
                out.append(.init(label: L("发工资后", "After payday", lang), value: autoSaveValue(autoSave, currency: draft.currencyCode, lang: lang)))
            }
        } else if draft.entry.isBank {
            let who = draft.entry == .income ? incomeFrom(draft, merchant: merchant, lang: lang) : merchant
            let label = draft.entry == .income ? L("来源", "From", lang) : L("对方", "Who", lang)
            out.append(.init(label: label, value: who.isEmpty ? time : "\(who) · \(lowerFirst(time, lang))"))
            if !note.isEmpty { out.append(.init(label: L("备注", "Note", lang), value: note)) }
        } else if aa != nil {
            // 稿图 78 / 93：「商户 Nando's · 11.22 19:40」一行（日子不带星期）。
            let when = shortTime(draft.date, now: now, lang: lang)
            if merchant.isEmpty {
                out.append(.init(label: L("时间", "Time", lang), value: when))
            } else {
                out.append(.init(label: L("商户", "Place", lang), value: "\(merchant) · \(lowerFirst(when, lang))"))
            }
            if !note.isEmpty { out.append(.init(label: L("备注", "Note", lang), value: note)) }
        } else {
            if !merchant.isEmpty { out.append(.init(label: L("商户", "Place", lang), value: merchant)) }
            out.append(.init(label: L("时间", "Time", lang), value: time))
            if !note.isEmpty {
                out.append(.init(label: L("备注", "Note", lang), value: note))
            } else if shop != nil {
                out.append(.init(label: L("备注", "Note", lang), value: L("写一句（可不写，写了多一个章）", "Add a note (optional, +1 stamp)", lang), placeholder: true))
            }
            if learnRule != nil, let shop, !merchant.isEmpty {
                out.append(.init(label: L("以后", "Always", lang), value: learnValue(merchant: merchant, shop: shop, lang: lang),
                                 learn: true))
            }
        }
        let stickers = Sticker.allCases.filter { $0 != .aa && draft.stickers.contains($0) }
        if !stickers.isEmpty {
            out.append(.init(label: L("贴纸", "Stickers", lang), value: stickers.map { $0.label(lang: lang) }.joined(separator: " · ")))
        }
        return out
    }

    /// 方向条里 / 并成一行时的时刻：「今天 19:42」「昨天 19:42」「11.22 19:40」（稿图 78 / 93：日子不带星期）。
    static func shortTime(_ d: Date, now: Date, lang: String) -> String {
        let cal = StreetClock.calendar
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: now)).day ?? 99
        switch days {
        case 0: return L("今天 \(ReceiptFormat.hm(d))", "Today \(ReceiptFormat.hm(d))", lang)
        case 1: return L("昨天 \(ReceiptFormat.hm(d))", "Yesterday \(ReceiptFormat.hm(d))", lang)
        default: return "\(ReceiptFormat.dot(d)) \(ReceiptFormat.hm(d))"
        }
    }

    /// 「星巴克都记到咖啡铺」/ "Starbucks → Coffee"（稿图 73；词典 "星巴克都记到咖啡铺" → "Starbucks → Coffee"）。
    static func learnValue(merchant: String, shop: KeeperDraftCardShop, lang: String) -> String {
        L("\(merchant)都记到\(shop.label)", "\(merchant) → \(shop.name)", lang)
    }

    /// 「发工资后」那一行的字（稿图 174「自动存 £300 → 日本机票」；英文 i18n-en-8.js "auto-save # → Japan flights"）。
    /// 几个目标都要存：按引擎存的顺序一个接一个（「自动存 £120 → 日本机票、£50 → 新电脑」）；钱数 `STMoney.compact`（稿图「£300」）。
    static func autoSaveValue(_ saves: [KeeperDraftCardAutoSave], currency: String, lang: String) -> String {
        let zh = saves.map { "\(STMoney.compact($0.amount, currency)) → \($0.goal)" }.joined(separator: "、")
        let en = saves.map { "\(STMoney.compact($0.amount, currency)) → \($0.goal)" }.joined(separator: ", ")
        return L("自动存 \(zh)", "auto-save \(en)", lang)
    }

    /// 进账的「来源」：说了谁给的就印谁，否则印来源的名字（工资 / 转账…）。
    private static func incomeFrom(_ draft: ReceiptDraft, merchant: String, lang: String) -> String {
        if !merchant.isEmpty { return merchant }
        return (draft.incomeSource ?? .otherIncome).displayName(lang: lang)
    }

    /// 英文稿「Li · today 19:42」：时间接在名字后面时首字母小写（`ReceiptFormat.relative` 单独成行时是「Today 14:03」）。
    private static func lowerFirst(_ s: String, _ lang: String) -> String {
        guard !zh(lang), let first = s.first, first.isUppercase else { return s }
        return first.lowercased() + s.dropFirst()
    }

    // MARK: - 大数下面那行小字

    /// 「我付的 · 一共」/「我的那份 · 一共 £96」/「我的那份」（只知道我的那份，F3-12：不印一共）。
    static func amountCap(_ aa: AASplitDraft, currency: String, lang: String) -> String {
        guard aa.paidBySomeoneElse else { return L("我付的 · 一共", "I paid · total", lang) }
        if aa.isShareOnly { return L("我的那份", "my share", lang) }
        let total = STMoney.compact(aa.total, currency)
        return L("我的那份 · 一共 \(total)", "my share · total \(total)", lang)
    }

    // MARK: - 方向条

    static func meName(_ lang: String) -> STDebtName { STDebtName(L("我", "me", lang), me: true) }

    /// 方向条（稿图 78 / 93）。AA 要先定了店才印（第二行要说记进哪家铺，同原来的灰底框）。
    /// `homeCurrency` = 设置里的主币种，只往下传给 `loanDebt`（借入那一句教的「还小王 3000 日元」要不要带币种名）；AA 那几支不看它。nil = 不比。
    static func debt(draft: ReceiptDraft, aa: AASplitDraft?, shop: KeeperDraftCardShop?, powerOn: Bool, now: Date,
                     lang: String, homeCurrency: String? = nil) -> KeeperDraftCardDebt? {
        let code = draft.currencyCode
        if let aa {
            guard let shop else { return nil }
            return aa.paidBySomeoneElse ? owedShareDebt(aa, shop: shop, currency: code, powerOn: powerOn, lang: lang)
                                        : splitDebt(aa, shop: shop, currency: code, powerOn: powerOn, lang: lang)
        }
        guard draft.entry == .lent || draft.entry == .borrowed, let amount = draft.amount else { return nil }
        return loanDebt(draft, amount: amount, now: now, lang: lang, homeCurrency: homeCurrency)
    }

    /// 我付的 AA（78）：〔阿明〕〔小周〕〔Sam〕——每人 £24——▶〔我〕/〔欠我〕我的那份 **£24** 记进吃饭铺，电力只扣这个；**3 张欠条**进钱庄。
    /// 名单不全（说了几个人、没说名字）就一块名牌「另外 3 个人」（原来灰底框的说法）。每人多少 = (一共 − 我的那份) ÷ 欠条张数，按币种取整。
    static func splitDebt(_ aa: AASplitDraft, shop: KeeperDraftCardShop, currency: String, powerOn: Bool,
                          lang: String) -> KeeperDraftCardDebt {
        let mine = STMoney.compact(aa.mine, currency)
        let n = aa.iouCount
        let each = STMoney.compact(MoneyRounding.round(aa.othersOwe / Double(max(1, n)), to: currency), currency)
        let names = aa.names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let from = names.count == n && n > 0
            ? names.map { STDebtName($0) }
            : [STDebtName(L("另外 \(n) 个人", n == 1 ? "1 other" : "\(n) others", lang))]
        let ious = zh(lang) ? "\(n) 张欠条" : (n == 1 ? "1 IOU" : "\(n) IOUs")
        let cap: String
        if zh(lang) {
            cap = "我的那份 \(mine) 记进\(shop.label)\(powerOn ? "，电力只扣这个" : "")；\(ious)进钱庄。"
        } else {
            cap = "My share \(mine) goes to \(shop.name)\(powerOn ? "; power only takes this" : ""). \(ious) \(n == 1 ? "goes" : "go") to the Bank."
        }
        return KeeperDraftCardDebt(dir: .owedToMe, from: from, to: meName(lang), amount: L("每人 \(each)", "\(each) each", lang),
                                   cap: cap, bold: [mine, ious])
    }

    /// 别人付的 AA（93）/ 只知道我的那份（F3-12）：〔我〕——£24——▶〔小李〕/〔我欠〕小李先付了。**£24** 记进吃饭铺，电力只扣这个；
    /// **1 张欠条**挂在钱庄「我欠别人」。
    static func owedShareDebt(_ aa: AASplitDraft, shop: KeeperDraftCardShop, currency: String, powerOn: Bool,
                              lang: String) -> KeeperDraftCardDebt {
        let payer = aa.payerName ?? ""
        let mine = STMoney.compact(aa.mine, currency)
        let ious = L("1 张欠条", "1 IOU", lang)
        let cap: String
        if zh(lang) {
            cap = "\(payer)先付了。\(mine) 记进\(shop.label)\(powerOn ? "，电力只扣这个" : "")；\(ious)挂在钱庄「我欠别人」。"
        } else {
            cap = "\(payer) paid first. \(mine) goes to \(shop.name)\(powerOn ? "; power only takes this" : ""). \(ious) is kept in the Bank under \"I owe\"."
        }
        return KeeperDraftCardDebt(dir: .iOwe, from: [meName(lang)], to: STDebtName(payer), amount: mine, cap: cap, bold: [mine, ious])
    }

    /// 借出（78）/ 借入（93）：〔小李〕——£200——▶〔我〕/〔欠我〕今天 19:42 · **1 张欠条**进钱庄，还了说「小李还了」
    /// （F7-31：不用「他」；稿图 0a10f38d 的 78 连名字也不重复，英文 "when it's repaid"）。
    /// 〔我〕——£500——▶〔小王〕/〔我欠〕今天 19:45 · **1 张欠条**挂在钱庄「我欠别人」，还的时候说「还小王 500」。
    /// 没说对方是谁：名牌写「对方」（原来那一行的标签），后半句不印。
    /// 借入那半句「还的时候说「还小王 500」」只在没联网的掌柜认得出那一句时才印：没联网的闸（`KeeperIOUPhrases.needsTools`，`handleOnDevice` 的第一步）
    /// 认不出几种名字的样子（英文两个词以上的「Li Wei」「Mr Li」、带重音的「José」、中文句子里带标点或超过 6 个字的拉丁名……），
    /// 用户照着说那一句，没联网的掌柜会把它当一笔花销办 —— 按了就把还款记成花销。闸上架前不动，所以由卡自己判：要教的那一句拼出来只读地交给
    /// `needsTools`（印的和判的是同一个字符串），回 true 才印；认不出就照「没说对方是谁」那一种写法，不印那半句，名牌照旧写那个名字。
    /// 认得出时逐字不变。同一个口径见回执卡那边的 `AssistantPreviewCopy.owedShareSub`。借出那一支（「小李还了」）不动。
    ///
    /// 外币（`homeCurrency`，只有借入那一支用它）：欠条不是主币种时，要教的那一句里数后面接一个空格 + 币种名 ——
    /// 「还小王 3000 日元」/ `pay Wang back 3000 yen`（光说「还小王 3000」会被当成主币种）。币种名是回执卡那边的
    /// `AssistantPreviewCopy.repayCurrencyName`（中文名、英文小写短名，短名表里没有的接码，如 `XOF`），同回执卡 `owedShareSub` 的写法。
    /// 「是外币」的判法和卡上大数底下那行币种同一个口径（`currencyTag(draft:home:lang:)`：码先归一再和主币种比）；`homeCurrency == nil` = 不比、不算外币，
    /// 那一句不带币种名，和没有这个参数时逐字相同（主币种的草稿也逐字相同）。带上币种名之后的那一句照旧先交给 `needsTools`：印的和判的仍是同一个字符串，
    /// 认得才印，认不出退成没有后半句的写法。借出那一支（句子里没有数）不看 `homeCurrency`。
    static func loanDebt(_ draft: ReceiptDraft, amount: Double, now: Date, lang: String,
                         homeCurrency: String? = nil) -> KeeperDraftCardDebt {
        let who = (draft.merchant ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let code = draft.currencyCode
        let money = STMoney.compact(amount, code)
        let when = shortTime(draft.date, now: now, lang: lang)
        let ious = L("1 张欠条", "1 IOU", lang)
        let plate = STDebtName(who.isEmpty ? L("对方", "them", lang) : who)
        let say = KeeperBankCopy.chipAmount(amount, code)
        if draft.entry == .lent {
            let tail: String
            if zh(lang) {
                // RULINGS F7-31：指对方不用代词（原稿「他还了说」）；稿图 0a10f38d 的 78 写成「还了说「小李还了」」（i18n-en-7.js 英文同）。
                tail = who.isEmpty ? "\(ious)进钱庄。" : "\(ious)进钱庄，还了说「\(who)还了」。"
            } else {
                tail = who.isEmpty ? "\(ious) goes to the Bank." : "\(ious) goes to the Bank; when it's repaid, say \"\(who) paid back\"."
            }
            return KeeperDraftCardDebt(dir: .owedToMe, from: [plate], to: meName(lang), amount: money,
                                       cap: "\(when) · \(tail)", bold: [ious])
        }
        // 要教的那一句（引号里的，一个字不差）：印的和判的用同一个字符串；闸认不出就不印那半句（见上面的注释）。
        // 外币：数后面接币种名（同回执卡 `owedShareSub`；是不是外币和大数底下那行币种同一个口径）。
        let foreign = currencyTag(draft: draft, home: homeCurrency, lang: lang) != nil
        let said = foreign ? "\(say) \(AssistantPreviewCopy.repayCurrencyName(code, lang))" : say
        let sentence = zh(lang) ? "还\(who) \(said)" : "pay \(who) back \(said)"
        let teaches = !who.isEmpty && KeeperIOUPhrases.needsTools(sentence)
        let tail: String
        if zh(lang) {
            tail = teaches ? "\(ious)挂在钱庄「我欠别人」，还的时候说「\(sentence)」。" : "\(ious)挂在钱庄「我欠别人」。"
        } else {
            tail = teaches ? "\(ious) is kept in the Bank under \"I owe\"; to repay, say \"\(sentence)\"."
                : "\(ious) is kept in the Bank under \"I owe\"."
        }
        return KeeperDraftCardDebt(dir: .iOwe, from: [meName(lang)], to: plate, amount: money, cap: "\(when) · \(tail)", bold: [ious])
    }

    /// "Ming, Zhou and Sam"。
    static func englishList(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
    }

    // MARK: - 大钮

    /// 「付款 £32.00」/「付款 £96」/「记上 £200」；别人付的 AA「记上 £24」（钱还没出去，稿图 93）；缺店「先选一家店」；没金额「先输入金额」。
    static func payTitle(draft: ReceiptDraft, aa: AASplitDraft?, hasShop: Bool, lang: String) -> String {
        guard hasShop else { return KeeperChatCopy.pickShopFirst(lang) }
        guard draft.canPay, let amount = draft.amount else { return L("先输入金额", "Enter an amount first", lang) }
        if draft.entry.isBank { return KeeperChatCopy.log(STMoney.compact(amount, draft.currencyCode), lang) }
        if let aa, aa.paidBySomeoneElse { return KeeperChatCopy.log(STMoney.compact(aa.mine, draft.currencyCode), lang) }
        if let aa { return KeeperChatCopy.pay(STMoney.compact(aa.total, draft.currencyCode), lang) }
        return KeeperChatCopy.pay(STMoney.exact(amount, draft.currencyCode), lang)
    }

    // MARK: - 从库里取（视图用）

    /// 一家店 → 草稿卡用的那几样字。
    static func shop(_ c: TransactionCategory, lang: String) -> KeeperDraftCardShop {
        KeeperDraftCardShop(id: c.id, name: ReceiptCopy.shopName(c, lang: lang), label: ReceiptCopy.shopLabel(c, lang: lang),
                            icon: c.iconName)
    }

    @MainActor static func shop(id: UUID?, context: ModelContext, lang: String) -> KeeperDraftCardShop? {
        guard let id, let c = ShopsEngine.shop(id: id, context: context) else { return nil }
        return shop(c, lang: lang)
    }

    /// 电力开着、且和这张同币种（方向条「电力只扣这个」）。
    @MainActor static func powerOn(currency: String, context: ModelContext) -> Bool {
        guard let p = PowerEngine.status(context: context) else { return false }
        return ReceiptRules.code(p.currencyCode) == ReceiptRules.code(currency)
    }

    /// 视图入口：从模型现算一张卡的字。
    @MainActor static func face(model: KeeperDraftCardModel, context: ModelContext, now: Date, lang: String) -> KeeperDraftCardFace {
        let shop = shop(id: model.draft.shopID, context: context, lang: lang)
        let candidates = model.candidateShopIDs.prefix(3).compactMap { self.shop(id: $0, context: context, lang: lang) }
        return face(draft: model.draft, shop: shop, learnRule: model.learnRule, candidates: candidates,
                    powerOn: powerOn(currency: model.draft.currencyCode, context: context), now: now, lang: lang,
                    autoSave: autoSaves(for: model.draft, context: context), homeCurrency: StreetSettings.homeCurrency)
    }

    /// 记上这张草稿之后会顺带自动存的那几笔（第四轮 W12 · RULINGS H4-97 · 稿图 174）：只有进账、来源是工资才有 ——
    /// 同 `ReceiptWriter.payIncome` → `IncomeEngine.add` 走 `applyPayday` 的条件（`source == .salary`）；存哪几个目标、各存多少是
    /// `AssistantPaydayPreview.saves`（`applyPayday` 的同一套算法、只算不写；两边对得上由 `AIW3NewBehaviorTests.paydayPreviewMatchesWhatTheEngineSaves`
    /// 钉着），所以卡上这一行、记上之后回执标题的「· 存 £300」、返回里的 `auto_saved` 是同一份。卡在会话流里现算：目标改了，卡跟着变。
    @MainActor static func autoSaves(for draft: ReceiptDraft, context: ModelContext) -> [KeeperDraftCardAutoSave] {
        guard draft.entry == .income, draft.incomeSource == .salary else { return [] }
        return AssistantPaydayPreview.saves(currency: draft.currencyCode, context: context)
            .map { KeeperDraftCardAutoSave(goal: $0.goal, amount: $0.amount) }
    }

    /// 卡收起之后（没有 `outcome` 时）那一行的标题：「星巴克 £32.00」（别人付的 AA 印我的那份，同卡上的大数）。
    static func collapsedTitle(_ draft: ReceiptDraft, lang: String) -> String {
        let merchant = (draft.merchant ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let big = draft.aa.map { $0.paidBySomeoneElse ? $0.mine : $0.total } ?? draft.amount ?? 0
        let money = STMoney.exact(big, draft.currencyCode)
        return merchant.isEmpty ? money : "\(merchant) \(money)"
    }
}
