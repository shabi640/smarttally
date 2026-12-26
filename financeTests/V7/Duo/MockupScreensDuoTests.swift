//
//  MockupScreensDuoTests.swift
//  financeTests · v7 iPhone Duo 适配 · 单元 D7a：41 屏夹具（`MockupScreensDuo`）
//
//  钉四样（对照表见 `docs/v7/duo/D7a-NOTES.md` ①）：
//  ① 41 个屏号一个不多一个不少、顺序照稿图 `screens.html`，注册表里每个恰好一次，引用的手机屏都在注册表里；
//  ② 每屏拍的时候摆哪种姿态 / 壳给路由什么排法（`docs/v7/duo/D7a-NOTES.md` ② 的规则）；
//  ③ 每屏 prepare 跑完之后路由是什么样（`docs/v7/duo/D7a-NOTES.md` ① 的对照表：`channel` / `mainChannel` / `keeperLayerShown` / 两个栈 / 弹层与它开在哪一格 / 覆盖层 /
//     引导 / 掌柜条里的字 / 「撑满」），两种时序都要对：(a) 壳先定了样子（先 `setArrangement(target)` 再跑 prepare），
//     (b) router 停在一格跑 prepare、跑完壳才定样子（再 `setArrangement(target)`）；
//  ④ 一条链：181 跑完（两格）→ 合上 ⇒ 与 182 相同；再按返回 ⇒ 与 183 相同；
//  ⑤ 226–236（1.1 折叠屏第 ③ 轮，12 屏）：231 / 232 的「掌柜对话请到左 / 下格」只在壳先定了两格时才请得来（时序 (a)），一格里 `showKeeperChat()` 会 `go(.keeper)`、所以夹具不在一格时调；
//     会话流里是「收摊提醒开着吗」+ 掌柜那句；226 的日结单只在夹具模式下才真收（单测里不收 ⇒ 覆盖层没有）。
//
//  期望值全是下面那张表（逐屏一行，屏号写在行首），**不从被测代码里读**。表里没写的项：弹层 nil、覆盖层 nil、撑满「否」、引导 nil、掌柜条里的字 ""。
//  数据：单测里不在夹具模式（`-v7Fixture mockup` 是启动参数），74 的 `World.story` 之类「夹具才写」的一进来就 return、什么都不切 ——
//  所以每屏的频道由夹具显式设；库里「夹具才写」的那些写不进去，「同一笔不写两次」靠读代码 + 这里的两条库计数保证（见 `paidScreensNeverSeedAnotherStarbucks`）。
//  ⚠️ 挂 `.v7Serial`：这些 prepare 会改全局状态 ——
//     `StreetClock.now`（07 拨到 14:03）与 `StreetSettings` 几项（`StreetWorld` 存取）、`KeeperChat.shared`（73 / 74 / 86 / 90 / 15-ask 往里放轮次，进出各 `reset()`）、
//     `KeeperHomeChrome.hidesSubtitle`、订阅的假实现那一档（53 / 56 / 99 的 `show(.never)`，存快照、出去 `set` 回去）、`ReceiptWriter.lastPayment`。
//     ⚠️ 159 的 15-ask 会起一个异步任务让规则层答第一句，这一条等它落定才收场，免得它在下一条里改 `KeeperChat.shared`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 世界

/// 一条用例的世界：内存库 + 夹具数据（`StreetWorld`：钟、结账日、主币种这几项存取）+ 一个新路由 + 这些 prepare 还会改的几份全局状态（存、复原）。
@MainActor
final class MSDWorld {
    let street: StreetWorld
    let router = AppRouter()
    var ctx: ModelContext { street.ctx }

    private let savedHidesSubtitle: Bool
    private let savedSubscription: SubscriptionSnapshot
    private let savedPayment = ReceiptWriter.lastPayment

