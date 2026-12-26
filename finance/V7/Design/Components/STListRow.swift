//
//  STListRow.swift —— kit.js `li({ lab, small, val, sw })` / kit.css `.li`（放进 STList 用）
//
//  .li { display: grid; grid-template-columns: 1fr auto auto; gap: 10px; align-items: center; padding: 11px 14px;
//        border-bottom: 2px solid var(--line) }
//  .li:last-child { border-bottom: 0 }（行与行之间的线由 STList 画，见那边的说明）
//  .li .lab { font: 700 15px/1.3 var(--font) }
//  .li .lab small { display: block; font: 400 9px/1.6 var(--font-mono); color: var(--ink-2); letter-spacing: .12em }
//  .li .val { font: 400 11px/1 var(--font-mono); color: var(--ink-2); letter-spacing: .06em }
//  .li .chev { color: var(--ink-3) }  .li .chev svg { width: 16px; height: 16px }
//  三列永远在：开关行是「开关 + 空 span」、值行是「值 + chevR」、管理行是「.acts + .grip / 空 span」
//  ⇒ 第三列是空的时候也还有一道 10 的 gap（16-settings 实测：开关右缘离列表内缘 14 + 10 = 24）。
//
//  状态 / 变体：
//  .li .acts { display: flex; gap: 4px }（一排小标签：改名 / 合并 / 关店、换店 / 删、再开）⇒ `acts:`
//  .li .grip { color: var(--ink-3); font: 700 14px/1 var(--font-mono); letter-spacing: -3px }（「⋮⋮」，第三列 = 右边；画法见 STListGrip）⇒ `grip:`
//  .li.off .lab { color: var(--ink-3) }（关掉的店；small 自己有颜色，不变）⇒ `off:`
//  .list.locked .li：行名、小字、右边的值全换成 --ink-3，箭头不画（第三列的位置还留着，值不挪），点了没反应（调用方不给 onTap）⇒ `locked:`
//  （设置 › 从备份恢复 · 重建成功之后那一趟，设计 217b）
//  .li .val.warn { color: var(--orange) }（保修柜快到期）⇒ `warn:`
//  .li.cmp { padding: 8px 12px }  .li.cmp .lab { font-size: 14px }（规则页）⇒ `cmp:`
//  .li.lift { background: var(--lime); color: var(--black); border: 3px solid var(--black); box-shadow: 6px 6px 0 var(--black);
//             transform: rotate(-1.2deg) translateX(6px); position: relative; z-index: 2 } ⇒ `lift:`
//  .li.lift .lab small { color: #3A4A00 }   .li.lift .tg.ghost { background: #FFFFFF; color: var(--black) }   .li.lift .grip { color: var(--black) }
//  .li.hole { border: 2px dashed var(--ink-3); background: transparent; height: 62px }  [data-theme="light"] .li.hole { border-color: #B9B6AD }
//      ⇒ STListHole（拖着排时要放的虚线空位）
//  弹层里：.sheet .li { border-color: var(--line); color: var(--ink) }  .sheet .li .lab small { color: var(--ink-2) }
//          [data-theme="light"] .sheet .li { border-color: #E5E3DA }
//  英文：html[lang="en"] .li .lab { font-size: 14px }  html[lang="en"] .li .lab small, html[lang="en"] .li .val { letter-spacing: .02em }
//  层叠：`.compact .li`（849 行）写在 `.li.cmp`（578 行）后面，两个都有时取 8px 14px。
//
//  transform 的顺序：rotate(-1.2deg) translateX(6px) ⇒ 先平移、再绕中心转，平移量也跟着转：
//  (6·cos1.2°, −6·sin1.2°) = (5.9987, −0.1257)。阴影跟着元素一起转（先加阴影、再转）。
//
//  点按：给了 onTap 整行可点（data-go）；只有开关时整行点了切开关。行里的开关 / 小标签是各自的按钮，点它们不触发整行。
//
//  折行（D2）：标签和小字用 `STRich.plain`（段尾接 greedyTail）—— 原来是 `Text(verbatim:)`，SwiftUI 默认的「防孤字」断行
//  （pushOut）会把末行只剩一个词时上一行的末字挤下来：67 小字「…· £449 · 保到 / 2027.01.14」被排成「…· 保 / 到 2027.01.14」
//  （U10 实拍，看着像「小字比稿图宽」，其实是断行策略）。Chrome（稿图）没有这一手。
//  小字句末的全角收尾标点照 Chrome 的 text-spacing-trim 让出后半格（K2，`STRich.plain(_:trimEnd:)`）：68 开关那行小字
//  「…过了就收进「过保的」」一行排开 273.672、`.lab` 列 270（Chrome 1208 量的同两个数），Chrome 挤掉「」」后半格放进一行，
//  原来这里折成「「过保 / 的」」两行。
//  下一版 · 小屏（设计 DA §3 W1 / 点名表 144 / 145，D1 Q8，所有者已点头；窄屏 = 窗口宽 < 402 才生效，402 及更宽原来那一个 `STRich.plain` 一个像素不变，
//  含 144 英在 402 上本来就有的折法）：小字一行放不下只在「 · 」后折（「·」留在上一行行尾、一段之内不断：「保到 2027.01.14」「£2.99」不被拆开 / 单独掉下去），
//  放得下 = 原来的 `Text`（`STFoldText`）；带「 · 」的串一行放不下一律按规矩排，没有「 · 」的整句系统自己折出来的样子合规也还是它；只守 W1（不开 W2 的孤字判），读屏标签 = 原句。
//

