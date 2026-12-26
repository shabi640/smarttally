//
//  KeeperAnswerCardParts.swift
//  finance · v7 AI 接口批 · 块的那几张共用的零件（单元 A2；契约 docs/v7/ai/AI-CONTRACTS.md §2.5、§3）
//
//  聊天里的卡比页面上的同名组件紧一号（kit.css 866–989 行的 `.cmp` / `.att` 覆盖），所以这里另画，⛔ 不改 `Design/` 里的组件：
//  · `KeeperSlip`（`.rc.att`）：贴在答案卡 / 某一天的卡下面的那张小票、月结单卡、一行小票卡。
//      .rc.att { margin-top: 8px; padding: 8px 12px 14px }  .row { padding: 4px 0 }  .row .n { 13px }  .row .a { 17px }
//      .t .stamp { font-size: 11px; padding: 3px 5px 3px 7px; letter-spacing: .2em }  .t .stamp.s2 { margin-left: -4px }  .t b { 22px }
//      其余照 `.rc`（STReceipt.swift 的文件头）：纸白、锯齿底；白天 #FFFFFF + 里面一圈 2px 黑边。
//  · `KeeperCardFoot`（kit.js `cfoot`）：左边就地动作（展开 / 收起），右边带你离开聊天（黑底荧光黄）。
//      .cfoot { margin-top: 6px; flex; space-between; gap: 8px }  span { padding: 8px 10px 7px; font: 900 11px/1; letter-spacing: .06em }
//      .l { --panel 底、2px --line 边、--ink 字 }  .r { 黑底、荧光黄字、2px 荧光黄边 }  白天 .l { #FFFFFF、黑边 }  .r { 黑边 }  英文字距 .02em
//  · `KeeperCardStickers`（卡后面那排 `<div class="picks">${stk(…)}</div>`）：斜贴的 `stk` 贴纸，flex-wrap、gap 8、margin-top 8
//    （旋转和 3,3 的阴影是画上去的，不占布局，照 CSS 的 transform / box-shadow）。
//  · `KeeperCardRows`：会话流里的小票行（答案卡、某一天的卡、一行小票卡）。
//

import SwiftUI
import SwiftData

// MARK: - 小票行

@MainActor
enum KeeperCardRows {

    /// 行左边那一列写什么：日期「11.24」（答案卡）/ 时刻「09:10」（某一天的卡）/ 今天的写时刻、更早的写日期（一行小票卡）。
    enum Clock { case date, time, auto(now: Date) }

