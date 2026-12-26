//
//  AssistantWriteToolsChatCopy.swift
//  finance · v7 AI 接口批 · 单元 C2 的字：五个写入预览给模型的一句、确认小票上的字、回执的标题
//
//  稿图对照（design/v7-street/mockups/screens.html；英文 i18n-en-4.js）：
//  · 77 批量：标题「批量换店 · 12 张 Tesco → 日用」、命中 / 会变成 / 日用铺本月 / 规则 四行、橙线「只印 3 行样例，其余 9 张同样处理。一次撤销能全部搬回去。」、
//    钮「好 · 搬 12 张」；英文 "Move # Tesco receipts → Grocery" / Matches / Becomes / "Grocery this month" / Rule / "OK · move #"。
//  · 91 收摊：标题「收摊 · 11.24 周二」、小票 / 去了 / 之后 三行、钮「☾ 好 · 收摊」；英文 "Close up · # Tue" / Receipts / "Went to" / Then。
//  · 92 设置类：「咖啡铺额度 · £120 → £150」、每月额度 / 本月还剩 / 招牌 三行；开关那张页眉「撤销不了」、以后 / 收摊 两行、
//    橙线「开关不进回执，撤销不了。想开回来，再说一句「打开收摊提醒」。」、钮「好 · 关掉」。
//  稿图没画的那几档（贴纸、结清、删除、电力、规则、别的开关）照同一个句式拼，写进 C2-NOTES ③。
//  英文一律直引号（ST.straightQuotes）。
//

import Foundation

@MainActor
enum AssistantWriteToolsChatCopy {

    // MARK: - 共用

    static func notObject(_ lang: String) -> String { AssistantWriteToolsReceiptCopy.notObject(lang) }
    static func badEnum(_ field: String, _ lang: String) -> String {
        L("\(field) 的取值不对。", "\(field) isn't one of the allowed values.", lang)
    }
    static func missing(_ field: String, _ lang: String) -> String { L("缺 \(field)。", "\(field) is required.", lang) }
    static func byKeeper(_ lang: String) -> String { L("掌柜做的", "by the Keeper", lang) }
    static func samplesWarn(_ rest: Int, undo: String, _ lang: String) -> String {
        L("只印 3 行样例，其余 \(rest) 张同样处理。\(undo)", "Only 3 samples shown; the other \(rest) get the same. \(undo)", lang)
    }
    /// 张数：中文「12 张」；英文 "12 receipts" / "1 receipt"。
    static func receipts(_ n: Int, _ lang: String) -> String { L("\(n) 张", n == 1 ? "1 receipt" : "\(n) receipts", lang) }

    // MARK: - propose_bulk_edit

    static func bulkNoFilter(_ lang: String) -> String {
        L("没有筛选条件。要动整本账得用户说了「所有 / 全部」，再给 all: true。",
          "No filter given. To touch the whole ledger the user must have said \"all\"; then pass all: true.", lang)
    }
    /// 给了条件、但一张都筛不掉（`period: all`、`amount_min: 0` 这类；W3 · 清单 D6）。
    static func bulkFilterNarrowsNothing(_ lang: String) -> String {
        L("period: all、amount_min: 0 这类条件一张都筛不掉，等于没给筛选。要动整本账得用户说了「所有 / 全部」，再给 all: true。",
          "period all or amount_min 0 filters nothing out, so it's no filter. To touch the whole ledger the user must have said \"all\"; then pass all: true.", lang)
    }
    static func bulkNoneMatched(_ lang: String) -> String { L("按这些条件一张都没对上。", "Nothing matched that filter.", lang) }
    static func bulkNothingToChange(_ hits: Int, _ lang: String) -> String {
        L("对上 \(hits) 张，但都不用动（已经是这样，或这种小票不能这么改）。",
          "\(hits) matched, but none of them would change (already that way, or that kind can't be changed like this).", lang)
    }
    static func bulkNeedsShop(_ lang: String) -> String { L("move_shop 要给 to_shop（搬到哪家店）。", "move_shop needs to_shop.", lang) }
    static func bulkNeedsTag(_ lang: String) -> String {
        L("add_tag / remove_tag 要给 tag（tax、aa、claim 或 online）。", "add_tag / remove_tag need tag (tax, aa, claim or online).", lang)
    }
    static func bulkBankShop(_ lang: String) -> String { L("钱庄不是一家店，不能往里搬小票。", "The Bank isn't a shop; receipts can't be moved there.", lang) }
    static func bulkLarge(_ n: Int, _ lang: String) -> String {
        L("一次 \(n) 张，比平常多，先看清样例再按", "\(n) at once, more than usual; check the samples first", lang)
    }
    static func bulkSettleWarn(_ lang: String) -> String {
        L("只盖结清，不记还款：这几张欠条不再挂着，账上没有一笔钱进出。",
          "Marks them settled without logging repayments: they leave the open IOUs, and no money moves.", lang)
    }