import SwiftUI

/// `.acts` 里的一个小标签（kit.js `tg(t, 'ghost' | 'lime')`），点了做事。
struct STListAct {
    enum Style: Hashable, Sendable { case ghost, lime }

    var title: String
    var style: Style
    var action: () -> Void

    init(_ title: String, style: Style = .ghost, action: @escaping () -> Void = {}) {
        self.title = title; self.style = style; self.action = action
    }
}

struct STListRow<Trailing: View>: View {
    let label: String
    var small: String?
    var value: String?
    var warn: Bool = false
    var toggle: Binding<Bool>?
    var acts: [STListAct] = []
    var off: Bool = false
    /// `.list.locked`：整行灰（行名 / 小字 / 值都是 ink-3）、箭头不画。默认 false。
    var locked: Bool = false
    var lift: Bool = false
    var cmp: Bool = false
    var grip: Bool = false
    /// 320（放大显示）上第二列（小钮 / 尾部）挪到行名和小字下面、靠左（题 619 A · T4）；只有 29 店的管理、36 拖着排按整张单子判了给 true
    ///（`STListActsFit`），别处恒 false。
    var stacks: Bool = false
    var onTap: (() -> Void)?
    /// 第二列整个换成调用方的东西（尾部自定义）
    private let trailing: Trailing?

    @Environment(\.stEnglish) private var en
    @Environment(\.stInSheet) private var inSheet
    @Environment(\.colorScheme) private var scheme
    @Environment(\.stListCompact) private var compact

    /// 尾部自定义：第二列放调用方给的东西（第三列：grip 或空）。
    init(label: String, small: String? = nil, off: Bool = false, lift: Bool = false, cmp: Bool = false, grip: Bool = false,
         stacks: Bool = false, onTap: (() -> Void)? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.label = label; self.small = small; self.off = off; self.lift = lift; self.cmp = cmp; self.grip = grip
        self.stacks = stacks; self.onTap = onTap; self.trailing = trailing()
    }

