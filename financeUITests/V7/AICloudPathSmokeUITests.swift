//
//  AICloudPathSmokeUITests.swift
//  financeUITests · v7 AI 接口批 · 云端带工具那条路的界面冒烟（SMOKE2；说明与实数见 docs/v7/ai/SMOKE2-NOTES.md）
//
//  在真的 App 里把「掌柜联网之后带工具的那条路」点一遍：掌柜条说一句 → 同意卡点「好，可以」→ 抽取那一跳 → 升级到工具循环 →
//  模型调工具（真的工具、真的读库）→ 卡 / 确认小票 / 页面 / 贴纸 → 用户按钮 → 库。
//  上游的每一步由本文件写死成一份脚本（上游原样的 message JSON / 转发服务的错误码），经启动环境 `ST_DEBUG_ASSISTANT_SCRIPT`
//  交给 App 的调试口子（`finance/V7/Assistant/Cloud/AssistantDebugScript.swift`，只在 DEBUG + `-v7Fixture mockup` 下生效）。
//  ⛔ 不跑真 Claude、不碰任何 key、不连外网、不配转发服务地址。
//
//  App 左下角那行只读小字（无障碍标识 `smoke2.transport`）报脚本被取了几步、各走哪条路、有没有错位 —— 每条路最后都对它断言，
//  App 多发 / 少发 / 多过一次抽取，数就对不上。
//  发送一律用回车（`typeText("…\n")`）：点发送钮不收键盘、卡会被盖住（SMOKE-NOTES D1）。
//  每个关键步骤截图做成附件（「C<路>-<步>-<是什么>」），同时附一份无障碍树（「…-tree」）。
//  跑法（只跑这一个类）：`V7_JOBS=2 bash scripts/v7/test.sh financeUITests/AICloudPathSmokeUITests`
//

import XCTest

final class AICloudPathSmokeUITests: XCTestCase {

    static let pinnedNow = "2026-11-24T09:41:00"

    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    // MARK: - C1 查账 → 答案卡

    @MainActor
    func testC1QueryShowsAnswerCard() throws {
        let p = "C1"
        // 任务书例句「今年的 Tesco 都列出来」抽取回来之后规则层就答了（不升级，单测 AISmoke2DebugScriptTests 钉着）；换一句会升级的。
        let said = "把 Tesco 的小票都翻出来"
        let line = "Tesco 的小票都在下面这张卡里。"
        // 第四轮 W1b · WIN-028 二：这句一个数都没有 ⇒ 放手的闸直接交工具循环，不再先过一次抽取（脚本里去掉了 extractTeach）。
        launch(Script.steps([
            Script.tools([Script.call("tu_c1_1", "show_receipts", #"{"merchant":"Tesco"}"#)]),
            Script.text(line),
        ]))
        shot("\(p)-01-街区")
        sayAndGrant(said, p)
        XCTAssertTrue(waitText(line, 20), "工具循环第二轮那句话应当显示出来")
        let aiLabel = app.staticTexts["keeper.aiLabel"]
        XCTAssertTrue(aiLabel.exists, "掌柜频道根页条下面应有「内容由 AI 生成」那行字")
        XCTAssertEqual(aiLabel.label, "内容由 AI 生成", "那行字的内容不对")
        XCTAssertEqual(countTexts(Strings.youPrefix), 1, "一句话只应有一条「你」")
        let expand = button(containing: "展开")
        XCTAssertTrue(expand.waitForExistence(timeout: 5), "答案卡卡底应有「展开」")
        reveal(expand)
        shot("\(p)-03-答案卡")
        dump("\(p)-03-答案卡")
        assertTally(taken: 2, extract: 0, tools: 2)

        // 卡上的张数（「看全部 N 张 ›」）与合计，待会儿和搜索页对。
        let seeAllLabel = button(containing: "看全部").label
        let cardCount = seeAllLabel.filter(\.isNumber)
        XCTAssertFalse(cardCount.isEmpty, "「看全部」钮上应有张数：\(seeAllLabel)")
        XCTAssertTrue(waitText("\(cardCount) 张 · ", 2), "卡头应印同一个张数")

        tap(expand)
        XCTAssertTrue(button(containing: "收起").waitForExistence(timeout: 5), "展开之后卡底应换成「收起 · 只留 3 行」")
        shot("\(p)-04-展开之后")
        dump("\(p)-04-展开之后")
        let seeAll = button(containing: "看全部")
        XCTAssertTrue(seeAll.waitForExistence(timeout: 5), "答案卡卡底应有「看全部 N 张 ›」")
        reveal(seeAll)
        shot("\(p)-05-看全部钮")
        tap(seeAll)
        pause(2)
        // 搜索页：同一个筛选（商户 Tesco）找到的张数与合计 = 卡上的数（卡上的数由工具真读库算出来）。
        XCTAssertTrue(waitText("找到 \(cardCount) 张", 10), "搜索页找到的张数应与卡上一样（\(cardCount)）")
        let totalLine = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "一共 ")).firstMatch
        XCTAssertTrue(totalLine.waitForExistence(timeout: 5), "搜索页应有「一共 £…」")
        let total = totalLine.label.replacingOccurrences(of: "一共 ", with: "")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", total)).firstMatch.exists,
                      "答案卡上的合计应与搜索页一样（\(total)）")
        shot("\(p)-06-搜索页")
        dump("\(p)-06-搜索页")
        assertTally(taken: 2, extract: 0, tools: 2)
    }

    // MARK: - C2 确认小票（工具提的写入）→ 好 → 写库；再一次 → 算了 → 不写

