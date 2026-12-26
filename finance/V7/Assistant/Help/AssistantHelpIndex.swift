//
//  AssistantHelpIndex.swift
//  finance · v7 AI 接口批 · 帮助（契约 docs/v7/ai/AI-CONTRACTS.md §2.13；骨架由总控建，实现归单元 E1；第四轮 W5 改了 help_search 那一层）
//
//  规格 §5.6：「怎么办 / 在哪 / 为什么 / 是什么意思 / 会怎样 / 能不能」这类问题，助手不许凭印象回答 App 的规则，
//  一律先查这里。一份随 App 打包的 `Resources/AssistantHelp.json`（规格里叫 `help.json`）+ 本地检索（关键词 / BM25 就够；⛔ 不联网、不用模型）。
//  · 底稿：`docs/v7/ai/spec/features-domain.json`（323 条能力摘要 + 161 条数字口径）；检索键：`spec/user-questions.jsonl`
//    （2,434 条问法，每条挂着功能 id）。生成脚本 `scripts/v7/ai/build-help.py`（E1 写），产物 `Resources/AssistantHelp.json`。
//  · 砍掉的功能各留一条 `removed: true`（名单的底稿是 `KeeperRules.cutCapabilities` + 清单里标「已移除」的功能），
//    助手据此说「这一版没有 App 锁了」，不靠模型记忆。
//  · 帮助页（稿图 89，`STRoute.help(id:)`，A3 画）也读这里：一节 = 一个标题 + 几段带小标签的话 + 相关的几节 + 「带我去」。
//
//  检索（E1 实现）：本地、确定性、不联网、不用模型。词元：中文先去掉问句套话 / 虚词再按二元切（单字落单就留一元），英文按词（去停用词、
//  去词尾），数字按串。打分：对每个不重复的查询词元，idf × （检索键 4 + 标题 2.5 + 正文 1 的饱和计数），乘上「命中词元占比」的折扣；
//  没有任何词元落在检索键 / 标题里、且命中不到两个词元的不算；总分不到下限的不算；找不到回空数组。
//  第一名是「掌柜管不了的事」（`keeper.off_topic`）时只回这一节：闲聊 / 账本以外的问话不再挂上碰巧撞词的节（FX-D，R2-M2）。
//
//  第四轮 W5（Windows 评测会话的帮助整轮测试 H1–H5，`docs/v7/ai/win/win-help-path-20261113.zh-CN.md`；审查清单 A7）：
//  help_search 那一层改成 `toolSearch` + `toolResult`（索引本身、`search(_:limit:area:lang:)` 一个字没变）——
//  · 不看 area（H2：三成选错区）；每串字按它**自己的文字**选中文 / 英文索引，不按手机语言（H4 / A7：英文手机问中文原来一条都搜不到）；
//  · 用户这句原话也查一次，与模型的查询交替合并、模型的在前（H3：原话命中 93.6%、模型改写过的查询 75.7%）；没给 limit 就 3 节（H5）；
//  · 每节给**整节**（H1：答案常在第二、三段；答对 49% → 73%），合计 ≤ 3,000 字符，放不下按段截、标 `next_part`。
//  对方 1,888 条真实调用的重放（Swift 这份与 Python 那份逐行相同）：改前 75.7% → 改后 93.8%（各步见 docs/v7/ai/W5-NOTES.md）。
//  ⚠️ 词元化与打分和 `scripts/v7/ai/build-help.py` 的 `tokenize` / `HelpIndex` 逐步对应（单测拿那边算好的第一名对拍）；
//  `toolSearch` / `toolResult` 对应那边的 `tool_search` / `tool_result`。改一边要改另一边。
//
//  中国内地这一路（下一版；App Store 账户在内地：掌柜联网走阿里云的通义千问、不调手机上的 Apple 模型，帮助里有几段说法在那一路不对）：
//  · 随包另有一份 `Resources/AssistantHelpCN.json`（`build-help.py` 从 help-src 的 `z@cn` / `e@cn` / `kz@cn` / `ke@cn` 生成）：
//    几节里的几段换成内地的说法、再追加几个检索键；段里的 `{{CN_FILING}}` 读入时换成 `CNMainlandFiling.modelClause`（备案名称与备案号，没填 = 空串）。
//  · `bundledCN` = 基础那份套上这份覆盖（`applying`，纯函数）；`current` 按显示的这一区（`KeeperRegion.current`）取 `bundled` 或 `bundledCN`。
//    ⛔ 非内地时 `current` 返回的就是 `bundled` 那一个对象：基础产物、检索、打分、`toolSearch` / `toolResult` 一字未动。
//

