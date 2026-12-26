//
//  SmartLedgerImageIntent.swift
//  finance
//
//  直接吃图片的记账指令 —— 版面感知链路的入口。
//
//  为什么要新建一个而不是改 SmartLedgerIntent 的签名：
//  你只有一台设备、一条轻点背面链路。把 ocrText 从 String 改成 String? 会让
//  已经配好的快捷指令进入「需要修复」状态，改坏了当场记不了账。
//  新旧并存跑一段时间，确认稳定后再考虑淘汰老的（**别直接删**，
//  删掉之后快捷指令 App 里的引用会静默变成损坏动作）。
//
//  和老链路的区别：
//    老：截屏 → 从图像中提取文本 → 智能识别记账（扁平文本，行列关系已丢失）
//    新：截屏 → 智能识别记账(图片)         （版面重建，标签和金额同行）
//    （「截屏」是快捷指令那个动作在中文系统里的真名，出处写在 `ShortcutSetupView` 第 2 步那块碑上。）
//  实测差异：香港酒家单据 168.00（一道菜）→ 711.5（總計）。
//
//  ⚠️ **这个 intent 的 @Parameter 一个字都不要动。** 用户手上那条快捷指令是
//  Apple 签名分发的，改参数签名会让它变成「需要修复」，当场记不了账。
//  后来加的所有交互（确认卡片、就地纠错、App 交接）都在 perform() 内部完成，
//  对快捷指令编辑器完全不可见。
//
//  ## 认字段（第 2 步）谁来读（下一版 · 截图记账交给掌柜 AI 读；RULINGS 第 187–201 条，题 210–215、490–496、500）
//
//  识字永远在手机上（Vision）。认字段：手机模型能用 ⇒ 手机模型（照旧）；手机模型**因为三种原因用不了**
//  （不支持 / 没开 Apple 智能 / 模型还在下载 —— `ScreenshotCloudReader.covers`）⇒ 看这个人订着掌柜联网、并点过带截图那一行的新同意卡
//  （`ScreenshotCloudReader.cloudPermission`）：是 ⇒ 认出的文字先在手机上抹掉邮箱 / 电话 / 地址 / 长串号码，连同金额候选和店名单
//  经转发服务的 `extract` 路线交给掌柜 AI，10 秒内拿到能用的答案就装成和手机模型一样的 `AITransactionResult`；
//  否 / 超时 / 出错 / 答案作废 ⇒ 悄悄退回本机启发式草稿，确认框和今天一字不差（214）。内地店面、`modelUnavailable`、模型跑了出错的几种不问。
//  拿到结果之后「日期接地 → 币种议会 → 规则 → 审计」是同一段代码（`land`），手机模型那条路的行为没变。
//  确认框第一行：掌柜 AI 读成功、没有疑点时印「掌柜 AI 读的:」，有疑点照旧先说疑点（`resultPrefix`、`DraftEditStore.Session.readBy`）。
//

import AppIntents
import SwiftData
import SwiftUI
import Foundation
import UniformTypeIdentifiers

/// NSError descriptions/userInfo may contain the receipt's path or filename.
/// Log only a fixed category and numeric code; never echo a domain supplied by an error.
enum IntentFailureDiagnostic {
    static func summary(_ error: Error) -> String {
        let failure = error as NSError
        let category: String
        switch failure.domain {
        case NSCocoaErrorDomain: category = "Cocoa"
        case NSURLErrorDomain: category = "URL"
        case NSItemProvider.errorDomain: category = "ItemProvider"
        case IntentFile.IntentFileError.errorDomain: category = "IntentFile"
        default: category = "输入或OCR"
        }
        return "类别=\(category)，错误码=\(failure.code)"
    }
}

/// 自定义类型标识符也可能含用户信息；诊断只返回固定标签与计数。
enum IntentImageInputDiagnostic {
    static func typeLabel(_ type: UTType?) -> String {
        guard let type else { return "未声明" }
        switch type {
        case .png: return "PNG"
        case .jpeg: return "JPEG"
        case .heic: return "HEIC"
        case .heif: return "HEIF"
        case .tiff: return "TIFF"
        case .gif: return "GIF"
        case .webP: return "WebP"
        case .bmp: return "BMP"
        case .image: return "图像"
        case .data: return "数据"
        default: return type.conforms(to: .image) ? "其他图像" : "其他"
        }
    }

    static func representations(declared: UTType?, available: [UTType]) -> String {
        let imageCount = available.filter { $0.conforms(to: .image) }.count
        return "声明类型=\(typeLabel(declared))，可用类型数=\(available.count)，图像类型数=\(imageCount)"
    }
}

/// 保留已有内联数据；只有空数据才尝试宿主提供的本地文件URL。
/// 读取成功只表示拿到了字节，图像是否有效仍由ReceiptOCR裁定。
/// 宿主实测（delivery-controls-20261030：正常签名构建，快捷指令 Files 选图）：iOS 26.1 模拟器交来内联数据；
/// iOS 27.0 模拟器交来「内联0字节 + 安全作用域本地URL」，由 `load` 的URL分支读到。两种都不进下面的异步回退。
enum IntentImageInput {
    /// 只请求宿主实际声明的图像表示，不从文件名猜类型，也不强制转成PNG或JPEG。
    /// 只服务 `materializeImage` 那条防御性回退；SDK不承诺请求表示与原文件逐字节一致。
    static func imageContentType(declared: UTType?, available: [UTType]) throws -> UTType {
        if let declared, declared.conforms(to: .image), available.contains(declared) {
            return declared
        }
        guard let type = available.first(where: { $0.conforms(to: .image) }) else {
            throw IntentFile.IntentFileError.failedToLoadFile
        }
        return type
    }

    /// 防御性回退：同步data与fileURL都为空时，才经公开的异步表示接口取数据；
    /// 数据表示明确报ItemProvider不可用时，只向同一个文件请求一次同类型文件表示。
    /// ⚠️ 签名构建的宿主交付里**没有观察到**哪一次走到这里，它也不是哪次宿主失败的修复。2026-10-23～25
    /// 在 27.0 模拟器上走到这里、数据表示与文件表示都报 ItemProvider −1000（No loader block）的那几次，
    /// 跑的都是 `CODE_SIGNING_ALLOWED=NO` 构建（二进制里没有内嵌 entitlements）—— 测试假象：同一源码只把签名打开，
    /// 同一台机、同一条路径就交付了（delivery-controls-20261030 的 V1c 对 V1b）。保留它只为那种只提供延迟表示的 provider。
    static func materializeImage(_ file: IntentFile) async throws -> Data {
        let declared = file.type
        let available = file.availableContentTypes
        LedgerDiagnostics.step("①d 图像表示信息：\(IntentImageInputDiagnostic.representations(declared: declared, available: available))")
        let type = try imageContentType(declared: declared, available: available)
        LedgerDiagnostics.step("①d 图像表示已选：类型=\(IntentImageInputDiagnostic.typeLabel(type))；开始SDK数据请求")
        return try await loadRepresentation(data: {
            try await file.data(contentType: type)
        }, file: { handler in
            try await file.withFile(contentType: type, allowOpenInPlace: false,
                                    fileHandler: handler)
        })
    }

    /// 分离交付操作以测试回退边界；生产调用始终绑定同一IntentFile和已选类型。
    /// 文件URL只交给回调读取，不能在系统回收临时文件后继续使用。
    static func loadRepresentation(
        data: () async throws -> Data,
        file: (_ handler: @escaping (URL, Bool) async throws -> Data) async throws -> Data
    ) async throws -> Data {
        let bytes: Data
        do {
            bytes = try await data()
            LedgerDiagnostics.step("①d SDK图像数据已返回：\(bytes.count)字节")
        } catch {
            let failure = error as NSError
            guard failure.domain == NSItemProvider.errorDomain,
                  failure.code == NSItemProvider.ErrorCode.itemUnavailableError.rawValue else {
                throw error
            }
            LedgerDiagnostics.step("①e SDK数据表示不可用：\(IntentFailureDiagnostic.summary(error))；请求同类型文件表示")
            do {
                return try await file { url, openedInPlace in
                    LedgerDiagnostics.step("①e 文件表示回调：本地=\(url.isFileURL)，就地=\(openedInPlace)")
                    do {
                        // 完整读取发生在withFile回调内；不保存URL，不请求映射即将回收的临时文件。
                        let data = try load(inline: Data(), fileURL: url,
                                            read: { try Data(contentsOf: $0) })
                        LedgerDiagnostics.step("①e 文件表示读取完成：\(data.count)字节")
                        return data
                    } catch {
                        LedgerDiagnostics.step("①e 文件表示读取失败：\(IntentFailureDiagnostic.summary(error))")
                        throw error
                    }
                }
            } catch {
                LedgerDiagnostics.step("①e 文件表示未完成：\(IntentFailureDiagnostic.summary(error))")
                throw error
            }
        }
        guard !bytes.isEmpty else {
            LedgerDiagnostics.step("①d SDK图像数据为空，拒绝进入OCR")
            throw IntentFile.IntentFileError.failedToLoadData
        }
        return bytes
    }

    static func load(inline: Data, fileURL: URL?,
                     beginAccess: (URL) -> Bool = { $0.startAccessingSecurityScopedResource() },
                     endAccess: (URL) -> Void = { $0.stopAccessingSecurityScopedResource() },
                     read: (URL) throws -> Data = { try Data(contentsOf: $0, options: .mappedIfSafe) },
                     scopeObserved: (Bool) -> Void = { _ in }) throws -> Data {
        if !inline.isEmpty { return inline }
        guard let fileURL, fileURL.isFileURL else {
            throw IntentFile.IntentFileError.failedToLoadFile
        }
        let started = beginAccess(fileURL)
        defer { if started { endAccess(fileURL) } }
        scopeObserved(started)
        // 自身沙箱里的文件可能不需要安全作用域，start=false不等于不可读。
        let bytes = try read(fileURL)
        guard !bytes.isEmpty else { throw IntentFile.IntentFileError.failedToLoadData }
        return bytes
    }
}

struct SmartLedgerImageIntent: AppIntent {
    // ⚠️ 这三行是**有时间窗**的决定：快捷指令 App / 控制中心 / Siri 里显示的就是它们，
    // 而一旦 iCloud 快捷指令链接分发出去，改动作名会让用户手上那条指令变「需要修复」。
    // 目标用户是英国 / 德国 / 瑞士等欧洲用户 —— 所以**元数据一律英文**，
    // App 内文案才走 L() 双语。（这里不能用 L()：AppIntent 的静态元数据是在 App 启动前
    // 由系统抽取的，那时读不到 @AppStorage 的语言设置。）
    static var title: LocalizedStringResource = "Log Expense from Image"
    // searchKeywords 是新用户在快捷指令的动作搜索框里能打出来的那些词。
    // 动作名是英文的（"Log Expense from Image"），而 App 在快捷指令里的分组名走的是
    // bundle 显示名「Smart Tally」—— 两者都不是中文用户会打的「记账」，不给关键词的话，
    // 照着设置页一步步做的人搜什么都搜不到。SDK 签名已核实：
    // AppIntents.swiftinterface:867 `init(_:categoryName:searchKeywords:)`。
    // ⚠️ 关键词表与 `OpenQuickAddIntent` 保持同一套抓手（那边是 "manual"/"记一笔"）——
    // 两个 intent 分别是「拍/截图记」和「手动记」，用户在搜索框里打的词是同一批。
    // 动作说明（`description`，快捷指令编辑器里看得到；不是动作名、也不是参数签名，改它不会让用户手上那条指令「需要修复」）：
    // 2026-12-10 删了 `on device`（方案 §5.2、任务书 §3 第 5 条）—— Apple 智能用不了时这一步可能交给掌柜 AI 读，说「在手机上」就不准了；
    // ⛔ 也不写 Apple（11-18 苹果退过信：动作说明不能含 apple）。`searchKeywords` 不动。
    static var description = IntentDescription(
        "Reads a payment screenshot or receipt photo and logs the expense — no separate text-extraction step.",
        searchKeywords: ["Smart Tally", "receipt", "expense", "记账", "截图"])
    static var openAppWhenRun: Bool = false

    // ⚠️ inputConnectionBehavior: .connectToPreviousIntentResult 是关键 ——
    // 它让这个图片参数**自动接上「截屏」动作的输出**。没有它，用户在快捷指令里
    // 点这个参数会直接跳文件 App、连不上「截屏」那个变量（动作名与它的输出变量名在中文系统里
    // 都叫「截屏」）。
    //
    // ⚠️ 变量名 `receipt` 和类型 `IntentFile` 一个字都不能动（那才是参数的身份）。
    // `title:` 只是显示用的标签，换语言不影响已配好的快捷指令。
    @Parameter(title: "Screenshot or Receipt",
               supportedContentTypes: [.image],
               inputConnectionBehavior: .connectToPreviousIntentResult)
    var receipt: IntentFile

