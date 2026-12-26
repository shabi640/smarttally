//
//  ScreenshotTextScrubber+BareNumbers.swift
//  finance · v7 · 抹信息：没有标签、没有加号的 9–11 位裸号码
//
//  真模型那一遍里，单独一行、没有标签、没有空格加号的 11 位手机号原样发出去了：
//  已有的规矩是「带空格 / 加号 / 括号的认形状，裸的长数字 12 位以上才抹，8–11 位只有前面有标签才抹」。这一份补上「裸的 9–11 位」这一族。
//
//  ## 规矩
//   1. 裸的一串 9–11 位数字（两边不连字母数字）默认抹：像电话的记 `[phone]`，别的记 `[number]`。
//      「像电话」= 各国手机 / 座机去掉空格以后的样子（`isPhoneLike`：0 开头 9–11 位；中国 `1[3-9]` + 9 位；美加 10 位；
//      西班牙 / 葡萄牙 9 位、意大利 / 荷兰 / 德国 / 日本 / 台湾的常见裸写法）。
//   2. 例外照旧不抹：金额（紧挨币种记号 / 三字码；带小数或千分位的本来就不是一串裸数字；左边有总额字样的由「重叠就不抹」那道闸管，
//      这里的命中都是 `always: false`）；日期时间（8 位紧凑日期本来就不到 9 位；`yyMMddHHmm` 的十位紧凑时间戳、十位 Unix 秒数不抹）。
//   3. 8 位照旧：有标签才抹（和日期分不开）。
//   4. 同一族里的分隔写法：数字组之间隔一个空格 / 短横 / 斜杠（和 `parsePhone` 同一批长得像短横的字符）、`(0)` 夹在中间、括号包着的区号、
//      点分（`06.12.34.56.78`）、一行里两个号码、号码被识字断成两行（前一行以数字组结尾、后一行整行就是数字组）。
//      带分隔的只认「像电话的形状」（`separatedShapeIsPhone`），不像的（`12 345 678 901` 这类千分位、日期）一律不动。
//   5. 店家自己的电话也是电话，一样抹（不分是谁的）。
//
//  命中都是 `always: false`：和真金额 / 印着的日期重叠就不抹那一处（逐段试换，见 `ScreenshotTextScrubber.scrub`）。
//  全角数字在 `normalized` 里已经折成半角，这里看到的都是半角。
//

import Foundation

extension ScreenshotTextScrubber {

    // MARK: - 数字组与数字链

    /// 一个数字组。`hitStart` / `hitEnd` 是要换掉的那一段（括号包着的区号带括号），`digitStart` / `digitEnd` 只是数字。
    fileprivate struct BareGroup {
        var hitStart: Int
        var hitEnd: Int
        var digitStart: Int
        var digitEnd: Int
        var consumed: Bool = false
        /// 括号包着的区号：数字个数（括号里可有 `+` 和空格，位数不等于 `digitEnd - digitStart`）；-1 = 普通组，位数就是 `digitEnd - digitStart`。
        var digitCount: Int = -1
        var isParen: Bool = false
        var length: Int { digitCount >= 0 ? digitCount : digitEnd - digitStart }
    }

    /// 一串用「分隔」接起来的数字组。`zeroParenAfter[i]` = 第 i 组和第 i+1 组之间夹着 `(0)`（`+44 (0)20 …` 那种，`(0)` 的零不算位数）。
    fileprivate struct BareChain {
        var groups: [BareGroup] = []
        var zeroParenAfter: [Bool] = []
    }

    /// 一串里最多收几组（`06 12 34 56 78` 是 5 组；再多的不是电话）。
    private static let bareMaxGroups = 8

    // MARK: - 入口

