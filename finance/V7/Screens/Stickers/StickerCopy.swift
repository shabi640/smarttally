//
//  StickerCopy.swift
//  finance · v7 屏幕组 U10（鞋盒与保修柜）—— 金额 / 日期写法 + 65 / 66 / 67 / 68 上的每一句话
//
//  全是纯函数（显式传 `lang`，单测直接比字）。文案照 screens.html 65-taxbox / 66-tax-export / 67-warranty / 68-warranty-item，
//  英文照 i18n-en-3.js 的「65 / 66 鞋盒」「67 / 68 保修柜」两段（键是中文原文，数字归一成 #）；词典里没有的句子（PDF 两行、
//  自己选日期、新登记一件、删除确认、报税备注弹层）是本组补的，写进 U10-NOTES ③。
//  口径（契约 §6）：没有百分比；不跨币种求和（按币种各写各的，主币种在前）；店面 / 总额用整数，小票行两位小数。
//  金额 / 日期：K2 起 `StickerFormat` 一行转调设计层的 `STMoney` / `STDates`，输出逐字不变（`STFormatParityTests` 钉着）。
//

import Foundation

// MARK: - 金额 / 日期

enum StickerFormat {

    /// 「£449.00」（负数「−£35.00」）。
    static func exact(_ value: Double, _ code: String) -> String { STMoney.exact(value, code) }

    /// 「£1,689」（黑块大数、店的小计、保修柜的价钱）。
    static func whole(_ value: Double, _ code: String) -> String { STMoney.whole(value, code) }

    /// 小票行里的数（不带币种符号、不带正负号）：「24.50」「1,180」（日元没有小数）。
    static func plain(_ value: Double, _ code: String) -> String { STMoney.bare(value, code) }

    /// 「11.23」（小票行左边那一格，两位补零）。
    static func monthDay(_ d: Date) -> String { STDates.md(d) }

    /// 「4.6」（不补零：黑块右上「4.6 → 4.5」、66 副标题「4.6 → 今天」）。
    static func shortMonthDay(_ d: Date) -> String {
        let c = StreetClock.calendar.dateComponents([.month, .day], from: d)
        return "\(c.month ?? 0).\(c.day ?? 0)"
    }

    /// 「2025.01.14」。
    static func dot(_ d: Date) -> String { StickerEngine.dotDate(d) }

    /// 「2025 年 1 月 14 日」/「14 Jan 2025」（68 屏 BOUGHT / UNTIL；词典 "# 年 # 月 # 日" → "# Mon #"）。
    static func long(_ d: Date, lang: String) -> String {
        guard lang.hasPrefix("zh") else { return StickerEngine.dayMonthYearEN(d) }
        let c = StreetClock.calendar.dateComponents([.year, .month, .day], from: d)
        return "\(c.year ?? 0) 年 \(c.month ?? 0) 月 \(c.day ?? 0) 日"
    }

    /// 几个币种的钱各写各的，用「 · 」连（⛔ 不相加）。
    static func wholeList(_ totals: [CurrencyTotal]) -> String {
        totals.map { whole($0.total, $0.currency) }.joined(separator: " · ")
    }
}

// MARK: - 文案

enum StickerCopy {

    static func zh(_ lang: String = AppLanguage.current) -> Bool { lang.hasPrefix("zh") }

    // MARK: 共用

    static func cancel(_ lang: String = AppLanguage.current) -> String { L("取消", "Cancel", lang) }
    static func edit(_ lang: String = AppLanguage.current) -> String { L("改", "edit", lang) }
    static func done(_ lang: String = AppLanguage.current) -> String { L("好", "OK", lang) }
    /// 贴纸、保修、报税备注这几张弹层的泛泛失败那句；降级（账本库没打开）时换成「账本现在打不开，什么都没写。」。
    static func paperJam(_ lang: String = AppLanguage.current) -> String {
        LedgerWriteGate.failureLine(otherwise: L("出票口卡纸了，再来一次", "The printer jammed, try again", lang), lang: lang)
    }

