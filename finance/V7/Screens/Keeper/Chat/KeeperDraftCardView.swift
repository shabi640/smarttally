//
//  KeeperDraftCardView.swift
//  finance · v7 AI 接口批 · 草稿卡（单元 A1；契约 docs/v7/ai/AI-CONTRACTS.md §3）
//
//  稿图 73 / 78 / 85 / 93（kit.js `draftCard`）：虚线边的纸；页眉「DRAFT · 草稿 / 还没付款」；小店招 + 大号金额（AA 下面一行小字
//  说这个数是什么）；商户、时间、备注（没写时灰字）、「以后都记到这家店」开关、贴纸；牵涉到别人的（AA、借出、借入）多一条方向条
//  （`STDebtFlow`，N5）；缺店时店招变虚线「哪家店？」+ 一排候选店贴纸、「付款」灰着。
//  三个钮：付款（荧光黄，最宽）/ 改一下（纸白）/ 算了（灰线）→ `KeeperChatActions.shared.approve / edit / decline(model.previewID)`。
//  `model.state != .pending` 时这一块收成 `model.outcome` 那一行（`KeeperStubRow`）；动效见 UI-SPEC §3.18「动效」。
//  ⛔ 视图不写库、不碰路由；卡上的字由 `KeeperDraftCardCopy` 从 `model.draft` 拼（同 07 掌柜带路页的口径）。
//  视图能改模型的只有两处（契约 §2.5）：点候选店改 `model.draft.shopID`、拨开关改 `model.learnRule`。
//
//  kit.css（照抄）：
//  .rc.draft { mask: none; border: 3px dashed --black; margin-top: 8px; padding: 8px 12px 12px }（底色 = .rc 的纸白，白天 #FFFFFF、无阴影）
//  .rc.draft .top { flex; center; space-between; margin: 6px 0 }   .top .amt { 400 38px/1 Anton }
//  .shopsign.sm { 900 14px（英文 15px / .06em，`html[lang=en] .shopsign` 更具体）; padding: 4px 10px 4px 5px; gap: 8px; border: 2px;
//                 background: --black; color: --lime; border-color: --black }（两种主题一样）  .ic 24×24、svg 15
//  .shopsign.sm.unk { 透明底; color: #888; border: 2px dashed #888 }  .unk .ic { background: #D6D4CC; color: #666 }
//  .rc.draft .top .amt { text-align: right }  .amt small { display: block; margin-top: 2px; font: 400 9px/1.2 mono; letter-spacing: .08em; color: #666 }
//  方向条 .debt 见 `STDebtFlow`（原来 AA 的灰底框 .rc.draft .aa 稿图 78 改版之后不用了）。
//  .rc.draft .picks { margin-top: 6px }  .pk { border: 2px; padding: 7px 10px 6px; 900 12px; #FFFFFF; 无影子 }
//  .note（卡下那行小字）{ margin-top: 12px; 400 10px/1.6 mono; --ink-3; .04em }
//  第六轮 R6B（稿图 197–199，UI-SPEC §3.25）——币种：这一张不是主币种时，大数底下靠右一行「码 + 名字」（`KeeperDraftCardCurrency`）：
//  .rc.draft .top .amt small.cur { flex; justify-content: flex-end; align-items: center; gap: 5px; margin-top: 4px; color: --black; letter-spacing: 0 }
//  .cur i { 700 9px/1 mono; normal; letter-spacing: .1em; background: --black; color: #F4F3EE; padding: 3px 4px 2px 5px }   ← 码（黑底小标）
//  .cur span { 900 12px/1 --font; letter-spacing: .04em }                                                                   ← 名字（黑字）
//  .cur + small { margin-top: 4px }                                                                                          ← AA 那行灰字排在它下面
//

import SwiftUI
import SwiftData

