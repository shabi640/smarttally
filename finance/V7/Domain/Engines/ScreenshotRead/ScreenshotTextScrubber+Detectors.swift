//
//  ScreenshotTextScrubber+Detectors.swift
//  finance · v7 · 抹信息：纯规则那几类的认法（邮箱、IBAN、长串数字、按标签的号码、兜底的电话）
//
//  系统的 DataDetection 那一半（电话、地址、付款账号）在 `ScreenshotTextScrubber.systemSpans(in:)`；这里的写法
//  一行一行、在 UTF-16 单元上逐个字符扫，不依赖系统、不依赖模拟器，Mac 上是纯函数。
//  每个认法返回的 `Hit` 偏移是**相对这一行**的，`lineSpans` 统一加上行首偏移。
//
//  ⚠️ 这个文件里没有一处读 / 写磁盘、没有 print、没有面包屑：抹完的字只在内存里（`ScreenshotTextScrubber` 文件头第 6 条）。
//

import Foundation

extension ScreenshotTextScrubber {

    // MARK: - UTF-16 单元小工具

    static func isDigitUnit(_ c: UInt16) -> Bool { c >= 0x30 && c <= 0x39 }

    static func isAlnumUnit(_ c: UInt16) -> Bool {
        (c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A)
    }

    /// 「一个空格」的四种写法：普通空格、不间断空格、窄不间断空格、细空格（和 `DraftAudit.moneyMentions` 的 `thousandsSpaces` 同一集）。
    /// ⚠️ TAB 不在里面：TAB 是识字块与块之间的分隔，数字隔着 TAB 就不是同一串。
    static func isSoftSpaceUnit(_ c: UInt16) -> Bool {
        c == 0x20 || c == 0xA0 || c == 0x202F || c == 0x2009
    }

    /// 段首段尾要修掉的空白：空格四种 + TAB。
    static func isBlankUnit(_ c: UInt16) -> Bool { isSoftSpaceUnit(c) || c == 0x09 }

    static func allDigitUnits(_ u: [UInt16], from: Int, to: Int) -> Bool {
        var i = from
        while i < to {
            if !isDigitUnit(u[i]) { return false }
            i += 1
        }
        return true
    }

    /// `u[j]` 是 `.` 或 `,`，后面恰好 1~2 位数字、再后面不是数字：`j` 前面那一组数字是「带小数的金额」的整数部分。
    /// 数字串往右长的时候遇到它就停，免得把 `1178 12.50` 里的 `12` 吃进号码、留下 `.50`。
    static func followedByDecimalFraction(_ u: [UInt16], _ j: Int) -> Bool {
        guard j < u.count, u[j] == 0x2E || u[j] == 0x2C else { return false }
        var k = j + 1
        var digits = 0
        while k < u.count && isDigitUnit(u[k]) && digits < 3 {
            k += 1
            digits += 1
        }
        return digits >= 1 && digits <= 2
    }

    // MARK: - 一行里全部纯规则的认法

    /// 这一行里纯规则能认出来的所有该抹的段（偏移已加上 `base` = 这一行在整段文字里的起点）。
    static func lineSpans(_ line: String, units u: [UInt16], base: Int, regexes: ScrubLabelRegexes) -> [Hit] {
        var local: [Hit] = []
        local += emailSpans(in: line)
        local += ibanSpans(in: u)
        let phones = phoneSpans(in: line, units: u, regexes: regexes)
        local += longNumberSpans(in: u).filter { (long: Hit) -> Bool in
            !longRunIsPhonePlusPrintedDate(long, phones: phones, units: u)
        }
        local += labeledNumberSpans(in: line, units: u, regexes: regexes)
        local += phones
        return local.map { (s: Hit) -> Hit in
            Hit(start: s.start + base, end: s.end + base, kind: s.kind, always: s.always, labeledOnly: s.labeledOnly)
        }
    }

    // MARK: - 邮箱

    /// 邮箱的宽松写法：`…@….字母 {2,}`。`@` 两边各容许最多两个空白（识字常把 `anna.k@example.com` 读成 `anna.k @example.com`）。
    /// 域名的最后一段必须是字母：`3 @ 1.50`（三件、单价 1.50）不会被当成邮箱。
    /// 不吃句末的点：`…@example.com.` 抹到 `.com` 为止。
    /// 最后那个点后面识字可能多读出一个空格（`anna@example. com`，审查 P0-5）：点后可隔一个空格，再跟 2–24 个**小写**字母、后面不是字母；
    /// 只放宽最后这个点，所以 `Write to info@shop. Thanks` 不会把大写开头的 `Thanks` 吃进去。
    private static let emailPattern =
        #"[\p{L}\p{N}][\p{L}\p{N}._%+\-]{0,63}[ \t]{0,2}@[ \t]{0,2}[\p{L}\p{N}][\p{L}\p{N}\-]*(?:\.[\p{L}\p{N}\-]+)*(?:\.\p{L}{2,}|\. \p{Ll}{2,24}(?!\p{L}))"#

    /// 编好的邮箱正则（静态常量：每行都现编会在几万行的输入上白白编译几万次）。
    private static let emailRegex: NSRegularExpression? = try? NSRegularExpression(pattern: emailPattern)

    static func emailSpans(in line: String) -> [Hit] {
        guard line.contains("@"), let re = emailRegex else { return [] }
        let ns = line as NSString
        let full = NSRange(location: 0, length: ns.length)
        return re.matches(in: line, range: full).map { (m: NSTextCheckingResult) -> Hit in
            Hit(start: userNameStart(in: ns, matchStart: m.range.location), end: m.range.location + m.range.length,
                kind: .email, always: true)
        }
    }

    /// 用户名最多 64 个字（正则里的 `{0,63}`）：更长的，超出的那几个字会留在 `[email]` 前面（审查 P2-8）。
    /// 所以匹配到之后，往左把还连着的用户名字符（`[\p{L}\p{N}._%+\-]`）一起收进来：一格一格退，遇到第一个不是用户名字符的就停。
    /// 线性（总共每个字符最多被看一遍；各个匹配之间隔着 `@`，不是用户名字符，所以不会反复回头扫同一段）。
    private static func userNameStart(in ns: NSString, matchStart: Int) -> Int {
        var start = matchStart
        while start > 0 {
            let unit = ns.character(at: start - 1)
            var size = 1
            var scalarValue = UInt32(unit)
            if unit >= 0xDC00 && unit <= 0xDFFF {
                // 低位代理：和前一个高位代理合成一个字符（补充平面的汉字等）
                guard start >= 2 else { break }
                let high = ns.character(at: start - 2)
                guard high >= 0xD800 && high <= 0xDBFF else { break }
                scalarValue = 0x10000 + ((UInt32(high) - 0xD800) << 10) + (UInt32(unit) - 0xDC00)
                size = 2
            }
            guard let scalar = Unicode.Scalar(scalarValue), isUserNameScalar(scalar) else { break }
            start -= size
        }
        return start
    }

