//
//  SubscriptionManagePage.swift
//  finance · v7 第三轮 · 单元 S2b —— 设置 › 订阅（稿图 103 首月免费中 / 104 订阅中 / 106 已取消 / 107 没扣成 / 125 优惠码用着 /
//  131 没扣成 · 过了宽限期 / 132 到期了 / 133 退款了 / 134 没订过）。路由 `STRoute.subscription(.manage | .cancel)`。
//
//  screens.html `subPage(st)`：.page.full { hdrBack(设置, 订阅) · blk · (pnote.warn) · rc · (sk paper) · .compact list · (note) } + (dock.col)
//  画什么全由 `SubscriptionManageModel.make` 定；这里只摆组件、接点击。
//  动作只走 `SubscriptionService`（契约 §3.1）：取消订阅 / 继续订 / 去更新付款方式 = `showManageSubscriptions()`（苹果的管理订阅弹层，
//  回来时快照已经是新的）；兑换 = `redeemOfferCode()`；恢复 = `restore()`。⛔ 不在 App 里仿画苹果的弹层（稿图 105 / 124 不做）。
//  动作没成的落点（稿图只给了订阅页那张纸条表，设置这一页照同一张表、同一种橙边纸条）：
//  · 恢复没找到 → NOT FOUND；连不上（恢复 / 兑换 / 管理弹层没开成）→ OFFLINE；自己关掉 / 兑码那一层关了 → 什么都不说。
//  「续上」（到期 / 退款）去订阅页（S2a 的 111）：`SubscriptionNav.openPaywall`。
//  没订过（134）的「开始订阅」直接开苹果的确认订阅弹层（`purchase()`；新稿 §3.19：这一页已经写清了价钱和首月怎么算）：
//  订上了照订阅页一样摆订阅小票（`STOverlay.subscribed`）；没订成 / 等批准 / 连不上 → 页上一张橙边纸条；自己关了 → 什么都不说。
//  下一版 · 订阅前先出同意卡（POST-1.0 1.8，RULINGS H5-150；判据与出卡见 `SubscribeConsentGate`）：「开始订阅」与列表里的「兑换」动手之前先过同意的闸 ——
//  没点过同意 ⇒ 不开苹果的弹层，回掌柜频道摆同意卡（卡上记着原本要做哪一件），点了「好，可以」订阅页出来替他按；自己在设置里关掉的先记回同意再办；已同意 / 订着的照旧。
//  兑换的钮在没订过这一档上有（`SubscriptionManageModel` `.never` 档的 `tail()`），所以管；「恢复」不收钱、不管。
//

import SwiftUI
import SwiftData

struct SubscriptionManagePage: View {
    /// 进来就开苹果的管理订阅弹层（`STRoute.subscription(.cancel)`：112「怎么取消订阅」的去处条；稿图 105）。
    let opensAppleSheet: Bool

    @Environment(AppRouter.self) private var router
    @Environment(SubscriptionCenter.self) private var subscription
    @Environment(\.stEnglish) private var en
    @Environment(\.modelContext) private var context

    @State private var notice: SubscriptionManageNotice?
    @State private var busy = false
    @State private var openedAppleSheet = false

    var body: some View {
        let lang = en ? "en" : "zh-Hans"
        let feeOn = subscription.prefs.ledgerFeeOn
        // 104「已经打了 N 张」：账上真有的那几张（夹具里用快照代替，见 `SubscriptionLedger.printedCount`）。
        let model = SubscriptionManageModel.make(snapshot: subscription.snapshot, now: StreetClock.now(), lang: lang,
                                                 feeOn: feeOn, feeReceiptUndone: feeOn,
                                                 feeReceipts: SubscriptionLedger.printedCount(snapshot: subscription.snapshot, context: context))
        STPage(full: true) {
            // 返回钮照栈里上一页写：从设置进来「‹ 设置」，从会话流的去处条直接进来「‹ 掌柜」。
            // 频道读 `router.backLabelChannel`（iPhone Duo · D6）：一格 = `channel`（手机不变），两格 = 右格的频道名 ——
            // 两格里掌柜常驻左格，这一页压在掌柜层的最底下时返回 = 退掌柜栈、露右格，所以不写「掌柜」写右格的名字（契约 §3.2 末）。
            STBackHeader(back: KeeperFormat.backLabel(path: router.path, channel: router.backLabelChannel, lang: lang),
                         title: L("订阅", "Subscription", lang), onBack: { router.pop() })
            SubManageBlock(block: model.block)
            if let warn = model.warn {
                SubWarnNote(small: warn.small, text: warn.text, bold: warn.bold)
            }
            if let notice {
                SubWarnNote(small: notice.small(lang: lang), text: notice.text(lang: lang))
            }
            if let receipt = model.receipt {
                SubManageReceipt(receipt: receipt, onNotice: { router.push(.subscription(.notice)) })
            }
            // 没订过（134）：联网时话和账发给谁、先问、有用量上限（R7B；kit.css 第 1440 行 `.pwfact { margin-top: 12px }`）。
            // 摆在小票后面、掌柜那句前面；没有小票的时候（不能用首月免费 / 价钱没取到）就在同一个位置（黑块和纸条后面）。
            if let fact = model.fact {
                PaywallFact(text: fact.text, bold: fact.bold)
                    .stMargin(top: 12)
            }
            if let line = model.keeperLine {
                STKeeperBubble(line, bold: model.keeperBold, paper: true)
            }
            SubManageList(rows: model.rows, lang: lang, prefs: subscription.prefs,
                          onCancel: openAppleSheet, onRedeem: redeem, onRestore: restore,
                          onLegal: { router.push(.about) })
            if let note = model.note {
                STNote(note)
            }
            Color.clear.frame(height: model.dock == nil ? 24 : SubDock.reservedHeight)
        }
        .overlay(alignment: .bottom) {
            if let dock = model.dock {
                SubDock(dock: dock) { tapDock(dock.action) }
                    .ignoresSafeArea(.container, edges: .bottom)
            }
        }
        .task {
            guard opensAppleSheet, !openedAppleSheet else { return }
            openedAppleSheet = true
            openAppleSheet()
        }
    }

