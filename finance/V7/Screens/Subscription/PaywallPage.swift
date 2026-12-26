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
//  iPhone Duo（D6 前半，契约 docs/v7/duo/CONTRACT.md §3.2 末、§6.1、§6.5；稿图 153 / 164）：
//   · 手机（`stPane.kind == .phone`）走 `PaywallScaffold.phoneBody` —— 就是上面那套，一字没动；
//     Duo 族（kind 不是 `.phone`，族在进程里粘住，契约 §2.2）走 `PaywallDuoScaffold`，按 `PaywallLayoutMode` 分四种（文件末尾「Duo」一节）：
//     `.tight` 一格带条（外屏 / 分屏，照 153 收紧）、`.span` 内屏横着撑满两格（164：折痕左边价钱和小票、右边能办的事和两颗钮）、
//     `.roomy` 一格不带条（内屏竖着撑满整块屏 / 兜底，G1-10 = 照手机排，度量读格）。
//   · 开合不丢状态（契约 §5 第 3 条）：Duo 族里三种排法是**同一棵树**（ScrollView + 一个自定义 `PaywallDuoFlow` 布局 + 钉住的钮那一栏），
//     排法只改布局的参数（几列、每块的外边距、字号、字、给不给滚）—— 没有任何 `if 排法 { A } else { B }` 换掉带 ScrollView 的子树。
//     手机 ↔ Duo 只在 `PaywallScaffold.body` 里按族分一次。
//  题 619 A（只在 `\.stTight`，放大显示的 320；手机那一支）：
//   · T1：钮那一排放不下时一步步收 —— 原样 → 价钱钮字距 .04em → 左钮在「，」后折两行 → 价钱钮在「 · 」后折两行 → 左钮在空格处折 → 价钱钮缩字（`PaywallTightButtons`）；
//   · T5：底下那行链接一行放不下 = 最后一段另起一行（`PaywallTightLinks`）；
//   · 滚动内容和钮那一栏钉死宽 = 窗口宽，哪一样再撑宽也不拖着整页走（`PaywallTightWidth`）。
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
                // 点过同意、自己在设置里关掉的人点「开始订阅」：先把同意记回去再办（POST-1.0 1.8；要库才发得出 `settingsChanged`，同设置里那颗开关）。
                controller.consentGate.recordConsent = { _ = SettingsConsentToggle.set(true, context: context) }
            }
            .task {
                // 同意卡点了「好，可以」之后出来的这一张（来路 = 同意卡）：先取走那张一次性的纸条（视图可能被建不止一次，取了就清），
                // 价钱取到之后替他按刚才那颗钮。⛔ 不放在 .task 本身里办：页面一被盖住 / 离开 .task 就被取消，而苹果的弹层不该跟着被取消，
                // 所以另起一个不跟视图走的 Task（同下面几颗钮的写法）。
                let auto = PaywallAutoStart.take(for: source)
                await controller.appeared()
                if let auto { Task { await controller.start(auto) } }
            }
            .onChange(of: controller.center.snapshot.cloudEntitled) { _, entitled in
                if entitled { controller.entitledElsewhere() }
            }
            .onDisappear { PaywallRouting.pageDisappeared(router: router, center: controller.center) }
    }

    /// 左上「‹」后面的字 = 来的那一页的名字。引导里退出 = 进街区，所以写「街区」。
    /// 频道读 `router.backLabelChannel`（D6）：一格 = `channel`（逐字是原来那个），两格 = 右格的频道（`mainChannel`）——
    /// 订阅页压在掌柜层的最底下时，返回 = 退掌柜栈、露出右格那一栈，所以写右格的名字（契约 §3.2 末）。
    private func backLabel(_ lang: String) -> String {
        if source == .onboarding { return STChannel.street.title(english: !lang.hasPrefix("zh")) }
        return KeeperFormat.backLabel(path: router.path, channel: router.backLabelChannel, lang: lang)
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
    @Environment(\.stPane) private var pane
    @Environment(\.stTight) private var tight

    /// 手机 / Duo 只在这里按族分一次（族粘住，契约 §2.2、§5 第 3 条的例外）；手机那一支是 `phoneBody`，原来的 body 一字没动。
    var body: some View {
        if pane.kind == .phone {
            phoneBody
        } else {
            PaywallDuoScaffold(model: model, busy: busy, actions: actions)
        }
    }

    private var phoneBody: some View {
        ZStack(alignment: .bottom) {
            ScrollView(.vertical) {
                STFlow {
                    PaywallContent(model: model, busy: busy, actions: actions)
                    // 钮那一栏的高 + 它上沿外面那 18 的渐变：往上滑到底时最后一行（有优惠码 · 条款 · 隐私）要完整露在渐变上面、不被淡掉。
                    Color.clear.frame(height: dockHeight + PaywallDock.fadeHeight)
                }
                .padding(.leading, ST.M.pageLeading)
                .padding(.trailing, ST.M.pageTrailing)
                .modifier(PaywallTightWidth(on: tight))
            }
            .scrollIndicators(.hidden)
            // 上下都贴屏幕边：钮那一栏是从屏幕底量的（离底 30），内容最后留的那一截也得从屏幕底算，不然多留出 home 条那一截。
            .ignoresSafeArea(.container, edges: .vertical)
            PaywallDock(model: model, busy: busy, primary: actions.primary, decline: actions.decline)
                .modifier(PaywallTightWidth(on: tight))
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { dockHeight = $0 }
                .ignoresSafeArea(.container, edges: .bottom)
        }
        .background(ST.Color.page.ignoresSafeArea())
    }
}

/// 320 上把宽钉成窗口宽（题 619 A 第 1 处的保险）；别的屏原样。
private struct PaywallTightWidth: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on, let width = STNarrow.currentWindowWidth() {
            content.frame(width: width)
        } else {
            content
        }
    }
}

// MARK: - 内容

private struct PaywallContent: View {
    let model: PaywallPageModel
    let busy: Bool
    let actions: PaywallActions

    @Environment(\.stTight) private var tight

