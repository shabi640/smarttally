//
//  STTodayBlock.swift —— kit.js `today({ big, n, stampsN, right, capL, capR, btn })`（= blk + .today）
//
//  k = 「TODAY · 今天」（英文 TODAY）；side = 「3 张小票<br>3 个章」；body = 章的小方块 marks(stampsN)
//  （没有章时 marks(0) 只剩一个虚线格）+ 晚上多一个大钮：.today .act { margin-top: 12px } .act .bt { width: 100% }（lime）
//
//  550（少见币种：「STN 12,480.00」这种带三字码的大数）：大数和右边小字并排放不下时，小字挪到大数下一行、靠左（隔 6），不挤成一字一行；
//  大数自己就比块宽才缩字号（一档一档，最后一招）。规则在 `STTodayBigFit`（STBlackBlock.swift），打开靠 `STBlackBlock(fitsBig: true)`；放得下 = 原来那一行，一个像素不变。
//  题 619 A · T1（只在 `\.stTight`，放大显示的 320）：晚上那颗大钮一行放不下（「Close up · print day close」）⇒ 字在「 · 」后折两行，钮高、字号不变。
//

import SwiftUI

struct STTodayBlock<Right: View>: View {
    var big: String
    var bigPlaceholder: Bool = false
    /// 「3 张小票」
    var n: String
    /// 「3 个章」；nil = 不写第二行
    var stampsLine: String?
    /// 章的小方块数
    var stamps: Int
    var capL: STStripPart?
    var capR: STStripPart?
    /// 晚上的大钮文案（「收摊 · 打日结单」）；nil = 没有
    var button: String?
    var buttonIcon: String?
    var onButton: () -> Void
    var right: Right

    @Environment(\.stEnglish) private var en
    @Environment(\.stTight) private var tight

    init(big: String, bigPlaceholder: Bool = false, n: String, stampsLine: String? = nil, stamps: Int,
         capL: STStripPart? = nil, capR: STStripPart? = nil, button: String? = nil, buttonIcon: String? = nil,
         onButton: @escaping () -> Void = {}, @ViewBuilder right: () -> Right) {
        self.big = big; self.bigPlaceholder = bigPlaceholder; self.n = n; self.stampsLine = stampsLine; self.stamps = stamps
        self.capL = capL; self.capR = capR; self.button = button; self.buttonIcon = buttonIcon; self.onButton = onButton
        self.right = right()
    }

    var body: some View {
        STBlackBlock(k: en ? "TODAY" : "TODAY · 今天", big: big, bigPlaceholder: bigPlaceholder,
                     side: stampsLine.map { "\(n)\n\($0)" } ?? n, capL: capL, capR: capR, fitsBig: true) {
            right
        } body: {
            STMarks(n: stamps)
            if let button {
                if tight {
                    STTodayTightButton(title: button, icon: buttonIcon, action: onButton)
                        .stDefaultMargin(top: 12)
                } else {
                    STButton(button, icon: buttonIcon, style: .lime, expand: true, action: onButton)
                        .stDefaultMargin(top: 12)
                }
            }
        }
    }
}

/// 320 上晚上那颗大钮：放得下 = 原来那一颗；放不下 = 收一点字距和内边距、在「 · 」后折两行。
private struct STTodayTightButton: View {
    let title: String
    let icon: String?
    var action: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            STButton(title, icon: icon, style: .lime, expand: true, action: action)
            STButton(title, icon: icon, style: .lime, expand: true, wrap: .main, action: action)
                .environment(\.stButtonFit, 1)
                .environment(\.stButtonWrap, .both)
        }
    }
}

extension STTodayBlock where Right == EmptyView {
    init(big: String, bigPlaceholder: Bool = false, n: String, stampsLine: String? = nil, stamps: Int,
         capL: STStripPart? = nil, capR: STStripPart? = nil, button: String? = nil, buttonIcon: String? = nil,
         onButton: @escaping () -> Void = {}) {
        self.init(big: big, bigPlaceholder: bigPlaceholder, n: n, stampsLine: stampsLine, stamps: stamps, capL: capL, capR: capR,
                  button: button, buttonIcon: buttonIcon, onButton: onButton) { EmptyView() }
    }
}
