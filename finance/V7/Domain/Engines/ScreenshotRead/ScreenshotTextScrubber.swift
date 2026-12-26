//
//  ScreenshotTextScrubber.swift
//  finance · v7 · 截图记账交给掌柜 AI 读：发出去之前，在手机上把识别出的文字里的个人信息抹掉，再截字
//  （方案 `1.1-材料/截图识别发Claude/方案.md` §2.3、§2.3a；所有者裁定 `docs/v7/ai/RULINGS.md` 第 190 条（题 213）、
//   第 201 条（题 500：按标签抹短号码）、第 197 条（题 493：人名不抹））
//
//  ## 1. 抹什么、换成什么（行数不变，版面还是对的）
//   · 邮箱 → `[email]`；电话 → `[phone]`；地址 → `[address]`（按行换：一行地址一个记号）；
//   · 长串号码 → `[number]`：数字够 12 位的一串（组间可夹 1–3 个空格 / 短横 / 点 / 斜杠）、IBAN 的样子、系统认出的付款账号（`.paymentIdentifier`）；
//   · 裸的 9–11 位数字（没有标签、没有加号）：像电话的 → `[phone]`，别的 → `[number]`（金额 / 紧凑日期时间戳除外；`+BareNumbers.swift`）；
//   · 题 500：号码前面写着账号 / 分行号 / 税号 / 身份号这类标签的，不管几位都抹成 `[number]`（8–11 位的短号码靠这条）。
//     标签表九种语言在 `ScreenshotTextScrubber+Labels.swift`；四种摆法（标签后紧跟 / 隔一个 TAB / 标签单独一行、号码在下一行 /
//     一行全是标签、下一行按 TAB 对着是值）都认。
//   · 抹之前先把全角转成半角（`normalized` → `foldFullWidth`，一对一，位置不变；审查 P0-6）：全角数字、字母、`＠` 一律转，标点和全角空格只在数字里转
//     （`０３－１２３４` `ａｎｎａ＠…` `￥１，２８０` 才能被下面的认法认出来）；`：` `／` 不转（转了 `合计：63.5` 的合计会被当时刻）。发出去的也是转过的那一份。
//
//  ## 2. 怎么认
//   · 系统的 DataDetection（iOS 26 起的 `dataDetectorMatches`；本机 iPhoneOS 27.2 SDK 的 swiftinterface 核过：`.emailAddress` /
//     `.phoneNumber` / `.postalAddress` / `.paymentIdentifier`，命中的 `range` 是可选的 `Range<String.Index>`）认电话、地址、邮箱、付款账号；
//   · 系统识别有哨兵（审查 P0-5）：异步入口 `scrub(_:detector:…)` 发之前先让同一个识别入口认一句内置的已知文字（`sentinelText`：地址 + 电话 + `+44` 电话），
//     电话和地址都认出来才算正常；认不出、或超时没回 ⇒ `Outcome.systemCheck == .failed`，`ScreenshotCloudReader.prepare` 这一次不发（`detector_unavailable`）；通过的记 5 分钟。
//     同步核心不碰系统识别，`systemCheck` 是 `.notChecked`，一样不发。
//   · 再加不依赖系统的纯规则（`ScreenshotTextScrubber+Detectors.swift`）：邮箱的宽松写法（防识字读断 `anna.k @example.com`）、
//     IBAN、12 位以上的数字、按标签的号码、兜底的电话（带 `+` 的国际写法、标着「电话」的号码——方案只写了系统那一条，
//     电话是「必须 0 漏」的一项，系统在没有地区线索时认不认得本地写法没法在这里验，所以多加这两条，照样只多抹不少抹）。
//   · 欧陆地址（纯规则，不依赖系统）：合流写手 INT 在宿主上用探针实测过（探针在写手临时目录 `INT/probe/`，不进仓库），系统的 `.postalAddress` 只认门牌在前的英美写法，德式「街名 门牌⏎邮编 城市」、
//     法式 `Rue de Rivoli 12⏎75001 Paris`、西式 `Calle Mayor 5⏎28013 Madrid` 一律不认。所以另认「邮编 + 城市」那一行，
//     并要求它上一行像街道行（九种语言的街道词 + 门牌号）或下一行是国名；命中就把街道行、邮编行、国名行按行换成 `[address]`。
//     只有邮编行、上下文对不上的不抹（`2026 Dezember`、`1000 Punkte` 不是地址）。
//   · 标着「地址」的行（纯规则）：`地址:`、`收货地址`、`Billing address`、`Lieferadresse`、`Anschrift`、`Adresse`、`Indirizzo`、`Dirección`、`Morada`、`Adres` 后面的值
//     （同一行，到 TAB 或行尾）。系统的 `.postalAddress` 认不认中文地址（2026-12-11 在 iPhone 17 Pro 模拟器 CB880E08、iOS 27.2 上用一次性探针实测）：
//     认得 `上海市浦东新区幸福路88号`、`幸福路88弄6号1203室`、`北京市朝阳区建国路88号院3号楼2单元501室`、`台北市信義區信義路五段7號`、`浙江省杭州市西湖区文三路90号3幢2层`、
//     `新界沙田例子街8號3樓`、`幸福路88号`（单独成句时）；**不认**带标签前缀的整行 `地址:幸福路88弄6号1203室`（一个命中都没有），所以标着「地址」的值靠这一条纯规则。
//     只测了这一台、这一个系统版本、这几句，别的地区设置 / 系统版本 / 写法认不认没验（所以另有 `chineseAddressHits` 和哨兵）。
//     标签单独一行、或标签行上只有一个人名时，往下最多抹 3 行地址行（带数字的行 + 紧跟的国名行），人名行跳过（题 493 A），
//     遇到空行 / 带 TAB / 带冒号 / 金额 / 日期 / 另一个标签就停（`Delivering to⏎Jane Doe⏎14 Market Row`）。
//   · 没写「地址」两个字的中文地址（审查 P0-4，`chineseAddressHits`）：（行政区）+ 路名 + 门牌数字 + 号 / 號（+ 楼室单元）按结构认，只抹认出来的那一段；
//     前面有行政区、或门牌后面紧跟楼室单元、或这一块（TAB 块）里只有这一段，三条至少一条成立才抹（`幸福路88号小馆` 这种店名行不中）。
//   · 荷 / 德词尾街道词（`…straat / laan / plein / weg / gracht / kade / straße / str. / allee / platz / gasse` + 门牌）、波兰 `ul.` / `al.` 开头的街道行，
//     单独一行也抹（词尾不放 `ring`：会撞 `sharing`）。英式 / 法式「门牌在前、没有邮编」不抹：和订单行同形。
//   · 几处认法的命中先合并成一段再换；按行切开，一行一个记号。
//
//  ## 3. 不抹什么、为什么
//   · 金额、币种符号、日期、时刻、店名、网址、商品：模型要读的就是它们。
//   · 遮住的卡号（`**** 4821` / `•••• 4821`）：只剩 4 位，付款卡名本来就发（同意卡第 2 行写着）。
//   · 人名（题 493 A）：不抹；隐私政策写明「截图上印着的名字可能随文字发出」（合规那一轮补）。
//   · 宁可多抹：认不准是谁的就抹——店自己的地址、电话、订单号一起抹掉没关系，读这一笔用不上。
//
//  ## 4. 号码压过金额，但金额不许被悄悄抹掉（方案 §2.3a 第 1 条，两头都有单测）
//   · **总是抹**（`always`）：邮箱、IBAN、12 位以上的数字、付款账号、地址。哪怕 `DraftAudit.moneyMentions` 把里面几段当成了金额
//     （`Überweisung EUR⇥an DE89 3704 …` 那一行，带币种代码的行会把整数也放进来）。
//   · **和金额 / 日期重叠就不抹这一处**（`always == false`）：电话（系统的 + 兜底的）、按标签抹的短号码。
//     只在「重叠的那个金额自己带小数、或紧挨着币种记号 / 币种代码、或左边有总额字样」、或者重叠了一个印着的日期时才算；
//     仅仅因为所在行有币种代码才被放进来的整数不算（电话印在带 `EUR` 又没有带小数金额的行上，照抹）。
//     做法：把这一段换成记号之后重算这一行的 `moneyMentions` / `printedDates`，看有没有真金额或日期被带走（`segmentCostsAnAmountOrADate`）。
//     按标签抹的短号码只查真金额、不查日期：标签说它是分行号，`Sort code 07-01-16` 就是分行号（四位年的日期在认号码时已经排除了）。
//     电话「像日期」的例外（审查 P0-1）：被带走的日期要是**整个落在这一段里面、而且这一段的数字比日期多**（`Tel 06-12-20-25-33`：10 位对 6 位），
//     那个「日期」只是电话号码自己的前半截，照抹（`printedDatesInside`）；日期有一部分在这段外面、或位数不比日期多（`Tel 06-12-2020`），照旧放过。
//   · **要求二（兜底）**：抹完整段文字再算一遍 `moneyMentions` 的**全量**（不是截到 20 个的 `amountChoices` 候选——
//     抹掉账号会空出名额，让别的数挤进前 20，列表本来就会变），和抹之前比。只许「落在被抹掉那一段里的、不是真金额的」那些变；
//     真金额 = 自己带小数的、紧挨币种记号或币种代码的、左边有总额字样的。别的任何变化（真金额没了、多出新的、没抹掉的地方少了）
//     ⇒ `realAmountsChanged = true`，调用方这一次不发。拿不准就按变了算。
//     · **按位置判**：消失的那个金额在原文里的位置必须落在某个被抹掉的区间里；不在（比如被抹的那一段带着这一行唯一的币种记号，
//       别处的整数跟着掉出候选）就是变了。
//     · 同一行同一个数值有好几份、分不清掉的是哪一份时：这一组里只要有一份是真金额、而数量少了，就算变了（保守）。
//     · 「紧挨」：数字和币种记号 / 代码之间只隔普通空格（不含 TAB：TAB 是识字块与块的分隔）；`元` `圓` `円` 只在数字**后面**才算
//       （中文地址「2 单元 501 室」的「元」被 `lineLooksMonetary` 当币种记号，楼号房号因此成了候选，但它们不是真金额）。
//     · 「左边有总额字样」按**整词**认（`DraftAudit.totalKeywords` 加 `balanceDuePhrases`）：`totalKeywords` 在 `moneyMentions` 里是「包含就算」，
//       会撞上词中间的字母（`Summerfield` 里的 SUMME、`Réservation` 里的 VAT），拿它的标志当「真金额」会把带这类词的地址误判成「金额变了」。
//       所以这里不信 `isTotalish` / `isDecoy` 两个标志，自己重判；德语复合词（`Gesamtsumme`）列了几个例外。
//     · 标志位的变化（`isTotalish` / `isDecoy`）只在候选多到会被 `amountChoices` 的 20 个上限截断时才算变化。
//
//  ## 5. 截字（抹完之后再截）
//   抹完字数（`String.count`）超过 12,000：前 8,000 + 换行 + `[… 省略了 N 字 …]` + 换行 + 后 4,000。N 是不带千分位的纯数字（带逗号会被当成金额候选）。
//
//  ## 6. 抹完的字只在内存里
//   ⛔ 不落盘、不进诊断面包屑（`LedgerDiagnostics` 一个字都不写）、不 print。`Outcome` 只给各类的处数，不给被抹掉的字。
//

