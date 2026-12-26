//
//  StreetItemCatalog.swift
//  finance · v7 引擎 E4（街上的东西）
//
//  32 件目录（静态，契约 §5.4 `ItemsEngine.catalog`）。库里只存状态（`StreetItemState`，C1）。
//
//  来源：`design/v7-street/mockups/screens.html` 的 `ITEMS` 表（22-items 与 23-items-ia 两屏共用）——
//  名字、所在位置、里程碑数、月历一律照它；英文名照 `i18n-en-2.js`（22 屏那一段）。
//  · 位置 6 个（`StreetSlot`，C1）：天上 6 · 路灯 5 · 地上左 4 · 地上右 7 · 橱窗 6 · 牌子 4 = 32。
//  · 应季 12 件（每月一件）：⚠️ 只有 6 件在「天上」那一组（灯串 11 月 · 彩旗 8 月 · 雪花灯 12 月 · 星星灯 1 月 ·
//    气球 4 月 · 伞串 5 月），另外 6 件按 23 屏分在自己的位置：煤气灯 10 月 / 挂灯 2 月在路灯，花箱 3 月 / 咖啡桌 6 月 /
//    自行车 7 月在地上左，黑板牌 9 月在地上右。UI-SPEC §3.10 第 2 点与简报写「天上 12 件应季」，与 23 屏不同，
//    以 23 屏为准（简报的明文要求）；月份两边一致。
//  · 里程碑 20 件：章 10（50 · 150 · 300 · 500 · 800 · 1,200 · 1,600 · 2,000 · 2,800 · 3,600）、
//    封 5（30 · 90 · 180 · 365 · 600）、满月 5（1 · 2 · 3 · 6 · 12）—— 与 UI-SPEC §3.10 第 3 点、23 屏逐条相同。
//  · `id` = `iconName` = kit.js 顶部 `extra` 里的图标名：C1 的夹具（`MockupBuilder.buildItems`）就是拿图标名当
//    `StreetItemState.itemID` 存的，两边必须同一个串。
//

import Foundation

/// 一件东西怎么得（契约 §5.4：stamps(n) / seals(n) / fullMonths(n) / seasonal(month)）。
enum StreetItemRequirement: Hashable, Sendable {
    /// 章（stamp + noteStamp，未撤销）攒到 n。
    case stamps(Int)
    /// 封（seal，未撤销）攒到 n。
    case seals(Int)
    /// 满月（monthFull，未撤销 —— 一期每天都收了摊）攒到 n。
    case fullMonths(Int)
    /// 应季：那个月告示周题「七天都收摊」完成一周亮一段，四段亮满才拥有。月份 1…12。
    case seasonal(month: Int)
}

/// 目录里的一件。
struct StreetItem: Identifiable, Hashable, Sendable {
    /// 英文短名（= kit.js 图标名，见文件头）。
    let id: String
    /// 23 屏把它分在哪个位置（挂的时候挂到这里）。
    let slot: StreetSlot
    let nameZh: String
    let nameEn: String
    /// ST 图标目录里的名字（kit.js `extra`）。
    let iconName: String
    /// 「怎么得」的静态写法：「50 章」「12 月」「2 个满月」/ "50 stamps" "Dec" "2 full months"。
    /// 随状态变的那半句（「· 挂着」「· 还差 282」「· 亮满了」）由 `ItemsEngine.tiles` 拼。
    let howZh: String
    let howEn: String
    let requirement: StreetItemRequirement

    func name(lang: String = AppLanguage.current) -> String { L(zh: nameZh, en: nameEn, lang) }
    func how(lang: String = AppLanguage.current) -> String { L(zh: howZh, en: howEn, lang) }

    /// 应季件的月份（1…12）；里程碑件 nil。
    var seasonalMonth: Int? {
        if case .seasonal(let m) = requirement { return m }
        return nil
    }

    var isSeasonal: Bool { seasonalMonth != nil }

    /// 里程碑件的种类与门槛；应季件 nil。
    var milestone: (kind: ItemsEngine.MilestoneKind, threshold: Int)? {
        switch requirement {
        case .stamps(let n): return (.stamps, n)
        case .seals(let n): return (.seals, n)
        case .fullMonths(let n): return (.fullMonths, n)
        case .seasonal: return nil
        }
    }
}

