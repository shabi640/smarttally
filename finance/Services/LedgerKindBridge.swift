//
//  LedgerKindBridge.swift
//  finance
//
//  **AI 侧那张词表（`LedgerQueryKind`）↔ 库里那一列（`LedgerEntryKind`）的唯一一处翻译**
//  （2026-08-18 轮 R-M0）。
//
//  ## 为什么必须有这个文件（而不是让两边直接互认）
//
//  `LedgerQuerySchema.swift` / `LedgerEditSchema.swift` 被 `scripts/ailab` 的 Mac 评测台
//  **直接编译**（run.sh 的 `PRODUCTION_SOURCES`），所以那两个文件只许 import Foundation +
//  FoundationModels。而 `LedgerEntryKind.swift` 的尾巴上挂着 `extension Transaction` ——
//  把它拉进评测台等于把整个 SwiftData 模型层拉进去。
//  ⇒ 两个枚举物理分居，**翻译只有这一处**。⛔ 别在任何调用点写
//    `kind == .loan ? "loanOut" : …` 这种字符串比较（与 `LedgerEntryKind.counts` 那条
//    「判据只有一个入口」逐字同一条纪律）。
//
//  ## ⭐ 两处刻意的不对称，读之前先记住
//
//  ① **`loan` 是一档，库里是两档**（`loanOut` / `loanRepay`）。
//     用户嘴里「跟老王的账」是一件事，方向由**金额符号**表达（负数 = 钱回来了，
//     沿用全仓退款语义）。给模型两个几乎同义的枚举值 = 让它在一个用户从没表达过的
//     区分上掷骰子。⇒ 读侧 `.loan` 命中**两档**，写侧一律落 `loanOut`。
//     ⚠️ `loanRepay` 仍然会出现在库里（导入的备份、R-L 的 DEBUG 播种、以及将来
//     借贷页自己那条写入路径），所以读侧必须收它 —— ⛔ 别把它当死档删掉。
//
//  ② **不认识的档位串既不是 `.plain`，也不是任何一档**（失败方向刻意选的）。
//     一份来自更新版本的备份可能带着这里还没有的档位。把它归进 `.plain`，
//     一次「把这几笔标成普通」就会**静默抹掉**那个未来的档位；让它谁都不匹配，
//     代价只是它进不了一次批量筛选 —— 那一笔在账单列表里照样在场、可见、可点、可改。
//     ⚠️ 这与 `LedgerEntryKind.counts`（不认识 = 计入）是**同一条失败方向**：
//     账本宁可少动一笔，不可多动一笔。
//

import Foundation

// MARK: - 1. 两个枚举之间的翻译

extension LedgerQueryKind {

    /// **读侧**：这一档在库里对应哪几个 rawValue。⭐ 空数组 = 「`entryKind` 必须是 nil」。
    ///
    /// ⚠️ 穷举 `switch`（⛔ 别写 `default`）：加一档而不回答「它在库里长什么样」，
    /// 编译期就红。
    var storedRawValues: [String] {
        switch self {
        case .reimbursable:   return [LedgerEntryKind.reimbursable.rawValue]
        // ⭐ 一档对两档，见文件头 ①。
        case .loan:           return [LedgerEntryKind.loanOut.rawValue,
                                      LedgerEntryKind.loanRepay.rawValue]
        case .topUp:          return [LedgerEntryKind.topUp.rawValue]
        case .savingsDeposit: return [LedgerEntryKind.savingsDeposit.rawValue]
        // `plain` 在库里就是**没有值**。
        case .plain:          return []
        }
    }

    /// **写侧**：把一行账改成这一档时，`Transaction.entryKind` 该写什么。
    /// nil = 清掉那一格（普通消费）。
    ///
    /// ⚠️ `.loan` 一律落 `loanOut`（见文件头 ①）：方向由金额符号说了算，
    /// 而「这一笔是借出还是回款」在一次批量里根本问不出来。
    var storedWriteValue: String? {
        switch self {
        case .reimbursable:   return LedgerEntryKind.reimbursable.rawValue
        case .loan:           return LedgerEntryKind.loanOut.rawValue
        case .topUp:          return LedgerEntryKind.topUp.rawValue
        case .savingsDeposit: return LedgerEntryKind.savingsDeposit.rawValue
        case .plain:          return nil
        }
    }

