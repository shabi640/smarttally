//
//  STShopPicker.swift —— kit.js `pick(items, sel)` / kit.css `.pick` `.pi`（33 选一家店、58 换店、59 改规则）
//
//  .pick { margin-top: 12px; border: 2px solid var(--line); background: var(--panel-2); max-height: 420px; overflow: hidden }
//  .pi { display: grid; grid-template-columns: 34px 1fr 24px; gap: 10px; align-items: center; padding: 9px 12px;
//        border-bottom: 2px solid var(--line); color: var(--ink) }
//  .pi:last-child { border-bottom: 0 }
//  .pi .ic { width: 30px; height: 30px; background: var(--white); color: var(--black); display: grid; place-items: center }（30 宽放在 34 的列里，靠左）
//  .pi .ic svg { width: 17px; height: 17px }
//  .pi .n { font: 900 14px/1.2 var(--font) }
//  .pi .n small { display: block; font: 400 9px/1.5 var(--font-mono); color: var(--ink-2) }
//  .pi.on { background: var(--lime); color: var(--black) }
//  .pi.on .ic { background: var(--black); color: var(--lime) }
//  .pi.on .n small { color: #3A4A00 }
//  .pi .ck svg { width: 20px; height: 20px; stroke-width: 3 }（只有选中的那行有勾；勾在 24 的列里靠左）
//  [data-theme="light"] .pick { border: 3px solid var(--black); background: #FFFFFF }
//  [data-theme="light"] .pi { border-bottom-color: #E5E3DA }
//  [data-theme="light"] .pi .ic { background: var(--black); color: #FFFFFF }
//  html[lang="en"] .pi .n { font-size: 13px }
//
//  ⚠️ 层叠照稿：`[data-theme="light"] .pi .ic`（0,3,0，797 行）写在 `.pi.on .ic`（0,3,0，761 行）后面
//     ⇒ 白天选中那行的图标块也是黑底白图标（不是黑底荧光黄）。
//  选中行的荧光黄底铺满整个 border-box，行底那道 2px 线照样画在上面。
//  max-height 420 + overflow: hidden：稿里超出的行裁掉 —— 真街上开着的店常常不止 6 家（夹具就有 10 家，房子 / 订阅 / 其他排在后面），
//  裁掉就选不到 ⇒ `scrollable: true`（默认）：不超过 420 时和稿图一模一样，超过就在 420 里滚（D2 收编 U5 / U2 的 `STShopPickerScroll`）；
//  `scrollable: false` = 照稿裁掉（画廊 / ImageRenderer 自检用：它渲不出 ScrollView）。
//  ✅ 总控 11-09 拍板（UI-SPEC §3.12「选中永远是荧光黄 + 黑字」）：上面这条层叠是稿图工具的 bug、不是设计意图 ——
//     白天选中一律 = 荧光黄底 + 黑字 + 黑边，和夜街一致（稿图白天那几屏这里会和 PNG 不同，以拍板为准）。
//

import SwiftUI

/// 选店的一行：图标 + 店名 + 一行小字。
struct STShopPickItem: Identifiable, Hashable, Sendable {
    var id: String
    var icon: String
    var name: String
    var sub: String

    init(icon: String, name: String, sub: String, id: String? = nil) {
        self.icon = icon; self.name = name; self.sub = sub; self.id = id ?? name
    }

    /// 稿图示例数据的简写（kit.js CAT）：id = 分类的 rawValue。
    init(_ cat: STShopCat, sub: String, english: Bool = ST.isEnglish) {
        self.init(icon: cat.icon, name: cat.name(english: english), sub: sub, id: cat.rawValue)
    }
}

struct STShopPicker: View {
    let items: [STShopPickItem]
    var selected: String?
    /// 超过 maxHeight 时在框里滚（默认）；false = 照稿裁掉。
    var scrollable: Bool = true
    /// kit.css `.pick { max-height: 420px }`（border-box）
    var maxHeight: CGFloat = 420
    var onSelect: (STShopPickItem) -> Void
    /// 行加起来多高（只有放大显示的 320 上换店那张要，`STShopPickerCap`）；平时 nil。
    var onRowsHeight: ((CGFloat) -> Void)? = nil

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme
    /// 行加起来多高（滚动版用来把框收到内容高）。
    @State private var contentHeight: CGFloat = 0

