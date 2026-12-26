//
//  MockupScreensAIA3.swift
//  finance · v7 AI 接口批 · 单元 A3 的稿图屏注册（`-v7Screen <id>` / 夹具模式下的 `paylog://mock/<id>`）
//
//  86-chat-help · 87-chat-handoff · 88-chat-wait · 89-help · 90-chat-empty · 238-chat-reconsent（15-ask 仍在 MockupScreensU6，A3 改写过）。
//  写法照 `MockupScreensU6.swift`：prepare 运行时库里已是稿图数据集、路由在街区根页；这里切到掌柜频道、往 `KeeperChat.shared`
//  里放这一屏的几轮（`begin` → 设 `say` → `add` 块）。时间照稿图钉（`MockupFixture.date`）。⛔ 不调模型、不连网、不写库。
//  掌柜的话：这几屏演的是联网那条路（模型写的答句），稿图里的句子照抄（中文 screens.html、英文 i18n-en-4.js）；句子里的数
//  从夹具 / 设置现算（上个月是几月、阿明那张欠条、钱庄欠我、结账日）。
//  ⚠️ 86 第一轮与 89 主节照 RULINGS F1-5 讲新规矩（一天 0:00–24:00）；稿图 0a10f38d 已按裁定同步（M3 对过，英文照 i18n-en-7.js）：
//  86 的问句「半夜 1 点记的账算哪天」、答句是 F1-5 用户选定的那句（AIA3 单测钉着）；89 主节的标题和正文直接取打包的帮助（`help-src/10-dayclose.txt`），
//  第一段照新稿是「一天从 0 点到 24 点。过了 12 点记的账，算新的一天。」—— 和 86 的答句不再是同一句（总控 M3 追加一轮的裁法）。
//  89 帮助页：主节以外的两节相关仍是稿图那一稿的字，在这里补（`HelpPageSource.mockupSections`，只有夹具模式读）；
//  页顶的分组名取打包里这一节的组（V2A）。
//  ⚠️ 屏上别的单元的块（贴纸 / 去处条归 A2，回执卡 / 等着归 A1）在合流前是占位，合流后由总控的实拍门统一对。
//

import Foundation
import SwiftData

enum MockupScreensAIA3 {
    static let screens: [MockupScreen] = [
        MockupScreen(id: "86-chat-help") { router, _ in
            router.go(.keeper)
            MockupAIA3.prepareHelp(lang: MockupFixture.defaultLang)
        },
        MockupScreen(id: "87-chat-handoff") { router, context in
            router.go(.keeper)
            MockupAIA3.prepareHandoff(context: context, lang: MockupFixture.defaultLang)
        },
        MockupScreen(id: "88-chat-wait") { router, _ in
            // 新稿 383eaeea 的 88 画的是「有 Apple 智能、还没订」的人（同意卡第三行「联网要订阅 £2.99 / 月 · 首月免费」）⇒ 订阅换到「没订过」
            // （启动时给了 `-v7Sub` 就听启动参数的；第三轮 S4）。
            MockupScreensSUBA.show(.never)
            router.go(.keeper)
            MockupAIA3.prepareWait(lang: MockupFixture.defaultLang)
        },
        MockupScreen(id: "238-chat-reconsent") { router, _ in
            // 238：再摆那张卡 —— 1.0 点过头、订着掌柜联网的人，更新后第一次对掌柜说话（题 490 / 491 = A）。订着 ⇒ 订阅换到「订阅中」（卡上没有价钱那一行）。
            // 启动时给了 `-v7Sub` 就听启动参数的。
            MockupScreensSUBA.show(.active)
            router.go(.keeper)
            MockupAIA3.prepareReconsent(lang: MockupFixture.defaultLang)
        },
        MockupScreen(id: "89-help") { router, _ in
            HelpPageSource.mockupSections = MockupAIA3.helpSections()
            router.go(.keeper)
            // 下一版 · 中国内地（只有 DEBUG 构建、启动参数带 `-STDebugHelpID <id>` 才走这一支；没带 = 与改前逐字节相同）：
            // 推那一节的帮助页，并且不把那个 id 放进 `mockupSections`（让帮助页读打包的 `AssistantHelpIndex.current`，内地那份也能实拍）。
            if let debugID = MockupAIA3.debugHelpID {
                HelpPageSource.mockupSections[debugID] = nil
                router.push(.help(id: debugID))
            } else {
                router.push(.help(id: MockupAIA3.newDayHelpID))
            }
        },
        MockupScreen(id: "90-chat-empty") { router, _ in
            KeeperChat.shared.reset()
            router.go(.keeper)
        },
    ]
}

