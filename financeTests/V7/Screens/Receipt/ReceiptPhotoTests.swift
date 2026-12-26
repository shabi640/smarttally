//
//  ReceiptPhotoTests.swift
//  financeTests · v7 屏幕组 U2 · A6 小票页的 PHOTO 一行（1.1：小票也能拍 / 加一张照片）
//
//  钉住：`ReceiptWriter.editPhoto` 的加 / 换 / 去掉（库里的值、回执种类、三句标题中英各一、不发章、旧文件不删）、三种各自撤销、
//  撤销撞车（之后又换过照片 = 拦）、删小票再撤销照片名回来、换店 / 合并店照片名不动、贴「保」时照片抄给保修件、
//  题 366 B（小票后加照片，它那件保修还没照片就一起补；同一条回执、撤销一起退；已有照片 / 去掉 / 撕了 / 删了 = 不动）、
//  新载荷 `.patchWarrantyPhoto` 旧载荷照样解得开、备份导出导入带着 `editPhoto` 不出错、回执页点这条去 A6、
//  写不进去时刚存的那张文件被删而原来那张还在。
//
//  照片文件放临时目录（`PhotoStore.directoryOverride`）。全局状态（StreetClock / StreetSettings / StreetEvents）钉死后复原；套件挂 `.v7Serial`。
//

import Testing
import Foundation
import SwiftData
import UIKit
@testable import finance

@Suite(.v7Serial)
@MainActor
struct ReceiptPhotoTests {

    // MARK: - 小工具

    /// 照片目录换成临时目录，跑完复原并删掉。
    private func withStore<T>(_ body: () throws -> T) rethrows -> T {
        let dir = E6Test.tempDirectory("receiptphoto")
        PhotoStore.directoryOverride = dir
        defer { PhotoStore.directoryOverride = nil; try? FileManager.default.removeItem(at: dir) }
        return try body()
    }

    private func newPhoto(_ color: UIColor = .orange) throws -> String {
        try PhotoStore.save(E6Test.solidImage(color))
    }

    private func nandos(_ w: U2World) throws -> Transaction {
        try #require(w.tx(MockupFixture.IDs.yesterdayNandos))
    }

    /// 回执的标题（中 / 英）应当长成：开头那几个字 + 店名 + 金额（金额照 `editNote` 的 `moneyText`，不跟设备地区）。
    private func titles(_ tx: Transaction, zh: String, en: String) -> (zh: String, en: String) {
        let money = ReceiptWriter.moneyText(tx)
        return ("\(zh) \(tx.merchant) \(money)", "\(en) · \(tx.merchant) \(money)")
    }

    // MARK: - 加 / 换 / 去掉

    @Test func addReplaceRemoveWriteTheLedgerAndTheRightReceipts() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            #expect(tx.photoFileName == nil)
            let stamps = w.activeAwards(tx.id).count
            let first = try newPhoto(.orange), second = try newPhoto(.blue)

            // 加
            let add = try #require(try ReceiptWriter.editPhoto(tx, to: first, context: w.ctx))
            #expect(add.changeKind == .editPhoto)
            #expect(add.kind == "editPhoto")
            #expect(tx.photoFileName == first)
            let addTitle = titles(tx, zh: "加照片", en: "Photo added")
            #expect(add.titleZh == addTitle.zh)
            #expect(add.titleEn == addTitle.en)
            #expect(add.titleZh.hasPrefix("加照片 ") && add.titleEn.hasPrefix("Photo added · "))
            #expect(add.actor == ChangeActor.me.rawValue)
            #expect(add.undoable)
            #expect(add.awardIDs.isEmpty)                             // 不发章
            #expect(E6Test.opNames(add) == ["patchTransaction"])      // 没贴保 ⇒ 载荷只有小票那一份快照
            #expect(add.entityIDs == [tx.id])

            // 换
            let replace = try #require(try ReceiptWriter.editPhoto(tx, to: second, context: w.ctx))
            #expect(replace.changeKind == .editPhoto)
            #expect(tx.photoFileName == second)
            let replaceTitle = titles(tx, zh: "换照片", en: "Photo replaced")
            #expect(replace.titleZh == replaceTitle.zh)
            #expect(replace.titleEn == replaceTitle.en)

