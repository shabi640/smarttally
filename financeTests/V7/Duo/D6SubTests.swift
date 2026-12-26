//
//  D6SubTests.swift
//  financeTests · iPhone Duo 适配 D6 前半（订阅页在折叠屏上的排法 + 订上了 + 返回字）
//
//  这一轮机器归别人用：写的时候没编译、没跑；领班统一构建时修。
//
//  ① `PaywallLayoutMode.of`：手机默认值 → `.phone`（Duo 分支不生效）；外屏 / 分屏 → `.tight`；内屏竖着撑满 / plain → `.roomy`；内屏横着撑满两格 → `.span`。
//  ② `PaywallDuoSpec.make`：每种排法每一块的数。期望值按 kit.css 行号手抄（153：第 1452–1459 行；164：第 1246–1253、1461 行），不调规格自己的公式。
//     `.roomy` / 手机那一组 = 手机代码里写的那几个数（`PaywallContent`：12 / 12 / 11 / 8 / 6 / 6），顶条离顶读格里的 `guideTop`（手机 64、竖着撑满 92）。
//  ③ `PaywallColumns` / `PaywallFlowMath`：一格一列、撑满两格两列（折痕两边的范围）、外边距折叠；`PaywallDuoFlow`（自定义布局）用真 SwiftUI 量总高。
//  ④ `SubscribedPlace`：一格逐字同原来；两格读 `router.backLabelChannel`（= 右格的频道，永远不是掌柜）。返回字 `KeeperFormat.backLabel` 两格写右格的名字。
//  ⑤ 外屏一格那一页挂进窗口记一个数（内容高 vs 窗口高，`/tmp/v7-design-probe/d6-paywall-metrics.txt`；只记数，只断言找得到滚动区）。
//
//  ⚠️ `router.backLabelChannel` 由另一位写手在 `finance/V7/Shell/Duo/AppRouter+DuoBackLabel.swift` 里定义（一格 = `channel`、两格 = `mainChannel`）；这个文件要两边合了才编得过。
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

// MARK: - 几种格（数都出自契约 §2.4、FACTS、D4-NOTES ⑧-1，没有凭感觉的）

private enum D6Pane {
    /// 条宽 84（契约 §2.4 实测）
    static let rail = STRailSpec(edge: .trailing, width: 84, toolsTop: 188)
    /// 内屏横着折痕在页面坐标里的框（D4-NOTES ⑧-1 实测：(455.5, 0, 40, 669)）
    static let crease = CGRect(x: 455.5, y: 0, width: 40, height: 669)

    /// 外屏一格（挨着条）
    static var out: STPaneMetrics {
        STPaneMetrics.duo(kind: .main, topBar: 0, rail: rail, compactHeight: true)
    }
    /// 内屏横着撑满两格
    static var span: STPaneMetrics {
        STPaneMetrics.duo(kind: .span, topBar: 0, rail: STRailSpec(edge: .trailing, width: 84, toolsTop: 138),
                          compactHeight: true, crease: crease)
    }
    /// 内屏竖着撑满整块屏（上安全区实测 82，FACTS §6.3；没有条）
    static var stacked: STPaneMetrics {
        STPaneMetrics.duo(kind: .main, topBar: 82, rail: nil, compactHeight: true)
    }
}

// MARK: - 自定义布局的探针（用真 SwiftUI 量总高）

/// 一块高 `height`、宽随给的（`Color.clear`）。
private struct D6Block: View {
    let height: CGFloat
    var body: some View { Color.clear.frame(height: height) }
}

private struct D6FlowProbe: View {
    let mode: PaywallLayoutMode
    let crease: CGRect?
    let rightHeight: CGFloat

    var body: some View {
        PaywallDuoFlow(mode: mode, leading: 16, trailing: 12, crease: crease) {
            D6Block(height: 30).stMargin(top: 20).paywallColumn(.left)
            D6Block(height: 100).stMargin(top: 12).paywallColumn(.left)
            D6Block(height: 12).stMargin(top: 92).paywallColumn(.right)
            D6Block(height: rightHeight).stMargin(top: 16).paywallColumn(.right)
        }
    }
}