    /// 库里那一格 → AI 侧这张词表。**不认识的串返回 nil**（见文件头 ②）。
    ///
    /// ⚠️ `nil` 入参返回 `.plain`（那是普通消费的真值），
    /// 而**不认识的非空串**返回 `nil` —— 两者的处置完全相反，⛔ 别合并。
    static func fromStored(_ raw: String?) -> LedgerQueryKind? {
        guard let raw, !raw.isEmpty else { return .plain }
        guard let stored = LedgerEntryKind(rawValue: raw) else { return nil }
        switch stored {
        case .reimbursable:   return .reimbursable
        case .loanOut, .loanRepay: return .loan
        case .topUp:          return .topUp
        case .savingsDeposit: return .savingsDeposit
        // v7 的进账档（2026-11-09，P0-C1）：AI 那张词表里没有它 ⇒ 按「不认识的串」处置（文件头 ②），
        // 进不了任何一次批量筛选，行照样在场。⚠️ 这一行是为了让穷举 switch 编译过，归属 P0-C1 报告里登记。
        case .income:         return nil
        }
    }

    /// 「库里这一格落在我这一档里吗」——**全 App 唯一一份判据**。
    ///
    /// ⛔ 别在调用点写 `txn.entryKind == "topUp"`：那会把「一档对两档」与
    /// 「不认识的串谁都不是」两条裁定各漏掉一半。
    func matches(stored raw: String?) -> Bool {
        let values = storedRawValues
        if values.isEmpty {
            // `.plain`：库里那一格必须是**空**。不认识的串⛔ 不算普通消费（文件头 ②）。
            guard let raw, !raw.isEmpty else { return true }
            return false
        }
        guard let raw else { return false }
        return values.contains(raw)
    }
}

extension LedgerQuerySettleState {
    /// 「这一行的结清标记落在我这一档里吗」。判据只有 nil / 非 nil 两种
    /// （碑在 `Transaction.settledAt`：⛔ 别再加一列状态串）。
    func matches(settledAt: Date?) -> Bool {
        switch self {
        case .outstanding: return settledAt == nil
        case .settled:     return settledAt != nil
        }
    }
}

// MARK: - 2. 五档的上屏名字（⭐ 全 App 只有这一份）