struct KeeperDraftCardView: View {
    let model: KeeperDraftCardModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let pending = model.state.isPending
        ZStack(alignment: .top) {
            if pending {
                KeeperDraftCardBody(model: model)
                    .transition(KeeperCardMotion.cardTransition)
            } else {
                KeeperCardCollapsed(outcome: model.outcome, state: model.state,
                                    title: KeeperDraftCardCopy.collapsedTitle(model.draft, lang: AppLanguage.current),
                                    appliedStamp: KeeperChatCopy.stampLogged(AppLanguage.current))
                    .transition(KeeperCardMotion.stubTransition)
            }
        }
        .animation(KeeperCardMotion.collapse(reduceMotion: reduceMotion), value: model.state)
        .onChange(of: model.state) { old, new in KeeperCardMotion.feedback(from: old, to: new) }
        .stDefaultMargin(top: pending ? 8 : 7)
    }
}

/// 摆着的那张卡 + 卡下那行小字。
struct KeeperDraftCardBody: View {
    let model: KeeperDraftCardModel

    @Environment(\.modelContext) private var context
    /// 在一步几张卡里（R6C）：每张自己这行小字不印，只在这一步最后一张底下印一句（`KeeperStepNote`）。
    @Environment(\.keeperCardInStep) private var inStep

    var body: some View {
        let face = KeeperDraftCardCopy.face(model: model, context: context, now: StreetClock.now(), lang: AppLanguage.current)
        VStack(alignment: .leading, spacing: 0) {
            KeeperDraftCardPaper(model: model, face: face)
            if let note = face.note, !inStep {
                Text(verbatim: note)
                    .stType(.mono(10, lh: 1.6, em: 0.04))
                    .foregroundStyle(ST.Color.ink3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 12)
            }
        }
    }
}

/// 虚线边的那张纸。
struct KeeperDraftCardPaper: View {
    let model: KeeperDraftCardModel
    let face: KeeperDraftCardFace

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            KeeperDraftCardHead(left: face.headLeft, right: face.headRight)
            KeeperDraftCardTop(name: face.signName, icon: face.signIcon, amount: face.amount, cap: face.amountCap,
                               currency: face.currency)
            KeeperDraftCardLines(model: model, lines: face.lines)
            if let debt = face.debt {
                STDebtFlow(dir: debt.dir, from: debt.from, to: debt.to, amount: debt.amount, cap: debt.cap, bold: debt.bold,
                           lang: AppLanguage.current)
            }
            if !face.candidates.isEmpty {
                KeeperDraftCardCandidates(model: model, items: face.candidates)
            }
            KeeperCardButtons(items: buttons)
        }
        .padding(EdgeInsets(top: 8 + 3, leading: 12 + 3, bottom: 12 + 3, trailing: 12 + 3))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(scheme == .light ? ST.Color.pureWhite : ST.Color.white)
        .stDashedBorder(3, ST.Color.black)
    }

    private var buttons: [KeeperCardButtonSpec] {
        let lang = AppLanguage.current
        let id = model.previewID
        return [
            KeeperCardButtonSpec(face.payTitle, icon: face.payIcon, style: face.canPay ? .lime : .dim) {
                KeeperChatActions.shared.approve(id)
            },
            KeeperCardButtonSpec(KeeperChatCopy.edit(lang), style: .paper) { KeeperChatActions.shared.edit(id) },
            KeeperCardButtonSpec(KeeperChatCopy.cancel(lang), style: .ghost) { KeeperChatActions.shared.decline(id) },
        ]
    }
}

/// 草稿卡的页眉（`.rc .h` + `.rc.draft .h`，kit.css 193 / 832 / 889）：flex、两头对齐、中间没有 gap；mono 11 粗、字距 .12em（英文 .06）、
/// 大写、#666，没有底下那条虚线。第四轮 W12 跟进：原来借确认小票的 `KeeperPaperHead`（HStack spacing 8 在 Spacer 两边各算一次、右边整句
/// fixedSize），英文进账那句「INCOME · NOT SPENDING · NOT POWER」（几种草稿里最长）一来，左边只剩约 34pt，把「DRAFT」挤成「DRA…」。
/// 现在：「DRAFT」任何时候不截断；两头中间至少 8pt；放不下时由右边那串让 —— 先把它的字距收到 0，再不行换成上下两行（都靠左：第一行「DRAFT」，
/// 第二行右边那串，字距 0、只在「 · 」处折，一行放得下就一行；不再截尾，SE / 393 英文进账那句不会被截成「NOT POW…」）。
/// 放得下的时候（中文、开销 / 还款的草稿、402pt 宽的英文进账）和原来逐像素同一个位置：左边贴左、右边贴右。
struct KeeperDraftCardHead: View {
    let left: String
    let right: String

