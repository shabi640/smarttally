//
//  OnboardingCurrencySheet.swift
//  finance · v7 屏幕组 U11 —— 53「更多」：最小的主币种弹层（简报：U7 有同款，没合进来就自己做一个最小的）
//
//  `STBottomSheet`：标题 + 一句 + 搜索框（代码或中英名字）+ 一列币种（常用的在前，`OnboardingCurrencyChoice.allCodes`）+「算了」。
//  点一行 = 选它（回到 53，那一排芯片换成它、底部大钮跟着变；真的写进主币种要等按「开街」）。
//  搜索框弹键盘时整张面板往上让：设计层的 `STSheetHost` 自己让（D2；原来借 U2 的 `.receiptKeyboardLift` 垫高，K2 删了），
//  这里只在键盘起来时把列表缩短（`\.stKeyboardOverlap`，见下）。
//  U7 合进来后可以换成它的主币种弹层（写进 U11-NOTES）。
//

import SwiftUI

struct OnboardingCurrencySheet: View {
    let selected: String
    var onPick: (String) -> Void
    var onCancel: () -> Void

    @State private var query = ""
    /// 宿主给的「键盘盖住面板底多高」（D2 的 STSheetHost）：键盘起来时列表缩到 150，不然 300 的列表 + 键盘 336 会把面板顶出屏（D2 ⑥，总控 11-09 修）。
    @Environment(\.stKeyboardOverlap) private var keyboardOverlap

    /// 列表高度：一屏露出七八行（行高 = 11 + 19.5 + 11 + 2 线 ≈ 43.5），其余滚（我定的数）。
    private static let listHeight: CGFloat = 300
    private static let listHeightWithKeyboard: CGFloat = 150
    private var listHeight: CGFloat { keyboardOverlap > 0 ? Self.listHeightWithKeyboard : Self.listHeight }
    private static let codes = OnboardingCurrencyChoice.allCodes()

    var body: some View {
        let copy = OnboardingCopy.currencySheet()
        let found = OnboardingCurrencyChoice.search(query, in: Self.codes)
        STBottomSheet(title: copy.title, sub: copy.sub) {
            STSearchBar(text: $query, placeholder: copy.search, onClear: { query = "" })
            if found.isEmpty {
                STNote(copy.empty)
                    .frame(height: listHeight, alignment: .top)
                    .animation(.easeOut(duration: 0.25), value: keyboardOverlap)
            } else {
                ScrollView(.vertical) {
                    STList {
                        ForEach(found, id: \.self) { code in row(code) }
                    }
                }
                .scrollIndicators(.hidden)
                .frame(height: listHeight)
                .animation(.easeOut(duration: 0.25), value: keyboardOverlap)
                .stMargin(top: 12)
            }
        } buttons: {
            STButton(copy.cancel, style: .paper, small: true, expand: true, action: onCancel)
        }
    }

    private func row(_ code: String) -> some View {
        STListRow(label: OnboardingCopy.chipTitle(code, selected: true), onTap: { onPick(code) }) {
            if code == StreetMoney.normalized(selected) {
                STIcon("check", size: 16, strokeWidth: 3)
                    .foregroundStyle(ST.Color.limeText)
            }
        }
    }
}
