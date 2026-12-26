//
//  WalletShopPicker.swift
//  finance · v7 · 钱包自动化「先记、再问、问到了悄悄挪」：AI 给刷卡的商家定一家店
//  （所有者 2026-11-18 逐条定的；动作那头 `LogWalletTransactionIntent.perform` 保存成功之后调 `assign`）
//
//  ## 流程（保存那一步一个字没改：照旧先落库，分类由 1.0 三级匹配的规则表裁；查不到 = 哨兵 "Uncategorized"，屏上显示「其他」）
//
//  只有同时满足四条才去问 AI：① 不是 60 秒幂等命中；② 存下的分类是「没分类」（= 规则一条没命中；**规则命中时一次 AI 都不调**）；
//  ③ 商家名 trim 后非空；④ 账本不是降级库（`isDegraded`，可注入；账本打不开时 `saveAndFinish` 早就抛 `databaseUnavailable`，走不到这里）。
//
//  问谁、按什么顺序：
//   a. **云端**（只在「联网同意 == 同意 且 订阅有效」时；判法与刷新订阅见 `cloudPermission`）：`extract` 路线、一问一句、
//      发出去的只有商家名和开着的店名单（`WalletShopPrompt`）。整段 8 秒。
//   b. 云端挑出名单里的一家、**写入那一刻那家店还开着** ⇒ 把这张小票挪进去，并写一条「掌柜学的」规则
//      （`RulesEngine.set(…, userDefined: false, moveHistory: false, actor: .keeper)`；写失败静默吞掉，小票照样挪了）。
//      ⭐ **只有这一种情况写规则**：所有者推翻 1.0「自动化绝不写规则」时把范围卡死在这里。
//   c. 云端明确说「挑不出」（`shop` 是空串）⇒ 留在「其他」，**不再问手机模型**，不写规则。
//   d. 云端用不了或出错（没同意 / 没订阅 / 没配地址 / 传输出错 / 拒答 / 不是 JSON / 没有 `shop` / 名字不在名单里 / 那家店刚好关了 / 超时）⇒ 改问手机上的模型。
//   e. 手机模型（`AIReadiness.current == .ready` 才问；整段 5 秒）：用掌柜「记一笔」那一跳**现成的** schema 与提示词
//      （`LedgerSentenceSchema`，一字没动，这里只调用）。挑出一家开着的、不是「其他」的店 ⇒ 挪过去，**不写规则**；
//      其余（挑「其他」/ 名单外 / 店关了 / 出错 / 超时 / 不可用）⇒ 留在「其他」。
//   f. 一切落空 ⇒ 小票保持保存时的样子，什么都不写。
//
//  ## 截止时间
//
//  云端整段 8 秒、手机模型 5 秒。⚠️ **这两个数没在真机校准，是工程取值**（可注入：`cloudDeadline` / `deviceDeadline`）。
//  截止一到要**立刻**往下走：用非结构化 `Task` + 一次性的 continuation 赛跑（`WalletShopRace`），谁先到谁赢，先到的那一方把另一方作废并 `cancel()` 掉工作 Task，
//  但**不等它**。⛔ 不用 `withTaskGroup` / `withThrowingTaskGroup`：task group 要等所有子任务结束，被取消的那一跳若不理会取消，整个定店会卡在那里。
//
//  ## 静默
//
//  不发通知、不弹任何东西、不新增 `L()` 文案。⚠️ 但「掌柜学的」那条规则会像别的规则一样进「历史」页的回执（`HistoryEngine.record`，
//  这是 `RulesEngine.set` 本来的行为）—— 那是所有者要的「能看到、能撤」，不是通知。
//

import Foundation
import SwiftData
import FoundationModels

// MARK: - 结果

/// 这一趟定店的结局。只记结构（给日志与单测用）：⛔ 不带商家名、店名、金额。
enum WalletShopOutcome: Equatable, Sendable {

    enum Skip: String, Equatable, Sendable {
        /// 60 秒幂等命中：这一次没有新行。
        case duplicate
        case emptyMerchant
        /// 账本是降级库（内存库、一退出就没了）。
        case degraded
    }

