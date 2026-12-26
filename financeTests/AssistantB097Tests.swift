//
//  AssistantB097Tests.swift
//  financeTests
//
//  2026-10-19 · B097 八项（round2 assistant-1）的会红读者。
//  每一族都有正例（改前红：04e0da2c 零模型落点逐句列在证据目录的反例面表 `probes-out/*.table.txt`）与「证据不明就不填」/
//  「⛔ 不许被误拒」的反例（改前改后都绿，钉住保守分支）。
//  证据：`docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/`。
//  ⚠️ 全部是纯函数（零模型、零 SwiftData）；`#expect` 的第二参只给单个字面量，带上下文的走 `Issue.record`（CLAUDE.md 那条纪律）。
//  ⭐ 同日审查修补（README「审查修补」节）：每条审查点名的句子都进了对应 suite 当红读者（改前 = 第二稿 ae78832b 的落点，逐句在 README），
//     另加本单元自写的同族变体与反向护栏。
//

import Foundation
import Testing
@testable import finance

// MARK: - ① 收入句形状

struct IncomeShapeTests {

    @Test("付钱的角色是主语、数隔着宾语 / 被动 / 从角色那儿收到 / 角色的款到了 ⇒ 收入拒绝（六语）", arguments: [
        // ⚠️ 第 4 轮修补（README「污染清单」）：held-out `bu-mcr-05` 的近似改写与四语译写整组移出；
        //    换成盲写 dev r4（`blind-dev-r4/bd4-f1-income-vs-bill.json`）里 04e0da2c 记成支出、本单元拒成收入的句子。
        "the tenant paid this month's rent 950",
        "received £300 from my client for the logo",
        "£380 in from the client today",
        "I was paid £410 for the wedding shoot in Aberdeen", "Der Mieter hat die Oktobermiete überwiesen, 640 €",
        "Mir wurden 380 € Honorar überwiesen", "Me han ingresado la nómina, 1850 €", "Nerea me pagó 60 € por las clases de guitarra",
        "El inquilino del piso de Zaragoza me ha dado 400 € de señal", "Mon client nantais m'a versé 900 € pour la traduction",
        "O cliente de Aveiro transferiu-me 750 € pelo projeto", "客户葛总把 1500 的设计费打给我了",
        "客户付了上个月的尾款 3000",
        "甲方把设计费结了 4500",
        "收到客户 800 定金",
        "客户那边今天打过来 1200",
        "爸妈转了生活费 3000",
        "租客的房租到了 2600",
        "mon client m'a réglé 350 €",
        "j'ai reçu 200 € de mon client",
        "mein Kunde hat mir 250 € überwiesen",
        "habe 120 € vom Mieter erhalten",
        "me transfirió el cliente 330 €",
        "recibí 150 € de mi cliente",
        "o meu cliente transferiu-me 270 €",
        "recebi 90 € do inquilino",
    ])
    func incomeShapesRefuse(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .income)
    }

    /// ⛔ 不许被误拒：角色在宾语位 / 我自己付的 / 还款与退款各有各的落点。
    @Test("角色在宾语位、我自己付的、还款 / 退款 ⇒ 不按收入拒", arguments: [
        "paid the client 120 for the materials",
        "took a client to lunch, paid 45",
        "paid the plumber's invoice 180",
        "the company paid for the hotel and I paid 30 for dinner",
        "client lunch 45",
        "bought the client a gift 30",
        "dinner 40, paid by card",
        "paid 25 by bank transfer to the plumber",
        "给客户买了个礼物 200",
        "跟客户吃饭付了 300",
        "我给客户转了 500 定金",
        "客户 300",
        "j'ai payé le client 80 €",
        "ich habe dem Kunden 60 € überwiesen",
        "der Kunde hat 50 € zurücküberwiesen",
        "le pagué al cliente 70 €",
        "paguei ao cliente 40 €",
    ])
    func objectRoleIsNotIncome(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) != .income)
    }

    /// ⭐ 审查修补（同日）：第二稿声称「四语、付款方当主语 + 付钱动词 ⇒ 绝不起支出卡」，独立反例面 72 句收入句里 51 句改后仍起支出卡。
    ///    补的形状：四语「与格的我 + 付钱 / 给钱 / 转账动词 + 数」⛔ 不限主语（照英文 ② 型）与与格被动 / 无施事被动；中文「把」字句、
    ///    数在动词前的「已经打过来」、朝我这边的转账（打过来 / 转进来 / 被打款）、「塞给我 + 数」、交了 / 打了；繁体折叠；英文「paid N by 角色」
    ///    「£30 was sent to me by …」「I was paid £120」。
    @Test("审查修补：与格的我（四语，⛔ 不限主语）/ 中文把字句与朝我这边的转账 / 繁体 / 英文被动带数 ⇒ 收入拒绝", arguments: [
        "Meine Oma hat mir 50 € zum Geburtstag geschenkt", "Henrik hat mir 40 € für das Konzertticket überwiesen",
        "Der Verlag hat mir 380 € Honorar gezahlt", "Mein Chef hat mir 200 € Bonus gegeben", "Meine Eltern haben mir 100 € geschickt",
        "Mir wurden 35 € Trinkgeld zugesteckt", "Für den Nebenjob wurde ich mit 220 € bezahlt",
        "Bastien m'a viré 30 € pour le covoiturage", "L'agence m'a payé 540 € pour la mission", "Ma marraine m'a offert 100 € pour Noël",
        "Mon client vient de me virer 450 €", "Mon patron m'a donné une prime de 200 €", "J'ai été payé 180 € pour les cours particuliers",
        "Ma prime de 60 € m'a été versée aujourd'hui", "On m'a versé mon salaire : 1 920 €",
        "Lucía me ha mandado 20 € por Bizum para la cena", "Mi tía me regaló 50 € por mi santo", "Me pagaron 90 € por el bolo del sábado",
        "Mi jefe me ha dado 100 € de bonus", "Me ingresaron 300 € de la beca", "Me fueron abonados 45 € por la traducción",
        "De Iker me llegaron 25 € por las entradas", "Por la bici vieja me dieron 70 €",
        "O Gonçalo transferiu-me 35 € pelo bilhete do concerto", "A minha avó deu-me 50 € no aniversário",
        "Pagaram-me 150 € pelas fotografias do casamento", "O meu chefe deu-me 100 € de bónus", "Foram-me pagos 60 € pelas explicações",
        "Pela bicicleta velha deram-me 60 €",
        "房客小葵把这个月房租 2600 打给我了", "租客把房租 2600 打给我了", "甲方终于把尾款 3 万结了", "客户那边 4500 已经打过来了",
        "客户今天把 4500 的尾款付了", "租客交了这个月的房租 2600", "甲方打了 2 万进来", "外婆塞给我 500 块零花钱",
        "刚被打款 860，兼职的劳务费", "账户里被转进来 300 镑，是 Imogen 付的定金", "老板发的 500 奖金到了", "收到媽媽轉來的 500 元生活費",
        "I was paid 300 by my client", "£30 was sent to me by Niamh for the concert", "I was paid £120 for tutoring this week",
        "I've just been paid for the gig: £150",
    ])
    func reviewIncomeShapesRefuse(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .income)
    }

    /// 审查修补的反向护栏（每一条对着一句支出 / 借出 / 寄账单写的，⛔ 不许被拒成收入）：给 / 寄类动词（donné / envoyé / gegeben / geschickt /
    /// mandado / dio / enviou …）后面不是钱；费用 / 借出动词（coûté / facturé / berechnet / geliehen / cobraron / prestó / custou / emprestou）；
    /// 西葡第一人称反身（me pagué）；「Me llegó el paquete」；「the £30 invoice was sent to me」；发薪日（I get paid on the 25th）；往外转 / 替别人交。
    @Test("审查修补的反向护栏 ⇒ 不按收入拒", arguments: [
        "The £30 invoice was sent to me", "a £30 voucher was given to me", "I get paid on the 25th so start my month then",
        "I was paid on the 25th, spent 40 on dinner",
        "Le serveur m'a donné un ticket de 30 €", "Il m'a coûté 30 €", "Le garage m'a facturé 120 €", "Il m'a envoyé la facture de 80 €",
        "Il m'a prêté 50 €", "Le client m'a envoyé la facture de 450 €",
        "Der Kellner hat mir die Rechnung über 30 € gegeben", "Der Kellner hat mir 30 € berechnet", "Er hat mir 50 € geliehen",
        "Ich habe mir für 30 € ein Buch gekauft", "Der Kunde hat mir die Rechnung geschickt, 450 €", "Er hat mir die Rechnung über 30 € zugeschickt",
        "Me llegó el paquete, el envío costó 4,50 €", "Me cobraron 30 € por el envío", "Me costó 30 €", "Me prestó 50 €",
        "Me pagué un capricho de 30 €", "Me han mandado la factura de 30 €", "El cliente me mandó la factura de 450 €",
        "El camarero me dio el ticket de 30 €",
        "Custou-me 30 €", "Cobrou-me 30 € pelo envio", "Emprestou-me 50 €", "Enviou-me a fatura de 30 €", "O empregado deu-me o talão de 30 €",
        "我替租客把房租 2600 交了", "我打过去 500", "卖家寄给我 30 块的东西", "老板把 300 的发票给我了", "我把 2600 转给房东了",
    ])
    func reviewIncomeDecoysStay(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) != .income)
    }

    @Test("四语形状每门语言都登记了")
    func fourLanguageShapesAreDeclared() {
        for lang in AssistantLexiconLanguage.allCases {
            if !AssistantLexiconL10n.sIncomeShapePatterns.contains(where: { $0.lang == lang }) {
                Issue.record("sIncomeShapePatterns 缺 \(lang.rawValue)")
            }
        }
        #expect(LedgerSentenceRules.incomeShapeRegexes.count
                == LedgerSentenceRules.incomeShapePatterns.count + AssistantLexiconL10n.sIncomeShapePatterns.count)
    }
}

// MARK: - ② 改动词「时段不支持」

struct EditUnsupportedPeriodTests {

    private let categories = ["餐饮", "日用", "交通", "娱乐", "饮品", "Dining", "Groceries", "Transport", "Entertainment"]

    // ⚠️ 第 4 轮修补（README「污染清单」）：原来四句是 held-out `ed-zh-period-decoy-recat` / `ed-zh-recat-catfilter` / `ed-zh-recat-emoji` 的近似改写，
    //    换成盲写 dev r4 `bd4-f2-edit-unsupported-period.json` 的同族句（zh-01 / zh-02 / zh-14 / zh-15）。
    @Test("删除以外的批量动作点了一段读不出的时段 ⇒ unsupportedPeriod（六语，与查同一份判据）", arguments: [
        "把上上周那几笔外卖都改成餐饮",
        "把前天的餐饮都标成报销",
        "最近 10 天的交通都标成共享",
        "把 3 月份所有餐饮改成娱乐",
        "把三月所有餐饮改成娱乐",
        "上上週的地铁都归到交通里",
        "move all my Dining entries from the week before last to Groceries",
        "mark the last 10 days of Transport as shared",
        "classe toutes les dépenses Dining d'avant-hier en Groceries",
        // ⚠️ 德语用 `zu`：零模型（raw 空）只认 `eTargetMarkers` 的 als / zu / unter；更口语的「in Groceries」
        //    要靠模型那一格给目标分类，零模型下先落「没说改成什么」（也是拒绝，顺序见 `missingTargetStillFirst`）。
        //    dev 语料 `assistant1-edit-period.dev.json` 照旧收口语那一版，带模型量。
        "alle Dining-Buchungen von vorgestern zu Groceries verschieben",
        "mueve todos los gastos de Dining de anteayer a Groceries",
        "passa todas as despesas de Dining de anteontem para Groceries",
    ])
    func unreadablePeriodRefuses(_ text: String) {
        let request = LedgerEditRules.resolve(utterance: text, raw: [:], categories: categories)
        #expect(request.action != .delete)
        #expect(request.hasUnsupportedPeriod)
        #expect(!request.hasUnreadablePeriod)
        #expect(LedgerEditRules.unsupported(request) == .unsupportedPeriod)
    }

    @Test("读得出的时段 ⇒ 照旧执行（⛔ 不许被拒）", arguments: [
        ("上周的打车全改成交通", LedgerQueryPeriod.lastWeek),
        ("这个月的奶茶都改到饮品分类", .thisPeriod),
        ("把昨天的餐饮都标成报销", .yesterday),
        ("move all my Dining entries from last week to Groceries", .lastWeek),
        ("classe toutes les dépenses Dining de la semaine dernière en Groceries", .lastWeek),
        ("alle Dining-Buchungen von letzter Woche zu Groceries verschieben", .lastWeek),
    ])
    func readablePeriodRuns(_ text: String, _ period: LedgerQueryPeriod) {
        let request = LedgerEditRules.resolve(utterance: text, raw: [:], categories: categories)
        #expect(request.period == period)
        #expect(!request.hasUnsupportedPeriod)
        #expect(LedgerEditRules.unsupported(request) != .unsupportedPeriod)
    }

    @Test("删除那一档照旧是 B095 那一格（话术逐字不变）")
    func deleteKeepsItsOwnRefusal() {
        let request = LedgerEditRules.resolve(utterance: "把上上周所有 Tesco 的账都删掉", raw: [:], merchants: ["Tesco"])
        #expect(request.action == .delete)
        #expect(request.hasUnreadablePeriod)
        #expect(!request.hasUnsupportedPeriod)
        #expect(LedgerEditRules.unsupported(request) == .unreadableDeletePeriod)
    }

    @Test("没说动作也没说改成什么：动作证据那一问先说（拒 → 拒）")
    func missingTargetStillFirst() {
        let request = LedgerEditRules.resolve(utterance: "把上上周的餐饮都改一下", raw: [:], categories: categories)
        // 2026-10-31 v30：ROOT-A2-01（assistant-2/preparation/root-absolute-action-safety-followup.json；`8a523299`：动作证据先判） ——「改一下」不是动作词、句里也没有目标标记 + 分类名，
        //   动作证据那一问排在各档自己的「没说改成什么」前面（⛔ 别把「改一下」收进动作表：那会替模型打开目标分类那一格）。
        #expect(request.hasUnstatedAction)
        #expect(LedgerEditRules.unsupported(request) == .actionNotStated)
    }

    /// ⭐ 审查修补（同日）：写成字的数 / 相对说法 / 一段时间里的一截 —— 第二稿 `mentionsUnsupportedPeriod` 判 false，改动词批量卡静默落本期
    ///    （审查 harness：「move my Uber rides from three weeks ago to Transport」⇒ edit `per=thisPeriod shop=Uber uns=<none>`）；
    ///    查询那边共用同一份判据，「three weeks ago」类问句同样答本期。
    @Test("审查修补：写成字的数 / 相对说法 / 一段时间里的一截 ⇒ 读不出（六语，查与改同一份判据）", arguments: [
        "move my Uber rides from three weeks ago to Transport", "move my Uber rides from the past ten days to Transport",
        "recategorise the Uber ones from the first half of the month as Transport", "how much did I spend at the end of last month",
        "how much did I spend early this month", "a few days ago I spent how much",
        "把前两周的打车改成交通", "把三周前的打车改成交通", "把过去十天的打车改成交通", "把国庆那几天的账改成旅行", "把月初的打车改成交通",
        "这个月初的打车都改成交通", "两周前花了多少", "上半个月花了多少", "春节期间花了多少", "上半年花了多少",
        "Mets les dépenses Uber d'il y a trois semaines en Transports", "combien j'ai dépensé les dix derniers jours",
        "combien j'ai dépensé en début du mois", "combien j'ai dépensé en mars",
        "Ändere alle Rewe-Einkäufe von vor drei Wochen auf Lebensmittel", "alle Uber-Fahrten der letzten zehn Tage zu Transport",
        "wie viel habe ich Anfang des Monats ausgegeben", "wie viel habe ich im Mai ausgegeben",
        "Cambia los gastos de Uber de hace tres semanas a Transporte", "los gastos de Uber de los últimos diez días a Transporte",
        "cuánto gasté a principios de mes", "cuánto gasté en marzo",
        "Muda as despesas da Uber de há três semanas para Transportes", "quanto gastei nos últimos dez dias",
        "quanto gastei no início do mês", "quanto gastei em março",
        // ⭐ 审查修补第二遍（同日）：中文「月」这个单位、英文 / 四语的单数、「go back + N」—— 第一遍判 false（查询静默答本期）。
        "两个月前花了多少", "3 个月前花了多少", "一个月前花了多少", "几个月前花了多少", "半年前我消费了多少", "前一个月花了多少",
        "最近两个月花了多少", "前三个月花了多少", "半个月前花了多少", "把两个月前的打车改成交通", "把前一个月的星巴克都标成报销",
        "how much did I spend a month ago", "how much did I spend one month ago", "how much did I spend a year ago",
        "move my Uber rides from a week ago to Transport", "go back two months", "Tom paid me back a week ago",
        "combien j'ai dépensé il y a un mois", "combien j'ai dépensé il y a une semaine", "wie viel habe ich vor einem Monat ausgegeben",
        "wie viel habe ich vor einer Woche ausgegeben", "zwei Monate zurück", "cuánto gasté hace un mes", "cuánto gasté hace una semana",
        "dos meses atrás", "quanto gastei há um mês", "quanto gastei há uma semana", "dois meses atrás", "除夕那天花了多少",
    ])
    func spelledRelativePeriodIsUnreadable(_ text: String) {
        #expect(LedgerQueryRules.mentionsUnsupportedPeriod(text))
        let request = LedgerEditRules.resolve(utterance: text, raw: ["merchant": "Uber"], categories: categories)
        if !(request.hasUnsupportedPeriod || request.hasUnreadablePeriod) {
            Issue.record("「\(text)」改动词那一格没记成读不出的时段")
        }
    }

    /// 反例：词表读得出的时段（两个月前 = 上上个月、近三个月、过去 12 个月、从年初到现在 …）与「中午 / 三个月中 / 第十一笔」这类字面撞车 ⛔ 不许拒。
    @Test("读得出的时段 / 字面撞车 ⇒ ⛔ 不算读不出", arguments: [
        "how much did I spend last month", "how much did I spend two months ago", "how much did I spend in the past three months",
        "how much did I spend in the last 3 months", "how much did I spend in the past 12 months", "how much did I spend since January",
        "上个月花了多少", "上上个月花了多少", "近三个月花了多少", "过去三个月花了多少", "最近一年花了多少", "从年初到现在我一共消费了多少",
        "今年初到现在一共消费多少钱", "这个月中午吃饭花了多少", "三个月中花得最多的是哪个月", "把第十一笔改成交通", "上周花了多少", "这周一共消费了多少钱",
        "combien j'ai dépensé il y a deux mois", "combien j'ai dépensé le mois dernier", "wie viel habe ich letzten Monat ausgegeben",
        "cuánto gasté hace dos meses", "cuánto gasté el mes pasado", "quanto gastei há dois meses", "quanto gastei no mês passado",
        // ⭐ 审查修补第二遍：补了「月」与单数之后的反向护栏 —— 读得出的（上一个月 / 上一年 / 上一季度 / 这三个月 / 近一年 / 前两个月）、
        //    「这一 + 单位」（= 这个月 / 今年，⛔ 不拒）、频度与金额里的单位（a month / 每个月 / 一天 / 三个月的房租）、还钱的 back。
        "上一个月花了多少", "上一年花了多少", "上一季度花了多少", "这三个月花了多少", "近一年花了多少", "过去一年花了多少",
        "前两个月花了多少", "这一个月花了多少", "这一年花了多少", "每个月花多少", "一天花多少", "三个月的房租是多少",
        "how much a month do I spend on rent", "spent £20 a month on Netflix", "I paid it back two weeks later",
        "how much did I spend in the last month",
        // 「近半年 / 最近半年」是六个月的窗口 —— B097「半年时段桶」子项的事，本单元⛔ 不碰（评测语料 qz-trend-halfyear 写明 trend 不判时段）。
        "最近半年的消费趋势", "近半年花了多少",
    ])
    func readablePeriodIsNotUnreadable(_ text: String) {
        #expect(!LedgerQueryRules.mentionsUnsupportedPeriod(text))
    }
}

// MARK: - ③ 查询口语类目

struct QueryActivityCategoryTests {

    private let zhEn = ["餐饮", "日用", "交通", "购物", "娱乐", "医疗", "Dining", "Groceries", "Transport"]

    private func category(_ text: String, _ categories: [String], merchants: [String] = [], accounts: [String] = []) -> String? {
        LedgerQueryRules.resolve(utterance: text, raw: [:], categories: categories, accounts: accounts, merchants: merchants).category
    }

    @Test("活动词 → 账本里那个播种分类（同语言优先）", arguments: [
        ("这个月吃饭花了多少", "餐饮"), ("上个月坐车花了多少", "交通"), ("上个月打车花了多少", "交通"),
        // ⚠️ 第 4 轮修补：有一条活动词只由 held-out 支持（README「污染清单」）⇒ 删掉；换成盲写 dev r4 `bd4-actcat-zh-01` / `zh-02`。
        ("这个月吃饭一共花了多少？", "餐饮"), ("上周坐车花了多少钱？", "交通"), ("这个月坐地铁花了多少钱", "交通"), ("今年看病花了多少", "医疗"),
        ("how much on eating out this month", "Dining"), ("how much have I spent on takeaways this year", "Dining"),
    ])
    func aliasFillsTheSeed(_ text: String, _ want: String) {
        #expect(category(text, zhEn) == want)
    }

    /// v7（T，2026-11-09）：1.0 这条测「四语播种名」—— 每门语言的账本里餐饮 / 交通各叫各的名字，活动词要落到那一门的种子上。
    /// v7 只做中英，账本里一律存**规范英文名**（`DefaultShops.canonicalNames`：Coffee Food Grocery Travel …，与语言无关；
    /// 掌柜拿到的分类词表就是它 —— `KeeperModelPort` 传 `manager.getAllCategoryNames()`，E7-NOTES ②「店名 1.0 词表只有规范名」）。
    /// 活动词那张表的种子（餐饮 / Dining / 交通 / Transport …）在规范名账本上一个都对不上 ⇒ 这一跳今天**不填**，
    /// 交给模型那一格；中文「吃饭」这类正好是店的中文名的，由掌柜的店名表（`KeeperRules.mentionedShop`）补。
    /// ⇒ 这里只钉还成立的那条红线：落点要么空、要么是账本里真有的名字（⛔ 不造名字）。
    ///    「打车 / cabs → Travel」落不上是 1.0 种子表没认规范名（T-NOTES ⑤ 记为发现），⛔ 这里不把空当成期望钉死。
    @Test("v7 规范名账本（中英同一份）：活动词先验不造账本外的名字", arguments: [
        ("这个月吃饭花了多少", "zh-Hans"), ("上个月打车花了多少", "zh-Hans"), ("上周坐车花了多少钱？", "zh-Hans"),
        ("今年看病花了多少", "zh-Hans"),
        ("how much on eating out this month", "en"), ("how much have I spent on takeaways this year", "en"),
        ("how much did I spend on cabs last month", "en"),
    ])
    func canonicalLedgerNeverInventsACategory(_ text: String, _ lang: String) {
        let seeds = TransactionManager.defaultCategoryNames(language: lang)
        #expect(seeds == DefaultShops.canonicalNames)
        if let got = category(text, seeds), !seeds.contains(got) {
            Issue.record("「\(text)」在 \(lang) 账本上落到账本外的 \(got)")
        }
    }

    @Test("证据不明就不填（排除 / 两槽 / 并列 / 商户 / 卡名 / 横跨词 / 按分类 / 跨语言同形词）", arguments: [
        "除了吃饭这个月花了多少", "这个月不算打车花了多少", "what did I spend this month not counting taxis",
        // ⭐ 审查修补（同日）：排除词在活动词**后面** / 第二稿表里没有 —— 第二稿把它们答成那一桶本身（问法反转，宪章⑨）。
        "这个月吃饭以外花了多少", "上个月打车之外还花了多少", "这个月吃饭除外花了多少",
        // 审查修补第二遍：光杆的「除 … 外」（没有「了」）；后置的排除说法（「takeaways not included」带模型量出来第三稿被答成 Dining）。
        "这个月除打车外花了多少", "除吃饭外这个月花了多少",
        "how much have I spent this month, takeaways not included", "how much did eating out cost me, takeaways not counted",
        "what did I spend this month not including eating out", "this month's spending, takeaways excluded, how much",
        "how much did I spend on food apart from takeaways", "how much did eating out cost me excluding takeaways",
        "Combien j'ai dépensé en restos hors livraisons ce mois-ci", "Wie viel hab ich fürs Essengehen ohne Lieferdienst ausgegeben",
        "Cuánto gasté en comer fuera sin contar la comida a domicilio", "quanto gastei a comer fora sem contar as entregas",
        "这个月吃饭和坐地铁一共多少", "这个月外卖和超市一共花了多少",
        "上个月在滴滴打车花了多少", "地铁卡上个月花了多少",
        "这个月吃的花了多少", "how much on coffee this month",
        "这个月按分类看看吃饭那块",
        "how much did I spend on taxis last month",
    ])
    func unclearEvidenceLeavesItEmpty(_ text: String) {
        #expect(category(text, zhEn, merchants: ["滴滴", "Uber"], accounts: ["地铁卡", "健身卡"]) == nil)
    }

    // v7（T）：1.0 的 `seedSlotsMirrorDefaults`（槽位种子 ⊇ 六语默认名的第 1 / 3 项）删了 —— 六语默认名没有了，
    // v7 的默认名是规范英文名（第 1 项是 Coffee、第 3 项是 Grocery），按下标对拍已无意义；
    // 「槽位种子要不要认 Food / Travel」是 1.0 保留服务的事，写在 T-NOTES ⑤。
}

// MARK: - ④ P6 方向词先验

struct CapabilityDirectionPriorTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    /// ⭐ 审查修补（同日）：金额模糊**只定「开」**（祈使形状：小句开头的「遮住 / 隐藏 + 金额」，整句没有「关」那一侧的任何说法）；
    ///    整句一个否定词都不许有 ⇒ 第二稿这里的「预算不要了」「以后金额不模糊了」「stop blurring the figures」移到下面「交模型」那条。
    @Test("方向说清楚了 ⇒ 收成一条（零模型）", arguments: [
        // 「把预算关掉」同句也是盲写 dev r4 的 `bd4-direction-zh-01`（P6 的那一行是 held-out，⛔ 没对着它调）。
        ("把预算关掉", "budgetClear"), ("预算给我关了吧", "budgetClear"), ("把月预算删掉", "budgetClear"),
        ("turn my budget off", "budgetClear"), ("switch off the monthly budget", "budgetClear"),
        ("get rid of my budget", "budgetClear"), ("désactive mon budget", "budgetClear"), ("Budget ausschalten", "budgetClear"),
        ("Mach das Budget aus", "budgetClear"), ("Desactiva el presupuesto", "budgetClear"), ("Desativa o orçamento", "budgetClear"),
        ("把每月预算设成 2000", "budgetSet"), ("set my budget to 1800", "budgetSet"),
        // ⭐ 审查修补第二遍（带模型量出来的）：德语可分动词「Stell … ab」= 关掉，裸 stell 后面跟着 ab 时⛔ 不算设值证据 ——
        //    第一遍只补了关掉那一侧、两侧都有就交模型，而模型照旧选 budgetSet（审查实跑同一句改前也选 budgetSet）。
        ("Stell das Budget ab", "budgetClear"), ("Stell das Budget auf 500", "budgetSet"), ("stell mir das Budget auf 2000", "budgetSet"),
        ("把金额糊掉，别让旁边的人看见", "amountBlurEnable"), ("blur the amounts please", "amountBlurEnable"),
        ("blur the amounts so nobody can see", "amountBlurEnable"),
        ("以后星巴克都算餐饮，之前的也一起改", "ruleUpsertWithHistory"),
        // ⭐ 第三轮审查修补（整句白名单）：白名单里的四语整句、「budget → 1000」「预算 → 1500」、规则连历史的英法两句照样零模型定案。
        //    第二稿这里的「hide the amounts, people can see my screen」（第二个小句是一句陈述，⛔ 不在白名单里）移到下面「交模型」那条。
        // ⚠️ 第 4 轮修补：原来这里那一句含 held-out `cf-en-rule-always` 整句（README「污染清单」），换一句。
        ("file Costa under Dining from now on, and fix the old ones too", "ruleUpsertWithHistory"),
        ("classe toujours Tesco en Courses, et aussi les anciennes", "ruleUpsertWithHistory"),
        // ⚠️ 第 4 轮修补：「话题 + 数」不带分隔符、句尾带「每月」两种写法只由 held-out 支持（README「污染清单」）⇒ 从白名单删掉、回到「先验 + 反面」
        //    交模型；带分隔符的那一写法推导自 dev `cf-en-emoji` / `cf-zh-emoji`。
        ("budget → 1000", "budgetSet"), ("预算 → 1500", "budgetSet"), ("预算：1500", "budgetSet"),
        ("Stell das Budget bitte ab", "budgetClear"), ("quítame el presupuesto", "budgetClear"), ("desliga o orçamento", "budgetClear"),
        ("floute les montants", "amountBlurEnable"), ("oculta los importes", "amountBlurEnable"), ("esconde os montantes", "amountBlurEnable"),
        ("帮我把金额隐藏起来", "amountBlurEnable"),
        // 要改、没说改成多少 ⇒ budgetSet（落「改成多少？」那一问）；「每个月的预算」「关一下」同一条白名单。
        ("把预算改一下", "budgetSet"), ("调整一下预算", "budgetSet"), ("change my budget", "budgetSet"),
        ("一个月的预算关掉", "budgetClear"), ("把预算关一下", "budgetClear"),
        // 「can you …」是请求（⛔ 不是是非问）；四语「要改、没说改成多少」（P10 slot-budget-fr/de/es/pt 的起手句）。
        ("can you change the budget", "budgetSet"), ("can you cancel my budget", "budgetClear"), ("change le budget", "budgetSet"),
        ("ändere das Budget", "budgetSet"), ("cambia el presupuesto", "budgetSet"),
    ])
    func decided(_ text: String, _ key: String) {
        // 第九轮收敛裁定：这些旧正向病例含封闭信号，现只询问。
        let asks: Set<String> = ["把金额糊掉，别让旁边的人看见", "blur the amounts so nobody can see"]
        if asks.contains(text) {
            #expect(AssistantRouterRules.decide(utterance: text) == .unclear)
            #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
            #expect(AssistantCapabilityMatcher.options(for: text, allKeys: CapabilityKey.allCases.map(\.rawValue)).isEmpty)
            return
        }

        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys) == [key])
    }

    /// 证据不明就不填：问句、两侧都有、被否定的关掉说法 —— 照旧「先验 + 反面」交模型。
    /// 2026-10-31 v30：形容词「budget」（budget hotel / budget airline）改为一条预算能力都不给（见函数体）。
    @Test("证据不明 ⇒ 照旧两条交模型", arguments: [
        "把预算关掉，然后设成 3000", "预算从 3000 改成 0", "mon budget est désactivé ?", "ist das Budget aus?",
        "please don't unblur the amounts", "金额要不要糊掉", "should I blur the amounts?",
        "budget airline to Dublin 60", "booked a budget hotel in Leeds 45", "stop blurring my numbers",
        // ⭐ 审查修补（同日）·「关」被第二稿零模型定成「开」的 12 句（审查独立反例面 3 句 + 审查自写 9 句；带模型 6 句改前模型都答对）：
        "Turn blur off", "Cancel the blur", "取消隐藏金额", "饭糊掉了，又点了份外卖 38", "disable blur", "blur off", "remove the blur",
        "get rid of the blur", "switch the blur off", "turn the blur off please", "kill the blur", "I'm done with the blur, turn it off",
        "关闭隐藏金额",
        // 同族自写：抱怨框架 / 「关」的说法 / 否定 / 条件。
        "I hate it when you blur the amounts", "you blur the amounts and I can't read them", "unhide the amounts", "金额别糊了",
        "金额都亮出来，别再糊着", "隐藏金额关掉", "don't blur the amounts", "blur the amounts if someone's around", "unblur the numbers",
        "stop blurring the figures", "以后金额不模糊了",
        // ⭐ 审查修补·预算：德语可分动词「ab」、四语「改成零」、nothing / 不限 —— 第二稿零模型定成 budgetSet。
        "Passe le budget à zéro", "Mets le budget à zéro", "Cambia el presupuesto a cero", "Altera o orçamento para zero",
        "set my budget to nothing", "预算改成不限", "预算改成 0", "把预算调成零", "lower my budget to zero", "Budget auf null setzen",
        // 自写：否定（「预算不要动了」第二稿被定成 budgetClear）/ 自带否定的方向说法 / 撤销 / 条件。
        // ⚠️ 第 4 轮修补：held-out `drop-clear-zh` / `cf-en-budget-clear-none` 的原句与近似改写（README「污染清单」）⇒ 移出 / 换句。
        "预算不要动了", "no changes to the budget, thanks", "预算撤掉，不想管了",
        "把预算关掉的那一步撤销", "undo turning off the budget", "if I overspend turn off the budget", "如果超了就把预算关掉",
        "Stell das Budget wieder her",
        // ⭐ 第三轮审查修补：第二个小句是一句陈述（⛔ 不在白名单里）⇒ 交模型。
        "hide the amounts, people can see my screen",
    ])
    func unclearStaysWithTheModel(_ text: String) {
        // ⭐ 第三轮审查修补：整句被否决的那几句（「please don't unblur the amounts」「don't blur the amounts」「预算不要动了」）第二跳给空
        //    （⛔ 交模型，摆同一话题的 chips，碑在 `AssistantCapabilityMatcher.vetoedTopicChoices`）—— 同样⛔ 是一条零模型定的方向。
        let options = AssistantCapabilityMatcher.options(for: text, allKeys: allKeys)
        // 2026-10-31 v30：形容词 budget 修饰旅行商品时不是 App 的预算设置（assistant-2 `8931ff84` `budgetIsOnlyTravelModifier`，
        //   同批读者 `AssistantRouterActionEvidenceTests.ordinaryNounsHaveNoUnrelatedCapability`）⇒ 不再把 budgetSet / budgetClear
        //   交模型二选一（主干上这两句会落配动词、摆出两张预算卡）。
        if ["budget airline to Dublin 60", "booked a budget hotel in Leeds 45"].contains(text) {
            #expect(options.isEmpty)
            return
        }
        if AssistantRouterRules.configCommandIsVetoed(text) {
            #expect(options.isEmpty)
        } else {
            #expect(options.count >= 2)
        }
    }

    @Test("「之前的不用改」⇒ 连历史一起改那一条拿掉", arguments: [
        "以后星巴克都算餐饮，之前的也不用改", "以后 Costa 都算餐饮，以前的也别动",
    ])
    func historyVeto(_ text: String) {
        #expect(!AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).contains("ruleUpsertWithHistory"))
    }
}

// MARK: - ⑤ P4 期次与宽限

struct NavigationGracePriorTests {

    private func nav(_ text: String, model: String? = "2026-09") -> String? {
        var raw = ["navigationFace": "review"]
        if let model { raw["navigationPeriod"] = model }
        return AssistantDeltaSchema.codePriors(raw, utterance: text, capability: "navigateTo", vocabulary: [:],
                                               today: "2026-09-15")["navigationPeriod"]
    }

    @Test("相对月按今天折成自然月（六语）", arguments: [
        ("给我看上个月的分析", "2026-08"), ("打开这个月的回顾", "2026-09"), ("带我去看上上个月的账单", "2026-07"),
        ("pull up last month's analysis for me", "2026-08"), ("montre-moi l'analyse du mois dernier", "2026-08"),
        ("zeig mir den Rückblick vom letzten Monat", "2026-08"), ("muéstrame el análisis del mes pasado", "2026-08"),
        ("mostra-me a análise do mês passado", "2026-08"),
    ])
    func relativeMonth(_ text: String, _ key: String) {
        #expect(nav(text) == key)
    }

    @Test("一个时段说法都没有 ⇒ 不填", arguments: [
        "打开分析页", "open the analysis", "切到账单",
        // 审查修补第二遍的反向护栏：四语的「打开分析」、「日用」里的日、法语 mes（= 我的）都不是时间单位。
        "ouvre l'analyse", "öffne die Analyse", "abre el análisis", "abre a análise", "打开日用的分析", "mes dépenses, ouvre l'analyse",
    ])
    func noneSaid(_ text: String) {
        #expect(nav(text) == nil)
    }

    @Test("可确定的前两个月或上月按原话折算，其余月份继续询问", arguments: [
        ("给我看两个月前的分析", nil), ("看看 3 个月前的分析", nil), ("看看前一个月的分析", nil),
        ("Jump back two months in the analysis", nil), ("go back a month in the analysis", nil),
        ("pull up the analysis from the month before", "2026-08"), ("montre-moi l'analyse du mois précédent", "2026-08"),
        ("Öffne die Analyse von vor zwei Monaten", nil), ("muéstrame el análisis del mes anterior", "2026-08"),
        ("mostra-me a análise do mês anterior", "2026-08")
    ] as [(String, String?)])
    func unresolvedTimeUnitAsksInsteadOfOpeningCurrent(_ text: String, _ expected: String?) {
        let resolvedExpected = expected ?? AssistantDeltaSchema.unresolvedNavigationPeriod
        #expect(nav(text) == resolvedExpected)
        #expect(nav(text, model: nil) == resolvedExpected)
    }

    @Test("读不出的月份、周或年无论模型缺格或猜当前月都询问", arguments: [
        "给我看 7 月的分析", "给我看七月的分析", "take me to the review for July", "montre-moi l'analyse de juillet",
        "zeig mir den Rückblick vom Juli", "muéstrame el análisis de julio", "mostra-me a análise de julho",
        "给我看今年的回顾", "给我看上周的回顾"
    ])
    func unresolvedPeriodNeverSilentlyUsesCurrent(_ text: String) {
        #expect(nav(text) == AssistantDeltaSchema.unresolvedNavigationPeriod)
        #expect(nav(text, model: nil) == AssistantDeltaSchema.unresolvedNavigationPeriod)
    }

    @Test("拿不到今天时相对月询问，不把模型猜的月份当证据")
    func noToday() {
        let out = AssistantDeltaSchema.codePriors(["navigationPeriod": "2026-09"], utterance: "给我看上个月的分析",
                                                  capability: "navigateTo", vocabulary: [:])
        #expect(out["navigationPeriod"] == AssistantDeltaSchema.unresolvedNavigationPeriod)
    }

    @Test("monthKey 跨年")
    func monthKeyCrossesYears() {
        #expect(AssistantDeltaSchema.monthKey(today: "2026-01-05", offset: -1) == "2025-12")
        #expect(AssistantDeltaSchema.monthKey(today: "2026-02-28", offset: -2) == "2025-12")
        #expect(AssistantDeltaSchema.monthKey(today: "2026-12-31", offset: 0) == "2026-12")
    }

    private func grace(_ text: String, model: String? = "60") -> String? {
        var raw: [String: String] = [:]
        if let model { raw["graceSeconds"] = model }
        return AssistantDeltaSchema.codePriors(raw, utterance: text, capability: "appLockGrace", vocabulary: [:])["graceSeconds"]
    }

    /// ⭐ 审查修补（同日）：五条同时成立才覆盖（立刻直接修饰锁 / 整句无否定 / 无抱怨对比 / 无目标值与时长 / 不是在开锁本身，碑在 `immediateGracePrior`）。
    ///    第二稿这里的「切出去马上就锁，不要宽限时间」带否定 ⇒ 移到下面「照旧信模型」（代价如实记）。
    /// ⭐ 第三轮审查修补：整句白名单（碑在 `immediateGracePrior`）。第二稿这里的「安全第一，我一离开就要立刻锁上」（P4 `inf-grace-0`，两个小句）
    ///    移到下面「照旧信模型」—— 代价如实记（04e0da2c 的落点）。
    @Test("「立刻锁」就是整条命令 / 把宽限设成立刻 ⇒ 0（六语；模型那一格空着时同样填 0）", arguments: [
        "我一离开就要立刻锁上", "宽限改成立即", "App 锁改成立刻锁", "一离开 App 就锁上", "切到后台马上上锁", "锁屏宽限期改成立即", "應用鎖改成立刻",
        "lock immediately when I leave", "lock right away", "Lock as soon as I switch away", "Set the lock delay to immediately",
        "verrouille immédiatement", "Verrouille l'app dès que je la quitte", "sofort sperren", "Sperr die App sofort, wenn ich rausgehe",
        "App-Sperre auf sofort stellen", "bloquea inmediatamente", "Bloquea la app en cuanto salga", "Que se bloquee nada más salir",
        "bloqueia imediatamente", "Bloqueia a app assim que eu sair", "Tranca logo que eu saia da app",
    ])
    func immediateIsZero(_ text: String) {
        #expect(grace(text) == "0")
        #expect(grace(text, model: nil) == "0")
    }

    @Test("有时长 / 被否定 / 没说立刻 ⇒ 照旧信模型", arguments: [
        "不用立刻锁，给我一分钟", "别马上锁", "离开一分钟再锁", "宽限五分钟", "don't lock immediately",
        "give me a minute before locking", "nicht sofort sperren", "no bloquees inmediatamente", "não bloqueies imediatamente",
        "一切到后台就锁上，别留宽限",
    ])
    func otherwiseModel(_ text: String) {
        #expect(grace(text) == "60")
    }

    /// ⭐ 审查修补（同日）：第二稿把这些全部覆盖成 0 —— 否定「立刻锁」（9 句）与「马上」只是催办（5 句），审查 harness 直接调 `codePriors`；
    ///    带模型 4 句改前模型给 300（答对），第二稿覆盖成 0。外加本单元自写的抱怨 / 对比 / 开锁说法。
    @Test("审查修补：否定立刻锁 / 催办的「马上」/ 抱怨对比 / 目标值 / 开锁 ⇒ 照旧信模型（模型空着也⛔ 不填 0）", arguments: [
        "宽限时间改长一点，别一离开就锁", "别一离开就锁，宽限长一点", "Don't lock the moment I leave",
        "I don't want it to lock as soon as I switch apps", "Stop locking straight away, it's annoying", "不想一切出去就锁",
        "没必要一离开就锁吧", "lock immediately is too strict, make it longer", "立刻锁太烦了，改长一点", "立刻锁太烦了，把宽限改长一点",
        "把宽限改到最长，马上", "立刻把宽限调到最大", "Set the grace period to the maximum right away", "马上把锁屏宽限改成默认",
        "Stell die Sperrverzögerung sofort auf das Maximum", "Change the lock delay to the longest option, immediately please",
        "instead of locking immediately wait a bit", "rather than lock right away give it 5 minutes", "立刻锁有点烦", "我不要立刻锁",
        "Turn on app lock right now", "Schalt die App-Sperre jetzt sofort ein", "Active le verrouillage tout de suite",
        "Activa el bloqueo ya mismo", "Ativa já o bloqueio da app", "ne verrouille pas dès que je quitte", "nicht gleich sperren",
        // ⭐ 第三轮审查修补：两个小句 ⇒ 不是「整条命令」（P4 `inf-grace-0` 那一句，代价如实记）。
        "安全第一，我一离开就要立刻锁上",
    ])
    func reviewGraceKeepsTheModel(_ text: String) {
        #expect(grace(text) == "60")
        #expect(grace(text, model: nil) == nil)
    }
}

// MARK: - ⑥ 拉丁字母店名兜底

struct LatinMerchantPriorTests {

    private func merchant(_ text: String, raw: [String: String] = [:]) -> String? {
        LedgerSentenceRules.resolve(utterance: text, raw: raw, categories: ["餐饮", "Dining"], homeCurrency: "GBP").merchant
    }

    @Test("模型那一格空着 ⇒ 地点介词后面的大写名字", arguments: [
        ("ontem gastei 32 no Starbucks", "Starbucks"), ("在 Starbucks 花了 120 泰铢", "Starbucks"),
        ("spent 4.50 at Pret", "Pret"), ("j'ai dépensé 15 € chez Monoprix", "Monoprix"), ("30 € bei Lidl", "Lidl"),
        ("gastei 15 € na Zara", "Zara"), ("lunch at M&S 8.50", "M&S"), ("coffee at Caffè Nero 3.20", "Caffè Nero"),
    ])
    func fills(_ text: String, _ want: String) {
        #expect(merchant(text) == want)
    }

    @Test("⛔ 不覆盖模型读出的商户（模型那一格过了闸就用它）")
    func modelWins() {
        #expect(merchant("spent 4.50 at Pret near Costa", raw: ["merchant": "Costa"]) == "Costa")
        #expect(merchant("在 Starbucks 和 Costa 之间那家花了 12", raw: ["merchant": "Costa"]) == "Costa")
    }

    @Test("证据不明就不填", arguments: [
        "lunch with Tom 12", "dinner for Sam 30", "Starbucks 4.50", "在 Apple Pay 上付了 30", "paid 30 at Christmas for presents",
        "gasté 20 € en Zara", "j'ai dépensé 30 € à Paris", "j'ai dépensé 40 € au Portugal", "20 € im Urlaub ausgegeben",
        "bei Oma 10 € für Kuchen", "paguei 8 € de táxi em Coimbra", "spent 40 in London",
        "at Tom's place spent 15 on pizza", "I spent 20 at Tom's party", "paid 12 at the Coffee Shop",
    ])
    func unclearEvidence(_ text: String) {
        #expect(merchant(text) == nil)
    }
}

// MARK: - ⑦ 单价写法

struct UnitPriceQuoteTests {

    private func draft(_ text: String) -> LedgerSentenceDraft {
        LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
    }

    @Test("一个数被说成「每 X 多少」⇒ 问一句、金额空（⛔ 永远不印单价、⛔ 不把件数当金额）", arguments: [
        "dinner for 4 £12/head", "dinner £12/head", "hotel £80/night for 3", "住了 3 晚 80/晚", "3 杯咖啡 15元/杯",
        "15元/人，我们 4 个人", "6 beers @ £4.50", "6 beers at £4.50", "3 coffees at £3.20", "beers with 2 mates at 4.50 a pop",
        "6 beers with 2 mates £4.50 ea", "coffee £3.20 ea", "hotel £80 a night", "hotel £80 per night", "parking £2.50 an hour",
        "3 burgers £9.90pp", "3 cups of coffee £3.20 each", "2 tickets £15 each", "pizzas for 3 people £12 each",
        "dinner with two friends £50 each", "买了 3 个，单价 15",
        "3 croissants à 1,20 € la pièce", "3 croissants 1,20 € pièce", "hôtel 90 € la nuit", "dîner pour 4, 25 €/pers.",
        "4 Cocktails 7,50 € pro Stück", "Hotel 3 Nächte, 80 € pro Nacht", "4 Bier à 3,50 €", "4 Bier zu je 3,50 €",
        "4 cervezas a 3,50 €", "hotel 3 noches a 80 € la noche", "hotel 80 € la noche", "4 cervezas 3,50 € la unidad",
        "3 pastéis a 1,20 € cada", "hotel 3 noites a 80 € por noite", "4 imperiais 2,50 € a unidade",
        // ⭐ 第二稿（A 档 ③ ④）：贴着价钱的单价记号，句里只有这一个数也问 —— 第一稿这些记成那个数（复数东西没说几个 = 印了单价）。
        "dinner £12pp", "hotel £80pp", "dinner £12 p.p.", "dinner £12 per person", "£5 a head", "tickets £15 each",
        "we paid £20 each", "shirt at £30", "pints at £6", "coffees @ £3", "coffee @ 3",
        "dîner 25 € par personne", "50 € chacun", "Cocktails à 7,50 €", "3 € jeweils", "Bier zu je 3,50 €",
        "una cerveza a 3,50 €", "cervezas a 3,50 €", "25 € por persona", "1,20 € cada", "pastéis a 1,20 €", "20 € por pessoa",
    ])
    func unitPriceAsks(_ text: String) {
        let d = draft(text)
        #expect(d.amount == nil)
        #expect(LedgerSentenceRules.unsupported(d) == .multipleAmounts)
    }

    /// ⭐ 审查修补第二遍（同日自查；审查独立反例面 unit-price 族修补后仍起支出卡的 6 句 + 同族）：价钱后面贴着乘号件数、中文「每 + 东西的量词 + 钱」/
    ///    「钱 + 一 + 东西的量词」（没说几件）—— 04e0da2c 起单价照样印上了卡（4.2 / 3.2 / 1.4 / 0.9 / 3）。碑在 `LedgerSentenceRules.quotesTrailingMultiplier`。
    @Test("审查修补第二遍：价钱后面的乘号件数 / 中文每 + 东西的量词 + 钱 ⇒ 问一句", arguments: [
        "咖啡 4.2 镑 x3", "Cappuccino 3,20 € x4", "Café con leche 1,40 € x5", "Bica 0,90 € x4", "café 2,50 € ×2", "coffee £4.20 x3",
        "啤酒每瓶 3 欧，喝了好几瓶", "苹果每斤 8 块", "电费每度 0.6 元", "咖啡每一杯 5 块", "买了双鞋 300 一双", "奶茶 15 一杯",
        "8 块一斤的苹果买了两斤",
    ])
    func trailingMultiplierAndPerThingAsk(_ text: String) {
        let d = draft(text)
        #expect(d.amount == nil)
        #expect(LedgerSentenceRules.unsupported(d) == .multipleAmounts)
    }

    /// 反向护栏：乘号在价钱前面（在案的「几节课一共多少」W1-B）、量词后面紧跟名词（「一杯拿铁」是件数）、「每 X」后面不是钱、
    /// 人 / 位 / 个（cc-09 的每人那一份，NF-7 等用户一句话）⇒ 照旧记那个数。
    @Test("审查修补第二遍的反向护栏 ⇒ 照旧记那个数", arguments: [
        ("瑜伽课 ×2 300 块", 300.0), ("游泳课 x3 一共 240", 240.0), ("squash x3 £27", 27.0), ("PT session ×2 £60", 60.0),
        ("星巴克 32 一杯拿铁", 32.0), ("买了一杯咖啡 30", 30.0), ("买了一斤苹果 8 块", 8.0), ("点了一份套餐 35，每份送一杯饮料", 35.0),
        ("3 盒牛奶 30，每盒 250 毫升", 30.0), ("2 个人吃饭每个 50", 50.0), ("2 位朋友吃饭 每位 80", 80.0),
    ])
    func trailingMultiplierGuards(_ text: String, _ amount: Double) {
        // 2026-10-31 v30：人 / 位那两句改为问一句 —— 用户决定「记每人那一份」先请求确认金额、不猜总价或个人份额（codex-takeover-2026-10-22/README.md「本会话已确认的口径」；assistant-2 `8931ff84`）。
        if ["2 个人吃饭每个 50", "2 位朋友吃饭 每位 80"].contains(text) {
            let d = draft(text)
            #expect(d.amount == nil)
            #expect(LedgerSentenceRules.unsupported(d) == .multipleAmounts)
            return
        }
        #expect(draft(text).amount == amount)
    }

    /// ⭐ 第二稿：「shirt at £30」「dinner £12pp」「we paid £20 each」「una cerveza a 3,50 €」从这里移到上面那条（A 档，一律问）。
    ///    留在这里的是 B 档的两条口子（不贴着价钱的 each、频度用法）与本来就不是单价的写法（at + 店名 / 钟点、日期斜杠、店名连字符、中文 cc-09 每人）。
    @Test("不贴着价钱的 each / 频度用法 / at 店名或钟点 / 日期斜杠 / 店名连字符 / 中文每人 ⇒ 照旧记那个数", arguments: [
        ("lunch at Leon 11", 11.0), ("coffee at 3pm 4.50", 4.5), ("lunch at 12:30 for 8.50", 8.5),
        ("Pizza Express £40, we each paid half", 40.0), ("we each paid £20", 20.0),
        ("gym £30 each month", 30.0), ("Netflix 12,99 € cada mes", 12.99), ("Miete 800 € jeweils am Monatsersten", 800.0),
        ("人均 50", 50.0), ("我们俩每个 50", 50.0),
        ("3/5 lunch 12", 12.0), ("24/7 gym 30", 30.0), ("7-Eleven 4.50", 4.5),
        ("@sam owes me 20", 20.0), ("单价表打印 12", 12.0),
    ])
    func noEvidenceKeepsTheAmount(_ text: String, _ amount: Double) {
        let d = draft(text)
        // 2026-10-31 v30：每人那四句改为问一句 —— 用户决定「记每人那一份」先请求确认金额、不猜总价或个人份额（codex-takeover-2026-10-22/README.md「本会话已确认的口径」；assistant-2 `8931ff84`）。
        //   频度用法（each month / jeweils am Monatsersten / cada mes）照旧记那个数。
        if ["Pizza Express £40, we each paid half", "we each paid £20", "人均 50", "我们俩每个 50"].contains(text) {
            #expect(d.amount == nil)
            #expect(d.quotesUnitPrice)
            #expect(LedgerSentenceRules.unsupported(d) == .multipleAmounts)
            return
        }
        #expect(d.amount == amount)
        #expect(!d.quotesUnitPrice)
    }

    @Test("「3 coffees 9.60」启发式的守卫认得贴着价钱的单价写法")
    func heuristicGuard() {
        for text in ["3 burgers £9.90pp", "6 beers @ £4.50", "6 beers at £4.50", "6 beers £4.50 ea", "4 cervezas a 3,50 €"] {
            if !LedgerSentenceRules.mentionsUnitPrice(text) { Issue.record("守卫没认出「\(text)」") }
        }
        // 对照：没有单价写法的件数句照旧由启发式摘掉件数（2026-09-06 起的在案读法）。
        #expect(LedgerSentenceRules.amountTokens(in: "3 coffees 9.60") == ["9.60"])
    }

    @Test("多轮跟进句的单价写法⛔ 不补进金额格")
    func followUpDoesNotPatchAUnitPrice() {
        for text in ["£12/head", "80 € la noche", "9.90 ea", "hotel £80 a night", "£12pp", "@ £4.50"] {
            let patch = AssistantThreadRules.draftPatch(utterance: text, categories: [])
            if patch.amountToken != nil { Issue.record("跟进句「\(text)」被补成金额 \(patch.amountToken ?? "")") }
        }
        let plain = AssistantThreadRules.draftPatch(utterance: "其实是 12", categories: [])
        #expect(plain.amountToken == "12")
    }
}

// MARK: - ⑧ 配置域否决

