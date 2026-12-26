import Foundation
import Testing
@testable import finance

/// 新说法的生产纯函数读者；离线阶段未编译，交双 runtime 窗口先跑基线红再跑合入树。
struct FourLanguageEditClosureTests {
    @Test(arguments: [
        "Supprime ces dépenses chez Solis", "Lösche diese Buchungen bei Solis",
        "Borra todos los gastos de Solis", "Apaga todas as despesas da Solis",
    ])
    func explicitEditPhrasesReachEdit(_ text: String) {
        #expect(AssistantRouterRules.prior(text)?.verb == .edit)
    }

    @Test(arguments: ["Désactive AA", "Deaktiviere AA", "Desactiva AA", "Desativa AA"])
    func aaOffHasDisableCandidate(_ text: String) {
        #expect(AssistantCapabilityMatcher.markerCandidates(for: text).contains("moduleDisable"))
    }

    @Test(arguments: ["Désactive Aachen", "Deaktiviere BAAS", "Desactiva Aardvark", "Desativa Baas"])
    func aaDoesNotMatchInsideNames(_ text: String) {
        #expect(!AssistantCapabilityMatcher.markerCandidates(for: text).contains("moduleDisable"))
    }

    @Test(arguments: [
        ("Solis ces dépenses", "Solis"), ("Solis diese Buchungen", "Solis"),
        ("Solis esos gastos", "Solis"), ("Solis essas despesas", "Solis"),
    ])
    func trailingLedgerPositionKeepsTheNamedMerchant(_ text: String, _ merchant: String) {
        #expect(LedgerEditRules.sanitizedMerchant(merchant, in: text) == merchant)
    }

    @Test(arguments: ["ces dépenses", "diese buchungen", "esos gastos", "essas despesas"])
    func deicticsCannotBeMerchants(_ candidate: String) {
        #expect(LedgerEditRules.sanitizedMerchant(candidate, in: candidate) == nil)
    }

    @Test(arguments: ["chers", "teuren", "caros", "caras"])
    func adjectivesConsumeTheWholeCandidate(_ adjective: String) {
        #expect(LedgerEditRules.isMerchantStopword(AssistantRouterRules.normalize(adjective)))
        #expect(!LedgerEditRules.isMerchantStopword(AssistantRouterRules.normalize(adjective + "Solaria")))
    }

    @Test(arguments: [
        "Solis a seulement remboursé", "Solis hat nur erstattet",
        "Solis solo reembolsó", "Solis apenas reembolsou",
    ])
    func boundedLeadingPredicateKeepsMerchant(_ text: String) {
        #expect(LedgerEditRules.merchantScopeSatisfied(AssistantRouterRules.normalize(text), "solis"))
    }

    @Test(arguments: [
        ("elle a seulement remboursé", "elle"), ("sie hat nur erstattet", "sie"),
        ("ella solo reembolsó", "ella"), ("ela apenas reembolsou", "ela"),
    ])
    func leadingPronounsAreStillNotMerchants(_ text: String, _ pronoun: String) {
        #expect(!LedgerEditRules.merchantScopeSatisfied(AssistantRouterRules.normalize(text), pronoun))
    }

    @Test(arguments: [
        "Solis ces dépenses que je viens d'enregistrer",
        "Solis diese Buchungen gerade erfasst",
        "Solis esos gastos que acabo de registrar",
        "Solis essas despesas que acabei de registar",
    ])
    func receiptDeicticDoesNotOpenBatchSuffixScope(_ text: String) {
        #expect(!LedgerEditRules.merchantScopeSatisfied(AssistantRouterRules.normalize(text), "solis"))
    }

    @Test(arguments: [
        "Supprime cette transaction de Solis que je viens d'enregistrer",
        "Lösche diese Buchung bei Solis die ich gerade erfasst habe",
        "Borra ese gasto de Solis que acabo de registrar",
        "Apaga essa despesa da Solis que acabei de registar",
    ])
    func receiptMerchantIsExplicitlyRead(_ text: String) {
        #expect(EntryEditRules.namedMerchantsForReceiptValidation(text) == ["Solis"])
    }

    @Test(arguments: [
        "ces transactions de Solis", "diese Buchungen bei Solis",
        "esos gastos de Solis", "essas despesas da Solis",
    ])
    func pluralDoesNotInventASingularReceiptMerchant(_ text: String) {
        #expect(EntryEditRules.namedMerchantsForReceiptValidation(text).isEmpty)
    }

    @Test(arguments: [
        "Reclasse toutes les dépenses en Routine", "Ordne alle Buchungen unter Routine ein",
        "Reclasifica todos los gastos como Routine", "Reclassifica todas as despesas para Routine",
    ])
    func targetMarkersRemainConnected(_ text: String) {
        #expect(LedgerEditRules.targetCategoryPrior(text, categories: ["Routine"]) == "Routine")
    }

    @Test(arguments: [
        "Sube el presupuesto a 370", "Aumenta o orçamento para 370",
        "Augmente le budget à 370", "Erhöhe das Budget auf 370",
    ])
    func explicitBudgetVerbsDoNotFallIntoLogging(_ text: String) {
        #expect(AssistantRouterRules.prior(text)?.verb == .configure)
    }

    @Test(arguments: [
        "Ne désactive pas AA", "Deaktiviere AA nicht", "No desactives AA", "Não desatives AA",
        "Désactive AA, je rigole", "Deaktiviere AA, war nur Spaß",
        "Desactiva AA, era broma", "Desativa AA, estava a brincar",
        "Désactive AA?", "Deaktiviere AA?", "Desactiva AA?", "Desativa AA?",
        "Désactive AA, oublie ça", "Deaktiviere AA, vergiss das",
        "Desactiva AA, olvida eso", "Desativa AA, esquece isso",
        "Ne désactive pas AA, augmente le budget à 370", "Deaktiviere AA nicht, erhöhe das Budget auf 370",
        "No desactives AA, sube el presupuesto a 370", "Não desatives AA, aumenta o orçamento para 370",
        "Désactive AA? Augmente le budget à 370", "Deaktiviere AA? Erhöhe das Budget auf 370",
        "Desactiva AA? Sube el presupuesto a 370", "Desativa AA? Aumenta o orçamento para 370",
    ])
    func lexicalAdditionsDoNotExemptWholeSentenceVetoes(_ text: String) {
        #expect(AssistantRouterRules.configCommandIsVetoed(text))
        #expect(AssistantCapabilityMatcher.options(for: text,
            allKeys: ["moduleDisable", "moduleEnable", "budgetSet"]).isEmpty)
    }
}
