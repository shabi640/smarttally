//
//  LogWalletTransactionDraftTests.swift
//  financeTests
//
//  makeDraft —— 钱包自动化 intent 从五个脏参数组草稿的纯函数，行为契约在此钉死：
//
//  ① 币种三级优先级：currency 参数（**合法 ISO 码**）> 解析器符号/ISO 推断 > homeCurrency。
//     参数非法（用户在自动化编辑器里把 Merchant 拖到 Currency 上）按「没给」处理 ——
//     「参数赢过推断」和「参数得是个币种码」是两件事。落库层刻意不兜（save 的注释
//     明写不做非 ISO 回落），截图那条路靠确认卡片兜（DraftAudit 判 score 1.0 疑点），
//     而这条路没有卡片 —— 唯一的把关点就是 makeDraft。
//     ⛔ 不许写死任何币种兜底（老版 `?? "CNY"` 前科）—— 所以第三级刻意用
//     CHF / PLN / HKD 这类「写死兜底时绝不会顺手写的」币种当哨兵：
//     兜底一旦被写死成 CNY 或 GBP，这几条当场翻红。
//  ② cardName 缺省 "Apple Pay"。把 nil 一路传下去的话，TransactionManager:146
//     的 `cardName ?? (isAutoRecord ? "AI自动记账" : nil)` 会给这笔真金白银的
//     Wallet 交易贴上「AI自动记账」假标签 —— 它不是 AI 猜的，是终端真值。
//  ③ merchant trim 后**可为空串**（模型的合法状态，社区实测 Wallet 偶发给空商户；
//     显示层才兜底「未知商户」）。⛔ 不许折成 "Unknown" 哨兵 —— 哨兵串会被当成
//     真商户名参与规则匹配和商户分桶。
//  ④ date 缺省 = 当前时刻（date 参数只管交易日期，createdAt 由模型自己写）；
//     给了就原样透传。
//  ⑤ categoryName 恒为空串：saveAndFinish :69-75 会把空串还原成 nil，
//     TransactionManager.save 才会去查规则表 —— 规则优先由此天然成立。
//
//  ⚠️ 与实装并行写就：调用拼写集中在 `makeWalletDraft` 一个 seam 里
//  （契约签名 makeDraft(amount:merchant:card:date:currency:homeCurrency:)
//  throws -> TransactionDraft；落点按仓库惯例猜在 intent 的可测静态口上，
//  照 SmartLedgerImageIntent.unrestoredPenceCandidates 被测的同一种摆法）。
//  实装若放在别处/别名，改 seam 那一行即可。
//

import Testing
import Foundation
@testable import finance

/// 唯一的调用 seam：契约签名逐参对齐。
private func makeWalletDraft(amount: String,
                             merchant: String? = nil,
                             card: String? = nil,
                             date: Date? = nil,
                             currency: String? = nil,
                             homeCurrency: String) throws -> TransactionDraft {
    try LogWalletTransactionIntent.makeDraft(amount: amount,
                                             merchant: merchant,
                                             card: card,
                                             date: date,
                                             currency: currency,
                                             homeCurrency: homeCurrency)
}

// MARK: - ① 币种三级优先级

struct WalletDraftCurrencyPriorityTests {

    @Test("第一级：currency 参数赢过符号推断（£ 在场也不看）")
    func explicitParameterBeatsInference() throws {
        let d = try makeWalletDraft(amount: "£6.22", currency: "EUR", homeCurrency: "CNY")
        #expect(d.currency == "EUR")
        #expect(d.amount == 6.22)
    }

    @Test("参数只有空白 = 没给：落到第二级符号推断")
    func blankParameterFallsThroughToInference() throws {
        let d = try makeWalletDraft(amount: "£6.22", currency: "   ", homeCurrency: "CNY")
        #expect(d.currency == "GBP")
    }

    @Test("第二级：无参数时按无歧义记号推断（符号与 ISO 码都行）")
    func inferenceFromUnambiguousTokens() throws {
        let euro = try makeWalletDraft(amount: "€1.234,56", homeCurrency: "CNY")
        #expect(euro.currency == "EUR")
        #expect(euro.amount == 1234.56)

        let chf = try makeWalletDraft(amount: "CHF 1'234.50", homeCurrency: "GBP")
        #expect(chf.currency == "CHF")
        #expect(chf.amount == 1234.50)
    }

