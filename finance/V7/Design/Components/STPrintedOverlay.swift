//
//  STPrintedOverlay.swift —— kit.css `.printed` `.slot` `.gain` `.gain2` `.lead`（08 / 19 打印小票、04 日结单打出来）
//
//  .printed { position: absolute; inset: 0; background: --scrim; display: flex; flex-direction: column; align-items: center;
//             justify-content: center; padding: 0 34px }
//  .printed .slot { width: 240px; height: 12px; background: #000; border: 3px solid #3A3A40; margin-bottom: -4px; z-index: 2 }   ← 出票口
//                   白天：background --black; border-color --black
//  .printed .rc { width: 100%; margin-top: 0; box-shadow: 0 30px 60px rgba(0,0,0,.6) }   白天 rgba(0,0,0,.35)（+ 内描边，STReceipt 自带）
//  .printed .gain { top: 120px; right: 34px; rotate(6deg) }    .gain2 { top: 150px; left: 34px; rotate(-6deg) }   ← 「+1 章」「今天 5 章」贴纸
//  .printed .lead { top: 90px; left: 0; right: 0; text-align: center; font: 400 11px/1.6 mono; letter-spacing: .24em; color: --lime }
//  .printed .lead b { display: block; font: 900 22px/1.3; color: --white; letter-spacing: .2em; margin-top: 4px }
//  .printed .btrow { width: 100% }（两颗 sm 钮）
//  + 纸屑（STConfetti，盖在最上面）。整页盖在竖栏和掌柜条上面。
//
//  下一版 · 小屏 N3（设计答复 142，所有者已点头）：小票那一整块（出票口 + 小票 + 钮 = `STPrintedBlock`）照旧竖直居中，
//  但有 lead 时（04 收摊、101 / 123 / 135 订阅成功），块顶被 lead「牵着」：夹在 [lead 底 + 12, lead 底 + 120] 之间
//  （有左上白贴纸 `gain2` 时，下限取「lead 底 + 12」和「贴纸底 + 6」里大的那个）。lead 底 = lead 那一块在同一次排版里量出来的实际底边
//  （`STPrintedStage` 这支自定义 Layout 一遍排完，不用 onGeometryChange 排两遍）。没有 lead 的出票（08 / 19 / 113）不夹，居中一点不变。
//  夹住以后块底超过「屏底 − 底边距」（底部安全区 > 0 的机器 34，= 0 的机器 16）：出票口和两颗钮钉住，小票本体在中间滑
//  （`ViewThatFits` 二选一：放得下的那支**根本不进 ScrollView** —— 套了字形会错不到 1 个像素，候选在弹层上栽过；放不下才换成 ScrollView），
//  截口用 18 点渐隐（同弹层中段 `STSheetScrollFade` 的判据与尺寸，颜色取暗幕色 `ST.Color.scrim`）。
//  放得下、没被夹时的位置 = 原来 `VStack + .frame(maxWidth: .infinity, maxHeight: .infinity)` 居中算出的位置：y = (高 − 块高) / 2，x = (宽 − 块宽) / 2，不取整。
//  订阅成功那一层（`SubscribedOverlay`）照同一个版式，直接用这里的 `STPrintedStage` / `STPrintedBlock` / `STPrintedLead`。
//  顶上三样（lead 90、右上贴纸 120、左上贴纸 150）离顶都加 `pane.topShift`（手机 0、SE −34、iPad 兼容窗口 +16、折叠屏格 0）：块顶夹法量的是 lead 的实际底，跟着走，不另算。
//
//  iPhone Duo（`stPane.kind != .phone`；手机上下面全部不走）：版式 = 上面这套 N3，只多三样 ——
//   · 让开条那一列：暗幕和纸屑照旧铺满整个框，`STPrintedStage`（块、lead、两张贴纸）套 `STSheetRailInset`，只在格里（手机 rail == nil，两边各 0）；
//   · 格子的上下边：`STPrintedStage.bottomMargin` 和新的 `topEdge` 都取 `STPrintedPlace.duoEdge`（24，kit.css 1178 / 1180 `.duo .dpane .aibar / .dock { bottom: 24px }`，推的）：
//     块顶至少离格顶 24（手机传 nil，`STPrintedPlace.plan` 走原来的函数体）；
//   · 右上贴纸（`gain`）也当块顶的下限（`.floor`，手机仍是默认的 `.free`）：高小票放不下时块顶一定贴着下限，不让右上贴纸压在出票口 / 小票上。
//  按族分只在值上分一次（`pane.kind != .phone`），不分视图类型、不看 `compactHeight`：SE 开矮屏档以后 kind 仍是 `.phone`，照旧走手机那一支。
//  放得下就居中、放不下才滑，都由上面 N3 的 `ViewThatFits` 决定（Duo 不再「一律包 ScrollView」）。
//

