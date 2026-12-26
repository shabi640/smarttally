//
//  RestoreBackupPage.swift
//  finance · v7 设置 › 账本 › 从备份恢复（`STRoute.restoreBackup`；POST-1.0 4.1，所有者 2026-11-24 答题 106 = A 先出过渡版，设计的图 213–221 来了之后换成定稿）
//
//  拼现成部件（STPage + STBackHeader + STList / STListRow + STBottomSheet / STSheetHost / STPaperNote / STButton）；弹层一个骨架「标题 + 纸条 + 钮」
//  （设计答复 §21：纸条回不去的 / 没办成的带橙边），逻辑、状态、字都在 `RestoreBackupModel.swift`（可单测）；这里只是把它画出来、把系统文件选择器接上。
//
//  · 有能用的自动备份（`LedgerRestore.findAutoBackup()`）⇒ 第一行写它是哪天的、几张小票几家店，点了用它；没有就不出这一行。
//  · 「选一个备份文件」⇒ 系统文件选择器（同新手引导：JSON / CSV / 纯文本都能选上，选了 CSV 说「导入要选 JSON 备份」）。
//  · 选定之后确认一次（账本好好的：换掉整本账；没打开：用备份重建、原来那份挪到一边不删），再做。
//  · 账本好好的、换成功：当场出一张「导进来了」弹层（`ImportEngine.successParts`），点「好」回上一页；掌柜条上不再说那一句（设计 215b）。
//  · 账本没打开、重建成功：弹一次「重建好了」，按「好」之后页上留着一张纸条「重建好了。请完全退出 App 再打开。」、下面两行灰掉点不了
//    （这一趟别再写，见 `RestoreBackupController.isLocked`）；这一趟再进这一页直接是这个样子、不再弹（设计 217 / 217b）。
//
//  进来的路：设置 › 账本那一行；账本没打开时，会话流里的去处条（`RestoreBackupStrip`）。
//

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct RestoreBackupPage: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.stEnglish) private var en

    @State private var controller = RestoreBackupController()
    /// 关的时候 `controller.sheet` 已经是 nil，滑下去那 220ms 还得画它（同新手引导的 `lastSheet`）。
    @State private var lastSheet: RestoreBackupController.Sheet?
    @State private var picking = false
    /// 返回钮的字：进来时定一次（转场中途栈变了也不跟着变）。
    @State private var backText: String?

    private var lang: String { en ? "en" : "zh-Hans" }

    /// 频道读 `router.backLabelChannel`（折叠屏，同别的页）：一格 = `channel`（手机逐字原样）；两格 = 右格的频道名 ——
    /// 两格时从左格的去处条进来，页开在右格（掌柜层），`channel` 这时读成 `.keeper`，返回字会写成「掌柜」，按了露出来的却是右格的街区。
    private var currentBackLabel: String {
        RestoreBackupCopy.backLabel(path: router.path, channel: router.backLabelChannel, lang: lang)
    }

    var body: some View {
        ZStack {
            STPage(full: true) {
                STBackHeader(back: backText ?? currentBackLabel, title: RestoreBackupCopy.title(lang), tightEnglishTitle: true,
                             onBack: { router.pop() })
                RestoreBackupContent(note: controller.pageNote(lang), rows: controller.rows(lang), onTap: tapRow)
            }
            STSheetHost(isPresented: Binding(get: { controller.sheet != nil }, set: { if !$0 { controller.close() } })) {
                if let s = controller.sheet ?? lastSheet { sheetView(s) }
            }
            // 只横向、只 container（折叠屏上的一句，写法同 `NewShopPage` 的两个宿主）：Duo 上导航栈里的页拿到的是窗口的真安全区（竖条那一边 84，D4 实测），宿主不横向忽略的话
            // 框已经被让掉 84、面板（`STSheetRailInset`）再让 84 就多让一份，暗幕也盖不到条那一列；手机竖屏横向安全区是 0，这一句不起作用。
            .ignoresSafeArea(.container, edges: .horizontal)
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .commaSeparatedText, .plainText],
                      allowsMultipleSelection: false) { controller.chose($0, context: context) }
        .onChange(of: controller.sheet) { _, s in if let s { lastSheet = s } }
        .task {
            if backText == nil { backText = currentBackLabel }
            // 换成功、「导进来了」那张弹层收起：回上一页。只捕获 router 一个对象，别把整个视图捕获进控制器（会成环）。
            let nav = router
            controller.onImported = { _ in nav.pop() }
            await controller.appeared()
        }
    }

    private func tapRow(_ kind: RestoreBackupController.Row.Kind) {
        switch kind {
        case .autoBackup: controller.useAutoBackup(context: context)
        case .pickFile: picking = true
        }
    }

    // MARK: - 弹层

    /// 弹层都一个骨架（标题 + 纸条 + 几颗钮，设计 §21），长什么字由 `Sheet.face` 算；怎么画在 `RestoreSheetFaceView`（新手引导第一步账本打不开时也用它）。
    private func sheetView(_ s: RestoreBackupController.Sheet) -> some View {
        RestoreSheetFaceView(face: s.face(lang: lang), onTap: perform)
    }

    private func perform(_ role: RestoreBackupController.ButtonRole) {
        switch role {
        case .dismiss: controller.close()
        case .confirm: controller.confirm(context: context)
        case .retryPick:
            controller.close()
            picking = true
        }
    }
}

