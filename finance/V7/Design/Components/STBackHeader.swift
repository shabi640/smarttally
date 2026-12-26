//
//  STBackHeader.swift —— kit.js `hdrBack(back, title, tool)` / kit.css `.hdr` `.back` `.hdr .ttl`
//
//  .hdr { padding-top: 60px; height: 112px; display: flex; align-items: center; justify-content: space-between }
//  .back { display: inline-flex; align-items: center; gap: 2px; color: --ink; font: 900 15px/1; letter-spacing: .08em }  英文 .04em
//  .back svg { 20×20 }（chevL，stroke 1.8）
//  .hdr .ttl { position: absolute; left: 0; right: 0; top: 74px; text-align: center; font: 900 17px/1; letter-spacing: .12em }  英文 .06em
//      ⇒ 标题按整台手机（.page 的 padding box）居中，不是按内容区；带竖栏的页内容区左右不对称（16 / 62），
//         传 `spine: true` 把标题往右挪 (62 − 16) / 2 = 23。
//  右边：工具钮 .sq（44×44）或空。`toolLabel` = 工具钮给读屏念的名字（D2，U3 提的：不给就念图标名「more」）。
//  `tightEnglishTitle`：英文标题收成 16 号、字距 .02em（只管传了它的那一页；设置 › 从备份恢复：英文 "Restore from backup" 照 17 / .06em 会碰到左边的「‹ Settings」，设计 §21）。
//  中文不变；默认 false = 全 App 别的页眉一点没变。
//  窄屏（窗口宽 < 402，`\.stNarrow`；compact-switch X6，设计 D/answers.md 2.7，DA §3 第二类「并排的两段字挤在一起」，间距取 S1 的 8）：标题照旧按整台手机居中，
//  但标题的框离返回字的框、离右边工具钮至少 8；不够就往空的那边挪，挪到够为止（`STBackHeaderLayout.fit`）；两边都不够，才照 §5 99 / 102 的办法掉到第二行、靠左、原字号
//  （页眉长高 8 + 一行标题高）。402 及更宽：一个像素不变（`wideHeader` 就是原来那个视图）。
//  读表（`\.stPane`，小屏兼容档 开关进主线 ③；手机上读到的就是上面这些常数，宽 / 窄两支同一组数）：页眉顶 60 = `backHeaderTop`、
//  一行高 52 = `backHeaderHeight − backHeaderTop`（112 − 60）、标题顶 74 = `backTitleTop`、带竖栏时标题右挪 23 = (`pageTrailingWithSpine` − `pageLeading`) / 2（(62 − 16) / 2）。
//  窄那一支的 `STBackHeaderLayout` 三个实例属性（`topPadding` / `rowHeight` / `titleTop`）默认就是 60 / 52 / 74，由 `STBackHeaderNarrow` 按表传进去。
//  Duo 贴条（D3b，折叠屏支线 5612c654 搬来，宽 / 窄两支都有；手机上 `rail == nil` ⇒ 恒走上面那些，一个像素不变）：
//    .duo .dpane.bar .hdr .back, .hdr > .sq { display: none }  贴着条（`rail != nil`）：返回、工具钮搬到条上   1183 行
//    .duo .dpane.bar .hdr .ttl { text-align: left; left: 16px; font-size: 22px; letter-spacing: .06em; top: 20px }  1184 行
//  搬走 = 透明、不可点、读屏藏起 + 往条上发 `STRailTool`（占位不变、不重排；同 STShopHead / STSquareButton）；标题靠左、22 号、字距 .06em（中英同）、顶读 `backTitleTop`。
//  贴条时标题就是这一种样子：`tightEnglishTitle`（恢复页英文收成 16 号）只管不贴条的那一支；贴条 + 恢复页英文 ⇒ 22 号（支线的样子），要问所有者。
//  窄那一支贴条：标题直接靠左（`STBackHeaderLayout.leadingTitle`），不做「离两边至少 8 / 掉到第二行」那套（条上的返回钮、工具钮都不在这一行里了）。
//

import SwiftUI

