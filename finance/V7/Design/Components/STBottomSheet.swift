//
//  STBottomSheet.swift —— kit.js `sheet({ title, sub, body, btns, foot })` / kit.css `.sheet` `.scrim`（就地操作的底部弹层）
//
//  .scrim { position: absolute; inset: 0; background: --scrim; z-index: 50 }
//  .sheet { position: absolute; left: 0; right: 0; bottom: 0; z-index: 51; background: --panel; color: --ink;
//           border-top: 3px solid --lime; padding: 10px 16px 34px }
//  .sheet .grab { width: 44px; height: 4px; background: --lime; margin: 0 auto 12px }
//  .sheet .st b { display: block; font: 900 18px/1.3; color: --ink }
//  .sheet .st small { display: block; font: 400 10px/1.5 mono; color: --ink-2; letter-spacing: .06em; margin-top: 4px }
//  按钮：.btrow（margin-top 12、gap 10、等宽）；foot：.note 居中（margin-top 12）
//  白天：.sheet { background: --white; border-top-color: --black }  .grab { background: --black }
//  弹层跟底色走（夜街深灰面板 + 顶上荧光黄；白天纸白 + 黑线）；里面的小票 / 欠条图 / 大金额框永远纸白；
//  字段、键盘、日期格、选店、芯片、列表跟面板走 —— 子组件读 `\.stInSheet`（这里设成 true）。
//  不是系统 sheet：STSheetHost 负责暗幕、从底部滑入、点暗幕关、让键盘。
//  顶边：border-top 3 + padding-top 10 ⇒ 抓手离面板顶 13（D2 订正：原来 3px 线叠在 10 的内边距里，抓手高 3、整张矮 3 ——
//        U8 37 / 48、U9 38 / 50 实拍都量到标题区比稿图高）。
//  键盘：宿主把「面板底边被键盘盖住多少」放进 `\.stKeyboardOverlap`；底边距从 34 撑到这个数 ⇒ 底下的钮正好落在键盘顶上，
//        面板底色一直铺到屏幕底（键盘圆角后面、半透明的键盘底下看到的都是面板，不是暗幕）。34 那截本来是给 home 条的，
//        键盘起来时 home 条在键盘里，所以不再另留（同 U2 / U5 各自垫高时的样子，U5 32 实拍过）。
//  foot：一句死字（`foot:`），或一段一段能点的（`footParts:` / `STSheetFoot`，68「坏了修过 · 记一笔」橙色那段）。
//

import SwiftUI

struct STBottomSheet<Content: View, Buttons: View>: View {
    var title: String
    var sub: String?
    var foot: String?
    var footParts: [STSheetFootPart] = []
    var content: Content
    var buttons: Buttons

    @Environment(\.colorScheme) private var scheme
    @Environment(\.stKeyboardOverlap) private var keyboard

    init(title: String, sub: String? = nil, foot: String? = nil, footParts: [STSheetFootPart] = [],
         @ViewBuilder body: () -> Content, @ViewBuilder buttons: () -> Buttons) {
        self.title = title; self.sub = sub; self.foot = foot; self.footParts = footParts
        self.content = body(); self.buttons = buttons()
    }

