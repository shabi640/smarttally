//
//  ItemsPage.swift
//  finance · v7 屏幕组 U3 · 22 街上的东西 · 目录（push 页 `STRoute.items`，填 `RouteDestinations`）
//
//  稿图 screens.html `22-items`：
//    .page.full → hdrBack('街区', '街上的东西', 'more') → sec('挂着的', '6 个位置 · 点一个换') → tiles(HUNG, 'slots')
//               → pnote('<small>RULES · 规则</small>位置就这 6 个…') → 六节 sec(位置, 'n / m · 说明') + tiles(那一组)
//  数据全部来自 `ItemsScreenModel.make`（E4 `ItemsEngine`）。
//
//  交互：
//  · 「挂着的」点一格 → 下面展开一排候选（这个位置能挂的，`ItemsScreenModel.candidates`）→ 点一件 `ItemsEngine.hang`；
//    「不挂」→ `ItemsEngine.unhang`；再点同一格收起。换着挂只走这一条（稿图「6 个位置 · 点一个换」）：
//    下面六节的目录格只看不点 —— 点一下就落库没有确认（UI-SPEC §10 第 1 条），格网的点击又只能整格网一起给，
//    还没有的格子会被读屏念成按钮。
//  · 右上 ⋯ → 「挂回默认」（`ItemsEngine.hangDefaults`）/「账本设置」（UI-SPEC §3.13「⋯ → 16」）。
//  挂 / 取下 / 挂回默认都写一条可撤销的回执（E4），之后发 `historyChanged`（回执页等跟着刷新，和 StickerEngine 同一个写法）。
//  刷新：出现时、库里任何一次保存之后（`ModelContext.didSave`）。
//

import SwiftUI
import SwiftData

struct ItemsPage: View {
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var model = ItemsScreenModel.empty
    /// 点开的那一格（下面展开候选）。
    @State private var picking: StreetSlot? = ItemsPage.launchPick
    @State private var showMenu = false

    #if DEBUG
    /// 实拍用（只在 DEBUG）：`-v7U3Pick <sky|lamp|groundLeft|groundRight|window|plaque>` 让 22 屏一打开就展开那一格的候选
    /// （实拍脚本点不到屏幕；用法同壳的 `-v7OpenURL`）。
    private static var launchPick: StreetSlot? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-v7U3Pick"), i + 1 < args.count else { return nil }
        return StreetSlot(rawValue: args[i + 1])
    }
    #else
    private static var launchPick: StreetSlot? { nil }
    #endif

    var body: some View {
        let rules = ItemsScreenModel.rules()
        STPage(full: true) {
            STBackHeader(back: ItemsScreenModel.backLabel(path: router.path, channel: router.backLabelChannel),
                         title: L("街上的东西", "Street items"), tool: "more",
                         onBack: { router.pop() }, onTool: { showMenu = true })
            STSectionHeader(L("挂着的", "Up now"), right: ItemsScreenModel.slotsRight())
            STSlots(items: model.slots.map(\.tile)) { i in
                guard model.slots.indices.contains(i) else { return }
                toggle(model.slots[i].slot)
            }
            if let slot = picking {
                ItemsSlotPicker(caption: ItemsScreenModel.pickerCaption(slot),
                                candidates: model.candidates(for: slot)) { pick($0, in: slot) }
            }
            STPaperNote(small: L("RULES · 规则", "RULES"), text: STStripPart(rules.text, bold: [rules.bold]))
            let tileNames = model.sections.flatMap { $0.tiles.map(\.name) }
            ForEach(model.sections) { section in
                STSectionHeader(section.title, right: section.right)
                STItemTiles(items: section.tiles, judgeNames: tileNames)
            }
        }
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)) { _ in
            reload()
        }
        .confirmationDialog(Text(verbatim: L("街上的东西", "Street items")), isPresented: $showMenu,
                            titleVisibility: .hidden) {
            Button { hangDefaults() } label: { Text(verbatim: L("挂回默认", "Back to default")) }
            Button { openSettings() } label: { Text(verbatim: L("账本设置", "Settings")) }
            Button(role: .cancel) {} label: { Text(verbatim: L("取消", "Cancel")) }
        }
    }

    // MARK: - 动作

    private func reload() {
        let next = ItemsScreenModel.make(context: context)
        if next != model { model = next }
    }

    private func animate(_ change: () -> Void) {
        if reduceMotion { change() } else { withAnimation(.easeOut(duration: 0.22), change) }
    }

    private func toggle(_ slot: StreetSlot) {
        animate { picking = picking == slot ? nil : slot }
    }

    private func pick(_ c: ItemsScreenModel.Candidate, in slot: StreetSlot) {
        if c.hung {
            animate { picking = nil }
            return
        }
        write {
            if let id = c.itemID {
                try ItemsEngine.hang(itemID: id, context: context)
            } else {
                try ItemsEngine.unhang(slot: slot, context: context)
            }
        }
        animate { picking = nil }
    }

    private func hangDefaults() {
        write { try ItemsEngine.hangDefaults(context: context) }
        animate { picking = nil }
    }

    private func openSettings() {
        if ItemsScreenModel.settingsGoesBack(path: router.path) {
            router.pop()
        } else {
            router.push(.settings)
        }
    }

    /// 写一次（引擎自己存库、写回执），真的多了一条回执才发 `historyChanged`（「挂回默认」时已经是默认 = 引擎什么都不写），
    /// 然后重读。失败 = 库没动，重读出来就是原样。
    private func write(_ body: () throws -> Void) {
        let records = FetchDescriptor<ChangeRecord>()
        let before = (try? context.fetchCount(records)) ?? 0
        do {
            try body()
            if ((try? context.fetchCount(records)) ?? 0) != before {
                StreetEvents.post(.historyChanged, context: context)
            }
        } catch {
            #if DEBUG
            print("ItemsPage write failed: \(error)")
            #endif
        }
        let next = ItemsScreenModel.make(context: context)
        animate { model = next }
    }
}

/// 点开一格之后的那一排：一行小字 + 横着滑的候选（格子宽 = 目录 4 列的一列，`STItemTile` 原样）。
private struct ItemsSlotPicker: View {
    let caption: String
    let candidates: [ItemsScreenModel.Candidate]
    let onPick: (ItemsScreenModel.Candidate) -> Void

    @Environment(\.stEnglish) private var en

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 字样同 .sec span（mono 10 / ink-2；字距中 .2em、英 .08em）
            Text(verbatim: caption)
                .stType(.mono(10, lh: 1, em: en ? 0.08 : 0.2))
                .foregroundStyle(ST.Color.ink2)
                .lineLimit(1)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(candidates) { c in
                        STItemTile(icon: c.tile.icon, name: c.tile.name, state: c.tile.state, how: c.tile.how) { onPick(c) }
                            .containerRelativeFrame(.horizontal, count: 4, spacing: 8)
                            .frame(maxHeight: .infinity)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // 离上面「挂着的」那排 12（稿里没有这一排；照 kit.css `.slots { margin-top: 12px }` 取同一个间距）
        .stDefaultMargin(top: 12)
        .transition(.opacity)
    }
}
