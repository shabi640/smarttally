//
//  S4SubscriptionFlowUITests.swift
//  financeUITests · v7 第三轮 · 单元 S4 —— 订阅三路合线之后，在真的 App 里把几条横跨三路的路点一遍
//
//  订阅一律用契约里的假实现（`-v7Sub <档名>`、动作的结果 `-v7SubScript`；DEBUG 构建才认）——⛔ 不碰 StoreKit、不碰任何账号；
//  云端那一路用现成的调试口子 `ST_DEBUG_ASSISTANT_SCRIPT`（脚本化的假上游，写法借 `AICloudPathSmokeUITests.Script`）。⛔ 不跑真 Claude。
//  · ① 没订阅的人：设置第一行（新稿 144「没订 · 掌柜用手机自带的 · 订了掌柜才联网」）→ 设置 › 订阅（134）→ 返回回到设置。
//  · ② 同意过、没订阅：说一句要联网的话 → 同意卡「好，可以」→ 订阅页「先不订」→ 那句照没订阅办（端侧：「让掌柜联网」）→
//       「让掌柜联网」直接出订阅页（不再摆同意卡）→ 订上 → 订阅小票 →「回掌柜」→ 那句话接着走云端办完。
//  · ③ 到期的人：掌柜页上那张「续上」纸条 → 订阅页；叉掉之后换个频道再回来也不出。扣款没成的那张钮是「去更新付款方式」（F9-62）。
//  · ④ 对掌柜说「订阅到哪天」→ 一句话 + 一条去处条 → 点了到设置 › 订阅，返回回到掌柜。
//  · ⑤ 设置里把「掌柜联网」从关拨到开（没订阅）：同意卡一次 → 订阅页一次；同意过之后开关显示成关，再拨 = 订阅页一次（不再摆同意卡）
//       → 订上了回来开关是开（F8-35 / F9-61）→ 拨到关 → 小字「关着 · 掌柜用手机自带的 · 打开就联网」→ 再拨 = 直接打开（新稿 145）。
//  S4 跟新稿 383eaeea 改过：订阅页的「先不订」在钮那一栏左边；同意卡的价钱是卡上第三行 kv；设置第一行九种状态一律去设置 › 订阅。
//  启动参数同 scripts/v7/shot.sh：`-v7Fixture mockup -v7Screen <id> -v7Lang zh -v7Theme dark -v7Now 2026-11-24T09:41:00`
//  （夹具启动时联网同意被重置成「没问过」）。每一步截图做成附件，找不到元素时另附一份无障碍树。
//  手机上有没有自带的 Apple 模型，由 `-STDebugOnDeviceModel ready|none` 定（`OnDeviceModelGate`，只在调试构建 + 夹具模式下认；同 `AIChatSmokeUITests`，那里有完整说明），
//  不看宿主 Mac 开没开 Apple 智能：`ready` = 当作有，模型那几跳由规则层替身 `RulesOnlyKeeperModel` 代答、不跑真模型；`none` = 当作没有。
//  `launch(model:)` 必须挑一种（`AIChatSmokeUITests.DeviceModel`），同意卡标题按它认：
//  · ② `.absent`（标题「掌柜要联网才听得懂」）：同意了、没订阅 →「先不订」之后那句「为什么这个月比上个月多」交给端侧那一边，规则接不住；没有模型时落「这句要联网才答得了」+「让掌柜联网」。
//  · ④ ⑤ `.ready`（标题「掌柜联网能听懂更多」）：④ 那句「订阅到哪天」规则就答、⑤ 一句话都没说（单测 `OnDeviceModelDebugKnobTests` 里 `readyModeNeverReachesTheOnDeviceModel` 核过 ④）。
//  · ① ③ 不摆同意卡、也没有一句话走到端侧模型，挑哪种都一样，写 `.ready`。
//  跑法：`bash scripts/v7/test.sh financeUITests/S4SubscriptionFlowUITests`（别和十几分钟的整套单测并在同一趟里）。
//

import XCTest

final class S4SubscriptionFlowUITests: XCTestCase {

