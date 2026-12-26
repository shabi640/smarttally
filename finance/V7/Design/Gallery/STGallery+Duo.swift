//
//  STGallery+Duo.swift
//  v7 设计层 · 组件画廊 · duo 组（iPhone Duo 适配的新件：条上的方钮与四格、店招 + ✕ 贴着条）
//
//  稿图对照：design/v7-street/mockups/png/147-duo-out-street-light.png（条）、149-duo-out-shop-in-dark.png（进店页，✕ 在条上）、
//  152-duo-out-entry-light.png；英文 png-en/147-duo-out-street-dark.png。
//  这两节是设计层件的示意（条 = 页底色一块 84 宽的竖条）：真正的壳（DuoShell）D4 才做。
//
//  D3b 第二段又加四节（`duo-out` / `duo-right` / `duo-left` / `duo-stacked`）：用「格 + 条」的示意把 D3b 改过的组件
//  （页眉 / 方钮 / 页边距 / 竖栏 / 掌柜条 / 底钮 / 数字键盘 / 金额框 / 字段 / 弹层）按外屏一格 / 内屏右格 / 内屏左格 / 内屏竖着的上格摆出来，
//  和稿图 149 / 161 / 154 左半 / 165 上半对一眼。每节是一个真尺寸的示意视图（`duoOutDiagram()` 等，D3bGalleryTests 按真尺寸渲），
//  画廊里按 402 宽等比缩小放。尺寸取实测：外屏 466 × 678（FACTS §2 表）、内屏横着一格含条 455.5 × 669（CONTRACT §2.3：dual 掌柜格宽 455.5）、
//  内屏竖着的上格 669 × 455.5（CONTRACT §2.3：stacked 各 455.5 高）；条宽 84（`STRailSpec.fallbackWidth`）。
//  ⚠️ 示意里不用 `STPage`（里面是 ScrollView，ImageRenderer 画不出来）：页面内容用 `STFlow { … }.stPagePadding(full:)` 直接摆；
//  条那一列不画系统的时间 / 状态（不是我们画的），出票的口子也没放（`STPrintedOverlay` 的 Duo 支里有 ScrollView，同样画不出来）。
//

import SwiftUI

extension STComponentGallery {
    @MainActor static var duo: [STGallerySection] {
        [
            STGallerySection(id: "duo-rail", title: "STRailToolColumn · STRailTabs（Duo 的条）", bare: true) {
                AnyView(duoRailSection)
            },
            STGallerySection(id: "duo-shophead", title: "STShopHead · 手机 / 贴着条（Duo）", bare: true) {
                AnyView(duoShopHeadSection)
            },
            STGallerySection(id: "duo-out", title: "外屏一格 · 进店页（稿图 149）", bare: true) {
                AnyView(duoScaled(duoOutDiagram(), size: duoOutSize))
            },
            STGallerySection(id: "duo-right", title: "内屏右格 · 改金额弹层（稿图 161）", bare: true) {
                AnyView(duoScaled(duoRightDiagram(), size: duoInnerSize))
            },
            STGallerySection(id: "duo-left", title: "内屏左格 · 掌柜格（稿图 154 / 180 左半）", bare: true) {
                AnyView(duoScaled(duoLeftDiagram(), size: duoInnerSize))
            },
            STGallerySection(id: "duo-stacked", title: "内屏竖着 · 上格（稿图 165 上半）", bare: true) {
                AnyView(duoScaled(duoStackedDiagram(), size: duoStackedSize))
            },
        ]
    }

    // MARK: 条：方钮一列 + 四格

    /// 条的示意宽：契约 §2.4 取值（= 外屏 / 内屏横 / 分屏右三种实测的条宽，`STRailSpec.fallbackWidth`）。
    private static let duoRailWidth: CGFloat = STRailSpec.fallbackWidth
    /// 条的示意高：方钮离条顶 30 + 两颗钮（44 × 2 + 8）+ 英文四格（4 × 76）+ 离条底 24 再留一点空，英文也放得下。
    private static let duoRailHeight: CGFloat = 460

    /// 一条「条」：方钮从离条顶 30 起，四格离条底 24，都在条里水平居中。
    @MainActor private static func duoRailStrip(tools: [STRailTool], active: STChannel, keeperLit: Bool) -> some View {
        VStack(spacing: 0) {
            STRailToolColumn(tools: tools.stRailOrdered)
                .padding(.top, 30)
            Spacer(minLength: 0)
            STRailTabs(active: active, keeperLit: keeperLit)
                .padding(.bottom, 24)
        }
        .frame(width: duoRailWidth, height: duoRailHeight)
        .background(ST.Color.page)
        .overlay(Rectangle().strokeBorder(ST.Color.line, lineWidth: 1))
    }

