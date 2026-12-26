//
//  StreetNamesTests.swift
//  financeTests · v7（1.1 · 题 342 / 文128–文131：街名全 App 一个叫法，读设置那一套 `CurrencyCatalog`）
//
//  胶囊 / 牌子（`StreetCopy`）、掌柜没联网时那一句（`KeeperCopy.draftExtras`）、新手引导（`OnboardingCopy`）原来各有一套叫法；
//  现在中文都是 `CurrencyCatalog.nameZh`、英文都是 `shortNameEn`（胶囊 / 牌子首字母大写、掌柜那句小写）。常用 8 种一个字不变。
//
import Foundation
import Testing
@testable import finance

@Suite(.v7Serial)
@MainActor
struct StreetNamesTests {

    /// 常用 8 种：中英一个字不许变（改前的叫法逐字）。
    static let common: [(code: String, zh: String, en: String)] = [
        ("GBP", "英镑", "Pound"), ("JPY", "日元", "Yen"), ("EUR", "欧元", "Euro"), ("USD", "美元", "Dollar"),
        ("CNY", "人民币", "Yuan"), ("HKD", "港币", "HK dollar"), ("CHF", "瑞郎", "Franc"), ("KRW", "韩元", "Won"),
    ]

    @Test("常用 8 种的街名一个字没变（StreetCopy.currencyName、引导里的叫法，中英）", arguments: common)
    func theEightCommonOnesAreUnchanged(_ c: (code: String, zh: String, en: String)) {
        #expect(StreetCopy.currencyName(c.code) == StreetCopy.CurrencyName(zh: c.zh, en: c.en), "\(c.code)")
        #expect(OnboardingCopy.currencyName(c.code, lang: "zh-Hans") == c.zh, "\(c.code)")
        #expect(OnboardingCopy.currencyName(c.code, lang: "en") == c.en, "\(c.code) 引导的英文保持原样")
        #expect(KeeperCopy.currencyStreet(c.code, "zh-Hans") == c.zh + "街", "\(c.code)")
    }

    @Test("胶囊：主街和别的街（中英）")
    func chips() {
        #expect(StreetCopy.streetChip(code: "AUD", isHome: true, since: nil, lang: "zh-Hans") == "A$ 澳元街")
        #expect(StreetCopy.streetChip(code: "AUD", isHome: false, since: "10.03", lang: "zh-Hans") == "A$ 澳元街 · 10.03 起")
        #expect(StreetCopy.streetChip(code: "AUD", isHome: false, since: "10.03", lang: "en") == "A$ Aussie dollar · from 10.03")
        #expect(StreetCopy.streetChip(code: "SEK", isHome: true, since: nil, lang: "zh-Hans") == "SEK 瑞典克朗街")
        #expect(StreetCopy.streetChip(code: "SEK", isHome: true, since: nil, lang: "en") == "SEK Krona street")
        #expect(StreetCopy.streetChip(code: "THB", isHome: true, since: nil, lang: "zh-Hans") == "THB 泰铢街")
        #expect(StreetCopy.streetChip(code: "TWD", isHome: true, since: nil, lang: "zh-Hans") == "TWD 新台币街")
        let cad = StreetMoney.symbol("CAD").trimmingCharacters(in: .whitespaces)
        #expect(StreetCopy.streetChip(code: "CAD", isHome: false, since: "10.03", lang: "zh-Hans") == "\(cad) 加元街 · 10.03 起")
        #expect(StreetCopy.streetChip(code: "SGD", isHome: true, since: nil, lang: "en") == "SGD Singapore dollar street")
    }

    @Test("名字 = 代码 = 符号时只印一次（ARS：英文「ARS street」，中文有系统中文名）")
    func nameEqualsCodeIsPrintedOnce() {
        let sym = StreetMoney.symbol("ARS").trimmingCharacters(in: .whitespaces)
        let enHome = StreetCopy.streetChip(code: "ARS", isHome: true, since: nil, lang: "en")
        let enAway = StreetCopy.streetChip(code: "ARS", isHome: false, since: "10.03", lang: "en")
        if sym == "ARS" {
            #expect(enHome == "ARS street" && enAway == "ARS · from 10.03", "\(enHome) / \(enAway)")
        } else {
            #expect(enHome == "\(sym) ARS street" && enAway == "\(sym) ARS · from 10.03", "\(enHome) / \(enAway)")
        }
        #expect(StreetCopy.streetChip(code: "ARS", isHome: true, since: nil, lang: "zh-Hans") == "\(sym) 阿根廷比索街")
    }