struct STBackHeader: View {
    let back: String
    let title: String
    var tool: String?
    /// 工具钮读屏念的名字（「账本设置」「加一条」）；nil = 念图标名。
    var toolLabel: String?
    var spine: Bool = false
    var tightEnglishTitle: Bool = false
    var onBack: () -> Void
    var onTool: () -> Void

    @Environment(\.stEnglish) private var en
    @Environment(\.stNarrow) private var narrow
    @Environment(\.stPane) private var pane

    init(back: String, title: String, tool: String? = nil, toolLabel: String? = nil, spine: Bool = false, tightEnglishTitle: Bool = false,
         onBack: @escaping () -> Void = {}, onTool: @escaping () -> Void = {}) {
        self.back = back; self.title = title; self.tool = tool; self.toolLabel = toolLabel; self.spine = spine
        self.tightEnglishTitle = tightEnglishTitle
        self.onBack = onBack; self.onTool = onTool
    }

    var body: some View {
        if narrow {
            STBackHeaderNarrow(header: self, en: en, pane: pane)
        } else {
            STBackHeaderWide(header: self, en: en, pane: pane)
        }
    }

    /// 贴着条（折叠屏：这一格右边有条）：返回钮、工具钮搬到条上、标题靠左（Duo 贴条，见文件头）。手机永远是 false。
    fileprivate func onRail(_ pane: STPaneMetrics) -> Bool {
        pane.kind != .phone && pane.rail != nil
    }

    /// 贴着条时往条上发的返回钮（图标 chevL、读屏念 `back`）。
    fileprivate func railTools(onRail: Bool) -> [STRailTool] {
        onRail ? [STRailTool(id: "back", icon: "chevL", label: back, role: .back, action: onBack)] : []
    }

    /// `en` 由外面（装在视图树里的这个 STBackHeader）传进来：宽 / 窄两个小 View 拿到的是这个值的拷贝，自己读不到环境。
    fileprivate func backButton(en: Bool, onRail: Bool) -> some View {
        Button(action: onBack) {
            HStack(spacing: 2) {
                STIcon("chevL", size: 20)
                Text(verbatim: back)
                    .stType(.sans(.black, 15, lh: 1, em: en ? 0.04 : 0.08))
                    .fixedSize()
            }
            .foregroundStyle(ST.Color.ink)
            .stTouchTarget()
        }
        .buttonStyle(STPressStyle())
        .opacity(onRail ? 0 : 1)
        .allowsHitTesting(!onRail)
        .accessibilityHidden(onRail)
    }

    fileprivate func titleText(en: Bool, onRail: Bool) -> some View {
        Text(verbatim: title)
            .stType(titleType(en: en, onRail: onRail))
            .foregroundStyle(ST.Color.ink)
            .lineLimit(1)
            .fixedSize()
    }

    /// 带竖栏的页，标题往右挪多少：(带竖栏的右边距 − 左边距) / 2（手机 (62 − 16) / 2 = 23）；不带竖栏 = 0。
    fileprivate func spineShift(_ pane: STPaneMetrics) -> CGFloat {
        spine ? (pane.pageTrailingWithSpine - pane.pageLeading) / 2 : 0
    }

    /// 标题的字：17 / 英文 .06em、中文 .12em；`tightEnglishTitle` 且英文 ⇒ 16 / .02em；贴着条 ⇒ 22 / .06em（kit.css 1184，中英同）。
    private func titleType(en: Bool, onRail: Bool) -> STType {
        if onRail { return .sans(.black, 22, lh: 1, em: 0.06) }
        return (en && tightEnglishTitle) ? .sans(.black, 16, lh: 1, em: 0.02) : .sans(.black, 17, lh: 1, em: en ? 0.06 : 0.12)
    }
}

// MARK: - 宽 / 窄两支（各一个小 View：页眉的 body 只是个 if，类型不加深）

/// 402 及更宽：原来的页眉（视图结构和修饰一点没动）。
private struct STBackHeaderWide: View {
    let header: STBackHeader
    let en: Bool
    let pane: STPaneMetrics

