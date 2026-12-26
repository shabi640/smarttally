//
//  AssistantWriteToolsPagesWatch.swift
//  finance · v7 AI 接口批 · 「在手动页面办成 → 回到聊天」的监听（单元 C3；契约 §2.12 末段，接 C1 留的 `expect` / `pagePreviews(matching:)`）
//
//  带去现有页面办的预览（`surface: .page`）登记之后在这里挂一笔：等的是哪个预览、在哪本库、从哪一刻起、怎么细判。
//  用户在那一页按了保存 → 页面自己调引擎、引擎自己记回执（`HistoryEngine.record` 一定 `save` 一次）→ 这里看见新回执：
//  先问存储 `pagePreviews(matching:)`（种类对、对象对、记在登记之后），再过这一笔自己的细判，对上了就记下「这条回执办成了它」、
//  `resolve(id, .approve)` —— 存储把预览标成办成、往那一轮追加一行回执卡、把结果放进 `drainEvents()`。⛔ 这里不写库。
//
//  为什么听 `ModelContext.didSave` 而不是契约写的 `StreetEvents.historyChanged`（实测源码，写进 C3-NOTES ③）：
//  这五个接口要等的写入里，`IOUEngine` / `VaultEngine` / 账单与店的引擎记完回执都**不发** `historyChanged`
//  （发的只有小票写入、贴纸、撤销执行器、掌柜老路几处），听它会漏掉大半；而每一条回执落库都要 `save` 一次，`didSave` 一条不漏。
//  `didSave` 到了先回主线程的下一拍再查（不在别人的 save 回调里读库）。会话编排也可以在每次提交前调一次 `check()` 兜底。
//
//  一条回执只了结一个预览（对得上好几个时取登记最早的那个）；查过的回执记下来不再查。了结了的 / 过期了的预览从这里摘掉。
//  FX-B（复审 R1-5）加的两道：只认「你」记的回执（页上按的）；新建类只认交接条被目标页面取走之后记下的回执（`AssistantPagePrefill.takenAt`）。
//

import Foundation
import SwiftData

@MainActor
final class AssistantPageWatch {

    static let shared = AssistantPageWatch()

    private struct Item {
        let previewID: String
        weak var store: AssistantPreviewStore?
        let context: ModelContext
        let since: Date
        let matches: @MainActor (ChangeRecord, ModelContext) -> Bool
        /// 新建类：交接条的记号（`.some(nil)` = 那一次没放条，永远认不上）；nil = 不要求取走（FX-B · R1-5）。
        let takenBy: UUID??
    }

    private var items: [Item] = []
    private var seen: Set<UUID> = []
    /// 预览 id → 办成它的那条回执（`apply` 里取，拼返回给模型的格）。
    private var landedRecords: [String: UUID] = [:]
    private var observer: NSObjectProtocol?

    init() {}

    /// 挂一笔（`AssistantPageHandoff.run` 登记完调）。第一次挂的时候开始听 `didSave`。
    /// `takenBy`：新建类传交接条的记号（见 `AssistantPagePrefill.stamp`），只认那张条被取走之后的回执；改 / 删已有对象的传 nil。
    func track(_ previewID: String, store: AssistantPreviewStore, context: ModelContext, since: Date,
               matches: @escaping @MainActor (ChangeRecord, ModelContext) -> Bool, takenBy: UUID?? = nil) {
        items.append(Item(previewID: previewID, store: store, context: context, since: since, matches: matches, takenBy: takenBy))
        installIfNeeded()
    }

    /// 这个预览是哪条回执办成的（只在监听了结它的那一刻有：`resolve` 同步跑 `apply`，跑完就清）。
    func landed(_ previewID: String) -> UUID? { landedRecords[previewID] }

    /// 还在等的（单测、排查用）。
    var waitingIDs: [String] { live().map(\.previewID) }

    /// 查一遍：每本库里登记之后的新回执，按时间先后逐条对。
    func check() {
        items = live()
        guard !items.isEmpty else {
            seen = []      // 没人在等：之前查过的回执都早于以后任何一次登记，不用再记
            return
        }
        var contexts: [ObjectIdentifier: ModelContext] = [:]
        for item in items { contexts[ObjectIdentifier(item.context)] = item.context }
        for (key, context) in contexts {
            let pending = items.filter { ObjectIdentifier($0.context) == key }
            guard let since = pending.map(\.since).min() else { continue }
            var descriptor = FetchDescriptor<ChangeRecord>(predicate: #Predicate { $0.at >= since },
                                                           sortBy: [SortDescriptor(\.at)])
            descriptor.fetchLimit = 200
            let records = (try? context.fetch(descriptor)) ?? []
            for record in records where !seen.contains(record.id) {
                seen.insert(record.id)
                resolveFirst(record, context: context)
            }
        }
        items = live()
    }

    /// 清掉全部（单测）。
    func reset() {
        items = []
        seen = []
        landedRecords = [:]
    }

    // MARK: - 内部

    private func resolveFirst(_ record: ChangeRecord, context: ModelContext) {
        // 页上按的回执是「你」做的；掌柜 / 自动记的（例：聊天里草稿卡付的还款、固定账单自动打的）不是在那一页办成的（FX-B · R1-5 场景 B）。
        guard record.actor == ChangeActor.me.rawValue else { return }
        for item in live() where item.context === context {
            guard let store = item.store, store.pagePreviews(matching: record).contains(item.previewID),
                  AssistantPageWatch.takenInTime(item, record), item.matches(record, context) else { continue }
            landedRecords[item.previewID] = record.id
            store.resolve(item.previewID, .approve, now: store.clock())
            landedRecords[item.previewID] = nil
            return
        }
    }

    /// 新建类：交接条被取走过、回执记在取走之后（R1-5）。不要求取走的一律放行。
    private static func takenInTime(_ item: Item, _ record: ChangeRecord) -> Bool {
        guard let takenBy = item.takenBy else { return true }
        guard let token = takenBy, let at = AssistantPagePrefill.takenAt(token) else { return false }
        return record.at >= at
    }

    /// 还在等的：存储还在、预览还没了结。
    private func live() -> [Item] {
        items.filter { item in
            guard let store = item.store else { return false }
            return store.outcome(item.previewID) == nil && store.pendingIDs.contains(item.previewID)
        }
    }

    private func installIfNeeded() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { _ in
            Task { @MainActor in AssistantPageWatch.shared.check() }
        }
    }
}
