//
//  NumPadStillUITests.swift
//  financeUITests · 打数字时数字键盘不动、底下两颗钮永远一排（题 619 A 第 20 处 + 补修二）
//
//  两张弹层：A28「打这张」（稿图屏 50）、E2「本月电力」（稿图屏 61），中英各一遍。进页记下键「1」的框，先删到空，再一位一位打到 9 位、一位一位删回 0。
//  每按一下都认：(a) 键「1」的框和进页那一次一样（放大显示的 320 上打到 9 位时左边的单位字折成 4 行，改前这时删一位键盘会从 50 高收成 44、整块下挪 18 点）；
//  (b) 左右两颗钮的顶对齐、高不小于 44。
//
//  跑法：bash scripts/v7/test.sh financeUITests/NumPadStillUITests（哪台机器就认哪种屏宽；放大显示的那两台要先打开放大）。
//  看位数多的钱：前面加 TEST_RUNNER_STLONGSUM=JPY（或 VND），带上夹具的 `-STLongSum`。
//

import XCTest

final class NumPadStillUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor
    func testDueBillSheetKeyboardStaysPut() throws {
        for lang in ["zh", "en"] { type(screen: "50-due-sheet", lang: lang) }
    }

    @MainActor
    func testPowerSheetKeyboardStaysPut() throws {
        for lang in ["zh", "en"] { type(screen: "61-power", lang: lang) }
    }

    @MainActor
    private func type(screen: String, lang: String) {
        let tag = "\(screen) \(lang)"
        let app = XCUIApplication()
        XCUIDevice.shared.appearance = .light
        app.launchArguments = ["-v7Fixture", "mockup", "-v7Screen", screen, "-v7Lang", lang, "-v7Theme", "light",
                               "-v7Now", "2026-11-24T09:41:00", "-STDebugOnDeviceModel", "none"]
        if let sum = ProcessInfo.processInfo.environment["STLONGSUM"], !sum.isEmpty { app.launchArguments += ["-STLongSum", sum] }
        app.launch()
        app.waitForWindowToFillScreen()
        defer { app.terminate() }

        _ = app.buttons["1"].firstMatch.waitForExistence(timeout: 30)
        _ = app.buttons["1"].firstMatch.frameOnceStable()

        /// 一次读整棵无障碍树，只认弹层上的东西：键「1」= 高 ≥ 40 的那个叫「1」的钮；两颗钮 = 键「1」下面、高 ≥ 40、叫那几个名字的两个。
        /// （SE 上这两张的键盘在能滑的中段里，位数多时最后一排可能压进钮那一排一两点，所以这里不要求整个键盘露在钮上面。）
        func read() -> (keys: [String: CGRect], left: CGRect, right: CGRect, label: String)? {
            guard let root = try? app.snapshot() else { return nil }
            var buttons: [(label: String, frame: CGRect)] = []
            func walk(_ node: XCUIElementSnapshot) {
                if node.elementType == .button, node.frame.height >= 40 { buttons.append((node.label, node.frame)) }
                for child in node.children { walk(child) }
            }
            walk(root)
            guard let one = buttons.first(where: { $0.label == "1" })?.frame else { return nil }
            var keys = ["1": one]
            for digit in ["2", "3", "4", "5", "6", "7", "8", "9", "0"] {
                let same = buttons.filter { $0.label == digit && abs($0.frame.width - one.width) <= 1 && abs($0.frame.height - one.height) <= 0.5 }
                guard same.count == 1 else { return nil }
                keys[digit] = same[0].frame
            }
            let below = buttons.filter { $0.frame.minY >= one.maxY }
            guard let left = below.first(where: { ["这月没有 · 跳过", "None this month · skip", "取消", "Cancel"].contains($0.label) }),
                  let right = below.first(where: { b in ["打小票", "· print", "power on", "Power on", "通电"].contains { b.label.hasSuffix($0) } })
            else { return nil }
            return (keys, left.frame, right.frame, right.label)
        }
        /// 确认钮上的数字（去掉币种、分组号和小数点后的零）。
        func typed(_ label: String) -> String {
            var text = label
            if let dot = text.range(of: ".00") { text.removeSubrange(dot) }
            return text.filter(\.isNumber)
        }

        guard var now = read() else {
            XCTFail("\(tag)：没读到数字键盘和两颗钮")
            return
        }
        // SE 上这两张的键盘在能滑的中段里，位数多时最后一排压在钮底下（点上去按的是钮）：先照人手的样子把中段滑到底再打。
        if now.keys["9"]!.maxY > now.left.minY + 0.5 {
            let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: now.keys["1"]!.midX, dy: now.keys["1"]!.minY - 30))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -250)))
            _ = app.buttons["1"].firstMatch.frameOnceStable()
            guard let scrolled = read(), scrolled.keys["9"]!.maxY <= scrolled.left.minY + 0.5 else {
                XCTFail("\(tag)：滑到底之后数字键盘还是没有整个露在钮上面")
                return
            }
            now = scrolled
        }
        let start = now.keys["1"]!
        let keys = now.keys
        // 退格键没有读屏标签，按位置点：矮屏排法（4 列）在第 1 排第 4 列，即 0 的正上方；3 列排法在 0 那一排、3 的正下方。
        let fourColumns = keys["0"]!.midX > keys["3"]!.midX + 1
        let deletePoint = fourColumns ? CGPoint(x: keys["0"]!.midX, y: start.midY) : CGPoint(x: keys["3"]!.midX, y: keys["0"]!.midY)
        func tap(_ point: CGPoint) {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()
        }

        /// 按一下之后认一遍；不对就记一条、回 false（这一张不再往下打，免得同一个毛病刷一屏）。
        func check(_ step: String) -> Bool {
            guard let next = read() else {
                XCTFail("\(tag)：\(step)之后读不到键盘和两颗钮")
                return false
            }
            now = next
            let key = next.keys["1"]!
            if abs(key.minX - start.minX) > 0.5 || abs(key.minY - start.minY) > 0.5
                || abs(key.width - start.width) > 0.5 || abs(key.height - start.height) > 0.5 {
                XCTFail("\(tag)：\(step)之后键「1」从 \(start) 变成 \(key)")
                return false
            }
            if abs(next.left.minY - next.right.minY) > 0.5 || next.left.height < 43.5 || next.right.height < 43.5 {
                XCTFail("\(tag)：\(step)之后两颗钮不是一排或矮于 44：左 \(next.left)、右 \(next.right)")
                return false
            }
            return true
        }

        guard check("进页") else { return }
        var cleared = 0
        while !["", "0"].contains(typed(now.label)), cleared < 14 {
            tap(deletePoint)
            cleared += 1
            guard check("清空时第 \(cleared) 下退格") else { return }
        }
        XCTAssertTrue(["", "0"].contains(typed(now.label)), "\(tag)：退格 \(cleared) 下还没删空，确认钮是「\(now.label)」")
        for digit in 1...9 {
            tap(CGPoint(x: keys["\(digit)"]!.midX, y: keys["\(digit)"]!.midY))
            guard check("打到第 \(digit) 位") else { return }
        }
        XCTAssertEqual(typed(now.label), "123456789", "\(tag)：打完 9 位，确认钮是「\(now.label)」")
        for left in stride(from: 8, through: 0, by: -1) {
            tap(deletePoint)
            guard check("删到剩 \(left) 位") else { return }
        }
        XCTAssertTrue(["", "0"].contains(typed(now.label)), "\(tag)：删回 0 之后确认钮是「\(now.label)」")
    }
}
