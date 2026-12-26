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
            HStack(spacing: 8) {
                Text(verbatim: head).lineLimit(1)
                Spacer(minLength: 0)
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

    var body: some View {
        let m = model
        let grey = ST.Color.hex(0x999999)
        HStack(alignment: .center, spacing: 8) {
            Text(verbatim: m.tm)
                .stType(.mono(10, lh: 1.3, em: 0.02))
                .foregroundStyle(ST.Color.hex(0x666666))
                .frame(width: 40, alignment: .leading)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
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
            if let s = model.s {
                Text(verbatim: s)
                    .stType(.mono(10, lh: 1.4))
                    .foregroundStyle(ST.Color.hex(0x666666))
            }
        }
    }
}

/// `.rc .t`（`.att` 版）：上 2px 黑虚线、margin-top 8、padding-top 7；TOTAL mono 11 粗字距 .1em；金额 Anton 22。
struct KeeperSlipTotalRow: View {
    let total: KeeperSlipTotal
    let en: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: total.label)
                .stType(.mono(11, bold: true, lh: 1.6, em: en ? 0.06 : 0.1))
                .fixedSize()
            Spacer(minLength: 0)
            if let stamp = total.stamp {
                KeeperSlipStamp(text: stamp, s2: false).rotationEffect(.degrees(-8))
                Spacer(minLength: 0)
            }
            if let stamp2 = total.stamp2 {
                KeeperSlipStamp(text: stamp2, s2: true).rotationEffect(.degrees(6)).padding(.leading, -4)
            }
            Text(verbatim: total.amount)
                .stType(.display(22, lh: 1, em: (en ? 0.06 : 0.1) * 11 / 22))
                .fixedSize()
        }
        .padding(.top, 2 + 7)
        .overlay(alignment: .top) { STDashLine(color: ST.Color.hex(0x000000), width: 2) }
        .padding(.top, 8)
    }
}

/// `.rc.att .t .stamp`：3px 边、900 11px、字距 .2em、padding 3 5 3 7；第一枚 #6F8A00 线框（`stampCls: 'lime'`），第二枚荧光黄底（`.s2`）。
struct KeeperSlipStamp: View {
    let text: String
    let s2: Bool

    var body: some View {
        let edge = ST.Color.hex(0x6F8A00)
        Text(verbatim: text)
            .stType(.sans(.black, 11, lh: 1, em: 0.2))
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

    var body: some View {
        HStack(spacing: 8) {
            if let left {
                Button(action: onLeft) { KeeperCardFootLabel(text: left, isRight: false, en: en, light: scheme == .light) }
                    .buttonStyle(STPressStyle())
                    .stTouchTarget()
            }
            Spacer(minLength: 0)
            if let right {
                Button {
                    beforeRight()
                    KeeperChatActions.shared.perform(right.target)
                } label: {
                    KeeperCardFootLabel(text: right.title, isRight: true, en: en, light: scheme == .light)
                }
                .buttonStyle(STPressStyle())
                .stTouchTarget()
            }
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 6)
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
