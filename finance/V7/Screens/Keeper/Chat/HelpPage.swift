//
//  HelpPage.swift
//  finance · v7 AI 接口批 · 帮助页（单元 A3；契约 docs/v7/ai/AI-CONTRACTS.md §2.13、§3）
//
//  稿图 89（这一批唯一的新页面，`STRoute.help(id:)`；screens.html 89-help / kit.css `.help`）：
//    hdrBack（‹ 掌柜 ·「说明」）→ `.lead`「HELP · 收摊和日期」（mono 10px/1.5、--ink-2、字距 .06em、上 6）
//    → h2 大标题（900 26px/1.2、上 14）→ 几段纸白的 `.para`（上 10；3px 黑边；padding 10 12；字 500 13px/1.6；
//      段前小标签 mono 700 9px/1.4、字距 .18em、#666、下 3：一句话 / 为什么这样 / 哪些跟着走 / 想改）
//    → sec（相关 · 2 节）+ list（相关两节，值「说明」+ ›，点了进那一节）→ dock 荧光黄「→ 带我去 · 账本」（这一节有 `page` 才有）。
//  内容读 `AssistantHelpIndex.bundled.section(id)`（E1 生成）；稿图屏（夹具）读 `HelpPageSource.mockupSections`（89 的 prepare 补的）。
//  `id == "onboarding"` 这类没有正文的落点由 B1 在 `show_help` 里处理，不到这一页。
//  ⚠️ 帮助正文是纯文字（`AssistantHelpSection.Para.body`），稿图 89 正文里的加粗这里没有（数据里没有加粗的标记）。
//  ⚠️ `.lead` 的「收摊和日期」：数据里只有 `area`（help_search 的那 17 个取值），这里按 `area` 印一个分组名（`HelpPageModel.areaLabel`）。
//

import SwiftUI

// MARK: - 数据从哪来

@MainActor
enum HelpPageSource {
    /// 稿图屏（夹具）补的几节（`MockupScreensAIA3` 的 89 prepare 放进来；打包的帮助里还没有这几节时用）。不是夹具时不看。
    static var mockupSections: [String: AssistantHelpSection] = [:]

    static func section(_ id: String, index: AssistantHelpIndex? = nil) -> AssistantHelpSection? {
        if V7LaunchOptions.isMockupFixture, let s = mockupSections[id] { return s }
        return (index ?? .current).section(id)
    }
}

// MARK: - 一页的字（纯函数，单测直接调）

struct HelpPageModel {
    struct Para: Hashable {
        var label: String?
        var body: String
    }

    struct Related: Hashable {
        var id: String
        var title: String
    }

    var lead: String
    var title: String
    var paras: [Para]
    /// 相关的几节（最多两节，照稿图；找不到的那一节跳过）。
    var related: [Related]
    /// 「相关」右边那一小段（「2 节」/ "2 notes"）。
    var relatedCount: String
    /// 底部「带我去」（这一节有 `page`、App 里能直接去才有）。
    var go: HelpPageGo?

    static let relatedLimit = 2

    static func make(_ section: AssistantHelpSection, lang: String,
                     lookup: (String) -> AssistantHelpSection?) -> HelpPageModel {
        let related = section.related.compactMap { id in lookup(id).map { Related(id: id, title: $0.title.text(lang)) } }
            .prefix(relatedLimit)
        // 页顶那一小行：帮助数据里每节带的分组名（E1 加的 `group`；稿图 89 是「收摊和日期」），没有才退回按 `area` 印。英文大写。总控 11-11 接。
        let group = section.groupName(lang).map { lang.hasPrefix("zh") ? $0 : $0.uppercased() } ?? areaLabel(section.area, lang: lang)
        return HelpPageModel(lead: "HELP · \(group)",
                             title: section.title.text(lang),
                             paras: section.paras.map { Para(label: $0.label?.text(lang), body: $0.body.text(lang)) },
                             related: Array(related),
                             relatedCount: L("\(related.count) 节", related.count == 1 ? "1 note" : "\(related.count) notes", lang),
                             go: HelpPageGo.make(section.page, lang: lang))
    }

