//
//  STReceipt.swift —— kit.js `rc({ head, headR, rows, lines, total, stamp, stamp2, stampCls, meta, bar, extra, top, cls })` / kit.css `.rc`
//
//  .rc { margin-top: 10px; background: --white; color: --black; padding: 12px 14px 16px; font: 400 11px/1.6 mono;
//        mask: 底下 7px 锯齿（STZigzagBottom） }            .rc.long { padding-bottom: 20px }（日结单）
//  .rc .h { display: flex; space-between; font-weight: 700; letter-spacing: .12em; border-bottom: 2px dashed #000;
//           padding-bottom: 6px; margin-bottom: 6px; uppercase }                          英文 .06em
//  .rc .t { border-top: 2px dashed #000; margin-top: 8px; padding-top: 7px; flex; space-between; baseline; font-weight: 700; letter-spacing: .1em }  英文 .06em
//  .rc .t b { font: 400 24px/1 Anton }
//  .rc .stamp { absolute; right: 14px; top: 34px; rotate(-12deg); border: 3px solid --orange; color: --orange;
//               font: 900 14px/1; letter-spacing: .3em; padding: 5px 8px 5px 10px }  .stamp.lime { #6F8A00 边 / 字 }
//  .rc .t .stamp { position: static; rotate(-8deg); margin: 0 auto; font-size: 13px }   ← 有 total 时章盖在 TOTAL 和金额中间
//  .rc .t .stamp.s2 { border-color: #6F8A00; color: #3A4A00; background: --lime; rotate(6deg); margin: 0 0 0 -6px }
//  .rc .bar { margin-top: 10px; height: 8px; background: #E5E3DA }  .bar i { background: #000 }
//  .rc .meta { flex; space-between; font: 400 10px/1.6 mono; color: #555; margin-top: 4px }
//  App 里补的一档（下一版 · 小屏 R2-2，设计答复，所有者已点头）：两段 + 12 一行放不下就上下叠、都靠左（`STMetaRow`，见文件末尾）；放得下的行原样（逐点同 `STFlexRow(gap: 0)`）
//  .rc .mapwrap { margin: 2px 0 8px; border-width: 2px }（顶上的小地图：top）
//  白天：.rc { box-shadow: inset 0 0 0 2px --black; background: #FFFFFF }（不然和纸底粘在一起）；弹层里同
//  弹层里：.sheet .rc { margin-top: 12px }（读 `\.stInSheet`；U8 48 实拍对过 12）
//  打印出来的（.printed .rc）：再加 0 30px 60px rgba(0,0,0,.6)（白天 .35）—— 见 STPrintedOverlay
//  行 / kv 的点线：`:last-of-type` 只去掉小票里**最后一个 div** 的下边（后面还有 TOTAL / meta 时最后一行照样有点线）。
//  合计行两枚章：`.t` 是 space-between，第一枚 `margin: 0 auto`（自动外边距吃掉全部剩余空间、两边各一半）、第二枚 `margin-left: -6px`
//  没有自动外边距 ⇒ 第一枚在 TOTAL 与（第二枚 + 金额）之间居中，第二枚紧贴金额（右缘 = 金额左缘）（11 屏「已 结」「守 住」）。
//  App 里补的点按（稿图没有交互）：行可长按出菜单（`rowMenu`，65 鞋盒「写一句报税备注」）；合计行可点（`onTapTotal`，65 展开 / 收起）。
//  App 里补的一枚标：页眉左边那串字后面（`headTag`，M3：04 补收的日结单「补收」/ LATE；稿图没画，默认 nil 原样不变）。
//  下一版 · 小屏（设计 DA §3 M1，所有者已点头；先只在窄屏 = 窗口宽 < 402，小屏这一轮起所有宽都生效，402 上 11 屏章离金额由约 1 改 6）：合计行里只有一枚章的那种，章（连同它歪着的外框）离金额、离左边的字至少 6；
//  不够先把章里的字距收到 .08em、再把章整体缩到 0.85、再不行章挪到金额上面一行靠右（`STTotalStampRow`，`STStampFit`）。
//

import SwiftUI

/// 小票一行的长按菜单里的一项（65 鞋盒：「写一句报税备注」「看这张小票」）。读屏也能用（自定义动作）。
struct STReceiptMenuItem: Identifiable {
    var id: String { title }
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
}

