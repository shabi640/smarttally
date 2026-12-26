//
//  ExportBackupSheet.swift
//  finance · v7 屏幕组 U7（16b「导出 / 备份」，`STSheet.exportBackup`）
//
//  稿图没画这一张（16b 那一行只有「CSV · JSON」）。简报：两张 STChoiceCard（CSV 表格 · 全部小票 / JSON 备份 · 换机用）
//  + 「分享」→ `ExportEngine.csv / backupJSON` → `UIActivityViewController`；底下小字「导入备份在设置 › 从备份恢复」（文109；
//  导入也在新手引导第一步，这里只指设置里那一条，因为这张弹层也会从掌柜的去处打开、那时看不到设置页）。
//  用户决策 #16：CSV / JSON + 系统分享；导入走文件选择器（设置 › 从备份恢复 / 新手引导第一步）；不认没有 `format` 那一格的老格式备份。
//  文件现做现写进 tmp（`ExportEngine.writeTemp`），按「分享」那一刻才生成；分享完成（不是取消）才关弹层。
//

import SwiftUI
import SwiftData
import UIKit

struct ExportBackupSheet: View {
    enum Choice: Hashable { case csv, json }

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.stEnglish) private var en

    @State private var choice: Choice = .csv
    @State private var receiptCount: Int?
    @State private var failure: String?

    private var lang: String { en ? "en" : "zh-Hans" }

    var body: some View {
        STBottomSheet(title: L("导出 / 备份", "Export / backup", lang),
                      sub: ExportCopy.sub(receipts: receiptCount, lang: lang),
                      foot: L("导入备份在设置 › 从备份恢复", "To import a backup, use Settings › Restore from backup", lang)) {
            STChoiceCard(title: L("CSV 表格", "CSV spreadsheet", lang),
                         sub: L("全部小票 · 一张一行 · 表格软件都能开", "All receipts · one per row · opens in any spreadsheet", lang),
                         on: choice == .csv) { choice = .csv; failure = nil }
            STChoiceCard(title: L("JSON 备份", "JSON backup", lang),
                         sub: L("换机用 · 小票、店、章、规则、回执都在一个文件里", "For a new phone · receipts, shops, stamps, rules and history in one file", lang),
                         on: choice == .json) { choice = .json; failure = nil }
            if let failure {
                STNote(failure, color: ST.Color.orange)
            }
        } buttons: {
            STButton(L("取消", "Cancel", lang), style: .paper, small: true, expand: true) { router.dismissSheet() }
            STButton(L("分享", "Share", lang), icon: "export", style: .lime, small: true, expand: true) { share() }
        }
        .task {
            // 掌柜 `show_export` 预选的格式（`AssistantPrefill.exportKind`，AI 接口批 B1）：取走即清。并进已有的这个 task，不多加修饰符。
            if let kind = AssistantPrefill.exportKind {
                AssistantPrefill.exportKind = nil
                choice = kind == AssistantExportKind.backupJSON.rawValue ? .json : .csv
            }
            receiptCount = (try? context.fetchCount(FetchDescriptor<Transaction>())) ?? 0
        }
    }

    private func share() {
        do {
            let url = try ExportFiles.make(choice, context: context)
            failure = nil
            SharePresenter.present([url]) { completed in
                if completed { router.dismissSheet() }
            }
        } catch {
            failure = ExportCopy.failure(error, lang: lang)
        }
    }
}

// MARK: - 文案 / 生成文件

enum ExportCopy {
    /// 「312 张小票 · 文件由你自己分享出去，不上传」
    static func sub(receipts: Int?, lang: String) -> String {
        let tail = L("文件由你自己分享出去，不上传", "you share the file yourself; nothing is uploaded", lang)
        guard let n = receipts else { return tail }
        return L("\(n) 张小票 · \(tail)", "\(SettingsCopy.plural(n, "receipt")) · \(tail)", lang)
    }