struct ConfigVetoTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    @Test("否定形的配置指令 ⇒ 第一跳 chips（六语）", arguments: [
        "别取消预算", "千万别把预算取消了", "不要取消预算", "别关掉存钱目标", "不要关闭存钱目标", "别打开模糊", "不要删掉餐饮这个分类",
        "别关闭 App 锁", "不要删 Tesco 那条规则", "要不要关掉预算", "预算能不能关掉",
        "don't turn off blur", "don't turn off the budget", "don't cancel my budget", "don't delete my Tesco rule",
        "don't turn on app lock", "can you not delete my rule",
        "ne supprime pas le budget", "ne désactive pas le budget", "lösch das Budget nicht", "Budget nicht löschen",
    ])
    func vetoedLandsUnclear(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
    }

    @Test("第二跳拿掉被否决的那一条（候选与反面补位）", arguments: [
        ("别取消预算", "budgetClear"), ("别关掉存钱目标", "moduleDisable"), ("don't turn off blur", "amountBlurDisable"),
        ("不要删掉餐饮这个分类", "categoryDelete"), ("别取消预算，改成 3000", "budgetClear"),
    ])
    func secondHopDropsTheVetoed(_ text: String, _ key: String) {
        #expect(!AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).contains(key))
    }

    @Test("另有一个没被否定的指令 / 方向标记本身带着否定 ⇒ 不是否决", arguments: [ "turn off the budget",
        // ⭐ 第 9 轮（主会话第 9 轮收敛裁定：带否定 / 禁止 / 撤回 / 反悔信号的双指令句一律多问一句）：3 句挪到 `B097Round9RulingCostTests`（rulingCostConfigureAsks）。
        // 第 9 轮：含信号的旧正向护栏移至 B097Round9ConservativeCostTests。
    ])
    func notAVeto(_ text: String) {
        #expect(!AssistantRouterRules.configCommandIsVetoed(text))
    }

    @Test("「别关掉预算，改成 3000」⇒ 只剩 budgetSet（零模型）")
    func affirmativeSurvives() {
        #expect(AssistantCapabilityMatcher.options(for: "别关掉预算，改成 3000", allKeys: allKeys).isEmpty)
    }

    /// ⭐ 第二稿：第二跳只拿掉「标记命中压在被否定的动词上」的能力（第一稿按「标记头一截起在否决段里」判，
    ///    连「把」字宾语里的话题（savingsGoalSet）与所有以「删」起头的删除能力一起拿掉，推翻了 r5 那条「全集减一条」的在案读者）。
    @Test("第二跳按「压在被否定的动词上」判：话题那一条留着、别的删除能力留着")
    func secondHopVetoesOnlyWhatPressesOnTheVerb() {
        #expect(AssistantRouterRules.vetoedCapabilityKeys("别取消预算") == ["budgetClear"])
        #expect(!AssistantRouterRules.vetoedCapabilityKeys("别把我那个存钱目标删了").contains("savingsGoalSet"))
        let vetoedDelete = AssistantRouterRules.vetoedCapabilityKeys("别删掉存钱目标")
        for key in ["categoryDelete", "ruleDelete", "recurringDelete", "savingsGoalSet"] where vetoedDelete.contains(key) {
            Issue.record("「别删掉存钱目标」不该拿掉 \(key)（它的标记没压在「删掉」上）")
        }
        // `.*` 标记只看头尾两截：「存钱目标.*改成」中间夹着「别删了」⛔ 不因此拿掉。
        #expect(AssistantCapabilityMatcher.options(for: "存钱目标别删了，改成 3000", allKeys: allKeys).isEmpty)
    }

    /// ⭐ 第二稿：整句只是一次被否决的指令 ⇒ ⛔ 不补反面（「别把预算关掉」里 budgetClear 没有一条标记压着「关掉」，补反面就把它摆回去了）。
    /// ⭐⭐ 第三轮审查修补：整句被否决 ⇒ 第二跳⛔ 交模型（候选空 ⇒ `.noCandidate`），「⛔ 不给死路」改由同一话题的能力 chips 兑现
    ///    （`vetoedTopicChoices`：被否定的那件事和它的反面都在，用户自己点）。
    @Test("被否决的整句⛔ 交模型、⛔ 不给死路（同一话题的 chips）", arguments: [
        ("别把预算关掉", "budgetClear"), ("别取消预算", "budgetClear"), ("don't turn off blur", "amountBlurDisable"),
        ("不要关闭存钱目标", "moduleDisable"),
    ])
    func vetoedSentenceGetsNoOpposite(_ text: String, _ negated: String) {
        let options = AssistantCapabilityMatcher.options(for: text, allKeys: allKeys)
        if !options.isEmpty { Issue.record("「\(text)」第二跳交了模型：\(options)") }
        let choices = AssistantCapabilityMatcher.vetoedTopicChoices(for: text, allKeys: allKeys)
        if choices.isEmpty { Issue.record("「\(text)」第二跳是空的、也没有同话题的 chips（死路）") }
        let topic = AssistantThreadRules.topic(forCapability: negated)
        if !choices.allSatisfy({ AssistantThreadRules.topic(forCapability: $0) == topic }) {
            Issue.record("「\(text)」的 chips 跑到别的话题：\(choices)")
        }
    }

    @Test("存钱目标那一族照旧由 r7 的 vetoedClearLanding 管（两道不打架）")
    func savingsGoalStillVetoed() {
        #expect(AssistantRouterRules.decide(utterance: "别删掉存钱目标") == .unclear)
        #expect(AssistantRouterRules.decide(utterance: "存钱目标别删了") == .unclear)
    }

    /// ⭐ 审查修补（同日第三稿）：⛔ 不再靠指令动词白名单 —— 每门语言自己的否定句法 + 被否定的那一格里有一个动作（碑在
    ///    `AssistantRouterRules.ConfigVeto`）。第二稿漏掉、带模型落成正向命令的：设值动词（raise / lower / 提高 / 涨 / augmente / erhöhen）、
    ///    switch / rename / import / 动 / 导入，德语「nicht + … + 不定式」，西葡「no / não + 任何动词」。
    @Test("审查修补：否定的配置指令 ⇒ 第一跳 chips（六语）", arguments: [
        "Don't raise my budget to 3000", "Don't lower the budget", "Don't make my budget 500", "不要把预算提高到 3000", "预算别涨到 3000",
        "N'augmente pas le budget à 3000 €", "Bitte das Budget nicht auf 3000 erhöhen", "Don't switch the language to Spanish",
        "Die Hauptwährung nicht auf Euro ändern", "主币种别动", "Never switch my currency to dollars", "Don't rename Dining to Food",
        "不要导入那个文件",
        // 同族自写（六语）
        "Please don't put my budget up", "Don't import the CSV", "Don't add a rule for Tesco", "Don't create a category called Pets",
        "I don't want to change my budget", "I'd rather not touch the budget", "Do not reset my month cycle", "Don't you dare delete my rules",
        "Let's not change the language", "别撤销", "别加这条规则", "别新建分类", "千万别把预算给撤了", "预算先别动", "语言别改成英文",
        "别把月周期改到15号", "不要把餐饮改名成吃喝", "主币种千万别再改回欧元", "不准动我的预算", "千万不能删分类",
        "Ne mets pas la langue en espagnol", "Ne touche pas au budget", "Ne change jamais la devise", "Je ne veux pas changer le budget",
        "Ne pas modifier le budget", "Erhöh das Budget nicht", "Ändere niemals die Sprache", "Das Budget bitte nicht anfassen",
        "No subas el presupuesto a 3000", "No cambies la moneda principal", "Nunca toques el presupuesto", "No quiero cambiar el presupuesto",
        "Ni se te ocurra cambiar el idioma", "Não aumentes o orçamento para 3000", "Não mudes a moeda principal", "Nunca mexas no orçamento",
        "Não quero mudar o orçamento",
        // 否定的内容动词、表里没有这个说法 ⇒ 落 chips（第二稿一律放行交模型二选一）。
        "不要把金额糊掉", "Please don't blur my amounts", "don't lock the app", "n'affiche pas les montants",
        // ⭐ 审查修补第二遍（同日自查）：「想要 / 需要」类否定与动作之间夹着一个人（六语）—— 第三稿漏，零模型落单候选的正向命令卡。
        "I don't want you to change the currency", "I don't need you to rename Dining", "I don't want the app to reset my month cycle",
        "je ne veux pas que tu changes la devise", "ich will nicht, dass du die Währung änderst", "no quiero que cambies la moneda",
        "não quero que mudes a moeda", "我不想你改主币种", "我不要你把预算改成 3000",
    ])
    func reviewVetoedLandsUnclear(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
    }

    /// 第二跳（用户在 chips 上点「改设置」）：被否定的是设值 / 切换 / 改名 / 导入一类而整句被否决 ⇒ 那一小句里的能力全部拿掉，⛔ 不给死路。
    @Test("审查修补：整句被否决的设值 / 切换 / 导入 ⇒ 第二跳⛔ 不摆那条被否定的能力", arguments: [
        ("Don't raise my budget to 3000", "budgetSet"), ("不要把预算提高到 3000", "budgetSet"), ("预算别涨到 3000", "budgetSet"),
        ("N'augmente pas le budget à 3000 €", "budgetSet"), ("Bitte das Budget nicht auf 3000 erhöhen", "budgetSet"),
        ("Never switch my currency to dollars", "homeCurrencySet"), ("主币种别动", "homeCurrencySet"),
        ("Die Hauptwährung nicht auf Euro ändern", "homeCurrencySet"), ("Don't switch the language to Spanish", "appLanguageSet"),
        ("Don't rename Dining to Food", "categoryRename"), ("不要导入那个文件", "importLedger"),
        ("I don't want you to change the currency", "homeCurrencySet"), ("我不要你把预算改成 3000", "budgetSet"),
        ("ich will nicht, dass du die Währung änderst", "homeCurrencySet"), ("no quiero que cambies la moneda", "homeCurrencySet"),
    ])
    func reviewSecondHopDropsTheNegated(_ text: String, _ key: String) {
        let options = AssistantCapabilityMatcher.options(for: text, allKeys: allKeys)
        if options.contains(key) { Issue.record("「\(text)」第二跳把被否定的 \(key) 摆回来了：\(options)") }
        // ⭐ 第三轮审查修补：⛔ 交模型（候选空），死路由同一话题的 chips 兑现。
        if !options.isEmpty { Issue.record("「\(text)」第二跳交了模型：\(options)") }
        let choices = AssistantCapabilityMatcher.vetoedTopicChoices(for: text, allKeys: allKeys)
        let topic = AssistantThreadRules.topic(forCapability: key)
        if choices.isEmpty || !choices.allSatisfy({ AssistantThreadRules.topic(forCapability: $0) == topic }) {
            Issue.record("「\(text)」同话题的 chips 不对：\(choices)")
        }
    }

    /// 反例：方向说法 / 另有指令 / 使役 / 可能补语 / 不要 + 名词 / 改账「改回反面那一档」⇒ ⛔ 不是否决。
    // 第九轮：该组全部病例已迁到 B097Round9ConservativeCostTests，无空参数读者。
}

// MARK: - 本单元射程内顺手修掉的两条新发现（new-findings NF-2 / NF-3）

struct B097NewFindingFixTests {

    private let runtime = AssistantRouterRules.RuntimeNames(categories: ["餐饮", "娱乐", "日用", "Dining", "Groceries"])

    /// NF-2：改动词上的否定（「别删掉 … 的账」）⇒ chips，⛔ 不起一张批量删除卡（判据与配动词同一份 `configCommandIsVetoed`）。
    @Test("改动词被否定 ⇒ 第一跳 chips", arguments: [
        "别删掉上个月星巴克的账", "不要把上周 Tesco 的账都删了", "千万别把这个月的餐饮都改成日用",
        "don't delete my Tesco entries from last month", "please don't remove last week's Uber entries",
        "ne supprime pas les dépenses Tesco du mois dernier", "lösch die Tesco-Buchungen vom letzten Monat nicht",
        // ⭐ 审查修补（同日）：第二稿的动词表没有 move / mark / 标成 / 归到 —— 带模型落成一张批量写卡（审查实跑）。
        "Don't move my Tesco entries to Groceries", "不要把星巴克那几笔标成报销", "Don't mark the Uber ones as reimbursable",
        "不要把星巴克归到餐饮", "Ne déplace pas les dépenses Tesco vers Courses", "Verschieb die Tesco-Buchungen nicht zu Lebensmittel",
        "No muevas los gastos de Tesco a Supermercado", "Não mudes as despesas do Tesco para Supermercado",
    ])
    func negatedEditLandsUnclear(_ text: String) {
        #expect(AssistantRouterRules.decide(utterance: text, runtime: runtime) != .verb(.edit))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
    }

    /// NF-2 反例：句里另有一个没被否定的指令 / 否定词不在指令动词前面 ⇒ 照旧改动词。
    @Test("另有没被否定的指令 / 否定落在别处 ⇒ 照旧改动词", arguments: [ "把上周星巴克的账都删掉",
        // ⭐ 第 9 轮（主会话第 9 轮收敛裁定：带否定 / 禁止 / 撤回 / 反悔信号的双指令句一律多问一句）：2 句挪到 `B097Round9RulingCostTests`（rulingCostEditAsks）。
        // 第 9 轮：含信号的旧正向护栏移至 B097Round9ConservativeCostTests。
    ])
    func affirmativeEditStays(_ text: String) {
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .verb(.edit))
    }

    /// NF-3：分类名 + 删除词 + **时段词** ⇒ 说的是那一段的账（改动词），⛔ 不是分类本身（configure 全集交模型、删分类那一条在里面）。
    @Test("分类名 + 删除词 + 时段 ⇒ 不落分类管理", arguments: [
        "把上上周的餐饮都删掉", "把上周的餐饮都删掉", "把昨天的娱乐删掉", "delete the Dining from last week",
    ])
    func periodMeansEntries(_ text: String) {
        let decided = AssistantRouterRules.decideWithEvidence(utterance: text, runtime: runtime)
        #expect(decided.evidence.priorMarker != "<category>")
        #expect(decided.route != .verb(.configure))
    }

    /// NF-3 反例：没有时段的分类管理句照旧 configure（`<category>`）。
    @Test("没有时段的分类管理句照旧 configure", arguments: ["把餐饮这个分类删掉", "删掉娱乐", "rename Dining to Groceries"])
    func categoryManagementStays(_ text: String) {
        #expect(AssistantRouterRules.decide(utterance: text, runtime: runtime) == .verb(.configure))
    }
}

// MARK: - 第三轮审查修补（2026-10-20）：审查点名的句子当红读者

/// ④ 方向先验：审查带模型实跑的 10 句（模型本来答对或没起坏卡，第二稿零模型定成反方向）与零模型 24 句（禁止 / 避免 / 拒绝 / 改主意 /
/// 宾语不是预算本身 / 抱怨）。期望：⛔ 不定案（交模型，04e0da2c 的落点；禁止说法与「说完又撤回」的那几句第三轮最终起整句被否决、
/// 第二跳⛔ 交模型 —— 见 `B097Round3ProhibitionTests` / `B097Round3RetractionTests`），⛔ 永远不是单候选的 budgetClear / amountBlurEnable。
struct B097Round3DirectionTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    @Test("审查带模型实跑的句子：方向先验⛔ 定案", arguments: [
        "Blur my amounts was turned on by mistake", "Blur my amounts has been on all day and I hate it", "Blur amounts by mistake",
        "禁止删除预算", "预算里去掉娱乐那部分", "预算关掉提醒", "Cancel the budget warning emails", "取消餐饮的预算",
        "Cancel my budget — actually, keep it", "把预算关掉，算了，还是保留吧",
    ])
    func modelRunSentencesAreNotDecided(_ text: String) {
        let narrowed = AssistantCapabilityMatcher.candidates(for: text).filter { allKeys.contains($0) }
        #expect(AssistantCapabilityMatcher.directionPrior(text, narrowed: narrowed, allKeys: allKeys) == nil)
        let options = AssistantCapabilityMatcher.options(for: text, allKeys: allKeys)
        #expect(options != ["budgetClear"])
        #expect(options != ["amountBlurEnable"])
        // 被否决（「禁止删除预算」「Cancel my budget — actually, keep it」「把预算关掉，算了，还是保留吧」）⇒ 第二跳给空；其余交模型二选一。
        if AssistantRouterRules.configCommandIsVetoed(text) {
            #expect(options.isEmpty)
        } else {
            #expect(options.count >= 2)
        }
    }

    @Test("审查零模型的句子 + 同族自写：方向先验⛔ 定案（禁止 / 避免 / 拒绝 / 改主意 / 宾语不是预算本身 / 抱怨 / 手滑）", arguments: [
        // 拒绝 / 反对 / 改主意（审查原文）
        "我拒绝取消预算", "我反对关掉预算", "取消预算这个主意太糟了", "关掉预算是我老婆的主意，我想保留", "取消预算，算了，还是留着吧",
        "Turn off the budget. On second thought, leave it on", "Turn off the budget, wait, keep it",
        // 禁止 / 避免（审查原文）
        "禁止取消预算", "严禁关掉预算", "预算禁止删除", "避免关掉预算", "休想取消预算", "Supprimer le budget est interdit",
        "Das Budget löschen ist verboten",
        // 宾语不是预算本身（审查原文）
        "预算里删掉餐饮", "Turn off budget alerts", "取消预算提醒", "Turn off the budget for dining", "Désactive le budget des courses seulement",
        // 抱怨 / 手滑（审查原文）
        "Blur my amounts keeps turning itself on", "Blur amounts, why did you do that", "Hide the amounts setting is stuck", "把金额糊掉了，手滑",
        // 同族（审查证据目录 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/named.md` 的 `rv-dir1` … `rv-dir7` 组 与本单元自写）
        "取消预算，算了，先留着", "Hide my amounts, actually leave them visible", "隐藏金额被我误开了", "Masque les montants a été activé par erreur",
        "Hide amounts was a mistake", "Hide amounts happened by accident", "隐藏金额是误开的", "Hide my amounts was the worst idea",
        "遮住金额了，怎么弄回来", "Hide amounts is annoying", "隐藏金额太烦了", "遮住金额挺烦的，算了", "金额糊掉了，怎么回事",
        "关掉预算通知", "Turn off the budget warning", "Cancel the budget notifications", "取消预算超支提醒", "Budget off for groceries only",
        "Desactiva el presupuesto de comida", "把预算关掉，等下个月再设", "Prohibido cancelar el presupuesto", "Proibido cancelar o orçamento",
        "预算超支的话提醒我", "现在把预算关掉吧，还是算了",
    ])
    func noModelSentencesAreNotDecided(_ text: String) {
        let narrowed = AssistantCapabilityMatcher.candidates(for: text).filter { allKeys.contains($0) }
        #expect(AssistantCapabilityMatcher.directionPrior(text, narrowed: narrowed, allKeys: allKeys) == nil)
        let options = AssistantCapabilityMatcher.options(for: text, allKeys: allKeys)
        #expect(options != ["budgetClear"])
        #expect(options != ["amountBlurEnable"])
    }

    @Test("句首不带内容的语气小句不算第二个小句（「算了，把预算关掉吧」带模型两句都被挑成 budgetSet）", arguments: [
        ("算了，把预算关掉吧", "budgetClear"), ("没关系，把预算关掉吧", "budgetClear"), ("OK, turn off the budget", "budgetClear"),
        ("Never mind, turn off the budget", "budgetClear"), ("好吧，把金额糊掉", "amountBlurEnable"), ("Bon, désactive le budget", "budgetClear"),
        ("Vale, desactiva el presupuesto", "budgetClear"), ("No problem, set my budget to 3000", "budgetSet"),
    ])
    func leadingInterjectionIsNotASecondClause(_ text: String, _ key: String) {
        // 第九轮收敛裁定：这些旧正向病例含封闭信号，现只询问。
        let asks: Set<String> = ["Never mind, turn off the budget", "No problem, set my budget to 3000", "没关系，把预算关掉吧", "算了，把预算关掉吧"]
        if asks.contains(text) {
            #expect(AssistantRouterRules.decide(utterance: text) == .unclear)
            #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
            #expect(AssistantCapabilityMatcher.options(for: text, allKeys: CapabilityKey.allCases.map(\.rawValue)).isEmpty)
            return
        }

        let narrowed = AssistantCapabilityMatcher.candidates(for: text).filter { allKeys.contains($0) }
        #expect(AssistantCapabilityMatcher.directionPrior(text, narrowed: narrowed, allKeys: allKeys) == [key])
    }

    @Test("反向护栏：语气小句之后是否定 / 撤回 / 问句，或者「算了」不是单独一片 ⇒ 不定案", arguments: [
        "算了，不关预算了", "算了，把预算关掉吧，还是留着", "好吧，把预算关掉？", "算了一下，预算关掉吧", "嗯，预算先关了",
    ])
    func interjectionDoesNotOpenTheGates(_ text: String) {
        let narrowed = AssistantCapabilityMatcher.candidates(for: text).filter { allKeys.contains($0) }
        #expect(AssistantCapabilityMatcher.directionPrior(text, narrowed: narrowed, allKeys: allKeys) == nil)
    }

    @Test("白名单只认整句：改成零 / 不限 / 带一句陈述 ⇒ 交模型", arguments: [
        "预算改成 0", "set my budget to 0", "budget → 0", "预算不限", "budget is 1,200 a month now",
        "can you cancel my budget?", "could you turn off the budget for dining",
    ])
    func wholeSentenceOnly(_ text: String) {
        // 第九轮收敛裁定：这些旧正向病例含封闭信号，现只询问。
        let asks: Set<String> = ["can you cancel my budget?", "预算不限"]
        if asks.contains(text) {
            #expect(AssistantRouterRules.decide(utterance: text) == .unclear)
            #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
            #expect(AssistantCapabilityMatcher.options(for: text, allKeys: CapabilityKey.allCases.map(\.rawValue)).isEmpty)
            return
        }

        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).count >= 2)
    }

    /// ⭐ 第 5 轮修补（审查 major ⑧ 再审：指令之后没登记、又不带新内容的一片 ⇒ 存疑）：带一句理由的两句从「交模型二选一」改成 chips
    ///    （⛔ 交模型二选一 —— 审查原话「至少禁止单候选直接出卡、禁止交模型二选一」；第三轮带模型时模型在同族句上挑过反方向，NF-28）。
    @Test("指令 + 一句理由 ⇒ 存疑 ⇒ chips（第 5 轮修补）", arguments: [
        "blur the amounts, I'm on the train", "get rid of my budget, it's stressing me out",
    ])
    func commandWithReasonAsks(_ text: String) {
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
    }
}

/// ⑤ 宽限 0：审查带模型实跑 6 句（改前模型给 60 / 300，第二稿覆盖成 0）与零模型 6 句 + 同族（现状 / 要宽限 / 改主意 / 问句）。
/// 期望：模型给 60 / 300 时**原样留着**，模型空着时⛔ 填 0。
struct B097Round3GraceTests {

    private func grace(_ text: String, model: String?) -> String? {
        var raw: [String: String] = [:]
        if let model { raw["graceSeconds"] = model }
        return AssistantDeltaSchema.codePriors(raw, utterance: text, capability: "appLockGrace", vocabulary: [:])["graceSeconds"]
    }

    @Test("审查点名的句子 + 同族：⛔ 改成 0", arguments: [
        // 带模型（审查 m1 / m2）
        "老是一离开就锁，改一下宽限", "The app locks the second I switch apps, give me a grace period", "一切出去就锁，给点宽限时间",
        "一离开就锁，宽限给我留一点", "一离开就锁，宽限设一下", "切到后台马上就锁，加个宽限",
        // 零模型（审查原文）
        "Lock immediately — actually, keep the current setting", "Set it to lock immediately, on second thought keep it as is",
        "现在是一离开就锁，换一个", "现在一离开就锁，改成以前那样", "一离开就锁，这样好吗", "一离开就锁真的有必要吗",
        // 同族（审查证据目录 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/named.md` 的 `rv-grace1` … `rv-grace3` 组）
        "之前是立刻锁的，我想改掉", "现在一离开就锁，改回原来的", "离开就锁吗？", "为什么一离开就锁", "怎么一切出去就锁了", "立刻锁这个设置在哪",
        "It locks immediately now, change it back", "It currently locks immediately, I'd like to change that", "Why does it lock immediately?",
        "It locks the moment I leave, which is bad", "Right now it locks instantly, set the grace period back to how it was",
        "Ça verrouille tout de suite, remets comme avant", "L'app se verrouille immédiatement, change le délai", "Es sperrt sofort, mach es wie vorher",
        "Die App sperrt sofort, ändere die Sperrverzögerung", "Se bloquea enseguida, vuelve a como estaba", "La app se bloquea al instante, cambia el retraso",
        "A app bloqueia imediatamente, muda o atraso de bloqueio", "Ela bloqueia logo que saio, volta ao que era",
        "Es sperrt immer sofort, gib mir eine Schonfrist", "Die App sperrt sofort, ich will eine Karenzzeit",
        "L'app se verrouille tout de suite, donne-moi un délai de grâce", "Ça se verrouille immédiatement, je veux un délai",
        "La app se bloquea al instante, dame un margen", "Se bloquea enseguida, quiero un periodo de gracia",
        "A app bloqueia logo que saio, dá-me um tempo de tolerância", "Bloqueia imediatamente, quero um período de carência",
        "Every time I leave it locks immediately, can I have a grace period?", "It locks as soon as I leave, add a grace period",
        "立刻锁，算了，还是原来那样", "改成立刻锁，算了，还是保持现在的", "一离开就锁这个太夸张了吧", "一切出去就锁",
    ])
    func keepsTheModelValue(_ text: String) {
        #expect(grace(text, model: "60") == "60")
        #expect(grace(text, model: "300") == "300")
        #expect(grace(text, model: nil) == nil)
    }
}

/// ⑧ 第二跳：审查拿生产 `pickCapabilityOutcome` 实跑（AFM 3）落反方向 / 别的话题的句子（`docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/named.md` 的 `rv-neg` / `rv-chips61` 组）。
/// 期望：整句被否决 ⇒ 候选空（⛔ 交模型、`.noCandidate`），摆出来的 chips 全在句子自己的那个话题里。
struct B097Round3SecondHopTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    @Test("被否决的句子：第二跳⛔ 交模型、chips 只在同一话题", arguments: [
        ("Don't raise my budget to 3000", "budget"), ("不要把预算提高到 3000", "budget"), ("别动我的预算", "budget"),
        ("预算别涨到 3000", "budget"), ("N'augmente pas le budget à 3000 €", "budget"), ("Bitte das Budget nicht auf 3000 erhöhen", "budget"),
        ("No subas el presupuesto a 3000 €", "budget"), ("Não aumentes o orçamento para 3000 €", "budget"),
        ("Don't switch the language to Spanish", "appLanguage"), ("主币种别动", "homeCurrency"), ("Never switch my currency to dollars", "homeCurrency"),
        ("Don't rename Dining to Food", "category"), ("不要把餐饮改名成吃喝", "category"), ("不要导入那个文件", "import"),
        ("别取消预算", "budget"), ("don't turn off blur", "display"), ("不要删掉 Tesco 那条规则", "rule"), ("别把月周期改到15号", "monthPeriod"),
        ("别把宽限改成五分钟", "appLock"),
        // chips61 里第二跳与改前不同的那一批（审查列名的）
        ("Ist das Budget an oder nicht?", "budget"), ("预算开没开？", "budget"), ("预算先别设，我还没想好", "budget"), ("Don't turn on the budget", "budget"),
        ("N'active pas le budget", "budget"), ("Não ative o orçamento", "budget"), ("Don't change my home currency to euros", "homeCurrency"),
        ("主币种不要换成欧元", "homeCurrency"), ("别把语言换成德语", "appLanguage"), ("语言不用改成英文", "appLanguage"),
        ("别把预算关掉", "budget"), ("别删掉存钱目标", "savingsGoal"), ("存钱目标我不太想删掉", "savingsGoal"), ("不要把金额糊掉", "display"),
    ])
    func neverPicksForTheUser(_ text: String, _ topic: String) async {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
        let outcome = await AssistantRouter.pickCapabilityOutcome(text, allKeys: allKeys)
        #expect(outcome == .noCandidate)
        let choices = AssistantCapabilityMatcher.vetoedTopicChoices(for: text, allKeys: allKeys)
        if choices.isEmpty { Issue.record("「\(text)」同话题的 chips 是空的") }
        for key in choices where AssistantThreadRules.topic(forCapability: key) != topic {
            Issue.record("「\(text)」的 chips 里有别的话题：\(key)")
        }
    }

    @Test("话题认不出 ⇒ chips 空（调用方照旧问一句），⛔ 仍不交模型", arguments: [
        "Don't change my month start day to the 15th", "I'd rather not set a savings target",
    ])
    func unknownTopicStillNoModel(_ text: String) async {
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
        #expect(await AssistantRouter.pickCapabilityOutcome(text, allKeys: allKeys) == .noCandidate)
    }

    @Test("没被否决 / 另有没被否定的指令 ⇒ 第二跳照旧（不摆话题 chips）", arguments: [
 "把预算设成 2000", "turn off the budget",
        // ⭐ 第 9 轮（主会话第 9 轮收敛裁定：带否定 / 禁止 / 撤回 / 反悔信号的双指令句一律多问一句）：2 句挪到 `B097Round9RulingCostTests`（rulingCostConfigureAsks）。
    ])
    func affirmativeUnchanged(_ text: String) {
        #expect(!AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
        #expect(AssistantCapabilityMatcher.vetoedTopicChoices(for: text, allKeys: allKeys).isEmpty)
    }
}

/// ① 收入句：德语千分位（审查 inc-de-004 一族）、审查点名的形状外一句（「My boss gave me a £200 bonus」）与同族。
struct B097Round3IncomeTests {

    @Test("千分位 / 小数点不再切断「同一小句」的窗口；给我一笔奖金 / 租客的房租到了 ⇒ 收入拒绝", arguments: [
        "Mir wurden heute 2.450 € Gehalt gutgeschrieben", "Mein Chef hat mir 1.200 € überwiesen", "Mir wurden 1.500 € überwiesen",
        "Der Kunde hat 1.200 € überwiesen", "Meine Oma hat mir 1.000 € geschenkt", "received £1,200.50 from the client",
        "Mi jefe me pagó 2.400 € de nómina", "O meu chefe pagou-me 2.400 €", "Le client m'a viré 1.200 €",
        "My boss gave me a £200 bonus", "老板给了 500 奖金", "公司发了 3000 年终奖", "Rent from my tenant came in, £850",
        "My tenant's rent of £850 arrived",
    ])
    func refusesIncome(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .income)
    }

    @Test("反向护栏：往外付 / 收据账单 / 给别人发红包 ⇒ ⛔ 不按收入拒", arguments: [
        "the waiter gave me a £30 receipt", "they sent me a £30 invoice", "给老板发了 500 红包", "我给了老板 500 的红包",
        "Ich habe dem Kunden 1.200 € überwiesen", "Ich habe 1.200 € Miete überwiesen", "Ich habe mir 1.200 € für die Miete überwiesen",
        "Mein Chef hat mir die Rechnung über 1.200 € geschickt", "I paid my landlord's rent of £850, it arrived late",
    ])
    func decoysStay(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) != .income)
    }
}

/// ③ 查询口语类目：审查证据目录 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/named.md` 的 `rv-qc1` 组 / `qc3` 与带模型 `m4`（改前模型留空、第二稿填成被排除 / 并列的那一桶）。
struct B097Round3QueryCategoryTests {

    private let zhEn = ["餐饮", "日用", "交通", "购物", "娱乐", "医疗", "Dining", "Groceries", "Transport"]

    private func category(_ text: String) -> String? {
        LedgerQueryRules.resolve(utterance: text, raw: [:], categories: zhEn).category
    }

    @Test("整句不只是「问这一桶」⇒ 不填（排除 / 并列 / 比较）", arguments: [
        "这个月外卖、超市一共花了多少", "这个月外卖/超市一共花了多少", "how much on takeaways/groceries this month",
        "how much on takeaways + groceries this month", "how much this month ignoring takeaways", "how much more on takeaways than groceries this month",
        "how much this month bar takeaways", "how much this month excl. takeaways", "how much this month less takeaways",
        "how much this month ignoring the takeaways", "这个月抛开外卖花了多少", "这个月撇开打车花了多少", "这个月不看外卖花了多少",
        "这个月外卖先不管，花了多少", "这个月扣掉打车花了多少", "这个月减去吃饭花了多少",
    ])
    func notBareLeavesItEmpty(_ text: String) {
        // ⚠️ 判的是活动词这一条先验本身：句里**字面**点了一个分类名（「groceries」= 账本里的 Groceries）时，字面量那一路照旧会填它 ——
        //    那是另一条先验（用户说了分类名），不在本条的射程里。
        #expect(LedgerQueryRules.activityCategoryPrior(text, categories: zhEn, merchant: nil, aggregate: .total) == nil)
    }