    /// 整段文字里的裸号码命中（行内的、点分的、跨行折断的）。偏移是整段文字里的。
    static func bareNumberHits(lines: [String], lineUnits: [[UInt16]], starts: [Int]) -> [Hit] {
        var out: [Hit] = []
        var chainsPerLine: [[BareChain]] = []
        for index in lineUnits.indices {
            let u = lineUnits[index]
            var chains = bareChains(in: u)
            if chains.isEmpty && !u.contains(0x2E) {
                chainsPerLine.append(chains)
                continue
            }
            let ns = lines[index] as NSString
            for c in chains.indices {
                out += bareChainHits(&chains[c], units: u, line: ns, base: starts[index])
            }
            out += dottedPhoneHits(units: u, line: ns, base: starts[index])
            chainsPerLine.append(chains)
        }
        out += brokenAcrossLinesHits(lines: lines, lineUnits: lineUnits, starts: starts, chains: &chainsPerLine)
        return out
    }

    // MARK: - 找数字链

    /// `i` 处能不能当一串的开头：前面不挨字母数字、不是小数 / 千分位的一截、不是 `+` 后面的（带 `+` 的由 `phoneSpans` 管）。
    private static func bareStartAllowed(_ u: [UInt16], at i: Int) -> Bool {
        guard i > 0 else { return true }
        let prev = u[i - 1]
        if isAlnumUnit(prev) || prev == 0x2B { return false }
        if (prev == 0x2E || prev == 0x2C) && i >= 2 && isDigitUnit(u[i - 2]) { return false }
        if prev == 0x28 && i >= 2 && u[i - 2] == 0x2B { return false }      // `+(0)…`
        return true
    }

    /// `u[at]` 是 `(`、里面是（可有 `+` 的）1–6 位数字、可隔一个空格分成两截（`(11)`、`(+34)`、`(0 20)`），再接 `)` ⇒ `)` 的位置；不是 nil。
    private static func bareParenClose(_ u: [UInt16], at: Int) -> Int? {
        parenContent(u, at: at)?.close
    }

    private static func parenContent(_ u: [UInt16], at: Int) -> (close: Int, firstDigit: Int, lastDigit: Int, count: Int)? {
        guard at < u.count, u[at] == 0x28 else { return nil }
        var k = at + 1
        if k < u.count && u[k] == 0x2B { k += 1 }
        let first = k
        var count = 0
        var last = k
        var spaces = 0
        while k < u.count {
            if isDigitUnit(u[k]) {
                count += 1
                k += 1
                last = k
            } else if u[k] == 0x20 && spaces == 0 && count > 0 && k + 1 < u.count && isDigitUnit(u[k + 1]) {
                spaces += 1
                k += 1
            } else {
                break
            }
        }
        guard count >= 1, count <= 6, k < u.count, u[k] == 0x29 else { return nil }
        return (close: k, firstDigit: first, lastDigit: last, count: count)
    }

    private static func isBareDashUnit(_ c: UInt16) -> Bool {
        c == 0x2D || c == 0x2F || (c >= 0x2010 && c <= 0x2013) || c == 0x2212 || c == 0x30FC
    }

    /// 这一行里所有的数字链（从左到右、不重叠）。
    private static func bareChains(in u: [UInt16]) -> [BareChain] {
        var out: [BareChain] = []
        let n = u.count
        var i = 0
        while i < n {
            let startsParen = bareParenClose(u, at: i) != nil
            guard isDigitUnit(u[i]) || startsParen else {
                i += 1
                continue
            }
            if !bareStartAllowed(u, at: i) {
                var k = i
                if startsParen, let close = bareParenClose(u, at: i) { k = close + 1 }
                while k < n && isDigitUnit(u[k]) { k += 1 }
                i = max(k, i + 1)
                continue
            }
            let parsed = parseBareChain(u, from: i)
            if !parsed.chain.groups.isEmpty { out.append(parsed.chain) }
            i = max(parsed.end, i + 1)
        }
        return out
    }