    /// 按 id 取小票、保持给的顺序（取不到的跳过）。`showShop`：nil = 自动（≥ 2 行且全是同一家店就不写店名，稿图 15；否则写，稿图 79 / 80）。
    /// `iouDirTags`：分栏的答案卡（钱两个方向都有）里欠条本身那几行也带方向标（第五轮 R5A · UI-SPEC §3.24「下面贴的小票」、稿图 190）。
    static func rows(ids: [UUID], clock: Clock, showShop: Bool? = nil, iouDirTags: Bool = false, context: ModelContext,
                     lang: String) -> [STReceiptRowModel] {
        guard !ids.isEmpty else { return [] }
        let fetched = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { ids.contains($0.id) }))) ?? []
        let byID = Dictionary(fetched.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let list = ids.compactMap { byID[$0] }
        let shops = Set(list.filter { $0.entryKind == nil }.map { TransactionManager.categoryFoldKey($0.category) })
        let show = showShop ?? !(list.count >= 2 && shops.count == 1 && list.allSatisfy { $0.entryKind == nil })
        return list.map { row($0, clock: clock, showShop: show, iouDirTags: iouDirTags, context: context, lang: lang) }
    }

    /// 一行。钱庄的行（进账、存取、欠条、报销）照 `KeeperAnswerRows.row`（= 钱庄页的写法，⛔ 不另写一套）；
    /// 店里的小票：商家（没有就印店名）· 「店 · 备注」· 不带号的数（退款绿「+」）；标签只贴一个：固定 > 税 > 补记（稿图 80）。
    static func row(_ t: Transaction, clock: Clock, showShop: Bool, iouDirTags: Bool = false, context: ModelContext?,
                    lang: String) -> STReceiptRowModel {
        var r: STReceiptRowModel
        if t.entryKind != nil {
            r = KeeperAnswerRows.row(t, lang: lang, context: context, iouDirTag: iouDirTags)
        } else {
            let shop = ShopNaming.displayName(canonical: t.category, lang: lang)
            let merchant = t.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
            let note = (t.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let sub: String? = showShop ? (note.isEmpty ? shop : "\(shop) · \(note)") : (note.isEmpty ? nil : note)
            r = STReceiptRowModel(id: t.id.uuidString, tm: "", n: merchant.isEmpty ? shop : merchant, s: sub,
                                  amount: STMoney.bare(t.amount, t.currencyCode), kind: t.amount < 0 ? .income : .normal,
                                  tag: tag(t, lang: lang))
        }
        r.tm = clockText(t.date, clock)
        return r
    }

    static func tag(_ t: Transaction, lang: String) -> String? {
        if t.source == ReceiptSource.bill { return L("固定", "FIXED", lang) }
        if t.isTax { return L("税", "Tax", lang) }
        if t.isLateEntry { return L("补记", "LATE", lang) }
        return nil
    }

    static func clockText(_ date: Date, _ clock: Clock) -> String {
        switch clock {
        case .date: return STDates.md(date)
        case .time: return STDates.hm(date)
        case .auto(let now): return StreetClock.calendar.isDate(date, inSameDayAs: now) ? STDates.hm(date) : STDates.md(date)
        }
    }
}

// MARK: - .rc.att

/// 小票的合计行（`.t`）：左 TOTAL、右金额；章盖在中间（`.rc .t .stamp`），第二枚紧贴金额。
struct KeeperSlipTotal {
    var label: String
    var amount: String
    var stamp: String?
    var stamp2: String?
}

struct KeeperSlip: View {
    var head: String?
    var headR: String?
    var rows: [STReceiptRowModel]
    /// 前几行一直在；之后的行是展开出来的（展开 / 收起时逐行错开 40ms，UI-SPEC §3.18「动效」）。
    var fixedRows: Int = .max
    /// 别的币种的小标题（第五轮 R5A · 稿图 187 / 188 `.rc .curhead`）：键 = 它下面那一行的 id，画在那一行前面。
    var heads: [String: KeeperSlipCurHeadModel] = [:]
    var total: KeeperSlipTotal?
    var meta: (String, String)?
    var onTapRow: ((STReceiptRowModel) -> Void)?

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let light = scheme == .light
        VStack(alignment: .leading, spacing: 0) {
            if head != nil || headR != nil {
                KeeperSlipHead(head: head ?? "", headR: headR ?? "", en: en)
            }
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                KeeperSlipEntry(head: heads[r.id], model: r, divider: i < rows.count - 1 || total != nil || meta != nil,
                                onTap: onTapRow)
                    .transition(transition(i))
            }
            if let total {
                KeeperSlipTotalRow(total: total, en: en)
            }
            if let meta {
                KeeperSlipMeta(left: meta.0, right: meta.1)
            }
        }
        .foregroundStyle(ST.Color.black)
        .padding(.top, 8)
        .padding(.horizontal, 12)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(light ? ST.Color.pureWhite : ST.Color.white)
        .overlay { if light { Rectangle().strokeBorder(ST.Color.black, lineWidth: 2) } }
        .compositingGroup()
        .clipShape(STZigzagBottom())
        .stDefaultMargin(top: 8)
    }

    private func transition(_ i: Int) -> AnyTransition {
        guard i >= fixedRows, !reduceMotion else { return .identity }
        let delay = Double(i - fixedRows) * 0.04
        return .asymmetric(insertion: .opacity.combined(with: .offset(y: -8)).animation(.easeOut(duration: 0.2).delay(delay)),
                           removal: .opacity.animation(.easeIn(duration: 0.12)))
    }
}

