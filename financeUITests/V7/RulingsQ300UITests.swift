//
//  RulingsQ300UITests.swift
//  financeUITests · 所有者 2026-12-05 那一批裁定（题 300 / 301 / 302 / 305 + D9 补漏）的界面冒烟：每条裁定在真 App 里点一遍，认它到的是哪一页
//
//  这个类按裁定往下接着写（后面几路写手把 302 / 305 / D9 的几条接在这里），启动写法同 `S3OwedShareUITests`：
//  从稿图屏起（夹具库，`-v7Fixture mockup -v7Screen <id>`），不联网、不碰模型（`-STDebugOnDeviceModel` 钉成 none：不看宿主有没有 Apple 智能）。
//
//  · 301 B / 330 A（长按店面）：A1 街区首页长按一块普通店面 → A17 一家店；点一下仍是 A2 进店；长按之后松手不再叠一个 A2；
//    钱庄不挂长按（按住再松手照点一下走，进 A19）；按 0.3 秒就松仍是点一下；从店面上起手横滑街照样滑；A29 别的币种的街不挂长按（长按那一下照点一下走，进 A2）。
//    认页面：A17 上有「进店付款」钮、A2 上有右上「关掉」钮（A2 是整页盖上来的、顶上没有竖栏）。
//  · 302 B（主币种弹层里去别的街）：从设置（16b）点「主币种」开 E5 → 币种列表下面多一行「去日元街」；点它 → 弹层收起、什么都不存（主币种仍是英镑）、
//    街区那一栏推出日元街（A29，夹具 11.24 那天日元街是一条过了期的老街）；从 A29 点顶上「£ 英镑街」胶囊回 A1；键盘占着屏幕时（E5 里搜币种）那一行收起。
//    键盘这一条不靠真键盘：用调试构建专用的 `-v7FakeKeyboard 336`（`STKeyboard.fakeHeight`，宿主把它当键盘高度喂给弹层的 `\.stKeyboardOverlap`，列表和那一块的收放都照它走），
//    因为模拟器上真键盘起不起来看当时的状态（模拟器重启过一次之后不再弹屏幕键盘，`app.keyboards` 却仍报「存在」）；收 / 放的判断另有单测 `HomeCurrencyStreetsTests` 钉着。
//    认页面：A29 上有「¥ 日元街 · 10.03 起」那颗胶囊（A1 顶上不摆过了期的老街，没有它）。
//  · 305 A + D9 补漏（电力条点了开 E2、月结单卡每一行去 C2）：聊天里的电力条（D16，稿图 82）点了开「本月电力 · 总额度」弹层（E2）；
//    街区首页（A1，02 规划派那一屏有电力条）的电力条点了同样开 E2（写法换成按钮之后去处不变）；月结单卡（D9，稿图 81）三行小票每一行点了都去那一期的月结单（C2），
//    TOTAL 一行点了没反应。认页面：E2 上有标题「本月电力 · 总额度」；C2 上有「存成图片」钮和返回「账本」的钮（D9 卡自己和聊天页上都没有）。
//  · 换主币种后街区当场跟着变（领班 2026-12-06 · W21）：从设置（16b）点「主币种」开 E5 → 选港币 → 「就 HK$ HKD」→ 收起设置回到掌柜频道 → 点竖栏「街区」（不是重开 App）
//    → A1 今天块的钱当场是 HK$ 的、旧的「£49.50」不在了。夹具钉着时钟（`-v7Now`）、没有任何存库，所以既不是「每 30 秒看钟」刷的、也不是 `didSave` 刷的：
//    靠的是 `StreetHome` 盯着主币种那一格（`StreetHomeWatch`）。只等 5 秒，不等 30 秒。
//
//  跑法：bash scripts/v7/test.sh financeUITests/RulingsQ300UITests
//

import XCTest

final class RulingsQ300UITests: XCTestCase {

    static let pinnedNow = "2026-11-24T09:41:00"
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - 301 B：A1 长按店面进店页