struct STReceipt<Top: View, Extra: View>: View {
    var head: String?
    var headR: String?
    var rows: [STReceiptRowModel] = []
    var lines: [(String, String)] = []
    var total: (String, String)?
    var stamp: String?
    var stampLime: Bool = false
    var stamp2: String?
    var meta: [(String, String)] = []
    /// 0…1（.bar i 的宽）
    var bar: Double?
    var long: Bool = false
    var top: Top
    var extra: Extra
    var onTapRow: (STReceiptRowModel) -> Void
    /// 行的长按菜单；nil = 不能长按。
    var rowMenu: ((STReceiptRowModel) -> [STReceiptMenuItem])?
    /// 点合计行；nil = 合计行不能点。
    var onTapTotal: (() -> Void)?
    /// 合计行能点时读屏念的提示（「展开全部」）。
    var totalHint: String?
    /// 页眉左边那串字后面的一枚标（`STTag` ghost，和小票行上「补记」那一枚同一个样子）；同一行放不下就挪到下一行（`STReceiptHeadRow`）。
    /// nil = 没有（默认：页眉原样，一个像素不变）。稿图没有这一档（kit.js `rc` 的 head 只是字）；M3 给 04 补收的日结单加的（RULINGS F1-2），
    /// 用 `.headTag(_:)` 设。
    var headTag: String? = nil

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme
    @Environment(\.stInSheet) private var inSheet

    init(head: String? = nil, headR: String? = nil, rows: [STReceiptRowModel] = [], lines: [(String, String)] = [],
         total: (String, String)? = nil, stamp: String? = nil, stampLime: Bool = false, stamp2: String? = nil,
         meta: [(String, String)] = [], bar: Double? = nil, long: Bool = false,
         onTapRow: @escaping (STReceiptRowModel) -> Void = { _ in },
         rowMenu: ((STReceiptRowModel) -> [STReceiptMenuItem])? = nil,
         onTapTotal: (() -> Void)? = nil, totalHint: String? = nil,
         @ViewBuilder top: () -> Top, @ViewBuilder extra: () -> Extra) {
        self.head = head; self.headR = headR; self.rows = rows; self.lines = lines; self.total = total
        self.stamp = stamp; self.stampLime = stampLime; self.stamp2 = stamp2; self.meta = meta; self.bar = bar; self.long = long
        self.onTapRow = onTapRow; self.rowMenu = rowMenu; self.onTapTotal = onTapTotal; self.totalHint = totalHint
        self.top = top(); self.extra = extra()
    }

