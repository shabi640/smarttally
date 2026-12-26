//
//  ScreenshotTextScrubber+IdShapes.swift
//  finance · v7 · 抹信息：没有标签、但样子一看就是证件号的；字母数字混写的长串；日文地址
//
//  ## 一、证件号的「长相」（没标签也抹）
//   英国 NI（两个字母 + 6 位、可两两隔开 + A–D）· 西班牙 DNI（8 位 + 字母、点分写法）/ NIE（X Y Z + 7 位 + 字母）· 意大利 codice fiscale（16 位）·
//   台湾（字母 + 1 或 2 + 8 位）· 香港（1–2 个字母 + 6 位 + 括号校验位）· 新加坡 NRIC / FIN（S T F G M + 7 位 + 字母）·
//   巴西 CPF / CNPJ 的点横写法 · 美国 SSN `NNN-NN-NNNN` · 瑞典 / 丹麦 / 芬兰「生日 + 尾号」（生日要读得出月和日）。
//   写手凭各国官方示例和记忆列的，没联网核；校验位不验（只看长相）。
//
//  ## 二、字母数字混写、数字 8 位以上的一串 ⇒ 一律当号码抹
//   订单号、预订号、运单号、会员卡号、证件号都是这个样子，订单号被抹掉没有坏处。
//   例外：币种三字码 / 前缀紧挨着数字的金额（`IDR2500000000`、`1500000000VND`）、紧凑时间戳（`20261021T140533`）。
//
//  ## 三、日文地址
//   一行里有 `〒` + 邮编，或者「都道府県 + 市区町村 + 数字」⇒ 从 `〒` / 都道府县起到这一格（TAB 或行尾）的末尾抹成 `[address]`。
//
//  命中里证件号长相和混写长串是 `always: false`（和真金额 / 日期重叠就不抹）；日文地址 `always: true`（和中文地址同一做法）。
//

import Foundation

extension ScreenshotTextScrubber {

    // MARK: - 证件号长相

    private static let idShapeRegexes: [NSRegularExpression] = {
        let left = #"(?<![\p{L}\p{N}])"#
        let right = #"(?![\p{L}\p{N}])"#
        let birth6 = #"\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])"#
        let birth8 = #"(?:19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])"#
        let bodies: [String] = [
            #"[A-Z]{2}(?:[ \-]?\d{2}){3}[ \-]?[A-D]"#,                        // 英国 NI
            #"\d{2}\.\d{3}\.\d{3}[\- ]?(?-i:[A-Z])"#,                          // 西班牙 DNI 点分（末尾字母只认大写：`12.500.000 d` 是越南盾）
            #"\d{8}\-?(?-i:[A-Z])"#,                                            // 西班牙 DNI（末尾字母只认大写：`10000000d` 是越南盾）
            #"(?<![.,])\d{1,2}\.\d{3}\.\d{3}-[\dK](?![.,]?[\p{L}\p{N}])"#,        // 智利 RUT 点分（不分大小写；前后不紧挨点 / 逗号 / 数字 / 字母，句末的点不算）
            #"(?<![.,])\d{7,8}-K"#,                                            // 智利 RUT 不带点（只收末位 K，末位是数字的会碰到别的号码）
            #"[XYZ][\- ]?\d{7}[\- ]?[A-Z]"#,                                    // 西班牙 NIE
            #"[A-Z]{6}\d{2}[A-EHLMPR-T]\d{2}[A-Z]\d{3}[A-Z]"#,                 // 意大利 codice fiscale
            #"[A-Z][12]\d{8}"#,                                                 // 台湾
            #"[A-Z]{1,2}\d{6}\([0-9A]\)"#,                                      // 香港
            #"[STFGM]\d{7}[A-Z]"#,                                              // 新加坡
            #"\d{3}\.\d{3}\.\d{3}\-\d{2}"#,                                     // CPF
            #"\d{2}\.\d{3}\.\d{3}/\d{4}\-\d{2}"#,                               // CNPJ
            #"\d{3}\-\d{2}\-\d{4}"#,                                            // SSN
            birth8 + #"[\-+]\d{4}"#,                                            // 瑞典 8 位生日
            birth6 + #"[\-+]\d{4}"#,                                            // 瑞典 / 丹麦 6 位生日
            birth6 + #"[\-+A]\d{3}[0-9A-Y]"#,                                   // 芬兰
        ]
        return bodies.compactMap { (body: String) -> NSRegularExpression? in
            try? NSRegularExpression(pattern: left + "(?:" + body + ")" + right, options: [.caseInsensitive])
        }
    }()

