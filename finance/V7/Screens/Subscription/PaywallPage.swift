//
//  PaywallPage.swift
//  finance · v7 第三轮 · 单元 S2a —— 订阅页（稿图 99 第一次打开 / 146 从掌柜、设置进来 / 102 没订成 / 111 回来的人；`STRoute.paywall`）
//
//  screens.html（383eaeea）`paywall({ back, again, notice, cta, exit })`：
//    <div class="ob pw"> 顶条 .guide（标「订阅」或「‹ 掌柜」· 一句话 · 恢复购买）→ 价钱黑块 blk → 小票 rc「首月怎么算 / 续上之后」
//      → .k「ONLINE · 联网掌柜能办的」→ .filters → .pwfact 联网时话和账发给谁那一段（R7B 新加）→ .note 自动续的说明
//      → .link「有优惠码？ · 使用条款 · 隐私政策」</div>
//    <div class="dock col"> .dcap 一行小字（或 .pnote.warn 纸条）+ .btrow2〔纸白窄钮「先不订，进街区」/「先不订」· 荧光黄宽钮〕 </div>
//  kit.css（订阅那一节）：.ob.pw .blk / .rc { margin-top: 12px }  .ob.pw .rc .row { padding: 4px 0 }  .ob.pw .link { margin-top: 6px }
//    .dock.col { flex column; gap: 8px }
//  2026-11-17 设计 §3.27（第 7、9 件，kit.css 第 1438–1471 行「上架审核要的几句字」那一节）改的几条：
//    .pwfact { margin-top: 12px; font: 500 10.5px/1.6; color: --ink-2 }（第 1440 行）  .pwfact b { --ink; 900 }（第 1441 行）
//    .ob.pw .pwfact { margin-top: 8px }（第 1442 行）  .ob.pw .k { margin-top: 11px }（原来 14；第 1443 行）  .ob.pw .note { margin-top: 6px }（原来 8；第 1444 行）
//    .ob.pw ~ .dock.col { padding-top: 6px; background: --page }（第 1446 行）
//    .ob.pw ~ .dock.col::before { 钮那一栏上沿外面 18px 高、从透明到 --page 的渐变，不接点击 }（第 1448 行）：页面比屏高（纸条出来）往上滑时，
//      内容从它后面滑过去、上沿淡出。
//    .dcap { center; 400 10px/1.5 mono; --ink-2; .04em }  .dcap b { --ink; 700 }
//    .dock .pnote { margin-top: 0; padding: 7px 12px }  .pnote.warn { border-left: 8px solid --orange }
//    .guide .skip.bk { inline-flex; gap: 2px }  .guide .skip.bk svg { 11×11; stroke-width: 3 }
//    .rc .row.soft .n, .rc .row.soft .a { color: #8A8880 }
//    .dock .btrow2 { flex; gap: 10px }  .btrow2 .bt.exit { flex: none; padding: 0 12px; font-size: 12px; letter-spacing: .04em }
//    .btrow2 .bt.lime { flex: 1; padding: 0 10px }
//  S4：出口从「条款下面一行小字链接」（S2a 按旧稿补的）挪到钮那一栏左边（新稿 `btrow2`）。
//  整页（壳不摆竖栏和掌柜条）；内容能滚，钮和它上面那一行钉在离屏幕底 30（同 53 / 56 的 `.dock`）。
//  字全部来自 `PaywallPageModel`（按 F8-32 的新前提改过的字见 `PaywallCopy`）；动作全部交给 `PaywallController`。
//

import SwiftUI
import SwiftData
import CoreText

struct PaywallPage: View {
    let source: PaywallSource

    @Environment(AppRouter.self) private var router
    @Environment(KeeperBridge.self) private var bridge
    @Environment(\.modelContext) private var context
    @Environment(\.stEnglish) private var en
    @Environment(\.openURL) private var openURL

    @State private var controller: PaywallController