    static let pinnedNow = "2026-11-24T09:41:00"
    /// 端侧模型在模拟器上慢：等「掌柜在翻账本」收起最多这么久（同 `AIChatSmokeUITests`）。
    static let thinkTimeout: TimeInterval = 120

    var app: XCUIApplication!
    let t = AIChatSmokeUITests.Strings.zh
    /// 这一条测试启动时挑的那一种（`launch(model:)` 设；用它之前一定先 `launch`）。
    private(set) var model: AIChatSmokeUITests.DeviceModel!
    /// 这一条测试挑的那一种下的同意卡标题。
    var consentTitle: String { t.consentTitle(model) }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    // MARK: - ① 没订阅：设置第一行 → 设置 › 订阅（134）→ 返回

    @MainActor
    func testSettingsFirstRowOpensTheNeverSubscribedPageAndBack() throws {
        launch(model: .ready, screen: "16-settings", sub: "never")
        XCTAssertTrue(wait("没订 · 掌柜用手机自带的 · 订了掌柜才联网"), "没订阅的人，设置第一行应是新稿 144 那一句")
        shot("S4-1-01-设置")
        anyText("Smart Tally 月付").tap()
        XCTAssertTrue(wait("HOW · 首月怎么算"), "第一行应到 设置 › 订阅（没订过那一档，134）")
        XCTAssertTrue(wait("订了掌柜才联网", 3))
        XCTAssertTrue(button(containing: "开始订阅 · £2.99 / 月").exists, "134 底下是「开始订阅」")
        XCTAssertFalse(button(containing: "先不订").exists, "不是订阅页：没有「先不订」")
        shot("S4-1-02-没订过")
        goBack("设置")
        XCTAssertTrue(wait("账本设置"), "返回应回到设置")
        shot("S4-1-03-回到设置")
    }

    // MARK: - ② 同意过、没订阅 → 让掌柜联网 → 订阅页 → 订上 → 那句话接着办

    @MainActor
    func testConsentedButUnsubscribedGoesOnlineAfterSubscribing() throws {
        let line = "这个月多出来的是房租那一笔。"
        typealias S = AICloudPathSmokeUITests.Script
        // 第四轮 W1a（RULINGS H1-78）：这句是问句、又带「上个月」（时段）⇒ 放手的闸直接交工具循环，不再先过一次抽取，
        // 脚本里去掉了 extractTeach（冒烟那一类 11-13 就改了，这一条当时漏了，2026-11-14 在 1e90d833 上跑出红才发现）。
        launch(model: .absent, screen: "01-street", sub: "never", script: S.steps([S.text(line)]))
        XCTAssertTrue(tallyLabel().waitForExistence(timeout: 10), "调试口子的计数标签没出现（口子没生效？）")

        // 第一次用掌柜：同意卡 →「好，可以」→ 没订阅 ⇒ 订阅页（F8-35）→「先不订」⇒ 押着的那句照没订阅办（端侧）。
        say(t.whySentence)
        hideKeyboard()
        XCTAssertTrue(wait(consentTitle, 15), "第一次用掌柜应先出同意卡")
        XCTAssertTrue(wait("联网要订阅", 2), "没订阅的人，同意卡上多一行价钱（F8-43；新稿 88 第三行 kv）")
        XCTAssertTrue(wait("£2.99 / 月 · 首月免费", 2))
        tap(button(containing: t.consentAccept))
        let firstPaywall = button(containing: "开始订阅 · £2.99 / 月")
        XCTAssertTrue(firstPaywall.waitForExistence(timeout: 10), "同意了、没订阅 ⇒ 应出订阅页")
        shot("S4-2-01-同意之后的订阅页")
        assertTally(taken: 0, extract: 0, tools: 0)                       // 两样没都过：一个字节都不出
        tap(button(containing: "先不订"))
        waitThinking()
        let turnOn = app.buttons.matching(NSPredicate(format: "label == %@", t.turnOn)).firstMatch
        XCTAssertTrue(turnOn.waitForExistence(timeout: 20), "「先不订」之后那句照没订阅办：端侧办不了 ⇒「让掌柜联网」")
        XCTAssertTrue(wait(t.consentAnsweredAccept, 2), "同意卡底应收成「你选了「好，可以」」（同意留着）")
        assertTally(taken: 0, extract: 0, tools: 0)
        reveal(turnOn)
        shot("S4-2-02-要联网")

        // 同意过、只差订阅：「让掌柜联网」直接出订阅页，不再摆同意卡。
        tap(turnOn)
        let paywall = button(containing: "开始订阅 · £2.99 / 月")
        XCTAssertTrue(paywall.waitForExistence(timeout: 10), "同意过的人点「让掌柜联网」应直接出订阅页")
        // 答过的那张卡（底下是「你选了…」）可能还在树里；没答的卡才有「好，可以」那颗钮。
        XCTAssertFalse(button(containing: t.consentAccept).exists, "同意过的人不再摆同意卡")
        shot("S4-2-03-订阅页")
        tap(paywall)                                                     // 假实现：订上了（`purchase=subscribed` 是默认）
        XCTAssertTrue(wait("订阅小票", 10), "订上了应打一张订阅小票")
        let back = button(containing: "回掌柜")
        XCTAssertTrue(back.exists, "从掌柜订上的，右钮写「回掌柜」")
        shot("S4-2-04-订阅小票")
        tap(back)
        // 那句话在同一轮上接着办：直接到工具循环 → 一句话。
        XCTAssertTrue(wait(line, 30), "订上之后那句话应接着走云端办完")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label == %@", t.turnOn)).firstMatch.exists, "「让掌柜联网」应换掉")
        XCTAssertEqual(countTexts(t.youPrefix), 1, "还是那一轮，不多出一条「你」")
        assertTally(taken: 1, extract: 0, tools: 1)
        reveal(anyText(line))
        shot("S4-2-05-接着办完")
    }

