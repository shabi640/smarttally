//
//  STSearchBar.swift —— kit.css `.search`（31 搜索、57 规则页「搜商家」）
//
//  .search { margin-top: 14px; display: flex; align-items: center; gap: 10px; background: var(--white); color: var(--black);
//            border: 3px solid var(--black); padding: 0 12px; height: 50px; font: 700 15px/1 var(--font); box-shadow: 4px 4px 0 var(--lime) }
//  .search svg { width: 18px; height: 18px; stroke-width: 2.4; flex: none }
//  .search .x { margin-left: auto; color: #666; font: 400 11px/1 var(--font-mono); letter-spacing: .1em }（「清空」/ 英文 "clear"）
//  .search i { width: 2px; height: 18px; background: var(--orange) }（光标）
//  [data-theme="light"] .search { box-shadow: 4px 4px 0 var(--black) }
//  31 屏：`${I('search')}星巴克<i></i><span class="x">清空</span>` —— 字是匿名 flex 项，和光标之间也隔一道 gap 10（稿图里光标离字 10）。
//  57 屏占位：`<span style="color:#888;font-weight:400">搜商家</span>`（400 字重、#888，没有光标、没有「清空」）。
//
//  isEditable = false：只画（稿图的样子、画廊 / 自检）；true：TextField（tint 橙），有字时右边「清空」可点。
//

import SwiftUI

struct STSearchBar: View {
    @Binding var text: String
    var placeholder: String
    var isEditable: Bool
    var onClear: () -> Void
    var onSubmit: () -> Void

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme
    @FocusState private var focused: Bool

    init(text: Binding<String>, placeholder: String, isEditable: Bool = true,
         onClear: @escaping () -> Void = {}, onSubmit: @escaping () -> Void = {}) {
        self._text = text; self.placeholder = placeholder; self.isEditable = isEditable
        self.onClear = onClear; self.onSubmit = onSubmit
    }

    private static let field = STType.sans(.bold, 15, lh: 1)

    var body: some View {
        HStack(spacing: 10) {
            STIcon("search", size: 18, strokeWidth: 2.4)
            middle
                .frame(maxWidth: .infinity, alignment: .leading)
            if !text.isEmpty { clearLabel }
        }
        .foregroundStyle(ST.Color.black)
        .padding(.horizontal, 12 + 3)
        .frame(height: 50)
        .frame(maxWidth: .infinity)
        .background(ST.Color.white)
        .stBorder(3, ST.Color.black)
        .stHardShadow(scheme == .light ? ST.Color.black : ST.Color.lime, 4)
        .stDefaultMargin(top: 14)
    }

    @ViewBuilder private var middle: some View {
        if isEditable {
            ZStack(alignment: .leading) {
                if text.isEmpty && !focused { placeholderText }
                TextField("", text: $text)
                    .font(Self.field.font)
                    .foregroundStyle(ST.Color.black)
                    .tint(ST.Color.orange)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .submitLabel(.search)
                    .onSubmit(onSubmit)
            }
        } else if text.isEmpty {
            placeholderText
        } else {
            HStack(spacing: 10) {
                Text(verbatim: text)
                    .stType(Self.field)
                    .lineLimit(1)
                    .fixedSize()
                Rectangle()
                    .fill(ST.Color.orange)
                    .frame(width: 2, height: 18)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
        }
    }

    private var placeholderText: some View {
        Text(verbatim: placeholder)
            .stType(.sans(.regular, 15, lh: 1))
            .foregroundStyle(ST.Color.hex(0x888888))
            .lineLimit(1)
            .fixedSize()
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
    }

    @ViewBuilder private var clearLabel: some View {
        let label = Text(verbatim: ST.t("清空", "clear", en))
            .stType(.mono(11, lh: 1, em: 0.1))
            .foregroundStyle(ST.Color.hex(0x666666))
            .fixedSize()
        if isEditable {
            Button {
                text = ""
                onClear()
            } label: { label }
                .buttonStyle(STPressStyle())
                .stTouchTarget()
        } else {
            label
        }
    }
}