    init(source: PaywallSource, center: SubscriptionCenter? = nil) {
        self.source = source
        #if DEBUG
        let preset = PaywallMockup.presetNotice
        #else
        let preset: PaywallNotice? = nil
        #endif
        _controller = State(initialValue: PaywallController(center: center ?? .shared, source: source, notice: preset))
    }

    var body: some View {
        let lang = en ? "en" : "zh-Hans"
        let model = PaywallPageModel.make(snapshot: controller.center.snapshot, source: source, notice: controller.notice,
                                          backLabel: backLabel(lang), now: StreetClock.now(), lang: lang)
        PaywallScaffold(model: model, busy: controller.busy, actions: actions)
            .onAppear {
                #if DEBUG
                PaywallMockup.presetNotice = nil
                #endif
                controller.onClose = { exit in
                    PaywallRouting.close(exit, source: source, router: router, context: context,
                                         center: controller.center, say: { bridge.say($0) }, lang: lang)
                }
            }
            .task { await controller.appeared() }
            .onChange(of: controller.center.snapshot.cloudEntitled) { _, entitled in
                if entitled { controller.entitledElsewhere() }
            }
            .onDisappear { PaywallRouting.pageDisappeared(router: router, center: controller.center) }
    }

    /// 左上「‹」后面的字 = 来的那一页的名字。引导里退出 = 进街区，所以写「街区」。
    private func backLabel(_ lang: String) -> String {
        if source == .onboarding { return STChannel.street.title(english: !lang.hasPrefix("zh")) }
        return KeeperFormat.backLabel(path: router.path, channel: router.channel, lang: lang)
    }

    private var actions: PaywallActions {
        let c = controller
        return PaywallActions(
            primary: { action in
                switch action {
                case .purchase: Task { await c.purchase() }
                case .refresh: Task { await c.refresh() }
                case .none: break
                }
            },
            restore: { Task { await c.restore() } },
            redeem: { Task { await c.redeem() } },
            terms: { openURL(AboutInfo.termsURL) },
            privacy: { openURL(AboutInfo.privacyURL) },
            decline: { c.decline() })
    }
}

/// 订阅页上能按的几样。
struct PaywallActions {
    var primary: (PaywallPageModel.Action) -> Void = { _ in }
    var restore: () -> Void = {}
    var redeem: () -> Void = {}
    /// 「使用条款」「隐私政策」各开各的网页（RULINGS F9-56：不再先到 72 关于；网址与开法同 72 那两行 —— `AboutInfo` 的两个网址 + `openURL`）。
    var terms: () -> Void = {}
    var privacy: () -> Void = {}
    var decline: () -> Void = {}
}

// MARK: - 整页的架子

/// 内容从屏幕顶排（顶条 margin-top 64 从屏幕顶量）、能滚；钮那一栏钉在离屏幕底 30，内容最后留出它的高度 + 它上沿外面那 18 的渐变。
/// 纸条出来时钮那一栏变高、页面比屏高：**页面停在哪就在哪，不自动滚**（新稿 102 画的就是停在顶上：底下的链接从纸条后面滑过去、上沿淡出；
/// 用户自己往上滑时，内容最后留的那一截让最后一行「有优惠码 · 使用条款 · 隐私政策」能完整露在纸条和渐变上面）。
/// 原来纸条一出来就滚到底（S2a）是为了让「先不订」露在纸条上面；S4 起「先不订」在钮那一栏里、一直看得见，用不着了。
/// R7B（订阅页多了一段、末尾又多留 18，页面比原来高）之后再滚到底会把顶条（「恢复购买」、146 / 111 左上的「‹」返回钮）整个推进状态栏底下，
/// 点了等于点状态栏（界面测试 `S2APaywallUITests.testNoticesAboveTheButton` 两趟红在「点恢复购买之后等不到 NOT FOUND」）；付费页上恢复购买必须一直用得了，所以不再自动滚。
struct PaywallScaffold: View {
    let model: PaywallPageModel
    var busy = false
    var actions = PaywallActions()