import Foundation

/// 一段中英两写的字。
struct AssistantHelpText: Codable, Hashable, Sendable {
    var zh: String
    var en: String
    func text(_ lang: String) -> String { lang.hasPrefix("zh") ? zh : en }
}

/// 帮助里的一节。
struct AssistantHelpSection: Codable, Hashable, Sendable, Identifiable {

    /// 一段话。`label` 是段前的小标签（稿图 89：「一句话」「为什么这样」「哪些跟着走」「想改」）；第一段必须是能单独成立的一两句。
    struct Para: Codable, Hashable, Sendable {
        var label: AssistantHelpText?
        var body: AssistantHelpText
    }

    /// 稳定的 id（沿用清单的功能 id / 口径 id，例：`num.business_day_key`、`period.set_billing_day`）。
    var id: String
    /// 属于哪一块（receipts | query | budget | shops | rules | bills | bank | tax | warranty | currency | export | settings |
    /// widgets | shortcuts | rewards | keeper | removed；取值表 `AssistantHelpTools.areas`）。帮助页没有分组名时退回它。
    /// 第四轮 W5 起不再是 `help_search` 的参数（对方 H2）。
    var area: String
    var title: AssistantHelpText
    /// 正文。每段 ≤ 600 字；`help_search` 给整节（第四轮 W5），`help_get(part:)` 一次给一段。
    var paras: [Para]
    /// 适合带用户去的那一页（`show_page` 的取值，`AssistantPage.rawValue`）；没有 = nil。
    var page: String?
    /// v7 砍掉的功能。
    var removed: Bool
    /// 检索键：用户会怎么问（中文 / 英文各一组）。
    var keysZh: [String]
    var keysEn: [String]
    /// 相关的几节（id）。
    var related: [String]
    /// 分组名（帮助页页顶的「HELP · 收摊和日期」：稿图 89）。同一组的各节用同一个名字；旧数据 / 测试里手搓的节没有 = nil，
    /// 页面退回 `area`。读法见 `groupName(_:)`。
    var group: AssistantHelpText? = nil

    /// 页顶那一格的字（用户的语言）；没有分组 = nil。
    func groupName(_ lang: String) -> String? { group?.text(lang) }
}

/// `help_search` 的一条命中：`{id, title, text, page?, removed?, next_part?}`。
struct AssistantHelpHit: Hashable, Sendable {
    var id: String
    var title: String
    var text: String
    var page: String?
    var removed: Bool
    /// 合计放不下整节、只放了前几段：下一段的段号（从 1 起），`help_get(part:)` 取（第四轮 W5）。整节都在 = nil。
    var nextPart: Int? = nil

    var json: AssistantJSON {
        .compact([("id", .string(id)), ("title", .string(title)), ("text", .string(text)),
                  ("page", page.map(AssistantJSON.string)), ("removed", removed ? .bool(true) : nil),
                  ("next_part", nextPart.map { AssistantJSON.number(Double($0)) })])
    }
}

@MainActor
final class AssistantHelpIndex {

    static let resourceName = "AssistantHelp"