    static func bulkTitle(_ action: AssistantBulkAction, count n: Int, merchant: String?, shop: String?, tag: Sticker?, _ lang: String) -> String {
        let zhWhat = merchant.map { "\(n) 张 \($0)" } ?? "\(n) 张小票"
        let enWhat = (merchant.map { "\($0) " } ?? "") + (n == 1 ? "receipt" : "receipts")
        let tagZh = tag.map { "「\($0.label(lang: "zh-Hans"))」" } ?? ""
        let tagEn = tag?.label(lang: "en") ?? ""
        switch action {
        case .moveShop:
            return L("批量换店 · \(zhWhat) → \(shop ?? "")", "Move \(n) \(enWhat) → \(shop ?? "")", lang)
        case .addTag:
            return L("批量贴\(tagZh) · \(zhWhat)", "Add \(tagEn) · \(n) \(enWhat)", lang)
        case .removeTag:
            return L("批量撕\(tagZh) · \(zhWhat)", "Remove \(tagEn) · \(n) \(enWhat)", lang)
        case .settle:
            return L("批量结清 · \(n) 张欠条", n == 1 ? "Settle 1 IOU" : "Settle \(n) IOUs", lang)
        case .delete:
            return L("批量删除 · \(zhWhat)", "Delete \(n) \(enWhat)", lang)
        }
    }

    static func bulkOK(_ action: AssistantBulkAction, _ n: Int, _ lang: String) -> String {
        switch action {
        case .moveShop: return KeeperChatCopy.okMove(n, lang)
        case .addTag: return L("好 · 贴 \(n) 张", "OK · tag \(n)", lang)
        case .removeTag: return L("好 · 撕 \(n) 张", "OK · untag \(n)", lang)
        case .settle: return L("好 · 结清 \(n) 张", "OK · settle \(n)", lang)
        case .delete: return L("好 · 删掉 \(n) 张", "OK · delete \(n)", lang)
        }
    }

    static func matchedLabel(_ lang: String) -> String { L("命中", "Matches", lang) }
    static func becomesLabel(_ lang: String) -> String { L("会变成", "Becomes", lang) }
    static func ruleLabel(_ lang: String) -> String { L("规则", "Rule", lang) }
    static func skippedLabel(_ lang: String) -> String { L("不用动", "Unchanged", lang) }
    static func noteLabel(_ lang: String) -> String { L("注意", "Note", lang) }
    static func stampsLabel(_ lang: String) -> String { L("章", "Stamps", lang) }

    /// 「12 张 · 11.01 → 11.24 · £184.60」（同一天只印一个日子；几种币种各印各的，不相加）。
    static func matched(_ n: Int, from: String, to: String, money: String, _ lang: String) -> String {
        let span = from == to ? from : "\(from) → \(to)"
        return L("\(n) 张 · \(span) · \(money)", "\(n == 1 ? "1 receipt" : "\(n) receipts") · \(span) · \(money)", lang)
    }