import Foundation
import DataDetection

enum ScreenshotTextScrubber {

    /// 抹掉的是哪一类（只给数，不给字）。
    enum Kind: String, CaseIterable, Sendable { case email, phone, address, number }

    struct Outcome: Sendable, Equatable {
        /// 抹完、并且已经截过字（> 12,000 字时）的那段字 —— 就是要发出去的 `text`。只在内存里。
        var text: String
        /// 各类抹了几处（四类都有键，没抹的是 0；`number` 里含按标签抹的短号码；地址一行算一处）。
        var counts: [Kind: Int]
        /// 其中按标签抹的短号码几处（题 500；也算在 counts[.number] 里）。和别的认法重叠、一起合并的不算在这里。
        var labeledShortNumbers: Int
        /// 要求二：抹完真金额变了（方案 §2.3a 第 1 条）⇒ 调用方这一次不发。
        var realAmountsChanged: Bool
        /// 截字时省掉的字数（N）；没截 = nil。
        var omittedCharacters: Int?
        /// 系统识别查验的结果（审查 P0-5）：异步入口发之前先让同一个识别入口认一句内置的已知文字（`sentinelText`），
        /// 电话和地址都认出来 = `.passed`；认不出、或超过时限没回 = `.failed`；同步核心不碰系统识别 = `.notChecked`。
        /// `ScreenshotCloudReader.prepare` 只在 `.passed` 时才可能发：没走哨兵的 `Outcome`（测试里手拼的也算）一律不发。
        var systemCheck: SystemCheck
    }

    /// 系统识别查验的三态（见 `Outcome.systemCheck`）。
    enum SystemCheck: Sendable, Equatable { case passed, failed, notChecked }

    static let truncateThreshold = 12_000, keepHead = 8_000, keepTail = 4_000

    /// 一个要抹的段（UTF-16 偏移，相对整段文字；`ScreenshotTextScrubber+Detectors.swift` 里各认法都返回它）。
    /// 起名 `Hit` 而不是 `Span`：标准库新版本里有个泛型 `Span`。
    struct Hit: Equatable, Sendable {
        var start: Int
        var end: Int
        var kind: Kind
        /// true = 总是抹（哪怕会带走金额 / 日期：邮箱、IBAN、12 位以上的数字、付款账号、地址）；
        /// false = 和真金额或印着的日期重叠就不抹这一处（电话、按标签抹的短号码）。
        var always: Bool
        /// 只由「按标签」这一条认出来的（计入 `labeledShortNumbers`）。
        var labeledOnly: Bool = false
    }

    // MARK: - 入口

    /// 抹 → 再截字（截字在抹完之后）。异步是因为系统的 DataDetection 是异步的。
    ///
    /// 系统识别可以换掉（`detector`，nil = 生产的 `systemSpans(in:)`），而且**先查哨兵**（审查 P0-5）：让同一个识别入口先认一句内置的已知文字（`sentinelText`），
    /// 电话和地址都认出来才算正常；认不出、或超过 `sentinelDeadline` 没回（不等它）⇒ 返回的 `Outcome.systemCheck == .failed`，调用方（`ScreenshotCloudReader.prepare`）这一次不发。
    /// 没通过时不再识别真文字，只做纯规则那一半（返回的字只在内存里，不会发）。
    /// 哨兵通过的结果记在 `sentinelCache` 里（默认：用生产识别入口时 = `SentinelCache.production`，换了识别入口时 = 不用缓存、每一次都查）。
    static func scrub(_ text: String,
                      detector: SystemDetector? = nil,
                      sentinelDeadline: TimeInterval = ScreenshotTextScrubber.sentinelDeadline,
                      sentinelCache: SentinelCache? = nil) async -> Outcome {
        let source = normalized(text)
        let detect: SystemDetector = detector ?? { (text: String) async -> [Hit] in await systemSpans(in: text) }
        let cache: SentinelCache? = sentinelCache ?? (detector == nil ? SentinelCache.production : nil)

        if cache?.isFresh != true {
            let probe = await WalletShopRace.run(seconds: sentinelDeadline) { () -> [Hit] in
                await detect(sentinelText)
            }
            guard let probe, sentinelPasses(probe) else {
                var outcome = scrub(source, systemSpans: [])
                outcome.systemCheck = .failed
                return outcome
            }
            cache?.recordPass()
        }
        let system = await detect(source)
        var outcome = scrub(source, systemSpans: system)
        outcome.systemCheck = .passed
        return outcome
    }

