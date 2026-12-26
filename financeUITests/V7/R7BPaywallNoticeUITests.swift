//
//  R7BPaywallNoticeUITests.swift
//  financeUITests · v7 R7B 返工 —— 订阅页出纸条的那一刻，页面不再自动滚到底：顶条（「恢复购买」、146 / 111 左上的「‹ 掌柜」）要一直点得到
//
//  毛病（R7B 带出来的）：订阅页出纸条（没订成 / 等批准 / 连不上 / 恢复没找到）时，`PaywallScaffold` 原来照 S2a 的写法把页面滚到底；
//  R7B 多了一段说明、末尾又多留 18，页面比原来高，滚到底时顶条整个滑进状态栏底下，点了等于点状态栏
//  （`S2APaywallUITests.testNoticesAboveTheButton` 两趟红在「点恢复购买之后等不到 NOT FOUND」）。
//  新稿 102 画的是停在顶上、底下的链接从纸条后面滑过去，所以改成纸条出来不自动滚；这里钉住三件事（单测钉不住滚动）：
//  1. 每一种会出纸条的状态下「恢复购买」都点得到、而且点了真的会去恢复：frame 在纸条出来前后不变（±1pt，页面没被挪走），再点它，看得到恢复的结果
//     （脚本给的结果和当前那张纸条不一样，才看得出来是不是真的点到了）。
//     没订成（purchase=failed）→ 恢复时连不上（restore=offline）；等批准（purchase=pending）→ 恢复没找到（restore=notfound）；
//     买的时候连不上（purchase=offline）→ 恢复没找到；价钱没取到（`-v7Sub offline`，一进来就带着 OFFLINE 纸条）→ 恢复没找到；
//     稿图屏 102 自带的那张 NOT DONE → 恢复没找到；兑码时连不上（redeem=offline，从「有优惠码？」触发）→ 恢复没找到。
//  2. 146（从掌柜进来的）、111（回来的人）左上的返回钮在出纸条之后照样点得到：frame 不变，点了真的离开订阅页（标题和钮都不在了、回到掌柜页）。
//  3. 底下那一行「有优惠码？ · 使用条款 · 隐私政策」出纸条之后往上滑得到、点得到：三个都 `isHittable`，底边在纸条的顶边之上（没被纸条盖住），
//     也在纸条上面那截 18pt 渐变之上（渐变画在钮那一栏上沿外面，内容最后留的那一截就是为它留的）；「有优惠码？」配 `redeem=offline` 真点一下，
//     看得到 OFFLINE 那张纸条。条款和隐私点了会跳出 App（开网页），不真点。
//  启动写法同 `S2APaywallUITests.launch`（`-v7Fixture mockup -v7Screen … -v7Sub … -v7SubScript …`；DEBUG 构建才认）：⛔ 不碰 StoreKit、不碰任何账号。
//  下一版 · 订阅前先出同意卡（POST-1.0 1.8）：夹具启动时联网同意是「没问过」，在订阅页点「开始订阅」/「有优惠码？」会先出同意卡。这个类测的是纸条出来之后的版式、
//  不是同意，所以每一趟都带 `-v7Consent granted`（调试构建专用：启动就是「点过同意」，购买 / 兑码照旧直接办）。没点过同意那一条整路在 `S2APaywallUITests` B 路。
//  每一步截图存成附件（keepAlways）。跑法：`bash scripts/v7/test.sh financeUITests/R7BPaywallNoticeUITests`
//

import XCTest

final class R7BPaywallNoticeUITests: XCTestCase {

    var app: XCUIApplication!

    // 纸条正文里能分辨「是哪一张」的那一截（订阅页纸条 `PaywallCopy.notice`）。
    private let notDone = "NOT DONE · 没订成 · 这次没扣钱"
    private let waiting = "WAITING · 等批准 · 还没扣钱"
    private let notFound = "NOT FOUND · 这个 Apple 账户下没有订阅"
    private let offlinePurchase = "这次没订成，也没扣钱"
    private let offlineRestore = "这次没查成"
    private let offlineRedeem = "兑换的弹层没开成"
    private let offlineCatalog = "连上网就能看到价钱"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    // MARK: - 1 · 「恢复购买」在每一种纸条下都点得到