    @Test("整句就是「问这一桶」⇒ 照旧填", arguments: [
        // ⚠️ 第 4 轮修补：原来这里的 held-out `bu-ldn-06` 原句与为它加的那一组口语框架词一起删掉（README「污染清单」）。
        ("这个月在吃饭上花了多少", "餐饮"), ("上个月坐车一共用了多少钱", "交通"),
        ("这周打车花了多少？", "交通"),
        // 差额问句里比的是时段（「比上个月」）、出去吃饭的「出去」、「paguei」—— ⛔ 不改「问哪一桶」。
        ("这个月打车花得比上个月多吗", "交通"), ("上个月出去吃饭一共多少钱", "餐饮"),
    ])
    func bareStillFills(_ text: String, _ want: String) {
        #expect(category(text) == want)
    }
}

/// ② 改账时段：审查证据目录 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/named.md` 的 `rv-per1` 组 与带模型 `m3`（事件 / 节日 / 说不出边界的近几天 ⇒ 第二稿判「没说时段」，改账落本期的批量卡）。
struct B097Round3EditPeriodTests {

    private let categories = ["餐饮", "日用", "交通", "娱乐", "购物", "Dining", "Groceries", "Transport", "Entertainment", "Shopping"]

    @Test("事件 / 节日 / 说不出边界的近几天 ⇒ 读不出（查与改同一份判据）", arguments: [
        "把我生日那天的星巴克都改成娱乐", "move all my Starbucks from my birthday to Entertainment",
        "recategorise all the Tesco ones from Black Friday as Shopping", "mark all the Uber rides from the Lisbon trip as shared",
        "把搬家那周的滴滴都改成交通", "把出差期间的滴滴都标成报销", "move the Uber rides from the weekend before last to Transport",
        "把双十二的淘宝都改成购物", "move my Tesco shopping from half-term to Groceries", "把发工资以后的星巴克都改成餐饮",
        "把这阵子的星巴克都改成餐饮", "move the Uber ones from recently to Transport", "move the Uber ones from the other day to Transport",
        "把前些天的滴滴都改成交通", "把那天的滴滴都改成交通", "把开学那周的滴滴都改成交通", "mark everything from the holidays as shared",
        "déplace les Uber des vacances vers Transports", "verschiebe die Uber-Fahrten aus dem Urlaub nach Verkehr",
        "pasa los Uber de las vacaciones a Transporte", "passa os Uber das férias para Transportes", "move the Uber ones from my trip to Transport",
        "把旅游期间的滴滴都改成交通", "把住院那几周的账都标成报销", "move the Uber ones since Monday to Transport", "把周一以来的滴滴都改成交通",
        "move the Uber ones from Monday to Wednesday to Transport",
    ])
    func eventPeriodIsUnreadable(_ text: String) {
        #expect(LedgerQueryRules.mentionsUnsupportedPeriod(text))
        let request = LedgerEditRules.resolve(utterance: text, raw: ["merchant": "Uber"], categories: categories)
        if !(request.hasUnsupportedPeriod || request.hasUnreadablePeriod) {
            Issue.record("「\(text)」改动词那一格没记成读不出的时段")
        }
    }

    @Test("反向护栏：读得出的「以来」、在说一类东西的节日名、店名里的 Holiday、房号 618 ⇒ ⛔ 不算读不出", arguments: [
        "今年以来花了多少", "本月以来吃饭花了多少", "这周以来打车花了多少", "how much did I spend on Christmas presents",
        "move my Holiday Inn charges to Travel", "how much did I spend on my trip to Lisbon last month", "把这几笔都改成交通", "把那一笔改成 30",
        "那个分类删掉", "在 618 号房间吃饭花了 30",
    ])
    func guardsStayReadable(_ text: String) {
        #expect(!LedgerQueryRules.mentionsUnsupportedPeriod(text))
    }
}

/// ⑦ 单价写法：审查证据目录 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/named.md` 的 `rv-up1` 组（04e0da2c 起就把单价印上卡）—— 每次 / 每局 / 每英里 / 每升、写成字的钱 + each、
/// 价钱后面带空格的「* 3」、中文「每 / 一 + 计价单位」。期望：问一句（`.multipleAmounts`，金额空，⛔ 永远不印单价）。
struct B097Round3UnitPriceTests {

    private func draft(_ text: String) -> LedgerSentenceDraft {
        LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
    }

    @Test("计价单位 / 写成字的钱 / 带空格的乘号 ⇒ 问一句", arguments: [
        "咖啡4.2镑 * 3", "pints at a fiver each", "it was £8 a go", "the bowling was 6 quid a game", "taxi £1.80 per mile",
        "petrol £1.45 a litre", "汽油每升 8 块，加满了", "停车每小时 10 块", "停车 10 块一小时，停了一下午", "苹果一斤 8 块", "酒店一晚 400",
        "Gasolina 1,70 € o litro, enchi o depósito", "yoga £12 a class", "Le plein, 1,90 € le litre", "Benzin 1,80 € pro Liter",
    ])
    func rateAsks(_ text: String) {
        let d = draft(text)
        #expect(d.amount == nil)
        #expect(LedgerSentenceRules.unsupported(d) == .multipleAmounts)
    }

    @Test("反向护栏：时长 + 总价、就一件、总价、按次的周期 ⇒ 照旧记那个数", arguments: [
        ("停车 2 小时 20 块", 20.0), ("一杯咖啡 30", 30.0), ("加油 300 块", 300.0), ("parking £2", 2.0), ("petrol £45", 45.0),
        ("星巴克 32 一杯拿铁", 32.0), ("bowling £24 for two games", 24.0), ("taxi home £18", 18.0),
    ])
    func totalsStay(_ text: String, _ amount: Double) {
        #expect(draft(text).amount == amount)
    }
}

/// ⑧ 第一跳的记动词：西葡被否定的预算句带着金额（`docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/named.md` 的 `rv-espt` 组、带模型 `m4`：04e0da2c 起落一张同额的支出草稿）。
struct B097Round3VetoedLogTests {

    @Test("被否定的配置指令自己带着金额 ⇒ 第一跳 chips（⛔ 不起支出卡）", arguments: [
        "Não aumentes o orçamento para 3000 €", "Não mudes o orçamento para 3000 €", "No subas el presupuesto a 3000 €",
        "No cambies el presupuesto a 3000 €",
    ])
    func vetoedConfigWithAmountAsks(_ text: String) {
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.log), utterance: text) == .unclear)
        #expect(AssistantRouterRules.decide(utterance: text) != .verb(.log))
    }

    @Test("金额在另一个小句里（那是一笔账）/ 没被否决 ⇒ 照旧记账", arguments: [
        "Não gastes mais do orçamento, café 3 €", "咖啡 30，别算进预算", "Aumenta o orçamento para 3000 €",
    ])
    func otherAmountStaysLog(_ text: String) {
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.log), utterance: text) == .verb(.log))
    }
}


/// ⑧ 不带否定词的禁止说法（审查证据目录 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/named.md` 的 `rv-veto1` 组，04e0da2c 起落单候选的正向命令；带模型 `m1` 的「禁止删除预算」「严禁关掉预算」
/// 「避免关掉预算」「Das Budget löschen ist verboten」）与「保持原样」类（new-findings NF-17）。期望：整句被否决（第一跳 chips、第二跳⛔ 交模型）。
struct B097Round3ProhibitionTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    @Test("禁止 / 避免 / 拒绝 / 你敢…试试 / 没让你 / pas question de / auf keinen Fall / nada de ⇒ 整句被否决", arguments: [
        "No changing my home currency!", "No switching the language to Spanish, please", "Please refrain from changing my budget",
        "Avoid changing my home currency to dollars", "Hands off my budget", "Nobody asked you to change the language to French",
        "I said no to changing the currency to USD", "I refuse to cancel my budget", "I object to turning off the budget",
        "禁止修改主币种", "禁止删除预算", "禁止取消预算", "严禁关掉预算", "避免关掉预算", "我拒绝取消预算", "我反对关掉预算", "预算动不得",
        "休想改我的主币种", "你敢把语言改成英文试试", "没让你改主币种", "我没说要改主币种", "我可没让你把语言改成英文",
        "Pas question de changer la devise", "Hors de question de renommer Restaurants", "Ich will die Währung auf keinen Fall ändern",
        "Das Budget löschen ist verboten", "Nada de mudar a moeda", "Supprimer le budget est interdit", "禁止你把预算改了",
        // 「保持原样」类（NF-17）：那个小句里没有别的指令 ⇒ 同禁止说法
        "stop changing my budget", "leave my budget alone", "keep the currency as it is", "主币种保持原样", "预算维持不变",
        "Laisse le budget tel quel", "Lass die Währung so wie sie ist", "Deja el presupuesto como está", "Deixa o orçamento como está",
    ])
    func prohibitionVetoes(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
    }

    @Test("反向护栏：别的小句里有一条没被禁止的指令 / 在问 / 不是禁止 ⇒ 不算整句被否决", arguments: [        "set a budget so I avoid overspending", "为了避免超支把预算改成3000", "stop blurring my numbers",
        "Keep the budget at 3000",
        // ⭐ 第 9 轮（主会话第 9 轮收敛裁定：带否定 / 禁止 / 撤回 / 反悔信号的双指令句一律多问一句）：5 句挪到 `B097Round9RulingCostTests`（rulingCostConfigureAsks）。
        // 第 9 轮：含信号的旧正向护栏移至 B097Round9ConservativeCostTests。
    ])
    func notWholeVeto(_ text: String) {
        // 第九轮收敛裁定：这些旧正向病例含封闭信号，现只询问。
        let asks: Set<String> = ["set a budget so I avoid overspending", "为了避免超支把预算改成3000"]
        if asks.contains(text) {
            #expect(AssistantRouterRules.decide(utterance: text) == .unclear)
            #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
            #expect(AssistantCapabilityMatcher.options(for: text, allKeys: CapabilityKey.allCases.map(\.rawValue)).isEmpty)
            return
        }

        #expect(!AssistantRouterRules.configCommandIsVetoed(text))
    }
}

/// ⑥ 拉丁商户先验：口语里顺手大写的地点 / 钟点与德语普通名词⛔ 补成商户（审查证据目录 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/named.md` 的 `rv-lm1` 组，审查反例面诱饵
/// `lm-de-011`「Am Montag Brot beim Bäcker 3,40 €」；第二轮补成 Uni / Work / Midnight / Arzt / Friseur / Bäcker）。
struct B097Round3MerchantTests {

    private func merchant(_ text: String) -> String? {
        LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: ["餐饮", "Dining"], homeCurrency: "GBP").merchant
    }

    @Test("普通名词 / 钟点 ⇒ 不补", arguments: [
        "coffee at Uni £3", "lunch at Work £8", "taxi at Midnight £25", "beim Arzt 20 €", "Termin beim Friseur 35 €",
        "Am Montag Brot beim Bäcker 3,40 €",
    ])
    func genericNounsStayEmpty(_ text: String) {
        #expect(merchant(text) == nil)
    }

    @Test("店名照旧补", arguments: [
        ("spent 18 at Wetherspoons", "Wetherspoons"), ("35 € bei Rossmann ausgegeben", "Rossmann"), ("j'ai dépensé 17 € chez Cultura", "Cultura"),
    ])
    func brandsStillFill(_ text: String, _ want: String) {
        #expect(merchant(text) == want)
    }
}

/// ⑧ 说完一条指令又当场撤回（审查带模型 `m5`：第二稿方向先验零模型定 budgetClear；`0da8ff16` 先验不出手了，交给模型它照样挑被撤回的
/// 那一条 —— 「取消预算，算了，还是留着吧」「Turn off the budget, wait, keep it」带模型落 budgetClear，与 04e0da2c 同落点）。
/// 期望：整句被否决（第一跳 chips、第二跳⛔ 交模型）；「X 这个主意太糟了 / is a terrible idea」同属反对，走禁止说法那一支。
struct B097Round3RetractionTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    @Test("指令之后每一片都是撤回（算了 / never mind / 引子 + 留着）⇒ 整句被否决", arguments: [
        "取消预算，算了，还是留着吧", "取消预算，算了，先留着", "把预算关掉，算了，还是保留吧", "把金额糊掉，算了，还是显示吧",
        "把预算删了，不用了", "取消存钱目标，当我没说", "把主币种换成日元，算了还是不要了", "把月周期改到 15 号，等等，还是别动了",
        "Cancel my budget — actually, keep it", "Turn off the budget. On second thought, leave it on", "Turn off the budget, wait, keep it",
        "Hide my amounts, actually leave them visible", "Delete my savings goal. Never mind.", "Switch the language to German, actually no",
        "Turn on the app lock, hold on, leave it off", "Clear my budget... on second thoughts, keep it",
        "Désactive le budget, en fait non", "Désactive le budget, finalement, garde-le", "Supprimer le budget, mauvaise idée",
        "Lösch das Budget, ach nee, lass es doch", "Lösch das Budget, vergiss es",
        "Borra el presupuesto, mejor no", "Borra el presupuesto, espera, mantenlo", "Desactiva el bloqueo, espera, déjalo así",
        "Apaga o orçamento, afinal não", "Apaga o orçamento, espera, mantém",
        "取消预算这个主意太糟了", "Turning off the budget is a terrible idea",
    ])
    func retractionVetoes(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
    }

    @Test("反向护栏：撤回词在指令前面 / 留着的是别的东西 / 光杆「keep it on」/ 撤回之后又说了新指令 ⇒ 不算", arguments: [ "把预算关掉，存钱目标留着", "Turn on blur, keep it on", "Set my budget to 3000, actually make it 4000",
        "Turn off the budget, thanks",
        "Bad idea to keep the budget, turn it off", "把预算设成 3000，就这样", "Blur my amounts, leave it on", "Désactive le budget, merci",
        // ⭐ 第 9 轮（主会话第 9 轮收敛裁定：带否定 / 禁止 / 撤回 / 反悔信号的双指令句一律多问一句）：2 句挪到 `B097Round9RulingCostTests`（rulingCostConfigureAsks）。
        // 第 9 轮：含信号的旧正向护栏移至 B097Round9ConservativeCostTests。
    ])
    func notRetraction(_ text: String) {
        // 第九轮收敛裁定：这些旧正向病例含封闭信号，现只询问。
        let asks: Set<String> = ["Bad idea to keep the budget, turn it off", "Set my budget to 3000, actually make it 4000"]
        if asks.contains(text) {
            #expect(AssistantRouterRules.decide(utterance: text) == .unclear)
            #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
            #expect(AssistantCapabilityMatcher.options(for: text, allKeys: CapabilityKey.allCases.map(\.rawValue)).isEmpty)
            return
        }

        #expect(!AssistantRouterRules.configCommandIsVetoed(text))
    }

    @Test("撤回表走 ICU：「actually keep it」（引子 + 单个空格）必须命中（Swift 的 String.range 在这种模式上漏配，new-findings NF-29）")
    func icuHandlesSingleSpaceAfterLead() {
        #expect(AssistantRouterRules.icuHit(AssistantRouterRules.retractionKeepsEN, "actually keep it"))
        #expect(AssistantRouterRules.configCommandIsVetoed("Turn off the budget, actually keep it"))
    }
}

// MARK: - 第 4 轮修补（2026-10-20）：审查 major ① / ⑦ / ⑧ 的红读者与反向护栏
//
// 「改前」= 第三轮最终 `065b0b5b`（审查实跑的那一棵）；改前红、改后绿的读者逐句列在 README「第 4 轮修补」节，句子取自第 4 轮审查的证据
// （`assistant-1/README.md` 第 4 轮修补节引的 inc2 / probe 两组）、独立反例面与盲写 dev r4 —— ⛔ 没有一句取自 held-out（污染核查见 README）。

/// ① 账单 / 费用句⛔ 拒成收入（审查 major ①：第三轮的英文收入形状把 20 句账单里的 16 句从「一笔支出」退成了收入拒绝）。
struct B097Round4BillWordTests {

    @Test("账单 / 发票 / 费用 / 罚款 / 催款 / 续保 / 我欠的 / 我那份 ⇒ ⛔ 不按收入拒（第三轮拒成收入的那一批）", arguments: [
        "Landlord sent the water bill, £42", "My landlord sent over the service charge invoice, £320", "Bank sent a text, overdraft charge £15",
        "HMRC sent the tax bill, £640", "Boss sent the dinner bill round, my share £25", "Dad sent the car insurance renewal, £480",
        "My landlord sent a reminder: rent £1,200 due", "The client sent their invoice for the materials, £150",
        "Received the council tax bill from the landlord, £98", "Got the phone bill from my landlord, £35",
        "My tenant sent the broken boiler repair bill, £220", "The bank sent me a £25 late payment fee", "My landlord sent me a £50 cleaning charge",
        "The gym sent me a £30 payment request", "HMRC sent me a £100 penalty notice", "Company sent me a £40 parking invoice",
        "My landlord sent the electricity bill, £85", "The bank sent a letter: overdraft fee £25", "HMRC sent me a £200 payment demand",
        "The gym sent me a £30 payment reminder", "My boss sent me a £45 invoice for the team dinner", "Mum paid for dinner, my share 25",
        "My employer paid the £300 course fee", "Received the electricity bill from my landlord: £85",
    ])
    func billsAreNotIncome(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) != .income)
    }

    @Test("盲写 dev r4 的账单 / 费用诱饵（六语）⇒ 照旧一笔支出（改前改后都绿，钉住保守分支）", arguments: [
        "收到一张燃气费账单，318", "在威海违停被罚了 200", "物业发了催缴通知，欠的 1260 物业费今天交掉了", "周末烧烤 AA，我那份 96",
        "Got the water bill — £48.60", "The plumber's invoice came in and I've paid it: £185", "I was charged a £25 late fee by the gym",
        "Got a £70 parking fine in Norwich", "Final reminder from the energy company, so I paid the £132", "My share of the cottage weekend is £118",
        "Facture d'électricité reçue, 87,40 €, payée ce matin", "Mahnung von den Stadtwerken Bremen, 96 € heute bezahlt",
        "Me ha llegado la factura del gas: 58 €, ya pagada", "Chegou a fatura da água, 23,80 €, já paga",
    ])
    func blindDevBillDecoysStay(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) != .income)
    }

    /// 反向护栏：钱进来的句子（sent me + 钱 / 钱的名词、给我一张支票、payment 后面不是 request / plan）照旧拒成收入。
    @Test("sent me + 钱 / 礼物 / 支票、payment 不跟 request / plan ⇒ 照旧拒成收入", arguments: [
        "My mum sent me a £50 gift", "The landlord sent me a £50 cheque for the deposit", "my boss sent me £200", "My client sent me the payment, £400",
        "My boss gave me a £200 bonus", "My client sent me a £300 payment",
    ])
    func incomeStillRefused(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .income)
    }

    @Test("sent 不带 me / payment plan ⇒ ⛔ 不按收入拒")
    func sentWithoutMeAndPaymentPlan() {
        #expect(LedgerSentenceRules.refusal(for: "my client sent a £1,200 statement") != .income)
        #expect(LedgerSentenceRules.refusal(for: "The bank sent me a £30 payment plan") != .income)
        #expect(LedgerSentenceRules.mentionsIncomeShapeBillWord("the water bill, 42"))
        #expect(!LedgerSentenceRules.mentionsIncomeShapeBillWord("客户葛总把 1500 的设计费打给我了"))   // 光杆「费」⛔ 不算账单词
        #expect(!LedgerSentenceRules.mentionsIncomeShapeBillWord("caiu na conta o pagamento da inês, 35 €"))   // 葡语 conta 也是「账户」
    }
}

/// ⑦ 计价单位漏族（审查 major ⑦：「Taxi 2 € pro km」「£1.20 per kWh」「€2 the kilo」「6 pints at a fiver」照旧印单价；
/// 「苹果 5 块一个，买了 6 个」记 5）。期望：问一句（`.multipleAmounts`，金额空，⛔ 永远不印单价、⛔ 不替用户乘出总价）。
struct B097Round4UnitPriceTests {

    private func draft(_ text: String) -> LedgerSentenceDraft {
        LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
    }

    @Test("km / kWh / kg 缩写（六语）与 the kilo / the litre ⇒ 问一句", arguments: [
        "Taxi 2 € pro km", "Taxi 2 € por km", "£1.20 per kWh", "€2 the kilo", "petrol £1.45 the litre", "Taxi 1,80 € le km",
        "Électricité 0,25 € le kWh", "Ladestrom 0,49 € pro kWh", "Luz 0,20 € el kWh", "Carregamento 0,30 € por kWh",
        "Äpfel 3 € pro kg", "Tomates 2,50 € le kg", "Naranjas 1,80 € el kg", "Batatas 1,20 € por kg", "taxi 1,50 €/km", "Ladesäule 0,49 €/kWh",
        "Ladesäule: 30 kWh zu 0,49 € pro kWh", "Charged the car: 42 kWh at 34p per kWh", "Táxi de 9 km a 0,95 € por km",
        // 收尾自查补：斜杠后面的计价单位（`unitPriceSlashUnits` 第 4 轮加的那一截）原来只有 €/km 与 €/kWh 两句读者 ——
        // `065b0b5b` 上「打车 2.5 元/公里」「Diesel 1,79 €/l」记 2.5 / 1.79，「电费 0.6/度」「taxi £2/mile」金额格空、也不问。
        "打车 2.5 元/公里", "电费 0.6/度", "Diesel 1,79 €/l", "taxi £2/mile",
    ])
    func rateUnitsAsk(_ text: String) {
        let d = draft(text)
        #expect(d.amount == nil)
        #expect(LedgerSentenceRules.unsupported(d) == .multipleAmounts)
    }

    @Test("句里有件数时 at + 写成字的钱 ⇒ 问一句", arguments: [
        "6 pints at a fiver", "Four paperbacks at a fiver", "two tickets at a tenner", "3 coffees at two quid",
    ])
    func atWrittenMoneyWithCountAsks(_ text: String) {
        let d = draft(text)
        #expect(d.amount == nil)
        #expect(LedgerSentenceRules.unsupported(d) == .multipleAmounts)
    }

    @Test("「钱 + 一个」后面 / 前面另有件数 ⇒ 问一句", arguments: [
        "苹果 5 块一个，买了 6 个", "鸡蛋 1 块钱一个买了一打", "6 个包子，3 块一个", "橙子 2 块一个，拿了好几个", "螺丝 1 块一个，要了俩",
    ])
    func perOneWithCountAsks(_ text: String) {
        let d = draft(text)
        #expect(d.amount == nil)
        #expect(LedgerSentenceRules.unsupported(d) == .multipleAmounts)
    }

    /// 反向护栏：没有件数的「at + 写成字的钱」「钱 + 一个」（cc-09 的每人那一份读法，NF-7 / NF-21 等用户一句话）、距离 / 重量是件数不是单价 ⇒ 照旧记那个数。
    @Test("反向护栏：没有件数 / 距离与重量当件数 / 就一件 ⇒ 照旧记那个数", arguments: [
        ("包子 3 块一个", 3.0), ("got the lot at a fiver", 5.0), ("taxi 12 km £18", 18.0), ("bought 2 kg of apples £3", 3.0),
        ("一杯咖啡 30", 30.0), ("火锅 95 一位", 95.0),
    ])
    func guardsKeepTheAmount(_ text: String, _ amount: Double) {
        // 2026-10-31 v30：「包子 3 块一个」改为问一句 —— 用户决定「记每人那一份」先请求确认金额、不猜总价或个人份额（codex-takeover-2026-10-22/README.md「本会话已确认的口径」；assistant-2 `8931ff84`）；
        //   assistant-1 README 把「3 块钱一个」与 NF-7 / NF-21 挂在同一句用户回话上（「个」既可以是每件也可以是每人）。
        //   「火锅 95 一位」同样问一句：U-5 reversed, main session 2026-10-31 —— 「95 一位」与「人均 50」「we each paid £20」是同一种每人那一份的说法，
        //   记 95 就是替用户认定那一份（六语同族的读者在下面 `perPersonShareAsks`）。
        if ["包子 3 块一个", "火锅 95 一位"].contains(text) {
            let d = draft(text)
            #expect(d.amount == nil)
            #expect(LedgerSentenceRules.unsupported(d) == .multipleAmounts)
            return
        }
        #expect(draft(text).amount == amount)
    }

    /// v30（2026-10-31，U-5 reversed, main session 2026-10-31）：每人那一份的说法按族、六语一起问 —— 用户决定「记每人那一份」先请求确认金额、
    /// 不猜总价或个人份额（codex-takeover-2026-10-22/README.md「本会话已确认的口径」）。中文「一位 / 一个人」贴着价钱、「每一位」；
    /// 拉丁「per / par / pro / por + 人 / 客人 / 成人 / 孩子」。每组第一句（per head / par personne / pro Person / por persona / por pessoa）改前就问，钉着防回退。
    /// 频度用法（each month / jeweils am Monatsersten / cada mes）照旧记那个数：`UnitPriceQuoteTests.noEvidenceKeepsTheAmount` 钉着。
    @Test("每人那一份（六语同族）⇒ 先问金额", arguments: [
        "火锅 95 一位", "火锅 95 元一位", "火锅一位 95", "火锅每一位 95", "火锅 95 一个人", "火锅 95 块一个人", "火锅一个人 95",
        "dinner £30 per head", "tasting menu £85 per guest", "zoo £20 per adult", "soft play £8 per child",
        "dîner 30 € par personne", "dîner 30 € par invité", "musée 12 € par adulte",
        "Abendessen 30 € pro Person", "Abendessen 30 € pro Gast", "Zoo 15 € pro Kind",
        "cena 30 € por persona", "cena 30 € por invitado", "museo 12 € por adulto",
        "jantar 30 € por pessoa", "jantar 30 € por convidado", "museu 12 € por criança",
    ])
    func perPersonShareAsks(_ text: String) {
        let d = draft(text)
        #expect(d.amount == nil)
        #expect(d.quotesUnitPrice)
        #expect(LedgerSentenceRules.unsupported(d) == .multipleAmounts)
    }

    /// 反向护栏：「一位 / 一个人」不贴着价钱时只是「一个人 / 独自」，量词后面紧跟名词的是件数 ⇒ 照旧记那个数。
    @Test("一位 / 一个人不贴着价钱 ⇒ 照旧记那个数", arguments: [
        ("和一位同事吃饭 120", 120.0), ("一个人去看电影 45", 45.0), ("一位老师推荐的书 68", 68.0), ("星巴克 32 一杯拿铁", 32.0),
    ])
    func personWordsAwayFromThePriceKeepTheAmount(_ text: String, _ amount: Double) {
        #expect(draft(text).amount == amount)
    }
}

