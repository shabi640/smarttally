//
//  SubscriptionCenter.swift
//  finance · v7 第三轮 · 订阅的契约（单元 S0；全文说明见 docs/v7/ai/SUB-CONTRACT.md）
//
//  取用订阅的那一个口：`SubscriptionCenter`。
//  · 视图：`@Environment(SubscriptionCenter.self)`（`financeApp` 注入的是 `SubscriptionCenter.shared`），读 `snapshot`、动作走 `service`；
//  · 不是视图的代码（会话编排、设置页的数据、规则）：`SubscriptionCenter.shared`（主线程）；
//  · 不在主线程、又要同步知道「订阅这一半过不过」的（转发那一层的 `@Sendable` 闸）：`SubscriptionGate.cloudEntitled`；
//  · 单测：自己建一个 `SubscriptionCenter(service: ScriptedSubscriptionService(.trial))`，或 `SubscriptionCenter.shared.install(假的)` 用完换回去。
//
//  另外三样放在这里，因为它们是「S1 写、S2a / S2b 读」之间要对上的状态：
//  · 「该出订阅页了」的信号（`requestPaywall` / `finishPaywall`）—— S1 发、S2a 接；
//  · 到期纸条「每次到期一次」（`lapseNote` / `dismissLapseNote`）—— 判断在这儿，画法归 S2b；
//  · 「把月费记进订阅铺」的开关（`prefs.ledgerFeeOn`）—— 存取在这儿，记账归 S1、那一行的画法归 S2a / S2b。
//
//  启动时用哪个实现（`SubscriptionLaunch`）：
//  · 正式构建：永远是生产的实现，`-v7Sub` 一律不认；
//  · DEBUG 构建：夹具（`-v7Fixture mockup`）与单测默认 = 假实现的「订阅中」；`-v7Sub <名字>` 指定任意一档；`-v7Sub live` = 生产的实现。
//

import Foundation
import Observation

// MARK: - 任何线程都能读的那一个 Bool

/// 「订阅这一半过不过」的线程安全影子。只有 `SubscriptionCenter.shared` 写它（装服务时、快照每换一次时，都是当场同步写）。
/// 在 `shared` 建出来之前读 = false（宁可不联网）；`RootComposition.wire` 启动时就建。
enum SubscriptionGate {

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        func get() -> Bool { lock.lock(); defer { lock.unlock() }; return value }
        func set(_ next: Bool) { lock.lock(); value = next; lock.unlock() }
    }

    private static let flag = Flag()

    /// 现在掌柜能不能联网（订阅这一半；另一半是联网同意 `AssistantConsentStore.current == .granted`）。
    static var cloudEntitled: Bool { flag.get() }

    fileprivate static func set(_ entitled: Bool) { flag.set(entitled) }
}

// MARK: - 「该出订阅页了」

/// 谁要出订阅页（逻辑那一层发的；从引导、设置第一行、到期纸条点进去的不经过这里，视图自己走路由）。
enum SubscriptionPaywallOrigin: String, Hashable, Sendable {
    /// 同意卡的「好，可以」（含「让掌柜联网」再摆出来的那一张）之后发现没订阅（F8-35）。
    case consentCard
    /// 设置里的联网开关打开之后发现没订阅（F8-35）。
    case settingsToggle
}

/// 一次「该出订阅页了」。订阅页收起时由 S2a 调 `SubscriptionCenter.finishPaywall()` 了结它。
struct SubscriptionPaywallRequest: Identifiable {
    let id = UUID()
    let origin: SubscriptionPaywallOrigin
    /// 订阅页收起时调一次：true = 现在订着（`cloudEntitled`）。发的人拿它接着办押着的事（例：那句话走云端还是走手机自带的）。
    let completion: (@MainActor (Bool) -> Void)?
}

// MARK: - 两样本地记着的事

/// 订阅这一块记在本机的两样：月费记账的开关、叉掉过的那一次到期。
/// 存在 App Group 的偏好里（键带 `v7.sub.` 前缀，不随备份走）；夹具 / 单测用只在内存里的那种（`defaults == nil`），不碰用户的。
@Observable @MainActor
final class SubscriptionPrefs {

    static let ledgerFeeKey = "v7.sub.ledgerFee"
    static let dismissedLapseKey = "v7.sub.lapseDismissed"

    @ObservationIgnored private let defaults: UserDefaults?