    var body: some View {
        let light = scheme == .light
        let afterRows = !lines.isEmpty || total != nil || bar != nil || !meta.isEmpty || Extra.self != EmptyView.self
        let afterLines = total != nil || bar != nil || !meta.isEmpty || Extra.self != EmptyView.self
        VStack(alignment: .leading, spacing: 0) {
            if head != nil || headR != nil {
                STReceiptHeadRow(head: head, headR: headR, tag: headTag)
                    .stType(.mono(11, bold: true, lh: 1.6, em: en ? 0.06 : 0.12, upper: true))
                    .padding(.bottom, 6)                                         // padding-bottom 6
                STDashLine(color: ST.Color.hex(0x000000), width: 2)              // border-bottom: 2px dashed
                    .padding(.bottom, 6)                                         // margin-bottom 6（和顶上小地图的 margin-top 2 折叠成 6）
            }
            top
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                rowView(r, divider: i < rows.count - 1 || afterRows, paper: light ? ST.Color.pureWhite : ST.Color.white)
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { i, kv in
                STReceiptKV(k: kv.0, v: kv.1, divider: i < lines.count - 1 || afterLines)
            }
            if let total {
                if let onTapTotal {
                    Button(action: onTapTotal) { totalRow(total).contentShape(Rectangle()) }
                        .buttonStyle(STPressStyle())
                        .accessibilityHint(Text(verbatim: totalHint ?? ""))
                } else {
                    totalRow(total)
                }
            }
            if let bar {
                Rectangle().fill(ST.Color.hex(0xE5E3DA)).frame(height: 8)
                    .overlay(alignment: .leading) {
                        GeometryReader { g in Rectangle().fill(ST.Color.hex(0x000000)).frame(width: g.size.width * max(0, min(1, bar))) }
                    }
                    .padding(.top, 10)
            }
            ForEach(Array(meta.enumerated()), id: \.offset) { _, m in
                STMetaRow {
                    STReceiptMetaSegment(text: m.0).stMinContentWidth(STMeasure.minContent(m.0, STReceiptMetaSegment.style))
                    STReceiptMetaSegment(text: m.1).stMinContentWidth(STMeasure.minContent(m.1, STReceiptMetaSegment.style))
                }
                .foregroundStyle(ST.Color.hex(0x555555))
                .padding(.top, 4)
            }
            extra
        }
        .foregroundStyle(ST.Color.black)
        .padding(.top, 12)
        .padding(.horizontal, 14)
        .padding(.bottom, long ? 20 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(light ? ST.Color.pureWhite : ST.Color.white)
        .overlay { if light { Rectangle().strokeBorder(ST.Color.black, lineWidth: 2) } }
        .overlay(alignment: .topTrailing) {
            if let stamp, total == nil {
                STReceiptStamp(text: stamp, size: 14, lime: stampLime)
                    .rotationEffect(.degrees(-12))
                    .padding(.trailing, 14)
                    .padding(.top, 34)
            }
        }
        .compositingGroup()
        .clipShape(STZigzagBottom())
        .stDefaultMargin(top: inSheet ? 12 : 10)
    }

    /// 页眉多一枚标（见 `headTag`）；nil = 不加。
    func headTag(_ tag: String?) -> Self {
        var copy = self
        copy.headTag = tag
        return copy
    }

    /// 一行：点 = onTapRow；有菜单时长按出菜单（行底铺纸色：系统把长按的那块抬起来时不是透明的）。
    @ViewBuilder private func rowView(_ r: STReceiptRowModel, divider: Bool, paper: Color) -> some View {
        let button = Button { onTapRow(r) } label: {
            STReceiptRow(model: r, divider: divider)
                .background(rowMenu == nil ? Color.clear : paper)
                .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
        if let rowMenu {
            let items = rowMenu(r)
            button
                .contextMenu {
                    ForEach(items) { item in
                        Button(item.title, action: item.action)
                    }
                }
                .accessibilityActions {
                    ForEach(items) { item in
                        Button(item.title, action: item.action)
                    }
                }
        } else {
            button
        }
    }

    /// 合计行（.t）：上 2px 黑虚线，左 TOTAL，右 Anton 24 的金额；章盖在中间（见文件头「合计行两枚章」）。
    /// 只有一枚章的（所有宽）：章离金额、离左边的字至少 6（`STTotalStampRow`，M1）；其余照旧。
    /// 放得下的那一步（字距 .3em）和 `plainTotalRow` 逐点一样；402 上 11 屏「HELD / 守住」章原来离金额约 1，现在 6（所有者 501–508 题之外的小屏轮，总控表二）。
    @ViewBuilder private func totalRow(_ total: (String, String)) -> some View {
        if let stamp, stamp2 == nil {
            STTotalStampRow(label: total.0, amount: total.1, stamp: stamp, lime: stampLime, english: en)
        } else {
            plainTotalRow(total)
        }
    }

    /// 第二枚章（.s2，转 6°）右边离金额要留的空：6 + 歪出去的那一截。
    static func stamp2Gap(_ text: String) -> CGFloat {
        let w = STStampFit.width(text: text, size: 13, em: STStampFit.normalEm)
        return STStampFit.sideGap(width: w, height: STStampFit.height(size: 13), degrees: 6)
    }

    /// 合计行（两枚章 / 没有章）。放得下 = 原来那一行（一个像素不变）；放不下（位数多，宽一）：章（有的话）挪到上面一行靠右、TOTAL 和金额在下面一行；
    /// 金额自己比一行宽就一档一档缩（24 → 22 … 16）。永远不撑宽小票。
    private func plainTotalRow(_ total: (String, String)) -> some View {
        ViewThatFits(in: .horizontal) {
            totalLine(total, size: 24, stacked: false)
            if stamp != nil { totalLine(total, size: 24, stacked: true) }
            ForEach(Self.shrunkTotalSizes, id: \.self) { (size: CGFloat) in
                totalLine(total, size: size, stacked: stamp != nil)
            }
        }
        .padding(.top, 2 + 7)
        .overlay(alignment: .top) { STDashLine(color: ST.Color.hex(0x000000), width: 2) }
        .padding(.top, 8)
    }

    static var shrunkTotalSizes: [CGFloat] { [22, 20, 18, 16] }

    private func totalLabel(_ label: String) -> some View {
        Text(verbatim: label)
            .stType(.mono(11, bold: true, lh: 1.6, em: en ? 0.06 : 0.1))
            .fixedSize()
    }

    private func totalAmount(_ text: String, size: CGFloat) -> some View {
        // .t b 没写 letter-spacing ⇒ 继承 .t 的 .1em —— CSS 里 em 在声明处（11px）算成 1.1px 再往下继承，
        // 所以 24px 的金额字距是 1.1px，不是 2.4（稿图实测：金额比不带字距宽 ~6.6pt）
        Text(verbatim: text)
            .stType(.display(size, lh: 1, em: (en ? 0.06 : 0.1) * 11 / size))
            .fixedSize()
    }

    @ViewBuilder private func totalLine(_ total: (String, String), size: CGFloat, stacked: Bool) -> some View {
        if stacked, let stamp {
            // 章转了角、外框上下比布局框多出一截（宽二）：叠开之后章（连歪出去的角）和下面的大数之间留 4，上面离虚线也让出这一截，不碰
            let over = STReceiptStampStack.verticalOverhang(stamp: stamp, stamp2: stamp2)
            VStack(alignment: .leading, spacing: over + STReceiptStampStack.gap) {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    STReceiptStamp(text: stamp, size: 13, lime: stampLime).rotationEffect(.degrees(-8))
                    if let stamp2 {
                        STReceiptStamp(text: stamp2, size: 13, s2: true).rotationEffect(.degrees(6)).padding(.leading, -6)
                            .padding(.trailing, Self.stamp2Gap(stamp2))
                    }
                }
                .padding(.top, over)
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    totalLabel(total.0)
                    Spacer(minLength: 0)
                    totalAmount(total.1, size: size)
                }
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                totalLabel(total.0)
                Spacer(minLength: 0)
                if let stamp {
                    STReceiptStamp(text: stamp, size: 13, lime: stampLime).rotationEffect(.degrees(-8))
                    Spacer(minLength: 0)
                    if let stamp2 {
                        // margin-left: -6px：往左压 6、布局宽少 6 ⇒ 右缘正好贴着金额（稿图的样子：歪着的外框右下角压到金额的「£」上，实拍 402 离 ≈ −1）。
                        // 小屏这一轮（总控表二第 8 项，11 屏 HELD / 守住）：章连同歪出去的那一截离金额至少 6（`STStampFit.sideGap`，同单枚章那一支的 M1）：右边多留这么多空，
                        // 第一枚章在 TOTAL 与它之间居中，跟着左挪几点
                        STReceiptStamp(text: stamp2, size: 13, s2: true).rotationEffect(.degrees(6)).padding(.leading, -6)
                            .padding(.trailing, Self.stamp2Gap(stamp2))
                    }
                }
                totalAmount(total.1, size: size)
            }
        }
    }
}