    @Environment(\.stEnglish) private var en

    var body: some View {
        ViewThatFits(in: .horizontal) {
            KeeperDraftCardHeadLine(left: left, right: right, rightTracking: nil)
            KeeperDraftCardHeadLine(left: left, right: right, rightTracking: 0)
            stacked
        }
        .stType(.mono(11, bold: true, lh: 1.6, em: en ? 0.06 : 0.12, upper: true))
        .foregroundStyle(ST.Color.hex(0x666666))
    }
}

/// 页眉的第三种排法：上下两行、都靠左。
extension KeeperDraftCardHead {
    /// 右边那串的字样（字距 0，和第二种排法同一个宽；折行件要显式字样）。
    static let stackedRightType = STType.mono(11, bold: true, lh: 1.6, em: 0, upper: true)

    @ViewBuilder var stacked: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: left).lineLimit(1).fixedSize()
            STFoldText(right, style: Self.stackedRightType, original: Text(verbatim: right).tracking(0).fixedSize())
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// 页眉的一种排法：左边整句、至少 8pt、右边（可收字距）。
struct KeeperDraftCardHeadLine: View {
    let left: String
    let right: String
    /// nil = 跟外面（`.stType` 的字距）；0 = 收紧。
    let rightTracking: CGFloat?

    var body: some View {
        HStack(spacing: 0) {
            Text(verbatim: left).lineLimit(1).fixedSize()
            Spacer(minLength: 8)
            rightText.lineLimit(1).fixedSize()
        }
    }

    private var rightText: Text {
        guard let rightTracking else { return Text(verbatim: right) }
        return Text(verbatim: right).tracking(rightTracking)
    }
}

/// 店招（小号）+ 大号金额（+ 币种那一行、+ 下面那行小字）。
struct KeeperDraftCardTop: View {
    let name: String?
    let icon: String
    let amount: String
    var cap: String? = nil
    var currency: KeeperDraftCardFace.CurrencyTag? = nil

    /// 大号金额的字号：38（原来的）；店招 + 8 + 金额一行放不下（位数多，宽一）就一档一档缩（每档 2，最小 16），不撑宽整张卡、不切数字。
    static let fullSize: CGFloat = 38
    /// 38 号那一档判「放得下」时多给的宽（点）：金额那段字的理想宽比看得见的字多出一截（左右字边距），英镑 SE 上差 1.5 点（85 英文：理想宽 267.5、一栏 266），
    /// 原来的排法就是让它溢出栏、看不见（离卡边还有 13 点）；`ViewThatFits` 严格比大小会把它判成放不下、白缩一号。这一档的排法本身不动（和原来逐像素同一个位置）。
    static let fullSizeSlack: CGFloat = 4
    static let shrunkSizes: [CGFloat] = stride(from: 36, through: 16, by: -2).map { (v: Int) -> CGFloat in CGFloat(v) }

    /// 放不下时往下试的几档：能折的先折（原字号）、再每档缩（折着缩）；不能折的就只缩（和原来一样）。
    struct Step: Hashable { var size: CGFloat; var fold: Bool }
    static func steps(canFold: Bool) -> [Step] {
        (canFold ? [Step(size: fullSize, fold: true)] : []) + shrunkSizes.map { Step(size: $0, fold: canFold) }
    }

    private func line(_ size: CGFloat, fold: Bool) -> some View {
        HStack(alignment: .center, spacing: 8) {
            KeeperDraftCardSign(name: name, icon: icon)
            Spacer(minLength: 0)
            KeeperDraftCardAmount(amount: amount, cap: cap, currency: currency, size: size, foldCap: fold)
        }
        .padding(.vertical, 6)
    }

    /// 金额底下那行小字有「 · 」才能折成两行（宽二：位数多时「my share · total VND 3,360,000」一行比金额还宽，先折再缩）。
    private var canFold: Bool { cap?.contains(" · ") == true }

