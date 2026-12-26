//
//  AASplitModuleGateTests.swift
//  financeTests
//
//  钉住「AA 计算器模块**此刻**关着」那两道**读时投影**（2026-09-21，§7-103 ③）：
//    · `LedgerSentenceDraft.aaSplitGated(moduleOn:)` —— 卡上印什么、交接带什么；
//    · `AssistantThread.listening(aaSplitOn:)` —— 等名单那一档按什么来听。
//
//  ⭐ **病灶**：AA 那两格（共享标 / 名单）的模块闸原来只在**两个时刻**判 —— 抽取那一刻
//     （`LedgerSentenceExtractor` 摘 `shared`）与交接那一刻（`handOffToForm` 只摘名单）。
//     用户在挂起那几分钟里去功能库把模块关掉，助手页收不到任何事件 ⇒ 卡上照印「共享」
//     「名单 N」「点『AA 计算器』核对名单」「这笔分给谁？」，而表单里那一行已经不渲染了；
//     一句「好的」还会被吃成一人名单、一句「我不知道」还会被追问。
//
//  ⭐ **修法**：存着的草稿与挂起**一格不改写**，在**读的那一刻**投影。⇒ 模块再打开，
//     共享标与名单原样回来（理由三条写在 `AssistantThread.listening` 的碑上）。
//
//  ⚠️ **测不到的那一半如实登记**：`logCard` 的 `shown`、`splitNamesQuestion` 那道 guard、
//     `runFollowUp` 读 `listening`、`handOffToForm` 走同一个闸 —— 全是 `SmartSettingsView`
//     里的 private 视图接线，单测够不着（`AssistantTurn` 也是 private struct，造不出结局值）。
//     这里钉的是它们**共用的那两个纯函数**；接线本身只验了编译。
//
//  ⚠️ 名单一律用合成名，⛔ 不把真人名字抄进仓。
//

import Testing
import Foundation
@testable import finance

// MARK: - 脚手架

private let gateCategories = ["餐饮", "日用", "咖啡", "Dining", "Groceries"]

/// 一份说了 AA、金额读出来了、还没给名单的草稿 —— 问句档的起点。
private func gateDraft(shared: Bool = true,
                       amount: Double? = 110,
                       splitNames: [String]? = nil) -> LedgerSentenceDraft {
    LedgerSentenceDraft(merchant: "羽毛球馆",
                        amount: amount,
                        amountToken: amount.map { String(Int($0)) },
                        amountCandidateCount: amount == nil ? 0 : 1,
                        currency: "GBP",
                        day: .today,
                        daySaid: false,
                        category: "日用",
                        shared: shared,
                        splitNames: splitNames)
}

/// 挂起那一刻的线程（`heldAt` 钉死，⛔ 不读 `Date()`）。
private func gateThread(_ pending: AssistantPending, at heldAt: Date) -> AssistantThread {
    var thread = AssistantThread()
    thread.hold(pending, at: heldAt)
    return thread
}

/// 模块关着时对这一句的裁定（说话那一刻现读开关 ⇒ 先换形、再判）。
private func offModule(_ pending: AssistantPending, _ utterance: String) -> AssistantFollowUp {
    let held = Date(timeIntervalSince1970: 1_700_000_000)
    let thread = gateThread(pending, at: held).listening(aaSplitOn: false)
    return thread.follow(utterance, now: held.addingTimeInterval(1), categories: gateCategories)
}

/// 模块开着时同一句的裁定（对照组）。
private func onModule(_ pending: AssistantPending, _ utterance: String) -> AssistantFollowUp {
    let held = Date(timeIntervalSince1970: 1_700_000_000)
    let thread = gateThread(pending, at: held).listening(aaSplitOn: true)
    return thread.follow(utterance, now: held.addingTimeInterval(1), categories: gateCategories)
}

/// ⚠️ **关着时一句都不许读成名单、也不许被追问的答话**（2026-09-21 订正：这张表原来
///    顺带把「开着时它们会被读成名单」也钉成了期望值 —— 而那正是 §7-103 ④ 要改掉的行为，
///    与七条同批落地的计划相冲）。⇒ 这张表只喂「关着」那一半。
private let nameyReplies = [
    "好的",
    "稍等",
    "小王",
    "小王 小李 小张",
    "小王、小李、小张",
    "1. 小王 2. 小李 3. 小张",
    "Karen David Tom",
    "甲一 甲二 甲三 甲四 甲五 甲六 甲七 甲八 甲九 甲十 乙一 乙二",
    "我不知道",
    "People: 小王 小李",
]

