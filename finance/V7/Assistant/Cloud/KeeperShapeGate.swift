//
//  KeeperShapeGate.swift
//  finance · v7 AI 接口批第四轮 · W13 云端抽取多答一格 `shape`（docs/v7/ai/W13-NOTES.md；契约 AI-CONTRACTS §2.17）
//  ⚠️ 第四轮 W14（RULINGS H4-104「只砍抽取快路」）起联网时已走不到：引擎在 `.cloud` 不再问模型（`KeeperCloudNoModel`），这一道排在那之后。这一批不删，以后另批清理。
//
//  为什么有这一道：联网时放手的闸（`KeeperHandoff.route`）靠词表，漏过去的句子发一次云端抽取，抽取一律读成记账，
//  引擎就照开销出草稿 ——「往旅行基金存 200」出了商户「旅行基金」的开销草稿，「Change Netflix to £17.99」出了一张新的 Netflix 开销草稿。
//  往闸里补词补不完；抽取那一跳多答一格 `shape`（模型说这句话在钱上是哪一类），引擎只在它说是一笔普通开销（或没点名的平分）时出草稿。
//  评测会话用真 API 量过（docs/v7/ai/win/data/win-shape-measure-20261114.jsonl 的 w2c 臂；数在 W13-NOTES）。
//
//  这一道在引擎「要出开销草稿」的那一刻（`KeeperEngine.logReply` 末尾，只在 `.cloud`）：前面那几道（认单价、读不出金额、几个数、
//  「还没发生」、进账 / 借出不接…）一道不换、照旧先拦，`shape` 是再加的一道。
//

import Foundation

/// 云端抽取那一次给的两票（`ClaudeKeeperModel.extractShape`）：类 + 动词。
struct KeeperShapeVote: Hashable, Sendable {
    var shape: ClaudeExtractShape
    /// 抽取那一次的动词票（⚠️ 不是路由裁出来的动词：「Change Netflix to £17.99」模型说 edit，路由的两票合成仍落到记）。
    var verb: AssistantVerb?
}

enum KeeperShapeGate {

    /// 引擎要出一张开销草稿时问一句：放不放行。nil = 放行（照改前出草稿）；非 nil = 升级原因（整句交工具循环）。
    /// - `vote == nil`（这一格没有）⇒ 放行、同改前。线上是结构化输出、`shape` 必填，所以 nil 只会来自：模型弃权（拒答 / 撞上限 / 不是 JSON，
    ///   `ClaudeExtractResult.abstained`）、旧的脚本化回话、评测回放用的旧抽取记录。弃权时改前就是「只走代码先验」，这里不该比改前更严；
    ///   旧记录没这一格，拦了就没法跟改前的回放对拍。⇒ 没有就不拦。
    /// - 动词票不是 log ⇒ 升级（不管类是什么）。
    /// - `purchase` ⇒ 放行。
    /// - `split_even` ⇒ 引擎自己也读出了人数、出的是 AA 草稿（`evenSplitRead`）才放行；读不出就升级（模型说平分、引擎却要出一张不分的开销，那是错的）。
    /// - 别的六类 ⇒ 升级。
    static func reason(_ vote: KeeperShapeVote?, evenSplitRead: Bool) -> KeeperEscalationReason? {
        guard let vote else { return nil }
        let reason = KeeperEscalationReason.extractShape(vote.shape, verb: vote.verb)
        guard vote.verb == .log else { return reason }
        switch vote.shape {
        case .purchase: return nil
        case .splitEven: return evenSplitRead ? nil : reason
        case .needsSum, .moneyIn, .people, .savings, .change, .other: return reason
        }
    }
}
