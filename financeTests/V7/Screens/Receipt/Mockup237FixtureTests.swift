//
//  Mockup237FixtureTests.swift
//  financeTests · v7 屏幕组 U2 · 稿图 237「一张小票 · 有照片」的 App 夹具（`-v7Screen 237-entry-photo`）
//
//  钉住：237 登记了且 id 不重复、push 的是 14 那张小票（昨天补记的 Nando's）；挂上去的是一张画出来的图、固定文件名
//  （每拍一次不往 `Documents/Photos` 多攒文件——68 屏用 `PhotoStore.save`，每次一个新 UUID 名）；直接改格、不记回执（夹具是内存库，
//  多一条回执会让「撤销」钮的样子和 14 不一样）；PHOTO 一行按「有照片」画（`PhotoAttachState`）。
//  照片文件放临时目录（`PhotoStore.directoryOverride`）。套件挂 `.v7Serial`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct Mockup237FixtureTests {

    /// 照片目录换成临时目录，跑完复原并删掉。
    private func withStore<T>(_ body: () throws -> T) rethrows -> T {
        let dir = E6Test.tempDirectory("mockup237")
        PhotoStore.directoryOverride = dir
        defer { PhotoStore.directoryOverride = nil; try? FileManager.default.removeItem(at: dir) }
        return try body()
    }

    private func receiptRecordCount(_ context: ModelContext) -> Int {
        (try? context.fetchCount(FetchDescriptor<ChangeRecord>())) ?? -1
    }

    @Test("237 登记了、id 不重复；跑它 push 的是 14 那张小票")
    func registeredAndPushesTheReceipt() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let all = MockupScreenRegistry.all().map(\.id)
            #expect(all.contains("237-entry-photo"))
            #expect(Set(all).count == all.count, "稿图屏的 id 有重复")
            let router = AppRouter()
            #expect(MockupScreenRegistry.run(id: "237-entry-photo", router: router, context: w.ctx,
                                             screens: MockupScreenRegistry.all(), allowed: true))
            #expect(router.path == [.receipt(MockupFixture.IDs.yesterdayNandos)])
            let tx = try #require(w.tx(MockupFixture.IDs.yesterdayNandos))
            #expect(tx.photoFileName == MockupScreensU2.samplePhotoFileName)
        }
    }

    @Test("挂上去的是固定文件名的那一张画出来的图：文件在、读得出、算「有照片」，不记回执")
    func attachesTheFixedSamplePhoto() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try #require(w.tx(MockupFixture.IDs.yesterdayNandos))
            #expect(tx.photoFileName == nil, "夹具里的小票原本都没有照片")
            let name = MockupScreensU2.samplePhotoFileName
            #expect(PhotoStore.isOwnFileName(name), "文件名要是 PhotoStore 认的那种（UUID 大写 + .jpg）")
            let records = receiptRecordCount(w.ctx)

            MockupScreensU2.attachSampleReceiptPhoto(context: w.ctx)

            #expect(tx.photoFileName == name)
            #expect(PhotoStore.exists(name))
            #expect(PhotoStore.load(name) != nil, "写进去的得是一张读得出来的图")
            #expect(PhotoAttachState.resolve(tx.photoFileName) == .attached(name))
            #expect(receiptRecordCount(w.ctx) == records, "夹具直接改格，不记回执")
        }
    }

    @Test("再拍一次（新一趟启动 = 新内存库、文件还在）不多出文件、文件内容不变")
    func runningItAgainAddsNoFile() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try #require(w.tx(MockupFixture.IDs.yesterdayNandos))
            let name = MockupScreensU2.samplePhotoFileName
            MockupScreensU2.attachSampleReceiptPhoto(context: w.ctx)
            let url = try #require(PhotoStore.url(for: name))
            let before = try Data(contentsOf: url)
            #expect(try PhotoStore.ownFileNames() == [name])

            // 新的一趟启动：内存库是新的（小票又没有照片了），照片目录里文件还在。
            tx.photoFileName = nil
            try w.ctx.save()
            MockupScreensU2.attachSampleReceiptPhoto(context: w.ctx)

            #expect(tx.photoFileName == name)
            #expect(try PhotoStore.ownFileNames() == [name], "目录里还是只有这一个文件")
            #expect(try Data(contentsOf: url) == before, "已经在的文件不重写")
        }
    }

    @Test("文件被维护清掉之后（非夹具的启动里 photoSweep 会清它）下一趟再画一张")
    func rewritesAfterTheFileWasSwept() throws {
        try withStore {
            let w = try U2World()
            defer { w.tearDown() }
            let tx = try #require(w.tx(MockupFixture.IDs.yesterdayNandos))
            let name = MockupScreensU2.samplePhotoFileName
            MockupScreensU2.attachSampleReceiptPhoto(context: w.ctx)
            PhotoStore.delete(name)
            #expect(!PhotoStore.exists(name))

            tx.photoFileName = nil
            try w.ctx.save()
            MockupScreensU2.attachSampleReceiptPhoto(context: w.ctx)

            #expect(PhotoStore.exists(name))
            #expect(tx.photoFileName == name)
        }
    }
}
