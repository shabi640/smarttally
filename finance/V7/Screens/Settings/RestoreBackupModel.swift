//
//  RestoreBackupModel.swift
//  finance · v7 设置 › 账本 › 「从备份恢复」的逻辑（POST-1.0 4.1 的**过渡版**；所有者 2026-11-24 答题 106 = A：先出过渡版，等设计的图来了再换）
//
//  页面在 `RestoreBackupPage.swift`（只拼现成部件：STPage / STList / STListRow / STBottomSheet / STButton；没有画新样子）。这里放三样：
//  · `RestoreBackupCopy` —— 这一族新写的字（用户看得见的）；能用现成句子的都用现成的（`ImportEngine.message` / `successParts`、`OnboardingCopy.importReplace` /
//    `importFailed`、`KeeperChatCopy.cancel` / `ok`）。
//  · `RestoreBackupController` —— 页面的状态与动作，可单测（依赖都从 `Hooks` 注入，默认是真的）。
//  · `RestoreBackupStrip` —— 账本没打开时钉在掌柜条上面的「去处条」（`KeeperGoStripModel`，现成部件；摆法在 `Shell/RestoreDock.swift`），点了到恢复页。
//
//  走法（同新手引导「导入备份」那一套，`OnboardingStartPage`）：选文件（系统文件选择器，或自动备份那一行）→ `ImportEngine.read` + `preview`
//  （坏的分档说话，用 `ImportEngine.message`）→ 确认一次 → 做：
//  · 账本好好的 ⇒ 确认「换掉手机上现在的整本账」（`OnboardingCopy.importReplace`，带现在几张、备份里几张）⇒ `ImportEngine.importBackup`（清空再导入、失败整体回滚）
//    ⇒ 成功先当场摆一张「导进来了」弹层（`Sheet.imported`；标题 + 纸条是 `ImportEngine.successMessage` 拆成两级），点「好」/ 点暗幕才交给页面（`onImported`：回上一页）；掌柜条上不再说那一句。
//  · 账本没打开（`LedgerStoreHealth.isDegraded`）⇒ 确认「用这份备份重建账本、原来那份挪到一边不删」⇒ `LedgerRestore.rebuild`（数据层在 `LedgerRestoreEngine.swift`）
//    ⇒ 三种结局各一句：重建好了 / 这回原来的账本打得开了（什么都没动）/ 没成（`ImportEngine.Failure` 照 `ImportEngine.message`；
//    `LedgerRestore.Failure.rollbackIncomplete` 另一句）。
//  ⭐ 换整本账成功之后，当场把「重开 App 时本来就会做的那一串」跑一遍（`Hooks.afterReplace` = `StreetMaintenance.runIfNeeded(force: true)`）：今晚 22:00、保修、
//     「先问我」账单这三类提醒、告示这一周的题、电力续期、账单补打、小组件快照 —— 恢复发的事件只让界面和小组件当场换成新账，这几样原来要等下次回前台才跟上。
//     新手引导里账本好好的时候的「导入备份」（`OnboardingStartPage.restore` → `OnboardingImport.replaceLedger`）是它自己的路，不经过这个控制器；
//     它成功之后调的是同一个共用的 `StreetMaintenance.runAfterLedgerReplaced`（那条路原来没有这一步，2026-12-06 补上）。
//     重建那条路（降级）也不调：这一趟进程里账本仍是降级的内存库，维护本来就跳过；页面叫人完全退出再打开，重开那一趟的启动维护会全部换新。
//  ⭐ 重建成功之后这一趟别再做任何写入（`isLocked`，= `LedgerRestore.needsFullQuit` 的意思）：这一趟进程里账本仍是降级时的内存库，新库要完全退出再打开才用得上；
//    再选一次文件只会让用户以为还要做什么。锁住之后两行都不响应；重建成功那一下弹一次「重建好了」，之后页上留着一张纸条（`pageNote`，设计 217b），这一趟再进这一页直接是它、不再弹。
//
//  ⭐ 新手引导第一步「导入备份」在账本没打开时也走这个控制器（`OnboardingStartPage`：选好文件那一刻 `hooks.isDegraded()` 为真就交给它），
//     确认 → 重建 → 三种结局和这一页一样，弹层也是同一份画法（`RestoreSheetFaceView`）。重建成功之后锁住，引导里再点「导入备份」不开文件选择器，
//     再摆一次「重建好了」（`presentRebuiltAgainIfLocked`）。引导里的控制器不吃稿图摆位（`init(hooks:usesMockupState: false)`）。
//
//  「是不是降级」在**选好文件那一刻**定（摆哪一张确认弹层），确认时照弹层走（不再读一遍）：降级在一个进程里不会变，但弹层写的是什么就做什么。
//

