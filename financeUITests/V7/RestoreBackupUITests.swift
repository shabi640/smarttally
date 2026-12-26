//
//  RestoreBackupUITests.swift
//  financeUITests · v7 设置 › 账本 › 「从备份恢复」（POST-1.0 4.1 的过渡版）在真的 App 里点一遍
//
//  逻辑和字由单测钉（`RestoreBackupTests`）；这里只验最简单的一条：设置滚到「账本」那一节 →「从备份恢复」→ 进得去、看得见「选一个备份文件」→ 返回回到设置。
//  ⛔ 不真的选文件（系统文件选择器在模拟器里不好点，也不该点）。
//  启动同 `S2BSubscriptionUITests`：`-v7Fixture mockup -v7Screen 16b-settings-more -v7Lang zh -v7Theme dark -v7Now 2026-11-24T09:41:00`
//  （16b = 设置页往下翻到列表最底下；账本没有降级，所以只会有「选一个备份文件」，手机上有没有自动备份文件都不影响这一条断言）。
//  跑法（只跑这一个类）：`bash scripts/v7/test.sh financeUITests/RestoreBackupUITests`
//

import XCTest

final class RestoreBackupUITests: XCTestCase {

    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    // MARK: - 设置 › 账本 › 从备份恢复 → 进去 → 返回

    @MainActor
    func testSettingsRestoreRowOpensThePageAndBack() throws {
        launch(screen: "16b-settings-more")
        XCTAssertTrue(wait("导出 / 备份"), "设置页往下翻之后应看得见「账本」那一节的「导出 / 备份」")
        let row = any("从备份恢复")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "「导出 / 备份」下面应有「从备份恢复」那一行")
        shot("RB-01-设置里的那一行")
        tapRevealing(row)
        XCTAssertTrue(wait("选一个备份文件"), "点了应进恢复页，看得见「选一个备份文件」")
        shot("RB-02-恢复页")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "设置")).firstMatch.tap()
        XCTAssertTrue(wait("账本设置"), "返回钮应回到设置")
    }

    // MARK: - 小工具

    @MainActor
    private func launch(screen: String, extra: [String] = []) {
        XCUIDevice.shared.appearance = .dark
        app = XCUIApplication()
        app.launchArguments = ["-v7Fixture", "mockup", "-v7Screen", screen, "-v7Lang", "zh", "-v7Theme", "dark",
                               "-v7Now", "2026-11-24T09:41:00"] + extra
        app.launch()
        app.waitForWindowToFillScreen()   // 等系统启动放大动画落完再往下走（UITestSettle.swift）
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "App 30 秒没到前台")
        // prepare 在壳出现之后才跑：等 3 秒再找字。
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "等这一屏摆好")], timeout: 3)
        XCTAssertEqual(app.state, .runningForeground, "App 起来之后不在前台了（闪退？）")
    }

    /// 点不到（被掌柜条 / 底下的东西挡着）就往上滑几下（XCUITest 不会替 SwiftUI 的 ScrollView 自动滚），再点。
    @MainActor
    private func tapRevealing(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "要点的东西没出现：\(element)")
        var tries = 0
        while !element.isHittable && tries < 6 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -250)))
            _ = XCTWaiter.wait(for: [XCTestExpectation(description: "等滚动落地")], timeout: 0.6)
            tries += 1
        }
        element.tap()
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
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