    /// 长按咖啡 → A17；松手之后没有再叠一个 A2；从 A17 返回回到的是 A1。
    @MainActor
    func test301_LongPressShopOpensShopPageAndDoesNotStackShopPay() throws {
        launch(screen: "01-street")
        let coffee = shopFront("咖啡")
        XCTAssertTrue(coffee.waitForExistence(timeout: 10), "A1 上应有咖啡店面")
        XCTAssertTrue(coffee.isHittable, "咖啡店面应在屏幕上、点得到")

        coffee.press(forDuration: 1.2)                      // 按满 0.5 秒当场去店页，之后手指还按着，1.2 秒时才松
        XCTAssertTrue(payInShopButton().waitForExistence(timeout: 5), "长按应进 A17（一家店：有「进店付款」钮）")
        pause(1)                                            // 给「松手那一下」留出落到别处的时间
        XCTAssertTrue(payInShopButton().exists, "松手之后仍在 A17")
        XCTAssertFalse(closeButton().exists, "松手那一下不该再叠一个 A2（进店付款页，右上有「关掉」）")
        shot("301-A-长按后的店页")

        tap(backButton())                                   // A17 的「‹ 街区」
        XCTAssertTrue(shopFront("咖啡").waitForExistence(timeout: 5), "从 A17 返回应回到 A1")
        XCTAssertFalse(closeButton().exists, "返回回到的是 A1，底下没有叠着的 A2")
        XCTAssertFalse(payInShopButton().exists)
    }

    /// 点一下同一块 → A2（不是 A17）。
    @MainActor
    func test301_TapShopStillOpensShopPay() throws {
        launch(screen: "01-street")
        let coffee = shopFront("咖啡")
        XCTAssertTrue(coffee.waitForExistence(timeout: 10))
        coffee.tap()
        XCTAssertTrue(closeButton().waitForExistence(timeout: 5), "点一下应进 A2（进店付款页，右上有「关掉」）")
        XCTAssertFalse(payInShopButton().exists, "点一下不该进 A17")
        shot("301-B-点一下进店")
    }

    /// 长按之后的下一次点一下照样进店（松手那一下的拦截不能留到下一次）。
    @MainActor
    func test301_TapAfterALongPressIsNotSwallowed() throws {
        launch(screen: "01-street")
        shopFront("咖啡").press(forDuration: 1.0)
        XCTAssertTrue(payInShopButton().waitForExistence(timeout: 5))
        tap(backButton())
        let coffee = shopFront("咖啡")
        XCTAssertTrue(coffee.waitForExistence(timeout: 5))
        coffee.tap()
        XCTAssertTrue(closeButton().waitForExistence(timeout: 5), "长按回来之后的第一下点按应进 A2，不能被吞")
    }

