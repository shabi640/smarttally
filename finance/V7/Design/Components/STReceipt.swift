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
//  .rc .mapwrap { margin: 2px 0 8px; border-width: 2px }（顶上的小地图：top）
//  白天：.rc { box-shadow: inset 0 0 0 2px --black; background: #FFFFFF }（不然和纸底粘在一起）；弹层里同
//  弹层里：.sheet .rc { margin-top: 12px }（读 `\.stInSheet`；U8 48 实拍对过 12）
//  打印出来的（.printed .rc）：再加 0 30px 60px rgba(0,0,0,.6)（白天 .35）—— 见 STPrintedOverlay
//  行 / kv 的点线：`:last-of-type` 只去掉小票里**最后一个 div** 的下边（后面还有 TOTAL / meta 时最后一行照样有点线）。
//  合计行两枚章：`.t` 是 space-between，第一枚 `margin: 0 auto`（自动外边距吃掉全部剩余空间、两边各一半）、第二枚 `margin-left: -6px`
//  没有自动外边距 ⇒ 第一枚在 TOTAL 与（第二枚 + 金额）之间居中，第二枚紧贴金额（右缘 = 金额左缘）（11 屏「已 结」「守 住」）。
//  App 里补的点按（稿图没有交互）：行可长按出菜单（`rowMenu`，65 鞋盒「写一句报税备注」）；合计行可点（`onTapTotal`，65 展开 / 收起）。
//  App 里补的一枚标：页眉左边那串字后面（`headTag`，M3：04 补收的日结单「补收」/ LATE；稿图没画，默认 nil 原样不变）。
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
                STFlexRow(gap: 0) {
                    STRich.plain(m.0).stType(.mono(10, lh: 1.6)).stMinContentWidth(STMeasure.minContent(m.0, .mono(10, lh: 1.6)))
                    STRich.plain(m.1).stType(.mono(10, lh: 1.6)).stMinContentWidth(STMeasure.minContent(m.1, .mono(10, lh: 1.6)))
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
    private func totalRow(_ total: (String, String)) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: total.0)
                .stType(.mono(11, bold: true, lh: 1.6, em: en ? 0.06 : 0.1))
                .fixedSize()
            Spacer(minLength: 0)
            if let stamp {
                STReceiptStamp(text: stamp, size: 13, lime: stampLime).rotationEffect(.degrees(-8))
                Spacer(minLength: 0)
                if let stamp2 {
                    // margin-left: -6px：往左压 6、布局宽少 6 ⇒ 右缘正好贴着金额
                    STReceiptStamp(text: stamp2, size: 13, s2: true).rotationEffect(.degrees(6)).padding(.leading, -6)
                }
            }
            // .t b 没写 letter-spacing ⇒ 继承 .t 的 .1em —— CSS 里 em 在声明处（11px）算成 1.1px 再往下继承，
            // 所以 24px 的金额字距是 1.1px，不是 2.4（稿图实测：金额比不带字距宽 ~6.6pt）
            Text(verbatim: total.1)
                .stType(.display(24, lh: 1, em: (en ? 0.06 : 0.1) * 11 / 24))
                .fixedSize()
        }
        .padding(.top, 2 + 7)
        .overlay(alignment: .top) { STDashLine(color: ST.Color.hex(0x000000), width: 2) }
        .padding(.top, 8)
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

    /// 原来那一行（kit.css `.rc .h`：space-between）。
    private var plain: some View {
        HStack(spacing: 8) {
            Text(verbatim: head ?? "").lineLimit(1)
            Spacer(minLength: 0)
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

    var body: some View {
        let c: Color = s2 ? ST.Color.hex(0x6F8A00) : (lime ? ST.Color.hex(0x6F8A00) : ST.Color.orange)
        Text(verbatim: text)
            .stType(.sans(.black, size, lh: 1, em: 0.3))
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