import SwiftUI
import UIKit

struct STPrintedOverlay<Receipt: View, Buttons: View>: View {
    /// 收摊时顶上那行（「CLOSED · 收摊」+ 粗字「街上的灯亮了」）
    var lead: (String, String)?
    /// 右上贴纸（lime）「+1 章」/「+1 封」
    var gain: String?
    /// 左上贴纸（白）「今天 5 章」
    var gain2: String?
    var confetti: Bool = true
    var receipt: Receipt
    var buttons: Buttons

    @Environment(\.stPane) private var pane

    init(lead: (String, String)? = nil, gain: String? = nil, gain2: String? = nil, confetti: Bool = true,
         @ViewBuilder receipt: () -> Receipt, @ViewBuilder buttons: () -> Buttons) {
        self.lead = lead; self.gain = gain; self.gain2 = gain2; self.confetti = confetti
        self.receipt = receipt(); self.buttons = buttons()
    }

    var body: some View {
        let duo = pane.kind != .phone
        ZStack(alignment: .topLeading) {
            ST.Color.scrim
            STPrintedStage(bottomMargin: duo ? STPrintedPlace.duoEdge : STPrintedPlace.currentBottomMargin(),
                           topEdge: duo ? STPrintedPlace.duoEdge : nil) {
                STPrintedBlock {
                    STPrintedPaper(receipt: receipt)
                } buttons: {
                    buttons
                }
                .stPrintedRole(.block)
                if let lead {
                    STPrintedLead(top: lead.0, bold: lead.1)
                        .stPrintedRole(.lead)
                }
                if let gain {
                    STPrintedGain(text: gain, underLead: lead != nil)
                        .stPrintedRole(duo ? .floor : .free)
                }
                if let gain2 {
                    STPrintedGain2(text: gain2)
                        .stPrintedRole(.floor)
                }
            }
            .modifier(STSheetRailInset())
            if confetti { STConfetti() }
        }
    }
}

// MARK: - 块顶该在哪（纯函数，单测直接测）

/// 小票块的竖向位置与「要不要滑」（设计答复 142）。排版（`STPrintedStage`）只认这里，不另算一遍。
/// 所有数都是相对容器顶（整屏）的坐标 / 点数。
enum STPrintedPlace {
    /// 块顶离 lead 底最近 / 最远（pt）。
    static let minGap: CGFloat = 12
    static let maxGap: CGFloat = 120
    /// 左上白贴纸（`gain2`）底下至少留的（pt）。
    static let stickerGap: CGFloat = 6
    /// 块底离屏底的底边距：底部安全区 > 0（有 home 条）34，= 0（Home 键机型）16（G2：没有横条的机器收到和侧边距一样）。
    static let bottomMarginWithBar: CGFloat = 34
    static let bottomMarginWithoutBar: CGFloat = 16
    /// 放大显示的 320 上居中的大字（「Lights on」）右端伸到右上贴纸底下：顶上有大字时贴纸下移这么多（题 619 A · 第 17 处）。
    /// 没有大字的出票（113 的「+2 stamps」）不动，动了会盖住票号。
    static func gainDrop(tight: Bool, underLead: Bool) -> CGFloat { tight && underLead ? 24 : 0 }

    /// 浮点余量（同 `STSheetOverflow.tolerance`）：块底只超出这么点当放得下，免得放得下时也进滑的那支。
    static let tolerance: CGFloat = STSheetOverflow.tolerance
    /// 小票块左右各留的（kit.css `.printed { padding: 0 34px }`）。
    static let sideInset: CGFloat = 34
    /// Duo 格子的上下边（块顶离格顶至少、块底离格底至少）。kit.css 1178 / 1180 `.duo .dpane .aibar / .dock { bottom: 24px }`，推的；稿图没画放不下的样子。
    static let duoEdge: CGFloat = 24

