//
//  KeeperRegion.swift
//  finance · 下一版 · 中国内地（所有者 2026-11-24：内地店面的订阅，掌柜联网改走阿里云的通义千问；内地不调手机上的 Apple 模型）
//
//  这一份是「App 认出自己在哪一路」的地基，四样东西：
//  · `KeeperRegion`：掌柜联网发到哪一区。`us` = 美国的 Claude（今天线上的一路）；`cn` = 中国内地的通义千问。
//    转发服务换票回包里多一格 `upstream_region`（"us" 或 "cn"；今天线上的服务器不带这一格 = `us`），服务器说了算。
//  · `KeeperRegionStore`：把「App Store 店面是不是内地」和「上次服务器说的是哪一区」存下来（App Group 那份 `StreetSettings.defaults`），
//    给后面不能 await 的地方读（同意卡默认写哪一区、关于页、帮助、快捷指令里要不要调手机上的模型）。
//  · `OnDeviceModelGate`：手机上的 Apple 模型许不许调（`KeeperRegion.onDeviceModelAllowed` + `AIReadiness`）。
//  · `CNMainlandFiling`：内地要公示的几个备案号（值现在都是空串，所有者拿到后填；空着时各处不显示）。
//
//  ⛔ 非内地一个字节都不变：店面不是内地、服务器回 "us" 或不带这一格时，这一份不让任何行为、发出去的内容、界面、存储跟着变。
//    存储上靠「只在内地才存」做到：`v7.keeperStorefront` 只在店面是 "CHN" 时存 "CHN"，拿到别的国家码就删掉；
//    `v7.keeperServerRegion` 只在 cn 时存 "cn"，us 就删掉。非内地用户的 App Group 里一个新键都没有。
//    这两个键不进 `StreetSettings.Key.all`（那份归数据层）、不随备份走（同 `AssistantConsentStore` 的两个键）；要清请调 `KeeperRegionStore.reset()`。
//
//  两个「区」不是一回事，别混：
//  · `KeeperRegion.current` = **显示用**的那一区（同意卡默认写哪一区、关于页、帮助）：调试覆盖 > 测试覆盖 > 上次服务器说的 > 店面 > us。
//  · `KeeperRegion.onDeviceModelAllowed` = **只看店面**，不看服务器：店面在内地 ⇒ 手机上的 Apple 模型不许调（内地掌柜只走千问）。
//    不知道店面（没读到 / 还没读完）⇒ 许。快捷指令里不能为了读店面等一下（非内地的人不能因此慢一点），所以只读存着的，读不到就当非内地。
//    例外只有一处：截图记账交给掌柜 AI 的那一路（`ScreenshotCloudReader.cloudPermission`）会现读一次店面（`await Storefront.current`），
//    只有手机模型用不了、同意过、点过新卡、同意的那一区是美国的人才走到（读店面在刷新订阅之前，订没订那时还没查），而且在那一路的 10 秒截止之内（读慢了就退回本机草稿）。
//
//  DEBUG 调试覆盖（只在 `#if DEBUG` 里，Release 编译期就没有）：启动参数 `-STDebugKeeperRegion cn|us` 或环境变量 `ST_DEBUG_KEEPER_REGION`；
//  不存盘；同时决定 `current`、`onDeviceModelAllowed`（cn ⇒ 不许；us ⇒ 许）、以及开发旁路令牌（`RelayAuthenticator.Bearer.bypass`）当作服务器说的那一区
//  （没设 = us）。
//
//  测试覆盖（`setTestOverride` / `clearTestOverride`）：进程内、锁保护（任何线程都会读）；有覆盖时完全不读存着的两个键。
//
//  另一个 DEBUG 口子（界面测试用，说明在 `OnDeviceModelGate` 上）：`-STDebugOnDeviceModel ready|none` / `ST_DEBUG_ON_DEVICE_MODEL`，只在夹具模式下认，
//  让门的后一半（系统那一半）当作「手机有 / 没有自带的模型」，不管宿主 Mac 开没开 Apple 智能；前一半（内地不许）照旧。
//  `ready` 时会话编排的端侧模型还换成规则层替身（`RulesOnlyKeeperModel`，`RootComposition.wire` 接线），模型那几跳由它代答、不跑真模型 ⇒ 任何 Mac 上结果一样。
//
//  备案号（`CNMainlandFiling`）的出处：
//  · 国家互联网信息办公室 2024-04-02 公告：已上线的生成式人工智能应用或功能，应当在显著位置或产品详情页面注明所使用的模型名称及备案编号；
//  · 工业和信息化部信管〔2023〕105 号第（八）条：App 主办者应当在 App 显著位置标明其备案编号，并在备案编号下方链接备案系统网址。
//  值由所有者拿到之后填；空着时各处不显示。发内地版之前跑 `python3 -I scripts/v7/check-cn-filing.py`（它认这几格是不是填了）。
//

