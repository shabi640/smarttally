//
//  AssistantPresentCopy.swift
//  finance · v7 AI 接口批 · 展示出口自己的字（单元 B1；契约 docs/v7/ai/AI-CONTRACTS.md §4.1）
//
//  只属于展示出口的字：`show_page` 各目的地的名字（展示回执的 `title` ≤ 20 字、去处条的标题）、答案卡上那一句、
//  卡后贴纸、给模型的出错句。几张卡共用的固定字（章、卡底、「已带你去过」…）在 `Chat/KeeperChatCopy.swift`，这里不重复。
//  中文照稿图 screens.html，英文照 `design/v7-street/mockups/i18n-en-4.js`（有对应词的逐字照抄，没有的照 UI-SPEC §12 的叫法写）。
//

import Foundation

enum AssistantPresentCopy {

    // MARK: show_page 的目的地叫什么（≤ 20 字；带对象的那几个后面接对象的名字）

    static func pageTitle(_ page: AssistantPage, object: String? = nil, lang: String) -> String {
        let base: String
        switch page {
        case .street: base = L("街区", "Street", lang)
        case .board: base = L("告示", "Board", lang)
        case .ledger: base = L("账本", "Ledger", lang)
        case .keeper: base = L("掌柜", "Keeper", lang)
        case .settings: base = L("账本设置", "Settings", lang)
        case .search: base = L("搜索", "Search", lang)
        case .shops: base = L("店", "Shops", lang)
        case .shop: base = L("店", "Shop", lang)
        case .newShop: base = L("开新店", "New shop", lang)
        case .rules: base = L("掌柜的规则", "Keeper's rules", lang)
        case .rule: base = L("规则", "Rule", lang)
        case .bills: base = L("固定账单", "Fixed bills", lang)
        case .bill: base = L("固定账单", "Fixed bill", lang)
        case .history: base = L("回执", "History", lang)
        case .taxbox: base = L("鞋盒 · 报税", "Shoebox · Tax", lang)
        case .warranties: base = L("保修柜", "Warranties", lang)
        case .warranty: base = L("保修", "Warranty", lang)
        case .items: base = L("街上的东西", "Street items", lang)
        case .widgets: base = L("小组件", "Widgets", lang)
        case .about: base = L("关于", "About", lang)
        case .bankIOUs: base = L("钱庄 · 借还", "Bank · IOUs", lang)
        case .bankIncome: base = L("钱庄 · 进账", "Bank · Income", lang)
        case .bankVault: base = L("钱庄 · 金库", "Bank · Vault", lang)
        case .iou: base = L("欠条", "IOU", lang)
        case .claim: base = L("报销", "Claim", lang)
        case .streetCurrency: base = L("另一条街", "Other street", lang)
        case .sheetPower: base = L("电力", "Power", lang)
        case .sheetBillingDay: base = L("结账日", "Billing day", lang)
        case .sheetLimit: base = L("额度", "Limit", lang)
        case .sheetDueBill: base = L("到期的账单", "Due bill", lang)
        case .sheetVaultSave: base = L("存进金库", "Save to vault", lang)
        case .sheetIncomeAdd: base = L("记一笔进账", "Log income", lang)
        case .sheetNewGoal: base = L("新目标", "New goal", lang)
        case .sheetReorderShops: base = L("拖着排", "Reorder", lang)
        case .onboarding: base = L("新手引导", "Getting started", lang)
        }
        guard let object, !object.isEmpty else { return clip(base, 20) }
        return clip("\(base) · \(object)", 20)
    }

    /// 「新手引导」（`show_help(id: "onboarding")` 的标题）。
    static func onboardingTitle(_ lang: String) -> String { pageTitle(.onboarding, lang: lang) }