    /// 店名带「铺」：「房子铺」/ "Home shop"（词典「房子铺 · # 买 …」→ "Home shop · bought …"）；
    /// 英文的「买买铺」词典写 "Shopping"（不叫 "Shopping shop"），照词典。
    static func shopLabel(canonical: String, lang: String) -> String {
        let name = ShopNaming.displayName(canonical: canonical, lang: lang)
        if zh(lang) { return (name.hasSuffix("铺") || name.hasSuffix("店") || name == "钱庄") ? name : name + "铺" }
        if name == "Bank" || name == "Shopping" || name.lowercased().hasSuffix(" shop") { return name }
        return name + " shop"
    }

    // MARK: 65 鞋盒

    static func taxboxTitle(_ lang: String = AppLanguage.current) -> String { L("鞋盒 · 报税", "Shoebox · Tax", lang) }

    /// 「2026 / 27」。
    static func yearLabel(_ year: Int) -> String { StickerEngine.taxYearLabel(year) }

    /// 黑块 k：「TAX · 2026 / 27 税年」/ "TAX · 2026 / 27 TAX YEAR"。
    static func taxKey(_ year: Int, lang: String) -> String {
        L("TAX · \(yearLabel(year)) 税年", "TAX · \(yearLabel(year)) TAX YEAR", lang)
    }

    /// 黑块右上的灰标签：税年起止「4.6 → 4.5」。
    static func taxSpan(_ year: Int) -> String {
        let range = StickerEngine.taxYearRange(year)
        let last = StreetClock.calendar.date(byAdding: .day, value: -1, to: range.upperBound) ?? range.upperBound
        return StickerFormat.shortMonthDay(range.lowerBound) + " → " + StickerFormat.shortMonthDay(last)
    }

    /// 黑块大数右边两行：「23 张\n贴了「税」的小票」。
    static func taxSide(count: Int, lang: String) -> String {
        L("\(count) 张\n贴了「税」的小票", (count == 1 ? "1 receipt" : "\(count) receipts") + "\nreceipts stickered Tax", lang)
    }

    /// 按店小计一行：「吃饭 £612 · 出行 £488 · 买买 £420 · 订阅 £322」（币种顺序同黑块合计、每个币种里金额降序）。
    static func shopLine(_ shops: [StickerEngine.ShopSubtotal], lang: String) -> String {
        shops.map { ShopNaming.displayName(canonical: $0.shop, lang: lang) + " " + StickerFormat.whole($0.total, $0.currency) }
            .joined(separator: " · ")
    }

    /// 黑块右下：「还有 4 个月 · 上税年 £3,960」。过去的税年写「已经结束」；上一个税年没有票就不写后半句。
    static func yearStatus(_ s: StickerEngine.ShoeboxSummary, now: Date, lang: String) -> String {
        let end = StickerEngine.taxYearRange(s.taxYear).upperBound
        var parts: [String] = []
        if now >= end {
            parts.append(L("这个税年已经结束", "tax year ended", lang))
        } else if s.monthsLeft == 0 {
            parts.append(L("这个月就到头", "ends this month", lang))
        } else {
            parts.append(L("还有 \(s.monthsLeft) 个月", s.monthsLeft == 1 ? "1 month to go" : "\(s.monthsLeft) months to go", lang))
        }
        if !s.previousTotals.isEmpty {
            parts.append(L("上税年 \(StickerFormat.wholeList(s.previousTotals))", "last year \(StickerFormat.wholeList(s.previousTotals))", lang))
        }
        return parts.joined(separator: " · ")
    }

    /// 一张都没有时的黑块左下。
    static func emptyShopLine(_ lang: String = AppLanguage.current) -> String {
        L("在小票上贴「税」就进来", "Stick Tax on a receipt to add it", lang)
    }

    static func only(_ lang: String = AppLanguage.current) -> String { L("只看", "Only", lang) }
    static func claimedChip(_ lang: String = AppLanguage.current) -> String { L("报销了的", "claimed", lang) }
    static func onlineChip(_ lang: String = AppLanguage.current) -> String { L("线上", "Online", lang) }

    /// 小票头：「SHOEBOX · 2026 / 27」/「23 张 · 新的在上」。
    static func shoeboxHead(_ year: Int) -> String { "SHOEBOX · " + yearLabel(year) }
    static func shoeboxHeadR(count: Int, lang: String) -> String {
        L("\(count) 张 · 新的在上", "\(count) · newest first", lang)
    }

