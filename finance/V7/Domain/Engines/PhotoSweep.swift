//
//  PhotoSweep.swift
//  finance · v7 引擎（1.1「小票也能拍照片」题 365 B：照片文件什么时候真删；换了整本账之后、第一次跑到这一步之后各 30 天内不清）
//
//  `StreetMaintenance` 的 `photoSweep` 一步（在 `historyTrim` 之后）：把 `Documents/Photos/` 里**谁也不指着**的照片文件删掉。
//  为什么要有这一步：删小票、去掉小票上的照片、撕「保」、删保修件、导入备份换掉整本账，都不当场删照片文件（回执撤销要能把照片原样拿回来），
//  不清的话照片只增不减，iCloud 云备份也跟着变大。
//
//  **先过两道门（第六、第七道，放在最前面）：一段安静期里，整步不做。** 安静期 = 下面两个时刻里**晚的那个**起算、不满 `quietDaysAfterLedgerReplaced`（30）天（同一个常量，两道门共用）：
//  一张都不清、返回 0（不抛）；手机时钟比起算的时刻还早（时钟被往回拨）也按「不满」算；两个记号都没有 = 没有安静期（这是纯函数 `isInQuietPeriod` 的口径；`run` 里没有第七道的记号时先走「第一次跑到」那一支，不会走到这里）。
//  · 第六道，换了整本账之后：这台手机上次换整本账（设置 › 从备份恢复「换掉」、账本打不开时的「重建」、新手引导第一步「导入备份」，记在 `StreetSettings.lastLedgerReplacedAt`，
//    `ExportEngine.restoreVerified` 动手换之前先写一次、成功之后再写一次，换失败回滚时也留着；「重建」那条路是 `LedgerRestoreEngine` 里的 `LedgerRestore.rebuild` 在把坏库挪走之前自己调 `ExportEngine.rememberLedgerReplaced()` 记的）的时刻。为什么：换进一份旧备份的那一下，原来账本用到、备份里没有的照片（含 1.0 就有的保修发票照片）按下面五条都是「谁也不指着」，
//    当场清掉就找不回来了（照片不进备份）；用户随后换回对的那份备份时，小票还记着文件名、文件已经没了。留 30 天，给用户留出换回去的时间。
//  · 第七道，第一次跑到这一步（1.1 新加，**所有者已定，题 520 A，`docs/v7/ai/RULINGS.md` 第 185 条**）：这台手机**第一次**跑到清照片这一步的时刻（`StreetSettings.photoSweepFirstReachedAt`，设备记号、不进备份、
//    进 `StreetSettings.Key.all`）。没有这个记号 = 第一次跑到：当场记下 `now`、这一趟不清、返回 0；从那一刻起不满 30 天整步不做。为什么：1.0 没有清照片这一步，也就没有换账本的记号，
//    而 1.0 的设置里能重走引导 → 导入备份 → 换掉整本账；谁在 1.0 里这样换过、30 天内升到 1.1，第一次启动的维护就会按下面五条把原账本独有的照片（保修发票照片）当场清掉，
//    第六道门因为没有记号拦不住它。这一道把「升级那一刻」当成「刚换过账本」一样对待。夹具 / 账本降级时照旧在最前面返回、不记（那时不是真的账本）。
//  代价：真想换掉的旧账本、真没人要的照片，要等满 30 天之后的下一次维护才清；新装的手机第一个月也不清（本来也没有东西可清）。30 天是一处常量（`quietDaysAfterLedgerReplaced`），
//  所有者定了 30 天（题 465 A，`docs/v7/ai/RULINGS.md` 第 177 条）；要改就改这一处。
//  已知（不加机制）：手机时钟往后拨会让 30 天提前到期；往回拨则按「不满」算、安静期变长。
//
//  过了这两道门，一个文件要**同时满足下面五条**才删：
//  ① 名字是 `PhotoStore.save` 起的那种（`<UUID>.jpg`，`PhotoStore.ownFileNames`），而且在照片目录**直接一层**、是普通文件；
//     用户在「文件」App 里放进去的东西、子文件夹、别的名字一概不碰。
//  ② 账本里没有任何小票（`Transaction.photoFileName`，所有行：钱庄 / AA / 补记 / 任何种类）指着它；
//  ③ 没有任何保修件（`WarrantyItem.photoFileName`，含收起的）指着它；
//  ④ 剩下的回执（`HistoryEngine.trim(keeping: 200)` 之后留着的那些 `ChangeRecord`）的撤销载荷里没有它 —— **不解载荷**，直接拿每条回执存着的载荷原始字节找这个文件名
//     （UUID 不会撞，按子串找最保守，以后加新的载荷种类也不会漏）；
//  ⑤ 不是这一趟（进程）里 `PhotoStore.save` 存的（`PhotoStore.wasSavedThisLaunch`）：C9 保修页正开着、还没按「保存」的那张和 A6 刚存、还没写进库的那张都在这一类里。
//     ⛔ 不用文件的修改时间（见 `PhotoStore` 文件头）。代价：这一趟存的、之后又没人用了的，要等下一次启动后的维护才清。
//     方案 §2.2 原写的是「存了一天以上」，这一条是领班定的、替代它（RULINGS 176 只定了「过了撤销期限、没人再用就删」，没定怎么判「刚存」）。
//
//  账本不健康就整步不做、一个都不删：降级（账本库没打开、退成了空的内存库 —— `LedgerStoreHealth.isDegraded`）、夹具模式（内存里是稿图数据，真照片目录里的都「没人指着」）、
//  账本里一张小票、一件保修件都没有（宁可留着）、读库 / 读回执 / 读目录任何一步抛错（先读完再删，抛了就一个都没删）。
//  只删文件，库一个字不动。删了几张记一行日志（只有张数，不印文件名）；因安静期没过而跳过的、第一次跑到而记下时刻的各记一行（不印文件名）。
//
//  什么时候跑：随 `StreetMaintenance` ——
//  · 启动（首帧之后）一次；每次回到前台再跑一次（两次之间至少隔 60 秒）；
//  · 设置 › 从备份恢复「换掉」和新手引导第一步「导入备份」成功之后当场再跑一遍（`runAfterLedgerReplaced`）—— 但这一遍正好落在换账本之后的 30 天里，所以**不会**清（第六道门）；
//    换账本 30 天之后的启动 / 回前台那几趟，才会把新账本不指着、回执里也没有的旧照片清掉。
//  · 这台手机第一次跑到这一步（升到 1.1 之后的第一次启动 / 新装之后的第一次启动）只记下时刻、不清（第七道门）；之后 30 天里每一趟照旧不清。
//  · 不跑：夹具、库降级（`StreetMaintenance.runIfNeeded` 在最外面就拦了，这里再拦一道）。
//

