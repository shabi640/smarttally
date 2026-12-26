//
//  D3aPortalProbeUITests.swift
//  financeUITests · iPhone Duo 适配 D3a 第二段：弹层「转交给壳」探针的界面测试（真点、真打字）
//
//  探针本体在 finance/V7/Debug/DuoPortalProbe*.swift（只在调试构建里，启动参数 `-v7DuoPortal <方式>` 才装）。
//  五种方式各一个测试方法：local / expand / pref / prefInner / env。每个：
//    启动（夹具库 + 01 屏 + 探针）→ 等 `d3a.open.L0`（探针没装上就该红）→ exercise(第 0 层) → 点 `d3a.push` → exercise(第 1 层)。
//  exercise：点「开弹层」→ 等面板的输入框 → 点数字键 4、2 → 读面板读数和页面的 amount / taps → 点输入框打 "ab" → 读页面的 note 和输入框的值
//    → 截图 → 关掉面板、看面板没了。
//
//  ▸ 硬断言（五种方式 × 两层都一样；量过：iPhone 17 Pro、Duo 内屏竖着 / 横着 / 半开，D3a 领班 11-17）
//      面板 5 秒内出来；按 4、2 之后 `d3a.panel.binding` =「绑定 42」、`d3a.panel.observable` =「模型 2」（@Binding / @Observable 转交出去照常刷新）、
//      `d3a.page.amount.L<n>` =「amount=42」、`d3a.page.taps.L<n>` =「taps=2」；打 ab 之后 `d3a.page.note.L<n>` =「note=ab」、输入框的值 =「ab」
//      （输入框连续打字焦点不丢）；`d3a.panel.envCopied` =「环境(带过去) page-L<n>」（把页面整份环境带过去再套上，读得到）；关掉之后面板没了。
//      `d3a.panel.value` =「按值 42」：local / expand / pref / prefInner（这四种每次页面重画面板都重新构造，按值也跟着新）。
//      `d3a.panel.env` =「环境 page-L<n>」：local / expand（面板就在页面里，读得到页面设的环境值）。
//      每条断言读 label / value 之前先 waitForExistence；元素不在就是断言失败（写明哪一种方式哪一层），不直接读 `.label`。
//  ▸ 只记不断言（写进 obs-<方式> 附件）
//      env 的 `d3a.panel.value`：只登记一次时按值捕获的不刷新（量到「按值 」是空的），这是平台行为，不钉进门里。
//      pref / prefInner / env 的 `d3a.panel.env`：面板画在壳的槽里，读不到页面设的环境值（量到 default），也是平台行为。
//      窗口大小、屏上读数、输入框与关闭钮的框、键盘有没有。
//  每条观察（含硬断言那些）写成一行 `D3A <方式> L<层> <项>=<看到的> 期望=<…>`，攒起来作为文本附件（名字 `obs-<方式>`，keepAlways）加进去，同时 print。
//  这个测试平常在共用的 iPhone 17 Pro 上跑；也会用 `V7_SIM_OVERRIDE=<Duo 的 udid>` 在 Duo 那台上跑 ⇒ 里面不写死机型、尺寸、方向。
//  跑法：bash scripts/v7/test.sh financeUITests/D3aPortalProbeUITests
//

import XCTest

final class D3aPortalProbeUITests: XCTestCase {

    static let pinnedNow = "2026-11-24T09:41:00"
    private var app: XCUIApplication!
    private var observations: [String] = []

    override func setUpWithError() throws {
        continueAfterFailure = true      // 一条断言红了不挡后面的观察
    }

    @MainActor func testLocal() throws { try run("local") }
    @MainActor func testExpand() throws { try run("expand") }
    @MainActor func testPref() throws { try run("pref") }
    @MainActor func testPrefInner() throws { try run("prefInner") }
    @MainActor func testEnv() throws { try run("env") }

    // MARK: - 一趟