import Foundation
import Observation
import SwiftData

// MARK: - 字

/// 「从备份恢复」这一族新写的字。⚠️ 用户看得见：中文在前，英文一律直引号（`L()` 已换）。
enum RestoreBackupCopy {

    /// 设置 › 账本里那一行、恢复页的标题、去处条的名字（同一个叫法）。
    static func title(_ lang: String = AppLanguage.current) -> String { L("从备份恢复", "Restore from backup", lang) }

    /// 恢复页的返回钮（上一页是设置；同关于页的写法）。
    static func back(_ lang: String = AppLanguage.current) -> String { L("设置", "Settings", lang) }

    /// 返回钮写什么 = 栈里这一页下面压着的那一页：设置 ⇒「设置」；否则（从掌柜条上的去处条进来，栈里只有这一页）⇒ 所在频道的名字
    /// （同 `ItemsScreenModel.backLabel` / `KeeperFormat.backLabel` 的写法）。栈里找不到这一页（转场中途）⇒ 老的「设置」。
    static func backLabel(path: [STRoute], channel: STChannel, lang: String = AppLanguage.current) -> String {
        guard let index = path.lastIndex(of: .restoreBackup) else { return back(lang) }
        if index > 0, path[index - 1] == .settings { return back(lang) }
        return channel.title(english: !lang.hasPrefix("zh"))
    }

    /// 有自动备份时的那一行：名字。
    static func autoLabel(_ lang: String = AppLanguage.current) -> String { L("用自动备份", "Use the automatic backup", lang) }

    /// 有自动备份时的那一行：小字 = 哪天的（备份里记的导出日，「2026-11-24」）+ 几张小票几家店。
    static func autoSmall(_ backup: LedgerRestore.AutoBackup, _ lang: String = AppLanguage.current) -> String {
        let day = backup.exportedDayKey
        let receipts = backup.counts.transactions
        let shops = backup.counts.categories
        return L("\(day) · \(STMoney.grouped(receipts)) 张小票、\(STMoney.grouped(shops)) 家店",
                 "\(day) · \(StreetDates.plural(receipts, "receipt")), \(StreetDates.plural(shops, "shop"))", lang)
    }

    /// 「选一个备份文件」那一行（右边的值是文件格式，不是句子）。
    static func pickLabel(_ lang: String = AppLanguage.current) -> String { L("选一个备份文件", "Pick a backup file", lang) }
    static let pickValue = "JSON"

    /// 账本没打开时的确认弹层（选好文件之后）：会用这份备份重建、原来那份挪到一边不删。
    static func rebuildConfirm(receipts: Int, shops: Int, _ lang: String = AppLanguage.current) -> (title: String, sub: String, confirm: String) {
        (L("用这份备份重建账本？", "Rebuild the ledger from this backup?", lang),
         L("账本这次没打开。会用备份里的 \(STMoney.grouped(receipts)) 张小票、\(STMoney.grouped(shops)) 家店重建账本；原来那份挪到一边，不删。",
           "The ledger didn't open. This rebuilds it from the backup's \(StreetDates.plural(receipts, "receipt")) and \(StreetDates.plural(shops, "shop")). The old file is moved aside, not deleted.",
           lang),
         L("重建", "Rebuild", lang))
    }

    /// 重建的三种结局（成功两种 + 挪回去没挪全）。失败的另一档（`ImportEngine.Failure`）用 `ImportEngine.message`。
    /// 每一句从第一个句号那儿拆成两级（设计 §21：前半句当弹层标题、后半句印在纸条上）：`…Parts` = (标题, 纸条)，整句的函数 = 两段接起来
    /// （中文直接接、英文之间空一格），字一个没改。
    typealias Parts = (title: String, note: String)

    /// 两段接回整句：中文直接接，英文两句之间空一格。
    static func joined(_ parts: Parts, _ lang: String = AppLanguage.current) -> String {
        parts.title + (lang.hasPrefix("zh") ? "" : " ") + parts.note
    }

