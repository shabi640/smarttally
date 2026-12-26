//
//  STDebtFlow.swift —— kit.js `debt({ dir, from, to, amt, cap })` / `dirTag(dir)`，kit.css「方向：谁欠谁」那一节（N5）
//
//  方向条（稿图 78 / 93，UI-SPEC §3.18「方向条」、§6「方向条 `debt` / 方向标」）：
//  .debt { margin-top: 6px; background: #F1EFE8; border: 2px solid #0C0C0E; padding: 8px 8px 6px }  .debt.owe { border-left-width: 6px }
//  .flow { flex; align-items: center; gap: 6px }  .names { flex; gap: 3px }
//  .who { border: 2px solid #0C0C0E; background: #FFFFFF; padding: 3px 6px 2px; font: 900 12px/1.2; nowrap }  .who.me { background: --lime }
//  .arr { flex: 1; min-width: 48px; height: 2px; background: #0C0C0E; margin-right: 6px }
//  .arr::after { right: -6px; top: -5px; 6px 的三角（左边框那一条是黑的）}
//  .arr i { 居中压在线上; background: #F1EFE8; padding: 0 4px; font: 700 10px/1.5 mono; nowrap }
//  .cap { margin-top: 6px; font: 500 11px/1.5 }  .cap b { 900 }  .cap .tg { margin-right: 2px }
//  英文：.who { 11px; padding: 3px 5px 2px }  .cap { 10.5px }
//  方向标（`dirTag`）：「我欠」= .tg.iowe { #0C0C0E 底、荧光黄字 }；「欠我」= .tg.oweme { 荧光黄底、#0C0C0E 字 }（英文 I OWE / OWED TO ME，UI-SPEC §12）。
//  箭头永远从欠钱的人指向被欠的人；方向靠箭头和字，不靠颜色（两个方向的框只差左边那道粗细）。
//  方向标要夹在一句会折行的字里（方向条第二行、回执卡标题）：SwiftUI 的 Text 里放不进 View，
//  这里把那颗标用 ImageRenderer 渲成图、再 `Text(Image)` 接进句子（`STDirTag.inline`），折行、划线照常。
//

import SwiftUI
import UIKit

/// 谁欠谁。
enum STDebtDirection: Hashable, Sendable {
    /// 我欠别人（借入、别人付的 AA）。
    case iOwe
    /// 别人欠我（借出、我付的 AA）。
    case owedToMe

    /// 方向标上的字：「我欠」/「欠我」（英文 I OWE / OWED TO ME）。
    func word(_ lang: String) -> String {
        switch self {
        case .iOwe: return L("我欠", "I OWE", lang)
        case .owedToMe: return L("欠我", "OWED TO ME", lang)
        }
    }

    var tagStyle: STTag.Style { self == .iOwe ? .tax : .lime }
}

/// 方向标：一颗能单独用的小标（回执卡标题、答案卡的行、方向条第二行开头）。
struct STDirTag: View {
    let dir: STDebtDirection
    var lang: String = AppLanguage.current

    var body: some View {
        STTag(dir.word(lang), style: dir.tagStyle)
    }
}

extension STDirTag {
    /// 夹在一句字里的标落在哪儿。
    enum Placement {
        /// `vertical-align: middle`：标的中线落在基线上半个 x 高（Noto 约 0.543em；方向条第二行）。
        case middle(fontSize: CGFloat)
        /// `vertical-align: Npx`：标自己的基线比这一行的基线高 N（回执卡标题 `.stub .tt .tg { vertical-align: 1px }`）。
        case raised(CGFloat)
    }

    /// 标里那行字的基线在标底边之上多少：下内边距 3 + 等宽 10 号字在 1 倍行高里的下沉（约 2，规格作者没给，按字形估）。
    static let innerBaseline: CGFloat = 3 + 2

    /// 夹进一句字里的那颗标（`Text(Image)`）。渲好的图按（方向 × 语言 × 屏幕倍数）存着，不在每次画的时候重渲。
    @MainActor
    static func inline(_ dir: STDebtDirection, lang: String, english: Bool, scale: CGFloat, placement: Placement) -> Text {
        let word = dir.word(lang)
        guard let image = image(dir, lang: lang, english: english, scale: scale) else { return Text(verbatim: word) }
        let offset: CGFloat
        switch placement {
        case .middle(let size): offset = size * 0.543 / 2 - image.size.height / 2
        case .raised(let n): offset = n - innerBaseline
        }
        return Text(Image(uiImage: image)).baselineOffset(offset).accessibilityLabel(Text(verbatim: word))
    }

