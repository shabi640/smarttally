//
//  WalletAmountParserTests.swift
//  financeTests
//
//  钱包自动化的金额文本解析矩阵。
//
//  背景：iOS「钱包」个人自动化把 Amount 给成**设备区域格式化的货币文本**
//  （英国 "£6.22"、德国 "1.234,56 €"），没有 ISO 币种字段；社区实测还有
//  绑 Double 偶发 0.0、商户偶发空串的前科（Apple DTS thread 797233）——
//  所以这个参数按脏输入设计，绑 String、进 App 自己解析。
//  这个文件是那份「脏输入契约」的执行版：期望值全部推自设计契约的判定规则，
//  不是从实现里抄出来的 —— 实现与测试并行写就，谁错谁改谁。
//
//  分隔符判定：最后一个 `.` 或 `,` 之后若是 1-2 位数字则为小数分隔符，3 位则为千分位；
//  只有一种分隔符且出现多次 = 千分位。**两条不看位数的例外**（见下面两个 @Test）：
//  分隔符前的整数部分全是 0 时它只可能是小数点；已经无歧义认出的币种正好是
//  3 位小数（BHD/KWD/OMR/TND/JOD/LYD）时，后跟 3 位也是小数点。
//  瑞士撇号 `'` 只可能是千分位。负号/括号 = 负数（退款语义，模型允许负数）。
//  币种推断只认无歧义记号：£→GBP、€→EUR、CHF→CHF、zł→PLN、独立出现的
//  **大写** 3 字母 ISO 码；$、¥、kr 有歧义 → 不推断（nil，让上层落回本币）。
//  解析不出数字、数值为 0、非有限 → 抛错（自动化显示失败，绝不猜）。
//
//  ⚠️ 调用拼写集中在下面 `parseAmount` 这一个 seam 里：
//  实装若用了别的函数名，改那一行即可，矩阵本身一格都不用动。
//

import Testing
import Foundation
@testable import finance

/// 唯一的调用 seam。契约签名：输入原始文本 → `(amount, inferredCurrency)`，失败抛错。
private func parseAmount(_ raw: String) throws -> (amount: Double, inferredCurrency: String?) {
    try WalletAmountParser.parse(raw)
}

/// 一行矩阵 = 原文 → (数值, 推断币种)。逐行 do/catch —— 一行意外抛错
/// 只记那一行的失败，不把整张表的其余行拖下水。
private func expectParses(_ rows: [(raw: String, amount: Double, currency: String?)],
                          sourceLocation: SourceLocation = #_sourceLocation) {
    for row in rows {
        do {
            let r = try parseAmount(row.raw)
            #expect(r.amount == row.amount,
                    "\(row.raw.debugDescription) 的数值应是 \(row.amount)，实得 \(r.amount)",
                    sourceLocation: sourceLocation)
            #expect(r.inferredCurrency == row.currency,
                    "\(row.raw.debugDescription) 的币种应是 \(row.currency ?? "nil")，实得 \(r.inferredCurrency ?? "nil")",
                    sourceLocation: sourceLocation)
        } catch {
            Issue.record("\(row.raw.debugDescription) 本应解析成功，却抛了：\(error)",
                         sourceLocation: sourceLocation)
        }
    }
}

// MARK: - 币种推断：只认无歧义记号

struct WalletAmountCurrencyInferenceTests {

    @Test("无歧义符号与独立大写 ISO 码：前置、后置、贴着数字都认得")
    func unambiguousTokensInferTheCurrency() {
        expectParses([
            ("£6.22",        6.22,    "GBP"),   // 契约主用例：英国设备的原样输出
            ("€1.234,56",    1234.56, "EUR"),   // 欧陆千分位 + 逗号小数
            ("6,22 €",       6.22,    "EUR"),   // 符号在后（德法版式）
            ("CHF 1'234.50", 1234.50, "CHF"),   // 瑞士撇号千分位
            ("9,99 zł",      9.99,    "PLN"),
            ("USD 20.00",    20.00,   "USD"),   // 独立 ISO 码，前置
            ("20.00 USD",    20.00,   "USD"),   // 独立 ISO 码，后置
        ])
    }