    /// 一次排版的结果。
    struct Plan: Equatable {
        /// 块顶（相对容器顶）。
        var top: CGFloat
        /// 块的高：放得下 = 块自己的理想高；放不下 = 屏底 − 底边距 − 块顶（块里的小票滑，出票口和钮钉住）。
        var height: CGFloat
        /// 块底超出了「屏底 − 底边距」，小票要滑。
        var scrolls: Bool
    }

    /// 底边距。`safeBottom` = 底部安全区（> 0 有横条）。
    static func bottomMargin(safeBottom: CGFloat) -> CGFloat {
        safeBottom > 0 ? bottomMarginWithBar : bottomMarginWithoutBar
    }

    /// 块顶该在哪。
    /// - containerHeight：整屏高；blockHeight：块自己的理想高；
    /// - leadBottom：lead 那一块的底（nil = 没有 lead ⇒ 不夹，居中）；stickerBottom：左上白贴纸的底（nil = 没有）；
    /// - bottomMargin：底边距（`bottomMargin(safeBottom:)`）。
    /// 有 lead：块顶 = 居中的顶夹在 [下限, 上限]，下限 = max(lead 底 + 12, 贴纸底 + 6)，上限 = lead 底 + 120；下限比上限大时听下限的。
    /// 夹住以后块底（块顶 + 理想高）比「屏底 − 底边距」还低 0.5 以上 ⇒ `scrolls`，块高收成「屏底 − 底边距 − 块顶」。
    /// 没有 lead：居中，不夹，不滑，一个数都不变（y = (高 − 块高) / 2，不取整）。
    /// `topEdge`（Duo 格子用，见 `duoPlan`）：nil = 手机，走下面原来的函数体，一个数都不变。
    static func plan(containerHeight: CGFloat, blockHeight: CGFloat, leadBottom: CGFloat?, stickerBottom: CGFloat?,
                     bottomMargin: CGFloat, topEdge: CGFloat? = nil) -> Plan {
        if let topEdge {
            return duoPlan(containerHeight: containerHeight, blockHeight: blockHeight, leadBottom: leadBottom,
                           stickerBottom: stickerBottom, bottomMargin: bottomMargin, topEdge: topEdge)
        }
        let centered = (containerHeight - blockHeight) / 2
        guard let leadBottom else {
            return Plan(top: centered, height: blockHeight, scrolls: false)
        }
        let leadLowest = leadBottom + minGap
        let stickerLowest = stickerBottom.map { (b: CGFloat) -> CGFloat in b + stickerGap } ?? leadLowest
        let lowest = max(leadLowest, stickerLowest)
        let highest = leadBottom + maxGap
        let top = max(lowest, min(highest, centered))
        let room = containerHeight - bottomMargin - top
        if blockHeight > room + tolerance {
            return Plan(top: top, height: max(room, 0), scrolls: true)
        }
        return Plan(top: top, height: blockHeight, scrolls: false)
    }

    /// Duo 格子里块顶该在哪：和 `plan` 手机那一支同一套（居中的顶夹在 [下限, 上限]；块底超出 `containerHeight − bottomMargin` 就滑），区别两处：
    /// 下限还要不低于 `topEdge`（格顶留的边），且没有 lead 时有贴纸（`stickerBottom`，右上 / 左上贴纸里最低的那张的底）也当下限 = 贴纸底 + 6
    /// （手机那一支「没有 lead 不夹」是 N3 定的，Duo 的格矮，块放不下时一定会顶到贴纸上，所以要夹）。
    private static func duoPlan(containerHeight: CGFloat, blockHeight: CGFloat, leadBottom: CGFloat?, stickerBottom: CGFloat?,
                                bottomMargin: CGFloat, topEdge: CGFloat) -> Plan {
        let centered = (containerHeight - blockHeight) / 2
        var lowest = topEdge
        var highest = CGFloat.infinity
        if let leadBottom {
            let stickerLowest = stickerBottom.map { (b: CGFloat) -> CGFloat in b + stickerGap } ?? 0
            lowest = max(lowest, leadBottom + minGap, stickerLowest)
            highest = leadBottom + maxGap
        } else if let stickerBottom {
            lowest = max(lowest, stickerBottom + stickerGap)
        }
        let top = max(lowest, min(highest, centered))
        let room = containerHeight - bottomMargin - top
        if blockHeight > room + tolerance {
            return Plan(top: top, height: max(room, 0), scrolls: true)
        }
        return Plan(top: top, height: blockHeight, scrolls: false)
    }

