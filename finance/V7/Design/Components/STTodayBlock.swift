//
//  STTodayBlock.swift —— kit.js `today({ big, n, stampsN, right, capL, capR, btn })`（= blk + .today）
//
//  k = 「TODAY · 今天」（英文 TODAY）；side = 「3 张小票<br>3 个章」；body = 章的小方块 marks(stampsN)
//  （没有章时 marks(0) 只剩一个虚线格）+ 晚上多一个大钮：.today .act { margin-top: 12px } .act .bt { width: 100% }（lime）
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

    init(big: String, bigPlaceholder: Bool = false, n: String, stampsLine: String? = nil, stamps: Int,
         capL: STStripPart? = nil, capR: STStripPart? = nil, button: String? = nil, buttonIcon: String? = nil,
         onButton: @escaping () -> Void = {}, @ViewBuilder right: () -> Right) {
        self.big = big; self.bigPlaceholder = bigPlaceholder; self.n = n; self.stampsLine = stampsLine; self.stamps = stamps
        self.capL = capL; self.capR = capR; self.button = button; self.buttonIcon = buttonIcon; self.onButton = onButton
        self.right = right()
    }

    var body: some View {
        STBlackBlock(k: en ? "TODAY" : "TODAY · 今天", big: big, bigPlaceholder: bigPlaceholder,
                     side: stampsLine.map { "\(n)\n\($0)" } ?? n, capL: capL, capR: capR) {
            right
        } body: {
            STMarks(n: stamps)
            if let button {
                STButton(button, icon: buttonIcon, style: .lime, expand: true, action: onButton)
                    .stDefaultMargin(top: 12)
            }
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
