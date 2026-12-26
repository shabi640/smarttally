//
//  V7ScreenshotTests.swift
//  financeUITests · v7 Q 实拍夹具的 XCUITest 版（备用路：主路是 scripts/v7/shots/shoot-all.sh → shot.sh）
//
//  什么时候用它：要先点几下才到的交互态（以后在 `extraSteps` 里按 id 加）、或者 simctl 那条路拍不了的时候。
//  启动参数和 scripts/v7/shot.sh 逐字相同：-v7Fixture mockup -v7Screen <id> -v7Lang <zh|en> -v7Theme <dark|light>
//  -v7Now 2026-11-24T09:41:00；系统外观跟着切（shot.sh 用 `simctl ui appearance`，这里用 XCUIDevice.appearance）。
//  每张存成 XCTAttachment「<id>-<lang>-<theme>」（keepAlways）；给了 V7_SHOT_DIR 就同时写一份 PNG 到那个目录。
//
//  ⛔ 默认跳过：finance scheme 的测试动作里有 financeUITests（skipped = NO），全量门会跑到这里；
//     70 屏 × 4 组合（一张十几秒）不能混进门里，所以没给 V7_SHOT_IDS 就 XCTSkip。
//  跑法（xcodebuild 把 TEST_RUNNER_ 前缀的环境变量去掉前缀后交给测试进程；test.sh 带锁排队）：
//    TEST_RUNNER_V7_SHOT_IDS="01-street 10-ledger" TEST_RUNNER_V7_SHOT_DIR=/tmp/v7-q/xcui \
//      bash scripts/v7/test.sh financeUITests/V7ScreenshotTests/testShots
//    V7_SHOT_IDS=all          = 下面 `allIDs`（抄自 design/v7-street/mockups/screens.html 的 S.push，去掉 -ia 宽板与 App 不做的屏；稿图加屏要同步）
//    V7_SHOT_LANGS="zh"       只拍中文（默认 "zh en"）；V7_SHOT_THEMES="dark"（默认 "dark light"）
//    V7_SHOT_WAIT=4           launch() 返回后再等几秒（默认 4：launch() 自己等到 App 起来，shot.sh 的 9 秒里含冷启动）
//  ⚠️ 只走 test.sh（它带 -parallel-testing-enabled NO）。自己直接 xcodebuild test / test-without-building 不带这个参数时，
//     scheme 里 financeUITests 是 parallelizable，xcodebuild 会克隆一台「Clone 1 of …」模拟器来跑（11-09 Q 撞到过一次）。
//  导出截图：xcrun xcresulttool export attachments --path <test.sh 打印的 xcresult> --output-path <dir>
//  命名和 shoot-all.sh 一样，导出的 PNG 改回 <id>-<lang>-<theme>.png 放进一个目录就能直接喂 compare.py。
//
//  ── 配方（页面地图第二段加的）：先点几下再截 ──
//  拍图工具（shot.sh）只会按稿图 id 启动后截屏，不会点屏幕；页内托着的弹层、要长按才出来的菜单、系统弹层之外 App 里的几页，
//  靠这里的「配方」拍：从某个稿图屏（或再加几个调试启动参数 / 启动环境变量）启动 → 点几下 → 等目标页上一个认得出它的元素出现 → 再等动画走完 → 截。
//  · 配方 id 一律 `pm-` 开头，写在下面 `recipes` 那张字典里（键是字面量、每个 id 只出现一次；scripts 里的 check.py 按这个形状数配方，
//    所以字典之外别再出现「引号包着 pm- 开头的名字、后面紧跟冒号」的写法）。
//  · V7_SHOT_IDS 里 `pm-` 开头的走配方，别的 id 照旧（普通稿图 id 的启动、等待、截图一个字不变）；`V7_SHOT_IDS=all` 仍只是 `allIDs`。
//  · 附件名同样是 <id>-<lang>-<theme>（keepAlways）。配方没走到目标页（等不到目标页上那个元素、点不到要点的东西）就 XCTFail、**不存附件**：宁可缺图，不要错图。
//  · 跑法：
//      TEST_RUNNER_V7_SHOT_IDS="pm-a24-add-iou pm-c7-tax-note" TEST_RUNNER_V7_SHOT_LANGS=zh TEST_RUNNER_V7_SHOT_THEMES=light \
//        bash scripts/v7/test.sh financeUITests/V7ScreenshotTests/testShots
//    排错：再加 TEST_RUNNER_V7_SHOT_DUMP=1，配方每走一步、失败时都会多存一份无障碍树附件（「<id>-<lang>-<theme>-<步骤>-tree」，只在设了它才有）。
//  · 加一个配方：在 `recipes` 字典里加一项（键 = 配方 id 的字面量，值 = `Recipe(start: <稿图屏 id>, args: [...], env: [...]) { e in ... }`）；闭包里用 `RecipeEnv e`
//    （`tap` 点东西、`expect` 等目标元素；成功返回 nil，失败返回一句原因，别自己 XCTFail）。点不到就别硬点：
//    优先走真用户的路（点、长按），点不到再用现成的 DEBUG 启动参数（`-v7U9Sheet` / `-v7U11Sheet`）；不改 App 代码。
//  · App 外面的几页（H1–H6 小组件）用 `Recipe(onHome: true)`：App 起来等过之后退到主屏，用 springboard 走系统界面。
//    模拟器没法往主屏放小组件、本地构建又没有 App 组，所以拍的是系统「添加小组件」画廊里 Smart Tally 的详情页（`widgetPage`：主屏版 7 页；
//    `lockWidgetPage`：锁屏 → 长按 → Customise → 点时钟下面那一格，锁屏版 3 页）。⛔ 不点「Add Widget」/「Done」：主屏和锁屏都不改；
//    截完 `restoreHome` 取消编辑、收起画廊。系统界面是英文的，小组件里的字也跟系统走，不跟 -v7Lang。
//  · 系统的权限框一律不点，只有一处例外：`pm-h7-close-notice`（H7 通知）会点被测 App 自己弹的通知权限框「Allow」（领班 2026-12-05 准的，只在这台测试模拟器里；
//    不是这台 Mac 的系统权限）。别的配方一律不点；测试里仍然没有 addUIInterruptionMonitor。
//    H7 的拍法：界面测试跑不了 Mac 上的 `simctl push`，所以给 App 加了一个调试口子 `-v7DebugCloseNoticeIn <秒>`（只在 DEBUG 构建 + 夹具模式下认）：
//    App 起来、启动维护跑完之后自己要通知权限、撤掉排着的旧收摊通知、排**一条**真的 22:00 收摊通知（内容同 `schedule22` 排的今天那一条，夹具钟里今天的数）、这么多秒后响。
//    配方用 `Recipe.beforeHome`（按 Home 之前做的事）点掉权限框的「Allow」（权限已经给过就没有这个框，等一会儿没出现就往下走）→ 按 Home → 在主屏上等横幅 →
//    长按横幅露出两颗钮「一会儿」「☾ 收摊 · 打日结单」→ 截图。⛔ 通知上的两颗钮一颗都不点。拍完模拟器里这个 App 的通知权限是「允许」（留着，下一趟就不再弹框）。

