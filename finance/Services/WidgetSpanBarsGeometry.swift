//
//  WidgetSpanBarsGeometry.swift
//  finance ∩ PayLogWidgetExtension（两 target 共编）
//
//  主屏中号 widget 右列那排柱子的**几何**（2026-09-21 重画，裁定 282）。
//  只有几何住在这里 —— 纯函数、只依赖 CoreGraphics。住在共编文件里的理由与
//  `OverviewWidgetSnapshot.barsNeedApproxMark(for:)` 同一条：widget 侧的 `private` 成员
//  financeTests 一个断言都够不着，而这排柱子有三条**不许说谎**的性质要有会红的读者
//  （线性映射 / 零不给地板 / 负值在零线下），见 `financeTests/WidgetSpanBarsGeometryTests.swift`。
//  画法（`Shape` + 三层取色 + `.accented` 档）住在 `PayLogWidget/MonthSpendWidget.swift` 的 `SpanBars`。
//

import CoreGraphics

/// 这排柱子的全部数字。**只住这里**，⛔ 不在调用点裸写。
///
/// 取值出处：2026-09-21 重画那一批（五路互不知情的设计 + 三路评审，工作目录
/// `scratchpad/widget-bars-2026-09-20/`），全部在宿主 Mac `ImageRenderer` 渲染台 @3x 上看图定的。
enum WidgetSpanBarsSpec {
    /// 图带高度 = 左列三行文字块的**光学高度**（标签字头 → 笔数那行字脚）。
    /// 渲染台 @3x 实测标签第一行墨 px 196、笔数行字脚 px 369 ⇒ 173px。
    /// ⇒ 最高柱头齐标签字头、柱脚（零基线）压在笔数行字脚上：图和字读成同一条带。
    /// ⚠️ 这个数是**渲染台**（宿主 Mac、字号钉死 13 / 22 / 11pt）量的，⛔ 不是真机量的。
    /// ⭐ 落地后在**模拟器主屏**上复核过一次（iPhone 17 / iOS 26.5，@3x 全屏实截，默认字号，
    /// `scratchpad/EVIDENCE-WBARS/10`–`13` 四张，按柱色掩膜逐行取行程）：最高柱顶 px **431** = 标签字头
    /// px **431**；柱脚 px **603**、笔数那行字脚 px **602**（差 1px）；四张（按月 / 按天 × 浅 / 暗）同值。
    static let band: CGFloat = 173.0 / 3
    /// 图带上、下各留的一格。上格 = 头顶那枚 `≈` 的位置，下格 = 净退款柱往下挂的深度。
    /// 上下同值 ⇒ 外框中心 = 图带中心 = 行中心（`mediumTopRow` 的 `.center` 对齐不用动）。
    static let pad: CGFloat = 52.0 / 3
    /// 上格比下格多的那 1 个物理像素（@3x）：文字块的光学中心比行中心低半个像素
    /// （渲染台实测：行中心 px 282，标签字头 196 / 笔数字脚 369 的中点 px 282.5）。
    /// 53 + 173 + 52 = 278px 是偶数 ⇒ 外框在 396px 高的行里居中不落半像素。
    static let groundNudge: CGFloat = 1.0 / 3
    /// 柱距上限。7 根照铺满算柱距会到 ~30pt —— 要么柱子胖成砖、要么缝宽成栅栏。
    /// 封顶之后根数少的那一档整排收窄、**贴右缘**（「现在」永远在同一个位置）。
    static let maxPitch: CGFloat = 22
    /// 柱宽占柱距的份额（其余是缝）⇒ 柱永远比缝宽。
    /// 渲染台三档对照（`compare-D-final-width.png`）：0.55 偏稀、0.667 在按天档成砖、0.60 两头站得住。
    static let barShare: CGFloat = 0.6
    /// 柱宽上限（柱距再宽，柱子也不再跟着胖）。
    static let maxBar: CGFloat = 12
    /// 柱宽下限：算出来的柱宽不足这个数 ⇒ **整排不画**（右列留空）。
    /// 一排 1–2pt 宽的细丝不是柱子，是条形码 —— 正是这次重画要治的病。12 根时对应槽宽 58pt
    /// （`WidgetSpanBarsGeometry.minimumWidth`：@3x 174px / @2x 116px，各减 0.01px）；
    /// 2026-09-21 那批实拍里最窄的那一格柱组宽 166.33pt（槽约 169pt，左列 `≈ €6 773,23`），只有长金额把左列撑宽时
    /// （AX 大字号下更早）才会碰到这条。
    /// ⭐ **窄槽退化规则（2026-10-13 B047 修）**：槽宽 < `minimumWidth` 时，**柱子与头顶那枚 `≈` 一起不画**
    /// （`ApproxMarkedBars` 用同一个门槛选档，≈ 与柱同生同灭）；右列只剩一个零墨的空槽，趋势读屏摘要照旧挂在合并句里。
    /// ⛔ 不把 `≈` 挪去左列：这一档左列那个数是**精确**的（`barsNeedApproxMark` 的条件②），挂上去就是假话。
    /// 修之前右列会只剩一枚悬空的 `≈`。够不够得着看机型与字号档 —— 2026-10-13 实拍（iOS 27.0 模拟器主屏，
    /// AX5，组件内容行宽 402pt 机 313.7pt / 440pt 机 339.3pt，地区 en_PT）：402 上金额框 222.7pt（`£12 345 678,90`）
    /// 槽 73.3pt、12 根照画；241.0pt（`£123 456 789,00`）槽约 56.7pt、一根不画（改前悬空 ≈ 就在这一格坐实）；
    /// 440 上同一个 241.0pt 槽 81.3pt、照画，265.7pt（`£1 234 567 890,00`）槽约 57.6pt、一根不画。
    /// ⚠️ 「槽约 N pt」是**推算**（组件右沿 − 左列最右沿 − 16pt），不画柱时 AX 树里没有槽元素可直接读；
    ///   在能直接读到槽宽的几格里同一公式偏 −0.1…+3.3pt（402-A +0.7、402-B +1.7、440-A +3.3、440-C +1.0）。
    ///   「< 58pt」本身由 0 根柱的像素计数实证，不靠这几个小数。
    /// 改前 / 改后逐档实拍与读数在 `docs/validation/release-followup-2026-10-11/widgets/`。
    static let minBar: CGFloat = 3
    /// 非零值的可见地板 —— 与 `AnalysisMonthPage.columnMinimumVisibleHeight`（`AnalysisView.swift`）**同值同理由**
    /// （「不是零、就得看得出有一截」）。⛔ **零不给地板**：零处线上空一格。
    /// ⛔ 别改成「柱宽 / 2」：渲染台上试过，离群月那一格 11 个小月全被抬成同高的半圆点（柱子说谎）。
    static let floorHeight: CGFloat = 2
    /// 零基线粗细（= `DS.Elevation.hairline` 同值）。按屏幕倍率落到整像素：@3x 2px、@2x 1px。
    static let hairline: CGFloat = 0.5
    /// 半分钱以内算零（`Double` 逐笔求和的尾巴不该长出一根 2pt 的地板柱）。
    /// ⚠️ 0.005 是按 **2 位小数币**定的，两头都有边界：3 位币（KWD）的 1–4 fils 会被当零；0 位币（JPY）
    /// 的和若带着小数尾巴（0.4）会长出一根地板柱。按月档与折算按天档写入侧已按币种取整、不受影响；
    /// 要根治得让调用方把「该币最小单位的一半」传进来 —— 本批没做。
    static let zeroEpsilon: Double = 0.005
}