    /// 一个数字组从 `j` 起（数字，或括号包着的数字）；后面紧挨字母、或接「小数点 / 逗号 + 数字」的不收（那是别的词或金额的一截）。
    private static func bareGroup(_ u: [UInt16], at j: Int) -> (group: BareGroup, valid: Bool)? {
        let n = u.count
        guard j < n else { return nil }
        var g: BareGroup
        if let paren = parenContent(u, at: j) {
            g = BareGroup(hitStart: j, hitEnd: paren.close + 1, digitStart: paren.firstDigit, digitEnd: paren.lastDigit,
                          digitCount: paren.count, isParen: true)
        } else if isDigitUnit(u[j]) {
            var k = j
            while k < n && isDigitUnit(u[k]) { k += 1 }
            g = BareGroup(hitStart: j, hitEnd: k, digitStart: j, digitEnd: k)
        } else {
            return nil
        }
        let after = g.hitEnd
        if after < n {
            let c = u[after]
            if isAlnumUnit(c) && !isDigitUnit(c) { return (g, false) }
            if (c == 0x2E || c == 0x2C) && after + 1 < n && isDigitUnit(u[after + 1]) { return (g, false) }
        }
        return (g, true)
    }

    private static func parseBareChain(_ u: [UInt16], from i: Int) -> (chain: BareChain, end: Int) {
        let n = u.count
        var chain = BareChain()
        var j = i
        var end = i
        while chain.groups.count < bareMaxGroups {
            guard let found = bareGroup(u, at: j) else { break }
            end = max(end, found.group.hitEnd)
            if !found.valid { break }
            chain.groups.append(found.group)
            end = found.group.hitEnd
            // 接缝
            let k = found.group.hitEnd
            if k >= n { break }
            // 括号包着的区号后面、或数字后面紧跟一个括号组：直接接上（`(021)12345678`、`03(1234)5678`）
            if (isDigitUnit(u[k]) && u[k - 1] == 0x29) || (u[k] == 0x28 && bareParenClose(u, at: k) != nil && !isZeroParen(u, at: k)) {
                chain.zeroParenAfter.append(false)
                j = k
                continue
            }
            var ks = k
            while ks < n && ks - k < 2 && isSoftSpaceUnit(u[ks]) { ks += 1 }
            if ks < n && isZeroParen(u, at: ks) {
                var m = ks + 3
                let mark = m
                while m < n && m - mark < 2 && isSoftSpaceUnit(u[m]) { m += 1 }
                if m < n && isDigitUnit(u[m]) {
                    chain.zeroParenAfter.append(true)
                    j = m
                    continue
                }
                break
            }
            if ks < n && isBareDashUnit(u[ks]) {
                var m = ks + 1
                if m < n && isSoftSpaceUnit(u[m]) { m += 1 }
                if m < n && (isDigitUnit(u[m]) || bareParenClose(u, at: m) != nil) {
                    chain.zeroParenAfter.append(false)
                    j = m
                    continue
                }
                break
            }
            if ks > k && ks < n && (isDigitUnit(u[ks]) || bareParenClose(u, at: ks) != nil) {
                chain.zeroParenAfter.append(false)
                j = ks
                continue
            }
            break
        }
        // zeroParenAfter 比 groups 少一格（最后一组后面没有接缝）；上面 append 在接缝处，但最后一组可能没接上就 break，补齐长度
        while chain.zeroParenAfter.count > max(0, chain.groups.count - 1) { chain.zeroParenAfter.removeLast() }
        return (chain, end)
    }

    private static func isZeroParen(_ u: [UInt16], at k: Int) -> Bool {
        k + 2 < u.count && u[k] == 0x28 && u[k + 1] == 0x30 && u[k + 2] == 0x29
    }

    // MARK: - 一条链里的命中

