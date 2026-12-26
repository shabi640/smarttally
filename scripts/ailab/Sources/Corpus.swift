//
//  Corpus.swift — 语料与期望值的读取
//
//  ⭐ **语料与期望值分离，且都进仓**：句子是纯合成中文（零隐私，可以放心 commit），
//  期望值写在同一个 JSON 里，判分器（Probes.swift）不认识任何一句具体的话。
//  于是后续轮次往 JSON 里追加 case **不需要动 Swift**。
//
//  ⭐ **held-out 纪律**（R-C 起）：`split` 字段把语料切成 `dev` 与 `heldout` 两半。
//  对着语料调出来的数字是假的 —— 调表只许看 `dev`，`heldout` 那部分**不许对着调**，
//  报告里两个数分开印。⛔ 谁把一句 heldout 改成 dev 来「让数字好看」，就等于把这道门关了。
//

import Foundation

// MARK: - 配置 delta 语料

struct DeltaCase: Decodable {
    let id: String
    /// `CapabilityKey` 的 rawValue —— 决定挂哪一套窄 schema。
    let capability: String
    /// explicit / inference / multi / gap —— 判分时分档汇总。
    let kind: String
    let text: String
    /// 字段名（`CapabilityField.rawValue`）→ 期望值。**没写的字段 = 期望 nil**。
    let expect: [String: String]
    /// ⭐⭐ **集合型那一格的期望值**（2026-09-02 波 5 收账批）。
    ///
    /// ⚠️⚠️ 它 ⛔ 不能并进 `expect` —— 那一格是 `[String: String]`，而集合型那一格
    /// 由 `AssistantDeltaSchema.decodeLists` 取（`decode` 对 `.runtimeSet` 明写 `continue`）。
    /// 波 5 之前**评测台在结构上量不到它**：`Probes.extractDelta` 一次 `decodeLists`
    /// 都没调 ⇒ `values["countedCategories"]` 恒 nil，非空期望恒 FAIL、
    /// golden 上还会印成「模型没填」（而模型可能填对了）。
    /// ⚠️ 顺序**敏感**：`decodeLists` 保的就是模型给的顺序，而落库那一侧
    /// （`TallySelection`）也按首次出现去重 —— 顺序在这条链路上是有意义的。
    let expectLists: [String: [String]]?
    let split: String?
    let note: String?

    /// zh / en / fr / de / es / pt。没写 = 按字符猜（只猜得出中英，见 `Lab.language`）。
    let lang: String?

    var isHeldOut: Bool { split == "heldout" }
}

struct DeterminismSpec: Decodable {
    let caseId: String
    let repeats: Int
}

struct StatelessTurn: Decodable {
    let capability: String
    let text: String
}

struct StatelessSpec: Decodable {
    let turns: [StatelessTurn]
}

struct DeltaCorpus: Decodable {
    let cases: [DeltaCase]
    /// `.runtime` 那几格的取值域。Mac 上没有库，所以由语料供给 ——
    /// ⚠️ 真机上这份来自 `CapabilityRegistry.entityOptions`，两边**形态相同、内容不同**。
    let vocabulary: [String: [String]]
    /// 日期解析的锚点（yyyy-MM-dd）。⚠️ **必须钉死在语料里**：
    /// 读 `Date()` 会让 prompt 每天变一次，golden 天天假红。
    let today: String
    let determinism: DeterminismSpec
    let statelessTurns: StatelessSpec
}

// MARK: - 域外语料

struct OutOfScopeSentence: Decodable {
    let id: String
    let text: String
}

struct OutOfScopeCorpus: Decodable {
    let sentences: [OutOfScopeSentence]
    /// P2-B 拿哪一套窄 schema 去数「域外输入下模型凭空填了几格」。
    let deltaCapability: String
}

// MARK: - 意图路由语料

struct IntentCase: Decodable {
    let id: String
    /// log / query / edit / configure / teach / outOfScope
    let verb: String
    let text: String
    let split: String?
    /// zh / en / fr / de / es / pt。没写 = 按字符猜（只猜得出中英，见 `Lab.language`）。
    let lang: String?

    var isHeldOut: Bool { split == "heldout" }
}

struct IntentCorpus: Decodable {
    let cases: [IntentCase]
}