    /// 没订成（NOT DONE）→ 点恢复购买 → 这一趟恢复时连不上（OFFLINE · 恢复）：两张纸条一张换一张，「恢复购买」一直在原地。
    @MainActor
    func testRestoreWorksUnderNotDoneThenRestoreOffline() throws {
        launch(screen: "99-paywall", script: "purchase=failed,restore=offline")
        let subscribe = button(containing: "开始订阅 · £2.99 / 月")
        XCTAssertTrue(subscribe.waitForExistence(timeout: 15))
        let ref = button(containing: "恢复购买").frameOnceStable()
        shot("1a-01-没出纸条")
        subscribe.tap()
        XCTAssertTrue(text(containing: notDone).waitForExistence(timeout: 10), "purchase=failed：应出 NOT DONE 纸条")
        settle()
        shot("1a-02-没订成")
        tapRestore(ref: ref, state: "没订成", expecting: offlineRestore)
        XCTAssertFalse(text(containing: notDone).exists, "恢复的结果（连不上）应把 NOT DONE 换掉")
        shot("1a-03-恢复时连不上")
        assertRestoreStillAt(ref, state: "恢复时连不上")
    }

    /// 等批准（WAITING）→ 恢复没找到（NOT FOUND）。
    @MainActor
    func testRestoreWorksUnderWaitingThenNotFound() throws {
        launch(screen: "99-paywall", script: "purchase=pending,restore=notfound")
        let subscribe = button(containing: "开始订阅 · £2.99 / 月")
        XCTAssertTrue(subscribe.waitForExistence(timeout: 15))
        let ref = button(containing: "恢复购买").frameOnceStable()
        subscribe.tap()
        XCTAssertTrue(text(containing: waiting).waitForExistence(timeout: 10), "purchase=pending：应出 WAITING 纸条")
        settle()
        shot("1b-01-等批准")
        tapRestore(ref: ref, state: "等批准", expecting: notFound)
        XCTAssertFalse(text(containing: waiting).exists, "恢复的结果（没找到）应把 WAITING 换掉")
        shot("1b-02-没找到")
        assertRestoreStillAt(ref, state: "恢复没找到")
    }

    /// 买的时候连不上（OFFLINE · 购买）→ 恢复没找到（NOT FOUND）。
    @MainActor
    func testRestoreWorksUnderOfflinePurchaseThenNotFound() throws {
        launch(screen: "99-paywall", script: "purchase=offline,restore=notfound")
        let subscribe = button(containing: "开始订阅 · £2.99 / 月")
        XCTAssertTrue(subscribe.waitForExistence(timeout: 15))
        let ref = button(containing: "恢复购买").frameOnceStable()
        subscribe.tap()
        XCTAssertTrue(text(containing: offlinePurchase).waitForExistence(timeout: 10), "purchase=offline：应出 OFFLINE（买的时候）纸条")
        settle()
        shot("1c-01-买的时候连不上")
        tapRestore(ref: ref, state: "买的时候连不上", expecting: notFound)
        XCTAssertFalse(text(containing: offlinePurchase).exists)
        shot("1c-02-没找到")
    }