    // MARK: - 动作

    private func tapDock(_ action: SubscriptionManageModel.DockAction) {
        switch action {
        case .appleSheet: openAppleSheet()
        case .paywall: SubscriptionNav.openPaywall(router)
        case .purchase: purchase()
        }
    }

    /// 苹果的管理订阅弹层（取消 / 继续订 / 更新付款方式都在那一层）。没开成 = 连不上。
    private func openAppleSheet() {
        run { service in
            let opened = await service.showManageSubscriptions()
            return opened ? nil : .offline
        }
    }

    /// 134「开始订阅」：直接开苹果的确认订阅弹层（没点过同意的人先出同意卡，见文件头）。
    private func purchase() {
        guard clearedForStore(.purchase) else { return }
        let router = router
        run { service in
            switch await service.purchase() {
            case .subscribed:
                router.show(.subscribed)
                return nil
            case .userCancelled: return nil
            case .pending: return .waiting
            case .failed: return .notDone
            case .storeUnavailable: return .offline
            }
        }
    }

    private func redeem() {
        guard clearedForStore(.redeem) else { return }
        run { service in
            switch await service.redeemOfferCode() {
            case .redeemed, .dismissed: return nil
            case .unavailable: return .offline
            }
        }
    }

    private func restore() {
        run { service in
            switch await service.restore() {
            case .restored, .userCancelled: return nil
            case .notFound: return .notFound
            case .storeUnavailable: return .offline
            }
        }
    }

    /// 收钱的钮动手之前先过同意的闸（`SubscribeConsentGate`）：true = 往下办；false = 这一下不办（别的事正在办，或没点过同意、同意卡去摆了）。
    /// 自己在设置里关掉的先把同意记回去（同设置里那颗开关的 `.grantAndPaywall`）。
    private func clearedForStore(_ action: StoreAction) -> Bool {
        guard !busy else { return false }
        let context = context
        var hooks = SubscribeConsentGate.Hooks()
        hooks.recordConsent = { _ = SettingsConsentToggle.set(true, context: context) }
        if SubscribeConsentGate.clearToProceed(entitled: subscription.snapshot.cloudEntitled, hooks: hooks) { return true }
        SubscribeConsentGate.offerCard(action, router)
        return false
    }

    /// 一次只办一件（苹果的弹层开着的时候别的钮不再响应）；办完把结果的纸条摆出来（没话说 = 收掉上一张）。
    private func run(_ work: @escaping @MainActor (any SubscriptionService) async -> SubscriptionManageNotice?) {
        guard !busy else { return }
        busy = true
        let service = subscription.service
        Task { @MainActor in
            notice = await work(service)
            busy = false
        }
    }
}

// MARK: - 动作没成的那张纸条

/// 稿图 §3.19「订阅页上的纸条」表里设置这一页用得到的几种。
enum SubscriptionManageNotice: Equatable {
    /// 恢复购买，没找到。
    case notFound
    /// 连不上 App Store（恢复 / 兑换 / 管理订阅弹层 / 确认订阅弹层没开成）。
    case offline
    /// 134「开始订阅」没订成（同订阅页 102 的小字那一行；正文是这一页自己的：这一页没有「先不订」）。
    case notDone
    /// 134「开始订阅」等批准（同订阅页那一张）。
    case waiting

