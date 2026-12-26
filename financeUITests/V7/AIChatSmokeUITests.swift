//
//  AIChatSmokeUITests.swift
//  financeUITests · v7 AI 接口批 · 掌柜会话路的界面冒烟（SMOKE；说明与实数见 docs/v7/ai/SMOKE-NOTES.md）
//
//  在真的 App 里从掌柜条打一句、一路点到写库：同意卡 → 端侧 / 规则 / 云端（没配转发服务）三种大脑的落点 → 卡上的钮 → 库。
//  每一步截图存成 XCTAttachment（keepAlways，名字「S<路>-<步>-<是什么>」），同时附一份当时的无障碍树（「…-tree」），
//  断言对不上时看树最快。
//
//  启动：`-v7Fixture mockup -v7Screen 01-street -v7Lang zh -v7Theme dark -v7Now 2026-11-24T09:41:00`（内存库 + 稿图数据集；
//  夹具启动时联网同意被重置成「没问过」，所以每条路的第一句都先出同意卡）。
//  中文输入：`XCUIElement.typeText` 在这台模拟器（iOS 27.2，英文键盘）上直接打得进中文，每次都核对输入框里的字。
//  发完一句键盘应自己收起（UX1 修了 SMOKE-NOTES D1，S1 断言它）；`hideKeyboard()` 留着兜底：键盘还在就在输入框里按回车
//  （空句回车 = `submit("")`，什么都不办）。键盘起着时会话流最后一块要在掌柜条上面（S1 的「-05b」）。
//  跑法（只跑这一个类）：`V7_JOBS=2 bash scripts/v7/test.sh financeUITests/AIChatSmokeUITests`
//
//  ⛔ 不配转发服务、不连外网：同意联网之后要模型的那一句不会有请求出设备 —— 第四轮 W7（审查清单 B8，字照稿图 173）起落「这一版的掌柜还联不了网，
//  这句没发出去。点招牌手记照常。」、不给「再试一次」（没配服务地址，重试也没用）；原来是「现在连不上…」+「再试一次」。
//  S3 要点「再试一次」：那一条另带一份脚本化的假上游（`ST_DEBUG_ASSISTANT_SCRIPT`，两步都是 504 `upstream_timeout` = 连不上），
//  照旧落「现在连不上…」+「再试一次」；同样不连外网。
//  手机上有没有自带的 Apple 模型，由启动参数 `-STDebugOnDeviceModel ready|none` 定（`OnDeviceModelGate`，只在调试构建 + 夹具模式下认），不看宿主 Mac 开没开 Apple 智能 ⇒ 结果不随宿主变：
//  · `ready` = 当作有手机自带的模型；模型那几跳（`route` / `sentence` / …）由规则层替身 `RulesOnlyKeeperModel` 代答（`RootComposition.wire` 在这个口子下换上），不跑真模型 ⇒ 任何 Mac 上结果一样。
//  · `none` = 当作没有（没有 Apple 智能的手机上真实的状态）：规则接不住的话落「这句要联网才答得了」。
//  `launch(model:)` 必须挑一种（`DeviceModel`），同意卡标题与「先不用」那一行按它认，每条测试只认它那一种：
//  · `.ready`（标题「掌柜联网能听懂更多」）：S1 中 / 英（额度那句规则接住）、S2「星巴克 32」（模型的 `route` / `sentence` 两跳由替身答出草稿卡）、
//    S4「每月房租 800」（`route` 由替身答出指路那句）、S6。单测 `OnDeviceModelDebugKnobTests` 按这几条实际的同意状态把每一句喂过：模型只会被替身代答。
//  · `.absent`（标题「掌柜要联网才听得懂」）：S3、S5。这两条核没有模型时的样子：规则接不住的那一句（「为什么这个月比上个月多」）落「这句要联网才答得了」+「让掌柜联网」。
//  本类只断言契约定死的落点（同意卡、规则句、要联网 / 连不上两句、卡的状态、库）。
//

import XCTest

final class AIChatSmokeUITests: XCTestCase {

    static let pinnedNow = "2026-11-24T09:41:00"
    /// 端侧模型在模拟器上慢：等「掌柜在翻账本」收起最多这么久。
    static let thinkTimeout: TimeInterval = 120

    var app: XCUIApplication!
    var t = Strings.zh
    /// 这一条测试启动时挑的那一种（`launch(model:)` 设；用它之前一定先 `launch`）。
    private(set) var model: DeviceModel!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    // MARK: - S1 规则 → 确认小票 → 写库

    @MainActor func testS1RuleConfirmWritesZh() throws { try runS1(.zh) }

    @MainActor func testS1RuleConfirmWritesEn() throws { try runS1(.en) }