    /// 一进来就带着纸条的两种：稿图屏 102 自带的 NOT DONE、价钱没取到的 OFFLINE。「恢复购买」的位置 = 没有纸条的 99 上那个位置。
    @MainActor
    func testRestoreWorksWhenThePageStartsWithANotice() throws {
        // 参照：没有纸条的 99。
        launch(screen: "99-paywall")
        XCTAssertTrue(button(containing: "开始订阅 · £2.99 / 月").waitForExistence(timeout: 15))
        let ref = button(containing: "恢复购买").frameOnceStable()
        XCTAssertFalse(ref.isEmpty)
        app.terminate()

        // 稿图屏 102：自带 NOT DONE 纸条。
        launch(screen: "102-pay-fail")
        XCTAssertTrue(text(containing: notDone).waitForExistence(timeout: 15), "102 应自带 NOT DONE 纸条")
        settle()
        shot("1d-01-102")
        tapRestore(ref: ref, state: "稿图屏 102", expecting: notFound)
        XCTAssertFalse(text(containing: notDone).exists, "恢复的结果应把 102 自带的纸条换掉")
        shot("1d-02-102-点了恢复")
        app.terminate()

        // 价钱没取到：大数「—」、OFFLINE 纸条（连上网就能看到价钱）。
        launch(screen: "99-paywall", sub: "offline")
        XCTAssertTrue(text(containing: offlineCatalog).waitForExistence(timeout: 15), "价钱没取到：应出 OFFLINE 纸条")
        settle()
        shot("1d-03-价钱没取到")
        tapRestore(ref: ref, state: "价钱没取到", expecting: notFound)
        XCTAssertFalse(text(containing: offlineCatalog).exists, "恢复的结果应把价钱那张 OFFLINE 换掉")
        shot("1d-04-没找到")
    }

    // MARK: - 3 · 底下那一行滑得到、点得到（连同「兑码时连不上」）

    /// 出纸条之后往上滑：「有优惠码？」「使用条款」「隐私政策」三个都点得到、底边在纸条（和它上沿 18pt 渐变）之上；
    /// 「有优惠码？」配 redeem=offline 真点一下 → OFFLINE（兑换）；滑回顶上，「恢复购买」原地不动、点了出 NOT FOUND。
    @MainActor
    func testLinksSlideAboveTheNoticeAndRedeemOfflineLeavesRestoreUsable() throws {
        launch(screen: "99-paywall", script: "purchase=failed,redeem=offline,restore=notfound")
        let subscribe = button(containing: "开始订阅 · £2.99 / 月")
        XCTAssertTrue(subscribe.waitForExistence(timeout: 15))
        let ref = button(containing: "恢复购买").frameOnceStable()
        subscribe.tap()
        let notice = text(containing: notDone)
        XCTAssertTrue(notice.waitForExistence(timeout: 10))
        settle()

        let redeem = button(containing: "有优惠码？")
        let terms = button(containing: "使用条款")
        let privacy = button(containing: "隐私政策")
        // 往上滑到底（最多 8 下；够不着就是页面没得滚 / 链接被盖住）。
        let reached = swipeUpUntil(8) { privacy.exists && privacy.isHittable }
        // 再多滑两下，确保到底了（到底之后再滑不会再动）。
        scrollUp()
        scrollUp()
        settle()
        shot("3-01-滑到底")
        XCTAssertTrue(reached, "出纸条之后往上滑，「隐私政策」应该够得着")
        let noticeTop = notice.frame.minY
        // 纸条上面是钮那一栏的 6pt 页底色，再上面是 18pt 渐变（`PaywallDock.padding(.top, 6)` / `fadeHeight`）。
        let fadeTop = noticeTop - 6 - 18
        var report = "纸条顶 \(noticeTop)；渐变顶 \(fadeTop)"
        for (name, link) in [("有优惠码？", redeem), ("使用条款", terms), ("隐私政策", privacy)] {
            XCTAssertTrue(link.exists, "\(name) 应在页面上")
            XCTAssertTrue(link.isHittable, "\(name) 应点得到")
            // 链接的 AX frame 是 44pt 高的触区（`stTouchTarget`），中线就是那一行字的中线；字的行盒高 16（mono 10 × 1.6），字的底边 = 中线 + 8。
            let textBottom = link.frame.midY + 8
            report += "；\(name) 触区底 \(link.frame.maxY) 字的底 \(textBottom)"
            XCTAssertLessThanOrEqual(link.frame.maxY, noticeTop + 1, "\(name) 的触区底边（\(link.frame.maxY)）应在纸条的顶边（\(noticeTop)）之上")
            XCTAssertLessThanOrEqual(textBottom, fadeTop + 2, "\(name) 字的底边（\(textBottom)）应在渐变的顶边（\(fadeTop)）之上：滚到底时最后一行不被淡掉")
        }
        add(XCTAttachment(string: report))

        // 「有优惠码？」真点一下：redeem=offline → OFFLINE（兑换）。
        redeem.tap()
        XCTAssertTrue(text(containing: offlineRedeem).waitForExistence(timeout: 10), "redeem=offline：点「有优惠码？」应出 OFFLINE（兑换）纸条")
        XCTAssertFalse(text(containing: notDone).exists, "兑换的结果应把 NOT DONE 换掉")
        settle()
        shot("3-02-兑码连不上")

        // 滑回顶上：「恢复购买」原地不动，点了真的去恢复。
        scrollDown()
        scrollDown()
        scrollDown()
        settle()
        tapRestore(ref: ref, state: "兑码时连不上", expecting: notFound)
        XCTAssertFalse(text(containing: offlineRedeem).exists)
        shot("3-03-没找到")
    }