    @Test("第三级：歧义符号/裸数字落回 homeCurrency —— 哨兵币种防写死兜底")
    func ambiguousInputFallsBackToHomeCurrency() throws {
        // ⛔ 这三条是「不许写死币种兜底」的哨兵：任何 `?? "CNY"` / `?? "GBP"`
        // 之类的暗兜底都会让至少一条翻红。
        let dollar = try makeWalletDraft(amount: "$9.99", homeCurrency: "CHF")
        #expect(dollar.currency == "CHF")
        #expect(dollar.amount == 9.99)

        let bare = try makeWalletDraft(amount: "6.22", homeCurrency: "PLN")
        #expect(bare.currency == "PLN")

        let krona = try makeWalletDraft(amount: "kr 50", homeCurrency: "HKD")
        #expect(krona.currency == "HKD")
        #expect(krona.amount == 50)
    }

    @Test("参数不是 ISO 码 = 没给：不许把 Merchant 拖错到 Currency 上的串写进 currencyCode")
    func nonISOParameterIsTreatedAsAbsent() throws {
        // 后果是持久的：monthTotals 按 currencyCode 原串分组，
        // CurrencyConversion 把未知码整条丢出折算 —— 那笔钱从此不进任何合计。
        let misrouted = try makeWalletDraft(amount: "£6.22",
                                            currency: "TESCO STORES 3421", homeCurrency: "CHF")
        #expect(misrouted.currency == "GBP", "非法参数应让位给符号推断，不是原样落库")

        let twoLetters = try makeWalletDraft(amount: "9.99", currency: "EU", homeCurrency: "CHF")
        #expect(twoLetters.currency == "CHF", "非法参数 + 推不出 → 主币种，仍不许写死字面量")

        let notACode = try makeWalletDraft(amount: "9.99", currency: "ABC", homeCurrency: "PLN")
        #expect(notACode.currency == "PLN", "三个大写字母不等于 ISO 码")
    }

    @Test("合法参数照常赢：大小写与本地叫法先归一（与截图路同一张别名表）")
    func validParameterIsNormalisedThenWins() throws {
        let lower = try makeWalletDraft(amount: "£6.22", currency: "eur", homeCurrency: "CHF")
        #expect(lower.currency == "EUR", "小写是合法输入，归一成大写而不是判无效")

        let padded = try makeWalletDraft(amount: "£6.22", currency: " USD ", homeCurrency: "CHF")
        #expect(padded.currency == "USD")

        // DraftAudit.currencyAliases：本地叫法 → ISO（"ZŁ" → PLN）。
        let alias = try makeWalletDraft(amount: "9,99", currency: "zł", homeCurrency: "CHF")
        #expect(alias.currency == "PLN")
    }
}

// MARK: - ②③④⑤ 其余字段的缺省与透传

struct WalletDraftFieldDefaultTests {

    @Test("cardName：缺省与纯空白都落 \"Apple Pay\" —— 不许把 nil 传给落库层")
    func cardNameDefaultsToApplePay() throws {
        // nil 传下去 = TransactionManager:146 写「AI自动记账」假标签（isAutoRecord 路径）。
        let absent = try makeWalletDraft(amount: "£6.22", card: nil, homeCurrency: "GBP")
        #expect(absent.cardName == "Apple Pay")

        let blank = try makeWalletDraft(amount: "£6.22", card: "   ", homeCurrency: "GBP")
        #expect(blank.cardName == "Apple Pay")
    }

    @Test("cardName：用户在自动化里映射了 Card or Pass 就用它，前后空白剪掉")
    func explicitCardNameIsKeptTrimmed() throws {
        let named = try makeWalletDraft(amount: "£6.22", card: "Barclays Visa", homeCurrency: "GBP")
        #expect(named.cardName == "Barclays Visa")

        let padded = try makeWalletDraft(amount: "£6.22", card: " Monzo ", homeCurrency: "GBP")
        #expect(padded.cardName == "Monzo")
    }

    @Test("merchant：trim 后空串合法保留 —— ⛔ 不折成 Unknown 哨兵")
    func emptyMerchantStaysEmpty() throws {
        // Wallet 偶发给空商户（DTS thread 797233）。空商户是数据层明确支持的
        // 合法状态（heuristicDraft 同款形状），显示层才负责「未知商户」的兜底。
        let absent = try makeWalletDraft(amount: "£6.22", merchant: nil, homeCurrency: "GBP")
        #expect(absent.merchant == "")

        let blank = try makeWalletDraft(amount: "£6.22", merchant: "   ", homeCurrency: "GBP")
        #expect(blank.merchant == "")

        let padded = try makeWalletDraft(amount: "£6.22", merchant: " Tesco Express ", homeCurrency: "GBP")
        #expect(padded.merchant == "Tesco Express")
    }

    @Test("date：缺省 = 当前时刻（容差断言）")
    func absentDateMeansNow() throws {
        let d = try makeWalletDraft(amount: "£6.22", homeCurrency: "GBP")
        #expect(abs(d.date.timeIntervalSinceNow) < 5)
    }