extension ItemsEngine {

    /// 一件应季件分几段点亮（UI-SPEC §3.10 第 2 点「四周亮满」）。
    static let segmentsPerItem = 4

    /// 32 件，按 23 屏的位置分组、组内顺序照抄（22 屏的格子就按这个顺序排）。
    static let catalog: [StreetItem] = [
        // 天上 · 6（全是应季）
        make("lights", .sky, "灯串", "Lights", .seasonal(month: 11)),
        make("bunting", .sky, "彩旗", "Bunting", .seasonal(month: 8)),
        make("snow", .sky, "雪花灯", "Snowflakes", .seasonal(month: 12)),
        make("stars", .sky, "星星灯", "Star lights", .seasonal(month: 1)),
        make("balloons", .sky, "气球", "Balloons", .seasonal(month: 4)),
        make("umbrellas", .sky, "伞串", "Umbrellas", .seasonal(month: 5)),
        // 路灯 · 5
        make("lampC", .lamp, "经典路灯", "Classic lamp", .stamps(50)),
        make("lampG", .lamp, "煤气灯", "Gas lamp", .seasonal(month: 10)),
        make("lampB", .lamp, "球形灯", "Globe lamp", .stamps(1200)),
        make("lampN", .lamp, "霓虹管", "Neon tube", .fullMonths(2)),
        make("lampH", .lamp, "挂灯", "Hanging lamp", .seasonal(month: 2)),
        // 地上 · 左 · 4
        make("bench", .groundLeft, "长椅", "Bench", .stamps(150)),
        make("planter", .groundLeft, "花箱", "Planter", .seasonal(month: 3)),
        make("table", .groundLeft, "咖啡桌", "Café table", .seasonal(month: 6)),
        make("bike", .groundLeft, "自行车", "Bicycle", .seasonal(month: 7)),
        // 地上 · 右 · 7
        make("postbox", .groundRight, "邮筒", "Postbox", .stamps(500)),
        make("aboard", .groundRight, "黑板牌", "A-board", .seasonal(month: 9)),
        make("pigeon", .groundRight, "鸽子", "Pigeon", .seals(365)),
        make("dog", .groundRight, "狗", "Dog", .seals(600)),
        make("rack", .groundRight, "报刊架", "News rack", .stamps(2000)),
        make("cat", .groundRight, "猫", "Cat", .stamps(2800)),
        make("hydrant", .groundRight, "消防栓", "Hydrant", .stamps(3600)),
        // 橱窗 · 6
        make("plant", .window, "盆栽", "Plant", .stamps(300)),
        make("books", .window, "书", "Books", .seals(30)),
        make("clock", .window, "挂钟", "Clock", .seals(90)),
        make("cake", .window, "小蛋糕", "Cake", .seals(180)),
        make("neonOpen", .window, "霓虹 OPEN", "Neon OPEN", .stamps(800)),
        make("records", .window, "唱片", "Records", .stamps(1600)),
        // 街口的牌子 · 4
        make("plaqueE", .plaque, "搪瓷牌", "Enamel plaque", .fullMonths(1)),
        make("plaqueW", .plaque, "木牌", "Wooden plaque", .fullMonths(3)),
        make("plaqueB", .plaque, "铜牌", "Brass plaque", .fullMonths(6)),
        make("plaqueN", .plaque, "霓虹牌", "Neon plaque", .fullMonths(12)),
    ]

