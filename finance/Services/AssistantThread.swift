//
//  AssistantThread.swift
//  finance
//
//  **有界多轮对话的状态机** —— 「上一句话只说了一半」这件事住在这里。
//
//  读之前先读这五条，它们是这个文件全部的形状来源：
//
//  ⭐⭐ ① **状态在代码里，模型每轮无状态。** ⛔ 这里不做自由聊天、⛔ 不给模型对话历史
//     （R-A P3 / AFM 2 / 旧宽 schema 第 5 轮撑爆 4096 是历史测量；当前 AFM 3 P3
//     5/5 EQUIVALENT；Core 4096、Core Advanced 8192，后者单跳实测最大 879 token）。
//     多轮的实现是：这个状态机记住「挂起的那一件事」，
//     下一句话进来时**把挂起上下文拼进 prompt 重建**，模型照旧是一次性的无状态调用。
//
//  ⭐⭐ ② **多轮只改「听懂」，不改「执行」。** 一切落库照旧过确认卡 / 确认表单，
//     撤销 / 回执 / 操作流水一个字节都没动（FoundationModels AUR 把 finance 列为
//     high-risk domain，「无人监督的重大影响决定」是禁的 —— 这是协议义务）。
//     所以这个文件的出口只有一种东西：**这一句话该怎么读**（`AssistantFollowUp`），
//     ⛔ 它不写库、不发起模型调用、不认识任何一个 SwiftUI 类型。
//
//  ⭐ ③ **挂起只有一层，⛔ 不嵌套。** `pending` 是一个 Optional，不是一个栈。
//     用户在等着回答 A 的时候提起了 B —— 正确的行为是**丢掉 A、开始 B**，
//     ⛔ 不是把 A 压栈等 B 完了再问回来。一个会自己想起三分钟前那句话的助手，
//     用户没有任何办法预测它下一句要干什么。
//
//  ⭐ ④ **换话题即弃挂起，判据在代码侧。** 判据是一张**话题词表**（`topics`）：
//     这一句话点名了另一件事（预算 / 币种 / 规则 / 模块……）就是新话题，当场丢挂起。
//     ⛔ 别把这件事交给模型 —— 它与 R-A P2 的结论同构：没有有效信号时模型按枚举
//     位置选，而「要不要接着上一句」恰恰是最没有信号的一道题。
//
//  ⚠️ ⑤ **这个文件刻意不依赖 App 的任何东西**（只 Foundation）：`scripts/ailab`
//     的评测台**直接编译这份源码**（run.sh 把它一起喂给 swiftc，⛔ 不 cp、不复刻）。
//     所以：⛔ 这里不许出现 `L()`（拒绝话术在 `SmartSettingsView` 里渲染）、
//     不许 import SwiftUI/SwiftData、不许引用 `CapabilityKey` / `CapabilityField`
//     （它们在这里是 **String rawValue**，会红的读者在 `AssistantThreadTests`：
//     表里每个串都必须是一个真的 `CapabilityKey`，且每条能力都要有话题归属）。
//
//  ⚠️ 失败方向是刻意选的：**宁可把一句跟进读成新话题，不可把一句新话题读成跟进。**
//     前者的落点是「照常走路由」（今天的行为，用户看得见结果）；后者的落点是
//     「用一句关于别的事的话，去改一张他已经不在看的卡」——那是静默做错事。
//     下面每一道闸（话题闸、残余闸、值闸）都朝这个方向倾斜。
//

import Foundation

// MARK: - 1. 挂起的那一件事（⛔ 一层，不嵌套）

/// 上一轮摆出来的那张卡。**下一句话可能在指着它说话。**
enum AssistantPendingCard: Equatable, Sendable {
    /// 「配」的确认卡（`CapabilityKey.rawValue`）。⚠️ 只有**单格能力**支持「改成 X」——
    /// 多格能力（周期账那几条）从一格值重算不出一份 plan，落到只认「不要了」。
    case config(capability: String)
    /// 「记」的草稿卡。⭐ 它带着草稿本身：逐句 delta 补丁打在这份值上。
    case logDraft(LedgerSentenceDraft)
    /// 已落库的回执（`AssistantActionRecord.key`，可能是能力键也可能是
    /// `bulkLedgerEdit` / `ledgerEntryLog` 那两个非注册表键）。⭐ 「撤销刚才那个」指的是它。
    case receipt(key: String)
    /// 查询结果卡 / 批量卡 / 功能目录卡。**只认「不要了」**，⛔ 不认值修改
    /// （它们身上没有一格「值」可以被一句话改掉）。
    case opaque
}

/// 记账草稿上**问过一句、等着下一句来填**的那一格（2026-09-20）。
/// ⭐ 今天只有一格；`field` 是为将来留的（归属那一问若要做成第二问，这里加一个 case 就够）。
enum LedgerDraftSlot: String, Equatable, Sendable, CaseIterable {
    /// 「这笔分给谁？」—— 下一句是一份名单（`LedgerSentenceRules.splitNames` 切）。
    case splitNames
}

/// 状态机持有的**唯一**一件挂起的事。
enum AssistantPending: Equatable, Sendable {
    /// 缺槽追问：能力已经定了、缺一格值，屏幕上刚问过「改成多少」。
    /// - capability: `CapabilityKey.rawValue`
    /// - field: `CapabilityField.rawValue`
    case slot(capability: String, field: String)
    /// 上一张卡还在屏幕上。
    case card(AssistantPendingCard)
    /// 草稿卡在屏上，**并且**刚问过一句草稿上的某一格（今天只有「这笔分给谁？」）。
    ///
    /// ⛔ **别复用 `.slot`**：那两个串逐字是 `CapabilityKey.rawValue` / `CapabilityField.rawValue`
    ///   （上面那块碑），而 App 侧三处消费点都**直接建枚举**、解不出就 `clearThread()` ——
    ///   塞一条假能力键进去会当场静默落回新话题（整句去路由 ⇒ 域外），外加
    ///   `everyCapabilityHasATopic` 与 `check-capability-registry.py` 两个会红的读者。
    /// ⛔ 也别加进 `LedgerSentenceField`：那个枚举同时是 `draftFieldMarkers` 的键，
    ///   而那张表的词会进**残余闸的剪除表** —— 加一格等于全局改剪刀。
    /// ⚠️ 挂起只有一层、⛔ 不嵌套：两问就是两次**覆盖**。
    /// ⭐ 它是 `.card(.logDraft)` 的**超集**：草稿卡原来接得住的每一句照旧接得住（见 `follow`）。
    /// ⚠️ **存的时候照原样存**，读的时候有两道投影（2026-09-21，⛔ 别在写侧各判一遍）：
    ///   · AA 计算器模块此刻关着 ⇒ App 侧在**听的那一刻**按 `.card(.logDraft)` 听
    ///     （`AssistantThread.listening(aaSplitOn:)`）；
    ///   · 这一档自己的答话**不随 TTL 过期**（`AssistantThread.outlivesTTL`）。
    case draftSlot(field: LedgerDraftSlot, draft: LedgerSentenceDraft)

    /// 挂起的**结构名**。⭐ 全部是技术标识符（能力键 / 卡的形态），**零用户数据** ——
    /// 所以它可以直接进 `LedgerDiagnostics`，⛔ 而草稿里的商户名与金额永远不进。
    /// ⚠️ 人名比商户名更是用户数据 —— `.draftSlot` 的 draft 那一半一个字都不进这个串。
    var label: String {
        switch self {
        case .slot(let capability, let field):
            return "slot:\(capability).\(field)"
        // ⭐ 两段式 `draftSlot:…`，⛔ 不是三段式 `card:draft:names`：评测台的 `pendingFrom`
        //   对 `card:draft` 那一支按段数把关，三段式会被静默解成普通草稿卡挂起。
        case .draftSlot(let field, _):
            return "draftSlot:\(field.rawValue)"
        case .card(.config(let capability)):
            return "card:config:\(capability)"
        case .card(.logDraft):
            return "card:draft"
        case .card(.receipt(let key)):
            return "card:receipt:\(key)"
        case .card(.opaque):
            return "card:opaque"
        }
    }
}

// MARK: - 2. 一份草稿补丁

/// 「日期改昨天」「分类换咖啡」「改成 900」逐句打在草稿上的那一小片。
///
/// ⭐ **金额 / 日期 / 档位仍然全部代码解析**（`LedgerSentenceRules`，⛔ 模型一个字都不给）：
/// 多轮改的是「听懂哪一格」，⛔ 不是把已经关死的门重新打开。
/// 商户那一格是唯一的例外 —— 它是自由文本，走**单格窄 schema** 再抽一次
/// （`merchantNeedsModel`），落地照旧过 `LedgerSentenceRules.sanitizedMerchant` 的五道闸。
struct AssistantDraftPatch: Equatable, Sendable {
    /// 金额的**原样 token**（⛔ 不是 Double —— 落地仍走 `AmountFieldText.parse`，
    /// 全 App 唯一一份「输入框里那串字怎么读回一个数」）。
    var amountToken: String?
    var day: LedgerSentenceDay?
    var category: String?
    var kind: LedgerQueryKind?
    /// 「店名改成 X」：这一格要走单格窄 schema 再抽一次。
    var merchantNeedsModel: Bool = false
    /// 明确更正头之后原样切出的新店名，仍过同一商户闸。
    var merchant: String?

    // ⚠️⚠️ **波 3（2026-09-02）给草稿加了四格，而这份补丁一格都没跟着加 —— 这是刻意的。**
    //    `note` / `shared` / `taxRelevant` / `accountName` 的**唯一**产出口是
    //    `LedgerSentenceRules.resolve`（切段 / 两张布尔词表 / 活名单），
    //    而多轮这一层改的是「上一张卡的哪一格」——⛔ 给它们各开一个补丁格等于
    //    把同一份判据写第二遍（`LedgerSentenceField` 也得跟着长出四个 case，
    //    而那个枚举同时是草稿卡「缺的那几格」那张表的键）。
    //    ⇒ 今天要改这四格，走的是**确认表单**那条路（每一格在表单上都改得动，
    //    这正是「AI 写下的一切可见/可编辑/可删除」那条铁律要的东西）。
    //    ⛔ 别在这里补一个「备注改成 X」——真要做，那是一次带 `LedgerSentenceField`
    //    契约变更的独立投资，不是顺手加一格。
    //    ⭐ **2026-09-21 补一句，这四格的写入口仍然只有 `resolve` 一处**：`applied(to:)`
    //    今天多读了一格 `shared`，但它只**读**（拿来决定档位那一格要不要落），
    //    ⛔ 一次都不写 —— 一句跟进的话仍然打不开共享标、也改不动名单。

    var isEmpty: Bool {
        amountToken == nil && day == nil && category == nil && kind == nil && !merchantNeedsModel && merchant == nil
    }

    /// 补丁动了哪几格。⭐ **只有格子名，没有值** —— 它进日志（`LedgerDiagnostics`
    /// 的隐私纪律：⛔ 不记金额与商户名）。带值的那一份在 `detail`（只给评测台）。
    var touched: [String] {
        var out: [String] = []
        if amountToken != nil { out.append("amount") }
        if day != nil { out.append("day") }
        if category != nil { out.append("category") }
        if kind != nil { out.append("kind") }
        if merchantNeedsModel || merchant != nil { out.append("merchant") }
        return out
    }

    /// 带值的一行。⚠️ **只给评测台**（语料是合成句）——⛔ 别把它写进日志。
    var detail: String {
        var out: [String] = []
        if let amountToken { out.append("amount=\(amountToken)") }
        if let day { out.append("day=\(day.token)") }
        if let category { out.append("category=\(category)") }
        if let kind { out.append("kind=\(kind.rawValue)") }
        if let merchant { out.append("merchant=\(merchant)") }
        else if merchantNeedsModel { out.append("merchant=<narrow>") }
        return out.joined(separator: ",")
    }

    /// 打在一份草稿上。⚠️ **只动 patch 说了的那几格**（同 `FieldEdit` 那条碑：
    /// 「这次不关心」与「用户清空了」不是一回事）。
    /// ⚠️ 金额跟着 `amountCandidateCount = 1` 一起落 —— 那一格是 `unsupported` 的判据，
    /// 留着旧值会让一张改过金额的草稿卡继续报「一句话里好几笔」。
    ///
    /// ## ⭐⭐ 唯一的例外：档位那一格守 `LedgerSentenceDraft.kindAllowsShare`（2026-09-21，§7-103 ⑥）
    ///
    /// 「我垫了 110 镑羽毛球场地费，AA」→ 粘名单 →**再补一句「借出」**。修前这一句
    /// 照打，造出「借贷档 + 共享 + 名单」这张自相矛盾的草稿（本机探针实测：等名单 /
    /// 已读到名单两档 ×「借出 / 欠我 / owes me / lent / 改成借出」全部如此）。
    ///
    /// **今天的裁定是「AA 赢」**：草稿已经说了 AA（`shared`）时，把档位打成借贷的那一格
    /// **不生效** —— 档位保持补丁前的值，`shared` 与 `splitNames` 原样留着。
    ///  · ⭐ 与一句话合成**同向**：本机实测 `resolve("我垫了 110 镑羽毛球场地费，AA，借出")`
    ///    落的是**垫付 + 共享**（「垫」先命中）—— 两句式落成「整笔借给商户格那个名字」
    ///    才是与合成句背道而驰的那一边；
    ///  · ⭐ 有名单时那几个词正是 AA 桥逐人写下的东西（每人一行「借出」），
    ///    「整笔借给场地」几乎没人想要，而它**不可逆**：`shared` 结构上打不开
    ///    （见上面「波 3 四格」那块碑），名单一摘就只能取消后把原句重说一遍。
    /// ⚠️ **代价（如实记）**：一张已经说了 AA 的草稿，⛔ **没法靠一句「借出」改成借贷档** ——
    ///   要改就按「取消」、把原句重说一遍（那一句走 `resolve`，不进这里）。
    /// ⚠️ 「不是借出」这类**否定句**照旧落成 `kind = .loan` 的补丁（`kind(for:)` 不认否定，
    ///   本机探针实测）。AA 赢之后它至少不再抹名单了，但它仍然读反了 —— 那是另一案。
    /// ⛔ **别推广到别的档位**：「是报销 / 这是充值 / 存入」照旧改得动档位、名单照留
    ///   （一笔 AA 的垫付既进月合计也进分摊小结，两者本来就同时成立）。
    /// ⛔ 别改成「借出赢」（摘掉 `shared` / `splitNames`）：那是对用户亲手贴进来的名单
    ///   做一次**不可逆删除**，两名验伪者各自独立报出。
    func applied(to draft: LedgerSentenceDraft) -> LedgerSentenceDraft {
        var out = draft
        if let merchant { out.merchant = merchant }
        if let amountToken {
            out.amountToken = amountToken
            // ⭐ 2026-09-06：走句子链路唯一那份金额口径（`LedgerSentenceRules.amountValue`：千分位 / k / 万 /
            //    中文数词都认），⛔ 不再直接 `AmountFieldText.parse`（「2k」会读成 2、「1,200」读成 1.2）。
            out.amount = LedgerSentenceRules.amountValue(amountToken)
            out.amountCandidateCount = 1
            out.quotesUnitPrice = false   // B097 ⑦：补丁给的是一个新的总价（碑在 `LedgerSentenceDraft.quotesUnitPrice`）
        }
        if let day {
            out.day = day
            out.daySaid = true
        }
        if let category {
            out.category = category
            out.categoryWasUserSelected = true
            out.categoryEvidence = .userText
        }
        if let kind { out.kind = kind }
        // ⭐ 判**产物**、⛔ 不判「这份补丁说了借出」：不管哪一格被补，交出去的草稿都守
        //   「共享标与借贷档不同框」这条不变量（整段理由在上面那块碑上）。
        if out.shared, !LedgerSentenceDraft.kindAllowsShare(out.kind) { out.kind = draft.kind }
        return out
    }
}

// MARK: - 3. 一次多轮裁定的结论

/// **这一句话该怎么读。** ⛔ 它不说「该回什么话」（话术在 UI 层）。
enum AssistantFollowUp: Equatable, Sendable {
    /// 这一句是**新话题** —— 挂起作废，照常走路由（今天的行为）。
    case fresh
    /// 这一句在填挂起那一格，**值已经由代码读出来了**（零模型调用）。
    case slotValue(field: String, value: String)
    /// 这一句在填挂起那一格，但值是自由文本 / 封闭词表 —— 走**单格窄 schema** 再抽一次。
    case slotNarrow(field: String)
    /// 这一句在改上一张确认卡的那一格（值已由代码读出来）。
    case cardValue(capability: String, field: String, value: String)
    /// 同上，但值要走单格窄 schema。
    case cardNarrow(capability: String, field: String)
    /// 这一句在改上一张草稿卡。
    case draftPatch(AssistantDraftPatch)
    /// 这一句是「这笔分给谁？」的答话 —— 一份名单（`LedgerSentenceRules.splitNames` 切，零模型调用）。
    /// ⭐ 必须是 `[String]` 而**不是**一个分隔符拼起来的串：`AASplitSheet` 人名行那条碑
    ///   「一人一格 —— 一格逗号分隔的自由文本会把分隔符猜测塞进人名里」说的就是这件事。
    ///
    /// ⚠️⚠️ **空数组 = 用户不给名单**（2026-09-21，§7-103 ④）。⛔ 别读成「一份零人的名单」：
    ///  · **来源**只有一处 —— 问句在场时的回绝（`splitNamesNonAnswers` 截下的一整句，
    ///    以及同一档上的「不用了 / 算了 / 取消 / 撤销」）；切段器**吐不出** `[]`
    ///    （`splitNames` 的 `parts.isEmpty` 那一道 guard 整份回 nil）⇒ 两者不会混淆；
    ///  · **落点**是草稿那一格记 `[]`：撤问句、卡留着、**零写入**，挂起仍在等名单那一档
    ///    （「稍等」之后再贴名单照收）；
    ///  · **交接**那一刻折回 nil（`LedgerSentenceDraft.transactionDraft`）——
    ///    `[]` 只是助手页上「这一问答过了」的记号，⛔ 不出这一页。
    case draftNames([String])
    /// 「稍等，我去拿名单」（2026-09-21）——**问句留在屏上**，同一张卡重摆到用户这句回话下面。
    /// ⭐ 与 `.draftNames([])` 的差别是**屏幕说什么**：回绝要把问句撤下去（再问一遍等于没听见），
    ///   而这一句是承诺，撤了问句用户回头就找不到该往哪儿贴。两者都**零写入**。
    /// ⚠️ 规则层只在挂起是 `.draftSlot(.splitNames, _)` 时给它（名单读没读到都给）。
    case draftNamesLater
    /// 「不要了 / 算了」——把上一张卡撤下去，⛔ 什么都不落库。
    /// ⚠️ **等名单那一档、问句还在场时规则层⛔ 不给它**：那一句回绝的是这一问（邀请不是闸），
    ///   落点是 `.draftNames([])` —— 撤问句、卡留着。要撤整张卡，再说一次或按卡上那颗「取消」。
    case dismiss
    /// 「撤销刚才那个」——指着**已落库的那一条回执**说的，走既有撤销通道。
    case undo(key: String)
    /// 挂起在、话题也没变，但这一句里读不出一个值。
    /// ⛔ **如实说**（「这一句里没读出一个数，可以再说一遍」），⛔ 别静默丢掉。
    case unresolved(field: String?)

    /// 结论的**结构名**（⭐ 零用户数据 —— 它进日志）。评测台 golden 也读它。
    var label: String {
        switch self {
        case .fresh:        return "fresh"
        case .slotValue:    return "slotValue"
        case .slotNarrow:   return "slotNarrow"
        case .cardValue:    return "cardValue"
        case .cardNarrow:   return "cardNarrow"
        case .draftPatch:   return "draftPatch"
        case .draftNames:   return "draftNames"
        case .draftNamesLater: return "draftNamesLater"
        case .dismiss:      return "dismiss"
        case .undo:         return "undo"
        case .unresolved:   return "unresolved"
        }
    }

    /// 带值的一行。⚠️ **只给评测台**（语料是合成句）——⛔ 别写进日志。
    var detail: String {
        switch self {
        // ⚠️ 「稍等」那一档**没有值**（它不带名单也不带格子）⇒ canonical 就是 label。
        case .fresh, .dismiss, .draftNamesLater:
            return ""
        case .slotValue(let field, let value):
            return "\(field)=\(value)"
        case .slotNarrow(let field):
            return field
        case .cardValue(let capability, let field, let value):
            return "\(capability).\(field)=\(value)"
        case .cardNarrow(let capability, let field):
            return "\(capability).\(field)"
        case .draftPatch(let patch):
            return patch.detail
        // ⚠️ 这一格装的是**真实人名**（用户的朋友名单）—— 上面那句「语料是合成句」的前提
        //    在这条路上不成立 ⇒ ⛔ 只交个数，零人名。个数恰好也是对拍唯一要断言的东西。
        case .draftNames(let names):
            return "names=\(names.count)"
        case .undo(let key):
            return key
        case .unresolved(let field):
            return field ?? "-"
        }
    }