    /// 小票行的小字：店 · 报税备注 · 报销了 / 线上 / 也贴了「保」（65 屏：「出行 · 出差 · 报销了，导出时单列」「买买 · 键盘 · 线上 · 也贴了「保」」）。
    static func rowSub(shop canonical: String, note: String?, claimed: Bool, online: Bool, warranty: Bool, lang: String) -> String {
        var parts = [ShopNaming.displayName(canonical: canonical, lang: lang)]
        if let note, !note.isEmpty { parts.append(note) }
        if claimed { parts.append(L("报销了，导出时单列", "claimed, listed separately on export", lang)) }
        if online { parts.append(L("线上", "online", lang)) }
        if warranty { parts.append(L("也贴了「保」", "also Warranty", lang)) }
        return parts.joined(separator: " · ")
    }

    /// 小票底：只露出一部分时「SUBTOTAL · 还有 18 张」，全露出来「TOTAL · 23 张」。
    static func subtotalLabel(hidden: Int, lang: String) -> String {
        L("SUBTOTAL · 还有 \(hidden) 张", "SUBTOTAL · \(hidden) more", lang)
    }
    static func totalLabel(count: Int, lang: String) -> String {
        L("TOTAL · \(count) 张", "TOTAL · \(count)", lang)
    }

    /// 没有小票时小票里那一行。
    static func emptyBox(_ lang: String = AppLanguage.current) -> (String, String) {
        (L("空的", "Empty", lang), L("在一张小票上贴「税」就进来", "stick Tax on a receipt to add it", lang))
    }

    /// 「只看」筛完一张都没有。
    static func noMatch(_ lang: String = AppLanguage.current) -> (String, String) {
        (L("没有", "None", lang), L("这个税年没有这样的小票", "nothing like that this tax year", lang))
    }

    /// 底下的说明（稿图原句 + 本组补的半句「长按写报税备注」，不说就没人知道能长按）。
    static func taxboxNote(_ lang: String = AppLanguage.current) -> String {
        L("贴了「税」的小票都丢进这个盒子，按英国税年（4 月 6 日起）分。报销过的也在，导出时单列一栏，会计自己判断。点一行回到那张小票，长按写一句报税备注。",
          "Receipts stickered Tax all go in this box, split by UK tax year (from 6 Apr). Claimed ones are in too, in their own column on export for the accountant to judge. Tap a row to open the receipt; long-press to add a tax note.",
          lang)
    }

    static func exportDock(_ lang: String = AppLanguage.current) -> String { L("导出 · 给会计", "Export · for the accountant", lang) }

    /// 长按菜单那一项。
    static func writeTaxNote(_ lang: String = AppLanguage.current) -> String { L("写一句报税备注", "Add a tax note", lang) }
    static func openReceipt(_ lang: String = AppLanguage.current) -> String { L("看这张小票", "Open receipt", lang) }

    // MARK: 报税备注弹层（39 同款）

    static func taxNoteTitle(merchant: String, money: String, lang: String) -> String {
        L("报税备注 · \(merchant) \(money)", "Tax note · \(merchant) \(money)", lang)
    }
    static func taxNoteSub(date: Date, shop canonical: String, year: Int, lang: String) -> String {
        let shop = shopLabel(canonical: canonical, lang: lang)
        return L("\(StickerFormat.monthDay(date)) · \(shop) · \(yearLabel(year)) 税年 · 会计看这一句",
                 "\(StickerFormat.monthDay(date)) · \(shop) · \(yearLabel(year)) tax year · the accountant reads this", lang)
    }
    static func taxNotePlaceholder(_ lang: String = AppLanguage.current) -> String { L("和客户吃饭", "client dinner", lang) }
    static func taxNoteGhost(_ lang: String = AppLanguage.current) -> String { L("报税备注 · 可不写", "tax note · optional", lang) }
    static func taxNoteOften(_ lang: String = AppLanguage.current) -> String { L("常写", "Often", lang) }
    /// 常写不够四句时补的（报税常见的几种说法）。
    static func taxNoteDefaults(_ lang: String = AppLanguage.current) -> [String] {
        zh(lang) ? ["和客户吃饭", "出差", "软件", "办公用品"] : ["client dinner", "work trip", "software", "office supplies"]
    }
    static func taxNoteConfirm(_ lang: String = AppLanguage.current) -> String { L("写好", "Done", lang) }