    private static let catalogByID: [String: StreetItem] = Dictionary(
        catalog.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    /// 按 id 找一件；不认识的 id（旧版本留下的状态行）返回 nil。
    static func item(id: String) -> StreetItem? { catalogByID[id] }

    /// 某个位置的全部件（23 屏组内顺序）。
    static func items(in slot: StreetSlot) -> [StreetItem] { catalog.filter { $0.slot == slot } }

    /// 某个月（1…12）的应季件。月历每年一样（UI-SPEC §3.10 第 3 点「月历每年一样」）。
    static func seasonalItem(month: Int) -> StreetItem {
        let m = ((month - 1) % 12 + 12) % 12 + 1
        return catalog.first { $0.seasonalMonth == m } ?? catalog[0]
    }

    // MARK: - 位置的叫法（22 屏「挂着的」六格、六节标题；英文照 i18n-en-2.js）

    /// 「挂着的」格子里的短名：天上 / 路灯 / 地上 · 左 / 地上 · 右 / 橱窗 / 牌子。
    static func slotName(_ slot: StreetSlot, lang: String = AppLanguage.current) -> String {
        switch slot {
        case .sky: return L("天上", "Sky", lang)
        case .lamp: return L("路灯", "Lamps", lang)
        case .groundLeft: return L("地上 · 左", "Ground · left", lang)
        case .groundRight: return L("地上 · 右", "Ground · right", lang)
        case .window: return L("橱窗", "Window", lang)
        case .plaque: return L("牌子", "Plaque", lang)
        }
    }

    /// 分节标题（牌子那一节叫「街口的牌子」）。
    static func slotSectionTitle(_ slot: StreetSlot, lang: String = AppLanguage.current) -> String {
        slot == .plaque ? L("街口的牌子", "Street plaque", lang) : slotName(slot, lang: lang)
    }

    /// 分节标题后面那句（22 屏 `sec(g.slot, "n / m · desc")` 的 desc）。
    static func slotDescription(_ slot: StreetSlot, lang: String = AppLanguage.current) -> String {
        switch slot {
        case .sky: return L("一个月一件应季的，分四周点亮；亮满才进目录", "one a month, lit weekly; full = catalog", lang)
        case .lamp: return L("两盏，样式换着来", "two lamps, swap the style", lang)
        case .groundLeft: return L("店门口左边一样", "one thing left of the door", lang)
        case .groundRight: return L("路边一样", "one thing by the kerb", lang)
        case .window: return L("每家店的橱窗里摆一样", "one thing in every window", lang)
        case .plaque: return L("写着开张多少天、多少张小票、收摊多少天", "days open, receipts, days closed", lang)
        }
    }

    // MARK: - 文案小工具（目录与告示共用）

    /// 英文月份缩写（词典 `MON` 表；写死，不随地区漂）。
    static let englishMonths = ["", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    static func monthZh(_ m: Int) -> String { "\(m) 月" }
    static func monthEn(_ m: Int) -> String { englishMonths[min(max(m, 0), 12)] }

    /// 千分位一律逗号（稿图「1,318」「1,600 章」；不跟地区走，德语地区也印逗号）。
    static func grouped(_ n: Int) -> String {
        let digits = String(abs(n))
        var out = ""
        for (i, ch) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        return n < 0 ? "-" + out : out
    }

    /// 英文复数（词典 `P()`：1 receipt / 3 receipts）。
    static func plural(_ n: Int, _ word: String, _ pluralWord: String? = nil) -> String {
        "\(grouped(n)) \(n == 1 ? word : (pluralWord ?? word + "s"))"
    }

    /// 里程碑的基本写法：「1,200 章」「30 封」「2 个满月」/ "1,200 stamps" "30 seals" "2 full months"。
    static func milestoneText(_ kind: MilestoneKind, _ n: Int) -> (zh: String, en: String) {
        switch kind {
        case .stamps: return ("\(grouped(n)) 章", plural(n, "stamp"))
        case .seals: return ("\(grouped(n)) 封", plural(n, "seal"))
        case .fullMonths: return ("\(n) 个满月", plural(n, "full month"))
        }
    }

    private static func make(_ id: String, _ slot: StreetSlot, _ zh: String, _ en: String,
                             _ requirement: StreetItemRequirement) -> StreetItem {
        let how: (zh: String, en: String)
        switch requirement {
        case .stamps(let n): how = milestoneText(.stamps, n)
        case .seals(let n): how = milestoneText(.seals, n)
        case .fullMonths(let n): how = milestoneText(.fullMonths, n)
        case .seasonal(let m): how = (monthZh(m), monthEn(m))
        }
        return StreetItem(id: id, slot: slot, nameZh: zh, nameEn: en, iconName: id,
                          howZh: how.zh, howEn: how.en, requirement: requirement)
    }
}
