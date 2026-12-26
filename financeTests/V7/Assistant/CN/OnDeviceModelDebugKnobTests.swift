//
//  OnDeviceModelDebugKnobTests.swift
//  financeTests · 界面测试用的 DEBUG 口子：`-STDebugOnDeviceModel ready|none` / `ST_DEBUG_ON_DEVICE_MODEL`（`OnDeviceModelGate`，`KeeperRegion.swift`）
//
//  钉的是：① 口子的解析（参数优先、环境变量其次、大小写与空白、乱值 = 没设、不是夹具模式 = 没设）；② 门（有调试值时 ready / none 各是什么；
//  内地时就算调试值是 ready 也是 false；没有调试值时就是原来那句话）；③ 端侧模型的替身：`ready` ⇒ 规则层替身 `RulesOnlyKeeperModel`，
//  `none` / 没设 / 不是夹具 / 乱值 ⇒ 不换（nil = 照旧 `LiveKeeperModel`）；
//  ④ Release 里没有这个口子（单测跑的是 DEBUG，看不到 Release，所以读源文件：口子的两个名字与新加的几个符号在 `finance/` 等 App 目录下只出现在
//  `#if DEBUG … #endif` 里面，含 `RootComposition.wire` 那处接线；扫描器自己也有自检）；
//  ⑤ 界面测试挑「有」的那几条里，模型只会被替身代答、碰不到真模型：端侧那只模型换成「被问就记一笔」的 `F5SpyModel`、里面包的就是 `ready` 时真会换上的那只替身，
//  按那几条测试实际的同意状态喂一遍（S1 / S6 / S4Subscription ④ 一次都不问；S2 / S4 问 `route` / `sentence` 两跳，由替身答出草稿卡 / 指路那句）；
//  挑「没有」的那几条一次不问、落「这句要联网才答得了」；再加一条对照：没挑对的那一种（「有」下问「为什么这个月比上个月多」）确实会问模型 ——
//  所以界面测试里那几条要核到「没有」那一种。
//  ⚠️ 门里读的是 `static let`（进程启动时定下），单测进程不带这个口子，所以门本身只测组合（`ready(forcing:)`）和「没有调试值」那一支。
//  跑法：`bash scripts/v7/test.sh financeTests/OnDeviceModelDebugKnobTests`
//

import Testing
import Foundation
@testable import finance

#if DEBUG

@Suite(.v7Serial) @MainActor
struct OnDeviceModelDebugKnobTests {

    private typealias Gate = OnDeviceModelGate
    private typealias Knob = OnDeviceModelGate.DebugOverride

    private let fixture = ["-v7Fixture", "mockup"]

    private func parse(_ arguments: [String], _ environment: [String: String] = [:]) -> Knob? {
        Gate.parseDebugOverride(arguments: arguments, environment: environment)
    }

    private func clean() {
        KeeperRegionStore.clearTestOverride()
        KeeperRegionStore.reset()
        AssistantConsentStore.reset()
    }

    // MARK: - ① 解析

    @Test func theValueIsReadFromTheArgumentFirstThenTheEnvironment() {
        let flag = Gate.debugArgument
        let env = Gate.debugEnvironment
        #expect(flag == "-STDebugOnDeviceModel")
        #expect(env == "ST_DEBUG_ON_DEVICE_MODEL")
        #expect(parse(fixture + [flag, "ready"]) == .ready)
        #expect(parse(fixture + [flag, "none"]) == .absent)
        #expect(parse([flag, "ready"] + fixture) == .ready, "参数在夹具参数前后都行")
        #expect(parse(fixture + ["-x", "y", flag, "ready"]) == .ready)
        #expect(parse(fixture, [env: "ready"]) == .ready)
        #expect(parse(fixture, [env: "none"]) == .absent)
        #expect(parse(fixture + [flag, "none"], [env: "ready"]) == .absent, "参数优先")
        #expect(parse(fixture + [flag, "ready"], [env: "none"]) == .ready, "参数优先")
        #expect(parse(fixture + [flag, "ready", flag, "none"]) == .absent, "出现几次，最后一次算")
    }

