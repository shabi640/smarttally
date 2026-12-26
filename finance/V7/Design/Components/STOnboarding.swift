//
//  STOnboarding.swift —— kit.css `.ob …`（新手引导页 53 / 56 的零件：大标题、导语、三步、小标题、底下的链接）
//
//  .ob { position: absolute; inset: 0; padding: 0 16px; overflow: hidden }      （页面容器，屏幕组自己搭）
//  .ob h1 { margin: 24px 0 0; font: 900 42px/1.12; letter-spacing: -.01em }   .ob h1 b { color: --lime-text }   ⇒ STObTitle
//      （`<b>` 是 UA 的 font-weight: bolder，父级已经 900 ⇒ 还是 900，只换色）
//  .ob .lead { margin-top: 12px; font: 500 14px/1.65; color: --ink-2 }                                          ⇒ STObLead
//  .ob .steps { margin-top: 20px; display: grid; gap: 8px }                                                     ⇒ STObSteps
//  .ob .step { display: grid; grid-template-columns: 44px 1fr; gap: 12px; align-items: center; background: --panel;
//              border: 3px solid --line; padding: 9px 12px }                                                    ⇒ STObStep
//  .ob .step .ic { width: 44px; height: 44px; background: --lime; color: --black; place-items: center; border: 2px solid --black }
//  .ob .step .ic svg { width: 22px; height: 22px; stroke-width: 2.4 }
//  .ob .step b { display: block; font: 900 15px/1.3 }
//  .ob .step small { display: block; font: 400 10px/1.5 mono; color: --ink-2; letter-spacing: .04em; margin-top: 2px }
//  .ob .k { margin-top: 20px; font: 400 10px/1 mono; letter-spacing: .24em; color: --lime-text }               ⇒ STObKicker
//  .ob .link { margin-top: 14px; text-align: center; font: 400 10px/1.6 mono; color: --ink-2; letter-spacing: .06em }
//  .ob .link u { color: --lime-text; text-decoration-thickness: 2px }                                          ⇒ STObLink
//  [data-theme="light"] .ob .step { border-color: --black }
//  英文：.ob h1 { font-size: 40px }
//  （.ob .pwr { margin-top: 18px } 是电力条在引导页里的外边距 —— 电力条不归本组，调用方 .stDefaultMargin(top: 18)。）
//

import SwiftUI

/// .ob h1：大标题。换行写在字符串里（`\n` = 稿里的 `<br>`），`bold` 的词换荧光黄（白天深荧光绿）。
struct STObTitle: View {
    var text: String
    var bold: [String]

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    init(_ text: String, bold: [String] = []) { self.text = text; self.bold = bold }

    var body: some View {
        STRich.text(STRich.runs(text, bold: bold),
                         boldColor: scheme == .light ? ST.Color.hex(0x6F8A00) : ST.Color.lime)
            .stType(.sans(.black, en ? 40 : 42, lh: 1.12, em: -0.01))
            .foregroundStyle(ST.Color.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .stDefaultMargin(top: 24)
    }
}

/// .ob .lead：导语。
struct STObLead: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        STObLeadText(text: text)
            .foregroundStyle(ST.Color.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .stDefaultMargin(top: 12)
    }
}

/// 导语那一段字（500 14 / 1.65）：402 及更宽 = 原来的 `STRich.plain`；窄屏一行放不下时末行不留孤字（W2：一个汉字 / ≤ 6 个字母的词 / 一个金额，把前面那个词，中文前面两个字，带下去；
/// 设计 DA §3 第一类，compact-switch I A3：53 中「…不用建分类，先记就」/「行。」⇒「…不用建分类，先」/「记就行。」）。
/// `STFoldText`：折得合规（SE 上「记就行。」）还是原来那个 `Text`；读屏标签 = 原句；`hyphen: .whenSplit`（英文句里有连字符的词，系统没在连字符处断就留原视图）。
struct STObLeadText: View {
    let text: String

    private static let style = STType.sans(.medium, 14, lh: 1.65)

    var body: some View {
        STFoldText(text, style: Self.style, avoidOrphan: true, hyphen: .whenSplit, wideJudged: true, original: STRich.plain(text).stType(Self.style))
    }
}

/// .ob .step：一步（荧光黄图标块 + 粗标题 + 一行小字）。
struct STObStep: View {
    var icon: String
    var title: String
    var sub: String

    @Environment(\.colorScheme) private var scheme

