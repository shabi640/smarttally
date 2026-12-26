//
//  SharedModelContainer.swift
//  finance
//
//  Created by Mingzhou Li on 02/12/2025.
//
//  ⭐ v7（2026-11-09，P0-C1，契约 §1.1）：**全新的库**。
//  · schema = `StreetSchemaV1`（保留的四张表 + 九张新表），**没有迁移计划** ——
//    1.0 的 V1…V9 冻结副本与 `LedgerMigrationPlan` 已删（用户决策 #4：不带 1.0 数据，直接删）；
//    旧库文件由 `LegacyStorePurge.runOnce()` 在首帧之后清掉（StreetMaintenance 调度）。
//  · 文件 `street.store`，放 App Group（`group.personal.finance`）的 `Library/Application Support`；
//    拿不到 App Group（未签名构建）退 App 自己的 Application Support（`StreetStoreLocation`）。
//  · `-v7Fixture mockup`：内存库，第一次建容器时 `MockupFixture.apply` + `MockupFixture.seed`。
//  · `-v7ForceDegraded 1`（**只在调试构建里有**，整段 `#if DEBUG`，Release 里编不进去）：强制走下面「降级」那条路 ——
//    不碰磁盘库、容器是空的内存库、`loadError` 有值。压过 `-v7Fixture mockup`（夹具数据不种）。给界面冒烟 / 实拍
//    「掌柜条上那句告知」用，不用动共享模拟器上现有的库文件。
//  · 降级口径照旧（1.0 原文保留在 `loadError` 上）：磁盘库打不开就退内存库并记下原因，
//    写入口（`TransactionManager` 等）见 `isDegraded` 就拒写 —— UI 不崩，也不假装记上了。
//
//  对外 API（保留服务与 intent 都在用，⛔ 一个都别改名）：`shared`、`container`、`loadError`、`isDegraded`。
//
import Foundation
import SwiftData

// 这个单例类负责确保 App 和快捷指令使用同一个数据库
final class SharedModelContainer {
    static let shared = SharedModelContainer()

    let container: ModelContainer

    /// 磁盘容器打开失败时，这里是失败原因，且 `container` 退化成了内存容器。
    ///
    /// ⚠️ 这个状态必须在界面上极其醒目地告诉用户并**阻止写入**。
    /// 一个「能记账但一退出就全丢」的假 App，比直接闪退更危险 ——
    /// 用户会以为账记上了。
    private(set) var loadError: String?

    /// 是否处于降级（内存）模式。⚠️ 夹具模式（`-v7Fixture mockup`）的内存库**不算**降级。
    var isDegraded: Bool { loadError != nil }

    /// 这一趟是 `-v7Fixture mockup`（内存库 + 稿图数据集）。
    let isMockupFixture: Bool

    /// 库文件的位置；内存库（夹具 / 降级）为 nil。
    let storeURL: URL?

    private init() {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)

        #if DEBUG
        // 调试口子（见文件头）：压过夹具；不建目录、不碰磁盘库，直接退成空的内存库并记成降级。
        if Self.debugForcesDegraded(ProcessInfo.processInfo.arguments) {
            isMockupFixture = false
            storeURL = nil
            do {
                container = try Self.makeInMemoryContainer(schema: schema)
            } catch {
                fatalError("Could not create in-memory ModelContainer: \(error)")
            }
            loadError = "DEBUG -v7ForceDegraded"
            return
        }
        #endif

        if V7LaunchOptions.isMockupFixture {
            isMockupFixture = true
            storeURL = nil
            do {
                container = try Self.makeInMemoryContainer(schema: schema)
            } catch {
                fatalError("Could not create in-memory ModelContainer: \(error)")
            }
            MockupFixture.apply(settings: ())
            do {
                try MockupFixture.seed(into: ModelContext(container))
            } catch {
                // 夹具种不进去不影响 App 起来（实拍会当场看见空街）；⛔ 不把它记成降级 —— 降级会关掉写入口。
                print("MockupFixture.seed failed: \(error)")
            }
            return
        }

        isMockupFixture = false
        let url = StreetStoreLocation.storeURL()
        // ⚠️ 这里原本（1.0）是 `fatalError`。它的杀伤力被低估了：
        // App Intent 都跑在主 App 进程里、都用这个单例，所以容器一挂，
        // 唯一的记账入口（轻点背面 / Apple Pay 快捷指令）也一起挂 —— 而且没有任何线索。
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            container = try Self.makeContainer(schema: schema, storeURL: url)
            storeURL = url
        } catch {
            let message = String(describing: error)
            // 退到内存容器只是为了让 App 还能启动、让用户看到错误信息并导出，
            // 绝不是为了让他继续记账。
            if let memory = try? Self.makeInMemoryContainer(schema: schema) {
                container = memory
                loadError = message
                storeURL = nil
            } else {
                // 连内存容器都建不起来，说明 schema 本身就是坏的，没有可用降级。
                fatalError("Could not create ModelContainer: \(error)")
            }
        }
    }

    // MARK: - 建容器（测试与夹具共用）

    /// 磁盘库：`StreetSchemaV1`、给定路径、不同步 CloudKit。
    static func makeContainer(schema: Schema = Schema(versionedSchema: StreetSchemaV1.self),
                              storeURL: URL) throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    /// 内存库：单测（`ModelConfiguration(isStoredInMemoryOnly: true)`）、夹具、降级都用它。每次调用是一份独立的库。
    static func makeInMemoryContainer(schema: Schema = Schema(versionedSchema: StreetSchemaV1.self)) throws -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}

#if DEBUG
extension SharedModelContainer {
    /// `-v7ForceDegraded 1`：只有这个参数后面紧跟 `1` 才为真（取最后一次出现、值 trim，同 `V7LaunchOptions.parse` 的取值习惯）；
    /// 没给 / 给了别的值 / 后面没值 ⇒ 假。纯函数，单测直接喂参数数组。
    static func debugForcesDegraded(_ arguments: [String]) -> Bool {
        guard let i = arguments.lastIndex(of: "-v7ForceDegraded"), i + 1 < arguments.count else { return false }
        return arguments[i + 1].trimmingCharacters(in: .whitespacesAndNewlines) == "1"
    }
}
#endif
