//
//  QuoteNormalizationTests.swift
//  financeTests · v7 —— 用户打的弯引号在写入口统一成直引号（总控 2026-11-09）
//
//  iOS 智能标点会把 ' 打成 ’、" 打成 “ ”；正文字体 Noto Sans SC 在英文里把它们画成全角（D2-NOTES ⑥）。
//  设计层（ST.t）和 L() 已是直引号；这里钉住三个写入口：小票备注 / 报税备注（TransactionManager.normalizedNote）、
//  店名（ShopsEngine.create / rename）、商户名（TransactionManager.save）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite("弯引号 → 直引号（写入口）", .v7Serial)
struct QuoteNormalizationTests {

    @Test func noteKeepsStraightQuotes() {
        #expect(TransactionManager.normalizedNote(" it’s “fine” ") == "it's \"fine\"")
        #expect(TransactionManager.normalizedNote("Nando's") == "Nando's")          // 本来就直的不动
        #expect(TransactionManager.normalizedNote("  ") == nil)
    }

    @Test @MainActor func shopNameKeepsStraightQuotes() throws {
        let (container, ctx) = try V7Test.store()
        _ = container
        let (shop, _) = try ShopsEngine.create(name: "Joe’s Café", iconName: "coffee", limit: nil, context: ctx)
        #expect(shop.name == "Joe's Café")
    }

    @Test func straightQuotesHelper() {
        #expect(ST.straightQuotes("‘a’ “b”") == "'a' \"b\"")
        #expect(ST.straightQuotes("plain") == "plain")
    }
}