    // MARK: 66 导出鞋盒

    static func exportTitle(rangeLabel: String, lang: String) -> String {
        L("导出 · 鞋盒 \(rangeLabel)", "Export · Shoebox \(rangeLabel)", lang)
    }

    /// 「23 张 · £1,842 · 4.6 → 今天 · 只导贴了「税」的」。
    static func exportSub(count: Int, totals: [CurrencyTotal], span: String, lang: String) -> String {
        let money = totals.isEmpty ? StickerFormat.whole(0, StreetSettings.homeCurrency) : StickerFormat.wholeList(totals)
        return L("\(count) 张 · \(money) · \(span) · 只导贴了「税」的",
                 (count == 1 ? "1 receipt" : "\(count) receipts") + " · \(money) · \(span) · Tax stickers only", lang)
    }

    /// 范围的起止：「4.6 → 今天」（还没过完的税年）/「4.6 → 4.5」（过去的）/「6.1 → 11.24」（自己选的）。
    static func exportSpan(from: Date, lastDay: Date, now: Date, lang: String) -> String {
        let end = StreetClock.calendar.isDate(lastDay, inSameDayAs: now) || lastDay > now
            ? L("今天", "today", lang) : StickerFormat.shortMonthDay(lastDay)
        return StickerFormat.shortMonthDay(from) + " → " + end
    }

    static func formatLabel(_ lang: String = AppLanguage.current) -> String { L("格式", "Format", lang) }
    static func csvChip(_ lang: String = AppLanguage.current) -> String { L("CSV · 表格", "CSV · table", lang) }
    static func pdfChip(_ lang: String = AppLanguage.current) -> String { L("PDF · 小票合集", "PDF · receipt bundle", lang) }
    static func photosChip(_ lang: String = AppLanguage.current) -> String { L("附小票照片", "with photos", lang) }
    static func rangeLabel(_ lang: String = AppLanguage.current) -> String { L("范围", "Range", lang) }
    static func yearChip(_ year: Int, lang: String) -> String {
        L("\(yearLabel(year)) 税年", "\(yearLabel(year)) tax year", lang)
    }
    static func lastYearChip(_ lang: String = AppLanguage.current) -> String { L("上税年", "last tax year", lang) }
    static func pickDatesChip(_ lang: String = AppLanguage.current) -> String { L("自己选日期", "pick dates", lang) }

    /// 小单子（稿图 CSV 三行；PDF 两种是本组补的，同一个句式）。
    static func exportLines(format: TaxExportFormat, count: Int, shopRows: Int, photos: Int, lang: String) -> [(String, String)] {
        let send = (L("发给", "Send to", lang), L("邮件 · 存到文件 · AirDrop", "Mail · Files · AirDrop", lang))
        switch format {
        case .csv:
            return [(L("一行一张", "One row per receipt", lang),
                     L("日期 · 商家 · 店 · 金额 · 币种 · 报税备注 · 报销了没", "date · place · shop · amount · currency · tax note · claimed?", lang)),
                    (L("最后", "At the end", lang),
                     L("按店小计 \(shopRows) 行 · 合计", shopRows == 1 ? "1 subtotal by shop · total" : "\(shopRows) subtotals by shop · total", lang)),
                    send]
        case .pdf, .pdfPhotos:
            let pages = L("一张小票一页 · \(count) 页", count == 1 ? "one receipt per page · 1 page" : "one receipt per page · \(count) pages", lang)
            var lines = [(L("第一页", "Page 1", lang), L("总览 · 几张 · 按店小计 · 合计", "overview · count · by shop · total", lang)),
                         (L("之后", "Then", lang), pages)]
            if format == .pdfPhotos {
                lines.append((L("照片", "Photos", lang),
                              photos == 0 ? L("这些小票都没拍照片", "none of these has a photo", lang)
                                          : L("有照片的附在小票下面 · \(photos) 张", photos == 1 ? "under its receipt · 1 photo" : "under each receipt · \(photos) photos", lang)))
            }
            lines.append(send)
            return lines
        }
    }