    @Test func theValueIsTrimmedAndCaseInsensitive() {
        let flag = Gate.debugArgument
        let env = Gate.debugEnvironment
        #expect(parse(fixture + [flag, " READY "]) == .ready)
        #expect(parse(fixture + [flag, "None\n"]) == .absent)
        #expect(parse(fixture + [flag, "\tNoNe"]) == .absent)
        #expect(parse(fixture, [env: "  Ready\n"]) == .ready)
        #expect(parse(["-v7Fixture", "MOCKUP", flag, "ready"]) == .ready, "夹具名同 V7LaunchOptions：不分大小写")
    }

    @Test func anythingElseMeansNotSet() {
        let flag = Gate.debugArgument
        let env = Gate.debugEnvironment
        for bad in ["", " ", "yes", "no", "true", "false", "1", "0", "on", "off", "readyy", "ready;none", "absent", "-v7Lang", "nil"] {
            #expect(parse(fixture + [flag, bad]) == nil, "参数值「\(bad)」不该认")
            #expect(parse(fixture, [env: bad]) == nil, "环境变量值「\(bad)」不该认")
        }
        #expect(parse(fixture + [flag]) == nil, "参数后面没有值")
        #expect(parse(fixture + [flag, "-v7Lang", "zh"]) == nil, "参数后面跟的是别的参数")
        #expect(parse(fixture) == nil)
        #expect(parse([]) == nil)
        // 参数的值写坏了不退回环境变量：参数优先说的是「参数出现就以参数为准」。
        #expect(parse(fixture + [flag, "yes"], [env: "ready"]) == nil)
    }

    @Test func itOnlyCountsInFixtureMode() {
        let flag = Gate.debugArgument
        let env = Gate.debugEnvironment
        #expect(parse([flag, "ready"]) == nil)
        #expect(parse([flag, "none"], [env: "ready"]) == nil)
        #expect(parse([], [env: "ready"]) == nil, "环境变量也一样")
        #expect(parse(["-v7Fixture", "other", flag, "ready"]) == nil)
        #expect(parse(["-v7Fixture", flag, "ready"]) == nil, "夹具参数没有值")
        #expect(parse(["-v7Screen", "01-street", "-v7Lang", "zh", flag, "ready"]) == nil)
        #expect(parse(fixture + [flag, "ready"]) == .ready)
    }

    // MARK: - ② 门

    @Test func theGateIsTheRegionAndTheDebugValue() {
        defer { clean() }
        clean()
        for storefront in [nil, "GBR", "USA"] as [String?] {
            KeeperRegionStore.setTestOverride(storefront: storefront, server: nil)
            #expect(Gate.ready(forcing: .ready), "店面 \(storefront ?? "nil")：调试值说有 ⇒ 有")
            #expect(!Gate.ready(forcing: .absent), "店面 \(storefront ?? "nil")：调试值说没有 ⇒ 没有")
        }
        // 服务器说 cn、店面不在内地：手机上的模型照旧许调（同 `onDeviceModelAllowed` 只看店面）。
        KeeperRegionStore.setTestOverride(storefront: "GBR", server: .cn)
        #expect(Gate.ready(forcing: .ready))
    }

    @Test func aMainlandStorefrontStaysClosedEvenIfTheDebugValueSaysReady() {
        defer { clean() }
        clean()
        KeeperRegionStore.setTestOverride(storefront: "CHN", server: nil)
        #expect(!KeeperRegion.onDeviceModelAllowed)
        #expect(!Gate.ready(forcing: .ready), "内地：前一半不许，调试值写 ready 也是 false")
        #expect(!Gate.ready(forcing: .absent))
        KeeperRegionStore.setTestOverride(storefront: "CHN", server: .us)
        #expect(!Gate.ready(forcing: .ready), "服务器说 us 也不改店面")
        // 存着的店面（没有测试覆盖）同理。
        KeeperRegionStore.clearTestOverride()
        KeeperRegionStore.noteStorefront(countryCode: "CHN", servesMainland: true)
        #expect(!Gate.ready(forcing: .ready))
    }

