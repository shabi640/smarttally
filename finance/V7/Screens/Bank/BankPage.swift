//
//  BankPage.swift
//  finance · v7 屏幕组 U8 钱庄 —— 20 借还 / 42 进账 / 43 金库（同一页，顶上三个胶囊切柜台）
//
//  组装照 screens.html 的 BANK_PAGE / INCOME_PAGE / VAULT_PAGE：
//    .page.full → hdrBack('街区', '钱庄', 'plus') → shopsign('bank', 'SHOP · 进账 · 借还 · 金库')（margin-top −4）
//    → streets([进账, 借还 · 欠条, 金库]) → 那个柜台的内容 → 42 / 43 底部 .dock（left / right 16、bottom 30）。
//  切柜台不换路由，只换状态（`counter`）；深链 `paylog://bank/<income|ious|vault>` 由壳 push `.bank(counter)` 进来。
//
//  37 一张欠条 / 48 报销到账：契约列成 `STRoute`（`.iou(id)` / `.claim(id)`），稿图里是盖在 20 上的弹层（N-NOTES ④-6）。
//  做法：钱庄页自己托管这两张弹层（同一个设计层 `STSheetHost`，暗幕 / 滑入 / 点暗幕关与壳的弹层一样）——
//  · 在 20 上点一行：就地弹，不 push；
//  · 别处 push `.iou(id)` / `.claim(id)` 进来：`IOUPage` / `ClaimPage` = 借还柜台 + 一进来就弹那一张。
//  右上 ＋ 在借还柜台记一张欠条（也是本页托管的弹层）；在进账柜台 = 45；在金库柜台 = 46（UI-SPEC §3.13）。
//

import SwiftUI
import SwiftData

/// 钱庄页自己托管的弹层。
enum BankLocalSheet: Hashable, Identifiable {
    /// 37 一张欠条。
    case iou(UUID)
    /// 48 报销到账。
    case claim(UUID)
    /// 20 右上 ＋：手动记一张欠条。
    case addIOU

    var id: Self { self }
}

struct BankPage: View {
    private let initialSheet: BankLocalSheet?

    @State private var counter: BankCounter
    @State private var local: BankLocalSheet?
    /// 关的时候 `local` 已经是 nil，滑下去那 220ms 还得画它（同壳的 lastSheet）。
    @State private var lastLocal: BankLocalSheet?
    @State private var openedInitial = false
    /// 库存了一次 +1（`BankDataVersion`），柜台每次画都从引擎现读。
    @State private var version = 0
    /// 页面还能不能往下滑（底钮底托要不要画上沿渐隐，`STDock(fades:)`）。
    @State private var scrollsDown = false

    @Environment(AppRouter.self) private var router

    init(counter: BankCounter, sheet: BankLocalSheet? = nil) {
        _counter = State(initialValue: counter)
        initialSheet = sheet
    }

    var body: some View {
        STPage(full: true) {
            STBackHeader(back: BankCopy.backLabel(path: router.path, channel: router.channel, revealed: router.backLabelChannel), title: BankCopy.title(), tool: "plus",
                         onBack: { router.pop() }, onTool: plusTapped)
            STShopSign(icon: "swap", name: BankCopy.title(), small: BankCopy.signSmall())
                .stMargin(top: -4)
            STStreetSwitcher(items: BankCopy.counterOrder.map { STStreetItem(BankCopy.counterTitle($0), id: $0.rawValue) },
                             selected: counter.rawValue) { item in
                if let c = BankCounter(rawValue: item.id) { counter = c }
            }
            BankCounterContent(counter: counter, version: version, onRow: open, onGoal: saveInto)
            if counter != .ious {
                // 底部 dock 盖着的那一截：dock 54 高、离屏幕底 30（Duo 24，读 `stPane.dockBottom`）；页面底部已经让过 home 条（34）。
                STDockTail()
            }
        }
        .overlay(alignment: .bottom) {
            BankDock(counter: counter, fades: scrollsDown, onIncome: { router.present(.incomeAdd) },
                     onTakeOut: { router.present(.vaultSave(goalID: nil, withdraw: true)) },
                     onSave: { router.present(.vaultSave(goalID: nil, withdraw: false)) })
                .ignoresSafeArea(.container, edges: .bottom)
        }
        .stScrollsDown($scrollsDown)
        .overlay { localSheetLayer }
        .modifier(BankDataVersion(version: $version))
        .onAppear {
            guard !openedInitial else { return }
            openedInitial = true
            if let initialSheet { local = initialSheet }
        }
        .onChange(of: local) { _, s in if let s { lastLocal = s } }
    }

    // MARK: - 动作

