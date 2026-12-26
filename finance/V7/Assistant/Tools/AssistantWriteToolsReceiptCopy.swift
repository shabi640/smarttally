//
//  AssistantWriteToolsReceiptCopy.swift
//  finance · v7 AI 接口批 · 记一笔 / 改删一张 / 撤销 的字（单元 C1；契约 §4.1）
//
//  两类：① 给模型的一句（`message`，用户的语言，⛔ 不带内部类型名）；② 确认小票上的字（UI-SPEC §3.18 规矩 2：
//  后果行、风险提示全由代码拼，不经模型）。中文照稿图 screens.html 74 / 75 / 91，英文照 `mockups/i18n-en-4.js`；英文一律直引号。
//

import Foundation

enum AssistantWriteToolsReceiptCopy {

    // MARK: - 给模型的一句（出错时）

    static func notObject(_ lang: String) -> String { L("参数要是一个对象。", "The input must be an object.", lang) }
    static func amountInvalid(_ lang: String) -> String {
        L("amount 要给一个大于 0 的数（符号由 entry 定）。", "amount must be a number greater than 0 (the sign comes from entry).", lang)
    }
    /// 金额按币种的最小单位取整之后是 0（0.004 英镑、0.4 日元；W3 · 清单 D2）。
    static func amountRoundsToZero(_ currency: String, _ lang: String) -> String {
        L("这个数按 \(currency) 的最小单位取整是 0，记不下。", "That rounds to 0 in \(currency), so it can't be logged.", lang)
    }
    /// 还款比这个人挂着的欠条加起来还多（W3 · 清单 D4）：记下去多出来的那一截也挂到欠条上、记的时候一个字都不提（同 `propose_iou` 的「比欠的多了」）。
    static func repayOverIOU(who: String, owed: String, amount: String, extra: String, _ lang: String) -> String {
        L("\(who)挂着的欠条加起来只剩 \(owed)，这笔 \(amount) 比它多。还清就记 \(owed)；多出来的 \(extra) 是什么钱，先问用户再另记。",
          "\(who)'s open IOUs come to \(owed) in all; \(amount) is more. To settle them, log \(owed); ask the user what the extra \(extra) is before logging it separately.", lang)
    }
    /// 还款没写币种、这个人挂着的欠条主币种一张都没有（只有别的币种）：没写币种会落成主币种，记成一笔主币种的还款、别的币种那张照旧挂着
    /// （复核实测：我只欠阿森一张 ¥3,000，没给币种的 `propose_receipt(repaid)` 摆出「还给阿森 £3,000.00」）。
    /// 只管 `.repaid`（我还别人）；口气照 `repayOverIOU`，模型拿到这句会去问用户是不是还那一张，再带上 `currency` 记。
    /// `others` = 他挂着的每一种别的币种一项（币种码、那种币种剩下的合计），调用方按币种码字母序给。
    static func repayOnlyOtherCurrencies(who: String, home: String, amount: String, others: [(code: String, total: Double)],
                                         _ lang: String) -> String {
        let homeZh = CurrencyCatalog.nameZh(home)
        let list = otherCurrencyList(others, lang)
        return L("\(who)挂着的欠条没有\(homeZh)的，只有 \(list)。这笔没写币种，会按主币种记成 \(amount)；先问用户是不是还那一张，再带上 currency 记。",
                 "\(who) has no open IOU in \(home); only \(list). This repayment has no currency and would be logged as \(amount): ask the user whether it pays that one, then log it with currency.", lang)
    }
    /// 上一条的镜像：「别人还我」（`.gotBack`）没写币种、这个人欠用户的欠条主币种一张都没有、只有别的币种（阿森欠我 ¥3,000，
    /// `got_back` 不带币种 3000 摆出英镑草稿卡）。`others` 的拼法与上一条同一份（`otherCurrencyList`）；模型拿到这句会去问用户是不是他还的那一张。
    static func gotBackOnlyOtherCurrencies(who: String, home: String, amount: String, others: [(code: String, total: Double)],
                                           _ lang: String) -> String {
        let homeZh = CurrencyCatalog.nameZh(home)
        let list = otherCurrencyList(others, lang)
        return L("\(who)欠用户的欠条没有\(homeZh)的，只有 \(list)。这笔没写币种，会按主币种记成 \(amount)；先问用户是不是\(who)还的那一张，再带上 currency 记。",
                 "\(who) has no open IOU to the user in \(home); only \(list). This repayment has no currency and would be logged as \(amount): ask the user whether it pays back that one, then log it with currency.", lang)
    }
    /// 「¥3,000（JPY）、€40.00（EUR）」/「¥3,000 (JPY), €40.00 (EUR)」：每种别的币种一项（剩下的合计 + 币种码），中文用「、」、英文用 ", "；顺序照传进来的。
    private static func otherCurrencyList(_ others: [(code: String, total: Double)], _ lang: String) -> String {
        let zh = lang.hasPrefix("zh")   // 与 `L` 同一个分派口径
        let parts: [String] = others.map { (item: (code: String, total: Double)) -> String in
            let money = STMoney.exact(item.total, item.code)
            return zh ? "\(money)（\(item.code)）" : "\(money) (\(item.code))"
        }
        return parts.joined(separator: zh ? "、" : ", ")
    }
    static func unknownEntry(_ entry: String, _ lang: String) -> String { L("不认识的 entry：\(entry)。", "Unknown entry: \(entry).", lang) }
    static func topUpUnsupported(_ lang: String) -> String {
        L("充值、储值卡这一版没有了。", "Top-ups and stored-value cards aren't in this version.", lang)
    }
    static func unknownCurrency(_ code: String, _ lang: String) -> String { L("不认识的币种：\(code)。", "Unknown currency: \(code).", lang) }
    static func tooLong(_ field: String, _ max: Int, _ lang: String) -> String {
        L("\(field) 最多 \(max) 个字。", "\(field) is at most \(max) characters.", lang)
    }
    static func badDate(_ text: String, _ lang: String) -> String {
        L("日期要写成 YYYY-MM-DD：\(text)。", "Dates are YYYY-MM-DD: \(text).", lang)
    }
    static func badTime(_ text: String, _ lang: String) -> String { L("时间要写成 HH:mm：\(text)。", "Times are HH:mm: \(text).", lang) }
    static func futureDate(_ lang: String) -> String { AssistantPreviewCopy.futureDate(lang) }
    /// 日子早于 `AssistantReceiptInput.earliestDay`（FX-B · R1-9）。
    static func tooEarly(_ day: String, _ lang: String) -> String {
        L("日子不能早于 \(day)。", "The date can't be before \(day).", lang)
    }
    /// AA 的名字给多了：名字是「别人」的，最多人数减一个（FX-B · R1-9）。
    static func aaTooManyNames(_ max: Int, _ lang: String) -> String {
        L("aa.names 是另外几个人的名字，最多 \(max) 个（人数减去你自己）。",
          "aa.names are the other people's names: at most \(max) (people minus you).", lang)
    }
    static func aaNamesNotStrings(_ lang: String) -> String {
        L("aa.names 要是一组名字（字符串）。", "aa.names must be an array of names (strings).", lang)
    }