    /// golden 里的一行（`label` 或 `label(detail)`）。
    var canonical: String { detail.isEmpty ? label : "\(label)(\(detail))" }
}

// MARK: - 4. 状态机本体

/// 一页对话的**全部**多轮状态。⚠️ 它只活在那一页的内存里：
/// ⛔ 不落库、⛔ 不进备份、⛔ 不进快照（要留痕的是「改过什么」，那份在 `AssistantActionLog`）。
struct AssistantThread: Equatable, Sendable {

    /// 挂起的保质期。⚠️ **这不是一个可调旋钮，是一条诚实判据**：用户离开这一页去别处
    /// 转了十分钟再回来打一句「800」，他多半已经不记得五分钟前被问过什么了 ——
    /// 把那一句读成对旧问题的回答，就是拿一句无关的话去改一张他看不见的卡。
    /// 到期 = 当作新话题（`.fresh`），⛔ 不是报错。
    ///
    /// ⭐⭐ **唯一的例外是「这笔分给谁？」自己的答话**（2026-09-21，判据整条在 `outlivesTTL`）：
    ///   上面那两句理由在这一问上**恰好反过来** —— 这一问的标准答法就是离开 App 去群里取名单，
    ///   离开得久是在照着问句办事；而问句一直印在卡尾，回来一眼就看得见。
    /// ⛔⛔ **别为了「名单要多等一会儿」去调大这个常数**：它管着**每一种**挂起
    ///   （一句「800」会去改五分钟前那张预算卡）；`ttlIsFiveMinutes` 钉着它；
    ///   评测台 golden `scripts/ailab/golden/P10.txt` 正文印着 `ttl         : 300s`；
    ///   而且调大也修不好那件事 —— 只是让问句晚一点静默失效。
    static let ttl: TimeInterval = 5 * 60

    private(set) var pending: AssistantPending?
    private(set) var heldAt: Date?

    init() {}

    /// 挂起一件事。⭐ **直接覆盖** —— 这就是「一层，不嵌套」的全部实现。
    mutating func hold(_ pending: AssistantPending, at now: Date = Date()) {
        self.pending = pending
        self.heldAt = now
    }

    /// **AA 计算器模块此刻关着时，这条线程该怎么听。** 返回一份换过形的副本，⛔ 不改自己。
    ///
    /// ⭐ 只换「怎么听」，⛔ 不改挂起本身：等名单那一档按普通草稿卡（`.card(.logDraft)`）听，
    ///   于是名单入口（`.draftNames`）与追问（`.unresolved`）在结构上都到不了 ——
    ///   这就是「名单入口先判模块」。草稿一个字节不动，`heldAt` 原样带过去（⛔ 不续 TTL）。
    /// ⛔ **调用方不许把它写回 `thread`**：写挂起全 App 只在 `syncThread` / `clearThread`
    ///   两处（碑在 `SmartSettingsView.pending(for:)`），而这一份是读的那一刻的投影 ——
    ///   写回去就把「再打开原样回来」这件事变成了「取决于中间说没说过话」。
    /// ⚠️ 判据与各分支 guard 必须读**同一份**换过形的线程（`SmartSettingsView.runFollowUp`
    ///   在说话那一刻现读一次开关），⛔ 别一半读它、一半读原件。
    ///
    /// **再打开时**：共享标与名单一定回来 —— 它们存在草稿里，这条路从不改写。挂起若还在
    /// 这一轮上，问句与「在听」一起回来。三条理由：名单是用户亲手贴的一整段；模块关闭的语义
    /// 是「只收走界面、数据照常在」（`ModuleRegistry` 的 S0 那段碑）；抹掉它要么得多挂一层
    /// `.onChange`，要么让「名单还在不在」取决于中间说没说过话。
    /// ⚠️ **在案代价**（2026-09-21 验伪者报出）：关着期间贴进来的那一份名单会被读成新话题
    ///   送去路由、挂起随之清空；再打开时卡上印的是**关之前**那一份，而且在助手里**盖不上去**
    ///   （挂起已经是 nil，`runFollowUp` 直接返回 false）。要改名单只能取消后把原句重说一遍，
    ///   或到 AA 计算器的人名格里手改。
    ///
    /// ⛔ **穷举 switch、别写 `default`**：`LedgerDraftSlot` 将来加一格（归属那一问若做成第二问）
    ///   要当场编译红，逼着回答「那一问在模块关着时按什么听」。
    func listening(aaSplitOn: Bool) -> AssistantThread {
        guard !aaSplitOn, let pending, let heldAt else { return self }
        switch pending {
        case .draftSlot(.splitNames, let draft):
            var out = self
            out.hold(.card(.logDraft(draft)), at: heldAt)
            return out
        case .slot, .card:
            return self
        }
    }

    mutating func clear() {
        pending = nil
        heldAt = nil
    }

    /// 挂起过保质期了吗。
    ///
    /// ⚠️ **到期 ≠ 一句都不接**（2026-09-21）：这一句到底怎么读只认 `follow`，
    ///   而 `follow` 过期后还会问一句 `outlivesTTL`。App 侧今天只拿这个方法给诊断
    ///   面包屑标一句「过期后」（`SmartSettingsView.runFollowUp`）。
    func isExpired(_ now: Date = Date()) -> Bool {
        guard let heldAt else { return false }
        return now.timeIntervalSince(heldAt) > Self.ttl
    }

    /// **过期之后，这一句还算不算数。** 只有「这笔分给谁？」那一问自己的答话算数。
    ///
    /// ## 修前是什么样
    /// `follow` 判到过期就不问这句是什么，一律 `.fresh`。可**问句本身没有时间属性** ——
    /// 它在屏上的寿命只由两个带事件的出口决定（`SmartSettingsView.retireQuestion` 挂在
    /// `syncThread` 换轮与 `clearThread` 两处），而 TTL 到期是随时间静默发生的，没有事件可挂。
    /// 于是到了第 5 分钟，屏幕承诺「在听」、状态机已经不听：用户照着问句去群里复制名单，
    /// 回来粘进去，整段名单被当成新话题送去路由（域外），挂起还被清掉。
    ///
    /// ## 修法
    /// 让问句承诺的那一部分（**这一问自己的答话**）不看钟，其余读法照旧看钟。
    /// ⛔ 不加计时器、⛔ 不看 `scenePhase`：到点撤问句既要往那一页的视图类型里再套一层
    /// （类型深度账），又和上面那条动线正面冲突 —— 问句撤了，翻群回来的名单照样丢。
    ///
    /// ## 它依赖的两条 App 侧不变式（改这两处之前先回来改这里）
    ///  · 问句只挂在挂起所在的那一轮上，挂起一离开当场撤（`retireQuestion`）；
    ///  · 带问句的两档（`.askSplitNames` / `.splitNamesUnread`）推出来的草稿恒
    ///    `splitNames == nil`（`SmartSettingsView.pending(for:)`）。
    /// ⇒ 「问句在屏上 ⇒ 名单照认」。⚠️ 反过来**不成立**（名单已在卡上、没有问句时，
    ///    更长的一份照样作数），所以这里写的是 ⇒ ⛔ 不是 ⇔。
    ///
    /// ## 五档判据（编号照代码里的落点；⑤ 在代码里排在 ④ 之前）
    ///  ① **问句在屏上**（草稿 `splitNames == nil`）：`.draftNames` 要么 ≥ 2 个名字，
    ///     要么整段长得像一份名单（`AssistantThreadRules.isListShaped`）。
    ///     ⚠️ 这一道不是洁癖：名单下限是 1，于是过期后一句「地铁两镑八」会被切成一段、
    ///     读成一个人名 —— 而那是**一笔带确定性记账先验的新账**（`AssistantRouterRules.prior`
    ///     给 `log/<amount>`），基线过期后会稳定地给它自己一张草稿卡。
    ///     ⛔ **在案代价**：两人 AA 只粘一个名字、且翻群超过 5 分钟 ⇒ 那一句送路由
    ///     （落点看得见：卡还在、「去确认」照样按得下，重说一遍原句即可）；同样过不去这道闸的
    ///     还有问句在场时的回绝 / 非答话（`.draftNames([])`，「谢谢 / Vale」）—— 过期后由「撤问句、
    ///     卡留着」退化成「送路由 + 撤问句 + 挂起清空」（多走一次路由、零写入）。
    ///  ② **回绝过**（草稿 `splitNames == []`）：一律不豁免。屏上既没有问句也没有名单行的卡
    ///     ⛔ 不能无限期地把任何一段话收成名单 —— 那正是本仓判死的「屏上没问、状态机在听」。
    ///     ⚠️ 今天的规则层产不出空名单（`splitNames` 要么 nil 要么非空），这一档是为
    ///     「稍等 / one sec 读成回绝」那一批留的入口：`[]` 是**值**不是 case，穷举 switch 挡不住它。
    ///  ③ **名单已经在卡上**：只认**更长**的一份。等长或更短的一段在这两档里几乎都不是名单
    ///     （「三十五」「改成美元」「good night」这类零散话），而它们会把一整桌换成两三个假名字。
    ///  ④ `.unresolved`（读不出一份名单）：只在**问句那一档**、且整段长得像名单时才如实再问。
    ///     ⛔ 「我不知道」「how does this work?」这类话（开放集）过期后不许被无限期再问（每次再问
    ///     还会重置 `heldAt`，等于一条永不过期的挂起）；⑤ 的等一下族是**封闭表**、每说一次续 5 分钟，
    ///     那是刻意的。
    ///     ⚠️ **在案盲区**（本机实测，⛔ 不修）：一句带顿号 / 中文逗号、且每一截都不带空白的
    ///     中文散话（「我不知道，你说呢」）够得着名单形状第三条 ⇒ 过期后照旧如实再问。
    ///     代价有界：落点是**零写入**的一次再问（卡还在、问句留着），⛔ 不是一次写入。
    ///  ⑤ `.draftNamesLater`（等一下族「稍等 / hold on / let me check」）：问句在屏上时过期照认 ——
    ///     它是「我还在办这件事」的明示，卡原样重摆、问句留着、零写入；名单已在卡上 / 回绝过时照旧到期。
    ///     ⚠️ 代价：它重摆卡时 `heldAt` 刷到现在 ⇒ ① 那道「≥ 2 个名字或名单形状」的闸被这一句
    ///     重新打开 5 分钟（说过「稍等」之后 5 分钟内一句「地铁」会被读成一个人名，卡上印出来、零写入）。
    ///     读者 `outlivesTTLCells` ⑤ 组与 `rosterPastTTLLandsOnTheQuestion`。
    ///
    /// ## 两条跨单元依赖（合批顺序：它们先或同批）
    ///  · 「表单里待超过 10 分钟那条回执洞」原来是被 TTL 按构造盖住的（`heldAt` 不晚于交接时刻，
    ///    而回执闸的窗口 600s > 300s）。⇒ 本条豁免要成立，必须有**交接 token 回程**
    ///    （表单存下 / 关掉 / 只记欠账都当场回报，那张卡在用户能再打字之前就换成回执 / 终态）。
    ///  · 「在别处记了再回来说『好了 / 记好了』」这一族由**非答话表**接住（撤问句、零写入）。
    /// ⛔ 别在这里为这两件事另加代码：判据不在这一层（这一层手里没有「那张表单回没回报」）。
    ///
    /// ⭐ 过期**只会把一句读成 `.fresh`**，⛔ 永远不会多出一种读法 ——
    ///   结论恒属于 {未过期时的结论, `.fresh`}（`expiryNeverAddsAReading` 钉着）。
    /// ⛔ **穷举 switch、别写 `default`**：新增一种读法要当场编译红，逼着回答它过不过期
    ///   （本批的 `.draftNamesLater` 正是这样补进来的）。
    static func outlivesTTL(_ read: AssistantFollowUp,
                            pending: AssistantPending,
                            utterance: String) -> Bool {
        guard case .draftSlot(.splitNames, let draft) = pending else { return false }
        switch read {
        case .draftNames(let names):
            // ① 问句在屏上。
            guard let onCard = draft.splitNames else {
                return names.count >= 2 || AssistantThreadRules.isListShaped(utterance)
            }
            // ② 回绝过的那张卡照旧 5 分钟到期。
            guard !onCard.isEmpty else { return false }
            // ③ 名单已经在卡上：只认更长的一份。
            return names.count > onCard.count
        case .draftNamesLater:
            // ⑤ 「稍等 / 等一下」（等一下族）：只要问句还在屏上，它就是这一问自己的答话 ——
            //   过期照认（卡原样重摆、问句留着、零写入）；名单已在卡上 / 回绝过时照旧到期。
            return draft.splitNames == nil
        case .unresolved:
            // ④ 只在问句那一档、且整段长得像名单时如实再问。
            return draft.splitNames == nil && AssistantThreadRules.isListShaped(utterance)
        case .fresh, .slotValue, .slotNarrow, .cardValue, .cardNarrow,
             .draftPatch, .dismiss, .undo:
            return false
        }
    }

    /// 这一句话该怎么读。
    ///
    /// - Parameters:
    ///   - categories: 库里真实存在的分类名（草稿补丁那一格要拿它当词表；
    ///     ⚠️ **必须传真表**，⛔ 别在这里硬编码 —— 分类是数据行不是枚举）。
    ///
    /// ⚠️ 过期的挂起在这里被当作不存在（⛔ 但不在这里清 —— 这个方法是 `nonmutating`，
    /// 清空由调用方按结论走 `clear()`；`.fresh` 一律要清）。
    /// ⭐⭐ **唯一的例外**（2026-09-21）：「这笔分给谁？」那一问自己的答话过期照认 ——
    /// 判据整条在 `outlivesTTL`。
    /// ⭐ 形状是「**先照常判、再按过期滤**」：过期只会把一句读成 `.fresh`，
    /// ⛔ 永远不会多出一种读法。
    /// ⚠️ 评测台 P10 直接调 `AssistantThreadRules.follow`、不经这一层 ——
    /// 这一层由 `AssistantThreadTests` 的 ⑨ 那一组钉着。
    func follow(_ utterance: String,
                now: Date = Date(),
                categories: [String] = []) -> AssistantFollowUp {
        guard let pending else { return .fresh }
        let read = AssistantThreadRules.follow(pending: pending,
                                               utterance: utterance,
                                               categories: categories)
        guard isExpired(now) else { return read }
        return Self.outlivesTTL(read, pending: pending, utterance: utterance) ? read : .fresh
    }
}

// MARK: - 5. 判据（纯函数，零模型 —— 穷举测试钉在这一层）

/// 多轮的**全部代码侧判据**。一张话题词表 + 三张短语表 + 一道残余闸，都是纯函数。
///
/// ⚠️ 这几张表本身就是判据：改一个词，评测台 P10 的分数就变 —— 改了要重录 golden。
/// 金额更正只读明确的新值；数字解析仍委托 LedgerQueryRules，不借草稿现值猜数字。
enum AssistantAmountCorrectionRules {
    static let heads: [String] = AssistantLexiconL10n.merge(base: [
        "应该是", "其实是", "实际是", "实际上是", "本来是", "应该改成", "改成",
        "应该写",
        "改为", "换成", "调成", "变成", "set it to",
        "错了是", "错了，是", "不对是", "不对，是",
        "wrong, it's", "wrong, it is", "incorrect, it's", "incorrect, it is",
        // ⭐ 「刚才记错了**，是** 35」（2026-09-06；简报原句，与 `singularMarkers` 同批）。
        //   ⚠️ 这一族的头必须**逐字**落在数字前面 —— `numberRightAfter` 是「头紧跟着的那个数」，
        //   而它按**原话**（未归一化）扫，标点不跳过 ⇒ 带逗号与不带逗号各写一条。
        //   ⛔ 裸的「是」不收（一个字的功能词，「这笔是餐饮」里也是它）。
        "记错了是", "记错了，是", "记错成", "写错了是", "写错了，是",
        "输错了是", "输错了，是", "打错了是", "打错了，是",
        "should be", "should have been", "was actually", "actually it was",
        "it was really", "make it", "change it to", "correct it to",
        // ⭐ 英文半边同批：「I got that wrong, **I meant** 35」。
        //   ⛔ `i mean` 与 `i meant` 各写一条（长的先试，`numberRightAfter` 按长度倒序）。
        "i meant", "i mean", "meant to say",
    ], AssistantLexiconL10n.eAmountCorrection)

    static let nonAmountFields: [String] = [
        "日期", "号", "时间", "店名", "商户", "商家", "店家", "店铺", "分类", "人数", "次数", "数量", "期数", "周期", "备注", "币种",
        "date", "time", "merchant", "shop name", "store name", "vendor", "payee", "category", "people", "persons", "quantity", "count", "period", "note", "currency",
        "date", "heure", "commerçant", "nom du magasin", "catégorie", "personnes", "quantité", "nombre", "période", "note", "devise",
        "datum", "uhrzeit", "händler", "geschäftsname", "kategorie", "personen", "menge", "anzahl", "zeitraum", "notiz", "währung",
        "fecha", "hora", "comercio", "nombre de la tienda", "categoría", "personas", "cantidad", "número", "periodo", "nota", "moneda",
        "data", "hora", "comerciante", "nome da loja", "categoria", "pessoas", "quantidade", "número", "período", "nota", "moeda",
    ]
    static let negativeHeads = ["不是", "not", "no", "no es", "pas", "nicht", "não", "não é", "nao"]
    // 旧叙述也能明确给旧值：「记成 45 了，其实是 4.5」。它不算正面更正头。
    static let oldReportHeads = ["记成", "记成了", "写成", "写成了", "recorded as", "logged as", "entered as"]
    static let pairPositiveHeads = ["是", "而是", "is", "it's", "it is", "but", "rather", "mais", "c'est", "sondern", "sino", "es", "mas", "é"]

    static func hasNonAmountMeaning(_ utterance: String) -> Bool {
        if nonAmountFields.contains(where: { LedgerSentenceRules.occursAsWord($0, in: utterance) }) {
            return true
        }
        let (day, said, _) = LedgerSentenceRules.dayPrior(utterance)
        // 「昨天 32」的金额可独立识别；仅含数词的日期形状需要否决金额更正。
        if said, case .daysAgo = day,
           let regex = try? NSRegularExpression(pattern: #"[零〇一二三四五六七八九十百两]+\s*天前"#),
           regex.firstMatch(in: utterance, range: NSRange(utterance.startIndex..., in: utterance)) != nil {
            return true
        }
        // 只否决更正路，避免把「天猫」「晚饭」「周黑鸭」变成全 App 的非金额后缀。
        let pattern = #"[0-9][0-9.,]*\s*(?:%|％|折|天|晚|周|期|次|人|个|days?\b|nights?\b|weeks?\b|times?\b|people\b|persons?\b|percent\b|fois\b|personnes\b|jours?\b|nuits?\b|semaines?\b|prozent\b|personen\b|tage?\b|nächte?\b|wochen?\b|veces\b|personas\b|días?\b|semanas?\b|pessoas\b|vezes\b|dias?\b|semanas?\b)"#
        let datePattern = #"\b[0-9]{1,4}[-/][0-9]{1,2}(?:[-/][0-9]{1,4})?\b"#
        return [pattern, datePattern].contains { pattern in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                return false
            }
            return regex.firstMatch(in: utterance,
                                    range: NSRange(utterance.startIndex..., in: utterance)) != nil
        }
    }

    static func mentionsDifferentCurrency(_ utterance: String, current: String) -> Bool {
        let code = current.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return Locale.commonISOCurrencyCodes.contains {
            $0 != code && LedgerQueryRules.mentionsCurrency($0, in: utterance)
        }
    }

    private static func numbers(after markers: [String], in text: String,
                                atStartOnly: Bool = false) -> Set<Double> {
        var values: Set<Double> = []
        for marker in markers {
            let head = marker.components(separatedBy: ".*")[0]
            for range in LedgerSentenceRules.wordRanges(of: head, in: text) {
                if atStartOnly, range.lowerBound != text.startIndex { continue }
                let suffix = String(text[range.lowerBound...])
                if let value = LedgerQueryRules.numberRightAfter(suffix, markers: [marker]) {
                    values.insert(value)
                }
            }
        }
        return values
    }

