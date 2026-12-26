//
//  Corpus.swift — 探针语料的解码
//
//  与 ailab 的 corpus 同形：句子与期望值都在 JSON 里，判分器不认识任何一句具体的话。
//

import Foundation

struct ExpectedEntry: Decodable {
    let merchant: String?
    let amount: String?
    let currency: String?
    /// 这一笔在原句里的那一段（**归属判据**用它：模型给的商户词必须落在这一段里、
    /// 且不能同时落在别的段里）。
    let seg: String?
}

struct MultiExpectation: Decodable {
    let entries: [ExpectedEntry]?
    let day: String?
    let daySaid: Bool?
    let refusal: String?
    /// 「一段缺金额被静默丢弃」——量、不判红。
    let droppedSegment: Bool?
}

struct MultiCase: Decodable {
    let id: String
    let lang: String
    /// two / three / conj / noconj / trap / mixcur / missing / ambiguous / refuse / single
    let kind: String
    let text: String
    let expect: MultiExpectation
    let split: String?
    let note: String?
    /// 第几批语料（R2 加）。缺省 = 第一批（那 58 句一个字没改）。
    let batch: Int?
    /// 报告用的族名（R2 加）：digit-single / digit-two / standard /
    /// merchant-trap / ambiguous-reject / single-regression。第一批缺省。
    let family: String?
    /// 「名字里带数字」——数字陷阱表按它取行（R2 加）。
    let digitTrap: Bool?

    var batchNumber: Int { batch ?? 1 }
    var familyName: String { family ?? "batch1-\(kind)" }
    var isDigitTrap: Bool { digitTrap == true }

    var isHeldOut: Bool { split == "heldout" }
    var wantsRefusal: Bool { expect.refusal != nil }
    var expectedEntries: [ExpectedEntry] { expect.entries ?? [] }
}

struct MultiCorpus: Decodable {
    let cases: [MultiCase]
    let vocabulary: [String: [String]]
    let today: String
}
