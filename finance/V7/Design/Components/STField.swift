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
//  下一版 · 小屏（设计 DA §3 第四类 F1 + §5 的 07 / 14 / 18 / 64 / 115 / 138 / 139，所有者已点头）：值（含灰色占位字）放不下时不再被右边那件（贴纸 / 小钮 / 开关）硬切，
//  折成两行 / 几行 —— 只在「 · 」后、「 → 」前、空格处断（W1 / W3，`STFoldText`，整块由 `STFieldFold.blocks` 告诉它），行跟着长高，值的字号 15 不变，
//  右边那件竖直居中（HStack 本来就是 .center），和值之间 10（≥ 8）。一行放得下 = 原来那一个 Text（理想宽，一个像素不变）：所以只有现在就被硬切的才变，
//  402 上也是（14 英 TAGS、64 英 TAX YEAR，D1 Q6：「真坏了」= 切掉半个字以上；排到格子边上只多出一丝（`STFieldFold.hairline`）、一个字没切的不算）。
//  可输入的那一支（TextField）、带输入光标 / 白贴纸的那两种（画廊里的 `cursor`、`tag2`）不动。TAGS 一行（自己画的）在 `ReceiptTagsField.swift`。
//
//  矮屏 / 字段收紧（环境值 `\.stPane` 的 `compactHeight` / `compactFields`，契约 §6.3、RULINGS G3-8、题 140 第 2 条；折叠屏支线 5612c654 搬来的读表）：
//  kit.css 1229–1230 `.duo .dpane .page.full > .fields { gap: 5px; margin-top: 10px }` `… .fld { min-height: 38px; padding: 4px 12px }`：
//  带返回头的子页（`.page.full`）直属的字段收成行高 38、行距 5、距上 10。`STFields` 判「两个开关里有一个开着 + 不在弹层里」后用环境值 `\.stFieldCompact`
//  告诉里面的 `STField`（竖向内边距 4 + 2（2 是边框）、最小高 38）；弹层里的字段照旧。⚠️ 推法：现在所有不在弹层里的 `STFields` 都在带返回头的子页里（`.page.full`），
//  所以不另分「是不是 `.page.full` 直属」。支线的判据是 `pane.kind != .phone && pane.compactHeight && !inSheet`，主线上手机那一格（SE）也要能进，所以去掉 `kind` 那一半（表 5.4）。
//  根上没人把这两个开关打开（`STPhoneTier.enabled == false`，环境值恒 `.phone`）⇒ 恒走原来那一支（9 / 7、44 / 40、6 / 5、12），和改之前一个像素不差。
//

import SwiftUI

/// 矮屏 / 字段收紧页面里的字段收紧（`STFields` 设、`STField` 读；默认 false = 手机与弹层）。
struct STFieldCompactKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var stFieldCompact: Bool {
        get { self[STFieldCompactKey.self] }
        set { self[STFieldCompactKey.self] = newValue }
    }
}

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
    @Environment(\.stFieldCompact) private var compact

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
                        STFieldValue(text: ph ? (placeholder ?? "") : v!,
                                     style: ph ? STType.sans(.medium, 15, lh: 1.3) : vType,
                                     color: ph ? ST.Color.ink3 : ST.Color.ink,
                                     folds: STFieldFold.folds(cursor: cursor, tag2: tag2))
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
            .clipShape(STRightSlackClip(slack: STFieldFold.hairline))
            trailing
        }
        .padding(.vertical, compact ? 4 + 2 : (tight ? 7 : 9))
        .padding(.horizontal, 14)
        .frame(minHeight: compact ? 38 : (tight ? 40 : 44))
        .frame(maxWidth: .infinity)
        .background(bg)
        .stBorder(2, border)
    }
}

/// 值那一格的字（灰色占位字也走这里）：一行放得下 = 原来的那一个 `Text`（理想宽、`.fixedSize()`，一个像素不变）；
/// 放不下（原来被右边那件硬切的）= 折成两行 / 几行，只在「 · 」后、「 → 」前、空格处断（F1，`STFoldText` + `STFieldFold.blocks`），行跟着长高，字号不变；
/// 读屏标签 = 原句。有输入光标 / 跟着白贴纸的那两种（`folds == false`，画廊里的）照旧。
private struct STFieldValue: View {
    var text: String
    var style: STType
    var color: Color
    var folds: Bool

