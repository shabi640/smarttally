//
//  WarrantiesPage.swift
//  finance · v7 屏幕组 U10 —— 67 保修柜（`STRoute.warranties`）+ 68 一件东西的保修（`STRoute.warranty(id)`）
//
//  组装照 screens.html WARRANTY_PAGE：
//    .page.full → hdrBack('账本', '保修柜', 'plus') → blk（WARRANTY · 保修柜 / 到期前一个月提一句 / 几件在保 / 一共多少 / 最近到期 / 过保几件）
//    → list（一件一行：名字 · 店 · 买的日子 · 价钱 · 保到哪天 / 还有多久，两个月内橙色 → 68）→ sec（过保的 · 几件 · 名字 · 收着）
//    → note → 底部 .dock「登记一件 · 以前买的」。
//  68 在稿图 / UI-SPEC 里是盖在 67 上的弹层（「67 变暗 → …」「点暗幕 → 67」），契约列成 `STRoute.warranty(UUID)`（N-NOTES ④-6 同类出入）
//  ⇒ 照 U8 钱庄托管 37 / 48 的做法：保修柜页自己托管这张弹层（设计层同一个 `STSheetHost`）——
//  · 在 67 上点一行 / 右上 ＋ / dock：就地弹，不 push；
//  · 别处 push `.warranty(id)` 进来（街上的保修纸条、深链）：`WarrantyPage` = 保修柜 + 一进来就弹那一件。
//  「过保的」一节：稿图只画了节头（几件 · 名字 · 收着）；点节头展开 / 收起那几件（灰字行，点了同样弹 68）。
//

import SwiftUI
import SwiftData

/// 保修柜页自己托管的弹层。
enum WarrantyLocalSheet: Hashable, Identifiable {
    /// 68：一件东西的保修。
    case item(UUID)
    /// 右上 ＋ / dock：登记一件以前买的（空的 68）。
    case new

    var id: Self { self }
}

struct WarrantiesPage: View {
    private let initialSheet: WarrantyLocalSheet?

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.stEnglish) private var en

    @State private var local: WarrantyLocalSheet?
    /// 关的时候 `local` 已经是 nil，滑下去那 220ms 还得画它。
    @State private var lastLocal: WarrantyLocalSheet?
    @State private var openedInitial = false
    @State private var showArchived = false
    @State private var version = 0
    /// 页面还能不能往下滑（底钮底托要不要画上沿渐隐，`STDock(fades:)`）。
    @State private var scrollsDown = false

    init(sheet: WarrantyLocalSheet? = nil) {
        initialSheet = sheet
    }

    var body: some View {
        let _ = version
        let lang = AppLanguage.current
        let m = WarrantiesModel.load(context: context, now: StreetClock.now(), lang: lang)
        STPage(full: true) {
            STBackHeader(back: router.backLabelChannel.title(english: en), title: StickerCopy.warrantiesTitle(lang), tool: "plus",
                         onBack: { router.pop() }, onTool: { local = .new })
            STBlackBlock(k: m.key, big: m.big, side: m.side, capL: STStripPart(m.capL), capR: STStripPart(m.capR)) {
                STTag(m.nudge, style: .ghost)
            }
            if !m.rows.isEmpty {
                WarrantyList(rows: m.rows, off: false) { local = .item($0) }
            }
            STSectionHeader(StickerCopy.expiredSection(lang), right: m.expiredRight,
                            onTapRight: m.archived.isEmpty ? nil : { showArchived.toggle() })
            if showArchived && !m.archived.isEmpty {
                WarrantyList(rows: m.archived, off: true) { local = .item($0) }
            }
            STNote(StickerCopy.warrantiesNote(lang))
            // 底部 dock 盖着的那一截（同 65）。底钮离底手机 30 / Duo 24（`dockBottom`，kit.css 225 / 1180），手机上数不变。
            STDockTail()
        }
        .overlay(alignment: .bottom) {
            STDock(fades: scrollsDown) {
                STButton(StickerCopy.registerDock(lang), icon: "plus", style: .lime, expand: true) { local = .new }
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .stScrollsDown($scrollsDown)
        .overlay { localSheetLayer }
        .onAppear {
            guard !openedInitial else { return }
            openedInitial = true
            if let initialSheet {
                local = initialSheet
            } else if let mock = StickerMockupState.openWarrantySheet {
                StickerMockupState.openWarrantySheet = nil
                local = mock
            }
        }
        .onChange(of: local) { _, s in if let s { lastLocal = s } }
        .onStickerDataChange { version &+= 1 }
    }

    private var localSheetLayer: some View {
        STSheetHost(isPresented: Binding(get: { local != nil }, set: { if !$0 { local = nil } })) {
            if let s = local ?? lastLocal {
                WarrantySheet(target: s, close: { local = nil })
                    // 换一件 / 新登记都重建弹层的状态（草稿是 @State）。
                    .id(s)
            }
        }
        .ignoresSafeArea()
    }
}

/// 别处 push `.warranty(id)` 进来：保修柜 + 一进来就弹 68。
struct WarrantyPage: View {
    let id: UUID
    init(id: UUID) { self.id = id }
    var body: some View { WarrantiesPage(sheet: .item(id)) }
}

/// 一张列表（在保的 / 过保的）。
private struct WarrantyList: View {
    let rows: [WarrantyRow]
    let off: Bool
    var onTap: (UUID) -> Void

    var body: some View {
        STList {
            ForEach(rows) { r in
                STListRow(label: r.label, small: r.small, value: r.value, warn: r.warn, off: off) { onTap(r.id) }
            }
        }
    }
}
