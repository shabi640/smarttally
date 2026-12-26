//
//  STChannelHeader.swift —— kit.js `chh({ no, title, sub, right })` / kit.css `.chh`
//
//  .chh { padding-top: 60px; display: flex; align-items: flex-end; justify-content: space-between; gap: 10px }
//  .chh .no { font: 400 11px/1 mono; letter-spacing: .28em; color: --lime-text; margin-bottom: 8px }   「CH·01」
//  .chh h1 { font: 900 38px/1; letter-spacing: -.01em }               英文 34px
//  .chh .sub { font: 400 11px/1.4 mono; color: --ink-2; margin-top: 7px; letter-spacing: .04em; nowrap }  英文 0
//  .chh .r { text-align: right; flex: none; padding-bottom: 2px }
//  ⚠️ padding-top 60 是从屏幕顶量的（含 54 的状态栏）：页面要贴屏幕顶放（忽略顶部安全区）。
//  副标题（D2）：照稿不折行；但 CSS 里不折行的副标题太长时会把右边的钮挤出屏（63 屏稿图就是这样）⇒ 右边先拿够自己的宽，
//  副标题在剩下的宽里一行放不下就截成「…」。理想宽（ViewThatFits 量的）仍是整句，U4 账本页眉按理想宽退档的做法照旧有效。
//  下一版 · 小屏（设计 DA §4 #4 / §5 03 中 + D1 Q5，设计所有者已点头）：「…」是真坏了 ⇒ 不再截：副标题在剩下的宽里一行放不下就**折成两行、只在「 · 」处断**
//  （`STFoldText`：一行放得下 = 原来那个 Text 一个像素不变，放不下才一段一段摆；「·」留在上一行行尾；页头高一行 15.4 = 11 × 1.4；
//  右边那块照旧和最后一行底对齐）。402 及更宽上只有原来要截「…」的那几处会变（09 英）；K2 那一支（伸进竖栏空当）不动。
//  窄屏（`\.stNarrow`，窗口宽 < 402）另有一条：外层 ViewThatFits / 页眉退档量「放得下」时按**两行**量（`narrowestLeft`：折成两行最窄要多宽），
//  所以 10 / 63 页眉的「· 21 封」、03 夜间页眉英文三档在窄屏上不再为了少一行被整段扔掉；402 及更宽照旧按一行量（63 中仍退一档、63 英仍退两档）。
//  溢出（K2）：Chrome 里 `.chh` 放不下时左边不缩到 min-content（= 不折行的整句副标题）以下，右边紧跟着排、整行往右溢出
//  （.page 右边 62 的内边距里、竖栏 46 左边那 16 的空当）。03 夜街「11.24 TUE · 22:10 · 收摊时间」+「1,323 章」就是这样：
//  稿图 png/03-night-dark 副标题墨迹 16.5–204、章计数 215–347.5（比内容区右缘 340 多出去 7.5），D2 的截法把它截成「收摊…」。
//  ⇒ 整句 + 10 + 右边 ≤ 内容宽 + 这 16（`gutter`）时照 Chrome 排（右边紧跟副标题，伸进空当）；再长才走 D2 的截法
//  （09 英文「5 days left this week · new batch Monday」要多出 100 多，Chrome 把章数挤到竖栏底下 —— 那种照旧截）。
//  读表（`\.stPane`，小屏兼容档 开关进主线 ③；手机上读到的就是上面这些常数）：页眉顶读 `channelHeaderTop`（原来写死的 60）；
//  `gutter`：手机（`kind == .phone`）照 init 给的，别的格（折叠屏）= 页右边距 − 竖栏（格里不画竖栏就不减）。
//  Duo（D3b）贴条：`.duo .dpane.bar .chh .r .sq { display: none }` 贴着条的格里右边的方钮搬到条上（kit.css 1183 行；`right` 里的方钮走 `stSquareToRail`，
//  `STSquareButton` 在 `stPane.rail != nil` 时自己搬；章数、计数不是方钮，原地不动）。手机上 `rail == nil` ⇒ 这一行不起作用。
//

import SwiftUI

struct STChannelHeader<Right: View>: View {
    let no: String
    let title: String
    var sub: String?
    /// 整行最多能往右伸进去多少：频道根页（`.page`）右内边距 62 − 竖栏 46 = 16（kit.css `.page` / `.spine`）。
    var gutter: CGFloat
    var right: Right

    @Environment(\.stEnglish) private var en
    @Environment(\.stNarrow) private var narrow
    @Environment(\.stPane) private var pane

    init(no: String, title: String, sub: String? = nil, gutter: CGFloat = ST.M.pageTrailingWithSpine - ST.M.spineWidth,
         @ViewBuilder right: () -> Right) {
        self.no = no; self.title = title; self.sub = sub; self.gutter = gutter; self.right = right()
    }

    var body: some View {
        STChannelHeaderRow(gap: 10, gutter: pane.kind == .phone ? gutter : pane.pageTrailingWithSpine - (pane.drawsSpine ? pane.spineWidth : 0),
                           narrowestLeft: narrow ? Self.narrowestLeft(no: no, title: title, sub: sub, english: en) : nil) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "CH·\(no)")
                    .stType(.mono(11, lh: 1, em: 0.28))
                    .foregroundStyle(ST.Color.limeText)
                    .fixedSize()
                    .padding(.bottom, 8)
                Text(verbatim: title)
                    .stType(.sans(.black, en ? 34 : 38, lh: 1, em: -0.01))
                    .foregroundStyle(ST.Color.ink)
                    .lineLimit(1)
                    .fixedSize()
                if let sub {
                    STChannelHeaderSub(sub: sub, english: en)
                        .padding(.top, 7)
                }
            }
            right
                .environment(\.stSquareToRail, true)
                .fixedSize()
                .padding(.bottom, 2)
        }
        .padding(.top, pane.channelHeaderTop)
    }
}