/// 「开着」那一半的对照组：**没有歧义**的名单（⛔ 不含「好的 / 稍等 / 我不知道」那一族）。
private let unambiguousRosters = [
    "小王 小李 小张",
    "1. 小王 2. 小李",
    "Karen David Tom",
]

// MARK: - ① 投影：卡上印什么、交接带什么

@Suite("AA 模块闸 · 草稿投影（aaSplitGated）")
struct AASplitGatedDraftTests {

    @Test("模块开着 ⇒ 恒等（老路一个字节不变）")
    func gatedIsIdentityWhenOn() {
        let asking = gateDraft()
        let answered = gateDraft(splitNames: ["小王", "小李", "小张"])
        let bare = gateDraft(shared: false, amount: nil)
        #expect(asking.aaSplitGated(moduleOn: true) == asking)
        #expect(answered.aaSplitGated(moduleOn: true) == answered)
        #expect(bare.aaSplitGated(moduleOn: true) == bare)
    }

    /// ⭐ 只摘两格 —— 多摘一格就是**静默丢掉用户说过的话**（报税标、卡名、次数、档位都不归这道闸）。
    @Test("模块关着 ⇒ 只摘共享标与名单两格，其余每一格原样")
    func gatedDropsOnlyTheTwoAAFieldsWhenOff() {
        let full = LedgerSentenceDraft(merchant: "羽毛球馆",
                                       amount: 110,
                                       amountToken: "110",
                                       amountCandidateCount: 1,
                                       currency: "GBP",
                                       day: .daysAgo(1),
                                       daySaid: true,
                                       category: "日用",
                                       kind: .reimbursable,
                                       note: "球场费",
                                       shared: true,
                                       taxRelevant: true,
                                       accountName: "球馆卡",
                                       sessionCount: 2,
                                       splitNames: ["小王", "小李", "小张"])
        var expected = full
        expected.shared = false
        expected.splitNames = nil

        let gated = full.aaSplitGated(moduleOn: false)
        #expect(gated == expected)
        #expect(gated.shared == false)
        #expect(gated.splitNames == nil)
        // 逐格点名几个最容易被顺手摘掉的：报税标挂的是另一件事，⛔ 不归这道闸。
        #expect(gated.taxRelevant)
        #expect(gated.accountName == "球馆卡")
        #expect(gated.sessionCount == 2)
        #expect(gated.kind == .reimbursable)
        #expect(gated.note == "球场费")
        #expect(gated.day == .daysAgo(1))
        // ⛔ 投影不改写存着的那一份 —— 模块再打开时这两格原样回来。
        #expect(full.shared)
        #expect(full.splitNames == ["小王", "小李", "小张"])
    }

    /// ⭐ 「模块关着时补丁后不再问」这件事的机器读者：卡尾那句问句与这一格投影**同进同出**
    ///   （`SmartSettingsView.splitNamesQuestion` 那道 guard 与它等价）。
    @Test("模块关着 ⇒ 投影后恒不再问；开着 ⇒ 与原判据逐格相等")
    func gatedNeverAsksWhenOff() {
        let names: [[String]?] = [nil, [], ["小王", "小李", "小张"]]
        let amounts: [Double?] = [nil, 110]
        for shared in [false, true] {
            for roster in names {
                for amount in amounts {
                    let d = gateDraft(shared: shared, amount: amount, splitNames: roster)
                    if d.aaSplitGated(moduleOn: false).needsSplitNames {
                        Issue.record("关着还在问：shared=\(shared) names=\(String(describing: roster)) amount=\(String(describing: amount))")
                    }
                    if d.aaSplitGated(moduleOn: true).needsSplitNames != d.needsSplitNames {
                        Issue.record("开着不是恒等：shared=\(shared) names=\(String(describing: roster)) amount=\(String(describing: amount))")
                    }
                }
            }
        }
    }

    /// ⭐⭐ 「渲染时关、按下时刚开」那一拍：交出去的也⛔ 不比卡上印的多。
    @Test("幂等，且 gated(false).gated(true) 不会把摘掉的两格加回来")
    func gatedIsIdempotentAndNeverAddsBack() {
        let d = gateDraft(splitNames: ["小王", "小李"])
        #expect(d.aaSplitGated(moduleOn: false).aaSplitGated(moduleOn: false) == d.aaSplitGated(moduleOn: false))
        #expect(d.aaSplitGated(moduleOn: true).aaSplitGated(moduleOn: true) == d.aaSplitGated(moduleOn: true))
        #expect(d.aaSplitGated(moduleOn: false).aaSplitGated(moduleOn: true) == d.aaSplitGated(moduleOn: false))
    }

