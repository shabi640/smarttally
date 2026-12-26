//
//  MockupScreensU6.swift
//  finance · v7 屏幕组 U6（掌柜频道 · 回执 · 规则）的稿图屏注册：`-v7Screen <id>` / `paylog://mock/<id>`
//
//  总控把 `MockupScreensU6.screens` 拼进 `MockupScreenRegistry.all()`。prepare 运行时库里已是稿图数据集、路由在街区根页。
//  · 15-ask：「记了星巴克 32 之后」（FIXTURE §1：咖啡 £73.80 · 10 张 · 星巴克 7）+ 本月电力（V2A：稿图那个世界是规划派）
//    + 切到掌柜 + 会话流里两轮（AI 接口批 A3 改写：
//    稿图 15 换成了会话流的版式）：YOU · 14:06「这个月咖啡喝了多少」→ 掌柜一句 + 答案卡 + 追问贴纸；YOU · 14:07「收摊提醒开着吗」→ 只回一句。
//    ⛔ 不调模型：第一轮由 E7 掌柜引擎的**纯规则层**（`RulesOnlyKeeperModel`，E7 单测同一个）从库里算、经 `KeeperChatMapper` 换成块
//    —— 数是引擎算的，不是这里写死的；纯规则层读不懂原句时换成 E7 单测里的问法再算一次（屏上照旧印稿图那句话）。
//    第二轮那句照设置现读（`StreetSettings.closeReminderOn` + `NotificationEngine.closeHour`）。
//  · 52-log：「记了星巴克 32 之后」（52 屏：掌柜做的 9 · 我做的 8 · 自动 3）+ 掌柜 → 回执。
//  · 57-rules：掌柜 → 设置 → 掌柜的规则（返回头「‹ 设置」= 栈里上一页是设置，同 UI-SPEC §3.13「57 的来路 16b」）。
//  · 59-rule-edit：同上，开 Pret 那一条（`.rule(id)`：57 + 59 弹层）。
//  自检用（稿图没有这几屏）：
//  · 15-empty：一句都还没说的掌柜频道（= 稿图 90，A3 起是招呼 + 六排例句）。
//  · 15-confirm：「咖啡额度 150」→ 会话流里的确认小票（纯规则层算出提案，`KeeperChatMapper` 登记成预览、摆卡；A3 起不再开弹层）。
//  · 15-done：同上按过「好」之后：卡收成回执那一行（夹具里最新那条掌柜回执当作这一轮的结果，带「撤销」）。
//  · 59-rule-new：57 上点 ＋ 之后的空 59（多一格 PLACE、没有「现在这家」、没有底下的删字）。
//

import Foundation
import SwiftData

/// 只给 mockup 的 prepare 用的一次性状态：页面出现时取走。
@MainActor
enum KeeperMockupState {
    /// 57 一出现就开「加一条」的空 59（自检 `59-rule-new` 用；稿图没有这一屏）。
    static var openNewRule = false
}

/// 稿图屏用的掌柜：只跑 E7 的纯规则层（零模型），可用性恒为真。
@MainActor
enum KeeperMockup {

    static func engine(lang: String) -> KeeperEngine {
        KeeperEngine(model: RulesOnlyKeeperModel(), actions: KeeperEngine.sharedActions, readiness: { true },
                     clock: { StreetClock.now() }, lang: { lang })
    }

    /// 问一句（`said` 照稿图印）：会话流里先开这一轮（不滚动），引擎答完经 `KeeperChatMapper` 换成块。
    /// 纯规则层读不懂 `said` 时用 `fallback` 再问一次。轮次在这里同步开好，几轮的先后不受异步的影响。
    @discardableResult
    static func ask(_ said: String, fallback: String?, at: Date, context: ModelContext, lang: String,
                    then: (@MainActor (KeeperOutcome, KeeperChatTurn) -> Void)? = nil) -> KeeperChatTurn {
        let turn = KeeperChat.shared.begin(said: said, at: at, scrollsIntoView: false)
        Task { @MainActor in
            let engine = engine(lang: lang)
            var outcome = await engine.handle(said, context: context)
            if !isAnswer(outcome), let fallback {
                outcome = await engine.handle(fallback, context: context)
            }
            KeeperChatMapper.apply(outcome, to: turn, services: .shared, lang: lang, context: context, engine: engine,
                                   now: at)
            then?(outcome, turn)
        }
        return turn
    }

    /// 稿图那一句「掌柜只回一句」：开一轮、设掌柜那句。
    @discardableResult
    static func line(_ said: String, _ say: KeeperSay, at: Date) -> KeeperChatTurn {
        let turn = KeeperChat.shared.begin(said: said, at: at, scrollsIntoView: false)
        turn.say = say
        return turn
    }