    init() throws {
        street = try StreetWorld(fixture: true, lang: MockupFixture.defaultLang)
        savedHidesSubtitle = KeeperHomeChrome.hidesSubtitle
        savedSubscription = SubscriptionCenter.shared.snapshot
        KeeperChat.shared.reset()
    }

    func tearDown() {
        KeeperChat.shared.reset()
        KeeperHomeChrome.hidesSubtitle = savedHidesSubtitle
        SubscriptionCenter.shared.scripted?.set(savedSubscription)
        ReceiptWriter.lastPayment = savedPayment
        street.tearDown()
    }

    /// 库里有几张 `afterStarbucks`（08 / 15-ask / 52-log 的 `seedAfterKeeperEntry` 写的那一张；固定 id，写过就不再写）。
    var afterStarbucksCount: Int {
        let all = (try? ctx.fetch(FetchDescriptor<Transaction>())) ?? []
        return all.filter { $0.id == MockupFixture.IDs.afterStarbucks }.count
    }

    var transactionCount: Int { (try? ctx.fetchCount(FetchDescriptor<Transaction>())) ?? 0 }
}

// MARK: - 时序

enum MSDTiming: String, CaseIterable, Sendable, CustomTestStringConvertible {
    /// (a) 壳先定了样子：先 `setArrangement(target)`，再跑 prepare。
    case shellFirst
    /// (b) 壳后定样子：router 停在一格跑 prepare，跑完再 `setArrangement(target)`。
    case shellAfter

    var testDescription: String { rawValue }
}

/// 掌柜条里打的字有哪几种（语言跟 `MockupFixture.defaultLang`；引导示例跟 `AppLanguage.current`，和 `OnboardingCopy.sayExample` 同源）。
enum MSDText: Sendable {
    case empty
    case onboardingExample      // 176：54 设的那句
    case note                   // 179：「把备注写成：下午和同事」
    case electricity            // 181–183：「把电费那条也」（稿图写 Spotify，夹具用品类名）
}

// MARK: - 期望表（`docs/v7/duo/D7a-NOTES.md` ① 的对照表，逐屏一行；稿图屏号在行首）

struct MSDCase: Sendable, CustomTestStringConvertible {
    let id: String
    /// 拍的时候摆的姿态（= `duo-shot.sh` 的姿态参数）。
    let pose: String
    /// 那一屏在 Duo 上拍的时候壳给路由的排法（= 单测里给 router 设的 target）。
    let arrangement: STArrangement
    /// 期望 `router.channel`。
    let channel: STChannel
    /// 期望 `router.mainChannel`（nil = 表里没写）。
    let main: STChannel?
    /// 期望 `router.keeperLayerShown`（nil = 表里没写）。
    let layer: Bool?
    /// 期望掌柜栈的路由种类，整条（nil = 不比整条）。
    let keeperStack: [String]?
    /// 期望掌柜栈顶的种类（nil = 不比）。
    let keeperTop: String?
    /// 期望街区栈整条（nil = 不比）/ 栈顶（nil = 不比）。
    let streetStack: [String]?
    let streetTop: String?
    /// 期望弹层的种类与它开在哪一格（nil = 没有弹层）。
    let sheet: String?
    let sheetPane: STPaneRole?
    /// 期望覆盖层的种类（nil = 没有）。
    let overlay: String?
    /// 期望引导走到哪一步（nil = 不在引导里）。
    let onboarding: OnboardingStep?
    /// 期望「App 格要不要撑满」（契约 §4 / §6.5，见 `MockupScreensDuoTests.fillsAppPane`）。
    let spread: Bool
    let text: MSDText
    /// 179：时序 (a)（壳先定了样子、target 是两格）时掌柜条该已被要求拿焦点（`keeperFocusRequest != nil`）。
    let focusWhenShellFirst: Bool
    /// 231 / 232：引导里掌柜对话被请到左 / 下格看答案（`onboardingKeeperPeek`）。只有时序 (a) 且两格时请得来；这样的屏在时序 (b)（router 停在一格跑 prepare）里请不来，
    /// 那时引导页还是撑满的样子，所以「撑满」这一项在 (b) 里不比。
    let peek: Bool

