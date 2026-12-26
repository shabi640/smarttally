//
//  SnippetStyle.swift
//  finance
//
//  ⚠️ 最小样式 shim（P0-A，2026-11-09）。1.0 的设计系统 `DesignSystem.swift`（`DS.*`）已删除；
//  极速记账在快捷指令 / Siri 里渲染的两份卡片 —— `TransactionSnippetViews`（保存结果）与
//  `DraftConfirmCard`（「对不对？」确认卡）—— 是这条保留链路仅有的 UI，先让它们照旧编译、照旧长相：
//    · `SnippetStyle` —— 两份卡片读到的那几枚 `DS` token，数值逐个照抄 1.0（结构与名字同 `DS`，
//      调用点只是把 `DS.` 换成 `SnippetStyle.`）；颜色的浅 / 深两值照抄，不再做高对比度档；
//    · `DraftFieldRow` / `EvidenceChip` —— 确认卡用的两颗组件，原样搬自 `DesignSystem.swift`
//      （只把 `DS.` 换成 `SnippetStyle.`）。
//  ⛔ v7 的新界面别用这里的任何东西（v7 的设计层是 `ST`，契约 §2）；这两份卡片之后由别的 agent
//  按 v7 风格重做，届时连同本文件一起删。
//

import SwiftUI
import UIKit

/// 8-bit sRGB 浅 / 深两值的自适应色（1.0 `Color(light:dark:)` 的简化版，故意不扩展 `Color`，免得和 v7 设计层撞名）。
fileprivate func snippetColor(light: UInt32, dark: UInt32) -> Color {
    func rgb(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1)
    }
    return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? rgb(dark) : rgb(light) })
}

/// 见文件头：快捷指令卡片读的 `DS` token 子集（值照抄 1.0）。
enum SnippetStyle {
    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
    }
    enum Width {
        static let evidence: CGFloat = 90
    }
    enum Chip {
        static let height: CGFloat = 32
    }
    enum Hit {
        static let min: CGFloat = 44
    }
    enum Ink {
        static let primary = snippetColor(light: 0x1C1B18, dark: 0xF2F0EB)
        static let secondary = snippetColor(light: 0x6E6B63, dark: 0xA8A49B)
        static let tertiary = snippetColor(light: 0x8A867D, dark: 0x8B877E)
    }
    enum Palette {
        static let accent = Color("AccentColor")
        static let accentInk = snippetColor(light: 0x005639, dark: 0x64B893)
        static let accentFill = snippetColor(light: 0x0E6244, dark: 0x64B893)
        static let onAccent = snippetColor(light: 0xFFFFFF, dark: 0x141410)
        static let refund = snippetColor(light: 0x00707F, dark: 0x4FC8DC)
        static let caution = snippetColor(light: 0xA6540B, dark: 0xFF9F0A)
        static let success = refund
    }
    enum Surface {
        static let card = snippetColor(light: 0xFFFFFF, dark: 0x211F1C)
        static let chip = snippetColor(light: 0xF3F1EC, dark: 0x2C2A24)
    }
    enum Fill {
        static let neutralChip = Surface.chip
    }
    enum Font {
        static let heroAmount = SwiftUI.Font.system(.largeTitle).weight(.bold).monospacedDigit()
        static let rowAmount = SwiftUI.Font.system(.title3).weight(.semibold).monospacedDigit()
        static let rowTitle = SwiftUI.Font.system(.body).weight(.medium)
        static let meta = SwiftUI.Font.system(.subheadline)
        static let micro = SwiftUI.Font.system(.footnote)
        static let chip = SwiftUI.Font.system(.subheadline).weight(.medium)
    }
}

// MARK: - 组件：DraftFieldRow / EvidenceChip（确认卡片用，也可用在 App 内）

/// 草稿的一行：字段名 + 值 +（可疑时）橙点 + 可点开的 chevron。
///
/// 只负责画，不带交互 —— 卡片那边用 `Button(intent:)` 把它包起来，
/// App 内则可以直接放进 Form。这样同一套视觉在两个进程里长得一模一样。
///
/// ⭐ 2026-09-23 小字收口批（规格 R6「行内装饰小图标删」）：行首那枚字段符号
/// （storefront / creditcard / tag / calendar）**不再画** —— 紧挨着它的字段名说的是同一件事，
/// 它只多占一列、多一档灰。一行只剩两档字：字段名 `meta`（15pt 次级墨）+ 值 `rowTitle`（17pt medium）。
/// ⚠️ 2026-09-28 UI 简化第三轮收尾批：09-23 留着没删的那一格 `systemImage` 参数（不参与渲染、
///   只为当时并行改的调用点不断签名）删了，唯一的调用点 `DraftConfirmCard.row(_:)` 同批去掉那个实参。
///   `DraftField.systemImage` 本身**没删**：记账表单（`AddTransactionFormView.fieldRow`）还在画它。
struct DraftFieldRow: View {
    let label: String
    let value: String
    /// 可疑：值旁边亮一个橙点。**不用红色** —— 这不是错误，只是「建议看一眼」。
    var flagged: Bool = false
    /// 用户已经改过这一格：值用强调色，让「我动过哪里」一眼可见。
    var edited: Bool = false
    /// 展开态：chevron 朝下。
    var expanded: Bool = false
    /// 这一行**能不能点开**。`false` 时不画 chevron。
    ///
    /// 存在的理由：chevron 是一句承诺（「按这里会展开」）。一行**不可点**却画着 chevron
    /// 就是幽灵箭头 —— 用户按下去没反应，然后不再相信这个界面里别的 chevron。
    /// 默认 `true` = 既有调用点零变化（它们都是真能点开的）。
    var showsChevron: Bool = true

