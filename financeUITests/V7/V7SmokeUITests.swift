//
//  V7SmokeUITests.swift
//  financeUITests
//
//  P0-A：1.0 的 UI 测试全部删除（用户决策 #21）。这里放：
//  ① 一条冒烟，App 能启动到前台就算过；
//  ② 折行件的读屏（小屏第 9 轮「午」）：折行件（`STFoldChoice` / `STFoldLines` / `STFitGate` / `STWide…`）把没用上的那一支和量宽探针摆到屏外 5 万点，
//     读屏元素的框 = 子视图框的并集，从屏外 5 万点开始、中心点落在屏外；界面测试的树里同一句话还会数出 2 份（原视图 + 每一块字 + 探针）。
//     修好之后：每屏的树里没有任何一个元素的横向框伸到屏外 1,000 点以外；超过一定长度的静态文字，同一屏里同一句只出现一次。
//

import XCTest

final class V7SmokeUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor
    func testLaunches() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
    }

    /// 要查的屏（夹具屏 id、语言）。街区、月账、有「YEN STREET」牌子的街（英文才折）、掌柜聊天长句、112 去处条、设置页（长页底部有「往下还有」条）。
    private static let screens: [(id: String, lang: String)] = [
        ("01-street", "zh"), ("01-street", "en"),
        ("11-month", "zh"), ("11-month", "en"),
        ("25-yen", "zh"), ("25-yen", "en"),
        ("88-chat-wait", "zh"), ("88-chat-wait", "en"),
        ("112-chat-sub", "zh"), ("112-chat-sub", "en"),
        ("16-settings", "zh"), ("16-settings", "en"),
        ("16b-settings-more", "en"),
    ]

    /// 会折行的长句（去处条标题、折成两行的牌子 / 条）：这一屏的静态文字里只该有一个。
    private static let mustBeOnce: [String: String] = [
        "112-chat-sub en": "Subscription · Smart Tally Monthly",
    ]

    /// 树里每个元素的横向框都在屏内外 1,000 点以内；长句（≥ 12 个字）的静态文字同一屏里同一句只出现一次。
    @MainActor
    func testFoldedTextsHaveOneReadoutNearTheirPlace() throws {
        for (id, lang) in Self.screens {
            let app = XCUIApplication()
            XCUIDevice.shared.appearance = .light
            app.launchArguments = ["-v7Fixture", "mockup", "-v7Screen", id, "-v7Lang", lang, "-v7Theme", "light",
                                   "-v7Now", "2026-11-24T09:41:00"]
            app.launch()
            app.waitForWindowToFillScreen()   // 等系统启动放大动画落完再往下走（UITestSettle.swift）
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "\(id) \(lang)：App 30 秒没到前台")
            _ = XCTWaiter.wait(for: [XCTestExpectation(description: "等 \(id) 摆好")], timeout: 4)
            let width = app.windows.firstMatch.frame.width
            guard width > 0, let root = try? app.snapshot() else {
                XCTFail("\(id) \(lang)：取不到无障碍树")
                app.terminate()
                continue
            }
            var far: [String] = []
            var texts: [String: [CGRect]] = [:]
            var total = 0
            func walk(_ s: XCUIElementSnapshot) {
                total += 1
                let f = s.frame
                if f.width.isFinite, f.minX < -1_000 || f.maxX > width + 1_000 {
                    far.append("\(s.elementType.rawValue) 「\(s.label.prefix(30))」 \(f)")
                }
                if s.elementType == .staticText, s.label.count >= 12 { texts[s.label, default: []].append(f) }
                for c in s.children { walk(c) }
            }
            walk(root)
            // 同一句的静态文字，框差不到 2 点（或有一份在屏外）的算一份多余；不同位置的同一句（三格抽屉都写「想设再设」）是真的几句。
            let twice = texts.filter { _, fs in
                fs.enumerated().contains { i, a in fs.dropFirst(i + 1).contains { b in abs(a.minX - b.minX) < 2 && abs(a.minY - b.minY) < 2 } }
            }.map { "「\($0.key)」×\($0.value.count)" }
            if let once = Self.mustBeOnce["\(id) \(lang)"] {
                let n = texts[once]?.count ?? 0
                XCTAssertEqual(n, 1, "\(id) \(lang)：「\(once)」按静态文字数应当正好 1 个，数出 \(n) 个")
            }
            print("FOLDREAD \(id) \(lang)：树里 \(total) 个元素；屏外 \(far.count) 个；长句重复 \(twice.count) 句")
            XCTAssertTrue(far.isEmpty, "\(id) \(lang)：有元素的框伸到屏外 1,000 点以外：\(far.prefix(5).joined(separator: " ; "))")
            XCTAssertTrue(twice.isEmpty, "\(id) \(lang)：同一句长文字在树里不止一个：\(twice.prefix(5).joined(separator: " ; "))")
            app.terminate()
        }
    }
}