    /// 账本库没打开（降级）时导出被拒说的那句（所有者定的字）：手动导出（CSV / JSON）与报税 / 鞋盒导出（66 屏）共用。
    static func unavailable(_ lang: String) -> String {
        L("账本现在打不开，没法导出。完全退出 App 再打开试试。",
          "The ledger can't be opened right now, so it can't be exported. Quit the app and reopen it.", lang)
    }

    /// 导出没做出来时弹层里那行橙字：账本库没打开（降级）⇒ `unavailable`，别的错照旧一句。
    static func failure(_ error: Error, lang: String) -> String {
        if case LedgerIntentError.databaseUnavailable = error { return unavailable(lang) }
        return L("没做出来，再按一次试试", "Couldn't make the file, try again", lang)
    }
}

enum ExportFiles {
    /// 按选的那一种现做文件、写进 tmp，返回文件地址（文件名 = E6 的 `csvFileName` / `backupFileName`）。
    /// 降级（账本库没打开）时 CSV / JSON 都拒：降级库是空的，导出去的是一本空账，用户会当成真备份收起来。
    @MainActor
    static func make(_ choice: ExportBackupSheet.Choice, context: ModelContext) throws -> URL {
        guard !LedgerStoreHealth.isDegraded else { throw LedgerIntentError.databaseUnavailable }
        switch choice {
        case .csv:
            return try ExportEngine.writeTemp(ExportEngine.allTransactionsCSV(context: context),
                                              name: ExportEngine.csvFileName())
        case .json:
            return try ExportEngine.writeTemp(try ExportEngine.backupJSON(context: context),
                                              name: ExportEngine.backupFileName())
        }
    }
}

// MARK: - 系统分享

/// 分享面板指着「点它的那颗钮」（Duo 契约 §4 末条）。
/// iPhone Duo 内屏是常规宽度，系统分享面板（`UIActivityViewController`）在那里是 popover，锚在 `sourceView` / `sourceRect` 指的地方；
/// 外屏、分屏、普通 iPhone 是紧凑宽度，系统把 popover 自动变成底部 sheet，`sourceRect` 不起作用 ⇒ 手机上调不调这一步都看不出区别。
/// `source` 是那颗钮在 SwiftUI `.global` 坐标里的框（= 窗口坐标）；`presenter.view` 在窗口里可能有偏移，所以要换算。
/// 调用方没传（`nil`）就用刚按的那颗钮：`STButton` / `STSquareButton` 被按下时把自己的全局框记在 `STPressedFrame`，这里取最近 10 秒内的那个。
@MainActor
enum STShareSource {
    /// `source` 和 `STPressedFrame.recent()` 都没有 ⇒ 一样都不动（调用方原来设的 `sourceView` / `sourceRect` 照旧）；
    /// 否则（调用方传的优先，没传就用刚按的钮）且 `controller.popoverPresentationController` 不是 nil ⇒ `sourceView = presenter.view`、
    /// `sourceRect = presenter.view.convert(框, from: nil)`（窗口坐标 → presenter 的 view 里）；别的情况什么都不做。
    static func apply(_ source: CGRect?, to controller: UIViewController, presenter: UIViewController) {
        guard let source = source ?? STPressedFrame.recent(), let pop = controller.popoverPresentationController else { return }
        pop.sourceView = presenter.view
        pop.sourceRect = presenter.view.convert(source, from: nil)
    }
}

/// 从最上面那一层 VC 弹 `UIActivityViewController`（SwiftUI 弹层是壳画的，不是系统 sheet，所以要找真正的顶层 VC）。
enum SharePresenter {
    @MainActor
    static func present(_ items: [Any], source: CGRect? = nil, completion: @escaping (Bool) -> Void = { _ in }) {
        guard let top = topViewController() else { completion(false); return }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        vc.completionWithItemsHandler = { _, completed, _, _ in completion(completed) }
        if let pop = vc.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 80, width: 1, height: 1)
        }
        STShareSource.apply(source, to: vc, presenter: top)
        top.present(vc, animated: true)
    }

    @MainActor
    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var top = (scene?.keyWindow ?? scene?.windows.first)?.rootViewController else { return nil }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}