    private func plusTapped() {
        switch counter {
        case .ious: local = .addIOU
        case .income: router.present(.incomeAdd)
        case .vault: router.present(.newGoal)
        }
    }

    private func open(_ target: BankRowTarget) {
        switch target {
        case .iou(let id): local = .iou(id)
        case .claim(let id): local = .claim(id)
        case .receipt(let id): router.push(.receipt(id))
        case .bill(let id): router.push(.bill(id))
        }
    }

    private func saveInto(_ goalID: UUID) {
        router.present(.vaultSave(goalID: goalID, withdraw: false))
    }

    // MARK: - 本页托管的弹层

    private var localSheetLayer: some View {
        STSheetHost(isPresented: Binding(get: { local != nil }, set: { if !$0 { local = nil } })) {
            if let s = local ?? lastLocal {
                BankLocalSheetView(sheet: s, close: { local = nil })
            }
        }
        .ignoresSafeArea()
    }
}

/// 别处 push `.iou(id)` 进来（52 回执、19 AA 小票…）：借还柜台 + 一进来就弹 37。
struct IOUPage: View {
    let id: UUID
    init(id: UUID) { self.id = id }
    var body: some View { BankPage(counter: .ious, sheet: .iou(id)) }
}

/// 别处 push `.claim(id)` 进来：借还柜台 + 一进来就弹 48。
struct ClaimPage: View {
    let id: UUID
    init(id: UUID) { self.id = id }
    var body: some View { BankPage(counter: .ious, sheet: .claim(id)) }
}

// MARK: - 柜台内容

/// 三个柜台各画各的（每个都是独立的视图，类型深度各算各的）。
private struct BankCounterContent: View {
    let counter: BankCounter
    /// 只为让库存了之后重画（值本身不用）。
    let version: Int
    var onRow: (BankRowTarget) -> Void
    var onGoal: (UUID) -> Void

    @Environment(\.modelContext) private var context

    var body: some View {
        switch counter {
        case .ious: BankIOUsCounter(model: BankIOUsModel.make(context: context), onRow: onRow)
        case .income: BankIncomeCounter(model: BankIncomeModel.make(context: context), onRow: onRow)
        case .vault: BankVaultCounter(model: BankVaultModel.make(context: context), onRow: onRow, onGoal: onGoal)
        }
    }
}

/// 42 / 43 底部的 dock（kit.css `.dock { left: 16px; right: 16px; bottom: 30px }`，`.dock .bt { width: 100% }`）。
private struct BankDock: View {
    let counter: BankCounter
    var fades: Bool
    var onIncome: () -> Void
    var onTakeOut: () -> Void
    var onSave: () -> Void

    var body: some View {
        switch counter {
        case .ious:
            EmptyView()
        case .income:
            STDock(fades: fades) {
                STButton(L("记一笔进账", "Log income"), icon: "plus", style: .lime, expand: true, action: onIncome)
            }
        case .vault:
            // 43：`<div class="btrow" style="margin:0">` —— 两颗等宽、gap 10。
            STDock(fades: fades) {
                HStack(spacing: 10) {
                    STButton(L("取出来", "Take out"), icon: "undo", style: .paper, expand: true, action: onTakeOut)
                    STButton(L("往金库存", "Save to vault"), icon: "pig", style: .lime, expand: true, action: onSave)
                }
            }
        }
    }
}

/// 本页托管的那张弹层是哪一张。
private struct BankLocalSheetView: View {
    let sheet: BankLocalSheet
    var close: () -> Void

    var body: some View {
        switch sheet {
        case .iou(let id): IOUSheet(id: id, close: close)
        case .claim(let id): ClaimSheet(id: id, close: close)
        case .addIOU: AddIOUSheet(close: close)
        }
    }
}

// MARK: - 一张小票（三个柜台共用）

/// 一组行打成一张 `STReceipt`，点一行按 `targets` 去。
struct BankReceiptView: View {
    let group: BankReceiptGroup
    var onRow: (BankRowTarget) -> Void

    var body: some View {
        STReceipt(head: group.head, headR: group.headR, rows: group.rows, total: group.total, stamp: group.stamp,
                  onTapRow: { r in if let t = group.targets[r.id] { onRow(t) } })
    }
}

/// 黑块（三个柜台共用）：右上一张 ghost 标签（kit.js `tg('不算花掉 · 不算电力', 'ghost')`）。
struct BankBlockView: View {
    let block: BankCopy.Block

    var body: some View {
        STBlackBlock(k: block.k, big: block.big, bigPlaceholder: block.bigPlaceholder, side: block.side,
                     capL: block.capL.map { STStripPart($0) }, capR: block.capR.map { STStripPart($0) }) {
            STTag(block.right, style: .ghost)
        }
    }
}