    // 快捷指令编辑器里就一个参数，干净。
    static var parameterSummary: some ParameterSummary {
        Summary("Log an expense from \(\.$receipt)")
    }

    // ⚠️⚠️ 返回类型里的 `& OpensIntent` **一个字都不能删**，它不是装饰。
    //
    // 这里的两条 `return .result(opensIntent:…)`（OCR 死胡同的「手动记一笔」、确认列表的
    // 「在 App 里改」）在签名漏掉 `OpensIntent` 时**编译完全通过、运行期整条交接被框架丢弃**：
    //     F finance[…] [PerformAction] perform() returned types not declared in method signature
    //       - Did not declare OpensIntent but provided one
    //     BackgroundShortcutRunner … Execution Metrics: … didForeground: NO
    // 用户看到的是「快捷指令报成功 + 一条『在 Smart Tally 里继续改这一笔』的横幅」，
    // 进 App 却一个字都没有 —— 比静默失败更伤信任（2026-08-11 用户实际撞到的那次）。
    //
    // 为什么类型检查看不出来：带 snippet 的那组重载
    // （`AppIntents.swiftinterface:4450` `result(opensIntent:dialog:snippetIntent:)`）
    // 把 opensIntent 的泛型位**擦成了 `Never`**，而 `:4391`
    // `extension IntentResultContainer : OpensIntent` 是**无条件**成立的 ——
    // 于是编译器满意，只有 AppIntents 的元数据抽取器和运行期对账能发现差异。
    //
    // 这一条只活在编译产物 `Metadata.appintents/extract.actionsdata` 里，
    // 单测碰不到 —— 所以有 `scripts/check-appintents-metadata.py` 钉着
    // （`outputFlags & 1 == 1`、`openAppWhenRun == false`、`len(parameters) == 1`）。
    // ⛔ 加 `& OpensIntent` **不会**让 App 变成前台启动：`openAppWhenRun` 仍是 false
    //    （编译产物实测 36→37，openAppWhenRun 与参数签名一字未动），
    //    Tier 0「2 次点击、不开 App」的承诺不受影响。
    @MainActor
    func perform() async throws -> some IntentResult & OpensIntent & ShowsSnippetIntent & ProvidesDialog {
        // 下一版 · 中国内地：进门起一个后台任务读一次 App Store 店面（不等结果；⛔ 不 await，非内地的人不能因此慢一点）。
        KeeperRegionStore.refreshInBackground()
        LedgerDiagnostics.begin()
        let context = ModelContext(SharedModelContainer.shared.container)
        let manager = TransactionManager(context: context)

        // 1. 版面感知 OCR（自动语种 + 去倾斜 + 制表符分列）
        //
        // §0.8 ⑨：OCR 走不通（识别抛错 / 图里没有文字）**不再直接 throw** ——
        // 以前用户看到一条红色横幅，文字里写着「可以打开 App 手动记一笔」，
        // 但手上没有任何可点的路，付款页又已经翻过去了。字里有路、手上没路。
        // 现在两个死胡同都改成 requestChoice：「打开 App 手动记一笔 / 取消」。
        var ocrDeadEnd: String?   // 走不下去的原因（给用户看的整句话）；nil = OCR 正常
        var rawText = ""
        // §0.10 三期：字形分类器的候选档议会票（改写档在 ReceiptOCR 内部就完成了 ——
        // 返回文本里 €→£ 已改好，铁证由 currencyFromSymbols 自然恢复，这里无感）。
        var glyphVote: String?
        do {
            let inline = receipt.data
            let fileURL = inline.isEmpty ? receipt.fileURL : nil
            // 不记录文件名/路径；URL存在与读取成功是两件事，分别取证。
            LedgerDiagnostics.step("①a 图片输入：内联\(inline.count)字节，文件URL=\(fileURL != nil)，本地=\(fileURL?.isFileURL ?? false)")
            let bytes: Data
            if inline.isEmpty && fileURL == nil {
                // 不改变已有内联/URL的优先级；URL读取出错也不另寻替代文件。
                // 防御性回退（理由见 `IntentImageInput.materializeImage`）：签名构建在 26.1 / 27.0 模拟器上都走不到这里。
                // 面包屑里出现 ①d / ①e 时，先核实装着的是不是 `CODE_SIGNING_ALLOWED=NO` 的无签名构建。
                LedgerDiagnostics.step("①d 图片输入：请求系统异步图像表示")
                bytes = try await IntentImageInput.materializeImage(receipt)
            } else {
                bytes = try IntentImageInput.load(inline: inline, fileURL: fileURL,
                    scopeObserved: { started in
                        LedgerDiagnostics.step("①b 文件安全作用域已开启=\(started)")
                    })
            }
            LedgerDiagnostics.step("①c 图片输入读取完成：\(bytes.count)字节")
            let ocr = try await ReceiptOCR.recognize(data: bytes)
            rawText = ocr.text
            glyphVote = ocr.glyphVote
        } catch {
            LedgerDiagnostics.step("② 图片输入或 OCR 失败：\(IntentFailureDiagnostic.summary(error))")
            ocrDeadEnd = L("这张截图没识别出来。要打开 App 手动记一笔吗？",
                           "Couldn't read this screenshot. Do you want to log it manually in the app?")
        }
        if ocrDeadEnd == nil,
           rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // 一个字都没认出来 —— 连兜底草稿都凑不出来，和 OCR 失败走同一个出口。
            LedgerDiagnostics.step("② 图里没有识别到文字")
            ocrDeadEnd = L("图片里没有识别到文字。要打开 App 手动记一笔吗？",
                           "No text was recognised in the image. Do you want to log it manually in the app?")
        }
        // 1.5 还原「上标便士」。
        //
        // 电商网页（Amazon / eBay）把便士渲染成上标 `£42²⁸`，Vision 读出来是 `£4228` ——
        // 拿真实 Amazon 购物车截图实测过，而且裁剪放大到 8× 也一样、字符级 boundingBox
        // 又只有词级粒度，**这个信息在 OCR 阶段就永久没了**，只能在文本层还原。
        // 不还原的话 £42.28 会被记成 £4,228.00（100 倍）。
        //
        // ⚠️ 必须在**喂给 AI 之前**做：AI 看到的文本和用户在卡片上点的候选必须同源，
        // 否则模型选了个用户在候选条里根本找不到的数。
        // （OCR 已经死胡同时 rawText 是空串，这里空转一次，无害。）
        let (text, superscriptRestored) = DraftAudit.normalizeSuperscriptPrices(rawText)
        if ocrDeadEnd == nil {
            LedgerDiagnostics.step("② OCR 完成，识别到 \(text.count) 个字"
                                   + (superscriptRestored ? "（还原了上标便士）" : ""))
        }

        // 1.6 拒绝闸门：截到的根本不是付款页（控制中心/系统界面污染）时，这里就停。
        //
        // 真实翻车样本 cc-overlay（基线评测 2026-08-09）：覆盖层截图 OCR 只有 4 行系统 UI，
        // 管线却一路放行，最后编造出 PLN 100.00（100 来自电池百分比）。三组保守条件同时
        // 成立才拒（见 `nonPaymentCaptureReason` 的注释，宁可漏拒不可误拒）。在 AI 之前
        // 拦住，除了不出烂草稿，还**省一次端侧模型调用**。出口走上面 OCR 死胡同的同一条
        // §0.8 ⑨ requestChoice 路（「打开 App 手动记 / 取消」）。
        if ocrDeadEnd == nil,
           let rejectReason = DraftAudit.nonPaymentCaptureReason(ocrText: text) {
            LedgerDiagnostics.step("②b 拒绝闸门：\(rejectReason)")
            ocrDeadEnd = L("这张截图里没有付款信息。请回到付款页再截一次，或者现在打开 App 手动记一笔？",
                           "No payment info in this screenshot. Go back to the payment page and capture again, or log it manually in the app now?")
        }

        if let reason = ocrDeadEnd {
            let openApp = IntentChoiceOption(title: LocalizedStringResource(stringLiteral:
                L("打开 App 手动记一笔", "Open the app to log it manually")))
            // `requestChoice` 是 throws 的（AppIntents.swiftinterface:4539），取消/无交互
            // 上下文都从这里抛出去。没有这层 catch 时，`LedgerDiagnostics` 里这次运行会
            // 永远停在上一条 step、一行 `✓ …` 收场都没有（`finish` 才写 outcome），
            // 设置页显示的诊断就是一串断头面包屑，事后分不清「中断了」还是「卡住了」。
            // ⛔ 记完照样原样 rethrow：安静收场会把真·无交互失败伪装成「用户取消」。
            let choice: IntentChoiceOption
            do {
                choice = try await requestChoice(
                    between: [openApp, .cancel],
                    dialog: IntentDialog(LocalizedStringResource(stringLiteral: reason)))
            } catch {
                // 只记类型不记 `\(error)`：面包屑进 UserDefaults、UserDefaults 进备份，
                // 这里只放结构性信息（LedgerDiagnostics.swift:14-15 的约定）。
                LedgerDiagnostics.finish("死胡同选项被中断（\(type(of: error))）")
                throw error
            }
            if choice == openApp {
                LedgerDiagnostics.finish("识别走不通，用户选择打开 App 手动记")
                // 打开 App 的机制：这个 intent 是 openAppWhenRun = false（background-only），
                // 靠 `.result(opensIntent:)` 把 App 拉起来。
                // ⚠️ 这里原来传的是 `OpenURLIntent(URL(string: "paylog://add")!)` ——
                // `OpenURLIntent` 不放行自订 scheme（`LNURLLaunchRequestErrorDomain Code=1`），
                // 整条快捷指令会**报失败**并弹系统红字。改成复用自家的 `OpenQuickAddIntent`
                // （它本来就是 `openAppWhenRun = true`），表单由 App 侧的交接槽弹出来。
                // 详见 `DraftHandoffIntent.swift` 文件头。
                return .result(opensIntent: OpenQuickAddIntent(),
                               dialog: IntentDialog(LocalizedStringResource(stringLiteral:
                                   L("在 Smart Tally 里手动记这一笔。", "Log it manually in Smart Tally."))),
                               snippetIntent: EmptySnippetIntent())
            }
            // 用户主动取消不该是红色横幅（那看起来像出错了）—— 和 .list 档的取消同一姿势。
            LedgerDiagnostics.finish("识别走不通，用户取消")
            return .result(dialog: IntentDialog(LocalizedStringResource(stringLiteral:
                               L("没有保存这一笔。", "Nothing was saved."))),
                           snippetIntent: EmptySnippetIntent())
        }

        // 2. AI 提取。
        //
        // ⚠️ 这里**不再直接抛错终止**。以前 AI 一失败（模型没就绪 / 护栏 / 上下文超长）
        // 这一笔就白截了：用户看到一条红色横幅，而付款页早就翻过去了，只能凭记忆补。
        // 现在降级到启发式草稿、卡片照弹，改一下就能存。
        //
        // 下一版：先拿一份 `AITransactionResult?`（手机模型的；手机模型因三种原因用不了时是掌柜 AI 的），再统一往下走（`land`）。
        var aiResult: AITransactionResult?
        var failure: LedgerIntentError?
        var readBy: DraftReader = .onDevice

        do {
            // 下一版 · 中国内地：App Store 账户在内地时不调手机上的 Apple 模型（内地掌柜只走千问）。抛的这一句被下面
            // `catch let error as LedgerIntentError` 接住 ⇒ 照现成的启发式草稿降级，确认框第一行印这一句（`reasonLine`）。
            guard KeeperRegion.onDeviceModelAllowed else { throw LedgerIntentError.onDeviceAIOffInRegion }
            let analyzer = TransactionAIAnalyzer()
            aiResult = try await analyzer.analyze(
                text: text,
                availableCategories: manager.getAllCategoryNames(),
                layout: .reconstructed
            )
        } catch let error as LedgerIntentError {
            failure = error
            // 下一版 · 截图记账交给掌柜 AI 读（所有者 2026-12-04 / 12-06 / 12-07：RULINGS 第 187–201 条，题 210–215、490–496、500）：
            // 手机模型**因为这三种原因用不了**（不支持 / 没开 Apple 智能 / 模型还在下载；`covers` 只认这三种，内地店面、`modelUnavailable`、
            // 模型跑了出错的几种照旧不问）才问掌柜 AI —— 许不许（同意 + 新卡 + 订着）、抹个人信息、10 秒截止都在 `ScreenshotCloudReader.read` 里。
            // 读成功 ⇒ 装成和手机模型一样的结果、`failure = nil`，从 `land` 里「③」那一行起走同一段代码；
            // 其余一律（没许 / 超时 / 出错 / 作废 / 没发）悄悄退回今天的本机草稿，`failure` 仍是原来那一种，确认框第一行和今天一字不差。
            // ⛔ 面包屑只记结构（`Attempt.breadcrumb`），不记字、不记金额、不记商家、不记店名。
            if ScreenshotCloudReader.covers(error) {
                let attempt = await ScreenshotCloudReader.live().read(
                    ocrText: text, shops: ScreenshotCloudReader.shopNames(context: context))
                if attempt.status == .accepted, let fields = attempt.fields {
                    aiResult = fields.asResult
                    failure = nil
                    readBy = .keeperAI
                } else {
                    LedgerDiagnostics.step("③ 掌柜 AI：\(attempt.breadcrumb) → 本机草稿")
                }
            }
        }