    @Test func withoutADebugValueTheGateIsTheOldOne() {
        defer { clean() }
        clean()
        #expect(Gate.debugOverride == nil, "单测进程不带 -STDebugOnDeviceModel / ST_DEBUG_ON_DEVICE_MODEL")
        KeeperRegionStore.setTestOverride(storefront: "GBR", server: nil)
        #expect(Gate.ready == AIReadiness.current.isReady)
        KeeperRegionStore.setTestOverride(storefront: nil, server: nil)
        #expect(Gate.ready == AIReadiness.current.isReady)
        KeeperRegionStore.setTestOverride(storefront: "CHN", server: nil)
        #expect(!Gate.ready)
    }

    // MARK: - ③ 端侧模型的替身

    @Test func readyReplacesTheOnDeviceModelWithTheRulesLayerStandIn() {
        let flag = Gate.debugArgument
        let env = Gate.debugEnvironment
        #expect(Gate.deviceModelStandIn(for: .ready) is RulesOnlyKeeperModel)
        #expect(Gate.deviceModelStandIn(for: .absent) == nil, "没有：不换（也不会被问到）")
        #expect(Gate.deviceModelStandIn(for: nil) == nil, "没设：不换")
        #expect(Gate.deviceModelStandIn(arguments: fixture + [flag, "ready"], environment: [:]) is RulesOnlyKeeperModel)
        #expect(Gate.deviceModelStandIn(arguments: fixture, environment: [env: " Ready "]) is RulesOnlyKeeperModel)
        #expect(Gate.deviceModelStandIn(arguments: fixture + [flag, "none"], environment: [env: "ready"]) == nil, "参数优先")
        #expect(Gate.deviceModelStandIn(arguments: fixture + [flag, "yes"], environment: [:]) == nil, "乱值")
        #expect(Gate.deviceModelStandIn(arguments: fixture, environment: [:]) == nil, "没设")
        #expect(Gate.deviceModelStandIn(arguments: [flag, "ready"], environment: [env: "ready"]) == nil, "不是夹具模式：不换")
        #expect(Gate.deviceModelStandIn(arguments: ["-v7Fixture", "other", flag, "ready"], environment: [:]) == nil, "不是夹具模式：不换")
        #expect(Gate.debugDeviceModel == nil, "单测进程不带这个口子：不换")
    }

    // MARK: - ④ Release 里没有

    /// 两个名字（启动参数、环境变量）+ 新加的几个符号（只在 DEBUG 里编；用在 DEBUG 外面 Release 就编不过，这里再从源文件上钉一遍）。
    private var names: [String] {
        [Gate.debugArgument, Gate.debugEnvironment, "deviceModelStandIn", "debugDeviceModel", "OnDeviceModelGate.DebugOverride"]
    }