    var body: some View {
        let onRail = header.onRail(pane)
        HStack(spacing: 0) {
            header.backButton(en: en, onRail: onRail)
            Spacer(minLength: 0)
            if let tool = header.tool {
                STSquareButton(icon: tool, label: header.toolLabel, action: header.onTool)
                    .environment(\.stSquareToRail, true)
            }
        }
        .frame(height: pane.backHeaderHeight - pane.backHeaderTop)
        .padding(.top, pane.backHeaderTop)
        .overlay(alignment: onRail ? .topLeading : .top) {
            header.titleText(en: en, onRail: onRail)
                .offset(x: onRail ? 0 : header.spineShift(pane), y: pane.backTitleTop)
                .allowsHitTesting(false)
        }
        .stRailTools(header.railTools(onRail: onRail))
    }
}

/// 窄屏：返回钮靠左、工具钮靠右、标题按整台手机居中，但离两边的钮至少 8（`STBackHeaderLayout`）。三件的读屏顺序同原来（返回钮、工具钮、标题）。
private struct STBackHeaderNarrow: View {
    let header: STBackHeader
    let en: Bool
    let pane: STPaneMetrics

    var body: some View {
        let onRail = header.onRail(pane)
        STBackHeaderLayout(hasTool: header.tool != nil, spineOffset: header.spineShift(pane),
                           topPadding: pane.backHeaderTop, rowHeight: pane.backHeaderHeight - pane.backHeaderTop, titleTop: pane.backTitleTop,
                           leadingTitle: onRail) {
            header.backButton(en: en, onRail: onRail)
            if let tool = header.tool {
                STSquareButton(icon: tool, label: header.toolLabel, action: header.onTool)
                    .environment(\.stSquareToRail, true)
            }
            header.titleText(en: en, onRail: onRail)
                .allowsHitTesting(false)
        }
        .stRailTools(header.railTools(onRail: onRail))
    }
}

// MARK: - 窄屏的排版

/// 窄屏页眉的排版（三个子视图按顺序：返回钮、工具钮（`hasTool` 才有）、标题）：返回钮靠左、工具钮靠右，都在 60 的上边距下面 52 高的一行里竖直居中（同原来的 HStack）；
/// 标题的框顶在 74、水平按整个页眉居中（带竖栏的页再往右挪 `spineOffset`），但框的左缘离返回钮（箭头 + 字）的右缘至少 `minGap`、右缘离工具钮的左缘至少 `minGap`
/// （没有工具钮：右缘不超出页眉）；不够就往空的那边挪（`fit`）；两边都不够（返回钮 + 标题 + 工具钮一行放不下）才掉到第二行：
/// 靠左、原字号、离第一行（上边距 60 + 一行 52 = 112）8，页眉长高 8 + 一行标题高。
struct STBackHeaderLayout: Layout {
    var hasTool: Bool
    var spineOffset: CGFloat
    /// 页眉顶 / 一行高 / 标题顶：`STBackHeaderNarrow` 按 `\.stPane` 传进来（`backHeaderTop` / `backHeaderHeight − backHeaderTop` / `backTitleTop`）；
    /// 默认值 = 手机上原来写死的 60 / 52 / 74（原来是三个 static let，同一组数）。
    var topPadding: CGFloat = 60
    var rowHeight: CGFloat = 52
    var titleTop: CGFloat = 74
    /// 贴着条（Duo）：标题直接靠左、顶在 `titleTop`，不做挤开 / 掉第二行（返回钮、工具钮已搬到条上）。手机永远是 false。
    var leadingTitle: Bool = false

    /// 标题的框离返回字的框、离工具钮至少多少（S1 的 8）。
    static let minGap: CGFloat = 8
    /// 掉到第二行时离第一行的距离（同订阅页顶条 `PaywallTopBarRow` 两行之间的 8）。
    static let secondLineGap: CGFloat = 8

    struct Fit: Equatable {
        /// 标题相对「按整个页眉居中」的位置挪多少（右为正；没挤 = 0）。
        var shift: CGFloat
        /// 两边都不够：标题掉到第二行、靠左。
        var dropsToSecondLine: Bool
    }

