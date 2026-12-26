//
//  PhotoAttachStateTests.swift
//  financeTests · 共用的 PHOTO 一行（C9 保修页、A6 小票页）判「现在算有照片还是没有」：
//  没有文件名 / 文件在 / 文件名在、文件不在（换手机、从备份恢复之后）。
//

import Testing
import Foundation
import UIKit
@testable import finance

@Suite(.v7Serial)
@MainActor
struct PhotoAttachStateTests {

    private func withTempStore(_ body: () throws -> Void) rethrows {
        let dir = E6Test.tempDirectory("photoattach")
        PhotoStore.directoryOverride = dir
        defer { PhotoStore.directoryOverride = nil; try? FileManager.default.removeItem(at: dir) }
        try body()
    }

    @Test func noFileNameMeansNoPhoto() {
        let state = PhotoAttachState.resolve(nil)
        #expect(state == .none)
        #expect(!state.hasPhoto)
        #expect(!PhotoAttachState.resolve("").hasPhoto)
    }

    @Test func aFileThatIsThereCountsAsAPhoto() throws {
        try withTempStore {
            let name = try PhotoStore.save(E6Test.solidImage(.orange))
            let state = PhotoAttachState.resolve(name)
            #expect(state == .attached(name))
            #expect(state.hasPhoto)
        }
    }

    @Test func aFileNameWhoseFileIsGoneCountsAsNoPhoto() throws {
        try withTempStore {
            // 库里 / 草稿里记着名字，文件已经不在（换了手机、从备份恢复）：按「没有」画，〔拍〕〔选〕照常能点
            let name = try PhotoStore.save(E6Test.solidImage(.orange))
            PhotoStore.delete(name)
            let state = PhotoAttachState.resolve(name)
            #expect(state == .none)
            #expect(!state.hasPhoto)
            // 从没存过的名字、指到容器外面去的名字，同样不算
            #expect(!PhotoAttachState.resolve("\(UUID().uuidString).jpg").hasPhoto)
            #expect(!PhotoAttachState.resolve("../\(name)").hasPhoto)
        }
    }
}
