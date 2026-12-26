//
//  CNOnDeviceGateTests.swift
//  financeTests · v7 中国内地版 · 内地店面不调手机上的 Apple 模型（所有者选的：内地掌柜只走千问）
//
//  钉的是：店面是内地（测试覆盖）时，在 `finance/Services/` 外面拦住 FoundationModels 的几道闸都关着：
//  ① `KeeperConversation` 默认的 `onDeviceReady`；② `KeeperEngine` 默认的就绪判据；③ 设置里同意卡（`SettingsConsentToggle.showCard`）的默认参数；
//  ④ 告示的 AI 题（`BulletinAI.isAvailable` / `phrase`）；⑤ 刷卡定店（`WalletShopPicker.live` 的 `deviceReady`）；⑥ `LedgerIntentError.onDeviceAIOffInRegion` 的中英原句。
//  非内地的一面只钉「跟 `AIReadiness` 走」（真模型就绪不就绪取决于测试机，不钉死）。
//  ⚠️ 两个 App Intent（`LogSentenceIntent` / `SmartLedgerImageIntent`）的 `perform` 要真的 Intent 宿主，这里不跑；它们的闸就是 `KeeperRegion.onDeviceModelAllowed`（`CNRegionTests` 钉着）。
//  跑法：`bash scripts/v7/test.sh financeTests/CNOnDeviceGateTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct CNOnDeviceGateTests {

    private func mainland() { KeeperRegionStore.setTestOverride(storefront: "CHN", server: nil) }
    private func abroad() { KeeperRegionStore.setTestOverride(storefront: "GBR", server: nil) }

    // MARK: - 会话与引擎

    @Test func theConversationDefaultOnDeviceReadyFollowsTheGate() {
        defer { KeeperRegionStore.clearTestOverride() }
        let conversation = KeeperConversation(chat: KeeperChat(), services: AssistantServices(help: AssistantHelpIndex.bundled),
                                              transport: ScriptedAssistantTransport([]))
        mainland()
        #expect(conversation.onDeviceReady() == false)
        abroad()
        #expect(conversation.onDeviceReady() == AIReadiness.current.isReady)
    }

    @Test func theEngineDefaultReadinessFollowsTheGate() {
        defer { KeeperRegionStore.clearTestOverride() }
        let engine = KeeperEngine(model: RulesOnlyKeeperModel())
        mainland()
        #expect(engine.isAvailable == false)
        abroad()
        #expect(engine.isAvailable == AIReadiness.current.isReady)
    }

    // MARK: - 设置里的同意卡

    @Test func theSettingsConsentCardDefaultsToTheGate() throws {
        defer { KeeperRegionStore.clearTestOverride() }
        mainland()
        let chat = KeeperChat()
        SettingsConsentToggle.showCard(router: AppRouter(channel: .street), chat: chat)
        let card = try #require(chat.turns.last?.consentCard)
        #expect(card.onDeviceReady == false, "内地：卡上「先不用」那一行落「掌柜先歇着」")
        #expect(card.region == KeeperRegion.cn)

        abroad()
        let other = KeeperChat()
        SettingsConsentToggle.showCard(router: AppRouter(channel: .street), chat: other)
        let abroadCard = try #require(other.turns.last?.consentCard)
        #expect(abroadCard.onDeviceReady == AIReadiness.current.isReady)
        #expect(abroadCard.region == KeeperRegion.us)
    }

    // MARK: - 告示的 AI 题

    @Test func theBulletinAITaskStaysOffInMainland() async {
        defer { KeeperRegionStore.clearTestOverride() }
        mainland()
        #expect(BulletinAI.isAvailable() == false, "`BulletinEngine.aiTask` 在这里为 false 时直接返回 nil：题和理由都不出")
        let phrased = await BulletinAI.phrase(BulletinAIFacts(placelessCount: 3), "zh-Hans")
        #expect(phrased == nil)
        let english = await BulletinAI.phrase(BulletinAIFacts(placelessCount: 3), "en")
        #expect(english == nil)
        abroad()
        #expect(BulletinAI.isAvailable() == (AIReadiness.current == .ready))
    }

    // MARK: - 刷卡定店

    @Test func theWalletShopPickerDoesNotAskThePhoneInMainland() throws {
        defer { KeeperRegionStore.clearTestOverride() }
        let container = try SharedModelContainer.makeInMemoryContainer()
        let picker = WalletShopPicker.live(context: ModelContext(container))
        mainland()
        #expect(picker.deviceReady() == false)
        abroad()
        #expect(picker.deviceReady() == (AIReadiness.current == .ready))
    }

    // MARK: - 快捷指令里的那一句

    @Test func theMainlandIntentErrorReadsInBothLanguages() {
        let saved = AppLanguage.testOverride
        defer { AppLanguage.testOverride = saved }
        AppLanguage.testOverride = "zh-Hans"
        #expect(LedgerIntentError.onDeviceAIOffInRegion.localizedMessage == "App Store 账户在中国内地时，Smart Tally 不用手机上的 AI，这次没用上 AI。")
        AppLanguage.testOverride = "en"
        #expect(LedgerIntentError.onDeviceAIOffInRegion.localizedMessage
                == "With an App Store account in mainland China, Smart Tally doesn't use the phone's AI, so AI wasn't used this time.")
    }

    @Test func theMainlandIntentErrorDoesNotPointAtAFalseWayOut() {
        // 两个上屏面（截图记账确认框首行 / 一句话记账的错误横幅）都不该劝人去系统设置、也不该说「手动记」（见 `LedgerIntentError` 里那条注释）。
        let saved = AppLanguage.testOverride
        defer { AppLanguage.testOverride = saved }
        for lang in ["zh-Hans", "en"] {
            AppLanguage.testOverride = lang
            let text = LedgerIntentError.onDeviceAIOffInRegion.localizedMessage.lowercased()
            for word in ["设置", "手动", "settings", "by hand", "manual", "try again", "稍后"] where text.contains(word) {
                Issue.record("不该出现：\(word)（\(lang)）")
            }
        }
    }
}