import Foundation
import os
import StoreKit

// MARK: - 区

/// 掌柜联网发到哪一区。
enum KeeperRegion: String, Sendable, Hashable, CaseIterable {
    /// 美国的 Claude（今天线上的一路）。
    case us
    /// 中国内地的通义千问。
    case cn

    /// 这个 App 做不做内地：海外 App 不做（所有者 2026-11-26「国内发布用企业账号」= 另一个 App），内地那个 App 的 target 里再打开。
    /// false 时 `KeeperRegionStore.noteStorefront` 把店面 "CHN" 当成别的国家码处理（不存、删掉存着的），所以 `current` 是 `.us`、`onDeviceModelAllowed` 是 true，和 1.0 一样。
    /// 编译期常量：DEBUG 覆盖（`-STDebugKeeperRegion`）、测试覆盖、服务器回 `cn` 的处理都不看它。
    static let servesMainland = false
}

extension KeeperRegion {

    /// 显示用的那一区（同意卡默认、关于页、帮助）。先后：DEBUG 调试覆盖 > 测试覆盖 > 上次服务器换票说的（存着的）> 店面（存着的，CHN = cn）> `.us`。
    static var current: KeeperRegion {
        #if DEBUG
        if let forced = KeeperRegionStore.debugOverride { return forced }
        #endif
        if let test = KeeperRegionStore.testOverrideSnapshot {
            // 测试覆盖里 server 压过 storefront；都没有 = us。完全不读存着的两个键。
            if let server = test.server { return server }
            return isMainland(storefront: test.storefront) ? .cn : .us
        }
        if let stored = KeeperRegionStore.storedServerRegion { return stored }
        return isMainland(storefront: KeeperRegionStore.storedStorefront) ? .cn : .us
    }

    /// 手机上的 Apple 模型许不许调。**只看店面，不看服务器。**
    /// DEBUG 调试覆盖是 cn ⇒ false（是 us ⇒ true，由覆盖说了算）；测试覆盖 / 存着的店面是内地 ⇒ false；其余（含不知道店面）⇒ true。
    static var onDeviceModelAllowed: Bool {
        #if DEBUG
        if let forced = KeeperRegionStore.debugOverride { return forced != .cn }
        #endif
        if let test = KeeperRegionStore.testOverrideSnapshot { return !isMainland(storefront: test.storefront) }
        return !isMainland(storefront: KeeperRegionStore.storedStorefront)
    }

    /// 换票回包里 `upstream_region` 那一格怎么读：没有这一格（nil）或 JSON null ⇒ `.us`（今天线上的服务器不带）；字符串恰好 "us" ⇒ `.us`；
    /// 恰好 "cn" ⇒ `.cn`；别的（别的字符串，含 "CN" 这种大小写不对的；不是字符串）⇒ nil（不认：调用方当回包坏了，这一次不发）。
    static func fromServer(_ value: AssistantJSON?) -> KeeperRegion? {
        guard let value else { return .us }
        switch value {
        case .null: return .us
        case .string(let text):
            switch text {
            case "us": return .us
            case "cn": return .cn
            default: return nil
            }
        default: return nil
        }
    }

    /// 店面国家码（StoreKit 的 `Storefront.countryCode`，ISO 3166-1 三字母）是不是中国内地：恰好 "CHN"。
    static func isMainland(storefront countryCode: String?) -> Bool {
        countryCode == "CHN"
    }
}

// MARK: - 手机上的模型