    init(_ id: String, _ pose: String, _ arrangement: STArrangement, ch channel: STChannel, main: STChannel? = nil, layer: Bool? = nil,
         keeperStack: [String]? = nil, keeperTop: String? = nil, streetStack: [String]? = nil, streetTop: String? = nil,
         sheet: String? = nil, pane: STPaneRole? = nil, overlay: String? = nil, onboarding: OnboardingStep? = nil,
         spread: Bool = false, text: MSDText = .empty, focus: Bool = false, peek: Bool = false) {
        self.id = id; self.pose = pose; self.arrangement = arrangement; self.channel = channel; self.main = main; self.layer = layer
        self.keeperStack = keeperStack; self.keeperTop = keeperTop; self.streetStack = streetStack; self.streetTop = streetTop
        self.sheet = sheet; self.sheetPane = pane; self.overlay = overlay; self.onboarding = onboarding
        self.spread = spread; self.text = text; self.focusWhenShellFirst = focus; self.peek = peek
    }

    var testDescription: String { id }

    /// 顺序 = 稿图 `design/v7-street/mockups/screens.html` 里出现的顺序（147 148 154 149 …）。
    static let table: [MSDCase] = [
        .init("147-duo-out-street", "out", .single, ch: .street, main: .street, layer: false, streetStack: []),
        .init("148-duo-out-keeper", "out", .single, ch: .keeper, main: .street, keeperStack: []),
        .init("154-duo-in-street", "in-land", .dual, ch: .street, main: .street, layer: false),
        .init("149-duo-out-shop-in", "out", .single, ch: .keeper, main: .street, keeperTop: "shopPay"),
        .init("150-duo-out-receipt", "out", .single, ch: .street, main: .street, overlay: "printed"),
        .init("151-duo-out-sheet", "out", .single, ch: .street, streetTop: "receipt", sheet: "amount", pane: .main),
        .init("152-duo-out-entry", "out", .single, ch: .street, streetTop: "receipt"),
        .init("155-duo-in-draft", "in-land", .dual, ch: .street, main: .street, layer: false),
        .init("156-duo-in-paid", "in-land", .dual, ch: .street, main: .street, layer: false),
        .init("157-duo-in-shop-in", "in-land", .dual, ch: .keeper, main: .street, layer: true, keeperTop: "shopPay"),
        .init("158-duo-in-receipt", "in-land", .dual, ch: .street, main: .street, layer: false, overlay: "printed"),
        .init("159-duo-in-ledger", "in-land", .dual, ch: .ledger, main: .ledger, layer: false),
        .init("160-duo-in-go", "in-land", .dual, ch: .keeper, main: .street, layer: true, keeperStack: ["bills"]),
        .init("161-duo-in-sheet", "in-land", .dual, ch: .street, main: .street, layer: false, streetTop: "receipt", sheet: "amount", pane: .main),
        .init("162-duo-in-fold", "half", .dual, ch: .street, main: .street, layer: false),
        .init("165-duo-inp-street", "in-port", .dual, ch: .street, main: .street, layer: false),
        .init("153-duo-out-paywall", "out", .single, ch: .street, streetTop: "paywall", spread: false),
        .init("164-duo-in-paywall", "in-land", .dual, ch: .street, main: .street, layer: false, streetTop: "paywall", spread: true),
        .init("163-duo-in-split", "split-left", .single, ch: .street, main: .street, layer: false, streetStack: []),
        .init("175-duo-in-ob-1", "in-land", .dual, ch: .street, main: .street, onboarding: .start, spread: true),
        // 176–178 表里没写 ch / main：引导起头把频道定成街区（`startOnboarding`），照 175 补上 street / street。
        .init("176-duo-in-ob-2", "in-land", .dual, ch: .street, main: .street, onboarding: .say, spread: true, text: .onboardingExample),
        .init("177-duo-in-ob-3", "in-land", .dual, ch: .street, main: .street, onboarding: .close, spread: true),
        .init("178-duo-in-ob-4", "in-land", .dual, ch: .street, main: .street, onboarding: .power, spread: true),
        .init("179-duo-in-keyboard", "in-land", .dual, ch: .street, main: .street, text: .note, focus: true),
        .init("180-duo-in-log", "in-land", .dual, ch: .keeper, main: .street, layer: true, keeperStack: ["history"]),
        .init("181-duo-in-typing", "in-land", .dual, ch: .keeper, main: .street, layer: true, keeperStack: ["bills"], text: .electricity),
        .init("182-duo-out-after-close", "out", .single, ch: .keeper, main: .street, keeperStack: ["bills"], text: .electricity),
        .init("183-duo-out-back", "out", .single, ch: .keeper, keeperStack: [], text: .electricity),
        .init("184-duo-inp-sheet", "in-port", .dual, ch: .street, main: .street, layer: false, streetTop: "receipt", sheet: "amount", pane: .main, spread: true),
        // 226–236（第 24–29 件）。226 的日结单覆盖层（`dayClosed`）只在夹具模式下才有（`closeDay` 被 `fixtureMode` 挡住），单测里不在夹具模式 ⇒ 表里 overlay 不写（= 没有）。
        .init("226-duo-in-ob-3-slip", "in-land", .dual, ch: .street, main: .street, onboarding: .close, spread: true),
        .init("227-duo-in-ob-4-power", "in-land", .dual, ch: .street, main: .street, sheet: "power", pane: .main, onboarding: .power, spread: true),
        .init("228-duo-in-ob-1-currency", "in-land", .dual, ch: .street, main: .street, onboarding: .start, spread: true),
        .init("229-duo-in-ob-1-replace", "in-land", .dual, ch: .street, main: .street, onboarding: .start, spread: true),
        .init("230-duo-out-ob-2", "out", .single, ch: .street, main: .street, onboarding: .say, text: .onboardingExample),
        .init("230b-duo-out-ob-2-end", "out", .single, ch: .street, main: .street, onboarding: .say, text: .onboardingExample),
        .init("231-duo-in-ob-2-ask", "in-land", .dual, ch: .street, main: .street, layer: false, onboarding: .say, spread: false, peek: true),
        .init("232-duo-inp-ob-2-ask", "in-port", .dual, ch: .street, main: .street, layer: false, onboarding: .say, spread: false, peek: true),
        .init("233-duo-out-ledger-down", "out", .single, ch: .keeper, keeperStack: []),
        .init("234-duo-in-ledger-down", "in-land", .dual, ch: .street, main: .street, layer: false),
        .init("235-duo-in-ob-1-failed", "in-land", .dual, ch: .street, main: .street, onboarding: .start, spread: true),
        .init("236-duo-split-ob-2", "split-left", .single, ch: .street, main: .street, onboarding: .say, text: .onboardingExample),
    ]
}