    /// ⚠️ 显式 init 原来是**必需**的：图标列那支 `private` 的 @ScaledMetric 会把编译器合成的
    /// 逐成员 init 也降成 private，跨文件的调用点当场编译不过。2026-09-23 那支度量随图标一起删了，
    /// 2026-09-28 `systemImage` 参数也删了；init 留着是为了给带默认值的那几格一份稳定的签名。
    /// 今天跨文件的调用点只有 `DraftConfirmCard.row(_:)` 一处（`TransactionSnippetViews` 早就不调它了）。
    init(label: String,
         value: String,
         flagged: Bool = false,
         edited: Bool = false,
         expanded: Bool = false,
         showsChevron: Bool = true) {
        self.label = label
        self.value = value
        self.flagged = flagged
        self.edited = edited
        self.expanded = expanded
        self.showsChevron = showsChevron
    }

    var body: some View {
        HStack(spacing: SnippetStyle.Spacing.md) {
            // 行名走 `meta`（2026-09-23 起 15pt）。⛔ 不降到 `micro`：它是行名不是角标。
            // （2026-09-06 验收轮 6 · r6-M01 之前是废弃档 `.caption`(12pt)；2026-09-23 之前
            //  它左边还有一枚同档的字段符号，R6 删了 —— 碑在类型头上。）
            Text(label)
                .font(SnippetStyle.Font.meta)
                .foregroundStyle(SnippetStyle.Ink.secondary)

            Spacer(minLength: SnippetStyle.Spacing.sm)

            if flagged {
                Circle()
                    .fill(SnippetStyle.Palette.caution)   // 裸 .orange 在浅色下只有 2.20:1，见 token 注释
                    .frame(width: SnippetStyle.Spacing.sm, height: SnippetStyle.Spacing.sm)
            }

            Text(value)
                // 2026-09-23 小字收口批：`.callout`(16) medium → `SnippetStyle.Font.rowTitle`（17 medium）——
                // 16 与正文 17 只差 1pt，不构成层级（`SnippetStyle.Font` 那块碑）；值是这一行的内容，落正文档。
                .font(SnippetStyle.Font.rowTitle)
                // 改过的值用 accentInk：这是**文字**（17pt 正文档），文字档一律走 accentInk ——
                // 浅 #005639 压白卡 8.79:1 / 暗 #64B893 压暗卡 6.90:1（2026-08-20 实算）。
                .foregroundStyle(edited ? SnippetStyle.Palette.accentInk : .primary)
                .lineLimit(1)
                .truncationMode(.middle)

            if showsChevron {
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    // 2026-09-23 起随 `micro` 抬到 13pt：它挨着 17pt 的值、不在固定宽的槽里，跟着抬。
                    .font(SnippetStyle.Font.micro)
                    .foregroundStyle(SnippetStyle.Ink.tertiary)   // 纯装饰 chevron：tertiary 的合法用途
                    // 互斥切换 = `.replace`（动效四类语义的第一类）：上下两支箭头是
                    // **同一个状态的两个值**，硬切会让「按下去到底发生了什么」失去回执。
                    // `.downUp` 让新符号从下方推入 —— 方向与「展开了」这件事同向。
                    //
                    // ⚠️ 这里不判 Reduce Motion，也**不需要**判：`contentTransition` 只在
                    // 动画事务里播，而翻转 `expanded` 的调用点自己走 `SnippetStyle.Motion.content(reduce)`
                    // （Reduce Motion 下那支返回 nil = 没有事务 = 符号直接换掉）。
                    // 判据留在一处，组件不重复一遍。
                    .contentTransition(.symbolEffect(.replace.downUp))
            }
        }
    }
}