    /// 最后的退路（宽三）：店招 + 金额一行连最小一档（16 号）都放不下（金额底下的币种那一行「GBP British pound」比金额宽，SE 上店招「Which shop?」加上它就超一栏：
    /// 越南盾 / 韩元套的 85 英文，草稿是英镑、主币种不是，卡比聊天栏宽出 15 点）= 店招在上、金额块在下靠右，字号回到 38 起、一档档缩。
    private func stacked(_ size: CGFloat, fold: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            KeeperDraftCardSign(name: name, icon: icon)
            KeeperDraftCardAmount(amount: amount, cap: cap, currency: currency, size: size, foldCap: fold)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.vertical, 6)
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            KeeperDraftCardIdealSlack(slack: Self.fullSizeSlack).callAsFunction { line(Self.fullSize, fold: false) }
            ForEach(Self.steps(canFold: canFold), id: \.self) { (step: Step) in
                line(step.size, fold: step.fold)
            }
            stacked(Self.fullSize, fold: false)
            // 两个 ForEach 用不同种类的 id（Step / 序号）：同一个 `ViewThatFits` 里 id 撞了会在 SizeFittingState.applyChildren 里崩（实拍 85 英 SE 越南盾）
            ForEach(Array(Self.steps(canFold: canFold).enumerated()), id: \.offset) { (i: Int, step: Step) in
                stacked(step.size, fold: step.fold)
            }
        }
    }
}

/// 大号金额；不是主币种时底下一行币种（`KeeperDraftCardCurrency`）；AA 的一行小字（「我付的 · 一共」「我的那份 · 一共 £96」）排在最下面，靠右。
struct KeeperDraftCardAmount: View {
    let amount: String
    let cap: String?
    var currency: KeeperDraftCardFace.CurrencyTag? = nil
    /// 大号金额的字号（原来 38；位数多放不下时 `KeeperDraftCardTop` 一档一档往下试）。
    var size: CGFloat = KeeperDraftCardTop.fullSize
    /// 小字在「 · 」后折成两行、靠右（「·」留在上一行行尾）；读屏仍念原句。
    var foldCap: Bool = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(verbatim: amount)
                .stType(.display(size, lh: 1))
                .foregroundStyle(ST.Color.black)
                .fixedSize()
            if let currency {
                KeeperDraftCardCurrency(tag: currency)
            }
            if let cap {
                if foldCap {
                    Text(verbatim: cap.replacingOccurrences(of: " · ", with: " ·\n"))
                        .stType(.mono(9, lh: 1.2, em: 0.08))
                        .foregroundStyle(ST.Color.hex(0x666666))
                        .multilineTextAlignment(.trailing)
                        .fixedSize()
                        .accessibilityLabel(Text(verbatim: cap))
                        .padding(.top, currency == nil ? 2 : 4)
                } else {
                    Text(verbatim: cap)
                        .stType(.mono(9, lh: 1.2, em: 0.08))
                        .foregroundStyle(ST.Color.hex(0x666666))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.top, currency == nil ? 2 : 4)       // `.cur + small { margin-top: 4px }`
                }
            }
        }
    }
}

/// 大数底下的币种（第六轮 R6B，`.rc.draft .top .amt small.cur`）：一颗黑底小标印码，后面黑字印名字；名字是空的（查不到、退成了码）就只印码。
/// 读屏念「CNY 人民币」整句（两段分开念会把码拆成字母）。
struct KeeperDraftCardCurrency: View {
    let tag: KeeperDraftCardFace.CurrencyTag

    var body: some View {
        HStack(alignment: .center, spacing: 5) {
            KeeperDraftCardCurrencyCode(code: tag.code)
            if !tag.name.isEmpty {
                Text(verbatim: tag.name)
                    .stType(.sans(.black, 12, lh: 1, em: 0.04))
                    .foregroundStyle(ST.Color.black)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.top, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: tag.name.isEmpty ? tag.code : "\(tag.code) \(tag.name)"))
    }
}

/// 币种的码：黑底小标（`.cur i`：mono 9 粗、字距 .1em、#F4F3EE，内边距 3 4 2 5）。
struct KeeperDraftCardCurrencyCode: View {
    let code: String