    case skipped(Skip)
    /// 存下的分类不是「没分类」：规则表命中了（⇒ 一次 AI 都没调）。
    case ruleHit
    /// 云端挑中了开着的一家店，小票已挪过去（规则是否写成见 `WalletShopResult.learnedRule`）。
    case cloudPicked
    /// 云端明确说挑不出：留在「其他」，没再问手机模型。
    case cloudNone
    /// 手机模型挑中了开着的一家店，小票已挪过去（不写规则）。
    case devicePicked
    /// 手机模型问了，但没挑出可用的店（挑「其他」/ 名单外 / 店关了 / 没回话）：留在「其他」。
    case deviceNone
    /// 一切落空（云端用不了 + 手机模型不可用 / 出错 / 超时，或名单是空的，或要挪的那张小票已经没了 / 已被改）：留在保存时的样子。
    case fallbackOther

    /// 日志里的词（固定词，⛔ 不含任何用户内容）。
    var logWord: String {
        switch self {
        case .skipped(let why):
            switch why {
            case .duplicate: return "skipped(duplicate)"
            case .emptyMerchant: return "skipped(empty merchant)"
            case .degraded: return "skipped(degraded)"
            }
        case .ruleHit: return "rule hit"
        case .cloudPicked: return "cloud picked"
        case .cloudNone: return "cloud none"
        case .devicePicked: return "device picked"
        case .deviceNone: return "device none"
        case .fallbackOther: return "fallback other"
        }
    }
}

struct WalletShopResult: Equatable, Sendable {
    var outcome: WalletShopOutcome
    /// 小票被挪进了哪家店（店名 = `Transaction.category` 里存的值）；没挪 = nil。
    var movedTo: String? = nil
    /// 「掌柜学的」规则写成功了（只有 `.cloudPicked` 才可能为真）。
    var learnedRule: Bool = false
    /// 云端那一档没用上的原因，固定词或错误类名（⛔ 不含用户内容）；云端挑中 / 挑不出 / 没问到 = nil。
    var cloudFailure: String? = nil

    /// 给 `walletLogger` 的一行（只有结构）。
    var logLine: String {
        var line = "shop: " + outcome.logWord
        if outcome == .cloudPicked { line += learnedRule ? " (rule learned)" : " (rule not written)" }
        if let cloudFailure { line += "; cloud failed(\(cloudFailure))" }
        return line
    }
}

// MARK: - 定店

struct WalletShopPicker {

    /// 云端整段（判同意、刷新订阅、握手、拿到回话）的截止秒数。⚠️ 没在真机校准，是工程取值。
    static let defaultCloudDeadline: TimeInterval = 8
    /// 手机模型那一跳的截止秒数。⚠️ 没在真机校准，是工程取值。
    static let defaultDeviceDeadline: TimeInterval = 5

    var context: ModelContext
    /// 云端传输（生产 = `RelayTransport`；单测 = `ScriptedAssistantTransport` 或自己写的假实现）。
    var transport: any AssistantTransport
    /// 此刻许不许走云端（联网同意 + 订阅）。生产见 `cloudPermission`。算在 `cloudDeadline` 之内。
    var cloudPermitted: @Sendable () async -> Bool
    /// 手机上的模型此刻能不能问。
    var deviceReady: () -> Bool
    /// 手机模型那一跳：`(商家名, 手机名单) → 挑出的名字（原样，核对在调用方）`。生产见 `liveDevicePick`。
    var devicePick: @Sendable (_ merchant: String, _ shops: [String]) async throws -> String?
    /// 账本是不是降级库（定店入口再判一次，给单测一个钉得住的口子）。
    var isDegraded: () -> Bool = { SharedModelContainer.shared.isDegraded }
    var cloudDeadline: TimeInterval = WalletShopPicker.defaultCloudDeadline
    var deviceDeadline: TimeInterval = WalletShopPicker.defaultDeviceDeadline