    /// `help_search` 单次返回的上限（字符，数的是 `AssistantJSON.renderedCount`）。第四轮 W5 从 1,500 放到 3,000（对方 H1：整节返回，
    /// 中文三节约 600 字、英文三节约 1,700 字；量过：打包的 134 节里整节最长的中文 548、英文 1,628 字符）。一步里所有工具返回合计
    /// ≤ 4,000（`AssistantLimits.maxToolResultCharsPerRound`）：一次 help_search 加一个 get_overview（≤ 800）放得下。
    /// `AssistantToolName.helpSearch.maxResultChars` 直接取这个数（合流时接的线），评测出口按它判超没超。
    /// 同一步并行两次 `help_search`、两次都接近上限时，第二次会被换成一行 `busy`（合计上限是硬的），模型下一步再查：多一轮，不丢东西。
    nonisolated static let searchCharLimit = 3_000
    /// 每一段的上限（契约 §2.13）。
    nonisolated static let paraCharLimit = 600
    /// 查询截到 80 字（模型常把整句话塞进来，截断比拒绝有用）；用户原话同样截。
    nonisolated static let queryCharLimit = 80

    /// 随 App 打包的那一份。
    static let bundled = AssistantHelpIndex(sections: AssistantHelpIndex.loadBundled())

    /// 中国内地这一路：基础那份套上 `AssistantHelpCN.json`（读不到 / 解析不了 = 空覆盖 = 与基础相同的内容）；备案那一句取 `CNMainlandFiling.modelClause`。
    static let bundledCN = AssistantHelpIndex(sections: AssistantHelpIndex.applying(
        AssistantHelpIndex.loadOverlayCN() ?? .empty, to: AssistantHelpIndex.loadBundled(),
        filingClause: { CNMainlandFiling.modelClause($0) }))

    /// 此刻该用哪一份：显示的这一区是内地 ⇒ `bundledCN`，不然就是 `bundled` 那一个对象。每次取都看一眼（区会变）。
    static var current: AssistantHelpIndex { KeeperRegion.current == .cn ? bundledCN : bundled }

    let sections: [AssistantHelpSection]
    private let byID: [String: AssistantHelpSection]
    private var engines: [String: Engine] = [:]