    /// 15 屏第二轮「收摊提醒开着吗」的答句：照设置现读（开着几点提醒 / 关着）。
    static func reminderLine(lang: String) -> String {
        let hm = String(format: "%02d:00", NotificationEngine.closeHour)
        return StreetSettings.closeReminderOn
            ? L("开着，每天 \(hm) 提醒。", "Yes, every day at \(hm).", lang)
            : L("关着，晚上不提醒。", "It's off; no evening reminder.", lang)
    }

    static func isAnswer(_ outcome: KeeperOutcome) -> Bool {
        if case .answer = outcome { return true }
        return false
    }

    static func isProposal(_ outcome: KeeperOutcome) -> Bool {
        if case .proposal = outcome { return true }
        return false
    }
}

enum MockupScreensU6 {
    static let screens: [MockupScreen] = [
        MockupScreen(id: "15-ask") { router, context in
            let lang = MockupFixture.defaultLang
            try? MockupFixture.seedAfterKeeperEntry(context: context, lang: lang)
            // 稿图 15 的那个世界设了电力（第二颗贴纸「电力还剩多少」点了去 82，82 印着电力；UI-SPEC §4「规划派的那一份」）⇒ 种上本月电力。
            // 这一屏别处不印电力（页眉、会话流、掌柜条），只影响贴纸的先后（V2A）。
            try? MockupFixture.seedPowerPlan(context: context)
            router.go(.keeper)
            KeeperMockup.ask(L("这个月咖啡喝了多少", "How much coffee this month", lang),
                             fallback: L("这个月咖啡多少", "how much coffee this month", lang),
                             at: MockupFixture.date(2026, 11, 24, 14, 6), context: context, lang: lang)
            KeeperMockup.line(L("收摊提醒开着吗", "Is the closing reminder on", lang),
                              KeeperSay(KeeperMockup.reminderLine(lang: lang)), at: MockupFixture.date(2026, 11, 24, 14, 7))
        },
        MockupScreen(id: "52-log") { router, context in
            try? MockupFixture.seedAfterKeeperEntry(context: context, lang: MockupFixture.defaultLang)
            router.go(.keeper)
            router.push(.history)
        },
        MockupScreen(id: "57-rules") { router, context in
            router.go(.keeper)
            router.push(.settings)
            router.push(.rules)
        },
        MockupScreen(id: "59-rule-edit") { router, context in
            router.go(.keeper)
            router.push(.settings)
            if let pret = RulesEngine.rule(forMerchant: "Pret", context: context) {
                router.push(.rule(pret.id))
            } else {
                router.push(.rules)
            }
        },
        // —— 自检用（稿图没有）——
        MockupScreen(id: "59-rule-new") { router, context in
            KeeperMockupState.openNewRule = true
            router.go(.keeper)
            router.push(.settings)
            router.push(.rules)
        },
        MockupScreen(id: "15-empty") { router, context in
            router.go(.keeper)
        },
        MockupScreen(id: "15-confirm") { router, context in
            let lang = MockupFixture.defaultLang
            router.go(.keeper)
            KeeperMockup.ask(L("咖啡额度 150", "coffee limit 150", lang), fallback: nil,
                             at: MockupFixture.date(2026, 11, 24, 14, 8), context: context, lang: lang)
        },
        MockupScreen(id: "15-done") { router, context in
            let lang = MockupFixture.defaultLang
            try? MockupFixture.seedAfterKeeperEntry(context: context, lang: lang)
            router.go(.keeper)
            // 夹具里 14:03 那条掌柜回执（「记了 星巴克 £32.00」）当作这一轮按了「好」之后的结果，看回执卡的样子。
            let said = L("咖啡额度 150", "coffee limit 150", lang)
            KeeperMockup.ask(said, fallback: nil, at: MockupFixture.date(2026, 11, 24, 14, 8), context: context, lang: lang) { _, turn in
                guard let record = HistoryEngine.visible(limit: 1, context: context).first else { return }
                for case .confirm(let card) in turn.blocks {
                    card.outcome = KeeperStubModel(stamp: KeeperChatCopy.stampEdited(lang), title: L(zh: record.titleZh, en: record.titleEn, lang),
                                                   sub: L("\(KeeperFormat.clock(record.at)) · 掌柜做的", "\(KeeperFormat.clock(record.at)) · by the Keeper", lang),
                                                   recordID: record.id)
                    card.state = .applied
                }
            }
        },
    ]
}
