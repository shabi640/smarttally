//
//  PaywallController.swift
//  finance · v7 第三轮 · 单元 S2a —— 订阅页上的动作：开始订阅 / 恢复购买 / 有优惠码？ / 再试一次 / 先不订
//
//  动作只走 `SubscriptionService`（契约 SUB-CONTRACT.md §3.1；⛔ 这里不碰 StoreKit）。每种结果落到哪照稿图 §3.19「订阅页上的纸条」表：
//  · 购买：订上了 → 收起、摆 101 / 123；自己在苹果的弹层上关了 → 什么都不说；等批准 → WAITING 纸条、钮变灰；
//          没过 → NOT DONE 纸条、钮变「再试一次」；连不上 → OFFLINE 纸条；
//  · 恢复：找到了 → 收起、回去说一句；没找到 → NOT FOUND 纸条；关了密码框 → 什么都不说；连不上 → OFFLINE 纸条；
//  · 兑码：兑成了（现在订着）→ 收起、摆 123；苹果的弹层关了 → 什么都不说；弹层没开成 → OFFLINE 纸条。
//  「等批准中」只在这一页当次记着（契约 §4.6 第 4 条：苹果没有查询接口）；批下来快照自己会变，页面看见订着了就照「订上了」收起。
//  怎么收起由页面注入（`onClose`）：真的那个是 `PaywallRouting.close`，单测注入记账的假的。
//

import Foundation
import Observation

@Observable @MainActor
final class PaywallController {

    let center: SubscriptionCenter
    let source: PaywallSource

    /// 钮上面那张纸条；没有 = nil（价钱没取到的 OFFLINE 那张由页模型自己从快照看出来，不记在这儿）。
    private(set) var notice: PaywallNotice?
    /// 正有一个动作在等苹果回话：别的钮先按不动。
    private(set) var busy = false
    /// 已经收起过了（只收一次）。
    private(set) var closed = false

    @ObservationIgnored var onClose: (PaywallExit) -> Void = { _ in }

    init(center: SubscriptionCenter, source: PaywallSource, notice: PaywallNotice? = nil) {
        self.center = center
        self.source = source
        self.notice = notice
    }

    // MARK: 动作

    /// 页面出现时：价钱还没取到就再取一遍（已经取到的不动，免得每次回到这一页都去问一遍苹果）。
    func appeared() async {
        guard center.snapshot.catalog != .ready else { return }
        await center.service.refresh()
    }

    func purchase() async {
        guard begin() else { return }
        defer { busy = false }
        switch await center.service.purchase() {
        case .subscribed:
            notice = nil
            close(.subscribed)
        case .userCancelled:
            notice = nil
        case .pending:
            notice = .waiting
        case .failed(let failure):
            notice = .failed(failure.reason)
        case .storeUnavailable:
            notice = .offline(.purchase)
        }
    }

    func restore() async {
        guard begin() else { return }
        defer { busy = false }
        switch await center.service.restore() {
        case .restored:
            notice = nil
            close(.restored)
        case .notFound:
            notice = .notFound
        case .userCancelled:
            break
        case .storeUnavailable:
            notice = .offline(.restore)
        }
    }

    func redeem() async {
        guard begin() else { return }
        defer { busy = false }
        switch await center.service.redeemOfferCode() {
        case .redeemed:
            notice = nil
            if center.snapshot.cloudEntitled { close(.subscribed) }
        case .dismissed:
            break
        case .unavailable:
            notice = .offline(.redeem)
        }
    }

    /// 价钱没取到时的「再试一次」：重新取一遍。
    func refresh() async {
        guard begin() else { return }
        defer { busy = false }
        await center.service.refresh()
        if case .offline? = notice { notice = nil }
    }

    /// 「先不订」/ 左上的「‹」。
    func decline() {
        close(.declined)
    }

    /// 快照变成订着了、而不是这一页自己的动作办成的（等批准的那一笔批下来了、别的设备上订的同步过来了）。
    func entitledElsewhere() {
        guard !busy, center.snapshot.cloudEntitled else { return }
        close(.subscribed)
    }

    // MARK: 内部

    private func begin() -> Bool {
        guard !busy, !closed else { return false }
        busy = true
        return true
    }

    private func close(_ exit: PaywallExit) {
        guard !closed else { return }
        closed = true
        onClose(exit)
    }
}

#if DEBUG
/// 稿图屏（102）用：接下来那张订阅页一出来就带着这张纸条。只有 `MockupScreensSUBA` 设；订阅页出现之后清掉
/// （建页面时只读不清：SwiftUI 可能把同一条路由的视图建不止一次，只有头一个的状态留得下来）。
@MainActor
enum PaywallMockup {
    static var presetNotice: PaywallNotice?
}
#endif