/// 小票里的一行（点了开那张）；前面有别的币种的小标题就先画小标题（第五轮 R5A）。小标题不归这一行的点按。
struct KeeperSlipEntry: View {
    let head: KeeperSlipCurHeadModel?
    let model: STReceiptRowModel
    let divider: Bool
    let onTap: ((STReceiptRowModel) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let head { KeeperSlipCurHead(model: head) }
            Button { onTap?(model) } label: {
                KeeperSlipRow(model: model, divider: divider).contentShape(Rectangle())
            }
            .buttonStyle(STPressStyle())
            .disabled(onTap == nil)
        }
    }
}

/// 小票里别的币种那道小标题的两截字（`KeeperAnswerCurrencyCopy.head`）。
struct KeeperSlipCurHeadModel: Hashable, Sendable {
    var left: String
    var right: String
}

/// `.rc .curhead`（kit.css 1358–1359，稿图 187 / 188）：排在主币种的行后面，一道 2px 黑虚线 + 一行等宽小字，
/// 左「EUR · 欧元 · 另算」右「1 张欠条 · €40」。
///   .rc .curhead { flex; space-between; gap 8; margin-top 6; padding 7 0 3; border-top 2px dashed #0C0C0E;
///                  font 700 9px/1 mono; letter-spacing .14em; color #4F4E4A }
///   .rc .curhead span:last-child { letter-spacing .04em; white-space: nowrap }
/// 小票纸两种主题都是纸白，颜色不跟主题。
struct KeeperSlipCurHead: View {
    let model: KeeperSlipCurHeadModel

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(verbatim: model.left)
                .stType(.mono(9, bold: true, lh: 1, em: 0.14))
                .lineLimit(1)
            Spacer(minLength: 0)
            Text(verbatim: model.right)
                .stType(.mono(9, bold: true, lh: 1, em: 0.04))
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundStyle(ST.Color.hex(0x4F4E4A))
        .padding(.top, 2 + 7)                       // 2px 虚线 + padding-top 7
        .padding(.bottom, 3)
        .overlay(alignment: .top) { STDashLine(color: ST.Color.hex(0x0C0C0E), width: 2) }
        .padding(.top, 6)                           // margin-top 6
        .accessibilityElement(children: .combine)
    }
}

/// `.rc .h`：mono 11 粗、字距 .12em（英文 .06）、大写；下面 6、2px 黑虚线、再 6。
struct KeeperSlipHead: View {
    let head: String
    let headR: String
    let en: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            STHeadSplit {
                Text(verbatim: head).lineLimit(1)
            } right: {
                Text(verbatim: headR).lineLimit(1).fixedSize()
            }
            .stType(.mono(11, bold: true, lh: 1.6, em: en ? 0.06 : 0.12, upper: true))
            .padding(.bottom, 6)
            STDashLine(color: ST.Color.hex(0x000000), width: 2)
                .padding(.bottom, 6)
        }
    }
}

/// `.rc.att .row`：grid 40px 1fr auto、gap 8、padding 4 0；名字 700 13/1.3、小字 mono 10/1.4 #666、金额 Anton 17。
struct KeeperSlipRow: View {
    let model: STReceiptRowModel
    var divider: Bool = true
    /// 放大显示的 320（题 619 A · 第 12 处）：日期列 40 → 34（五个等宽字约 32），省出来的给名字那列，两个标签才排得下一行。
    @Environment(\.stTight) private var tight

    var body: some View {
        let m = model
        let grey = ST.Color.hex(0x999999)
        HStack(alignment: .center, spacing: 8) {
            Text(verbatim: m.tm)
                .stType(.mono(10, lh: 1.3, em: 0.02))
                .foregroundStyle(ST.Color.hex(0x666666))
                .frame(width: tight ? 34 : 40, alignment: .leading)
            KeeperSlipRowName(model: m)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: (m.kind == .income ? "+" : "") + m.amount)
                .stType(.display(17, lh: 1, em: 0.01))
                .foregroundStyle(m.kind == .income ? ST.Color.green : (m.kind == .big ? ST.Color.orange : ST.Color.black))
                .fixedSize()
        }
        .padding(.vertical, 4)
        .padding(.bottom, divider ? 1 : 0)
        .overlay(alignment: .bottom) {
            if divider { STDashLine(color: grey, width: 1, dotted: true) }
        }
        .frame(maxWidth: .infinity)
    }
}

