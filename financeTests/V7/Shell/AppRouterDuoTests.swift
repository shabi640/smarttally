//
//  AppRouterDuoTests.swift
//  financeTests · v7 导航壳 · iPhone Duo 适配（单元 D2：路由的两格语义）
//
//  A 组：一格（`arrangement == .single`，普通 iPhone）逐字照旧 —— 「旧路由」参照实现（照 D2 之前的 `AppRouter.swift` 逐行抄）与新路由
//        用固定种子的伪随机操作序列同时驱动、每一步之后逐项比（RULINGS G3-1）；再加 `mainChannel` 一格时的记法、新判据一格时的值。
//  B 组：两格（契约 `docs/v7/duo/CONTRACT.md` §3.2 两张表、§3.3 换算表、用户裁定 Q1 = A / Q2 = A）。
//  ⚠️ 挂 `.v7Serial`：`finishOnboarding` 写 `StreetSettings.onboardingCompletedAt`（全局），用完复原。
//  ⛔ 不碰 `KeeperChat.shared`；两格的预约「到这一拍结束」用真的主线程任务等（`waitReservationGone`），其余时序直接构造。
//

import Testing
import Foundation
@testable import finance

// MARK: - 旧路由（D2 之前的 AppRouter，逐行抄；只留对拍要比的状态）

/// D2 之前的 `AppRouter` 的参照实现：`channel` + 四个栈 + 弹层 / 覆盖层 / 掌柜条里的字 / 引导状态。
/// ⛔ 这一份是「改之前的样子」，不许跟着新路由改；新路由一格时必须和它每一步都一样。
@MainActor
private final class OldRouter {
    var channel: STChannel
    var paths: [STChannel: [STRoute]] = [:]
    var sheet: STSheet?
    var pendingSheet: STSheet?
    var overlay: STOverlay?
    var keeperText: String = ""
    var onboarding: OnboardingStep?
    var onboardingReturnChannel: STChannel?
    /// `closeToday` 效果给出的日子（和新路由那一边共用同一只盒子）。
    let closeDay: FuzzBox<String?>

    init(channel: STChannel, closeDay: FuzzBox<String?>) {
        self.channel = channel
        self.closeDay = closeDay
    }

    var path: [STRoute] {
        get { paths[channel] ?? [] }
        set { paths[channel] = newValue }
    }

    func path(for channel: STChannel) -> [STRoute] { paths[channel] ?? [] }

    func setPath(_ routes: [STRoute], for channel: STChannel) { paths[channel] = routes }

    func go(_ channel: STChannel) { self.channel = channel }

    func push(_ r: STRoute) { path.append(r) }

    func pop() {
        guard !path.isEmpty else { return }
        path.removeLast()
    }

    func popToRoot() {
        guard !path.isEmpty else { return }
        path.removeAll()
    }

    func present(_ s: STSheet) {
        overlay = nil
        if let current = sheet {
            guard current != s else { pendingSheet = nil; return }
            sheet = nil
            pendingSheet = s
        } else if pendingSheet != nil {
            pendingSheet = s
        } else {
            sheet = s
        }
    }

    func dismissSheet() {
        pendingSheet = nil
        sheet = nil
    }

    func commitPendingSheet() {
        guard let next = pendingSheet else { return }
        pendingSheet = nil
        sheet = next
    }

    func show(_ o: STOverlay) {
        dismissSheet()
        overlay = o
    }

    func hideOverlay() { overlay = nil }

    func startOnboarding(at step: OnboardingStep, returningTo returnChannel: STChannel?) {
        dismissSheet()
        overlay = nil
        onboarding = step
        onboardingReturnChannel = returnChannel
        channel = .street
        paths[.street] = []
    }

    func advanceOnboarding() {
        guard let step = onboarding else { return }
        if let next = step.next { onboarding = next } else { finishOnboarding() }
    }

    func finishOnboarding() {
        // （写 `StreetSettings.onboardingCompletedAt` 那一句不在参照里：它不是路由状态，新路由那边由测试复原。）
        if case .coach = overlay { overlay = nil }
        onboarding = nil
        guard let back = onboardingReturnChannel else { return }
        onboardingReturnChannel = nil
        channel = back
        if paths[back, default: []].last != .settings { paths[back, default: []].append(.settings) }
    }

    @discardableResult
    func open(_ link: STDeepLink) -> Bool {
        if case .mock = link { return false }       // 对拍里 `runMockScreen` 恒回 false
        dismissSheet()
        overlay = nil
        switch link {
        case .channel(let ch):
            reset(to: ch)
        case .keeper(let say, let mic):
            reset(to: .keeper)
            if let say { keeperText = say }
            _ = mic                                   // `keeperRequest` 不在对拍里（新路由那边另有断言）
        case .shop(let id):
            reset(to: .street)
            push(.shop(id))
        case .pay(let shopID):
            reset(to: .street)
            push(.shopPay(shopID: shopID, draft: nil))
        case .closeToday:
            reset(to: .street)
        case .receipt(let id):
            reset(to: .street)
            push(.receipt(id))
        case .bank(let counter):
            reset(to: .street)
            push(.bank(counter))
        case .settings(let power):
            reset(to: .keeper)
            push(.settings)
            if power { sheet = .power }
        case .mock:
            break
        }
        return true
    }

    func closeTodayFromWidget() {
        dismissSheet()
        overlay = nil
        reset(to: .street)
        if let dayKey = closeDay.value { overlay = .dayClosed(dayKey: dayKey) }
    }

    private func reset(to ch: STChannel) {
        channel = ch
        paths[ch] = []
    }
}

/// 对拍里新旧两边共用的一格可变值。
@MainActor
private final class FuzzBox<T> {
    var value: T
    init(_ value: T) { self.value = value }
}

// MARK: - 固定种子的伪随机（SplitMix64）

private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: - 对拍用的操作

private let fuzzA = UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!
private let fuzzB = UUID(uuidString: "00000000-0000-4000-8000-0000000000B2")!

private enum FuzzOp: CustomStringConvertible {
    case go(STChannel)
    case push(STRoute)
    case pop
    case popToRoot
    case setPathProperty([STRoute])
    case setPathFor([STRoute], STChannel)
    case showKeeperChat            // 旧：go(.keeper) + popToRoot
    case pushCarried(STRoute)      // 旧：push
    case noteTouched(STPaneRole)   // 旧：没有
    case requestKeeperFocus        // 旧：没有
    case present(STSheet)
    case presentIn(STSheet, STPaneRole)
    case dismissSheet
    case commitPendingSheet
    case show(STOverlay)
    case hideOverlay
    case open(STDeepLink)
    case startOnboarding(OnboardingStep, STChannel?)
    case advanceOnboarding
    case finishOnboarding
    case closeToday(String?)
    case keeperText(String)

    var description: String {
        switch self {
        case .go(let c): return "go(\(c))"
        case .push(let r): return "push(\(r))"
        case .pop: return "pop"
        case .popToRoot: return "popToRoot"
        case .setPathProperty(let p): return "path = \(p)"
        case .setPathFor(let p, let c): return "setPath(\(p), for: \(c))"
        case .showKeeperChat: return "showKeeperChat ↔ go(.keeper)+popToRoot"
        case .pushCarried(let r): return "pushCarried(\(r)) ↔ push"
        case .noteTouched(let p): return "noteTouched(\(p))"
        case .requestKeeperFocus: return "requestKeeperFocus"
        case .present(let s): return "present(\(s.debugName))"
        case .presentIn(let s, let p): return "present(\(s.debugName), in: \(p))"
        case .dismissSheet: return "dismissSheet"
        case .commitPendingSheet: return "commitPendingSheet"
        case .show(let o): return "show(\(o.debugName))"
        case .hideOverlay: return "hideOverlay"
        case .open(let l): return "open(\(l.url))"
        case .startOnboarding(let s, let c): return "startOnboarding(\(s), returningTo: \(String(describing: c)))"
        case .advanceOnboarding: return "advanceOnboarding"
        case .finishOnboarding: return "finishOnboarding"
        case .closeToday(let d): return "closeTodayFromWidget(day: \(String(describing: d)))"
        case .keeperText(let t): return "keeperText = \"\(t)\""
        }
    }

    @MainActor func apply(to r: AppRouter, closeDay: FuzzBox<String?>) {
        switch self {
        case .go(let c): r.go(c)
        case .push(let route): r.push(route)
        case .pop: r.pop()
        case .popToRoot: r.popToRoot()
        case .setPathProperty(let p): r.path = p
        case .setPathFor(let p, let c): r.setPath(p, for: c)
        case .showKeeperChat: r.showKeeperChat()
        case .pushCarried(let route): r.pushCarried(route)
        case .noteTouched(let pane): r.noteTouched(pane)
        case .requestKeeperFocus: r.requestKeeperFocus()
        case .present(let s): r.present(s)
        case .presentIn(let s, let pane): r.present(s, in: pane)
        case .dismissSheet: r.dismissSheet()
        case .commitPendingSheet: r.commitPendingSheet()
        case .show(let o): r.show(o)
        case .hideOverlay: r.hideOverlay()
        case .open(let link): r.open(link)
        case .startOnboarding(let step, let back): r.startOnboarding(at: step, returningTo: back)
        case .advanceOnboarding: r.advanceOnboarding()
        case .finishOnboarding: r.finishOnboarding(now: Date(timeIntervalSince1970: 1_790_000_000))
        case .closeToday(let day):
            closeDay.value = day
            r.closeTodayFromWidget()
        case .keeperText(let t): r.keeperText = t
        }
    }