    /// 一张刚保存好的小票 → 定店。只会在主线程上被调（`ModelContext` 不跨线程）；等云端 / 手机模型时不占着主线程。
    @MainActor
    func assign(_ saved: TransactionManager.SaveOutcome) async -> WalletShopResult {
        // 三样东西在第一个 await 之前取出来：之后那张小票可能已被用户删掉，别再去读它。
        let tx = saved.transaction
        let id = tx.id
        let merchant = tx.merchant
        let category = tx.category

        if saved.wasDuplicate { return WalletShopResult(outcome: .skipped(.duplicate)) }
        if TransactionManager.isMeaningfulCategory(category) { return WalletShopResult(outcome: .ruleHit) }
        if merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return WalletShopResult(outcome: .skipped(.emptyMerchant))
        }
        if isDegraded() { return WalletShopResult(outcome: .skipped(.degraded)) }

        // 云端名单 = 开着的店去掉「其他」；手机名单 = 开着的店全部（那条冻结的提示词没有「挑不出」的出口，要给它「其他」）。
        // `openShops` 已经去掉了关掉的店、钱庄、进账来源、哨兵。云端名单为空 ⇒ 两边都不问。
        let cloudNames = ShopsEngine.openShops(context: context).filter { $0.systemKey != "other" }.map(\.name)
        guard !cloudNames.isEmpty else { return WalletShopResult(outcome: .fallbackOther) }

        var cloudFailure: String?

        // —— a–d：云端 ——
        let request = WalletShopPrompt.request(merchant: merchant, shops: cloudNames)
        let transport = self.transport
        let permitted = self.cloudPermitted
        let cloud = await WalletShopRace.run(seconds: cloudDeadline) { () -> CloudAnswer in
            await Self.askCloud(transport: transport, permitted: permitted, request: request, shops: cloudNames)
        }
        switch cloud {
        case nil:
            cloudFailure = "timeout"
        case .notPermitted?:
            cloudFailure = "not allowed"
        case .failed(let why)?:
            cloudFailure = why
        case .reading(let reading)?:
            switch reading {
            case .none:
                return WalletShopResult(outcome: .cloudNone)
            case .unreadable:
                cloudFailure = "unreadable reply"
            case .notInList:
                cloudFailure = "name not in list"
            case .picked(let name):
                // 写入那一刻那家店还开着才算数（云端回话的这几秒里它可能被关了）。
                if let shop = Self.openShop(named: name, in: context) {
                    let done = commit(id: id, merchant: merchant, shop: shop, learnRule: true)
                    return done.moved
                        ? WalletShopResult(outcome: .cloudPicked, movedTo: shop.name, learnedRule: done.learned)
                        : WalletShopResult(outcome: .fallbackOther)
                }
                cloudFailure = "shop closed"
            }
        }

