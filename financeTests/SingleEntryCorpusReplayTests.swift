import Foundation
import Testing
@testable import finance

/// U54：直接回放冻结语料的 expect.single；不经过模型，也不借用批量层的 PASS。
/// 与 TipJarTests 相同，从 #filePath 定位仓库输入，不把评测语料打进产品包。
struct SingleEntryCorpusReplayTests {
    private struct Corpus: Decodable {
        let cases: [Case]
    }

    private struct Case: Decodable {
        let id: String
        let text: String
        let expect: Expectation
    }

    private struct Expectation: Decodable {
        let single: Single?
    }

    private struct Single: Decodable {
        let action: String
        let newAmount: Double?
        let received: Double?
        let person: String?
        let warranty: String?
    }

    @Test("冻结 edit.zh/en 的 27 条单笔期望：动作、金额、实收、保修、活名单定位")
    func frozenSingleEntryExpectations() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let today = try #require(calendar.date(from: DateComponents(year: 2026, month: 9, day: 5)))
        let people = ["老王", "小张", "Anna", "Tom", "Bob", "张三"]
        let buckets = people.map { name in
            RepaymentBucket(bucketKey: name.lowercased(), display: name,
                            currency: "GBP", balance: 100, count: 1, unsettledCount: 1)
        }
        var replayed = 0
        for language in ["zh", "en"] {
            let file = root.appendingPathComponent("scripts/ailab/audit-corpus/edit.\(language).json")
            let corpus = try JSONDecoder().decode(Corpus.self, from: Data(contentsOf: file))
            for item in corpus.cases {
                guard let expected = item.expect.single else { continue }
                replayed += 1
                #expect(EntryEditRules.actionPrior(item.text)?.rawValue == expected.action,
                        "\(item.id)：单笔动作")
                if let amount = expected.newAmount {
                    #expect(EntryEditRules.correctedAmount(item.text) == amount,
                            "\(item.id)：新金额")
                }
                if let received = expected.received {
                    #expect(EntryEditRules.receivedAmount(item.text) == received,
                            "\(item.id)：实收金额")
                }
                if expected.action == "setWarranty" {
                    let term = EntryEditRules.warrantyTerm(item.text, now: today, calendar: calendar)
                    let token: String?
                    switch term {
                    case .absolute(let year, let month):
                        token = String(format: "%04d-%02d", year, month)
                    case .relative(let months):
                        token = "\(months)m"
                    case nil:
                        token = nil
                    }
                    #expect(token == expected.warranty, "\(item.id)：保修期限")
                }
                if let person = expected.person {
                    let outcome = RepaymentRefRules.resolve(person: nil, utterance: item.text,
                                                            in: buckets)
                    if case .resolved(let bucket) = outcome {
                        #expect(bucket.display == person, "\(item.id)：活名单中的人")
                    } else {
                        Issue.record("\(item.id)：未能在活名单中定位还款人")
                    }
                }
            }
        }
        #expect(replayed == 27, "语料选择范围变化时，先检查冻结量测条件")
    }
}