    static func exportConfirm(format: TaxExportFormat, lang: String) -> String {
        format == .csv ? L("导出 CSV", "Export CSV", lang) : L("导出 PDF", "Export PDF", lang)
    }
    static func exportBusy(_ lang: String = AppLanguage.current) -> String { L("正在装订…", "Binding…", lang) }
    static func exportNothing(_ lang: String = AppLanguage.current) -> String { L("没有能导的小票", "Nothing to export", lang) }
    static func fromKey() -> String { "FROM" }
    static func toKey() -> String { "TO" }

    // MARK: 67 保修柜

    static func warrantiesTitle(_ lang: String = AppLanguage.current) -> String { L("保修柜", "Warranties", lang) }
    static func warrantyKey(_ lang: String = AppLanguage.current) -> String { L("WARRANTY · 保修柜", "WARRANTIES", lang) }
    static func nudgeTag(_ lang: String = AppLanguage.current) -> String { L("到期前一个月提一句", "NUDGE A MONTH BEFORE", lang) }

    /// 「件在保\n一共 £1,689」（没有填价钱的不算；几个币种各写各的）。
    static func warrantySide(totals: [CurrencyTotal], lang: String) -> String {
        guard !totals.isEmpty else { return L("件在保", "under warranty", lang) }
        let money = StickerFormat.wholeList(totals)
        return L("件在保\n一共 \(money)", "under warranty\nworth \(money)", lang)
    }

    /// 名字的头一段（「洗衣机 · Bosch」→「洗衣机」），黑块那句用。
    static func shortName(_ name: String) -> String {
        let head = name.components(separatedBy: " · ").first ?? name
        return head.trimmingCharacters(in: .whitespaces).isEmpty ? name : head
    }

    /// 「最近到期 · 洗衣机 · 还有 51 天」；柜里空的「柜里还空着」。
    static func nextToExpire(_ item: WarrantyItem?, now: Date, lang: String) -> String {
        guard let item else { return L("柜里还空着", "Nothing in here yet", lang) }
        return L("最近到期 · \(shortName(item.name)) · \(leftPhrase(until: item.until, now: now, lang: lang))",
                 "Next to expire · \(shortName(item.name)) · \(compactLeft(until: item.until, now: now, lang: lang))", lang)
    }

    /// 「过保 2 件 · 收在底下」。
    static func expiredCap(_ n: Int, lang: String) -> String {
        n == 0 ? L("还没有过保的", "none expired", lang) : L("过保 \(n) 件 · 收在底下", "\(n) expired · below", lang)
    }

    /// 还有多久（67 屏右边那一格；68 屏 UNTIL 后半句）：
    /// 两个月内（`StickerEngine.isDueSoon`，橙色那档）按天「还有 51 天」；一年内「还有 9 个月」；再远「1 年 4 个月」（整年「还有 2 年」）。
    static func leftPhrase(until: Date, now: Date, lang: String) -> String {
        let days = StickerEngine.daysLeft(until: until, now: now)
        if days < 0 { return L("过保了", "expired", lang) }
        if days == 0 { return L("今天到期", "ends today", lang) }
        if StickerEngine.isDueSoon(until: until, now: now) {
            return L("还有 \(days) 天", days == 1 ? "1 day left" : "\(days) days left", lang)
        }
        let t = StickerEngine.timeLeft(until: until, now: now)
        if t.years == 0 {
            let m = max(t.months, 1)
            return L("还有 \(m) 个月", m == 1 ? "1 month left" : "\(m) months left", lang)
        }
        if t.months == 0 { return L("还有 \(t.years) 年", "\(t.years) yr left", lang) }
        return L("\(t.years) 年 \(t.months) 个月", "\(t.years) yr \(t.months) mo", lang)
    }

    /// 英文黑块里那半句不带 "left"（词典 "最近到期 · 洗衣机 · 还有 # 天" → "… · # days"）；中文同 `leftPhrase`。
    static func compactLeft(until: Date, now: Date, lang: String) -> String {
        let s = leftPhrase(until: until, now: now, lang: lang)
        return zh(lang) ? s : s.replacingOccurrences(of: " left", with: "")
    }