    static func rebuiltParts(_ lang: String = AppLanguage.current) -> Parts {
        (L("重建好了。", "Rebuilt.", lang), L("请完全退出 App 再打开。", "Quit the app completely, then open it again.", lang))
    }
    static func rebuilt(_ lang: String = AppLanguage.current) -> String { joined(rebuiltParts(lang), lang) }
    static func storeOpensNowParts(_ lang: String = AppLanguage.current) -> Parts {
        (L("这回账本打得开了，什么都没动。", "The ledger opened this time, so nothing was changed.", lang),
         L("请完全退出 App 再打开。", "Quit the app completely, then open it again.", lang))
    }
    static func storeOpensNow(_ lang: String = AppLanguage.current) -> String { joined(storeOpensNowParts(lang), lang) }
    static func rollbackIncompleteParts(_ lang: String = AppLanguage.current) -> Parts {
        (L("没重建成。", "Rebuild failed.", lang),
         L("原来的账本文件挪到了一边，没能全部放回原处。先别删 App。",
           "The old ledger files were moved aside and couldn't all be put back. Don't delete the app.", lang))
    }
    static func rollbackIncomplete(_ lang: String = AppLanguage.current) -> String { joined(rollbackIncompleteParts(lang), lang) }

    /// 钉在掌柜条上面的去处条（账本没打开时，四个频道的根页都有；`RestoreDock`）。标题 = 表里第 11 句。
    static func stripTitle(_ lang: String = AppLanguage.current) -> String { L("设置 › 从备份恢复", "Settings › Restore from backup", lang) }
    /// 小字 = 表里第 12 句的短版（设计 `DESIGN-ANSWERS-9` §21-4：紧挨着的掌柜条上已经说了「账本这次没打开」，这里不用再说一遍；短了英文也不折两行）。
    static func stripSub(_ lang: String = AppLanguage.current) -> String {
        L("用备份把账本建回来", "Rebuild the ledger from a backup", lang)
    }
}

// MARK: - 页面的状态与动作

@Observable @MainActor
final class RestoreBackupController {

    /// 页面上摆出来的弹层（同一时刻一张）。
    enum Sheet: Equatable {
        /// 账本好好的：换掉现在的整本账吗（现在几张、备份里几张小票几家店）。
        case confirmReplace(phone: Int, receipts: Int, shops: Int)
        /// 账本没打开：用这份备份重建吗（备份里几张小票几家店）。
        case confirmRebuild(receipts: Int, shops: Int)
        /// 没导进来 / 没重建成（`ImportEngine.Failure` 的各档）。
        case failed(ImportEngine.Failure)
        /// 重建好了（要完全退出再打开）。
        case rebuilt
        /// 这回原来的账本打得开了：什么都没动。
        case storeOpensNow
        /// 没重建成，而且挪走的坏库没能全部放回原处。
        case rollbackIncomplete
        /// 账本好好的、换成功了：当场说一句「导进来了」（点「好」/ 点暗幕 = 回上一页，见 `close()`）。
        case imported(ExportEngine.BackupCounts)
    }

    /// 弹层上一颗钮做什么。
    enum ButtonRole: Equatable {
        /// 收起弹层，什么都不做。
        case dismiss
        /// 照弹层说的做（换掉 / 重建）。
        case confirm
        /// 收起弹层、再开一次文件选择器。
        case retryPick
    }

    /// 弹层的脸：一个标题、一张纸条、几颗钮（设计 §21：一句标题 + 一张纸条 + 钮；回不去的 / 没办成的纸条带橙边）。由 `Sheet.face(lang:)` 算出，页面照它画。
    struct Face: Equatable {
        struct Action: Equatable {
            var title: String
            var style: STButton.Style
            var role: ButtonRole
            /// 钮上的图标（「重建」带 ✓）；nil = 不带。
            var icon: String? = nil
        }
        var title: String
        /// 标题下面那张纸条里的字。
        var note: String
        /// 纸条带橙边（回不去的、没办成的）。
        var warn: Bool
        var buttons: [Action]
    }

    /// 页面上的一行。
    struct Row: Equatable, Identifiable {
        enum Kind: Hashable { case autoBackup, pickFile }
        var kind: Kind
        var label: String
        var small: String?
        var value: String?
        /// false = 锁住了（重建成功之后这一趟什么都不再做）：画成灰的、点了没反应。
        var isEnabled: Bool
        var id: Kind { kind }
    }