/// 几屏的 prepare（单测也调：看这几轮摆得对不对）。
@MainActor
enum MockupAIA3 {

    static func at(_ hour: Int, _ minute: Int) -> Date { MockupFixture.date(2026, 11, 24, hour, minute) }

    /// 「半夜记的账算哪天」那一节的 id（规格 §5.6 `help_search` 的例子用的就是它；id 沿用旧名，别的节的 `related` 指着它）。
    static let newDayHelpID = "num.business_day_key"
    static let billingDayID = "period.set_billing_day"
    static let missedCloseID = "close.missed_day"

    /// 启动参数 `-STDebugHelpID <id>`（只在 DEBUG 构建里认；Release 恒 nil）：89 屏改推那一节的帮助页（见 `MockupScreensAIA3.screens` 的 89）。
    /// 写法照 `V7LaunchOptions.parse` 的 `value(after:)`：成对出现、值去空白、空值或另一个以 `-v7` 起头的参数不算。
    static var debugHelpID: String? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.lastIndex(of: "-STDebugHelpID"), i + 1 < args.count else { return nil }
        let value = args[i + 1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.hasPrefix("-v7") else { return nil }
        return value
        #else
        return nil
        #endif
    }

    // MARK: 86 怎么办 / 为什么 / 带你去 / 做不到

    static func prepareHelp(lang: String) {
        // 中文是 RULINGS F1-5 用户选定的句子；英文照稿图 0a10f38d 的 86（i18n-en-7.js「半夜 # 点记的账算哪天」「过了 # 点就算新的一天；…」）。
        let why = KeeperMockup.line(L("半夜 1 点记的账算哪天", "Which day does a 1 am receipt count for", lang),
                                    KeeperSay(L("过了 12 点就算新的一天；想挪回前一天，小票页点时间旁边的「改」。",
                                                "After midnight it's a new day. To move it back, tap Edit next to the time on the receipt.",
                                                lang)),
                                    at: at(14, 26))
        why.add(.picks(KeeperPicksModel([KeeperChip(KeeperChatCopy.readFullNote(lang),
                                                    target: .route(.help(id: newDayHelpID), channel: nil))])))
        let bills = KeeperMockup.line(L("固定账单在哪改", "Where do I change fixed bills", lang),
                                      KeeperSay(L("带你到固定账单了，点一条就能改。", "Took you to Fixed bills; tap one to edit.", lang)),
                                      at: at(14, 27))
        bills.add(.gostrip(KeeperGoStripModel(title: L("固定账单", "Fixed bills", lang), sub: KeeperChatCopy.alreadyTookYou(lang),
                                              target: .route(.bills, channel: nil))))
        KeeperMockup.line(L("设个 App 锁", "Set an app lock", lang),
                          KeeperSay(L("这一版没有 App 锁了。", "This version has no app lock.", lang)), at: at(14, 28))
        let review = KeeperMockup.line(L("周回顾呢", "And the weekly review?", lang),
                                       KeeperSay(L("周回顾没有了，每期的月结单还在，要看吗？",
                                                   "Weekly reviews are gone; each period's statement is still here. Want it?", lang)),
                                       at: at(14, 28))
        let month = STDates.month(lastMonth(), lang: lang)
        review.add(.picks(KeeperPicksModel([KeeperChip(L("看 \(month)的月结单", "See the \(month) statement", lang))])))
    }

    /// 上个月是几月（夹具「现在」= 11.24 ⇒ 10）。
    static func lastMonth() -> Int {
        let cal = StreetClock.calendar
        let prev = cal.date(byAdding: .month, value: -1, to: StreetClock.now()) ?? StreetClock.now()
        return cal.component(.month, from: prev)
    }

    // MARK: 87 去办

