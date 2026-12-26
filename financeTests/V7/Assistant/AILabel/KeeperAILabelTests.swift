//
//  KeeperAILabelTests.swift
//  financeTests · v7 掌柜频道根页的常驻小字「内容由 AI 生成」（`KeeperAILabel`）
//
//  所有者 2026-11-24 定的（裁定记在 `docs/v7/ai/RULINGS.md` H5-148 第 89 小点；当天返工放到掌柜条下面，H5-149）：
//  字样、条抬高多少与字离底多少、一行放不放得下、什么时候摆。
//  视图本身不在这里量（界面测试 `AIChatSmokeUITests` 量那行字在掌柜条下面、屏幕里、键盘起来后在条和键盘之间、进回执页就没了）。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct KeeperAILabelTests {

    // MARK: - 字样

    @Test func textIsChineseAndEnglish() {
        #expect(KeeperAILabel.text("zh-Hans") == "内容由 AI 生成")
        #expect(KeeperAILabel.text("en") == "AI-generated content")
    }

    @Test func identifierIsStable() {
        #expect(KeeperAILabel.identifier == "keeper.aiLabel")
    }

    // MARK: - 条抬高多少、字离底多少与字放不放得下

    @Test func theBarIsLiftedEightPointsAndTheLineBoxIsSixteen() {
        #expect(KeeperAILabel.barLift == 8)
        #expect(KeeperAILabel.barShadow == 5)
        #expect(KeeperAILabel.type.lineBox == 16)
    }

    @Test func labelSitsRightBelowTheLiftedBarsShadow() {
        let root = AppRouter(channel: .keeper)
        #expect(KeeperAILabel.bottomPadding == 17)
        #expect(KeeperAILabel.bottomPadding == KeeperAILabel.barBottom(root) - KeeperAILabel.barShadow - KeeperAILabel.type.lineBox)
    }

    @Test func barBottomIsLiftedOnlyOnTheKeeperChannelRoot() {
        let keeper = AppRouter(channel: .keeper)
        #expect(KeeperAILabel.barBottom(keeper) == 38)
        keeper.push(.receipt(UUID()))
        #expect(KeeperAILabel.barBottom(keeper) == 30)
        keeper.pop()
        #expect(KeeperAILabel.barBottom(keeper) == 38)
        for channel in [STChannel.street, .board, .ledger] {
            #expect(KeeperAILabel.barBottom(AppRouter(channel: channel)) == 30)
        }
    }

    @Test func bothLanguagesFitOneLineInsideTheBarWidth() {
        let barWidth = ST.M.mockupWidth - 2 * ST.M.keeperBarInset
        for lang in ["zh-Hans", "en"] {
            let width = STMeasure.width(KeeperAILabel.text(lang), KeeperAILabel.type) + 2 * 8
            if width > barWidth { Issue.record("\(lang) 那行字 + 左右各 8 = \(width)pt，比条宽 \(barWidth)pt 宽") }
            #expect(width <= barWidth)
        }
    }

    // MARK: - 什么时候摆

    @Test func shownOnlyOnTheKeeperChannelRoot() {
        let keeper = AppRouter(channel: .keeper)
        #expect(KeeperAILabel.isShown(keeper))
        keeper.push(.receipt(UUID()))
        #expect(KeeperAILabel.isShown(keeper) == false)
        keeper.pop()
        #expect(KeeperAILabel.isShown(keeper))
    }

    @Test func notShownOnTheOtherChannels() {
        for channel in [STChannel.street, .board, .ledger] {
            #expect(KeeperAILabel.isShown(AppRouter(channel: channel)) == false)
        }
    }
}