    /// `propose_receipt_edit` 指到了钱庄的行（FX-B · R1-2）：这个接口只改删店里的小票；各档该走哪个接口 / 哪一页。
    static func bankRowUnsupported(_ kind: SearchEngine.Kind, _ lang: String) -> String {
        switch kind {
        case .lent, .borrowed:
            return L("这是钱庄里的一张欠条，不在这里改删：结清、改金额、删掉用 propose_iou；或用 show_page(iou) 带用户去那张欠条。",
                     "This is an IOU in the Bank and can't be changed here: settle, change the amount or delete it with propose_iou, or open it with show_page(iou).", lang)
        case .repayment:
            return L("这是挂在欠条下面的一笔还款，不在这里改删：用 show_page(iou) 带用户去那张欠条，或用 propose_undo 撤销记下它的那条回执。",
                     "This is a repayment on an IOU and can't be changed here: open the IOU with show_page(iou), or undo the history item that logged it with propose_undo.", lang)
        case .claim:
            return L("这是钱庄里的一张报销单，不在这里改删：到账用 propose_iou(claim_paid)，不报了用 propose_iou(claim_dropped)；或 show_page(claim)。",
                     "This is a claim in the Bank and can't be changed here: use propose_iou(claim_paid) when it's paid back, propose_iou(claim_dropped) to drop it, or show_page(claim).", lang)
        case .vault:
            return L("这是金库的一笔存取，不在这里改删：存取用 propose_vault；或用 show_page(bank_vault) 带用户去金库。",
                     "This is a Vault deposit or withdrawal and can't be changed here: use propose_vault, or open the Vault with show_page(bank_vault).", lang)
        case .income, .spend, .refund, .bill:
            return L("这是一笔进账，不在这里改删：用 show_page(bank_income) 带用户去进账那一页办。",
                     "This is income and can't be changed here: open the income page with show_page(bank_income).", lang)
        }
    }
    static func badBool(_ field: String, _ lang: String) -> String { L("\(field) 要是 true 或 false。", "\(field) must be true or false.", lang) }
    static func unknownTag(_ tag: String, _ lang: String) -> String { L("不认识的贴纸：\(tag)。", "Unknown tag: \(tag).", lang) }
    static func tagsNotForBank(_ lang: String) -> String {
        L("借还和进账不贴「税 / 保 / AA / 报销」这几张。", "Loans, repayments and income don't take the Tax, Warranty, Split or Claim stickers.", lang)
    }
    static func claimRefundConflict(_ lang: String) -> String {
        L("报销和退款不能一起贴。", "Claim and Refund can't go on the same receipt.", lang)
    }
    static func aaNotForThis(_ lang: String) -> String {
        L("AA 只给店里花出去的小票。", "Splits are only for money spent in a shop.", lang)
    }
    static func aaPeople(_ lang: String) -> String { L("AA 的人数要 2 到 50（含你自己）。", "A split needs 2–50 people, you included.", lang) }
    /// `aa.amount_is` 只认 total / mine（N5）。
    static func aaAmountIs(_ value: String, _ lang: String) -> String {
        L("aa.amount_is 只能是 total 或 mine（收到「\(value)」）。", "aa.amount_is must be total or mine (got \"\(value)\").", lang)
    }
    static func warrantyYears(_ lang: String) -> String { L("保修年数要 1 到 10。", "Warranty years must be 1–10.", lang) }
    static func incomeSourceNeedsIncome(_ lang: String) -> String {
        L("income_source 只配 entry: income。", "income_source only goes with entry: income.", lang)
    }
    static func shopNotFound(_ name: String, _ lang: String) -> String { L("没有叫「\(name)」的店。", "There's no shop called \"\(name)\".", lang) }
    static func shopClosed(_ name: String, _ lang: String) -> String { AssistantPreviewCopy.shopClosed(name, lang) }
    static func sameDraftTwice(_ lang: String) -> String {
        L("这一句已经摆过一张一样的草稿卡了。", "This sentence already has the same draft card.", lang)
    }