/// 候选胶囊：值 + 下面一行「为什么它是候选」的小字证据（小票上它左边的标签、或来源）。
///
/// 证据那一行是这个组件存在的理由 —— 光看 `711.50` 和 `168.00` 用户没法判断该点哪个，
/// 看到 `總計` / `清蒸比目魚` 就能一眼选对。
struct EvidenceChip: View {
    let text: String
    var evidence: String?
    var selected: Bool = false
    /// 值放不下时**先缩后截**（下限 60%）。
    ///
    /// 默认 `false` = 与改动前逐像素相同。装**金额**的调用点传 `true`
    /// （`amountCandidateStrip`）：金额宁可小一号，也不许被截成一个能读错的数。
    /// ⚠️ 只作用在**值**上，刻意不碰下面那行证据小字 —— 本机实测（默认档 `large`
    /// 逐像素对照）：靠外面挂 `.minimumScaleFactor` 会连证据一起缩，
    /// 于是 `DESCUENTO C…` 变成小一号的 `DESCUENTO CLIENTE`，默认字号下就变了样。
    /// ⚠️ 也刻意不做成「组件默认开」：只装店名的那一处（`frequentMerchantStrip`，2026-09-04 M-16 起
    /// 宽度不封顶、商户名不截）用不着缩，开了反而让长店名平白小一号。
    var scalesValueToFit: Bool = false

    // ⚠️ 这里原来还有两格参数与一支量宽的 `@State`，2026-09-28 UI 简化第三轮收尾批一起删了：
    //    · `blursEvidence`（证据小字参与金额模糊）与 `pillCoversEvidence`（胶囊撑到与证据小字同宽，
    //      2026-09-04 M-16）—— 两格都只为**常用商户条**底下那行「上次 £4.75」而设，那行字 2026-09-23
    //      小字收口批删了（碑在 `AddTransactionFormView.frequentMerchantStrip`），从此没有调用点传 true；
    //    · `evidenceMeasured` + `.onGeometryChange`（给 `pillCoversEvidence` 那一档量证据宽）与
    //      胶囊 `.frame(minWidth:)` 那一支、证据行上的 `.moneyBlur(blursEvidence)`。
    //    今天剩下的两个调用点（记账表单与确认卡片的候选条）证据都是**出处**（「總計」「原文」），
    //    不是钱、不糊，宽度封在 `evidenceWidth` 里。要加回来：`git show b68bbf4:finance/DesignSystem.swift`。

    /// 证据小字的最大宽度随字号长 ——
    /// 宽度不跟着长，调大字号只会让它更早被截掉，而这一行的全部价值就在于
    /// 「看得清它写了什么」。默认档 = 90pt。
    /// ⚠️ 2026-09-23 小字收口批：证据小字随 `micro` 从 11 抬到 13（`.footnote`）⇒ `relativeTo:` 同批
    ///    改绑 `.footnote`（宽度跟着**它自己那行字**的曲线长）。基准 90 没动 —— 默认档下同一个 90 装的是
    ///    13pt 的字。2026-10-02真实相册余额样本自然进入金额0疑点：两颗候选宽90pt，
    ///    长出处实际截成“CASH ACC…”/“AVAILABLE…”，完整原文仍在读屏label；见V6/390-candidate-evidence-r28。
    ///    这是当前90pt封顶的实测，不冒称与11pt旧版做过逐像素对照。
    @ScaledMetric(relativeTo: .footnote) private var evidenceWidth = SnippetStyle.Width.evidence

    init(_ text: String,
         evidence: String? = nil,
         selected: Bool = false,
         scalesValueToFit: Bool = false) {
        self.text = text
        self.evidence = evidence
        self.selected = selected
        self.scalesValueToFit = scalesValueToFit
    }

