//
//  LedgerRestoreEngine.swift
//  finance · v7 引擎（POST-1.0 4.1「账本文件真坏了时，从备份恢复」的**数据层**）
//
//  界面（2026-11-24 起，所有者答题 106 = A：先出过渡版，等设计的图来了再换）：设置 › 账本 › 「从备份恢复」= `Screens/Settings/RestoreBackupPage.swift`，
//  逻辑与字在 `Screens/Settings/RestoreBackupModel.swift`（调用方：`RestoreBackupController`）。
//  这个文件本身**没有任何用户看得见的字**：错误只是类型，怎么对用户说话由界面那一层定（`ImportEngine.message` 没加档，`rollbackIncomplete` 在界面那边另有一句）。
//
//  依据：`docs/v7/POST-1.0.md` 4.1；RULINGS H5-137 第 56 小点（「库真坏了时用户没有出路」→ 上架后做，设置里加「从备份恢复」）、
//  H5-150（下一版做五件小事，这是其中第一件，要等设计出图）；题 106–108（自动备份改写 v7 格式 / 坏文件挪不删 / …）——
//  **领班按建议先做，等所有者答**：所有者没答之前这些是建议、不是他的裁定，答案变了只改这里与 `LedgerAutoBackup`。
//
//  背景：账本文件（`street.store`）真坏了、打不开时，App 退成一个空的内存库（`SharedModelContainer.shared.isDegraded`，一律拒写）。
//  今天唯一的出路是删 App 重装，在新手引导第一步导入备份。本文件给「不用删 App」的那条路备好数据层。
//
//  ① **找自动备份**（`findAutoBackup`）：读 `Documents/SmartTally-LatestBackup.json`（目录可注入），`ExportEngine.decodeBackup` 认得的才算，
//     返回「哪个文件、哪天导出的、各表几行」；旧格式（1.0 的 `LedgerSnapshot`，没有 `format` 那一格）/ 坏的 / 没有 ⇒ nil。
//     这份文件以前写的是 1.0 的格式（v7 导入不认），2026-11-24 起 `LedgerAutoBackup` 改写 v7 备份格式，才有这一步可做。
//  ② **账本好好的**（比如重启后恢复正常、或用户只是想换一份备份）：恢复 = 现成的 `ImportEngine.importBackup`（清空再导入、失败整体回滚），
//     这里**不另写**。
//  ③ **账本没打开时的「重建」**（`rebuild`）：先核备份 → 再试着打开一次原来的库 → 打得开就什么都不动 → 打不开就把坏库的全部文件**挪**进隔离目录、
//     在原路径新建库、导入备份、save、放掉容器；任何一步失败都把挪走的原样挪回去、删掉新建出来的文件。
//
//  ⭐ 为什么重建之后**必须完全退出再打开**：`SharedModelContainer.shared` 是进程里唯一一份、`private init()` 里建好就不换
//     （`let container`，没有「换一个容器」的口子）；这一趟进程用的仍是降级时的那份空内存库，新库在磁盘上、这一趟进程里谁也没接上。
//     所以成功之后置一个进程内的标记（`needsFullQuit`），界面以后靠它说「请完全退出再打开」。⛔ 别试着在运行中把新库接进 `shared`。
//  ⭐ 为什么坏文件**挪不删**：「打不开」不等于「没救」—— 可能是磁盘的暂时问题 / 系统升级后的格式问题 / 我们自己的 bug，数据文件本体也许还能被
//     别的工具（或下一版）读出来。备份又可能比坏库旧（自动备份最后一次写在哪一刻不一定是最后一笔账）。删了就没有退路；挪走只占一点空间，
//     挪到**同一个 App Group 容器里、库目录旁、用户看不见的目录**（`StoreQuarantine/<yyyyMMdd-HHmmss>/`，在 `Library/Application Support` 里，
//     不是 `Documents`，「文件」App 里看不到），挪动是同一个卷里的改名、不拷字节。
//  ⭐ 一起挪的文件：库文件本身、`-wal`、`-shm`（旧的 `-wal` 留在原地会被新库当成自己的、把旧页面套进新库里）、`-journal`（同理）、
//     Core Data 外部存储目录 `.street_SUPPORT`（`.<库名去扩展名>_SUPPORT`，同 `LegacyStorePurge` 对 `.default_SUPPORT` 的口径）。
//     2026-11-24 查过：`finance/` 与 `financeTests/` 里**没有** `.externalStorage`，这个目录正常不存在；在就一起挪。
//
//  库文件路径：生产里 `SharedModelContainer.shared.storeURL`，**降级时它是 nil**（降级的两条路 —— 真打不开 / `-v7ForceDegraded` —— 都把它置成 nil，
//  只有成功打开磁盘库那一条才赋值），所以降级时用 `StreetStoreLocation.storeURL()`（`SharedModelContainer.init` 当初要开的就是它）。
//  `-v7ForceDegraded 1` 的调试降级里磁盘库其实是好的 ⇒ `rebuild` 会走到「现在打得开」那一档、什么都不动。
//
//  同步函数、不碰主线程专属的东西（事件不发、`ModelContext` 现开现用），界面可以放后台线程调。
//