    @MainActor func apply(to r: OldRouter) {
        switch self {
        case .go(let c): r.go(c)
        case .push(let route): r.push(route)
        case .pop: r.pop()
        case .popToRoot: r.popToRoot()
        case .setPathProperty(let p): r.path = p
        case .setPathFor(let p, let c): r.setPath(p, for: c)
        case .showKeeperChat:
            r.go(.keeper)
            r.popToRoot()
        case .pushCarried(let route): r.push(route)
        case .noteTouched, .requestKeeperFocus: break
        case .present(let s), .presentIn(let s, _): r.present(s)
        case .dismissSheet: r.dismissSheet()
        case .commitPendingSheet: r.commitPendingSheet()
        case .show(let o): r.show(o)
        case .hideOverlay: r.hideOverlay()
        case .open(let link): r.open(link)
        case .startOnboarding(let step, let back): r.startOnboarding(at: step, returningTo: back)
        case .advanceOnboarding: r.advanceOnboarding()
        case .finishOnboarding: r.finishOnboarding()
        case .closeToday(let day):
            r.closeDay.value = day
            r.closeTodayFromWidget()
        case .keeperText(let t): r.keeperText = t
        }
    }

    // 候选池（固定数组，随机序列从里面挑）
    static let channels = STChannel.allCases
    static let routes: [STRoute] = [.settings, .history, .bills, .trend, .items, .rules, .shops, .newShop, .about, .taxbox,
                                    .receipt(fuzzA), .shop(fuzzB), .bill(fuzzA), .shopPay(shopID: nil, draft: nil),
                                    .dayRoute(dayKey: "2026-11-24"), .street(currency: "JPY"), .subscription(.manage)]
    static let proposal = KeeperProposal(id: UUID(uuidString: "00000000-0000-4000-8000-0000000000C3")!, summaryZh: "本月电力 £1,200",
                                         summaryEn: "Power £1,200", consequences: [], kind: .setPower(1200))
    static let sheets: [STSheet] = [.power, .period, .exportBackup, .incomeAdd, .newGoal, .reorderShops, .limit(shopID: fuzzA),
                                    .note(receiptID: fuzzB), .keeperConfirm(proposal)]
    static let overlays: [STOverlay] = [.printed(receiptID: fuzzA), .dayClosed(dayKey: "2026-11-24"), .coach(.say), .subscribed]
    static let links: [STDeepLink] = [.channel(.street), .channel(.board), .channel(.ledger), .keeper(say: nil, mic: false),
                                      .keeper(say: "咖啡 32", mic: false), .keeper(say: nil, mic: true), .shop(fuzzA), .pay(shopID: fuzzB),
                                      .pay(shopID: nil), .closeToday, .receipt(fuzzB), .bank(.ious), .bank(.income), .bank(.vault),
                                      .settings(power: true), .settings(power: false), .mock("14-entry")]
    static let texts = ["", "咖啡 32", "把 音乐订阅 那条也", "hello"]
    static let backs: [STChannel?] = [nil, .keeper, .street, .ledger, .board]
    static let days: [String?] = [nil, "2026-11-24"]

    @MainActor static func random(using g: inout SeededGenerator) -> FuzzOp {
        func pick<T>(_ pool: [T]) -> T { pool[Int.random(in: 0..<pool.count, using: &g)] }
        func routeList() -> [STRoute] { (0..<Int.random(in: 0...3, using: &g)).map { _ in pick(routes) } }
        switch Int.random(in: 0..<30, using: &g) {
        case 0, 1, 2: return .go(pick(channels))
        case 3, 4, 5: return .push(pick(routes))
        case 6: return .pop
        case 7: return .popToRoot
        case 8: return .setPathProperty(routeList())
        case 9: return .setPathFor(routeList(), pick(channels))
        case 10, 11: return .showKeeperChat
        case 12, 13: return .pushCarried(pick(routes))
        case 14: return .noteTouched(pick([STPaneRole.main, .keeper]))
        case 15: return .requestKeeperFocus
        case 16, 17: return .present(pick(sheets))
        case 18: return .presentIn(pick(sheets), pick([STPaneRole.main, .keeper]))
        case 19: return .dismissSheet
        case 20: return .commitPendingSheet
        case 21: return .show(pick(overlays))
        case 22: return .hideOverlay
        case 23, 24: return .open(pick(links))
        case 25: return .startOnboarding(pick(OnboardingStep.allCases), pick(backs))
        case 26: return .advanceOnboarding
        case 27: return .finishOnboarding
        case 28: return .closeToday(pick(days))
        default: return .keeperText(pick(texts))
        }
    }
}

// MARK: - 测试

@Suite(.v7Serial) @MainActor
struct AppRouterDuoTests {

    private let idA = UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!
    private let idB = UUID(uuidString: "00000000-0000-4000-8000-0000000000B2")!

    private func dual(_ channel: STChannel = .street) -> AppRouter {
        let r = AppRouter(channel: channel)
        r.sheetSwapDelay = .seconds(3600)        // 计时器不会抢先：要开排队的那张就手动 commit
        r.setArrangement(.dual)
        return r
    }

    private func single(_ channel: STChannel = .street) -> AppRouter {
        let r = AppRouter(channel: channel)
        r.sheetSwapDelay = .seconds(3600)
        return r
    }

    private func url(_ s: String) -> URL { URL(string: s)! }