    @MainActor private static var duoRailSection: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: ST.t("条宽由壳按安全区给，这里按实测 84 画。方钮 44 × 44、间隔 8。",
                                    "The shell sizes the rail from the safe area; drawn here at the measured 84. Tools are 44 × 44, 8 apart."))
                    .stType(.mono(10, lh: 1.4, em: 0.04))
                    .foregroundStyle(ST.Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: ST.t("左：返回 + 更多，街区亮。右：关闭，账本亮、掌柜也亮（两格时）。",
                                    "Left: back + more, Street lit. Right: close, Ledger lit and Keeper lit too (two panes)."))
                    .stType(.mono(10, lh: 1.4, em: 0.04))
                    .foregroundStyle(ST.Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .padding(.top, 30)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            duoRailStrip(tools: [STRailTool(id: "back", icon: "chevL", label: ST.t("返回", "Back"), role: .back, action: {}),
                                 STRailTool(id: "more", icon: "more", label: ST.t("更多", "More"), role: .action, action: {})],
                         active: .street, keeperLit: false)
            duoRailStrip(tools: [STRailTool(id: "close", icon: "x", label: ST.t("关掉", "Close"), role: .close, action: {})],
                         active: .ledger, keeperLit: true)
        }
        .frame(width: ST.M.mockupWidth, height: duoRailHeight, alignment: .topLeading)
    }

    // MARK: 店招 + ✕：手机 / 贴着条

    @MainActor private static func duoShopSign() -> some View {
        STShopSign(category: .coffee, small: ST.t("SHOP · 进店", "SHOP · ENTER"))
    }

    @MainActor private static var duoShopHeadSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 上半：默认环境 = 手机。左右各 16 的页边距，✕ 在原地。
            Text(verbatim: ST.t("手机（默认环境值）· ✕ 在原地", "Phone (default environment) · ✕ in place"))
                .stType(.mono(10, lh: 1.4, em: 0.04))
                .foregroundStyle(ST.Color.ink2)
                .padding(.horizontal, ST.M.pageLeading)
                .padding(.top, 12)
            STShopHead(closeLabel: ST.t("关掉", "Close"), onClose: {}) { duoShopSign() }
                .padding(.horizontal, ST.M.pageLeading)
                .padding(.bottom, 16)

            // 下半：一格 + 一条。格 318 宽（402 − 条 84），页边距左 16 右 12（kit.css 1170 `.duo .dpane .page`）；
            // 条用 overlayPreferenceValue 把收到的方钮画成一列 —— ✕ 应该出现在条上、格里没有。
            Text(verbatim: ST.t("Duo 贴着条的一格 · ✕ 搬到条上", "Duo pane beside the rail · ✕ moves to the rail"))
                .stType(.mono(10, lh: 1.4, em: 0.04))
                .foregroundStyle(ST.Color.ink2)
                .padding(.horizontal, ST.M.pageLeading)
            HStack(spacing: 0) {
                STShopHead(closeLabel: ST.t("关掉", "Close"), onClose: {}) { duoShopSign() }
                    .environment(\.stPane, .duo(kind: .main, topBar: 0,
                                                rail: STRailSpec(edge: .trailing, width: duoRailWidth, toolsTop: 18),
                                                compactHeight: true))
                    .padding(.leading, ST.M.pageLeading)
                    .padding(.trailing, STPaneMetrics.Duo.pageTrailing)
                    .frame(width: ST.M.mockupWidth - duoRailWidth, alignment: .topLeading)
                Color.clear.frame(width: duoRailWidth)
            }
            .frame(width: ST.M.mockupWidth, height: 96, alignment: .topLeading)
            .overlayPreferenceValue(STRailToolsKey.self) { tools in
                STRailToolColumn(tools: tools.stRailOrdered)
                    .padding(.top, 18)
                    .frame(width: duoRailWidth, height: 96, alignment: .top)
                    .overlay(alignment: .leading) { Rectangle().fill(ST.Color.line).frame(width: 2) }
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.bottom, 12)
        }
        .frame(width: ST.M.mockupWidth, alignment: .topLeading)
    }
    // MARK: D3b 第二段：格 + 条的真尺寸示意

    /// 四个示意的真尺寸（pt）：外屏、内屏横着一格（含条）、内屏竖着的上格；出处见文件头。
    static let duoOutSize = CGSize(width: 466, height: 678)
    static let duoInnerSize = CGSize(width: 455.5, height: 669)
    static let duoStackedSize = CGSize(width: 669, height: 455.5)

    /// 画廊里等比缩到 402 宽放。
    @MainActor private static func duoScaled<V: View>(_ v: V, size: CGSize) -> some View {
        let k = ST.M.mockupWidth / size.width
        return v
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .scaleEffect(k, anchor: .topLeading)
            .frame(width: ST.M.mockupWidth, height: size.height * k, alignment: .topLeading)
    }

    /// 一格 + 右边一条：格在左（`stPane` 设给格里的内容），条在右、页底色；
    /// 条上的方钮用 `overlayPreferenceValue` 收来画成一列（从 `toolsTop` 起、在条里水平居中），不画系统的时间 / 状态。
    /// 条那一列 `.clipped()`（契约 §6.2 末条：条在安全区里，底色不许往外铺）。
    @MainActor private static func duoPaneBesideRail<Pane: View>(size: CGSize, rail: STRailSpec, pane: STPaneMetrics,
                                                                 @ViewBuilder content: () -> Pane) -> some View {
        HStack(spacing: 0) {
            content()
                .environment(\.stPane, pane)
                .frame(width: size.width - rail.width, height: size.height, alignment: .top)
                .clipped()
            Color.clear.frame(width: rail.width, height: size.height)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(ST.Color.page)
        .overlayPreferenceValue(STRailToolsKey.self) { tools in
            STRailToolColumn(tools: tools.stRailOrdered)
                .padding(.top, rail.toolsTop)
                .frame(width: rail.width, height: size.height, alignment: .top)
                .clipped()
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    // MARK: 外屏一格 · 进店页（稿图 149）

    /// 外屏：格 382 + 条 84（右）；条上方钮从 188 起（= FACTS 外屏 occlusion 底 174 + `STRailSpec.toolsSpacing` 14）。
    /// 店招的 ✕ 应出现在条上（`STShopHead` 发「关闭」）；数字键盘 4 × 3、金额框 / 字段收紧（契约 §6.3）；底钮左 16 右 12 离底 24（kit.css 1180）。
    @MainActor static func duoOutDiagram() -> some View {
        let rail = STRailSpec(edge: .trailing, width: 84, toolsTop: 188)
        let pane = STPaneMetrics.duo(kind: .main, topBar: 0, rail: rail, compactHeight: true)
        let byKeeper = ST.t("掌柜填的", "BY KEEPER")
        return duoPaneBesideRail(size: duoOutSize, rail: rail, pane: pane) {
            ZStack(alignment: .bottom) {
                STFlow {
                    STShopHead(closeLabel: ST.t("关掉", "Close"), onClose: {}) { duoShopSign() }
                    STKeeperBubble(ST.t("「咖啡 32」—— 带你去咖啡铺，店名和时间我填好了，看一眼就付。",
                                        "\"Cafe 32\": taking you to the Coffee shop. Name and time are filled in; check and pay."),
                                   bold: [ST.t("咖啡铺", "Coffee shop")])
                    STAmountBox(currency: "£ GBP", amount: "32")
                    STFields {
                        STField(k: "SHOP", v: ST.t("咖啡", "Cafe"), tag: byKeeper)
                        STField(k: "TIME", v: ST.t("今天 14:03", "Today 14:03"), tag: byKeeper)
                        STField(k: "NOTE", v: nil, placeholder: ST.t("写一句（可不写，写了多一个章）", "Add a note (optional, +1 stamp)"))
                        STField(k: "LEARN", v: ST.t("以后「咖啡」都记到咖啡铺", "Cafe → Coffee, always"), sw: .constant(true))
                    }
                    STNumPad()
                }
                .stPagePadding(full: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                STDock {
                    STButton(ST.t("付款 £32.00 → 咖啡", "Pay £32.00 → Coffee"), icon: "check", style: .lime, expand: true)
                }
            }
        }
    }

    // MARK: 内屏右格 · 改金额弹层（稿图 161）

    /// 内屏横着的右格：格 371.5 + 条 84（右）；条上方钮从 138 起（= 内屏横 occlusion 底 124 + 14）。
    /// 底下一页：页眉（返回、「更多」应出现在条上）+ 几行字段；上面盖着弹层宿主：暗幕盖整个 455.5 宽（连条一起压暗），面板让开条那一列、只在格里（契约 §4）。
    @MainActor static func duoRightDiagram() -> some View {
        let rail = STRailSpec(edge: .trailing, width: 84, toolsTop: 138)
        let pane = STPaneMetrics.duo(kind: .main, topBar: 0, rail: rail, compactHeight: true)
        let page = duoPaneBesideRail(size: duoInnerSize, rail: rail, pane: pane) {
            STFlow {
                STBackHeader(back: ST.t("街区", "Street"), title: ST.t("小票", "Receipts"), tool: "more", toolLabel: ST.t("更多", "More"))
                STFields {
                    STField(k: "SHOP", v: ST.t("吃饭铺", "Diner"))
                    STField(k: "TIME", v: ST.t("昨天 12:40", "Yesterday 12:40"))
                    STField(k: "NOTE", v: nil, placeholder: ST.t("写一句（可不写，写了多一个章）", "Add a note (optional, +1 stamp)"))
                }
            }
            .stPagePadding(full: true)
        }
        return ZStack(alignment: .topLeading) {
            page
            STSheetHost(isPresented: .constant(true)) {
                STBottomSheet(title: ST.t("改金额 · 吃饭铺", "Edit amount · Diner"),
                              sub: ST.t("现在 £24.50 · 11.23 · 吃饭铺本月、账本 11.23 那格、电力都跟着变 · 章不动",
                                        "Now £24.50 · 11.23 · Food this month, the 11.23 ledger cell and power all follow · stamps stay")) {
                    STAmountBox(currency: "£ GBP", amount: "26.80")
                    STNumPad()
                } buttons: {
                    STButton(ST.t("取消", "Cancel"), style: .paper, expand: true)
                    STButton(ST.t("就 £26.80", "Set £26.80"), icon: "check", style: .lime, expand: true)
                }
            }
            .environment(\.stPane, pane)
        }
        .frame(width: duoInnerSize.width, height: duoInnerSize.height, alignment: .topLeading)
    }

    // MARK: 内屏左格 · 掌柜格（稿图 154 / 180 左半）

    /// 内屏横着的左格（掌柜格）：455.5 宽、没有条。页眉右边两颗方钮留在页眉上（这一格没有条可搬）；
    /// 底下 foot + 掌柜条：条照 `stPane.keeperBar`（左 14、右 16、离底 24、高 54），照 `StreetShell.chrome` 的写法裁成方的、补回 5pt 硬影。
    @MainActor static func duoLeftDiagram() -> some View {
        let pane = STPaneMetrics.duo(kind: .keeper, topBar: 0, rail: nil, compactHeight: true)
        let bar = pane.keeperBar
        return ZStack(alignment: .bottom) {
            STFlow {
                STChannelHeader(no: "04", title: ST.t("掌柜", "Keeper"), sub: ST.t("问账、记账、改设置都在这儿", "Ask, log, change settings")) {
                    HStack(spacing: 6) {
                        STSquareButton(icon: "list", label: ST.t("回执", "History"))
                        STSquareButton(icon: "gear", label: ST.t("设置", "Settings"))
                    }
                }
            }
            .stPagePadding(full: false)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            STKeeperFoot()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            STKeeperBar(text: .constant(""), placeholder: ST.t("跟掌柜说一句：咖啡 32", "Tell the Keeper: Cafe 32"), isEditable: false)
                .clipShape(Rectangle())
                .stHardShadow(ST.Color.lime, 5)
                .padding(.leading, bar.leading)
                .padding(.trailing, bar.trailing)
                .padding(.bottom, bar.bottom)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .environment(\.stPane, pane)
        .frame(width: duoInnerSize.width, height: duoInnerSize.height, alignment: .topLeading)
        .background(ST.Color.page)
    }

    // MARK: 内屏竖着 · 上格（稿图 165 上半）

    /// 内屏竖着的上格：669 × 455.5，顶上 82 是系统状态栏（不画），自己带竖栏（像手机）：页眉顶 = 手机的值 − 54 + 82，右边距 62，
    /// 竖栏从 82 到格底。
    @MainActor static func duoStackedDiagram() -> some View {
        let pane = STPaneMetrics.duo(kind: .main, topBar: 82, rail: nil, compactHeight: true)
        return ZStack(alignment: .topLeading) {
            STFlow {
                STChannelHeader(no: "01", title: ST.t("街区", "Street"), sub: ST.t("11.24 TUE · 第 24 天", "11.24 TUE · day 24")) {
                    STStampCounter(n: "1,318", bars: 7)
                }
            }
            .stPagePadding(full: false)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            STSpine(active: .street)
                .clipped()
                .padding(.top, 82)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        }
        .environment(\.stPane, pane)
        .frame(width: duoStackedSize.width, height: duoStackedSize.height, alignment: .topLeading)
        .background(ST.Color.page)
    }
}
