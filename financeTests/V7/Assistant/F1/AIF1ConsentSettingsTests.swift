//
//  AIF1ConsentSettingsTests.swift
//  financeTests · v7 AI 接口批 · 单元 F1 —— 掌柜联网的设置开关、同意卡定稿的字、关于页按两种情况的两句
//
//  · 开关 ⇄ `AssistantConsentStore` 两个方向一致：开 = granted、关 = declined；改完发 `settingsChanged(key: v7.assistantConsent)`；
//    关掉之后下一句的大脑就按「不同意」走（`AssistantBrainPolicy` 现读存储，RULINGS A4 / 苹果条款 5.1.1(ii)）。
//  · 同意卡按设备分两句（RULINGS E1）：标题、「先不用」那一行；点名 Anthropic、写明查到的小票也会发（RULINGS A7）。
//  · 关于页（72）两句：没同意 = 稿图那两句改「掌柜没联网」；同意了 = 点名 Anthropic 的 Claude、设置里能关、不再说「不上传」。
//  全部 `.v7Serial`（StreetSettings / StreetEvents 是进程级全局）；每条自己 `AssistantConsentStore.reset()` 收尾。
//  2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名 —— 上面「点名 Anthropic」说的是改之前；
//  现在设置小字写「掌柜 AI」、同意卡说「第三方服务」不点名，关于页那句仍点名并说清「掌柜 AI」是美国 Anthropic 公司的 Claude（守卫见 `HVVendorNameTests`）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIF1ConsentSettingsTests {

    /// 英文文案一律直引号（UI-SPEC §12.1；`ST.straightQuotes`）。
    private static let curly: Set<Character> = ["\u{201C}", "\u{201D}", "\u{2018}", "\u{2019}"]
    private func hasCurly(_ s: String) -> Bool { s.contains { Self.curly.contains($0) } }

    // MARK: - 开关 ⇄ 存储

    @Test func toggleAndStoreAgreeBothWays() throws {
        let container = try SharedModelContainer.makeInMemoryContainer()
        let ctx = ModelContext(container)
        AssistantConsentStore.reset()
        StreetEvents.reset()
        defer { AssistantConsentStore.reset(); StreetEvents.reset() }
        var keys: [String] = []
        StreetEvents.on { e, _ in if case .settingsChanged(let key) = e { keys.append(key) } }
        let t0 = MockupFixture.now

        // 没问过：开关显示关
        #expect(SettingsConsentToggle.isOn == false)

        // 开 = granted，记下时刻，发一次 settingsChanged
        #expect(SettingsConsentToggle.set(true, context: ctx, now: t0))
        #expect(AssistantConsentStore.current == .granted)
        #expect(AssistantConsentStore.decidedAt == t0)
        #expect(SettingsConsentToggle.isOn)
        #expect(keys == [AssistantConsentStore.consentKey])

        // 值没变：不写、不发
        #expect(SettingsConsentToggle.set(true, context: ctx, now: t0.addingTimeInterval(5)) == false)
        #expect(AssistantConsentStore.decidedAt == t0)
        #expect(keys.count == 1)

        // 关 = declined（撤回）
        let t1 = t0.addingTimeInterval(60)
        #expect(SettingsConsentToggle.set(false, context: ctx, now: t1))
        #expect(AssistantConsentStore.current == .declined)
        #expect(AssistantConsentStore.decidedAt == t1)
        #expect(SettingsConsentToggle.isOn == false)
        #expect(keys == [AssistantConsentStore.consentKey, AssistantConsentStore.consentKey])

        // 反方向：同意卡（或别处）写了存储，开关跟着变
        AssistantConsentStore.set(.granted, now: t1)
        #expect(SettingsConsentToggle.isOn)
        AssistantConsentStore.set(.declined, now: t1)
        #expect(SettingsConsentToggle.isOn == false)
        AssistantConsentStore.reset()
        #expect(SettingsConsentToggle.isOn == false)

        // 没问过的时候在设置里「关」：也算答过（不再摆同意卡）
        #expect(SettingsConsentToggle.set(false, context: ctx, now: t1))
        #expect(AssistantConsentStore.current == .declined)
    }

    @Test func turningItOffSendsTheNextSentenceToTheDevice() throws {
        let container = try SharedModelContainer.makeInMemoryContainer()
        let ctx = ModelContext(container)
        AssistantConsentStore.reset()
        StreetEvents.reset()
        defer { AssistantConsentStore.reset(); StreetEvents.reset() }
        let now = MockupFixture.now

        SettingsConsentToggle.set(true, context: ctx, now: now)
        #expect(AssistantBrainPolicy.brain(consent: AssistantConsentStore.current, onDeviceReady: true) == .cloud)
        #expect(AssistantBrainPolicy.brain(consent: AssistantConsentStore.current, onDeviceReady: false) == .cloud)

        SettingsConsentToggle.set(false, context: ctx, now: now)
        #expect(AssistantBrainPolicy.brain(consent: AssistantConsentStore.current, onDeviceReady: true) == .onDevice)
        #expect(AssistantBrainPolicy.brain(consent: AssistantConsentStore.current, onDeviceReady: false) == .rulesOnly)
    }

    // MARK: - 设置那一行的字

    @Test func settingsRowSaysWhatGoesWhere() {
        #expect(SettingsCopy.consentLabel(lang: "zh-Hans") == "掌柜联网")
        #expect(SettingsCopy.consentLabel(lang: "en") == "Keeper online")
        // 第三轮 S4：小字按新稿 145 的五种状态各一句（`SubscriptionConsentCopy`）；开着那一句照旧写明发什么、发给谁、随时能关。
        let never = SubscriptionFixture.never.snapshot
        let zh = SubscriptionConsentCopy.small(.online, snapshot: never, lang: "zh-Hans")
        // 第四轮 W7（总控照 RULINGS H3-85 推的同类）：「查到的小票」→「查到的账」。
        #expect(zh == "开着 · 你说的话和查到的账发给掌柜 AI · 随时能关")
        #expect(SubscriptionConsentCopy.small(.switchedOff, snapshot: never, lang: "zh-Hans").hasPrefix("关着"))
        let en = SubscriptionConsentCopy.small(.online, snapshot: never, lang: "en")
        #expect(en.contains("go to Keeper AI"))
        #expect(SubscriptionConsentCopy.small(.switchedOff, snapshot: never, lang: "en").hasPrefix("Off"))
        #expect(hasCurly(en) == false)
    }

    // MARK: - 同意卡（88，RULINGS E1 / A7）

    @Test func consentCardSplitsByDevice() {
        #expect(AssistantConsentCopy.title(onDeviceReady: false, "zh-Hans") == "掌柜要联网才听得懂")   // 稿图原句
        #expect(AssistantConsentCopy.title(onDeviceReady: true, "zh-Hans") == "掌柜联网能听懂更多")
        #expect(AssistantConsentCopy.title(onDeviceReady: false, "en") == "The Keeper goes online to understand you")   // i18n-en-4.js 原句
        #expect(AssistantConsentCopy.title(onDeviceReady: true, "en") != AssistantConsentCopy.title(onDeviceReady: false, "en"))
        // 不带设备的那个写法 = 稿图原句（A3 的单测在用）
        #expect(AssistantConsentCopy.title("zh-Hans") == AssistantConsentCopy.title(onDeviceReady: false, "zh-Hans"))

        #expect(AssistantConsentCopy.declineMeans(onDeviceReady: true, "zh-Hans").value
                == "先用手机自带的 Apple 智能，能办的少一些；点招牌手记、搜索、账本照常")
        #expect(AssistantConsentCopy.declineMeans(onDeviceReady: false, "zh-Hans").value
                == "掌柜先歇着；点招牌手记、搜索、账本照常")
        #expect(AssistantConsentCopy.declineMeans(onDeviceReady: true, "en").value.contains("Apple Intelligence"))
        #expect(AssistantConsentCopy.declineMeans(onDeviceReady: false, "en").value.contains("Apple Intelligence") == false)

        // 卡上的标题跟着卡的设备走（A3 视图只取不改）
        #expect(KeeperConsentCardText.title(KeeperConsentCardModel(onDeviceReady: true), lang: "zh-Hans") == "掌柜联网能听懂更多")
        #expect(KeeperConsentCardText.title(KeeperConsentCardModel(onDeviceReady: false), lang: "zh-Hans") == "掌柜要联网才听得懂")
    }

    @Test func consentCardSaysThirdPartyNamesNoVendorAndTheReceipts() {
        #expect(AssistantConsentCopy.said("zh-Hans").contains("掌柜 AI（第三方服务）"))
        #expect(AssistantConsentCopy.said("en").contains("Keeper AI (a third-party service)"))
        #expect(AssistantConsentCopy.sentTo("zh-Hans").value.contains("掌柜 AI"))   // R8A：「发到哪」也写明收的一方（2026-11-18 起写「掌柜 AI」、不点名）
        #expect(AssistantConsentCopy.sentTo("en").value.contains("Keeper AI"))
        let sent = AssistantConsentCopy.sent("zh-Hans").value
        // 第四轮 W7：RULINGS H3-85 按类别写全（改了 F10-77）。R7A（2026-11-17）：分成四小行，类别一个没少。
        #expect(sent.contains("掌柜查到的账：小票（商家、金额、日期、备注、地点名、付款卡名）、欠条和上面的人名、固定账单、进账、存钱目标、保修的物品、规则、改动记录、设置；用到的几个数"))
        #expect(sent.hasPrefix("你说的话：这一句，连同这段对话前面几轮（你说的和掌柜答的）\n"))
        #expect(sent.contains("商户名单") == false, "抽取那条路不发商户名单，卡上不写")
        // RULINGS F2-8：地点名、付款卡名会发 ⇒「不会发」去掉稿图的「位置」（稿图 88 之后由设计同步）
        #expect(AssistantConsentCopy.notSent("zh-Hans").value == "整本账 · 备份 · 小票照片")
        #expect(AssistantConsentCopy.notSent("en").value == "the whole ledger · backups · photos")
        // 英文：直引号、叫法照 §12（Keeper / sign / ledger）
        for lang in ["en"] {
            for s in [AssistantConsentCopy.tag(lang), AssistantConsentCopy.title(onDeviceReady: true, lang),
                      AssistantConsentCopy.title(onDeviceReady: false, lang), AssistantConsentCopy.said(lang),
                      AssistantConsentCopy.sent(lang).value, AssistantConsentCopy.notSent(lang).value,
                      AssistantConsentCopy.keptFor(lang).value, AssistantConsentCopy.canBeWrong(lang).value,   // R7A：新加的几样
                      AssistantConsentCopy.sentTo(lang).label, AssistantConsentCopy.sentTo(lang).value,         // R8A：「发到哪」
                      AssistantConsentCopy.privacyPolicy(lang).label, AssistantConsentCopy.privacyPolicy(lang).lead,
                      AssistantConsentCopy.privacyPolicy(lang).link,
                      AssistantConsentCopy.declineMeans(onDeviceReady: true, lang).value,
                      AssistantConsentCopy.declineMeans(onDeviceReady: false, lang).value] {
                #expect(hasCurly(s) == false)
            }
        }
    }

    // MARK: - 关于页（72）：两种情况写在同一句里（新稿 383eaeea，第三轮 S4）

    @Test func aboutLinesCoverBothCases() {
        // 别处照实说话的判据（`get_settings` 的 `keeper_online` 等）：只有 granted 而且订阅着算联网
        #expect(AssistantBrainPolicy.cloudAllowed(consent: .granted, entitled: true))
        #expect(AssistantBrainPolicy.cloudAllowed(consent: .granted, entitled: false) == false)
        #expect(AssistantBrainPolicy.cloudAllowed(consent: .declined, entitled: true) == false)
        #expect(AssistantBrainPolicy.cloudAllowed(consent: .undecided, entitled: true) == false)

        #expect(AboutPrivacyCopy.strip(lang: "zh-Hans") == "账都在你手机里")
        #expect(AboutPrivacyCopy.strip(lang: "en") == "Your books stay on your phone")
        let zh = AboutPrivacyCopy.keeperLine(lang: "zh-Hans")
        #expect(zh.text == "账都在你手机里，备份你自己导；删了 App 账就没了，所以先导出。掌柜没联网：用手机自带的，不上传任何一张小票。掌柜联网了：你说的话和它查到的账发给掌柜 AI 去读，掌柜 AI 用的是美国 Anthropic 公司的 Claude；整本账、备份、小票照片不发。")   // 第四轮 W7：「查到的小票」→「查到的账」；2026-11-18：点名「美国 Anthropic 公司的 Claude」
        #expect(zh.bold == ["掌柜没联网", "掌柜联网了"])
        // RULINGS F2-8：「位置只存本地」去掉
        #expect(zh.text.contains("位置只存本地") == false)
        let en = AboutPrivacyCopy.keeperLine(lang: "en")
        #expect(en.text.contains("go to Keeper AI, which runs on Claude by Anthropic in the US"))
        #expect(en.text.contains("Locations stay local") == false)
        for s in [en.text, AboutPrivacyCopy.strip(lang: "en")] {
            #expect(hasCurly(s) == false)
        }
    }
}