    var body: some View {
        // ⭐ 2026-09-03 验收轮 1（定稿⑥）：证据小字与胶囊**左对齐**（`padding-left 12` = 胶囊自己的
        //   横向内边距，于是小字与胶囊里的字同一条左缘）。改动前 VStack 默认居中，「上次 £36,15」
        //   比「Tesco」宽就把胶囊顶到中间（实测 `05`：小字 32.67–92.0、胶囊 35–90）；AX5 下更甚
        //   （小字 34.0、胶囊 86.0）。
        VStack(alignment: .leading, spacing: SnippetStyle.Spacing.xs) {
            Text(text)
                // 15pt（定稿⑥，碑在 `SnippetStyle.Font.chip`）；选中加粗。
                .font(SnippetStyle.Font.chip)
                .fontWeight(selected ? .bold : .medium)
                // 与 `CategoryChip` 同病同修：不加单行约束时，辅助功能字号下这里会
                // 竖排断字并溢出胶囊背景。这颗胶囊装的往往是**金额**（「€34,80」），
                // 折成「€34,」/「80」两行读起来就是另一个数。
                // 缩放是可选的（见 `scalesValueToFit`）；`1` 就是 SwiftUI 的默认值，
                // 关掉时与不写这一行等价。截断模式刻意不写死，由调用点/环境决定。
                .lineLimit(1)
                .minimumScaleFactor(scalesValueToFit ? 0.6 : 1)
                .padding(.horizontal, SnippetStyle.Spacing.md)
                // 高 32：垂直内边距 `xs` + `minHeight`（算式在 `SnippetStyle.Chip.height` 上；与 `CategoryChip` 同一条）。
                // ⚠️ `alignment: .leading` 只是保险（这颗框只管高度、宽度随内容，两档得一个样）。
                //    （历史：2026-09-03 验收轮 1 `after/rounds/round-1-fix/05` 量到常用商户条首颗胶囊**底色**的可见左缘在
                //    **17.8**、来源没定位；那一版胶囊下面还有一行「上次 £…」证据小字，09-23 第 303 条删了。）
                //    ⭐ 2026-10-20 复量（shots-1 · B079，zh、浅、AA 关，3x 逐像素、取胶囊竖直中线 ±1px 三行）：**1.8pt 残差不在了**。
                //    iOS 27.0 iPhone 18 Pro（402pt）/ iPhone 17e（390pt）、iOS 26.5 iPhone 17 Pro（402pt）三台同值 ——
                //    首颗 AX 框 x **16.0**、底色最左着色列 **16.0**（按覆盖率插值 16.22）；第二颗底色左缘 89.67 = 它自己的
                //    AX 框 x（零偏移，两颗之间缝 8.0）；AX5 档首颗 16.0（插值 16.12）。Pro Max（440pt）上改前整条在 20.0，
                //    那是纸区吃系统分组边距，不是这颗框 —— 已在 `AddTransactionFormView.amountSection` 末尾钉成 16（裁定 345）。
                //    证据 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/shots-1/b079-capsule/`；裁定 163 同批改口。
                // （2026-09-28 起这里不再有 `minWidth` 那一支 —— 碑在 `scalesValueToFit` 下面。）
                .frame(minHeight: SnippetStyle.Chip.height, alignment: .leading)
                // ⚠️ 这里的强调色**保留在字上**（不像 CategoryChip 那样中性化）：候选胶囊是
                // 真能按的东西（外面包着 `Button(intent:)`），accent 出现在可交互物上
                // 正是单一强调色纪律要的。
                // ⭐ 2026-09-03 验收轮 1（定稿⑥「候选 = 同底 + accentInk」/ 简报 §4.2-1「accent 10%
                //   合成底只当 tile 底」）：未选底从 `accent.opacity(0.1)`（压表单纸合成 `#E3EBE7`）
                //   换成实色衬底 `SnippetStyle.Surface.chip` —— 与分类胶囊同一支底，一屏只有一种未选底。
                // 实算（2026-09-03，8-bit）：选中 accentFill + onAccent（浅 白字 **7.37** / 暗 近黑字 7.75）；
                // 未选 `accentInk` 压 chip：浅 `#005639` on `#F3F1EC` = **7.78** / 暗 `#64B893` on
                // `#2C2A24` = **6.03**。
                // ⚠️ 暗档 accentInk 与 accent 同值（J31）：选中/未选在暗面**不靠两档明度**分，
                // 靠「实心底 + 近黑字 vs 淡底 + 绿字」的底色反转。
                .background(selected ? SnippetStyle.Palette.accentFill : SnippetStyle.Surface.chip)
                .foregroundStyle(selected ? SnippetStyle.Palette.onAccent : SnippetStyle.Palette.accentInk)
                .clipShape(Capsule())

            if let evidence, !evidence.isEmpty {
                Text(evidence)
                    // （2026-09-23 小字收口批起 `micro` = 13pt。）
                    // 原来是写死的 9pt + .tertiary —— 低于 iOS 的可读下限，
                    // 而且既不跟随辅助功能字号、对比度也最弱。
                    // 这一行是 EvidenceChip 存在的**理由**（看到「總計」才知道该点哪个候选），
                    // 让它成为整个组件里最难读的东西是本末倒置。
                    // 层级改由「主文本有底色胶囊 + 可加粗」承担，不再靠把证据缩小。
                    .font(SnippetStyle.Font.micro)
                    .foregroundStyle(SnippetStyle.Ink.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    // 与胶囊里的字同一条左缘（胶囊横向内边距 `md`；碑在上面那颗 VStack 上）。
                    .padding(.leading, SnippetStyle.Spacing.md)
                    // 封在 90pt 里（理由写在 `SnippetStyle.Width.evidence` 上）。
                    // 🕶️ 不糊：证据是**出处**不是钱（碑在 `scalesValueToFit` 下面那格注释）。
                    .frame(maxWidth: evidenceWidth, alignment: .leading)
            }
        }
    }
}

