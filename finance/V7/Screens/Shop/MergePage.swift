//
//  MergePage.swift
//  finance · v7 U5 店 —— 30 合并
//
//  screens.html MERGE_PAGE：hdrBack(店, 合并) → merge（店招 MERGE · 要并进去的 → 店招 INTO · 并进这家 +「换一家」→ 33）
//   → rc（合并之后 · 可撤销：小票 · 这个月 · 额度 · 掌柜 · 招牌 · 目录 · 章）→ sk（合并在 20 条回执里，能撤销 …）
//   → btrow（取消 · ✓ 合并）。
//  「并进这家」默认 = `ShopsEngine.suggestedTarget`（共有商家最多的那家；稿图咖啡铺 → 吃饭铺）；掌柜带来的（`propose_shop(merge)`）
//  先取它点名的那家（`initialTarget`，第四轮 W3 · 清单 A4）。「换一家」开 33，选完 `router.consumeShopPick(for: .mergeInto(sourceShopID:))` 取回来。
//  确认 → `ShopsEngine.merge`（小票一张不丢搬过去、额度作废、规则改指向、源店关门；回执里能撤销）→ 回到 29。
//  稿图这颗「合并」是荧光黄（简报写橙色；合并能撤销、不是删，照稿图）。
//

import SwiftUI
import SwiftData

struct MergePage: View {
    let sourceID: UUID

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Query private var shops: [TransactionCategory]
    @Query(sort: \ChangeRecord.at, order: .reverse) private var history: [ChangeRecord]

    @State private var targetID: UUID?
    @State private var source: Sign?
    @State private var target: Sign?
    @State private var lines: [ShopConsequences.Line] = []
    @State private var error: String?
    @State private var chosen = false

    private struct Sign: Equatable { var name: String; var icon: String }

    init(sourceID: UUID) { self.sourceID = sourceID }

    var body: some View {
        let token = ShopChangeToken(shops: shops, history: history)
        STPage(full: true) {
            STBackHeader(back: ShopNav.backLabel(router: router, for: .merge(sourceID), fallback: L("店", "Shops"), context: context),
                         title: L("合并", "Merge"), onBack: { router.pop() })
            if let s = source {
                STMergeRow {
                    STShopSign(icon: s.icon, name: s.name, small: L("MERGE · 要并进去的", "MERGE · FROM"))
                    STMergeArrow()
                    if let t = target {
                        STShopSign(icon: t.icon, name: t.name, small: L("INTO · 并进这家", "INTO · THIS SHOP"))
                    }
                    Button(action: change) { STTag(L("换一家", "change"), style: .ghost) }
                        .buttonStyle(STPressStyle())
                        .stTouchTarget()
                }
                if target != nil {
                    STReceipt(head: L("合并之后", "AFTER MERGING"), headR: L("可撤销", "UNDOABLE"),
                              lines: lines.map { ($0.key, $0.value) })
                } else {
                    STNote(L("街上没有别的店可以并进去。", "There's no other shop to merge into."))
                }
                STKeeperBubble(L("合并在 20 条回执里，能撤销。想分开随时再开一家\(ShopCopy.pu(s.name))，之后的小票再往那儿记。",
                                 "Merging sits in the last 20 history items and can be undone. To split again, open a new \(s.name) shop and log there from then on."))
                if let error {
                    STNote(error, color: ST.Color.orange)
                }
                STButtonRow {
                    STButton(L("取消", "Cancel"), style: .paper, small: true, expand: true) { router.pop() }
                    STButton(L("合并", "Merge"), icon: "check", style: target == nil ? .dim : .lime, small: true, expand: true) { merge() }
                }
            }
        }
        .task(id: token) { reload() }
        .onChange(of: targetID) { _, _ in reload() }
        .onChange(of: router.shopPick) { _, _ in
            if let id = router.consumeShopPick(for: .mergeInto(sourceShopID: sourceID)) {
                chosen = true
                targetID = id
            }
        }
    }

    private func change() {
        let purpose = STShopPickPurpose.mergeInto(sourceShopID: sourceID)
        ShopPickContext.preselect(targetID, for: purpose)
        router.present(.pickShop(purpose))
    }

    private func reload() {
        guard let s = ShopsEngine.shop(id: sourceID, context: context) else { source = nil; return }
        source = Sign(name: ShopCopy.name(s), icon: s.iconName)
        if !chosen, targetID == nil {
            targetID = MergePage.initialTarget(for: s, context: context)
        }
        guard let id = targetID, let t = ShopsEngine.shop(id: id, context: context), !t.isClosed, t.id != s.id else {
            target = nil
            lines = []
            return
        }
        target = Sign(name: ShopCopy.name(t), icon: t.iconName)
        lines = ShopConsequences.forMerge(s, into: t, context: context)
    }

    /// 「并进这家」一打开先选哪一家：掌柜带来的那家（`propose_shop(merge)` 的 `into`，经 `AssistantPagePrefill.takeMerge` 取一次即清；
    /// 那家已经关了 / 就是它自己时不用）→ 稿图夹具的 `ShopMockupState.mergeTarget` → App 推荐的 `suggestedTarget`。
    /// 第四轮 W3（审查清单 A4）：原来只有后两样，掌柜说「把咖啡并进订阅」、去处条写「咖啡 → 订阅」，页上预选的却是吃饭铺。
    /// 不是掌柜带来的（槽里没有这家源店的条）= 原来那两样，一个字没变。
    static func initialTarget(for source: TransactionCategory, context: ModelContext) -> UUID? {
        if let id = AssistantPagePrefill.takeMerge(sourceShopID: source.id),
           let target = ShopsEngine.shop(id: id, context: context), !target.isClosed, target.id != source.id {
            return id
        }
        return ShopMockupState.mergeTarget ?? ShopsEngine.suggestedTarget(for: source, context: context)?.id
    }

    private func merge() {
        guard let s = ShopsEngine.shop(id: sourceID, context: context),
              let id = targetID, let t = ShopsEngine.shop(id: id, context: context) else { return }
        do {
            try ShopsEngine.merge(s, into: t, context: context)
            ShopMockupState.mergeTarget = nil
            router.pop()
        } catch ShopsEngine.ShopError.targetClosed {
            error = L("\(ShopCopy.pu(t))已经关了，换一家", "\(ShopCopy.name(t)) is closed, pick another")
        } catch ShopsEngine.ShopError.sameShop {
            error = L("不能并进它自己，换一家", "It can't merge into itself, pick another")
        } catch {
            self.error = LedgerWriteGate.failureLine(otherwise: L("出票口卡纸了，再来一次", "The printer jammed, try again"))
        }
    }
}