import XCTest

final class V7ScreenshotTests: XCTestCase {

    /// screens.html 里要实拍的手机屏的 id（2026-11-12 按稿图 383eaeea 重抄：146 个 S.push 去掉 2 块 -ia 宽板、
    /// 再去掉 scripts/v7/shots/not-built.tsv 里 App 不做的 4 屏 = 140）。⚠️ 这张表是手抄的，稿图加屏要同步；最终门的全量实拍不看它
    ///（shoot-all.sh 直接读 screens.html），它只管 `V7_SHOT_IDS=all`。
    static let allIDs: [String] = [
        "01-street", "02-plan", "03-night", "04-close", "05-first", "06-shop-in", "07-shop-ai", "08-receipt",
        "09-board", "10-ledger", "11-month", "12-shop-eat", "13-shop-budget", "14-entry", "237-entry-photo", "16-settings",
        "16b-settings-more", "18-aa", "19-aa-receipt", "20-bank", "22-items", "24-newshop", "25-yen", "26-route",
        "27-bills", "28-bill", "29-shops", "30-merge", "31-search", "32-rename", "33-pick", "34-close-shop",
        "35-day", "36-reorder", "37-iou", "38-del-bill", "39-note", "40-time", "41-limit", "42-income", "43-vault",
        "44-save", "45-income-add", "46-goal", "47-del-entry", "48-claim-paid", "49-due", "50-due-sheet", "51-trend",
        "52-log", "53-ob-start", "54-ob-say", "55-ob-close", "56-ob-power", "57-rules", "58-pick-entry",
        "59-rule-edit", "60-amount", "61-power", "62-period", "63-ledger-period", "64-tags", "65-taxbox",
        "66-tax-export", "67-warranty", "68-warranty-item", "69-widgets", "70-widgets-2", "71-lockscreen",
        "72-about", "73-chat-draft", "74-chat-paid", "75-chat-confirm", "76-chat-states", "77-chat-bulk",
        "78-chat-aa", "79-chat-answer", "80-chat-open", "81-chat-statement", "82-chat-trend", "83-chat-day",
        "84-chat-bank", "85-chat-ask", "86-chat-help", "87-chat-handoff", "88-chat-wait", "238-chat-reconsent", "89-help", "15-ask",
        "90-chat-empty", "91-chat-undo", "92-chat-setting", "93-chat-owe-draft", "94-chat-owe", "95-chat-repay",
        "96-iou-owe", "97-aa-other", "98-chat-undone", "99-paywall", "101-pay-done", "102-pay-fail", "103-sub-trial",
        "104-sub-active", "106-sub-cancelled", "107-sub-billing", "108-trial-remind", "109-trial-notify",
        "110-lapsed", "111-paywall-back", "112-chat-sub", "113-aa-other-receipt", "114-chat-owe-share",
        "115-aa-share-only", "116-who-paid", "117-aa-split", "118-aa-split-diff", "119-entry-aa-other",
        "120-entry-who-paid", "121-entry-aa-split", "123-promo-done", "125-sub-promo", "126-aa-split-self",
        "127-aa-split-self-bad", "128-entry-aa-split-self", "129-lapsed-billing", "130-lapsed-refund",
        "131-sub-retry", "132-sub-expired", "133-sub-refunded", "134-sub-none", "135-pay-done-back",
        "136-chat-undone-more", "137-chat-cloud-limits", "138-entry-aa-part", "139-entry-aa-paid",
        "140-entry-split-blocked", "141-entry-who-blocked", "142-aa-other-who", "143-aa-other-split",
        "144-settings-sub-states", "145-settings-online-states", "146-paywall-from-keeper",
        // 1.1 设计第 21 件「从备份恢复」（213–220；222 / 223 要带 -v7ForceDegraded 1，整趟拍不带它，所以不在这里，页面地图用 pm- 配方拍）
        "213-restore", "214-restore-pick-only", "215-restore-replace", "215b-restore-replaced", "216-restore-rebuild",
        "217-restore-rebuilt", "217b-restore-locked", "218-restore-opens-now", "219-restore-not-rebuilt", "220-restore-failed",
    ]

