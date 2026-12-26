//
//  PhotoStore.swift
//  finance · v7 引擎（P1-E6：位置与地图 · 贴纸 · 导出）
//
//  照片（保修发票、鞋盒附图）存在 App 容器的 `Documents/Photos/<uuid>.jpg`（用户决策 14）。
//  库里只存文件名（`Transaction.photoFileName` / `WarrantyItem.photoFileName`），⛔ 不存整条路径：
//  App 容器的路径每次重装都会换 UUID，存文件名才找得回来。
//
//  · 写：JPEG 质量 `jpegQuality`（0.85，简报定的数）；长边超过 `maxLongEdge`（3,000 像素）的等比缩到它，不够的不放大（按像素算，不是按点数）；
//    带方向的图（相机原图）把方向画进像素，存出来的图在哪儿看都是正的；重新编码，所以原图里的定位等元数据不会带进来。
//    已经存着的照片不回头动。文件名 = 新 UUID + ".jpg"，⛔ 不用商户名之类的用户文字当文件名。
//  · 读：只认「一层文件名」——带 `/`、`..` 或空串一律当找不到（备份是可以手改的 JSON，⛔ 别让它指到容器外面去）。
//  · 删：撕掉贴纸 / 删保修件 / 删小票 / 去掉小票上的照片时**不当场删照片**（回执撤销要能把那一行原样拿回来，照片还得在）。
//    文件只有两种死法：① C9 保修页 / A6 小票页「这一趟新存的、最后没用上」的那张，界面当场 `delete`；② 维护里的 `PhotoSweep`（`StreetMaintenance` 的 `photoSweep` 一步）
//    清掉「谁也不指着」的：库里没有小票 / 保修件指着、剩下的回执载荷里也没有、不是这一趟存的、名字是 `ownFileNames` 认的那种（题 365 B，所有者选了 B，见 RULINGS 176）；
//    **换了整本账之后 `PhotoSweep.quietDaysAfterLedgerReplaced`（30）天里一张都不清**（换进一份旧备份的那一下，原来账本用到的照片不能当场就没了，照片不进备份、删了找不回来）；
//    **这台手机第一次跑到清照片这一步（升到 1.1 的第一次启动）也只记下时刻、不清，之后同样 30 天里一张都不清**（1.0 没有这一步和换账本的记号，1.0 里换过整本账的人升上来不能被当场清掉；所有者已定，题 520 A，`docs/v7/ai/RULINGS.md` 第 185 条）。
//  · 这一趟存过的：`save` 在进程里记一份文件名（只在内存里，进程一退就没了），`PhotoSweep` 跳过它们 —— C9 正开着、还没按「保存」的那张和 A6 刚存还没写进库的那张不会被误删。
//    ⛔ 不拿文件的修改时间当「刚存」的判据：读文件时间戳是苹果要在隐私清单里另报理由的那类 API，`PrivacyInfo.xcprivacy` 这一轮不碰。
//  · JSON 备份只带文件名不带照片本身：换机恢复后照片找不到 → `load` 返回 nil，界面照「没有照片」画（E6-NOTES 写明）。
//

import Foundation
import ImageIO
import UIKit

enum PhotoStore {

    /// `Documents/` 下面的子目录名。
    static let folderName = "Photos"

    /// JPEG 压缩质量（简报：0.85）。
    static let jpegQuality: CGFloat = 0.85

    /// 存的时候长边最多这么多像素：超过的等比缩到它，不够的不放大。
    static let maxLongEdge: CGFloat = 3000

    /// PDF 里附图的长边（像素）：照片进 PDF 前先缩到这么大（`loadForPDF`）。
    /// 怎么来的：PDF 里照片框最大 `ExportEngine.shoeboxPhotoBoxWidth` 点宽，2,000 像素 ÷ 那个宽 ≈ 4 像素 / 点（约 290 dpi），打印出来够清楚；
    /// 存的原图长边最多 3,000（`maxLongEdge`），2,000 的面积是它的 44%。
    static let pdfLongEdge: CGFloat = 2000

    /// PDF 里附图重新编成 JPEG 的质量。
    static let pdfJPEGQuality: CGFloat = 0.8

    /// 测试用：把根目录换到临时目录（nil = 真的 `Documents/Photos/`）。
    nonisolated(unsafe) static var directoryOverride: URL?

    /// 这一趟（进程）里 `save` 存过的文件名；只在内存里。`PhotoSweep` 靠它跳过「刚存、可能还没写进库」的文件。
    nonisolated(unsafe) private static var savedThisLaunch: Set<String> = []
    private static let savedLock = NSLock()

