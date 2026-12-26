//
//  LedgerAutoBackupTests.swift
//  financeTests
//
//  钉住备份异步化（2026-08，20k 实测轮）的四条语义：
//
//  · **latest-wins**：高频连写只真正落盘一份 —— 在途任务还没开跑时，后续 write
//    只标脏不入队；任务开跑时重新 snapshot，落盘的必然是最新状态。
//  · **flush 同步语义**：返回即「此前调度的备份已全部在磁盘上」——
//    financeApp 在退后台时靠它收窄「进程被杀丢最新备份」的窗口。
//  · **测试进程守卫仍生效**：不开测试缝（testTargetDirectory == nil）时，
//    write() 在测试进程里绝不起后台写 —— 宿主 App 的真备份一个字节不许碰。
//  · **编码器口径**：自动备份与手动导出共用 makeEncoder —— compact
//    （2026-08 去掉 .prettyPrinted，缩进只服务肉眼、却让 20k 编码时间与体积翻倍）
//    + .sortedKeys 确定性（同一份快照编两次逐字节相同）+ LedgerImport 原样读回。
//
//  ⚠️ 这些测试写的全是自己的临时目录（测试缝），真 Documents 永远摸不到；
//  全部 @MainActor 同步测试 —— 与其余 manager 类测试互斥，全局测试缝不会串台。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// 内存容器 + 当前 schema，与生产容器同一份定义。每次调用都是一个全新的「空库」。
@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

/// 给本文件专用的一次性临时目录（测试缝指向它，用完整个删掉）。
private func makeScratchDirectory() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("LedgerAutoBackupTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

/// 跨线程可见的布尔旗（队列线程写、测试线程在 flush 之后读）。
private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = false
    var value: Bool {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); defer { lock.unlock() }; stored = newValue }
    }
}

@MainActor
struct LedgerAutoBackupTests {

    @Test("latest-wins：队列被占住时连写三笔只真正落盘一次，内容是最后状态")
    func coalescedWritesLandOnlyTheLatestState() throws {
        let manager = try makeManager()
        let dir = try makeScratchDirectory()
        LedgerAutoBackup.testTargetDirectory = dir
        defer {
            LedgerAutoBackup.testTargetDirectory = nil
            try? FileManager.default.removeItem(at: dir)
        }

        let before = LedgerAutoBackup.performedBackupCount

        // 占住串行队列：三次 write 全部发生在「在途任务还没开跑」的窗口里。
        let gate = DispatchSemaphore(value: 0)
        LedgerAutoBackup.testEnqueueQueueTask { gate.wait() }

        _ = try manager.save(amount: 1.00, currency: "GBP", merchant: "A")
        _ = try manager.save(amount: 2.00, currency: "GBP", merchant: "B")
        _ = try manager.save(amount: 3.00, currency: "GBP", merchant: "C")

        gate.signal()
        LedgerAutoBackup.flush()

        // 三次调度合并成**一次**真实写盘 —— 这就是「每笔保存都全量序列化」的解法。
        #expect(LedgerAutoBackup.performedBackupCount - before == 1)

        // 落盘的是最后状态：三笔都在（latest-wins 是「合并到最新」，不是「丢中间写」）。
        let data = try Data(contentsOf: dir.appendingPathComponent(LedgerAutoBackup.fileName))
        let snap = try LedgerImport.decode(data)
        #expect(snap.transactions.count == 3)
        #expect(Set(snap.transactions.map(\.merchant)) == ["A", "B", "C"])
    }

    @Test("flush 同步语义：返回时在途备份必已落盘（包括还压在队列里没开跑的那份）")
    func flushWaitsForInFlightBackups() throws {
        let manager = try makeManager()
        let dir = try makeScratchDirectory()
        LedgerAutoBackup.testTargetDirectory = dir
        defer {
            LedgerAutoBackup.testTargetDirectory = nil
            try? FileManager.default.removeItem(at: dir)
        }

        // 队列先被一个慢任务压着 —— flush 必须把它和排在它后面的备份一起等完。
        let slowTaskFinished = Flag()
        LedgerAutoBackup.testEnqueueQueueTask {
            Thread.sleep(forTimeInterval: 0.2)
            slowTaskFinished.value = true
        }

        _ = try manager.save(amount: 9.99, currency: "GBP", merchant: "Flush")
        LedgerAutoBackup.flush()

        // flush 真的等了：慢任务先于备份完成，备份先于 flush 返回。
        #expect(slowTaskFinished.value)
        let data = try Data(contentsOf: dir.appendingPathComponent(LedgerAutoBackup.fileName))
        let snap = try LedgerImport.decode(data)
        #expect(snap.transactions.map(\.merchant) == ["Flush"])
    }