/// 「垫付 / 借还款 / 充值 / 存入 / 普通」—— **这五个词的唯一一份**。
///
/// ⭐⭐ **为什么它必须只有一份**：同一个词会出现在好几个表面上，而
/// 「同一个表面两个名字」是本仓翻过最多次的车（「极速记账曾有 4 个中文名」那块碑）
/// ——⛔ 别在任何调用点再写一次 `L("垫付", …)`。
///
/// ## ⚠️⚠️ 2026-09-01 P1：**它的消费方少了三个**（⛔ 别照旧句子去找）
///
/// 记账表单那一行、账单详情页那一行、一句话记账的确认卡，今天印的都是
/// **去向短语**（`DestinationLabel`，`DestinationRow.swift`）—— 提案判定
/// 「充值 vs 存入」这类**术语**本身就是病根，P1 让它们从这三个表面上消失。
/// ⭐ 仍然在用这五个词的表面（**两处**）：
/// AI 批量编辑的筛选句（「只挑「充值」的账」，`SmartSettingsView`）、
/// 助手的动作流水（`AssistantActionLog`）。
///
/// ## ⭐⭐ 2026-09-01 P3 裁定：**这两处一个字不改**（原来这里写着「都是 P3 的射程」）
///
/// P3 复读之后翻案 —— 判据是**那两句话问的是哪一维**：
/// · 去向那套词汇的叶子**带实例**（「充进健身卡」= 档位 × 卡名）；
/// · 而批量编辑的筛选与动作流水手里**只有档位、没有实例**（它们说的是「所有充值行」，
///   ⛔ 不是某一张卡的充值行）。硬换过去只能印出「只挑「充进某张卡」的账」——
///   一个指不到任何东西的短语。
/// ⇒ 这五个词在这两处**是正确的词汇**，⛔ 不是「旧结构的残留」。
/// ⚠️ 同一条裁定的机器读者已经在案：`DestinationMenuTests` 那条
/// 「⛔ 别把这条改写成『全仓』：`LedgerKindLabel` …」的碑文。
/// ⚠️ 枚举口径：全仓 `grep LedgerKindLabel` 的**生产**命中就是这两处
/// （原来这里还列着「一句话记账那张卡的档位先验说明」——**那一处 P1 同批就换成了
/// 去向短语**，与上半句自相矛盾；`LogSentenceIntent` 与 `SmartSettingsView` 的
/// 助手日志卡今天走的都是 `DestinationLabel.phrase`）。
/// ⚠️⚠️ **2026-09-01 P2 W2 又少一处**：`RecurringTemplatesView` 那颗三档 `Picker`
/// 连同它印的档位名整个删了（那一行换成了「去向」），周期账到期通知的展开卡
/// 也改印 `DestinationLabel.phrase` —— 理由是模板从 V8 起带得动卡名，
/// 再印「充值」就会与表单上那句「充进健身卡」变成同一件事两个名字（宪章⑨）。
/// ⇒ 加新档位时这两份词表**都要**回答：库里那个串在这五个词里叫什么、
///   在去向那套词汇里又是哪一格。
/// 2026-09-02 新增的 `ConfigValue.entryKind` 字段行曾是第三个消费者；本轮 S12 已改走
/// `DestinationLabel.phrase`。确认卡、回执卡、操作流水的字段值与表单/详情页同词；
/// 上述两处按档位筛选的标题继续使用本词表，不能把这次修补扩大成全仓禁用。
///
/// ⚠️ 措辞纪律：**名词，不是句子**（宪章①「极简不解释」）。
/// 「垫付」而不是「我先垫的钱」；「算不算进合计」这句解释归教程页，⛔ 不上这一行。
/// ⚠️ 这句碑上一版写的是「『不计入合计』这句解释归教程页」—— 举的例子在
/// **2026-09-12** 之后是假话（`reimbursable` 已经计入，往来族三档全部计入）。
/// 纪律本身一个字没变：这一行只印名词。
/// ⚠️ `.plain` 叫「普通」而不是「消费」：一笔退款也是 `.plain`，
/// 叫它「消费」会在退款行上印一句不真的话。
enum LedgerKindLabel {
    static func text(_ kind: LedgerQueryKind, lang: String) -> String {
        switch kind {
        case .reimbursable:   return L("垫付", "Claim", lang)
        case .loan:           return L("借还款", "Lending", lang)
        case .topUp:          return L("充值", "Top-up", lang)
        case .savingsDeposit: return L("存入", "Deposit", lang)
        case .plain:          return L("普通", "Ordinary", lang)
        }
    }
}

// MARK: - 2.5 编辑一笔既有账时那一格怎么写（纯函数，2026-08-31 C4 抽出）

