//
//  CurrencyCatalog.swift
//  finance · v7 屏幕组 U7（设置 · 主币种）
//
//  主币种弹层的币种表与「XX 街」的叫法（纯函数，单测钉着）：
//  · 顺序：现在的主币种 → 已经有街的币种 → 常用的六种（53 屏「£ GBP / € EUR / $ USD / ¥ CNY / ¥ JPY / HK$」）
//    → `Locale.commonISOCurrencyCodes` 其余按代码字母序；去重。
//  · 中文街名：稿图「英镑街」「日元街」；常见币种用短名（港币、澳元……），其余退系统中文名（`Locale(zh-Hans)`）。
//  · 英文：主街用符号（16「Main currency · £ street」），别的街用小写短名（16「1 yen street」）—— 词典 i18n-en-1.js 292–293 行。
//  · 第六轮 R6B（UI-SPEC §3.25「草稿卡上的币种」§3.26 第 4 件，稿图 197–199 / 205，英文 i18n-en-10.js）：草稿卡大数底下、回执卡小字里印「码 + 名字」，
//    名字的写法收在 `draftCardName` / `receiptName` 这两处（中文 = `nameZh`；英文草稿卡 = 单数全名，英文回执小字 = 小写短名）。
//    设计 11-17 定了两处英文的写法（§3.26 第 4 件）：小字窄用短名（表里没有的只印码）；草稿卡宽用全名 = 系统英文名把最后一个词改小写。
//

import Foundation

enum CurrencyCatalog {

    /// 53 屏「主街的币种」那一排常用的。
    static let common = ["GBP", "EUR", "USD", "CNY", "JPY", "HKD"]

    /// 中文短名（不带「街」）。稿图出现过的两种（英镑、日元）+ 常见的几种；其余走系统中文名。
    private static let zhShort: [String: String] = [
        "GBP": "英镑", "JPY": "日元", "USD": "美元", "EUR": "欧元", "CNY": "人民币", "HKD": "港币",
        "TWD": "新台币", "MOP": "澳门元", "KRW": "韩元", "AUD": "澳元", "NZD": "新西兰元", "CAD": "加元",
        "CHF": "瑞郎", "SGD": "新加坡元", "THB": "泰铢", "MYR": "马币", "IDR": "印尼盾", "VND": "越南盾",
        "PHP": "菲律宾比索", "INR": "卢比", "AED": "迪拉姆", "TRY": "里拉", "SEK": "瑞典克朗",
        "NOK": "挪威克朗", "DKK": "丹麦克朗", "PLN": "兹罗提", "CZK": "捷克克朗", "HUF": "福林",
        "ISK": "冰岛克朗", "MXN": "墨西哥比索", "BRL": "雷亚尔", "ZAR": "兰特", "ILS": "谢克尔",
    ]

    /// 英文小写短名（16「1 yen street」的写法）。不在表里的用三字母码。
    private static let enShort: [String: String] = [
        "GBP": "pound", "JPY": "yen", "USD": "dollar", "EUR": "euro", "CNY": "yuan", "HKD": "HK dollar",
        "TWD": "NT dollar", "KRW": "won", "AUD": "Aussie dollar", "NZD": "NZ dollar", "CAD": "Canadian dollar",
        "CHF": "franc", "SGD": "Singapore dollar", "THB": "baht", "MYR": "ringgit", "IDR": "rupiah",
        "VND": "dong", "PHP": "peso", "INR": "rupee", "AED": "dirham", "TRY": "lira", "SEK": "krona",
        "NOK": "krone", "DKK": "krone", "PLN": "zloty", "CZK": "koruna", "HUF": "forint", "ISK": "króna",
        "MXN": "peso", "BRL": "real", "ZAR": "rand", "ILS": "shekel",
    ]