    /// 「买买 7 张、吃饭 5 张 → 日用」/ "Shopping ×7, Food ×5 → Grocery"。
    static func becomesMove(_ groups: [(name: String, count: Int)], to shop: String, _ lang: String) -> String {
        let zh = groups.map { "\($0.name) \($0.count) 张" }.joined(separator: "、")
        let en = groups.map { "\($0.name) ×\($0.count)" }.joined(separator: ", ")
        return L("\(zh) → \(shop)", "\(en) → \(shop)", lang)
    }
    static func ruleNotSaved(merchant: String, shop: String, _ lang: String) -> String {
        L("不记，要记说「以后 \(merchant) 都记\(shop)」", "none; say \"always file \(merchant) under \(shop)\" to add one", lang)
    }
    static func skipped(_ n: Int, _ lang: String) -> String {
        L("另有 \(n) 张已经是这样，或这种小票不能这么改", "\(n) more already that way, or can't be changed like this", lang)
    }
    /// 「会变成」那一行：贴纸落到哪一处、连带什么（报销照单张卡的 `claimWarn` 与 48 屏「不报了」那张单子；线上照
    /// `TransactionManager.applySticker`：贴上时地点一起清，撕掉不回来）。报销、线上是用户裁定 RULINGS H3-90 开放的。
    static func becomesTag(_ tag: Sticker, add: Bool, _ lang: String) -> (k: String, v: String) {
        switch (tag, add) {
        case (.tax, true): return (L("鞋盒", "Shoebox", lang), L("进鞋盒 · 按英国税年分盒", "into the Shoebox · boxed by UK tax year", lang))
        case (.tax, false): return (L("鞋盒", "Shoebox", lang), L("从鞋盒拿出来 · 报税备注一起清", "out of the Shoebox · tax notes cleared too", lang))
        case (.claim, true): return (L("钱庄", "Bank", lang), L("挪进钱庄等打款 · 不再算电力", "to the Bank until paid back · stops counting toward power", lang))
        case (.claim, false): return (L("钱庄", "Bank", lang), L("从钱庄摘下 · 回原来的店，电力跟着算进去", "off the Bank · back to their shops, counted in power again", lang))
        case (.online, true): return (L("地图", "Map", lang), L("不上地图 · 存着的地点一起清掉", "off the map · saved places cleared too", lang))
        case (.online, false): return (L("地图", "Map", lang), L("只撕记号 · 地点回不来", "just the mark · places don't come back", lang))
        case (_, true): return (L("AA", "Split", lang), L("只贴记号 · 不分账、不生成欠条", "just a mark · no split, no IOUs", lang))
        case (_, false): return (L("AA", "Split", lang), L("只撕记号 · 欠条不动", "just the mark · IOUs stay", lang))
        }
    }
    static func stampsBack(_ n: Int, _ lang: String) -> String { L("收回 \(n) 个", n == 1 ? "1 taken back" : "\(n) taken back", lang) }
    static func undoAllMove(_ lang: String) -> String { L("一次撤销能全部搬回去。", "One undo moves them all back.", lang) }
    static func undoAll(_ lang: String) -> String { L("一次撤销能全部回来。", "One undo brings them all back.", lang) }

    /// 回执（52 屏）的标题：中英都存（回执按当时的语言显示）。
    static func bulkRecordTitle(_ action: AssistantBulkAction, count n: Int, shopZh: String?, shopEn: String?, tag: Sticker?) -> (zh: String, en: String) {
        let tagZh = tag.map { "「\($0.label(lang: "zh-Hans"))」" } ?? ""
        let tagEn = tag?.label(lang: "en") ?? ""
        let nEn = n == 1 ? "1 receipt" : "\(n) receipts"
        switch action {
        case .moveShop: return ("批量换店 · \(n) 张 → \(shopZh ?? "")", "Moved \(nEn) → \(shopEn ?? "")")
        case .addTag: return ("批量贴\(tagZh) · \(n) 张", "\(tagEn) sticker · \(nEn)")
        case .removeTag: return ("批量撕\(tagZh) · \(n) 张", "Removed \(tagEn) · \(nEn)")
        case .settle: return ("批量结清 · \(n) 张欠条", n == 1 ? "Settled 1 IOU" : "Settled \(n) IOUs")
        case .delete: return ("批量删了 \(n) 张", "Deleted \(nEn)")
        }
    }
    static func bulkStubSub(time: String, _ lang: String) -> String {
        L("\(time) · 掌柜做的 · 一次撤销全部回来", "\(time) · by the Keeper · one undo reverts all", lang)
    }

    // MARK: - propose_budget

    static func budgetAmountMissing(_ lang: String) -> String {
        L("amount 要给：大于 0 的数，撤掉给 null。", "amount is required: a number above 0, or null to remove.", lang)
    }
    static func budgetAmountInvalid(_ lang: String) -> String { L("amount 要大于 0（撤掉给 null）。", "amount must be above 0 (null removes it).", lang) }
    static func budgetSame(_ money: String, _ lang: String) -> String { L("已经是 \(money) 了。", "It's already \(money).", lang) }
    static func noPowerToRemove(_ lang: String) -> String { L("现在没有电力可撤。", "There's no monthly power to remove.", lang) }
    static func noLimitToRemove(_ shop: String, _ lang: String) -> String { L("\(shop)没定额度，没有可撤的。", "\(shop) has no limit to remove.", lang) }
    static func budgetNeedsShop(_ lang: String) -> String { L("shop_limit 要给 shop。", "shop_limit needs shop.", lang) }

