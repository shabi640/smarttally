//
//  ScreenshotTextScrubberAddressTests.swift
//  financeTests · v7 · 抹信息：欧陆地址的纯规则那一层（`ScreenshotTextScrubber.continentalAddressHits`）
//
//  为什么有这一层：合流写手 INT 在宿主上用探针实测，系统的 `.postalAddress` 只认门牌在前的英美写法，德式「街名 门牌⏎邮编 城市」、
//  法式 `Rue de Rivoli 12⏎75001 Paris`、西式 `Calle Mayor 5⏎28013 Madrid` 一律不认；同意卡上写着「先抹掉邮箱、电话、地址」，1.0 卖的就是英国和欧盟。
//  规则：认「邮编 + 城市」那一行，并且它上一行像街道行（九种语言的街道词 + 门牌号）、或者下一行是国名；命中就把街道行、邮编行、国名行
//  各按行换成一个 `[address]`。只有邮编行、上下文对不上的不抹。总是抹：真盖到金额时走 `realAmountsChanged`。
//
//  走同步核心 `scrub(_:systemSpans:)`，纯规则，不依赖模拟器上系统的识别；地址一律编的（Musterstraße / Beispielhausen 这类）。
//

import Testing
import Foundation
@testable import finance

private typealias Scrub = ScreenshotTextScrubber

private func scrubbed(_ text: String) -> Scrub.Outcome {
    Scrub.scrub(text, systemSpans: [])
}

private func expectScrubbed(_ input: String, to expected: String) {
    let out = scrubbed(input)
    if out.text != expected { Issue.record("欧陆地址没按预期抹：\(input) → \(out.text)") }
}

private func expectUntouched(_ input: String) {
    let out = scrubbed(input)
    if out.text != input { Issue.record("不该抹的被抹了：\(input) → \(out.text)") }
    if out.counts[.address] != 0 { Issue.record("不该有地址命中：\(input)") }
}

@Suite("ScreenshotTextScrubber：欧陆地址的纯规则")
struct ScreenshotTextScrubberAddressTests {

    // MARK: 九种语言，每种一正一反

    @Test func german() {
        expectScrubbed("Rechnungsadresse\nMusterstraße 12\n10115 Berlin", to: "Rechnungsadresse\n[address]\n[address]")
        expectScrubbed("Hauptstr. 5\n80331 München\nDeutschland", to: "[address]\n[address]\n[address]")
        expectScrubbed("Am Mühlbach 7\n34567 Beispielhausen", to: "[address]\n[address]")
        expectUntouched("Rechnung vom\n2026 Dezember")
        expectUntouched("Datum\n2026 Oktober")
    }

    @Test func french() {
        expectScrubbed("Rue de Rivoli 12\n75001 Paris", to: "[address]\n[address]")
        expectScrubbed("12 rue de Rivoli\n75001 Paris\nFrance", to: "[address]\n[address]\n[address]")
        expectUntouched("Merci de votre visite\n75001 Paris")
    }

    @Test func italian() {
        expectScrubbed("Via Roma 5\n20121 Milano MI", to: "[address]\n[address]")
        expectScrubbed("Viale Italia 12\n00184 Roma\nItalia", to: "[address]\n[address]\n[address]")
        expectUntouched("Grazie\n20121 Milano")
    }

    @Test func spanish() {
        expectScrubbed("Calle Mayor 5\n28013 Madrid", to: "[address]\n[address]")
        expectScrubbed("C/ Industria 8, Nave 3\n08005 Barcelona\nEspaña", to: "[address]\n[address]\n[address]")
        expectUntouched("Gracias por su visita\n28013 Madrid")
    }

    @Test func portuguese() {
        expectScrubbed("Rua das Flores 21\n1000-001 Lisboa\nPortugal", to: "[address]\n[address]\n[address]")
        expectUntouched("Obrigado\n1000-001 Lisboa")
    }

    @Test func dutch() {
        expectScrubbed("Marktstraat 21\n1234 AB Amsterdam\nNederland", to: "[address]\n[address]\n[address]")
        expectScrubbed("Aan de Kade 2\n1234 AB Utrecht", to: "[address]\n[address]")
        expectUntouched("Bedankt\n1234 AB Amsterdam")
    }

    @Test func polish() {
        expectScrubbed("ul. Ogrodowa 5\n00-950 Warszawa\nPolska", to: "[address]\n[address]\n[address]")
        expectUntouched("Dziękujemy\n00-950 Warszawa")
    }

