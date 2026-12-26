import XCTest
import UIKit

/// 版式重排 · 验收轮 7 的整套实截脚本（⛔ 只临时拷进 financeUITests/，拍完即删，不提交）。
///
/// 与轮 6 那份基本逐字相同（同一套 `scrollShot` 三手兜底 / `dismissKeyboard` 小幅下拖），
/// 只订正一处：`scrollShot` 的第三手原带 `&& container != nil`，`container == nil` 时
/// 实际只跑 2 下手势而附注仍写「3 attempts」⇒ 去掉该条件（见那一段注释）。
/// 第二处订正（同样是本轮实测逮到的**假证据**）：`scrollShot` 判「滚没滚」原来比的是
/// **整张** PNG 的字节 —— 状态栏时钟一跳，没滚动的那张也会被判成滚动了。⇒ 换成
/// `contentPixels`（裁掉顶部 60pt 再比）。⚠️ 十个会产出 `-scroll` 图的 test
/// （A1 / A4 / A5 / A7 / B1 / B3 / C1 / G1 / G4 / X1）都在订正后的这一版上**重跑过**，
/// 其余 23 个 test 不含 `scrollShot`、判据碰不到它们，仍是首跑那一版的产物。
///
/// 写法照 scratchpad/design/audit-2026-09-02/AuditShotsUITests.swift（r3-M37 版：`scrollShot`
/// 先验屏幕真的变了、到底就打 `-nochange` 后缀；`dismissKeyboard` 走小幅下拖），
/// 再并进 round-2 那份的扩展集（GBP 段 / 资料库 / 紧凑档 / 空账本 / 超预算 / 暗色 / AX5）。
///
/// ⚠️ **每个 test 只 launch 一次 = 一个新进程**（iOS 26 底栏往下滚会收成一颗胶囊，
///    `tabBars.buttons` 点不到 —— 换 tab 一律靠新进程）。
/// ⚠️ 外面每个 test 之前都把 App 卸掉再装（perf1000 的清仓窗口是 [今天 0 点 − 364 天, now)，
///    而它写的「今天」行落在 8–19 点 —— 凌晨跑时这些行全在 now 之后、下次播种删不掉，
///    每 launch 多 2–3 条重复行；rmModules 也会往当月写未来日期的行。干净底最省事。
/// ⚠️ 暗色那组由外面 `simctl ui <udid> appearance dark` 切，test 本身不知道外观。
/// ⚠️ 2026-09-06 订正（上一次跑 `07` 拿到的是 `-nosheet`）：分币种 sheet 挂在锚点块
///    **附注那一行**的按钮上（`overview-rate-note`，`AnchorBlock.noteAction`），
///    ⛔ 不是整块 `overview-anchor` —— 点块中央（34pt 大数）什么也不发生。
/// ⚠️ 2026-09-28 UI 简化第三轮订正（`after-codex` 那一跑 `07` / `47` 又是 `-nosheet`）：
///    入口与判据收进 `openCurrencyBreakdown`（整段碑在那个函数上）；`testA8` / `testD7` 共用它。
/// ⭐ 2026-09-28 同批新增九个 test（文件末尾那一段）：此前一张图都没有的屏 ——
///    记账助手 / 教程 / 周期账 / 功能库说明页 / 钱包三个下钻页 / 详情「添加标记」展开 /
///    记一笔「备注 · 去向 · 标记」展开。找不到入口时**照样拍一张**，名字带 `-missing`，
///    原因写进同名 `-state` 附注。
final class AuditShotsUITests: XCTestCase {

    override func setUpWithError() throws { continueAfterFailure = true }

