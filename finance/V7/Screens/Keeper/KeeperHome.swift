//
//  KeeperHome.swift
//  finance · v7 屏幕组 U6 —— CH·04 掌柜（频道根页）；AI 接口批 A3 起画的是会话流 `KeeperChat`（稿图 15、73–92、90）
//
//  screens.html `chat()` 外壳：chh（CH·04 掌柜 ·「问账、记账、改设置都在这儿」· 右上 ▤ → 52 回执、齿轮 → 16 设置）→ 会话流。竖栏、掌柜条由壳画。
//  会话流（`KeeperChat.shared`，契约 docs/v7/ai/AI-CONTRACTS.md §2.5）：一轮 = 你的一句 + 掌柜的一句 + 几块卡（`KeeperChatTurnView`），
//  块 → 视图只在 `KeeperChatBlockView.make` 分派一次。往里放东西的只有会话编排（经 `KeeperChatMapper`）、展示出口、预览存储、
//  老路的 `KeeperBridge`（F5 接线之前 / 新手引导里），以及稿图屏的 prepare —— 这一页只画、不写。
//  空的时候（App 刚打开 / 被系统结束过）= 90：纸白的招呼 + 六排例句（`KeeperChatEmptyView`），点一颗 = 当作你说的一句。
//  没有掌柜引擎时页顶多一张纸条（「掌柜不在」，掌柜条也灰着）；有引擎就不摆（规则先走，契约 §0.2）。
//  ⚠️ 原来的 `KeeperTranscript`（一轮 = 一个 `KeeperOutcome`、从引擎的 turns 补）与页顶的开场白、三条示例问法都退掉了（A3）。
//

import SwiftUI
import SwiftData
import UIKit

/// 掌柜频道页眉的稿图开关（只在夹具 / 实拍里用）：稿图 76 / 78 / 88 / 91 / 92 的 `chat(…, { sub: '' })` 没有副标题，
/// 那几屏的 prepare 设成 true（App 里一律印副标题；不是夹具时这一格不看）。
@MainActor
enum KeeperHomeChrome {
    static var hidesSubtitle = false

    static var showsSubtitle: Bool { !(hidesSubtitle && V7LaunchOptions.isMockupFixture) }
}

struct KeeperHome: View {
    @Environment(AppRouter.self) private var router
    @Environment(KeeperBridge.self) private var bridge
    @Environment(\.modelContext) private var context
    /// 账本没打开时钉在掌柜条上面的去处条出着，会话流底下多留的高（`RestoreDock.reserve`，壳写环境值；平常 0）。
    @Environment(\.stDockReserve) private var dockReserve
    /// 这一格的度量（手机 = `.phone`；折叠屏 = 壳给掌柜那一格的，底下那块的高照它算，见 `footReserve`）。
    @Environment(\.stPane) private var pane

    /// 库存了东西就 +1（只用来让 body 重算：回执卡上的「撤销」状态、命中的小票改了）。
    @State private var dataVersion = 0
    private let chat = KeeperChat.shared
    private static let bottomID = "keeper-bottom"
    /// 会话流最后一块底下多留的一截：块往右下画在框外的硬影（`stHardShadow`）最深 4pt（答案卡 / 某一天的卡 / 电力条 4，
    /// 贴纸 / 回执卡右边「+1 章」3 —— Chat/ 目录与 `STPowerBar` 里写的偏移量）。原来底下只留 foot 那 104，滚到底时最后一块的
    /// 下沿正好贴着 foot 顶边（SMOKE S3-03 实拍：「再试一次」的框底在 770pt = 874 − 104），框外的硬影被 foot 的页底色盖掉
    /// （只剩右边一道荧光黄，SMOKE-NOTES L3）。
    private static let shadowRoom: CGFloat = 4

    /// 会话流底下那一格（`bottomID`）的高：foot（掌柜条 + 条下那截）+ `barLift` + 硬影余量 + 键盘盖住的那一截 + 去处条出着时多留的一截（`dockReserve`，平常 0）。
    /// 加的先后次序同原来 `body` 里那一行，一个数不变（手机：104 + 8 + 4 = 116）。`pane` 见 `footReserve`（不给 = 手机）。
    static func bottomSpacerHeight(keyboard: CGFloat, dockReserve: CGFloat, pane: STPaneMetrics = .phone) -> CGFloat {
        footReserve(pane) + shadowRoom + keyboard + dockReserve
    }

    /// 同意卡判「可见区」要扣的底下那块（`KeeperConsentFit.plan` 的 `bottomReserve`）= 上面那一格减掉 `shadowRoom`（硬影余量不算遮住内容的）。
    /// 去处条（`RestoreDock`）出着时它盖着页面内容最底下的一截，这一格里留了 `dockReserve`，这里也得扣：两边对同一块底一样算（平常 `dockReserve` = 0，数不变）。
    static func consentBottomReserve(keyboard: CGFloat, dockReserve: CGFloat, pane: STPaneMetrics = .phone) -> CGFloat {
        footReserve(pane) + keyboard + dockReserve
    }

