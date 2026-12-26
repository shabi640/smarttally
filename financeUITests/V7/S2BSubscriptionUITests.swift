//
//  S2BSubscriptionUITests.swift
//  financeUITests · v7 第三轮 · 单元 S2b —— 设置里的订阅一族在真的 App 里点一遍（用契约里的假实现，不调 StoreKit、不连网）
//
//  页模型和字由单测钉（`S2BSubscriptionManageTests` / `S2BSubscriptionNotesTests`）；这里只验「点了有没有到、动作有没有接上」：
//  · 设置第一行 → 设置 › 订阅 → 返回；
//  · 「取消订阅」→ 假实现当作用户在苹果那一层取消了（`-v7SubScript manage=cancel`）→ 这一页当场变成「已取消」、底下出「继续订」；
//    「恢复」没找到（`restore=notfound`）→ 出 NOT FOUND 那张纸条；
//  · 街上的纸条「看订阅」→ 设置 › 订阅（首月免费中那一档）；
//  · 到期纸条（新稿 110）：叉掉就没了；
//  · 没订过（新稿 134）：「开始订阅」直接开苹果的确认订阅弹层（假实现回「订上了」）→ 订阅小票；
//  · 112 的去处条 → 设置 › 订阅，返回回到掌柜。
//  启动同 scripts/v7/shot.sh：`-v7Fixture mockup -v7Screen <id> -v7Lang zh -v7Theme dark -v7Now 2026-11-24T09:41:00`。
//
//  S2b 写的时候共享模拟器的无障碍接口关着（`kAXErrorAPIDisabled`），这 5 条一条都没跑通过，加过一道 `V7_S2B_UI=1` 的闸；
//  S4 合线后（模拟器 06:06 重启过）在合好的代码上真跑：`result=Passed total=5 passed=5`（12:49 那一趟），闸拿掉了。
//

import XCTest

final class S2BSubscriptionUITests: XCTestCase {

    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    // MARK: - 设置第一行 → 订阅 → 返回