    private static func bareChainHits(_ chain: inout BareChain, units u: [UInt16], line: NSString, base: Int) -> [Hit] {
        var out: [Hit] = []
        // ① 单独一组 9–11 位：裸号码
        for g in chain.groups.indices {
            let group = chain.groups[g]
            guard group.length >= 9 && group.length <= 11 else { continue }
            chain.groups[g].consumed = true
            if bareNextToCurrency(line, from: group.hitStart, to: group.hitEnd) { continue }
            let digits = Array(u[group.digitStart..<group.digitEnd])
            if isCompactTimestamp(digits) { continue }
            let kind: Kind = isPhoneLike(digits) ? .phone : .number
            out.append(Hit(start: base + group.digitStart, end: base + group.digitEnd, kind: kind, always: false))
        }
        // ② 带分隔的窗口：从左往右，每个起点取最长的、像电话的那一个
        var s = 0
        let count = chain.groups.count
        while s < count {
            if chain.groups[s].consumed {
                s += 1
                continue
            }
            var best: Int? = nil
            var digits = 0
            var hasZeroParen = false
            var hasParen = false
            var e = s
            while e < count && !chain.groups[e].consumed {
                digits += chain.groups[e].length
                if e > s && chain.zeroParenAfter[e - 1] { hasZeroParen = true }
                if chain.groups[e].isParen && chain.groups[e].length >= 2 { hasParen = true }
                if digits > (hasZeroParen ? 14 : (hasParen ? 13 : 11)) { break }
                if e > s && digits >= 9 && separatedShapeIsPhone(chain.groups[max(0, s - 2)...e], contextBefore: s - max(0, s - 2),
                                                                  units: u, hasZeroParen: hasZeroParen) {
                    best = e
                }
                e += 1
            }
            if let last = best {
                let from = chain.groups[s].hitStart
                let to = chain.groups[last].hitEnd
                if !bareNextToCurrency(line, from: from, to: to) {
                    out.append(Hit(start: base + from, end: base + to, kind: .phone, always: false))
                }
                for k in s...last { chain.groups[k].consumed = true }
                s = last + 1
            } else {
                s += 1
            }
        }
        return out
    }


    /// 这一段紧挨着币种记号或币种代码吗（金额，不抹）。在 `currencyPrecedes` / `currencyFollows`（符号和三字码）之外，
    /// 再认前面的 `Rp` `RM` `kr` `zł` `kč`、后面的 `đ` `vnđ` `원` `kr` `zł` `kč`（印尼盾 / 越南盾 / 韩元 / 北欧 / 波兰 / 捷克的写法）。
    private static func bareNextToCurrency(_ line: NSString, from: Int, to: Int) -> Bool {
        if currencyPrecedes(line, at: from) || currencyFollows(line, at: to) { return true }
        var i = from - 1
        while i >= 0 && isSoftSpaceUnit(line.character(at: i)) { i -= 1 }
        if i >= 0 {
            var j = i
            if line.character(at: j) == 0x2E { j -= 1 }
            var letters = ""
            while j >= 0 && letters.count < 4, let scalar = Unicode.Scalar(line.character(at: j)), CharacterSet.letters.contains(scalar) {
                letters = String(Character(scalar)) + letters
                j -= 1
            }
            if ["rp", "rm", "kr", "zł", "kč", "tl", "ft"].contains(letters.lowercased()) && letters.count == (i - j) - (line.character(at: i) == 0x2E ? 1 : 0) {
                let before: UInt16 = j >= 0 ? line.character(at: j) : 0x20
                if !isAlnumUnit(before) { return true }
            }
        }
        var k = to
        while k < line.length && isSoftSpaceUnit(line.character(at: k)) { k += 1 }
        if k < line.length {
            var tail = ""
            var m = k
            while m < line.length && tail.count < 4, let scalar = Unicode.Scalar(line.character(at: m)), CharacterSet.letters.contains(scalar) {
                tail += String(Character(scalar))
                m += 1
            }
            if ["đ", "vnđ", "원", "kr", "zł", "kč", "ft", "tl"].contains(tail.lowercased()) { return true }
        }
        return false
    }

    // MARK: - 认形状

    /// 一串 9–11 位的裸数字像不像电话（去掉分隔以后）。不像的记 `[number]`。
    static func isPhoneLike(_ digits: [UInt16]) -> Bool {
        guard let first = digits.first, digits.count >= 9, digits.count <= 11 else { return false }
        let f = Int(first) - 0x30
        if f == 0 { return true }                                    // 0 开头（各国国内写法：法 / 荷 / 德 / 日 / 台 / 英 / 中国座机）
        switch digits.count {
        case 9: return [2, 6, 7, 8, 9].contains(f)                   // 西 / 葡的 9 位
        case 10: return f >= 2                                       // 美加 10 位、意大利手机 3xx
        default:                                                     // 11 位：中国手机 1[3-9]；美加带 1
            return f == 1 && digits.count > 1 && digits[1] >= 0x33
        }
    }