    /// 等「这一拍结束」把预约清掉（真的主线程任务；最多 5 秒）。预约在 = 栈空时 `channel == .keeper`。
    private func waitReservationGone(_ r: AppRouter) async {
        for _ in 0..<500 where r.keeperStackReservation != nil {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    private struct Snap: Equatable {
        var channel: STChannel
        var street: [STRoute], board: [STRoute], ledger: [STRoute], keeper: [STRoute]
        var path: [STRoute]
        var onboarding: OnboardingStep?
        var onboardingReturnChannel: STChannel?
        var sheet: STSheet?
        var pendingSheet: STSheet?
        var overlay: STOverlay?
        var keeperText: String
        var chrome: Bool
    }

    private func snap(_ r: AppRouter) -> Snap {
        Snap(channel: r.channel, street: r.path(for: .street), board: r.path(for: .board), ledger: r.path(for: .ledger),
             keeper: r.path(for: .keeper), path: r.path, onboarding: r.onboarding, onboardingReturnChannel: r.onboardingReturnChannel,
             sheet: r.sheet, pendingSheet: r.pendingSheet, overlay: r.overlay, keeperText: r.keeperText, chrome: r.showsChannelChrome)
    }

    private func snap(_ r: OldRouter) -> Snap {
        Snap(channel: r.channel, street: r.path(for: .street), board: r.path(for: .board), ledger: r.path(for: .ledger),
             keeper: r.path(for: .keeper), path: r.path, onboarding: r.onboarding, onboardingReturnChannel: r.onboardingReturnChannel,
             sheet: r.sheet, pendingSheet: r.pendingSheet, overlay: r.overlay, keeperText: r.keeperText,
             chrome: oldShowsChannelChrome(r))
    }

    /// 旧的 `showsChannelChrome`（D2 之前，逐字）。
    private func oldShowsChannelChrome(_ r: OldRouter) -> Bool {
        guard let top = r.path.last else {
            if r.channel == .street, let step = r.onboarding { return step.showsShellChrome }
            return true
        }
        return top.showsChannelChrome
    }

    // MARK: ─── A 组：一格逐字照旧 ───

    /// 验收第一条：固定种子的随机操作序列同时驱动新路由（一格）和旧路由的参照实现，**每一步之后**逐项比。
    /// 8 个种子 × 每个 3000 步 = 24000 步；每一步之后比：`channel`、四个栈、`path`、`onboarding`、`onboardingReturnChannel`、
    /// `sheet`、`pendingSheet`、`overlay`、`keeperText`、`showsChannelChrome`；另外查新状态一格时的不变量。
    @Test func singleArrangementIsLiterallyTheOldRouterOnSeededRandomSequences() {
        let savedCompletion = StreetSettings.onboardingCompletedAt
        defer { StreetSettings.onboardingCompletedAt = savedCompletion }
        let seeds: [UInt64] = [1, 2, 3, 20_261_117, 0xD2D2, 7_777_777, 424_242, 0xC0FFEE]
        let stepsPerSeed = 3000
        var totalSteps = 0
        // 序列有没有真的走到各种状态（对拍没走到的状态 = 没对过）：每一种至少出现过一次。
        var reached: [String: Int] = [:]
        for seed in seeds {
            var rng = SeededGenerator(seed: seed)
            let closeDay = FuzzBox<String?>(nil)
            let startChannel = FuzzOp.channels[Int.random(in: 0..<FuzzOp.channels.count, using: &rng)]
            let new = AppRouter(channel: startChannel)
            new.sheetSwapDelay = .seconds(3600)
            new.effects = AppRouterEffects(closeToday: { closeDay.value }, runMockScreen: { _, _ in false },
                                           keeperHasUnpaidDraft: { true })       // 一格时永远不该被问：问了 = 值是 true，会在下面的断言里露馅
            let old = OldRouter(channel: startChannel, closeDay: closeDay)
            var expectedMain: STChannel = startChannel == .keeper ? .street : startChannel
            #expect(new.mainChannel == expectedMain, "seed \(seed) 起点")
            for step in 0..<stepsPerSeed {
                let op = FuzzOp.random(using: &rng)
                op.apply(to: new, closeDay: closeDay)
                op.apply(to: old)
                totalSteps += 1
                let a = snap(new), b = snap(old)
                if a != b {
                    Issue.record("""
                        seed \(seed) · 第 \(step) 步 · \(op)：新旧路由不一致
                        新 \(a)
                        旧 \(b)
                        """)
                    break
                }
                if old.channel != .keeper { expectedMain = old.channel }
                if old.channel == .keeper { reached["在掌柜频道", default: 0] += 1 }
                if old.channel == .keeper && !old.path(for: .keeper).isEmpty { reached["掌柜频道压着页", default: 0] += 1 }
                if old.channel != .keeper && !old.path(for: .keeper).isEmpty { reached["掌柜栈藏着页", default: 0] += 1 }
                if old.onboarding != nil { reached["在引导里", default: 0] += 1 }
                if old.onboardingReturnChannel != nil { reached["引导带着回去的频道", default: 0] += 1 }
                if old.sheet != nil { reached["弹层开着", default: 0] += 1 }
                if old.pendingSheet != nil { reached["弹层排着队", default: 0] += 1 }
                if old.overlay != nil { reached["覆盖层开着", default: 0] += 1 }
                if !old.keeperText.isEmpty { reached["条里有字", default: 0] += 1 }
                if STChannel.allCases.contains(where: { old.path(for: $0).count >= 3 }) { reached["某一栈 ≥ 3 页", default: 0] += 1 }
                var broken: [String] = []
                if new.arrangement != .single { broken.append("arrangement") }
                if new.keeperLayerShown { broken.append("keeperLayerShown") }
                if new.lastTouched != .main { broken.append("lastTouched") }
                if new.keeperFocusRequest != nil { broken.append("keeperFocusRequest") }
                if new.keeperStackReservation != nil { broken.append("预约") }
                if new.onboardingKeeperPeek { broken.append("onboardingKeeperPeek") }        // 2026-11-24 选择题 124 = A 加的：一格时恒 false
                if new.keeperChatVisible != (new.channel == .keeper && new.path(for: .keeper).isEmpty) { broken.append("keeperChatVisible") }
                if new.keeperChannelInFront != (new.channel == .keeper) { broken.append("keeperChannelInFront") }
                if new.mainChannel != expectedMain || new.mainChannel == .keeper { broken.append("mainChannel") }
                if !broken.isEmpty {
                    Issue.record("seed \(seed) · 第 \(step) 步 · \(op)：一格时不变量破了 \(broken)")
                    break
                }
            }
        }
        #expect(totalSteps == seeds.count * stepsPerSeed)      // 中途有不一致会 break、上面已经记了 Issue；这里钉「跑满了」
        let wanted = ["在掌柜频道", "掌柜频道压着页", "掌柜栈藏着页", "在引导里", "引导带着回去的频道", "弹层开着", "弹层排着队", "覆盖层开着", "条里有字",
                      "某一栈 ≥ 3 页"]
        for key in wanted where (reached[key] ?? 0) == 0 {
            Issue.record("对拍序列一次都没走到「\(key)」这种状态")
        }
    }

    @Test func singleKeeperChatVisibleAndInFrontMatchTheOldChecks() {
        // 频道 × 掌柜栈空 / 不空 全组合（旧判据：`channel == .keeper && path(for: .keeper).isEmpty`；apply 的旧判据：`channel != .keeper` 的反面）。
        for channel in STChannel.allCases {
            for keeperStackHasPage in [false, true] {
                let r = single(.street)
                if keeperStackHasPage { r.setPath([.history], for: .keeper) }
                r.go(channel)
                let oldVisible = r.channel == .keeper && r.path(for: .keeper).isEmpty
                #expect(r.keeperChatVisible == oldVisible, "\(channel) 栈\(keeperStackHasPage ? "非空" : "空")")
                #expect(r.keeperChannelInFront == (channel == .keeper), "\(channel) 栈\(keeperStackHasPage ? "非空" : "空")")
                #expect(!r.keeperLayerShown)
            }
        }
        // 一格时掌柜栈压着页：对话看不见，但仍在掌柜频道（apply 的「改好了」那一句照旧不说）。
        let r = single(.keeper)
        r.push(.settings)
        #expect(!r.keeperChatVisible)
        #expect(r.keeperChannelInFront)
    }

    @Test func singleTouchAndFocusAndGoKeeperLeaveNoTrace() async {
        let r = single(.ledger)
        r.noteTouched(.keeper)
        r.requestKeeperFocus()
        #expect(r.lastTouched == .main)
        #expect(r.keeperFocusRequest == nil)
        r.go(.keeper)
        #expect(r.channel == .keeper)
        #expect(r.keeperStackReservation == nil)          // 一格时 go(.keeper) 不留预约
        r.go(.ledger)
        r.push(.trend)                                    // 下一拍的 push 照旧压在当前频道
        #expect(r.path(for: .ledger) == [.trend])
        await Task.yield()
        r.push(.bills)
        #expect(r.path(for: .ledger) == [.trend, .bills])
        #expect(r.path(for: .keeper).isEmpty)
        #expect(r.lastTouched == .main)
    }

    @Test func mainChannelIsRecordedInSingleToo() {
        let r = AppRouter(channel: .keeper)
        #expect(r.mainChannel == .street)                 // init(channel: .keeper) = 街区
        #expect(AppRouter(channel: .ledger).mainChannel == .ledger)
        r.go(.board)
        #expect(r.mainChannel == .board)
        r.go(.keeper)
        #expect(r.mainChannel == .board)                  // go 到掌柜不变
        r.go(.ledger)
        #expect(r.mainChannel == .ledger)
        // 深链
        #expect(r.open(url: url("paylog://board")))
        #expect(r.mainChannel == .board)
        #expect(r.open(url: url("paylog://keeper")))
        #expect(r.mainChannel == .board)
        #expect(r.open(url: url("paylog://settings")))    // reset(.keeper)
        #expect(r.mainChannel == .board)
        #expect(r.open(url: url("paylog://bank/vault")))  // reset(.street)
        #expect(r.mainChannel == .street)
        #expect(r.open(url: url("paylog://closeX")) == false)
        #expect(r.mainChannel == .street)
        r.go(.ledger)
        r.closeTodayFromWidget()
        #expect(r.mainChannel == .street)
        // 引导开始 / 结束
        let saved = StreetSettings.onboardingCompletedAt
        defer { StreetSettings.onboardingCompletedAt = saved }
        r.go(.board)
        r.startOnboarding()
        #expect(r.mainChannel == .street)
        r.go(.ledger)
        r.finishOnboarding(now: Date(timeIntervalSince1970: 1_790_000_000))
        #expect(r.mainChannel == .ledger)
        r.go(.keeper)
        r.push(.settings)
        r.startOnboarding(returningTo: .keeper)
        #expect(r.mainChannel == .street)
        r.finishOnboarding(now: Date(timeIntervalSince1970: 1_790_000_000))
        #expect(r.channel == .keeper)
        #expect(r.mainChannel == .street)                 // 回掌柜不动
        // 设置里「再看一遍」回到别的频道（设置压在那个频道的栈上）
        r.go(.board)
        r.push(.settings)
        r.startOnboarding(returningTo: .board)
        r.finishOnboarding(now: Date(timeIntervalSince1970: 1_790_000_000))
        #expect(r.channel == .board)
        #expect(r.mainChannel == .board)
    }

    // MARK: ─── B 组：两格 ───

    // 5. go(.keeper) 与预约

    @Test func goKeeperAloneMovesNothingAndNotesTheTouch() async {
        let r = dual(.ledger)
        r.push(.trend)
        let before = snap(r)
        r.go(.keeper)
        #expect(r.lastTouched == .keeper)
        #expect(r.path(for: .keeper).isEmpty)
        #expect(!r.keeperLayerShown)
        #expect(r.path(for: .ledger) == [.trend])
        #expect(r.mainChannel == .ledger)
        // 同一拍里 channel 读成 .keeper（预约：接下来的 push / path 写进掌柜栈）；这一拍结束之后右格原样。
        #expect(r.channel == .keeper)
        await waitReservationGone(r)
        #expect(r.keeperStackReservation == nil)
        #expect(snap(r) == before)
    }

    @Test func goKeeperThenPushOrPathLandsOnTheKeeperLayer() {
        let r = dual(.ledger)
        r.push(.trend)
        r.go(.keeper)
        r.push(.bills)
        #expect(r.path(for: .keeper) == [.bills])
        #expect(r.keeperLayerShown)
        #expect(r.channel == .keeper)
        #expect(r.path == [.bills])
        #expect(r.mainChannel == .ledger)
        #expect(r.path(for: .ledger) == [.trend])         // App 格那一栈没碰

        let s = dual(.street)
        s.go(.keeper)
        s.path = [.bills, .bill(idA)]
        #expect(s.path(for: .keeper) == [.bills, .bill(idA)])
        #expect(s.keeperLayerShown)
        #expect(s.path(for: .street).isEmpty)
    }

    @Test func reservationEndsWithTheTickAndLaterPushesGoToTheMainStack() async {
        let r = dual(.board)
        r.go(.keeper)
        #expect(r.keeperStackReservation != nil)
        await waitReservationGone(r)
        #expect(r.keeperStackReservation == nil)
        #expect(r.channel == .board)
        r.push(.items)
        #expect(r.path(for: .board) == [.items])
        #expect(r.path(for: .keeper).isEmpty)
        #expect(!r.keeperLayerShown)
    }

    @Test func anOldReservationExpiringAfterANewOneDoesNotClearTheNewOne() async {
        let r = dual(.street)
        r.go(.keeper)
        let first = r.keeperStackReservation
        #expect(first != nil)
        r.go(.keeper)                                      // 第二次：新号顶掉旧号
        let second = r.keeperStackReservation
        #expect(second != nil)
        #expect(first != second)
        // 构造「第一次的到期在第二次之后才跑」：
        r.expireKeeperReservation(first!)
        #expect(r.keeperStackReservation == second)        // 新的还在
        r.push(.history)
        #expect(r.path(for: .keeper) == [.history])        // 照样压进掌柜栈
        // 新的自己到期才清。
        r.expireKeeperReservation(second!)
        #expect(r.keeperStackReservation == nil)
        r.expireKeeperReservation(second!)                 // 重复到期什么都不做
        #expect(r.keeperStackReservation == nil)
        await waitReservationGone(r)                       // 真的任务也跑完，不留尾巴
    }

    @Test func goKeeperThenGoOtherThenPushLandsOnTheOtherChannel() {
        let r = dual(.street)
        r.go(.keeper)
        r.go(.ledger)
        r.push(.trend)
        #expect(r.path(for: .ledger) == [.trend])
        #expect(r.path(for: .keeper).isEmpty)
        #expect(r.channel == .ledger)
        #expect(r.keeperStackReservation == nil)           // go(别的) 清预约
        #expect(r.lastTouched == .main)
    }

    // 7. Q1 = A

    @Test func q1SwitchingChannelClosesTheKeeperCarriedPage() {
        let r = dual(.street)
        r.go(.ledger)
        r.push(.trend)                                     // 账本栈压着一页
        r.go(.keeper)
        r.push(.bills)                                     // 掌柜带去固定账单
        #expect(r.keeperLayerShown)
        r.go(.ledger)                                      // 点条上的账本（或代码里 go）
        #expect(r.path(for: .keeper).isEmpty)              // 那一页就此关掉
        #expect(!r.keeperLayerShown)
        #expect(r.channel == .ledger)
        #expect(r.path == [.trend])                        // 账本栈原样
        #expect(r.lastTouched == .main)
    }

    @Test func q1GoStreetAndBoardAlsoCloseIt() {
        for target in [STChannel.street, .board, .ledger] {
            let r = dual(.board)
            r.go(.keeper)
            r.push(.settings)
            r.go(target)
            #expect(r.path(for: .keeper).isEmpty, "\(target)")
            #expect(r.channel == target)
            #expect(r.mainChannel == target)
        }
    }

    @Test func q1SingleToDualClearsTheHiddenKeeperStackWhenCameFromAnotherChannel() {
        let r = single(.street)
        r.go(.keeper)
        r.push(.settings)                                  // 掌柜栈上的页
        r.go(.ledger)                                      // 离开掌柜频道，那一页藏在掌柜栈里
        r.push(.trend)
        #expect(r.path(for: .keeper) == [.settings])
        r.setArrangement(.dual)
        #expect(r.path(for: .keeper).isEmpty)              // 清掉
        #expect(!r.keeperLayerShown)
        #expect(r.channel == .ledger)
        #expect(r.path == [.trend])                        // 账本栈原样
    }

    // 8. Q2 = A

    @Test func q2ShowKeeperChatWithTheLayerShownKeepsTheLayer() {
        let r = dual(.street)
        r.go(.keeper)
        r.push(.bills)
        r.noteTouched(.main)
        r.showKeeperChat()
        #expect(r.path(for: .keeper) == [.bills])          // 掌柜栈原样
        #expect(r.channel == .keeper)
        #expect(r.lastTouched == .keeper)
    }

    @Test func showKeeperChatWithoutALayerMovesNothingOnTheRight() {
        let r = dual(.ledger)
        r.push(.trend)
        r.noteTouched(.main)
        let before = snap(r)
        r.showKeeperChat()
        #expect(snap(r) == before)                         // 右格的频道和栈都不动
        #expect(r.lastTouched == .keeper)
        #expect(r.keeperStackReservation == nil)
    }

    // 9. pushCarried

    @Test func pushCarriedGoesToTheKeeperStackAndShowsTheLayer() {
        let r = dual(.ledger)
        r.push(.trend)
        r.pushCarried(.history)
        #expect(r.path(for: .keeper) == [.history])
        #expect(r.keeperLayerShown)
        #expect(r.channel == .keeper)
        #expect(r.mainChannel == .ledger)                  // mainChannel 不变
        #expect(r.path(for: .ledger) == [.trend])
        #expect(r.lastTouched == .main)                    // lastTouched 不动
        r.pushCarried(.settings)
        #expect(r.path(for: .keeper) == [.history, .settings])
    }

    @Test func pushCarriedDuringOnboardingIsPlainPush() {
        let r = dual(.street)
        r.startOnboarding(at: .say)
        r.pushCarried(.shopPay(shopID: nil, draft: nil))
        #expect(r.path(for: .street) == [.shopPay(shopID: nil, draft: nil)])
        #expect(r.path(for: .keeper).isEmpty)
        #expect(!r.keeperLayerShown)
    }

    @Test func popEmptyingTheKeeperStackClosesTheLayerAndShowsMainChannel() {
        let r = dual(.ledger)
        r.push(.trend)
        r.pushCarried(.bills)
        r.pop()
        #expect(!r.keeperLayerShown)
        #expect(r.channel == r.mainChannel)                // 按了回到刚才的频道
        #expect(r.channel == .ledger)
        #expect(r.path == [.trend])
        r.pushCarried(.bills)
        r.pushCarried(.bill(idA))
        r.popToRoot()
        #expect(!r.keeperLayerShown)
        #expect(r.channel == .ledger)
        r.pushCarried(.rules)
        r.path = []                                        // path 的 setter 写掌柜栈
        #expect(!r.keeperLayerShown)
        r.pushCarried(.rules)
        r.setPath([], for: .keeper)                        // NavigationStack 的写回
        #expect(!r.keeperLayerShown)
        #expect(r.channel == .ledger)
    }

    @Test func setPathWritesTheNamedStackInBothArrangements() {
        let r = dual(.street)
        r.setPath([.bills], for: .ledger)
        #expect(r.path(for: .ledger) == [.bills])
        #expect(r.path.isEmpty)                            // 没动 App 格显示的那一栈
        r.setPath([.history], for: .keeper)
        #expect(r.keeperLayerShown)
        #expect(r.path == [.history])
    }

    // 10. 恒 true

    @Test func keeperChatVisibleAndInFrontAreAlwaysTrueWhenDual() {
        let r = dual(.street)
        #expect(r.keeperChatVisible && r.keeperChannelInFront)
        r.go(.ledger)
        #expect(r.keeperChatVisible && r.keeperChannelInFront)
        r.pushCarried(.settings)
        #expect(r.keeperChatVisible && r.keeperChannelInFront)
        r.startOnboarding()
        #expect(r.keeperChatVisible && r.keeperChannelInFront)
    }

    // 11. 弹层在哪一格

    @Test func preferredPaneIsKeeperOnlyForTheKeeperConfirm() {
        let all: [STSheet] = [.limit(shopID: idA), .rename(shopID: idA), .pickShop(.shopPay), .closeShop(shopID: idA), .billDay(billID: idA),
                              .deleteBill(idA), .note(receiptID: idA), .time(receiptID: idA), .vaultSave(goalID: nil, withdraw: false),
                              .incomeAdd, .newGoal, .deleteEntry(idA), .dueBill(idA), .pickEntryShop(receiptID: idA), .amount(receiptID: idA),
                              .power, .period, .tags(receiptID: idA), .taxExport(taxYear: 2026), .exportBackup,
                              .keeperConfirm(FuzzOp.proposal), .reorderShops]
        #expect(all.count == 22)
        for sheet in all {
            if case .keeperConfirm = sheet {
                #expect(sheet.preferredPane == .keeper)
            } else {
                #expect(sheet.preferredPane == .main, "\(sheet.debugName)")
            }
        }
    }

    @Test func presentRecordsWhichPane() {
        let r = dual(.street)
        r.present(.keeperConfirm(FuzzOp.proposal))
        #expect(r.sheetPane == .keeper)
        r.dismissSheet()
        #expect(r.sheetPane == .keeper)                    // dismissSheet 不改 sheetPane（滑下去那 0.22 秒壳还要知道）
        r.present(.power)
        #expect(r.sheetPane == .main)
        r.dismissSheet()
        r.present(.period, in: .keeper)                    // 指定的格生效
        #expect(r.sheetPane == .keeper)
        r.dismissSheet()
        r.present(.keeperConfirm(FuzzOp.proposal), in: .main)
        #expect(r.sheetPane == .main)
    }

    @Test func queuedSheetPaneTakesEffectOnlyAtCommit() {
        let r = dual(.street)
        r.present(.power)                                  // App 格
        #expect(r.sheetPane == .main)
        r.present(.keeperConfirm(FuzzOp.proposal))         // 先关再开：排队
        #expect(r.sheet == nil)
        #expect(r.pendingSheet == .keeperConfirm(FuzzOp.proposal))
        #expect(r.sheetPane == .main)                      // 旧的滑下去期间还是旧的
        r.commitPendingSheet()
        #expect(r.sheet == .keeperConfirm(FuzzOp.proposal))
        #expect(r.sheetPane == .keeper)
        r.present(.keeperConfirm(FuzzOp.proposal), in: .main)   // 同一张再开：什么都不变
        #expect(r.sheetPane == .keeper)
        #expect(r.sheet == .keeperConfirm(FuzzOp.proposal))
        // 还在滑下去时又要开别的：排队的换成最新的，格也换成最新的（中间那张排在掌柜格、最新的在 App 格，开出来的该是 App 格）
        r.present(.period, in: .keeper)
        r.present(.exportBackup)
        #expect(r.sheetPane == .keeper)                    // 仍是上一张的
        #expect(r.pendingSheet == .exportBackup)
        r.commitPendingSheet()
        #expect(r.sheet == .exportBackup)
        #expect(r.sheetPane == .main)
        r.present(.limit(shopID: idA))
        r.present(.keeperConfirm(FuzzOp.proposal))
        r.commitPendingSheet()
        #expect(r.sheetPane == .keeper)
    }

    @Test func settingsPowerDeepLinkOpensThePowerSheetOnTheMainPane() {
        for arrangement in [STArrangement.single, .dual] {
            let r = arrangement == .dual ? dual(.street) : single(.street)
            r.present(.keeperConfirm(FuzzOp.proposal))     // 先把 sheetPane 弄成 .keeper
            #expect(r.sheetPane == .keeper)
            #expect(r.open(url: url("paylog://settings/power")))
            #expect(r.sheet == .power)
            #expect(r.sheetPane == .main)
        }
    }

    // 12. 深链两格

    @Test func dualEntityLinksLandOnTheStreetStackAndCloseTheKeeperLayer() {
        let links = ["paylog://shop/\(idA.uuidString)", "paylog://pay/\(idB.uuidString)", "paylog://pay", "paylog://receipt/\(idA.uuidString)",
                     "paylog://bank/income", "paylog://close"]
        let expected: [[STRoute]] = [[.shop(idA)], [.shopPay(shopID: idB, draft: nil)], [.shopPay(shopID: nil, draft: nil)], [.receipt(idA)],
                                     [.bank(.income)], []]
        for (link, route) in zip(links, expected) {
            let r = dual(.ledger)
            r.go(.keeper)
            r.push(.bills)                                 // 掌柜层开着
            r.noteTouched(.keeper)
            #expect(r.open(url: url(link)), "\(link)")
            #expect(r.path(for: .street) == route, "\(link)")
            #expect(r.path(for: .keeper).isEmpty, "\(link)")
            #expect(!r.keeperLayerShown, "\(link)")
            #expect(r.lastTouched == .main, "\(link)")
            #expect(r.channel == .street, "\(link)")
            #expect(r.mainChannel == .street, "\(link)")
        }
    }

    @Test func dualSettingsLinkShowsSettingsOnTheKeeperLayer() {
        let r = dual(.ledger)
        r.push(.trend)
        #expect(r.open(url: url("paylog://settings")))
        #expect(r.path(for: .keeper) == [.settings])
        #expect(r.keeperLayerShown)
        #expect(r.channel == .keeper)
        #expect(r.lastTouched == .keeper)
        #expect(r.mainChannel == .ledger)
        #expect(r.path(for: .ledger) == [.trend])
        #expect(r.sheet == nil)

        #expect(r.open(url: url("paylog://settings/power")))
        #expect(r.path(for: .keeper) == [.settings])       // 再来一次：栈清了重压，不叠
        #expect(r.keeperLayerShown)
        #expect(r.sheet == .power)
    }

    @Test func dualKeeperLinkOnlyFillsTheBarAndMovesNothing() {
        let r = dual(.ledger)
        r.push(.trend)
        let before = snap(r)
        #expect(r.open(url: url("paylog://keeper?say=%E5%92%96%E5%95%A1%2032&mic=1")))
        #expect(r.keeperText == "咖啡 32")
        #expect(r.keeperRequest?.mic == true)
        #expect(r.lastTouched == .keeper)
        var after = snap(r)
        after.keeperText = before.keeperText
        #expect(after == before)                           // 右格和各栈都不动
        // 掌柜层显示着时也不动
        r.pushCarried(.bills)
        r.noteTouched(.main)
        r.keeperRequest = nil
        #expect(r.open(url: url("paylog://keeper")))
        #expect(r.path(for: .keeper) == [.bills])
        #expect(r.keeperLayerShown)
        #expect(r.lastTouched == .keeper)
        #expect(r.keeperRequest == nil)
    }

    @Test func dualChannelLinksGoToTheRootOfThatChannelAndCloseTheLayer() {
        for target in ["street", "board", "ledger"] {
            let r = dual(.street)
            r.go(.ledger)
            r.push(.trend)
            r.pushCarried(.bills)
            #expect(r.open(url: url("paylog://\(target)")))
            let ch = STChannel(rawValue: target)!
            #expect(r.channel == ch, "\(target)")
            #expect(r.path(for: ch).isEmpty, "\(target)")       // 那一频道根页
            #expect(r.path(for: .keeper).isEmpty, "\(target)")
            #expect(r.lastTouched == .main, "\(target)")
        }
    }

    @Test func dualDeepLinkClosesOpenSheetAndOverlayFirst() {
        let r = dual(.street)
        r.present(.power)
        #expect(r.open(url: url("paylog://ledger")))
        #expect(r.sheet == nil)
        r.show(.printed(receiptID: idA))
        #expect(r.open(url: url("paylog://settings")))
        #expect(r.overlay == nil)
    }

    // 13. 引导两格

    @Test func dualOnboardingStartClosesTheLayerAndShowsTheStreet() {
        let r = dual(.ledger)
        r.push(.trend)
        r.pushCarried(.settings)
        r.noteTouched(.keeper)
        r.startOnboarding()
        #expect(r.onboarding == .start)
        #expect(r.channel == .street)
        #expect(r.mainChannel == .street)
        #expect(r.path(for: .keeper).isEmpty)
        #expect(!r.keeperLayerShown)
        #expect(r.path(for: .street).isEmpty)
        #expect(r.path(for: .ledger) == [.trend])          // 别的频道的栈不动
        #expect(r.lastTouched == .main)
        #expect(r.keeperStackReservation == nil)
    }

    @Test func dualOnboardingFromTheKeeperLayerSettingsReturnsToTheLayer() {
        let saved = StreetSettings.onboardingCompletedAt
        defer { StreetSettings.onboardingCompletedAt = saved }
        let r = dual(.street)
        r.pushCarried(.settings)                           // 设置在掌柜层
        #expect(r.channel == .keeper)
        r.startOnboarding(returningTo: r.channel)          // 「再看一遍」：设置所在的频道 = .keeper
        #expect(r.path(for: .keeper).isEmpty)
        r.finishOnboarding(now: Date(timeIntervalSince1970: 1_790_000_000))
        #expect(r.path(for: .keeper) == [.settings])       // 掌柜层显示设置
        #expect(r.keeperLayerShown)
        #expect(r.channel == .keeper)
        #expect(r.onboarding == nil)
        #expect(r.onboardingReturnChannel == nil)
    }

    @Test func dualOnboardingFromAStreetStackSettingsReturnsToThatStack() {
        let saved = StreetSettings.onboardingCompletedAt
        defer { StreetSettings.onboardingCompletedAt = saved }
        let r = dual(.street)
        r.push(.settings)                                  // 设置在街区栈上
        r.startOnboarding(returningTo: .street)            // 进引导时街区栈清空
        #expect(r.path(for: .street).isEmpty)
        r.finishOnboarding(now: Date(timeIntervalSince1970: 1_790_000_000))
        #expect(r.path(for: .street) == [.settings])       // 再压一页设置
        #expect(r.mainChannel == .street)
        #expect(r.channel == .street)
        #expect(!r.keeperLayerShown)

        // 设置在账本栈上：换回账本、掌柜层收起
        let l = dual(.street)
        l.go(.ledger)
        l.push(.settings)
        l.pushCarried(.history)                            // 顺手让掌柜层也开着
        l.startOnboarding(returningTo: .ledger)
        l.finishOnboarding(now: Date(timeIntervalSince1970: 1_790_000_000))
        #expect(l.mainChannel == .ledger)
        #expect(l.channel == .ledger)
        #expect(l.path(for: .ledger) == [.settings])       // 进引导时没清账本栈、设置还在顶上，不重复压
        #expect(l.path(for: .keeper).isEmpty)
    }

    // 14. §3.3 换算表每一行

    @Test func singleToDualWhileInTheConversation() {
        let r = single(.street)
        r.go(.ledger)
        r.go(.keeper)                                      // 在对话（掌柜栈空）
        r.keeperText = "咖啡"
        r.setArrangement(.dual)
        #expect(r.arrangement == .dual)
        #expect(r.mainChannel == .ledger)                  // 上一次的频道
        #expect(r.channel == .ledger)
        #expect(r.lastTouched == .keeper)
        #expect(r.path(for: .keeper).isEmpty)
        #expect(!r.keeperLayerShown)
        #expect(r.keeperText == "咖啡")

        let fresh = AppRouter(channel: .keeper)            // 默认街区
        fresh.setArrangement(.dual)
        #expect(fresh.mainChannel == .street)
        #expect(fresh.channel == .street)
    }

    @Test func singleToDualWhileOnAPageOnTheKeeperStack() {
        let r = single(.ledger)
        r.go(.keeper)
        r.push(.bills)                                     // 外屏那一页
        r.setArrangement(.dual)
        #expect(r.path(for: .keeper) == [.bills])          // 栈原样
        #expect(r.keeperLayerShown)
        #expect(r.channel == .keeper)                      // 外屏那一页去了 App 格
        #expect(r.mainChannel == .ledger)
        #expect(r.lastTouched == .main)
        #expect(r.keeperChatVisible)                       // 对话出现在掌柜格
    }

    @Test func singleToDualWhileInAnotherChannel() {
        let r = single(.street)
        r.go(.board)
        r.push(.items)
        r.setArrangement(.dual)
        #expect(r.mainChannel == .board)
        #expect(r.channel == .board)
        #expect(r.path == [.items])
        #expect(r.path(for: .keeper).isEmpty)
        #expect(r.lastTouched == .main)
    }

    private func dualToSingle(_ r: AppRouter) -> STChannel {
        r.setArrangement(.single)
        return r.channel
    }

    @Test func dualToSingleOverlayShowsTheMainCell() {
        let r = dual(.ledger)
        r.noteTouched(.keeper)                             // 就算最后碰的是掌柜格
        r.show(.printed(receiptID: idA))
        #expect(dualToSingle(r) == .ledger)                // ① 覆盖层永远在 App 格
        // 覆盖层 + 掌柜层显示着：露的是掌柜层那一页（App 格此刻显示的）
        let s = dual(.ledger)
        s.pushCarried(.bills)
        s.show(.dayClosed(dayKey: "2026-11-24"))
        #expect(dualToSingle(s) == .keeper)
        #expect(s.path == [.bills])
    }

    @Test func dualToSingleSheetShowsTheCellItIsIn() {
        let keeperSheet = dual(.ledger)
        keeperSheet.present(.keeperConfirm(FuzzOp.proposal))
        #expect(dualToSingle(keeperSheet) == .keeper)      // ② 弹层在掌柜格 ⇒ 掌柜
        #expect(keeperSheet.keeperChatVisible)             // 单格、掌柜栈空 ⇒ 对话
        #expect(keeperSheet.sheet == .keeperConfirm(FuzzOp.proposal))   // 弹层不动

        let mainSheet = dual(.ledger)
        mainSheet.noteTouched(.keeper)
        mainSheet.present(.power)
        #expect(dualToSingle(mainSheet) == .ledger)        // 弹层在 App 格 ⇒ App 格（不看最后碰的）

        let mainSheetOverLayer = dual(.ledger)
        mainSheetOverLayer.pushCarried(.bills)
        mainSheetOverLayer.present(.period)
        #expect(dualToSingle(mainSheetOverLayer) == .keeper)   // App 格此刻显示的是掌柜层那一页

        // 只有排着队的那张（旧的已关、新的还在等 0.22 秒开）：合上之后马上开出来的是它，露的是它所在的那一格，不是旧那张的格。
        let queued = dual(.ledger)
        queued.present(.power)                             // 旧的在 App 格
        queued.present(.keeperConfirm(FuzzOp.proposal))    // 排着队的在掌柜格
        #expect(queued.sheet == nil && queued.pendingSheet != nil)
        #expect(queued.sheetPane == .main)                 // 排队期间 sheetPane 仍是旧的（壳要用它画旧那张滑下去）
        #expect(dualToSingle(queued) == .keeper)           // 露掌柜
        #expect(queued.sheetPane == .main)                 // setArrangement 不改 sheetPane 的记法

        let queuedOther = dual(.ledger)
        queuedOther.noteTouched(.keeper)
        queuedOther.present(.keeperConfirm(FuzzOp.proposal))   // 旧的在掌柜格
        queuedOther.present(.power)                            // 排着队的在 App 格
        #expect(queuedOther.sheet == nil && queuedOther.pendingSheet == .power)
        #expect(queuedOther.sheetPane == .keeper)
        #expect(dualToSingle(queuedOther) == .ledger)          // 露 App 格

        let queuedOverLayer = dual(.ledger)
        queuedOverLayer.pushCarried(.bills)
        queuedOverLayer.present(.keeperConfirm(FuzzOp.proposal))
        queuedOverLayer.present(.period)                       // 排着队的在 App 格，App 格此刻显示掌柜层那一页
        #expect(dualToSingle(queuedOverLayer) == .keeper)
    }

    @Test func dualToSingleKeeperLayerShowsThePageRegardlessOfTouch() {
        let r = dual(.ledger)
        r.pushCarried(.bills)
        r.noteTouched(.main)
        #expect(dualToSingle(r) == .keeper)                // ③ 露那一页（G1-4，不看最后碰的是哪一格）
        #expect(r.path == [.bills])
        #expect(!r.keeperChatVisible)
        r.pop()
        #expect(r.keeperChatVisible)                       // 返回回到对话
    }

    @Test func dualToSingleLastTouchedKeeperOrUnpaidDraftShowsTheConversation() {
        let touched = dual(.street)
        touched.noteTouched(.keeper)
        #expect(dualToSingle(touched) == .keeper)          // ④ 最后碰的是掌柜格

        var asked = 0
        let draft = dual(.street)
        draft.effects = AppRouterEffects(closeToday: { nil }, runMockScreen: { _, _ in false }, keeperHasUnpaidDraft: { asked += 1; return true })
        draft.noteTouched(.main)
        #expect(dualToSingle(draft) == .keeper)            // ④ 掌柜格里有没付的草稿卡
        #expect(asked == 1)

        let none = dual(.street)
        none.go(.board)
        none.effects = AppRouterEffects(closeToday: { nil }, runMockScreen: { _, _ in false }, keeperHasUnpaidDraft: { asked += 1; return false })
        #expect(dualToSingle(none) == .board)              // ⑤ 都没有 ⇒ mainChannel
        #expect(asked == 2)
    }

    @Test func dualToSingleDoesNotAskForTheDraftWhenAnEarlierRuleAlreadyDecided() {
        var asked = 0
        func make() -> AppRouter {
            let r = dual(.ledger)
            r.effects = AppRouterEffects(closeToday: { nil }, runMockScreen: { _, _ in false }, keeperHasUnpaidDraft: { asked += 1; return true })
            return r
        }
        let withOverlay = make(); withOverlay.show(.subscribed); _ = dualToSingle(withOverlay)
        let withSheet = make(); withSheet.present(.power); _ = dualToSingle(withSheet)
        let withLayer = make(); withLayer.pushCarried(.bills); _ = dualToSingle(withLayer)
        let touched = make(); touched.noteTouched(.keeper); _ = dualToSingle(touched)
        #expect(asked == 0)
    }

    @Test func dualToSingleKeepsEveryStackAndTheTypedText() {
        let r = dual(.street)
        r.go(.ledger)
        r.push(.trend)
        r.go(.board)
        r.push(.items)
        r.pushCarried(.bills)
        r.keeperText = "写到一半"
        let before = snap(r)
        r.setArrangement(.single)
        var after = snap(r)
        #expect(after.keeper == before.keeper && after.street == before.street && after.board == before.board && after.ledger == before.ledger)
        #expect(r.keeperText == "写到一半")
        after.channel = before.channel
        after.path = before.path
        after.chrome = before.chrome
        #expect(after == before)
    }

    @Test func settingTheSameArrangementTwiceChangesNothing() {
        let r = single(.ledger)
        r.push(.trend)
        let a = snap(r)
        r.setArrangement(.single)
        #expect(snap(r) == a)
        r.setArrangement(.dual)
        let b = snap(r)
        let main = r.mainChannel, touched = r.lastTouched
        r.setArrangement(.dual)
        #expect(snap(r) == b)
        #expect(r.mainChannel == main && r.lastTouched == touched && r.arrangement == .dual)
        r.go(.keeper)                                      // 留一个预约，再设同一个值：预约也不被清
        let token = r.keeperStackReservation
        r.setArrangement(.dual)
        #expect(r.keeperStackReservation == token)
    }

    @Test func switchingArrangementClearsAnyReservation() {
        let r = dual(.street)
        r.go(.keeper)
        #expect(r.keeperStackReservation != nil)
        r.setArrangement(.single)
        #expect(r.keeperStackReservation == nil)
        r.setArrangement(.dual)
        r.go(.keeper)
        r.setArrangement(.single)
        r.setArrangement(.dual)
        #expect(r.keeperStackReservation == nil)
    }

    // 15. G1-4 那一串（稿图 181 → 182 → 183）

    @Test func g14FoldingWhileTypingWithAKeeperCarriedPageOpen() {
        let r = dual(.street)
        r.go(.keeper)
        r.push(.bills)                                     // 181：右格是掌柜带去的固定账单
        r.noteTouched(.keeper)                             // 人在左格的掌柜条里打字
        r.keeperText = "把 音乐订阅 那条也"
        r.setArrangement(.single)                          // 182：合上
        #expect(r.channel == .keeper)
        #expect(r.path == [.bills])                        // 露那一页
        #expect(r.keeperText == "把 音乐订阅 那条也")        // 字还在
        r.pop()                                            // 183：按返回
        #expect(r.keeperChatVisible)                       // 回到对话
        #expect(r.keeperText == "把 音乐订阅 那条也")
        r.setArrangement(.dual)                            // 再开
        #expect(r.keeperChatVisible)                       // 对话去掌柜格
        #expect(r.mainChannel == .street)                  // 回到合之前那一个（街区）
        #expect(r.channel == .street)
        #expect(r.keeperText == "把 音乐订阅 那条也")
    }

    // 16. 合 → 开 → 合 往返

    @Test func roundTripFromTheLedgerKeepsTheLedgerStack() {
        let r = single(.ledger)
        r.push(.trend)
        r.setArrangement(.dual)
        r.setArrangement(.single)
        #expect(r.channel == .ledger)
        #expect(r.path == [.trend])
        #expect(r.path(for: .keeper).isEmpty)
    }

    @Test func roundTripFromTheKeeperConversationWhileTyping() {
        let r = single(.ledger)
        r.push(.trend)
        r.go(.keeper)
        r.keeperText = "咖啡 4.6"
        r.setArrangement(.dual)
        #expect(r.keeperChatVisible)
        #expect(r.channel == .ledger)                      // 对话去了掌柜格，App 格露上一次的频道
        #expect(r.path == [.trend])
        r.setArrangement(.single)
        #expect(r.channel == .keeper)                      // 开 → 合：最后碰的是掌柜格 ⇒ 回到掌柜对话
        #expect(r.keeperChatVisible)
        #expect(r.keeperText == "咖啡 4.6")
        #expect(r.path(for: .ledger) == [.trend])          // 账本栈还在
    }

    @Test func roundTripFromAKeeperCarriedPageKeepsThePage() {
        let r = single(.board)
        r.go(.keeper)
        r.push(.history)
        r.setArrangement(.dual)
        r.setArrangement(.single)
        #expect(r.channel == .keeper)
        #expect(r.path == [.history])
    }

    @Test func roundTripWithAnOpenSheetKeepsTheSheet() {
        let r = single(.ledger)
        r.present(.amount(receiptID: idA))
        r.setArrangement(.dual)
        #expect(r.sheet == .amount(receiptID: idA))
        r.setArrangement(.single)
        #expect(r.sheet == .amount(receiptID: idA))
        #expect(r.channel == .ledger)
    }

    // 17. 没付的草稿卡

    @Test func hasUnpaidDraftSeesOnlyPendingDraftCards() {
        let chat = KeeperChat()
        #expect(!AppRouterEffects.hasUnpaidDraft(in: chat))                  // 空
        let turn = chat.begin(said: "咖啡 32", at: MockupFixture.now)
        #expect(!AppRouterEffects.hasUnpaidDraft(in: chat))                  // 有一轮、没卡
        let card = KeeperDraftCardModel(previewID: "p_1",
                                        draft: ReceiptDraft(merchant: "咖啡", amount: 32, currencyCode: "GBP", date: MockupFixture.now))
        turn.add(.draft(card))
        #expect(AppRouterEffects.hasUnpaidDraft(in: chat))                   // 有待付草稿卡
        card.state = .applied
        #expect(!AppRouterEffects.hasUnpaidDraft(in: chat))                  // 已付
        card.state = .declined
        #expect(!AppRouterEffects.hasUnpaidDraft(in: chat))
        let later = chat.begin(said: "再来一杯", at: MockupFixture.now)
        let second = KeeperDraftCardModel(previewID: "p_2",
                                          draft: ReceiptDraft(merchant: "午饭", amount: 4, currencyCode: "GBP", date: MockupFixture.now))
        later.add(.draft(second))
        #expect(AppRouterEffects.hasUnpaidDraft(in: chat))                   // 后一轮的草稿卡还没付
        second.state = .expired
        #expect(!AppRouterEffects.hasUnpaidDraft(in: chat))
    }

    @Test func theDefaultEffectsNeverReportAnUnpaidDraft() {
        #expect(AppRouterEffects.none.keeperHasUnpaidDraft() == false)
        let old = AppRouterEffects(closeToday: { nil }, runMockScreen: { _, _ in false })   // 现有的两格写法照样编得过
        #expect(old.keeperHasUnpaidDraft() == false)
    }

    // closeTodayFromWidget 两格走「别的」那一支

    @Test func closeTodayFromTheWidgetInDualGoesToTheStreetAndClosesTheLayer() {
        let r = dual(.ledger)
        r.pushCarried(.bills)
        r.effects = AppRouterEffects(closeToday: { "2026-11-24" }, runMockScreen: { _, _ in false })
        r.closeTodayFromWidget()
        #expect(r.channel == .street)
        #expect(r.mainChannel == .street)
        #expect(r.path(for: .keeper).isEmpty)
        #expect(r.overlay == .dayClosed(dayKey: "2026-11-24"))
    }

    // 两格 go(别的) 之后 mainChannel 的栈切回来还在

    @Test func dualChannelSwitchKeepsEachMainStackInPlace() {
        let r = dual(.street)
        r.push(.receipt(idA))
        r.go(.ledger)
        r.push(.trend)
        r.go(.street)
        #expect(r.path == [.receipt(idA)])
        r.go(.ledger)
        #expect(r.path == [.trend])
        #expect(r.keeperStackReservation == nil)
    }

    // 18. 引导里请掌柜到左格（所有者 2026-11-24 选择题 124 = A；摆法在 `DuoShell3Tests`）

    /// 两格 + 引导开在 `step`（`startOnboarding` 之后：街区栈空、掌柜层收起）。
    private func onboardingDual(_ step: OnboardingStep = .say) -> AppRouter {
        let r = dual(.street)
        r.startOnboarding(at: step)
        return r
    }

    /// 已经请来的：两格 + 引导第 `step` 步 + `showKeeperChat()`。
    private func peeking(_ step: OnboardingStep = .say) -> AppRouter {
        let r = onboardingDual(step)
        r.showKeeperChat()
        return r
    }

    @Test func peekStartsOffAndOnlyTalkOrAKeeperPaneSheetTurnsItOn() {
        #expect(!dual().onboardingKeeperPeek)
        let r = onboardingDual()
        #expect(!r.onboardingKeeperPeek)
        // 碰了掌柜格、条拿焦点、条里打了字、深链往条里填字：都不算「掌柜说了话」
        r.noteTouched(.keeper)
        r.requestKeeperFocus()
        r.keeperText = "咖啡 32"
        #expect(r.open(.keeper(say: "咖啡 32", mic: false)))
        #expect(!r.onboardingKeeperPeek)
        // 往 App 格开弹层也不算
        let power = onboardingDual(.power)
        power.present(.power)
        #expect(power.sheetPane == .main)
        #expect(!power.onboardingKeeperPeek)
    }

    @Test func showKeeperChatDuringOnboardingPeeksTheKeeperAndMovesNothingElse() {
        let r = onboardingDual(.say)
        r.push(.shopPay(shopID: nil, draft: nil))                     // 右格压着一页（引导里点了招牌）
        r.noteTouched(.main)
        let before = snap(r)
        r.showKeeperChat()
        #expect(r.onboardingKeeperPeek)
        #expect(r.lastTouched == .keeper)
        #expect(snap(r) == before)                                    // 右格的频道和栈、引导步、弹层、条里的字都不动
        #expect(r.onboarding == .say)
        #expect(r.mainChannel == .street)
        #expect(r.keeperStackReservation == nil)
        r.showKeeperChat()                                            // 再说一句：仍是真
        #expect(r.onboardingKeeperPeek)
    }

    @Test func aKeeperPaneSheetDuringOnboardingPeeksTheKeeper() {
        // 掌柜的确认小票（`.proposal` → `present(.keeperConfirm)`）
        let r = onboardingDual(.say)
        r.present(.keeperConfirm(FuzzOp.proposal))
        #expect(r.sheetPane == .keeper)
        #expect(r.onboardingKeeperPeek)
        // 明说开在掌柜格的别的弹层也算
        let q = onboardingDual(.say)
        q.present(.power, in: .keeper)
        #expect(q.onboardingKeeperPeek)
        // 先关再开：排队那一刻就请来（不等 0.22 秒）
        let w = onboardingDual(.say)
        w.present(.power)
        #expect(!w.onboardingKeeperPeek)
        w.present(.keeperConfirm(FuzzOp.proposal))                    // 旧的先关、这一张排队
        #expect(w.sheet == nil)
        #expect(w.pendingSheet == .keeperConfirm(FuzzOp.proposal))
        #expect(w.onboardingKeeperPeek)
    }

    @Test func peekAlsoWorksWhenThePersonWentToAnotherChannelDuringOnboarding() {
        // 引导开着时先点去账本（清掉的是当时已有的请来；引导本身不关），再在掌柜条说话：照样请来；点回「街区」（`go(.street)`）才清
        let r = onboardingDual(.say)
        r.go(.ledger)
        #expect(r.onboarding == .say)
        r.showKeeperChat()
        #expect(r.onboardingKeeperPeek)
        #expect(r.mainChannel == .ledger)
        r.go(.street)
        #expect(!r.onboardingKeeperPeek)
    }

    /// 换频道时掌柜格要是开着（或排着）确认小票：左格留着对话和小票、右格照常换频道；小票关了之后再换才清。
    @Test func switchingChannelKeepsThePeekWhileAKeeperPaneSheetIsOpenOrQueued() {
        // 小票开着：go(.ledger) ⇒ 右格换了，请来看答案仍真
        let r = onboardingDual(.say)
        r.present(.keeperConfirm(FuzzOp.proposal))
        #expect(r.sheetPane == .keeper)
        r.go(.ledger)
        #expect(r.mainChannel == .ledger)
        #expect(r.sheet == .keeperConfirm(FuzzOp.proposal))           // 小票还开着
        #expect(r.onboardingKeeperPeek)
        // 小票关掉后再换到街区：清
        r.dismissSheet()
        #expect(r.onboardingKeeperPeek)                               // 关小票本身不清
        r.go(.street)
        #expect(r.mainChannel == .street)
        #expect(!r.onboardingKeeperPeek)

        // 小票排着队（旧的还没滑完）：排队那张开在掌柜格，同样不清
        let q = onboardingDual(.say)
        q.present(.power)                                             // 开在 App 格（`sheetPane == .main`）
        q.present(.keeperConfirm(FuzzOp.proposal))                    // 旧的先关，小票排队；此刻 `sheetPane` 还是旧的 `.main`
        #expect(q.sheet == nil)
        #expect(q.sheetPane == .main)
        #expect(q.onboardingKeeperPeek)
        q.go(.board)
        #expect(q.mainChannel == .board)
        #expect(q.onboardingKeeperPeek)
        q.commitPendingSheet()                                        // 小票开出来：开在掌柜格
        #expect(q.sheetPane == .keeper)
        #expect(q.onboardingKeeperPeek)

        // 开在 App 格的弹层不留：请来（先说一句话）之后再开一张 App 格弹层，换频道照清
        let m = onboardingDual(.say)
        m.showKeeperChat()
        m.present(.power)
        #expect(m.sheetPane == .main)
        m.go(.ledger)
        #expect(!m.onboardingKeeperPeek)

        // 深链 / 小组件换频道先收掉弹层再 reset，所以小票开着也清（那张小票已经被收掉了）
        let link = onboardingDual(.say)
        link.present(.keeperConfirm(FuzzOp.proposal))
        #expect(link.open(.channel(.board)))
        #expect(link.sheet == nil)
        #expect(!link.onboardingKeeperPeek)
    }

    @Test func peekNeedsBothAnOnboardingAndTwoPanes() {
        // 两格、引导没开：说话 / 开掌柜格的弹层都不请（平时两格里掌柜对话本来就常驻左格）
        let r = dual(.street)
        r.showKeeperChat()
        r.present(.keeperConfirm(FuzzOp.proposal))
        #expect(!r.onboardingKeeperPeek)
        // 一格、引导开着：恒为假（手机逐字不变），`endOnboardingKeeperPeek` 也什么都不做
        let s = single(.street)
        s.startOnboarding(at: .say)
        s.showKeeperChat()
        #expect(s.channel == .keeper)                                 // 一格照旧是 `go(.keeper); popToRoot()`
        s.present(.keeperConfirm(FuzzOp.proposal))
        s.present(.power, in: .keeper)
        s.endOnboardingKeeperPeek()
        #expect(!s.onboardingKeeperPeek)
        #expect(s.arrangement == .single)
    }

    @Test func peekClearsOnLeavingForANonKeeperChannelStepChangeFinishRestartAndFolding() {
        let saved = StreetSettings.onboardingCompletedAt
        defer { StreetSettings.onboardingCompletedAt = saved }
        let stamp = Date(timeIntervalSince1970: 1_790_000_000)

        // go(任何非掌柜频道)，含 go(.street)（路由分不出是谁切的）
        let toStreet = peeking()
        #expect(toStreet.onboardingKeeperPeek)
        toStreet.go(.street)
        #expect(!toStreet.onboardingKeeperPeek)
        let toLedger = peeking()
        toLedger.go(.ledger)
        #expect(!toLedger.onboardingKeeperPeek)
        #expect(toLedger.mainChannel == .ledger)
        // go(.keeper) 不清
        let toKeeper = peeking()
        toKeeper.go(.keeper)
        #expect(toKeeper.onboardingKeeperPeek)
        // 深链 / 小组件换到非掌柜频道也一样（同样走「别的频道」那一支）
        let link = peeking()
        #expect(link.open(.channel(.board)))
        #expect(!link.onboardingKeeperPeek)
        let widget = peeking()
        widget.closeTodayFromWidget()
        #expect(!widget.onboardingKeeperPeek)
        // 换步
        let next = peeking(.say)
        next.advanceOnboarding()
        #expect(next.onboarding == .close)
        #expect(!next.onboardingKeeperPeek)
        // 最后一步之后 = 走完；跳过 = `finishOnboarding`
        let last = peeking(.power)
        last.advanceOnboarding()
        #expect(last.onboarding == nil)
        #expect(!last.onboardingKeeperPeek)
        let skipped = peeking()
        skipped.finishOnboarding(now: stamp)
        #expect(skipped.onboarding == nil)
        #expect(!skipped.onboardingKeeperPeek)
        // 重新开始
        let again = peeking(.close)
        again.startOnboarding(at: .start)
        #expect(again.onboarding == .start)
        #expect(!again.onboardingKeeperPeek)
        // 两格 → 一格：清掉；再回两格不会自己冒出来
        let folded = peeking()
        folded.setArrangement(.single)
        #expect(!folded.onboardingKeeperPeek)
        #expect(folded.arrangement == .single)
        folded.setArrangement(.dual)
        #expect(!folded.onboardingKeeperPeek)
    }

    @Test func peekSurvivesTheSheetClosingTouchesAndTypingAndIsClearedByEnd() {
        let r = onboardingDual(.say)
        r.present(.keeperConfirm(FuzzOp.proposal))
        #expect(r.onboardingKeeperPeek)
        r.dismissSheet()                                              // 按了「好」/「算了」：小票收了，左格仍露着对话，等人点「街区」
        #expect(r.onboardingKeeperPeek)
        r.noteTouched(.main)
        r.keeperText = "再来一句"
        r.requestKeeperFocus()
        r.pushCarried(.shopPay(shopID: nil, draft: nil))              // 引导里 pushCarried = push
        r.popToRoot()
        #expect(r.onboardingKeeperPeek)
        // 壳里点亮着的「街区」：清掉（回到引导的左右两半）；再清一次什么都不发生
        r.endOnboardingKeeperPeek()
        #expect(!r.onboardingKeeperPeek)
        r.endOnboardingKeeperPeek()
        #expect(!r.onboardingKeeperPeek)
        #expect(r.onboarding == .say)                                 // 引导步不动
    }

    /// 两格里随机操作 + 随机开合：不变量 —— 请来看答案为真 ⇒ 两格、引导开着（它只在两格的引导里被请；换步 / 走完 / 跳过 / 重新开始 / 换一格都清）。
    /// （不要求 App 格在街区：引导开着时人可以先点去告示 / 账本、再在掌柜条说话，这时照样要把答案露在左格。）
    @Test func peekInvariantHoldsOnSeededRandomSequencesAcrossFoldingAndUnfolding() {
        let savedCompletion = StreetSettings.onboardingCompletedAt
        defer { StreetSettings.onboardingCompletedAt = savedCompletion }
        var peeked = 0
        for seed in [UInt64(101), 202, 303, 0xBEEF, 20_261_124, 5_150_515] {
            var rng = SeededGenerator(seed: seed)
            let closeDay = FuzzBox<String?>(nil)
            let r = AppRouter(channel: .street)
            r.sheetSwapDelay = .seconds(3600)
            r.effects = AppRouterEffects(closeToday: { closeDay.value }, runMockScreen: { _, _ in false })
            r.setArrangement(.dual)
            for step in 0..<2000 {
                if Int.random(in: 0..<40, using: &rng) == 0 {
                    r.setArrangement(r.arrangement == .dual ? .single : .dual)
                } else {
                    FuzzOp.random(using: &rng).apply(to: r, closeDay: closeDay)
                }
                guard r.onboardingKeeperPeek else { continue }
                peeked += 1
                var broken: [String] = []
                if r.arrangement != .dual { broken.append("不是两格") }
                if r.onboarding == nil { broken.append("引导没开") }
                if !broken.isEmpty {
                    Issue.record("seed \(seed) · 第 \(step) 步：请来看答案为真，但 \(broken)")
                    break
                }
            }
        }
        #expect(peeked > 0, "随机序列一次都没走到「请来看答案」")
    }
}