/// 「改这一笔时，`Transaction.entryKind`（2026-09-01 P1 起连同 `accountName`）
/// 那一格该写什么」——⭐ **判据全 App 唯一一份**。
///
/// ⭐⭐ **为什么抽到这里**：它原来长在 `AddTransactionFormView.ledgerKindEdit` 这个
/// 私有计算属性里，于是**一条测试都钉不住** —— 而它每一道分支挡的都是一次
/// **静默改数**（用户什么都没动、按一下保存，库里那一格变了）。
/// 抽出来之后表单那边只剩「把入参递进来」，⛔ 别在那边再判一遍。
///
/// ⚠️⚠️ **视图层今天只该调 `jointPlan`**（档位与卡名在表单上是一次选择，
/// 落库必须原子同走）；下面那个 `plan` 是它的**档位那一半**，四道 `.keep` 的
/// 逐条理由仍然写在它头上 —— ⛔ 别在视图里绕过 `jointPlan` 单独调它。
///
/// ## 四道 `.keep`（缺一不可，⛔ 别合并 —— 它们挡的是四件不同的事）
///
/// ① **那一行根本没显示**（四个 S1 模块全关）：用户没机会表态，而选中值恒是 `.plain`
///    —— 写下去就是把一笔充值改成普通消费，屏幕上唯一的变化是账单行上那个小箭头没了。
/// ② **库里那个串这一版认不出来**（来自更新版本的备份）**且**用户没动过：
///    照 `LedgerEntryKind.normalized` 那条「不认识的串原样保住」。
///    ⚠️「没动过」的判据是**值比较**（仍停在 `.plain`，也就是认不出来时的显示值）。
///    ⚠️⚠️ 这份代理判据是**旧「种类」选择器的形态知识**：认不出的串在那一行上
///    显示成「普通」，所以「仍停在 `.plain`」确实等于「没碰过」。⛔ 它在**去向**
///    那一行上不成立（认不出的串在那里显示成兜底格），所以 `jointPlan` 在调进来
///    之前先显式让路 —— 逐字理由在它头上那段「②的联合语境让路」。
/// ③ **选中值不在此刻的可选集里**（C4：那一档的模块已经关了）。
///    ⚠️ 不是 ② 的重复：② 是「串认不出来」（显示成 `.plain`），
///    ③ 是「串认得出、模块关着」（照样显示成它自己）。
///    ⚠️ ⛔ 不加「用户没动过」的合取项：名单外的值只可能是**起步值**
///    （选择器只写得进名单里的档）。⚠️ 2026-09-01 P1 改口：这条理由原来指着
///    `AddTransactionFormView.ledgerKindOptions`，那个属性**已随「种类」行一起删掉** ——
///    今天同一条理由的载体是 `DestinationMenu.build` 的**兜底格**
///    （`LedgerDestination.legacy`：菜单只写得进菜单里有的去向，名单外的当前值由它原样接住）。
/// ④ **库里那个串与选中的档说的是同一件事，而这一档的写侧落的是另一个串**。
///    ⭐ 今天只有 `.loan` 撞得上（一档对两档，见文件头 ①）：库里的 `loanRepay` 与
///    `loanOut` 在表单上是同一档，而 `storedWriteValue` 一律落 `loanOut` ——
///    没有这一道，编辑一笔「他还钱」的账、连碰都没碰这一行，那一格就被改写成了
///    「我借出」。余额算术看不出差别（`IOULedger.signedPrincipal` 两档都取 `tx.amount`），
///    但那仍然是一次没人要求过的写入，而这本账的失败方向是**宁可少动一笔**。
enum LedgerKindEdit {

    // MARK: ⭐⭐ 联合计划（2026-09-01 P1：档位与卡名是一次选择，落库必须原子同走）

