//
//  BulletinEngine+AI.swift
//  finance · v7 引擎 E4（告示 · AI 题）
//
//  契约 §5.4 `aiTask(context:) async -> BulletinTask?`：模型不可用返回 nil（UI-SPEC §8「模型不可用：告示里 AI 题不出」）。
//  用户决策 #11：模型只做「告示的 AI 题」这一件 —— **题由数据定，模型只写那句理由**：
//  · 题：上一周有 N 张店里小票只有金额（商家空着）→「补上没写店名的 N 张」（09 屏那道 AI 题）；N = 0 就不出。
//  · 理由：模型按当前语言写一句（短、事实、不说教、只谈记账）；没写成 / 太长 / 撞禁用词 / 带金额符号 → 落模板原句
//    「上周有 N 张小票只有金额，所以出这题」。另一种语言一律是模板原句。
//  · 一周最多出一次：出过（`aiWeekDefaultsKey` 记着这一周）又被撕掉，这一周不再出。
//  · 隔着 `await` 不碰 `ModelContext` 以外的线程：函数继承调用方的隔离（`#isolation`），读写库都在调用方那条线上。
//

import Foundation
import FoundationModels
import SwiftData

/// 给模型的事实：只有一个数，不给任何账目明细。
struct BulletinAIFacts: Equatable, Sendable {
    /// 上一周只有金额的店里小票张数。
    var placelessCount: Int
}

extension BulletinEngine {

    /// 契约 §5.4 的形状。
    static func aiTask(context: ModelContext, isolation: isolated (any Actor)? = #isolation) async -> BulletinTask? {
        await aiTask(context: context, env: .current)
    }

    /// 这一周的 AI 题：已经有就返回那一行；模型不可用 / 上周没有只有金额的小票 / 这周出过被撕了 → nil。
    /// 出了就入表（`weekKey` = 这一周、`templateKey` = "ai"、`isAI`）并 save。
    static func aiTask(context: ModelContext, env: Env,
                       isolation: isolated (any Actor)? = #isolation) async -> BulletinTask? {
        let wk = StreetClock.weekKey(env.now)
        if let existing = allTasks(context: context).first(where: { $0.weekKey == wk && $0.isAI }) { return existing }
        if env.readAIWeekKey() == wk { return nil }
        guard env.modelAvailable() else { return nil }
        let thisWeek = weekRange(containing: env.now)
        let n = placelessReceipts(in: previousWeek(of: thisWeek), context: context).count
        guard n > 0 else { return nil }

        let phrased = await env.phrase(BulletinAIFacts(placelessCount: n), env.lang)

        // 等模型的时候可能有人先出了（两条维护任务撞车）：再看一眼。
        if let existing = allTasks(context: context).first(where: { $0.weekKey == wk && $0.isAI }) { return existing }
        let copy = placelessCopy(n)
        let zh = env.lang.hasPrefix("zh")
        let reason = BulletinAI.validated(phrased, lang: env.lang)
        let task = BulletinTask(weekKey: wk, templateKey: BulletinTask.aiTemplateKey,
                                titleZh: copy.titleZh, titleEn: copy.titleEn,
                                detailZh: zh ? (reason ?? copy.detailZh) : copy.detailZh,
                                detailEn: zh ? copy.detailEn : (reason ?? copy.detailEn),
                                goal: n, progress: 0, rewardItemID: nil, isAI: true, createdAt: env.now)
        context.insert(task)
        task.progress = progress(for: task, week: thisWeek, context: context) ?? 0
        do {
            try ItemsEngine.commit(context)
        } catch {
            return nil
        }
        env.writeAIWeekKey(wk)
        return task
    }
}

/// 端侧模型的两件事：能不能用、写那句理由。
enum BulletinAI {

    /// 与 `AIReadiness` 同一个判据（`SystemLanguageModel.default.availability`）。
    /// 下一版 · 中国内地：内地店面不调手机上的 Apple 模型（`KeeperRegion.onDeviceModelAllowed`）⇒ 这里恒 false，告示的 AI 题不出
    ///（`BulletinEngine.aiTask` 在 `env.modelAvailable()` 为 false 时直接返回 nil，题与那一句理由都不出）。
    static func isAvailable() -> Bool { KeeperRegion.onDeviceModelAllowed && AIReadiness.current == .ready }

    /// 让模型写一句理由；任何失败返回 nil（调用方落模板原句）。
    /// 内地店面一开头就回 nil（不碰 `SystemLanguageModel`）。
    static func phrase(_ facts: BulletinAIFacts, _ lang: String) async -> String? {
        guard KeeperRegion.onDeviceModelAllowed else { return nil }
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        let n = facts.placelessCount
        let zh = lang.hasPrefix("zh")
        let instructions = zh
            ? "你是一个记账 App 里那条街的掌柜。说话短，只讲事实，带一点冷幽默，不说教。只谈记账（记了、收摊了、写清楚了），不谈花了多少钱、省钱或预算。"
            : "You are the keeper of a little shop street in an expense-logging app. Short, factual, a touch of dry humour, never preachy. Talk only about logging (logged, closed up, written down clearly), never about how much was spent, saving money or budgets."
        let prompt = zh
            ? "用一句话（不超过 24 个字）说明这周为什么出这道题：上周有 \(n) 张小票只有金额，没写店名。只输出这一句。"
            : "In one short sentence (at most 14 words), say why this week's task is to add the place to some receipts: last week \(n) receipts had only an amount and no place. Output only that sentence."
        do {
            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(to: prompt)
            return response.content
        } catch {
            return nil
        }
    }

    /// 禁用词（UI-SPEC §3.7「超支、失败、又、才、省着点」+ 不谈花多少）。
    static let bannedZh = ["超支", "失败", "又", "才", "省着点", "省钱", "预算", "少花"]
    static let bannedEn = ["overspend", "fail", "budget", "save money", "saving money", "cut back", "spend less"]

    /// 模型那句能不能用：去掉首尾引号与空白；一行；中文 ≤ 30 字 / 英文 ≤ 90 字符；不撞禁用词；不带金额符号。
    static func validated(_ raw: String?, lang: String) -> String? {
        guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        let quotes: Set<Character> = ["\"", "'", "“", "”", "‘", "’", "「", "」", "『", "』"]
        while let first = s.first, quotes.contains(first) { s.removeFirst() }
        while let last = s.last, quotes.contains(last) { s.removeLast() }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !s.contains("\n") else { return nil }
        let zh = lang.hasPrefix("zh")
        guard s.count <= (zh ? 30 : 90) else { return nil }
        let lower = s.lowercased()
        guard !(zh ? bannedZh : bannedEn).contains(where: { lower.contains($0) }) else { return nil }
        guard s.rangeOfCharacter(from: CharacterSet(charactersIn: "£$€¥%")) == nil else { return nil }
        return s
    }
}
