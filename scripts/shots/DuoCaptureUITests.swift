import XCTest
import UIKit

/// iPhone Duo 版式实截量具（2026-10-31，Duo 适配批）。
/// ⛔ 只临时拷进 financeUITests/ 跑（`scripts/shots/duo-capture.sh` 会拷进隔离源码树），拍完即删，不进 target。
///
/// 写法照 `AuditShotsUITests.final.swift`（同目录）：每个 test 一个新进程、找不到入口就**照样拍一张**
/// 名字带 `-missing`、原因写进同名 `-state`。与它不同的三处：
/// ① **不按序号点 tab**：Duo 合上 / 横放时系统 tab bar 竖排在后缘，按标题找（找不到才退回序号），
///    所以换语言也不抖；
/// ② 每一帧除截图外再存一份 AX 树（`-ax`）与一份几何 JSON（`-state.json`：窗口、系统栏、导航栏、
///    键盘、横向被窗口边裁掉的元素、可点但小于 44pt 的按钮、落在竖栏下面的可点元素）——
///    分诊靠这份 JSON 定位，⛔ 别只看图；
/// ③ ⛔ 不碰端侧模型：记账助手那一屏只打字不发送，也不点 chips。
///
/// 姿态 / 语言 / 字号由外面传（`TEST_RUNNER_DUO_POSE` / `TEST_RUNNER_DUO_LANG` / `TEST_RUNNER_DUO_AX5`），
/// 浅暗由外面 `simctl ui <udid> appearance` 切 —— 测试本身不改设备状态（旋转那一条除外，拍完转回竖放）。
final class DuoCaptureUITests: XCTestCase {

    override func setUpWithError() throws { continueAfterFailure = true }

    // MARK: - 配置

    private var env: [String: String] { ProcessInfo.processInfo.environment }
    private var pose: String { env["DUO_POSE"] ?? "unknown" }
    private var lang: String { env["DUO_LANG"] ?? "en" }
    private var ax5: Bool { env["DUO_AX5"] == "1" }