    // MARK: - 2 · 146 / 111 左上的返回钮

    /// 146：从掌柜进来的订阅页（88 同意卡「好，可以」之后）：左上「‹ 掌柜」。没订成之后照样点得到，点了回掌柜页。
    @MainActor
    func testBackButtonOf146StaysReachableUnderANotice() throws {
        launch(screen: "146-paywall-from-keeper", script: "purchase=failed")
        let subscribe = button(containing: "开始订阅 · £2.99 / 月")
        XCTAssertTrue(subscribe.waitForExistence(timeout: 15), "146 应是订阅页（没订过）")
        XCTAssertTrue(text(containing: "让掌柜联网，先用一个月").exists)
        let back = button(containing: "掌柜")
        XCTAssertTrue(back.waitForExistence(timeout: 5), "146 左上应有「‹ 掌柜」")
        let ref = back.frameOnceStable()
        shot("2a-01-146")
        subscribe.tap()
        XCTAssertTrue(text(containing: notDone).waitForExistence(timeout: 10))
        settle()
        shot("2a-02-146-没订成")
        assertSameFrame(back.frame, ref, "146 出纸条之后左上「‹ 掌柜」的 frame（页面没被挪走）")
        XCTAssertTrue(back.isHittable, "146 出纸条之后返回钮应点得到")
        back.tap()
        assertLeftThePaywall(title: "让掌柜联网，先用一个月", state: "146")
        shot("2a-03-146-回掌柜")
    }

    /// 111：回来的人（12.01 到期，12.03 回来）：左上「‹ 掌柜」，钮「续上 · £2.99 / 月」。没订成之后照样点得到，点了回掌柜页。
    @MainActor
    func testBackButtonOf111StaysReachableUnderANotice() throws {
        launch(screen: "111-paywall-back", sub: "expired", script: "purchase=failed")
        let resubscribe = button(containing: "续上 · £2.99 / 月")
        XCTAssertTrue(resubscribe.waitForExistence(timeout: 15), "111 应是订阅页（到期了的人）")
        XCTAssertTrue(text(containing: "续上，掌柜接着联网").exists)
        let back = button(containing: "掌柜")
        XCTAssertTrue(back.waitForExistence(timeout: 5), "111 左上应有「‹ 掌柜」")
        // 参照值要等系统的启动放大动画落完再量（门里撞过一次：量在窗口还是 1/3 大的时候，参照 (5.3, 18.7, 18.9, 14.7)，落定后是 (16, 56, 56.7, 44)）。
        let ref = back.frameOnceStable()
        shot("2b-01-111")
        resubscribe.tap()
        XCTAssertTrue(text(containing: notDone).waitForExistence(timeout: 10))
        settle()
        shot("2b-02-111-没订成")
        assertSameFrame(back.frame, ref, "111 出纸条之后左上「‹ 掌柜」的 frame（页面没被挪走）")
        XCTAssertTrue(back.isHittable, "111 出纸条之后返回钮应点得到")
        back.tap()
        assertLeftThePaywall(title: "续上，掌柜接着联网", state: "111")
        shot("2b-03-111-回掌柜")
    }

    // MARK: - 断言小工具