    /// 核心（同步、纯函数）。`systemSpans` 是系统数据识别给的命中——单测可以直接塞假命中进来，
    /// 好把「和金额重叠就不抹」「地址 / 单元」这些逻辑钉死，不用依赖模拟器上的系统识别认不认得某种写法。
    static func scrub(_ text: String, systemSpans: [Hit]) -> Outcome {
        let source = normalized(text)
        let lines = source.components(separatedBy: .newlines)
        let lineUnits: [[UInt16]] = lines.map { Array($0.utf16) }
        var starts: [Int] = []
        var offset = 0
        for units in lineUnits {
            starts.append(offset)
            offset += units.count + 1      // 每个换行符是一个 UTF-16 单元（`normalized` 已把 \r\n 并成 \n）
        }
        let regexes = ScrubLabelRegexes.make()

        var found = systemSpans
        for index in lines.indices {
            found += lineSpans(lines[index], units: lineUnits[index], base: starts[index], regexes: regexes)
        }
        found += labelOnlyLineSpans(lines: lines, lineUnits: lineUnits, starts: starts, regexes: regexes)
        found += labelColumnHits(lines: lines, lineUnits: lineUnits, starts: starts, regexes: regexes)
        found += phoneLabelOnlyLineSpans(lines: lines, lineUnits: lineUnits, starts: starts, regexes: regexes)
        found += ibanFoldedHits(lineUnits: lineUnits, starts: starts)
        found += cardChainHits(lineUnits: lineUnits, starts: starts)
        found += continentalAddressHits(lineUnits: lineUnits, starts: starts)
        found += labeledAddressHits(lines: lines, lineUnits: lineUnits, starts: starts)
        found += narrowStreetHits(lineUnits: lineUnits, starts: starts)
        found += chineseAddressHits(lines: lines, lineUnits: lineUnits, starts: starts)
        // 裸号码（9–11 位）最后加、而且和别的认法重叠的不要：账号 / IBAN / 标签号码 / 系统命中各自的种类和范围照旧（不被改记成 `[phone]`）。
        let others = found
        let extra = bareNumberHits(lines: lines, lineUnits: lineUnits, starts: starts)
            + idShapeHits(lines: lines, lineUnits: lineUnits, starts: starts)
        found += extra.filter { (bare: Hit) -> Bool in
            !others.contains { (other: Hit) -> Bool in other.start < bare.end && bare.start < other.end }
        }
        found += japaneseAddressHits(lines: lines, lineUnits: lineUnits, starts: starts)

        let segments = lineSegments(of: merge(found), lineUnits: lineUnits, starts: starts)

        // 「总是抹」的直接收；「重叠就不抹」的逐段试换，带走真金额或日期的那一段放过。
        // 逐段试换要把整行的 `moneyMentions` 重算一遍，一行里这样的段很多时耗时 ∝ 段数 × 数字块数 × 行长（复核 P2-A）。所以：
        //  · 每一行抹之前的 `printedDates` / `moneyMentions` 只算一次（缓存）；
        //  · 一行里这样的段超过 `maxTrialSegmentsPerLine` 个、或全篇试换的总活超过 `maxTrialWork`（每行 (段数 + 1) × 数字块数 × 行长，加起来）时，
        //    这一行不再逐段试，这些段全抹——真金额要是因此丢了，交给下面的「要求二」兜底（`realAmountsChanged`，这一次不发）。
        var guardedPerLine: [Int: Int] = [:]
        for segment in segments where !segment.hit.always { guardedPerLine[segment.line, default: 0] += 1 }
        var untriedLines = Set<Int>()
        var trialBudget = maxTrialWork
        for line in guardedPerLine.keys.sorted() {
            let count = guardedPerLine[line] ?? 0
            let cost = (count + 1) * lineWork(lineUnits[line])
            if count > maxTrialSegmentsPerLine || cost > trialBudget {
                untriedLines.insert(line)
            } else {
                trialBudget -= cost
            }
        }
        var scanned: [Int: LineScan] = [:]
        var accepted: [Segment] = []
        for segment in segments {
            if segment.hit.always || untriedLines.contains(segment.line) {
                accepted.append(segment)
                continue
            }
            let range = NSRange(location: segment.start, length: segment.end - segment.start)
            // 按标签抹的短号码不查日期：标签说它是分行号，`07-01-16` 就是分行号（四位年的日期在认号码时已经排除了）。
            let guardsDates = !segment.hit.labeledOnly
            let scan = scanned[segment.line] ?? LineScan(line: lines[segment.line])
            scanned[segment.line] = scan
            if segmentCostsAnAmountOrADate(line: lines[segment.line], scan: scan, range: range,
                                           token: token(for: segment.hit.kind), checkDates: guardsDates) {
                continue
            }
            accepted.append(segment)
        }
        accepted.sort { (a: Segment, b: Segment) -> Bool in a.globalStart < b.globalStart }

        // 不再逐段试的行（段太多 / 总活用完）全抹之前，比一次「这一行的段全抹完」前后印着的日期：少了日期 ⇒ 这一次不发（复核 P2-1）。
        let untriedLosesADate = untriedLinesLoseADate(untried: untriedLines, accepted: accepted, lines: lines)

        var counts: [Kind: Int] = [:]
        for kind in Kind.allCases { counts[kind] = 0 }
        var labeled = 0
        var erased: [Int: [NSRange]] = [:]      // 行号 → 这一行里被抹掉的区间（行内 UTF-16 偏移）
        for segment in accepted {
            counts[segment.hit.kind, default: 0] += 1
            if segment.hit.labeledOnly { labeled += 1 }
            erased[segment.line, default: []].append(NSRange(location: segment.start, length: segment.end - segment.start))
        }

        var scrubbed = source
        if !accepted.isEmpty {
            let all = Array(source.utf16)
            var out: [UInt16] = []
            var cursor = 0
            for segment in accepted {
                out += all[cursor..<segment.globalStart]
                out += Array(token(for: segment.hit.kind).utf16)
                cursor = segment.globalEnd
            }
            out += all[cursor...]
            scrubbed = String(decoding: out, as: UTF16.self)
        }

        var realChanged = untriedLosesADate
        if !accepted.isEmpty {
            let before = DraftAudit.moneyMentions(in: source)
            let after = DraftAudit.moneyMentions(in: scrubbed)
            realChanged = realChanged || losesARealAmount(before: before, after: after, lines: lines, erased: erased)
        }

        let cut = truncate(scrubbed)
        return Outcome(text: cut.text, counts: counts, labeledShortNumbers: labeled,
                       realAmountsChanged: realChanged, omittedCharacters: cut.omitted, systemCheck: .notChecked)
    }