    /// 「改这一笔时，`entryKind` **与** `accountName` 那两格各该写什么」。
    ///
    /// ⭐⭐ **为什么必须是一个函数**：表单里那两格已经合并成一行「去向」
    /// （`LedgerDestination`，控件在 `DestinationRow.swift`）—— 用户的一次选择
    /// 同时决定这两格。两处分别 `.set`/`.keep` 的那一天，就会落出
    /// 「档位改成了『花掉』、卡名还留着健身卡」这种**菜单里根本选不出来**的组合，
    /// 而那笔账会继续算进那张卡的余额，屏幕上却说它是一笔普通消费。
    ///
    /// ## 四道 `.keep` 怎么升的维（⛔ 一道都没少，⛔ 也别再各写一份）
    ///
    /// ① **那一行没显示** → 两格都 `.keep`。射程逐字不变（五个模块全关时用户没机会表态）。
    /// ②③ **认不出的串 / 菜单表达不了的组合** → 两格都 `.keep`。
    ///    ⭐ 这两道在联合层**合流成同一件事**：`DestinationMenu.derive` 把
    ///    「认不出来的档位串」「模块已关」「孤儿充值」「带着卡名的借贷账」全部折进
    ///    **兜底格**（`.legacy`）—— 于是「屏幕上原样显示」与「保存不改写」在结构上
    ///    是同一件事，⛔ 不再需要在这里比一次 `selectable.contains`。
    ///    ⚠️⚠️ 与②那条「用户动过就照他选的写」逐字一致：用户一旦从兜底格选走，
    ///    去向就不再是 `.legacy`。⛔ **但那不是自动发生的**（2026-09-01 P1 审查订正 ——
    ///    原来这里写着「这一道自然让路」，那句话对 `.plain` 那一族**不成立**）：
    ///    `plan` 的②靠**值比较**（`selected == .plain`）代理「用户没动过」，而那份判据
    ///    是旧「种类」选择器的形态知识 —— 认不出的串在**那一行**上显示成「普通」，
    ///    所以「仍停在 `.plain`」确实等于「没碰过」。去向这一行把认不出的串显示成
    ///    **兜底格**，于是「选中值落在 `.plain` 族」（花掉 / 人情 / 用某张卡付 /
    ///    用新的卡付）本身就是**用户动过的证据**，②在联合语境下纯粹误伤 ——
    ///    它会把档位 `.keep` 而卡名照写，落出这段碑自己声明「构造不出」的撕裂对。
    ///    ⇒ 下面那道 `unknown` 显式让路，把②交给兜底格接管（与③同一种接管方式）。
    /// ④ **同一档、不同串**（`loanRepay` vs `loanOut`）→ 档位那格 `.keep`。
    ///    ⚠️ 卡名那格此时恒 `.set(nil)` 且库里本来就是 nil（带着卡名的借贷账落在兜底格上，
    ///    走②③那道），所以④在联合层**构造不出**「卡名被顺手清掉」那种事。
    ///
    /// - Parameters:
    ///   - rowVisible: 「去向」那一行此刻在不在屏幕上（`DestinationMenu.Model.rowVisible`）。
    ///   - destination: 那一行现在选中的去向。
    ///   - typedAccountName: 「卡名」那一行此刻打着的字（只有「新的卡…」那一档用得上）。
    ///   - storedKindRaw: 库里 `entryKind` 那一格**现在**写着的串。
    /// - Returns: 两格各自的写入计划。
    static func jointPlan(rowVisible: Bool,
                          destination: LedgerDestination,
                          typedAccountName: String,
                          storedKindRaw: String?)
    -> (kind: TransactionManager.FieldEdit<String?>,
        account: TransactionManager.FieldEdit<String?>) {
        guard rowVisible else { return (.keep, .keep) }                          // ①
        if case .legacy = destination { return (.keep, .keep) }                  // ②③
        guard let selected = destination.storedKind else { return (.keep, .keep) }
        // ⭐ ②的联合语境让路：库里那个串**这一版认不出**（归一后非空、`fromStored` 回 nil）
        //    而走到这里说明去向已经不是兜底格 —— 那只可能是用户从兜底格**明确选走了**
        //    （`DestinationMenu.derive` 对认不出的串恒回 `.legacy`，编辑那条路的起步值
        //    必然是它；新建那条路 `storedKindRaw` 恒 nil，这一支够不着）。
        //    ⇒ 照他选的写，两格一起 `.set`（与选走到「充进某张卡」那条路**对称** ——
        //    那条今天已经全额兑现，只有 `.plain` 族半途而废，不对称本身就是缺陷证据）。
        // ⚠️ 判据必须用**归一后**的串（⛔ 别写 `storedKindRaw != nil`）：库里那个退化的
        //    空串归一成 nil、`fromStored` 读成 `.plain`，它 derive 出来是「花掉」而不是
        //    兜底格 ——「去向非 legacy」对它**不构成**触碰证据，`plan` 的②对它那道
        //    `.keep` 是既有的正确保守行为，⛔ 不许连带改动。
        // ⚠️ ⛔ 方向不许取保守的两格一起 `.keep`：那会与 `DestinationJointEditPlanTests`
        //    「② 用户从兜底格选走：照他选的写」以及 `plan` 头上「⛔ 别把②写成认不出来
        //    就永远不写 —— 那样这一笔的去向再也改不了」两条在案裁定直接冲突。
        let unknownStoredKind: Bool = {
            guard let raw = LedgerEntryKind.normalized(storedKindRaw) else { return false }
            return LedgerQueryKind.fromStored(raw) == nil
        }()
        // ④ + 正路：档位那一半照旧走下面那个函数（⛔ 别在这里复写它的分支）。
        // ⚠️ `selectable` 传 `[selected]`：③ 那一道已经由兜底格接管，这里再比一次
        //    只会把一次**合法**的写入误判成 `.keep`（用户明明选了它）。
        let kind: TransactionManager.FieldEdit<String?> = unknownStoredKind
            ? .set(selected.storedWriteValue)
            : plan(rowVisible: true,
                   selected: selected,
                   selectable: [selected],
                   storedRaw: storedKindRaw)
        let account: String?
        switch destination.accountSlot {
        case .none:            account = nil
        case .fixed(let name): account = name
        case .typed:           account = typedAccountName
        }
        // ⚠️ 归一交给 `TransactionManager.updateTransaction`（`LedgerEntryKind.normalized`：
        //    trim + 空串折 nil），⛔ 这里不先折一遍：两处各折一次就是两份会漂的归一。
        return (kind, .set(account))
    }