    /// 交接那一刻（`handOffToForm` 递给表单的那份草稿）逐格。
    /// ⚠️ 这一条要 App 依赖（`TransactionDraft` / `Transaction` 的契约值），只跑在 iOS 目标上。
    @Test("交接带走的 ⊆ 卡上印的：关着时名单与共享标都不过去，其余格原样")
    func handOffCarriesWhatTheCardShows() {
        let anchor = Date(timeIntervalSince1970: 1_700_000_000)
        var d = gateDraft(splitNames: ["小王", "小李", "小张"])
        d.taxRelevant = true

        let off = d.aaSplitGated(moduleOn: false).transactionDraft(today: anchor)
        #expect(off.splitNames == nil)
        #expect(off.splitTag == nil)
        #expect(off.taxTag == Transaction.taxRelevantTag)
        #expect(off.amount == 110)
        #expect(off.merchant == "羽毛球馆")

        let on = d.aaSplitGated(moduleOn: true).transactionDraft(today: anchor)
        #expect(on.splitNames == ["小王", "小李", "小张"])
        #expect(on.splitTag == Transaction.sharedSplitTag)
        #expect(on.amount == 110)
    }
}

// MARK: - ② 换形：等名单那一档按什么来听

@Suite("AA 模块闸 · 状态机换形（listening）")
struct AASplitListeningTests {

    private let held = Date(timeIntervalSince1970: 1_700_000_000)

    /// 八种挂起（含两档 `.draftSlot`）在模块开着时一格不动。
    @Test("模块开着 ⇒ listening 恒等（老路零行为变化）")
    func listeningIsIdentityWhenOn() {
        var answered = gateDraft()
        answered.splitNames = ["小王"]
        let pendings: [AssistantPending] = [
            .slot(capability: "budgetSet", field: "budgetAmount"),
            .card(.config(capability: "budgetSet")),
            .card(.logDraft(gateDraft())),
            .card(.receipt(key: "budgetSet")),
            .card(.opaque),
            .draftSlot(field: .splitNames, draft: gateDraft()),
            .draftSlot(field: .splitNames, draft: answered),
        ]
        for pending in pendings {
            let thread = gateThread(pending, at: held)
            #expect(thread.listening(aaSplitOn: true) == thread)
        }
        // 没有挂起的那一档两边都恒等。
        let empty = AssistantThread()
        #expect(empty.listening(aaSplitOn: true) == empty)
        #expect(empty.listening(aaSplitOn: false) == empty)
    }

    /// ⭐ 换形只换「怎么听」：草稿一个字节不动（共享标与名单都还在），`heldAt` 原样（⛔ 不续 TTL）。
    @Test("模块关着 ⇒ 等名单那一档按普通草稿卡听，草稿与挂起时刻都不动")
    func listeningDemotesTheNamesSlotWhenOff() {
        var answered = gateDraft()
        answered.splitNames = ["小王", "小李"]
        for d in [gateDraft(), answered] {
            let thread = gateThread(.draftSlot(field: .splitNames, draft: d), at: held)
            let heard = thread.listening(aaSplitOn: false)
            #expect(heard.pending == .card(.logDraft(d)))
            #expect(heard.pending?.label == "card:draft")
            #expect(heard.heldAt == held)
            // ⛔ 原件不动（投影不写回）。
            #expect(thread.pending == .draftSlot(field: .splitNames, draft: d))
            // 草稿里那两格照原样存着 —— 模块再打开时它们原样回来。
            guard case .card(.logDraft(let kept))? = heard.pending else {
                Issue.record("换形之后不是普通草稿卡")
                return
            }
            #expect(kept.shared)
            #expect(kept.splitNames == d.splitNames)
        }
    }

    @Test("模块关着 ⇒ 其余每一种挂起原样（这道闸只认等名单那一档）")
    func listeningLeavesOtherPendingsAloneWhenOff() {
        let pendings: [AssistantPending] = [
            .slot(capability: "budgetSet", field: "budgetAmount"),
            .card(.config(capability: "budgetSet")),
            .card(.config(capability: "homeCurrencySet")),
            .card(.logDraft(gateDraft())),
            .card(.receipt(key: "budgetSet")),
            .card(.opaque),
        ]
        for pending in pendings {
            let thread = gateThread(pending, at: held)
            #expect(thread.listening(aaSplitOn: false) == thread)
        }
    }