    static func noTarget(_ lang: String) -> String { L("要给 id、ref 或 match 其中一个。", "Give one of id, ref or match.", lang) }
    static func tooManyTargets(_ lang: String) -> String { L("id、ref、match 只给一个。", "Give only one of id, ref and match.", lang) }
    static func matchEmpty(_ lang: String) -> String { L("match 至少要有一个条件。", "match needs at least one condition.", lang) }
    static func matchNone(_ lang: String) -> String { L("按这些条件一张都没对上。", "Nothing matches those conditions.", lang) }
    static func matchMany(_ count: Int, _ lang: String) -> String {
        L("按这些条件对上了 \(count) 张，要说清是哪一张。", "\(count) receipts match; say which one.", lang)
    }
    static func nothingChanged(_ lang: String) -> String { L("值没变，没什么可改的。", "Nothing would change.", lang) }
    static func currencyUnsupported(_ lang: String) -> String {
        L("这一版不能改小票的币种。", "This version can't change a receipt's currency.", lang)
    }
    static func shopForBank(_ lang: String) -> String {
        L("钱庄的行没有店，不能换店。", "Bank entries don't have a shop to change.", lang)
    }
    static func tagBothWays(_ tag: String, _ lang: String) -> String {
        L("「\(tag)」不能又贴又揭。", "\(tag) can't be both added and removed.", lang)
    }
    static func claimSettled(_ lang: String) -> String {
        L("报销已经到账，撕不掉「报销」。", "The claim is already paid back, so the Claim sticker stays.", lang)
    }
    static func warrantyBoth(_ lang: String) -> String {
        L("warranty_until 和 warranty_years 只给一个。", "Give only one of warranty_until and warranty_years.", lang)
    }
    static func warrantyBeforePurchase(_ lang: String) -> String {
        L("保到的日子不能早于买的那天。", "The warranty can't end before the purchase date.", lang)
    }
    static func warrantyRemoveConflict(_ lang: String) -> String {
        L("不能一边揭「保」一边改保修日子。", "Can't remove the Warranty sticker and change its date at once.", lang)
    }
    static func taxNoteNeedsTax(_ lang: String) -> String {
        L("先贴「税」才能写报税备注。", "Add the Tax sticker before writing a tax note.", lang)
    }
    static func recordNotFound(_ lang: String) -> String {
        L("没找到这条回执（只留最近 200 条）。", "No such history item (only the last 200 are kept).", lang)
    }
    static func recordAmbiguous(_ count: Int, _ lang: String) -> String {
        L("这个 id 对得上 \(count) 条回执。", "That id matches \(count) history items.", lang)
    }
    static func undoNothing(_ lang: String) -> String { L("没有能撤销的改动。", "There's nothing to undo.", lang) }
    static func receiptNothingToUndo(_ lang: String) -> String {
        L("这张小票没有改动的回执。", "That receipt has no changes in History.", lang)
    }
    static func undoTargetBoth(_ lang: String) -> String {
        L("target 和 receipt 只给一个。", "Give only one of target and receipt.", lang)
    }
    static func undoSelf(_ lang: String) -> String {
        L("「撤销了…」那一条本身撤不了。", "An undo can't itself be undone.", lang)
    }