    /// 前台窗口的底部安全区（取不到 = 0）；整个出票层忽略了安全区，从它自己的几何里读不到这个数。写法同 `KeeperConsentFit.windowTopInset`。
    @MainActor static func windowBottomInset() -> CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return (scene?.keyWindow ?? scene?.windows.first)?.safeAreaInsets.bottom ?? 0
    }

    /// 现在这台机器的底边距。
    @MainActor static func currentBottomMargin() -> CGFloat {
        bottomMargin(safeBottom: windowBottomInset())
    }
}

// MARK: - 排版：lead / 贴纸钉在顶上，小票块居中并被 lead 牵着

/// 出票层里每一块是什么（`STPrintedStage` 按它分别放）。
enum STPrintedRole: Sendable {
    /// 小票那一整块（出票口 + 小票 + 钮）：居中，有 lead 时被夹。
    case block
    /// 顶上那两行（`STPrintedLead`）：它的底决定块顶的夹法。
    case lead
    /// 左上白贴纸（`STPrintedGain2`）：它的底也是块顶的一条下限（Duo 上右上贴纸也标这个，见文件头）。
    case floor
    /// 其余（手机上的右上贴纸）：贴在左上角，只管自己。
    case free
}

struct STPrintedRoleKey: LayoutValueKey {
    static let defaultValue: STPrintedRole = .free
}

extension View {
    /// 告诉 `STPrintedStage` 这一块是什么（默认 `.free`）。
    func stPrintedRole(_ role: STPrintedRole) -> some View {
        layoutValue(key: STPrintedRoleKey.self, value: role)
    }
}

/// 出票层的排法，取代原来的 `ZStack + VStack(.frame(maxWidth/maxHeight: .infinity))`：整层撑满给它的地方；
/// 除 `.block` 外的孩子都按 ZStack(.topLeading) 的放法贴在左上角（提议 = 整层的大小，各自带着自己的 padding 往下推）；
/// `.block` 竖直居中，有 lead 时按 `STPrintedPlace.plan` 夹，放不下时只给它「屏底 − 底边距 − 块顶」那么高（里面的 `ViewThatFits` 见了就换成小票能滑的那支）。
/// lead 底 / 贴纸底 = 它们自己报出来的高（带着顶上的 padding），和块在同一次 `placeSubviews` 里量。
struct STPrintedStage: Layout {
    /// 块底离屏底的最小距离（`STPrintedPlace.bottomMargin`）。
    var bottomMargin: CGFloat
    /// 块顶离屏顶的最小距离（Duo 格子用，`STPrintedPlace.duoEdge`）；nil = 手机，`STPrintedPlace.plan` 走原来的函数体。
    var topEdge: CGFloat? = nil

    private static func finite(_ v: CGFloat?) -> CGFloat? {
        guard let v, v.isFinite else { return nil }
        return v
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.first(where: { $0[STPrintedRoleKey.self] == .block })?.sizeThatFits(.unspecified) ?? .zero
        return CGSize(width: Self.finite(proposal.width) ?? ideal.width, height: Self.finite(proposal.height) ?? ideal.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var block: LayoutSubview? = nil
        var leadBottom: CGFloat? = nil
        var stickerBottom: CGFloat? = nil
        for sv in subviews {
            switch sv[STPrintedRoleKey.self] {
            case .block:
                block = sv
            case .lead:
                leadBottom = placeAtTop(sv, in: bounds)
            case .floor:
                // 手机只有左上白贴纸一个 `.floor`；Duo 上右上贴纸也是，取最低的那张的底。
                let bottom = placeAtTop(sv, in: bounds)
                stickerBottom = stickerBottom.map { (b: CGFloat) -> CGFloat in max(b, bottom) } ?? bottom
            case .free:
                placeAtTop(sv, in: bounds)
            }
        }
        guard let block else { return }
        let ideal = block.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
        let plan = STPrintedPlace.plan(containerHeight: bounds.height, blockHeight: ideal.height, leadBottom: leadBottom,
                                       stickerBottom: stickerBottom, bottomMargin: bottomMargin, topEdge: topEdge)
        // 放得下：高不给（nil = 理想高，块里不进 ScrollView）；放不下：给收过的高，块里换成小票能滑的那支。
        block.place(at: CGPoint(x: bounds.minX + (bounds.width - ideal.width) / 2, y: bounds.minY + plan.top),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: bounds.width, height: plan.scrolls ? plan.height : nil))
    }

