//
//  V7SerialTrait.swift
//  financeTests · v7 公用
//
//  `.v7Serial`：一把**进程级**的门，所有 V7 引擎 / 屏幕套件都挂它（另有读写同一格结账日的 `MonthPeriodTests`）。
//  为什么：`StreetClock.now`、`StreetSettings`（billingDay / homeCurrency 在 .standard）、`StreetEvents` 的处理器表
//  都是全局状态，而 Swift Testing 默认并行跑不同套件；各套件自己 `.serialized` 只管得住自己。
//  门按「每个测试用例」进出（套件那一层不进，免得同一把门进两次自己卡死）。
//  来源：E2 的 `E2SerialTrait` 推广成公用件（总控 2026-11-09）；E2 的 `.e2Serial` / `E2Gate` 已删（T 2026-11-09）。
//
//  进门之后、用例开跑之前，门还做两件事（T 2026-11-09 加，理由：全量跑里套件的先后次序不固定）：
//  ① **第一次进门先等宿主 App 启动那一趟跑完**：测试宿主就是 App 本身，`financeApp.startUp` 在首帧后 300ms 才
//     `EngineRegistry.installAll()` + `StreetMaintenance.runIfNeeded`（拿共享库发一串事件）。不等的话，它会在第一个 V7 用例
//     中途把真处理器装上、往用例自己登记的假处理器里灌事件。最多等 20 秒（宿主没起 UI 时不至于卡死）。
//  ② **每个用例开跑前清空处理器表**（`StreetEvents.reset()`）：处理器表是进程级的，上一个套件留下的（宿主装的真处理器、
//     别的套件的假 E1……）会让同一个用例在单跑和全量里看到不同的世界。⇒ 用例从「一个处理器都没有」开始；
//     要事件处理器的套件在自己的 setup 里显式 `XEngine.install()`（install 都是 `StreetEvents.installOnce`，可重复调）
//     或 `StreetEvents.on { … }` 登记假的。
//

import Testing
import Foundation
@testable import finance

actor V7Gate {
    static let shared = V7Gate()
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var hostSettled = false

    func enter() async {
        if !busy {
            busy = true
        } else {
            await withCheckedContinuation { waiters.append($0) }
        }
        // ① 只在第一次进门时等；别的用例此刻都排在 waiters 里（busy 还是 true）。
        if !hostSettled {
            hostSettled = true
            await Self.waitForHostStartUp()
        }
    }

    func leave() {
        if waiters.isEmpty {
            busy = false
        } else {
            waiters.removeFirst().resume()
        }
    }

    /// 等宿主 App 的启动那一趟：引擎装过、维护的首趟跑完（或决定跳过）。最多 20 秒。
    private static func waitForHostStartUp() async {
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            let settled = await MainActor.run { EngineRegistry.isInstalled && StreetMaintenance.hasCompletedFirstRun }
            if settled { return }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }
}

struct V7SerialTrait: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> V7SerialTrait? {
        testCase == nil ? nil : self
    }

    func provideScope(for test: Test, testCase: Test.Case?,
                      performing function: @Sendable () async throws -> Void) async throws {
        await V7Gate.shared.enter()
        // ② 见文件头：每个用例从空的处理器表开始。
        StreetEvents.reset()
        // ③ 第五批 W16：「刚才那笔」落了盘（`KeeperLastReceipt`，测试宿主里是本进程自己的 suite）—— 每个用例从「今天还没记过」开始，
        //    免得上一条测试记下的 id 串到这一条。
        await MainActor.run { KeeperLastReceipt.resetForTests() }
        do {
            try await function()
        } catch {
            await V7Gate.shared.leave()
            throw error
        }
        await V7Gate.shared.leave()
    }
}

extension Trait where Self == V7SerialTrait {
    /// 用法：`@Suite(.v7Serial) struct StampEngineTests { … }`
    static var v7Serial: Self { Self() }
}