    /// 掌柜条底下那块页底色（条摆着「内容由 AI 生成」时）有多高：
    /// 手机（`pane.kind == .phone`）= `pane.footHeight + KeeperAILabel.lift(pane)`（手机 104 + 8；SE 88 + 15，题 590 A：没有横条再抬 7）；
    /// 折叠屏那一格 = 壳摆字时给条和 foot 的那一份（`DuoShellPlan.footMetrics(pane, labeled: true).footHeight`：Duo 92 + 抬高 12 = 104）。
    /// 折叠屏第 ④ 轮（题 580）起这样读：原来折叠屏上也读手机的 104 + 8，滚到底时最后一块离 foot 顶多空 8（116 − 4 − 104）；同意卡钉着的两颗钮（`KeeperConsentDock`）读同一个数，交接不变。
    static func footReserve(_ pane: STPaneMetrics) -> CGFloat {
        pane.kind == .phone ? pane.footHeight + KeeperAILabel.lift(pane) : DuoShellPlan.footMetrics(pane, labeled: true).footHeight
    }

    init() {}

    var body: some View {
        let _ = dataVersion
        let lang = AppLanguage.current
        // 设计层 `STKeyboard`（键盘通知）：`height` 键盘盖住屏幕底多高（没有键盘 = 0），`didShowCount` 键盘起完了几次。
        let keyboard = STKeyboard.shared
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                STFlow {
                    // 两格时这两颗方钮开在 App 格（压进掌柜栈、掌柜层显示；Duo 契约 §3.2，G1-3）
                    KeeperHomeHeader(lang: lang, onHistory: { router.pushCarried(.history) }, onSettings: { router.pushCarried(.settings) })
                    SubscriptionLapseNote()      // 第三轮 S2b：订阅到期后那张「续上」纸条（F8-36、45；只出一次、能叉掉）
                    if !bridge.showsAvailable {
                        STPaperNote(text: STStripPart(KeeperFormat.outNote(lang: lang)))
                    }
                    if chat.isEmpty {
                        KeeperChatEmptyView(onSend: send)
                    }
                    ForEach(chat.turns) { turn in
                        KeeperChatTurnView(turn: turn)
                    }
                    // 会话流的底：foot（掌柜条 + 条下那截，104）+ 硬影余量 + 键盘盖住的那一截，滚动锚就是这一格：滚到底 = 它的下沿
                    // 对齐屏幕底，最后一块停在掌柜条上面。（原来底下这截是 `.padding(.bottom, footHeight)`、锚是最后一块下面高 0 的一格，
                    // `scrollTo(anchor: .bottom)` 对齐的是最后一块的下沿、不含那 104。）
                    // 这一页的掌柜条比别的页高 `KeeperAILabel.barLift`（条下面要放「内容由 AI 生成」），所以这一格也加上它：最后一块离条的距离照旧。
                    // 账本没打开时掌柜条上面钉着一条去处条（`RestoreDock`）：它出着时再多留它的高 + 8（`dockReserve`），最后一块不被它挡；平常 0。
                    // 键盘（UX1 · D1）：壳给频道根页加了 `.ignoresSafeArea(.keyboard, edges: .bottom)`（根页不跟键盘缩，条自己浮在
                    // 键盘上），会话流不会替键盘让位 —— 这里自己把键盘高度加进底部留白，只动掌柜频道这一页，别的三个频道照旧。
                    Color.clear.frame(height: Self.bottomSpacerHeight(keyboard: keyboard.height, dockReserve: dockReserve, pane: pane))
                        .id(Self.bottomID)
                }
                .stPagePadding(full: false)
            }
            .scrollIndicators(.hidden)
            .modifier(KeeperHomeFrameProbe())      // 量滚动区的可见高（小屏 N1：⓪ 判同意卡放不放得下用），挂在 ignoresSafeArea 里面 = 量到的是它真正拿到的高
            // 上下两头的安全区都不让（含键盘那一块）：原来只写 `.container`，键盘起来时滚动区多出一截 34pt 的底部内边距、
            // 可见高从 874 缩成 840（UX1 冒烟里 `onScrollGeometryChange` 量的），滚到底时最后一块比该停的地方高出 34。
            .ignoresSafeArea(edges: .vertical)
            .background(ST.Color.page.ignoresSafeArea())
            .onChange(of: KeeperHomeScrollTrigger(chat: KeeperHomeScroll(chat), keyboardShown: keyboard.didShowCount), initial: true) { old, new in
                // ⓪ 页面刚建出来（`initial: true` 时只有这一次 `old == new`）：只有最后一轮摆着没答的同意卡时滚到底（原因见 `KeeperHomeScroll`），
                // 推到下一轮主线程、等新建的页面先排好版；别的情形什么都不做，照旧从页顶看。
                // 小屏 N1（设计答复 145）：卡比可见区还高（小屏 / 英文）时不滚到底，改成卡顶停在可见区上沿下面 8（`landOnAppear`）；放得下照旧滚到底。
                if old == new {
                    if new.chat.scrollsOnAppear {
                        DispatchQueue.main.async { MainActor.assumeIsolated { landOnAppear(proxy) } }
                    }
                    return
                }
                // ① 新的一轮进来、这一轮多了话 / 卡（说了一句、点了贴纸、答句到了）；稿图 prepare 塞进来的那一轮不滚（照稿从页顶看）。
                if new.chat.isAfter(old.chat) {
                    guard new.chat.lastScrollsIntoView else { return }
                    // 小屏 N1 补（设计答复 145）：这一轮摆着没答的同意卡（订阅页「开始订阅」被同意闸送回来、设置里拨开关，都走这一支）时，
                    // 同 ⓪ 判卡放不放得下：放不下就滚到卡顶锚（卡顶停在可见区上沿下面 8），放得下照旧滚到底。卡刚插进来、高还没量到，
                    // 所以同 ⓪ 推到下一轮主线程再判（量不到照旧滚到底）；动画照旧 0.22。别的情形（没有没答的同意卡）一个字没动。
                    if KeeperHomeScroll.pendingConsentID(chat) != nil {
                        DispatchQueue.main.async { MainActor.assumeIsolated { landOnNewConsent(proxy) } }
                        return
                    }
                    withAnimation(.easeOut(duration: 0.22)) { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                    return
                }
                // ② 键盘起完了（点回掌柜条接着打字，UX1 · D1）：掌柜上一轮回的东西停在浮在键盘上的条上面。等「起完」不等「要起」：
                // 键盘往上升的那段动画里发的滚动会被吞掉（见 `STKeyboard.didShowCount`）。只在这一页正摆在前面时滚
                //（别的频道 / 子页 / 弹层里起的键盘只让底部留白变长，不动滚动位置）。
                guard new.keyboardShown != old.keyboardShown, keyboard.height > 0, (router.arrangement == .single ? router.keeperChatVisible : router.lastTouched == .keeper),   // 一格 = 掌柜频道根页（逐字原判据）；两格 = 最后碰的是掌柜格（壳的按下探测 / 掌柜条拿到焦点写的，Duo 契约 §3.2 末）
                      router.sheet == nil else { return }
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
            }
        }
        .overlay(alignment: .bottom) { KeeperConsentDockView(chat: chat) }     // 题 544 A：同意卡的两颗钮不在可见区里时钉在掌柜条上面
        .onKeeperDataChange { dataVersion &+= 1 }
    }

    /// 同意卡该滚到哪：最后一轮摆着没答的同意卡，卡的高 > 可见区的高就是卡顶锚（卡顶停在可见区上沿下面 8），否则是底（判据 `KeeperConsentFit.plan`）。
    /// 可见区 = 滚动区的高 − 顶部安全区 − 底下那块（foot + 条下面那行字抬高的 `barLift` + 键盘 + 去处条出着时多留的 `dockReserve`，就是 `bottomID` 那一格减掉 `shadowRoom`，见 `consentBottomReserve`）。
    /// 卡的高、滚动区的高都是量出来的（`KeeperConsentFitProbe`）；量不到（nil / 不是这一张卡的）就当放得下、滚到底，同改之前。
    private func consentLanding() -> (id: String, anchor: UnitPoint) {
        let probe = KeeperConsentFitProbe.shared
        let pending = KeeperHomeScroll.pendingConsentID(chat)
        let cardHeight = pending.flatMap { probe.height(of: $0) }
        let plan = KeeperConsentFit.plan(cardHeight: cardHeight, containerHeight: probe.containerHeight,
                                         topInset: KeeperConsentFit.topInset(containerMinY: probe.containerMinY),
                                         bottomReserve: Self.consentBottomReserve(keyboard: STKeyboard.shared.height, dockReserve: dockReserve, pane: pane))
        if case .alignCardTop(let anchorY, _) = plan, let pending {
            return (KeeperConsentFit.anchorID(pending), UnitPoint(x: 0.5, y: anchorY))
        }
        return (Self.bottomID, .bottom)
    }

    /// ⓪ 页面刚建出来那一次怎么停（不带动画）。
    private func landOnAppear(_ proxy: ScrollViewProxy) {
        let target = consentLanding()
        proxy.scrollTo(target.id, anchor: target.anchor)
    }

    /// ① 新的一轮里摆出了没答的同意卡时怎么停（带 ① 原来那条 0.22 秒的动画）。
    private func landOnNewConsent(_ proxy: ScrollViewProxy) {
        let target = consentLanding()
        withAnimation(.easeOut(duration: 0.22)) { proxy.scrollTo(target.id, anchor: target.anchor) }
    }

    /// 例句：当作输入发给掌柜（同掌柜条的 →；有会话编排时桥整句转过去）。
    private func send(_ text: String) {
        router.keeperText = text
        Task { await bridge.submit(text, router: router, context: context) }
    }
}