extension STReceipt where Top == EmptyView, Extra == EmptyView {
    init(head: String? = nil, headR: String? = nil, rows: [STReceiptRowModel] = [], lines: [(String, String)] = [],
         total: (String, String)? = nil, stamp: String? = nil, stampLime: Bool = false, stamp2: String? = nil,
         meta: [(String, String)] = [], bar: Double? = nil, long: Bool = false,
         onTapRow: @escaping (STReceiptRowModel) -> Void = { _ in },
         rowMenu: ((STReceiptRowModel) -> [STReceiptMenuItem])? = nil,
         onTapTotal: (() -> Void)? = nil, totalHint: String? = nil) {
        self.init(head: head, headR: headR, rows: rows, lines: lines, total: total, stamp: stamp, stampLime: stampLime, stamp2: stamp2,
                  meta: meta, bar: bar, long: long, onTapRow: onTapRow, rowMenu: rowMenu, onTapTotal: onTapTotal, totalHint: totalHint,
                  top: { EmptyView() }, extra: { EmptyView() })
    }
}

extension STReceipt where Extra == EmptyView {
    init(head: String? = nil, headR: String? = nil, rows: [STReceiptRowModel] = [], lines: [(String, String)] = [],
         total: (String, String)? = nil, stamp: String? = nil, stampLime: Bool = false, stamp2: String? = nil,
         meta: [(String, String)] = [], bar: Double? = nil, long: Bool = false,
         onTapRow: @escaping (STReceiptRowModel) -> Void = { _ in },
         rowMenu: ((STReceiptRowModel) -> [STReceiptMenuItem])? = nil,
         onTapTotal: (() -> Void)? = nil, totalHint: String? = nil, @ViewBuilder top: () -> Top) {
        self.init(head: head, headR: headR, rows: rows, lines: lines, total: total, stamp: stamp, stampLime: stampLime, stamp2: stamp2,
                  meta: meta, bar: bar, long: long, onTapRow: onTapRow, rowMenu: rowMenu, onTapTotal: onTapTotal, totalHint: totalHint,
                  top: top, extra: { EmptyView() })
    }
}

