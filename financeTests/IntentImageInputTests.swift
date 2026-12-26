import AppIntents
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import finance

struct IntentImageInputTests {
    @Test("同一个错误码必须结合公开错误域分类，不能把未知域认作ItemProvider")
    func itemProviderDiagnosticsRequireMatchingDomain() {
        let code = NSItemProvider.ErrorCode.itemUnavailableError.rawValue
        let userInfo = [NSLocalizedDescriptionKey: "private-receipt-reader.png",
                        NSFilePathErrorKey: "/private/customer/receipt.png"]
        let known = NSError(domain: NSItemProvider.errorDomain, code: code, userInfo: userInfo)
        let unknown = NSError(domain: "private-receipt-reader.png", code: code, userInfo: userInfo)
        #expect(IntentFailureDiagnostic.summary(known) == "类别=ItemProvider，错误码=\(code)")
        #expect(IntentFailureDiagnostic.summary(unknown) == "类别=输入或OCR，错误码=\(code)")
    }

    @Test("公开IntentFile错误保留固定类别，不把错误描述或任意userInfo写入诊断")
    func intentFileDiagnosticsUseFixedCategory() {
        for error in [IntentFile.IntentFileError.failedToLoadData, .failedToLoadFile] {
            let failure = error as NSError
            #expect(IntentFailureDiagnostic.summary(error) == "类别=IntentFile，错误码=\(failure.code)")
            let sameDomain = NSError(domain: failure.domain, code: failure.code,
                userInfo: [NSLocalizedDescriptionKey: "private-receipt-reader.png",
                           NSFilePathErrorKey: "/private/customer/receipt.png"])
            #expect(IntentFailureDiagnostic.summary(sameDomain) == IntentFailureDiagnostic.summary(error))
        }
    }

    @Test("图像类型诊断只用固定白名单标签，不输出自定义类型标识符")
    func typeDiagnosticsHideCustomIdentifiers() throws {
        // 动态类型不要求App声明测试用UTI；显式验证测试依赖的继承关系。
        let customImage = try #require(UTType(filenameExtension: "private-customer-receipt-diag", conformingTo: .image))
        let customData = try #require(UTType(filenameExtension: "private-customer-data-diag", conformingTo: .data))
        #expect(customImage.isDynamic && customImage.conforms(to: .image))
        #expect(customData.isDynamic && customData.conforms(to: .data))
        #expect(!customData.conforms(to: .image))
        #expect(IntentImageInputDiagnostic.typeLabel(.png) == "PNG")
        #expect(IntentImageInputDiagnostic.typeLabel(.jpeg) == "JPEG")
        #expect(IntentImageInputDiagnostic.typeLabel(.image) == "图像")
        #expect(IntentImageInputDiagnostic.typeLabel(.data) == "数据")
        #expect(IntentImageInputDiagnostic.typeLabel(nil) == "未声明")
        #expect(IntentImageInputDiagnostic.typeLabel(customImage) == "其他图像")
        #expect(IntentImageInputDiagnostic.typeLabel(customData) == "其他")
    }