    @MainActor
    private func runS1(_ strings: Strings) throws {
        t = strings
        let p = "S1\(t.suffix)"
        launch(model: .ready)
        shot("\(p)-01-街区")
        XCTAssertFalse(aiLabel.exists, "街区频道不该有「\(t.aiLabel)」那行字")

        say(t.limitSentence)
        shotWithKeyboard("\(p)-02-发完键盘收了")
        // D1 ①（UX1 修）：点发送钮和按回车一样收键盘；新出的同意卡整张在掌柜条上面，钮看得见、点得到。
        XCTAssertTrue(keyboardGone(), "点了「发给掌柜」键盘应收起")
        let accept0 = button(containing: t.consentAccept)
        XCTAssertTrue(accept0.waitForExistence(timeout: 10), "发完一句应出同意卡")
        XCTAssertLessThanOrEqual(accept0.frame.maxY, barTop, "同意卡的钮应在掌柜条上面看得见")
        // 掌柜频道根页：掌柜条正下面常驻「\(t.aiLabel)」；它在条下面、在屏幕里（同意卡的钮在条上面那条见上）。
        let label0 = aiLabel
        XCTAssertTrue(label0.waitForExistence(timeout: 5), "掌柜频道根页条下面应有「\(t.aiLabel)」")
        XCTAssertEqual(label0.label, t.aiLabel, "那行字的内容不对")
        XCTAssertGreaterThanOrEqual(label0.frame.minY, app.buttons[t.send].frame.maxY, "那行字应在掌柜条下面")
        XCTAssertLessThanOrEqual(label0.frame.maxY, app.frame.maxY, "那行字应在屏幕里")
        XCTAssertTrue(waitText(consentTitle, 15), "第一次用掌柜应当先出同意卡")
        XCTAssertTrue(anyText(t.declineMeans(model)).exists, "「先不用」那一行的值应是这一种（\(model.rawValue)）的那一句")
        XCTAssertTrue(app.buttons.matching(label: t.consentDecline).firstMatch.exists)
        XCTAssertTrue(button(containing: t.consentAccept).exists)
        // R7A（2026-11-17）：同意卡多了「隐私政策」那一行（整行能点、开隐私政策网页）；这里只断言它在、⛔ 不点（网页还没上线）。
        XCTAssertTrue(app.buttons["keeper.consent.privacy"].exists, "同意卡上应有隐私政策那一行（能点）")
        shot("\(p)-03-同意卡")

        tap(app.buttons.matching(label: t.consentDecline).firstMatch)
        // 规则句：「先不用」之后掌柜引擎的规则那一步就认得（不进模型）⇒ 在同一轮上出确认小票。
        XCTAssertTrue(waitText(t.limitConfirmTitle, 30), "「先不用」之后应当出额度的确认小票")
        XCTAssertTrue(waitText(t.consentAnsweredDecline, 2), "同意卡底应收成「你选了「先不用」」")
        let ok = app.buttons.matching(label: t.ok).firstMatch
        XCTAssertTrue(ok.waitForExistence(timeout: 5), "确认小票上应有「好」")
        reveal(ok)
        shot("\(p)-04-确认小票")
        XCTAssertEqual(countTexts(t.youPrefix), 1, "一句话只应有一条「你」")

        tap(ok)
        XCTAssertTrue(waitText(t.stampEdited, 10), "按「好」之后卡应收成盖了「已改」章的回执行")
        XCTAssertTrue(waitText(t.byKeeper, 2), "回执行应写「· 掌柜做的」")
        XCTAssertFalse(app.buttons.matching(label: t.ok).firstMatch.exists, "按过之后「好」不该还在")
        // D2（UX1 修）：同意卡是这一轮的第一块 ⇒ 排在你那句之后、掌柜那句之前。
        XCTAssertTrue(waitText(t.doneSay, 5), "按「好」之后掌柜应说「改好了…」")
        assertAbove(anyText(t.consentAnsweredDecline), anyText(t.doneSay), "同意卡应排在掌柜那句上面")
        XCTAssertTrue(aiLabel.exists, "掌柜说完之后那行「\(t.aiLabel)」应还在")
        // 会话流自己滚到底（不靠测试拖）：最后一块（回执行）在掌柜条上面。
        assertVisibleAboveBar(anyText(t.stampEdited), "按「好」之后回执行应自己滚进掌柜条上面")
        shot("\(p)-05-回执行")
        // D1 ②（UX1 修）：点回掌柜条接着打字，键盘起着时最后一块（回执行）和掌柜那句仍在条上面。
        focusBar()
        shotWithKeyboard("\(p)-05b-键盘起来最后一块看得见")
        assertVisibleAboveBar(anyText(t.stampEdited), "键盘起着时最后一块（回执行）应在掌柜条上面")
        assertVisibleAboveBar(anyText(t.doneSay), "键盘起着时掌柜那句应在掌柜条上面")
        let label1 = aiLabel
        XCTAssertTrue(label1.exists, "键盘起着时那行「\(t.aiLabel)」应还在")
        XCTAssertGreaterThanOrEqual(label1.frame.minY, app.buttons[t.send].frame.maxY, "键盘起着时那行字应在掌柜条下面")
        XCTAssertLessThanOrEqual(label1.frame.maxY, app.keyboards.firstMatch.frame.minY, "键盘起着时那行字应在条和键盘之间")
        hideKeyboard()
        XCTAssertTrue(keyboardGone(), "回车应收键盘")

        // 库里真的写了：① 回执页（52）多了掌柜做的那一条；② 咖啡铺的额度改成了 120。
        tap(app.buttons[t.historyButton])
        // 「撤销」钮的标签是 HistoryPage 里显式写的「撤销：<标题>」/「Undo: <标题>」，钮里画的是 STTag（大写样式）。
        // 2026-11-24 实测：Mac 上 Accessibility Inspector 连着模拟器时，XCTest 读到的是全大写的 `UNDO: LIMIT: COFFEE £120`，
        // 没连着时是 `Undo: Limit: Coffee £120`；所以钮这一句不分大小写地找（`CONTAINS[c]`；中文没有大小写，不受影响）。
        // 同一行的标题 StaticText 两种情况下都是 `Limit: Coffee £120`，照旧区分大小写核，「那一行在不在」还是断言到了。
        XCTAssertTrue(buttonIgnoringCase(containing: t.historyUndoPrefix + t.limitStubTitle).waitForExistence(timeout: 10),
                      "回执页应有刚才那条改额度的记录（带「撤销」）")
        XCTAssertTrue(staticText(containing: t.limitStubTitle).waitForExistence(timeout: 5), "回执页那一行的标题应在")
        XCTAssertFalse(aiLabel.exists, "回执页（52）不该有「\(t.aiLabel)」那行字")
        XCTAssertTrue(waitText("\"" + t.limitSentence + "\"", 2) || waitText("「" + t.limitSentence + "」", 2),
                      "回执页那一条应带着你当时那句话")
        shot("\(p)-06-回执页")
        goBack(t.keeperBack)
        XCTAssertTrue(waitText(t.limitStubTitle, 10), "从回执页回来，聊天里的回执行应还在")
        XCTAssertFalse(app.buttons.matching(label: t.ok).firstMatch.exists)

        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "CH·01")).firstMatch)
        let coffee = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", t.coffeeShop + " ")).firstMatch
        XCTAssertTrue(coffee.waitForExistence(timeout: 10), "街区上应有咖啡铺")
        tap(coffee)
        pause(2)
        XCTAssertTrue(waitText("£120", 10), "咖啡铺页上应看得到额度 £120")
        shot("\(p)-07-咖啡铺页")
        dump("\(p)-07-咖啡铺页")
    }

    // MARK: - S2 草稿卡 → 付款 → 撤销

    @MainActor
    func testS2DraftPayUndo() throws {
        let p = "S2"
        launch(model: .ready)
        // 账本日历「今天」那一格：稿图数据集今天 3 张 £49.50（格子上印取整的 £49）。
        XCTAssertEqual(ledgerTodayCell(), "£49, 今天, 24", "开始时今天应是 £49")
        shot("\(p)-00-账本开始")
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "CH·01")).firstMatch)

        say("星巴克 32")
        hideKeyboard()
        XCTAssertTrue(waitText(consentTitle, 15))
        tap(app.buttons.matching(label: t.consentDecline).firstMatch)
        waitThinking()
        let pay = button(containing: "付款 £32")
        XCTAssertTrue(pay.waitForExistence(timeout: 10), "「星巴克 32」应当出草稿卡，卡上有「付款 £32.00」")
        XCTAssertTrue(waitText("DRAFT · 草稿", 2))
        reveal(pay)
        shot("\(p)-01-草稿卡")
        dump("\(p)-01-草稿卡")

        tap(pay)
        XCTAssertTrue(waitText(t.stampLogged, 10), "付款之后应收成「已记」回执卡")
        let undo = app.buttons.matching(label: "撤销").firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "回执卡上应有「撤销」")
        reveal(undo)
        shot("\(p)-02-回执卡")

        XCTAssertEqual(ledgerTodayCell(), "£81, 今天, 24", "付款之后账本今天那一格应从 £49 变成 £81（£49.50 + £32.00）")
        shot("\(p)-03-账本多了一张")
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "CH·01")).firstMatch)
        let row = app.buttons.matching(NSPredicate(format: "label == %@", "09:41, 星巴克, 咖啡, 32.00")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "街区今天的小票里应多出 09:41 星巴克 32.00")
        reveal(row)
        shot("\(p)-03b-街区今天多了一张")

        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "CH·04")).firstMatch)
        let undoAgain = app.buttons.matching(label: "撤销").firstMatch
        XCTAssertTrue(undoAgain.waitForExistence(timeout: 5))
        reveal(undoAgain)
        tap(undoAgain)
        // N4（稿图 98 · RULINGS F3-14）：原来那张回执卡就地变灰纸、章换成「已撤销」（原来是右边那颗字换成「已撤销」）；
        // 会话流底下添一条「已撤」—— 在回执卡上按的那种，前面没有你的话、也没有掌柜的话。
        XCTAssertTrue(waitText("已撤销", 10), "撤销之后原来那张回执卡的章应换成「已撤销」")
        XCTAssertTrue(waitText("你在回执卡上按的「撤销」", 5), "会话流底下应添一条「已撤」的回执（在回执卡上按的那种）")
        XCTAssertTrue(waitText("撤回去了 · ", 2), "「已撤」那一条的标题应是「撤回去了 · …」")
        XCTAssertFalse(app.buttons.matching(label: "撤销").firstMatch.exists, "撤过之后「撤销」不该还能按")
        reveal(anyText("已撤销"))
        shot("\(p)-04-已撤销")

        XCTAssertEqual(ledgerTodayCell(), "£49, 今天, 24", "撤销之后账本今天那一格应回到 £49")
        shot("\(p)-05-账本里没了")
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "CH·01")).firstMatch)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label == %@", "09:41, 星巴克, 咖啡, 32.00")).firstMatch
                        .waitForExistence(timeout: 2), "撤销之后街区今天的小票里那张应没了")
    }

    // MARK: - S3 不同意联网时超出能力的一句

    /// S3 的假上游：同意联网之后那一句、「再试一次」各一发，都是 504 `upstream_timeout`（= 连不上，`RelayWire.error`）。
    static let offlineTwiceScript =
        #"{"steps":[{"route":"tools","error":{"status":504,"code":"upstream_timeout"}},{"route":"tools","error":{"status":504,"code":"upstream_timeout"}}]}"#

    @MainActor
    func testS3NeedsCloudThenOfflineRetry() throws {
        let p = "S3"
        // 第四轮 W7（B8）：没配服务地址不再给「再试一次」，这一条要点「再试一次」，所以带一份「连不上」的假上游（见文件头）。
        launch(model: .absent, environment: ["ST_DEBUG_ASSISTANT_SCRIPT": Self.offlineTwiceScript])
        say(t.whySentence)
        hideKeyboard()
        XCTAssertTrue(waitText(consentTitle, 15))
        XCTAssertTrue(anyText(t.declineMeans(model)).exists, "「先不用」那一行的值应是这一种（\(model.rawValue)）的那一句")
        tap(app.buttons.matching(label: t.consentDecline).firstMatch)
        waitThinking()
        dump("\(p)-01-先不用之后")
        let turnOn = app.buttons.matching(label: t.turnOn).firstMatch
        XCTAssertTrue(turnOn.waitForExistence(timeout: 10), "端侧办不了的一句下面应有「让掌柜联网」")
        XCTAssertTrue(waitText(t.needsCloud, 2), "应说「这句要联网才答得了。」")
        // D2：答过的同意卡（这一轮第一块）在掌柜那句上面；「让掌柜联网」在那句下面。
        assertAbove(anyText(t.consentAnsweredDecline), anyText(t.needsCloud), "同意卡应排在「要联网」那句上面")
        assertAbove(anyText(t.needsCloud), turnOn, "「让掌柜联网」应在「要联网」那句下面")
        assertVisibleAboveBar(turnOn, "「让掌柜联网」应自己滚进掌柜条上面")
        reveal(turnOn)
        shot("\(p)-01-要联网")

        tap(turnOn)
        XCTAssertTrue(waitText(consentTitle, 5), "点「让掌柜联网」应把同意卡再摆一次")
        XCTAssertFalse(app.buttons.matching(label: t.turnOn).firstMatch.exists, "那颗钮应换成同意卡")
        let accept = button(containing: t.consentAccept)
        // 还没答的第二张卡摆在「要联网」那句下面（它是那句之后才摆的）。
        assertAbove(anyText(t.needsCloud), accept, "没答的第二张同意卡应在「要联网」那句下面")
        reveal(accept)
        shot("\(p)-02-再摆同意卡")

        tap(accept)
        waitThinking()
        let retry = app.buttons.matching(label: t.retry).firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 20), "同意之后连不上（假上游回 504），应落「再试一次」")
        XCTAssertTrue(waitText(t.offline, 2), "应说「现在连不上，这句我答不了…」")
        XCTAssertFalse(anyText(t.needsCloud).exists, "「要联网」那句应换掉")
        // D2（UX1 定的延伸）：「让掌柜联网」换出来的第二张同意卡答了「好」，也排到掌柜那句上面 ——
        // 读起来是「先不用 → 好，可以 → 连不上 → 再试一次」，不是两张卡夹着「连不上」。
        assertAbove(anyText(t.consentAnsweredAccept), anyText(t.offline), "答了「好」的第二张同意卡应在「连不上」那句上面")
        assertAbove(anyText(t.offline), retry, "「再试一次」应在「连不上」那句下面")
        // L3：「再试一次」在最底下，自己滚到底后整颗（含硬影）在掌柜条上面（截图 S3-03 看硬影底边）。
        assertVisibleAboveBar(retry, "「再试一次」应自己滚进掌柜条上面")
        reveal(retry)
        shot("\(p)-03-连不上")

        tap(retry)
        waitThinking()
        XCTAssertTrue(app.buttons.matching(label: t.retry).firstMatch.waitForExistence(timeout: 20), "再试一次之后仍落「再试一次」")
        pause(1)
        XCTAssertEqual(app.state, .runningForeground, "App 不该崩")
        XCTAssertEqual(app.buttons.matching(label: t.retry).count, 1, "「再试一次」只该有一颗（原地重试，不堆卡）")
        XCTAssertEqual(countTexts(t.offline), 1, "「连不上」那句只该有一句")
        XCTAssertEqual(countTexts(t.youPrefix), 1, "原地重试不多出一条「你」")
        reveal(app.buttons.matching(label: t.retry).firstMatch)
        shot("\(p)-04-再试一次之后")
        dump("\(p)-04-再试一次之后")
    }

    // MARK: - S4 带你去页面

    @MainActor
    func testS4ElsewhereAndOpenPage() throws {
        let p = "S4"
        launch(model: .ready)
        say("每月房租 800")
        hideKeyboard()
        XCTAssertTrue(waitText(consentTitle, 15))
        tap(app.buttons.matching(label: t.consentDecline).firstMatch)
        waitThinking()
        dump("\(p)-01-指路")
        shot("\(p)-01-指路")
        // 端侧 / 规则那一边的 `elsewhere`：指路那句留着、下面加「让掌柜联网」（RULINGS E2）；去处条只有展示出口（云端工具路线）摆。
        let turnOn = app.buttons.matching(label: t.turnOn).firstMatch
        XCTAssertTrue(turnOn.waitForExistence(timeout: 10), "端侧 elsewhere 之后应有「让掌柜联网」")
        let guide = anyText("固定账单在设置 · 固定账单里加和改")
        XCTAssertTrue(guide.exists, "端侧应留着指路那句（落成的若是「这句要联网才答得了」= 端侧路由没认成 elsewhere）")
        reveal(turnOn)
        shot("\(p)-02-指路加钮")

        // 规则能认的「带你去」：月结单卡 →「打开月结单 ›」→ 11 月结单页 → 返回，聊天还在。
        say("看上个月的月结单")
        hideKeyboard()
        waitThinking()
        let open = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "打开月结单")).firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 15), "「看上个月的月结单」应出月结单卡和「打开月结单 ›」")
        reveal(open)
        shot("\(p)-03-月结单卡")
        dump("\(p)-03-月结单卡")

        tap(open)
        pause(2)
        // 「打开月结单 ›」= 展示出口 `follow(.route(.month…, .ledger))`：先切到账本频道再 push，所以页顶返回钮是「‹ 账本」。
        XCTAssertTrue(waitText("CLOSE · 10 月", 5), "应开到 10 月的月结单页")
        shot("\(p)-04-月结单页")
        dump("\(p)-04-月结单页")
        goBack("账本")
        XCTAssertTrue(waitText("CH·03", 5))
        shot("\(p)-05a-返回落在账本根页")
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "CH·04")).firstMatch)
        XCTAssertTrue(waitText("看上个月的月结单", 10), "回到掌柜频道，聊天应还在")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "打开月结单")).firstMatch.exists, "月结单卡应还在")
        XCTAssertTrue(anyText("每月房租 800").exists, "前一轮也应还在")
        shot("\(p)-05-返回聊天还在")
    }

    // MARK: - S5 设置里的开关

    @MainActor
    func testS5SettingsToggle() throws {
        let p = "S5"
        launch(model: .absent, screen: "16b-settings-ask")
        dump("\(p)-01-设置页")
        // D3（UX1 修）：五个开关都带着所在那一行的标题当无障碍标签；没有一个是无标签的。
        let expectedSwitches = ["22:00 收摊提醒", "周一换告示", "小票带位置", "补记也盖章", "掌柜联网"]
        for name in expectedSwitches {
            XCTAssertTrue(app.switches.matching(label: name).firstMatch.waitForExistence(timeout: 5), "设置页应有标签为「\(name)」的开关")
        }
        XCTAssertEqual(app.switches.matching(label: "").count, 0, "不该有没标签的开关")
        let found = consentSwitch()
        XCTAssertNotNil(found, "设置页应有「掌柜联网」那一行的开关")
        guard let toggle = found else { return }
        XCTAssertEqual(toggle.value as? String, "0", "夹具启动是「没问过」，开关应显示成关")
        shot("\(p)-01-设置关")
        tapSwitch(toggle)
        // 第三轮 S4（RULINGS F8-35 / F9-61）：没同意过的人拨开关 = 回掌柜频道先摆同意卡（稿图 88）；答「好，可以」才算同意。
        // 夹具默认「订阅中」⇒ 同意之后不出订阅页。开关要回到设置页才看得到（显示成开 = 同意了 且 订阅着）。
        XCTAssertTrue(waitText(consentTitle, 10), "没同意过的人在设置里拨开关，应先出同意卡")
        XCTAssertEqual(countTexts(consentTitle), 1, "同意卡只出一张")
        shot("\(p)-02a-同意卡")
        tap(button(containing: t.consentAccept))
        XCTAssertTrue(waitText(t.consentAnsweredAccept, 5), "同意卡底应收成「你选了「好，可以」」")
        XCTAssertFalse(button(containing: "开始订阅").exists, "订着的人同意之后不出订阅页")
        tap(app.buttons[t.settingsButton])
        let found1 = consentSwitch()
        XCTAssertNotNil(found1, "回到设置页应有「掌柜联网」开关")
        guard let toggle1 = found1 else { return }
        XCTAssertEqual(toggle1.value as? String, "1", "同意了、订阅着：开关应显示成开")
        shot("\(p)-02-设置开")

        goBack(t.keeperBack)
        say(t.whySentence)
        hideKeyboard()
        // 会话流里留着设置那一下摆的那张（已经答了「好，可以」）；不该再出一张没答的。
        XCTAssertFalse(button(containing: t.consentAccept).waitForExistence(timeout: 3), "设置里已经开了，不该再出同意卡")
        XCTAssertEqual(countTexts(consentTitle), 1, "同意卡只有设置里拨开关时那一张")
        waitThinking()
        // 第四轮 W7（B8，字照稿图 173）：开着联网、没配转发服务 →「这一版的掌柜还联不了网，这句没发出去。…」，不给「再试一次」（原来是连不上 + 再试一次）。
        XCTAssertTrue(waitText(t.notSetUp, 20), "开着联网、没配转发服务 → 「这一版的掌柜还联不了网…」")
        XCTAssertFalse(app.buttons.matching(label: t.retry).firstMatch.exists, "没配服务地址，重试也没用：不该有「再试一次」")
        XCTAssertFalse(anyText(t.offline).exists, "不该说「现在连不上」")
        reveal(anyText(t.notSetUp))
        shot("\(p)-03-开着说一句-没配好")

        tap(app.buttons[t.settingsButton])
        let found2 = consentSwitch()
        XCTAssertNotNil(found2, "从掌柜页齿轮进来的设置页也应有「掌柜联网」开关")
        guard let toggle2 = found2 else { return }
        XCTAssertEqual(toggle2.value as? String, "1")
        tapSwitch(toggle2)
        XCTAssertEqual(toggle2.value as? String, "0", "开关应关上")
        shot("\(p)-04-设置关上")

        goBack(t.keeperBack)
        say(t.whySentence)
        hideKeyboard()
        waitThinking()
        XCTAssertTrue(app.buttons.matching(label: t.turnOn).firstMatch.waitForExistence(timeout: 20), "关掉联网后同一句应落「让掌柜联网」")
        XCTAssertTrue(waitText(t.needsCloud, 2))
        XCTAssertEqual(countTexts(t.notSetUp), 1, "上一轮的「没配好」留着，这一轮不该再多一句")
        reveal(app.buttons.matching(label: t.turnOn).firstMatch)
        shot("\(p)-05-关掉说一句-要联网")
        dump("\(p)-05-关掉说一句-要联网")
    }

    // MARK: - S7 同意卡的两颗钮一直露出来（D13，题 544 A）

    /// 英文的同意卡比一屏矮不了多少：稿图 88（刚摆出来、页面从页顶看）卡底那两颗钮在掌柜条后面，原来得先往下滑才点得到。
    /// 现在同样两颗钮钉在掌柜条上面（`KeeperConsentDockView`，读屏看不见它，所以这里按位置点：离屏幕底 116 = 钉线，纸里 上 8 / 下 12、钮高 42、
    /// 「好，可以」在右边那一列），不滑动、不等卡自己的钮，一下就点中；点中 = 没订阅的人接着出订阅页（「Subscribe · £2.99 / month」，稿图 88 的去处 146），已订阅的收成「你选了「OK, go ahead」」。
    @MainActor
    func testS7EnglishConsentButtonsReachableWithoutScrolling() throws {
        t = Strings.en
        launch(model: .ready, screen: "88-chat-wait", theme: "light")
        XCTAssertTrue(waitText(consentTitle, 15), "稿图 88 应摆出同意卡")
        let frame = app.windows.firstMatch.frameOnceStable()   // 点的坐标按窗口大小算：窗口要是还在放大，点就偏了
        shot("S7-01-刚摆出来-两颗钮钉着")
        let accept = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.maxX - 62 - 14 - 70, dy: frame.maxY - 116 - 12 - 21))
        accept.tap()
        XCTAssertTrue(waitText("Subscribe ·", 10) || waitText(t.consentAnsweredAccept, 2), "不滑动、点钉着的「\(t.consentAccept)」应当答了同意卡（出订阅页或卡底收成答过）")
        shot("S7-02-点过")
    }

    // MARK: - S8 滚到底以后，卡上自己的钮读屏点得到（戊 3b，2026-12-16）

    /// 中文 · 稿图 88：往上拖到底（拖过头弹回来也算），卡上自己那颗「好，可以」应当 `isHittable`（读屏 / 手指摸着找的人靠它），而且 `.tap()` 点它能答掉这张卡
    /// （出订阅页，或已订阅的人卡底收成答过）。钉着的那一条读屏看不见，所以这颗钮只能是卡上自己的。
    @MainActor
    func testS8ConsentOwnButtonHittableAfterScrollingToBottom() throws {
        t = Strings.zh
        launch(model: .ready, screen: "88-chat-wait", theme: "light")
        XCTAssertTrue(waitText(consentTitle, 15), "稿图 88 应摆出同意卡")
        for _ in 0..<3 {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.7))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -400)))
            pause(0.4)
        }
        pause(1)
        let accept = button(containing: t.consentAccept)
        XCTAssertTrue(accept.waitForExistence(timeout: 5), "卡上的「\(t.consentAccept)」应当在无障碍树里")
        shot("S8-01-滚到底-等一秒")
        dump("S8-01-滚到底-等一秒")
        XCTAssertTrue(accept.isHittable, "滚到底以后卡上自己的「\(t.consentAccept)」应当点得到（isHittable）；frame=\(accept.frame)")
        accept.tap()
        XCTAssertTrue(button(containing: "开始订阅 · £2.99").waitForExistence(timeout: 10) || waitText(t.consentAnsweredAccept, 2), "点卡上的「\(t.consentAccept)」应当答了同意卡")
        shot("S8-02-点过")
    }

    // MARK: - S9 没联网时「别人替你付」答在钱庄记欠条（题 529 A）

    /// 所有者批的两句（`KeeperCopy.paidByOther`）；不说「这句要联网才答得了」、不给「让掌柜联网」。截图 `S9-01-…` 给所有者过目。
    @MainActor func testS9PaidByOtherOfflineZh() throws {
        try runS9(.zh, said: "小王帮我垫了 24", reply: "别人替你付的，在钱庄 · 借还记一张欠条，选「AA 一顿饭」，谁付的选「别人付的」。")
    }

    @MainActor func testS9PaidByOtherOfflineEn() throws {
        try runS9(.en, said: "Tom paid for me, I owe him 12",
                  reply: "Log what someone paid for you in Bank · IOUs: start a New IOU, pick Split a meal, then set Paid by to someone else.")
    }

    @MainActor
    private func runS9(_ strings: Strings, said: String, reply: String) throws {
        t = strings
        let p = "S9\(t.suffix)"
        launch(model: .absent, theme: "light")
        say(said)
        hideKeyboard()
        XCTAssertTrue(waitText(consentTitle, 15), "第一次用掌柜应当先出同意卡")
        tap(app.buttons.matching(label: t.consentDecline).firstMatch)
        waitThinking()
        XCTAssertTrue(waitText(reply, 10), "应答「\(reply)」")
        XCTAssertFalse(anyText(t.needsCloud).exists, "不该说「\(t.needsCloud)」")
        XCTAssertFalse(app.buttons.matching(label: t.turnOn).firstMatch.exists, "不该给「\(t.turnOn)」")
        shot("\(p)-01-别人替你付")
    }

    // MARK: - S6 一开始就点「好，可以」

    @MainActor
    func testS6GrantFirstThenRules() throws {
        let p = "S6"
        launch(model: .ready)
        say(t.whySentence)
        hideKeyboard()
        XCTAssertTrue(waitText(consentTitle, 15))
        shot("\(p)-01-同意卡")
        tap(button(containing: t.consentAccept))
        waitThinking()
        // 第四轮 W7（B8，字照稿图 173）：没配转发服务 →「这一版的掌柜还联不了网…」、不给「再试一次」（原来是连不上 + 再试一次）。
        XCTAssertTrue(waitText(t.notSetUp, 20), "点「好，可以」后要模型的那句 → 「这一版的掌柜还联不了网…」")
        XCTAssertFalse(app.buttons.matching(label: t.retry).firstMatch.exists, "没配服务地址：不该有「再试一次」")
        XCTAssertTrue(waitText(t.consentAnsweredAccept, 2), "同意卡底应收成「你选了「好，可以」」")
        reveal(anyText(t.notSetUp))
        shot("\(p)-02-没配好")

        say(t.limitSentence)
        hideKeyboard()
        XCTAssertTrue(waitText(t.limitConfirmTitle, 30), "同意了、发不出去也不影响规则：应出额度的确认小票")
        XCTAssertEqual(countTexts(consentTitle), 1, "不该再出第二张同意卡")
        let ok = app.buttons.matching(label: t.ok).firstMatch
        XCTAssertTrue(ok.waitForExistence(timeout: 5))
        XCTAssertEqual(countTexts(t.notSetUp), 1, "规则那句不该落「没配好」")
        // 第二句的新卡（发送时键盘正在收）也自己滚进掌柜条上面（不靠测试拖）。
        pause(0.8)
        assertVisibleAboveBar(ok, "第二句的确认小票应自己滚进掌柜条上面")
        reveal(ok)
        shot("\(p)-03-规则确认小票")
        tap(ok)
        XCTAssertTrue(waitText(t.stampEdited, 10), "按「好」之后应收成「已改」回执行")
        reveal(anyText(t.stampEdited))
        shot("\(p)-04-规则写成")
        dump("\(p)-04-规则写成")
    }

    // MARK: - 文案

    struct Strings {
        var lang: String
        var suffix: String
        var limitSentence: String
        var limitConfirmTitle: String
        var limitStubTitle: String
        var historyUndoPrefix: String
        var keeperBack: String
        var coffeeShop: String
        /// 同意卡标题：手机有自带模型 / 没有（`AssistantConsentCopy.title(onDeviceReady:)` 的两句原字）。
        var consentTitleReady: String
        var consentTitleAbsent: String
        /// 「先不用」那一行的值里认得出是哪一种的那一小段（`AssistantConsentCopy.declineMeans` 的两句原字的开头）。
        var declineMeansReady: String
        var declineMeansAbsent: String
        var consentDecline: String
        var consentAccept: String
        var consentAnsweredDecline: String
        var consentAnsweredAccept: String
        var ok: String
        var doneSay: String
        var stampEdited: String
        var stampLogged: String
        var byKeeper: String
        var youPrefix: String
        var historyButton: String
        var settingsButton: String
        var send: String
        var whySentence: String
        var needsCloud: String
        var turnOn: String
        var offline: String
        var retry: String
        var thinking: String
        /// 第四轮 W7（B8）：没配服务地址那一句（前半截，`label CONTAINS` 用）。
        var notSetUp: String
        /// 掌柜频道根页条下面那行常驻小字（`KeeperAILabel`，所有者 2026-11-24 定的）。
        var aiLabel: String

        static let zh = Strings(
            lang: "zh", suffix: "", limitSentence: "咖啡额度 120", limitConfirmTitle: "咖啡铺额度定成 £120 / 月",
            limitStubTitle: "定额度 咖啡铺 £120", historyUndoPrefix: "撤销：", keeperBack: "掌柜", coffeeShop: "咖啡",
            consentTitleReady: "掌柜联网能听懂更多", consentTitleAbsent: "掌柜要联网才听得懂",
            declineMeansReady: "先用手机自带的 Apple 智能", declineMeansAbsent: "掌柜先歇着",
            consentDecline: "先不用", consentAccept: "好，可以",
            consentAnsweredDecline: "你选了「先不用」", consentAnsweredAccept: "你选了「好，可以」",
            ok: "好", doneSay: "改好了，回执里能撤销。", stampEdited: "已 改", stampLogged: "已 记", byKeeper: "掌柜做的", youPrefix: "YOU · ",
            historyButton: "回执", settingsButton: "设置", send: "发给掌柜",
            whySentence: "为什么这个月比上个月多", needsCloud: "这句要联网才答得了。", turnOn: "让掌柜联网",
            offline: "现在连不上，这句我答不了。", retry: "再试一次", thinking: "掌柜在翻账本",
            notSetUp: "这一版的掌柜还联不了网", aiLabel: "内容由 AI 生成")

        static let en = Strings(
            lang: "en", suffix: "en", limitSentence: "coffee limit 120", limitConfirmTitle: "£120",
            limitStubTitle: "Limit: Coffee £120", historyUndoPrefix: "Undo: ", keeperBack: "Keeper", coffeeShop: "Coffee",
            consentTitleReady: "Online, the Keeper understands more", consentTitleAbsent: "The Keeper goes online to understand you",
            declineMeansReady: "On-device Apple Intelligence does less", declineMeansAbsent: "The Keeper takes a break",
            consentDecline: "Not now", consentAccept: "OK, go ahead",
            consentAnsweredDecline: "You chose \"Not now\"", consentAnsweredAccept: "You chose \"OK, go ahead\"",
            ok: "OK", doneSay: "Done. You can undo it in History.", stampEdited: "EDITED", stampLogged: "LOGGED", byKeeper: "by the Keeper", youPrefix: "YOU · ",
            historyButton: "History", settingsButton: "Settings", send: "Send to the Keeper",
            whySentence: "why is this month higher than last month", needsCloud: "This one needs the Keeper online.",
            turnOn: "Take the Keeper online", offline: "Can't connect right now", retry: "Try again",
            thinking: "Keeper is checking the books", notSetUp: "This version's Keeper can't go online yet", aiLabel: "AI-generated content")

        /// 这一种下同意卡的标题。
        func consentTitle(_ model: DeviceModel) -> String {
            switch model {
            case .ready: return consentTitleReady
            case .absent: return consentTitleAbsent
            }
        }

        /// 这一种下「先不用」那一行的值里认得出的那一小段。
        func declineMeans(_ model: DeviceModel) -> String {
            switch model {
            case .ready: return declineMeansReady
            case .absent: return declineMeansAbsent
            }
        }
    }

    /// 手机上有没有自带的 Apple 模型：启动参数 `-STDebugOnDeviceModel` 的值（`OnDeviceModelGate.DebugOverride`；只在调试构建 + 夹具模式下认）。
    /// 每条测试启动时必须挑一种，见文件头。
    enum DeviceModel: String {
        /// 当作有（`-STDebugOnDeviceModel ready`）。
        case ready
        /// 当作没有（`-STDebugOnDeviceModel none`）。
        case absent = "none"
    }

    /// 这一条测试挑的那一种下的同意卡标题。
    var consentTitle: String { t.consentTitle(model) }

    // MARK: - 小件

    @MainActor
    func launch(model: DeviceModel, screen: String = "01-street", theme: String = "dark", environment: [String: String] = [:]) {
        self.model = model
        XCUIDevice.shared.appearance = theme == "dark" ? .dark : .light
        app = XCUIApplication()
        app.launchArguments = ["-v7Fixture", "mockup", "-v7Screen", screen, "-v7Lang", t.lang, "-v7Theme", theme,
                               "-v7Now", Self.pinnedNow, "-STDebugOnDeviceModel", model.rawValue]
        for (key, value) in environment { app.launchEnvironment[key] = value }
        app.launch()
        app.waitForWindowToFillScreen()   // 等系统启动放大动画落完再往下走（UITestSettle.swift）
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "App 30 秒没到前台")
        pause(3)
    }

    /// 在掌柜条里打一句并按「发给掌柜」；核对输入框里的字和打的一样（中文输入灵不灵）。
    @MainActor
    func say(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "掌柜条的输入框没出现", file: file, line: line)
        field.tap()
        field.typeText(text)
        waitTyped(text, in: field)
        XCTAssertEqual((field.value as? String) ?? "", text, "掌柜条里的字和打的不一样（中文输入不灵？）", file: file, line: line)
        let send = app.buttons[t.send]
        XCTAssertTrue(send.waitForExistence(timeout: 5), "发送钮没找到", file: file, line: line)
        send.tap()
        pause(1.5)
    }

    /// 打完字后等框里的字凑齐再往下走，最多等 5 秒（这是我们定的上限，不是量出来的）。
    /// 2026-11-24 小门里，S4SubscriptionFlowUITests 里同样写法的 `say` 读早过一次：`typeText` 会挂上虚拟硬件键盘，系统随即把屏幕键盘收起、页面重新排版，
    /// 字一个没丢，只是最后两个字进框比断言读框晚。等不到时下面的 `XCTAssertEqual` 照旧印出框里实际的字。
    @MainActor
    private func waitTyped(_ text: String, in field: XCUIElement) {
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: field)
        _ = XCTWaiter.wait(for: [typed], timeout: 5)
    }

    /// 收键盘：输入框还拿着焦点时按回车（空句回车什么都不办）。
    @MainActor
    func hideKeyboard() {
        guard app.keyboards.firstMatch.exists else { return }
        app.textFields.firstMatch.typeText("\n")
        pause(0.8)
    }

    /// 等「掌柜在翻账本」出现过又收起（端侧模型在模拟器上慢）。
    @MainActor
    func waitThinking(file: StaticString = #filePath, line: UInt = #line) {
        pause(1)
        let thinking = app.otherElements.matching(label: t.thinking).firstMatch
        let gone = NSPredicate(format: "exists == false")
        let exp = XCTNSPredicateExpectation(predicate: gone, object: thinking)
        let result = XCTWaiter.wait(for: [exp], timeout: Self.thinkTimeout)
        XCTAssertEqual(result, .completed, "「掌柜在翻账本」\(Int(Self.thinkTimeout)) 秒没收起", file: file, line: line)
        pause(0.8)
    }

    @MainActor
    func anyText(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor
    func waitText(_ text: String, _ timeout: TimeInterval) -> Bool {
        anyText(text).waitForExistence(timeout: timeout)
    }

    @MainActor
    func countTexts(_ text: String) -> Int {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).count
    }

    @MainActor
    func button(containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// 按钮里找标签「不分大小写」包含 text 的那一颗。⛔ 只给 S1 回执页「撤销」钮那一处用（原因见调用处）；
    /// 别换掉上面区分大小写的 `button(containing:)` / `anyText` / `waitText`：别处靠区分大小写核文案，整体放宽会盖住真的文案错。
    @MainActor
    func buttonIgnoringCase(containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    /// 静态文字里找标签包含 text（区分大小写）的那一条；和 `countTexts` 同一个范围（只看 StaticText，不看按钮）。
    @MainActor
    func staticText(containing text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// 掌柜频道根页条下面那行常驻小字（`KeeperAILabel`）。
    @MainActor
    var aiLabel: XCUIElement { app.staticTexts["keeper.aiLabel"] }

    /// 掌柜条的顶边（条盖着的那一截点不到）。
    @MainActor
    var barTop: CGFloat {
        let send = app.buttons[t.send]
        return send.exists ? send.frame.minY - 12 : app.frame.maxY
    }

    /// 把会话流里的一个元素滚进掌柜条上面能点的地方（XCUITest 不会替 SwiftUI 的 ScrollView 自动滚）。
    @MainActor
    func reveal(_ element: XCUIElement) {
        for _ in 0..<8 {
            guard element.exists else { return }
            let f = element.frame
            if f.minY >= 150, f.maxY <= barTop { return }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            let dy: CGFloat = f.maxY > barTop ? -min(300, f.maxY - barTop + 60) : min(300, 200 - f.minY)
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)))
            pause(0.6)
        }
    }

    @MainActor
    func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "要点的东西没出现：\(element)", file: file, line: line)
        reveal(element)
        element.tap()
        pause(1)
    }

    /// SwiftUI 的开关行：点开关本体右侧（整行点不一定翻转）。
    @MainActor
    func tapSwitch(_ toggle: XCUIElement) {
        reveal(toggle)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).tap()
        pause(1)
    }

    /// 子页左上角的返回钮（「‹ 掌柜」，无障碍标签 = 上一页的名字，在页顶左边）。
    @MainActor
    func goBack(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let candidates = app.buttons.matching(NSPredicate(format: "label == %@", label))
        _ = candidates.firstMatch.waitForExistence(timeout: 5)
        let back = candidates.allElementsBoundByIndex.first { $0.frame.minY < 130 && $0.frame.minX < 60 && $0.isHittable }
        XCTAssertNotNil(back, "左上角的返回钮「\(label)」没找到", file: file, line: line)
        back?.tap()
        pause(1.5)
    }

    /// 设置页「掌柜联网」那一行的开关：按无障碍标签认（D3 修好之后开关带着那一行的标题）。
    @MainActor
    func consentSwitch() -> XCUIElement? {
        let toggle = app.switches.matching(label: "掌柜联网").firstMatch
        guard toggle.waitForExistence(timeout: 10) else { return nil }
        reveal(toggle)
        return toggle
    }

    /// 键盘收起了（最多等 3 秒）。
    @MainActor
    func keyboardGone() -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.keyboards.firstMatch)
        return XCTWaiter.wait(for: [gone], timeout: 3) == .completed
    }

    /// 点回掌柜条的输入框（键盘起来），等键盘和会话流的滚动落定。
    @MainActor
    func focusBar(file: StaticString = #filePath, line: UInt = #line) {
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "掌柜条的输入框没出现", file: file, line: line)
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "点了输入框键盘应起来", file: file, line: line)
        pause(1.2)
    }

    /// `upper` 整个在 `lower` 上面（upper 的底边 ≤ lower 的顶边）。
    @MainActor
    func assertAbove(_ upper: XCUIElement, _ lower: XCUIElement, _ message: String,
                     file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(upper.waitForExistence(timeout: 5), "\(message)：上面那个没找到", file: file, line: line)
        XCTAssertTrue(lower.waitForExistence(timeout: 5), "\(message)：下面那个没找到", file: file, line: line)
        XCTAssertLessThanOrEqual(upper.frame.maxY, lower.frame.minY, message, file: file, line: line)
    }

    /// 元素（不拖、不点，就看现在的位置）的底边在掌柜条顶边之上、顶边在页眉之下 —— 看得见。
    @MainActor
    func assertVisibleAboveBar(_ element: XCUIElement, _ message: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), "\(message)：没找到", file: file, line: line)
        let f = element.frame
        XCTAssertLessThanOrEqual(f.maxY, barTop, "\(message)（底边 \(f.maxY)，条顶 \(barTop)）", file: file, line: line)
        XCTAssertGreaterThanOrEqual(f.minY, 0, "\(message)（顶边 \(f.minY) 滚出了屏幕）", file: file, line: line)
    }

    /// 账本频道（CH·03）日历里「今天 24 号」那一格的金额（无障碍标签「£49, 今天, 24」）。
    @MainActor
    func ledgerTodayCell() -> String {
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "CH·03")).firstMatch)
        pause(1.5)
        let cell = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "今天, 24")).firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 10), "账本日历里没找到今天那一格")
        return cell.label
    }

    @MainActor
    func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func shotWithKeyboard(_ name: String) {
        shot(name)
        dump(name)
    }

    @MainActor
    func dump(_ name: String) {
        let attachment = XCTAttachment(string: app.debugDescription)
        attachment.name = name + "-tree"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func pause(_ seconds: TimeInterval) {
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "等 \(seconds) 秒")], timeout: seconds)
    }
}

private extension XCUIElementQuery {
    func matching(label: String) -> XCUIElementQuery {
        matching(NSPredicate(format: "label == %@", label))
    }
}
