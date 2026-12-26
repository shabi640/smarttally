//
//  S2APaywallUITests.swift
//  financeUITests · v7 第三轮 · 单元 S2a —— 引导走完 → 订阅页（99）→ 街区 的整条路，在真的 App 里点一遍
//
//  订阅用契约里的假实现（`-v7Sub never`：没订过、价钱 £2.99、能用首月免费；DEBUG 构建才认）—— ⛔ 不碰 StoreKit、不碰任何账号。
//  启动：`-v7Fixture mockup -v7Screen 56-ob-power`（内存库；稿图屏 56 = 引导第四步、第一天记了一张星巴克）。
//  · A 路：56「下一步 · 掌柜联网」→ 99 →「先不订，进街区」→ 街区（引导走完、订阅页不再出来）。
//  · B 路：53「跳过」→ 99 →「开始订阅」（假实现回「订上了」）→ 101 订阅小票 →「进街区」→ 街区。
//  · C 路：订阅页上的几张纸条（没订成 / 没找到 / 等批准 / 连不上）在真的页面上各出一次，「先不订」始终点得到。
//  · D 路：同意卡（稿图屏 88）那一行价钱 —— 没订阅的人有、订着的人没有（F8-43）。
//  · E 路（S4 收尾 · RULINGS F10-75）：设置里「再看一遍」—— 56 的钮写「看完了」、走完回设置；第一步就「跳过」也回设置；都不出订阅页。
//  S4（新稿 383eaeea）：「先不订」挪到钮那一栏左边（`btrow2`）；同意卡的价钱是卡上第三行 kv「联网要订阅 | £2.99 / 月 · 首月免费」。
//  下一版 · 订阅前先出同意卡（POST-1.0 1.8，RULINGS H5-150）：没点过联网同意的人在订阅页点「开始订阅」/「有优惠码？」先出同意卡，点了「好，可以」订阅页再出来、
//  替他按那颗钮 —— B 路是这一整条（53 跳过 → 99 → 开始订阅 → 同意卡 → 好，可以 → 订阅页自动订 → 小票 → 回掌柜）。夹具启动时联网同意是「没问过」；
//  C 路测的是订阅页上的纸条、不是同意，所以它的启动带 `-v7Consent granted`（调试构建专用：启动就是「点过同意」，购买照旧直接办）。
//  每一步截图存成附件（keepAlways）。跑法：`bash scripts/v7/test.sh financeUITests/S2APaywallUITests`
//

import XCTest