    @State private var dockHeight: CGFloat = 30 + 54 + 8 + 15

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView(.vertical) {
                STFlow {
                    PaywallContent(model: model, busy: busy, actions: actions)
                    // 钮那一栏的高 + 它上沿外面那 18 的渐变：往上滑到底时最后一行（有优惠码 · 条款 · 隐私）要完整露在渐变上面、不被淡掉。
                    Color.clear.frame(height: dockHeight + PaywallDock.fadeHeight)
                }
                .padding(.leading, ST.M.pageLeading)
                .padding(.trailing, ST.M.pageTrailing)
            }
            .scrollIndicators(.hidden)
            // 上下都贴屏幕边：钮那一栏是从屏幕底量的（离底 30），内容最后留的那一截也得从屏幕底算，不然多留出 home 条那一截。
            .ignoresSafeArea(.container, edges: .vertical)
            PaywallDock(model: model, busy: busy, primary: actions.primary, decline: actions.decline)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { dockHeight = $0 }
                .ignoresSafeArea(.container, edges: .bottom)
        }
        .background(ST.Color.page.ignoresSafeArea())
    }
}

// MARK: - 内容

private struct PaywallContent: View {
    let model: PaywallPageModel
    let busy: Bool
    let actions: PaywallActions

    var body: some View {
        STFlow {
            PaywallTopBar(lead: model.lead, title: model.title, restore: model.restore,
                          onBack: actions.decline, onRestore: actions.restore)
                .disabled(busy)
            PaywallPriceBlock(block: model.block)
                .stMargin(top: 12)
            if let how = model.how {
                PaywallHowReceipt(how: how)
                    .stMargin(top: 12)
            }
            STObKicker(model.includedKicker)
                .stMargin(top: 11)                      // `.ob.pw .k`：14 → 11（R7B，kit.css 第 1443 行）
            STFilters(items: model.chips.map { STFilterItem.chip($0) })
                .allowsHitTesting(false)
            PaywallFact(text: model.fact.text, bold: model.fact.bold)
                .stMargin(top: 8)                       // `.ob.pw .pwfact`（kit.css 第 1442 行）
            STNote(model.note)
                .stMargin(top: 6)                       // `.ob.pw .note`：8 → 6（kit.css 第 1444 行）
            PaywallLinks(items: [(model.haveCode, actions.redeem), (model.terms, actions.terms), (model.privacy, actions.privacy)])
                .disabled(busy)
                .stMargin(top: 6)
        }
    }
}

/// 订阅页上「联网时，你说的话和查到的账会发给掌柜 AI……」那一段（kit.css `.pwfact`，R7B）。
/// 正文字（sans）字重 500、10.5pt、行距 1.6、`ink2`；加粗处字重 900、`ink`（不用荧光黄，免得和价钱抢）；左对齐、占满宽、会折行。
/// 订阅页（99 / 102 / 111 / 146）和设置 › 订阅没订过那一档（134）都用它，Duo 的订阅页以后也用；
/// 上边距不写在这里，由调用处用 `.stMargin(top:)` 给（订阅页 8，134 是 12）。
struct PaywallFact: View {
    let text: String
    let bold: [String]