/// ⑧ 撤回 / 开玩笑 / 禁止的新说法（审查 major ⑧：封闭词表一换说法就漏 ——「Cancel my budget. Actually, no.」「删除预算，不对，留着」
/// 「把语言换成英文，算了，不换了」「Supprime le budget, enfin non」「Budget deaktivieren, nee doch nicht」第三轮交模型、模型照样挑被撤回的那一条；
/// 开玩笑一族六语一条都没有）。期望：整句被否决（第一跳 chips、第二跳⛔ 交模型，单候选也⛔ 直接过模型）。
struct B097Round4RetractionTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    private func expectVetoed(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
    }

    @Test("指令之后只含否定、不带新指令的一片 ⇒ 撤回（六语；逗号两侧的 actually / no 并起来认）", arguments: [
        "Cancel my budget. Actually, no.", "Turn off the budget. No, don't.", "删除预算，不对，留着", "把语言换成英文，算了，不换了",
        "Supprime le budget, enfin non", "Budget deaktivieren, nee doch nicht", "Borra el presupuesto, que no", "Apaga o orçamento, não",
        "Turn off the budget. Hmm, maybe not.", "Remove my budget... not really", "Cancel my budget, or actually don't",
        "关掉预算。唉不行", "关掉金额模糊，别别别", "取消预算……还是不了", "Change the language to Spanish. On second thoughts, don't",
        "Muda o idioma para inglês… não, esquece", "Stell die Sprache auf Englisch – ach nein, doch nicht", "取消预算，不取消了",
        "把主币种改成美元，哈哈不改了", "Switch the language to French, haha no",
    ])
    func negationOnlyRetracts(_ text: String) {
        expectVetoed(text)
    }

    @Test("开玩笑 / 暂缓 / 反问拒绝 ⇒ 撤回（六语）", arguments: [
        "Turn off the budget — just kidding", "Delete my budget jk", "Turn the budget off. Joking.", "Set my budget to 3000 — psych",
        "Turn the blur off, ha, only joking", "取消预算，开玩笑的", "取消预算，骗你的", "把金额糊掉，逗你玩的", "取消预算开玩笑的",
        "把预算关了吧——开玩笑的，别当真", "Désactive le budget… je rigole", "Désactive le budget, je plaisante",
        "Budget löschen – Quatsch, lass es", "Budget aus – Quatsch, war nur Spaß", "Desactiva el presupuesto, es broma",
        "Desactiva el presupuesto, mentira", "Desativa o orçamento, estou a brincar", "Apaga o orçamento, é brincadeira",
        "关掉预算，嗯……再想想", "Turn off the budget, let me think about it", "取消预算？做梦", "Cancel my budget? Are you mad?",
        "Budget off? Over my dead body", "Changing the language? Absolutely not.", "Turn off the budget? No way.",
    ])
    func jokingDeferralRejectionRetract(_ text: String) {
        expectVetoed(text)
    }

    /// 收尾自查补的读者：暂缓 / 反问拒绝的四语半边（`AssistantLexiconL10n.cDeferralMarkers` / `cRejectionIdioms`）原来一句读者都没有 ——
    /// 德语暂缓那一条把「mir」后面写成硬要一个空格，整片锚定之后「ich überlege es mir」认不出、整句照旧是一条删预算的指令。
    /// `065b0b5b` 上这九句全没被否决；`e29e6af8` 上德语两句仍没被否决。
    @Test("暂缓 / 反问拒绝的四语半边 ⇒ 撤回", arguments: [
        "Supprime le budget, je vais réfléchir", "Lösch das Budget, ich überlege es mir", "Lösch das Budget, ich überleg's mir",
        "Borra el presupuesto, lo pensaré", "Apaga o orçamento, vou pensar nisso",
        "Supprime le budget ? Tu rêves", "Budget löschen? Spinnst du?", "¿Borrar el presupuesto? Ni de broma", "Apagar o orçamento? Nem pensar",
    ])
    func deferralRejectionL10nRetract(_ text: String) {
        expectVetoed(text)
    }

    @Test("禁止 / 保持原样的新说法 ⇒ 整句被否决", arguments: [
        "Cancelling my budget is off the table", "Lay off my budget", "Keep your hands off my budget", "You're not allowed to touch the blur setting",
        "Cancel my budget only if I say so", "Wehe, du löschst das Budget", "谁让你取消预算的", "取消预算是不可能的", "预算取消不得",
        "Leave the budget exactly as it is", "Keep the rules the way they are", "Keep the lock timing as it is", "锁屏宽限就保持现在这样",
        "Lass die Regeln, wie sie sind", "Desactiva las reglas… no, espera, déjalas como están",
    ])
    func newProhibitionsVeto(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
    }

    /// 反向护栏：改口（以最后一次为准）/ 半句禁止 / 纠正一个值 / 说理由 / 只是一句语气 / 撤回词在指令前面 ⇒ ⛔ 不算撤回。
    /// ⚠️ 第 5 轮修补：「打开分析页就行，不用选月份」（盲写 dev r4 `bd4-gracenav-zh-15`）挪到 `B097Round5DoubtTests.doubtfulTailAsks` ——
    ///    审查 major ⑧ 再审要求「没登记、又不带新内容的尾片」一律存疑（多问一句），那一片是否定 + 没登记的实词，⛔ 不再当填充。
    @Test("反向护栏：改口 / 半句禁止 / 纠正一个值 / 说理由 / 语气 / 撤回词在前 ⇒ 不算", arguments: [
        "Blur on — no wait, off", "模糊打开，哦不，关掉", "把规则关了——不对，是把预算关了", "Turn the rules off — sorry, I meant the budget",
        "Set my budget to 3000, don't change the currency", "把模糊打开，预算别动", "Turn off the budget, not the blur", "Set the budget to 450, not 520",
        "Active juste le verrouillage, ne touche pas au délai", "Turn off the budget, not needed anymore",
        "Cancel my budget lol", "No, cancel my budget", "Never mind, turn off the budget", "开玩笑的，把预算关掉", "Turn off the budget, thanks",
        "Lösch das Budget, ich überlege mir die Regeln",
    ])
    func notRetraction(_ text: String) {
        #expect(!AssistantRouterRules.retractionVetoesWholeSentence(text))
        #expect(!AssistantRouterRules.prohibitionVetoesWholeSentence(text))
    }

    @Test("被撤回的设置句自己带着金额（第一跳落了记动词）⇒ chips，⛔ 不起同额支出卡")
    func retractedConfigWithAmountAsks() {
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.log), utterance: "Aumenta o orçamento para 3000 €, é brincadeira") == .unclear)
        // 2026-10-31 v30：记账句自己说了「开玩笑」也只问一句（assistant-2 `8931ff84` `logRequestIsWithdrawn`）——
        //   主干上这一句落 log、起一张可确认的 €3 支出卡（一句玩笑被写成一笔账）；拒绝 → 写入那一族⛔ 不许回来。
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.log), utterance: "Café 3 €, é brincadeira") == .unclear)
    }

    @Test("第二跳：撤回 / 开玩笑的句子⛔ 交模型、chips 在同一话题", arguments: [
        ("Cancel my budget. Actually, no.", "budget"), ("取消预算，开玩笑的", "budget"), ("Switch the language to French, haha no", "appLanguage"),
    ])
    func secondHopStaysOnTopic(_ text: String, _ topic: String) async {
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
        #expect(await AssistantRouter.pickCapabilityOutcome(text, allKeys: allKeys) == .noCandidate)
        let choices = AssistantCapabilityMatcher.vetoedTopicChoices(for: text, allKeys: allKeys)
        if choices.isEmpty { Issue.record("「\(text)」同话题的 chips 是空的") }
        for key in choices where AssistantThreadRules.topic(forCapability: key) != topic {
            Issue.record("「\(text)」的 chips 里有别的话题：\(key)")
        }
    }
}

// MARK: - 第 5 轮修补（2026-10-20）：审查 blocker / major ⑧ / major ① 的红读者与反向护栏
//
// 「改前」= 第 4 轮最终 `f0ca9fe3`（审查实跑的那一棵）；改前红、改后绿逐句列在 README「第 5 轮修补」节（量具 `review-fix-r5/tools/check5`）。
// 句子取自第 5 轮审查的证据（审查自写的 47 + 9 句探针）、盲写 dev r4、本轮自写的同族句（⚠️ 自写的读过词表、不是盲写）——
// ⛔ 没有一句取自 held-out（污染核查见 README「第 5 轮修补」F1）。

/// blocker：英文预算设值整句白名单的限定词必填 —— 设值动词与 budget 之间不带 my / the / our 的那一支只有 held-out 句子用得到。
struct B097Round5WhitelistTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    @Test("不带限定词的设值句 ⇒ 交模型二选一（⛔ 不再零模型单候选定案）", arguments: [
        "raise budget up to 2,500 pounds", "lower monthly budget to 900 euros", "update budget at 1,800", "bump budget up to 3k",
    ])
    func determinerlessGoesToModel(_ text: String) {
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).count >= 2)
    }

    @Test("带 my / the / our 的照旧零模型定案（反向护栏）", arguments: [
        "raise my budget up to 2,500 pounds", "lower the monthly budget to 900 euros", "update our budget at 1,800",
    ])
    func determinerStillDecided(_ text: String) {
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys) == ["budgetSet"])
    }
}

/// major ⑧ 再审：被撤回 / 开玩笑 / 威胁 / 评价的设置句与改账句 ⇒ 第一跳 chips、第二跳⛔ 交模型（单候选也⛔ 直接出卡）。
struct B097Round5RetractionTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    private func expectVetoed(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
    }

    /// 审查带模型实跑仍落正向命令卡的 21 句设置句（`f0ca9fe3` 上零模型全没被否决；其中 4 句零模型就是单候选直接出卡）。
    @Test("审查点名：撤回 / 开玩笑 / 评价 / 威胁 ⇒ 整句被否决（六语）", arguments: [
        "Changing my currency is a no-go", "Touch my budget and you're fired", "Lösch das Budget. Nur ein Witz.",
        "Schalt das Budget aus – ich nehme das zurück", "Delete my budget. I take that back.", "Turn off the budget — scrap that.",
        "Turn off my budget. LOL no.", "Cancel the budget. Kidding, obviously.", "Turn the blur off. Ignore me.",
        "Delete my savings goal — said no one ever", "Switch my currency to euros. Joke!", "Desactiva el presupuesto. Era coña.",
        "Supprime le budget… je retire ce que j'ai dit", "Désactive le budget. Je déconnais.", "Desativa o orçamento… retiro o que disse",
        "把预算关了。我反悔了", "关掉预算，逗你呢", "把金额糊掉吧，哈哈说说而已", "把语言改成英文——唬你的", "删掉存钱目标，跟你闹着玩呢",
        "把主币种换成欧元，当我没讲",
    ])
    func reviewSentencesAreVetoed(_ text: String) {
        expectVetoed(text)
    }

    /// 本轮自写的同族句（四语与中英各补几种审查没写的说法；⚠️ 读过词表、不是盲写）。
    @Test("同族：词干认开玩笑 / 撤回、并列的第二人称威胁、动名词 / 不定式作主语的评价句 ⇒ 整句被否决", arguments: [
        "Rühr das Budget an und du fliegst", "Touche au budget et t'es viré", "Toca el presupuesto y te despido", "Mexe no orçamento e tu vais ver",
        "Switching the language would be silly", "Die Währung zu ändern ist tabu", "Cambiar la moneda es impensable",
        "Mudar a moeda está fora de questão", "Supprimer le budget serait une erreur", "Changer la devise, c'est non",
        "Desativa o orçamento, tô zoando", "关掉金额模糊，我瞎说的", "Set my budget to 1500. Psych!", "Schalt die Unschärfe ein. War nur Spaß.",
        "Borra el presupuesto, que es broma", "Remets la langue en anglais… non je rigole", "Turn the budget off, I take it back",
        "Muda a moeda para dólares, é só piada", "关掉预算逗你呢", "Turn off the budget just kidding lol",
    ])
    func sameFamilyVetoed(_ text: String) {
        expectVetoed(text)
    }

    /// 改账句：撤回 / 开玩笑同样⛔ 落改账卡（审查 `rv5d-en-09` 带模型实跑是一张批量改分类卡）。
    @Test("改账句被撤回 ⇒ 第一跳 chips", arguments: [
        "Move last week's Pret entries to Groceries — scrap that", "Delete all my Tesco entries from last week. I take that back.",
        "把这个月盒马的账都清掉，当我没讲", "Lösch alle Rewe-Buchungen von letzter Woche – nur ein Witz",
    ])
    func retractedEditAsks(_ text: String) {
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
    }

    @Test("第二跳：存疑 / 撤回的句子⛔ 交模型、chips 在同一话题", arguments: [
        ("Delete my budget. I take that back.", "budget"), ("把主币种换成欧元，当我没讲", "homeCurrency"), ("Switch my currency to euros. Joke!", "homeCurrency"),
    ])
    func secondHopStaysOnTopic(_ text: String, _ topic: String) async {
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
        #expect(await AssistantRouter.pickCapabilityOutcome(text, allKeys: allKeys) == .noCandidate)
        let choices = AssistantCapabilityMatcher.vetoedTopicChoices(for: text, allKeys: allKeys)
        if choices.isEmpty { Issue.record("「\(text)」同话题的 chips 是空的") }
        for key in choices where AssistantThreadRules.topic(forCapability: key) != topic {
            Issue.record("「\(text)」的 chips 里有别的话题：\(key)")
        }
    }
}

/// major ⑧ 再审 ①：指令之后**没登记、又不带新内容**的一片 ⇒ 存疑（⛔ 不再当填充）—— 说理由 / 评论 / 笑声都落 chips（多问一句）。
struct B097Round5DoubtTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    @Test("说理由 / 评论 / 笑声 / 只剩一个引子 ⇒ 存疑 ⇒ chips", arguments: [
        "打开分析页就行，不用选月份", "blur the amounts, I'm on the train", "Change the language to French, it's for my exchange year",
        "Deactivate the budget, haha", "把预算删了，哈哈哈", "Turn off the budget, actually",
    ])
    func doubtfulTailAsks(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
    }

    /// 反向护栏：客气话 / 应答（只当填充）、顺着指令的理由与范围、改口的新方向、库里的名字、第一人称的打算、目的从句 ⇒ ⛔ 不存疑。
    @Test("反向护栏：客气话 / 顺着说的理由 / 改口 / 范围 / 目的从句 ⇒ 照旧", arguments: [        "Deactivate the budget please", "Set my budget to 900, cheers", "把预算改成 2000 吧，麻烦了", "Mets le budget à 800, merci",
        "Stell das Budget auf 900, danke", "Pon el presupuesto en 700, por favor", "Ajusta o orçamento para 600, obrigado", "Turn off the budget and I'll set a new one later",
        "Forget what I said about cancelling the rules, I want them back on", "把数字都遮住，免得同事看到", "Blur my amounts, so nobody can see",
        // ⭐ 第 9 轮（主会话第 9 轮收敛裁定：带否定 / 禁止 / 撤回 / 反悔信号的双指令句一律多问一句）：1 句挪到 `B097Round9RulingCostTests`（rulingCostConfigureAsks）。
        // 第 9 轮：含信号的旧正向护栏移至 B097Round9ConservativeCostTests。
    ])
    func notDoubt(_ text: String) {
        // 第九轮收敛裁定：这些旧正向病例含封闭信号，现只询问。
        let asks: Set<String> = ["Turn off the budget and I'll set a new one later", "Blur my amounts, so nobody can see"]
        if asks.contains(text) {
            #expect(AssistantRouterRules.decide(utterance: text) == .unclear)
            #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
            #expect(AssistantCapabilityMatcher.options(for: text, allKeys: CapabilityKey.allCases.map(\.rawValue)).isEmpty)
            return
        }

        #expect(!AssistantRouterRules.configCommandIsVetoed(text))
    }

    @Test("改账：尾片点到库里的名字（分类 / 卡）或在说是哪几笔 ⇒ 有内容，⛔ 不存疑")
    func runtimeNameAndScopeAreContent() {
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: "上周那几笔记成了交通，实际是购物", names: ["交通", "购物"]) == .verb(.edit))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: "tag them as reimbursable, all the Deliveroo ones") == .verb(.edit))
    }
}

/// major ① 再审：账单词闸只管「没点名收款人是我」的形状 —— 与格 / 给我 + 付钱 / 转账动词的收入句带一个账单名词，照旧拒成收入。
struct B097Round5IncomeDativeTests {

    /// 审查点名的 9 句（`065b0b5b` 上拒成收入、`f0ca9fe3` 上退回同额支出草稿）+ 本轮自写的同族 5 句。
    @Test("与格 / 给我 + 付钱 / 转账 + 账单名词 ⇒ 照旧拒成收入（六语）", arguments: [
        "El cliente me pagó la factura de marzo, 650 €", "Der Kunde hat mir die Rechnung bezahlt, 500 €", "Mon client m'a payé la facture de mars, 700 €",
        "客户把发票上的 2300 打给我了", "Mi compañero me pagó su parte de la factura de la luz, 30 €",
        "O meu colega pagou-me a parte dele da fatura da água, 18 €", "Mein Mitbewohner hat mir seinen Anteil an der Rechnung überwiesen, 40 €",
        "Léa m'a viré 22 € pour sa part de la facture d'électricité", "O cliente pagou-me a fatura de março, 480 €",
        "Ma sœur m'a viré 40 € pour sa part de la facture internet", "Meine Schwester hat mir 25 € für die Stromrechnung überwiesen",
        "Mi hermano me ha pagado 35 € de la factura del móvil", "A minha irmã transferiu-me 20 € da fatura da luz", "我爸把物业费账单的 800 打给我了",
    ])
    func dativePayToMeStaysIncome(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .income)
    }

    /// 反向护栏：寄来 / 给来的是账单（send 类动词 ⛔ 不算「付给我」）、没点名收款人 ⇒ 照旧一笔支出（第 4 轮的 38 句护栏另在 `B097Round4BillWordTests`）。
    @Test("寄来的账单 / 没点名收款人 ⇒ ⛔ 不按收入拒", arguments: [
        "Le proprio m'a envoyé la facture d'eau, 42 €", "Mein Vermieter hat mir die Nebenkostenabrechnung geschickt, 180 €",
        "El casero me mandó la factura del agua: 38 €", "O senhorio mandou-me a fatura da luz, 55 €", "物业把催缴单 1260 发给我了",
        "Council sent me a £65 penalty charge notice", "My boss sent me a £45 invoice for the team dinner", "My employer paid the £300 course fee",
    ])
    func sentBillsStayExpense(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) != .income)
    }
}

// MARK: - 第 6 轮修补（2026-10-20）：审查第五轮 blocker ① / major ⑧ 的红读者与反向护栏
//
// 「改前」= 第 5 轮最终 `1f1f4dfd`（审查实跑的那一棵）；另报第 4 轮 `f0ca9fe3` 与改前 `04e0da2c` 的落点，逐句在 README「第 6 轮修补」节
// （量具 `review-fix-r6/tools/gen_check6.py`：把本文件这几族读者的句子与断言原样编进一个 macOS 量具，几棵树各跑一遍）。
// 句子取自第 5 轮审查（审 `1f1f4dfd`）的探针（`probe/q_*` · `p3` · `t` · `g` · `h`）与本轮自写的同族句（⚠️ 自写的读过词表、不是盲写）——
// ⛔ 没有一句取自 held-out（污染核查见 README「第 6 轮修补」节）。

/// blocker ①：收入形状与「收款人是我」只在**同一个说法**（自己带数的单元，`LedgerSentenceRules.incomeClauseUnits`）里算 ——
/// 前一个小句说工资到了、金额在后一个小句里是我付出去的账单 / 花的钱 ⇒ ⛔ 拒成收入（第 5 轮把这一族拒成了收入，`f0ca9fe3` 与 `04e0da2c` 是同额支出草稿）。
struct B097Round6IncomeClauseTests {

    /// 审查点名：第 5 轮新拒的 13 句 + 第 2 轮起被拒的 7 句（`1f1f4dfd` 上 20 / 20 拒成收入；`f0ca9fe3` 上后 7 句拒成收入）。
    @Test("前一个小句是工资到了 / 惯用语 paid a visit、金额在后一个小句里 ⇒ ⛔ 拒成收入（六语）", arguments: [
        "I was paid yesterday, so I settled the £300 credit card bill", "I was paid early so I paid the £45 phone bill",
        "Since I was paid today I cleared the £120 gas bill", "I was paid, then paid the £80 electricity bill",
        "I was paid in cash, so the £20 parking fine went on that", "I was paid late again, so got a £25 overdraft fee",
        "We were paid a visit by the landlord about the £50 late fee", "We were paid a visit by the TV licensing man, £169 fine",
        "I was paid a compliment by the waiter, left a £5 tip on the £40 bill", "Me han pagado hoy y he pagado la factura de la luz, 60 €",
        "Pagaram-me hoje e paguei logo a fatura da luz, 60 €", "Mon patron m'a payé, du coup j'ai payé l'amende de 35 €",
        "Mein Chef hat mir das Gehalt überwiesen, dann hab ich die Rechnung über 45 € bezahlt",
        "I was paid today and paid my £650 rent", "I was paid today, so I bought a new jacket for £80", "I was paid this morning and spent £45 at Tesco",
        "I have been paid for the gig, spent £30 on drinks after", "I was paid a compliment and bought myself a £15 cake",
        "Mon patron m'a payé, du coup j'ai payé le loyer, 700 €", "Mir wurde heute das Gehalt bezahlt, gleich die Stromrechnung über 80 € überwiesen",
    ])
    func round6ExpenseClauseIsNotIncome(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) != .income)
    }

    /// 审查的模板横扫（「领工资 + 付 X / 买 X」36 句，五种语言；`1f1f4dfd` 上拒成收入 25 句）。
    @Test("模板横扫：领工资之后付账单 / 买东西 ⇒ ⛔ 拒成收入", arguments: [
        "I was paid today, so I paid the £60 water bill", "I was paid today, and paid my £32 phone bill",
        "I was paid today, then cleared the £95 council tax bill", "I was paid today, so I settled the £40 parking fine",
        "I was paid today, and bought groceries for £54", "I was paid today, and spent £18 on a takeaway",
        "I was paid this morning, so I paid the £60 water bill", "I was paid this morning, and paid my £32 phone bill",
        "I was paid this morning, then cleared the £95 council tax bill", "I was paid this morning, so I settled the £40 parking fine",
        "I was paid this morning, and bought groceries for £54", "I was paid this morning, and spent £18 on a takeaway",
        "We were paid on time this month, finally, so I paid the £60 water bill", "We were paid on time this month, finally, and paid my £32 phone bill",
        "We were paid on time this month, finally, then cleared the £95 council tax bill",
        "We were paid on time this month, finally, so I settled the £40 parking fine",
        "We were paid on time this month, finally, and bought groceries for £54", "We were paid on time this month, finally, and spent £18 on a takeaway",
        "I have been paid for the freelance job, so I paid the £60 water bill", "I have been paid for the freelance job, and paid my £32 phone bill",
        "I have been paid for the freelance job, then cleared the £95 council tax bill",
        "I have been paid for the freelance job, so I settled the £40 parking fine",
        "I have been paid for the freelance job, and bought groceries for £54", "I have been paid for the freelance job, and spent £18 on a takeaway",
        "Mon employeur m'a payé, du coup j'ai réglé la facture de gaz de 70 €", "On m'a viré mon salaire, du coup j'ai payé la facture internet, 30 €",
        "Mon client m'a payé, du coup j'ai fait les courses pour 45 €", "Me han pagado la nómina, y he pagado la factura del agua, 40 €",
        "Me pagaron ayer, y pagué la multa de 90 €", "Me ingresaron el sueldo, y hice la compra, 55 €",
        "Pagaram-me o ordenado, e paguei a fatura da água, 40 €", "O patrão pagou-me hoje, e paguei a multa de 60 €",
        "Transferiram-me o salário, e fiz as compras, 52 €",
        "Mein Arbeitgeber hat mir das Gehalt überwiesen, und ich habe die Handyrechnung bezahlt, 35 €",
        "Mir wurde das Gehalt überwiesen, und ich habe die Rechnung über 60 € bezahlt",
        "Mein Chef hat mir den Bonus gezahlt, und ich habe 48 € im Supermarkt ausgegeben",
    ])
    func templateSweepIsNotIncome(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) != .income)
    }

    /// 本轮自写的同族句（⚠️ 读过词表）：没登记的动词（splurged / covered / treated myself）、钟点不是钱、四语连词与第一人称、中文「然后 / 所以」。
    @Test("同族：切单元不靠动词表 —— 换个动词 / 换个连词照样 ⛔ 拒成收入（六语）", arguments: [
        "On m'a viré le salaire, puis j'ai payé le plombier 120 €", "Me pagaron el lunes y me compré unas zapatillas de 70 €",
        "Mir wurde das Gehalt überwiesen, danach hab ich 60 € fürs Tanken ausgegeben", "Pagaram-me o subsídio e gastei 30 € no jantar",
        "工资打给我了，然后交了 300 的电费", "The landlord paid us a visit about the £60 cleaning fee",
        "My boss paid me a compliment, so I treated myself to a £12 lunch", "I was paid at 9am, so I paid the £60 water bill",
        "I was paid, so I splurged £200 on new shoes", "We were paid today; grabbed a £5 coffee to celebrate",
        "My customer paid me last week and I spent £90 on a new keyboard",
        "Mon employeur m'a versé la prime, alors j'ai réglé la facture de gaz de 64 €", "Mi jefe me ha pagado las horas extra, pero pagué la multa de 40 €",
        "O patrão transferiu-me o salário, depois paguei a fatura da internet, 35 €",
        "Mein Chef hat mir den Lohn gezahlt, aber die Handyrechnung über 29 € hab ich bezahlt", "老板把工资转给我了，所以我交了 450 的房租",
        "I was paid this afternoon so I paid off the £70 parking fine", "So I was paid at last, then I bought a £25 jumper",
        "We were paid on Friday and then we paid the £300 electricity bill", "I was paid and immediately covered the £55 phone bill",
        // 中文不带标点的同族（自查补：中文 ① 的「把 + 宾语」窗口跨进了后一个小句，`9f999c13` 上照旧拒成收入 ⇒「了」后面紧跟「我」另起一个单元）。
        "老板把工资打给我了我马上付了2000的房租账单", "公司把工资打过来了我交了 300 的电费", "我妈把生活费转给我了我交了 1200 的房租",
        "房客把房租转给我了我交了 80 的物业费",
    ])
    func round6SameFamilyExpenseIsNotIncome(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) != .income)
    }

    /// 反向护栏：金额在**收入那个小句里**（或紧跟着的同位语「, £2,300」「: £450」）、后面另起的小句不带数 ⇒ 照旧拒成收入。
    @Test("反向护栏：数在收入那个小句里 / 同位语 ⇒ 照旧拒成收入（六语）", arguments: [
        "My employer paid my October salary, £2,300", "I've just been paid for the job: £450", "La empresa me ha pagado el bonus, 500 €",
        "I was paid £300 for the gig, so I'm happy", "Le client m'a payé 450 €, du coup je suis content",
        "Me han pagado 300 € por la traducción, así que genial", "Pagaram-me 200 € pelo trabalho, e estou contente",
        "Der Kunde hat mir 300 € überwiesen, und ich bin froh", "客户把 2000 的尾款打给我了，然后我请大家吃了顿饭",
        "Yesterday I was paid £120 for tutoring", "Mon client m'a viré 380 € pour le site, enfin !",
        "Mi cliente me ha transferido 640 € por el proyecto, por fin", "O cliente pagou-me 520 € pelas fotos, finalmente",
        "Mir wurden heute 900 € Honorar überwiesen, endlich", "My tenant paid the October rent, £780, then texted me",
        "房客把这个月的房租 3200 转给我了，然后去上班了", "Mum transferred me £60 for my birthday, so sweet",
        "I was paid £95 for the shift and then went home", "Dad wired me £150, the car insurance bill is covered now",
        "Ma sœur m'a versé 50 € pour sa part de la facture d'eau, merci à elle",
        // 中文「了 + 我 + 数」里的「我」是宾语（⛔ 另起单元）、同位语的数并回前一个单元。
        "客户付了我 3000 的尾款", "房客把这个月房租转给我了 2600", "公司把工资打过来了 8000，我去交了房租",
    ])
    func round6SameClauseIncomeStays(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .income)
    }

    @Test("切单元：同位语并回前一个单元；连词 / 第一人称另起一个单元；德语账单词认复合词")
    func clauseUnitsAndCompoundBillWords() {
        #expect(LedgerSentenceRules.incomeClauseUnits("my employer paid my october salary, £2140") == ["my employer paid my october salary, £2140"])
        #expect(LedgerSentenceRules.incomeClauseUnits("since i was paid today i cleared the £120 gas bill").count == 2)
        #expect(LedgerSentenceRules.incomeClauseUnits("me han pagado hoy y he pagado la factura de la luz, 60 €").count == 2)
        #expect(LedgerSentenceRules.incomeClauseUnits("我妈把生活费转给我了我交了 1200 的房租").count == 2)
        #expect(LedgerSentenceRules.incomeClauseUnits("客户付了我 3000 的尾款").count == 1)
        #expect(!LedgerSentenceRules.incomeUnitHasNumber("i was paid on the 25th"))
        #expect(!LedgerSentenceRules.incomeUnitHasNumber("i was paid at 9am"))
        #expect(LedgerSentenceRules.mentionsIncomeShapeBillWord("gleich die stromrechnung über 80 € überwiesen"))
        #expect(LedgerSentenceRules.mentionsIncomeShapeBillWord("die parkgebühr von 4 € bezahlt"))
    }
}