    /// 贴在左上角（同 ZStack(.topLeading)：提议 = 整层，按它自己报的大小放）。返回它的底（相对容器顶，= 它报的高）。
    @discardableResult
    private func placeAtTop(_ sv: LayoutSubview, in bounds: CGRect) -> CGFloat {
        let size = sv.sizeThatFits(ProposedViewSize(width: bounds.width, height: bounds.height))
        sv.place(at: CGPoint(x: bounds.minX, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(size))
        return size.height
    }
}

// MARK: - 块：出票口 + 小票 + 钮

/// 出票的一整块：出票口 → 小票（`middle`）→ 钮一排（`buttons`），左右各留 34。
/// `ViewThatFits(in: .vertical)` 二选一，前一支放得下（含没人给高度时）就用前一支：
/// - `STPrintedColumn`：一个竖排，**不进 ScrollView**（= 原来的样子，逐像素同）；
/// - `STPrintedPinned`：给的高比竖排的理想高小（`STPrintedStage` 夹住后块底超出屏底时才会给），出票口和钮钉住、`middle` 在中间滑。
struct STPrintedBlock<Middle: View, Buttons: View>: View {
    var middle: Middle
    var buttons: Buttons

    init(@ViewBuilder middle: () -> Middle, @ViewBuilder buttons: () -> Buttons) {
        self.middle = middle(); self.buttons = buttons()
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            STPrintedColumn(middle: middle, buttons: buttons)
            STPrintedPinned(middle: middle, buttons: buttons)
        }
        .padding(.horizontal, STPrintedPlace.sideInset)
    }
}

/// 放得下的那支：出票口、小票（上缘钻进出票口 4 点：`.printed .slot { margin-bottom: -4px }`）、钮一排（离小票 12）。
private struct STPrintedColumn<Middle: View, Buttons: View>: View {
    var middle: Middle
    var buttons: Buttons

    var body: some View {
        VStack(spacing: 0) {
            STPrintedSlot()
                .zIndex(2)
            middle
                .padding(.top, -4)
            STPrintedButtonRow(buttons: buttons)
        }
    }
}

/// 放不下的那支：出票口和钮钉住，`middle` 放进 ScrollView（一进来停在小票顶）；ScrollView 的上缘同样钻进出票口 4 点。
private struct STPrintedPinned<Middle: View, Buttons: View>: View {
    var middle: Middle
    var buttons: Buttons

    var body: some View {
        VStack(spacing: 0) {
            STPrintedSlot()
                .zIndex(2)
            STPrintedScroll(content: middle)
                .padding(.top, -4)
            STPrintedButtonRow(buttons: buttons)
        }
    }
}

/// `.printed .slot`：出票口 240×12，黑底 + 3px #3A3A40 边（白天都是黑）。
struct STPrintedSlot: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let light = scheme == .light
        Rectangle()
            .fill(light ? ST.Color.black : ST.Color.hex(0x000000))
            .overlay(Rectangle().strokeBorder(light ? ST.Color.black : ST.Color.hex(0x3A3A40), lineWidth: 3))
            .frame(width: 240, height: 12)
    }
}

/// 钮一排（`.printed .btrow { width: 100% }`，离小票 12，两颗之间 10）。
private struct STPrintedButtonRow<Buttons: View>: View {
    var buttons: Buttons

    var body: some View {
        HStack(spacing: 10) { buttons }
            .frame(maxWidth: .infinity)
            .padding(.top, 12)
    }
}