            // 去掉
            let remove = try #require(try ReceiptWriter.editPhoto(tx, to: nil, context: w.ctx))
            #expect(remove.changeKind == .editPhoto)
            #expect(tx.photoFileName == nil)
            let removeTitle = titles(tx, zh: "去掉照片", en: "Photo removed")
            #expect(remove.titleZh == removeTitle.zh)
            #expect(remove.titleEn == removeTitle.en)

            // 旧照片文件一张都不删（撤销要拿得回来）；不发章
            #expect(PhotoStore.exists(first) && PhotoStore.exists(second))
            #expect(w.activeAwards(tx.id).count == stamps)

            // 没变 = 不写回执
            let before = HistoryEngine.recent(limit: 200, context: w.ctx).count
            #expect(try ReceiptWriter.editPhoto(tx, to: nil, context: w.ctx) == nil)
            #expect(try ReceiptWriter.editPhoto(tx, to: "  ", context: w.ctx) == nil)
            #expect(HistoryEngine.recent(limit: 200, context: w.ctx).count == before)
        }
    }

    @Test func aNameWhoseFileIsGoneCountsAsNoPhotoSoTheNextOneIsAnAdd() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            let gone = try newPhoto(.red)
            PhotoStore.delete(gone)                                   // 换手机 / 从备份恢复之后：库里有名字、文件不在
            tx.photoFileName = gone
            try w.ctx.save()
            let fresh = try newPhoto(.green)
            let record = try #require(try ReceiptWriter.editPhoto(tx, to: fresh, context: w.ctx))
            #expect(record.titleZh.hasPrefix("加照片 "))
            #expect(record.titleEn.hasPrefix("Photo added · "))
        }
    }

    @Test func photoNamesMustBePlainFileNames() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            #expect(throws: LedgerIntentError.self) { try ReceiptWriter.editPhoto(tx, to: "../escape.jpg", context: w.ctx) }
            #expect(tx.photoFileName == nil)
            #expect(HistoryEngine.recent(limit: 200, context: w.ctx).allSatisfy { $0.changeKind != .editPhoto })
        }
    }

    // MARK: - 撤销

    @Test func eachKindUndoesBackToTheOldPhoto() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            let first = try newPhoto(.orange), second = try newPhoto(.blue)
            let add = try #require(try ReceiptWriter.editPhoto(tx, to: first, context: w.ctx))
            let replace = try #require(try ReceiptWriter.editPhoto(tx, to: second, context: w.ctx))
            let remove = try #require(try ReceiptWriter.editPhoto(tx, to: nil, context: w.ctx))

            // 新的先撤（旧的在它之后被动过，撞车规矩会拦）
            try ReceiptWriter.undo(remove, context: w.ctx)
            #expect(tx.photoFileName == second)
            try ReceiptWriter.undo(replace, context: w.ctx)
            #expect(tx.photoFileName == first)
            try ReceiptWriter.undo(add, context: w.ctx)
            #expect(tx.photoFileName == nil)
            #expect([add, replace, remove].allSatisfy { $0.undoneAt != nil })
            #expect(PhotoStore.exists(first) && PhotoStore.exists(second))   // 文件始终都在
        }
    }

    @Test func undoIsRefusedWhenThePhotoWasChangedAgainLater() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            let first = try newPhoto(.orange), second = try newPhoto(.blue)
            let add = try #require(try ReceiptWriter.editPhoto(tx, to: first, context: w.ctx))
            let replace = try #require(try ReceiptWriter.editPhoto(tx, to: second, context: w.ctx))
            // 加照片也算「之后又改过」：撤更早的那条被拦，原因点名「照片」和后来那条
            let refusal = try #require(HistoryEngine.undoRefusal(add, context: w.ctx))
            #expect(refusal.reason == .changedLater)
            #expect(refusal.laterRecordID == replace.id)
            #expect(refusal.fields == [.photo])
            #expect(throws: HistoryEngine.UndoError.self) { try ReceiptWriter.undo(add, context: w.ctx) }
            #expect(tx.photoFileName == second)
            // 最近那条照常能撤；撤了之后更早那条才解开
            #expect(ReceiptWriter.latestRecord(touching: tx.id, context: w.ctx)?.id == replace.id)
            try ReceiptWriter.undo(replace, context: w.ctx)
            #expect(HistoryEngine.canUndo(add, context: w.ctx))
        }
    }

    @Test func deletingTheReceiptAndUndoingBringsThePhotoNameBack() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            let id = tx.id
            let name = try newPhoto(.purple)
            try ReceiptWriter.editPhoto(tx, to: name, context: w.ctx)
            let deleted = try ReceiptWriter.delete(tx, context: w.ctx)
            #expect(w.tx(id) == nil)
            #expect(PhotoStore.exists(name))                          // 删小票不删照片文件
            try ReceiptWriter.undo(deleted, context: w.ctx)
            let back = try #require(w.tx(id))
            #expect(back.photoFileName == name)
            #expect(PhotoAttachState.resolve(back.photoFileName) == .attached(name))
        }
    }

    @Test func movingOrMergingShopsLeavesThePhotoAlone() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            let name = try newPhoto(.cyan)
            try ReceiptWriter.editPhoto(tx, to: name, context: w.ctx)

            let coffee = try w.shop("coffee")
            try ReceiptWriter.editShop(tx, to: coffee, remember: false, context: w.ctx)
            #expect(tx.photoFileName == name)

            let source = try #require(ShopsEngine.allShops(context: w.ctx).first { ReceiptRules.sameShop(tx.category, $0.name) })
            let target = try #require(ShopsEngine.allShops(context: w.ctx).first { $0 !== source && !$0.isClosed })
            try ShopsEngine.merge(source, into: target, context: w.ctx)
            #expect(tx.photoFileName == name)
            #expect(PhotoStore.exists(name))
        }
    }

    // MARK: - 贴「保」抄照片（现有的）+ 题 366 B

    @Test func stickingWarrantyCopiesTheReceiptPhotoToTheItem() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            let name = try newPhoto(.orange)
            try ReceiptWriter.editPhoto(tx, to: name, context: w.ctx)
            try StickerEngine.set(.warranty, on: tx, context: w.ctx)
            let item = try #require(StickerEngine.warranty(forReceipt: tx.id, context: w.ctx))
            #expect(item.photoFileName == name)
        }
    }

    @Test func addingAPhotoAfterTheWarrantyStickerFillsTheItemInTheSameReceipt() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            try StickerEngine.set(.warranty, on: tx, context: w.ctx)
            let item = try #require(StickerEngine.warranty(forReceipt: tx.id, context: w.ctx))
            #expect(item.photoFileName == nil)
            let name = try newPhoto(.orange)
            let before = HistoryEngine.recent(limit: 200, context: w.ctx).count

            let record = try #require(try ReceiptWriter.editPhoto(tx, to: name, context: w.ctx))
            #expect(tx.photoFileName == name)
            #expect(item.photoFileName == name)
            #expect(HistoryEngine.recent(limit: 200, context: w.ctx).count == before + 1)      // 同一条回执，不另记
            #expect(record.titleZh.hasPrefix("加照片 ") && record.titleEn.hasPrefix("Photo added · "))   // 补保修件不另写字
            #expect(record.entityIDs == [tx.id, item.id])
            #expect(E6Test.opNames(record) == ["patchTransaction", "other"])
            let ops = try #require(record.undoPlan?.ops)
            #expect(ops.contains { op in
                if case .patchWarrantyPhoto(let id, let after, let beforeName) = op { return id == item.id && after == name && beforeName == nil }
                return false
            })

            // 撤销一起退
            try ReceiptWriter.undo(record, context: w.ctx)
            #expect(tx.photoFileName == nil)
            #expect(item.photoFileName == nil)
        }
    }

    @Test func replacingAPhotoAlsoFillsAnItemThatHasNoPhotoYet() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            let old = try newPhoto(.red), fresh = try newPhoto(.blue)
            try ReceiptWriter.editPhoto(tx, to: old, context: w.ctx)
            try StickerEngine.set(.warranty, on: tx, context: w.ctx)
            let item = try #require(StickerEngine.warranty(forReceipt: tx.id, context: w.ctx))
            item.photoFileName = nil                                   // 保修件这边没有（例：保修页里「不要了」存过）
            try w.ctx.save()
            let record = try #require(try ReceiptWriter.editPhoto(tx, to: fresh, context: w.ctx))
            #expect(record.titleZh.hasPrefix("换照片 "))
            #expect(item.photoFileName == fresh)
            try ReceiptWriter.undo(record, context: w.ctx)
            #expect(tx.photoFileName == old)
            #expect(item.photoFileName == nil)
        }
    }

    @Test func anItemThatAlreadyHasAPhotoIsLeftAlone() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            try StickerEngine.set(.warranty, on: tx, context: w.ctx)
            let item = try #require(StickerEngine.warranty(forReceipt: tx.id, context: w.ctx))
            let own = try newPhoto(.green), receiptPhoto = try newPhoto(.orange)
            item.photoFileName = own
            try w.ctx.save()
            let record = try #require(try ReceiptWriter.editPhoto(tx, to: receiptPhoto, context: w.ctx))
            #expect(item.photoFileName == own)
            #expect(record.entityIDs == [tx.id])
            #expect(E6Test.opNames(record) == ["patchTransaction"])
        }
    }

    @Test func anItemWhosePhotoFileIsGoneCountsAsHavingNoPhoto() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            try StickerEngine.set(.warranty, on: tx, context: w.ctx)
            let item = try #require(StickerEngine.warranty(forReceipt: tx.id, context: w.ctx))
            let dead = try newPhoto(.red)
            PhotoStore.delete(dead)
            item.photoFileName = dead
            try w.ctx.save()
            let name = try newPhoto(.orange)
            try ReceiptWriter.editPhoto(tx, to: name, context: w.ctx)
            #expect(item.photoFileName == name)
        }
    }

    @Test func removingTheReceiptPhotoLeavesTheItemAlone() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            let name = try newPhoto(.orange)
            try ReceiptWriter.editPhoto(tx, to: name, context: w.ctx)
            try StickerEngine.set(.warranty, on: tx, context: w.ctx)
            let item = try #require(StickerEngine.warranty(forReceipt: tx.id, context: w.ctx))
            #expect(item.photoFileName == name)
            let record = try #require(try ReceiptWriter.editPhoto(tx, to: nil, context: w.ctx))
            #expect(tx.photoFileName == nil)
            #expect(item.photoFileName == name)
            #expect(E6Test.opNames(record) == ["patchTransaction"])
        }
    }

    /// 题 462 B：换照片时，保修件拿的正好是小票原来那张（文件名相同）⇒ 跟着换成新的；同一条回执、撤销一起退。
    @Test func replacingThePhotoAlsoSwapsAnItemHoldingTheSameOldPhoto() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            let old = try newPhoto(.red), fresh = try newPhoto(.blue)
            try ReceiptWriter.editPhoto(tx, to: old, context: w.ctx)
            try StickerEngine.set(.warranty, on: tx, context: w.ctx)
            let item = try #require(StickerEngine.warranty(forReceipt: tx.id, context: w.ctx))
            #expect(item.photoFileName == old)                      // 贴「保」时抄了小票这张
            let count = HistoryEngine.recent(limit: 200, context: w.ctx).count

            let record = try #require(try ReceiptWriter.editPhoto(tx, to: fresh, context: w.ctx))
            #expect(record.titleZh.hasPrefix("换照片 ") && record.titleEn.hasPrefix("Photo replaced · "))
            #expect(tx.photoFileName == fresh)
            #expect(item.photoFileName == fresh)
            #expect(HistoryEngine.recent(limit: 200, context: w.ctx).count == count + 1, "同一条回执，不另记")
            #expect(record.entityIDs == [tx.id, item.id])
            #expect(E6Test.opNames(record) == ["patchTransaction", "other"])
            let ops = try #require(record.undoPlan?.ops)
            #expect(ops.contains { op in
                if case .patchWarrantyPhoto(let id, let after, let beforeName) = op { return id == item.id && after == fresh && beforeName == old }
                return false
            })

            try ReceiptWriter.undo(record, context: w.ctx)           // 撤销一起退
            #expect(tx.photoFileName == old)
            #expect(item.photoFileName == old)
        }
    }

    /// 保修件拿的是别的照片 ⇒ 换小票照片不动它（一样不看对方的文件在不在）。
    @Test func replacingThePhotoLeavesAnItemHoldingADifferentPhotoAlone() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            let old = try newPhoto(.red), own = try newPhoto(.green), fresh = try newPhoto(.blue)
            try ReceiptWriter.editPhoto(tx, to: old, context: w.ctx)
            try StickerEngine.set(.warranty, on: tx, context: w.ctx)
            let item = try #require(StickerEngine.warranty(forReceipt: tx.id, context: w.ctx))
            item.photoFileName = own
            try w.ctx.save()
            let record = try #require(try ReceiptWriter.editPhoto(tx, to: fresh, context: w.ctx))
            #expect(tx.photoFileName == fresh)
            #expect(item.photoFileName == own)
            #expect(record.entityIDs == [tx.id])
            #expect(E6Test.opNames(record) == ["patchTransaction"])
        }
    }

    /// 题 464 B：图存不进 `PhotoStore` 不再悄悄返回——走失败回调（A6 / C9 各自把现成的「卡纸了」放进失败位）。
    @Test func aPhotoThatCannotBeSavedCallsTheFailureHook() {
        struct DiskFull: Error {}
        var replaced: [String] = [], failures = 0
        PhotoAttachRow.store(UIImage(), save: { _ in throw DiskFull() },
                             onReplace: { replaced.append($0) }, onSaveFailed: { failures += 1 })
        #expect(replaced.isEmpty && failures == 1)
        PhotoAttachRow.store(UIImage(), save: { _ in "ok.jpg" },
                             onReplace: { replaced.append($0) }, onSaveFailed: { failures += 1 })
        #expect(replaced == ["ok.jpg"] && failures == 1, "存得进去照旧只交文件名")
    }

    /// 失败位放的字就是两页现成的那一句（不写新字）：A6 `ReceiptCopy.paperJam`、C9 `StickerCopy.paperJam()`。
    @Test func theFailureLinesAreTheExistingPaperJamLines() {
        #expect(ReceiptCopy.paperJam == StickerCopy.paperJam(), "A6 和 C9 放的是同一句")
        #expect(StickerCopy.paperJam("zh-Hans") == "出票口卡纸了，再来一次")
        #expect(StickerCopy.paperJam("en") == "The printer jammed, try again")
    }

    @Test func aTornOffOrDeletedWarrantyIsNotFilled() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            // 撕了「保」：保修件跟着没了，小票不再贴着保
            let a = try nandos(w)
            try StickerEngine.set(.warranty, on: a, context: w.ctx)
            try StickerEngine.remove(.warranty, on: a, context: w.ctx)
            let photoA = try newPhoto(.orange)
            let recordA = try #require(try ReceiptWriter.editPhoto(a, to: photoA, context: w.ctx))
            #expect(E6Test.opNames(recordA) == ["patchTransaction"])
            #expect(E6Test.warranties(w.ctx).allSatisfy { $0.transactionID != a.id })

            // 在保修页里删了那一件（连带撕了小票上的「保」）
            let b = try #require(w.tx(MockupFixture.IDs.todayTesco))
            try StickerEngine.set(.warranty, on: b, context: w.ctx)
            let item = try #require(StickerEngine.warranty(forReceipt: b.id, context: w.ctx))
            try StickerEngine.deleteWarranty(item, context: w.ctx)
            let photoB = try newPhoto(.blue)
            let recordB = try #require(try ReceiptWriter.editPhoto(b, to: photoB, context: w.ctx))
            #expect(E6Test.opNames(recordB) == ["patchTransaction"])
            #expect(E6Test.warranties(w.ctx).allSatisfy { $0.transactionID != b.id })
        }
    }

    @Test func anExpiredAndArchivedItemIsStillFilled() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            try StickerEngine.set(.warranty, on: tx, context: w.ctx)
            let item = try #require(StickerEngine.warranty(forReceipt: tx.id, context: w.ctx))
            item.archivedAt = item.until                               // 过保收起来了；小票上的「保」是历史，还在
            try w.ctx.save()
            let name = try newPhoto(.orange)
            try ReceiptWriter.editPhoto(tx, to: name, context: w.ctx)  // 不看过没过保修期
            #expect(item.photoFileName == name)
        }
    }

    @Test func undoOnlyTakesBackTheItemPhotoItWroteItself() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            try StickerEngine.set(.warranty, on: tx, context: w.ctx)
            let item = try #require(StickerEngine.warranty(forReceipt: tx.id, context: w.ctx))
            let name = try newPhoto(.orange), later = try newPhoto(.blue)
            let record = try #require(try ReceiptWriter.editPhoto(tx, to: name, context: w.ctx))
            // 之后保修页又给那一件换了一张，并改了名字：退小票这条时，保修件那一格对不上 ⇒ 保修件原样留着（只退小票那一半）
            try StickerEngine.updateWarranty(item, name: .set("洗衣机"), photoFileName: .set(later), context: w.ctx)
            try ReceiptWriter.undo(record, context: w.ctx)
            #expect(tx.photoFileName == nil)
            #expect(item.photoFileName == later)
            #expect(item.name == "洗衣机")
        }
    }

    @Test func undoKeepsLaterEditsToTheItemWhenThePhotoIsStillTheSame() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            try StickerEngine.set(.warranty, on: tx, context: w.ctx)
            let item = try #require(StickerEngine.warranty(forReceipt: tx.id, context: w.ctx))
            let name = try newPhoto(.orange)
            let record = try #require(try ReceiptWriter.editPhoto(tx, to: name, context: w.ctx))
            try StickerEngine.updateWarranty(item, name: .set("洗衣机"), context: w.ctx)     // 只改名字，照片没动
            try ReceiptWriter.undo(record, context: w.ctx)
            #expect(item.photoFileName == nil)                          // 照片一起退
            #expect(item.name == "洗衣机")                                // 名字不被整份快照带回去
        }
    }

    // MARK: - 载荷

    @Test func theNewPayloadCaseRoundTripsAndOldPayloadsStillDecode() throws {
        let id = UUID()
        let plan = UndoPlan(.patchWarrantyPhoto(id: id, after: "b.jpg", before: nil),
                            .deleteWarranty(id: id),
                            .revokeAwards([id]))
        let data = try JSONEncoder().encode(plan)
        let decoded = try JSONDecoder().decode(UndoPlan.self, from: data)
        #expect(decoded.ops.count == 3)
        if case .patchWarrantyPhoto(let gotID, let after, let before) = decoded.ops[0] {
            #expect(gotID == id && after == "b.jpg" && before == nil)
        } else {
            Issue.record("第一条载荷没有解成 patchWarrantyPhoto")
        }
        // 没有 `before` 键（nil 编码时不写这个键）、再带上 `before` 都解得开
        let bare = #"{"ops":[{"patchWarrantyPhoto":{"id":"\#(id.uuidString)","after":"b.jpg"}}]}"#
        let withBefore = #"{"ops":[{"patchWarrantyPhoto":{"id":"\#(id.uuidString)","after":"b.jpg","before":"a.jpg"}}]}"#
        let cases: [(String, String?)] = [(bare, nil), (withBefore, "a.jpg")]
        for (text, expected) in cases {
            let plan = try JSONDecoder().decode(UndoPlan.self, from: Data(text.utf8))
            guard case .patchWarrantyPhoto(_, _, let before)? = plan.ops.first else {
                Issue.record("没有解成 patchWarrantyPhoto")
                continue
            }
            #expect(before == expected)
        }
        // 这一版之前记下的几种载荷（保修件整份写回、删保修件、收章）照样解得开
        let oldKinds = #"{"ops":[{"deleteWarranty":{"id":"\#(id.uuidString)"}},{"revokeAwards":{"_0":["\#(id.uuidString)"]}}]}"#
        let old = try JSONDecoder().decode(UndoPlan.self, from: Data(oldKinds.utf8))
        #expect(old.ops.count == 2)
    }

    @Test func theNewChangeKindHasAStableRawValue() {
        #expect(ChangeKind(rawValue: "editPhoto") == .editPhoto)
        #expect(ChangeKind.allCases.count == Set(ChangeKind.allCases.map(\.rawValue)).count)
    }

    @Test func backupRoundTripCarriesEditPhotoRecordsAndPhotoNames() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            try StickerEngine.set(.warranty, on: tx, context: w.ctx)
            let name = try newPhoto(.orange)
            let record = try #require(try ReceiptWriter.editPhoto(tx, to: name, context: w.ctx))
            let id = tx.id
            let data = try ExportEngine.backupJSON(context: w.ctx)
            try ExportEngine.restore(from: data, context: w.ctx)
            let back = try #require(w.tx(id))
            #expect(back.photoFileName == name)
            let restored = try #require(HistoryEngine.record(id: record.id, context: w.ctx))
            #expect(restored.changeKind == .editPhoto)
            #expect(restored.titleZh == record.titleZh && restored.titleEn == record.titleEn)
            #expect(restored.undoPlan?.ops.count == record.undoPlan?.ops.count)
        }
    }

    // MARK: - 回执页

    @Test func tappingTheReceiptInHistoryGoesToTheReceiptPage() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            let record = try #require(try ReceiptWriter.editPhoto(tx, to: try newPhoto(), context: w.ctx))
            #expect(HistoryModel.destination(for: record, context: w.ctx) == .route(.receipt(tx.id)))
        }
    }

    @Test func undoneCardTitleUsesTheReceiptTitleWithoutNewWords() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            let record = try #require(try ReceiptWriter.editPhoto(tx, to: try newPhoto(), context: w.ctx))
            // D6「撤的是 14:05「…」」直接用这条标题（默认分支），不用另写一个动作名
            #expect(KeeperStubUndone.actionName(record, lang: "zh-Hans") == record.titleZh)
            #expect(KeeperStubUndone.actionName(record, lang: "en") == record.titleEn)
            #expect(KeeperStubUndone.result(of: record, lang: "zh-Hans") == nil)
        }
    }

    // MARK: - 写不进去

    @Test func aFailedWriteDeletesTheFreshFileAndKeepsTheOldOne() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            let old = try newPhoto(.orange)
            try ReceiptWriter.editPhoto(tx, to: old, context: w.ctx)
            let records = HistoryEngine.recent(limit: 200, context: w.ctx).count
            let fresh = try newPhoto(.blue)

            // 账本打不开（降级）：回执记不下去 ⇒ 小票照片回到原来那张，刚存的那张文件删掉，原来那张不动
            let line = LedgerStoreHealth.$forcedDegraded.withValue(true) {
                ReceiptPhotoRow.commit(fresh, receiptID: tx.id, context: w.ctx)
            }
            #expect(line == AssistantPreviewCopy.databaseUnavailable(AppLanguage.current))
            #expect(tx.photoFileName == old)
            #expect(!PhotoStore.exists(fresh))
            #expect(PhotoStore.exists(old))
            #expect(HistoryEngine.recent(limit: 200, context: w.ctx).count == records)

            // 去掉也一样：写不进去 ⇒ 原来那张还在小票上、文件还在
            let removeLine = LedgerStoreHealth.$forcedDegraded.withValue(true) {
                ReceiptPhotoRow.commit(nil, receiptID: tx.id, context: w.ctx)
            }
            #expect(removeLine == AssistantPreviewCopy.databaseUnavailable(AppLanguage.current))
            #expect(tx.photoFileName == old)
            #expect(PhotoStore.exists(old))
        }
    }

    @Test func aFailedWriteOnAReceiptWithAWarrantyItemLeavesBothAsTheyWere() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            try StickerEngine.set(.warranty, on: tx, context: w.ctx)
            let item = try #require(StickerEngine.warranty(forReceipt: tx.id, context: w.ctx))
            let fresh = try newPhoto(.blue)
            let line = LedgerStoreHealth.$forcedDegraded.withValue(true) {
                ReceiptPhotoRow.commit(fresh, receiptID: tx.id, context: w.ctx)
            }
            #expect(line == AssistantPreviewCopy.databaseUnavailable(AppLanguage.current))
            #expect(tx.photoFileName == nil)
            #expect(item.photoFileName == nil)
            #expect(!PhotoStore.exists(fresh))
        }
    }

    @Test func aWriteThatThrowsOutsideDegradedModeUsesThePrinterJamLine() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try nandos(w)
            // 不合法的文件名：写不进去，也没有「刚存的文件」可删
            let line = ReceiptPhotoRow.commit("../escape.jpg", receiptID: tx.id, context: w.ctx)
            #expect(line == L("出票口卡纸了，再来一次", "The printer jammed, try again"))
            #expect(tx.photoFileName == nil)
            // 成功 = 返回 nil、照片写进去
            let name = try newPhoto(.orange)
            #expect(ReceiptPhotoRow.commit(name, receiptID: tx.id, context: w.ctx) == nil)
            #expect(tx.photoFileName == name)
        }
    }

    @Test func theKeptCopyLineIsPinnedInBothLanguages() {
        #expect(ReceiptCopy.photoValue("zh-Hans") == "小票照片 · 1 张")
        #expect(ReceiptCopy.photoValue("en") == "Receipt photo · 1")
    }
}