    // MARK: - ③ 到期纸条：「续上」→ 订阅页；叉掉不再出

    @MainActor
    func testLapseNoteResubscribesAndStaysDismissed() throws {
        launch(model: .ready, screen: "110-lapsed", sub: "expired")
        XCTAssertTrue(wait("订阅 12.01 到期了"), "到期之后掌柜页上应有那张纸条")
        shot("S4-3-01-到期纸条")
        tap(app.buttons.matching(NSPredicate(format: "label == %@", "续上")).firstMatch)
        let resubscribe = button(containing: "续上 · £2.99 / 月")
        XCTAssertTrue(resubscribe.waitForExistence(timeout: 10), "「续上」应到订阅页（111：首月免费用过了）")
        shot("S4-3-02-订阅页")
        goBack("掌柜")                                                   // 111 左上「‹ 掌柜」就是出口
        XCTAssertTrue(wait("订阅 12.01 到期了", 5), "没叉掉：回来纸条还在")
        tap(app.buttons.matching(NSPredicate(format: "label == %@", "不再提醒")).firstMatch)
        XCTAssertTrue(waitGone("订阅 12.01 到期了"), "叉掉之后纸条应收起")
        // 换个频道再回来：这一次到期不再出。
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "CH·01")).firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "CH·04")).firstMatch)
        XCTAssertFalse(anyText("订阅 12.01 到期了").waitForExistence(timeout: 3), "叉掉的那一次到期不再出")
        shot("S4-3-03-叉掉之后")

        // 扣款没成、过了宽限期：钮是「去更新付款方式」，点了开的是苹果的订阅管理（假实现里什么都不画），不去订阅页（F9-62）。
        app.terminate()
        launch(model: .ready, screen: "129-lapsed-billing", sub: "retry")
        XCTAssertTrue(wait("12.01 的月费没扣成"), "过了宽限期也有那张纸条")
        let update = app.buttons.matching(NSPredicate(format: "label == %@", "去更新付款方式")).firstMatch
        XCTAssertTrue(update.waitForExistence(timeout: 5), "扣款没成的那张钮写「去更新付款方式」")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label == %@", "续上")).firstMatch.exists)
        shot("S4-3-04-扣款没成的纸条")
        tap(update)
        XCTAssertFalse(button(containing: "续上 · £2.99 / 月").waitForExistence(timeout: 2), "不该去订阅页（再买一次不对）")
        XCTAssertEqual(app.state, .runningForeground)
    }

    // MARK: - ④ 问订阅到哪天 → 去处条 → 设置 › 订阅

    @MainActor
    func testAskingAboutTheSubscriptionOpensSettingsSubscription() throws {
        launch(model: .ready, screen: "01-street", sub: "active")
        say("订阅到哪天")
        hideKeyboard()
        XCTAssertTrue(wait(consentTitle, 15), "第一次用掌柜先出同意卡")
        tap(button(containing: t.consentDecline))                        // 不联网也答得了（F8-44：规则答）
        XCTAssertTrue(wait("订阅中，下次 12.01 扣 £2.99；到现在一共付了 £8.97。", 30), "答句应是稿图 112 第一句")
        let strip = button(containing: "订阅 · Smart Tally 月付")
        XCTAssertTrue(strip.waitForExistence(timeout: 5), "下面一条去处条")
        reveal(strip)
        shot("S4-4-01-答句与去处条")
        tap(strip)
        XCTAssertTrue(wait("扣款记录"), "去处条应到 设置 › 订阅")
        XCTAssertTrue(wait("下次扣款 12.01 · 还有 7 天", 3))
        shot("S4-4-02-设置订阅")
        goBack("掌柜")                                                   // 从会话流直接进来：栈里上一页是掌柜
        XCTAssertTrue(wait("订阅到哪天", 5), "返回应回到掌柜的会话流")
    }

    // MARK: - ⑤ 设置里的「掌柜联网」：同意卡、订阅页各出几次（F8-35 / F9-61）

    @MainActor
    func testSettingsToggleShowsCardOnceThenPaywallOnce() throws {
        launch(model: .ready, screen: "16b-settings-ask", sub: "never")
        var toggle = try XCTUnwrap(consentSwitch(), "设置页应有「掌柜联网」那一行的开关")
        XCTAssertEqual(toggle.value as? String, "0", "夹具启动是「没问过」，开关显示成关")
        shot("S4-5-01-设置关")
        tapSwitch(toggle)
        // 没同意过：回掌柜频道摆同意卡（只一张），还没到订阅页。
        XCTAssertTrue(wait(consentTitle, 10), "没同意过的人拨开关，先出同意卡")
        XCTAssertEqual(countTexts(consentTitle), 1, "同意卡只出一张")
        XCTAssertFalse(button(containing: "开始订阅").exists, "同意之前不出订阅页")
        shot("S4-5-02-同意卡")
        tap(button(containing: t.consentAccept))
        let paywall = button(containing: "开始订阅 · £2.99 / 月")
        XCTAssertTrue(paywall.waitForExistence(timeout: 10), "同意了、没订阅 ⇒ 订阅页（一次）")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "开始订阅")).count, 1, "订阅页只摆一张")
        shot("S4-5-03-订阅页")
        tap(button(containing: "先不订"))
        XCTAssertFalse(button(containing: "开始订阅").waitForExistence(timeout: 2), "「先不订」之后订阅页收起，不再出第二次")

        // 同意过、没订阅：开关显示成关，小字「联网要订阅 £2.99 / 月」；再拨 = 订阅页一次，不再摆同意卡。
        tap(app.buttons[t.settingsButton])
        toggle = try XCTUnwrap(consentSwitch())
        XCTAssertEqual(toggle.value as? String, "0", "同意了但没订阅：开关显示成关（F9-61）")
        XCTAssertTrue(wait("联网要订阅 £2.99 / 月", 3), "那一行的小字换成「联网要订阅 £2.99 / 月」")
        shot("S4-5-04-同意了没订阅")
        tapSwitch(toggle)
        let again = button(containing: "开始订阅 · £2.99 / 月")
        XCTAssertTrue(again.waitForExistence(timeout: 10), "同意过的人拨开关 = 订阅页")
        XCTAssertFalse(button(containing: t.consentAccept).exists, "不再摆同意卡（没答的卡才有「好，可以」）")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "开始订阅")).count, 1, "订阅页只摆一张")
        tap(again)                                                        // 订上了
        XCTAssertTrue(wait("订阅小票", 10))
        let backToSettings = button(containing: "回设置")
        XCTAssertTrue(backToSettings.exists, "从设置订上的，右钮写「回设置」")
        tap(backToSettings)
        toggle = try XCTUnwrap(consentSwitch())
        XCTAssertEqual(toggle.value as? String, "1", "订上了回来开关是开（F9-61）")
        XCTAssertFalse(anyText("联网要订阅 £2.99 / 月").exists, "小字换掉了（不再是没订的那一句）")
        // 开着 / 自己关掉的这两种，整行点了就是拨开关（`STListRow` 没有 `onTap`）：小字交给开关当无障碍提示，树里按标签找不到 ——
        // 字由单测钉（`S2BSubscriptionNotesTests.consentRowFiveStates`），这里只看开关的值和拨了之后的去处。
        shot("S4-5-05-订上之后开关是开")

        // 订着 · 自己关掉的：拨到关 → 再拨 = 直接打开，不摆同意卡（新稿 145）。
        tapSwitch(toggle)
        toggle = try XCTUnwrap(consentSwitch())
        XCTAssertEqual(toggle.value as? String, "0", "拨到关")
        shot("S4-5-06-自己关掉的")
        tapSwitch(toggle)
        XCTAssertFalse(anyText(consentTitle).waitForExistence(timeout: 2), "自己关掉的再打开：不再问同意")
        toggle = try XCTUnwrap(consentSwitch())
        XCTAssertEqual(toggle.value as? String, "1", "直接打开")
        shot("S4-5-07-直接打开")
    }

    // MARK: - 小工具

    @MainActor
    private func launch(model: AIChatSmokeUITests.DeviceModel, screen: String, sub: String, script: String? = nil) {
        self.model = model
        XCUIDevice.shared.appearance = .dark
        app = XCUIApplication()
        app.launchArguments = ["-v7Fixture", "mockup", "-v7Screen", screen, "-v7Lang", "zh", "-v7Theme", "dark",
                               "-v7Now", Self.pinnedNow, "-v7Sub", sub, "-STDebugOnDeviceModel", model.rawValue]
        if let script { app.launchEnvironment["ST_DEBUG_ASSISTANT_SCRIPT"] = script }
        app.launch()
        app.waitForWindowToFillScreen()   // 等系统启动放大动画落完再往下走（UITestSettle.swift）
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "App 30 秒没到前台")
        pause(3)                                                          // prepare 在壳出现之后才跑
    }

    @MainActor
    private func say(_ text: String) {
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "掌柜条的输入框没出现")
        field.tap()
        field.typeText(text)
        waitTyped(text, in: field)
        XCTAssertEqual((field.value as? String) ?? "", text, "掌柜条里的字和打的不一样")
        field.typeText("\n")
        pause(1.5)
    }

    /// 打完字后等框里的字凑齐再往下走，最多等 5 秒（这是我们定的上限，不是量出来的）。
    /// 2026-11-24 小门里这里读早过一次：`typeText` 会挂上虚拟硬件键盘，系统随即把屏幕键盘收起、页面重新排版，
    /// 字一个没丢，只是最后两个字进框比断言读框晚。等不到时下面的 `XCTAssertEqual` 照旧印出框里实际的字。
    @MainActor
    private func waitTyped(_ text: String, in field: XCUIElement) {
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: field)
        _ = XCTWaiter.wait(for: [typed], timeout: 5)
    }

    @MainActor
    private func hideKeyboard() {
        guard app.keyboards.firstMatch.exists else { return }
        app.textFields.firstMatch.typeText("\n")
        pause(0.8)
    }

    @MainActor
    private func waitThinking() {
        pause(1)
        let thinking = app.otherElements.matching(NSPredicate(format: "label == %@", t.thinking)).firstMatch
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: thinking)
        XCTAssertEqual(XCTWaiter.wait(for: [exp], timeout: Self.thinkTimeout), .completed, "「掌柜在翻账本」没收起")
        pause(0.8)
    }

    @MainActor
    private func anyText(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// 等这段字出现；没等到就把当时的屏幕和无障碍树各附一份。
    @MainActor
    private func wait(_ text: String, _ timeout: TimeInterval = 10) -> Bool {
        if anyText(text).waitForExistence(timeout: timeout) { return true }
        shot("没等到-\(text)")
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "没等到-\(text)-tree"
        tree.lifetime = .keepAlways
        add(tree)
        return false
    }

    @MainActor
    private func waitGone(_ text: String, _ timeout: TimeInterval = 5) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: anyText(text))
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }

    @MainActor
    private func countTexts(_ text: String) -> Int {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).count
    }

    @MainActor
    private func button(containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor
    private var barTop: CGFloat {
        let field = app.textFields.firstMatch
        return field.exists ? field.frame.minY - 12 : app.frame.maxY
    }

    /// 把会话流里的一个元素滚进掌柜条上面能点的地方（XCUITest 不会替 SwiftUI 的 ScrollView 自动滚）。
    @MainActor
    private func reveal(_ element: XCUIElement) {
        for _ in 0..<8 {
            guard element.exists else { return }
            let f = element.frame
            if f.minY >= 150, f.maxY <= barTop { return }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            let dy: CGFloat = f.maxY > barTop ? -min(300, f.maxY - barTop + 60) : min(300, 200 - f.minY)
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)))
            pause(0.6)
        }
    }

    @MainActor
    private func tap(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "要点的东西没出现：\(element)")
        reveal(element)
        element.tap()
        pause(1)
    }

    @MainActor
    private func tapSwitch(_ toggle: XCUIElement) {
        reveal(toggle)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).tap()
        pause(1.5)
    }

    /// 子页左上角的返回钮（无障碍标签 = 上一页的名字）。
    @MainActor
    private func goBack(_ label: String) {
        let candidates = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label))
        _ = candidates.firstMatch.waitForExistence(timeout: 5)
        let back = candidates.allElementsBoundByIndex.first { $0.frame.minY < 130 && $0.frame.minX < 80 && $0.isHittable }
        XCTAssertNotNil(back, "左上角的返回钮「\(label)」没找到")
        back?.tap()
        pause(1.5)
    }

    /// 设置页「掌柜联网」那一行的开关（无障碍标签 = 那一行的标题）。
    @MainActor
    private func consentSwitch() -> XCUIElement? {
        let toggle = app.switches.matching(NSPredicate(format: "label == %@", "掌柜联网")).firstMatch
        guard toggle.waitForExistence(timeout: 10) else { return nil }
        reveal(toggle)
        return toggle
    }

    // MARK: 云端那一路的计数标签（同 `AICloudPathSmokeUITests`）

    @MainActor
    private func tallyLabel() -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "smoke2.transport").firstMatch
    }

    @MainActor
    private func assertTally(taken: Int, extract: Int, tools: Int, file: StaticString = #filePath, line: UInt = #line) {
        pause(0.5)
        var t: [String: String] = [:]
        let raw = tallyLabel().label
        for part in raw.split(separator: " ") {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2 { t[String(kv[0])] = String(kv[1]) }
        }
        XCTAssertEqual(t["taken"], String(taken), "脚本被取的步数不对：\(raw)", file: file, line: line)
        XCTAssertEqual(t["extract"], String(extract), "抽取请求数不对：\(raw)", file: file, line: line)
        XCTAssertEqual(t["tools"], String(tools), "工具循环请求数不对：\(raw)", file: file, line: line)
        XCTAssertEqual(t["mismatch"], "0", "有一步被不对的路取走了：\(raw)", file: file, line: line)
    }

    @MainActor
    private func pause(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    @MainActor
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