/// 页眉（`chh`）：CH·04 掌柜 + 副标题 + 右上回执、齿轮。
/// 订阅到期之后（到期 / 扣款没成过了宽限期 / 退款，快照里有 `lapse`）副标题换成「现在用手机自带的 · 没联网」（新稿 110 / 129 / 130，第三轮 S4）。
/// 订阅直接读 `SubscriptionCenter.shared`（同同意卡那一行价钱：这一块也在没注入订阅的宿主里画）。
struct KeeperHomeHeader: View {
    let lang: String
    var onHistory: () -> Void
    var onSettings: () -> Void

    var body: some View {
        let lapsed = SubscriptionCenter.shared.snapshot.lapse != nil
        STChannelHeader(no: "04", title: L("掌柜", "Keeper", lang),
                        sub: KeeperHomeChrome.showsSubtitle ? KeeperFormat.headerSub(lapsed: lapsed, lang: lang) : nil) {
            HStack(spacing: 6) {
                STSquareButton(icon: "list", label: L("回执", "History", lang), action: onHistory)
                STSquareButton(icon: "gear", label: L("设置", "Settings", lang), action: onSettings)
            }
        }
    }
}

/// 会话流什么时候滚到底：会话流长了（`KeeperHomeScroll`），或键盘又起完了一次（`STKeyboard.didShowCount`，UX1 · D1）。
/// 并成一个值、挂一个 `.onChange`（类型深度纪律：UX1 量过，键盘那条单独再挂一个 `.onChange` 时 `KeeperHome.o` 峰值 44 KB，并成一个 42 KB）。
struct KeeperHomeScrollTrigger: Equatable {
    var chat: KeeperHomeScroll
    var keyboardShown: Int
}