/// 恢复那一套弹层的画法（设计 §21）：标题 + 纸条（`RestoreSheetNote`）+ 几颗钮，字、样式、钮做什么都由 `RestoreBackupController.Face` 说了算。
/// 设置 › 从备份恢复（`RestoreBackupPage`）和新手引导第一步账本没打开时的「导入备份」（`OnboardingStartPage`）画的是同一份，所以不是 private。
struct RestoreSheetFaceView: View {
    let face: RestoreBackupController.Face
    var onTap: (RestoreBackupController.ButtonRole) -> Void

    var body: some View {
        STBottomSheet(title: face.title) {
            RestoreSheetNote(text: face.note, warn: face.warn)
        } buttons: {
            ForEach(Array(face.buttons.enumerated()), id: \.offset) { item in
                STButton(item.element.title, icon: item.element.icon, style: item.element.style, small: true, expand: true) {
                    onTap(item.element.role)
                }
            }
        }
    }
}

/// 弹层里的那张纸条（设计 §21 `.pnote.rsay`）：纸白、3px 黑边、内边距 10 / 12、字 500 13/1.55、不加小标签；离标题 12（覆盖纸条自带的 10）；
/// `warn` = 左边 8px 橙边（回不去的、没办成的）。「导入备份」那两张弹层（`OnboardingStartPage`）也用它，所以不是 private。
struct RestoreSheetNote: View {
    let text: String
    var warn: Bool = false

    var body: some View {
        STPaperNote(text: STStripPart(text), size: 13, warn: warn)
            .stMargin(top: 12)
    }
}

/// 页眉下面的内容（拆成单独的视图：类型深度别全压在页面的 body 上）：重建成功之后先是一张纸条（设计 217b：前半句加粗、后半句正常，13 号），
/// 下面是列表（锁住的行灰着）。整块离页眉 8；有纸条时列表离纸条 10（没有纸条时列表就是离页眉 8）。
/// 普通 VStack 里 `STFlow` 的外边距不起作用，所以纸条自带的 10 / 列表自带的 8 都不会叠上来，间距在这里写死。
private struct RestoreBackupContent: View {
    let note: (text: String, bold: String)?
    let rows: [RestoreBackupController.Row]
    var onTap: (RestoreBackupController.Row.Kind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let note {
                STPaperNote(text: STStripPart(note.text, bold: [note.bold]), size: 13)
            }
            RestoreBackupRows(rows: rows, onTap: onTap)
                .padding(.top, note == nil ? 0 : 10)
        }
        .stMargin(top: 8)
    }
}

/// 列表。
private struct RestoreBackupRows: View {
    let rows: [RestoreBackupController.Row]
    var onTap: (RestoreBackupController.Row.Kind) -> Void

    var body: some View {
        STList {
            ForEach(rows) { row in
                STListRow(label: row.label, small: row.small, value: row.value, locked: !row.isEnabled, onTap: handler(row))
            }
        }
    }

    /// 锁住的行点了没反应（`onTap == nil` = 整行不可点）。
    private func handler(_ row: RestoreBackupController.Row) -> (() -> Void)? {
        guard row.isEnabled else { return nil }
        return { onTap(row.kind) }
    }
}