    /// 截字规矩单独可测：字数（`String.count`）> 12,000 ⇒ 前 8,000 + "\n" + 记号 + "\n" + 后 4,000；否则原样、nil。
    /// 记号 = "[… 省略了 N 字 …]"（… 是 U+2026，N 是不带千分位的纯数字 = 省掉的字数）。
    static func truncate(_ text: String) -> (text: String, omitted: Int?) {
        let characters = Array(text)
        guard characters.count > truncateThreshold else { return (text, nil) }
        let omitted = characters.count - keepHead - keepTail
        let head = String(characters[0..<keepHead])
        let tail = String(characters[(characters.count - keepTail)...])
        let marker = "[\u{2026} 省略了 \(omitted) 字 \u{2026}]"
        return (head + "\n" + marker + "\n" + tail, omitted)
    }

    // MARK: - 系统的数据识别

    /// DataDetection 认电话、地址、邮箱、付款账号。电话 `always: false`（和真金额 / 日期重叠就不抹）；其余总是抹。
    /// ⚠️ 系统在模拟器里认不认得某种地址 / 电话，这一阶段没法跑来看：依赖它的单测写成「这一类该抹」的断言，机器归我们之后按实跑调。
    static func systemSpans(in text: String) async -> [Hit] {
        let types: DataDetector.MatchType = [.emailAddress, .phoneNumber, .postalAddress, .paymentIdentifier]
        var out: [Hit] = []
        for await match in text.dataDetectorMatches(types) {
            guard let range = match.range else { continue }
            let ns = NSRange(range, in: text)
            guard ns.location != NSNotFound, ns.length > 0 else { continue }
            let kind: Kind
            var always = true
            switch match.details {
            case .emailAddress:
                kind = .email
            case .phoneNumber:
                kind = .phone
                always = false
            case .postalAddress:
                kind = .address
            case .paymentIdentifier:
                kind = .number
            default:
                continue
            }
            out.append(Hit(start: ns.location, end: ns.location + ns.length, kind: kind, always: always))
        }
        return out
    }

    // MARK: - 抹之前先看一眼：太长、太「重」的这一次不发（审查 P2-3）

    /// 原文长度（UTF-16 单元）的上限：超过 ⇒ `ScreenshotCloudReader.prepare` 这一次不发（`.textTooLong`），连抹都不抹。
    /// 依据（模拟器 CB880E08 实测，`prepare` 全流程 = 系统识别 + 抹 + 取候选，毫秒）：
    ///  · `评测/dev/` 120 题里最长的一题（dev-long-en-02）18,915 个单元（抹一遍 68 ms）；最慢的一题是 13,570 个单元的中文长页（dev-long-zh-01，402 ms）；整个 dev 的最长一行 159 个单元；
    ///  · 对 50,000 个单元的最坏输入量过（一行很长的空格、字母、数字串、满是 `@` / TAB / `.`、几千行短行、十几种语言的地址 / 电话 / 邮箱密集行……）：
    ///    除了「一行里很多整数」（下面 `maxScrubWork` 管）之外都在 0.6 秒以内；唯一超过 2 秒的是**地址密集的中文行**（`上海市浦东新区幸福路88号⏎` 重复）：
    ///    35,000 个单元 2.06 秒、50,000 个单元 2.53 秒，其中系统识别单独就占 2.1 秒（50,000 个单元），那一半不在这里能修。
    ///    所以上限从领班先定的 50,000 降到 30,000（线性外推约 1.7 秒），是 dev 最长那题的 1.6 倍；一屏截图的文字远到不了这个数。
    static let maxInputUnits = 30_000

    /// 「抹信息要做多少活」的估算（`scrubWork(of:)`）的上限。
    /// 为什么比总长更紧：`DraftAudit.moneyMentions`（抹信息前后各算一次、`prepare` 取候选再算一次，不是这一批能改的文件）对「一行里很多个整数」是平方级的，
    /// 实测约 1.3 微秒 × 这一行的数字块数 × 行长（`1 1 1 …` 的一行：2,000 个单元 2.6 秒、4,000 个 10.7 秒、8,000 个 41.6 秒），几万个单元以内的恶意输入照样要几十秒。
    /// 300,000 = dev 里最重的一题（dev-long-pl-01，78,463）的 3.8 倍。上限处实测 `prepare` 全流程（模拟器 CB880E08）：
    /// 15 行 × 每行 100 个整数（估算恰好 300,000）1.48 秒；30 行 × 每行 70 个整数（294,000）1.67 秒；一行 387 个整数（299,538）0.86 秒。
    /// （先定的 400,000：20 行 × 每行 100 个整数的 `prepare` 1.94 秒，离 2 秒太近，改成 300,000。）
    static let maxScrubWork = 300_000

    /// 抹信息要做多少活的估算：每一行（`\n` `\r` U+2028 U+2029 等 `CharacterSet.newlines` 里的字符断行）的「数字块数 × 行长（UTF-16 单元）」加起来。
    /// 全角数字先转半角再数（和抹信息看到的是同一份字）。
    static func scrubWork(of text: String) -> Int {
        var total = 0
        var runs = 0
        var length = 0
        var inDigits = false
        for unit in normalized(text).utf16 {
            if let scalar = Unicode.Scalar(unit), CharacterSet.newlines.contains(scalar) {
                total += runs * length
                runs = 0
                length = 0
                inDigits = false
                continue
            }
            length += 1
            let isDigit = isDigitUnit(unit)
            if isDigit && !inDigits { runs += 1 }
            inDigits = isDigit
        }
        return total + runs * length
    }

    /// 超出上限（总长，或估算的活太多）：这一次不抹、不发。
    static func exceedsLimits(_ text: String) -> Bool {
        text.utf16.count > maxInputUnits || scrubWork(of: text) > maxScrubWork
    }

    /// 什么都没抹、什么都没有的 `Outcome`（`prepare` 在太长时交回的那份）。
    static func emptyOutcome() -> Outcome {
        var counts: [Kind: Int] = [:]
        for kind in Kind.allCases { counts[kind] = 0 }
        return Outcome(text: "", counts: counts, labeledShortNumbers: 0, realAmountsChanged: false,
                       omittedCharacters: nil, systemCheck: .notChecked)
    }

    // MARK: - 系统识别的查验：哨兵（审查 P0-5）

    /// 系统识别的入口（可以换掉）：交一段文字，回命中。生产 = `systemSpans(in:)`；单测换成「什么都不返回」「永远不回」「只认电话」的假识别。
    typealias SystemDetector = @Sendable (String) async -> [Hit]

    /// 哨兵：发之前先让同一个识别入口认的一句内置已知文字——一个英国地址、一个英国本地写法的电话、一个 `+44` 开头的国际写法
    /// （手机地区设置不同时，本地写法可能认不出，国际写法多一道保险）。**电话和地址都认出来**才算识别正常（`sentinelPasses`）。
    /// 编的号码：`0113 496 0xxx` 是 Ofcom 留给影视的号段；地址用 Birchwood Avenue / Hexley 这类编的名字。
    /// 写法取自 `评测/dev` 里已经证明模拟器系统识别认得的那种（`theSystemDetectorScrubsAddressesAndPhonesWithoutLabels` 同一句），
    /// 实测（模拟器 CB880E08）：这一整句一次识别回 1 个地址 + 2 个电话。
    static let sentinelText = "Flat 3, 18 Birchwood Avenue\nHexley HX4 2QT\nCall us on 0113 496 0123\nor +44 113 496 0123"