    // MARK: - 确认小票

    /// 标题下面那行灰字：「你说：「刚才那笔改成 23」」（英文照 i18n-en-4，引号换直的）。
    static func said(_ utterance: String, _ lang: String) -> String? {
        let text = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return L("你说：「\(text)」", "You said: \"\(text)\"", lang)
    }

    enum EditKind { case amount, time, note, shop, stickers, warranty, taxNote }

    /// 标题一行：只改一样「改金额 · 星巴克」（稿图 74）；改了几样「改小票 · 星巴克」。
    static func editTitle(_ kinds: [EditKind], merchant: String, _ lang: String) -> String {
        guard kinds.count == 1, let kind = kinds.first else { return L("改小票 · \(merchant)", "Edit receipt · \(merchant)", lang) }
        switch kind {
        case .amount: return L("改金额 · \(merchant)", "Edit amount · \(merchant)", lang)
        case .time: return L("改时间 · \(merchant)", "Edit time · \(merchant)", lang)
        case .note: return L("改备注 · \(merchant)", "Edit note · \(merchant)", lang)
        case .shop: return L("换店 · \(merchant)", "Move shop · \(merchant)", lang)
        case .stickers: return L("贴纸 · \(merchant)", "Stickers · \(merchant)", lang)
        case .warranty: return L("保修 · \(merchant)", "Warranty · \(merchant)", lang)
        case .taxNote: return L("报税备注 · \(merchant)", "Tax note · \(merchant)", lang)
        }
    }

    static func deleteTitle(_ lang: String) -> String { L("删掉这张小票", "Delete this receipt", lang) }