        // —— e：手机上的模型 ——
        guard deviceReady() else { return WalletShopResult(outcome: .fallbackOther, cloudFailure: cloudFailure) }
        // 手机名单到这一步才取（云端那一段最长 8 秒，这几秒里用户可能关了店 / 开了店）。
        let deviceNames = ShopsEngine.openShops(context: context).map(\.name)
        let pick = self.devicePick
        let device = await WalletShopRace.run(seconds: deviceDeadline) { () -> DeviceAnswer in
            do { return .raw(try await pick(merchant, deviceNames)) } catch { return .failed }
        }
        guard case .raw(let raw)? = device else {
            return WalletShopResult(outcome: .fallbackOther, cloudFailure: cloudFailure)   // 出错 / 超时
        }
        guard let name = LedgerQueryRules.picked(raw, from: deviceNames),
              let shop = Self.openShop(named: name, in: context) else {
            return WalletShopResult(outcome: .deviceNone, cloudFailure: cloudFailure)       // 「其他」/ 名单外 / 店关了 / 没回话
        }
        let done = commit(id: id, merchant: merchant, shop: shop, learnRule: false)
        return done.moved
            ? WalletShopResult(outcome: .devicePicked, movedTo: shop.name, cloudFailure: cloudFailure)
            : WalletShopResult(outcome: .fallbackOther, cloudFailure: cloudFailure)
    }

    // MARK: 内部：问

    private enum CloudAnswer: Equatable, Sendable {
        case notPermitted
        case reading(WalletShopPrompt.Reading)
        /// 传输 / 握手出了错：错误的类型名（⛔ 不放错误里的数）。
        case failed(String)
    }

    private enum DeviceAnswer: Sendable {
        case raw(String?)
        case failed
    }

    private static func askCloud(transport: any AssistantTransport,
                                 permitted: @Sendable () async -> Bool,
                                 request: AssistantCloudRequest,
                                 shops: [String]) async -> CloudAnswer {
        guard await permitted() else { return .notPermitted }
        if Task.isCancelled { return .failed("cancelled") }
        do {
            let response = try await transport.send(request)
            return .reading(WalletShopPrompt.read(response, shops: shops))
        } catch {
            return .failed(String(describing: type(of: error)))
        }
    }

    /// 此刻开着的、不是「其他」的那家叫这个名字的店（挑店的两条路共用：云端 / 手机都不许把小票挪进「其他」）。
    @MainActor
    private static func openShop(named name: String, in context: ModelContext) -> TransactionCategory? {
        ShopsEngine.openShops(context: context).first { $0.name == name && $0.systemKey != "other" }
    }

    // MARK: 内部：挪

    /// 把这张小票挪进 `shop`；`learnRule` 为真再写一条「掌柜学的」规则。没有 `await`：检查和写入之间没有别人插得进来的缝。
    ///
    /// ⚠️ **这是「规则与 AI 都不许自动改写已有账」那条铁律（碑在 `TransactionManager.updateCategory` 下面那段注释）唯一被批准的例外**
    /// —— 所有者 2026-11-18 定的，范围卡死在：只改**这一趟刚记下、还在「其他」里的这一张**（重新按 id 取一次；取不到 = 已被删；
    /// 分类已经不是「没分类」= 用户在这几秒里自己改过了；这两种都什么都不做）。⛔ 不传 `rememberRule: true`（规则只在这里按云端那一种情况写）。
    @MainActor
    private func commit(id: UUID, merchant: String, shop: TransactionCategory,
                        learnRule: Bool) -> (moved: Bool, learned: Bool) {
        var fetch = FetchDescriptor<Transaction>(predicate: #Predicate<Transaction> { $0.id == id })
        fetch.fetchLimit = 1
        guard let fresh = (try? context.fetch(fetch))?.first,
              !TransactionManager.isMeaningfulCategory(fresh.category) else { return (false, false) }
        do {
            guard try TransactionManager(context: context).updateCategory(for: fresh, to: shop.name, rememberRule: false) else {
                return (false, false)
            }
        } catch {
            return (false, false)
        }
        guard learnRule else { return (true, false) }
        // 规则写失败（`unchanged` / `userRuleExists` / 写入被拒 …）静默吞掉：小票已经挪了。
        do {
            try RulesEngine.set(merchant: merchant, shop: shop, userDefined: false, moveHistory: false,
                                actor: .keeper, context: context)
            return (true, true)
        } catch {
            return (true, false)
        }
    }
}

// MARK: - 生产组装

extension WalletShopPicker {

    /// 生产用的：`RelayTransport`（与掌柜共用握手）、联网同意 + 订阅的闸、`AIReadiness`、掌柜「记一笔」那一跳。
    static func live(context: ModelContext) -> WalletShopPicker {
        WalletShopPicker(
            context: context,
            transport: RelayTransport(allowed: { AssistantConsentStore.current == .granted && SubscriptionGate.cloudEntitled }),
            cloudPermitted: { await liveCloudPermission() },
            // 下一版 · 中国内地：内地店面不调手机上的 Apple 模型 ⇒ 这一跳不问（云端那一跳照旧；内地走千问，服务器说的一区与同意对不上时这一趟静默回落到「其他」）。
            deviceReady: { KeeperRegion.onDeviceModelAllowed && AIReadiness.current == .ready },
            devicePick: { merchant, shops in try await liveDevicePick(merchant: merchant, shops: shops) })
    }