/// 小票 + `.printed .rc` 的影子（0 30px 60px，白天 .35）。
private struct STPrintedPaper<Receipt: View>: View {
    var receipt: Receipt

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        receipt
            .shadow(color: ST.Color.hex(0x000000, scheme == .light ? 0.35 : 0.6), radius: 30, x: 0, y: 30)
    }
}

// MARK: - 放不下时小票滑

/// 放不下那支里的小票：ScrollView 撑到整屏宽（影子往两边晕，不被裁在 34 的边距里），内容照旧缩进 34；
/// 截口渐隐见 `STPrintedScrollFade`。
private struct STPrintedScroll<Content: View>: View {
    var content: Content

    var body: some View {
        ScrollView(.vertical) {
            content.padding(.horizontal, STPrintedPlace.sideInset)
        }
        .scrollBounceBehavior(.basedOnSize)
        .modifier(STPrintedScrollFade())
        .padding(.horizontal, -STPrintedPlace.sideInset)
    }
}

/// 截口渐隐：下面还有内容时下沿画一条、不在顶上时上沿画一条（判据、高度都是弹层中段那份 `STSheetScrollFade`），颜色 = 暗幕色。
/// 状态放在这里，不放进 `STPrintedScroll` 的 body。
private struct STPrintedScrollFade: ViewModifier {
    @State private var edges = STSheetScrollFade.initial(anchor: nil)

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: STSheetScrollFade.Edges.self) { geo in
                STSheetScrollFade.edges(offset: geo.contentOffset.y, contentHeight: geo.contentSize.height,
                                        containerHeight: geo.containerSize.height,
                                        insetTop: geo.contentInsets.top, insetBottom: geo.contentInsets.bottom)
            } action: { _, new in
                if new != edges { edges = new }
            }
            .overlay(alignment: .top) {
                if edges.top { STPrintedFadeBand(fadesDown: true) }
            }
            .overlay(alignment: .bottom) {
                if edges.bottom { STPrintedFadeBand(fadesDown: false) }
            }
    }
}

/// 一条渐隐：高 `STSheetScrollFade.height`（18），左右铺满，不接点击、读屏跳过。
/// `fadesDown == true` = 上沿那条（上面是暗幕色、往下渐隐成透明）；`false` = 下沿那条（上面透明、往下渐变成暗幕色）。
private struct STPrintedFadeBand: View {
    var fadesDown: Bool

    var body: some View {
        let base = ST.Color.scrim
        LinearGradient(colors: fadesDown ? [base, base.opacity(0)] : [base.opacity(0), base],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: STSheetScrollFade.height)
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - 顶上的 lead 与贴纸

/// `.printed .lead`：离顶 90，荧光黄一行小字 + 白的粗字。
struct STPrintedLead: View {
    let top: String
    let bold: String

    /// 顶上位移（SE −34、iPad 兼容窗口 +16、手机 0；折叠屏格恒 0）：离顶 90 跟着走，块顶夹法量的是 lead 的实际底，不用另改。
    @Environment(\.stPane) private var pane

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
        .padding(.top, 90 + pane.topShift)
    }
}

/// `.printed .gain`：右上 lime 贴纸（「+1 章」），离顶 120、离右 34，转 6°。
private struct STPrintedGain: View {
    let text: String
    /// 顶上有那两行大字（04 收摊）。
    var underLead = false

    @Environment(\.stPane) private var pane
    /// 放大显示的 320（题 619 A · 第 17 处 · A16）。
    @Environment(\.stTight) private var tight

    var body: some View {
        STSticker(text, lime: true).rotationEffect(.degrees(6))
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 34)
            .padding(.top, 120 + pane.topShift + STPrintedPlace.gainDrop(tight: tight, underLead: underLead))
    }
}

/// `.printed .gain2`：左上白贴纸（「今天 5 章」），离顶 150、离左 34，转 −6°。
private struct STPrintedGain2: View {
    let text: String

    @Environment(\.stPane) private var pane

    var body: some View {
        STSticker(text).rotationEffect(.degrees(-6))
            .padding(.leading, 34)
            .padding(.top, 150 + pane.topShift)
    }
}