    /// ⭐⭐ **名单入口先判模块**：关着时十句像名单的答话，一句都不许落名单、也不许被追问。
    /// ⚠️ 断言按 `label` 串写（⛔ 不对 `AssistantFollowUp` 写穷举依赖）：合批时「等一下族」
    ///    可能新增一种读法，它在关着时同样一句都不许出现。
    @Test("⭐⭐ 模块关着 ⇒ 一句都不读成名单、一句都不追问")
    func offModuleNeverReadsNamesOrNags() {
        var answered = gateDraft()
        answered.splitNames = ["小王"]
        let banned: Set<String> = ["draftNames", "unresolved", "draftNamesLater"]
        for d in [gateDraft(), answered] {
            let pending = AssistantPending.draftSlot(field: .splitNames, draft: d)
            for reply in nameyReplies where banned.contains(offModule(pending, reply).label) {
                Issue.record("关着还在收名单 / 追问：\(reply) → \(offModule(pending, reply).label)")
            }
        }
        // 红绿对照：同样这三句**没有歧义**的名单，开着时照旧落名单（⛔ 不许被这道闸误伤）。
        let asking = AssistantPending.draftSlot(field: .splitNames, draft: gateDraft())
        for roster in unambiguousRosters {
            guard case .draftNames(let names) = onModule(asking, roster), !names.isEmpty else {
                Issue.record("开着反而读不出名单：\(roster)")
                continue
            }
        }
    }

    /// ⭐ 关着时这一档与**普通草稿卡逐字同形**：补丁照旧接得住，「算了」照旧撤卡。
    @Test("模块关着 ⇒ 裁定与普通草稿卡逐句相同")
    func offModuleReadsLikeThePlainDraftCard() {
        var answered = gateDraft()
        answered.splitNames = ["小王"]
        let others = ["改成 120", "日期改昨天", "店名改成 Tesco", "算了",
                      "撤销刚才那个", "星巴克 32", "这个月花了多少", "关掉 AA 计算器"]
        for d in [gateDraft(), answered] {
            let pending = AssistantPending.draftSlot(field: .splitNames, draft: d)
            for line in nameyReplies + others {
                let off = offModule(pending, line)
                let plain = AssistantThreadRules.follow(pending: .card(.logDraft(d)),
                                                        utterance: line,
                                                        categories: gateCategories)
                if off != plain {
                    Issue.record("关着与普通草稿卡不同形：\(line) → \(off.canonical) / \(plain.canonical)")
                }
            }
        }
        let pending = AssistantPending.draftSlot(field: .splitNames, draft: gateDraft())
        #expect(offModule(pending, "改成 120").canonical == "draftPatch(amount=120)")
        #expect(offModule(pending, "算了") == .dismiss)
    }

    /// ⭐ 关着时打一次补丁：事实一格不丢（`shared` 仍是真的），只是卡上不再问；再打开问句回来。
    @Test("模块关着打补丁 ⇒ 卡上不再问，但存着的事实一格不丢")
    func patchUnderClosedGateStopsAskingButKeepsTheFacts() {
        let d = gateDraft()
        let pending = AssistantPending.draftSlot(field: .splitNames, draft: d)
        guard case .draftPatch(let patch) = offModule(pending, "改成 120") else {
            Issue.record("关着时「改成 120」没读成草稿补丁")
            return
        }
        let patched = patch.applied(to: d)
        #expect(patched.amount == 120)
        #expect(patched.shared)
        #expect(patched.aaSplitGated(moduleOn: false).needsSplitNames == false)
        #expect(patched.aaSplitGated(moduleOn: true).needsSplitNames)
    }

    /// ⛔ 换形不续命：`heldAt` 原样带过去，TTL 照旧从挂起那一刻算。
    @Test("模块关着 ⇒ TTL 不续命（到期照旧是新话题）")
    func offModuleKeepsTheOriginalTTL() {
        let pending = AssistantPending.draftSlot(field: .splitNames, draft: gateDraft())
        let heard = gateThread(pending, at: held).listening(aaSplitOn: false)
        let inside = held.addingTimeInterval(AssistantThread.ttl - 1)
        let outside = held.addingTimeInterval(AssistantThread.ttl + 1)
        #expect(heard.follow("改成 120", now: inside, categories: gateCategories).label == "draftPatch")
        #expect(heard.follow("改成 120", now: outside, categories: gateCategories) == .fresh)
        #expect(heard.heldAt == held)
        // ⭐ 与 ① 同源的那一格：关着时整份名单过期后也照旧是新话题
        //   （`outlivesTTL` 只认 `.draftSlot`，而这里手上是 `.card(.logDraft)`）。
        #expect(heard.follow("小王 小李 小张", now: outside, categories: gateCategories) == .fresh)
    }
}
