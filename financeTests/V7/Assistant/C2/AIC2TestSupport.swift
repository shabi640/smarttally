//
//  AIC2TestSupport.swift
//  financeTests · v7 AI 接口批 · 单元 C2 的测试夹具
//
//  站在 C1 的 `AIC1World` 上（内存库 + 稿图数据集 + 自己那一套服务 + 可推的钟）；多一份「整本账 + 设置」的快照：
//  C1 那份（小票整行、回执、章、保修件、规则、店、电力）+ 日结单 + 七项设置 + 联网同意。没按之前、按了「算了」、每一种拒绝之后都比它。
//  设置是 App Group 里的全局值：改设置的用例用 `AIC2Settings.keep` 包起来，跑完放回原样。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
extension AIC1World {

    /// 整本账 + 设置的样子。
    func fullDigest() -> String {
        let closes = ((try? context.fetch(FetchDescriptor<DayClose>())) ?? []).map { "\($0.dayKey)|\($0.receiptCount)|\($0.isLate)" }.sorted()
        let settings = [
            "closeReminder=\(StreetSettings.closeReminderOn)", "board=\(StreetSettings.boardWeeklyRefreshOn)",
            "sound=\(StreetSettings.soundOn)", "location=\(StreetSettings.locationOnReceipts)", "late=\(StreetSettings.lateEntryStamps)",
            "billingDay=\(StreetSettings.billingDay)", "home=\(StreetSettings.homeCurrency)", "consent=\(AssistantConsentStore.current.rawValue)",
        ]
        let powerAll = ((try? context.fetch(FetchDescriptor<PowerPlan>())) ?? []).map {
            "\($0.periodKey)|\($0.amount)|\(String(describing: $0.removedAt))"
        }.sorted()
        return [ledgerDigest(), closes.joined(separator: "\n"), settings.joined(separator: "\n"), powerAll.joined(separator: "\n")]
            .joined(separator: "\n####\n")
    }

    /// 测试里新记一张（指定店、商户、金额；日子 = 现在）。
    func receipt(_ merchant: String, shop: String = "Coffee", amount: Double = 6.5, daysAgo: Int = 0) throws -> Transaction {
        let s = try #require(ShopNaming.resolve(shop, context: context))
        let date = StreetClock.calendar.date(byAdding: .day, value: -daysAgo, to: clock.now) ?? clock.now
        let payment = try ReceiptWriter.pay(ReceiptDraft(shopID: s.id, merchant: merchant, amount: amount, currencyCode: "GBP",
                                                         date: date, source: ReceiptSource.manual),
                                            shop: s, learn: false, context: context, now: clock.now)
        return try #require(transaction(payment.receiptID))
    }

    /// 跑一个立刻返回的调用（出错、dry_run、用手动弹层办的）。
    func call(_ tool: any AssistantTool, _ input: AssistantJSON, said: String = "", turn: KeeperChatTurn? = nil) async -> AssistantToolResult {
        await tool.call(input, ctx(said, turn: turn))
    }
}

/// 设置的存取（App Group 里的全局值）：跑完放回原样。
@MainActor
enum AIC2Settings {
    static func keep(_ body: () async throws -> Void) async rethrows {
        let saved = (StreetSettings.closeReminderOn, StreetSettings.boardWeeklyRefreshOn, StreetSettings.soundOn,
                     StreetSettings.locationOnReceipts, StreetSettings.lateEntryStamps, StreetSettings.billingDay,
                     StreetSettings.homeCurrency, AssistantConsentStore.current)
        let notify = AssistantSettingSheets.requestNotifications
        AssistantSettingSheets.requestNotifications = { false }
        AssistantSettingSheets.reset()
        AssistantPrefill.reset()
        defer {
            StreetSettings.closeReminderOn = saved.0
            StreetSettings.boardWeeklyRefreshOn = saved.1
            StreetSettings.soundOn = saved.2
            StreetSettings.locationOnReceipts = saved.3
            StreetSettings.lateEntryStamps = saved.4
            StreetSettings.billingDay = saved.5
            StreetSettings.homeCurrency = saved.6
            if saved.7 == .undecided { AssistantConsentStore.reset() } else { AssistantConsentStore.set(saved.7, now: MockupFixture.now) }
            AssistantSettingSheets.requestNotifications = notify
            AssistantSettingSheets.reset()
            AssistantPrefill.reset()
        }
        try await body()
    }
}