    // MARK: 档位那一半（⚠️ 联合计划的内件；⛔ 视图层别再直接调它）

    /// - Parameters:
    ///   - rowVisible: 「种类」那一行此刻在不在屏幕上（`ModuleToggle.ledgerKindRowVisible`）。
    ///   - selected: 选择器上现在选中的那一档。
    ///   - selectable: 此刻摆得出的那几档（`ModuleToggle.selectableKinds`）。
    ///     ⚠️ 由调用方传进来而不是这里现读 `UserDefaults`：这个函数一格都不读环境，
    ///     测试才钉得住（同 `StoredValueBalance.sessionEdit` 的 `rowVisible`）。
    ///   - storedRaw: 库里那一格**现在**写着的串（新建那条路恒 nil）。
    static func plan(rowVisible: Bool,
                     selected: LedgerQueryKind,
                     selectable: [LedgerQueryKind],
                     storedRaw: String?) -> TransactionManager.FieldEdit<String?> {
        guard rowVisible else { return .keep }                                   // ①
        let stored = LedgerQueryKind.fromStored(storedRaw)
        // ⚠️ 「认不出来」= **非空串**且 `fromStored` 回 nil。⛔ 别写成 `stored == nil`
        //    了事：`nil` 入参回的是 `.plain`（普通消费的真值），两者处置完全相反
        //    （碑在 `fromStored` 自己头上）。
        if storedRaw != nil, stored == nil, selected == .plain { return .keep }   // ②
        if !selectable.contains(selected) { return .keep }                       // ③
        // ⚠️ `let write =` 这一层不能省：`.plain` 的写侧是 **nil**（= 清空那一格），
        //    而库里那个退化的空串 `""` 也被 `fromStored` 读成 `.plain` —— 少了这一层，
        //    `"" != nil` 恒成立，于是空串会被这道 `.keep` 留在库里而不是被归一成 nil
        //    （行为与抽出前不同的唯一一格，实测出来的）。⇒ ④ 只管**两个具体串**之间的差别。
        if let raw = storedRaw, let write = selected.storedWriteValue,
           stored == selected, raw != write { return .keep }                     // ④
        return .set(selected.storedWriteValue)
    }
}

// MARK: - 3. 模块 footprint 与账户名单（纯查询）