    var body: some View {
        STRich.text(STRich.runs(text, bold: bold),
                    boldFont: STType.sans(.black, 10.5, lh: 1.6).font, boldColor: ST.Color.ink)
            .stType(.sans(.medium, 10.5, lh: 1.6))
            .foregroundStyle(ST.Color.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 顶条（kit.css `.guide`）：左边标或返回钮、中间一句话（一行，放不下就裁）、右边「恢复购买」。
private struct PaywallTopBar: View {
    let lead: PaywallPageModel.Lead
    let title: String
    let restore: String
    var onBack: () -> Void
    var onRestore: () -> Void

    @Environment(\.stEnglish) private var en

    private static let mono = STType.mono(10, bold: true, lh: 1, em: 0.18)
    /// `.guide .st` / `.guide .skip { padding: 7px 8px 6px; border: 2px }`（边在框里面 ⇒ 各加 2）。
    private static let pad = EdgeInsets(top: 9, leading: 10, bottom: 8, trailing: 10)

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            leadView
            Text(verbatim: title)
                .stType(.sans(.black, 14, lh: 1, em: en ? 0.02 : 0.08))
                .foregroundStyle(ST.Color.ink)
                .stClipLine()
            Button(action: onRestore) { skipLabel(restore, chevron: false) }
                .buttonStyle(STPressStyle())
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 64)
    }

    @ViewBuilder private var leadView: some View {
        switch lead {
        case .tag(let text):
            Text(verbatim: text)
                .stType(Self.mono)
                .foregroundStyle(ST.Color.black)
                .lineLimit(1)
                .fixedSize()
                .padding(Self.pad)
                .background(ST.Color.lime)
                .stBorder(2, ST.Color.black)
        case .back(let text):
            Button(action: onBack) { skipLabel(text, chevron: true) }
                .buttonStyle(STPressStyle())
        }
    }

    /// `.guide .skip`（灰底灰边的小钮）；`.bk` 前面带一个 11pt 的「‹」。
    private func skipLabel(_ text: String, chevron: Bool) -> some View {
        HStack(alignment: .center, spacing: 2) {
            if chevron { STIcon("chevL", size: 11, strokeWidth: 3) }
            Text(verbatim: text)
                .stType(Self.mono)
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundStyle(ST.Color.ink2)
        .padding(Self.pad)
        .background(ST.Color.panel)
        .stBorder(2, ST.Color.line)
        .stTouchTarget()
    }
}

/// 价钱黑块：最大的数永远是每月要扣的钱数；「首月免费」/「今天扣款」是右上一颗标。
private struct PaywallPriceBlock: View {
    let block: PaywallPageModel.Block

    var body: some View {
        STBlackBlock(k: block.kicker, big: block.big, bigPlaceholder: block.bigPlaceholder, side: block.side,
                     capL: block.capL.map { STStripPart($0) }, capR: block.capR.map { STStripPart($0) }) {
            PaywallBlockCorner(tag: block.tag)
        }
    }
}

/// 黑块右上那颗标，连同小标题那一行上面多出来的 14。
/// 稿图里 `.ob.pw .k { margin-top: 14px }`（本意是「INCLUDED · …」那行小标题）把黑块里面的 `.blk .k` 也选中了：
/// 黑块的小标题那一行比别处的黑块低 14（量的白天稿图 PNG、@2x 折半：99 屏那行字的中线离黑块顶 36.75，72 / 52 两屏是 22.50 / 22.75；
/// 不垫这 14 时实拍是 23.33）。
/// 照稿图。设计层的 `STBlackBlock` 没有这一档，又不归这个单元改：借它右上角的槽位 —— 那一行是 `HStack(alignment: .center)`，
/// 这里把槽位垫高 14、再把自己的中线挪到标的中线上，小标题和标就一起往下 14，黑块跟着高 14。
private struct PaywallBlockCorner: View {
    let tag: PaywallPageModel.BlockTag?

    /// `.ob.pw .k { margin-top: 14px }`。
    static let extraTop: CGFloat = 14
    /// 没有标时占位的高 = 小标题那行字的行盒（`.blk .k { font: 400 11px/1 }`）。
    static let kickerLine: CGFloat = 11

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(width: 0, height: Self.extraTop)
            if let tag {
                STTag(tag.text, style: tag.lime ? .lime : .paper)
            } else {
                Color.clear.frame(width: 0, height: Self.kickerLine)
            }
        }
        .alignmentGuide(VerticalAlignment.center) { d in Self.extraTop + (d.height - Self.extraTop) / 2 }
    }
}

