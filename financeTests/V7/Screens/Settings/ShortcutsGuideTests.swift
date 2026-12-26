//
//  ShortcutsGuideTests.swift
//  financeTests · v7 设置 › 快捷指令（引导页 `STRoute.shortcutsGuide`）
//
//  钉（稿图 206 / 207）：两种语言每一块字都在且不空、英文半边没有弯引号 / 汉字、中文半边含汉字、禁用词不出现、步数（截图 3 / 刷卡 7）、
//  步骤里点名的动作名与参数名跟 `LogWalletTransactionIntent` 对得上、重点卡（接两根线）、207 钮下那句的数 = 刷卡步数、两个链接的字面值、
//  设置那一行右值（中文「2 种」、英文只印「2」）、两个稿图屏注册了（206 / 207，没有 sg-*）、路由两档不相等。
//  挂 `.v7Serial`（同 `SettingsScreensTests`：V7 套件共用一把进程级的门）。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct ShortcutsGuideTests {

    private let langs = ["zh-Hans", "en"]

    // MARK: - 辅助

    private func hasHan(_ s: String) -> Bool {
        s.unicodeScalars.contains { (u: Unicode.Scalar) -> Bool in
            (0x4E00...0x9FFF).contains(u.value) || (0x3400...0x4DBF).contains(u.value)
        }
    }

    /// 汉字、日文假名、韩文、中日韩标点（3000–303F）。全角加号 U+FF0B 不算（英文步骤里就有它）。
    private func hasCJK(_ s: String) -> Bool {
        s.unicodeScalars.contains { (u: Unicode.Scalar) -> Bool in
            let v = u.value
            return (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) || (0x3000...0x303F).contains(v)
                || (0x3040...0x30FF).contains(v) || (0xAC00...0xD7AF).contains(v)
        }
    }

    private func hasCurlyQuote(_ s: String) -> Bool {
        s.unicodeScalars.contains { (u: Unicode.Scalar) -> Bool in
            [0x2018, 0x2019, 0x201C, 0x201D].contains(u.value)
        }
    }

    // MARK: - 字

    @Test func everyBlockIsFilledInBothLanguages() {
        for lang in langs {
            let texts = ShortcutsGuideCopy.allTexts(lang: lang)
            #expect(!texts.isEmpty)
            for t in texts {
                let trimmed = t.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty { Issue.record("空的一块字（\(lang)）") }
            }
        }
        // 两种语言块数一样，且每一块中英真的不同（没把中文原样当英文）
        let zh = ShortcutsGuideCopy.allTexts(lang: "zh-Hans")
        let en = ShortcutsGuideCopy.allTexts(lang: "en")
        #expect(zh.count == en.count)
        for (z, e) in zip(zh, en) where z == e {
            Issue.record("中英一样的一块：\(z)")
        }
    }

    @Test func englishHalfHasNoCurlyQuotesAndNoCJK() {
        for t in ShortcutsGuideCopy.allTexts(lang: "en") {
            if hasCurlyQuote(t) { Issue.record("英文里有弯引号：\(t)") }
            if hasCJK(t) { Issue.record("英文里有中日韩字：\(t)") }
        }
    }

    @Test func chineseHalfAlwaysHasHan() {
        for t in ShortcutsGuideCopy.allTexts(lang: "zh-Hans") where !hasHan(t) {
            Issue.record("中文这块没有汉字：\(t)")
        }
    }

    @Test func noForbiddenWordsAnywhere() {
        let banned = ["anthropic", "claude", "cloudflare"]
        for lang in langs {
            let blob = ShortcutsGuideCopy.allTexts(lang: lang).joined(separator: "\n").lowercased()
            for word in banned where blob.contains(word) {
                Issue.record("出现了禁用词 \(word)（\(lang)）")
            }
        }
    }

    // MARK: - 步骤

    @Test func stepCounts() {
        for lang in langs {
            #expect(ShortcutsGuideCopy.scanSteps(lang: lang).count == 3)
            #expect(ShortcutsGuideCopy.scanWays(lang: lang).count == 3)
            #expect(ShortcutsGuideCopy.walletSteps(lang: lang).count == 7)
            #expect(ShortcutsGuideCopy.walletNotes(lang: lang).count == 3)
        }
    }

    @Test func tabsAndTitlesFollowTheMockup() {
        #expect(ShortcutsGuideCopy.scanTab(lang: "zh-Hans") == "截图记账 · 自己按一下")
        #expect(ShortcutsGuideCopy.walletTab(lang: "zh-Hans") == "刷卡记账 · 自动记")
        #expect(ShortcutsGuideCopy.scanTab(lang: "en") == "Screenshot · you tap")
        #expect(ShortcutsGuideCopy.walletTab(lang: "en") == "Apple Pay · automatic")
        #expect(ShortcutsGuideCopy.scanSteps(lang: "zh-Hans").map(\.title) == ["添加快捷指令", "选一种按法", "付完款，按一下"])
        #expect(ShortcutsGuideCopy.scanSteps(lang: "en").map(\.title) == ["Add the shortcut", "Pick a trigger", "After paying, trigger it"])
        #expect(ShortcutsGuideCopy.scanAddButton(lang: "zh-Hans") == "添加截图记账")
        #expect(ShortcutsGuideCopy.scanAddButton(lang: "en") == "Add screenshot logging")
        #expect(ShortcutsGuideCopy.walletOpenButton(lang: "zh-Hans") == "打开快捷指令")
        #expect(ShortcutsGuideCopy.walletOpenButton(lang: "en") == "Open Shortcuts")
    }

    @Test func screenshotStepTwoHasThreeWaysAndTheBadgeKeepsItsCase() {
        for lang in langs {
            let steps = ShortcutsGuideCopy.scanSteps(lang: lang)
            let tag = steps[1].tag
            #expect(tag != nil)
            let ways = ShortcutsGuideCopy.scanWays(lang: lang)
            #expect(ways.count == 3)
            let badges = ways.compactMap { (w: ShortcutsGuideWay) -> String? in w.badge }
            #expect(badges.count == 1)                                  // 只有「操作按钮」带小标
            #expect(ways[1].badge != nil)
        }
        #expect(ShortcutsGuideCopy.scanWays(lang: "zh-Hans")[1].badge == "iPhone 15 Pro 及以后")
        #expect(ShortcutsGuideCopy.scanWays(lang: "en")[1].badge == "iPhone 15 Pro and later")   // 不转大写：字就是这么写的
    }

    /// 第 ③ 步小字偏离稿图是有意的（2026-11-18 总控定）：App 里弹出的是「保存」那一列选项，没有「对不对？」。
    @Test func screenshotStepThreeSaysSaveNotConfirm() {
        let zh: String = ShortcutsGuideCopy.scanSteps(lang: "zh-Hans")[2].hint ?? ""
        let en: String = ShortcutsGuideCopy.scanSteps(lang: "en")[2].hint ?? ""
        #expect(zh.contains("保存"))
        #expect(!zh.contains("对不对"))
        #expect(en.contains("Save"))
        #expect(!en.lowercased().contains("confirm"))
        #expect(zh == "停在显示金额的那一页再按；核对后点「保存」就记上了")
        #expect(en == "Stay on the screen that shows the amount, then trigger it; check it and tap Save")
    }

    @Test func walletStepFourNamesTheRealAction() {
        for lang in langs {
            let steps = ShortcutsGuideCopy.walletSteps(lang: lang)
            let hint: String = steps[3].hint ?? ""
            #expect(hint.contains(ShortcutsGuideNames.walletActionName))
            #expect(hint.contains("Smart Tally"))
        }
    }

    @Test func walletStepFiveIsTheKeyCardWithTwoWiresAndAWarning() {
        for lang in langs {
            let steps = ShortcutsGuideCopy.walletSteps(lang: lang)
            let five = steps[4]
            #expect(five.isKey)
            #expect(five.tagStyle == .lime)
            #expect(five.wire.map(\.param) == [ShortcutsGuideNames.amountParameter, ShortcutsGuideNames.merchantParameter])
            let warning: String = five.warning ?? ""
            #expect(warning.contains(ShortcutsGuideNames.amountParameter))
            // 别的步骤不是重点卡、没有接线
            for (i, step) in steps.enumerated() where i != 4 {
                #expect(!step.isKey)
                #expect(step.wire.isEmpty)
            }
        }
        #expect(ShortcutsGuideCopy.walletSteps(lang: "zh-Hans")[4].wire.map(\.value) == ["金额", "商家名称"])
        #expect(ShortcutsGuideCopy.walletSteps(lang: "en")[4].wire.map(\.value) == ["Amount", "Merchant Name"])
    }

    @Test func walletStepSixMentionsLocation() {
        for lang in langs {
            let six = ShortcutsGuideCopy.walletSteps(lang: lang)[5]
            let hint: String = six.hint ?? ""
            #expect(hint.contains(ShortcutsGuideNames.locationParameter))
            #expect(six.tag != nil)
        }
    }

    /// 207 钮下那句里的数 = 刷卡步数（现算的，不是写死的 7）。
    @Test func leadLineCountsTheWalletSteps() {
        for lang in langs {
            let n = ShortcutsGuideCopy.walletSteps(lang: lang).count
            let lead = ShortcutsGuideCopy.walletLead(lang: lang)
            #expect(lead.contains("\(n)"))
        }
        #expect(ShortcutsGuideCopy.walletLead(lang: "zh-Hans") == "下面 7 步都在「快捷指令」里做")
        #expect(ShortcutsGuideCopy.walletLead(lang: "en") == "The 7 steps below are done in Shortcuts")
    }

    @Test func screenshotNoteAndWalletNotes() {
        // 下一版 · 截图记账交给掌柜 AI 读（方案 §5.0 ① 的定稿；原来是「截图不存，只在手机上读。」）
        #expect(ShortcutsGuideCopy.scanNote(lang: "zh-Hans") == "截图不存，图不发。Apple 智能用不了、又开着掌柜联网时，认出的文字交给掌柜 AI 读。")
        #expect(ShortcutsGuideCopy.scanNote(lang: "en") == "The screenshot isn't kept or sent. When Apple Intelligence isn't available and the Keeper is online, Keeper AI reads the recognised text.")
        #expect(ShortcutsGuideCopy.walletNotes(lang: "en")[1] == "Same merchant and amount within a minute: logged once.")
        #expect(ShortcutsGuideCopy.walletNotes(lang: "zh-Hans")[1] == "一分钟内同一家、同一金额只记一笔。")
    }

    @Test func namesMatchTheWalletIntentLetterForLetter() {
        let key: String = LogWalletTransactionIntent.title.key
        #expect(ShortcutsGuideNames.walletActionName == key)
        #expect(ShortcutsGuideNames.walletActionName == "Log Wallet Transaction")
        #expect(ShortcutsGuideNames.amountParameter == "Amount")
        #expect(ShortcutsGuideNames.merchantParameter == "Merchant")
        #expect(ShortcutsGuideNames.locationParameter == "Location")
        #expect(ShortcutsGuideNames.screenshotShortcutName == "Log Expense From Image")
    }

    // MARK: - 链接

    @Test func linkLiterals() {
        #expect(ShortcutsGuideLinks.screenshotShortcut.absoluteString
                == "https://www.icloud.com/shortcuts/a510724003294cda8b1bf123200c1f40")
        #expect(ShortcutsGuideLinks.shortcutsApp.absoluteString == "shortcuts://")
    }

    // MARK: - 设置里那一行

    @Test func settingsRowValueIsTwoKinds() {
        let zh = SettingsSummary.make(SettingsFacts(), lang: "zh-Hans")
        let en = SettingsSummary.make(SettingsFacts(), lang: "en")
        #expect(zh.shortcutsValue == "2 种")
        #expect(en.shortcutsValue == "2")                               // 英文只印数（稿图词典 `scv::# 种`）
        #expect(ShortcutsGuideCopy.kindCount == 2)
    }

    @Test func settingsRowLabelAndSmallLine() {
        #expect(ShortcutsGuideCopy.settingsLabel(lang: "zh-Hans") == "快捷指令 · 截图记账 · 刷卡记账")
        #expect(ShortcutsGuideCopy.settingsLabel(lang: "en") == "Shortcuts · screenshots · Apple Pay")
        #expect(ShortcutsGuideCopy.settingsSmall(lang: "zh-Hans") == "截一下付款页就记，刷卡自动记；在快捷指令里配一次")
        #expect(ShortcutsGuideCopy.settingsSmall(lang: "en")
                == "Log from a payment screenshot, or automatically when you tap to pay; set up once in Shortcuts")
    }

    // MARK: - 路由与实拍屏

    @Test func routeFocusesAreDifferentRoutes() {
        #expect(STRoute.shortcutsGuide(.wallet) != STRoute.shortcutsGuide(.scan))
        #expect(STRoute.shortcutsGuide(.wallet) == STRoute.shortcutsGuide(.wallet))
        #expect(STRoute.shortcutsGuide(.wallet).debugName == "SG · shortcutsGuide wallet")
        #expect(STRoute.shortcutsGuide(.scan).debugName == "SG · shortcutsGuide scan")
    }

    @Test func mockupScreensAreRegisteredUnderTheMockupNames() {
        let ids = MockupScreenRegistry.all().map(\.id)
        for id in ["206-shortcuts-shot", "207-shortcuts-pay"] {
            let hits = ids.filter { (x: String) -> Bool in x == id }
            #expect(hits.count == 1)
        }
        let leftovers = ids.filter { (x: String) -> Bool in x.hasPrefix("sg-") }
        #expect(leftovers.isEmpty)                                       // 上一轮的自检屏 sg-* 已经换成稿图名
    }
}
