//
//  DraftHandoffTests.swift
//  financeTests
//
//  「点了『在 App 里改』之后，那份草稿到底还在不在、该不该弹出来」—— 交接落地的回归测试。
//
//  为什么值得单独一个文件：2026-08-11 的事故里，**现有三层测试全是绿的而功能 100% 不可用**。
//  `ConfirmChoiceMenuTests` 钉着「选项 → 动作」的映射（`.editInApp → .handedOff`），
//  `DraftAuditTests` 钉着「已交接的会话不许被关掉」—— 两条都对，两条都够不到真正的三个 bug：
//    A 返回类型漏声明 `OpensIntent`（只活在编译产物元数据里 → `scripts/check-appintents-metadata.py`）
//    B `OpenURLIntent` 不放行自订 scheme（只活在系统 LinkServices 里 → E2E）
//    C sheet 内容拿不到 `SheetGate` 环境 → 一进就崩（只活在真 UI 里 → `financeUITests` 深链冒烟）
//  缺的不是断言，是**层次**。这个文件补的是第四层：**交接槽本身**——
//  「谁该被弹出来、什么时候不该弹、进程死了之后还捞不捞得回来」。
//
//  ⚠️ 纯 Foundation + 自家值类型，不碰 SwiftData / Vision / FoundationModels。
//  ⚠️ 落盘那几条各自建一套 `UserDefaults` suite，跑完就 `removePersistentDomain` ——
//     绝不碰 `.standard`（那是 App 真在用的那份）。
//

import Testing
import Foundation
import Observation
@testable import finance

// MARK: - 语料

private enum HandoffFixtures {
    static let tokenA = "AAAAAAAA-1111-2222-3333-444444444444"
    static let tokenB = "BBBBBBBB-1111-2222-3333-444444444444"

    static func draft(amount: Double = 16.06,
                      currency: String = "GBP",
                      merchant: String = "Amazon.co.uk",
                      category: String = "购物") -> TransactionDraft {
        TransactionDraft(amount: amount,
                         currency: currency,
                         merchant: merchant,
                         categoryName: category,
                         date: Date(timeIntervalSince1970: 1_786_000_000))
    }

    /// 这几条测试完全不看审计产物（它们钉的是交接槽），给一份最朴素的就行。
    @MainActor
    static func audit() -> DraftAudit {
        DraftAudit.audit(draft: draft(), ocrText: "Amazon.co.uk\nOrder Total\t£16.06")
    }

    static func slot(token: String = tokenA,
                     ageSeconds: TimeInterval = 0,
                     draft: TransactionDraft = draft()) -> DraftHandoffSlot {
        DraftHandoffSlot(token: token,
                         draftJSON: draft.toJson()!,
                         savedAt: Date().addingTimeInterval(-ageSeconds))
    }

    /// 每条落盘测试自己一套 suite，互不干扰、也绝不碰 `.standard`。
    static func isolatedDefaults(_ name: String) -> UserDefaults {
        let suite = "DraftHandoffTests.\(name).\(UUID().uuidString)"
        UserDefaults.standard.removePersistentDomain(forName: suite)
        return UserDefaults(suiteName: suite)!
    }

    static func destroy(_ defaults: UserDefaults) {
        for key in defaults.dictionaryRepresentation().keys {
            defaults.removeObject(forKey: key)
        }
    }
}

// MARK: - ① 判定真值表（纯函数）

/// `DraftHandoffRouter.routeToSurface` 的真值表。
///
/// 这条判定原来长在 `ContentView` 的 view body 里，也就是**任何测试都碰不到**的地方。
/// 抽成纯函数之后它才第一次可测 —— 而它决定的正是「用户点完『在 App 里改』，
/// 进 App 到底看不看得见那一笔」。
@MainActor
struct HandoffSurfaceDecisionTests {

    @Test("什么都没有 → 不弹")
    func idleWhenNothingPending() {
        let d = DraftHandoffRouter.routeToSurface(pending: nil,
                                                  slot: nil,
                                                  liveHandedOffTokens: [],
                                                  gateBusy: false,
                                                  hasRoute: false)
        #expect(d == .idle)
    }