    /// 钱庄不挂长按：按住再松手照点一下走，进 A19（借还）；不进店页、不进 A2。
    /// （2026-12-05 在模拟器上实测：系统没有把「按住再松手」吞掉，确实落在 A19。）
    @MainActor
    func test301_LongPressBankFallsBackToTheTapAndOpensTheBank() throws {
        launch(screen: "01-street")
        let bank = scrollToShopFront("钱庄")
        bank.press(forDuration: 1.2)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "借还")).firstMatch.waitForExistence(timeout: 5),
                      "钱庄按住再松手应照点一下走，进 A19（借还）")
        XCTAssertFalse(payInShopButton().exists, "钱庄长按不该进 A17")
        XCTAssertFalse(closeButton().exists, "钱庄长按不该进 A2")
        shot("301-C-钱庄长按之后落在A19")
    }

    /// 慢一点的点按（按 0.3 秒就松，不到长按时长）仍是点一下：进 A2，不进 A17。
    @MainActor
    func test301_ASlowTapUnderTheLongPressTimeStillEntersTheShop() throws {
        launch(screen: "01-street")
        let coffee = shopFront("咖啡")
        XCTAssertTrue(coffee.waitForExistence(timeout: 10))
        coffee.press(forDuration: 0.3)
        XCTAssertTrue(closeButton().waitForExistence(timeout: 5), "按 0.3 秒就松应是点一下，进 A2")
        XCTAssertFalse(payInShopButton().exists, "没按满长按时长，不该进 A17")
    }

    /// 从一块店面上起手横滑：街照样滑得动。
    @MainActor
    func test301_SwipeStartingOnAShopStillScrollsTheStreet() throws {
        launch(screen: "01-street")
        let coffee = shopFront("咖啡")
        XCTAssertTrue(coffee.waitForExistence(timeout: 10))
        let before = coffee.frameOnceStable().minX   // 参照值：等页面停稳再量（要和横滑之后比）
        shot("301-D-横滑前")
        let start = coffee.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -220, dy: 0)))
        pause(1)
        let after = coffee.frame.minX
        XCTAssertLessThan(after, before - 60, "从咖啡上起手左滑 220pt，街应跟着往左挪（前 \(before) → 后 \(after)）")
        XCTAssertFalse(payInShopButton().exists, "横滑不该变成长按去店页")
        XCTAssertFalse(closeButton().exists, "横滑不该变成点一下进店")
        shot("301-D-横滑后")
    }

    // MARK: - 330 A：A29 别的币种的街不挂长按

    /// A29（日元街）长按一块店面 → 照点一下走，进 A2，不是 A17。
    @MainActor
    func test330_LongPressOnTheOtherCurrencysStreetGoesToShopPayNotShopPage() throws {
        launch(screen: "25-yen")
        let shop = try firstShopFront()
        shop.press(forDuration: 1.2)
        XCTAssertTrue(closeButton().waitForExistence(timeout: 5), "A29 长按应照点一下走，进 A2")
        XCTAssertFalse(payInShopButton().exists, "A29 不挂长按，不该进 A17")
        shot("330-A29长按后")
    }

    // MARK: - 302 B：E5 里去别的街

    /// 设置 → 点「主币种」开 E5 → 看得到「去日元街」→ 点它 → 弹层收起、到 A29（日元街）；主币种没被改；从 A29 点「£ 英镑街」回 A1。
    @MainActor
    func test302_HomeCurrencySheetGoToYenStreetOpensTheOtherStreet() throws {
        launch(screen: "16b-settings-more")
        openHomeCurrencySheet()
        let go = goToYenStreet()
        XCTAssertTrue(go.waitForExistence(timeout: 5), "E5 里币种列表下面应有「去日元街」\n\(app.debugDescription)")
        XCTAssertTrue(go.isHittable, "「去日元街」应在屏幕上、点得到")
        shot("302-E5-多了去日元街一行")

        tap(go)
        XCTAssertTrue(yenStreetChip().waitForExistence(timeout: 10), "点了「去日元街」应到 A29（顶上有「¥ 日元街 · 10.03 起」胶囊）\n\(app.debugDescription)")
        XCTAssertFalse(goToYenStreet().exists, "弹层应已收起")
        XCTAssertFalse(app.buttons["就 £ GBP"].exists, "弹层应已收起（「就 …」钮不在了）")
        let homeChip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "£ 英镑街")).firstMatch
        XCTAssertTrue(homeChip.exists, "什么都没存：主币种仍是英镑，A29 顶上主街胶囊是「£ 英镑街」")
        shot("302-A29-日元街")

        tap(homeChip)                                       // 现成的出口：顶上主币种街的胶囊 → A1
        XCTAssertTrue(shopFront("咖啡").waitForExistence(timeout: 5), "点主街胶囊应回 A1")
        XCTAssertFalse(yenStreetChip().exists, "A1 顶上不摆过了期的老街胶囊")
        shot("302-回到A1")
    }

    /// 键盘占着屏幕时这一行收起，没有键盘时在。用 `-v7FakeKeyboard 336`（假键盘，DEBUG 才认）代替真键盘：
    /// 宿主把 336 当键盘高度喂给弹层（`STSheetHost.keyboardOverlap`），E5 的列表缩到 150、「去日元街」那一块收起。
    /// 先带假键盘启动断言「不在」，再不带假键盘重新启动断言「在」（对照，免得「不在」只是没找到）。
    @MainActor
    func test302_TheStreetRowIsHiddenWhileTheKeyboardTakesTheSpace() throws {
        launch(screen: "16b-settings-more", extraArguments: ["-v7FakeKeyboard", "336"])
        openHomeCurrencySheet()
        pause(1.5)                                          // 给收起的动画（0.25 秒）和「读一次街」留出时间
        XCTAssertFalse(goToYenStreet().exists, "键盘占着屏幕时「去日元街」应收起\n\(app.debugDescription)")
        XCTAssertTrue(app.buttons["取消"].exists, "弹层本身应还在（「取消」钮）")
        shot("302-E5-键盘占着时收起")
        app.terminate()

        launch(screen: "16b-settings-more")
        openHomeCurrencySheet()
        XCTAssertTrue(goToYenStreet().waitForExistence(timeout: 5), "没有键盘时「去日元街」应在\n\(app.debugDescription)")
        shot("302-E5-没有键盘时在")
    }

    // MARK: - 305 A：电力条点了开 E2

    /// 聊天里的电力条（D16，稿图 82 第二轮「电力还剩多少」）点了 → E2 弹层开出来；弹层里点「取消」收回聊天。
    @MainActor
    func test305_ChatPowerBarOpensThePowerSheet() throws {
        launch(screen: "82-chat-trend")
        let bar = powerBar()                                 // 四个频道的页都在读屏树里，街区那条电力条也在（藏在聊天页后面）：只认点得到的那一条
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "D16：聊天里应有一条电力条（按钮，标签里有「本月电力」）\n\(app.debugDescription)")
        XCTAssertTrue(bar.isHittable, "D16：聊天里的电力条应在屏幕上、点得到 frame=\(bar.frame)\n\(app.debugDescription)")
        shot("305-D16-电力条静止")
        XCTAssertFalse(powerSheetTitle().exists, "点之前弹层不该开着")
        tap(bar)
        XCTAssertTrue(powerSheetTitle().waitForExistence(timeout: 5), "点了聊天里的电力条应开 E2（标题「本月电力 · 总额度」）\n\(app.debugDescription)")
        shot("305-D16-点了之后的E2")
        tap(app.buttons["取消"].firstMatch)
        XCTAssertFalse(powerSheetTitle().exists, "点「取消」弹层应收起")
        XCTAssertTrue(powerBar().exists, "收起之后回到聊天，电力条还在")
    }

    /// 街区首页（A1，02 规划派）的电力条点了 → 同一张 E2。
    @MainActor
    func test305_StreetPowerBarOpensThePowerSheet() throws {
        launch(screen: "02-plan")
        let bar = powerBar()
        XCTAssertTrue(bar.waitForExistence(timeout: 10), "A1（02 规划派）应有电力条（按钮，标签里有「本月电力」）\n\(app.debugDescription)")
        shot("305-A1-电力条静止")
        XCTAssertTrue(bar.isHittable, "A1：电力条应在屏幕上、点得到")
        tap(bar)
        XCTAssertTrue(powerSheetTitle().waitForExistence(timeout: 5), "点了街区首页的电力条应开 E2\n\(app.debugDescription)")
        shot("305-A1-点了之后的E2")
    }

    // MARK: - D9：月结单卡每一行去 C2

    /// 月结单卡（D9，稿图 81）上的三行都是按钮；点第一行 → C2（那一期的月结单，账本频道）。
    @MainActor
    func testD9_EveryStatementCardRowIsAButtonAndOpensTheStatement() throws {
        launch(screen: "81-chat-statement")
        let rows = statementRows()
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10), "D9：月结单卡上应有可点的行（标签像「2 张 … 1,228.00」）\n\(app.debugDescription)")
        XCTAssertEqual(rows.count, 3, "D9：三行都该是按钮（读屏念成「按钮」，不再是灰着的）\n\(app.debugDescription)")
        shot("D9-月结单卡静止")
        XCTAssertFalse(statementPageMarker().exists, "点之前不在 C2")
        let second = rows.element(boundBy: 1)               // 点中间那一行，证明不是只有第一行接了
        XCTAssertTrue(second.isHittable, "D9：行应在屏幕上、点得到")
        tap(second)
        XCTAssertTrue(statementPageMarker().waitForExistence(timeout: 5), "点月结单卡上的一行应去 C2（有「存成图片」钮）\n\(app.debugDescription)")
        shot("D9-点一行之后的C2")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "账本")).firstMatch.exists, "C2 顶上应有「‹ 账本」返回")
    }

    /// 卡底「打开月结单 ›」照旧去 C2；TOTAL 一行和底下那行小字点了没反应（不是按钮）。
    @MainActor
    func testD9_TotalRowIsNotAButtonAndTheFootLinkStillOpensTheStatement() throws {
        launch(screen: "81-chat-statement")
        XCTAssertTrue(app.staticTexts["TOTAL"].firstMatch.waitForExistence(timeout: 10), "D9 卡上应有 TOTAL 一行\n\(app.debugDescription)")
        let total = onScreen(app.staticTexts.matching(NSPredicate(format: "label == %@", "TOTAL")))     // 账本频道的月结单页等也有 TOTAL，只认屏幕上的这一个
        XCTAssertTrue(total.isHittable, "聊天里月结单卡的 TOTAL 应在屏幕上 frame=\(total.frame)\n\(app.debugDescription)")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "TOTAL")).firstMatch.exists, "TOTAL 一行不该是按钮")
        total.tap()
        pause(1)
        XCTAssertFalse(statementPageMarker().exists, "点 TOTAL 一行不该去 C2")

        let foot = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "打开月结单")).firstMatch
        XCTAssertTrue(foot.waitForExistence(timeout: 5), "D9 卡底应有「打开月结单 ›」")
        tap(foot)
        XCTAssertTrue(statementPageMarker().waitForExistence(timeout: 5), "卡底链接应去 C2")
    }

    // MARK: - 换主币种后街区当场跟着变

    /// 设置里把主币种从英镑换成港币 → 回街区（切竖栏，不重开 App）→ A1 今天块当场是港币（夹具的小票都是英镑，所以今天块是 HK$0、旧的 £49.50 不在了）。
    /// 夹具钉着时钟、换币种不存库，所以只有「盯着主币种那一格」这一条路能让 A1 当场变；改之前这里要等到下一分钟 / 下一次存库才变。
    @MainActor
    func testHomeCurrencyChangeShowsOnTheStreetRightAway() throws {
        launch(screen: "16b-settings-more")
        openHomeCurrencySheet()
        let hkd = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "HK$ HKD")).firstMatch
        XCTAssertTrue(hkd.waitForExistence(timeout: 5), "E5 里应有「HK$ HKD」一行\n\(app.debugDescription)")
        if !hkd.isHittable {                                 // 币种列表比一屏长：往上滑到点得到为止
            let list = app.scrollViews.element(boundBy: app.scrollViews.count - 1)
            var tries = 0
            while !hkd.isHittable && tries < 4 {
                list.swipeUp()
                pause(0.5)
                tries += 1
            }
        }
        tap(hkd)
        let use = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "就 HK$")).firstMatch
        XCTAssertTrue(use.waitForExistence(timeout: 5), "选了港币之后应有「就 HK$ HKD」钮\n\(app.debugDescription)")
        tap(use)
        XCTAssertFalse(app.staticTexts["主币种 · 主街的币种"].exists, "点了「就 …」弹层应已收起")
        shot("W21-E5换成港币之后的设置页")

        // 回到街区：设置页左上「‹ 掌柜」回掌柜频道，再点竖栏「街区」
        let back = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "掌柜")).firstMatch
        if back.waitForExistence(timeout: 5) { tap(back) }
        let spineStreet = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "CH·01")).firstMatch
        XCTAssertTrue(spineStreet.waitForExistence(timeout: 5), "竖栏应有「街区」（CH·01）\n\(app.debugDescription)")
        tap(spineStreet)

        // 只等 5 秒：改之前 A1 在这之后一直是 £49.50，要等「每 30 秒看钟」且分钟变了（钉着时钟则永远不变）才会换
        let hkMoney = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "HK$")).firstMatch
        XCTAssertTrue(hkMoney.waitForExistence(timeout: 5), "换成港币后回到街区，今天块应当场显示 HK$\n\(app.debugDescription)")
        XCTAssertTrue(hkMoney.isHittable, "HK$ 的那一处应在屏幕上（A1 的今天块），不是藏在别的频道里 frame=\(hkMoney.frame)")
        XCTAssertFalse(app.staticTexts["£49.50"].exists, "旧主币种的今天块（£49.50）不该还在")
        shot("W21-换成港币之后的街区")
    }

    // MARK: - 小件

    /// 电力条（聊天里的 / 街区首页的）：读屏标签里有「本月电力」的那颗按钮；几个频道的页同时在读屏树里时，只认点得到的那一条。
    @MainActor
    private func powerBar() -> XCUIElement {
        onScreen(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "本月电力")))
    }

    /// 一组同名东西里点得到的第一个（没有点得到的就给第一个，让后面的断言去报错）。
    @MainActor
    private func onScreen(_ query: XCUIElementQuery) -> XCUIElement {
        query.allElementsBoundByIndex.first(where: { $0.isHittable }) ?? query.firstMatch
    }

    /// E2 上的标题（弹层开着才有）。
    @MainActor
    private func powerSheetTitle() -> XCUIElement {
        app.staticTexts["本月电力 · 总额度"].firstMatch
    }

    /// 月结单卡上三行小票：标签像「2 张 房租… 1,228.00」的按钮（第一格是「N 张」）。
    @MainActor
    private func statementRows() -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label MATCHES %@", "^[0-9]+ 张.*[0-9],?[0-9]*\\.[0-9]{2}.*$"))
    }

    /// C2（月结单页）上认得出它的东西：「存成图片」钮。
    @MainActor
    private func statementPageMarker() -> XCUIElement {
        app.buttons["存成图片"].firstMatch
    }

    /// 设置页（16b 稿图屏）上找到「主币种」那一行，没在屏幕上就往下拉（页面往上滑）到点得到为止，点开 E5。
    @MainActor
    private func openHomeCurrencySheet() {
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "主币种")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "设置页应有「主币种」那一行\n\(app.debugDescription)")
        var tries = 0
        while !row.isHittable && tries < 6 {
            let page = app.scrollViews.firstMatch
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                .press(forDuration: 0.05, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)))
            pause(0.6)
            tries += 1
        }
        XCTAssertTrue(row.isHittable, "「主币种」那一行没滑到屏幕上\n\(app.debugDescription)")
        row.tap()
        pause(1)
        XCTAssertTrue(app.staticTexts["主币种 · 主街的币种"].waitForExistence(timeout: 5), "应开出 E5（标题「主币种 · 主街的币种」）")
    }

    /// E5 里那一行「去日元街」（读屏标签就是这几个字）。
    @MainActor
    private func goToYenStreet() -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "去日元街")).firstMatch
    }

    /// A29 顶上日元街那颗胶囊「¥ 日元街 · 10.03 起」。
    @MainActor
    private func yenStreetChip() -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "¥ 日元街")).firstMatch
    }

    @MainActor
    private func launch(screen: String, extraArguments: [String] = []) {
        XCUIDevice.shared.appearance = .light
        app = XCUIApplication()
        app.launchArguments = ["-v7Fixture", "mockup", "-v7Screen", screen, "-v7Lang", "zh", "-v7Theme", "light",
                               "-v7Now", Self.pinnedNow, "-STDebugOnDeviceModel", "none"] + extraArguments
        app.launch()
        app.waitForWindowToFillScreen()   // 等系统启动放大动画落完再往下走（UITestSettle.swift）
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "App 30 秒没到前台")
        pause(3)
    }

    /// 街上的一块店面：读屏标签是「店名 金额 次数」，按店名开头认。
    @MainActor
    private func shopFront(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + " ")).firstMatch
    }

    /// A29 上不知道有哪几家店：取标签像「店名 ¥金额 次数」、点得到的第一颗（顶上「¥ 日元街 · 10.03 起」那颗胶囊以 ¥ 开头，不算）。
    @MainActor
    private func firstShopFront() throws -> XCUIElement {
        let shops = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "^[^ ¥£]+ ¥[^ ]+ .+$"))
        XCTAssertTrue(shops.firstMatch.waitForExistence(timeout: 10), "A29 上应有店面\n\(app.debugDescription)")
        for i in 0..<shops.count {
            let e = shops.element(boundBy: i)
            if e.isHittable { return e }
        }
        throw XCTSkip("A29 上没有点得到的店面")
    }

    /// 街上那一排（横向的 ScrollView：宽 300 以上、高 200 以内）。
    @MainActor
    private func streetRow() -> XCUIElement {
        let rows = app.scrollViews.allElementsBoundByIndex.filter { $0.frame.height < 200 && $0.frame.width > 300 }
        return rows.first ?? app.scrollViews.firstMatch
    }

    /// 把一排往左滑到某块店面点得到为止（最多 6 下）。
    @MainActor
    private func scrollToShopFront(_ name: String) -> XCUIElement {
        let target = shopFront(name)
        let row = streetRow()
        var tries = 0
        while !(target.exists && target.isHittable) && tries < 6 {
            let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -260, dy: 0)))
            pause(0.8)
            tries += 1
        }
        XCTAssertTrue(target.exists && target.isHittable, "没滑到「\(name)」\n\(app.debugDescription)")
        return target
    }

    @MainActor private func payInShopButton() -> XCUIElement { app.buttons["进店付款"].firstMatch }
    @MainActor private func closeButton() -> XCUIElement { app.buttons["关掉"].firstMatch }
    @MainActor private func backButton() -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "街区")).element(boundBy: 0)
    }

    @MainActor
    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "要点的东西没出现：\(element)", file: file, line: line)
        element.tap()
        pause(1)
    }

    @MainActor
    private func attachment(name: String) -> XCTAttachment {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        return a
    }

    @MainActor
    private func shot(_ name: String) {
        add(attachment(name: name))
    }

    private func pause(_ seconds: TimeInterval) {
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "等 \(seconds) 秒")], timeout: seconds)
    }
}