    @Test("可用类型诊断保留数量和图像数量，不展开自定义类型或从声明类型推断可用性")
    func representationDiagnosticsReportOnlySafeCounts() throws {
        let customImage = try #require(UTType(filenameExtension: "private-customer-receipt-diag", conformingTo: .image))
        let customData = try #require(UTType(filenameExtension: "private-customer-data-diag", conformingTo: .data))
        #expect(customImage.isDynamic && customImage.conforms(to: .image))
        #expect(customData.isDynamic && customData.conforms(to: .data))
        #expect(!customData.conforms(to: .image))
        #expect(IntentImageInputDiagnostic.representations(declared: customImage,
            available: [.png, customImage, customData]) == "声明类型=其他图像，可用类型数=3，图像类型数=2")
        #expect(IntentImageInputDiagnostic.representations(declared: .png,
            available: []) == "声明类型=PNG，可用类型数=0，图像类型数=0")
    }

    // 以下各组读的是 `materializeImage` / `loadRepresentation` 这条**防御性回退**，只证回退自身的边界。
    // 签名构建的宿主交付里没观察到它被走到：26.1 模拟器收内联数据、27.0 模拟器收安全作用域URL；
    // 走到它并报 −1000 / No loader block 的那几次跑的是无签名（无 entitlements）测试构建（delivery-controls-20261030）。
    @Test("异步表示优先采用宿主明确声明且实际提供的图像类型")
    func declaredAdvertisedImageTypeHasPriority() throws {
        let type = try IntentImageInput.imageContentType(declared: .png,
                                                       available: [.jpeg, .png])
        #expect(type == .png)
    }

    @Test("没有可用声明类型时仅从宿主实际提供的图像表示选择，不猜扩展名")
    func usesOnlyAdvertisedImageRepresentations() throws {
        #expect(try IntentImageInput.imageContentType(declared: nil,
            available: [.data, .jpeg, .png]) == .jpeg)
        #expect(try IntentImageInput.imageContentType(declared: .png,
            available: [.jpeg]) == .jpeg)
        for types in [[], [.data, .plainText], [.pdf]] as [[UTType]] {
            #expect(throws: IntentFile.IntentFileError.failedToLoadFile) {
                try IntentImageInput.imageContentType(declared: .png, available: types)
            }
        }
    }

    @Test("公开IntentFile的已物化PNG可通过同一异步类型接口读取")
    func publicTypedRepresentationIsReadable() async throws {
        // 公开构造器并非系统Files的延迟provider；这里只覆盖真实SDK取值接口。
        let bytes = try #require(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgYGD4DwABBAEAX+XDSwAAAABJRU5ErkJggg=="))
        let file = IntentFile(data: bytes, filename: "receipt.png", type: .png)
        let result = try await LedgerDiagnostics.$isMuted.withValue(true) {
            try await IntentImageInput.materializeImage(file)
        }
        #expect(!result.isEmpty)
    }

    @Test("公开IntentFile的空图像表示抛错，不作为OCR输入")
    func emptyTypedRepresentationIsRejected() async {
        let file = IntentFile(data: Data(), filename: "receipt.png", type: .png)
        await #expect(throws: (any Error).self) {
            try await LedgerDiagnostics.$isMuted.withValue(true) {
                try await IntentImageInput.materializeImage(file)
            }
        }
    }

    @Test("非图像的公开IntentFile不能被异步回落当成图片")
    func nonImageTypedRepresentationIsRejected() async {
        let file = IntentFile(data: Data("not an image".utf8), filename: "receipt.txt", type: .plainText)
        await #expect(throws: IntentFile.IntentFileError.failedToLoadFile) {
            try await LedgerDiagnostics.$isMuted.withValue(true) {
                try await IntentImageInput.materializeImage(file)
            }
        }
    }

    @Test("损坏的图像表示不能越过实际OCR解码入口")
    func damagedTypedImageIsRejected() async {
        let file = IntentFile(data: Data([0, 1, 2, 3]), filename: "receipt.png", type: .png)
        // 框架可以先拒绝损坏表示；若交付了字节，仍须由真实OCR解码入口拒绝。
        await #expect(throws: (any Error).self) {
            let bytes = try await LedgerDiagnostics.$isMuted.withValue(true) {
                try await IntentImageInput.materializeImage(file)
            }
            _ = try await ReceiptOCR.recognize(data: bytes, glyphVerifier: nil)
        }
    }

    private var unavailableItem: NSError {
        NSError(domain: NSItemProvider.errorDomain,
                code: NSItemProvider.ErrorCode.itemUnavailableError.rawValue)
    }

    private func withScopedFile(_ bytes: Data,
                                _ handler: (URL, Bool) async throws -> Data) async throws -> Data {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("receipt.png")
        try bytes.write(to: url)
        return try await handler(url, false)
    }

    @Test("SDK数据成功时不请求文件表示，保留原字节")
    func successfulDataNeverRequestsFile() async throws {
        let bytes = Data([1, 2, 3])
        var fileCalls = 0
        let result = try await LedgerDiagnostics.$isMuted.withValue(true) {
            try await IntentImageInput.loadRepresentation(data: { bytes }, file: { _ in
                fileCalls += 1
                return Data([9])
            })
        }
        #expect(result == bytes)
        #expect(fileCalls == 0)
    }

    @Test("SDK返回空数据仍按原错误拒绝，不扩大到文件回退")
    func emptyDataDoesNotRequestFile() async {
        var fileCalls = 0
        await #expect(throws: IntentFile.IntentFileError.failedToLoadData) {
            try await LedgerDiagnostics.$isMuted.withValue(true) {
                try await IntentImageInput.loadRepresentation(data: { Data() }, file: { _ in
                    fileCalls += 1
                    return Data([9])
                })
            }
        }
        #expect(fileCalls == 0)
    }

    @Test("只有ItemProvider不可用才请求一次文件，并在临时文件期限内读完")
    func itemUnavailableReadsBeforeScopeEnds() async throws {
        let bytes = Data([1, 2, 3, 4, 5])
        var events: [String] = []
        var temporaryURL: URL?
        let result = try await LedgerDiagnostics.$isMuted.withValue(true) {
            try await IntentImageInput.loadRepresentation(data: {
                events.append("data")
                throw unavailableItem
            }, file: { handler in
                events.append("file")
                let result = try await withScopedFile(bytes) { url, openedInPlace in
                    temporaryURL = url
                    events.append("callback")
                    return try await handler(url, openedInPlace)
                }
                events.append("removed")
                return result
            })
        }
        let url = try #require(temporaryURL)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(result == bytes)
        #expect(events == ["data", "file", "callback", "removed"])
    }

    @Test("未知域同码、其他provider错误、IntentFile错误和取消都原样拒绝，不请求文件")
    func otherErrorsDoNotRequestFile() async {
        let errors: [any Error] = [
            NSError(domain: "private-provider", code: unavailableItem.code),
            NSError(domain: NSURLErrorDomain, code: unavailableItem.code),
            NSError(domain: NSItemProvider.errorDomain,
                    code: NSItemProvider.ErrorCode.unavailableCoercionError.rawValue),
            NSError(domain: NSItemProvider.errorDomain,
                    code: NSItemProvider.ErrorCode.unknownError.rawValue),
            IntentFile.IntentFileError.failedToLoadFile,
            CancellationError()
        ]
        for expected in errors {
            var fileCalls = 0
            do {
                _ = try await LedgerDiagnostics.$isMuted.withValue(true) {
                    try await IntentImageInput.loadRepresentation(data: { throw expected }, file: { _ in
                        fileCalls += 1
                        return Data([9])
                    })
                }
                Issue.record("The original non-retryable error must propagate")
            } catch {
                #expect((error as NSError).isEqual(expected as NSError))
                if expected is CancellationError { #expect(error is CancellationError) }
            }
            #expect(fileCalls == 0)
        }
    }

    @Test("文件表示也不可用时保留该错误，不循环重试数据或文件")
    func fileRequestFailureDoesNotRetry() async {
        var dataCalls = 0
        var fileCalls = 0
        let expected = NSError(domain: NSItemProvider.errorDomain,
                               code: NSItemProvider.ErrorCode.itemUnavailableError.rawValue,
                               userInfo: [NSLocalizedDescriptionKey: "second representation failure"])
        do {
            _ = try await LedgerDiagnostics.$isMuted.withValue(true) {
                try await IntentImageInput.loadRepresentation(data: {
                    dataCalls += 1
                    throw unavailableItem
                }, file: { _ in
                    fileCalls += 1
                    throw expected
                })
            }
            Issue.record("The file representation failure must propagate")
        } catch {
            #expect((error as NSError).isEqual(expected))
        }
        #expect(dataCalls == 1)
        #expect(fileCalls == 1)
    }

    @Test("文件表示回调中的网络URL仍被本地文件门拒绝")
    func fileCallbackRejectsUnsafeURL() async throws {
        let remoteURL = try #require(URL(string: "https://example.invalid/receipt.png"))
        await #expect(throws: IntentFile.IntentFileError.failedToLoadFile) {
            try await LedgerDiagnostics.$isMuted.withValue(true) {
                try await IntentImageInput.loadRepresentation(data: { throw unavailableItem }, file: { handler in
                    try await handler(remoteURL, false)
                })
            }
        }
    }

    @Test("文件回退读到空文件仍拒绝，临时文件在失败后被回收")
    func emptyFileRepresentationIsRejected() async throws {
        var temporaryURL: URL?
        await #expect(throws: IntentFile.IntentFileError.failedToLoadData) {
            try await LedgerDiagnostics.$isMuted.withValue(true) {
                try await IntentImageInput.loadRepresentation(data: { throw unavailableItem }, file: { handler in
                    try await withScopedFile(Data()) { url, openedInPlace in
                        temporaryURL = url
                        return try await handler(url, openedInPlace)
                    }
                })
            }
        }
        let url = try #require(temporaryURL)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("公开withFile接口在回调内读取同一个IntentFile的PNG表示")
    func publicFileRepresentationReadUsesCallback() async throws {
        let bytes = try #require(Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgYGD4DwABBAEAX+XDSwAAAABJRU5ErkJggg=="))
        let file = IntentFile(data: bytes, filename: "receipt.png", type: .png)
        let type = try IntentImageInput.imageContentType(declared: file.type,
                                                        available: file.availableContentTypes)
        var callbacks = 0
        // 只在单测中注入明确的data错误；文件交付仍调用真实SDK，不伪称系统延迟provider。
        let result = try await LedgerDiagnostics.$isMuted.withValue(true) {
            try await IntentImageInput.loadRepresentation(data: { throw unavailableItem }, file: { handler in
                try await file.withFile(contentType: type, allowOpenInPlace: false) { url, openedInPlace in
                    callbacks += 1
                    #expect(url.isFileURL)
                    #expect(!openedInPlace)
                    return try await handler(url, openedInPlace)
                }
            })
        }
        #expect(callbacks == 1)
        #expect(!result.isEmpty)
    }

    @Test("文件回退拿到损坏字节也不能越过真实OCR解码门")
    func damagedFileRepresentationIsRejectedByOCR() async throws {
        let damaged = Data([0, 1, 2, 3])
        let bytes = try await LedgerDiagnostics.$isMuted.withValue(true) {
            try await IntentImageInput.loadRepresentation(data: { throw unavailableItem }, file: { handler in
                try await withScopedFile(damaged, handler)
            })
        }
        try #require(bytes == damaged)
        await #expect(throws: (any Error).self) {
            _ = try await ReceiptOCR.recognize(data: bytes, glyphVerifier: nil)
        }
    }

    private func withFile(_ bytes: Data, _ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("receipt.png")
        try bytes.write(to: url)
        try body(url)
    }

    @Test("已有内联字节保持原样，不访问或替换成另一个URL")
    func inlineHasPriority() throws {
        let original = Data([0x89, 0x50, 0x4e, 0x47])
        var accessed = false
        let result = try IntentImageInput.load(inline: original,
            fileURL: URL(string: "https://example.invalid/receipt.png"),
            beginAccess: { _ in accessed = true; return true },
            read: { _ in accessed = true; return Data([9]) })
        #expect(result == original)
        #expect(!accessed)
    }

    @Test("空内联从真实本地URL读取；无需scope的自身沙箱文件仍可读")
    func localFileWithoutSecurityScope() throws {
        let original = Data([1, 2, 3, 4, 5])
        try withFile(original) { url in
            var opened = 0
            var closed = 0
            let result = try IntentImageInput.load(inline: Data(), fileURL: url,
                beginAccess: { _ in opened += 1; return false },
                endAccess: { _ in closed += 1 })
            #expect(result == original)
            #expect(opened == 1)
            #expect(closed == 0)
        }
    }

    @Test("开启的scope在读取后恰好关闭一次")
    func securityScopeIsBalanced() throws {
        try withFile(Data([7])) { url in
            var events: [String] = []
            let result = try IntentImageInput.load(inline: Data(), fileURL: url,
                beginAccess: { _ in events.append("open"); return true },
                endAccess: { _ in events.append("close") },
                read: { file in events.append("read"); return try Data(contentsOf: file) })
            #expect(result == Data([7]))
            #expect(events == ["open", "read", "close"])
        }
    }

    @Test("真实文件读取失败仍释放已开启scope，不伪称拿到图像")
    func failedReadReleasesScope() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var closed = 0
        #expect(throws: (any Error).self) {
            try IntentImageInput.load(inline: Data(), fileURL: url,
                beginAccess: { _ in true }, endAccess: { _ in closed += 1 })
        }
        #expect(closed == 1)
    }

    @Test("真实读取错误含文件路径，但诊断仅保留固定类别和数值码")
    func failedFileDiagnosticsDoNotRevealPaths() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("private-receipt-reader.png")
        do {
            _ = try IntentImageInput.load(inline: Data(), fileURL: url,
                                         beginAccess: { _ in false })
            Issue.record("The deliberately missing file must fail")
        } catch {
            let failure = error as NSError
            #expect(failure.userInfo[NSFilePathErrorKey] as? String == url.path)
            #expect(String(describing: failure).contains(url.lastPathComponent))
            let diagnostic = IntentFailureDiagnostic.summary(error)
            #expect(diagnostic == "类别=Cocoa，错误码=\(failure.code)")
            #expect(!diagnostic.contains(url.path))
            #expect(!diagnostic.contains(url.lastPathComponent))
            #expect(!diagnostic.contains(url.absoluteString))
        }
    }

    @Test("没有URL或网络URL不触发文件读取或网络请求")
    func missingAndRemoteURLsAreRejected() {
        for url in [nil, URL(string: "https://example.invalid/receipt.png")] as [URL?] {
            var accessed = false
            #expect(throws: IntentFile.IntentFileError.failedToLoadFile) {
                try IntentImageInput.load(inline: Data(), fileURL: url,
                    beginAccess: { _ in accessed = true; return true },
                    read: { _ in accessed = true; return Data([1]) })
            }
            #expect(!accessed)
        }
    }

    @Test("真实空文件不作为可读图片继续交给OCR；scope仍关闭")
    func emptyFileIsRejected() throws {
        try withFile(Data()) { url in
            var closed = 0
            #expect(throws: IntentFile.IntentFileError.failedToLoadData) {
                try IntentImageInput.load(inline: Data(), fileURL: url,
                    beginAccess: { _ in true }, endAccess: { _ in closed += 1 })
            }
            #expect(closed == 1)
        }
    }
}