        // 2.5 → 3.5：币种议会 / 规则 / 审计 / 反向候选 —— 抽成 `land`（评测入口也调它），逻辑一字没动，见那里。
        let landing = await Self.land(aiResult: aiResult, aiFailure: failure, readBy: readBy,
                                      text: text, rawText: rawText, superscriptRestored: superscriptRestored,
                                      glyphVote: glyphVote, manager: manager, homeCurrency: HomeCurrency.current)
        let draft = landing.draft
        let audit = landing.audit
        let reverseFixes = landing.reverseFixes
        let aiFailure = landing.aiFailure

        let token = DraftEditStore.shared.open(draft: draft, audit: audit, aiFailure: aiFailure,
                                               readBy: landing.readBy)
        // ⚠️ 这里**没有** defer close，而且不能加回来。
        //
        // 现在每一条返回路径都带着一个绑定了这个 token 的 snippet intent，
        // 而 snippet 是在 perform **返回之后**才渲染、而且会一直挂在屏幕上等用户操作的
        // （卡片上的「保存」按钮就靠它）。perform 一返回就关会话 = 卡片当场变成
        // 「已过期」，用户点什么都没用。
        //
        // 会话不会因此泄漏：10 分钟 TTL + 最多 3 份，超了自动挤掉；
        // App 内的表单在保存/取消时也会主动 close。

        // 4. 确认。三档形态见 ConfirmStyle 的注释。
        //
        // ⚠️⚠️ 这里**曾经**有一句
        //     `let style = systemContext.currentMode.canContinueInForeground ? ConfirmStyle.current : .text`
        // 用来「在后台自动化下退回纯文字」。**那是错的，而且是自相矛盾的错**，别再加回来：
        //
        //  ① 它必然为 false。这个 intent 声明了 `openAppWhenRun = false`（上面第 32 行），
        //     也就是 background-only；`canContinueInForeground` 问的正是「能不能把 App 拉到前台」。
        //     于是它由我们自己的声明决定、恒为 false —— 卡片档**永远轮不到执行**，
        //     用户看到的一直是那条旧的纯文字确认框。（真机上就是这么翻车的。）
        //  ② 就算它为 false 也不该退回 `.text` —— 因为 `.text` 那一档**同样**在调
        //     `requestConfirmation`。真到了没法显示 UI 的上下文，两条路一起失败，
        //     退回去一分钱好处都没有，纯粹是把新功能关掉。
        //
        // 结论：形态只由用户的设置决定。真跑在无人值守的自动化里，
        // 让 `requestConfirmation` 自己抛错（快捷指令会如实报「需要交互」），
        // 比我们猜一个代理指标要诚实。
        let style = ConfirmStyle.current
        // `IntentModes.Current` 只遵循 CustomDebugStringConvertible，用 String(reflecting:) 才拿得到人话。
        LedgerDiagnostics.step("④ 即将请求确认：形态=\(style.rawValue) 分层=\(audit.tier) "
                               + "模式=\(String(reflecting: systemContext.currentMode))")

        switch style {
        case .card:
            // ⚠️ 这一档在**快捷指令这个宿主里画不出来**，真机三次实测：
            //   · `requestConfirmation(…snippetIntent:)` → ④a 调了 perform，但 ④d 永不出现
            //     （SwiftUI 从没求值过 body），屏幕上一片空白；
            //   · `.result(…snippetIntent:)`            → 连 ④a 都没有，perform 根本不被调用，
            //     确认步骤整个消失、什么都没存（**比上一种更糟**）；
            //   · `.result(view:)` 静态 snippet         → ④g body 被求值了，但用户依然看不到。
            // 加上 Apple 文档「从控制中心的 control 执行的 intent 不能显示 snippet」，
            // 以及论坛 FB21076429（iOS 26.1→26.2 beta 3 均存在、无 workaround）。
            //
            // 所以这里**用回 requestConfirmation** —— 它至少：确认框会弹、dialog 摘要看得见、
            // 用户点 Add 能存上。snippet 画不出来时它是无害的附加物；
            // 哪天在 Siri / Spotlight 这类宿主里跑，或者 Apple 修好了，卡片会自己出现。
            //
            // ⛔ 别再改成 `.result(…snippetIntent:)`：那条路会让确认步骤**彻底消失**。
            do {
                try await requestConfirmation(
                    actionName: .add,
                    dialog: Self.summaryDialog(draft, prefix: Self.resultPrefix(readBy: landing.readBy)),
                    snippetIntent: ConfirmDraftSnippetIntent(session: token)
                )
            } catch {
                LedgerDiagnostics.finish("确认框抛错，没有保存：\(error)")
                throw error
            }

        case .list:
            // ⭐ 「就地纠错」的**真正**实现 —— 用纯系统 UI，不依赖 snippet 渲染。
            //
            // 原本的设计是在 SwiftUI 卡片上点候选胶囊，但真机证明这个宿主不画 snippet
            // （见上面 .card 那段）。而 `requestChoice` 的选项标题是任意字符串 ——
            // 于是可以把 `DraftAudit` 捞出来的候选**直接做成选项**：
            //
            //     ⚠️ 小票上「總計」那行是 711.50
            //     金额改为 711.50（總計）      ← 点一下就改好，全程系统 UI
            //     分类改为 日用（你的规则）
            //     仍然保存 HKD 168.00          ← 有疑点时降到候选之后
            //     在 App 里改…
            //     取消
            //
            // 没有疑点时候选为空，「保存 …」自然还是第一个（Tier 0 的 2 次点击不变）。
            // 改完自动再问一轮，可以接着改下一格或直接保存。
            // 这样「AI 认错 → 一次点击改对」这个目标达成了，只是换了个载体。
            //
            // ⭐ 2026-08-11：**「构建选项」与「解读选择」收敛成同一份纯函数**
            //    （`ConfirmChoiceMenu`，见本文件末尾）。以前这里是「一串 if choice == …」，
            //    映射靠比标题、而且最后一条 if 之后还有一个无条件 fall-through 写着
            //    「用户取消，没有保存」—— 任何认不出来的返回值都会被伪装成一句假话。
            //    现在每一行自带 `ConfirmAction`，解读只有 `menu.action(for:)` 一个入口，
            //    认不出来时返回 nil、走它自己的收场文案。
            var rounds = 0
            let maxRounds = 4   // 防呆上限：真要改四格以上，跳 App 更快
            // 已经点过的、以及 `apply` 写不进去的候选：不再摆第二次。
            // ⚠️ 少了这个集合就有一条真死循环：`apply` 校验没过时 `touched` 不增长，
            //    于是同一格被反复重问，直到 `rounds > maxRounds` 把修正项全部抹掉 ——
            //    用户看到的正是「我点了好几次『改为 ×××』，最后它直接保存了、一处都没生效」。
            var excluded: Set<ConfirmAction> = []
            confirmLoop: while true {
                rounds += 1
                guard let s = DraftEditStore.shared.session(token) else {
                    LedgerDiagnostics.finish("会话已过期，没有保存")
                    throw LedgerIntentError.draftSessionExpired
                }

                let menu = ConfirmChoiceMenu.build(s, round: rounds, maxRounds: maxRounds,
                                                   extraAmountFixes: reverseFixes,
                                                   excluded: excluded)
                // ⭐ 这两条面包屑是这次取证的直接产物：以前只记「即将请求确认」和
                //    「确认框返回了」，**屏幕上摆了什么、用户点中哪一项一个字都没记**，
                //    于是只能靠 ShortcutsUI 的系统日志（只留 6 小时）反推。加了这两条，
                //    下一次同类问题一分钟结案。⚠️ 只记结构，不记金额/商户。
                LedgerDiagnostics.step("④\(rounds) 摆出 \(menu.fixRows.count) 个修正项"
                                       + (menu.offeredField.map { "（\($0.rawValue)）" } ?? "")
                                       + (menu.isDeadEnd ? "，金额死胡同" : ""))

                // 与上面那个死胡同出口、以及 `.card`/`.text` 两档的 do/catch 同一姿势：
                // 默认档原来是唯一没有收场行的一档，中断之后诊断停在「④ 即将请求确认」。
                let choice: IntentChoiceOption
                do {
                    choice = try await requestChoice(
                        between: menu.options,
                        dialog: Self.summaryDialog(
                            s.draft,
                            prefix: Self.dialogPrefix(s, roundsExhausted: menu.roundsExhausted,
                                                      amountNote: menu.amountNote))
                    )
                } catch {
                    LedgerDiagnostics.finish("确认列表被中断（\(type(of: error))）")
                    throw error
                }

                let action = menu.action(for: choice)
                LedgerDiagnostics.step("④\(rounds) 用户选了：\(ConfirmChoiceMenu.describe(action))")

                switch action {
                case .save:
                    break confirmLoop

                case .editInApp:
                    // ⚠️ 这句原来是 `finish("用户选了「在 App 里改」")`，记的是「用户点了什么」，
                    // 于是把一次**彻底失败的交接**渲染成一句成功收场（面包屑撒谎，
                    // 事后完全分不清是没送出去还是 App 没接住）。intent 这一侧
                    // 能诚实保证的只有「发出去了」，接没接到由 ⑥/⑦ 两条说。
                    LedgerDiagnostics.finish("交接已发出，等待 App 接手")
                    DraftEditStore.shared.markHandedOff(token)
                    // 交接槽（内存 + 落盘）在这里就写好：`opensIntent` 那一步有可能
                    // 跑在一个**全新的进程**里（后台进程随时会被回收），那时内存里什么都没有。
                    DraftHandoffRouter.shared.handOff(token: token, draft: s.handoffDraft)
                    // ⚠️ 原来这里是 `OpenURLIntent(URL(string: "paylog://draft?s=\(token)")!)`。
                    // 自订 scheme 被 LinkServices 硬拒（`launch is prohibited`），
                    // 换成自家 intent 接力，token 走 @Parameter 不再进 URL。
                    // ⭐ 2026-09-28 UI 简化第三轮：卡片换成空的（同取消 / 认不出来那两条收场）。
                    //   会话上面刚标成已交接，原来挂的 `ConfirmDraftSnippetIntent` 画出来的是
                    //   `HandedOffSnippetView`「请在 Smart Tally 确认」—— 与这句对话说的是同一件事。
                    //   留对话、不留卡片：`ProvidesDialog` 要一句话，语音也只念对话。
                    return .result(opensIntent: OpenDraftHandoffIntent(session: token),
                                   dialog: IntentDialog(LocalizedStringResource(stringLiteral:
                                       L("在 Smart Tally 里继续改这一笔。",
                                         "Continue editing this entry in Smart Tally."))),
                                   snippetIntent: EmptySnippetIntent())

                case .applyCandidate(let field, let value):
                    // ⚠️ `apply` 的返回值**不许丢**（以前丢了）：校验没过时它原样不动，
                    //    而旧代码照样无条件记一句「用户把 X 改成了候选值」—— 面包屑撒谎，
                    //    同一格还会被反复重问。摆过的一律进 `excluded`，成败都不再摆第二次。
                    excluded.insert(.applyCandidate(field: field, value: value))
                    if DraftEditStore.shared.apply(token, field: field, rawValue: value) {
                        LedgerDiagnostics.step("④\(rounds) 用户把\(field.labelZH)改成了候选值")
                    } else {
                        LedgerDiagnostics.step("④\(rounds) 那个候选写不进\(field.labelZH)（校验没过），已剔除")
                    }
                    continue   // 改完再问一轮：可以接着改，也可以直接保存

                case .cancel:
                    // 用户主动取消**不该**在快捷指令里丢一条红色横幅 —— 那看起来像出错了。
                    // （⚠️ `.cancel` 也可能由系统直接抛取消错误而不是回传选项，两种都不保存。）
                    LedgerDiagnostics.finish("用户取消，没有保存")
                    return .result(dialog: IntentDialog(LocalizedStringResource(stringLiteral:
                                       L("没有保存这一笔。", "Nothing was saved."))),
                                   snippetIntent: EmptySnippetIntent())

                case nil:
                    // ⛔ 这一支以前是 `.cancel` 的 fall-through，也就是说「映射丢了」会被
                    //    写成「用户取消，没有保存」——**把不知道伪装成斩钉截铁的假话**，
                    //    而诊断面板正是我们让用户去看的地方。两件事必须两条文案。
                    //    行为上仍然不保存（这是唯一安全的方向），但说的是实话。
                    LedgerDiagnostics.finish("确认列表返回了一个认不出来的选项，没有保存")
                    return .result(dialog: IntentDialog(LocalizedStringResource(stringLiteral:
                                       L("没认出你选的是哪一项，这一笔没有保存。在 Smart Tally 里手动记一笔。",
                                         "Couldn’t tell which option you picked — nothing was saved. Log it by hand in Smart Tally."))),
                                   snippetIntent: EmptySnippetIntent())
                }
            }

        case .text:
            // 今天的行为，逐字节保留：只能「是 / 否」，取消则抛错、不保存。
            do {
                try await requestConfirmation(
                    actionName: .add,
                    dialog: Self.summaryDialog(draft,
                                               prefix: Self.resultPrefix(readBy: landing.readBy),
                                               suffix: L("确认后保存这一笔。",
                                                         "Confirm to save this entry."))
                )
            } catch {
                LedgerDiagnostics.finish("确认框抛错，没有保存：\(error)")
                throw error
            }
        }

