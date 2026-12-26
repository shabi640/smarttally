//
//  R7AboutFooterTests.swift
//  financeTests · v7 R7 —— 关于页（72）页底那一行拿掉「Made in London」
//
//  所有者定的（设计 UI-SPEC §3.27「顺带看到的两处」点了这一句）：只拿掉「Made in London · 」这一截，年份、版本、构建号照旧从 `AboutInfo` 读。
//  纯函数 `AboutPage.footerLine`，不碰库、不碰全局状态。手搭的 `AboutInfo` 同 `SettingsScreensTests.about`。
//

import Testing
import Foundation
@testable import finance

@Suite struct R7AboutFooterTests {

    private static let info = AboutInfo(version: "1.0", build: "7", minimumOS: "27", builtYear: 2026, builtMonth: 11)

    @Test func chineseFooterIsVerbatimWithoutMadeInLondon() {
        let line = AboutPage.footerLine(info: Self.info, lang: "zh-Hans")
        #expect(line == "© 2026 Smart Tally · 版本 1.0 (7)")
        #expect(line.contains("London") == false)
        #expect(line.contains("伦敦") == false)
    }

    @Test func englishFooterIsVerbatimWithoutMadeInLondon() {
        let line = AboutPage.footerLine(info: Self.info, lang: "en")
        #expect(line == "© 2026 Smart Tally · version 1.0 (7)")
        #expect(line.contains("London") == false)
        #expect(line.contains("伦敦") == false)
    }

    @Test func yearVersionAndBuildStillComeFromTheInfo() {
        let other = AboutInfo(version: "1.2", build: "31", minimumOS: "27", builtYear: 2027, builtMonth: 3)
        #expect(AboutPage.footerLine(info: other, lang: "zh-Hans") == "© 2027 Smart Tally · 版本 1.2 (31)")
        #expect(AboutPage.footerLine(info: other, lang: "en") == "© 2027 Smart Tally · version 1.2 (31)")
    }
}