/// 小票页眉那一行（.rc .h）：左一串字、右一串字（字样由外面的 `.stType` 套）。
/// `tag` 有（M3：04 补收的日结单）就在左边那串字后面多一枚 `STTag` ghost（小票行上「补记」那一种）；两串字中间放不下
/// 这枚标加两道间距时（`ViewThatFits` 量出来的），标挪到这一行下面单独一行（还在页眉的虚线上面），⛔ 不挤掉任何现有的字。
/// `tag == nil`：就是原来那一行，一个像素不变。
struct STReceiptHeadRow: View {
    let head: String?
    let headR: String?
    let tag: String?

    var body: some View {
        if let tag {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Text(verbatim: head ?? "").lineLimit(1).fixedSize()
                    STTag(tag, style: .ghost)
                    Spacer(minLength: 0)
                    Text(verbatim: headR ?? "").lineLimit(1).fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    plain
                    STTag(tag, style: .ghost)
                }
            }
        } else {
            plain
        }
    }

    /// 原来那一行（kit.css `.rc .h`：space-between）。窄屏上放不下时左段完整、右段另起一行靠右（`STHeadSplit`，DA R1）。
    private var plain: some View {
        STHeadSplit {
            Text(verbatim: head ?? "").lineLimit(1)
        } right: {
            Text(verbatim: headR ?? "").lineLimit(1).fixedSize()
        }
    }
}

/// 小票上的章（.rc .stamp）：3px 边框、900 字、字距 .3em、padding 5 8 5 10。
struct STReceiptStamp: View {
    var text: String
    var size: CGFloat = 14
    var lime: Bool = false
    /// 第二枚（.s2）：荧光黄底 + #6F8A00 边 + #3A4A00 字
    var s2: Bool = false
    /// 字距（`.stamp { letter-spacing: .3em }`）；窄屏上放不下时收到 .08em（M1，见 `STStampFit`）。
    var em: CGFloat = STStampFit.normalEm

    var body: some View {
        let c: Color = s2 ? ST.Color.hex(0x6F8A00) : (lime ? ST.Color.hex(0x6F8A00) : ST.Color.orange)
        Text(verbatim: text)
            .stType(.sans(.black, size, lh: 1, em: em))
            .foregroundStyle(s2 ? ST.Color.hex(0x3A4A00) : c)
            .fixedSize()
            .padding(.top, 8)
            .padding(.bottom, 8)
            .padding(.leading, 13)
            .padding(.trailing, 11)
            .background(s2 ? ST.Color.lime : Color.clear)
            .stBorder(3, c)
    }
}

/// .mapwrap：小地图的框（独立放 3px、小票里 2px），纸底。
struct STMapWrap<Content: View>: View {
    var inReceipt: Bool = false
    @ViewBuilder var content: Content
    init(inReceipt: Bool = false, @ViewBuilder content: () -> Content) { self.inReceipt = inReceipt; self.content = content() }
    var body: some View {
        content
            .padding(inReceipt ? 2 : 3)
            .background(ST.Color.white)
            .stBorder(inReceipt ? 2 : 3, ST.Color.black)
            // 小票里：margin 2px 0 8px —— 上面那 2 和小票头的 margin-bottom 6 折叠掉了（稿里 top 总跟在头后面），这里只留下 8
            .padding(.bottom, inReceipt ? 8 : 0)
            .stDefaultMargin(top: inReceipt ? 0 : 10)
    }
}

/// 小票底那一行（`.rc .meta`）的一段字（`STMetaRow` 的一个子视图）。
/// 下一版 · 小屏 R2-2b（设计 DA §3 R2 末条，所有者已点头）：叠成两行后某一段自己还比一行宽，那一段只在「 · 」后折（W1，`STFoldText`：一行放得下 = 原来那个 `Text`；读屏标签 = 原句）。
/// 所有宽都这么办（`wideJudged: true`：402 及更宽系统折得合规 / 判不准留原视图，一行放得下和裸 `STRich.plain(字).stType(…)` 逐点一样）。
struct STReceiptMetaSegment: View {
    var text: String

    /// 小票底那一行的字样（`.rc .meta`：mono 10 / 行高 1.6）。
    static let style = STType.mono(10, lh: 1.6)

    var body: some View {
        STFoldText(text, style: Self.style, wideJudged: true, original: STRich.plain(text).stType(Self.style))
    }
}