/// 名字（+ 标签）与下面那行小字。
struct KeeperSlipRowName: View {
    let model: STReceiptRowModel

    /// 标签 `vertical-align: middle` 用的 x 高（V1 照稿图 PNG 量的，不是字体的 0.543）。量法：相邻点线的间距、标签黑底的上下沿，@2x 像素。
    /// · 稿图：带标签的行比不带的高 1pt（80 Trainline〔税〕那行 82 vs 别的行 80），标签顶在行内容顶下 1pt（84 小李〔借出〕：小票顶下 26）。
    /// · 用 0.543 时：实拍那行 84.7（高出 2.35pt），标签顶在小票顶下 28.7 —— 名字的基线本来就比稿图低（80 Currys 没标签、行高相同，
    ///   名字墨迹顶实拍低 1.15pt；84 小李低 1.35pt；设计层 `STType` 的基线，见 V1-NOTES ⑤），标签按它对中就跟着低、把行撑高。
    /// · 0.75 = 0.543 + 2 × 1.35 / 13（标签上移 1.35pt）之后实拍：Trainline 那行 82、小李的标签顶在小票顶下 26，和稿图一样；
    ///   代价是标签相对名字的高低：标签中心比名字墨迹中心低 0.33pt（稿图低 1.75pt）—— 名字那 1.35pt 要设计层改了基线才回得来。
    static let tagXHeight: CGFloat = 0.75

    /// 放大显示的 320（题 619 A · 第 12 处）。
    @Environment(\.stTight) private var tight

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if tight {
                KeeperSlipRowNameTight(model: model) { nameLine }
            } else {
                nameLine
            }
            if let s = model.s {
                KeeperSlipRowSub(text: s)
                    .foregroundStyle(ST.Color.hex(0x666666))
            }
        }
    }

    private var nameLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: model.n)
                .stType(.sans(.bold, 13, lh: 1.3))
                .foregroundStyle(ST.Color.black)
            if let tag = model.tag {
                STTag(tag, style: model.tagStyle)
                    .stInlineMiddle(13, xHeight: Self.tagXHeight)
                    .padding(.leading, 13 * 0.224)
            }
            if let dir = model.dir {
                // 稿图 94：`${n} ${tg(tag)} ${dirTag(dir)}`，同样一个空格隔开。
                STDirTag(dir: dir)
                    .stInlineMiddle(13, xHeight: Self.tagXHeight)
                    .padding(.leading, 13 * 0.224)
            }
        }
    }
}

/// 放大显示的 320（题 619 A · T4）：名字和标签一行放得下 = 原来那一行；放不下 = 名字一行，标签下一行靠左（隔 2）。
struct KeeperSlipRowNameTight<Line: View>: View {
    let model: STReceiptRowModel
    @ViewBuilder var line: Line

    var body: some View {
        if model.tag == nil, model.dir == nil {
            line
        } else {
            ViewThatFits(in: .horizontal) {
                line
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: model.n)
                        .stType(.sans(.bold, 13, lh: 1.3))
                        .foregroundStyle(ST.Color.black)
                    STFlexWrap(spacing: 13 * 0.224, lineSpacing: 2) {
                        if let tag = model.tag { STTag(tag, style: model.tagStyle) }
                        if let dir = model.dir { STDirTag(dir: dir) }
                    }
                }
            }
        }
    }
}

/// 名字下面那行小字（mono 10 / 1.4）：一行放不下只在「 · 」后折（所有宽都接，`wideJudged: true`：402 及更宽系统折得合规 / 判不准留原视图）（W1：「·」留在上一行行尾、一段之内不断；没有「 · 」的整句末行不留孤字，
/// `STFoldText`：折得合规还是原来那个 `Text`；读屏标签 = 原句）。
struct KeeperSlipRowSub: View {
    let text: String