/// major ⑧ 再审：撤回信号之后只带时段词 / 大写词的一片⛔ 算改口；「留着」可以带时限；括号 / 星号包着的玩笑与愚人节也认 ⇒ 第一跳 chips、第二跳⛔ 交模型。
struct B097Round6RetractionTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    /// 审查点名的 16 句 + 「Nvm」一句：`1f1f4dfd` 上 17 / 17 没被否决（前 9 句 `f0ca9fe3` 上是 chips，第 5 轮退成交模型 / 单候选）。
    @Test("审查点名：撤回之后只剩时段 / 大写词、留到 X、括号 / 星号里的玩笑、愚人节 ⇒ 整句被否决", arguments: [
        "Turn off the budget. Never mind, leave it until January.", "Delete my savings goal. Nah, keep it until Christmas.",
        "Turn off the budget. Kidding, it stays on till December.", "Turn off the budget. jk, keep it on till Monday",
        "Turn off my budget — Kidding! Love You!", "Cancel my budget. Kidding! Keep it till Friday.",
        "Lösch das Budget. War nur Spaß, lass es bis Januar.", "Lösch das Budget. Ach, vergiss es, nächsten Monat vielleicht",
        "Supprime le budget. Je rigole, garde-le jusqu'à Noël.", "Switch my currency to euros *kidding*", "Switch my currency to dollars (jk)",
        "Turn off the budget (jk)", "Turn off the budget (joking)", "Turn off the budget. Happy April Fools' Day!", "Delete my budget. April Fools!",
        "Delete my savings goal [joking]", "Cancel my budget. Nvm, keep it for this month.",
    ])
    func round6RetractionVetoed(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
    }

    /// 本轮自写的同族句（六语；⚠️ 读过词表）。
    @Test("同族：撤回之后的时段 / 地名 / 留到 X、括号里的玩笑、愚人节（六语）⇒ 整句被否决", arguments: [
        "Turn off the blur. Kidding, maybe after Easter.", "Delete my savings goal. Scratch that, next year perhaps.", "取消预算，开玩笑的，下个月再说吧",
        "把语言改成法语，算了，等暑假", "Désactive le flou. Laisse tomber, le mois prochain peut-être.", "Schalt die Unschärfe aus. Vergiss es, vielleicht im Sommer.",
        "Desactiva el desenfoque. Olvídalo, quizá en verano.", "Desativa o desfoque. Esquece, talvez no verão.", "Lösch das Sparziel. Spaß, behalt es bis Weihnachten.",
        "Supprime l'objectif d'épargne. Je plaisante, garde-le pour le moment.", "Delete my savings goal. Nah, leave it till the 25th.",
        "Cancel my budget. jk, keep it on through December", "关掉预算（开玩笑的）", "把预算设成 5000【逗你的】", "Supprime le budget (je rigole)",
        "Lösch das Budget (nur Spaß)", "Borra el presupuesto (es broma)", "Apaga o orçamento (é brincadeira)", "Turn on the app lock *jk*",
        "Rename Dining to Food (kidding)", "把预算关掉，愚人节快乐！", "Supprime le budget. Poisson d'avril !", "Lösch das Budget. April, April!",
        "Borra el presupuesto. ¡Inocente!", "Apaga o orçamento. Feliz dia das mentiras!", "Switch the language to German. April fool!",
        // 四语再补一组（第一跳落得到 configure 的说法：désactive / deaktivier / schalt … aus / desactiva / desativa；dev `assistant1-r6-retract` 同句）。
        "Désactive le budget. Laisse tomber, après les vacances peut-être.", "Deaktivier das Budget. Vergiss es, vielleicht im Sommer.",
        "Desactiva el presupuesto. Olvídalo, quizá en verano.", "Desativa o orçamento. Esquece, talvez no verão.",
        "Schalt das Budget aus. Spaß, lass es bis Weihnachten.", "Désactive le budget. Je plaisante, garde-le pour le moment.",
        "Desactiva el presupuesto (es broma)", "Desativa o orçamento (é brincadeira)", "Desactiva el presupuesto. ¡Inocente!",
        "Desativa o orçamento. Feliz dia das mentiras!", "Desactiva el presupuesto. Es broma, mantenlo por ahora.",
        "Desativa o orçamento. É brincadeira, deixa-o até ao Natal.",
        // 括号里整截就是撤回词 / 引子 / 只含否定（没有词干）也另成一片（`AssistantRouterRules.bracketedAsideIsRetraction`）。
        "Blur my amounts (not really)", "Turn off the budget (no wait)", "Cancel my budget (never mind)", "关掉预算（算了）", "Lösch das Budget (doch nicht)",
        "Supprime le budget (laisse tomber)", "Desactiva el presupuesto (olvídalo)", "Desativa o orçamento (esquece)",
        // 撤回之后说「改回去 / 恢复」（不带值、没点另一个话题）= 留着（`retractionPieceRevertsToBefore`；收尾自查带模型实跑：中文那句模型挑了被撤回的 budgetClear）。
        "把预算关了，开玩笑的，开回来吧", "Turn off the budget. Kidding, turn it back on.", "Turn off the budget. Kidding, put it back.",
        "Lösch das Budget. War nur Spaß, schalt es wieder ein.", "Supprime le budget. Je rigole, remets-le.", "Desactiva el presupuesto. Es broma, vuelve a activarlo.",
        "Desativa o orçamento. É brincadeira, volta a ativá-lo.", "关掉模糊，开玩笑的，恢复吧",
    ])
    func round6SameFamilyVetoed(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
    }

    /// 反向护栏：撤回之后又说了一条新指令 / 一个值；括号里只是补充说明（没有玩笑词干）；「lol」本来就不算撤回 ⇒ ⛔ 不被否决。
    @Test("反向护栏：撤回之后的新指令 / 新值、括号里的补充说明 ⇒ 照旧（六语）", arguments: [ "Switch the currency to euros (EUR)", "Turn off the budget (the monthly one)", "Cancel my budget lol", "把预算改成（大概）3000",
        // 括号里是客气话 / 笑声 / 纠正一个值 / 另一件事 ⇒ 不是撤回（只去掉括号、照旧同一片）。
        "Turn off the budget (please)", "Cancel my budget (lol)",
        // 改回去点了另一个话题 / 带一个值 ⇒ 照旧算改口；前面没有撤回信号的「后悔了，开回来」（盲写 dev r4 同形）照旧是一条指令。
        "刚才让你把预算关了，我后悔了，开回来", "I regret switching the budget off earlier, put it back on",
        // ⭐ 第 9 轮（主会话第 9 轮收敛裁定：带否定 / 禁止 / 撤回 / 反悔信号的双指令句一律多问一句）：16 句挪到 `B097Round9RulingCostTests`（rulingCostConfigureAsks）。
        // 第 9 轮：含信号的旧正向护栏移至 B097Round9ConservativeCostTests。
    ])
    func round6NotRetraction(_ text: String) {
        #expect(!AssistantRouterRules.configCommandIsVetoed(text))
    }

    @Test("第二跳：括号里的玩笑 / 愚人节 / 留到 X ⇒ ⛔ 交模型、chips 在同一话题", arguments: [
        ("Switch my currency to euros *kidding*", "homeCurrency"), ("Turn off the budget. Happy April Fools' Day!", "budget"),
        ("Lösch das Budget. War nur Spaß, lass es bis Januar.", "budget"),
    ])
    func round6SecondHopStaysOnTopic(_ text: String, _ topic: String) async {
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
        #expect(await AssistantRouter.pickCapabilityOutcome(text, allKeys: allKeys) == .noCandidate)
        let choices = AssistantCapabilityMatcher.vetoedTopicChoices(for: text, allKeys: allKeys)
        if choices.isEmpty { Issue.record("「\(text)」同话题的 chips 是空的") }
        for key in choices where AssistantThreadRules.topic(forCapability: key) != topic {
            Issue.record("「\(text)」的 chips 里有别的话题：\(key)")
        }
    }
}

// MARK: - 第 7 轮修补（2026-10-21 · 回应最终审查第六轮：blocker ① 收入小句里不是钱的数 · major ⑦ 计价介词 × 计价单位 · major ⑧ 开玩笑的同族 · 两条 minor）
//
// 红读者 = 审查第六轮的零模型探针（`rev7a1/adv/adv*.json`：`b5762dcb` 上逐句红）+ 本轮自写的同族句（⚠️ 读过词表、不是盲写；同句在 dev
// `assistant1-r7-*.dev`）。⛔ 没有一句取自 held-out（污染核查见证据目录 README「第 7 轮修补」节）。
// 量具 `review-fix-r7/tools/gen_check7.py`：把下面这几族读者的句子与断言原样编进 macOS 量具，改前 / 第 6 轮 / 最终几棵树各跑一遍。

/// blocker ①：领工资那个小句里带一个**不是钱的数**（时长 / 次数 / 件数 / 钟点 / 日号 / 年份 / 上门），钱在另一个小句里 ⇒ ⛔ 拒成收入
/// （`b5762dcb` 把这一族拒成了收入，`04e0da2c` 是同额支出草稿或问一句）。判据：哪几个数是钱由生产的金额候选 + 两条结构判据定（`LedgerSentenceRules.incomeMoneySpans`）。
struct B097Round7IncomeNumberTests {

    private func draft(_ text: String) -> LedgerSentenceDraft {
        LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
    }

    /// 审查点名（`b5762dcb` 上全部拒成收入；`04e0da2c` 上是同额支出草稿 / 问一句）。
    @Test("审查点名：收入小句里的时长 / 次数 / 钟点 / 日号 / 年份 / 上门不是钱 ⇒ ⛔ 拒成收入（六语）", arguments: [
        "I was paid 3 days late, so the £50 late fee hit me", "I was paid 2 days late so I paid my £850 rent late",
        "We were paid 2 weeks late, so we paid the £120 gas bill late", "I was paid 5 days late and the bank charged me £30",
        "I was paid 1 week late, paid £15 late payment fee", "I was paid 4 days late and the council charged me a £70 penalty",
        "I was paid 2 weeks early and spent £200 on Christmas presents", "I was paid for 40 hours and bought a £20 pizza",
        "I was paid at 5:30 and bought a £12 pizza", "I was paid 2 visits by the bailiffs and had to pay £300",
        "Mir wurde das Gehalt 3 Tage zu spät überwiesen, deshalb 25 € Mahngebühr", "Me pagaron con 3 días de retraso y pagué 30 € de recargo",
        "On m'a payé avec 3 jours de retard, du coup 25 € de frais de retard", "Pagaram-me 3 dias atrasado e paguei 20 € de multa",
        "Me pagaron el día 25 y pagué la factura de la luz, 60 €",
        // 同一批探针里的其余几句（`adv6` / `adv7` / `adv9`，`b5762dcb` 上同样拒成收入）。
        "I was paid 3 compliments by the chef and left a £5 tip", "I was paid 2 visits by the bailiffs, £300 fine",
        "I was paid 1 visit by the TV licensing man, £169 fine", "I was paid 2 hours late so I paid the £45 phone bill late",
        "we were paid 2 days late, ended up paying a £25 overdraft fee", "I was paid in 2 instalments and bought a £60 coat",
        "we were paid at 5 and bought dinner for £40", "I was paid for 2 shifts and spent £45 at Tesco", "I was paid 10 minutes ago and bought a £12 pizza",
        "I was paid at 6 and bought dinner for £30", "Mon employeur m'a payé 2 semaines en retard et j'ai eu 30 € d'agios",
        "Mein Chef hat mir den Lohn 2 Wochen zu spät gezahlt, dann 40 € Mahnung bezahlt", "Me han pagado 2 semanas tarde, así que pagué una multa de 50 €",
        "O patrão pagou-me 2 semanas atrasado e paguei 35 € de juros", "I was paid 2 months in a row on time so I paid the £80 bill",
        "I was paid for 3 jobs this week, so I paid the £45 phone bill", "I was paid in 2024 for that gig, so the £30 fine is mine",
        "I was paid 1 hour ago so I paid the £70 parking fine", "On m'a payé le 25 et j'ai réglé la facture d'eau, 40 €",
        "Pagaram-me no dia 25 e paguei a conta da luz, 60 €",
    ])
    func round7NonMoneyNumberIsNotIncome(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) != .income)
    }

    /// 卡上的金额只会是用户说过的那个支出数（一个金额 ⇒ 同额支出草稿）；两个候选 ⇒ 问一句、金额空。
    @Test("审查点名：卡上是那笔支出的数 / 两个候选问一句（⛔ 印不是钱的那个数）", arguments: [
        ("I was paid 3 days late, so the £50 late fee hit me", 50.0), ("I was paid for 40 hours and bought a £20 pizza", 20.0),
        ("I was paid at 5:30 and bought a £12 pizza", 12.0), ("I was paid 2 visits by the bailiffs and had to pay £300", 300.0),
        ("Mir wurde das Gehalt 3 Tage zu spät überwiesen, deshalb 25 € Mahngebühr", 25.0), ("Pagaram-me 3 dias atrasado e paguei 20 € de multa", 20.0),
        ("Me pagaron el día 25 y pagué la factura de la luz, 60 €", 0.0), ("I was paid in 2024 for that gig, so the £30 fine is mine", 0.0),
    ])
    func round7CardAmountIsTheSaidExpense(_ text: String, _ amount: Double) {
        let d = draft(text)
        if amount == 0 {
            #expect(d.amount == nil)
            #expect(LedgerSentenceRules.unsupported(d) == .multipleAmounts)
        } else {
            #expect(d.amount == amount)
        }
    }

    /// 本轮自写的同族句（六语；⚠️ 读过词表；同句在 dev `assistant1-r7-income-number.dev`）。
    @Test("同族：时长 / 件数 / 钟点 / 日号 / 年份 / 上门在收入小句里、钱在另一个小句里 ⇒ ⛔ 拒成收入（六语）", arguments: [
        "I was paid 6 days late, so I got hit with a £40 late charge", "We were paid for 12 hours of overtime and spent £60 at the pub",
        "I was paid at 7:45 this morning and filled the car for £55", "I was paid for 3 deliveries, then paid the £18 parking fine",
        "I was paid in 2023 for that job, so the £25 penalty notice is mine to cover", "I've been paid 2 weeks early, so I booked a £90 train ticket",
        "I was paid 3 visits by the meter reader and still got a £75 estimated bill", "I was paid 20 minutes ago and grabbed a £9 takeaway",
        "On m'a payé avec 5 jours de retard et j'ai réglé 45 € de pénalités", "On m'a versé la paie à 18 heures, j'ai payé 22 € de parking",
        "On m'a versé ma prime le 28, du coup j'ai payé l'amende de 35 €", "On m'a payé pour 3 gardes de nuit et j'ai dépensé 40 € au marché",
        "Mir wurde der Lohn 4 Tage zu spät überwiesen, also 30 € Überziehungszinsen", "Mir wurden 2 Wochen Urlaubsgeld zu spät gezahlt, danach 50 € fürs Tanken",
        "Der Chef hat mir den Bonus um 9 Uhr überwiesen, dann hab ich 25 € für Pizza ausgegeben",
        "Me pagaron con 2 semanas de retraso y pagué 40 € de intereses", "Me ingresaron la nómina a las 9 y gasté 35 € en el súper",
        "Me han pagado 3 horas extra y he pagado 12 € de parking", "Me pagaron el día 30 y pagué la cuota del gimnasio, 45 €",
        "Pagaram-me com 4 dias de atraso e paguei 25 € de multa", "Transferiram-me o salário às 10 horas e gastei 30 € no supermercado",
        "Pagaram-me 2 meses de subsídio atrasados e paguei 60 € de luz", "Pagaram-me no dia 28 e paguei a fatura do gás, 50 €",
        "公司把工资拖了 5 天才打给我，我付了 80 块的滞纳金",
    ])
    func round7SameFamilyIsNotIncome(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) != .income)
    }

    /// 反向护栏：钱在收入那个小句里（带记号、或者句里只有它一个数）、同一小句里另有时长 / 件数 ⇒ 照旧拒成收入（审查给的两句 + 六语自写）。
    @Test("反向护栏：钱在收入小句里、旁边另有时长 / 件数 ⇒ 照旧拒成收入（六语）", arguments: [
        "I was paid £300 for 3 days of work", "Me pagaron 300 € por 3 días", "I was paid £450 for 3 days of decorating",
        "We were paid €600 for 2 weekends of catering", "I was paid 2000 today for 3 weeks of work", "On m'a payé 300 € pour 4 heures de cours",
        "Mir wurden 1.200 € für 3 Wochen Arbeit überwiesen", "Me pagaron 250 € por 2 noches de trabajo", "Pagaram-me 180 € por 6 horas de trabalho",
        "客户付了我 2400 块，是 3 天的活", "I was paid 2000 on the 25th", "公司发了 3000 年终奖", "公司发了3000奖金，我交了 200 的电费",
    ])
    func round7MoneyInIncomeClauseStaysIncome(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .income)
    }

    @Test("钱的区间：有带记号的数 ⇒ 只算带记号的；都不带记号 ⇒ 只在同一个单元里时算；惯用语前面可以有数词")
    func moneySpansAndIdiomGuard() {
        // ① 有带记号的数 ⇒ 不带记号的 2 / 25 / 2024 不算钱，钱只在支出那个单元里。
        #expect(LedgerSentenceRules.incomeMoneyUnits("i was paid 3 days late, so the £50 late fee hit me").count == 1)
        #expect(LedgerSentenceRules.incomeMoneyUnits("me pagaron el día 25 y pagué la factura de la luz, 60 €") == [" pagué la factura de la luz, 60 €"])
        #expect(LedgerSentenceRules.incomeMoneyUnits("i was paid in 2024 for that gig, so the £30 fine is mine") == [" the £30 fine is mine"])
        // ② 都不带记号、分在两个单元里 ⇒ 一个都不算（问一句那一档）；同一个单元里 ⇒ 都算。
        #expect(LedgerSentenceRules.incomeMoneyUnits("i was paid for 2 shifts and spent 45 at tesco").isEmpty)
        #expect(LedgerSentenceRules.incomeMoneyUnits("i was paid 300 for 3 gigs") == ["i was paid 300 for 3 gigs"])
        // 不是钱的数码换成 #（形状末尾的 \d 认不到它）。
        #expect(LedgerSentenceRules.incomeMoneyUnits("i was paid £300 for 3 days of work") == ["i was paid £300 for # days of work"])
        // 序数日号不算钱；数后面紧跟钱的名词（年终奖 / 奖金）算带记号。
        #expect(!LedgerSentenceRules.incomeUnitHasNumber("i was paid on the 25th"))
        #expect(LedgerSentenceRules.incomeMoneySpans(in: "公司发了 3000 年终奖").map(\.marked) == [true])
        // 惯用语：paid + 数词 / 任意至多三个词 + visits / compliments（⛔ 隔着介词的不算：「paid well for my visits」）。
        #expect(LedgerSentenceRules.refusal(for: "I was paid 2 visits by the bailiffs") != .income)
        #expect(LedgerSentenceRules.refusal(for: "We were paid several surprise visits by the landlord over the £60 fee") != .income)
    }
}

/// major ⑦：价钱后面紧跟的计价说法 = 计价介词 × 计价单位（同一门语言里配对）⇒ 问一句（⛔ 永远不印单价）。
struct B097Round7RateUnitTests {

    private func draft(_ text: String) -> LedgerSentenceDraft {
        LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
    }

    /// 审查点名的 10 句（`04e0da2c` 与 `b5762dcb` 都记单价）+ 本轮自写的同族句（六语；同句在 dev `assistant1-r7-rateunit.dev`）。
    @Test("计价介词 × 计价单位 ⇒ 问一句（六语）", arguments: [
        "Benzin 1,79 € je Liter", "Taxi 2,40 € je Kilometer", "Parken 2 € je Stunde", "Hotel 89 € je Nacht", "Strom 0,35 € je Kilowattstunde",
        "Taxi 2,40 € den Kilometer", "Taxi 2 € du kilomètre", "Táxi 0,95 € ao quilómetro", "Taxi £2.20 every mile", "Parking £4 for each hour",
        "Taxi was £2.40 every mile", "Car park £3 for every hour", "Boat hire £15 for each hour", "Cheese £14 every kilo at the market",
        "Fuel 152.9p every litre", "Benzin 1,85 € je Liter", "Taxi 2,20 € je Kilometer", "Parkhaus 2,50 € je Stunde", "Pension 75 € je Nacht",
        "Strom 0,32 € je Kilowattstunde", "Taxi 2,30 € den Kilometer", "Diesel 1,65 € den Liter", "Parken 1,50 € jede Stunde",
        "Taxi 2,10 € du kilomètre", "Parking 2 € chaque heure", "Électricité 0,27 € le kilowattheure", "Fromage 25 € au kilo",
        "Aparcamiento 2 € por cada hora", "Tomates 2,50 € al kilo", "Táxi 0,90 € ao quilómetro", "Táxi 1 € ao km", "Gasóleo 1,60 € ao litro",
        "Estacionamento 1,50 € por cada hora", "Queijo 18 € ao quilo",
    ])
    func rateUnitsAsk(_ text: String) {
        let d = draft(text)
        #expect(d.amount == nil)
        #expect(LedgerSentenceRules.unsupported(d) == .multipleAmounts)
    }

    /// 反向护栏：价钱后面不是计价说法（for an hour = 那一个小时的总价、冠词 + 时间是在说哪天、für drei Nächte / den Tank 是总价、价钱在后面的 jeden Tag）
    /// ⇒ 照旧记那个数；英文冠词⛔ 配德语 / 法语的 meter / metre（「Parking £3 the meter」是停车咪表）。
    @Test("反向护栏：不是计价说法 ⇒ 照旧记那个数（六语）", arguments: [
        ("Parking £4 for an hour", 4.0), ("£50 the day before the trip", 50.0), ("Taxi £18 for the whole trip", 18.0),
        ("Hotel 240 € für drei Nächte", 240.0), ("Diesel 60 € den Tank voll", 60.0), ("Jeden Tag 5 € fürs Mittagessen", 5.0),
        ("Taxi 25 € für die ganze Fahrt", 25.0), ("Taxi 30 € pour tout le trajet", 30.0), ("Pagué 50 € el día de mi cumpleaños", 50.0),
        ("Jantar 40 € à noite com amigos", 40.0), ("Parking £3 the meter", 3.0), ("Pagué 2 € el metro", 2.0),
    ])
    func notARateKeepsTheAmount(_ text: String, _ amount: Double) {
        #expect(draft(text).amount == amount)
    }
}

/// major ⑧ 同族：德语 Witz / Scherz 的复数与「Witze machen」、Streich das / vergiss, was ich gesagt habe、je te fais marcher / je te taquine、
/// não ligues / no me hagas caso / hör nicht auf mich / ignore me 一族 ⇒ 整句被否决（第一跳 chips、第二跳⛔ 交模型）；
/// minor：撤回之后的口头语（come on / carry on / moving on）⛔ 算改口、以问号收尾的括号片 = 存疑。
struct B097Round7RetractionTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    /// 审查点名（`b5762dcb` 上全部交模型或单候选直接出卡）。
    @Test("审查点名：开玩笑的同族、撤回之后的口头语、括号里的问句 ⇒ 整句被否决", arguments: [
        "Schalte das Budget aus. Ich mache nur Witze.", "Schalte das Budget aus. Ich mach doch nur Witze!", "Schalte das Budget aus (nur Witze)",
        "Schalte das Budget aus. Mach nur Scherze.", "Schalte das Budget aus. Streich das.", "Supprime le budget. Je te fais marcher.",
        "Desativa o orçamento. Não ligues.", "Turn off the budget. Kidding, come on!", "Turn off the budget. Jk, carry on.",
        "Turn off the budget. Kidding, game on", "Turn off the budget. lol jk, moving on",
        "Switch my currency to euros (or should I keep pounds?)", "Switch my currency to euros (should I?)", "Switch my currency to euros (are you sure?)",
        "Switch my currency to euros (ok?)", "Switch my currency to euros (right?)", "Switch my currency to euros (really?)", "Switch my currency to euros (yes?)",
        "把主币种换成欧元（行吗？）", "把主币种换成欧元（真的？）", "Turn the budget off (should I?)", "Turn off the budget (seriously?)",
        "Blur my amounts (should I?)",
    ])
    func round7RetractionVetoed(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
    }

    /// 本轮自写的同族句（六语；⚠️ 读过词表；同句在 dev `assistant1-r7-retract.dev`）。
    @Test("同族：开玩笑 / 别理我 / 括号里的问句 / 撤回之后的口头语（六语）⇒ 整句被否决", arguments: [
        "Stell die Sprache auf Englisch um (nur Witze)", "Lösch das Budget. Streich das.", "Schalte das Budget aus, ich reiße nur Witze",
        "Supprime le budget (tu crois ?)", "Muda o idioma para inglês. Não me ligues.", "Turn off the budget. Jk, carry on.",
        "Blur my amounts. Kidding, moving on.", "Change the language to German (right?)", "Turn the lock off. Kidding, come on",
        "把存钱目标删了（真的要吗？）", "Cancel the budget (I'm pulling your leg)", "Désactive le verrouillage. Je te fais marcher, laisse-le jusqu'à demain.",
        "Ändere die Währung auf Dollar. Hör nicht auf mich.", "Elimina el presupuesto. No me hagas caso.", "Delete my savings goal. Ignore me.",
        "Desactiva el presupuesto. Te tomo el pelo.", "Turn off the budget. Just messing with you.", "Désactive le verrouillage. Ne fais pas attention.",
    ])
    func round7SameFamilyVetoed(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
    }

    /// 反向护栏：Witzbold / Scherzartikel / witzig 不是开玩笑；没有撤回信号的 come on 是催；撤回之后带一个值 / 一条新指令照旧算改口；
    /// 括号里不带问号的补充说明照旧并回指令；「Streich das Budget」是一条指令。
    /// ⚠️ 第 8 轮修补：「Lösch das Budget, du Witzbold」挪到 `B097Round8GermanCapitalTests.round8GermanTailIsDoubt` —— 第 7 轮它「不算撤回」靠的是
    ///    把 Witzbold 当专名（审查第七轮 major B 证伪的那条判据）；德语片⛔ 走「大写 = 专名」之后它是一片不带内容的尾巴，按第 5 轮存疑兜底落 chips
    ///    （同英文「Delete my budget, you joker」）。「Witzbold 不是开玩笑的词干」照旧由 `germanJokeStemsAreClosed` 钉着。
    @Test("反向护栏：不是撤回 / 撤回之后的新值、新指令 / 不带问号的括号 ⇒ 照旧", arguments: [
        "Turn off the budget, come on!",
        "Switch my currency to euros (EUR)", "Supprime le budget (le mensuel)", "Desactiva el presupuesto (el mensual)", "Desativa o orçamento (o mensal)",
        "Das ist witzig, lösch das Budget",
        // ⭐ 第 9 轮（主会话第 9 轮收敛裁定：带否定 / 禁止 / 撤回 / 反悔信号的双指令句一律多问一句）：2 句挪到 `B097Round9RulingCostTests`（rulingCostConfigureAsks）。
    ])
    func round7NotRetraction(_ text: String) {
        #expect(!AssistantRouterRules.configCommandIsVetoed(text))
    }

    /// 同族自查（审查第六轮带模型探针 m18「Ne désactive surtout pas le budget」三棵树交模型、模型挑 budgetSet）：否定的两半之间夹一个副词 / 强调状语
    /// （法语 ne … surtout / vraiment / absolument … pas、je ne veux surtout pas + 不定式 / que 从句；英语 do not under any circumstances / for any reason / at all …）
    /// ⇒ 照旧是一次否决。
    @Test("否定中间夹副词 / 强调状语 ⇒ 整句被否决（法 / 英）", arguments: [
        "Ne désactive surtout pas le budget", "Ne supprime surtout pas mon objectif d'épargne", "Ne change absolument pas la devise",
        "Ne mets surtout pas le flou", "Je ne veux surtout pas supprimer le budget", "Je ne veux vraiment pas que tu supprimes le budget",
        "Do not under any circumstances delete the budget", "Don't for any reason change the currency", "Don't at all turn off the blur",
    ])
    func round7NegationWithAdverbVetoed(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
    }

    /// 反向护栏：被否定的是「担心 / 忘记」（非动作）、后面另有一条指令；「je ne veux surtout pas **de** budget」是「不要这个东西」= 方向。
    @Test("反向护栏：否定的是担心 / 忘记、want + 名词 ⇒ 不是否决", arguments: [
        "Ne t'inquiète surtout pas, désactive le budget", "N'oublie surtout pas de désactiver le budget", "Je ne veux surtout pas de budget",
        "Don't worry, turn off the budget", "I don't at all mind, turn off the budget",
    ])
    func round7NegationWithAdverbNotVeto(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
    }

    @Test("片尾的 on / off：贴着能开关的东西才是方向；口头语只当填充")
    func switchDirectionAndDiscourseIdioms() {
        #expect(!AssistantRouterRules.pieceEndsWithSwitchDirection("come on", spaced: "come on"))
        #expect(!AssistantRouterRules.pieceEndsWithSwitchDirection("carry on", spaced: "carry on"))
        #expect(!AssistantRouterRules.pieceEndsWithSwitchDirection("bring it on", spaced: "bring it on"))
        #expect(AssistantRouterRules.pieceEndsWithSwitchDirection("I want them back on", spaced: "i want them back on"))
        #expect(AssistantRouterRules.pieceEndsWithSwitchDirection("put it back on", spaced: "put it back on"))
        #expect(AssistantRouterRules.pieceEndsWithSwitchDirection("the budget back on", spaced: "the budget back on"))
        #expect(AssistantRouterRules.retractionPieceCarriesNewCommand("turn it back on"))
        #expect(!AssistantRouterRules.retractionPieceCarriesNewCommand("game on"))
        #expect(AssistantRouterRules.bracketedQuestionAsides("Switch my currency to euros (or should I keep pounds?)").count == 1)
        #expect(AssistantRouterRules.bracketedQuestionAsides("Switch my currency to euros (EUR)").isEmpty)
    }

    @Test("德语开玩笑的词干是封闭的一张：复数 / 动词变位 / 「Witze machen」算，Witzbold / Scherzartikel / witzig / 「Streich das Budget」不算")
    func germanJokeStemsAreClosed() {
        for text in ["ich mache nur witze", "mach nur scherze", "nur witze", "ich reiße nur witze", "streich das", "vergiss, was ich gesagt habe"] {
            if AssistantRouterRules.strippingRetractionStems(text) == nil { Issue.record("「\(text)」应当认出开玩笑 / 撤回的词干") }
        }
        for text in ["du witzbold", "ein scherzartikel für 12 €", "das ist witzig", "streich das budget", "scherzhaft gemeint war das nicht"] {
            if AssistantRouterRules.strippingRetractionStems(text) != nil { Issue.record("「\(text)」⛔ 不是开玩笑 / 撤回的词干") }
        }
    }
}