    @Test("普通/不间断/窄不间断空格一视同仁 —— 系统格式化真会夹 U+00A0 和 U+202F")
    func exoticSpacesAreTolerated() {
        expectParses([
            ("£\u{00A0}6.22", 6.22, "GBP"),     // no-break space
            ("£\u{202F}6.22", 6.22, "GBP"),     // narrow no-break space
            ("6,22\u{00A0}€", 6.22, "EUR"),     // 法式：数字与 € 之间是 NBSP
        ])
    }

    @Test("歧义符号绝不猜：$、¥、kr 都返回 nil，数值照常解析")
    func ambiguousSymbolsInferNothing() {
        // $ 可能是 USD/CAD/AUD/…，¥ 可能是 JPY/CNY，kr 可能是 SEK/NOK/DKK。
        // 猜错币种 = 静默篡改一笔账的币种，比不猜严重得多 —— 上层会落回本币。
        expectParses([
            ("$9.99",  9.99, nil),
            ("¥1200",  1200, nil),
            ("kr 50",  50,   nil),
            ("50 kr",  50,   nil),
        ])
    }

    @Test("ISO 码必须「独立、大写」：小写不算，嵌在单词里的更不算")
    func isoCodesMustStandAloneInUppercase() {
        expectParses([
            ("usd 20.00",  20.00, nil),   // 小写不认（契约：大写）
            ("FRAUD 10.00", 10.00, nil),  // FRAUD 里嵌着 AUD —— 「独立出现」挡它
        ])
    }

    @Test("裸数字没有任何记号可推 → nil")
    func bareNumbersInferNothing() {
        expectParses([
            ("6.22", 6.22, nil),
            ("12",   12,   nil),
        ])
    }
}

// MARK: - 千分位与小数分隔符的判定

struct WalletAmountSeparatorTests {

    @Test("最后一个分隔符后 1-2 位 = 小数，3 位 = 千分位")
    func lastSeparatorDigitCountDecides() {
        expectParses([
            ("1,234.56", 1234.56, nil),   // 英美：, 千分 + . 小数
            ("1.234,56", 1234.56, nil),   // 欧陆：. 千分 + , 小数
            ("1.234",    1234,    nil),   // 契约点名：单分隔符后 3 位 = 千分位
            ("1,234",    1234,    nil),
            ("6,2",      6.2,     nil),   // 后 1 位 = 小数
            ("1,23",     1.23,    nil),   // 后 2 位 = 小数
        ])
    }

    @Test("同一种分隔符出现多次 = 千分位")
    func repeatedSeparatorIsGrouping() {
        expectParses([
            ("1.234.567",    1234567,    nil),
            ("1,234,567.89", 1234567.89, nil),
        ])
    }

    @Test("瑞士撇号只可能是千分位，带不带小数都一样")
    func swissApostropheIsAlwaysGrouping() {
        expectParses([
            ("1'234",    1234,    nil),
            ("1'234.50", 1234.50, nil),
        ])
    }

    @Test("小于 1 的金额不许被零校验误伤 —— 拒的是 0，不是「以 0 开头」")
    func subUnitAmountsAreNotZero() {
        expectParses([
            ("0.50",   0.5,  nil),
            ("£0.01",  0.01, "GBP"),
        ])
    }

    @Test("整数部分全是 0 时，分隔符只可能是小数点 —— 没有格式化器会输出「零千二百五十」")
    func leadingZeroIntegerPartForcesDecimal() {
        // 千分位分组不会以一个孤零零的 0 打头，所以这一条与币种无关、与后面几位无关。
        // 缺了它，"0.999" 会被读成 999 —— 放大一千倍且没有确认卡片兜底。
        expectParses([
            ("0.001",  0.001, nil),
            ("0.500",  0.5,   nil),
            ("0,500",  0.5,   nil),
            ("£0.999", 0.999, "GBP"),
        ])
    }