    init(sections: [AssistantHelpSection]) {
        self.sections = sections
        self.byID = Dictionary(sections.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// `AssistantHelp.json`：`{"version": 1, "sections": [AssistantHelpSection…]}`。读不到 / 解析不了 ⇒ 空。
    static func loadBundled() -> [AssistantHelpSection] {
        struct File: Codable { var version: Int; var sections: [AssistantHelpSection] }
        guard let url = Bundle(for: AssistantServices.self).url(forResource: resourceName, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return file.sections
    }

    // MARK: 中国内地这一路的覆盖

    static let overlayResourceName = "AssistantHelpCN"
    /// 覆盖段里的备案记号：读入时换成 `CNMainlandFiling.modelClause(该段的语言)`（号码空着 ⇒ 空串）。与 build-help.py 的 `CN_MARK` 相同。
    nonisolated static let filingMark = "{{CN_FILING}}"

    /// `AssistantHelpCN.json`：`{"version": 1, "overlays": {节 id: {"paras": {段号: {zh, en}}, "keysZh": […], "keysEn": […]}}}`。
    /// 段号是这一节里 `p:` 的先后（从 0 起，写成字符串）；用不到的格不写。
    struct Overlay: Codable, Hashable, Sendable {
        struct ParaOverride: Codable, Hashable, Sendable {
            var zh: String
            var en: String
        }
        struct SectionOverlay: Codable, Hashable, Sendable {
            var paras: [String: ParaOverride]?
            var keysZh: [String]?
            var keysEn: [String]?
        }
        var version: Int
        var overlays: [String: SectionOverlay]

        /// 什么都不换的覆盖。
        static let empty = Overlay(version: 1, overlays: [:])
    }

    /// 读 `AssistantHelpCN.json`；读不到 / 解析不了 ⇒ nil。
    static func loadOverlayCN() -> Overlay? {
        guard let url = Bundle(for: AssistantServices.self).url(forResource: overlayResourceName, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let overlay = try? JSONDecoder().decode(Overlay.self, from: data) else { return nil }
        return overlay
    }

    /// 把覆盖套到基础的节上（纯函数）：按节 id、段号换 `paras[i].body.zh / .en`（换之前把 `{{CN_FILING}}` 换成 `filingClause("zh-Hans")` / `filingClause("en")`），
    /// `keysZh` / `keysEn` 追加在原有检索键后面；覆盖没提到的节、段原样不动；覆盖里的节 id / 段号在基础里找不到 ⇒ 跳过这一条。
    static func applying(_ overlay: Overlay, to sections: [AssistantHelpSection],
                         filingClause: (String) -> String) -> [AssistantHelpSection] {
        let clauseZh = filingClause("zh-Hans"), clauseEn = filingClause("en")
        return sections.map { base -> AssistantHelpSection in
            guard let entry = overlay.overlays[base.id] else { return base }
            var section = base
            for (key, para) in entry.paras ?? [:] {
                guard let index = Int(key), section.paras.indices.contains(index) else { continue }
                section.paras[index].body = AssistantHelpText(
                    zh: para.zh.replacingOccurrences(of: filingMark, with: clauseZh),
                    en: para.en.replacingOccurrences(of: filingMark, with: clauseEn))
            }
            section.keysZh += entry.keysZh ?? []
            section.keysEn += entry.keysEn ?? []
            return section
        }
    }

    func section(_ id: String) -> AssistantHelpSection? { byID[id] }

    /// 某一种语言的索引里排前面的节（id；`limit` 1–3，超出就夹到这个范围；`tag` = "zh" / "en"）。`area` 给了就只在那一块里找。
    func rankedIDs(_ query: String, limit: Int, area: String? = nil, tag: String) -> [String] {
        let engine = engines[tag] ?? Engine(sections: sections, tag: tag)
        engines[tag] = engine
        return engine.search(query, limit: min(3, max(1, limit)), area: area)
    }

    /// 按问题找几节（`limit` 1–3，超出就夹到这个范围）。`area` 给了就只在那一块里找。找不到回空数组（助手照实说不知道，不编）。
    /// 索引和字都按 `lang`（手机语言）；每条的 `text` = 那一节的第一段（≤ 600 字）。单测和对拍用它；`help_search` 走 `toolSearch` + `toolResult`。
    func search(_ query: String, limit: Int = 1, area: String? = nil, lang: String) -> [AssistantHelpHit] {
        rankedIDs(query, limit: limit, area: area, tag: Self.languageTag(lang)).compactMap { id in
            guard let section = byID[id], let first = section.paras.first else { return nil }
            return AssistantHelpHit(id: section.id, title: section.title.text(lang), text: Self.clip(first.body.text(lang)),
                                    page: section.page, removed: section.removed)
        }
    }

    // MARK: help_search 那一层（第四轮 W5）

    /// `help_search` 的检索（与 build-help.py 的 `tool_search` 逐步对应）：
    /// · 不看 area（对方 H2）；模型的查询、用户这句原话各按**自己的文字**选中文 / 英文索引（H4 / 清单 A7），手机语言不参与；
    /// · 两路交替合并：模型的第一名、原话的第一名、模型的第二名……重复的只留一次，取前 `limit` 节（H3）；原话为空或与查询一样就只查一次；
    /// · 合并后第一名是「掌柜管不了的事」⇒ 只回它（与 `Engine.search` 同一条规矩）；不是第一名 ⇒ 拿掉（另一路碰巧撞上的）。
    func toolSearch(query: String, said: String, limit: Int) -> [String] {
        let limit = min(3, max(1, limit))
        let q = Self.clipQuery(query), s = Self.clipQuery(said)
        let model = q.isEmpty ? [] : rankedIDs(q, limit: limit, tag: Self.textTag(q))
        let own = (s.isEmpty || s == q) ? [] : rankedIDs(s, limit: limit, tag: Self.textTag(s))
        var merged: [String] = []
        for i in 0..<max(model.count, own.count) {
            for list in [model, own] where i < list.count && !merged.contains(list[i]) { merged.append(list[i]) }
        }
        if merged.first == Self.offTopicID { return [Self.offTopicID] }
        return Array(merged.filter { $0 != Self.offTopicID }.prefix(limit))
    }

    /// `help_search` 的返回（与 build-help.py 的 `tool_result` 逐步对应）：`{"hits": [{id, title, text, page?, removed?, next_part?}]}`。
    /// 每节给整节，字用 `lang` 那一种；按排名往里放，合计 ≤ `charLimit`：第一节一定放（整节放不下就从后往前去段，至少留第一段）；
    /// 后面的放不下整节就只放前几段、标 `next_part`，连第一段都放不下就停。
    func toolResult(_ ids: [String], lang: String, charLimit: Int = AssistantHelpIndex.searchCharLimit) -> AssistantJSON {
        var rows: [AssistantJSON] = []
        for id in ids {
            guard let section = byID[id], section.paras.isEmpty == false else { continue }
            var placed: [AssistantJSON]?
            for k in stride(from: section.paras.count, through: 1, by: -1) {
                let candidate = rows + [hit(section, lang: lang, paras: k).json]
                if AssistantJSON.object(["hits": .array(candidate)]).renderedCount <= charLimit || (rows.isEmpty && k == 1) {
                    placed = candidate
                    break
                }
            }
            guard let placed else { break }
            rows = placed
        }
        return .object(["hits": .array(rows)])
    }

    /// 一节的命中：前 `paras` 段（nil = 整节；各段截到 600 字、按顺序用换行连起来）；没放全就带 `next_part`。
    func hit(_ section: AssistantHelpSection, lang: String, paras: Int? = nil) -> AssistantHelpHit {
        let texts = section.paras.map { Self.clip($0.body.text(lang)) }
        let k = min(texts.count, max(1, paras ?? texts.count))
        return AssistantHelpHit(id: section.id, title: section.title.text(lang), text: texts.prefix(k).joined(separator: "\n"),
                                page: section.page, removed: section.removed, nextPart: k < texts.count ? k + 1 : nil)
    }

    /// 一节的第 `part` 段（从 1 起）：`(title, text ≤600 字, parts)`；没有这一节 / 这一段 ⇒ nil。
    func part(_ id: String, _ part: Int, lang: String) -> (title: String, text: String, parts: Int)? {
        guard let section = byID[id], part >= 1, part <= section.paras.count else { return nil }
        return (section.title.text(lang), Self.clip(section.paras[part - 1].body.text(lang)), section.paras.count)
    }

    static func languageTag(_ lang: String) -> String { lang.hasPrefix("zh") ? "zh" : "en" }

    /// 按文字选索引（第四轮 W5 · H4 / 清单 A7）：有中文字（与词元化同一个区间 U+4E00–U+9FFF）⇒ "zh"，不然 "en"。与 build-help.py 的 `text_lang` 相同。
    nonisolated static func textTag(_ text: String) -> String {
        text.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF } ? "zh" : "en"
    }

    /// 去掉首尾空白、截到 80 字。
    nonisolated static func clipQuery(_ text: String) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(queryCharLimit))
    }

    private static func clip(_ text: String) -> String {
        text.count <= paraCharLimit ? text : String(text.prefix(paraCharLimit))
    }
}

// MARK: - 检索（与 build-help.py 的 tokenize / HelpIndex 逐步对应）

extension AssistantHelpIndex {

