//
//  BoardHome.swift
//  finance · v7 屏幕组 U3 · 09 告示（CH·02 频道根页，填 `RootComposition` 的 board 槽位）
//
//  稿图 screens.html `09-board`：
//    .page → chh({ no: '02', title: '告示', sub: '本周还剩 4 天 · 周一换新一批', right: stamps('1,318', 8) })
//          → .cboard（海报一张张：今日 · 记今天的小票 / 今日 · 收摊 / 本月 · 守住本月电力 / 本周 · 七天都收摊 /
//                     本周 · 给 10 张小票写一句 / 本周 · 掌柜出题 AI · 补上没写店名的 3 张）
//          → .note（板底一行）
//    + spine('board') + aibar()（竖栏、掌柜条由壳摆）。
//  数据全部来自 `BoardScreenModel.make`（E4 引擎）；海报怎么画是设计层 `STCorkBoard` / `STPoster` 的事。
//
//  交互：
//  · 入表的题（周题、AI 题）长按 → 「撕掉」→ 确认（「不扣章」）→ `BulletinEngine.tear(taskID:)`；
//    现算的三张（今日两张、守电力）没有那一行，不给撕（E4：撤电力那张就没了）。读屏用自定义动作「撕掉」。
//  · 稿图里海报没有别的入口（UI-SPEC §3.13「09 告示 | 竖栏 · 页眉的章 | —」）。
//  刷新：出现时、切回告示频道时、库里任何一次保存之后（`ModelContext.didSave`：街区记了一张、收了摊，板上的数跟着变）。
//  ⛔ 不在这里调 `recomputeProgress`（见 BoardScreenModel 文件头）。
//

import SwiftUI
import SwiftData

struct BoardHome: View {
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var model = BoardScreenModel.empty
    /// 长按选了「撕掉」、等确认的那张。
    @State private var pendingTear: BoardPosterItem?

    var body: some View {
        STPage {
            STChannelHeader(no: STChannel.board.number, title: model.title, sub: model.subtitle) {
                STStampCounter(n: model.stamps, bars: model.bars)
            }
            STCorkBoard {
                ForEach(model.posters) { p in
                    STPoster(when: p.when, title: p.title, sub: p.sub, pct: p.pct, reward: p.reward,
                             done: p.done, ai: p.ai, prize: p.prize)
                        .modifier(BoardTearMenu(poster: p) { pendingTear = p })
                }
            }
            STNote(model.note)
        }
        .onAppear(perform: reload)
        .onChange(of: router.channel) { _, channel in
            if channel == .board { reload() }
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)) { _ in
            reload()
        }
        .confirmationDialog(Text(verbatim: pendingTear.map { BoardScreenModel.tearTitle($0) } ?? ""),
                            isPresented: Binding(get: { pendingTear != nil },
                                                 set: { if !$0 { pendingTear = nil } }),
                            titleVisibility: .visible,
                            presenting: pendingTear) { p in
            Button(role: .destructive) { tear(p) } label: { Text(verbatim: L("撕掉", "Tear off")) }
            Button(role: .cancel) { pendingTear = nil } label: { Text(verbatim: L("取消", "Cancel")) }
        } message: { _ in
            Text(verbatim: BoardScreenModel.tearMessage())
        }
    }

    // MARK: - 动作

    private func reload() {
        let next = BoardScreenModel.make(context: context)
        if next != model { model = next }
    }

    private func tear(_ p: BoardPosterItem) {
        pendingTear = nil
        guard let id = p.taskID else { return }
        do {
            try BulletinEngine.tear(taskID: id, context: context)
        } catch {
            #if DEBUG
            print("BoardHome.tear failed: \(error)")
            #endif
        }
        let next = BoardScreenModel.make(context: context)
        if reduceMotion {
            model = next
        } else {
            withAnimation(.easeOut(duration: 0.22)) { model = next }
        }
    }
}

/// 入表的题才挂长按菜单「撕掉」（+ 读屏的自定义动作）；现算的三张原样。
private struct BoardTearMenu: ViewModifier {
    let poster: BoardPosterItem
    let onTear: () -> Void

    func body(content: Content) -> some View {
        if poster.canTear {
            content
                // 菜单预览按海报的直角框裁（默认是圆角）
                .contentShape(.contextMenuPreview, Rectangle())
                .contextMenu {
                    Button(role: .destructive, action: onTear) { Text(verbatim: L("撕掉", "Tear off")) }
                }
                .accessibilityAction(named: Text(verbatim: L("撕掉", "Tear off")), onTear)
        } else {
            content
        }
    }
}
