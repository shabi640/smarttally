import Foundation
import SwiftData
import Testing
@testable import finance

@MainActor
@Suite("流水重读保留精确撤销日期", .serialized)
struct AssistantActionLogPrecisionTests {
    private enum Operation: CaseIterable { case claim, iou }
    private let stamp = Date(timeIntervalSinceReferenceDate: 814_234_567.1234567)

    private func withLedger(_ body: (TransactionManager, UserDefaults) throws -> Void) throws {
        let suite = "AssistantActionLogPrecisionTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        var manager = TransactionManager(context: ModelContext(container))
        manager.defaults = defaults
        try body(manager, defaults)
    }

    private func perform(_ operation: Operation, manager: TransactionManager, at date: Date)
        throws -> (record: AssistantActionRecord, source: UUID, repayment: UUID) {
        let kind = operation == .claim ? LedgerEntryKind.reimbursable : .loanOut
        let row = try manager.save(amount: 100, currency: "GBP", merchant: "Test repayment",
            date: date.addingTimeInterval(-86_400), allowDuplicate: true,
            entryKind: kind.rawValue).transaction
        let plan: SingleEntryPlan
        switch operation {
        case .claim:
            let request = EntryEditRequest(action: .claimShortfall, ref: .justLogged(row.id), received: 30)
            guard case .ready(let ready) = manager.singleEntryPlan(request, now: date) else {
                throw PrecisionFixtureError.missingPlan
            }
            plan = ready
        case .iou:
            let bucket = try #require(manager.repaymentBuckets().first)
            plan = SingleEntryPlan(action: .settleWithRepayment, currency: "GBP", bucket: bucket)
        }
        let landed = try manager.applySingleEntry(plan, lang: "en", now: date)
        let repayment = try #require((landed.payload.shortfallID ?? landed.payload.repaymentID)
            .flatMap(UUID.init(uuidString:)))
        let record = AssistantActionRecord(date: date, key: AssistantActionRecord.singleEntryKey,
            changes: [], bulk: landed.bulk, single: landed.payload)
        #expect(record.isUndoable)
        #expect(manager.transaction(id: row.id)?.settledAt == date)
        #expect(manager.transaction(id: repayment) != nil)
        return (record, row.id, repayment)
    }

    private func read(_ id: UUID, throughMultiturn: Bool, defaults: UserDefaults) throws -> AssistantActionRecord {
        if throughMultiturn {
            return try #require(AssistantActionLog.undoable(key: AssistantActionRecord.singleEntryKey, defaults))
        }
        return try #require(AssistantActionLog.records(defaults).first { $0.id == id })
    }

    private func snapshot(_ manager: TransactionManager) throws -> [EntryRowSnapshot] {
        try manager.context.fetch(FetchDescriptor<Transaction>()).map(EntryRowSnapshot.init)
            .sorted { ($0.id?.uuidString ?? "") < ($1.id?.uuidString ?? "") }
    }

    private func roundTripAndUndo(_ operation: Operation) throws {
        for multiturn in [false, true] {
            try withLedger { manager, defaults in
                let landed = try perform(operation, manager: manager, at: stamp)
                AssistantActionLog.append(landed.record, defaults)
                let loaded = try read(landed.record.id, throughMultiturn: multiturn, defaults: defaults)
                #expect(loaded == landed.record, "重读流水必须逐格保留真实落库凭据")
                let payload = try #require(loaded.single)
                try manager.undoSingleEntry(payload, bulk: loaded.bulk)
                #expect(manager.transaction(id: landed.source)?.settledAt == nil)
                #expect(manager.transaction(id: landed.repayment) == nil)
                #expect(try manager.context.fetchCount(FetchDescriptor<Transaction>()) == 1)
            }
        }
    }

    @Test("真实报销回款：append后由日志页及多轮入口重读仍可精确撤销")
    func reimbursementSurvivesBothReaders() throws { try roundTripAndUndo(.claim) }

    @Test("真实IOU还款与结清：append后由两条入口重读仍可完整撤销")
    func iouRepaymentSurvivesBothReaders() throws { try roundTripAndUndo(.iou) }

    @Test("重读凭据被改亚秒、金额、商户或币种时，两类业务均拒绝且零写入")
    func tamperedCredentialsAreRejectedWithoutMutation() throws {
        for operation in Operation.allCases {
            for multiturn in [false, true] {
                for mutation in 0..<4 {
                    try withLedger { manager, defaults in
                        let landed = try perform(operation, manager: manager, at: stamp)
                        AssistantActionLog.append(landed.record, defaults)
                        let loaded = try read(landed.record.id, throughMultiturn: multiturn, defaults: defaults)
                        var payload = try #require(loaded.single)
                        switch mutation {
                        case 0:
                            let changed = Date(timeIntervalSinceReferenceDate:
                                stamp.timeIntervalSinceReferenceDate.nextUp)
                            #expect(floor(changed.timeIntervalSinceReferenceDate) == floor(stamp.timeIntervalSinceReferenceDate))
                            if operation == .claim { payload.settledAt = changed }
                            else { payload.stampedAt = changed }
                        case 1:
                            if operation == .claim { payload.shortfallAmount = 31 }
                            else { payload.repaymentAmount = -99 }
                        case 2: payload.repaymentMerchant = "Changed recipient"
                        default: payload.repaymentCurrency = "EUR"
                        }
                        let before = try snapshot(manager)
                        #expect(throws: (any Error).self) {
                            try manager.undoSingleEntry(payload, bulk: loaded.bulk)
                        }
                        #expect(try snapshot(manager) == before)
                        #expect(!manager.context.hasChanges)
                    }
                }
            }
        }
    }

    @Test("旧ISO流水仍可读；已丢亚秒的历史凭据不猜修，整秒凭据照常撤销")
    func legacyISORecordsKeepTheirOriginalSafetyBoundary() throws {
        for operation in Operation.allCases {
            for multiturn in [false, true] {
                for lossy in [false, true] {
                    try withLedger { manager, defaults in
                        let originalDate = lossy ? stamp
                            : Date(timeIntervalSinceReferenceDate: floor(stamp.timeIntervalSinceReferenceDate))
                        let landed = try perform(operation, manager: manager, at: originalDate)
                        let oldEncoder = JSONEncoder()
                        oldEncoder.dateEncodingStrategy = .iso8601
                        let oldData = try oldEncoder.encode([landed.record])
                        defaults.set(String(decoding: oldData, as: UTF8.self),
                                     forKey: AssistantActionLog.storageKey)
                        let loaded = try read(landed.record.id, throughMultiturn: multiturn, defaults: defaults)
                        let payload = try #require(loaded.single)
                        if lossy {
                            #expect(loaded.date != originalDate)
                            let before = try snapshot(manager)
                            #expect(throws: (any Error).self) {
                                try manager.undoSingleEntry(payload, bulk: loaded.bulk)
                            }
                            #expect(try snapshot(manager) == before)
                            #expect(!manager.context.hasChanges)
                        } else {
                            try manager.undoSingleEntry(payload, bulk: loaded.bulk)
                            #expect(manager.transaction(id: landed.source)?.settledAt == nil)
                            #expect(manager.transaction(id: landed.repayment) == nil)
                        }
                    }
                }
            }
        }
    }

    @Test("随机亚秒Double经真实流水写读后Date与referenceDate秒逐位相等")
    func randomizedReferenceDateValuesStayBitExact() throws {
        try withLedger { _, defaults in
            var state: UInt64 = 0x79DA_7E20_2610_2201
            var mismatches = 0
            var stringDates = 0
            for _ in 0..<1_024 {
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                let exponent = UInt64(1_010) + state % 45
                let bits = (state & 0x800F_FFFF_FFFF_FFFF) | (exponent << 52)
                let seconds = Double(bitPattern: bits)
                let date = Date(timeIntervalSinceReferenceDate: seconds)
                var payload = SingleEntryPayload(action: .setWarranty)
                payload.entryID = UUID().uuidString
                payload.warrantyBefore = date
                payload.warrantyAfter = date
                let record = AssistantActionRecord(date: date, key: AssistantActionRecord.singleEntryKey,
                    changes: [], single: payload)
                AssistantActionLog.append(record, defaults)
                let loaded = try #require(AssistantActionLog.records(defaults).first)
                if loaded != record || loaded.date.timeIntervalSinceReferenceDate.bitPattern != seconds.bitPattern {
                    mismatches += 1
                }
                let data = try #require(defaults.string(forKey: AssistantActionLog.storageKey)?.data(using: .utf8))
                let raw = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
                if raw.first?["date"] is String { stringDates += 1 }
            }
            #expect(mismatches == 0)
            #expect(stringDates == 0, "新流水日期必须存referenceDate秒Double")
        }
    }
}

private enum PrecisionFixtureError: Error { case missingPlan }