    @MainActor private static var cache: [String: UIImage] = [:]

    @MainActor
    static func image(_ dir: STDebtDirection, lang: String, english: Bool, scale: CGFloat) -> UIImage? {
        let key = "\(dir)|\(lang)|\(english)|\(scale)"
        if let hit = cache[key] { return hit }
        let renderer = ImageRenderer(content: STDirTag(dir: dir, lang: lang).environment(\.stEnglish, english))
        renderer.scale = scale
        guard let image = renderer.uiImage else { return nil }
        cache[key] = image
        return image
    }
}

/// 方向条上的一块名牌（「我」是荧光黄）。
struct STDebtName: Hashable, Sendable {
    var text: String
    var me: Bool

    init(_ text: String, me: Bool = false) {
        self.text = text
        self.me = me
    }
}

/// 方向条：浅灰框两行（名牌 ——金额——▶ 名牌 / 方向标 + 一句）。
struct STDebtFlow: View {
    let dir: STDebtDirection
    /// 欠钱的人（箭头的起点，一人一块）。
    let from: [STDebtName]
    /// 被欠的人（箭头指向）。
    let to: STDebtName
    /// 压在线上的金额（「每人 £24」「£500」）。
    let amount: String
    /// 第二行那一句（方向标后面）与要加粗的段。
    let cap: String
    var bold: [String] = []
    var lang: String = AppLanguage.current

    @Environment(\.stEnglish) private var en

    static let paper = ST.Color.hex(0xF1EFE8)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            STDebtFlowLine(from: from, to: to, amount: amount)
            STDebtCap(dir: dir, cap: cap, bold: bold, lang: lang)
                .padding(.top, 6)
        }
        .foregroundStyle(ST.Color.black)
        .padding(EdgeInsets(top: 8 + 2, leading: 8 + (dir == .iOwe ? 6 : 2), bottom: 6 + 2, trailing: 8 + 2))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Self.paper)
        .overlay(alignment: .leading) { STDebtFlowEdge(thick: dir == .iOwe) }
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
    }
}

/// 外框：2px 黑边；「我欠」左边那道 6px。
struct STDebtFlowEdge: View {
    let thick: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            Rectangle().strokeBorder(ST.Color.black, lineWidth: 2)
            if thick { ST.Color.black.frame(width: 6) }
        }
    }
}

/// 第一行：名牌 ——金额——▶ 名牌。
struct STDebtFlowLine: View {
    let from: [STDebtName]
    let to: STDebtName
    let amount: String

    @Environment(\.stTight) private var tight

    var body: some View {
        if tight {
            STDebtFlowTightLine(from: from, to: to, amount: amount)
        } else {
            STDebtFlowOneLine(from: from, to: to, amount: amount)
        }
    }
}

/// 原来那一行：名牌一排、箭头、被欠的人。
struct STDebtFlowOneLine: View {
    let from: [STDebtName]
    let to: STDebtName
    let amount: String

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            HStack(spacing: 3) {
                ForEach(Array(from.enumerated()), id: \.offset) { _, name in STDebtPlate(name: name) }
            }
            STDebtArrow(amount: amount)
            STDebtPlate(name: to)
        }
    }
}

/// 放大显示的 320（题 619 A · 第 4 处，T6）：一行放得下 = 原来那一行；放不下拆两行 ——
/// 第一行欠钱的人（一行放不下继续换行，行距 4），第二行「每人 £24 ▸ 我」占满整宽、箭头线自己拉长。
struct STDebtFlowTightLine: View {
    let from: [STDebtName]
    let to: STDebtName
    let amount: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            STDebtFlowOneLine(from: from, to: to, amount: amount)
            VStack(alignment: .leading, spacing: 4) {
                STFlexWrap(spacing: 3, lineSpacing: 4, alignment: .top) {
                    ForEach(Array(from.enumerated()), id: \.offset) { _, name in STDebtPlate(name: name) }
                }
                HStack(alignment: .center, spacing: 6) {
                    STDebtArrow(amount: amount)
                    STDebtPlate(name: to)
                }
            }
        }
    }
}