    func small(lang: String) -> String {
        switch self {
        case .notFound: return L("NOT FOUND · 这个 Apple 账户下没有订阅", "NOT FOUND · NO SUBSCRIPTION ON THIS APPLE ACCOUNT", lang)
        case .offline: return L("OFFLINE · 连不上 App Store", "OFFLINE · CAN'T REACH THE APP STORE", lang)
        case .notDone: return L("NOT DONE · 没订成 · 这次没扣钱", "NOT DONE · NOTHING WAS CHARGED", lang)
        case .waiting: return L("WAITING · 等批准 · 还没扣钱", "WAITING · NOT CHARGED YET", lang)
        }
    }

    func text(lang: String) -> String {
        switch self {
        case .notFound: return L("换一个 Apple 账户试试。", "Try a different Apple Account.", lang)
        case .offline: return L("这一步要连上 App Store 才办得了，过一会儿再试。", "This step needs the App Store. Try again in a moment.", lang)
        case .notDone: return L("掌柜先用手机自带的。想联网，再点一次「开始订阅」。",
                                "The Keeper stays on-device for now. To go online, tap Subscribe once more.", lang)
        case .waiting: return L("批了自动订上，不用再点；今天之内没消息就再试一次。",
                                "Once approved you're subscribed, no need to tap again; if nothing by tonight, try again.", lang)
        }
    }
}

// MARK: - 黑块

struct SubManageBlock: View {
    let block: SubscriptionManageModel.Block

    var body: some View {
        STBlackBlock(k: block.k, big: block.big, bigPlaceholder: block.bigPlaceholder, side: block.side,
                     capL: block.capL.map { STStripPart($0) }, capR: block.capR.map { STStripPart($0) }) {
            STTag(block.tag, style: block.tagStyle)
        }
    }
}

// MARK: - 扣款记录

struct SubManageReceipt: View {
    let receipt: SubscriptionManageModel.Receipt
    var onNotice: () -> Void

    var body: some View {
        let total: (String, String)? = {
            guard let label = receipt.totalLabel, let value = receipt.totalValue else { return nil }
            return (label, value)
        }()
        STReceipt(head: receipt.head, headR: receipt.headR, total: total) {
            ForEach(Array(receipt.rows.enumerated()), id: \.element.id) { index, row in
                SubManageReceiptLine(row: row, divider: index < receipt.rows.count - 1 || total != nil, onNotice: onNotice)
            }
        }
    }
}

/// 一行；「提醒你一次」那一行点了看通知长什么样（稿图 103 → 109）。
private struct SubManageReceiptLine: View {
    let row: SubscriptionManageModel.Row
    let divider: Bool
    var onNotice: () -> Void

    var body: some View {
        if row.opensNotice {
            Button(action: onNotice) {
                SubReceiptRow(row: row, divider: divider).contentShape(Rectangle())
            }
            .buttonStyle(STPressStyle())
        } else {
            SubReceiptRow(row: row, divider: divider)
        }
    }
}

// MARK: - 列表

struct SubManageList: View {
    let rows: [SubscriptionManageModel.ListRow]
    let lang: String
    let prefs: SubscriptionPrefs
    var onCancel: () -> Void
    var onRedeem: () -> Void
    var onRestore: () -> Void
    var onLegal: () -> Void

    var body: some View {
        STList(compact: true) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                SubManageListRow(row: row, lang: lang, prefs: prefs,
                                 onCancel: onCancel, onRedeem: onRedeem, onRestore: onRestore, onLegal: onLegal)
            }
        }
    }
}

private struct SubManageListRow: View {
    let row: SubscriptionManageModel.ListRow
    let lang: String
    let prefs: SubscriptionPrefs
    var onCancel: () -> Void
    var onRedeem: () -> Void
    var onRestore: () -> Void
    var onLegal: () -> Void

    var body: some View {
        switch row {
        case .cancel(let small):
            STListRow(label: L("取消订阅", "Cancel subscription", lang), small: small, value: "Apple", onTap: onCancel)
        case .ledgerFee(let small):
            // 「把月费记进订阅铺」：值在 `SubscriptionPrefs`（默认开，F8-37）；打不打小票归 S1。
            STListRow(label: L("把月费记进订阅铺", "Log the fee in the Subs shop", lang), small: small,
                      toggle: Binding(get: { prefs.ledgerFeeOn }, set: { prefs.setLedgerFee($0) }))
        case .codes(let small):
            STListRow(label: L("优惠码 · 恢复购买", "Promo code · Restore", lang), small: small,
                      acts: [STListAct(L("兑换", "Redeem", lang), action: onRedeem),
                             STListAct(L("恢复", "Restore", lang), action: onRestore)])
        case .legal:
            STListRow(label: L("使用条款 · 隐私政策", "Terms of Use · Privacy Policy", lang), value: L("关于", "About", lang), onTap: onLegal)
        }
    }
}