/// 一排柱子的矩形。**同一份输入 ⇒ 同一份输出**，三层（零基线 / 过往 / 现在）共用这一份。
///
/// ## 三条不许说谎的性质（都有单测钉着）
///
/// · **一条线性映射、一个零点、一个系数**：柱高 = |值| × `unit`，正值朝上、负值朝下。
///   ⛔ 没有截断、没有分段、没有第二个系数。唯一偏离正比的是 `floorHeight` 那 2pt 地板。
/// · **零不画**（`rect == .null`），⛔ 不给地板、不给记号 —— 「没有钱」靠恒画的零基线上空一格说。
/// · **负值挂在零线下**（净退款月 / 日，红线：退款不许被抹平成 0）。负值按正值的系数画得进下格
///   ⇒ 零线不动；画不进 ⇒ 整窗 `[−down, up]` 线性装进「图带 + 下格」，零线上浮（仍只有一个系数）。
///
/// ## 横向
///
/// 全部先换成**物理像素**取整再换回 pt（柱距、柱宽、左右沿都是整像素 ⇒ 不糊边）。
/// 柱距 = 使「(n−1)·柱距 + 柱宽 ≤ 槽宽」成立的最大整数像素，再用 `maxPitch` 封顶；
/// 最右一根永远贴槽的右缘。窄到柱宽不足 `minBar` ⇒ **整排不画**（⛔ 不画半排、不画细丝）。
struct WidgetSpanBarsGeometry: Equatable {
    struct Slot: Equatable {
        /// 柱身；零值（含非有限数）为 `.null`。
        var rect: CGRect
        var isNegative: Bool
    }