    static func correctedValue(_ utterance: String, current: Double? = nil) -> Double? {
        guard !hasNonAmountMeaning(utterance), LedgerSentenceRules.absoluteDateRanges(in: utterance).isEmpty else { return nil }
        let text = LedgerSentenceRules.spacedNormalize(utterance)
        let tokens = LedgerSentenceRules.amountTokens(in: text)
        guard !tokens.isEmpty, tokens.count <= 2 else { return nil }
        let explicitHeads = tokens.count == 2 ? heads + ["it's", "it is"] : heads
        var newValues = numbers(after: explicitHeads, in: text)
        let oldValues = numbers(after: negativeHeads + oldReportHeads, in: text)
        // 「不是 55，是 65」：只从紧贴旧数之后的正面头读新值，不能把「不是」里的「是」当头。
        for marker in negativeHeads {
            for range in LedgerSentenceRules.wordRanges(of: marker, in: text) {
                let suffix = String(text[range.lowerBound...])
                guard let old = LedgerQueryRules.numberRightAfter(suffix, markers: [marker]),
                      let token = tokens.first(where: { LedgerQueryRules.amountValue($0) == old }),
                      let numberRange = text.range(of: token, range: range.upperBound..<text.endIndex) else {
                    continue
                }
                let pairTail = String(text[numberRange.upperBound...])
                    .trimmingCharacters(in: CharacterSet(charactersIn: " ，,；;\t\n\r"))
                newValues.formUnion(numbers(after: pairPositiveHeads, in: pairTail, atStartOnly: true))
            }
        }
        guard newValues.count == 1, let new = newValues.first,
              LedgerSentenceRules.amountCandidates(in: utterance).contains(where: { $0.value == new }) else { return nil }
        if tokens.count == 2 {
            guard oldValues.count == 1, let old = oldValues.first, old != new else { return nil }
            if let current {
                guard current == old || current == new else {
                    return nil
                }
            }
        }
        return new
    }
}

enum AssistantThreadRules {

    // MARK: 5.1 话题词表（闸门 ①：换话题即弃挂起）

    /// 「这一句话在说哪一件事」。⭐ 一条能力属于一个**话题**，话题变了就是新话题。
    ///
    /// ⚠️⚠️ **收词标准只有一条：这个词出现时，句子几乎一定在说那一件事。**
    /// 与 `AssistantRouterRules.domainLexicon` 逐字同一条 —— ⛔ 通用词
    /// （「改」「多少」「打开」）一个都不许进：它们出现在**每一句跟进**里，
    /// 收了它们等于让挂起永远活不过一轮。
    ///
    /// ⚠️ **中英同批**（这条纪律在本仓已经翻过六次车，每次都是只加了中文那半）。
    ///
    /// ⛔ 「金额」「日期」「店名」这几个**草稿字段名**刻意不在这张表里 ——
    /// 它们不是话题，是草稿的格子（`draftFieldMarkers`）。把它们收进来，
    /// 「日期改昨天」就会被判成换话题，而那正是场景 3 的门面句。
    /// ⭐ **六语（2026-08-19 R-Q）**：每个话题的四语半边在 `AssistantLexiconL10n.tTopic*`，
    /// 追加在中英两半之后。⚠️ 一个话题缺任何一门语言 ⇒ 那门语言下「换话题」这道闸是空的，
    /// 一句关于别的事的话会被读成对上一个问题的回答 —— `everyTopicIsSixLingual` 会红。
    static let topics: [(topic: String, markers: [String])] = [
        ("budget", AssistantLexiconL10n.merge(
            base: ["预算", "budget"], AssistantLexiconL10n.tTopicBudget)),
        ("savingsGoal", AssistantLexiconL10n.merge(
            base: ["存钱目标", "savings goal", "saving goal"],
            AssistantLexiconL10n.tTopicSavingsGoal)),
        ("monthPeriod", AssistantLexiconL10n.merge(
            base: ["月周期", "账单周期", "发薪", "工资日", "账期", "自然月",
                   "billing period", "payday", "month cycle"],
            AssistantLexiconL10n.tTopicMonthPeriod)),
        ("homeCurrency", AssistantLexiconL10n.merge(
            base: ["币种", "货币", "主币种", "本位币", "汇率",
                   "main currency", "home currency"],
            AssistantLexiconL10n.tTopicHomeCurrency)),
        ("appLanguage", AssistantLexiconL10n.merge(
            base: ["语言", "界面", "language"], AssistantLexiconL10n.tTopicAppLanguage)),
        ("category", AssistantLexiconL10n.merge(
            base: ["分类", "category", "categories"], AssistantLexiconL10n.tTopicCategory)),
        ("rule", AssistantLexiconL10n.merge(
            base: ["规则", "自动归", "以后都", "rule", "from now on"],
            AssistantLexiconL10n.tTopicRule)),
        ("recurring", AssistantLexiconL10n.merge(
            base: ["周期账", "订阅", "recurring", "subscription"],
            AssistantLexiconL10n.tTopicRecurring)),
        // ⚠️ 「app锁」不必再列一次 —— `normalize` 把空白删光了，「app 锁」两种写法同一条
        //    （`AssistantRouterRules.domainLexicon` 那边也栽过同一个「列了两遍」的跟头）。
        ("appLock", AssistantLexiconL10n.merge(
            base: ["app 锁", "应用锁", "上锁", "宽限", "重新验证", "app lock", "grace"],
            AssistantLexiconL10n.tTopicAppLock)),
        ("module", AssistantLexiconL10n.merge(
            base: ["模块", "年化", "固定支出", "功能库",
                   "module", "annualis", "annualiz", "feature library"],
            AssistantLexiconL10n.tTopicModule)),
        ("display", AssistantLexiconL10n.merge(
            // ⚠️ 「≈」与「约等」是 ② 补的话题词（跟进句「把那个约等号也关了吧」要认得出
            //    还在显示话题里）；≈ 是符号自身，天然六语通用。
            base: ["模糊", "紧凑", "行距", "密度", "≈", "约等",
                   "blur", "compact", "density"],
            AssistantLexiconL10n.tTopicDisplay)),
        // ⭐ 刷卡记账回执（2026-08-31）。⛔ 裸的「刷卡」不收：那两个字在
        //    「刷卡买了杯咖啡」里同样在，而那是「记」动词的门面句。
        //    收的是「回执」——这个词在本 App 里只指钱包自动化返回的那句话。
        ("walletReceipt", AssistantLexiconL10n.merge(
            base: ["回执", "刷卡回执", "receipt", "confirmation"],
            AssistantLexiconL10n.tTopicWalletReceipt)),
        // ⭐ 回顾里的 AI 短评（2026-09-01 B1-06）。**自成一个话题**，⛔ 别并进 "display"：
        //    那个话题的词说的是「账单页长什么样」，这一条说的是「月回顾结尾多不多一句话」——
        //    并进去会让「那个也关了吧」这句跟进在两件互不相干的事之间乱指
        //    （与刷卡回执自成一个话题逐字同一条理由）。
        // ⛔ 裸的「回顾」不收：那两个字在「上个月回顾在哪」里也在，而那是问路。
        //    收的是「短评」——这个词在本 App 里只指月回顾结尾那一句。
        ("reviewRemark", AssistantLexiconL10n.merge(
            base: ["短评", "ai 短评", "一句话点评", "ai remark", "remark in reviews"],
            AssistantLexiconL10n.tTopicReviewRemark)),
        // ⭐ 回顾本身（2026-09-01 B1-08）。⚠️⚠️ **必须排在 `reviewRemark` 之后**：
        //    「回顾里别写 AI 短评了」两条都命中，而它说的是短评那一件事 ——
        //    宽的那条在前会把它整句判成「在说回顾」（同 `moduleDisable` 必须排在
        //    `moduleEnable` 之前那条约定的同族）。
        ("review", AssistantLexiconL10n.merge(
            base: ["回顾", "周报", "月度回顾", "年度回顾", "review", "recap"],
            AssistantLexiconL10n.tTopicReview)),
        // ⭐ 极速记账那条链接与诊断面包屑（2026-09-01 B1-09 / B1-10）。
        //    ⛔ 裸的「链接」「记录」一个不收（通用词）；收的是这个 App 自己的功能名。
        ("smartLedgerSetup", AssistantLexiconL10n.merge(
            base: ["快捷指令", "极速记账", "官方链接", "诊断", "面包屑",
                   "shortcut", "smart ledger", "diagnostics"],
            AssistantLexiconL10n.tTopicSmartLedgerSetup)),
        // ⭐ 功能库那四张概念卡（2026-09-01 波 2 · B2-01）。
        //    ⚠️⚠️ **必须排在 `module` 之后**：「功能库」这四个字两条都沾，
        //    而它在 `module` 那一行里早就收着 —— 宽的那条在前会先命中它（表序即判据）。
        //    ⛔ 裸的「口袋」「往来」不收吗？**收** —— 它们是这四张卡在屏幕上的名字
        //    （`DestinationLabel.groupTitle(.pocket)` 与钱包页那个区头），
        //    在一个记账助手的输入框里只可能指这个东西（同「储值卡」「次数统计」那条判据）。
        //    ⛔ 但「次数」「年化」不再单列：它们已经在 `module` 那一行里了，
        //    而那两张卡是**单成员卡**（卡名与模块名逐字相同）—— 两条话题指同一件事，
        //    跟进句在它们之间不必分辨。
        ("conceptCard", AssistantLexiconL10n.merge(
            base: ["口袋", "往来", "这一块", "这一组",
                   "pockets", "with others", "this group"],
            AssistantLexiconL10n.tTopicConceptCard)),
        // ⭐ 导入（2026-09-01 波 2 · B2-07）。⚠️⚠️ **必须排在 `export` 之前**：
        //    「把这份**备份**导进来」里含着 `export` 那一行的话题词，
        //    而它说的是导入 —— 宽的那条在前会把一句导入的跟进判成还在说导出。
        //    ⛔ 裸的「备份」在这一行同样不收（它两边都沾）；收的是**动作形态**。
        ("import", AssistantLexiconL10n.merge(
            base: ["导入", "导进来", "恢复备份", "换手机", "迁移",
                   "import", "restore"],
            AssistantLexiconL10n.tTopicImport)),
        // ⭐ 波 5（2026-09-02 · B5-05）：次数卡自选分类**自成一个话题**。
        // ⛔ 别并进 `module`：那个话题说的是「把次数统计这块界面打开/关掉」，
        //    而这一条说的是「那张卡数哪几个分类」—— 跟进句（「再加上打车」）
        //    在两者之间会乱指（一句加分类会被读成还在说开关模块）。
        // ⚠️ 词逐字取屏幕上那张卡的名字（fr `Compteur` / de `Zähler` /
        //    es `Recuento` / pt `Contagem`）—— ⛔ 别写 `contador`。
        ("tallyCounter", AssistantLexiconL10n.merge(
            base: ["次数卡", "次数统计", "要数的分类", "数哪几",
                   "tally card", "tally", "counter card", "categories to count"],
            AssistantLexiconL10n.tTopicTally)),
        // ⭐ 导出（W2）。⛔ 裸的「备份」不收（「把备份导进来」是导入 ——
        //    与 `AssistantCapabilityMatcher` 那条逐字同一条理由）。
        ("export", AssistantLexiconL10n.merge(
            // ⚠️ ⛔ 别再补一条 "back up"：`normalize` 把空白删光，它与 "backup"
            //    归一化后逐字节相同 —— `tablesHaveNoDuplicates` 会当场红（本轮实测）。
            base: ["导出", "备份一下", "备份出来", "csv", "json", "表格",
                   "export", "backup", "spreadsheet"],
            AssistantLexiconL10n.tTopicExport)),
    ]

    /// 一条能力属于哪个话题。⚠️ **穷举**——`AssistantThreadTests` 逐条 `CapabilityKey`
    /// 断言「要么有话题、要么在那份写下理由的豁免里」。⛔ 加一条能力不登记 = 那条能力的
    /// 确认卡在多轮里读不出「换话题」，一句关于别的事的话会被读成改它的值。
    static func topic(forCapability key: String) -> String? {
        switch key {
        case "budgetSet", "budgetClear":
            return "budget"
        case "savingsGoalSet", "savingsGoalClear":
            return "savingsGoal"
        case "monthPeriodSet":
            return "monthPeriod"
        case "homeCurrencySet":
            return "homeCurrency"
        case "appLanguageSet":
            return "appLanguage"
        case "categoryCreate", "categoryRename", "categoryDelete":
            return "category"
        // ⚠️ `ruleUpsertWithHistory` 与 `ruleUpsert` **同一个话题**（W2）：
        //    话题回答的是「下一句还在说同一件事吗」，而这两条说的就是同一件事
        //    （一条商户规则）—— 分成两个话题会让「改成日用吧」这句跟进被判成换话题。
        case "ruleUpsert", "ruleUpsertWithHistory", "ruleDelete":
            return "rule"
        // ⚠️ 同上：`recurringConfirmDue` 归「周期账」这个话题（W2）。
        case "recurringAdd", "recurringUpdate", "recurringSetActive",
             "recurringConfirmDue", "recurringDelete":
            return "recurring"
        // ⭐ 导出自己一个话题（W2）：它的词（导出/备份/export）不属于上面任何一族，
        //    而挂在别人的话题下会让「换成 CSV 吧」这句跟进被判成换话题。
        case "exportLedger":
            return "export"
        // ⭐ 波 2（2026-09-01）。
        // ⚠️ 概念卡一对**自成一个话题**：它的词（口袋 / 往来 / 这一块）不属于
        //    `module` 那一族，而挂在别人的话题下会让「那个也打开吧」这句跟进乱指。
        case "conceptCardEnable", "conceptCardDisable":
            return "conceptCard"
        // ⚠️ 跳过一期 / 按实际金额确认一期**归「周期账」这个话题**（同 `recurringConfirmDue`）：
        //    话题回答的是「下一句还在说同一件事吗」，而这三件说的就是同一件事
        //    （一条到期的周期账）—— 分成三个话题会让「那就 900 吧」这句跟进被判成换话题。
        case "recurringSkipDue", "recurringConfirmDueWithAmount":
            return "recurring"
        // ⚠️ 导入**自己一个话题**，⛔ 别并进 `export`：那一条说的是「写一份文件出去」，
        //    这一条说的是「读一份文件进来」，跟进句（「那份文件呢」）在两者之间会乱指。
        case "importLedger":
            return "import"
        // ⚠️ 报税导出归 `export` 那个话题：它与全量导出说的是同一件事（写一份文件出去），
        //    跟进句（「换成 2024 年吧」）在两者之间不必分辨 —— 确认卡各自点名了对象。
        case "exportTaxYear":
            return "export"
        case "appLockEnable", "appLockDisable", "appLockGrace":
            return "appLock"
        case "moduleEnable", "moduleDisable":
            return "module"
        case "rowDensitySet", "amountBlurEnable", "amountBlurDisable",
             // ≈ 开关归「显示」话题（2026-08-31 ②）：它与模糊/密度同属「长什么样」。
             "approxSymbolEnable", "approxSymbolDisable",
             // ⭐ widget 柱子粒度归同一个话题（2026-09-02 ④）：它与上面三条同住设置页
             //   「显示」段，说的都是「长什么样」，跟进句（「那个也换一下」）在它们之间
             //   本来就不必分辨 —— 确认卡各自点名了对象（行名分别是「账单行」/「金额模糊」
             //   /「显示 ≈ 符号」/「小组件柱子」）。
             //   ⛔ 别照 `walletReceipt` 那条自成一话题：那一条说的是**快捷指令那头**
             //   弹不弹一句话（另一块屏幕、另一条路），而这一条改的就是屏幕上的样子。
             "widgetBarsSet":
            return "display"
        // ⭐ 刷卡回执**自成一个话题**（2026-08-31）。⛔ 别并进 "display"：
        //    那个话题的词（模糊/紧凑/密度/≈）说的是 App 屏幕上长什么样，
        //    而这一条说的是快捷指令那头弹不弹一句话 —— 并进去会让
        //    「那个也关了吧」这句跟进在两件互不相干的事之间乱指。
        case "walletReceiptEnable", "walletReceiptDisable":
            return "walletReceipt"
        // ⭐ 波 1（2026-09-01）。
        // ⚠️ 回顾短评自成一个话题（碑在上面那张表里）。
        case "reviewRemarkEnable", "reviewRemarkDisable":
            return "reviewRemark"
        // ⚠️ 「再弹一次回顾」归**回顾**这个话题 —— 而这个话题今天只由它一条能力占着。
        //    ⛔ 别并进 `reviewRemark`：那一条说的是「回顾里写不写短评」，
        //    这一条说的是「哪一期回顾要重新弹」，跟进句在两者之间会乱指。
        case "reviewSeenReset":
            return "review"
        // ⭐ 波 5（2026-09-02 · B5-05）：次数卡那三条**同一个话题**。
        // ⚠️ 三条说的就是同一件事（那张卡数哪几个分类）—— 分成三个话题会让
        //    「再加上打车」这句跟进被判成换话题（整段理由在 `topics` 那一行上）。
        // ⚠️ `navigateTo` **刻意不在这里**：它落的是一张导航卡，身上没有一格值
        //    可以被下一句话改掉 ⇒ 与三条读同一档（走 `default` 的 nil）。
        case "tallyCountedSet", "tallyCountedAdd", "tallyCountedRemove":
            return "tallyCounter"
        // ⚠️ 恢复官方链接与清诊断**同一个话题**：两者说的都是「极速记账那条链路的配置」，
        //    而用户的跟进句（「那个也顺手弄一下」）在这两件事之间不必分辨 ——
        //    它们的确认卡各自点名了对象。
        case "shortcutLinkReset", "diagnosticsClear":
            return "smartLedgerSetup"
        default:
            // `featureGuide`（零写入）与两个非注册表键（批量 / 记一笔）落这里。
            // ⭐ 波 1 的三条**读**（`settingsRead` / `capabilityIndex` / `assistantLogRead`）
            //   也落这里，而且是**刻意的**：它们零写入、落的是一张读卡，
            //   而读卡身上没有一格值可以被下一句话改掉（同 `.card(.opaque)` 那一档）。
            //   ⇒ 给它们一个话题只会让「换话题即弃挂起」那道闸在一张本来就
            //   什么都不挂的卡上空转。`AssistantThreadTests` 的豁免表里有它们的理由。
            return nil
        }
    }

    /// ⭐ **这一句在说哪一件事**（2026-09-01 波 1 · B1-02 新增的第二个读者）。
    ///
    /// 上面那张表本来只服务多轮的「换话题即弃挂起」；`settingsRead` 要回答的
    /// 「用户在问哪一项设置」是**同一个问题**，⇒ 复用同一张六语表。
    /// ⛔ 别为「读设置」另起一套话题词：两份话题名会让同一句话在读与多轮里落到两个话题上。
    /// ⚠️ **表序即判据**（先命中者赢），与 `namesForeignTopic` 读的是同一份顺序。
    static func topicPrior(_ utterance: String) -> String? {
        for entry in topics {
            for marker in entry.markers where topicMarkerHit(marker, in: utterance) {
                return entry.topic
            }
        }
        return nil
    }

    /// 挂起这件事**自己**占着哪几个话题（这几个话题的词不算换话题）。
    ///
    /// ⭐ 草稿卡占着 `category` 是有理由的：草稿身上真的有一格分类，
    /// 而「分类换咖啡」在一张草稿卡面前只有一种读法。
    /// 只有分类名加垫词（如「分类咖啡」）才读成补丁；「新建一个分类叫咖啡」
    /// 的残余内容使补丁为空，仍是 fresh。英文同形句的补丁本来就为空。
    static func ownTopics(of pending: AssistantPending) -> Set<String> {
        switch pending {
        case .slot(let capability, _):
            return Set([topic(forCapability: capability)].compactMap { $0 })
        case .card(.config(let capability)), .card(.receipt(let capability)):
            return Set([topic(forCapability: capability)].compactMap { $0 })
        // ⭐ `.draftSlot` 挂着的就是**那一张草稿卡**（读不出名单时要退回草稿补丁，见 `follow`）。
        //   不并进去 ⇒ 「分类换咖啡」这句在等名单时会被判成换话题。
        case .card(.logDraft), .draftSlot:
            return ["category"]
        case .card(.opaque):
            return []
        }
    }