    /// 一行的小字：「房子铺 · 2025.01.14 买 · £449 · 保到 2027.01.14」（没有店 / 没填价钱就不写那一段）。
    static func warrantySmall(shop: String?, boughtOn: Date, price: Double?, currency: String?, until: Date, lang: String) -> String {
        var parts: [String] = []
        if let shop, !shop.isEmpty { parts.append(shopLabel(canonical: shop, lang: lang)) }
        parts.append(L("\(StickerFormat.dot(boughtOn)) 买", "bought \(StickerFormat.dot(boughtOn))", lang))
        if let price { parts.append(StickerFormat.whole(price, currency ?? StreetSettings.homeCurrency)) }
        parts.append(L("保到 \(StickerFormat.dot(until))", "until \(StickerFormat.dot(until))", lang))
        return parts.joined(separator: " · ")
    }

    static func expiredSection(_ lang: String = AppLanguage.current) -> String { L("过保的", "Expired", lang) }

    /// 「2 件 · 旧手机 · 旧耳机 · 收着」（名字最多列三个）。
    static func expiredRight(_ names: [String], lang: String) -> String {
        guard !names.isEmpty else { return L("还没有 · 过了到期日自动收进来", "none yet · they move here after expiry", lang) }
        var shown = names.prefix(3).map(shortName)
        if names.count > 3 { shown.append("…") }
        return L("\(names.count) 件 · \(shown.joined(separator: " · ")) · 收着",
                 "\(names.count) · \(shown.joined(separator: " · ")) · kept", lang)
    }

    static func warrantiesNote(_ lang: String = AppLanguage.current) -> String {
        L("贴了「保」的小票进这儿；没小票的旧东西右上 ＋ 登记。到期前一个月掌柜贴纸条。",
          "Receipts stickered Warranty land here; older things without a receipt go in via ＋ top right. The Keeper leaves a note a month before expiry.",
          lang)
    }
    static func registerDock(_ lang: String = AppLanguage.current) -> String { L("登记一件 · 以前买的", "Register one · bought earlier", lang) }

    // MARK: 68 一件东西的保修

    /// 副标题：「房子铺 · 2025.01.14 · £449.00 · 小票 No.0133 · 还有 51 天过保」。
    static func itemSub(shop: String?, boughtOn: Date, price: Double?, currency: String?, receiptNo: Int?,
                        until: Date, archivedAt: Date?, now: Date, lang: String) -> String {
        var parts: [String] = []
        if let shop, !shop.isEmpty { parts.append(shopLabel(canonical: shop, lang: lang)) }
        parts.append(StickerFormat.dot(boughtOn))
        if let price { parts.append(StickerFormat.exact(price, currency ?? StreetSettings.homeCurrency)) }
        if let receiptNo { parts.append(L("小票 \(ReceiptFormat.receiptNo(receiptNo))", "receipt \(ReceiptFormat.receiptNo(receiptNo))", lang)) }
        parts.append(subLeft(until: until, archivedAt: archivedAt, now: now, lang: lang))
        return parts.joined(separator: " · ")
    }

    /// 副标题最后一段：「还有 51 天过保」「1 年 4 个月后过保」「2026.03.12 过保 · 收着」。
    static func subLeft(until: Date, archivedAt: Date?, now: Date, lang: String) -> String {
        if archivedAt != nil {
            return L("\(StickerFormat.dot(until)) 过保 · 收着", "expired \(StickerFormat.dot(until)) · kept", lang)
        }
        let days = StickerEngine.daysLeft(until: until, now: now)
        if days < 0 { return L("已经过保", "expired", lang) }
        if days == 0 { return L("今天到期", "ends today", lang) }
        let phrase = leftPhrase(until: until, now: now, lang: lang)
        if zh(lang) { return phrase.hasPrefix("还有") ? phrase + "过保" : phrase + "后过保" }
        return phrase.hasSuffix(" left") ? phrase : phrase + " left"
    }

    static func untilValue(_ until: Date, now: Date, lang: String) -> String {
        StickerFormat.long(until, lang: lang) + " · " + leftPhrase(until: until, now: now, lang: lang)
    }