/// 会话流「长了没有」的指纹：几轮、最后一轮几块、有没有话、在不在想。只增不减的那几格变大了就滚到底。
///
/// 另有一格 `lastPendingConsent`（最后一轮里有一张还没答的同意卡），管的是「页面刚建出来那一刻也要滚一次」，不进 `isAfter`：
/// 壳只在第一次去某个频道时才建那个频道的页面（`StreetShell.visited`）。从街区频道起步、在掌柜条里说一句时，
/// `KeeperConversation.submit` 在同一步里切到掌柜频道、开新的一轮、摆上同意卡 —— `KeeperHome` 是在会话流里已经有了这一轮和这张卡之后
/// 才建出来的，而 `.onChange` 不管初始值，页面停在页顶、之后再没有变化来触发滚动。卡矮的时候整个会话流比屏幕矮、本来就不用滚，
/// 卡多了一行之后内容比屏幕高，两颗钮压在掌柜条后面（界面测试 `AIChatSmokeUITests/testS1RuleConfirmWritesEn` 的失败原文：
/// 钮的下沿 785.3pt、掌柜条顶 777pt）。所以建出来那一刻按同一个「滚到底」补一次，停的位置不变（最后一块的下沿停在掌柜条上面）。
/// 只限同意卡：别的卡都是在页面已经建出来以后才一块一块加进来的，`isAfter` 那一条就会滚；稿图屏 prepare 塞的那一轮
/// （`scrollsIntoView == false`）照旧从页顶看。
struct KeeperHomeScroll: Equatable {
    var turns: Int
    var lastBlocks: Int
    var lastSays: Bool
    var lastThinking: Bool
    var lastScrollsIntoView: Bool
    var lastPendingConsent: Bool

    @MainActor init(_ chat: KeeperChat) {
        let last = chat.turns.last
        turns = chat.turns.count
        lastBlocks = last?.blocks.count ?? 0
        lastSays = last?.say != nil
        lastThinking = last?.isThinking ?? false
        lastScrollsIntoView = last?.scrollsIntoView ?? true
        lastPendingConsent = last?.blocks.contains { block in
            if case .consent(let card) = block { return card.decision == nil }
            return false
        } ?? false
    }

    /// 页面刚建出来那一刻要不要滚到底：最后一轮摆着没答的同意卡、且这一轮本来就是要滚进来的（不是稿图屏塞的）。
    var scrollsOnAppear: Bool { lastScrollsIntoView && lastPendingConsent }

    /// 最后一轮里还没答的那张同意卡（有几张取最后一张）的 id；没有 = nil。⓪ 判卡放不放得下时按它找量到的卡高（`KeeperConsentFitProbe.card`）。
    @MainActor static func pendingConsentID(_ chat: KeeperChat) -> UUID? {
        let ids = (chat.turns.last?.blocks ?? []).compactMap { (block: KeeperChatBlock) -> UUID? in
            if case .consent(let card) = block, card.decision == nil { return card.id }
            return nil
        }
        return ids.last
    }

    /// 同上，取那张卡本身（钉着的两颗钮要用它的 `answerConsent`、区、有没有 Apple 智能）。
    @MainActor static func pendingConsentCard(_ chat: KeeperChat) -> KeeperConsentCardModel? {
        let cards = (chat.turns.last?.blocks ?? []).compactMap { (block: KeeperChatBlock) -> KeeperConsentCardModel? in
            if case .consent(let card) = block, card.decision == nil { return card }
            return nil
        }
        return cards.last
    }

