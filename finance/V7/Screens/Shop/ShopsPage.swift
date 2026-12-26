//
//  ShopsPage.swift
//  finance · v7 U5 店 —— 29 店的管理 + 36 拖着排（同一页的拖动状态）
//
//  screens.html `shopsPage(lift)`：hdrBack(设置, 店, plus) → pnote（SHOPS · N 家 / 拖着排时换成 REORDER）→ list：
//   一家一行「名字 + 本月几次多少 / 额度 / 来源」+ 三个小动作（改名 → 32 · 合并 → 30 · 关店 → 34）+ 右端拖手；
//   钱庄一行（借还 · AA · 报销 · 不能关）→ sec(关掉的店) → list（off 行 + 「再开」）→ note。
//  36 拖着排：按住拖手（0.25 秒）那一行提起来跟着手指走（`.li.lift`：荧光黄、黑边、斜 1.2°、黑影），
//   要放的地方是一道虚线框（`.li.hole`）；松手 `ShopsEngine.reorder`（可撤销，街上的顺序跟着变）。
//   读屏：每一行有「往前挪 / 往后挪」两个动作（拖不了的人也能排）。
//  钱庄那一行的「改名」和拖手只画不接：钱庄不是店、没有改名的引擎（E2-NOTES ⑥），也永远在街尾（UI-SPEC §3.12）。
//

import SwiftUI
import SwiftData

struct ShopsPage: View {

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.stEnglish) private var en
    @Environment(\.stTight) private var tight
    @Environment(\.stPane) private var pane
    @Query private var shops: [TransactionCategory]
    @Query(sort: \ChangeRecord.at, order: .reverse) private var history: [ChangeRecord]

    @State private var model: ShopsPageModel?
    /// 36 的静止样子（实拍）：提起的那家 + 虚线落点在第几个。
    @State private var preview: (lifted: UUID, hole: Int)?
    /// 正在拖的那家（拖的时候纸条换成 REORDER、页面不滚）。
    @State private var dragging: UUID?

    var body: some View {
        let token = ShopChangeToken(shops: shops, history: history)
        STPage(full: true) {
            STBackHeader(back: ShopNav.backLabel(router: router, for: .shops, fallback: L("设置", "Settings"), context: context),
                         title: L("店", "Shops"), tool: "plus",
                         onBack: { router.pop() }, onTool: { router.push(.newShop) })
            note
            if let m = model {
                openList(m)
                if !m.closed.isEmpty {
                    STSectionHeader(L("关掉的店", "Closed shops"),
                                    right: L("\(m.closed.count) 家", m.closed.count == 1 ? "1 shop" : "\(m.closed.count) shops"))
                    STList {
                        ForEach(m.closed) { closedRow($0) }
                    }
                }
                STNote(L("右上「＋」开新店。拖着排的顺序就是街上的顺序；钱庄永远在街尾。",
                         "\"+\" top right opens a new shop. The order here is the order on the street; the Bank is always at the end."))
            }
        }
        .scrollDisabled(dragging != nil)
        .task(id: token) {
            model = ShopsPageModel.load(context: context)
            if let p = ShopMockupState.reorderPreview { preview = p }
        }
    }

    // MARK: - 纸条

    private var reordering: Bool { dragging != nil || preview != nil }

    @ViewBuilder private var note: some View {
        if reordering {
            STPaperNote(small: L("REORDER · 拖着排", "REORDER"),
                        text: STStripPart(L("按住右边的拖手拖。松手就放在这儿，街上的顺序跟着变。",
                                            "Hold the handle on the right and drag. Drop it here and the street follows."),
                                          bold: [L("松手就放在这儿", "Drop it here")]))
        }
        // 不拖的时候原来有一张「SHOPS · 10 家 / 店就是分类。拖着排顺序…」的说明纸条（稿图 29）；用户 2026-11-09 看完实拍说看着别扭、
        // 「店就是分类」那句太出戏，整张删掉 —— 稿图之上的用户决定（PLAN §7g）。
    }

    // MARK: - 开着的店

    private func openList(_ m: ShopsPageModel) -> some View {
        let stacks = tight && stacksRows(m)
        return ShopReorderList(rows: m.open, preview: preview, dragging: $dragging, onDrop: reorder) { r, lifted, live in
            shopRow(r, lifted: lifted, live: live, stacks: stacks)
        } footer: {
            bankRow(stacks: stacks)
        }
        .onChange(of: dragging) { _, id in
            guard id != nil else { return }
            preview = nil
            ShopMockupState.reorderPreview = nil
        }
    }

    /// 一家店一行：名字 + 小字 + 改名 / 合并 / 关店 + 拖手。`live == false` 是跟着手指走的那一张（不接点按）。
    private func shopRow(_ r: ShopsPageModel.Row, lifted: Bool, live: Bool, stacks: Bool) -> some View {
        STListRow(label: r.name, small: r.small,
                  acts: [STListAct(L("改名", "rename")) { if live { router.present(.rename(shopID: r.id)) } },
                         STListAct(L("合并", "merge")) { if live { router.push(.merge(r.id)) } },
                         STListAct(L("关店", "close")) { if live { router.present(.closeShop(shopID: r.id)) } }],
                  lift: lifted, grip: true, stacks: stacks,
                  onTap: live ? { router.push(.shop(r.id)) } : nil)
    }

    /// 320（`\.stTight`）上：有一家的名字在原来那一列里要从单词中间断 ⇒ 整张单子（连钱庄那行、拖起来的那张）都把小钮挪到下面（题 619 A · T4）。
    private func stacksRows(_ m: ShopsPageModel) -> Bool {
        let tag = STType.mono(10, bold: true, lh: 1, em: en ? 0.06 : 0.14)
        let titles = [L("改名", "rename"), L("合并", "merge"), L("关店", "close")].map { STMeasure.width($0.uppercased(), tag) }
        let name = STType.sans(.bold, en ? 14 : 15, lh: 1.3)
        // 单子内宽 = 窗口宽 − 页边距 − 单子的框 2 × 2
        let list = (STNarrow.currentWindowWidth() ?? STNarrow.breakpoint) - pane.pageLeading - pane.pageTrailing - 4
        let column = STListActsFit.labelColumn(list: list, actTitleWidths: titles, grip: en ? 22 : 8)
        return STListActsFit.stacks(names: m.open.map(\.name), column: column) { STMeasure.width($0, name) }
    }

    /// 松手 / 读屏挪了一家 ⇒ 街上的顺序（可撤销）。
    private func reorder(_ order: [UUID]) {
        do {
            try ShopsEngine.reorder(order, context: context)
        } catch ShopsEngine.ShopError.unchanged {
        } catch {
            print("⚠️ 29 拖着排：\(error)")
        }
    }

    private func bankRow(stacks: Bool) -> some View {
        STListRow(label: L("钱庄", "Bank"), small: L("借还 · AA · 报销 · 不能关", "IOUs · splits · claims · can't close"),
                  grip: true, stacks: stacks) {
            STTag(L("改名", "rename"), style: .ghost)
        }
    }

    private func closedRow(_ c: ShopsPageModel.ClosedRow) -> some View {
        STListRow(label: c.name, small: c.small, off: true, onTap: { router.push(.shop(c.id)) }) {
            Button {
                guard let shop = ShopsEngine.shop(id: c.id, context: context) else { return }
                _ = try? ShopsEngine.reopen(shop, context: context)
            } label: {
                STTag(L("再开", "reopen"), style: .lime)
            }
            .buttonStyle(STPressStyle())
            .stTouchTarget()
        }
    }
}