    /// ⚠️ `-didFirstRun` / `-appLockEnabled` 只出现一次：参数域里同一个键给两遍，取哪一遍没有在案依据。
    private func args(seed: String? = nil, modules: Bool = false, firstRunDone: Bool = true,
                      appLock: Bool = false, extra: [String] = []) -> [String] {
        var a = ["-didFirstRun", firstRunDone ? "YES" : "NO", "-appLockEnabled", appLock ? "YES" : "NO",
                 "-homeCurrency", "GBP",
                 "-ledgerFlowEverRan", "YES", "-rowDensity", "standard", "-amountPrivacyBlur", "NO",
                 "-monthPeriodStartDay", "1", "-reviewAIRemark", "NO"]
        if lang == "en" {
            a += ["-appLanguage", "en", "-AppleLanguages", "(en-GB)", "-AppleLocale", "en_GB"]
        } else {
            a += ["-appLanguage", lang, "-AppleLanguages", "(\(lang))"]
        }
        if ax5 { a += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        if modules {
            a += ["-module.savingsGoal", "YES", "-module.storedValue", "YES", "-module.iouLedger", "YES",
                  "-module.expenseClaims", "YES", "-module.tallyCounter", "YES", "-module.relationsLedger", "YES",
                  "-module.subscriptionOverview", "YES", "-monthlyBudgetAmount", "600", "-savingsGoalAmount", "1000"]
        }
        if let seed { a += ["-uiTestSeedLedger", seed] }
        return a + extra
    }

    private func t(_ zh: String, _ en: String) -> String { lang == "en" ? en : zh }

    private func launch(_ arguments: [String], waitForTabs: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launchEnvironment["TZ"] = "Europe/London"
        app.launchForUITesting()
        if waitForTabs, !tabButton(0, in: app).waitForExistence(timeout: 90) {
            note("00-launch-state", "first tab button not found after 90s; pose \(pose)")
        }
        return app
    }

    // MARK: - 附件

    private func keep(_ attachment: XCTAttachment, _ name: String) {
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func note(_ name: String, _ text: String) {
        keep(XCTAttachment(string: text), name)
    }

    private func frameDict(_ r: CGRect) -> [String: Double] {
        ["x": Double(r.minX), "y": Double(r.minY), "w": Double(r.width), "h": Double(r.height)]
    }

    private func describe(_ e: XCUIElement) -> [String: Any] {
        var d: [String: Any] = [:]
        d["id"] = e.identifier
        d["label"] = String(e.label.prefix(80))
        d["frame"] = frameDict(e.frame)
        return d
    }

    /// 一帧 = 截图 + AX 树 + 几何 JSON。名字形如 `12-detail`；外面的脚本再按姿态 / 语言 / 字号 / 外观加前缀。
    private func capture(_ app: XCUIApplication, _ name: String, settle: UInt32 = 1) {
        sleep(settle)
        keep(XCTAttachment(screenshot: app.screenshot()), name)
        keep(XCTAttachment(string: app.debugDescription), name + "-ax")
        let window = app.windows.firstMatch.frame
        // ⚠️ Duo 合上时系统那条栏在无障碍树里**不是** tab bar：后缘一整列（导航栏尾部按钮 + 四个 tab）
        //   挂在一个铺满整窗的 `Toolbar` 下面（2026-10-31 外屏实测）⇒ 竖栏的位置拿 tab 按钮的 frame 算。
        let tabFrames: [CGRect] = (0..<4).map { tabButton($0, in: app) }.filter(\.exists).map(\.frame)
        let columnMinX = trailingColumnMinX(app)
        // ⚠️ 逐键赋值、每一格先落成有类型的局部量：整块字典字面量（异构值 + 三元）让本机 swiftc
        //    直接「failed to produce diagnostic」（2026-10-31 实撞，第一版构建就红在这里）。
        var state: [String: Any] = [:]
        state["frame"] = name
        state["pose"] = pose
        state["lang"] = lang
        state["ax5"] = ax5
        state["window"] = frameDict(window)
        state["screens"] = XCUIScreen.screens.count
        state["orientation"] = XCUIDevice.shared.orientation.rawValue
        state["tabButtons"] = tabFrames.map { frameDict($0) }
        state["trailingColumnMinX"] = columnMinX.map { Double($0) } ?? -1
        let navigationBars: [[String: Any]] = app.navigationBars.allElementsBoundByIndex.prefix(4).map { describe($0) }
        let toolbars: [[String: Any]] = app.toolbars.allElementsBoundByIndex.prefix(4).map { describe($0) }
        let keyboards: [[String: Any]] = app.keyboards.allElementsBoundByIndex.prefix(2).map { describe($0) }
        let sheets: [[String: Any]] = app.sheets.allElementsBoundByIndex.prefix(2).map { describe($0) }
        state["navigationBars"] = navigationBars
        state["toolbars"] = toolbars
        state["keyboards"] = keyboards
        state["sheets"] = sheets
        // 横向被窗口边裁掉（竖向是滚动，不算）：与窗口相交、却越过左右边。
        let texts: [XCUIElement] = Array(app.descendants(matching: .staticText).allElementsBoundByIndex.prefix(250))
        let buttons: [XCUIElement] = Array(app.buttons.allElementsBoundByIndex.prefix(250))
        let candidates: [XCUIElement] = texts + buttons
        var clipped: [[String: Any]] = []
        var smallTargets: [[String: Any]] = []
        var underBar: [[String: Any]] = []
        for e in candidates {
            let f = e.frame
            guard f.width > 0, f.height > 0, f.intersects(window) else { continue }
            if f.minX < window.minX - 0.5 || f.maxX > window.maxX + 0.5 { clipped.append(describe(e)) }
            if e.elementType == .button, e.isHittable {
                if f.width < 44 || f.height < 44 { smallTargets.append(describe(e)) }
                if let edge = columnMinX, f.minX < edge - 1, f.maxX > edge + 1 { underBar.append(describe(e)) }
            }
        }
        state["clippedHorizontally"] = Array(clipped.prefix(40))
        state["hittableButtonsUnder44"] = Array(smallTargets.prefix(40))
        state["hittableButtonsCrossingTrailingColumn"] = Array(underBar.prefix(40))
        if let data = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]) {
            keep(XCTAttachment(data: data, uniformTypeIdentifier: "public.json"), name + "-state.json")
        }
    }