    static func serialPlaceholder(_ lang: String = AppLanguage.current) -> String { L("可不填", "optional", lang) }
    static func photoValue(_ lang: String = AppLanguage.current) -> String { L("发票照片 · 1 张", "Invoice photo · 1", lang) }
    static func photoPlaceholder(_ lang: String = AppLanguage.current) -> String { L("还没有 · 拍一张或选一张", "none yet · snap or pick one", lang) }
    static func view(_ lang: String = AppLanguage.current) -> String { L("看", "view", lang) }
    static func snap(_ lang: String = AppLanguage.current) -> String { L("拍", "snap", lang) }
    static func pick(_ lang: String = AppLanguage.current) -> String { L("选", "pick", lang) }
    static func yearsLabel(_ lang: String = AppLanguage.current) -> String { L("保几年", "Years", lang) }
    static func yearsChip(_ n: Int, lang: String) -> String { L("\(n) 年", "\(n) yr", lang) }
    static func customChip(_ lang: String = AppLanguage.current) -> String { L("自己填", "custom", lang) }
    static func nudgeLabel(_ lang: String = AppLanguage.current) -> String { L("到期前一个月提一句", "Nudge a month before", lang) }

    /// 开关下面那行小字：开着「2026.12.14 掌柜在街上贴纸条 · 过了就收进「过保的」」。
    static func nudgeSmall(on: Bool, until: Date, lang: String) -> String {
        guard on else { return L("不贴纸条 · 过了就收进「过保的」", "no note on the street · afterwards it moves to Expired", lang) }
        let d = StickerFormat.dot(StickerEngine.remindDate(until: until))
        return L("\(d) 掌柜在街上贴纸条 · 过了就收进「过保的」", "\(d) the Keeper leaves a note on the street · afterwards it moves to Expired", lang)
    }

    static func save(_ lang: String = AppLanguage.current) -> String { L("保存", "Save", lang) }
    static func repair(_ lang: String = AppLanguage.current) -> String { L("坏了修过 · 记一笔", "Repaired · log it", lang) }
    static func putAway(_ lang: String = AppLanguage.current) -> String { L("过保了 · 收起来", "Expired · put away", lang) }
    static func putBack(_ lang: String = AppLanguage.current) -> String { L("放回保修柜", "Back to Warranties", lang) }
    static func delete(_ lang: String = AppLanguage.current) -> String { L("删除", "Delete", lang) }
    static func deleteConfirm(_ lang: String = AppLanguage.current) -> String { L("删掉", "Delete", lang) }
    static func deleteKeep(_ lang: String = AppLanguage.current) -> String { L("算了", "Keep it", lang) }
    static func deleteWarning(linked: Bool, lang: String) -> String {
        linked ? L("删掉这一件，小票上的「保」一起撕掉 · 回执里能撤销", "Deletes this one and peels Warranty off its receipt · undo in History", lang)
               : L("删掉这一件 · 回执里能撤销", "Deletes this one · undo in History", lang)
    }

    /// 「坏了修过 · 记一笔」带过去的备注：「洗衣机维修」/ "Washing machine repair"。
    static func repairNote(_ name: String, lang: String) -> String {
        L("\(shortName(name))维修", "\(shortName(name)) repair", lang)
    }

    // 新登记一件（67 右上 ＋ / 底下 dock）
    static func newTitle(_ lang: String = AppLanguage.current) -> String { L("登记一件 · 以前买的", "Register one · bought earlier", lang) }
    static func newSub(_ lang: String = AppLanguage.current) -> String {
        L("没小票也能登记 · 发票照片可以以后补 · 到期前一个月掌柜提一句",
          "No receipt needed · add the invoice photo later · the Keeper nudges a month before", lang)
    }
    static func namePlaceholder(_ lang: String = AppLanguage.current) -> String { L("洗衣机 · Bosch", "Washing machine · Bosch", lang) }
    static func pricePlaceholder(_ lang: String = AppLanguage.current) -> String { L("可不填", "optional", lang) }
    static func register(_ lang: String = AppLanguage.current) -> String { L("登记", "Register", lang) }
    static func needName(_ lang: String = AppLanguage.current) -> String { L("先写个名字", "Name it first", lang) }
    static func badDates(_ lang: String = AppLanguage.current) -> String { L("保到的日子不能早于买的日子", "Covered-until can't be before the purchase date", lang) }
}

/// 66 屏的三种格式。
enum TaxExportFormat: String, Hashable, CaseIterable, Sendable {
    case csv, pdf, pdfPhotos
}