/// 小票底那一行（.rc .meta）的排法：左右两段各是一整块，不在段里面折。
/// · 左段理想宽 + 12 + 右段理想宽 ≤ 这一行的宽 ⇒ 一行：左段靠左、右段靠右 —— 这条路**直接交给 `STFlexRow(gap: 0)`**（同一个实例的同两个函数），
///   位置与高度和换排法之前逐点一样（放得下时 STFlexRow 按理想宽排开、多的空隙平分在两段之间）；
/// · 放不下 ⇒ 上下两行、都靠左、左段在上，两行之间不另加空；某一段自己还比一行长：窄屏上只在「 · 」后折（`STReceiptMetaSegment`，R2-2b），402 及更宽照常在自己的宽里折行；
/// · 判据只看这一行有多宽，不看机型；只有一段的行（另一段是空串，理想宽 ≈ 0.008，只剩句尾那个隐形的 greedyTail）不受影响，照旧一行。
/// 量两段理想宽用 `sizeThatFits(.unspecified)`（同 `STFlexRow.widths`）。没给宽（nil）= 照 STFlexRow 报理想宽，不叠。
/// 两段上的 `stMinContentWidth` 照旧留着：只有一段的行（另一段空串）走 STFlexRow 的收窄那条路时要靠它，不报就不能收窄。
/// 下一版 · 小屏（图表框两段，`STChartBox` 头那一行，设计 DA §5 51 英 + §4 #12）也用同一个判法：两段之间至少留的空做成参数 `gap`（默认 12 = 小票底那一行的；图表框也是 12），
/// 判据仍只看这一行有多宽。
struct STMetaRow: Layout {
    /// 两段之间至少留的空（设计 R2-2：左 + 12 + 右）。
    static let minGap: CGFloat = 12
    /// 理想宽不超过它的一段当作空段（一个真字符的宽 ≥ 5，空串只剩 0.008 的隐形尾巴）。
    static let emptyWidth: CGFloat = 1

    /// 两段之间至少留的空；默认 `minGap`。
    var gap: CGFloat = STMetaRow.minGap

    /// 叠不叠：两段都有字，且 左 + gap + 右 > 行宽。刚好等于 = 放得下，不叠。
    static func stacks(left: CGFloat, right: CGFloat, width: CGFloat, gap: CGFloat = minGap) -> Bool {
        guard left > emptyWidth, right > emptyWidth else { return false }
        let need: CGFloat = left + gap + right
        return need > width
    }

    /// 放得下那条路里 `STFlexRow` 的 gap：小票底那一行是 0（`.rc .meta` 没写间隔）；黑块底行是 10（`.blk .cap { gap: 10px }`）、电力条底行 0。
    /// 它只管放得下时的排法（照原来一个像素不变）；叠不叠的判据仍是 `gap`（≥ 12）。
    var flexGap: CGFloat = 0

    /// 放得下那条路：现状的排法（`.rc .meta` 原来就是 `STFlexRow(gap: 0)`）。
    private var flex: STFlexRow { STFlexRow(gap: flexGap) }

    /// 叠 ⇒ 每段的提议宽（= 行宽）；不叠 ⇒ nil。
    private func stackedWidth(_ width: CGFloat?, _ subviews: Subviews) -> CGFloat? {
        guard let width, subviews.count == 2 else { return nil }
        let left = subviews[0].sizeThatFits(.unspecified).width
        let right = subviews[1].sizeThatFits(.unspecified).width
        return Self.stacks(left: left, right: right, width: width, gap: gap) ? width : nil
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let w = stackedWidth(proposal.width, subviews) else {
            return flex.sizeThatFits(proposal: proposal, subviews: subviews, cache: &cache)
        }
        let p = ProposedViewSize(width: w, height: nil)
        var h: CGFloat = 0
        for sv in subviews { h += sv.sizeThatFits(p).height }
        return CGSize(width: w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let w = stackedWidth(bounds.width, subviews) else {
            flex.placeSubviews(in: bounds, proposal: proposal, subviews: subviews, cache: &cache)
            return
        }
        let p = ProposedViewSize(width: w, height: nil)
        var y = bounds.minY
        for sv in subviews {
            sv.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: p)
            y += sv.sizeThatFits(p).height
        }
    }
}

// MARK: - 下一版 · 小屏：合计行的章不压字（M1）