    static func powerTitle(old: String?, new: String?, _ lang: String) -> String {
        switch (old, new) {
        case let (o?, n?): return L("本月电力 · \(o) → \(n)", "Monthly power · \(o) → \(n)", lang)
        case let (nil, n?): return L("设本月电力 · \(n)", "Set monthly power · \(n)", lang)
        case let (o?, nil): return L("撤掉本月电力 · \(o)", "Turn off monthly power · \(o)", lang)
        default: return L("本月电力", "Monthly power", lang)
        }
    }
    static func powerLabel(_ lang: String) -> String { L("本月电力", "Monthly power", lang) }
    static func leftLabel(_ lang: String) -> String { L("本月还剩", "Left this month", lang) }
    static func perDayLabel(_ lang: String) -> String { L("每天还能花", "Per day", lang) }
    static func perDay(_ value: String, days: Int, _ lang: String) -> String {
        L("\(value) · 还有 \(days) 天", "\(value) · \(days) days to go", lang)
    }
    static func nextPeriodLabel(_ lang: String) -> String { L("下一期", "Next period", lang) }
    static func refillsSame(_ lang: String) -> String { L("照这个数重新满", "refills to the same amount", lang) }
    static func nowLabel(_ lang: String) -> String { L("现在", "Now", lang) }
    static func nowLeft(_ amount: String, left: String, _ lang: String) -> String { L("\(amount) · 剩 \(left)", "\(amount) · \(left) left", lang) }
    static func streetLabel(_ lang: String) -> String { L("街上", "Street", lang) }
    static func powerOffStreet(_ lang: String) -> String {
        L("电力条收起，招牌回到金额 + 次数", "the power bar goes; signs go back to amount and visits", lang)
    }
    static func powerOffWarn(_ lang: String) -> String {
        L("撤掉之后下一期不会自动续，要的话再设一次。", "Once it's off it won't refill next period; set it again if you want it.", lang)
    }

    static func limitTitle(shop: String, old: String?, new: String?, _ lang: String) -> String {
        switch (old, new) {
        case let (o?, n?): return L("\(shop)额度 · \(o) → \(n)", "\(shop) limit · \(o) → \(n)", lang)
        case let (nil, n?): return L("\(shop)额度 · 定成 \(n)", "\(shop) limit · \(n)", lang)
        case let (o?, nil): return L("\(shop)额度 · 撤掉 \(o)", "\(shop) limit · remove \(o)", lang)
        default: return L("\(shop)额度", "\(shop) limit", lang)
        }
    }
    static func monthlyLimitLabel(_ lang: String) -> String { L("每月额度", "Monthly limit", lang) }
    static func signLabel(_ lang: String) -> String { L("招牌", "Sign", lang) }
    static func signStill(_ lang: String) -> String { L("还是多一行「剩多少」", "still shows the \"left\" line", lang) }
    static func signNew(_ lang: String) -> String { L("多一行「剩多少」", "gets a \"left\" line", lang) }
    static func signGone(_ lang: String) -> String { L("少一行「剩多少」，不定也一样记", "loses the \"left\" line; logging works the same", lang) }

    // MARK: - propose_rule

