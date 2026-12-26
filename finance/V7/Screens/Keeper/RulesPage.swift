//
//  RulesPage.swift
//  finance · v7 屏幕组 U6 —— 57 掌柜的规则（`.rules`：商家 → 店，掌柜学的和你定的都在这儿，按店分组；换店、删、加一条）
//
//  screens.html 57-rules（RULES_PAGE）的组装顺序：
//    hdrBack（‹ 设置 · 掌柜的规则 · ＋）→ blk（RULES · 商家 → 店 · 23 条 · 23 · 条 · 9 家店 / 掌柜学的 17 · 你定的 6 ·
//    没规则的商家掌柜按名字猜，猜错了你换店它就学 · 合并店，规则跟着搬）→ search（搜商家）
//    → sec（咖啡铺 · 3 条）+ list（li.cmp：商家 · 掌柜学的 / 你定的 · 哪天 · 用过几次 · 右边「换店」「删」）→ sec（吃饭铺 · 3 条）+ list
//    → sec（其他 5 家店 · 还有 17 条 · 往下翻）→ dock（＋ 加一条 · 商家 → 店）。
//  数据全走 E5：`RulesEngine.groups`（店的顺序 = 默认的街：咖啡 · 吃饭 · 日用 …；组内掌柜学的在前、各按用过几次）、`search`。
//  判定：
//  · 「N 家店」= 规则指向几家店（夹具 7 家：咖啡 吃饭 + 其他 5 家，和同一屏的「其他 5 家店」一致；稿图写 9 是写错了，U6-NOTES ④）。
//  · 先摊开头两家店（稿图），其余收在「其他 N 家店 · 还有 M 条 · 往下翻」那一节，点它展开；搜商家时全部摊开、只列命中的。
//  · 一行的「换店」「删」都开 59（稿里两个标签都 data-go 59：删也要在 59 底下按橙字才删，⛔ 不在列表上一点就删）；点整行同样开 59。
//    59 是盖在这一页上的弹层（`RuleEditSheet`），不 push（稿图 59 的底下就是暗下去的 57）。
//  · 小字「掌柜学的 · 08.03 · 用过 41 次」：哪天 = 规则建的那天（夹具里每条都有；稿里 Wagamama / 楼下面馆那两行没写日子、
//    Pret 那行写的是当时那句话 —— 规则表里没存那句话，一律写日子，U6-NOTES ④）。
//

import SwiftUI
import SwiftData

// MARK: - 纯逻辑

enum RulesModel {

    /// 先摊开几家店（稿图 57：咖啡铺、吃饭铺）。
    static let expandedGroups = 2

    struct Header: Equatable {
        var k: String
        var tag: String
        var big: String
        var side: String
        var capL: String
        var capR: String
    }

    /// 黑块：一共几条、指向几家店、掌柜学的 / 你定的各几条。
    static func header(total: Int, shops: Int, learned: Int, mine: Int, lang: String) -> Header {
        Header(k: L("RULES · 商家 → 店", "RULES · PLACE → SHOP", lang),
               tag: L("\(total) 条", "\(total)", lang),
               big: "\(total)",
               side: L("条 · \(shops) 家店", "rules · \(shops) shops", lang) + "\n"
                   + L("掌柜学的 \(learned) · 你定的 \(mine)", "learned \(learned) · set by you \(mine)", lang),
               capL: L("没规则的商家掌柜按名字猜，猜错了你换店它就学", "No rule? The Keeper guesses from the name; move it and it learns", lang),
               capR: L("合并店，规则跟着搬", "merge shops, rules move too", lang))
    }

    /// 一组的标题：「咖啡铺」/ "Coffee shop"（词典「咖啡铺」→ Coffee shop）。规则指向的店不在了就印规则里写的名字。
    static func groupTitle(_ group: RulesEngine.RuleGroup, lang: String) -> String {
        let name = group.shop.map { ShopNaming.displayName($0, lang: lang) }
            ?? ShopNaming.displayName(canonical: group.shopName, lang: lang)
        return L(zh: RulesCopy.withPu(name), en: "\(name) shop", lang)
    }