    var body: some View {
        tappable(core)
            .padding(lift ? 3 : 0)
            .background(lift ? ST.Color.lime : Color.clear)
            .overlay {
                if lift { Rectangle().strokeBorder(ST.Color.black, lineWidth: 3) }
            }
            .background(alignment: .topLeading) {
                if lift { Rectangle().fill(ST.Color.black).offset(x: 6, y: 6) }
            }
            .rotationEffect(.degrees(lift ? -1.2 : 0))
            .offset(x: lift ? 5.9987 : 0, y: lift ? -0.1257 : 0)
            .zIndex(lift ? 2 : 0)
            .containerValue(\.stListNoRule, lift)
    }

    // MARK: 三列

    @ViewBuilder private var core: some View {
        if stacks {
            stackedColumns
        } else {
            columns
        }
    }

    private var columns: some View {
        HStack(spacing: 10) {
            labelBlock
                .frame(maxWidth: .infinity, alignment: .leading)
                // 开关行（点整行 = 切开关）：标题和小字已经交给开关当标签 / 提示（D3），字本身不再单独当一个「按钮」念一遍
                //（原来 VoiceOver 先念「小票带位置，按钮」、再念一个没名字的「开关，0」）。点整行切开关照旧。
                .accessibilityHidden(rowTogglesSwitch)
            column2
            column3
        }
        .padding(.vertical, padV)
        .padding(.horizontal, padH)
    }