import Foundation
import SwiftData

enum LedgerRestore {

    // MARK: - ① 找自动备份

    /// 找到的一份自动备份：哪个文件、哪时刻导出的、各表几行。
    struct AutoBackup: Equatable {
        let url: URL
        /// 备份里记的导出时刻（`Backup.exportedAt`）。
        let exportedAt: Date
        let counts: ExportEngine.BackupCounts

        var fileName: String { url.lastPathComponent }
        /// 导出那一天（本地的「那一天」，"2026-11-24"）。
        var exportedDayKey: String { StreetClock.dayKey(exportedAt) }
    }

    /// 读 `Documents/SmartTally-LatestBackup.json`（`directory` 不给就是真的 Documents）。
    /// `ExportEngine.decodeBackup` 认的才返回；没有这个文件 / 读不出 / 旧格式 / 版本太新 / 坏了 ⇒ nil。
    /// ⛔ 不做旧文件名回落（`LedgerAutoBackup.fileName` 的碑）；只认这一个名字。
    static func findAutoBackup(directory: URL? = nil, fileManager: FileManager = .default) -> AutoBackup? {
        guard let folder = directory ?? fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let url = folder.appendingPathComponent(LedgerAutoBackup.fileName)
        guard fileManager.fileExists(atPath: url.path),
              let data = try? ImportEngine.read(url: url),
              let backup = try? ExportEngine.decodeBackup(data) else { return nil }
        return AutoBackup(url: url, exportedAt: backup.exportedAt, counts: backup.counts)
    }

    // MARK: - ③ 账本没打开时的「重建」

    /// 「打开（或新建）一个磁盘库」。默认 = 生产里的 `SharedModelContainer.makeContainer(storeURL:)`；单测换成能失败的。
    typealias OpenContainer = (URL) throws -> ModelContainer

    /// 默认的打开函数。
    static func openProductionContainer(at url: URL) throws -> ModelContainer {
        try SharedModelContainer.makeContainer(storeURL: url)
    }

    /// `rebuild` 的结果（成功的两种）。
    enum Outcome: Equatable {
        /// 坏库已挪进隔离目录、新库已建好、备份已导进去（各表行数）。**这一趟进程还在用降级时的内存库**：要完全退出再打开（`needsFullQuit` 已置上）。
        case rebuilt(ExportEngine.BackupCounts)
        /// 这回原来的库打得开了（降级多半是暂时的）：**什么都没动**、没有恢复。界面以后请用户完全退出再打开。
        case storeOpensNow
    }

    /// `rebuild` 自己的失败（只有 `ImportEngine.Failure` 说不清的这一档；**没有用户看得见的字**）。
    /// 其余失败都是 `ImportEngine.Failure`：备份没通过核查 ⇒ `.unreadable` / `.csvNotSupported` / `.notV7Backup` / `.newerVersion` / `.corrupted`
    /// （磁盘上什么都没动）；挪走坏库 / 新建库 / 导入 / save 任何一步没成、但挪走的已原样挪回去、新建的已删干净 ⇒ `.saveFailed`（本机一字节没变）。
    enum Failure: Error, Equatable {
        /// 没成、而且**连挪回去也没挪全**：本机已经不是原来的样子。`quarantine` = 坏库文件现在躺的目录（可能是 nil：还没来得及建），
        /// `unrestored` = 没能放回原处的那几个文件名。界面得给用户一句不同的话，别说「本机一张没动」。
        case rollbackIncomplete(quarantine: URL?, unrestored: [String])
    }

    /// 隔离目录的名字（在库目录旁）。
    static let quarantineDirectoryName = "StoreQuarantine"

    /// 重建成功后置上：这一趟进程里账本仍是降级时的内存库，新库要完全退出再打开才用得上（见文件头）。进程内、不落盘。
    static var needsFullQuit: Bool {
        flagLock.lock()
        defer { flagLock.unlock() }
        return fullQuitFlag
    }

    /// 测试缝：把 `needsFullQuit` 清回 false（它是进程级的，测试之间要各自清）。
    static func testResetNeedsFullQuit() {
        flagLock.lock()
        fullQuitFlag = false
        flagLock.unlock()
    }

