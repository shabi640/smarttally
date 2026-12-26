//
//  KeeperYuanMemory.swift
//  finance · v7 AI 接口批 · 第五批 W19：「元」的记忆（RULINGS H5-111）
//
//  用户原话：「app可以加一个记忆功能比如说如果用户自己添加了比较多的新台币那元就代表台币，如果用户用的人民币比较多那就代表人民币。
//  不用追求每次都分对，这个功能大概可以就行。」—— 改的是 H4-95 里「元」的那一半；「块」跟主币种不变，都不反问、草稿不加换币种的口子也不变。
//
//  判据（只写在这里一次；没联网的引擎 `KeeperEngine` 与联网的上下文头 `yuan_cur` 都读它）：
//  · 只在叫「元」的四种币里比（`KeeperRules.yuanHomeCurrencies`：CNY / HKD / TWD / MOP）；
//  · 看用户自己记的、这四种币的店里的小票，按小票日子从新到旧取最近 `window`（30）张，哪一种张数多就是哪一种；
//  · 一张都没有、或者最多的那几种打平 ⇒ 照 H4-95 的老办法：主币种在这四种里就是主币种，否则人民币。
//  「用户自己记的店里的小票」= `ReceiptRules.isShopReceipt`（开销与退款；进账、借还、报销、金库、充值这些钱庄的行不算，取简单的一种）
//  里再去掉自动打出来的：固定账单打的（`source` 是 bill / bill-power，或带 `billID`）、金库自动存（autoSave）、收摊结算（settlement）
//  —— 同 `OnboardingRules.automaticSources` 那三种来源。
//

import Foundation
import SwiftData

enum KeeperYuanMemory {

    /// 最近几张。
    static let window = 30
    /// 读库最多取几行（见 `current`）。
    static let fetchCap = 120

    /// 老办法（RULINGS H4-95）：主币种本身叫「元」就是主币种，否则人民币。
    static func fallback(home: String) -> String {
        let code = home.uppercased()
        return KeeperRules.yuanHomeCurrencies.contains(code) ? code : "CNY"
    }

    /// 纯函数：`recent` = 最近的那几张小票的币种（调用方已经按日子从新到旧排好、截到 `window` 张、只留四种「元」）。
    /// 张数最多的那一种；没有或打平 ⇒ `fallback(home:)`。
    static func resolve(recent: [String], home: String) -> String {
        var counts: [String: Int] = [:]
        for code in recent.prefix(window) {
            let c = code.uppercased()
            guard KeeperRules.yuanHomeCurrencies.contains(c) else { continue }
            counts[c, default: 0] += 1
        }
        guard let top = counts.values.max() else { return fallback(home: home) }
        let leaders = counts.filter { $0.value == top }.map(\.key)
        return leaders.count == 1 ? leaders[0] : fallback(home: home)
    }

    /// 这一行算不算「用户自己记的店里的小票」（见文件头）。
    static func countsAsUserAdded(_ tx: Transaction) -> Bool {
        guard ReceiptRules.isShopReceipt(tx), !ReceiptRules.isBillSource(tx), tx.billID == nil else { return false }
        return !OnboardingRules.automaticSources.contains(tx.source ?? "")
    }

    /// 读库的入口：没点名币种的「元」现在算哪一种。
    /// 只取四种「元」的、档位为空的行（谓词里筛），按日子从新到旧最多取 `fetchCap`（120）行，再在内存里去掉自动打的、截 30 张。
    /// 最新的 120 行里自动打的超过 90 行时样本就不足 30 张（「大概可以就行」，不再往前翻）。
    /// ⚠️ 谓词按大写币种码比（App 写入口存的都是大写）；小写存进来的旧行不算。
    /// 开销（单测宿主，模拟器）：稿图数据集（530 行、没有四种「元」）每次约 0.8 ms；加 1,000 行人民币 / 台币、不封顶时每次约 28 ms ——
    /// 所以封顶 120 行（封顶后的数见 W19-NOTES）。
    static func current(context: ModelContext, home: String) -> String {
        let codes = Array(KeeperRules.yuanHomeCurrencies)
        var descriptor = FetchDescriptor<Transaction>(
            predicate: #Predicate { $0.entryKind == nil && codes.contains($0.currencyCode) },
            sortBy: [SortDescriptor(\.date, order: .reverse), SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = fetchCap
        let rows = (try? context.fetch(descriptor)) ?? []
        var recent: [String] = []
        for tx in rows where countsAsUserAdded(tx) {
            recent.append(tx.currencyCode)
            if recent.count == window { break }
        }
        return resolve(recent: recent, home: home)
    }
}