    @Test("有 pending + 闸门空 + 无 sheet + 会话活着 → 弹")
    func presentsWhenEverythingIsClear() {
        let d = DraftHandoffRouter.routeToSurface(pending: HandoffFixtures.tokenA,
                                                  slot: nil,
                                                  liveHandedOffTokens: [HandoffFixtures.tokenA],
                                                  gateBusy: false,
                                                  hasRoute: false)
        #expect(d == .present(token: HandoffFixtures.tokenA))
    }

    @Test("闸门 busy → 只等，绝不判过期")
    func waitsWhileGateIsBusy() {
        // ⚠️ 这条比看起来重要：闸门判定必须排在「草稿还在不在」**之前**。
        // 顺序反了就会在用户只是开着一张表单的时候把槽当过期清掉 —— 草稿真没了。
        let d = DraftHandoffRouter.routeToSurface(pending: HandoffFixtures.tokenA,
                                                  slot: HandoffFixtures.slot(),
                                                  liveHandedOffTokens: [],
                                                  gateBusy: true,
                                                  hasRoute: false)
        #expect(d == .wait)
    }

    @Test("已经有一张 sheet 开着 → 只等")
    func waitsWhileASheetIsUp() {
        let d = DraftHandoffRouter.routeToSurface(pending: HandoffFixtures.tokenA,
                                                  slot: HandoffFixtures.slot(),
                                                  liveHandedOffTokens: [HandoffFixtures.tokenA],
                                                  gateBusy: false,
                                                  hasRoute: true)
        #expect(d == .wait)
    }

    @Test("会话没了、盘上那份还新鲜 → 照弹（这就是「后台进程死了」那条路）")
    func fallsBackToDiskSlotWhenSessionIsGone() {
        // 实证过的反例：intent 跑在 PID 24874，perform 结束 0.05 秒后进程退出，
        // 用户再点图标起来的是 PID 25982 —— 内存里的会话是空的。
        // 落盘槽是这条路上**唯一**的出路。
        let d = DraftHandoffRouter.routeToSurface(pending: nil,
                                                  slot: HandoffFixtures.slot(ageSeconds: 30),
                                                  liveHandedOffTokens: [],
                                                  gateBusy: false,
                                                  hasRoute: false)
        #expect(d == .present(token: HandoffFixtures.tokenA))
    }

    @Test("会话没了、盘上那份也过了 TTL → 过期（要说一句，不许静默给空表单）")
    func expiresWhenSlotIsTooOld() {
        let d = DraftHandoffRouter.routeToSurface(
            pending: HandoffFixtures.tokenA,
            slot: HandoffFixtures.slot(ageSeconds: DraftHandoffRouter.ttl + 1),
            liveHandedOffTokens: [],
            gateBusy: false,
            hasRoute: false)
        #expect(d == .expired(token: HandoffFixtures.tokenA))
    }

    @Test("有 pending、但槽和会话都不在 → 过期，而不是 idle")
    func expiresWhenOnlyTokenSurvives() {
        // 这条钉的是「别把『找不到草稿』悄悄退化成什么都不做」——
        // 用户刚点过「在 App 里改」，静默就是那一笔真的丢了。
        let d = DraftHandoffRouter.routeToSurface(pending: HandoffFixtures.tokenA,
                                                  slot: nil,
                                                  liveHandedOffTokens: [],
                                                  gateBusy: false,
                                                  hasRoute: false)
        #expect(d == .expired(token: HandoffFixtures.tokenA))
    }

    @Test("槽里是另一个 token → 认 pending 那个，且判它过期")
    func staleSlotDoesNotRescueADifferentToken() {
        let d = DraftHandoffRouter.routeToSurface(pending: HandoffFixtures.tokenB,
                                                  slot: HandoffFixtures.slot(token: HandoffFixtures.tokenA),
                                                  liveHandedOffTokens: [],
                                                  gateBusy: false,
                                                  hasRoute: false)
        #expect(d == .expired(token: HandoffFixtures.tokenB))
    }

    @Test("pending 和槽都没了，但 store 里还有一份已交接的会话 → 兜底扫描把它捞回来")
    func scansStoreAsLastResort() {
        let d = DraftHandoffRouter.routeToSurface(pending: nil,
                                                  slot: nil,
                                                  liveHandedOffTokens: [HandoffFixtures.tokenA],
                                                  gateBusy: false,
                                                  hasRoute: false)
        #expect(d == .present(token: HandoffFixtures.tokenA))
    }