import Foundation
import SwiftData
import os

enum PhotoSweep {

    /// 账本里「谁在指着照片」的读数。
    struct Referenced {
        /// 小票和保修件（含收起的）指着的文件名。
        var fileNames: Set<String> = []
        /// 账本里有没有小票或保修件（一张都没有 = 当成账本不对劲，整步不做）。
        var hasReceiptOrWarranty = false
        /// 剩下的每条回执存着的撤销载荷原始字节。
        var recordPayloads: [Data] = []
    }

    /// 读账本的那一步（单测换成会抛错的，钉住「读不出来就一个都不删」）。
    typealias Reader = (ModelContext) throws -> Referenced

    private static let logger = Logger(subsystem: "personal.finance", category: "photo-sweep")

    /// 安静期的天数：换了整本账之后、第一次跑到这一步之后，各自这么多天里一张照片都不清（见文件头第六、第七道门，两道门共用这一个数）。
    /// 所有者定了 30 天（题 465 A，`docs/v7/ai/RULINGS.md` 第 177 条）；要改就改这一处。
    static let quietDaysAfterLedgerReplaced = 30

    /// 上面那个天数换成秒。
    static var quietSecondsAfterLedgerReplaced: TimeInterval { TimeInterval(quietDaysAfterLedgerReplaced) * 24 * 3600 }

    /// 换账本之后的安静期还没过吗：记着换账本的时刻，且离 `now` 不满 `quietSecondsAfterLedgerReplaced`（`now` 比记号还早 = 时钟被往回拨，间隔是负数，也算没过）。
    /// 没有记号 = 没换过账本 = 没有安静期。正好满 30 天算过了。
    static func isQuietAfterLedgerReplaced(now: Date, replacedAt: Date?) -> Bool {
        guard let replacedAt else { return false }
        return now.timeIntervalSince(replacedAt) < quietSecondsAfterLedgerReplaced
    }

    /// 安静期从哪一刻起算：换账本的时刻和第一次跑到这一步的时刻，**取晚的那个**；只有一个就是它；都没有 = nil（没有安静期）。
    static func quietPeriodStart(replacedAt: Date?, firstReachedAt: Date?) -> Date? {
        [replacedAt, firstReachedAt].compactMap { $0 }.max()
    }