/// `LedgerModule.footprint` 与账户 anyOf 词表的取数。
///
/// ⚠️⚠️ **全部是纯查询**（同 `LedgerModule.footprint` / `Capability.preview` 那块碑）：
/// footprint 每重绘一次就重算一遍，它一旦有副作用，光是看就会改账。
///
/// ⚠️ 走 `rangeTransactions(.distantPast, .distantFuture)` = **全表**。这是有意的：
/// 关闭确认框那句话问的是「关掉会不会丢东西」，而那是一个关于**整本账**的问题
/// （同 `ModuleRegistry.seededCategoryFootprint` 的「全时段，⛔ 不是当月」）。
/// ⚠️ **调用时机**（⛔ 不在任何每帧/每击键的路上 —— 这条是硬的）：
/// 两个 footprint 函数只在功能库页按下关闭开关时各走一次；`accountNames` 有**四个**
/// 调用点（按本段一贯的数法：`BulkLedgerEdit` 与 `LedgerEditSchema` 同出一处物理调用
/// 仍分两点记），都是**一次性**的 —— 批量编辑的账户 anyOf 词表（`BulkLedgerEdit`）、
/// 改账 schema 的同一格（`LedgerEditSchema`）、记账表单打开那一刻的去向菜单卡实例名单
/// （`AddTransactionFormView.rebuildAccountNames`，2026-08-31 新增；那边另加了一道
/// 「储值卡模块关着就不取数」的门，于是没开这个模块的人一次全表都不走），
/// 以及周期账模板表单的 `RecurringTemplateFormView.onAppear`（2026-09-01 P2 W2 新增；
/// 同样一次性、同样带那道「储值卡模块关着就不取数」的门）。
enum LedgerKindFootprint {

    /// 「库里有多少条属于这几档」。
    static func count(kinds: [LedgerEntryKind], in manager: TransactionManager) -> Int {
        let wanted = Set(kinds.map(\.rawValue))
        return manager.rangeTransactions(from: .distantPast, to: .distantFuture)
            .reduce(into: 0) { total, txn in
                if let raw = txn.entryKind, wanted.contains(raw) { total += 1 }
            }
    }

    /// 储值卡那一件的 footprint：**带账户名的行 ∪ 充值行**（⛔ 别只数其中一半）。
    ///
    /// 两族都要数的理由：用户可能只记了充值（还没记卡内消费），也可能给卡内消费
    /// 标了账户名却从没记过充值 —— 任何一边落空时说「库里有 0 条」都是一句假话。
    static func accountOrTopUpCount(in manager: TransactionManager) -> Int {
        let topUp = LedgerEntryKind.topUp.rawValue
        return manager.rangeTransactions(from: .distantPast, to: .distantFuture)
            .reduce(into: 0) { total, txn in
                if txn.accountName != nil || txn.entryKind == topUp { total += 1 }
            }
    }

    /// 账本里出现过的**储值账户名**（去重、排序稳定）。
    ///
    /// ⭐⭐ **归一化与币种那条同一个教训**：`Gym` 与 `gym ` 会分成两张卡，而屏幕上
    /// 那两行长得一模一样、余额各算一半。所以这里按**折叠键**（去空白 + 小写）去重，
    /// 落地名取**第一次出现**的那个拼写（同 `merchantBuckets` 的「库里的拼写说了算」）。
    /// ⚠️ 排序按折叠键升序 —— anyOf 词表的顺序必须稳定，否则同一句话在两次运行里
    /// 可能拿到不同的偏置（P2：无信号时模型按枚举位置选）。
    static func accountNames(in manager: TransactionManager) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for txn in manager.rangeTransactions(from: .distantPast, to: .distantFuture) {
            guard let raw = txn.accountName else { continue }
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            guard seen.insert(foldKey(name)).inserted else { continue }
            out.append(name)
        }
        return out.sorted { foldKey($0) < foldKey($1) }
    }

    /// 账户名的折叠键。⚠️ 与 `TransactionManager.categoryFoldKey` **刻意分开**：
    /// 那一份服务分类表（有自己的表、有改名/合并/删除三件套），这一份服务一个
    /// 只长在 `Transaction` 一张表上的裸字符串维度。合并成一份的代价是两个消费方
    /// 从此互相牵制。
    static func foldKey(_ raw: String) -> String {
        raw.lowercased().filter { !$0.isWhitespace }
    }
}