    /// 中文问句套话 / 虚词：先整段换成空格再切（长的在前，同长按字典序；与 Python 的 `sorted(key=(-len, s))` 同序）。
    nonisolated static let zhStop: [String] = [
        "为什么", "怎么办", "怎么样", "怎么", "怎样", "如何", "能不能", "可不可以", "是不是", "有没有", "会不会", "可以",
        "是什么", "什么", "哪里", "哪儿", "在哪", "请问", "一下", "吗", "呢", "吧", "的", "了", "我", "你", "是", "在", "有",
        "会", "要", "能", "把", "被", "就", "都", "也", "和", "与", "或", "还", "这", "那", "个", "么", "啊", "呀", "嘛", "它",
        "他", "她", "不", "没", "别", "对", "给", "让", "想", "能否", "是否", "多少", "哪个", "哪些", "怎",
    ].sorted { a, b in
        let (la, lb) = (a.unicodeScalars.count, b.unicodeScalars.count)
        return la != lb ? la > lb : a.unicodeScalars.lexicographicallyPrecedes(b.unicodeScalars)
    }

    nonisolated static let enStop: Set<String> = Set("""
    a an the is are was were be been to of in on at for from and or my me i you it this that these those what how why
    when where which who do does did can could should would will with by as about if not no there their its your our we they them
    his her he she vs per am so than then also any some into out up
    """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init))