    @Test("优先级：pending > 落盘槽 > 兜底扫描")
    func pendingWinsOverSlot() {
        let d = DraftHandoffRouter.routeToSurface(pending: HandoffFixtures.tokenB,
                                                  slot: HandoffFixtures.slot(token: HandoffFixtures.tokenA),
                                                  liveHandedOffTokens: [HandoffFixtures.tokenA,
                                                                        HandoffFixtures.tokenB],
                                                  gateBusy: false,
                                                  hasRoute: false)
        #expect(d == .present(token: HandoffFixtures.tokenB))
    }
}

// MARK: - ② 落盘槽（跨进程那一半）

@MainActor
struct DraftHandoffSlotPersistenceTests {

    @Test("写进去 → 换一个 router 实例读回来，逐字段相同")
    func survivesANewInstance() throws {
        let defaults = HandoffFixtures.isolatedDefaults("survives")
        defer { HandoffFixtures.destroy(defaults) }

        let draft = HandoffFixtures.draft(amount: 42.28, currency: "GBP", merchant: "Amazon.co.uk")
        DraftHandoffRouter(defaults: defaults).handOff(token: HandoffFixtures.tokenA, draft: draft)

        // 新实例 = 模拟「原进程死了，用户点图标起来一个新的」。
        let reborn = DraftHandoffRouter(defaults: defaults)
        let slot = try #require(reborn.slot)
        #expect(slot.token == HandoffFixtures.tokenA)

        let restored = try #require(TransactionDraft.fromJson(slot.draftJSON))
        #expect(restored.amount == draft.amount)
        #expect(restored.currency == draft.currency)
        #expect(restored.merchant == draft.merchant)
        #expect(restored.categoryName == draft.categoryName)
        #expect(restored.date.timeIntervalSince1970 == draft.date.timeIntervalSince1970)
    }

    @Test("新实例的 pending 是空的 —— 内存那一半确实不跨进程")
    func inMemoryPendingDoesNotSurvive() {
        let defaults = HandoffFixtures.isolatedDefaults("pending")
        defer { HandoffFixtures.destroy(defaults) }

        let first = DraftHandoffRouter(defaults: defaults)
        first.handOff(token: HandoffFixtures.tokenA, draft: HandoffFixtures.draft())
        #expect(first.pending == HandoffFixtures.tokenA)

        // 这正是当初「纯内存交接」翻车的样子：token 没了、草稿没了、且没有任何痕迹。
        // 现在盘上那份还在，所以整条路救得回来。
        let reborn = DraftHandoffRouter(defaults: defaults)
        #expect(reborn.pending == nil)
        #expect(reborn.slot?.token == HandoffFixtures.tokenA)
    }

    @Test("超过 TTL 读回来是 nil，且当场把槽删掉")
    func expiresAndCleansUp() throws {
        let defaults = HandoffFixtures.isolatedDefaults("ttl")
        defer { HandoffFixtures.destroy(defaults) }

        // 直接种一个「10 分钟零 1 秒前」的槽，不去 sleep。
        let stale = HandoffFixtures.slot(ageSeconds: DraftHandoffRouter.ttl + 1)
        defaults.set(try JSONEncoder().encode(stale), forKey: "draftHandoffSlot")

        let router = DraftHandoffRouter(defaults: defaults)
        #expect(router.slot == nil, "过了 TTL 就不该再拿得到")
        #expect(defaults.data(forKey: "draftHandoffSlot") == nil, "过期即删，不留垃圾")
    }

    @Test("差一秒没到 TTL 还在")
    func justUnderTTLSurvives() throws {
        let defaults = HandoffFixtures.isolatedDefaults("ttl-edge")
        defer { HandoffFixtures.destroy(defaults) }

        let fresh = HandoffFixtures.slot(ageSeconds: DraftHandoffRouter.ttl - 5)
        defaults.set(try JSONEncoder().encode(fresh), forKey: "draftHandoffSlot")
        #expect(DraftHandoffRouter(defaults: defaults).slot?.token == HandoffFixtures.tokenA)
    }