extension STChannelHeader {
    /// 副标题的字样（`.chh .sub`）。
    static func subType(english: Bool) -> STType { .mono(11, lh: 1.4, em: english ? 0 : 0.04) }

    /// 窄屏上左边那一块（频道号 / 标题 / 副标题）折成两行（只在「 · 」处断）最窄要多宽（点）；没有副标题 / 排不进两行回 nil。
    /// 量法 `STMeasure`（CoreText；`STFlexRow` 的 min-content 同一套，比 SwiftUI 实际排出来的可能少一丝，所以多留 0.5）；
    /// 只给外层「放得下」的判断用（`STChannelHeaderRow.narrowestLeft`），真排版时副标题按 SwiftUI 实际量的宽折。
    static func narrowestLeft(no: String, title: String, sub: String?, english: Bool) -> CGFloat? {
        guard let sub else { return nil }
        let subT = subType(english: english)
        let atoms = STFold.atoms(sub)
        let widths = atoms.map { STMeasure.width($0.text, subT) }
        guard let two = STFold.narrowest(atoms: atoms, widths: widths, space: STMeasure.width(" ", subT), maxLines: 2) else { return nil }
        let noW = STMeasure.width("CH·\(no)", .mono(11, lh: 1, em: 0.28))
        let titleW = STMeasure.width(title, .sans(.black, english ? 34 : 38, lh: 1, em: -0.01))
        return max(noW, titleW, two + 0.5)
    }
}

/// 副标题：一行放得下 = 原来那个 Text（一行、`.tail` 截断留着当最后一道保险，按理想宽排，一个像素不变）；放不下 = 折成两行、只在「 · 」处断（`STFoldText`）。
struct STChannelHeaderSub: View {
    var sub: String
    var english: Bool

    var body: some View {
        let t = STChannelHeader<EmptyView>.subType(english: english)
        STFoldText(sub, style: t, naturalWrap: false,
                   original: Text(verbatim: sub).stType(t).lineLimit(1).truncationMode(.tail))
            .foregroundStyle(ST.Color.ink2)
    }
}

extension STChannelHeader where Right == EmptyView {
    init(no: String, title: String, sub: String? = nil) {
        self.init(no: no, title: title, sub: sub) { EmptyView() }
    }
}

/// `.chh` 的 flex（左 = 频道号 / 标题 / 副标题，右 = 右边那件（可以没有）；底对齐）。见文件头「溢出」。
/// 理想宽 = 左（整句）+ gap + 右 —— ViewThatFits 退档按它量，和原来的 HStack 一样。
struct STChannelHeaderRow: Layout {
    var gap: CGFloat
    var gutter: CGFloat
    /// 窄屏：左边那一块折成两行最窄要多宽（`STChannelHeader.narrowestLeft`）。给了就让「理想宽」按它量（外层 ViewThatFits 退档按两行放得下算）；
    /// 排版（`plan`）仍按一行的整句判 K2 / 截断，不受它影响。nil = 原样（402 及更宽永远是 nil）。
    var narrowestLeft: CGFloat? = nil

    private struct Plan { var leftW: CGFloat; var rightX: CGFloat; var leftH: CGFloat; var rightH: CGFloat }

    private func ideal(_ subviews: Subviews) -> CGFloat {
        var w = subviews.map { $0.sizeThatFits(.unspecified).width }
        if let narrowestLeft, !w.isEmpty { w[0] = min(w[0], narrowestLeft) }
        return w.reduce(0, +) + gap * CGFloat(max(0, w.count - 1))
    }

    private func plan(_ W: CGFloat?, _ subviews: Subviews) -> Plan {
        guard let first = subviews.first else { return Plan(leftW: 0, rightX: 0, leftH: 0, rightH: 0) }
        let leftIdeal = first.sizeThatFits(.unspecified).width
        let right = subviews.count > 1 ? subviews[1].sizeThatFits(.unspecified) : .zero
        let rightW = subviews.count > 1 ? right.width + gap : 0
        let need = leftIdeal + rightW
        let width = W ?? need
        let leftW: CGFloat
        if need <= width {
            leftW = width - rightW                     // 放得下：左边占满剩下的、右边贴右（space-between，和原来一样）
        } else if need <= width + gutter {
            leftW = leftIdeal                          // 照 Chrome：左边整句，右边紧跟着往右溢出、伸进空当
        } else {
            leftW = max(0, width - rightW)             // 太长：右边留在内容区里，副标题截「…」（D2）
        }
        let rightX = need > width && need <= width + gutter ? leftIdeal + gap : width - right.width
        let leftH = first.sizeThatFits(ProposedViewSize(width: leftW, height: nil)).height
        return Plan(leftW: leftW, rightX: rightX, leftH: leftH, rightH: right.height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let p = plan(proposal.width, subviews)
        return CGSize(width: proposal.width ?? ideal(subviews), height: max(p.leftH, p.rightH))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let first = subviews.first else { return }
        let p = plan(bounds.width, subviews)
        first.place(at: CGPoint(x: bounds.minX, y: bounds.maxY - p.leftH), anchor: .topLeading,
                    proposal: ProposedViewSize(width: p.leftW, height: nil))
        if subviews.count > 1 {
            subviews[1].place(at: CGPoint(x: bounds.minX + p.rightX, y: bounds.maxY - p.rightH), anchor: .topLeading,
                              proposal: .unspecified)
        }
    }
}