    /// `yyMMddHHmm`（十位紧凑时间戳）和十位 Unix 秒数（2020–2029）：不抹。
    private static func isCompactTimestamp(_ digits: [UInt16]) -> Bool {
        guard digits.count == 10 else { return false }
        func num(_ a: Int, _ b: Int) -> Int {
            var v = 0
            for k in a..<b { v = v * 10 + Int(digits[k]) - 0x30 }
            return v
        }
        if digits[0] == 0x31 && (digits[1] == 0x36 || digits[1] == 0x37) { return true }      // 1.6e9–1.79e9
        let yy = num(0, 2), mm = num(2, 4), dd = num(4, 6), hh = num(6, 8), mi = num(8, 10)
        return yy >= 20 && yy <= 39 && mm >= 1 && mm <= 12 && dd >= 1 && dd <= 31 && hh <= 23 && mi <= 59
    }

    /// 带分隔的一串（`groups` 至少两组、位数 9–11，带 `(0)` 的 9–14）像不像电话：
    ///  · 带 `(0)`：是（国家码 + `(0)` + 本地号的写法本来就只有电话用）；
    ///  · 第一组 0 开头（长度 ≥ 2）：是（法 / 荷 / 德 / 日 / 台 / 英 / 中国座机的国内写法）；
    ///  · 不 0 开头的按各国印刷格式一一列出（`[3,3,4]` 美加 / 意大利、`[3,4,4]` 中国手机、`[1,8]` 荷兰手机、`[3,3,3]` 西 / 葡 …）；
    ///  · 窗口里（连同它前面的两组，`contextBefore` = 其中只当上下文的组数）有「日 月 年」三连（`05 12 2026`、`2026 12 05`）的不是电话。
    fileprivate static func separatedShapeIsPhone(_ groups: ArraySlice<BareGroup>, contextBefore: Int = 0,
                                                  units u: [UInt16], hasZeroParen: Bool) -> Bool {
        let all = Array(groups)
        if windowHasADateShape(all, units: u) { return false }
        let list = Array(all.dropFirst(contextBefore))
        if hasZeroParen { return true }
        // 括号包着的区号（`(11) 91234-0000`、`55 (11) 91234-0000`、`(+34) 612 345 678`、`0(11)91234-0000`）：电话以外很少这么写
        if list.contains(where: { (g: BareGroup) -> Bool in g.isParen && g.length >= 2 }) { return true }
        let first = list[0]
        let firstDigit = Int(u[first.digitStart]) - 0x30
        if firstDigit == 0 { return first.length >= 2 }
        let lengths = list.map { (g: BareGroup) -> Int in g.length }
        switch lengths {
        case [1, 8]: return firstDigit == 6
        case [3, 3, 3], [3, 2, 2, 2]: return [6, 7, 8, 9].contains(firstDigit)
        case [3, 3, 4]: return firstDigit >= 2
        case [3, 7], [3, 6]: return firstDigit == 3
        case [1, 3, 3, 4]: return firstDigit == 1
        case [3, 4, 4]: return firstDigit == 1
        case [1, 2, 2, 2, 2]: return firstDigit == 6 || firstDigit == 7
        default: return false
        }
    }

    private static func groupValue(_ g: BareGroup, units u: [UInt16]) -> Int {
        var v = 0
        for k in g.digitStart..<g.digitEnd { v = v * 10 + Int(u[k]) - 0x30 }
        return v
    }

