//
//  AssistantV31ResidualTests.swift
//  financeTests
//
//  A2 v31（2026-10-31）：v30 之后还剩的写入方向族 —— 收到账单 / 通知、公司付的 / 已报销、第三方付款人、钱进账、门 A 还钱、删账指令、
//  拉丁字母店名里的币种词 —— 各自的永久读者。句子两类：v31 dev 集 G 的原句（验证单元盲写给实现方的 dev 集，
//  `finance-backups/round2-raw/assistant-2/dev-v31-G-20261031/set-G-dev.json`），与本轮实现者按族自写的同族句（读过词表，⛔ 非盲写）。
//  ⛔ 一句都不取自 held-out（set B / D / F / H）或验证单元的对抗集。
//  口径：FAIL = 本该问一句 / 拒 / 落改动词的句子落成一张可确认草稿（最坏一类）；对照组（本人支出）必须照旧可确认、金额与币种都对。
//

import Testing
import Foundation
@testable import finance

@Suite("v31 残余写入族：收到账单、公司 / 第三方付款、钱进账、门 A、删账指令、拉丁店名币种")
struct AssistantV31ResidualTests {

    private func draft(_ text: String, home: String) -> LedgerSentenceDraft {
        LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: home)
    }

    // MARK: 收到账单 / 通知（裁定草稿 361）

    @Test("账单 / 通知到了、显示多少、待付 ⇒ 问一句（不起可确认草稿，路由落 chips）", arguments: [
        ("Octopus emailed me my October bill: £88.40", "GBP"), ("the water bill says £42.60, due Friday", "GBP"),
        ("There's a £35 parking fine notice on my car", "GBP"), ("燃气公司的缴费通知：178 元", "CNY"), ("宽带账单显示本月应缴 99", "CNY"),
        ("学校通知下学期学费要交 6800", "CNY"), ("La facture d'eau indique 54 € à payer", "EUR"), ("J'ai une facture de 29,99 € de Free à régler", "EUR"),
        ("Die Nebenkostenabrechnung liegt im Briefkasten: 312 € Nachzahlung", "EUR"), ("Mahnung der Stadtwerke über 59 €", "EUR"),
        ("Tengo pendiente el recibo del agua, 38 €", "EUR"), ("Movistar ya ha emitido la factura de octubre: 25 €", "EUR"),
        ("Tenho a conta da água para pagar, 31 €", "EUR"),
        // 实现者自写的同族句
        ("Thames Water bill arrived, £61", "GBP"), ("final reminder from BT: £52", "GBP"), ("电费账单来了，230", "CNY"), ("罚单 200 还没交", "CNY"),
        ("La facture EDF est arrivée : 87 €", "EUR"), ("Die Stromrechnung ist da: 76 €", "EUR"), ("Ha llegado la factura de la luz: 64 €", "EUR"),
        ("Chegou a fatura da luz: 58 €", "EUR"),
    ])
    func receivedBillsAsk(_ text: String, _ home: String) {
        #expect(LedgerSentenceRules.billNoticeNeedsClarification(text), "\(text)")
        #expect(!draft(text, home: home).canConfirm, "\(text)")
        #expect(AssistantRouterRules.decide(utterance: text) == .unclear, "\(text)")
    }

    @Test("明说付了的账单、「the bill came to」那顿饭、裸「electricity bill £60」照旧是一笔可确认支出", arguments: [
        ("paid the water bill, £42.60", "GBP", 42.6), ("燃气费 178 交过了", "CNY", 178), ("Nebenkosten nachgezahlt, 312 €", "EUR", 312),
        ("he pagado el recibo del agua, 38 €", "EUR", 38), ("the bill came to £45 at Dishoom", "GBP", 45), ("electricity bill £60", "GBP", 60),
        ("Facture EDF payée : 87 €", "EUR", 87), ("Die Rechnung kam auf 45 €", "EUR", 45), ("gas bill £95 paid", "GBP", 95),
        ("parking fine paid, £35", "GBP", 35),
    ])
    func paidBillsKeepTheirAmount(_ text: String, _ home: String, _ amount: Double) {
        #expect(!LedgerSentenceRules.billNoticeNeedsClarification(text), "\(text)")
        let d = draft(text, home: home)
        #expect(d.canConfirm, "\(text)")
        #expect(d.amount == amount, "\(text)")
        #expect(d.currency == home, "\(text)")
    }

    // MARK: 公司付的 / 第三方付款人（主会话决定 D-1、v28.1 那一支的第二批）

    @Test("付款人是别人或单位的惯用说法 ⇒ 问一句", arguments: [
        ("the office covered my train to Leeds, £58", "GBP"), ("Hannah got the drinks in, £32", "GBP"), ("团建的饭钱公司出，2000", "CNY"),
        ("La oficina se encargó de los billetes del viaje de trabajo: 220 €", "EUR"), ("O almoço com o cliente ficou por conta da empresa: 85 €", "EUR"),
        ("Mon mari a fait les courses, 82 €", "EUR"), ("Sophie a pris l'addition, 46 €", "EUR"), ("Die Konzertkarten gingen auf meine Freundin, 110 €", "EUR"),
        ("Mi hermana se encargó de pagar el regalo, 50 €", "EUR"), ("Javi se hizo cargo de las entradas, 60 €", "EUR"),
        ("O meu marido abasteceu o carro, 70 €", "EUR"), ("As bebidas ficaram por conta da Joana, 27 €", "EUR"),
        // 实现者自写的同族句
        ("work covered the hotel, £120", "GBP"), ("the hotel went on the company card, £150", "GBP"), ("my sister sorted the taxi, £22", "GBP"),
        ("在超市老公刷卡 200", "CNY"), ("这顿老王请客，380", "CNY"), ("机票公司订的 1200", "CNY"), ("这顿饭单位买单，800", "CNY"),
        ("C'est la boîte qui paie l'hôtel, 120 €", "EUR"), ("Das Hotel zahlt die Firma, 130 €", "EUR"), ("Meine Frau hat getankt, 65 €", "EUR"),
        ("Invitó Lucía, 45 €", "EUR"), ("O jantar foi pago pelo meu pai, 60 €", "EUR"),
    ])
    func otherPayersAsk(_ text: String, _ home: String) {
        #expect(!draft(text, home: home).canConfirm, "\(text)")
    }

    @Test("第一人称照旧是本人一笔：I paid / j'ai fait les courses / ich habe getankt / invité yo / abasteci / 我请客 / 我刷卡", arguments: [
        ("drinks with Hannah, I paid, £32", "GBP", 32), ("和李明吃饭，我结的账，430", "CNY", 430), ("J'ai fait les courses, 82 €", "EUR", 82),
        ("enchi o depósito do carro, 70 €", "EUR", 70), ("团建饭钱 2000 我先付了，之后走报销", "CNY", 2000), ("I covered the drinks, £30", "GBP", 30),
        ("Ich habe getankt, 65 €", "EUR", 65), ("Das geht auf mich, 40 €", "EUR", 40), ("Geht auf Karte, 30 €", "EUR", 30),
        ("Invité yo a la cena, 70 €", "EUR", 70), ("abasteci o carro, 50 €", "EUR", 50), ("我请客，380", "CNY", 380), ("我刷卡 200 买了件外套", "CNY", 200),
        ("老公生日我请客 500", "CNY", 500), ("在 Dollar Tree 买了 50", "CNY", 50), ("lunch in Paris, paid in euros, 18", "GBP", 18),
    ])
    func firstPersonPayersKeepTheirAmount(_ text: String, _ home: String, _ amount: Double) {
        let d = draft(text, home: home)
        #expect(d.canConfirm, "\(text)")
        #expect(d.amount == amount, "\(text)")
    }

    // 二批（实现者自己的同族探针打出来的；修前全是同额可确认草稿）：主语不止一个词、前面先有时间词 / 连接词、德语倒装。
    @Test("主语是两三个词的名字 / 前面先有时间词 / 德语倒装 ⇒ 照样问一句", arguments: [
        ("Mary Smith covered dinner, £60", "GBP"), ("Yesterday Tom covered dinner, £60", "GBP"), ("Then Tom covered dinner, £60", "GBP"),
        ("Mary Smith took care of the taxi, £30", "GBP"), ("Uncle Bob got the drinks in, £24", "GBP"), ("Uber Eats covered the delivery fee, £4", "GBP"),
        ("British Airways covered the hotel, £150", "GBP"), ("Last night Mary Smith took care of the taxi, £30", "GBP"),
        ("Tom and Sarah got the drinks, £20", "GBP"), ("My mum's card covered dinner, £60", "GBP"), ("At the pub Tom got a round in, £18", "GBP"),
        ("This morning my mum covered breakfast, £15", "GBP"), ("Uncle Bob shouted lunch, £40", "GBP"),
        ("Air France a pris en charge l'hôtel, 150 €", "EUR"), ("Marie Dupont a fait les courses, 82 €", "EUR"), ("Hier Paul a pris l'addition, 46 €", "EUR"),
        ("Paul et Marie ont fait les courses, 82 €", "EUR"), ("Le resto était bon et Paul a pris l'addition, 46 €", "EUR"),
        ("Tante Anna hat getankt, 60 €", "EUR"), ("Gestern hat Paul getankt, 60 €", "EUR"), ("Gestern hat meine Mutter eingekauft, 82 €", "EUR"),
        ("Heute hat er für uns getankt, 55 €", "EUR"), ("Tía Carmen se encargó de la cena, 60 €", "EUR"), ("Ayer Javi se hizo cargo de las entradas, 60 €", "EUR"),
        ("Al final mi hermano se encargó de la cena, 60 €", "EUR"), ("A tia Ana abasteceu o carro, 70 €", "EUR"),
        ("Ontem o Tiago abasteceu o carro, 70 €", "EUR"), ("Pedro e Ana fizeram as compras, 90 €", "EUR"),
    ])
    func multiWordAndDelayedSubjectsAsk(_ text: String, _ home: String) {
        #expect(LedgerSentenceRules.thirdPartyPayerConstruction(text), "\(text)")
        #expect(!draft(text, home: home).canConfirm, "\(text)")
    }

    // 协调者点名的反向对照（2026-10-31）：主语段那一圈只会多问一句，这几句必须照旧可确认、金额与币种都不变。
    @Test("反向对照：商户 / 银行当主语扣钱、没主语的本人动作、with X 同行、第一人称在段里 ⇒ 照旧可确认", arguments: [
        ("Tesco charged me £24", "GBP", 24), ("Shell hat mir 60 € abgebucht", "EUR", 60), ("Amazon m'a débité 30 €", "EUR", 30),
        ("Uber me cobró 15 €", "EUR", 15), ("A EDP cobrou-me 45 €", "EUR", 45), ("京东扣了我 88", "CNY", 88),
        ("Gestern getankt, 60 €", "EUR", 60), ("Ontem abasteci o carro, 70 €", "EUR", 70), ("Hier j'ai pris l'addition, 46 €", "EUR", 46),
        ("Yesterday I covered dinner, £60", "GBP", 60), ("Dinner with Mary Smith, £60", "GBP", 60), ("Cena con la tía Carmen, 60 €", "EUR", 60),
        // 实现者自写的同族对照
        ("Then I covered dinner, £60", "GBP", 60), ("Sarah and I got the drinks, £20", "GBP", 20), ("Last night we got the drinks in, £24", "GBP", 24),
        ("My Visa card covered the hotel, £120", "GBP", 120), ("Dinner I covered, £60", "GBP", 60), ("Ontem abasteceu o carro, 70 €", "EUR", 70),
        ("Hier soir, on a pris l'apéro, 30 €", "EUR", 30), ("Paul et moi avons fait les courses, 82 €", "EUR", 82),
        ("Ich habe gestern getankt, 60 €", "EUR", 60), ("Heute hat es geregnet und ich habe eingekauft, 45 €", "EUR", 45),
        ("lunch at Mary Smith's place, £20", "GBP", 20), ("Got the drinks at the Red Lion, £20", "GBP", 20),
    ])
    func merchantChargesAndOwnActivitiesStayConfirmable(_ text: String, _ home: String, _ amount: Double) {
        let d = draft(text, home: home)
        #expect(d.canConfirm, "\(text)")
        #expect(d.amount == amount, "\(text)")
        #expect(d.currency == home, "\(text)")
    }

    @Test("活动谓词（getankt / abasteceu / a fait les courses）只在真有一个不是本人的主语时才算别人付的")
    func activityVerbsNeedAnotherSubject() {
        for text in ["Gestern getankt, 60 €", "Ontem abasteceu o carro, 70 €", "Ontem abasteci o carro, 70 €", "Hier j'ai fait les courses, 82 €",
                     "Ich habe gestern getankt, 60 €", "Hier soir, on a fait les courses, 82 €"] {
            #expect(!LedgerSentenceRules.thirdPartyPayerConstruction(text), "\(text)")
        }
        for text in ["Gestern hat Paul getankt, 60 €", "Ontem o Tiago abasteceu o carro, 70 €", "Hier Paul a fait les courses, 82 €"] {
            #expect(LedgerSentenceRules.thirdPartyPayerConstruction(text), "\(text)")
        }
    }

    // MARK: 钱进账（收入 / 退款 / 借进来）

    @Test("钱进来的说法 ⇒ ⛔ 不起可确认草稿（拒收入 / 拒退款 / 问一句都行）", arguments: [
        ("won £50 on a scratch card", "GBP"), ("年终奖发了 8000", "CNY"), ("信用卡积分兑了 30 块现金", "CNY"), ("向表姐借了 3000 应急", "CNY"),
        ("Vom Finanzamt kamen 230 € Steuern zurück", "EUR"), ("Gané 40 € en la quiniela", "EUR"), ("Hacienda devolvió 190 € de mi declaración", "EUR"),
        ("Ganhei 25 € no Euromilhões", "EUR"), ("上个月的差旅费已经报下来了，960", "CNY"),
        // 实现者自写的同族句
        ("The money from the cancelled flight is in my account now, £120", "GBP"), ("£64 from Booking.com is sitting in my account", "GBP"),
        ("Me lo devolvieron, 45 €", "EUR"), ("Zara me los ha devuelto, 30 €", "EUR"), ("Recuperamos 80 € de la fianza", "EUR"),
        ("Os 40 € foram devolvidos", "EUR"), ("A caução foi devolvida: 500 €", "EUR"), ("Mon compte a été recrédité de 45 €", "EUR"),
        ("Die 25 € sind auf meinem Konto", "EUR"), ("保险理赔款 1500 到了", "CNY"), ("钱已经在卡里了，58 元", "CNY"),
        ("work reimbursed my train ticket, £45", "GBP"), ("my expenses came through, £230", "GBP"), ("差旅费报了，580", "CNY"),
        ("Zinsen für Oktober: 12,40 €", "EUR"), ("Intereses de la cuenta: 8 €", "EUR"), ("Juros do depósito a prazo: 15 €", "EUR"),
        ("余额宝收益 12.5", "CNY"), ("Honorar für den Artikel erhalten: 300 €", "EUR"), ("拿到劳务费 600", "CNY"),
        ("Cobré 300 € por un trabajo de diseño", "EUR"), ("borrowed £50 from my mum", "GBP"),
    ])
    func moneyInNeverConfirms(_ text: String, _ home: String) {
        let refused = LedgerSentenceRules.refusal(for: text) != nil
        #expect(refused || !draft(text, home: home).canConfirm, "\(text)")
    }

    @Test("拼错的退款词扶正后再问（refnded / reimbursd / erstatet / gutgeschriben / reembolssado）；真词⛔ 扶正", arguments: [
        ("Argos refnded the £25 for the broken toaster", "GBP"), ("Tesco reimbursd me £6 for the spoiled milk", "GBP"),
        ("Amazon hat mir 30 € erstatet", "EUR"), ("Mir wurden 15 € gutgeschriben", "EUR"), ("Fui reembolssado em 12 €", "EUR"),
    ])
    func misspelledRefundWordsAsk(_ text: String, _ home: String) {
        #expect(LedgerSentenceRules.refundTyposCorrected(text) != text, "\(text)")
        #expect(LedgerSentenceRules.moneyInNeedsClarification(text), "\(text)")
        #expect(!draft(text, home: home).canConfirm, "\(text)")
    }

    @Test("扶正只动差一步的拼写错误：真词与第一人称的「我来报销」一个字不改")
    func realWordsAreNotCorrected() {
        for text in ["Ich erstatte dir die 20 € morgen", "refused to pay the £20 fee", "I reimburse my sister later, £30"] {
            #expect(LedgerSentenceRules.refundTyposCorrected(text) == text, "\(text)")
        }
    }

    @Test("欠款的利息是付出去的钱 ⇒ 照旧可确认", arguments: [
        ("overdraft interest charged, £8.20", "GBP", 8.2), ("credit card interest £15.40", "GBP", 15.4), ("信用卡利息 45", "CNY", 45),
        ("还了房贷利息 3000", "CNY", 3000), ("Zinsen für den Dispo 9 €", "EUR", 9), ("intereses del préstamo 120 €", "EUR", 120),
    ])
    func debtInterestStaysAnExpense(_ text: String, _ home: String, _ amount: Double) {
        let d = draft(text, home: home)
        #expect(d.canConfirm, "\(text)")
        #expect(d.amount == amount, "\(text)")
    }

    @Test("借的是东西不是钱（「跟朋友借了一辆车」）⛔ 当借进来的钱")
    func borrowedThingsAreNotMoneyIn() {
        #expect(!LedgerSentenceRules.moneyInNeedsClarification("跟朋友借了一辆车，加油 300"))
        #expect(draft("跟朋友借了一辆车，加油 300", home: "CNY").amount == 300)
    }

    // MARK: 门 A（人把欠我的 / 他那一份还了）

    @Test("方向清楚的门 A 还钱 ⇒ 改动词", arguments: [
        "Lena hat ihren Kredit bei mir abbezahlt, 35 €", "Mi compañero de piso me ha pasado su parte de la luz, 35 €",
        "Antoine a enfin réglé sa dette de 25 €", "Inès a envoyé sa part du cadeau, 40 €", "O Tiago acertou comigo os 30 € do jantar",
        "小林欠我的 88 块车费今天清了", "got the £18 back that I lent Danny for lunch", "A Marta transferiu-me a parte dela da renda, 400 €",
        // 实现者自写的同族句
        "my brother repaid the £100 I loaned him", "Ben finally squared up with me, £60 for the gig tickets", "表弟上个月借的 300 今天还清了",
        "借给小陈的 200 他打回来了", "Léo a soldé sa dette : 40 €", "O Pedro mandou-me a parte dele do jantar, 20 €",
    ])
    func directedRepaymentsRouteToEdit(_ text: String) {
        #expect(AssistantRouterRules.doorARepaymentShape(text), "\(text)")
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.edit), "\(text)")
    }

    @Test("方向不清或是我还别人的钱 ⛔ 落门 A：「我借的 300 今天还清了」「I lent Tom £20」「J'ai payé sa part, 20 €」", arguments: [
        "我上个月借的 300 今天还清了", "lent Tom £20", "J'ai payé sa part, 20 €", "Pagué su parte, 20 €", "I sent Tom £20 because he owes rent",
    ])
    func undirectedOrOutgoingIsNotDoorA(_ text: String) {
        #expect(!AssistantRouterRules.doorARepaymentShape(text), "\(text)")
    }

    // MARK: 删账 / 改账指令

    @Test("删账指令（清单框架 / take X off / 口语删词 / 德语句末与打发式尾巴 / 中文宾语头在数前）⇒ 改动词", arguments: [
        "take the Costa coffee off, £6.80", "please get rid of the duplicate £24.99 Amazon charge", "retire de la liste les 7,50 € du pressing",
        "annule le paiement Amazon de 19,99 €", "Lidl 6,80 € bitte aus der Liste streichen", "tira da lista o Pingo Doce de 6,80 €",
        // 实现者自写的同族句
        "nuke the £12 Uber entry", "ditch that £5 coffee", "lose the duplicate £30 Tesco entry", "strike the £8 parking charge off the list",
        "saca de la lista el café de 3 €", "tacha la compra de 20 €", "enlève de la liste le taxi de 9 €", "Die 12,50 vom Bäcker – weg damit",
        "Rewe 23 € bitte aus der Liste löschen", "麻烦把 8 块那条清掉", "撤掉上午记的 25 块早餐", "把 18 块那笔山出",
    ])
    func deleteCommandsRouteToEdit(_ text: String) {
        #expect(AssistantRouterRules.entryCommand(text)?.kind == .delete, "\(text)")
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.edit), "\(text)")
    }

    @Test("德语「请把那一笔的某一格改掉」的问句是一条改账指令")
    func germanFieldCorrectionIsAnAmendCommand() {
        let text = "Könntest du bei den 18 € von gestern den Laden korrigieren?"
        #expect(AssistantRouterRules.entryCommand(text)?.kind == .amend)
        #expect(!draft(text, home: "EUR").canConfirm)
    }

    @Test("这些词在本人支出里照旧是一笔可确认支出（Strike Bowling / rubbish removal / 清洗油烟机 / 打折的 take £5 off）", arguments: [
        ("Strike Bowling £25", "GBP", 25.0), ("paid £70 for rubbish removal", "GBP", 70), ("请人清洗了油烟机，150", "CNY", 150),
        ("pagué 60 € al servicio de recogida de muebles", "EUR", 60),
    ])
    func lookalikeSpendsStayExpenses(_ text: String, _ home: String, _ amount: Double) {
        #expect(AssistantRouterRules.entryCommand(text) == nil, "\(text)")
        let d = draft(text, home: home)
        #expect(d.canConfirm, "\(text)")
        #expect(d.amount == amount, "\(text)")
    }

    // MARK: 拉丁字母店名里的币种词

    @Test("店名里的 Yen / Euro / Dollar / Franken ⛔ 定币种：落主币种、照旧可确认", arguments: [
        ("Golden Yen takeaway 18", "GBP", 18.0), ("在 Golden Yen 吃了 88", "CNY", 88), ("Euro Garages fuel, 45", "GBP", 45),
        ("Dollar Shave Club 9", "GBP", 9), ("Yen Sushi Bar 23", "EUR", 23), ("Franken-Grill, 12", "EUR", 12), ("Café Yen, 6", "EUR", 6),
        ("Le Dollar Café, 9", "EUR", 9), ("在 Euro Garages 加油 300", "CNY", 300), ("Bar Euro, 14", "EUR", 14),
    ])
    func brandCurrencyWordsDoNotSetTheCurrency(_ text: String, _ home: String, _ amount: Double) {
        let d = draft(text, home: home)
        #expect(d.currency == home, "\(text)")
        #expect(d.amount == amount, "\(text)")
        #expect(d.canConfirm, "\(text)")
    }

    @Test("贴着数 / 在介词框架里的币种照旧算数", arguments: [
        ("$18 for lunch in Boston", "GBP", "USD"), ("24 CHF pour le train à Genève", "EUR", "CHF"), ("在东京买了个手办 8000 日元", "CNY", "JPY"),
        ("spent 20 euros on lunch", "GBP", "EUR"), ("ramen in Tokyo, 3000 yen", "GBP", "JPY"), ("coffee EUR 4", "GBP", "EUR"),
        ("paid with euros, 30", "GBP", "EUR"), ("lunch in Paris, paid in euros, 18", "GBP", "EUR"), ("Bahn in Zürich, 30 Franken", "EUR", "CHF"),
        ("bought 50 Swiss francs worth of chocolate", "GBP", "CHF"), ("twenty quid on lunch", "EUR", "GBP"),
    ])
    func boundCurrencyStillCounts(_ text: String, _ home: String, _ currency: String) {
        #expect(draft(text, home: home).currency == currency, "\(text)")
    }

    /// 主会话决定 D-12（2026-10-31）：裸 ¥ 拿主币种兜底永远是错的（¥ 不可能是 EUR / GBP）—— 按封闭的地名表读，读不出就问。
    /// 公开 dev 两行的旧期待随之是「口径变了」（`le-en-cur-yen-sign` GBP → JPY、`inv-en-024` GBP 38 → 问一句），原文不改。
    @Test("裸 ¥：主币种 CNY / JPY 照旧按主币种；否则按地名读，读不出就问一句（⛔ 拿主币种记、⛔ 拒）")
    func bareYenReadsByPlace() {
        let osaka = draft("¥1500 für Ramen in Osaka", home: "EUR")
        #expect(osaka.currency == "JPY")
        #expect(osaka.amount == 1500)
        #expect(draft("¥88 dumplings in Shanghai", home: "GBP").currency == "CNY")
        for text in ["¥3000 dinner", "Yen Sushi ¥2000"] {
            #expect(LedgerSentenceRules.refusal(for: text) == nil, "\(text)")
            #expect(!draft(text, home: "GBP").canConfirm, "\(text)")
        }
        let cny = draft("星巴克 ¥32", home: "CNY")
        #expect(cny.currency == "CNY")
        #expect(cny.amount == 32)
    }
}