/// 「首月怎么算」/「续上之后」那张小票：行是这一页自己的（上下 4、可以是灰的），别的照设计层的 `STReceipt`。
private struct PaywallHowReceipt: View {
    let how: PaywallPageModel.How

    var body: some View {
        STReceipt(head: how.head, headR: how.headR,
                  lines: how.lines.map { ($0.k, $0.v) },
                  total: (how.totalLabel, how.totalValue),
                  meta: meta) {
            ForEach(Array(how.rows.enumerated()), id: \.offset) { _, row in
                // `.ob.pw .rc .row { padding: 4px 0 }`（订阅页的行上下 4；设计层是 5）
                SubReceiptLine(tm: row.tm, name: row.name, sub: row.sub, amount: row.amount, soft: row.soft, padV: 4)
            }
        }
    }

    private var meta: [(String, String)] {
        guard how.metaL != nil || how.metaR != nil else { return [] }
        return [(how.metaL ?? "", how.metaR ?? "")]
    }
}

/// `.ob .link`：居中一行小字，几段带 2pt 下划线的链接用「 · 」隔开（下划线的画法同设计层 `STObLink`）。
private struct PaywallLinks: View {
    let items: [(String, () -> Void)]

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let t = STType.mono(10, lh: 1.6, em: 0.06)
        let lime = scheme == .light ? ST.Color.hex(0x6F8A00) : ST.Color.lime
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                if i > 0 { Text(verbatim: " · ").stType(t).fixedSize() }
                Button(action: item.1) {
                    Text(verbatim: item.0)
                        .stType(t)
                        .foregroundStyle(lime)
                        .fixedSize()
                        .overlay(alignment: .bottomLeading) { lime.frame(height: 2).offset(y: Self.underlineY(t)) }
                        .stTouchTarget()
                }
                .buttonStyle(STPressStyle())
            }
        }
        .foregroundStyle(ST.Color.ink2)
        .frame(maxWidth: .infinity, alignment: .center)
        .stDefaultMargin(top: 14)
    }

    /// 下划线顶离行盒底的距离（同 `STObLink.underlineY`：基线下 1pt 起、粗 2）。
    private static func underlineY(_ t: STType) -> CGFloat {
        let f = t.ctFont
        let a = CTFontGetAscent(f), d = CTFontGetDescent(f)
        let baselineFromTop = t.lineBox / 2 + (a - d) / 2
        return baselineFromTop + 1 + 2 - t.lineBox
    }
}

// MARK: - 钮那一栏

/// `.dock.col`：上面一行小字（或纸条），下面一排两颗钮（`btrow2`：左纸白窄钮「先不订」，右荧光黄钮占满剩下的），隔 8；
/// 离屏幕底 30、左右 16。底下铺页底色，滚上来的内容不透出来。
private struct PaywallDock: View {
    let model: PaywallPageModel
    let busy: Bool
    var primary: (PaywallPageModel.Action) -> Void
    var decline: () -> Void

    var body: some View {
        STDock {
            VStack(spacing: 8) {
                if let notice = model.notice {
                    PaywallNoticeView(notice: notice)
                } else if let caption = model.caption {
                    SubDockCaption(text: caption.text, bold: caption.bold)
                }
                HStack(spacing: 10) {
                    PaywallDockButton(title: model.exit, kind: .exit, action: decline)
                    PaywallDockButton(title: model.cta.title, kind: model.cta.dim ? .dim : .lime) {
                        primary(model.cta.action)
                    }
                }
                .disabled(busy)
            }
        }
        .padding(.top, 6)                               // `.ob.pw ~ .dock.col { padding-top: 6px }`（原来 8；kit.css 第 1446 行）
        .background(ST.Color.page)
        // 钮那一栏上沿外面 18pt 高的渐变（kit.css 第 1448 行 `::before`：left / right -16px = 铺满屏宽，bottom: 100%）：页面比屏高、往上滑的时候，
        // 内容从它后面滑过去、上沿淡出。画在框外面（background 不参与布局、offset 不改布局），所以 `onGeometryChange` 量出来的 `dockHeight` 不变；不接点击。
        .background(alignment: .top) {
            LinearGradient(colors: [ST.Color.page.opacity(0), ST.Color.page], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.fadeHeight)
                .offset(y: -Self.fadeHeight)
                .allowsHitTesting(false)
        }
    }