        // 5. 用户确认 → 保存。
        //
        // ⚠️ 以 store 里的会话为准，而不是卡片的返回值：Apple 自己也说函数返回后
        // 应当重新读属性、别信缓存的版本。卡片返回的那条 JSON 只是兜底。
        LedgerDiagnostics.step("⑤ 确认框返回了（用户点了确认）")

        guard let session = DraftEditStore.shared.session(token) else {
            LedgerDiagnostics.finish("会话已过期，没有保存")
            throw LedgerIntentError.draftSessionExpired
        }

        // 卡片上的「保存」已经落过库了 —— 这里再存一次就是两笔重复账。
        //
        // 顺序与对称方 `DraftEditIntents.swift:226`（`SaveDraftIntent.perform` 的
        // `guard s.saved == nil`）一致：「已经存过了」比「已交接」更精确，先判它。
        // ⚠️ 今天这一支恒为 false（宿主不渲染 snippet → 卡片上的保存按钮点不到 →
        // `SaveDraftIntent.perform` 在快捷指令里根本不会被调用 → `markSaved` 唯一可达的
        // 调用点就是本函数下面第 5 步末尾那一句），留着是为「哪天 Apple 修好 snippet /
        // 换成 Siri·Spotlight 宿主」买的保险。
        // ⛔ 不许 throw（红条 ≠ 已存过），也不许再调 `markSaved` / `saveAndFinish`。
        // 回执与下面真保存那一支同一句（`receiptText`）：卡片此刻画的是「已保存」那一版。
        if session.saved != nil {
            LedgerDiagnostics.finish("卡片上已经保存过，这里不重复保存")
            return .result(dialog: IntentDialog(LocalizedStringResource(stringLiteral:
                               Self.receiptText(wasDuplicate: false, suffix: nil))),
                           snippetIntent: ConfirmDraftSnippetIntent(session: token))
        }

        // 用户已经把这一笔交给 App 了 —— 这里再存一次就是两笔重复账。
        guard !session.handedOff else {
            LedgerDiagnostics.finish("已交接给 App，这里不重复保存")
            return .result(dialog: IntentDialog(LocalizedStringResource(stringLiteral:
                               L("这一笔在 Smart Tally 里等你确认。",
                                 "This entry is waiting for you in Smart Tally."))),
                           snippetIntent: ConfirmDraftSnippetIntent(session: token))
        }

        let outcome = try TransactionSharedLogic.saveAndFinish(
            draft: session.draft,
            rule: DraftEditStore.shared.ruleIntent(for: token),
            isAutoRecord: !session.isEdited,
            // 只有用户在卡片上真的挑过分类，才允许去改写幂等守卫返回的那笔既有记录。
            categoryIsExplicit: session.touched.contains(.category),
            source: ReceiptSource.ocr
        )
        LedgerDiagnostics.finish(outcome.wasDuplicate
                                 ? "命中 60 秒幂等守卫，用的是已存在的那一笔"
                                 : "已保存（用户改过 \(session.touched.count) 处）")

