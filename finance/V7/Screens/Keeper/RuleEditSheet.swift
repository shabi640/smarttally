//
//  RuleEditSheet.swift
//  finance · v7 屏幕组 U6 —— 59 改一条规则（57 上的弹层）：「Pret」记到哪家店；过去的小票要不要也搬过去；删这条
//
//  screens.html 59-rule-edit：sheet({ title: '「Pret」记到哪家店？', sub: '现在 → 咖啡铺 · 你定的 · 用过 9 次',
//    body: pick([咖啡 现在这家 · 9 张 Pret ✓, 吃饭 12 次 · £388, 日用 8 次 · £226]) + list([过去 9 张 Pret 也搬过去 ·
//    不搬就只管以后的 · 搬了 20 条回执里能撤销（关）]), btns: 取消 / ✓ 就这家, foot: 橙色「删这条规则 · 以后 Pret 掌柜重新猜」})。
//  ＋（57 页眉 / 底下「加一条 · 商家 → 店」）= 空的 59：多一格 PLACE 填商家，选店栏没有「现在这家」。
//
//  判定：
//  · 选店栏：现在这家在最前（选中），其余开着的店按本月花得多的在前，固定账单的店（房子 / 订阅）排后面 —— 稿图三行
//    「咖啡 现在这家 / 吃饭 £388 / 日用 £226」正好是这个次序（出行 15 次但只花 £88，排在后面；房子 £1,200 是固定账单）。
//    规则也能指向固定账单的店（夹具：房租 → 房子），所以它们也列，只是靠后；超出三行在框里滚（`KeeperShopList`）。
//  · 开关上的数 = 选中的店定下来之后真会搬几张（E5 `historyPreview(merchant:to:)`）；一张都没有就灰着、说没有要搬的。
//  · 「就这家」= `RulesEngine.set(…, userDefined: true, moveHistory:)`（你定的、可撤销）；店没换、也不搬 = 什么都不写直接关。
//  · 底下橙字 = `RulesEngine.delete`（可撤销；稿里是橙色小字，按一下就删，后悔了去回执撤销）。
//  题 400（所有者选 A，设计 D2 第 8 条）：「取消 / 就这家」进 `STBottomSheet` 的钮行（`buttons:`）、底下橙字进 `footParts:`，一起钉在弹层底（同 32 改名）；
//  键盘起来时钮行落在键盘顶上（原来在中段最下面，键盘一起来就被盖住）。没键盘时（402 放得下）一个像素不变。
//  ⚠️ 契约把 59 列成 `STRoute.rule(UUID)`（push 页），稿图是弹层：这张弹层由 57 页自己盖上（`RulesPage`），
//     `.rule(id)` 路由开的是「57 + 这条的弹层已经打开」（`RulePage`）。总控若给 `STSheet` 加一档，这个视图可以直接挂（U6-NOTES ②）。
//

import SwiftUI
import SwiftData

// MARK: - 纯逻辑

enum RuleEditModel {

    /// 选店栏的一家。
    struct Candidate: Equatable {
        var id: UUID
        var name: String
        var icon: String
        var visits: Int
        var total: Double
        var isFixed: Bool
        var sortOrder: Int
    }

    /// 选店栏的次序：现在这家 → 不是固定账单的店按本月花得多的在前（同额按街上的顺序）→ 固定账单的店。
    static func ordered(_ shops: [Candidate], current: UUID?) -> [Candidate] {
        let head = shops.filter { $0.id == current }
        let rest = shops.filter { $0.id != current }.sorted { a, b in
            if a.isFixed != b.isFixed { return !a.isFixed }
            if a.total != b.total { return a.total > b.total }
            return a.sortOrder < b.sortOrder
        }
        return head + rest
    }

    /// 弹层标题：「「Pret」记到哪家店？」/ 加一条的「加一条 · 商家 → 店」。
    static func title(merchant: String?, lang: String) -> String {
        guard let merchant, !merchant.isEmpty else { return L("加一条 · 商家 → 店", "Add a rule · place → shop", lang) }
        return L("「\(merchant)」记到哪家店？", "File \"\(merchant)\" under which shop?", lang)
    }

    /// 弹层小字：「现在 → 咖啡铺 · 你定的 · 用过 9 次」（英文店名不带 shop：「Now → Coffee · set by you · used 9 times」）。
    static func sub(shopName: String?, userDefined: Bool, hits: Int, lang: String) -> String {
        guard let shopName else { return L("以后这个商家掌柜直接带你去这家店 · 你定的", "The Keeper takes this place straight to that shop · set by you", lang) }
        let shop = L(zh: RulesCopy.withPu(shopName), en: shopName, lang)
        return L("现在 → \(shop) · \(origin(userDefined, lang)) · \(used(hits, lang))",
                 "Now → \(shop) · \(origin(userDefined, lang)) · \(used(hits, lang))", lang)
    }