    /// 比 `old` 多出东西了（多一轮，或同一轮多了块 / 话 / 在想）。
    func isAfter(_ old: KeeperHomeScroll) -> Bool {
        if turns != old.turns { return turns > old.turns }
        return lastBlocks > old.lastBlocks || (lastSays && !old.lastSays) || (lastThinking && !old.lastThinking)
    }
}

/// 同意卡比可见区还高时，⓪ 一进来怎么停（小屏 N1，设计答复 145 第 1–3 条，所有者点了头）。
/// 判据：卡的高 > 可见区的高（可见区 = 滚动区的高 − 顶部安全区 − 底下那块 `bottomReserve`）⇒ 卡顶停在可见区上沿（= 顶部安全区下沿）下面 8；
/// 否则（放得下、或量不到卡高 / 滚动区高）⇒ 照旧滚到底。纯函数，单测直接测。
///
/// 「卡顶停在离屏幕顶 d」怎么用 `scrollTo(_:anchor:)` 做：滚动区忽略了上下安全区，所以它的上沿 = 屏幕顶；`scrollTo` 把「目标视图上 anchor 那一点」
/// 对齐到「滚动区上同一个 anchor 的那一点」。拿整张卡当目标时，卡比滚动区高 / 矮、anchor 会落到 [0, 1] 之外或在 `滚动区高 − 卡高 → 0` 处发散，
/// 所以另在卡顶放一个 `anchorHeight` 高的不画出来的小条（`KeeperConsentFitAnchor`，`.background` 里、不占版面），拿它当目标：
/// 小条上沿对齐到 `anchorY × 滚动区高` 处，要它落在屏幕顶下 d ⇒ `anchorY = d / (滚动区高 − anchorHeight)`，d = 顶部安全区 + `topGap`。
enum KeeperConsentFit {
    /// 卡顶离可见区上沿的距离（设计 145：8）。
    static let topGap: CGFloat = 8
    /// 卡顶那个不画出来的锚的高。
    static let anchorHeight: CGFloat = 1
    /// 浮点余量：卡高只超出可见区这么多当作放得下（同 `STSheetOverflow.tolerance`）。
    static let tolerance: CGFloat = 0.5

    enum Plan: Equatable {
        /// 放得下（或量不到）：滚到底，同改之前。
        case scrollToBottom
        /// 放不下：卡顶锚 `scrollTo(anchor: UnitPoint(x: 0.5, y: anchorY))`；`offset` = 卡顶离屏幕顶的距离 = 顶部安全区 + 8。
        case alignCardTop(anchorY: CGFloat, offset: CGFloat)
    }

    /// - cardHeight：这张卡的高（量不到 = nil，当放得下）；containerHeight：滚动区的高（量不到 = nil，当放得下）；
    /// - topInset：顶部安全区的高；bottomReserve：底下那块的高（`KeeperHome.consentBottomReserve`：`ST.M.footHeight + KeeperAILabel.barLift + 键盘高 + 去处条出着时的 dockReserve`）。
    static func plan(cardHeight: CGFloat?, containerHeight: CGFloat?, topInset: CGFloat, bottomReserve: CGFloat) -> Plan {
        guard let cardHeight, let containerHeight, cardHeight.isFinite, containerHeight.isFinite else { return .scrollToBottom }
        let visible = containerHeight - topInset - bottomReserve
        guard cardHeight > visible + tolerance else { return .scrollToBottom }
        let span = containerHeight - anchorHeight
        guard span > 0 else { return .scrollToBottom }
        let offset = topInset + topGap
        return .alignCardTop(anchorY: min(max(offset / span, 0), 1), offset: offset)
    }

    /// 卡顶那个锚的 id（`KeeperConsentFitAnchor` 打上、`scrollTo` 找它）。
    static func anchorID(_ card: UUID) -> String { "keeper-consent-top-\(card.uuidString)" }

    /// 滚动区上沿被顶部安全区盖住的那一截：窗口的顶部安全区 − 滚动区上沿离窗口顶多远（不小于 0；量不到滚动区 = 当 0）。
    /// 手机上滚动区上沿就是屏幕顶（0）⇒ 就是 `windowTopInset()`，一个数不变；折叠屏竖着时掌柜在下格（上沿 = 折痕下缘），顶部安全区盖不到它 ⇒ 0（折叠屏第 ④ 轮）。
    @MainActor static func topInset(containerMinY: CGFloat?) -> CGFloat {
        clippedTopInset(windowTop: windowTopInset(), containerMinY: containerMinY)
    }

    /// `topInset(containerMinY:)` 的纯函数那一半（单测直接测）。
    static func clippedTopInset(windowTop: CGFloat, containerMinY: CGFloat?) -> CGFloat {
        max(0, windowTop - max(0, containerMinY ?? 0))
    }

    /// 顶部安全区的高（取前台那个窗口的 `safeAreaInsets.top`；取不到 = 0）。滚动区自己忽略了安全区，从它的几何里读不到这个数。
    @MainActor static func windowTopInset() -> CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return (scene?.keyWindow ?? scene?.windows.first)?.safeAreaInsets.top ?? 0
    }
}

