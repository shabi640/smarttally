//
//  STInputField.swift —— kit.js `fld({ k, v })` / kit.css `.fld` 的可输入版（K2 从 U5 `Screens/Shop/STField+U5.swift` 收编进设计层，代码一字未改）
//
//  比 `STField(k:text:)` 多两样：能从外面拿焦点（32 改名一开弹层就弹键盘）、字后面能紧跟一截不能改的字
//  （24 GUESS「健身房、PureGym → 这家」）。调用点：U5 `RenameSheet`（NAME + focus）、`NewShopPage`（NAME / GUESS + suffix）。
//  外观逐条照 `STField`（kit.css `.fld`：56 宽的键、15 粗的值、2px 边；弹层里 / 白天各自换色；光标橙色）。
//

import SwiftUI

struct STInputField<Trailing: View>: View {
    var k: String
    @Binding var text: String
    var placeholder: String
    /// 紧跟在字后面的一截（「→ 这家」）；nil = 没有。
    var suffix: String?
    var focus: FocusState<Bool>.Binding?
    var tight: Bool = false
    var trailing: Trailing

    @Environment(\.stEnglish) private var en
    @Environment(\.stInSheet) private var inSheet
    @Environment(\.colorScheme) private var scheme

    init(k: String, text: Binding<String>, placeholder: String = "", suffix: String? = nil,
         focus: FocusState<Bool>.Binding? = nil, tight: Bool = false, @ViewBuilder trailing: () -> Trailing) {
        self.k = k; self._text = text; self.placeholder = placeholder; self.suffix = suffix
        self.focus = focus; self.tight = tight; self.trailing = trailing()
    }

    /// 字不长的时候让输入框贴着字（后缀紧跟在字后面，稿图 24 那样）；太长了就铺满（后缀挤到右边），免得光标跑出框。
    private var hugs: Bool { suffix != nil && text.count <= 16 }

    var body: some View {
        let light = scheme == .light
        let bg: Color = inSheet ? (light ? ST.Color.pureWhite : ST.Color.panel2) : (light ? ST.Color.pureWhite : ST.Color.panel)
        let border: Color = inSheet ? (light ? ST.Color.black : ST.Color.line) : (light ? ST.Color.hex(0xD6D4CC) : ST.Color.line)
        let vType = STType.sans(.bold, 15, lh: 1.3)
        HStack(alignment: .center, spacing: 10) {
            Text(verbatim: k)
                .stType(.mono(9, lh: 1.3, em: en ? 0.12 : 0.18))
                .foregroundStyle(ST.Color.ink2)
                .frame(width: 56, alignment: .leading)
            HStack(spacing: 5) {
                field(vType)
                    .fixedSize(horizontal: hugs, vertical: false)
                if let suffix {
                    Text(verbatim: suffix)
                        .stType(vType)
                        .foregroundStyle(text.isEmpty ? ST.Color.ink3 : ST.Color.ink)
                        .fixedSize()
                }
                if hugs { Spacer(minLength: 0) }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
            trailing
        }
        .padding(.vertical, tight ? 7 : 9)
        .padding(.horizontal, 14)
        .frame(minHeight: tight ? 40 : 44)
        .frame(maxWidth: .infinity)
        .background(bg)
        .stBorder(2, border)
    }

    @ViewBuilder private func field(_ type: STType) -> some View {
        // 有字的时候不给占位：TextField 的理想宽取「字和占位里长的那个」，英文占位比字长时后缀会被推到右边、被裁掉（24 英文实拍）
        let tf = TextField("", text: $text, prompt: text.isEmpty ? Text(verbatim: placeholder).foregroundStyle(ST.Color.ink3) : nil)
        .font(type.font)
        .foregroundStyle(ST.Color.ink)
        .tint(ST.Color.orange)
        .autocorrectionDisabled()
        .submitLabel(.done)
        if let focus {
            tf.focused(focus)
        } else {
            tf
        }
    }
}

extension STInputField where Trailing == EmptyView {
    init(k: String, text: Binding<String>, placeholder: String = "", suffix: String? = nil,
         focus: FocusState<Bool>.Binding? = nil, tight: Bool = false) {
        self.init(k: k, text: text, placeholder: placeholder, suffix: suffix, focus: focus, tight: tight) { EmptyView() }
    }
}