    /// 和 shot.sh 钉的同一刻。
    static let pinnedNow = "2026-11-24T09:41:00"

    override func setUpWithError() throws {
        continueAfterFailure = true   // 一张没拍成接着拍下一张
    }

    @MainActor
    func testShots() throws {
        let env = ProcessInfo.processInfo.environment
        guard let rawIDs = env["V7_SHOT_IDS"], !rawIDs.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw XCTSkip("没给 V7_SHOT_IDS（跑法见文件头）：实拍夹具默认不进测试门")
        }
        let ids = rawIDs.trimmingCharacters(in: .whitespaces) == "all" ? Self.allIDs : Self.words(rawIDs)
        let langs = Self.words(env["V7_SHOT_LANGS"] ?? "zh en").filter { ["zh", "en"].contains($0) }
        let themes = Self.words(env["V7_SHOT_THEMES"] ?? "dark light").filter { ["dark", "light"].contains($0) }
        let wait = TimeInterval(env["V7_SHOT_WAIT"] ?? "") ?? 4
        let outDir = env["V7_SHOT_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        if let outDir {
            try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        }

        var failed: [String] = []
        for id in ids {
            for lang in langs {
                for theme in themes {
                    let name = "\(id)-\(lang)-\(theme)"
                    let ok = XCTContext.runActivity(named: name) { _ in
                        if id.hasPrefix("pm-") {
                            guard let recipe = Self.recipes[id] else {
                                XCTFail("\(name)：没有这个配方（recipes 里没写）")
                                return false
                            }
                            return shootRecipe(recipe, id: id, lang: lang, theme: theme, name: name, wait: wait, outDir: outDir)
                        }
                        return shoot(id: id, lang: lang, theme: theme, name: name, wait: wait, outDir: outDir)
                    }
                    if !ok { failed.append(name) }
                }
            }
        }
        if !failed.isEmpty {
            XCTFail("没拍成 \(failed.count) 张：\(failed.joined(separator: " "))")
        }
    }

    /// 拍一张：启动 → 等 → 截全屏 → 附件（+ 写盘）→ 结束 App。返回是否拍成。
    @MainActor
    private func shoot(id: String, lang: String, theme: String, name: String, wait: TimeInterval, outDir: URL?) -> Bool {
        XCUIDevice.shared.appearance = theme == "dark" ? .dark : .light
        let app = XCUIApplication()
        app.launchArguments = ["-v7Fixture", "mockup", "-v7Screen", id, "-v7Lang", lang, "-v7Theme", theme,
                               "-v7Now", Self.pinnedNow]
        app.launch()
        defer { app.terminate() }
        guard app.wait(for: .runningForeground, timeout: 30) else {
            XCTFail("\(name)：App 30 秒没到前台")
            return false
        }
        extraSteps(id: id, app: app)
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "等 \(name) 画完")], timeout: wait)
        guard app.state == .runningForeground else {
            XCTFail("\(name)：截图前 App 已不在前台（闪退？）")
            return false
        }
        capture(name: name, outDir: outDir)
        return true
    }

    /// 截全屏 → 附件（keepAlways）→（给了目录就）写盘。普通稿图和配方共用。
    @MainActor
    private func capture(name: String, outDir: URL?) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let outDir {
            do {
                try shot.pngRepresentation.write(to: outDir.appendingPathComponent("\(name).png"))
            } catch {
                // 写盘只是顺手：模拟器里的测试进程不一定写得到宿主目录，附件才是正本
                print("V7ScreenshotTests：\(name) 写不进 \(outDir.path)：\(error)")
            }
        }
    }

    /// 配方那一张：启动（起点屏 + 配方自己的启动参数 / 环境变量）→ 等 → 照配方点 → 目标页上的元素出现 → 等动画 → 截。
    /// 配方返回了原因（没走到目标页）就 XCTFail、不存截图附件。
    @MainActor
    private func shootRecipe(_ recipe: Recipe, id: String, lang: String, theme: String, name: String, wait: TimeInterval, outDir: URL?) -> Bool {
        XCUIDevice.shared.appearance = theme == "dark" ? .dark : .light
        let app = XCUIApplication()
        app.launchArguments = ["-v7Fixture", "mockup", "-v7Screen", recipe.start, "-v7Lang", lang, "-v7Theme", theme,
                               "-v7Now", Self.pinnedNow] + recipe.args
        for (key, value) in recipe.env { app.launchEnvironment[key] = value }
        app.launch()
        defer { app.terminate() }
        guard app.wait(for: .runningForeground, timeout: 30) else {
            XCTFail("\(name)：App 30 秒没到前台")
            return false
        }
        let dumps = ProcessInfo.processInfo.environment["V7_SHOT_DUMP"].map { !$0.isEmpty } ?? false
        let env = RecipeEnv(app: app, lang: lang, name: name, test: self, dumps: dumps)
        defer { if recipe.onHome { env.restoreHome() } }
        env.pause(wait)
        if let before = recipe.beforeHome, let why = before(env) {
            XCTFail("\(name)：\(why)")
            if dumps { env.dump("失败", of: recipe.onHome ? env.springboard : nil); env.snap("失败") }
            return false
        }
        if recipe.onHome {
            XCUIDevice.shared.press(.home)
            env.pause(1.5)
        }
        if let why = recipe.run(env) {
            XCTFail("\(name)：\(why)")
            if dumps { env.dump("失败", of: recipe.onHome ? env.springboard : nil); env.snap("失败") }
            return false
        }
        env.pause(Self.settleAfterTarget)
        guard recipe.onHome || app.state == .runningForeground else {
            XCTFail("\(name)：截图前 App 已不在前台（闪退？）")
            return false
        }
        capture(name: name, outDir: outDir)
        return true
    }

    /// 目标页上的元素出现之后再等多久才截（弹层滑上来 / 全屏盖上来的动画走完）。
    static let settleAfterTarget: TimeInterval = 1.5

    /// 要先点几下才到的交互态，按 id 在这里补（现在没有：注册表的 prepare 都能直接开到那一屏）。
    @MainActor
    private func extraSteps(id: String, app: XCUIApplication) {
        switch id {
        default:
            break
        }
    }

    private static func words(_ s: String) -> [String] {
        s.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\n" }).map(String.init)
    }
}