    /// 「3 条」/ "3"（词典「# 条」→ #）。
    static func count(_ n: Int, lang: String) -> String { L("\(n) 条", "\(n)", lang) }

    /// 一行的小字：「掌柜学的 · 08.03 · 用过 41 次」/ "learned · 08.03 · used 41 times"。
    static func ruleSub(_ rule: CategoryRule, lang: String) -> String {
        "\(RuleEditModel.origin(rule.isUserDefined, lang)) · \(KeeperFormat.monthDay(rule.createdAt)) · \(RuleEditModel.used(rule.hitCount, lang))"
    }

    /// 收起来的那一节：「其他 5 家店」+「还有 17 条 · 往下翻」。
    static func collapsedHeader(_ hidden: [RulesEngine.RuleGroup], lang: String) -> (title: String, right: String) {
        let n = hidden.reduce(0) { $0 + $1.rules.count }
        return (L("其他 \(hidden.count) 家店", "\(hidden.count) other shops", lang),
                L("还有 \(n) 条 · 往下翻", "\(n) more · scroll", lang))
    }

    /// 搜商家：在分好的组里只留命中的规则（空的组不要）。空串 = 原样。
    static func filtered(_ groups: [RulesEngine.RuleGroup], hits: [CategoryRule]?) -> [RulesEngine.RuleGroup] {
        guard let hits else { return groups }
        let ids = Set(hits.map(\.id))
        return groups.compactMap { g in
            let rules = g.rules.filter { ids.contains($0.id) }
            return rules.isEmpty ? nil : RulesEngine.RuleGroup(shopName: g.shopName, shop: g.shop, rules: rules)
        }
    }
}

// MARK: - 页面