    /// 纯函数：一份源文件里，哪几行在「只有 DEBUG 才编」的块外面写了这些名字。注释行（`//` 开头，或行内 `//` 之后）不算。
    /// 条件块的认法：`#if DEBUG` 里面 = 只有 DEBUG；它的 `#else` = Release；`#if !DEBUG` 反过来；别的条件（`canImport` 之类）不改变里面算不算 DEBUG；
    /// 一层套一层时，只要有一层是「只有 DEBUG」就算（它整个都是 DEBUG 才编的）。
    private func lines(outsideDebugIn source: String, containing tokens: [String]) -> [String] {
        enum Kind { case debug, notDebug, other }
        struct Frame { var kind: Kind; var inElse = false
            var debugOnly: Bool { (kind == .debug && !inElse) || (kind == .notDebug && inElse) }
        }
        var stack: [Frame] = []
        var found: [String] = []
        for (index, raw) in source.components(separatedBy: "\n").enumerated() {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#if ") || trimmed == "#if" {
                let condition = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
                let kind: Kind = condition == "DEBUG" ? .debug : (condition == "!DEBUG" ? .notDebug : .other)
                stack.append(Frame(kind: kind))
                continue
            }
            if trimmed.hasPrefix("#elseif") { if !stack.isEmpty { stack[stack.count - 1].kind = .other }; continue }
            if trimmed == "#else" || trimmed.hasPrefix("#else ") { if !stack.isEmpty { stack[stack.count - 1].inElse = true }; continue }
            if trimmed.hasPrefix("#endif") { if !stack.isEmpty { stack.removeLast() }; continue }
            if trimmed.hasPrefix("//") { continue }
            let code = raw.components(separatedBy: "//").first ?? raw
            guard tokens.contains(where: { code.contains($0) }) else { continue }
            if !stack.contains(where: { $0.debugOnly }) { found.append("第 \(index + 1) 行：\(trimmed)") }
        }
        return found
    }

    /// 同上的反面：写了这些名字、而且在「只有 DEBUG 才编」的块里面的行数（正对照：扫描不是空转）。
    private func countInsideDebug(in source: String, containing tokens: [String]) -> Int {
        let all = source.components(separatedBy: "\n").filter { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            return !t.hasPrefix("//") && tokens.contains(where: { (line.components(separatedBy: "//").first ?? line).contains($0) })
        }.count
        return all - lines(outsideDebugIn: source, containing: tokens).count
    }

    @Test func theScannerKnowsWhichLinesAreOutsideDebug() {
        let source = """
        let a = "TOKEN"
        #if DEBUG
        let b = "TOKEN"
        #if canImport(UIKit)
        let c = "TOKEN"
        #endif
        #else
        let d = "TOKEN"
        #endif
        // e: TOKEN 写在注释里不算
        let f = 1 // g: TOKEN 行尾注释不算
        #if !DEBUG
        let h = "TOKEN"
        #else
        let i = "TOKEN"
        #endif
        #if os(iOS)
        let j = "TOKEN"
        #endif
        #if DEBUG
        #endif
        let k = "TOKEN"
        """
        let outside = lines(outsideDebugIn: source, containing: ["TOKEN"])
        #expect(outside == ["第 1 行：let a = \"TOKEN\"", "第 8 行：let d = \"TOKEN\"", "第 13 行：let h = \"TOKEN\"",
                            "第 18 行：let j = \"TOKEN\"", "第 22 行：let k = \"TOKEN\""])
        #expect(countInsideDebug(in: source, containing: ["TOKEN"]) == 3, "b、c、i 在 DEBUG 里")
    }

    /// App 的源文件目录（单测读源文件，同 `W13ShapeTests`）。
    private var appSourceRoots: [URL] {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return ["finance", "PayLogWidget", "PayLogNotificationContent"].map { repo.appending(path: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    @Test func theKnobNamesOnlyAppearInsideDebugBlocksInTheAppSources() throws {
        let roots = appSourceRoots
        #expect(roots.contains { $0.lastPathComponent == "finance" }, "找得到 finance/ 目录")
        var scanned = 0
        var offenders: [String] = []
        var inside = 0
        for root in roots {
            let walker = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
            for case let url as URL in walker where url.pathExtension == "swift" {
                let source = try String(contentsOf: url, encoding: .utf8)
                scanned += 1
                let relative = String(url.path.dropFirst(root.deletingLastPathComponent().path.count + 1))
                offenders += lines(outsideDebugIn: source, containing: names).map { "\(relative) \($0)" }
                inside += countInsideDebug(in: source, containing: names)
            }
        }
        #expect(scanned > 100, "扫了 \(scanned) 个源文件")
        #expect(offenders.isEmpty, "口子的名字不该出现在 #if DEBUG 外面：\(offenders)")
        #expect(inside >= 2, "对照：两个名字各至少在 DEBUG 块里出现过一次（这次数到 \(inside) 行）")
    }

    /// `RootComposition.wire` 那处接线：确实在 `#if DEBUG` 里（扫描不是空转），Release 那一支还是原来那一句。
    @Test func theWiringInRootCompositionIsDebugOnly() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repo.appending(path: "finance/App/RootComposition.swift"), encoding: .utf8)
        #expect(lines(outsideDebugIn: source, containing: names).isEmpty)
        #expect(countInsideDebug(in: source, containing: ["debugDeviceModel"]) == 1, "接线在 #if DEBUG 里，只有一处")
        let releaseBranch = "#else\n        let conversation = KeeperConversation(transport: transport)\n        #endif"
        #expect(source.contains(releaseBranch), "Release 那一支和原来一样")
    }

    // MARK: - ⑤ 「有」下模型只会被替身代答、碰不到真模型

    private struct Scenario {
        var name: String
        var lang: String
        var consent: AssistantConsent
        var entitled: Bool
        var sentences: [String]
    }

    /// 在会话编排上说一串话（端侧那只模型是「被问就记一笔」的替身，答法照规则模型）；回每一句的落点和模型被问的记录。
    private func run(_ scenario: Scenario, deviceReady: Bool) async throws -> (turns: [KeeperChatTurn], calls: [String]) {
        // 里面包的是 `ready` 时 App 里真会换上的那只替身（`RulesOnlyKeeperModel`），不是真模型。
        let standIn = try #require(Gate.deviceModelStandIn(for: .ready))
        let spy = F5SpyModel(standIn)
        let world = try F5World(lang: scenario.lang, consent: scenario.consent, deviceReady: deviceReady, steps: [], device: spy)
        let entitled = scenario.entitled
        world.conversation.entitledReader = { entitled }
        world.conversation.paywall = { _, completion in completion(entitled) }
        var turns: [KeeperChatTurn] = []
        for sentence in scenario.sentences { turns.append(await world.say(sentence)) }
        return (turns, spy.calls)
    }

    /// 界面测试挑「有」的那几条里，一次模型都不用问的每一句（S1 中 / 英、S6、S4Subscription ④；S4Subscription ① ③ ⑤ 一句话都没说），按它们实际的同意状态。S2 / S4 要问模型两跳，见下面专门一条。
    private var readyScenarios: [Scenario] {
        [Scenario(name: "AIChatSmoke S1 中文：先不用 → 额度那句（规则接住）", lang: "zh-Hans", consent: .declined, entitled: true, sentences: ["咖啡额度 120"]),
         Scenario(name: "AIChatSmoke S1 英文：先不用 → 额度那句（规则接住）", lang: "en", consent: .declined, entitled: true, sentences: ["coffee limit 120"]),
         Scenario(name: "AIChatSmoke S6：好，可以（订着）→ 为什么那句 → 额度那句", lang: "zh-Hans", consent: .granted, entitled: true,
                  sentences: ["为什么这个月比上个月多", "咖啡额度 120"]),
         Scenario(name: "S4Subscription ④：先不用 → 订阅到哪天（规则答）", lang: "zh-Hans", consent: .declined, entitled: true, sentences: ["订阅到哪天"])]
    }

    @Test func readyModeNeverReachesTheOnDeviceModel() async throws {
        for scenario in readyScenarios {
            let (turns, calls) = try await run(scenario, deviceReady: true)
            #expect(calls.isEmpty, "这几句规则就接住 / 走云端，一次模型都不用问：\(scenario.name)，问了 \(calls)")
            #expect(turns.count == scenario.sentences.count)
        }
        // 落点也是测试要的那一处（不是「没问模型」只因为什么都没办）。
        let limitZh = try await run(readyScenarios[0], deviceReady: true)
        #expect(limitZh.turns.last?.blockNames == ["confirm"], "额度那句：规则接住、摆确认小票")
        let limitEn = try await run(readyScenarios[1], deviceReady: true)
        #expect(limitEn.turns.last?.blockNames == ["confirm"])
        let limitAfterCloud = try await run(readyScenarios[2], deviceReady: true)
        #expect(limitAfterCloud.turns.last?.blockNames == ["confirm"], "同意了、订着：额度那句照旧规则接住")
        let subscription = try await run(readyScenarios[3], deviceReady: true)
        #expect(subscription.turns.last?.blockNames == ["gostrip"], "订阅那句：规则答 + 一条去处条")
    }

    @Test func theSameSentencesNeverReachTheModelWithoutOneEither() async throws {
        for scenario in readyScenarios {
            let (_, calls) = try await run(scenario, deviceReady: false)
            #expect(calls.isEmpty, "「没有」下更不会问：\(scenario.name)，问了 \(calls)")
        }
    }

    /// 界面测试挑「没有」的那几条里，规则接不住的那一句。
    private var absentScenarios: [Scenario] {
        [Scenario(name: "AIChatSmoke S3 / S5 尾巴：先不用 → 为什么那句", lang: "zh-Hans", consent: .declined, entitled: true,
                  sentences: ["为什么这个月比上个月多"]),
         Scenario(name: "S4Subscription ②：好，可以但没订阅 → 为什么那句", lang: "zh-Hans", consent: .granted, entitled: false,
                  sentences: ["为什么这个月比上个月多"])]
    }

    @Test func absentModeLandsOnNeedsCloudWithoutAskingTheModel() async throws {
        for scenario in absentScenarios {
            let (turns, calls) = try await run(scenario, deviceReady: false)
            #expect(calls.isEmpty, "「没有」下不问模型：\(scenario.name)，问了 \(calls)")
            let turn = try #require(turns.last)
            #expect(turn.say?.text == AssistantConsentCopy.needsCloud("zh-Hans"), "\(scenario.name)")
            #expect(turn.needsCloudBlock?.utterance == "为什么这个月比上个月多", "\(scenario.name)")
            #expect(turn.blockNames == ["needsCloud"], "\(scenario.name)")
        }
    }

    /// S2「星巴克 32」/ S4「每月房租 800」：要手机上模型那几跳（`route` / `sentence`）才落到测试要的那一处，所以这两条界面测试用「有」。
    /// 「有」下问的是规则层替身（App 里口子是 `ready` 时换上的就是它，不是真模型），摆草稿卡 / 指路那句；「没有」下不问模型、只落「这句要联网才答得了」。
    @Test func theTwoSentencesThatNeedTheModelHopsLandDifferentlyInTheTwoModes() async throws {
        #expect(try #require(Gate.deviceModelStandIn(for: .ready)) is RulesOnlyKeeperModel, "「有」下答这两句的是规则层替身，不是真模型")
        let draft = Scenario(name: "AIChatSmoke S2：先不用 → 星巴克 32", lang: "zh-Hans", consent: .declined, entitled: true, sentences: ["星巴克 32"])
        let ready = try await run(draft, deviceReady: true)
        #expect(ready.calls == ["route:星巴克 32", "sentence:星巴克 32"])
        #expect(ready.turns.last?.blockNames == ["draft"], "「有」：草稿卡")
        let absent = try await run(draft, deviceReady: false)
        #expect(absent.calls.isEmpty)
        #expect(absent.turns.last?.blockNames == ["needsCloud"], "「没有」：落不到草稿卡")
        #expect(absent.turns.last?.say?.text == AssistantConsentCopy.needsCloud("zh-Hans"))

        let rent = Scenario(name: "AIChatSmoke S4：先不用 → 每月房租 800", lang: "zh-Hans", consent: .declined, entitled: true, sentences: ["每月房租 800"])
        let readyRent = try await run(rent, deviceReady: true)
        #expect(readyRent.calls == ["route:每月房租 800"])
        #expect(readyRent.turns.last?.say?.text == KeeperCopy.elsewhere(.bills, "zh-Hans"), "「有」：指路那句")
        #expect(readyRent.turns.last?.needsCloudBlock?.utterance == "每月房租 800")
        let absentRent = try await run(rent, deviceReady: false)
        #expect(absentRent.calls.isEmpty)
        #expect(absentRent.turns.last?.say?.text == AssistantConsentCopy.needsCloud("zh-Hans"), "「没有」：落不到指路那句")
        #expect(absentRent.turns.last?.say?.text != KeeperCopy.elsewhere(.bills, "zh-Hans"))
    }

    /// 对照：这几条界面测试为什么要核到「没有」那一种 —— 同一句在「有」下会去问模型（App 里口子是 `ready` 时由规则层替身代答），落点不是产品里没有 Apple 智能的手机上真实的那一种。
    @Test func theControlThatReadyWouldAskTheModelForThatSentence() async throws {
        for scenario in absentScenarios {
            let (_, calls) = try await run(scenario, deviceReady: true)
            #expect(!calls.isEmpty, "对照失灵：「有」下这句本该去问模型：\(scenario.name)")
        }
    }
}

#endif
