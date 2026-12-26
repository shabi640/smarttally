//
//  AssistantPreviewCopy.swift
//  finance · v7 AI 接口批 · 预览存储与草稿卡的字（单元 C1；契约 docs/v7/ai/AI-CONTRACTS.md §2.12、§4.1）
//
//  只属于预览存储 / 草稿卡付款这一层的字：落库失败的原因、回执卡上那一行、掌柜引擎那条路办成之后的那句。
//  几张卡共用的固定字（章、钮、「好，没动。」…）在 `Chat/KeeperChatCopy.swift`（总控），这里不重复。
//  英文一律直引号；金额走 `STMoney`，时间走 `STDates`。
//

import Foundation

enum AssistantPreviewCopy {

    // MARK: 了结时的原因（`failed` 的 `error`；用户和模型都看）

    static func unknownPreview(_ lang: String) -> String {
        L("那张卡已经作废了，要的话再说一遍。", "That card is no longer valid. Say it again if you want it.", lang)
    }
    static func stillApplying(_ lang: String) -> String { L("正在写，稍等。", "Still writing it.", lang) }
    static func notWritten(_ lang: String) -> String { L("没写进去，账没动。", "Couldn't write it; nothing changed.", lang) }
    static func amountInvalid(_ lang: String) -> String { L("金额要大于 0。", "The amount has to be more than 0.", lang) }
    static func pickShopFirst(_ lang: String) -> String { L("先选一家店。", "Pick a shop first.", lang) }
    static func receiptGone(_ lang: String) -> String {
        L("那张小票已经不在了。", "That receipt is gone.", lang)
    }
    static func changedAfterPreview(_ lang: String) -> String {
        L("那张小票在摆出来之后又被改过了，没动它。", "That receipt changed after the card went up, so nothing was written.", lang)
    }
    static func shopGone(_ lang: String) -> String { L("那家店已经不在了。", "That shop is gone.", lang) }
    static func shopClosed(_ name: String, _ lang: String) -> String {
        L("\(name)已经关了。", "\(name) is closed.", lang)
    }
    static func futureDate(_ lang: String) -> String { L("日子不能在今天之后。", "The date can't be after today.", lang) }
    static func aaInvalid(_ lang: String) -> String {
        L("AA 分不开：人数要 2 到 50，我的那份要小于一共。", "The split doesn't work: 2–50 people, and my share must be less than the total.", lang)
    }
    static func alreadyUndone(_ lang: String) -> String { L("那一条已经撤过了。", "That one was already undone.", lang) }
    static func notUndoable(_ lang: String) -> String { L("那一条撤销不了。", "That one can't be undone.", lang) }
    static func recordGone(_ lang: String) -> String {
        L("那条回执已经不在了（只留最近 200 条）。", "That history item is gone (only the last 200 are kept).", lang)
    }
    static func databaseUnavailable(_ lang: String) -> String {
        L("账本现在打不开，什么都没写。", "The ledger can't be opened right now; nothing was written.", lang)
    }

    static func stickerRefusal(_ refusal: StickerEngine.Refusal, _ lang: String) -> String {
        switch refusal {
        case .unchanged: return L("贴纸本来就是这样。", "The sticker is already like that.", lang)
        case .notAShopReceipt: return L("这张贴纸只给店里的普通小票。", "That sticker only goes on ordinary shop receipts.", lang)
        case .notASpend: return L("报销只给花出去的小票。", "Claims only go on money spent.", lang)
        case .alreadySettled: return L("报销已经到账，撕不掉；去钱庄那张上处理。", "The claim is already paid back; handle it in the Bank.", lang)
        case .notFound: return L("那件保修找不到了。", "That warranty is gone.", lang)
        case .invalidDate: return L("保到的日子不能早于买的那天。", "The warranty can't end before the purchase date.", lang)
        case .emptyName: return L("名字是空的。", "The name is empty.", lang)
        }
    }

    /// 掌柜引擎那条路：没办成时掌柜说的那一句（稿图 76「没撤成：那张小票刚才又被改过了。」那种，照实说、不重试）。
    static func failedSay(_ reason: String?, _ lang: String) -> String {
        guard let reason, !reason.isEmpty else { return notWritten(lang) }
        return L("没办成：\(reason)", "Didn't go through: \(reason)", lang)
    }