    /// 依赖。默认是真的；单测换成假的。
    struct Hooks {
        /// 账本是不是没打开（降级）。
        var isDegraded: () -> Bool = { LedgerStoreHealth.isDegraded }
        /// 找自动备份（读盘 + 解码，页面放后台做）。
        var findAutoBackup: @Sendable () -> LedgerRestore.AutoBackup? = { LedgerRestore.findAutoBackup() }
        /// 读一份用户选的文件。
        var read: (URL) throws -> Data = { try ImportEngine.read(url: $0) }
        /// 手机上现在有几张小票（确认弹层里说）。
        var phoneReceipts: (ModelContext) -> Int = { StreetEngine.allReceiptCount(context: $0) }
        /// 账本好好的：清空再导入。
        var importBackup: (Data, ModelContext) throws -> ExportEngine.BackupCounts = { try ImportEngine.importBackup($0, context: $1) }
        /// 账本没打开：用备份重建。
        var rebuild: (Data) throws -> LedgerRestore.Outcome = { try LedgerRestore.rebuild(from: $0) }
        /// 账本好好的、清空再导入**成功**之后调一次（`importBackup` 抛错 / 点「算了」/ 重建那条路都不调）。默认 = 把启动 / 回前台跑的那一串维护当场跑一遍
        /// （`StreetMaintenance.runAfterLedgerReplaced`，新手引导第一步的「导入备份」成功之后也调同一个；降级和 `isRunning` 两道守卫在里面）：
        /// 恢复发的事件只让界面和小组件当场换成新账，22:00 / 保修 / 「先问我」账单的提醒、告示这一周的题、电力续期要靠这一串才跟上新账
        /// （不然要等下次回前台）。单测换成计数的假钩子，不真跑维护。
        var afterReplace: (ModelContext) -> Void = { context in StreetMaintenance.runAfterLedgerReplaced(context: context) }
        /// 这一趟是不是已经重建成功过（进程内标记）。
        var needsFullQuit: () -> Bool = { LedgerRestore.needsFullQuit }
    }

    @ObservationIgnored var hooks: Hooks
    /// 账本好好的、导入成功、「导进来了」那张弹层收起之后调（页面在这里回上一页；掌柜条上不再说）。
    @ObservationIgnored var onImported: (ExportEngine.BackupCounts) -> Void = { _ in }

    /// 找到的自动备份（nil = 没有能用的，那一行不出）。
    private(set) var autoBackup: LedgerRestore.AutoBackup?
    /// 现在摆着的弹层。
    private(set) var sheet: Sheet?
    /// 重建成功之后置上：这一趟别再做任何写入（见文件头）。
    private(set) var isLocked: Bool
    /// 等确认的那份备份。
    @ObservationIgnored private var pending: Data?

    /// - Parameter usesMockupState: 吃不吃稿图摆位。恢复页吃（213–220 的稿图屏）；新手引导里的那只不吃、也不碰那一格（`false` = 摆位留给后面建出来的恢复页）。
    init(hooks: Hooks = Hooks(), usesMockupState: Bool = true) {
        // 稿图摆位（`RestoreMockupState`，只有 213–220 的稿图屏和单测会写；没设 = 下面三处和没有它时逐字节一样）。
        let mock = usesMockupState ? RestoreMockupState.pending : nil
        var hooks = hooks
        if let mock {
            let fake = mock.autoBackup
            hooks.findAutoBackup = { fake }
        }
        self.hooks = hooks
        // 这一趟已经重建成功过（又进了这一页）：两行锁着、页上留着那张纸条（`pageNote`），不再弹弹层。
        self.isLocked = hooks.needsFullQuit() || (mock?.locked ?? false)
        self.sheet = mock?.sheet
    }

    // MARK: 列表

    /// 页面上的行：有能用的自动备份就先摆它，再是「选一个备份文件」。锁住了两行都不响应。
    func rows(_ lang: String = AppLanguage.current) -> [Row] {
        var out: [Row] = []
        if let autoBackup {
            out.append(Row(kind: .autoBackup, label: RestoreBackupCopy.autoLabel(lang), small: RestoreBackupCopy.autoSmall(autoBackup, lang),
                           value: nil, isEnabled: !isLocked))
        }
        out.append(Row(kind: .pickFile, label: RestoreBackupCopy.pickLabel(lang), small: nil, value: RestoreBackupCopy.pickValue,
                       isEnabled: !isLocked))
        return out
    }

