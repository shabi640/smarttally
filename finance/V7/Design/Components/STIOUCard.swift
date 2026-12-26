//
//  STIOUCard.swift —— kit.js `iouCard({ who, amt, what, no })` / kit.css `.iou`（37 欠条图：催一下就分享这张）
//
//  .iou { margin-top: 12px; background: #FFFFFF; color: var(--black); border: 3px solid var(--black); padding: 10px 14px 12px;
//         box-shadow: 5px 5px 0 var(--lime) }
//  .iou .h { display: flex; justify-content: space-between; font: 700 9px/1 var(--font-mono); letter-spacing: .2em; color: #666 }
//  .iou .big { font: 400 40px/1 var(--font-disp); margin-top: 8px }
//  .iou .w { font: 500 13px/1.4 var(--font); margin-top: 4px }   .iou .w b { font-weight: 900 }
//  .iou .s { font: 400 10px/1.5 var(--font-mono); color: #666; margin-top: 2px }
//  .iou .f { display: flex; justify-content: space-between; border-top: 2px dashed #000; margin-top: 10px; padding-top: 8px;
//            font: 700 9px/1 var(--font-mono); letter-spacing: .1em }
//  没有白天覆盖：纸白（#FFFFFF）+ 荧光黄阴影两种主题都一样（它是「纸」）。
//  kit.js 里的固定字：`IOU · 欠条` / `<b>who</b> 欠 <b>我</b>` / `SMART TALLY · 街区` / `还了点这儿 ›`
//  英文（i18n-en）："IOUs" / "<b>who</b> owes <b>me</b>" / "SMART TALLY · STREET" / "Paid? Tap here ›"。
//
//  分享：`renderImage()` 用 ImageRenderer 渲成图（带上右下 5 的阴影）。
//  方向（D2，U8 提的）：稿图只有「X 欠 我」（`.theyOweMe`）；「我欠别人」（`.iOweThem`）照同一句式反过来：「<b>我</b> 欠 <b>X</b>」/
//  「<b>I</b> owe <b>X</b>」（英文主语 I、动词 owe，词典没有这一句，按 owes me 那句的语法补）。
//  N3（稿图 96 `iouCard({ dir: 'owe', foot })`，设计分支 c50a46f3）：`.iOweThem` 再加左边 8 的黑边、黑影子（kit.css `.iou.owe`），
//  右下那格用 `foot`（96「自己记着 · 不催」/ "for my own record"；i18n-en-5 `iouowe::我/欠` = "I" / "owe"，与上面补的那句一致）。
//

import SwiftUI

struct STIOUCard: View {
    static let whatStyle = STType.mono(10, lh: 1.5)
    /// 谁欠谁。
    enum Direction: Hashable, Sendable {
        /// 「X 欠 我」（稿图 37）
        case theyOweMe
        /// 「我 欠 X」
        case iOweThem
    }

    let who: String
    let amount: String
    let what: String
    let no: String
    var direction: Direction = .theyOweMe
    /// 右下那一格（kit.js `foot`）：nil = 默认「还了点这儿 ›」（37）；96 我欠别人的写「自己记着 · 不催」。
    var foot: String? = nil

    @Environment(\.stEnglish) private var en

    init(who: String, amount: String, what: String, no: String, direction: Direction = .theyOweMe, foot: String? = nil) {
        self.who = who; self.amount = amount; self.what = what; self.no = no; self.direction = direction; self.foot = foot
    }

    /// kit.css `.iou.owe { box-shadow: 5px 5px 0 var(--black); border-left-width: 8px }`（96）：左边加粗、黑影子。
    private var owe: Bool { direction == .iOweThem }

    var body: some View {
        let gray = ST.Color.hex(0x666666)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text(verbatim: ST.t("IOU · 欠条", "IOUs", en)).fixedSize()
                Spacer(minLength: 8)
                Text(verbatim: no).fixedSize()
            }
            .stType(.mono(9, bold: true, lh: 1, em: 0.2))
            .foregroundStyle(gray)
            Text(verbatim: amount)
                .stType(.display(40, lh: 1))
                .padding(.top, 8)
            Text(whoLine)
                .stType(.sans(.medium, 13, lh: 1.4))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            whatLine(gray)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
            HStack(spacing: 0) {
                Text(verbatim: ST.t("SMART TALLY · 街区", "SMART TALLY · STREET", en)).fixedSize()
                Spacer(minLength: 8)
                Text(verbatim: foot ?? ST.t("还了点这儿 ›", "Paid? Tap here ›", en)).fixedSize()
            }
            .stType(.mono(9, bold: true, lh: 1, em: 0.1))
            .padding(.top, 2 + 8)
            .overlay(alignment: .top) { STDashLine(color: ST.Color.hex(0x000000), width: 2) }
            .padding(.top, 10)
        }
        .foregroundStyle(ST.Color.black)
        .padding(EdgeInsets(top: 10 + 3, leading: 14 + (owe ? 8 : 3), bottom: 12 + 3, trailing: 14 + 3))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ST.Color.pureWhite)
        .stBorder(3, ST.Color.black)
        .overlay(alignment: .leading) { Rectangle().fill(ST.Color.black).frame(width: owe ? 8 : 0) }
        .stHardShadow(owe ? ST.Color.black : ST.Color.lime, 5)
        .stDefaultMargin(top: 12)
    }

    /// 小字（「借的 £500 · 还了 £200 · 还剩 £300」）。带「三字码 + 数」（`VND 17,500,000`）的才走折行件，免得在币种码和数中间断
    /// （「… · VND」/「10,500,000 left」，宽三，96 英 402 越南盾）；英镑 / 日元 / 韩元没有三字码，一律还是原来那个 `Text`，一个像素不变。
    @ViewBuilder private func whatLine(_ gray: Color) -> some View {
        if STFold.atoms(what).contains(where: \.gluesNumber) {
            STFoldText(what, style: Self.whatStyle, wideJudged: true, original: Text(verbatim: what).stType(Self.whatStyle))
                .foregroundStyle(gray)
        } else {
            Text(verbatim: what)
                .stType(Self.whatStyle)
                .foregroundStyle(gray)
        }
    }

    /// `<b>who</b> 欠 <b>我</b>`（反过来 `<b>我</b> 欠 <b>who</b>`）：两头 900，中间 500（AttributedString，不走本地化查表）。
    private var whoLine: AttributedString {
        let heavy = STType.sans(.black, 13).font
        var name = AttributedString(who)
        name.font = heavy
        switch direction {
        case .theyOweMe:
            var me = AttributedString(ST.t("我", "me", en))
            me.font = heavy
            return name + AttributedString(ST.t(" 欠 ", " owes ", en)) + me
        case .iOweThem:
            var me = AttributedString(ST.t("我", "I", en))
            me.font = heavy
            return me + AttributedString(ST.t(" 欠 ", " owe ", en)) + name
        }
    }
}

extension STIOUCard {
    /// 渲成分享用的图：宽 `width`、带右下 5 的荧光黄阴影；scale 默认 3。
    @MainActor
    func renderImage(width: CGFloat = 370, scale: CGFloat = 3, colorScheme: ColorScheme = .light) -> CGImage? {
        let r = ImageRenderer(content:
            self.frame(width: width)
                .padding(.trailing, 5)
                .padding(.bottom, 5)
                .environment(\.colorScheme, colorScheme)
        )
        r.scale = scale
        return r.cgImage
    }
}