    /// `area`（`help_search.area` 的取值，契约 §2.13）→ 页顶那一小行的分组名。英文大写（照 i18n-en-4.js「HELP · CLOSING UP AND DATES」的写法）。
    static func areaLabel(_ area: String, lang: String) -> String {
        let zh: String, en: String
        switch area {
        case "receipts": (zh, en) = ("记账和小票", "LOGGING AND RECEIPTS")
        case "query": (zh, en) = ("口径和日期", "NUMBERS AND DATES")
        case "budget": (zh, en) = ("电力和额度", "POWER AND LIMITS")
        case "shops": (zh, en) = ("店", "SHOPS")
        case "rules": (zh, en) = ("掌柜的规则", "KEEPER'S RULES")
        case "bills": (zh, en) = ("固定账单", "FIXED BILLS")
        case "bank": (zh, en) = ("钱庄", "BANK")
        case "tax": (zh, en) = ("报税", "TAX")
        case "warranty": (zh, en) = ("保修", "WARRANTIES")
        case "currency": (zh, en) = ("币种", "CURRENCIES")
        case "export": (zh, en) = ("导出和备份", "EXPORT AND BACKUP")
        case "settings": (zh, en) = ("设置", "SETTINGS")
        case "widgets": (zh, en) = ("小组件", "WIDGETS")
        case "shortcuts": (zh, en) = ("快捷指令", "SHORTCUTS")
        case "rewards": (zh, en) = ("街上的东西", "STREET ITEMS")
        case "keeper": (zh, en) = ("掌柜", "THE KEEPER")
        case "removed": (zh, en) = ("这一版没有的", "NOT IN THIS VERSION")
        default: (zh, en) = ("说明", "HELP")
        }
        return L(zh: zh, en: en, lang)
    }

    /// 没有这一节（帮助里查不到这个 id）。
    static func missing(_ lang: String) -> String {
        L("没有这一节。", "No such section.", lang)
    }
}

/// 帮助页底部「带我去」：一节的 `page`（`AssistantPage.rawValue`）→ App 里怎么去。只认不用对象 id 的那几种
/// （要 id 的店、账单、欠条…帮助页没有对象可带，不画这颗钮）。⛔ 不走深链：只用 `go` / `push` / `present`（规格 §4.1）。
/// 完整的 35 个目的地是 B1 `show_page` 的表；这里只取帮助页会用到、又不用 id 的。
struct HelpPageGo: Hashable {
    enum Target: Hashable {
        case channel(STChannel)
        case route(STRoute)
        case sheet(STSheet)
    }

    var title: String
    var target: Target

    static func make(_ page: String?, lang: String) -> HelpPageGo? {
        guard let page else { return nil }
        let en = !lang.hasPrefix("zh")
        func ch(_ c: STChannel) -> HelpPageGo { HelpPageGo(title: c.title(english: en), target: .channel(c)) }
        func rt(_ zh: String, _ enTitle: String, _ r: STRoute) -> HelpPageGo { HelpPageGo(title: L(zh: zh, en: enTitle, lang), target: .route(r)) }
        func sh(_ zh: String, _ enTitle: String, _ s: STSheet) -> HelpPageGo { HelpPageGo(title: L(zh: zh, en: enTitle, lang), target: .sheet(s)) }
        switch page {
        case "street": return ch(.street)
        case "board": return ch(.board)
        case "ledger": return ch(.ledger)
        case "keeper": return ch(.keeper)
        case "settings": return rt("设置", "Settings", .settings)
        case "search": return rt("搜索", "Search", .search(nil))
        case "shops": return rt("店的管理", "Shops", .shops)
        case "new_shop": return rt("开新店", "New shop", .newShop)
        case "rules": return rt("掌柜的规则", "Keeper's rules", .rules)
        case "bills": return rt("固定账单", "Fixed bills", .bills)
        case "history": return rt("回执", "History", .history)
        case "taxbox": return rt(StickerCopy.taxboxTitle("zh-Hans"), StickerCopy.taxboxTitle("en"), .taxbox)
        case "warranties": return rt(StickerCopy.warrantiesTitle("zh-Hans"), StickerCopy.warrantiesTitle("en"), .warranties)
        case "items": return rt("街上的东西", "Street items", .items)
        case "about": return rt("关于", "About", .about)
        case "bank_ious": return rt("钱庄 · 借还", "Bank · IOUs", .bank(.ious))
        case "bank_income": return rt("钱庄 · 进账", "Bank · Income", .bank(.income))
        case "bank_vault": return rt("钱庄 · 金库", "Bank · Vault", .bank(.vault))
        case "sheet_power": return sh("电力", "Power", .power)
        case "sheet_billing_day": return sh("结账日", "Month start", .period)
        default: return nil
        }
    }

    @MainActor func go(_ router: AppRouter) {
        switch target {
        case .channel(let c):
            router.go(c)
        case .route(let r):
            router.push(r)
        case .sheet(let s):
            router.present(s)
        }
    }
}

// MARK: - 页面

struct HelpPage: View {
    let id: String
    @Environment(AppRouter.self) private var router
    @Environment(\.stEnglish) private var en

    /// 页面还能不能往下滑（底钮底托要不要画上沿渐隐，`STDock(fades:)`）。
    @State private var scrollsDown = false

