//
//  WalletAmountParser.swift
//  finance
//
//  「钱包」个人自动化传来的金额文本 → 数值 + 可推断的币种。
//
//  输入是**设备区域格式化的货币文本**，不是数字：英区 "£6.22"、德区 "1.234,56 €"、
//  法区 "1 234,56 €"（千分位是窄不间断空格）、瑞士 "CHF 1'234.50"。快捷指令侧没有
//  ISO 币种字段可拿；社区实测这批字段还有偶发坏值的前科（绑 Double 偶发 0.0、
//  Merchant 偶发空串，Apple DTS 介入未解，thread 797233）—— 所以整个函数按**脏输入**
//  设计：能确定的才要，确定不了就抛错，绝不猜一个数出来记进账本。
//
//  ⚠️ 「绝不猜」的**准确覆盖面**（别把它读成比实际更宽）：它保证的是
//  「同一串数字不会被按两种读法猜一个」以及「读不出数、读出 0、读出非有限值就抛错」。
//  它**保证不了**「这串文本到底是不是金额」—— 用户在自动化编辑器里把 Card or Pass
//  （"Visa •••• 1234"）或 Date（"12/08/2026"）错拖到 Amount 上时，里面确实有数字，
//  这里就会照常给出 1234 / 12。实测过的收口都不划算：按「字母太多」拒收会误伤
//  XAF/XPF 的真实版式（本机实测 `formatted(.currency)` 输出 "FCFA 1,235" / "CFPF 1,235"，
//  4 个字母连着），把真账拒掉比记错一笔更难被发现。这一层的防线是教程里那句
//  「哪个字段连哪个参数」，不是这里 —— 别在这里加会误伤真实版式的启发式。
//
//  ⚠️ 纯 Foundation：零 UI、零 AppIntents、零 SwiftData ——
//  每一条判定都必须能在无快捷指令宿主的单测里钉死。
//  （`MoneyRounding.minorUnits` 同属纯 Foundation 层，见 CurrencyConversion.swift 文件头。）
//

import Foundation

enum WalletAmountParser {

    /// 拒收的三种形态。分开是为了单测能钉住「为什么拒」；
    /// 用户可见文案不在这里 —— 调用方（intent 层）统一换成 `LedgerIntentError`。
    enum ParseError: Error, Equatable {
        /// 文本里连一个数字都没有（含空串 —— 字段映射错位 / 偶发空值的已知形态）。
        case noNumber
        /// 数值为 0（Shortcuts 绑定偶发 0.0 的已知形态；一笔 0 元的账没有信息量）。
        case zeroAmount
        /// 非有限值（超长数字串溢出成 inf 之类，防御性兜底）。
        case notFinite
    }

    /// 解析金额文本。
    ///
    /// - Returns: `amount`：负号 / 会计括号 = 负数（退款语义，模型允许负数）；
    ///   `inferredCurrency`：只在文本里的记号**无歧义**时给出，推不出 = nil ——
    ///   由调用方按「参数 > 推断 > 主币种」的优先级接着裁定，这里不做任何兜底。
    static func parse(_ raw: String) throws -> (amount: Double, inferredCurrency: String?) {
        // 不间断（U+00A0）/ 窄不间断（U+202F）空格归一成普通空格：
        // 法/瑞区域的系统格式化真的会用它们做千分位和符号间距，肉眼与普通空格不可分，
        // 不归一的话后面的正则一条都对不上。
        let text = raw
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{202F}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let inferred = inferCurrency(from: text)

        // 负数：会计括号，或负号（U+2212 是系统格式化真会输出的那个减号，不只有 ASCII '-'）。
        //
        // ⚠️ 「包含即负」看着糙，实测下来却是这里唯一站得住的判据：拿本机 Foundation
        // 跑遍 `Locale.availableIdentifiers` × 主要币种，负数版式的减号位置有**四种**——
        // 前置（"-£6.22"）、符号后（"£-6.22"、"CHF -6.22"）、会计括号，以及
        // **后置**（fy / fy_NL：`€ 1.234,56-`）；RTL 区域还会在减号前面再垫一个方向标记
        // （"‏‎-1,234.56 ر.س"）。收紧成「减号必须在数字前」会把西弗里斯语的真退款折成正数 ——
        // 那是在**映射正确**的输入上出错，比误映射更不该发生。
        // 反向也实测过：同一轮扫描里，**没有任何**正数版式含 '-' 或 '('，
        // 所以只装一个金额的字段里出现减号，除了负数没有别的解释。
        let negative = (text.hasPrefix("(") && text.hasSuffix(")"))
            || text.contains("-") || text.contains("\u{2212}")

        // 千分位撇号（瑞士 1'234.50；弯撇 ’ 是系统格式化的变体）与千分位空格都只在
        // 「夹在数字中间」时成立，先摘掉，数字串就连续了。
        // ⚠️ 空格必须验「后面恰好 3 位数字」再摘 —— "£6 22" 这类残串不该被拼成 622。
        let glued = text
            .icuReplacingOccurrences(of: "(?<=[0-9])['’](?=[0-9])", with: "",
                                  options: .regularExpression)
            .icuReplacingOccurrences(of: "(?<=[0-9]) (?=[0-9]{3}([^0-9]|$))", with: "",
                                  options: .regularExpression)

        // 第一段「数字开头、数字结尾、中间只有数字和 . ,」的连续串。
        // 贪婪 + 必须以数字收尾：尾随的 "€" / "." 自然被排除在外。
        guard let tokenRange = glued.icuRange(of: "[0-9](?:[0-9.,]*[0-9])?",
                                           options: .regularExpression) else {
            throw ParseError.noNumber
        }

        // 已经投出票的币种把它的小数位数带进分隔符判定（BHD/KWD/OMR/… = 3 位）——
        // 这不是新信息，是同一个字符串里已经读出来的那一条。
        let value = try decode(String(glued[tokenRange]),
                               minorUnits: inferred.map(MoneyRounding.minorUnits))
        guard value.isFinite else { throw ParseError.notFinite }
        guard value != 0 else { throw ParseError.zeroAmount }
        return (amount: negative ? -value : value, inferredCurrency: inferred)
    }