    @Test("牌子：第一行、第三行（中英）")
    func plaques() {
        let zh = StreetCopy.plaqueForeign(symbol: "A$", name: StreetCopy.currencyName("AUD"), since: "10.03", days: 5, receipts: 23, seals: 5,
                                          homeSymbol: "SEK", homeName: StreetCopy.currencyName("SEK"), lang: "zh-Hans")
        #expect(zh == ["A$ 澳元街 · SINCE 10.03 · 5 天", "23 张 · 5 封", "瑞典克朗街照常"])
        let en = StreetCopy.plaqueForeign(symbol: "A$", name: StreetCopy.currencyName("AUD"), since: "10.03", days: 5, receipts: 23, seals: 5,
                                          homeSymbol: "£", homeName: StreetCopy.currencyName("GBP"), lang: "en")
        #expect(en == ["A$ AUSSIE DOLLAR STREET · SINCE 10.03 · 5 days", "23 receipts · 5 seals", "£ street as usual"])
        let ars = StreetCopy.plaqueForeign(symbol: "ARS", name: StreetCopy.currencyName("ARS"), since: "10.03", days: 1, receipts: 1, seals: 0,
                                           homeSymbol: "£", homeName: StreetCopy.currencyName("GBP"), lang: "en")
        #expect(ars[0] == "ARS STREET · SINCE 10.03 · 1 day", "\(ars[0])")
    }

    @Test("掌柜没联网时那一句（文130）：中文 / 英文都用设置那一套")
    func keeperLine() {
        func line(_ code: String, _ lang: String) -> String {
            KeeperCopy.draftExtras(stickers: [], warrantyUntil: nil, foreign: code, day: nil, now: Date(), lateEntryStamps: true, lang)
        }
        #expect(line("HKD", "zh-Hans") == "记在港币街。")
        #expect(line("AUD", "zh-Hans") == "记在澳元街。")
        #expect(line("CHF", "zh-Hans") == "记在瑞郎街。")
        #expect(line("JPY", "en") == "Goes on the yen street.")
        #expect(line("AUD", "en") == "Goes on the Aussie dollar street.")
        #expect(line("HKD", "en") == "Goes on the HK dollar street.")
        #expect(line("ARS", "en") == "Goes on the ARS street.")
    }

    @Test("新手引导（文131）：会变的 13 种中文换成设置那一套，英文全名不变")
    func onboarding() {
        let changed: [(String, String, String)] = [
            ("AED", "迪拉姆", "UAE Dirham"), ("AUD", "澳元", "Australian Dollar"), ("BRL", "雷亚尔", "Brazilian Real"),
            ("CAD", "加元", "Canadian Dollar"), ("HUF", "福林", "Hungarian Forint"), ("IDR", "印尼盾", "Indonesian Rupiah"),
            ("ILS", "谢克尔", "Israeli New Shekel"), ("INR", "卢比", "Indian Rupee"), ("MOP", "澳门元", "Macanese Pataca"),
            ("MYR", "马币", "Malaysian Ringgit"), ("PLN", "兹罗提", "Polish Zloty"), ("TRY", "里拉", "Turkish Lira"), ("ZAR", "兰特", "South African Rand"),
        ]
        for (code, zh, _) in changed {
            #expect(OnboardingCopy.currencyName(code, lang: "zh-Hans") == zh, "\(code)")
            // 英文照原来：系统的英文名（改前后同一个函数，不是胶囊的短名）
            #expect(OnboardingCopy.currencyName(code, lang: "en") == (Locale(identifier: "en_GB").localizedString(forCurrencyCode: code) ?? code), "\(code)")
        }
        #expect(OnboardingCopy.openButton("AUD", lang: "zh-Hans") == "开街 · 澳元街")
        #expect(OnboardingCopy.openButton("AUD", lang: "en") == "Open · A$ street")
        #expect(OnboardingCopy.chipTitle("AUD", selected: true, lang: "zh-Hans") == "A$ · 澳元")
        // 搜索跟着换来源：中文搜「澳元」、英文搜「australian」都找得到 AUD
        #expect(OnboardingCopy.currencyName("AUD", lang: "zh-Hans").lowercased().contains("澳元"))
        #expect(OnboardingCopy.currencyName("AUD", lang: "en").lowercased().contains("australian"))
    }
}