    init(icon: String, title: String, sub: String) { self.icon = icon; self.title = title; self.sub = sub }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            STIcon(icon, size: 22, strokeWidth: 2.4)
                .foregroundStyle(ST.Color.black)
                .frame(width: 44, height: 44)
                .background(ST.Color.lime)
                .stBorder(2, ST.Color.black)
            VStack(alignment: .leading, spacing: 0) {
                STRich.plain(title)
                    .stType(.sans(.black, 15, lh: 1.3))
                    .foregroundStyle(ST.Color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                STObStepSub(text: sub)
                    .foregroundStyle(ST.Color.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(EdgeInsets(top: 12, leading: 15, bottom: 12, trailing: 15))
        .frame(maxWidth: .infinity)
        .background(ST.Color.panel)
        .stBorder(3, scheme == .light ? ST.Color.black : ST.Color.line)
    }
}

/// 一步里的小字（mono 10 / 1.5、字距 .04em）：402 及更宽 = 原来的 `STRich.plain`；窄屏一行放不下时，带「 · 」的只在「 · 」处折、「·」留在上一行行尾（W1），
/// 一段自己比一行宽就在段里折，末行不留孤字（W2，D/answers.md 1a「段尾孤字」）：53 英「Tap a sign, or tell the Keeper "Coffee 32" · +1 stamp」
/// 在 SE（251）和 393（269）上系统自己折都不合规（都把「"Coffee 32"」拆在两行），接管后都是「Tap a sign, or tell the Keeper」/「"Coffee 32" · +1 stamp」。
/// `judgeDots: true`：系统自己折得合规的（393 上第 2 步「…no-spend day ·」/「+1 seal」）还是原来那个 `Text`，一个像素不挪；读屏标签 = 原句。
struct STObStepSub: View {
    let text: String

    private static let style = STType.mono(10, lh: 1.5, em: 0.04)

    var body: some View {
        STFoldText(text, style: Self.style, avoidOrphan: true, hyphen: .whenSplit, judgeDots: true, wideJudged: true, original: STRich.plain(text).stType(Self.style))
    }
}

/// .ob .steps：步骤竖排，gap 8、上 20。
struct STObSteps<Content: View>: View {
    var content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        VStack(spacing: 8) { content }
            .frame(maxWidth: .infinity)
            .stDefaultMargin(top: 20)
    }
}

/// .ob .k：荧光黄等宽小标题（「CURRENCY · 主街的币种」）。
struct STObKicker: View {
    var text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        STRich.plain(text)
            .stType(.mono(10, lh: 1, em: 0.24))
            .foregroundStyle(ST.Color.limeText)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .stDefaultMargin(top: 20)
    }
}

/// .ob .link：居中一行小字，中间一段带 2pt 荧光黄下划线（`<u>`）可点。
/// 下划线自己画（SwiftUI 的下划线不能设粗细）：位置取 Space Mono 的 post 表下划线位置（基线下 0.1em 起），粗 2。
struct STObLink: View {
    var prefix: String
    var link: String
    var suffix: String
    var action: () -> Void

    @Environment(\.colorScheme) private var scheme

    init(prefix: String, link: String, suffix: String = "", action: @escaping () -> Void = {}) {
        self.prefix = prefix; self.link = link; self.suffix = suffix; self.action = action
    }

    var body: some View {
        let t = STType.mono(10, lh: 1.6, em: 0.06)
        let lime = scheme == .light ? ST.Color.hex(0x6F8A00) : ST.Color.lime
        HStack(alignment: .top, spacing: 0) {
            Text(verbatim: prefix).stType(t).fixedSize()
            Button(action: action) {
                Text(verbatim: link)
                    .stType(t)
                    .foregroundStyle(lime)
                    .fixedSize()
                    .overlay(alignment: .bottomLeading) {
                        lime.frame(height: 2).offset(y: underlineY(t))
                    }
                    .stTouchTarget()
            }
            .buttonStyle(STPressStyle())
            Text(verbatim: suffix).stType(t).fixedSize()
        }
        .foregroundStyle(ST.Color.ink2)
        .frame(maxWidth: .infinity, alignment: .center)
        .stDefaultMargin(top: 14)
    }

    /// 下划线顶离行盒底的距离（负 = 往上）：行盒底在基线下 L/2 − (A − D)/2；下划线顶在基线下 1px 左右。
    private func underlineY(_ t: STType) -> CGFloat {
        let f = t.ctFont
        let a = CTFontGetAscent(f), d = CTFontGetDescent(f)
        let baselineFromTop = t.lineBox / 2 + (a - d) / 2
        let underlineTop = baselineFromTop + 1
        return underlineTop + 2 - t.lineBox
    }
}