    /// 同义说法归一（词元化前先换）：中文按子串换，英文按整词换。⚠️ 与 build-help.py 的 `ZH_SYN` / `EN_SYN` 逐项相同。
    nonisolated static let zhSynonyms: [(String, String)] = [("分类", "店"), ("类别", "店"), ("定位", "位置"), ("流水", "小票"),
        ("billing day", "month start"), ("billing date", "month start"), ("billing period", "month"), ("billing cycle", "month")]
    nonisolated static let enSynonyms: [String: String] = [
        "category": "shop", "categories": "shops", "assistant": "keeper", "transaction": "receipt",
        "transactions": "receipts", "expense": "receipt", "expenses": "receipts", "entry": "receipt",
        "entries": "receipts", "quid": "pound",
    ]

    nonisolated static func stem(_ word: String) -> String {
        var w = word
        if w.count > 3 {
            if w.hasSuffix("ies") {
                w = String(w.dropLast(3)) + "y"
            } else if ["sses", "xes", "zes", "ches", "shes"].contains(where: { w.hasSuffix($0) }) {
                w = String(w.dropLast(2))
            } else if w.hasSuffix("s") && !["ss", "us", "is"].contains(where: { w.hasSuffix($0) }) {
                w = String(w.dropLast(1))
            }
        }
        if w.count > 5 && w.hasSuffix("ing") {
            w = String(w.dropLast(3))
        } else if w.count > 4 && w.hasSuffix("ed") {
            w = String(w.dropLast(2))
        }
        if w.count > 3 && w.hasSuffix("e") { w = String(w.dropLast(1)) }
        return w
    }

    /// 词元列表（可重复）：中文二元（单字落单留一元）、英文词（去停用词、去词尾）、数字串。
    nonisolated static func tokenize(_ text: String) -> [String] {
        var s = text.lowercased()
        for (old, new) in zhSynonyms { s = s.replacingOccurrences(of: old, with: new) }
        for stop in zhStop where s.contains(stop) { s = s.replacingOccurrences(of: stop, with: " ") }
        var tokens: [String] = []
        var run: [Character] = []
        var word = ""

        func flushRun() {
            if run.count == 1 {
                tokens.append(String(run[0]))
            } else if run.count >= 2 {
                for i in 0..<(run.count - 1) { tokens.append(String(run[i]) + String(run[i + 1])) }
            }
            run.removeAll()
        }
        func flushWord() {
            guard !word.isEmpty else { return }
            let w = enSynonyms[word] ?? word
            word = ""
            if enStop.contains(w) { return }
            if w.allSatisfy({ $0.isASCII && $0.isNumber }) {
                tokens.append(w)
            } else if w.count > 1 {
                tokens.append(stem(w))
            }
        }

        for scalar in s.unicodeScalars {
            let v = scalar.value
            if v >= 0x4E00 && v <= 0x9FFF {
                flushWord()
                run.append(Character(scalar))
            } else if (v >= 48 && v <= 57) || (v >= 97 && v <= 122) {
                flushRun()
                word.unicodeScalars.append(scalar)
            } else {
                flushRun()
                flushWord()
            }
        }
        flushRun()
        flushWord()
        return tokens
    }

