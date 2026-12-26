//
//  PhotoStore.swift
//  finance · v7 引擎（P1-E6：位置与地图 · 贴纸 · 导出）
//
//  照片（保修发票、鞋盒附图）存在 App 容器的 `Documents/Photos/<uuid>.jpg`（用户决策 14）。
//  库里只存文件名（`Transaction.photoFileName` / `WarrantyItem.photoFileName`），⛔ 不存整条路径：
//  App 容器的路径每次重装都会换 UUID，存文件名才找得回来。
//
//  · 写：JPEG 质量 0.85（简报定的数）；文件名 = 新 UUID + ".jpg"，⛔ 不用商户名之类的用户文字当文件名。
//  · 读：只认「一层文件名」——带 `/`、`..` 或空串一律当找不到（备份是可以手改的 JSON，⛔ 别让它指到容器外面去）。
//  · 删：撕掉贴纸 / 删保修件时**不删照片**（回执撤销要能把那一行原样拿回来，照片还得在）；`delete` 只给以后的清理用。
//  · JSON 备份只带文件名不带照片本身：换机恢复后照片找不到 → `load` 返回 nil，界面照「没有照片」画（E6-NOTES 写明）。
//

import Foundation
import UIKit

enum PhotoStore {

    /// `Documents/` 下面的子目录名。
    static let folderName = "Photos"

    /// JPEG 压缩质量（简报：0.85）。
    static let jpegQuality: CGFloat = 0.85

    /// 测试用：把根目录换到临时目录（nil = 真的 `Documents/Photos/`）。
    nonisolated(unsafe) static var directoryOverride: URL?

    enum Failure: Error, Equatable {
        /// 这张图编不成 JPEG（空图 / 零尺寸）。
        case notEncodable
        /// 找不到 Documents 目录（理论上不会发生）。
        case noDocumentsDirectory
    }

    /// 照片目录（不存在就建）。
    static func directory() throws -> URL {
        let root: URL
        if let override = directoryOverride {
            root = override
        } else {
            guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
                throw Failure.noDocumentsDirectory
            }
            root = docs.appendingPathComponent(folderName, isDirectory: true)
        }
        if !FileManager.default.fileExists(atPath: root.path) {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        }
        return root
    }

    /// 存一张图，返回文件名（`<uuid>.jpg`）。
    @discardableResult
    static func save(_ image: UIImage) throws -> String {
        guard image.size.width > 0, image.size.height > 0,
              let data = image.jpegData(compressionQuality: jpegQuality) else { throw Failure.notEncodable }
        let name = UUID().uuidString + ".jpg"
        try data.write(to: try directory().appendingPathComponent(name), options: .atomic)
        return name
    }

    /// 按文件名读图；文件不在 / 名字不合法 → nil。
    static func load(_ fileName: String) -> UIImage? {
        guard let url = url(for: fileName),
              let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    /// 文件名 → 完整路径（名字不合法 → nil）。⚠️ 只拼路径，不检查文件在不在。
    static func url(for fileName: String) -> URL? {
        guard isPlainFileName(fileName), let dir = try? directory() else { return nil }
        return dir.appendingPathComponent(fileName)
    }

    /// 这张照片还在不在磁盘上。
    static func exists(_ fileName: String) -> Bool {
        guard let url = url(for: fileName) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    /// 删一张（不在就算了）。
    static func delete(_ fileName: String) {
        guard let url = url(for: fileName) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// 只认一层文件名：非空、不含 `/`、不是 `.` / `..`、不以 `.` 开头。
    static func isPlainFileName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed == name else { return false }
        guard !name.contains("/"), !name.contains("\\"), !name.hasPrefix(".") else { return false }
        return true
    }
}