    /// 导出弹层的标题（去处条）：「导出 / 备份 · CSV」「鞋盒 · 2026 / 27」。
    static func exportTitle(_ kind: AssistantExportKind, taxYear: Int, lang: String) -> String {
        switch kind {
        case .csv: return L("导出 / 备份 · CSV", "Export / backup · CSV", lang)
        case .backupJSON: return L("导出 / 备份 · JSON", "Export / backup · JSON", lang)
        case .taxCSV, .taxPDF: return L("鞋盒 · \(StickerEngine.taxYearLabel(taxYear))", "Shoebox · \(StickerEngine.taxYearLabel(taxYear))", lang)
        }
    }

    // MARK: 答案卡（show_receipts）

    /// 「41 张」/「41 receipts」（答案卡那一句里加粗的那一段）。
    static func receiptCount(_ n: Int, _ lang: String) -> String {
        L("\(n) 张", "\(n) receipt\(n == 1 ? "" : "s")", lang)
    }

    /// 答案卡那一句的后半：超过 20 张「新的在上」（按金额排时「大的在上」），20 张以内「全在这儿」。
    static func receiptsTail(count: Int, byAmount: Bool, _ lang: String) -> String? {
        guard count > 0 else { return nil }
        if count > AssistantLimits.readMaxRows {
            return byAmount ? L("大的在上", "biggest first", lang) : L("新的在上", "newest first", lang)
        }
        return L("全在这儿", "all here", lang)
    }

    // 别的币种原来接在那一句后面（「另有 ¥3,200」，`alsoTotal`）；第五轮 R5A（稿图 187 / 188）起单起一行，字在 `KeeperAnswerCurrencyCopy`。

    /// 口径小字：命中的行里有退款 / 进账这种负数时才印（和「花了多少」的直觉不一样）。
    static func searchBasisNote(_ lang: String) -> String {
        L("搜索口径：命中的行带符号相加，退款会抵减", "Search basis: signed sum of matching rows; refunds reduce it", lang)
    }

    /// 筛选摘要还没有字的时候（`AssistantFilter.title` 空）答案卡的小标题。
    static func receiptsFallbackTitle(_ lang: String) -> String { L("这一组小票", "These receipts", lang) }

    // MARK: 卡后的贴纸（点了当作下一句话）

    /// 月结单卡：「9 月的呢」/「And September?」。
    static func previousPeriodChip(_ label: String, _ lang: String) -> String { L("\(label)的呢", "And \(label)?", lang) }
    /// 月结单卡：「这个月到现在」/「This month so far」。
    static func thisPeriodSoFarChip(_ lang: String) -> String { L("这个月到现在", "This month so far", lang) }
    /// 某一天的卡：「那天走了哪儿」/「Where did I go that day」。
    static func whereThatDayChip(_ lang: String) -> String { L("那天走了哪儿", "Where did I go that day", lang) }
    /// 某一天的卡：「9 号呢」/「And the 9th?」。
    static func nextDayChip(_ day: Int, _ lang: String) -> String { L("\(day) 号呢", "And the \(STDates.ordinal(day))?", lang) }

    // MARK: 出错时给模型的一句（用户的语言；⛔ 不带内部类型名）