    private static func isUserNameScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x2E, 0x5F, 0x25, 0x2B, 0x2D: return true      // . _ % + -
        default: break
        }
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .decimalNumber, .letterNumber, .otherNumber:
            return true
        default:
            return false
        }
    }

    // MARK: - IBAN

    /// 各国 IBAN 的总长度（含国家码和两位校验码）。取自 SWIFT 的 IBAN 注册表，**写手没能联网逐国复核**；
    /// 只当「抓到几位为止」的上限、和「少几位也认」的下限用，抄错一国的后果 = 那一国的 IBAN 尾巴多吃或少吃一两位。
    /// 国家码不在表里的，按最长 34 位收、至少收到 15 位才认。
    static let ibanLengths: [String: Int] = [
        "AD": 24, "AE": 23, "AL": 28, "AT": 20, "AZ": 28, "BA": 20, "BE": 16, "BG": 22, "BH": 22, "BR": 29,
        "BY": 28, "CH": 21, "CR": 22, "CY": 28, "CZ": 24, "DE": 22, "DK": 18, "DO": 28, "EE": 20, "EG": 29,
        "ES": 24, "FI": 18, "FO": 18, "FR": 27, "GB": 22, "GE": 22, "GI": 23, "GL": 18, "GR": 27, "GT": 28,
        "HR": 21, "HU": 28, "IE": 22, "IL": 23, "IQ": 23, "IS": 26, "IT": 27, "JO": 30, "KW": 30, "KZ": 20,
        "LB": 28, "LC": 32, "LI": 21, "LT": 20, "LU": 20, "LV": 21, "MC": 27, "MD": 24, "ME": 22, "MK": 19,
        "MR": 27, "MT": 31, "MU": 30, "NL": 18, "NO": 15, "PK": 24, "PL": 28, "PS": 29, "PT": 25, "QA": 29,
        "RO": 24, "RS": 22, "SA": 24, "SC": 31, "SE": 24, "SI": 19, "SK": 24, "SM": 27, "TL": 23, "TN": 24,
        "TR": 26, "UA": 29, "VA": 22, "VG": 24, "XK": 20,
    ]

    /// IBAN 的样子：两个字母 + 两位数字开头，后面是字母数字，空格可有可无。两种收法：
    ///  · **国家码在注册表里**（`ibanLengths`；大小写都认：`nl91 abna …` 识字读成小写、混写也算）：按注册表长度收满即止，组距放宽——
    ///    字母数字之间可以隔 1–3 个空格、每一组不必正好 4 位（`NL91ABNA 0417 1643 00` 少一个空格、`NL91  ABNA …` 多一个空格）。
    ///    只收整组：下一组放不进剩下的长度、或后面紧跟「小数点 + 1~2 位」（`12,50` 是金额）就停，所以紧跟在 IBAN 后面的金额、币种代码、词不会被吃进来
    ///    （`NL91 ABNA 0417 1643 00 12,50` 抹到 `00` 为止）；
    ///  · **国家码不在表里**（只认大写）：老写法——空格只出现在「整 4 位的一组」后面，而且后面那一组不超过 4 位，按最长 34 位收、至少收到 15 位才认。
    /// 小写国家码只认表里有的国家：`it22`、`no15` 这类词不会因为长得像国家码就被当成 IBAN。
    /// 宽松收法还要求收到的字母数字里数字至少 `ibanMinimumDigits` 个（词也算字母数字：`GB12 FREE ITEMS WITH YOUR ORDER` 不是 IBAN）。
    /// 收不满的（折行、识字少读了几位）：知道国家时收到 `max(15, 长度 − 3)` 位也认；折行的另见 `ibanFoldedHits`。
    struct IbanCandidate {
        var end: Int
        var count: Int
        var digits: Int
        var cap: Int
        var known: Bool
    }

    /// 国家码在注册表里的 IBAN（宽松收法）收到的字母数字里，数字至少要有这么多个才认——否则 `GB12 FREE ITEMS WITH YOUR ORDER`、
    /// `at10 am the shop opens daily` 这类「国家码 + 两位数字 + 一串词」会被整段抹成 `[number]`。折行的两行合起来算。
    /// 依据：IBAN 的主体几乎都是数字。注册表里字母最多的几国——马耳他 MT（31 位，银行码 4 + 4 个字母另有 3–4 个字母，数字 17 个左右）、
    /// 卡塔尔 QA（29 位，数字 16 个左右）、英国 GB（22 位，6 个字母，数字 16 个）、荷兰 NL（18 位，6 个字母，数字 12 个）——数字都不少于 10 个。
    /// 这几个数是写手凭记忆数的，没联网核。副作用：收到最短长度（`max(15, 长度 − 3)`）的荷兰 IBAN 只有 9 个数字，会因此不认；
    /// 荷兰 IBAN 缺 3 位又接不上续行的情形，以前认、现在不认。
    static let ibanMinimumDigits = 10

    private static func isAsciiLetterUnit(_ c: UInt16) -> Bool {
        (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A)
    }

    /// `i` 处是不是 IBAN 的开头（两个字母 + 两位数字、前面不紧挨字母数字）；是就一路扫到收满或断开，给出收了多少。
    static func ibanCandidate(_ u: [UInt16], at i: Int) -> IbanCandidate? {
        let n = u.count
        guard i + 4 <= n else { return nil }
        let a = u[i]
        let b = u[i + 1]
        guard isAsciiLetterUnit(a), isAsciiLetterUnit(b), isDigitUnit(u[i + 2]), isDigitUnit(u[i + 3]) else { return nil }
        if i > 0 && isAlnumUnit(u[i - 1]) { return nil }
        let upperA: UInt16 = a >= 0x61 ? a - 0x20 : a
        let upperB: UInt16 = b >= 0x61 ? b - 0x20 : b
        let known = ibanLengths[String(decoding: [upperA, upperB], as: UTF16.self)]
        let isUpper = a < 0x61 && b < 0x61
        if known == nil && !isUpper { return nil }

        var j = i
        var count = 0
        var digits = 0
        var end = i
        if let cap = known {
            while j < n && count < cap {
                if isAlnumUnit(u[j]) {
                    count += 1
                    if isDigitUnit(u[j]) { digits += 1 }
                    j += 1
                    end = j
                    continue
                }
                var k = j
                while k < n && k - j < 3 && isSoftSpaceUnit(u[k]) { k += 1 }
                guard k > j, k < n, isAlnumUnit(u[k]) else { break }
                var g = k
                while g < n && isAlnumUnit(u[g]) { g += 1 }
                if count + (g - k) > cap || followedByDecimalFraction(u, g) { break }
                j = k
            }
            return IbanCandidate(end: end, count: count, digits: digits, cap: cap, known: true)
        }
        var group = 0
        while j < n && count < 34 {
            let c = u[j]
            if isAlnumUnit(c) {
                count += 1
                group += 1
                j += 1
                end = j
            } else if (c == 0x20 || c == 0xA0 || c == 0x202F) && j + 1 < n && isAlnumUnit(u[j + 1]) {
                if group != 4 { break }
                var k = j + 1
                var next = 0
                while k < n && isAlnumUnit(u[k]) {
                    k += 1
                    next += 1
                }
                if next > 4 { break }
                group = 0
                j += 1
            } else {
                break
            }
        }
        return IbanCandidate(end: end, count: count, digits: 0, cap: 34, known: false)
    }

    static func ibanSpans(in u: [UInt16]) -> [Hit] {
        var out: [Hit] = []
        let n = u.count
        var i = 0
        while i + 4 <= n {
            guard let c = ibanCandidate(u, at: i) else {
                i += 1
                continue
            }
            let minimumCount = c.known ? max(15, c.cap - 3) : 15
            if c.known && c.digits < ibanMinimumDigits {
                i += 1
                continue
            }
            if c.count >= minimumCount && (c.end >= n || !isAlnumUnit(u[c.end])) {
                out.append(Hit(start: i, end: c.end, kind: .number, always: true))
                i = c.end
                continue
            }
            i += 1
        }
        return out
    }

    /// 窄屏折行：这一行的 IBAN（国家码在表里）一直收到行尾还不够长，就接下一行开头的字母数字组，接到够长为止，两行各按行抹成一个记号
    /// （`IBAN GB29 NWBK 6016 1331⏎9268 19`、`FR76 3000 6000 0112⏎3456 7890 189`）。
    /// 续行很窄：下一行开头（只许先有空格）一组一组接，每组 1–4 个字母数字、至少一个数字、放得进剩下的长度、后面不紧跟「小数点 + 1~2 位」，
    /// 组间 1–3 个空格；遇到别的（`2 x Flat White` 里的 `x`、`Total`、金额）就停；两行合起来要收到 `max(15, 长度 − 3)` 位才认，认不了就两行都不动。
    /// 「4 位一组」是 IBAN 印刷格式（ISO 13616 的 4 位一组写法；写手凭记忆写的，没联网核）。
    static func ibanFoldedHits(lineUnits: [[UInt16]], starts: [Int]) -> [Hit] {
        var out: [Hit] = []
        var index = 0
        while index + 1 < lineUnits.count {
            let u = lineUnits[index]
            var i = 0
            while i + 4 <= u.count {
                guard let c = ibanCandidate(u, at: i), c.known else {
                    i += 1
                    continue
                }
                var tail = c.end
                while tail < u.count && isBlankUnit(u[tail]) { tail += 1 }
                if tail == u.count && c.count < c.cap {
                    var count = c.count
                    var digits = c.digits
                    var pieces: [(line: Int, start: Int, end: Int)] = []
                    var next = index + 1
                    var previousReachedEnd = true
                    while previousReachedEnd && next < lineUnits.count && next <= index + ibanMaxContinuationLines && count < c.cap,
                          let cont = ibanContinuation(lineUnits[next], limit: c.cap - count, accumulated: count) {
                        pieces.append((line: next, start: cont.start, end: cont.end))
                        count += cont.count
                        digits += cont.digits
                        previousReachedEnd = cont.reachesLineEnd
                        next += 1
                    }
                    if !pieces.isEmpty && count >= max(15, c.cap - 3) && digits >= ibanMinimumDigits {
                        out.append(Hit(start: starts[index] + i, end: starts[index] + c.end, kind: .number, always: true))
                        for piece in pieces {
                            out.append(Hit(start: starts[piece.line] + piece.start, end: starts[piece.line] + piece.end,
                                           kind: .number, always: true))
                        }
                    }
                }
                i = max(c.end, i + 1)
            }
            index += 1
        }
        return out
    }

    /// 折行最多接几行续行（三行 = 第一行 + 两行续行；`IBAN GB29 NWBK⏎6016 1331⏎9268 19`）。
    static let ibanMaxContinuationLines = 2

    /// 续行：开头（只许先有空格）一组一组接。`accumulated` = 前面已经收了几个字母数字。
    /// 头一组可以全是字母（银行码：`NL91⏎ABNA 0417 1643 00`），但只在已收的字母数字还不到 8 个时才许（`accumulated < 8`）；
    /// 别的组都要至少一个数字。`reachesLineEnd` = 收完之后这一行后面只剩空白（能接下一行续行的前提）。
    private static func ibanContinuation(_ u: [UInt16], limit: Int, accumulated: Int)
        -> (start: Int, end: Int, count: Int, digits: Int, reachesLineEnd: Bool)? {
        var j = 0
        while j < u.count && isSoftSpaceUnit(u[j]) { j += 1 }
        let start = j
        var end = j
        var count = 0
        var digits = 0
        var firstGroup = true
        while j < u.count {
            var g = j
            var groupDigits = 0
            while g < u.count && isAlnumUnit(u[g]) {
                if isDigitUnit(u[g]) { groupDigits += 1 }
                g += 1
            }
            let length = g - j
            let lettersAllowed = firstGroup && accumulated < 8
            if length < 1 || length > 4 || (groupDigits == 0 && !lettersAllowed) || count + length > limit
                || followedByDecimalFraction(u, g) { break }
            firstGroup = false
            count += length
            digits += groupDigits
            end = g
            j = g
            if count == limit { break }
            var k = j
            while k < u.count && k - j < 3 && isSoftSpaceUnit(u[k]) { k += 1 }
            guard k > j, k < u.count, isAlnumUnit(u[k]) else { break }
            j = k
        }
        guard count > 0 else { return nil }
        var rest = end
        while rest < u.count && isBlankUnit(u[rest]) { rest += 1 }
        return (start: start, end: end, count: count, digits: digits, reachesLineEnd: rest == u.count)
    }

    // MARK: - 卡号兜底：跨 TAB / 换行的数字组，过 Luhn（复核 P0-C）

    /// 一个数字组（3–6 位、前后不挨字母数字、不是小数 / 千分位的一截）。偏移是行内的。
    private struct CardGroup {
        var line: Int
        var start: Int
        var end: Int
        var digits: [Int]
    }

    private enum CardJoin { case space, tab, newline }

    /// 卡号兜底：一串数字组（先按每组 3–6 位收；成串之后只认卡号的印法，见 `isCardPrintingShape`），组间是 1–3 个空格、或一个 TAB（前后各可有空格）、或「这一行以这组结尾、下一行以下一组开头」的换行，
    /// 合起来 13–19 位、**过 Luhn 校验**、并且至少有一道缝是 TAB 或换行（只靠空格连着的 ≥ 12 位，`longNumberSpans` 本来就抹）⇒ 每一行里那一截各换成 `[number]`（`always`）。
    /// 带小数的组（`4.50`、`1,200`）本来就不是组，断开。
    ///
    /// 为什么要 Luhn：TAB 和换行是识字块与块之间的分隔，表格里一排整数（`1200⇥1350⇥1100⇥1475` 这样的金额、`Qty` 列、页码列）隔着 TAB 排开，
    /// 只看位数会把它们当卡号抹掉；卡号的最后一位是校验位，随机的一排数只有约十分之一能过。
    /// Luhn 挡不住的：那约十分之一照样会被抹（把一排不是卡号的整数抹成 `[number]`，模型看不到那几个数；真金额丢了会走 `realAmountsChanged`）；
    /// 以及 `2023⇥2024⇥2025⇥2026` 这种年份表头——它恰好过 Luhn（2023202420252026，复核者点名的例子，写手算过），所以另加一条：
    /// 每一组都是 4 位、数值都在 1900–2100 的不当卡号（真卡号四组都落在这个区间的概率约 2% 的四次方，可以不管）。
    static func cardChainHits(lineUnits: [[UInt16]], starts: [Int]) -> [Hit] {
        var groups: [CardGroup] = []
        for (line, u) in lineUnits.enumerated() {
            var i = 0
            while i < u.count {
                guard isDigitUnit(u[i]) else {
                    i += 1
                    continue
                }
                var j = i
                while j < u.count && isDigitUnit(u[j]) { j += 1 }
                let length = j - i
                let attachedBefore = i > 0 && isAlnumUnit(u[i - 1])
                let attachedAfter = j < u.count && isAlnumUnit(u[j])
                let decimalBefore = i >= 2 && (u[i - 1] == 0x2E || u[i - 1] == 0x2C) && isDigitUnit(u[i - 2])
                let decimalAfter = j + 1 < u.count && (u[j] == 0x2E || u[j] == 0x2C) && isDigitUnit(u[j + 1])
                if length >= 3 && length <= 6 && !attachedBefore && !attachedAfter && !decimalBefore && !decimalAfter {
                    var digits: [Int] = []
                    for k in i..<j { digits.append(Int(u[k]) - 0x30) }
                    groups.append(CardGroup(line: line, start: i, end: j, digits: digits))
                }
                i = j
            }
        }
        if groups.count < 2 { return [] }

        var out: [Hit] = []
        for first in 0..<(groups.count - 1) {
            var total = groups[first].digits.count
            var sawBreak = false
            var last = first
            while last + 1 < groups.count {
                guard let join = cardJoin(groups[last], groups[last + 1], lineUnits: lineUnits) else { break }
                total += groups[last + 1].digits.count
                if total > 19 { break }
                if join != .space { sawBreak = true }
                last += 1
                if sawBreak && total >= 13 && isCardPrintingShape(groups[first...last])
                    && cardLuhnPasses(groups[first...last]) && !isYearRow(groups[first...last]) {
                    out += cardChainSegments(groups[first...last], starts: starts)
                }
            }
        }
        return out
    }

    private static func cardJoin(_ a: CardGroup, _ b: CardGroup, lineUnits: [[UInt16]]) -> CardJoin? {
        if a.line == b.line {
            let u = lineUnits[a.line]
            var tabs = 0
            var spaces = 0
            var k = a.end
            while k < b.start {
                if u[k] == 0x09 {
                    tabs += 1
                } else if isSoftSpaceUnit(u[k]) {
                    spaces += 1
                } else {
                    return nil
                }
                k += 1
            }
            if tabs == 0 { return spaces >= 1 && spaces <= 3 ? .space : nil }
            if tabs == 1 { return spaces <= 6 ? .tab : nil }
            return nil
        }
        if b.line == a.line + 1 {
            let ua = lineUnits[a.line]
            let ub = lineUnits[b.line]
            var k = a.end
            while k < ua.count {
                if !isBlankUnit(ua[k]) { return nil }
                k += 1
            }
            k = 0
            while k < b.start {
                if !isBlankUnit(ub[k]) { return nil }
                k += 1
            }
            return .newline
        }
        return nil
    }

    /// 只认卡号的印法（领班定，第三轮收窄）：每组恰好 4 位（Visa / Mastercard / 银联 / Discover 的 4×4）；或者 Amex 的 4-6-5、Diners 的 4-6-4 两种整串样子；
    /// 而且第一组的首位是 2–6（发卡行首位：2 / 5 Mastercard、3 Amex / JCB / Diners、4 Visa、6 Discover / 银联；写手凭记忆的，没联网核）。
    /// 为什么要收窄：一列每行一个整数价格的小票（日元 / 韩元 / 台币常见，`1280⏎1500⏎2400⏎3600`，没有币种记号、不算真金额），
    /// 3–6 位的组换行也能接，滑窗取几段，总有一段碰巧过 Luhn，价格就被悄悄抹掉、不触发「金额变了」。只认卡号的印法，组长不对、首位不是 2–6 的（价格多从 1 起）不当卡号；
    /// 仍然挡不住的：首位 2–6、每行恰好 4 位的价格列（`2400⏎3600⏎4800⏎5200`）碰巧过 Luhn 的那约十分之一。
    private static func isCardPrintingShape(_ chain: ArraySlice<CardGroup>) -> Bool {
        guard let first = chain.first, let lead = first.digits.first, lead >= 2 && lead <= 6 else { return false }
        let lengths = chain.map { (group: CardGroup) -> Int in group.digits.count }
        if lengths.allSatisfy({ (length: Int) -> Bool in length == 4 }) { return true }
        return lengths == [4, 6, 5] || lengths == [4, 6, 4] || lengths == [4, 4, 4, 4, 3]     // 19 位银联卡号 4-4-4-4-3
    }

    private static func cardLuhnPasses(_ chain: ArraySlice<CardGroup>) -> Bool {
        var all: [Int] = []
        for group in chain { all += group.digits }
        var sum = 0
        for (offset, digit) in all.reversed().enumerated() {
            if offset % 2 == 1 {
                let doubled = digit * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            } else {
                sum += digit
            }
        }
        return sum % 10 == 0
    }

    private static func isYearRow(_ chain: ArraySlice<CardGroup>) -> Bool {
        for group in chain {
            if group.digits.count != 4 { return false }
            let value = group.digits[0] * 1000 + group.digits[1] * 100 + group.digits[2] * 10 + group.digits[3]
            if value < 1900 || value > 2100 { return false }
        }
        return true
    }

    /// 一条链按行切成 `Hit`：每一行里从这一行第一个组的开头到最后一个组的结尾。
    private static func cardChainSegments(_ chain: ArraySlice<CardGroup>, starts: [Int]) -> [Hit] {
        var out: [Hit] = []
        var current: (line: Int, start: Int, end: Int)?
        for group in chain {
            if var c = current, c.line == group.line {
                c.end = group.end
                current = c
            } else {
                if let c = current {
                    out.append(Hit(start: starts[c.line] + c.start, end: starts[c.line] + c.end, kind: .number, always: true))
                }
                current = (line: group.line, start: group.start, end: group.end)
            }
        }
        if let c = current {
            out.append(Hit(start: starts[c.line] + c.start, end: starts[c.line] + c.end, kind: .number, always: true))
        }
        return out
    }

    // MARK: - 12 位以上的一串数字

    /// 数字够 12 位的一串：卡号、国内银行账号、身份证、条码、长订单号。数字组之间可以隔 1–3 个字符，每个字符是
    /// 空格（四种写法）/ 短横 / 点 / 斜杠 里的一个（`4111  1111  1111  1111`、`1234 - 5678 - 9012`、`4111/1111/1111/1111` 都认；
    /// 出题说明 §5.5 判漏时组间许最多 3 个这类字符）。TAB 照旧断开，隔 4 个以上的也断开。
    ///
    /// 三道护栏，免得把金额吞进去（`17.05 12.19 18.24` 加起来正好 12 位数字，不是号码）：
    ///  · 一组数字后面紧跟「`.` 或 `,` + 1~2 位数字」= 它是一个带小数的金额的整数部分，**这一组不进号码**，串到这里就停；
    ///  · 小数点 / 千分位逗号后面的那一截不当起点；
    ///  · 串里要是夹着一个印着的日期（`2025-03-09 4471 1234 5678`），把日期剪出去，两头各自再数 12 位（日期不抹）。
    ///
    /// 两处放宽（审查 P0-3）：
    ///  · TAB 拆开的卡号：TAB 两边各是「两组以上、每组恰好 4 位」的数字块（`4111 1111⇥1111 1111`），才把 TAB 当成块与块之间的缝接上（`tabJoinLength`）；
    ///  · 识字把一位数字认成长得像的字母（`4111 l111 1111 1111`）：一组字母数字里只有一个这样的字母、其余全是数字、组长至少 3 时，当数字数（`digitView`）。
    static func longNumberSpans(in units: [UInt16]) -> [Hit] {
        let u = digitView(units)
        var out: [Hit] = []
        let n = u.count
        var i = 0
        while i < n {
            if !isDigitUnit(u[i]) {
                i += 1
                continue
            }
            if i >= 2 && (u[i - 1] == 0x2E || u[i - 1] == 0x2C) && isDigitUnit(u[i - 2]) {
                while i < n && isDigitUnit(u[i]) { i += 1 }
                continue
            }
            let start = i
            var j = i
            var digits = 0
            var end = i
            var consumed = i
            var segmentStart = i      // 当前这一截（没跨过 TAB 的）的起点
            while true {
                let groupStart = j
                while j < n && isDigitUnit(u[j]) { j += 1 }
                consumed = j
                if followedByDecimalFraction(u, j) { break }
                digits += j - groupStart
                end = j
                if let gap = runSeparatorLength(u, at: j) {
                    j += gap
                    continue
                }
                if let tab = tabJoinLength(u, segmentStart: segmentStart, at: j) {
                    j += tab
                    segmentStart = j
                    continue
                }
                break
            }
            if digits >= 12 {
                out += longRunPieces(u, start: start, end: end)
            }
            i = max(consumed, i + 1)
        }
        return out
    }

    /// 识字常把数字认成长得像的字母：`l` `I` `i` → 1，`O` `o` → 0，`S` `s` → 5，`B` → 8，`Z` `z` → 2。
    /// 写手凭记忆列的常见混淆，没拿真识别结果量过。
    private static func lookAlikeDigit(_ c: UInt16) -> UInt16? {
        switch c {
        case 0x6C, 0x49, 0x69: return 0x31
        case 0x4F, 0x6F: return 0x30
        case 0x53, 0x73: return 0x35
        case 0x42: return 0x38
        case 0x5A, 0x7A: return 0x32
        default: return nil
        }
    }

    /// 给「数一数够不够 12 位」用的副本（偏移不变）：一组字母数字（连续的字母 / 数字）长度 ≥ 3、里面**恰好一个**字母、其余全是数字、
    /// 而且这个字母是上面那几个之一 ⇒ 把它换成对应的数字。`Total 1O items` 里的 `1O` 只有 2 位，不换。
    static func digitView(_ u: [UInt16]) -> [UInt16] {
        var view = u
        var i = 0
        while i < u.count {
            if !isAlnumUnit(u[i]) {
                i += 1
                continue
            }
            var j = i
            var letters = 0
            var letterAt = -1
            while j < u.count && isAlnumUnit(u[j]) {
                if !isDigitUnit(u[j]) {
                    letters += 1
                    letterAt = j
                }
                j += 1
            }
            if j - i >= 3 && letters == 1, let digit = lookAlikeDigit(u[letterAt]) { view[letterAt] = digit }
            i = j
        }
        return view
    }

    /// `j` 处（前面可有最多 3 个空格）是一个 TAB（后面也可有最多 3 个空格），TAB 左边这一截（`segmentStart` 到 `j`）和右边都是
    /// 「两组以上、每组恰好 4 位、组间一个空格或短横」的数字块 ⇒ 返回要跳过的长度（空格 + TAB + 空格）；否则 nil。
    /// 为什么两边都要 ≥ 8 位：合起来 ≥ 16 位 = 常见卡号长度（Visa / Mastercard 的 4×4）；两边只有一组 4 位的（`4111⇥1111⇥1111⇥1111`，
    /// 每块 4 位）还是断开，现有测试 `aTabOrFourOrMoreSeparatorCharactersBreakTheRun` 钉着。右边的块后面不能再紧跟数字或「小数点 + 1~2 位」。
    private static func tabJoinLength(_ u: [UInt16], segmentStart: Int, at j: Int) -> Int? {
        var k = j
        while k < u.count && k - j < 3 && isSoftSpaceUnit(u[k]) { k += 1 }
        guard k < u.count, u[k] == 0x09 else { return nil }
        k += 1
        var m = k
        while m < u.count && m - k < 3 && isSoftSpaceUnit(u[m]) { m += 1 }
        guard let leftEnd = fourDigitBlockEnd(u, from: segmentStart), leftEnd == j,
              let rightEnd = fourDigitBlockEnd(u, from: m) else { return nil }
        if rightEnd < u.count && isDigitUnit(u[rightEnd]) { return nil }
        if followedByDecimalFraction(u, rightEnd) { return nil }
        return m - j
    }

    /// `from` 起一块「两组以上、每组恰好 4 位数字、组间一个空格或短横」的数字，返回块的结束位置；不是就 nil。
    private static func fourDigitBlockEnd(_ u: [UInt16], from: Int) -> Int? {
        var p = from
        var groups = 0
        while p + 4 <= u.count && allDigitUnits(u, from: p, to: p + 4) {
            groups += 1
            p += 4
            if p < u.count && isDigitUnit(u[p]) { return nil }
            if p + 1 < u.count && (isSoftSpaceUnit(u[p]) || u[p] == 0x2D) && isDigitUnit(u[p + 1]) {
                p += 1
            } else {
                break
            }
        }
        return groups >= 2 ? p : nil
    }

    private static func isRunSeparator(_ c: UInt16) -> Bool {
        isSoftSpaceUnit(c) || c == 0x2D || c == 0x2E || c == 0x2F
    }

    /// `j` 处是 1–3 个组间分隔字符、后面紧跟数字 ⇒ 分隔符的长度；否则 nil（TAB、字母、隔了 4 个以上的都断开）。
    private static func runSeparatorLength(_ u: [UInt16], at j: Int) -> Int? {
        var k = j
        while k < u.count && k - j < 3 && isRunSeparator(u[k]) { k += 1 }
        guard k > j, k < u.count, isDigitUnit(u[k]) else { return nil }
        return k - j
    }

    /// 四位年的两种数字日期（静态常量，`longRunPieces` 每串都要用）。
    private static let longRunDateRegexes: [NSRegularExpression] =
        [#"\d{4}[-./]\d{1,2}[-./]\d{1,2}(?!\d)"#, #"\d{1,2}[-./]\d{1,2}[-./]\d{4}(?!\d)"#].compactMap { (pattern: String) -> NSRegularExpression? in
            try? NSRegularExpression(pattern: pattern)
        }

    /// 一串 12 位以上的数字里剪掉印着的日期，剩下的各段里数字仍够 12 位的才抹。
    private static func longRunPieces(_ u: [UInt16], start: Int, end: Int) -> [Hit] {
        let piece = String(decoding: u[start..<end], as: UTF16.self)
        let ns = piece as NSString
        let whole = NSRange(location: 0, length: ns.length)
        var cuts: [NSRange] = []
        for re in longRunDateRegexes {
            for m in re.matches(in: piece, range: whole) {
                if !DraftAudit.printedDates(in: ns.substring(with: m.range)).isEmpty { cuts.append(m.range) }
            }
        }
        cuts.sort { (a: NSRange, b: NSRange) -> Bool in a.location < b.location }
        var pieces: [NSRange] = []
        var position = 0
        for cut in cuts where cut.location >= position {
            pieces.append(NSRange(location: position, length: cut.location - position))
            position = cut.location + cut.length
        }
        pieces.append(NSRange(location: position, length: ns.length - position))

        var out: [Hit] = []
        for p in pieces where p.length > 0 {
            let from = start + p.location
            let to = from + p.length
            var lo = from
            var hi = to
            while lo < hi && !isDigitUnit(u[lo]) { lo += 1 }
            while hi > lo && !isDigitUnit(u[hi - 1]) { hi -= 1 }
            var digits = 0
            var k = lo
            while k < hi {
                if isDigitUnit(u[k]) { digits += 1 }
                k += 1
            }
            if digits >= 12 {
                out.append(Hit(start: lo, end: hi, kind: .number, always: true))
            }
        }
        return out
    }

    // MARK: - 按标签抹的号码（题 500）

    /// 标签后面的那个「号码」怎么界定（单测两头钉：`ScreenshotTextScrubberLabelTests`）：
    ///
    /// 号码 = 紧跟在标签（和冒号 / 空白 / TAB / 可有可无的 `N°` `Nr.` `No.`）后面的**第一块**字母数字：
    ///  · 以 ASCII 字母或数字起头（`•` `*` 起头的遮住卡号不是号码；`£` `¥` 起头的金额也不是）；
    ///  · 同一块里可以有字母（西班牙 NIE / DNI 的字母、意大利 Codice fiscale 的 16 位字母数字、`NL123456789B01`）；
    ///  · 组与组之间可以隔一个 `-`（任何字母数字组）；隔一个空格 / `.` / `/` 的，只在前后两组都是纯数字时才连
    ///    （`219 846 053`、`12/345/67890`、`123.456.789-09`），`.` 后面那一组至少 3 位；
    ///  · 总共至少 5 个字母数字、其中至少 4 个数字（`Konto 2026`、`Account 12` 这种短的不抹）；最多收 40 个；
    ///  · **不是金额**：第一组后面紧跟「`.` 或 `,` + 1~2 位数字」就不是号码（`Conta⇥45,00`、`Account no.⇥12.50`）；
    ///  · **不是日期**：整块恰好是四位年的日期（`2026-11-06`、`06.11.2026`）就不抹；块以一个印着的日期开头（`10/12/2026 14:05`、`10/12/26`）也不抹；
    ///    日期后面紧跟数字的（`31/12/20234567`）不算日期；
    ///    例外：整块恰好 `NN-NN-NN`（短横）：两位年的 `07-01-16` 照抹——标签说它是分行号（英国分行号就长这样）；标签是 sort code / BSB 时，`NN/NN/NN`、`NN.NN.NN` 同样照抹。
    /// 8–11 位的短号码就靠这条抹掉；标签表列不全、没标签或标签被识字读错的，仍会漏（方案 §2.3a 第 1 条，所有者已知）。
    static func parseLabeledToken(_ u: [UInt16], from p: Int, sortCodeLabel: Bool = false) -> (start: Int, end: Int)? {
        let standard = parseLabeledTokenStandard(u, from: p, sortCodeLabel: sortCodeLabel)
        guard let extended = extendedLabeledEnd(u, from: p) else { return standard }
        if let standard, standard.end >= extended { return standard }
        return (start: p, end: extended)
    }

    /// 证件号的「长相」（`QQ 123456 C`、`943 476 5919`、`2123 45670 1`、`A123456(7)`、`CC 12345678 9 ZZ1`）：标准写法只许「数字组之间」隔空格，
    /// 这里放宽到：每一组是纯数字、或字母数字混写、或至多 2 个**大写**字母（`QQ`、`C`、`X`）；组间一个空格 / 短横 / 斜杠 / 点；组后可紧跟一个括号校验位 `(7)`。
    /// 小写的字母词（`levy`、`required`、`in`）和 3 个字母以上的词（`USD`、`TOTAL`）都不收，号码到这里为止；后面接「小数点 + 1~2 位」的组不收。
    /// 总共至少 5 个字母数字、其中至少 4 个数字，最多 40 个字符；以一个印着的日期开头的不算。
    private static func extendedLabeledEnd(_ u: [UInt16], from p: Int) -> Int? {
        let n = u.count
        guard p < n, isAlnumUnit(u[p]) else { return nil }
        var j = p
        var end = p
        var alnum = 0
        var digits = 0
        var groups = 0
        while groups < 10 && j < n && isAlnumUnit(u[j]) {
            var k = j
            var groupDigits = 0
            var upperLettersOnly = true
            while k < n && isAlnumUnit(u[k]) {
                if isDigitUnit(u[k]) { groupDigits += 1 } else if !(u[k] >= 0x41 && u[k] <= 0x5A) { upperLettersOnly = false }
                k += 1
            }
            let length = k - j
            if length > 12 { break }
            // 三个大写字母也收（波兰身份证 `ABC 123456`、澳洲医保基金 `EXF 0077 8899`），币种三字码除外
            let threeLetters = String(decoding: u[j..<k], as: UTF16.self)
            let isThreeLetterPrefix = length == 3 && upperLettersOnly
                && !ScreenshotTextScrubber.currencyCodes.contains(threeLetters) && !ScreenshotTextScrubber.taxNameWords.contains(threeLetters)
            if groupDigits == 0 && !(upperLettersOnly && length <= 2) && !isThreeLetterPrefix { break }
            if followedByDecimalFraction(u, k) { break }
            alnum += length
            digits += groupDigits
            end = k
            groups += 1
            if end - p > 40 { break }
            // 紧跟的括号校验位 `(7)` / `(A)`
            if end + 2 < n && u[end] == 0x28, end + 2 < n, isAlnumUnit(u[end + 1]), u[end + 2] == 0x29 {
                end += 3
                alnum += 1
                if isDigitUnit(u[end - 2]) { digits += 1 }
            }
            let separator = end < n ? u[end] : 0
            let isSeparator = isSoftSpaceUnit(separator) || separator == 0x2D || separator == 0x2F || separator == 0x2E
                || separator == 0x30FB || separator == 0xFF65     // 日文中点：保险证「记号・番号」的写法 `77-801・2345`
            guard isSeparator, end + 1 < n, isAlnumUnit(u[end + 1]) else { break }
            if isSoftSpaceUnit(separator), dateStartsAt(u, end + 1) { break }     // 号码后面空一格接着印的日期（`Member ID 123456 05/12/2026 14:30`）不并进号码
            j = end + 1
        }
        guard alnum >= 5, digits >= 4 else { return nil }
        if isFourDigitYearDate(String(decoding: u[p..<end], as: UTF16.self)) { return nil }
        if printedDateLength(u, at: p) != nil { return nil }
        return end
    }

    private static func parseLabeledTokenStandard(_ u: [UInt16], from p: Int, sortCodeLabel: Bool = false) -> (start: Int, end: Int)? {
        let n = u.count
        guard p < n, isAlnumUnit(u[p]) else { return nil }
        // 标签是「分行号」（sort code / BSB）：整块恰好 `NN/NN/NN`、`NN.NN.NN` 也抹（同短横写法；`Cuenta: 10/12/26` 这类标签不在此列，照旧当日期，复核 P2-3）。
        if sortCodeLabel, let end = slashedOrDottedSortCodeEnd(u, from: p) { return (start: p, end: end) }
        var j = p
        while j < n && isAlnumUnit(u[j]) { j += 1 }
        if followedByDecimalFraction(u, j) { return nil }
        var previousAllDigits = allDigitUnits(u, from: p, to: j)
        var end = j
        while j + 1 < n && isAlnumUnit(u[j + 1]) {
            let separator = u[j]
            let isHyphen = separator == 0x2D
            let isOther = isSoftSpaceUnit(separator) || separator == 0x2E || separator == 0x2F
            if !isHyphen && !isOther { break }
            if isOther && !previousAllDigits { break }
            if isSoftSpaceUnit(separator), dateStartsAt(u, j + 1) { break }       // 同上：号码后面空一格接着印的日期不并进号码
            var k = j + 1
            while k < n && isAlnumUnit(u[k]) { k += 1 }
            let groupAllDigits = allDigitUnits(u, from: j + 1, to: k)
            if isOther {
                if !groupAllDigits { break }
                if separator == 0x2E && k - (j + 1) < 3 { break }
            }
            if followedByDecimalFraction(u, k) { break }
            end = k
            j = k
            previousAllDigits = groupAllDigits
            if end - p > 40 { break }
        }
        var alnum = 0
        var digits = 0
        var idx = p
        while idx < end {
            if isAlnumUnit(u[idx]) {
                alnum += 1
                if isDigitUnit(u[idx]) { digits += 1 }
            }
            idx += 1
        }
        guard alnum >= 5, digits >= 4 else { return nil }
        if isFourDigitYearDate(String(decoding: u[p..<end], as: UTF16.self)) { return nil }
        // 以一个印着的日期开头的块不是号码（复核 P1-B：西 `cuenta`、荷 `rekening`、意 `conto`、波 `rachunek` 在餐馆小票上是「账单」，后面跟的是日期时间：
        // `CUENTA⏎10/12/2026 14:05`）。唯一例外：整块恰好是 `NN-NN-NN`（短横，英国分行号的样子，`Sort code 07-01-16` 照旧抹）。
        if printedDateLength(u, at: p) != nil && !isDashedSortCodeShape(u, from: p, to: end) { return nil }
        return (start: p, end: end)
    }

    /// 标签是不是分行号：sort code / sortcode / BSB。
    static func isSortCodeLabel(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("sort code") || lower.contains("sortcode") || lower.contains("bsb")
    }

    /// 恰好 `NN/NN/NN` 或 `NN.NN.NN`（两位数字，两处分隔符相同），后面不再接字母数字、也不再接「分隔符 + 数字」；是就返回结束位置。
    private static func slashedOrDottedSortCodeEnd(_ u: [UInt16], from p: Int) -> Int? {
        guard p + 8 <= u.count else { return nil }
        let separator = u[p + 2]
        guard separator == 0x2F || separator == 0x2E, u[p + 5] == separator else { return nil }
        for offset in [0, 1, 3, 4, 6, 7] where !isDigitUnit(u[p + offset]) { return nil }
        let end = p + 8
        if end < u.count {
            if isAlnumUnit(u[end]) { return nil }
            if (u[end] == 0x2F || u[end] == 0x2E || u[end] == 0x2D) && end + 1 < u.count && isDigitUnit(u[end + 1]) { return nil }
        }
        return end
    }

    /// 恰好 `NN-NN-NN`（两位数字、短横，三组）。
    private static func isDashedSortCodeShape(_ u: [UInt16], from: Int, to: Int) -> Bool {
        guard to - from == 8 else { return false }
        for offset in 0..<8 {
            let c = u[from + offset]
            if offset == 2 || offset == 5 {
                if c != 0x2D { return false }
            } else if !isDigitUnit(c) {
                return false
            }
        }
        return true
    }

    private static let fourDigitYearDateRegex: NSRegularExpression? =
        try? NSRegularExpression(pattern: #"^(?:\d{4}[-./]\d{1,2}[-./]\d{1,2}|\d{1,2}[-./]\d{1,2}[-./]\d{4})$"#)

    private static func isFourDigitYearDate(_ token: String) -> Bool {
        guard let re = fourDigitYearDateRegex else { return false }
        let full = NSRange(location: 0, length: (token as NSString).length)
        return re.firstMatch(in: token, range: full) != nil && !DraftAudit.printedDates(in: token).isEmpty
    }

    /// 标签后面要跳过的：空白、TAB、冒号（半角 / 全角）、等号、井号。
    static func isLabelGapUnit(_ c: UInt16) -> Bool {
        isSoftSpaceUnit(c) || c == 0x09 || c == 0x3A || c == 0xFF1A || c == 0x3D || c == 0x23
    }

    /// 标签和号码之间夹的一个小连接词（`NI number is QQ 123456 C`、`Steuer-ID ist 12 345 678 901`）：is / are / was / ist / est / es / er / är / jest / è，后面要有空白。
    static func skipConnectorWord(_ u: [UInt16], at p: Int) -> Int {
        let words: [[UInt16]] = ["is", "are", "was", "ist", "est", "es", "er", "är", "jest", "è"].map { (w: String) -> [UInt16] in Array(w.utf16) }
        for word in words {
            let end = p + word.count
            guard end < u.count, isSoftSpaceUnit(u[end]) else { continue }
            var matches = true
            for (offset, unit) in word.enumerated() {
                let c = u[p + offset]
                let lower = (c >= 0x41 && c <= 0x5A) ? c + 0x20 : c
                if lower != unit { matches = false; break }
            }
            if !matches { continue }
            if p > 0 && isAlnumUnit(u[p - 1]) { continue }
            var q = end
            while q < u.count && isLabelGapUnit(u[q]) { q += 1 }
            return q
        }
        return p
    }

    static func skipAfterLabel(_ u: [UInt16], from start: Int, in line: String, regexes: ScrubLabelRegexes) -> Int {
        var p = start
        while p < u.count && isLabelGapUnit(u[p]) { p += 1 }
        p = skipConnectorWord(u, at: p)
        if let prefix = regexes.numberPrefix, p < u.count,
           let m = prefix.firstMatch(in: line, options: [.anchored], range: NSRange(location: p, length: u.count - p)) {
            p = m.range.location + m.range.length
        }
        return p
    }

    /// 同一行里「标签 + 号码」：标签后面紧跟，或者隔着冒号 / 空白 / 一个 TAB（识字把标签和号码认成两块）。
    static func labeledNumberSpans(in line: String, units u: [UInt16], regexes: ScrubLabelRegexes) -> [Hit] {
        guard let search = regexes.numberSearch else { return [] }
        var out: [Hit] = []
        for m in search.matches(in: line, range: NSRange(location: 0, length: u.count)) {
            let p = skipAfterLabel(u, from: m.range.location + m.range.length, in: line, regexes: regexes)
            let label = (line as NSString).substring(with: m.range)
            let afterLabel = (line as NSString).substring(from: m.range.location + m.range.length).trimmingCharacters(in: .whitespaces)
            if isEverydayWordLabel(label, hasColon: afterLabel.hasPrefix(":") || afterLabel.hasPrefix("\u{FF1A}")) { continue }
            if let t = parseLabeledToken(u, from: p, sortCodeLabel: isSortCodeLabel(label)) {
                out.append(Hit(start: t.start, end: t.end, kind: .number, always: false, labeledOnly: true))
            }
        }
        return out
    }

    /// 标签单独一行、号码在下一行：这一行去掉空白、冒号、点之后**整行**就是一个号码标签，号码取下一行的第一块。
    static func labelOnlyLineSpans(lines: [String], lineUnits: [[UInt16]], starts: [Int],
                                   regexes: ScrubLabelRegexes) -> [Hit] {
        guard let lineOnly = regexes.numberLineOnly, lines.count > 1 else { return [] }
        var out: [Hit] = []
        var index = 0
        while index + 1 < lines.count {
            let units = lineUnits[index]
            let full = NSRange(location: 0, length: units.count)
            if units.count > 0 && lineOnly.firstMatch(in: lines[index], range: full) != nil
                && !isEverydayWordLabel(lines[index].trimmingCharacters(in: CharacterSet(charactersIn: ":\u{FF1A}.#= \t")),
                                        hasColon: lines[index].contains(":") || lines[index].contains("\u{FF1A}")) {
                let next = lineUnits[index + 1]
                var p = 0
                while p < next.count && isBlankUnit(next[p]) { p += 1 }
                if let t = parseLabeledToken(next, from: p, sortCodeLabel: isSortCodeLabel(lines[index])) {
                    out.append(Hit(start: starts[index + 1] + t.start, end: starts[index + 1] + t.end,
                                    kind: .number, always: false, labeledOnly: true))
                }
            }
            index += 1
        }
        return out
    }

    // MARK: - 两栏排法：一行全是标签（TAB 隔开）、下一行按 TAB 对着是值

    /// 一行按 TAB 切成的格（行内 UTF-16 偏移，不含 TAB 本身，没修空白）。
    private static func tabCells(_ u: [UInt16]) -> [(start: Int, end: Int)] {
        var out: [(start: Int, end: Int)] = []
        var a = 0
        var i = 0
        while i <= u.count {
            if i == u.count || u[i] == 0x09 {
                out.append((start: a, end: i))
                a = i + 1
            }
            i += 1
        }
        return out
    }

    /// 标签格的字数上限：表里最长的号码标签是 `umsatzsteuer-identifikationsnummer`（34 个字符，数过），加余量取 40。
    private static let columnHeaderMaxUnits = 40

    /// 银行 App 转账确认页常见的排法：`Sort code⇥Account number⏎20-00-00⇥12345678`。
    ///  · 上一行（表头）：按 TAB 切成 ≥ 2 格，每格修掉空白后非空、不带数字、不超过 40 个字符；其中至少一格**整格**是号码标签（`numberLineOnly`，带不带冒号都行）；
    ///  · 下一行：按 TAB 切开，**格数必须和表头一样**——格数不同（识字把两块并成一块、或多出一块）就认不准哪一栏对着哪一栏，宁可不抹也别抹错栏（金额那一栏被抹会丢真金额）；
    ///  · 只看表头里整格是号码标签的那几栏，下一行对着的那一格照 `parseLabeledToken` 取号码（`always: false`、`labeledOnly: true`：和真金额重叠照旧不抹，按标签抹的短号码）；
    ///    别的栏一个字不动（`Sort code⇥Amount⏎20-00-00⇥£25.00` 只抹第一栏）。
    /// 只看紧跟在表头下面的那一行；表头只有一格的（`Sort code⏎20-00-00`）走 `labelOnlyLineSpans`。
    static func labelColumnHits(lines: [String], lineUnits: [[UInt16]], starts: [Int],
                                regexes: ScrubLabelRegexes) -> [Hit] {
        guard let lineOnly = regexes.numberLineOnly, lines.count > 1 else { return [] }
        var out: [Hit] = []
        var index = 0
        while index + 1 < lines.count {
            defer { index += 1 }
            let header = lineUnits[index]
            if header.count < 3 || !header.contains(0x09) { continue }
            let headerCells = tabCells(header)
            if headerCells.count < 2 { continue }
            var isLabel: [Bool] = []
            var sortCodeColumns = Set<Int>()
            var ok = true
            for cell in headerCells {
                var lo = cell.start
                var hi = cell.end
                while lo < hi && isBlankUnit(header[lo]) { lo += 1 }
                while hi > lo && isBlankUnit(header[hi - 1]) { hi -= 1 }
                if hi <= lo || hi - lo > columnHeaderMaxUnits || !noDigit(header, from: lo, to: hi) {
                    ok = false
                    break
                }
                let text = String(decoding: header[lo..<hi], as: UTF16.self)
                let whole = NSRange(location: 0, length: hi - lo)
                isLabel.append(lineOnly.firstMatch(in: text, range: whole) != nil
                    && !isEverydayWordLabel(text.trimmingCharacters(in: CharacterSet(charactersIn: ":\u{FF1A}.#= \t")),
                                            hasColon: text.contains(":") || text.contains("\u{FF1A}")))
                if isSortCodeLabel(text) { sortCodeColumns.insert(isLabel.count - 1) }
            }
            if !ok || !isLabel.contains(true) { continue }

            let row = lineUnits[index + 1]
            let rowCells = tabCells(row)
            if rowCells.count != headerCells.count { continue }
            for (column, label) in isLabel.enumerated() where label {
                var p = rowCells[column].start
                let limit = rowCells[column].end
                while p < limit && isBlankUnit(row[p]) { p += 1 }
                guard p < limit, let t = parseLabeledToken(row, from: p, sortCodeLabel: sortCodeColumns.contains(column)),
                      t.end <= limit else { continue }
                out.append(Hit(start: starts[index + 1] + t.start, end: starts[index + 1] + t.end,
                               kind: .number, always: false, labeledOnly: true))
            }
        }
        return out
    }

    private static func noDigit(_ u: [UInt16], from: Int, to: Int) -> Bool {
        var i = from
        while i < to {
            if isDigitUnit(u[i]) { return false }
            i += 1
        }
        return true
    }

    // MARK: - 欧陆地址（纯规则；系统的 `.postalAddress` 只认门牌在前的英美写法）

    /// 「邮编 + 城市」那一行。邮编样子：5 位（德 / 法 / 意 / 西）、4 位 + 可有可无的两个大写字母（荷 `1234 AB`、比 / 奥 / 瑞士 / 丹麦 / 挪威 4 位）、
    /// `1000-001`（葡）、`00-950`（波兰），前面可以有国家字母（`D-10115`、`CH-8001`）。城市从大写字母起，最多六个词，
    /// 后面可以跟「, 国名」。第 1 组 = 邮编后面的整段，用来排除「1000 EUR」这种金额。
    private static let continentalPostcodePattern =
        #"^(?:[A-Z]{1,2}\s?-\s?)?(?:\d{5}|\d{4}(?:\s?[A-Z]{2}|-\d{3})?|\d{2}-\d{3})\s+(\p{Lu}\p{L}*(?:[ .'’\-/()]+\p{L}+){0,5}\.?\)?(?:,\s*\p{Lu}\p{L}*(?: \p{L}+){0,3})?)$"#

    /// 街道词（大小写不分）。德 / 荷的写在词尾（`Musterstraße`、`Marktstraat`、`Bahnring`），别的语言是独立的词。
    /// 只在「上一行是街道行」这一个位置用，且要求同一行有门牌号，所以词表不怕宽。
    private static let continentalStreetPattern =
        #"(?<![\p{L}])(?:\p{L}*(?:stra(?:ß|ss)e|str\.?|weg|platz|allee|gasse|ring|damm|ufer|chaussee|straat|laan|plein|gracht|kade|singel|steeg|dijk)|rue|avenue|av\.|boulevard|bd|place|chemin|all[ée]e|quai|impasse|route|cours|passage|square|via|viale|piazza|corso|largo|vicolo|strada|calle|c/|avenida|avda|plaza|paseo|carrer|camino|ronda|traves[ií]a|rua|travessa|pra[çc]a|estrada|ulica|ul\.|aleja|al\.|plac|os\.|osiedle|pl\.)(?![\p{L}])"#

    /// 门牌号：1–4 位数字，可带一个字母（`12a`）或范围（`7-9`、`5/2`）；不是小数 / 千分位的一截。
    private static let continentalHouseNumberPattern =
        #"(?<![\p{N}.,])\d{1,4}(?:[A-Za-z]|[-/]\d{1,4}[A-Za-z]?)?(?![\p{N}]|[.,]\d)"#

    /// 介词开头的街道名（`Am Mühlbach 7`、`An der Linde 4`、`Aan de Kade 2`）。
    private static let continentalPrepositionPattern =
        #"^(?:am|an der|an den|an dem|im|in der|auf der|auf dem|zum|zur|unter den|vor dem|hinter dem|aan de|op de)[ ]+\p{L}"#

    /// 国名单独一行（小写、去掉首尾空格和点之后比）。九种语言里写法不同的都列了；写手凭记忆列的，漏的国名只是少抹一行。
    private static let continentalCountryNames: Set<String> = [
        "deutschland", "germany", "allemagne", "germania", "alemania", "alemanha", "duitsland", "niemcy",
        "frankreich", "france", "francia", "frança", "frankrijk", "francja",
        "italien", "italy", "italia", "italie", "itália", "italië", "włochy",
        "spanien", "spain", "espagne", "españa", "espanha", "spanje", "hiszpania",
        "portugal", "nederland", "niederlande", "netherlands", "pays-bas", "pays bas", "países bajos", "países baixos",
        "paesi bassi", "holanda", "polen", "poland", "pologne", "polonia", "polska", "polónia", "pólen",
        "österreich", "austria", "autriche", "áustria", "oostenrijk",
        "schweiz", "switzerland", "suisse", "svizzera", "suiza", "suíça", "zwitserland", "szwajcaria",
        "belgien", "belgium", "belgique", "belgio", "bélgica", "belgië", "belgia",
        "luxemburg", "luxembourg", "luxemburgo", "lussemburgo",
        "danmark", "denmark", "dänemark", "sverige", "sweden", "schweden", "norge", "norway", "norwegen",
        "ireland", "irland", "irlanda", "éire", "uk", "united kingdom", "great britain", "vereinigtes königreich",
        "royaume-uni", "regno unito", "reino unido", "verenigd koninkrijk", "wielka brytania",
    ]

    /// 同一行「街道, 邮编 城市」整块最多这么长（UTF-16 单元），更长的不当同一行地址看（见 `isSameLineAddress`）。
    static let sameLineAddressMaxUnits = 200

    /// 同一行里「街道 · 邮编 城市」的分隔字符：逗号、分号、竖线、间隔号、圆点、en dash（前后有空格的短横另算）。
    private static let continentalSeparators: Set<UInt16> = [0x2C, 0x3B, 0x7C, 0xB7, 0x2022, 0x2013]

    /// 一行里最后一个 TAB 块（识字把「标签⇥值」认成两块；没有 TAB 就是整行），修掉首尾空白。
    private struct AddressBlock {
        var line: Int
        var start: Int      // 行内偏移
        var end: Int
        var text: String
    }

    private static func lastBlock(of units: [UInt16], line: Int) -> AddressBlock? {
        var a = 0
        var i = units.count - 1
        while i >= 0 {
            if units[i] == 0x09 {
                a = i + 1
                break
            }
            i -= 1
        }
        var lo = a
        var hi = units.count
        while lo < hi && isBlankUnit(units[lo]) { lo += 1 }
        while hi > lo && isBlankUnit(units[hi - 1]) { hi -= 1 }
        guard hi > lo else { return nil }
        return AddressBlock(line: line, start: lo, end: hi, text: String(decoding: units[lo..<hi], as: UTF16.self))
    }

    private struct ContinentalAddressRules {
        let postcode: NSRegularExpression
        let street: NSRegularExpression
        let houseNumber: NSRegularExpression
        let preposition: NSRegularExpression

        init?() {
            guard let p = try? NSRegularExpression(pattern: ScreenshotTextScrubber.continentalPostcodePattern),
                  let s = try? NSRegularExpression(pattern: ScreenshotTextScrubber.continentalStreetPattern,
                                                   options: [.caseInsensitive]),
                  let h = try? NSRegularExpression(pattern: ScreenshotTextScrubber.continentalHouseNumberPattern),
                  let q = try? NSRegularExpression(pattern: ScreenshotTextScrubber.continentalPrepositionPattern,
                                                   options: [.caseInsensitive])
            else { return nil }
            postcode = p
            street = s
            houseNumber = h
            preposition = q
        }

        /// 「邮编 城市」；城市那一段要是一个币种代码（`1000 EUR`）就不是。
        func isPostcodeLine(_ text: String) -> Bool {
            let ns = text as NSString
            guard let m = postcode.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
                  m.numberOfRanges > 1 else { return false }
            let tail = ns.substring(with: m.range(at: 1))
            let city = tail.components(separatedBy: ",").first ?? tail
            let key = city.trimmingCharacters(in: .whitespaces).uppercased()
            return !ScreenshotTextScrubber.currencyCodes.contains(key)
        }

        /// 街道行：不长、没有币种记号和小数、有门牌号，并且有街道词或以「Am / An der / Im …」这类介词开头。
        func isStreetLine(_ text: String) -> Bool {
            let units = Array(text.utf16)
            if units.count > 70 { return false }
            var i = 0
            while i < units.count {
                let c = units[i]
                if c == 0xA3 || c == 0x24 || c == 0x20AC || c == 0xA5 || c == 0xFFE5 { return false }
                if (c == 0x2E || c == 0x2C) && i > 0 && i + 1 < units.count
                    && ScreenshotTextScrubber.isDigitUnit(units[i - 1]) && ScreenshotTextScrubber.isDigitUnit(units[i + 1]) {
                    return false
                }
                i += 1
            }
            let full = NSRange(location: 0, length: units.count)
            guard houseNumber.firstMatch(in: text, range: full) != nil else { return false }
            if street.firstMatch(in: text, range: full) != nil { return true }
            return preposition.firstMatch(in: text, options: [.anchored], range: full) != nil
        }

        func isCountryLine(_ text: String) -> Bool {
            let key = text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " ."))
            return ScreenshotTextScrubber.continentalCountryNames.contains(key)
        }

        /// 同一行里「街道, 邮编 城市」。
        func isSameLineAddress(_ text: String) -> Bool {
            let units = Array(text.utf16)
            // 先卡总长再切：每遇到一个分隔符就重建左右两半，是 O(分隔符数 × 行长)（5 万个间隔号实测 3.9 秒，审查 P2-3）。
            // 同一行的「街道, 邮编 城市(, 国名)」：街道行 ≤ 70（`isStreetLine`），邮编城市国名再加不到 130，200 以内装得下；
            // dev 里最长的一行 159 个单元（写手凭常识取的，没拿真截图量过）。
            if units.count > ScreenshotTextScrubber.sameLineAddressMaxUnits { return false }
            var k = 0
            while k < units.count {
                let c = units[k]
                let spacedDash = c == 0x2D && k > 0 && k + 1 < units.count && units[k - 1] == 0x20 && units[k + 1] == 0x20
                if ScreenshotTextScrubber.continentalSeparators.contains(c) || spacedDash {
                    let left = String(decoding: units[0..<k], as: UTF16.self).trimmingCharacters(in: .whitespaces)
                    let right = String(decoding: units[(k + 1)...], as: UTF16.self).trimmingCharacters(in: .whitespaces)
                    if !left.isEmpty && isPostcodeLine(right) && isStreetLine(left) { return true }
                }
                k += 1
            }
            return false
        }
    }

    /// 欧陆地址：认「邮编 + 城市」那一行，并要求上一行像街道行、或下一行是国名（两样都不沾的不抹：`2026 Dezember`、`1000 Punkte`）。
    /// 命中就把街道行、邮编行、国名行各按行换成一个 `[address]`（一行一个、行数不变）；
    /// 同一行「街道, 邮编 城市」整块换。带 TAB 标签的行只换最后那一块（`Anschrift⇥Am Mühlbach 7` 留下标签）。
    /// 总是抹（`always`）：真盖到金额时走 `realAmountsChanged`；街道行里有币种记号或小数的不当街道行，所以金额行不会被卷进来。
    static func continentalAddressHits(lineUnits: [[UInt16]], starts: [Int]) -> [Hit] {
        guard let rules = ContinentalAddressRules() else { return [] }
        var blocks: [AddressBlock?] = []
        for index in lineUnits.indices { blocks.append(lastBlock(of: lineUnits[index], line: index)) }

        var taken = Set<Int>()
        var out: [Hit] = []
        func take(_ block: AddressBlock) {
            guard taken.insert(block.line).inserted else { return }
            out.append(Hit(start: starts[block.line] + block.start, end: starts[block.line] + block.end,
                           kind: .address, always: true))
        }

        for index in blocks.indices {
            guard let block = blocks[index] else { continue }
            if rules.isSameLineAddress(block.text) {
                take(block)
                continue
            }
            guard rules.isPostcodeLine(block.text) else { continue }
            var supported = false
            if index > 0, let previous = blocks[index - 1], rules.isStreetLine(previous.text) {
                take(previous)
                supported = true
            }
            if index + 1 < blocks.count, let next = blocks[index + 1], rules.isCountryLine(next.text) {
                take(next)
                supported = true
            }
            if supported { take(block) }
        }
        return out
    }

    // MARK: - 标着「地址」的那一行（纯规则；中文地址系统也不认）

    /// 「地址」类标签（大小写不分），只此一份，下面两条规则（同一行的值、标签单独一行 / 带着人名的一行 + 下面的地址行）都用它：
    ///  · 中文：收货 / 收件 / 送货 / 配送 / 详细 / 联系 / 通讯 / 账单地址、家庭住址、住址、地址，简繁都有；
    ///  · 英 `address`（所以 `Billing / Shipping / Delivery / Invoice address` 都在）和 `Delivering to` / `Deliver to` / `Ship to`；
    ///  · 德 `…adresse`（`Lieferadresse`、`Rechnungsadresse`）/ `…anschrift`（`Anschrift`、`Lieferanschrift`）、荷 `…adres`（`Bezorgadres`、`Factuuradres`）；
    ///  · 法 `Adresse (de livraison / de facturation)`、意 `Indirizzo (di consegna / di fatturazione)`、西 `Dirección (de envío / de facturación)` / `domicilio`、
    ///    葡 `Morada (de entrega)` / `Endereço (de entrega)`、波兰 `Adres (dostawy / do faktury)`。
    private static let addressLabelPattern =
        #"(?:(?<![\p{L}])(?:\p{L}*adresse(?:[ ]+(?:de|di|do|da|del|dostawy)[ ]+\p{L}+)?|\p{L}*adres(?:[ ]+(?:dostawy|do[ ]+faktury))?|\p{L}*anschrift|address|indirizzo(?:[ ]+di[ ]+\p{L}+)?|direcci[oó]n(?:[ ]+de[ ]+\p{L}+)?|domicilio|morada(?:[ ]+de[ ]+\p{L}+)?|endere[cç]o(?:[ ]+de[ ]+\p{L}+)?|(?:delivering|deliver|ship)[ ]+to)(?![\p{L}])|收货地址|收件地址|送货地址|配送地址|详细地址|联系地址|通讯地址|账单地址|家庭住址|收貨地址|送貨地址|聯絡地址|聯繫地址|通訊地址|賬單地址|住址|地址)"#

    /// 标签后面的两种情形：
    ///
    /// ① **同一行有值**（到下一个 TAB 或行尾）：至少 4 个字，有数字（门牌 / 楼号）或至少 4 个汉字（只写到区县的中文地址），
    ///    没有币种记号、没有小数——所以 `Address⇥£12.50`、`Address verified`、`地址:无` 都不抹。
    /// ② **标签单独一行，或者标签那一行后面只跟着一个人名**（`Delivering to⏎Jane Doe⏎14 Market Row, Hexley`、`Delivering to Tom Example⏎14 Elm Court, Ashby`）：
    ///    往下看最多 4 行，抹其中带数字的行（街道 / 邮编行）和紧跟在它们后面的**国名行**，最多 3 行，每行一个 `[address]`、行数不变。
    ///    · 人名（题 493 A 不抹）怎么跳过：标签行上的名字，或者标签下面第一行「没有数字、最多 4 个词、每个词大写开头」的行（汉字名也算：没有数字、汉字不到 4 个）；
    ///      跳过最多一行，而且只在还没遇到带数字的行之前。名字行之后又来一行没数字的（`Review or edit your orders`）就停。
    ///    · 停：空行、带 TAB 的行（是「标签⇥值」的行，不是地址行）、带冒号 / `#` 的行（像另一个标签）、行里有币种记号或小数（金额）、有印着的日期、
    ///      本身就是一个地址标签、超过 70 个字（正文）。
    ///    · 地址行后面没有数字的城市行（`Kilbarrow`）不抹，只抹国名：再往下的 `Done`、`Share` 一类按钮字和城市名分不开。
    ///    · 标签要在行首：标签前面最多两个首字母大写、不带数字的词（`Billing address`、`Customer delivery address`）；
    ///      `We will deliver to your door` 这种正文里的 `deliver to` 不算（`We` 之后的 `will` 小写）。
    /// 总是抹（`always`）：真盖到金额时走 `realAmountsChanged`。
    /// 这一条不依赖系统。系统的 `.postalAddress` 对中文地址：2026-12-11 在 iPhone 17 Pro 模拟器 CB880E08、iOS 27.2 上一次性探针实测，单独成句的地址认得
    /// （`上海市浦东新区幸福路88号`、`幸福路88弄6号1203室`、`台北市信義區信義路五段7號` 等七句，见 `ScreenshotTextScrubber.swift` 文件头），
    /// 带标签前缀的整行 `地址:幸福路88弄6号1203室` 一个命中都没有——所以标着「地址」的值要靠这一条。只测了这一台、这一个系统版本、这几句。
    static func labeledAddressHits(lines: [String], lineUnits: [[UInt16]], starts: [Int]) -> [Hit] {
        guard let re = try? NSRegularExpression(pattern: addressLabelPattern, options: [.caseInsensitive]) else { return [] }
        var out: [Hit] = []
        for index in lines.indices {
            let u = lineUnits[index]
            if u.count < 2 { continue }
            let ns = lines[index] as NSString
            for m in re.matches(in: lines[index], range: NSRange(location: 0, length: u.count)) {
                var p = m.range.location + m.range.length
                while p < u.count && (isLabelGapUnit(u[p]) || u[p] == 0x2E) { p += 1 }
                var e = p
                while e < u.count && u[e] != 0x09 { e += 1 }
                while e > p && isBlankUnit(u[e - 1]) { e -= 1 }
                if isAddressValue(u, from: p, to: e) {
                    out.append(Hit(start: starts[index] + p, end: starts[index] + e, kind: .address, always: true))
                    continue
                }
                // ② 标签单独一行 / 标签行上只有一个人名：往下抹地址行
                let prefix = ns.substring(to: m.range.location)
                guard isAddressLabelPrefix(prefix) else { continue }
                let rest = String(decoding: u[p..<e], as: UTF16.self)
                if !rest.isEmpty && !looksLikeName(rest) { continue }
                out += addressLinesBelow(labelLine: index, nameOnLabelLine: !rest.isEmpty, lineUnits: lineUnits,
                                         starts: starts, labelRegex: re)
            }
        }
        return out
    }

    /// 标签前面最多两个词，每个词首字母大写（或汉字）、没有数字。
    private static func isAddressLabelPrefix(_ prefix: String) -> Bool {
        let words = prefix.split(separator: " ", omittingEmptySubsequences: true)
        if words.count > 2 { return false }
        for word in words {
            guard let first = word.first, first.isUppercase || isHan(first) else { return false }
            if word.contains(where: { $0.isNumber }) { return false }
        }
        return true
    }

    private static func isHan(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first else { return false }
        return scalar.value >= 0x4E00 && scalar.value <= 0x9FFF
    }

    /// 人名的样子：不是空的、最多 4 个词、40 个字以内、没有数字、每个词大写开头（汉字名也算）。
    private static func looksLikeName(_ text: String) -> Bool {
        let words = text.split(separator: " ", omittingEmptySubsequences: true)
        if words.isEmpty || words.count > 4 || text.utf16.count > 40 { return false }
        for word in words {
            guard let first = word.first, first.isUppercase || isHan(first) else { return false }
            if word.contains(where: { $0.isNumber }) { return false }
        }
        return true
    }

    private static func addressLinesBelow(labelLine index: Int, nameOnLabelLine: Bool, lineUnits: [[UInt16]],
                                          starts: [Int], labelRegex: NSRegularExpression) -> [Hit] {
        var out: [Hit] = []
        var scrubbed = 0
        var seenAddress = false
        var nameSkipped = nameOnLabelLine ? 1 : 0
        var j = index + 1
        while j < lineUnits.count && j <= index + 4 && scrubbed < 3 {
            let u = lineUnits[j]
            var lo = 0
            var hi = u.count
            while lo < hi && isBlankUnit(u[lo]) { lo += 1 }
            while hi > lo && isBlankUnit(u[hi - 1]) { hi -= 1 }
            if hi <= lo || hi - lo > 70 { break }
            let text = String(decoding: u[lo..<hi], as: UTF16.self)
            if stopsAddressBlock(u, from: lo, to: hi, text: text, labelRegex: labelRegex) { break }
            if isAddressValue(u, from: lo, to: hi) {
                out.append(Hit(start: starts[j] + lo, end: starts[j] + hi, kind: .address, always: true))
                seenAddress = true
                scrubbed += 1
            } else if !seenAddress {
                if nameSkipped == 0 && looksLikeName(text) {
                    nameSkipped = 1
                } else {
                    break
                }
            } else if isCountryName(text) {
                out.append(Hit(start: starts[j] + lo, end: starts[j] + hi, kind: .address, always: true))
                scrubbed += 1
            } else {
                break
            }
            j += 1
        }
        return out
    }

    private static func isCountryName(_ text: String) -> Bool {
        continentalCountryNames.contains(text.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .")))
    }

    /// 往下抹地址行时「停」的几种行（见 `labeledAddressHits` 注释）：带 TAB、冒号（半角 / 全角）、`#`；有币种记号或小数；印着日期；本身是地址标签。
    private static func stopsAddressBlock(_ u: [UInt16], from lo: Int, to hi: Int, text: String,
                                          labelRegex: NSRegularExpression) -> Bool {
        var i = lo
        while i < hi {
            let c = u[i]
            if c == 0x09 || c == 0x3A || c == 0xFF1A || c == 0x23 { return true }
            i += 1
        }
        if hasMoneyShape(u, from: lo, to: hi) { return true }
        if !DraftAudit.printedDates(in: text).isEmpty { return true }
        return labelRegex.firstMatch(in: text, range: NSRange(location: 0, length: hi - lo)) != nil
    }

    private static func hasMoneyShape(_ u: [UInt16], from lo: Int, to hi: Int) -> Bool {
        var i = lo
        while i < hi {
            let c = u[i]
            if c == 0xA3 || c == 0x24 || c == 0x20AC || c == 0xA5 || c == 0xFFE5 { return true }
            if (c == 0x2E || c == 0x2C) && i > lo && i + 1 < hi && isDigitUnit(u[i - 1]) && isDigitUnit(u[i + 1]) {
                return true
            }
            i += 1
        }
        return false
    }

    private static func isAddressValue(_ u: [UInt16], from p: Int, to e: Int) -> Bool {
        guard e - p >= 4, !hasMoneyShape(u, from: p, to: e) else { return false }
        var digits = 0
        var han = 0
        var i = p
        while i < e {
            let c = u[i]
            if isDigitUnit(c) { digits += 1 }
            if c >= 0x4E00 && c <= 0x9FFF { han += 1 }
            i += 1
        }
        return digits > 0 || han >= 4
    }

    // MARK: - 荷 / 德词尾街道词、波兰 `ul.` / `al.` 开头的街道行（单独一行，不需要邮编行）

    /// 行末是「…straat / laan / plein / weg / gracht / kade / straße / strasse / str. / allee / platz / gasse + 门牌」（前面可以有最多三个词：`Am Sportplatz 2`、`Mariahilfer Straße 10`），
    /// 或「ul. / ulica / al. / aleja + 名字 + 门牌」。门牌：1–4 位数字，可带一个字母或 `-` / `/` 加数字。
    /// ⛔ 词尾不放 `ring`：它会撞 `Crisps sharing bag 4 pack`（dev-long-en-01 的商品行，夹在带 £ 金额的行之间，抹了就读不出买了什么）。
    /// 这一档的信号只有「街道词 + 门牌」，所以行里有币种记号或小数的不算，也只认上面这几个词尾、这几种写法；
    /// 英式 / 法式「门牌在前、没有邮编」（`14 Market Row`、`3 place des Halles`）不在这里：同样的形状是订单行（`1 Flat White⇥3.40`），没有第二个信号，领班定了不加。
    /// 总是抹（`always`）。
    private static let narrowStreetPatterns = [
        #"^(?:\p{L}[\p{L}'’\-.]*[ ]+){0,3}\p{L}*(?:straat|laan|plein|weg|gracht|kade|stra(?:ß|ss)e|str\.?|allee|platz|gasse)[ ]*\d{1,4}[A-Za-z]?(?:[-/]\d{1,4}[A-Za-z]?)?$"#,
        #"^(?:ul\.|ulica|al\.|aleja)[ ]*\p{L}[\p{L}'’\-. ]*?[ ]+\d{1,4}[A-Za-z]?(?:/\d{1,4}[A-Za-z]?)?$"#,
    ]

    /// 这两条街道规则只看这么长（UTF-16 单元）以内的块，和 `ContinentalAddressRules.isStreetLine` 同一个 70。
    static let narrowStreetMaxUnits = 70

    static func narrowStreetHits(lineUnits: [[UInt16]], starts: [Int]) -> [Hit] {
        var regexes: [NSRegularExpression] = []
        for pattern in narrowStreetPatterns {
            if let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) { regexes.append(re) }
        }
        if regexes.isEmpty { return [] }
        var out: [Hit] = []
        for index in lineUnits.indices {
            guard let block = lastBlock(of: lineUnits[index], line: index) else { continue }
            let units = Array(block.text.utf16)
            // 只看不长的块（和 `isStreetLine` 同一个 70）：`ul.` / `al.` 那条里 `[\p{L}'’\-. ]*?[ ]+` 在很长一串空格上是平方级
            // （`ul. A` + 5 万个空格 + 一个非数字的结尾实测 41 秒，审查 P2-3）；真正的街道行不会这么长。
            if units.count > narrowStreetMaxUnits || hasMoneyShape(units, from: 0, to: units.count) { continue }
            let full = NSRange(location: 0, length: units.count)
            for re in regexes where re.firstMatch(in: block.text, range: full) != nil {
                out.append(Hit(start: starts[index] + block.start, end: starts[index] + block.end, kind: .address, always: true))
                break
            }
        }
        return out
    }

    // MARK: - 没写「地址」两个字的中文地址（按结构认；审查 P0-4）

    /// 中文地址的结构：（行政区）+ 路名 + 门牌数字 + 号 / 號（+ 楼室这类）。
    ///  · 行政区（`region`，可无）：`…省 / 市 / 区 / 县 / 镇 / 乡 / 州 / 盟 / 旗 / 街道 / 自治区 / 特别行政区`（简繁），一到五节，每节名字 1–6 个字；
    ///  · 路名：1–6 个字 + `路 / 街 / 大街 / 大道 / 道 / 巷 / 弄 / 胡同 / 里`，可带「五段」这类（`信義路五段`、`光明六路東一段`）；
    ///  · 路名后面**紧跟**门牌数字（中间只许空格）；可先有一个「弄号」（`幸福路88弄6号`：`88弄` 之后再来 `6号`）；
    ///  · 门牌数字后面**紧跟** `号 / 號`（中间只许空格；可带 `-1` / `之1` 这种）；
    ///  · 之后（`tail`，可无）：`院 / 号院 / 号楼 / 栋 / 幢 / 座 / 楼 / 层 / 单元 / 室 / F`（简繁），每个前面是 1–4 位数字（`3号楼2单元501室`）。
    /// 全角的数字抹之前已经转成半角（`foldFullWidth`），这里只写 ASCII 数字。
    private static let chineseAddressPattern: String = {
        // 行政区那一段用原子组 `(?>…)`：整段一旦匹配成功就不再回头重新切分。不然「一格 160 个市」这类全是后缀字的输入，
        // 每个起点要试 6^5 种切法（ICU 实测一格 2.2 秒，复核 P2-B）。代价：行政区后缀字紧挨着路名开头时（`…区乡镇路88号`），后缀字会被行政区吃掉、路名不够长，这种不认。
        let region = #"(?<region>(?>(?:\p{Han}{1,6}?(?:自治区|特别行政区|特別行政區|街道|地区|地區|省|市|區|区|縣|县|州|盟|旗|鎮|镇|鄉|乡)){1,5}))?"#
        let road = #"\p{Han}{1,6}?(?:大街|大道|胡同|路|街|道|巷|弄|里)(?:[东東西南北]?[一二三四五六七八九十0-9]{1,3}段)?"#
        let space = #"[ \u00A0]*"#
        let lane = #"(?:[0-9]{1,5}[ \u00A0]*(?:弄|巷|胡同)[ \u00A0]*)?"#
        let door = #"[0-9]{1,5}(?:[-之][0-9]{1,4})?[ \u00A0]*[号號](?:之[0-9]{1,3})?"#
        let unit = #"(?:号院|號院|院|[0-9]{1,4}[ \u00A0]*(?:号院|號院|号楼|號樓|栋|棟|幢|座|楼|樓|层|層|单元|單元|室|[Ff])|之[0-9]{1,3})"#
        let tail = #"(?<tail>(?:[ \u00A0]*"# + unit + #"){0,8})"#
        return region + road + space + lane + door + tail
    }()

    /// 一个 TAB 块最多看这么长（UTF-16 单元）：中文地址一般几十个字；更长的是正文，不是地址块。依据：写手凭常识取的，没拿真截图量过；
    /// 也让正则在一块里的最坏用时有个上限（每个起点最多试 5 节行政区 × 6 个字）。
    static let chineseAddressMaxBlockUnits = 160

    /// 按结构认中文地址，只抹认出来的那一段（不是整行：同一行前面的人名、电话不归这条管）。至少一条成立才算（窄）：
    ///  ① 前面有行政区；② 门牌后面紧跟楼 / 室 / 单元 / 院 这类；③ 这一块（TAB 块）里只有这一段地址、别的什么都没有（店名行 `幸福路88号小馆` 不中）。
    /// 总是抹（`always`）：真盖到金额时走 `realAmountsChanged`。
    static func chineseAddressHits(lines: [String], lineUnits: [[UInt16]], starts: [Int]) -> [Hit] {
        guard let re = try? NSRegularExpression(pattern: chineseAddressPattern) else { return [] }
        var out: [Hit] = []
        for index in lines.indices {
            let u = lineUnits[index]
            if u.count < 6 || !u.contains(0x53F7) && !u.contains(0x865F) { continue }      // 号 / 號
            var cellStart = 0
            var i = 0
            while i <= u.count {
                if i == u.count || u[i] == 0x09 {
                    out += chineseAddressHitsInCell(line: lines[index], units: u, from: cellStart, to: i,
                                                    base: starts[index], regex: re)
                    cellStart = i + 1
                }
                i += 1
            }
        }
        return out
    }

    private static func chineseAddressHitsInCell(line: String, units u: [UInt16], from: Int, to: Int,
                                                 base: Int, regex: NSRegularExpression) -> [Hit] {
        var lo = from
        var hi = to
        while lo < hi && isBlankUnit(u[lo]) { lo += 1 }
        while hi > lo && isBlankUnit(u[hi - 1]) { hi -= 1 }
        if hi - lo < 6 || hi - lo > chineseAddressMaxBlockUnits { return [] }
        var out: [Hit] = []
        for m in regex.matches(in: line, range: NSRange(location: lo, length: hi - lo)) {
            let hasRegion = m.range(withName: "region").location != NSNotFound
            let tail = m.range(withName: "tail")
            let hasTail = tail.location != NSNotFound && tail.length > 0
            let coversBlock = m.range.location == lo && m.range.location + m.range.length == hi
            if hasRegion || hasTail || coversBlock {
                out.append(Hit(start: base + m.range.location, end: base + m.range.location + m.range.length,
                               kind: .address, always: true))
            }
        }
        return out
    }

    // MARK: - 电话（兜底：系统的数据识别漏掉的）

    /// 方案只让认 `.phoneNumber` 的命中。系统在没有地区线索时（识字文字里没有国家）认不认得本地写法（`07700 900417`）没法在这里验，
    /// 而电话是 `pii` 的 0 漏项，所以加两条不依赖系统的兜底（照样只多抹不少抹）：
    ///  ① 带 `+` 的国际写法，数字 8–17 位；
    ///  ② 标签写着「电话 / Tel / Phone / Telefon …」（`ScrubLabels.phoneLatin` / `phoneCJK`）后面的号码，数字 7–17 位；
    ///     标签单独一行、号码在下一行的见 `phoneLabelOnlyLineSpans`。
    /// 两条都 `always: false`：和真金额或印着的日期重叠就不抹那一处。
    /// 7 / 8 / 17 是写手的工程取值（国际号码最长 15 位，再留两位给括号里的 0 一类写法），没拿真号码量过；
    /// 12 位以上的电话同时会被 `longNumberSpans` 认成长号码，合并之后按「总是抹」走。
    static func phoneSpans(in line: String, units u: [UInt16], regexes: ScrubLabelRegexes) -> [Hit] {
        var out: [Hit] = []
        let n = u.count
        var i = 0
        while i < n {
            if u[i] == 0x2B && (i == 0 || !isAlnumUnit(u[i - 1])) && i + 1 < n
                && (isDigitUnit(u[i + 1]) || u[i + 1] == 0x28) {
                if let t = parsePhone(u, from: i, minDigits: 8) {
                    out.append(Hit(start: t.start, end: t.end, kind: .phone, always: false))
                    i = max(t.end, i + 1)
                    continue
                }
            }
            i += 1
        }
        if let search = regexes.phoneSearch {
            for m in search.matches(in: line, range: NSRange(location: 0, length: n)) {
                var p = m.range.location + m.range.length
                while p < n && (isLabelGapUnit(u[p]) || u[p] == 0x2E) { p += 1 }
                if p < n && (isDigitUnit(u[p]) || u[p] == 0x2B || u[p] == 0x28),
                   let t = parsePhone(u, from: p, minDigits: 7) {
                    out.append(Hit(start: t.start, end: t.end, kind: .phone, always: false))
                }
            }
        }
        return out
    }

    /// 标签单独一行、电话在下一行（`Phone⏎07700 900417`、`电话⏎13812345678`、`Tel.:⏎+44 20 7946 0958`）：这一行去掉空白、冒号、点之后
    /// **整行**就是一个电话标签（`phoneLineOnly`；单字母标签 `T:` 照旧要冒号），下一行开头（先跳过空白）的号码照兜底电话认（7–17 位）。
    /// 下一行开头不是数字 / `+` / `(` 的（`Top up⇥£10.00`、`£12.50`）不动。`always: false`：和真金额或印着的日期重叠就不抹。
    static func phoneLabelOnlyLineSpans(lines: [String], lineUnits: [[UInt16]], starts: [Int],
                                        regexes: ScrubLabelRegexes) -> [Hit] {
        guard let lineOnly = regexes.phoneLineOnly, lines.count > 1 else { return [] }
        var out: [Hit] = []
        var index = 0
        while index + 1 < lines.count {
            let units = lineUnits[index]
            let full = NSRange(location: 0, length: units.count)
            if units.count > 0 && lineOnly.firstMatch(in: lines[index], range: full) != nil
                && !isEverydayWordLabel(lines[index].trimmingCharacters(in: CharacterSet(charactersIn: ":\u{FF1A}.#= \t")),
                                        hasColon: lines[index].contains(":") || lines[index].contains("\u{FF1A}")) {
                let next = lineUnits[index + 1]
                var p = 0
                while p < next.count && isBlankUnit(next[p]) { p += 1 }
                if p < next.count && (isDigitUnit(next[p]) || next[p] == 0x2B || next[p] == 0x28),
                   let t = parsePhone(next, from: p, minDigits: 7) {
                    out.append(Hit(start: starts[index + 1] + t.start, end: starts[index + 1] + t.end,
                                   kind: .phone, always: false))
                }
            }
            index += 1
        }
        return out
    }

    /// 电话号码的写法：可有 `+`、可有括号，数字组之间隔一个空格 / `-` / `.` / `/`；
    /// 和长号码一样，一组后面紧跟「小数点 + 1~2 位」的（`0161 496 0732 12.50` 里的 `12`）是金额，停在它前面。
    ///
    /// 例外：点分写法（法国 `06.12.20.25.33`、比利时 `0475.12.34.56`、瑞士 `079.123.45.67`）的组大多是 1–2 位，每一组后面都紧跟「点 + 两位」，
    /// 照上面那条会在第二组就停。判据：这一组所在的「用点连着的一串」（含这一组，前面是空格 / `-` 隔开的不算）加上它后面还连着的点分组，
    /// **一共有 4 组以上**就是点分电话、不是小数（金额只有一个点；印着的日期 `12.06.20` 只有 3 组，所以电话后面紧跟一个点分日期时日期不被吃进来）。
    /// 「4」是写手的工程取值：法国 5 组、比 / 瑞士 4 组，没拿真号码量过。
    ///
    /// 日期：号码已经收够 `minDigits` 位之后，下一组（隔空格 / 短横 / 点 / 斜杠接上来的那组）要是一个印着的日期的开头
    /// （`Tel 0161 496 0732 06-12-20`、`Tél. 01 42 68 53 00 06.12.20`），就停在它前面，日期不被吃进电话。
    /// 号码开头的几组不受影响（`Tel 06-12-20-25-33` 收 6 位时还没收够 7 位，整串照旧认成电话）。
    static func parsePhone(_ u: [UInt16], from p: Int, minDigits: Int) -> (start: Int, end: Int)? {
        let n = u.count
        var j = p
        if j < n && u[j] == 0x2B { j += 1 }
        if j < n && u[j] == 0x28 { j += 1 }
        var digits = 0
        var end = -1
        var dotRun = 0          // 当前这一串「用点连着」的组数（含当前这一组）
        var inDotChain = false  // 已经认定在点分电话里：这一串里的「点 + 两位」不当小数
        while j < n && isDigitUnit(u[j]) {
            let groupStart = j
            while j < n && isDigitUnit(u[j]) { j += 1 }
            dotRun += 1
            if digits > 0 && !inDotChain && followedByDecimalFraction(u, j) {
                if dotRun + dotGroupsAhead(u, at: j) >= 4 { inDotChain = true } else { break }
            }
            digits += j - groupStart
            end = j
            var closedParen = false
            if j < n && u[j] == 0x29 {
                j += 1
                end = j
                closedParen = true
            }
            // 紧挨着接上的两种（复核 P1-D）：`)` 后面紧跟数字（`(021)12345678`、`+44 (0)20 …`）；数字后面紧跟 `(` 再接数字（`03(1234)5678`、`+44(0)20 …`）。
            if j < n {
                let afterParen = closedParen && isDigitUnit(u[j])
                let beforeParen = u[j] == 0x28 && j + 1 < n && isDigitUnit(u[j + 1])
                if afterParen || beforeParen {
                    dotRun = 0
                    inDotChain = false
                    if beforeParen { j += 1 }
                    continue
                }
            }
            let joins = j + 1 < n
                && isPhoneJoinSeparator(u[j])
                && (isDigitUnit(u[j + 1]) || u[j + 1] == 0x28)
            if !joins { break }
            if digits >= minDigits && isDigitUnit(u[j + 1]) && startsPrintedDate(u, at: j + 1) { break }
            if u[j] != 0x2E {
                dotRun = 0
                inDotChain = false
            }
            j += 1
            if u[j] == 0x28 { j += 1 }
        }
        guard end >= 0, digits >= minDigits, digits <= 17 else { return nil }
        return (start: p, end: end)
    }

    /// 电话里数字组之间的分隔符：空格（四种写法）、短横、点、斜杠，加上几种长得像短横的字符（复核 P1-D：识字 / 排版常把电话里的短横写成它们）——
    /// U+2010 连字符、U+2011 不换行连字符、U+2012 数字破折号、U+2013 en dash、U+2212 减号、U+30FC 片假名长音（`03ー1234ー5678`）。
    /// 只在电话里当组间分隔符，别的规则（长号码、按标签的号码、日期）不动。
    private static func isPhoneJoinSeparator(_ c: UInt16) -> Bool {
        isSoftSpaceUnit(c) || c == 0x2D || c == 0x2E || c == 0x2F
            || (c >= 0x2010 && c <= 0x2013) || c == 0x2212 || c == 0x30FC
    }

    static let numericDateRegexes: [NSRegularExpression] = numericDatePatterns.compactMap { (pattern: String) -> NSRegularExpression? in
        try? NSRegularExpression(pattern: pattern)
    }

    /// `u[p]` 起是不是一个印着的日期的开头：数字写法（和 `DraftAudit.printedDates` 同一批正则，`numericDatePatterns`）从 `p` 起匹配上，
    /// 而且 `printedDates` 认它（月日读得通、不是未来）。
    private static func startsPrintedDate(_ u: [UInt16], at p: Int) -> Bool {
        printedDateLength(u, at: p) != nil
    }

    /// `u[p]` 起是不是一个印着的日期：数字写法（`printedDateLength`）或「12 Dec 2026」这种日 + 月名 + 年。
    private static func dateStartsAt(_ u: [UInt16], _ p: Int) -> Bool {
        if printedDateLength(u, at: p) != nil { return true }
        guard p < u.count, isDigitUnit(u[p]) else { return false }
        let tail = String(decoding: u[p...], as: UTF16.self)
        return tail.range(of: #"^\d{1,2}(?:st|nd|rd|th|er)?\.?[ \u00A0]+\p{L}{3,9}\.?[ \u00A0]+(?:19|20)\d{2}(?!\d)"#, options: .regularExpression) != nil
    }

    /// 税名（税额那一行的标签，不是号码的开头；`taxNameWords` 的说明见 `extendedLabeledEnd`）。
    static let taxNameWords: Set<String> = ["IVA", "TVA", "VAT", "GST", "PST", "HST", "TAX", "NET", "BTW", "MVA", "IGV", "ICE", "MWST", "USt", "MOMS", "ALV", "DPH", "PDV", "KDV", "ISV", "IVE", "TPS", "TVQ", "QST"]

    /// 这几个缩写在别的语言里是普通词（西 `sin` = 没有、`fin` = 结束、`cc`、意 `cf`）：小写又没带冒号的不当标签（`Total sin IVA 125000`、`cc 125000 pesos`）。
    /// `SIN 046 454 286`、`SIN: 046…`、`CC: 123…`、`C.F. RSSMRA…`、`FIN S1234567D`（大写，或后面带冒号）照旧。
    static func isEverydayWordLabel(_ label: String, hasColon: Bool) -> Bool {
        let core = label.lowercased().replacingOccurrences(of: ".", with: "").trimmingCharacters(in: .whitespaces)
        guard ["sin", "fin", "cc", "cf"].contains(core) else { return false }
        let letters = label.filter { $0.isLetter }
        return !hasColon && letters != letters.uppercased()
    }

    /// `u[p]` 起的印着的日期有几个 UTF-16 单元长（几条数字正则里，匹配上而且 `printedDates` 认的第一条）；不是日期 nil。
    private static func printedDateLength(_ u: [UInt16], at p: Int) -> Int? {
        guard p < u.count, isDigitUnit(u[p]) else { return nil }
        let tail = String(decoding: u[p...], as: UTF16.self)
        let ns = tail as NSString
        let full = NSRange(location: 0, length: ns.length)
        for re in numericDateRegexes {
            guard let m = re.firstMatch(in: tail, options: [.anchored], range: full) else { continue }
            if m.range.length < ns.length && isDigitUnit(ns.character(at: m.range.length)) { continue }   // 日期后面紧跟数字 ⇒ 不是日期（`31/12/20234567`，复核 P2-3）
            if !DraftAudit.printedDates(in: ns.substring(with: m.range)).isEmpty { return m.range.length }
        }
        return nil
    }

    /// 这一段长号码（`long`）是不是「一个电话命中 + 分隔符 + 一个一直到段尾的印着的日期」，而且去掉日期之后数字不到 12 位：
    /// `Tel 0161 496 0732 06-12-20` 一共 17 位，长号码规则会把日期也吃进去（盖过电话停在日期前面的那一步）。
    /// 是的话这一段长号码不要，电话命中自己抹电话那一截，日期留着。没有电话命中盖着前半截的（`12345678 07-01-16`）不受影响，照旧整串抹。
    private static func longRunIsPhonePlusPrintedDate(_ long: Hit, phones: [Hit], units u: [UInt16]) -> Bool {
        for phone in phones where phone.start >= long.start && phone.end < long.end {
            var d = phone.end
            while d < long.end && !isDigitUnit(u[d]) { d += 1 }
            if d == phone.end || d - phone.end > 3 || d >= long.end { continue }
            guard let length = printedDateLength(u, at: d), d + length == long.end else { continue }
            var longDigits = 0
            var dateDigits = 0
            var k = long.start
            while k < long.end {
                if isDigitUnit(u[k]) {
                    longDigits += 1
                    if k >= d { dateDigits += 1 }
                }
                k += 1
            }
            if longDigits - dateDigits < 12 { return true }
        }
        return false
    }

    /// `u[j]` 起往后连着几个「点 + 数字组」（`.20.25.33` = 3）。
    private static func dotGroupsAhead(_ u: [UInt16], at j: Int) -> Int {
        var k = j
        var groups = 0
        while k + 1 < u.count && u[k] == 0x2E && isDigitUnit(u[k + 1]) {
            k += 1
            while k < u.count && isDigitUnit(u[k]) { k += 1 }
            groups += 1
        }
        return groups
    }
}
