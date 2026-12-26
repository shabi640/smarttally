//
//  AW3AddendumNewAPITests.swift
//  financeTests
//
//  **AW3 加派第 ⑯ 条（NF-v29-6）**：Siri / 快捷指令「Log by Sentence」那一路，金额被进账那两道网收走时 ⛔ 不再请用户「补金额」。
//  用本批新入口（`LogSentenceIntent.notConfirmableText` / `LedgerSentenceRules.amountHeldAsMoneyIn`）⇒ 修前那棵树上编不过（红 = 编译失败），
//  只用旧入口的读者在 `AW3AddendumTests.swift`。
//
//  ⭐ 测在**落定逻辑那一层**（裁定：不跑宿主 Intent）：`perform()` 的顺序是 拒绝边界 → 交给助手 → 抽取（唯一一次模型调用，只给商户 / 分类）
//  → 能力边界 → `draft.canConfirm`。金额 / 方向全在代码侧（`LedgerSentenceRules.resolve`），所以这里逐道把同一份判据走一遍、
//  模型那一格传空（`raw: [:]`）—— 与生产的差别只在商户 / 分类两格，而这两格不进 `canConfirm`。
//  ⚠️ 零 `import FoundationModels`、零模型、不起容器。
//

import Testing
import Foundation
@testable import finance

struct AW3MoneyInSiriLineTests {

    static let moneyInLineZh = "看起来是钱进来了，这一笔没有记。进账、借来的钱在 App 的钱庄里记；是你付出去的，就说「我付了……」再记一次。"
    static let moneyInLineEn = "This looks like money coming in, so nothing was logged. Log income or money you borrowed in the app's Bank; if you paid it, say \"I paid …\" and try again."   // L() 英文直引号（D2 ⑤-1）；文127（2026-12-15）换字
    static let askAmountZh = "请补充金额，例如「咖啡 32」。"
    static let askAmountEn = "Add an amount, for example \"Coffee 4.50\"."

