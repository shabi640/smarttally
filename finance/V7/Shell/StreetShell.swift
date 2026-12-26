//
//  StreetShell.swift
//  finance · v7 导航壳（P1-N，契约 §3；UI-SPEC §2「四个频道 + 一条掌柜条」）
//
//  ZStack 自下而上（z 值照 kit.css：.foot 20 < .spine 25 < .aibar 30 < .scrim 50 / .sheet 51；覆盖层 .printed 50 画在弹层之上）：
//   ① 频道内容：四个频道各一个 `NavigationStack(path:)`（栈在 `AppRouter.paths` 里，切频道各自保留；去过的频道保持活着，
//      回来时滚动位置还在），`navigationDestination(for: STRoute.self)` 交给 `RouteDestinations`；系统导航栏全部隐藏。
//   ② 频道根页才有的三样（`router.showsChannelChrome`）：.foot（掌柜条底下 104 的页底色，右边让出竖栏）、
//      `STSpine`（右，宽 46，从屏幕顶 54 到 foot 顶 —— kit.css `.spine { top: 54px; bottom: 104px }`）、
//      `STKeeperBar`（离底 30、左右 14，kit.css `.aibar`）。带返回头的子页（`.page.full`）三样都不摆。
//      掌柜频道根页在条正下方多摆一行小字「内容由 AI 生成」（`KeeperAILabel`，自己判断摆不摆；这一页的条抬高 8，见 `KeeperAILabel.barBottom`）。
//   ③ 弹层：`STSheetHost`（暗幕 + 从底部滑入 220ms + 点暗幕关），内容来自 `SheetDestinations`；盖在竖栏和掌柜条之上。
//   ④ 覆盖层：`OverlayDestinations`（打印小票 / 日结单 / 引导气泡），最上层，淡入淡出同 220ms。
//  页面贴屏幕顶、贴屏幕底摆（稿图坐标从屏幕边量），所以壳整体忽略安全区；状态栏按系统。
//  四个频道 + 新手引导都是闭包槽位，由 `RootComposition` 填（总控维护）。
//

import SwiftUI
import SwiftData

struct StreetShell<Street: View, Board: View, Ledger: View, Keeper: View, Onboarding: View>: View {

    private let street: () -> Street
    private let board: () -> Board
    private let ledger: () -> Ledger
    private let keeper: () -> Keeper
    private let onboarding: (OnboardingStep) -> Onboarding

    @Environment(AppRouter.self) private var router
    @Environment(KeeperBridge.self) private var bridge
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 去过的频道（它们的栈保持活着）。
    @State private var visited: Set<STChannel> = []
    /// 最近一张弹层：关的时候 `router.sheet` 已经是 nil，滑下去那 220ms 还得画它。
    @State private var lastSheet: STSheet?

    init(@ViewBuilder street: @escaping () -> Street,
         @ViewBuilder board: @escaping () -> Board,
         @ViewBuilder ledger: @escaping () -> Ledger,
         @ViewBuilder keeper: @escaping () -> Keeper,
         @ViewBuilder onboarding: @escaping (OnboardingStep) -> Onboarding) {
        self.street = street
        self.board = board
        self.ledger = ledger
        self.keeper = keeper
        self.onboarding = onboarding
    }

    var body: some View {
        ZStack {
            ForEach(STChannel.allCases, id: \.self) { ch in
                if ch == router.channel || visited.contains(ch) {
                    let active = ch == router.channel
                    channelStack(ch)
                        .opacity(active ? 1 : 0)
                        .allowsHitTesting(active)
                        .accessibilityHidden(!active)
                        .zIndex(active ? 1 : 0)
                }
            }
            if router.showsChannelChrome {
                chrome.zIndex(2)
            }
            sheetLayer.zIndex(3)
            overlayLayer.zIndex(4)
        }
        .background(ST.Color.page.ignoresSafeArea())
        .onAppear { visited.insert(router.channel) }
        .onChange(of: router.channel) { _, ch in visited.insert(ch) }
        .onChange(of: router.sheet) { _, s in if let s { lastSheet = s } }
        // 深链 `keeper?mic=1`（小组件「说一句」）：开麦。⛔ 深链带的字不提交（FX-A · R3-08）：路由只把它放进掌柜条的输入框，等用户自己按发送。
        .task(id: router.keeperRequest?.id) {
            guard let request = router.keeperRequest else { return }
            router.keeperRequest = nil
            if request.mic { bridge.toggleListening(router: router) }
        }
    }

    // MARK: - ① 频道内容

    private func channelStack(_ ch: STChannel) -> some View {
        NavigationStack(path: Binding(get: { router.path(for: ch) },
                                      set: { router.setPath($0, for: ch) })) {
            root(ch)
                // 根页底下的掌柜条能打字：键盘起来时根页别跟着缩（条自己浮在键盘上）。子页照常避让键盘。
                .ignoresSafeArea(.keyboard, edges: .bottom)
                .modifier(STRoutePageChrome())
                .navigationDestination(for: STRoute.self) { route in
                    RouteDestinations.view(for: route)
                        .modifier(STRoutePageChrome())
                }
        }
    }

