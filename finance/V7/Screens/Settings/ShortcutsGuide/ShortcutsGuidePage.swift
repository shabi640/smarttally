//
//  ShortcutsGuidePage.swift
//  finance · v7 设置 › 快捷指令（`STRoute.shortcutsGuide(focus)`；设置里「主屏小组件」下面那一行点进来）—— 稿图 206 / 207
//
//  screens.html `scPage`：.page.full.scguide { hdrBack(设置, 快捷指令) · streets(截图记账 · 自己按一下 | 刷卡记账 · 自动记) · 这一档的内容 }
//  · 一页两档，顶上一排两档开关换着看（`STStreetSwitcher`，同 192 那一排；`.scguide .streets { margin-top: 0 }`）。开关切的是页内状态；
//    路由的 `ShortcutsGuideFocus` 只决定一进来停在哪一档：`.scan` = 206 截图记账，`.wallet` = 207 刷卡记账（快捷指令 App 里的磁贴「Set Up Wallet Logging」来的）。
//  · 206：三张带号步骤卡（第 1 步里一颗钮，点了打开那条共享快捷指令的 iCloud 链接）+ 一行小字；
//  · 207：一张「打开快捷指令」的卡（钮，点了打开快捷指令 App）+ 七张紧凑步骤卡（第 5 步是重点卡：接线示意 + 橙字警告）+ 三句带点的小字。
//  字都在 `ShortcutsGuideCopy`，零件都在 `ShortcutsGuideParts`；整页是 `STPage(full: true)`（页眉跟着一起滚，同关于页）。
//

import SwiftUI

struct ShortcutsGuidePage: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.openURL) private var openURL
    @Environment(\.stEnglish) private var en

    /// 现在看的是哪一档（一进来按路由的 focus 定，之后由顶上的开关换）。
    @State private var tab: ShortcutsGuideFocus

    init(focus: ShortcutsGuideFocus) {
        _tab = State(initialValue: focus)
    }

    private var lang: String { en ? "en" : "zh-Hans" }

    var body: some View {
        STPage(full: true) {
            STBackHeader(back: ShortcutsGuideCopy.back(lang: lang), title: ShortcutsGuideCopy.title(lang: lang),
                         onBack: { router.pop() })
            tabSwitcher
            if tab == .scan {
                ShortcutsGuideScanBody(lang: lang, onAdd: { openURL(ShortcutsGuideLinks.screenshotShortcut) })
            } else {
                ShortcutsGuideWalletBody(lang: lang, onOpen: { openURL(ShortcutsGuideLinks.shortcutsApp) })
            }
        }
    }

    /// 顶上的两档开关（`.streets`，这一页 margin-top 0）。
    private var tabSwitcher: some View {
        STStreetSwitcher(items: [STStreetItem(ShortcutsGuideCopy.scanTab(lang: lang), id: ShortcutsGuideFocus.scan.rawValue),
                                 STStreetItem(ShortcutsGuideCopy.walletTab(lang: lang), id: ShortcutsGuideFocus.wallet.rawValue)],
                         selected: tab.rawValue) { item in
            if let next = ShortcutsGuideFocus(rawValue: item.id) { tab = next }
        }
        .stMargin(top: 0)
    }
}

// MARK: - 206 截图记账

/// body 是多视图（一摞卡 + 一行小字），摊进外面 `STPage` 的 STFlow（同 `HelpPageBody`）。
struct ShortcutsGuideScanBody: View {
    let lang: String
    var onAdd: () -> Void

    var body: some View {
        let steps = ShortcutsGuideCopy.scanSteps(lang: lang)
        ShortcutsGuideStepStack {
            ShortcutsGuideStepCard(no: 1, step: steps[0]) {
                ShortcutsGuideAddButton(title: ShortcutsGuideCopy.scanAddButton(lang: lang), action: onAdd)
            }
            ShortcutsGuideStepCard(no: 2, step: steps[1]) {
                ShortcutsGuideWays(ways: ShortcutsGuideCopy.scanWays(lang: lang))
            }
            ShortcutsGuideStepCard(no: 3, step: steps[2])
        }
        STNote(ShortcutsGuideCopy.scanNote(lang: lang))
            .stMargin(top: 12, bottom: 24)
    }
}

// MARK: - 207 刷卡记账

struct ShortcutsGuideWalletBody: View {
    let lang: String
    var onOpen: () -> Void

    var body: some View {
        ShortcutsGuideLeadCard(buttonTitle: ShortcutsGuideCopy.walletOpenButton(lang: lang),
                               hint: ShortcutsGuideCopy.walletLead(lang: lang), action: onOpen)
        ShortcutsGuideStepStack(tight: true) {
            ForEach(Array(ShortcutsGuideCopy.walletSteps(lang: lang).enumerated()), id: \.offset) { i, step in
                ShortcutsGuideStepCard(no: i + 1, step: step, tight: true)
            }
        }
        ShortcutsGuideDottedNotes(lines: ShortcutsGuideCopy.walletNotes(lang: lang))
    }
}