/// 手机上的 Apple 模型能不能用：这一区许调，并且 `AIReadiness` 说就绪。先判前一半；内地不去读 `AIReadiness`。
/// 会调到 FoundationModels 的入口（`finance/Services/` 一字不动）都经过这一道，见 `docs/v7` 里内地那一批的清单与各处的注释。
///
/// DEBUG 调试口子（只在 `#if DEBUG` 里，Release 编译期就没有；这一段之外 `ready` 与上面那句话逐字相同）：界面测试要「有 / 没有手机自带的 Apple 模型」两种都能点，
/// 结果又不能随宿主 Mac 开没开 Apple 智能而变，所以让门的后一半（`AIReadiness.current.isReady`）听调试值的。前一半（`KeeperRegion.onDeviceModelAllowed`，内地不许）照旧，
/// 所以内地的口子再怎么写 `ready` 也是 false。
/// · 启动参数 `-STDebugOnDeviceModel ready|none`（优先）或环境变量 `ST_DEBUG_ON_DEVICE_MODEL`；值去空白、不分大小写，只认 `ready`（有）/ `none`（没有），别的 = 没设。
/// · 只在夹具模式（`-v7Fixture mockup`）下认（同 `AssistantDebugScript`）；不存盘。
/// · `ready` = 当作手机有自带的模型：门说有，**并且**会话编排的端侧模型换成规则层替身 `RulesOnlyKeeperModel`（`debugDeviceModel`，`RootComposition.wire` 传给
///   `KeeperConversation`），模型那几跳（`route` / `sentence` / `query` / `edit` / `capability`）由它代答，不跑真模型（任何 Mac 上结果一样；同 `ST_DEBUG_ASSISTANT_SCRIPT`
///   让云端那一路不连网）。`none` = 当作没有（门说没有，模型照旧不换，反正不会被问到）；没设 = 一个字不变（门读系统、模型是 `LiveKeeperModel`）。
/// · 门只顶替读 `AIReadiness` 的这一处。`BulletinAI.isAvailable` / `WalletShopPicker` 那几处自己直接读 `AIReadiness`、`KeeperEngine.shared`（新手引导第二步的老路）默认带 `LiveKeeperModel`，
///   都不归这个口子管（带 `-v7Screen` 的界面测试没有新手引导，走不到它们）。
enum OnDeviceModelGate {
    static var ready: Bool {
        #if DEBUG
        if let forced = debugOverride { return ready(forcing: forced) }
        #endif
        return KeeperRegion.onDeviceModelAllowed && AIReadiness.current.isReady
    }

    #if DEBUG
    /// 调试值：`ready` = 当作手机有自带的模型；`absent`（写作 `none`）= 当作没有。
    enum DebugOverride: String, Sendable, Equatable {
        case ready
        case absent = "none"
    }

    static let debugArgument = "-STDebugOnDeviceModel"
    static let debugEnvironment = "ST_DEBUG_ON_DEVICE_MODEL"

    /// 这个进程的调试值（进程内只解析一次；任何线程都能读）。
    static let debugOverride: DebugOverride? = parseDebugOverride(arguments: ProcessInfo.processInfo.arguments,
                                                                  environment: ProcessInfo.processInfo.environment)

    /// 纯函数（单测喂参数）：不是夹具模式 ⇒ nil；否则参数优先、环境变量其次；值去空白、不分大小写，只认 ready / none，别的 = nil（没设）。
    static func parseDebugOverride(arguments: [String], environment: [String: String]) -> DebugOverride? {
        guard V7LaunchOptions.parse(arguments).isMockupFixture else { return nil }
        let raw: String?
        if let i = arguments.lastIndex(of: debugArgument), arguments.indices.contains(i + 1) {
            raw = arguments[i + 1]
        } else {
            raw = environment[debugEnvironment]
        }
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return nil }
        return DebugOverride(rawValue: text)
    }

    /// 有调试值时门的值：这一区许调 且 调试值说有（单测直接喂调试值；`ready` 在有调试值时就是它）。
    static func ready(forcing forced: DebugOverride) -> Bool {
        KeeperRegion.onDeviceModelAllowed && forced == .ready
    }

    /// 纯函数：调试值 → 会话编排端侧模型的替身。`ready` ⇒ 规则层替身 `RulesOnlyKeeperModel`；`none` / 没设（nil）⇒ nil（= 照旧 `LiveKeeperModel`，不换）。
    @MainActor
    static func deviceModelStandIn(for override: DebugOverride?) -> (any KeeperModelPort)? {
        override == .ready ? RulesOnlyKeeperModel() : nil
    }

    /// 同上，从启动参数与环境变量一路算下来（不是夹具模式 / 没设 / 乱值 ⇒ nil）。单测喂参数。
    @MainActor
    static func deviceModelStandIn(arguments: [String], environment: [String: String]) -> (any KeeperModelPort)? {
        deviceModelStandIn(for: parseDebugOverride(arguments: arguments, environment: environment))
    }

    /// 这个进程该传给 `KeeperConversation(deviceModel:)` 的端侧模型（`RootComposition.wire` 在 `#if DEBUG` 里用）：口子是 `ready` 才有替身，别的 nil。
    @MainActor
    static var debugDeviceModel: (any KeeperModelPort)? { deviceModelStandIn(for: debugOverride) }
    #endif
}

