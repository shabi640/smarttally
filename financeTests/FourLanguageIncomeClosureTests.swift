import Foundation
import Testing
@testable import finance

/// 收入两词块的真正生产读者；须在合流树接线后先跑基线红，再跑双 runtime。
/// 本文件在离线阶段未编译；负例只断言不按收入拒，其他拒绝原因不强行改成成功。
struct FourLanguageIncomeClosureTests {
    @Test(arguments: [
        ("J'ai reçu mon salaire de 850 €", true), // fl-income-fr-in-00
        ("Reçu salaire 850 €", true), // fl-income-fr-in-01
        ("J'ai touché un salaire de 850 €", true), // fl-income-fr-in-02
        ("J'ai reçu 850 € de salaire", true), // fl-income-fr-in-03
        ("J'ai touché 30 € en pourboires", true), // fl-income-fr-in-04
        ("J'ai reçu 21 € de dividendes", true), // fl-income-fr-in-05
        ("Reçu un pourboire de 12 €", true), // fl-income-fr-in-06
        ("Touché prime salariale de 60 €", true), // fl-income-fr-in-07
        ("Encaissé dividende 21 €", true), // fl-income-fr-in-08
        ("J'ai encaissé mon salaire 850 €", true), // fl-income-fr-in-09
        ("J'ai payé un pourboire de 12 €", false), // fl-income-fr-out-00
        ("J'ai payé 40 € d'impôt sur le salaire", false), // fl-income-fr-out-01
        ("J'ai dépensé 30 € de mon salaire", false), // fl-income-fr-out-02
        ("Avec mon salaire, j'ai acheté un repas 18 €", false), // fl-income-fr-out-03
        ("Frais bancaires liés au salaire 3 €", false), // fl-income-fr-out-04
        ("Taxe sur les dividendes 8 €", false), // fl-income-fr-out-05
        ("Facture de restaurant 32 €", false), // fl-income-fr-out-06
        ("Remboursement du prêt 40 €", false), // fl-income-fr-out-07
        ("J'ai reçu une facture de 30 €", false), // fl-income-fr-out-08
        ("J'ai reçu mon bulletin de salaire, café 4 €", false), // fl-income-fr-out-09
        ("Gehalt 850 € erhalten", true), // fl-income-de-in-00
        ("Ich habe Gehalt von 850 € erhalten", true), // fl-income-de-in-01
        ("Lohn 850 € bekommen", true), // fl-income-de-in-02
        ("Arbeitslohn 850 € erhalten", true), // fl-income-de-in-03
        ("Trinkgeld 30 € bekommen", true), // fl-income-de-in-04
        ("Dividende 21 € erhalten", true), // fl-income-de-in-05
        ("Dividenden 21 € bekommen", true), // fl-income-de-in-06
        ("Zinsertrag 12 € erhalten", true), // fl-income-de-in-07
        ("Ich habe 850 € Gehalt bekommen", true), // fl-income-de-in-08
        ("30 € Trinkgeld erhalten", true), // fl-income-de-in-09
        ("Ich habe 5 € Trinkgeld bezahlt", false), // fl-income-de-out-00
        ("Ich zahlte 40 € Steuer auf das Gehalt", false), // fl-income-de-out-01
        ("Vom Gehalt habe ich Essen für 18 € gekauft", false), // fl-income-de-out-02
        ("Lohnsteuer 40 € bezahlt", false), // fl-income-de-out-03
        ("Gebühr für Gehaltskonto 3 €", false), // fl-income-de-out-04
        ("Steuer auf Dividenden 8 €", false), // fl-income-de-out-05
        ("Kreditrate 40 € bezahlt", false), // fl-income-de-out-06
        ("Rechnung 32 € erhalten", false), // fl-income-de-out-07
        ("Trinkgeldabrechnung 30 € bezahlt", false), // fl-income-de-out-08
        ("Gehalt am Freitag, Kaffee 4 €", false), // fl-income-de-out-09
        ("Recibí mi salario de 850 €", true), // fl-income-es-in-00
        ("Recibí sueldo 850 €", true), // fl-income-es-in-01
        ("Cobré la nómina de 850 €", true), // fl-income-es-in-02
        ("Cobre nomina 850 €", true), // fl-income-es-in-03
        ("Recibí una propina de 12 €", true), // fl-income-es-in-04
        ("Recibí propinas 30 €", true), // fl-income-es-in-05
        ("Cobré dividendos 21 €", true), // fl-income-es-in-06
        ("Me pagaron 850 € de salario", true), // fl-income-es-in-07
        ("Me pagaron 30 € en propinas", true), // fl-income-es-in-08
        ("Me pagaron 21 € de dividendos", true), // fl-income-es-in-09
        ("Pagué una propina de 5 €", false), // fl-income-es-out-00
        ("Pagué 40 € de impuesto sobre el salario", false), // fl-income-es-out-01
        ("Gasté 18 € de mi sueldo", false), // fl-income-es-out-02
        ("Con mi nómina compré comida 18 €", false), // fl-income-es-out-03
        ("Comisión de la cuenta de nómina 3 €", false), // fl-income-es-out-04
        ("Impuesto sobre dividendos 8 €", false), // fl-income-es-out-05
        ("Pagué la cuota del préstamo 40 €", false), // fl-income-es-out-06
        ("Recibí una factura de 32 €", false), // fl-income-es-out-07
        ("Propina para el camarero 5 €", false), // fl-income-es-out-08
        ("La nómina llega el viernes, café 4 €", false), // fl-income-es-out-09
        ("Recebi o salário de 850 €", true), // fl-income-pt-in-00
        ("Recebi salario 850 €", true), // fl-income-pt-in-01
        ("Recebi o meu ordenado de 850 €", true), // fl-income-pt-in-02
        ("Recebi um ordenado 850 €", true), // fl-income-pt-in-03
        ("Recebi uma gorjeta de 12 €", true), // fl-income-pt-in-04
        ("Recebi gorjetas 30 €", true), // fl-income-pt-in-05
        ("Recebi dividendos de 21 €", true), // fl-income-pt-in-06
        ("Pagaram-me 850 € de salário", true), // fl-income-pt-in-07
        ("Pagaram-me 30 € em gorjetas", true), // fl-income-pt-in-08
        ("Pagaram-me 21 € de dividendos", true), // fl-income-pt-in-09
        ("Paguei uma gorjeta de 5 €", false), // fl-income-pt-out-00
        ("Paguei 40 € de imposto sobre o salário", false), // fl-income-pt-out-01
        ("Gastei 18 € do meu ordenado", false), // fl-income-pt-out-02
        ("Com o salário comprei comida 18 €", false), // fl-income-pt-out-03
        ("Comissão da conta ordenado 3 €", false), // fl-income-pt-out-04
        ("Imposto sobre dividendos 8 €", false), // fl-income-pt-out-05
        ("Paguei a prestação do empréstimo 40 €", false), // fl-income-pt-out-06
        ("Recebi uma fatura de 32 €", false), // fl-income-pt-out-07
        ("Gorjeta para o empregado 5 €", false), // fl-income-pt-out-08
        ("O salário chega sexta, café 4 €", false), // fl-income-pt-out-09
    ])
    func receivedMoneyAndPaymentBackgroundHaveDifferentDirections(_ text: String, _ isIncome: Bool) {
        #expect((LedgerSentenceRules.refusal(for: text) == .income) == isIncome)
        let matchesNewShape = AssistantLexiconL10n.sIncomeAmountFollowsPatterns.all.contains { pattern in
            text.icuRange(of: pattern, options: [.regularExpression, .caseInsensitive], numbers: .icuDecimal) != nil
        }
        #expect(matchesNewShape == isIncome)
    }
}