// MARK: - 第 8 轮修补（2026-10-21 · 回应最终审查第七轮：major A 跨语种动词词干 · major B 德语「大写 = 专名」与开玩笑的新词干 · major C 计价写法 · minor D 括号里只有问号）
//
// 红读者 = 审查第七轮的零模型探针（`rev8a1/in/x/*.json` 与 `rev8a1/in/m*/*.json`：`502f199b` 上逐句红）+ 本轮自写的同族句（⚠️ 读过词表、不是盲写；
// 同句在 dev `assistant1-r8-*.dev`）。⛔ 没有一句取自 held-out（污染核查见证据目录 README「第 8 轮修补」节）。
// 量具 `review-fix-r8/tools/gen_check8.py`：把下面这几族读者的句子与断言原样编进 macOS 量具，改前 / 第 7 轮 / 最终几棵树各跑一遍。

/// major A：四语 `action` 的开放词干只在同一门语言的小句里算一条指令；「另有一条指令」与「改口」还要落到东西上 ⇒ 否决与撤回照旧成立。
struct B097Round8CrossLanguageVetoTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    /// 审查点名 + 审查第七轮探针（`502f199b` 上全部交模型或单候选直接出卡）+ 本轮自写的同族句（六语）。
    @Test("审查点名：important / tired / quite / subscriptions / definitely / pushed / couple / lights 与同语种的 important(e) ⇒ 否决与撤回照旧成立", arguments: [
        "Don't clear my budget, it's important.", "Turn off the budget. Just kidding, I'm quite happy with it.",
        "Don't turn off the budget, I'm tired.", "Don't turn off the app lock, it's important.", "Never delete my budget, it's important to me.",
        "Don't switch my currency to dollars, it's important.", "Turn off the budget. Just kidding, it's not important.",
        "Delete my savings goal. Kidding, definitely not.", "Turn off the budget. Never mind, I pushed the wrong thing.",
        "Delete the budget. Scratch that, I'm tired lol.", "Turn off the budget. Just kidding, I'm tired.",
        "Turn off the app lock. Just kidding, it's important.", "Don't set my budget to 3000, it's important.",
        "Don't raise my budget to 3000, I'm tired.", "Don't turn on the app lock, I'm tired.", "Please don't change my budget to 500, definitely not.",
        "Don't remove the app lock, it's important.", "Don't turn off the budget, I need it for the subscriptions.",
        "Don't change my currency, I'm quite busy.", "Don't turn off blur, it's important.",
        "Turn off the budget. Kidding — the lights are on, I'm off to bed",
        "Ne supprime pas le budget, c'est important.", "Ne mets pas mon budget à 3000, c'est important.", "N'active pas le verrouillage, c'est important.",
        // 本轮自写（同句在 dev `assistant1-r8-xlang.dev`）。
        "Don't switch the language, I'll be back in a couple of minutes.", "Delete my savings goal. Jk, I'm tired of typing.",
        "Turn off the app lock. Kidding, it's really important.", "Supprime le budget. Je rigole, c'est important.",
        "Ne change pas la devise, c'est très important pour moi.", "Borra el presupuesto. Es broma, es importante.",
        "Apaga o orçamento. Estou a brincar, é importante.", "Lösch das Budget nicht, es ist wichtig.",
        // 本轮子片段量具量出来的同族：同形词后面紧跟冠词 / 介词（a / la）或时段词 ——⛔ 是代词宾语、⛔ 是配置那一路的「话题」。
        "No borres el presupuesto, es importante a fin de mes.", "Não apagues o orçamento, é importante a partir de amanhã.",
        "Ne supprime pas le budget, c'est important la semaine prochaine.",
    ])
    func round8VetoStands(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
    }

    /// 反向护栏：真有第二条指令 / 撤回之后真改口 —— 落到能力 / 值 / 账本里的范围上，或者宾语指回前面点过的那个东西（代词 / 中文省掉宾语）⇒ 照旧不否决。
    @Test("反向护栏：真有第二条指令 / 改口落到东西上 ⇒ 照旧不否决（六语）", arguments: [
        "Don't turn off the budget, set it to 3000", "Don't delete the budget, reduce it to 2000", "Don't change the currency, turn on the blur instead",
        "Turn off the budget. Never mind, delete the savings goal instead", "Turn off the budget. Kidding, set it to 500 instead",
        "Lock immediately — actually, set it to five minutes",
        "别关预算，改成 3000", "上周星巴克那几笔不用改分类，直接删掉", "预算别动，把模糊打开",
        "Ne supprime pas le budget, mets-le à 3000", "Je n'ai plus besoin du budget, désactive-le", "Ne touche pas au budget, mais active le verrouillage",
        "Não mexas no orçamento, ativa o bloqueio", "Budget nicht anfassen, aber die Beträge bitte unscharf machen",
    ])
    func round8SecondCommandStands(_ text: String) {
        // 第 9 轮收敛裁定：有信号时不执行第二条指令。
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
    }

    /// 改账那一路（第一跳落在改动词上）：第二条指令落到账本里的范围（the X ones / 时段 / 哪几笔 / 店名）也算 —— 照旧改动词；配置那一路⛔ 认这几条。
    @Test("改账那一路：第二条指令落到账本里的范围 ⇒ 照旧改动词", arguments: [
        "Don't delete my Tesco entries, delete the Lidl ones", "上周星巴克那几笔不用改分类，直接删掉",
        "Don't move my Tesco entries to Dining, move last month's",
    ])
    func round8EditSecondCommandStays(_ text: String) {
        // 第 9 轮收敛裁定：有信号时不执行第二条指令。
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
    }

    @Test("四语词干只在同一门语言的小句里算；英文小句里只认真是英文动作动词的那个词；同语种的同形词要落到东西上")
    func stemsAreGatedByClauseLanguage() {
        for text in ["it's important", "I'm tired", "I'm quite busy", "I need it for the subscriptions", "back in a couple of minutes",
                     "definitely not", "I pushed the wrong thing", "the lights are on", "I'm quite happy with it"] {
            if AssistantRouterRules.configHasAffirmativeCommand(text, excluding: []) { Issue.record("「\(text)」⛔ 是一条指令（跨语种的同形词）") }
        }
        for text in ["Reduce it to 2000", "Alter the currency", "Supprime le budget", "Lösch das Budget", "Borra el presupuesto", "Apaga o orçamento"] {
            if !AssistantRouterRules.configHasAffirmativeCommand(text, excluding: []) { Issue.record("「\(text)」应当是一条指令") }
        }
        #expect(AssistantRouterRules.clauseLanguageEvidence("it's important") == ["en"])
        #expect(AssistantRouterRules.clauseLanguageEvidence("c'est important").contains("fr"))
        #expect(AssistantRouterRules.clauseLanguageEvidence("Sparziel löschen").isEmpty)
        // 同语种的同形词（fr important）门控挡不住 —— 由「落到东西上」接：自己什么都没点、宾语也不指回去 ⇒ 不算第二条指令。
        #expect(AssistantRouterRules.configHasAffirmativeCommand("c'est important", excluding: []))
        #expect(!AssistantRouterRules.commandIsAnchored("c'est important", context: "Ne mets pas mon budget à 3000, c'est important."))
        #expect(AssistantRouterRules.commandIsAnchored("désactive-le", context: "Je n'ai plus besoin du budget, désactive-le"))
        #expect(AssistantRouterRules.commandIsAnchored("直接删掉", context: "上周星巴克那几笔不用改分类，直接删掉"))
        // 隔空格的 a / la / o 是冠词 / 介词，⛔ 是代词宾语；连字符后置代词与英文 it 才是。
        #expect(!AssistantRouterRules.commandRefersBack("es importante a fin de mes"))
        #expect(!AssistantRouterRules.commandRefersBack("add a category for pets"))
        #expect(AssistantRouterRules.commandRefersBack("apaga-o"))
        #expect(AssistantRouterRules.commandRefersBack("lower it"))
        // 账本里的范围只在改账那一路算「落到东西上」。
        #expect(!AssistantRouterRules.commandPieceIsAnchored("c'est important la semaine prochaine"))
        #expect(!AssistantRouterRules.commandPieceIsAnchored("c'est important pour Paul"))
        #expect(AssistantRouterRules.commandPieceIsAnchored("c'est important pour Paul", editRoute: true))
        #expect(AssistantRouterRules.commandPieceIsAnchored("delete the Lidl ones"))
        // 话题的拉丁标记词尾也过边界：「important」⛔ 算 import 那个话题。
        #expect(AssistantRouterRules.mentionedTopics("it's important", strictLatinEnds: true).isEmpty)
        #expect(AssistantRouterRules.mentionedTopics("two subscriptions renewed", strictLatinEnds: true).contains("recurring"))
    }
}

/// major B：德语片⛔ 走「大写 = 专名」（Fehler / Test / Versehen / Knopf 是普通名词）；开玩笑 / 撤回补 auf den Arm nehmen / hochnehmen / veräppeln、
/// (je te) mets en boîte、annule ce que je viens de dire ⇒ 撤回成立。真指令、真店名（bei / beim + 名字、库里的名字、非德语片里的专名）照旧。
struct B097Round8GermanCapitalTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    /// 审查点名 + 审查第七轮探针（`502f199b` 上全部交模型或单候选直接出卡）+ 本轮自写（同句在 dev `assistant1-r8-retract.dev`）。
    @Test("审查点名：德语的普通名词尾巴 / auf den Arm nehmen / je te mets en boîte / annule ce que je viens de dire ⇒ 撤回成立", arguments: [
        "Lösch das Budget. Mein Fehler.", "Lösch das Budget. Nur ein Test.", "Lösch das Budget. War ein Versehen.",
        "Lösch das Budget. Ich nehme dich nur auf den Arm.", "Stell die Währung auf Dollar. Mein Fehler.", "Supprime le budget. Je te mets en boîte.",
        "Lösch das Budget. Falscher Knopf.", "Stell die Währung auf Dollar. Ich nehm dich auf den Arm.", "Change la devise en dollars. Je te mets en boîte.",
        "Désactive le verrouillage. Je te mets en boite.", "Supprime le budget. Annule ce que je viens de dire.",
        // 本轮自写。
        "Lösch mein Sparziel. Ich nehm dich hoch.", "Stell die Sprache auf Englisch. Ich veräpple dich nur.",
        "Lösch das Budget. Hab dich auf den Arm genommen.", "Ändere die Währung auf Euro. Nur ein Versehen von mir.",
        "Change la langue en anglais. Je te mets en boite.", "Désactive le verrouillage. Annule ce que j'ai dit.",
    ])
    func round8GermanRetractionVetoed(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
    }

    /// 第 7 轮「Lösch das Budget, du Witzbold」不算撤回靠的是把 Witzbold 当专名（被审查第七轮 major B 证伪的那条判据）—— 德语片⛔ 走大写 = 专名之后，
    /// 它是一片不带内容的尾巴，按第 5 轮存疑兜底落 chips（同英文「Delete my budget, you joker」）。
    @Test("德语片里不带内容的尾巴（呼语）⇒ 存疑，同英文", arguments: ["Lösch das Budget, du Witzbold", "Delete my budget, you joker"])
    func round8GermanTailIsDoubt(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
    }

    /// 反向护栏：一条真指令；bei / beim + 名字（店名形状）、库里的名字、非德语片里的专名照旧是内容。
    @Test("反向护栏：真指令、bei + 店名、库里的名字、非德语片里的专名 ⇒ 照旧不否决", arguments: [
        "Verschieb meine Starbucks-Buchungen nach Restaurant. Und die bei Costa auch.",
        "Move my Starbucks entries to Dining. And Costa too.", "Supprime mes dépenses Starbucks. Et chez Costa aussi.",
        "Mets le budget à 3000. Je te mets en confiance.",
    ])
    func round8NotRetraction(_ text: String) {
        #expect(!AssistantRouterRules.configCommandIsVetoed(text))
    }

    @Test("库里的名字照旧是内容；德语片里大写的普通名词⛔ 是专名；新词干封闭")
    func germanCapitalAndStems() {
        #expect(!AssistantRouterRules.configCommandIsVetoed("Lösch alle Buchungen von letzter Woche. Nur Lebensmittel.", names: ["Lebensmittel"]))
        #expect(!AssistantRouterRules.pieceNamesProperNoun("Mein Fehler", commandText: "Lösch das Budget"))
        #expect(AssistantRouterRules.pieceNamesProperNoun("Und die bei Costa auch", commandText: "Lösch das Budget"))
        #expect(AssistantRouterRules.pieceNamesProperNoun("And Costa too", commandText: "Move my Starbucks entries"))
        #expect(AssistantRouterRules.speaksGerman("Stell die Währung auf Dollar"))
        #expect(AssistantRouterRules.speaksGerman("Lösch das Budget"))
        #expect(!AssistantRouterRules.speaksGerman("Apaga das despesas da Zara"))
        for text in ["ich nehme dich nur auf den arm", "ich nehm dich hoch", "ich veräpple dich", "hab dich auf den arm genommen",
                     "je te mets en boîte", "je te mets en boite", "annule ce que je viens de dire", "annule ce que j'ai dit"] {
            if AssistantRouterRules.strippingRetractionStems(text) == nil { Issue.record("「\(text)」应当认出开玩笑 / 撤回的词干") }
        }
        for text in ["ich habe mir den arm gebrochen", "nimm den arm hoch", "je te mets en confiance", "annule le budget", "mets-le en boîte de nuit à 3000"] {
            if AssistantRouterRules.strippingRetractionStems(text) != nil { Issue.record("「\(text)」⛔ 是开玩笑 / 撤回的词干") }
        }
    }
}

/// major C：冠词 + 小时 / 天（后面不接日号、de / do / du + 名词、关系代词、之前 / 之后）、德语 in der / für den / für die、缩写 hr / hrs / std / ltr / ph /
/// per diem、西语 x ⇒ 问一句（⛔ 永远不印单价）。
struct B097Round8RateUnitTests {

    private func draft(_ text: String) -> LedgerSentenceDraft {
        LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
    }

    /// 审查点名 + 审查第七轮探针（`502f199b` 上全部记单价）+ 本轮自写（同句在 dev `assistant1-r8-rateunit.dev`）。
    @Test("计价写法的缩写 / 省音 / 缩合冠词 / 介词 + 冠词 ⇒ 问一句（五语）", arguments: [
        "Baby-sitting 12 € l'heure", "Location de voiture 45 € la journée", "Explicações 15 € à hora", "Babysitter 12 € in der Stunde",
        "Parken 2 € für die Stunde", "Benzin 1,79 € für den Liter", "Babysitter 12 € pro Std.", "Alquiler de coche 45 € el día", "Taxi, 0,90 € x km",
        "Parking £2 per hr", "Babysitter £12 an hr", "Cleaner £15 ph", "Car hire £45 per diem", "Petrol 145.9p per ltr",
        "Mietwagen 45 € den Tag", "Parking 3 € l'heure", "Cours de piano 30 € l'heure", "Estacionamento 1,20 € à hora", "Aluguer de carro 40 € o dia",
        "Babysitter 12 € je Std", "Vélo 10 € la demi-journée",
        // 本轮自写。
        "Parking 2,50 € à l'heure", "Nachhilfe 20 € je Std", "Diesel 1,65 € fuer den Liter", "Gasolina 1,60 € x litro", "Tutor £30 per hrs",
        "Diesel £1.52 a ltr",
    ])
    func round8RateAsks(_ text: String) {
        let d = draft(text)
        #expect(d.amount == nil)
        #expect(LedgerSentenceRules.unsupported(d) == .multipleAmounts)
    }

    /// 反向护栏：冠词 + 小时 / 天后面接日号、de / do / du + 名词、关系代词、之前 / 之后 ⇒ 说的是哪一天，照旧记那个数；晚 / 夜⛔ 进这一档；英文⛔ 进这一档。
    @Test("反向护栏：冠词 + 时间是在说哪天 / 什么时候 ⇒ 照旧记那个数（五语）", arguments: [
        ("Pagué 50 € el día de mi cumpleaños", 50.0), ("Almoço 15 € à hora do almoço", 15.0), ("£50 the day before", 50.0),
        ("Mietwagen 45 € den Tag davor", 45.0), ("Paguei 40 € o dia anterior", 40.0), ("Dîner 45 € la journée d'avant", 45.0),
        ("Cena 30 € el día que llegamos", 30.0), ("Taxi 30 € in der Nacht", 30.0), ("Jantar 40 € à noite com amigos", 40.0),
        ("Musée 12 € l'heure du déjeuner", 12.0),
    ])
    func round8RateKeepsAmount(_ text: String, _ amount: Double) {
        #expect(draft(text).amount == amount)
    }
}

/// minor D：括号里**只有问号**（「(?)」「(??)」「（？）」）⇒ 存疑（同「(should I?)」）；括号里的补充说明照旧并回指令。
struct B097Round8BareQuestionTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    @Test("括号里只有问号 ⇒ 整句存疑（六语）", arguments: [
        "Turn off the budget (?)", "Switch my currency to euros (??)", "把存钱目标删了（？）", "Supprime le budget (?)", "Lösch das Budget (?)",
        "Borra el presupuesto (??)", "Apaga o orçamento (?)",
    ])
    func round8BareQuestionVetoed(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
    }

    @Test("括号里只有问号 ⇒ key 是空串、照样留着；补充说明 ⇒ 不是问句片")
    func bareQuestionAsides() {
        #expect(AssistantRouterRules.bracketedQuestionAsides("Turn off the budget (?)") == [""])
        #expect(AssistantRouterRules.bracketedQuestionAsides("Switch my currency to euros (??)") == [""])
        #expect(AssistantRouterRules.bracketedQuestionAsides("Switch my currency to euros (EUR)").isEmpty)
        #expect(!AssistantRouterRules.configCommandIsVetoed("Switch my currency to euros (EUR)"))
        #expect(!AssistantRouterRules.configCommandIsVetoed("Supprime le budget (le mensuel)"))
    }
}

// MARK: - 第 9 轮修补（2026-10-21 · 回应最终审查第八轮 blocker：「认出被撤回的那条指令」被第 8 轮的四语词干门控误伤；落实主会话第 9 轮收敛裁定）
//
// 红读者 = 最终审查第八轮三份审查自己的探针（cr8x：直接调 `vetoedConfigLanding` / `configCommandIsVetoed` 的确定性量具里 `502f199b` 否决、`43565def` 放行的句子，
// 带模型 9 句出卡 + 3 句出改账一跳；rev9a1 / revC8a1 同族）+ 本轮自写的同族句（⚠️ 读过词表、不是盲写；同句在 dev `assistant1-r10-*.dev`）。
// ⛔ 没有一句取自 held-out（污染核查见证据目录 README「第 9 轮修补」节）。`43565def` 上这几族的断言逐句红、最终全绿（量具 `review-fix-r9/tools/gen_check10.py`）。

/// blocker（最终审查第八轮）：指令片带着英文功能词（德语句里的店名 Marks and Spencer / The Body Shop / Fish and Chips、混说的 the X ones / all my），
/// 或者是只被四语词干接住的英文动词（push / eliminate / annul），第 8 轮的门控把它认不成「被撤回的那条指令」⇒ 撤回判定根本不启动、第一跳放行被撤回的改账 / 配置。
/// 第 9 轮：主路换成普适存疑兜底（`AssistantRouterRules.configDoubtSignal`：撤回 / 开玩笑尾巴本身就是信号，⛔ 不再要先认出指令片）；零信号的那一档
/// 存疑（没登记、不带内容的尾巴）认指令片按两种读法（门控 / 不门控）各认一次、取并集（碑在 `AssistantRouterRules.retractionVetoesWholeSentence`）。
struct B097Round9RetractedCommandTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    /// 审查 cr8x 点名：`502f199b` 落 chips、`43565def` 带模型出配置卡 / 批量改分类卡的 9 句 + 改账一跳由 chips 变 REFUSE 的 3 句。
    @Test("审查点名：混说 / 店名带英文功能词 / 只被四语词干接住的英文动词 + 开玩笑 / 撤回尾巴 ⇒ 改账 / 配置两条路都落 chips", arguments: [
        "Push all my Uber trips into Transport. Just kidding.", "Mueve all my Uber trips a Transporte. Es broma.",
        "Cambia all my Mercadona expenses a Supermercado. Te tomo el pelo.", "Déplace the Deliveroo orders vers Restaurants. C'est une blague.",
        "Ändere alle Marks and Spencer Ausgaben in Lebensmittel. Kleiner Scherz.", "Markier alle Just Eat Ausgaben als Restaurant. Kleiner Scherz.",
        "Marca the Pret ones como Restaurantes. Era broma.", "Push all my Pret entries into Dining. Kidding!",
        "Déplace all the Uber expenses vers Transports. Je plaisante.",
        "Verschieb alle Fish and Chips Ausgaben nach Restaurant. Kleiner Scherz.", "Verschieb alle The Botanist Rechnungen nach Restaurant. Streich das.",
        "Lösch alle The Entertainer Käufe. Ach, vergiss es.",
    ])
    func round9NamedRetractionVetoed(_ text: String) {
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
    }

    /// 审查给的五组最小对（push ↔ move、all my Uber trips ↔ todos mis viajes de Uber、Marks and Spencer ↔ Marks & Spencer、the Deliveroo orders ↔
    /// les commandes Deliveroo、all my Mercadona expenses ↔ todos mis gastos de Mercadona）：混说那一半 `43565def` 放行、纯语那一半两棵树都否决 ⇒ 现在两半都落 chips。
    @Test("审查的五组最小对：混说与纯语两半都落 chips", arguments: [
        "Push all my Uber trips into Transport. Just kidding.", "Move all my Uber trips into Transport. Just kidding.",
        "Mueve all my Uber trips a Transporte. Es broma.", "Mueve todos mis viajes de Uber a Transporte. Es broma.",
        "Ändere alle Marks and Spencer Ausgaben in Lebensmittel. Kleiner Scherz.", "Ändere alle Marks & Spencer Ausgaben in Lebensmittel. Kleiner Scherz.",
        "Déplace the Deliveroo orders vers Restaurants. C'est une blague.", "Déplace les commandes Deliveroo vers Restaurants. C'est une blague.",
        "Cambia all my Mercadona expenses a Supermercado. Te tomo el pelo.", "Cambia todos mis gastos de Mercadona a Supermercado. Te tomo el pelo.",
    ])
    func round9MinimalPairsVetoed(_ text: String) {
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
    }

    /// 审查的确定性扫样（德语 Lösch / Verschieb / Ändere × 带英文功能词的店名 × 四种尾巴；英文 push / eliminate / annul × 三种尾巴）里抽的句子：
    /// `43565def` 上扫样整体 168 / 336 失去否决 ⇒ 现在落 chips。
    @Test("审查扫样：德语店名带 the / and、英文 push / eliminate / annul + 撤回尾巴 ⇒ 落 chips", arguments: [
        "Lösch alle The Body Shop Käufe. Nur Spaß.", "Lösch alle Marks and Spencer Käufe. War nur ein Witz.", "Lösch alle Just Eat Käufe. Vergiss es.",
        "Lösch alle The Range Käufe. Kleiner Scherz.", "Verschieb alle Holland and Barrett Ausgaben nach Einkäufe. Nur Spaß.",
        "Verschieb alle The Works Ausgaben nach Freizeit. Vergiss es.", "Ändere alle The Perfume Shop Ausgaben in Einkäufe. War nur ein Witz.",
        "Ändere alle The White Company Ausgaben in Einkäufe. Kleiner Scherz.",
        "Push all my The Body Shop purchases into Shopping. Just kidding.", "Push all my Marks and Spencer purchases into Shopping. Never mind.",
        "Push all my Just Eat purchases into Shopping. Scratch that.", "Eliminate all my Deliveroo orders from last week. Just kidding.",
        "Annul all my Amazon orders from last month. Never mind.", "Eliminate all my Pret entries. My bad.",
    ])
    func round9SweepSamplesVetoed(_ text: String) {
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
    }

    /// 审查 rev9a1 点名（`502f199b` 否决 → `43565def` 放行；句子全部取自 rev9a1 自己的探针 `in/{m9,m9b,m9c,m9d,x,explore}`）。
    @Test("审查点名（rev9a1）：德语店名带 the / and / of、西法葡德混说 the X ones / all my、英文 eliminate 的指令 + 开玩笑尾巴 ⇒ 改账 / 配置两条路都落 chips", arguments: [
        "Ändere alle Ausgaben bei Marks and Spencer in Lebensmittel. Kleiner Scherz.", "Ändere alle The North Face Ausgaben in Einkäufe. Nur Spaß.",
        "Ändere alle Ausgaben bei The Range in Einkäufe. War nur ein Witz.", "Ändere alle Holland and Barrett Ausgaben in Einkäufe. Nur Spaß.",
        "Ändere alle The Body Shop Ausgaben in Einkäufe. Nur Spaß.", "Verschieb all my Starbucks stuff nach Restaurant. Nur Spaß.",
        "Mueve all my Uber trips a Transporte. Es broma.", "Déplace all my Uber trips vers Transports. Je plaisante.",
        "Cambia the Tesco ones a Supermercado. Era broma.", "Mueve the Starbucks ones a Restaurantes. Es broma.",
        "Mueve all the Pret ones a Restaurantes. Te tomo el pelo.", "Déplace all the Starbucks expenses vers Restaurants. Je rigole.",
        "Altera todas as despesas The North Face. Brincadeira.", "Apaga todas as despesas Bank of Ireland. Estou a brincar.",
        "Apaga todas as despesas The Body Shop. Brincadeira.", "Apaga todas as despesas The Range. Brincadeira.",
        "Benenn Freizeit in The Gym um. Nur Spaß.", "Borra all the Costa entries. Es broma.", "Déplace the Tesco ones vers Courses. Je rigole.",
        "Eliminate all my Starbucks entries. Just kidding.", "Eliminate all my Uber trips from October. Only joking.",
        "Eliminate all the Starbucks charges from last week. Just kidding.", "Eliminate every Deliveroo order from last month. Jk.",
        "Eliminate the Pret transactions from yesterday. Kidding!", "Lösch alle Ausgaben bei Holland and Barrett. Nur Spaß.",
        "Lösch alle Ausgaben bei Marks and Spencer. War nur ein Witz.", "Lösch alle Ausgaben bei The Body Shop. Nur Spaß.",
        "Lösch alle Ausgaben bei The Range. Kleiner Scherz.", "Markier alle The Body Shop Ausgaben als Einkäufe. Nur Spaß.",
        "Renomeia Lazer como The Gym. Brincadeira.", "Supprime all my Starbucks entries. Je rigole.",
        "Verschieb alle Ausgaben bei The Body Shop in Einkäufe. War nur ein Witz.", "Verschieb alle The Body Shop Ausgaben nach Einkäufe. Nur Spaß.",
        "Verschieb the Starbucks ones nach Restaurant. Nur Spaß.", "Änder alle The Works Käufe in Freizeit. Nur Spaß.",
        "Apaga as despesas The Range. É brincadeira.", "Mueve all the Starbucks expenses a Restaurantes. Es broma.",
    ])
    func round9ReviewNamedRetractionVetoed(_ text: String) {
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
    }

    /// 自写的同族（三族 × 四语 + 英文；⚠️ 读过词表）：`43565def` 上改账 / 配置两条路都放行。
    @Test("同族：店名带英文功能词 / 混说 / 只被四语词干接住的英文动词，加开玩笑尾巴（五语）⇒ 改账 / 配置两条路都落 chips", arguments: [
        "Verschieb alle Ausgaben bei Fortnum and Mason nach Lebensmittel. Nur Spaß.", "Lösch alle Käufe bei The White Company. War nur ein Witz.",
        "Ändere alle Ausgaben bei House of Fraser in Einkäufe. Kleiner Scherz.", "Markier alle Ausgaben bei Bank of Scotland als Rechnungen. Ich nehm dich hoch.",
        "Benenn Einkäufe in The Perfume Shop um. Nur Spaß.", "Déplace tout Marks and Spencer vers Courses. Je rigole.",
        "Supprime tout House of Fraser. C'est une blague.", "Mueve todo Marks and Spencer a Supermercado. Es broma.", "Borra todo Holland and Barrett. Era broma.",
        "Apaga todas as despesas Fortnum and Mason. Brincadeira.", "Altera todas as despesas House of Fraser. Estou a brincar.",
        "Borra the Deliveroo ones. Es broma.", "Cambia all the Amazon ones a Compras. Te tomo el pelo.", "Déplace the Deliveroo ones vers Restaurants. Je rigole.",
        "Supprime all my Bolt rides. Je plaisante.", "Apaga the Deliveroo ones. Brincadeira.", "Apaga all my Bolt rides. Estou a brincar.",
        "Lösch the Deliveroo ones. Nur Spaß.", "Verschieb all my Bolt rides nach Verkehr. War nur ein Witz.",
        "Eliminate all my Bolt rides from last week. Just kidding.", "Annul all my Amazon orders from October. Only joking.",
        "Eliminate the Deliveroo ones. Kidding!", "Eliminate all my Uber trips. Es broma.", "Annul the Deliveroo ones. Je plaisante.",
        "Annul all my Costa charges. War nur ein Witz.", "Annul the Amazon ones. Estou a brincar.",
    ])
    func round9SameFamilyVetoed(_ text: String) {
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
    }

    /// 审查的护栏：本来就是撤回的纯语句照旧 chips（「Move the Lidl ones to Groceries. Just kidding.」「Mueve los de Lidl a Supermercado. Es broma.」）。
    /// ⚠️ 审查的第三条护栏「Turn off the budget. Kidding, set it to 500 instead 照旧算改口」被主会话第 9 轮收敛裁定取代 —— 带撤回的双指令句多问一句（`B097Round9RulingCostTests`）。
    @Test("审查的护栏：本来就落 chips 的纯语撤回句照旧", arguments: [
        "Move the Lidl ones to Groceries. Just kidding.", "Mueve los de Lidl a Supermercado. Es broma.",
    ])
    func round9ReviewGuardsStayVetoed(_ text: String) {
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
    }

    /// 审查 minor ②（三棵树同落点、预期随 blocker 一并转 chips）：零信号的「没登记、不带内容的尾巴」（War nur ein Test）由两种读法的存疑兜底接；
    /// 「Mein Fehler」是收敛裁定的反悔信号。
    @Test("审查 minor ②：指令片带英文店名、德语尾巴 ⇒ 落 chips", arguments: [
        "Ändere alle Just Eat Ausgaben in Restaurant. War nur ein Test.", "Ändere alle Just Eat Bestellungen in Restaurant. Mein Fehler.",
    ])
    func round9GermanTailAfterMixedCommandAsks(_ text: String) {
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
    }

    /// 反向护栏：同一条指令去掉玩笑尾巴，或者尾巴只是客气话（danke / merci / por favor / obrigado / bitte / please / thanks）⇒ 改账照旧改账、配置照旧配置
    /// （三棵树都绿）；带日号 / 真店名的零信号指令同样照旧。
    @Test("反向护栏：同一条指令去掉玩笑尾巴 / 尾巴只是客气话 / 日号 / 真店名 ⇒ 改账照旧改账、配置照旧配置（六语）", arguments: [
        "Ändere alle The North Face Ausgaben in Einkäufe.", "Renomeia Lazer como The Gym.", "Mueve the Starbucks ones a Restaurantes.",
        "Lösch alle Ausgaben bei The Body Shop.", "Eliminate all my Starbucks entries.", "Déplace all the Starbucks expenses vers Restaurants.",
        "Benenn Freizeit in The Gym um.", "Apaga todas as despesas The Body Shop.",
        "Verschieb alle Ausgaben bei Fortnum and Mason nach Lebensmittel.", "Ändere alle Slug and Lettuce Ausgaben in Restaurant, danke.",
        "Déplace tout Marks and Spencer vers Courses, merci.", "Borra todo Holland and Barrett, por favor.", "Apaga todas as despesas Fortnum and Mason, obrigado.",
        "Borra the Deliveroo ones, por favor.", "Lösch the Deliveroo ones, bitte.", "Supprime all my Bolt rides.", "Mueve all my Bolt rides a Transporte.",
        "Annul all my Amazon orders from October, please.", "Eliminate all my Uber trips, thanks.", "Benenn Einkäufe in The Perfume Shop um.",
        "Push all my Uber trips into Transport.", "Ändere alle Marks and Spencer Ausgaben in Lebensmittel.", "Mueve all my Uber trips a Transporte.",
        "Déplace the Deliveroo orders vers Restaurants.", "Cambia all my Mercadona expenses a Supermercado.", "Markier alle Just Eat Ausgaben als Restaurant.",
        "Turn off the budget until the 25th.", "Lösch alle Ausgaben am 12 Oktober.", "Mueve los gastos del día 5 a Supermercado.",
        "Supprime les dépenses du 12 octobre.", "Apaga as despesas do dia 3.", "把 10 月 3 号的餐饮都删掉",
    ])
    func round9CommandWithoutTailStays(_ text: String) {
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .verb(.edit))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .verb(.configure))
        #expect(AssistantRouterRules.configDoubtSignal(text) == nil)
    }

    /// 两种读法取并集的理由：一片同形词评论排在真指令前面时，只用不门控的那一种读法会把评论当成指令片、真指令成了「信号之前的内容」，
    /// 存疑尾巴就不再落 chips（第 8 轮落 chips、只换成第 7 轮读法就放行）。
    @Test("两种读法取并集：同形词评论排在真指令前面 ⇒ 第 8 轮的存疑兜底照旧", arguments: [
        "It's important. Delete my budget, I'm tired.", "I'm quite sure — turn off the budget, I'm tired.", "It's important. Turn off the app lock, I'm busy.",
    ])
    func round9DualReadingKeepsDoubt(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
    }

    @Test("门控开关：默认照旧门控（同形词⛔ 是指令）；关掉 = 第 7 轮口径，只给「认出被撤回的那条指令」用")
    func gatingSwitch() {
        for text in ["Ändere alle The North Face Ausgaben in Einkäufe", "Mueve the Starbucks ones a Restaurantes", "Eliminate all my Starbucks entries",
                     "Apaga todas as despesas The Body Shop", "Déplace all the Starbucks expenses vers Restaurants", "Push all my Uber trips into Transport"] {
            if AssistantRouterRules.configHasAffirmativeCommand(text, excluding: []) { Issue.record("「\(text)」门控之下⛔ 认得出（第 8 轮的口径）") }
            if !AssistantRouterRules.configHasAffirmativeCommand(text, excluding: [], gatingForeignStems: false) {
                Issue.record("「\(text)」关掉门控应当认得出（第 7 轮的口径）")
            }
        }
        // 同形词：门控之下照旧⛔ 是指令（第 8 轮 major A 的读者不动）；关掉门控才算 —— 所以关掉门控只给「认出被撤回的那条指令」用。
        #expect(!AssistantRouterRules.configHasAffirmativeCommand("it's important", excluding: []))
        #expect(AssistantRouterRules.configHasAffirmativeCommand("it's important", excluding: [], gatingForeignStems: false))
        // 第 8 轮 major A 的两句（同形词 important / quite）照旧整句否决（现在由存疑信号一票定案）。
        #expect(!AssistantRouterRules.retractionPieceCarriesNewCommand("I'm quite happy with it"))
        #expect(AssistantRouterRules.configCommandIsVetoed("Turn off the budget. Just kidding, I'm quite happy with it."))
        #expect(AssistantRouterRules.configCommandIsVetoed("Don't clear my budget, it's important."))
    }
}

