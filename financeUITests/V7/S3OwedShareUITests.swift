//
//  S3OwedShareUITests.swift
//  financeUITests · v7 第三轮 · 单元 S3：别人付的那一面 —— 两层弹层的接线冒烟（稿图 115–121）
//
//  单测钉的是模型和引擎；这里真点一遍，看页上的行、两层、打出来的小票接没接上：
//  · A：115 进店页 → 点 PAID 开「谁付的」→ 换成小王 → 点 AA 开「一共多少、几个人」→ 填一共 90（2 人，平分 £45 和我说的 £24 对不上，
//       留我说的）→「补上」页面变成带 AA 行的样子 →「记上」→ 打出两段的小票（LOGGED · 钱还没出去）→ 点欠条那一行 → 小王那张欠条的弹层。
//  · B：119 小票页 → PAID〔换人〕→ 小王 → IOU 行跟着变 → AA〔改〕→ 3 个人 → AMOUNT / AA / IOU 三行都变成 £32 → 「撤销」回到 £24。
//  · C（第三轮 S5 加，RULINGS F9-64）：115 记上 → 两段的小票 → 点第一段进这张的小票页 → AMOUNT〔改〕开 60 → 打 23 →
//       单子印欠条跟着变 →「就 £23.00」→ AMOUNT / IOU 两行都变成 £23 →「撤销」回到 £24。
//  从稿图屏起（夹具库，`-v7Fixture mockup -v7Screen <id>`），不联网、不碰模型。跑法：
//    bash scripts/v7/test.sh financeUITests/S3OwedShareUITests
//  ⚠️ 弹层里「几个人」那排贴纸是 2–6，数字键盘也有 2–6：一共用 9、0 两个键（贴纸里没有）；点人数贴纸取同名按钮里的第一颗（贴纸在键盘前面），
//     点完看钮上的字对不对（点到键盘上去了钮上的字会不一样）。
//

import XCTest

final class S3OwedShareUITests: XCTestCase {

    static let pinnedNow = "2026-11-24T09:41:00"
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - A：进店页上换人、补一共和人数、记上

    @MainActor
    func testA_ShopPageSheetsThenTwoPartReceipt() throws {
        launch(screen: "115-aa-share-only")
        XCTAssertTrue(waitText("补上一共多少、几个人（可不写）", 10), "115：AA 那一行应空着、印灰字")

        // 116：点 PAID → 谁付的 → 小王。
        tap(button(containing: "小李付的 · 不是我"))
        XCTAssertTrue(waitText("谁付的？", 5), "点 PAID 应开「谁付的」")
        shot("A-01-谁付的")
        tap(button(containing: "你已经欠小王"))
        XCTAssertTrue(waitText("我欠小李 £24 → 我欠小王 £24", 3), "单子应印欠条会换到谁名下")
        tap(button(containing: "小王付的"))
        XCTAssertTrue(waitText("小王付的 · 不是我", 5), "按了之后 PAID 一行应换成小王")
        XCTAssertTrue(waitText("我欠小王 £24", 3), "MINE 一行应跟着换成小王")
        XCTAssertFalse(waitText("谁付的？", 1), "弹层应收起")

        // 117 / 118：点 AA → 一共 90、2 个人：平分 £45 和我说的 £24 对不上，默认留我说的。
        tap(button(containing: "补上一共多少"))
        XCTAssertTrue(waitText("一共多少、几个人？", 5), "点 AA 应开「一共多少、几个人」")
        tap(app.buttons["9"].firstMatch)
        tap(app.buttons["0"].firstMatch)
        XCTAssertTrue(waitText("对不上 · 用哪个", 3), "平分和我说的不一样时应多一排「对不上 · 用哪个」")
        XCTAssertTrue(waitText("£90 ÷ 2 = £45.00 · 你说的是 £24", 3), "单子应把平分算出来的数印出来")
        shot("A-02-对不上")
        tap(button(containing: "补上 · 我的那份 £24"))
        XCTAssertTrue(waitText("2 人 · 自定", 5), "补上之后页面应多出 AA 那一行（留我说的 = 自定）")
        XCTAssertTrue(waitText("我的 £24 · 我欠小王 £24", 3), "MINE 应是 97 的写法")
        shot("A-03-补上之后")

        // 记上 → 113。
        tap(button(containing: "记上 →"))
        XCTAssertTrue(waitText("LOGGED · 钱还没出去", 10), "别人付的应打两段的小票，底下不印 PAID")
        XCTAssertTrue(waitText("一共 £90，小王付的", 3), "第一段小字应交代一共多少、谁付的")
        XCTAssertTrue(waitText("我欠小王 · 还没还", 3), "第二段应是欠条那一行")
        XCTAssertTrue(waitText("两行是同一笔 £24", 3))
        shot("A-04-两段小票")

        // 点欠条那一行 → 那张欠条的弹层（96）。
        tap(button(containing: "欠条 ×1"))
        XCTAssertTrue(waitText("你欠小王 £24.00", 10), "点欠条那一行应进那张欠条的弹层")
        shot("A-05-欠条弹层")
    }

    // MARK: - B：记上之后在小票页上换人、改怎么分、撤销