/// 外屏一格挂进窗口用的探针：订阅页的架子 + 页面要的环境（语言 / 外观 / `\.stPane`）。
private struct D6PaywallProbe: View {
    let model: PaywallPageModel
    let metrics: STPaneMetrics
    let scheme: ColorScheme
    let en: Bool

    var body: some View {
        PaywallScaffold(model: model)
            .environment(\.colorScheme, scheme)
            .environment(\.stEnglish, en)
            .environment(\.stPane, metrics)
    }
}

// MARK: - 套件

@MainActor
@Suite("D6 · 订阅页 / 订上了 / 返回字 在 Duo 上", .serialized, .v7Serial)
struct D6SubTests {

    // MARK: ① 排法

    @Test func phoneDefaultsSelectThePhonePath() {
        let pane = EnvironmentValues().stPane
        #expect(pane.kind == .phone)
        #expect(PaywallLayoutMode.of(pane) == .phone)
        #expect(PaywallLayoutMode.of(STPaneMetrics.phone) == .phone)
    }

    @Test func modeOfEachDuoCell() {
        #expect(PaywallLayoutMode.of(D6Pane.out) == .tight)
        #expect(PaywallLayoutMode.of(D6Pane.span) == .span)
        #expect(PaywallLayoutMode.of(D6Pane.stacked) == .roomy)
        // 分屏左（条在 leading）也是挨着条的一格
        let splitLeft = STPaneMetrics.duo(kind: .main, topBar: 0, rail: STRailSpec(edge: .leading, width: 84, toolsTop: 138), compactHeight: true)
        #expect(PaywallLayoutMode.of(splitLeft) == .tight)
        // plain 兜底：一格、顶上有横状态栏、没有条
        let plain = STPaneMetrics.duo(kind: .main, topBar: 54, rail: nil, compactHeight: true)
        #expect(PaywallLayoutMode.of(plain) == .roomy)
    }

    // MARK: ② 数

    /// 手机代码里写的数（`PaywallContent` / `PaywallScaffold`）：顶条 64、黑块 12、小票 12、小标题 11、说明 8、自动续 6、链接 6；小标签 10pt 换行、说明 10.5 / 1.6、自动续 10 / 1.6 / .04。
    @Test func phoneAndRoomyShareThePhoneNumbers() {
        for pane in [STPaneMetrics.phone, D6Pane.stacked] {
            let s = PaywallDuoSpec.make(pane: pane, english: false)
            #expect(s.hidesLeadTag == false)
            #expect(s.blockTop == 12)
            #expect(s.blockCompact == false)
            #expect(s.receiptTop == 12)
            #expect(s.rowPadV == 4)
            #expect(s.showsRowSub == true)
            #expect(s.showsReceiptMeta == true)
            #expect(s.kickerTop == 11)
            #expect(s.chipSize == 10)
            #expect(s.chipHPad == 11)
            #expect(s.chipVPad == 8)
            #expect(s.chipsScroll == false)
            #expect(s.factTop == 8)
            #expect(s.factSize == 10.5)
            #expect(s.factLine == 1.6)
            #expect(s.noteTop == 6)
            #expect(s.noteSize == 10)
            #expect(s.noteLine == 1.6)
            #expect(s.noteTracking == 0.04)
            #expect(s.linksTop == 6)
            #expect(s.linksLeading == false)
            #expect(s.captionSize == 10)
            #expect(s.captionTracking == 0.04)
        }
        // 英文在手机 / 竖着撑满里不变
        #expect(PaywallDuoSpec.make(pane: .phone, english: true) == PaywallDuoSpec.make(pane: .phone, english: false))
    }

    /// 顶条离顶读格里的 `guideTop`：手机 64；竖着撑满 = 64 − 54 + 上安全区 82 = 92。
    @Test func roomyGuideTopFollowsThePane() {
        #expect(PaywallDuoSpec.make(pane: .phone, english: false).guideTop == 64)
        #expect(D6Pane.stacked.guideTop == 92)
        #expect(PaywallDuoSpec.make(pane: D6Pane.stacked, english: false).guideTop == 92)
    }

