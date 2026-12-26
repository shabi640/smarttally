//
//  AIW10LastRefTests.swift
//  financeTests · v7 AI 接口批第四轮 · 单元 W10 跟进三 ②：`ref: last` 指不到小票时的报错
//
//  改前：「这段时间还没记过小票。」/ "Nothing has been logged recently."，模型转述成「账本里还没有记过小票」停下（账本里其实有很多张）。
//  改后：说清 `last` 的口径（第五批 W16 起 = `KeeperLastReceipt`：今天记下、还在账上的主小票，落盘；W10 时是「只在内存里、App 这次启动以来记下的」），
//  并用 `candidates` 带上账本里最近记的一张（按 `createdAt`，伴行不算）。
//  这里直接测报错本身（`AssistantTargets.lastMissing`；W10 时 `lastWrittenReceiptID` 清不掉，W16 起 `.v7Serial` 每个用例前清空，`ref: last` 的口径另测在 `W16LastReceiptTests`）；
//  `get_receipt` / `propose_receipt_edit` / `show_receipt` 都把 `AssistantTargets.receipt` 的 failure 原样回给模型（核过三处调用）。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW10LastRefTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW10LastRefTests {

    /// 账本里有小票：带一张候选 = 记账时刻最新、不是伴行的那张；话里说清 last 的口径，并让模型先问或带 id 再调。
    @Test func missingLastOffersTheLatestReceipt() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let all = try w.context.fetch(FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
        let latest = try #require(all.first { !KeeperEngine.isCompanionRow($0) })
        let error = AssistantTargets.lastMissing(w.ctx())
        #expect(error.code == .notFound)
        // 第五批 W16（RULINGS H5-110 ⑧）：`last` 落盘、当天有效，话跟着改（改前「只指这次启动 App 以来刚记下的那张」）。
        #expect(error.message == "ref: last 只指今天记下、还在账上的那张，现在没有这样一张。账本里最近记的一张在 candidates 里：要用它就带它的 id 再调一次，拿不准就先问用户是不是这张。")
        #expect(error.candidates.count == 1)
        let id = AssistantShortID.unique([latest.id], context: w.context)[latest.id]
        #expect(error.candidates.first?["id"]?.stringValue == id, "\(error.json.rendered())")
        let merchant = error.candidates.first?["merchant"]?.stringValue
        #expect(merchant == latest.merchant, "\(error.json.rendered())")
        for key in ["date", "amount", "cur", "shop"] {
            #expect(error.candidates.first?[key] != nil, "\(key)：\(error.json.rendered())")
        }
    }

    /// 英文原句。
    @Test func missingLastInEnglish() throws {
        let w = try B4World(lang: "en")
        defer { w.tearDown() }
        let error = AssistantTargets.lastMissing(w.ctx())
        #expect(error.message == "ref last only means a receipt logged today that is still in the ledger, and there is none right now. The latest receipt in the ledger is in candidates: to use it, call again with its id; if unsure, first ask the user whether it's this one.")
        #expect(error.candidates.count == 1)
    }

    /// 伴行（AA 带出来的欠条、自动存、报销差额）不当候选：把最新的一张改成自动存，候选换成下一张。
    @Test func companionRowsAreNotOffered() throws {
        let w = try B4World()
        defer { w.tearDown() }
        let all = try w.context.fetch(FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
        let plain = all.filter { !KeeperEngine.isCompanionRow($0) }
        let first = try #require(plain.first)
        let second = try #require(plain.dropFirst().first)
        first.source = ReceiptSource.autoSave
        let error = AssistantTargets.lastMissing(w.ctx())
        let id = AssistantShortID.unique([second.id], context: w.context)[second.id]
        #expect(error.candidates.first?["id"]?.stringValue == id, "\(error.json.rendered())")
    }

    /// 账本是空的：没有候选、不崩，话里说账本里也还没有小票（中英）。
    @Test func emptyLedgerHasNoCandidates() throws {
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        let services = AssistantServices(handles: AssistantHandleStore(), help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        for (lang, text) in [("zh-Hans", "ref: last 只指今天记下、还在账上的那张，现在没有这样一张；账本里也还没有小票。"),
                             ("en", "ref last only means a receipt logged today that is still in the ledger, and there is none right now; the ledger has no receipts yet.")] {
            let ctx = AssistantToolContext(modelContext: context, now: MockupFixture.now, lang: lang, services: services)
            let error = AssistantTargets.lastMissing(ctx)
            #expect(error.code == .notFound)
            #expect(error.candidates.isEmpty)
            #expect(error.message == text)
            #expect(error.json["candidates"] == nil, "\(error.json.rendered())")
        }
    }
}