    /// 现在还在安静期里吗（第六、第七道门合起来）：离 `quietPeriodStart` 不满 30 天（含时钟被往回拨）。
    static func isInQuietPeriod(now: Date, replacedAt: Date?, firstReachedAt: Date?) -> Bool {
        isQuietAfterLedgerReplaced(now: now, replacedAt: quietPeriodStart(replacedAt: replacedAt, firstReachedAt: firstReachedAt))
    }

    /// 清一趟，返回删了几个文件。账本不健康 → 0（不抛）；这台手机第一次跑到这一步 → 记下 `now`、0（不抛，连库都不读）；
    /// 换账本之后 / 第一次跑到之后不满 `quietDaysAfterLedgerReplaced` 天 → 0（不抛，连库都不读）；
    /// 读库 / 读回执 / 读目录失败 → 抛出（这时一个都没删，`StreetMaintenance` 把它记成这一步失败，不影响别的步骤）。
    /// - Parameters:
    ///   - now: 现在的真实时刻（`Date()`，不用 `StreetClock`）。单测传固定的，不靠真时间、不 sleep。第一次跑到时记下的就是它。
    ///   - replacedAt: 上次换整本账的时刻，默认读 `StreetSettings.lastLedgerReplacedAt`；单测可以直接传。
    ///   - firstReachedAt: 这台手机第一次跑到这一步的时刻，默认读 `StreetSettings.photoSweepFirstReachedAt`；单测可以直接传。
    ///     **nil = 第一次跑到**：会把 `now` 写进真的那一格（`StreetSettings.photoSweepFirstReachedAt`）、这一趟不清。要让「没有记号也该清」的测试能清，明着传一个很早的时刻。
    @discardableResult
    static func run(context: ModelContext, read: Reader = liveRead, now: Date = Date(),
                    replacedAt: Date? = StreetSettings.lastLedgerReplacedAt,
                    firstReachedAt: Date? = StreetSettings.photoSweepFirstReachedAt) throws -> Int {
        guard !LedgerStoreHealth.isDegraded, !V7LaunchOptions.isMockupFixture else { return 0 }
        guard firstReachedAt != nil else {
            StreetSettings.photoSweepFirstReachedAt = now
            logger.info("photoSweep: skipped, first time this phone reaches the sweep; remembered the moment")
            return 0
        }
        guard !isInQuietPeriod(now: now, replacedAt: replacedAt, firstReachedAt: firstReachedAt) else {
            logger.info("photoSweep: skipped, less than \(quietDaysAfterLedgerReplaced, privacy: .public) days since the ledger was replaced or the sweep was first reached")
            return 0
        }
        let referenced = try read(context)
        guard referenced.hasReceiptOrWarranty else { return 0 }
        let candidates = try PhotoStore.ownFileNames().filter {
            !referenced.fileNames.contains($0) && !PhotoStore.wasSavedThisLaunch($0)
        }
        var deleted = 0
        for name in candidates {
            let needle = Data(name.utf8)
            if referenced.recordPayloads.contains(where: { $0.range(of: needle) != nil }) { continue }
            guard let url = PhotoStore.url(for: name) else { continue }
            if (try? FileManager.default.removeItem(at: url)) != nil { deleted += 1 }
        }
        if deleted > 0 {
            logger.info("photoSweep: removed \(deleted, privacy: .public) unused photo file(s) of \(candidates.count, privacy: .public) candidate(s)")
        }
        return deleted
    }

    /// 真的读账本：小票和保修件上的文件名、有没有小票 / 保修件、剩下的回执载荷。
    static func liveRead(_ context: ModelContext) throws -> Referenced {
        var out = Referenced()
        let receiptCount = try context.fetchCount(FetchDescriptor<Transaction>())
        let warrantyCount = try context.fetchCount(FetchDescriptor<WarrantyItem>())
        out.hasReceiptOrWarranty = receiptCount > 0 || warrantyCount > 0
        let withPhoto = try context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { $0.photoFileName != nil }))
        for tx in withPhoto { if let name = tx.photoFileName { out.fileNames.insert(name) } }
        let warrantiesWithPhoto = try context.fetch(FetchDescriptor<WarrantyItem>(predicate: #Predicate { $0.photoFileName != nil }))
        for item in warrantiesWithPhoto { if let name = item.photoFileName { out.fileNames.insert(name) } }
        out.recordPayloads = try context.fetch(FetchDescriptor<ChangeRecord>()).compactMap(\.payload)
        return out
    }
}