    // MARK: 回执卡上的「撤销」没撤完（FX-B · R1-3）

    /// 那一行的标题：「没撤完：3 条里撤了 1 条」/ "Not fully undone: 1 of 3".
    static func undoPartialTitle(done: Int, total: Int, _ lang: String) -> String {
        L("没撤完：\(total) 条里撤了 \(done) 条", "Not fully undone: \(done) of \(total)", lang)
    }

    /// 小字：还留着的那几条 + 卡住的原因 + 去哪撤：「还在：以后 X 都记到咖啡铺 · 那一条撤销不了。· 去回执页撤」。
    static func undoPartialSub(left: [String], reason: String, _ lang: String) -> String {
        let names = left.joined(separator: L("、", "; ", lang))
        return L("还在：\(names) · \(reason) · 去回执页撤", "Still there: \(names) · \(reason) · undo it from History", lang)
    }

    // MARK: 草稿卡

    /// 草稿卡收成的那一行 / 没办、过期时那一行的标题：「星巴克 £32.00 → 咖啡铺」/ "Starbucks £32.00 → Coffee"（稿图 74 的 stub）。
    /// 箭头后面店的写法同付了的那一行（`KeeperStubCopy.shopInTitle`；第五轮 R5B 跟进：原来中文印「→ 咖啡」）；没有商户时打头的那个店名照旧不带「铺」。
    static func draftTitle(_ draft: ReceiptDraft, lang: String) -> String {
        let total = draft.aa?.total ?? draft.amount ?? 0
        let money = STMoney.exact(total, draft.currencyCode)
        let who = (draft.merchant ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let shop = draft.shopName.map { ShopNaming.displayName(canonical: $0, lang: lang) }
        let into = draft.shopName.map { KeeperStubCopy.shopInTitle(canonical: $0, lang: lang) }
        switch draft.entry {
        case .spend:
            let head = who.isEmpty ? (shop ?? "") : who
            let base = head.isEmpty ? money : "\(head) \(money)"
            return into.map { "\(base) → \($0)" } ?? base
        case .income: return L("进账 · \(who) \(money)", "Income · \(who) \(money)", lang)
        case .lent: return L("借给\(who) \(money)", "Lent \(who) \(money)", lang)
        case .borrowed: return L("借了\(who)的 \(money)", "Borrowed from \(who) \(money)", lang)
        case .repaid: return L("还了\(who) \(money)", "Paid \(who) back \(money)", lang)
        case .gotBack: return L("\(who)还了 \(money)", "\(who) paid back \(money)", lang)
        }
    }

    /// 回执卡右边的「+1 章」（稿图 74；英文照 i18n-en-2「# 章」→ stamp / stamps）。
    static func gain(_ stamps: Int, _ lang: String) -> String? {
        guard stamps > 0 else { return nil }
        return L("+\(stamps) 章", stamps == 1 ? "+1 stamp" : "+\(stamps) stamps", lang)
    }

    /// 回执卡小字：「No.0412 · 14:03 · 本月 £73.80」（稿图 74；英文 "No.# · # · month #"）。
    /// 第六轮 R6B（稿图 197）：不是主币种的多一截 `currency`（`receiptCurrency`，「JPY 日元」）放在时刻后面：
    /// 「No.0362 · 12:31 · JPY 日元 · 本月 ¥18,400」/ "No.0362 · 12:31 · JPY yen · month ¥18,400"；没有本月合计的「No.0362 · 12:31 · JPY 日元」。
    /// 英文「本月」一律 "month"（设计 11-17 定了：照 74 写 month，UI-SPEC §3.26 第 4 件；稿图 197 原来的 "this month" 是词典写岔了）。
    /// `currency == nil`（主币种）时和第六轮之前逐字相同。
    static func paidSub(number: Int, time: String, monthTotal: String?, currency: String? = nil, _ lang: String) -> String {
        let no = String(format: "No.%04d", number)
        var head = "\(no) · \(time)"
        if let currency { head += " · \(currency)" }
        guard let monthTotal else { return head }
        return L("\(head) · 本月 \(monthTotal)", "\(head) · month \(monthTotal)", lang)
    }

    /// 回执卡小字里时刻后面那一截币种（第六轮 R6B，稿图 197 / 205）：不是主币种回「JPY 日元」/ "JPY yen"（码 + 空格 + `CurrencyCatalog.receiptName`；
    /// 名字查不到 / 英文短名表里没有时只有码）；是主币种回 nil（小字逐字不变）。两边的码先归一（去空白、大写）再比。
    static func receiptCurrency(_ code: String, home: String, _ lang: String) -> String? {
        let c = CurrencyCatalog.normalized(code)
        guard !c.isEmpty, c != CurrencyCatalog.normalized(home) else { return nil }
        let name = CurrencyCatalog.receiptName(c, lang: lang)
        return name.isEmpty ? c : "\(c) \(name)"
    }

    /// 「还了说「还小李 3000 日元」」里还的那个数后面接的币种名（第六轮 R6B，稿图 205）：中文 `nameZh`、英文小写短名（同回执小字）；
    /// 名字是空的（没有短名 / 查不到）就接码（`pay Li back 3000 XOF`）。
    static func repayCurrencyName(_ code: String, _ lang: String) -> String {
        let c = CurrencyCatalog.normalized(code)
        let name = CurrencyCatalog.receiptName(c, lang: lang)
        return name.isEmpty ? c : name
    }

    /// 钱庄那几种（借出 / 借入 / 进账 / 还款 / 收回）回执卡的小字：只有时刻「14:03」；不是主币种的后面接「· JPY 日元」（稿图没画，照 197 的写法接）。
    /// `currency == nil` 时就是时刻本身。
    static func bankSub(time: String, currency: String? = nil, _ lang: String) -> String {
        guard let currency else { return time }
        return "\(time) · \(currency)"
    }

    /// 掌柜引擎那条路：付了款之后掌柜那一句（稿图 74「记好了，星巴克 £32.00，在咖啡铺。」）。`shop` = 店的规范名。
    static func paidSay(merchant: String, money: String, shop: String, _ lang: String) -> String {
        let zhShop = ReceiptCopy.shopLabel(canonical: shop, lang: lang)
        let enShop = ShopNaming.displayName(canonical: shop, lang: lang)
        return L("记好了，\(merchant) \(money)，在\(zhShop)。", "Logged: \(merchant) \(money), in \(enShop).", lang)
    }

    /// 钱庄那几种（借出 / 借入 / 还款 / 进账）记好之后那一句：「记好了，借给小李 £200.00。」。
    static func paidSay(title: String, _ lang: String) -> String {
        L("记好了，\(title)。", "Logged: \(title).", lang)
    }

    // MARK: 别人付的 AA（N5，稿图 94；英文 i18n-en-5.js）

    /// 回执卡标题：「Nando's £24 → 吃饭铺〔我欠〕小李 £24」/ "Nando's £24 → Food [I OWE] Li £24"。`shop` = 店的规范名。
    static func owedShareTitle(merchant: String, mine: String, shop: String, payer: String, _ lang: String) -> KeeperStubTitleTag {
        let place = L(zh: ReceiptCopy.shopLabel(canonical: shop, lang: lang), en: ShopNaming.displayName(canonical: shop, lang: lang), lang)
        let head = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        return KeeperStubTitleTag(dir: .iOwe, before: head.isEmpty ? "\(mine) → \(place)" : "\(head) \(mine) → \(place)",
                                  after: "\(payer) \(mine)")
    }

    /// 回执卡小字：「AA 4 人 · 小李付的 · 还了说「还小李 24」」；不知道几个人：「AA · 小李付的 · …」。
    /// 英文 "split ×4 · Li paid · to repay say "pay Li back 24""。
    /// 第六轮 R6B（稿图 205，UI-SPEC §3.26 第 5 件）：不是主币种时（`currency` = `receiptCurrency` 给的「JPY 日元」）小字变两行，用 `\n` 接成一个字符串：
    /// 第一行「AA 4 人 · 小李付的 · JPY 日元」（英文 "split ×4 · Li paid · JPY yen"，只有这一行里的币种加粗），
    /// 第二行「还了说「还小李 3000 日元」」（英文 `to repay say "pay Li back 3000 yen"`）—— 还的那个数后面接 `repayName`（`repayCurrencyName`）：
    /// 光说「还小李 3000」会被当成主币种（英镑）。`currency == nil`（主币种）时和第六轮之前逐字相同，一行。
    /// ⚠️ 设计的条件是「掌柜认不了带币种的还款句子就不印那半句」：联网时 `propose_iou` 收 `currency`（`AssistantTools.json`），认得出；
    /// 没联网时「还小李 …」这种点名还钱的句子（名字是闸认得的样子，带不带币种都一样）回「要联网」（`KeeperIOUPhrases.needsTools`）。**没在真模型上验过**。
    ///
    /// 只在没联网的掌柜认得出那一句时才印教人还钱的那半句：没联网的闸（`KeeperIOUPhrases.needsTools`，`handleOnDevice` 的第一步）认不出几种名字的样子
    /// （英文两个词以上的名字「Li Wei」「Mr Li」、带重音的「José」、中文句子里带标点或超过 6 个字的拉丁名……），用户照着说那一句，
    /// 没联网的掌柜就交给规则引擎当一笔花销办、摆出花销草稿卡 —— 按了就把还款记成花销。闸上架前不动，所以由回执卡自己判：
    /// 要教的那一句（`repaySentence`，印的和判的是同一个字符串）只读地交给 `KeeperIOUPhrases.needsTools`，回 true 才印那半句；
    /// 认不出就不印，样子照没有那半句时的排法 —— 主币种只剩「AA 4 人 · 小李付的」一行，外币只剩第一行「AA 4 人 · 小李付的 · JPY 日元」，没有换行、没有第二行。
    /// 认得出时输出和原来逐字相同。
    static func owedShareSub(people: Int?, payer: String, say: String, currency: String? = nil, repayName: String? = nil,
                             _ lang: String) -> String {
        let head = people.map { $0 >= 2 ? L("AA \($0) 人", "split ×\($0)", lang) : nil } ?? nil
        let kind = head ?? L("AA", "split", lang)
        let amount = currency == nil ? say : (repayName.map { "\(say) \($0)" } ?? say)
        let sentence = repaySentence(payer: payer, amount: amount, lang)
        let teaches = KeeperIOUPhrases.needsTools(sentence)
        guard let currency else {
            let base = L("\(kind) · \(payer)付的", "\(kind) · \(payer) paid", lang)
            guard teaches else { return base }
            return L("\(base) · 还了说「\(sentence)」", "\(base) · to repay say \"\(sentence)\"", lang)
        }
        let first = L("\(kind) · \(payer)付的 · \(currency)", "\(kind) · \(payer) paid · \(currency)", lang)
        guard teaches else { return first }
        let second = L("还了说「\(sentence)」", "to repay say \"\(sentence)\"", lang)
        return "\(first)\n\(second)"
    }

    /// 教用户的那句还款话（引号里的那一句，一个字不差）：中文「还小李 3000 日元」、英文 `pay Li back 3000 yen`。`amount` = 数（外币时已接了币种名）。
    static func repaySentence(payer: String, amount: String, _ lang: String) -> String {
        L("还\(payer) \(amount)", "pay \(payer) back \(amount)", lang)
    }

    /// 掌柜引擎那条路：「记好了：我的那份 £24 在吃饭铺；欠小李 £24，挂在钱庄。」（稿图 94）。
    static func owedShareSay(mine: String, shop: String, payer: String, _ lang: String) -> String {
        L("记好了：我的那份 \(mine) 在\(ReceiptCopy.shopLabel(canonical: shop, lang: lang))；欠\(payer) \(mine)，挂在钱庄。",
          "Logged: my share \(mine) is in \(ShopNaming.displayName(canonical: shop, lang: lang)); I owe \(payer) \(mine), kept in the Bank.", lang)
    }
}