    /// 哨兵的时限（秒）。实测（模拟器 CB880E08，`systemSpans(in: sentinelText)`）：冷启动第一次（每次新进程）6 次 = 81.3 / 10.2 / 3.7 / 3.6 / 4.0 / 3.9 ms，
    /// 之后每次（30 次）0.3–0.5 ms。取 2 秒：比模拟器上最慢的一次冷启动（81.3 ms）大 20 倍以上，又只占整段 10 秒截止（`ScreenshotCloudReader.defaultDeadline`）的五分之一，
    /// 给握手、请求留够时间。⚠️ 只在模拟器上量过；真机、尤其是后台快捷指令进程里的冷启动没量过，是工程取值。
    static let sentinelDeadline: TimeInterval = 2

    /// 哨兵通过后在进程里记多久（秒）：5 分钟（只记「通过」，没通过不记、下一次再查）。
    static let sentinelCacheLifetime: Duration = .seconds(300)

    /// 「哨兵通过过」的记忆。**只给生产那一个识别入口用**（`SentinelCache.production`）：单测换上的假识别不传缓存就不查、不记，吃不到它；
    /// 要测缓存的单测各自 new 一份（`now` 可注入，好测过期）。
    final class SentinelCache: @unchecked Sendable {
        static let production = SentinelCache()

        private let lock = NSLock()
        private let lifetime: Duration
        private let now: @Sendable () -> ContinuousClock.Instant
        private var passedAt: ContinuousClock.Instant?

        init(lifetime: Duration = ScreenshotTextScrubber.sentinelCacheLifetime,
             now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock().now }) {
            self.lifetime = lifetime
            self.now = now
        }

        /// 记着的「通过」还没过期。
        var isFresh: Bool {
            lock.lock()
            defer { lock.unlock() }
            guard let passedAt else { return false }
            return passedAt.duration(to: now()) < lifetime
        }

        func recordPass() {
            lock.lock()
            passedAt = now()
            lock.unlock()
        }