    /// 云端许不许：**先**看联网同意是不是「同意」，不是就不碰订阅（一个字节都不动）；是才等订阅刷新一次
    /// （后台冷启动时 `SubscriptionGate` 的初值是「没订」，要等这一次刷新才有真值），再用 `AssistantBrainPolicy.cloudAllowed` 判。
    /// 三样东西可注入，单测钉住顺序。
    static func cloudPermission(consent: @Sendable () -> AssistantConsent,
                                refreshSubscription: @Sendable () async -> Void,
                                entitled: @Sendable () -> Bool) async -> Bool {
        guard consent() == .granted else { return false }
        await refreshSubscription()
        return AssistantBrainPolicy.cloudAllowed(consent: consent(), entitled: entitled())
    }

    private static func liveCloudPermission() async -> Bool {
        await cloudPermission(consent: { AssistantConsentStore.current },
                              refreshSubscription: { await liveRefreshSubscription() },
                              entitled: { SubscriptionGate.cloudEntitled })
    }

    @MainActor private static func liveRefreshSubscription() async {
        await SubscriptionCenter.shared.service.refresh()
    }

    /// 手机模型那一跳：掌柜「记一笔」那一跳**现成的** schema / 提示词 / 选项，一字不动、只调用（`LedgerSentenceEntry.extract` 同款姿势）。
    /// 名单进 `.category` 那一格的 `anyOf`；返回模型挑的那一格原样（核对名单在 `assign` 里做）。schema 建不出来 = nil。
    static func liveDevicePick(merchant: String, shops: [String]) async throws -> String? {
        guard let schema = try LedgerSentenceSchema.schema(vocabulary: [.category: shops]) else { return nil }
        let session = LanguageModelSession()
        let response = try await session.respond(to: LedgerSentenceSchema.prompt(utterance: merchant),
                                                 schema: schema,
                                                 options: AssistantModelOptions.standard)
        return LedgerSentenceSchema.decode(response.content)["category"]
    }
}

// MARK: - 赛跑

/// 把一段工作和一个截止时间赛跑：**谁先到谁赢，先到的那一方把另一方作废，但不等它**。
///
/// ⛔ 不用 `withTaskGroup` / `withThrowingTaskGroup`：task group 离开作用域之前要等所有子任务结束；工作那一跳若不理会取消
/// （例如卡在一次不响应取消的网络 / 订阅刷新上），整个定店会被它拖住，截止时间形同虚设。这里工作 Task 被 `cancel()` 之后就放它自己去，
/// 它哪天返回哪天算 —— 返回时 `finish` 已是空操作。
enum WalletShopRace {

    /// - Returns: 工作的结果；先到截止 / 外层被取消 = nil。
    static func run<T: Sendable>(seconds: TimeInterval, _ work: @escaping @Sendable () async -> T) async -> T? {
        let gate = Gate<T>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
                gate.install(continuation)
                gate.adopt(Task { gate.finish(await work()) })
                gate.adopt(Task {
                    // 睡醒了（到点）或被取消（赢家已经出现，`finish` 此时是空操作）。
                    try? await Task.sleep(for: .seconds(max(seconds, 0)))
                    gate.finish(nil)
                })
            }
        } onCancel: {
            gate.finish(nil)
        }
    }

    /// 「只放一次」的闸：第一个 `finish` 赢，之后的全是空操作；赢的那一刻把登记过的 Task 都 `cancel()` 掉（不等）。
    /// `install` / `adopt` 可能晚于 `finish`（外层一开始就已被取消）：晚到的 continuation 立刻按已定的结果放行、晚到的 Task 立刻作废。
    private final class Gate<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T?, Never>?
        private var tasks: [Task<Void, Never>] = []
        private var finished = false
        private var value: T?

        func install(_ c: CheckedContinuation<T?, Never>) {
            lock.lock()
            if finished {
                let v = value
                lock.unlock()
                c.resume(returning: v)
                return
            }
            continuation = c
            lock.unlock()
        }

        func adopt(_ task: Task<Void, Never>) {
            lock.lock()
            if finished {
                lock.unlock()
                task.cancel()
                return
            }
            tasks.append(task)
            lock.unlock()
        }

        func finish(_ result: T?) {
            lock.lock()
            guard !finished else { lock.unlock(); return }
            finished = true
            value = result
            let c = continuation
            continuation = nil
            let doomed = tasks
            tasks = []
            lock.unlock()
            for task in doomed { task.cancel() }
            c?.resume(returning: result)
        }
    }
}
