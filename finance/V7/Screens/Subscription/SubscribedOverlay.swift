//
//  SubscribedOverlay.swift
//  finance · v7 第三轮 · 单元 S2a —— 订上了（稿图 101 / 123 / 135；`STOverlay.subscribed`）
//
//  screens.html `101-pay-done` / `123-promo-done`：底下那一页压暗 + <div class="printed sub">
//    .lead「OPEN · 订上了 / 掌柜能联网了」→ .slot 出票口 → rc.long 订阅小票 → list 一行开关「把月费记进订阅铺」→ .btrow「看订阅」「进街区」</div>
//  kit.css：`.printed`（同 08 打印小票：暗幕、左右 34、竖向居中、出票口 240×12、小票带 0 30px 60px 的影子、.lead 离顶 90）；
//    `.printed.sub .list { width: 100% }`（.list 自己 margin-top 8）；`.printed .btrow { width: 100% }`（.btrow margin-top 12、gap 10）。
//  没有纸屑、没有「+1 章」（稿图 §3.19 第 6 条：订阅不给奖励）——所以不用设计层带纸屑和贴纸的 `STPrintedOverlay`，照它的版式自己排。
//  印什么全读订阅快照（`SubscribedSlipModel`）。开关的值在 `SubscriptionPrefs`（F8-37 默认开；稿图画的是关着）。
//  「看订阅」→ 设置里的订阅那一页（S2b；接法见 `PaywallRouting.showSubscription`）；右钮 = 收起这一层，人就在来的那一页上。
//

import SwiftUI

struct SubscribedOverlay: View {
    private let center: SubscriptionCenter

    @Environment(AppRouter.self) private var router
    @Environment(\.stEnglish) private var en

    init(center: SubscriptionCenter? = nil) { self.center = center ?? .shared }

    var body: some View {
        let model = SubscribedSlipModel.make(snapshot: center.snapshot, place: SubscribedPlace(router: router),
                                             now: StreetClock.now(), lang: en ? "en" : "zh-Hans", feeOn: center.prefs.ledgerFeeOn)
        SubscribedSlipView(model: model,
                           feeOn: Binding(get: { center.prefs.ledgerFeeOn }, set: { center.prefs.setLedgerFee($0) }),
                           onManage: {
                               router.hideOverlay()
                               PaywallRouting.showSubscription(router)
                           },
                           onDone: { router.hideOverlay() })
    }
}

/// 版式（不读环境里的路由和订阅，单看模型）。
struct SubscribedSlipView: View {
    let model: SubscribedSlipModel
    var feeOn: Binding<Bool>
    var onManage: () -> Void = {}
    var onDone: () -> Void = {}

    var body: some View {
        ZStack(alignment: .top) {
            ST.Color.scrim
            VStack(spacing: 0) {
                SubscribedSlot()
                    .zIndex(2)
                SubscribedReceipt(model: model)
                    .padding(.top, -4)
                if let fee = model.fee {
                    STList {
                        STListRow(label: fee.label, small: fee.small, toggle: feeOn)
                    }
                    .padding(.top, 8)
                }
                HStack(spacing: 10) {
                    STButton(model.manage, style: .paper, small: true, expand: true, action: onManage)
                    STButton(model.done, icon: model.doneIcon, style: .lime, small: true, expand: true, action: onDone)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
            }
            .padding(.horizontal, 34)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            SubscribedLead(top: model.leadTop, bold: model.leadBold)
        }
    }
}

/// `.printed .lead`：离顶 90，荧光黄一行小字 + 白的粗字。
private struct SubscribedLead: View {
    let top: String
    let bold: String

    var body: some View {
        VStack(spacing: 0) {
            Text(verbatim: top)
                .stType(.mono(11, lh: 1.6, em: 0.24))
                .foregroundStyle(ST.Color.lime)
            Text(verbatim: bold)
                .stType(.sans(.black, 22, lh: 1.3, em: 0.2))
                .foregroundStyle(ST.Color.white)
                .padding(.top, 4)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 90)
    }
}

/// `.printed .slot`：出票口 240×12，黑底 + 3px #3A3A40 边（白天都是黑）。
private struct SubscribedSlot: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let light = scheme == .light
        Rectangle()
            .fill(light ? ST.Color.black : ST.Color.hex(0x000000))
            .overlay(Rectangle().strokeBorder(light ? ST.Color.black : ST.Color.hex(0x3A3A40), lineWidth: 3))
            .frame(width: 240, height: 12)
    }
}

/// 订阅小票（`rc.long`）+ `.printed .rc` 的影子。
private struct SubscribedReceipt: View {
    let model: SubscribedSlipModel

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        STReceipt(head: model.head, headR: model.headR,
                  lines: model.lines.map { ($0.k, $0.v) },
                  total: model.totalValue.map { (model.totalLabel, $0) },
                  meta: [(model.metaL, model.metaR)],
                  long: true)
            .shadow(color: ST.Color.hex(0x000000, scheme == .light ? 0.35 : 0.6), radius: 30, x: 0, y: 30)
    }
}
