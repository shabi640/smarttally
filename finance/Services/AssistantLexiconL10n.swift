//
//  AssistantLexiconL10n.swift
//  finance
//
//  **五张判据词表族的 fr/de/es/pt 半边**（2026-08-19 轮 R-Q）。
//
//  ⭐⭐ 为什么四语的词单独成文件，而中英两半仍然留在各自的表里（这是本文件最该读懂的一句）：
//     **语言是反推不出来的。** 「中英对称」那条纪律之所以能有一条会红的测试，
//     靠的是「中文有 CJK 码点、英文全是 ASCII」这个巧合 —— 而 `budget`（fr/en 同形）、
//     `gasto`（es/pt 同形）、`categoria`（es/pt 同形）在字符层面根本分不出是哪一门语言。
//     ⇒ 四语的词必须**声明式**地登记在案，六语对称测试才有判据（`AssistantLexiconTests`）。
//     ⛔ 别把这些词直接摊回各表的字面量里：那等于把「fr 这一族到底有没有词」变成一句
//     没人能验证的话，而本仓已经因为「中英不对称」翻过**七次**车（R-C/R-D/R-F/R-H/R-K/R-M/R-O）。
//
//  ⚠️⚠️ **收词标准与中英两半逐字相同，一个字都没放松**（碑在 `AssistantRouterRules.domainLexicon`）：
//     「这个词单独出现时，句子几乎不可能与这个 App 无关」。⛔ 通用词一个不许进。
//
//  ⚠️⚠️ **拉丁语族的短词是这一轮最大的坑，比中英两半严重一个量级。**
//     `normalize` 会把空白删光并小写，而匹配是**子串** —— 本仓已经被
//     `Asda` 夹着 `as`、`Everyman` 夹着 `ever`、`laptop upgrade` 夹着 `top up`
//     咬过三次。法/西/葡的功能词（le / la / de / en / em / no）短到几乎嵌在每一个词里。
//     ⇒ **纪律：子串匹配的表里，四语标记归一化后必须 ≥4 个字符**
//        （`AssistantLexiconTests.latinMarkersAreLongEnough` 会红）。
//     ⛔ 想收一个短词时，收它的**词组形态**（"note de frais" / "wie viel" / "mes pasado"）。
//     ⚠️ 例外只有一族：按 `hasSuffix` / `hasPrefix` 判的**介词与范围词**表
//        （`placeMarkers` / `scopeMarkers` / `targetMarkers` / `nonMoneySuffixes` / `fillerWords`）
//        —— 那几张表判的是「候选**紧挨着**的那一个词」，短词在那里结构上不会误伤。
//        它们登记在 `shortMarkerBlocks` 里，逐块写下理由。
//
//  ⚠️ **词源不是翻译，是这个 App 自己的四语界面**（`translations/{fr,de,es,pt}.part*.json`）：
//     用户会打的字，就是他在屏幕上读到的那几个词。⇒ 「dépense / Buchung / movimiento /
//     lançamento」这些是从译文里取的，不是从词典里查的。
//
//  ⚠️ 本文件**零 App 依赖**（只 Foundation）—— 它进 `scripts/ailab/run.sh` 的
//     `PRODUCTION_SOURCES`，评测台直接编译它。⛔ 不许 import SwiftUI/SwiftData、
//     不许出现 `L()`、不许引用 `CapabilityKey`。
//

import Foundation

// ⚠️⚠️ **法语那一族的弯撇号副本已经删干净了，⛔ 别再加回来**（2026-09-02 波 3 收账批）。
//  `AssistantRouterRules.normalize` 现在把 `’` / `‘` / `ʼ` 折成 `'`（iOS 智能标点默认
//  把键入的 `'` 换成 `’`，而 App 自己在拒绝卡上印的正是弯撇号那一版）⇒ **同一个词写两遍
//  结构上就是重复**，`AssistantLexiconL10nTests.noDuplicatesWithinOneLanguage` 当场变红。
//  本机实测：折叠之后全文 **13 张表的 fr 半边共 16 条**是这样的副本，已逐条删掉
//  （`domain` 3 条 / `verbTeach` 3 / `verbLog` 3 / `verbEdit` 1 / `qFunctionWords` 1 /
//   `sDayToday` 1 / 其余六张各 1）。⇒ 每个词**只留直撇号**那一种写法，两种键入都命中。

// MARK: - 1. 语言与词块

/// R-Q 补的四门语言。⚠️ 中英不在这里 —— 它们的词仍然写在各自表的字面量里
/// （那两半有 CJK/ASCII 这个可判据的巧合，四语没有）。
enum AssistantLexiconLanguage: String, CaseIterable, Sendable {
    case fr, de, es, pt
}

/// 一张表的**四语半边**。四个具名字段 = 四门语言各自的词。
///
/// ⭐ 顺序固定（fr → de → es → pt），⛔ 别改成字典：字典遍历顺序不确定，
///    而这些数组会进 `domainLexicon` 这类**评测台 golden 逐字节比对**的判据。
struct LexiconBlock: Sendable {
    let fr: [String]
    let de: [String]
    let es: [String]
    let pt: [String]

    init(fr: [String] = [], de: [String] = [], es: [String] = [], pt: [String] = []) {
        self.fr = fr; self.de = de; self.es = es; self.pt = pt
    }

    func words(_ lang: AssistantLexiconLanguage) -> [String] {
        switch lang {
        case .fr: return fr
        case .de: return de
        case .es: return es
        case .pt: return pt
        }
    }

    /// 四门语言拼起来，**保序去重**。
    ///
    /// ⚠️⚠️ **去重不是「有人抄了两遍」的遮羞布，是一句关于世界的事实**：
    /// 西语与葡语共用大量词（`gasto` / `categoria` / `reembolso` / `saldo` / `eliminar`），
    /// 而「es 这一族有没有 `gasto`」与「pt 这一族有没有 `gasto`」是**两个**问题，
    /// 两边都必须答「有」—— 对称测试读的是 `fr/de/es/pt` 四个字段，
    /// 而生产表读的是这里去重之后的结果。
    /// ⛔ 别为了让 `domainLexicon` 里不出现重复而从 pt 那一族里删掉 `gasto`：
    ///    那会让「pt 到底收没收支出这个词」变成一句要靠读 es 那一行才能回答的话。
    var all: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for word in fr + de + es + pt {
            let key = AssistantRouterRules.normalize(word)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            out.append(word)
        }
        return out
    }
}

// MARK: - 2. 合流（把四语半边接到中英两半后面）

enum AssistantLexiconL10n {

    /// 中英基表 + 四语半边，**保序去重**（四语里已经在基表里的词不重复列出）。
    ///
    /// ⚠️ 基表在前：中英两半的表序都是有理由的（碑写在各自的表上），
    /// 四语一律追加在后 ⇒ **零行为改动**在中英两半上是结构性的，不是靠人眼核对的。
    static func merge(base: [String], _ block: LexiconBlock) -> [String] {
        var seen = Set(base.map(AssistantRouterRules.normalize))
        var out = base
        for word in block.all {
            let key = AssistantRouterRules.normalize(word)
            guard seen.insert(key).inserted else { continue }
            out.append(word)
        }
        return out
    }

    // MARK: - 3. 域内词表（`AssistantRouterRules.domainLexicon`）
    //
    // ⚠️ 收的是**账本名词**与**这个 App 的功能名**。⛔ 通用动词（faire / machen /
    //    hacer / fazer）、⛔ 通用疑问词、⛔ 短功能词一个不许进。

    static let domain = LexiconBlock(
        fr: [
            // 账本本体（译文里的词：Transactions / Commerçant / Montant …）
            "dépense", "depense", "dépenses", "depenses", "dépensé", "depense de",
            "achat", "achats", "acheté", "achete",
            "facture", "factures", "reçu", "recu", "ticket de caisse",
            "livre de comptes", "relevé", "releve", "solde",
            "commerçant", "commercant", "montant", "revenu", "revenus",
            // ⚠️ 「付」那一族（评测台 dev 当场打出来的：「la dernière fois que j'ai
            //    **payé** chez Fnac」整句被判域外）—— 中英两半早有「付了 / paid」。
            "payé", "paye", "paiement", "paiements",
            "remboursement", "remboursements", "remboursé", "rembourse",
            // 设置面
            "devise", "devises", "catégorie", "categorie", "catégories", "categories",
            "règle", "regle", "règles", "regles", "langue",
            "abonnement", "abonnements", "récurrent", "recurrent", "récurrents",
            "paiement récurrent", "paiements récurrents",
            "sauvegarde", "exporter", "importer", "verrouillage",
            "jour de paie", "période de facturation", "periode de facturation",
            "cycle mensuel", "taux de change",
            // ⭐⭐ 刷卡记账回执那颗开关的门面句（2026-08-31，同中英半边那一组）。
            //    ⚠️ 补之前实测「plus de confirmation quand je paie」整句 `outOfScope` ——
            //    域闸在动词裁定之前，能力表那边有标记也救不了（碑在
            //    `AssistantRouterRules.domainLexiconBase` 那一组）。
            //    ⛔ **裸的 `confirmation` 一门语言都不收**：它在四语里同样是通用词
            //    （「confirmation de vol」= 航班确认单），收了就是把闸门拆了 ——
            //    收的是**词组**，词组里那半个词才是账本语境。
            "confirmation de paiement", "confirmation après paiement",
            "sans confirmation", "plus de confirmation",
            // 模块名与页面名（用户会直接叫它们）
            "objectif d'épargne", "objectif depargne", "épargne", "epargne",
            "carte prépayée", "carte prepayee", "carte cadeau",
            // ⭐ B068（2026-10-13）：课时卡的法语界面名（`translations/fr.part35/74`：carte de séances /
            //   cartes à séances）。补词前零模型实测「comment enregistrer une carte de séances」整句 outOfScope。
            //   ⛔ 裸的 `séance(s)` 不收（「j'ai une séance de sport demain」）。
            "carte de séances", "cartes de séances", "carte à séances", "cartes à séances",
            "carte de seances", "cartes a seances",
            "note de frais", "notes de frais", "avance",
            "prêts et emprunts", "prêté", "prete a", "emprunté", "emprunte",
            "calculateur de partage", "compteur", "bibliothèque de fonctions",
            "cadeaux et coups de main", "mode d'emploi",
            "recharge", "rechargé", "recharge de", "mis de côté", "mis de cote",
            // ⭐⭐ 波 1 门面句（2026-09-01）。⚠️ 词源**照本文件头那条纪律**取自这个 App
            //   自己的法语界面（`translations/fr.part*.json`）：
            //   「诊断信息」= `Diagnostics`、「回顾 AI 短评」= `Mot de fin par l'IA`、
            //   「看回顾」= `Rétrospectives` —— ⛔ 不是从词典里查一个同义词。
            // ⛔⛔ **裸的 `commentaire` 一个都不收**：`verbTeach` 收了裸的 `comment`
            //   （那块碑写着「这个 App 的法语界面把备注叫 Note，撞不上」），而 teach
            //   **命中即定案** ⇒ 一句「plus de commentaire IA」会被判成问路。
            //   ⇒ 短评这一族只收界面上那个词组 `mot de fin`。
            // ⭐ 波 5（2026-09-02 · B5-01）：**分析那一面的名字**（屏幕上逐字是 `Analyse`）。
            //   ⚠️ 收的是**带冠词的词组**，⛔ 裸的 `analyse` 一个不收 —— 那是法语
            //   最常见的名词/动词之一（`il analyse la situation`），与 `review` 那条
            //   「屏幕上的真功能名仍然只收词组」逐字同一条标准。
            //   ⚠️ 回顾那一族（`rétrospective` 一行）与账单那一族早就在这张表里。
            "l'analyse", "lanalyse", "onglet analyse", "page d'analyse", "page danalyse",
            "mot de fin", "rétrospective", "retrospective", "rétrospectives",
            "raccourci", "raccourcis", "diagnostic",
            // ⭐ 波 1 收尾修（2026-09-01）：读设置的「无话题词」那一档 ——
            //   补之前实测「mes réglages actuels」整句 `outOfScope`（碑在
            //   `AssistantRouterRules.domainLexiconBase` 那一组）。
            //   ⛔ 裸的 `réglage`（单数）不收：`réglage du volume` 一类通用说法太多；
            //   收的是带主语的词组，与「你能做什么」那一族同一条标准。
            "mes réglages", "mes reglages",
            // 「你能做什么」/「你替我改了什么」——⚠️ 收的是**整个词组**，
            //   ⛔ 不是裸的 `faire` / `changé`（那两个词在每一句法语里都在）。
            "que pouvez-vous faire", "que savez-vous faire", "vous pouvez faire quoi",
            "qu'avez-vous changé", "quavez-vous change",
            "vous avez changé quoi", "ce que vous avez changé",
            // ⭐⭐ 波 2 门面句（2026-09-01）。词源取自这个 App 自己的法语界面
            //   （两张多成员概念卡 = `Poches` / `Avec les autres`；
            //    「跳过这期」= `Ignorer cette échéance`；「税务年份」= `Année fiscale`）。
            //   ⛔ 裸的 `poche`（单数）不收：`de l'argent de poche` 一类说法太多；
            //   收的是屏幕上那个复数卡名。⛔ 裸的 `ignorer` / `sauter` 不收（通用动词）。
            //   ⚠️⚠️ **⛔ 裸的 `avec les autres` 同样不收**（2026-09-02 收账批收窄，
            //   六语同批）：它是能挂在任意动词后面的**介词短语** ——
            //   「je veux partager ça avec les autres」实跑 domain=true，
            //   一句与账本无关的话进了域内。碰撞关那条标准与 base 里
            //   `with others` 那一段逐字同源，⛔ 别只改英文那半张表。
            "poches",
            "activer avec les autres", "désactiver avec les autres",
            "desactiver avec les autres", "masquer avec les autres",
            "ignorer cette échéance", "ignorer cette echeance", "ignorer ce mois",
            "sauter ce mois",
            // ⚠️⚠️ **`fiscaux`（阳性复数）必须显式列**：`fiscal` ⊄ `fiscaux`、
            //   `fiscale` ⊄ `fiscaux`（本表按**子串**认）。罗曼语系的 -al 复数
            //   ⛔ 不是加 s ——「documents fiscaux 2025」实跑整句 outOfScope。
            //   `fiscales`（阴性复数）今天靠 `fiscale` 兜住是拼写巧合，一并显式化。
            "fiscal", "fiscale", "fiscales", "fiscaux", "impôts", "impots",
            // ⚠️⚠️ **「房租」那一族的四语半边**（2026-09-01 波 2 补，这是
            //   「中英两张表不对称」那个形状在**六语**上的又一次复发）：
            //   「房租 / rent」中英两半从 W2 起就在，而 fr/de/es/pt 一个都没有 ——
            //   实跑「le loyer est de 900 ce mois-ci, et non pas 850」整句 `outOfScope`，
            //   而那正是 B2-06 的法语门面句。
            //   ⛔ **裸的 `loyer` 不收**：英文的 `employer` 里正夹着它
            //   （同 `Asda`/`as`、`important`/`import` 那两个坑）——收的是带冠词的词组。
            "le loyer", "du loyer", "mon loyer",
            // ⭐⭐ **波 3 门面句的四语半边**（2026-09-02，蓝图 §3 波3 表）——
            //    这是「新说法必须进域内表」那条纪律的**第 12 次**执行。
            //    收词标准一寸没放松：⛔ 裸的 `note` / `nota` / `notiz`（`notebook` /
            //    `notado` / `Notizbuch` 里都夹着它）、⛔ 裸的 `partagé` / `geteilt` /
            //    `compartido` / `partilhado`（「partagé sur Instagram」是一句与账本
            //    无关的话；`mitgeteilt` 里正夹着 `geteilt`）、⛔ 裸的 `impôt` /
            //    `steuer` / `impuesto` / `imposto`（「这个月交了 200 税」是一句普通记账）
            //    一个都不收 —— ⇒ 收的一律是**带分隔符的功能名**或**词组**。
            "note :", "remarque :", "on partage", "chacun sa part", "moitié moitié", "moitie moitie", "pour les impôts", "pour les impots", "sans carte", "sans nom de carte",
            // ⭐⭐ **波 4 门面句的四语半边**（2026-09-02，蓝图 §3 波4 表）——
            //    这是「新说法必须进域内表」那条纪律的**第 13 次**执行。
            //  · **保修**（B4-04）：这个词在四语里都是详情页那一行的名字。
            //    ⚠️ 已知代价**如实记并接受**：「une garantie de qualité」这类与账本
            //    无关的句子会过闸 —— 落点是一张 chips 卡（看得见、点一下就走），
            //    而反方向是「我明明在给这一笔登记保修却被顶回来」。
            //  · **报销差额**（B4-05）：⛔ **一个词都不补** —— `remboursement` /
            //    `erstattung` / `reembolso` 早在这张表的「账本本体」那一段里，
            //    四语门面句一句都不缺（⛔ 别顺手再列一遍，`domainLexiconIsWellFormed`
            //    的去重断言真的红过）。
            //  · **还款**（B4-06）：同上 —— `prêté`/`geliehen`/`me debe`/`emprestei`
            //    那一族早在表里。
            //  · **撤销你刚才那步**（B4-07）：⛔ **裸的 `annuler` / `rückgängig` /
            //    `deshacer` / `desfazer` 一个都不收**（它在任何一个 App 里都是通用词，
            //    而且是「取消这张卡」共用的那个动词）—— 收的是**带宾语「你」**的词组。
            "garantie", "sous garantie",
            "annule ce que tu viens", "annule ta dernière", "annule ta derniere",
            "reviens sur ce que tu viens",
            // ⭐ AW2-F04（2026-10-31）：记账表单的屏幕名（「打开记账表单」那一族要过的第一张表 ——
            //   域闸 / 动词先验 / 目录，缺一张就断在那一层；修前四语这一句整句判域外）。
            "formulaire de saisie",
        ],
        de: [
            // 账本本体（译文里的词：Buchungen / Händler / Betrag …）
            "ausgabe", "ausgaben", "ausgegeben", "bezahlt", "gekauft",
            "buchung", "buchungen", "eintrag", "einträge", "eintraege",
            // ⚠️ **动词形与名词形不互相包含**（`buchung` 里没有 `buchen`）——
            //    这与 es/pt 补 `reembolsar`（名词是 `reembolso`）是**同一个类**，
            //    本轮由 dev 语料打出来两次。⛔ 裸的 `buch` 不收（Buch = 书）。
            "buchen", "buche", "verbuchen", "verbuche",
            "beleg", "quittung", "rechnung", "rechnungen", "kassenbon",
            "kontobuch", "kontostand", "guthaben", "händler", "haendler", "betrag", "beträge",
            "einkommen", "erstattung", "erstattungen", "erstattet", "erstatten",
            // 设置面
            "währung", "waehrung", "kategorie", "kategorien", "regel", "regeln", "sprache",
            "abonnement", "dauerauftrag", "daueraufträge", "dauerauftraege",
            "wiederkehrend", "wiederkehrende buchung",
            "backup", "exportieren", "importieren", "app-sperre", "sperre",
            "zahltag", "abrechnungszeitraum", "monatszyklus", "wechselkurs",
            // ⭐ 刷卡记账回执（同 fr 那条碑，⛔ 裸的 `bestätigung` 不收）。
            //   ⚠️ 变音符两种写法都要（表里其它条目同款）。
            "zahlungsbestätigung", "zahlungsbestaetigung",
            "bestätigung bei kartenzahlung", "bestaetigung bei kartenzahlung",
            "ohne bestätigung", "ohne bestaetigung", "keine bestätigung", "keine bestaetigung",
            // 模块名与页面名
            "sparziel", "zurückgelegt", "zurueckgelegt", "einlage",
            // ⚠️ 2026-09-05：此前「setze mein Monatsbudget auf 2000」靠英文条目 `budget`
            //    的**子串**过闸；域内表的拉丁单词改判词边界后（碑在
            //    `AssistantRouterRules.hasDomainWord`），复合词里的 budget 不再算数 ——
            //    德语自己的说法要自己收（四语半边照旧按子串，复合词照旧读得出）。
            "monatsbudget", "jahresbudget", "budget",
            "guthabenkarte", "geschenkkarte", "prepaid-karte",
            // ⭐ B068（2026-10-13）：课时卡的德语界面名（`translations/de.part35/74`：Mehrfachkarte）。
            //   ⛔ 裸的 `Sitzung` / `Einheiten` 不收（通用词）。
            "mehrfachkarte", "mehrfachkarten",
            "spesenabrechnung", "spesen", "auslage", "auslagen",
            "geliehen", "verliehen", "rechnungsteiler", "zähler", "zaehler",
            "funktionsbibliothek", "geschenke & gefallen", "anleitung",
            "aufladung", "aufgeladen",
            // ⭐⭐ 波 1 门面句（2026-09-01）。词源取自这个 App 自己的德语界面
            //   （「诊断信息」= `Diagnose`、「回顾 AI 短评」= `KI-Schlusswort im Rückblick`、
            //   「看回顾」= `Rückblicke`）。⚠️ 变音符两种写法都要（同上面几条）。
            // ⛔ 裸的 `notiz` / `kommentar` 不收：前者是备注那一格，后者在德语里
            //   到处都是 —— 收的是界面上那个专名 `schlusswort`。
            // ⭐ 波 5（同 fr 那段碑）：屏幕上那个 Tab 的德语标签逐字是 `Analyse`。
            //   ⚠️ 变音符两种写法在这一族上不适用（`Analyse` 没有变音符）。
            "die analyse", "tab analyse", "analyseseite",
            "schlusswort", "rückblick", "rueckblick", "rückblicke", "rueckblicke",
            "kurzbefehl", "kurzbefehle", "diagnose",
            // ⭐ 波 1 收尾修（同 fr 那条）。⚠️ 写的是 `meine einstellungen` 而不是
            //   `meine aktuellen einstellungen` —— 后者是能力表那一条的整句，
            //   而域内表要能被**任何**说法命中；反过来 `meineeinstellungen`
            //   ⛔ **不是** `meineaktuelleneinstellungen` 的子串，所以⛔ 别把这条写长。
            //   ⛔ 裸的 `einstellung` 不收（`Kameraeinstellung` 一类复合词太多）。
            "meine einstellungen",
            // 「你能做什么」/「你替我改了什么」。⚠️ ⛔ 裸的 `machen` / `geändert` 不收。
            "was kannst du", "was kann diese app", "was kannst du alles",
            // ⭐⭐ 波 2 门面句（2026-09-01）。词源取自这个 App 自己的德语界面
            //   （`Taschen` / `Mit anderen` / `Diesen Zeitraum überspringen` / `Steuerjahr`）。
            //   ⛔ 裸的 `Tasche`（单数）不收；⛔ 裸的 `überspringen` 不收（通用动词）。
            //   ⚠️⚠️ ⛔ 裸的 `mit anderen` 同样不收（2026-09-02 收账批，六语同批）：
            //   「ich möchte das mit anderen teilen」实跑 domain=true。理由与
            //   `AssistantRouter.domainLexiconBase` 里 `with others` 那一段逐字同源。
            "taschen",
            "mit anderen einschalten", "mit anderen ausschalten", "mit anderen ausblenden",
            "diesen zeitraum überspringen", "diesen zeitraum ueberspringen",
            "diesen monat überspringen", "diesen monat ueberspringen",
            "steuerjahr", "steuererklärung", "steuererklaerung",
            // ⚠️ 同 fr 那一条（「房租」的四语半边）。`miete` 在英文里不嵌在任何词里。
            "miete", "mietzahlung",
            "was hast du geändert", "was hast du geaendert",
            "was du geändert hast", "was du geaendert hast",
            // ⭐⭐ **波 3 门面句的四语半边**（2026-09-02，蓝图 §3 波3 表）——
            //    这是「新说法必须进域内表」那条纪律的**第 12 次**执行。
            //    收词标准一寸没放松：⛔ 裸的 `note` / `nota` / `notiz`（`notebook` /
            //    `notado` / `Notizbuch` 里都夹着它）、⛔ 裸的 `partagé` / `geteilt` /
            //    `compartido` / `partilhado`（「partagé sur Instagram」是一句与账本
            //    无关的话；`mitgeteilt` 里正夹着 `geteilt`）、⛔ 裸的 `impôt` /
            //    `steuer` / `impuesto` / `imposto`（「这个月交了 200 税」是一句普通记账）
            //    一个都不收 —— ⇒ 收的一律是**带分隔符的功能名**或**词组**。
            "notiz:", "anmerkung:", "wir teilen", "halbe halbe", "geteilte rechnung", "für die steuer", "fuer die steuer", "steuerlich absetzbar", "ohne karte", "ohne kartenname",
            // ⭐⭐ **波 4 门面句的四语半边**（2026-09-02，蓝图 §3 波4 表）——
            //    这是「新说法必须进域内表」那条纪律的**第 13 次**执行。
            //  · **保修**（B4-04）：这个词在四语里都是详情页那一行的名字。
            //    ⚠️ 已知代价**如实记并接受**：「une garantie de qualité」这类与账本
            //    无关的句子会过闸 —— 落点是一张 chips 卡（看得见、点一下就走），
            //    而反方向是「我明明在给这一笔登记保修却被顶回来」。
            //  · **报销差额**（B4-05）：⛔ **一个词都不补** —— `remboursement` /
            //    `erstattung` / `reembolso` 早在这张表的「账本本体」那一段里，
            //    四语门面句一句都不缺（⛔ 别顺手再列一遍，`domainLexiconIsWellFormed`
            //    的去重断言真的红过）。
            //  · **还款**（B4-06）：同上 —— `prêté`/`geliehen`/`me debe`/`emprestei`
            //    那一族早在表里。
            //  · **撤销你刚才那步**（B4-07）：⛔ **裸的 `annuler` / `rückgängig` /
            //    `deshacer` / `desfazer` 一个都不收**（它在任何一个 App 里都是通用词，
            //    而且是「取消这张卡」共用的那个动词）—— 收的是**带宾语「你」**的词组。
            "garantie", "gewährleistung", "gewaehrleistung",
            "zurückgezahlt", "zurueckgezahlt", "zurückbekommen", "zurueckbekommen",
            "mach das rückgängig was du", "mach das rueckgaengig was du",
            "nimm deine letzte änderung zurück", "nimm deine letzte aenderung zurueck",
            // ⭐ AW2-F04（同 fr 那条）。
            "erfassungsformular",
        ],
        es: [
            // 账本本体（译文里的词：Movimientos / Comercio / Importe …）
            "gasto", "gastos", "gasté", "gaste", "gastado",
            "pagué", "pague", "pagado", "compra", "compras", "comprado",
            "recibo", "recibos", "factura", "facturas",
            "libro de cuentas", "movimiento", "movimientos", "apunte", "apuntes",
            "comercio", "importe", "importes", "ingreso", "ingresos", "saldo",
            "reembolso", "reembolsos", "reembolsado", "reembolsar",
            // 设置面
            // ⚠️ 「预算」这个词**本身**必须在域内表里（探针当场打出来的漏认）：
            //    它在 `capBudgetSet` 里有，但那张表要等动词判成 configure 之后才查 ——
            //    域闸在更前面（同 §7-工程-19 那条一模一样的形状，一天之内撞了两次）。
            "presupuesto", "presupuestos",
            "moneda", "divisa", "categoría", "categoria", "categorías", "categorias",
            "regla", "reglas", "idioma",
            "suscripción", "suscripcion", "recurrente", "recurrentes", "pago recurrente",
            "copia de seguridad", "exportar", "importar", "bloqueo",
            "día de pago", "dia de pago", "periodo de facturación", "periodo de facturacion",
            "ciclo mensual", "tipo de cambio",
            // ⭐ 刷卡记账回执（同 fr 那条碑，⛔ 裸的 `confirmación` 不收）。
            "confirmación de pago", "confirmacion de pago",
            "sin confirmación", "sin confirmacion",
            // 模块名与页面名
            "objetivo de ahorro", "ahorro", "ahorrado", "apartado",
            "tarjeta prepago", "tarjeta regalo",
            // ⭐ B068（2026-10-13）：课时卡的西语界面名（`translations/es.part35/74`：bono de sesiones）。
            //   ⛔ 裸的 `sesión` / `sesiones` 不收（「tengo sesiones de terapia」）。
            "bono de sesiones", "bonos de sesiones",
            "gastos a reembolsar", "adelanto", "adelantos",
            "préstamo", "prestamo", "préstamos", "prestamos", "me debe", "le debo",
            "calculadora de reparto", "recuento", "biblioteca de funciones",
            "regalos y favores", "cómo se usa", "como se usa",
            "recarga", "recargado",
            // ⭐⭐ 波 1 门面句（2026-09-01）。词源取自这个 App 自己的西语界面
            //   （「诊断信息」= `Diagnóstico`、「回顾 AI 短评」= `Nota final de la IA`、
            //   「看回顾」= `Resúmenes`）。⚠️ 重音两种写法都要（同上面几条）。
            // ⛔ 裸的 `nota` 不收（3 字符且到处都是）——收的是界面上那个词组 `nota final`。
            // ⭐ 波 5（同 fr 那段碑）：屏幕上那个 Tab 的西语标签逐字是 `Análisis`。
            //   ⚠️ 重音两种写法都要（`normalize` 不折重音）。
            "el análisis", "el analisis", "pestaña de análisis", "pestana de analisis",
            "nota final", "resumen", "resúmenes", "resumenes",
            "atajo", "atajos", "diagnóstico", "diagnostico",
            // ⭐ 波 1 收尾修（同 fr 那条）。⛔ 裸的 `ajuste` 不收。
            "mis ajustes",
            // 「你能做什么」/「你替我改了什么」。⚠️ ⛔ 裸的 `hacer` / `cambiado` 不收。
            "qué puedes hacer", "que puedes hacer", "qué sabes hacer", "que sabes hacer",
            "qué has cambiado", "que has cambiado", "lo que has cambiado",
            // ⭐⭐ 波 2 门面句（2026-09-01）。词源取自这个 App 自己的西语界面
            //   （`Bolsillos` / `Con otros` / `Omitir este periodo` / `Año fiscal`）。
            //   ⛔ 裸的 `bolsillo`（单数）不收；⛔ 裸的 `omitir` 不收（通用动词）。
            //   ⚠️⚠️ ⛔ 裸的 `con otros` 同样不收（2026-09-02 收账批，六语同批）：
            //   「quiero compartir esto con otros」实跑 domain=true。理由同 base 里
            //   `with others` 那一段。
            "bolsillos",
            "activar con otros", "desactivar con otros", "ocultar con otros",
            "omitir este periodo", "omitir este período", "omitir este mes",
            // ⚠️ `fiscales` 今天靠 `fiscal` 兜住是拼写巧合（`fiscal` ⊂ `fiscales`），
            //   照 fr 那条同时列单复数的形状显式化。
            "fiscal", "fiscales", "impuestos", "declaración de la renta", "declaracion de la renta",
            // ⚠️ 同 fr 那一条（「房租」的四语半边）。
            "alquiler",
            // ⭐⭐ **波 3 门面句的四语半边**（2026-09-02，蓝图 §3 波3 表）——
            //    这是「新说法必须进域内表」那条纪律的**第 12 次**执行。
            //    收词标准一寸没放松：⛔ 裸的 `note` / `nota` / `notiz`（`notebook` /
            //    `notado` / `Notizbuch` 里都夹着它）、⛔ 裸的 `partagé` / `geteilt` /
            //    `compartido` / `partilhado`（「partagé sur Instagram」是一句与账本
            //    无关的话；`mitgeteilt` 里正夹着 `geteilt`）、⛔ 裸的 `impôt` /
            //    `steuer` / `impuesto` / `imposto`（「这个月交了 200 税」是一句普通记账）
            //    一个都不收 —— ⇒ 收的一律是**带分隔符的功能名**或**词组**。
            "nota:", "observación:", "observacion:", "a medias", "mitad y mitad", "para impuestos", "para la declaración", "para la declaracion", "sin tarjeta", "sin nombre de tarjeta",
            // ⭐⭐ **波 4 门面句的四语半边**（2026-09-02，蓝图 §3 波4 表）——
            //    这是「新说法必须进域内表」那条纪律的**第 13 次**执行。
            //  · **保修**（B4-04）：这个词在四语里都是详情页那一行的名字。
            //    ⚠️ 已知代价**如实记并接受**：「una garantía de calidad」这类与账本
            //    无关的句子会过闸 —— 落点是一张 chips 卡（看得见、点一下就走），
            //    而反方向是「我明明在给这一笔登记保修却被顶回来」。
            //  · **报销差额 / 还款**（B4-05 / B4-06）：⚠️⚠️ **原来这里写着「一个词都不补」，
            //    本机实跑当场证伪，逐条订正**——「solo me han devuelto 30」
            //    「só me devolveram 30」「Paul hat mir die 300 zurückgezahlt」
            //    三句 `domain=false` ⇒ **整句域外**（`reembolso` / `me debe` 那两族
            //    一个字都没被这几句话命中：用户说的是「还给我」不是「报销」）。
            //    ⛔ 裸的 `devuelto` / `devolveu` 不收（「devolvió el libro」= 还书）——
            //    收的是**带间接宾语「我」**的词组（`me ha devuelto` / `devolveu-me`），
            //    它只可能是在说钱。
            //  · **撤销你刚才那步**（B4-07）：⛔ **裸的 `deshacer` / `desfazer`
            //    一个都不收**（通用词，且与「取消这张卡」共用）—— 收的是带宾语「你」的词组。
            "garantía", "garantia", "en garantía",
            "me ha devuelto", "me han devuelto", "me devolvió", "me devolvio", "me devolvieron",
            "deshaz lo que acabas", "deshaz tu último cambio", "deshaz tu ultimo cambio",
            // ⭐ AW2-F04（同 fr 那条）。
            "formulario de registro",
        ],
        pt: [
            // 账本本体（译文里的词：Transações / Comerciante / Montante …）
            "gasto", "gastos", "gastei", "despesa", "despesas",
            "paguei", "pago", "comprei", "compra", "compras",
            "recibo", "recibos", "fatura", "faturas", "factura", "facturas",
            "livro de contas", "transação", "transacao", "transações", "transacoes",
            "lançamento", "lancamento", "lançamentos", "lancamentos",
            "comerciante", "montante", "montantes", "saldo", "extrato",
            // ⚠️⚠️ ⛔ **「receita」刻意不收**（评测台域外语料 `pt-oos-recipe` 当场打出来的）：
            //    它在葡语里同时是「收入」和「**食谱**」—— 一句「dá-me uma receita de
            //    bacalhau」会被判成域内。收词标准原话是「这个词单独出现时，句子几乎
            //    不可能与这个 App 无关」，而它不满足。收入那一档改收无歧义的 `rendimento`。
            "rendimento", "rendimentos",
            "reembolso", "reembolsos", "reembolsado", "reembolsar",
            // 设置面
            // ⚠️ 同 es 那条：「预算」这个词本身要进域内表。
            "orçamento", "orcamento", "orçamentos",
            "moeda", "moedas", "categoria", "categorias", "regra", "regras", "idioma",
            "assinatura", "subscrição", "subscricao", "recorrente", "recorrentes",
            "pagamento recorrente",
            "cópia de segurança", "copia de seguranca", "exportar", "importar", "bloqueio",
            "dia de pagamento", "período de faturação", "periodo de faturacao",
            "ciclo mensal", "taxa de câmbio", "taxa de cambio",
            // ⭐ 刷卡记账回执（同 fr 那条碑，⛔ 裸的 `confirmação` 不收）。
            "confirmação de pagamento", "confirmacao de pagamento",
            "sem confirmação", "sem confirmacao",
            // 模块名与页面名
            "objetivo de poupança", "objetivo de poupanca", "poupança", "poupanca",
            "posto de lado", "cartão pré-pago", "cartao pre-pago", "cartão presente",
            // ⭐ B068（2026-10-13）：课时卡的葡语界面名（`translations/pt.part35/74`：cartão de sessões）。
            //   ⛔ 裸的 `sessão` / `sessões` 不收（「tenho sessões de fisioterapia」）。
            "cartão de sessões", "cartao de sessoes", "cartões de sessões", "cartoes de sessoes",
            "despesas a reembolsar", "adiantamento", "adiantamentos",
            "empréstimo", "emprestimo", "empréstimos", "emprestimos", "deve-me", "devo a",
            "calculadora de divisão", "contagem", "biblioteca de funções",
            "presentes e favores", "como usar",
            "carregamento", "carreguei",
            // ⭐⭐ 波 1 门面句（2026-09-01）。词源取自这个 App 自己的葡语界面
            //   （「诊断信息」= `Diagnóstico`、「回顾 AI 短评」= `Nota final da IA`、
            //   「看回顾」= `Retrospetivas`）。⚠️ 重音与欧葡/巴葡两种拼法都要。
            // ⛔ 裸的 `nota` 不收（同 es 那条）——收的是界面上那个词组 `nota final`。
            // ⭐ 波 5（同 fr 那段碑）：屏幕上那个 Tab 的葡语标签逐字是 `Análise`。
            "a análise", "a analise", "separador análise", "separador analise",
            "nota final", "retrospetiva", "retrospectiva", "retrospetivas", "retrospectivas",
            "atalho", "atalhos", "diagnóstico", "diagnostico",
            // ⭐ 波 1 收尾修（同 fr 那条）。⛔ 裸的 `definição` 不收（它在葡语里
            //   首先是「定义」）；收的是这个 App 设置页自己那个词组。
            "as minhas definições", "as minhas definicoes",
            // 「你能做什么」/「你替我改了什么」。⚠️ ⛔ 裸的 `fazer` / `mudou` 不收。
            "o que você pode fazer", "o que voce pode fazer", "o que consegue fazer",
            "o que você mudou", "o que voce mudou", "o que você alterou",
            "o que voce alterou",
            // ⭐⭐ 波 2 门面句（2026-09-01）。词源取自这个 App 自己的葡语界面
            //   （`Bolsos` / `Com outros` / `Ignorar este período` / `Ano fiscal`）。
            //   ⛔ 裸的 `bolso`（单数）不收；⛔ 裸的 `ignorar` 不收（通用动词）。
            //   ⚠️⚠️ ⛔ 裸的 `com outros` 同样不收（2026-09-02 收账批，六语同批）：
            //   「quero jogar futebol com outros」实跑 domain=true。理由同 base 里
            //   `with others` 那一段。
            "bolsos",
            "ativar com outros", "desativar com outros", "ocultar com outros",
            "ignorar este período", "ignorar este periodo", "ignorar este mês",
            "ignorar este mes",
            // ⚠️⚠️ **`fiscais` 必须显式列**：`fiscal` ⊄ `fiscais`（-al → -ais）。
            //   葡语界面上印的正是复数 ——「税务标记」= `Registos fiscais`
            //   （`translations/pt.part37.json`），而这条能力自己那颗导出钮写着
            //   `Exportar registos fiscais (CSV)`（`pt.part27.json`）。
            //   不补它的代价实跑过：「exportar os dados fiscais」候选只剩
            //   `exportLedger` ⇒ 零模型确定性落成**导出整本账**。
            "fiscal", "fiscais", "impostos", "declaração de impostos", "declaracao de impostos",
            // ⚠️ 同 fr 那一条（「房租」的四语半边）。⛔ **裸的 `renda` 不收**：
            //   葡语的 `aprenda`（aprender 的祈使）里正夹着它 —— 收的是带冠词的词组
            //   与另一个说法 `aluguer`（`aprenda` 里不含 `arenda`，已实测）。
            "a renda", "de renda", "aluguer",
            // ⭐⭐ **波 3 门面句的四语半边**（2026-09-02，蓝图 §3 波3 表）——
            //    这是「新说法必须进域内表」那条纪律的**第 12 次**执行。
            //    收词标准一寸没放松：⛔ 裸的 `note` / `nota` / `notiz`（`notebook` /
            //    `notado` / `Notizbuch` 里都夹着它）、⛔ 裸的 `partagé` / `geteilt` /
            //    `compartido` / `partilhado`（「partagé sur Instagram」是一句与账本
            //    无关的话；`mitgeteilt` 里正夹着 `geteilt`）、⛔ 裸的 `impôt` /
            //    `steuer` / `impuesto` / `imposto`（「这个月交了 200 税」是一句普通记账）
            //    一个都不收 —— ⇒ 收的一律是**带分隔符的功能名**或**词组**。
            "nota:", "observação:", "observacao:", "meio a meio", "rachamos a conta", "dividimos", "para impostos", "para a declaração", "para a declaracao", "sem cartão", "sem nome de cartão",
            // ⭐⭐ **波 4 门面句的四语半边**（2026-09-02，蓝图 §3 波4 表）——
            //    这是「新说法必须进域内表」那条纪律的**第 13 次**执行。
            //  · **保修**（B4-04）：这个词在四语里都是详情页那一行的名字。
            //    ⚠️ 已知代价**如实记并接受**：「una garantía de calidad」这类与账本
            //    无关的句子会过闸 —— 落点是一张 chips 卡（看得见、点一下就走），
            //    而反方向是「我明明在给这一笔登记保修却被顶回来」。
            //  · **报销差额 / 还款**（B4-05 / B4-06）：⛔ **一个词都不补** ——
            //    `reembolso` / `me debe` / `emprestei` 那两族早在这张表的
            //    「账本本体」与「模块名」两段里（⛔ 别顺手再列一遍，
            //    `domainLexiconIsWellFormed` 的去重断言真的红过）。
            //  · **撤销你刚才那步**（B4-07）：⛔ **裸的 `deshacer` / `desfazer`
            //    一个都不收**（通用词，且与「取消这张卡」共用）—— 收的是带宾语「你」的词组。
            "garantia", "em garantia",
            "devolveu-me", "me devolveu", "me devolveram", "devolveram-me",
            "desfaz o que acabaste", "anula o que acabaste",
            "desfaz a tua última alteração", "desfaz a tua ultima alteracao",
            // ⭐ AW2-F04（同 fr 那条）。
            "formulário de registo", "formulario de registo",
        ])

    // MARK: - 4. 动词标记（`AssistantRouterRules.verbMarkers`）
    //
    // ⚠️ 这张表**不开域内闸门**（碑在 `domainLexicon`），所以这里可以收
    //    「comment / cuánto / quanto」这类通用疑问词 —— 它们只投票、不开门。
    // ⚠️⚠️ 但 `teach` 那一族**命中即定案**（绝对优先，不比长短），所以它的词
    //    仍然要过「≥4 字符 + 不嵌在别的词里」那道自查。逐条踩过的坑写在下面。

    /// 教（问路）。
    /// ⚠️ 德语**刻意不收裸的 `wie`**：`wieder` / `wieviel` 里都夹着它，
    ///    而 teach 命中即定案 ⇒ 一个 `wie` 会把「ändere das wieder」判成问路。
    /// ⚠️ 葡语**刻意不收裸的 `onde`**：`responde` 里夹着它（r-esp-**onde**）。
    /// ⚠️ 法语的 `comment` 收下了，代价如实记：`commentaire` 里夹着它 ——
    ///    但这个 App 的法语界面把备注那一格叫 `Note`（不是 Commentaire），
    ///    所以撞不上自己的字段名。
    static let verbTeach = LexiconBlock(
        fr: ["comment", "où est", "ou est", "où puis", "ou puis", "où se trouve",
             "où je peux", "ou je peux", "c'est quoi", "cest quoi",
             "qu'est-ce que", "quest-ce que",
             "mode d'emploi", "je ne trouve pas", "est-ce possible",
             "est-ce que je peux", "cette app peut",
             // ⭐ AW2-F04（2026-10-31）：「打开记账表单」的四语半边 —— 表单的名字逐字取自屏幕上那一句
             //   （`ModuleGuide.shortWhere` 里「记账表单」的四语译文）。碑在 base 那一段。
             "ouvre le formulaire de saisie"],
        de: ["wie kann", "wie mache", "wie stelle", "wie finde", "wie ändere", "wie aendere",
             "wo finde", "wo ist", "wo kann", "wo stelle",
             "was bedeutet", "was ist ein", "was ist eine",
             "anleitung", "ich finde nicht", "nicht finden", "kann die app",
             "geht das überhaupt",
             // ⭐ AW2-F04（同 fr 那条）。⚠️ 变音符两种写法都要。
             "öffne das erfassungsformular", "oeffne das erfassungsformular"],
        es: ["cómo", "como puedo", "como se hace", "como se usa", "como hago", "como funciona",
             "dónde está", "donde esta", "dónde puedo", "donde puedo", "dónde se",
             "qué es un", "que es un", "qué es una", "que es una",
             "no encuentro", "se puede", "esta app puede",
             // ⭐ AW2-F04（同 fr 那条）。
             "abre el formulario de registro"],
        pt: ["como faço", "como faco", "como posso", "como se faz", "como usar", "como funciona",
             "onde está", "onde esta", "onde fica", "onde posso", "onde é que",
             "o que é um", "o que e um", "o que é uma",
             "não encontro", "nao encontro", "dá para", "da para", "esta app pode",
             // ⭐ AW2-F04（同 fr 那条）。
             "abre o formulário de registo", "abre o formulario de registo"])
    // ⭐⭐ 波 1 · B1-03（2026-09-01）：「你能做什么」那一族的四语半边。
    //
    // ⚠️⚠️ **它必须在这里，⛔ 光进 domain 与 capCapabilityIndex 两张表不够** ——
    //   2026-09-01 评测台 P5 实测（补这一族之前）：域闸已经放行（domain 那半边补过了），
    //   但**动词先验一票都没有** ⇒ 交给模型 ⇒ `teach-can-do-fr` / `-de` / `-pt`
    //   三条一律被答成 **query**，屏幕上回的是一堆数字，而用户问的是「你都能做什么」。
    //   ⇒ 这是「一句话要过三张表」的又一次实证：域闸 / 动词先验 / 能力先验，缺一张就断在那一层。
    // ⚠️ 收的是**整个词组**（⛔ 不是裸的 faire / machen / hacer / fazer）——
    //   teach 命中即定案，一个通用动词会把一大片句子判成问路。

    /// 「你能做什么」那一族的四语半边（B1-03）。⚠️ 它与 `verbTeach` 是**同一张表**的
    /// 两段（Swift 的 `LexiconBlock` 一个字段只能给一次），所以在 `topics` 那边
    /// 用 `merge` 接的时候两块都要接上 —— 见 `AssistantRouterRules.verbMarkers` 的 `.teach` 那一族。
    static let verbTeachCanDo = LexiconBlock(
        fr: ["que pouvez-vous faire", "que savez-vous faire", "vous pouvez faire quoi",
             "vous savez faire quoi"],
        de: ["was kannst du", "was kann diese app", "was kannst du alles",
             "was kannst du machen"],
        es: ["qué puedes hacer", "que puedes hacer", "qué sabes hacer", "que sabes hacer"],
        pt: ["o que você pode fazer", "o que voce pode fazer", "o que consegue fazer",
             "o que sabe fazer"])

    /// 改（指着某一笔账）。
    static let verbEdit = LexiconBlock(
        fr: ["cette dépense", "cette depense", "cette transaction", "cette écriture",
             "ce montant", "la dernière transaction", "la derniere transaction",
             "je me suis trompé", "je me suis trompe", "mal saisi", "mauvais montant",
             "je viens d'enregistrer",
             // ⚠️ 与英文半边的 `got reimbursed` 对齐：一句「上个月那笔垫付报回来了」
             //    是**改一笔既有账**，⛔ 不是记一笔新账。
             "a été remboursé", "a ete rembourse",
             // ⚠️ 批量动作词：它们只可能作用在**已有的一批账**上，记账句里不出现。
             //    ⛔ 别收裸的 `supprime` / `reclasse 一个词`——收的是带范围词的形态。
             "supprime toutes", "supprime tous", "reclasse",
             // ⭐⭐ **波 4 的四语半边**（2026-09-02 · B4-04 / B4-05 / B4-06）。
             //    ⛔ 裸的 `garantie` 留给域内表（那是**闸门**）；这一族收的是**动作**
             //    （「garantie jusqu'en …」= 保修到某一天），免得一句问路
             //    （「comment enregistrer une garantie」）被从 teach 手里抢走。
             //    ⛔ 裸的 `remboursé` 不收（上面那条 `a été remboursé` 已经是词组形态）；
             //    ⛔ 裸的 `rendu` / `payé` 更不收 —— 那是 `.log` 那一族的动词。
             "garantie jusqu", "seulement remboursé", "seulement rembourse",
             "m'a remboursé", "m'a rembourse", "m'a rendu",
             "supprime ces dépenses", "supprime ces transactions", "efface toutes", "déplace toutes", "marque toutes"],
        de: ["diese buchung", "diesen eintrag", "letzte buchung", "letzten eintrag",
             "vertippt", "falsch erfasst", "falscher betrag", "gerade erfasst",
             "die vorige buchung", "eben eingetragen", "wurde erstattet",
             "lösche alle", "loesche alle", "ordne alle",
             // ⭐ 波 4 的四语半边（见上面 fr 那段碑）。⚠️ 变音符两种写法都要。
             // ⚠️⚠️ **德语这一族必须收「零碎的那半个词」**（本机实跑）：
             //    「Paul hat mir die **300** zurückgezahlt」里那个数把 `hat mir
             //    zurückgezahlt` 劈成两半，而 `prior` 是**裸子串**匹配（⛔ 不认省略号，
             //    碑在 `AssistantRouter.verbMarkers` 的规则句那一段）。
             //    ⇒ 收 `zurückgezahlt` 本身 —— 它在德语里只可能是「把钱还了」。
             "garantie bis", "nur erstattet", "nur zurückbekommen", "nur zurueckbekommen",
             "zurückgezahlt", "zurueckgezahlt", "zurückbekommen", "zurueckbekommen",
             "hat mir zurückgezahlt", "hat mir zurueckgezahlt",
             "lösche diese buchungen", "loesche diese buchungen", "entferne alle buchungen", "verschiebe alle", "markiere alle"],
        es: ["ese movimiento", "este movimiento", "el último movimiento", "el ultimo movimiento",
             "esa transacción", "esa transaccion", "me equivoqué", "me equivoque",
             "importe equivocado", "acabo de registrar", "está mal puesto",
             "me lo reembolsaron",
             "elimina todos", "elimina todas", "reclasifica",
             // ⭐ 波 4 的四语半边（见上面 fr 那段碑）。
             // ⚠️⚠️ **`ese gasto` / `este gasto` 这两条是本机实跑补上的**：
             //    这一族原来只有 `ese movimiento`（界面上那个词），而用户嘴里说的是
             //    `gasto` —— 实跑「elimina ese gasto de Starbucks」`route=unclear`、
             //    「ese gasto debería ser 4.5 y no 45」被 `hasAmountShape` 兜成 **log**
             //    （一句改一笔账被答成记一笔新账）。⇒ 两种说法都要收。
             "ese gasto", "este gasto",
             "garantía hasta", "garantia hasta", "solo me han devuelto",
             "solo me devolvieron", "me ha devuelto", "me devolvió", "me devolvio",
             "borra todos los gastos", "borra todas las transacciones", "mueve todos", "marca todos", "solo reembolsó", "solo reembolso"],
        pt: ["esse lançamento", "esse lancamento", "este lançamento", "este lancamento",
             "último lançamento", "ultimo lancamento", "essa transação", "essa transacao",
             "enganei-me", "me enganei", "montante errado", "acabei de registar",
             "acabei de registrar", "já foi reembolsado", "ja foi reembolsado",
             "elimina todos", "elimina todas", "reclassifica",
             // ⭐ 波 4 的四语半边（见下面那段碑）。
             // ⚠️ `essa despesa` / `esta despesa` 同 es 那两条（实跑补上的）。
             "essa despesa", "esta despesa",
             "garantia até", "garantia ate", "só me devolveram", "so me devolveram",
             "devolveu-me", "me devolveu", "me devolveram", "pagou-me de volta",
             "apaga todas as despesas", "apaga todos os lançamentos", "move todas", "marca todas", "apenas reembolsou", "só reembolsou", "so reembolsou"])

    /// 查（问已有的数）。
    /// ⚠️ 德语只收 `wie viel` / `wie viele`（归一化后 `wieviel` / `wieviele`）——
    ///    ⛔ 别再列一遍 `wieviel`，那是同一条（`normalize` 删空白，同「app 锁」那个跟头）。
    static let verbQuery = LexiconBlock(
        // ⚠️⚠️ **这几条长词组不是啰嗦，是 `prior` 的「先比长短」机制逼出来的**：
        //    「combien j'ai dépensé ce mois-ci」里 query 的 `combien`（7）短于 log 的
        //    `j'ai dépensé`（11）⇒ 一句问话会被判成记一笔。英文那半是**侥幸**
        //    躲过的（`how much` 7 > `spend` 5），四语没有这份运气。
        //    ⛔ 别改成「把 log 的词删短」—— 那会把真正的记账句弄丢。
        fr: ["combien", "combien j'ai", "combien ai-je", "au total",
             "quel commerçant", "quel commercant",
             "quelle catégorie", "quelle categorie", "quand ai-je", "quand est-ce que j'ai",
             "la dernière fois", "la derniere fois",
             "par rapport au mois", "répartition", "repartition", "quel magasin"],
        de: ["wie viel", "wie viel habe ich", "wie viel hat", "wie viele", "wie oft",
             "insgesamt", "welcher händler",
             "welcher haendler", "welche kategorie", "wann habe ich", "im vergleich",
             "aufschlüsselung", "aufschluesselung", "welches geschäft"],
        es: ["cuánto", "cuanto", "cuánto he gastado", "cuánto gasté", "cuánto pagué",
             "cuántas veces", "cuantas veces", "cuántos", "cuantos",
             "en total", "qué comercio", "que comercio", "qué categoría", "que categoria",
             "cuándo fue", "cuando fue", "comparado con", "desglose", "qué tienda"],
        pt: ["quanto", "quanto gastei", "quanto paguei", "quantas vezes", "quantos",
             "no total", "que comerciante",
             "que categoria", "quando foi", "comparado com", "repartição", "reparticao",
             "que loja"])

    /// 配（改设置）。
    /// ⚠️ 德语**刻意不收裸的 `andere`**（= 「别的」）：只收带变音的 `ändere` 与 `ändern`。
    static let verbConfigure = LexiconBlock(
        fr: ["mets mon budget", "mettre mon budget", "change ma", "change le", "changer la",
             "active", "activer", "désactive", "desactive", "désactiver",
             "à partir de maintenant", "a partir de maintenant", "je veux que",
             "règle sur", "regle sur", "période de facturation", "periode de facturation",
             // ⚠️ 英文半边靠裸的 `category` / `subscription` 兜着这两族，
             //    而裸的名词会把「把所有 Tesco 改成某分类」也抢成改设置 ——
             //    ⭐ 四语收的是**词组**（比英文那半更准，这是有意的不对称）。
             "change la", "ajoute une catégorie", "abonnement", "paiement récurrent",
             // ⭐ W2 两族的四语半边（中英同批）。
             "exporte", "exporter", "loyer payé", "loyer paye",
             // ⭐ 波 1 收尾修（2026-09-01）：读设置的「无话题词」那一档 ——
             //   域闸放行之后还得有一票先验，否则整句交给五选一 anyOf（碑在 base 那一段）。
             "mes réglages", "mes reglages",
             // ⭐⭐ **波 4 的四语半边**（2026-09-02 · B4-07）。
             //    ⛔ 裸的 `annule` / `annuler` 一个都不收：它同时是「取消这张卡」
             //    与「撤销我刚记的那一笔」共用的动词（整段理由在 base 那一段）。
             //    ⇒ 收的是**带宾语「你」**的词组。
             "annule ce que tu viens", "annule ta dernière", "annule ta derniere",
             "reviens sur ce que tu viens",
             // ⭐⭐ **波 5 的四语半边**（2026-09-02 · B5-01 / B5-05）。
             //    ⛔ 裸的 `ouvre` / `montre` 一个都不收（它们是所有动词共用的动作词）——
             //    收的是**动作 + 那一面的名字**；次数卡那一族收的是**动作 + 方向**。
             "montre-moi l'analyse", "montre moi lanalyse", "ouvre l'analyse", "ouvre lanalyse",
             "ouvre la rétrospective", "ouvre la retrospective",
             "montre-moi la rétrospective", "emmène-moi", "emmene moi",
             // ⭐ AW2-F03（2026-10-31）：账单那一面（屏幕上的名字逐字是 `Transactions`，`NavigationFace.title`）——
             //   修前四语半边只收了分析 / 回顾两面，「montre-moi les transactions」交给模型 ⇒ 查账卡。
             "montre-moi les transactions", "montre moi les transactions", "ouvre les transactions",
             "compte seulement", "compte aussi", "arrête de compter", "arrete de compter",
             // ⚠️ 卡名带介词的整条形态：⛔ 裸的 `compte` 不收（那是三条能力共用的
             //    动词），而「在**那张卡上**」只可能是这件事。
             "sur le compteur",
             // ⭐ widget 柱子粒度的四语半边（2026-09-02 ④，中英同批 —— 这条纪律
             //    至今翻过五次车，每次都是只加了中文那半）。
             //    词源取**屏幕上那一行**（`Barres du widget`）；⛔ 裸的 `barres` 不收。
             "barres du widget",
             "augmente le budget", "réduis le budget"],
        de: ["stell mein", "setze mein", "setz mein", "ändere", "ändern",
             "aktiviere", "deaktiviere", "schalte ein", "schalte aus",
             "ab jetzt", "von jetzt an", "abrechnungszeitraum", "monatszyklus",
             "stell die", "stelle die", "füge eine kategorie", "dauerauftrag", "abo hinzu",
             "exportiere", "exportieren", "miete bezahlt", "miete gezahlt",
             // ⭐ 波 1 收尾修（同 fr 那条）。
             "meine einstellungen",
             // ⭐ 波 4 的四语半边（同 fr 那段碑）。⚠️ 变音符两种写法都要。
             "mach das rückgängig was du", "mach das rueckgaengig was du",
             "nimm deine letzte änderung zurück", "nimm deine letzte aenderung zurueck",
             // ⭐ 波 5 的四语半边（同 fr 那段碑）。⚠️ 变音符两种写法都要。
             "zeig mir die analyse", "öffne die analyse", "oeffne die analyse",
             "öffne den rückblick", "oeffne den rueckblick", "bring mich zu",
             // ⭐ AW2-F03（同 fr 那条）：账单那一面屏幕上叫 `Buchungen`。
             "zeig mir die buchungen", "öffne die buchungen", "oeffne die buchungen",
             "zähle nur", "zaehle nur", "zähle auch", "zaehle auch",
             "zähle nicht mehr", "zaehle nicht mehr",
             // ⚠️⚠️ **德语必须多收一条带介词的整条形态**：否定词坐在词组中间
             //    （`zähle tee nicht mehr auf dem zähler`），而动词先验是**裸子串**
             //    匹配（⛔ 不认省略号 —— 碑在 `prior` 上）。
             //    ⇒ 收卡名带介词的那一条，它在三个方向上都成立。
             "auf dem zähler", "auf dem zaehler",
             // ⭐ widget 柱子粒度（同 fr 那条）。屏幕上那一行逐字是 `Widget-Balken`。
             "widget-balken", "widgetbalken", "balken im widget",
             "erhöhe das budget", "erhoehe das budget", "senke das budget"],
        es: ["pon mi", "cambia", "cambiar", "activa", "activar", "desactiva", "desactivar",
             "a partir de ahora", "quiero que", "ajusta", "periodo de facturación",
             "periodo de facturacion",
             "añade una categoría", "suscripción", "pago recurrente",
             "exporta", "exportar", "alquiler pagado", "he pagado el alquiler",
             // ⭐⭐ 波 1 收尾修（2026-09-01）：**`nota final` 这一族此前一票先验都没有**，
             //   于是 `verbLog.pt` 那个裸 `anota`（`la nota final` 里夹着它）无对手 ——
             //   一句「关掉 AI 短评」落成一张记一笔草稿卡（碑在 `verbLog.pt` 上）。
             //   收窄 `anota` 是止血，补这一条才是让 es/pt 与中英一样**确定性**落 configure
             //   （否则它们只是掉回 `unclear`、交给模型，与 fr/de 同档）。
             //   ⚠️ 它同时管住两个方向（开/关）——方向由能力表那两条读，⛔ 不由动词读。
             "nota final",
             // 读设置的「无话题词」那一档（同 fr）。
             "mis ajustes",
             // ⭐ 波 4 的四语半边（同 fr 那段碑）。
             "deshaz lo que acabas", "deshaz tu último cambio", "deshaz tu ultimo cambio",
             // ⭐ 波 5 的四语半边（同 fr 那段碑）。
             "muéstrame el análisis", "muestrame el analisis", "abre el análisis",
             "abre el analisis", "abre el resumen", "muéstrame el resumen",
             "llévame a", "llevame a",
             // ⭐ AW2-F03（同 fr 那条）：账单那一面屏幕上叫 `Movimientos`。
             "muéstrame los movimientos", "muestrame los movimientos", "abre los movimientos",
             "cuenta solo", "cuenta también", "cuenta tambien", "deja de contar",
             // ⚠️ 卡名带介词（屏幕上那张卡的西语名逐字是 `Recuento`）。
             "en el recuento",
             // ⭐ widget 柱子粒度（同 fr 那条）。屏幕上那一行逐字是 `Barras del widget`。
             "barras del widget",
             "sube el presupuesto", "aumenta el presupuesto", "pon el presupuesto", "crea una meta de ahorro"],
        pt: ["define o meu", "define a minha", "muda", "mudar", "ativa", "ativar",
             "desativa", "desativar", "a partir de agora", "quero que", "ajusta",
             "período de faturação", "periodo de faturacao",
             "adiciona uma categoria", "subscrição", "assinatura", "pagamento recorrente",
             // ⭐ W2 两族的四语半边（中英同批，见 base 里那两段碑）。
             //    ⛔ 裸的 `cópia` / `Sicherung` 一个不收（那是导入也会说的词）。
             "exporta", "exportar", "renda paga", "paguei a renda",
             // ⭐ 波 1 收尾修（同 es 那条 `nota final`，中英四语同批）。
             "nota final",
             "as minhas definições", "as minhas definicoes",
             // ⭐ 波 4 的四语半边（同 fr 那段碑）。
             "desfaz o que acabaste", "anula o que acabaste",
             "desfaz a tua última alteração", "desfaz a tua ultima alteracao",
             // ⭐ 波 5 的四语半边（同 fr 那段碑）。
             "mostra-me a análise", "mostra me a analise", "abre a análise", "abre a analise",
             "abre a retrospetiva", "mostra-me a retrospetiva", "leva-me a", "leva me a",
             // ⭐ AW2-F03（同 fr 那条）：账单那一面屏幕上叫 `Transações`。
             "mostra-me as transações", "mostra me as transacoes", "mostra-me as transacoes",
             "abre as transações", "abre as transacoes",
             "conta só", "conta so", "conta também", "conta tambem", "deixa de contar",
             // ⚠️ 卡名带介词（屏幕上那张卡的葡语名逐字是 `Contagem`）。
             "na contagem",
             // ⭐ widget 柱子粒度（同 fr 那条）。屏幕上那一行逐字是 `Barras do widget`。
             "barras do widget",
             "aumenta o orçamento", "aumenta o orcamento", "põe o orçamento", "poe o orcamento", "cria uma meta de poupança"])

    /// 记（记一笔）。
    static let verbLog = LexiconBlock(
        fr: ["j'ai dépensé", "jai depense", "j'ai payé", "jai paye",
             "j'ai acheté", "jai achete", "ajoute une dépense",
             "note une dépense", "enregistre", "dépensé", "depense chez",
             // ⚠️ 档位动词一族（与英文半边的 `topped up` / `put aside` / `lent` 对齐）。
             "rechargé", "avancé", "prêté", "mis de côté"],
        de: ["ausgegeben", "bezahlt", "gekauft", "erfasse", "trag ein", "notiere",
             "neue buchung", "hinzufügen",
             "aufgeladen", "ausgelegt", "zurückgelegt", "geliehen"],
        es: ["gasté", "gaste", "pagué", "pague", "compré", "he comprado", "he gastado",
             "apunta", "registra", "añade un gasto", "anade un gasto",
             "recargué", "adelanté", "aparté", "presté"],
        pt: ["gastei", "paguei", "comprei", "regista", "registra",
             // ⚠️⚠️ ⛔ **裸的 `anota` 一个都不许收**（2026-09-01 波 1 收尾修，实跑打出来的）：
             //    `normalize` 删空白之后，`la nota final` / `a nota final` /
             //    `una nota final` 里**全都夹着它**（同 `Asda`/`as`、`Europa`/`euro` 那个坑），
             //    而 `prior` 是裸子串 + 先比长短 + 命中即定案，`verbConfigure` 那时
             //    对这条能力一个词都没有 ⇒ 5 字的 `anota` 无对手。
             //    本机实跑（零模型）：「quita la nota final」「no escribas la nota final」
             //    「tira a nota final」「não escrevas a nota final」以及两句开档的自然说法
             //    **一律 `route=log prior=log marker=anota`** —— 一句「关掉 AI 短评」
             //    落成一张空金额的**记一笔草稿卡**（`LedgerSentenceRules` 两道闸都拦不住
             //    一句没有金额的设置话）。⚠️ 受害的是 es 与 pt 两门：`merge` 把四语拍平成
             //    一张表，pt 的词照样对西语句子生效。
             //    ⭐ 同族先例：es 侧收的是 `añade un gasto` 而不是裸 `añade`。
             "anota uma despesa", "anota um gasto",
             "adiciona uma despesa", "apontei",
             "carreguei", "adiantei", "pus de lado", "emprestei"])

    /// 金额句式里「钱的说法」（`AssistantRouterRules.currencyMarkers`）。
    ///
    /// ⚠️⚠️ **德语的 `euro` 收下了，代价写在这里**：`Europa` 里夹着它，而这张表只要
    /// 句子里有一个数字就开域内闸 ⇒ 「wie viele Länder hat Europa 2024」会被判成域内。
    /// 收它的理由是不对称的代价：德语的整数金额写作「80 Euro」（⛔ 不写 `Euros`），
    /// 而基表只有复数 `euros` ⇒ 不收 = **德语用户报整数金额时一句都进不了域**。
    /// ⚠️ 反方向的代价有界：一句关于欧洲的闲聊落到「摆一排 chips」，屏幕上看得见。
    /// ⭐ 评测台有一条专门盯它的域外语料（`de-oos-europe`）—— 它红了就是这条要撤。
    static let currency = LexiconBlock(
        fr: ["livres", "livre sterling", "yens"],
        de: ["pfund", "franken", "schweizer franken", "euro"],
        es: ["libras", "francos", "yenes"],
        pt: ["libras", "francos", "ienes"])

    // MARK: - 5. 能力先验（`AssistantCapabilityMatcher.table`）
    //
    // ⚠️ 这张表**只在动词已经判成 `configure` 之后才查**（碑在 `domainLexicon`），
    //    所以宽条目在这里比在域内词表里安全一档。
    // ⚠️ 「关/清」档必须比「设/改」档收得**更窄**且排在前面 —— 那是原表的顺序理由，
    //    四语半边一律追加进**对应的那一族**，⛔ 不新开族、⛔ 不动族序。

    static let capBudgetClear = LexiconBlock(
        fr: ["pas de budget", "plus de budget", "supprime le budget", "enlève le budget",
             "désactive le budget", "desactive le budget", "annule le budget"],
        de: ["kein budget", "budget aus", "budget löschen", "budget entfernen",
             "budget deaktivieren", "budget ausschalten"],
        es: ["sin presupuesto", "quita el presupuesto", "elimina el presupuesto",
             "desactiva el presupuesto", "no quiero presupuesto"],
        pt: ["sem orçamento", "sem orcamento", "tira o orçamento", "elimina o orçamento",
             "desativa o orçamento", "não quero orçamento"])

    static let capBudgetSet = LexiconBlock(
        fr: ["budget mensuel"],
        de: ["monatsbudget"],
        es: ["presupuesto"],
        pt: ["orçamento", "orcamento"])

    static let capSavingsGoalClear = LexiconBlock(
        fr: ["pas d'objectif d'épargne", "supprime l'objectif d'épargne",
             "annule l'objectif d'épargne", "plus d'objectif d'épargne"],
        de: ["kein sparziel", "sparziel löschen", "sparziel entfernen", "sparziel weg"],
        es: ["sin objetivo de ahorro", "quita el objetivo de ahorro",
             "elimina el objetivo de ahorro"],
        pt: ["sem objetivo de poupança", "tira o objetivo de poupança",
             "elimina o objetivo de poupança"])

    static let capSavingsGoalSet = LexiconBlock(
        fr: ["objectif d'épargne à", "objectif depargne a"],
        de: ["sparziel auf", "sparziel von"],
        es: ["objetivo de ahorro a", "objetivo de ahorro en",
             "meta de ahorro"],
        pt: ["objetivo de poupança em", "objetivo de poupanca em", "meta de poupança em",
             "meta de poupança"])

    static let capModuleDisable = LexiconBlock(
        fr: ["désactive.*module", "desactive.*module", "cache.*module", "enlève.*module",
             "désactive.*épargne", "cache.*note de frais", "désactive.*note de frais",
             "cache.*carte prépayée", "désactive.*carte prépayée",
             "cache.*prêts", "désactive.*prêts", "cache.*compteur",
             // ⭐ B068（2026-10-13）：课时卡（与 `capModuleEnable` 的宽条目成对，R-M3 方向纪律）。
             "désactive.*carte de séances", "cache.*carte de séances",
             "désactive.*aa", "desactive.*aa", "cache.*aa"],
        de: ["modul aus", "modul ausblenden", "modul deaktivieren",
             "deaktiviere.*modul", "blende.*modul", "blende.*aus",
             "deaktiviere.*spesen", "deaktiviere.*sparziel", "deaktiviere.*guthabenkarte",
             "deaktiviere.*zähler",
             // ⭐ B068：课时卡（成对，同上）。
             "deaktiviere.*mehrfachkarte", "mehrfachkarte aus",
             "deaktiviere.*aa", "blende.*aa", "aa.*ausschalten", "aa.*ausblenden"],
        es: ["quita el módulo", "oculta el módulo", "desactiva el módulo",
             "desactiva.*módulo", "oculta.*módulo",
             "oculta.*gastos a reembolsar", "desactiva.*ahorro",
             "oculta.*tarjeta prepago", "oculta.*préstamos",
             // ⭐ B068：课时卡（成对，同上）。
             "desactiva.*bono de sesiones", "oculta.*bono de sesiones",
             "desactiva.*aa", "oculta.*aa"],
        pt: ["tira o módulo", "esconde o módulo", "desativa o módulo",
             "desativa.*módulo", "esconde.*módulo",
             "esconde.*despesas a reembolsar", "desativa.*poupança",
             "esconde.*cartão pré-pago", "esconde.*empréstimos",
             // ⭐ B068：课时卡（成对，同上）。
             "desativa.*cartão de sessões", "esconde.*cartão de sessões",
             "desativa.*aa", "esconde.*aa"])

    static let capModuleEnable = LexiconBlock(
        fr: ["module", "note de frais", "notes de frais", "carte prépayée", "carte prepayee",
             "prêts et emprunts", "calculateur de partage", "compteur",
             "cadeaux et coups de main",
             // ⭐ B068（2026-10-13）：课时卡做在储值卡那一页（R-T），对面在 `capModuleDisable` 里同批加。
             "carte de séances"],
        de: ["modul", "spesenabrechnung", "spesen", "guthabenkarte", "geliehen & verliehen",
             "rechnungsteiler", "zähler", "geschenke & gefallen",
             "mehrfachkarte"],
        es: ["módulo", "modulo", "gastos a reembolsar", "tarjeta prepago", "préstamos",
             "prestamos", "calculadora de reparto", "recuento", "regalos y favores",
             "bono de sesiones"],
        pt: ["módulo", "despesas a reembolsar", "cartão pré-pago", "empréstimos",
             "emprestimos", "calculadora de divisão", "contagem", "presentes e favores",
             "cartão de sessões"])

    static let capRecurringDelete = LexiconBlock(
        fr: ["supprime l'abonnement", "supprime.*abonnement", "supprime.*récurrent",
             "enlève.*abonnement", "annule l'abonnement"],
        de: ["dauerauftrag löschen", "lösche.*dauerauftrag", "lösche.*abonnement",
             "abonnement löschen", "entferne.*dauerauftrag"],
        es: ["elimina la suscripción", "elimina.*suscripción", "elimina.*recurrente",
             "borra.*suscripción", "quita el pago recurrente"],
        pt: ["elimina a subscrição", "elimina.*subscrição", "elimina.*recorrente",
             "apaga.*assinatura", "tira o pagamento recorrente"])

    static let capRecurringSetActive = LexiconBlock(
        fr: ["mets en pause", "en pause", "reprends", "réactive"],
        de: ["pausieren", "pausiere", "fortsetzen", "wieder aktivieren"],
        es: ["pausa", "pausar", "reanuda", "reactiva"],
        pt: ["pausa", "pausar", "retoma", "reativa"])

    static let capRecurringUpdate = LexiconBlock(
        fr: ["modifie l'abonnement", "modifie.*abonnement", "change.*abonnement",
             "modifie.*récurrent"],
        de: ["dauerauftrag ändern", "ändere.*dauerauftrag", "ändere.*abonnement",
             "abonnement anpassen"],
        es: ["cambia la suscripción", "cambia.*suscripción", "modifica.*recurrente"],
        pt: ["muda a subscrição", "muda.*subscrição", "altera.*recorrente"])

    static let capRecurringAdd = LexiconBlock(
        fr: ["abonnement", "paiement récurrent", "paiements récurrents", "récurrent",
             "chaque mois", "tous les mois"],
        de: ["dauerauftrag", "daueraufträge", "abonnement", "wiederkehrend", "jeden monat"],
        es: ["suscripción", "suscripcion", "pago recurrente", "recurrente", "cada mes",
             "todos los meses"],
        pt: ["subscrição", "subscricao", "assinatura", "pagamento recorrente", "recorrente",
             "todos os meses"])

    static let capMonthPeriodSet = LexiconBlock(
        fr: ["cycle mensuel", "période de facturation", "periode de facturation",
             "jour de paie", "mois calendaire"],
        de: ["monatszyklus", "abrechnungszeitraum", "zahltag", "kalendermonat"],
        es: ["ciclo mensual", "periodo de facturación", "periodo de facturacion",
             "día de pago", "dia de pago", "mes natural"],
        pt: ["ciclo mensal", "período de faturação", "periodo de faturacao",
             "dia de pagamento", "mês civil", "mes civil"])

    static let capHomeCurrencySet = LexiconBlock(
        fr: ["devise", "devise principale", "taux de change"],
        de: ["währung", "waehrung", "hauptwährung", "wechselkurs"],
        es: ["moneda", "divisa", "moneda principal", "tipo de cambio"],
        pt: ["moeda", "moeda principal", "taxa de câmbio", "taxa de cambio"])

    static let capAppLanguageSet = LexiconBlock(
        fr: ["langue", "en français", "interface en"],
        de: ["sprache", "auf deutsch", "oberfläche auf"],
        es: ["idioma", "en español", "en espanol", "interfaz en"],
        pt: ["idioma", "em português", "em portugues", "interface em"])

    static let capCategoryDelete = LexiconBlock(
        fr: ["supprime la catégorie", "supprime.*catégorie", "enlève.*catégorie"],
        de: ["kategorie löschen", "lösche.*kategorie", "entferne.*kategorie"],
        es: ["elimina la categoría", "elimina.*categoría", "borra.*categoría"],
        pt: ["elimina a categoria", "elimina.*categoria", "apaga.*categoria"])

    static let capCategoryRename = LexiconBlock(
        fr: ["renomme la catégorie", "renomme.*catégorie", "fusionne.*catégorie",
             "fusionne.*dans"],
        de: ["kategorie umbenennen", "benenne.*kategorie", "kategorie zusammenführen",
             "füge.*zusammen"],
        es: ["renombra la categoría", "renombra.*categoría", "fusiona.*categoría",
             "fusiona.*con"],
        pt: ["renomeia a categoria", "renomeia.*categoria", "funde.*categoria",
             "junta.*com"])

    static let capCategoryCreate = LexiconBlock(
        fr: ["nouvelle catégorie", "ajoute une catégorie", "crée une catégorie", "catégorie"],
        de: ["neue kategorie", "kategorie hinzufügen", "kategorie anlegen", "kategorie"],
        es: ["nueva categoría", "añade una categoría", "crea una categoría", "categoría"],
        pt: ["nova categoria", "adiciona uma categoria", "cria uma categoria", "categoria"])

    static let capRuleDelete = LexiconBlock(
        fr: ["supprime la règle", "supprime.*règle", "enlève.*règle", "annule la règle"],
        de: ["regel löschen", "lösche.*regel", "entferne.*regel"],
        es: ["elimina la regla", "elimina.*regla", "borra.*regla", "quita la regla"],
        pt: ["elimina a regra", "elimina.*regra", "apaga.*regra", "tira a regra"])

    static let capRuleUpsert = LexiconBlock(
        fr: ["règle", "regle", "à partir de maintenant", "classe toujours"],
        de: ["regel", "ab jetzt", "immer zuordnen", "immer als"],
        es: ["regla", "a partir de ahora", "clasifica siempre", "siempre como"],
        pt: ["regra", "a partir de agora", "classifica sempre", "sempre como"])

    /// 规则 + 把历史一起改（W2，AI 配动词能力审计 B5）。
    ///
    /// ⚠️⚠️ **收词标准与中英两半逐字相同：句子里得明说「过去那些也要动」。**
    /// ⛔ 一个裸的时间副词都不收（`avant` / `früher` / `antes` 单独出现时是在查账），
    /// 每一条都是**成对**形态：过去 + 「也 / 一起 / 同样」。
    /// ⚠️ 每条归一化后都远超 4 字符（`latinMarkersAreLongEnough` 的红线）。
    static let capRuleUpsertWithHistory = LexiconBlock(
        fr: ["aussi les anciennes", "aussi les précédentes", "aussi les precedentes",
             "et les anciennes", "rétroactivement", "retroactivement",
             "aussi.*anciennes", "aussi.*passées"],
        de: ["auch die alten", "auch die bisherigen", "auch rückwirkend",
             "auch rueckwirkend", "rückwirkend", "rueckwirkend",
             "auch.*alten", "auch.*bisherigen"],
        es: ["también las anteriores", "tambien las anteriores", "también las antiguas",
             "tambien las antiguas", "y las anteriores", "retroactivamente",
             "también.*anteriores", "tambien.*anteriores"],
        pt: ["também as anteriores", "tambem as anteriores", "também as antigas",
             "tambem as antigas", "e as anteriores", "retroativamente",
             "também.*anteriores", "tambem.*anteriores"])

    /// 确认一期到期的周期账（W2，AI 配动词能力审计 B10）。
    ///
    /// ⚠️ 与中英两半同一条收词标准：每一条都把**完成动作**与**那一条周期账**连在一起，
    /// ⛔ 裸的 `loyer` / `Miete` / `alquiler` / `renda` 一个不收 —— 它们在
    /// 「房租多少钱」里是查账、在「房租每月 800」里是新建周期账。
    static let capRecurringConfirmDue = LexiconBlock(
        fr: ["loyer payé", "loyer paye", "j'ai payé le loyer", "note ce loyer",
             "échéance de ce mois", "echeance de ce mois", "confirme le loyer"],
        de: ["miete bezahlt", "miete gezahlt", "diesen monat buchen",
             "fällige buchung", "faellige buchung", "miete eintragen"],
        es: ["alquiler pagado", "he pagado el alquiler", "apunta el alquiler",
             "el vencimiento de este mes", "confirma el alquiler"],
        pt: ["renda paga", "paguei a renda", "regista a renda",
             "o vencimento deste mês", "o vencimento deste mes", "confirma a renda"])

    /// 导出账本（W2，AI 配动词能力审计 B7）。
    ///
    /// ⛔ **裸的「备份」四语一个不收**（`sauvegarde` / `Sicherung` / `copia` / `cópia`）——
    /// 与中英两半逐字同一条理由：「把这份备份导进来」也含它，而那是导入。
    /// ⚠️ `exporte` / `exportiere` / `exporta` 都以 `export` 起手 —— 它们在这张表里
    /// **不是**多余的：`normalize` 之后是子串匹配，而四语的动词变位不与英文原形同形。
    // MARK: 波 1 的八条（2026-09-01）
    //
    // ⚠️ 三条**读**的词全部是「话题词 + 疑问词」的**组合**，⛔ 一个裸的疑问词都不收：
    //    裸的 `combien` / `wie viel` / `cuánto` / `quanto` 在「预算还剩多少」里也在，
    //    而那是**查**动词的活 —— 收了它这一族会把查账整片抢过来。

    /// 读一项设置（B1-02）。
    ///
    /// ⚠️⚠️ **「无话题词」那四条 2026-09-01 收尾修换成了疑问形**（原来是
    /// `mes réglages actuels` / `meine aktuellen einstellungen` / `mis ajustes actuales` /
    /// `as minhas definições atuais` —— 四条**裸名词短语**）。理由与中文那 5 条逐字同一条：
    /// 它们既不带疑问词也不带读动词 ⇒ `AssistantCapabilityMatcher.options` 的**读优先收窄**
    /// 会把任何含着它们的**写句**（「modifie mes réglages actuels」）确定性收成
    /// 单候选 `settingsRead`，落一张没有「应用」按钮的读卡，用户明说的写请求被静默丢掉。
    /// ⇒ 这一块的收词标准（「话题词 + 疑问词」）现在四语上也真的成立了。
    static let capSettingsRead = LexiconBlock(
        fr: ["quel est mon budget", "combien est mon budget", "mon budget est de combien",
             "quelle est ma devise", "quels sont mes réglages", "quels sont mes reglages"],
        de: ["wie hoch ist mein budget", "was ist mein budget", "welche währung habe ich",
             "welche waehrung habe ich", "wie sind meine einstellungen"],
        es: ["cuál es mi presupuesto", "cual es mi presupuesto",
             "cuánto es mi presupuesto", "cuanto es mi presupuesto",
             "cuál es mi moneda", "cuáles son mis ajustes", "cuales son mis ajustes"],
        pt: ["qual é o meu orçamento", "qual e o meu orcamento",
             "quanto é o meu orçamento", "quanto e o meu orcamento",
             "qual é a minha moeda",
             "quais são as minhas definições", "quais sao as minhas definicoes"])

    /// 「你能做什么」（B1-03）。⚠️ 与 domain 块那一组**逐字相同** —— 那一组开域闸、
    /// 这一组挑能力，两张表分工不同但说的是同一句话（碑在 `domainLexiconBase` 开头）。
    static let capCapabilityIndex = LexiconBlock(
        fr: ["que pouvez-vous faire", "que savez-vous faire", "vous pouvez faire quoi"],
        de: ["was kannst du", "was kann diese app", "was kannst du alles"],
        es: ["qué puedes hacer", "que puedes hacer", "qué sabes hacer", "que sabes hacer"],
        pt: ["o que você pode fazer", "o que voce pode fazer", "o que consegue fazer"])

    /// 「你刚才都替我改了什么」（B1-07）。
    static let capAssistantLogRead = LexiconBlock(
        fr: ["qu'avez-vous changé", "quavez-vous change",
             "ce que vous avez changé", "vous avez changé quoi"],
        de: ["was hast du geändert", "was hast du geaendert",
             "was du geändert hast", "was du geaendert hast"],
        es: ["qué has cambiado", "que has cambiado", "lo que has cambiado"],
        pt: ["o que você mudou", "o que voce mudou", "o que você alterou",
             "o que voce alterou"])

    /// 回顾 AI 短评两块（B1-06）。⚠️ 「关」那块排在「开」前面（同金额模糊 / ≈ /
    /// 刷卡回执三对的约定）：`sans mot de fin` 既含话题词也含方向词，宽的那条在前会先吃掉它。
    /// ⛔ 法语裸的 `commentaire` 一个不收（碑在 `tTopicReviewRemark` 上）。
    /// ⚠️⚠️ **葡语两种变位都收**（2026-09-01 收尾修）：本仓的 pt 称呼档位是 `você`
    /// （CLAUDE.md 四语档位纪律），而 `não escrevas` 是 **tu** 的否定祈使 ——
    /// você 档用户最自然的说法 `não escreva a nota final` **一条标记都不命中**，
    /// 实跑落到 `reviewRemarkEnable` 的宽条目「nota final」上，也就是**做了相反的事**。
    /// ⛔ 别指望 `opposites` 兜底（那只是让模型多读一次方向词，不是判据 ——
    /// 碑在 `AssistantCapabilityMatcher` 的 reviewRemark 两条上）。
    /// ⭐ 判据词表多收一种拼写**零代价**（同 `rückblick`/`rueckblick` 那条既有做法）：
    /// 这里收的是**用户可能打出来的字**，不是这个 App 说出去的话 —— 称呼档位纪律
    /// 管的是后者。⚠️ `check-translations.py` 第 9 条只扫 `L()` 译文串，
    /// 看不见 `LexiconBlock` 里的判据词，所以这一条**没有机检**，靠这段碑。
    static let capReviewRemarkDisable = LexiconBlock(
        fr: ["sans mot de fin", "plus de mot de fin", "pas de mot de fin"],
        de: ["ohne schlusswort", "kein schlusswort", "schlusswort aus"],
        es: ["sin nota final", "quita la nota final", "no escribas la nota final"],
        pt: ["sem nota final", "tira a nota final",
             "não escrevas a nota final", "nao escrevas a nota final",
             "não escreva a nota final", "nao escreva a nota final"])

    static let capReviewRemarkEnable = LexiconBlock(
        fr: ["mot de fin", "mot de fin par l'ia"],
        de: ["schlusswort", "ki-schlusswort", "schlusswort im rückblick"],
        es: ["nota final", "nota final de la ia"],
        pt: ["nota final", "nota final da ia"])

    /// 「再弹一次回顾」（B1-08）。⚠️ 每一条都**带着回顾那个名词** ——
    /// ⛔ 裸的「再来一次」一个不收（那句话在这个 App 里可以指任何东西）。
    static let capReviewSeenReset = LexiconBlock(
        fr: ["revoir la rétrospective", "revoir la retrospective",
             "réafficher la rétrospective", "reafficher la retrospective"],
        de: ["rückblick nochmal", "rueckblick nochmal",
             "rückblick erneut zeigen", "rueckblick erneut zeigen"],
        es: ["ver otra vez el resumen", "volver a mostrar el resumen"],
        pt: ["ver outra vez a retrospetiva", "voltar a mostrar a retrospetiva"])

    /// 「恢复官方快捷指令链接」（B1-09）。
    static let capShortcutLinkReset = LexiconBlock(
        fr: ["lien officiel", "rétablir le lien", "retablir le lien"],
        de: ["offizieller link", "link zurücksetzen", "link zuruecksetzen"],
        es: ["enlace oficial", "restablecer el enlace"],
        pt: ["ligação oficial", "ligacao oficial", "repor a ligação"])

    /// 「把诊断记录清了」（B1-10）。
    ///
    /// ⚠️ **fr / pt 两种变位都收**（2026-09-01 收尾修，与 `capReviewRemarkDisable` 同一条）：
    /// 原来只有 `efface`（**tu**）与 `apaga`（**tu**／pt 第三人称陈述式同形），
    /// 而本仓档位是 fr = `vous` / pt = `você` ⇒ 档位内用户最自然的祈使句
    /// （`effacez le diagnostic` / `apague o diagnóstico`）**一条标记都不命中**，
    /// `candidates` 返回空数组、全部能力一起送进模型选一个。
    /// ⭐ 判据词表多收一种拼写零代价（收的是**用户可能打出来的字**，
    /// 不是这个 App 说出去的话 —— 称呼档位纪律管的是后者）。
    /// ⚠️ es 的 `borra` 本来就是 `tú`，与本仓 es 档位一致，⛔ 不动。
    static let capDiagnosticsClear = LexiconBlock(
        fr: ["efface le diagnostic", "effacez le diagnostic",
             "effacer le diagnostic", "vider le diagnostic"],
        de: ["diagnose löschen", "diagnose loeschen", "diagnose leeren"],
        es: ["borra el diagnóstico", "borra el diagnostico", "limpiar el diagnóstico"],
        pt: ["apaga o diagnóstico", "apaga o diagnostico",
             "apague o diagnóstico", "apague o diagnostico",
             "limpar o diagnóstico"])

    // MARK: 波 2 的六条（2026-09-01，蓝图 §3 波2 表）
    //
    // ⚠️ 收词标准一寸没放松：每一块收的都是**这个 App 自己的名字**（四张概念卡的卡名、
    //    「这一期」、「备份」的动作形态、「税」）或**只可能在说这件事**的词组。
    //    ⛔ 通用动词（ouvrir / öffnen / abrir）、⛔ 裸的方位词一个都不许进。
    // ⚠️ 四语的**变位**一律多收一种（同 `capDiagnosticsClear` 那条碑）：
    //    收的是**用户可能打出来的字**，不是这个 App 说出去的话 —— 称呼档位纪律管的是后者。

    /// 概念卡「关」（B2-01）。⚠️ 排在「开」前面（同金额模糊 / ≈ / 刷卡回执 / 短评四对的约定）：
    /// 「关掉往来这一块」既含话题词也含方向词，宽的那条在前会先吃掉它。
    /// ⭐ 卡名逐字取译文表里那两条既有 key（「口袋」/「往来」），⛔ 别另起说法。
    static let capConceptCardDisable = LexiconBlock(
        fr: ["masquer les poches", "désactiver les poches", "desactiver les poches",
             "masquer avec les autres", "désactiver avec les autres",
             "desactiver avec les autres"],
        de: ["taschen ausblenden", "taschen ausschalten",
             "mit anderen ausblenden", "mit anderen ausschalten"],
        es: ["ocultar bolsillos", "desactivar bolsillos",
             "ocultar con otros", "desactivar con otros"],
        pt: ["ocultar bolsos", "desativar bolsos",
             "ocultar com outros", "desativar com outros"])

    static let capConceptCardEnable = LexiconBlock(
        fr: ["poches", "avec les autres"],
        de: ["taschen", "mit anderen"],
        es: ["bolsillos", "con otros"],
        pt: ["bolsos", "com outros"])

    /// 「跳过这个月的健身房」（B2-05）。
    /// ⚠️ 每一条都**带着「这一期 / 这个月」那个对象**：⛔ 裸的 `ignorer` / `überspringen`
    /// / `omitir` / `ignorar` 一个不收 —— 那四个词在「跳过这一步」里同样在。
    static let capRecurringSkipDue = LexiconBlock(
        fr: ["ignorer cette échéance", "ignorer cette echeance", "ignorer ce mois",
             "sauter ce mois", "passer cette échéance"],
        de: ["diesen zeitraum überspringen", "diesen zeitraum ueberspringen",
             "diesen monat überspringen", "diesen monat ueberspringen",
             "diesmal aussetzen"],
        es: ["omitir este periodo", "omitir este período", "omitir este mes",
             "saltar este mes"],
        pt: ["ignorar este período", "ignorar este periodo", "ignorar este mês",
             "ignorar este mes", "saltar este mês"])

    /// 「这个月房租 900 不是 850」（B2-06）。
    ///
    /// ⚠️⚠️ **每一条都带着「不是那个数」这半句**（`pas`/`nicht`/`no`/`não` + 数字的说法）——
    /// 那正是这条能力与 `recurringConfirmDue` 唯一的分辨点。⛔ 一个裸的
    /// 「这个月房租」都不收：那句话没说数，归 `recurringConfirmDue`。
    /// ⚠️⚠️ **每一条都 ≥4 个归一化字符**（`shortLatinMarkersAreLongEnough` 钉着）——
    /// 这张表按**子串**认，而 `y no`（3）/ `statt`（嵌在 `Werkstatt` / `stattfinden` 里）
    /// 正是 `Asda` 夹着 `as` 那个坑。⇒ 短的那几条一律换成整段词组。
    ///
    /// ⚠️⚠️ **2026-09-02 收账批把裸的对比连词整组撤了**（`et non pas` / `au lieu de` /
    /// `und nicht` / `stattdessen` / `en vez de` / `en lugar de` / `em vez de` /
    /// `no lugar de`）—— 与中英那半边同一条理由、同一批执行：它们是**纯对比连词**，
    /// 在记/改/查/教/配五个动词下全部成立（`compré leche en vez de pan`、
    /// `ich habe 20 und nicht 30 ausgegeben` 都逐字含着它们）。
    /// ⇒ 留下的每一条都**自带对象或整段**（`montant habituel` / `übliche betrag` /
    /// `importe de siempre` / `valor habitual` / `ce mois-ci c'est` …）。
    /// ⚠️ 四语这半边今天只喂**能力候选**（动词那一票在 `verbConfigure`，而这一族
    /// 六语一律没有动词先验）⇒ 它的失败面比中英那半轻一档，但标准是同一把尺子。
    /// ⭐ 门面句一条没丢：撤掉裸连词之后，`loyer.*non pas` / `miete.*und nicht` /
    /// `alquiler.*en vez de` / `aluguel.*em vez de` 这一档**带对象**的写法接住了
    /// 四语门面句（`.*` = 「两段都在且有先后」，与 base 里 `这个月.*不是` 同一种写法）。
    static let capRecurringConfirmDueWithAmount = LexiconBlock(
        fr: ["pas le montant habituel", "au lieu du montant habituel",
             "ce mois-ci c'est",
             "loyer.*non pas", "loyer.*au lieu de", "ce mois-ci.*au lieu de"],
        de: ["nicht der übliche betrag", "nicht der uebliche betrag",
             "diesen monat sind es",
             "miete.*und nicht", "diesen monat.*und nicht"],
        es: ["no el importe de siempre", "este mes son", "y no los de siempre",
             "alquiler.*en vez de", "este mes.*en vez de"],
        pt: ["não é o valor habitual", "nao e o valor habitual",
             "este mês são", "este mes sao",
             "aluguer.*em vez de", "aluguel.*em vez de", "este mês.*em vez de",
             "este mes.*em vez de"])

    /// 「把我那份备份导进来」（B2-07）。
    /// ⚠️ ⛔ 裸的「备份」四语一个不收（`sauvegarde` / `Sicherung` / `copia` / `cópia`）——
    /// 与 `capExportLedger` 那一块**逐字同一条理由，方向相反**：那个词两边都沾。
    /// ⇒ 收的是**导入这个动作**（`importer` / `importieren` / `importar`）与「恢复」。
    static let capImportLedger = LexiconBlock(
        fr: ["importer", "importe la sauvegarde", "importez la sauvegarde", "restaurer"],
        de: ["importieren", "backup importieren", "wiederherstellen"],
        es: ["importar", "importa la copia", "restaurar"],
        pt: ["importar", "importa a cópia", "importa a copia", "restaurar"])

    /// 「把 2025 年报税要用的导出来」（B2-08）。
    /// ⚠️ 收的是**税**那一族（`fiscal` / `Steuer` / `impôt` / `imposto`）——
    /// 它在这六种语言里都只可能在说这件事。⛔ 裸的 `année` / `Jahr` / `año` / `ano` 不收。
    ///
    /// ⚠️⚠️ **单复数必须逐形显式列**（2026-09-02 收账批）：这张表按**子串**认，
    /// 而**罗曼语系的 -al 复数不是加 s** —— pt `fiscal` → `fiscais`、
    /// fr 阳性 `fiscal` → `fiscaux`。`fiscal` ⊄ `fiscais`、`fiscale` ⊄ `fiscaux`。
    /// ⇒ pt 的门面句「exportar os dados fiscais」此前候选只剩 `exportLedger`，
    /// 零模型确定性落成**导出整本账**（信息面比那一年的税务标记宽得多，且 `.noUndo`）。
    /// ⛔ 别再指望单数兜住复数：es 的 `fiscales` ⊃ `fiscal`、fr 的 `fiscales` ⊃ `fiscale`
    /// 今天兜得住是**拼写巧合**，本批一并显式化。
    /// ⚠️ 词源也跟着订正：pt 屏幕上印的是复数 —— 「税务标记」页名 `Registos fiscais`
    /// （`translations/pt.part37.json`）、这条能力自己那颗钮 `Exportar registos fiscais (CSV)`
    /// （`pt.part27.json`）。单数 `fiscal` 从来就不是 pt 那一格该收的词。
    static let capExportTaxYear = LexiconBlock(
        fr: ["fiscal", "fiscale", "fiscales", "fiscaux", "impôts", "impots",
             "déclaration de revenus", "declaration de revenus"],
        de: ["steuer", "steuerjahr", "steuererklärung", "steuererklaerung"],
        es: ["fiscal", "fiscales", "impuestos", "declaración de la renta",
             "declaracion de la renta"],
        pt: ["fiscal", "fiscais", "impostos", "declaração de impostos",
             "declaracao de impostos"])

    /// 「把你刚才那步撤了」（B4-07，2026-09-02 波 4）。
    ///
    /// ⚠️⚠️ **每一条都必须点名「你」（助手）**：⛔ 裸的 `annuler` / `rückgängig` /
    /// `deshacer` / `desfazer` 一个都不收 —— 那是「取消这张卡」（`AssistantThreadRules`
    /// 的 `.dismiss`）与「撤销我刚记的那一笔」（`logEntryKey` 那条通道）共用的词，
    /// 三件事撞在同一个动词上时，收窄靠的只能是宾语。
    static let capAssistantUndoLast = LexiconBlock(
        fr: ["annule ce que tu viens", "annule ta dernière", "annule ta derniere",
             "reviens sur ce que tu viens"],
        de: ["mach das rückgängig was du", "mach das rueckgaengig was du",
             "nimm deine letzte änderung zurück", "nimm deine letzte aenderung zurueck"],
        es: ["deshaz lo que acabas", "deshaz tu último cambio", "deshaz tu ultimo cambio"],
        pt: ["desfaz o que acabaste", "desfaz a tua última alteração",
             "desfaz a tua ultima alteracao", "anula o que acabaste"])

    // MARK: 波 5 的四条能力词块（2026-09-02 · B5-01 / B5-05）

    /// ⭐ 导航（B5-01 / B5-04）。⚠️ 收词标准与中英那半**逐字相同**：每一条都必须
    /// 带着**那一面的名字**（分析 / 回顾 / 账单）——⛔ 一个裸的 `ouvre` / `öffne` /
    /// `abre` 都不收（它们是所有动词共用的动作词，整段理由在
    /// `AssistantCapabilityMatcher.table` 的波 5 那一段）。
    /// ⚠️ 变音符两种写法都要（`analyse` / `análise`、`öffne` / `oeffne`）——
    /// `normalize` 不折变音符，那条纪律本仓翻过多次车。
    /// ⭐ 多轮话题：次数卡自选分类（2026-09-02 波 5 · B5-05）。
    /// ⚠️ 词逐字取**屏幕上那张卡的名字**（`Compteur` / `Zähler` / `Recuento` / `Contagem`）——
    /// ⛔ 别写 `contador`：那不是这个 App 里那张卡的名字。
    static let tTopicTally = LexiconBlock(
        fr: ["compteur", "catégories à compter", "categories a compter"],
        de: ["zähler", "zaehler", "zu zählende kategorien", "zu zaehlende kategorien"],
        es: ["recuento", "categorías que contar", "categorias que contar"],
        pt: ["contagem", "categorias a contar"])

    /// ⭐ AW2-F03（2026-10-31）：账单那一面的四语半边（动作 + 屏幕上那一面的名字：Transactions / Buchungen /
    /// Movimientos / Transações）。⛔ 裸的面名照旧不收（话题词，碑在 base 那一段）。
    static let capNavigateTo = LexiconBlock(
        fr: ["l'analyse", "lanalyse", "la rétrospective", "la retrospective",
             "emmène-moi", "emmene moi", "montre-moi l'analyse", "montre moi lanalyse",
             "montre-moi les transactions", "montre moi les transactions", "ouvre les transactions"],
        de: ["die analyse", "den rückblick", "den rueckblick", "bring mich zu",
             "zeig mir die analyse",
             "zeig mir die buchungen", "öffne die buchungen", "oeffne die buchungen"],
        es: ["el análisis", "el analisis", "el resumen", "llévame a", "llevame a",
             "muéstrame el análisis", "muestrame el analisis",
             "muéstrame los movimientos", "muestrame los movimientos", "abre los movimientos"],
        pt: ["a análise", "a analise", "a retrospetiva", "a retrospectiva",
             "leva-me a", "leva me a", "mostra-me a análise", "mostra me a analise",
             "mostra-me as transações", "mostra me as transacoes", "mostra-me as transacoes",
             "abre as transações", "abre as transacoes"])

    /// ⭐ 次数卡：只数这几类（B5-05）。⚠️ 每一条都带着**限定词**（seulement / nur /
    /// solo / só）—— ⛔ 裸的 `compte` / `zähle` / `cuenta` / `conta` 一个都不收：
    /// 那是这三条能力共用的动词，收了三条在能力表上就分不开方向。
    /// ⚠️ 葡语的 `conta` 同时是**名词**「账单/账户」——⭐ 这正是「必须带限定词」
    /// 那条标准在这一格上第二次成立（`conta só` 是词组，裸的 `conta` 不是判据）。
    static let capTallyCountedSet = LexiconBlock(
        fr: ["compte seulement", "compte uniquement", "ne compte que"],
        de: ["zähle nur", "zaehle nur", "nur noch zählen", "nur noch zaehlen"],
        es: ["cuenta solo", "cuenta sólo", "cuenta únicamente", "cuenta unicamente"],
        pt: ["conta só", "conta so", "conta apenas", "contar apenas"])
    // ⚠️ 四语的**卡名**逐字是屏幕上那几个（fr `Compteur` / de `Zähler` /
    //    es `Recuento` / pt `Contagem`）—— 它们早在 `domain` 那张表里
    //    ⇒ 这一族**一个新域内词都不用加**。⛔ 别顺手写 `contador`：
    //    那不是这个 App 里那张卡的名字（es/pt 用户照着说会落域外）。

    /// ⭐ 次数卡：再数这几类（B5-05）。⚠️ 同上，每一条都带着**方向词**
    /// （aussi / auch / también / também）。
    static let capTallyCountedAdd = LexiconBlock(
        fr: ["compte aussi", "compte également", "compte egalement"],
        de: ["zähle auch", "zaehle auch", "zusätzlich zählen", "zusaetzlich zaehlen"],
        es: ["cuenta también", "cuenta tambien", "cuenta además", "cuenta ademas"],
        pt: ["conta também", "conta tambem", "conta ainda"])

    /// ⭐ 次数卡：别数这几类（B5-05）。⚠️ 同上，每一条都带着**否定词**。
    static let capTallyCountedRemove = LexiconBlock(
        fr: ["arrête de compter", "arrete de compter", "ne compte plus", "ne comptez plus"],
        // ⚠️ `zähle.*nicht mehr` 是**省略号形态**：德语的否定词坐在词组中间
        //    （`zähle tee nicht mehr`）。⭐ 能力表认 `.*`，动词表**不认**
        //    （那一层另收了「auf dem zähler」，碑在 `verbConfigure.de`）。
        de: ["zähle nicht mehr", "zaehle nicht mehr", "nicht mehr zählen", "nicht mehr zaehlen",
             "zähle.*nicht mehr", "zaehle.*nicht mehr"],
        es: ["deja de contar", "ya no cuentes", "no cuentes"],
        pt: ["deixa de contar", "já não contes", "ja nao contes", "não contes"])

    static let capExportLedger = LexiconBlock(
        fr: ["exporte", "exporter", "exportation", "tableur", "nouveau téléphone",
             "nouveau telephone"],
        de: ["exportiere", "exportieren", "tabelle exportieren", "neues handy",
             "neues telefon"],
        es: ["exporta", "exportar", "exportación", "exportacion", "hoja de cálculo",
             "hoja de calculo", "teléfono nuevo", "telefono nuevo"],
        pt: ["exporta", "exportar", "exportação", "exportacao", "folha de cálculo",
             "folha de calculo", "telemóvel novo", "telemovel novo"])

    static let capAmountBlurDisable = LexiconBlock(
        fr: ["pas de flou", "plus de flou", "enlève le flou", "montre les montants",
             "affiche les montants"],
        de: ["nicht unscharf", "unschärfe aus", "beträge anzeigen", "keine unschärfe"],
        es: ["sin desenfoque", "quita el desenfoque", "muestra los importes",
             "no difumines"],
        pt: ["sem desfoque", "tira o desfoque", "mostra os montantes", "não desfoques"])

    static let capAmountBlurEnable = LexiconBlock(
        fr: ["flou", "floute", "masque les montants", "cache les montants"],
        de: ["unscharf", "unschärfe", "beträge verbergen", "beträge ausblenden"],
        es: ["desenfoque", "difumina", "oculta los importes", "esconde los importes"],
        pt: ["desfoque", "desfoca", "esconde os montantes", "oculta os montantes"])

    static let capApproxSymbolDisable = LexiconBlock(
        fr: ["enlève le ≈", "enleve le ≈", "sans le ≈", "masque le ≈", "retire le ≈"],
        de: ["ohne ≈", "≈ ausblenden", "≈-zeichen aus", "kein ≈"],
        es: ["quita el ≈", "sin el ≈", "oculta el ≈"],
        pt: ["tira o ≈", "sem o ≈", "oculta o ≈"])

    /// ⚠️ 这两块的词全是「≈ 的词组形态」：≈ 这个**符号**本身六语通用（它不是词，
    /// 没有译法），四语半边给的是各语言把它说出口的那半句 —— 归一化后都 ≥4 字符
    /// （latinMarkersAreLongEnough 那道闸），且与金额模糊两块零重叠。
    static let capApproxSymbolEnable = LexiconBlock(
        fr: ["signe ≈", "symbole ≈"],
        de: ["≈-zeichen", "zeichen ≈", "ungefähr-zeichen"],
        es: ["signo ≈", "símbolo ≈", "simbolo ≈"],
        pt: ["sinal ≈", "símbolo ≈", "simbolo ≈"])

    /// 刷卡记账回执两块（2026-08-31）。⚠️ 词源照本文件头那条纪律 —— 取的是这个 App
    /// 四语界面上真的印着的那个词（`Bestätigung bei Kartenzahlung` /
    /// `Confirmación de pago con tarjeta` …，见 `translations/*.part34.json` 的
    /// 「刷卡记账回执」一行），⛔ 不是从词典里查一个同义词。
    /// ⛔ 「回执」的直译一族（reçu / Quittung / recibo）一个不收 —— 它们在本 App 已经归
    /// **纸质小票**（`translations/es.part2.json` 的「小票上」= `en el recibo`），同屏会
    /// 撞车；同碑见 `tTopicWalletReceipt` 与四语 `_note34`。
    /// ⚠️ 「关」那块排在「开」前面（同金额模糊 / ≈ 两对的约定）：`sans confirmation`
    /// 这类说法既含话题词（`confirmation`）也含方向词（`sans`），宽的那条在前会先吃掉它。
    static let capWalletReceiptDisable = LexiconBlock(
        fr: ["sans confirmation", "plus de confirmation", "masque la confirmation"],
        de: ["ohne bestätigung", "ohne bestaetigung", "keine bestätigung"],
        es: ["sin confirmación", "sin confirmacion", "quita la confirmación"],
        pt: ["sem confirmação", "sem confirmacao", "tira a confirmação"])

    static let capWalletReceiptEnable = LexiconBlock(
        fr: ["confirmation de paiement", "confirmation après paiement"],
        de: ["zahlungsbestätigung", "bestätigung bei kartenzahlung"],
        es: ["confirmación de pago", "confirmacion de pago"],
        pt: ["confirmação de pagamento", "confirmacao de pagamento"])

    static let capRowDensitySet = LexiconBlock(
        fr: ["compact", "plus serré", "plus aéré", "densité", "interligne"],
        de: ["kompakt", "enger", "luftiger", "dichte", "zeilenabstand"],
        es: ["compacto", "más juntas", "más espaciadas", "densidad", "interlineado"],
        pt: ["compacto", "mais juntas", "mais espaçadas", "densidade", "entrelinha"])

    /// widget 柱子粒度（2026-09-02 ④）。⚠️ 词源照本文件头那条纪律 —— 取的是这个 App
    /// 四语界面上真的印着的那几个词（设置页那一行 `Barres du widget` /
    /// `Widget-Balken` / `Barras del widget` / `Barras do widget`，两档的值
    /// `Par mois`·`Par jour` / `Monatlich`·`Täglich` / `Por mes`·`Por día` /
    /// `Por mês`·`Por dia`），⛔ 不是从词典里查一个同义词。
    /// ⚠️ 每门语言都带上**话题词 + 方向词**两半：一条能力管两档，方向由那一格参数读
    /// （同 `capRowDensitySet` 那一条既收「紧凑」也收「宽松」）。
    /// ⛔ 裸的 `barres` / `balken` / `barras` 一个都不收（同中英半边那条：
    /// 「这几根柱子哪根最高」是一句看图的话）。
    static let capWidgetBarsSet = LexiconBlock(
        fr: ["barres du widget", "barres.*widget", "widget.*barres",
             "barres par mois", "barres par jour"],
        de: ["widget-balken", "widgetbalken", "balken im widget", "widget.*balken",
             "balken monatlich", "balken täglich", "balken taeglich"],
        es: ["barras del widget", "barras.*widget", "widget.*barras",
             "barras por mes", "barras por día", "barras por dia"],
        pt: ["barras do widget", "barras.*widget", "widget.*barras",
             "barras por mês", "barras por mes", "barras por dia"])

    static let capAppLockDisable = LexiconBlock(
        fr: ["désactive le verrouillage", "enlève le verrouillage", "plus de verrouillage",
             "pas de verrouillage"],
        de: ["app-sperre aus", "sperre ausschalten", "sperre deaktivieren", "keine sperre"],
        es: ["desactiva el bloqueo", "quita el bloqueo", "sin bloqueo"],
        pt: ["desativa o bloqueio", "tira o bloqueio", "sem bloqueio"])

    static let capAppLockGrace = LexiconBlock(
        fr: ["délai de grâce", "delai de grace", "verrouille tout de suite",
             "redemander le code"],
        de: ["karenzzeit", "sofort sperren", "erneut fragen", "gnadenfrist"],
        es: ["periodo de gracia", "bloquea enseguida", "vuelve a pedir"],
        pt: ["período de tolerância", "periodo de tolerancia", "bloqueia já",
             "pedir outra vez"])

    static let capAppLockEnable = LexiconBlock(
        fr: ["verrouillage de l'app", "verrouille l'app",
             "verrouillage"],
        de: ["app-sperre", "app sperren", "sperre einschalten"],
        es: ["bloqueo de la app", "bloquea la app", "bloqueo"],
        pt: ["bloqueio da app", "bloqueia a app", "bloqueio"])

    // MARK: - 6. 查动词（`LedgerQueryRules`）

    /// 拒绝档 · 卡余额。
    static let qRefusalCardBalance = LexiconBlock(
        fr: ["solde de la carte", "reste sur la carte", "il reste sur la carte"],
        de: ["kartenguthaben", "guthaben der karte", "auf der karte übrig"],
        es: ["saldo de la tarjeta", "queda en la tarjeta"],
        pt: ["saldo do cartão", "saldo do cartao", "resta no cartão"])

    /// 拒绝档 · 预算余额。
    static let qRefusalBudgetRemaining = LexiconBlock(
        fr: ["reste sur mon budget", "budget me reste", "il me reste combien", "dépassé mon budget",
             "depasse mon budget", "au-dessus du budget"],
        de: ["budget übrig", "budget uebrig", "budget habe ich noch", "über dem budget", "budget überschritten",
             "wie viel bleibt"],
        es: ["queda de presupuesto", "presupuesto me queda", "cuánto me queda", "cuanto me queda",
             "por encima del presupuesto", "me he pasado del presupuesto"],
        pt: ["resta do orçamento", "orçamento me resta", "quanto me resta", "acima do orçamento",
             "passei do orçamento"])

    /// 拒绝档 · 平均与预测。
    /// ⚠️ 西语⛔ 不收裸的 `media`（`inmediato` / `mediante` 里夹着它）—— 只收词组。
    static let qRefusalAverage = LexiconBlock(
        fr: ["moyenne", "en moyenne", "prévision", "prevision", "à ce rythme"],
        de: ["durchschnitt", "im schnitt", "prognose", "hochrechnung"],
        es: ["promedio", "media mensual", "media diaria", "previsión", "prevision",
             "a este ritmo"],
        pt: ["média mensal", "media mensal", "média diária", "previsão", "previsao",
             "a este ritmo"])

    /// 拒绝档 · 非相邻期对比。
    static let qRefusalNonAdjacent = LexiconBlock(
        fr: ["même mois l'an dernier", "meme mois lan dernier", "à la même période l'an dernier"],
        de: ["gleicher monat im vorjahr", "im vorjahresvergleich", "vorjahresmonat"],
        es: ["mismo mes del año pasado", "mismo mes del ano pasado", "interanual"],
        pt: ["mesmo mês do ano passado", "mesmo mes do ano passado", "homólogo"])

    /// 拒绝档 · 金额区间。⚠️ 这一族的四条**同时**要进 `amountComparators`
    ///（后面必须紧跟一个数才算金额区间 —— 碑在那张表上）。
    static let qRefusalAmountFilter = LexiconBlock(
        fr: ["plus de", "moins de"],
        de: ["mehr als", "weniger als"],
        es: ["más de", "mas de", "menos de"],
        pt: ["mais de", "menos de"])

    // MARK: 金额区间的四张方向表（2026-08-19 W3，审计缺口⑧）
    //
    // ⚠️⚠️ **它们与上面那张 `qRefusalAmountFilter` 是两件事，⛔ 别合并**：
    //    那张表答的是「这句话在要一件做不到的事吗」（无方向），这四张答的是
    //    「阈值在哪一侧、含不含端点」。合并 = 把「少于 100」执行成「超过 100」。
    // ⚠️ 每一条都要过「后面**紧跟**一个数」的闸（`LedgerQueryRules.readForward`），
    //    所以这里可以收 `entre` / `unter` 这类在拒绝表里绝不敢收的短词 ——
    //    「entre deux magasins」的 `entre` 后面跟的是 `d`，读不出阈值，零误伤。
    // ⚠️ 归一化后仍然全部 ≥4 字符（`latinMarkersAreLongEnough` 的红线照旧管着）。

    /// 金额 · 下界 · **不含端点**（「超过 100」）。
    static let qAmountLowerExclusive = LexiconBlock(
        fr: ["plus de"],
        de: ["mehr als", "über"],
        es: ["más de", "mas de"],
        pt: ["mais de", "acima de"])

    /// 金额 · 下界 · **含端点**（「至少 100」）。
    static let qAmountLowerInclusive = LexiconBlock(
        fr: ["au moins", "minimum de"],
        de: ["mindestens"],
        es: ["al menos", "mínimo de", "minimo de"],
        pt: ["pelo menos", "no mínimo", "no minimo"])

    /// 金额 · 上界 · **不含端点**（「少于 100」）。
    static let qAmountUpperExclusive = LexiconBlock(
        fr: ["moins de"],
        de: ["weniger als", "unter"],
        es: ["menos de"],
        pt: ["menos de", "abaixo de"])

    /// 金额 · 上界 · **含端点**（「不超过 100」）。
    static let qAmountUpperInclusive = LexiconBlock(
        fr: ["au plus", "maximum de"],
        de: ["höchstens", "hoechstens", "maximal"],
        es: ["como máximo", "como maximo", "no más de", "no mas de"],
        pt: ["no máximo", "no maximo", "não mais de", "nao mais de"])

    /// 金额 · 区间式的头（「entre 20 et 50」）。两端一律含。
    static let qAmountBetween = LexiconBlock(
        fr: ["entre"], de: ["zwischen"], es: ["entre"], pt: ["entre"])

    /// 拒绝档 · 引擎没有的维度。
    static let qRefusalOtherDimension = LexiconBlock(
        fr: ["quelle carte", "moyen de paiement", "intérêts", "interets"],
        de: ["welche karte", "zahlungsmethode", "zinsen"],
        es: ["qué tarjeta", "que tarjeta", "método de pago", "metodo de pago", "intereses"],
        pt: ["que cartão", "que cartao", "método de pagamento", "metodo de pagamento", "juros"])

    /// 拒绝档 · 商户净额榜。
    static let qRefusalMerchantNet = LexiconBlock(
        fr: ["le plus remboursé", "qui rembourse le plus"],
        de: ["am meisten erstattet", "meiste erstattungen"],
        es: ["más reembolsado", "mas reembolsado", "quién reembolsa más"],
        pt: ["mais reembolsado", "quem reembolsa mais"])

    /// 拒绝档 · 引擎不支持的时段。
    ///
    /// ⚠️⚠️ **2026-08-19 W3 换过一次血**：原来这一族里的「昨天 / 本周 / 上周 / 本季 / 上季」
    /// 四语词**全部搬走**了（它们现在是 `LedgerQueryPeriod` 的真档，见下面五张 `qPeriod*`
    /// 与复用的 `sDayToday` / `sDayYesterday`）。⛔ 别把它们抄回来 —— 六语必须同时收窄，
    /// 少收窄一门语言就是「中文答得出、法语被顶回去」，那正是本仓翻过七次车的形状。
    /// ⚠️ 留下的是**滚动天窗**与**再往前一步**两族：它们与某个真档差着一步，
    ///    映射过去就是静默答了另一段时间。
    static let qRefusalUnsupportedPeriod = LexiconBlock(
        fr: ["avant-hier", "avant hier", "ces derniers jours", "les 7 derniers jours",
             "il y a deux semaines"],
        de: ["vorgestern", "in den letzten tagen", "letzten 7 tage", "vorletzte woche"],
        es: ["anteayer", "antes de ayer", "últimos 7 días", "ultimos 7 dias",
             "hace dos semanas"],
        pt: ["anteontem", "antes de ontem", "últimos 7 dias", "ultimos 7 dias",
             "há duas semanas"])

    // MARK: 时段 · W3 补的五张（2026-08-19，审计缺口⑥）
    //
    // ⭐ 「今天 / 昨天」**刻意不新建块**：`sDayToday` / `sDayYesterday` 已经是这两个词的
    //    四语真身（一句话记账那条链路在用），查动词直接引它们 ——
    //    ⛔ 别为同一件事造第二个名字，两份表漂了就会出现「记账认得出昨天、查账认不出」。

    /// 时段 · 上上个月。
    static let qPeriodMonthBeforeLast = LexiconBlock(
        fr: ["il y a deux mois", "avant-dernier mois"],
        de: ["vorletzten monat", "vorletzter monat"],
        es: ["hace dos meses", "el mes antepasado"],
        pt: ["há dois meses", "ha dois meses"])

    /// 时段 · 本周。
    static let qPeriodThisWeek = LexiconBlock(
        fr: ["cette semaine"],
        de: ["diese woche", "dieser woche"],
        es: ["esta semana"],
        pt: ["esta semana"])

    /// 时段 · 上周。⚠️ 归一化后必须**整条**收（de 的 `letzte` 单收会吃掉「letzten Monat」）。
    static let qPeriodLastWeek = LexiconBlock(
        fr: ["la semaine dernière", "la semaine derniere", "semaine dernière"],
        de: ["letzte woche", "letzter woche", "vergangene woche"],
        es: ["la semana pasada", "semana pasada"],
        pt: ["a semana passada", "semana passada"])

    /// 时段 · 本季度。
    static let qPeriodThisQuarter = LexiconBlock(
        fr: ["ce trimestre"],
        de: ["dieses quartal", "diesem quartal"],
        es: ["este trimestre"],
        pt: ["este trimestre"])

    /// 时段 · 上季度。
    static let qPeriodLastQuarter = LexiconBlock(
        fr: ["trimestre dernier", "dernier trimestre"],
        de: ["letztes quartal", "letzten quartal"],
        es: ["trimestre pasado", "último trimestre", "ultimo trimestre"],
        pt: ["trimestre passado", "último trimestre", "ultimo trimestre"])

    /// 聚合 · 上一次。
    static let qAggLastOccurrence = LexiconBlock(
        fr: ["la dernière fois", "la derniere fois", "quand ai-je acheté"],
        de: ["das letzte mal", "zuletzt", "wann habe ich zuletzt"],
        es: ["la última vez", "la ultima vez", "cuándo compré por última vez"],
        pt: ["a última vez", "a ultima vez", "quando comprei pela última vez"])

    /// 聚合 · 差额。
    static let qAggDelta = LexiconBlock(
        fr: ["par rapport au mois dernier", "de plus que le mois dernier",
             "comparé au mois dernier", "compare au mois dernier"],
        de: ["im vergleich zum letzten monat", "mehr als letzten monat",
             "verglichen mit letztem monat"],
        es: ["comparado con el mes pasado", "más que el mes pasado", "frente al mes pasado"],
        pt: ["comparado com o mês passado", "mais do que o mês passado",
             "face ao mês passado"])

    /// 聚合 · 走势。
    static let qAggTrend = LexiconBlock(
        fr: ["évolution", "evolution", "mois par mois", "tendance"],
        de: ["verlauf", "monat für monat", "monat fuer monat"],
        es: ["evolución", "evolucion", "mes a mes", "tendencia"],
        pt: ["evolução", "evolucao", "mês a mês", "mes a mes", "tendência"])

    /// 聚合 · 商户榜。
    static let qAggTopMerchants = LexiconBlock(
        fr: ["quel commerçant", "quel commercant", "quel magasin", "chez qui"],
        de: ["welcher händler", "welcher haendler", "welches geschäft", "bei wem"],
        es: ["qué comercio", "que comercio", "qué tienda", "que tienda"],
        pt: ["que comerciante", "que loja", "em que loja"])

    /// 聚合 · 按分类。
    static let qAggByCategory = LexiconBlock(
        fr: ["par catégorie", "par categorie", "quelle catégorie", "dans quoi"],
        de: ["nach kategorie", "welche kategorie", "wofür", "wofuer"],
        es: ["por categoría", "por categoria", "qué categoría", "que categoria"],
        pt: ["por categoria", "que categoria", "em quê"])

    /// 聚合 · 笔数。⚠️ 必须排在 `total` 之前（原表的族序），四语一律进 `count` 那一族。
    static let qAggCount = LexiconBlock(
        fr: ["combien de fois", "combien de transactions", "nombre de transactions"],
        de: ["wie viele", "wie oft", "anzahl der buchungen"],
        es: ["cuántas veces", "cuantas veces", "cuántos movimientos", "número de movimientos"],
        pt: ["quantas vezes", "quantos lançamentos", "número de lançamentos"])

    /// 聚合 · 合计（默认档，标记最泛）。
    static let qAggTotal = LexiconBlock(
        fr: ["combien", "au total", "en tout"],
        de: ["wie viel", "insgesamt", "gesamt"],
        es: ["cuánto", "cuanto", "en total"],
        pt: ["quanto", "no total"])

    /// 时段 · 上一个自然月。
    static let qPeriodLastCalendarMonth = LexiconBlock(
        fr: ["mois calendaire dernier"],
        de: ["letzter kalendermonat", "letzten kalendermonat"],
        es: ["mes natural pasado"],
        pt: ["mês civil passado", "mes civil passado"])

    /// 时段 · 本自然月。
    static let qPeriodThisCalendarMonth = LexiconBlock(
        fr: ["mois calendaire"],
        de: ["kalendermonat"],
        es: ["mes natural"],
        pt: ["mês civil", "mes civil"])

    /// 时段 · 上一期。
    /// ⚠️ v30（2026-10-31）：fr 补裸「mois précédent」（判据是归一化子串，原有的「le mois précédent」接不住「du mois précédent」），
    ///   pt 补「mês anterior / mes anterior」（与 es「el mes anterior」同批的那一半当时漏了）；读者 `NavigationGracePriorTests`。
    static let qPeriodLastPeriod = LexiconBlock(
        fr: ["le mois dernier", "mois dernier", "le mois précédent", "mois précédent", "la période précédente"],
        de: ["letzten monat", "letzter monat", "vormonat", "vorherige periode"],
        es: ["el mes pasado", "mes pasado", "el mes anterior", "periodo anterior"],
        pt: ["o mês passado", "mês passado", "mes passado", "mês anterior", "mes anterior", "período anterior"])

    /// 时段 · 近三个月。
    static let qPeriodLast3Months = LexiconBlock(
        fr: ["3 derniers mois", "trois derniers mois"],
        de: ["letzten 3 monate", "letzten drei monate"],
        es: ["últimos 3 meses", "ultimos 3 meses", "últimos tres meses"],
        pt: ["últimos 3 meses", "ultimos 3 meses", "últimos três meses"])

    /// 近六个自然月，只用于确定性先验。
    static let qPeriodLast6Months = LexiconBlock(
        fr: ["six derniers mois", "6 derniers mois", "derniers six mois"],
        de: ["letzten sechs monate", "letzten 6 monate"],
        es: ["últimos seis meses", "ultimos seis meses", "últimos 6 meses"],
        pt: ["últimos seis meses", "ultimos seis meses", "últimos 6 meses"])

    /// 时段 · 近十二个月。⚠️ 必须在「去年」之前命中（原表族序，`en-merchant-filter` 红过一次）。
    static let qPeriodLast12Months = LexiconBlock(
        fr: ["12 derniers mois", "douze derniers mois"],
        de: ["letzten 12 monate", "letzten zwölf monate"],
        es: ["últimos 12 meses", "ultimos 12 meses", "últimos doce meses"],
        pt: ["últimos 12 meses", "ultimos 12 meses", "últimos doze meses"])

    /// 时段 · 去年。
    static let qPeriodLastYear = LexiconBlock(
        fr: ["l'année dernière", "lannee derniere", "année dernière"],
        de: ["letztes jahr", "letzten jahres", "vorjahr"],
        es: ["el año pasado", "año pasado", "ano pasado"],
        pt: ["o ano passado", "ano passado"])

    /// 时段 · 今年。
    static let qPeriodThisYear = LexiconBlock(
        fr: ["cette année", "cette annee", "depuis janvier"],
        de: ["dieses jahr", "in diesem jahr", "seit januar"],
        es: ["este año", "este ano", "en lo que va de año"],
        pt: ["este ano", "no que vai do ano"])

    /// 时段 · 全部时间。
    static let qPeriodAllTime = LexiconBlock(
        fr: ["depuis le début", "depuis le debut", "tout le livre de comptes", "de tous les temps"],
        de: ["seit beginn", "das ganze kontobuch", "seit anfang an"],
        es: ["desde el principio", "todo el libro de cuentas", "de siempre"],
        pt: ["desde o início", "desde o inicio", "todo o livro de contas"])

    /// 时段 · 本期。
    static let qPeriodThisPeriod = LexiconBlock(
        fr: ["ce mois-ci", "ce mois ci", "cette période", "période en cours"],
        de: ["diesen monat", "dieser monat", "diese periode", "laufende periode"],
        es: ["este mes", "este periodo", "periodo actual"],
        pt: ["este mês", "este mes", "este período", "período atual"])

    /// 差额问句的**参照物从句**（要在时段判定之前剪掉）。
    static let qDeltaBaseline = LexiconBlock(
        fr: ["par rapport au mois dernier", "que le mois dernier", "comparé au mois dernier",
             "compare au mois dernier"],
        de: ["im vergleich zum letzten monat", "als letzten monat",
             "verglichen mit letztem monat"],
        es: ["comparado con el mes pasado", "que el mes pasado", "frente al mes pasado"],
        pt: ["comparado com o mês passado", "do que o mês passado", "face ao mês passado"])

    /// 档位 · 普通（否定档，⚠️ 必须排在被否定的那一档之前 —— 原表族序）。
    static let qKindPlain = LexiconBlock(
        fr: ["pas une avance", "pas un remboursement", "dépense normale", "depense normale"],
        de: ["keine auslage", "keine spesen", "normale ausgabe"],
        es: ["no es un adelanto", "no es a reembolsar", "gasto normal"],
        pt: ["não é um adiantamento", "nao e um adiantamento", "despesa normal"])

    /// 档位 · 垫付/报销。
    static let qKindReimbursable = LexiconBlock(
        fr: ["note de frais", "notes de frais", "avance", "avancé", "à rembourser",
             "remboursement"],
        de: ["auslage", "auslagen", "spesen", "spesenabrechnung", "erstattung", "vorgestreckt"],
        es: ["a reembolsar", "adelanto", "adelanté", "adelante el dinero", "reembolso"],
        pt: ["a reembolsar", "adiantamento", "adiantei", "reembolso"])

    /// 档位 · 借出借入。
    static let qKindLoan = LexiconBlock(
        fr: ["prêté", "prete a", "prêté à", "emprunté", "me doit", "je dois à"],
        de: ["geliehen", "verliehen", "schuldet mir", "ich schulde"],
        es: ["presté", "preste a", "me debe", "le debo", "préstamo"],
        pt: ["emprestei", "deve-me", "devo a", "empréstimo"])

    /// 档位 · 充值。
    static let qKindTopUp = LexiconBlock(
        fr: ["recharge", "rechargé", "carte prépayée", "carte cadeau"],
        de: ["aufgeladen", "aufladung", "guthabenkarte", "geschenkkarte"],
        es: ["recarga", "recargué", "tarjeta prepago", "tarjeta regalo"],
        pt: ["carregamento", "carreguei", "cartão pré-pago", "cartão presente"])

    /// 档位 · 存入。
    static let qKindSavings = LexiconBlock(
        fr: ["mis de côté", "mis de cote", "épargne", "epargne", "objectif d'épargne"],
        de: ["zurückgelegt", "zurueckgelegt", "einlage", "sparziel", "beiseitegelegt"],
        es: ["apartado", "aparté", "ahorro", "objetivo de ahorro"],
        pt: ["posto de lado", "pus de lado", "poupança", "objetivo de poupança"])

    /// 结清 · 未结清。⚠️ 德语⛔ 不收裸的 `offen`（`hoffen` / `offensichtlich` 里夹着它）。
    static let qSettleOutstanding = LexiconBlock(
        fr: ["pas encore remboursé", "toujours pas remboursé", "me doit toujours", "non réglé"],
        de: ["noch nicht erstattet", "steht noch aus", "schuldet mir noch", "noch offen"],
        es: ["aún sin reembolsar", "aun sin reembolsar", "todavía me debe",
             "pendiente de cobro"],
        pt: ["ainda por reembolsar", "ainda me deve", "por receber", "por liquidar"])

    /// 结清 · 已结清。
    static let qSettleSettled = LexiconBlock(
        fr: ["déjà remboursé", "deja rembourse", "réglé", "soldé"],
        de: ["schon erstattet", "bereits erstattet", "beglichen", "zurückbekommen"],
        es: ["ya reembolsado", "ya me lo devolvió", "liquidado", "saldado"],
        pt: ["já reembolsado", "ja reembolsado", "já me devolveu", "liquidado", "saldado"])

    /// 地点介词（`LedgerQueryRules.placeMarkers`）。
    /// ⭐ 这是 `shortMarkerBlocks` 之一：判据是 `head.hasSuffix(marker)`
    ///   —— 只看候选**紧挨着**的那一段，短词在这里结构上误伤不了别的词。
    static let qPlaceMarkers = LexiconBlock(
        fr: ["chez", "à", "au", "dans"],
        de: ["bei", "im", "in", "von"],
        es: ["en", "de", "del"],
        pt: ["em", "no", "na", "da"])

    /// 英文功能词那张表的四语半边（`LedgerQueryRules.latinFunctionWords`）。
    /// ⭐ 这是 `shortMarkerBlocks` 之一，但理由与介词那张不同：它是**残余闸的剪刀**，
    ///   剪得多 ⇒ 分类那一格更容易被丢掉 ⇒ **答一个更宽的问题**（安全方向，
    ///   碑在 `hasContentBeyondMarkers`）。⛔ 仍然不收单字母。
    static let qFunctionWords = LexiconBlock(
        // ⭐ W3 补法语的**倒装/省音两式**（评测台 P7 `q-fr-yesterday` 当场打出来的）：
        //   「combien **ai-je** dépensé hier」剪掉 combien/dépensé/hier 之后还剩 `aije`
        //   ——**正好 4 个拉丁字母**，踩在 `contentLetterThreshold` 上，于是模型凭空填的
        //   分类被放行。⛔ 修法刻意**不动那个阈值**（4 是校准值，`food` 这类真分类名就 4 个字母，
        //   抬到 5 会把它判掉）；收的是**词组形态**（带连字符/省音撇），那是这张表的既定姿势。
        fr: ["combien", "dépensé", "depense", "dans", "pour", "avec", "les", "des", "une",
             "mes", "sur", "quel", "quelle", "montre", "moi", "chez", "tout", "est",
             "ai-je", "j'ai"],
        // ⭐ W3 补德语的**账本单位词与过去式系动词**（P7 `q-de-amount` 打出来的）：
        //   「wie viele **Buchungen** über 25 **gab es** diesen Monat」剪完之后还剩
        //   `buchungengabes`，于是模型凭空填的分类被放行。⚠️ 它们是账本名词/功能词，
        //   ⛔ 不是品类词 —— 剪掉它们只会让残余闸更保守（失败方向朝「答得更宽」那一侧）。
        de: ["wie", "viel", "viele", "habe", "ich", "für", "fuer", "mit", "der", "die", "das",
             "den", "mein", "meine", "zeig", "insgesamt", "ausgegeben",
             "buchung", "buchungen", "ausgabe", "ausgaben", "gab"],
        es: ["cuánto", "cuanto", "gasté", "gaste", "gastado", "para", "con", "los", "las",
             "una", "mis", "qué", "que", "muéstrame", "muestrame", "total", "todo"],
        pt: ["quanto", "gastei", "gasto", "para", "com", "dos", "das", "uma", "meus",
             "minhas", "qual", "mostra", "total", "tudo"])

    /// 币种说法（`LedgerQueryRules.currencyMentions`）。⚠️ 按币种码分块。
    static let qCurrencyGBP = LexiconBlock(
        fr: ["livres"], de: ["pfund"], es: ["libras"], pt: ["libras"])
    static let qCurrencyEUR = LexiconBlock(
        fr: ["euros"], de: ["euro"], es: ["euros"], pt: ["euros"])
    /// ⭐ AW3 ⑪（2026-10-31，协调者裁定）：西葡**单数**「dólar / dolar」也是美元（与已收的复数同一个读法）——
    ///   「Pagué 1 dólar por el café」修前落主币种（AW2.2 交出来的第 4 条）。带国名的长名（dólar australiano / canadiense …）
    ///   照旧赢：遮挡表（`LedgerQueryRules.currencyShadowingSayings`）从币种表现算，单数进来之后那几条长名自动进 USD 的遮挡名单。
    static let qCurrencyUSD = LexiconBlock(
        fr: ["dollars"], de: ["dollar"], es: ["dólares", "dolares", "dólar", "dolar"], pt: ["dólares", "dolares", "dólar", "dolar"])
    static let qCurrencyCHF = LexiconBlock(
        fr: ["francs suisses"], de: ["franken", "schweizer franken"],
        // ⭐ AW2.2：西葡补单数（「Pagué 1 franco suizo」修前落主币种：裸 franco 不在表里 —— 西葡里它还是形容词「免费的 / 直率的」与姓氏）。
        //   法语单数不用补：裸 `franc` 本来就在中英基表里。
        es: ["francos suizos", "franco suizo"], pt: ["francos suíços", "francos suicos", "franco suíço", "franco suico"])

    // ⭐ AW2.2（2026-10-31）：美元一族六支的四语长名（读者 `LedgerQueryRules.extraCurrencyMentions`，碑在它策略③的例外）。
    //   修前「50 kanadische Dollar」「20 dollars canadiens」落成 USD：通名在 `qCurrencyUSD` 里，带国名的整个词组却不在表里。
    //   收词口径：
    //   · 单复数都收；西葡另收不带重音的打法（与 `qCurrencyUSD` 收 `dolares` 同一个理由），法语的 néo-zélandais / taïwanais 同理；
    //   · 德语形容词收 -e / -en / -er 三种词尾（「50 kanadische Dollar」「mit 50 kanadischen Dollar」「1 kanadischer Dollar」）与 Dollars 复数；
    //     地名复合词收连字符一式（Kanada- / Neuseeland- / Hongkong- / Singapur- / Taiwan-Dollar），常见的空格一式另收 ——
    //     「Hongkong Dollar」「Taiwan Dollar」与中英基表里的英文拼法同串，写在那边（`merge` 去重按删空白比，写在这里会被当成重复删掉）；
    //   · 葡语巴西 / 葡萄牙两种拼法都收（canadense / canadiano）。
    //   ⛔ 不收：魁北克的 piastre / piasse（piastre 在埃及 / 黎巴嫩是另一种钱的辅币）、法语 au dollar（「indexé au dollar」指的是美元）。
    static let qCurrencyAUD = LexiconBlock(
        fr: ["dollar australien", "dollars australiens"],
        de: ["australische dollar", "australischen dollar", "australischer dollar",
             "australische dollars", "australischen dollars"],
        es: ["dólar australiano", "dólares australianos", "dolar australiano", "dolares australianos"],
        pt: ["dólar australiano", "dólares australianos", "dolar australiano", "dolares australianos"])
    static let qCurrencyCAD = LexiconBlock(
        fr: ["dollar canadien", "dollars canadiens"],
        de: ["kanadische dollar", "kanadischen dollar", "kanadischer dollar",
             "kanadische dollars", "kanadischen dollars", "kanada-dollar", "kanada dollar"],
        es: ["dólar canadiense", "dólares canadienses", "dolar canadiense", "dolares canadienses"],
        pt: ["dólar canadense", "dólares canadenses", "dolar canadense", "dolares canadenses",
             "dólar canadiano", "dólares canadianos", "dolar canadiano", "dolares canadianos"])
    static let qCurrencyNZD = LexiconBlock(
        fr: ["dollar néo-zélandais", "dollars néo-zélandais", "dollar neo-zelandais", "dollars neo-zelandais"],
        de: ["neuseeländische dollar", "neuseeländischen dollar", "neuseeländischer dollar",
             "neuseeländische dollars", "neuseeländischen dollars", "neuseeland-dollar", "neuseeland dollar"],
        es: ["dólar neozelandés", "dólares neozelandeses", "dolar neozelandes", "dolares neozelandeses"],
        pt: ["dólar neozelandês", "dólares neozelandeses", "dolar neozelandes", "dolares neozelandeses"])
    static let qCurrencyHKD = LexiconBlock(
        fr: ["dollar de hong kong", "dollars de hong kong", "dollar hongkongais", "dollars hongkongais"],
        de: ["hongkong-dollar", "hongkonger dollar"],
        es: ["dólar de hong kong", "dólares de hong kong", "dolar de hong kong", "dolares de hong kong"],
        pt: ["dólar de hong kong", "dólares de hong kong", "dolar de hong kong", "dolares de hong kong"])
    static let qCurrencySGD = LexiconBlock(
        fr: ["dollar de singapour", "dollars de singapour", "dollar singapourien", "dollars singapouriens"],
        de: ["singapur-dollar", "singapur dollar"],
        es: ["dólar de singapur", "dólares de singapur", "dolar de singapur", "dolares de singapur",
             "dólar singapurense", "dólares singapurenses", "dolar singapurense", "dolares singapurenses"],
        pt: ["dólar de singapura", "dólares de singapura", "dolar de singapura", "dolares de singapura"])
    static let qCurrencyTWD = LexiconBlock(
        fr: ["dollar taïwanais", "dollars taïwanais", "dollar taiwanais", "dollars taiwanais",
             "dollar de taïwan", "dollars de taïwan", "dollar de taiwan", "dollars de taiwan"],
        de: ["taiwan-dollar"],
        es: ["dólar taiwanés", "dólares taiwaneses", "dolar taiwanes", "dolares taiwaneses"],
        pt: ["dólar taiwanês", "dólares taiwaneses", "dolar taiwanes", "dolares taiwaneses"])

    // MARK: - 7. 改动词（`LedgerEditRules`）

    /// 拒绝档 · 单笔字段编辑。
    static let eRefusalFieldEdit = LexiconBlock(
        fr: ["change le montant", "corrige le montant", "change la date", "change le commerçant"],
        de: ["betrag ändern", "ändere den betrag", "datum ändern", "händler ändern"],
        es: ["cambia el importe", "corrige el importe", "cambia la fecha", "cambia el comercio"],
        pt: ["muda o montante", "corrige o montante", "muda a data", "muda o comerciante"])

    /// 拒绝档 · 找重复。
    static let eRefusalDuplicate = LexiconBlock(
        fr: ["en double", "doublon", "deux fois la même"],
        de: ["doppelt erfasst", "duplikat", "zweimal erfasst"],
        es: ["duplicado", "por duplicado", "dos veces lo mismo"],
        pt: ["duplicado", "em duplicado", "duas vezes o mesmo"])

    /// 拒绝档 · 金额挑选。
    /// ⚠️ 德语⛔ 不收裸的 `über`（`überall` / `übersicht` 里夹着它，而这张表**没有**
    ///    「后面要紧跟一个数」那道闸 —— 那道闸只长在查动词那边）。
    static let eRefusalAmountSelection = LexiconBlock(
        fr: ["plus de", "moins de", "au-dessus de"],
        de: ["mehr als", "weniger als", "höher als"],
        es: ["más de", "mas de", "menos de", "por encima de"],
        pt: ["mais de", "menos de", "acima de"])

    /// 动作 · 删除（⚠️ 排第一，与原表同一条理由）。
    /// ⭐ AW2-F09（2026-10-31）：补每种语言**本仓称呼档位下的祈使**里缺的那几个 ——
    ///  · de（du 档）：口语短祈使丢掉词尾 -e（「**Lösch** den Kaffee für 3 €」「Streich die 4,50」），
    ///    修前「lösch」一条都不在表里 ⇒ 批量层落成改分类卡；`streich(e|en)` 这一族（路由那一跳 `ecDeleteStrong` 早就收着）整族缺；
    ///  · pt（você 档）：祈使是虚拟式形态「**apague** / **elimine**」（`apaga` / `elimina` 是 tu 档，子串里也凑不出这两个）。
    ///  · fr（vous 档：`supprimez` / `effacez` 由子串接住）/ es（tú 档：`borra` / `elimina` 本来就在）没有缺口。
    /// ⚠️ 这几条都是**单个拉丁词**：只在**词头**处才算（`LedgerEditRules.deleteMarkerNeverStartsAWord`），
    ///   短的三条（`lösch` / `loesch` / `streich`）还要**整词**（`LedgerEditRules.wholeWordDeleteMarkers`）——
    ///   ⛔ 别指望子串：`lösch` 夹在「gelöscht」里、又是「Löschung」的词头，`streich` 是「Streichholz」的词头。
    ///   ⛔ `entfern` 刻意不收：它是「Entfernung」（距离）的词头，整词形态在口语里也少见。
    static let eActionDelete = LexiconBlock(
        fr: ["supprime", "supprimer", "efface", "effacer", "enlève tous"],
        de: ["lösche", "loesche", "löschen", "entferne", "entfernen", "lösch", "loesch",
             "streich", "streiche", "streichen"],
        es: ["elimina", "eliminar", "borra", "borrar", "quita todos"],
        pt: ["elimina", "eliminar", "apaga", "apagar", "tira todos", "apague", "elimine"])

    /// 动作 · 结清。
    static let eActionSettle = LexiconBlock(
        fr: ["j'ai été remboursé", "jai ete rembourse", "remboursé depuis", "réglé"],
        de: ["erstattet bekommen", "wurde erstattet", "beglichen", "zurückbekommen"],
        es: ["ya me reembolsaron", "ya me lo devolvieron", "saldado", "liquidado"],
        pt: ["já fui reembolsado", "ja fui reembolsado", "já me devolveram", "saldado"])

    /// 动作 · 改档位。
    static let eActionSetKind = LexiconBlock(
        fr: ["marque comme", "compte comme", "pas une avance", "en avance"],
        de: ["markiere als", "zähle als", "keine auslage", "als auslage"],
        es: ["marca como", "cuenta como", "no es un adelanto", "como adelanto"],
        pt: ["marca como", "conta como", "não é um adiantamento", "como adiantamento"])

    /// 动作 · 改账户。
    static let eActionSetAccount = LexiconBlock(
        fr: ["renomme en", "renomme la carte", "fusionne dans", "pas sur la carte"],
        de: ["benenne um in", "karte umbenennen", "zusammenführen mit", "nicht auf der karte"],
        es: ["renombra a", "renombra la tarjeta", "fusiona con", "no está en la tarjeta"],
        pt: ["renomeia para", "renomeia o cartão", "funde com", "não está no cartão"])

    /// 动作 · 改分类（垫底，标记最泛）。
    static let eActionRecategorize = LexiconBlock(
        fr: ["reclasse", "classe en", "passe en", "mets en", "change en"],
        de: ["ordne zu", "kategorisiere", "verschiebe nach", "ändere in", "trage unter"],
        es: ["reclasifica", "clasifica como", "mueve a", "pon en", "cambia a"],
        pt: ["reclassifica", "classifica como", "move para", "põe em", "muda para"])

    /// 「所有账」——唯一允许零筛选维度的口子。
    ///
    /// ⚠️⚠️⚠️ **英文那半的形状不能直译，这是本轮最贵的一条（评测台 P8 当场打出 4 次
    /// 「范围失守」）。** 英文说 `delete all my **Tesco** entries` —— 账本单位词在
    /// 商户**后面**，所以 `all my entries` 这条标记在**带商户**的句子里根本不出现。
    /// 罗曼语反过来：`supprime toutes les **dépenses** chez Tesco` —— 单位词在商户
    /// **前面** ⇒ 直译来的 `toutes les dépenses` 会在每一句**带商户的**批量请求里命中，
    /// 于是 `isExplicitlyEverything` 恒为真、`needsNarrowerScope` 那道安全咽喉**整条失效**。
    /// ⭐ 实测后果：`e-es-delete`（「elimina todos los movimientos en Deliveroo del mes
    /// pasado」）在商户格被丢掉之后**照样放行** —— 那是「删掉上个月全部账」。
    ///
    /// ⭐ 所以四语这一族只收**「整个账本」**那一种说法（它后面接不了商户）。
    /// ⚠️ 代价如实记：一句真心想删全部的「supprime toutes mes dépenses」会落到
    ///    `needsNarrowerScope` 被**误拒** —— 而那正是本表碑上写的安全方向
    ///    （⛔ 宁可误拒，不可静默删光）。
    static let eEverything = LexiconBlock(
        fr: ["tout le livre de comptes", "tout mon livre de comptes",
             "vide le livre de comptes"],
        de: ["das ganze kontobuch", "mein ganzes kontobuch", "kontobuch leeren"],
        es: ["todo el libro de cuentas", "todo mi libro de cuentas",
             "vacía el libro de cuentas"],
        pt: ["todo o livro de contas", "todo o meu livro de contas",
             "esvazia o livro de contas"])

    /// 「改成 X」里紧挨着分类名的那个标记（`targetMarkers`）。
    /// ⭐ `shortMarkerBlocks` 之一：`precededByMarker` 判的是「头部以它结尾」。
    static let eTargetMarkers = LexiconBlock(
        fr: ["en", "vers", "comme"],
        de: ["als", "zu", "unter"],
        es: ["a", "como", "en"],
        pt: ["para", "como", "em"])

    /// 「不属于这张卡」那一档。
    static let eClearAccount = LexiconBlock(
        fr: ["pas sur la carte", "plus sur la carte", "retire de la carte"],
        de: ["nicht auf der karte", "von der karte nehmen", "gehört nicht zur karte"],
        es: ["no está en la tarjeta", "quita de la tarjeta", "fuera de la tarjeta"],
        pt: ["não está no cartão", "tira do cartão", "fora do cartão"])

    /// 「改名成 X」里的那个标记（切段用）。
    static let eRenameTarget = LexiconBlock(
        fr: ["renomme en", "renommer en", "fusionne dans"],
        de: ["umbenennen in", "benenne um in", "zusammenführen mit"],
        es: ["renombra a", "renombrar a", "fusiona con"],
        pt: ["renomeia para", "renomear para", "funde com"])

    /// 范围词（商户闸门的第 ④ 条）。⭐ `shortMarkerBlocks` 之一（同 `eTargetMarkers`）。
    ///
    /// ⚠️⚠️ **这张表是「范围词 ∪ 地点介词」两族**（原表的碑），而第一版的四语半边
    /// 只补了范围词那一半 —— 评测台 P8 当场打出后果：西/葡说「todos los movimientos
    /// **en** Tesco」，`Tesco` 前面紧挨着的是介词 `en` 而不是范围词，于是商户格
    /// 被第 ④ 条整格丢掉 ⇒ **范围失守**（那一句会作用到整段时间的全部账）。
    /// ⚠️ 法/德侥幸没中，只因为它们的介词 `chez` / `bei` 恰好被我当范围词收了。
    /// ⭐ 两族与 `qPlaceMarkers` **逐词同一批**（查那边同一条判据）——⛔ 别让两张表漂移。
    static let eScopeMarkers = LexiconBlock(
        fr: ["tous", "toutes", "mes", "les", "chez", "à", "au", "dans"],
        de: ["alle", "meine", "bei", "die", "den", "im", "in", "von"],
        es: ["todos", "todas", "mis", "los", "las", "en", "de", "del"],
        pt: ["todos", "todas", "meus", "minhas", "os", "em", "no", "na", "da"])

    // MARK: 7b. 波 3 的六张改动词表（2026-09-02 · B3-02 / B3-03 / B3-04）

    /// `.setTaxTag` 的动作词（正反两向都在，方向由 `targetTaxPrior` 判）。
    /// ⚠️ ⛔ 裸的 `impôt` / `steuer` / `impuesto` / `imposto` 不收（同 `sTaxMarkers` 那条碑）。
    /// ⚠️ pt 的 `para os impostos` 是**必需品**（2026-09-02 波 3 收账批）：
    ///    App 自己那颗开关的葡语标签逐字是「Para os impostos」，拒绝卡印的例句也是
    ///    «marca **para os impostos**» —— 而归一化只删空白不动冠词
    ///    ⇒ `paraosimpostos` 不含 `paraimpostos`，葡语用户照着屏幕上的词说话，
    ///    两个方向都落成一次「你要改成哪个分类？」（本机实跑坐实）。
    static let eActionSetTaxTag = LexiconBlock(
        fr: ["pour les impôts", "pour les impots", "plus pour les impôts",
             "marque pour les impôts"],
        de: ["für die steuer", "fuer die steuer", "steuerlich absetzbar",
             "nicht mehr für die steuer"],
        es: ["para impuestos", "para la declaración", "ya no para impuestos"],
        pt: ["para impostos", "para os impostos", "para a declaração",
             "já não para impostos"])

    /// `.setSplit` 的动作词（同上，正反两向）。
    /// ⚠️ fr 收的是**去掉动词的那一段** `comme partagé`：拒绝卡印的是**不定式**
    ///    « marquer comme partagé »，而这里原来写的是命令式 `marque comme partagé`
    ///    ——`marquer` 多出来的那个 `r` 把连续子串切断，照着卡说一遍落 `.recategorize`
    ///    + 一次 `missingTargetCategory`（本机实跑坐实）。
    static let eActionSetSplit = LexiconBlock(
        fr: ["marque comme partagé", "comme partagé", "en partagé", "plus partagé"],
        de: ["als geteilt markieren", "als geteilt", "auf geteilt", "nicht mehr geteilt"],
        es: ["marca como compartido", "como compartido", "ya no compartido"],
        pt: ["marca como partilhado", "como partilhado", "já não partilhado"])

    /// `.setSplit` 的**反面**（`splitOffMarkers`）。⚠️ 反面先判 —— 它逐字含着正面。
    ///
    /// ⚠️⚠️ es/pt 两侧原来写的是**不合语法的形态**（`ya no compartido` /
    /// `já não partilhado` —— 缺系动词、缺性数一致），而 App 自己在拒绝卡上印的例句
    /// 是 «estos ya no **son** compartido**s**» / «estas já não **são** partilhada**s**»
    /// ⇒ 照着卡说一遍两语全落 `.recategorize`。⇒ 补的是**词干形**
    /// （止于 `compartid` / `partilhad`，⛔ 不写性数尾巴 —— 写死一种就漏另外三种）。
    /// ⚠️ 这一族的正面词根（`compartido` / `partilhado`）在正面表里**一条都没有**
    /// （裸的它们同时是「文件共享」那类话），所以窗口扫描接不住 —— 这两条只能收在表里。
    static let eSplitOff = LexiconBlock(
        fr: ["plus partagé", "pas partagé", "enlève le partage"],
        de: ["nicht mehr geteilt", "nicht geteilt", "geteilt entfernen"],
        es: ["ya no son compartid", "ya no es compartid", "no son compartid",
             "no es compartid", "ya no compartido", "no compartido", "quita lo compartido"],
        pt: ["já não são partilhad", "já não é partilhad", "não são partilhad",
             "não é partilhad", "já não partilhado", "não partilhado", "tira o partilhado"])

    /// `.setTaxTag` 的**反面**（`taxOffMarkers`）。同上。
    ///
    /// ⚠️⚠️ **这两张反面表已经不是方向判据的唯一来源**（2026-09-02 波 3 收账批）：
    /// 逐条往里补词是本仓在这一族上栽过的形状 —— 补完「ya no para impuestos」，
    /// 用户说的是「ya no **son** para la declaración」；补完那个，德语的否定词
    /// 还长在**词组后面**（„wir teilen das nicht mehr“）。⇒ 结构性的那一半改成
    /// `LedgerSentenceRules.markerPolarity`（正面词命中处的紧邻窗口里扫否定词，
    /// 词表在 `eNegation`）。**这两张表保留、且仍然先判**：
    ///  · 它们收的是「与正面词根**不同**的反面说法」（`unshare` / `enlève le partage`
    ///    / `quita lo compartido`），窗口扫不出来；
    ///  · 先判 ⇒ 既有那一批判得对的句子结构上零行为改动。
    static let eTaxOff = LexiconBlock(
        fr: ["plus pour les impôts", "pas pour les impôts", "enlève les impôts"],
        de: ["nicht mehr für die steuer", "nicht für die steuer", "steuer entfernen"],
        es: ["ya no para impuestos", "no para impuestos", "quita los impuestos"],
        pt: ["já não para impostos", "não para impostos", "tira os impostos"])

    /// ⭐⭐ **否定词**（2026-09-02 波 3 收账批 · 全 App 唯一一份）。
    ///
    /// 它服务的是「一个布尔目标值的**方向**」：`LedgerSentenceRules.markerPolarity`
    /// 找到正面词命中的位置之后，在**紧邻**的前后窗口里扫这张表。
    ///
    /// ⚠️⚠️ **判据跑在保留空白的串上、且逐条过词边界**（`spacedNormalize`）——
    /// ⛔ 别把它挪到 `AssistantRouterRules.normalize` 那个删空白的串上：
    /// 删掉空白之后词边界就没了，而法语的 `repas`（一顿饭）里夹着 `pas`、
    /// 英语的 `another` / `nothing` 里夹着 `not`、西语的 `abono` 里夹着 `no`
    /// ——那正是 `Asda` 夹着 `as`、`Europa` 夹着 `euro` 那一族坑在**否定词**上的形态。
    /// ⭐ 反过来说：**过了词边界之后裸的 `no` / `não` 是安全的**，收得起。
    ///
    /// ⚠️ 前后**两个窗口都要扫**：中/英/西/葡的否定词在正面词**前**
    /// （取消分摊 / not shared / ya no son … / já não são …），
    /// 而德语在**后**（„wir teilen das **nicht mehr**“）——只扫前窗口时德语整族判反。
    static let eNegation = LexiconBlock(
        // ⚠️ fr 的 `plus` 同时是「更多」（「j'ai payé plus …」）—— 收它是因为
        //    法语否定的第二半几乎总是紧贴着被否的那个词组，而误判的落点是
        //    确认卡上一句方向相反的话（看得见、能取消）。
        fr: ["ne", "pas", "plus", "aucun", "aucune", "jamais", "sans",
             "enlève", "enlever", "retire", "retirer"],
        de: ["nicht", "nichts", "kein", "keine", "keinen", "nie", "ohne",
             "entfernen", "entferne", "raus"],
        es: ["no", "ya no", "nunca", "sin", "tampoco", "quita", "quitar"],
        pt: ["não", "nao", "já não", "ja nao", "nunca", "sem", "nem",
             "tira", "tirar"])

    /// 筛选维「一张卡都没归」（`emptyAccountMarkers`）。
    /// ⚠️ ⛔ 裸的 `sans` / `ohne` / `sin` / `sem` 一个不收（通用介词）—— 收**词组**。
    static let eEmptyAccount = LexiconBlock(
        fr: ["sans carte", "sans nom de carte", "aucune carte"],
        de: ["ohne karte", "ohne kartenname", "keiner karte"],
        es: ["sin tarjeta", "sin nombre de tarjeta", "ninguna tarjeta"],
        pt: ["sem cartão", "sem nome de cartão", "nenhum cartão"])

    /// 「归到这张卡」的落地标记（`accountTargetMarkers`）。
    /// ⚠️ 它按 `precededByMarker`（头部以它结尾）判 ⇒ 与 `eTargetMarkers` 同族，
    /// 但**这里不收单词介词**：那一张服务分类，这一张要能把「归到 X」判成改账户，
    /// 收短词会让任何一个前面挨着 `en` 的卡名都变成落地卡。
    static let eAccountTarget = LexiconBlock(
        // ⚠️ **介词形态是必需品**（本机实跑：「mets les dépenses sans carte **sur la**
        //    Gym card」里，卡名紧挨着的是 `sur la` 而不是任何一个动词）——
        //    这张表按 `precededByMarker`（头部以它结尾）判，短词在这里安全，
        //    且落地卡还要在**活名单**里，值域已经锁死一次。
        fr: ["déplace vers", "mettre sur", "fusionne dans", "renomme en", "sur la", "sur le"],
        de: ["verschiebe auf", "auf die karte", "zusammenführen mit", "umbenennen in",
             "auf die", "auf der"],
        es: ["mueve a", "pon en la tarjeta", "fusiona con", "renombra a", "a la", "al"],
        pt: ["move para", "põe no cartão", "funde com", "renomeia para", "para o", "para a"])

    /// 账本单位词（它们从来不是店名）。
    static let eLedgerNouns = LexiconBlock(
        fr: ["dépense", "dépenses", "depense", "depenses", "écriture", "transaction"],
        de: ["buchung", "buchungen", "eintrag", "einträge", "eintraege"],
        es: ["movimiento", "movimientos", "apunte", "apuntes"],
        pt: ["lançamento", "lançamentos", "lancamento", "transação", "transações"])

    // MARK: 7c. 波 4 的**七**张单笔表（2026-09-02 · B4-02…B4-06）
    //
    // ⚠️ 是**七**张（`eSingularEntry` / `eBatchScope` / `eRepayment` / `eClaimShortfall` /
    //    `eWarranty` / `eWarrantyLoose` / `eAmountCorrection`）——⛔ 别照旧数「六」去数，
    //    最容易被当成 `eWarranty` 一部分而漏掉的正是 `eWarrantyLoose`。
    //    `blockCount` 那段碑上的 `175 → 183`（+8 = 一条能力 + 七张表）也只有按七张才对得上。
    //
    // ⚠️⚠️ **头两张表失败方向相反，收词标准也相反 —— ⛔ 别按同一把尺子读**：
    //  · `eSingularEntry`（单数指示语）**少命中**才危险（一句单笔话掉回批量那条路，
    //    「把刚才星巴克那笔删掉」会删掉 12 笔）⇒ 词组可以给得全一点；
    //  · `eBatchScope`（复数哨兵）**多命中**才危险（同一件事）⇒ 必须窄。
    //  整段裁定在 `EntryEditRules.singularMarkers` / `batchMarkers` 的碑上。

    /// 单数指示语（`EntryEditRules.singularMarkers`）。
    ///
    /// ⚠️⚠️ **整条收词组，⛔ 一个裸的指示词都不收**：`cette` / `diese` / `ese` / `essa`
    /// 是这四门语言里最常见的指示词，裸收等于把「改」动词整族判成单笔 ——
    /// 而判错的落点是一次**误拒**（命中数 ≠ 1）+ 一条本来该走批量的路走不通。
    /// ⇒ 每一条都是「指示词 + 账本单位词」，长度天然 ≥4（拉丁短词纪律）。
    static let eSingularEntry = LexiconBlock(
        fr: ["cette dépense", "cette depense", "cette écriture", "cette ecriture",
             "cette transaction", "la dernière dépense", "la derniere depense",
             // ⚠️ 这一格原来躺着一条 `"ce lançamento"`（法语指示词 + **葡语**名词）——
             //    结构上永不命中的死词，2026-09-02 收账批换成真的法语说法。
             "celle que je viens", "ce paiement"],
        de: ["diese buchung", "diese ausgabe", "dieser eintrag", "diesen eintrag",
             "die letzte buchung", "der letzte eintrag", "den letzten eintrag"],
        es: ["ese gasto", "este gasto", "esa transacción", "esa transaccion",
             "ese apunte", "este apunte", "el último gasto", "el ultimo gasto"],
        pt: ["essa despesa", "esta despesa", "esse lançamento", "esse lancamento",
             "este lançamento", "o último lançamento", "o ultimo lancamento"])

    /// 复数 / 全量哨兵（`EntryEditRules.batchMarkers`）。
    ///
    /// ⚠️ **窄**（整段理由在 `EntryEditRules.batchMarkers` 的碑上）：整条是
    /// 「全量词 + 限定词」的词组，⛔ 裸的 `tous` / `alle` / `todos` 一个不收 ——
    /// 它们在这四门语言里都能修饰任何名词，而多命中一次的代价是删掉一整批账。
    /// ⚠️ 与 `eScopeMarkers`（那张按 `hasSuffix` 判的短词表）**刻意不共用**：
    /// 那一张判的是「商户名紧挨着的那一段」，这一张是**子串**匹配。
    static let eBatchScope = LexiconBlock(
        fr: ["toutes mes", "tous mes", "toutes les", "tous les", "chacune de"],
        de: ["alle meine", "alle ausgaben", "alle buchungen", "jede buchung",
             "sämtliche", "saemtliche"],
        es: ["todos mis", "todas mis", "todos los", "todas las", "cada gasto"],
        pt: ["todos os", "todas as", "todos meus", "todas minhas", "cada despesa"])

    /// 门 A：断言**钱过手了**的说法（`EntryEditRules.repaymentMarkers`，B4-06）。
    ///
    /// ⚠️⚠️ **每一条都带着完成体或方向**（`remboursé` / `zurückgezahlt` / `devuelto` /
    /// `devolveu`）：⛔ 裸的 `payer` / `zahlen` / `pagar` 一个都不收 ——
    /// 那是**记一笔**的动词，收进来会把「pagué 30 en Starbucks」判成一次还款。
    /// ⛔ 「结清 / réglé / erledigt / saldado」**刻意不在这里**：那是门 B 的动作名，
    /// 整段理由在 `EntryEditRules.repaymentMarkers` 的碑上。
    /// ⚠️ 同 `eClaimShortfall`：每一族都带省略号形态（数字把词组劈成两半）。
    /// ⛔ 德语那一族的 `zurückgezahlt` 是**裸词**且这是有意的：它在德语里只可能是
    /// 「把钱还了」，而 `hat mir … zurückgezahlt` 中间必然夹着金额与冠词。
    static let eRepayment = LexiconBlock(
        fr: ["m'a remboursé", "m'a rembourse", "il m'a rendu", "elle m'a rendu",
             "remboursé l'argent", "rembourse l'argent", "j'ai été remboursé",
             "m'a remboursé.*", "m'a rendu.*"],
        de: ["hat mir zurückgezahlt", "hat mir zurueckgezahlt", "geld zurückbekommen",
             "geld zurueckbekommen", "hat es zurückgezahlt", "zurückgezahlt",
             "zurueckgezahlt", "hat mir.*zurückgezahlt", "hat mir.*zurueckgezahlt"],
        es: ["me ha devuelto", "me devolvió", "me devolvio", "devolvió el dinero",
             "devolvio el dinero", "ya me pagó", "ya me pago",
             "me ha devuelto.*", "me devolvió.*"],
        pt: ["devolveu-me", "me devolveu", "devolveu o dinheiro", "já me pagou",
             "ja me pagou", "pagou-me de volta", "devolveu-me.*", "me devolveu.*"])

    /// 报销差额：「只报回来 30」（`EntryEditRules.claimShortfallMarkers`，B4-05）。
    ///
    /// ⚠️ **每一条都带着「只 / seulement / nur / solo / só」那个限定词** ——
    /// ⛔ 裸的「报回来了」不收：那是**全额**回款，而全额回款是门 B 同族
    /// （账本形状一个字节不变）。这一档收的恰恰是「回来的比垫出去的少」。
    /// ⚠️⚠️ **每一族都带着一条省略号形态**（`A.*B`，`LedgerEditRules.contains` 认它）：
    /// 用户说的那个数正好把词组劈成两半 ——「sie haben **nur 30 erstattet**」
    /// 「**solo** me han devuelto **30**」。裸子串匹配在这一层落空是常态不是例外
    /// （整段碑在 `EntryEditRules.actionPrior` 上）。
    /// ⚠️ 省略号的**头必须 ≥3 字符**：`nur` / `só` 这种两三字母的头单独用不安全，
    /// 所以它们只出现在**省略号的左半**、右半锁着一个具体的动词。
    static let eClaimShortfall = LexiconBlock(
        fr: ["seulement remboursé", "seulement rembourse", "remboursé que",
             "rembourse que", "juste remboursé",
             "seulement.*remboursé", "seulement.*rembourse"],
        de: ["nur erstattet", "nur zurückbekommen", "nur zurueckbekommen",
             "nur teilweise erstattet",
             "nur.*erstattet", "nur.*zurückbekommen", "nur.*zurueckbekommen"],
        es: ["solo me han devuelto", "solo me devolvieron", "sólo reembolsaron",
             "solo reembolsaron",
             "solo me.*devuelto", "solo me.*devolvieron", "solo.*reembolsaron"],
        pt: ["só me devolveram", "so me devolveram", "apenas devolveram",
             "só reembolsaram", "so reembolsaram",
             "só me.*devolveram", "so me.*devolveram", "apenas.*devolveram"])

    /// 保修：**带方向**的那一族（`EntryEditRules.warrantyMarkers`，B4-04）。
    ///
    /// ⚠️⚠️ **⛔ 裸的 `garantie` / `garantía` / `garantia` 不在这里** ——
    /// 它们只留在**域内表**（闸门）与 `warrantyMarkersLoose`（要真的读得出年限）里。
    /// 整段理由在 `EntryEditRules.warrantyMarkers` 上：动作先验里保修排在删除之前，
    /// 收了裸词会把「把那笔保修的账删掉」答成「保修到哪个月？」。
    static let eWarranty = LexiconBlock(
        fr: ["garantie jusqu", "sous garantie jusqu"],
        de: ["garantie bis", "gewährleistung bis", "gewaehrleistung bis"],
        es: ["garantía hasta", "garantia hasta", "en garantía hasta"],
        pt: ["garantia até", "garantia ate", "em garantia até"])

    /// 保修：**裸的功能名**（`EntryEditRules.warrantyMarkersLoose`，B4-04）。
    ///
    /// ⚠️ 它与上面那一族**分成两张表**：这一张只在「年限真的读得出来」时才算数
    /// （整段理由在 `EntryEditRules.warrantyMarkers` 上）。
    /// ⚠️⚠️ **它必须是一个 `LexiconBlock` 而不是四个摊在字面量里的词**（本文件头那条
    /// 纪律）：`garantie` 在 fr 与 de 里同形、`garantia` 在 pt 与 es 的无重音写法里同形 ——
    /// 摊回字面量之后「de 这一族到底有没有词」就变成一句没人能验证的话。
    static let eWarrantyLoose = LexiconBlock(
        fr: ["garantie"], de: ["garantie", "gewährleistung", "gewaehrleistung"],
        es: ["garantía", "garantia"], pt: ["garantia"])

    /// 更正头：「应该是 4.5」（`EntryEditRules.amountCorrectionHeads`，B4-03）。
    ///
    /// ⚠️⚠️ 这张表**只有紧跟着一个数时才算数**（`numberRightAfter` 那道闸）——
    /// ⛔ 别把它读成「句子里有『应该』就算」：「cette dépense devrait être en Courses」
    /// （那笔应该算餐饮）里也有它，而那是一次改分类。
    /// ⚠️⚠️ **⛔ 一个否定词都不收**（2026-09-02 本机实跑改的）：第一版收了
    /// `et non pas` / `und nicht` / `y no` / `em vez de` —— 而**否定词后面紧跟的
    /// 那个数是旧值**（「debería ser 4.5 **y no** 45」里的 45）。收了它们，
    /// 一句只说了否定的话（「ese gasto no es 45」）会把旧值当成新值写下去，
    /// 那是一次**改错一个金额**。⭐ 顺带：撤掉之后这张表天然满足
    /// 「子串匹配的表里四语标记归一化后 ≥4 字符」那条纪律（`y no` 只有 3）。
    static let eAmountCorrection = LexiconBlock(
        fr: ["devrait être", "devrait etre", "c'est en fait", "en réalité",
             "en realite", "corrige à", "corrige a", "mets-le à"],
        // ⚠️⚠️ **德语这一族必须是省略号形态**（2026-09-02 收账批实测改出来的）：
        //   `sollte … sein` 是可分框架，用户说的那个数**必然**坐在中间
        //   （「diese buchung sollte **4.5** sein」）—— 平写的 `"sollte sein"`
        //   在真实德语里几乎不可能命中，而 `Localization+Translations.swift`
        //   的德语 `.amountUnreadable` 拒绝卡逐字教用户说的就是那一句
        //   ⇒ App 教的话自己读不出来。⛔ 别改回平写、也⛔ 别加**裸的** `"sollte"`：
        //   `numberRightAfter` 的 tail 闸（数字之后必须还有 `sein`）就是这一族的安全网，
        //   裸头等于把它拆掉（「ich sollte 100 sparen」会被读成一次改额）。
        de: ["sollte.*sein", "sollten.*sein", "müsste.*sein", "muesste.*sein",
             "eigentlich", "in wirklichkeit", "ändere es auf",
             "aendere es auf"],
        es: ["debería ser", "deberia ser", "en realidad es", "cámbialo a", "cambialo a"],
        pt: ["deveria ser", "devia ser", "na verdade é", "na verdade e", "muda para"])

    // MARK: - 8. 一句话记账（`LedgerSentenceRules`）

    /// 拒绝档 · 未来日期。
    /// ⚠️⚠️ **德语⛔ 刻意不收裸的 `morgen`**：它同时是「明天」和「早上」，
    ///    而「heute Morgen Kaffee 3,50」是德语里最普通的一句记账话 ——
    ///    收了它 = 一句正常的账被拒。代价如实记：「morgen zahle ich 20」
    ///    会被记成**今天**而不是被拒（草稿卡上印着日期，改一下就好）。
    static let sRefusalFuture = LexiconBlock(
        fr: ["demain", "après-demain", "apres-demain", "la semaine prochaine",
             "le mois prochain", "l'année prochaine", "lundi prochain", "vendredi prochain"],
        de: ["übermorgen", "uebermorgen", "nächste woche", "naechste woche",
             "nächsten monat", "nächstes jahr", "nächsten montag", "nächsten freitag"],
        es: ["mañana", "manana", "pasado mañana", "la próxima semana", "la proxima semana",
             "el mes que viene", "el año que viene", "el lunes que viene"],
        pt: ["amanhã", "amanha", "depois de amanhã", "na próxima semana", "na proxima semana",
             "no próximo mês", "no próximo ano", "na próxima segunda"])

    /// 拒绝档 · 退款。
    static let sRefusalRefund = LexiconBlock(
        fr: ["remboursement", "remboursé", "rembourse", "rendu l'argent", "j'ai rendu"],
        de: ["rückerstattung", "rueckerstattung", "zurückerstattet", "geld zurück",
             "zurückgegeben"],
        es: ["devolución", "devolucion", "me devolvieron", "reembolsado", "he devuelto"],
        pt: ["devolução", "devolucao", "devolveram", "reembolsado", "devolvi"])

    /// 拒绝档 · 这是一条周期账。
    /// ⚠️ 西/葡⛔ 不收裸的 `anual`（`manual` 里夹着它）—— 收 `anualmente` / `cada año`。
    static let sRefusalRecurring = LexiconBlock(
        fr: ["chaque mois", "tous les mois", "chaque semaine", "chaque année",
             "abonnement mensuel", "loyer mensuel"],
        de: ["jeden monat", "monatlich", "jede woche", "wöchentlich", "woechentlich",
             "jährlich", "jaehrlich"],
        es: ["cada mes", "todos los meses", "mensual", "cada semana", "semanalmente",
             "anualmente", "cada año"],
        pt: ["todos os meses", "mensal", "cada semana", "semanalmente",
             "anualmente", "cada ano"])

    /// 记账动作词（商户闸门第 ⑤ 条：候选里夹着它就不是店名）。
    static let sLogActionWords = LexiconBlock(
        fr: ["j'ai dépensé", "jai depense", "dépensé", "payé", "acheté", "j'ai payé",
             "j'ai acheté"],
        de: ["ausgegeben", "bezahlt", "gekauft", "erfasst"],
        es: ["gasté", "gaste", "pagué", "pague", "compré", "he gastado"],
        pt: ["gastei", "paguei", "comprei", "apontei"])

    /// 档位（记账链路，**代码侧词表**）—— 拉丁整词档。
    static let sKindReimbursableWords = LexiconBlock(
        fr: ["avancé", "avance"], de: ["ausgelegt", "vorgestreckt"],
        es: ["adelanté", "adelante"], pt: ["adiantei"])
    static let sKindReimbursablePhrases = LexiconBlock(
        fr: ["note de frais", "notes de frais", "à rembourser"],
        de: ["auf spesen", "als auslage", "spesen abrechnen"],
        es: ["a reembolsar", "gastos de empresa"],
        pt: ["a reembolsar", "despesas da empresa"])
    static let sKindTopUpWords = LexiconBlock(
        fr: ["rechargé", "recharge"], de: ["aufgeladen", "aufladung"],
        es: ["recargué", "recarga"], pt: ["carreguei", "carregamento"])
    static let sKindTopUpPhrases = LexiconBlock(
        fr: ["carte prépayée", "carte cadeau"], de: ["guthabenkarte", "geschenkkarte"],
        es: ["tarjeta prepago", "tarjeta regalo"], pt: ["cartão pré-pago", "cartão presente"])
    static let sKindSavingsWords = LexiconBlock(
        fr: ["épargné", "epargne"], de: ["zurückgelegt", "zurueckgelegt"],
        es: ["aparté", "ahorré"], pt: ["poupei"])
    static let sKindSavingsPhrases = LexiconBlock(
        fr: ["mis de côté", "mis de cote"], de: ["beiseite gelegt", "aufs sparziel"],
        es: ["puesto aparte", "al ahorro"], pt: ["posto de lado", "pus de lado"])
    static let sKindLoanWords = LexiconBlock(
        fr: ["prêté", "prete"], de: ["geliehen", "verliehen"],
        es: ["presté", "preste"], pt: ["emprestei"])
    static let sKindLoanPhrases = LexiconBlock(
        fr: ["prêté à", "avancé à"], de: ["geliehen an", "verliehen an"],
        es: ["presté a", "le presté"], pt: ["emprestei a", "emprestei ao"])

    // MARK: 8c. 波 3 的三张草稿表（2026-09-02 · B3-01 / B3-02 / B3-03）

    /// **备注的头**（`LedgerSentenceRules.noteHeads`）。它后面必须紧跟一个分隔符，
    /// 分隔符之后到句末就是备注本身。
    ///
    /// ⚠️⚠️ **这里只放「头」，⛔ 不放带标点的整块**（2026-09-02 实跑改的，
    /// 整段成因写在 `LedgerSentenceRules.noteHeads` 上）：`merge` 按**归一化**去重，
    /// 而法语的 `note :` 与英文的 `note:` 归一化后逐字节相同 ⇒ 会被去掉一条，
    /// 于是法语那种写法在原文里一个字都切不出来。
    /// ⚠️ 裸头之所以安全，是因为**两道闸一起在**：拉丁头要过左词边界
    /// （`denote` 挡在这里）+ 后面必须紧跟分隔符（`notebook` / `notado` 挡在这里）。
    /// ⚠️ 法语 ⛔ 不收裸的 `note`：它在法语里同时是「分数」（`j'ai eu une bonne note`），
    /// 而 `remarque` 才是这个 App 法语界面上那一格的名字。
    static let sNoteMarkers = LexiconBlock(
        fr: ["remarque", "commentaire libre"],
        de: ["notiz", "anmerkung"],
        es: ["nota", "observación", "observacion"],
        pt: ["nota", "observação", "observacao"])

    /// **共享 / AA 标**（`LedgerSentenceRules.splitMarkers`）。
    /// ⚠️ ⛔ 德语裸的 `geteilt` 不收（`mitgeteilt` 夹着它）；⛔ 法语裸的 `partagé` 不收
    /// （`partagé sur Instagram` 是一句与账本无关的话）—— 两边都收**词组**。
    static let sSplitMarkers = LexiconBlock(
        fr: ["on partage", "partagé à deux", "chacun sa part", "moitié moitié"],
        de: ["wir teilen", "halbe halbe", "geteilte rechnung", "zusammen geteilt"],
        es: ["a medias", "lo dividimos", "pagamos a medias", "mitad y mitad"],
        pt: ["dividimos", "meio a meio", "rachamos a conta", "pagamos a meias"])

    /// **税务标**（`LedgerSentenceRules.taxMarkers`）。
    /// ⚠️ ⛔ 裸的 `impôt` / `steuer` / `imposto` 不收：它们同时是「税这件事」本身
    /// （「这个月交了 200 税」是一句普通记账），收词标准第二关不成立 ⇒ 收**词组**。
    /// ⚠️ pt 的 `para os impostos` 与 `eActionSetTaxTag.pt` 那一条**同一个理由**：
    ///    屏幕上那颗开关的葡语标签逐字就是「Para os impostos」，判据词必须逐字盖住它
    ///    （会红的读者：`WaveThreeCoverageTests.taxMarkersCoverOnScreenLabels`）。
    static let sTaxMarkers = LexiconBlock(
        fr: ["pour les impôts", "pour les impots", "déductible des impôts", "frais déductible"],
        de: ["für die steuer", "fuer die steuer", "steuerlich absetzbar", "steuerlich relevant"],
        es: ["para impuestos", "para la declaración", "deducible de impuestos"],
        pt: ["para impostos", "para os impostos", "para a declaração",
             "dedutível de impostos"])

    // MARK: 8b. 相对日期
    //
    // ⚠️⚠️ **英文星期的三字母缩写不收**那条纪律在四语上照旧成立（碑在 `weekdayWords`）：
    //    这里收的全是**全名**，而 `dayPrior` 对拉丁候选要求 `occursAsWord` 词边界。
    // ⚠️⚠️ **葡语⛔ 只收 `-feira` 的完整写法**：裸的 `segunda` / `terça` / `quinta`
    //    同时是「第二」「第三次」「农庄」，而认错星期 = **把一笔账记到几天前**
    //    （本仓最不该有的失败形态，碑在 `LedgerSentenceRules` §4.2）。
    //    代价如实记：巴西/葡萄牙用户常写裸的 `segunda`，那一档落到「今天」+
    //    草稿卡上明写「你没说日期」。

    static let sWeekdayMonday = LexiconBlock(
        fr: ["lundi"], de: ["montag"], es: ["lunes"], pt: ["segunda-feira"])
    static let sWeekdayTuesday = LexiconBlock(
        fr: ["mardi"], de: ["dienstag"], es: ["martes"], pt: ["terça-feira", "terca-feira"])
    static let sWeekdayWednesday = LexiconBlock(
        fr: ["mercredi"], de: ["mittwoch"], es: ["miércoles", "miercoles"],
        pt: ["quarta-feira"])
    static let sWeekdayThursday = LexiconBlock(
        fr: ["jeudi"], de: ["donnerstag"], es: ["jueves"], pt: ["quinta-feira"])
    static let sWeekdayFriday = LexiconBlock(
        fr: ["vendredi"], de: ["freitag"], es: ["viernes"], pt: ["sexta-feira"])
    static let sWeekdaySaturday = LexiconBlock(
        fr: ["samedi"], de: ["samstag"], es: ["sábado", "sabado"], pt: ["sábado", "sabado"])
    static let sWeekdaySunday = LexiconBlock(
        fr: ["dimanche"], de: ["sonntag"], es: ["domingo"], pt: ["domingo"])

    /// 「上」那一族的**前缀**。
    ///
    /// ⚠️⚠️ **只有德语补得上，另外三门语言的「上」是后缀** ——
    ///    法语说 `lundi dernier`、西语说 `el lunes pasado`、葡语说 `na segunda passada`，
    ///    而 `dayPrior` 判的是「星期词**前面**那一段」。
    /// ⇒ 那三门语言的「上周五」会落到 `.recentWeekday`（最近的那个周五，含今天）
    ///    而不是 `.lastWeekday`（严格早于今天）。**两者只在「今天正好是周五」那一天不同**，
    ///    落点是草稿卡上印着一个日期、点一下就改。⛔ 不为此把 `dayPrior` 改成双向扫描：
    ///    那要动的是全 App 唯一一份日期判据，代价与收益不成比例（记在 §7）。
    static let sLastWeekPrefixes = LexiconBlock(
        fr: ["la semaine dernière", "la semaine derniere"],
        de: ["letzten", "letzte", "vergangenen"],
        es: ["la semana pasada"],
        pt: ["a semana passada"])

    /// 固定档 · 今天。
    static let sDayToday = LexiconBlock(
        fr: ["aujourd'hui", "aujourdhui", "ce soir"],
        de: ["heute", "heute abend"],
        es: ["hoy", "esta noche"],
        pt: ["hoje", "esta noite"])

    /// 固定档 · 昨天。
    ///
    /// ⚠️⚠️ **法语的 `hier` 与德语的 `hier`（=「这里」）同形，这是本轮唯一一个
    ///    跨语言同形冲突，写下来免得下一轮当成 bug**：一句德语「hier 20 bezahlt」
    ///    会被记成**昨天**。收下它的理由是不对称的代价 —— `hier` 是法语「昨天」
    ///    唯一常用的写法（不收 = 法语用户永远记不了昨天的账），而德语在一句记账话里
    ///    写 `hier` 是边缘用法（德语说 `hier` 通常是「在这儿」，而记账句不需要它）。
    ///    ⭐ 真要根治只有一条路：**按 App 语言分表**（`dayPrior` 收一个语言参数）——
    ///    那是一次全 App 唯一日期判据的改动，记在 §7 等一个真实用户反馈。
    static let sDayYesterday = LexiconBlock(
        fr: ["hier", "hier soir", "hier midi"],
        de: ["gestern", "gestern abend"],
        es: ["ayer", "anoche"],
        pt: ["ontem", "ontem à noite"])

    /// 固定档 · 前天。
    static let sDayBeforeYesterday = LexiconBlock(
        fr: ["avant-hier", "avant hier"],
        de: ["vorgestern"],
        es: ["anteayer", "antes de ayer"],
        pt: ["anteontem", "antes de ontem"])

    /// 四语星期词 → `Calendar` 的 weekday（1 = 周日 … 7 = 周六）。
    /// ⚠️ 顺序 = 周一…周日，与上面七个块一一对应；⛔ 别改成拼接（同 `weekdayWords` 的碑）。
    static let weekdayPairs: [(word: String, weekday: Int)] =
        sWeekdayMonday.all.map { ($0, 2) }
        + sWeekdayTuesday.all.map { ($0, 3) }
        + sWeekdayWednesday.all.map { ($0, 4) }
        + sWeekdayThursday.all.map { ($0, 5) }
        + sWeekdayFriday.all.map { ($0, 6) }
        + sWeekdaySaturday.all.map { ($0, 7) }
        + sWeekdaySunday.all.map { ($0, 1) }

    /// 「N 天前」的四语写法。⚠️ 与中英那两条**形状相反**：数字在词组**中间**
    /// （`il y a 3 jours` / `vor 3 Tagen`），所以每一条都要自己一个正则。
    /// ⛔ 别合并成一个大正则：那种正则半年后没人读得懂它到底认不认得哪一种写法。
    static let daysAgoPatterns: [String] = [
        #"il\s*y\s*a\s*(\d{1,3})\s*jours?"#,          // fr
        #"vor\s*(\d{1,3})\s*tagen?"#,                  // de
        #"hace\s*(\d{1,3})\s*d[ií]as?"#,               // es
        #"h[áa]\s*(\d{1,3})\s*dias?"#,                 // pt
    ]

    /// 数字**后面**紧跟着它就不是钱的字（量词）。
    /// ⭐ `shortMarkerBlocks` 之一：判据是 `LedgerSentenceRules.quantifierHit`（候选之后那一段
    /// 的前缀 + **拉丁词边界**，§7-62 起 —— 只有 ASCII 字母破边界，所以 `mal` 不会吃掉
    /// `Malmö`、`mois` 不会吃掉 `moisson`）。
    /// ⚠️ 英文半边**不在这里** —— 它和中文一起住在 `nonMoneySuffixes` 的 base 里
    /// （这个块只有 fr/de/es/pt 四个字段）。四语只收 base 里没有的形态；
    /// 与英文拼写相同的词（如 pt/es 的 `horas` vs en 的 `hours`）各收各的，
    /// 但**逐字相同**的词（de 的 `tickets`）⛔ 别重复收 —— 合成表是六语共用的。
    static let sNonMoneySuffixes = LexiconBlock(
        fr: ["jours", "fois", "personnes", "verres",
             "nuits", "nuit", "semaines", "semaine", "mois", "heures", "heure"],
        de: ["tage", "tagen", "mal", "personen", "stück",
             "nächte", "nächten", "wochen", "woche", "monate", "monaten", "stunden", "stunde"],
        es: ["días", "dias", "veces", "personas", "vasos",
             "noches", "noche", "semanas", "semana", "meses", "mes", "horas", "hora"],
        pt: ["dias", "vezes", "pessoas", "copos",
             "noites", "noite", "semanas", "semana", "meses", "horas", "hora"])

    // ⭐ 「3 coffees 9.60」件数启发式守卫的四语「每人 / 每个」说法（读者 `LedgerSentenceRules.mentionsUnitPrice`，经合成表
    //    `LedgerSentenceRules.perPersonMarkers`，按整词认）。
    //    ⚠️ 2026-10-15 第七稿（N-A9，只做减法）：第三至六稿这里还有只为五语「同伴人数 + 每人单价 ⇒ 记每人那一份」豁免服务的
    //    同伴名词 / 同伴介词两张词块与阴性说法 / 阴性同伴两张名单（读者 `isLatinHeadcount`）；豁免整体移除，它们随之删掉（`blockCount` 见下）。
    /// 「每人」的说法（单价落在人头上）。⛔ 德语裸 `je` 不收（两个字母，「je nachdem」里也有它）—— 收 `jeweils` / `pro Person`。
    /// ⭐ B097 ⑦ 第二稿（2026-10-19）起多一个读者：**贴在价钱后面**时（「50 € chacun」「3 € jeweils」「25 € por persona」）是 A 档单价记号，
    ///    句里只有这一个数也问（`LedgerSentenceRules.quotesEachAfterPrice`）；不贴着价钱时照旧只在有件数证据时问（碑在 `LedgerSentenceRules.quotesUnitPrice`）。
    /// ⭐ v30（2026-10-31，U-5 reversed, main session 2026-10-31）：「per + 人」按族补齐 —— 每位客人 / 每位成人 / 每个孩子 / 每位参加者
    ///    （「dîner 30 € par invité」「Zoo 15 € pro Kind」「cena 30 € por invitado」「museu 12 € por criança」原来照旧记那个数）。
    ///    用户决定「记每人那一份」先请求确认金额、不猜总价或个人份额；英文那一半在 `LedgerSentenceRules.perPersonMarkers` 的基表。
    static let sPerPersonMarkers = LexiconBlock(
        fr: ["chacun", "chacune", "par personne", "par tête", "par tete",
             "par invité", "par invitée", "par invite", "par adulte", "par enfant", "par convive", "par participant"],
        de: ["jeweils", "pro person", "pro kopf", "je person",
             "je kopf", "pro gast", "je gast", "pro erwachsenen", "pro erwachsenem", "pro kind", "je kind", "pro nase",
             "pro teilnehmer", "je teilnehmer"],
        es: ["cada uno", "cada una", "por persona", "por cabeza",
             "por invitado", "por invitada", "por adulto", "por niño", "por nino", "por comensal", "por participante"],
        pt: ["cada um", "cada uma", "por pessoa", "por cabeça", "por cabeca",
             "por convidado", "por convidada", "por adulto", "por criança", "por crianca", "por participante"])
    /// ⚠️ **第七稿起休眠，B097 ⑦（2026-10-19）接回一个只会更保守的读者**（`LedgerSentenceRules.hasUnitCountEvidence`，碑在 `LedgerSentenceRules.latinItemCountMeasures`）。数**东西**的量词 —— 件数被它吃掉，
    ///    那个数⛔ 不是金额候选（读者 `LedgerSentenceRules.hasLatinItemCount`；第四至六稿用来挡五语人数豁免，按主会话决定原样保留）。
    ///    ⚠️ 每个词都**逐字取自** `sNonMoneySuffixes` 同一门语言的格子，⛔ 别在这里另收新词 —— 要收先进 `sNonMoneySuffixes`（子集关系有读者钉着）。
    ///    第五稿起时间 / 次数量词同收（nuits / Nächte / noches / noites / fois / mal / veces / vezes …）；⛔ 人数（personnes / Personen /
    ///    personas / pessoas）不收。
    static let sItemCountMeasures = LexiconBlock(
        fr: ["verres", "jours", "fois", "nuits", "nuit", "semaines", "semaine", "mois", "heures", "heure"],
        de: ["stück", "tage", "tagen", "mal", "nächte", "nächten", "wochen", "woche", "monate", "monaten", "stunden", "stunde"],
        es: ["vasos", "días", "dias", "veces", "noches", "noche", "semanas", "semana", "meses", "mes", "horas", "hora"],
        pt: ["copos", "dias", "vezes", "noites", "noite", "semanas", "semana", "meses", "horas", "hora"])
    /// ⚠️ **读者同上（B097 ⑦ 接回）**：写成字的基数词 —— 2…20、整十（法语连 septante / huitante / octante / nonante）、西语 21…29 的单词写法、
    ///    百 / 千 / 一打 / 十来个那一档、说不准几个的数量词（读者 `LedgerSentenceRules.hasLatinItemCount`，经合成表 `latinCountNumberWords`）。
    ///    金额候选从来不读它们（只读数码与钱单位前的英文数词）。
    ///    ⚠️ 按**整词相等**比（进 `shortMarkerBlocks`，理由写在那张名单上）；⛔ 不收「一 / 一个」那一档（un / une / ein / eine / uno / una / um / uma
    ///    也是冠词）、⛔ 不收西葡 par（un par de —— 它是法语「par personne」的一半）、⛔ 不收不定冠词复数 unos / unas / uns / umas（几乎每句都有）、
    ///    ⛔ 西语 once（十一）不进表（英文「once a month」太常见；`hasLatinItemCount` 只在它后面紧跟复数样的词时算）。
    ///    多词写法（vingt et une / treinta y dos / trinta e duas）每一截都在表里；连字符写法（vingt-deux / soixante-dix）按「-」切开再比。
    ///    撞词（葡语「dos」= de + os、法语「seize」与英文动词同形）照收 —— 方向只会更保守（判多 = 多问一句）。
    static let sCountNumberWords = LexiconBlock(
        fr: ["deux", "trois", "quatre", "cinq", "six", "sept", "huit", "neuf", "dix", "onze", "douze", "treize", "quatorze",
             "quinze", "seize", "dix-sept", "dix-huit", "dix-neuf", "vingt",
             "trente", "quarante", "cinquante", "soixante", "septante", "huitante", "octante", "nonante",
             "cent", "cents", "mille", "douzaine", "douzaines", "dizaine", "dizaines", "vingtaine", "vingtaines",
             "centaine", "centaines", "quelques", "plusieurs"],
        de: ["zwei", "drei", "vier", "fünf", "fuenf", "sechs", "sieben", "acht", "neun", "zehn", "elf", "zwölf", "zwoelf",
             "dreizehn", "vierzehn", "fünfzehn", "fuenfzehn", "sechzehn", "siebzehn", "achtzehn", "neunzehn", "zwanzig",
             "dreißig", "dreissig", "vierzig", "fünfzig", "fuenfzig", "sechzig", "siebzig", "achtzig", "neunzig",
             "dutzend", "dutzende", "paar", "einige", "einigen", "mehrere", "mehreren"],
        es: ["dos", "tres", "cuatro", "cinco", "seis", "siete", "ocho", "nueve", "diez", "doce", "trece", "catorce", "quince",
             "dieciséis", "dieciseis", "diecisiete", "dieciocho", "diecinueve", "veinte",
             "veintiuno", "veintiún", "veintiun", "veintiuna", "veintidós", "veintidos", "veintitrés", "veintitres",
             "veinticuatro", "veinticinco", "veintiséis", "veintiseis", "veintisiete", "veintiocho", "veintinueve",
             "treinta", "cuarenta", "cincuenta", "sesenta", "setenta", "ochenta", "noventa",
             "cien", "ciento", "cientos", "doscientos", "doscientas", "trescientos", "trescientas", "cuatrocientos",
             "cuatrocientas", "quinientos", "quinientas", "seiscientos", "seiscientas", "setecientos", "setecientas",
             "ochocientos", "ochocientas", "novecientos", "novecientas", "mil",
             "docena", "docenas", "decena", "decenas", "varios", "varias", "algunos", "algunas"],
        pt: ["dois", "duas", "três", "tres", "quatro", "cinco", "seis", "sete", "oito", "nove", "dez", "onze", "doze", "treze",
             "catorze", "quatorze", "quinze", "dezesseis", "dezasseis", "dezessete", "dezassete", "dezoito", "dezenove",
             "dezanove", "vinte",
             "trinta", "quarenta", "cinquenta", "sessenta", "setenta", "oitenta", "noventa",
             "cem", "cento", "duzentos", "duzentas", "trezentos", "trezentas", "quatrocentos", "quatrocentas",
             "quinhentos", "quinhentas", "seiscentos", "seiscentas", "setecentos", "setecentas", "oitocentos", "oitocentas",
             "novecentos", "novecentas", "mil",
             "dúzia", "dúzias", "duzia", "duzias", "dezena", "dezenas", "vários", "várias", "varios", "varias",
             "alguns", "algumas"])

    /// ⚠️ **读者同上（B097 ⑦ 接回）**：**德语连写的复合数**按词形认（读者 `LedgerSentenceRules.isCountNumberWord`，拿去比句子里的每一个整词，已 lowercase）——
    ///    21…99（个位 + und + 整十）与带 hundert / tausend 的那一串是能产的，⛔ 列不完，所以按词形。
    /// ⚠️ 只有德语一门要它：法语多词 / 连字符写法（vingt et un / vingt-deux / deux cents）、西葡多词写法（treinta y dos / trinta e duas）
    ///    的每一截都在 `sCountNumberWords` 里；英文 hundred / thousand 在 `LedgerSentenceRules.latinCountNumberWords` 的基表里。
    /// ⚠️ 词形撞上人名（Hundertwasser）也算 —— B097 ⑦ 接回时按读者看过方向：只会多问一句。
    static let countNumberCompoundPatterns: [String] = [
        #"^(?:ein|zwei|drei|vier|fünf|fuenf|sechs|sieben|acht|neun)und(?:zwanzig|dreißig|dreissig|vierzig|fünfzig|fuenfzig|sechzig|siebzig|achtzig|neunzig)$"#,
        #"^(?:ein|zwei|drei|vier|fünf|fuenf|sechs|sieben|acht|neun)?(?:hundert|tausend)"#,
    ]

    // ⭐ B097 ③（2026-10-19 assistant-1）：**查询那一格的口语类目先验**四语半边（读者 `LedgerQueryRules.activityCategoryPrior`，判据与碑在
    //    `LedgerQueryRules.activityCategorySlots`）。拉丁词按 `LedgerSentenceRules.occursAsWord` 整词认（⛔ 不按子串：bus ⊄ business），
    //    所以 bus / zug 这类三字母词收得起（进 `shortMarkerBlocks`）。同一个词出现在两门语言里（taxi / bus / metro）⇒ 记成跨语言，
    //    账本里同一槽位有两个名字时⛔ 不靠它挑（碑 ④）。⛔ 只收**不横跨**的活动词（「manger / essen / comer」这类可以是超市采购的⛔ 不收）。
    static let qActivityDining = LexiconBlock(
        fr: ["manger dehors", "resto", "restos", "restaurant"],
        de: ["essen gehen", "auswärts essen", "auswaerts essen", "lieferdienst"],
        es: ["comer fuera", "cenar fuera", "restaurante"],
        pt: ["comer fora", "jantar fora", "restaurante"])
    static let qActivityTransport = LexiconBlock(
        fr: ["taxi", "taxis", "métro", "metro", "bus", "train", "trains", "transports en commun"],
        de: ["taxi", "taxis", "bus", "bahn", "u-bahn", "s-bahn", "zug", "züge", "öffis"],
        es: ["taxi", "taxis", "metro", "autobús", "autobus", "bus", "tren", "trenes"],
        pt: ["táxi", "taxi", "táxis", "taxis", "metro", "metrô", "autocarro", "ônibus", "onibus", "comboio", "trem"])
    /// 排除说法（「sauf les taxis」「außer Taxi」「excepto el taxi」「exceto o táxi」「hors livraisons」「sin contar la comida a domicilio」）——
    /// ⭐ 审查修补（同日）：句里**任何位置**有它 ⇒ 整格不填（第二稿只看活动词前面的窗口：「restos hors livraisons」「eating out excluding
    /// takeaways」排除词在活动词后面，被答成了那一桶本身）。按 `LedgerSentenceRules.occursAsWord` 整词认（进 `shortMarkerBlocks`：sin / sem 三个字母）。
    /// ⭐ 审查修补第二遍（带模型量出来的，同日）：补后置的说法（exceptées / exclus / non inclus · nicht eingerechnet / ausgeschlossen ·
    /// no incluidos / excluidos · não incluídos / excluídos / à parte）—— 英文同族「takeaways not included」第三稿被答成 Dining。
    static let qActivityExclusions = LexiconBlock(
        fr: ["sauf", "hors", "à part", "sans compter", "excepté", "sans", "en dehors de", "à l'exception de", "non compris", "pas compris",
             "exceptés", "exceptées", "exclus", "exclues", "non inclus", "non incluses", "pas inclus"],
        de: ["außer", "ausser", "ohne", "abgesehen von", "ausgenommen", "nicht mitgerechnet", "abzüglich", "exklusive",
             "nicht eingerechnet", "nicht inbegriffen", "ausgeschlossen"],
        es: ["excepto", "salvo", "menos", "sin contar", "sin", "aparte de", "quitando", "exceptuando", "excluyendo", "sin incluir",
             "no incluidos", "no incluidas", "excluidos", "excluidas"],
        pt: ["exceto", "menos", "sem contar", "tirando", "sem", "à exceção de", "excluindo", "sem incluir", "fora o", "fora a", "fora os", "fora as",
             "não incluídos", "não incluídas", "excluídos", "excluídas", "à parte"])

    /// ⭐ B097 ②（审查修补，2026-10-19 assistant-1）：**写成字的数 / 相对说法的时段**四语半边（读者 `LedgerQueryRules.spelledRelativePeriodShape`，
    /// 中英两半与判据的碑在 `LedgerQueryRules.spelledRelativePeriodPatterns`）。跑在 `LedgerSentenceRules.spacedNormalize` 之后，大小写不敏感。
    /// 病例（审查 harness 直接调 `mentionsUnsupportedPeriod`）：「il y a trois semaines」「vor drei Wochen」「hace tres semanas」「há três semanas」
    /// 「der letzten zehn Tage」「los últimos diez días」第二稿判 false ⇒ 改动词批量卡静默落本期（查询那边同一张表，同样答本期）。
    /// 两张：`count` = 「N 天 / 周 / 月以前」「最近 N 天」与带介词的月份名 —— 每一处命中再过一道「是不是词表读得出的时段」（「il y a deux mois」
    /// 「hace dos meses」「há dois meses」是 `monthBeforeLast`，⛔ 不许拒）；`part` = 「月初 / 月底 / 上半月」这种**一段时间里的一截**
    /// （「début du mois dernier」里的「mois dernier」读得出，可那一截读不出 ⇒ ⛔ 不过那道检查）。
    /// ⚠️ 月份名只在介词 / 日号旁边才算（「en mars」「im Mai」「de julio」「em março」）—— 裸「mars / mai」在英文句子里是别的东西（Mars bar）。
    /// ⭐ 审查修补第二遍（同日）：补**单数**（「il y a un mois / une semaine」「vor einem Monat / einer Woche」「hace un mes / una semana」
    ///    「há um mês / uma semana」—— 第一遍只收了 ≥ 2 的数词与复数单位）与「N + 单位 + en arrière / zurück / atrás」（「zwei Monate zurück」
    ///    「dos meses atrás」）。照旧每处命中过「读得出吗」。
    static let qUnsupportedPeriodCountShapes: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"\bil y a\s+(?:\d{1,3}|une?|deux|trois|quatre|cinq|six|sept|huit|neuf|dix|onze|douze|quinze|vingt|trente|quelques|plusieurs)\s+(?:jours?|semaines?|mois|ans?|années?|annees?)\b|\b(?:\d{1,3}|une?|deux|trois|quatre|cinq|six|sept|huit|neuf|dix|onze|douze|quinze|vingt|trente|quelques)\s+(?:jours?|semaines?|mois|ans?|années?|annees?)\s+(?:en arrière|en arriere|plus tôt|plus tot|auparavant)\b|\b(?:les|ces)\s+(?:\d{1,3}|deux|trois|quatre|cinq|six|sept|huit|neuf|dix|onze|douze|quinze|vingt|trente|quelques)\s+derni(?:er|ère|ere)s\s+(?:jours|semaines|mois)\b|\b(?:en|de|d'|du|depuis|mois de|le\s+\d{1,2}|\d{1,2})\s*(?:janvier|février|fevrier|mars|avril|mai|juin|juillet|août|aout|septembre|octobre|novembre|décembre|decembre)\b"#),
        (.de, #"\bvor\s+(?:\d{1,3}|einem|einer|zwei|drei|vier|fünf|fuenf|sechs|sieben|acht|neun|zehn|elf|zwölf|zwoelf|fünfzehn|fuenfzehn|zwanzig|dreißig|dreissig|ein paar|einigen|mehreren)\s+(?:tag|tagen|woche|wochen|monat|monaten|jahr|jahren)\b|\b(?:\d{1,3}|einen|eine|ein|zwei|drei|vier|fünf|fuenf|sechs|sieben|acht|neun|zehn|ein paar)\s+(?:tage?|wochen?|monate?|jahre?)\s+(?:zurück|zurueck|früher|frueher|davor)\b|\b(?:der|die|den|in den)\s+letzten\s+(?:\d{1,3}|zwei|drei|vier|fünf|fuenf|sechs|sieben|acht|neun|zehn|vierzehn|zwanzig|dreißig|dreissig|paar)\s+(?:tage|tagen|wochen|monate|monaten)\b|\b(?:im|in|vom|von|seit|am\s+\d{1,2}\.?|\d{1,2}\.)\s*(?:januar|februar|märz|maerz|april|mai|juni|juli|august|september|oktober|november|dezember)\b"#),
        (.es, #"\bhace\s+(?:\d{1,3}|una?|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez|once|doce|quince|veinte|treinta|unos|unas|varios|varias|pocos|pocas)\s+(?:días?|dias?|semanas?|mes|meses|años?|anos?)\b|\b(?:\d{1,3}|una?|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez|quince|veinte|treinta)\s+(?:días?|dias?|semanas?|mes|meses|años?|anos?)\s+(?:atrás|atras|antes)\b|\b(?:los|las|estos|estas)\s+(?:últimos|ultimos|últimas|ultimas)\s+(?:\d{1,3}|dos|tres|cuatro|cinco|seis|siete|ocho|nueve|diez|quince|veinte|treinta)\s+(?:días|dias|semanas|meses)\b|\b(?:en|de|del|desde|el\s+\d{1,2}\s+de|\d{1,2}\s+de)\s+(?:enero|febrero|marzo|abril|mayo|junio|julio|agosto|septiembre|setiembre|octubre|noviembre|diciembre)\b"#),
        (.pt, #"\b(?:há|ha)\s+(?:\d{1,3}|uma?|dois|duas|três|tres|quatro|cinco|seis|sete|oito|nove|dez|onze|doze|quinze|vinte|trinta|uns|umas|vários|varios|várias|varias|alguns|algumas)\s+(?:dias?|semanas?|mês|mes|meses|anos?)\b|\b(?:\d{1,3}|uma?|dois|duas|três|tres|quatro|cinco|seis|sete|oito|nove|dez|quinze|vinte|trinta)\s+(?:dias?|semanas?|mês|mes|meses|anos?)\s+(?:atrás|atras|antes)\b|\b(?:os|as|estes|estas|nestes|nestas|nos|nas)\s+(?:últimos|ultimos|últimas|ultimas)\s+(?:\d{1,3}|dois|duas|três|tres|quatro|cinco|seis|sete|oito|nove|dez|quinze|vinte|trinta)\s+(?:dias|semanas|meses)\b|\b(?:em|de|do|desde|\d{1,2}\s+de)\s+(?:janeiro|fevereiro|março|marco|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro)\b"#),
    ]
    static let qUnsupportedPeriodPartShapes: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"\b(?:début|debut|fin|milieu)\s+(?:du|de|d')\s*(?:mois|semaine)\b|\bmi-(?:mois|semaine)\b|\b(?:première|premiere|deuxième|deuxieme|seconde|dernière|derniere)\s+quinzaine\b"#),
        (.de, #"\b(?:anfang|ende|mitte)\s+(?:des|vom|diesen|dieses|letzten)?\s*monats?\b|\bmonats(?:anfang|ende|mitte)\b|\b(?:erste|ersten|zweite|zweiten)\s+monatshälfte\b"#),
        (.es, #"\b(?:principios|finales|mediados|inicios)\s+de(?:l)?\s+mes\b|\b(?:primera|segunda)\s+quincena\b"#),
        (.pt, #"\b(?:início|inicio|fim|final|meados)\s+do\s+mês\b|\b(?:primeira|segunda)\s+quinzena\b"#),
        // ⭐ 第三轮审查修补（2026-10-20）：**事件 / 节日 / 说不出边界的近几天**当时段锚（四语；中英两半与病例在 `LedgerQueryRules.periodPartPatterns`）——
        //   审查零模型「déplace les Uber des vacances vers Transports」「verschiebe die Uber-Fahrten aus dem Urlaub nach Verkehr」「pasa los Uber de las
        //   vacaciones a Transporte」「passa os Uber das férias para Transportes」判没说时段 ⇒ 改账落本期的批量卡。
        (.fr, #"\b(?:des|pendant les|pendant mes|depuis les|de mes|pendant|depuis)\s+(?:vacances|congés|conges)\b|\b(?:pendant|depuis|avant|après|apres|de)\s+(?:mon|ma|notre|le|la)\s+(?:voyage|anniversaire|déménagement|demenagement|mariage)\b|\b(?:à|a|depuis|pendant)\s+(?:noël|noel|pâques|paques)\b|\bl'autre jour\b|\bdepuis\s+(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche)\b"#),
        (.de, #"\b(?:aus dem|im|vom|seit dem|während des|waehrend des|während dem)\s+(?:urlaub|ferien)\b|\b(?:aus den|in den|seit den)\s+ferien\b|\b(?:an|vor|nach|seit)\s+(?:meinem|dem|unserem)\s+(?:geburtstag|umzug|hochzeit)\b|\b(?:von der|auf der|seit der|während der|waehrend der)\s+reise\b|\b(?:an|zu|über|ueber|seit)\s+(?:weihnachten|ostern)\b|\bneulich\b|\bseit\s+(?:montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonntag)\b"#),
        (.es, #"\b(?:de las|en las|durante las|desde las)\s+vacaciones\b|\b(?:de|en|durante|desde)\s+(?:mi|el|nuestro)\s+(?:viaje|cumpleaños|cumpleanos|mudanza|boda)\b|\b(?:en|desde|por)\s+(?:navidad|semana santa)\b|\bel otro día\b|\bel otro dia\b|\bdesde el\s+(?:lunes|martes|miércoles|miercoles|jueves|viernes|sábado|sabado|domingo)\b"#),
        (.pt, #"\b(?:das|nas|durante as|desde as)\s+férias\b|\b(?:das|nas|durante as|desde as)\s+ferias\b|\b(?:da|na|durante a|desde a)\s+(?:viagem|mudança|mudanca)\b|\b(?:do|no|desde o)\s+(?:meu\s+)?(?:aniversário|aniversario|casamento)\b|\b(?:no|desde o|pelo)\s+natal\b|\b(?:na|desde a|pela)\s+(?:páscoa|pascoa)\b|\bo outro dia\b|\bdesde\s+(?:segunda|terça|terca|quarta|quinta|sexta|sábado|sabado|domingo)\b"#),
    ]

    // ⭐ B097 ⑦（N-A10，2026-10-19 assistant-1）：**单价写法**的四语半边（读者 `LedgerSentenceRules.quotesUnitPrice` / `mentionsUnitPrice`）。
    //    四张都只让草稿落 `.multipleAmounts`（问一句）或让「3 coffees 9.60」启发式不碰 —— ⛔ 凭它们记不出任何一个数。
    /// 斜杠后面的计价单位（「12 €/pers.」「80 €/nuit」「3,50 €/Stück」「80 €/noche」「80 €/noite」）。
    /// ⚠️ 按「数 + 可选币种 + / + 这个词」的**整体形状**认，词后面不许再接字母（`LedgerSentenceRules.unitPriceSlashRegex`）——
    ///    ⛔ 不按子串，所以三个字母以内的缩写（pers / std / stk / ud / un）收得起（进 `shortMarkerBlocks`）。
    /// ⛔ 不收 月 / 周 / 年（mois / Monat / mes / mês …）：「30 €/mois」说的是周期账，⛔ 别让它落成「好几个金额」。
    static let sUnitPriceSlashUnits = LexiconBlock(
        fr: ["personne", "personnes", "pers", "tête", "tete", "nuit", "nuits", "nuitée", "nuitee", "jour", "heure",
             "pièce", "piece", "pce", "unité", "unite", "bouteille", "verre", "portion", "chambre", "kilo"],
        de: ["person", "personen", "pers", "kopf", "nacht", "nächte", "naechte", "tag", "stunde", "std", "stück", "stueck",
             "stk", "flasche", "glas", "portion", "zimmer", "kilo"],
        es: ["persona", "personas", "pers", "cabeza", "noche", "noches", "día", "dia", "hora", "unidad", "ud", "uds",
             "botella", "vaso", "ración", "racion", "porción", "porcion", "habitación", "habitacion", "kilo"],
        pt: ["pessoa", "pessoas", "pax", "cabeça", "cabeca", "noite", "noites", "dia", "hora", "unidade", "un",
             "garrafa", "copo", "dose", "porção", "porcao", "quarto", "quilo"])
    /// 紧跟在价钱后面的「每件 / 每晚」说法（「1,20 € la pièce」「7,50 € pro Stück」「80 € la noche」「80 € por noite」）——
    /// 句里只有这一个数也⛔ 不记（每件的价钱从来不是这一笔的总价）。按「数 + 可选币种 + 这个词组」的整体形状认，词组后面不许再接字母。
    /// ⚠️ 只收「每**东西** / 每**一段时间**」的说法；每**人**的说法（par personne / pro Person / por persona / por pessoa）在
    ///    `sPerPersonMarkers`（贴在价钱后面时同样一律问，读者 `LedgerSentenceRules.quotesEachAfterPrice`；碑在 `LedgerSentenceRules.quotesUnitPrice`）。
    static let sUnitPricePerItem = LexiconBlock(
        fr: ["la pièce", "la piece", "par pièce", "par piece", "pièce", "l'unité", "l'unite", "par unité", "par unite",
             "la nuit", "par nuit", "la nuitée", "la nuitee", "par jour", "de l'heure", "par heure", "le kilo", "du kilo",
             "la bouteille", "le verre", "la portion", "le litre", "du litre", "par litre", "le kilomètre", "le kilometre",
             "par kilomètre", "par kilometre", "la séance", "la seance", "par séance", "par seance", "la partie", "par partie",
             "le cours", "par cours",
             // ⭐ 第 4 轮修补（审查 major ⑦：「Taxi 2 € pro km」「£1.20 per kWh」「€2 the kilo」照旧印单价）：km / kWh / kg 的缩写六语都补上。
             "le km", "du km", "par km", "le kwh", "du kwh", "par kwh", "le kg", "du kg", "par kg"],
        de: ["pro stück", "pro stueck", "je stück", "je stueck", "das stück", "das stueck", "pro nacht", "die nacht",
             "pro tag", "am tag", "pro stunde", "die stunde", "pro kilo", "das kilo", "pro flasche", "die flasche",
             "pro glas", "pro portion", "pro liter", "der liter", "pro kilometer", "pro spiel", "pro runde", "pro fahrt", "pro kurs",
             "pro km", "je km", "pro kwh", "je kwh", "pro kg", "je kg"],
        es: ["la unidad", "por unidad", "la noche", "por noche", "por día", "por dia", "al día", "al dia", "la hora",
             "por hora", "el kilo", "por kilo", "la botella", "por botella", "el vaso", "la ración", "la racion",
             "el litro", "por litro", "el kilómetro", "el kilometro", "por kilómetro", "por kilometro", "la sesión", "la sesion",
             "por sesión", "por sesion", "la clase", "por clase", "la partida", "por partida",
             "por km", "el km", "por kwh", "el kwh", "por kg", "el kg"],
        pt: ["a unidade", "por unidade", "a noite", "por noite", "por dia", "ao dia", "a hora", "por hora", "o quilo",
             "por quilo", "a garrafa", "por garrafa", "o copo", "a dose",
             // ⭐ 第三轮审查修补：每升 / 每公里 / 每节（「Gasolina 1,70 € o litro, enchi o depósito」04e0da2c 起记 1.70）。
             "o litro", "por litro", "o quilómetro", "o quilometro", "por quilómetro", "por quilometro", "a sessão", "a sessao",
             "por sessão", "por sessao", "a aula", "por aula", "a partida",
             // ⚠️ 葡语「o km / o kg」归一化后只剩三个字符（子串表的短词闸）—— 只收 por km / por kg 与 o kwh。
             "por km", "por kwh", "o kwh", "por kg"])
    /// 价钱**前面**的「按 X 一个」介词（「4 Bier à 3,50 €」「4 cervezas a 3,50 €」「4 Bier zu je 3,50 €」）。
    /// ⚠️ 只在**后面紧跟一个带币种或带分位的数**时才算（`LedgerSentenceRules.unitPriceMarkedAtRegex` / `unitPriceBareAtRegex`），⛔ 不按子串 ——
    ///    西葡的 `a`、法语的 `à` 是最常见的介词，只有贴着价钱时才是「单价」的读法（进 `shortMarkerBlocks`）。
    /// ⭐ B097 ⑦ 第二稿（2026-10-19）：后面是**带钱记号**的价钱 ⇒ A 档，句里只有这一个数也问（「una cerveza a 3,50 €」也问一句 —— 代价如实记，
    ///    ⛔ 别加「单数冠词 ⇒ 记」的豁免，碑在 `LedgerSentenceRules.quotesUnitPrice`）；不带钱记号的小数 ⇒ B 档，只在有件数证据时问。
    static let sUnitPriceAt = LexiconBlock(
        fr: ["à"],
        de: ["à", "zu je", "für je", "je"],
        es: ["a"],
        pt: ["a", "à"])
    /// 频度词（读者 `LedgerSentenceRules.unitPriceFrequencyFollowers`，碑在那里）：贴在价钱后面的 each / chacun / jeweils / cada 再紧跟它们 ⇒
    /// 「每月 / 每周 / 每次」的周期（「12,99 € cada mes」「800 € jeweils am Monatsersten」「30 € chaque mois」），⛔ 不是单价。
    /// ⚠️ ⛔ 不收 jour / Tag / día / dia、nuit / Nacht / noche / noite（每天 / 每晚的价钱与 `sUnitPricePerItem` 同一个读法）。
    /// ⚠️ 按「频度词后面不许再接字母」的整体形状认（`LedgerSentenceRules.unitPriceFrequencyPattern`），三个字母以内的（an / am / im / mes / vez …）
    ///    收得起（进 `shortMarkerBlocks`）；德语 am / zum / im 只会跟在 jeweils 后面出现（「jeweils am 1.」）。
    static let sUnitPriceFrequencyFollowers = LexiconBlock(
        fr: ["mois", "semaine", "semaines", "an", "ans", "année", "annee", "années", "annees", "fois", "trimestre"],
        de: ["monat", "monate", "woche", "wochen", "jahr", "jahre", "mal", "quartal", "am", "zum", "im"],
        es: ["mes", "meses", "semana", "semanas", "año", "años", "ano", "anos", "quincena", "trimestre", "vez", "veces"],
        pt: ["mês", "mes", "meses", "semana", "semanas", "ano", "anos", "quinzena", "trimestre", "vez", "vezes"])
    /// 数字后面紧跟的**人数**量词（「pizzas pour 3 personnes 12 € chacun」里的 3 被量词表吃掉、看不见）——
    /// 只当「句里另有人数」的证据（读者 `LedgerSentenceRules.hasEatenHeadcount`）；每个词都逐字取自 `sNonMoneySuffixes` 同一格。
    /// ⚠️ 它让落点只会**更保守**（每人说法 + 这个证据 ⇒ 问一句），⛔ 不是 r3–r6 那条「认出人数 ⇒ 记每人那一份」的豁免（第七稿已整体撤回）。
    static let sUnitPriceHeadcounts = LexiconBlock(
        fr: ["personnes"],
        de: ["personen"],
        es: ["personas"],
        pt: ["pessoas"])

    // ⭐ 第 7 轮修补（B097 ⑦ 审查第六轮 major：「Benzin 1,79 € je Liter」「Taxi 2,40 € den Kilometer」「Taxi 2 € du kilomètre」「Táxi 0,95 € ao quilómetro」
    //    「Taxi £2.20 every mile」「Parking £4 for each hour」零模型与带模型都记单价 —— 同一张表里 je km / pro Liter / par kilomètre / por quilómetro 早已问一句，
    //    `sUnitPricePerItem` 是逐个词组收的，「je + 全称单位」「den + 单位」「du / ao + 单位」「every / for each + 单位」一个都没有）：
    //    计价说法改成**两个封闭类的乘积**（读者 `LedgerSentenceRules.unitPriceRateRegex`：价钱 + 可选币种 + 计价介词 + 计价单位 + 非字母）——
    //    ① **分配介词**（per / each / every / for each · par / chaque · pro / je / jeden · por / cada · por / cada）配**全部**计价单位；
    //    ② **冠词 / 方位介词**（the · le / la / l' / du / au / à la · den / die / das / der · el / la / al · o / a / ao / à）只配**度量单位**
    //       （公里 / 升 / 公斤 / 度电 / 件）—— 冠词 + 时间（「£50 the day before」「pagué 50 € el día 5」「40 € à noite」）是在说哪天 / 什么时候，⛔ 不是单价。
    //    ⛔ 两类都不收月 / 周 / 年 / 次（「30 € jeden Monat」「£30 every month」是周期，由周期那一路接；碑在 `sUnitPriceFrequencyFollowers`）。
    //    ⚠️ 四张都只在「价钱后面紧跟」这个整体形状里算（⛔ 不按子串，进 `shortMarkerBlocks`）；命中只会问一句（`.multipleAmounts`），⛔ 凭它们记不出任何一个数。
    /// 分配介词（配全部计价单位）。
    /// ⭐ 第 8 轮修补（审查第七轮 major ⑦ C）：西语的「x」（「Taxi, 0,90 € x km」= 每公里）补进分配介词。
    static let sUnitPriceRateMarkers = LexiconBlock(
        fr: ["par", "chaque", "pour chaque"],
        de: ["pro", "je", "jeden", "jede", "jedes", "für jeden", "für jede", "für jedes", "fuer jeden", "fuer jede", "fuer jedes"],
        es: ["por", "cada", "por cada", "x"],
        pt: ["por", "cada", "por cada"])
    /// 冠词 / 方位介词（配度量单位；⭐ 第 8 轮修补起另配 `sUnitPriceTimeUnits` 那几个时间单位，碑在那张表上）。
    /// ⭐ 第 8 轮修补（审查第七轮 major ⑦ C：「Babysitter 12 € in der Stunde」「Benzin 1,79 € für den Liter」「Parken 2 € für die Stunde」照旧印单价）：
    ///    德语「介词 + 冠词」in der / für den / für die 补进来（für 的两种写法）。
    static let sUnitPriceArticleMarkers = LexiconBlock(
        fr: ["le", "la", "l'", "du", "de la", "de l'", "au", "à la", "à l'"],
        de: ["den", "die", "das", "der", "in der", "für den", "für die", "fuer den", "fuer die"],
        es: ["el", "la", "al"],
        pt: ["o", "a", "ao", "à"])
    /// ⭐ 第 8 轮修补（审查第七轮 major ⑦ C：「Baby-sitting 12 € l'heure」「Location de voiture 45 € la journée」「Explicações 15 € à hora」
    ///    「Alquiler de coche 45 € el día」「Aluguer de carro 40 € o dia」「Mietwagen 45 € den Tag」照旧印单价 —— 第 7 轮的冠词只配度量单位）：
    ///    **冠词 + 小时 / 天**也是计价说法，条件是后面**不接**一个日号、也不接「de / do / du … + 名词」、关系代词或「之前 / 之后 / 同一天」
    ///    （`sUnitPriceTimeBlockers`）—— 那几种是在说哪一天 / 什么时候：「pagué 50 € el día 5」「el día de mi cumpleaños」「Almoço 15 € à hora do almoço」。
    ///    ⛔ 不收晚 / 夜（nuit / Nacht / noche / noite）：「40 € à noite」是「晚上」，冠词 + 晚的计价说法（la nuit / die Nacht / la noche / a noite）早在
    ///    `sUnitPricePerItem` 里逐个收着；⛔ 不收 jour（「le jour même」）、月 / 周 / 年（周期）。英文⛔ 加这一档（「£50 the day before」）。
    static let sUnitPriceTimeUnits = LexiconBlock(
        fr: ["heure", "journée", "journee", "demi-journée", "demi-journee"],
        de: ["stunde", "tag"],
        es: ["hora", "día", "dia"],
        pt: ["hora", "dia"])
    /// 冠词 + 小时 / 天后面紧跟这些词 ⇒ 说的是哪一天 / 什么时候（⛔ 不是计价）：「de / do / du … + 名词」「que / qui / où / wo」与「之前 / 之后 / 同一天」。
    /// ⚠️ 日号（数字）另由正则认（`LedgerSentenceRules.unitPriceRateRegex`），⛔ 不在这张表里。
    static let sUnitPriceTimeBlockers = LexiconBlock(
        fr: ["de", "du", "des", "d'", "qui", "que", "où", "même", "avant", "après", "apres", "précédente", "precedente", "suivante"],
        de: ["der", "des", "davor", "danach", "vorher", "nachher", "zuvor", "darauf", "drauf", "über", "ueber", "als", "wo"],
        es: ["de", "del", "que", "en que", "anterior", "siguiente", "antes", "después", "despues", "mismo"],
        pt: ["de", "do", "da", "dos", "das", "que", "em que", "anterior", "seguinte", "antes", "depois", "mesmo"])
    /// 度量单位（两类介词都配）：距离 / 体积 / 重量 / 电量 / 件。⚠️ 米这一格四语都不收（es / pt 的 metro 也是「地铁」：「pagué 2 € el metro」；
    ///    英文 meter 是停车咪表 —— 同一个理由在英文半边 `LedgerSentenceRules.unitPriceMeasureUnitsEN`）。
    static let sUnitPriceMeasureUnits = LexiconBlock(
        fr: ["kilomètre", "kilometre", "km", "litre", "kilo", "kg", "kwh", "kilowattheure", "pièce", "piece", "unité", "unite"],
        de: ["kilometer", "km", "liter", "kilo", "kg", "kwh", "kilowattstunde", "stück", "stueck", "einheit"],
        es: ["kilómetro", "kilometro", "km", "litro", "kilo", "kg", "kwh", "unidad"],
        pt: ["quilómetro", "quilometro", "km", "litro", "quilo", "kg", "kwh", "unidade"])
    /// 只配分配介词的计价单位：时间段（小时 / 分钟 / 天 / 晚）与按次 / 按件的东西（场次 / 课 / 票 / 瓶 / 杯 / 房间）。
    /// ⭐ 第 8 轮修补（审查第七轮 major ⑦ C：「Babysitter 12 € pro Std.」「… je Std」）：德语「Stunde」的缩写 std 补进来。
    static let sUnitPriceRateUnits = LexiconBlock(
        fr: ["heure", "minute", "jour", "nuit", "nuitée", "nuitee", "séance", "seance", "cours", "partie", "billet", "ticket", "bouteille",
             "verre", "tasse", "portion", "chambre", "place"],
        de: ["stunde", "std", "minute", "tag", "nacht", "spiel", "runde", "fahrt", "kurs", "ticket", "flasche", "glas", "tasse", "portion", "zimmer",
             "besuch"],
        es: ["hora", "minuto", "día", "dia", "noche", "sesión", "sesion", "clase", "partida", "entrada", "billete", "botella", "vaso", "taza",
             "ración", "racion", "habitación", "habitacion"],
        pt: ["hora", "minuto", "dia", "noite", "sessão", "sessao", "aula", "partida", "bilhete", "garrafa", "copo", "chávena", "chavena", "dose",
             "quarto"])

    /// ⭐ B097 ④（2026-10-19 assistant-1；审查修补三轮，**第三轮起是整句白名单**）：**能力方向词先验的四语半边**（读者
    /// `AssistantCapabilityMatcher.directionPrior`；中英两半与判据的碑在 `AssistantCapabilityMatcher.budgetClearSentencesCJK` 那一段）。
    /// 跑在 `LedgerSentenceRules.spacedNormalize` 之后（小写、弯撇号折直），大小写不敏感；每一条都**整句锚定**（^…$），只认「动词 + 宾语就是那个
    /// 设置本身」的祈使句（容许句首 / 句尾的客气话）。第二稿的「小句开头像祈使 + 一张『关』那一侧的词表」被审查证伪（「Masque les montants a été
    /// activé par erreur」「Supprimer le budget est interdit」「Das Budget löschen ist verboten」「Désactive le budget des courses seulement」零模型定案），
    /// 整组换成下面三张整句表。⚠️ 白名单漏 = 交模型二选一（04e0da2c 的落点），⛔ 不为了多定几句去放宽锚定。
    /// ⭐ AW3 ⑭（2026-10-31）：四语各补一个可选的「暂时」尾巴（pour l'instant / erst mal · erstmal · vorerst / por ahora · de momento · por el momento /
    ///   por agora · por enquanto · por ora · de momento，碑在 `AssistantCapabilityMatcher.cjkForNow`）。⚠️ 法语「pour le moment」⛔ 不收：
    ///   整句先被存疑信号接走（`AssistantRouterRules.configDoubtSignal` 返回 `.retraction`，修前修后都摆 chips），收进来也是死条目。
    static let cBudgetClearSentences: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"^(?:(?:s'il te plaît|s'il te plait|s'il vous plaît|s'il vous plait|stp|svp)\s+)?(?:désactive|desactive|désactivez|desactivez|supprime|supprimez|annule|annulez|enlève|enleve|enlevez|retire|retirez|efface|effacez|coupe|coupez|arrête|arrete|arrêtez|arretez)\s+(?:le|mon|notre)\s+budget(?:\s+mensuel)?(?:\s+pour l'instant)?(?:\s+(?:s'il te plaît|s'il te plait|s'il vous plaît|s'il vous plait|stp|svp|merci))?$"#),
        (.de, #"^(?:bitte\s+)?(?:schalt|schalte|stell|stelle|mach|mache)\s+(?:das|mein|unser)\s+(?:monats)?budget\s+(?:bitte\s+)?(?:(?:erst\s+mal|erstmal|vorerst)\s+)?(?:aus|ab)(?:\s+bitte)?$|^(?:bitte\s+)?(?:lösch|lösche|loesch|loesche|entfern|entferne|deaktivier|deaktiviere)\s+(?:das|mein|unser)\s+(?:monats)?budget(?:\s+(?:erst\s+mal|erstmal|vorerst))?(?:\s+bitte)?$|^(?:(?:das|mein)\s+)?(?:monats)?budget\s+(?:bitte\s+)?(?:(?:erst\s+mal|erstmal|vorerst)\s+)?(?:ausschalten|abschalten|abstellen|löschen|loeschen|deaktivieren|entfernen)(?:\s+bitte)?$"#),
        (.es, #"^(?:por favor\s+)?(?:desactiva|desactive|quita|quite|quítame|quitame|elimina|elimine|borra|borre|cancela|cancele|apaga|apague)\s+(?:el|mi)\s+presupuesto(?:\s+mensual)?(?:\s+(?:por ahora|de momento|por el momento))?(?:\s+por favor)?$"#),
        (.pt, #"^(?:por favor\s+)?(?:desativa|desative|desliga|desligue|remove|remova|apaga|apague|elimina|elimine|cancela|cancele|tira|tire)\s+(?:o meu|o|meu)\s+(?:orçamento|orcamento)(?:\s+mensal)?(?:\s+(?:por agora|por enquanto|por ora|de momento))?(?:\s+por favor)?$"#),
    ]
    /// 预算设成一个**非零**的数（四语；数的写法容许本地千分位与小数逗号）。
    static let cBudgetSetSentences: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"^(?:(?:s'il te plaît|s'il te plait|s'il vous plaît|s'il vous plait|stp|svp)\s+)?(?:mets|mettez|fixe|fixez|passe|passez|règle|regle|réglez|reglez|change|changez|augmente|augmentez|baisse|baissez|monte|montez)\s+(?:le|mon)\s+budget(?:\s+mensuel)?\s+(?:à|a)\s+[1-9][0-9]*(?:[ \u00A0\u202F.][0-9]{3})*(?:,[0-9]+)?\s*(?:€|euros?)?(?:\s+par mois)?(?:\s+(?:s'il te plaît|s'il te plait|s'il vous plaît|s'il vous plait|stp|svp|merci))?$"#),
        (.de, #"^(?:bitte\s+)?(?:stell|stelle|setz|setze|änder|ändere|aender|aendere|erhöh|erhöhe|erhoeh|erhoehe|senk|senke)\s+(?:mir\s+)?(?:das|mein|unser)\s+(?:monats)?budget\s+(?:bitte\s+)?auf\s+[1-9][0-9]*(?:\.[0-9]{3})*(?:,[0-9]+)?\s*(?:€|euro)?(?:\s+bitte)?$|^(?:(?:das|mein)\s+)?(?:monats)?budget\s+auf\s+[1-9][0-9]*(?:\.[0-9]{3})*(?:,[0-9]+)?\s*(?:€|euro)?\s+(?:setzen|stellen|ändern|aendern|erhöhen|erhoehen|senken)(?:\s+bitte)?$"#),
        (.es, #"^(?:por favor\s+)?(?:pon|ponga|fija|fije|cambia|cambie|sube|suba|baja|baje|establece|establezca|ajusta|ajuste)\s+(?:el|mi)\s+presupuesto(?:\s+mensual)?\s+(?:a|en)\s+[1-9][0-9]*(?:\.[0-9]{3})*(?:,[0-9]+)?\s*(?:€|euros?)?(?:\s+al mes)?(?:\s+por favor)?$"#),
        (.pt, #"^(?:por favor\s+)?(?:põe|poe|ponha|define|defina|muda|mude|aumenta|aumente|baixa|baixe|ajusta|ajuste|altera|altere)\s+(?:o meu|o|meu)\s+(?:orçamento|orcamento)(?:\s+mensal)?\s+(?:para|em|a)\s+[1-9][0-9]*(?:\.[0-9]{3})*(?:,[0-9]+)?\s*(?:€|euros?)?(?:\s+por mês|\s+por mes)?(?:\s+por favor)?$"#),
    ]
    /// 预算「要改、没说改成多少」（四语整句；⇒ budgetSet，落「改成多少？」那一问 —— P10 `slot-budget-fr/de/es/pt` 那四句多轮的起手）。
    static let cBudgetChangeSentences: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"^(?:(?:s'il te plaît|s'il te plait|s'il vous plaît|s'il vous plait|stp|svp)\s+)?(?:change|changez|modifie|modifiez|ajuste|ajustez)\s+(?:le|mon)\s+budget(?:\s+mensuel)?(?:\s+(?:s'il te plaît|s'il te plait|s'il vous plaît|s'il vous plait|stp|svp|merci))?$"#),
        (.de, #"^(?:bitte\s+)?(?:änder|ändere|aender|aendere|pass|passe)\s+(?:das|mein)\s+(?:monats)?budget(?:\s+an)?(?:\s+bitte)?$"#),
        (.es, #"^(?:por favor\s+)?(?:cambia|cambie|modifica|modifique|ajusta|ajuste)\s+(?:el|mi)\s+presupuesto(?:\s+mensual)?(?:\s+por favor)?$"#),
        // ⚠️ 第 4 轮修补：葡语那一条删了 —— 它唯一的出处是 P10 的 held-out 句（`slot-budget-pt`，README「污染清单」）；fr / de / es 三条由 P10 的 dev 句支持。
        //    葡语「要改、没说改成多少」因此回到「先验 + 反面」交模型（盲写 dev r4 里没有这一句式可以重新推导）。
    ]
    /// 金额模糊「开」（四语整句）：「遮住 / 隐藏 + 金额」，容许句首句尾客气话。
    static let cBlurOnSentences: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"^(?:(?:s'il te plaît|s'il te plait|s'il vous plaît|s'il vous plait|stp|svp)\s+)?(?:floute|floutez|masque|masquez|cache|cachez)\s+(?:(?:les|mes|tous les|toutes les)\s+)?(?:montants|chiffres|sommes|soldes)(?:\s+(?:s'il te plaît|s'il te plait|s'il vous plaît|s'il vous plait|stp|svp|merci))?$"#),
        (.de, #"^(?:bitte\s+)?(?:versteck|verstecke|verbirg|verberge|verpixle|verpixel)\s+(?:(?:die|meine|alle)\s+)?(?:beträge|betraege|zahlen|summen)(?:\s+bitte)?$|^(?:bitte\s+)?(?:blend|blende)\s+(?:(?:die|meine|alle)\s+)?(?:beträge|betraege|zahlen|summen)\s+(?:bitte\s+)?aus(?:\s+bitte)?$|^(?:(?:die|meine|alle)\s+)?(?:beträge|betraege|zahlen|summen)\s+(?:bitte\s+)?(?:verbergen|verstecken|ausblenden|unkenntlich machen|unscharf machen|verpixeln)(?:\s+bitte)?$"#),
        (.es, #"^(?:por favor\s+)?(?:difumina|difumine|oculta|oculte|esconde|esconda|tapa|tape)\s+(?:(?:los|mis|todos los)\s+)?(?:importes|cantidades|cifras|números|numeros|montos|saldos)(?:\s+por favor)?$"#),
        (.pt, #"^(?:por favor\s+)?(?:desfoca|desfoque|esconde|esconda|oculta|oculte|tapa|tape)\s+(?:(?:os|os meus|meus|todos os)\s+)?(?:valores|montantes|quantias|números|numeros|saldos)(?:\s+por favor)?$"#),
    ]
    /// 规则连历史的**第二个小句**整句（四语；读者 `AssistantCapabilityMatcher.wholeSentenceRuleWithHistory`）。
    static let cRuleHistoryClauses: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"^(?:et\s+)?(?:aussi\s+)?(?:(?:change|modifie|corrige|reclasse)\s+(?:aussi\s+)?)?(?:les\s+)?(?:anciennes|précédentes|precedentes|passées|passees)(?:\s+aussi)?$|^(?:et\s+)?rétroactivement$|^(?:et\s+)?retroactivement$"#),
        (.de, #"^(?:und\s+)?(?:auch\s+)?(?:(?:änder|ändere|aender|aendere|korrigier|korrigiere)\s+(?:auch\s+)?)?(?:die\s+)?(?:alten|bisherigen)(?:\s+(?:einträge|eintraege|buchungen))?(?:\s+auch)?$|^(?:und\s+)?(?:auch\s+)?(?:rückwirkend|rueckwirkend)$"#),
        (.es, #"^(?:y\s+)?(?:también\s+|tambien\s+)?(?:(?:cambia|corrige)\s+(?:también\s+|tambien\s+)?)?(?:las\s+)?(?:anteriores|antiguas)(?:\s+también|\s+tambien)?$|^(?:y\s+)?retroactivamente$"#),
        (.pt, #"^(?:e\s+)?(?:também\s+|tambem\s+)?(?:(?:muda|corrige)\s+(?:também\s+|tambem\s+)?)?(?:as\s+)?(?:anteriores|antigas)(?:\s+também|\s+tambem)?$|^(?:e\s+)?retroativamente$"#),
    ]
    /// ⭐ 第三轮审查修补：**改主意 / 拒绝 / 禁止 / 手滑 / 抱怨 / 现状**说法（四语；读者 `AssistantCapabilityMatcher.mentionsHesitationOrObjection`）。
    /// 宁宽勿窄 —— 判多 = 交模型（04e0da2c 的落点）。⚠️ ⛔ 不收「总是 / 一直」那一类（toujours / immer / siempre / sempre）：
    ///    规则句本身就靠它说「以后都」（「classe toujours Tesco en Courses, et aussi les anciennes」），收了规则连历史那一条就永远定不了。
    static let cHesitationWords: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"\b(?:en fait|finalement|réflexion|reflexion|interdit\w*|évite\w*|evite\w*|éviter|eviter|erreur|exprès|expres|déteste|deteste|pourquoi|bloqué|bloquée|coincé|coince|garde|gardez|laisse|laissez|actuellement|refus\w*)\b"#),
        (.de, #"\b(?:eigentlich|doch|verboten|vermeid\w*|versehen\w*|aus versehen|hasse|warum|wieso|schon|noch|behalt\w*|lass|lassen|gerade|momentan|weigere|weigern)\b"#),
        (.es, #"\b(?:en realidad|pensándolo|pensandolo|prohibido|evit\w*|error|sin querer|odio|por qué|por que|porque|todavía|todavia|déjalo|dejalo|mantén|manten|ahora mismo|actualmente|me niego)\b"#),
        (.pt, #"\b(?:na verdade|pensando bem|proibido|evit\w*|erro|sem querer|odeio|porquê|porque|ainda|deixa|deixe|mantém|mantem|atualmente|recuso)\b"#),
    ]
    /// ⭐ B097 ⑤ 第三轮审查修补：「宽限 0」的四语**整句**白名单（读者 `AssistantDeltaSchema.immediateGracePrior`；中英两半与判据的碑在
    /// `AssistantDeltaSchema.graceZeroSentencesCJK`）。只收「立刻锁」就是整条命令、或把锁定延迟设成立刻的句子；现状描述（「Ça verrouille tout de suite」
    /// 「Die App sperrt sofort」「Se bloquea enseguida」「Bloqueia imediatamente, quero …」）与要宽限的说法都不在这里（锚定落空 ⇒ 交模型）。
    static let cGraceZeroSentences: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"^(?:(?:s'il te plaît|s'il te plait|stp|svp)\s+)?verrouill(?:e|ez)\s+(?:l'app\s+|l'application\s+|tout\s+)?(?:immédiatement|immediatement|tout de suite|aussitôt|aussitot|instantanément|instantanement|directement)(?:\s+(?:quand|dès que|des que|lorsque)\s+je\s+(?:la\s+|l')?(?:quitte|sors|pars))?(?:\s+(?:s'il te plaît|s'il te plait|stp|svp))?$|^(?:(?:s'il te plaît|s'il te plait|stp|svp)\s+)?verrouill(?:e|ez)\s+(?:l'app|l'application|tout)\s+(?:dès que|des que|aussitôt que|aussitot que)\s+je\s+(?:la\s+|l')?(?:quitte|sors|pars)(?:\s+de l'app)?$|^(?:mets|mettez|règle|regle|réglez|reglez|passe|passez)\s+(?:le\s+)?(?:délai de verrouillage|delai de verrouillage|verrouillage)\s+(?:sur|à|a|en)\s+(?:immédiat|immediat|instantané|instantane|zéro|zero)$"#),
        (.de, #"^(?:bitte\s+)?(?:sofort|gleich|umgehend|direkt)\s+sperren(?:\s+bitte)?$|^(?:bitte\s+)?(?:sperr|sperre)\s+(?:die app\s+|alles\s+)?(?:sofort|gleich|umgehend|direkt)(?:\s+bitte)?$|^(?:bitte\s+)?(?:die\s+)?(?:app-sperre|app sperre|sperre|sperrverzögerung|sperrverzoegerung)\s+auf\s+(?:sofort|null|0)\s+(?:stellen|setzen)(?:\s+bitte)?$|^(?:bitte\s+)?(?:stell|stelle|setz|setze)\s+(?:die\s+)?(?:app-sperre|app sperre|sperre|sperrverzögerung|sperrverzoegerung)\s+auf\s+(?:sofort|null|0)(?:\s+bitte)?$"#),
        (.es, #"^(?:por favor\s+)?bloquea(?:la)?\s+(?:la app\s+|la aplicación\s+|la aplicacion\s+)?(?:inmediatamente|enseguida|en seguida|al instante|al momento|de inmediato)(?:\s+por favor)?$|^(?:por favor\s+)?bloquea(?:la)?\s+(?:la app\s+|la aplicación\s+|la aplicacion\s+)?(?:en cuanto|nada más|nada mas|apenas)\s+(?:salga|salgo|cierre|salir)(?:\s+de la app)?$|^que se bloquee\s+(?:nada más|nada mas|en cuanto|al instante|inmediatamente|enseguida)(?:\s+(?:salir|salga))?$"#),
        (.pt, #"^(?:por favor\s+)?bloqueia\s+(?:a app\s+|a aplicação\s+|a aplicacao\s+)?(?:imediatamente|na hora|de imediato)(?:\s+por favor)?$|^(?:por favor\s+)?bloqueia\s+(?:a app\s+|a aplicação\s+|a aplicacao\s+)?(?:assim que|logo que|mal)\s+eu\s+(?:sair|saia)(?:\s+da app)?$|^(?:por favor\s+)?tranca\s+(?:a app\s+)?(?:logo que|assim que|imediatamente|na hora)(?:\s+eu\s+(?:sair|saia)(?:\s+da app)?)?$"#),
    ]
    /// ⭐ AW3-F03（2026-10-31）：报税导出的四语**封闭整句表**（读者 `AssistantCapabilityMatcher.decisiveTaxExport`；中英两半与判据的碑在
    /// `AssistantCapabilityMatcher.taxExportSentencesCJK`）。整句就是「导出（某年的）报税那批账」才算；可选的那一组只收一个**四位数年份**。
    /// ⚠️ 门面句逐字是 part 3a 的两句：pt「exportar os dados fiscais」、fr「exporter les documents fiscaux」—— 端侧护栏拦下了这两句抽年份那一跳。
    /// 名词逐字取自四语界面的「税务标记」那一族（pt 页名 `Registos fiscais`、钮 `Exportar registos fiscais (CSV)`；碑在 `capExportTaxYear`）
    /// 加上用户会说的「数据 / 文件 / 账」，动词收不定式与 tu / vous / du / tú / você 的祈使（导出这件事两种称呼都有人打）。
    static let cTaxExportSentences: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"^(?:(?:s'il vous plaît|s'il vous plait|svp|stp)\s+)?export(?:e|ez|er)\s+(?:les|mes|tous les|toutes les)\s+(?:documents|données|donnees|écritures|ecritures|dépenses|depenses|justificatifs|transactions|opérations|operations|pièces|pieces)\s+fisca(?:ux|les)(?:\s+(?:de|pour)\s+(?:l'année\s+|l'annee\s+)?([12][0-9]{3}))?(?:\s+(?:s'il vous plaît|s'il vous plait|svp|stp))?$"#),
        (.de, #"^(?:bitte\s+)?(?:exportiere|exportier)\s+(?:die|meine|alle)\s+(?:steuerdaten|steuerunterlagen|steuerbelege|steuerbuchungen|steuerdokumente)(?:\s+(?:für|fuer|von|aus)\s+([12][0-9]{3}))?(?:\s+bitte)?$|^(?:bitte\s+)?(?:die\s+|meine\s+|alle\s+)?(?:steuerdaten|steuerunterlagen|steuerbelege|steuerbuchungen|steuerdokumente)(?:\s+(?:für|fuer|von|aus)\s+([12][0-9]{3}))?\s+exportieren(?:\s+bitte)?$"#),
        (.es, #"^(?:por favor\s+)?export(?:a|ar|e)\s+(?:los|mis|todos los)\s+(?:datos|documentos|movimientos|gastos|registros)\s+fiscales(?:\s+(?:de|del|para)\s+(?:el\s+)?(?:año\s+|ano\s+)?([12][0-9]{3}))?(?:\s+por favor)?$"#),
        (.pt, #"^(?:por favor\s+)?export(?:a|ar|e)\s+(?:os|os meus|meus|todos os)\s+(?:dados|documentos|registos|registros|lançamentos|lancamentos|movimentos|despesas)\s+fiscais(?:\s+(?:de|do|para)\s+(?:o\s+)?(?:ano\s+)?(?:de\s+)?([12][0-9]{3}))?(?:\s+por favor)?$"#),
    ]
    /// ⭐ B097 ⑧ 第三轮审查修补：**不带否定词的禁止说法**（四语；读者 `AssistantRouterRules.mentionsProhibitionIdiom`，碑与中英两半在
    /// `AssistantRouterRules.prohibitionIdiomPatternsCJK`）。审查 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-1/review-fix-r3/named.md` 的 `rv-veto1` 组 的「Pas question de changer la devise」「Hors de question de
    /// renommer Restaurants」「Ich will die Währung auf keinen Fall ändern」「Nada de mudar a moeda」—— 04e0da2c 起落单候选的正向命令。
    static let cProhibitionIdioms: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"\b(?:pas question|hors de question)\s+(?:de|d')\s*\w+|\binterdit\w*\b|\b(?:évite|evite|évitez|evitez)\s+(?:de|d')\s*\w+|\b(?:mauvaise|très mauvaise|tres mauvaise|sale)\s+idée\b|\bjamais de la vie\b|\bsauf si je te le dis\b"#),
        (.de, #"\bauf keinen fall\b|\bkeinesfalls\b|\bkommt nicht in frage\b|\bverboten\b|\bfinger weg\b|\b(?:schlechte|blöde|bloede|dumme|miese)\s+idee\b|^wehe\b|\bunter keinen umständen\b|\bunter keinen umstaenden\b|\bnie im leben\b"#),
        (.es, #"\bmala idea\b|\bp[ée]sima idea\b|\bni hablar\b|\bde ninguna manera\b|\bni se te ocurra\b|\bprohibido\b|\bnada de\s+(?:cambiar|tocar|borrar|quitar|poner|mover|renombrar|importar|exportar|desactivar|activar)\b|\b(?:evita|evite)\s+(?:cambiar|tocar|borrar|quitar|poner|mover)\b"#),
        (.pt, #"\bm[áa] ideia\b|\bp[ée]ssima ideia\b|\bnem pensar\b|\bde jeito nenhum\b|\bproibido\b|\bnada de\s+(?:mudar|alterar|mexer|apagar|tirar|pôr|por|mover|renomear|importar|exportar|desativar|ativar)\b|\b(?:evita|evite)\s+(?:mudar|alterar|mexer|apagar|tirar)\b"#),
    ]
    /// ⭐ 第三轮审查修补（2026-10-20，NF-17）：「保持原样」类的四语半边（读者 `AssistantRouterRules.mentionsKeepAsIs`，碑在
    /// `AssistantRouterRules.keepAsIsPatternsCJK`；只在那个小句里没有别的指令时才算否决）。
    static let cKeepAsIsIdioms: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"\b(?:laisse|laissez|garde|gardez)\b[^.;!?]{0,30}?\b(?:tel quel|telle quelle|tels quels|telles quelles|comme (?:il|elle|ça|ca) est|comme (?:ils|elles) sont)\b"#),
        (.de, #"\b(?:lass|lasse|belass|belasse|behalt|behalte)\b[^.;!?]{0,30}?\b(?:so wie (?:es|er|sie) ist|so wie sie sind|wie (?:es|er|sie) ist|wie sie sind|unverändert|unveraendert|in ruhe)\b"#),
        (.es, #"\b(?:deja|dejá|déjalo|dejalo|déjala|dejala|déjalos|dejalos|déjalas|dejalas|mantén|manten|mantenlo|mantenla|mantenlos|mantenlas)\b[^.;!?]{0,30}?\b(?:como est[aá]n?|tal cual|tal como est[aá]n?)\b"#),
        (.pt, #"\b(?:deixa|deixe|mantém|mantem|mantenha)\b[^.;!?]{0,30}?\b(?:como est[áa]o?|tal como est[áa]o?|tal e qual)\b"#),
    ]
    /// ⭐ 第三轮审查修补（2026-10-20）：句首不带内容的语气小句的四语半边（读者 `AssistantCapabilityMatcher.droppingLeadingInterjection`，
    /// 碑在 `AssistantCapabilityMatcher.leadingInterjectionPatterns`）；整片锚定，跑在 `LedgerSentenceRules.spacedNormalize` 之后。
    static let cLeadingInterjections: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"^(?:bon|bah|d'accord|ok|bref|tant pis|alors|pas de souci|pas de problème|pas de probleme)$"#),
        (.de, #"^(?:na gut|gut|okay|ok|egal|also|naja|schon gut|kein problem)$"#),
        (.es, #"^(?:bueno|vale|ok|da igual|pues|venga|bien|no pasa nada|sin problema)$"#),
        (.pt, #"^(?:pronto|ok|tá bom|ta bom|bem|então|entao|olha|sem problema|não faz mal|nao faz mal)$"#),
    ]
    /// ⭐ 第三轮审查修补（2026-10-20）：「说完又撤回」的四语半边（读者 `AssistantRouterRules.retractionVetoesWholeSentence`，碑在那里）。
    /// 每一条都是**整片锚定**（一片 = 一个小句或破折号隔开的一截）；跑在 `LedgerSentenceRules.spacedNormalize` 之后，大小写不敏感。
    /// ⭐ 第 7 轮修补（审查第六轮 major ⑧ 同族：「Desativa o orçamento. Não ligues.」三棵树交模型、模型挑被撤回的 budgetClear）：「别理我说的 / 别当回事」
    ///    那一族四语补齐 —— ne fais pas attention / ne m'écoute pas · hör nicht auf mich / achte nicht drauf / ignorier das · no me hagas caso / ni caso /
    ///    ignóralo · não ligues / não liga / não me ligues / ignora（英文半边 ignore me / don't mind me 在 `AssistantRouterRules.retractionMarkersEN`）。
    ///    ⚠️ 整片锚定：「Não ligues o orçamento」（别开预算）是一条被否定的指令，⛔ 不是这一片（葡语 ligar 也是「打开」）。
    static let cRetractionMarkers: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"^(?:(?:en fait|finalement|non|bon|attends|ah)\s*,?\s*)?(?:laisse tomber|oublie|oublie ça|oublie ca|finalement non|en fait non|non finalement|annule ça|annule ca|tant pis|mauvaise idée|mauvaise idee|pas une bonne idée|pas une bonne idee|(?:ne\s+)?fais pas attention(?:\s+(?:à ça|a ca|à moi|a moi))?|(?:ne\s+)?m'écoute pas|(?:ne\s+)?m'ecoute pas|oublie ce que j'ai dit)$"#),
        (.de, #"^(?:(?:ach|nee|nein|warte|halt)\s*,?\s*)?(?:doch nicht|lieber nicht|vergiss es|vergiss das|schon gut|lass gut sein|lass mal|schlechte idee|keine gute idee|hör nicht auf mich|hoer nicht auf mich|achte nicht (?:drauf|darauf)|ignorier(?:e)? (?:das|es|mich))$"#),
        (.es, #"^(?:(?:bueno|espera|no|mejor|pensándolo bien|pensandolo bien)\s*,?\s*)?(?:mejor no|olv[ií]dalo|olv[ií]date|d[ée]jalo|d[ée]jalo estar|d[ée]jalo as[ií]|da igual|no importa|mala idea|no es buena idea|no me hagas caso|no hagas caso|ni caso|ign[óo]ralo|ign[óo]rame)$"#),
        (.pt, #"^(?:(?:afinal|espera|não|nao|olha|pensando bem)\s*,?\s*)?(?:afinal n[ãa]o|esquece|esquece isso|deixa estar|deixa pra l[áa]|deixa para l[áa]|n[ãa]o importa|m[áa] ideia|n[ãa]o [ée] boa ideia|n[ãa]o (?:me )?lig(?:ues|a|uem)(?: a isso| nisso)?|ignora(?: isso)?)$"#),
    ]
    static let cRetractionLeads: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"^(?:en fait|finalement|attends|non attends|réflexion faite|reflexion faite|à la réflexion|a la reflexion)$"#),
        (.de, #"^(?:warte|moment|halt|ach nee|nee warte|doch|wobei)$"#),
        (.es, #"^(?:espera|un momento|pensándolo bien|pensandolo bien|mejor|bueno no)$"#),
        (.pt, #"^(?:espera|afinal|pensando bem|olha|não espera|nao espera)$"#),
    ]
    /// 「留着 / 别动」：`lead` = 这一片自己带的转折引子（没带、前面也没有引子 / 撤回词 ⇒ ⛔ 不算撤回）。
    /// ⭐ 第 6 轮修补（审查第五轮 major ⑧ ⑵）：四语「留着」可以带一个**时限**（garde-le jusqu'à Noël · lass es bis Januar · déjalo hasta enero ·
    ///    deixa-o até janeiro · … pour le moment / für jetzt / por ahora / por agora）—— 原来整片锚定，带时限的那一片被当成「有内容」，跟在开玩笑后面整句判回指令
    ///    （「Supprime le budget. Je rigole, garde-le jusqu'à Noël.」「Lösch das Budget. War nur Spaß, lass es bis Januar.」交模型、模型挑 budgetSet / budgetClear）。
    ///    西语补 déjalo（单用时是撤回词「算了」，在 `cRetractionMarkers`；带时限 / 状态时是「留着」）。
    static let cRetractionKeeps: [(lang: AssistantLexiconLanguage, pattern: String, lead: String)] = [
        (.fr, #"^(?:(?:en fait|finalement|non|attends|bon)\s*,?\s*)?(?:garde|gardez|laisse|laissez)[- ](?:le|la|les)(?:\s+(?:comme ça|comme ca|activé|activée|actif|allumé|allumée))?(?:\s+(?:jusqu'(?:à|au|aux|a)\s*[^,.;!?]+|pour\s+(?:le moment|l'instant|maintenant|ce mois(?:-ci)?|cette semaine)))?$"#,
         #"^(?:en fait|finalement|non|attends|bon)\b"#),
        (.de, #"^(?:(?:ach|nee|nein|warte|halt|doch)\s*,?\s*)?(?:lass|behalt|behalte)\s+(?:es|ihn|sie|das)(?:\s+(?:doch|an|so|lieber|wie es ist|noch|erstmal|erst mal))*(?:\s+(?:bis\s+[^,.;!?]+|(?:für|fuer)\s+(?:jetzt|den moment|diesen monat|diese woche)))?$"#,
         #"^(?:ach|nee|nein|warte|halt|doch)\b|\bdoch\b|\blieber\b"#),
        (.es, #"^(?:(?:bueno|espera|no|mejor|pensándolo bien|pensandolo bien)\s*,?\s*)?(?:mantenlo|mantenla|mantenlos|qu[ée]datelo|d[ée]jala|d[ée]jalos|d[ée]jalo(?=\s))(?:\s+(?:as[ií]|activado|activada|activo|como est[aá]))?(?:\s+(?:hasta\s+[^,.;!?]+|por\s+(?:ahora|el momento|este mes|esta semana)))?$"#,
         #"^(?:bueno|espera|no|mejor|pensándolo bien|pensandolo bien)\b"#),
        (.pt, #"^(?:(?:afinal|espera|não|nao|pensando bem|olha)\s*,?\s*)?(?:mant[ée]m|mant[ée]m-no|mant[ée]m-na|deixa-o|deixa-a|deixa ficar|deixa assim)(?:\s+(?:assim|ligado|ligada|ativo|ativa|como est[áa]))?(?:\s+(?:até\s+[^,.;!?]+|por\s+(?:agora|enquanto|este mês|esta semana)))?$"#,
         #"^(?:afinal|espera|não|nao|pensando bem|olha)\b"#),
    ]
    /// ⭐ 第 4 轮修补（审查 major ⑧）：开玩笑 / 暂缓 / 反问拒绝的四语半边（读者 `AssistantRouterRules.retractionPiece`；判据与中英两半的碑在
    /// `AssistantRouterRules.jokingMarkersCJK` 那一段）。整片锚定，跑在 `LedgerSentenceRules.spacedNormalize` 之后，大小写不敏感。
    static let cJokingMarkers: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"^(?:(?:ha|haha|mdr)\s*,?\s*)?(?:je (?:rigole|plaisante|blague|déconne|deconne)|c'est (?:une )?blague|c'était (?:une )?blague|c'etait (?:une )?blague|pour rire|c'était pour rire|c'etait pour rire)$"#),
        (.de, #"^(?:(?:ha|haha)\s*,?\s*)?(?:(?:war\s+)?(?:nur\s+)?(?:ein\s+)?(?:spaß|spass|scherz)|quatsch|kleiner scherz|scherz beiseite nicht)$"#),
        (.es, #"^(?:(?:ja|jaja|jajaja)\s*,?\s*)?(?:(?:es|era|que es)\s+(?:una\s+)?broma|de broma|estoy de broma|(?:es\s+)?mentira)$"#),
        (.pt, #"^(?:(?:ah|haha|kkk)\s*,?\s*)?(?:(?:estou|tou|estava)\s+a\s+brincar|(?:é|e|era)\s+(?:s[óo]\s+)?brincadeira|brincadeira|(?:é\s+)?mentira)$"#),
    ]
    static let cDeferralMarkers: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"^(?:je vais (?:y )?réfléchir|je vais (?:y )?reflechir|laisse-moi réfléchir|laisse-moi reflechir|je réfléchis|je reflechis|plus tard|on verra)$"#),
        // ⚠️ 收尾自查订正：原来写成「mir (?:das|es)?」—— mir 后面硬要一个空格，整片锚定之后「ich überlege es mir」反而认不出（只认得带尾空格的写法）。
        (.de, #"^(?:ich (?:überleg|ueberleg)(?:e)?(?:'s|’s| es| das)? mir(?:'s|’s| das| es)?(?: noch)?|lass mich (?:überlegen|ueberlegen)|später|spaeter|mal sehen)$"#),
        (.es, #"^(?:lo pensaré|lo pensare|déjame pensarlo|dejame pensarlo|lo pienso|más tarde|mas tarde|ya veremos)$"#),
        (.pt, #"^(?:vou pensar(?: nisso)?|deixa-me pensar|mais tarde|logo se v[êe])$"#),
    ]
    static let cRejectionIdioms: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"^(?:jamais de la vie|tu rêves|tu reves|t'es fou|tu es fou|hors de question|pas question|surtout pas|certainement pas|sûrement pas|surement pas)$"#),
        (.de, #"^(?:spinnst du|bist du verrückt|bist du verrueckt|nie im leben|auf keinen fall|kommt nicht in frage|niemals|ganz sicher nicht)$"#),
        (.es, #"^(?:ni de broma|ni en sueños|ni en suenos|ni loco|ni loca|¿?estás loco\??|estas loco|ni muerto|ni hablar|de ninguna manera|para nada)$"#),
        (.pt, #"^(?:nem pensar|nem sonhes|estás louco|estas louco|nem morto|de jeito nenhum|nem pensar nisso|nunca na vida)$"#),
    ]
    static let cHistoryVetoPatterns: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"\b(?:pas|sans toucher aux|sans changer|sauf)\b[^.,;!?]{0,12}?\b(?:anciennes|précédentes|precedentes|passées|passees)\b|\b(?:anciennes|précédentes|precedentes)\b[^.,;!?]{0,12}?\b(?:pas|telles quelles)\b"#),
        (.de, #"\b(?:nicht|ohne|außer|ausser)\b[^.,;!?]{0,12}?\b(?:die alten|die bisherigen|rückwirkend|rueckwirkend)\b|\b(?:die alten|die bisherigen)\b[^.,;!?]{0,12}?\b(?:nicht|lassen|so lassen)\b"#),
        (.es, #"\b(?:no|sin tocar|sin cambiar|menos|excepto)\b[^.,;!?]{0,12}?\b(?:las anteriores|las antiguas|retroactivamente)\b|\b(?:las anteriores|las antiguas)\b[^.,;!?]{0,12}?\b(?:no|como están|como estan)\b"#),
        (.pt, #"\b(?:não|nao|sem mexer|sem mudar|menos|exceto)\b[^.,;!?]{0,12}?\b(?:as anteriores|as antigas|retroativamente)\b|\b(?:as anteriores|as antigas)\b[^.,;!?]{0,12}?\b(?:não|nao|como estão|como estao)\b"#),
    ]
    /// 整句里的**否定词**（四语；读者 `AssistantCapabilityMatcher.mentionsNegation` —— 方向词先验与宽限先验「整句一个否定词都不许有」那道闸）。
    static let cNegationWords: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        (.fr, #"\b(?:ne|n'|pas|jamais|rien|aucun|aucune|sans|plus de|non)\b"#),
        (.de, #"\b(?:nicht|nie|niemals|kein|keine|keinen|keinem|keiner|keines|ohne|nichts|nein)\b"#),
        (.es, #"\b(?:no|nunca|jamás|jamas|ningún|ningun|ninguno|ninguna|sin|nada(?!\s+m[aá]i?s\b)|tampoco|ni)\b"#),   // 「nada más salir」= 一…就
        (.pt, #"\b(?:não|nao|nunca|jamais|nenhum|nenhuma|sem|nada(?!\s+m[aá]i?s\b)|nem)\b"#),
    ]

    /// ⭐ B097 ⑧（2026-10-19 assistant-1；同日审查修补改成**句法判据**）：**配置 / 改账否决的四语半边**（读者
    /// `AssistantRouterRules.latinVetoes` / `configHasAffirmativeCommand`；判据与三个读者的碑在 `AssistantRouterRules.ConfigVeto`）。
    /// 跑在 `LedgerSentenceRules.spacedNormalize` 之后（小写、弯撇号折直），大小写不敏感。各字段是**裸的选择式**（调用方按需包 `^…$` / `\b…\b`）。
    /// ⚠️ 审查修补的病例：第二稿每门语言只认「否定 + 指令动词表里的一个词」，「N'augmente pas le budget」「Bitte das Budget nicht auf 3000
    ///    erhöhen」「Die Hauptwährung nicht auf Euro ändern」「No subas el presupuesto」「Não aumentes o orçamento」全部漏掉。
    ///    现在按每门语言自己的否定句法认，**任何**被否定的动词都算（`action` 只用来定位德语的动词、区分西语的「no」与英文的「no」，
    ///    以及判「句里还有没有一个没被否定的指令」）。
    struct ConfigVetoSyntax: Sendable {
        enum Shape: Sendable {
            /// 否定词在动词前（es / pt）：`negation` 的第 1 组 = 被否定的那个词。
            case preVerbal
            /// 否定夹着动词（fr：ne … pas / ne pas + 不定式）：`negation` 的第 1 / 2 组 = 被否定的那个词。
            case circumfix
            /// 同一小句里有否定副词（de：nicht / nie，动词在否定前后都行）：动词由 `action` 在小句里找。
            case clause
        }
        let lang: AssistantLexiconLanguage
        let shape: Shape
        let negation: String
        /// 动作动词（整词）。
        let action: String
        /// 关 / 删 / 取消一类（第二跳只拿掉标记压在它上面的能力）。德语那一格判在整个小句上（可分动词「schalt … aus」）。
        let clear: String
        /// 永远读成方向的动词：记 / 等 一类（碑在 `AssistantRouterRules.configContentVerbsCJK`）。⚠️ 审查修补：显示 / 隐藏 / 锁 … 被否定时只在表里
        /// 认得那个说法时才读成方向（「no difumines」是 amountBlurDisable 的标记）；「n'affiche pas les montants」「Beträge nicht ausblenden」落 chips。
        let content: String
        /// 否定的不是动作：忘 / 担心 / 知道 …（「n'oublie pas de」「vergiss nicht」「no te preocupes」「não te esqueças」）。
        let nonAction: String
        /// 「想要 / 需要」：后面跟名词（「je ne veux plus de budget」「no quiero presupuesto」）是方向，跟不定式照旧是否决。
        let want: String
        /// 「想要 / 需要」后面那个不定式（第 1 组）。
        let infinitive: String
        /// ⭐ 审查修补第二遍：「想要 / 需要 + que + 人 + 动词」（「je ne veux pas que tu changes la devise」「no quiero que cambies la moneda」
        /// 「não quero que mudes a moeda」）—— 紧跟在 want 动词后面、第 1 组 = 那个动词；它还要在 `action` 表里才算（读者 `AssistantRouterRules.latinVetoes`）。
        /// 德语「ich will nicht, dass du … änderst」隔着逗号，由 `AssistantRouterRules.configVetoes` 把 dass 小句并回上一句再判（这一格是 `$^`）。
        let wantThat: String
        /// 这几个否定词同时是别的语言的词（西语 no = 英文 no）⇒ 被否定的词要像本语言的动词（`action` 或 `verbShape`）才算。
        let ambiguousNegations: Set<String>
        let verbShape: String
    }
    static let cConfigVetoSyntax: [ConfigVetoSyntax] = [
        // ⭐ 第 7 轮修补（同族自查：审查第六轮带模型探针 m18「Ne désactive surtout pas le budget」三棵树都交模型、模型挑 budgetSet）：
        //    动词与 pas / plus / jamais 之间可以夹**一个**副词（surtout / vraiment / absolument / donc …，⛔ 不列表：法语否定的两半之间只会是副词）；
        //    「je ne veux surtout pas supprimer / que tu supprimes」的不定式 / que 从句同理（`infinitive` / `wantThat`）。
        ConfigVetoSyntax(
            lang: .fr, shape: .circumfix,
            negation: #"\b(?:ne|n')\s*(?:(?:me|m'|te|t'|le|la|les|l'|lui|leur|y|en|nous|vous|se|s')\s*){0,2}([a-zàâäéèêëîïôöùûüÿçœ-]+)\s+(?:(?!(?:pas|plus|jamais|point|guère|guere|rien)\b)[a-zàâäéèêëîïôöùûüÿçœ-]+\s+)?(?:pas|plus|jamais|point|guère|guere|rien)\b|\bne\s+(?:pas|plus|jamais)\s+(?:(?:me|m'|te|t'|le|la|les|l'|lui|leur|y|en|nous|vous|se|s')\s*){0,2}([a-zàâäéèêëîïôöùûüÿçœ-]+)"#,
            action: #"supprim\w*|désactiv\w*|desactiv\w*|activ\w*|enlèv\w*|enlev\w*|retir\w*|annul\w*|effac\w*|chang\w*|modifi\w*|mets|mettez|mettre|met|coup\w*|arrêt\w*|arret\w*|augment\w*|baiss\w*|réduis\w*|reduis\w*|réduire|reduire|diminu\w*|passe|passez|passer|fixe|fixez|fixer|remets|réactiv\w*|reactiv\w*|import\w*|export\w*|renomm\w*|crée|créez|créer|cree|creez|creer|ajout\w*|déplac\w*|deplac\w*|classe|classez|classer|marque|marquez|marquer|touche|touchez|toucher|bascul\w*|vide|videz|vider|réinitialis\w*|reinitialis\w*"#,
            clear: #"supprim\w*|désactiv\w*|desactiv\w*|enlèv\w*|enlev\w*|retir\w*|annul\w*|effac\w*|coup\w*|arrêt\w*|arret\w*|vide|videz|vider"#,
            content: #"not\w*|enregistr\w*|attend\w*"#,
            nonAction: #"oubli\w*|inquièt\w*|inquiet\w*|inquiét\w*|hésit\w*|hesit\w*|sais|sait|savons|savez|sache\w*|panique\w*|comprends|comprend"#,
            want: #"veux|veut|voulons|voulez|voudrais|voudrait|veulent"#,
            infinitive: #"^\s+(?:(?!(?:pas|plus|jamais|point)\b)[a-zàâäéèêëîïôöùûüÿçœ-]+\s+)?(?:pas|plus|jamais|point)\s+(?:(?:me|m'|te|t'|le|la|les|l'|lui|leur|y|en|nous|vous|se|s')\s*)?([a-zàâäéèêëîïôöùûüÿçœ-]+(?:er|ir|re|oir))\b"#,
            wantThat: #"^\s+(?:(?!(?:pas|plus|jamais|point)\b)[a-zàâäéèêëîïôöùûüÿçœ-]+\s+)?(?:pas|plus|jamais|point)\s+(?:que|qu')\s*(?:(?:tu|vous|il|elle|on|ils|elles)\s+)?(?:(?:me|m'|te|t'|le|la|les|l'|lui|leur|y|en|nous|vous|se|s')\s*){0,2}([a-zàâäéèêëîïôöùûüÿçœ-]+)"#,
            ambiguousNegations: [], verbShape: #"$^"#),
        ConfigVetoSyntax(
            lang: .de, shape: .clause,
            negation: #"\b(?:nicht|nie|niemals|keinesfalls)\b"#,
            action: #"lösch\w*|loesch\w*|entfern\w*|deaktivier\w*|aktivier\w*|schalt\w*|stell\w*|änder\w*|aender\w*|setz\w*|erhöh\w*|erhoeh\w*|senk\w*|reduzier\w*|verschieb\w*|markier\w*|importier\w*|exportier\w*|benenn\w*|umbenenn\w*|füg\w*|fueg\w*|erstell\w*|mach|mache|machen|macht|wechsel\w*|tausch\w*|pausier\w*|beend\w*|kündig\w*|kuendig\w*|bearbeit\w*|rühr\w*|ruehr\w*|anfass\w*|verstell\w*|streich\w*|stopp\w*|abschalt\w*|ausschalt\w*|einschalt\w*|anschalt\w*|abstell\w*|zurücksetz\w*|zuruecksetz\w*|anleg\w*|zuordn\w*|anpass\w*"#,
            clear: #"lösch\w*|loesch\w*|entfern\w*|deaktivier\w*|abschalt\w*|ausschalt\w*|abstell\w*|streich\w*|stopp\w*|beend\w*|kündig\w*|kuendig\w*|pausier\w*|(?:schalt\w*|stell\w*|mach\w*)\b[^.,;!?]{0,40}\b(?:aus|ab)"#,
            content: #"eintrag\w*|notier\w*|wart\w*"#,
            nonAction: #"vergiss|vergesst|vergessen|sorge|sorgen|weiß|weiss|wissen|zögere|zoegere|zögern|zoegern"#,
            want: #"will|möchte|moechte|wollen|brauche|brauchen|braucht"#,
            infinitive: #"$^"#,
            wantThat: #"$^"#,
            ambiguousNegations: [], verbShape: #"$^"#),
        ConfigVetoSyntax(
            lang: .es, shape: .preVerbal,
            negation: #"\b(?:no|nunca|jamás|jamas|tampoco|ni)\s+(?:(?:me|te|lo|la|los|las|le|les|nos|se)\s+){0,2}([a-záéíóúñü]+)"#,
            action: #"sub\w*|baj\w*|cambi\w*|pon|pongas|ponga|pongáis|poner|quit\w*|borr\w*|elimin\w*|activ\w*|desactiv\w*|cancel\w*|apag\w*|encend\w*|enciend\w*|toqu\w*|toca\w*|mov\w*|muev\w*|marc\w*|marqu\w*|aument\w*|reduc\w*|reduz\w*|modific\w*|modifiqu\w*|import\w*|export\w*|renombr\w*|cre[ae]\w*|añad\w*|anad\w*|agreg\w*|deshag\w*|deshac\w*|ajust\w*|actualic\w*|actualiz\w*|reinici\w*|resete\w*|vací\w*|vaci\w*|limpi\w*|fij\w*|establec\w*|configur\w*|suprim\w*|clasific\w*|clasifiqu\w*|asign\w*"#,
            clear: #"quit\w*|borr\w*|elimin\w*|desactiv\w*|cancel\w*|apag\w*|vací\w*|vaci\w*|limpi\w*|suprim\w*"#,
            content: #"anot\w*|apunt\w*|registr\w*|esper\w*"#,
            nonAction: #"olvid\w*|preocup\w*|sé|se|sabes|sabe|sabemos|hay|es|está|esta|estoy|pasa|importa|puedo|puede|creo|entiendo|molest\w*"#,
            want: #"quiero|quiere|queremos|necesito|necesita|necesitamos"#,
            infinitive: #"^\s+(?:(?:me|te|lo|la|los|las|le|les|nos|se)\s+)?([a-záéíóúñü]+(?:ar|er|ir))\b"#,
            wantThat: #"^\s+que\s+(?:(?:me|te|lo|la|los|las|le|les|nos|se)\s+){0,2}([a-záéíóúñü]+)"#,
            ambiguousNegations: ["no"], verbShape: #"^[a-záéíóúñü]{2,}(?:es|as|éis|áis)$"#),
        ConfigVetoSyntax(
            lang: .pt, shape: .preVerbal,
            negation: #"\b(?:não|nao|nunca|jamais|nem)\s+(?:(?:me|te|o|a|os|as|lhe|lhes|nos|se)\s+){0,2}([a-záàâãéêíóôõúç]+)"#,
            action: #"aument\w*|baix\w*|diminu\w*|mud\w*|tir\w*|apag\w*|elimin\w*|desativ\w*|ativ\w*|cancel\w*|deslig\w*|lig\w*|ponh\w*|põ\w*|pus\w*|mex\w*|alter\w*|troqu\w*|troc\w*|mov\w*|marqu\w*|marc\w*|import\w*|export\w*|renome\w*|cri[ae]\w*|adicion\w*|acrescent\w*|desfaç\w*|desfa\w*|ajust\w*|atualiz\w*|edit\w*|reinici\w*|limp\w*|esvazi\w*|transfir\w*|transfer\w*|convert\w*|remov\w*|defin\w*|configur\w*|classific\w*|classifiqu\w*|atribu\w*|suprim\w*|toqu\w*|toc\w*"#,
            clear: #"tir\w*|apag\w*|elimin\w*|desativ\w*|cancel\w*|deslig\w*|remov\w*|limp\w*|esvazi\w*|suprim\w*"#,
            content: #"anot\w*|regist\w*|lanç\w*|lanc\w*|esper\w*"#,
            nonAction: #"esqueç\w*|esquec\w*|preocup\w*|sei|sabe|sabes|sabemos|há|ha|é|e|está|esta|estou|faz|importa|consigo|acho|percebo|entendo|incomod\w*"#,
            want: #"quero|quer|queremos|preciso|precisa|precisamos"#,
            infinitive: #"^\s+(?:(?:me|te|o|a|os|as|lhe|lhes|nos|se)\s+)?([a-záàâãéêíóôõúç]+(?:ar|er|ir|or))\b"#,
            wantThat: #"^\s+que\s+(?:(?:me|te|o|a|os|as|lhe|lhes|nos|se)\s+){0,2}([a-záàâãéêíóôõúç]+)"#,
            ambiguousNegations: [], verbShape: #"$^"#),
    ]

    /// ⭐ 第 8 轮修补（B097 ⑧ 审查第七轮 major A / B）：**一片话的语言证据**（四语半边；英文半边 `AssistantRouterRules.clauseLanguageMarkersEN`，
    /// 读者 `AssistantRouterRules.clauseLanguageEvidence`）—— 两处门控读它：
    ///  · 四语 `cConfigVetoSyntax[].action` 的开放词干只在**同一门语言**的小句里算「一条没被否定的指令」（important / tired / quite / subscriptions /
    ///    definitely / pushed / couple 撞上 import\w* / tir\w* / quit\w* / sub\w* / defin\w* / pus\w* / coup\w*，否决与撤回整个失效）；
    ///  · 德语片⛔ 走「大写 = 专名」（德语名词一律大写：「Mein Fehler」「Nur ein Test」，`AssistantRouterRules.pieceNamesProperNoun`）。
    /// 收的只是**封闭类**：冠词 / 物主与人称代词 / 介词（含缩合）/ 连词 / 系动词 / 否定与几个语气小词。按**整词相等**比（法语的省音 l' / d' / j' …
    /// 按词首比），⛔ 不按子串 ⇒ 进 `shortMarkerBlocks`。⚠️ 跨语言同形的词（de / que / la / le / en / se / te / tu / o / das / da / es / nos …）在几门语言里
    /// 各登记一次（「说不出是哪门语言」时一律宽）；与英文同形的词（a / as / do / no / me / in / on / an / am / um / so / was / will …）⛔ 收：
    /// 它们出现在一句英文里不说明这句话是四语的哪一门；德语那一格也⛔ 收 mal / ja（西葡的 mal「不好」、葡语口语不带音符的 ja「已经」）。
    static let cClauseLanguageMarkers = LexiconBlock(
        fr: ["le", "la", "les", "un", "une", "du", "des", "de", "mon", "ma", "mes", "ton", "ta", "tes", "sa", "ses", "ce", "cet", "cette", "ces",
             "je", "tu", "il", "elle", "nous", "vous", "te", "se", "ne", "pas", "et", "est", "c'est", "ça", "à", "au", "aux", "pour", "avec", "sur",
             "dans", "chez", "qui", "que", "mais", "ou", "en", "l'", "d'", "j'", "n'", "m'", "t'", "s'", "c'", "qu'"],
        de: ["der", "die", "das", "den", "dem", "des", "ein", "eine", "einen", "einem", "einer", "mein", "meine", "meinen", "meinem", "meiner",
             "dein", "deine", "ich", "du", "wir", "ihr", "sie", "es", "mich", "dich", "mir", "dir", "nicht", "kein", "keine", "und", "oder", "aber",
             "ist", "war", "auf", "aus", "mit", "für", "fuer", "zu", "von", "vom", "zum", "zur", "im", "doch", "nur", "bitte", "nein",
             "schon", "noch", "auch", "da"],
        es: ["el", "los", "las", "la", "le", "les", "lo", "un", "una", "unos", "unas", "mi", "mis", "tu", "tus", "su", "sus", "yo", "te", "se", "nos",
             "y", "o", "es", "está", "esta", "estoy", "con", "para", "por", "del", "al", "de", "en", "que", "eso", "esto"],
        pt: ["o", "os", "uma", "meu", "minha", "meus", "minhas", "teu", "tua", "seu", "sua", "eu", "tu", "te", "se", "nos", "não", "nao", "e", "é",
             "está", "esta", "estou", "com", "para", "por", "da", "das", "dos", "na", "nas", "ao", "aos", "à", "às", "em", "de", "que", "isso",
             "isto", "mas"])

    /// ⭐ B097 ①（2026-10-19 assistant-1；同日审查修补补齐）：**收入句形状的四语半边**（读者 `LedgerSentenceRules.mentionsIncomeShape`，中英两半与
    /// 各族的碑在 `LedgerSentenceRules.incomeShapePatterns`）。⚠️ 是正则不是词块（语序本身就是判据），所以不进 `allBlocks`；
    /// 每门语言至少一条由 `IncomeShapeTests.fourLanguageShapesAreDeclared` 钉着。正则跑在 `LedgerSentenceRules.spacedNormalize` 之后
    /// （小写、弯撇号折直），大小写不敏感。
    /// 收的族：① 角色是主语 + 付钱动词（隔着宾语或紧挨着跟一个数）；② 被动「payé par le client」；③ 「从角色那儿收到」；
    /// ④（审查修补）**与格的「我」+ 付钱 / 给钱 / 转账动词 + 数，⛔ 不限主语**（照英文 ② 型「sent / paid … me + 数」）：「Bastien m'a viré 30 €」
    /// 「Meine Oma hat mir 50 € geschenkt」「Lucía me ha mandado 20 €」「O Gonçalo transferiu-me 35 €」「Me pagaron 90 €」「Pagaram-me 150 €」；
    /// 与格被动（「m'a été versée」「Mir wurden 2.450 € gutgeschrieben」「Me fueron abonados」「Foram-me pagos」）与无施事被动
    /// （「j'ai été payé 180 €」「wurde ich mit 220 € bezahlt」）同族。
    /// ⚠️ 被动 / 收到两族⛔ 不收银行（banque / Bank / banco —— 「par virement bancaire」「vom Bankautomat」是付款方式 / 取现）。
    /// ⚠️ 角色在**宾语位**不算（「j'ai payé le client 450 €」「ich habe dem Kunden 450 € überwiesen」「le pagué al cliente 450 €」
    ///    「paguei ao cliente 450 €」）—— ④ 要的是**与格的我**（m' / me / mir / -me），⛔ 不是「句子里出现了 client」。
    /// ⚠️ ④ 的反向护栏（每条对着一句支出，`IncomeShapeTests` 钉着）：给钱类动词（donné / offert / gegeben / geschenkt / dio / regaló / deu /
    ///    ofereceu）要**数紧跟在与格后面**（中间只许「une prime de / un chèque de / einen Bonus von …」这类钱的名词）——「Le serveur m'a donné
    ///    un ticket de 30 €」「Der Kellner hat mir die Rechnung über 30 € gegeben」「me dio el ticket de 30 €」⛔ 不算；
    ///    费用类动词（coûté / facturé / berechnet / cobró / custou / cobrou）与借出（prêté / geliehen / prestó / emprestou）一个都不收；
    ///    西葡第一人称反身（「me pagué un capricho」「me di un capricho」「me pago el gimnasio」）⛔ 不收（只收第三人称 / 复数与复合时态）；
    ///    还款 / 退款词根（rembours / zurück / devolv / de volta）整句跳过（同中英）。
    static let sIncomeShapePatterns: [(lang: AssistantLexiconLanguage, pattern: String)] = [
        // —— fr
        // ① 角色是主语 + 付钱动词。⚠️ 审查修补：⛔ 不收 envoyé（「Le client m'a envoyé la facture de 450 €」是寄来一张账单，不是钱进来）。
        (.fr, #"(?<![a-zà-ÿ'])(?:(?:le|la|les|l'|mon|ma|mes|notre|nos)\s*)?(?:clients?|clientes?|employeur|patronne|patron|boîte|boite|entreprise|société|societe|locataires?|parents|mère|mere|père|pere|maman|papa|banque|grands-parents|grand-mère|grand-mere|grand-père|grand-pere)\s+(?:m'|nous\s+|me\s+)?(?:a|ont|avait|avaient|vient de|viennent de)\s+(?:(?:enfin|déjà|deja|bien|finalement|aussi)\s+)*(?:me\s+|m')?(?:payé|paye|payée|payee|réglé|regle|réglée|reglee|versé|verse|viré|vire|transféré|transfere)\b"#),
        (.fr, #"\b(?:payée?s?|payee?s?|réglée?s?|reglee?s?|versée?s?|virée?s?|viree?s?)\s+par\s+(?:le|la|les|l'|mon|ma|mes|notre)\s*(?:clients?|clientes?|employeur|patronne|patron|boîte|boite|entreprise|société|societe|locataires?|parents|mère|mere|père|pere|maman|papa)\b"#),
        (.fr, #"\b(?:reçu|recu|touché|touche|encaissé|encaisse)\b[^.;!?]{0,40}?\b(?:du|des|de la|de l'|de mon|de ma|de mes|de notre)\s*(?:clients?|clientes?|employeur|patronne|patron|boîte|boite|entreprise|société|societe|locataires?|parents|mère|mere|père|pere|maman|papa)\b"#),
        // ④a 与格的我 + **付钱 / 转账**动词（只有钱一个义项），数在后面（同一小句）。
        (.fr, #"(?:\bm'|\bme\s+)(?:a|ont|avait|avaient|aura)\s+(?:(?:enfin|déjà|deja|bien|aussi|encore|finalement|tout de suite)\s+)*(?:payé|paye|payée|payee|versé|verse|versée|viré|vire|virée|transféré|transfere|réglé|regle)\b[^.;!?]{0,40}?\d"#),
        (.fr, #"\b(?:vient|viennent|venait)\s+de\s+me\s+(?:payer|virer|verser|transférer|transferer|régler|regler)\b[^.;!?]{0,40}?\d"#),
        // ④b 与格的我 + **给 / 寄**类动词（donné / offert / envoyé —— 也给东西、寄账单）：数要**紧跟**在动词后面（中间只许钱的名词）。
        (.fr, #"(?:\bm'|\bme\s+)(?:a|ont|avait|avaient)\s+(?:(?:enfin|déjà|deja|aussi|encore)\s+)*(?:donné|donne|offert|envoyé|envoye|filé|file|refilé|refile)\s+(?:(?:une?|des|mes|ses|un petit|une petite)\s+)?(?:(?:prime|bonus|chèque|cheque|billet|virement|enveloppe|étrenne|etrenne)s?\s+(?:de|d')\s*)?[€£$]?\s*\d"#),
        (.fr, #"\b(?:vient|viennent|venait)\s+de\s+me\s+(?:donner|offrir|envoyer)\s+[€£$]?\s*\d"#),
        (.fr, #"\d[^.;!?]{0,30}?\bm'(?:a|ont)\s+rapporté\b"#),
        // ④c 与格被动 / 无施事被动。
        (.fr, #"\bm'(?:a|ont)\s+été\s+(?:versée?s?|payée?s?|virée?s?|réglée?s?|transférée?s?)\b"#),
        (.fr, #"\b(?:j'ai|on a|nous avons)\s+été\s+(?:payée?s?|réglée?s?)\b[^.;!?]{0,40}?\d"#),
        // —— de
        // ① ⚠️ 审查修补：⛔ 不收 geschickt（「Der Kunde hat mir die Rechnung geschickt」是寄账单）；「haben mir 100 € geschickt」由 ④b 接。
        (.de, #"(?<![a-zäöüß])(?:(?:der|die|das|mein|meine|meinem|meiner|unser|unsere)\s+)?(?:kunden?|kundin|arbeitgeber|chefin|chef|firma|mieterin|mieter|eltern|mutter|vater|mama|papa|oma|opa|bank|auftraggeberin|auftraggeber)\s+(?:hat|haben|hatte|hatten)\b(?:(?!\b(?:ich|wir|dann|aber)\b)[^.;!?]){0,60}?\b(?:bezahlt|gezahlt|überwiesen|ueberwiesen|beglichen|ausgezahlt)\b"#),
        (.de, #"(?<![a-zäöüß])(?:(?:der|die|das|mein|meine|meinem|meiner|unser|unsere)\s+)?(?:kunden?|kundin|arbeitgeber|chefin|chef|firma|mieterin|mieter|eltern|mutter|vater|mama|papa|oma|opa|bank|auftraggeberin|auftraggeber)\s+(?:zahlte|bezahlte|überwies|ueberwies|beglich)\b"#),
        (.de, #"\bvo[nm]\s+(?:(?:der|dem|den|meinem|meiner|unserem|unserer)\s+)?(?:kunden?|kundin|arbeitgeber|chefin|chef|firma|mieterin|mieter|eltern|mutter|vater|mama|papa|oma|opa|auftraggeberin|auftraggeber)\b[^.;!?]{0,40}?\b(?:bezahlt|gezahlt|überwiesen|ueberwiesen|beglichen|erhalten|bekommen|gekriegt|kassiert)\b"#),
        (.de, #"\b(?:bezahlt|gezahlt|überwiesen|ueberwiesen|beglichen|erhalten|bekommen|gekriegt|kassiert)\s+vo[nm]\s+(?:(?:der|dem|den|meinem|meiner|unserem|unserer)\s+)?(?:kunden?|kundin|arbeitgeber|chefin|chef|firma|mieterin|mieter|eltern|mutter|vater|mama|papa|oma|opa|auftraggeberin|auftraggeber)\b"#),
        // ④a 与格 mir + 付钱 / 转账分词（数在两者之间或之后；⛔ 第一人称「habe mir」不收）。
        (.de, #"\b(?:hat|haben|hatte|hatten)\s+mir\b[^.;!?]{0,60}?\b(?:gezahlt|bezahlt|überwiesen|ueberwiesen|ausgezahlt)\b"#),
        (.de, #"\b(?:zahlt|zahlen|überweist|ueberweist|überweisen|ueberweisen)\s+mir\b[^.;!?]{0,40}?\d"#),
        // ④b 给 / 寄类（gegeben / geschenkt / geschickt / zugeschickt / zugesteckt）：数紧跟在 mir 后面。
        (.de, #"\b(?:hat|haben|hatte|hatten)\s+mir\s+(?:(?:noch|schon|einfach|mal|heute|gestern|endlich|bar)\s+)*[€£$]?\s*\d[^.;!?]{0,40}?\b(?:geschenkt|gegeben|geschickt|zugeschickt|zugesteckt)\b"#),
        (.de, #"\b(?:gibt|geben|schenkt|schenken|schickt|schicken)\s+mir\s+(?:(?:noch|schon|einfach|mal|heute|gestern|endlich|bar)\s+)*[€£$]?\s*\d"#),
        // ④c 与格被动 / 无施事被动。
        (.de, #"\bmir\s+(?:wurden|wurde|sind|ist)\b[^.;!?]{0,40}?\b(?:gutgeschrieben|überwiesen|ueberwiesen|ausgezahlt|gezahlt|bezahlt|zugesteckt|geschenkt)\b"#),
        (.de, #"\b(?:wurde|wurden)\s+ich\b[^.;!?]{0,40}?\b(?:bezahlt|ausgezahlt|entlohnt|vergütet|verguetet)\b|\bich\s+(?:wurde|bin)\b[^.;!?]{0,40}?\b(?:bezahlt|ausgezahlt|entlohnt|vergütet|verguetet)\b"#),
        // —— es
        // ① ⚠️ 审查修补：⛔ 不收 mandó / envió（「El cliente me mandó la factura」是寄账单）；「me mandaron 200 €」由 ④b 接。
        (.es, #"(?<![a-záéíóúñü])(?:(?:el|la|los|las|mi|mis|nuestro|nuestra)\s+)?(?:clientes?|clienta|jefe|jefa|empresa|empleador|inquilin[oa]s?|padres|madre|padre|mamá|mama|papá|papa|banco|abuel[oa]s?)\s+(?:(?:me|nos|ya|por fin|finalmente|también|tambien)\s+)*(?:pagó|pago|ha pagado|han pagado|pagaron|transfirió|transfirio|ha transferido|han transferido|transfirieron|ingresó|ingreso|ha ingresado|ingresaron|abonó|saldó|liquidó|liquido)\b"#),
        (.es, #"\b(?:me|nos)\s+(?:pagó|pago|pagaron|ha pagado|han pagado|transfirió|transfirio|transfirieron|ha transferido|ingresó|ingreso|ingresaron)\s+(?:el|la|mi|los|las)\s+(?:clientes?|clienta|jefe|jefa|empresa|empleador|inquilin[oa]s?|padres|madre|padre|mamá|mama|papá|papa|abuel[oa]s?)\b"#),
        (.es, #"\b(?:pagad[oa]s?|abonad[oa]s?|transferid[oa]s?|liquidad[oa]s?)\s+por\s+(?:el|la|los|las|mi|mis|nuestro|nuestra)\s+(?:clientes?|clienta|jefe|jefa|empresa|empleador|inquilin[oa]s?|padres|madre|padre|mamá|mama|papá|papa|abuel[oa]s?)\b"#),
        (.es, #"\b(?:recibí|recibi|cobré|cobre|me llegaron|me llegó|me llego|me ingresaron)\b[^.;!?]{0,40}?\b(?:del|de la|de los|de las|de mi|de mis)\s+(?:clientes?|clienta|jefe|jefa|empresa|empleador|inquilin[oa]s?|padres|madre|padre|mamá|mama|papá|papa|abuel[oa]s?)\b"#),
        // ④a 与格的 me + 付钱 / 转账（第三人称 / 复数 / 复合时态；⛔ 第一人称 pagué / pago / ingreso …）。
        (.es, #"\bme\s+(?:ha|han|había|habian|habían|habia)\s+(?:(?:ya|por fin)\s+)?(?:pagado|transferido|ingresado|abonado|hecho un bizum de)\b[^.;!?]{0,40}?\d"#),
        (.es, #"\bme\s+(?:pagó|pagaron|transfirió|transfirio|transfirieron|ingresó|ingresaron|abonó|abonaron|paga|pagan|transfiere|transfieren|ingresa|ingresan)\b[^.;!?]{0,40}?\d"#),
        // ④b 给 / 寄 / 到类（dado / regalado / mandado / enviado / llegó …）：数紧跟在动词后面（「Me llegó el paquete, el envío costó 4,50 €」⛔ 不算）。
        (.es, #"\bme\s+(?:(?:ha|han)\s+(?:dado|regalado|mandado|enviado|pasado)|dio|dieron|regaló|regalaron|mandó|mandaron|envió|enviaron|llegaron|llegó|da|dan|regala|regalan|manda|mandan|envía|envían)\s+(?:(?:un|una|unos|unas)\s+)?(?:(?:bonus|bono|extra|paga extra|propina)\s+de\s+)?[€£$]?\s*\d"#),
        // ④c 与格被动。
        (.es, #"\bme\s+(?:fueron|fue|han sido|ha sido)\s+(?:abonad[oa]s?|pagad[oa]s?|ingresad[oa]s?|transferid[oa]s?)\b"#),
        // —— pt
        // ① ⚠️ 审查修补：⛔ 不收 mandou / enviou（寄账单）；「mandaram-me 200 €」由 ④b 接。
        (.pt, #"(?<![a-záàâãéêíóôõúç])(?:(?:o|a|os|as|meu|minha|meus|minhas|nosso|nossa)\s+)?(?:clientes?|chefe|patrão|patrao|empresa|empregador|inquilin[oa]s?|pais|mãe|mae|pai|banco|avó|avô|avo)\s+(?:(?:me|já|ja|finalmente|também|tambem)\s+)*(?:pagou|pagaram|transferiu|transferiram|depositou|depositaram|liquidou|liquidaram)(?:-me)?\b"#),
        (.pt, #"\b(?:pag[oa]s?|liquidad[oa]s?|transferid[oa]s?)\s+(?:pelo|pela|pelos|pelas)\s+(?:(?:meu|minha)\s+)?(?:clientes?|chefe|patrão|patrao|empresa|empregador|inquilin[oa]s?|pais|mãe|mae|pai|avó|avô|avo)\b"#),
        (.pt, #"\b(?:recebi|cobrei)\b[^.;!?]{0,40}?\b(?:do|da|dos|das|de)\s+(?:(?:meu|minha|meus|minhas)\s+)?(?:clientes?|chefe|patrão|patrao|empresa|empregador|inquilin[oa]s?|pais|mãe|mae|pai|avó|avô|avo)\b"#),
        // ④a 与格（后置 -me 与前置 me）+ 付钱 / 转账。
        (.pt, #"\b(?:pagou|pagaram|transferiu|transferiram|depositou|depositaram|paga|pagam|transfere|transferem)-me\b[^.;!?]{0,40}?\d"#),
        (.pt, #"\bme\s+(?:pagou|pagaram|transferiu|transferiram|depositou|depositaram|fez um mbway de|fizeram um mbway de)\b[^.;!?]{0,40}?\d"#),
        // ④b 给 / 寄类：数紧跟在动词后面。
        (.pt, #"\b(?:deu-me|deram-me|ofereceu-me|ofereceram-me|mandou-me|mandaram-me|enviou-me|enviaram-me|dá-me|dão-me|manda-me|mandam-me|me\s+(?:deu|deram|ofereceu|ofereceram|mandou|mandaram|enviou|enviaram))\s+(?:(?:um|uma)\s+)?(?:(?:bónus|bonus|prémio|premio|extra|gorjeta)\s+de\s+)?[€£$]?\s*\d"#),
        // ④c 与格被动。
        (.pt, #"\b(?:foram-me|foi-me)\s+(?:pag[oa]s?|transferid[oa]s?|depositad[oa]s?|dad[oa]s?)\b"#),
    ]

    // MARK: - 9. 多轮（`AssistantThreadRules`）
    //
    // ⚠️ 话题词表按话题分块 —— 每个话题四语都要有词（`everyTopicIsSixLingual` 会红）。

    static let tTopicBudget = LexiconBlock(
        fr: ["budget mensuel"], de: ["monatsbudget"],
        es: ["presupuesto"], pt: ["orçamento", "orcamento"])
    static let tTopicSavingsGoal = LexiconBlock(
        fr: ["objectif d'épargne"], de: ["sparziel"],
        es: ["objetivo de ahorro",
             "meta de ahorro"], pt: ["objetivo de poupança", "meta de poupança"])
    static let tTopicMonthPeriod = LexiconBlock(
        fr: ["cycle mensuel", "période de facturation", "jour de paie"],
        de: ["monatszyklus", "abrechnungszeitraum", "zahltag"],
        es: ["ciclo mensual", "periodo de facturación", "día de pago"],
        pt: ["ciclo mensal", "período de faturação", "dia de pagamento"])
    static let tTopicHomeCurrency = LexiconBlock(
        fr: ["devise", "taux de change"], de: ["währung", "waehrung", "wechselkurs"],
        es: ["moneda", "divisa", "tipo de cambio"], pt: ["moeda", "taxa de câmbio"])
    static let tTopicAppLanguage = LexiconBlock(
        fr: ["langue"], de: ["sprache"], es: ["idioma"], pt: ["idioma"])
    static let tTopicCategory = LexiconBlock(
        fr: ["catégorie", "categorie"], de: ["kategorie"],
        es: ["categoría", "categoria"], pt: ["categoria"])
    static let tTopicRule = LexiconBlock(
        fr: ["règle", "regle"], de: ["regel"], es: ["regla"], pt: ["regra"])
    static let tTopicRecurring = LexiconBlock(
        fr: ["abonnement", "récurrent"], de: ["dauerauftrag", "abonnement"],
        es: ["suscripción", "recurrente"], pt: ["subscrição", "assinatura", "recorrente"])
    static let tTopicAppLock = LexiconBlock(
        fr: ["verrouillage"], de: ["app-sperre", "sperre"],
        es: ["bloqueo"], pt: ["bloqueio"])
    static let tTopicModule = LexiconBlock(
        fr: ["module", "bibliothèque de fonctions"], de: ["modul", "funktionsbibliothek"],
        es: ["módulo", "modulo", "biblioteca de funciones"],
        pt: ["módulo", "biblioteca de funções"])
    static let tTopicDisplay = LexiconBlock(
        fr: ["flou", "compact", "densité"], de: ["unschärfe", "kompakt", "dichte"],
        es: ["desenfoque", "compacto", "densidad"], pt: ["desfoque", "compacto", "densidade"])

    /// 刷卡记账回执那个话题（2026-08-31）。⚠️ 它**自成一个话题**，⛔ 没并进 `tTopicDisplay`：
    /// 「显示」说的是 App 屏幕上长什么样，这一条说的是快捷指令那头弹不弹一句话，
    /// 并进去会让「那个也关了吧」这句跟进在两件事之间乱指。
    /// ⚠️ 四语一律用「确认」那一族（屏幕上印的就是它）——⛔ 不用 reçu / Quittung /
    /// recibo：那几个词在本 App 里已经归**纸质小票**（截图记账那条路），撞了。
    static let tTopicWalletReceipt = LexiconBlock(
        fr: ["confirmation"], de: ["bestätigung", "bestaetigung"],
        es: ["confirmación", "confirmacion"], pt: ["confirmação", "confirmacao"])

    /// 回顾 AI 短评那个话题（2026-09-01 B1-06）。⚠️ 词源是这个 App 自己的四语界面
    /// （「回顾 AI 短评」= `Mot de fin par l’IA` / `KI-Schlusswort im Rückblick` /
    /// `Nota final de la IA` / `Nota final da IA`）。
    /// ⛔⛔ **法语裸的 `commentaire` 一个不收**：`verbTeach` 收了裸的 `comment` 且
    /// **命中即定案** —— 收了它「plus de commentaire IA」会被判成问路（碑在 domain 块 fr 那一段）。
    static let tTopicReviewRemark = LexiconBlock(
        fr: ["mot de fin"], de: ["schlusswort"],
        es: ["nota final"], pt: ["nota final"])

    /// 回顾本身那个话题（2026-09-01 B1-08）。⚠️ **必须排在 `reviewRemark` 之后**
    /// （宽的那条在前会把「回顾里别写短评了」整句判成「在说回顾」）——顺序写在 `topics` 表上。
    static let tTopicReview = LexiconBlock(
        fr: ["rétrospective", "retrospective"], de: ["rückblick", "rueckblick"],
        es: ["resumen", "resúmenes", "resumenes"],
        pt: ["retrospetiva", "retrospectiva"])

    /// 极速记账那条链路的配置（快捷指令链接 + 诊断面包屑，2026-09-01 B1-09 / B1-10）。
    /// ⚠️ 收的是 iOS「快捷指令」在各语言里的名字 + 这个 App 设置页那一行的名字
    /// （`Diagnostics` / `Diagnose` / `Diagnóstico`）。⛔ 裸的「链接」「记录」一个不收。
    static let tTopicSmartLedgerSetup = LexiconBlock(
        fr: ["raccourci", "diagnostic"], de: ["kurzbefehl", "diagnose"],
        es: ["atajo", "diagnóstico", "diagnostico"],
        pt: ["atalho", "diagnóstico", "diagnostico"])

    /// 导出那个话题（W2）。⚠️ ⛔ 裸的「备份」四语一个不收（同 `capExportLedger`）。
    /// 功能库那四张概念卡（2026-09-01 波 2 · B2-01）。⚠️ 收的是**卡名**，
    /// ⛔ 裸的通用词一个不收（同 `tTopicModule` 那条判据）。
    static let tTopicConceptCard = LexiconBlock(
        fr: ["poches", "avec les autres"],
        de: ["taschen", "mit anderen"],
        es: ["bolsillos", "con otros"],
        pt: ["bolsos", "com outros"])

    /// 导入（2026-09-01 波 2 · B2-07）。⚠️ ⛔ 裸的「备份」四语一个不收 ——
    /// 那个词与 `tTopicExport` 两边都沾（逐字照 `capImportLedger` 那条）。
    static let tTopicImport = LexiconBlock(
        fr: ["importer", "restaurer"],
        de: ["importieren", "wiederherstellen"],
        es: ["importar", "restaurar"],
        pt: ["importar", "restaurar"])

    static let tTopicExport = LexiconBlock(
        fr: ["exporte", "exporter", "tableur"], de: ["exportiere", "exportieren", "tabelle"],
        es: ["exporta", "exportar", "hoja de cálculo"],
        pt: ["exporta", "exportar", "folha de cálculo"])

    /// 「算了」（⚠️ 按**整句相等**判，⛔ 不按子串 —— 原表纪律）。
    static let tDismiss = LexiconBlock(
        fr: ["annuler", "laisse tomber", "peu importe", "non merci", "arrête"],
        de: ["abbrechen", "vergiss es", "egal", "nein danke", "lass es"],
        es: ["cancelar", "déjalo", "dejalo", "olvídalo", "olvidalo", "no gracias"],
        pt: ["cancelar", "deixa", "esquece", "não obrigado", "nao obrigado"])

    /// 「撤销刚才那个」（同样整句相等）。⚠️ 与 `tDismiss` **不许有交集**（有测试钉着）。
    static let tUndo = LexiconBlock(
        fr: ["annule ça", "annule ca", "reviens en arrière", "rétablis"],
        de: ["rückgängig", "rueckgaengig", "mach das rückgängig", "zurücksetzen"],
        es: ["deshacer", "deshaz eso", "vuelve atrás", "vuelve atras"],
        pt: ["anular", "anula isso", "desfazer", "volta atrás"])

    /// 挂起态的整句礼貌回应，不构成保存或改值授权。
    static let tPoliteAcknowledgements = LexiconBlock(
        fr: ["merci pour ton aide", "merci pour votre aide", "merci pour l'aide", "très bien", "tres bien"],
        de: ["danke für die übersicht", "danke fuer die uebersicht", "danke für deine hilfe", "danke fuer deine hilfe"],
        es: ["qué bien", "que bien", "gracias por tu ayuda", "muchas gracias por la ayuda"],
        pt: ["está bem", "esta bem", "obrigado pela ajuda", "obrigada pela ajuda", "muito bem"])

    /// 「这笔分给谁？」面前**不是一份名单**的一整句（2026-09-21，§7-103 ④）。
    ///
    /// ⚠️ 与 `tDismiss` / `tUndo` / `tSplitNamesWait` 三张表**两两不许有交集**（有测试钉着）。
    /// ⚠️ 按**整句相等**判（走 `matchesPhrase`，同 `tDismiss`）⇒ 它在 `shortMarkerBlocks` 里。
    /// ⛔ **不进切段器**：那边只判形状、⛔ 一个措辞都不认（碑在 `LedgerSentenceRules.splitNames`）。
    /// ⭐ 收的是用户**打给助手**的口语（省略句 / 祈使），⛔ 不受 App 文案那条四语称呼档位纪律管
    ///   —— 这几个字不是 App 说给用户听的话。
    /// ⚠️ 四族：应答 / 谢谢 / 不用·没人·不知道 / 办完了（最后一族是「我自己记过了」，
    ///   落点与回绝同一个：撤问句、卡留着、零写入）。
    static let tSplitNamesNonAnswer = LexiconBlock(
        fr: ["d'accord", "dac", "oui", "ouais", "entendu", "parfait", "ça marche", "ca marche",
             "pas de souci", "pas de problème", "merci", "merci beaucoup", "non", "pas besoin",
             "personne", "juste moi", "je sais pas", "je ne sais pas", "aucune idée",
             "c'est fait", "déjà fait", "deja fait", "c'est bon"],
        de: ["ja", "passt", "alles klar", "klar", "gut", "verstanden", "kein problem", "alles gut",
             "danke", "danke schön", "vielen dank", "nein", "nicht nötig", "niemand", "keiner",
             "nur ich", "keine ahnung", "weiß nicht", "weiss nicht",
             "erledigt", "schon erledigt", "fertig"],
        es: ["vale", "sí", "si", "claro", "de acuerdo", "perfecto", "entendido", "sin problema",
             "no pasa nada", "gracias", "muchas gracias", "no", "no hace falta", "nadie",
             "solo yo", "sólo yo", "no sé", "no se", "ni idea", "ya está", "ya esta", "hecho"],
        pt: ["tá", "ta", "tá bom", "ta bom", "sim", "beleza", "certo", "combinado", "entendi",
             "sem problema", "obrigado", "obrigada", "valeu", "não", "nao", "não precisa",
             "nao precisa", "ninguém", "ninguem", "só eu", "so eu", "não sei", "nao sei",
             "sei lá", "sei la", "já está", "ja esta", "feito", "já anotei", "ja anotei"])

    /// 「等一下，我去拿名单」（2026-09-21）。⚠️ 与上面那张分成两块的**唯一**理由是落点不同：
    /// 这一族是一句承诺、⛔ 不是回绝 ⇒ 问句必须留在屏上（`AssistantFollowUp.draftNamesLater`）。
    /// ⚠️ 同样整句相等、同样在 `shortMarkerBlocks` 里、同样⛔ 不进切段器。
    static let tSplitNamesWait = LexiconBlock(
        fr: ["attends", "attendez", "un moment", "une seconde", "un instant", "une minute",
             "plus tard", "pas encore", "je vérifie", "je verifie"],
        de: ["warte", "moment", "einen moment", "sekunde", "eine minute", "später", "spaeter",
             "gleich", "noch nicht", "ich schaue"],
        es: ["espera", "un momento", "un segundo", "un minuto", "luego", "más tarde", "mas tarde",
             "todavía no", "todavia no", "déjame ver", "dejame ver"],
        pt: ["espera", "espera aí", "espera ai", "um momento", "um segundo", "um minuto",
             "depois", "mais tarde", "ainda não", "ainda nao", "deixa ver"])

    /// 草稿的四个格子。
    static let tDraftDate = LexiconBlock(
        fr: ["date", "le jour"], de: ["datum", "der tag"],
        es: ["fecha", "el día"], pt: ["data", "o dia"])
    static let tDraftCategory = LexiconBlock(
        fr: ["catégorie", "categorie"], de: ["kategorie"],
        es: ["categoría", "categoria"], pt: ["categoria"])
    static let tDraftMerchant = LexiconBlock(
        fr: ["commerçant", "commercant", "nom du magasin"],
        de: ["händler", "haendler", "name des ladens"],
        es: ["comercio", "nombre de la tienda"], pt: ["comerciante", "nome da loja"])
    static let tDraftAmount = LexiconBlock(
        fr: ["montant", "prix"], de: ["betrag", "preis"],
        es: ["importe", "precio"], pt: ["montante", "valor", "preço", "preco"])

    /// 「把它改成 X」这一族的动作词（⛔ 只在挂起在场时读它）。
    static let tAmendVerbs = LexiconBlock(
        fr: ["change en", "mets à", "mets le à", "plutôt", "plutot"],
        de: ["ändere auf", "setze auf", "stattdessen", "lieber"],
        es: ["cámbialo a", "cambialo a", "ponlo en", "mejor"],
        pt: ["muda para", "põe em", "poe em", "antes"])

    /// 残余闸要剪掉的「没有内容的字」。
    /// ⭐ `shortMarkerBlocks` 之一：这张表只在残余闸里当剪刀用。⛔ 名词一个不收。
    /// ⚠️ 剪得多 ⇒ 更容易被判成「跟进」，而本仓的纪律是「宁可读成新话题」——
    ///    所以这里**只收冠词、代词、系动词与那几个动作词**，⛔ 不收单字母。
    static let tFillerWords = LexiconBlock(
        fr: ["le", "la", "les", "une", "des", "mets", "mettre", "change", "changer",
             "en", "et", "pour", "ça", "ca", "cest", "plutôt", "plutot", "stp"],
        de: ["der", "die", "das", "den", "ein", "eine", "auf", "und", "bitte",
             "mach", "setze", "ändere", "stattdessen", "es",
             // ⚠️ 「am 5.」这种答法（`Abrechnungszeitraum … am Tag …` 的自然回答）
             //    剪掉序数之后还剩一个 `am` —— 探针当场打出来的。
             "am", "vom", "ab"],
        es: ["el", "la", "los", "las", "un", "una", "por", "favor", "pon", "cambia",
             "mejor", "eso", "esto", "en", "de"],
        pt: ["os", "as", "um", "uma", "por", "favor", "põe", "poe", "muda",
             "antes", "isso", "isto", "em", "para"])


    // MARK: 四语改账闭集补齐（只扩表，不改范围和否决优先级）

    static let eTrailingScopeMarkers = LexiconBlock(
        fr: ["ces dépenses", "ces transactions", "ces écritures", "cette dépense", "cette transaction"],
        de: ["diese buchungen", "diese einträge", "diesen eintrag", "diese buchung"],
        es: ["esos gastos", "estos gastos", "esas transacciones", "esos movimientos", "ese gasto"],
        pt: ["essas despesas", "estas despesas", "esses lançamentos", "esses movimentos", "essa despesa"])

    static let eDeicticPhrases = LexiconBlock(
        fr: ["ces dépenses", "ces transactions", "cette dépense", "cette transaction", "celles-ci", "celles-là"],
        de: ["diese buchungen", "jene buchungen", "diese einträge", "diese buchung", "dieser eintrag"],
        es: ["estos gastos", "esos gastos", "estas transacciones", "esos movimientos", "este gasto", "ese gasto"],
        pt: ["estas despesas", "essas despesas", "estes lançamentos", "esses lançamentos", "esta despesa", "essa despesa"])

    static let eMerchantStopwords = LexiconBlock(
        fr: ["gros", "grosse", "grosses", "grand", "grands", "grandes", "petit", "petits", "petites", "ancien", "anciens", "anciennes", "récent", "récents", "récentes", "cher", "chers", "chères"],
        de: ["groß", "große", "großen", "gross", "grosse", "grossen", "klein", "kleine", "kleinen", "alt", "alte", "alten", "neu", "neue", "neuen", "teuer", "teure", "teuren", "billig", "billige", "billigen"],
        es: ["grande", "grandes", "pequeño", "pequeños", "pequeñas", "antiguo", "antiguos", "antiguas", "reciente", "recientes", "caro", "caros", "caras", "barato", "baratos", "baratas"],
        pt: ["grande", "grandes", "pequeno", "pequenos", "pequenas", "antigo", "antigos", "antigas", "recente", "recentes", "caro", "caros", "caras", "barato", "baratos", "baratas"])

    static let eReceiptDeicticWords = LexiconBlock(
        fr: ["je viens d'enregistrer", "je viens de noter", "juste enregistré", "juste enregistre"],
        de: ["gerade erfasst", "eben eingetragen", "gerade gespeichert"],
        es: ["acabo de registrar", "acabo de anotar", "recién registrado", "recien registrado"],
        pt: ["acabei de registar", "acabei de registrar", "acabei de anotar", "agora mesmo registei"])

    static let eLeadingPredicateMarkers = LexiconBlock(
        fr: ["a seulement remboursé", "a seulement rembourse", "a seulement rendu"],
        de: ["hat nur erstattet", "hat nur zurückgezahlt", "hat nur zurueckgezahlt", "hat nur zurückbekommen", "hat nur zurueckbekommen"],
        es: ["solo reembolsó", "solo reembolso", "solo devolvió", "solo devolvio"],
        pt: ["apenas reembolsou", "só reembolsou", "so reembolsou", "apenas devolveu"])

    static let eLeadingSubjectPronouns = LexiconBlock(
        fr: ["il", "elle", "ils", "elles", "nous", "vous", "je", "tu", "on", "quelqu'un", "personne", "tout le monde"],
        de: ["er", "sie", "es", "wir", "ich", "du", "ihr", "jemand", "niemand", "alle"],
        es: ["él", "ella", "ellos", "ellas", "nosotros", "nosotras", "vosotros", "vosotras", "usted", "ustedes", "yo", "tú", "alguien", "nadie", "todos"],
        pt: ["ele", "ela", "eles", "elas", "nós", "nos", "você", "voce", "vocês", "voces", "eu", "tu", "alguém", "alguem", "ninguém", "ninguem", "todos"])

    static let eReceiptMerchantPatterns = LexiconBlock(
        fr: [#"(?<![\p{L}\p{N}])(?:cette|la dernière|la derniere)\s+(?:dépense|depense|transaction|écriture|ecriture)\s+(?:chez|de)\s+([^,;!?\n]{1,80}?)(?=\s+que\s+(?:je|j')|[,;!?]|$)"#, #"(?<![\p{L}\p{N}])(?:cette|la dernière|la derniere)\s+([^,;!?\n]{1,80}?)\s+(?:transaction|écriture|ecriture)(?![\p{L}\p{N}])"#],
        de: [#"(?<![\p{L}\p{N}])(?:diese|die letzte)\s+buchung\s+(?:bei|von)\s+([^,;!?\n]{1,80}?)(?=\s+die\s+ich|[,;!?]|$)"#, #"(?<![\p{L}\p{N}])(?:diese|die letzte)\s+([^,;!?\n]{1,80}?)\s*[- ]\s*(?:buchung|transaktion)(?![\p{L}\p{N}])"#],
        es: [#"(?<![\p{L}\p{N}])(?:ese|este|el último|el ultimo)\s+(?:gasto|movimiento)\s+de\s+([^,;!?\n]{1,80}?)(?=\s+que\s+acabo|[,;!?]|$)"#, #"(?<![\p{L}\p{N}])(?:esa|esta|la última|la ultima)\s+transacci[oó]n\s+de\s+([^,;!?\n]{1,80}?)(?=\s+que\s+acabo|[,;!?]|$)"#],
        pt: [#"(?<![\p{L}\p{N}])(?:essa|esta|a última|a ultima)\s+(?:despesa|transaç[ãa]o)\s+(?:de|da|do)\s+([^,;!?\n]{1,80}?)(?=\s+que\s+acabei|[,;!?]|$)"#, #"(?<![\p{L}\p{N}])(?:esse|este|o último|o ultimo)\s+lançamento\s+(?:de|da|do)\s+([^,;!?\n]{1,80}?)(?=\s+que\s+acabei|[,;!?]|$)"#])

    static let eReceiptMerchantGeneric = LexiconBlock(
        fr: ["enregistré", "enregistrée", "enregistre", "dernière", "derniere"],
        de: ["erfasst", "gespeichert", "letzte", "letzten"],
        es: ["registrado", "registrada", "último", "ultimo"],
        pt: ["registado", "registada", "registrado", "registrada", "último", "ultimo"])


    /// 四语收入名词必须严格整词并经明确收入方向护栏；不能并入裸子串拒绝表。
    static let sRefusalIncome = LexiconBlock(
        fr: ["salaire", "salaires", "pourboire", "pourboires", "dividende", "dividendes", "prime salariale"],
        de: ["gehalt", "arbeitslohn", "lohn", "trinkgeld", "dividende", "dividenden", "zinsertrag"],
        es: ["salario", "sueldo", "nómina", "nomina", "propina", "propinas", "dividendo", "dividendos"],
        pt: ["salário", "salario", "ordenado", "vencimento", "gorjeta", "gorjetas", "dividendo", "dividendos"])

    static let sIncomeAmountFollowsPatterns = LexiconBlock(
        fr: [#"(?<![\p{L}\p{N}])(?:j'ai\s+)?(?:reçu|recu|touché|touche|encaissé|encaisse)\s+(?:mon\s+|un\s+|le\s+)?(?:salaire|pourboires?|dividendes?|prime salariale)\s+(?:de\s+)?[£€$]?\s*\d"#, #"(?<![\p{L}\p{N}])j'ai\s+(?:reçu|recu|touché|touche)\s+[£€$]?\s*\d[\d.,]*\s*(?:€|£|\$)?\s+(?:de|en)\s+(?:salaire|pourboires?|dividendes?)(?![\p{L}\p{N}])"#],
        de: [#"(?<![\p{L}\p{N}])(?:ich\s+habe\s+)?(?:gehalt|arbeitslohn|lohn|trinkgeld|dividenden?|zinsertrag)\s+(?:von\s+)?[£€$]?\s*\d[\d.,]*\s*(?:€|£|\$)?\s+(?:erhalten|bekommen)(?![\p{L}\p{N}])"#, #"(?<![\p{L}\p{N}])(?:ich\s+habe\s+)?[£€$]?\s*\d[\d.,]*\s*(?:€|£|\$)?\s+(?:gehalt|lohn|trinkgeld|dividenden?)\s+(?:erhalten|bekommen)(?![\p{L}\p{N}])"#],
        es: [#"(?<![\p{L}\p{N}])(?:recibí|recibi|cobré|cobre)\s+(?:mi\s+|una?\s+|el\s+|la\s+)?(?:salario|sueldo|nómina|nomina|propinas?|dividendos?)\s+(?:de\s+)?[£€$]?\s*\d"#, #"(?<![\p{L}\p{N}])me\s+pagaron\s+[£€$]?\s*\d[\d.,]*\s*(?:€|£|\$)?\s+(?:de|en)\s+(?:salario|sueldo|nómina|nomina|propinas?|dividendos?)(?![\p{L}\p{N}])"#],
        pt: [#"(?<![\p{L}\p{N}])recebi\s+(?:o\s+|um\s+|uma\s+|meu\s+|o meu\s+)?(?:salário|salario|ordenado|vencimento|gorjetas?|dividendos?)\s+(?:de\s+)?[£€$]?\s*\d"#, #"(?<![\p{L}\p{N}])pagaram-me\s+[£€$]?\s*\d[\d.,]*\s*(?:€|£|\$)?\s+(?:de|em)\s+(?:salário|salario|ordenado|gorjetas?|dividendos?)(?![\p{L}\p{N}])"#])

    /// 未点名目标或转账的停止存钱说法只询问，不能代选清目标或漏存一期。
    static let tUnscopedSavingsStop = LexiconBlock(
        fr: ["arrête d'épargner", "arrête d'epargner", "ne plus épargner"],
        de: ["nicht mehr sparen", "hör auf zu sparen", "hoer auf zu sparen"],
        es: ["deja de ahorrar", "no ahorrar más", "no ahorrar mas"],
        pt: ["deixa de poupar", "para de poupar", "não poupar mais", "nao poupar mais"])

    // MARK: - 10. 登记表（六语对称测试逐块读它）

    /// **每一个词块都要在这张表里登记。**
    /// ⚠️ 加一个块 = 往这里加一行 + 改 `blockCount`。⛔ 漏登记 = 那个块的六语对称
    ///    没有任何东西在验，而那正是本文件存在的全部理由。
    static let allBlocks: [(name: String, block: LexiconBlock)] = [
        ("domain", domain),
        ("tUnscopedSavingsStop", tUnscopedSavingsStop),
        ("sRefusalIncome", sRefusalIncome),
        ("sIncomeAmountFollowsPatterns", sIncomeAmountFollowsPatterns),
        ("eTrailingScopeMarkers", eTrailingScopeMarkers),
        ("eDeicticPhrases", eDeicticPhrases),
        ("eMerchantStopwords", eMerchantStopwords),
        ("eReceiptDeicticWords", eReceiptDeicticWords),
        ("eLeadingPredicateMarkers", eLeadingPredicateMarkers),
        ("eLeadingSubjectPronouns", eLeadingSubjectPronouns),
        ("eReceiptMerchantPatterns", eReceiptMerchantPatterns),
        ("eReceiptMerchantGeneric", eReceiptMerchantGeneric),

        ("verbTeach", verbTeach), ("verbTeachCanDo", verbTeachCanDo),
        ("verbEdit", verbEdit), ("verbQuery", verbQuery),
        ("verbConfigure", verbConfigure), ("verbLog", verbLog), ("currency", currency),
        ("capBudgetClear", capBudgetClear), ("capBudgetSet", capBudgetSet),
        ("capSavingsGoalClear", capSavingsGoalClear), ("capSavingsGoalSet", capSavingsGoalSet),
        ("capModuleDisable", capModuleDisable), ("capModuleEnable", capModuleEnable),
        ("capRecurringDelete", capRecurringDelete),
        ("capRecurringSetActive", capRecurringSetActive),
        ("capRecurringUpdate", capRecurringUpdate), ("capRecurringAdd", capRecurringAdd),
        ("capMonthPeriodSet", capMonthPeriodSet), ("capHomeCurrencySet", capHomeCurrencySet),
        ("capAppLanguageSet", capAppLanguageSet), ("capCategoryDelete", capCategoryDelete),
        ("capCategoryRename", capCategoryRename), ("capCategoryCreate", capCategoryCreate),
        ("capRuleDelete", capRuleDelete), ("capRuleUpsert", capRuleUpsert),
        ("capRuleUpsertWithHistory", capRuleUpsertWithHistory),
        ("capRecurringConfirmDue", capRecurringConfirmDue),
        ("capExportLedger", capExportLedger),
        ("capAmountBlurDisable", capAmountBlurDisable),
        ("capAmountBlurEnable", capAmountBlurEnable), ("capRowDensitySet", capRowDensitySet),
        // ⭐ widget 柱子粒度（2026-09-02 ④）。
        ("capWidgetBarsSet", capWidgetBarsSet),
        ("capApproxSymbolDisable", capApproxSymbolDisable),
        ("capApproxSymbolEnable", capApproxSymbolEnable),
        ("capWalletReceiptDisable", capWalletReceiptDisable),
        ("capWalletReceiptEnable", capWalletReceiptEnable),
        // ⭐ 波 1（2026-09-01）：八条新能力 + 三个新话题。
        ("capSettingsRead", capSettingsRead), ("capCapabilityIndex", capCapabilityIndex),
        ("capAssistantLogRead", capAssistantLogRead),
        ("capReviewRemarkDisable", capReviewRemarkDisable),
        ("capReviewRemarkEnable", capReviewRemarkEnable),
        ("capReviewSeenReset", capReviewSeenReset),
        ("capShortcutLinkReset", capShortcutLinkReset),
        ("capDiagnosticsClear", capDiagnosticsClear),
        // ⭐ 波 2（2026-09-01）：六条新能力 + 两个新话题。
        ("capConceptCardDisable", capConceptCardDisable),
        ("capConceptCardEnable", capConceptCardEnable),
        ("capRecurringSkipDue", capRecurringSkipDue),
        ("capRecurringConfirmDueWithAmount", capRecurringConfirmDueWithAmount),
        ("capImportLedger", capImportLedger),
        ("capExportTaxYear", capExportTaxYear),
        // ⭐ 波 4（2026-09-02）：一条新能力 + **七**张单笔表。
        //   ⚠️ 只有 `capAssistantUndoLast` 是**能力**词块（J5-③ 那条按命名约定读它）；
        //   另外**七**张是**判据**表（单笔那一层的分岔与新值），⛔ 别去 `CapabilityKey` 里找。
        ("capAssistantUndoLast", capAssistantUndoLast),
        // ⭐ 波 5 的四条能力词块（2026-09-02）—— 四张都是**能力**词块
        //   （J5-③ 那条按命名约定 `cap<Key>` 读它们）。
        ("tTopicTally", tTopicTally),
        ("capNavigateTo", capNavigateTo),
        ("capTallyCountedSet", capTallyCountedSet),
        ("capTallyCountedAdd", capTallyCountedAdd),
        ("capTallyCountedRemove", capTallyCountedRemove),
        ("eSingularEntry", eSingularEntry), ("eBatchScope", eBatchScope),
        ("eRepayment", eRepayment), ("eClaimShortfall", eClaimShortfall),
        ("eWarranty", eWarranty), ("eWarrantyLoose", eWarrantyLoose),
        ("eAmountCorrection", eAmountCorrection),
        ("tTopicConceptCard", tTopicConceptCard), ("tTopicImport", tTopicImport),
        ("capAppLockDisable", capAppLockDisable), ("capAppLockGrace", capAppLockGrace),
        ("capAppLockEnable", capAppLockEnable),
        ("qRefusalCardBalance", qRefusalCardBalance),
        ("qRefusalBudgetRemaining", qRefusalBudgetRemaining),
        ("qRefusalAverage", qRefusalAverage), ("qRefusalNonAdjacent", qRefusalNonAdjacent),
        ("qRefusalAmountFilter", qRefusalAmountFilter),
        ("qRefusalOtherDimension", qRefusalOtherDimension),
        ("qRefusalMerchantNet", qRefusalMerchantNet),
        ("qRefusalUnsupportedPeriod", qRefusalUnsupportedPeriod),
        ("qAmountLowerExclusive", qAmountLowerExclusive),
        ("qAmountLowerInclusive", qAmountLowerInclusive),
        ("qAmountUpperExclusive", qAmountUpperExclusive),
        ("qAmountUpperInclusive", qAmountUpperInclusive),
        ("qAmountBetween", qAmountBetween),
        ("qPeriodMonthBeforeLast", qPeriodMonthBeforeLast),
        ("qPeriodThisWeek", qPeriodThisWeek), ("qPeriodLastWeek", qPeriodLastWeek),
        ("qPeriodThisQuarter", qPeriodThisQuarter),
        ("qPeriodLastQuarter", qPeriodLastQuarter),
        ("qAggLastOccurrence", qAggLastOccurrence), ("qAggDelta", qAggDelta),
        ("qAggTrend", qAggTrend), ("qAggTopMerchants", qAggTopMerchants),
        ("qAggByCategory", qAggByCategory), ("qAggCount", qAggCount), ("qAggTotal", qAggTotal),
        ("qPeriodLastCalendarMonth", qPeriodLastCalendarMonth),
        ("qPeriodThisCalendarMonth", qPeriodThisCalendarMonth),
        ("qPeriodLastPeriod", qPeriodLastPeriod), ("qPeriodLast3Months", qPeriodLast3Months),
        ("qPeriodLast6Months", qPeriodLast6Months),
        ("qPeriodLast12Months", qPeriodLast12Months), ("qPeriodLastYear", qPeriodLastYear),
        ("qPeriodThisYear", qPeriodThisYear), ("qPeriodAllTime", qPeriodAllTime),
        ("qPeriodThisPeriod", qPeriodThisPeriod), ("qDeltaBaseline", qDeltaBaseline),
        ("qKindPlain", qKindPlain), ("qKindReimbursable", qKindReimbursable),
        ("qKindLoan", qKindLoan), ("qKindTopUp", qKindTopUp), ("qKindSavings", qKindSavings),
        ("qSettleOutstanding", qSettleOutstanding), ("qSettleSettled", qSettleSettled),
        ("qPlaceMarkers", qPlaceMarkers), ("qFunctionWords", qFunctionWords),
        ("qCurrencyGBP", qCurrencyGBP), ("qCurrencyEUR", qCurrencyEUR),
        ("qCurrencyUSD", qCurrencyUSD), ("qCurrencyCHF", qCurrencyCHF),
        // ⭐ AW2.2（2026-10-31）：美元一族六支的四语长名（读者 `LedgerQueryRules.extraCurrencyMentions`）。
        ("qCurrencyAUD", qCurrencyAUD), ("qCurrencyCAD", qCurrencyCAD), ("qCurrencyNZD", qCurrencyNZD),
        ("qCurrencyHKD", qCurrencyHKD), ("qCurrencySGD", qCurrencySGD), ("qCurrencyTWD", qCurrencyTWD),
        ("eRefusalFieldEdit", eRefusalFieldEdit), ("eRefusalDuplicate", eRefusalDuplicate),
        ("eRefusalAmountSelection", eRefusalAmountSelection),
        ("eActionDelete", eActionDelete), ("eActionSettle", eActionSettle),
        ("eActionSetKind", eActionSetKind), ("eActionSetAccount", eActionSetAccount),
        ("eActionRecategorize", eActionRecategorize), ("eEverything", eEverything),
        ("eTargetMarkers", eTargetMarkers), ("eClearAccount", eClearAccount),
        ("eRenameTarget", eRenameTarget), ("eScopeMarkers", eScopeMarkers),
        ("eLedgerNouns", eLedgerNouns),
        // ⭐ 波 3（2026-09-02）：改动词两档 + 四张辅表。
        ("eActionSetTaxTag", eActionSetTaxTag), ("eActionSetSplit", eActionSetSplit),
        ("eSplitOff", eSplitOff), ("eTaxOff", eTaxOff),
        // ⭐ 波 3 收账批（2026-09-02）：布尔方向的**否定词**（六语一份）。
        ("eNegation", eNegation),
        ("eEmptyAccount", eEmptyAccount), ("eAccountTarget", eAccountTarget),
        ("sRefusalFuture", sRefusalFuture), ("sRefusalRefund", sRefusalRefund),
        ("sRefusalRecurring", sRefusalRecurring), ("sLogActionWords", sLogActionWords),
        ("sKindReimbursableWords", sKindReimbursableWords),
        ("sKindReimbursablePhrases", sKindReimbursablePhrases),
        ("sKindTopUpWords", sKindTopUpWords), ("sKindTopUpPhrases", sKindTopUpPhrases),
        ("sKindSavingsWords", sKindSavingsWords), ("sKindSavingsPhrases", sKindSavingsPhrases),
        ("sKindLoanWords", sKindLoanWords), ("sKindLoanPhrases", sKindLoanPhrases),
        // ⭐ 波 3（2026-09-02）：草稿三格。
        ("sNoteMarkers", sNoteMarkers), ("sSplitMarkers", sSplitMarkers),
        ("sTaxMarkers", sTaxMarkers),
        ("sWeekdayMonday", sWeekdayMonday), ("sWeekdayTuesday", sWeekdayTuesday),
        ("sWeekdayWednesday", sWeekdayWednesday), ("sWeekdayThursday", sWeekdayThursday),
        ("sWeekdayFriday", sWeekdayFriday), ("sWeekdaySaturday", sWeekdaySaturday),
        ("sWeekdaySunday", sWeekdaySunday), ("sLastWeekPrefixes", sLastWeekPrefixes),
        ("sDayToday", sDayToday), ("sDayYesterday", sDayYesterday),
        ("sDayBeforeYesterday", sDayBeforeYesterday),
        ("sNonMoneySuffixes", sNonMoneySuffixes),
        // ⭐ 「3 coffees 9.60」启发式守卫的每人说法（读者 `LedgerSentenceRules.mentionsUnitPrice`）。
        ("sPerPersonMarkers", sPerPersonMarkers),
        // ⭐ 数东西的量词 + 写成字的基数词（读者 `LedgerSentenceRules.hasLatinItemCount`；第七稿休眠、B097 ⑦ 接回成更保守的件数证据，碑在 `latinItemCountMeasures`）。
        ("sItemCountMeasures", sItemCountMeasures), ("sCountNumberWords", sCountNumberWords),
        // ⭐ B097 ⑦（2026-10-19）：单价写法四张（读者 `LedgerSentenceRules.quotesUnitPrice` / `mentionsUnitPrice`）。
        ("sUnitPriceSlashUnits", sUnitPriceSlashUnits), ("sUnitPricePerItem", sUnitPricePerItem),
        ("sUnitPriceAt", sUnitPriceAt), ("sUnitPriceHeadcounts", sUnitPriceHeadcounts),
        ("sUnitPriceFrequencyFollowers", sUnitPriceFrequencyFollowers),
        // ⭐ 第 7 轮修补（B097 ⑦）：计价说法 = 计价介词 × 计价单位（读者 `LedgerSentenceRules.unitPriceRateRegex`）。
        ("sUnitPriceRateMarkers", sUnitPriceRateMarkers), ("sUnitPriceArticleMarkers", sUnitPriceArticleMarkers),
        ("sUnitPriceMeasureUnits", sUnitPriceMeasureUnits), ("sUnitPriceRateUnits", sUnitPriceRateUnits),
        // ⭐ 第 8 轮修补（B097 ⑦）：冠词 + 时间单位（l'heure / la journée / den Tag / el día / à hora）与挡掉它的后续词（日号另由正则认）。
        ("sUnitPriceTimeUnits", sUnitPriceTimeUnits), ("sUnitPriceTimeBlockers", sUnitPriceTimeBlockers),
        // ⭐ 第 8 轮修补（B097 ⑧）：一片话的语言证据（读者 `AssistantRouterRules.clauseLanguageEvidence`）。
        ("cClauseLanguageMarkers", cClauseLanguageMarkers),
        // ⭐ B097 ③（2026-10-19）：查询那一格的口语类目先验三张（读者 `LedgerQueryRules.activityCategoryPrior`）。
        ("qActivityDining", qActivityDining), ("qActivityTransport", qActivityTransport),
        ("qActivityExclusions", qActivityExclusions),
        ("tTopicBudget", tTopicBudget), ("tTopicSavingsGoal", tTopicSavingsGoal),
        ("tTopicMonthPeriod", tTopicMonthPeriod), ("tTopicHomeCurrency", tTopicHomeCurrency),
        ("tTopicAppLanguage", tTopicAppLanguage), ("tTopicCategory", tTopicCategory),
        ("tTopicRule", tTopicRule), ("tTopicRecurring", tTopicRecurring),
        ("tTopicAppLock", tTopicAppLock), ("tTopicModule", tTopicModule),
        ("tTopicDisplay", tTopicDisplay), ("tTopicExport", tTopicExport),
        ("tTopicWalletReceipt", tTopicWalletReceipt),
        ("tTopicReviewRemark", tTopicReviewRemark), ("tTopicReview", tTopicReview),
        ("tTopicSmartLedgerSetup", tTopicSmartLedgerSetup),
        ("tDismiss", tDismiss), ("tUndo", tUndo),
        // ⭐ 2026-09-21（§7-103 ④）：「这笔分给谁？」面前的两张整句表。
        ("tSplitNamesNonAnswer", tSplitNamesNonAnswer), ("tSplitNamesWait", tSplitNamesWait),
        ("tPoliteAcknowledgements", tPoliteAcknowledgements),
        ("tDraftDate", tDraftDate), ("tDraftCategory", tDraftCategory),
        ("tDraftMerchant", tDraftMerchant), ("tDraftAmount", tDraftAmount),
        ("tAmendVerbs", tAmendVerbs), ("tFillerWords", tFillerWords),
    ]

    /// ⚠️ 钉住块数：加块不登记时这个数会对不上（`allBlocks` 是手写表，没有反射能替代它）。
    /// ⭐ 2026-09-01 波 1：**145 → 157**（八条新能力 + 三个新话题 + `verbTeachCanDo`）。
    /// ⭐ 2026-09-01 波 2：**157 → 165**（六条新能力 + 两个新话题）。
    /// ⭐ 2026-09-02 波 3：**165 → 174**（草稿三格 + 改动词两档 + 四张辅表；
    ///    ⚠️ 本波**零新能力** —— 加的是草稿的格子与改动词的档，⛔ 别去 `CapabilityKey` 里找）。
    /// ⭐ 2026-09-02 波 3 **收账批**：**174 → 175**（`eNegation` —— 布尔方向的否定词，
    ///    它替掉的是「往反面词表里逐条补词」那条路，碑在 `LedgerSentenceRules` 4.5c 段）。
    /// ⭐ 2026-09-02 波 4：**175 → 183**（一条新能力 `capAssistantUndoLast` +
    ///    单笔那一层的**七**张判据表）。⚠️ 七张判据表**不是能力词块** ——
    ///    J5-③ 那条按 `cap<Key>` 命名约定读的只有第一张。
    /// ⭐ 2026-09-02 波 5：**183 → 188**（四条新能力词块：`capNavigateTo` +
    ///    次数卡那三条；外加**一张话题表** `tTopicTally`）。
    ///    ⚠️ 前四张是能力词块（J5-③ 按 `cap<Key>` 逐条读得到），
    ///    最后一张 ⛔ 不是 —— 它是多轮的换话题闸读的那张表。
    /// ⭐ 2026-09-21 §7-103 ④：**189 → 191**（`tSplitNamesNonAnswer` + `tSplitNamesWait` ——
    ///    「这笔分给谁？」面前的两张整句表）。⚠️ 两张都**不是**能力词块，也⛔ 不是话题表：
    ///    它们只在多轮的「等名单」那一档被读到。
    /// ⭐ 2026-10-15 assistant-fixes 第七稿（N-A9）：**191 → 194**（`sPerPersonMarkers` + `sItemCountMeasures` + `sCountNumberWords`）。
    ///    ⚠️ 三张都**不是**能力词块，只在金额候选那一步被读到：第一张是「3 coffees 9.60」启发式的守卫词（`LedgerSentenceRules.mentionsUnitPrice`），
    ///    后两张第七稿休眠、B097 ⑦ 接回（碑在 `LedgerSentenceRules.latinItemCountMeasures`）。第三至六稿草稿里这里是 196 —— 另有只为五语人数豁免服务的
    ///    `sHeadcountPeerNouns` / `sHeadcountCompanions`，第七稿随豁免整体移除。
    /// ⭐ 2026-10-19 B097（assistant-1）：**194 → 201**（⑦ 单价写法四张：`sUnitPriceSlashUnits` / `sUnitPricePerItem` / `sUnitPriceAt` /
    ///    `sUnitPriceHeadcounts`，只在金额那一步被读到、只会让落点**更保守**（问一句）；③ 查询口语类目三张：`qActivityDining` /
    ///    `qActivityTransport` / `qActivityExclusions`，只在查询的分类格被读到）。⚠️ 七张都**不是**能力词块。
    ///    （⑥ 拉丁店名兜底的地点介词**刻意不进词块**：西语那一格是空的 —— 碑在 `LedgerSentenceRules.merchantPlacePrepositions`。）
    ///    同日 ⑦ 第二稿 **201 → 202**（`sUnitPriceFrequencyFollowers`：贴在价钱后面的 each / cada / jeweils 再紧跟月 / 周 / 年 / 次 ⇒ 周期，⛔ 不是单价）。
    /// ⭐ 2026-10-21 B097 ⑦ 第 7 轮修补：**202 → 206**（计价说法两个封闭类的乘积：`sUnitPriceRateMarkers` / `sUnitPriceArticleMarkers` /
    ///    `sUnitPriceMeasureUnits` / `sUnitPriceRateUnits`，只在「价钱后面紧跟」的整体形状里算、只会问一句；⚠️ 四张都**不是**能力词块）。
    /// ⭐ 2026-10-21 B097 第 8 轮修补：**206 → 209**（⑦ 冠词 + 小时 / 天：`sUnitPriceTimeUnits` / `sUnitPriceTimeBlockers`，只在「价钱后面紧跟」的整体形状里算、
    ///    只会问一句；⑧ 一片话的语言证据 `cClauseLanguageMarkers`，只用来门控四语指令词干与德语「大写 = 专名」；⚠️ 三张都**不是**能力词块）。
    /// A2：继承209块，加近半年/礼貌/停止存钱3块与四语收入2块/改账8块，共222。
    /// ⭐ AW2.2（2026-10-31）：**222 → 228**（美元一族六支的四语长名 `qCurrencyAUD` / `qCurrencyCAD` / `qCurrencyNZD` / `qCurrencyHKD` /
    ///    `qCurrencySGD` / `qCurrencyTWD`，只进币种表 `LedgerQueryRules.extraCurrencyMentions`；⚠️ 六张都**不是**能力词块）。
    static let blockCount = 228

    /// **短词豁免名单**：这几张表按 `hasPrefix` / `hasSuffix` / 整句相等判，
    /// 短词在它们身上结构上误伤不了别的词（逐块的理由写在各自的碑上）。
    /// ⛔ 往这份名单里加一块之前，先回答一句话：**这张表是按子串匹配的吗？**
    ///    是 ⇒ 不许进这份名单。
    static let shortMarkerBlocks: Set<String> = [
        "qPlaceMarkers",       // `precededByPlaceMarker`：只看候选紧挨着的那一段
        "eMerchantStopwords",   // 整个候选或候选+一个账本名词必须耗尽，不按裸子串
        "eLeadingSubjectPronouns", // 只在句首谓语支路按整串相等
        "eTargetMarkers",      // `precededByMarker`：同上
        "eScopeMarkers",       // `precededByMarker`：同上
        // ⭐ 波 3：落地卡那张表同族（`precededByMarker`），且落地卡还必须在**活名单**里
        //    —— 值域被锁死两次，短介词在这里造不出一个不存在的卡。
        "eAccountTarget",
        "sNonMoneySuffixes",   // `tail.hasPrefix`：只看数字后面紧跟的那一段
        // ⭐ 看不见的件数那张量词表（B097 ⑦ 接回，碑在 `LedgerSentenceRules.latinItemCountMeasures`）收了时间 / 次数量词之后有了三个字母的词
        //    （de `mal`、es `mes`）—— 它的匹配语义与 `sNonMoneySuffixes` 逐字同一个（`quantifierHit`：数字后面紧跟的那一段的前缀 + 拉丁词边界，
        //    读者 `LedgerSentenceRules.hasLatinItemCount`），而且每个词都逐字取自 `sNonMoneySuffixes`（子集关系有读者钉着），⛔ 不按裸子串。
        "sItemCountMeasures",
        // ⭐ 写成字的基数词（dos / dix / six …，同上）按**整词相等**比句子里的每一个词（`hasLatinItemCount`），⛔ 不按子串。
        "sCountNumberWords",
        // ⭐ B097 ⑦（2026-10-19）：斜杠后的计价单位（pers / std / stk / ud / un …）只在「数 + 可选币种 + / + 这个词 + 非字母」的整体形状里算
        //    （`LedgerSentenceRules.unitPriceSlashRegex`）；价钱前的介词（à / a / je）只在后面紧跟带币种或分位的数时算
        //    （`unitPriceMarkedAtRegex` / `unitPriceBareAtRegex`）。两张都⛔ 不按子串，且只会让落点更保守（问一句）。
        "sUnitPriceSlashUnits",
        "sUnitPriceAt",
        // ⭐ B097 ⑦ 第二稿：频度词（an / am / im / mes / vez …）只在「价钱 + each / cada / jeweils + 空白 + 这个词 + 非字母」的整体形状里算
        //    （`LedgerSentenceRules.unitPriceFrequencyPattern`，锚在贴着价钱的那个 each 后面），⛔ 不按子串；命中只会让 A 档少问一句、退回 B 档。
        "sUnitPriceFrequencyFollowers",
        // ⭐ 第 7 轮修补（B097 ⑦）：计价介词（le / la / je / o / a / à …）与计价单位（km / kg …）只在「价钱 + 可选币种 + 介词 + 单位 + 非字母」的整体形状里算
        //    （`LedgerSentenceRules.unitPriceRateRegex`），⛔ 不按子串；命中只会问一句。
        "sUnitPriceRateMarkers", "sUnitPriceArticleMarkers", "sUnitPriceMeasureUnits", "sUnitPriceRateUnits",
        // ⭐ 第 8 轮修补（B097 ⑦）：冠词 + 小时 / 天与挡掉它的后续词（de / que / où …）同样只在「价钱 + 可选币种 + 冠词 + 单位 + 非字母」的整体形状里算
        //    （`LedgerSentenceRules.unitPriceRateRegex`，后续词是那个形状里的否定前瞻），⛔ 不按子串；命中只会问一句。
        "sUnitPriceTimeUnits", "sUnitPriceTimeBlockers",
        // ⭐ 第 8 轮修补（B097 ⑧）：语言证据的功能词（le / de / o / e / es …）按**整词相等**比一片话里的每一个词（法语省音按词首），⛔ 不按子串
        //    （`AssistantRouterRules.clauseLanguageEvidence`）；它只决定「四语词干在这一片算不算」「德语片走不走大写 = 专名」，⛔ 凭它判不出任何一条指令。
        "cClauseLanguageMarkers",
        // ⭐ B097 ③（2026-10-19）：查询口语类目的交通那张（bus / zug 三个字母）按 `LedgerSentenceRules.occursAsWord` **整词**认，⛔ 不按子串
        //    （bus ⊄ business）—— 匹配语义不是裸子串，豁免成立。
        "qActivityTransport",
        // ⭐ B097 ③ 审查修补（同日）：排除说法（sin / sem 三个字母）同样按 `occursAsWord` 整词认（`LedgerQueryRules.activityCategoryPrior`）。
        "qActivityExclusions",
        "qFunctionWords",      // 残余闸的剪刀，剪多了落在「答一个更宽的问题」那一侧
        "tFillerWords",        // 同上（多轮的残余闸）
        "tDismiss",            // 按**整句相等**判，⛔ 不按子串
        "tUndo",               // 同上
        // ⭐ 2026-09-21：「这笔分给谁？」面前那两张表同样走 `matchesPhrase`（整句相等 + 剥边），
        //    ⛔ 不按子串 —— 短应答（oui / ja / sí / tá）在这里结构上误伤不了别的词。
        "tSplitNamesNonAnswer",
        "tPoliteAcknowledgements",
        "tSplitNamesWait",
        // ⚠️ 唯一一条**按子串匹配却豁免**的：西语的「今天」只有 `hoy` 三个字母，
        //    而不收它 = 西语用户说「hoy」时日期读不出来。查过了：常用西语词里
        //    没有一个夹着 `hoy`（`ahoy` 是英文）。⛔ 别拿这条当先例往里加别的块。
        "sDayToday",
        // ⭐ 波 3 收账批：否定词一族天然短（`ne` / `pas` / `no` / `não`），
        //    但它们**不按子串匹配** —— `markerPolarity` 是在**保留空白**的串上逐个过
        //    词边界（`wordRanges`），`repas` 里的 `pas`、`abono` 里的 `no` 结构上不算数。
        //    ⛔ 别拿这条当先例：豁免成立的前提是「那张表的匹配语义不是裸子串」。
        "eNegation",
    ]
}
