//
//  ScreenshotCloudReader.swift
//  finance · v7 · 截图记账在 Apple 智能用不了时交给掌柜 AI 读（`SmartLedgerImageIntent.perform` 第 2 步调 `read`）
//  （所有者 2026-12-04 / 12-06 / 12-07 逐条定的：`docs/v7/ai/RULINGS.md` 第 187–201 条 = 题 210–215、466、490–496、500；方案和字在仓库外
//  `1.1-材料/截图识别发Claude/方案.md`，§2.1 一步一步、§2.3 / §2.3a 抹信息、§2.4 超时、§4 给模型的字）
//
//  ## 什么时候问
//
//  只有手机上的模型**因为三种原因用不了**时（`covers`：`.deviceNotSupported` 不支持 / `.appleIntelligenceNotEnabled` 没开 / `.modelNotReady` 还在下载）。
//  这三种都是 `TransactionAIAnalyzer.checkModelAvailability` 在跑模型之前抛的，抛了就等于「手机模型这次根本没跑」。
//  不问的：手机模型能用（它读，行为一字没动）；内地店面（`.onDeviceAIOffInRegion`，215 只管三种，内地另做一个 App）；
//  `.modelUnavailable`（SDK 以后新加的原因，没见过的不往外发）；模型跑了出错的几种（护栏 / 超长 / 语言不支持 / 模型资源缺失 / 忙）—— 都照今天退本机草稿。
//
//  ## 许不许（`cloudPermission`，顺序有单测钉着，照 `WalletShopPicker.cloudPermission`）
//
//  ① 联网同意是「同意」**而且**点过的那张卡带「截图记账」那一行（`AssistantConsentStore.cardRev ≥ 2`）**而且**同意的那一区是美国
//  （`AssistantConsentStore.consentRegion == .us`）—— 三样不都成立就停，**连订阅都不碰**。
//  第三样是一道保险：只有美国那张卡上有截图那一行；一个人先在美国卡上点过「好」（卡版本 2）、后来又点了内地卡，库里是「同意 + 区 cn + 版本 2」，
//  这一条不许发（内地不走这条路，215）；
//  ①b 三样都成立后**现读一次店面**（`storefront`；生产 = `await Storefront.current`，读到的顺手记进 `KeeperRegionStore`）：店面是内地 ⇒ 不许、连订阅都不碰
//  （店面刚切到内地的第一次，存着的店面还是旧的，`onDeviceModelAllowed` 拦不住）；读不到（nil）⇒ 照旧往下走（和 `onDeviceModelAllowed`「不知道店面 ⇒ 许」同一口径）；
//  ② 刷新一次订阅（后台冷启动时 `SubscriptionGate` 的初值是「没订」，要等这一次刷新才有真值）；
//  ③ `AssistantBrainPolicy.cloudAllowed`（同意 且 订着）。
//  传输 `RelayTransport(allowed:)`（`live`）：**每一次 HTTP 请求之前**现读 同意 / 卡版本 / 区 / 订阅 这四样 —— 核过 `RelayTransport`：`send` 开头、握手的 `fetchChallenge`、
//  `register`、`session` 和最后发掌柜请求那一发（含 401 之后的重发、`upstream_bad_output` 的重发）之前各有一道 `guard allowed()`，四处 `http.post`
//  没有一处绕过它；用户在半路关掉，下一发就不出去（抛 `consentWithdrawn`，记成 `.failed(.transport("AssistantTransportError"))`）。
//  不许时一个字节都不发（`send` 一次都没调）。
//
//  ## 发什么
//
//  只发识别出的**文字**（图不发 —— 转发服务的内容块本来就只收文字）：先在手机上抹掉邮箱 / 电话 / 地址 / 长串号码（`ScreenshotTextScrubber.scrub`，抹完再截字），
//  金额候选 = 对**发出去的那段字**跑现成的 `TransactionAIAnalyzer.amountChoices`（只调用）—— 模型能挑的 = 它看得见的；店名单由调用方给
//  （`shopNames(context:)` = `ShopsEngine.openShops` 去掉「其他」，和刷卡定店同一份）。请求走 `extract` 路线、不带工具、不带 `cache_control`（`ScreenshotCloudPrompt.request`）。
//  这一次**不发**的（`NotSentReason`，判的先后就是下面的先后）：原文太长、或抹信息要做的活太多（`text_too_long`：UTF-16 单元超过 3 万，或每行「数字块数 × 行长」加起来超过 30 万，连抹都不抹，见 `ScreenshotTextScrubber.exceedsLimits`）；
//  系统识别没通过哨兵（`detector_unavailable`：没有标签的本地电话、没有标签的地址只能靠系统识别兜，
//  它出了问题对代码来说等于「一个都没找到」，所以发之前先让它认一句内置的已知文字，认不出或超时就不发；没走哨兵的一律当没通过，见 `ScreenshotTextScrubber.scrub(_:detector:…)`）；
//  抹完真金额变了（`amounts_changed_by_scrub`，理论上不会触发，触发了说明规则有洞，宁可不发也不发错）；
//  抹完一个金额候选都没有（`no_amounts`，模型只能答 none，不发）。
//
//  ## 多久
//
//  整段 10 秒，从「许不许」开始算（含刷新订阅、抹信息、握手、请求、读回话），用现成的 `WalletShopRace` 赛跑：到点立刻往下走，不等网络那一跳。
//  ⚠️ 10 秒是工程取值（比刷卡定店的 8 秒多一点，给冷进程第一次握手留余地），**没在真机校准**（方案 §2.4、§2.7），可注入（`deadline`）。
//
//  ## 失败怎么悄悄退回（题 214 = A）
//
//  不许、超时、传输出错、拒答 / 撞上限 / 读不懂 / 金额对不上（`ScreenshotCloudPrompt.read` 作废）、没发 —— 一律不弹任何东西、不重试，
//  调用方走今天的 `DraftAudit.heuristicDraft`，`aiFailure` 仍是原来那个三种之一，确认框第一行和今天一字不差。
//  诊断面包屑只记结构（`Attempt.breadcrumb`：没许 / 超时 / 出错（类型名）/ 作废（原因词）/ 没发（原因词））：
//  ⛔ 不记字、不记金额、不记商家、不记店名、不记错误里的字；抹完的字只活在内存里（`Attempt.prepared`），不落盘。
//

