//
//  OCRConsentCardRevTests.swift
//  financeTests · 下一版 · 截图记账交给掌柜 AI 读 · 同意卡的版本（`AssistantConsentStore.cardRev`，键 `v7.assistantConsentCardRev`）和「要不要再摆」的判法
//
//  钉的是：① 没有这个键 = 1，存的不是整数 / 小于 1 也读成 1；记 ≥ 2 才存，记 ≤ 1 删键（非升级用户的存储里一个新键都没有）；② `reset()` 一起清、
//  `set(.undecided)` 走 `reset()` 所以也清；`set(.granted)` / `set(.declined)`（含设置里拨到关）、`setRegion` 不动版本；③ 不在 `StreetSettings.Key.all` 里（不随备份走）；
//  ④ `latestCardRev` = 2；⑤ `repromptDue` 五个条件一个一个钉（同意 / 订着 / 同意的区是美国 / 显示用的区是美国 / 版本 < 2）；⑥ 稿图屏 238 登记了、摆出来的就是再摆那张卡。
//  碰全局的（`AssistantConsentStore` 的键、测试覆盖）都在 `.v7Serial` 里，开头清、`defer` 里恢复（同 `CNRegionTests`）。
//  跑法：`bash scripts/v7/test.sh financeTests/OCRConsentCardRevTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct OCRConsentCardRevTests {

    private func clean() {
        KeeperRegionStore.clearTestOverride()
        AssistantConsentStore.reset()
    }

    private func rawStored(_ key: String) -> Any? { AssistantConsentStore.defaults.object(forKey: key) }

    // MARK: - ① 读写

    @Test func noKeyMeansVersionOneAndNoKeyIsWrittenByAnythingButTheRecordingCall() {
        defer { clean() }
        clean()
        #expect(AssistantConsentStore.cardRev == 1)
        #expect(rawStored(AssistantConsentStore.cardRevKey) == nil)
        #expect(AssistantConsentStore.cardRevKey == "v7.assistantConsentCardRev")
        #expect(AssistantConsentStore.latestCardRev == 2)
        // 同意 / 区 / 不同意 都不写版本这个键
        AssistantConsentStore.setRegion(.us)
        AssistantConsentStore.setRegion(.cn)
        AssistantConsentStore.set(.granted, now: MockupFixture.now)
        AssistantConsentStore.set(.declined, now: MockupFixture.now)
        #expect(rawStored(AssistantConsentStore.cardRevKey) == nil)
        #expect(AssistantConsentStore.cardRev == 1)
    }

    @Test func recordingTwoStoresItAndOneOrLessRemovesTheKey() {
        defer { clean() }
        clean()
        AssistantConsentStore.setCardRev(2)
        #expect(rawStored(AssistantConsentStore.cardRevKey) as? Int == 2)
        #expect(AssistantConsentStore.cardRev == 2)
        AssistantConsentStore.setCardRev(1)
        #expect(rawStored(AssistantConsentStore.cardRevKey) == nil, "记 1 = 删键（没有键就是 1）")
        #expect(AssistantConsentStore.cardRev == 1)
        AssistantConsentStore.setCardRev(3)
        #expect(AssistantConsentStore.cardRev == 3)
        AssistantConsentStore.setCardRev(0)
        #expect(rawStored(AssistantConsentStore.cardRevKey) == nil)
        AssistantConsentStore.setCardRev(2)
        AssistantConsentStore.setCardRev(-5)
        #expect(rawStored(AssistantConsentStore.cardRevKey) == nil)
        #expect(AssistantConsentStore.cardRev == 1)
    }

    @Test func anythingThatIsNotAPositiveIntegerReadsAsOne() {
        defer { clean() }
        clean()
        AssistantConsentStore.defaults.set("2", forKey: AssistantConsentStore.cardRevKey)
        #expect(AssistantConsentStore.cardRev == 1, "存成字符串的不算")
        AssistantConsentStore.defaults.set(0, forKey: AssistantConsentStore.cardRevKey)
        #expect(AssistantConsentStore.cardRev == 1)
        AssistantConsentStore.defaults.set(-3, forKey: AssistantConsentStore.cardRevKey)
        #expect(AssistantConsentStore.cardRev == 1)
    }

    // MARK: - ② reset / 同意的答复

    @Test func resetClearsTheVersionAndSettingBackToUndecidedDoesToo() {
        defer { clean() }
        clean()
        AssistantConsentStore.setCardRev(2)
        AssistantConsentStore.reset()
        #expect(rawStored(AssistantConsentStore.cardRevKey) == nil)
        #expect(AssistantConsentStore.cardRev == 1)
        AssistantConsentStore.setCardRev(2)
        AssistantConsentStore.set(.undecided, now: MockupFixture.now)
        #expect(rawStored(AssistantConsentStore.cardRevKey) == nil, "`set(.undecided)` 走 `reset()`")
    }

    @Test func turningTheSwitchOffOrBackOnLeavesTheVersionAlone() {
        defer { clean() }
        clean()
        AssistantConsentStore.setCardRev(2)
        AssistantConsentStore.set(.granted, now: MockupFixture.now)
        #expect(AssistantConsentStore.cardRev == 2)
        AssistantConsentStore.set(.declined, now: MockupFixture.now)       // 拨到关
        #expect(AssistantConsentStore.cardRev == 2, "拨到关不清版本")
        AssistantConsentStore.set(.granted, now: MockupFixture.now)        // 自己关掉的再打开
        #expect(AssistantConsentStore.cardRev == 2)
        AssistantConsentStore.setRegion(.us)
        #expect(AssistantConsentStore.cardRev == 2, "记区不动版本")
        // 只点过旧卡的人：关了再开，版本还是 1
        AssistantConsentStore.reset()
        AssistantConsentStore.set(.granted, now: MockupFixture.now)
        AssistantConsentStore.set(.declined, now: MockupFixture.now)
        AssistantConsentStore.set(.granted, now: MockupFixture.now)
        #expect(AssistantConsentStore.cardRev == 1)
    }

    // MARK: - ③ 不随备份走

    @Test func theKeyIsNotPartOfTheBackupKeyList() {
        #expect(!StreetSettings.Key.all.contains(AssistantConsentStore.cardRevKey))
    }

    // MARK: - ⑤ 要不要再摆

    private func due(consent: AssistantConsent = .granted, entitled: Bool = true, consentRegion: KeeperRegion = .us,
                     displayRegion: KeeperRegion = .us, cardRev: Int = 1) -> Bool {
        AssistantConsentStore.repromptDue(consent: consent, entitled: entitled, consentRegion: consentRegion,
                                          displayRegion: displayRegion, cardRev: cardRev)
    }

    @Test func repromptNeedsAllFiveConditions() {
        #expect(due(), "同意 + 订着 + 同意的区是美国 + 显示的区是美国 + 版本 1 ⇒ 摆")
        #expect(!due(consent: .undecided), "没问过：走第一次摆的那一支，不是再摆")
        #expect(!due(consent: .declined))
        #expect(!due(entitled: false), "同意了但没订：不摆")
        #expect(!due(consentRegion: .cn), "同意的是内地那张卡：不摆")
        #expect(!due(displayRegion: .cn), "显示用的是内地：摆出来会是内地卡，没有新那一行，不摆")
        #expect(!due(cardRev: 2))
        #expect(!due(cardRev: 3))
        #expect(!due(cardRev: AssistantConsentStore.latestCardRev))
    }

    // MARK: - ⑥ 稿图屏 238

    @Test func screen238IsRegisteredOnceAndShowsTheRepromptCard() throws {
        KeeperChat.shared.reset()
        KeeperRegionStore.clearTestOverride()
        defer { KeeperChat.shared.reset(); KeeperRegionStore.clearTestOverride() }
        let ids = MockupScreenRegistry.all().map(\.id)
        #expect(ids.contains("238-chat-reconsent"))
        #expect(Set(ids).count == ids.count, "稿图屏的 id 有重复")
        let w = try F5World()
        KeeperChat.shared.reset()                    // F5World 自己有一份会话流，这里要的是全局那一份
        let router = AppRouter()
        #expect(MockupScreenRegistry.run(id: "238-chat-reconsent", router: router, context: w.context,
                                         screens: MockupScreenRegistry.all(), allowed: true))
        let turns = KeeperChat.shared.turns
        #expect(turns.count == 1)
        guard let turn = turns.first else { return }
        #expect(turn.said.isEmpty, "同 88：不画「你的一句」")
        #expect(turn.blocks.count == 1)
        guard case .consent(let card)? = turn.blocks.first else {
            Issue.record("238 的块应该是一张同意卡")
            return
        }
        #expect(card.reprompt == true)
        #expect(card.region == KeeperRegion.us)
        #expect(card.decision == nil)
        #expect(card.heldUtterance != nil, "押着一句话")
        for lang in ["zh-Hans", "en"] {
            #expect(KeeperConsentCardText.tag(card, lang: lang) == AssistantConsentCopy.tag(reprompt: true, lang))
            let rows = KeeperConsentCardText.lines(card, lang: lang)
            #expect(rows[0].lines.count == 6)
        }
    }
}