/// 章（`.rc .stamp`）离旁边的字的规矩（设计 DA §3 M1：章连同它歪着的外框离金额、离旁边的字至少 6），纯函数，单测钉。
enum STStampFit {
    /// 章离金额、离左边的字至少留的空（外框算上歪出去的那一截）。
    static let minGap: CGFloat = 6
    /// 常态字距（`.stamp { letter-spacing: .3em }`）与放不下时收到的字距。
    static let normalEm: CGFloat = 0.3
    static let tightEm: CGFloat = 0.08
    /// 放不下再缩到的整体比例。
    static let smallScale: CGFloat = 0.85
    /// 章的内边距（`STReceiptStamp`：左 13 + 右 11；上下各 8）。
    static let padX: CGFloat = 13 + 11
    static let padY: CGFloat = 8 + 8

    /// 章自己（不转）的宽 / 高：字宽（CoreText，含每个字后面的字距）+ 内边距。
    static func width(text: String, size: CGFloat, em: CGFloat, scale: CGFloat = 1) -> CGFloat {
        (STMeasure.width(text, .sans(.black, size, lh: 1, em: em)) + padX) * scale
    }
    static func height(size: CGFloat, scale: CGFloat = 1) -> CGFloat { (size + padY) * scale }

    /// 章转 `degrees` 度之后，外框左右两边各比不转时多出来的宽。
    static func overhang(width w: CGFloat, height h: CGFloat, degrees: Double) -> CGFloat {
        let t = abs(degrees) * .pi / 180
        return max(0, (w * CGFloat(cos(t)) + h * CGFloat(sin(t)) - w) / 2)
    }

    /// 章两边各要留的空 = 6 + 歪出去的那一截。
    static func sideGap(width w: CGFloat, height h: CGFloat, degrees: Double) -> CGFloat {
        minGap + overhang(width: w, height: h, degrees: degrees)
    }
}

/// 把里面的视图按 `scale` 缩小（布局的大小也跟着缩；视图自己用 `.scaleEffect(scale, anchor: .topLeading)` 画）。首 / 末行基线跟着缩。
struct STScaledBox: Layout {
    var scale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let s = subviews.first else { return .zero }
        let size = s.sizeThatFits(.unspecified)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: .unspecified)
    }

    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                           subviews: Subviews, cache: inout ()) -> CGFloat? {
        guard guide == .firstTextBaseline || guide == .lastTextBaseline, let s = subviews.first else { return nil }
        return bounds.minY + s.dimensions(in: .unspecified)[guide] * scale
    }
}

/// 窄屏上合计行（`.t`）里只有一枚章的那种：左 TOTAL 一类的字、章、右金额（Anton 24）。
/// 梯子（每一步都量「一行放不放得下」，放得下就停在这一步；章两边各留 6 + 歪出去的那一截）：
/// ① 原样（字距 .3em，章在两边之间居中）② 章里字距收到 .08em ③ 再把章整体缩到 0.85 ④ 还不行：章挪到金额上面一行靠右（用 ③ 的样子）。
/// 放得下 ① = 和 `plainTotalRow` 逐点一样（`Spacer(minLength: 0)` 换成 `minLength` 个空，空够大时平分的位置不变）。
struct STTotalStampRow: View {
    var label: String
    var amount: String
    var stamp: String
    var lime: Bool
    var english: Bool

    private static let stampSize: CGFloat = 13
    private static let angle: Double = -8