    // 后果行的标签（稿图 74 / 75；英文 i18n-en-4）
    static func amountLabel(_ lang: String) -> String { L("金额", "Amount", lang) }
    static func timeLabel(_ lang: String) -> String { L("时间", "Time", lang) }
    static func noteLabel(_ lang: String) -> String { L("备注", "Note", lang) }
    static func shopLabel(_ lang: String) -> String { L("店", "Shop", lang) }
    static func ledgerLabel(_ lang: String) -> String { L("账本", "Ledger", lang) }
    static func stampsLabel(_ lang: String) -> String { L("章", "Stamps", lang) }
    static func powerLabel(_ lang: String) -> String { L("电力", "Power", lang) }
    static func limitLabel(_ lang: String) -> String { L("这家店额度", "Shop limit", lang) }
    static func ruleLabel(_ lang: String) -> String { L("规则", "Rule", lang) }
    static func stickersLabel(_ lang: String) -> String { L("贴纸", "Stickers", lang) }
    static func warrantyLabel(_ lang: String) -> String { L("保修", "Warranty", lang) }
    static func taxNoteLabel(_ lang: String) -> String { L("报税备注", "Tax note", lang) }
    /// 「咖啡铺本月」/ "Coffee this month"。
    static func shopMonthLabel(_ canonical: String, _ lang: String) -> String {
        L("\(ReceiptCopy.shopLabel(canonical: canonical, lang: lang))本月",
          "\(ShopNaming.displayName(canonical: canonical, lang: lang)) this month", lang)
    }
    static func unchanged(_ lang: String) -> String { L("不动", "unchanged", lang) }
    /// 「剩 £46.20 → £55.20」/ "left # → #"。
    static func leftChange(_ from: String, _ to: String, _ lang: String) -> String { L("剩 \(from) → \(to)", "left \(from) → \(to)", lang) }
    /// 「£64.80 → £60.20 · 9 次」/ "# → # · # visits"。
    static func totalVisits(_ from: String, _ to: String, visits: Int, _ lang: String) -> String {
        L("\(from) → \(to) · \(visits) 次", "\(from) → \(to) · \(visits == 1 ? "1 visit" : "\(visits) visits")", lang)
    }
    /// 「11.24 那格 £72.50 → £67.90」/ "the # cell # → #"。
    static func cellChange(_ day: String, _ from: String, _ to: String, _ lang: String) -> String {
        L("\(day) 那格 \(from) → \(to)", "the \(day) cell \(from) → \(to)", lang)
    }
    /// 改日子：「从 11.24 那格挪到 11.23」。
    static func cellMove(_ from: String, _ to: String, _ lang: String) -> String {
        L("从 \(from) 那格挪到 \(to)", "moves from the \(from) cell to \(to)", lang)
    }
    /// 「收回 2 个（这张写了一句）」/ "# taken back (this one had a note)"。
    static func stampsBack(_ count: Int, hadNote: Bool, _ lang: String) -> String {
        guard count > 0 else { return L("这张没有章，不收", "no stamps on this one", lang) }
        return hadNote ? L("收回 \(count) 个（这张写了一句）", "\(count) taken back (this one had a note)", lang)
                       : L("收回 \(count) 个", "\(count) taken back", lang)
    }
    /// 「退回 £4.60 · 剩 £299.60」。
    static func powerBack(_ back: String, left: String, _ lang: String) -> String {
        L("退回 \(back) · 剩 \(left)", "\(back) returned · \(left) left", lang)
    }
    static func emptyNote(_ lang: String) -> String { L("（空）", "(empty)", lang) }
    static func quoted(_ text: String, _ lang: String) -> String { L("「\(text)」", "\"\(text)\"", lang) }
    static func ruleRemember(merchant: String, shop: String, _ lang: String) -> String {
        L("记一条：以后「\(merchant)」都记到\(shop)", "saves a rule: \"\(merchant)\" → \(shop)", lang)
    }
    static func ruleNotRemembered(_ lang: String) -> String { L("不记，只改这一张", "not saved; this receipt only", lang) }
    static func stickerAdd(_ names: [String], _ lang: String) -> String {
        L(zh: "贴" + names.map { "「\($0)」" }.joined(), en: "add " + names.joined(separator: ", "), lang)
    }
    static func stickerRemove(_ names: [String], _ lang: String) -> String {
        L(zh: "揭" + names.map { "「\($0)」" }.joined(), en: "remove " + names.joined(separator: ", "), lang)
    }
    static func warrantyUntil(_ day: String, _ lang: String) -> String {
        L("保到 \(day) · 到期前一个月提一句", "covered until \(day) · a note a month before it ends", lang)
    }
    static func stampsStay(_ lang: String) -> String { L("贴纸是记号，不改金额不改章", "just a mark; amount and stamps stay", lang) }

    // 别人付的那种改金额（第三轮 S5 · RULINGS F9-64）：欠条跟着改成同一个数，卡上照实多印一两行（句式照 121 的单子）。
    static func owedDebtLabel(_ lang: String) -> String { L("欠条", "IOU", lang) }
    /// 「我欠小李 £24.00 → £23.00」。
    static func owedDebtChange(payer: String, from: String, to: String, _ lang: String) -> String {
        L("我欠\(payer) \(from) → \(to)", "I owe \(payer) \(from) → \(to)", lang)
    }
    static func owedRepaidLabel(_ lang: String) -> String { L("欠条还过", "Repaid", lang) }
    /// 「已经还过 £10.00 · 还剩 £14.00 → £13.00」。
    static func owedRepaidRemaining(repaid: String, before: String, after: String, _ lang: String) -> String {
        L("已经还过 \(repaid) · 还剩 \(before) → \(after)", "\(repaid) already repaid · \(before) left → \(after) left", lang)
    }
    /// 「已经还过 £10.00 · 改完就还清了」。
    static func owedRepaidSettles(repaid: String, _ lang: String) -> String {
        L("已经还过 \(repaid) · 改完就还清了", "\(repaid) already repaid · this settles the IOU", lang)
    }
    /// 还清了又改大（新稿 139「多的算还欠着」）：「已经还清 £24.00 · 多的 £6.00 算还欠着」。
    static func owedRepaidReopens(repaid: String, extra: String, _ lang: String) -> String {
        L("已经还清 \(repaid) · 多的 \(extra) 算还欠着", "\(repaid) already repaid · the extra \(extra) is owed again", lang)
    }
    /// 改不了的那几种（给模型的一句，同小票页上的说法）：比已还的小 / 已经结清 / 写了一共、比一共大（117 的「分不开」）。
    @MainActor
    static func owedRefusal(_ error: Error, amount: Double, currency: String, _ lang: String) -> String {
        if (error as? IOUEngine.Refusal) == .invalidShare {
            return OwedAmountSlip.tooBig(amount, currency: currency, lang: lang) + L("。", ".", lang)
        }
        return OwedReceiptCopy.failure(error, lang: lang) + L("。", ".", lang)
    }