    /// 两道网各六语：钱进来的线索（`moneyInNeedsClarification`，v29 文档里的病例句）与读不出方向的收入名词（`incomeDirectionNeedsClarification`）。
    @Test("进账那两道网收走金额：Siri 那一路走到「缺金额」那一格时说「像是钱进来、没记」，⛔ 不请补金额（六语两族）", arguments: [
        ("Ryanair reimbursed me £45", "GBP"), ("£45 from Ryanair landed on my card", "GBP"),
        ("£950 landed in my account this morning", "GBP"),
        ("保险赔了我 200 块", "CNY"), ("押金 500 块已经回到我账户了", "CNY"), ("小王还了我 200", "CNY"),
        ("Air France m'a reversé 120 €", "EUR"), ("Vendu ma veste sur Vinted, 40 €", "EUR"),
        ("Die 34,99 € sind auf meiner Karte gelandet", "EUR"), ("Altes Handy auf Kleinanzeigen verkauft, 160 €", "EUR"),
        ("Iberia me ha compensado con 120 €", "EUR"),
        ("Fui ressarcido em 40 €", "EUR"), ("Os 30 € já estão outra vez na conta", "EUR"),
        // 读不出方向的收入名词
        ("tips 20", "GBP"), ("interest £12", "GBP"), ("小费 20", "CNY"), ("利息 12", "CNY"),
        ("pourboire 20 €", "EUR"), ("intérêts 12 €", "EUR"), ("Trinkgeld 20 €", "EUR"), ("Zinsen 12 €", "EUR"),
        ("propina 20 €", "EUR"), ("intereses 12 €", "EUR"), ("gorjeta 20 €", "EUR"), ("juros 12 €", "EUR"),
    ])
    func heldSentencesSayMoneyCameIn(_ text: String, _ home: String) {
        // 前提：`perform()` 真的走到「缺金额」那一格 —— 不拒、不交给助手、能力边界放行、草稿不可确认。
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        #expect(!LogSentenceIntent.requiresAssistant(text))
        let draft = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: home)
        #expect(LedgerSentenceRules.unsupported(draft) == nil)
        #expect(!draft.canConfirm)
        // 会红的那一半：那一格说的是什么。
        #expect(LedgerSentenceRules.amountHeldAsMoneyIn(text))
        #expect(LogSentenceIntent.notConfirmableText(utterance: text, lang: "zh-Hans") == Self.moneyInLineZh)
        #expect(LogSentenceIntent.notConfirmableText(utterance: text, lang: "en") == Self.moneyInLineEn)
    }

    /// 裁定：「说成支出」那半句只有在真走得通时才指。六语的「我付了 …」逐句走一遍：两族各一类（方向说清的收入名词 / 钱进来那几句换成自己付）。
    @Test("话术指的说法真走得通：六语「我付了 / I paid / J'ai payé / Ich habe … bezahlt / Pagué / Paguei」⇒ 一张可确认的支出草稿", arguments: [
        ("我付了 20 小费", "CNY"), ("我付了 12 利息", "CNY"), ("我付了 200", "CNY"),
        ("I paid a £20 tip", "GBP"), ("I paid the £12 interest", "GBP"), ("I paid £45", "GBP"),
        ("J'ai payé 20 € de pourboire", "EUR"), ("J'ai payé 12 € d'intérêts", "EUR"), ("J'ai payé 120 €", "EUR"),
        ("Ich habe 20 € Trinkgeld bezahlt", "EUR"), ("Ich habe 12 € Zinsen bezahlt", "EUR"), ("Ich habe 34,99 € bezahlt", "EUR"),
        ("Pagué 20 € de propina", "EUR"), ("Pagué 12 € de intereses", "EUR"), ("Pagué 120 €", "EUR"),
        ("Paguei 20 € de gorjeta", "EUR"), ("Paguei 12 € de juros", "EUR"), ("Paguei 40 €", "EUR"),
    ])
    func pointerPhrasingWorks(_ text: String, _ home: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        #expect(!LogSentenceIntent.requiresAssistant(text))
        #expect(!LedgerSentenceRules.amountHeldAsMoneyIn(text))
        let draft = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: home)
        #expect(LedgerSentenceRules.unsupported(draft) == nil)
        #expect(draft.canConfirm)
    }

    @Test("中文要带「我」：「付了小费 20」照旧读不出方向（所以话术写的是「我付了」）")
    func zhPointerNeedsTheSubject() {
        #expect(LedgerSentenceRules.amountHeldAsMoneyIn("付了小费 20"))
        #expect(!LedgerSentenceRules.amountHeldAsMoneyIn("我付了小费 20"))
    }

    /// v7（T）：只做中英（用户决策 6），四语表已删 —— fr / de / es / pt 说的是英文那一句（1.0 这里钉四语译文里的「我付了」）。
    @Test("非中文界面跟英文：引号里那半句是 I paid，且不是「补金额」那一句")
    func translationsCarryThePhrase() {
        for lang in ["fr", "de", "es", "pt"] {
            let line = LogSentenceIntent.notConfirmableText(utterance: "tips 20", lang: lang)
            #expect(line == Self.moneyInLineEn)
            if line == LogSentenceIntent.notConfirmableText(utterance: "Starbucks coffee", lang: lang) {
                Issue.record("\(lang)：两种缺金额说的是同一句「\(line)」")
            }
        }
    }

    @Test("真没说数的句子照旧请补金额（逐字原来那一句、同一条 key）", arguments: [
        "星巴克", "Starbucks coffee", "café chez Starbucks", "Kaffee bei Starbucks", "café en Starbucks", "café no Starbucks",
        "lunch at Pret", "打车回家",
    ])
    func ordinaryMissingAmountKeepsTheQuestion(_ text: String) {
        #expect(!LedgerSentenceRules.amountHeldAsMoneyIn(text))
        #expect(LogSentenceIntent.notConfirmableText(utterance: text, lang: "zh-Hans") == Self.askAmountZh)
        #expect(LogSentenceIntent.notConfirmableText(utterance: text, lang: "en") == Self.askAmountEn)
    }

    @Test("备注里的话不算：剪掉备注之后读（与 resolve 同一份句子）")
    func noteIsStripped() {
        #expect(LedgerSentenceRules.amountHeldAsMoneyIn("小费 20，备注：上次那家"))
        #expect(!LedgerSentenceRules.amountHeldAsMoneyIn("星巴克 32，备注：他退了我 5 块"))
    }
}