    private var labelType: STType { .mono(11, bold: true, lh: 1.6, em: english ? 0.06 : 0.1) }
    private var amountType: STType { .display(24, lh: 1, em: (english ? 0.06 : 0.1) * 11 / 24) }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(em: STStampFit.normalEm, scale: 1)
            row(em: STStampFit.tightEm, scale: 1)
            row(em: STStampFit.tightEm, scale: STStampFit.smallScale)
            stacked(em: STStampFit.tightEm, scale: STStampFit.smallScale)
        }
        .padding(.top, 2 + 7)
        .overlay(alignment: .top) { STDashLine(color: ST.Color.hex(0x000000), width: 2) }
        .padding(.top, 8)
    }

    private func labelView() -> some View { Text(verbatim: label).stType(labelType).fixedSize() }
    private func amountView() -> some View { Text(verbatim: amount).stType(amountType).fixedSize() }

    @ViewBuilder private func stampView(em: CGFloat, scale: CGFloat) -> some View {
        if scale == 1 {
            STReceiptStamp(text: stamp, size: Self.stampSize, lime: lime, em: em)
                .rotationEffect(.degrees(Self.angle))
        } else {
            STScaledBox(scale: scale) {
                STReceiptStamp(text: stamp, size: Self.stampSize, lime: lime, em: em).scaleEffect(scale, anchor: .topLeading)
            }
            .rotationEffect(.degrees(Self.angle))
        }
    }

    private func row(em: CGFloat, scale: CGFloat) -> some View {
        let w = STStampFit.width(text: stamp, size: Self.stampSize, em: em, scale: scale)
        let h = STStampFit.height(size: Self.stampSize, scale: scale)
        let gap = STStampFit.sideGap(width: w, height: h, degrees: Self.angle)
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            labelView()
            Spacer(minLength: gap)
            stampView(em: em, scale: scale)
            Spacer(minLength: gap)
            amountView()
        }
    }

    /// 叠开后：章在上、TOTAL 和金额在下。章歪出去的角碰不到金额（英镑那套：金额不比章宽）= 宽二之前的排法（章和大数隔 4、上面不另让），一个像素不变（收尾）；
    /// 金额比章长（位数多），章左下那一角压到数上 ⇒ 照宽二：章上下各让出歪出去的那一截，和大数之间再留 4。
    private func stacked(em: CGFloat, scale: CGFloat) -> some View {
        let w = STStampFit.width(text: stamp, size: Self.stampSize, em: em, scale: scale)
        let h = STStampFit.height(size: Self.stampSize, scale: scale)
        let roomy = !STReceiptStampStack.keepsPlainSpacing(stampWidth: w, stampHeight: h, amountWidth: STMeasure.width(amount, amountType), degrees: Self.angle)
        let over = roomy ? STReceiptStampStack.verticalOverhang(stamp: stamp, stamp2: nil) * scale : 0
        return VStack(alignment: .trailing, spacing: over + STReceiptStampStack.gap) {
            stampView(em: em, scale: scale).padding(.top, over)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                labelView()
                Spacer(minLength: 0)
                amountView()
            }
        }
    }
}

/// 合计行两枚 / 一枚章叠到上一行时章和大数之间的空（宽二，纯函数）。
enum STReceiptStampStack {
    /// 叠开后章（连歪出去的角）和下面大数之间的空。
    static let gap: CGFloat = 4

    /// 大数（Anton 24 / 行高 1）数字顶离行盒顶的空：行盒 24 = 上下各裁掉半个行距，基线 = 28.23 − 6.07，大写数字高 20.6 ⇒ 1.5。
    static let glyphInset: CGFloat = 1.5
    /// 章的角离大数 / 离虚线至少要有的空（看得见的距离）。
    static let minClear: CGFloat = 1
    /// 章上面离虚线的空（`STTotalStampRow` / `plainTotalRow` 的 `padding(.top, 2 + 7)` 减掉虚线的 2）。
    static let dashClear: CGFloat = 7

    /// 单枚章（转 `degrees` 度、右缘和金额的右缘对齐）叠在金额上面时，宽二之前那种排法（章和大数隔 4、章上面不另让）够不够：
    /// 章最低那一角在金额左缘上方的下沉量（左端在 −w/2，金额只伸到 w/2 − A）+ 章上缘最高那一角离虚线，两处看得见的距离都 ≥ `minClear` = 够（收尾，纯函数）。
    static func keepsPlainSpacing(stampWidth w: CGFloat, stampHeight h: CGFloat, amountWidth a: CGFloat, degrees: Double) -> Bool {
        let t = degrees * .pi / 180
        let s = CGFloat(sin(t)), c = CGFloat(cos(t))
        func dip(_ px: CGFloat) -> CGFloat { px * s + h / 2 * (c - 1) }
        let left = max(-w / 2, w / 2 - a)
        let below = max(dip(left), dip(w / 2))
        let above = abs(s) * w / 2 + h / 2 * (c - 1) // 上缘最高的那一角（和下缘最低的那一角一样多）
        let bottomClear = gap + glyphInset - below
        let topClear = dashClear - above
        return bottomClear >= minClear - 0.001 && topClear >= minClear - 0.001
    }

    /// 一枚（或两枚）章转了角之后，外框上下各比布局框多出来的高（取大的那枚）。
    static func verticalOverhang(stamp: String, stamp2: String?) -> CGFloat {
        let h = STStampFit.height(size: 13)
        func over(_ text: String, _ degrees: Double) -> CGFloat {
            let w = STStampFit.width(text: text, size: 13, em: STStampFit.normalEm)
            let t = abs(degrees) * .pi / 180
            return max(0, (w * CGFloat(sin(t)) + h * CGFloat(cos(t)) - h) / 2)
        }
        return max(over(stamp, -8), stamp2.map { over($0, 6) } ?? 0)
    }
}