    private var linkItems: [(String, () -> Void)] {
        [(model.haveCode, actions.redeem), (model.terms, actions.terms), (model.privacy, actions.privacy)]
    }

    @ViewBuilder private var links: some View {
        if tight {
            PaywallTightLinks(items: linkItems)
        } else {
            PaywallLinks(items: linkItems)
        }
    }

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
            PaywallRenewNote(text: model.note, blocks: model.noteBlocks)
                .stMargin(top: 6)                       // `.ob.pw .note`：8 → 6（kit.css 第 1444 行）
            links
                .disabled(busy)
                .stMargin(top: 6)
        }
    }
}

/// 订阅页上自动续的说明（`.note`）：402 及更宽 = 原来的 `STNote`；窄屏上放不下一行时，路径里界面上的名字（「设置」「Apple 账户」「订阅」）一整块不拆、
/// 「›」留在上一行行尾不出现在行首（W3，设计 D/answers.md 2.5：146 中「…在 iPhone「设置 ›」/「Apple 账户 › 订阅」里随时能取消。」）；
/// 整句末行不留孤字（W2）。系统自己折得合规的，还是原来那个 `Text`，一个像素不挪；读屏标签 = 原句。
struct PaywallRenewNote: View {
    let text: String
    var blocks: [String] = []

    private static let style = STType.mono(10, lh: 1.6, em: 0.04)

    /// 所有宽都走折行件（505）：402 及更宽 `wideJudged: true`（系统折得合规、判不准、或按规矩排要多占一行都留原样；窄屏不看它）。
    var body: some View {
        STFoldText(text, style: Self.style, blocks: blocks, avoidOrphan: true, hyphen: .whenSplit, glueArrows: true, wideJudged: true,
                   original: Text(verbatim: text).stType(Self.style))
            .foregroundStyle(ST.Color.ink3)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .stDefaultMargin(top: 12)
    }
}

/// 订阅页上「联网时，你说的话和查到的账会发给掌柜 AI……」那一段（kit.css `.pwfact`，R7B）。
/// 正文字（sans）字重 500、10.5pt、行距 1.6、`ink2`；加粗处字重 900、`ink`（不用荧光黄，免得和价钱抢）；左对齐、占满宽、会折行。
/// 订阅页（99 / 102 / 111 / 146）和设置 › 订阅没订过那一档（134）都用它，Duo 的订阅页以后也用；
/// 上边距不写在这里，由调用处用 `.stMargin(top:)` 给（订阅页 8，134 是 12）。
struct PaywallFact: View {
    let text: String
    let bold: [String]
    /// 字号与行距倍数：默认就是手机上的 10.5 / 1.6；Duo 才传别的（外屏 1.5、英文 10；内屏右格 12 / 1.7，kit.css 第 1456 / 1461 / 1462 行）。
    var size: CGFloat = 10.5
    var line: CGFloat = 1.6