import Foundation
import StoreKit
import SwiftData

struct ScreenshotCloudReader {

    /// 整段截止的秒数。⚠️ 没在真机校准，是工程取值（见文件头）。
    static let defaultDeadline: TimeInterval = 10

    /// 带「截图记账」那一行的同意卡的版本号：点过头的那张卡版本 ≥ 这个数才许发截图文字。
    /// = 加这一行的那一版卡（`AssistantConsentStore.latestCardRev` 目前也是 2；以后卡再升版，这里**不跟着升**——
    /// 点过第 2 版的人同意的就是这一行，不用为别的行重新问）。
    static let requiredCardRev = 2

    var transport: any AssistantTransport
    /// 此刻许不许走掌柜 AI（同意 + 新卡 + 美国那一区 + 订着）。算在 `deadline` 之内。生产见 `cloudPermission`。
    var permitted: @Sendable () async -> Bool
    var deadline: TimeInterval = ScreenshotCloudReader.defaultDeadline
    /// 抹信息那一步。生产 = `ScreenshotTextScrubber.scrub`；单测换成假的，才钉得住「抹完真金额变了 ⇒ 这一次不发」（真抹法理论上不会触发它）。
    var scrub: @Sendable (String) async -> ScreenshotTextScrubber.Outcome = { await ScreenshotTextScrubber.scrub($0) }

    // MARK: - 什么时候问

    /// 手机模型这次是不是「因为三种原因用不了」。只认这三种；其余一律 false（没见过的不往外发）。
    static func covers(_ error: LedgerIntentError) -> Bool {
        switch error {
        case .deviceNotSupported, .appleIntelligenceNotEnabled, .modelNotReady:
            return true
        default:
            return false
        }
    }

    // MARK: - 许不许