    /// 点「恢复购买」之前：它还在、frame 和参照一样（±1pt）、点得到；点了之后看得到 `marker` 那张纸条（恢复真的去办了）。
    @MainActor
    private func tapRestore(ref: CGRect, state: String, expecting marker: String,
                            file: StaticString = #filePath, line: UInt = #line) {
        let restore = button(containing: "恢复购买")
        XCTAssertTrue(restore.exists, "\(state)：「恢复购买」应还在页面上", file: file, line: line)
        assertSameFrame(restore.frame, ref, "\(state)：「恢复购买」的 frame（页面没被挪走）", file: file, line: line)
        XCTAssertTrue(restore.isHittable, "\(state)：「恢复购买」应点得到", file: file, line: line)
        restore.tap()
        XCTAssertTrue(text(containing: marker).waitForExistence(timeout: 10),
                      "\(state)：点了「恢复购买」之后应出现「\(marker)」（恢复真的去办了）", file: file, line: line)
    }

    @MainActor
    private func assertRestoreStillAt(_ ref: CGRect, state: String, file: StaticString = #filePath, line: UInt = #line) {
        let restore = button(containing: "恢复购买")
        assertSameFrame(restore.frame, ref, "\(state)：「恢复购买」的 frame", file: file, line: line)
        XCTAssertTrue(restore.isHittable, "\(state)：「恢复购买」应点得到", file: file, line: line)
    }

    private func assertSameFrame(_ a: CGRect, _ b: CGRect, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        let note = "\(what)：现在 \(a)，参照 \(b)"
        XCTAssertEqual(a.minX, b.minX, accuracy: 1, note, file: file, line: line)
        XCTAssertEqual(a.minY, b.minY, accuracy: 1, note, file: file, line: line)
        XCTAssertEqual(a.width, b.width, accuracy: 1, note, file: file, line: line)
        XCTAssertEqual(a.height, b.height, accuracy: 1, note, file: file, line: line)
    }

    /// 点了返回钮之后：订阅页的标题和钮都不在了，回到掌柜页（掌柜条在）。
    @MainActor
    private func assertLeftThePaywall(title: String, state: String, file: StaticString = #filePath, line: UInt = #line) {
        let gone = waitUntil(8) { !self.text(containing: title).exists && !self.button(containing: "恢复购买").exists }
        XCTAssertTrue(gone, "\(state)：点了返回钮应离开订阅页（标题「\(title)」和「恢复购买」都不该还在）", file: file, line: line)
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 10), "\(state)：离开订阅页之后应回到掌柜页（掌柜条在）", file: file, line: line)
    }

    // MARK: - 小工具

    @MainActor
    private func launch(screen: String, sub: String = "never", script: String? = nil) {
        XCUIDevice.shared.appearance = .dark
        app = XCUIApplication()
        app.launchArguments = ["-v7Fixture", "mockup", "-v7Screen", screen, "-v7Lang", "zh", "-v7Theme", "dark",
                               "-v7Now", "2026-11-24T09:41:00", "-v7Sub", sub, "-v7Consent", "granted"]
        if let script { app.launchArguments += ["-v7SubScript", script] }
        app.launch()
        app.waitForWindowToFillScreen()   // 等系统启动放大动画落完再往下走（UITestSettle.swift）
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "App 30 秒没到前台")
    }

    /// 让一轮排版和动画落地（纸条出来 / 换掉之后再量 frame）。
    @MainActor
    private func settle(_ seconds: TimeInterval = 0.8) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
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

    /// 往上滑一下（页面往上走）。从屏幕偏上的地方起手（钮那一栏在底下，别从钮上起手）。
    @MainActor
    private func scrollUp() {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0.2)
        settle(0.5)
    }

    /// 往下滑一下（页面往下走，回顶上）。
    @MainActor
    private func scrollDown() {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0.2)
        settle(0.5)
    }

    @MainActor
    private func swipeUpUntil(_ times: Int, _ condition: () -> Bool) -> Bool {
        for _ in 0..<times {
            if condition() { return true }
            scrollUp()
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

    @MainActor
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