    // MARK: - 字母数字混写

    /// 币种三字码（`currencyCodes`）和几个前缀写法：紧挨着数字的是金额，不抹。
    private static let mixedCurrencyAffixes: Set<String> = Set(currencyCodes.map { (code: String) -> String in code.lowercased() })
        .union(["rp", "rm", "kr", "tl", "us", "hk", "nt", "mx", "r"])

    /// 只当后缀的金额记号：越南盾的 `d` / `đ`（`Đ`）、`k`（千）——`10000000d`、`12500000k`。必须紧挨着数字（中间没有连字符：`12345678-K` 是智利身份证），
    /// `d` / `k` 只认小写（`12345678K` 末位大写是身份证）。（西班牙 DNI 末尾的字母只认大写，见 `idShapeRegexes`。）
    private static let mixedMoneySuffixes: Set<String> = ["d", "đ", "Đ", "k"]

    private static let compactTimestampRegex: NSRegularExpression? =
        try? NSRegularExpression(pattern: #"^\d{4}-?\d{2}-?\d{2}T\d{2,6}Z?$"#, options: [.caseInsensitive])

    private static func isJoiner(_ c: UInt16) -> Bool { c == 0x2D || c == 0x5F }

    /// 一行里字母数字混写、数字 ≥ 8 位的段（段里的字母数字用 `-` / `_` 接起来也算一段）。
    private static func mixedAlnumSpans(units u: [UInt16], line: NSString, base: Int) -> [Hit] {
        var out: [Hit] = []
        let n = u.count
        var i = 0
        while i < n {
            guard isAlnumUnit(u[i]) else {
                i += 1
                continue
            }
            var j = i
            var digits = 0
            var letters = 0
            while j < n {
                if isAlnumUnit(u[j]) {
                    if isDigitUnit(u[j]) { digits += 1 } else { letters += 1 }
                    j += 1
                } else if isJoiner(u[j]) && j + 1 < n && isAlnumUnit(u[j + 1]) && j > i {
                    j += 1
                } else {
                    break
                }
            }
            let start = i
            let end = j
            i = max(end, i + 1)
            guard digits >= 8, letters >= 1 else { continue }
            // 前面紧挨着小数点 / 逗号 + 数字：是别的数的一截
            if start >= 2 && (u[start - 1] == 0x2E || u[start - 1] == 0x2C) && isDigitUnit(u[start - 2]) { continue }
            if end < n && (u[end] == 0x2E || u[end] == 0x2C) && end + 1 < n && isDigitUnit(u[end + 1]) { continue }
            let token = String(decoding: u[start..<end], as: UTF16.self)
            let whole = NSRange(location: 0, length: (token as NSString).length)
            if let re = compactTimestampRegex, re.firstMatch(in: token, range: whole) != nil { continue }
            if mixedIsMoneyWithCurrencyAffix(token) { continue }
            if mixedStartsWithAnEmailOrURLPart(u, start: start, end: end) { continue }
            out.append(Hit(start: base + start, end: base + end, kind: .number, always: false))
        }
        return out
    }

    /// 全是「币种前缀 + 数字」或「数字 + 币种后缀」（`IDR2500000000`、`1500000000VND`、`Rp1234567890`）：金额。
    private static func mixedIsMoneyWithCurrencyAffix(_ token: String) -> Bool {
        let units = Array(token.utf16)
        var a = 0
        while a < units.count && !isDigitUnit(units[a]) { a += 1 }
        var b = units.count
        while b > a && !isDigitUnit(units[b - 1]) { b -= 1 }
        let prefix = String(decoding: units[0..<a], as: UTF16.self).lowercased()
        let rawSuffix = String(decoding: units[b..<units.count], as: UTF16.self)
        let suffix = rawSuffix.lowercased()
        // 中间只有数字（可有 `-` `_`）才是「前缀 / 后缀 + 数字」
        for k in a..<b where !(isDigitUnit(units[k]) || isJoiner(units[k])) { return false }
        if !prefix.isEmpty && suffix.isEmpty { return mixedCurrencyAffixes.contains(prefix) }
        if prefix.isEmpty && !suffix.isEmpty { return mixedCurrencyAffixes.contains(suffix) || mixedMoneySuffixes.contains(rawSuffix) }
        return false
    }

    /// 邮箱 / 网址里的一截（前面紧挨 `@` 或 `/`、后面紧挨 `.` + 字母）：邮箱和网址不归这条管。
    private static func mixedStartsWithAnEmailOrURLPart(_ u: [UInt16], start: Int, end: Int) -> Bool {
        if start > 0 && u[start - 1] == 0x40 { return true }
        if end + 1 < u.count && u[end] == 0x2E && isAlnumUnit(u[end + 1]) && start > 0 && u[start - 1] == 0x40 { return true }
        return false
    }

    // MARK: - 入口

    /// 证件号长相 + 混写长串（偏移是整段文字里的）。
    static func idShapeHits(lines: [String], lineUnits: [[UInt16]], starts: [Int]) -> [Hit] {
        var out: [Hit] = []
        for index in lineUnits.indices {
            let u = lineUnits[index]
            if u.count < 8 { continue }
            let line = lines[index]
            let ns = line as NSString
            let full = NSRange(location: 0, length: ns.length)
            for re in idShapeRegexes {
                for m in re.matches(in: line, range: full) {
                    // 点分的智利身份证末位是 K（`9.876.543-K`）：金额不会这么写，总是抹（不然 `9.876.543` 会被当成金额放过）。
                    let hit = ns.substring(with: m.range)
                    let alwaysK = hit.range(of: #"^\d{1,2}\.\d{3}\.\d{3}-[Kk]$"#, options: .regularExpression) != nil
                    out.append(Hit(start: starts[index] + m.range.location, end: starts[index] + m.range.location + m.range.length,
                                   kind: .number, always: alwaysK))
                }
            }
            out += mixedAlnumSpans(units: u, line: ns, base: starts[index])
        }
        return out
    }

    // MARK: - 日文地址

    private static let japaneseKana = #"\p{Han}\p{Hiragana}\p{Katakana}ー"#

    private static let japanesePostcodeRegex: NSRegularExpression? =
        try? NSRegularExpression(pattern: #"〒[ ]?\d{3}[\-ー‐−]?\d{4}"#)

    private static let japaneseAddressRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?:北海道|東京都|京都府|大阪府|[\p{Han}]{2,3}県)["# + japaneseKana + #"]{1,12}?[市区町村郡]["# + japaneseKana + #"0-9\-ー‐−丁目番地号条]*\d"#)

    /// 日文地址：`〒` 起（有邮编）或「都道府県 + 市区町村 + 数字」起，到这一格（TAB）或行尾为止，抹成一个 `[address]`。
    static func japaneseAddressHits(lines: [String], lineUnits: [[UInt16]], starts: [Int]) -> [Hit] {
        var out: [Hit] = []
        for index in lineUnits.indices {
            let u = lineUnits[index]
            if u.count < 6 { continue }
            let line = lines[index]
            let ns = line as NSString
            let full = NSRange(location: 0, length: ns.length)
            var from: Int? = nil
            if let re = japanesePostcodeRegex, let m = re.firstMatch(in: line, range: full) { from = m.range.location }
            if let re = japaneseAddressRegex, let m = re.firstMatch(in: line, range: full) {
                from = from.map { (f: Int) -> Int in min(f, m.range.location) } ?? m.range.location
            }
            guard let start = from else { continue }
            var end = u.count
            var k = start
            while k < u.count {
                if u[k] == 0x09 { end = k; break }
                k += 1
            }
            while end > start && isBlankUnit(u[end - 1]) { end -= 1 }
            if end > start { out.append(Hit(start: starts[index] + start, end: starts[index] + end, kind: .address, always: true)) }
        }
        return out
    }
}