    @Test("消费是幂等的 —— 连消两次不会有第二个后果")
    func consumeIsIdempotent() {
        let defaults = HandoffFixtures.isolatedDefaults("consume")
        defer { HandoffFixtures.destroy(defaults) }

        // ⚠️ 幂等不是洁癖：`drainHandoff()` 会被 `.task` / `scenePhase` / 三个 `.onChange`
        // 各触发一次，少一层幂等就是同一份草稿弹两张表单 = **两笔重复账**。
        let router = DraftHandoffRouter(defaults: defaults)
        router.handOff(token: HandoffFixtures.tokenA, draft: HandoffFixtures.draft())

        router.consume(HandoffFixtures.tokenA)
        #expect(router.pending == nil)
        #expect(router.slot == nil)

        router.consume(HandoffFixtures.tokenA)
        #expect(router.pending == nil)
        #expect(router.slot == nil)
    }

    @Test("消费之后不许再被装填回去 —— 否则表单会弹第二遍")
    func consumedTokenCannotBeRearmed() {
        // ⚠️⚠️ 这条是 E2E 实测抓出来的真事故，不是假想：
        // 「在 App 里改」→ App 前台化 → `ContentView` 抢在 `OpenDraftHandoffIntent.perform()`
        // 之前就消费了槽并弹出表单（面包屑顺序 ⑥ 早于 ⑦）→ perform() 又把同一个 token
        // 装填回去 → 用户保存、表单一关，**同一张预填表单又弹了一遍**
        // （截图 `e2e-05-saved-ledger.png`）。离重复记账只差用户再按一次保存。
        let defaults = HandoffFixtures.isolatedDefaults("rearm")
        defer { HandoffFixtures.destroy(defaults) }

        let router = DraftHandoffRouter(defaults: defaults)
        router.handOff(token: HandoffFixtures.tokenA, draft: HandoffFixtures.draft())
        router.consume(HandoffFixtures.tokenA)

        // 这一句模拟 `OpenDraftHandoffIntent.perform()` 迟到的那次装填。
        router.handOff(token: HandoffFixtures.tokenA, draft: HandoffFixtures.draft())

        #expect(router.pending == nil, "已放行的 token 不许回到 pending")
        #expect(router.slot == nil, "已放行的 token 不许回到落盘槽")
        #expect(router.consumed.contains(HandoffFixtures.tokenA))
    }

    @Test("终局性只对那一个 token 成立，新的一笔照常交接")
    func terminalityIsPerToken() {
        let defaults = HandoffFixtures.isolatedDefaults("rearm-other")
        defer { HandoffFixtures.destroy(defaults) }

        let router = DraftHandoffRouter(defaults: defaults)
        router.handOff(token: HandoffFixtures.tokenA, draft: HandoffFixtures.draft())
        router.consume(HandoffFixtures.tokenA)

        router.handOff(token: HandoffFixtures.tokenB, draft: HandoffFixtures.draft())
        #expect(router.pending == HandoffFixtures.tokenB)
        #expect(router.slot?.token == HandoffFixtures.tokenB)
    }

    @Test("拿不到草稿时只举手，绝不把槽覆盖成空")
    func nilDraftNeverClobbersTheSlot() throws {
        // 「后台进程死了」那条路上，新进程里 `DraftEditStore` 是空的，
        // `OpenDraftHandoffIntent.perform()` 传进来的 draft 就是 nil ——
        // 那一刻要是把盘上那份好草稿覆盖掉，这条唯一的出路就断了。
        let defaults = HandoffFixtures.isolatedDefaults("nil-draft")
        defer { HandoffFixtures.destroy(defaults) }

        let router = DraftHandoffRouter(defaults: defaults)
        router.handOff(token: HandoffFixtures.tokenA, draft: HandoffFixtures.draft(amount: 99))

        let reborn = DraftHandoffRouter(defaults: defaults)
        reborn.handOff(token: HandoffFixtures.tokenA, draft: nil)
        #expect(reborn.pending == HandoffFixtures.tokenA)
        let slot = try #require(reborn.slot)
        #expect(TransactionDraft.fromJson(slot.draftJSON)?.amount == 99, "草稿必须原样还在")
    }

    @Test("消费别人的 token 不动我这一份")
    func consumeOnlyTouchesItsOwnToken() {
        let defaults = HandoffFixtures.isolatedDefaults("consume-other")
        defer { HandoffFixtures.destroy(defaults) }

        let router = DraftHandoffRouter(defaults: defaults)
        router.handOff(token: HandoffFixtures.tokenA, draft: HandoffFixtures.draft())
        router.consume(HandoffFixtures.tokenB)
        #expect(router.slot?.token == HandoffFixtures.tokenA)
        #expect(router.pending == HandoffFixtures.tokenA)
    }