    @Test("测试进程守卫仍生效：不开测试缝时 write() 什么都不做")
    func writeIsInertInTestProcessesWithoutTheSeam() throws {
        // 前置：缝是关的（其他用例都会在 defer 里关回去；本组测试串行互斥）。
        #expect(LedgerAutoBackup.testTargetDirectory == nil)

        let manager = try makeManager()
        let before = LedgerAutoBackup.performedBackupCount
        _ = try manager.save(amount: 4.00, currency: "GBP", merchant: "Guard")
        LedgerAutoBackup.flush()

        // 没有任何后台备份被执行 —— 宿主 App 的真备份一个字节没被碰。
        #expect(LedgerAutoBackup.performedBackupCount == before)
    }

    @Test("编码器口径：备份文件 compact、同快照两次编码逐字节相同、LedgerImport 原样读回")
    func backupFileIsCompactDeterministicAndDecodable() throws {
        let manager = try makeManager()
        _ = try manager.save(
            amount: 2.50, currency: "GBP", merchant: "Costa",
            category: "餐饮",
            location: (lat: 51.5072, lon: -0.1276, name: "London"),
            cardName: "Visa 1234")
        _ = try manager.save(amount: -12.99, currency: "GBP", merchant: "Amazon", category: "购物")
        try manager.upsertRule(merchant: "Costa", category: "餐饮")
        _ = try manager.addTemplate(merchant: "Netflix", amount: 9.99, currency: "GBP",
                                    period: RecurringTemplate.periodMonthly,
                                    nextDueDate: Date().addingTimeInterval(10 * 86400))

        let dir = try makeScratchDirectory()
        LedgerAutoBackup.testTargetDirectory = dir
        defer {
            LedgerAutoBackup.testTargetDirectory = nil
            try? FileManager.default.removeItem(at: dir)
        }
        LedgerAutoBackup.write(context: manager.context)
        LedgerAutoBackup.flush()

        let data = try Data(contentsOf: dir.appendingPathComponent(LedgerAutoBackup.fileName))
        // compact：去掉 .prettyPrinted 之后没有缩进换行（体积/编码时间是 20k 轮的
        // 修复点之一，别悄悄改回去）。字段值里没有换行，出现 "\n" 只可能是缩进。
        #expect(!String(decoding: data, as: UTF8.self).contains("\n"))

        // 文件本体能被导入端原样读回（两条路径共用同一个编码器）。
        let decoded = try LedgerImport.decode(data)
        // ⚠️ V6 起（R-R，Template 加 entryKind；V5 是 Entry 那六列）。
        //    理由同 `DataLayerV2Tests` 那处：⛔ 别写成 `>= 4`。
        #expect(decoded.formatVersion == 10)
        #expect(decoded.transactions.count == 2)
        #expect(decoded.rules.count == 1)
        #expect(decoded.templates.count == 1)

        // 确定性：同一份快照编两次逐字节相同（.sortedKeys —— 文件 diff 依赖它）。
        let snap = try LedgerExport.snapshot(context: manager.context)
        let first = try LedgerExport.makeEncoder().encode(snap)
        let second = try LedgerExport.makeEncoder().encode(snap)
        #expect(first == second)
    }

    @Test("连续两轮写-等-写：第二轮照样落盘（标脏位清得干净，不会写完一次就哑火）")
    func schedulingRearmsAfterEachDrain() throws {
        let manager = try makeManager()
        let dir = try makeScratchDirectory()
        LedgerAutoBackup.testTargetDirectory = dir
        defer {
            LedgerAutoBackup.testTargetDirectory = nil
            try? FileManager.default.removeItem(at: dir)
        }

        _ = try manager.save(amount: 1.00, currency: "GBP", merchant: "First")
        LedgerAutoBackup.flush()
        var snap = try LedgerImport.decode(
            try Data(contentsOf: dir.appendingPathComponent(LedgerAutoBackup.fileName)))
        #expect(snap.transactions.count == 1)

        _ = try manager.save(amount: 2.00, currency: "GBP", merchant: "Second")
        LedgerAutoBackup.flush()
        snap = try LedgerImport.decode(
            try Data(contentsOf: dir.appendingPathComponent(LedgerAutoBackup.fileName)))
        #expect(snap.transactions.count == 2)
        #expect(Set(snap.transactions.map(\.merchant)) == ["First", "Second"])
    }
}