// MARK: - 存着的两样

enum KeeperRegionStore {

    /// 店面：只在店面是 "CHN" 时存 "CHN"。
    static let storefrontKey = "v7.keeperStorefront"
    /// 上次服务器换票说的：只在 cn 时存 "cn"。
    static let serverRegionKey = "v7.keeperServerRegion"

    static var defaults: UserDefaults { StreetSettings.defaults }

    // MARK: 读（任何线程）

    /// 存着的店面（只可能是 "CHN" 或没有）。
    static var storedStorefront: String? { defaults.string(forKey: storefrontKey) }

    /// 存着的服务器说的那一区（只可能是 cn 或没有）。
    static var storedServerRegion: KeeperRegion? {
        defaults.string(forKey: serverRegionKey).flatMap(KeeperRegion.init(rawValue:))
    }

    // MARK: 写

    /// 记下店面。拿到 "CHN"（而且这个 App 做内地，`servesMainland`）⇒ 存；拿到别的国家码、或这个 App 不做内地时的 "CHN" ⇒ 删掉这个键；读不到店面（nil）⇒ 不动。
    static func noteStorefront(countryCode: String?, servesMainland: Bool = KeeperRegion.servesMainland) {
        guard let countryCode else { return }
        if servesMainland, KeeperRegion.isMainland(storefront: countryCode) {
            defaults.set(countryCode, forKey: storefrontKey)
        } else {
            defaults.removeObject(forKey: storefrontKey)
        }
    }

    /// 记下服务器这一次换票说的那一区。cn ⇒ 存；us ⇒ 删掉这个键。
    static func noteServerRegion(_ region: KeeperRegion) {
        switch region {
        case .cn: defaults.set(region.rawValue, forKey: serverRegionKey)
        case .us: defaults.removeObject(forKey: serverRegionKey)
        }
    }

    /// 删掉两个键（单测用）。
    static func reset() {
        defaults.removeObject(forKey: storefrontKey)
        defaults.removeObject(forKey: serverRegionKey)
    }

    // MARK: 读店面

    private static let started = OSAllocatedUnfairLock<Bool>(initialState: false)

    /// 主 App 启动时调一次（`RootComposition.wire` 最前面）：起一个任务读 `Storefront.current` 记下，再听 `Storefront.updates` 一直记。重复调用只起一次。
    static func start() {
        let isFirst = started.withLock { (flag: inout Bool) -> Bool in
            if flag { return false }
            flag = true
            return true
        }
        guard isFirst else { return }
        Task.detached(priority: .utility) {
            let current = await Storefront.current
            KeeperRegionStore.noteStorefront(countryCode: current?.countryCode)
            for await storefront in Storefront.updates {
                KeeperRegionStore.noteStorefront(countryCode: storefront.countryCode)
            }
        }
    }

    /// 快捷指令进门时调：起一个任务读一次 `Storefront.current` 记下，**不等结果**。
    /// ⛔ 快捷指令里不许 await 店面（非内地的人不能因此慢一点）；这一次读到的只管下一次。
    /// 例外只有一处：截图交给掌柜 AI 的那一路（`ScreenshotCloudReader.cloudPermission` 现读一次店面，只有手机模型用不了、同意过、点过新卡、同意的那一区是美国的人才走到（读店面在刷新订阅之前，订没订那时还没查），
    /// 在 10 秒截止之内），那里读到的顺手也记进来（`noteStorefront`）。
    static func refreshInBackground() {
        Task.detached(priority: .utility) {
            let current = await Storefront.current
            KeeperRegionStore.noteStorefront(countryCode: current?.countryCode)
        }
    }