    @Test("后写的覆盖先写的 —— 同时只可能有一笔在交接")
    func newerHandoffReplacesOlder() throws {
        let defaults = HandoffFixtures.isolatedDefaults("overwrite")
        defer { HandoffFixtures.destroy(defaults) }

        let router = DraftHandoffRouter(defaults: defaults)
        router.handOff(token: HandoffFixtures.tokenA, draft: HandoffFixtures.draft(amount: 1))
        router.handOff(token: HandoffFixtures.tokenB, draft: HandoffFixtures.draft(amount: 2))

        let slot = try #require(router.slot)
        #expect(slot.token == HandoffFixtures.tokenB)
        #expect(TransactionDraft.fromJson(slot.draftJSON)?.amount == 2)
    }

    @Test("「手动记一笔」只落一个时间戳，不含任何账本内容")
    func quickAddSlotCarriesNoLedgerContent() throws {
        let defaults = HandoffFixtures.isolatedDefaults("quickadd")
        defer { HandoffFixtures.destroy(defaults) }

        let router = DraftHandoffRouter(defaults: defaults)
        router.handOffQuickAdd()
        #expect(router.hasPendingQuickAdd)
        #expect(defaults.object(forKey: "quickAddHandoffAt") is Date,
                "存的必须只是一个时间戳")

        router.consumeQuickAdd()
        #expect(!DraftHandoffRouter(defaults: defaults).hasPendingQuickAdd)
    }

    @Test("界面先激活后收到手动记账请求，仍会被唤醒；消费后再按也能唤醒")
    func lateQuickAddNotifiesAnExistingObserver() async {
        let defaults = HandoffFixtures.isolatedDefaults("quickadd-late-observer")
        defer { HandoffFixtures.destroy(defaults) }
        let router = DraftHandoffRouter(defaults: defaults)

        for _ in 0..<2 {
            // 模拟 UI 已读过状态并完成首轮 drain，再由实际 intent 写入请求。
            await confirmation("新请求必须触发已登记的观察") { changed in
                withObservationTracking {
                    _ = router.pendingQuickAddAt
                } onChange: {
                    changed()
                }
                router.handOffQuickAdd()
            }
            #expect(router.hasPendingQuickAdd)
            #expect(router.pendingQuickAddAt == defaults.object(forKey: "quickAddHandoffAt") as? Date)
            router.consumeQuickAdd()
            #expect(!router.hasPendingQuickAdd)
        }
    }

    @Test("「手动记一笔」同样有 TTL")
    func quickAddExpires() {
        let defaults = HandoffFixtures.isolatedDefaults("quickadd-ttl")
        defer { HandoffFixtures.destroy(defaults) }

        defaults.set(Date().addingTimeInterval(-(DraftHandoffRouter.ttl + 1)),
                     forKey: "quickAddHandoffAt")
        let router = DraftHandoffRouter(defaults: defaults)
        #expect(!router.hasPendingQuickAdd)
        #expect(defaults.object(forKey: "quickAddHandoffAt") == nil, "过期即删")
    }
}

// MARK: - ③ 交接标记与兜底扫描（`DraftEditStore` 那一半）

@MainActor
struct HandedOffSessionScanTests {

    @Test("markHandedOff 之后能被兜底扫描扫到；没交接的不进名单")
    func onlyHandedOffSessionsAreScanned() {
        let store = DraftEditStore.shared
        let handed = store.open(draft: HandoffFixtures.draft(), audit: HandoffFixtures.audit())
        let plain = store.open(draft: HandoffFixtures.draft(), audit: HandoffFixtures.audit())
        defer { store.close(handed); store.close(plain) }

        #expect(!store.handedOffTokens().contains(handed), "还没交接就不该在名单里")

        store.markHandedOff(handed)
        let tokens = store.handedOffTokens()
        #expect(tokens.contains(handed))
        #expect(!tokens.contains(plain))
    }

    @Test("关掉之后就不在名单里了")
    func closedSessionsLeaveTheScan() {
        let store = DraftEditStore.shared
        let token = store.open(draft: HandoffFixtures.draft(), audit: HandoffFixtures.audit())
        store.markHandedOff(token)
        #expect(store.handedOffTokens().contains(token))

        store.close(token)
        #expect(!store.handedOffTokens().contains(token))
    }
}