    @MainActor
    func testB_ReceiptPageChangePayerAndSplit() throws {
        launch(screen: "119-entry-aa-other")
        XCTAssertTrue(waitText("£24.00 · 我的那份", 10), "119：AMOUNT 应写「£24.00 · 我的那份」")
        XCTAssertTrue(waitText("我欠小李 £24 · 还没还", 3), "119：应有 IOU 一行")

        // 120：换人。
        tap(button(containing: "小李付的 · 不是我"))
        XCTAssertTrue(waitText("已经记上了：小李付的", 5), "PAID 的「换人」应开「谁付的」（记上之后）")
        tap(button(containing: "你已经欠小王"))
        XCTAssertTrue(waitText("多一条「换了谁付的」· 能撤销", 3))
        shot("B-01-谁付的")
        tap(button(containing: "小王付的"))
        XCTAssertTrue(waitText("我欠小王 £24 · 还没还", 5), "欠条应换到小王名下")
        XCTAssertTrue(waitText("小王付的 · 不是我", 3))
        XCTAssertTrue(waitText("一共 £96，小王付的", 3), "顶上小票的小字应跟着换")

        // 121：4 个人改成 3 个人。
        tap(button(containing: "4 人 · 平分 · 一共 £96"))
        XCTAssertTrue(waitText("怎么分的？", 5), "AA 的「改」应开「怎么分的」")
        tap(app.buttons["3"].firstMatch)
        XCTAssertTrue(button(containing: "改成 3 人 · 我的 £32").waitForExistence(timeout: 3), "点的应是人数那颗「3」，钮上写改成什么")
        shot("B-02-怎么分的")
        tap(button(containing: "改成 3 人 · 我的 £32"))
        XCTAssertTrue(waitText("£32.00 · 我的那份", 5), "店里那张应改成 £32")
        XCTAssertTrue(waitText("3 人 · 平分 · 一共 £96", 3))
        XCTAssertTrue(waitText("我欠小王 £32 · 还没还", 3), "欠条应跟着改成 £32")
        shot("B-03-改成三人")

        // 「撤销」撤最近那一条（改怎么分）：两行一起回到 £24。
        tap(button(containing: "撤销"))
        XCTAssertTrue(waitText("£24.00 · 我的那份", 5), "撤销之后店里那张回到 £24")
        XCTAssertTrue(waitText("我欠小王 £24 · 还没还", 3), "欠条一起回到 £24（换的人不动：那是更早的一条）")
        XCTAssertTrue(waitText("4 人 · 平分 · 一共 £96", 3))
    }

    // MARK: - C：只知道我的那份，记上之后在小票页上改金额（60）—— 欠条跟着改成同一个数（第三轮 S5 · RULINGS F9-64）

    @MainActor
    func testC_ShareOnlyAmountEditMovesTheIOUToo() throws {
        launch(screen: "115-aa-share-only")
        tap(button(containing: "记上 →"))
        XCTAssertTrue(waitText("LOGGED · 钱还没出去", 10), "记上之后应打两段的小票")
        tap(button(containing: "我的那份"))                                    // 第一段 → 这张小票的页
        XCTAssertTrue(waitText("£24.00 · 我的那份", 10), "小票页 AMOUNT 应写「£24.00 · 我的那份」")
        XCTAssertTrue(waitText("我欠小李 £24 · 还没还", 3), "小票页应有 IOU 一行")

        // 没写一共的：AMOUNT 的「改」开 60，单子照 121 的句式印两样怎么变。
        tap(button(containing: "£24.00 · 我的那份"))
        XCTAssertTrue(waitText("改金额 · ", 5), "没写一共的应开改金额层（60）")
        tap(app.buttons["2"].firstMatch)
        tap(app.buttons["3"].firstMatch)
        XCTAssertTrue(waitText("我欠小李 £24 → £23", 3), "60 上的单子应印欠条跟着变")
        XCTAssertTrue(waitText("£24 → £23 · 账本", 3), "…和店里这张跟着变")
        shot("C-01-改金额层")
        tap(button(containing: "就 £23.00"))
        XCTAssertTrue(waitText("£23.00 · 我的那份", 5), "店里那张应改成 £23")
        XCTAssertTrue(waitText("我欠小李 £23 · 还没还", 3), "欠条应跟着改成 £23")
        shot("C-02-改完")

        // 「撤销」撤的就是这一条：两样一起回到 £24。
        tap(button(containing: "撤销"))
        XCTAssertTrue(waitText("£24.00 · 我的那份", 5), "撤销之后店里那张回到 £24")
        XCTAssertTrue(waitText("我欠小李 £24 · 还没还", 3), "欠条一起回到 £24")
    }

    // MARK: - 小件

    @MainActor
    private func launch(screen: String) {
        XCUIDevice.shared.appearance = .dark
        app = XCUIApplication()
        app.launchArguments = ["-v7Fixture", "mockup", "-v7Screen", screen, "-v7Lang", "zh", "-v7Theme", "dark",
                               "-v7Now", Self.pinnedNow]
        app.launch()
        app.waitForWindowToFillScreen()   // 等系统启动放大动画落完再往下走（UITestSettle.swift）
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "App 30 秒没到前台")
        pause(3)
    }

    @MainActor
    private func waitText(_ text: String, _ timeout: TimeInterval) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
            .waitForExistence(timeout: timeout)
    }

    @MainActor
    private func button(containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor
    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "要点的东西没出现：\(element)", file: file, line: line)
        element.tap()
        pause(1)
    }

    @MainActor
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func pause(_ seconds: TimeInterval) {
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "等 \(seconds) 秒")], timeout: seconds)
    }
}