    /// 与 `values` 等长、同序；画不下时为空。
    private(set) var slots: [Slot] = []
    /// 零线的 y（柱脚）。零基线贴在它的**下沿**。
    private(set) var zeroY: CGFloat = 0
    /// 柱组的左右沿（零基线的长度 = 柱组宽，⛔ 不是槽宽）。
    private(set) var spanMinX: CGFloat = 0
    private(set) var spanMaxX: CGFloat = 0
    /// 落到整像素之后的零基线粗细。
    private(set) var hairline: CGFloat = 0

    /// - Parameters:
    ///   - band: 图带的理想高度（调用方可能挂着 `@ScaledMetric`）。
    ///   - topPad / bottomPad: 图带上、下各留多少（理想值）。给的高度不够时三段**同比缩**；柱子不探出槽位
    ///     （单测按槽高 × 带不带 `≈` × @2x/@3x 扫着，容差 0.01pt）。
    ///   - scale: 屏幕倍率（`\.displayScale`）。
    init(values: [Double], in rect: CGRect, band bandIdeal: CGFloat,
         topPad: CGFloat, bottomPad: CGFloat, scale: CGFloat) {
        let n = values.count
        guard n > 0, rect.width > 0, rect.height > 0, scale > 0, bandIdeal > 0 else { return }
        func snap(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }

        // —— 横向 ——
        let widthPx = (rect.width * scale + 0.01).rounded(.down)
        let px = HorizontalPixels(scale: scale)
        // 从封顶往下减（@3x 最多六十来步）⇒ 得到的**真是**最大值。⚠️ 2026-09-21 审查打出来的：原来的起点是
        // `⌊槽宽 / n⌋ + 2`，按天 7 根 × 81–149pt 的槽会比真最大值少 ≤3px（与穷举对拍见单测）。
        var pitch = px.maxPitch
        while pitch > 2, CGFloat(n - 1) * pitch + px.bar(pitch) > widthPx { pitch -= 1 }
        let bar = px.bar(pitch)
        guard bar >= px.minBar,
              CGFloat(n - 1) * pitch + bar <= widthPx else { return }
        let rightPx = (rect.maxX * scale + 0.01).rounded(.down)
        let leftPx = rightPx - (CGFloat(n - 1) * pitch + bar)
        spanMinX = leftPx / scale
        spanMaxX = rightPx / scale
        hairline = max(1, (WidgetSpanBarsSpec.hairline * scale).rounded()) / scale

        // —— 纵向：[上格][图带][下格] ——
        let shrink = min(1, rect.height / (topPad + bandIdeal + bottomPad))
        let top = snap(rect.minY + topPad * shrink)
        let band = snap(bandIdeal * shrink)
        // 下沿向下取整、下格用「下沿 − 图带底」反推 —— ⛔ 别三段各自 `snap`：那样合计最多多出 1.5px，
        // 再叠上零线与负柱高各一次取整，负柱会探出槽位近 1pt（2026-09-21 审查探针：10,320 档槽高里 165 档超差）。
        let bottom = ((rect.minY + (topPad + bandIdeal + bottomPad) * shrink) * scale + 0.01).rounded(.down) / scale
        let depth = max(0, bottom - top - band)

        // 非有限数当 0：一根坏数不该毒掉整排的量程。
        let clean = values.map { $0.isFinite ? $0 : 0 }
        let up = max(0, clean.max() ?? 0)
        let down = max(0, -(clean.min() ?? 0))
        var unit: CGFloat = up > 0 ? band / CGFloat(up) : 0
        var zero = top + band
        if down > 0, up == 0 || CGFloat(down) * unit > depth {
            unit = (band + depth) / CGFloat(up + down)
            var upExtent = CGFloat(up) * unit
            // 正值那一侧连地板都不够高（一笔小钱 + 一笔大退款）：先给它留出地板，负值一侧共用剩下的量程。
            // 不留的话零线贴着上沿、那几根 2pt 的地板柱会顶出槽位（带 `≈` 那一档上格是 0，审查探针实测顶出 2pt）。
            if up > 0, upExtent < WidgetSpanBarsSpec.floorHeight, band + depth > WidgetSpanBarsSpec.floorHeight {
                upExtent = WidgetSpanBarsSpec.floorHeight
                unit = (band + depth - upExtent) / CGFloat(down)
            }
            zero = snap(top + upExtent)
        }
        zeroY = zero

        slots = clean.enumerated().map { index, value in
            guard abs(value) >= WidgetSpanBarsSpec.zeroEpsilon else {
                return Slot(rect: .null, isNegative: false)
            }
            var height = max(WidgetSpanBarsSpec.floorHeight, snap(CGFloat(abs(value)) * unit))
            // 负柱不许探出下沿（只夹取整误差那不到 1px；量程本身是按下沿算的）。
            if value < 0 { height = min(height, max(WidgetSpanBarsSpec.floorHeight, bottom - zero)) }
            return Slot(rect: CGRect(x: (leftPx + CGFloat(index) * pitch) / scale,
                                     y: value > 0 ? zero - height : zero,
                                     width: bar / scale, height: height),
                        isNegative: value < 0)
        }
    }