        // ⚠️ 在这里就把值取出来存进会话。`finalTx` 是 SwiftData 的 @Model，它依附的
        // ModelContext 是 saveAndFinish 里的局部变量，函数返回就没了；而卡片是**之后**
        // 才渲染的，那时再去读 `.merchant` 就是在访问一个上下文已消失的托管对象。
        DraftEditStore.shared.markSaved(token, summary: SavedSummary(outcome.transaction))
        // §0.8 ⑧遗留：撞幂等守卫时，真买了两次的用户也要有出路 —— 一句话指路即可，
        // 罕见分支不值得给主链路加一轮交互。
        //
        // ⭐ 2026-09-28 UI 简化第三轮：回执**不再逐格复述这一笔**（整段理由在 `receiptText`）。
        //   这里原来有一块「⚠️ 摘要必须用 `session.draft`，不是局部的 `draft`」的碑：用户在纠错循环里
        //   点过的候选只写进了会话，拿 AI 最初那份渲染就是「存对了、回给用户看的却是错的」。
        //   摘要撤了之后这件事由下面挂的成功卡片担着 —— 它画的是 `markSaved` 刚存进会话的
        //   `SavedSummary(outcome.transaction)`，也就是**落库之后**的真值，结构上不会是 AI 那一版。
        //   ⇒ 原来那三档前缀（「已保存:」/「已按你的修改保存:」/「这笔刚记过，没有重复记:」）收成两档：
        //   改没改过，卡片上印的都是存进去的值；幂等命中必须说出来（卡片那一侧分不出来）。
        // 洞察行（契约 §2-4）：只挂「真保存」分支的回执 suffix。幂等命中分支的指路句、
        // 交接 / 死胡同分支的文案一个字不动（轮 4：回执与诚实降级文案不许删改）；
        // 状态那一句 2026-09-28 按上面那段改过（已存过那一支与这里同一句）。
        // 与 App 内共用同一引擎、同一 createdAt 毫秒种子 —— 对同一笔账两侧判定永远一致。
        // 顺序（轮 7 契约 §1）：`milestoneFact ?? (rolls ? saveInsightFact : nil)` ——
        // 里程碑（恰好第 100/500/1000/5000/10000 笔）**绕过 1/3 闸门永远显示**（一辈子
        // 只有五次，被概率吃掉一次就回不来了；LIST 侧同款顺序，两侧对同一笔判定一致）；
        // 常规洞察闸门不变：2/3 的保存在 rolls 那一步就沉默，除 fetchCount 外零 fetch。
        // 字段值就地读取（同上面 SavedSummary 的理由：当场取值，不留到之后）。
        // ⚠️ 这里只动 dialog 文案层：perform 的签名 / @Parameter / 返回形态零变化
        //（scripts/check-appintents-metadata.py 钉着 outputFlags 契约）。
        let suffix: String?
        if outcome.wasDuplicate {
            suffix = L("如果你真的又买了一笔，请在 App 里手动记。",
                       "If you really made another purchase, log it manually in the app.")
        } else if let fact = manager.milestoneFact(afterSaving: outcome.transaction)
                    ?? (SaveInsight.rolls(seed: SaveInsight.seed(for: outcome.transaction.createdAt))
                        ? manager.saveInsightFact(for: outcome.transaction)
                        : nil) {
            // money-blur: 豁免（Siri/快捷指令回执，同 `LogSentenceIntent` 那条）。
            suffix = SaveInsight.text(fact, txDate: outcome.transaction.date,
                                      lang: AppLanguage.current, now: Date(), calendar: .current)
        } else {
            suffix = nil
        }
        return .result(dialog: IntentDialog(LocalizedStringResource(stringLiteral:
                           Self.receiptText(wasDuplicate: outcome.wasDuplicate, suffix: suffix))),
                       snippetIntent: ConfirmDraftSnippetIntent(session: token))
    }

    /// 这一格此刻**真能摆出来**的候选（当前值不算 —— 点它等于没改）。
    ///
    /// ⚠️ 这是「有没有候选」的唯一口径，出题闸门和出题循环必须共用它。
    /// `DraftAudit.amountCandidates` 无条件把当前值放在第 1 位（`DraftAudit.swift` 里
    /// 「当前值永远在第一位」那段），所以 `candidates(.amount)` **永远非空** ——
    /// 闸门必须比值，不能比空，否则金额那格永远「有候选」、而它的权重又是全场最高（1.00），
    /// 于是别的格子永远轮不到出题（真实形态：上标还原 + 全页只有一个金额 mention 时，
    /// 分类的一键修正被饿死，第一轮就一个可点的修正项都没有）。
    ///
    /// - Parameter extraAmountFixes: `DraftAudit` 看不到的金额候选（见 `ConfirmChoiceMenu.build`）。
    /// - Parameter excluded: 点过的 / `apply` 写不进去的候选，不再摆第二次。
    static func offerableCandidates(_ field: DraftField,
                                    in s: DraftEditStore.Session,
                                    extraAmountFixes: [DraftCandidate] = [],
                                    excluded: Set<ConfirmAction> = []) -> [DraftCandidate] {
        let current = currentValue(of: field, in: s.draft)
        let pool = s.audit.candidates(field) + (field == .amount ? extraAmountFixes : [])
        var seen = Set<String>()
        return pool.filter { c in
            guard c.value != current else { return false }
            guard !excluded.contains(.applyCandidate(field: field, value: c.value)) else { return false }
            return seen.insert(c.value).inserted
        }
    }

    /// 这一轮该把哪一格的候选摆出来。
    ///
    /// 优先给**还没被改过**的可疑格 —— 用户刚改完的那格就别再纠缠了，
    /// 否则会在同一格上来回打转、永远走不到「保存」。
    ///
    /// ⚠️ 两个新参数都有默认值，**不传时行为逐字节等于引入它们之前**（既有单测据此断言）。
    static func fieldToOffer(_ s: DraftEditStore.Session,
                             extraAmountFixes: [DraftCandidate] = [],
                             excluded: Set<ConfirmAction> = []) -> DraftField? {
        let flagged = DraftField.allCases.filter {
            s.audit.isFlagged($0) && !s.touched.contains($0)
                && !offerableCandidates($0, in: s,
                                        extraAmountFixes: extraAmountFixes,
                                        excluded: excluded).isEmpty
        }
        return flagged.max { DraftAudit.fieldWeight($0) < DraftAudit.fieldWeight($1) }
    }

    /// 上标便士还原档的**反向候选**：「不，它真的是 £1606」。
    ///
    /// 为什么非有不可（这是本轮修的**根因**）：`normalizeSuperscriptPrices` 把 `£1606`
    /// 还原成 16.06 是一次**推断**，方向猜反就是 100 倍的错（§0 坑⑧）。而整页只有这一个
    /// 价格时，`DraftAudit.amountCandidates` 按 `formatAmount` 去重之后候选表里只剩
    /// 「当前值」一条 → `amountStuck` → 屏幕上出现一句「便士是我还原出来的，看一眼」，
    /// 配着唯一可点的动作「仍然保存 GBP 16.06」。**警告与可选动作互相矛盾，用户只能点保存。**
    /// 这个函数就是那条唯一的出路。
    ///
    /// ⚠️ 判据是**接地**，不是算术。只有原始（还原**之前**的）OCR 文本里真的印着
    /// `£<digits>` 这个形态 —— 也就是 `normalizeSuperscriptPrices` 整数位还原分支
    /// 当初匹配到的那一串 —— 才给这个候选。两条后果：
    ///   · ° 分支（`€50°0` → 50.00）不会被塞一个凭空的 5000：原文里没有 `€5000`，
    ///     而且 ° 夹在货币符号和数字之间本身就是上标铁证，不需要反悔入口；
    ///   · 整页有显式小数时根本不会走整数位还原，自然也接不到地。
    ///
    /// ⚠️ 刻意**不**塞进 `DraftAudit.audit(auxiliaryMentions:)`：那会改动金额候选的
    /// 排序池，而排序池是 §0.12 金额评测台四套语料量出来的。这里是确认列表上多一行
    /// 「可以点」，不参与任何 Top-N 排名 —— 评测台一个数都不动。
    ///
    /// - Parameter rawOCRText: **还原之前**的 OCR 原文（`ReceiptOCR` 直接返回的那份）。
    static func unrestoredPenceCandidates(amount: Double,
                                          rawOCRText: String) -> [DraftCandidate] {
        let scaled = (amount * 100).rounded()
        guard scaled > 0, scaled < 1e12, abs(amount * 100 - scaled) < 0.001 else { return [] }
        let digits = String(Int(scaled))
        // 与 `normalizeSuperscriptPrices` 整数位还原分支同一道闸门：纯数字 3~7 位。
        guard (3...7).contains(digits.count) else { return [] }
        // 与它同一个形态：货币符号 + 可选空格 + 那串数字，后面不许再跟数字。
        // （头部由「符号紧邻」保证：`£11606` 里的 1606 前面是 1，匹配不上。）
        let pattern = "([£$€])\\s?" + digits + "(?![0-9])"
        guard let hit = rawOCRText.icuRange(of: pattern, options: .regularExpression) else { return [] }
        let symbol = String(rawOCRText[hit.lowerBound])
        let value = DraftAudit.formatAmount(scaled)
        return [DraftCandidate(value: value, display: value,
                               evidenceZH: "原文是 \(symbol)\(digits)，没有便士",
                               evidenceEN: "the text reads \(symbol)\(digits) — no pence")]
    }

    /// 草稿里某一格此刻的值，格式和候选的 `value` 对齐（用来把「当前值」从候选里剔掉）。
    private static func currentValue(of field: DraftField, in draft: TransactionDraft) -> String {
        switch field {
        case .amount:   return DraftAudit.formatAmount(draft.amount)
        case .currency: return draft.currency
        case .merchant: return draft.merchant
        case .category: return draft.categoryName
        case .date:     return ConfirmDraftSnippetIntent.dateKey(draft.date)
        }
    }

    /// 「保存」那颗按钮长什么样：标题 + 要不要涂红。抽成纯函数是为了能被单测钉住
    /// （`perform()` 里这段测不到），顺便让「涂红」和「把『在 App 里改』顶到前面」
    /// 共用同一个判据、不会各自漂移。
    ///
    /// - Parameter stuck: 金额可疑且一个能点的候选都没有时，那条疑点；否则 nil。
    /// - Parameter hasOffer: 这一轮还摆得出别的修正项吗（决定「仍然保存」还是「保存」）。
    /// - Parameter lang: 与 `L()` 同一个签名形状 —— intent 里省略即可（跟随 App 语言），
    ///   单测显式传值才能两种语言都钉住（测试机的系统语言不该决定断言过不过）。
    ///
    /// ⭐ **2026-08-17：括号里那句金额警告从这颗按钮上搬到了对话正文**（`dialogPrefix`
    /// 的 `amountNote`）。原因是实测：快捷指令把每一行选项画成一颗**通栏单行 pill**，
    /// 里面能放约 347pt 的字（见 `ConfirmChoiceMenu.optionWidthBudget` 的碑文），而带括号的
    /// 那两句在六种语言里的实宽是 **344.9–685.3pt** —— 六种里有五种半根本放不下，
    /// 而系统是**中间截断**：括号连同金额一起被吃掉，屏幕上剩「Guardar EUR 62.4…la página)」。
    /// ⛔ 所以「只缩短、不搬走」这条老纪律**已经证伪**：把它缩到放得下，等于缩到没有信息。
    ///
    /// ⚠️ 但它当初立下的理由**照旧成立、并且现在被更好地满足了**：修完出题闸门之后，
    /// 对话首行很可能在说**别的**格子（比如分类），甚至在说「AI 整条失败」那句 ——
    /// 那时金额警告必须有落脚点。它现在的落脚点是对话正文里自己的一行：正文**会折行**，
    /// 所以那句话是完整的，而不是被挤成一个塞不下的括号。
    ///
    /// ⚠️ 涂红只留给「这个数在页面上根本找不到」那一档。HIG 里 destructive 是给不可逆 /
    /// 破坏性动作的，而这里存的是一笔**随时能在 App 里改或删**的账；对一个多半正确的还原
    /// 金额涂红、还把「在 App 里改」顶到保存前面，等于在劝阻正确操作。
    ///
    /// ⚠️ 剩下的一个已知边界（实测，故意不修）：金额到了 12 位（`1,234,567.89` 这一档）时，
    /// fr/es/pt 的「仍然保存 …」本身就有 353–374pt，仍会被系统截一刀。⛔ 不许拿截断金额来修 ——
    /// 宪章⑨「数据不说谎」压过版式；而 `save()` 的红线是单笔 < 1e12，日常量级（≤8 位）实测
    /// 234.7–312.5pt，全部放得下。
    static func saveAppearance(amountText: String,
                               stuck: FieldSuspicion?,
                               hasOffer: Bool,
                               lang: String = AppLanguage.current) -> (title: String, destructive: Bool) {
        // 有警告（stuck）或还摆得出别的修正项 → 「仍然保存」；一格疑点都没有才是「保存」。
        // ⚠️ `stuck != nil` 这一半是搬走括号时补的：从前那两档自带「仍然」二字，
        //    只看 hasOffer 会让「金额亮着灯、又摆不出候选」那一屏退回一句轻飘飘的「保存」。
        let title = (hasOffer || stuck != nil)
            ? L("仍然保存 \(amountText)", "Save \(amountText) anyway", lang)
            : L("保存 \(amountText)", "Save \(amountText)", lang)
        return (title, stuck?.kind == .amountNotGrounded)
    }

    /// 对话首行此刻在说**哪一格** —— `suspicionLine` 与「金额那句要不要自己出现在正文里」
    /// 共用的**唯一**口径。
    ///
    /// ⚠️ 抽出来是有的放矢：这段判据（先问出题闸门、再退到加权最可疑的那一格）如果被抄成
    /// 两份，那句金额警告就会在某些形态上说两遍、在另一些形态上一遍都不说 ——
    /// 正是本仓反复现形的「一个判据两个副本」。
    static func spokenSuspicionField(_ s: DraftEditStore.Session) -> DraftField? {
        // ⚠️ 首选「这一轮在问哪一格」，但**不能只看它**：`fieldToOffer` 现在要求那一格
        // 真有能点的候选，于是「金额可疑却无候选可点」时它是 nil —— 若就此退成
        // 「识别结果:」，唯一的那句警告会从对话里整个消失（实测过：上标还原 + 单金额 +
        // 规则与 AI 一致时首行从「金额是还原出来的」退化成「识别结果:」）。
        // 摆不出候选不代表不用警告，所以退而求其次：按加权最可疑的那一格说话，
        // 判据与 `DraftAudit` 落 focus 的那句一致（score × fieldWeight）。
        //
        // ⚠️ 兜底这一支**必须和 `fieldToOffer` 一样过滤 touched**。`audit` 是开会话时
        // 一次算好的 `let`，`DraftEditStore.apply` 只改 `draft`、`suspicions` 永不重算 ——
        // 少了这条过滤，用户按候选把金额改成 711.50 之后，摘要里明明写着 HKD 711.50，
        // 首行还在说「小票上「總計」那行是 711.50」：一句自相矛盾的警告，配着一个
        // 已经一个修正项都摆不出来的对话。「无候选可点」那一档不受影响 —— 它的 touched
        // 本来就是空的（实测：加不加过滤，那一档的这句话逐字相同）。
        fieldToOffer(s) ?? s.audit.suspicions
            .filter { $0.score >= DraftAudit.flagThreshold && !s.touched.contains($0.field) }
            .max { $0.score * DraftAudit.fieldWeight($0.field)
                 < $1.score * DraftAudit.fieldWeight($1.field) }?.field
    }

    /// 对话首行整块：那句「为什么建议你看一眼」＋（金额另有话说时）它自己那一行
    /// ＋（用尽追问次数时）一句交代。
    ///
    /// - Parameter amountNote: 金额亮着灯、而上面那句说的是**别的**格子时，金额那条疑点。
    ///   由 `ConfirmChoiceMenu.build` 判定并传进来（判据与保存按钮的 `stuck` 同源）。
    ///   ⭐ 它就是从前挂在保存按钮括号里的那句话 —— 搬进正文的理由见 `saveAppearance`。
    ///
    /// ⚠️ `maxRounds` 撞顶之后修正项会**无声消失** —— 用户只会觉得「怎么突然不给我改了」。
    /// 一句话的成本，换掉一次「它坏了吗」的困惑。
    static func dialogPrefix(_ s: DraftEditStore.Session,
                             roundsExhausted: Bool,
                             amountNote: FieldSuspicion? = nil,
                             lang: String = AppLanguage.current) -> String? {
        var lines: [String] = []
        if let base = reasonLine(s, lang: lang) { lines.append(base) }
        // 与 `suspicionLine` 同一个前缀（那颗 ⚠️ 是「这句是警告」的唯一视觉标记）。
        if let amountNote { lines.append("⚠️ " + amountNote.reason(lang)) }
        if roundsExhausted {
            lines.append(L("已经改过几轮了 —— 剩下的请在 App 里改。",
                           "That’s a few rounds already — make any further changes in the app.", lang))
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// 摘要上面那句「为什么建议你看一眼」。没有疑点时不啰嗦。
    private static func reasonLine(_ s: DraftEditStore.Session,
                                   lang: String = AppLanguage.current) -> String? {
        // ⛔ AI 整条失败这一支**不看 touched**，必须一直显示：草稿整份都是启发式凑的，
        // 用户改好其中一格并不会让「AI 没跑成」这件事失效。
        if let failure = s.aiFailure {
            return failure.localizedMessage
        }
        // ⚠️ `lang` 必须一路传下去。漏传这一次时单测当场抓到：显式要中文，
        // 回来的是测试机系统语言（英文）那一句 —— 而「测试机的系统语言不该决定断言过不过」
        // 正是这几个函数当初带上 `lang` 参数的全部理由。
        return suspicionLine(s, lang: lang)
    }

    /// 确认框第一行 / `.card` `.text` 两档的前缀（没有疑点时说的那一句）：手机模型读的 = 「识别结果:」（今天的字）；
    /// 掌柜 AI 读成功 = 「掌柜 AI 读的:」（所有者 2026-12-06 22:01 UTC 题 492 = A，RULINGS 第 196 条；冒号跟「识别结果:」同一种半角冒号，方案 §5.0 末句）。
    /// 本机草稿（`.heuristic`）那条路第一行印的是 `aiFailure` 那句原因，走不到这里；真走到了按今天的字。
    static func resultPrefix(readBy: DraftReader,
                             lang: String = AppLanguage.current) -> String {
        readBy == .keeperAI
            ? L("掌柜 AI 读的:", "Read by Keeper AI:", lang)
            : L("识别结果:", "Scanned result:", lang)
    }

    /// 疑点那一句（`reasonLine` 里 AI 整条失败之后的那一段）。
    ///
    /// 抽成 static 只为能被单测钉住 —— `perform()` 里那段测不到，`fieldToOffer` 是同一个先例。
    /// - Parameter lang: 与 `saveAppearance` 同一个理由：单测显式传值才能两种语言都钉住，
    ///   测试机的系统语言不该决定断言过不过。intent 里省略即可（跟随 App 语言）。
    static func suspicionLine(_ s: DraftEditStore.Session,
                              lang: String = AppLanguage.current) -> String {
        // 「说哪一格」的判据住在 `spokenSuspicionField`（唯一一份，理由见那里）。
        guard let field = spokenSuspicionField(s), let reason = s.audit.suspicion(field) else {
            return resultPrefix(readBy: s.readBy, lang: lang)
        }
        // `DraftAudit` 早就备好了 21 对 reasonZH/reasonEN —— 在这之前唯一的消费者是那两个
        // 画不出来的卡片档文件，也就是说双语文案一直是死代码。这里把它接上。
        return "⚠️ " + reason.reason(lang)
    }

    /// 规则表的哨兵值 "Uncategorized" 等于「没有规则」——
    /// `matchingRule` 命中的规则若存的是哨兵值（历史数据），也一并按「没有规则」处理。
    private static func nonDefaultRule(_ suggestion: String) -> String? {
        suggestion == "Uncategorized" ? nil : suggestion
    }

    /// 确认前的分类默认值（2.6 那一步）：商家规则指向的店。⭐ 规则指向一家**已经关掉的店**时当没命中（`openShopRule(for:)`，下一版 · POST-1.0 7.9），
    /// 哨兵值按「没有规则」。抽成函数只为单测能直接钉（`ClosedShopRuleTests`）；调用点只有 `land` 里那一处（原来在 `perform` 里，2026-12-10 连同整段落点抽进 `land`）。
    /// 模型挑的店是一家关着的 ⇒ 退回「没分类」的哨兵（`Uncategorized`）；开着的、解析不到店的（1.0 留下的自由分类名）、本来就是哨兵的原样。
    /// 抽成函数只为单测能直接钉（`ClosedShopRuleTests`）；调用点只有 `land` 里那一处。
    static func categoryUnlessClosedShop(_ name: String, manager: TransactionManager) -> String {
        guard name != "Uncategorized", manager.namesClosedShop(name) else { return name }
        return "Uncategorized"
    }

    static func ruleDefaultCategory(for merchant: String, manager: TransactionManager) -> String? {
        manager.openShopRule(for: merchant).flatMap { nonDefaultRule($0.category) }
    }

    /// **确认那一步**的摘要：列表档 `requestChoice`、纯文字档与卡片档 `requestConfirmation`
    /// 的对话都是它（卡片档那张卡在快捷指令里画不出来，确认框上看得见的只有这份）。
    /// ⚠️ 2026-09-28 起**收场回执不用它**（`receiptText`）：存完之后下面挂着成功卡片，
    ///   这四行再印一遍就是逐格重复。确认那一步没有卡片可看，四行一行都不能少。
    private static func summaryDialog(_ draft: TransactionDraft,
                                      prefix: String? = nil,
                                      suffix: String? = nil) -> IntentDialog {
        IntentDialog(LocalizedStringResource(stringLiteral: summaryText(draft, prefix: prefix, suffix: suffix)))
    }

    /// `summaryDialog` 的正文（2026-10-13 从它身上抽出来：`IntentDialog` 读不回字，
    /// 单测要读的是这一份 —— `SmartLedgerSummaryTextTests`）。`lang` 只为单测可注入，
    /// 生产调用点一律吃默认值（= 改前的 `AppLanguage.current`）。
    ///
    /// ⭐ 四行与 `LogWalletTransactionIntent.receiptBody` **逐字相同**（同一组标量喂进去，
    ///   六种语言、空商户与分类哨兵都算在内）—— 那边碑上的「两处一起改」从此有了读者，
    ///   就是 `SmartLedgerSummaryTextTests.matchesTheWalletReceiptBody` 那条对拍。
    // money-blur: 确认摘要只造串；确认金额必须明示，由用户核对后保存。
    static func summaryText(_ draft: TransactionDraft,
                            prefix: String? = nil,
                            suffix: String? = nil,
                            lang: String = AppLanguage.current,
                            using money: (Double, String) -> String = { MoneyFormatter.string($0, code: $1) }) -> String {
        var lines: [String] = []
        if let prefix { lines.append(prefix) }
        // ⚠️ 日期要显式给 locale：裸 `.formatted()` 吃的是 `Locale.autoupdatingCurrent`
        // （**设备**语言），与 App 的语言开关无关 —— 切成中文，这一行还是英文。
        // intent 里没有视图环境，用 `appLocale(lang)`（`lang` 缺省就是 AppLanguage.current）。
        // 显示层兜底：空商户 → 「未知商户」（与 `LogWalletTransactionIntent.receiptBody`、列表 / 详情
        // 同一句），草稿里存的仍是空串。AI 没认出商户时 schema 给的是 "none"，`parseAIMerchant`
        // 把它折成空串 —— 原来这一行就印成一个光秃秃的「🏠 」（2026-09-29 补）。
        let shownMerchant = draft.merchant.isEmpty ? L("未知商户", "Unknown merchant", lang) : draft.merchant
        // ⭐ 2026-10-13（F-10）：分类走 `CategoryChip.displayName`。改前这一行原样印
        //   `draft.categoryName` —— 没有 AI、也没有规则命中时那是存储哨兵 "Uncategorized"
        //   （`DraftAudit.heuristicDraft`），zh / fr / de / es / pt 界面下确认框里于是冒出一个英文词，
        //   而表单、卡片、钱包回执早就走显示名。英文界面印的仍是 "Uncategorized"（显示名的英文侧就是它）。
        //   ⛔ 只管显示：草稿里存的、交给 `TransactionSharedLogic.saveAndFinish` 的照旧是哨兵本身。
        lines.append("""
        🏠 \(shownMerchant)
        💰 \(money(draft.amount, draft.currency))
        🏷️ \(ShopNaming.displayName(canonical: draft.categoryName, lang: lang))
        📅 \(draft.date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted)
                                      .locale(appLocale(lang))))
        """)
        if let suffix { lines.append("\n" + suffix) }
        return lines.joined(separator: "\n")
    }

    /// 存完之后那句对话（真保存 / 撞幂等守卫 / 卡片上已经存过，三条收场共用）。
    ///
    /// ⭐ 2026-09-28 UI 简化第三轮：**⛔ 不再逐格复述这一笔。** 这几条收场都挂着
    ///   `ConfirmDraftSnippetIntent`，此刻它画的是成功卡片（`SuccessSnippetView`，`.list` 档
    ///   真机实渲过）：金额 / 商户 / 分类都在卡上，印的还是落库之后的真值。原来这里是
    ///   「已保存:」+ 🏠💰🏷️📅 四行摘要，与卡片逐格重复。⇒ 对话只说卡片上没有的：
    ///   · **一句状态**（`ProvidesDialog` 要一句话，语音也只念它）。撞幂等守卫时必须是
    ///     「没有重复记」：卡片那一侧照样印「已保存」，分不出这一笔是不是刚写进去的。
    ///   · **洞察 / 幂等指路那一行**（`suffix`），卡片上没有。
    /// ⚠️ 📅 日期也不在卡片上，这里同样不再印：确认那一步刚把它印过（`summaryDialog`）。
    private static func receiptText(wasDuplicate: Bool,
                                    suffix: String?,
                                    lang: String = AppLanguage.current) -> String {
        let status = wasDuplicate
            ? L("这笔刚记过，没有重复记。", "Already logged a moment ago — not logged twice.", lang)
            : L("已保存", "Saved", lang)
        guard let suffix else { return status }
        return status + "\n" + suffix
    }
}

// MARK: - 落点：拿到结果 → 日期接地 → 收拾商家 / 卡名 → 币种议会 → 规则 → 审计 → 反向候选

/// `SmartLedgerImageIntent.land` 的结果：确认前的那份草稿、审计、反向候选，和「谁读的」。
struct ScreenshotLanding {
    var draft: TransactionDraft
    var audit: DraftAudit
    /// 3.5 那一步的反向候选（上标便士还原档的「不，它真的是 £1606」）。
    var reverseFixes: [DraftCandidate]
    /// 谁都没读成时的原因（= 确认框第一行印的那一句）；读成了 = nil。
    var aiFailure: LedgerIntentError?
    var readBy: DraftReader
}

extension SmartLedgerImageIntent {

    /// `perform()` 第 2 步之后的那一段，原样抽出来（2026-12-10；`perform()` 和跑题入口都调它，手机模型那条路的语句一个字节没动，
    /// 只把 `HomeCurrency.current` 换成了参数 `homeCurrency` —— `perform` 照旧传 `HomeCurrency.current`）：
    /// 日期接地 → 收拾商家 / 卡名 → 币种议会（2.5）→ 规则压过 AI 的分类（2.6）→ 审计（3）→ 上标便士的反向候选（3.5）。
    ///
    /// - Parameters:
    ///   - aiResult: 非 nil ⇒ 当 AI 的答案往下走（`readBy` 是 `.onDevice` = 手机模型的，或 `.keeperAI` = 掌柜 AI 的，装成同一种结果）；
    ///     nil ⇒ 走本机启发式草稿，这时 `aiFailure` 必须非 nil（是哪一种就印哪一句；真传了 nil 也不崩，按「原因不明」当 `modelUnavailable` 记）。
    ///   - aiFailure: `aiResult` 为 nil 时的失败原因。`aiResult` 非 nil 时被忽略（结果里一律是 nil）。
    ///   - readBy: 见上。`aiResult` 为 nil 时被忽略（结果里一律是 `.heuristic`）。
    ///   - text: 还原上标便士之后、发给读者的那份文字（掌柜 AI 读的那一路在落点里再折一次全角，见函数开头）；`rawText`：还原之前的（3.5 要用）。
    ///   - glyphVote: `ReceiptOCR` 的字形票（没有 = nil）。
    ///   - manager: 账本入口（跑题入口传空账本的）。
    ///   - homeCurrency: 主币种（`perform` 传 `HomeCurrency.current`；跑题入口按题里的 `home_currency` 传）。
    @MainActor
    static func land(aiResult: AITransactionResult?,
                     aiFailure: LedgerIntentError?,
                     readBy: DraftReader,
                     text: String,
                     rawText: String,
                     superscriptRestored: Bool,
                     glyphVote: String?,
                     manager: TransactionManager,
                     homeCurrency: String) async -> ScreenshotLanding {
        // 掌柜 AI 读的那一路：发出去的字在抹之前做过全角转半角（`ScreenshotTextScrubber.foldFullWidth`），模型挑的金额 / 日期是照折过的字挑的；
        // 落点要拿同一份字核（日期接地、币种议会、审计都用它），否则原文里的 `１２８０` 解析不了 ⇒ 亮「在原文里找不到」、`２０２６－１２－１０` 接不了地 ⇒ 日期退成今天。
        // 只在「有结果、而且是掌柜 AI 读的」时折；手机模型那一路、本机草稿那一路一个字节不变。`rawText`（上标便士那一步）不动。
        let text = (aiResult != nil && readBy == .keeperAI) ? ScreenshotTextScrubber.foldFullWidth(text) : text
        var draft: TransactionDraft
        var aiDateRaw: String?
        let failure: LedgerIntentError?
        let landedBy: DraftReader

        if let aiResult {
            // 手机模型读的：「③ AI 提取成功」；掌柜 AI 读的：「③ 掌柜 AI 读成功」（只记结构）。从这一行起两条路走同一段代码。
            LedgerDiagnostics.step(readBy == .keeperAI ? "③ 掌柜 AI 读成功" : "③ AI 提取成功")
            aiDateRaw = aiResult.date
            failure = nil
            landedBy = readBy

            // 日期接地校验：AI 报的日期必须**原文里真的有**。
            //
            // 实测：Apple Pay 那种只有金额和卡号的付款页上，模型会凭空造一个日期
            // （造出了 2024-04-01）。日期错了不像金额那么显眼，却会把这一笔排进错误的月份、
            // 让月度合计和分析页一起算错，事后极难发现。造出来的一律丢掉，退回「今天」。
            let groundedDate: Date? = DraftAudit.isDateGrounded(aiResult.date, in: text)
                ? TransactionDraft.parseAIDate(aiResult.date)
                : nil
            if groundedDate == nil && aiResult.date.lowercased() != "none" {
                LedgerDiagnostics.step("③c AI 编了个原文里没有的日期，已丢弃")
                aiDateRaw = "none"
            }

            // ⚠️ merchant 必须过 `parseAIMerchant`：schema 的 "none" 哨兵留成字面串的话，
            // 下面第 2.5 步的 `merchantCurrencyHistory(for:)` 会拿它当一个**真商户名**去查 ——
            // 所有没认出商户的小票共用一个币种历史桶，理由与实测写在那个函数上。
            draft = TransactionDraft(
                amount: aiResult.amount,
                currency: aiResult.currency,
                merchant: TransactionDraft.parseAIMerchant(aiResult.merchant),
                categoryName: aiResult.category,
                date: groundedDate ?? Date(),
                cardName: TransactionDraft.parseAICardName(aiResult.cardName)
            )
        } else {
            let error = aiFailure ?? LedgerIntentError.modelUnavailable(LedgerIntentError.AIFailureReason.unknown.text)
            LedgerDiagnostics.step("③ AI 失败（\(error)），降级到启发式草稿")
            failure = error
            landedBy = .heuristic
            // ⚠️ 必须传 fallbackCurrency：不传就吃函数签名里的默认值 "GBP"，而它是有效
            // ISO 码，会被下面 decideCurrency 分支③（无符号线索时照单全收）直接放行 ——
            // 本币不是 GBP 的用户在「AI 失败 + 无符号样本」上会被静默记成英镑。
            draft = DraftAudit.heuristicDraft(ocrText: text, fallbackCurrency: homeCurrency)
        }

        // 2.5 币种：**不听 AI 的**，只要原文里的符号线索唯一，那就是答案。
        //
        // 真实翻车样本：Amazon.co.uk 购物车页上印着 `£`，符号识别也正确判出 GBP，
        // 但 AI 说 EUR —— 一笔英镑消费被记成欧元。用户的两条观察都成立且很强：
        // 「一张截图里不可能出现两种币种」+「日常消费绝大多数是本币」。
        let home = homeCurrency
        let recentCurrencies = manager.recentCurrencies()
        // §0.10 一期：DataDetector 第二证据通道。检测必须在这里（async 上下文）跑，
        // DraftAudit 保持纯同步 —— 票以参数传进 decideCurrency / audit。
        // `[]`（零匹配）也要如实传下去：它是「符号被读成字母」疑点的必要条件。
        let appleVotes = await DraftAudit.appleCurrencyVotes(in: text)
        LedgerDiagnostics.step("③a DataDetector 币种票：\(appleVotes.isEmpty ? "无" : appleVotes.joined(separator: ","))")
        // §0.10 二期：商户币种记忆（账本实时派生：三级归一化匹配 + 多数决 + 并列取最近）。
        // 议会里的 off-image 票 —— 权重 1.0 但永不单独翻案。采集必须在这里（有 manager），
        // DraftAudit 只认参数。
        let merchantHistory = DraftAudit.isUnusableMerchant(draft.merchant)
            ? nil : manager.merchantCurrencyHistory(for: draft.merchant)
        if let history = merchantHistory {
            LedgerDiagnostics.step("③a 商户币种历史：\(history.code) ×\(history.count)")
        }
        // AI 的原值在改写前留档：audit 的零噪音红线（议会结论==兜底值时不亮疑点）要用它。
        let aiCurrency = draft.currency
        let decided = DraftAudit.decideCurrency(ocrText: text,
                                                aiCurrency: draft.currency,
                                                homeCurrency: home,
                                                appleVotes: appleVotes,
                                                historyCurrency: merchantHistory?.code,
                                                glyphVote: glyphVote)
        if decided.code != draft.currency {
            if landedBy == .keeperAI {
                // 掌柜 AI 的币种是模型自由写的一格（≤ 8 个字、不含空白，但可能是截图里没抹掉的短号码、店名片段、卡尾号）；
                // 面包屑进 UserDefaults（跟着设备备份走、「拷贝诊断详情」会带上）和系统日志（`privacy: .public`），所以这一路只记「被改了」，不记模型的原值。
                // `decided.code` 是议会定的码，可以留。手机模型那一路（下面 else）的语句一个字节没动。
                LedgerDiagnostics.step("③b 币种由原文线索定为 \(decided.code)（掌柜 AI 给的币种与此不同，原值不记）")
            } else {
                LedgerDiagnostics.step("③b 币种由原文线索定为 \(decided.code)（AI 说的是 \(draft.currency)）")
            }
            draft.currency = decided.code
        }

        // 2.6 规则优先于 AI（§0.8 ⑤，方向对调）。
        //
        // 以前用户自建的规则只在 AI 说 Uncategorized 时才被查（TransactionManager.save
        // 里的 `finalCategory == nil || == "Uncategorized"`），AI 给出具体分类时规则完全
        // 不生效：错的规则永不自愈，还每次都弹「与规则不一致」的警告。
        // 现在对调：命中规则就用规则值当**确认前的默认草稿值**，AI 的答案降级为确认框里的
        // 一个候选（「分类改为 Y（AI 建议）」，采集在 DraftAudit.categoryCandidates）。
        // 用户点那个候选 = touched.category = ruleIntent 判 .upsert = 错规则被当场覆盖 ——
        // 这正是错规则唯一的自愈通路。
        //
        // ⚠️ 铁律：这里只换「确认前的默认值」。已入库记录的改写守卫
        // （saveAndFinish 的 categoryIsExplicit）一个字没动 ——
        // AI 和规则都**不许**自动改写一笔已经存在的账。
        // 模型（手机上的，或掌柜 AI）挑的店是一家关着的 ⇒ 当没挑（给手机模型的名单是 `getAllCategoryNames()`，关着的店也在里面）。
        draft.categoryName = Self.categoryUnlessClosedShop(draft.categoryName, manager: manager)
        let aiCategory = draft.categoryName
        // 规则指向一家已经关掉的店 ⇒ 当这条规则没命中（下一版 · POST-1.0 7.9）：确认框不预填那家关着的店，AI 的分类照旧是默认值。
        let ruleCategory = Self.ruleDefaultCategory(for: draft.merchant, manager: manager)
        if let rule = ruleCategory, rule != draft.categoryName {
            LedgerDiagnostics.step("③d 分类默认值取自你的规则（AI 的建议降级为候选）")
            draft.categoryName = rule
        }

        // 3. 审计：哪一格可疑、每一格有哪些候选。**全部从 OCR 原文捞，不再问一次 AI。**
        let audit = DraftAudit.audit(
            draft: draft,
            ocrText: text,
            knownCategories: manager.getAllCategoryNames(),
            ruleSuggestion: ruleCategory,
            // AI 失败时草稿来自启发式：`aiCategory` 装的是出厂哨兵 Uncategorized，不是 AI 的答案。
            aiCategory: failure == nil ? aiCategory : nil,
            aiDateRaw: aiDateRaw,
            aiFailed: failure != nil,
            superscriptRestored: superscriptRestored,
            homeCurrency: home,
            recentCurrencies: recentCurrencies,
            appleCurrencyVotes: appleVotes,
            aiCurrency: aiCurrency,
            historyCurrency: merchantHistory?.code,
            glyphVote: glyphVote
        )

        // 3.5 上标便士还原档的**反向候选**（「不，它真的是 £1606」）。
        //
        // 只有这里知道**还原之前**那串数字 —— `audit` 拿到的是还原后的 `text`。
        // 不给这个候选，整页只有一个价格时确认列表就是个死胡同：一句
        // 「便士是我还原出来的，看一眼」配着唯一可点的「仍然保存」。见函数注释。
        let reverseFixes = superscriptRestored
            ? Self.unrestoredPenceCandidates(amount: draft.amount, rawOCRText: rawText)
            : []
        if !reverseFixes.isEmpty {
            LedgerDiagnostics.step("③e 上标还原档备了一个反向候选（原文那串整数）")
        }

        return ScreenshotLanding(draft: draft, audit: audit, reverseFixes: reverseFixes,
                                 aiFailure: failure, readBy: landedBy)
    }
}

// MARK: - 确认列表：一行 = 一个选项 + 它的动作

/// 确认列表上一行的**语义身份**。
///
/// ⚠️ 这个枚举存在的理由：`IntentChoiceOption` 的全部身份就是 `(title, style)`
/// （已核实本机 SDK：`AppIntents.swiftinterface:4546-4569`，没有 id / index / tag），
/// 于是「用户点了哪一行」回来时只能靠比较。以前那段判定链是**散在 `perform()` 里的
/// 三条 `if choice == …`**，谁排在前面谁先赢、最后一条 `if` 之后还有一个无条件的
/// fall-through 写着「用户取消，没有保存」—— 一旦哪天真出现标题碰撞或者映射漏了一条，
/// 它会把「没认出来」伪装成一句斩钉截铁的假话，而诊断面板正是我们让用户去看的地方。
///
/// 现在：**构建选项和解读选择是同一张表**（`ConfirmChoiceMenu.rows`），
/// 每一行自带它的动作，解读只有一个入口（`action(for:)`），认不出来时返回 `nil`
/// 而不是掉进任何一条业务分支。
enum ConfirmAction: Hashable, Sendable {
    /// 就地把某一格改成候选值。**身份是 (字段, 值)**，不是下标、也不是标题字符串。
    case applyCandidate(field: DraftField, value: String)
    case save
    case editInApp
    case cancel
}

/// 一轮确认列表：屏幕上摆了哪几行、每一行按下去是什么意思。
///
/// 抽成纯类型的**唯一目的**是能被单测钉住：这段逻辑以前整个埋在 `perform()` 里，
/// 而 `perform()` 需要 SwiftData + FoundationModels + 快捷指令宿主，一行都测不到 ——
/// 于是「点第 k 行 = 执行第 k 行的动作」这个最要紧的性质从来没有任何测试覆盖。
struct ConfirmChoiceMenu {

    struct Row {
        let option: IntentChoiceOption
        let action: ConfirmAction
    }

    /// 行序 == 用户在屏幕上看到的顺序，每行自带它的动作。**这是唯一的真相。**
    let rows: [Row]
    /// 这一轮把哪一格的候选摆出来了（nil = 一个就地修正项都没摆）。
    let offeredField: DraftField?
    /// 死胡同：金额亮着疑点、用户没动过它，而这一轮一个就地修正项都摆不出来。
    ///
    /// 这正是取证里那次运行的形态：对话首行说「这个金额的便士是我还原出来的，看一眼」，
    /// 下一行给的唯一可点动作却是「仍然保存 GBP 16.06」，而且排在第一位。
    /// 警告与可选动作互相矛盾，用户想改、无路可改 —— 只能点保存。
    let isDeadEnd: Bool
    /// 追问上限用尽：本来还有格子可问，但这一轮起不再出题。
    /// 不说一句的话，修正项会**无声消失**，用户只会觉得「怎么突然不给我改了」。
    let roundsExhausted: Bool
    /// 金额亮着灯、而对话首行说的是**别的**格子（或是「AI 整条失败」那句）时，
    /// 金额那条疑点 —— 由 `dialogPrefix` 印成对话正文里自己的一行。
    /// 它从前住在保存按钮的括号里（搬家理由见 `SmartLedgerImageIntent.saveAppearance`）。
    let amountNote: FieldSuspicion?

    var options: [IntentChoiceOption] { rows.map(\.option) }

    var fixRows: [Row] {
        rows.filter { if case .applyCandidate = $0.action { return true } else { return false } }
    }

    /// 唯一的解读入口：一张表、一次查。
    ///
    /// ⛔ 返回 `nil` 表示「**没认出来**」—— 调用方必须把它和「用户按了取消」分开处理。
    ///
    /// ⚠️ 查表顺序刻意与显示顺序不同：先扫非保存行。今天标题两两不同（有单测钉着
    /// 单射性），两种顺序结果逐条相同；但万一将来模板改动真造出一次标题碰撞，
    /// **绝不能让「写一笔账」赢** —— 少记一笔可以补记，多记一笔或记错数额要翻小票。
    ///
    /// ⚠️ 最后那一支不是兜底，是**取消这一行的特殊身份**：`IntentChoiceOption.cancel`
    /// 的标题是**系统**给的 `LocalizedStringResource`（带系统 bundle / table），
    /// 不是我们自己拼的字符串字面量。实测（iOS 26.5 模拟器，`rebuiltOptionsStillMapCorrectly`
    /// 当场抓到）：把它的标题取出来再 `LocalizedStringResource(stringLiteral:)` 拼回去，
    /// **不再 `==` 原值**。所以取消额外认 `style`（`.cancel` 这个 style 全表只有它用）。
    /// ⛔ 这一支只认 style 明确是 `.cancel` 的选项，**不是**「认不出来就当取消」——
    /// 后者正是这次修的那条把「不知道」伪装成「用户取消」的旧 fall-through。
    func action(for choice: IntentChoiceOption) -> ConfirmAction? {
        if let hit = rows.first(where: { $0.action != .save && $0.option == choice }) {
            return hit.action
        }
        if let hit = rows.first(where: { $0.option == choice }) { return hit.action }
        if choice.style == .cancel, rows.contains(where: { $0.action == .cancel }) {
            return .cancel
        }
        return nil
    }

    /// 写进面包屑的那句话。⚠️ 只能是**结构性**信息：字段名可以，候选值不行
    /// （面包屑进 UserDefaults、UserDefaults 进备份，见 `LedgerDiagnostics` 文件头）。
    static func describe(_ action: ConfirmAction?) -> String {
        switch action {
        case .save:                       return "保存"
        case .editInApp:                  return "在 App 里改"
        case .applyCandidate(let f, _):   return "改\(f.labelZH)"
        case .cancel:                     return "取消"
        case nil:                         return "认不出来的选项"
        }
    }

    /// 摆一轮。
    ///
    /// - Parameters:
    ///   - round: 第几轮（从 1 开始）。
    ///   - maxRounds: 防呆上限：真要改这么多格，跳 App 更快。
    ///   - extraAmountFixes: 只有调用方知道、`DraftAudit` 看不到的金额候选
    ///     （今天只有一种：上标便士还原的**反向**候选，见
    ///     `SmartLedgerImageIntent.unrestoredPenceCandidates` —— audit 拿到的是**还原后**
    ///     的文本，原始那串数字它从来没见过）。
    ///   - excluded: 已经摆过并被点过的、以及 `apply` 写不进去的候选。
    ///     **不再摆第二次** —— 这是「同一格被反复重问到修正项全部消失」那条死循环的闸门。
    ///   - lang: 与 `saveAppearance` / `suspicionLine` 同一个理由：单测显式传值才能
    ///     两种语言都钉住，测试机的系统语言不该决定断言过不过。
    // money-blur: 系统确认按钮金额必须可见；这里只造选项文案，不写账。
    static func build(_ s: DraftEditStore.Session,
                      round: Int,
                      maxRounds: Int,
                      extraAmountFixes: [DraftCandidate] = [],
                      excluded: Set<ConfirmAction> = [],
                      lang: String = AppLanguage.current,
                      using money: (Double, String) -> String = { MoneyFormatter.string($0, code: $1) }) -> ConfirmChoiceMenu {

        // 把可疑那一格的候选摆出来（最多两个，够修正绝大多数错误）。
        let offeredField = round <= maxRounds
            ? SmartLedgerImageIntent.fieldToOffer(s, extraAmountFixes: extraAmountFixes,
                                                  excluded: excluded)
            : nil

        var rows: [Row] = []
        if let field = offeredField {
            // 与上面那道闸门共用 `offerableCandidates` 的口径 ——
            // 两处一旦漂移，就会出现「闸门说这格有候选、循环一个都摆不出来」的死局。
            for candidate in SmartLedgerImageIntent.offerableCandidates(
                field, in: s, extraAmountFixes: extraAmountFixes, excluded: excluded) {
                // 证据的括号跟着语言走：中文用全角（），其余语言用半角 ( ) 并留一个前导空格。
                //
                // ⭐ 证据与括号都只算**一份**喂给两侧。以前中文侧拼全角、英文侧拼半角，
                //   而 `L()` 渲染 fr/de/es/pt 时 `%@` 用的是**中文侧**的实参 ——
                //   法国用户在 Siri / 快捷指令的确认对话框里读到的是
                //   `Changer 金额 en 12,34 €（小票上）`：字段名与括号全是中文。
                let evidence = evidenceText(candidate, lang: lang)
                    .map { L("（\($0)）", " (\($0))", lang) } ?? ""
                // ⭐ 成句走 `fittedCandidateTitle`：这一行必须**放得进**系统那颗 pill，
                //   否则系统会从句子中间截一刀，把「改成什么」那个值整个吃掉
                //   （实测形态见 `optionWidthBudget` 的碑文）。
                let option = IntentChoiceOption(
                    title: LocalizedStringResource(stringLiteral:
                        fittedCandidateTitle(field: field, display: candidate.display,
                                             evidence: evidence, lang: lang)))
                rows.append(Row(option: option,
                                action: .applyCandidate(field: field, value: candidate.value)))
                if rows.count == 2 { break }
            }
        }

        // 「金额被标可疑，但一个能点的候选都没有」——和 `DraftAudit.audit` 里
        // 决定 Tier 2 的 `amountStuck` 同一口径（候选表里只剩「当前」那一条）。
        // 用户自己改过金额之后就不算了 —— 那句警告不再成立。
        // ⚠️ 这一条**只喂给 `saveAppearance`**（按钮上那句话），判据保持逐字节不变：
        //    反向候选是「有没有路可走」的事，不改变「这个金额是还原出来的」这个事实。
        let amountStuck = s.audit.isFlagged(.amount)
            && s.audit.candidates(.amount).count <= 1
            && !s.touched.contains(.amount)
        let stuck = amountStuck ? s.audit.suspicion(.amount) : nil

        // 死胡同的判据是「金额亮灯 **且** 一个就地修正项都摆不出来」，
        // 而不是 `amountStuck`：候选被 `excluded` 吃光时同样无路可走。
        let isDeadEnd = s.audit.isFlagged(.amount)
            && !s.touched.contains(.amount)
            && rows.isEmpty

        // 顺序本身就是建议，所以它必须和对话首行那句警告一致。
        //
        // ⚠️ 以前 saveOption 无条件排第一，**哪怕系统上一行刚说「这个金额是还原出来的」**。
        // 现在：有疑点 → 最强候选提到第一位、保存降到候选之后；
        // 「默认动作可能真的是错的」那两档 → 「在 App 里改」再提到「仍然保存」前面。
        // Tier 0（没有疑点、offeredField == nil、不是死胡同）的动作顺序不变：
        // saveOption 仍然是第一个；金额显示与确认正文/回执共用 MoneyFormatter。
        let amountText = money(s.draft.amount, s.draft.currency)
        let save = SmartLedgerImageIntent.saveAppearance(amountText: amountText, stuck: stuck,
                                                         hasOffer: offeredField != nil, lang: lang)
        let saveOption = IntentChoiceOption(
            title: LocalizedStringResource(stringLiteral: save.title),
            style: save.destructive ? .destructive : .default)
        let editOption = IntentChoiceOption(title: LocalizedStringResource(stringLiteral:
            L("在 App 里改…", "Edit in the app…", lang)))

        // 「在 App 里改」什么时候顶到保存前面 —— 两个判据，一个意思
        // 「屏幕上的默认动作可能真的是错的」：
        //   ① `.amountNotGrounded`（涂红那一档，这个数在页面上根本找不到）；
        //   ② 死胡同（金额亮着灯，却一个就地修正项都摆不出来）。
        // ⚠️ **颜色仍然只留给 ①**。顺序与颜色是两个独立的杠杆：HIG 里 destructive 是给
        //    不可逆动作的，而这里存的是一笔随时能在 App 里改或删的账；对一个多半正确的
        //    还原金额涂红等于劝阻正确操作（这条结论别回退）。
        let editBeforeSave = save.destructive || isDeadEnd
        if editBeforeSave { rows.append(Row(option: editOption, action: .editInApp)) }
        rows.append(Row(option: saveOption, action: .save))
        if !editBeforeSave { rows.append(Row(option: editOption, action: .editInApp)) }
        rows.append(Row(option: .cancel, action: .cancel))

        // 「本来还问得下去、只是撞了上限」才算用尽 —— 本来就没得问的不算。
        let exhausted = round > maxRounds
            && SmartLedgerImageIntent.fieldToOffer(s, extraAmountFixes: extraAmountFixes,
                                                   excluded: excluded) != nil

        // 金额那句警告的落脚点：对话首行说的**不是**金额时（在说别的格子，或者
        // AI 整条失败时首行整个被那句失败原因占掉），它得在正文里自己占一行。
        // ⚠️ 判据与保存按钮的 `stuck` 同源，两处不会各说各的。
        let spoken = s.aiFailure == nil ? SmartLedgerImageIntent.spokenSuspicionField(s) : nil
        let amountNote = spoken == .amount ? nil : stuck

        return ConfirmChoiceMenu(rows: rows,
                                 offeredField: offeredField,
                                 isDeadEnd: isDeadEnd,
                                 roundsExhausted: exhausted,
                                 amountNote: amountNote)
    }

    /// 候选的证据文本（**当前语言**，不含括号）。
    ///
    /// 判据整个搬进了 `DraftCandidate.evidence(_:)` —— 三处消费点
    /// （这里 / `DraftConfirmCard.evidenceText` / `AddTransactionFormView.candidateOwnEvidence`）
    /// 从此共用同一份，而且**模板**（不是拼好的成品串）才是查表用的 key：
    /// 「原文是 %@%@，没有便士」这类带插值的证据以前永远查不到表、只能显示英文。
    private static func evidenceText(_ candidate: DraftCandidate, lang: String) -> String? {
        candidate.evidence(lang)
    }

    // MARK: - 一行放得下多少字（2026-08-17 实测，别改成拍脑袋的数）

    /// 快捷指令确认列表上，**一行选项**放得下的文字宽度（pt）。
    ///
    /// ⭐ 这个数是**在真的系统对话框上量出来的**，不是估的
    /// （iPhone 17 · iOS 26.5 模拟器，屏宽 402pt = 用户那台 iPhone 16 Pro 同宽；
    /// 默认动态字号；取证图 `dlg-baseline.png` / `dlg-ruler-large.png`）：
    ///   · 每个选项是一颗**通栏、单行、居中**的 pill，宽 **356pt**（x 23…379）；
    ///   · 真实渲染出来最长的一行墨迹 **346.7pt** ⇒ 可用文字宽 ≈ **347pt**；
    ///   · 字体反解 ≈ **SF Pro 19pt medium**（拿实拍的 Cancel / Edit in the app… /
    ///     Save EUR 62.40 anyway / Change category to 交通 四条反解，误差 ≤3.1pt）。
    ///
    /// ⭐⭐ **最要紧的一条：系统是「中间截断」，不是尾部截断。**
    /// 实拍（临时把标题拉长逼出来的）：
    ///     `Change category to ABCDEFGH IJKLMNOP QRSTUVWX YZABCDEF GHIJKL`
    ///   → 屏幕上是 `Change category t…YZABCDEF GHIJKL`
    /// 也就是说 **「关键信息前置」救不了值** —— 值恰好落在被吃掉的那一段（动词后面、
    /// 句尾从句前面）。唯一可靠的做法是让整行**根本走不到截断线**，所以才有这个预算。
    ///
    /// 330 = 347 实测 − 5% 余量（下面那把估宽尺的误差带；84 条六语言真串对 CoreText
    /// 复核：均值 +1.6%、区间 −8.9%…+11.6%，偏保守）。
    static let optionWidthBudget: Double = 330

    /// 粗估一串文字画在那颗 pill 里有多宽（pt）。
    ///
    /// 桶宽由 CoreText 在 **SF Pro 19pt medium** 下逐字符实量取均值
    /// （大写/数字 12.3、小写 9.9、空格 4.6、标点 9.3、CJK/假名/谚文/全角/emoji 17.6）。
    /// ⚠️ 它只需要精确到「够不够得着截断线」这个量级 —— 精确排版是 CoreText 的事，
    /// 而 intent 进程里既没有视图环境、也拿不到系统对话框用的那支字体。
    static func estimatedWidth(_ s: String) -> Double {
        var total = 0.0
        for scalar in s.unicodeScalars {
            let v = scalar.value
            if v == 32 { total += 4.6 }
            else if v >= 0x2E80 { total += 17.6 }
            else if (48...57).contains(v) || CharacterSet.uppercaseLetters.contains(scalar) { total += 12.3 }
            else if CharacterSet.lowercaseLetters.contains(scalar) { total += 9.9 }
            else { total += 9.3 }
        }
        return total
    }

    /// 一行「×× 改为 ××（证据）」的成句。两侧的插值表达式必须逐位相同
    /// （位 1 的 `.lowercased()` 是全仓登记过的豁免，见 `check-translations.py`）。
    static func candidateTitle(field: DraftField, value: String,
                               evidence: String, lang: String) -> String {
        L("\(field.label(lang))改为 \(value)\(evidence)",
          "Change \(field.label(lang).lowercased()) to \(value)\(evidence)", lang)
    }

    /// 把一行候选裁进预算，**按「谁最不重要谁先走」的顺序**：
    ///   ① 整句放得下 → 原样（中文常见形态基本都落在这一档：196–266pt）；
    ///   ② 放不下 → 先扔掉**证据从句**（它在对话首行里通常已经说过一遍：
    ///      比如金额那格的「小票上「總計」那行是 711.50」，括号里的「總計」纯属复读）；
    ///   ③ 还放不下 → **尾部截断值本身**（商户候选最长 40 字、分类名是用户自己起的）。
    ///      ⭐ 尾部截断至少保住开头 —— 而系统那把刀是从**中间**下的，会把值整个吃掉。
    ///
    /// ⛔ 永远不动金额/币种/日期的数值本身：那三格的值天生短（≤13 字形），走不到 ③。
    static func fittedCandidateTitle(field: DraftField, display: String,
                                     evidence: String, lang: String) -> String {
        let full = candidateTitle(field: field, value: display, evidence: evidence, lang: lang)
        if estimatedWidth(full) <= optionWidthBudget { return full }

        let bare = candidateTitle(field: field, value: display, evidence: "", lang: lang)
        if estimatedWidth(bare) <= optionWidthBudget { return bare }

        // 句子里除了值以外的那一圈（「分类改为 」/「Changer Commerçant en 」/
        // 「… ändern」）占掉多少，剩下的才是值能用的。
        let shell = estimatedWidth(candidateTitle(field: field, value: "", evidence: "", lang: lang))
        let room = optionWidthBudget - shell - estimatedWidth("…")
        var kept = ""
        var used = 0.0
        for ch in display {
            let w = estimatedWidth(String(ch))
            if used + w > room { break }
            kept.append(ch)
            used += w
        }
        let trimmed = kept.trimmingCharacters(in: .whitespaces)
        // 一个字都放不下（理论上够不着：最长的那圈壳 222pt 对 330 预算还剩 100pt）——
        // 那就宁可原样交给系统，也不要摆一颗只有省略号的按钮。
        guard !trimmed.isEmpty else { return bare }
        return candidateTitle(field: field, value: trimmed + "…", evidence: "", lang: lang)
    }
}