    static func ruleMerchantEmpty(_ lang: String) -> String { L("merchant 去掉空白和符号之后是空的。", "merchant is empty once normalized.", lang) }
    static func ruleNeedsShop(_ lang: String) -> String { L("set 要给 shop。", "set needs shop.", lang) }
    static func ruleUnchanged(_ lang: String) -> String { L("已经有这条规则了，没有要改的。", "That rule already exists; nothing to change.", lang) }
    static func ruleNotFound(_ merchant: String, _ lang: String) -> String {
        L("没有「\(merchant)」的规则。", "There's no rule for \"\(merchant)\".", lang)
    }
    static func ruleTitle(merchant: String, shopZhPu: String, shopEn: String, _ lang: String) -> String {
        L("以后「\(merchant)」都记到\(shopZhPu)", "\"\(merchant)\" → \(shopEn), always", lang)
    }
    static func ruleDeleteTitle(merchant: String, shopZhPu: String, shopEn: String, _ lang: String) -> String {
        L("删规则 · 「\(merchant)」→ \(shopZhPu)", "Delete rule · \"\(merchant)\" → \(shopEn)", lang)
    }
    static func ruleBecomes(_ lang: String) -> String {
        L("成一条规则 · 设置 → 掌柜的规则里能改", "becomes a rule · edit under Settings → Keeper's rules", lang)
    }
    static func ruleNow(_ shop: String, _ lang: String) -> String { L("现在记到\(shop)", "now goes to \(shop)", lang) }
    static func pastLabel(_ lang: String) -> String { L("以前的", "Past receipts", lang) }
    static func pastMove(_ n: Int, _ lang: String) -> String {
        L("搬 \(n) 张 · 全部时间、全部币种", "move \(n) · all time, every currency", lang)
    }
    static func pastStay(_ n: Int, _ lang: String) -> String {
        n == 0 ? L("没有要搬的", "nothing to move", lang)
               : L("不搬 · \(n) 张留在原店", "stay put · \(n) stay where they are", lang)
    }
    static func fromNowLabel(_ lang: String) -> String { L("以后", "From now on", lang) }
    static func ruleGuessAgain(_ merchant: String, _ lang: String) -> String {
        L("\(merchant) 掌柜重新猜", "the Keeper guesses \(merchant) again", lang)
    }
    static func pastUntouched(_ lang: String) -> String { L("一张不动", "none move", lang) }

    // MARK: - propose_setting

    static func settingUnsupported(_ lang: String) -> String { L("v7 没有这个设置。", "v7 doesn't have that setting.", lang) }
    static func consentUnsupported(_ lang: String) -> String {
        L("掌柜联网只能你自己在同意卡或设置页上开关，掌柜改不了。",
          "Keeper online can only be switched by you, on the consent card or in Settings.", lang)
    }
    static func settingBadValue(_ key: String, _ lang: String) -> String {
        switch key {
        case "billing_day": return L("billing_day 要是 1–31 的整数。", "billing_day must be a whole number from 1 to 31.", lang)
        case "home_currency": return L("home_currency 要是认识的三字母币种码。", "home_currency must be a known 3-letter code.", lang)
        default: return L("\(key) 要是 true 或 false。", "\(key) must be true or false.", lang)
        }
    }
    static func settingSame(_ lang: String) -> String { L("已经是这样了。", "It's already set that way.", lang) }
    static func settingNotChanged(_ lang: String) -> String { L("设置没改，弹层上没按保存。", "The setting didn't change; nothing was saved on the sheet.", lang) }
    static func billingDayGo(_ day: Int, _ lang: String) -> String {
        day >= StreetSettings.monthEndBillingDay
            ? L("结账日 · 预选月底", "Month starts on · month end picked", lang)
            : L("结账日 · 预选 \(day) 号", "Month starts on · the \(SettingsCopy.ordinal(day)) picked", lang)
    }
    static func homeCurrencyGo(_ code: String, _ lang: String) -> String {
        L("主币种 · 预选 \(code)", "Main currency · \(code) picked", lang)
    }
    static func billingDayRecordTitle(old: Int, new: Int, _ lang: String) -> String {
        L("结账日 \(dayText(old, "zh-Hans")) → \(dayText(new, "zh-Hans"))", "Month starts on \(dayText(old, "en")) → \(dayText(new, "en"))", lang)
    }
    static func dayText(_ day: Int, _ lang: String) -> String {
        if day >= StreetSettings.monthEndBillingDay { return L("月底", "month end", lang) }
        return L("\(day) 号", SettingsCopy.ordinal(day), lang)
    }
    static func homeCurrencyTitle(old: String, new: String, _ lang: String) -> String {
        L("主币种 \(old) → \(new)", "Main currency \(old) → \(new)", lang)
    }
    static func noHistory(_ lang: String) -> String { L("不进回执 · 撤销不了", "not in History · can't be undone", lang) }
    static func homeCurrencyEffects(code: String, powerCurrency: String?, _ lang: String) -> [String] {
        var out = [L("新记的小票默认用 \(code)", "new receipts default to \(code)", lang),
                   L("旧小票、往期月结单一张不动", "old receipts and statements stay as they are", lang),
                   L("不进回执，撤销不了", "not in History; can't be undone", lang)]
        if let powerCurrency, powerCurrency != code {
            out.append(L("本月电力还按 \(powerCurrency) 算 · 要换得重新设一次", "this month's power stays in \(powerCurrency) · set it again to switch", lang))
        }
        return out
    }