        /// 清掉（单测用）。
        func reset() {
            lock.lock()
            passedAt = nil
            lock.unlock()
        }
    }

    /// 哨兵那一句的识别结果算不算通过：既有电话命中、也有地址命中（命中的范围都在这句话里）。
    static func sentinelPasses(_ hits: [Hit]) -> Bool {
        let length = sentinelText.utf16.count
        let inside = hits.filter { (hit: Hit) -> Bool in hit.start >= 0 && hit.end <= length && hit.end > hit.start }
        return inside.contains { (hit: Hit) -> Bool in hit.kind == .phone }
            && inside.contains { (hit: Hit) -> Bool in hit.kind == .address }
    }

    // MARK: - 合并、按行切开

    /// 抹之前先整理两样：`\r\n` 并成 `\n`；全角转半角（`foldFullWidth`）。同步核心和异步入口都经过它，发出去的就是转过的那一份。
    static func normalized(_ text: String) -> String {
        foldFullWidth(text.replacingOccurrences(of: "\r\n", with: "\n"))
    }

    /// 全角 → 半角，一对一（一个 UTF-16 单元换一个，位置、行数都不变，系统识别给的偏移因此不受影响）（审查 P0-6，复核 P0-A / P2-F 之后收窄）：
    ///  · **一律转**三类：全角数字 U+FF10–FF19、全角字母 U+FF21–FF3A / U+FF41–FF5A、`＠` U+FF20；
    ///  · **只在数字里转**（判的时候把全角数字也当数字看）：
    ///    `，`（FF0C）只在「前一格是数字、后面恰好 3 位数字再接非数字」时（千分位）；`－`（FF0D）只在两边都是数字时；`．`（FF0E）在两边都是数字、
    ///    或两边都是字母 / 数字（折过之后看，`ａｎｎａ＠ｅｘａｍｐｌｅ．ｃｏｍ` 的点要折，邮箱才认得出；`合计．` 这种汉字旁边的不折）时；
    ///    `＋`（FF0B）只在后面紧跟数字时；`（` `）`（FF08 / FF09）只在括号里面全是数字时（`（０２１）`）；全角空格 U+3000 只在两边都是字母或数字时 → 普通空格；
    ///  · **不转**：`：`（FF1A）、`／`（FF0F）和别的全角标点；不在 U+FF01–FF5E 里的 `￥`（FFE5）、`￡`（FFE1）、半角片假名（FF61 起）也原样。
    /// 为什么这样分：
    ///  · 数字、字母、`＠` 转了才能让电话、卡号、邮箱的纯规则认出来（审查 P0-6）；
    ///  · 千分位逗号要转：只转数字的话 `合計 ￥１，２８０` 会变成 `￥1，280`，金额候选里冒出 `1.00` 和 `280.00`、真合计反而不在里面；
    ///  · 但逗号不能一律转：`第1，2项` 转成 `第1,2项` 会被读成 `1,2` ⇒ 候选里多出假的 `1.20`（复核 P2-F），所以只认「后面恰好 3 位」；
    ///  · 冒号和斜杠不能转：`合计：63.5` 的冒号转成 `:` 之后，`moneyMentions` 会把紧跟在冒号后面的数字当成时刻跳过，真合计从候选里消失
    ///    （`评测/dev` 的 dev-form-zh-01 就是这个形状，复核 P0-A）；`12.5／kg` 转成 `12.5/kg` 同理，斜杠会被当日期的边界。
    ///    抹信息自己认冒号的几处（`isLabelGapUnit`、单字母标签的前瞻、`stopsAddressBlock`）本来就认全角冒号，不转不影响它们；
    ///  · 点、短横、加号、括号、全角空格只在数字里转：电话 `０３－１２３４－５６７８`、卡号 `４１１１　１１１１` 要认，别处的全角标点留着（没有金额上的用处，转了反而会改读法）。
    static func foldFullWidth(_ text: String) -> String {
        let u = Array(text.utf16)
        let n = u.count
        var needsFold = false
        for unit in u where (unit >= 0xFF01 && unit <= 0xFF5E) || unit == 0x3000 {
            needsFold = true
            break
        }
        guard needsFold else { return text }

        func isDigit(_ i: Int) -> Bool {
            guard i >= 0 && i < n else { return false }
            let c = u[i]
            return (c >= 0x30 && c <= 0x39) || (c >= 0xFF10 && c <= 0xFF19)
        }

        /// 折过之后是半角字母或数字（半角的，或会被一律转掉的全角数字 / 字母）。
        func isAlnum(_ i: Int) -> Bool {
            guard i >= 0 && i < n else { return false }
            let c = u[i]
            return (c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A)
                || (c >= 0xFF10 && c <= 0xFF19) || (c >= 0xFF21 && c <= 0xFF3A) || (c >= 0xFF41 && c <= 0xFF5A)
        }

        var out = u
        for i in 0..<n {
            let c = u[i]
            switch c {
            case 0xFF10...0xFF19, 0xFF21...0xFF3A, 0xFF41...0xFF5A, 0xFF20:
                out[i] = c - 0xFEE0
            case 0xFF0C:                                     // ，：千分位
                guard isDigit(i - 1) else { break }
                var j = i + 1
                while isDigit(j) { j += 1 }
                if j - (i + 1) == 3 { out[i] = c - 0xFEE0 }
            case 0xFF0E:                                     // ．：两边都是数字，或两边都是字母 / 数字（折过之后看：全角邮箱 `ａｎｎａ＠ｅｘａｍｐｌｅ．ｃｏｍ`）
                if (isDigit(i - 1) && isDigit(i + 1)) || (isAlnum(i - 1) && isAlnum(i + 1)) { out[i] = c - 0xFEE0 }
            case 0xFF0D:                                     // －：两边都是数字
                if isDigit(i - 1) && isDigit(i + 1) { out[i] = c - 0xFEE0 }
            case 0xFF0B:                                     // ＋：后面紧跟数字
                if isDigit(i + 1) { out[i] = c - 0xFEE0 }
            case 0xFF08:                                     // （：后面是一串数字、再接 ）
                var j = i + 1
                while isDigit(j) { j += 1 }
                if j > i + 1 && j < n && u[j] == 0xFF09 { out[i] = c - 0xFEE0 }
            case 0xFF09:                                     // ）：前面是一串数字、再前面是 （
                var j = i - 1
                while isDigit(j) { j -= 1 }
                if j < i - 1 && j >= 0 && u[j] == 0xFF08 { out[i] = c - 0xFEE0 }
            case 0x3000:                                     // 全角空格：两边都是字母或数字（`ＮＬ９１　ＡＢＮＡ　０４１７`，复核 P2-2）
                if isAlnum(i - 1) && isAlnum(i + 1) { out[i] = 0x20 }
            default:
                break
            }
        }
        return String(decoding: out, as: UTF16.self)
    }

    static func token(for kind: Kind) -> String { "[" + kind.rawValue + "]" }

    /// 合并重叠的命中。种类按 邮箱 > 电话 > 地址 > 号码 取一个；只要有一个是「总是抹」就是「总是抹」。
    static func merge(_ hits: [Hit]) -> [Hit] {
        let sorted = hits.filter { $0.end > $0.start }.sorted { (a: Hit, b: Hit) -> Bool in
            a.start != b.start ? a.start < b.start : a.end < b.end
        }
        var out: [Hit] = []
        for hit in sorted {
            if var last = out.last, hit.start < last.end {
                last.end = max(last.end, hit.end)
                if rank(hit.kind) < rank(last.kind) { last.kind = hit.kind }
                last.always = last.always || hit.always
                last.labeledOnly = last.labeledOnly && hit.labeledOnly
                out[out.count - 1] = last
            } else {
                out.append(hit)
            }
        }
        return out
    }

    private static func rank(_ kind: Kind) -> Int {
        switch kind {
        case .email: return 0
        case .phone: return 1
        case .address: return 2
        case .number: return 3
        }
    }

    /// 一个命中按换行切成「每行一段」（地址一行一个记号），段首段尾的空白修掉。
    private struct Segment {
        var line: Int
        var start: Int          // 行内偏移
        var end: Int
        var globalStart: Int    // 整段文字里的偏移
        var globalEnd: Int
        var hit: Hit
    }

    private static func lineSegments(of hits: [Hit], lineUnits: [[UInt16]], starts: [Int]) -> [Segment] {
        var out: [Segment] = []
        for hit in hits {
            var line = lineIndex(containing: hit.start, starts: starts)
            while line < starts.count && starts[line] < hit.end {
                let units = lineUnits[line]
                var a = max(hit.start, starts[line]) - starts[line]
                var b = min(hit.end, starts[line] + units.count) - starts[line]
                while a < b && isBlankUnit(units[a]) { a += 1 }
                while b > a && isBlankUnit(units[b - 1]) { b -= 1 }
                if b > a {
                    out.append(Segment(line: line, start: a, end: b,
                                       globalStart: starts[line] + a, globalEnd: starts[line] + b, hit: hit))
                }
                line += 1
            }
        }
        return out
    }

    /// 偏移所在的行（最后一个起点 ≤ 偏移的行）。
    private static func lineIndex(containing offset: Int, starts: [Int]) -> Int {
        var lo = 0
        var hi = starts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if starts[mid] <= offset { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    // MARK: - 「重叠就不抹」：试换这一段，看这一行有没有真金额或印着的日期被带走

    private static func segmentCostsAnAmountOrADate(line: String, scan: LineScan, range: NSRange, token: String,
                                                    checkDates: Bool) -> Bool {
        let replaced = (line as NSString).replacingCharacters(in: range, with: token)
        if checkDates {
            let datesBefore = scan.dates
            let datesAfter = Set(DraftAudit.printedDates(in: replaced))
            if datesBefore != datesAfter {
                // 抹完多出日期、或者带走的日期不是「整个落在这一段里、而且这一段数字更多」的 ⇒ 带走了印着的日期，放过这一段。
                if !datesAfter.isSubset(of: datesBefore) { return true }
                let lost = datesBefore.subtracting(datesAfter)
                if !lost.isSubset(of: printedDatesInside(line: line, range: range)) { return true }
            }
        }
        let before = scan.mentions
        if before.isEmpty { return false }
        let after = DraftAudit.moneyMentions(in: replaced)
        return losesARealAmount(before: before, after: after, lines: [line], erased: [0: [range]])
    }

    /// 不逐段试的行：把这一行里「重叠就不抹」的段（不含按标签抹的）全换成记号，比前后印着的日期；
    /// 少了的日期不全是「整个落在某一段里、而且那一段数字更多」的（`printedDatesInside`，号码自己的前半截）⇒ true（这一次不发）。
    private static func untriedLinesLoseADate(untried: Set<Int>, accepted: [Segment], lines: [String]) -> Bool {
        for line in untried.sorted() {
            let mine = accepted.filter { (s: Segment) -> Bool in s.line == line && !s.hit.always && !s.hit.labeledOnly }
                .sorted { (a: Segment, b: Segment) -> Bool in a.start > b.start }
            if mine.isEmpty { continue }
            var replaced = lines[line] as NSString
            for segment in mine {
                replaced = replaced.replacingCharacters(in: NSRange(location: segment.start, length: segment.end - segment.start),
                                                        with: token(for: segment.hit.kind)) as NSString
            }
            let before = Set(DraftAudit.printedDates(in: lines[line]))
            let after = Set(DraftAudit.printedDates(in: replaced as String))
            var lost = before.subtracting(after)
            if lost.isEmpty { continue }
            for segment in mine {
                lost.subtract(printedDatesInside(line: lines[line], range: NSRange(location: segment.start, length: segment.end - segment.start)))
            }
            if !lost.isEmpty { return true }
        }
        return false
    }

    /// 一行抹之前的 `printedDates` / `moneyMentions`（只算一次，这一行的每一段试换都用它；用到才算）。
    final class LineScan {
        private let line: String
        private var cachedDates: Set<String>?
        private var cachedMentions: [DraftAudit.MoneyMention]?

        init(line: String) { self.line = line }

        var dates: Set<String> {
            if let cachedDates { return cachedDates }
            let value = Set(DraftAudit.printedDates(in: line))
            cachedDates = value
            return value
        }

        var mentions: [DraftAudit.MoneyMention] {
            if let cachedMentions { return cachedMentions }
            let value = DraftAudit.moneyMentions(in: line)
            cachedMentions = value
            return value
        }
    }

    /// 一行里「重叠就不抹」的段最多逐段试这么多个（超过就不再逐段试，段全抹，交给「要求二」兜底）。
    /// 依据：真实的一行里这样的段（电话、按标签抹的短号码）一般只有一两个；复核的最坏输入是 150 段（`£1 ` + `Tel 4960732 ` × 150，外推 100 秒以上）。
    /// 20 是领班举的例子，写手按下面 `maxTrialWork` 的实测收口，没拿真截图量过「一行最多几段」。
    static let maxTrialSegmentsPerLine = 20

    /// 全篇逐段试换的总活的上限：每个要试的行算 (段数 + 1) × 数字块数 × 行长（那一行里 `moneyMentions` 要重算 段数 + 1 遍），加起来超过它，
    /// 后面的行不再逐段试。`maxScrubWork` 那条的实测常数（约 1.3 微秒 × 数字块数 × 行长，`DraftAudit.moneyMentions` 的用时）之下，300,000 约 0.4 秒。
    static let maxTrialWork = 300_000

    /// 一行的活：数字块数（至少 1）× 行长（UTF-16 单元）。
    static func lineWork(_ units: [UInt16]) -> Int {
        var runs = 0
        var inDigits = false
        for unit in units {
            let isDigit = isDigitUnit(unit)
            if isDigit && !inDigits { runs += 1 }
            inDigits = isDigit
        }
        return max(runs, 1) * units.count
    }

    /// 数字写法的日期（和 `DraftAudit.printedDates` 里前三条正则同一批）。
    static let numericDatePatterns = [
        #"(\d{4})[-./](\d{1,2})[-./](\d{1,2})"#,
        #"(\d{1,2})[-./](\d{1,2})[-./](\d{4})"#,
        #"(?<![0-9])(\d{1,2})[-./](\d{1,2})[-./](\d{2})(?![0-9])"#,
    ]

    /// 这一段（`range`）里面「整个装得下的」印着的日期：行里按数字写法认出的日期，它整个落在 `range` 里、
    /// 而且 `range` 里的数字位数**比这个日期的更多**（`06-12-20-25-33` 是 10 位、`06-12-20` 是 6 位）、
    /// 而且段里紧跟在日期后面的是同一种分隔符再接数字（`continuesWithTheSameSeparator`）⇒ 这个日期只是这段号码自己的前半截，
    /// 不是另外印着的日期，抹这一段不算带走日期。日期有一部分在这一段外面，或这一段的数字不比日期多（`06-12-2020` 本身就是日期）⇒ 不算，
    /// 调用方照旧放过这一段（方案想保的是印着的日期）。
    /// 只看数字写法：电话这类只含数字和分隔符的段，里面装不下带英文月名或 `年月日` 的日期。
    private static func printedDatesInside(line: String, range: NSRange) -> Set<String> {
        let ns = line as NSString
        let segmentDigits = digitCount(ns.substring(with: range))
        let full = NSRange(location: 0, length: ns.length)
        var out = Set<String>()
        for re in numericDateRegexes {
            for m in re.matches(in: line, range: full) {
                let fitsInside = m.range.location >= range.location
                    && m.range.location + m.range.length <= range.location + range.length
                if !fitsInside { continue }
                let text = ns.substring(with: m.range)
                if digitCount(text) >= segmentDigits { continue }
                if !continuesWithTheSameSeparator(ns, dateRange: m.range, dateText: text, segment: range) { continue }
                out.formUnion(DraftAudit.printedDates(in: text))
            }
        }
        return out
    }

    /// 段里紧跟在日期后面的，要是**和日期里同一种分隔符**再接数字（`06-12-20` 后面是 `-25`），日期才算电话自己的前半截（电话的组都用同一种分隔符）；
    /// 日期后面是空格 / 冒号 / 段尾（`F: 06/12/26 14:05` 里 `06/12/26` 后面是空格再接 `14`）就是真印着的日期，不算（复核 P1-A）。
    private static func continuesWithTheSameSeparator(_ ns: NSString, dateRange: NSRange, dateText: String, segment: NSRange) -> Bool {
        let end = dateRange.location + dateRange.length
        guard end + 1 < segment.location + segment.length else { return false }
        guard let separator = dateText.utf16.first(where: { (unit: UInt16) -> Bool in !isDigitUnit(unit) }) else { return false }
        return ns.character(at: end) == separator && isDigitUnit(ns.character(at: end + 1))
    }

    private static func digitCount(_ text: String) -> Int {
        text.unicodeScalars.filter { (scalar: Unicode.Scalar) -> Bool in scalar.value >= 0x30 && scalar.value <= 0x39 }.count
    }

    // MARK: - 要求二：抹前抹后的金额全量比

    /// 抹完是不是丢了真金额 / 多了新的 / 没抹掉的地方变了。
    ///  · 抹完多出来的任何一个 ⇒ true；
    ///  · 抹前有、抹完没了的，**按位置**判：这个金额在原文里的位置必须落在某个被抹掉的区间之内才许消失。
    ///    做法：在这一行里找这个数字原文的所有「独立的一块」（前后不挨着别的数字、不是小数的一截），其中完全落在被抹区间里的有 n 个；
    ///    少了 r 个而 r > n，说明有的消失在没被抹的地方（比如被抹掉的那一段里带着这一行唯一的币种记号，别处的整数跟着掉出候选）⇒ true；
    ///  · 同一行同一个数值出现好几份时分不清掉的是哪一份：这一组里**只要有一份是真金额**、而数量少了，就算变了（保守）；
    ///  · 候选多到会被 `amountChoices` 的 20 个上限截断时，真金额的 `isTotalish` / `isDecoy` 标志位变了也算变（排序会跟着变）。
    private static func losesARealAmount(before: [DraftAudit.MoneyMention], after: [DraftAudit.MoneyMention],
                                         lines: [String], erased: [Int: [NSRange]]) -> Bool {
        var afterCount: [String: Int] = [:]
        for m in after { afterCount[mentionKey(m), default: 0] += 1 }
        var groups: [String: [DraftAudit.MoneyMention]] = [:]
        for m in before { groups[mentionKey(m), default: []].append(m) }

        for (key, count) in afterCount {
            if count > (groups[key]?.count ?? 0) { return true }
        }
        for (_, mentions) in groups {
            guard let first = mentions.first else { continue }
            let kept = afterCount[mentionKey(first)] ?? 0
            if kept >= mentions.count { continue }
            guard let ranges = erased[first.lineIndex] else { return true }
            let line = lineText(first.lineIndex, in: lines)
            let removed = mentions.count - kept
            let inside = tokenOccurrences(of: first.raw, in: line as NSString).filter { (occurrence: NSRange) -> Bool in
                ranges.contains { (r: NSRange) -> Bool in
                    r.location <= occurrence.location
                        && occurrence.location + occurrence.length <= r.location + r.length
                }
            }
            if removed > inside.count { return true }
            if mentions.contains(where: { (m: DraftAudit.MoneyMention) -> Bool in isRealAmount(m, in: line) }) { return true }
        }

        if before.count > 20 || after.count > 20 {
            var keptFlags: [String: Int] = [:]
            for m in after { keptFlags[flaggedKey(m), default: 0] += 1 }
            var wanted: [String: Int] = [:]
            for m in before where isRealAmount(m, in: lineText(m.lineIndex, in: lines)) {
                wanted[flaggedKey(m), default: 0] += 1
            }
            for (key, count) in wanted where (keptFlags[key] ?? 0) < count { return true }
        }
        return false
    }

    private static func lineText(_ lineIndex: Int, in lines: [String]) -> String {
        lines.indices.contains(lineIndex) ? lines[lineIndex] : ""
    }

    private static func mentionKey(_ m: DraftAudit.MoneyMention) -> String {
        "\(m.lineIndex)|\(m.raw)"
    }

    private static func flaggedKey(_ m: DraftAudit.MoneyMention) -> String {
        "\(m.lineIndex)|\(m.raw)|\(m.isTotalish)|\(m.isDecoy)"
    }

    // MARK: - 什么算「真金额」

    /// 真金额 = 自己带小数的、紧挨币种记号或币种代码的、左边有总额字样的。
    /// 「自己带小数」（复核 P0-B）：最后一个分隔符（点或逗号）后面恰好 1–2 位数字；**或者**带分隔符、但数字总共不到 8 位（`45.800`、`1.234.567` 这类千分位金额照旧算真金额）。
    /// 带千分位、没有小数、数字 ≥ 8 位的（`912.345.678`、`12.345.678-Z` 里的那一段：三组点分的电话 / 身份号）不算「自己带小数」，
    /// 要挨着币种记号 / 代码、或左边有总额字样才算真金额。逐段试抹和「要求二」用的是同一个函数，口径一致。
    /// ⚠️ 不看 `MoneyMention.isTotalish` / `isDecoy`：那两个标志是「包含就算」的子串匹配（`Réservation` 里的 VAT、`Summerfield` 里的 SUMME），
    /// 不干净。这里自己按整词重判。
    private static func isRealAmount(_ m: DraftAudit.MoneyMention, in line: String) -> Bool {
        if hasDecimalFractionOrShortThousands(m.raw) { return true }
        if hasTotalWord(m.label) { return true }
        return adjacentToCurrency(raw: m.raw, in: line)
    }

    private static func hasDecimalFractionOrShortThousands(_ raw: String) -> Bool {
        let units = Array(raw.utf16)
        var lastSeparator = -1
        var digits = 0
        for (index, unit) in units.enumerated() {
            if unit == 0x2E || unit == 0x2C { lastSeparator = index }
            if isDigitUnit(unit) { digits += 1 }
        }
        guard lastSeparator >= 0 else { return false }
        let fraction = units.count - lastSeparator - 1
        if fraction >= 1 && fraction <= 2 { return true }
        return digits < 8
    }

    /// 德语复合词里的总额字样（`Gesamtsumme` 里 SUMME 前面紧挨着字母，整词判据放不过它）。
    private static let compoundTotalWords = [
        "GESAMTSUMME", "GESAMTBETRAG", "GESAMTPREIS", "ENDSUMME", "RECHNUNGSBETRAG", "GRANDTOTAL",
    ]

    private static func hasTotalWord(_ label: String?) -> Bool {
        guard let label = label, !label.isEmpty else { return false }
        let upper = label.uppercased()
        for word in compoundTotalWords where upper.contains(word) { return true }
        let ns = upper as NSString
        for word in DraftAudit.totalKeywords + DraftAudit.balanceDuePhrases {
            let isCJK = word.unicodeScalars.contains { $0.value > 0x2E7F }
            var search = NSRange(location: 0, length: ns.length)
            while search.length > 0 {
                let r = ns.range(of: word, options: [], range: search)
                if r.location == NSNotFound { break }
                if isCJK { return true }
                let end = r.location + r.length
                let letterBefore = r.location > 0 && isLetterUnit(ns.character(at: r.location - 1))
                let letterAfter = end < ns.length && isLetterUnit(ns.character(at: end))
                if !letterBefore && !letterAfter { return true }
                let next = r.location + 1
                search = NSRange(location: next, length: ns.length - next)
            }
        }
        return false
    }

    private static func isLetterUnit(_ c: UInt16) -> Bool {
        guard let scalar = Unicode.Scalar(c) else { return false }
        return CharacterSet.letters.contains(scalar)
    }

    private static let currencySymbolUnits: Set<UInt16> = Set("£$€¥￥₤₩₽₹₺₫₱฿₪₴₦₸".utf16)

    /// 币种代码（`DraftAudit.lineLooksMonetary` 那八个 + `lineHasWideCurrencyEvidence` 里的三字母代码，不含两字母的 `TL` / `RM` / `KR`）。
    static let currencyCodes: Set<String> = [
        "GBP", "USD", "EUR", "CNY", "HKD", "JPY", "PLN", "RMB",
        "CHF", "SEK", "NOK", "DKK", "ISK", "CZK", "HUF", "RON", "BGN", "TRY", "VND", "THB", "INR", "IDR", "MYR",
        "PHP", "SGD", "AUD", "NZD", "CAD", "BRL", "MXN", "ZAR", "AED", "SAR", "ILS", "KRW", "TWD", "CLP", "COP",
        "ARS", "BHD", "KWD", "OMR", "TND", "JOD", "LYD",
    ]

    /// 这个数字（原文 `raw`）在这一行里有没有紧挨着币种记号或币种代码。
    /// 「紧挨」= 中间只隔普通空格（TAB 不算）；`元` `圓` `円` 只看数字后面。
    private static func adjacentToCurrency(raw: String, in line: String) -> Bool {
        let ns = line as NSString
        for occurrence in tokenOccurrences(of: raw, in: ns) {
            if currencyPrecedes(ns, at: occurrence.location) || currencyFollows(ns, at: occurrence.location + occurrence.length) {
                return true
            }
        }
        return false
    }

    /// `raw` 在这一行里所有「独立的一块」：前后不挨着别的数字，也不是某个小数 / 千分位数的一截
    /// （`12.50` 里的 `12` 不是一个独立的 `12`）——和 `moneyMentions` 取数的方式一致。
    private static func tokenOccurrences(of raw: String, in ns: NSString) -> [NSRange] {
        var out: [NSRange] = []
        guard !raw.isEmpty else { return out }
        var search = NSRange(location: 0, length: ns.length)
        while search.length > 0 {
            let r = ns.range(of: raw, options: [], range: search)
            if r.location == NSNotFound { break }
            if isStandaloneToken(ns, r) { out.append(r) }
            let next = r.location + 1
            search = NSRange(location: next, length: ns.length - next)
        }
        return out
    }

    private static func isStandaloneToken(_ ns: NSString, _ r: NSRange) -> Bool {
        if r.location > 0 {
            let c = ns.character(at: r.location - 1)
            if isDigitUnit(c) { return false }
            if (c == 0x2E || c == 0x2C) && r.location >= 2 && isDigitUnit(ns.character(at: r.location - 2)) { return false }
        }
        let end = r.location + r.length
        if end < ns.length {
            let c = ns.character(at: end)
            if isDigitUnit(c) { return false }
            if (c == 0x2E || c == 0x2C) && end + 1 < ns.length && isDigitUnit(ns.character(at: end + 1)) { return false }
        }
        return true
    }

    static func currencyPrecedes(_ ns: NSString, at location: Int) -> Bool {
        var i = location - 1
        while i >= 0 && isSoftSpaceUnit(ns.character(at: i)) { i -= 1 }
        guard i >= 0 else { return false }
        if currencySymbolUnits.contains(ns.character(at: i)) { return true }
        if i >= 2 {
            let code = ns.substring(with: NSRange(location: i - 2, length: 3)).uppercased()
            let before: UInt16 = i >= 3 ? ns.character(at: i - 3) : 0x20
            if currencyCodes.contains(code) && !isLetterUnit(before) { return true }
        }
        return false
    }

    static func currencyFollows(_ ns: NSString, at location: Int) -> Bool {
        var i = location
        while i < ns.length && isSoftSpaceUnit(ns.character(at: i)) { i += 1 }
        guard i < ns.length else { return false }
        let c = ns.character(at: i)
        if currencySymbolUnits.contains(c) || c == 0x5143 || c == 0x5713 || c == 0x5186 { return true }
        if i + 3 <= ns.length {
            let code = ns.substring(with: NSRange(location: i, length: 3)).uppercased()
            let after: UInt16 = i + 3 < ns.length ? ns.character(at: i + 3) : 0x20
            if currencyCodes.contains(code) && !isLetterUnit(after) { return true }
        }
        if i + 2 <= ns.length {
            let two = ns.substring(with: NSRange(location: i, length: 2)).lowercased()
            let after: UInt16 = i + 2 < ns.length ? ns.character(at: i + 2) : 0x20
            if (two == "zł" || two == "kč") && !isLetterUnit(after) { return true }
        }
        return false
    }
}