    var body: some View {
        STRich.text(STRich.runs(text, bold: bold),
                    boldFont: STType.sans(.black, size, lh: line).font, boldColor: ST.Color.ink)
            .stType(.sans(.medium, size, lh: line))
            .foregroundStyle(ST.Color.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 顶条（kit.css `.guide`）：左边标或返回钮、中间一句话（一行，放不下就裁）、右边「恢复购买」。
struct PaywallTopBar: View {
    let lead: PaywallPageModel.Lead
    let title: String
    let restore: String
    /// 左边那颗荧光黄的标「订阅」藏掉（Duo 外屏的英文，kit.css 第 1299 行 `.duo.out .ob.pw .guide .st { display: none }`）；返回钮不受影响。手机不传 = false。
    var hidesTag = false
    var onBack: () -> Void
    var onRestore: () -> Void

    @Environment(\.stEnglish) private var en
    /// 顶条离顶（手机 64、SE 30）；Duo 流外面还套着 `.stMargin(top: spec.guideTop)`，覆盖优先，那一支不受影响。
    @Environment(\.stPane) private var pane

    private static let mono = STType.mono(10, bold: true, lh: 1, em: 0.18)
    /// `.guide .st` / `.guide .skip { padding: 7px 8px 6px; border: 2px }`（边在框里面 ⇒ 各加 2）。
    private static let pad = EdgeInsets(top: 9, leading: 10, bottom: 8, trailing: 10)

    private var showsLead: Bool {
        guard hidesTag, case .tag = lead else { return true }
        return false
    }

    var body: some View {
        PaywallTopBarRow {
            if showsLead { leadView }
        } title: {
            Text(verbatim: title)
                .stType(.sans(.black, 14, lh: 1, em: en ? 0.02 : 0.08))
                .foregroundStyle(ST.Color.ink)
        } trailing: {
            Button(action: onRestore) { skipLabel(restore, chevron: false) }
                .buttonStyle(STPressStyle())
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: pane.guideTop)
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

/// 顶条那一行：左边标或返回钮、中间一句话、右边「恢复购买」。
/// 402 及更宽 = 原来的 HStack（标题一行、放不下裁掉，一个像素不变）。
/// 窄屏（窗口宽 < 402，DA §5 99 / 102）：三件一行放得下 = 还是原来那个 HStack（`ViewThatFits` 的第一支，一个像素不变）；
/// 放不下 = 第一行两端是左边的标和「Restore」，标题掉到第二行、靠左、原字号、不裁（顶条高一行；两行之间留 8，和一行里三件之间的间距同一个数）。
private struct PaywallTopBarRow<Lead: View, Title: View, Trailing: View>: View {
    @Environment(\.stNarrow) private var narrow
    private let lead: Lead
    private let title: Title
    private let trailing: Trailing

    init(@ViewBuilder _ lead: () -> Lead, @ViewBuilder title: () -> Title, @ViewBuilder trailing: () -> Trailing) {
        self.lead = lead()
        self.title = title()
        self.trailing = trailing()
    }

    var body: some View {
        if narrow {
            ViewThatFits(in: .horizontal) {
                oneRow
                twoRows
            }
        } else {
            oneRow
        }
    }

    /// 原来的一行（标题 `stClipLine`：一行、超出直接裁）。
    private var oneRow: some View {
        HStack(alignment: .center, spacing: 8) {
            lead
            title.stClipLine()
            trailing
        }
    }

    private var twoRows: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                lead
                Spacer(minLength: 0)
                trailing
            }
            title.fixedSize()
        }
    }
}

/// 价钱黑块：最大的数永远是每月要扣的钱数；「首月免费」/「今天扣款」是右上一颗标。
private struct PaywallPriceBlock: View {
    let block: PaywallPageModel.Block
    /// 黑块上下各收 4（Duo 外屏，kit.css 第 1452 行）。手机不传 = false，走原来的 `STBlackBlock`。
    var compact = false

    var body: some View {
        if compact {
            PaywallCompactBlock(block: block)
        } else {
            STBlackBlock(k: block.kicker, big: block.big, bigPlaceholder: block.bigPlaceholder, side: block.side,
                         capL: block.capL.map { STStripPart($0) }, capR: block.capR.map { STStripPart($0) }) {
                PaywallBlockCorner(tag: block.tag)
            }
        }
    }
}

/// 黑块右上那颗标，连同小标题那一行上面多出来的 14。
/// 稿图里 `.ob.pw .k { margin-top: 14px }`（本意是「INCLUDED · …」那行小标题）把黑块里面的 `.blk .k` 也选中了：
/// 黑块的小标题那一行比别处的黑块低 14（量的白天稿图 PNG、@2x 折半：99 屏那行字的中线离黑块顶 36.75，72 / 52 两屏是 22.50 / 22.75；
/// 不垫这 14 时实拍是 23.33）。
/// 照稿图。设计层的 `STBlackBlock` 没有这一档，又不归这个单元改：借它右上角的槽位 —— 那一行是 `HStack(alignment: .center)`，
/// 这里把槽位垫高 14、再把自己的中线挪到标的中线上，小标题和标就一起往下 14，黑块跟着高 14。
/// 垫多少是 `extraTop` 参数：默认 14 = 手机原样（`PaywallPriceBlock` 里走设计层原件的那几支一字不动）；Duo 外屏那一支（`PaywallCompactBlock`）传 8 ——
/// kit.css 第 1456 行 `.duo.out .ob.pw .k { margin-top: 8px }`（同一个选择器也选中黑块里的 `.k`；比第 1242 行的 10 晚、盖过它），
/// 实拍量过（Duo 外屏 153，改 8 之前 / 之后）：黑块外框（含 3pt 边）高 155.67 → 149.67，稿图 150；小标题那一行和它下面的一切整体上移 6.00 = 14 − 8，块顶和底下钉着的钮不动。
private struct PaywallBlockCorner: View {
    let tag: PaywallPageModel.BlockTag?
    /// 小标题那一行上面垫多少；不传 = 手机的 14。
    var extraTop: CGFloat = PaywallBlockCorner.phoneExtraTop

    /// 手机：`.ob.pw .k { margin-top: 14px }`。
    static let phoneExtraTop: CGFloat = 14
    /// Duo 外屏：kit.css 第 1456 行 `.duo.out .ob.pw .k { margin-top: 8px }`。
    static let compactExtraTop: CGFloat = 8
    /// 没有标时占位的高 = 小标题那行字的行盒（`.blk .k { font: 400 11px/1 }`）。
    static let kickerLine: CGFloat = 11

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(width: 0, height: extraTop)
            if let tag {
                STTag(tag.text, style: tag.lime ? .lime : .paper)
            } else {
                Color.clear.frame(width: 0, height: Self.kickerLine)
            }
        }
        .alignmentGuide(VerticalAlignment.center) { [extraTop] d in extraTop + (d.height - extraTop) / 2 }
    }
}

/// 「首月怎么算」/「续上之后」那张小票：行是这一页自己的（上下 4、可以是灰的），别的照设计层的 `STReceipt`。
private struct PaywallHowReceipt: View {
    let how: PaywallPageModel.How
    /// 行上下内边距（手机 4）；每行的小字、小票底下那行 meta 给不给（手机都给）。Duo 外屏两样都不给（kit.css 第 1239 / 1297 行）。
    var padV: CGFloat = 4
    var showsSub = true
    var showsMeta = true

    var body: some View {
        STReceipt(head: how.head, headR: how.headR,
                  lines: how.lines.map { ($0.k, $0.v) },
                  total: (how.totalLabel, how.totalValue),
                  meta: meta) {
            ForEach(Array(how.rows.enumerated()), id: \.offset) { _, row in
                // `.ob.pw .rc .row { padding: 4px 0 }`（订阅页的行上下 4；设计层是 5）
                SubReceiptLine(tm: row.tm, name: row.name, sub: showsSub ? row.sub : nil, amount: row.amount, soft: row.soft, padV: padV)
            }
        }
    }

    private var meta: [(String, String)] {
        guard showsMeta, how.metaL != nil || how.metaR != nil else { return [] }
        return [(how.metaL ?? "", how.metaR ?? "")]
    }
}

/// `.ob .link`：居中一行小字，几段带 2pt 下划线的链接用「 · 」隔开（下划线的画法同设计层 `STObLink`）。
private struct PaywallLinks: View {
    let items: [(String, () -> Void)]
    /// 靠左排（Duo 内屏右格，kit.css 第 1252 行 `text-align: left`）；手机居中。
    var leading = false
    /// 这一行后面还有下一行（320 上拆两行的第一行）：末尾带一个「 ·」。
    var trailingDot = false
    /// 两行时触区朝哪边长（上一行朝上、下一行朝下，两行的触区不叠）；nil = 原来的、四周一样。
    var hitGrows: VerticalEdge?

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
                        .modifier(PaywallLinkHit(grows: hitGrows))
                }
                .buttonStyle(STPressStyle())
            }
            if trailingDot { Text(verbatim: " ·").stType(t).fixedSize() }
        }
        .foregroundStyle(ST.Color.ink2)
        .frame(maxWidth: .infinity, alignment: leading ? .leading : .center)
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