    // MARK: - 分隔符判定

    /// token 只含数字与 `.` `,`。判定规则（顺序即优先级）：
    /// ① 只有一种分隔符且出现多次 → 全是千分位（"1.234.567"）；
    /// ② 最后一个分隔符**前面**的整数部分全是 0 → 它只可能是小数分隔符（"0.250"）。
    ///    千分位分组不会以一个孤零零的 0 打头 —— 没有任何区域的格式化器会输出
    ///    「零千二百五十」，所以这一条与输入是不是 3 位小数币种无关，永远成立；
    /// ③ 最后一个分隔符后跟 1-2 位数字 → 小数分隔符（"6.22" / "12,50" / "1.234,56"）；
    /// ④ 后跟 3 位、**且上面已经投出票的币种正好是 3 位小数**（BHD/KWD/OMR/TND/JOD/LYD）
    ///    → 小数分隔符。本机实测 `(6.225).formatted(.currency(code:"BHD").locale(en_GB))`
    ///    == `"BHD 6.225"`、TND@fr_TN == `"6,225 DT"`，这正是 Wallet 递过来的字符串形状；
    ///    按 ⑤ 读会把 12.500 第纳尔静默放大成 12500 落库，而这条路**没有确认卡片兜底**
    ///    （落库层只拦 !isFinite / ==0 / ≥1e12，12500 一路放行）。
    ///    ⚠️ 判据只用「同一串文本里已经无歧义认出的币种」，不引入任何新猜测：
    ///    推不出币种（$ / ¥ / kr / 裸数字）时这一条不成立，②③⑤ 原样裁定；
    ///    ⛔ **这一条的判据不写在这里** —— 它住在 `MinorUnitReading.trailingGroupIsDecimal`，
    ///    识别链路的事后重解释（`DraftAudit.minorUnitAlternative`，§7-31）调的是同一个函数。
    ///    两侧各写一份就是「一个判据两个副本」的第八次现形，而这一族的漂移代价是 1000 倍；
    /// ⑤ 其余后跟 3 位及以上 → 千分位（"1,234" = 一千二百三十四）。
    ///
    /// - Parameter minorUnits: 已推断币种的最小单位位数（`MoneyRounding.minorUnits`），
    ///   推不出币种时为 nil。0 位币种（JPY/ISK/CLP）不需要特判 —— 它们的千分位读法
    ///   本来就是 ⑤ 给的（"JPY 1.234" = 1234）。
    private static func decode(_ token: String, minorUnits: Int?) throws -> Double {
        let separators = token.filter { $0 == "." || $0 == "," }
        guard let lastSepIndex = token.lastIndex(where: { $0 == "." || $0 == "," }) else {
            guard let v = Double(token) else { throw ParseError.noNumber }
            return v
        }
        let digitsAfter = token.distance(from: token.index(after: lastSepIndex),
                                         to: token.endIndex)
        let integerPart = token[token.startIndex..<lastSepIndex].filter(\.isNumber)
        let integerPartIsAllZeros = !integerPart.isEmpty && integerPart.allSatisfy { $0 == "0" }
        let singleKindRepeated = Set(separators).count == 1 && separators.count > 1
        // ④ 走共享判据（它自己也排除 `singleKindRepeated`，所以外面这个 `&&` 保持不变
        //    时整条表达式与从前**逐字等价**）。
        let decimalAtLast = !singleKindRepeated
            && (integerPartIsAllZeros
                || (1...2).contains(digitsAfter)
                || MinorUnitReading.trailingGroupIsDecimal(token: token, minorUnits: minorUnits))

        // 只有 lastSepIndex 那一个可能是小数点；其余分隔符一律按千分位丢弃 ——
        // 混着两种分隔符的脏串（"1.2,3.45"）也因此有唯一读法，不会产出双小数点。
        var mantissa = ""
        for i in token.indices {
            if token[i].isNumber {
                mantissa.append(token[i])
            } else if decimalAtLast && i == lastSepIndex {
                mantissa.append(".")
            }
        }
        guard let v = Double(mantissa) else { throw ParseError.noNumber }
        return v
    }