    /// 开关那张确认小票（稿图 92 第二张）：标题、几行后果、橙线、钮。
    struct ToggleCard {
        var title: String
        var lines: [(String, String)]
        var warn: String
        var ok: String
    }

    static func toggleCard(_ key: AssistantSettingKey, on: Bool, _ lang: String) -> ToggleCard {
        let later = fromNowLabel(lang)
        let ok = on ? L("好 · 打开", "OK · turn on", lang) : KeeperChatCopy.okTurnOff(lang)
        let title: String
        var lines: [(String, String)]
        switch key {
        case .closeReminder:
            title = on ? L("打开 22:00 收摊提醒", "Turn on the 22:00 closing reminder", lang)
                       : L("关掉 22:00 收摊提醒", "Turn off the 22:00 closing reminder", lang)
            lines = on ? [(later, L("每天 22:00 提醒一条 · 当天收过就不发", "a note at 22:00 · skipped if you've closed", lang)),
                          (L("通知", "Notifications", lang), L("系统会问一次，要你自己点「允许」", "the system asks once; you tap \"Allow\" yourself", lang))]
                       : [(later, L("晚上不再提醒", "no more evening reminder", lang)),
                          (L("收摊", "Close up", lang), L("照样能收 · 忘了第二天补也算", "you can still close · next-day closes count", lang))]
        case .sound:
            title = on ? L("打开音效 · 打小票的声音", "Turn on sound · receipt printer", lang)
                       : L("关掉音效 · 打小票的声音", "Turn off sound · receipt printer", lang)
            lines = [(later, on ? L("打小票有声音", "printing makes a sound", lang) : L("打小票不出声", "printing is silent", lang))]
        case .locationOnReceipts:
            title = on ? L("小票带位置", "Receipts keep a location", lang) : L("小票不再带位置", "Receipts stop keeping a location", lang)
            lines = [(later, on ? L("快捷指令传来的位置会存上", "locations sent by Shortcuts are kept", lang)
                                : L("快捷指令传来的位置不再存", "locations sent by Shortcuts aren't kept", lang)),
                     (pastLabel(lang), L("已经存的位置不动", "saved locations stay", lang))]
        case .lateEntryStamps:
            title = on ? L("补记也盖章", "Late entries get stamps", lang) : L("补记不再盖章", "Late entries stop getting stamps", lang)
            lines = [(later, on ? L("补记的小票照样盖章", "late receipts get stamps too", lang)
                                : L("补记的小票不盖章", "late receipts get no stamps", lang)),
                     (pastLabel(lang), L("盖过的章不动", "stamps already given stay", lang))]
        case .boardWeekly:
            title = on ? L("打开周一换告示", "Turn on the Monday board", lang) : L("关掉周一换告示", "Turn off the Monday board", lang)
            lines = [(later, on ? L("每周一换一张新告示", "a new board every Monday", lang)
                                : L("告示不再每周一换", "the board stops changing on Mondays", lang))]
        case .billingDay, .homeCurrency:
            title = ""
            lines = []
        }
        let back = toggleSentence(key, on: !on, lang)
        let warn = on ? L("开关不进回执，撤销不了。想关掉，再说一句「\(back)」。",
                          "Switches don't go into History, so this can't be undone. To turn it off, say \"\(back)\".", lang)
                      : L("开关不进回执，撤销不了。想开回来，再说一句「\(back)」。",
                          "Switches don't go into History, so this can't be undone. To turn it back on, say \"\(back)\".", lang)
        return ToggleCard(title: title, lines: lines, warn: warn, ok: ok)
    }

    /// 反过来那一句（橙线里教你怎么改回来）。
    static func toggleSentence(_ key: AssistantSettingKey, on: Bool, _ lang: String) -> String {
        switch key {
        case .closeReminder: return on ? L("打开收摊提醒", "turn on the closing reminder", lang) : L("关掉收摊提醒", "turn off the closing reminder", lang)
        case .sound: return on ? L("打开音效", "turn on sound", lang) : L("关掉音效", "turn off sound", lang)
        case .locationOnReceipts: return on ? L("小票带位置", "keep locations on receipts", lang) : L("小票不带位置", "stop keeping locations", lang)
        case .lateEntryStamps: return on ? L("补记也盖章", "stamp late entries", lang) : L("补记不盖章", "don't stamp late entries", lang)
        case .boardWeekly: return on ? L("打开周一换告示", "turn on the Monday board", lang) : L("关掉周一换告示", "turn off the Monday board", lang)
        case .billingDay, .homeCurrency: return ""
        }
    }