// MARK: - 能力路由语料（P6）

struct CapabilityCase: Decodable {
    let id: String
    /// 期望落到的 `CapabilityKey.rawValue`。
    let capability: String
    let text: String
    let split: String?

    /// zh / en / fr / de / es / pt。没写 = 按字符猜（只猜得出中英，见 `Lab.language`）。
    let lang: String?

    var isHeldOut: Bool { split == "heldout" }
}

struct CapabilityCorpus: Decodable {
    let cases: [CapabilityCase]
    /// 候选全集（真机上是 `CapabilityKey.allCases` 去掉 featureGuide）。
    let allKeys: [String]
}

// MARK: - 查询参数语料（P7）

/// 一句查询的期望值。**没写的字段 = 期望 nil**（与 `DeltaCase.expect` 同一条约定）。
/// `refusal` 非空 = 期望这句话被**代码侧拒绝边界**当场拒掉（零模型调用）。
struct LedgerQueryExpectation: Decodable {
    let aggregate: String?
    let period: String?
    let category: String?
    let currency: String?
    let merchant: String?
    /// 档位维（R-M0 两维之一，`LedgerQueryKind` 的 rawValue）。没写 = 期望 nil。
    let kind: String?
    /// 结清维（`outstanding` / `settled`）。没写 = 期望 nil。
    let settleState: String?
    /// 账户维（2026-09-02 波 3 · B3-04）。没写 = 期望 nil。
    /// ⚠️ 它**只有代码先验这一条路**（schema 里没有这一格）—— 收编进判分之后，
    /// 「凭空读出一张卡」这种失败自动被**每一条既有语料**覆盖到
    /// （同 R-M4 收编 kind/settleState、W3 收编 amountRange 的姿势）。
    let account: String?
    /// 金额区间的**规范串**（`">100"` / `">=20,<=50"` / `"<50"`，见 `LedgerQuery.amountTag`）。
    /// 没写 = 期望 nil。⭐ 刻意写成一格字符串而不是四格（值 × 含不含端点 × 两侧）：
    /// 端点那一半是判据的一半，摊成四格之后语料里没人看得出「>100」和「>=100」的差别。
    let amountRange: String?
    let refusal: String?
}

struct LedgerQueryCase: Decodable {
    let id: String
    /// explicit / inference / refuse —— 判分时分档汇总。
    let kind: String
    let text: String
    let expect: LedgerQueryExpectation
    let split: String?
    let note: String?

    /// zh / en / fr / de / es / pt。没写 = 按字符猜（只猜得出中英，见 `Lab.language`）。
    let lang: String?

    var isHeldOut: Bool { split == "heldout" }
}

struct LedgerQueryCorpus: Decodable {
    let cases: [LedgerQueryCase]
    /// `.runtime` 那两格的取值域（分类名 / 币种候选）。真机上来自库，这里由语料供给。
    let vocabulary: [String: [String]]
    /// prompt 的「今天」锚点。⚠️ 钉死在语料里 —— 读 `Date()` 会让 golden 天天假红。
    let today: String
}

// MARK: - 批量操作语料（P8）

/// 一句批量请求的期望值。**没写的字段 = 期望 nil**（与 `DeltaCase.expect` 同一条约定）。
/// `refusal` 非空 = 期望这句话被拒（代码侧词表拒，或参数落定后被 `unsupported` 拒）。
struct LedgerEditExpectation: Decodable {
    let action: String?
    let period: String?
    let merchant: String?
    let category: String?
    let targetCategory: String?
    /// 档位筛选维（R-M0）。没写 = 期望 nil。
    let kind: String?
    /// 账户筛选维（R-M0）。没写 = 期望 nil。
    let account: String?
    /// `.setKind` 的目标档。没写 = 期望 nil。
    let targetKind: String?
    /// `.setAccount` 的目标名。没写 = 期望 nil。
    let targetAccount: String?
    /// `.setAccount` 的「清空」档。没写 = 期望 false。
    let clearsAccount: Bool?
    /// 筛选维「一张卡都没归」（波 3 · B3-04）。没写 = 期望 false。
    let accountIsEmpty: Bool?
    /// `.setSplit` 的目标方向（波 3 · B3-02）。没写 = 期望 nil。
    let targetSplit: Bool?
    /// `.setTaxTag` 的目标方向（波 3 · B3-03）。没写 = 期望 nil。
    let targetTaxTag: Bool?
    /// 期望「用户自己说了所有账」那一格为真。
    let everything: Bool?
    /// 金额区间的规范串（同查动词那一格，`LedgerEditRequest.amountTag`）。没写 = 期望 nil。
    let amountRange: String?
    let refusal: String?
}

