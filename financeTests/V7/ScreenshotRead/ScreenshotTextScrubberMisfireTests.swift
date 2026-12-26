//
//  ScreenshotTextScrubberMisfireTests.swift
//  financeTests · v7 · 抹信息：审出来的几处误抹（2026-12-16，戊）
//
//  ① 越南盾和带字母的数（10000000d、12.500.000 d、125000000đ、12500000k）是金额，原样；
//  ② 标签后面的号码不把紧跟着的日期时间吃进去（号码抹掉、日期留下）；
//  ③ sin / fin / cc / cf 在别的语言里是普通词（Total sin IVA）：要大写或带冒号，而且后面紧跟号码才算标签；
//  ④ 标签后面「三个大写字母 + 数字」那条：IVA / VAT / GST 这类税名不算号码的开头；
//  ⑤ 两位年份的日期加时间（05-12-26 1430）原样；法国 / 丹麦的电话照旧抹。
//  全部走同步核心 `scrub(_:systemSpans:)`（纯规则，Mac 上确定）。号码、金额一律编的。
//

import Testing
import Foundation
@testable import finance

private typealias Scrub = ScreenshotTextScrubber

private func scrubbed(_ text: String) -> String { Scrub.scrub(text, systemSpans: []).text }

@Suite("ScreenshotTextScrubber：误抹（越南盾 / 标签后的日期 / 缩写词 / 税名 / 两位年份）")
struct ScreenshotTextScrubberMisfireTests {

    @Test("越南盾和带字母的数 → 原样", arguments: [
        "Tổng cộng 10000000d", "Tổng cộng: 12.500.000 d", "Tổng 125000000đ", "Total 12500000k",
        // 自己想的
        "Thanh toán 2500000đ", "Tổng cộng: 8.400.000 đ", "Total 960000k",
    ])
    func dongAndLetterSuffixedAmountsStay(_ line: String) {
        #expect(scrubbed(line) == line, "\(line) → \(scrubbed(line))")
    }

    /// 智利身份证（RUT）末位就是 K：`d` / `k` 只认小写、紧挨着数字才是金额后缀，大写 K、带连字符的都是证件号。
    @Test("智利身份证末位 K（大写 / 带连字符）→ 抹，越南盾 d / k 小写紧挨数字 → 原样", arguments: [
        ("RUT 12345678-K", true), ("RUT 12345678-k", true), ("RUT 12.345.678-K", true), ("RUT 12345678K", true),
        ("RUT 22345678-K", true),
        ("12345678-K", true), ("12345678-k", true), ("12.345.678-K", true), ("12345678K", true),
        ("Total 1250000000K", true), ("Tổng 1000000000D", true),   // d / k 只认小写：大写的不是金额后缀
        ("Tổng cộng 10000000d", false), ("Total 12500000k", false), ("Tổng 125000000đ", false), ("Tổng cộng: 12.500.000 d", false),
        ("Tổng 125000000Đ", false),
        // 智利身份证（RUT）：点分的末位数字或 K（不分大小写）、不带点的末位只收 K
        ("12.345.678-k", true), ("12.345.678-5", true), ("9.876.543-K", true), ("9876543-K", true), ("12345678-k", true),
        ("1.250.000 - 5%", false), ("Total 1.250.000", false), ("2.500.000-", false), ("12.500.000", false),
    ])
    func chileanIdEndingInKIsScrubbed(_ line: String, _ scrubbedOut: Bool) {
        let out = scrubbed(line)
        if scrubbedOut { #expect(out != line && out.contains("[") , "\(line) → \(out)") } else { #expect(out == line, "\(line) → \(out)") }
    }

    @Test("标签后的号码抹掉、紧跟着的日期时间留下", arguments: [
        ("Member ID 123456 05/12/2026 14:30", "Member ID [number] 05/12/2026 14:30"),
        ("Account no. 4455667 2026-12-05", "Account no. [number] 2026-12-05"),
        ("Member no. 1234567 12 Dec 2026", "Member no. [number] 12 Dec 2026"),
        // 自己想的
        ("Member ID 7654321 11/11/2026 09:05", "Member ID [number] 11/11/2026 09:05"),
        ("Account no. 9988776 2026-11-30", "Account no. [number] 2026-11-30"),
        ("Member no. 3344556 3 Nov 2026", "Member no. [number] 3 Nov 2026"),
    ])
    func labelNumberKeepsTheDateAfterIt(_ input: String, _ expected: String) {
        #expect(scrubbed(input) == expected, "\(input) → \(scrubbed(input))")
    }

    @Test("sin / fin / cc / cf 是别的语言的普通词 → 原样", arguments: [
        "Total sin IVA 125000", "TOTAL SIN IVA 125000", "sin 125000", "Total fin de mes 125000", "cc 125000 pesos",
        // 自己想的
        "Subtotal sin impuestos 48000", "Precio fin 99000", "cf 45000 pesos",
    ])
    func everydayWordsAreNotLabels(_ line: String) {
        #expect(scrubbed(line) == line, "\(line) → \(scrubbed(line))")
    }

    @Test("真的 SIN / FIN / CC / CF 标签照旧抹", arguments: [
        "SIN 046 454 286", "SIN: 046 454 286", "CC: 12345678", "FIN S1234567D", "C.F. RSSMRA85T10A562S",
        // 自己想的
        "SIN: 123 456 782", "CC: 87654321", "CF: RSSMRA85T10A562S",
    ])
    func realLabelsAreStillScrubbed(_ line: String) {
        #expect(scrubbed(line) != line, "\(line) → \(scrubbed(line))")
    }

    @Test("标签后的号码后面接着的税名不算号码的一部分（税额那一行的数留着）", arguments: [
        "IVA", "TVA", "VAT", "GST", "PST", "HST", "TAX", "NET", "BTW", "MVA", "IGV", "ICE",
    ])
    func taxNamesAreNotNumberPrefixes(_ tax: String) {
        let input = "Account no. 123456 \(tax) 2100"
        #expect(scrubbed(input) == "Account no. [number] \(tax) 2100", "\(input) → \(scrubbed(input))")
    }

    @Test("证件号的长相（两位大写字母组 + 数字）照旧整块抹", arguments: [
        "Member ID QQ 123456 C", "ID card ABC 123456",
    ])
    func idShapesStillScrubbed(_ line: String) {
        #expect(!scrubbed(line).contains("123456"), "\(line) → \(scrubbed(line))")
    }

    @Test("两位年份的日期加时间 → 原样", arguments: [
        "05-12-26 1430", "05/12/26 1430", "26-12-05 1430", "Terminal 05-12-26 14 30",
        // 自己想的
        "Paid 31-01-27 0905", "Ref 31/01/27 2359", "Terminal 12-03-26 08 15",
    ])
    func twoDigitYearDateTimesStay(_ line: String) {
        #expect(scrubbed(line) == line, "\(line) → \(scrubbed(line))")
    }

    @Test("法国 / 丹麦的电话照旧抹", arguments: [
        "01 42 68 53 00", "01.42.68.53.00", "Tlf. 12-34-56-78",
        // 自己想的
        "Tél 01 45 67 89 01", "Tel. 04.91.23.45.67", "Tlf 87-65-43-21",
    ])
    func phonesAreStillScrubbed(_ line: String) {
        #expect(scrubbed(line) != line, "\(line) → \(scrubbed(line))")
    }
}