/// 57 掌柜的规则。`editing` 给了就一进来就把那一条的 59 弹层打开（`.rule(id)` 路由用）。
struct RulesPage: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    /// 弹层开着的是哪一条（nil = 没开）。
    @State private var editing: RuleEditTarget?
    /// 最近开过的那一条：关的时候 `editing` 已经是 nil，弹层滑下去那 220ms 还得画它（同壳的 `lastSheet`）。
    @State private var lastEditing: RuleEditTarget?
    @State private var query = ""
    @State private var showAll = false
    @State private var dataVersion = 0
    @State private var opened = false
    private let initialRuleID: UUID?

    /// 页面还能不能往下滑（底钮底托要不要画上沿渐隐，`STDock(fades:)`）。
    @State private var scrollsDown = false

    init(editing ruleID: UUID? = nil) { self.initialRuleID = ruleID }

    var body: some View {
        let _ = dataVersion
        let lang = AppLanguage.current
        let all = RulesEngine.groups(context: context)
        let rules = all.flatMap(\.rules)
        let mine = rules.filter(\.isUserDefined).count
        let h = RulesModel.header(total: rules.count, shops: all.count, learned: rules.count - mine, mine: mine, lang: lang)
        let searching = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let groups = RulesModel.filtered(all, hits: searching ? RulesEngine.search(query, context: context) : nil)
        let collapse = !searching && !showAll && groups.count > RulesModel.expandedGroups + 1
        let shown = collapse ? Array(groups.prefix(RulesModel.expandedGroups)) : groups
        let hidden = collapse ? Array(groups.dropFirst(RulesModel.expandedGroups)) : []
        ZStack(alignment: .bottom) {
            STPage(full: true) {
                STBackHeader(back: KeeperFormat.backLabel(path: router.path, channel: router.backLabelChannel, lang: lang),
                             title: L("掌柜的规则", "Keeper's rules", lang), tool: "plus",
                             onBack: { router.pop() }, onTool: { editing = .new })
                STBlackBlock(k: h.k, big: h.big, side: h.side, capL: STStripPart(h.capL), capR: STStripPart(h.capR)) {
                    STTag(h.tag, style: .ghost)
                }
                STSearchBar(text: $query, placeholder: L("搜商家", "Search places", lang))
                ForEach(shown, id: \.shopName) { group in
                    RuleGroupView(group: group) { editing = .rule($0.id) }
                }
                if !hidden.isEmpty {
                    let c = RulesModel.collapsedHeader(hidden, lang: lang)
                    STSectionHeader(c.title, right: c.right, onTapRight: { showAll = true })
                        .contentShape(Rectangle())
                        .onTapGesture { showAll = true }
                        .stMargin(top: 20, bottom: 8)
                }
                if searching && groups.isEmpty {
                    STNote(L("没有这个商家的规则。按 ＋ 加一条。", "No rule for that place. Tap + to add one.", lang))
                }
                // 底下留出 dock 的高（.dock：钮 54 + 离底 30，Duo 24，读 `stPane.dockBottom`）
                STDockTail()
            }
            .stScrollsDown($scrollsDown)
            STDock(fades: scrollsDown) {
                STButton(L("加一条 · 商家 → 店", "Add a rule · place → shop", lang), icon: "plus", style: .lime, expand: true) {
                    editing = .new
                }
            }
            .ignoresSafeArea(.container, edges: .bottom)
            STSheetHost(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
                if let target = editing ?? lastEditing {
                    RuleEditSheet(ruleID: target.ruleID, onClose: { editing = nil })
                        .id(target)
                }
            }
            // Duo 上宿主要铺到条那一列（暗幕连条一起压暗），面板由 `STSheetHost` 自己让开条宽一次（契约 §4）；D4 实测导航栈里的页拿到的是窗口的真安全区
            // （竖条那一边 84），宿主不横向忽略的话框已经被让掉 84、面板再让 84 就多让一份（D5-NOTES ⑥-5，写法同 `NewShopPage` 的两个宿主）。
            // 只横向、只 container：手机竖屏横向安全区是 0，这一句不起作用。
            .ignoresSafeArea(.container, edges: .horizontal)
        }
        .onChange(of: editing) { _, now in if let now { lastEditing = now } }
        .onKeeperDataChange { dataVersion &+= 1 }
        .onAppear {
            guard !opened else { return }
            opened = true
            if let id = initialRuleID, RulesEngine.rule(id: id, context: context) != nil { editing = .rule(id) }
            if KeeperMockupState.openNewRule {
                KeeperMockupState.openNewRule = false
                editing = .new
            }
        }
    }
}

/// 59 弹层开着的是哪一条。
enum RuleEditTarget: Hashable {
    case new
    case rule(UUID)

    var ruleID: UUID? {
        if case .rule(let id) = self { return id }
        return nil
    }
}

/// 一家店的规则：节标题（咖啡铺 · 3 条）+ 一张 li.cmp 列表。body 是两块，直接摊进页面的 STFlow。
struct RuleGroupView: View {
    let group: RulesEngine.RuleGroup
    var onEdit: (CategoryRule) -> Void

    var body: some View {
        let lang = AppLanguage.current
        STSectionHeader(RulesModel.groupTitle(group, lang: lang), right: RulesModel.count(group.rules.count, lang: lang))
        STList {
            ForEach(group.rules, id: \.id) { rule in
                STListRow(label: rule.merchantKeyword, small: RulesModel.ruleSub(rule, lang: lang),
                          acts: [STListAct(L("换店", "move", lang)) { onEdit(rule) },
                                 STListAct(L("删", "delete", lang)) { onEdit(rule) }],
                          cmp: true, onTap: { onEdit(rule) })
            }
        }
    }
}

/// `.rule(UUID)`：57 + 这一条的 59 弹层已经打开（契约把 59 列成路由，稿图是弹层；见 RuleEditSheet 文件头）。
struct RulePage: View {
    let ruleID: UUID
    init(_ ruleID: UUID) { self.ruleID = ruleID }
    var body: some View { RulesPage(editing: ruleID) }
}