// MARK: - 测试

@Suite(.v7Serial) @MainActor
struct MockupScreensDuoTests {

    /// 41 个屏号，顺序照稿图 `screens.html`（写死；`166-duo-ia` 是宽板、不算）。
    static let expectedIDs: [String] = [
        "147-duo-out-street", "148-duo-out-keeper", "154-duo-in-street", "149-duo-out-shop-in", "150-duo-out-receipt",
        "151-duo-out-sheet", "152-duo-out-entry", "155-duo-in-draft", "156-duo-in-paid", "157-duo-in-shop-in",
        "158-duo-in-receipt", "159-duo-in-ledger", "160-duo-in-go", "161-duo-in-sheet", "162-duo-in-fold",
        "165-duo-inp-street", "153-duo-out-paywall", "164-duo-in-paywall", "163-duo-in-split",
        "175-duo-in-ob-1", "176-duo-in-ob-2", "177-duo-in-ob-3", "178-duo-in-ob-4",
        "179-duo-in-keyboard", "180-duo-in-log", "181-duo-in-typing", "182-duo-out-after-close", "183-duo-out-back", "184-duo-inp-sheet",
        "226-duo-in-ob-3-slip", "227-duo-in-ob-4-power", "228-duo-in-ob-1-currency", "229-duo-in-ob-1-replace", "230-duo-out-ob-2", "230b-duo-out-ob-2-end",
        "231-duo-in-ob-2-ask", "232-duo-inp-ob-2-ask", "233-duo-out-ledger-down", "234-duo-in-ledger-down", "235-duo-in-ob-1-failed", "236-duo-split-ob-2",
    ]