    @ViewBuilder
    private func root(_ ch: STChannel) -> some View {
        switch ch {
        case .street:
            if let step = router.onboarding { onboarding(step) } else { street() }
        case .board:
            board()
        case .ledger:
            ledger()
        case .keeper:
            keeper()
        }
    }

    // MARK: - ② 竖栏 + 掌柜条 + foot

    // ⚠️ 竖栏顶（54）伸进了状态栏那一截安全区、掌柜条底（离底 30）伸进了 home 条那一截（iPhone 17 Pro 实拍：两样的底色都铺出去了）：
    //    SwiftUI 的 `.background(Color)` 默认 `ignoresSafeAreaEdges: .all`，碰到安全区的视图底色会一路铺到屏幕边
    //    （实拍：竖栏「街区」那格的荧光黄铺满了状态栏，掌柜条的白 / 黑 / 荧光黄在条下面又画了一截）。设计层组件里都是这种写法，
    //    壳这边把两样各自裁回自己的框：竖栏 `.clipped()`；掌柜条裁掉之后它自己的 5pt 硬影也没了，照 kit.css
    //    `.aibar { box-shadow: 5px 5px 0 var(--lime) }` 用设计层的 `stHardShadow` 补回来。
    private var chrome: some View {
        ZStack {
            // .foot（z 20）+ .spine（z 25）：钉在屏幕上，不跟键盘走。
            ZStack {
                STKeeperFoot()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                STSpine(active: router.channel, onSelect: selectChannel)
                    .clipped()
                    .padding(.top, ST.M.statusBarHeight)
                    .padding(.bottom, ST.M.footHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            }
            .ignoresSafeArea()
            // .aibar（z 30）：离底 30、左右 14（掌柜频道根页抬高 8，给条下面那行字腾地方，见 `KeeperAILabel.barBottom`）；
            // 键盘起来时浮在键盘上面（只忽略容器安全区，不忽略键盘）。
            keeperBar
                .clipShape(Rectangle())
                // 掌柜在想时影子从荧光黄换成灰（W7b · 稿图 167，kit.css `.aibar.busy`）。
                .stHardShadow(bridge.isThinking ? ST.Color.ink3 : ST.Color.lime, 5)
                .opacity(bridge.showsAvailable ? 1 : 0.5)
                .padding(.horizontal, ST.M.keeperBarInset)
                .padding(.bottom, KeeperAILabel.barBottom(router))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .ignoresSafeArea(.container)
            // 掌柜频道根页在条下面摆一行「内容由 AI 生成」（自己判断摆不摆、自己跟条一起浮在键盘上；放在条后面：读屏先念条、再念这行字；见 `KeeperAILabel`）。
            KeeperAILabel()
        }
    }

    private var keeperBar: some View {
        let available = bridge.showsAvailable
        return STKeeperBar(text: Binding(get: { router.keeperText },
                                         set: { router.keeperText = $0; bridge.userIsTyping() }),
                           placeholder: bridge.placeholder,
                           isListening: bridge.isListening,
                           isEditable: available,
                           isBusy: bridge.isThinking,
                           onSend: send,
                           onMic: { bridge.toggleListening(router: router) },
                           onStop: { bridge.stop() },
                           placeholderWraps: bridge.placeholderWraps)
            // 掌柜不在：整条不能点（置灰的透明度在 chrome 里连影子一起套，稿里没有这个态，壳定 0.5）。
            .disabled(!available)
            .accessibilityHint(available ? "" : KeeperBridge.outLine)
    }

    private func send() {
        let text = router.keeperText
        Task { await bridge.submit(text, router: router, context: modelContext) }
    }

    /// 竖栏：点别的频道 = 切过去（栈各自保留）；点当前频道 = 回这个频道的根页（25 另一条街上点「街区」回 01）。
    private func selectChannel(_ ch: STChannel) {
        if ch == router.channel {
            router.popToRoot()
        } else {
            router.go(ch)
        }
    }

    // MARK: - ③ 弹层

    private var sheetLayer: some View {
        STSheetHost(isPresented: Binding(get: { router.sheet != nil },
                                         set: { if !$0 { router.dismissSheet() } })) {
            if let s = router.sheet ?? lastSheet {
                SheetDestinations.view(for: s)
            }
        }
    }

    // MARK: - ④ 覆盖层

    private var overlayLayer: some View {
        ZStack {
            if let o = router.overlay {
                OverlayDestinations.view(for: o)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: router.overlay)
    }
}

/// 每一页（频道根页与 push 页）的外层：藏掉系统导航栏与返回钮、铺页底色。
struct STRoutePageChrome: ViewModifier {
    func body(content: Content) -> some View {
        content
            .toolbar(.hidden, for: .navigationBar)
            .navigationBarBackButtonHidden(true)
            .background(ST.Color.page.ignoresSafeArea())
    }
}