    /// 方案 §2.1 第 2 条的顺序：同意 且 卡版本 ≥ 2 且 同意的那一区是美国（三样不都成立就停，连店面和订阅都不碰）→ 现读店面（内地 ⇒ 停，连订阅都不碰）
    /// → 刷新订阅 → `AssistantBrainPolicy.cloudAllowed`。
    /// 六样东西可注入，单测钉住顺序。区那一道是保险：只有美国那张卡上有截图那一行（见文件头）。
    /// `storefront`：此刻的店面国家码（ISO 3166-1 三字母），读不到 = nil。内地（`KeeperRegion.isMainland`）⇒ 不许；nil ⇒ 往下走（不知道店面 ⇒ 许，同 `onDeviceModelAllowed`）。
    static func cloudPermission(consent: @Sendable () -> AssistantConsent,
                                cardRev: @Sendable () -> Int,
                                consentRegion: @Sendable () -> KeeperRegion,
                                storefront: @Sendable () async -> String?,
                                refreshSubscription: @Sendable () async -> Void,
                                entitled: @Sendable () -> Bool) async -> Bool {
        guard consent() == .granted, cardRev() >= requiredCardRev, consentRegion() == .us else { return false }
        let countryCode = await storefront()
        guard !KeeperRegion.isMainland(storefront: countryCode) else { return false }
        await refreshSubscription()
        return AssistantBrainPolicy.cloudAllowed(consent: consent(), entitled: entitled())
    }

    // MARK: - 发出去之前的那一份

    /// 抹信息 + 截字 + 候选。评测入口「本机那次本来会发的」也调它。
    struct Prepared: Sendable, Equatable {
        /// 抹完、并且已经截过字的那段字 —— 就是要发出去的 `text`。只在内存里。
        var text: String
        var amounts: [String]
        var shops: [String]
        var scrub: ScreenshotTextScrubber.Outcome
        /// 有值 = 这一次不发。
        var blocked: NotSentReason?
    }

    /// 这一次没发的原因（`rawValue` 就是评测 `results.jsonl` 里的词）。
    enum NotSentReason: String, Sendable, Equatable {
        case notAllowed = "not_allowed"
        case amountsChangedByScrub = "amounts_changed_by_scrub"
        /// 抹完一个金额候选都没有：模型只能答 none，不发（领班定的工程做法）。
        case noAmounts = "no_amounts"
        /// 系统识别没通过哨兵（认不出内置的那句电话 + 地址、或超过时限没回）：纯规则抹不到本地写法的电话和没有标签的地址，
        /// 靠系统识别兜；系统识别出了问题（对代码来说等于「一个都没找到」）就别发（审查 P0-5）。
        case detectorUnavailable = "detector_unavailable"
        /// 原文太长、或抹信息要做的活太多（`ScreenshotTextScrubber.exceedsLimits`）：连抹都不抹，不发（审查 P2-3）。
        case textTooLong = "text_too_long"
    }

    /// 抹信息 → 对抹完截完的那段字取金额候选 → 判这一次发不发。
    /// `scrub` 只为单测可换（默认就是生产那一个）；`blocked`：原文太长或太「重」⇒ `.textTooLong`（最先判，连抹都不抹，`text` 给空串、金额候选空）；
    /// 系统识别没通过哨兵（或没走哨兵）⇒ `.detectorUnavailable`；
    /// 抹完真金额变了 ⇒ `.amountsChangedByScrub`；候选为空 ⇒ `.noAmounts`。
    static func prepare(ocrText: String,
                        shops: [String],
                        scrub: @Sendable (String) async -> ScreenshotTextScrubber.Outcome = { await ScreenshotTextScrubber.scrub($0) }) async -> Prepared {
        // 抹之前先看原文：太长、或抹信息要做的活太多（`ScreenshotTextScrubber.exceedsLimits`）⇒ 这一次不发，连抹都不抹（审查 P2-3）。
        if ScreenshotTextScrubber.exceedsLimits(ocrText) {
            return Prepared(text: "", amounts: [], shops: shops, scrub: ScreenshotTextScrubber.emptyOutcome(), blocked: .textTooLong)
        }
        let outcome = await scrub(ocrText)
        let amounts = TransactionAIAnalyzer.amountChoices(in: outcome.text)
        var blocked: NotSentReason?
        if outcome.systemCheck != .passed {
            // 系统识别没通过哨兵、或根本没走哨兵（同步核心、手拼的 `Outcome`）：宁可默认不发；这一条先于「金额变了」「没候选」。
            blocked = .detectorUnavailable
        } else if outcome.realAmountsChanged {
            blocked = .amountsChangedByScrub
        } else if amounts.isEmpty {
            blocked = .noAmounts
        }
        return Prepared(text: outcome.text, amounts: amounts, shops: shops, scrub: outcome, blocked: blocked)
    }