    /// 重建成功之后页上留着的那张纸条（设计 217b）：整句 + 要加粗的前半句；没锁住 = nil（不画）。
    func pageNote(_ lang: String = AppLanguage.current) -> (text: String, bold: String)? {
        guard isLocked else { return nil }
        let parts = RestoreBackupCopy.rebuiltParts(lang)
        return (RestoreBackupCopy.joined(parts, lang), parts.title)
    }

    /// 页面出现：找自动备份（读文件 + 解码放后台线程做）。锁住了也找（只读，不写）：这一趟再进来要和 217b 一个样子（两行都在、都灰着）。
    func appeared() async {
        RestoreMockupState.reset()   // 稿图摆位：这一个控制器已经上屏，摆位用完（页面上屏之前建出来又扔掉的那几个也读得到）
        let find = hooks.findAutoBackup
        autoBackup = await Task.detached(priority: .userInitiated) { find() }.value
    }

    // MARK: 选文件

    /// 系统文件选择器回来了。用户点了取消 = 什么都不做；选择器自己出错 = 读不出这个文件。
    func chose(_ result: Result<[URL], Error>, context: ModelContext) {
        guard !isLocked else { return }
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            open(url, context: context)
        case .failure(let error):
            if (error as? CocoaError)?.code == .userCancelled { return }
            sheet = .failed(.unreadable)
        }
    }

    /// 点了「用自动备份」。
    func useAutoBackup(context: ModelContext) {
        guard !isLocked, let url = autoBackup?.url else { return }
        open(url, context: context)
    }

    /// 这一趟已经重建成功过（锁着）时，再摆一次「重建好了」，什么都不做（不读文件、不重建）；返回 true = 摆了，调用方别再开文件选择器。
    /// 没锁 ⇒ 什么都不动、返回 false。新手引导里再点「导入备份」用它（进程级的 `needsFullQuit` 也认：引导页被重新建出来也是锁着的）。
    @discardableResult
    func presentRebuiltAgainIfLocked() -> Bool {
        guard isLocked || hooks.needsFullQuit() else { return false }
        isLocked = true
        pending = nil
        sheet = .rebuilt
        return true
    }

    /// 读 → 核（不动库）→ 摆确认弹层；读不出 / 核不过 ⇒ 摆「没导进来」。
    private func open(_ url: URL, context: ModelContext) {
        do {
            let data = try hooks.read(url)
            let backup = try ImportEngine.preview(data)
            pending = data
            if hooks.isDegraded() {
                sheet = .confirmRebuild(receipts: backup.counts.transactions, shops: backup.counts.categories)
            } else {
                sheet = .confirmReplace(phone: hooks.phoneReceipts(context),
                                        receipts: backup.counts.transactions, shops: backup.counts.categories)
            }
        } catch {
            pending = nil
            sheet = .failed(OnboardingImport.failure(error))
        }
    }

    // MARK: 确认之后

    /// 弹层上的「换掉」/「重建」。照摆着的那一张弹层做。
    func confirm(context: ModelContext) {
        guard let current = sheet, let data = pending else { return }
        pending = nil
        switch current {
        case .confirmReplace: replace(with: data, context: context)
        case .confirmRebuild: rebuild(with: data)
        case .failed, .rebuilt, .storeOpensNow, .rollbackIncomplete, .imported: break
        }
    }

    /// 收起弹层（「算了」/「好」/ 点暗幕）。等确认的备份也丢掉。
    /// 「导进来了」那张收起（点「好」或点暗幕）= 办完了：交给页面回上一页（`onImported`）。
    func close() {
        let finished = sheet
        sheet = nil
        pending = nil
        if case .imported(let counts)? = finished { onImported(counts) }
    }

    private func replace(with data: Data, context: ModelContext) {
        do {
            let counts = try hooks.importBackup(data, context)
            sheet = .imported(counts)
            hooks.afterReplace(context)
        } catch {
            sheet = .failed(OnboardingImport.failure(error))
        }
    }

    private func rebuild(with data: Data) {
        do {
            switch try hooks.rebuild(data) {
            case .rebuilt:
                isLocked = true
                sheet = .rebuilt
            case .storeOpensNow:
                sheet = .storeOpensNow
            }
        } catch is LedgerRestore.Failure {
            sheet = .rollbackIncomplete
        } catch {
            sheet = .failed(OnboardingImport.failure(error))
        }
    }
}

extension RestoreBackupController.Sheet {