    /// 钮那一栏上沿外面那截渐变的高（kit.css 第 1448 行 `height: 18px`）；`PaywallScaffold` 内容最后留的那一截要再加上它。
    static let fadeHeight: CGFloat = 18
}

/// `btrow2` 里的两颗钮：形状、边、切角同设计层 `STButton`（`.bt`，高 54），只是 padding 与字号照 `.btrow2` 那两条
/// （`.bt.exit`：左右 12、字 12、字距 .04em，不撑开；`.bt.lime`：左右 10、撑满剩下的）。`STButton` 没有这两档，这里照它的画法排。
private struct PaywallDockButton: View {
    enum Kind { case exit, lime, dim }

    let title: String
    let kind: Kind
    var action: () -> Void

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .stType(kind == .exit ? .sans(.black, 12, lh: 1, em: 0.04)
                                      : .sans(.black, en ? 14 : 15, lh: 1, em: en ? 0.04 : 0.1))
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(fg)
                .padding(.horizontal, (kind == .exit ? 12 : 10) + 3)      // border-box：padding 在 3px 边里面
                .frame(height: 54)
                .frame(maxWidth: kind == .exit ? nil : .infinity)
                .background(bg)
                .stBorder(3, border)
                .stCutCorner(12)
                .contentShape(STCutCornerShape(cut: 12))
        }
        .buttonStyle(STPressStyle())
        .disabled(kind == .dim)
        .layoutPriority(kind == .exit ? 1 : 0)
    }

    private var fg: Color {
        kind == .dim ? (scheme == .light ? ST.Color.hex(0x8B8A85) : ST.Color.hex(0x777777)) : ST.Color.black
    }
    private var bg: Color {
        switch kind {
        case .exit: return ST.Color.white
        case .lime: return ST.Color.lime
        case .dim: return scheme == .light ? ST.Color.hex(0xD6D4CC) : ST.Color.hex(0x2A2A2E)
        }
    }
    private var border: Color {
        kind == .dim ? (scheme == .light ? ST.Color.hex(0xD6D4CC) : ST.Color.hex(0x2A2A2E)) : ST.Color.black
    }
}

/// `.dock .pnote.warn`：纸白的纸条，3px 黑边、左边 8px 橙条，里面一行小字 + 正文（加粗的那一段 900）。两种主题一样。
/// 和设置 › 订阅那一页的 `SubWarnNote` 不是逐像素一样（这张上下 7 + 3、橙条平盖住左边的黑边；那张上下 10 + 3、橙边两头斜切），S4 合线时没硬并。
private struct PaywallNoticeView: View {
    let notice: PaywallPageModel.NoticeText

    @Environment(\.stEnglish) private var en

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: notice.small)
                .stType(.mono(9, lh: 1.4, em: en ? 0.1 : 0.18))
                .foregroundStyle(ST.Color.hex(0x666666))
                .padding(.bottom, 4)
            STRich.text(STRich.runs(notice.text, bold: notice.bold), boldFont: STType.sans(.black, 12, lh: 1.55).font)
                .stType(.sans(.medium, 12, lh: 1.55))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(ST.Color.black)
        .frame(maxWidth: .infinity, alignment: .leading)
        // padding 7 12 + 边：上下右 3、左 8
        .padding(EdgeInsets(top: 10, leading: 20, bottom: 10, trailing: 15))
        .background(ST.Color.white)
        .stBorder(3, ST.Color.black)
        .overlay(alignment: .leading) { ST.Color.orange.frame(width: 8) }
        .accessibilityElement(children: .combine)
    }
}