    @Test func fourDigitPostcodesAustriaSwitzerlandBelgium() {
        expectScrubbed("Mariahilfer Straße 10\n1070 Wien\nÖsterreich", to: "[address]\n[address]\n[address]")
        expectScrubbed("Bahnhofstrasse 1\n8001 Zürich\nSchweiz", to: "[address]\n[address]\n[address]")
        expectScrubbed("Rue Neuve 5\n1000 Bruxelles\nBelgique", to: "[address]\n[address]\n[address]")
        expectUntouched("Thank you\n1000 Punkte")
    }

    @Test func englishPageWithAContinentalAddress() {
        expectScrubbed("Ship to\nMusterstraße 12\n10115 Berlin\nGermany", to: "Ship to\n[address]\n[address]\n[address]")
        expectUntouched("Thank you\n1000 Points")
    }

    @Test func chinesePageWithAContinentalAddressAndChinesePostcodesUntouched() {
        expectScrubbed("收货地址\nHauptstraße 5\n10115 Berlin\nDeutschland", to: "收货地址\n[address]\n[address]\n[address]")
        // 中国的六位邮编不是这一层的事（系统 / 别的规则管）：不抹，也不会被当成邮编行。
        expectUntouched("邮编 100000 北京")
    }

    // MARK: 标着「地址」的行（中文地址系统认不出来，靠标签）

    @Test func aLineLabelledAsAnAddressKeepsTheLabelAndLosesTheValue() {
        expectScrubbed("地址:幸福路88弄6号1203室", to: "地址:[address]")
        expectScrubbed("送货地址\t新界沙田例子街8号3楼", to: "送货地址\t[address]")
        expectScrubbed("收货地址:3号楼2单元501室", to: "收货地址:[address]")
        expectScrubbed("Billing address\t12 Example Terrace, Kilbarrow", to: "Billing address\t[address]")
        expectScrubbed("Lieferadresse: Am Mühlbach 7", to: "Lieferadresse: [address]")
        expectScrubbed("Adresse : 12 rue de Rivoli", to: "Adresse : [address]")
        expectScrubbed("Indirizzo\tVia Roma 5", to: "Indirizzo\t[address]")
        expectScrubbed("Dirección: Calle Mayor 5", to: "Dirección: [address]")
        expectScrubbed("Morada\tRua das Flores 21", to: "Morada\t[address]")
        expectScrubbed("Afleveradres\tMarktstraat 21", to: "Afleveradres\t[address]")
        expectScrubbed("Adres: ul. Ogrodowa 5", to: "Adres: [address]")
    }

    @Test func aLabelledValueThatIsAnAmountOrNothingIsLeftAlone() {
        expectUntouched("Address verified")
        expectUntouched("地址:无")
        expectUntouched("地址\t上海")
        expectUntouched("Address\t£12.50")
        expectUntouched("Adresse\t12,50 €")
        expectUntouched("网址:www.example.com")
    }

    @Test func aChineseAddressLineNextToAnAmountKeepsTheAmountAndTheGuardStaysQuiet() {
        let out = scrubbed("收货人:小王\n地址:幸福路88弄6号1203室\n实付\t42.00")
        #expect(out.text == "收货人:小王\n地址:[address]\n实付\t42.00", "人名不抹（题 493 A）")
        #expect(out.counts[.address] == 1)
        #expect(!out.realAmountsChanged)
    }

    // MARK: 标签单独一行（或标签行上只有一个人名），地址在下面

    @Test func aLabelAboveAnAddressScrubsTheAddressLinesAndSkipsTheNameLine() {
        expectScrubbed("Delivering to\nJane Doe\n14 Market Row, Hexley", to: "Delivering to\nJane Doe\n[address]")
        expectScrubbed("Delivering to Tom Example\n14 Elm Court, Ashby\nReview or edit your orders",
                       to: "Delivering to Tom Example\n[address]\nReview or edit your orders")
        expectScrubbed("Shipping address:\n14 Market Row\nHexley HX4 2QT\nUnited Kingdom",
                       to: "Shipping address:\n[address]\n[address]\n[address]")
        expectScrubbed("Lieferadresse\nLena Beispiel\nAm Mühlbach 7\n34567 Beispielhausen\nGesamtsumme\t23,98 €",
                       to: "Lieferadresse\nLena Beispiel\n[address]\n[address]\nGesamtsumme\t23,98 €")
        expectScrubbed("Adresse de livraison\nClaire Exemple\n12 rue de Rivoli\n75001 Paris\nFrance",
                       to: "Adresse de livraison\nClaire Exemple\n[address]\n[address]\n[address]")
        expectScrubbed("Indirizzo di consegna\nMarco Esempio\nVia Roma 5\n20121 Milano MI",
                       to: "Indirizzo di consegna\nMarco Esempio\n[address]\n[address]")
        expectScrubbed("Dirección de envío\nPablo Ejemplo\nCalle Mayor 5\n28013 Madrid\nEspaña",
                       to: "Dirección de envío\nPablo Ejemplo\n[address]\n[address]\n[address]")
        expectScrubbed("Morada de entrega\nRui Exemplo\nRua das Flores 21\n1000-001 Lisboa",
                       to: "Morada de entrega\nRui Exemplo\n[address]\n[address]")
        expectScrubbed("Bezorgadres\nDaan Voorbeeld\nMarktstraat 21\n1234 AB Amsterdam",
                       to: "Bezorgadres\nDaan Voorbeeld\n[address]\n[address]")
        expectScrubbed("Adres dostawy\nEwa Przykład\nul. Ogrodowa 5\n00-950 Warszawa",
                       to: "Adres dostawy\nEwa Przykład\n[address]\n[address]")
        expectScrubbed("收货地址\n小王\n上海市浦东新区幸福路88号\n完成", to: "收货地址\n小王\n[address]\n完成")
    }

