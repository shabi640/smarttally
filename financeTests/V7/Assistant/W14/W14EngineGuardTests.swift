//
//  W14EngineGuardTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W14：联网那一档引擎一次模型都不问（RULINGS H4-104「只砍抽取快路」）
//
//  钉住四件事（UNITS W14 第 1 条）：
//  (a) `.cloud` 档下引擎一次模型都不问（替身数调用；会话里数发出去的请求）；
//  (b) 留给规则的每一支，规则接住时照旧当场答（不问模型、不发请求）；
//  (c) 规则没接住时升级到工具循环，带新的升级原因 `cloudNoModel`；
//  (d) 没联网的档位（`.full`）照旧问端侧模型 / 走原来的路，一个字不变。
//  例句自己写的（不用真公司名、不用评测题）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W14EngineGuardTests {

    /// 一个掌柜引擎 + 数调用的替身（答法照 1.0 的规则层）。
    @MainActor private struct Rig {
        let container: ModelContainer
        let context: ModelContext
        let model: F5SpyModel
        let engine: KeeperEngine

        init(lang: String = "zh-Hans", ready: Bool = true) throws {
            MockupFixture.apply(settings: ())
            container = try SharedModelContainer.makeInMemoryContainer()
            context = ModelContext(container)
            try MockupFixture.seed(into: context, lang: lang)
            let model = F5SpyModel()
            self.model = model
            engine = KeeperEngine(model: model, actions: SpyKeeperActions(), readiness: { ready },
                                  clock: { MockupFixture.now }, lang: { lang })
        }
    }

    // MARK: - (a) + (c) 引擎这一层：`.cloud` 一次模型都不问，要问模型的那一刻升级 `cloudNoModel`

    /// 这几句在没联网时都要走模型那一跳（路由之后：记 / 问 / 改 / 配）。
    static let needModel = ["花店 18", "这个月吃饭花了多少", "删掉昨天所有的面包店", "随便聊聊", "lunch 12", "how much on bakeries this month"]

    @Test(arguments: needModel)
    func cloudScopeNeverAsksTheModelAndEscalates(_ said: String) async throws {
        let r = try Rig(lang: W14Lang.of(said))
        let reply = await r.engine.reply(said, context: r.context, scope: .cloud)
        #expect(r.model.calls.isEmpty, "\(said) → \(r.model.calls)")
        #expect(reply.escalation == .cloudNoModel, "\(said) → \(String(describing: reply.escalation)) · \(reply.outcome.shape)")
        #expect(reply.escalation?.rawValue == "cloudNoModel")
    }

    @Test func cloudScopeEscalatesEvenWhenTheModelIsNotReady() async throws {
        // 联网那一档排在「就绪」之前：⛔ 不回 `.unavailable` / `modelUnavailable`（那是端侧的落点）。
        let r = try Rig(ready: false)
        let reply = await r.engine.reply("花店 18", context: r.context, scope: .cloud)
        #expect(r.model.calls.isEmpty)
        #expect(reply.escalation == .cloudNoModel)
        #expect(reply.outcome.isUnavailable == false)
    }

    @Test func newReasonStaysOffTheDeviceLine() {
        // 只在云端出现；万一到了端侧也不提示联网、原话不留（同 W1a / W13 那几档）。
        #expect(KeeperEscalationReason.cloudNoModel.promptsCloudOnDevice == false)
        #expect(KeeperEscalationReason.cloudNoModel.keepsOnDeviceLine == false)
        // 已有的升级原因一个不删：旧的评测结果里的名字照旧算得出来。
        let old: [KeeperEscalationReason] = [.teach, .unclear, .outOfScope, .queryRefused, .elsewhere, .cutFeature, .modelUnavailable,
                                              .editRefused, .editNoMatch, .cloudRuleOff, .askBack, .extractShape(.purchase, verb: .log)]
        #expect(old.map(\.rawValue) == ["teach", "unclear", "outOfScope", "queryRefused", "elsewhere", "cutFeature", "modelUnavailable",
                                         "editRefused", "editNoMatch", "cloudRuleOff", "askBack", "extractShape:purchase:log"])
    }

    @Test func discardAfterTheGuardLeavesNoThreadBehind() async throws {
        // 升级之后会话编排调 `discardLastReply`：引擎里不留这一句的挂起（下一句「上个月呢」不接到它上面）。
        let r = try Rig()
        _ = await r.engine.reply("这个月吃饭花了多少", context: r.context, scope: .cloud)
        r.engine.discardLastReply()
        #expect(r.engine.continuesThread("上个月呢", context: r.context) == false)
        #expect(r.engine.turns.isEmpty)
    }

    // MARK: - 留给规则的那几支在联网那一档的表（判据在闸，干活在引擎；两份对不上的句子掉到要问模型那一刻 ⇒ `cloudNoModel`）

    /// 闸留给规则的那几支的例句（`W1aHandoffTests.kept` 同一类，另写的）。每一句：闸留给引擎、引擎一次模型都不问，回法只能是办成了或升级。
    static let keptExamples: [String] = [
        "撤销", "撤销刚才那笔", "undo", "收摊", "帮我收摊", "把昨天的补收了", "close up",
        "这个月电力 1500", "电力改成 900", "预算 300", "每月预算 2000", "power 800 this month", "set the budget to 700", "monthly budget 2500",
        "不要电力了", "电力不要了", "remove the budget", "power off", "电力还剩多少", "预算还有多少", "power left?", "how much budget is left?",
        "咖啡额度 90", "额度改成 £60", "这家店额度改成 70", "Coffee limit 40", "Set limit to £45", "set the coffee limit to 55",
        "取消咖啡的额度", "remove the coffee limit",
        // 精确句式的几种别的写法（判据在闸的 `precisePatterns`，干活的是引擎的 `powerSet` / `limitSet` 那几条，两份）。
        // 2026-11-14 量的：这 61 句没有一句落到 `cloudNoModel`（规则全接住或反问升级）；「取消掉预算」闸不留（`noAmount`），不在表里。
        "预算情况", "电力状态", "budget status", "power remaining", "总预算 3000", "本期预算 100", "这期电力 900", "电力就 1200 吧",
        "电力设成 1k", "预算 1.2万", "电力 £1,200", "电力怎么样了", "how much power is left", "关掉电力", "budget off",
        "no more budget", "咖啡铺额度 120", "limit for Coffee 120", "coffee shop limit 120", "给咖啡定个额度 120", "这家店额度不要了",
        "谁还欠我钱", "我还欠谁钱", "我欠谁", "还有多少没报", "金库有多少", "这个月进账多少", "Who owes me", "Who do I owe?",
        "订阅到哪天", "My subscription",     // W14 第四件（RULINGS H4-105）起订阅只留印出来的那一句；「怎么取消订阅」「我有个优惠码」联网时不再留
    ]

    @Test func keptBranchesNeverAskTheModelOnline() async throws {
        var table: [String] = []
        for said in Self.keptExamples {
            let r = try Rig(lang: W14Lang.of(said))
            let decision = KeeperHandoff.route(said, facts: KeeperHandoff.Facts(lexicon: { KeeperBankAnswers.lexicon(context: r.context) },
                                                                               bills: { KeeperSubscriptionAsk.BillRef.running(context: r.context) }))
            #expect(decision.handsOff == false, "\(said) → \(decision)")
            let reply = await r.engine.reply(said, context: r.context, scope: .cloud)
            #expect(r.model.calls.isEmpty, "\(said) → \(r.model.calls)")
            let allowed: Set<String> = ["-", "askBack", "cloudRuleOff", "cloudNoModel"]
            let reason = reply.escalation?.rawValue ?? "-"
            #expect(allowed.contains(reason), "\(said) → \(reason) · \(reply.outcome.shape)")
            table.append("\(said)\t\(decision)\t\(reason)\t\(reply.outcome.shape)")
        }
        // 给交付说明那张表用：`TEST_RUNNER_W14_TABLE_OUT=<文件>` 时写出来。
        if let out = ProcessInfo.processInfo.environment["W14_TABLE_OUT"], !out.isEmpty {
            try table.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
        }
    }

    // MARK: - (d) 没联网的档位一个字不变

    @Test func fullScopeStillAsksTheModelAndDrafts() async throws {
        let r = try Rig()
        let reply = await r.engine.reply("花店 18", context: r.context, scope: .full)
        #expect(r.model.calls.contains("route:花店 18"))
        #expect(r.model.calls.contains { $0.hasPrefix("sentence:") })
        #expect(reply.escalation == nil)
        #expect(reply.outcome.draft?.amount == 18, "\(reply.outcome.shape)")
    }

    @Test func fullScopeQueryStillAsksTheModel() async throws {
        let r = try Rig()
        let reply = await r.engine.reply("这个月吃饭花了多少", context: r.context)
        #expect(r.model.calls.contains { $0.hasPrefix("query:") }, "\(r.model.calls)")
        #expect(reply.escalation == nil)
        #expect(reply.outcome.answer != nil, "\(reply.outcome.shape)")
    }

    @Test func fullScopeNotReadyStillSaysUnavailable() async throws {
        let r = try Rig(ready: false)
        let reply = await r.engine.reply("花店 18", context: r.context)
        #expect(reply.escalation == .modelUnavailable)
        #expect(reply.outcome.isUnavailable)
        #expect(r.model.calls.isEmpty)
    }

    @Test func handleIsTheOldPathAndStillAsksTheModel() async throws {
        let r = try Rig()
        let outcome = await r.engine.handle("花店 18", context: r.context)
        #expect(outcome.draft?.amount == 18, "\(outcome.shape)")
        #expect(r.model.calls.isEmpty == false)
    }

    /// 同一句、同一只引擎先 `.cloud` 再 `.full`：`.cloud` 那一句不留下任何东西把 `.full` 那一句带偏（`scope` 出门放回 `.full`）。
    @Test func scopeIsResetAfterACloudReply() async throws {
        let r = try Rig()
        _ = await r.engine.reply("花店 18", context: r.context, scope: .cloud)
        r.engine.discardLastReply()
        let full = await r.engine.reply("花店 18", context: r.context)
        #expect(full.escalation == nil)
        #expect(full.outcome.draft?.amount == 18)
    }
}

enum W14Lang {
    static func of(_ text: String) -> String { text.unicodeScalars.contains { $0.value >= 0x4E00 } ? "zh-Hans" : "en" }
}