    private static let style = STType.mono(10, lh: 1.4)

    var body: some View {
        STFoldText(text, style: Self.style, avoidOrphan: !text.contains(" · "), naturalWrap: !text.contains(" · "),
                   wideJudged: true, original: STRich.plain(text).stType(Self.style))
    }
}

/// `.rc .t`（`.att` 版）：上 2px 黑虚线、margin-top 8、padding-top 7；TOTAL mono 11 粗字距 .1em；金额 Anton 22。
/// 有章的合计行（月结单）：章离金额、离左边的字至少 6、两枚章之间至少 2（设计 DA §3 M1，§4 #10 点名 81 中英会变；`KeeperSlipStampedTotal`）；没有章的不动。
struct KeeperSlipTotalRow: View {
    let total: KeeperSlipTotal
    let en: Bool

    var body: some View {
        line
            .padding(.top, 2 + 7)
            .overlay(alignment: .top) { STDashLine(color: ST.Color.hex(0x000000), width: 2) }
            .padding(.top, 8)
    }

    @ViewBuilder private var line: some View {
        if let stamp = total.stamp {
            KeeperSlipStampedTotal(total: total, stamp: stamp, en: en)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(verbatim: total.label)
                    .stType(.mono(11, bold: true, lh: 1.6, em: en ? 0.06 : 0.1))
                    .fixedSize()
                Spacer(minLength: 0)
                Text(verbatim: total.amount)
                    .stType(.display(22, lh: 1, em: (en ? 0.06 : 0.1) * 11 / 22))
                    .fixedSize()
            }
        }
    }
}

/// 月结单合计行里章的排法（M1，纯函数，单测钉）：章（连同它歪着的外框）离金额、离左边的字至少 6（`STStampFit.minGap`），两枚章之间至少 2；
/// 章的字距 .2em（原来）→ 放不下收到 .08em → 再把章整体缩到 0.85 → 还不行章挪到金额上面一行靠右（`KeeperSlipStampedTotal`）。
/// `.t .stamp.s2 { margin-left: -4px }`：第二枚的外框往前压进空当 4（原来的写法），空当的最少宽度里加回这 4。
enum KeeperSlipStampFit {
    static let size: CGFloat = 11
    /// `KeeperSlipStamp` 的内边距：左 10 + 右 8；上下各 6（3px 边画在框里面）。
    static let padX: CGFloat = 10 + 8
    static let padY: CGFloat = 6 + 6
    static let normalEm: CGFloat = 0.2
    static let angle1: Double = -8
    static let angle2: Double = 6
    /// 两枚章之间（外框）至少留的空。
    static let betweenGap: CGFloat = 2
    /// 第二枚往前压的 4（`margin-left: -4px`）。
    static let overlap2: CGFloat = 4

    /// 一枚章（不转、不缩）的宽 / 高：字宽（CoreText，含每个字后面的字距）+ 内边距。
    static func box(_ text: String, em: CGFloat, scale: CGFloat) -> CGSize {
        CGSize(width: (STMeasure.width(text, .sans(.black, size, lh: 1, em: em)) + padX) * scale, height: (size + padY) * scale)
    }

    struct Gaps: Equatable {
        /// 左边的字 → 第一枚章。
        var left: CGFloat
        /// 第一枚 → 第二枚（已把第二枚往前压的那 4 加回）；没有第二枚 = 0。
        var between: CGFloat
        /// 最后一枚章 → 金额。
        var right: CGFloat
        /// 两枚章并排时它们（外框）之间的空（章挪到金额上一行时用）。
        var side: CGFloat
        /// 章挪到金额上一行时，两行之间的竖距：4 + 歪出去的那一截。
        var stackGap: CGFloat
    }