    // MARK: - propose_day_close

    static let weekdaysZH = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
    static let weekdaysEN = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    static func dayCloseBadDate(_ lang: String) -> String {
        L("date 要是 today、yesterday 或 2026-11-10 这样的日子。", "date must be today, yesterday or a day like 2026-11-10.", lang)
    }
    static func dayCloseFuture(_ lang: String) -> String { L("那天还没到，收不了。", "That day hasn't come yet.", lang) }
    /// 开街之前的日子（用户裁定 RULINGS H3-89 之后：那天有没有小票都不收 —— 不在这一期的账本墙上没有，这一期里的点不开，街区也没有纸条）。
    /// `opened` = 开街那天（YYYY-MM-DD）。连同 JSON 外壳要在 `propose_day_close` 的 220 字符里（`AIW3RulingTests` 量着）。
    static func dayCloseBeforeOpening(_ opened: String, _ lang: String) -> String {
        L("开街是 \(opened)，那之前的日子账本墙和街区上都收不了，掌柜也不收。\(dayCloseLook(lang))",
          "The street opened on \(opened); days before it can't be closed by hand or here. \(dayCloseLook(lang))", lang)
    }
    /// 手动页面收不了的日子（RULINGS H3-89）：只收今天、昨天和这一期里过去的日子；`periodFrom` = 这一期的第一天。
    static func dayCloseNotByHand(_ day: String, periodFrom: String, _ lang: String) -> String {
        L("掌柜只收今天、昨天和这一期（\(periodFrom) 起）里过去的日子，同账本墙和街区纸条；\(day) 不在里面。\(dayCloseLook(lang))",
          "Only today, yesterday and earlier days of this period (from \(periodFrom)) can be closed, by hand or here; \(day) can't. \(dayCloseLook(lang))",
          lang)
    }
    /// 指去账本（照 `AssistantWriteToolsReceiptCopy.bankRowUnsupported` 的指路写法：用哪个接口、带用户去哪一页）。
    private static func dayCloseLook(_ lang: String) -> String {
        L("要看那天的账，用 show_day，或用 show_page(ledger) 带用户去账本。", "To look at it, use show_day or show_page(ledger).", lang)
    }
    static func dayCloseAlready(_ day: String, _ lang: String) -> String { L("\(day) 已经收过摊了。", "\(day) is already closed.", lang) }

    /// 「11.24 周二」/「11.24 Tue」。
    static func dayLabel(_ d: Date, _ lang: String) -> String {
        let w = max(0, min(6, StreetClock.calendar.component(.weekday, from: d) - 1))
        return L("\(STDates.md(d)) \(weekdaysZH[w])", "\(STDates.md(d)) \(weekdaysEN[w])", lang)
    }
    static func dayCloseTitle(_ day: String, late: Bool, _ lang: String) -> String {
        late ? L("补收摊 · \(day)", "Close up (late) · \(day)", lang) : L("收摊 · \(day)", "Close up · \(day)", lang)
    }
    static func receiptsLabel(_ lang: String) -> String { L("小票", "Receipts", lang) }
    static func wentLabel(_ lang: String) -> String { L("去了", "Went to", lang) }
    static func thenLabel(_ lang: String) -> String { L("之后", "Then", lang) }
    static func dayCount(_ n: Int, money: String, _ lang: String) -> String {
        L("\(n) 张 · \(money)", "\(n == 1 ? "1 receipt" : "\(n) receipts") · \(money)", lang)
    }
    static func dayThen(late: Bool, _ lang: String) -> String {
        late ? L("打日结单 · +1 封 · 算补收", "day close prints · +1 seal · counts as late", lang)
             : L("打日结单 · +1 封 · 整条街亮", "day close prints · +1 seal · street lights up", lang)
    }
    static func dayChanged(_ lang: String) -> String {
        L("那天的小票在预览之后变了 · 没有自动重试", "that day's receipts changed after the preview · no retry", lang)
    }
}