    // MARK: 测试覆盖

    /// 测试覆盖的两格：店面国家码、服务器说的那一区。
    struct TestOverride: Sendable, Equatable {
        var storefront: String?
        var server: KeeperRegion?
    }

    private static let testOverrideBox = OSAllocatedUnfairLock<TestOverride?>(initialState: nil)

    fileprivate static var testOverrideSnapshot: TestOverride? {
        testOverrideBox.withLock { (value: inout TestOverride?) -> TestOverride? in value }
    }

    /// 单测用：钉住店面与服务器那一区（有覆盖时完全不读存着的两个键）。用完调 `clearTestOverride()`。
    static func setTestOverride(storefront: String?, server: KeeperRegion?) {
        let new = TestOverride(storefront: storefront, server: server)
        testOverrideBox.withLock { (value: inout TestOverride?) -> Void in value = new }
    }

    static func clearTestOverride() {
        testOverrideBox.withLock { (value: inout TestOverride?) -> Void in value = nil }
    }

    // MARK: DEBUG 调试覆盖

    /// 开发旁路令牌（`RelayAuthenticator.Bearer.bypass`）当作服务器说的哪一区：DEBUG 里是调试覆盖（没设 = us）；Release 里 bypass 本来就走不到，恒 us。
    static var bypassRegion: KeeperRegion {
        #if DEBUG
        return debugOverride ?? .us
        #else
        return .us
        #endif
    }

    #if DEBUG
    /// 启动参数 `-STDebugKeeperRegion cn|us`（优先）或环境变量 `ST_DEBUG_KEEPER_REGION`。不存盘；Release 编译期没有这一段。
    static let debugArgument = "-STDebugKeeperRegion"
    static let debugEnvironment = "ST_DEBUG_KEEPER_REGION"

    static let debugOverride: KeeperRegion? = parseDebugOverride(arguments: ProcessInfo.processInfo.arguments,
                                                                 environment: ProcessInfo.processInfo.environment)

    /// 纯函数（单测喂参数）：参数优先、环境变量其次；值去空白、不分大小写，只认 cn / us，别的 = nil（没设）。
    static func parseDebugOverride(arguments: [String], environment: [String: String]) -> KeeperRegion? {
        let raw: String?
        if let i = arguments.lastIndex(of: debugArgument), arguments.indices.contains(i + 1) {
            raw = arguments[i + 1]
        } else {
            raw = environment[debugEnvironment]
        }
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return nil }
        return KeeperRegion(rawValue: text)
    }
    #endif
}

// MARK: - 内地要公示的备案号

/// 内地要公示的几个号。**值现在一律是空串**（所有者还没拿到）：⛔ 不许填任何猜的值、示例值或占位字样。出处见文件头。
enum CNMainlandFiling {
    /// 生成式人工智能服务备案：模型的备案名称。
    static let modelFilingName = ""
    /// 模型的备案号。
    static let modelFilingNumber = ""
    /// App 备案号（工信部 ICP / App 备案）。
    static let appFilingNumber = ""
    /// 备案系统网址（备案编号下方的链接，信管〔2023〕105 号第（八）条）。
    static let filingSystemURL = URL(string: "https://beian.miit.gov.cn/")!
    /// 小字里印的域名（不带 https:// 与末尾的 /）。
    static let filingSystemDisplay = "beian.miit.gov.cn"

    /// 接在模型名后面的那一小句：两样去掉首尾空白后任一为空 ⇒ ""（各处不显示）；否则中文「，备案名称「…」，备案号 …」，英文「, registered as …, filing No. …」
    /// （`lang` 以 "zh" 开头算中文）。
    static func modelClause(_ lang: String, name: String = modelFilingName, number: String = modelFilingNumber) -> String {
        let shownName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let shownNumber = number.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !shownName.isEmpty, !shownNumber.isEmpty else { return "" }
        if lang.hasPrefix("zh") { return "，备案名称「\(shownName)」，备案号 \(shownNumber)" }
        return ", registered as \(shownName), filing No. \(shownNumber)"
    }
}