    /// 画得出一整排 `count` 根的**最窄槽宽**（pt）：槽宽 ≥ 它 ⇔ `slots` 非空（2026-10-13，B047）。
    ///
    /// 给 widget 侧 `ApproxMarkedBars` 选档用 —— 槽比它窄时柱子一根都不画，头顶那枚 `≈` 也就不该画
    /// （判据碑在 `WidgetSpanBarsSpec.minBar`）。⛔ 别在视图里另算一个门槛：两份门槛一漂开，
    /// 就会回到「只剩一枚 `≈`」或「柱子没带 `≈`」。
    ///
    /// 算术与 `init` 横向那段是**同一份**（`HorizontalPixels`）：柱宽随柱距单调不减，所以最窄的一排
    /// 就是「柱宽恰好够到 `minBar` 的最小柱距 p₀」那一排，宽 `(n − 1)·p₀ + 柱宽(p₀)` 个像素；
    /// 返回 `(那个像素数 − 0.01) / scale`，与 `init` 里「槽宽 × scale + 0.01 再向下取整」逐像素同源。
    /// 12 根：@3x p₀ = 15px、柱宽 9px ⇒ 174px；@2x p₀ = 10px、柱宽 6px ⇒ 116px —— 两档都是 58pt（减 0.01px）。
    /// 单测按根数 1…12 × @2x / @3x × 八分之一像素步长扫着（`WidgetSpanBarsGeometryTests`）。
    /// `count <= 0` 或 `scale <= 0` ⇒ `.infinity`（`init` 在这两种入参下一根都不画）。
    static func minimumWidth(count: Int, scale: CGFloat) -> CGFloat {
        guard count > 0, scale > 0 else { return .infinity }
        let px = HorizontalPixels(scale: scale)
        var pitch: CGFloat = 1
        while px.bar(pitch) < px.minBar {
            guard pitch < px.maxPitch else { return .infinity }
            pitch += 1
        }
        return (CGFloat(count - 1) * pitch + px.bar(pitch) - 0.01) / scale
    }

    /// `\.displayScale` 读成 0 时按 @3x 算（防御：就是 `SpanBars` 原来就地写的那个三元，原样搬来）——
    /// `SpanBars` 与 `ApproxMarkedBars` 共用这一句，⛔ 别各写一个三元（两边倍率一不同，门槛就差出半档）。
    static func effectiveScale(_ displayScale: CGFloat) -> CGFloat {
        displayScale > 0 ? displayScale : 3
    }

    /// 横向那几个整像素量（`init` 与 `minimumWidth` 共用这一份，⛔ 别拆回两份就地算式）。
    private struct HorizontalPixels {
        let maxPitch: CGFloat
        let maxBar: CGFloat
        let minBar: CGFloat

        init(scale: CGFloat) {
            maxPitch = (WidgetSpanBarsSpec.maxPitch * scale).rounded()
            maxBar = (WidgetSpanBarsSpec.maxBar * scale).rounded()
            minBar = max(2, (WidgetSpanBarsSpec.minBar * scale).rounded())
        }

        /// 柱距（px）⇒ 柱宽（px）：份额取整、至少 1px、封顶 `maxBar`。
        func bar(_ pitch: CGFloat) -> CGFloat {
            min(maxBar, max(1, (pitch * WidgetSpanBarsSpec.barShare).rounded()))
        }
    }
}