/// `.who`：白底黑边名牌，「我」荧光黄底。
struct STDebtPlate: View {
    let name: STDebtName

    @Environment(\.stEnglish) private var en

    var body: some View {
        Text(verbatim: name.text)
            .stType(.sans(.black, en ? 11 : 12, lh: 1.2))
            .foregroundStyle(ST.Color.black)
            .lineLimit(1)
            .fixedSize()
            .padding(EdgeInsets(top: 3 + 2, leading: (en ? 5 : 6) + 2, bottom: 2 + 2, trailing: (en ? 5 : 6) + 2))
            .background(name.me ? ST.Color.lime : ST.Color.pureWhite)
            .stBorder(2, ST.Color.black)
    }
}

/// `.arr`：一条 2px 的线、金额居中压在线上、右端一个三角；线和三角一共比线右边多出 6（`margin-right: 6px` 正好让给三角）。
struct STDebtArrow: View {
    let amount: String

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                ST.Color.black.frame(height: 2)
                STDebtArrowHead()
                    .fill(ST.Color.black)
                    .frame(width: 6, height: 12)
            }
            Text(verbatim: amount)
                .stType(.mono(10, bold: true, lh: 1.5))
                .foregroundStyle(ST.Color.black)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 4)
                .background(STDebtFlow.paper)
                .offset(x: -3)          // 线本身的中点（三角那 6 不算进线里）
        }
        .frame(minWidth: 48 + 6, maxWidth: .infinity)
    }
}

/// 向右的三角（CSS 用 6px 的左边框画的那一个）。
struct STDebtArrowHead: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

/// 第二行：方向标 + 一句（会折行）。标总在句首：第一行开头空出标宽（一个加了字距的空格），标盖在那块空白上、在第一行里居中 ——
/// 不用 `Text(Image)` 是因为图往下挪会把第一行撑高（实拍量过：方向条比稿图高 6pt 左右，见 N5-NOTES ④）。
struct STDebtCap: View {
    let dir: STDebtDirection
    let cap: String
    let bold: [String]
    let lang: String

    @Environment(\.stEnglish) private var en
    @Environment(\.displayScale) private var scale

    /// 78 中「…电力只扣这个；3 张欠条进钱庄」：「整数 + 空格 + 汉字」中间那个空格换成不换行空格（U+00A0），「3 张欠条」不拆开（4.4 ③ / D5）；别的字一个不动。
    /// ⚠️ 这是折行件（`STFoldText`）规矩的例外：折行件不往显示串里塞不换行字符，但这一句开头空着一块给方向标（`gap`，一个加了字距的空格），
    /// 折行件接不了（它排的是一块一块的 `Text`，标盖不到第一行开头那块空白上），所以只在画出来的串里换；读屏念原句（外面的 `.accessibilityLabel(cap)`）。
    static func glueCounts(_ s: String) -> String {
        let chars = Array(s)
        guard chars.count >= 3 else { return s }
        var out = ""
        for (i, ch) in chars.enumerated() {
            if ch == " ", i > 0, i < chars.count - 1,
               chars[i - 1].isASCII, chars[i - 1].isNumber,
               chars[i + 1].unicodeScalars.contains(where: { STVerticalText.isUpright($0) }) {
                out.append("\u{00A0}")
            } else {
                out.append(ch)
            }
        }
        return out
    }

    var body: some View {
        let size: CGFloat = en ? 10.5 : 11
        let tagWidth = STDirTag.image(dir, lang: lang, english: en, scale: scale)?.size.width ?? 0
        // `.debt .cap .tg { margin-right: 2px }` + kit.js 里标和字之间的一个空格（约 0.3em）。
        let gap = Text(verbatim: "\u{2002}").kerning(max(0, tagWidth + 2 + size * 0.3 - size * 0.5))
        let words = STRich.text(STRich.runs(Self.glueCounts(cap), bold: bold.map(Self.glueCounts)), boldFont: STType.sans(.black, size, lh: 1.5).font)
        (gap + words)
            .stType(.sans(.medium, size, lh: 1.5))
            .accessibilityLabel(Text(verbatim: cap))
            .foregroundStyle(ST.Color.black)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topLeading) {
                STDirTag(dir: dir, lang: lang)
                    .frame(height: size * 1.5)
            }
    }
}
