//
//  V7SmokeUITests.swift
//  financeUITests
//
//  P0-A：1.0 的 UI 测试全部删除（用户决策 #21）。这里只放一条冒烟，免得 target 空着：
//  App 能启动到前台就算过。逐屏实拍夹具由 Q 组写在 financeUITests/V7/ 下。
//

import XCTest

final class V7SmokeUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunches() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
    }
}