    /// 这个文件是不是这一趟存的。
    static func wasSavedThisLaunch(_ fileName: String) -> Bool {
        savedLock.lock(); defer { savedLock.unlock() }
        return savedThisLaunch.contains(fileName)
    }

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

    /// 存一张图，返回文件名（`<uuid>.jpg`）。长边超过 `maxLongEdge` 的先缩小；带方向的先把方向画进像素。
    @discardableResult
    static func save(_ image: UIImage) throws -> String {
        guard image.size.width > 0, image.size.height > 0,
              let data = jpegData(for: image) else { throw Failure.notEncodable }
        let name = UUID().uuidString + ".jpg"
        try data.write(to: try directory().appendingPathComponent(name), options: .atomic)
        savedLock.lock(); savedThisLaunch.insert(name); savedLock.unlock()
        return name
    }

    /// 编成要存的 JPEG：既不用缩、方向又是正的，就照原样编；否则按像素重画一遍（缩小 / 把方向画进像素）再编。
    private static func jpegData(for image: UIImage) -> Data? {
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        let longEdge = max(pixelWidth, pixelHeight)
        let shrink = longEdge > maxLongEdge
        guard shrink || image.imageOrientation != .up else {
            return image.jpegData(compressionQuality: jpegQuality)
        }
        let ratio = shrink ? maxLongEdge / longEdge : 1
        let target = CGSize(width: max(1, (pixelWidth * ratio).rounded()), height: max(1, (pixelHeight * ratio).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1                    // 画布一点 = 一像素
        format.opaque = true                // JPEG 没有透明；带透明的图垫白底
        format.preferredRange = .standard   // 不要宽色域 / 浮点画布（一张 3,000 像素的图要多占几倍内存）
        let redrawn = UIGraphicsImageRenderer(size: target, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: target))
            image.draw(in: CGRect(origin: .zero, size: target))   // draw(in:) 会按 imageOrientation 画正
        }
        return redrawn.jpegData(compressionQuality: jpegQuality)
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

    /// 照片目录里直接一层、普通文件、名字正好是 `save` 起的那种（`<UUID 大写>.jpg`）的那些文件名（`PhotoSweep` 的候选）。
    /// 别的一概不返回：用户在「文件」App 里放进去的东西、子文件夹、名字对不上的。目录读不了 → 抛出。
    static func ownFileNames() throws -> [String] {
        let dir = try directory()
        let urls = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isRegularFileKey],
                                                               options: [.skipsSubdirectoryDescendants])
        return urls.compactMap { url -> String? in
            let name = url.lastPathComponent
            guard isOwnFileName(name),
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { return nil }
            return name
        }
    }

    /// 名字是不是 `save` 起的那种：`UUID().uuidString + ".jpg"`（前半段按 UUID 解得开，且和它的大写写法一字不差）。
    static func isOwnFileName(_ name: String) -> Bool {
        guard name.hasSuffix(".jpg") else { return false }
        let stem = String(name.dropLast(4))
        guard let uuid = UUID(uuidString: stem) else { return false }
        return uuid.uuidString == stem
    }

    /// 给 PDF 用的读法：长边超过 `pdfLongEdge` 的用 ImageIO 直接解成缩小的（不把整张大图解开），按 `pdfJPEGQuality` 重新编成 JPEG 再交出去；
    /// 本来就不超过的原样用文件里的 JPEG。⚠️ 交出去的 `UIImage` 是从 JPEG 数据解出来的（不是画出来的位图）：往 PDF 里画的时候 Core Graphics 认得出来、
    /// 原样嵌 JPEG（`/Filter /DCTDecode`），PDF 才不会被无损位图撑大。方向按 EXIF 转正。文件不在 / 名字不合法 / 读不出 → nil。
    static func loadForPDF(_ fileName: String) -> UIImage? {
        guard let url = url(for: fileName),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let pixelWidth = (props?[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let pixelHeight = (props?[kCGImagePropertyPixelHeight] as? Int) ?? 0
        guard CGFloat(max(pixelWidth, pixelHeight)) > pdfLongEdge else { return load(fileName) }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceShouldCacheImmediately: true,
                                        kCGImageSourceThumbnailMaxPixelSize: Int(pdfLongEdge)]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let data = UIImage(cgImage: thumb).jpegData(compressionQuality: pdfJPEGQuality) else { return load(fileName) }
        return UIImage(data: data) ?? load(fileName)
    }

    /// 只认一层文件名：非空、不含 `/`、不是 `.` / `..`、不以 `.` 开头。
    static func isPlainFileName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed == name else { return false }
        guard !name.contains("/"), !name.contains("\\"), !name.hasPrefix(".") else { return false }
        return true
    }
}