    var body: some View {
        let light = scheme == .light
        STFlow {
            Rectangle()
                .fill(light ? ST.Color.black : ST.Color.lime)
                .frame(width: 44, height: 4)
                .frame(maxWidth: .infinity)
                .stDefaultMargin(bottom: 12)
            VStack(alignment: .leading, spacing: 0) {
                STRich.plain(title)
                    .stType(.sans(.black, 18, lh: 1.3))
                    .foregroundStyle(ST.Color.ink)
                if let sub {
                    STRich.plain(sub)
                        .stType(.mono(10, lh: 1.5, em: 0.06))
                        .foregroundStyle(ST.Color.ink2)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            content
            if Buttons.self != EmptyView.self {
                STButtonRow { buttons }
            }
            if let foot {
                STNote(foot, center: true)
            } else if !footParts.isEmpty {
                STSheetFoot(parts: footParts)
            }
        }
        .environment(\.stInSheet, true)
        .padding(.top, 3 + 10)                       // border-top 3 + padding-top 10
        .padding(.horizontal, 16)
        .padding(.bottom, max(34, keyboard))         // padding-bottom 34；键盘起来时撑到键盘顶（见文件头）
        .frame(maxWidth: .infinity)
        .background(light ? ST.Color.white : ST.Color.panel)
        .overlay(alignment: .top) {
            Rectangle().fill(light ? ST.Color.black : ST.Color.lime).frame(height: 3)
        }
        .padding(.top, 0)
    }
}

extension STBottomSheet where Buttons == EmptyView {
    init(title: String, sub: String? = nil, foot: String? = nil, footParts: [STSheetFootPart] = [],
         @ViewBuilder body: () -> Content) {
        self.init(title: title, sub: sub, foot: foot, footParts: footParts, body: body, buttons: { EmptyView() })
    }
}

/// foot 里的一段：字 + 能不能点（nil = 只是字）+ 橙色（稿图 68：`<span style="color:var(--orange)">坏了修过 · 记一笔</span>`）。
struct STSheetFootPart: Identifiable {
    let id: String
    let text: String
    var orange: Bool
    var action: (() -> Void)?

    init(id: String, text: String, orange: Bool = false, action: (() -> Void)? = nil) {
        self.id = id; self.text = text; self.orange = orange; self.action = action
    }
}

/// 弹层底下那行（kit.css `.note` 居中：mono 10px / 1.6、.04em、--ink-3、margin-top 12），一段一段各自能点，段间「 · 」。
/// 每段的触区补到 44（`stTouchTarget`）。放进 `STBottomSheet(footParts:)`，或者 body 里自己摆（按钮行在 body 里的弹层）。
/// （收编 U10 的 `WarrantyFoot`：样子逐条照它，U10 68 实拍对过。）
struct STSheetFoot: View {
    let parts: [STSheetFootPart]

    init(parts: [STSheetFootPart]) { self.parts = parts }

    var body: some View {
        let type = STType.mono(10, lh: 1.6, em: 0.04)
        HStack(spacing: 0) {
            ForEach(Array(parts.enumerated()), id: \.element.id) { i, p in
                if i > 0 {
                    Text(verbatim: " · ").stType(type).foregroundStyle(ST.Color.ink3)
                }
                let label = Text(verbatim: p.text)
                    .stType(type)
                    .foregroundStyle(p.orange ? ST.Color.orange : ST.Color.ink3)
                    .fixedSize()
                if let action = p.action {
                    Button(action: action) { label }
                        .buttonStyle(STPressStyle())
                        .stTouchTarget()
                } else {
                    label
                }
            }
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 12)
    }
}

/// 弹层宿主：暗幕（--scrim）+ 从底部滑入的面板；点暗幕关。盖在竖栏和掌柜条上面（壳把它放在 ZStack 最上层）。
/// 用法：`STSheetHost(isPresented: $show) { STBottomSheet(...) }`；壳里也可以 `item:` 版按 STSheet 枚举出内容。
/// 让键盘：宿主整层贴屏幕底（忽略底部安全区），所以 `STKeyboard` 记的「键盘盖住屏幕底多高」就是盖住面板多高，交给面板
/// （`\.stKeyboardOverlap`，`STBottomSheet` 把底边距撑到键盘顶）。宿主外面套没套 `.ignoresSafeArea()` 都一样（钱庄 / 鞋盒 / 保修柜的本页弹层就套着）。
/// 放在这里面的面板都该是 `STBottomSheet`；自己画的面板要让键盘就读 `\.stKeyboardOverlap`。⚠️ 宿主要是不贴屏幕底（没见过），会多让。
struct STSheetHost<Sheet: View>: View {
    @Binding var isPresented: Bool
    var dismissOnScrim: Bool = true
    @ViewBuilder var sheet: () -> Sheet

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(isPresented: Binding<Bool>, dismissOnScrim: Bool = true, @ViewBuilder sheet: @escaping () -> Sheet) {
        self._isPresented = isPresented; self.dismissOnScrim = dismissOnScrim; self.sheet = sheet
    }

    var body: some View {
        // 宿主一进树就开始听键盘（壳的弹层宿主开机就在）：键盘先起来、弹层后开（掌柜条打着字时掌柜开确认层）也知道键盘多高。
        // 只取 shared、不读 height ⇒ 没开弹层时键盘动不会让宿主重画。
        let _ = STKeyboard.shared
        ZStack(alignment: .bottom) {
            if isPresented {
                ST.Color.scrim
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .onTapGesture { if dismissOnScrim { isPresented = false } }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(Text(verbatim: ST.t("关闭", "Close")))
                sheet()
                    .environment(\.stKeyboardOverlap, keyboardOverlap)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                    .zIndex(1)
                #if DEBUG
                if let fake = STKeyboard.fakeHeight {
                    STFakeKeyboard(height: fake).zIndex(2)
                }
                #endif
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea(edges: .bottom)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: isPresented)
    }

    /// 键盘盖住宿主底下多高（没开弹层不读键盘，免得键盘一动所有宿主都重画）。
    private var keyboardOverlap: CGFloat {
        guard isPresented else { return 0 }
        #if DEBUG
        if let fake = STKeyboard.fakeHeight { return fake }
        #endif
        return STKeyboard.shared.height
    }
}

#if DEBUG
/// `-v7FakeKeyboard <pt>` 时画在宿主底下的一块灰（只是示意键盘占的地方，实拍看弹层让得对不对用）。
private struct STFakeKeyboard: View {
    let height: CGFloat
    var body: some View {
        UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26)
            .fill(Color(white: 0.42).opacity(0.92))
            .overlay {
                Text(verbatim: "KEYBOARD · DEBUG")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
#endif