    var body: some View {
        Text(verbatim: code)
            .stType(.mono(9, bold: true, lh: 1, em: 0.1))
            .foregroundStyle(ST.Color.white)
            .padding(EdgeInsets(top: 3, leading: 5, bottom: 2, trailing: 4))
            .background(ST.Color.black)
    }
}

/// `.shopsign.sm`：黑底荧光黄（两种主题一样）；缺店 = 虚线灰框「哪家店？」。
struct KeeperDraftCardSign: View {
    let name: String?
    let icon: String

    @Environment(\.stEnglish) private var en

    var body: some View {
        let unknown = name == nil
        let grey = ST.Color.hex(0x888888)
        HStack(alignment: .center, spacing: 8) {
            STIcon(unknown ? "unfiled" : icon, size: 15, strokeWidth: 2.4)
                .foregroundStyle(unknown ? ST.Color.hex(0x666666) : ST.Color.black)
                .frame(width: 24, height: 24)
                .background(unknown ? ST.Color.hex(0xD6D4CC) : ST.Color.lime)
            Text(verbatim: name ?? KeeperChatCopy.whichShop(AppLanguage.current))
                .stType(.sans(.black, en ? 15 : 14, lh: 1, em: en ? 0.06 : 0.12))
                .foregroundStyle(unknown ? grey : ST.Color.lime)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(EdgeInsets(top: 6, leading: 7, bottom: 6, trailing: 12))     // 4 10 4 5 + 2px 边
        .background(unknown ? Color.clear : ST.Color.black)
        .modifier(KeeperDraftCardSignBorder(unknown: unknown))
    }
}

struct KeeperDraftCardSignBorder: ViewModifier {
    let unknown: Bool
    func body(content: Content) -> some View {
        if unknown {
            content.stDashedBorder(2, ST.Color.hex(0x888888))
        } else {
            content.stBorder(2, ST.Color.black)
        }
    }
}

/// 几行（商户 / 时间 / 备注 / 以后〔开关〕/ 对方 / 贴纸）。
struct KeeperDraftCardLines: View {
    let model: KeeperDraftCardModel
    let lines: [KeeperDraftCardFace.Line]

    var body: some View {
        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
            if line.learn {
                KeeperCardKV(label: line.label, value: line.value, switchOn: model.learnRule ?? false) {
                    model.learnRule = !(model.learnRule ?? false)
                }
            } else {
                KeeperCardKV(label: line.label, value: line.value, placeholder: line.placeholder)
            }
        }
    }
}

/// 缺店时的候选店（`.rc.draft .picks`）：点一颗 = 选这家（改 `model.draft.shopID`）；选中的那颗荧光黄。
struct KeeperDraftCardCandidates: View {
    let model: KeeperDraftCardModel
    let items: [KeeperDraftCardFace.Candidate]

    var body: some View {
        // `.picks { display: flex; flex-wrap: wrap; gap: 8px }`：一行放不下就换到下一行（行间也是 8）。
        STWrap(spacing: 8, lineSpacing: 8) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                Button {
                    model.draft.shopID = item.id
                } label: {
                    Text(verbatim: item.name)
                        .stType(.sans(.black, 12, lh: 1))
                        .foregroundStyle(ST.Color.black)
                        .fixedSize()
                        .padding(EdgeInsets(top: 9, leading: 12, bottom: 8, trailing: 12))   // 7 10 6 + 2px 边
                        .background(item.selected ? ST.Color.lime : ST.Color.pureWhite)
                        .stBorder(2, ST.Color.black)
                }
                .buttonStyle(STPressStyle())
                .stTouchTarget()
                .accessibilityAddTraits(item.selected ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 6)
    }
}


/// 只在「问理想宽」时（`ViewThatFits` 判这一档放不放得下）把宽少报 `slack`；真摆的时候和里面的视图一模一样（大小、位置都不变）。
struct KeeperDraftCardIdealSlack: Layout {
    var slack: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let sub = subviews.first else { return .zero }
        let s = sub.sizeThatFits(proposal)
        guard let w = proposal.width, w.isFinite else { return CGSize(width: max(0, s.width - slack), height: s.height) }
        return s
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}