    /// 153（kit.css 第 1236、1452–1459、1297、1239、1242–1243、1299–1300、1462 行）。
    @Test func tightSpecFollowsMockup153() {
        let zh = PaywallDuoSpec.make(pane: D6Pane.out, english: false)
        #expect(zh.mode == .tight)
        #expect(zh.guideTop == 8)
        #expect(zh.hidesLeadTag == false)
        #expect(zh.blockTop == 8)
        #expect(zh.blockCompact == true)
        #expect(zh.receiptTop == 8)
        #expect(zh.rowPadV == 4)
        #expect(zh.showsRowSub == false)
        #expect(zh.showsReceiptMeta == false)
        #expect(zh.kickerTop == 8)
        #expect(zh.chipsScroll == true)
        #expect(zh.chipSize == 10)
        #expect(zh.factTop == 6)
        #expect(zh.factSize == 10.5)
        #expect(zh.factLine == 1.5)
        #expect(zh.noteTop == 4)
        #expect(zh.noteSize == 10)
        #expect(zh.noteTracking == 0.04)
        #expect(zh.linksTop == 4)
        #expect(zh.linksLeading == false)
        #expect(zh.captionSize == 10)
        #expect(zh.captionTracking == 0.04)

        let en = PaywallDuoSpec.make(pane: D6Pane.out, english: true)
        #expect(en.hidesLeadTag == true)                // 第 1299 行
        #expect(en.factSize == 10)                      // 第 1462 行
        #expect(en.factLine == 1.5)
        #expect(en.noteSize == 9.5)                     // 第 1459 行
        #expect(en.noteTracking == 0)
        #expect(en.captionSize == 9.5)                  // 第 1300 行
        #expect(en.captionTracking == 0)
        // 中英文别的数一样
        var enAsZh = en
        enAsZh.hidesLeadTag = zh.hidesLeadTag
        enAsZh.factSize = zh.factSize
        enAsZh.noteSize = zh.noteSize
        enAsZh.noteTracking = zh.noteTracking
        enAsZh.captionSize = zh.captionSize
        enAsZh.captionTracking = zh.captionTracking
        #expect(enAsZh == zh)
    }

    /// 164（kit.css 第 1247、1249–1252、1461 行）：右半的几样放大；左半价钱和小票照手机的数。
    @Test func spanSpecFollowsMockup164() {
        for en in [false, true] {
            let s = PaywallDuoSpec.make(pane: D6Pane.span, english: en)
            #expect(s.mode == .span)
            #expect(s.guideTop == 20)
            #expect(s.hidesLeadTag == false)
            #expect(s.blockTop == 12)
            #expect(s.blockCompact == false)
            #expect(s.receiptTop == 12)
            #expect(s.rowPadV == 4)
            #expect(s.showsRowSub == true)
            #expect(s.showsReceiptMeta == true)
            #expect(s.kickerTop == 92)
            #expect(s.chipSize == 12)
            #expect(s.chipHPad == 14)                   // padding 12 + 边 2
            #expect(s.chipVPad == 10)                   // padding 8 + 边 2
            #expect(s.chipsScroll == false)
            #expect(s.factTop == 16)
            #expect(s.factSize == 12)
            #expect(s.factLine == 1.7)
            #expect(s.noteTop == 18)
            #expect(s.noteSize == 11)
            #expect(s.noteLine == 1.8)
            #expect(s.noteTracking == 0.04)
            #expect(s.linksTop == 14)
            #expect(s.linksLeading == true)
            #expect(s.captionSize == 10)
        }
    }

    /// 钮那一栏撑满两格时只在右半：左边距 = 折痕右缘；别的排法 / 别的字段原样。
    @Test func dockPaneMovesOnlyInSpan() {
        let span = D6Pane.span
        let moved = PaywallDuoSpec.dockPane(span)
        #expect(moved.pageLeading == 495.5)
        #expect(moved.pageTrailing == span.pageTrailing)
        #expect(moved.dockBottom == span.dockBottom)
        #expect(moved.kind == .span)
        #expect(PaywallDuoSpec.dockPane(D6Pane.out) == D6Pane.out)
        #expect(PaywallDuoSpec.dockPane(D6Pane.stacked) == D6Pane.stacked)
        #expect(PaywallDuoSpec.dockPane(.phone) == .phone)
    }

    // MARK: ③ 列与流