    /// 窗口里有没有「日 月 年」「年 月 日」三连（年 = 四位、1900–2100；月日各 1–2 位、月 ≤ 12 或日 ≤ 12 能对上）。
    private static func windowHasADateShape(_ list: [BareGroup], units u: [UInt16]) -> Bool {
        guard list.count >= 3 else { return false }
        for i in 0...(list.count - 3) {
            let a = list[i], b = list[i + 1], c = list[i + 2]
            let isYear = { (g: BareGroup) -> Bool in
                g.length == 4 && groupValue(g, units: u) >= 1900 && groupValue(g, units: u) <= 2100
            }
            let isMD = { (g: BareGroup) -> Bool in g.length >= 1 && g.length <= 2 }
            if isYear(a) && isMD(b) && isMD(c) { return true }
            if isMD(a) && isMD(b) && isYear(c) { return true }
        }
        return false
    }

    // MARK: - 点分写法（`06.12.34.56.78`、`0475.12.34.56`、`079.123.45.67`、`0161.496.0732`）

    /// 点分的电话：用点连着的一串数字组，0 开头；4 组以上（每组 1–4 位）、或 3 组且每组都 ≥ 3 位（第一组 ≥ 3）；一共 9–11 位。
    /// 不是 IP 地址（4 组、每组 ≤ 3 位且 ≤ 255、第一组就一位的；`079.123.45.67` 第一组带前导 0，IP 不这么写）。金额只有一个点，千分位不会 0 开头，所以不会撞上。
    private static func dottedPhoneHits(units u: [UInt16], line: NSString, base: Int) -> [Hit] {
        var out: [Hit] = []
        let n = u.count
        var i = 0
        while i < n {
            guard isDigitUnit(u[i]) else {
                i += 1
                continue
            }
            var j = i
            var lengths: [Int] = []
            while true {
                var k = j
                while k < n && isDigitUnit(u[k]) { k += 1 }
                lengths.append(k - j)
                j = k
                if j + 1 < n && u[j] == 0x2E && isDigitUnit(u[j + 1]) { j += 1 } else { break }
            }
            let start = i
            let end = j
            i = max(end, i + 1)
            guard lengths.count >= 3, u[start] == 0x30, bareStartAllowed(u, at: start) else { continue }
            if end < n && (isAlnumUnit(u[end]) || ((u[end] == 0x2C || u[end] == 0x2E) && end + 1 < n && isDigitUnit(u[end + 1]))) { continue }
            let digits = lengths.reduce(0, +)
            guard digits >= 9 && digits <= 11 else { continue }
            let shapeOK: Bool
            if lengths.count >= 4 {
                shapeOK = lengths.allSatisfy { (l: Int) -> Bool in l >= 1 && l <= 4 }
            } else {
                shapeOK = lengths[0] >= 3 && lengths.allSatisfy { (l: Int) -> Bool in l >= 3 }
            }
            guard shapeOK else { continue }
            if lengths.count == 4 && lengths[0] == 1 && lengths.allSatisfy({ (l: Int) -> Bool in l <= 3 }) {
                var isIP = true
                var p = start
                for l in lengths {
                    var v = 0
                    for k in p..<(p + l) { v = v * 10 + Int(u[k]) - 0x30 }
                    if v > 255 { isIP = false }
                    p += l + 1
                }
                if isIP { continue }
            }
            if bareNextToCurrency(line, from: start, to: end) { continue }
            out.append(Hit(start: base + start, end: base + end, kind: .phone, always: false))
        }
        return out
    }

    // MARK: - 折成两行的号码