    /// 这张弹层的脸（标题 / 纸条 / 钮）。字：现成的用现成的，新写的在 `RestoreBackupCopy`。
    /// 设计 §21：一句标题 + 一张纸条 + 钮；回不去的（215 换掉）、没办成的（219 没重建成 / 220 没导进来）纸条带橙边，别的普通。
    func face(lang: String = AppLanguage.current) -> RestoreBackupController.Face {
        typealias Action = RestoreBackupController.Face.Action
        let cancel = KeeperChatCopy.cancel(lang)
        let ok = KeeperChatCopy.ok(lang)
        let done = [Action(title: ok, style: .lime, role: .dismiss)]
        switch self {
        case .confirmReplace(let phone, let receipts, let shops):
            // 215：橙边 · 算了（纸白）+ 换掉（橙，不带图标：橙钮在这套稿图里配的是 ✕，放在「算了」旁边容易读成「取消」）。
            let copy = OnboardingCopy.importReplace(phoneReceipts: phone, backupReceipts: receipts, backupShops: shops, lang: lang)
            return .init(title: copy.title, note: copy.sub, warn: true,
                         buttons: [Action(title: copy.cancel, style: .paper, role: .dismiss),
                                   Action(title: copy.replace, style: .orange, role: .confirm)])
        case .confirmRebuild(let receipts, let shops):
            // 216：普通 · 算了（纸白）+ ✓ 重建（荧光黄）。
            let copy = RestoreBackupCopy.rebuildConfirm(receipts: receipts, shops: shops, lang)
            return .init(title: copy.title, note: copy.sub, warn: false,
                         buttons: [Action(title: cancel, style: .paper, role: .dismiss),
                                   Action(title: copy.confirm, style: .lime, role: .confirm, icon: "check")])
        case .failed(let failure):
            // 220：橙边 · 换文件救得了的给「换一个文件」（纸白）+ 好，否则只有好。
            let copy = OnboardingCopy.importFailed(lang: lang)
            var buttons: [Action] = []
            if ImportEngine.canRetryPick(failure) { buttons.append(Action(title: copy.retry, style: .paper, role: .retryPick)) }
            buttons.append(Action(title: copy.ok, style: .lime, role: .dismiss))
            return .init(title: copy.title, note: ImportEngine.message(for: failure, lang: lang), warn: true, buttons: buttons)
        case .rebuilt:
            // 217：普通 · 好。
            let parts = RestoreBackupCopy.rebuiltParts(lang)
            return .init(title: parts.title, note: parts.note, warn: false, buttons: done)
        case .storeOpensNow:
            // 218：普通 · 好。
            let parts = RestoreBackupCopy.storeOpensNowParts(lang)
            return .init(title: parts.title, note: parts.note, warn: false, buttons: done)
        case .rollbackIncomplete:
            // 219：橙边 · 好。
            let parts = RestoreBackupCopy.rollbackIncompleteParts(lang)
            return .init(title: parts.title, note: parts.note, warn: true, buttons: done)
        case .imported(let counts):
            // 215b：普通 · 好。
            let parts = ImportEngine.successParts(counts, lang: lang)
            return .init(title: parts.title, note: parts.note, warn: false, buttons: done)
        }
    }
}

// MARK: - 账本没打开时的去处条

/// 账本没打开（降级）时，钉在掌柜条上面的一条现成的去处条（`KeeperGoStripModel`，同 112 的「订阅 · …」那一类），点了到恢复页。
/// 掌柜条上那句告知（`KeeperBridge.degradedLine`）是占位字、点不了、一打字就没了，所以去处单摆一条：四个频道的根页都有、不用先说话（设计 `DESIGN-ANSWERS-9` §21-4 / 222 / 223）。
/// 摆在哪、什么时候出：`RestoreDock`（`Shell/RestoreDock.swift`，壳在 `StreetShell.chrome` 里挂一次）。⛔ 不碰掌柜的闸 / 提示词 / 工具说明。
@MainActor
enum RestoreBackupStrip {

    /// 去处：压在掌柜频道的栈上（同 `AssistantPageTargets` 的约定：用户按返回就回到聊天）。
    static let target = KeeperLinkTarget.route(.restoreBackup, channel: .keeper)

    /// 左边那一格的图标：现成的 `import`（往托盘里的箭头；222 / 223）。
    static let icon = "import"

    static func model(lang: String = AppLanguage.current) -> KeeperGoStripModel {
        KeeperGoStripModel(title: RestoreBackupCopy.stripTitle(lang), sub: RestoreBackupCopy.stripSub(lang), icon: icon, target: target)
    }
}
