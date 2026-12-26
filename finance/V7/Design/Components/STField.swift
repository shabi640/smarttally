//
//  STField.swift —— kit.js `fld({ k, v, ph, tag, tag2, sw })` / kit.css `.fld` `.fields`
//
//  .fld { display: grid; grid-template-columns: 56px 1fr auto; gap: 10px; align-items: center; background: --panel;
//         border: 2px solid --line; padding: 7px 12px; min-height: 44px }
//  .fld .k { font: 400 9px/1.3 mono; letter-spacing: .18em; color: --ink-2 }          英文 .12em
//  .fld .v { font: 700 15px/1.3; white-space: nowrap; overflow: hidden }   .v.ph { color: --ink-3; font-weight: 500 }
//  第三列：sw（开关）或 tag（lime 贴纸）或空；v 后面可跟一张白贴纸 tag2
//  白天：.fld { background: #FFFFFF; border-color: #D6D4CC }
//  弹层里：.sheet .fld { background: --panel-2; border: 2px solid --line; color: --ink }（白天弹层：#FFFFFF + 黑边）
//          .sheet .fld .v i.cur { 2×18; --orange; margin-left: 2px }（输入中的光标）
//  .fields { margin-top: 12px; display: grid; gap: 6px }   .fields.tight { gap: 5px }  .tight .fld { min-height: 40px; padding: 5px 12px }
//

import SwiftUI

struct STField<Trailing: View>: View {
    var k: String
    var v: String?
    var placeholder: String?
    var tag2: String?
    var tight: Bool = false
    /// 显示一个输入光标（弹层里正在改的那一格）
    var cursor: Bool = false
    var text: Binding<String>?
    var trailing: Trailing

    @Environment(\.stEnglish) private var en
    @Environment(\.stInSheet) private var inSheet
    @Environment(\.colorScheme) private var scheme

    init(k: String, v: String?, placeholder: String? = nil, tag2: String? = nil, tight: Bool = false, cursor: Bool = false,
         @ViewBuilder trailing: () -> Trailing) {
        self.k = k; self.v = v; self.placeholder = placeholder; self.tag2 = tag2; self.tight = tight; self.cursor = cursor
        self.trailing = trailing()
    }

    /// 可输入版（弹层里改名 / 改备注）：TextField，光标橙色。
    init(k: String, text: Binding<String>, placeholder: String? = nil, tight: Bool = false, @ViewBuilder trailing: () -> Trailing) {
        self.k = k; self.v = nil; self.placeholder = placeholder; self.tight = tight; self.text = text; self.trailing = trailing()
    }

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
            Group {
                if let text {
                    TextField(placeholder ?? "", text: text)
                        .font(vType.font)
                        .foregroundStyle(ST.Color.ink)
                        .tint(ST.Color.orange)
                } else {
                    HStack(spacing: 0) {
                        let ph = (v ?? "").isEmpty
                        Text(verbatim: ph ? (placeholder ?? "") : v!)
                            .stType(ph ? STType.sans(.medium, 15, lh: 1.3) : vType)
                            .foregroundStyle(ph ? ST.Color.ink3 : ST.Color.ink)
                            .fixedSize()
                        if cursor {
                            Rectangle().fill(ST.Color.orange).frame(width: 2, height: 18).padding(.leading, 2)
                        }
                        if let tag2 {
                            STSticker(tag2).padding(.leading, 5)
                        }
                    }
                }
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
}

extension STField where Trailing == AnyView {
    /// 契约写法：`STField(k:, v:, placeholder:, tag:, tag2:, sw:)` —— tag = 第三列 lime 贴纸；sw = 第三列开关（nil = 没有）。
    init(k: String, v: String?, placeholder: String? = nil, tag: String? = nil, tag2: String? = nil, sw: Binding<Bool>? = nil,
         tight: Bool = false, cursor: Bool = false) {
        let trailing: AnyView
        // 开关的无障碍标签 = 这一格的值（「以后 星巴克 都记到咖啡铺」这种整句），没有值就用键；只动无障碍树，画面不变（SMOKE-NOTES D3 的同类）。
        if let sw { trailing = AnyView(STFieldSwitch(isOn: sw, label: (v ?? "").isEmpty ? k : v)) }
        else if let tag { trailing = AnyView(STSticker(tag, lime: true)) }
        else { trailing = AnyView(EmptyView()) }
        self.init(k: k, v: v, placeholder: placeholder, tag2: tag2, tight: tight, cursor: cursor) { trailing }
    }
}

/// 字段第三列的方形开关（.fld .sw = .sw：46×24，见 STSwitch）。
struct STFieldSwitch: View {
    @Binding var isOn: Bool
    /// 无障碍标签（这一格管的是哪一项）；nil = 不给。
    var label: String? = nil
    var body: some View { STSwitch(isOn: $isOn, label: label) }
}

/// .fields：字段竖排，gap 6（tight 5），margin-top 12。
struct STFields<Content: View>: View {
    var tight: Bool = false
    @ViewBuilder var content: Content
    init(tight: Bool = false, @ViewBuilder content: () -> Content) { self.tight = tight; self.content = content() }
    var body: some View {
        VStack(spacing: tight ? 5 : 6) { content }
            .frame(maxWidth: .infinity)
            .stDefaultMargin(top: 12)
    }
}