    static func prepareHandoff(context: ModelContext, lang: String) {
        let shop = KeeperMockup.line(L("开一家宠物店", "Open a pet shop", lang),
                                     KeeperSay(L("开新店那页填好了，选个图标按「开张」。",
                                                 "The new-shop page is filled in; pick an icon and tap \"Open\".", lang)),
                                     at: at(14, 30))
        shop.add(.gostrip(KeeperGoStripModel(title: L("开新店 · 宠物", "New shop · Pets", lang),
                                             sub: L("填好了 · 还没开张 · 点这儿回到那一页", "filled in · not open yet · tap to go back there", lang),
                                             icon: "store", target: .route(.newShop, channel: nil))))
        let back = repayment(context: context, lang: lang)
        let paid = KeeperMockup.line(L("\(back.who)把那 \(back.plain) 还我了", "\(back.who) paid back the \(back.plain)", lang),
                                     KeeperSay(L("收到了，\(back.who)那张 \(back.whole) 结清了。",
                                                 "Got it. \(back.who)'s \(back.whole) IOU is settled.", lang)),
                                     at: at(14, 32))
        paid.add(.stub(KeeperStubModel(stamp: KeeperChatCopy.stampReceived(lang),
                                       title: L("\(back.who) 还了 \(back.exact)", "\(back.who) paid back \(back.exact)", lang),
                                       sub: L("14:32 · 在欠条的弹层上按的「收到了」· 钱庄欠我 \(back.leftAfter)",
                                              "14:32 · on the IOU sheet · owed to me \(back.leftAfter)", lang),
                                       recordID: HistoryEngine.visible(limit: 1, context: context).first?.id,
                                       link: .route(.bank(.ious), channel: nil))))
        let day = StreetSettings.billingDay
        let wait = KeeperMockup.line(L("结账日改成 20 号", "Start the month on the 20th", lang),
                                     KeeperSay(KeeperChatCopy.busy(lang)), at: at(14, 33))
        wait.add(.stub(KeeperStubModel(stamp: KeeperChatCopy.stampWaiting(lang),
                                       title: L("结账日 · \(day) 号 → 20 号", "Month starts · \(STDates.ordinal(day)) → 20th", lang),
                                       sub: KeeperChatCopy.sheetOpenNotInterrupting(lang), style: .off)))
    }

    /// 87 第二轮的数：夹具里阿明那张欠条还剩多少、他还了之后别人一共还欠我多少（主币种）。
    struct Repayment {
        var who: String
        var plain: String
        var whole: String
        var exact: String
        var leftAfter: String
    }

    static func repayment(context: ModelContext, lang: String) -> Repayment {
        let home = StreetSettings.homeCurrency
        let open = IOUEngine.owedToMe(context: context).filter { StreetMoney.normalized($0.currency) == StreetMoney.normalized(home) }
        let ming = open.first { $0.who == "阿明" || $0.who == "Ming" } ?? open.first
        let amount = ming?.remaining ?? 0
        let left = open.reduce(0) { $0 + $1.remaining } - amount
        return Repayment(who: ming?.who ?? L("阿明", "Ming", lang),
                         plain: STMoney.bare(amount, home).replacingOccurrences(of: ".00", with: ""),
                         whole: STMoney.whole(amount, home), exact: STMoney.exact(amount, home),
                         leftAfter: STMoney.whole(left, home))
    }

    // MARK: 88 第一次联网的同意卡

    /// 稿图 88（2026-11-17 上架审核，UI-SPEC §3.27 第 6 件）：同意卡长了（「会发出去」四小行 + 留多久 / AI 会出错 / 隐私政策三行），
    /// 上面放不下别的 ⇒ 只剩同意卡这一轮；原来的「连不上 + 再试一次」那一轮挪到了 137（`MockupSUBB.prepareCloudLimits`），
    /// 「在想」那一轮 11-13 已搬到 167。同意卡是有 Apple 智能、还没订的人看到的那一种（`onDeviceReady: true`，订阅状态由 88 那一屏换成「没订过」）。
    /// R8A（2026-11-17 第七轮，UI-SPEC §3.28 第 3 件）：卡又高了一行（多「发到哪」），「你的一句」（14:36 那句）也放不下了 ⇒ 这一轮不画你的一句（`said` 空串；
    /// App 里卡一出来会话流就滚到底，那一句本来就会被顶到屏外），页头照 App 印副标题（稿图 88 现在是 `chat(…)` 不带 `{ sub: '' }`，所以这一屏不设 `hidesSubtitle`）。
    static func prepareWait(lang: String) {
        let turn = KeeperChat.shared.begin(said: "", at: at(14, 36), scrollsIntoView: false)
        // 下一版 · 中国内地：稿图 88 画的是「有 Apple 智能」的人；这里取 `KeeperRegion.onDeviceModelAllowed`（非内地 = true，与改前相同；
        // 内地店面 = false，同意卡「先不用」那一行落「掌柜先歇着」，与真机上一致）。
        turn.add(.consent(KeeperConsentCardModel(onDeviceReady: KeeperRegion.onDeviceModelAllowed)))
    }

