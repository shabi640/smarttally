//
//  StreetKeeperHintLaunchUITests.swift
//  financeUITests · 冷启动之后，街区设的掌柜条占位字留得住（折叠屏第 ③ 轮 · W135）
//
//  毛病（合并折叠屏支线带出来的、手机上的退步）：`RootComposition` 里手机 / 折叠屏二选一（`RootShellSwitch`）是条件分支，
//  它让壳的第一次 `onAppear` 比 `financeApp` 的 `.task { startUp }` 晚一拍、街区首页冷启动时多挂一份又拆一份；
//  拆掉的那一份的 `onDisappear` 清掉活着那一份设的 `KeeperBridge.placeholderOverride`。
//  隔了三天以上没记账的人冷启动，街区上掌柜条本该写「N 天没开门了，今天记一张？」，变回平常的「跟掌柜说一句：星巴克 32」；
//  `-v7Screen` 的实拍（135 付完款回到掌柜页）同样 —— 屏幕里切频道发生在壳的第一次 `onAppear` 之前，街区没进「去过的频道」被拆掉，占位字清了。
//  单测里把 `RootComposition` 挂进窗口复现不了（那是 App 启动那一帧才有的时序，单测宿主里的窗口是启动之后才挂的），所以在界面测试里钉：
//  ① 冷启动落在街区（钟拨到 12.03，夹具里最后一张小票 11.24 ⇒ 第 9 天）：掌柜条上是「9 天没开门了」。
//  ② 135（钟拨到 11.24、屏里自己拨到 12.03）：切去掌柜频道之后条上仍是「9 天没开门了」（改前就是这句）。
//  启动写法同别的界面测试类（`-v7Fixture mockup -v7Lang zh -v7Now …`；DEBUG 构建才认）。⛔ 不碰 StoreKit、不碰任何账号。
//  跑法：`bash scripts/v7/test.sh financeUITests/StreetKeeperHintLaunchUITests`
//

import XCTest

final class StreetKeeperHintLaunchUITests: XCTestCase {

    var app: XCUIApplication!

    /// 夹具钟 12.03 / 最后一张小票 11.24 ⇒ 第 9 天（`StreetCopy.idleHint`）。
    private let idleHint = "9 天没开门了，今天记一张？"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    // MARK: - ① 冷启动落在街区

    @MainActor
    func testIdleHintSurvivesColdLaunchOnTheStreet() throws {
        launch(now: "2026-12-03T09:41:00", screen: nil)
        expectIdleHint("冷启动落在街区：掌柜条应写「\(idleHint)」，不能被冷启动时多挂又拆掉的那份街区首页清成平常的占位字")
    }

    // MARK: - ② 135 付完款回到掌柜页

    @MainActor
    func testIdleHintSurvivesTheScreenThatLeavesTheStreetBeforeTheShellAppears() throws {
        launch(now: "2026-11-24T09:41:00", screen: "135-pay-done-back")
        expectIdleHint("135：屏里切去掌柜频道之后掌柜条应仍写「\(idleHint)」（改前的行为）")
    }

    // MARK: - 小件

    @MainActor
    private func launch(now: String, screen: String?) {
        XCUIDevice.shared.appearance = .light
        app = XCUIApplication()
        var args = ["-v7Fixture", "mockup", "-v7Lang", "zh", "-v7Theme", "light", "-v7Now", now]
        if let screen { args += ["-v7Screen", screen] }
        app.launchArguments = args
        app.launch()
        app.waitForWindowToFillScreen()   // 等系统启动放大动画落完再往下走（UITestSettle.swift）
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "App 30 秒没到前台")
    }

    /// 占位字出现之后再等一会儿、再看一遍（被清掉的那一下在挂载后 0.1–0.3 秒），两次都得在。
    @MainActor
    private func expectIdleHint(_ message: String) {
        let hint = app.staticTexts[idleHint]
        XCTAssertTrue(hint.waitForExistence(timeout: 20), message)
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        XCTAssertTrue(app.staticTexts[idleHint].exists, message)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        add(shot)
    }
}