/// ⓪ 判同意卡放不放得下要用的两个量（量的地方：滚动区 `KeeperHomeFrameProbe`、卡 `KeeperConsentFitAnchor`）。
/// 全 App 一份：同意卡只有会话流里这一页的最后一轮会摆没答的，卡是哪一张按 id 认（不是 `pendingConsentID` 的那张就当没量到）。
/// 题 544 A 起它是 `@Observable`：钉着的两颗钮（`KeeperConsentDockView`）读卡的位置和滚动区的位置，滚一下就重算。
@MainActor @Observable
final class KeeperConsentFitProbe {
    static let shared = KeeperConsentFitProbe()
    /// 滚动区的高（它忽略了上下安全区，所以 = 它拿到的整个高）；还没量到 = nil。
    var containerHeight: CGFloat?
    /// 滚动区上沿在屏幕上的位置（全局坐标；手机上 = 0，折叠屏那一格不是 0）；还没量到 = nil。
    var containerMinY: CGFloat?
    /// 每张同意卡自己的高，按卡的 id 分开存（屏幕上有两张时——旧的答过了、新的没答——各写各的，互不覆盖；戊 3，2026-12-16）。
    private(set) var cardHeights: [UUID: CGFloat] = [:]
    /// 同上，每张卡现在在屏幕上的位置（全局坐标，上沿 / 下沿）；滚动时每一帧都更新。
    private(set) var cardEdgesByID: [UUID: (minY: CGFloat, maxY: CGFloat)] = [:]

    /// 量到一张卡（`KeeperConsentFitAnchor` 每一帧调）：高只在变了的时候写，位置变了才写（别的卡的数一个不动）。
    func record(cardID: UUID, frame: CGRect) {
        if cardHeights[cardID] != frame.height { cardHeights[cardID] = frame.height }
        if let old = cardEdgesByID[cardID], old.minY == frame.minY, old.maxY == frame.maxY { return }
        cardEdgesByID[cardID] = (frame.minY, frame.maxY)
    }

    /// 这一张卡的高（没量到 = nil）。
    func height(of cardID: UUID) -> CGFloat? { cardHeights[cardID] }
    /// 这一张卡的上下沿（没量到 = nil）。
    func edges(of cardID: UUID) -> (minY: CGFloat, maxY: CGFloat)? { cardEdgesByID[cardID] }

    /// 单测用：清掉量到的全部（滚动区的高和位置也清）。
    func reset() {
        containerHeight = nil
        containerMinY = nil
        cardHeights = [:]
        cardEdgesByID = [:]
    }
    private init() {}
}

/// 量会话流滚动区的高和它在屏幕上的位置，给 `KeeperConsentFitProbe`。只读几何、不改版面。
struct KeeperHomeFrameProbe: ViewModifier {
    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            KeeperConsentFitProbe.shared.containerHeight = frame.height
            KeeperConsentFitProbe.shared.containerMinY = frame.minY
        }
    }
}

/// 答案块下面那张小票的行（15 屏：「11.24 · 星巴克 · 下午和同事 · 32.00」，金额不带符号、退款绿「+」）。
/// 钱庄的行（K1）照钱庄页同一套规矩 —— 直接用 U8 `BankCopy` / `BankModels` 的判断，⛔ 不另写一套：
/// · 进账 = 42 屏那一行（`BankCopy.incomeRow`：「工资」〔自动〕「公司 · 每月 20 号」，绿「+」）；
/// · 存取 = 43 屏那一行（`BankCopy.vaultRow`：「存 · 日本机票」绿「+」；「取 · 应急」黑字「−150.00」，稿图 43
///   `amt: '−150.00', kind: 'out'`，与 U8 `BankVaultModel.make` 同一个判断）；
/// · 欠条 / 报销 = 20 屏的单子那样黑字、不带号，标签说方向（`BankCopy.kindTag`：AA / 借出 / 借入 / 报销）；
///   钱回到我这儿的还款（别人还我、报销到账）= 20 屏「收回来的」那一行：绿「+」、标它挂的那张欠条的种类、小字
///   `BankCopy.receivedRowSub`（`IOUEngine.repayment`）；我还出去的黑字不带号、小字没写备注就「还了」。
///   名字照小票本身（谁），金额是这一张小票自己的数（⛔ 不是 20 屏那种「还剩多少」：答案块下面列的是「哪几张票」，
///   按时段末答时也和那时候的账对得上）。还款行（稿图 174，第四轮 W12 跟进）多一颗方向标，欠条还没还清时小字接上「还剩 £300」
///   （那张欠条现在的逐张未还额）—— 金额那一列照旧是这一张的数。
enum KeeperAnswerRows {
    /// 屏上印几张（E7 `KeeperAnswer.receiptIDs` 的注释：最多 20 张，屏上印前三张）。
    static let shown = 3

