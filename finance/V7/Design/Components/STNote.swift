//
//  STNote.swift —— kit.css `.note`
//
//  .note { margin-top: 12px; font: 400 10px/1.6 mono; color: --ink-3; letter-spacing: .04em }
//  （弹层底下的 foot 也是它，居中：style="text-align:center"）
//

import SwiftUI

/// 页底说明的字（mono 10 / 1.6、字距 .04em）：402 及更宽、`init(text: Text)` 那种已经拼好的 `Text`、带「 · 」的串 = 原来的 `Text.stType`；
/// 窄屏上 String 构造的、串里没有「 · 」的整句话，换成 `STFoldText(avoidOrphan: true, hyphen: .whenSplit)`：一行放得下、或者系统自己折得合规
/// （末行不是孤字、没在连字符处断）的，还是原来那个 `Text`，一个像素不挪；系统把末行折成孤字的，把前一个词带下去（W2，设计 DA §3 第一类；
/// compact-switch I/plan.md A6：31 英「…Telling the Keeper “Starbucks this month” does the」/「same.」⇒「…does」/「the same.」）。读屏标签 = 原句。
/// 居中（`center: true`，弹层底下的 foot）：折行件读外面的 `multilineTextAlignment`，接管后每一行照原来的对齐排（居中 / 靠左）。
/// 带「 · 」的串这一轮不接（W1 一律接管，系统折得合规的也会挪几个像素）；串里有换行符（`\n`）的也不接（折行件按空格重排，会吃掉硬换行）；
/// 带汉字 / 全角标点的串这一轮也不接：系统折中文有避头尾和「末行不留单字」的自己那一套，折行件的模拟判不出来，会把系统折得合规的重排成更糟的样子
/// （56 中「…没有百分比，没有」/「「超支」。」⇒「…没」/「有「超支」。」、125 中「…回到每月」/「£2.99。」⇒「…回到每」/「月 £2.99。」，拆开了「没有」「每月」）。
struct STNoteBody: View {
    let text: Text
    /// String 构造的原串；`init(text: Text)` 没有（nil = 一律原视图）。
    let plain: String?

    private static let style = STType.mono(10, lh: 1.6, em: 0.04)

    /// 窄屏上要不要换成折行件：只认 String 构造的、没有「 · 」、没有硬换行、没有汉字 / 全角标点的串。
    static func folds(_ plain: String?) -> Bool {
        guard let plain else { return false }
        return !plain.contains(" · ") && !plain.contains("\n") && !hasCJK(plain)
    }

    /// 串里有没有汉字 / 日韩字 / 中日韩标点（U+3000…）/ 全角形式（「，」「。」）。
    static func hasCJK(_ s: String) -> Bool {
        s.unicodeScalars.contains { v in
            let x = v.value
            return (x >= 0x2E80 && x <= 0x9FFF) || (x >= 0xF900 && x <= 0xFAFF) || (x >= 0xFF00 && x <= 0xFFEF)
        }
    }

    var body: some View {
        if let plain, Self.folds(plain) {
            STFoldText(plain, style: Self.style, avoidOrphan: true, hyphen: .whenSplit, wideJudged: true, original: text.stType(Self.style))
        } else {
            text.stType(Self.style)
        }
    }
}

struct STNote: View {
    let text: Text
    /// String 构造的原串（窄屏折行用）；`init(text: Text)` 没有。
    var plain: String?
    var center: Bool = false
    var color: Color = ST.Color.ink3

    init(_ text: String, center: Bool = false, color: Color = ST.Color.ink3) {
        self.text = Text(verbatim: text); self.plain = text; self.center = center; self.color = color
    }
    init(text: Text, center: Bool = false, color: Color = ST.Color.ink3) {
        self.text = text; self.plain = nil; self.center = center; self.color = color
    }

    var body: some View {
        STNoteBody(text: text, plain: plain)
            .foregroundStyle(color)
            .multilineTextAlignment(center ? .center : .leading)
            .frame(maxWidth: .infinity, alignment: center ? .center : .leading)
            .stDefaultMargin(top: 12)
    }
}