    /// 选店那一行的小字：现在这家「现在这家 · 9 张 Pret」；其余「12 次 · £388」/「本月还没来过」。
    static func pickSub(isCurrent: Bool, merchant: String, merchantCount: Int, visits: Int, total: Double,
                        currency: String, lang: String) -> String {
        if isCurrent {
            return L("现在这家 · \(merchantCount) 张 \(merchant)",
                     merchantCount == 1 ? "current · 1 \(merchant) receipt" : "current · \(merchantCount) \(merchant) receipts", lang)
        }
        guard visits > 0 else { return L("本月还没来过", "not yet this month", lang) }
        return L("\(visits) 次 · \(KeeperFormat.whole(total, currency))",
                 "\(KeeperCopy.visits(visits, "en")) · \(KeeperFormat.whole(total, currency))", lang)
    }

    /// 开关那一行：搬得动几张。
    static func toggle(count: Int, merchant: String, lang: String) -> (label: String, small: String) {
        let small = L("不搬就只管以后的 · 搬了 \(HistoryModel.limit) 条回执里能撤销",
                      "Off = future only · on = undoable from the last \(HistoryModel.limit) history items", lang)
        guard !merchant.isEmpty else {
            return (L("过去的小票也搬过去", "Move past receipts too", lang), small)
        }
        guard count > 0 else {
            return (L("过去没有要搬的 \(merchant)", "No past \(merchant) receipts to move", lang), small)
        }
        return (L("过去 \(count) 张 \(merchant) 也搬过去", "Move the \(count) past \(merchant) receipts too", lang), small)
    }

    /// 底下的橙字。
    static func deleteLine(merchant: String, lang: String) -> String {
        L("删这条规则 · 以后 \(merchant) 掌柜重新猜", "Delete this rule · the Keeper guesses \(merchant) again", lang)
    }

    static func origin(_ userDefined: Bool, _ lang: String) -> String {
        userDefined ? L("你定的", "set by you", lang) : L("掌柜学的", "learned", lang)
    }

    /// 「用过 41 次」/ "used 41 times"；没用过「还没用过」。
    static func used(_ hits: Int, _ lang: String) -> String {
        if hits <= 0 { return L("还没用过", "not used yet", lang) }
        return L("用过 \(hits) 次", hits == 1 ? "used once" : "used \(hits) times", lang)
    }

    /// 选店栏的数据：街上开着的店（StreetEngine 的本月次数 / 金额 / 固定账单标）+ 规则指着的那家（关掉了也列在最前，可以换走）。
    static func candidates(current: TransactionCategory?, context: ModelContext,
                           lang: String = AppLanguage.current) -> [Candidate] {
        let home = StreetSettings.homeCurrency
        var list = StreetEngine.shops(currency: home, context: context).map { tile in
            Candidate(id: tile.category.shopID, name: ShopNaming.displayName(tile.category, lang: lang), icon: tile.category.iconName,
                      visits: tile.visits, total: tile.monthTotal, isFixed: tile.isFixed, sortOrder: tile.category.sortOrder)
        }
        if let current, !list.contains(where: { $0.id == current.shopID }) {
            list.insert(Candidate(id: current.shopID, name: ShopNaming.displayName(current, lang: lang), icon: current.iconName,
                                  visits: 0, total: 0, isFixed: false, sortOrder: current.sortOrder), at: 0)
        }
        return ordered(list, current: current?.shopID)
    }
}

// MARK: - 弹层

/// 59 改一条规则 / 加一条（`ruleID == nil`）。`onClose`：57 页自己盖的弹层传「收起」；挂到壳的弹层宿主时传 `router.dismissSheet`。
struct RuleEditSheet: View {
    let ruleID: UUID?
    var onClose: () -> Void

    @Environment(\.modelContext) private var context
    @State private var merchantText = ""
    @State private var selectedID: String?
    @State private var moveHistory = false
    @State private var failure: String?
    @State private var started = false

    init(ruleID: UUID?, onClose: @escaping () -> Void) {
        self.ruleID = ruleID; self.onClose = onClose
    }