    @Test func theNameLineIsNeverScrubbed() {
        let out = scrubbed("Delivering to\nJane Doe\n14 Market Row, Hexley")
        #expect(out.text.contains("Jane Doe"), "人名按题 493 A 不抹")
        #expect(out.counts[.address] == 1)
        let zh = scrubbed("收货地址\n小王\n上海市浦东新区幸福路88号")
        #expect(zh.text.contains("小王"))
    }

    @Test func theBlockStopsAtAnythingThatIsNotAnAddressLine() {
        expectUntouched("Delivering to\nJane Doe\nReview or edit your orders")        // 名字之后又来一行没数字的
        expectUntouched("Delivering to\nJane Doe")                                      // 只有人名
        expectUntouched("Delivery address\n£4.99")                                      // 金额
        expectUntouched("Delivery address\n\n14 Elm Court, Ashby")                     // 空行
        expectUntouched("Ship to\n12/10/2026")                                         // 日期
        expectUntouched("Billing address\nOrder no.: 4471")                            // 像另一个标签（带冒号）
        expectUntouched("Delivery address\nStandard delivery\n3 working days")        // 小写开头的不是人名
        expectUntouched("We will deliver to your door\n14 June")                       // 正文里的 deliver to
    }

    @Test func aButtonLineRightAfterTheAddressIsKeptAndSoIsTheAmountBelow() {
        expectScrubbed("Delivering to\nJane Doe\n14 Market Row\nDone", to: "Delivering to\nJane Doe\n[address]\nDone")
        expectScrubbed("Delivering to\n14 Market Row\nTOTAL\t£10.00", to: "Delivering to\n[address]\nTOTAL\t£10.00")
        expectScrubbed("Delivering to\n14 Market Row\nHexley HX4 2QT\nKilbarrow\nIreland",
                       to: "Delivering to\n[address]\n[address]\nKilbarrow\nIreland")   // 没有数字的城市行不抹，国名只抹紧跟地址行的那一行
    }

    @Test func atMostThreeLinesBelowALabelAreScrubbed() {
        expectScrubbed("Delivering to\n1 Aaa Road\n2 Bbb Road\n3 Ccc Road\n4 Ddd Road",
                       to: "Delivering to\n[address]\n[address]\n[address]\n4 Ddd Road")
    }

    // MARK: 荷 / 德词尾街道词、波兰 ul. / al. 开头的街道行（单独一行）

    @Test func aDutchOrGermanStreetSuffixPlusAHouseNumberIsAStreetLine() {
        expectScrubbed("Marktstraat 21", to: "[address]")
        expectScrubbed("Stationsplein 1", to: "[address]")
        expectScrubbed("Molenweg 4", to: "[address]")
        expectScrubbed("Am Sportplatz 2", to: "[address]")
        expectScrubbed("Mariahilfer Straße 10", to: "[address]")
        expectScrubbed("Hauptstr. 5", to: "[address]")
        expectScrubbed("Lindenallee 7", to: "[address]")
        expectScrubbed("Kirchgasse 3a", to: "[address]")
        expectScrubbed("Oudegracht 12-14", to: "[address]")
        expectScrubbed("Shop\tMarktstraat 21", to: "Shop\t[address]")
    }

    @Test func aPolishUlOrAlStreetLineIsAStreetLine() {
        expectScrubbed("ul. Lipowa 3", to: "[address]")
        expectScrubbed("ul. Długa 12", to: "[address]")
        expectScrubbed("al. Jerozolimskie 12", to: "[address]")
        expectScrubbed("ulica Klonowa 9/2", to: "[address]")
    }