// MARK: - ④ 编辑交接槽（成功卡片「修改」→ 打开已入库那一笔；2026-08-30 真机缺陷 #1 的修复面）

/// 为什么值得一个独立小节：修的那颗死按钮正是「三层测试全绿而功能 100% 不可用」
/// 的第二次现形（第一次见文件头）——按钮绑 `OpenURLIntent(paylog://edit…)` 被
/// LinkServices 静默拒掉，typecheck / 单测 / 机检一条都不红。真机那一半
///（openAppWhenRun 有没有把 App 拉起来）这里够不到，但**槽本身**够得到：
/// 写没写上、跨实例读不读得回、TTL、消费幂等 —— 这一半错了，真机怎么修都白搭。
@MainActor
struct EditHandoffSlotTests {

    @Test("写进去 → 换一个 router 实例读回来 —— id 与时刻都在，进程死了也救得回")
    func survivesANewInstance() throws {
        let defaults = HandoffFixtures.isolatedDefaults("edit-survives")
        defer { HandoffFixtures.destroy(defaults) }

        DraftHandoffRouter(defaults: defaults)
            .handOffEditTransaction(id: HandoffFixtures.tokenA)

        let slot = try #require(DraftHandoffRouter(defaults: defaults).editTransactionSlot)
        #expect(slot.transactionID == HandoffFixtures.tokenA)
        #expect(abs(slot.savedAt.timeIntervalSinceNow) < 5, "落槽时刻应当是刚才")
    }

    @Test("后写覆盖先写 —— 同一时刻只有一个编辑对象")
    func laterWriteWins() throws {
        let defaults = HandoffFixtures.isolatedDefaults("edit-overwrite")
        defer { HandoffFixtures.destroy(defaults) }

        let router = DraftHandoffRouter(defaults: defaults)
        router.handOffEditTransaction(id: HandoffFixtures.tokenA)
        router.handOffEditTransaction(id: HandoffFixtures.tokenB)
        #expect(try #require(router.editTransactionSlot).transactionID == HandoffFixtures.tokenB)
        // 同进程快路（`pendingEditAt`）必须跟着每次写槽一起举 —— 它是时间戳不是 id，
        // 重按同一笔也要能再触发 `.onChange`（编辑槽刻意无消费终局性）。
        #expect(router.pendingEditAt != nil, "写槽必须同时举同进程快路的旗")
    }

    @Test("超过 TTL 读回来是 nil，且当场把槽删掉")
    func expiresAndCleansUp() throws {
        let defaults = HandoffFixtures.isolatedDefaults("edit-ttl")
        defer { HandoffFixtures.destroy(defaults) }

        // 与草稿槽同款姿势：直接种一个过期槽，不去 sleep。
        let stale = EditHandoffSlot(transactionID: HandoffFixtures.tokenA,
                                    savedAt: Date().addingTimeInterval(-(DraftHandoffRouter.ttl + 1)))
        defaults.set(try JSONEncoder().encode(stale), forKey: "editTransactionHandoffSlot")

        let router = DraftHandoffRouter(defaults: defaults)
        #expect(router.editTransactionSlot == nil, "过了 TTL 就不该再拿得到")
        #expect(defaults.data(forKey: "editTransactionHandoffSlot") == nil, "过期即删，不留垃圾")
    }

    @Test("消费幂等，且不碰旁边两种槽")
    func consumeIsIdempotentAndScoped() {
        let defaults = HandoffFixtures.isolatedDefaults("edit-consume")
        defer { HandoffFixtures.destroy(defaults) }

        let router = DraftHandoffRouter(defaults: defaults)
        router.handOffEditTransaction(id: HandoffFixtures.tokenA)
        // 旁边同时躺着一份草稿交接和一次 quickAdd —— 消费编辑槽哪个都不许带走。
        router.handOff(token: HandoffFixtures.tokenB, draft: HandoffFixtures.draft())
        router.handOffQuickAdd()

        router.consumeEditTransaction()
        #expect(router.editTransactionSlot == nil)
        router.consumeEditTransaction()   // 第二次没有第二个后果
        #expect(router.editTransactionSlot == nil)
        #expect(router.slot?.token == HandoffFixtures.tokenB, "草稿槽必须原样活着")
        #expect(router.hasPendingQuickAdd, "quickAdd 槽必须原样活着")
    }