    // MARK: - 一次「问掌柜 AI」的全部记录

    enum FailReason: Sendable, Equatable {
        case timeout
        /// 传输 / 握手出了错：错误的类型名（⛔ 不放错误里的字）。
        case transport(String)
    }

    /// 一次「问掌柜 AI」的全部记录。只在内存里；生产只把结构写进面包屑（`breadcrumb`）。
    struct Attempt: Sendable {
        enum Status: String, Sendable { case accepted, void, notSent = "not_sent", failed }

        var status: Status
        var notSent: NotSentReason? = nil
        var void: ScreenshotCloudPrompt.VoidReason? = nil
        var failure: FailReason? = nil
        /// 没许 / 没跑到 `prepare` 时为 nil。
        var prepared: Prepared? = nil
        var raw: ScreenshotCloudPrompt.RawFields? = nil
        /// 只有 `.accepted` 有。
        var fields: ScreenshotCloudPrompt.Fields? = nil
        var model: String? = nil
        var stopReason: AssistantCloudResponse.StopReason? = nil
        var usage: AssistantUsage? = nil
        /// 只算 `transport.send` 那一下（毫秒；出错的也记到出错那一刻）。
        var latencyMs: Int? = nil

        /// 诊断面包屑里「③ 掌柜 AI：<这里> → 本机草稿」那一段。⛔ 只有结构词：没许 / 超时 / 出错（类型名）/ 作废（原因词）/ 没发（原因词）。
        var breadcrumb: String {
            switch status {
            case .accepted:
                return "读成功"
            case .void:
                return "作废（\(self.void?.rawValue ?? "unreadable")）"
            case .notSent:
                if notSent == .notAllowed { return "没许" }
                return "没发（\(notSent?.rawValue ?? "unknown")）"
            case .failed:
                switch failure {
                case .timeout?: return "超时"
                case .transport(let name)?: return "出错（\(name)）"
                case nil: return "出错"
                }
            }
        }
    }

    // MARK: - 读

    /// 整段（许不许 → 抹信息 → 握手 → 请求 → 读回话）放进 `WalletShopRace` 赛跑，截止从许不许开始算。
    /// 超时 = `.failed(.timeout)`（赛跑赢了的那一方之后到的结果一律作废，不等）；超时那一刻 `prepare` 已经跑完的话，`prepared` 照样带上。
    func read(ocrText: String, shops: [String]) async -> Attempt {
        let transport = self.transport
        let permitted = self.permitted
        let scrub = self.scrub
        let box = PreparedBox()
        let done = await WalletShopRace.run(seconds: deadline) { () -> Attempt in
            await Self.ask(transport: transport, permitted: permitted, scrub: scrub, ocrText: ocrText, shops: shops, box: box)
        }
        return done ?? Attempt(status: .failed, failure: .timeout, prepared: box.prepared)
    }