    @MainActor
    private func run(_ mode: String) throws {
        observations = []
        launch(mode)
        let open0 = element("d3a.open.L0")
        XCTAssertTrue(open0.waitForExistence(timeout: 30), "探针没装上：d3a.open.L0 没出现（-v7DuoPortal \(mode)）")
        note(mode, level: nil, "window", "\(app.windows.firstMatch.frame)", expect: "（只记）")
        note(mode, level: nil, "readout", oneLine(element("d3a.readout").label), expect: "（只记）")

        exercise(mode, level: 0)

        let push = element("d3a.push")
        if push.waitForExistence(timeout: 5) {
            push.tap()
            pause(1)
        } else {
            note(mode, level: 0, "push", "没有 d3a.push", expect: "有")
            XCTFail("D3A \(mode) L0：d3a.push 没出现，进不了第 1 层")
        }
        if element("d3a.open.L1").waitForExistence(timeout: 8) {
            note(mode, level: 1, "readout(进第 1 层后)", oneLine(element("d3a.readout").label), expect: "（只记）")
            exercise(mode, level: 1)
        } else {
            note(mode, level: 1, "进第 1 层", "d3a.open.L1 没出现", expect: "出现")
            XCTFail("D3A \(mode) L1：d3a.open.L1 没出现，没有进到第 1 层")
        }
        finish(mode)
    }

    @MainActor
    private func exercise(_ mode: String, level: Int) {
        let open = element("d3a.open.L\(level)")
        guard open.waitForExistence(timeout: 5) else {
            note(mode, level: level, "开弹层的钮", "没有", expect: "有")
            XCTFail("D3A \(mode) L\(level)：d3a.open.L\(level) 没出现")
            return
        }
        open.tap()
        pause(1)

        // 面板 5 秒内出来
        let field = element("d3a.panel.field")
        guard field.waitForExistence(timeout: 5) else {
            note(mode, level: level, "面板", "L\(level) 面板没出来", expect: "5 秒内出来")
            shot("\(mode)-L\(level)-没出来")
            XCTFail("D3A \(mode) L\(level)：面板 5 秒内没出来（d3a.panel.field 没出现）")
            return
        }
        note(mode, level: level, "panel.field.frame", "\(field.frame)", expect: "（只记）")
        note(mode, level: level, "panel.close.frame", "\(element("d3a.panel.close").frame)", expect: "（只记）")

        // 数字键 4、2（面板里的键盘；底下 App 窗口的 01 屏没有数字键盘）
        tapKey("4", mode: mode, level: level)
        tapKey("2", mode: mode, level: level)
        let l = "L\(level)"
        check(mode, level, "panel.value", id: "d3a.panel.value", expect: "按值 42",
              hard: mode != "env", softNote: "env：只登记一次时按值捕获的不刷新（量到「按值 」空），只记")
        check(mode, level, "panel.binding", id: "d3a.panel.binding", expect: "绑定 42")
        check(mode, level, "panel.observable", id: "d3a.panel.observable", expect: "模型 2")
        check(mode, level, "panel.env", id: "d3a.panel.env", expect: "环境 page-\(l)",
              hard: mode == "local" || mode == "expand", softNote: "面板在壳里读不到页面设的环境值（量到 default），只记")
        check(mode, level, "panel.envCopied", id: "d3a.panel.envCopied", expect: "环境(带过去) page-\(l)")
        check(mode, level, "page.amount", id: "d3a.page.amount.\(l)", expect: "amount=42")
        check(mode, level, "page.taps", id: "d3a.page.taps.\(l)", expect: "taps=2")

        // 输入框连续打字：焦点要是每打一个字丢一次，这里只会有「a」
        field.tap()
        pause(1)
        field.typeText("ab")
        pause(1)
        check(mode, level, "page.note", id: "d3a.page.note.\(l)", expect: "note=ab")
        let fieldValue = field.value as? String
        note(mode, level: level, "panel.field.value", fieldValue ?? "nil", expect: "ab")
        XCTAssertEqual(fieldValue, "ab", "D3A \(mode) \(l)：输入框的值（打 ab 之后）")
        note(mode, level: level, "keyboard", app.keyboards.count > 0 ? "有" : "没有", expect: "（只记；接了实体键盘就没有）")
        note(mode, level: level, "panel.value(打字后)", element("d3a.panel.value").label, expect: "（只记）")
        note(mode, level: level, "readout(打字后)", oneLine(element("d3a.readout").label), expect: "（只记）")
        shot("\(mode)-L\(level)")

        // 关：被键盘挡住就先收键盘
        let close = element("d3a.panel.close")
        if close.exists == false || close.isHittable == false {
            let key = app.keyboards.buttons.matching(NSPredicate(format: "label IN {'Return', 'return', 'Done', 'done'}")).firstMatch
            if key.exists { key.tap(); pause(1) }
        }
        if close.exists {
            close.tap()
        } else {
            note(mode, level: level, "panel.close", "没有", expect: "有")
            XCTFail("D3A \(mode) \(l)：d3a.panel.close 没出现，关不掉面板")
        }
        pause(1)
        let gone = field.waitForNonExistence(timeout: 3)
        note(mode, level: level, "面板关了", gone ? "是" : "否", expect: "是")
        XCTAssertTrue(gone, "D3A \(mode) \(l)：关掉之后面板还在")
    }

