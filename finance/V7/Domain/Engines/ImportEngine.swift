//
//  ImportEngine.swift
//  finance · v7 引擎（P1-E6：导入备份）
//
//  53 屏「换过手机？导入备份」/ 16b 的导入：系统文件选择器选一份文件 → 读 → `ExportEngine.restore`。
//  这里只管「读文件 + 出错时说一句人话」，恢复本身（核查、清空 + 导入、失败回滚）在 `ExportEngine.restore`。
//
//  · 只认 v7 的 JSON 备份（用户决策 16：不兼容上架前内部老版本的备份，那种备份没有 `format` 那一格；已上架的 Smart Tally 1.0 导出的备份格式名和版本号与 1.1 一样，照样导得进来）。53 屏那行写着「CSV / JSON」—— CSV 是导出看的表格，
//    ⛔ 不做 CSV 导入（1.0 `LedgerCSV` 文件头的裁定：列映射是另一个量级，外来的店名会污染掌柜的店名词表）；选了 CSV 就说一句换 JSON。
//  · 文件选择器给的 URL 在沙盒外：读之前 `startAccessingSecurityScopedResource`，读完放掉。
//  · 一份备份最大读 200 MB（再大多半选错了文件，读进内存会把 App 撑爆）。
//  · 错误分档说话（照 1.0 `LedgerImportFlow` 的教训：读不出 / 文件坏 / 存不下是三件事，⛔ 别混成一句「文件坏了」；
//    也 ⛔ 不拼 `error.localizedDescription`）。
//

import Foundation
import SwiftData

enum ImportEngine {

    /// 最多读多大（字节）。
    static let maxBytes = 200 * 1024 * 1024

    /// 导入失败的几种（UI 用 `message(for:lang:)` 说话、用 `canRetryPick` 决定给不给「换一个文件」）。
    enum Failure: Error, Equatable {
        /// 文件读不出来（选择器失败、没权限、太大）。
        case unreadable
        /// 是 CSV（只能导出不能导入）。
        case csvNotSupported
        /// 不是 v7 的备份（含上架前内部老版本的备份：没有 `format` 那一格）。
        case notV7Backup
        /// 更新的版本写的。
        case newerVersion
        /// 备份坏了（一行没进）。
        case corrupted
        /// 账本打不开（降级）。
        case databaseUnavailable
        /// 存不进去（多半是手机存储满了）；本机一行没动。
        case saveFailed
    }

    /// 读一份用户选的文件（沙盒外的 URL 也行）。
    static func read(url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > maxBytes {
            throw Failure.unreadable
        }
        guard let data = try? Data(contentsOf: url) else { throw Failure.unreadable }
        guard data.count <= maxBytes else { throw Failure.unreadable }
        return data
    }

    /// 先看看这份文件里有什么（不动库）。
    static func preview(_ data: Data) throws -> ExportEngine.Backup {
        do {
            return try ExportEngine.decodeBackup(data)
        } catch {
            throw classify(error, data: data)
        }
    }

    /// 选好的文件 → 恢复（先清空再导入，失败整体回滚）。返回进来的各表行数。
    @discardableResult
    static func importBackup(from url: URL, context: ModelContext) throws -> ExportEngine.BackupCounts {
        let data = try read(url: url)
        return try importBackup(data, context: context)
    }

    /// 同上，已经读好的字节。
    @discardableResult
    static func importBackup(_ data: Data, context: ModelContext) throws -> ExportEngine.BackupCounts {
        // 第三轮 S4 收尾（RULINGS「F10 续」）：清空再导入把「Smart Tally 月付」那条固定账单换掉了 ≠ 用户删了它 ⇒ 先让订阅记账忘掉记着的那条 id，
        // 导入发的 billsChanged 到了它照开关认回 / 重建，不关月费开关（细节在 `SubscriptionLedger.forgetBillBeforeImport`）。
        SubscriptionLedger.forgetBillBeforeImport()
        do {
            return try ExportEngine.restore(from: data, context: context)
        } catch {
            throw classify(error, data: data)
        }
    }