    // MARK: - 导航

    private func byID(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func button(label candidates: [String], in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label IN %@", candidates)).firstMatch
    }

    private func buttonPrefix(_ prefixes: [String], in app: XCUIApplication) -> XCUIElement {
        let parts = prefixes.map { NSPredicate(format: "label BEGINSWITH %@", $0) }
        return app.buttons.matching(NSCompoundPredicate(orPredicateWithSubpredicates: parts)).firstMatch
    }

    /// tab 的 SF Symbol 名 = 系统给那颗按钮的 identifier（`ContentView.mainTabs`），不随语言变。
    private static let tabSymbols = ["list.bullet.rectangle.portrait", "chart.pie", "gearshape", "wallet.bifold"]

    private func tabButton(_ index: Int, in app: XCUIApplication) -> XCUIElement {
        let titles = [t("账单", "Transactions"), t("分析", "Analysis"), t("设置", "Settings"), t("钱包", "Wallet")]
        let byTitle = app.buttons.matching(NSPredicate(format: "label == %@", titles[index])).firstMatch
        return byTitle.exists ? byTitle : app.buttons[Self.tabSymbols[index]].firstMatch
    }

    /// 点 tab：按标题 / SF Symbol 找按钮（⛔ 不靠 `app.tabBars` —— Duo 合上时它不存在）。
    @discardableResult
    private func openTab(_ index: Int, _ app: XCUIApplication) -> Bool {
        let target = tabButton(index, in: app)
        guard target.waitForExistence(timeout: 20) else { note("tab-\(index)-state", "tab \(index) button missing"); return false }
        target.tap()
        sleep(2)
        return true
    }

    /// 后缘竖栏的左缘：四颗 tab 里最靠左的 x，且在窗口右半边才算（横排底栏 / 没有 tab 时返回 nil）。
    private func trailingColumnMinX(_ app: XCUIApplication) -> CGFloat? {
        let window = app.windows.firstMatch.frame
        let xs = (0..<4).map { tabButton($0, in: app) }.filter(\.exists).map(\.frame.minX)
        guard let minX = xs.min(), minX > window.midX else { return nil }
        return minX
    }

    /// 内容区的竖向中线（竖栏在后缘时别把手势起点落在竖栏上）。
    private func contentMidX(_ app: XCUIApplication) -> CGFloat {
        let window = app.windows.firstMatch.frame
        if let edge = trailingColumnMinX(app) { return (window.minX + edge) / 2 }
        return window.midX
    }

    private func drag(_ app: XCUIApplication, fromY: CGFloat, toY: CGFloat) {
        let window = app.windows.firstMatch.frame
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let x = contentMidX(app) - window.minX
        origin.withOffset(CGVector(dx: x, dy: fromY - window.minY))
            .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: x, dy: toY - window.minY)))
    }

    /// 把元素滑进「点得稳」的位置：可点、中线在导航栏以下、横排底栏 / 键盘以上。
    @discardableResult
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 8) -> Bool {
        for _ in 0..<swipes {
            let window = app.windows.firstMatch.frame
            let top = app.navigationBars.allElementsBoundByIndex.map(\.frame.maxY).max() ?? window.minY
            var bottom = window.maxY
            // 横排底栏（普通 iPhone / 内屏竖放可能）：按 tab 按钮的上缘让开；竖栏不占底边。
            if trailingColumnMinX(app) == nil, let top0 = (0..<4).map({ tabButton($0, in: app) }).filter(\.exists)
                .map(\.frame.minY).min(), top0 > window.midY { bottom = min(bottom, top0) }
            if app.keyboards.firstMatch.exists { bottom = min(bottom, app.keyboards.firstMatch.frame.minY) }
            if element.exists, element.isHittable, element.frame.midY > top, element.frame.midY < bottom { return true }
            guard bottom - top > 80 else { return element.exists && element.isHittable }
            drag(app, fromY: top + (bottom - top) * 0.78, toY: top + (bottom - top) * 0.25)
            sleep(1)
        }
        return element.exists && element.isHittable
    }

    private func scrollShot(_ app: XCUIApplication, _ name: String) {
        let window = app.windows.firstMatch.frame
        drag(app, fromY: window.minY + window.height * 0.78, toY: window.minY + window.height * 0.28)
        capture(app, name, settle: 2)
    }

    private func dismissKeyboard(_ app: XCUIApplication) {
        for (from, to) in [(0.50, 0.80), (0.45, 0.90)] {
            guard app.keyboards.count > 0 else { break }
            let window = app.windows.firstMatch.frame
            drag(app, fromY: window.minY + window.height * from, toY: window.minY + window.height * to)
            sleep(1)
        }
    }

    private func closeSheet(_ app: XCUIApplication) {
        let close = button(label: ["Close", "关闭", "Cancel", "取消", "Done", "完成"], in: app)
        if close.exists { close.tap(); sleep(2) }
    }

    private func openFromSettings(_ app: XCUIApplication, row: XCUIElement, name: String) -> Bool {
        openTab(2, app)
        guard reveal(row, in: app, swipes: 10) else {
            note(name + "-state", "row not found / not hittable")
            capture(app, name + "-missing")
            return false
        }
        row.tap()
        sleep(2)
        return true
    }

    // MARK: - 00 首启（只在刚装好的机上出现）

    func test00_FirstRunIfPristine() {
        let app = launch(args(firstRunDone: false), waitForTabs: false)
        let welcome = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@",
                                                           "Welcome to", "欢迎使用")).firstMatch
        if welcome.waitForExistence(timeout: 20) {
            capture(app, "00-first-run", settle: 2)
            scrollShot(app, "00b-first-run-scroll")
        } else {
            note("00-first-run-state", "first-run screen not shown (categories already exist on this install)")
        }
    }

    // MARK: - 01–02 播种（之后的 test 不再播种，账留在库里）

    func test01_SeedHistory() {
        let app = launch(args(seed: "perf1000"))
        openTab(0, app)
        sleep(4)
        capture(app, "01-ledger-perf1000", settle: 2)
    }

    func test02_SeedModules() {
        let app = launch(args(seed: "rmModules", modules: true))
        openTab(0, app)
        capture(app, "02-ledger-modules", settle: 3)
    }

    // MARK: - 10 账单

    func test10_Ledger() {
        let app = launch(args(modules: true))
        openTab(0, app)
        capture(app, "10-ledger-top", settle: 3)
        scrollShot(app, "10b-ledger-scroll1")
        scrollShot(app, "10c-ledger-scroll2")
    }

    func test11_LedgerSearch() {
        let app = launch(args())
        openTab(0, app)
        let search = app.navigationBars.buttons.matching(NSPredicate(format: "label IN %@", ["Search", "搜索"])).firstMatch
        guard search.waitForExistence(timeout: 10) else {
            note("11-search-state", "search button not found in navigation bars")
            capture(app, "11-search-missing"); return
        }
        search.tap()
        let field = app.searchFields.firstMatch
        guard field.waitForExistence(timeout: 5) else { capture(app, "11-search-nofield"); return }
        field.tap()
        field.typeText("Tesco")
        capture(app, "11-search-results-keyboard", settle: 2)
        dismissKeyboard(app)
        capture(app, "11b-search-results")
    }

    func test12_Detail() {
        let app = launch(args())
        openTab(0, app)
        let row = byID("bill-row", in: app)
        guard reveal(row, in: app, swipes: 3) else { capture(app, "12-detail-missing"); return }
        row.tap()
        capture(app, "12-detail", settle: 2)
        scrollShot(app, "12b-detail-scroll")
    }

    func test13_AddForm() {
        let app = launch(args(modules: true))
        openTab(0, app)
        let add = button(label: ["Add transaction", "记一笔"], in: app)
        guard add.waitForExistence(timeout: 10) else { capture(app, "13-add-form-missing"); return }
        add.tap()
        capture(app, "13-add-form-keyboard", settle: 3)
        dismissKeyboard(app)
        capture(app, "13b-add-form-plain")
        let more = byID("more-fields-row", in: app)
        if reveal(more, in: app, swipes: 3) {
            more.tap()
            capture(app, "13c-add-form-more")
            scrollShot(app, "13d-add-form-more-scroll")
        } else {
            note("13c-state", "more-fields-row not found")
        }
        let date = byID("ledger-date-value", in: app)
        if reveal(date, in: app, swipes: 3) {
            date.tap()
            capture(app, "13e-add-form-date")
        }
    }

    func test14_CategorySheet() {
        let app = launch(args())
        openTab(0, app)
        let row = byID("bill-row", in: app)
        guard reveal(row, in: app, swipes: 3) else { capture(app, "14-category-sheet-missing"); return }
        row.swipeRight()
        let title = t("修改分类", "Edit Category")
        if !app.navigationBars[title].waitForExistence(timeout: 2) {
            let action = app.buttons[title].firstMatch
            if action.waitForExistence(timeout: 5) { action.tap() }
        }
        capture(app, app.navigationBars[title].waitForExistence(timeout: 5) ? "14-category-sheet" : "14-category-sheet-missing",
                settle: 2)
    }

    func test15_CurrencyBreakdown() {
        let app = launch(args())
        openTab(0, app)
        let noteButton = byID("overview-rate-note", in: app)
        guard noteButton.waitForExistence(timeout: 20) else {
            note("15-state", "overview-rate-note not found (stacked tier: rate table not in yet?)")
            capture(app, "15-currency-breakdown-nosheet"); return
        }
        noteButton.tap()
        capture(app, "15-currency-breakdown", settle: 2)
    }

    /// 竖栏里那颗「＋」的触区：AX 框只有 ~25×36（2026-10-31 外屏实测），外面套着一圈 48×48 的玻璃圆。
    /// 点玻璃圆内、AX 框外的一点（左下角往里 4pt），看记一笔 sheet 开不开 ⇒ 判定触区是不是 ≥ 44pt。
    /// ⚠️ 只记录、不断言：这是系统容器的行为，普通 iPhone 顶栏上同一颗钮的 AX 框也一样小（不是 Duo 才有）。
    func test16_TrailingColumnHitProbe() {
        let app = launch(args())
        openTab(0, app)
        let add = button(label: ["Add transaction", "记一笔"], in: app)
        guard add.waitForExistence(timeout: 10) else { note("16-probe-state", "add button missing"); return }
        let f = add.frame
        let container = CGRect(x: f.midX - 24, y: f.midY - 24, width: 48, height: 48)
        let point = CGPoint(x: container.minX + 4, y: container.maxY - 4)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let window = app.windows.firstMatch.frame
        origin.withOffset(CGVector(dx: point.x - window.minX, dy: point.y - window.minY)).tap()
        let opened = button(label: ["Close", "关闭"], in: app).waitForExistence(timeout: 5)
        note("16-probe-state", "add AX frame \(f); tapped \(point) (inside 48pt glass, outside AX frame); sheet opened: \(opened)")
        capture(app, opened ? "16-probe-opened" : "16-probe-not-opened")
    }

    // MARK: - 20 分析

    func test20_Analysis() {
        let app = launch(args(modules: true))
        openTab(1, app)
        capture(app, "20-analysis-top", settle: 3)
        scrollShot(app, "20b-analysis-scroll1")
        scrollShot(app, "20c-analysis-scroll2")
        scrollShot(app, "20d-analysis-scroll3")
    }

    func test21_Calendar() {
        let app = launch(args())
        openTab(1, app)
        let calendar = button(label: ["Calendar", "日历"], in: app)
        guard calendar.waitForExistence(timeout: 10) else { capture(app, "21-calendar-missing"); return }
        calendar.tap()
        capture(app, "21-calendar", settle: 2)
        scrollShot(app, "21b-calendar-scroll")
    }

    func test22_Review() {
        let app = launch(args())
        openTab(1, app)
        let review = byID("analysis-review-link", in: app)
        guard reveal(review, in: app, swipes: 6) else { capture(app, "22-review-missing"); return }
        review.tap()
        capture(app, "22-review", settle: 3)
        scrollShot(app, "22b-review-scroll")
    }

    // MARK: - 30 设置

    func test30_Settings() {
        let app = launch(args())
        openTab(2, app)
        capture(app, "30-settings-top", settle: 2)
        scrollShot(app, "30b-settings-scroll1")
        scrollShot(app, "30c-settings-scroll2")
        scrollShot(app, "30d-settings-scroll3")
    }

    func test31_BudgetSheet() {
        let app = launch(args())
        let row = buttonPrefix(["Monthly budget", "月度预算"], in: app)
        guard openFromSettings(app, row: row, name: "31-budget-sheet") else { return }
        capture(app, "31-budget-sheet", settle: 2)
    }

    func test32_ExportFlow() {
        let app = launch(args())
        let row = buttonPrefix(["Export ledger", "导出账本"], in: app)
        guard openFromSettings(app, row: row, name: "32-export") else { return }
        capture(app, "32-export-dialog", settle: 1)
        let json = buttonPrefix(["Full backup", "完整备份"], in: app)
        guard json.waitForExistence(timeout: 5) else { note("32b-state", "JSON option not found"); return }
        json.tap()
        capture(app, "32b-exported-sheet", settle: 3)
    }

    func test33_Recurring() {
        let app = launch(args(seed: "recurringTemplates", modules: true))
        guard openFromSettings(app, row: byID("settings-recurring-row", in: app), name: "33-recurring") else { return }
        capture(app, "33-recurring", settle: 2)
        let add = byID("recurring-add-button", in: app)
        if add.waitForExistence(timeout: 5) {
            add.tap()
            capture(app, "33b-recurring-form", settle: 3)
        }
    }

    func test34_Categories() {
        let app = launch(args())
        let row = buttonPrefix(["Categories", "分类管理"], in: app)
        guard openFromSettings(app, row: row, name: "34-categories") else { return }
        capture(app, "34-categories", settle: 2)
    }

    func test35_CategoryRules() {
        let app = launch(args())
        let row = buttonPrefix(["Category rules", "分类规则"], in: app)
        guard openFromSettings(app, row: row, name: "35-rules") else { return }
        capture(app, "35-rules", settle: 2)
    }

    func test36_Library() {
        let app = launch(args(modules: true))
        guard openFromSettings(app, row: byID("settings-module-library-row", in: app), name: "36-library") else { return }
        capture(app, "36-library", settle: 2)
        let guide = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "concept-guide-")).firstMatch
        if reveal(guide, in: app, swipes: 3) {
            guide.tap()
            capture(app, "36b-library-guide", settle: 2)
        }
    }

    func test37_Tutorial() {
        let app = launch(args())
        let row = buttonPrefix(["How to use", "使用教程"], in: app)
        guard openFromSettings(app, row: row, name: "37-tutorial") else { return }
        capture(app, "37-tutorial", settle: 2)
        scrollShot(app, "37b-tutorial-scroll")
    }

    func test38_SmartLedgerSetup() {
        let app = launch(args())
        openTab(2, app)
        let hero = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@",
                                                    "Smart Ledger", "极速记账")).firstMatch
        guard hero.waitForExistence(timeout: 10) else { capture(app, "38-smart-ledger-missing"); return }
        hero.tap()
        capture(app, "38-smart-ledger", settle: 2)
        scrollShot(app, "38b-smart-ledger-scroll")
    }

    // MARK: - 40 钱包（rmModules + 全部模块）

    func test40_Wallet() {
        let app = launch(args(modules: true))
        openTab(3, app)
        capture(app, "40-wallet", settle: 3)
        scrollShot(app, "40b-wallet-scroll")
    }

    private func openWalletRow(_ row: XCUIElement, page: String, name: String, in app: XCUIApplication) {
        openTab(3, app)
        guard reveal(row, in: app) else { capture(app, name + "-missing"); return }
        row.tap()
        capture(app, byID(page, in: app).waitForExistence(timeout: 8) ? name : name + "-missing", settle: 2)
    }

    func test41_WalletPerson() {
        let app = launch(args(modules: true))
        let person = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "wallet-person-row-")).firstMatch
        openWalletRow(person, page: "iou-counterparty-page", name: "41-wallet-person", in: app)
    }

    func test42_WalletIOU() {
        let app = launch(args(modules: true))
        openWalletRow(byID("wallet-iou-row", in: app), page: "iou-page", name: "42-wallet-iou", in: app)
    }

    func test43_WalletClaims() {
        let app = launch(args(modules: true))
        openWalletRow(byID("expense-claim-overview-row", in: app), page: "expense-claim-page",
                      name: "43-wallet-claims", in: app)
    }

    func test44_SavingsGoal() {
        let app = launch(args(modules: true))
        openTab(3, app)
        let savings = byID("wallet-savings-row", in: app)
        guard reveal(savings, in: app) else { capture(app, "44-savings-missing"); return }
        savings.tap()
        capture(app, "44-savings", settle: 2)
        let goal = byID("wallet-savings-goal-button", in: app)
        if goal.waitForExistence(timeout: 8) {
            goal.tap()
            capture(app, "44b-savings-goal-sheet", settle: 2)
        }
    }

    // MARK: - 50 记账助手（⛔ 不发送、不点 chips）

    func test50_Assistant() {
        let app = launch(args())
        openTab(0, app)
        let entry = byID("ledger-assistant-button", in: app)
        guard entry.waitForExistence(timeout: 10) else { capture(app, "50-assistant-missing"); return }
        entry.tap()
        sleep(3)
        let input = byID("assistant-input", in: app)
        let degraded = byID("assistant-catalog-row", in: app)
        let screen = input.exists ? "ready" : (degraded.exists ? "degraded" : "unknown")
        note("50-assistant-state", "screen: \(screen)")
        capture(app, "50-assistant-\(screen)")
        if input.exists {
            input.tap()
            input.typeText(t("这个月花了多少", "How much did I spend this month"))
            capture(app, "50b-assistant-typing", settle: 2)
            input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 40))
            dismissKeyboard(app)
        }
        let menu = byID("assistant-overflow-menu", in: app)
        if menu.exists {
            menu.tap()
            capture(app, "50c-assistant-menu", settle: 1)
            let catalog = buttonPrefix(["Find a feature", "找功能"], in: app)
            if catalog.waitForExistence(timeout: 3) {
                catalog.tap()
                capture(app, "50d-assistant-catalog", settle: 2)
            }
        } else if degraded.exists {
            degraded.tap()
            capture(app, "50d-assistant-catalog", settle: 2)
        }
    }

    /// 记账助手那一排 chips：横向滚动条在 Duo 合上时会伸进后缘竖列底下（滚动视图沿滚动轴自动扩进安全区，
    /// 2026-10-31 改前实测 `assistant-chips` 的 frame 是整窗 0…466）。滑到底，看最后一颗能不能完整露在竖列左边。
    /// ⛔ 不点 chip（点了会走助手路由）。
    func test51_AssistantChipsEnd() {
        let app = launch(args())
        openTab(0, app)
        let entry = byID("ledger-assistant-button", in: app)
        guard entry.waitForExistence(timeout: 10) else { capture(app, "51-assistant-chips-missing"); return }
        entry.tap()
        let strip = byID("assistant-chips", in: app)
        guard strip.waitForExistence(timeout: 10) else { note("51-state", "no chip strip (degraded?)"); return }
        for _ in 0..<6 { strip.swipeLeft(); usleep(400_000) }
        sleep(1)
        let chips = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "assistant-chip-")).allElementsBoundByIndex
        let last = chips.max { $0.frame.maxX < $1.frame.maxX }
        note("51-state", "strip \(strip.frame); last chip \(last.map { "\($0.identifier) \($0.frame)" } ?? "none"); trailing column minX \(trailingColumnMinX(app).map { "\($0)" } ?? "none")")
        capture(app, "51-assistant-chips-end")
    }

    // MARK: - 60 App 锁遮罩（不解锁）

    func test60_AppLock() {
        let app = launch(args(appLock: true), waitForTabs: false)
        capture(app, "60-app-lock", settle: 4)
    }

    // MARK: - 80 主屏 widget（外屏主屏；写法照 docs/validation/widget-final-1.0-2026-10-02/driver.swift.txt）

    /// 回主屏 → 长按 App 图标 → 菜单里的「中号 / 小号 widget」→ 拍主屏。找不到图标或菜单项就照样拍一张带 `-missing`。
    func test80_HomeScreenWidgets() {
        let app = launch(args())
        openTab(0, app)
        sleep(2)
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for (label, name) in [("Medium-sized widget", "80-widget-medium"), ("Small-sized widget", "80b-widget-small")] {
            // ⚠️ Duo 合上时 `XCUIDevice.shared.press(.home)` 回不到主屏（2026-10-31 实测：App 仍在前台）⇒ 直接结束 App。
            app.terminate()
            sleep(3)
            // 新装的 App 图标落在主屏最后一页：找不到就往左翻页（最多 3 页）。
            let icon = home.icons["Smart Tally"].firstMatch
            for _ in 0..<3 where !(icon.exists && icon.isHittable) {
                home.swipeLeft()
                sleep(1)
            }
            // ⚠️ 2026-10-31 Duo 实测：新装的 App 只进了 App 资源库，主屏任何一页都没有它（AX 里图标在、frame 是 0×0）。
            //   那时这一条拍不到 widget —— 要走「编辑主屏 → 添加小组件」那条路，本批没自动化。
            guard icon.waitForExistence(timeout: 5), icon.frame.width > 0, icon.frame.width < 120, icon.isHittable else {
                note(name + "-state", "app icon not on any home screen page (frame \(icon.frame))")
                capture(home, name + "-missing"); continue
            }
            icon.press(forDuration: 1.3)
            let size = home.buttons[label].firstMatch
            guard size.waitForExistence(timeout: 5) else {
                note(name + "-state", "context menu has no \(label)")
                capture(home, name + "-missing"); continue
            }
            size.tap()
            sleep(8)
            let done = home.buttons["Done"].firstMatch
            if done.exists { done.tap(); sleep(2) }
            capture(home, name, settle: 2)
            app.launch()
            sleep(3)
        }
    }

    // MARK: - 70 横放（外屏按竖屏锁走、内屏可能不认竖屏锁：拍下系统给的那一档）

    func test70_RotateLedgerLandscape() {
        let app = launch(args(modules: true))
        openTab(0, app)
        XCUIDevice.shared.orientation = .landscapeLeft
        capture(app, "70-ledger-landscape", settle: 3)
        openTab(1, app)
        capture(app, "70b-analysis-landscape", settle: 2)
        let add = button(label: ["Add transaction", "记一笔"], in: app)
        openTab(0, app)
        if add.waitForExistence(timeout: 5) {
            add.tap()
            capture(app, "70c-add-form-landscape", settle: 3)
        }
        XCUIDevice.shared.orientation = .portrait
        sleep(2)
    }
}