    /// 320：第二列在行名和小字下面（隔 8）、靠左，小钮之间隔 6；拖手留在右边、上下居中。
    private var stackedColumns: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                labelBlock
                if let trailing {
                    trailing
                } else {
                    HStack(spacing: 6) {
                        // 这里不在行的中线上，不要 `actDrop` 那一下偏移
                        ForEach(acts.indices, id: \.self) { i in actTag(acts[i], drop: 0) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            column3
        }
        .padding(.vertical, padV)
        .padding(.horizontal, padH)
    }

    private var labelBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            STRich.plain(label)
                .stType(.sans(.bold, (en || cmp) ? 14 : 15, lh: 1.3))
                .foregroundStyle(lift ? ST.Color.black : ((off || locked) ? ST.Color.ink3 : ST.Color.ink))
                .fixedSize(horizontal: false, vertical: true)
            if let small {
                STListRowSmall(text: small, type: STType.mono(9, lh: 1.6, em: en ? 0.02 : 0.12))
                    .foregroundStyle(lift ? ST.Color.hex(0x3A4A00) : (locked ? ST.Color.ink3 : ST.Color.ink2))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var column2: some View {
        if let trailing {
            trailing
        } else if !acts.isEmpty {
            HStack(spacing: 4) {
                ForEach(acts.indices, id: \.self) { i in actTag(acts[i], drop: Self.actDrop) }
            }
        } else if let toggle {
            STSwitch(isOn: toggle, label: label, hint: small)
        } else if let value {
            Text(verbatim: value)
                .stType(.mono(11, lh: 1, em: en ? 0.02 : 0.06))
                .foregroundStyle(locked ? ST.Color.ink3 : (warn ? ST.Color.orange : ST.Color.ink2))
                .fixedSize()
        } else {
            Color.clear.frame(width: 0, height: 0)
        }
    }

    @ViewBuilder private var column3: some View {
        if grip {
            STListGrip()
                .foregroundStyle(lift ? ST.Color.black : ST.Color.ink3)
        } else if trailing != nil || !acts.isEmpty || toggle != nil {
            Color.clear.frame(width: 0, height: 0)
        } else if locked {
            Color.clear.frame(width: 16, height: 16)          // 箭头不画，位置还在（值不往右挪）
        } else {
            STIcon("chevR", size: 16)
                .foregroundStyle(ST.Color.ink3)
        }
    }

    /// `.acts` 里的小标签 = kit.css `.tg`（mono 700 10px/1、.14em、大写、padding 4px 7px 3px），
    /// 自己画是因为拖起来那一行要白底黑字（.li.lift .tg.ghost），STTag 没有这个入口。
    private func actTag(_ a: STListAct, drop: CGFloat) -> some View {
        let fg: Color
        let bg: Color
        switch a.style {
        case .lime:
            fg = ST.Color.black; bg = ST.Color.lime
        case .ghost:
            if lift {
                fg = ST.Color.black; bg = ST.Color.pureWhite
            } else {
                // .tg.ghost：--panel-2 / --ink-2；白天弹层里 #E5E3DA / #4F4E4A
                fg = ST.Color.ink2
                bg = (scheme == .light && inSheet) ? ST.Color.hex(0xE5E3DA) : ST.Color.panel2
            }
        }
        return Button(action: a.action) {
            Text(verbatim: a.title)
                .stType(.mono(10, bold: true, lh: 1, em: en ? 0.06 : 0.14, upper: true))
                .foregroundStyle(fg)
                .fixedSize()
                .padding(EdgeInsets(top: 4, leading: 7, bottom: 3, trailing: 7))
                .background(bg)
        }
        .buttonStyle(STPressStyle())
        .stTouchTarget()
        .offset(y: drop)
    }

    /// 稿里点得动的小标签都包在 `<span data-go>` 里：标签是 inline-block、vertical-align: middle，落在这个 span 的行盒里
    /// （继承 .phone 的 Noto 17px / 1.4 ⇒ 行盒 23.8；基线离行顶 −0.408 + 1.16 × 17 = 19.312；中线 = 基线 − 0.543 × 17 / 2 = 14.697），
    /// 行盒在行里居中 ⇒ 标签中心比行中心低 14.697 − 11.9 = 2.797（29 / 36 / 57 实测低 2.5，Chrome 按 0.5 吸附）。
    /// 稿里没包的两处（钱庄的「改名」、关掉的店的「再开」）是居中的 —— 那两行差这 2.8，报告里提了。
    static var actDrop: CGFloat { 2.797 }

    // MARK: 点按 / 尺寸 / 颜色

    @ViewBuilder private func tappable<V: View>(_ v: V) -> some View {
        if let action = rowAction {
            v.contentShape(Rectangle())
                .onTapGesture(perform: action)
                .accessibilityAddTraits(.isButton)
        } else {
            v
        }
    }

    private var rowAction: (() -> Void)? {
        if let onTap { return onTap }
        if let toggle, trailing == nil, acts.isEmpty { return { toggle.wrappedValue.toggle() } }
        return nil
    }

    /// 整行点了就是切这一行的开关（没有别的去处）。带 `onTap` 的开关行（22:00 收摊提醒 → 小组件页）整行去别处，字照旧是按钮。
    private var rowTogglesSwitch: Bool { onTap == nil && toggle != nil && trailing == nil && acts.isEmpty }

    private var padV: CGFloat { (compact || cmp) ? 8 : 11 }
    private var padH: CGFloat { (cmp && !compact) ? 12 : 14 }
}

extension STListRow where Trailing == EmptyView {
    /// 值行（value + chevR）、开关行（toggle）、管理行（acts + grip）。
    init(label: String, small: String? = nil, value: String? = nil, warn: Bool = false, toggle: Binding<Bool>? = nil,
         acts: [STListAct] = [], off: Bool = false, locked: Bool = false, lift: Bool = false, cmp: Bool = false, grip: Bool = false,
         stacks: Bool = false, onTap: (() -> Void)? = nil) {
        self.label = label; self.small = small; self.value = value; self.warn = warn; self.toggle = toggle
        self.acts = acts; self.off = off; self.locked = locked; self.lift = lift; self.cmp = cmp; self.grip = grip
        self.stacks = stacks; self.onTap = onTap; self.trailing = nil
    }
}

/// 320 上一张带小钮的单子要不要整张改排法（题 619 A · T4，纯函数，单测钉）：有一家的名字里最长的那个词在原来那一列里一行放不下。
enum STListActsFit {
    /// 原来排法里名字那一列有多宽：单子内宽 − 左右内边距 14 × 2 − 小钮那一排（每颗字宽 + 14，相邻 4）− 拖手 − 两道列距 10。
    static func labelColumn(list: CGFloat, actTitleWidths: [CGFloat], grip: CGFloat) -> CGFloat {
        let acts = actTitleWidths.reduce(0) { $0 + $1 + 14 } + 4 * CGFloat(max(0, actTitleWidths.count - 1))
        return list - 28 - acts - grip - 20
    }

    static func stacks(names: [String], column: CGFloat, width: (String) -> CGFloat) -> Bool {
        STItemTileFit.words(names).contains { width($0) > column }
    }
}

/// 行名下面那行小字（`.lab small`）：放得下 / 系统折得合规 = 原来的 `STRich.plain(small, trimEnd:).stType(…)`；带「 · 」的串一行放不下 = 只在「 · 」后折（W1，`STFoldText`）；不带「 · 」的整句末行不留孤字（W2，402 也守，题 591）。
struct STListRowSmall: View {
    var text: String
    var type: STType

    var body: some View {
        // 带「 · 」的串（窄屏）一行放不下一律按规矩排（不留系统自己折的：它在「保 / 到」这种恰好排满一行的临界处会判不准）；没有「 · 」的整句留系统的折法。
        // W2（末行不留孤字）402 也守（题 591 A：和 505 一致，同一句话在每台手机上折法一样）；原来只在窄屏守（508）。
        STFoldText(text, style: type, avoidOrphan: !text.contains(" · "), naturalWrap: !text.contains(" · "),
                   wideJudged: true, original: STRich.plain(text, trimEnd: type).stType(type))
    }
}

/// `.li .grip`「⋮⋮」（mono 700 14px/1、letter-spacing −3px）。Space Mono 和 Noto Sans SC 都没有 U+22EE，
/// 字形落到系统回落字体上（Chrome 与 CoreText 各回落各的，CoreText 那个点更小更瘦）⇒ 照稿图画成 2 × 3 个圆点：
/// 框宽 = 2 × 7（字宽）− 2 × 3（字距）= 8、高 14（行盒）；点径 2.4，列心 3.25 / 7.25，行心 4.05 / 7.55 / 11.05（36-reorder 实测）。
/// 英文稿（html[lang="en"]）Chrome 换了一套回落字体：字宽 1em（14）⇒ 框宽 2 × 14 − 6 = 22，点是 2 × 2 的方块，
/// 列心 7 / 18，行心 2 / 7 / 11.75（29-shops 英文稿实测）—— 跟着 stEnglish 换。
struct STListGrip: View {
    @Environment(\.stEnglish) private var en

    var body: some View {
        let w: CGFloat = en ? 22 : 8
        Canvas { ctx, _ in
            var p = Path()
            if en {
                for cx in [7, 18] as [CGFloat] {
                    for cy in [2, 7, 11.75] as [CGFloat] {
                        p.addRect(CGRect(x: cx - 1, y: cy - 1, width: 2, height: 2))
                    }
                }
            } else {
                for cx in [3.25, 7.25] as [CGFloat] {
                    for cy in [4.05, 7.55, 11.05] as [CGFloat] {
                        p.addEllipse(in: CGRect(x: cx - 1.2, y: cy - 1.2, width: 2.4, height: 2.4))
                    }
                }
            }
            ctx.fill(p, with: .foreground)
        }
        .frame(width: w, height: 14)
        .accessibilityHidden(true)
    }
}

/// `.li.hole`：拖着排时「要放在这儿」的虚线空位，62 高（border-box），透明底。
struct STListHole: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.stInSheet) private var inSheet

    var body: some View {
        let light = scheme == .light
        // --ink-3 / 白天 #B9B6AD；弹层里被 .sheet .li 的 border-color 盖掉（--line / 白天 #E5E3DA）
        let c: Color = inSheet ? (light ? ST.Color.hex(0xE5E3DA) : ST.Color.line) : (light ? ST.Color.hex(0xB9B6AD) : ST.Color.ink3)
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .stDashedBorder(2, c)
            .containerValue(\.stListNoRule, true)
    }
}