    /// 坏库在磁盘上占的名字（库文件 + 它的旁系）。
    static func storeFileNames(for store: URL) -> [String] {
        let name = store.lastPathComponent
        let base = store.deletingPathExtension().lastPathComponent
        return [name, name + "-wal", name + "-shm", name + "-journal", ".\(base)_SUPPORT"]
    }

    /// 生产里的库路径（读码结论见文件头：降级时 `shared.storeURL` 是 nil）。
    static func defaultStoreURL(fileManager: FileManager = .default) -> URL {
        SharedModelContainer.shared.storeURL ?? StreetStoreLocation.storeURL(fileManager: fileManager)
    }

    /// 隔离目录里那一层的名字：`yyyyMMdd-HHmmss`（UTC、公历、POSIX locale：同一刻在任何设置下都是同一个名字）。
    static func quarantineFolderName(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }

    /// 账本没打开（降级）时，用一份备份重建磁盘上的库。顺序（任何一步没过，后面的都不做）：
    ///
    /// ① 先核备份（`ImportEngine.preview` = `ExportEngine.decodeBackup` + 分档）。不过 ⇒ 抛 `ImportEngine.Failure`，**磁盘上什么都没动**。
    /// ② 库文件在的话，再试着打开一次。这回打得开 ⇒ 返回 `.storeOpensNow`，**什么都没动**（降级多半是暂时的：锁屏时被快捷指令拉起来、文件保护、磁盘一时满……）。
    ///    库文件根本不在 ⇒ 没有东西要保护，跳过这一步（⛔ 不能去「试打开」一个不存在的库：它会当场新建一个空库，用户重启后看到的就是空账本）。
    /// ③ 把坏库的全部文件（见 `storeFileNames`）**挪**进 `quarantineRoot/<yyyyMMdd-HHmmss>/`（⛔ 不删）。
    /// ④ 在原路径新建库、导入备份（`ExportEngine.restoreVerified`：清空再导入、save、写回设置；**不发事件**）、放掉容器。
    ///    订阅记账先「忘掉记着的那条账单 id」（同 `ImportEngine.importBackup`，细节在 `SubscriptionLedger.forgetBillBeforeImport`）。
    /// ⑤ ③④ 任何一步失败 ⇒ 删掉新建出来的文件、把挪走的原样挪回去、删掉自己建的空目录，抛 `ImportEngine.Failure.saveFailed`（本机一字节没变）；
    ///    挪回去也没挪全 ⇒ 抛 `Failure.rollbackIncomplete`（本机已经变了，说明在案）。
    /// ⑥ 成功 ⇒ 置上 `needsFullQuit`，返回 `.rebuilt(各表行数)`。
    ///
    /// 换账本的时刻（`StreetSettings.lastLedgerReplacedAt`，`PhotoSweep` 靠它 30 天内不清照片）在 ③ 动手挪坏库**之前**先记一次，`restoreVerified` 里一进来、成功之后各再记一次；
    /// ⑤ 回滚时它也留着（只是多等 30 天才清，是安全的方向）。①、② 没往下走的不记。
    ///
    /// - Parameters:
    ///   - storeURL: 库文件路径。nil = `defaultStoreURL`（读 `SharedModelContainer.shared`）。**单测一律传自己的临时路径。**
    ///   - quarantineRoot: 放坏文件的目录。nil = 库目录旁的 `StoreQuarantine`。
    ///   - openContainer: 打开 / 新建磁盘库的函数。单测可以换成会失败的。
    @discardableResult
    static func rebuild(from backupData: Data,
                        storeURL: URL? = nil,
                        quarantineRoot: URL? = nil,
                        fileManager: FileManager = .default,
                        now: Date = StreetClock.now(),
                        openContainer: OpenContainer = LedgerRestore.openProductionContainer) throws -> Outcome {
        // ① 先核备份。
        let backup = try ImportEngine.preview(backupData)

        let store = storeURL ?? defaultStoreURL(fileManager: fileManager)
        let folder = store.deletingLastPathComponent()

        // ② 库文件在的话，再试着打开一次（临时容器，表达式结束就放掉）。
        if fileManager.fileExists(atPath: store.path), (try? openContainer(store)) != nil {
            return .storeOpensNow
        }

        // ③④：下面这些是回滚要用的账。
        let slots = storeFileNames(for: store).map { folder.appendingPathComponent($0) }
        var moved: [(from: URL, to: URL)] = []
        var createdDirectories: [URL] = []
        var quarantineFolder: URL? = nil
        // 只有「③ 已经把原来的文件全挪走」之后才会置 true：回滚才可以去删那几个位置上的东西（那时它们都是新建的）。
        // ⚠️ 在此之前绝不能删 —— 挪到一半失败时，没挪的原文件还躺在那几个位置上。
        var newFilesMayExist = false

        /// 回滚：返回没能放回去的文件名（空 = 本机一字节没变）。
        func rollBack() -> [String] {
            var failures: [String] = []
            if newFilesMayExist {
                for url in slots where fileManager.fileExists(atPath: url.path) {
                    do { try fileManager.removeItem(at: url) } catch { failures.append(url.lastPathComponent) }
                }
            }
            for pair in moved.reversed() {
                do { try fileManager.moveItem(at: pair.to, to: pair.from) } catch { failures.append(pair.from.lastPathComponent) }
            }
            // 自己建的目录：空了才删（没挪回去的文件还在里面时留着，那是它们现在唯一的家）。
            for directory in createdDirectories.reversed() {
                if let rest = try? fileManager.contentsOfDirectory(atPath: directory.path), rest.isEmpty {
                    try? fileManager.removeItem(at: directory)
                }
            }
            return failures
        }

        do {
            // 动手之前先记下换账本的时刻（`ExportEngine.rememberLedgerReplaced`，和题 520 同一轮做的保守做法，`docs/v7/ai/RULINGS.md` 第 185 条）：③ 一挪走坏库、账就已经换了，
            // 之后（新建库 / `restoreVerified` 一进来之前）哪一步被打断，都不会落到「账换了、时刻没记」。回滚时它也留着（多等 30 天才清照片，是安全的方向）。
            // ② 那一档（现在打得开 ⇒ 什么都不动）和 ① 备份没通过核查都在这一行之前返回 / 抛出，不记。
            ExportEngine.rememberLedgerReplaced()
            // ③ 坏库挪进隔离目录。
            let occupied = slots.filter { fileManager.fileExists(atPath: $0.path) }
            if !occupied.isEmpty {
                let root = quarantineRoot ?? folder.appendingPathComponent(quarantineDirectoryName, isDirectory: true)
                if !fileManager.fileExists(atPath: root.path) {
                    try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
                    createdDirectories.append(root)
                }
                let stamp = quarantineFolderName(now)
                var candidate = root.appendingPathComponent(stamp, isDirectory: true)
                var suffix = 2
                while fileManager.fileExists(atPath: candidate.path) {
                    candidate = root.appendingPathComponent("\(stamp)-\(suffix)", isDirectory: true)
                    suffix += 1
                }
                try fileManager.createDirectory(at: candidate, withIntermediateDirectories: false)
                createdDirectories.append(candidate)
                quarantineFolder = candidate
                for url in occupied {
                    let target = candidate.appendingPathComponent(url.lastPathComponent)
                    try fileManager.moveItem(at: url, to: target)
                    moved.append((from: url, to: target))
                }
            }
            // 位置必须都空了才往下走（挪完了还有东西占着 = 出了没料到的事，按失败回滚）。
            guard slots.allSatisfy({ !fileManager.fileExists(atPath: $0.path) }) else { throw SlotStillOccupied() }

            // ④ 原路径新建库、导入备份。
            if !fileManager.fileExists(atPath: folder.path) {
                try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
                createdDirectories.append(folder)
            }
            newFilesMayExist = true
            SubscriptionLedger.forgetBillBeforeImport()
            let counts = try importBackup(backup, into: store, openContainer: openContainer)

            // ⑥ 成功。
            markNeedsFullQuit()
            return .rebuilt(counts)
        } catch {
            // ⑤ 回滚。
            let unrestored = rollBack()
            if !unrestored.isEmpty { throw Failure.rollbackIncomplete(quarantine: quarantineFolder, unrestored: unrestored) }
            throw ImportEngine.Failure.saveFailed
        }
    }

    // MARK: - 内部

    /// 挪完之后库文件的位置上还有东西（没料到的事）：当成失败回滚。
    private struct SlotStillOccupied: Error {}

    private static let flagLock = NSLock()
    private static var fullQuitFlag = false

    private static func markNeedsFullQuit() {
        flagLock.lock()
        fullQuitFlag = true
        flagLock.unlock()
    }

    /// 在 `store` 新建库、把核过的备份导进去。容器与 context 都在这个函数里，返回（或抛）时就放掉了。
    private static func importBackup(_ backup: ExportEngine.Backup, into store: URL,
                                     openContainer: OpenContainer) throws -> ExportEngine.BackupCounts {
        let container = try openContainer(store)
        let context = ModelContext(container)
        return try ExportEngine.restoreVerified(backup, context: context, postsEvents: false)
    }
}
