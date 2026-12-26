//
//  W1aEngineScopeTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W1a：掌柜引擎在联网时的开关（`KeeperEngine.reply(scope:)`）
//
//  ① 联网（`.cloud`）时贴纸 / 进账 / 借还 / 总预算（非精确句式）这几条规则不接，回升级原因 `cloudRuleOff`（UNITS W1a 第 2 条）；
//    同一句 `.full`（端侧、老路）照旧办 —— 回法与 W1a 之前逐字相同、⛔ 不带升级原因。
//  ② 联网时引擎的反问和「还没发生」回升级原因 `askBack`（第 3 条）；`.full` 照旧摆出来、⛔ 不带原因。
//  ③ 联网时问账先过 1.0 的拒绝闸（A2，第 4 条）；`.full` 这一单元没开（照旧答本期合计 —— 记录现状，W1a-NOTES「要问的事」）。
//  ④ 精确句式联网时照旧办（「这个月电力 1200」「电力还剩多少」「咖啡额度 120」）。
//  ⑤ `continuesThread` / `forgetAsks`：放手的闸问的那两件事。
//  ⚠️ 第四轮 W14（RULINGS H4-104「只砍抽取快路」）：`.cloud` 档引擎一次模型都不问 —— 要问模型的那一刻升级 `cloudNoModel`。
//    排在模型那一跳之后的反问 / 拒绝闸 / 出草稿，联网时都先停在 `cloudNoModel`；下面几条照这个改了（每条旁边写了改前钉的是什么）。
//  每一条「先红后绿」的依据：W1a 之前 `reply` 没有 `scope`、联网时这些句子由规则办（例句表 baseline，W1a-NOTES 逐条表「现在」那一列）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W1aEngineScopeTests {

    private func reply(_ w: KeeperWorld, _ text: String, _ scope: KeeperRulesScope) async -> KeeperReply {
        await w.engine.reply(text, context: w.context, scope: scope)
    }

    // MARK: ① 联网时不接的四族规则

    static let ruleOff = [
        "这个贴税",                 // 贴纸（给刚才那张）
        "妈妈转了 200", "工资 3200", "利息 4.2",   // 进账（闸漏过去的说法也不接）
        "问小王借了 500", "小李还了我 200", "还了小王 200",   // 借还
        "咖啡预算 100", "Coffee budget 100", "power cable 9.99", "预算内买了双鞋 300",   // 总预算（非精确句式）
    ]

    @Test(arguments: ruleOff)
    func cloudTurnsTheseRulesOff(_ text: String) async throws {
        let w = try KeeperWorld()
        w.engine.lastReceiptID = MockupFixture.IDs.todayStarbucks
        let cloud = await reply(w, text, .cloud)
        #expect(cloud.escalation == .cloudRuleOff, "\(text) → \(cloud.outcome.shape)")
    }

    /// 第四轮 W1b 之后：这一组在端侧照旧不带升级原因、`reply(.full)` 与老路 `handle` 回法相同；但后四句（总预算那几句）的回法本身
    /// 被 W1b 改了（「咖啡预算 100」→ 咖啡铺额度、「power cable 9.99」「预算内买了双鞋 300」→ 记一笔），见 W1bEngineTests / W1b-NOTES。
    @Test(arguments: ruleOff)
    func deviceStillRunsThemUnchanged(_ text: String) async throws {
        let a = try KeeperWorld()
        a.engine.lastReceiptID = MockupFixture.IDs.todayStarbucks
        let full = await reply(a, text, .full)
        let b = try KeeperWorld()
        b.engine.lastReceiptID = MockupFixture.IDs.todayStarbucks
        let old = await b.engine.handle(text, context: b.context)       // 老路：W1a 之前就这么办
        #expect(full.escalation == nil, "\(text) → \(String(describing: full.escalation))")
        #expect(full.outcome.shape.replacingOccurrences(of: #"[0-9A-F-]{36}"#, with: "<id>", options: .regularExpression)
                == old.shape.replacingOccurrences(of: #"[0-9A-F-]{36}"#, with: "<id>", options: .regularExpression), "\(text)")
    }

    /// 改前（W1a）：联网时引擎出了「星巴克 32」的草稿卡，「这个贴报销」给那张草稿贴纸。W14 起联网时引擎不出草稿卡（要问模型那一刻就升级），
    /// 这一句也就没有可接的草稿 ⇒ 贴纸那条规则联网不接（`cloudRuleOff`）。草稿贴纸那条规则本身没联网时照旧（`aHeldDraftTakesPatchesButNotANewSentence`）。
    @Test func draftStickersHaveNoEngineDraftOnline() async throws {
        let w = try KeeperWorld()
        let first = await reply(w, "星巴克 32", .cloud)
        #expect(first.escalation == .cloudNoModel, "\(first.outcome.shape)")
        w.engine.discardLastReply()
        let sticker = await reply(w, "这个贴报销", .cloud)
        #expect(sticker.escalation == .cloudRuleOff, "\(sticker.outcome.shape)")
        #expect(sticker.outcome.draft == nil)
    }

    // MARK: ② 反问 / 还没发生 → askBack

    static let askBack = [
        "买了杯咖啡",           // 多少钱？
        "午饭 15，咖啡 3.5",    // 这张小票是哪个数？
        "买了下周的火车票 45",  // 还没发生，到那天再说
        "Tesco 12.40 on the 8th",   // 哪一天的？
        "Nando's 96 AA",        // 几个人分？
        "额度改成 150",          // 哪家店？（没有上一家店）
        "冰箱保两年",            // 冰箱多少钱？（账上没有冰箱）
    ]

    /// 联网时引擎的反问一句都不摆出来：W14 起排在模型那一跳之后的那几问（多少钱 / 哪个数 / 还没发生 / 哪一天 / 几个人）
    /// 走不到 —— 要问模型那一刻就升级 `cloudNoModel`；排在前面的（「额度改成 150」问哪家店、「冰箱保两年」问冰箱多少钱）照旧 `askBack`。改前这一条钉的是一律 `askBack`。
    @Test(arguments: askBack)
    func cloudEscalatesTheEnginesQuestions(_ text: String) async throws {
        let w = try KeeperWorld()
        let cloud = await reply(w, text, .cloud)
        let expected: KeeperEscalationReason = ["额度改成 150", "冰箱保两年"].contains(text) ? .askBack : .cloudNoModel
        #expect(cloud.escalation == expected, "\(text) → \(String(describing: cloud.escalation)) · \(cloud.outcome.shape)")
    }

    /// 第四轮 W1b：「买了下周的火车票 45」「Tesco 12.40 on the 8th」没联网时不再反问 —— 规则先读掉日子 / 剪掉「下周的」，直接记一笔
    ///（W1bEngineTests.fixedNamedDaysAreKept）；别的照旧追问、不带原因。
    @Test(arguments: askBack.filter { !["买了下周的火车票 45", "Tesco 12.40 on the 8th"].contains($0) })
    func deviceStillAsksThemWithoutAReason(_ text: String) async throws {
        let w = try KeeperWorld()
        let full = await reply(w, text, .full)
        #expect(full.escalation == nil, "\(text) → \(String(describing: full.escalation))")
        switch full.outcome {
        case .followUp, .say: break
        default: Issue.record("端侧照旧追问 / 说一句：\(text) → \(full.outcome.shape)")
        }
    }

    @Test func newReasonsNeverPromptCloudOnTheDevice() {
        #expect(KeeperEscalationReason.cloudRuleOff.promptsCloudOnDevice == false)
        #expect(KeeperEscalationReason.askBack.promptsCloudOnDevice == false)
        #expect(KeeperEscalationReason.cloudRuleOff.keepsOnDeviceLine == false)
        #expect(KeeperEscalationReason.askBack.keepsOnDeviceLine == false)
    }

    @Test func escalationLeavesNoHangingQuestionAfterDiscard() async throws {
        let w = try KeeperWorld()
        _ = await reply(w, "买了杯咖啡", .cloud)
        w.engine.discardLastReply()
        // 「多少钱？」那一问没挂住：再说「打车 15」是一笔新的，⛔ 不是把咖啡记成 15（清单 A1「问多少钱时说打车 15」）。
        #expect(w.engine.continuesThread("打车 15", context: w.context) == false)
    }

    // MARK: ③ A2：问账的拒绝闸

    static let refused = ["10 月花了多少", "最近一周花了多少", "前天花了多少", "How much did I spend on the 8th", "这个月平均每天花多少"]

    /// 改前（W1a）：联网时问账先过拒绝闸 ⇒ `queryRefused`。W14 起联网那一档问账那一支在路由（模型那一跳）之后，走不到 ⇒ `cloudNoModel`；
    /// 拒绝闸本身没联网那一半照旧（W1b 起，`W1bEngineTests`）。
    @Test(arguments: refused)
    func cloudRefusesQueriesTheEngineCannotAnswer(_ text: String) async throws {
        let w = try KeeperWorld()
        let cloud = await reply(w, text, .cloud)
        #expect(cloud.escalation == .cloudNoModel, "\(text) → \(String(describing: cloud.escalation)) · \(cloud.outcome.shape)")
        #expect(cloud.outcome.answer == nil)
    }

    /// 改前（W1a）：拒绝闸不拦的问账联网时由引擎答（抽取那一跳读问账参数）。W14 起联网时一律交工具循环（`cloudNoModel`）；没联网照旧答。
    @Test func queriesTheEngineCanAnswerNowGoToTheToolLoopOnline() async throws {
        let w = try KeeperWorld()
        let cloud = await reply(w, "这个月咖啡喝了多少", .cloud)
        #expect(cloud.escalation == .cloudNoModel, "\(cloud.outcome.shape)")
        #expect(cloud.outcome.answer == nil)
        let d = try KeeperWorld()
        let device = await reply(d, "这个月咖啡喝了多少", .full)
        #expect(device.escalation == nil, "\(device.outcome.shape)")
        #expect(device.outcome.answer != nil, "\(device.outcome.shape)")
    }

    // MARK: ④ 精确句式联网时照旧办

    @Test func preciseBudgetSentencesStillRunOnline() async throws {
        let w = try KeeperWorld()
        let power = await reply(w, "这个月电力 1200", .cloud)
        #expect(power.escalation == nil)
        #expect(power.outcome.proposal?.kind == .setPower(1200), "\(power.outcome.shape)")
        let left = await reply(w, "电力还剩多少", .cloud)
        #expect(left.escalation == nil, "\(left.outcome.shape)")
        let limit = await reply(w, "咖啡额度 120", .cloud)
        #expect(limit.escalation == nil)
        #expect(limit.outcome.proposal?.kind == .setLimit(shop: "Coffee", amount: 120), "\(limit.outcome.shape)")
        let off = await reply(w, "不要电力了", .cloud)
        #expect(off.escalation == nil, "\(off.outcome.shape)")
    }

    // MARK: ④' 草稿卡挂着时一句新的「商户 + 金额」（对方例句第 51 句）

    /// 改前（W1a）还钉了联网那一半（「Tesco 12.40」的草稿挂着、「Coffee 3.5」是新的一笔）。W14 起联网时引擎不出草稿卡，那一半走不到，删掉；
    /// 没联网那一半与「有改口的说法照旧是补丁」挪到 `.full`。
    @Test func aNewMerchantAndAmountIsANewReceiptNotAPatch() async throws {
        let d = try KeeperWorld()
        _ = await reply(d, "Tesco 12.40", .full)
        let device = await reply(d, "Coffee 3.5", .full)
        // 第四轮 W1b：没联网也当新的一笔（W1a 时这里钉的是「端侧照旧 = 打补丁成 Tesco £3.50」）。
        #expect(device.outcome.draft?.merchant != "Tesco", "W1b 之后端侧也不打补丁：\(device.outcome.shape)")
        #expect(device.outcome.draft?.amount == 3.5)
        // 有改口的说法照旧是补丁。
        let p = try KeeperWorld()
        _ = await reply(p, "Tesco 12.40", .full)
        let fix = await reply(p, "改成 35", .full)
        #expect(fix.outcome.draft?.merchant == "Tesco", "\(fix.outcome.shape)")
        #expect(fix.outcome.draft?.amount == 35)
    }

    // MARK: ⑤ continuesThread / forgetAsks

    @Test func continuesThreadFollowsTheEnginesOwnState() async throws {
        let w = try KeeperWorld()
        #expect(w.engine.continuesThread("上个月呢", context: w.context) == false)        // 手里没有上一问
        _ = await reply(w, "阿明还欠我多少", .cloud)                                       // 钱庄答案
        #expect(w.engine.continuesThread("上个月呢", context: w.context))
        #expect(w.engine.continuesThread("小李呢", context: w.context))
        w.engine.forgetAsks()
        #expect(w.engine.continuesThread("上个月呢", context: w.context) == false)        // 交过工具循环之后作废
    }

    /// `continuesThread` 的判据与档位无关；W14 起联网时引擎不出草稿卡，草稿卡改在 `.full` 摆（改前是 `.cloud`）。
    @Test func aHeldDraftTakesPatchesButNotANewSentence() async throws {
        let w = try KeeperWorld()
        _ = await reply(w, "星巴克 32", .full)
        #expect(w.engine.holdsDraft)
        #expect(w.engine.continuesThread("改成 35", context: w.context))
        #expect(w.engine.continuesThread("是昨天的", context: w.context))
        #expect(w.engine.continuesThread("这个贴报销", context: w.context))
        #expect(w.engine.continuesThread("算了", context: w.context))
        #expect(w.engine.continuesThread("给妈妈转了 200", context: w.context) == false)
        #expect(w.engine.continuesThread("Coffee 3.5", context: w.context) == false)                   // 新的一笔，不是补丁
        w.engine.forgetAsks()
        #expect(w.engine.holdsDraft)                                                      // 草稿卡还摆着，留着
        #expect(w.engine.continuesThread("改成 35", context: w.context))
    }
}