    static func normalized(_ code: String) -> String {
        code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// 「英镑」（没有短名的退系统中文名，再退三字母码）。
    static func nameZh(_ code: String) -> String {
        let c = normalized(code)
        if let s = zhShort[c] { return s }
        return Locale(identifier: "zh-Hans").localizedString(forCurrencyCode: c) ?? c
    }

    /// 「英镑街」
    static func streetZh(_ code: String) -> String { nameZh(code) + "街" }

    /// "yen"
    static func shortNameEn(_ code: String) -> String {
        let c = normalized(code)
        return enShort[c] ?? c
    }

    /// 英文草稿卡上的名字，稿图 197–199 点名的四种（i18n-en-10.js：人民币 → Chinese yuan、日元 → Japanese yen、欧元 → Euro；
    /// 「GBP 英镑」→ "GBP British pound" 在 198 的说明句里）。单数全名、只首字母大写。表外的走 `lowercasingLastWord(nameEn)`。
    private static let enDraftName: [String: String] = [
        "CNY": "Chinese yuan", "JPY": "Japanese yen", "EUR": "Euro", "GBP": "British pound",
    ]

    /// 草稿卡大数底下「码 + 名字」里的名字（第六轮 R6B，稿图 197 / 198 / 199）：中文 `nameZh`（人民币、日元、欧元、英镑…）；
    /// 英文单数全名：点名的四种写死（Chinese yuan / Japanese yen / Euro / British pound），表外的 = 系统英文名 `nameEn` 把最后一个词改小写
    /// （"Hong Kong Dollar" → "Hong Kong dollar"、"US Dollar" → "US dollar"；只有一个词的不动）。设计 11-17 定了这条规则（UI-SPEC §3.26 第 4 件）。
    /// 查不到名字、退成了码本身的回空串 —— 调用方只印码一次（不印「XYZ XYZ」）。
    static func draftCardName(_ code: String, lang: String) -> String {
        let c = normalized(code)
        let name = lang.hasPrefix("zh") ? nameZh(c) : (enDraftName[c] ?? lowercasingLastWord(nameEn(c)))
        return name == c ? "" : name
    }

    /// 回执卡小字里时刻后面那一截「JPY 日元」/ "JPY yen" 里的名字（第六轮 R6B，稿图 197 / 205）：中文同草稿卡；
    /// 英文 = 小写短名 `enShort`（yen / yuan / euro / pound…），**短名表里没有的回空串**（调用方只印码；小字那一行窄，全名放不下）。
    /// 设计 11-17 定了（UI-SPEC §3.26 第 4 件）：回执小字用短名、草稿卡用全名，是有意的。查不到名字的回空串（同 `draftCardName`）。
    static func receiptName(_ code: String, lang: String) -> String {
        let c = normalized(code)
        guard !lang.hasPrefix("zh") else { return draftCardName(c, lang: lang) }
        let short = shortNameEn(c)
        return short == c ? "" : short
    }

    /// 把最后一个词改成小写（按空格切；只有一个词的原样）："Hong Kong Dollar" → "Hong Kong dollar"（单测钉）。
    static func lowercasingLastWord(_ s: String) -> String {
        guard let space = s.lastIndex(of: " ") else { return s }
        return String(s[...space]) + s[s.index(after: space)...].lowercased()
    }

    /// 英文全名（弹层列表的小字）："British Pound"。
    static func nameEn(_ code: String) -> String {
        let c = normalized(code)
        return Locale(identifier: "en_GB").localizedString(forCurrencyCode: c) ?? c
    }

    /// 符号（"£"；没有专用符号的就是三字母码）。
    static func symbol(_ code: String) -> String {
        STMoney.symbol(normalized(code)).trimmingCharacters(in: .whitespaces)
    }

    /// "£ street"（符号就是三字母码的：「CHF street」）。
    static func symbolStreetEn(_ code: String) -> String { "\(symbol(code)) street" }

    /// 弹层一行的大字：「£ GBP」（符号就是代码的只写一次：「CHF」）。
    static func title(_ code: String) -> String {
        let c = normalized(code)
        let s = symbol(c)
        return s == c ? c : "\(s) \(c)"
    }

    /// 弹层里的全部币种，顺序见文件头。
    static func ordered(home: String, streets: [String],
                        all: [String] = Locale.commonISOCurrencyCodes) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        func add(_ code: String) {
            let c = normalized(code)
            guard isKnown(c), !seen.contains(c) else { return }
            seen.insert(c)
            out.append(c)
        }
        add(home)
        streets.forEach(add)
        common.forEach(add)
        all.map(normalized).sorted().forEach(add)
        return out
    }

    /// 搜索：代码、符号、中文名、英文名任一包含（不分大小写）。空查询 = 全部。
    static func matches(_ code: String, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        let c = normalized(code)
        let hay = [c, symbol(c), nameZh(c), nameEn(c), shortNameEn(c)].map { $0.lowercased() }
        return hay.contains { $0.contains(q) }
    }

    /// 写进设置前的校验：和 `HomeCurrency.set` 同一道判据（`DraftAudit.isKnownCurrencyCode`），列表里只出现写得进去的。
    static func isKnown(_ code: String) -> Bool {
        DraftAudit.isKnownCurrencyCode(normalized(code))
    }
}