// MARK: - 配方（说明见文件头）

extension V7ScreenshotTests {

    /// 一个配方：从哪个稿图屏起、再加哪些启动参数 / 环境变量、点完之后怎么认出到了目标页。
    /// `run` 返回 nil = 到了目标页（可以截）；返回一句话 = 没到的原因（不截、XCTFail）。
    struct Recipe {
        let start: String
        var args: [String] = []
        var env: [String: String] = [:]
        /// true = App 起来、等过之后退回主屏再走配方（App 外面的几页：小组件、系统弹出的东西）。截图前不查 App 在不在前台。
        var onHome = false
        /// 可选：在「按 Home」之前做的事（等过 `wait` 之后、App 还在前台时）。成功（或不用做）nil；失败一句原因（XCTFail、不截）。
        /// 现在只有 H7 用：App 一起来就弹的通知权限框得在按 Home 之前点掉。默认 nil = 别的配方的流程一个字不变。
        var beforeHome: (@MainActor (RecipeEnv) -> String?)? = nil
        let run: @MainActor (RecipeEnv) -> String?
    }

    /// 配方里用的小工具（找东西、滚进来、点、等目标元素）。语言用 `t(中文, 英文)` 挑。
    @MainActor
    struct RecipeEnv {
        let app: XCUIApplication
        let lang: String
        let name: String
        let test: V7ScreenshotTests
        /// V7_SHOT_DUMP 设了才存无障碍树附件（排错用）。
        let dumps: Bool

        func t(_ zh: String, _ en: String) -> String { lang == "en" ? en : zh }

        /// 系统主屏（`onHome` 的配方用）。
        var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

        func pause(_ seconds: TimeInterval) {
            _ = XCTWaiter.wait(for: [XCTestExpectation(description: "等 \(seconds) 秒")], timeout: seconds)
        }

        /// 标签含这段字的东西（不分种类）。
        func element(containing text: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        }

        /// 标签恰好是这段字的东西（不分种类）。
        func element(exactly text: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", text)).firstMatch
        }

        func button(containing text: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        }

        func button(exactly text: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label == %@", text)).firstMatch
        }