    @Test func pageMarginsOfTheDuoCellsAreWhatTheMockupSays() {
        // 153：`.duo.out .ob.pw { padding: 0 12px 0 16px }`（第 1235 行）
        #expect(D6Pane.out.pageLeading == 16)
        #expect(D6Pane.out.pageTrailing == 12)
        // 164 右半右边距 12（第 1248 行）
        #expect(D6Pane.span.pageTrailing == 12)
        #expect(D6Pane.span.crease == D6Pane.crease)
    }

    @Test func columnsOfOneCell() {
        let out = PaywallColumns.make(mode: .tight, leading: 16, trailing: 12, crease: nil, width: 382)
        #expect(out.left == PaywallColumns.Strip(x: 16, width: 354))
        #expect(out.right == nil)
        #expect(out.strip(for: .right) == out.left)         // 一格时两列并成一列
    }

    @Test func columnsOfTheSpannedPage() {
        let c = PaywallColumns.make(mode: .span, leading: 16, trailing: 12, crease: D6Pane.crease, width: 867)
        // 左半 [22, 折痕左缘 455.5]；右半 [折痕右缘 495.5, 867 − 12]
        #expect(c.left == PaywallColumns.Strip(x: 22, width: 433.5))
        #expect(c.right == PaywallColumns.Strip(x: 495.5, width: 359.5))
        #expect(c.strip(for: .left) == c.left)
        #expect(c.strip(for: .right) == c.right)
        // 折痕两边内容离折痕框都是 0（折痕框自己带的 20 就是稿图的 20）
        #expect((c.left.x + c.left.width) == D6Pane.crease.minX)
        #expect(c.right?.x == D6Pane.crease.maxX)
    }

    @Test func columnsWithoutCreaseFallBackToTheMiddle() {
        let c = PaywallColumns.make(mode: .span, leading: 16, trailing: 12, crease: nil, width: 800)
        #expect(c.left == PaywallColumns.Strip(x: 22, width: 400 - 20 - 22))
        #expect(c.right == PaywallColumns.Strip(x: 420, width: 800 - 12 - 420))
    }

    @Test func flowStacksOneColumnAndCollapsesMargins() {
        let columns = PaywallColumns.make(mode: .tight, leading: 16, trailing: 12, crease: nil, width: 382)
        let out = PaywallFlowMath.arrange(columns: columns, inputs: [
            PaywallFlowInput(column: .left, top: 8, bottom: 0, size: CGSize(width: 0, height: 30)),
            PaywallFlowInput(column: .right, top: 10, bottom: 6, size: CGSize(width: 0, height: 20)),   // 一格时不看声明的左右
            PaywallFlowInput(column: .left, top: 8, bottom: 0, size: CGSize(width: 0, height: 10)),     // 6 与 8 折叠成 8
        ])
        #expect(out.frames.map(\.minY) == [8, 48, 76])           // 8 · 8+30+10 · 48+20+8（6 与 8 折叠成 8）
        #expect(out.frames.allSatisfy { $0.minX == 16 && $0.width == 354 })
        #expect(out.height == 86)                                 // 76 + 10 + 最后一块的下外边距 0
    }

    @Test func flowKeepsTwoColumnsApart() {
        let columns = PaywallColumns.make(mode: .span, leading: 16, trailing: 12, crease: D6Pane.crease, width: 867)
        let out = PaywallFlowMath.arrange(columns: columns, inputs: [
            PaywallFlowInput(column: .left, top: 20, bottom: 0, size: CGSize(width: 0, height: 30)),
            PaywallFlowInput(column: .left, top: 12, bottom: 0, size: CGSize(width: 0, height: 100)),
            PaywallFlowInput(column: .right, top: 92, bottom: 0, size: CGSize(width: 0, height: 12)),
            PaywallFlowInput(column: .right, top: 16, bottom: 0, size: CGSize(width: 0, height: 100)),
        ])
        #expect(out.frames.map(\.minY) == [20, 62, 92, 120])
        #expect(out.frames.map(\.minX) == [22, 22, 495.5, 495.5])
        #expect(out.frames.map(\.width) == [433.5, 433.5, 359.5, 359.5])
        #expect(out.height == 220)                                // 右列高：120 + 100
    }

