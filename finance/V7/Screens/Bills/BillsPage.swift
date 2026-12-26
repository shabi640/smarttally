//
//  BillsPage.swift
//  finance · v7 屏幕组 U9（固定账单）—— 27 固定账单（路由 `.bills`）
//
//  screens.html 27-bills：‹ 设置 ·「固定账单」· ＋ → 黑块 FIXED · 每月〔出 3 条 · 进 1 条 · 停 1 条〕£1,278 · 每月出 3 条 / 进 £3,200 · 1 条 ·
//  下一张 12.06 · 房租 £1,200 · 自动 │ 自动打 2 · 先问我 1 →「在跑的 · 3 条 · 点一行改」一张小票（BILLS · 每月 │ 2026；
//  几号 · 名字〔自动 / 先问我〕· 店 · 备注 · 下一张 · 金额；每月 £1,277.99）→「固定进账」（工资〔自动〕+3,200.00 绿）→
//  「停掉的」（Spotify〔停〕）→ 说明 → dock「加一条」。
//  来路 / 去路（UI-SPEC §3.13）：‹ → 16 设置；一行 / ＋ /「加一条」→ 28（＋ 与「加一条」= 空的 28，`.bill(BillPage.newID)`）。
//  稿图里「点开看到日子那天」（Octopus 那行 → 49）是原型的演示链接（§3.13 末段「原型里也能从 27 的 Octopus 行点到」），
//  App 里那一行和别的行一样进 28，小字也不印那半句（NOTES ③）。
//  数据库存过盘（改了 / 加了 / 删了一条，掌柜「电费 68」打了一张）就重画一次（`ModelContext.didSave`，同 U4 的做法）。
//

import SwiftUI
import SwiftData

struct BillsPage: View {

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    @State private var tick = 0
    /// 页面还能不能往下滑（底钮底托要不要画上沿渐隐，`STDock(fades:)`）。
    @State private var scrollsDown = false

    init() {}

    var body: some View {
        let _ = tick
        let m = BillsPageModel.load(context: context)
        ZStack(alignment: .bottom) {
            STPage(full: true) {
                STBackHeader(back: BillCopy.backToSettings(), title: BillCopy.pageTitle(), tool: "plus",
                             onBack: { router.pop() }, onTool: addOne)
                STBlackBlock(k: BillCopy.blockK(), big: m.big, side: m.side,
                             capL: STStripPart(m.capL), capR: STStripPart(m.capR)) {
                    STTag(m.tag, style: .ghost)
                }
                STSectionHeader(BillCopy.runningTitle(), right: m.runningRight)
                if m.groups.isEmpty {
                    STNote(BillCopy.emptyRunning())
                }
                ForEach(m.groups) { g in
                    STReceipt(head: g.head, headR: m.year, rows: g.rows, total: (BillCopy.totalLabel(), g.total), onTapRow: open)
                }
                if let right = m.incomeRight {
                    STSectionHeader(BillCopy.incomeTitle(), right: right)
                    STReceipt(rows: m.income, onTapRow: open)
                }
                if let right = m.stoppedRight {
                    STSectionHeader(BillCopy.stoppedTitle(), right: right)
                    STReceipt(rows: m.stopped, onTapRow: open)
                }
                STNote(BillCopy.footNote())
                // .dock { bottom: 30px（Duo 24，读 `stPane.dockBottom`）} + 钮 54：最后一行能滚到大钮上面（同 U2 进店页的做法）。
                STDockTail()
            }
            // .dock 从屏幕底量（稿图坐标），不是从 home 条上面量。
            STDock(fades: scrollsDown) {
                STButton(BillCopy.addOne(), icon: "plus", style: .lime, expand: true, action: addOne)
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .stScrollsDown($scrollsDown)
        .background(ST.Color.page.ignoresSafeArea())
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)) { _ in
            tick &+= 1
        }
    }

    private func open(_ row: STReceiptRowModel) {
        guard let id = BillsPageModel.billID(of: row) else { return }
        router.push(.bill(id))
    }

    private func addOne() {
        router.push(.bill(BillPage.newID))
    }
}