    init(items: [STShopPickItem], selected: String?, scrollable: Bool = true, maxHeight: CGFloat = 420,
         onRowsHeight: ((CGFloat) -> Void)? = nil, onSelect: @escaping (STShopPickItem) -> Void = { _ in }) {
        self.items = items; self.selected = selected; self.scrollable = scrollable; self.maxHeight = maxHeight
        self.onRowsHeight = onRowsHeight
        self.onSelect = onSelect
    }

    var body: some View {
        let light = scheme == .light
        let bw: CGFloat = light ? 3 : 2
        let rows = VStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                row(items[i], last: i == items.count - 1)
            }
        }
        Group {
            if scrollable {
                ScrollView(.vertical) {
                    rows.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0; onRowsHeight?($0) }
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(max(contentHeight, 1), maxHeight - 2 * bw))
                .padding(bw)
                .frame(maxWidth: .infinity)
            } else {
                rows
                    .padding(bw)
                    .frame(maxWidth: .infinity)
                    .frame(maxHeight: maxHeight, alignment: .top)
                    .clipped()
            }
        }
        .background(light ? ST.Color.pureWhite : ST.Color.panel2)
        .stBorder(bw, light ? ST.Color.black : ST.Color.line)
        .stDefaultMargin(top: 12)
    }

    private func row(_ it: STShopPickItem, last: Bool) -> some View {
        let light = scheme == .light
        let on = it.id == selected
        // 选中行的图标块：黑底荧光黄（两种主题都是，拍板）；没选：夜街纸白底黑图标 / 白天黑底白图标
        let icBg: Color = on ? ST.Color.black : (light ? ST.Color.black : ST.Color.white)
        let icFg: Color = on ? ST.Color.lime : (light ? ST.Color.pureWhite : ST.Color.black)
        let line: Color = light ? ST.Color.hex(0xE5E3DA) : ST.Color.line
        return Button { onSelect(it) } label: {
            HStack(spacing: 10) {
                STIcon(it.icon, size: 17)
                    .foregroundStyle(icFg)
                    .frame(width: 30, height: 30)
                    .background(icBg)
                    .frame(width: 34, alignment: .leading)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: it.name)
                        .stType(.sans(.black, en ? 13 : 14, lh: 1.2))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: it.sub)
                        .stType(.mono(9, lh: 1.5))
                        .foregroundStyle(on ? ST.Color.hex(0x3A4A00) : ST.Color.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                    if on { STIcon("check", size: 20, strokeWidth: 3) }
                }
                .frame(width: 24, alignment: .leading)
            }
            .foregroundStyle(on ? ST.Color.black : ST.Color.ink)
            .padding(.vertical, 9)
            .padding(.horizontal, 12)
            .padding(.bottom, last ? 0 : 2)
            .overlay(alignment: .bottom) {
                if !last { Rectangle().fill(line).frame(height: 2) }
            }
            .background(on ? ST.Color.lime : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// 放大显示的 320 上换店那张（题 619 A · 第 19 处，T7）：弹层中段放不下时让店列表变矮，开关那一行留在首屏、钮的上面；
/// 列表照旧自己滑，外层不再需要滑。纯函数，单测钉。
enum STShopPickerCap {
    static let normal: CGFloat = 420
    /// 不矮过这个（约三行）；还放不下时外层照旧能滑。
    static let floor: CGFloat = 160

    /// 列表现在画出来多高（框 + 行，行多时在框里滚）。
    static func shown(rows: CGFloat, cap: CGFloat, border: CGFloat) -> CGFloat {
        min(max(rows, 1), cap - 2 * border) + 2 * border
    }

    /// 弹层排版时中段会收到几次不同的高（试排的那几次比真的矮），只有放不下时给过的**最大**那个才是真的：
    /// 记最大值；放得下的那几次（给的高 ≥ 内容的高）不记。
    static func available(_ seen: CGFloat, content: CGFloat, given: CGFloat) -> CGFloat {
        content > given + STSheetOverflow.tolerance ? max(seen, given) : seen
    }

    /// 中段还超出 `cut` ⇒ 列表的最高收到「现在画的高 − 超出量」，不小于 `floor`；不超出就保持（只往下走，不来回跳）。
    static func next(cap: CGFloat, shown: CGFloat, cut: CGFloat) -> CGFloat {
        guard cut > STSheetOverflow.tolerance, shown > 1 else { return cap }
        return min(cap, max(floor, shown - cut))
    }
}