    @MainActor
    func testSettingsFirstRowOpensSubscriptionAndBack() throws {
        launch(screen: "16-settings")
        XCTAssertTrue(wait("掌柜联网 · 订阅中 · 下次 12.01"), "设置第一行应是订阅的状态（新稿 144 那一句）")
        any("Smart Tally 月付").tap()
        XCTAssertTrue(wait("扣款记录"), "点第一行应到 设置 › 订阅")
        XCTAssertTrue(wait("下次扣款 12.01 · 还有 7 天", 3))
        shot("S2B-01-订阅中")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "设置")).firstMatch.tap()
        XCTAssertTrue(wait("账本设置"), "返回钮应回到设置")
    }

    // MARK: - 取消订阅 / 恢复

    @MainActor
    func testCancelThroughAppleSheetTurnsThePageCancelled() throws {
        launch(screen: "104-sub-active", extra: ["-v7SubScript", "manage=cancel,restore=notfound"])
        XCTAssertTrue(wait("扣款记录"))
        XCTAssertTrue(any("取消订阅").exists)
        any("取消订阅").tap()
        // 假实现：管理订阅弹层里取消了 ⇒ 快照变成「已取消」，这一页当场跟着变。
        XCTAssertTrue(wait("能联网到 12.01 · 还有 7 天"), "取消之后黑块应换成已取消的两行字")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "继续订")).firstMatch.waitForExistence(timeout: 5),
                      "已取消的那一档底下应有「继续订」")
        XCTAssertFalse(any("取消订阅").exists, "已取消之后不该还有「取消订阅」那一行")
        shot("S2B-02-取消之后")
        // 恢复购买没找到 ⇒ NOT FOUND 那张纸条。
        app.buttons["恢复"].tap()
        XCTAssertTrue(wait("NOT FOUND"), "恢复没找到应出 NOT FOUND 那张纸条")
        shot("S2B-03-恢复没找到")
    }

    // MARK: - 街上的纸条 → 订阅

    @MainActor
    func testStreetNoteOpensSubscription() throws {
        launch(screen: "108-trial-remind")
        XCTAssertTrue(wait("掌柜联网 · 首月免费还剩 3 天", 15), "11.28 上午街上应挂着那张纸条")
        app.buttons["看订阅"].tap()
        XCTAssertTrue(wait("TIMELINE"), "「看订阅」应到 设置 › 订阅（首月免费中）")
        XCTAssertTrue(wait("免费到 12.01", 3))
        shot("S2B-04-首月免费中")
    }

    // MARK: - 到期纸条：叉掉就没了

    @MainActor
    func testLapseNoteCanBeDismissed() throws {
        launch(screen: "110-lapsed")
        XCTAssertTrue(wait("订阅 12.01 到期了"), "到期之后掌柜页上应有那张纸条")
        XCTAssertTrue(wait("现在用手机自带的 · 没联网", 3), "掌柜页的副标题应换成「现在用手机自带的 · 没联网」")
        XCTAssertTrue(app.buttons["续上"].exists)
        shot("S2B-05-到期纸条")
        app.buttons["不再提醒"].tap()
        XCTAssertTrue(waitGone("订阅 12.01 到期了"), "叉掉之后纸条应收起")
        XCTAssertFalse(app.buttons["续上"].exists)
        shot("S2B-06-叉掉之后")
    }

    // MARK: - 134 没订过：「开始订阅」直接开苹果的弹层

    @MainActor
    func testNeverSubscribedStartsThePurchaseDirectly() throws {
        launch(screen: "134-sub-none")
        XCTAssertTrue(wait("HOW · 首月怎么算"), "没订过那一档应写清首月怎么算")
        let start = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "开始订阅 · £2.99 / 月")).firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(any("取消订阅").exists, "没订过那一档没有「取消订阅」那一行")
        shot("S2B-08-没订过")
        start.tap()
        // 假实现：确认订阅弹层上订上了 ⇒ 不经过订阅页，直接打订阅小票。
        XCTAssertTrue(wait("订阅小票"), "「开始订阅」应直接订上、打订阅小票")
        XCTAssertFalse(any("先不订").exists, "不经过订阅页")
        shot("S2B-09-直接订上")
        // S4 收尾（UI-SPEC 135「从设置来的回设置 › 订阅」）：从设置 › 订阅那一页订上的，右钮写「回设置 › 订阅」，点了就在那一页上。
        let back = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "回设置 › 订阅")).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "从设置 › 订阅那一页订上的，右钮应写「回设置 › 订阅」")
        back.tap()
        XCTAssertTrue(wait("取消订阅"), "点了应回到设置 › 订阅那一页（订上之后那一档有「取消订阅」那一行）")
        XCTAssertFalse(any("订阅小票").exists, "订阅小票应收起")
        shot("S2B-10-回设置订阅")
    }

    // MARK: - 112 的去处条 → 订阅 → 回掌柜

    @MainActor
    func testChatGoStripOpensSubscription() throws {
        launch(screen: "112-chat-sub")
        XCTAssertTrue(wait("订阅 · Smart Tally 月付"), "112 第一轮应有去处条")
        any("订阅 · Smart Tally 月付").tap()
        XCTAssertTrue(wait("扣款记录"), "去处条应到 设置 › 订阅")
        shot("S2B-07-从去处条进来")
        // 从会话流直接进来：栈里上一页是掌柜频道，返回钮写「掌柜」。
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "掌柜")).firstMatch.tap()
        XCTAssertTrue(wait("怎么取消订阅"), "返回应回到掌柜的会话流")
    }

    // MARK: - 小工具

    @MainActor
    private func launch(screen: String, extra: [String] = []) {
        XCUIDevice.shared.appearance = .dark
        app = XCUIApplication()
        app.launchArguments = ["-v7Fixture", "mockup", "-v7Screen", screen, "-v7Lang", "zh", "-v7Theme", "dark",
                               "-v7Now", "2026-11-24T09:41:00"] + extra
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "App 30 秒没到前台")
        // prepare 在壳出现之后才跑（要换库的 108 更慢）：等 3 秒再找字。
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "等这一屏摆好")], timeout: 3)
        XCTAssertEqual(app.state, .runningForeground, "App 起来之后不在前台了（闪退？）")
    }

    /// 标签里含这段字的任何元素（字、钮、行都算）。
    @MainActor
    private func any(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    /// 等这段字出现；没等到就把当时的屏幕和无障碍树各附一份（断言对不上时看树最快）。
    @MainActor
    private func wait(_ text: String, _ timeout: TimeInterval = 10) -> Bool {
        if any(text).waitForExistence(timeout: timeout) { return true }
        shot("没等到-\(text)")
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "没等到-\(text)-tree"
        tree.lifetime = .keepAlways
        add(tree)
        return false
    }

    @MainActor
    private func waitGone(_ text: String, _ timeout: TimeInterval = 5) -> Bool {
        let gone = NSPredicate(format: "exists == false")
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: any(text))], timeout: timeout) == .completed
    }

    @MainActor
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
