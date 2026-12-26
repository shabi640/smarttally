//
//  UITestSettle.swift
//  financeUITests · 界面测试共用的「等系统启动动画落完」小工具
//
//  背景：App 刚起来时，系统有一段启动放大动画（窗口从主屏上缩小的一块放大到满屏）。动画没落完时读到的 frame 是缩小的
//  （R7BPaywallNoticeUITests 111 在整套门里败过一次：参照 frame 量在窗口只有 1/3 大的时候，(5.3, 18.7, 18.9, 14.7)，落定后是 (16, 56, 56.7, 44)）。
//  两个工具：
//  · `XCUIApplication.waitForWindowToFillScreen()`：各个测试类的 `launch` 在 `app.launch()` 之后调它，窗口放满屏幕才往下走。
//  · `XCUIElement.frameOnceStable()`：「进页面立刻读一个 frame 当参照」时用，每 0.25 秒读一次，连续两次读数相同才取。
//

import XCTest

extension XCUIApplication {
    /// 等 App 的窗口放满屏幕：窗口 frame 的宽高等于屏幕的宽高（±1pt），或者连续两次读数（间隔 0.1 秒）相同；最多等 `timeout` 秒，到时直接往下走（不失败：
    /// iPad 窗口模式、分屏时窗口本来就不是满屏，靠第二个条件落地）。正常情况（窗口一开始就是满屏）一次读数就返回，只多花一次截屏的时间。
    @MainActor
    @discardableResult
    func waitForWindowToFillScreen(timeout: TimeInterval = 6) -> Bool {
        let window = windows.firstMatch
        // `exists` 先问一次（不等）：窗口已经在就不走 `waitForExistence`（它每次要 1 秒上下）
        guard window.exists || window.waitForExistence(timeout: timeout) else { return false }
        let deadline = Date().addingTimeInterval(timeout)
        let image = XCUIScreen.main.screenshot().image
        // UIImage.size 是点数；万一给的是像素就再除一次 scale，两种写法都认
        let sizes = [image.size, CGSize(width: image.size.width / max(image.scale, 1), height: image.size.height / max(image.scale, 1))]
        func filled(_ f: CGRect) -> Bool {
            sizes.contains { (s: CGSize) -> Bool in abs(f.width - s.width) <= 1 && abs(f.height - s.height) <= 1 }
        }
        var last = window.frame
        if filled(last) { return true }
        while Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            let now = window.frame
            if filled(now) { return true }
            if now == last, !now.isEmpty { return true }
            last = now
        }
        return false
    }
}

extension XCUIElement {
    /// 每 0.25 秒读一次 frame，连续两次读数相同才算停稳（最多等 6 秒）；到时还没停稳就回最后一次的读数。
    @MainActor
    func frameOnceStable() -> CGRect {
        var last = frame
        let deadline = Date().addingTimeInterval(6)
        while Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
            let now = frame
            if now == last { return now }
            last = now
        }
        return last
    }
}