    @Test func flowMarginCollapseFollowsStFlow() {
        let columns = PaywallColumns.make(mode: .roomy, leading: 0, trailing: 0, crease: nil, width: 100)
        func ys(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat)) -> [CGFloat] {
            PaywallFlowMath.arrange(columns: columns, inputs: [
                PaywallFlowInput(column: .left, top: a.0, bottom: a.1, size: CGSize(width: 0, height: 10)),
                PaywallFlowInput(column: .left, top: b.0, bottom: b.1, size: CGSize(width: 0, height: 10)),
            ]).frames.map(\.minY)
        }
        #expect(ys((0, 6), (8, 0)) == [0, 18])         // 都正取大：max(6, 8) = 8
        #expect(ys((0, 6), (-2, 0)) == [0, 14])        // 一正一负相加：6 − 2 = 4
        #expect(ys((0, -3), (-1, 0)) == [0, 7])        // 都负取小：−3，10 − 3 = 7
        #expect(PaywallFlowMath.arrange(columns: columns, inputs: []).height == 0)
    }

    /// 自定义布局本身（`layoutValue` 读得对、两列取高的那一列）：同一组子视图，一格 = 一列叠起来，撑满两格 = 两列取高。
    @Test func flowLayoutMeasuresOneColumnAndTwoColumns() {
        func height(_ mode: PaywallLayoutMode, crease: CGRect?, width: CGFloat, right: CGFloat) -> CGFloat {
            let host = UIHostingController(rootView: D6FlowProbe(mode: mode, crease: crease, rightHeight: right).frame(width: width))
            return host.sizeThatFits(in: CGSize(width: width, height: 10_000)).height
        }
        // 一格：20 + 30 + 12 + 100 + 92 + 12 + 16 + 100 = 382
        #expect(height(.roomy, crease: nil, width: 400, right: 100) == 382)
        // 撑满两格：左列 20 + 30 + 12 + 100 = 162；右列 92 + 12 + 16 + 100 = 220 → 取高
        #expect(height(.span, crease: D6Pane.crease, width: 867, right: 100) == 220)
        // 右列矮时取左列
        #expect(height(.span, crease: D6Pane.crease, width: 867, right: 10) == 162)
    }

    // MARK: ④ SubscribedPlace · 返回字

    @Test func placeOnOnePaneIsTheOriginalRule() {
        let router = AppRouter()
        #expect(SubscribedPlace(router: router) == .street)
        router.go(.keeper)
        #expect(SubscribedPlace(router: router) == .keeper)
        router.go(.ledger)
        #expect(SubscribedPlace(router: router) == .elsewhere)
        router.go(.street)
        router.path = [.settings]
        #expect(SubscribedPlace(router: router) == .settings)
        router.path = [.settings, .subscription(.manage)]
        #expect(SubscribedPlace(router: router) == .subscription)
        router.path = [.about]
        #expect(SubscribedPlace(router: router) == .elsewhere)
    }

    @Test func placeOnTwoPanesReadsTheRightPane() {
        let router = AppRouter()
        router.setArrangement(.dual)
        #expect(router.backLabelChannel == router.mainChannel)
        // 右格是街区、栈空 → 进街区
        #expect(SubscribedPlace(router: router) == .street)
        // 右格是账本 / 告示 → 好
        router.go(.ledger)
        #expect(SubscribedPlace(router: router) == .elsewhere)
        router.go(.board)
        #expect(SubscribedPlace(router: router) == .elsewhere)
        router.go(.street)
        #expect(SubscribedPlace(router: router) == .street)
    }

    /// 订阅页在掌柜层：收起（掌柜栈退空、层收起）后落在右格那一栈上；一格时同样的状态是 `.keeper`。
    @Test func placeAfterThePaywallClosesInTheKeeperLayer() {
        let router = AppRouter()
        router.setArrangement(.dual)
        router.setPath([.paywall(.link)], for: .keeper)
        #expect(router.keeperLayerShown)
        #expect(router.path == [.paywall(.link)])
        // 订阅页收起：`PaywallRouting.close` 把它从当前栈上拿掉
        router.setPath([], for: .keeper)
        #expect(router.keeperLayerShown == false)
        #expect(SubscribedPlace(router: router) == .street)

        // 设置压着订阅页：收起后栈顶是设置
        router.setPath([.settings], for: .keeper)
        #expect(SubscribedPlace(router: router) == .settings)
        // 设置 › 订阅压着订阅页
        router.setPath([.settings, .subscription(.manage)], for: .keeper)
        #expect(SubscribedPlace(router: router) == .subscription)
    }

    /// 同一个路由状态：一格在掌柜频道根页是 `.keeper`「回掌柜」，合上再打开（两格）就是 `.street`「进街区」—— 掌柜常驻左格，关掉小票露出来的是右格。
    @Test func sameStateReadsKeeperOnOnePaneAndStreetOnTwo() {
        let router = AppRouter()
        router.go(.keeper)
        #expect(SubscribedPlace(router: router) == .keeper)
        router.setArrangement(.dual)
        #expect(SubscribedPlace(router: router) == .street)
    }

    /// 这一拍预约了掌柜栈（`go(.keeper)` 之后、`push` 之前）：`channel` 会短暂读成 `.keeper`，`backLabelChannel` 仍是右格 ⇒ 不会落到 `.keeper`。
    @Test func reservationBeatDoesNotMakeItKeeper() {
        let router = AppRouter()
        router.setArrangement(.dual)
        router.go(.keeper)
        #expect(router.channel == .keeper)
        #expect(SubscribedPlace(router: router) == .street)
    }

    /// 返回字：订阅页 / 设置 › 订阅压在掌柜层最底下时，一格写「掌柜」、两格写右格的频道名（契约 §3.2 末）。
    @Test func backLabelWritesTheRightPaneOnTwoPanes() {
        let one = AppRouter()
        one.go(.keeper)
        one.path = [.paywall(.link)]
        #expect(KeeperFormat.backLabel(path: one.path, channel: one.backLabelChannel, lang: "zh-Hans") == "掌柜")
        #expect(KeeperFormat.backLabel(path: one.path, channel: one.backLabelChannel, lang: "en") == "Keeper")

        let two = AppRouter()
        two.setArrangement(.dual)
        two.setPath([.paywall(.link)], for: .keeper)
        #expect(two.channel == .keeper)                         // App 格显示的是掌柜层
        #expect(KeeperFormat.backLabel(path: two.path, channel: two.backLabelChannel, lang: "zh-Hans") == "街区")
        #expect(KeeperFormat.backLabel(path: two.path, channel: two.backLabelChannel, lang: "en") == "Street")
        two.go(.ledger)
        two.setPath([.subscription(.manage)], for: .keeper)
        #expect(KeeperFormat.backLabel(path: two.path, channel: two.backLabelChannel, lang: "zh-Hans") == "账本")
    }

    /// 两处写死「掌柜」的对照板改读 `backLabelChannel` 的频道名：一格（它们永远在掌柜栈）仍是「掌柜 / Keeper」。
    @Test func stateBoardsBackLabelStaysKeeperOnOnePane() {
        let router = AppRouter()
        router.go(.keeper)
        router.path = [.subscription(.boardSettings)]
        #expect(router.backLabelChannel.title(english: false) == "掌柜")
        #expect(router.backLabelChannel.title(english: true) == "Keeper")
    }

    // MARK: 订上了小票用的数

    /// 订上了在 Duo 格里照 `STPrintedOverlay` 的 Duo 那一支放（`STPrintedStage` 的 `topEdge` / `bottomMargin` = `STPrintedPlace.duoEdge`，没有贴纸、有 `lead`）：
    /// 块顶 = lead 底 + 12（放得下就居中、不比它高），放不下块底离格底 24；手机（`topEdge` nil）不推。
    @Test func subscribedSlipUsesThePrintedOverlayNumbers() {
        // Duo 一格 / 撑满两格 / 竖着撑满都是矮格（契约 §6.1 D4 的两条）
        #expect(D6Pane.out.compactHeight)
        #expect(D6Pane.span.compactHeight)
        #expect(D6Pane.stacked.compactHeight)
        // 手机默认不矮
        #expect(STPaneMetrics.phone.compactHeight == false)
        // 上下边
        #expect(STPrintedPlace.duoEdge == 24)
        let lead: CGFloat = 90 + 11 * 1.6 + 4 + 22 * 1.3            // lead 的排版底 140.2（顶 90 + 两行字）
        let edge = STPrintedPlace.duoEdge
        // 外屏一格（678 高）：块 300 高放得下 ⇒ 居中 (678 − 300) / 2 = 189（在 lead 底 + 12 = 152.2 下面，不被推）
        let fits = STPrintedPlace.plan(containerHeight: 678, blockHeight: 300, leadBottom: lead, stickerBottom: nil,
                                       bottomMargin: edge, topEdge: edge)
        #expect(fits.top == 189 && !fits.scrolls, "放得下：居中")
        // 块 600 高放不下 ⇒ 顶贴着 lead 底 + 12、块底离格底 24、小票滑
        let tall = STPrintedPlace.plan(containerHeight: 678, blockHeight: 600, leadBottom: lead, stickerBottom: nil,
                                       bottomMargin: edge, topEdge: edge)
        #expect(tall.top == lead + 12 && tall.scrolls, "放不下：顶在 lead 底 + 12，小票滑")
        #expect(abs(tall.top + tall.height - (678 - edge)) < 0.001, "块底离格底 24")
        // 手机（`topEdge` nil）：居中 (874 − 600) / 2 = 137 比 lead 底 + 12 = 152.2 还靠上 ⇒ 被夹到 152.2，放得下、不滑
        let phone = STPrintedPlace.plan(containerHeight: 874, blockHeight: 600, leadBottom: lead, stickerBottom: nil, bottomMargin: 34)
        #expect(phone.top == lead + 12 && !phone.scrolls, "手机：N3 的夹法，没动")
    }

    // MARK: ⑤ 外屏一格挂进窗口记一个数

    /// 外屏一格（382 × 678：外屏 466 × 678 去掉 84 的条，D5PageTests 同款）里订阅页的内容高与窗口高。
    /// 只记数、不断言放不放得下：稿图 153 说「整页一屏放得下」，真数以这里记的为准，放不下时领班再定怎么办。
    /// 记在 `/tmp/v7-design-probe/d6-paywall-metrics.txt`（每次重跑覆盖同一行）。
    @Test func outCellPaywallRecordsContentHeight() async throws {
        let savedApp = AppLanguage.testOverride
        let savedST = ST.languageOverride
        AppLanguage.testOverride = "zh-Hans"
        ST.languageOverride = false
        defer {
            AppLanguage.testOverride = savedApp
            ST.languageOverride = savedST
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first else { return }          // 没有场景（纯逻辑测试宿主）就不测
        let model = PaywallPageModel.make(snapshot: SubscriptionFixture.never.snapshot, source: .onboarding, notice: nil,
                                          backLabel: "街区", now: MockupFixture.date(2026, 11, 1, 9, 41), lang: "zh-Hans")
        let size = CGSize(width: 382, height: 678)
        let sceneHeight = scene.effectiveGeometry.coordinateSpace.bounds.height
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: sceneHeight - size.height, width: size.width, height: size.height)
        window.overrideUserInterfaceStyle = .light
        let vc = UIHostingController(rootView: D6PaywallProbe(model: model, metrics: D6Pane.out, scheme: .light, en: false))
        vc.view.backgroundColor = .clear
        window.rootViewController = vc
        window.isHidden = false
        window.layoutIfNeeded()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        func scrollView() -> UIScrollView? {
            var best: UIScrollView?
            var bestArea: CGFloat = 0
            func walk(_ v: UIView) {
                if let s = v as? UIScrollView {
                    let area = s.bounds.width * s.bounds.height
                    if area > bestArea { best = s; bestArea = area }
                }
                for sub in v.subviews { walk(sub) }
            }
            walk(window)
            return best
        }

        // 等内容高连续 3 次读数不变（每 50 ms 一次，最多 1.5 秒）
        var last: CGFloat = -1
        var same = 0
        for _ in 0..<30 {
            window.layoutIfNeeded()
            let h = scrollView()?.contentSize.height ?? 0
            same = (h == last && h > 0) ? same + 1 : 0
            last = h
            if same >= 3 { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        let scroll = scrollView()
        #expect(scroll != nil)
        let line = "d6-paywall-out-light-zh · window \(size.width)×\(size.height) · scroll bounds.h \(scroll?.bounds.height ?? 0) content.h \(scroll?.contentSize.height ?? 0)"
        let dir = URL(fileURLWithPath: "/tmp/v7-design-probe")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? (line + "\n").write(to: dir.appendingPathComponent("d6-paywall-metrics.txt"), atomically: true, encoding: .utf8)
    }
}