    @Test("再按一次「修改」照常重新装填 —— 编辑槽刻意没有草稿槽那条终局性")
    func editSlotCanBeRearmed() throws {
        // 草稿槽的终局性挡的是「同一份未落库草稿弹两张表单 = 存两笔」；
        // 编辑对象早已只有库里那一笔，重开详情页是幂等浏览 —— 用户过十分钟
        // 再按一次「修改」就该再弹一次，⛔ 别把 consumedTokens 那套搬过来。
        let defaults = HandoffFixtures.isolatedDefaults("edit-rearm")
        defer { HandoffFixtures.destroy(defaults) }

        let router = DraftHandoffRouter(defaults: defaults)
        router.handOffEditTransaction(id: HandoffFixtures.tokenA)
        router.consumeEditTransaction()
        router.handOffEditTransaction(id: HandoffFixtures.tokenA)
        #expect(try #require(router.editTransactionSlot).transactionID == HandoffFixtures.tokenA)
    }
}

// MARK: - 交接草稿的线上格式（分类来源那一格）

/// 2026-10-31 v30：`LedgerCategoryEvidence` 挪回只编进 App 的 `LedgerSentenceSchema.swift`（`scripts/ailab` 冻结源码清单要能单独编译），
/// `TransactionDraft` 改存 rawValue（`categoryEvidenceRawValue`）+ `CodingKeys` 把它映射回 JSON 键 `categoryEvidence`。
/// 交接槽里那份 JSON 必须与改前的合成版逐键相同 —— 这里钉着全量键名、那一格的取值，以及改前写下的 JSON 照旧读得出。
@Suite("TransactionDraft 线上格式：categoryEvidence 的键名与取值不变")
struct TransactionDraftWireFormatTests {
    @Test("编码：全量键名与改前合成版一致，分类来源仍写在 categoryEvidence 键下、值是枚举原值")
    func encodesTheSameKeys() throws {
        var draft = TransactionDraft(amount: 12.5, currency: "GBP", merchant: "Pret", categoryName: "Dining")
        draft.categoryWasUserSelected = false
        draft.categoryEvidence = .merchantRule
        draft.location = .init(lat: 51.5, lon: -0.12, name: "Pret")
        draft.cardName = "Visa"
        draft.entryKind = "topUp"
        draft.quantity = 1
        draft.note = "n"
        draft.accountName = "Gym card"
        draft.splitTag = "s"
        draft.taxTag = "t"
        draft.splitNames = ["A"]
        let object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(draft)) as? [String: Any])
        #expect(Set(object.keys) == ["amount", "currency", "merchant", "categoryName", "categoryWasUserSelected", "categoryEvidence",
                                     "date", "location", "cardName", "entryKind", "quantity", "note", "accountName", "splitTag",
                                     "taxTag", "splitNames"])
        #expect(object["categoryEvidence"] as? String == "merchantRule")
        #expect(object["categoryEvidenceRawValue"] == nil)
        let plain = try #require(try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(TransactionDraft(amount: 1, currency: "GBP", merchant: "", categoryName: ""))) as? [String: Any])
        #expect(plain["categoryEvidence"] == nil, "没有分类来源的草稿（OCR / 快捷指令）照旧不写这个键")
    }

    @Test("解码：改前写下的交接 JSON 照旧读得出分类来源；没有这一格 ⇒ nil；往返不变", arguments: ["userText", "merchantRule", "noEvidence"])
    func decodesPreviousPayloads(_ raw: String) throws {
        let previous = #"{"amount":3,"currency":"GBP","merchant":"Tesco","categoryName":"Groceries","categoryEvidence":"\#(raw)","date":0}"#
        let decoded = try JSONDecoder().decode(TransactionDraft.self, from: Data(previous.utf8))
        #expect(decoded.categoryEvidence?.rawValue == raw)
        let again = try JSONDecoder().decode(TransactionDraft.self, from: JSONEncoder().encode(decoded))
        #expect(again.categoryEvidence == decoded.categoryEvidence)
        let legacy = #"{"amount":3,"currency":"GBP","merchant":"Tesco","categoryName":"Groceries","date":0}"#
        #expect(try JSONDecoder().decode(TransactionDraft.self, from: Data(legacy.utf8)).categoryEvidence == nil)
    }
}