    /// 一行里三处空当各自最少要多宽。
    static func gaps(stamp: String, stamp2: String?, em: CGFloat, scale: CGFloat) -> Gaps {
        let b1 = box(stamp, em: em, scale: scale)
        let o1 = STStampFit.overhang(width: b1.width, height: b1.height, degrees: angle1)
        let left = STStampFit.minGap + o1
        let v1 = verticalOverhang(b1, angle1)
        guard let stamp2 else { return Gaps(left: left, between: 0, right: left, side: 0, stackGap: 4 + v1) }
        let b2 = box(stamp2, em: em, scale: scale)
        let o2 = STStampFit.overhang(width: b2.width, height: b2.height, degrees: angle2)
        return Gaps(left: left, between: betweenGap + o1 + o2 + overlap2 * scale, right: STStampFit.minGap + o2,
                    side: betweenGap + o1 + o2, stackGap: 4 + max(v1, verticalOverhang(b2, angle2)))
    }

    /// 章转 `degrees` 度之后，外框上下两边各比不转时多出来的高。
    static func verticalOverhang(_ b: CGSize, _ degrees: Double) -> CGFloat {
        let t = abs(degrees) * .pi / 180
        return max(0, (b.width * CGFloat(sin(t)) + b.height * CGFloat(cos(t)) - b.height) / 2)
    }
}

/// 有章的合计行（左 TOTAL、章、右金额 Anton 22）。梯子（`ViewThatFits`，每一步都量「一行放不放得下」，放得下就停在这一步）：
/// ① 原样（字距 .2em）② 章里字距收到 .08em ③ 再把章整体缩到 0.85 ④ 还不行：章（两枚并排）挪到金额上面一行靠右（用 ③ 的样子）。
/// 空当的最少宽度见 `KeeperSlipStampFit.gaps`；一行里空得下 = 和原来的 `HStack` 同样排（`Spacer(minLength: 0)` 换成 `minLength: 空`，空够大时平分的位置不变；
/// 只有第二枚章离金额的 6 + 歪出去那一截是新添的：原来第二枚章紧贴金额，歪着的外框压在「£」上，现在它和后面的金额之间是固定的这一截，别的位置只跟着让开这一截）。
struct KeeperSlipStampedTotal: View {
    let total: KeeperSlipTotal
    let stamp: String
    let en: Bool

    private var labelType: STType { .mono(11, bold: true, lh: 1.6, em: en ? 0.06 : 0.1) }
    private var amountType: STType { .display(22, lh: 1, em: (en ? 0.06 : 0.1) * 11 / 22) }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(em: KeeperSlipStampFit.normalEm, scale: 1)
            row(em: STStampFit.tightEm, scale: 1)
            row(em: STStampFit.tightEm, scale: STStampFit.smallScale)
            stacked(em: STStampFit.tightEm, scale: STStampFit.smallScale)
        }
    }

    private func labelView() -> some View { Text(verbatim: total.label).stType(labelType).fixedSize() }
    private func amountView() -> some View { Text(verbatim: total.amount).stType(amountType).fixedSize() }

    @ViewBuilder private func stampView(_ text: String, s2: Bool, em: CGFloat, scale: CGFloat) -> some View {
        let angle = s2 ? KeeperSlipStampFit.angle2 : KeeperSlipStampFit.angle1
        if scale == 1 {
            KeeperSlipStamp(text: text, s2: s2, em: em).rotationEffect(.degrees(angle))
        } else {
            STScaledBox(scale: scale) {
                KeeperSlipStamp(text: text, s2: s2, em: em).scaleEffect(scale, anchor: .topLeading)
            }
            .rotationEffect(.degrees(angle))
        }
    }

    private func row(em: CGFloat, scale: CGFloat) -> some View {
        let g = KeeperSlipStampFit.gaps(stamp: stamp, stamp2: total.stamp2, em: em, scale: scale)
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            labelView()
            Spacer(minLength: g.left)
            stampView(stamp, s2: false, em: em, scale: scale)
            if let stamp2 = total.stamp2 {
                Spacer(minLength: g.between)
                // 第二枚仍紧贴金额（原来的排法），只是留出 6 + 歪出去的那一截；第一枚照旧在 TOTAL 与第二枚之间居中
                stampView(stamp2, s2: true, em: em, scale: scale)
                    .padding(.leading, -KeeperSlipStampFit.overlap2 * scale)
                    .padding(.trailing, g.right)
            } else {
                Spacer(minLength: g.right)
            }
            amountView()
        }
    }

    private func stacked(em: CGFloat, scale: CGFloat) -> some View {
        let g = KeeperSlipStampFit.gaps(stamp: stamp, stamp2: total.stamp2, em: em, scale: scale)
        return VStack(alignment: .trailing, spacing: g.stackGap) {
            HStack(alignment: .center, spacing: g.side) {
                stampView(stamp, s2: false, em: em, scale: scale)
                if let stamp2 = total.stamp2 {
                    stampView(stamp2, s2: true, em: em, scale: scale)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                labelView()
                Spacer(minLength: 0)
                amountView()
            }
        }
    }
}