    /// 底下的错误 → 这里的几档。
    static func classify(_ error: Error, data: Data) -> Failure {
        if let mine = error as? Failure { return mine }
        guard let failure = error as? ExportEngine.Failure else { return .saveFailed }
        switch failure {
        case .unreadable:
            return looksLikeCSV(data) ? .csvNotSupported : .notV7Backup
        case .notV7Backup: return .notV7Backup
        case .newerVersion: return .newerVersion
        case .corrupted: return .corrupted
        case .databaseUnavailable: return .databaseUnavailable
        case .pdfFailed: return .saveFailed
        }
    }

    /// 是不是一份 CSV（BOM 或第一行像 1.0 / v7 的表头）。
    static func looksLikeCSV(_ data: Data) -> Bool {
        var text = String(decoding: data.prefix(256), as: UTF8.self)
        if text.hasPrefix(LedgerCSV.byteOrderMark) { text.removeFirst() }
        let first = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return first.hasPrefix("date,") || first.hasPrefix("日期,") || first.hasPrefix("Date,")
    }

    /// 给不给「换一个文件」那颗钮：换文件救得了的才给。
    static func canRetryPick(_ failure: Failure) -> Bool {
        switch failure {
        case .unreadable, .csvNotSupported, .notV7Backup, .corrupted: return true
        case .newerVersion, .databaseUnavailable, .saveFailed: return false
        }
    }

    /// 出错时说的那一句。
    static func message(for failure: Failure, lang: String = AppLanguage.current) -> String {
        switch failure {
        case .unreadable:
            return L("读不出这个文件，换一个试试。", "Couldn't read that file. Try another one.", lang)
        case .csvNotSupported:
            return L("CSV 是导出看的表格，导入要选 JSON 备份。", "CSV is for reading. To import, pick a JSON backup.", lang)
        case .notV7Backup:
            return L("这不是 Smart Tally 的备份。", "That isn't a Smart Tally backup.", lang)
        case .newerVersion:
            return L("这份备份来自更新的版本，先把 App 更新一下。", "This backup is from a newer version. Update the app first.", lang)
        case .corrupted:
            return L("这份备份坏了，一张都没导入。", "This backup is damaged. Nothing was imported.", lang)
        case .databaseUnavailable:
            return L("账本现在打不开，导进去也存不住。先重启 App。", "The books can't be opened right now, so nothing was imported. Restart the app first.", lang)
        case .saveFailed:
            return L("没能存进去，本机一张没动。先看看手机存储。", "Couldn't save it. Nothing on this phone changed. Check your storage.", lang)
        }
    }

    /// 成功时说的那一句（53 屏导入完给一行）= `successParts` 的两段接起来。
    static func successMessage(_ counts: ExportEngine.BackupCounts, lang: String = AppLanguage.current) -> String {
        let parts = successParts(counts, lang: lang)
        return parts.title + (lang.hasPrefix("zh") ? "：" : " ") + parts.note
    }

    /// 成功那一句从头一个分隔处拆成两级（设置 › 从备份恢复 · 导进来了 那张弹层：标题 + 纸条）：
    /// 中文 `标题 + "：" + 纸条`、英文 `标题 + " " + 纸条`（英文原句本来就没有冒号）拼回去就是 `successMessage`，逐字节相同。
    /// 数字带千分位（所有者答题 183-A）：中文 `STMoney.grouped`、英文 `StreetDates.plural`（它里头也印千分位、并按 1 / 其余分单复数）；
    /// 两者都是固定的「,」分组、不跟设备地区走。
    static func successParts(_ counts: ExportEngine.BackupCounts, lang: String = AppLanguage.current) -> (title: String, note: String) {
        (L("导进来了", "Imported", lang),
         L("\(STMoney.grouped(counts.transactions)) 张小票、\(STMoney.grouped(counts.categories)) 家店。",
           "\(StreetDates.plural(counts.transactions, "receipt")) and \(StreetDates.plural(counts.categories, "shop")).", lang))
    }
}