    /// 识字把一个号码断成两行：前一行以数字组结尾（后面只剩空白）、后一行整行就是数字组 ⇒ 两行合起来按「带分隔的窗口」认，
    /// 认得出的话两行各抹成一个 `[phone]`（和 IBAN 折行同一个做法：按行各一个记号）。
    /// 只拿还没被别的规则认走的组；两边的组各取最多 5 个，取位数最多的那一种接法。
    private static func brokenAcrossLinesHits(lines: [String], lineUnits: [[UInt16]], starts: [Int],
                                              chains: inout [[BareChain]]) -> [Hit] {
        var out: [Hit] = []
        guard lines.count > 1 else { return out }
        for index in 0..<(lines.count - 1) {
            guard let tail = chains[index].last, chains[index + 1].count == 1, let head = chains[index + 1].first else { continue }
            let u1 = lineUnits[index]
            let u2 = lineUnits[index + 1]
            guard let tailEnd = tail.groups.last?.hitEnd, let headStart = head.groups.first?.hitStart,
                  let headEnd = head.groups.last?.hitEnd else { continue }
            if !u1[tailEnd...].allSatisfy({ (c: UInt16) -> Bool in isBlankUnit(c) }) { continue }
            if !u2[..<headStart].allSatisfy({ (c: UInt16) -> Bool in isBlankUnit(c) }) { continue }
            if !u2[headEnd...].allSatisfy({ (c: UInt16) -> Bool in isBlankUnit(c) }) { continue }
            // 前一行的尾巴：从后往前连着的、还没被认走的组
            var tailFrom = tail.groups.count
            while tailFrom > 0 && !tail.groups[tailFrom - 1].consumed && tail.groups.count - tailFrom < 5 { tailFrom -= 1 }
            var headTo = 0
            while headTo < head.groups.count && !head.groups[headTo].consumed && headTo < 5 { headTo += 1 }
            guard tailFrom < tail.groups.count, headTo > 0 else { continue }

            var best: (a: Int, b: Int, digits: Int)? = nil
            for a in 1...(tail.groups.count - tailFrom) {
                for b in 1...headTo {
                    let left = Array(tail.groups[(tail.groups.count - a)...])
                    let right = Array(head.groups[..<b])
                    let digits = left.reduce(0) { (acc: Int, g: BareGroup) -> Int in acc + g.length }
                        + right.reduce(0) { (acc: Int, g: BareGroup) -> Int in acc + g.length }
                    if digits < 9 || digits > 11 { continue }
                    // 两行的数字挪到同一份 units 里判形状：只要位数和第一位，这里用 lengths 版本
                    if !brokenShapeIsPhone(left: left, leftUnits: u1, right: right, rightUnits: u2) { continue }
                    if let current = best, current.digits >= digits { continue }
                    best = (a, b, digits)
                }
            }
            guard let pick = best else { continue }
            let leftFrom = tail.groups[tail.groups.count - pick.a].hitStart
            let rightTo = head.groups[pick.b - 1].hitEnd
            let ns1 = lines[index] as NSString
            let ns2 = lines[index + 1] as NSString
            if bareNextToCurrency(ns1, from: leftFrom, to: ns1.length) || bareNextToCurrency(ns2, from: 0, to: rightTo) { continue }
            out.append(Hit(start: starts[index] + leftFrom, end: starts[index] + tailEnd, kind: .phone, always: false))
            out.append(Hit(start: starts[index + 1] + headStart, end: starts[index + 1] + rightTo, kind: .phone, always: false))
            for k in (tail.groups.count - pick.a)..<tail.groups.count { chains[index][chains[index].count - 1].groups[k].consumed = true }
            for k in 0..<pick.b { chains[index + 1][0].groups[k].consumed = true }
        }
        return out
    }

    /// 两行拼起来的形状：先拼成一份虚拟的数字（组之间一个空格）再走 `separatedShapeIsPhone`。
    private static func brokenShapeIsPhone(left: [BareGroup], leftUnits: [UInt16], right: [BareGroup], rightUnits: [UInt16]) -> Bool {
        var virtual: [UInt16] = []
        var groups: [BareGroup] = []
        for (list, units) in [(left, leftUnits), (right, rightUnits)] {
            for g in list {
                if !virtual.isEmpty { virtual.append(0x20) }
                let from = virtual.count
                virtual += Array(units[g.digitStart..<g.digitEnd])
                groups.append(BareGroup(hitStart: from, hitEnd: virtual.count, digitStart: from, digitEnd: virtual.count))
            }
        }
        return separatedShapeIsPhone(groups[...], units: virtual, hasZeroParen: false)
    }
}