    var body: some View {
        let lang = en ? "en" : "zh-Hans"
        let model = HelpPageSource.section(id).map { HelpPageModel.make($0, lang: lang, lookup: { HelpPageSource.section($0) }) }
        STPage(full: true) {
            STBackHeader(back: KeeperFormat.backLabel(path: router.path, channel: router.backLabelChannel, lang: lang),
                         title: L("说明", "Help", lang), onBack: { router.pop() })
            if let model {
                HelpPageBody(lead: model.lead, title: model.title, paras: model.paras, related: model.related,
                             relatedCount: model.relatedCount, lang: lang, onOpen: { router.push(.help(id: $0)) })
            } else {
                STNote(HelpPageModel.missing(lang))
            }
            if model?.go != nil {
                STDockTail()
            }
        }
        .stScrollsDown($scrollsDown)
        .overlay(alignment: .bottom) {
            if let go = model?.go {
                STDock(fades: scrollsDown) {
                    STButton(L("带我去 · \(go.title)", "Take me · \(go.title)", lang), icon: "send", style: .lime, expand: true, fitting: []) {
                        go.go(router)
                    }
                }
                .ignoresSafeArea(.container, edges: .bottom)
            }
        }
    }
}

/// 页顶小行 + 大标题 + 几段 + 相关。body 是多视图，摊进 `STPage` 的 STFlow。
/// ⚠️ 只按值存字（`HelpPageModel` 里的 `go` 带着 `STRoute` / `STSheet`，视图属性里不存那种枚举套枚举的值 —— 契约 §2.5 纪律①）。
struct HelpPageBody: View {
    let lead: String
    let title: String
    let paras: [HelpPageModel.Para]
    let related: [HelpPageModel.Related]
    let relatedCount: String
    let lang: String
    var onOpen: (String) -> Void

    var body: some View {
        STRich.plain(lead)
            .stType(.mono(10, lh: 1.5, em: 0.06))
            .foregroundStyle(ST.Color.ink2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .stDefaultMargin(top: 6)
        HelpPageTitle(title: title)
            .foregroundStyle(ST.Color.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .stDefaultMargin(top: 14)
        ForEach(Array(paras.enumerated()), id: \.offset) { _, para in
            HelpParaView(para: para)
        }
        if !related.isEmpty {
            STSectionHeader(L("相关", "Related", lang), right: relatedCount)
            STList {
                ForEach(related, id: \.id) { r in
                    STListRow(label: r.title, value: L("说明", "Help", lang), onTap: { onOpen(r.id) })
                }
            }
        }
    }
}

/// 说明页大标题（900 26px / 1.2）：窄屏上带连字符的词不在连字符处断（W3，D1 Q13：连字符不算断点、不用任何不换行字符，
/// 89 英「late-night」在 393 上被拆成「late-」/「night」），整句末行不留孤字（W2，`STFoldText`：折得合规还是原来那个 `Text`；读屏标签 = 原句）。
/// 402 及更宽（`wideJudged: true`，卯）：一行放得下 / 系统折得合规 / 判不准的一个像素不挪，只有系统折出孤字的才接管（窄屏照旧不看这一项）。
struct HelpPageTitle: View {
    let title: String

    private static let style = STType.sans(.black, 26, lh: 1.2)

    var body: some View {
        STFoldText(title, style: Self.style, avoidOrphan: true, wideJudged: true, original: STRich.plain(title).stType(Self.style))
    }
}

/// 一段纸白的话（`.help .para`）。padding 10 12 是 border-box，加上 3 的边。
struct HelpParaView: View {
    let para: HelpPageModel.Para

    private static let bodyStyle = STType.sans(.medium, 13, lh: 1.6)

    /// 段里的正文：末行不留孤字（W2，`STFoldText`：折得合规还是原来那个 `STRich.plain`，读屏标签 = 原句）——SE 中文「…算新的一 / 天。」末行只剩「天。」。
    /// 402 / 393 系统折得合规的一个像素不挪（`hyphen: .whenSplit`：段里有「on-device」「month-start」这类带连字符的词，系统没在连字符处断就不接管，英文段不会因为有连字符被重排）。
    /// 一段超过 `foldBlockLimit` 块（一个汉字 / 一个词一块）的不走折行件、用原来的 `Text`：折行件每块要量一次宽，整节最长的两节（`keeper.cloud_consent` / `settings.subscription`，中文各 830 多字）
    /// 在模拟器上首次布局比原来多 ≈ 60 毫秒（中位数；英文 ≈ 42），超过了 40 毫秒的线。长段本来就很少落到末行只剩一个字。
    static let foldBlockLimit = 120

    static func bodyText(_ body: String) -> some View {
        let original = STRich.plain(body).stType(bodyStyle)
        return Group {
            if STFold.atoms(body).count > foldBlockLimit {
                original
            } else {
                STFoldText(body, style: bodyStyle, avoidOrphan: true, hyphen: .whenSplit, wideJudged: true, original: original)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let label = para.label {
                STRich.plain(label)
                    .stType(.mono(9, bold: true, lh: 1.4, em: 0.18))
                    .foregroundStyle(ST.Color.hex(0x666666))
                    .padding(.bottom, 3)
            }
            Self.bodyText(para.body)
                .foregroundStyle(ST.Color.black)
        }
        .padding(.vertical, 10 + 3)
        .padding(.horizontal, 12 + 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ST.Color.white)
        .stBorder(3, ST.Color.black)
        .stDefaultMargin(top: 10)
    }
}