/// `.rc.att .t .stamp`：3px 边、900 11px、字距 .2em、padding 3 5 3 7；第一枚 #6F8A00 线框（`stampCls: 'lime'`），第二枚荧光黄底（`.s2`）。
/// `em`：字距（默认 .2em = 原来）；月结单合计行放不下时收到 .08em（M1，`KeeperSlipStampFit`）。
struct KeeperSlipStamp: View {
    let text: String
    let s2: Bool
    var em: CGFloat = KeeperSlipStampFit.normalEm

    var body: some View {
        let edge = ST.Color.hex(0x6F8A00)
        Text(verbatim: text)
            .stType(.sans(.black, 11, lh: 1, em: em))
            .foregroundStyle(s2 ? ST.Color.hex(0x3A4A00) : edge)
            .fixedSize()
            .padding(EdgeInsets(top: 6, leading: 10, bottom: 6, trailing: 8))
            .background(s2 ? ST.Color.lime : Color.clear)
            .stBorder(3, edge)
    }
}

/// `.rc .meta`：mono 10/1.6 #555、margin-top 4、两头对齐。
struct KeeperSlipMeta: View {
    let left: String
    let right: String

    var body: some View {
        let t = STType.mono(10, lh: 1.6)
        STFlexRow(gap: 8) {
            STRich.plain(left).stType(t).stMinContentWidth(STMeasure.minContent(left, t))
            STRich.plain(right).stType(t).stMinContentWidth(STMeasure.minContent(right, t))
        }
        .foregroundStyle(ST.Color.hex(0x555555))
        .padding(.top, 4)
    }
}

// MARK: - 卡底

struct KeeperCardFoot: View {
    /// 左边（就地展开 / 收起）；nil = 空着。
    var left: String?
    var onLeft: () -> Void = {}
    /// 右边（要离开聊天的）；nil = 没有。
    var right: KeeperCardLink?
    /// 右边那颗点下去之前要做的事（趋势卡先放预填槽）。
    var beforeRight: () -> Void = {}

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme
    /// 放大显示的 320（题 619 A · 第 12 处）。
    @Environment(\.stTight) private var tight

    var body: some View {
        rows
            .frame(maxWidth: .infinity)
            .stDefaultMargin(top: 6)
    }

    /// 320 上两颗都在、一行放不下时上下两排；别的一律原来那一排。
    @ViewBuilder private var rows: some View {
        if tight, left != nil, right != nil {
            ViewThatFits(in: .horizontal) {
                row
                stacked
            }
        } else {
            row
        }
    }

    private var row: some View {
        HStack(spacing: 8) {
            if let left {
                leftButton(left)
                    .stTouchTarget()
            }
            Spacer(minLength: 0)
            if let right {
                rightButton(right)
                    .stTouchTarget()
            }
        }
    }