    nonisolated static let weightKeys = 4.0, weightTitle = 2.5, weightBody = 1.0
    /// 总分下限 = 系数 × ln(1 + 节数)：130 节时约 8.0；节数少（单测里手搓的小数据）时下限跟着降。与 build-help.py 的 `MIN_SCORE_FACTOR` 相同。
    nonisolated static let minScoreFactor = 1.65
    /// 「掌柜管不了的事」那一节的 id：它排第一时只回它（见 `Engine.search` 末尾）。与 build-help.py 的 `OFF_TOPIC_ID` 相同。
    nonisolated static let offTopicID = "keeper.off_topic"

    nonisolated private static func saturate(_ x: Int) -> Double { 2.0 * Double(x) / (Double(x) + 1.0) }

    /// 某一种语言的索引。
    fileprivate struct Engine {
        struct Doc {
            let id: String
            let area: String
            let keys: [String: Int]
            let title: [String: Int]
            let body: [String: Int]
        }
        let docs: [Doc]
        let idf: [String: Double]
        let minScore: Double

        init(sections: [AssistantHelpSection], tag: String) {
            func counts(_ tokens: [String]) -> [String: Int] { tokens.reduce(into: [:]) { $0[$1, default: 0] += 1 } }
            var docs: [Doc] = []
            var df: [String: Int] = [:]
            for section in sections {
                let keyTexts = tag == "zh" ? section.keysZh : section.keysEn
                let keys = counts(keyTexts.flatMap { AssistantHelpIndex.tokenize($0) })
                let title = counts(AssistantHelpIndex.tokenize(tag == "zh" ? section.title.zh : section.title.en))
                let body = counts(section.paras.flatMap { AssistantHelpIndex.tokenize(tag == "zh" ? $0.body.zh : $0.body.en) })
                docs.append(Doc(id: section.id, area: section.area, keys: keys, title: title, body: body))
                for t in Set(keys.keys).union(title.keys).union(body.keys) { df[t, default: 0] += 1 }
            }
            let n = Double(docs.count)
            self.docs = docs
            self.idf = df.mapValues { log(1.0 + (n - Double($0) + 0.5) / (Double($0) + 0.5)) }
            self.minScore = AssistantHelpIndex.minScoreFactor * log(1.0 + n)
        }

        func search(_ query: String, limit: Int, area: String?) -> [String] {
            var queryTokens: [String] = []
            for t in AssistantHelpIndex.tokenize(query) where !queryTokens.contains(t) { queryTokens.append(t) }
            guard !queryTokens.isEmpty else { return [] }
            var scored: [(score: Double, id: String)] = []
            for doc in docs {
                if let area, doc.area != area { continue }
                var total = 0.0
                var hit = 0
                var strong = false
                for t in queryTokens {
                    guard let idf = idf[t] else { continue }
                    let fk = doc.keys[t] ?? 0, ft = doc.title[t] ?? 0, fb = doc.body[t] ?? 0
                    if fk == 0 && ft == 0 && fb == 0 { continue }
                    hit += 1
                    if fk > 0 || ft > 0 { strong = true }
                    total += idf * (AssistantHelpIndex.weightKeys * AssistantHelpIndex.saturate(fk)
                                    + AssistantHelpIndex.weightTitle * AssistantHelpIndex.saturate(ft)
                                    + AssistantHelpIndex.weightBody * AssistantHelpIndex.saturate(fb))
                }
                if hit == 0 || (!strong && hit < 2) { continue }
                total *= 0.4 + 0.6 * Double(hit) / Double(queryTokens.count)
                if total >= minScore { scored.append((total, doc.id)) }
            }
            scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.id < $1.id }
            // 「掌柜管不了的事」排第一 = 这句是闲聊 / 账本以外的事（天气、股价、订机票……）；别的节是碰巧撞了一个词
            // （「今天天气」撞上「今天」那一块），只回这一节，助手照它说帮不上（FX-D，R2-M2；与 build-help.py 的 OFF_TOPIC_ID 同一条）。
            if scored.first?.id == AssistantHelpIndex.offTopicID { return [AssistantHelpIndex.offTopicID] }
            return scored.prefix(limit).map(\.id)
        }
    }
}