    // MARK: 238 再摆的同意卡

    /// 稿图 238（只美国那张卡有；订着的人才会被再摆）：和 88 同一张卡，区别三处 —— 页眉右边是「新加了一行 · 设置里能关」（`reprompt: true`）、
    /// 「会发出去」多了第 6 小行「截图记账：…」、「不会发」带上「截图本身」（这两处 88 也有了，因为 88 也是美国那张卡）；订着 ⇒ 没有「联网要订阅」那一行；
    /// 押着一句话（`heldUtterance`：真的会在答「好」之后接着办它；这一屏不画「你的一句」，同 88 —— 卡高到会话流本来就把那一句顶出屏外）。
    /// 区写死 `.us`（再摆的卡一定是美国卡，不跟显示用的那一区走，免得内地店面的夹具机拍出内地卡）。「先不用」那一行按有没有 Apple 智能分两句，跟 88 一样取 `KeeperRegion.onDeviceModelAllowed`。
    static func prepareReconsent(lang: String) {
        let turn = KeeperChat.shared.begin(said: "", at: at(14, 36), scrollsIntoView: false)
        turn.add(.consent(KeeperConsentCardModel(onDeviceReady: KeeperRegion.onDeviceModelAllowed,
                                                 heldUtterance: L("咖啡 32", "coffee 32", lang), region: .us, reprompt: true)))
    }

    // MARK: 89 帮助页

    /// 稿图 89 那一节和它的两节相关。主节的标题与正文取打包的帮助（F1-5 之后的新规矩）；`page` / `related` 照稿图
    /// （底部「带我去 · 账本」、相关两节），两节相关的字照 screens.html / i18n-en-4.js。打包里取不到时退回只有「一句话」的一节。
    static func helpSections() -> [String: AssistantHelpSection] {
        func t(_ zh: String, _ en: String) -> AssistantHelpText { AssistantHelpText(zh: zh, en: en) }
        func para(_ label: AssistantHelpText, _ body: AssistantHelpText) -> AssistantHelpSection.Para {
            AssistantHelpSection.Para(label: label, body: body)
        }
        var main = AssistantHelpIndex.bundled.section(newDayHelpID)
            ?? AssistantHelpSection(id: newDayHelpID, area: "query", title: t("半夜记的账算哪天", "Which day does a late-night receipt count for"),
                                    paras: [para(t("一句话", "IN SHORT"),
                                                 t("一天从 0 点到 24 点。过了 12 点记的账，算新的一天。",
                                                   "A day runs from midnight to midnight. Anything logged after midnight belongs to the new day."))],
                                    page: nil, removed: false, keysZh: [], keysEn: [], related: [])
        main.page = "ledger"
        main.related = [billingDayID, missedCloseID]
        let billing = AssistantHelpSection(
            id: billingDayID, area: "query", title: t("结账日：一个月从几号开始", "Month start: which day the month begins"),
            paras: [para(t("一句话", "IN SHORT"),
                         t("「这个月」从结账日那天算起，到下一个结账日的前一天；设置里能改。",
                           "\"This month\" runs from your month-start day to the day before the next one; change it in Settings."))],
            page: "sheet_billing_day", removed: false, keysZh: [], keysEn: [], related: [newDayHelpID])
        let missed = AssistantHelpSection(
            id: missedCloseID, area: "query", title: t("忘了收摊，第二天怎么补", "Forgot to close up: fixing it next day"),
            paras: [para(t("一句话", "IN SHORT"),
                         t("忘了收摊，第二天补也算。",          // 说法照稿图 92「忘了第二天补也算」；正文归 E1
                           "Forgot to close up? Closing it the next day still counts."))],
            page: "street", removed: false, keysZh: [], keysEn: [], related: [newDayHelpID])
        return [main.id: main, billing.id: billing, missed.id: missed]
    }
}