// MARK: - 改名后的文件名（2026-08-22 PayLog → Smart Tally）

/// ⭐ **为什么这一组必须写字面量、不许用 `LedgerAutoBackup.fileName` 插值**：
/// 本文件其余用例全都拿常量去拼路径 —— 那是对的（它们测的是「写没写、写了什么」），
/// 但也意味着**常量改错时它们一条都不会红**：实现和断言一起错，测试照样绿。
/// 所以钉文件名这件事只能反过来做：字面量写死期望值，再**真的去列目录**看磁盘上
/// 长出来的是哪个名字。⛔ 谁把下面的字面量换回插值，这一组就等于删了。
///
/// 背景（碑在 `LedgerAutoBackup.fileName` 上）：用户拍板不做旧文件名兼容，
/// 升级前那份 `PayLog-LatestBackup.json` 从此是孤儿文件 —— 于是「新名字真的生效了」
/// 就是唯一还能自动守住的那道；漏了它，用户会以为自动备份还在更新，其实早停在旧文件上。
@MainActor
struct LedgerBackupFileNameTests {

    @Test("自动备份落盘的是 SmartTally-LatestBackup.json（真列目录，不是回读常量）")
    func autoBackupLandsUnderTheSmartTallyName() throws {
        let manager = try makeManager()
        let dir = try makeScratchDirectory()
        LedgerAutoBackup.testTargetDirectory = dir
        defer {
            LedgerAutoBackup.testTargetDirectory = nil
            try? FileManager.default.removeItem(at: dir)
        }

        // 空目录起步：下面列出来的每一个名字都必然是这次备份写的。
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).isEmpty)

        _ = try manager.save(amount: 3.20, currency: "GBP", merchant: "Greggs")
        LedgerAutoBackup.flush()

        // 真去磁盘上问「你叫什么」，而不是拿常量去拼一个路径再看它在不在。
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: dir.path))
        #expect(names == ["SmartTally-LatestBackup.json"])
        // 改名不做兼容 ⇒ 旧名字**一个都不该再被写出来**（写了就是回落分支偷偷长回来了）。
        #expect(!names.contains("PayLog-LatestBackup.json"))

        // 那个名字下面躺的确实是这本账，不是个同名空壳。
        let data = try Data(contentsOf: dir.appendingPathComponent("SmartTally-LatestBackup.json"))
        #expect(try LedgerImport.decode(data).transactions.map(\.merchant) == ["Greggs"])
    }

    @Test("手动导出（JSON / 税务 CSV）的文件名也是 Smart Tally 品牌")
    func manualExportFileNamesCarryTheSmartTallyBrand() throws {
        let manager = try makeManager()
        _ = try manager.save(amount: 8.40, currency: "GBP", merchant: "Pret")

        // JSON：`SmartTally-<yyyy-MM-dd>.json`（日期跟导出当天走，只钉品牌前缀与扩展名）。
        let jsonURL = try LedgerExport.writeFile(context: manager.context)
        defer { try? FileManager.default.removeItem(at: jsonURL) }
        let jsonName = jsonURL.lastPathComponent
        #expect(jsonName.hasPrefix("SmartTally-"))
        #expect(jsonName.hasSuffix(".json"))
        #expect(!jsonName.contains("PayLog"))

        // 税务 CSV：`SmartTally-Tax-<年>.csv`。年份是参数，这里能把整个名字钉死。
        let taxURL = try LedgerExport.writeTaxCSVFile(year: 2026, context: manager.context)
        defer { try? FileManager.default.removeItem(at: taxURL) }
        #expect(taxURL.lastPathComponent == "SmartTally-Tax-2026.csv")

        // 两份都真的落到盘上了（名字对但文件没生出来，等于什么都没测）。
        #expect(FileManager.default.fileExists(atPath: jsonURL.path))
        #expect(FileManager.default.fileExists(atPath: taxURL.path))
    }
}

// MARK: - V5 六列进自动备份（2026-08-18 轮 R-L）