    // MARK: - 小件

    @MainActor
    private func launch(_ mode: String) {
        XCUIDevice.shared.appearance = .dark
        app = XCUIApplication()
        app.launchArguments = ["-v7Fixture", "mockup", "-v7Screen", "01-street", "-v7Lang", "zh", "-v7Theme", "dark",
                               "-v7Now", Self.pinnedNow, "-v7DuoPortal", mode]
        app.launch()
        app.waitForWindowToFillScreen()   // 等系统启动放大动画落完再往下走（UITestSettle.swift）
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "App 30 秒没到前台")
        pause(2)
    }

    /// 按 accessibilityIdentifier 找（不管是什么类型）。
    @MainActor
    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// 读一个元素的 label 记成观察；`hard` 时再断言等于 `expect`。读之前先等它出现，不在就是断言失败（不直接读 `.label`）。
    /// `hard == false`：只记，`softNote` 说为什么不断言。
    @MainActor
    private func check(_ mode: String, _ level: Int, _ item: String, id: String, expect: String,
                       hard: Bool = true, softNote: String = "") {
        let e = element(id)
        guard e.waitForExistence(timeout: 5) else {
            note(mode, level: level, item, "没出现（\(id)）", expect: expect)
            if hard { XCTFail("D3A \(mode) L\(level)：\(item)（\(id)）5 秒内没出现，期望「\(expect)」") }
            return
        }
        let seen = e.label
        note(mode, level: level, item, seen, expect: hard ? expect : "\(expect)（\(softNote)）")
        if hard { XCTAssertEqual(seen, expect, "D3A \(mode) L\(level)：\(item)（\(id)）") }
    }

    /// 面板里的数字键：先在 d3a.panel.pad 容器里找，找不到再全窗口找。
    @MainActor
    private func tapKey(_ key: String, mode: String, level: Int) {
        let inPad = element("d3a.panel.pad").buttons[key]
        let target = inPad.exists ? inPad : app.buttons[key].firstMatch
        if target.waitForExistence(timeout: 5) { target.tap() } else { XCTFail("D3A \(mode) L\(level)：数字键 \(key) 没找到") }
        pause(0.5)
    }

    private func oneLine(_ s: String) -> String {
        s.replacingOccurrences(of: "\n", with: " | ")
    }

    private func note(_ mode: String, level: Int?, _ item: String, _ seen: String, expect: String) {
        let l = level.map { "L\($0)" } ?? "--"
        let line = "D3A \(mode) \(l) \(item)=\(seen) 期望=\(expect)"
        observations.append(line)
        print(line)
    }

    @MainActor
    private func finish(_ mode: String) {
        let a = XCTAttachment(string: observations.joined(separator: "\n"))
        a.name = "obs-\(mode)"
        a.lifetime = .keepAlways
        add(a)
    }

    /// 截 `app`：iPhone 上截得到（D3a 领班 11-17 量：iPhone 17 Pro 上 `app.screenshot()` 是正常的 1206 × 2622）；
    /// Duo 上是黑的（同一次量：`app.screenshot()` 2006 × 2852 全黑——内屏横着、半开两趟共 20 张；`XCUIScreen.main` 1398 × 2034 全黑，是外屏）。
    /// Duo 的画面用 `scripts/v7/duo/duo-shot.sh` 拍，别指望这里的附件。
    @MainActor
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func pause(_ seconds: TimeInterval) {
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "等 \(seconds) 秒")], timeout: seconds)
    }
}