    /// 赛跑里的活：不许就一个字节不发；许了才抹、才发。
    private static func ask(transport: any AssistantTransport,
                            permitted: @Sendable () async -> Bool,
                            scrub: @Sendable (String) async -> ScreenshotTextScrubber.Outcome,
                            ocrText: String,
                            shops: [String],
                            box: PreparedBox) async -> Attempt {
        guard await permitted() else { return Attempt(status: .notSent, notSent: .notAllowed) }
        if Task.isCancelled { return Attempt(status: .failed, failure: .timeout) }

        let prepared = await prepare(ocrText: ocrText, shops: shops, scrub: scrub)
        box.set(prepared)
        if let blocked = prepared.blocked {
            return Attempt(status: .notSent, notSent: blocked, prepared: prepared)
        }
        // 截止已到（赛跑把这一跳作废了）就别再发：到点之后才出门的请求没有人等它。
        if Task.isCancelled { return Attempt(status: .failed, failure: .timeout, prepared: prepared) }

        let request = ScreenshotCloudPrompt.request(amounts: prepared.amounts, shops: prepared.shops, text: prepared.text)
        let clock = ContinuousClock()
        let start = clock.now
        let response: AssistantCloudResponse
        do {
            response = try await transport.send(request)
        } catch {
            return Attempt(status: .failed,
                           failure: .transport(String(describing: type(of: error))),
                           prepared: prepared,
                           latencyMs: milliseconds(from: start, to: clock.now))
        }
        let latency = milliseconds(from: start, to: clock.now)

        switch ScreenshotCloudPrompt.read(response, amounts: prepared.amounts, shops: prepared.shops, text: prepared.text) {
        case .accepted(let fields, let raw):
            return Attempt(status: .accepted, prepared: prepared, raw: raw, fields: fields,
                           model: response.model, stopReason: response.stopReason, usage: response.usage,
                           latencyMs: latency)
        case .void(let reason, let raw):
            return Attempt(status: .void, void: reason, prepared: prepared, raw: raw,
                           model: response.model, stopReason: response.stopReason, usage: response.usage,
                           latencyMs: latency)
        }
    }

    private static func milliseconds(from start: ContinuousClock.Instant, to end: ContinuousClock.Instant) -> Int {
        let parts = start.duration(to: end).components
        return Int(parts.seconds) * 1000 + Int(parts.attoseconds / 1_000_000_000_000_000)
    }

    /// 赛跑超时时还能取出来的那一点进度（`prepare` 跑完没有）。只在内存里。
    private final class PreparedBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Prepared?

        func set(_ prepared: Prepared) {
            lock.lock()
            value = prepared
            lock.unlock()
        }

        var prepared: Prepared? {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }

    // MARK: - 店名单

    /// 发出去的店名单：街上开着的店去掉「其他」的 `.name`（库里存的英文规范名；用户自己开的店是他起的名字）。和刷卡定店（`WalletShopPicker.assign`）同一份口径。
    @MainActor
    static func shopNames(context: ModelContext) -> [String] {
        ShopsEngine.openShops(context: context).filter { $0.systemKey != "other" }.map(\.name)
    }

    // MARK: - 生产组装

    /// 生产用的：`RelayTransport`（与掌柜、刷卡定店共用握手）、同意 + 新卡 + 美国那一区 + 订阅的闸。
    /// `allowed` 在每一次 HTTP 请求之前现读四样（同意是「同意」、卡版本 ≥ `requiredCardRev`、同意的那一区是美国、订着）；`permitted` 是进门前那一道（`cloudPermission`，要现读店面、等订阅刷新）。
    static func live() -> ScreenshotCloudReader {
        ScreenshotCloudReader(
            transport: RelayTransport(allowed: {
                AssistantConsentStore.current == .granted
                    && AssistantConsentStore.cardRev >= ScreenshotCloudReader.requiredCardRev
                    && AssistantConsentStore.consentRegion == .us
                    && SubscriptionGate.cloudEntitled
            }),
            permitted: { await ScreenshotCloudReader.liveCloudPermission() })
    }

    private static func liveCloudPermission() async -> Bool {
        await cloudPermission(consent: { AssistantConsentStore.current },
                              cardRev: { AssistantConsentStore.cardRev },
                              consentRegion: { AssistantConsentStore.consentRegion },
                              storefront: { await ScreenshotCloudReader.liveStorefront() },
                              refreshSubscription: { await ScreenshotCloudReader.liveRefreshSubscription() },
                              entitled: { SubscriptionGate.cloudEntitled })
    }

    /// 此刻的店面国家码：现读一次 `Storefront.current`（和 `KeeperRegionStore.start` / `refreshInBackground` 读的是同一个），读到的顺手记下
    /// （内地存 "CHN"、别的国家删掉那个键；读不到不动），免得这一次之后的 `onDeviceModelAllowed` 还拿着旧店面。读不到 = nil。
    private static func liveStorefront() async -> String? {
        let current = await Storefront.current
        let countryCode = current?.countryCode
        KeeperRegionStore.noteStorefront(countryCode: countryCode)
        return countryCode
    }

    @MainActor private static func liveRefreshSubscription() async {
        await SubscriptionCenter.shared.service.refresh()
    }
}