    static func rows(ids: [UUID], limit: Int, context: ModelContext, lang: String) -> [STReceiptRowModel] {
        let wanted = Array(ids.prefix(limit))
        guard !wanted.isEmpty else { return [] }
        let fetched = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { wanted.contains($0.id) }))) ?? []
        let byID = Dictionary(fetched.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return wanted.compactMap { byID[$0] }.map { row($0, lang: lang, context: context) }
    }

    /// `context` 只有钱庄的行要（存取找目标、自动进的工资找固定进账、还款找它挂的那张欠条）；没给就按小票本身判。
    /// `iouDirTag`：分栏的答案卡里欠条本身那几行也带方向标（第五轮 R5A，见 `iouRow`）。
    static func row(_ t: Transaction, lang: String, context: ModelContext? = nil, iouDirTag: Bool = false) -> STReceiptRowModel {
        switch t.kind {
        case .income?:                               return incomeRow(t, lang: lang, context: context)
        case .savingsDeposit?:                       return vaultRow(t, lang: lang, context: context)
        case .loanOut?, .loanRepay?, .reimbursable?: return iouRow(t, lang: lang, context: context, dirTag: iouDirTag)
        default:                                     return receiptRow(t, lang: lang, kind: t.amount < 0 ? .income : .normal)
        }
    }

    /// 店里的小票（谁 · 备注 · 不带号的数）。退款（负数）绿「+」由 `kind` 定。
    static func receiptRow(_ t: Transaction, lang: String, kind: STReceiptRowModel.Kind, tag: String? = nil) -> STReceiptRowModel {
        let merchant = t.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = (t.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return STReceiptRowModel(id: t.id.uuidString, tm: KeeperFormat.monthDay(t.date),
                                 n: merchant.isEmpty ? ShopNaming.displayName(canonical: t.category, lang: lang) : merchant,
                                 s: note.isEmpty ? nil : note,
                                 amount: KeeperFormat.plain(t.amount, t.currencyCode),
                                 kind: kind, tag: tag)
    }

    /// 欠条 / 还款 / 报销：黑字不带号 + 种类标签；钱回到我这儿的（还款、报销回款行是负数）绿「+」。
    /// 还款那一行的小字说清它是还款：钱回来的 = 20 屏「收回来的」那句（`BankCopy.receivedRowSub`：「Nando's 晚饭 · 转账收到了」）；
    /// 我还出去的照小票备注，没写备注就「还了」—— 不然「11.15 小王〔借入〕200.00」和「11.02 小王〔借入〕500.00」读着像借了两回。
    /// V2A（稿图 84）：
    /// · 报销垫付那一张：名字是欠条的「谁」—— 公司 / Work（同钱庄页 20 屏 `IOUEngine.who`、`KeeperBankCopy.who`），
    ///   小字 = 垫付那家 + 备注 · 等打款（`KeeperIOUNote.claimSub`：「Uber 出差 · 等打款」）；
    /// · 借出 / 借入 / AA：备注里只是把标签再说一遍的那一段不印（`KeeperIOUNote.trimmed`：〔借出〕「借给小李的 · 说月底还」→「说月底还」，
    ///   名字取这一行的「谁」）。
    ///   钱庄页（20 / 37）照旧印整条备注 —— 它不走这里（`BankModels.openRow`）。
    static func iouRow(_ t: Transaction, lang: String, context: ModelContext?, dirTag: Bool = false) -> STReceiptRowModel {
        let isRepayment = t.kind == .loanRepay || (t.kind == .reimbursable && t.amount < 0)
        // 一笔还款挂在哪张欠条上（种类、谁、为了什么）；对不上欠条照 `IOUEngine.repaymentRows` 的兜底。
        let repayment = isRepayment ? context.flatMap { IOUEngine.repayment(t.id, context: $0) } : nil
        let moneyBack = isRepayment && t.amount < 0
        let kind: IOURow.Kind
        switch t.kind {
        case .loanRepay?:     kind = repayment?.kind ?? (moneyBack ? .lent : .borrowed)
        case .reimbursable?:  kind = .claim
        default:              kind = IOUEngine.kind(of: t)
        }
        var row = receiptRow(t, lang: lang, kind: moneyBack ? .income : .normal, tag: BankCopy.kindTag(kind, lang: lang))
        var saidRepaidOnly = false          // 我还出去、没写备注 ⇒ 小字只有「还了」
        if moneyBack, let repayment {
            row.s = BankCopy.receivedRowSub(repayment, lang: lang)
        } else if t.kind == .reimbursable, t.amount > 0 {
            row.n = L("公司", "Work", lang)
            row.s = KeeperIOUNote.claimSub(merchant: t.merchant, note: t.note, settled: t.settledAt != nil, lang: lang)
        } else {
            row.s = KeeperIOUNote.trimmed(row.s, kind: kind, who: t.merchant)
            if isRepayment, !moneyBack, row.s == nil { row.s = L("还了", "repaid", lang); saidRepaidOnly = true }
        }
        // 还款那一行（稿图 174，第四轮 W12 跟进）：名字后面多一颗方向标 —— 照它挂的那张欠条的方向（`IOURow.direction`）：
        // 我还出去的「我欠」黑底、别人还我的「欠我」荧光底（同 94 屏那颗 `STDirTag`）。那张欠条还没还清就把还剩多少接在小字后面
        // （逐张的未还额 `IOURow.remaining`，同钱庄页）：我还出去、没写备注的那一行照稿图写「还了 £200 · 还剩 £300」（「还了」= 那张欠条
        // 一共还了多少 `IOURow.repaid`）；别的接在原来那句后面「… · 还剩 £150」。还清了的照原来的句式，不加「还剩」（稿图没画那一种）。
        // 只加在还款行上：84「别人欠我」那张卡的欠条行稿图没有方向标（94「我欠别人」那张卡是 `KeeperIOUOweCard`，本来就有）。
        if t.kind == .loanRepay, let repayment {
            row.dir = repayment.direction == .iOwe ? .iOwe : .owedToMe
            let c = repayment.currency
            if BankKit.minor(repayment.remaining, c) > 0 {
                let left = BankMoney.compact(repayment.remaining, c)
                let leftText = L("还剩 \(left)", "\(left) left", lang)
                if saidRepaidOnly {
                    let repaid = BankMoney.compact(repayment.repaid, c)
                    row.s = L("还了 \(repaid) · 还剩 \(left)", "repaid \(repaid) · \(left) left", lang)
                } else {
                    row.s = [row.s, leftText].compactMap { $0 }.joined(separator: " · ")
                }
            }
        }
        // 欠条本身那几行（第五轮 R5A · UI-SPEC §3.24「下面贴的小票：两个方向都有时，每一行名字后面带一颗方向标」，稿图 190）：
        // 分栏的答案卡里也带方向标 —— 借出、AA 别人欠我的「欠我」，借入、别人付的 AA「我欠」（同 `IOUEngine` 的方向：金额正 = 别人欠我）。
        // 只有一个方向的卡（84「别人欠我」）照旧不带（标题已经写了方向）；报销那几行稿图没画，不带。
        if dirTag, t.kind == .loanOut { row.dir = t.amount > 0 ? .owedToMe : .iOwe }
        // 别的币种的欠条 / 还款 / 报销（W10 跟进：问「谁」时它们也上卡）：大数是主币种，不带符号的「40.00」读起来像 £40 ——
        // 这一行的数带上自己的币种符号（「€40.00」）；主币种的行照旧不带（稿图 84 / 94）。
        let code = IOUEngine.code(t.currencyCode)
        if code != IOUEngine.code(StreetSettings.homeCurrency) {
            row.amount = STMoney.symbol(code) + STMoney.bare(t.amount, code)
        }
        return row
    }

    /// 进账：42 屏那一行（`BankCopy.incomeRow` + 绿「+」；自动进的找那条固定进账的日子，同 `BankIncomeModel.make`）。
    static func incomeRow(_ t: Transaction, lang: String, context: ModelContext?) -> STReceiptRowModel {
        let auto = BankKit.isBillSource(t.source)
        var day: Int?
        if auto {
            let fixed = context.map { IncomeEngine.fixedIncome(context: $0) } ?? []
            let template = fixed.filter(\.isActive).first { BankIncomeModel.matches($0, t) }
                ?? fixed.first { BankIncomeModel.matches($0, t) }
            day = template.map(BankIncomeModel.anchorDay) ?? StreetClock.calendar.component(.day, from: t.date)
        }
        let copy = BankCopy.incomeRow(source: IncomeSource(rawValue: t.category), merchant: t.merchant, note: t.note,
                                      auto: auto, day: day, suggested: false, lang: lang)
        return STReceiptRowModel(id: t.id.uuidString, tm: KeeperFormat.monthDay(t.date), n: copy.n, s: copy.s,
                                 amount: BankMoney.bare(t.amount, t.currencyCode), kind: .income, tag: copy.tag)
    }

    /// 存取：43 屏那一行（`BankCopy.vaultRow`；存 = 绿「+」，取 = 黑字「−」，同 `BankVaultModel.make`）。
    static func vaultRow(_ t: Transaction, lang: String, context: ModelContext?) -> STReceiptRowModel {
        let goal = context.flatMap { ctx in t.vaultGoalID.flatMap { VaultEngine.goal(id: $0, context: ctx) } }
        let copy = BankCopy.vaultRow(goalName: goal?.name ?? t.merchant, amount: t.amount, note: t.note,
                                     autoSave: t.source == ReceiptSource.autoSave, autoSaveAmount: goal?.autoSaveAmount,
                                     currency: t.currencyCode, lang: lang)
        let out = t.amount < 0
        return STReceiptRowModel(id: t.id.uuidString, tm: KeeperFormat.monthDay(t.date), n: copy.n, s: copy.s,
                                 amount: (out ? "−" : "") + BankMoney.bare(t.amount, t.currencyCode),
                                 kind: out ? .out : .income, tag: copy.tag)
    }
}