    @Test("3 位小数币种：认出了 BHD/KWD/OMR/TND 就按 3 位小数读，不是千分位")
    func threeDecimalCurrenciesReadTheirOwnMinorUnits() {
        // 本机实测 Foundation：(6.225).formatted(.currency(code:"BHD").locale(en_GB))
        // == "BHD 6.225"、TND@fr_TN == "6,225 DT" —— 这正是 Wallet 递过来的形状。
        // 按「后跟 3 位 = 千分位」读会把 12.500 第纳尔静默记成 12500（落库层只拦
        // !isFinite / ==0 / ≥1e12，全都放行），而这条路没有确认卡片。
        expectParses([
            ("BHD 0.250",   0.25,     "BHD"),
            ("KWD 12.500",  12.5,     "KWD"),
            ("12.500 BHD",  12.5,     "BHD"),
            ("OMR 0.100",   0.1,      "OMR"),
            ("TND 3.100",   3.1,      "TND"),
            ("JOD 1.750",   1.75,     "JOD"),
            // 千分位 + 3 位小数同时在场（德区版式）：最后一个才是小数点。
            ("BHD 1.234,567", 1234.567, "BHD"),
            ("BHD 1,234.567", 1234.567, "BHD"),
        ])
    }

    @Test("这条例外**只**认已投出票的币种：0 位/2 位币种与推不出币种时，3 位仍是千分位")
    func minorUnitsExceptionNeverLeaksIntoOtherCurrencies() {
        // 判据必须来自同一串文本里已经无歧义认出的币种，不引入任何新猜测。
        expectParses([
            ("JPY 1.234", 1234, "JPY"),   // 0 位小数币种：千分位读法不变
            ("GBP 1.234", 1234, "GBP"),   // 2 位小数币种：千分位读法不变
            ("1.234",     1234, nil),     // 推不出币种：契约原样
            ("$1.234",    1234, nil),     // 歧义符号不投票 → 走不到这条例外
        ])
    }
}

// MARK: - 负数与括号（退款语义）

struct WalletAmountNegativeTests {

    @Test("负号在符号前后都认；括号 = 负数（银行对账单版式）")
    func minusAndParenthesesMeanRefund() {
        // 模型从 V2 起明确允许负数（退款/收入），解析器不许把它折成正数。
        expectParses([
            ("-£6.22",      -6.22,    "GBP"),
            ("£-6.22",      -6.22,    "GBP"),
            ("(£6.22)",     -6.22,    "GBP"),
            ("(6.22)",      -6.22,    nil),
            ("-1.234,56 €", -1234.56, "EUR"),
        ])
    }
}

// MARK: - 拒收：解析不出、零、非有限

struct WalletAmountRejectionTests {

    @Test("零金额、纯文字、空串一律抛错 —— 自动化那头显示失败，绝不静默记 0")
    func zeroAndGarbageThrow() {
        // 社区实测：Wallet 触发器偶发把 Amount 给成 0.0 / 空 —— 这正是绑 String
        // 自己解析的全部理由。0 元的账没有信息量，多半是解析失败的产物（与
        // TransactionManager.save 的零校验同一条哲学），必须让自动化亮红灯。
        for raw in ["0", "0.00", "£0.00", "0,00 €", "", "   ", "Pending", "N/A", "NaN", "£", "--",
                    "0.000", "BHD 0.000"] {   // 3 位小数的 0 也是 0，两条例外都不许把它救活
            #expect(throws: (any Error).self, "\(raw.debugDescription) 应该抛错") {
                _ = try parseAmount(raw)
            }
        }
    }

    @Test("拒收形态可区分：0 与「读不出数」不是同一种错")
    func rejectionKindsStayDistinguishable() {
        // 调用方（LogWalletTransactionIntent.makeDraft）按这两种形态分叉成两句
        // **不同的**用户文案：0 元是预授权的正常形态（映射没坏），读不出数才该
        // 指路去查映射。折成同一个 case 会让「请检查字段映射」指着没坏的东西。
        #expect(throws: WalletAmountParser.ParseError.zeroAmount) { _ = try parseAmount("£0.00") }
        #expect(throws: WalletAmountParser.ParseError.noNumber) { _ = try parseAmount("Pending") }
        #expect(throws: WalletAmountParser.ParseError.noNumber) { _ = try parseAmount("") }
    }

    @Test("超长数字不崩：要么抛错，要么给有限非零值 —— 绝不放非有限值出门")
    func hugeNumbersNeverYieldNonFinite() {
        // 非有限值一路漏下去会让 TransactionDraft.toJson() 抛错、draftCache 静默变 nil
        // （TransactionManager.swift:55-60 记着这一课）。抛错与有限值都合法，
        // NaN / ±inf / 0 不合法。
        for raw in ["123456789012345678901234567890.99",
                    "9999999999999999999999999999999999"] {
            do {
                let r = try parseAmount(raw)
                #expect(r.amount.isFinite, "\(raw.debugDescription) 解析成功就必须有限")
                #expect(r.amount != 0, "\(raw.debugDescription) 解析成功就不许折成 0")
            } catch {
                // 抛错也是契约允许的出路。
            }
        }
    }
}

