//
//  SubscribedOverlay.swift
//  finance · v7 第三轮 · 单元 S2a —— 订上了（稿图 101 / 123 / 135；`STOverlay.subscribed`）
//
//  screens.html `101-pay-done` / `123-promo-done`：底下那一页压暗 + <div class="printed sub">
//    .lead「OPEN · 订上了 / 掌柜能联网了」→ .slot 出票口 → rc.long 订阅小票 → list 一行开关「把月费记进订阅铺」→ .btrow「看订阅」「进街区」</div>
//  kit.css：`.printed`（同 08 打印小票：暗幕、左右 34、竖向居中、出票口 240×12、小票带 0 30px 60px 的影子、.lead 离顶 90）；
//    `.printed.sub .list { width: 100% }`（.list 自己 margin-top 8）；`.printed .btrow { width: 100% }`（.btrow margin-top 12、gap 10）。
//  没有纸屑、没有「+1 章」（稿图 §3.19 第 6 条：订阅不给奖励）——所以不用设计层带纸屑和贴纸的 `STPrintedOverlay`，照它的版式自己排；
//  排法（lead 钉顶、小票块居中且被 lead 牵着、放不下时小票滑）与 08 / 04 共用 `STPrintedOverlay.swift` 里的 `STPrintedStage` / `STPrintedBlock` / `STPrintedLead`（下一版小屏 N3，设计答复 142）。
//  印什么全读订阅快照（`SubscribedSlipModel`）。开关的值在 `SubscriptionPrefs`（F8-37 默认开；稿图画的是关着）。
//  「看订阅」→ 设置里的订阅那一页（S2b；接法见 `PaywallRouting.showSubscription`）；右钮 = 收起这一层，人就在来的那一页上。
//
//  iPhone Duo（契约 §6.3「订上了：格里放不下时小票在格里滚、两颗钮钉住」）：和出票小票 `STPrintedOverlay` 同一个写法 ——
//  暗幕铺满整个框，`STPrintedStage` 套 `STSheetRailInset`（让开条那一列），上下边 `STPrintedPlace.duoEdge`（`bottomMargin` / `topEdge`），
//  放不下时小票在块里滑、出票口和两颗钮钉住（N3 的 `STPrintedBlock`）。按族分只在值上分一次（`pane.kind != .phone`），手机 `topEdge` 传 nil、走 N3 原样。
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
/// 排法同 08 / 04 的出票层：`STPrintedStage`（lead 钉在顶上，小票块竖直居中、块顶被 lead 牵着，放不下时小票在中间滑），
/// 块 = `STPrintedBlock`（出票口 → 小票 + 开关行 → 钮），都在 `STPrintedOverlay.swift`（下一版小屏 N3，设计答复 142）。
struct SubscribedSlipView: View {
    let model: SubscribedSlipModel
    var feeOn: Binding<Bool>
    var onManage: () -> Void = {}
    var onDone: () -> Void = {}

    @Environment(\.stPane) private var pane

    var body: some View {
        let duo = pane.kind != .phone
        ZStack(alignment: .top) {
            ST.Color.scrim
            STPrintedStage(bottomMargin: duo ? STPrintedPlace.duoEdge : STPrintedPlace.currentBottomMargin(),
                           topEdge: duo ? STPrintedPlace.duoEdge : nil) {
                STPrintedBlock {
                    SubscribedMiddle(model: model, feeOn: feeOn)
                } buttons: {
                    STButton(model.manage, style: .paper, small: true, expand: true, action: onManage)
                    STButton(model.done, icon: model.doneIcon, style: .lime, small: true, expand: true, action: onDone)
                }
                .stPrintedRole(.block)
                STPrintedLead(top: model.leadTop, bold: model.leadBold)
                    .stPrintedRole(.lead)
            }
            .modifier(STSheetRailInset())
        }
    }
}

/// 块中间那段：订阅小票 + 下面一行开关（`.printed.sub .list { width: 100% }`，`.list` 自己 margin-top 8）。放不下时这一整段一起滑。
private struct SubscribedMiddle: View {
    let model: SubscribedSlipModel
    var feeOn: Binding<Bool>

    var body: some View {
        VStack(spacing: 0) {
            SubscribedReceipt(model: model)
            if let fee = model.fee {
                STList {
                    STListRow(label: fee.label, small: fee.small, toggle: feeOn)
                }
                .padding(.top, 8)
            }
        }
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
