//
//  E6TestSupport.swift
//  financeTests · v7 引擎 E6（位置与地图 · 路线 · 贴纸 · 导出导入）—— 测试小工具
//
//  · 四个套件都挂 `.v7Serial`（进程级的门）并标 `@MainActor`（事件总线只在主线程投递）。
//  · `E6NoteStamps`：替 E1 站岗的最小处理器 —— 小票改动后备注非空、还没有「写了一句」那一枚 ⇒ 补一枚 noteStamp
//    （验「新发的章进了回执的 awardIDs 与撤销载荷」；R3 起报税备注写 `taxNote`，贴「税」写报税备注不再触发它）。
//  · `E6Undo`：替 E5 的撤销执行器站岗 —— 照契约「逆序执行 ops」把 E6 用到的几种 op 退回去，验载荷完整。
//

import Testing
import Foundation
import SwiftData
import UIKit
@testable import finance

enum E6Test {

    /// 一份全新的内存库（`StreetSchemaV1`）。⚠️ 调用方要把 container 拿住。
    static func store() throws -> (ModelContainer, ModelContext) {
        let container = try SharedModelContainer.makeInMemoryContainer()
        return (container, ModelContext(container))
    }

    /// 内存库 + 稿图数据集（中文稿）。
    static func fixture(lang: String = "zh-Hans") throws -> (ModelContainer, ModelContext) {
        let (container, ctx) = try store()
        try MockupFixture.seed(into: ctx, lang: lang)
        return (container, ctx)
    }

    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        MockupFixture.date(y, m, d, h, min)
    }

    /// 金额换成整数便士再比。
    static func cents(_ value: Double) -> Int { Int((value * 100).rounded()) }

    static func transactions(_ ctx: ModelContext) -> [Transaction] {
        (try? ctx.fetch(FetchDescriptor<Transaction>())) ?? []
    }

    static func transaction(_ id: UUID, _ ctx: ModelContext) -> Transaction? {
        transactions(ctx).first { $0.id == id }
    }

    static func warranties(_ ctx: ModelContext) -> [WarrantyItem] {
        (try? ctx.fetch(FetchDescriptor<WarrantyItem>())) ?? []
    }

    static func awards(_ ctx: ModelContext) -> [Award] {
        (try? ctx.fetch(FetchDescriptor<Award>())) ?? []
    }

    /// 插一张店里的普通小票（直接 insert + save，不走引擎）。
    @discardableResult
    static func receipt(_ ctx: ModelContext, amount: Double = 24.50, merchant: String = "Nando's",
                        date: Date = E6Test.date(2026, 11, 24, 12, 30), shop: String = "Food",
                        note: String? = nil, kind: LedgerEntryKind? = nil,
                        lat: Double? = nil, lon: Double? = nil, place: String? = nil,
                        online: Bool = false, currency: String = "GBP") throws -> Transaction {
        let tx = Transaction(amount: amount, currencyCode: currency, merchant: merchant, date: date, category: shop,
                             latitude: lat, longitude: lon, locationName: place, createdAt: date,
                             note: note, entryKind: kind?.rawValue, isOnline: online)
        ctx.insert(tx)
        try ctx.save()
        return tx
    }

    /// 回执载荷里有哪几种 op（按名字）。
    static func opNames(_ record: ChangeRecord) -> [String] {
        (record.undoPlan?.ops ?? []).map { op in
            switch op {
            case .patchTransaction: return "patchTransaction"
            case .deleteWarranty: return "deleteWarranty"
            case .restoreWarranty: return "restoreWarranty"
            case .patchWarranty: return "patchWarranty"
            case .revokeAwards: return "revokeAwards"
            case .restoreAwards: return "restoreAwards"
            case .deleteTransaction: return "deleteTransaction"
            default: return "other"
            }
        }
    }

    /// 时钟钉在稿图那一刻（09:41），用完复原。
    static func withFixtureClock<T>(_ body: () throws -> T) rethrows -> T {
        let saved = StreetClock.now
        StreetClock.now = { MockupFixture.now }
        defer { StreetClock.now = saved }
        return try body()
    }

    /// 一张纯色图（滤镜 / 照片用）。
    static func solidImage(_ color: UIColor, size: CGSize = CGSize(width: 40, height: 20), scale: CGFloat = 2) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            color.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
    }

    /// 图中心那个像素的亮度（0…1，按 sRGB 分量平均）。
    static func centerLuminance(_ image: UIImage) -> Double? {
        guard let cg = image.cgImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: -CGFloat(cg.width) / 2, y: -CGFloat(cg.height) / 2,
                                width: CGFloat(cg.width), height: CGFloat(cg.height)))
        return (Double(pixel[0]) + Double(pixel[1]) + Double(pixel[2])) / (3 * 255)
    }

    /// 一个新的临时目录（scratch 用完删）。
    static func tempDirectory(_ name: String) -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("e6-\(name)-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

/// 替 E1 站岗：只发「写了一句」那一枚（见文件头）。⚠️ 测试结尾 `StreetEvents.reset()`。
@MainActor
final class E6NoteStamps {
    private(set) var patched: [UUID] = []

    init() {
        StreetEvents.reset()
        StreetEvents.on { event, ctx in self.handle(event, ctx) }
    }

    private func handle(_ event: StreetEvent, _ ctx: ModelContext) {
        guard case .receiptPatched(let tx) = event else { return }
        patched.append(tx.id)
        guard TransactionManager.normalizedNote(tx.note) != nil else { return }
        let target: UUID? = tx.id
        let noteKind = AwardKind.noteStamp.rawValue
        let existing = (try? ctx.fetch(FetchDescriptor<Award>(
            predicate: #Predicate { $0.sourceID == target && $0.kind == noteKind }))) ?? []
        guard !existing.contains(where: { $0.revokedAt == nil }) else { return }
        ctx.insert(Award(kind: .noteStamp, earnedAt: StreetClock.now(), sourceID: tx.id))
    }
}

/// 替 E5 站岗的撤销执行器（只认 E6 用到的 op）。
enum E6Undo {

    struct Unsupported: Error {}

    static func apply(_ record: ChangeRecord, context: ModelContext) throws {
        guard let plan = record.undoPlan else { throw Unsupported() }
        for op in plan.ops.reversed() {
            switch op {
            case .patchTransaction(let before):
                if let tx = E6Test.transaction(before.id, context) { before.apply(to: tx) }
            case .deleteWarranty(let id):
                if let item = E6Test.warranties(context).first(where: { $0.id == id }) { context.delete(item) }
            case .restoreWarranty(let snapshot):
                snapshot.insert(into: context)
            case .patchWarranty(let before):
                if let item = E6Test.warranties(context).first(where: { $0.id == before.id }) { before.apply(to: item) }
            case .revokeAwards(let ids):
                for award in E6Test.awards(context) where ids.contains(award.id) { award.revokedAt = StreetClock.now() }
            case .restoreAwards(let ids):
                for award in E6Test.awards(context) where ids.contains(award.id) { award.revokedAt = nil }
            default:
                throw Unsupported()
            }
        }
        try context.save()
    }
}