final class S2APaywallUITests: XCTestCase {

    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    @MainActor
    func testGuideEndsAtThePaywallAndNotNowEntersTheStreet() throws {
        launch(screen: "56-ob-power")
        shot("A-01-引导第四步")
        let next = button(containing: "下一步 · 掌柜联网")
        XCTAssertTrue(next.waitForExistence(timeout: 15), "没订阅的人，56 的钮应是「下一步 · 掌柜联网」")
        next.tap()

        let subscribe = button(containing: "开始订阅 · £2.99 / 月")
        XCTAssertTrue(subscribe.waitForExistence(timeout: 10), "四步走完应到订阅页")
        XCTAssertTrue(text(containing: "让掌柜联网，先用一个月").exists)
        XCTAssertTrue(button(containing: "恢复购买").exists)
        XCTAssertTrue(button(containing: "有优惠码？").exists)
        XCTAssertFalse(app.textFields.firstMatch.exists, "订阅页是整页：没有掌柜条")
        shot("A-02-订阅页")

        let notNow = button(containing: "先不订，进街区")
        XCTAssertTrue(notNow.exists, "订阅页上要有「先不订，进街区」")
        notNow.tap()

        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 10), "先不订之后应进街区（掌柜条回来了）")
        XCTAssertFalse(button(containing: "开始订阅").exists, "订阅页应已收起")
        XCTAssertFalse(text(containing: "GUIDE").exists, "引导应已走完")
        XCTAssertFalse(text(containing: "订阅小票").exists, "没订就没有订阅小票")
        shot("A-03-街区")
    }

    /// B 路（下一版 · 订阅前先出同意卡）：夹具启动 = 没点过联网同意 ⇒ 点「开始订阅」不开付款，订阅页收起（引导照旧走完）、回掌柜摆同意卡；
    /// 点「好，可以」⇒ 订阅页（来路 = 同意卡）出来、替他按「开始订阅」→ 假实现回「订上了」→ 订阅小票；从掌柜订上的，右钮写「回掌柜」。
    @MainActor
    func testSkippingTheGuideThenSubscribingAsksConsentFirstThenPrintsTheSlip() throws {
        launch(screen: "53-ob-start")
        XCTAssertTrue(text(containing: "只管掌柜联网").waitForExistence(timeout: 15), "53 底下应有那一行价钱")
        shot("B-01-引导第一步")
        let skip = button(containing: "跳过")
        XCTAssertTrue(skip.exists)
        skip.tap()

        let subscribe = button(containing: "开始订阅 · £2.99 / 月")
        XCTAssertTrue(subscribe.waitForExistence(timeout: 10), "跳过引导也先到订阅页")
        shot("B-02-订阅页")
        subscribe.tap()

        // 没点过联网同意：不开付款，先出同意卡；订阅页已收起、引导走完。
        let accept = button(containing: "好，可以")
        XCTAssertTrue(accept.waitForExistence(timeout: 10), "没点过联网同意：点「开始订阅」应先出同意卡")
        XCTAssertFalse(text(containing: "订阅小票").exists, "点「好，可以」之前什么都没订")
        XCTAssertTrue(waitUntil(5) { !self.button(containing: "开始订阅").exists }, "订阅页应已收起（同意卡在掌柜页上）")
        XCTAssertFalse(text(containing: "GUIDE").exists, "引导照旧走完")
        shot("B-03-同意卡")
        tapRevealing(accept)

        // 同意了、没订阅：订阅页出来、替他按「开始订阅」（假实现回「订上了」）→ 订阅小票。
        XCTAssertTrue(text(containing: "订阅小票").waitForExistence(timeout: 15), "同意之后应替他订上、打一张订阅小票")
        XCTAssertTrue(text(containing: "订上了").exists)
        XCTAssertTrue(text(containing: "掌柜联网").exists)
        XCTAssertTrue(button(containing: "看订阅").exists)
        shot("B-04-订上了")

        let back = button(containing: "回掌柜")
        XCTAssertTrue(back.waitForExistence(timeout: 5), "从掌柜订上的，右钮写「回掌柜」")
        back.tap()
        XCTAssertFalse(text(containing: "订阅小票").waitForExistence(timeout: 2), "「回掌柜」之后小票应收起")
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 10), "应在掌柜页（掌柜条在）")
        XCTAssertFalse(text(containing: "GUIDE").exists, "引导应已走完")
        shot("B-05-掌柜")
    }

    /// B 路的另一半：同意卡上点「先不用」⇒ 什么都不订、不出订阅页、不付款（同意卡留着答过的样子）。
    @MainActor
    func testSkippingTheGuideThenDecliningTheConsentCardPaysNothing() throws {
        launch(screen: "53-ob-start")
        XCTAssertTrue(text(containing: "只管掌柜联网").waitForExistence(timeout: 15))
        button(containing: "跳过").tap()
        let subscribe = button(containing: "开始订阅 · £2.99 / 月")
        XCTAssertTrue(subscribe.waitForExistence(timeout: 10))
        subscribe.tap()
        XCTAssertTrue(button(containing: "好，可以").waitForExistence(timeout: 10), "先出同意卡")
        let decline = button(containing: "先不用")
        XCTAssertTrue(decline.exists, "同意卡上有「先不用」")
        tapRevealing(decline)
        XCTAssertFalse(text(containing: "订阅小票").waitForExistence(timeout: 3), "点了「先不用」：什么都没订")
        XCTAssertFalse(button(containing: "开始订阅").exists, "「先不用」不出订阅页")
        XCTAssertTrue(app.textFields.firstMatch.exists, "人在掌柜页（掌柜条在）")
        shot("B-06-先不用")
    }

    // MARK: - C 路：订阅页上的几张纸条（假实现排演动作的结果：`-v7SubScript`）

    @MainActor
    func testNoticesAboveTheButton() throws {
        // 没订成：NOT DONE 纸条、钮变「再试一次」；「先不订，进街区」还点得到。
        launch(screen: "99-paywall", script: "purchase=failed,restore=notfound", consent: true)
        let subscribe = button(containing: "开始订阅 · £2.99 / 月")
        XCTAssertTrue(subscribe.waitForExistence(timeout: 15))
        subscribe.tap()
        XCTAssertTrue(text(containing: "NOT DONE · 没订成 · 这次没扣钱").waitForExistence(timeout: 10))
        XCTAssertTrue(button(containing: "再试一次 · £2.99 / 月").exists, "没订成之后钮应是「再试一次」")
        XCTAssertFalse(text(containing: "Apple 说").exists, "不许替苹果说原因")
        let notNow = button(containing: "先不订，进街区")
        XCTAssertTrue(notNow.exists)
        let retry = button(containing: "再试一次 · £2.99 / 月")
        // 新稿：「先不订，进街区」和「再试一次」是钮那一栏的两颗钮，纸条在它们上面（`btrow2` 在 `.pnote` 下面）。
        let below = waitUntil(3) { notNow.frame.minY >= self.text(containing: "NOT DONE").frame.maxY - 1 }
        shot("C-01-没订成")
        XCTAssertTrue(below, "「先不订」应在纸条下面那一排（钮的顶 \(notNow.frame.minY)，纸条的底 \(text(containing: "NOT DONE").frame.maxY)）")
        XCTAssertEqual(notNow.frame.midY, retry.frame.midY, accuracy: 2, "「先不订」和「再试一次」应在同一排")
        XCTAssertTrue(notNow.isHittable)
        XCTAssertTrue(retry.isHittable)

        // 恢复购买没找到：NOT FOUND 纸条，钮回到「开始订阅」。
        button(containing: "恢复购买").tap()
        XCTAssertTrue(text(containing: "NOT FOUND · 这个 Apple 账户下没有订阅").waitForExistence(timeout: 10))
        XCTAssertTrue(button(containing: "开始订阅 · £2.99 / 月").exists)
        shot("C-02-没找到")
        app.terminate()

        // 等批准：WAITING 纸条，钮变灰。
        launch(screen: "99-paywall", script: "purchase=pending", consent: true)
        let again = button(containing: "开始订阅 · £2.99 / 月")
        XCTAssertTrue(again.waitForExistence(timeout: 15))
        again.tap()
        XCTAssertTrue(text(containing: "WAITING · 等批准 · 还没扣钱").waitForExistence(timeout: 10))
        let waiting = button(containing: "等批准中")
        XCTAssertTrue(waiting.exists)
        XCTAssertFalse(waiting.isEnabled, "等批准中那颗钮按不动")
        shot("C-03-等批准")
        app.terminate()

        // 价钱没取到：大数「—」、OFFLINE 纸条、「再试一次」，整页不写钱数；照样出得去。
        launch(screen: "99-paywall", sub: "offline")
        XCTAssertTrue(text(containing: "OFFLINE · 连不上 App Store").waitForExistence(timeout: 15))
        XCTAssertTrue(button(containing: "再试一次").exists)
        XCTAssertFalse(text(containing: "£").exists, "价钱没取到，哪儿都不写数")
        XCTAssertTrue(button(containing: "先不订，进街区").isHittable)
        shot("C-04-连不上")
    }

    // MARK: - D 路：同意卡上那一行价钱（F8-43）

    @MainActor
    func testConsentCardShowsThePriceOnlyWithoutASubscription() throws {
        launch(screen: "88-chat-wait")                       // 没订过
        XCTAssertTrue(text(containing: "联网要订阅").waitForExistence(timeout: 15), "没订阅的人，同意卡上应多一行价钱")
        XCTAssertTrue(text(containing: "£2.99 / 月 · 首月免费").exists, "那一行的值是「£2.99 / 月 · 首月免费」")
        shot("D-01-同意卡-没订阅")
        app.terminate()

        launch(screen: "88-chat-wait", sub: "active")        // 订阅中
        XCTAssertTrue(button(containing: "好，可以").waitForExistence(timeout: 15))
        XCTAssertFalse(text(containing: "联网要订阅").exists, "已经订着的不显示")
        shot("D-02-同意卡-订阅中")
    }

    // MARK: - E 路：设置里「再看一遍」（S4 收尾 · RULINGS F10-75）

    /// 自检屏 `sub-guide-replay`（稿图没画这一种）：设置里「再看一遍」走到第 4 步、没订阅 —— 钮写「看完了」，点了回设置、不出订阅页。
    @MainActor
    func testReplayFromSettingsEndsWithAllDoneBackInSettings() throws {
        launch(screen: "sub-guide-replay")
        let done = button(containing: "看完了")
        XCTAssertTrue(done.waitForExistence(timeout: 15), "设置里「再看一遍」的那一趟，56 的钮应写「看完了」")
        XCTAssertFalse(button(containing: "下一步 · 掌柜联网").exists, "重看不出订阅页")
        shot("E-01-重看第四步")
        done.tap()
        XCTAssertTrue(text(containing: "新手引导 · 再看一遍").waitForExistence(timeout: 10), "点「看完了」应回到设置")
        XCTAssertFalse(button(containing: "开始订阅").exists, "不经过订阅页")
        XCTAssertFalse(text(containing: "GUIDE").exists, "引导应已走完")
        shot("E-02-回到设置")
    }

    /// 从设置那一行真的点进去，第一步就「跳过」：同一个意思，回设置（稿图没写这一种，S4-NOTES 记着）。
    @MainActor
    func testSkippingAReplayFromSettingsReturnsToSettings() throws {
        launch(screen: "16b-settings-more")
        let replay = text(containing: "新手引导 · 再看一遍")
        XCTAssertTrue(replay.waitForExistence(timeout: 15), "16b 应有「新手引导 · 再看一遍」那一行")
        replay.tap()
        let skip = button(containing: "跳过")
        XCTAssertTrue(skip.waitForExistence(timeout: 10), "点了应进引导第一步")
        shot("E-03-重看第一步")
        skip.tap()
        XCTAssertTrue(text(containing: "新手引导 · 再看一遍").waitForExistence(timeout: 10), "重看时点「跳过」应回到设置")
        XCTAssertFalse(button(containing: "开始订阅").exists, "不经过订阅页")
        XCTAssertFalse(text(containing: "GUIDE").exists, "引导应已走完")
        shot("E-04-跳过回设置")
    }

    // MARK: - 小工具

    /// `consent: true` = 启动就是「点过联网同意」（`-v7Consent granted`，调试构建专用）；默认不给 = 夹具从「没问过」开始。
    @MainActor
    private func launch(screen: String, sub: String = "never", script: String? = nil, consent: Bool = false) {
        XCUIDevice.shared.appearance = .dark
        app = XCUIApplication()
        app.launchArguments = ["-v7Fixture", "mockup", "-v7Screen", screen, "-v7Lang", "zh", "-v7Theme", "dark",
                               "-v7Now", "2026-11-24T09:41:00", "-v7Sub", sub]
        if let script { app.launchArguments += ["-v7SubScript", script] }
        if consent { app.launchArguments += ["-v7Consent", "granted"] }
        app.launch()
        app.waitForWindowToFillScreen()   // 等系统启动放大动画落完再往下走（UITestSettle.swift）
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "App 30 秒没到前台")
    }

    /// 每 0.2 秒看一次，条件成立就回 true；到时间还不成立回 false。
    @MainActor
    private func waitUntil(_ seconds: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return condition()
    }

    /// 大小写不敏感（这台 Mac 开着 Accessibility Inspector 时，一些钮的读屏标签会变成全大写）。
    @MainActor
    private func button(containing label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", label)).firstMatch
    }

    @MainActor
    private func text(containing label: String) -> XCUIElement {
        // 不限元素类型：钮里面的字并进了钮的标签，`staticTexts` 里找不到。
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", label)).firstMatch
    }

    /// 同意卡摆在会话流里，钮可能在掌柜条后面：点不到就往上滑几下（XCUITest 不会替 SwiftUI 的 ScrollView 自动滚），再点。
    @MainActor
    private func tapRevealing(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "要点的东西没出现：\(element)")
        var tries = 0
        while !element.isHittable && tries < 6 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -250)))
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            tries += 1
        }
        element.tap()
    }

    @MainActor
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