    // MARK: - 币种推断

    /// 一次性物化成 Set：`isoCurrencies` 每次都要过 ICU，别在逐票循环里反复算。
    private static let isoCodes = Set(Locale.Currency.isoCurrencies.map(\.identifier))

    /// 只认**无歧义**记号；多个记号互相矛盾时弃权（返回 nil，把裁定权还给调用方的
    /// 币种优先级）。**裸** $ / ¥ / kr 各自横跨多个币种（USD/CAD/AUD…、JPY/CNY、
    /// SEK/NOK/DKK…）→ 永不投票，这正是「返回 nil」的主要来源。
    ///
    /// ⚠️ **但带国家前缀的那一族是无歧义的，必须认**（2026-08-15 补齐）。
    /// 从前这里只有 £ / € / zł / 独立大写 ISO 码四条，于是把 41 个币种按
    /// `formatted(.currency(code:).locale(...))` 渲染再喂进来，**en_GB 有 15 个推不出**
    /// （US$ / JP¥ / CN¥ / HK$ / NT$ / A$ / CA$ / ₩ / ₹ / MX$ / R$ / NZ$ / ₪ / ₫ / ₱），
    /// de_DE 15 个、fr_FR 14 个 —— 全部静默落到 `HomeCurrency.current`。
    /// 而这条路**没有确认卡片**（产品裁定：后台静默入库），落库层也刻意不兜
    /// （`TransactionManager.swift` 的「不做非 ISO 码回落本币」）：
    /// UK 用户在香港刷一次 Apple Pay，`HK$1,234.50` 就变成库里的 **GBP 1234.50**
    /// （真值约 £125）；在日本 `JP¥1,234` 变成 GBP 1234.00（真值约 £6.5）。
    /// `DraftAudit.currencySymbolMap` 早就认得其中七个 —— 两条路的口径不该分家。
    /// ✅ **现在结构上分不了家了**：无歧义那一半是同一个 `CurrencyMarks.unambiguous`。
    ///
    /// ⛔ **无歧义记号一份都不写在这里** —— 它们住在 `CurrencyMarks.unambiguous`，
    /// 识别链路（`DraftAudit.currencySymbolMap`）用的是同一份。
    /// 两份手写清单漂移过一次，代价是识别侧把 `SG$1,234.50` 判成 USD（详见那个文件的头注释）。
    ///
    /// 下面这一族是**只属于这条路**的扩展：法语区域把复合美元记号写成**后置字母**
    /// （`1 234,50 $CA`，本机实测 fr / fr_BE / fr_CA … 46 个区域都这么渲染）。
    /// ⛔ **别并进共享表** —— 那张表还要给 `DraftAudit` 用，而识别链路的输入是**整页 OCR
    /// 文本**，`$CA` 会在 `$CASH` 这类串上假命中；这里的输入结构上只有**一条系统格式化的
    /// 金额串**（快捷指令 Amount 字段），不含那种噪音。这正是「方向不同的消费者各自
    /// 一份显式命名的判据」。
    private static let formattedOnlyMarks: [(mark: String, iso: String)] = [
        ("$US", "USD"), ("$CA", "CAD"), ("$AU", "AUD"), ("$NZ", "NZD"),
        ("$MX", "MXN"), ("$SG", "SGD"),
    ]

    private static func inferCurrency(from text: String) -> String? {
        // 长记号优先并吃掉已匹配的部分（机制与理由都在 `CurrencyMarks.scan`）：
        // `US$` 里含 `S$`、`CA$` 里含 `A$`，逐个 `contains` 会同时投出两票、
        // 于是 `votes.count == 2` 全部弃权 —— 等于这一整族白加。
        var votes = Set(CurrencyMarks.scan(text,
                                           table: CurrencyMarks.unambiguous + formattedOnlyMarks))
        if text.range(of: "zł", options: .caseInsensitive) != nil { votes.insert("PLN") }
        // 独立出现的大写 ISO 码（CHF 走这条）。「独立」= 前后都不是拉丁字母 ——
        // 不能用 \b：数字也算词字符，\b 会把 "CHF12.50" 这种符号紧邻数字的合法形态拒掉。
        // 码表用 Foundation 自带的 ISO 4217 全表验真，任意三个大写字母（"ABC"）不算票。
        if let regex = try? NSRegularExpression(pattern: "(?<![A-Za-z])[A-Z]{3}(?![A-Za-z])") {
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let r = Range(match.range, in: text), isoCodes.contains(String(text[r])) {
                    votes.insert(String(text[r]))
                }
            }
        }
        return votes.count == 1 ? votes.first : nil
    }
}