    /// 「把月费记进订阅铺」：**默认开**（F8-37：订阅了之后默认开、能关）。这只是开关的值 ——
    /// 显不显示这一行由界面看 `snapshot.cloudEntitled`（没订阅不显示）；打不打小票由 S1 看「开着 && 这一笔真的扣了钱」。
    private(set) var ledgerFeeOn: Bool
    /// 叉掉过的那一次到期（`SubscriptionLapse.id`）；没叉过 = nil。只记最近一次：新的一次到期标识不同，自然又该出。
    private(set) var dismissedLapseID: String?

    /// `defaults == nil` = 只在内存里。
    init(defaults: UserDefaults?) {
        self.defaults = defaults
        ledgerFeeOn = (defaults?.object(forKey: Self.ledgerFeeKey) as? Bool) ?? true
        dismissedLapseID = defaults?.string(forKey: Self.dismissedLapseKey)
    }

    func setLedgerFee(_ on: Bool) {
        guard on != ledgerFeeOn else { return }
        ledgerFeeOn = on
        defaults?.set(on, forKey: Self.ledgerFeeKey)
    }

    /// 这一次到期的纸条该不该出：有这一次到期、而且叉掉的不是它。
    func showsNote(for lapse: SubscriptionLapse?) -> Bool {
        guard let lapse else { return false }
        return lapse.id != dismissedLapseID
    }

    /// 叉掉这一次到期的纸条：这一次不再出；以后重新订、再到期是新的一次（F8-45）。
    func dismiss(_ lapse: SubscriptionLapse) {
        dismissedLapseID = lapse.id
        defaults?.set(lapse.id, forKey: Self.dismissedLapseKey)
    }

    /// 回到初值（单测；抹掉全部数据时也该调）。
    func reset() {
        ledgerFeeOn = true
        dismissedLapseID = nil
        defaults?.removeObject(forKey: Self.ledgerFeeKey)
        defaults?.removeObject(forKey: Self.dismissedLapseKey)
    }
}

// MARK: - 中心

@Observable @MainActor
final class SubscriptionCenter {

    /// App 里的那一份（视图从环境拿到的也是它）。第一次碰到时照启动参数建（`SubscriptionLaunch`）。
    static let shared = SubscriptionCenter(service: SubscriptionLaunch.makeService(),
                                           prefs: SubscriptionLaunch.makePrefs(),
                                           feedsGate: true)

    /// 现在用的实现。换它用 `install(_:)`。
    private(set) var service: any SubscriptionService
    let prefs: SubscriptionPrefs
    @ObservationIgnored private let feedsGate: Bool

    /// `feedsGate`：这一份的「能不能联网」同步进 `SubscriptionGate`。只有 `shared` 传 true；单测自己建的中心不碰全局的闸。
    init(service: any SubscriptionService, prefs: SubscriptionPrefs? = nil, feedsGate: Bool = false) {
        self.service = service
        self.prefs = prefs ?? SubscriptionPrefs(defaults: nil)
        self.feedsGate = feedsGate
        attach(service)
    }

    /// 当前快照（视图里读会被跟踪：服务换了、快照换了都会刷新）。
    var snapshot: SubscriptionSnapshot { service.store.snapshot }

    /// 现在用的是不是假实现（稿图屏的 `prepare`、界面测试拿它设状态：`SubscriptionCenter.shared.scripted?.show(.trial)`）。
    /// 生产的实现下 = nil，那一句自然什么都不做。
    var scripted: ScriptedSubscriptionService? { service as? ScriptedSubscriptionService }

    /// 换实现（单测换成假的、用完换回去）。闸当场跟着新实现的快照走。
    func install(_ next: any SubscriptionService) {
        service.store.onPublish = nil
        service = next
        attach(next)
    }

    /// 启动时调一次（`RootComposition.wire`）：先取一遍。
    func start() {
        let service = service
        Task { @MainActor in await service.refresh() }
    }

    private func attach(_ service: any SubscriptionService) {
        guard feedsGate else { return }
        service.store.onPublish = { snapshot in SubscriptionGate.set(snapshot.cloudEntitled) }
        SubscriptionGate.set(service.store.snapshot.cloudEntitled)
    }

    // MARK: 「该出订阅页了」（S1 发、S2a 接）

    /// 还没了结的那一次（订阅页开着）；没有 = nil。可观察。
    private(set) var paywallRequest: SubscriptionPaywallRequest?
    /// 有人要出订阅页时调（S2a 的接线：把订阅页摆出来）。没人接 = 只记在 `paywallRequest` 里。
    @ObservationIgnored var onPaywallRequested: (@MainActor (SubscriptionPaywallRequest) -> Void)?