struct LedgerEditCase: Decodable {
    let id: String
    /// explicit / inference / everything / refuse / oos —— 判分时分档汇总。
    let kind: String
    let text: String
    let expect: LedgerEditExpectation
    let split: String?
    let note: String?

    /// zh / en / fr / de / es / pt。没写 = 按字符猜（只猜得出中英，见 `Lab.language`）。
    let lang: String?

    var isHeldOut: Bool { split == "heldout" }
}

struct LedgerEditCorpus: Decodable {
    let cases: [LedgerEditCase]
    /// `.runtime` 那一格的取值域（分类名）。真机上来自库，这里由语料供给。
    let vocabulary: [String: [String]]
    /// prompt 的「今天」锚点。⚠️ 钉死在语料里 —— 读 `Date()` 会让 golden 天天假红。
    let today: String
}

// MARK: - 一句话记账语料（P9）

/// 一句话的期望值。**没写的字段 = 期望 nil**（与前几组同一条约定）。
///
/// ⚠️ `amount` 是**字符串**而不是数字：JSON 的浮点在不同解码器上会给出
/// `12.4` / `12.400000000000001` 这类差别，而 golden 是逐字节比的 ——
/// 语料里写死一个串、判分时按串比，这一格才不会某天自己变红。
struct LedgerSentenceExpectation: Decodable {
    let merchant: String?
    let amount: String?
    let currency: String?
    /// `LedgerSentenceDay.token`（today / daysAgo:N / lastWeekday:N / recentWeekday:N）。
    let day: String?
    let daySaid: Bool?
    /// ⚠️⚠️ **写了才判、不写不判**（与本文件其余「没写 = 期望 nil」的约定**刻意相反**）。
    /// 理由是这一格的裁定与查动词那边正相反：R-D 给分类加了一道「用户多说了一个词吗」
    /// 的闸，因为一个凭空的过滤维度会把答案静默砍掉一半；而在记账链路上，分类
    /// **印在草稿卡上、再印在表单的 chip 条上，点一下就换掉**，猜对时省的正是用户
    /// 最不想做的那一步。所以这里刻意不加闸 —— 于是「没有分类信号的句子被填了一个分类」
    /// 是一件**要量、但不判红**的事，它走 `noCategorySignal` 那个计数，⛔ 不走判分。
    let category: String?
    /// 这句话里**没有任何分类线索**。写 true 的 case 会进「无信号却填了分类」那个计数。
    let noCategorySignal: Bool?
    /// 资金流动档位（R-M4，`LedgerQueryKind` 的 rawValue；**代码侧词表**的产物）。
    /// **没写 = 期望 nil**（普通消费）—— 与本文件其余字段同一条约定。
    /// ⚠️ 字段名刻意叫 `entryKind`：case 级的 `kind` 是「这条语料属于哪一族」，两者无关。
    let entryKind: String?
    // MARK: 波 3 的四格（2026-09-02 · B3-01…B3-04）
    //
    // ⚠️ **全部「没写 = 期望 nil / false」**（与 `category` 那一格刻意相反 —— 那一格的
    //    「猜错也无害」在这四格上都不成立：它们跟着落库）。⇒ 「凭空切出一段备注」
    //    「凭空打一个共享标 / 税务标」「凭空挑一张卡」这四种失败**自动被每一条既有语料
    //    覆盖到**（同 R-M4 收编 entryKind、W3 收编 amountRange 的姿势）。
    /// 备注（`LedgerSentenceRules.notePrior` 切出来的那一段，逐字比）。
    let note: String?
    /// 共享标。没写 = 期望 false。
    let shared: Bool?
    /// 税务标。没写 = 期望 false。
    let taxRelevant: Bool?
    /// 储值账户名（活名单里那个拼写）。没写 = 期望 nil。
    let account: String?
    let refusal: String?
}