    /// 纯函数：页眉宽 `width`、返回钮宽 `backWidth`（箭头 + 字，贴着页眉左缘）、标题宽 `titleWidth`、工具钮宽 `toolWidth`（0 = 没有，贴着页眉右缘）、竖栏挪的 `spineOffset`。
    /// 标题左缘能在的范围 = [返回钮右缘 + minGap, 右边的限（有工具钮：工具钮左缘 − minGap；没有：页眉右缘）− 标题宽]；范围是空的 = 两边都不够。
    /// 标题比页眉还宽 = 不动（SwiftUI 量最小尺寸时会给 0 / 30 这样的宽；页眉的高不能跟着探的宽变）。
    /// 按整个页眉居中的位置在范围里（没挤）= 不动；不在 = 挪到范围的边上。
    static func fit(width: CGFloat, backWidth: CGFloat, titleWidth: CGFloat, toolWidth: CGFloat, spineOffset: CGFloat,
                    minGap: CGFloat = STBackHeaderLayout.minGap) -> Fit {
        // 标题比整个页眉还宽（SwiftUI 量最小尺寸时给的 0 / 30 这样的宽）：挪、掉都没有意义，不动（也不让页眉的高随着探的宽变）
        guard titleWidth <= width else { return Fit(shift: 0, dropsToSecondLine: false) }
        let natural = (width - titleWidth) / 2 + spineOffset
        let lowest = backWidth + minGap
        let highest = (toolWidth > 0 ? width - toolWidth - minGap : width) - titleWidth
        if lowest > highest + STFold.tolerance { return Fit(shift: 0, dropsToSecondLine: true) }
        if natural < lowest - STFold.tolerance { return Fit(shift: lowest - natural, dropsToSecondLine: false) }
        if natural > highest + STFold.tolerance { return Fit(shift: highest - natural, dropsToSecondLine: false) }
        return Fit(shift: 0, dropsToSecondLine: false)
    }

    private struct Sizes {
        var back: CGSize
        var tool: CGSize
        var title: CGSize
    }

    private func sizes(_ subviews: Subviews) -> Sizes? {
        guard subviews.count >= (hasTool ? 3 : 2) else { return nil }
        return Sizes(back: subviews[0].sizeThatFits(.unspecified),
                     tool: hasTool ? subviews[1].sizeThatFits(.unspecified) : .zero,
                     title: subviews[subviews.count - 1].sizeThatFits(.unspecified))
    }

    private func fit(_ s: Sizes, width: CGFloat) -> Fit {
        Self.fit(width: width, backWidth: s.back.width, titleWidth: s.title.width, toolWidth: s.tool.width, spineOffset: spineOffset)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let s = sizes(subviews) else { return .zero }
        var height = topPadding + rowHeight
        guard let w = proposal.width, w.isFinite else { return CGSize(width: s.back.width + s.tool.width, height: height) }
        if !leadingTitle, fit(s, width: w).dropsToSecondLine { height += Self.secondLineGap + s.title.height }
        return CGSize(width: w, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let s = sizes(subviews) else { return }
        let rowTop = bounds.minY + topPadding
        subviews[0].place(at: CGPoint(x: bounds.minX, y: rowTop + (rowHeight - s.back.height) / 2), anchor: .topLeading, proposal: .unspecified)
        if hasTool {
            subviews[1].place(at: CGPoint(x: bounds.maxX - s.tool.width, y: rowTop + (rowHeight - s.tool.height) / 2), anchor: .topLeading, proposal: .unspecified)
        }
        let f = fit(s, width: bounds.width)
        let title = subviews[subviews.count - 1]
        if leadingTitle {
            title.place(at: CGPoint(x: bounds.minX, y: bounds.minY + titleTop), anchor: .topLeading, proposal: .unspecified)
            return
        }
        if f.dropsToSecondLine {
            title.place(at: CGPoint(x: bounds.minX, y: rowTop + rowHeight + Self.secondLineGap), anchor: .topLeading, proposal: .unspecified)
        } else {
            title.place(at: CGPoint(x: bounds.minX + (bounds.width - s.title.width) / 2 + spineOffset + f.shift, y: bounds.minY + titleTop),
                        anchor: .topLeading, proposal: .unspecified)
        }
    }
}