// MARK: - 前缀式无歧义记号（2026-08-15 轮 17 修）

/// 出国刷卡静默按主币种落库那条 P1 的回归钉。
///
/// 病灶：`inferCurrency` 从前只认 £ / € / zł / 独立大写 ISO 码四条，于是
/// **全部带国家前缀的美元/日元记号与全部单字形非拉丁符号**都推不出币种，
/// 一路落到 `HomeCurrency.current` —— 而这条路**没有确认卡片**（后台静默入库），
/// 落库层也刻意不兜。UK 用户在香港刷一次 Apple Pay：`HK$1,234.50` → 库里 GBP 1234.50。
///
/// ⚠️ 判据是「**系统格式化真的会输出这一串**」，不是「这个符号看着像那个币」——
/// 每一行都拿 `formatted(.currency(code:).locale(...))` 本机实渲过。
struct WalletAmountPrefixedMarkTests {

    @Test("带国家前缀的美元/日元记号：en_GB 版式（前置）")
    func prefixedDollarMarksAreUnambiguous() {
        expectParses([
            ("US$1,234.50", 1234.50, "USD"),
            ("HK$1,234.50", 1234.50, "HKD"),
            ("NT$1,234",    1234,    "TWD"),
            ("CA$1,234.50", 1234.50, "CAD"),
            ("A$1,234.50",  1234.50, "AUD"),
            ("NZ$1,234.50", 1234.50, "NZD"),
            ("MX$1,234.50", 1234.50, "MXN"),
            ("R$1.234,50",  1234.50, "BRL"),
            ("JP¥1,234",    1234,    "JPY"),
            ("CN¥1,234.50", 1234.50, "CNY"),
        ])
    }

    @Test("后置版式（de_DE）与 fr_FR 的 $XX 写法一样认得")
    func suffixedAndFrenchMarksAreUnambiguous() {
        expectParses([
            ("1.234,50 CA$", 1234.50, "CAD"),
            ("1.234,50 HK$", 1234.50, "HKD"),
            ("1.234,50 AU$", 1234.50, "AUD"),
            ("1 234,50 $US", 1234.50, "USD"),
            ("1 234,50 $CA", 1234.50, "CAD"),
            ("1 234,50 $AU", 1234.50, "AUD"),
        ])
    }

    @Test("单字形非拉丁符号：一符一币，零撞形风险")
    func singleGlyphMarksAreUnambiguous() {
        expectParses([
            ("₩1,234",     1234,    "KRW"),
            ("₹1,234.50",  1234.50, "INR"),
            ("₪1,234.50",  1234.50, "ILS"),
            ("₫1,234",     1234,    "VND"),
            ("₱1,234.50",  1234.50, "PHP"),
            ("฿1,234.50",  1234.50, "THB"),
            ("₺1.234,50",  1234.50, "TRY"),
        ])
    }

    @Test("⛔ 长记号必须先匹配并被吃掉：US$ 里含 S$、CA$ 里含 A$")
    func longerMarksWinAndAreConsumed() {
        // 逐个 contains 会同时投出两票 → votes.count == 2 → 全部弃权，
        // 等于这一整族白加。这条钉的就是那个失效模式（同 DraftAudit 的纪律）。
        expectParses([
            ("US$9.99", 9.99, "USD"),   // 不是 SGD
            ("CA$9.99", 9.99, "CAD"),   // 不是 AUD
        ])
    }

    @Test("裸 $ / ¥ 的弃权纪律一个字没动")
    func bareAmbiguousSymbolsStillAbstain() {
        expectParses([
            ("1.234,50 $", 1234.50, nil),   // de_DE 的 USD 版式：裸 $，一符多币
            ("1.234 ¥",    1234,    nil),   // de_DE 的 JPY 版式：裸 ¥
        ])
    }
}