/// 链接那一段的触区：原来 = `stTouchTarget()`（最小 44、居中往外长）；320 上拆两行时上一行只朝上长、下一行朝下长（起点在两行中间那条缝的上沿），两行的触区不叠。
private struct PaywallLinkHit: ViewModifier {
    let grows: VerticalEdge?

    func body(content: Content) -> some View {
        if let grows {
            content.contentShape(PaywallLinkHitShape(grows: grows))
        } else {
            content.stTouchTarget()
        }
    }
}

struct PaywallLinkHitShape: Shape {
    let grows: VerticalEdge
    var minSide: CGFloat = 44
    /// 320 上两行链接的行距。下一行的触区把它也算进去：那一行下沿到钮那一栏的上沿只有 18（`PaywallDock.fadeHeight`），
    /// 整个朝下长要 28、多出来的会被那一栏盖住点不着。
    static let rowGap: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        let width = max(rect.width, minSide), height = max(rect.height, minSide)
        let y = grows == .top ? rect.maxY - height : rect.minY - Self.rowGap
        return Path(CGRect(x: rect.midX - width / 2, y: y, width: width, height: height))
    }
}

/// 320 上的链接行（题 619 A · T5）：一行放得下 = 原来那一行；放不下最后一段另起一行、都居中。
private struct PaywallTightLinks: View {
    let items: [(String, () -> Void)]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            PaywallLinks(items: items)
            VStack(spacing: PaywallLinkHitShape.rowGap) {
                PaywallLinks(items: Array(items.dropLast()), trailingDot: true, hitGrows: .top)
                PaywallLinks(items: Array(items.suffix(1)), hitGrows: .bottom)
            }
        }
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
    /// 钮上面那行小字的字号与字距（em）：手机 10 / .04；Duo 外屏的英文 9.5 / 0（kit.css 第 1300 行）。
    var captionSize: CGFloat = 10
    var captionTracking: CGFloat = 0.04

    @Environment(\.stTight) private var tight

    @ViewBuilder private var buttons: some View {
        if tight {
            PaywallTightButtons(exit: model.exit, cta: model.cta, primary: primary, decline: decline)
        } else {
            HStack(spacing: 10) {
                PaywallDockButton(title: model.exit, kind: .exit, action: decline)
                PaywallDockButton(title: model.cta.title, kind: model.cta.dim ? .dim : .lime) {
                    primary(model.cta.action)
                }
            }
        }
    }

    var body: some View {
        STDock {
            VStack(spacing: 8) {
                if let notice = model.notice {
                    PaywallNoticeView(notice: notice)
                } else if let caption = model.caption {
                    SubDockCaption(text: caption.text, bold: caption.bold, size: captionSize, tracking: captionTracking)
                }
                buttons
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
    /// 320 上收到第几步（题 619 A · T1）；nil = 原来的画法。
    var fold: STButtonWrap.Step?
    var action: () -> Void

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    @ViewBuilder private var label: some View {
        if let fold {
            // 字号照原来；价钱钮字距收到 .04em；折两行的画法同 `STButton`
            STButtonWrappedText(title: title, role: kind == .exit ? .side : .main, step: fold,
                                size: kind == .exit ? 12 : (en ? 14 : 15), em: 0.04)
        } else {
            Text(verbatim: title)
                .stType(kind == .exit ? .sans(.black, 12, lh: 1, em: 0.04)
                                      : .sans(.black, en ? 14 : 15, lh: 1, em: en ? 0.04 : 0.1))
                .lineLimit(1)
                .fixedSize()
        }
    }

    var body: some View {
        Button(action: action) {
            label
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

/// 320 上订阅页的两颗钮（题 619 A · T1）：按顺序取第一种放得下的；钮高 54 不变。
private struct PaywallTightButtons: View {
    let exit: String
    let cta: PaywallPageModel.CTA
    var primary: (PaywallPageModel.Action) -> Void
    var decline: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(nil)
            row(.off)       // 价钱钮只收字距
            row(.side)      // 左钮在「，」后折
            row(.both)      // 价钱钮也在「 · 」后折
            row(.narrow)    // 左钮在空格处折
            row(.shrink)    // 价钱钮缩字（不小于 0.75）
        }
    }

    private func row(_ fold: STButtonWrap.Step?) -> some View {
        HStack(spacing: 10) {
            PaywallDockButton(title: exit, kind: .exit, fold: fold, action: decline)
            PaywallDockButton(title: cta.title, kind: cta.dim ? .dim : .lime, fold: fold) {
                primary(cta.action)
            }
        }
    }
}

extension PaywallCopy {
    /// 纸条正文里「…」括起来的整块（含括号），按出现顺序：折行时不拆（`PaywallNoticeView`）。
    static func quotedBlocks(_ text: String) -> [String] {
        var out: [String] = []
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "「"), let close = rest[open...].firstIndex(of: "」") {
            out.append(String(rest[open...close]))
            rest = rest[rest.index(after: close)...]
        }
        return out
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
            // 正文里「」括起来的钮名 / 路径名（「先不订」「恢复购买」）不拆开（W3）：102 中 402 上原来折成「…点「先不 / 订」。」；
            // 402 及更宽 `wideJudged`（系统折得合规的还是原来那个视图，一个像素不挪）。
            STPaperNoteText(text: STStripPart(notice.text, bold: notice.bold), size: 12, blocks: PaywallCopy.quotedBlocks(notice.text))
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

// MARK: - Duo（iPhone Duo 适配 D6 前半：稿图 153 外屏一格 / 164 内屏撑满两格）

/// 订阅页在这一格里怎么排。只看这一格的度量（`\.stPane`），不看机型、不看朝向、不看姿态（契约 §0-4）。
enum PaywallLayoutMode: Equatable, Sendable {
    /// 手机：`kind == .phone`，走 `PaywallScaffold.phoneBody`（原来那套，一字没动）。
    case phone
    /// Duo 一格、贴着条（外屏、分屏）：照 153 收紧，整页一屏放得下。
    case tight
    /// Duo 一格、不贴条（内屏竖着撑满整块屏、plain 兜底）：照手机的排法（契约 §10 Q3 = A、G1-10），页边距和顶上让多少读格里的。
    case roomy
    /// Duo 内屏横着撑满两格（D4 给 `kind == .span` 与 `crease`，D4-NOTES ⑧-1）：照 164，折痕左边价钱和那张小票、右边能办的事和两颗钮。
    case span

    static func of(_ pane: STPaneMetrics) -> PaywallLayoutMode {
        switch pane.kind {
        case .phone: return .phone
        case .span: return .span
        case .main, .keeper: return pane.rail != nil ? .tight : .roomy
        }
    }
}

/// 订阅页在 Duo 各种排法下每一块的数（纯值，单测直接比）。每个数旁边写 kit.css 的行号（design/v7-street/mockups/kit.css）。
/// 手机和 `.roomy` 用同一组数 —— 都是手机代码里写的那几个（99 屏），所以 `.roomy` 在顶上让多少之外和手机一样。
struct PaywallDuoSpec: Equatable, Sendable {
    var mode: PaywallLayoutMode
    /// 顶条离顶（`.guide { margin-top }`）
    var guideTop: CGFloat
    /// 英文把顶条左边那颗标「订阅」藏掉
    var hidesLeadTag: Bool
    var blockTop: CGFloat
    /// 价钱黑块上下各收 4
    var blockCompact: Bool
    var receiptTop: CGFloat
    var rowPadV: CGFloat
    var showsRowSub: Bool
    var showsReceiptMeta: Bool
    /// `.ob.pw .k { margin-top }`（「ONLINE · 联网掌柜能办的」那行）
    var kickerTop: CGFloat
    var chipSize: CGFloat
    /// 小标签左右 / 上下内边距（连 2pt 边）
    var chipHPad: CGFloat
    var chipVPad: CGFloat
    /// 小标签收成一行、横着滑
    var chipsScroll: Bool
    var factTop: CGFloat
    var factSize: CGFloat
    var factLine: CGFloat
    var noteTop: CGFloat
    var noteSize: CGFloat
    var noteLine: CGFloat
    var noteTracking: CGFloat
    var linksTop: CGFloat
    var linksLeading: Bool
    /// 钮上面那行小字
    var captionSize: CGFloat
    var captionTracking: CGFloat

    static func make(pane: STPaneMetrics, english en: Bool) -> PaywallDuoSpec {
        let mode = PaywallLayoutMode.of(pane)
        switch mode {
        case .tight: return tight(english: en)
        case .span: return span
        case .phone, .roomy: return roomy(mode: mode, guideTop: pane.guideTop)
        }
    }

    /// 手机上写的数（`PaywallContent` / `PaywallScaffold`）；顶条离顶读格里的 `guideTop`（手机 64，竖着撑满 = 64 − 54 + 上安全区）。
    private static func roomy(mode: PaywallLayoutMode, guideTop: CGFloat) -> PaywallDuoSpec {
        PaywallDuoSpec(mode: mode, guideTop: guideTop, hidesLeadTag: false,
                       blockTop: 12, blockCompact: false, receiptTop: 12, rowPadV: 4, showsRowSub: true, showsReceiptMeta: true,
                       kickerTop: 11, chipSize: 10, chipHPad: 11, chipVPad: 8, chipsScroll: false,
                       factTop: 8, factSize: 10.5, factLine: 1.6,
                       noteTop: 6, noteSize: 10, noteLine: 1.6, noteTracking: 0.04,
                       linksTop: 6, linksLeading: false, captionSize: 10, captionTracking: 0.04)
    }

    /// 153（外屏一格）。最后生效的是 kit.css 第 1452–1459 行那一组（11-17 加的，盖过前面第 1235–1244、1297–1299 行的旧数）；UI-SPEC §3.27 末：
    /// 「价钱黑块上下各收 4，小票每行上下从 6 收到 4，几处间距各收 2，整页还是一屏放得下」。
    private static func tight(english en: Bool) -> PaywallDuoSpec {
        PaywallDuoSpec(mode: .tight,
                       guideTop: 8,                                   // 第 1236 行 `.duo.out .ob.pw .guide { margin-top: 8px }`
                       hidesLeadTag: en,                              // 第 1299 行（英文）
                       blockTop: 8, blockCompact: true,               // 第 1452 行 `margin-top: 8px; padding: 8px 14px 8px`
                       receiptTop: 8,                                 // 第 1453 行
                       rowPadV: 4,                                    // 第 1454 行
                       showsRowSub: false,                            // 第 1297 行 `.rc .row .n small { display: none }`
                       showsReceiptMeta: false,                       // 第 1239 行 `.rc .meta { display: none }`
                       kickerTop: 8,                                  // 第 1455 行
                       chipSize: 10, chipHPad: 11, chipVPad: 8,       // 小标签照旧（第 1242–1243 行只改成一行不换行）
                       chipsScroll: true,
                       factTop: 6, factSize: en ? 10 : 10.5, factLine: 1.5,                       // 第 1456 行；英文第 1462 行
                       noteTop: 4, noteSize: en ? 9.5 : 10, noteLine: 1.6, noteTracking: en ? 0 : 0.04,   // 第 1457 行；英文第 1459 行
                       linksTop: 4, linksLeading: false,              // 第 1458 行
                       captionSize: en ? 9.5 : 10, captionTracking: en ? 0 : 0.04)               // 英文第 1300 行
    }

    /// 164（内屏撑满两格）：左半 `.dpwa`、右半 `.dpwb`（kit.css 第 1246–1253、1461 行）。左半价钱和小票照手机的数（`.ob.pw .blk / .rc` 12），右半的几样放大。
    private static let span = PaywallDuoSpec(
        mode: .span,
        guideTop: 20,                                                 // 第 1247 行
        hidesLeadTag: false,
        blockTop: 12, blockCompact: false, receiptTop: 12, rowPadV: 4, showsRowSub: true, showsReceiptMeta: true,
        kickerTop: 92,                                                // 第 1249 行
        chipSize: 12, chipHPad: 12 + 2, chipVPad: 8 + 2, chipsScroll: false,   // 第 1250 行 `font-size: 12px; padding: 8px 12px`（边 2 在里面）
        factTop: 16, factSize: 12, factLine: 1.7,                     // 第 1461 行
        noteTop: 18, noteSize: 11, noteLine: 1.8, noteTracking: 0.04, // 第 1251 行
        linksTop: 14, linksLeading: true,                             // 第 1252 行
        captionSize: 10, captionTracking: 0.04)

    /// 钮那一栏用的度量：撑满两格时它只在右半（kit.css 第 1253 行 `.dock { left: 20px }` —— 离折痕 20 = 折痕框的右缘），
    /// `STDock` 读 `pageLeading` 当左边距，所以把它换成折痕右缘；别的字段不动。其余排法原样。
    static func dockPane(_ pane: STPaneMetrics) -> STPaneMetrics {
        guard PaywallLayoutMode.of(pane) == .span, let crease = pane.crease else { return pane }
        var p = pane
        p.pageLeading = crease.maxX
        return p
    }
}

// MARK: 列与流（自定义布局的纯数学）

enum PaywallColumn: Hashable, Sendable { case left, right }

struct PaywallColumnKey: LayoutValueKey {
    static let defaultValue = PaywallColumn.left
}

extension View {
    /// 这一块在撑满两格时放左半还是右半（一格时没用）。只有 `PaywallDuoFlow` 读。
    /// 题 530 = A：撑满时这一块也按自己那一半那一格的宽判窄屏（`STSpanHalfNarrow`；没撑满时原样读上面传下来的 `\.stNarrow`）。`layoutValue` 仍在最外层。
    func paywallColumn(_ column: PaywallColumn) -> some View {
        modifier(STSpanHalfNarrow(half: column == .right ? .right : .left))
            .layoutValue(key: PaywallColumnKey.self, value: column)
    }
}

/// 一格里放字的横向范围（`x` 从页的左边量，含页边距）。
struct PaywallColumns: Equatable, Sendable {
    struct Strip: Equatable, Sendable {
        var x: CGFloat
        var width: CGFloat
    }

    var left: Strip
    /// 只有撑满两格才有（折痕右边到页右边距）；一格 = nil，两列并成一列。
    var right: Strip?

    /// 164 左半的左边距：kit.css 第 1246 行 `.duo.inl .dpane.lead.dpwa .ob.pw { padding: 0 20px 0 22px }`。
    static let spanLeftInset: CGFloat = 22

    /// - 一格：`[leading, width − trailing]`（页边距读格里的，Duo 16 / 12）。
    /// - 撑满两格：左半 `[22, 折痕左缘]`、右半 `[折痕右缘, width − trailing]`。
    ///   折痕框是系统的 division（实测 40 宽，左右 margins 各 20，契约 §2.4）—— 稿图 164 左半右边距 20、右半左边距 20 就是离折痕线的那 20，
    ///   所以这里折痕两边**不再另加**空（折痕左缘 455.5 / 右缘 495.5 正好落在稿图的 455 / 496 上）。
    ///   `crease` 是 nil（不该发生）就当页中间一条 40 宽的。
    static func make(mode: PaywallLayoutMode, leading: CGFloat, trailing: CGFloat, crease: CGRect?, width: CGFloat) -> PaywallColumns {
        guard mode == .span else {
            return PaywallColumns(left: Strip(x: leading, width: max(0, width - leading - trailing)), right: nil)
        }
        let c = crease ?? CGRect(x: width / 2 - 20, y: 0, width: 40, height: 0)
        let l = Strip(x: spanLeftInset, width: max(0, c.minX - spanLeftInset))
        let r = Strip(x: c.maxX, width: max(0, width - trailing - c.maxX))
        return PaywallColumns(left: l, right: r)
    }

    func strip(for column: PaywallColumn) -> Strip {
        column == .right ? (right ?? left) : left
    }
}

struct PaywallFlowInput: Equatable {
    var column: PaywallColumn
    var top: CGFloat
    var bottom: CGFloat
    var size: CGSize
}

struct PaywallFlowOutput: Equatable {
    /// 每一块的框（从布局原点量）
    var frames: [CGRect]
    var height: CGFloat
}

enum PaywallFlowMath {
    /// 一列的光标：照 `STFlow` 的块级流排，相邻两块之间取「外边距折叠」后的值（`STFlow.collapse`），最后加上最后一块的下外边距。
    private struct Cursor {
        var y: CGFloat = 0
        var prevBottom: CGFloat?

        mutating func place(top: CGFloat, bottom: CGFloat, height: CGFloat) -> CGFloat {
            y += prevBottom.map { STFlow.collapse($0, top) } ?? top
            let at = y
            y += height
            prevBottom = bottom
            return at
        }

        var total: CGFloat { y + (prevBottom ?? 0) }
    }

    /// 一格（`columns.right == nil`）：全部块按声明的次序排成一列（不看每块声明的左右）。
    /// 撑满两格：声明左的排左列、声明右的排右列，各自从上往下；总高 = 两列里高的那一列。
    static func arrange(columns: PaywallColumns, inputs: [PaywallFlowInput]) -> PaywallFlowOutput {
        var left = Cursor()
        var right = Cursor()
        var frames: [CGRect] = []
        for input in inputs {
            let strip = columns.strip(for: input.column)
            let y: CGFloat
            if columns.right != nil && input.column == .right {
                y = right.place(top: input.top, bottom: input.bottom, height: input.size.height)
            } else {
                y = left.place(top: input.top, bottom: input.bottom, height: input.size.height)
            }
            frames.append(CGRect(x: strip.x, y: y, width: strip.width, height: input.size.height))
        }
        return PaywallFlowOutput(frames: frames, height: max(left.total, right.total))
    }
}

/// Duo 订阅页的内容：一个布局管所有块（契约 §5 第 3 条：三种排法同一棵树，只改这个布局的参数）。
/// 每块用 `.stMargin(top:)` 给外边距、`.paywallColumn(_:)` 说自己在撑满两格时放哪一半；横向位置与宽由布局按 `PaywallColumns` 给。
struct PaywallDuoFlow: Layout {
    var mode: PaywallLayoutMode
    var leading: CGFloat
    var trailing: CGFloat
    var crease: CGRect?

    private func arrange(width: CGFloat, subviews: Subviews) -> PaywallFlowOutput {
        let columns = PaywallColumns.make(mode: mode, leading: leading, trailing: trailing, crease: crease, width: width)
        let inputs = subviews.map { (sv: LayoutSubview) -> PaywallFlowInput in
            let margins = sv.stMargins
            let column = sv[PaywallColumnKey.self]
            let size = sv.sizeThatFits(ProposedViewSize(width: columns.strip(for: column).width, height: nil))
            return PaywallFlowInput(column: column, top: margins.top, bottom: margins.bottom, size: size)
        }
        return PaywallFlowMath.arrange(columns: columns, inputs: inputs)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 0
        return CGSize(width: width, height: arrange(width: width, subviews: subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let out = arrange(width: bounds.width, subviews: subviews)
        for (i, sv) in subviews.enumerated() {
            let f = out.frames[i]
            sv.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), anchor: .topLeading,
                     proposal: ProposedViewSize(width: f.width, height: f.height))
        }
    }
}

// MARK: 页

/// Duo 的整页架子：和手机那套同一个骨架（能滚的内容 + 钉在底下的钮那一栏），内容换成 `PaywallDuoFlow`。
private struct PaywallDuoScaffold: View {
    let model: PaywallPageModel
    var busy: Bool
    var actions: PaywallActions

    @Environment(\.stPane) private var pane
    @Environment(\.stEnglish) private var en
    @State private var dockHeight: CGFloat = 30 + 54 + 8 + 15

    var body: some View {
        let spec = PaywallDuoSpec.make(pane: pane, english: en)
        ZStack(alignment: .bottom) {
            ScrollView(.vertical) {
                // 钮那一栏的高 + 它上沿外面那 18 的渐变：同手机，往上滑到底时最后一行要完整露在渐变上面。
                PaywallDuoPage(model: model, busy: busy, actions: actions, spec: spec,
                               reserve: dockHeight + PaywallDock.fadeHeight)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(.container, edges: .vertical)
            PaywallDock(model: model, busy: busy, primary: actions.primary, decline: actions.decline,
                        captionSize: spec.captionSize, captionTracking: spec.captionTracking)
                .environment(\.stPane, PaywallDuoSpec.dockPane(pane))
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { dockHeight = $0 }
                .ignoresSafeArea(.container, edges: .bottom)
        }
        .background(ST.Color.page.ignoresSafeArea())
    }
}

/// `PaywallContent` 的 Duo 版：块的次序、字、动作和手机那页一样；外边距、字号、给不给小字、放哪一半读 `spec`。
private struct PaywallDuoPage: View {
    let model: PaywallPageModel
    let busy: Bool
    let actions: PaywallActions
    let spec: PaywallDuoSpec
    /// 内容最后留给钮那一栏的高
    let reserve: CGFloat

    @Environment(\.stPane) private var pane

    var body: some View {
        PaywallDuoFlow(mode: spec.mode, leading: pane.pageLeading, trailing: pane.pageTrailing, crease: pane.crease) {
            PaywallTopBar(lead: model.lead, title: model.title, restore: model.restore, hidesTag: spec.hidesLeadTag,
                          onBack: actions.decline, onRestore: actions.restore)
                .disabled(busy)
                .stMargin(top: spec.guideTop)
                .paywallColumn(.left)
            PaywallPriceBlock(block: model.block, compact: spec.blockCompact)
                .stMargin(top: spec.blockTop)
                .paywallColumn(.left)
            if let how = model.how {
                PaywallHowReceipt(how: how, padV: spec.rowPadV, showsSub: spec.showsRowSub, showsMeta: spec.showsReceiptMeta)
                    .stMargin(top: spec.receiptTop)
                    .paywallColumn(.left)
            }
            STObKicker(model.includedKicker)
                .stMargin(top: spec.kickerTop)
                .paywallColumn(.right)
            PaywallChips(items: model.chips, spec: spec)
                .paywallColumn(.right)
            PaywallFact(text: model.fact.text, bold: model.fact.bold, size: spec.factSize, line: spec.factLine)
                .stMargin(top: spec.factTop)
                .paywallColumn(.right)
            PaywallNote(text: model.note, blocks: model.noteBlocks, size: spec.noteSize, line: spec.noteLine, tracking: spec.noteTracking)
                .stMargin(top: spec.noteTop)
                .paywallColumn(.right)
            PaywallLinks(items: [(model.haveCode, actions.redeem), (model.terms, actions.terms), (model.privacy, actions.privacy)],
                         leading: spec.linksLeading)
                .disabled(busy)
                .stMargin(top: spec.linksTop)
                .paywallColumn(.right)
            Color.clear.frame(height: reserve)
                .paywallColumn(.right)
        }
    }
}

// MARK: Duo 用的三个小件（设计层的对应件没有这几档，设计层不归这一单改，所以在这一页里各写一个只给 Duo 用）

/// 「ONLINE · 联网掌柜能办的」下面那排小标签：设计层 `STFilters` 的字号 / 内边距是写死的、也不会收成一行，Duo 要 12pt（164）和一行横着滑（153）。
/// 样子照 `STFilters` 页面上（不在弹层里）那一档抄：白天白底 #D6D4CC 边、夜街 panel / line、字 ink2、2pt 边、两种主题都不选中。
/// 整排是一个横向 `ScrollView`，**收成一行时能滑，换行排时不能滑**（`scrollDisabled`）—— 两种都是同一个 ScrollView，
/// 内容宽用 `containerRelativeFrame` 的闭包改（一行 = 算出来的一行宽、换行 = 滚动区的宽），所以一格 ↔ 撑满两格开合时这个 ScrollView 不换（契约 §5 第 3 条）。
/// 和手机一样不接点击（只是说明）；横向的滑动手势落在滚动区自己身上。
private struct PaywallChips: View {
    let items: [String]
    let spec: PaywallDuoSpec

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let type = STType.mono(spec.chipSize, bold: true, lh: 1, em: en ? 0 : 0.06)
        let widths = items.map { (t: String) -> CGFloat in STCSSText.width(t, type) + 2 * spec.chipHPad }
        let gaps = 6 * CGFloat(max(0, items.count - 1))
        let rowWidth = widths.reduce(0, +) + gaps
        let scrolls = spec.chipsScroll
        ScrollView(.horizontal) {
            STFlexWrap(spacing: 6, lineSpacing: 6) {
                ForEach(items.indices, id: \.self) { i in
                    chip(items[i], type: type)
                }
            }
            .allowsHitTesting(false)
            .containerRelativeFrame(.horizontal, alignment: .leading) { length, _ in scrolls ? rowWidth : length }
        }
        .scrollDisabled(!scrolls)
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stDefaultMargin(top: 10)
    }

    private func chip(_ title: String, type: STType) -> some View {
        let light = scheme == .light
        return Text(verbatim: title)
            .stType(type)
            .foregroundStyle(ST.Color.ink2)
            .fixedSize()
            .frame(width: STCSSText.width(title, type), alignment: .leading)
            .padding(EdgeInsets(top: spec.chipVPad, leading: spec.chipHPad, bottom: spec.chipVPad, trailing: spec.chipHPad))
            .background(light ? ST.Color.pureWhite : ST.Color.panel)
            .stBorder(2, light ? ST.Color.hex(0xD6D4CC) : ST.Color.line)
    }
}

/// `.note`（设计层 `STNote` 的字号、行距、字距是写死的；Duo 要外屏英文 9.5 / 不加字距、内屏右格 11 / 1.8）。其余同 `STNote`。
/// 题 530 = A：这一格窄（外屏 / 分屏 / 内屏右格，`\.stNarrow`）时照手机窄屏那一份 `PaywallRenewNote` 折：界面上的名字（「设置」「Apple 账户」「订阅」）一整块不拆、
/// 「›」不出现在行首、末行不留孤字；读屏标签 = 原句。不窄（内屏左格 / 竖着）还是原来那一个 `Text`。
private struct PaywallNote: View {
    let text: String
    var blocks: [String] = []
    let size: CGFloat
    let line: CGFloat
    let tracking: CGFloat

    var body: some View {
        let style = STType.mono(size, lh: line, em: tracking)
        Group {
            STFoldText(text, style: style, blocks: blocks, avoidOrphan: true, hyphen: .whenSplit, glueArrows: true, wideJudged: true,
                       original: Text(verbatim: text).stType(style))
        }
        .foregroundStyle(ST.Color.ink3)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .stDefaultMargin(top: 12)
    }
}

/// 价钱黑块上下各收 4（Duo 外屏，kit.css 第 1452 行 `.duo.out .ob.pw .blk { padding: 8px 14px 8px }`）：
/// 设计层 `STBlackBlock` 的上下内边距是写死的 15（= 12 + 3pt 边），没有参数；这一份照它**逐行抄**，只把上下 15 换成 11（= 8 + 3）。
/// 只有 `.tight` 才走它，别的排法（手机、`.roomy`、`.span`）都用设计层原件。设计层以后给 `STBlackBlock` 加了紧凑档，这一份可以删。
private struct PaywallCompactBlock: View {
    let block: PaywallPageModel.Block

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    /// kit.css 第 1452 行 padding 8 + 边 3
    static let vertical: CGFloat = 8 + 3

    var body: some View {
        let light = scheme == .light
        let capColor = light ? ST.Color.hex(0x4F4E4A) : ST.Color.hex(0xBDBDB5)
        let capBold = light ? ST.Color.black : ST.Color.white
        let capL = block.capL.map { STStripPart($0) }
        let capR = block.capR.map { STStripPart($0) }
        STFlow {
            HStack(alignment: .center, spacing: 0) {
                Text(verbatim: block.kicker)
                    .stType(.mono(11, lh: 1, em: en ? 0.14 : 0.24))
                    .foregroundStyle(light ? ST.Color.limeText : ST.Color.lime)
                    .lineLimit(1)
                    .fixedSize()
                Spacer(minLength: 8)
                PaywallBlockCorner(tag: block.tag, extraTop: PaywallBlockCorner.compactExtraTop)
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(verbatim: block.big)
                    .stType(.display(54, lh: 1, em: 0.01))
                    .foregroundStyle(block.bigPlaceholder ? (light ? ST.Color.hex(0xB9B6AD) : ST.Color.hex(0x555555))
                                                          : (light ? ST.Color.black : ST.Color.white))
                    .lineLimit(1)
                    .fixedSize()
                STRich.plain(block.side)
                    .stType(.mono(11, lh: 1.55))
                    .foregroundStyle(capColor)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .stDefaultMargin(top: 8)
            if capL != nil || capR != nil {
                STFlexRow(gap: 10) {
                    capText(capL ?? "", capColor, capBold)
                    capText(capR ?? "", capColor, capBold)
                }
                .stDefaultMargin(top: 8)
            }
        }
        .padding(.top, Self.vertical)
        .padding(.bottom, Self.vertical)
        .padding(.horizontal, 17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(light ? ST.Color.pureWhite : ST.Color.black)
        .stBorder(3, ST.Color.black)
        .stPopShadow()
        .stDefaultMargin(top: 14)
    }

    private func capText(_ p: STStripPart, _ c: Color, _ b: Color) -> some View {
        let t = STType.mono(10, lh: 1.5, em: 0.04)
        return STRich.text(STRich.runs(p.text, bold: p.bold), boldColor: b)
            .stType(t)
            .foregroundStyle(c)
            .stMinContentWidth(STMeasure.minContent(p.text, t))
    }
}