/// ⭐ 自动备份是「灾难前的最后一份」，而 V5 那六列里有三列今天**没有任何界面**
/// （project / quantity / unit）—— 正因为如此，「导出永远包含全部字段」这条纪律
/// 在这条路径上最容易被忘掉：谁也不会在界面上发现它们没写进去。
@MainActor
struct LedgerAutoBackupV5ColumnTests {

    // ⚠️ 标题里那个数字**跟着当前 formatVersion 走**（这一条断言的就是「当前版本」，
    //    ⛔ 不是「V5 那一版」）—— 2026-09-01 P2 W2 起是 8。
    @Test("自动备份文件带 formatVersion 10，且六列逐格写进去了")
    func backupCarriesV5Columns() throws {
        let manager = try makeManager()
        let dir = try makeScratchDirectory()
        LedgerAutoBackup.testTargetDirectory = dir
        defer {
            LedgerAutoBackup.testTargetDirectory = nil
            try? FileManager.default.removeItem(at: dir)
        }

        let settled = Date(timeIntervalSince1970: 1_755_000_000)
        _ = try manager.save(amount: 70, currency: "GBP", merchant: "差旅垫付",
                             date: Date(), category: "其他", allowDuplicate: true,
                             entryKind: LedgerEntryKind.reimbursable.rawValue,
                             settledAt: settled, accountName: "公司卡",
                             project: "2026 出差", quantity: 2.5, unit: "L")
        LedgerAutoBackup.flush()

        let url = dir.appendingPathComponent(LedgerAutoBackup.fileName)
        let data = try Data(contentsOf: url)
        let snapshot = try LedgerImport.decode(data)
        #expect(snapshot.formatVersion == 10)
        let entry = try #require(snapshot.transactions.first)
        #expect(entry.entryKind == LedgerEntryKind.reimbursable.rawValue)
        #expect(abs(try #require(entry.settledAt).timeIntervalSince(settled)) < 1)
        #expect(entry.accountName == "公司卡")
        #expect(entry.project == "2026 出差")
        #expect(entry.quantity == 2.5)
        #expect(entry.unit == "L")
    }

    /// ⭐ **模板那一格（V6 / R-R）** —— 与上面那条同一个理由，而且更容易被漏掉：
    /// 模板的档位只在两个模块开着时才有界面，于是「这一格有没有写进备份文件」
    /// 在界面上**永远看不出来**。而它决定的是恢复之后那条模板到期时落哪一种账。
    @Test("自动备份把周期账模板的 entryKind 也写进去了（含不认识的串）")
    func backupCarriesTemplateEntryKind() throws {
        let manager = try makeManager()
        let dir = try makeScratchDirectory()
        LedgerAutoBackup.testTargetDirectory = dir
        defer {
            LedgerAutoBackup.testTargetDirectory = nil
            try? FileManager.default.removeItem(at: dir)
        }

        let due = Date(timeIntervalSince1970: 1_800_000_000)
        _ = try manager.addTemplate(merchant: "房租", amount: 900, currency: "GBP",
                                    period: RecurringTemplate.periodMonthly, nextDueDate: due)
        _ = try manager.addTemplate(merchant: "存钱", amount: 200, currency: "GBP",
                                    period: RecurringTemplate.periodMonthly, nextDueDate: due,
                                    entryKind: LedgerEntryKind.savingsDeposit.rawValue)
        _ = try manager.addTemplate(merchant: "未来档", amount: 1, currency: "GBP",
                                    period: RecurringTemplate.periodMonthly, nextDueDate: due,
                                    entryKind: "somethingFromTheFuture")
        LedgerAutoBackup.flush()

        let url = dir.appendingPathComponent(LedgerAutoBackup.fileName)
        let snapshot = try LedgerImport.decode(try Data(contentsOf: url))
        #expect(snapshot.formatVersion == 10)
        let byMerchant = Dictionary(uniqueKeysWithValues:
            snapshot.templates.map { ($0.merchant, $0.entryKind) })
        #expect(byMerchant.count == 3)
        // ⭐ nil 也要**在场**（那是「普通消费」的真值），⛔ 不是「这一条没写」。
        #expect(byMerchant["房租"] == .some(nil))
        #expect(byMerchant["存钱"] == LedgerEntryKind.savingsDeposit.rawValue)
        #expect(byMerchant["未来档"] == "somethingFromTheFuture")
    }
}