    /// 拉丁话题保留空白与完整词边界；import 不能从 importe 中截出。
    /// CJK/混合标记仍按既有归一化子串；表内明确的 annualis/annualiz 词干保留完整变位词。
    static func topicMarkerHit(_ marker: String, in utterance: String) -> Bool {
        let latin = marker.unicodeScalars.allSatisfy {
            $0.value < 0x0250 || (0x1E00...0x1EFF).contains($0.value)
        }
        if latin {
            if marker == "annualis" || marker == "annualiz" {
                return AssistantRouterRules.icuHit(#"\b"# + marker + #"(?:e|es|ed|ing|ation|ations)\b"#, utterance)
            }
            return LedgerSentenceRules.occursAsWord(marker, in: LedgerSentenceRules.spacedNormalize(utterance))
        }
        return AssistantRouterRules.normalize(utterance).contains(AssistantRouterRules.normalize(marker))
    }

    /// 这一句话点名了**别的**话题吗。
    static func namesForeignTopic(_ utterance: String, own: Set<String>) -> Bool {
        for entry in topics where !own.contains(entry.topic) {
            if entry.markers.contains(where: { topicMarkerHit($0, in: utterance) }) { return true }
        }
        return false
    }

    // MARK: 名单那一档的两道闸：不跨名字边界 + 整名撞词（2026-09-21 审查修复 / 2026-09-22 修复批）
    //
    // ⚠️⚠️ 病灶：`normalize` 先把空白删光，两道换话题闸再在删空白后的整串上找子串 ⇒ 一份名单里
    //   前一个名字的尾巴和后一个名字的开头能拼出一个词。审查实测（按源码原样抽出两张词表复刻）：
    //   `Karen David` ⊃ 葡语「a renda」、`Jamie Terry` ⊃ 德语「miete」、`Willow Esme` ⊃「owes me」、
    //   `Pierre Capucine` ⊃ 话题词「recap」…… 常见英国名随机抽 20 人约 8% 至少撞一次 ——
    //   撞上就 `.fresh`：挂起被清、整份名单送去路由，删掉那个名字重贴也进不来了。
    // ⇒ 只在**等名单那一档、且这句切得出名单**时换判法：一个词只在下面两种情况下算命中 ——
    //   ① **整个落在某一段名字里**（逐段判；拉丁单词照旧走 `hasDomainWord` 那套整词边界）；
    //   ② 它**自带空白**（`owes me` / `app lock` / `app 锁`）且按**词边界**原样出现在保留空白的
    //      句子里（首尾补空格再比：`Joe Owes Megan` 里的 `owes me` ⛔ 不许从 `owes megan` 里截出来）。
    //   切不出名单时照旧整串判（单独一句「诊断」「导出」仍被拦 —— 它们切出来是一段，走 ①）。
    // ⚠️⚠️ 病灶二（2026-09-22 修复批，PROJECT.md §7-103 ②）：逐段判治好了跨名字拼词，但它**不分证据强弱**
    //   —— 一整段名字**本身**等于或含着一个表词，照样当场命中、整份名单 `.fresh`。撞法四种：
    //   话题词按子串认（`grace` 是 App 锁宽限、`tally` 是次数统计的旧英文名）；域内词的英文条目按词首边界认
    //   （`Ledger`、`Spender` ⊃ `spend`）；四语条目按子串认（`Gaston` ⊃ `gasto`、`Payet` ⊃ `paye`）；
    //   单字条目（`阿蚊` ⊃ `蚊`）。
    // ⚠️ 两种错的代价**不对称**，这是下面整套判据的取舍依据：
    //   · 命令被读成名单 —— 卡上当场印出来、⛔ 不落库、再贴一份就覆盖（看得见、退得回）；
    //   · 名单被读成新话题 —— 挂起被清、问句随之撤下（`SmartSettingsView.retireQuestion`），
    //     之后再贴也进不来，只能到 AA 计算器里手填或把原句重说一遍（⚠️ 旧碑写「代价便宜得多」，写轻了）。
    // ⇒ 两条收法，都只在**等名单这一档、且这句切得出名单**时生效：
    //   ⓐ `splitNameLikeMarkers`：这个词整个本身就是一个常见人名 ⇒ 逐段判时**不算命中**。
    //   ⓑ 其余命中分强弱（`isNamesSlotWeakEntry`）。弱命中**只在这句长得像一份名单时**才让路：
    //     `weakHitsKeepNames` = 排版像名单（`isListShaped`）**并且**至少有一段一个表词都没撞
    //     （`namesHaveCleanSegment`）。强命中照旧当场 `.fresh`，⛔ 一个字不放宽。
    // ⚠️ 为什么空格隔开的那一种只收 ⓐ、⛔ 不看结构：`Gaston Tom` 与 `open budget` 在代码侧**逐字同形**
    //   （若干个没标记的词，其中一个是表词），没有可靠信号分得开。⛔ 也别拿大小写当判据 ——
    //   输入框自己会大写句首，`Export` / `Budget` / `Recap` 这一族单词命令与一个人名逐字同形。
    // ⚠️ 在案四类（照旧整句交路由，落点与修复前逐字相同）：① 单行、只用空格隔开、撞的不是豁免词
    //   （`Gaston Tom` / `阿蚊 小王` / `Tom Ledger Ben`）；② 中文多字昵称（`口袋`，与「打开口袋」同形）；
    //   ③ 两人都撞词的逗号句（`Gaston, Payet`，与 `Export, CSV` 同形）；④ 带句读被切段器整份拒掉的写法
    //   （`Tom, Grace, Ben.` —— 句读闸是它自己的设计，碑在 `LedgerSentenceRules.splitNameStoppers`）。
    // ⛔ 别为了躲某个名字去改 `topics` / `domainLexicon`：改一个词评测台 golden 要重录，App 锁宽限与
    //   次数统计那两条路由也会跟着断。豁免只许加在 `splitNameLikeMarkers` 上。

    /// ⓐ **整个词本身就是一个常见人名**的表词（归一化形态）—— 名单这一档逐段判时⛔ 不算命中。
    ///
    /// ⚠️⚠️ 收词标准只有一条：**这个词单独出现在一份名单里时，它压倒性地更可能是一个人的名字。**
    ///  · `grace` —— 英语世界的常见女名，本仓把它当 App 锁「宽限」的英文标记；
    ///  · `tally` —— 中文圈常见的英文昵称，本仓把它当「次数统计」的旧英文名。
    /// ⛔ **别往这张表里加常用命令词**（budget / export / recap / rule / ledger …）：语料里就有用户
    ///   单说 `budget` / `export` / `compact`，豁免它们等于在这一档把一句真命令吃成人名。
    /// ⚠️ 豁免的代价（已知、可见、退得回）：等名单这一档里 `grace` / `grace period` / `turn off grace` /
    ///   `tally` / `open tally` / `打开 tally` / `totally fine` 会被读成名单 —— 卡上印出来、不落库、
    ///   再说一句就覆盖。收下它换的是「所有写法的 Grace / Tally 都留在卡上」。
    /// ⚠️ 多词条目不受影响：`tally card` 归一化后是 `tallycard` ≠ `tally`，照旧按词边界认（强命中）。
    /// ⭐ 漂移读者在 `AssistantThreadTests`：每个词都必须真的在 `topics` 或 `domainLexicon` 里
    ///   （词表哪天删了这个词，这里就是一条空豁免）。
    static let splitNameLikeMarkers: Set<String> = ["grace", "tally"]

    /// 域内词表在名单这一档的那一份：`domainLexicon` 去掉 ⓐ 的豁免词。
    /// ⚠️ 只算一次，⛔ 别在闸里现过滤。逐段扫的时候读的是下面那张**预先归一化**的表。
    static let domainLexiconWithinNames: [String] = AssistantRouterRules.domainLexicon.filter {
        !splitNameLikeMarkers.contains(AssistantRouterRules.normalize($0))
    }

    // MARK: 等名单那一档的预归一化静态表（§7-104 性能，判据一个字没动）
    //
    // ⚠️ 病灶：等名单那一档 `follow` 对名单里**每一段**都把上面那张表整张扫一遍，每一条都现算
    //   `normalize`（`domainEntryMatches` 里两遍）、字母计数与强弱判定；话题词也是每段、每个标记
    //   现算一遍。这一档跑在主线程上（助手页的 `@MainActor` 方法里），名单越长越慢。
    // ⇒ 条目自己那一半的归一化与强弱只看条目本身（外加常量 `draftFieldKeys` / `splitNameLikeMarkers`），
    //   在这里各算一次；每次调用只剩「这一段 / 这一句」自己那一半。
    // ⛔ 只是搬家：每张表都与原表一一对应（顺序、条数、逐条的值），漂移读者在
    //   `AssistantThreadSplitNameCollisionTests`；四个闸函数的入参与结论逐字照旧。

    /// `domainLexiconWithinNames` 逐条预先归一化 + 强弱（顺序、条数一一对应）。
    static let domainNeedlesWithinNames: [(needle: AssistantRouterRules.DomainNeedle, weak: Bool)] =
        domainLexiconWithinNames.map { (AssistantRouterRules.domainNeedle($0), isNamesSlotWeakEntry($0)) }

    /// `domainLexicon` 里**自带空白**的多词条目，按词边界比对用的形态（`" " + spacedNormalize + " "`）。
    /// ⚠️ 取的是全表（⛔ 不是 `domainLexiconWithinNames`）—— 与 `hasDomainWordWithinNames` 原文同源。
    static let multiWordDomainSpaced: [String] = AssistantRouterRules.domainLexicon
        .filter { $0.contains(where: \.isWhitespace) }
        .map { " " + LedgerSentenceRules.spacedNormalize($0) + " " }

    /// `topics` 逐个标记预先归一化（顺序与 `topics` / `markers` 一一对应）。
    struct NamesSlotMarker: Sendable {
        /// 原样的标记（`isNamesSlotWeakEntry` / 测试读的是它）。
        let marker: String
        /// `normalize(marker)`。
        let needle: String
        /// 自带空白时按词边界比对用的形态（`" " + spacedNormalize + " "`），否则 nil。
        let spaced: String?
        /// `isNamesSlotWeakEntry(marker)`。
        let weak: Bool
    }

    /// `topics` 的预归一化那一份：每个话题一行，标记顺序照旧。
    static let topicNeedles: [(topic: String, markers: [NamesSlotMarker])] = topics.map { entry in
        (entry.topic, entry.markers.map { marker in
            NamesSlotMarker(marker: marker,
                            needle: AssistantRouterRules.normalize(marker),
                            spaced: marker.contains(where: \.isWhitespace)
                                ? " " + LedgerSentenceRules.spacedNormalize(marker) + " " : nil,
                            weak: isNamesSlotWeakEntry(marker))
        })
    }

    /// 草稿格子名（`draftFieldMarkers` 的归一化形态）。⛔ 它们**永远算强命中** ——
    /// 用户在这一档说 `category` / `merchant` / `金额` 是在改草稿的一格，⛔ 不是在报一个人名。
    static let draftFieldKeys: Set<String> = Set(
        draftFieldMarkers.flatMap(\.markers).map(AssistantRouterRules.normalize))

    /// 一个词一旦撞上，它是**弱证据**吗（判据见上面 ⓑ 那段）。
    ///
    /// 弱 = 一个人名**可能**长成这样：不带空白、不是草稿格子名，并且二选一 ——
    /// 恰好一个汉字（今天整张表里只有「蚊」一条），或者不含汉字、至少三个字母。
    /// 强 = 其余全部：多词条目（`app lock`）、多字汉字词（`花了` / `口袋`）、
    /// 两个字母以内的词（`aa`）、没有字母的记号（`≈`）、草稿格子名。
    /// ⚠️ 汉字区间与 `AssistantRouterRules` / `LedgerSentenceRules` 那几处逐字同源。
    static func isNamesSlotWeakEntry(_ entry: String) -> Bool {
        guard !entry.contains(where: \.isWhitespace) else { return false }
        let needle = AssistantRouterRules.normalize(entry)
        guard !needle.isEmpty, !draftFieldKeys.contains(needle) else { return false }
        let hanCount = needle.filter(isHanCharacter).count
        if hanCount > 0 { return needle.count == 1 }
        return needle.filter(\.isLetter).count >= 3
    }

    /// 汉字吗（CJK 基本区 + 扩展 A，与切段器那几处同一个区间）。
    static func isHanCharacter(_ char: Character) -> Bool {
        guard let scalar = char.unicodeScalars.first else { return false }
        return (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
    }

    /// 只有弱命中时，这一句仍然读成名单吗。
    /// ⚠️ 两条**都**要成立：句子的排版像一份名单，而且名单里至少有一段一个表词都没撞。
    /// 后一条挡的是 `Export, CSV` / `Gaston, Payet` 这种「每一截都是表词」的形状。
    static func weakHitsKeepNames(_ utterance: String, names: [String]) -> Bool {
        isListShaped(utterance) && namesHaveCleanSegment(names)
    }

    /// 这一句的**排版**像一份粘进来的名单吗（键盘在一句话里打不出来的形状）。
    ///
    /// 三种任一即可：分行；接龙序号（`hasCountedListMarkers`）；按切段器自己的分隔符表
    /// （`splitNameSeparators`，顿号 / 逗号 / 零宽字符）切出**至少两截**且**每截都不带空白**。
    /// ⚠️ 最后一条的「每截一个词」是要害：`no, show recap` 的第二截带空白 ⇒ 不是名单排版。
    /// ⚠️ 判据复用切段器自己的两张表，⛔ 别在这里另起一张（两份判据必然各自漂移）。
    /// ⚠️ 取的是「至少两截」，所以 `Tom, Gaston` 这种按问句教的写法写出来的两人名单读得成；
    ///   代价是 `ok, budget` 这类两截命令会被误读（看得见、再说一句就回得来）。
    ///   收紧成「至少三截 / 只认顿号」会丢掉问句自己教的写法，判定不值 —— 真机上如果两截逗号
    ///   命令常见，这里一行就能改。
    static func isListShaped(_ utterance: String) -> Bool {
        // ⚠️ 先 trim 两端：一句普通话尾巴上带个回车，⛔ 不该因为那个回车就变成名单形状
        //   （过期豁免那条路吃的是原样 utterance，失败方向是把新话题读成跟进）。
        let utterance = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !utterance.isEmpty else { return false }
        if utterance.contains(where: \.isNewline) { return true }
        if hasCountedListMarkers(utterance) { return true }
        let parts = utterance
            .split(whereSeparator: { LedgerSentenceRules.splitNameSeparators.contains($0) })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard parts.count >= 2 else { return false }
        return parts.allSatisfy { !$0.contains(where: \.isWhitespace) }
    }

    /// 接龙序号排版：`splitNameListMarker` 至少命中两次，而且序号正好是 1…n（逐个加一）。
    /// ⚠️ 「1…n」这一条不能省：德语日期句 `vom 1. bis 25.` 也命中两次，但它不是接龙。
    static func hasCountedListMarkers(_ utterance: String) -> Bool {
        let text = utterance as NSString
        let matches = LedgerSentenceRules.splitNameListMarker.matches(
            in: utterance, range: NSRange(location: 0, length: text.length))
        guard matches.count >= 2 else { return false }
        for (index, match) in matches.enumerated() {
            let digits = text.substring(with: match.range).filter { $0.isNumber && $0.isASCII }
            guard let number = Int(digits), number == index + 1 else { return false }
        }
        return true
    }

    /// 这份名单里有**一段干净的**吗（对全部话题词与 `domainLexiconWithinNames` 都没撞）。
    /// ⚠️ ⓐ 的豁免词不算撞 —— 否则 `Grace, Gaston` 会因为 Grace 那一段「撞了 grace」而整份交路由。
    static func namesHaveCleanSegment(_ names: [String]) -> Bool {
        for name in names {
            let text = AssistantRouterRules.normalize(name)
            // 话题词：全部话题（⛔ 不看 own），豁免词与空标记不算撞。
            let topicHit = topicNeedles.contains { entry in
                entry.markers.contains { marker in
                    !marker.needle.isEmpty && !splitNameLikeMarkers.contains(marker.needle)
                        && text.contains(marker.needle)
                }
            }
            if topicHit { continue }
            let lowered = name.lowercased()
            let domainHit = domainNeedlesWithinNames.contains { entry in
                AssistantRouterRules.domainNeedleMatches(
                    entry.needle, normalizedText: text, loweredText: lowered)
            }
            if !domainHit { return true }
        }
        return false
    }

    /// 一个词在名单这一档算不算命中（判据见上面那两段）。
    /// ⚠️ ⓐ 的豁免词在这里当场返回 false —— 它整个本身就是一个常见人名。
    /// ⚠️ 豁免只认**整个条目**：`tally card` 归一化后是 `tallycard`，不在豁免表里，照旧按词边界认。
    /// ⚠️ 现算版（签名不变，给测试与零散调用点）；`namesForeignTopic(_:own:names:)` 读的是
    ///   预归一化那一支（`markerWithinNames(_:normalizedNames:utterance:spacedUtterance:)`），两支同一份判据。
    static func markerWithinNames(_ marker: String, names: [String], utterance: String) -> Bool {
        let spaced = marker.contains(where: \.isWhitespace)
            ? " " + LedgerSentenceRules.spacedNormalize(marker) + " " : nil
        let prepared = NamesSlotMarker(marker: marker,
                                       needle: AssistantRouterRules.normalize(marker),
                                       spaced: spaced,
                                       weak: isNamesSlotWeakEntry(marker))
        var spacedUtterance: String?
        return markerWithinNames(prepared,
                                 normalizedNames: names.map(AssistantRouterRules.normalize),
                                 utterance: utterance,
                                 spacedUtterance: &spacedUtterance)
    }

    /// 上面那一支的预归一化版。`spacedUtterance` 是**惰性**算一次的
    /// `" " + spacedNormalize(utterance) + " "`（只有多词标记才要它，同一次闸里共用）。
    static func markerWithinNames(_ marker: NamesSlotMarker,
                                  normalizedNames: [String],
                                  utterance: String,
                                  spacedUtterance: inout String?) -> Bool {
        let needle = marker.needle
        guard !needle.isEmpty, !splitNameLikeMarkers.contains(needle) else { return false }
        if normalizedNames.contains(where: { $0.contains(needle) }) { return true }
        guard let spacedMarker = marker.spaced else { return false }
        let spaced: String
        if let cached = spacedUtterance {
            spaced = cached
        } else {
            spaced = " " + LedgerSentenceRules.spacedNormalize(utterance) + " "
            spacedUtterance = spaced
        }
        return spaced.contains(spacedMarker)
    }

    /// 换话题闸的名单版：`names` 为 nil（这句切不出名单）时逐字就是 `namesForeignTopic(_:own:)`。
    /// ⚠️ 命中一个词之后**先分强弱**（ⓑ）：强命中当场 `.fresh`（与修复前逐字相同）；
    ///   弱命中记下来接着往下扫 —— 后面还有强命中的话照样当场走人。
    static func namesForeignTopic(_ utterance: String, own: Set<String>, names: [String]?) -> Bool {
        guard let names else { return namesForeignTopic(utterance, own: own) }
        let normalizedNames = names.map(AssistantRouterRules.normalize)
        var spacedUtterance: String?
        var weakHit = false
        for entry in topicNeedles where !own.contains(entry.topic) {
            for marker in entry.markers
            where markerWithinNames(marker, normalizedNames: normalizedNames,
                                    utterance: utterance, spacedUtterance: &spacedUtterance) {
                if !marker.weak { return true }
                weakHit = true
            }
        }
        return weakHit && !weakHitsKeepNames(utterance, names: names)
    }

    /// 域内词逃生口的名单版：逐段过 `domainLexiconWithinNames`（同一套条目、同一套词边界
    /// `domainEntryMatches`，读的是预归一化那一份 `domainNeedlesWithinNames`），再补上自带空白的
    /// 多词条目在保留空白的原句上按词边界找（`multiWordDomainSpaced`）。
    /// ⚠️ 逐段那一半同样分强弱（ⓑ）；多词条目那一半**一个字没动**，仍然恒为强命中。
    static func hasDomainWordWithinNames(_ names: [String], utterance: String) -> Bool {
        var weakHit = false
        for name in names {
            let text = AssistantRouterRules.normalize(name)
            let lowered = name.lowercased()
            for entry in domainNeedlesWithinNames
            where AssistantRouterRules.domainNeedleMatches(
                entry.needle, normalizedText: text, loweredText: lowered) {
                if !entry.weak { return true }
                weakHit = true
            }
        }
        let spaced = " " + LedgerSentenceRules.spacedNormalize(utterance) + " "
        if multiWordDomainSpaced.contains(where: { spaced.contains($0) }) { return true }
        return weakHit && !weakHitsKeepNames(utterance, names: names)
    }

    /// 挂起这件事属于哪个动词（换动词也是换话题）。
    /// ⚠️ 两个非注册表键（批量 / 记一笔的回执）返回 nil —— 那两张卡本来就只认「不要了」。
    static func ownVerb(of pending: AssistantPending) -> AssistantVerb? {
        switch pending {
        case .slot(let capability, _), .card(.config(let capability)):
            return topic(forCapability: capability) == nil ? nil : .configure
        case .card(.receipt(let key)):
            return topic(forCapability: key) == nil ? nil : .configure
        case .card(.logDraft), .card(.opaque), .draftSlot:
            // ⚠️⚠️ **草稿卡刻意不过这道闸**（实测红出来的，写下来免得下一轮加回去）：
            //   一次草稿补丁最标准的说法是「改成 900」「分类换咖啡」「店名改成 Tesco」——
            //   `AssistantRouterRules.prior` 对这三句给的都是 `.configure`（「改成」「分类」
            //   都在配动词的标记表里），于是这道闸会把**场景 3 的全部门面句**判成换话题。
            //   ⭐ 草稿那条路本来就有两道更合身的闸：话题词表（说别的设置就作废）
            //   与残余闸（整句不是「都在说这一格」就作废），⛔ 不需要第三道。
            // ⚠️ 等名单那一档（`.draftSlot`）更狠：一整行裸人名过 `prior` 多半给不出动词，
            //   但只要给出任何一个 ≠ own 的动词就整句 `.fresh`。这道闸对它恒不生效，
            //   靠话题闸 + `follow` 里那条逃生口（带 ASCII 数字 / 带域内词 ⇒ `.fresh`）兜着 ——
            //   ⛔ 两条改动必须同一轮：只关这道闸不加逃生口，「星巴克 32」会赖在名单这一问上。
            return nil
        }
    }

    /// ⭐ **第二道换话题闸：这一句自己带着别的动词的信号吗。**
    ///
    /// 话题词表挡的是「说的是另一件设置」；这一条挡的是「说的是另一种动作」——
    /// 「这个月花了多少」里一个话题词都没有，但它明摆着是一句**查账**，
    /// ⛔ 不该被读成对「预算改成多少」那个问题的回答。
    ///
    /// ⚠️ ⛔ **裸金额那一档必须排除**（`<amount>` 那个哨兵）：`AssistantRouterRules.prior`
    /// 对「800 块」给的是 `.log`，而那恰恰是一次填槽最标准的形状。
    /// ⚠️ 这里读的是 `verbMarkers`（**投票表**），⛔ 不是域内闸门 —— 两张表的分工
    /// 在 `AssistantRouterRules.domainLexicon` 的碑上写着，别合并。
    static func namesAnotherVerb(_ utterance: String, own: AssistantVerb?) -> Bool {
        guard let own, let hit = AssistantRouterRules.prior(utterance) else { return false }
        // ⭐ 2026-09-05：`<amount>` 之外又多了三个**形状**哨兵（`<short-log>` / `<activity>` /
        //    `<batch-scope>`，碑在 `AssistantRouterRules.prior`）—— 它们都不是用户说出口的动词，
        //    而「大概 35 吧」「£1,500」这类填槽句恰恰长成短句形状。P10 审计语料实跑：不排除它们，
        //    六段对话从 PASS 翻成 FAIL（填槽被读成新话题）。`<settingsRead>` 照旧算数（那是真的一句读设置）。
        // ⭐ 2026-09-07：`<last-when>` 与 `<settingsRead>` 同档 ——「上次去星巴克是什么时候」是用户说出口的
        //    一整句问话（碑在 `AssistantRouterRules.hasLastOccurrenceShape`），⛔ 不是填槽形状。
        //    实跑（挂起「预算改成多少」的数值格）：不算它，「上次去星巴克是哪天」落 `.unresolved`
        //    （屏幕上再问一次「没读出一个数」）；算了它，两句都落 `.fresh`。「800 块」「大概 35 吧」照旧 `slotValue`。
        // ⭐ 2026-09-08：`<last-when>` / `<topic-question>` / `<polar-question>` 与 `<settingsRead>` 同档 —— 它们是从**真的标记**
        //    推出来的一句问话（「上次去星巴克是哪天」「房租付了吗」「这个月超预算了吗」），⛔ 不是填槽句的形状；
        //    卡在场时它们是新话题（否则草稿卡会把一句问话吃成填槽）。其余尖括号哨兵照旧排除。
        guard !(hit.marker.hasPrefix("<")
                && !["<settingsRead>", "<last-when>", "<topic-question>", "<polar-question>"].contains(hit.marker))
        else { return false }
        return hit.verb != own
    }

    /// 这一句长得像「在回答刚才那个问题」吗（值那一档专用）。
    /// 判据：**要么带着动作词/字段标记，要么整句就是那个值**。
    ///
    /// ⭐ 它挡的是这条链上最贵的一种错：确认卡还在屏幕上时用户打了一句
    /// 「星巴克 32」—— 那是一笔新账，⛔ 不是把预算改成 32。
    static func isFollowUpShape(_ utterance: String, value: String?) -> Bool {
        if hasAmendShape(utterance) { return true }
        // ②b：先挖掉值、再剥句首/句尾垫词（「大概 35 吧」「about 1500」「no, 1900」「1500 a month」）。
        return !hasContentBeyondTokens(utterance, removing: [value].compactMap { $0 }, edgeExtra: [])
    }

    // MARK: 5.2 短语表（闸门 ②：「不要了」与「撤销刚才那个」）

    /// ⚠️⚠️ **这两张表按「整句相等」判，⛔ 不按子串。** 理由是它们与能力词表撞车：
    /// 「取消」既是「把这张卡撤下去」也是 `budgetClear` 的标记（「取消预算」）。
    /// 整句相等把两者干净地分开 —— 「取消」是前者，「取消预算」是后者。
    /// ⛔ 别改成 `contains`：那会让「取消预算」在任何一张卡面前都变成「算了」。
    /// ⚠️ 「never mind」与「nevermind」归一化之后是同一条，⛔ 别两种都列（`normalize`
    /// 删空白）—— 同 `topics` 里「app 锁」那条。
    static let dismissPhrases: [String] = AssistantLexiconL10n.merge(base: [
        "不要了", "不用了", "算了", "取消", "别改了", "不改了", "先不改", "关掉这个吧",
        // ⭐ 2026-09-05 审计 ④：口语的「不弄了」一族（语料实跑落 `unresolved`，App 回「没读出一个数」）。
        //    英文同批 `drop it` / `scrap that`；⛔ `skip it` 不收 —— 周期账到期卡上它是 `recurringSkipDue`。
        "不弄了", "不搞了", "不做了",
        "cancel", "cancel that", "never mind", "forget it",
        "no thanks", "leave it", "stop", "drop it", "scrap that", "scrap it",
    ], AssistantLexiconL10n.tDismiss)

    /// 「撤销刚才那个」。⚠️ 同样整句相等。
    /// ⚠️ 它只在**回执**面前是撤销；卡还没落库时说「撤销」= 「算了」（见 `follow`）。
    static let undoPhrases: [String] = AssistantLexiconL10n.merge(base: [
        "撤销", "撤销刚才那个", "撤销刚才那条", "撤销刚刚那个", "撤销刚才",
        "撤回", "撤回刚才那个", "改回去", "改回来", "恢复原样",
        "undo", "undo that", "undo it", "revert that", "revert it", "put it back",
    ], AssistantLexiconL10n.tUndo)

    // MARK: 5.2b 「这笔分给谁？」面前不是名单的那两张整句表（2026-09-21，§7-103 ④）
    //
    // ⭐⭐ **病灶**（基线 `ed593c7` 本机探针，问句在场）：名单下限是 1 个名字（「我 + 小王」
    //    是合法答话），而一句不带标点的短应答在**形状**上与一个名字分不开 ⇒ ⓒ 把它收成名单：
    //    好的 / 嗯 / 收到 / 谢谢 / 不用 / 没有 / ok / sure / thanks / no / oui / merci / ja /
    //    danke / vale / gracias / sim / obrigado 一律 `draftNames(names=1)`；
    //    hold on / just me / no need / não precisa 是 `names=2`；let me check 是 `names=3`。
    //    更贵的一格：名单读到之后挂起**仍留在这一档**（为了「再贴一份就覆盖」），于是一句
    //    「谢谢」能把 24 人的名单整份盖成一个叫「谢谢」的人 —— 钱会跟着 K 变。
    //
    // ⭐⭐ **为什么这里可以有一张六语词表**（`LedgerSentenceRules.splitNames` 上那句
    //    「⛔ 别为此补一张『好的 / ok / 稍等』词表」是对**切段器**说的，本批已就地收窄）：
    //  ① ⛔ 不进切段器 —— 那边照旧一份只判形状的判据，`splitNames` 函数体一个字节没动；
    //  ② 与 `dismissPhrases` **同形**：整句相等（`matchesPhrase`）、中英基表 + 四语块、
    //     排在名单判据前面 —— 同一个函数里早就有这个先例；
    //  ③ 两个方向的失败都**零写入、都看得见**：收多了（一个真名字恰好是表里的词）卡上
    //     没有「名单」那一行，用户到 AA 计算器里手填；收少了（表外的一句）卡上印出那个词
    //     本身，再贴一份就覆盖。⇒ ⛔ 一分钱都不会被静默写下（红线 12）。
    //
    // ⚠️ **收词标准**（拿不准就不收 —— 表外的误读看得见、可覆盖，比吃掉一个真名字便宜）：
    //  · 称谓（大家 / everyone）⛔ 不收：它们是「谁」的回答，只是回得不够细；
    //  · 常见名字 / 昵称 ⛔ 不收 —— 所以表里**没有** k / kk / skip（KK 是中文圈常见字母昵称，
    //    Skip 是英文昵称）；
    //  · 例外只给「那门语言最常见的应答」，代价是其中几条同时是真实教名 / 昵称。⚠️ 本机逐条过闸
    //    实测到的：fr `parfait`（Parfait）、es `vale` / `claro` / `perfecto`、pt `sim`、en/es `no`，
    //    另有 es `si` 撞英文昵称 Si。⛔ 这份名单靠人工过表得来、⛔ 不是穷举证明。这是**在案代价**：
    //    那一个人的名字单独贴进来收不进去，
    //    到 AA 计算器里手填（见 §7-103 ④）。
    //
    // ⚠️ 两张表 + `dismissPhrases` + `undoPhrases` **两两不许有交集**（`AssistantThreadTests`
    //    的 `tablesHaveNoDuplicates` 钉着）；两张表也**只在等名单那一档**被读到 ——
    //    别的挂起（预算槽 / 普通草稿卡 / 回执卡）一个字都不读它们，读法逐字照旧。

    /// 不是名单的一整句：**应答 / 谢谢 / 不用·没人·不知道 / 办完了**。
    /// 落点（问句在场时）是 `.draftNames([])` —— 撤问句、卡留着、零写入。
    /// ⚠️ 第四族「办完了」说的是「我自己已经记过了」，与回绝同一个落点：这一问不必再答。
    static let splitNamesNonAnswers: [String] = AssistantLexiconL10n.merge(base: [
        // —— 应答
        "好", "好的", "好滴", "好哒", "好嘞", "嗯", "嗯嗯", "哦", "噢", "行", "可以", "收到",
        "知道了", "明白", "没问题", "是的", "对", "对的", "没事", "没关系",
        "ok", "okay", "sure", "yes", "yeah", "yep", "yup", "fine", "cool", "alright", "all right",
        "got it", "sounds good", "sounds great", "will do", "sure thing",
        "no problem", "no worries", "all good",
        // —— 谢谢
        "谢谢", "谢了", "多谢", "感谢",
        "thanks", "thank you", "thx", "cheers", "thanks mate", "cheers mate", "bye",
        // —— 不用 · 没人 · 不知道
        "不用", "不需要", "不要", "不是", "不对", "没有", "没人", "不分", "不用分", "不aa", "不用aa",
        "就我", "只有我", "我自己", "不知道",
        "no", "nope", "nah", "no need", "not needed", "not now", "none", "nobody", "no one",
        "just me", "only me", "don't split", "no split", "no idea", "not sure", "dunno", "idk",
        // —— 办完了（「不用你记，我自己记过了」）
        "记好了", "记了", "已经记了", "记过了", "分好了", "搞定", "好了",
        "done", "all done", "already done", "logged", "already logged", "i logged it",
    ], AssistantLexiconL10n.tSplitNamesNonAnswer)

    /// 「稍等，我去拿名单」。⭐ 与上面那张**分开的唯一理由是落点不同**：
    /// 这一族是一句承诺，问句要**留在屏上**（`.draftNamesLater`），⛔ 不是回绝。
    /// ⚠️ 它在名单读到之后**也给** —— 「稍等，我再补两个人」时撤掉问句同样是失约。
    static let splitNamesWaitReplies: [String] = AssistantLexiconL10n.merge(base: [
        "稍等", "等一下", "等等", "等会", "等会儿", "待会", "待会儿", "马上", "一会儿", "稍后",
        "晚点", "还没", "还没有",
        "wait", "hold on", "hang on", "one sec", "one second", "one moment", "one minute",
        "later", "let me check", "not yet",
    ], AssistantLexiconL10n.tSplitNamesWait)

    /// 一整句（或**每一段**）都落在某张整句表里吗 —— 等名单那一档专用。
    ///
    /// ⚠️ 两道判据缺一不可：
    ///  · 整句走 `matchesPhrase`（剥标点 / 垫词 / 一个尾缀）—— 「好的！」「thanks mate」；
    ///  · 切得出的每一段都在表里 —— 「好的，谢谢」「嗯嗯 好的」（切段器按空白与顿号逗号切）。
    /// ⛔ **不许改成「任一段在表里」**：那会让「好的 小王」整句被判成不是名单 ——
    ///   一个真名字就这么没了，而屏幕上什么都不说。混着真名字的那一段照旧进名单
    ///   （K 多 1、sheet 里看得见，在案代价见 §7-103 ④）。
    static func isWholeNonNameReply(_ utterance: String,
                                    segments: [String]?,
                                    in table: [String]) -> Bool {
        if matchesPhrase(utterance, in: table) { return true }
        guard let segments, segments.count >= 2 else { return false }
        return segments.allSatisfy { matchesPhrase($0, in: table) }
    }

    /// ⭐ 2026-09-05 审计 ④：整句相等之外多认一档**位置性**放宽 —— 剥句末标点（「算了。」）、
    /// 句首/句尾垫词（「nah, leave it」）与一个尾缀（「算了吧」「undo that please」「cancel it」）。
    /// ⚠️ 每剥一层比一次（「leave it」剥到「leave」就不在表里了，⛔ 不能剥到底再比）；
    /// 句首与句尾两个方向**都要试**（「算了吧」：先剥句首的「算」就永远剥不出「算了」）—— 每层的候选
    /// 只有一两个，深度封顶 `phraseStripDepth`，穷举得起。
    /// ⛔ 仍然不是 `contains`：「取消预算」剥不掉「预算」，照旧不是「算了」。
    /// - Parameter trailingFillersStay: true ⇒ 句**尾**只剥标点与 `phraseTails`（please / then / 吧 …），⛔ 不剥 `edgeFillers`；
    ///   句首照旧全剥（「ok, undo that」「nah, forget it」）。给「复合撤回」那一路用（`AssistantRouterRules.compoundUndoRetractsCommand`）：
    ///   填槽垫词里有句尾的 on / from，照常剥会把「Blur my amounts, leave it on」的「leave it on」剥成「leave it」（一条「算了」）
    ///   ⇒ 一句肯定指令被当成撤回（v30 2026-10-31，`B097Round3RetractionTests.notRetraction`）。默认 false：其余读者逐字照旧。
    static func matchesPhrase(_ utterance: String, in table: [String], trailingFillersStay: Bool = false) -> Bool {
        let keys = Set(table.map(AssistantRouterRules.normalize))
        let text = LedgerSentenceRules.spacedNormalize(utterance)
        let whole = AssistantRouterRules.normalize(text)
        guard !whole.isEmpty else { return false }
        if keys.contains(whole) { return true }
        let needles = edgeNeedles(extra: phraseTails)
        let suffixNeedles: [String]? = trailingFillersStay
            ? phraseTails.map(LedgerSentenceRules.spacedNormalize).filter { !$0.isEmpty }.sorted { $0.count > $1.count }
            : nil
        var seen: Set<String> = [text]
        var frontier: [String] = [text]
        for _ in 0..<phraseStripDepth {
            var next: [String] = []
            for current in frontier {
                for candidate in edgeStripCandidates(current, needles: needles, suffixNeedles: suffixNeedles)
                where !seen.contains(candidate) {
                    seen.insert(candidate)
                    let key = AssistantRouterRules.normalize(candidate)
                    guard !key.isEmpty else { continue }
                    if keys.contains(key) { return true }
                    next.append(candidate)
                }
            }
            if next.isEmpty { break }
            frontier = next
        }
        return false
    }

    /// 短语路最多剥几层。⚠️ 上界不是旋钮：「nah, leave it please」= 标点 + 两个词 = 3 层。
    static let phraseStripDepth = 4

    /// 短语表允许的**尾缀**（④）。⚠️ 只在 `matchesPhrase` 里用（作为 `edgeFillers` 之外的 extra）。
    static let phraseTails: [String] = [
        "吧", "了", "啦", "呗", "哦", "呀", "一下",
        "please", "pls", "then", "thanks", "it", "that", "now",
    ]

    // MARK: 5.3 草稿的格子与填空词（闸门 ③：这一句在改哪一格）

    /// 草稿字段的**标记**。⚠️ 中英同批；⛔ 通用词不收（理由同 `topics`）。
    /// ⚠️ 「分类」同时是 `topics` 里的一个话题词 —— 那是有意的：草稿卡把 `category`
    /// 这个话题**占为己有**（`ownTopics`），别的卡面前它照旧是换话题。
    static let draftFieldMarkers: [(field: LedgerSentenceField, markers: [String])] = [
        (.date, AssistantLexiconL10n.merge(base: ["日期", "那天", "date"], AssistantLexiconL10n.tDraftDate)),
        (.category, AssistantLexiconL10n.merge(base: ["分类", "归到", "category"], AssistantLexiconL10n.tDraftCategory)),
        // ⭐ 2026-09-05 审计 ⑥：「商家 / 店家 / 店铺」是用户对着草稿卡最常用的三个店名叫法（语料实跑
        //    「商家是麦当劳」落 fresh → 域外，同段「商户是麦当劳」✓）；英文同批补 `store name` / `vendor`
        //    （⛔ 裸 `store` / `shop` 不收：`coffee shop 32` 是一笔新账；`hits` 对拉丁标记走词边界，
        //    `vendor` 不夹在别的常用词里）。
        (.merchant, AssistantLexiconL10n.merge(base: ["店名", "商户", "商家", "店家", "店铺", "收款人",
                                                      "merchant", "shop name", "store name", "vendor", "payee"],
                                               AssistantLexiconL10n.tDraftMerchant)),
        (.amount, AssistantLexiconL10n.merge(base: ["金额", "价格", "amount", "price"], AssistantLexiconL10n.tDraftAmount)),
    ]

    /// 「把它改成 X」这一族的动作词。⛔ **只在挂起在场时读它** ——
    /// 它们全是通用词，单独看什么也说明不了。
    static let amendVerbs: [String] = AssistantLexiconL10n.merge(base: [
        "改成", "改为", "换成", "改到", "设成", "设为", "调成", "变成", "应该是",
        // ⭐ 2026-09-05 审计 ⑦（held-out 证据，如实写）：英文用户对语言/币种卡最常用的动词恰恰是
        //    `switch`（「switch it to French」落 fresh → 域外，同段「change it to French」✓）；
        //    中文同批补「切换成 / 切换到」。
        "切换成", "切换到",
        "make it", "change it to", "set it to", "should be", "instead",
        "switch it to", "switch to",
    ], AssistantLexiconL10n.tAmendVerbs)

    /// 残余闸要剪掉的**没有内容的字**。⚠️ 收窄标准：剪掉它不会让任何一句
    /// 「其实在说别的事」的话变成空 —— 所以这里只有代词、助词、系动词与那几个动作词。
    /// ⛔ 名词一个都不收。
    static let fillerWords: [String] = AssistantLexiconL10n.merge(base: [
        "把", "这", "那", "它", "的", "了", "吧", "呢", "是", "改", "换", "成", "为",
        "要", "请", "帮我", "一下", "记", "笔", "钱",
        // ⚠️ 语气/指代那一批（评测语料实测补：「**其实**是垫付的」剪光档位词之后
        //    剩下「其实」两个字，整句会被残余闸判成「还有别的内容」）。
        "其实", "就是", "应该", "刚才", "这个", "那个",
        "it", "its", "it's", "a", "an", "the", "is", "was", "to", "into", "as",
        "that", "this", "my", "make", "change", "set", "please", "instead",
        "actually", "of", "for", "and", "s",
    ], AssistantLexiconL10n.tFillerWords)

    /// ⭐ **残余闸：整句话是不是「都在说这一格」。**
    ///
    /// 判法与 `LedgerQueryRules.hasContentBeyondMarkers` 同族：把认出来的东西
    /// 逐个剪掉（长的先剪），剩下还有字母/数字就说明这句话里有**别的内容** ——
    /// 那它多半不是一次跟进，而是一句新话。
    ///
    /// ⚠️ 这道闸是「宁可读成新话题」那条纪律的主力：
    ///   ·「32」→ 剪掉金额 → 空 → 是跟进；
    ///   ·「星巴克 32」→ 剪掉金额 → 还剩「星巴克」→ 不是跟进（那是新的一笔账）。
    ///
    /// ⭐⭐ **§7-工程-20（2026-08-19 R-Q 修）：序数后缀。**
    /// 追问「哪一天开始」之后用户答「the 5th」—— 金额判据读得出 `5`，
    /// 但剪掉 `5` 之后还剩一个 `th`，整句被判成「还有别的内容」= 一句新话，挂起被丢掉。
    /// ⚠️⚠️ **修法刻意不是把 `th` 加进 `fillerWords`**：那张表是**全局**剪刀，
    /// 加了 `th` 之后 `month` 会被剪成 `mon`、`the north shop` 会被剪掉两截 ——
    /// 而这道闸剪得越多、一句新话被读成跟进的概率就越高（⛔ 与本文件的失败方向相反）。
    /// ⭐ 判据换成**位置性的**：序数后缀只在**紧贴着一个被剪掉的数字**时才算噪音。
    /// 做法是把纯数字 token 扩成 `5` / `5st` / `5nd` / `5rd` / `5th` / `5e` / `5º` …
    /// 一起送进 needles（长的先剪 ⇒ `5th` 整条走掉，⛔ 剪不出一个孤零零的 `th`）。
    /// ⚠️ 四语的序数写法一并收（fr `5e`/`5ème`、de `5.`、es/pt `5º`/`5ª`）。
    /// ⭐ AW4 ㉖（2026-11-01，P10 `slot-period-zh` t2，v30 `d0e2fc5f` 引入的回退）：**中文的日号后缀「号 / 日」**同一个道理 ——
    ///   追问「从几号开始」答「每月 5 号」，②' 从日期跨度里读出的是裸数字 `5`，剪掉它之后剩一个孤零零的「号」⇒
    ///   被判成「还有别的内容」⇒ 挂起作废、整句当新话去路由（落周期账那一族）。「号 / 日」只在**紧贴着被剪掉的那个数字**
    ///   时才算噪音（同 `5th`）；数字与字之间常隔一个空格（「5 号」），所以带空格的写法一并生成（长的先剪）。
    ///   ⛔ 照旧不进 `fillerWords`：「号 / 日」是全局剪刀里会切到「号线 / 日元 / 日用」的字。
    static let ordinalSuffixes: [String] = [
        "st", "nd", "rd", "th",          // en
        "e", "ème", "eme", "er", "ère", "ere",  // fr
        ".",                              // de（`am 5.`）
        "º", "ª", "°",                    // es / pt
        "号", " 号", "日", " 日",          // zh（AW4 ㉖）
    ]

    /// 一个值 token 的**序数变体**（纯数字才有）。
    static func ordinalVariants(of token: String) -> [String] {
        let clean = AssistantRouterRules.normalize(token)
        guard !clean.isEmpty, clean.allSatisfy({ $0.isNumber }) else { return [] }
        return ordinalSuffixes.map { clean + $0 }
    }

    static func hasContentBeyondTokens(_ text: String, removing tokens: [String]) -> Bool {
        var residue = AssistantRouterRules.normalize(text)
        let needles = (tokens + tokens.flatMap(ordinalVariants))
            .map(AssistantRouterRules.normalize)
            .filter { !$0.isEmpty }
            .sorted { $0.count > $1.count }
        for needle in needles {
            residue = residue.replacingOccurrences(of: needle, with: " ")
        }
        // ⭐ 钱的说法也剪掉：「800 块」「£800」整句就是那个值。
        //   ⚠️ 走 `AssistantRouterRules.currencyMarkers`（⛔ 别在这里另抄一张币种词表）。
        let noise = (fillerWords + AssistantRouterRules.currencyMarkers)
            .map(AssistantRouterRules.normalize)
            .sorted { $0.count > $1.count }
        for filler in noise where !filler.isEmpty {
            residue = residue.replacingOccurrences(of: filler, with: " ")
        }
        return residue.contains { $0.isLetter || $0.isNumber }
    }

    // MARK: 5.3b 位置性垫词（②b，2026-09-05 AI 接口审计 · 多轮）

    /// ⭐⭐ **位置性垫词：只在句首 / 句尾、按整词剥。**
    ///
    /// ⚠️⚠️ 它与 `fillerWords` 是两把不同的刀，⛔ 别合并、⛔ 别把这里的词搬去那张表：
    /// `fillerWords` 在 `normalize`（删光空白）之后按**子串**剪，所以那张表只能放不会夹在别的词里的字
    /// （`about` 会剪掉 `a`/`ab` 之后仍剩字母；`no` 会切到 Monoprix，`on` 会切到 Costa Coffee **on** the go）；
    /// 这一张只看**句首与句尾**，拉丁词要过词边界（只有 ASCII 字母破边界，与
    /// `LedgerWordBoundary.latinLetters` 同一口径），一个店名夹在句中永远碰不到它。
    /// 审计语料实跑（P10，88 段）：20 句「大概 35 吧 / 那就 35 吧 / about 1500 / let's say 1500 /
    /// no, 1900 / sorry, 36 / 1500 a month / from the 25th / 算购物吧 / put it under Entertainment」
    /// 全部因为一个垫词过不了残余闸 ⇒ `fresh` ⇒ 路由（无域内词）⇒ **域外**（屏幕上
    /// 「这句话不在记账这件事里」）—— 那正是红线 §2.8 最该盯的那一格。
    ///
    /// 收词标准：**这个词站在句首 / 句尾时不承载任何内容** —— 语气 / 判断 / 纠错 / 起始介词 /
    /// 月单位 / 分类口语动词。
    ///  · ⛔ 名词一个不收（「公司」这类只在档位在场时才算噪音 → `reimbursementContextWords`）；
    ///  · ⛔ 「a week / a year / 每周 / 每年」**刻意不收**：预算是月度的，「300 a week」剥掉尾巴等于把一个
    ///    周数静默写成月预算 —— 那是「多写一个用户没说的数」的方向；月单位与预算同口径，才能剥；
    ///  · ⛔ 「yes / 好 / 行」这类确认词不收：红线 12 说它们永远不能变成「代按应用」，而
    ///    「yes do it」剥掉 yes 之后剩下的照旧是内容，收了也救不回；
    ///  · ⛔ 「叫 / call it」不收（在案裁定 ⑧：「叫外卖 30」在预算卡上会变成 cardValue(30)）；
    ///  · ⚠️ 中英同批（本仓那条翻过七次车的纪律）。
    static let edgeFillers: [String] = [
        // —— 语气 / 判断
        "大概", "大约", "差不多", "左右", "也许", "可能", "那就", "就", "先", "嗯", "哦", "啊", "呃",
        "about", "around", "roughly", "approximately", "maybe", "perhaps", "probably",
        "say", "let's say", "lets say", "hmm", "hm", "um", "uh", "oh", "ok", "okay", "erm",
        // —— 纠错 / 转折
        "不对", "不是", "还是", "再",
        "no", "nope", "nah", "sorry", "actually", "then", "wait",
        // —— 起始介词（「哪一天开始」的答句）
        "从", "开始",
        "starting", "starting on", "starting from", "start on", "start from", "from", "on",
        // —— 月单位（只收月，理由在上面）
        "每月", "每个月", "一个月",
        "a month", "per month", "monthly", "each month", "every month",
        // —— 分类口语（「算购物吧」「put it under Entertainment」）
        "算", "算作", "算成", "放到", "放在", "记到", "记在", "归入", "归为",
        "put it under", "put under", "put it in", "file under", "file it under", "goes under", "under",
        "count it as", "counts as",
    ]

    /// 档位在场时才算噪音的**报销语境词**（「**公司**报销的」「**I can** claim it back」）。
    /// ⚠️ 只在 `draftPatch` 读出 `.reimbursable` 之后作为 extra 传进剥刀 —— 「公司 32」这样的新账
    /// 没有档位词，「公司」照旧是内容。
    static let reimbursementContextWords: [String] = [
        "公司", "单位", "老板",
        "i can", "i'll", "i will", "i could", "we can", "you can",
        "work", "the company", "my company", "my boss", "the office",
    ]

    /// 「不是 X 是 Y」纠错句里的**纠错词**（③）。⚠️ 只在已明确读出新旧值的两数更正那一支里
    /// 作为 extra 传进剥刀；挖掉两个数之后它们就站在句首/句尾了。
    static let correctionWords: [String] = [
        "不是", "而是", "不对", "是", "应该是",
        "not", "no", "it's", "its", "it is", "it was", "rather", "i meant", "i mean", "sorry",
    ]

    /// 句首 / 句尾允许剥掉的标点。
    static let edgePunctuation: Set<Character> = Set("，,。.!！?？、;；:：~～…—–-\"'“”‘’()（）[]【】")

    /// 一句话最多剥几层（每层一个标点段或一个垫词）。⚠️ 这是一个上界不是旋钮 —— 真实跟进句
    /// 两三层就见底了，兜的是「垫词表互相吃」的死循环。
    static let edgeStripBudget = 8

    /// 剥刀要认的针（`edgeFillers` + extra，都按 `spacedNormalize` 形态，长的先试）。
    static func edgeNeedles(extra: [String]) -> [String] {
        (edgeFillers + extra)
            .map(LedgerSentenceRules.spacedNormalize)
            .filter { !$0.isEmpty }
            .sorted { $0.count > $1.count }
    }

    /// 剥一层的**全部**候选：两端有标点 / 空白就只剥它们（一个候选）；否则句首、句尾各试每一根针
    /// （拉丁针要过词边界）。空数组 = 这一层什么都剥不掉。⚠️ 输入必须已经是 `spacedNormalize` 形态。
    /// - Parameter suffixNeedles: 句尾那一侧另用的一份针（nil = 与 `needles` 相同）。
    static func edgeStripCandidates(_ text: String, needles: [String], suffixNeedles: [String]? = nil) -> [String] {
        var s = Substring(text)
        while let f = s.first, edgePunctuation.contains(f) || f.isWhitespace { s.removeFirst() }
        while let l = s.last, edgePunctuation.contains(l) || l.isWhitespace { s.removeLast() }
        if s.count != text.count { return [String(s)] }
        func latinLetter(_ c: Character) -> Bool { c.isLetter && c.isASCII }
        var out: [String] = []
        for needle in needles {
            let latin = AssistantRouterRules.isLatinMarker(needle)
            if s.hasPrefix(needle) {
                let after = s.dropFirst(needle.count)
                if !latin || after.first.map({ !latinLetter($0) }) ?? true {
                    out.append(String(after))
                }
            }
            if suffixNeedles == nil, s.hasSuffix(needle) {
                let before = s.dropLast(needle.count)
                if !latin || before.last.map({ !latinLetter($0) }) ?? true {
                    out.append(String(before))
                }
            }
        }
        for needle in suffixNeedles ?? [] where s.hasSuffix(needle) {
            let before = s.dropLast(needle.count)
            if !AssistantRouterRules.isLatinMarker(needle) || before.last.map({ !latinLetter($0) }) ?? true {
                out.append(String(before))
            }
        }
        return out
    }

    /// 剥一层（残余闸用：取第一个候选就够 —— 那条路剥到底，顺序不影响「剩下有没有内容」）。
    static func stripOneEdge(_ text: String, needles: [String]) -> String? {
        edgeStripCandidates(text, needles: needles).first
    }

    /// 剥到底（`isFollowUpShape` / `draftPatch` 的残余闸用）。
    static func edgeStripped(_ text: String, extra: [String]) -> String {
        let needles = edgeNeedles(extra: extra)
        var current = LedgerSentenceRules.spacedNormalize(text)
        for _ in 0..<edgeStripBudget {
            guard let next = stripOneEdge(current, needles: needles), next != current else { break }
            current = next
        }
        return current
    }

    /// ⭐ **残余闸（②b 版）**：先把读出来的 token（含序数变体，长的先挖）从句子里挖掉，
    /// 再剥句首 / 句尾垫词，最后把剩下的交给上面那把子串剪刀。
    /// ⚠️ 先挖 token 是为了让「it's 23 **not** 32」「1500 **a month**」里的垫词站到句边上来。
    static func hasContentBeyondTokens(_ text: String,
                                       removing tokens: [String],
                                       edgeExtra: [String]) -> Bool {
        var carved = text
        let needles = (tokens + tokens.flatMap(ordinalVariants))
            .filter { !$0.isEmpty }
            .sorted { $0.count > $1.count }
        for needle in needles {
            carved = carved.replacingOccurrences(of: needle, with: " ", options: [.caseInsensitive])
        }
        return hasContentBeyondTokens(edgeStripped(carved, extra: edgeExtra), removing: tokens)
    }

    // MARK: 5.4 值闸（闸门 ④：这一句里读得出一个值吗）

    /// 代码自己解析的那几格（⛔ 不发起模型调用）。
    ///
    /// ⚠️ 与 `Lab.numericFields` 是同一批加上存钱目标 —— 它们是 `.free` 形状里的
    /// **数值格**，也就是 R-A 说的那个「漏斗口」。多轮在这里把闸门再收一道：
    /// 一句跟进里必须**恰好一个**金额 token，两个就是读不出（如实说，⛔ 别挑一个）。
    static let numericFields: Set<String> = ["budgetAmount", "savingsGoalAmount", "amount"]

    /// 一格的值。返回 nil = 这一句里读不出来（调用方落 `.unresolved`）。
    ///
    /// - Returns: `(value, needsModel)` —— `needsModel == true` 时值是 nil，
    ///   调用方去跑单格窄 schema。
    /// - Returns: `value` = 交出去的**归一化**值（落进确认卡与库里的那个数）；
    ///   `raw` = 句子里**原样**出现的那个 token（判「这句是不是在回答刚才那个问题」用 —— 
    ///   `isFollowUpShape` 要从原句里把它剪掉，拿归一化值去剪剪不动：
    ///   「800.50」归一化成 `800.5`、「2k」归一化成 `2000`，两句都会被判成「还有别的内容」⇒ 新话题。
    ///   ⚠️ 2026-09-06 实撞：只改 `value` 不给 `raw`，`AssistantThreadTests.numericSlotNeedsExactlyOneAmount`
    ///   当场红 —— 一句填槽被读成新话题，是这条链上更贵的那个方向）。
    static func value(for field: String,
                      capability: String,
                      utterance: String) -> (value: String?, raw: String?, needsModel: Bool) {
        let plans = AssistantDeltaSchema.fieldPlans(for: capability)
        guard let plan = plans.first(where: { $0.name == field }) else {
            // 能力里根本没有这一格 —— 说明挂起是别的版本写下的。⛔ 别猜。
            return (nil, nil, false)
        }
        switch plan.shape {
        case .free:
            guard numericFields.contains(field) else {
                // 名字 / 日期这类自由文本：代码读不了，交给单格窄 schema。
                return (nil, nil, true)
            }
            let tokens = LedgerSentenceRules.amountTokens(in: utterance)
            guard tokens.count == 1, !LedgerSentenceRules.quotesUnitPrice(utterance),
                  !LedgerSentenceRules.amountNeedsClarification(utterance),
                  !LedgerSentenceRules.logRequestIsWithdrawn(utterance) else { return (nil, nil, false) }
            // ⭐ 2026-09-06：归一化成一个**数值串**再往下递。`amountTokens` 今天认得出
            //   `2k` / `1,200` / `一百块` / `1万2`，而这个串会被印到确认卡上、再交给
            //   `CapabilityGuard` 落库 —— 原样递「2k」等于给用户看一个存不进去的值。
            //   ⛔ 别在这里用 `AmountFieldText.parse`（它不认 k / 万 / 中文数词，会读成 2）。
            guard let value = LedgerSentenceRules.amountValue(tokens[0]) else { return (nil, nil, false) }
            // ⭐⭐ **只在原样串落地会读成另一个数时才归一化**（2026-09-06）：
            //   落地那一侧读的是 `AmountFieldText.parse`（输入框那份口径），它不认 `k` / `万` / 千分位
            //   逗号 / 中文数词 —— 「2k」会读成 **2**、「1,200」读成 **1.2**。这种句子必须递归一化值。
            //   ⚠️ 而「800.50」parse 得回同一个数 ⇒ **原样递**：⛔ 别把用户自己打的串改写成 `800.5`
            //   （`AssistantThreadTests.numericSlotNeedsExactlyOneAmount` 钉着这条既有契约）。
            let raw = tokens[0]
            let landsSame = AmountFieldText.parse(raw).map { abs($0 - value) < 0.000001 } ?? false
            return (landsSame ? raw : LedgerQueryRules.amountText(value), raw, false)

        case .fixed(let options):
            // ① 整句就是那个值（「compact」「zh-Hans」这种用户直接打技术串的档）。
            let text = AssistantRouterRules.normalize(utterance)
            if let exact = options.first(where: { AssistantRouterRules.normalize($0) == text }) {
                return (exact, exact, false)
            }
            // ② 数字档（月周期日号 / 宽限秒数）：一句里恰好一个数字且在词表里。
            //    ⚠️ 走 `Int(...)` 而不是 `AmountFieldText.parse` 再取整 ——
            //    「2.7 号」不该被静默归成 2 号（同 `CapabilityGuard.integer` 那条碑）。
            let tokens = LedgerSentenceRules.amountTokens(in: utterance)
            if tokens.count == 1, let n = Int(tokens[0]),
               let hit = options.first(where: { $0 == String(n) }) {
                return (hit, tokens[0], false)
            }
            // ②' 日号写成日期（「starting on the 25th」「le 25」）：金额候选为了不把日期当钱，把这一截整个剪掉了（`absoluteDateRanges`）——
            //    答「从几号开始」时它恰恰就是那个值。只在金额候选为空、整句恰好一个日期跨度、跨度里恰好一个整数且在词表里时读它
            //    （v30 2026-10-31，`AiAuditThreadEdgeFillerTests.hedgesFillTheSlot`）。
            if tokens.isEmpty {
                var spans = LedgerSentenceRules.absoluteDateRanges(in: utterance)
                let ns = utterance as NSString
                // ⭐ AW4 ㉖：「每月 5 日」—— 中文日号的另一种写法。`absoluteDateRanges` 只认带月份的「3 月 5 日」
                //   （裸「N 日」进那张表会让记账句里的期限 / 数量也被当成日期），所以只在这一格、日期跨度一个都没有时补读它；
                //   读出来之后照旧过形态闸（`ordinalSuffixes` 认这个「日」），「5 日用品」这种带别的内容的句子照旧是新话。
                if spans.isEmpty,
                   let regex = try? NSRegularExpression(pattern: #"(?<![0-9])(?:0?[1-9]|[12][0-9]|3[01])\s*日"#) {
                    spans = regex.matches(in: utterance, range: NSRange(location: 0, length: ns.length)).map(\.range)
                }
                if spans.count == 1 {
                    let span = ns.substring(with: spans[0])
                    let numbers = span.split(whereSeparator: { !$0.isASCII || !$0.isNumber }).map(String.init).filter { !$0.isEmpty }
                    if numbers.count == 1, let n = Int(numbers[0]), let hit = options.first(where: { $0 == String(n) }) {
                        return (hit, numbers[0], false)
                    }
                }
            }
            // ③ 读不出就交给单格窄 schema（anyOf 兜着，模型编不出词表外的值）。
            return (nil, nil, true)

        case .runtime:
            // 库里的东西（分类 / 规则 / 模板 / 币种）：词表在运行时，交给窄 schema。
            return (nil, nil, true)

        // ⭐ 集合型那一格（2026-09-02 波 5 · B5-05）。⚠️ 与 `.runtime` **同一个落点**
        //   （交给窄 schema），而这不是「顺手并进去」：代码侧在这一层**读不出一份名单**
        //   —— 「咖啡和奶茶」要按六语的连接词切段，那是这一层刻意不做的事
        //   （`numericFields` 那条碑：判据只对**代码读得出来的数值格**成立）。
        //   ⛔ 别在这里写一个「按顿号/and/y/e 切」的切段器：它会在六语上分裂成六份判据，
        //   而窄 schema 那一跳的 anyOf **结构上**就把值域钉在库里那几个分类上。
        //   ⭐ 2026-09-20 的反注（⛔ 不是翻案，是画分界线）：AA 名单走的是**另一条路**
        //      （`LedgerSentenceRules.splitNames`，挂起态下的一次代码侧切段），
        //      上面两条理由在那里**都不成立**：
        //       ① 那条禁令的前提是窄 schema 那一跳的 anyOf 把值域钉在库里那几个分类上；
        //          人名**没有**封闭值域，anyOf 在那里兜不住任何东西；
        //       ② 那份切段器 ⛔ **不收任何连接词**（和/跟/及/以及/and/y/e/und 一个都不收，
        //          只收空白与标点）⇒ 它是**一份**判据，不是六份。
        //      ⛔ 这两条任何一条被改掉，这块碑就重新管着那边了。
        //      ⛔ 而这个 switch 里**仍然不许**出现切段器 —— 那边写在 `LedgerSentenceRules` 里。
        case .runtimeSet:
            return (nil, nil, true)
        }
    }

    /// 一条能力**唯一**那一格。多格能力返回 nil —— 它们的确认卡不支持「改成 X」
    /// （从一格值重算不出一份 plan，见 `AssistantPendingCard.config` 的碑）。
    static func soleField(of capability: String) -> String? {
        let plans = AssistantDeltaSchema.fieldPlans(for: capability)
        return plans.count == 1 ? plans[0].name : nil
    }

    /// ⭐⭐ **「模型把当前值原样抄回来了」那道闸**（2026-08-19 R-O 模拟器实测打出来的，
    /// ⛔ 别删 —— 它挡的是一句读起来完全正常的假话）。
    ///
    /// 病例：英文用户打「Change my monthly budget」（不带数字）。
    /// `AssistantDeltaExtractor.stateSummary` 会把当前值拼进 prompt（`monthly budget = 800 EUR`，
    /// 那是指代消解要用的），于是模型**照抄** 800 填进 `budgetAmount` ——
    /// `preview` 算出 before == after，屏幕上写「『月度预算』已经是这样了，不用改」。
    /// ⭐ 那句话是假的：用户从没说过 800，他说的是「改一下」。真相是**他还没说改成多少**。
    ///
    /// 判据只对**代码读得出来的数值格**成立（`numericFields`）：这一句里一个金额 token
    /// 都没有 ⇒ 模型给的任何一个数都不是用户说的。⛔ 别推广到自由文本/词表格 ——
    /// 「把语言换成英文」里的「英文」是个值，只是代码读不了它。
    static func namedNoValue(capability: String, field: String, utterance: String) -> Bool {
        guard numericFields.contains(field),
              let plan = AssistantDeltaSchema.fieldPlans(for: capability)
                  .first(where: { $0.name == field }),
              case .free = plan.shape else { return false }
        return LedgerSentenceRules.amountTokens(in: utterance).isEmpty
    }

    /// ②c（窄版）：整句（剥掉句首币记号之后）就是「数字 + 贴着的 1–2 个拉丁字母」（2k / 5m / 10x）。
    /// ⚠️ 判据是位置性的（同序数后缀那条碑）：字母必须**紧贴着**那个数，且整句再没有别的。
    static func hasBareMagnitudeSuffix(_ utterance: String, token: String) -> Bool {
        var text = Substring(AssistantRouterRules.normalize(utterance))
        for marker in AssistantRouterRules.currencyMarkers.map(AssistantRouterRules.normalize)
        where !marker.isEmpty && text.hasPrefix(marker) && marker.count < text.count {
            text = text.dropFirst(marker.count)
            break
        }
        let needle = AssistantRouterRules.normalize(token)
        guard !needle.isEmpty, text.hasPrefix(needle) else { return false }
        let rest = text.dropFirst(needle.count)
        return (1...2).contains(rest.count) && rest.allSatisfy { $0.isLetter && $0.isASCII }
    }

    /// 显式字段更正中的新商户。字段边界由连词后的另一个字段名或标点给出，不能吞入金额。
    static func merchantInFieldEdit(_ text: String, categories: [String]) -> String? {
        merchantFieldEdit(text, categories: categories)?.name
    }

    /// 保留已验证字段的原始范围；同名词在字段外仍可能是一条独立指令。
    static func merchantFieldEdit(_ text: String, categories: [String]) -> (name: String, range: NSRange)? {
        let nextField = #"(?=\s+(?:and|et|und|y|e)\s+(?:(?:the|le|la|den|der|el|o)\s+)?(?:amount|montant|betrag|importe|valor)\b|[,;.!?，。；！？]|$)"#
        let patterns = [
            #"(?:店名|商户|商家|店铺)(?:改成|改为|换成|设为|是)\s*(.+?)(?=[，。；！？,;.!?]|(?:和|及|、)?金额|$)"#,
            #"\b(?:merchant|shop|store name|commerçant|commercant|händler|haendler|comerciante|comercio|comércio)\s+(?:(?:to|as|par|pour|en|auf|zu|para|a|por|is|ist|é)\s+)?(.+?)"# + nextField,
            #"\b(?:mets|mettez|pon|ponga|põe|poe)\s+(.+?)\s+(?:comme|como)\s+(?:commerçant|commercant|comercio|comércio|comerciante)\b"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let hit = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(hit.range(at: 1), in: text) else { continue }
            let name = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard LedgerSentenceRules.amountTokens(in: name).isEmpty else { continue }
            if let clean = LedgerSentenceRules.sanitizedMerchant(name, in: text, categories: categories, amountTokens: []) {
                // sanitize 丢掉的尾部不是商号；仅遮蔽 clean 在原 capture 内唯一、连续的完整词跨度。
                let captured = String(text[range])
                let matches = LedgerSentenceRules.wordRanges(of: clean, in: captured, caseInsensitive: true)
                guard matches.count == 1 else { continue }
                let local = NSRange(matches[0], in: captured)
                return (clean, NSRange(location: hit.range(at: 1).location + local.location, length: local.length))
            }
        }
        return nil
    }

    /// 整句更正头 + 原样名字。不是分类、数字、日期、礼貌句，也不接受撤回或问句。
    static func merchantAmendmentCandidate(_ text: String, categories: [String] = []) -> String? {
        guard AssistantRouterRules.configDoubtSignal(text) == nil else { return nil }
        let patterns = [
            #"^\s*(?:make it|change it to|change the (?:shop|merchant) to)\s+(.+?)\s*[.!。！]?\s*$"#,
            #"^\s*(?:店名|商户|商家)(?:改成|改为|换成|是)\s*(.+?)\s*[.!。！]?\s*$"#,
            #"^\s*(?:mets|mettez|change|changez)(?:-le| la| le)?\s+(?:pour|en|à|a)\s+(.+?)\s*[.!]?\s*$"#,
            #"^\s*(?:mach|mache|änder|ändere|aendere)\s+(?:es|das)\s+(?:zu|in)\s+(.+?)\s*[.!]?\s*$"#,
            #"^\s*(?:c[áa]mbialo|cambia el comercio)\s+(?:a|por)\s+(.+?)\s*[.!]?\s*$"#,
            #"^\s*(?:muda|altera)(?:-o| o)?\s+(?:para|por)\s+(.+?)\s*[.!]?\s*$"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let hit = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let range = Range(hit.range(at: 1), in: text) else { continue }
            let candidate = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard LedgerSentenceRules.amountTokens(in: candidate).isEmpty,
                  LedgerSentenceRules.absoluteDateRanges(in: candidate).isEmpty,
                  !isPoliteAcknowledgement(candidate),
                  LedgerSentenceRules.kind(for: candidate) == nil else { return nil }
            return LedgerSentenceRules.sanitizedMerchant(candidate, in: text, categories: categories, amountTokens: [])
        }
        return nil
    }

    // MARK: 5.5 草稿补丁

    /// 已点名金额字段、唯一原话金额且字段值完整结束时，a/à 是赋值介词，不是单价标记。
    /// 只遮介词本身；单价单位、each/per、乘号及其他字段外内容照旧参加完整扫描。
    static func unitPriceScanForAmountField(_ text: String) -> String {
        let spans = LedgerSentenceRules.amountCandidateSpans(in: text)
        guard spans.count == 1, let amount = spans.first,
              let assignment = try? NSRegularExpression(pattern: #"^\s+(a|à)\s+"#, options: [.caseInsensitive]),
              let ending = try? NSRegularExpression(pattern: #"^\s*(?:"# + LedgerSentenceRules.unitPriceMoneyPattern + #")?\s*(?=$|[.;!?。；！？])"#, options: [.caseInsensitive]) else { return text }
        let fields = draftFieldMarkers.first(where: { $0.field == .amount })?.markers ?? []
        let ns = text as NSString
        let suffix = ns.substring(from: NSMaxRange(amount.range))
        guard let valueEnding = ending.firstMatch(in: suffix, range: NSRange(suffix.startIndex..., in: suffix)) else { return text }
        // 唯一金额后的单位/人均说明可以另起标点尾片。赋值介词的豁免不能同时抹掉报价证据。
        // 只越过紧邻的空白/间隔标点，不删独立陈述；报价运算符绝不当成句界抹掉。
        let valueEnd = NSMaxRange(amount.range) + NSMaxRange(valueEnding.range)
        let priceOperators = CharacterSet(charactersIn: "/@*×✕")
        let separators = CharacterSet.punctuationCharacters.subtracting(priceOperators).union(.whitespacesAndNewlines)
        let tail = ns.substring(from: valueEnd).drop { char in char.unicodeScalars.allSatisfy { separators.contains($0) } }
        let value = ns.substring(with: NSRange(location: amount.range.location, length: valueEnd - amount.range.location))
        if tail.first?.unicodeScalars.contains(where: { priceOperators.contains($0) }) == true { return text }
        if LedgerSentenceRules.quotesUnitPrice(value + " " + String(tail)) { return text }
        var links: [NSRange] = []
        for field in fields {
            for range in LedgerSentenceRules.wordRanges(of: field, in: text, caseInsensitive: true) {
                let fieldEnd = NSMaxRange(NSRange(range, in: text))
                let tail = ns.substring(from: fieldEnd)
                guard let match = assignment.firstMatch(in: tail, range: NSRange(tail.startIndex..., in: tail)) else { continue }
                let linkEnd = fieldEnd + NSMaxRange(match.range)
                guard linkEnd <= amount.range.location else { continue }
                let bridge = ns.substring(with: NSRange(location: linkEnd, length: amount.range.location - linkEnd))
                guard bridge.allSatisfy({ $0.isWhitespace || $0.unicodeScalars.allSatisfy { $0.properties.generalCategory == .currencySymbol } }) else { continue }
                let local = match.range(at: 1)
                let link = NSRange(location: fieldEnd + local.location, length: local.length)
                if !links.contains(link) { links.append(link) }
            }
        }
        var scan = text
        for link in links.sorted(by: { $0.location > $1.location }) {
            if let range = Range(link, in: scan) { scan.replaceSubrange(range, with: " ") }
        }
        return scan
    }

    /// 所有草稿金额入口共用同一守卫；商户字段已独立验证时，只从非金额含义扫描移除那个字段。
    static func draftAmountIsVetoed(_ utterance: String, remainder: String,
                                    currentCurrency: String?, nonAmountText: String? = nil) -> Bool {
        AssistantAmountCorrectionRules.hasNonAmountMeaning(nonAmountText ?? utterance)
            || currentCurrency.map { AssistantAmountCorrectionRules.mentionsDifferentCurrency(utterance, current: $0) } == true
            || !LedgerSentenceRules.absoluteDateRanges(in: utterance).isEmpty
            || LedgerSentenceRules.quotesUnitPrice(unitPriceScanForAmountField(remainder))
            || LedgerSentenceRules.amountNeedsClarification(utterance)
            || LedgerSentenceRules.logRequestIsWithdrawn(utterance)
    }

    /// 一句跟进 → 一份草稿补丁。空补丁 = 这一句不是在改草稿。
    ///
    /// 判定顺序（⛔ 别在调用点重排）：
    ///   1. **商户那一格独占**：有商户标记就只出商户（自由文本，走窄 schema），
    ///      ⛔ 不再跑残余闸 —— 残余正是那个值本身；
    ///   2. 日期先剪（它带着一个数字，同 `LedgerSentenceRules.dayPrior` 的碑）；
    ///   3. 在剩下的句子里扫金额 / 分类 / 档位；
    ///   4. **残余闸**：剪光认出来的东西之后还有内容 → 这不是跟进，返回空补丁。
    ///
    /// ⭐ 2026-09-05 审计（多轮 ①②③）叠加的四条，都只在草稿卡在场时生效、值仍全由代码读：
    ///   · ①-同步：`dayPrior` 读出 `.lastWeekday` 时，「上 / last」那个前缀也进剪除表（它今天还留在
    ///     remainder 里，`上周五的` 整句因此落 fresh → 域外）；⚠️ 只在 `.lastWeekday` 时加 ——
    ///     `past` ⊂ pasta，全局加会让「pasta 32」变成一次补丁；
    ///   · ②a：句里带 `amendVerbs`（「再改成 40」「that one should be 8.99」）就不跑残余闸 —— 与确认卡那条路
    ///     的 `hasAmendShape` 短路同一口径。⚠️ 护栏：句子自己带着**查 / 教 / 改动词**的真标记
    ///     （「改成 35，然后这个月花了多少」「把星巴克那笔改成 32」）时不短路，照旧过残余闸；
    ///   · ②b：残余闸先挖 token 再剥句首/句尾垫词（`edgeFillers`）；档位是 `.reimbursable` 时多剥
    ///     `reimbursementContextWords`（「**公司**报销的」「**I can** claim it back」）；
    ///   · ③ `currentAmountToken`：「不是 32 是 23」—— 新数从正面更正头读出，旧数从否定头读出；
    ///     现值只校验旧数或已正确的新数，不用排除法挑另一个。slot 没有现值，不走这条两数补丁。
    ///     其余「两个数」照旧一个都不取（`.multipleAmounts` 那条碑）。
    static func draftPatch(utterance: String,
                           categories: [String],
                           currentAmountToken: String? = nil,
                           currentCurrency: String? = nil) -> AssistantDraftPatch {
        var patch = AssistantDraftPatch()

        // 明确同时点名商户与金额时，两格都只读这一句提供的值，不触及已保存账。
        let amountMarkers = draftFieldMarkers.first(where: { $0.field == .amount })?.markers ?? []
        if hits(utterance, amountMarkers),
           let merchantField = merchantFieldEdit(utterance, categories: categories) {
            patch.merchant = merchantField.name
            var amountText = utterance
            if let range = Range(merchantField.range, in: amountText) { amountText.replaceSubrange(range, with: " ") }
            let merchantMarkers = draftFieldMarkers.first(where: { $0.field == .merchant })?.markers ?? []
            for word in merchantMarkers {
                for range in LedgerSentenceRules.wordRanges(of: word, in: amountText, caseInsensitive: true).reversed() {
                    amountText.replaceSubrange(range, with: " ")
                }
            }
            let (_, _, remainder) = LedgerSentenceRules.dayPrior(utterance)
            let tokens = LedgerSentenceRules.amountTokens(in: remainder)
            if tokens.count == 1,
               !draftAmountIsVetoed(utterance, remainder: remainder, currentCurrency: currentCurrency, nonAmountText: amountText) {
                patch.amountToken = tokens[0]
            }
            return patch
        }

        // ① 商户独占。
        if let merchant = merchantAmendmentCandidate(utterance, categories: categories) {
            patch.merchant = merchant
            return patch
        }
        if let merchantMarkers = draftFieldMarkers.first(where: { $0.field == .merchant })?.markers,
           hits(utterance, merchantMarkers) {
            patch.merchantNeedsModel = true
            return patch
        }

        // ② 日期先剪。
        let (day, daySaid, remainder) = LedgerSentenceRules.dayPrior(utterance)
        if daySaid { patch.day = day }

        // ③ 金额 / 分类 / 档位。
        var consumed: [String] = []
        var edgeExtra: [String] = []
        let tokens = LedgerSentenceRules.amountTokens(in: remainder)
        // ⭐ B097 ⑦（2026-10-19）：跟进句把那个数说成「每 X 多少」（「£12/head」「80 € la noche」「9.90 ea」）⇒ 同一句话合成那一路
        //   的同一条判据（`LedgerSentenceRules.quotesUnitPrice`）—— ⛔ 不把单价补进草稿的金额格（数照旧进剪除表，见下）。
        let amountVeto = draftAmountIsVetoed(utterance, remainder: remainder, currentCurrency: currentCurrency)
        if amountVeto {
            consumed.append(contentsOf: tokens)
        } else if tokens.count == 1 {
            patch.amountToken = tokens[0]
            consumed.append(tokens[0])
        } else if let corrected = correctedAmountToken(in: remainder, current: currentAmountToken) {
            // ③ 新值来自正面更正头，现值仅校验旧数或已是正确的新数。
            patch.amountToken = corrected
            consumed.append(contentsOf: tokens)
            edgeExtra.append(contentsOf: correctionWords)
        } else {
            // ⚠️ 两个数字时**一个都不取**（同 `.multipleAmounts` 那条碑：⛔ 别挑一个），
            //    但它们照旧要进残余闸的剪除表 —— 否则残余闸会因为这两个数字
            //    误判成「还有别的内容」，把一次「昨天 12 或者 15」变成新话题。
            //    ⭐ 结论不变（补丁里没有金额），只是拒绝的理由更准。
            consumed.append(contentsOf: tokens)
        }
        if let category = longestCategory(in: utterance, from: categories) {
            patch.category = category
            consumed.append(category)
        }
        if let kind = LedgerSentenceRules.kind(for: utterance) {
            patch.kind = kind
            consumed.append(contentsOf: kindMarkerText(for: kind))
            if kind == .reimbursable { edgeExtra.append(contentsOf: reimbursementContextWords) }
        }

        guard !patch.isEmpty else { return AssistantDraftPatch() }

        // ①-同步：「上周五的」—— `dayPrior` 没把「上 / last」剪掉，这里补进剪除表（只在 `.lastWeekday`）。
        if daySaid, case .lastWeekday = day {
            consumed.append(contentsOf: LedgerSentenceRules.lastWeekPrefixes)
        }

        // ②a amendVerb 短路（护栏：句子自己带着查 / 教 / 改动词的真标记就不短路）。
        if hits(utterance, amendVerbs), !namesNonPatchVerb(utterance) {
            return patch
        }

        // ④ 残余闸。⚠️ 跑在**剪掉日期之后**的句子上（日期短语已经不在 remainder 里）。
        consumed.append(contentsOf: draftFieldMarkers.flatMap(\.markers))
        consumed.append(contentsOf: amendVerbs)
        if hasContentBeyondTokens(remainder, removing: consumed, edgeExtra: edgeExtra) {
            return AssistantDraftPatch()
        }
        return patch
    }

    /// 两数更正必须有正面新值和明确旧值；没有草稿现值时，不靠两个数猜补丁。
    static func correctedAmountToken(in utterance: String, current: String?) -> String? {
        let tokens = LedgerSentenceRules.amountTokens(in: utterance)
        guard tokens.count == 2, let current, let present = AmountFieldText.parse(current),
              let value = AssistantAmountCorrectionRules.correctedValue(utterance, current: present) else {
            return nil
        }
        return tokens.first { LedgerQueryRules.amountValue($0) == value }
    }

    /// ②a 的护栏：这一句自己带着**查 / 教 / 改**动词的真标记吗（形状哨兵 `<…>` 不算）。
    /// ⚠️ 与 `namesAnotherVerb` 不是一回事：草稿卡刻意不过那道闸（`ownVerb` 的碑 —— 「改成 900」的先验
    /// 是 `.configure`），这里只挡「改成 35，然后这个月花了多少」「把星巴克那笔改成 32」这两种形状。
    static func namesNonPatchVerb(_ utterance: String) -> Bool {
        guard let hit = AssistantRouterRules.prior(utterance), !hit.marker.hasPrefix("<") else { return false }
        switch hit.verb {
        case .query, .teach, .edit: return true
        case .log, .configure:      return false
        }
    }

    /// 句子里出现的**最长**那个已有分类名。⚠️ 最长优先 —— 「咖啡」与「咖啡外带」
    /// 同时存在时，用户说的是后者（同 `AssistantRouterRules.prior` 的先比长短）。
    static func longestCategory(in utterance: String, from categories: [String]) -> String? {
        var best: String?
        for name in categories {
            let needle = AssistantRouterRules.normalize(name)
            // 在原话上判边界；normalize 会删光空白，不能用来判拉丁整词。
            guard !needle.isEmpty,
                  LedgerSentenceRules.occursAsWord(name, in: utterance)
                    || latinNameTouchesCJK(name, in: utterance) else { continue }
            if best == nil || needle.count > AssistantRouterRules.normalize(best!).count {
                best = name
            }
        }
        return best
    }

    /// 拉丁分类名两侧贴着汉字也算整词（「咖啡27，分类Travel」）——中文句子里本来就不打空格。
    /// ASCII 字母与数字照旧破边界（「Travelodge」「Art2」里不算），⛔ 不放宽到别的文字（v30 2026-10-31，
    /// `LedgerSentenceMerchantEvidenceTests.explicitCategoryHasSourceEvidence`；口径同 `LedgerSentenceRules.merchantOccursAsSaid`）。
    static func latinNameTouchesCJK(_ name: String, in utterance: String) -> Bool {
        guard name.contains(where: { $0.isASCII && $0.isLetter }) else { return false }
        let hay = utterance.lowercased()
        let needle = name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return false }
        func bounds(_ c: Character?) -> Bool {
            guard let c else { return true }
            if c.unicodeScalars.allSatisfy({ $0.properties.isIdeographic }) { return true }
            return !(c.isLetter || c.isNumber)
        }
        var cursor = hay.startIndex
        while cursor < hay.endIndex, let found = hay.range(of: needle, range: cursor..<hay.endIndex) {
            let before = found.lowerBound > hay.startIndex ? hay[hay.index(before: found.lowerBound)] : nil
            let after = found.upperBound < hay.endIndex ? hay[found.upperBound] : nil
            if bounds(before) && bounds(after) { return true }
            cursor = hay.index(after: found.lowerBound)
        }
        return false
    }

    /// Siri 的猜测必须等于原话点名的最长已有分类，才允许改写幂等窗内的分类。
    static func categoryIsExplicit(_ category: String?, in utterance: String,
                                   categories: [String], merchant: String? = nil) -> Bool {
        // 分类名可能就在商户里（Art Café / 交通银行）。商户那段字不是分类指令。
        // 在原串上切片后拼接，避免拿桥接 NSString 的旧索引去切变更过的 String。
        let wording: String
        if let merchant, !merchant.isEmpty {
            let ranges = LedgerSentenceRules.wordRanges(of: merchant, in: utterance,
                                                         boundary: .latinLetters, caseInsensitive: true)
            var pieces: [Substring] = []
            var cursor = utterance.startIndex
            for range in ranges {
                if range.lowerBound >= cursor { pieces.append(utterance[cursor..<range.lowerBound]) }
                cursor = max(cursor, range.upperBound)
            }
            pieces.append(utterance[cursor...])
            wording = pieces.map(String.init).joined(separator: " ")
        } else {
            wording = utterance
        }
        guard let category,
              let named = longestCategory(in: wording, from: categories) else { return false }
        return AssistantRouterRules.normalize(category) == AssistantRouterRules.normalize(named)
    }

    /// 一个档位的全部说法（残余闸要把它们剪掉）。
    static func kindMarkerText(for kind: LedgerQueryKind) -> [String] {
        guard let entry = LedgerSentenceRules.kindMarkers.first(where: { $0.kind == kind }) else {
            return []
        }
        return entry.cjk + entry.latinWords + entry.latinPhrases
    }

    /// ⚠️ 2026-09-05 审计：拉丁标记走 `AssistantRouterRules.markerHit`（词首边界，≤ 4 字母再要词尾边界），
    /// 中日韩标记照旧按归一化子串 —— 与动词表 / 能力表同一口径，⛔ 别改回裸 `contains`
    /// （`date` ⊂ update、`set it to` ⊂ set it today 这类都是它挡的）。
    static func hits(_ utterance: String, _ markers: [String]) -> Bool {
        let text = AssistantRouterRules.normalize(utterance)
        let spaced = LedgerSentenceRules.spacedNormalize(utterance)
        return markers.contains {
            AssistantRouterRules.markerHit($0, normalizedText: text, spacedText: spaced)
        }
    }

    // MARK: 5.6 合成（⭐ 全 App 唯一一处多轮裁定）

    /// 判定顺序（⛔ 别在调用点重排）：
    ///   1. **「不要了」与「撤销」先判**（整句相等，与词表零撞车）。
    ///      ⚠️ 等名单那一档、问句还在场时它们落 `.draftNames([])`（撤问句，卡留着）——
    ///      回绝的是**这一问**，⛔ 不是整张卡（2026-09-21，§7-103 ④）；
    ///   1b. **等名单那一档的两张整句表**（只判、不返回 —— 落点在 `.draftSlot` 支的 ⓐ'，
    ///      单独礼貌短语先保留待补状态；明确字段指令仍可改草稿）；
    ///   2. **换话题闸**：这一句点名了别的话题 → `.fresh`，挂起作废；
    ///   3. 按挂起的形态读值 / 打补丁；
    ///   4. 读不出 → `.unresolved`（⛔ 不是 `.fresh`：话题没变，挂起该留着，
    ///      屏幕上如实说一句「这一句里没读出一个数」）。
    static func follow(pending: AssistantPending,
                       utterance: String,
                       categories: [String] = []) -> AssistantFollowUp {
        let trimmed = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .fresh }

        // ⭐ 等名单那一档的草稿（其余挂起恒 nil ⇒ 下面每一条新判据都恒不成立、读法逐字照旧）。
        let nameSlotDraft: LedgerSentenceDraft? = {
            guard case .draftSlot(.splitNames, let draft) = pending else { return nil }
            return draft
        }()
        // 问句还在屏上吗（`nil` = 问过、还没答；`[]` = 问过、回绝了；非空 = 名单读到了）。
        let asksNames = nameSlotDraft.map { $0.splitNames == nil } ?? false

        // ① 「不要了」「撤销刚才那个」
        // ⚠️⚠️ 问句在场时这两句回绝的是**这一问**（问句是邀请、⛔ 不是闸）：落点改成
        //    `.draftNames([])` —— 撤问句、卡留着、零写入，挂起仍在等名单那一档。
        //    改动前唯一的落点是 `drop(turnID:)`：整轮被删掉，**连用户那句原话一起** ——
        //    回绝一次邀请就这样变成了撤单。
        //    ⚠️ 在案代价：问句在场时打「取消」与按卡上那颗「取消」不再是同一件事
        //    （要撤整张卡，再说一次，或按那颗按钮）。失败方向是多留一张不落库的卡。
        if matchesPhrase(trimmed, in: dismissPhrases) { return asksNames ? .draftNames([]) : .dismiss }
        if matchesPhrase(trimmed, in: undoPhrases) {
            // ⭐ 只有**已落库的回执**撤得动。卡还没按下去时说「撤销」= 「算了」——
            //    ⛔ 别去撤一件还没发生的事，也别假装撤了。
            if case .card(.receipt(let key)) = pending { return .undo(key: key) }
            return asksNames ? .draftNames([]) : .dismiss
        }

        // 礼貌答复 / 非答话不能被自由文本窄抽取读成商户、分类或设置值。名单邀请保留原来的回绝语义。
        // ⭐ U-2（主会话 2026-10-31）：落点按挂起的形态分 ——
        //   · 问句还在场（等名单）⇒ 撤问句 `.draftNames([])`（照旧）；
        //   · 值槽（`.slot`、名单以外的 `.draftSlot`）⇒ `.unresolved`：话题没变、挂起留着，⛔ 不交窄 schema 抽值；
        //   · 卡片挂起、名单问题已了结的名单档（名单在卡上 / 回绝过 / 模块关着降成草稿卡）⇒ `.fresh`：当新话题。
        //     卡片挂起本来就不抽值；留着挂起只会多追问一句（§7-103 ④ 的射程只在等名单那一档；AA 模块关着「一句都不追问」）。
        if isPoliteAcknowledgement(trimmed) || (nameSlotDraft == nil && matchesPhrase(trimmed, in: splitNamesNonAnswers)) {
            if asksNames { return .draftNames([]) }
            switch pending {
            case .slot:
                return .unresolved(field: nil)
            case .draftSlot(let field, _) where field != .splitNames:
                return .unresolved(field: nil)
            default:
                return .fresh
            }
        }

        // ⭐ 等名单那一档：这句若切得出一份名单，下面两道换话题闸与域内词逃生口都按「不跨名字边界」判
        //   （2026-09-21 审查修复，判据与理由在 `markerWithinNames` 上面那段）。其余挂起恒 nil、逐字照旧。
        // ⚠️ 只切一次，同时喂给下面三条判据。
        let segments: [String]? = nameSlotDraft == nil ? nil : LedgerSentenceRules.splitNames(trimmed)

        // ①b 两张整句表（5.2b）。⚠️ **这里只判、不返回** —— 返回排在草稿补丁之后（ⓐ'）。
        //    ⭐ 先判「稍等」再判「不是名单」：两张表不交叉，顺序只是把「承诺」这一档挑出来
        //    （它要把问句留在屏上，而回绝要把问句撤下去）。
        let waitsForNames = nameSlotDraft != nil
            && isWholeNonNameReply(trimmed, segments: segments, in: splitNamesWaitReplies)
        let nonAnswer = nameSlotDraft != nil && !waitsForNames
            && isWholeNonNameReply(trimmed, segments: segments, in: splitNamesNonAnswers)

        // ⭐ 真名单。⚠️ 多一道**不靠词表**的结构夹：卡上已经有三人以上的名单时，
        //   **一段**的回话覆盖不了它 —— 表外漏网的一句客气话（「得嘞」）再也盖不掉一份
        //   从群里复制来的接龙，而两段的误读（「sounds cool」）仍能被随后一个真名字改掉
        //   （门槛取 3 就是为了留住这条退路，取 2 会把它一起堵死）。
        //   ⚠️ 代价：名单有三人以上之后想只换成一个人，收不进来（落新话题），要到 AA 计算器里改。
        let roster: [String]? = {
            guard let draft = nameSlotDraft, !waitsForNames, !nonAnswer, let names = segments else { return nil }
            if names.count == 1, (draft.splitNames?.count ?? 0) >= 3 { return nil }
            return names
        }()

        // ② 换话题闸（两道：说的是另一件设置 / 说的是另一种动作）
        // 显式商户字段里的语言词属于已验证的商号；字段外的新设置话题照旧保留。
        var topicText = trimmed
        if case .card(.logDraft) = pending,
           let field = merchantFieldEdit(trimmed, categories: categories),
           let range = Range(field.range, in: topicText) {
            topicText.replaceSubrange(range, with: " ")
        }
        if namesForeignTopic(topicText, own: ownTopics(of: pending), names: roster) { return .fresh }
        if namesAnotherVerb(trimmed, own: ownVerb(of: pending)) { return .fresh }

        // ③ 按形态读
        switch pending {
        case .slot(let capability, let field):
            // ⭐ 2026-09-05 审计 ⑤：**同话题反方向** —— 能力候选的首选是挂起能力的反面
            //    （追问「预算改成多少」时答「不要预算了 / actually, no budget」）⇒ 用户改主意了，
            //    这是新话题交路由（落 budgetClear 的卡），⛔ 不是「没读出一个数」再问一次。
            //    ⚠️ 只在 slot 态：卡态读不出值本来就落 fresh（`drop-clear-zh` 验过）。
            if let first = AssistantCapabilityMatcher.candidates(for: trimmed).first,
               first != capability,
               AssistantCapabilityMatcher.opposite(of: capability) == first {
                return .fresh
            }
            let read = value(for: field, capability: capability, utterance: trimmed)
            if let value = read.value {
                // ⚠️ 值读出来了还要过形态闸：「星巴克 32」里也有一个数。
                //    ⚠️ 判形态用**原样 token**（碑在 `value(for:)` 的返回值上）。
                guard isFollowUpShape(trimmed, value: read.raw ?? value) else {
                    // ②c（窄版）：整句就是「数字 + 贴着的 1–2 个拉丁字母」（2k / 5m）——
                    //    代码读不懂那个后缀，落「再问一次」而不是「域外」。⛔ 不推广到「一个数 + 别的内容」：
                    //    「星巴克 32」是一笔新账，必须照旧走路由（`AssistantThreadTests` 钉着）。
                    return hasBareMagnitudeSuffix(trimmed, token: read.raw ?? value) ? .unresolved(field: field) : .fresh
                }
                return .slotValue(field: field, value: value)
            }
            // ⚠️ 自由文本 / 封闭词表那一档**不过形态闸**：一个店名、一个分类名
            //    本身就是「内容」，残余闸对它恒为真 —— 那一档靠上面两道换话题闸兜着。
            if read.needsModel { return .slotNarrow(field: field) }
            // ⭐ 2026-09-05 审计 ⑤：数值格追问下来了一句**账本名词句**（「这周的开销」「my spending this week」）
            //    —— 一个数都没有、却带着域内词 ⇒ 交路由（先验落空时由模型定动词），⛔ 不再问一次。
            //    ⚠️ 只对数值格：币种 / 名字那几格本来就没有金额 token，且已经在上面走了窄 schema。
            if numericFields.contains(field), AssistantRouterRules.hasDomainWord(trimmed) {
                return .fresh
            }
            // 话题没变、动词没变、值也读不出来 —— 挂起留着，屏幕上如实再问一次。
            return .unresolved(field: field)

        case .card(.config(let capability)):
            guard let field = soleField(of: capability) else {
                // 多格能力的卡：只认「不要了」（上面已经判过），其余一律新话题。
                return .fresh
            }
            let read = value(for: field, capability: capability, utterance: trimmed)
            if let value = read.value, isFollowUpShape(trimmed, value: read.raw ?? value) {
                return .cardValue(capability: capability, field: field, value: value)
            }
            // ⚠️ 与 `.slot` 的差别在这里：卡已经摆出来了、值也已经有了一个，
            //    所以「读不出来」的正确落点是**新话题**而不是追问 ——
            //    用户对着一张完整的卡说了一句读不懂的话，多半是在说别的事。
            //    ⭐ 于是自由文本那一档在这里**要**带动作词（`hasAmendShape`）才算跟进。
            if read.needsModel, hasAmendShape(trimmed) {
                return .cardNarrow(capability: capability, field: field)
            }
            return .fresh

        case .card(.logDraft(let draft)):
            let patch = draftPatch(utterance: trimmed,
                                   categories: categories,
                                   currentAmountToken: draft.amountToken,
                                   currentCurrency: draft.currency)
            return patch.isEmpty ? .fresh : .draftPatch(patch)

        // ⭐ 刚问过「这笔分给谁？」（2026-09-20）。六步（ⓐ ⓐ' ⓑ…ⓔ），顺序即判据：
        // ⛔ 名单只切名字。「我在不在这份名单里」「我算不算一份」⛔ 不由句子读出 ——
        //    落点是 AA 计算器上那一格三档归属选择器（用户 2026-09-20 裁定三）。
        case .draftSlot(let field, let draft):
            // ⓐ 草稿补丁**先跑**：这一档是 `.card(.logDraft)` 的超集 —— 问了一句名单之后，
            //    草稿卡原来接得住的每一句照旧接得住（⛔ 挂起不因为问了一句就把嘴缩成一格）。
            //    ⭐⭐ 它还**必须**排在名单前面：「店名改成 Tesco」按空白切恰好是两段干净的
            //    「名字」（无 ASCII 数字、不长、不在停用词表），名单先跑会把一次改店名
            //    静默读成两个人名。反过来不会错：真名单过不了残余闸（二十几个没认出来的词）⇒ 空补丁。
            let patch = draftPatch(utterance: trimmed,
                                   categories: categories,
                                   currentAmountToken: draft.amountToken,
                                   currentCurrency: draft.currency)
            if !patch.isEmpty { return .draftPatch(patch) }
            // ⓐ' ⭐⭐ 这一句不是名单（两张整句表，判据在 ①b / 5.2b）。**位置是判据的一半**：
            //    · 排在 ⓐ **之后** —— 补丁先赢：用户的分类恰好叫「Cheers」时，一句「cheers」
            //      仍是一次改分类，⛔ 不被这张表吃掉；
            //    · 排在 ⓑ **之前** —— 「不分 / 不用aa / no split / already logged」里带着域内词，
            //      排在后面会被逃生口当成新话题送去路由；它们回绝的是这一问，落点应当与
            //      「不用了」逐字相同。
            //    ⚠️ 「稍等」那一档在名单读到之后**也给**（承诺就是承诺）；回绝那一档只在
            //      问句还在场时给 —— 名单已经读到、或已经回绝过，再说一句客气话就按读不出走
            //      （落 ⓔ 当新话题），⛔ 不许再覆盖名单。
            if waitsForNames { return .draftNamesLater }
            if nonAnswer, draft.splitNames == nil { return .draftNames([]) }
            // ⓑ ⭐⭐ 逃生口一：带域内词 ⇒ 这一句是查账 / 新账，交路由（照抄 `.slot` 那支的既有逃生口）。
            //    ⚠️⚠️ 它必须排在名单**前面**：名单下限是 1 个名字（「我 + 小王」两人 AA 是合法答话），
            //    于是「这个月花了多少」这种不带空格的一整段中文会被切成**一段**、过完全部闸 ——
            //    排在名单后面的话，一句查账会被当成一个人名吃掉。
            //    ⚠️⚠️ 旧碑在这里写过「域内词撞上真人名的代价便宜得多（整句交路由、草稿卡还在、
            //    『去确认』照样按得下）」—— **只说对一半，2026-09-22 就地改口**：卡是还在，
            //    **名单丢了** —— 挂起被清、问句随之撤下，之后再贴一份也进不来（PROJECT.md §7-103 ②）。
            //    ⚠️ 切得出名单时逐段判：不跨名字边界，整名撞词再分强弱、排版像名单才让路
            //    （判据与两种错的代价对比见 `hasDomainWordWithinNames` 与它上面那两段碑）。
            if let roster {
                if hasDomainWordWithinNames(roster, utterance: trimmed) { return .fresh }
            } else if AssistantRouterRules.hasDomainWord(trimmed) {
                return .fresh
            }
            // ⓒ 名单（⛔ 零模型调用：`splitNames` 是纯函数，`value(for:)` 一步都不走）。
            if case .splitNames = field, let roster { return .draftNames(roster) }
            // ⓓ ⭐⭐ 逃生口二：带 ASCII 数字 ⇒ 这一句是新账，交路由，⛔ 别赖在名单这一问上。
            //    一条恒等式：接龙序号已经在切段器里当分隔符剥掉了，剩下的数字名单里**结构上**不会有
            //    （`splitNames` 的数字闸整份否决）⇒ 走到这里还带数字的一定不是名单。
            //    ⛔ 少了这一口，「星巴克 32」会落「没读出一份名单」并把挂起留着 ——
            //    那正是文件头禁的方向（把新话题读成跟进），而且用户再说一遍还是同一下场。
            //    ⚠️ 它必须排在名单**后面**（2026-09-21 审查修复）：排在前面时，群里最常见的接龙
            //    （`1. 小王 2. 小李`）一律被序号里的数字送去路由、挂起丢失，删掉序号重贴也救不回来。
            //    ⚠️ 被结构夹（`roster` 那一支）放下来的一段接龙「1. 小李」也在这里落 `.fresh` ——
            //    与落到 ⓔ 是同一个结论，⛔ 不是漏判。
            if trimmed.contains(where: { $0.isNumber && $0.isASCII }) { return .fresh }
            // ⓔ 话题没变、也不是一句新账 —— 挂起留着，屏幕上如实再问一次。
            //   ⚠️ 名单**已经读到过**（草稿卡还挂在这一档，是为了让用户能再贴一份覆盖）时⛔ 不再追问：
            //   那一问已经答过了，读不出的这一句按草稿卡的老规矩当新话题（同 `.card(.logDraft)` 的 G）。
            //   ⚠️ 2026-09-21 起走到这里的有三种，都是「这一问已经了结」⇒ 一律当新话题：
            //   回绝过的 `[]`、名单读到之后的一句非答话、被结构夹放下来的那一段。
            if draft.splitNames != nil { return .fresh }
            return .unresolved(field: field.rawValue)

        case .card(.receipt), .card(.opaque):
            // 回执与哑卡身上没有一格值可以被一句话改掉。
            return .fresh
        }
    }

    /// 「这一句长得像在改上一张卡的那一格吗」——确认卡那条路要多问这一句
    /// （草稿那条路由残余闸回答同一个问题）。判据是**动作词或字段标记在场**。
    static func hasAmendShape(_ utterance: String) -> Bool {
        if hits(utterance, amendVerbs) { return true }
        return hits(utterance, draftFieldMarkers.flatMap(\.markers))
    }

    /// 整句由应答/感谢短语组成才算认可；带金额、字段或另一条指令的小句不会被吞掉。
    static func isPoliteAcknowledgement(_ utterance: String) -> Bool {
        let phrases = splitNamesNonAnswers + ["谢谢你", "感谢你", "很有帮助", "太好了",
            "great", "that's helpful", "that is helpful", "thank you for your help", "thanks for your help"]
            + AssistantLexiconL10n.tPoliteAcknowledgements.all
        let pieces = LedgerSentenceRules.clauses(in: utterance)
        return !pieces.isEmpty && pieces.allSatisfy { matchesPhrase($0, in: phrases) }
    }
}