    var body: some View {
        let lang = AppLanguage.current
        let rule = ruleID.flatMap { RulesEngine.rule(id: $0, context: context) }
        let current = rule.flatMap { ShopNaming.resolve($0.category, context: context) }
        let merchant = rule?.merchantKeyword ?? merchantText.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates = RuleEditModel.candidates(current: current, context: context, lang: lang)
        let selected = candidates.first { $0.id.uuidString == selectedID }
        let selectedShop = selected.flatMap { c in ShopsEngine.shop(id: c.id, context: context) }
        let moveCount = (selectedShop.map { merchant.isEmpty ? 0 : RulesEngine.historyPreview(merchant: merchant, to: $0, context: context).count }) ?? 0
        let toggle = RuleEditModel.toggle(count: moveCount, merchant: merchant, lang: lang)
        let currentCount = current.map { RulesEngine.receiptCount(merchant: merchant, inShop: $0, context: context) } ?? 0
        let items = candidates.map { c in
            STShopPickItem(icon: c.icon, name: c.name,
                           sub: RuleEditModel.pickSub(isCurrent: c.id == current?.shopID, merchant: merchant,
                                                      merchantCount: currentCount, visits: c.visits, total: c.total,
                                                      currency: StreetSettings.homeCurrency, lang: lang),
                           id: c.id.uuidString)
        }
        STBottomSheet(title: RuleEditModel.title(merchant: rule?.merchantKeyword, lang: lang),
                      sub: RuleEditModel.sub(shopName: current.map { ShopNaming.displayName($0, lang: lang) },
                                             userDefined: rule?.isUserDefined ?? true, hits: rule?.hitCount ?? 0, lang: lang),
                      footParts: deleteFoot(rule, lang: lang)) {
            if rule == nil {
                STFields {
                    STField(k: "PLACE", text: $merchantText, placeholder: L("商家，比如 Gail's", "A place, e.g. Gail's", lang)) { EmptyView() }
                }
            }
            KeeperShopList(items: items, selected: selectedID) { selectedID = $0.id }
            STList {
                STListRow(label: toggle.label, small: toggle.small, toggle: $moveHistory)
                    .disabled(moveCount == 0)
                    .opacity(moveCount == 0 ? 0.55 : 1)
            }
            if let failure {
                STNote(failure, color: ST.Color.orange)
            }
        } buttons: {
            // 取消 / 就这家钉在弹层底（题 400 A，同 32 改名）：键盘起来时落在键盘顶上，不用先收键盘
            STButton(L("取消", "Cancel", lang), style: .paper, small: true, expand: true) { onClose() }
            STButton(L("就这家", "This one", lang), icon: "check", style: .lime, small: true, expand: true) {
                save(rule: rule, current: current, merchant: merchant, target: selectedShop, moveCount: moveCount)
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            selectedID = current?.shopID.uuidString
        }
        .onChange(of: merchantText) { _, text in
            // 加一条：边打边猜店（`guess` 只看不算命中次数）；用户自己点过店就不再改。
            guard rule == nil, selectedID == nil || guessedID == selectedID else { return }
            let guess = RulesEngine.guess(merchant: text, context: context)
            guessedID = guess?.shopID.uuidString
            selectedID = guessedID
        }
        .onChange(of: selectedID) { _, _ in moveHistory = false }
    }

    @State private var guessedID: String?

    /// 底下那行橙字「删这条规则 · 以后 Pret 掌柜重新猜」：有规则才有（加一条没有），按一下就删；和钮行一起钉在弹层底（题 400 A，`STBottomSheet(footParts:)`）。
    private func deleteFoot(_ rule: CategoryRule?, lang: String) -> [STSheetFootPart] {
        guard let rule else { return [] }
        return [STSheetFootPart(id: "delete", text: RuleEditModel.deleteLine(merchant: rule.merchantKeyword, lang: lang), orange: true, wraps: true) { delete(rule) }]
    }

    private func save(rule: CategoryRule?, current: TransactionCategory?, merchant: String,
                      target: TransactionCategory?, moveCount: Int) {
        guard let target, !merchant.isEmpty else {
            failure = merchant.isEmpty ? L("先写商家。", "Type the place first.") : L("先选一家店。", "Pick a shop first.")
            return
        }
        // 店没换、也不搬：什么都不写（免得「就这家」平白多一条回执）。
        if let current, current.shopID == target.shopID, !(moveHistory && moveCount > 0) {
            onClose()
            return
        }
        do {
            try RulesEngine.set(merchant: merchant, shop: target, userDefined: true,
                                moveHistory: moveHistory && moveCount > 0, context: context)
            onClose()
        } catch RulesEngine.RuleError.unchanged {
            onClose()
        } catch {
            failure = RuleEditCopy.failure(error)
        }
    }

    private func delete(_ rule: CategoryRule) {
        do {
            try RulesEngine.delete(rule, context: context)
            onClose()
        } catch {
            failure = RuleEditCopy.failure(error)
        }
    }
}

enum RuleEditCopy {
    static func failure(_ error: Error) -> String {
        switch error as? RulesEngine.RuleError {
        case .emptyMerchant?: return L("先写商家。", "Type the place first.")
        case .unknownShop?: return L("那家店找不到了。", "That shop can't be found.")
        case .userRuleExists?: return L("这个商家已经有一条你定的规则。", "You already set a rule for this place.")
        case .unchanged?: return L("没有要改的。", "Nothing to change.")
        case nil: return LedgerWriteGate.failureLine(otherwise: L("没改成，规则没动。", "That didn't go through; the rule is unchanged."))
        }
    }
}