    /// 这 41 屏各自去调的现有手机屏（158 / 160 / 180 / 181–183 的 App 那半直接压路由，不在这里）。
    static let phoneScreensUsed: [String] = [
        "02-plan", "73-chat-draft", "07-shop-ai", "08-receipt", "60-amount", "14-entry", "99-paywall", "90-chat-empty",
        "74-chat-paid", "15-ask", "10-ledger", "86-chat-help", "53-ob-start", "54-ob-say", "55-ob-close", "56-ob-power",
        "222-ledger-down-keeper",
    ]

    // MARK: ① 屏号

    @Test func fortyOneScreensInTheMockupOrder() {
        let ids = MockupScreensDuo.screens.map(\.id)
        #expect(Self.expectedIDs.count == 41)
        #expect(Set(Self.expectedIDs).count == 41)
        #expect(ids == Self.expectedIDs)
        #expect(ids.allSatisfy { $0.contains("-duo-") })
        #expect(MSDCase.table.map(\.id) == Self.expectedIDs)
        #expect(!ids.contains("166-duo-ia"))                       // 宽板、不是屏，不注册
    }

    @Test func everyDuoIDIsInTheRegistryExactlyOnce() {
        let all = MockupScreenRegistry.all().map(\.id)
        for id in Self.expectedIDs { #expect(all.filter { $0 == id }.count == 1) }
        #expect(all.filter { $0.contains("-duo-") }.count == 41)
    }

    @Test func thePhoneScreensTheyCallAreRegisteredExactlyOnce() {
        let all = MockupScreenRegistry.all().map(\.id)
        for id in Self.phoneScreensUsed { #expect(all.filter { $0 == id }.count == 1) }
    }

    // MARK: ② 姿态与排法

    @Test(arguments: MSDCase.table)
    func poseAndArrangementFollowTheRule(_ e: MSDCase) {
        #expect(MockupScreensDuo.pose(of: e.id)?.rawValue == e.pose)
        #expect(MockupScreensDuo.arrangement(of: e.id) == e.arrangement)
        #expect(MockupScreensDuo.poses[e.id]?.rawValue == e.pose)
    }

    @Test func phoneScreensHaveNoPose() {
        #expect(MockupScreensDuo.pose(of: "01-street") == nil)
        #expect(MockupScreensDuo.pose(of: "166-duo-ia") == nil)     // 宽板：带 -duo- 但不是 out / inp / in- 开头的屏
        #expect(MockupScreensDuo.poses.count == 41)
        #expect(Set(MockupScreensDuo.poses.values.map(\.rawValue)) == ["out", "in-land", "in-port", "half", "split-left"])
    }

    // MARK: ③ 每屏跑完之后

    @Test(arguments: MSDTiming.allCases, MSDCase.table)
    func screenLandsWhereTheTableSays(_ timing: MSDTiming, _ e: MSDCase) async throws {
        let w = try MSDWorld()
        defer { w.tearDown() }
        try await prepare(e, timing, in: w)
        let router = w.router

        #expect(router.arrangement == e.arrangement)
        #expect(router.channel == e.channel)
        if let main = e.main { #expect(router.mainChannel == main) }
        if let layer = e.layer { #expect(router.keeperLayerShown == layer) }
        let keeper = router.path(for: .keeper).map(routeKind)
        let street = router.path(for: .street).map(routeKind)
        if let stack = e.keeperStack { #expect(keeper == stack) }
        if let top = e.keeperTop { #expect(keeper.last == top) }
        if let stack = e.streetStack { #expect(street == stack) }
        if let top = e.streetTop { #expect(street.last == top) }
        // 弹层、覆盖层、引导：表里没写 = 没有
        #expect(router.sheet.map(sheetKind) == e.sheet)
        if e.sheet != nil { #expect(router.sheetPane == e.sheetPane) }
        #expect(router.pendingSheet == nil)
        #expect(router.overlay.map(overlayKind) == e.overlay)
        #expect(router.onboarding == e.onboarding)
        // 231 / 232 在时序 (b) 里请不来掌柜（见 `MSDCase.peek`），引导页照旧撑满 ⇒ 那一格不比「撑满」
        if !(e.peek && timing == .shellAfter) { #expect(fillsAppPane(router, pose: e.pose) == e.spread) }
        let peeking = e.peek && timing == .shellFirst && e.arrangement == .dual
        #expect(router.onboardingKeeperPeek == peeking)
        #expect(router.keeperText == expectedText(e.text))
        #expect(!router.keeperText.contains("Spotify"))            // 夹具不用真公司名（G3-5）
        #expect(router.keeperStackReservation == nil)              // 没留下「这一拍的掌柜栈预约」
        if timing == .shellFirst && e.focusWhenShellFirst { #expect(router.keeperFocusRequest != nil) }
    }

    // MARK: ④ 一条链：181（两格）→ 合上 ⇒ 182；按返回 ⇒ 183

    @Test func typingThenClosingThenGoingBackFollowsTheStory() async throws {
        let w = try MSDWorld()
        defer { w.tearDown() }
        let typing = try #require(MSDCase.table.first { $0.id == "181-duo-in-typing" })
        let afterClose = try #require(MSDCase.table.first { $0.id == "182-duo-out-after-close" })
        let back = try #require(MSDCase.table.first { $0.id == "183-duo-out-back" })

        try await prepare(typing, .shellFirst, in: w)              // 181：两格、右格是掌柜带去的固定账单、人在左格打字
        let text = w.router.keeperText
        #expect(!text.isEmpty)
        #expect(w.router.keeperLayerShown)
        w.router.setArrangement(.single)                           // 合上
        #expect(w.router.channel == .keeper)                       // 露的是那一页，不是掌柜
        #expect(w.router.path(for: .keeper).map(routeKind) == ["bills"])
        #expect(w.router.keeperText == text)                       // 打到一半的字还在
        let closed = snapshot(w.router)

        let w182 = try MSDWorld()
        defer { w182.tearDown() }
        try await prepare(afterClose, .shellFirst, in: w182)       // 182 自己跑出来的样子
        #expect(closed == snapshot(w182.router))

        w.router.pop()                                             // 按返回
        #expect(w.router.channel == .keeper)
        #expect(w.router.path(for: .keeper).isEmpty)               // 回到对话
        #expect(w.router.keeperText == text)                       // 字还在
        let returned = snapshot(w.router)

        let w183 = try MSDWorld()
        defer { w183.tearDown() }
        try await prepare(back, .shellFirst, in: w183)
        #expect(returned == snapshot(w183.router))
    }

    // MARK: ⑤ 226–236

    /// 231 / 232：会话流里就是「收摊提醒开着吗」+ 掌柜那句（U6 15-ask 现成的两句，照设置现读），掌柜条是空的；别的新屏的会话流里没有这两句。
    @Test(arguments: ["231-duo-in-ob-2-ask", "232-duo-inp-ob-2-ask"])
    func askScreensPutTheReminderQuestionInTheChat(_ id: String) async throws {
        let w = try MSDWorld()
        defer { w.tearDown() }
        let e = try #require(MSDCase.table.first { $0.id == id })
        try await prepare(e, .shellFirst, in: w)
        let turns = KeeperChat.shared.turns
        #expect(turns.count == 1)
        let lang = MockupFixture.defaultLang
        #expect(turns.first?.said == L("收摊提醒开着吗", "Is the closing reminder on", lang))
        let answer = turns.first?.say
        #expect(answer != nil)
        #expect(w.router.keeperText.isEmpty)
        #expect(w.router.overlay == nil)                           // 54 的浮动气泡已收
        #expect(w.router.onboardingKeeperPeek)                     // 两格 + 引导开着：掌柜对话请到左 / 下格
    }

    /// 233 / 234：掌柜那半是 222（「星巴克 32」→ 账本打不开那句），会话流里一轮；去处条本身靠 `-v7ForceDegraded 1`（单测里不带，不比）。
    @Test(arguments: ["233-duo-out-ledger-down", "234-duo-in-ledger-down"])
    func ledgerDownScreensHaveTheUnavailableAnswerInTheChat(_ id: String) async throws {
        let w = try MSDWorld()
        defer { w.tearDown() }
        let e = try #require(MSDCase.table.first { $0.id == id })
        try await prepare(e, .shellFirst, in: w)
        let turns = KeeperChat.shared.turns
        #expect(turns.count == 1)
        let lang = MockupFixture.defaultLang
        #expect(turns.first?.said == L("星巴克 32", "Starbucks 32", lang))
        #expect(turns.first?.say?.text == AssistantPreviewCopy.databaseUnavailable(lang))
    }

    // MARK: 数据：同一笔不写两次

    /// 掌柜那半是 74（夹具下它自己写一张 14:03 的星巴克 32）的五屏，App 那半一律不能再调 08 / 15-ask / 52-log（它们的 `seedAfterKeeperEntry` 不看夹具模式、
    /// 在单测里也真写）：这五屏跑完，库里一张交易都没多、也没有那张固定 id 的 `afterStarbucks`。对照：150（08）、159（15-ask）各恰好写出一张。
    @Test func paidScreensNeverSeedAnotherStarbucks() async throws {
        for id in ["156-duo-in-paid", "158-duo-in-receipt", "161-duo-in-sheet", "180-duo-in-log", "184-duo-inp-sheet"] {
            let e = try #require(MSDCase.table.first { $0.id == id })
            let w = try MSDWorld()
            defer { w.tearDown() }
            let before = w.transactionCount
            try await prepare(e, .shellFirst, in: w)
            #expect(w.afterStarbucksCount == 0)
            #expect(w.transactionCount == before)
        }
        for id in ["150-duo-out-receipt", "159-duo-in-ledger"] {
            let e = try #require(MSDCase.table.first { $0.id == id })
            let w = try MSDWorld()
            defer { w.tearDown() }
            try await prepare(e, .shellFirst, in: w)
            #expect(w.afterStarbucksCount == 1)
        }
    }

    // MARK: 工具

    /// 照两种时序之一把一屏跑出来。159 的 15-ask 起了异步任务，等它落定再收场。
    private func prepare(_ e: MSDCase, _ timing: MSDTiming, in w: MSDWorld) async throws {
        let all = MockupScreenRegistry.all()
        let screen = try #require(MockupScreenRegistry.screen(id: e.id, in: all))
        switch timing {
        case .shellFirst:
            w.router.setArrangement(e.arrangement)
            screen.prepare(w.router, w.ctx)
        case .shellAfter:
            screen.prepare(w.router, w.ctx)
            w.router.setArrangement(e.arrangement)
        }
        if e.id == "159-duo-in-ledger" {
            for _ in 0..<60 {
                if let first = KeeperChat.shared.turns.first, first.say != nil || !first.blocks.isEmpty { break }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
        }
    }

    private func routeKind(_ r: STRoute) -> String {
        switch r {
        case .shopPay: return "shopPay"
        case .receipt: return "receipt"
        case .bills: return "bills"
        case .history: return "history"
        case .paywall: return "paywall"
        default: return "other"
        }
    }

    private func sheetKind(_ s: STSheet) -> String {
        switch s {
        case .amount: return "amount"
        case .power: return "power"
        default: return "other"
        }
    }

    private func overlayKind(_ o: STOverlay) -> String {
        switch o {
        case .printed: return "printed"
        case .coach: return "coach"
        case .dayClosed: return "dayClosed"
        case .subscribed: return "subscribed"
        }
    }

    private func expectedText(_ t: MSDText) -> String {
        let zh = MockupFixture.defaultLang.hasPrefix("zh")
        switch t {
        case .empty: return ""
        case .onboardingExample: return AppLanguage.current.hasPrefix("zh") ? "咖啡 4.6" : "Coffee 4.6"   // 主线 2026-12-16 换了例句（`OnboardingCopy`，RULINGS 第 225 条）
        case .note: return zh ? "把备注写成：下午和同事" : "Note: afternoon with coworkers"
        case .electricity: return zh ? "把电费那条也" : "Also the electricity one"
        }
    }

    /// 「撑满」的判据，照契约 §4、§6.5 写在这里（D4 的壳有了自己的判据之后，这里改成调它）：
    /// · 单格：一律否；
    /// · 两格横着（in-land / half）：引导开着，或 App 格顶上那一页是订阅页（不论掌柜栈还是街区栈）⇒ 撑满两格；
    /// · 两格竖着（in-port，上下两格）：App 格那一侧开着弹层（`sheetPane == .main`）、有覆盖层 ⇒ App 格撑满整块屏；订阅页、引导也是整块屏（§10 Q3 = A）。
    /// 摆版式读 `mainChannel` 与 `keeperLayerShown`、不读 `channel`（契约 §3.2）。
    private func fillsAppPane(_ router: AppRouter, pose: String) -> Bool {
        guard router.arrangement == .dual else { return false }
        let appStack = router.path(for: router.keeperLayerShown ? .keeper : router.mainChannel)
        var paywallOnTop = false
        if let top = appStack.last, case .paywall = top { paywallOnTop = true }
        // 引导里掌柜对话被请到左 / 下格看答案（`onboardingKeeperPeek`，231 / 232）时，引导页回到一格宽、不撑满（`DuoShellPlan.peeksKeeper`）
        let onboardingSpans = router.onboarding != nil && !router.onboardingKeeperPeek
        let wholeScreenThings = onboardingSpans || paywallOnTop
        if pose == "in-port" {
            return wholeScreenThings || router.overlay != nil || (router.sheet != nil && router.sheetPane == .main)
        }
        return wholeScreenThings
    }

    /// 一条链里要比的几样（路由的现状）。
    private struct Snap: Equatable {
        let arrangement: STArrangement
        let channel: STChannel
        let main: STChannel
        let keeperStack: [String]
        let streetStack: [String]
        let text: String
        let hasSheet: Bool
        let hasOverlay: Bool
        let onboarding: OnboardingStep?
    }

    private func snapshot(_ r: AppRouter) -> Snap {
        Snap(arrangement: r.arrangement, channel: r.channel, main: r.mainChannel, keeperStack: r.path(for: .keeper).map(routeKind),
             streetStack: r.path(for: .street).map(routeKind), text: r.keeperText, hasSheet: r.sheet != nil, hasOverlay: r.overlay != nil,
             onboarding: r.onboarding)
    }
}