    // MARK: - 工具

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// 文字附件：把「拍到的是什么状态」写进 xcresult（键盘在不在等），导出后一起读。
    private func note(_ name: String, _ text: String) {
        let a = XCTAttachment(string: text)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// 一帧的**内容像素** —— ⛔ 不含状态栏那一条。
    ///
    /// ⚠️⚠️ **2026-09-06 验收轮 7 实测订正：原来那个判据会造假证据。**
    /// 轮 3 起 `scrollShot` 用「整张 PNG 的字节相等吗」判断页面有没有真的滚动 ——
    /// 而**状态栏时钟每分钟跳一次**：只要这一对截图跨过了分钟边界，两张就必然不相等，
    /// 于是一张根本没滚动的图照样拿到不带 `-nochange` 的名字。
    /// 本轮首跑逮到两张：`14b-review-scroll` 与 `33b-wallet-scroll` 的附注都写着
    /// 「changed by swipeUp」，实际与前一张**在 y ≥ 180px 以下逐像素相同**（差异全部
    /// 落在时钟那一小块：`12` 那一对实测差 350 个像素，范围 y 79–116 / x 263–290）。
    /// ⇒ 判据改成：裁掉顶部 60pt（本机 3x ⇒ 180px）之后再比。
    private func contentPixels(_ app: XCUIApplication) -> Data {
        let shot = app.screenshot()
        let image = shot.image
        guard let cg = image.cgImage else { return shot.pngRepresentation }
        let top = Int(60 * image.scale)
        guard cg.height > top,
              let cropped = cg.cropping(to: CGRect(x: 0, y: top,
                                                   width: cg.width, height: cg.height - top)),
              let data = UIImage(cgImage: cropped).pngData()
        else { return shot.pngRepresentation }
        return data
    }

    /// 等页面停稳，返回停稳那一帧的内容像素。
    ///
    /// ⚠️ 判据必须在「停稳之后」取（已经到底的页面被滑一下会橡皮筋回弹，滚动过程中那几帧
    ///    确实变了、停稳之后又弹回原位）：先等到连续两帧一样，再拿这一帧去比。
    private func settled(_ app: XCUIApplication) -> Data {
        usleep(600_000)
        var last = contentPixels(app)
        for _ in 0..<8 {
            usleep(200_000)
            let now = contentPixels(app)
            if now == last { break }
            last = now
        }
        return last
    }

    /// 滚一屏再截 —— **先确认屏幕真的变了**（r3-M37）。
    ///
    /// - Parameter container: 要滚的那个容器（默认整个 app）。sheet 里传 `app.scrollViews.firstMatch`。
    ///
    /// ⚠️⚠️ 2026-09-06 验收轮 5 加的第二手：轮 4 与本轮首跑里 `14b-review-scroll` /
    ///    `33b-wallet-scroll` / `12-analysis-scroll2` 都拿到了 `-nochange` 后缀，而
    ///    `14-review` ≡ `14b` 是逐字节相同 —— 光凭一次 `swipeUp()` 分不清「页面真的到底了」
    ///    和「这一下手势没被那个滚动容器吃到」（sheet 上的上滑会被下拉关闭手势抢走）。
    ///    ⇒ 第一下没变就再来一次**长按拖**（dy 0.82 → 0.22，走过大半屏、按住 0.15 秒
    ///    让容器先认下这根手指），两次都不动才落 `-nochange`。
    @discardableResult
    private func scrollShot(_ app: XCUIApplication, _ name: String,
                            container: XCUIElement? = nil) -> Bool {
        let before = contentPixels(app)
        let target: XCUIElement = (container?.exists == true) ? container! : app
        var how = "swipeUp"
        target.swipeUp()
        var last = settled(app)
        if last == before {
            how = "press-drag(target 0.82→0.22)"
            let a = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.82))
            let b = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))
            a.press(forDuration: 0.15, thenDragTo: b)
            last = settled(app)
        }
        // ⚠️⚠️ 验收轮 6 加的第三手：`container` 传进来时前两下都打在那个元素自己的坐标系里，
        //    它要是只占屏幕一小块（sheet 里 `scrollViews.firstMatch` 曾配到背后那一页的滚动容器），
        //    这一下就落在了错的地方。⇒ 再对**整个 window** 长按拖一次（dy 0.78 → 0.26；
        //    上滑不会被 sheet 的下拉关闭手势抢走 —— 那是向下的手势）。
        //    三下都不动才落 `-nochange`：到这一步「这一页本来就不滚」才是可信的结论。
        // ⚠️ 验收轮 7 订正（`container == nil` 时这一手原来被 `&& container != nil` 挡掉了）：
        //    那条件在时只跑了 **2** 下手势，落下来的附注却写「no change after 3 attempts」——
        //    注释/证据里的数字必须是真的。⇒ 去掉那个条件，`container == nil` 时第 3 下
        //    照样打在 window 上（与第 2 下的区别是行程 0.78→0.26 vs 0.82→0.22），
        //    「3 attempts」这句才对得上实际发生的次数。
        if last == before {
            how = "press-drag(window 0.78→0.26)"
            let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
            let b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.26))
            a.press(forDuration: 0.15, thenDragTo: b)
            last = settled(app)
        }
        let changed = last != before
        note(name + "-how", changed ? "changed by \(how)" : "no change after 3 attempts")
        shot(app, changed ? name : name + "-nochange")
        return changed
    }

    /// 收键盘：一次**小幅下拖**（Form 的 `.scrollDismissesKeyboard(.interactively)`），
    /// 起点在内容区、终点落到键盘上。⛔ 别对整张 sheet `swipeDown()`（那会把表单拖走）。
    private func dismissKeyboard(_ app: XCUIApplication, stateName: String = "05-plain-state") {
        for (from, to) in [(0.52, 0.80), (0.45, 0.88), (0.60, 0.92)] {
            guard app.keyboards.count > 0 else { break }
            let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
            let b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to))
            a.press(forDuration: 0.08, thenDragTo: b)
            sleep(1)
        }
        note(stateName, "keyboards: \(app.keyboards.count)")
    }

    @discardableResult
    private func openTab(_ i: Int, _ app: XCUIApplication) -> Bool {
        let tabs = app.tabBars.firstMatch
        guard tabs.waitForExistence(timeout: 60) else { XCTFail("主界面没出来"); return false }
        let button = tabs.buttons.element(boundBy: i)
        guard button.waitForExistence(timeout: 10) else { XCTFail("tab \(i) 不在"); return false }
        button.tap()
        sleep(2)
        return true
    }

    private func named(_ c: [String], in app: XCUIApplication,
                       type: XCUIElement.ElementType = .button) -> XCUIElement {
        app.descendants(matching: type)
            .matching(NSPredicate(format: "label IN %@", c)).firstMatch
    }

    private func byID(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// 把整棵可读标签树导成一个 txt 附件（`95-ledger-labels` 那一族）。
    /// 逐像素量不到的东西（真减号 / 窄空格是哪个码位）只能从这里读。
    private func labels(_ app: XCUIApplication, _ name: String) {
        var out: [String] = []
        for e in app.descendants(matching: .any).allElementsBoundByIndex.prefix(400) {
            let l = e.label
            guard !l.isEmpty else { continue }
            let codes = l.unicodeScalars.map { String(format: "%04X", $0.value) }.joined(separator: " ")
            out.append("\(l)\n    U+ \(codes)")
        }
        let a = XCTAttachment(string: out.joined(separator: "\n"))
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        return app
    }

    /// 打开「记一笔」sheet（工具栏那颗 ＋，label 是「记一笔」/「Add transaction」）。
    private func openAddForm(_ app: XCUIApplication) -> Bool {
        let add = named(["记一笔", "Add transaction"], in: app)
        guard add.waitForExistence(timeout: 10) else { return false }
        add.tap()
        sleep(3)
        return true
    }

    /// 点第一条账单行进详情。行不可点（被状态卡顶到屏幕外）就先滚一屏。
    private func openFirstBillRow(_ app: XCUIApplication) -> Bool {
        let row = byID("bill-row", in: app)
        guard row.waitForExistence(timeout: 10) else { return false }
        if !row.isHittable { app.swipeUp(); sleep(1) }
        row.tap()
        sleep(3)
        return true
    }

    /// 把一个元素滑进「点得稳」的位置：在场、可点、而且中线在屏幕高度 82% 以上
    /// （再往下就是底栏那一带 —— 点在那儿的手势会落到 tab bar 上）。
    /// `List` 是懒的，屏外的行不在 AX 树里（同 `WalletSwipeActionUITests.row`），所以找不到就先滑。
    /// ⚠️ 先问 `exists` 再问 `isHittable`（`&&` 短路）：对不存在的元素问可点性没有意义。
    /// - Returns: 最后那一刻「在场且可点」没有（位置条件滑到底还不满足时不再强求）。
    @discardableResult
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, swipes: Int = 6) -> Bool {
        let comfortable = app.windows.firstMatch.frame.height * 0.82
        for _ in 0..<swipes {
            if element.waitForExistence(timeout: 2), element.isHittable,
               element.frame.midY < comfortable { return true }
            app.swipeUp(); sleep(1)
        }
        return element.exists && element.isHittable
    }

    /// 键盘状态的**原始数据**，写进附注（⛔ 不据它给图改名）。
    /// ⚠️ 只数 `app.keyboards.count` 不够：`after-codex` 那一跑 `05x-…-keyboard-still-up` 与
    ///    `05dx-…-keyboard` 两张图上一颗键都看不见，名字却说键盘还在 —— 连 frame 一起记下来，下一趟对照。
    private func keyboardState(_ app: XCUIApplication) -> String {
        let keyboard = app.keyboards.firstMatch
        guard keyboard.exists else { return "keyboards: 0" }
        return "keyboards: \(app.keyboards.count), first frame: \(keyboard.frame), window: \(app.windows.firstMatch.frame)"
    }

    /// 打开分币种明细 sheet（`07` / `47` 共用）。返回开没开 —— 判据是 sheet 那颗系统关闭钮
    /// （`Button(role: .close)`，标签「关闭 / Close」）在场。
    ///
    /// ⚠️⚠️ 2026-09-28 UI 简化第三轮订正（`after-codex` 那一跑两张都是 `-nosheet`：按 identifier、
    /// 按字找的几级候选全部 not found，`07` 最后那一下坐标点也没点开）：
    /// · **入口没变**：仍是锚点块附注那一行（`AnchorBlock.noteAction`，identifier `overview-rate-note`）。
    ///   那一跑认不到它，是因为折算档当时整块还挂着 `overview-anchor`，把块里那颗按钮自己的
    ///   identifier 盖掉了；App 侧同日把整块那颗撤了（碑在 `TransactionListView.anchorBlock`），
    ///   `decard-iter-1…3` 三趟 `07` 都是第一候选当场点开。
    /// · **旧的兜底两级都失效了，别照抄回来**：按 label 找「汇率折算」—— 规格 R2 之后默认档附注只剩
    ///   差额「比8月 ≈ +£…」，那四个字只在 ≈ 关掉 / 汇率没更新 / 没有差额可报时才在；按
    ///   `overview-anchor` 的坐标点 —— 那颗 identifier 今天只挂在**堆叠档**，而堆叠档根本没有这个入口。
    /// ⇒ 现在三步：① 等 `overview-rate-note`（折算档要等汇率表到，给 20 秒）；② 兜底按附注的两种
    ///   文字形态找按钮（差额开头「比 / vs」、口径句「汇率折算 / rates」）；③ 还没开而 `overview-anchor`
    ///   在场 ⇒ 这一屏是堆叠档（汇率表没到），如实记进附注 —— 那时 `-nosheet` 是真相，不是脚本坏了。
    private func openCurrencyBreakdown(_ app: XCUIApplication, log: inout [String]) -> Bool {
        let close = named(["关闭", "Close", "Dismiss"], in: app)
        if close.exists { log.append("⚠️ a 关闭/Close button is on screen BEFORE tapping — 'opened' below is not proof") }
        let note = byID("overview-rate-note", in: app)
        if note.waitForExistence(timeout: 20) {
            // 标签与可点性在点之前取：sheet 盖上来之后再问底下那一页的元素没有意义。
            let label = note.label
            let hittable = note.isHittable
            note.tap()
            let opened = close.waitForExistence(timeout: 8)
            log.append("id overview-rate-note \"\(label)\": tapped (hittable=\(hittable)); sheet opened = \(opened)")
            if opened { return true }
        } else {
            log.append("id overview-rate-note: not found after 20s")
        }
        let noteText = NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@ OR label CONTAINS %@ OR label CONTAINS %@",
                                   "比", "vs ", "汇率折算", "rates")
        let fallback = app.buttons.matching(noteText).firstMatch
        if fallback.waitForExistence(timeout: 3) {
            let label = fallback.label
            fallback.tap()
            let opened = close.waitForExistence(timeout: 8)
            log.append("buttons[label 比…/vs…/~汇率折算/~rates] \"\(label)\": tapped; sheet opened = \(opened)")
            if opened { return true }
        } else {
            log.append("buttons[label 比…/vs…/~汇率折算/~rates]: not found")
        }
        if byID("overview-anchor", in: app).exists {
            log.append("overview-anchor present ⇒ stacked tier (rate table not in yet): this screen has no breakdown entry")
        }
        return false
    }

    // MARK: - 启动参数

    /// 两个显示偏好键都显式传（DisplayVariantUITests 文件头那条碑：只传一半的话另一半
    /// 取决于这台模拟器上次被人手动设成了什么）；主币种也显式传成 GBP（系统默认跟设备地区走）。
    private func baseArgs(seed: String?, lang: String = "zh-Hans", density: String = "standard") -> [String] {
        var args = ["-didFirstRun", "YES", "-appLockEnabled", "NO", "-appLanguage", lang,
                    "-homeCurrency", "GBP", "-ledgerFlowEverRan", "YES",
                    "-rowDensity", density, "-amountPrivacyBlur", "NO"]
        if let seed { args += ["-uiTestSeedLedger", seed] }
        return args
    }

    private var perfArgs: [String] { baseArgs(seed: "perf1000") }

    private let modulesOn = [
        "-module.savingsGoal", "YES", "-module.storedValue", "YES",
        "-module.iouLedger", "YES", "-module.expenseClaims", "YES",
        "-module.tallyCounter", "YES", "-module.relationsLedger", "YES",
        "-module.subscriptionOverview", "YES",
    ]

    /// rmModules 家族：全部模块 + 预算 600 + 存钱目标 1000。
    private var rmArgs: [String] {
        baseArgs(seed: "rmModules") + modulesOn
            + ["-monthlyBudgetAmount", "600", "-savingsGoalAmount", "1000"]
    }

    private static let ax5 = ["-UIPreferredContentSizeCategoryName",
                              "UICTContentSizeCategoryAccessibilityXXXL"]
    private static let rtl = ["-AppleTextDirection", "YES",
                              "-NSForceRightToLeftWritingDirection", "YES"]

    // MARK: - 浅色 zh-Hans · perf1000 家族

    func testA1_LedgerTop() {
        let app = launch(perfArgs)
        openTab(0, app); sleep(5)   // 首次启动要等汇率表到（折算档）
        shot(app, "01-ledger-top")
        labels(app, "95-ledger-labels")
        scrollShot(app, "02-ledger-scroll1")
        scrollShot(app, "03-ledger-scroll2")
    }

    func testA2_Detail() {
        let app = launch(perfArgs)
        openTab(0, app); sleep(3)
        if openFirstBillRow(app) { shot(app, "04-detail") } else { note("04-state", "bill-row not found") }
    }

    /// 记一笔三张：键盘档（开 sheet 时金额栏自动聚焦、键盘本来就在）→ plain（收掉键盘）
    /// → 展开「备注 · 去向 · 标记」；再点日期值展开系统 DatePicker（05e，额外）。
    func testA3_AddForm() {
        let app = launch(perfArgs)
        openTab(0, app); sleep(2)
        guard openAddForm(app) else { note("05-state", "add button not found"); return }
        note("05b-state", "keyboards on open: \(app.keyboards.count)")
        shot(app, "05b-add-form-keyboard")
        dismissKeyboard(app)
        shot(app, app.keyboards.count == 0 ? "05-add-form-plain" : "05x-add-form-plain-keyboard-still-up")
        let more = byID("more-fields-row", in: app)
        if more.waitForExistence(timeout: 5) {
            if !more.isHittable { app.swipeUp(); sleep(1) }
            more.tap(); sleep(1)
            shot(app, app.keyboards.count == 0 ? "05d-add-form-expanded" : "05dx-add-form-expanded-keyboard")
        } else {
            note("05d-state", "more-fields-row not found")
        }
        let dateValue = byID("ledger-date-value", in: app)
        if dateValue.waitForExistence(timeout: 3) {
            dateValue.tap(); sleep(1); shot(app, "05e-add-form-datepicker")
        }
    }

    func testA4_Analysis() {
        let app = launch(perfArgs)
        openTab(1, app); sleep(4)
        shot(app, "10-analysis-converted-top")
        labels(app, "96-analysis-labels")
        scrollShot(app, "11-analysis-scroll1")
        scrollShot(app, "12-analysis-scroll2")
    }

    /// 单币种档：切到 GBP 段看 12 月柱（页顶那一屏柱图在导航栏之下、工具栏玻璃之上）。
    func testA5_AnalysisGBP() {
        let app = launch(perfArgs)
        openTab(1, app); sleep(3)
        let picker = app.segmentedControls.firstMatch
        guard picker.waitForExistence(timeout: 10) else {
            note("10b-state", "no segmented control on analysis page")
            shot(app, "10b-analysis-single-currency-top-nosegment"); return
        }
        let gbp = picker.buttons["GBP"]
        guard gbp.waitForExistence(timeout: 5) else {
            note("10b-state", "GBP segment not found; segments: \(picker.buttons.count)")
            shot(app, "10b-analysis-single-currency-top-nosegment"); return
        }
        gbp.tap(); sleep(3)
        note("10b-state", "tapped GBP segment; selected: \(gbp.isSelected)")
        shot(app, "10b-analysis-single-currency-top")
        scrollShot(app, "11b-analysis-single-currency-scroll1")
    }

    func testA6_Calendar() {
        let app = launch(perfArgs)
        openTab(1, app); sleep(2)
        let cal = named(["日历", "Calendar"], in: app)
        if cal.waitForExistence(timeout: 5) {
            cal.tap(); sleep(2); shot(app, "13-calendar")
        } else {
            note("13-state", "calendar button not found")
        }
    }

    func testA7_Review() {
        let app = launch(perfArgs)
        openTab(1, app); sleep(3)
        var review = byID("analysis-review-link", in: app)
        if !review.waitForExistence(timeout: 5) {
            review = app.descendants(matching: .button)
                .matching(NSPredicate(format: "label ENDSWITH %@ OR label == %@ OR label CONTAINS %@",
                                      "回顾", "本月至今", "in Review")).firstMatch
        }
        guard review.waitForExistence(timeout: 5) else { note("14-state", "review link not found"); return }
        if !review.isHittable { app.swipeUp(); sleep(1) }
        review.tap(); sleep(4)
        shot(app, "14-review")
        // ⚠️ sheet 里滚：对着它自己那个滚动容器滑（对 window 滑会被 sheet 的下拉手势吃掉）。
        scrollShot(app, "14b-review-scroll", container: app.scrollViews.firstMatch)
    }

    /// 额外（点名项 e）：分币种明细 sheet（`07`）—— 目标是锚点块**附注那一行**的按钮
    /// （`AnchorBlock.noteAction`，identifier `overview-rate-note`）。
    /// 入口、兜底与「开没开」的判据整段在 `openCurrencyBreakdown` 上（2026-09-28 重写；
    /// 2026-09-06 那一版的「按『汇率折算』找 + 点 `overview-anchor` 底部坐标」两级兜底已撤，理由也在那儿）。
    func testA8_CurrencyBreakdown() {
        let app = launch(perfArgs)
        openTab(0, app); sleep(4)
        var log: [String] = []
        let opened = openCurrencyBreakdown(app, log: &log)
        note("07-state", log.joined(separator: "\n"))
        sleep(1)
        shot(app, opened ? "07-currency-breakdown" : "07-currency-breakdown-nosheet")
    }

    // MARK: - 设置

    func testC1_Settings() {
        let app = launch(perfArgs)
        openTab(2, app); sleep(2)
        shot(app, "20-settings-top")
        scrollShot(app, "21-settings-scroll1")
        scrollShot(app, "22-settings-scroll2")
    }

    func testC2_Library() {
        let app = launch(perfArgs)
        openTab(2, app); sleep(2)
        let library = byID("settings-module-library-row", in: app)
        _ = library.waitForExistence(timeout: 5)
        var tries = 0
        while tries < 4 && !(library.exists && library.isHittable) {
            app.swipeUp(); sleep(1); tries += 1
        }
        if library.exists && library.isHittable {
            library.tap(); sleep(2); shot(app, "23-library")
        } else {
            note("23-state", "settings-module-library-row not hittable after \(tries) swipes")
        }
    }

    // MARK: - rmModules 家族（全部模块 + 预算 600 + 存钱目标 1000）

    func testB1_Modules() {
        let app = launch(rmArgs)
        openTab(0, app); sleep(3)
        shot(app, "30-ledger-modules")
        scrollShot(app, "31-ledger-modules-scroll")
    }

    func testB2_AnalysisModules() {
        let app = launch(rmArgs)
        openTab(1, app); sleep(3)
        shot(app, "32-analysis-modules")
    }

    func testB3_Wallet() {
        let app = launch(rmArgs)
        openTab(3, app); sleep(3)
        shot(app, "33-wallet")
        scrollShot(app, "33b-wallet-scroll")
    }

    // MARK: - 档位：紧凑 / 空账本 / 超预算

    func testX1_Compact() {
        let app = launch(baseArgs(seed: "perf1000", density: "compact"))
        openTab(0, app); sleep(5)
        shot(app, "60-ledger-compact")
        scrollShot(app, "61-ledger-compact-scroll")
    }

    /// 空账本：不播种子，⚠️ 必须在刚卸载过 App 的模拟器上跑。
    func testX2_Empty() {
        let app = launch(baseArgs(seed: nil))
        openTab(0, app); sleep(3)
        shot(app, "70-ledger-empty")
    }

    func testX3_OverBudget() {
        let app = launch(perfArgs + ["-monthlyBudgetAmount", "50"])
        openTab(0, app); sleep(5)
        shot(app, "80-ledger-over-budget")
    }

    // MARK: - 暗色（跑前外面 `simctl ui <udid> appearance dark`）

    func testD1_DarkLedger() {
        let app = launch(rmArgs)
        openTab(0, app); sleep(3); shot(app, "40-dark-ledger")
    }

    func testD2_DarkAnalysis() {
        let app = launch(perfArgs)
        openTab(1, app); sleep(4); shot(app, "41-dark-analysis")
    }

    func testD3_DarkAddForm() {
        let app = launch(perfArgs)
        openTab(0, app); sleep(2)
        if openAddForm(app) { shot(app, "44-dark-add-form") } else { note("44-state", "add button not found") }
    }

    func testD4_DarkDetail() {
        let app = launch(perfArgs)
        openTab(0, app); sleep(3)
        if openFirstBillRow(app) { shot(app, "45-dark-detail") } else { note("45-state", "bill-row not found") }
    }

    func testD5_DarkSettings() {
        let app = launch(rmArgs)
        openTab(2, app); sleep(2); shot(app, "42-dark-settings")
    }

    func testD6_DarkWallet() {
        let app = launch(rmArgs)
        openTab(3, app); sleep(3); shot(app, "43-dark-wallet")
    }

    // MARK: - AX5（辅助功能最大字号）

    func testG1_AX5Ledger() {
        let app = launch(perfArgs + Self.ax5)
        openTab(0, app); sleep(4); shot(app, "50-ax5-ledger")
        scrollShot(app, "50b-ax5-ledger-scroll")
    }

    func testG2_AX5Analysis() {
        let app = launch(perfArgs + Self.ax5)
        openTab(1, app); sleep(4); shot(app, "51-ax5-analysis")
    }

    func testG3_AX5Settings() {
        let app = launch(perfArgs + Self.ax5)
        openTab(2, app); sleep(2); shot(app, "52-ax5-settings")
    }

    func testG4_AX5AddForm() {
        let app = launch(perfArgs + Self.ax5)
        openTab(0, app); sleep(2)
        if openAddForm(app) {
            shot(app, "53-ax5-add-form")
            scrollShot(app, "53c-ax5-add-form-scroll")
        } else {
            note("53-state", "add button not found")
        }
    }

    // MARK: - 英文

    func testJ1_EnLedger() {
        let app = launch(baseArgs(seed: "perf1000", lang: "en"))
        openTab(0, app); sleep(5)
        shot(app, "90-en-ledger-top")
        labels(app, "95x-en-ledger-labels")
    }

    func testJ2_EnAnalysis() {
        let app = launch(baseArgs(seed: "perf1000", lang: "en"))
        openTab(1, app); sleep(4)
        shot(app, "91-en-analysis-top")
        labels(app, "96x-en-analysis-labels")
    }

    func testJ3_EnAddForm() {
        let app = launch(baseArgs(seed: "perf1000", lang: "en"))
        openTab(0, app); sleep(2)
        if openAddForm(app) { shot(app, "92-en-add-form") } else { note("92-state", "add button not found") }
    }

    /// 2026-09-29 视觉验收收尾（SLTA1 点名要的那一张）：**英文 × AX5** 的设置页。
    /// `.menu` 那几行（主要币种 / 小组件柱子 / 语言）在 AX 档标题独占一行、值 + ⌃⌄ 另起一行 ——
    /// 英文标题比中文长，是更容易被截的那一档（`52b…52d` 只有中文）。
    func testJ4_EnAX5SettingsScroll() {
        let app = launch(baseArgs(seed: "perf1000", lang: "en") + Self.ax5)
        openTab(2, app); sleep(2)
        shot(app, "93-en-ax5-settings")
        scrollShot(app, "93b-en-ax5-settings-scroll")
        scrollShot(app, "93c-en-ax5-settings-scroll2")
        scrollShot(app, "93d-en-ax5-settings-scroll3")
        // 英文行比中文高一截：再滑三屏才够到「Widget bars」与「Language」那两行 `.menu`。
        scrollShot(app, "93e-en-ax5-settings-scroll4")
        scrollShot(app, "93f-en-ax5-settings-scroll5")
        scrollShot(app, "93g-en-ax5-settings-scroll6")
    }

    // MARK: - RTL（额外，点名项 f：眉题内缩与右轨在 RTL 下镜像）

    func testI1_RTLLedger() {
        let app = launch(perfArgs + Self.rtl)
        openTab(0, app); sleep(4); shot(app, "55-rtl-ledger")
    }

    func testI2_RTLAnalysis() {
        let app = launch(perfArgs + Self.rtl)
        openTab(1, app); sleep(4); shot(app, "56-rtl-analysis")
    }

    func testI3_RTLAddForm() {
        let app = launch(perfArgs + Self.rtl)
        openTab(0, app); sleep(2)
        if openAddForm(app) {
            dismissKeyboard(app, stateName: "57-state")
            shot(app, "57-rtl-add-form")
            let more = byID("more-fields-row", in: app)
            if more.waitForExistence(timeout: 5) {
                more.tap(); sleep(1); shot(app, "57d-rtl-add-form-expanded")
            }
        } else {
            note("57-state", "add button not found")
        }
    }

    func testG5_AX5Review() {
        let app = launch(perfArgs + Self.ax5)
        openTab(1, app); sleep(4)
        var review = byID("analysis-review-link", in: app)
        if !review.waitForExistence(timeout: 5) {
            review = app.descendants(matching: .button)
                .matching(NSPredicate(format: "label ENDSWITH %@ OR label == %@ OR label CONTAINS %@",
                                      "回顾", "本月至今", "in Review")).firstMatch
        }
        guard review.waitForExistence(timeout: 5) else { note("58-state", "review link not found"); return }
        if !review.isHittable { app.swipeUp(); sleep(1) }
        review.tap(); sleep(4)
        shot(app, "58-ax5-review")
    }

    // MARK: - 验收轮 7 修复轮新增的六屏（⛔ 都是补证据，零行为改动）
    //
    // 加这几屏的理由逐条写在各自的 test 上；共同的判据来自简报 §4.2-F
    //「每批之后浅/暗两档各实截一遍，AX5 与 RTL 各截一次（眉题内缩与右轨在这两档下最容易失守）」。

    /// r7-11 ①：AX5 × 模块全开（含**已设月度预算 + 已设存钱目标**）的账单页。
    /// 轮 7 之前，「本月」卡里的预算行 / 存钱目标行只在**默认档**有实证
    /// （`30-ledger-modules` / `40-dark-ledger` / `80-ledger-over-budget`），
    /// 而总指挥点名 c 要的就是这两行的右轨 —— AX5 那一档连续三轮没有一张图。
    func testG6_AX5LedgerReserves() {
        let app = launch(rmArgs + Self.ax5)
        openTab(0, app); sleep(4)
        shot(app, "50c-ax5-ledger-reserves")
        scrollShot(app, "50d-ax5-ledger-reserves-scroll")
    }

    /// r7-11 ②：AX5 × 日历。r7-10 第二步（AX 档发丝线缩进到底落在哪）要拿它当判据 ——
    /// 本批整批没有这一屏，而那三处 `separatorInset` 的碑互相写着「必须同进同出」。
    func testG7_AX5Calendar() {
        let app = launch(perfArgs + Self.ax5)
        openTab(1, app); sleep(2)
        let cal = named(["日历", "Calendar"], in: app)
        if cal.waitForExistence(timeout: 5) {
            cal.tap(); sleep(3); shot(app, "13b-ax5-calendar")
            // 当日列表在月格下方；AX5 下要滚两屏才够得着那几条行内发丝线。
            scrollShot(app, "13c-ax5-calendar-scroll")
            scrollShot(app, "13d-ax5-calendar-scroll2")
        } else {
            note("13b-state", "calendar button not found")
        }
    }

    /// r7-04 的 AX 档复核：占比明细行改成「12 + 内容 + 12」之后，AX 竖排那一支也吃这 12。
    /// `51-ax5-analysis` 只到「支出占比」眉题，够不到行本身。
    func testG8_AX5AnalysisScroll() {
        let app = launch(perfArgs + Self.ax5)
        openTab(1, app); sleep(4)
        scrollShot(app, "51b-ax5-analysis-scroll")
        scrollShot(app, "51c-ax5-analysis-scroll2")
    }

    /// r7-06 的 AX 档复核：「月度预算」那一行补 chevron 之后，AX 竖排那一支长什么样。
    /// `52-ax5-settings` 只到「记账」段的头两行。
    func testG9_AX5SettingsScroll() {
        let app = launch(perfArgs + Self.ax5)
        openTab(2, app); sleep(2)
        scrollShot(app, "52b-ax5-settings-scroll")
        scrollShot(app, "52c-ax5-settings-scroll2")
        scrollShot(app, "52d-ax5-settings-scroll3")
    }

    /// r7-01 的 RTL 复核：`57d` 拍的是「备注 · 去向 · 标记」那张卡的展开态，
    /// **日期**的展开态本批一张都没有。点 `ledger-date-value` 展开那颗 `DatePicker`。
    func testI4_RTLAddFormDate() {
        let app = launch(perfArgs + Self.rtl)
        openTab(0, app); sleep(2)
        guard openAddForm(app) else { note("57e-state", "add button not found"); return }
        dismissKeyboard(app, stateName: "57e-state")
        let dateValue = byID("ledger-date-value", in: app)
        guard dateValue.waitForExistence(timeout: 5) else {
            note("57e-state", "ledger-date-value not found"); return
        }
        dateValue.tap(); sleep(2)
        shot(app, "57e-rtl-add-form-datepicker")
    }

    /// r7-08 的暗档复核：分币种 sheet 的行间发丝线在暗档是什么颜色、几个像素。
    /// 本批只有浅档那一张（`07`）。⚠️ 外面要用 `dark` 跑。
    func testD7_DarkCurrencyBreakdown() {
        let app = launch(perfArgs)
        openTab(0, app); sleep(4)
        var log: [String] = []
        // 与 `testA8` 同一个入口（碑在 `openCurrencyBreakdown` 上）。
        let opened = openCurrencyBreakdown(app, log: &log)
        note("47-state", log.joined(separator: "\n"))
        sleep(1)
        shot(app, opened ? "47-dark-currency-breakdown" : "47-dark-currency-breakdown-nosheet")
    }

    /// r7-05 的暗档复核：日历页多币种日的格底从描边框换成 `DS.Surface.inset` 之后，
    /// 暗档那一对（`#2C2A24` 底 / `#F2F0EB` 墨）在屏幕上是什么样。⚠️ 外面要用 `dark` 跑。
    func testD8_DarkCalendar() {
        let app = launch(perfArgs)
        openTab(1, app); sleep(2)
        let cal = named(["日历", "Calendar"], in: app)
        if cal.waitForExistence(timeout: 5) {
            cal.tap(); sleep(2); shot(app, "46-dark-calendar")
        } else {
            note("46-state", "calendar button not found")
        }
    }

    /// r7-09 的判据屏：RTL × 分析页**往下滚一屏**，把「消费最多」那一列（字符数不一样的
    /// 几个金额）拍全 —— 首屏那五个占比金额恰好位数相同，判别不出「按末位对齐」有没有生效。
    /// 2026-10-19 现状注（round2 · shots-2 · B080）：09-29 那一趟拍出的 `56b` 就是判别样本 ——
    /// 四位 / 三位金额同框，正文黑墨左缘 33.33 / 47.67（差 14.33）、右缘 126.67–127.00（`£428,81` 止于 124.00，
    /// 是末位「1」的字形侧距）⇒ 末位成列；
    /// 复量数在 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/shots-2/rtl/`。
    func testI5_RTLAnalysisScroll() {
        let app = launch(perfArgs + Self.rtl)
        openTab(1, app); sleep(4)
        scrollShot(app, "56b-rtl-analysis-scroll")
        scrollShot(app, "56c-rtl-analysis-scroll2")
    }

    /// r7-09 的第二块判据屏：RTL × 分析页 × `rmModules` 夹具 —— `perf1000` 那本账里
    /// 占比与商户金额的**位数恰好都一样**，两种对齐锚解出来的像素完全相同（09-06 那一趟的首屏判别不了）。
    /// 换一本账是为了拿到一个**位数不同**的数（例如一位数的百分比）。
    /// 2026-10-19 现状注（round2 · shots-2 · B080）：「位数恰好都一样」只对首屏成立 —— 滚一屏的 `56b`
    /// 就有四位 / 三位同框（见 `testI5` 的现状注）；百分比列 2026-09-23 已撤，今天只剩金额那一列。
    func testI6_RTLAnalysisModules() {
        let app = launch(rmArgs + Self.rtl)
        openTab(1, app); sleep(4)
        shot(app, "56d-rtl-analysis-modules")
        scrollShot(app, "56e-rtl-analysis-modules-scroll")
    }

    // MARK: - 2026-09-28 UI 简化第三轮：此前一张图都没有的屏（⛔ 都是补证据，零行为改动）
    //
    // 共同约定：入口一律按**当前代码里的** identifier / 行名找（出处写在各自的 test 上）；
    // 找不到就**照样拍一张**、名字带 `-missing`、原因写进同名 `-state` 附注 ——
    // 视觉验收要的是「这一屏长什么样」，而「入口不在了」本身也是要看见的事。

    /// 记账助手（设置 → 记账助手，`settings-smart-settings-row`）：
    /// ① 进页那一屏：空态（`assistant-empty-state`）；端侧模型判不就绪时是降级态（体检卡 +
    ///    「功能目录」那一行 `assistant-catalog-row`）—— 那时没有输入框，顺手点进目录拍一张就收工；
    /// ② 在输入框（`assistant-input`）里打「这个月花了多少」、点发送（`assistant-send`）之后那一屏。
    ///    ⚠️ 打字这条路要过路由、会问端侧模型 —— 模拟器上多半不通，回话可能是一张拒绝 / 出错卡，
    ///    也可能一直停在「正在看这句话…」：拍到什么算什么，等满 45 秒还在想就带 `-thinking`；
    /// ③ 再点输入框上方那颗查询 chip「这个月花了多少」—— 那条路**不调模型**（查询参数写在 chip 上，
    ///    碑在 `SmartSettingsView.queryChips`），模型通不通都能拍到一张真的答案卡。
    func testK1_Assistant() {
        let app = launch(perfArgs)
        openTab(2, app); sleep(2)
        let row = byID("settings-smart-settings-row", in: app)
        guard reveal(row, in: app) else {
            note("24-state", "settings-smart-settings-row not found / not hittable")
            shot(app, "24-assistant-missing"); return
        }
        row.tap(); sleep(3)
        let empty = byID("assistant-empty-state", in: app)
        let input = byID("assistant-input", in: app)
        let catalog = byID("assistant-catalog-row", in: app)
        let screen: String
        if empty.waitForExistence(timeout: 8) { screen = "empty" }
        else if catalog.exists { screen = "degraded" }
        else if input.exists { screen = "not-empty" }
        else { screen = "missing" }
        note("24-state", "screen: \(screen); input: \(input.exists); catalog row: \(catalog.exists)")
        shot(app, "24-assistant-\(screen)")

        guard input.exists else {
            if catalog.exists {
                catalog.tap(); sleep(2)
                shot(app, "24b-assistant-catalog")
            }
            return
        }

        // ② 打字 → 发送。
        input.tap(); sleep(1)
        input.typeText("这个月花了多少")
        sleep(1)
        let send = byID("assistant-send", in: app)
        let how: String
        if send.exists && send.isEnabled {
            send.tap(); how = "tapped assistant-send"
        } else {
            // 输入框吃回车即发送（`SmartSettingsView.inputBar` 里「回车即发送」那块碑）。
            input.typeText("\n"); how = "typed return (send button missing or disabled)"
        }
        let thinking = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "正在看这句话", "Reading that"))
            .firstMatch
        let typed = waitWhileThinking(thinking, upTo: 45)
        note("24b-state", "\(how); waited \(typed.seconds)s; still thinking: \(typed.stillThinking); \(keyboardState(app))")
        shot(app, typed.stillThinking ? "24b-assistant-typed-reply-thinking" : "24b-assistant-typed-reply")
        guard !typed.stillThinking else { return }

        // ③ 查询 chip。chips 只在空会话 / 输入框有焦点 / 上一轮没听懂时在场 ⇒ 不在就先点一下输入框。
        let chip = app.buttons
            .matching(NSPredicate(format: "label == %@ OR label == %@", "这个月花了多少", "How much did I spend this month"))
            .firstMatch
        if !chip.exists && input.exists { input.tap(); sleep(1) }
        guard chip.waitForExistence(timeout: 3) else {
            note("24c-state", "query chip not found; \(keyboardState(app))")
            shot(app, "24c-assistant-chip-reply-missing"); return
        }
        chip.tap()
        let byChip = waitWhileThinking(thinking, upTo: 15)
        note("24c-state", "tapped query chip; waited \(byChip.seconds)s; still thinking: \(byChip.stillThinking); \(keyboardState(app))")
        shot(app, byChip.stillThinking ? "24c-assistant-chip-reply-thinking" : "24c-assistant-chip-reply")
    }

    /// 等助手回话：「正在看这句话…」那一行消失即算回了。至少等 2 秒（那一行要先出现），最多 `limit` 秒。
    private func waitWhileThinking(_ thinking: XCUIElement, upTo limit: Int) -> (seconds: Int, stillThinking: Bool) {
        var waited = 0
        repeat {
            sleep(1); waited += 1
        } while waited < limit && (waited < 2 || thinking.exists)
        return (waited, thinking.exists)
    }

    /// 使用教程（设置 → 「使用教程」那一行 —— 它没有 identifier，按行名找）：首页 + 滚一屏 +
    /// 一张子页「多种币种怎么算？」（`TutorialView.explainerSection` 里那一行；设备跑不跑得动 AI 两支都有它）。
    func testK2_Tutorial() {
        let app = launch(perfArgs)
        openTab(2, app); sleep(2)
        let row = app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "使用教程", "How to use"))
            .firstMatch
        guard reveal(row, in: app, swipes: 8) else {
            note("25-state", "settings row 使用教程 not found / not hittable")
            shot(app, "25-tutorial-missing"); return
        }
        row.tap(); sleep(3)
        shot(app, "25-tutorial")
        scrollShot(app, "25b-tutorial-scroll")
        let subpage = app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "多种币种怎么算", "How are currencies handled"))
            .firstMatch
        guard reveal(subpage, in: app, swipes: 4) else {
            note("25c-state", "tutorial row 多种币种怎么算？ not found / not hittable")
            shot(app, "25c-tutorial-currency-missing"); return
        }
        subpage.tap(); sleep(2)
        shot(app, "25c-tutorial-currency")
    }

    /// 周期账（设置 → 周期账，`settings-recurring-row`），`rmModules` 夹具 + 全部模块。
    /// ⚠️ `rmModules` 这本账里**没有周期账模板**（`applyRMModulesSeed` 只播交易）：刚装好的机上拍到的
    ///   是空态（「还没有周期账」；2026-09-29 起空态里不再有「添加周期账」那颗钮，新建只走工具栏 ＋），
    ///   名字带 `-empty`；机上留着别处播的模板时才是列表。
    ///   ⛔ 刻意不先播 `recurringTemplates` 再换夹具：模板跨进程留在库里，外壳没卸 App 的话
    ///   （`ledger-shots.sh` 就不卸），之后的账单页会多出「待付」或到期那一行（看日子）。
    /// 末了点工具栏那颗 ＋（`recurring-add-button`）拍一张新建表单 —— 只看，不存。
    func testK3_Recurring() {
        let app = launch(rmArgs)
        openTab(2, app); sleep(2)
        let row = byID("settings-recurring-row", in: app)
        guard reveal(row, in: app) else {
            note("26-state", "settings-recurring-row not found / not hittable")
            shot(app, "26-recurring-missing"); return
        }
        row.tap(); sleep(3)
        let emptyTitle = app.staticTexts
            .matching(NSPredicate(format: "label == %@ OR label == %@", "还没有周期账", "No recurring items yet"))
            .firstMatch
        let isEmpty = emptyTitle.waitForExistence(timeout: 3)
        note("26-state", "empty state: \(isEmpty); annualized-block: \(byID("annualized-block", in: app).exists)")
        shot(app, isEmpty ? "26-recurring-empty" : "26-recurring")
        if !isEmpty { scrollShot(app, "26b-recurring-scroll") }
        let add = byID("recurring-add-button", in: app)
        guard add.waitForExistence(timeout: 5) else {
            note("26c-state", "recurring-add-button not found")
            shot(app, "26c-recurring-add-form-missing"); return
        }
        add.tap(); sleep(3)
        note("26c-state", keyboardState(app))
        shot(app, "26c-recurring-add-form")
    }

    /// 功能库（`rmModules` + 全部模块：卡上的开关是开着的那一档；`23-library` 拍的是模块全关的默认档）
    /// + 一张说明页：「往来」那张多成员卡（`concept-guide-dealings` → `ConceptGuideView`，页根
    /// `module-guide-page`）+ 展开页底的「使用说明」（`concept-guide-help`）再滚一屏。
    func testK4_LibraryGuide() {
        let app = launch(rmArgs)
        openTab(2, app); sleep(2)
        let library = byID("settings-module-library-row", in: app)
        guard reveal(library, in: app) else {
            note("27-state", "settings-module-library-row not found / not hittable")
            shot(app, "27-library-modules-missing"); return
        }
        library.tap(); sleep(2)
        shot(app, "27-library-modules")
        let guide = byID("concept-guide-dealings", in: app)
        guard reveal(guide, in: app, swipes: 2) else {
            note("27b-state", "concept-guide-dealings not found / not hittable")
            shot(app, "27b-library-guide-missing"); return
        }
        guide.tap(); sleep(2)
        let arrived = byID("module-guide-page", in: app).waitForExistence(timeout: 5)
        note("27b-state", "module-guide-page present: \(arrived)")
        shot(app, arrived ? "27b-library-guide" : "27b-library-guide-missing")
        let help = byID("concept-guide-help", in: app)
        guard reveal(help, in: app, swipes: 3) else {
            note("27c-state", "concept-guide-help not found / not hittable")
            shot(app, "27c-library-guide-help-missing"); return
        }
        help.tap(); sleep(1)
        shot(app, "27c-library-guide-help")
        scrollShot(app, "27d-library-guide-help-scroll")
    }

    /// 钱包三个下钻页（`rmModules` + 全部模块）。人行按 identifier 前缀认
    /// （`wallet-person-row-<桶键>-<币种>`，同 `WalletSwipeActionUITests.row`）—— 夹具里只有老王一个人。
    func testW1_WalletPerson() {
        let app = launch(rmArgs)
        let person = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "wallet-person-row-")).firstMatch
        openWalletRow(person, page: "iou-counterparty-page", shotName: "34-wallet-person", in: app)
    }

    /// 「借出借入 ›」→ 借出借入页。⭐ 顺带导一份标签树：页头「我欠别人」那一格在这本账里是空的，
    /// `StatBlock` 的「—」占位 2026-09-28 起读屏念「没有」—— 这份 txt 是它的运行期证据。
    func testW2_WalletIOU() {
        let app = launch(rmArgs)
        openWalletRow(byID("wallet-iou-row", in: app), page: "iou-page", shotName: "35-wallet-iou",
                      labelsName: "35x-wallet-iou-labels", in: app)
    }

    /// 「报销账 ›」→ 报销账页。
    func testW3_WalletClaims() {
        let app = launch(rmArgs)
        openWalletRow(byID("expense-claim-overview-row", in: app), page: "expense-claim-page",
                      shotName: "36-wallet-claims", in: app)
    }

    /// 钱包 tab → 把那一行滑进来 → 点 → 等落点页的页根 identifier → 拍（可选再导一份标签树）。
    private func openWalletRow(_ row: XCUIElement, page: String, shotName: String,
                               labelsName: String? = nil, in app: XCUIApplication) {
        openTab(3, app); sleep(3)
        guard reveal(row, in: app) else {
            note(shotName + "-state", "row not found / not hittable")
            shot(app, shotName + "-missing"); return
        }
        let label = row.label
        row.tap(); sleep(2)
        let arrived = byID(page, in: app).waitForExistence(timeout: 8)
        note(shotName + "-state", "tapped \"\(label)\"; \(page) present: \(arrived)")
        shot(app, arrived ? shotName : shotName + "-missing")
        if let labelsName { labels(app, labelsName) }
    }

    /// 详情页「添加标记」展开（`transaction-add-mark`，最末那张卡的最后一行）。
    /// `perf1000` 的账一个标记都没打过 ⇒ 这一行必在；展开后没打的那几颗接在它下面。
    func testA9_DetailAddMark() {
        let app = launch(perfArgs)
        openTab(0, app); sleep(3)
        guard openFirstBillRow(app) else {
            note("04b-state", "bill-row not found")
            shot(app, "04b-detail-add-mark-missing"); return
        }
        let addMark = byID("transaction-add-mark", in: app)
        guard reveal(addMark, in: app, swipes: 4) else {
            note("04b-state", "transaction-add-mark not found / not hittable")
            shot(app, "04b-detail-add-mark-missing"); return
        }
        addMark.tap(); sleep(1)
        note("04b-state", "transaction-add-mark tapped; value now: \(String(describing: addMark.value))")
        shot(app, "04b-detail-add-mark")
        scrollShot(app, "04c-detail-add-mark-scroll")
    }

    /// 记一笔 → 收键盘 → 展开「备注 · 去向 · 标记」（`more-fields-row`）→ 再滚一屏把展开后的行拍全。
    /// 用 `rmModules` + 全部模块：展开后的内容随模块开关变（例如去向菜单里有几档），拍全开那一档。
    /// ⚠️ 与 `testA3_AddForm` 的 `05d` 不是同一张：那一张是 `perf1000`、模块默认档，也不往下滚。
    func testA3b_AddFormMoreExpanded() {
        let app = launch(rmArgs)
        openTab(0, app); sleep(3)
        guard openAddForm(app) else {
            note("06-state", "add button not found")
            shot(app, "06-add-form-more-missing"); return
        }
        dismissKeyboard(app, stateName: "06-keyboard-after-dismiss")
        let more = byID("more-fields-row", in: app)
        guard reveal(more, in: app, swipes: 2) else {
            note("06-state", "more-fields-row not found / not hittable; \(keyboardState(app))")
            shot(app, "06-add-form-more-missing"); return
        }
        more.tap(); sleep(1)
        note("06-state", "more-fields-row tapped; \(keyboardState(app))")
        shot(app, "06-add-form-more-expanded")
        scrollShot(app, "06b-add-form-more-expanded-scroll")
    }
}