    /// 上下两排：展开靠左在上，要离开聊天的靠右在下，中间 8；两颗的触区朝外长，不叠。
    private var stacked: some View {
        VStack(spacing: KeeperCardFootStack.gap) {
            if let left {
                leftButton(left)
                    .contentShape(KeeperCardFootStack(upper: true))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let right {
                rightButton(right)
                    .contentShape(KeeperCardFootStack(upper: false))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private func leftButton(_ title: String) -> some View {
        Button(action: onLeft) { KeeperCardFootLabel(text: title, isRight: false, en: en, light: scheme == .light) }
            .buttonStyle(STPressStyle())
    }

    private func rightButton(_ link: KeeperCardLink) -> some View {
        Button {
            beforeRight()
            KeeperChatActions.shared.perform(link.target)
        } label: {
            KeeperCardFootLabel(text: link.title, isRight: true, en: en, light: scheme == .light)
        }
        .buttonStyle(STPressStyle())
    }
}

/// 上下两排的卡底小钮的触区（纯几何，单测钉）：高补到 44，朝中间最多长一半的缝（两颗不叠），余下的朝外长。
struct KeeperCardFootStack: Shape {
    static let gap: CGFloat = 8
    var upper: Bool

    func path(in r: CGRect) -> Path {
        let extra = max(0, 44 - r.height)
        let inward = min(extra / 2, Self.gap / 2)
        let outward = extra - inward
        let side = max(0, (44 - r.width) / 2)
        return Path(CGRect(x: r.minX - side, y: r.minY - (upper ? outward : inward),
                           width: r.width + side * 2, height: r.height + extra))
    }
}

struct KeeperCardFootLabel: View {
    let text: String
    let isRight: Bool
    let en: Bool
    let light: Bool

    var body: some View {
        let fill: Color = isRight ? ST.Color.black : (light ? ST.Color.pureWhite : ST.Color.panel)
        let edge: Color = isRight ? (light ? ST.Color.black : ST.Color.lime) : (light ? ST.Color.black : ST.Color.line)
        Text(verbatim: text)
            .stType(.sans(.black, 11, lh: 1, em: en ? 0.02 : 0.06))
            .foregroundStyle(isRight ? ST.Color.lime : ST.Color.ink)
            .lineLimit(1)
            .fixedSize()
            .padding(EdgeInsets(top: 10, leading: 12, bottom: 9, trailing: 12))     // 8 10 7 + 2px 边（border-box）
            .background(fill)
            .stBorder(2, edge)
    }
}

/// 卡底左边那颗的字（答案卡、某一天的卡共用）：收着时「展开 · 还有 N 张」/ 命中超过能摊开的「展开到 20 张」，摊开时「收起 · 只留 3 行」。
/// `listed` = 能摊开的行数（≤ 20），`total` = 一共命中几张。不到 4 行 ⇒ nil（没有可展开的）。
enum KeeperCardFold {
    /// 收着印前 3 行，摊开印全部（`all` 已经封顶 20 行：`KeeperAnswerCardModel.init` / `KeeperCardDataBuilder.day` 截的）。
    static func visible<T>(_ all: [T], expanded: Bool) -> [T] {
        expanded ? all : Array(all.prefix(KeeperAnswerCardModel.collapsedRows))
    }
}

enum KeeperCardFootCopy {
    static func left(listed: Int, total: Int, expanded: Bool, lang: String) -> String? {
        let keep = KeeperAnswerCardModel.collapsedRows
        guard listed > keep else { return nil }
        if expanded { return KeeperChatCopy.collapse(keep: keep, lang) }
        if total > listed { return KeeperChatCopy.expandTo(listed, lang) }
        return KeeperChatCopy.expandMore(listed - keep, lang)
    }
}

// MARK: - 卡后面那排贴纸

struct KeeperCardStickers: View {
    let chips: [KeeperChip]

    var body: some View {
        STFlexWrap(spacing: 8, lineSpacing: 8, alignment: .top) {
            ForEach(Array(chips.enumerated()), id: \.offset) { _, chip in
                Button { KeeperChatActions.shared.perform(chip.target) } label: {
                    STSticker(chip.title, lime: chip.lime)
                }
                .buttonStyle(STPressStyle())
                .stTouchTarget()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stDefaultMargin(top: 8)
    }
}