    var body: some View {
        if folds {
            STFoldText(text, style: style, blocks: STFieldFold.blocks(text), avoidOrphan: !text.contains(" · "),
                       slack: STFieldFold.hairline, original: Text(verbatim: text).stType(style))
                .foregroundStyle(color)
        } else {
            Text(verbatim: text).stType(style).foregroundStyle(color).fixedSize()
        }
    }
}

/// 题 619 A · T4（只给 320 上的 39 改备注、64 贴纸）：键在上行左边、右边那件在上行右边，值 / 输入框在下行占满整行。
/// 底色、边、内边距、字样照 `STField`。
struct STStackedField<Trailing: View>: View {
    var k: String
    var v: String?
    var placeholder: String?
    var tight: Bool = false
    var text: Binding<String>?
    var trailing: Trailing

    @Environment(\.stEnglish) private var en
    @Environment(\.stInSheet) private var inSheet
    @Environment(\.colorScheme) private var scheme

    init(k: String, v: String?, placeholder: String? = nil, tight: Bool = false, @ViewBuilder trailing: () -> Trailing) {
        self.k = k; self.v = v; self.placeholder = placeholder; self.tight = tight; self.trailing = trailing()
    }

    init(k: String, text: Binding<String>, placeholder: String? = nil, tight: Bool = false, @ViewBuilder trailing: () -> Trailing) {
        self.k = k; self.v = nil; self.placeholder = placeholder; self.tight = tight; self.text = text; self.trailing = trailing()
    }

    /// 下行最矮这么高：打字的框和没点开时的字一样高，点开那一下不跳。
    private static var valueHeight: CGFloat { 22 }

    var body: some View {
        let light = scheme == .light
        let bg: Color = inSheet ? (light ? ST.Color.pureWhite : ST.Color.panel2) : (light ? ST.Color.pureWhite : ST.Color.panel)
        let border: Color = inSheet ? (light ? ST.Color.black : ST.Color.line) : (light ? ST.Color.hex(0xD6D4CC) : ST.Color.line)
        let vType = STType.sans(.bold, 15, lh: 1.3)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 10) {
                Text(verbatim: k)
                    .stType(.mono(9, lh: 1.3, em: en ? 0.12 : 0.18))
                    .foregroundStyle(ST.Color.ink2)
                Spacer(minLength: 0)
                trailing
            }
            Group {
                if let text {
                    TextField(placeholder ?? "", text: text)
                        .font(vType.font)
                        .foregroundStyle(ST.Color.ink)
                        .tint(ST.Color.orange)
                } else {
                    let ph = (v ?? "").isEmpty
                    STFieldValue(text: ph ? (placeholder ?? "") : v!,
                                 style: ph ? STType.sans(.medium, 15, lh: 1.3) : vType,
                                 color: ph ? ST.Color.ink3 : ST.Color.ink, folds: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: Self.valueHeight, alignment: .leading)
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
    @Environment(\.stPane) private var pane
    @Environment(\.stInSheet) private var inSheet
    init(tight: Bool = false, @ViewBuilder content: () -> Content) { self.tight = tight; self.content = content() }
    var body: some View {
        let compact = (pane.compactHeight || pane.compactFields) && !inSheet
        VStack(spacing: compact ? 5 : (tight ? 5 : 6)) { content }
            .environment(\.stFieldCompact, compact)
            .frame(maxWidth: .infinity)
            .stDefaultMargin(top: compact ? 10 : 12)
    }
}

/// 和 `.clipped()` 一样的框，只是右边放宽 `slack`：判「一行放得下」时留了 `STFieldFold.hairline` 的余量，
/// 多出来的那一丝字（SE 07 中「铺」、402 14 英 TAGS、64 英 TAX YEAR 的最后一笔）原来被 `.clipped()` 切掉。
/// 值和右边那件之间本来有 10 的空，放宽的这一丝碰不到它；上、左、下不变。
struct STRightSlackClip: Shape {
    var slack: CGFloat
    func path(in rect: CGRect) -> Path {
        Rectangle().path(in: CGRect(x: rect.minX, y: rect.minY, width: rect.width + slack, height: rect.height))
    }
}