    @MainActor
    func testC2ToolConfirmOkThenCancel() throws {
        let p = "C2"
        let first = "以后咖啡每个月别超过一百五"
        let second = "以后咖啡每个月别超过两百"
        // 第四轮 W1a（RULINGS H1-78）：两句都带「每个月」（时段）⇒ 放手的闸直接交工具循环，不再先过一次抽取（脚本里去掉了 extractTeach）。
        launch(Script.steps([
            Script.tools([Script.call("tu_c2_1", "propose_budget", #"{"scope":"shop_limit","shop":"咖啡","amount":150}"#)]),
            Script.text("定好了，咖啡每月 £150。"),
            Script.tools([Script.call("tu_c2_2", "propose_budget", #"{"scope":"shop_limit","shop":"咖啡","amount":200}"#)]),
            Script.text("好，那就先不改。"),
        ]))
        XCTAssertFalse(coffeeShopShows("£150"), "开始时咖啡铺页上不该有 £150")
        backToKeeperChannel()
        sayAndGrant(first, p)
        let ok = app.buttons.matching(label: Strings.ok).firstMatch
        XCTAssertTrue(ok.waitForExistence(timeout: 20), "propose_budget 应当摆出确认小票，卡上有「好」")
        XCTAssertTrue(waitText("£150", 2))
        reveal(ok)
        shot("\(p)-03-确认小票")
        dump("\(p)-03-确认小票")
        assertTally(taken: 1, extract: 0, tools: 1)

        // 卡还没按：库没变（去咖啡铺页看一眼再回来）。
        XCTAssertFalse(coffeeShopShows("£150"), "确认小票没按之前，咖啡铺的额度不该变")
        shot("\(p)-04-没按之前咖啡铺页")
        backToKeeperChannel()
        tap(app.buttons.matching(label: Strings.ok).firstMatch)
        XCTAssertTrue(waitText(Strings.stampEdited, 10), "按「好」之后卡应收成「已改」回执行")
        XCTAssertTrue(waitText("定好了，咖啡每月 £150。", 15), "模型拿到 applied 之后的那句话应当显示出来")
        reveal(anyText("定好了，咖啡每月 £150。"))
        shot("\(p)-05-已改与下一句")
        assertTally(taken: 2, extract: 0, tools: 2)
        XCTAssertTrue(coffeeShopShows("£150"), "按了「好」之后咖啡铺页上应看得到额度 £150")
        shot("\(p)-06-咖啡铺页150")
        backToKeeperChannel()

        // 再一次：算了 → 库不变、卡收成「没办」。
        say(second)
        let cancel = app.buttons.matching(label: Strings.cancel).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 20), "第二张确认小票应有「算了」")
        XCTAssertTrue(waitText("£200", 2))
        reveal(cancel)
        shot("\(p)-07-第二张确认小票")
        tap(cancel)
        XCTAssertTrue(waitText(Strings.stampNotDone, 10), "按「算了」之后卡应收成「没 办」")
        XCTAssertTrue(waitText("好，那就先不改。", 15), "模型拿到 declined 之后的那句话应当显示出来")
        reveal(anyText(Strings.stampNotDone))
        shot("\(p)-08-没办")
        dump("\(p)-08-没办")
        assertTally(taken: 4, extract: 0, tools: 4)
        let after = coffeeShopLine()
        XCTAssertTrue(after.contains("额度 £150"), "按了「算了」之后额度应还是 £150：\(after)")
        XCTAssertFalse(after.contains("£200"), "咖啡铺页上不该出现 £200：\(after)")
        shot("\(p)-09-算了之后咖啡铺页")
    }

    // MARK: - C3 草稿卡（工具提的记账）→ 付款 → 让模型撤销

    @MainActor
    func testC3DraftPayThenModelUndo() throws {
        let p = "C3"
        let first = "早上那杯燕麦拿铁帮我记上"
        let second = "刚才那杯算我记错了，帮我收回来"
        // 第四轮 W1a（RULINGS H1-78）：第二句带「收回」（钱的方向词）⇒ 放手的闸直接交工具循环，脚本里它前面那一步 extractTeach 去掉了；
        // 第四轮 W1b · WIN-028 二：第一句一个数都没有 ⇒ 也直接交工具循环（原来先过抽取再升级），脚本里第一步的 extractTeach 也去掉了。
        launch(Script.steps([
            Script.tools([Script.call("tu_c3_1", "propose_receipt", #"{"entry":"spend","amount":4.3,"merchant":"Pret","shop":"咖啡"}"#)]),
            Script.text("记好了。"),
            Script.tools([Script.call("tu_c3_2", "propose_undo", #"{"target":"last"}"#)]),
            Script.text("撤回去了。"),
        ]))
        let before = ledgerTodayCell()
        shot("\(p)-00-账本开始")
        backToKeeperChannel()
        sayAndGrant(first, p)
        let pay = button(containing: "付款 £4.30")
        XCTAssertTrue(pay.waitForExistence(timeout: 20), "propose_receipt 应当摆出草稿卡，卡上有「付款 £4.30」")
        reveal(pay)
        shot("\(p)-03-草稿卡")
        dump("\(p)-03-草稿卡")
        assertTally(taken: 1, extract: 0, tools: 1)

        tap(pay)
        XCTAssertTrue(waitText(Strings.stampLogged, 10), "付款之后应收成「已记」回执卡")
        XCTAssertTrue(waitText("记好了。", 15))
        shot("\(p)-04-回执卡")
        assertTally(taken: 2, extract: 0, tools: 2)
        let after = ledgerTodayCell()
        XCTAssertNotEqual(after, before, "付款之后账本今天那一格应变")
        shot("\(p)-05-账本多了一张")
        tapChannel("CH·01")
        let row = app.buttons.matching(NSPredicate(format: "label == %@", "09:41, Pret, 咖啡, 4.30")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "街区今天的小票里应多出 09:41 Pret 4.30")
        reveal(row)
        shot("\(p)-05b-街区今天多了一张")
        backToKeeperChannel()

        say(second)
        let okUndo = button(containing: "撤回去")
        XCTAssertTrue(okUndo.waitForExistence(timeout: 20), "propose_undo 应当摆出确认小票，钮写「好 · 撤回去」")
        reveal(okUndo)
        shot("\(p)-06-撤销确认小票")
        dump("\(p)-06-撤销确认小票")
        assertTally(taken: 3, extract: 0, tools: 3)
        tap(okUndo)
        XCTAssertTrue(waitText("撤回去了。", 15), "撤成之后模型那句话应当显示出来")
        // N4（稿图 98）：确认小票收成「已撤」那一行（说「撤销」的那种小字）。
        XCTAssertTrue(waitText("这条自己不能再撤", 5), "确认小票按了之后应收成「已撤」那一行：「撤的是 …· 这条自己不能再撤」")
        shot("\(p)-07-撤回去了")
        dump("\(p)-07-撤回去了")
        assertTally(taken: 4, extract: 0, tools: 4)
        XCTAssertEqual(ledgerTodayCell(), before, "撤销之后账本今天那一格应回到开始时")
        shot("\(p)-08-账本里没了")
        tapChannel("CH·01")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label == %@", "09:41, Pret, 咖啡, 4.30")).firstMatch
                        .waitForExistence(timeout: 2), "撤销之后街区今天的小票里那张应没了")
    }

    // MARK: - C4 问一句让用户选（ask_choice）→ 点贴纸直接回工具循环

    @MainActor
    func testC4AskChoiceGoesStraightBackToTheLoop() throws {
        let p = "C4"
        let said = "帮我记一下昨天那顿饭"
        // 第四轮 W1b · WIN-028 二：这句一个数都没有 ⇒ 放手的闸直接交工具循环，不再先过一次抽取（脚本里去掉了 extractTeach）。
        launch(Script.steps([
            Script.tools([Script.call("tu_c4_1", "ask_choice", #"{"question":"昨天哪一顿？","options":["午饭 £12","晚饭 £24"]}"#)]),
            // ⚠️ 点了贴纸之后的下一步就是工具循环：App 若多发一次抽取请求，这一步会被 extract 取走 ⇒ 错位、测试红。
            Script.tools([Script.call("tu_c4_2", "propose_receipt", #"{"entry":"spend","amount":24,"merchant":"晚饭","date":"2026-11-23","shop":"吃饭"}"#)]),
            Script.text("好，不记了。"),
        ]))
        sayAndGrant(said, p)
        let chip = app.buttons.matching(label: "晚饭 £24").firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 20), "ask_choice 的贴纸应当摆出来")
        XCTAssertTrue(app.buttons.matching(label: "午饭 £12").firstMatch.exists)
        XCTAssertTrue(waitText("昨天哪一顿？", 2), "问话应当显示")
        reveal(chip)
        shot("\(p)-03-贴纸")
        dump("\(p)-03-贴纸")
        assertTally(taken: 1, extract: 0, tools: 1)

        tap(chip)
        pause(2)
        shot("\(p)-04a-点了贴纸")
        dump("\(p)-04a-点了贴纸")
        let pay = button(containing: "付款 £24")
        XCTAssertTrue(pay.waitForExistence(timeout: 20), "点了贴纸之后模型接着办：应出 £24 的草稿卡")
        reveal(pay)
        shot("\(p)-04-点贴纸之后草稿卡")
        dump("\(p)-04-点贴纸之后草稿卡")
        assertTally(taken: 2, extract: 0, tools: 2)
        XCTAssertEqual(countTexts(Strings.youPrefix), 2, "贴纸那一下算一条「你」，一共两条")

        tap(app.buttons.matching(label: Strings.cancel).firstMatch)
        XCTAssertTrue(waitText("好，不记了。", 15))
        shot("\(p)-05-算了之后")
        assertTally(taken: 3, extract: 0, tools: 3)
    }

    // MARK: - C5 带去页面办 → 页上保存 → 回聊天认账；再一次什么都不存就退回来

    @MainActor
    func testC5HandoffToPageAndBack() throws {
        let p = "C5"
        let first = "健身房每个月扣三十五，帮我加上"
        let second = "再加一条游泳，每个月二十"
        // 第四轮 W1a（RULINGS H1-78）：两句都带「每个月」（时段）⇒ 放手的闸直接交工具循环，脚本里去掉了 extractTeach。
        launch(Script.steps([
            Script.tools([Script.call("tu_c5_1", "propose_bill", #"{"action":"add","name":"健身房","amount":35,"day":5}"#)]),
            Script.text("账单页填好了，看一眼按「加上」。"),
            Script.tools([Script.call("tu_c5_2", "propose_bill", #"{"action":"add","name":"游泳","amount":20,"day":10}"#)]),
            Script.text("账单页填好了。"),
        ]))
        sayAndGrant(first, p, expectChatAfter: false)
        let add = app.buttons.matching(label: "加上").firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 20), "propose_bill(add) 应当带到加固定账单的页，页上有「加上」")
        XCTAssertTrue(waitText("健身房", 3), "页上 NAME 应预填「健身房」")
        XCTAssertTrue(waitText("£35", 3), "页上 AMOUNT 应预填 £35")
        shot("\(p)-03-账单页预填")
        dump("\(p)-03-账单页预填")
        assertTally(taken: 2, extract: 0, tools: 2)

        tap(add)
        pause(1.5)
        XCTAssertTrue(waitText(first, 10), "加上之后应回到掌柜频道的聊天")
        shot("\(p)-04-回到聊天")
        dump("\(p)-04-回到聊天")
        XCTAssertTrue(waitText("账单页", 5), "聊天里应多一行「在账单页上按的「加上」」的回执行")
        reveal(anyText("账单页"))
        shot("\(p)-05-回执行")
        dump("\(p)-05-回执行")
        XCTAssertTrue(waitText("加了固定账单 健身房", 2), "回执行标题应是「加了固定账单 健身房 …」")
        // SD1（SMOKE2-NOTES，FX-F 修）：回执行标题里的金额走 `STMoney`，这台 en_PT 的模拟器上也是「£35.00」、不是「£35,00」。
        XCTAssertTrue(anyText("健身房 £35.00").exists, "回执行标题里的金额应写「£35.00」")
        XCTAssertFalse(anyText("£35,00").exists, "金额不该跟设备地区写成「£35,00」")
        // SD2（SMOKE2-NOTES，FX-F 修）：页上办成之后，去处条的小字换成中性的「已带你去过 · 点这儿再去一次」。
        XCTAssertFalse(anyText("还没按「加上」").exists, "办成之后去处条不该还写「还没按「加上」」")
        XCTAssertTrue(anyText(Strings.alreadyTookYou).exists, "办成之后去处条应写「已带你去过 · 点这儿再去一次」")
        XCTAssertTrue(billsListShows("健身房"), "固定账单页里应真的多了「健身房」")
        shot("\(p)-06-固定账单页有健身房")
        backToKeeperChannel()

        say(second, expectChatAfter: false)
        let add2 = app.buttons.matching(label: "加上").firstMatch
        XCTAssertTrue(add2.waitForExistence(timeout: 20), "第二次也应带到加固定账单的页")
        XCTAssertTrue(waitText("游泳", 3))
        shot("\(p)-07-第二次账单页")
        // Q3（FX-F）：这一页压在掌柜频道的根上、按返回回到聊天 ⇒ 返回钮写「掌柜」，不再写「固定账单」。
        let topLeft = { (label: String) in
            self.app.buttons.matching(label: label).allElementsBoundByIndex.contains { $0.frame.minY < 130 && $0.frame.minX < 60 && $0.isHittable }
        }
        XCTAssertTrue(topLeft(Strings.keeperBack), "掌柜带去的账单页，左上角返回钮应写「掌柜」")
        XCTAssertFalse(topLeft("固定账单"), "掌柜带去的账单页，返回钮不该写「固定账单」")
        goBack(Strings.keeperBack)
        XCTAssertTrue(waitText(second, 10), "退回来应回到聊天")
        pause(2)
        shot("\(p)-08-什么都不存退回来")
        dump("\(p)-08-什么都不存退回来")
        XCTAssertTrue(anyText("加固定账单 · 游泳").exists, "第二次的去处条应在")
        // SD2 的另一半：没保存退回来 = 这次交接还没了结，那一条去处条照旧写「还没按」（只有了结之后才换）。
        XCTAssertTrue(anyText("还没按「加上」").exists, "没保存退回来：第二次的去处条应仍写「还没按「加上」」")
        XCTAssertFalse(anyText("加了固定账单 游泳").exists, "没保存：聊天里不该出现「游泳」办成的回执行")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "在账单页上按的")).count, 1,
                       "办成的回执行只该有第一次那一条")
        XCTAssertFalse(billsListShows("游泳"), "没保存：固定账单页里不该有「游泳」")
        shot("\(p)-09-固定账单页没有游泳")
        assertTally(taken: 4, extract: 0, tools: 4)
    }

    // MARK: - C6 中途断了 →「再试一次」续上

    @MainActor
    func testC6OfflineMidLoopThenRetryResumes() throws {
        let p = "C6"
        let said = "帮我看看最近钱都花哪了"
        let line = "这个月吃饭那家花得最多。"
        // 第四轮 W1a（RULINGS H1-78）：带「最近」（时段）、又是问句 ⇒ 放手的闸直接交工具循环，脚本里去掉了 extractTeach。
        launch(Script.steps([
            Script.tools([Script.call("tu_c6_1", "get_spending", #"{"period":"this_month","group_by":"shop","show":true}"#)]),
            Script.error(504, "upstream_timeout"),
            Script.text(line),
        ]))
        sayAndGrant(said, p)
        let retry = app.buttons.matching(label: Strings.retry).firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 20), "第二轮断了：应落「再试一次」")
        // Q2（FX-F）：答案卡已经摆着，掌柜照实说「查到的已经摆出来了…」，不再说「这句我答不了」。
        XCTAssertTrue(waitText(Strings.shownThenOffline, 2), "卡已经摆出来时应说「查到的已经摆出来了；之后没连上…」")
        XCTAssertFalse(anyText(Strings.offline).exists, "卡已经摆出来时不该再说「现在连不上，这句我答不了」")
        reveal(retry)
        shot("\(p)-03-连不上")
        dump("\(p)-03-连不上")
        let cardsBefore = answerCardCount()
        XCTAssertEqual(cardsBefore, 1, "get_spending(show: true) 应摆一张答案卡")
        assertTally(taken: 2, extract: 0, tools: 2)

        tap(retry)
        XCTAssertTrue(waitText(line, 20), "再试一次之后脚本接着回的那句话应当显示出来")
        pause(1)
        XCTAssertFalse(app.buttons.matching(label: Strings.retry).firstMatch.exists, "「再试一次」应收掉")
        XCTAssertFalse(anyText(Strings.offline).exists, "「连不上」那句应换掉")
        XCTAssertFalse(anyText(Strings.shownThenOffline).exists, "「查到的已经摆出来了…」那句应换掉")
        XCTAssertEqual(countTexts(Strings.youPrefix), 1, "原地续上：「你」只有一条")
        XCTAssertEqual(answerCardCount(), cardsBefore, "续上不该再摆一张卡")
        shot("\(p)-04-续上之后")
        dump("\(p)-04-续上之后")
        assertTally(taken: 3, extract: 0, tools: 3)
    }

    // MARK: - C7 停在确认小票上时撤回联网

    @MainActor
    func testC7WithdrawConsentWhileParked() throws {
        let p = "C7"
        let said = "以后咖啡每个月别超过一百五"
        // 第四轮 W1a（RULINGS H1-78）：带「每个月」⇒ 放手的闸直接交工具循环，脚本里去掉了 extractTeach。
        launch(Script.steps([
            Script.tools([Script.call("tu_c7_1", "propose_budget", #"{"scope":"shop_limit","shop":"咖啡","amount":150}"#)]),
            Script.text("SENTINEL 这一步不该被取走"),
        ]))
        sayAndGrant(said, p)
        let ok = app.buttons.matching(label: Strings.ok).firstMatch
        XCTAssertTrue(ok.waitForExistence(timeout: 20), "应当停在确认小票上")
        reveal(ok)
        shot("\(p)-03-停在确认小票")
        assertTally(taken: 1, extract: 0, tools: 1)

        tap(app.buttons[Strings.settingsButton])
        let found = consentSwitch()
        XCTAssertNotNil(found, "设置页应有「掌柜联网」那一行的开关")
        guard let toggle = found else { return }
        XCTAssertEqual(toggle.value as? String, "1", "同意过了，开关应是开的")
        tapSwitch(toggle)
        XCTAssertEqual(toggle.value as? String, "0", "开关应关上")
        shot("\(p)-04-设置里关掉")
        goBack(Strings.keeperBack)
        pause(2)
        XCTAssertTrue(waitText(Strings.withdrawn, 10), "这一轮应落「联网关掉了…」那句照实的话")
        XCTAssertFalse(app.buttons.matching(label: Strings.retry).firstMatch.exists, "撤回联网不给「再试一次」")
        XCTAssertFalse(anyText("SENTINEL").exists, "脚本的下一步不该被取走")
        let okAgain = app.buttons.matching(label: Strings.ok).firstMatch
        XCTAssertTrue(okAgain.exists, "那张确认小票应还能按")
        reveal(okAgain)
        shot("\(p)-05-联网关掉了")
        dump("\(p)-05-联网关掉了")
        assertTally(taken: 1, extract: 0, tools: 1)

        tap(okAgain)
        XCTAssertTrue(waitText(Strings.stampEdited, 10), "撤回联网之后按「好」照样写库")
        pause(2)
        XCTAssertFalse(anyText("SENTINEL").exists, "按了「好」之后也不该再往外发")
        reveal(anyText(Strings.stampEdited))
        shot("\(p)-06-按好照样写")
        assertTally(taken: 1, extract: 0, tools: 1)
        XCTAssertTrue(coffeeShopShows("£150"), "咖啡铺页上应看得到额度 £150")
        shot("\(p)-07-咖啡铺页150")
    }

    // MARK: - C8 别人付的 AA（N5，稿图 93 / 94；RULINGS F7-28）：点 90 屏的例句 → 不过规则、直接走工具 → 草稿卡「记上」→ 回执卡夹「我欠」

    @MainActor
    func testC8SomeoneElsePaidSplit() throws {
        let p = "C8"
        // 稿图 90 的原句。规则层放手（F7-28）：不发抽取那一跳，直接到工具循环（脚本里没有 extractTeach）。
        let said = "AA，小李付的，我欠他 24"
        launch(Script.steps([
            Script.tools([Script.call("tu_c8_1", "propose_receipt",
                                      #"{"amount":24,"merchant":"Nando's","shop":"吃饭","aa":{"paid_by":"小李","amount_is":"mine"}}"#)]),
            Script.text("记好了：我的那份 £24 在吃饭铺；欠小李 £24，挂在钱庄。"),
        ]))
        let before = ledgerTodayCell()
        let bankBefore = bankOweLine()
        XCTAssertTrue(bankBefore.contains("1 张"), "夹具里我欠别人只有小王一张：\(bankBefore)")
        backToKeeperChannel()
        tapExampleAndGrant(said, p)
        let log = button(containing: "记上 £24")
        XCTAssertTrue(log.waitForExistence(timeout: 20), "别人付的 AA 应摆出草稿卡，钮写「记上 £24」（钱还没出去）")
        XCTAssertTrue(waitText("小李付的 · 钱还没出去", 3), "页眉应是「小李付的 · 钱还没出去」（只知道我的那份，F3-12 · 稿图 114）")
        XCTAssertTrue(waitText("小李先付了", 3), "方向条第二行应说「小李先付了」")
        XCTAssertFalse(button(containing: "付款").exists, "别人付的不该出「付款」")
        XCTAssertFalse(waitText("问他借了", 1), "不该被规则认成借入")
        reveal(log)
        shot("\(p)-03-草稿卡")
        dump("\(p)-03-草稿卡")
        assertTally(taken: 1, extract: 0, tools: 1)

        tap(log)
        XCTAssertTrue(waitText(Strings.stampLogged, 10), "记上之后应收成「已记」回执卡")
        XCTAssertTrue(waitText("我欠 小李 £24", 5), "回执卡标题里应夹一颗「我欠」：Nando's £24 → 吃饭铺〔我欠〕小李 £24")
        XCTAssertTrue(waitText("小李付的 · 还了说", 3), "回执卡小字应说谁付的、怎么还")
        XCTAssertTrue(waitText("记好了：我的那份", 15))
        shot("\(p)-04-回执卡")
        dump("\(p)-04-回执卡")
        assertTally(taken: 2, extract: 0, tools: 2)
        XCTAssertNotEqual(ledgerTodayCell(), before, "店里应多一张我的那份（账本今天那一格变了）")
        let bankAfter = bankOweLine()
        XCTAssertTrue(bankAfter.contains("2 张"), "钱庄「我欠别人」应多一张：\(bankAfter)")
        shot("\(p)-05-钱庄多一张")
    }

    // MARK: - C9 先还一部分（N5，稿图 95；F7-28）：点 90 屏的例句 → 去处条 → 96 弹层（金额填好）→ 按「还了」→「已还」回执

    @MainActor
    func testC9RepayPartOfAnIOU() throws {
        let p = "C9"
        let said = "先还小王 100"
        launch(Script.steps([
            Script.tools([Script.call("tu_c9_1", "propose_iou", #"{"action":"settle","person":"小王","amount":100}"#)]),
            Script.text("小王那张欠条开了，填的是 £100，按「还了」就行。"),
        ]))
        backToKeeperChannel()
        tapExampleAndGrant(said, p, expectChatAfter: false)
        let repay = button(containing: "还了 £100")
        XCTAssertTrue(repay.waitForExistence(timeout: 20), "propose_iou 应当打开小王那张欠条的弹层，钮写「还了 £100」")
        XCTAssertTrue(waitText("你欠小王 £300.00", 3), "弹层标题应是「你欠小王 £300.00」")
        shot("\(p)-03-欠条弹层")
        dump("\(p)-03-欠条弹层")
        assertTally(taken: 2, extract: 0, tools: 2)

        tap(repay)
        pause(1.5)
        // 弹层按「还了」之后打一张小票（08 打印覆盖层，N3 / U8 的做法）：点「好」收起，再回掌柜频道看聊天。
        let ok = app.buttons.matching(label: Strings.ok).firstMatch
        if ok.waitForExistence(timeout: 5) {
            shot("\(p)-03b-打出来的小票")
            tap(ok)
        }
        backToKeeperChannel()
        XCTAssertTrue(waitText("欠条 · 我欠小王 £300", 10), "回到聊天应有去处条「欠条 · 我欠小王 £300」")
        XCTAssertTrue(waitText("已 还", 10), "按了「还了」应添一行「已还」的回执")
        XCTAssertTrue(waitText("还了 小王 £100 我欠 还剩 £200", 5), "回执标题：还了 小王 £100〔我欠〕还剩 £200")
        XCTAssertTrue(waitText("在欠条的弹层上按的「还了」· 不算花掉", 3), "回执小字照稿图 95")
        XCTAssertTrue(anyText(Strings.alreadyTookYou).exists, "办成之后去处条换成「已带你去过 · 点这儿再去一次」")
        XCTAssertFalse(waitText("先还小王 £100", 1), "不该被认成一笔叫「先还小王」的花销")
        shot("\(p)-04-已还")
        dump("\(p)-04-已还")
        assertTally(taken: 2, extract: 0, tools: 2)
        let bank = bankOweLine()
        XCTAssertTrue(bank.contains("£200"), "钱庄「我欠别人」应剩 £200：\(bank)")
        shot("\(p)-05-钱庄还剩200")
    }

    // MARK: - C10 英文例句「This month's supermarkets → Grocery」（2026-12-16 起 App 里的例句不用真店名；脚本里的假上游和夹具仍是 Tesco）（S5，RULINGS F9-48）：点 90 屏的例句 → 规则放手、不发抽取 →
    //         工具循环里摆批量换店的确认小票 → 按「好」才搬（原来这句被规则当成问账，回「Grocery this month is £…」，到不了这张卡）

    @MainActor
    func testC10EnglishArrowExampleGoesStraightToTheBulkMoveSlip() throws {
        let p = "C10"
        let said = "This month's supermarkets → Grocery"
        let line = "Done: this month's Tesco is all in Grocery."
        launch(Script.steps([
            Script.tools([Script.call("tu_c10_1", "propose_bulk_edit",
                                      #"{"action":"move_shop","merchant":"Tesco","period":"this_month","to_shop":"Grocery"}"#)]),
            Script.text(line),
        ]), lang: "en")
        // 夹具里的 Tesco 本来全在日用（Grocery）铺：先在小票页上把今天 12:40 那张换去吃饭（Food），批量换店才有一张要搬。
        moveTodaysTescoToFood(p)
        backToKeeperChannel()
        tapExampleAndGrant(said, p, accept: StringsEN.consentAccept)
        let ok = button(containing: StringsEN.okMoveOne)
        XCTAssertTrue(ok.waitForExistence(timeout: 20), "propose_bulk_edit 应当摆出批量换店的确认小票，钮写「\(StringsEN.okMoveOne)」")
        XCTAssertFalse(waitText(StringsEN.queryAnswer, 1), "不该再被规则当成问账")
        reveal(ok)
        shot("\(p)-03-批量换店确认小票")
        dump("\(p)-03-批量换店确认小票")
        assertTally(taken: 1, extract: 0, tools: 1)                 // 不发抽取那一跳，直接到工具循环

        tap(ok)
        XCTAssertTrue(waitText(StringsEN.stampEdited, 10), "按「好」之后卡应收成「EDITED」回执行")
        XCTAssertTrue(waitText(line, 15), "模型拿到 applied 之后的那句话应当显示出来")
        let aiLabel = app.staticTexts["keeper.aiLabel"]
        XCTAssertTrue(aiLabel.exists, "掌柜频道根页条下面应有 \"AI-generated content\" 那行字")
        XCTAssertEqual(aiLabel.label, "AI-generated content", "那行字的内容不对（英文）")
        reveal(anyText(line))
        shot("\(p)-04-搬好了")
        assertTally(taken: 2, extract: 0, tools: 2)
        tapChannel("CH·01")
        let row = todaysTescoRow()
        XCTAssertTrue(row.waitForExistence(timeout: 5), "街区今天的小票里应有 12:40 Tesco 38.20")
        XCTAssertTrue(row.label.contains("Grocery"), "按了「好」之后今天那张 Tesco 应回到日用（Grocery）铺：\(row.label)")
        shot("\(p)-05-街区")
    }

    // MARK: - C11 一句话两笔：一步两张草稿一次全摆出来（第五批 W18 · RULINGS H5-112）

    /// 模型一步提两张 `propose_receipt`：说完两张卡都在（不用先按第一张）；先按下面那张、再按上面那张；两张都按了模型才接着说一句。
    @MainActor
    func testC11TwoDraftsFromOneStepShowTogether() throws {
        let p = "C11"
        let said = "拿铁 4.6，午饭 15"
        let line = "两张都记好了。"
        launch(Script.steps([
            Script.tools([Script.call("tu_c11_1", "propose_receipt", #"{"entry":"spend","amount":4.6,"merchant":"拿铁","shop":"咖啡"}"#),
                          Script.call("tu_c11_2", "propose_receipt", #"{"entry":"spend","amount":15,"merchant":"午饭","shop":"吃饭"}"#)]),
            Script.text(line),
        ]))
        backToKeeperChannel()
        sayAndGrant(said, p)
        let payLatte = button(containing: "付款 £4.60")
        let payLunch = button(containing: "付款 £15.00")
        XCTAssertTrue(payLatte.waitForExistence(timeout: 20), "第一张草稿卡应摆出来，卡上有「付款 £4.60」")
        XCTAssertTrue(payLunch.waitForExistence(timeout: 5), "同一步的第二张要和第一张一起摆出来（没按第一张），卡上有「付款 £15.00」")
        reveal(payLatte)
        shot("\(p)-03-两张草稿-上")
        reveal(payLunch)
        shot("\(p)-04-两张草稿-下")
        dump("\(p)-04-两张草稿")
        assertTally(taken: 1, extract: 0, tools: 1)

        tap(payLunch)                                                  // 先按下面那张
        XCTAssertTrue(waitText(Strings.stampLogged, 10), "按了的那张收成「已记」")
        XCTAssertFalse(waitText(line, 2), "还有一张没按：模型不该先说话")
        assertTally(taken: 1, extract: 0, tools: 1)
        reveal(payLatte)
        shot("\(p)-05-按了下面那张")
        tap(payLatte)                                                  // 再按上面那张
        XCTAssertTrue(waitText(line, 15), "两张都按了，模型那句话应当显示出来")
        reveal(anyText(line))
        shot("\(p)-06-两张都记了")
        assertTally(taken: 2, extract: 0, tools: 2)
    }

    /// 街区 → 今天那张 Tesco（12:40 £38.20）→ 小票页 SHOP〔move〕→ 58 换店 → Food →「This one」（英文界面）。
    @MainActor
    func moveTodaysTescoToFood(_ p: String) {
        tapChannel("CH·01")
        let row = todaysTescoRow()
        XCTAssertTrue(row.waitForExistence(timeout: 10), "街区今天的小票里应有 12:40 Tesco 38.20")
        tap(row)
        let shop = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "SHOP")).firstMatch
        XCTAssertTrue(shop.waitForExistence(timeout: 10), "小票页应有 SHOP〔move〕那一行")
        tap(shop)
        XCTAssertTrue(waitText("Move this receipt to which shop?", 5), "SHOP 的「move」应开换店层（58）")
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Food")).firstMatch)
        tap(button(containing: "This one"))
        let moved = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "SHOP", "Food")).firstMatch
        XCTAssertTrue(moved.waitForExistence(timeout: 5), "换店之后 SHOP 那一行应是吃饭（Food）")
        shot("\(p)-00-今天的Tesco换到吃饭")
    }

    @MainActor
    func todaysTescoRow() -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Tesco", "38.20")).firstMatch
    }

    // MARK: - 上游脚本（上游原样的 message JSON）

    enum Script {
        /// 一条上游原样的 message（relay/PROTOCOL.md §8.3 的形状）。
        static func message(_ content: String, stop: String) -> String {
            #"{"id":"msg_smoke2","type":"message","role":"assistant","model":"claude-haiku-5-5","content":"#
                + content + #","stop_reason":""# + stop
                + #"","stop_sequence":null,"usage":{"input_tokens":900,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":120}}"#
        }

        static func jsonString(_ s: String) -> String {
            let data = try! JSONSerialization.data(withJSONObject: [s], options: [.withoutEscapingSlashes])
            let text = String(decoding: data, as: UTF8.self)
            return String(text.dropFirst().dropLast())
        }

        /// 抽取那一跳：verb = teach（「教」⇒ 掌柜引擎回 `escalate(.teach)` ⇒ 云端升级到工具循环），其余各段空。
        static var extractTeach: String {
            let result = #"{"verb":"teach","topics":[],"log":{},"query":{},"edit":{},"capability":""}"#
            let content = #"[{"type":"thinking","thinking":"","signature":"c21va2Uy"},{"type":"text","text":"# + jsonString(result) + "}]"
            return #"{"route":"extract","message":"# + message(content, stop: "end_turn") + "}"
        }

        static func call(_ id: String, _ name: String, _ input: String) -> String {
            #"{"type":"tool_use","id":""# + id + #"","name":""# + name + #"","input":"# + input + "}"
        }

        static func tools(_ calls: [String]) -> String {
            #"{"route":"tools","message":"# + message("[" + calls.joined(separator: ",") + "]", stop: "tool_use") + "}"
        }

        static func text(_ text: String) -> String {
            #"{"route":"tools","message":"# + message(#"[{"type":"text","text":"# + jsonString(text) + "}]", stop: "end_turn") + "}"
        }

        static func error(_ status: Int, _ code: String) -> String {
            #"{"route":"tools","error":{"status":"# + String(status) + #","code":""# + code + #""}}"#
        }

        static func steps(_ steps: [String]) -> String { #"{"steps":["# + steps.joined(separator: ",") + "]}" }
    }

    // MARK: - 文案

    enum Strings {
        static let consentAccept = "好，可以"
        static let consentAnsweredAccept = "你选了「好，可以」"
        static let ok = "好"
        static let cancel = "算了"
        static let stampEdited = "已 改"
        static let stampLogged = "已 记"
        static let stampNotDone = "没 办"
        static let youPrefix = "YOU · "
        static let settingsButton = "设置"
        static let keeperBack = "掌柜"
        static let offline = "现在连不上，这句我答不了。"
        static let shownThenOffline = "查到的已经摆出来了；之后没连上，剩下的没说完。"
        static let alreadyTookYou = "已带你去过 · 点这儿再去一次"
        static let retry = "再试一次"
        static let thinking = "掌柜在翻账本"
        static let withdrawn = "联网关掉了，这一句停在这儿，没有再往外发。"
        static let coffeeShop = "咖啡"
    }

    /// 英文界面那一条（C10）用到的字（`AssistantConsentCopy.accept` / `KeeperChatCopy.okMove` / `stampEdited` 的英文）。
    enum StringsEN {
        static let consentAccept = "OK, go ahead"
        static let okMoveOne = "OK · move 1"
        static let stampEdited = "EDITED"
        /// 规则把这句当成问账时的答句开头（N5-NOTES「⑤ 里走不通的例句」）。
        static let queryAnswer = "Grocery this month is"
    }

    // MARK: - 小件

    @MainActor
    func launch(_ script: String, screen: String = "01-street", lang: String = "zh") {
        XCUIDevice.shared.appearance = .dark
        app = XCUIApplication()
        app.launchArguments = ["-v7Fixture", "mockup", "-v7Screen", screen, "-v7Lang", lang, "-v7Theme", "dark",
                               "-v7Now", Self.pinnedNow]
        app.launchEnvironment["ST_DEBUG_ASSISTANT_SCRIPT"] = script
        app.launch()
        app.waitForWindowToFillScreen()   // 等系统启动放大动画落完再往下走（UITestSettle.swift）
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "App 30 秒没到前台")
        pause(3)
        let label = tallyLabel()
        XCTAssertTrue(label.waitForExistence(timeout: 10), "调试口子的计数标签没出现（口子没生效？）")
        XCTAssertTrue(label.label.contains("bad=-"), "脚本应当解析成功：\(label.label)")
    }

    /// 掌柜条说一句（回车发送），同意卡点「好，可以」，等脚本驱动的那一轮办完。
    @MainActor
    func sayAndGrant(_ text: String, _ p: String, expectChatAfter: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
        say(text, wait: false, file: file, line: line)
        let accept = button(containing: Strings.consentAccept)
        XCTAssertTrue(accept.waitForExistence(timeout: 15), "第一次用掌柜应先出同意卡", file: file, line: line)
        assertTally(taken: 0, extract: 0, tools: 0, file: file, line: line)       // 同意之前一个字节都不出
        reveal(accept)
        shot("\(p)-02-同意卡")
        tap(accept)
        if expectChatAfter {
            waitThinking()
            XCTAssertTrue(waitText(Strings.consentAnsweredAccept, 5), "同意卡底应收成「你选了「好，可以」」", file: file, line: line)
        } else {
            pause(2)
        }
    }

    /// 点 90 屏（会话流还是空的）里的一句例句，同意卡点「好，可以」（N5：稿图 90 的例句点下去要对）。
    @MainActor
    func tapExampleAndGrant(_ text: String, _ p: String, expectChatAfter: Bool = true, accept acceptTitle: String = Strings.consentAccept,
                            file: StaticString = #filePath, line: UInt = #line) {
        let example = app.buttons.matching(label: text).firstMatch
        XCTAssertTrue(example.waitForExistence(timeout: 10), "90 屏应有例句「\(text)」", file: file, line: line)
        shot("\(p)-01-空状态")
        tap(example, file: file, line: line)
        let accept = button(containing: acceptTitle)
        XCTAssertTrue(accept.waitForExistence(timeout: 15), "第一次用掌柜应先出同意卡", file: file, line: line)
        assertTally(taken: 0, extract: 0, tools: 0, file: file, line: line)
        reveal(accept)
        shot("\(p)-02-同意卡")
        tap(accept)
        if expectChatAfter {
            waitThinking()
        } else {
            pause(2)
        }
    }

    /// 在掌柜条里打一句并回车发送；核对输入框里的字和打的一样。
    @MainActor
    func say(_ text: String, wait: Bool = true, expectChatAfter: Bool = true, file: StaticString = #filePath, line: UInt = #line) {
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "掌柜条的输入框没出现", file: file, line: line)
        field.tap()
        field.typeText(text)
        waitTyped(text, in: field)
        XCTAssertEqual((field.value as? String) ?? "", text, "掌柜条里的字和打的不一样", file: file, line: line)
        field.typeText("\n")
        pause(1.5)
        if wait && expectChatAfter { waitThinking() }
    }

    /// 打完字后等框里的字凑齐再往下走，最多等 5 秒（这是我们定的上限，不是量出来的）。
    /// 2026-11-24 小门里，S4SubscriptionFlowUITests 里同样写法的 `say` 读早过一次：`typeText` 会挂上虚拟硬件键盘，系统随即把屏幕键盘收起、页面重新排版，
    /// 字一个没丢，只是最后两个字进框比断言读框晚。等不到时下面的 `XCTAssertEqual` 照旧印出框里实际的字。
    @MainActor
    private func waitTyped(_ text: String, in field: XCUIElement) {
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: field)
        _ = XCTWaiter.wait(for: [typed], timeout: 5)
    }

    /// 等「掌柜在翻账本」收起。
    @MainActor
    func waitThinking(file: StaticString = #filePath, line: UInt = #line) {
        pause(1)
        let thinking = app.otherElements.matching(label: Strings.thinking).firstMatch
        let gone = NSPredicate(format: "exists == false")
        let exp = XCTNSPredicateExpectation(predicate: gone, object: thinking)
        XCTAssertEqual(XCTWaiter.wait(for: [exp], timeout: 60), .completed, "「掌柜在翻账本」60 秒没收起", file: file, line: line)
        pause(0.8)
    }

    // MARK: 计数标签

    @MainActor
    func tallyLabel() -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "smoke2.transport").firstMatch
    }

    @MainActor
    func tally() -> [String: String] {
        var out: [String: String] = [:]
        for part in tallyLabel().label.split(separator: " ") {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2 { out[String(kv[0])] = String(kv[1]) }
        }
        return out
    }

    @MainActor
    func assertTally(taken: Int, extract: Int, tools: Int, file: StaticString = #filePath, line: UInt = #line) {
        pause(0.5)
        let t = tally()
        let raw = tallyLabel().label
        XCTAssertEqual(t["taken"], String(taken), "脚本被取的步数不对：\(raw)", file: file, line: line)
        XCTAssertEqual(t["extract"], String(extract), "抽取请求数不对：\(raw)", file: file, line: line)
        XCTAssertEqual(t["tools"], String(tools), "工具循环请求数不对：\(raw)", file: file, line: line)
        XCTAssertEqual(t["mismatch"], "0", "有一步被不对的路取走了：\(raw)", file: file, line: line)
    }

    // MARK: 找东西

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

    /// 会话流里答案卡的张数（每张答案卡卡底有一颗「看全部 N 张 ›」）。
    @MainActor
    func answerCardCount() -> Int {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "看全部")).count
    }

    /// 掌柜条的顶边。
    @MainActor
    var barTop: CGFloat {
        let field = app.textFields.firstMatch
        return field.exists ? field.frame.minY - 12 : app.frame.maxY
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

    @MainActor
    func tapSwitch(_ toggle: XCUIElement) {
        reveal(toggle)
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).tap()
        pause(1)
    }

    @MainActor
    func tapChannel(_ prefix: String) {
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch)
        pause(1)
    }

    /// 回到掌柜频道：竖栏在子页上是收起的，先一路按左上角的返回钮回到根页，再点竖栏「CH·04」。
    @MainActor
    func backToKeeperChannel() {
        let rail = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "CH·04")).firstMatch
        for _ in 0..<4 where !rail.exists {
            // 进店页（07）右上角是「关掉」；别的子页左上角是返回钮（标签 = 上一页的名字）。⛔ 别点进店页左上角的店招（「SHOP · 进店, …」）。
            let close = app.buttons.matching(NSPredicate(format: "label == %@", "关掉")).firstMatch
            let back = close.exists && close.isHittable ? close : app.buttons.allElementsBoundByIndex.first {
                $0.frame.minY < 130 && $0.frame.minX < 60 && $0.frame.minY > 40 && $0.isHittable && !$0.label.hasPrefix("SHOP")
            }
            guard let back else { break }
            back.tap()
            pause(1.5)
        }
        tapChannel("CH·04")
    }

    /// 子页左上角的返回钮（无障碍标签 = 上一页的名字）。
    @MainActor
    func goBack(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let candidates = app.buttons.matching(NSPredicate(format: "label == %@", label))
        _ = candidates.firstMatch.waitForExistence(timeout: 5)
        let back = candidates.allElementsBoundByIndex.first { $0.frame.minY < 130 && $0.frame.minX < 60 && $0.isHittable }
        XCTAssertNotNil(back, "左上角的返回钮「\(label)」没找到", file: file, line: line)
        back?.tap()
        pause(1.5)
    }

    /// 设置页「掌柜联网」那一行的开关：按无障碍标签认（UX1 · D3 之后开关带着那一行的标题，同 `AIChatSmokeUITests.consentSwitch`）。
    /// 原来是按「和那一行的标题同一高度」认的 —— D3 修好之后那一行的标题不再是单独的一个元素，最终门里这条因此红过一次（找不到标题）。
    @MainActor
    func consentSwitch() -> XCUIElement? {
        let toggle = app.switches.matching(label: "掌柜联网").firstMatch
        guard toggle.waitForExistence(timeout: 10) else { return nil }
        reveal(toggle)
        return toggle
    }

    /// 街区 → 咖啡铺进店页，读掌柜气泡那一句（「咖啡铺本月 … 这家店没定额度。…」/「… 这家店额度 £150 · 还剩 …」）。
    /// ⚠️ 只读这一句：别的频道的会话流在过场时还挂在无障碍树上，按「整棵树里有没有 £150」判会误中聊天里的确认小票。
    @MainActor
    func coffeeShopLine() -> String {
        tapChannel("CH·01")
        let coffee = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", Strings.coffeeShop + " ")).firstMatch
        XCTAssertTrue(coffee.waitForExistence(timeout: 10), "街区上应有咖啡铺")
        tap(coffee)
        pause(2)
        let line = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "咖啡铺本月")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 5), "进店页应有掌柜那一句「咖啡铺本月 …」")
        return line.label
    }

    /// 咖啡铺的额度是不是这个数（进店页掌柜那一句里「这家店额度 £X」）。
    @MainActor
    func coffeeShopShows(_ amount: String) -> Bool {
        coffeeShopLine().contains("额度 " + amount)
    }

    /// 设置 → 固定账单，列表里有没有这一条。
    @MainActor
    func billsListShows(_ name: String) -> Bool {
        backToKeeperChannel()
        tap(app.buttons[Strings.settingsButton])
        let bills = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "固定账单")).firstMatch
        XCTAssertTrue(bills.waitForExistence(timeout: 10), "设置页应有「固定账单」")
        tap(bills)
        pause(1.5)
        dump("固定账单页-\(name)")
        return waitText(name, 3)
    }

    /// 街区 → 钱庄（借还）黑块里「我欠别人 £300 · 1 张」那一行（N5）。
    @MainActor
    func bankOweLine() -> String {
        tapChannel("CH·01")
        let bank = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "钱庄")).firstMatch
        XCTAssertTrue(bank.waitForExistence(timeout: 10), "街区上应有钱庄")
        tap(bank)
        pause(2)
        let line = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "我欠别人 £")).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 5), "钱庄页黑块应有「我欠别人 £… · N 张」")
        dump("钱庄页")
        return line.exists ? line.label : ""
    }

    /// 账本频道日历里「今天 24 号」那一格的无障碍标签（「£49, 今天, 24」）。
    @MainActor
    func ledgerTodayCell() -> String {
        tapChannel("CH·03")
        pause(1)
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