    static func noRouter(_ lang: String) -> String { L("现在没有界面，带不过去。", "There's no screen to open right now.", lang) }
    static func needsID(_ page: AssistantPage, _ lang: String) -> String {
        L("要去 \(page.rawValue) 得说是哪一个（id 或名字）。", "\(page.rawValue) needs an id or a name.", lang)
    }
    static func needsCurrency(_ lang: String) -> String { L("要去另一条街得说是哪个币种。", "street_currency needs a currency.", lang) }
    static func badCurrency(_ lang: String) -> String { L("币种要写成三个字母的代码，比如 GBP。", "Give the currency as a three-letter code, like GBP.", lang) }
    static func notFound(_ what: String, _ lang: String) -> String { L("没找到「\(what)」。", "Couldn't find \"\(what)\".", lang) }
    static func ambiguous(_ what: String, _ n: Int, _ lang: String) -> String {
        L("「\(what)」对得上 \(n) 个，说清是哪一个。", "\"\(what)\" matches \(n); say which one.", lang)
    }
    static func noStatement(_ lang: String) -> String { L("那一期那个币种没有小票，没有月结单可看。", "No receipts in that period and currency, so there's no statement.", lang) }
    static func noWeeklyOrYearly(_ lang: String) -> String {
        L("这一版没有周回顾和年回顾，只有每期的月结单；要看走势用趋势。", "There are no weekly or yearly reviews, only per-period statements; use trends for the longer view.", lang)
    }
    static func badPeriod(_ lang: String) -> String {
        L("period 只认 this_period、last_period 或账期键（2026-10 / 2026-10-20）。", "period must be this_period, last_period or a period key (2026-10 / 2026-10-20).", lang)
    }
    static func noTrend(_ lang: String) -> String { L("这个币种没有小票，画不出趋势。", "No receipts in that currency, so there's no trend.", lang) }
    static func badDate(_ lang: String) -> String {
        L("date 要写成 YYYY-MM-DD，或者 today、yesterday。", "date must be YYYY-MM-DD, today or yesterday.", lang)
    }
    static func noDay(_ lang: String) -> String { L("那一天的数取不出来。", "Couldn't read that day.", lang) }
    /// `show_page(sheet_due_bill)` 对上的账单今天没到日子 / 不是「先问我」/ 停着（R2-L5）。`next`：下一张的日子（停着的 nil）。
    static func billNotDue(_ name: String, next: String?, _ lang: String) -> String {
        if let next {
            return L("「\(name)」今天不是到日子的「先问我」账单（下一张 \(next)），打这张的弹层开不了；要提前打用 propose_bill。",
                     "\"\(name)\" isn't an Ask me bill due today (next one \(next)), so the due-bill sheet can't open; use propose_bill to post it early.", lang)
        }
        return L("「\(name)」停着，没有到日子的一张。", "\"\(name)\" is stopped, so nothing is due.", lang)
    }
    static func noDueBill(_ what: String, _ lang: String) -> String {
        L("今天到日子的账单里没有「\(what)」。", "No bill due today matches \"\(what)\".", lang)
    }
    static func noHelp(_ lang: String) -> String { L("没有这一节说明。", "There's no such help section.", lang) }
    static func badTaxYear(_ lang: String) -> String { L("tax_year 要写税年起始那一年，比如 2026。", "tax_year is the starting year, like 2026.", lang) }
    static func badChoice(_ lang: String) -> String {
        L("问句不超过 60 字，选项 2 到 4 个、每个不超过 16 个汉字或 32 个英文字符、不重复。",
          "Keep the question within 60 characters and give 2 to 4 distinct options of up to 32 characters each (16 for Chinese).", lang)
    }
    /// 某一个选项太宽（第五批 W18）：只给模型看，英文、短；点名第几个、多宽、上限（字宽规则见 `AskChoiceTool.optionWidth`）。
    static func optionTooWide(index: Int, width: Double, max: Double) -> String {
        "Option \(index) is \(number(width)) wide; max \(number(max)) (CJK counts 2, other 1). Shorten it."
    }
    private static func number(_ x: Double) -> String { x == x.rounded() ? String(Int(x)) : String(format: "%.1f", x) }
    static func needsTarget(_ lang: String) -> String { L("给 id 或 ref（last / on_screen）。", "Give an id or ref (last / on_screen).", lang) }
    static func badInput(_ key: String, _ lang: String) -> String { L("参数 \(key) 不对。", "The \(key) parameter is invalid.", lang) }
    static func missing(_ key: String, _ lang: String) -> String { L("缺参数 \(key)。", "\(key) is required.", lang) }

    // MARK: 小工具

    /// 截到 `n` 个字（按字符数，超出的末尾换成「…」）。
    static func clip(_ text: String, _ n: Int) -> String {
        guard text.count > n, n > 1 else { return text }
        return String(text.prefix(n - 1)) + "…"
    }
}