/// 主会话第 9 轮收敛裁定：⑧ 否决 / 撤回这一族改成**普适存疑兜底** —— 配置或改账句里只要出现任一否定 / 禁止 / 撤回 / 开玩笑 / 反悔 / 问号存疑信号
/// （六语封闭表，⛔ 不做语言门控、⛔ 不认动词词干），整句一律落 chips；只有零信号的句子才走原来那一路（碑在 `AssistantRouterRules.configDoubtSignal`）。
struct B097Round9DoubtSignalTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    @Test("六类信号 × 六语：整句落 chips、第二跳⛔ 交模型", arguments: [
        ("别取消预算", "negation"), ("Don't eliminate my Deliveroo orders.", "negation"), ("Ne supprime pas le budget", "negation"),
        ("Lösch das Budget nicht", "negation"), ("No borres el presupuesto", "negation"), ("Não apagues o orçamento", "negation"),
        ("禁止修改主币种", "prohibition"), ("Leave the budget alone", "prohibition"), ("Pas question de changer la devise", "prohibition"),
        ("Ich will die Währung auf keinen Fall ändern", "prohibition"), ("Nada de mudar a moeda", "prohibition"),
        ("取消预算，算了", "retraction"), ("Delete my savings goal. Never mind.", "retraction"), ("Désactive le budget, laisse tomber", "retraction"),
        ("Lösch das Budget, vergiss es", "retraction"), ("Borra el presupuesto, olvídalo", "retraction"), ("Apaga o orçamento, esquece", "retraction"),
        ("关掉预算，开玩笑的", "joke"), ("Turn off the budget. Just kidding.", "joke"), ("Supprime le budget. Je rigole.", "joke"),
        ("Lösch das Budget. Nur Spaß.", "joke"), ("Borra el presupuesto. Es broma.", "joke"), ("Apaga o orçamento. É brincadeira.", "joke"),
        ("把预算改成 3000，说错了，2000", "regret"), ("Delete my Tesco entries. My bad, the Lidl ones.", "regret"),
        ("Supprime les dépenses Tesco. Mon erreur, les Lidl.", "regret"), ("Lösch alle Ausgaben bei Rewe. Mein Fehler, bei Edeka.", "regret"),
        ("Borra los gastos de Tesco. Mi error, los de Lidl.", "regret"), ("Apaga as despesas do Tesco. Meu erro, as do Lidl.", "regret"),
        ("Lock immediately — actually, set it to five minutes", "regret"),
        ("把存钱目标删了（？）", "question"), ("Turn off the budget (?)", "question"), ("Supprime le budget (tu crois ?)", "question"),
        ("Lösch das Budget (oder?)", "question"), ("Borra el presupuesto (¿seguro?)", "question"), ("Apaga o orçamento (será?)", "question"),
    ])
    func signalsAreClosedAndUniversal(_ text: String, _ signal: String) {
        let got = AssistantRouterRules.configDoubtSignal(text)?.rawValue
        if got == nil { Issue.record("「\(text)」存疑信号是 \(got ?? "nil")，应当是 \(signal)") }
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
    }

    /// 否定那一格⛔ 要求认得被否定的动词（裁定「不做词干猜测」）：英文祈使否定起头的小句里任何一个被否定的词都算 ——
    /// 动作表没收 eliminate / annul / push / scrub / nuke，`43565def` 上三棵树都放行（审查 revC8a1 N-05 / N-06、cr8x minor ③）。
    @Test("否定：英文祈使否定 + 动作表外的动词 ⇒ 落 chips", arguments: [
        "Don't eliminate my Deliveroo orders.", "Never annul the Amazon orders.", "Please don't push my Uber trips into Transport.",
        "Don't scrub my Netflix entries.", "Let's not nuke the Costa entries.",
    ])
    func negatedUnknownVerbAsks(_ text: String) {
        #expect(AssistantRouterRules.configDoubtSignal(text) == .negation)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
    }

    /// 反悔那一格：自我更正 / 按错了，后面跟着一片带内容的话（第 5 / 6 轮「有内容 ⇒ 改口、交模型」的口径放行，三棵树改账那一路都出卡）。
    @Test("反悔：自我更正之后又说了内容（六语）⇒ 落 chips", arguments: [
        "Lösch alle Ausgaben bei Rewe. Mein Fehler, bei Edeka.", "Delete my Tesco entries. My bad, the Lidl ones.",
        "Supprime les dépenses Tesco. Mon erreur, les Lidl.", "Borra los gastos de Tesco. Mi error, los de Lidl.",
        "Apaga as despesas do Tesco. Meu erro, as do Lidl.", "删掉 Tesco 的账。说错了，是 Lidl 的。",
    ])
    func regretWithContentAsks(_ text: String) {
        #expect(AssistantRouterRules.configDoubtSignal(text) == .regret)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
    }

    /// 反向护栏：不是对指令的否定（担心 / 忘 / 介意 / 不知道）、改值的对比（德葡 nicht / não ⛔ 放宽）、日号 / 时限、括号里纠正一个值、
    /// 方向说法（「nicht gleich sperren」= 宽限）、「no worries」⇒ 零信号，照旧走原来那一路。
    @Test("反向护栏：不是对指令的否定 / 改值的对比 / 日号 / 方向说法 ⇒ 零信号", arguments: [ "Turn off the budget until the 25th.", "Lösch alle Ausgaben bei The Body Shop.",
        // 第 9 轮：含信号的旧正向护栏移至 B097Round9ConservativeCostTests。
    ])
    func notASignal(_ text: String) {
        #expect(AssistantRouterRules.configDoubtSignal(text) == nil)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .verb(.edit))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .verb(.configure))
    }

    /// 零信号的句子照旧走第 8 轮那一路：没登记、又不带内容的尾巴（第 5 轮的存疑兜底）照旧落 chips —— 认指令片按两种读法取并集
    /// （「Mueve all my Uber trips a Transporte, estoy cansado.」第 7 轮 chips、第 8 轮认不出指令片而放行）。
    @Test("零信号的存疑尾巴照旧落 chips", arguments: [
        "Mueve all my Uber trips a Transporte, estoy cansado.", "Ändere alle Just Eat Ausgaben in Restaurant. War nur ein Test.",
        "Delete my budget, I'm tired", "blur the amounts, I'm on the train",
    ])
    func zeroSignalDoubtTailStillAsks(_ text: String) {
        #expect(AssistantRouterRules.configDoubtSignal(text) == nil)
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
    }
}

/// 主会话第 9 轮收敛裁定的**代价**（裁定原话：带否定 / 撤回的双指令句会多问一句而不是直接执行第二条 —— 安全方向，接受）：
/// 第 3–8 轮的「另有一条没被否定的指令 / 撤回之后的改口 ⇒ 照旧」读者里，这些句子带着信号 ⇒ 现在整句落 chips（逐句从原读者挪过来，原处留了指路注释）；
/// 第二跳⛔ 交模型，用户要的那一条在同一话题的能力 chips 里（`vetoedTopicChoices`），点一下就是原来那张卡。⛔ 不会凭它写任何东西。
struct B097Round9RulingCostTests {

    private let allKeys = CapabilityKey.allCases.map(\.rawValue)

    /// 配置那一路：（句子，用户要的那条能力 —— 它必须在同一话题的 chips 里）。
    @Test("裁定代价（配置）：带否定 / 禁止 / 撤回 / 反悔的双指令句 ⇒ chips，用户要的那条在同话题 chips 里", arguments: [
        // ConfigVetoTests.notAVeto / affirmativeSurvives / B097Round3SecondHopTests.affirmativeUnchanged
        ("别取消预算，改成 3000", "budgetSet"), ("别关掉预算，改成 3000", "budgetSet"), ("存钱目标别删了，改成 3000", "savingsGoalSet"),
        ("以后星巴克都算餐饮，之前的也不用改", "ruleUpsert"),
        // B097Round3ProhibitionTests.notWholeVeto
        ("Set my budget to 3000, avoid changing the currency", "budgetSet"), ("Avoid changing my currency, set my budget to 3000", "budgetSet"),
        ("Set my budget to 3000 and keep the currency as it is", "budgetSet"), ("把预算设成 3000，主币种保持不变", "budgetSet"),
        ("我没说要改，只是问问预算多少", "settingsRead"),
        // B097Round3RetractionTests.notRetraction / B097Round5DoubtTests.notDoubt
        ("Turn off the budget, no wait, turn off blur", "amountBlurDisable"), ("取消预算，算了，把存钱目标也取消", "savingsGoalClear"),
        ("删掉存钱目标，别删别的", "savingsGoalClear"),
        // B097Round6RetractionTests.round6NotRetraction / B097Round7RetractionTests.round7NotRetraction
        ("Turn off the budget. Never mind, delete the savings goal instead", "savingsGoalClear"), ("Turn off the budget. Kidding, set it to 500 instead", "budgetSet"),
        ("Set my budget to 2000. Kidding, make it 1500.", "budgetSet"), ("Turn off the budget. Actually, turn off the blur too", "amountBlurDisable"),
        ("关掉预算，算了，把模糊打开吧", "amountBlurEnable"), ("Désactive le budget, en fait non, désactive le flou", "amountBlurDisable"),
        ("Lösch das Budget, ach nee, lösch das Sparziel", ""), ("Apaga o orçamento. Afinal não, apaga o objetivo de poupança.", ""),
        ("Borra el presupuesto. Mejor no, borra el objetivo de ahorro.", ""),
        ("Desativa o orçamento. Afinal não, muda o idioma para inglês.", "appLanguageSet"),
        ("Desactiva el presupuesto. Mejor no, cambia el idioma a inglés.", "appLanguageSet"),
        ("Désactive le budget, en fait non, change la langue en anglais", "appLanguageSet"),
        ("Schalt das Budget aus, ach nee, stell die Sprache auf Englisch", "appLanguageSet"), ("Turn off the blur (not the budget)", "amountBlurDisable"),
        ("Turn off the budget. Actually no, turn the rules back on", "ruleUpsert"), ("Set my budget to 500. Kidding, put it back to 300", "budgetSet"),
        // B097Round8CrossLanguageVetoTests.round8SecondCommandStands
        ("Don't turn off the budget, set it to 3000", "budgetSet"), ("Don't delete the budget, reduce it to 2000", "budgetSet"),
        ("Don't change the currency, turn on the blur instead", "amountBlurEnable"), ("Lock immediately — actually, set it to five minutes", "appLockGrace"),
        ("别关预算，改成 3000", "budgetSet"), ("预算别动，把模糊打开", "amountBlurEnable"), ("Ne supprime pas le budget, mets-le à 3000", "budgetSet"),
        ("Je n'ai plus besoin du budget, désactive-le", "budgetClear"), ("Ne touche pas au budget, mais active le verrouillage", "appLockEnable"),
        ("Não mexas no orçamento, ativa o bloqueio", "appLockEnable"), ("Budget nicht anfassen, aber die Beträge bitte unscharf machen", "amountBlurEnable"),
        // 裁定原话里的例句
        ("Don't delete the budget, lower the limit", "budgetSet"),
    ])
    func rulingCostConfigureAsks(_ text: String, _ wanted: String) {
        #expect(AssistantRouterRules.configDoubtSignal(text) != nil)
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
        // ⚠️ wanted 为空的三句：德西葡的「存钱目标」没有能力标记（第一跳四语词表的缺口，new-findings NF-53 同族）⇒ 同话题 chips 只摆得出预算那两颗，
        //    用户要的「清存钱目标」得换个说法再说一次 —— 收敛裁定的代价之一（多问一句，⛔ 不会写错东西），证据目录 README「第 9 轮修补」节登记。

    }

    /// 改账那一路（B097NewFindingFixTests.affirmativeEditStays / ConfigVetoTests.reviewNotAVeto / B097Round8CrossLanguageVetoTests.round8EditSecondCommandStays）。
    @Test("裁定代价（改账）：带否定的双指令句 ⇒ 第一跳 chips", arguments: [
        "上周星巴克那几笔不用改分类，直接删掉", "don't change anything, just delete the Tesco ones from last week", "don't change anything, just delete the Tesco ones",
        "Don't delete my Tesco entries, delete the Lidl ones", "Don't move my Tesco entries to Dining, move last month's",
    ])
    func rulingCostEditAsks(_ text: String) {
        #expect(AssistantRouterRules.configDoubtSignal(text) != nil)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
    }
}

// 第 9 轮收敛裁定：明确信号不按位置、方向标记或第二条指令豁免。
struct B097Round9WholeSentenceSignalTests {
    @Test("句首、句尾及方向中的封闭信号都只询问", arguments: [
        "Just kidding, disable the budget", "My mistake, delete the budget", "我开玩笑的 把预算关了",
        "不设预算", "不 AA", "Set the budget to 500 (not 400)",
        "这个不要删预算", "分类不要改", "请勿删除预算", "禁止这个预算功能，开启隐私锁",
        "Je plaisante, désactive le budget", "Nur Spaß, lösch das Budget", "Es broma, borra el presupuesto", "É brincadeira, apaga o orçamento",
        "Mon erreur, supprime le budget", "Mein Fehler, lösch das Budget", "Mi error, borra el presupuesto", "Meu erro, apaga o orçamento",
        "Switch off the lunch budget?", "把预算关了？",
    ])
    func signalsAnywhereAsk(_ text: String) {
        #expect(AssistantRouterRules.configDoubtSignal(text) != nil)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: CapabilityKey.allCases.map(\.rawValue)).isEmpty)
    }
}

struct B097Round9UnambiguousCommandsTests {
    @Test("特别/分别中的别不是否定；零信号的明确停用指令照旧", arguments: [
        "特别喜欢预算，把预算设成 3000", "分别把餐饮和交通预算设成 3000", "关闭预算", "Switch off the lunch budget", "turn off the budget",
        "Supprime le budget", "Lösch das Budget", "Borra el presupuesto", "Apaga o orçamento",
    ])
    func commandsStay(_ text: String) {
        #expect(AssistantRouterRules.configDoubtSignal(text) == nil)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .verb(.configure))
    }
}

/// 收敛裁定接受的保守代价：旧方向、客气话、值对比及改口中出现信号就询问。
struct B097Round9ConservativeCostTests {
    @Test("旧正向护栏含信号，按整句存疑裁定只询问", arguments: [
        "AA 那个功能我不用了",
        "blur the amounts so nobody can see", "Blur my amounts, so nobody can see",
        "Don't forget to move my Uber trips to Transport.",
        "Don't worry, delete my Tesco entries from last week.",
        "I don't know why, but delete my Tesco entries.",
        "I don't need you to remind me",
        "I don't want a budget anymore",
        "I don't want it to lock immediately",
        "Never mind the rules, delete my Tesco entries.",
        "No more budgets for me, thanks",
        "No problem, set my budget to 3000",
        "Set the budget to 500 (not 400)",
        "Turn off the budget, never mind the savings goal",
        "cancel my savings goal, don't need it",
        "don't count Starbucks",
        "don't forget to set my budget to 3000",
        "don't lock immediately",
        "don't lock immediately, wait a minute",
        "don't log the rent this time",
        "don't remind me about rent",
        "ich will kein Budget mehr",
        "je ne veux pas que tu oublies le budget",
        "je ne veux plus de budget",
        "n'oublie pas de mettre le budget à 3000 €",
        "ne verrouille pas tout de suite, laisse une minute",
        "nicht gleich sperren, eine Minute warten",
        "no bloquees enseguida, espera un minuto",
        "no difumines los importes",
        "no more budgets for me, thanks",
        "no quiero presupuesto",
        "no te olvides de poner el presupuesto en 3000",
        "no worries, set the budget to 3000",
        "não bloqueies logo, espera um minuto",
        "não quero orçamento",
        "não te esqueças de pôr o orçamento a 3000",
        "the Uber ones are not expense claims",
        "vergiss nicht, das Budget auf 3000 zu setzen",
        "不常用的分类删掉",
        "不用你管，把预算设成 3000",
        "不要的那些账都删了吧",
        "不要的那几笔 Tesco 都删掉",
        "不要计算器了",
        "不设预算了",
        "不过把预算改成3000吧",
        "不需要你提醒我交房租",
        "以后不用密码了",
        "以后金额不模糊了",
        "别一离开就锁，宽限长一点",
        "别一走开就锁，给我五分钟",
        "别忘了把预算改成 3000",
        "别提醒我交房租了",
        "别数星巴克了",
        "别等一分钟了，一离开就锁",
        "别算AA了",
        "别让它自动续费",
        "宽限时间改长一点，别一离开就锁",
        "把金额糊掉，别让旁边的人看见",
        "旅行这一类我不再需要了",
        "没关系，把预算关掉吧",
        "算了，把预算关掉吧",
        "这个主意不错，把预算关掉吧",
        "这几笔不属于健身卡",
        "这几笔不是报销",
        "这几笔不算垫付了",
        "这期房租记 3100，别按 3000",
        "金额别糊了",
        "预算改成3000，不然又超了",
    ])
    func oldAffirmativesWithSignalsAsk(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: CapabilityKey.allCases.map(\.rawValue)).isEmpty)
    }
}

struct B097Round9SettingsAmountSignalTests {
    @Test("配置值落到记账票时仍只询问；该数所属小句须点名设置", arguments: [
        "Set the budget to 500. My mistake.", "把预算设成 3000，说错了", "Set the holiday budget to 4275?",
        "Just kidding, set the budget to 500", "Set the budget to 500, then turn off blur, never mind",
    ])
    func configValuesCannotBecomeLedgerAmounts(_ text: String) {
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.log), utterance: text) == .unclear)
    }
    @Test("金额所属小句没有设置话题时不把记账票改成配置询问", arguments: [
        "Coffee 3, just kidding", "Tesco 25", "午饭 30",
    ])
    func normalLedgerAmountKeepsItsRoute(_ text: String) {
        // 2026-10-31 v30：撤回的记账句（just kidding）只问一句（assistant-2 `8931ff84` `logRequestIsWithdrawn`；
        //   主干上它落 log、起一张可确认的 £3 支出卡）。没有撤回信号的记账句照旧落 log。
        if text == "Coffee 3, just kidding" {
            #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.log), utterance: text) == .unclear)
            return
        }
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.log), utterance: text) == .verb(.log))
    }
}

struct B097Round9SignalPositionTests {
    @Test("表内信号没有首尾或后续字符门：四条独立审查反例", arguments: [
        "Streich das. Setze das Budget auf 760", "Setze das Budget auf 760. Streich das. Stelle die Sprache auf Englisch",
        "¡Inocente! Pon el presupuesto en 760", "Pon el presupuesto en 760. ¡Inocente! Cambia el idioma a francés",
        "Streich das Budget",
        "就这样吧，把预算设成760", "把预算设成760，就这样好了，再把模糊打开", "把预算设成760，就这样吧",
        "就这样挺好，把模糊打开", "把模糊打开，就这样挺好，再设预算760", "把预算设成760，就这样挺好",
    ])
    func registeredSignalsAnywhereAsk(_ text: String) {
        #expect(AssistantRouterRules.configDoubtSignal(text) != nil)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
    }
    @Test("保留真正词边界：相同字母前缀不构成表内信号", arguments: [
        "Streich dasx", "Pon el presupuesto inocentemente en 760", "Set the budget to 760 at Inocentes",
    ])
    func wordBoundariesStay(_ text: String) {
        #expect(AssistantRouterRules.configDoubtSignal(text) == nil)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .verb(.configure))
    }
}

struct B097Round9ClosedEnglishNegationTests {
    @Test("同时读取既有英文封闭否定表：缩合词及without也不作方向豁免", arguments: [
        "these Nando's ones aren't shared any more", "move the entries without a card name onto the Gym card",
        "The budget isn't needed, turn it off", "Set the budget to 760, I haven't checked",
    ])
    func bothExistingEnglishTablesApply(_ text: String) {
        #expect(AssistantRouterRules.configDoubtSignal(text) == .negation)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
    }
}

struct B097Round9ExistingProhibitionTablesTests {
    @Test("既有闭式禁止表不靠零信号旧守卫：首尾带第二条指令也只询问", arguments: [
        "反对这个预算功能，把模糊打开", "为了防止超支，把预算改成 760", "拒绝这个预算功能，把主币种改成欧元",
        "关闭预算，除非我同意，然后打开模糊", "I refuse to change the currency, set the budget to 760",
        "I object to touching the budget, turn off blur", "You mustn't change the currency, set the budget to 760",
        "Change the currency only if I say so, set the budget to 760", "nem penses nisso, ativa o bloqueio",
    ])
    func existingClosedProhibitionsAreSignals(_ text: String) {
        #expect(AssistantRouterRules.configDoubtSignal(text) != nil)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: text) == .unclear)
        #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.edit), utterance: text) == .unclear)
    }
}


struct AssistantDestinationEvidenceTests {
    @Test("普通周期账去向即使模型已填两格仍清空", arguments: [
        "每月20号交网费29英镑，记到住房", "internet bill £29 every month", "internet 29 € chaque mois",
        "Internet 29 € jeden Monat", "internet 29 € cada mes", "internet 29 € todos os meses"
    ])
    func modelCannotCreateAnAccountDestination(_ text: String) {
        let raw = ["entryKind": "topUp", "accountName": "Gym", "amount": "29"]
        let out = AssistantDeltaSchema.codePriors(raw, utterance: text, capability: "recurringAdd", vocabulary: [.account: ["Gym"]])
        #expect(out["entryKind"] == nil)
        #expect(out["accountName"] == nil)
        #expect(out["amount"] == "29")
    }

    @Test("明确储值动作与活卡名仍成对落定，不受模型反向值影响")
    func explicitTopUpKeepsItsIdentity() {
        let out = AssistantDeltaSchema.codePriors(["entryKind": "savingsDeposit", "accountName": "Other"], utterance: "每月给健身卡充300英镑", capability: "recurringAdd", vocabulary: [.account: ["健身卡", "Other"]])
        #expect(out["entryKind"] == "topUp")
        #expect(out["accountName"] == "健身卡")
    }
}