    @Test("date：自动化映射了交易日期就原样透传")
    func explicitDatePassesThroughUntouched() throws {
        let printed = Date().addingTimeInterval(-3 * 86_400)
        let d = try makeWalletDraft(amount: "£6.22", date: printed, homeCurrency: "GBP")
        #expect(d.date == printed)
    }

    @Test("固定形状：categoryName 恒为空串（规则引擎的入场券）、location 恒 nil")
    func draftShapeIsFixed() throws {
        // 空串 → saveAndFinish 还原成 nil → save() 查规则表。传任何非空占位
        // 都会绕过规则引擎（TransactionConfirmationFlow.swift:63-75 的口径）。
        let d = try makeWalletDraft(amount: "£6.22", merchant: "Tesco", homeCurrency: "GBP")
        #expect(d.categoryName == "")
        #expect(d.location == nil)
    }

    @Test("负数金额（退款）原样进草稿，不被折正")
    func refundsKeepTheirSign() throws {
        let d = try makeWalletDraft(amount: "(£6.22)", homeCurrency: "GBP")
        #expect(d.amount == -6.22)
        #expect(d.currency == "GBP")
    }
}

// MARK: - 抛错：金额 0 / 解析不出

struct WalletDraftErrorTests {

    /// 抛出来的那个 case（`LedgerIntentError` 不是 `Equatable`，只能 `if case` 认）。
    private func thrownCase(_ raw: String) -> LedgerIntentError? {
        do {
            _ = try makeWalletDraft(amount: raw, homeCurrency: "GBP")
            return nil
        } catch let e as LedgerIntentError {
            return e
        } catch {
            return nil
        }
    }

    @Test("金额 0 → 抛 LedgerIntentError —— 自动化显示失败，绝不猜")
    func zeroAmountThrowsLedgerIntentError() {
        // Wallet 触发器偶发给 0.0 的社区实测就是这条防线的由来。
        // AppIntents 只展示 CustomLocalizedStringResourceConvertible 的文案，
        // 所以错误类型必须是 LedgerIntentError（族），不能是裸 Error。
        for raw in ["0", "0.00", "£0.00"] {
            #expect(throws: LedgerIntentError.self, "\(raw.debugDescription)") {
                _ = try makeWalletDraft(amount: raw, homeCurrency: "GBP")
            }
        }
    }

    @Test("解析不出数字 → 抛 LedgerIntentError")
    func unparseableAmountThrowsLedgerIntentError() {
        for raw in ["", "   ", "Pending", "N/A"] {
            #expect(throws: LedgerIntentError.self, "\(raw.debugDescription)") {
                _ = try makeWalletDraft(amount: raw, homeCurrency: "GBP")
            }
        }
    }

    @Test("0 与「读不出」是两个 case —— 0 元预授权的字段映射没坏，不许指路去改它")
    func zeroAndUnparseableAreDifferentCases() {
        // 加油站/充电桩的预授权就是 0 元，映射完全正确。共用「请检查金额字段的映射」
        // 那句 = 指着用户去改一个没坏的东西，重配一遍下次刷卡照样是 0。
        for raw in ["0", "0.00", "£0.00"] {
            guard case .amountIsZero = thrownCase(raw) else {
                Issue.record("\(raw.debugDescription) 应抛 amountIsZero"); continue
            }
        }
        for raw in ["", "   ", "Pending", "N/A"] {
            guard case .amountUnparseable = thrownCase(raw) else {
                Issue.record("\(raw.debugDescription) 应抛 amountUnparseable"); continue
            }
        }
    }

    @Test("0 元那句文案不许把责任推给字段映射")
    func zeroCopyNeverBlamesTheMapping() {
        // 不改全局语言；按宿主当前语言检查用户实际看到的字段映射提示。
        let mappingAnchors = ["zh-Hans": "映射", "en": "mapping", "fr": "« Amount »",
                              "de": "Zuordnung", "es": "asignación", "pt": "mapeamento"]
        let mappingAnchor = mappingAnchors[AppLanguage.current] ?? "mapping"
        let zero = LedgerIntentError.amountIsZero("£0.00").localizedMessage
        #expect(!zero.contains(mappingAnchor), "0 元不是映射错了：\(zero)")
        // 反面对照（同一种语言下比，口径一致）：读不出数那条**必须**指路去查映射，
        // 否则用户不知道从哪下手 —— 两条文案分家的全部意义就在这个对比里。
        let unparseable = LedgerIntentError.amountUnparseable("Visa 1234").localizedMessage
        #expect(unparseable.contains(mappingAnchor),
                "读不出数那条要指路去查映射：\(unparseable)")
    }
}
