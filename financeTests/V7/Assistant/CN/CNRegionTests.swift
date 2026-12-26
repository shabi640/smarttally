//
//  CNRegionTests.swift
//  financeTests · v7 中国内地版 · 区（`KeeperRegion`）、存着的店面与服务器那一区（`KeeperRegionStore`）、同意的区（`AssistantConsentStore`）、备案那一小句
//
//  钉的是：① `fromServer` 对回包那一格的七种读法；② `isMainland` 只认恰好 "CHN"；③ `current` 的先后（测试覆盖里服务器压过店面，都没有 = us）与
//  `onDeviceModelAllowed` 只看店面；④ 存储「只在内地才存」—— 非内地走一遍所有写入口之后三个键一个都不在，cn 写进去才在，`nil` 店面不动、`reset` 清；
//  ⑤ 同意的区：没有键 = us、`reset()` 连区一起清、答「先不用」（`set(.declined)`）不动区；⑥ DEBUG 调试覆盖的解析；⑦ 备案那一小句。
//  碰全局的（测试覆盖、`KeeperRegionStore` / `AssistantConsentStore` 的键）都在 `.v7Serial` 里，开头清、`defer` 里恢复。
//  跑法：`bash scripts/v7/test.sh financeTests/CNRegionTests`
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct CNRegionTests {

    /// 清干净三个键与测试覆盖（用例开头调；`defer` 里再调一次）。
    private func clean() {
        KeeperRegionStore.clearTestOverride()
        KeeperRegionStore.reset()
        AssistantConsentStore.reset()
    }

    private func rawStored(_ key: String) -> Any? { KeeperRegionStore.defaults.object(forKey: key) }

    // MARK: - ① fromServer

    @Test func fromServerReadsTheUpstreamRegionField() {
        #expect(KeeperRegion.fromServer(nil) == KeeperRegion.us)
        #expect(KeeperRegion.fromServer(AssistantJSON.null) == KeeperRegion.us)
        #expect(KeeperRegion.fromServer(AssistantJSON.string("us")) == KeeperRegion.us)
        #expect(KeeperRegion.fromServer(AssistantJSON.string("cn")) == KeeperRegion.cn)
        #expect(KeeperRegion.fromServer(AssistantJSON.string("eu")) == nil)
        #expect(KeeperRegion.fromServer(AssistantJSON.string("CN")) == nil)
        #expect(KeeperRegion.fromServer(AssistantJSON.string("Us")) == nil)
        #expect(KeeperRegion.fromServer(AssistantJSON.string("")) == nil)
        #expect(KeeperRegion.fromServer(AssistantJSON.number(1)) == nil)
        #expect(KeeperRegion.fromServer(AssistantJSON.bool(true)) == nil)
        #expect(KeeperRegion.fromServer(AssistantJSON.array([])) == nil)
        #expect(KeeperRegion.fromServer(AssistantJSON.object([:])) == nil)
    }

    @Test func fromServerOnARealBodyTreatsAMissingOrNullFieldAsUs() throws {
        // `AssistantJSON` 的下标把 JSON null 当成没有这一格 ⇒ 两种都落 us（今天线上的服务器不带这一格）。
        let missing = try AssistantJSON.parse(Data(#"{"token":"tok"}"#.utf8))
        let null = try AssistantJSON.parse(Data(#"{"token":"tok","upstream_region":null}"#.utf8))
        let cn = try AssistantJSON.parse(Data(#"{"token":"tok","upstream_region":"cn"}"#.utf8))
        #expect(KeeperRegion.fromServer(missing["upstream_region"]) == KeeperRegion.us)
        #expect(KeeperRegion.fromServer(null["upstream_region"]) == KeeperRegion.us)
        #expect(KeeperRegion.fromServer(cn["upstream_region"]) == KeeperRegion.cn)
    }

    // MARK: - ② isMainland

    @Test func onlyTheExactCodeCHNIsMainland() {
        #expect(KeeperRegion.isMainland(storefront: "CHN"))
        for other in ["chn", "CN", "GBR", "USA", "HKG", "TWN", "MAC", "", " CHN"] {
            if KeeperRegion.isMainland(storefront: other) { Issue.record("不该算内地：\(other)") }
        }
        #expect(!KeeperRegion.isMainland(storefront: nil))
    }

    // MARK: - ③ current / onDeviceModelAllowed（测试覆盖）

    @Test func currentPutsTheServerAboveTheStorefront() {
        defer { clean() }
        clean()
        KeeperRegionStore.setTestOverride(storefront: "CHN", server: nil)
        #expect(KeeperRegion.current == KeeperRegion.cn)
        KeeperRegionStore.setTestOverride(storefront: "CHN", server: .us)
        #expect(KeeperRegion.current == KeeperRegion.us)
        KeeperRegionStore.setTestOverride(storefront: "GBR", server: .cn)
        #expect(KeeperRegion.current == KeeperRegion.cn)
        KeeperRegionStore.setTestOverride(storefront: "GBR", server: nil)
        #expect(KeeperRegion.current == KeeperRegion.us)
        KeeperRegionStore.setTestOverride(storefront: nil, server: nil)
        #expect(KeeperRegion.current == KeeperRegion.us)
    }

    @Test func theOnDeviceModelOnlyLooksAtTheStorefront() {
        defer { clean() }
        clean()
        KeeperRegionStore.setTestOverride(storefront: "GBR", server: .cn)
        #expect(KeeperRegion.onDeviceModelAllowed, "服务器说 cn、店面不在内地：手机上的模型照旧许调")
        KeeperRegionStore.setTestOverride(storefront: "CHN", server: .us)
        #expect(!KeeperRegion.onDeviceModelAllowed, "店面在内地：不许，不看服务器")
        KeeperRegionStore.setTestOverride(storefront: nil, server: nil)
        #expect(KeeperRegion.onDeviceModelAllowed, "不知道店面：许")
    }

    @Test func theGateIsClosedForAMainlandStorefrontAndOtherwiseFollowsReadiness() {
        defer { clean() }
        clean()
        KeeperRegionStore.setTestOverride(storefront: "CHN", server: nil)
        #expect(!OnDeviceModelGate.ready)
        KeeperRegionStore.setTestOverride(storefront: "GBR", server: nil)
        #expect(OnDeviceModelGate.ready == AIReadiness.current.isReady)
    }

    @Test func theTestOverrideHidesTheStoredKeys() {
        defer { clean() }
        clean()
        KeeperRegionStore.noteServerRegion(.cn)
        KeeperRegionStore.noteStorefront(countryCode: "CHN", servesMainland: true)
        KeeperRegionStore.setTestOverride(storefront: nil, server: nil)
        #expect(KeeperRegion.current == KeeperRegion.us, "有覆盖时完全不读存着的两个键")
        #expect(KeeperRegion.onDeviceModelAllowed)
        KeeperRegionStore.clearTestOverride()
        #expect(KeeperRegion.current == KeeperRegion.cn, "覆盖清掉之后读存着的")
        #expect(!KeeperRegion.onDeviceModelAllowed)
    }

    // MARK: - ④ 存储：只在内地才存

    @Test func theStoredValuesDecideWhenThereIsNoOverride() {
        defer { clean() }
        clean()
        #expect(KeeperRegion.current == KeeperRegion.us)
        #expect(KeeperRegion.onDeviceModelAllowed)
        KeeperRegionStore.noteStorefront(countryCode: "CHN", servesMainland: true)
        #expect(KeeperRegion.current == KeeperRegion.cn, "店面（存着的）在内地 ⇒ cn")
        #expect(!KeeperRegion.onDeviceModelAllowed)
        KeeperRegionStore.noteServerRegion(.us)
        #expect(KeeperRegion.current == KeeperRegion.cn, "服务器说 us 只是删掉键，店面还在内地 ⇒ 仍是 cn")
        KeeperRegionStore.noteStorefront(countryCode: "GBR")
        #expect(KeeperRegion.current == KeeperRegion.us)
        #expect(KeeperRegion.onDeviceModelAllowed)
        KeeperRegionStore.noteServerRegion(.cn)
        #expect(KeeperRegion.current == KeeperRegion.cn, "存着的服务器那一区压过店面")
        #expect(KeeperRegion.onDeviceModelAllowed, "但手机上的模型只看店面")
    }

    @Test func outsideMainlandNoKeyIsEverWritten() {
        defer { clean() }
        clean()
        KeeperRegionStore.noteStorefront(countryCode: "GBR")
        KeeperRegionStore.noteStorefront(countryCode: "USA")
        KeeperRegionStore.noteServerRegion(.us)
        AssistantConsentStore.setRegion(.us)
        #expect(rawStored(KeeperRegionStore.storefrontKey) == nil)
        #expect(rawStored(KeeperRegionStore.serverRegionKey) == nil)
        #expect(rawStored(AssistantConsentStore.regionKey) == nil)
        // 同意答复本身照旧会写（和这一批无关），区那个键仍没有。
        AssistantConsentStore.set(.granted, now: MockupFixture.now)
        AssistantConsentStore.set(.declined, now: MockupFixture.now)
        #expect(rawStored(AssistantConsentStore.regionKey) == nil)
    }

    @Test func mainlandValuesAreStoredAndAnythingElseRemovesThem() {
        defer { clean() }
        clean()
        KeeperRegionStore.noteStorefront(countryCode: "CHN", servesMainland: true)
        KeeperRegionStore.noteServerRegion(.cn)
        AssistantConsentStore.setRegion(.cn)
        #expect(rawStored(KeeperRegionStore.storefrontKey) as? String == "CHN")
        #expect(rawStored(KeeperRegionStore.serverRegionKey) as? String == "cn")
        #expect(rawStored(AssistantConsentStore.regionKey) as? String == "cn")
        #expect(AssistantConsentStore.consentRegion == KeeperRegion.cn)
        // 拿到别的国家码 / 服务器说 us / 同意卡写 us ⇒ 删掉键
        KeeperRegionStore.noteStorefront(countryCode: "GBR")
        KeeperRegionStore.noteServerRegion(.us)
        AssistantConsentStore.setRegion(.us)
        #expect(rawStored(KeeperRegionStore.storefrontKey) == nil)
        #expect(rawStored(KeeperRegionStore.serverRegionKey) == nil)
        #expect(rawStored(AssistantConsentStore.regionKey) == nil)
    }

    /// 海外 App 不认内地店面（`KeeperRegion.servesMainland` = false，2026-12-16）：CHN + 默认参数 ⇒ 不存、`current` 是 us、手机模型照用；以前存过 CHN 的再记一次 CHN 会清掉。
    @Test func theOverseasAppDoesNotKnowTheMainlandStorefront() {
        defer { clean() }
        clean()
        #expect(KeeperRegion.servesMainland == false)
        KeeperRegionStore.noteStorefront(countryCode: "CHN")
        #expect(KeeperRegionStore.storedStorefront == nil)
        #expect(rawStored(KeeperRegionStore.storefrontKey) == nil)
        #expect(KeeperRegion.current == KeeperRegion.us)
        #expect(KeeperRegion.onDeviceModelAllowed)
        // 以前存过 CHN（比如旧版本写的）：再记一次 CHN 就清掉。
        KeeperRegionStore.noteStorefront(countryCode: "CHN", servesMainland: true)
        #expect(rawStored(KeeperRegionStore.storefrontKey) as? String == "CHN")
        KeeperRegionStore.noteStorefront(countryCode: "CHN")
        #expect(KeeperRegionStore.storedStorefront == nil)
        #expect(KeeperRegion.current == KeeperRegion.us && KeeperRegion.onDeviceModelAllowed)
        // 读不到店面（nil）照旧不动。
        KeeperRegionStore.noteStorefront(countryCode: "CHN", servesMainland: true)
        KeeperRegionStore.noteStorefront(countryCode: nil)
        #expect(rawStored(KeeperRegionStore.storefrontKey) as? String == "CHN")
    }

    @Test func aStorefrontThatCouldNotBeReadLeavesTheStoredOneAlone() {
        defer { clean() }
        clean()
        KeeperRegionStore.noteStorefront(countryCode: "CHN", servesMainland: true)
        KeeperRegionStore.noteStorefront(countryCode: nil)
        #expect(rawStored(KeeperRegionStore.storefrontKey) as? String == "CHN")
    }

    @Test func resetClearsBothKeys() {
        defer { clean() }
        clean()
        KeeperRegionStore.noteStorefront(countryCode: "CHN", servesMainland: true)
        KeeperRegionStore.noteServerRegion(.cn)
        KeeperRegionStore.reset()
        #expect(rawStored(KeeperRegionStore.storefrontKey) == nil)
        #expect(rawStored(KeeperRegionStore.serverRegionKey) == nil)
    }

    @Test func theTwoStoreKeysAreNotPartOfTheBackupKeyList() {
        let all = StreetSettings.Key.all
        #expect(!all.contains(KeeperRegionStore.storefrontKey))
        #expect(!all.contains(KeeperRegionStore.serverRegionKey))
        #expect(!all.contains(AssistantConsentStore.regionKey))
    }

    // MARK: - ⑤ 同意的区

    @Test func consentRegionDefaultsToUsAndResetClearsIt() {
        defer { clean() }
        clean()
        #expect(AssistantConsentStore.consentRegion == KeeperRegion.us, "没有这个键 = us：老用户点头的那张卡写的就是美国")
        AssistantConsentStore.setRegion(.cn)
        AssistantConsentStore.set(.granted, now: MockupFixture.now)
        #expect(AssistantConsentStore.consentRegion == KeeperRegion.cn)
        AssistantConsentStore.reset()
        #expect(AssistantConsentStore.consentRegion == KeeperRegion.us)
        #expect(AssistantConsentStore.current == AssistantConsent.undecided)
    }

    @Test func answeringNotNowOrGrantingAgainLeavesTheRegionAlone() {
        defer { clean() }
        clean()
        AssistantConsentStore.setRegion(.cn)
        AssistantConsentStore.set(.declined, now: MockupFixture.now)
        #expect(AssistantConsentStore.consentRegion == KeeperRegion.cn)
        AssistantConsentStore.set(.granted, now: MockupFixture.now)
        #expect(AssistantConsentStore.consentRegion == KeeperRegion.cn)
    }

    @Test func settingTheConsentBackToUndecidedClearsTheRegionToo() {
        defer { clean() }
        clean()
        AssistantConsentStore.setRegion(.cn)
        AssistantConsentStore.set(.granted, now: MockupFixture.now)
        AssistantConsentStore.set(.undecided, now: MockupFixture.now)
        #expect(AssistantConsentStore.consentRegion == KeeperRegion.us)
        #expect(rawStored(AssistantConsentStore.regionKey) == nil)
    }

    // MARK: - ⑥ DEBUG 调试覆盖

    #if DEBUG
    @Test func theDebugOverrideReadsTheArgumentFirstThenTheEnvironment() {
        let flag = KeeperRegionStore.debugArgument
        let env = KeeperRegionStore.debugEnvironment
        #expect(KeeperRegionStore.parseDebugOverride(arguments: [flag, "cn"], environment: [:]) == KeeperRegion.cn)
        #expect(KeeperRegionStore.parseDebugOverride(arguments: [flag, "us"], environment: [:]) == KeeperRegion.us)
        #expect(KeeperRegionStore.parseDebugOverride(arguments: ["-x", "y", flag, " CN "], environment: [:]) == KeeperRegion.cn, "去空白、不分大小写")
        #expect(KeeperRegionStore.parseDebugOverride(arguments: [], environment: [env: "cn"]) == KeeperRegion.cn)
        #expect(KeeperRegionStore.parseDebugOverride(arguments: [flag, "us"], environment: [env: "cn"]) == KeeperRegion.us, "参数优先")
        #expect(KeeperRegionStore.parseDebugOverride(arguments: [flag, "eu"], environment: [:]) == nil)
        #expect(KeeperRegionStore.parseDebugOverride(arguments: [flag], environment: [:]) == nil)
        #expect(KeeperRegionStore.parseDebugOverride(arguments: [], environment: [:]) == nil)
    }
    #endif

    // MARK: - ⑦ 备案那一小句

    @Test func theFilingClauseIsEmptyUnlessBothPartsAreFilled() {
        for lang in ["zh-Hans", "en"] {
            #expect(CNMainlandFiling.modelClause(lang, name: "", number: "") == "")
            #expect(CNMainlandFiling.modelClause(lang, name: "测试名", number: "") == "")
            #expect(CNMainlandFiling.modelClause(lang, name: "", number: "测试号") == "")
            #expect(CNMainlandFiling.modelClause(lang, name: "  ", number: "测试号") == "")
            #expect(CNMainlandFiling.modelClause(lang, name: "测试名", number: " \n") == "")
        }
    }

    @Test func theFilingClauseReadsInBothLanguages() {
        #expect(CNMainlandFiling.modelClause("zh-Hans", name: "测试名", number: "测试号") == "，备案名称「测试名」，备案号 测试号")
        #expect(CNMainlandFiling.modelClause("en", name: "test-name", number: "test-no") == ", registered as test-name, filing No. test-no")
        #expect(CNMainlandFiling.modelClause("zh", name: "测试名", number: "测试号") == "，备案名称「测试名」，备案号 测试号", "lang 以 zh 开头算中文")
    }

    @Test func theFilingSystemLinkIsTheMinistryPage() {
        #expect(CNMainlandFiling.filingSystemURL.absoluteString == "https://beian.miit.gov.cn/")
        #expect(CNMainlandFiling.filingSystemDisplay == "beian.miit.gov.cn")
        #expect(AboutInfo.display(CNMainlandFiling.filingSystemURL) == CNMainlandFiling.filingSystemDisplay)
    }
}
