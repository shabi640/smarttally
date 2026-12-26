//
//  W15SubscriptionHeaderTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W15（RULINGS H4-105 第 1 步）：上下文头里 App 自己的订阅那两格
//
//  能联网的四档各出两格（`app_sub` + 会续的 `app_sub_renews` / 到那天为止的 `app_sub_ends`）；别的四档、拿不到快照 ⇒ 不出；
//  日子拿不到 ⇒ 只出第一格。快照用现成的夹具（`SubscriptionFixtures`，稿图的日子：下次扣款 / 这一期到 12.01、宽限到 12.17）。
//  另有一条经会话走：`KeeperConversation.subscriptionReader` 给的快照进了真的那一发请求的头。⛔ 不连网、不跑真模型、不问 StoreKit。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W15SubscriptionHeaderTests {

    private func seeded() throws -> ModelContext {
        MockupFixture.apply(settings: ())
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: "zh-Hans")
        return context
    }

    private func header(_ snapshot: SubscriptionSnapshot?) throws -> AssistantJSON {
        let context = try seeded()
        let services = AssistantServices(presenter: AssistantPresenter(), previews: AssistantPreviewStore(), handles: AssistantHandleStore(),
                                         help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        let ctx = AssistantToolContext(modelContext: context, now: MockupFixture.now, lang: "zh-Hans", services: services)
        return AssistantContextHeader.make(ctx: ctx, lastReceiptID: nil, subscription: snapshot)
    }

    /// 头里以 `app_sub` 打头的那几格（原样）。
    private func subFields(_ h: AssistantJSON) -> [String: String] {
        var out: [String: String] = [:]
        for key in h.keys where key.hasPrefix("app_sub") { out[key] = h[key]?.stringValue ?? "<不是串>" }
        return out
    }

    // MARK: 能联网的四档

    @Test func freeTrialRenewsOnTheFirstChargeDay() throws {
        let h = try header(SubscriptionFixtures.snapshot(.trial))
        #expect(subFields(h) == ["app_sub": "free_trial", "app_sub_renews": "2026-12-01"])
    }

    @Test func activeRenewsOnTheNextChargeDay() throws {
        let h = try header(SubscriptionFixtures.snapshot(.active))
        #expect(subFields(h) == ["app_sub": "active", "app_sub_renews": "2026-12-01"])
    }

    /// 优惠码的优惠价期间也是「订阅中」（`active`），日子照样是下次扣款日。
    @Test func activeOnAPromoStillRenews() throws {
        let h = try header(SubscriptionFixtures.snapshot(.promo))
        #expect(subFields(h) == ["app_sub": "active", "app_sub_renews": "2026-12-01"])
    }

    @Test func cancelledEndsWhenThisPeriodEnds() throws {
        let h = try header(SubscriptionFixtures.snapshot(.cancelled))
        #expect(subFields(h) == ["app_sub": "cancelled", "app_sub_ends": "2026-12-01"])
    }

    @Test func gracePeriodEndsWhenTheGraceEnds() throws {
        let h = try header(SubscriptionFixtures.snapshot(.grace))
        #expect(subFields(h) == ["app_sub": "payment_failed", "app_sub_ends": "2026-12-17"])
    }

    /// 日子与订阅规则回话、设置页那一行取的是同一个字段：下次扣款日 / 这一期结束 / 宽限到哪天。
    @Test func theDayIsTheSameFieldTheRulesAndSettingsPrint() throws {
        var s = SubscriptionFixtures.snapshot(.active)
        s.nextCharge?.date = SubscriptionFixtures.day(2027, 1, 5)
        #expect(subFields(try header(s))["app_sub_renews"] == "2027-01-05")
        var c = SubscriptionFixtures.snapshot(.cancelled)
        c.period?.end = SubscriptionFixtures.day(2027, 2, 3)
        #expect(subFields(try header(c))["app_sub_ends"] == "2027-02-03")
        var g = SubscriptionFixtures.snapshot(.grace)
        g.graceUntil = SubscriptionFixtures.day(2026, 12, 9)
        #expect(subFields(try header(g))["app_sub_ends"] == "2026-12-09")
    }

    // MARK: 不出的

    @Test func theOtherFourStatesAddNothing() throws {
        for fixture in [SubscriptionFixture.never, .offline, .retry, .expired, .revoked] {
            let s = SubscriptionFixtures.snapshot(fixture)
            #expect(s.cloudEntitled == false, "前提：\(fixture.rawValue) 不能联网")
            #expect(subFields(try header(s)).isEmpty, "\(fixture.rawValue) 不该出订阅的格")
        }
    }

    @Test func noSnapshotAddsNothing() throws {
        let h = try header(nil)
        #expect(subFields(h).isEmpty)
        #expect(h["now"] != nil, "前提：别的格照出")
    }

    /// 日子拿不到：只出第一格。
    @Test func aMissingDayLeavesOnlyTheState() throws {
        var t = SubscriptionFixtures.snapshot(.trial)
        t.nextCharge = nil
        t.period = nil
        #expect(subFields(try header(t)) == ["app_sub": "free_trial"])
        var g = SubscriptionFixtures.snapshot(.grace)
        g.graceUntil = nil
        #expect(subFields(try header(g)) == ["app_sub": "payment_failed"])
    }

    /// 只有能联网的四档有取值，和 `cloudEntitled` 一一对上。
    @Test func onlyTheCloudEntitledStatesHaveAValue() {
        for state in SubscriptionState.allCases {
            #expect((AssistantSubscriptionHeader.value(state) != nil) == state.cloudEntitled, "\(state.rawValue)")
        }
    }

    // MARK: 经会话走

    /// 会话的 `subscriptionReader` 给的快照进了工具循环真的那一发请求：开场消息第一块（上下文头）里有那两格。
    @Test func theConversationPassesItsSnapshotIntoTheRequestHeader() async throws {
        let w = try F5World(consent: .granted, steps: [ScriptedAssistantTransport.text("好。")], cloud: F5SpyModel())
        w.conversation.entitledReader = { true }
        w.conversation.subscriptionReader = { SubscriptionFixtures.snapshot(.cancelled) }
        await w.say("我上周在哪花了钱？")
        let message = w.transport.requests.first?.messages.last
        let texts = w7Texts(message)
        let headerText = try #require(texts.first)
        let sent = try AssistantJSON.parse(headerText)
        #expect(subFields(sent) == ["app_sub": "cancelled", "app_sub_ends": "2026-12-01"])
    }

    /// 会话拿不到快照：请求的头里不出。
    @Test func theConversationWithoutASnapshotSendsNoSubscriptionFields() async throws {
        let w = try F5World(consent: .granted, steps: [ScriptedAssistantTransport.text("好。")], cloud: F5SpyModel())
        w.conversation.entitledReader = { true }
        w.conversation.subscriptionReader = { nil }
        await w.say("我上周在哪花了钱？")
        let message = w.transport.requests.first?.messages.last
        let texts = w7Texts(message)
        let headerText = try #require(texts.first)
        let sent = try AssistantJSON.parse(headerText)
        #expect(subFields(sent).isEmpty)
        #expect(sent["now"] != nil)
    }
}