    // 橙线提示（规格 §6.4 末段：会连带的、和直觉不符的，印在卡上）
    /// 我付的 AA（欠条是别人欠我的那几张）改金额：欠条不重算。别人付的那种不印这句（欠条跟着改，S5）。
    static func aaAmountWarn(_ lang: String) -> String {
        L("这张是 AA：改金额不会重算欠条，欠条要去钱庄改。",
          "This is a split: changing the amount doesn't recalculate the IOUs. Change those in the Bank.", lang)
    }
    static func claimWarn(_ lang: String) -> String {
        L("贴「报销」= 这张挪进钱庄等打款，不再算电力。", "Claim moves this receipt to the Bank until it's paid back; it stops counting toward power.", lang)
    }

    // MARK: 撤销的确认小票（稿图 91）

    static func undoTitle(_ recordTitle: String, _ lang: String) -> String { L("撤销 · \(recordTitle)", "Undo · \(recordTitle)", lang) }
    // 标题下面那行灰字（「14:05 那条回执 · 掌柜做的」）由 `AssistantUndoFieldCopy.said` 拼（稿图 171 / 52 屏的叫法）。
    static func goesBackLabel(_ lang: String) -> String { L("会回到", "Goes back to", lang) }
    static func thisUndoLabel(_ lang: String) -> String { L("这次撤销", "This undo", lang) }
    /// 英文照 11-13 同步的稿图（`i18n-en-4.js`，91 / 171 的英文图）：原来的 "is logged too · can't be undone itself" 在卡里折成两行。
    static func thisUndoValue(_ lang: String) -> String {
        L("也记一条回执 · 它自己不能再撤", "logged too · can't be undone", lang)
    }
    static func goesBackDeleted(_ what: String, _ lang: String) -> String { L("\(what) 这张删掉", "\(what) is removed", lang) }
    static func goesBackRestored(_ what: String, _ lang: String) -> String { L("\(what) 放回来", "\(what) comes back", lang) }
    static func goesBackAsItWas(_ lang: String) -> String { L("原样退回去", "back as it was", lang) }

    // MARK: dry_run 的后果行（`effects`，≤ 4 行）

    static func bankNotSpend(_ lang: String) -> String { L("不算花掉 · 不进电力", "not spending · not counted in power", lang) }
    static func noShopYet(_ lang: String) -> String {
        L("店还没定：卡上会给几家候选店", "no shop yet: the card offers a few to pick from", lang)
    }
    /// 别人付的 AA（N5）：「我的那份 £24.00 进店 · 欠小李 £24.00，1 张欠条挂在钱庄「我欠别人」」。
    static func aaOwedEffect(mine: String, payer: String, _ lang: String) -> String {
        L("我的那份 \(mine) 进店 · 欠\(payer) \(mine)，1 张欠条挂在钱庄「我欠别人」",
          "my share \(mine) in the shop · I owe \(payer) \(mine): 1 IOU in the Bank under \"I owe\"", lang)
    }

    static func aaEffect(mine: String, debts: Int, _ lang: String) -> String {
        L("我的那份 \(mine) 进店 · \(debts) 张欠条进钱庄", "my share \(mine) in the shop · \(debts) IOU\(debts == 1 ? "" : "s") in the Bank", lang)
    }
    /// 工资进账顺带的发工资后自动存（W3 · 清单 D5）：「发工资后自动存 · 日本机票 £300」；几个目标用顿号 / 逗号隔开。
    static func autoSaveEffect(_ saves: [(goal: String, money: String)], _ lang: String) -> String {
        let zh = saves.map { "\($0.goal) \($0.money)" }.joined(separator: "、")
        let en = saves.map { "\($0.goal) \($0.money)" }.joined(separator: ", ")
        return L("发工资后自动存 · \(zh)", "auto-saved after payday · \(en)", lang)
    }
}