    @Test func theNarrowStreetRulesLeaveItemLinesAmountsAndDatesAlone() {
        expectUntouched("Crisps sharing bag 4 pack")     // 词尾 ring 不在词表里：会撞 sharing
        expectUntouched("Crisps sharing bag 1kg")
        expectUntouched("Crisps sharing 4")             // 行末就是门牌，但 sharing 的词尾 ring 不是街道词
        expectUntouched("2 Flat White\t3.40")
        expectUntouched("Spring Roll 4")
        expectUntouched("Marktstraat 21 €4")             // 行里有币种记号
        expectUntouched("Marktstraat 21,50")             // 行里有小数
        expectUntouched("TOTAL\t12,50 €")
        expectUntouched("12.10.2026 19:05")
        expectUntouched("ul. 5")                           // 没有街名
        expectUntouched("Marktstraat")                     // 没有门牌
    }

    @Test func theBritishAndFrenchNumberFirstStreetLinesWithoutAPostcodeAreLeftAlone() {
        // 领班定了不加：同样的形状是订单行（`1 Flat White⇥3.40`），dev 之外没把握；留给系统和上面的标签规则。
        expectUntouched("14 Market Row, Hexley")
        expectUntouched("3 place des Halles")
    }

    // MARK: 摆法

    @Test func aPostcodeLineWithACountryBelowIsEnough() {
        expectScrubbed("12345 Beispielhausen\nDeutschland", to: "[address]\n[address]")
        expectScrubbed("00-950 Warszawa\nPolska", to: "[address]\n[address]")
    }

    @Test func aLabelledBlockKeepsItsLabel() {
        expectScrubbed("Anschrift\tAn der Linde 4\n34567 Beispielhausen", to: "Anschrift\t[address]\n[address]")
    }

    @Test func streetAndPostcodeOnOneLine() {
        expectScrubbed("Lieferadresse\tMusterstraße 12, 10115 Berlin", to: "Lieferadresse\t[address]")
    }

    // MARK: 反例：邮编样子的数 + 大写词，但上下文不是地址

    @Test func aPostcodeLookingLineWithoutAStreetAboveOrACountryBelowIsLeftAlone() {
        expectUntouched("Items 5\n12345 Stadt")
        expectUntouched("Rechnung 12\n2026 Dezember")
    }

    @Test func anAmountLineIsNeverAPostcodeLine() {
        expectUntouched("Summe\t1000 EUR")
        expectScrubbed("Musterstraße 5\nSumme\t1000 EUR", to: "[address]\nSumme\t1000 EUR")   // 街道行单独抹（窄规则），金额行不碰
        expectUntouched("TOTAL\t12,50 €\n10115 Berlin")
    }

    @Test func aStreetLineWithAnAmountOrNoHouseNumberIsNotAStreetLine() {
        expectUntouched("Hauptstraße 5 4,90\n10115 Berlin")
        expectUntouched("Musterstraße\n10115 Berlin")
    }

    @Test func aStreetLineAloneIsNowScrubbedByTheNarrowStreetRuleAndTheAmountBelowSurvives() {
        // 原来这一条断言「只有街道行、没有邮编行：不抹，留给系统」；加了「荷 / 德词尾街道词」那条窄规则之后，`…straße N` 单独一行也抹。
        let out = scrubbed("Musterstraße 12\nTOTAL\t£10.00")
        #expect(out.text == "[address]\nTOTAL\t£10.00")
        #expect(!out.realAmountsChanged)
    }

    @Test func aDateLineIsNotAPostcodeLine() {
        expectScrubbed("Hauptstraße 5\n12.10.2026 19:05", to: "[address]\n12.10.2026 19:05")   // 街道行单独抹（窄规则），日期行不碰
        expectUntouched("Datum\t2026-10-12")
    }

    // MARK: 和别的类一起

    @Test func theAmountsAroundAnAddressSurviveAndTheGuardStaysQuiet() {
        let text = "Lieferadresse\nMusterstraße 12\n10115 Berlin\nDeutschland\nGesamtsumme\t23,98 €"
        let out = scrubbed(text)
        #expect(out.text == "Lieferadresse\n[address]\n[address]\n[address]\nGesamtsumme\t23,98 €")
        #expect(out.counts[.address] == 3, "一行一个记号")
        #expect(!out.realAmountsChanged)
        #expect(out.text.components(separatedBy: "\n").count == text.components(separatedBy: "\n").count)
    }

    @Test func scrubbingAnAddressTwiceEqualsOnce() {
        let once = scrubbed("Anschrift\tAn der Linde 4\n34567 Beispielhausen\nDeutschland\nTOTAL\t£4.50")
        let twice = scrubbed(once.text)
        #expect(once.text == twice.text)
        #expect(twice.counts[.address] == 0)
    }
}