    /// 「该出订阅页了」。**已经订着就不出页**，`completion(true)` 当场回 —— 所以调用方不用自己先判订没订：
    /// 同意之后一律 `requestPaywall(.consentCard) { entitled in … }`，在回调里接着办。
    /// 上一张订阅页还开着又来一次：先照现在的状态了结上一次，再出这一次。
    func requestPaywall(_ origin: SubscriptionPaywallOrigin, completion: (@MainActor (Bool) -> Void)? = nil) {
        if snapshot.cloudEntitled {
            completion?(true)
            return
        }
        if paywallRequest != nil { finishPaywall() }
        let request = SubscriptionPaywallRequest(origin: origin, completion: completion)
        paywallRequest = request
        onPaywallRequested?(request)
    }

    /// 订阅页收起了（订上了、按了「先不订」、划走了都算）：了结那一次，把「现在订没订着」回给发的人。没有开着的 = 什么都不做。
    func finishPaywall() {
        guard let request = paywallRequest else { return }
        paywallRequest = nil
        request.completion?(snapshot.cloudEntitled)
    }

    // MARK: 到期纸条（F8-36、45）

    /// 掌柜频道里那张「订阅 … 到期了 · 掌柜联网停了」的纸条现在该不该出：该出 = 那一次到期；不该 = nil。
    /// 每次到期一次：叉掉（`dismissLapseNote`）之后这一次不再出；重新订、再到期是新的一次。
    var lapseNote: SubscriptionLapse? {
        let lapse = snapshot.lapse
        return prefs.showsNote(for: lapse) ? lapse : nil
    }

    /// 叉掉那张纸条。
    func dismissLapseNote() {
        guard let lapse = snapshot.lapse else { return }
        prefs.dismiss(lapse)
    }
}

// MARK: - 启动时用哪个实现

enum SubscriptionLaunch {

    enum Mode: Equatable {
        /// 生产的实现（`StoreKitSubscriptionService`，S1）。
        case production
        /// 假实现，开在这一档。
        case scripted(SubscriptionFixture)
    }

    /// `-v7Sub live`：DEBUG 构建里也用生产的实现（夹具 / 单测下想试真的 StoreKit 时）。
    static let liveName = "live"

    /// 纯函数（单测直接喂）。
    /// · 不是 DEBUG 构建 ⇒ 永远 `.production`（`-v7Sub` 不认；夹具模式也不认 —— 正式包里没有任何「当成订着」的口子）。
    /// · DEBUG：`-v7Sub <名字>`（`SubscriptionFixture` 的名字，或 `live`）优先；没给 / 不认识 ⇒ 夹具模式或单测里 = 假实现的「订阅中」，
    ///   否则（从 Xcode 直接运行）= 生产的实现。
    static func mode(sub: String?, mockupFixture: Bool, underTest: Bool, debugBuild: Bool) -> Mode {
        guard debugBuild else { return .production }
        if let sub {
            if sub.lowercased() == liveName { return .production }
            if let fixture = SubscriptionFixture(launchName: sub) { return .scripted(fixture) }
            print("⚠️ -v7Sub 不认识「\(sub)」，照没给处理（认识的：\(SubscriptionFixture.allCases.map(\.rawValue).joined(separator: " ")) \(liveName)）")
        }
        return (mockupFixture || underTest) ? .scripted(.active) : .production
    }

    /// 这个进程是不是在跑单测（单测宿主就是 App 本身）。界面测试里 App 是另一个进程，不算 —— 它们靠 `-v7Fixture mockup`。
    static var isUnderTest: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["XCTestConfigurationFilePath"] != nil || env["XCTestBundlePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }

    static var isDebugBuild: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    /// 这个进程的判定（只算一次）。
    static let resolved: Mode = mode(sub: V7LaunchOptions.sub, mockupFixture: V7LaunchOptions.isMockupFixture,
                                     underTest: isUnderTest, debugBuild: isDebugBuild)

    /// 照判定建实现。假实现另认 `-v7SubScript`（动作的结果，见 `SubscriptionLaunchScript`）。
    @MainActor
    static func makeService(mode: Mode = resolved, script: String? = V7LaunchOptions.subScript) -> any SubscriptionService {
        switch mode {
        case .production:
            return StoreKitSubscriptionService()
        case .scripted(let fixture):
            let service = ScriptedSubscriptionService(fixture)
            service.apply(SubscriptionLaunchScript.parse(script))
            return service
        }
    }

    /// 生产的实现配 App Group 里那一份偏好；假实现配只在内存里的（实拍 / 单测互不串、也不碰用户的）。
    @MainActor
    static func makePrefs(mode: Mode = resolved) -> SubscriptionPrefs {
        switch mode {
        case .production: return SubscriptionPrefs(defaults: StreetSettings.defaults)
        case .scripted: return SubscriptionPrefs(defaults: nil)
        }
    }
}