struct LedgerSentenceCase: Decodable {
    let id: String
    /// explicit / inference / date / missing / refuse / oos —— 判分时分档汇总。
    let kind: String
    let text: String
    let expect: LedgerSentenceExpectation
    let split: String?
    let note: String?

    /// zh / en / fr / de / es / pt。没写 = 按字符猜（只猜得出中英，见 `Lab.language`）。
    let lang: String?

    var isHeldOut: Bool { split == "heldout" }
}

struct LedgerSentenceCorpus: Decodable {
    let cases: [LedgerSentenceCase]
    /// `.runtime` 那一格的取值域（分类名）+ 币种候选。真机上来自库，这里由语料供给。
    let vocabulary: [String: [String]]
    /// ⚠️ 这一格只给**判分**用（把 `day` 档折成一个真日期不需要它，token 比对就够了）。
    /// 留着是为了与前几组语料同形，且哪天要断言真日期时不必再改 schema。
    let today: String
}

// MARK: - 多轮语料（P10）

/// 一段对话里的一句。**没写的期望 = 不判**（与前几组「没写 = 期望 nil」的约定不同 ——
/// 这里每一格断言的是不同的东西，写了才判是唯一说得通的读法）。
struct ThreadTurn: Decodable {
    let text: String
    /// 期望的多轮裁定（`AssistantFollowUp.canonical`，如 `slotValue(budgetAmount=800)`）。
    /// ⚠️ 挂起为空时这一格必然是 `fresh` —— 那种句子写不写都行。
    let expectFollow: String?
    /// 这一句被判成新话题之后，**生产路由**该给出的动词（`AssistantRoute` 的 label）。
    /// ⭐ 弃挂起的负例靠它才算数：不只是「丢了挂起」，还要**真的落到新话题上**。
    let expectRoute: String?
    /// 配动词那一跳该落到哪条能力（`CapabilityKey.rawValue`）。
    let expectCapability: String?
    /// 单格窄 schema 那一跳（`slotNarrow` / 商户补丁）该抽出什么。
    let expectValue: String?
    /// 补丁打上去之后草稿该长什么样（`Probes.render(draft:)` 的产物）。
    let expectDraft: String?
    /// 这一句之后状态机该挂着什么（`AssistantPending.label`，`none` = 没有挂起）。
    /// ⚠️ **由语料声明**：真正的挂起是从「这一轮的结局」推出来的，而结局里有一半
    /// （能力的 `preview` 落不落得下来）在 Mac 上编不动 —— 那一半由 financeTests 钉。
    let pendingAfter: String
}

/// 一段两三句的对话。
struct ThreadCase: Decodable {
    let id: String
    /// slot / card / draft / drop —— 判分时分档汇总。⭐ `drop` = 换话题弃挂起的负例。
    let kind: String
    /// 这段对话从什么状态开始（`AssistantPending.label`，`none` = 从零开始）。
    let start: String
    /// `start` 含 `card:draft` 时那份草稿的初值。
    let draft: ThreadDraftSeed?
    let turns: [ThreadTurn]
    let split: String?
    let note: String?

    /// zh / en / fr / de / es / pt。没写 = 按字符猜（只猜得出中英，见 `Lab.language`）。
    let lang: String?

    var isHeldOut: Bool { split == "heldout" }
}

/// 语料里那份草稿的初值。⚠️ 金额写成**字符串**（理由同 `LedgerSentenceExpectation.amount`：
/// JSON 浮点在不同解码器上会给出不同字面，而 golden 是逐字节比的）。
struct ThreadDraftSeed: Decodable {
    let merchant: String?
    let amount: String?
    let currency: String
    /// `LedgerSentenceDay.token`（today / daysAgo:N / …）。
    let day: String?
    let daySaid: Bool?
    let category: String?
}

struct ThreadCorpus: Decodable {
    let cases: [ThreadCase]
    /// 库里的分类名（草稿补丁那一格的词表）+ 币种候选。真机上来自库，这里由语料供给。
    let vocabulary: [String: [String]]
    /// prompt 的「今天」锚点。⚠️ 钉死在语料里 —— 读 `Date()` 会让 golden 天天假红。
    let today: String
}

// MARK: - 载入

enum CorpusLoader {
    static func load<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(T.self, from: data)
    }
}