        private func drag(_ dy: CGFloat) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)))
            pause(0.6)
        }

        /// 把一个元素滚到点得到的地方（XCUITest 不会替 SwiftUI 的 ScrollView 自动滚）。能点返回 true。
        func reveal(_ element: XCUIElement) -> Bool {
            let top: CGFloat = 130
            let bottom = app.frame.maxY - 150
            for _ in 0..<10 {
                guard element.exists else { drag(-300); continue }
                let f = element.frame
                if element.isHittable && f.minY >= top && f.maxY <= bottom { return true }
                if f.maxY > bottom {
                    drag(-min(300, f.maxY - bottom + 60))
                } else if f.minY < top {
                    drag(min(300, top - f.minY + 60))
                } else if element.isHittable {
                    return true
                } else {
                    drag(-120)
                }
            }
            return element.exists && element.isHittable
        }

        /// 等它出现、滚到能点、点一下。成功 nil；失败一句原因。
        func tap(_ element: XCUIElement, _ what: String, timeout: TimeInterval = 10) -> String? {
            guard element.waitForExistence(timeout: timeout) else { return "要点的「\(what)」没出现" }
            guard reveal(element) else { return "「\(what)」出现了但点不到（被盖住或滚不进来）" }
            element.tap()
            pause(1)
            step("点了\(what)")
            return nil
        }

        /// 长按（出菜单）。
        func longPress(_ element: XCUIElement, _ what: String, timeout: TimeInterval = 10) -> String? {
            guard element.waitForExistence(timeout: timeout) else { return "要长按的「\(what)」没出现" }
            guard reveal(element) else { return "「\(what)」出现了但点不到（被盖住或滚不进来）" }
            element.press(forDuration: 1.2)
            pause(1)
            step("长按了\(what)")
            return nil
        }

        /// 目标页上那个认得出它的元素：等到了 nil；等不到一句原因。
        func expect(_ element: XCUIElement, _ what: String, timeout: TimeInterval = 15) -> String? {
            guard element.waitForExistence(timeout: timeout) else {
                return "等了 \(Int(timeout)) 秒，目标页上的「\(what)」没出现"
            }
            step("到了\(what)")
            return nil
        }

        /// 掌柜条（街区底下那一格输入框）里打一句、回车发送。
        func say(_ text: String) -> String? {
            let field = app.textFields.firstMatch
            guard field.waitForExistence(timeout: 10) else { return "掌柜条的输入框没出现" }
            field.tap()
            pause(0.5)
            field.typeText(text)
            let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: field)
            _ = XCTWaiter.wait(for: [typed], timeout: 5)
            field.typeText("\n")
            pause(1.5)
            step("说了一句")
            return nil
        }

        /// 掌柜条里已有的字先删光，再打一句（新手引导第二步里条里预填着「星巴克 4.6」）。
        func replaceAndSay(_ text: String) -> String? {
            let field = app.textFields.firstMatch
            guard field.waitForExistence(timeout: 10) else { return "掌柜条的输入框没出现" }
            field.tap()
            pause(0.8)
            let current = (field.value as? String) ?? ""
            if !current.isEmpty {
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2))
                pause(0.3)
            }
            return say(text)
        }

        func step(_ label: String) { if dumps { dump(label) } }

        /// `onHome` 的配方截完之后把主屏还原：取消锁屏编辑（不保存）、收起小组件画廊 / 抖动状态，回到主屏。
        func restoreHome() {
            let sb = springboard
            for _ in 0..<3 {
                let close = sb.buttons.matching(NSPredicate(format: "label ==[c] %@", "close")).firstMatch
                if close.exists && close.isHittable { close.tap(); pause(1.2) }
                let cancel = sb.buttons.matching(identifier: "editing-cancel").firstMatch
                if cancel.exists && cancel.isHittable { cancel.tap(); pause(1.5) }
            }
            // 锁屏编辑取消之后停在「锁屏合集」（按 home 出不去）：把 App 叫到前台再按 home，回到主屏
            app.activate()
            pause(2)
            XCUIDevice.shared.press(.home)
            pause(1.5)
            let done = sb.buttons["Done"]
            if done.exists && done.isHittable { done.tap(); pause(1) }
            XCUIDevice.shared.press(.home)
        }

        /// 排错用：V7_SHOT_DUMP 设了才把当前整屏存成附件「<名字>-<步骤>-snap」。
        func snap(_ label: String) {
            guard dumps else { return }
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = "\(name)-\(label)-snap"
            attachment.lifetime = .keepAlways
            test.add(attachment)
        }

        func dump(_ label: String, of target: XCUIApplication? = nil) {
            let attachment = XCTAttachment(string: (target ?? app).debugDescription)
            attachment.name = "\(name)-\(label)-tree"
            attachment.lifetime = .keepAlways
            test.add(attachment)
        }
    }

    /// E11 要的脚本：掌柜说一句 → 上游回一个 `show_page(sheet_reorder_shops)` → 再回一句话。
    /// 脚本的写法借 `AICloudPathSmokeUITests.Script`（⛔ 不跑真 Claude、不连网：调试口子只在 DEBUG + 夹具模式下生效）。
    static let reorderScript = AICloudPathSmokeUITests.Script.steps([
        AICloudPathSmokeUITests.Script.tools([AICloudPathSmokeUITests.Script.call("tu_pm_1", "show_page", #"{"page":"sheet_reorder_shops"}"#)]),
        AICloudPathSmokeUITests.Script.text("好，拖着排那一页打开了。"),
    ])

    /// 主屏 → 长按 → Edit → Add Widget → 搜「Smart Tally」→ 点那一行：进到系统「添加小组件」里 Smart Tally 的详情页
    /// （那一页画的就是真小组件的视图，用的是小组件自己的预览数据；系统界面是英文的，小组件里的字也跟系统走）。
    /// 成功 nil。⛔ 不点「Add Widget」：主屏不改。
    @MainActor
    static func openWidgetGallery(_ e: RecipeEnv) -> String? {
        let sb = e.springboard
        sb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.795)).press(forDuration: 1.6)
        e.pause(1.5)
        let edit = sb.buttons["Edit"]
        guard edit.waitForExistence(timeout: 5) else { return "长按主屏之后没出现 Edit 钮" }
        edit.tap()
        e.pause(1.2)
        let add = sb.buttons["Add Widget"]
        guard add.waitForExistence(timeout: 5) else { return "没出现 Add Widget 菜单项" }
        add.tap()
        e.pause(2.5)
        let search = sb.searchFields.firstMatch
        guard search.waitForExistence(timeout: 5) else { return "小组件画廊里没出现搜索框" }
        search.tap()
        e.pause(0.8)
        search.typeText("Smart Tally")
        e.pause(2)
        let cell = sb.cells["Smart Tally"]
        guard cell.waitForExistence(timeout: 5) else { return "搜「Smart Tally」没找到那一行" }
        cell.tap()
        e.pause(2.5)
        let widget = sb.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Smart Tally, ")).firstMatch
        guard widget.waitForExistence(timeout: 8) else { return "没进到 Smart Tally 的小组件详情页" }
        return nil
    }

    /// 小组件画廊里的第 `index` 页（0 起）：照 `openWidgetGallery` 进到详情页，往左翻 `index` 次，认出页上的小组件是 `kind` / `size`。
    static func widgetPage(_ index: Int, kind: String, size: String) -> Recipe {
        Recipe(start: "01-street", onHome: true) { e in
            if let why = openWidgetGallery(e) { return why }
            let sb = e.springboard
            for _ in 0..<index {
                sb.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.55))
                    .press(forDuration: 0.05, thenDragTo: sb.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.55)))
                e.pause(1.2)
            }
            let widget = sb.buttons.matching(NSPredicate(format: "label == %@ AND value CONTAINS %@", "Smart Tally, " + kind, size)).firstMatch
            return e.expect(widget, "画廊第 \(index + 1) 页的小组件（\(kind) · \(size)）", timeout: 5)
        }
    }

    /// 锁屏小组件挑选单里 Smart Tally 的第 `index` 页（0 起，共 3 页）：锁屏 → 长按 → Customise → 点时钟下面那一格 → 把半屏的挑选单拉满、
    /// 滑到「Smart Tally」那一行点开 → 往左翻 `index` 次，认出页上的标题是 `title`。⛔ 不点「Done」：锁屏不改。
    static func lockWidgetPage(_ index: Int, title: String) -> Recipe {
        Recipe(start: "01-street", onHome: true) { e in
            let sb = e.springboard
            XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
            e.pause(2)
            XCUIDevice.shared.press(.home)
            e.pause(2)
            sb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).press(forDuration: 2)
            e.pause(2)
            let customise = sb.buttons.matching(identifier: "posterboard-customize-button").firstMatch
            guard customise.waitForExistence(timeout: 5) else { return "长按锁屏之后没出现 Customise" }
            customise.tap()
            e.pause(2)
            let grouped = sb.buttons.matching(identifier: "grouped-widgets-reticle-view").firstMatch
            guard grouped.waitForExistence(timeout: 5) else { return "没出现时钟下面那一格小组件区" }
            grouped.tap()
            e.pause(2.5)
            let grabber = sb.buttons["Sheet Grabber"].firstMatch
            if grabber.waitForExistence(timeout: 3) {
                grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                    .press(forDuration: 0.1, thenDragTo: sb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)))
                e.pause(1.5)
            }
            let cell = sb.cells["Smart Tally"]
            var tries = 0
            while !(cell.exists && cell.isHittable) && tries < 10 {
                sb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                    .press(forDuration: 0.1, thenDragTo: sb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
                e.pause(0.8)
                tries += 1
            }
            guard cell.exists && cell.isHittable else { return "挑选单里没找到 Smart Tally 那一行" }
            cell.tap()
            e.pause(2.5)
            for _ in 0..<index {
                sb.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.55))
                    .press(forDuration: 0.05, thenDragTo: sb.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.55)))
                e.pause(1.2)
            }
            // 标题不是单独的无障碍元素：认「第 N 页 / 共 3 页」的页码，再认这一页上点得到的那个小组件（别的页的小组件在屏外、点不到）。
            let indicator = sb.pageIndicators.matching(NSPredicate(format: "value CONTAINS %@", "page \(index + 1) of 3")).firstMatch
            if let why = e.expect(indicator, "锁屏小组件详情页的页码（第 \(index + 1) 页 / 共 3 页）", timeout: 5) { return why }
            let candidates = sb.buttons.matching(NSPredicate(format: "label == %@", "Smart Tally, " + title))
            for _ in 0..<10 {
                if candidates.allElementsBoundByIndex.contains(where: { $0.isHittable }) { return nil }
                e.pause(0.5)
            }
            return "等了 5 秒，锁屏小组件详情页第 \(index + 1) 页上点得到的小组件（\(title)）没出现"
        }
    }

    /// 配方表。键 = 配方 id（`pm-` 开头，每个只出现一次）；值 = 起点 + 怎么点。
    static let recipes: [String: Recipe] = [

        // A24 记一张欠条：钱庄借还页（A19）右上 ＋。
        "pm-a24-add-iou": Recipe(start: "20-bank") { e in
            if let why = e.tap(e.app.buttons["plus"], "右上 ＋") { return why }
            let title = e.t("记一张欠条", "New IOU")
            return e.expect(e.element(exactly: title), title)
        },

        // C7 鞋盒小票的报税备注：鞋盒（C5）长按一行 →「写一句报税备注」。
        "pm-c7-tax-note": Recipe(start: "65-taxbox") { e in
            // 鞋盒里一行小票的无障碍标签形如「11.23, Nando's, 税, 吃饭 · 和客户吃饭, 24.50」：「月.日, 」打头（街区的小票行是「时:分, 」）。
            let row = e.app.buttons.matching(NSPredicate(format: "label MATCHES %@", "^[0-9]{2}\\.[0-9]{2}, .*")).firstMatch
            if let why = e.longPress(row, "鞋盒里的一行小票") { return why }
            let item = e.t("写一句报税备注", "Add a tax note")
            if let why = e.tap(e.button(exactly: item), item) { return why }
            let title = e.t("报税备注 · ", "Tax note · ")
            return e.expect(e.element(containing: title), title + "…（弹层标题）")
        },

        // C10 发票照片全屏看：保修件弹层（C9，洗衣机已补发票照片）PHOTO 那一行的「看」。
        "pm-c10-invoice-photo": Recipe(start: "68-warranty-item") { e in
            let photo = e.t("发票照片", "Invoice photo")
            if let why = e.tap(e.button(containing: photo), "PHOTO 那一行") { return why }
            let remove = e.t("不要了", "Remove")
            return e.expect(e.button(exactly: remove), "全屏看照片里的「\(remove)」")
        },

        // D4 确认小票（弹层版）：新手引导第二步（G2）的掌柜条说一句要改账的话（新手引导里走老路，结果是提案就弹确认小票）。
        "pm-d4-confirm-sheet": Recipe(start: "54-ob-say") { e in
            if let why = e.replaceAndSay(e.t("咖啡额度 150", "coffee limit 150")) { return why }
            let cancel = e.t("算了", "Never mind")
            return e.expect(e.button(exactly: cancel), "确认小票上的「\(cancel)」")
        },

        // H1–H4 小组件（App 外）：模拟器不让往主屏放小组件、App 组也没有（本地构建没签名），所以拍系统「添加小组件」画廊里 Smart Tally 的详情页：
        // 页里那张就是真小组件的视图（小组件自己的预览数据：稿图 69 那一刻）。画廊的页序：街区 小 / 中 / 大 → 记一笔 小 → 钱庄 中 → 本月已花 小 / 中。
        "pm-h1-street-small": widgetPage(0, kind: "Street", size: "Small"),
        "pm-h1-street-medium": widgetPage(1, kind: "Street", size: "Medium"),
        "pm-h1-street-large": widgetPage(2, kind: "Street", size: "Large"),
        "pm-h2-say": widgetPage(3, kind: "Log", size: "Small"),
        "pm-h3-bank": widgetPage(4, kind: "Bank", size: "Medium"),
        "pm-h4-month-small": widgetPage(5, kind: "Spent this month", size: "Small"),
        "pm-h4-month-medium": widgetPage(6, kind: "Spent this month", size: "Medium"),

        // H4（锁屏长条）/ H5 / H6 锁屏小组件：锁屏 → 长按 → Customise → 点时钟下面那一格「Add Widget」→ 挑选单里 Smart Tally 的详情页（锁屏版画廊，一共 3 页）。
        // 页序：本月已花（圆 + 长条）→ 今天 · 锁屏（圆）→ 章 · 今天（圆）。一行（inline）的那种要从时钟上面那一行挑，没拍。
        "pm-h4-lock-month": lockWidgetPage(0, title: "Spent this month"),
        "pm-h5-lock-today": lockWidgetPage(1, title: "Today · Lock Screen"),
        "pm-h6-lock-stamps": lockWidgetPage(2, title: "Stamps today"),

        // H7 通知（22:00 收摊那一条）：靠调试启动参数 `-v7DebugCloseNoticeIn 30`（DEBUG + 夹具模式；见文件头）让 App 自己排一条真的收摊通知、排好之后 30 秒响。
        // 为什么是 30 秒：权限已给过（第二趟起）时 App 一起来就排了，而测试这头先要等 `wait`、再等一会儿看有没有权限框、才按 Home；
        // 10 秒时（2026-12-05 实测）通知在测试还没退到主屏之前就响了、横幅落在 App 里，主屏上等不到。要在响之前退到主屏。
        // beforeHome：点掉 App 自己弹的通知权限框「Allow」（没弹 = 权限已给过，往下走）；run：主屏上等横幅 → 长按 → 等两颗钮出现。⛔ 一颗钮都不点。
        // 通知本体的字跟 -v7Lang 走（App 排的）；横幅、钮的外框是系统画的。
        "pm-h7-close-notice": Recipe(start: "01-street", args: ["-v7DebugCloseNoticeIn", "30"], onHome: true, beforeHome: { e in
            let allow = e.springboard.alerts.buttons.matching(NSPredicate(format: "label IN {'Allow','允许','允許'}")).firstMatch
            if allow.waitForExistence(timeout: 6) {
                allow.tap()
                e.pause(1.5)
                e.step("点了通知权限框的 Allow")
            }
            return nil
        }) { e in
            let sb = e.springboard
            let title = e.t("该收摊了", "Time to close up")
            let banner = sb.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
            if let why = e.expect(banner, "主屏上的收摊通知横幅", timeout: 45) { return why }
            banner.press(forDuration: 1.2)
            e.pause(1.5)
            let close = e.t("收摊 · 打日结单", "Close up · print day close")
            let button = sb.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", close)).firstMatch
            return e.expect(button, "长按之后露出的「☾ \(close)」钮", timeout: 8)
        },

        // E4 导出 / 备份：设置（E1）点「导出 / 备份」。
        "pm-e4-export-backup": Recipe(start: "16-settings") { e in
            let row = e.t("导出 / 备份", "Export / backup")
            if let why = e.tap(e.button(containing: row), row) { return why }
            let csv = e.t("CSV 表格", "CSV spreadsheet")
            return e.expect(e.element(containing: csv), csv)
        },

        // E5 主币种：设置（E1）点「主币种」（普通的样子，不是掌柜预选的）。
        "pm-e5-home-currency": Recipe(start: "16-settings") { e in
            let row = e.t("主币种 · ", "Main currency · ")
            if let why = e.tap(e.button(containing: row), "主币种那一行") { return why }
            let title = e.t("主币种 · 主街的币种", "Main currency")
            return e.expect(e.element(exactly: title), title)
        },

        // E7 开源许可：关于（E6）点「开源许可」。
        "pm-e7-licenses": Recipe(start: "72-about") { e in
            let row = e.t("开源许可", "Open-source licences")
            if let why = e.tap(e.button(containing: row), row) { return why }
            return e.expect(e.element(containing: "SIL Open Font License"), "SIL Open Font License（弹层副标题）")
        },

        // E11 拖着排（弹层版）：界面上没入口，只有掌柜带去。云端那一路的脚本化假上游回一个 show_page(sheet_reorder_shops)。
        "pm-e11-reorder-sheet": Recipe(start: "01-street", env: ["ST_DEBUG_ASSISTANT_SCRIPT": reorderScript]) { e in
            let tally = e.app.descendants(matching: .any).matching(identifier: "smoke2.transport").firstMatch
            guard tally.waitForExistence(timeout: 10), tally.label.contains("bad=-") else {
                return "调试口子的计数标签没出现或脚本没解析成功（口子没生效？）"
            }
            if let why = e.say(e.t("把店的顺序排一下", "Put the shops in a new order")) { return why }
            let accept = e.t("好，可以", "OK, go ahead")
            if let why = e.tap(e.button(containing: accept), "同意卡上的「\(accept)」", timeout: 15) { return why }
            let sub = e.t("按住右边的拖手拖", "Hold the handle and drag")
            return e.expect(e.element(containing: sub), "拖着排弹层的副标题", timeout: 40)
        },

        // E19 账单的「金额」填写弹层：改一条（28 · 房租）+ 现成的调试启动参数 -v7U9Sheet amount。
        "pm-e19-bill-amount": Recipe(start: "28-bill", args: ["-v7U9Sheet", "amount"]) { e in
            let sub = e.t("下一张起按新的打", "applies from the next one")
            return e.expect(e.element(containing: sub), "金额弹层的副标题")
        },

        // G5 选主币种（引导里）：53 + 现成的 -v7U11Sheet currency。
        "pm-g5-currency": Recipe(start: "53-ob-start", args: ["-v7U11Sheet", "currency"]) { e in
            let title = e.t("主街的币种", "Main street currency")
            return e.expect(e.element(exactly: title), title)
        },

        // G6 导入没成：53 + 现成的 -v7U11Sheet failed。
        "pm-g6-import-failed": Recipe(start: "53-ob-start", args: ["-v7U11Sheet", "failed"]) { e in
            let title = e.t("没导进来", "Not imported")
            return e.expect(e.element(exactly: title), title)
        },

        // G7 换掉手机上的账？：53 + 现成的 -v7U11Sheet replace。
        "pm-g7-replace": Recipe(start: "53-ob-start", args: ["-v7U11Sheet", "replace"]) { e in
            let title = e.t("用这份备份换掉手机上的账？", "Replace the books on this phone?")
            return e.expect(e.element(exactly: title), title)
        },

        // E27–E31 盖在新手引导第一步（G1）上的样子（账本没打开时从「导入备份」来；题 431）：53 + 现成的 -v7U11Sheet rebuild / rebuilt / opensNow /
        // notRebuilt / restoreFailed（只在 DEBUG；一进引导第一步就摆出恢复页那一套弹层，样子同设置里那几张，只是底下是 G1）。认目标 = 弹层标题。
        "pm-g1-rebuild": Recipe(start: "53-ob-start", args: ["-v7U11Sheet", "rebuild"]) { e in
            let title = e.t("用这份备份重建账本？", "Rebuild the ledger from this backup?")
            return e.expect(e.element(exactly: title), title)
        },
        "pm-g1-rebuilt": Recipe(start: "53-ob-start", args: ["-v7U11Sheet", "rebuilt"]) { e in
            let title = e.t("重建好了。", "Rebuilt.")
            return e.expect(e.element(exactly: title), title)
        },
        "pm-g1-opens-now": Recipe(start: "53-ob-start", args: ["-v7U11Sheet", "opensNow"]) { e in
            let title = e.t("这回账本打得开了，什么都没动。", "The ledger opened this time, so nothing was changed.")
            return e.expect(e.element(exactly: title), title)
        },
        "pm-g1-not-rebuilt": Recipe(start: "53-ob-start", args: ["-v7U11Sheet", "notRebuilt"]) { e in
            let title = e.t("没重建成。", "Rebuild failed.")
            return e.expect(e.element(exactly: title), title)
        },
        "pm-g1-restore-failed": Recipe(start: "53-ob-start", args: ["-v7U11Sheet", "restoreFailed"]) { e in
            let title = e.t("没导进来", "Not imported")
            return e.expect(e.element(exactly: title), title)
        },

        // D18 账本没打开时钉在掌柜条上面的去处条 · 掌柜页（稿图 222）：账本要真降级 = 现成的调试启动参数 -v7ForceDegraded 1
        // （只在 DEBUG 构建里有，压过夹具：库是空的内存库并记成降级，去处条才会出来）。认出目标 = 去处条自己的无障碍标识（RestoreDock.identifier）。
        "pm-d18-ledger-down-keeper": Recipe(start: "222-ledger-down-keeper", args: ["-v7ForceDegraded", "1"]) { e in
            let dock = e.app.descendants(matching: .any).matching(identifier: "restoreBackup.dock").firstMatch
            return e.expect(dock, "账本没打开时的去处条")
        },

        // D18 同上 · 街区页（稿图 223；告示、账本的根页上是同一条钉在同一个地方）。
        "pm-d18-ledger-down-street": Recipe(start: "223-ledger-down-street", args: ["-v7ForceDegraded", "1"]) { e in
            let dock = e.app.descendants(matching: .any).matching(identifier: "restoreBackup.dock").firstMatch
            return e.expect(dock, "账本没打开时的去处条")
        },
    ]
}
