//
//  LedgerDestination.swift
//  finance
//
//  ⚠️ 纯搬运（P0-A，2026-11-09）：搬自已删除的 `finance/DestinationRow.swift` 的 §1–§4
//  （`LedgerDestination` 值与落库映射、`DestinationMenu` 菜单构造、`DestinationLabel` 上屏的词），
//  都是纯函数、零 SwiftUI。代码一个字节没改；§5 以后的视图（DestinationRow / AccountNameRow /
//  PersonNameStrip…）随 1.0 UI 删除。调用方：`LedgerKindBridge`、`LedgerSentenceEntry`、
//  `LogSentenceIntent`、能力 shim 的 `ConfigValue.text`。
//  ⚠️ `DestinationMenu.ModuleFlags.current` 读 `ModuleToggle.isOn` —— v7 语义见 `ModuleShim.swift`。
//

import Foundation

// MARK: - 1. 值：这一笔的钱去了哪儿

/// 「去向」那一行此刻的值。**它是这一行的真相**，`(entryKind, accountName)` 两格由它派生
/// （`storedKindRaw` / `accountSlot`），⛔ 反过来不成立 —— 见 `LedgerDestination.relations`。
///
/// ⚠️ 它是**显示层的类型**，不进库、不进导出、不进 AI 词表。库里那两格照旧是
/// `Transaction.entryKind`（五个 rawValue 之一或 nil）与 `Transaction.accountName`。
enum LedgerDestination: Hashable {

    /// 花掉了 / 收进来了。**默认档**，也是绝大多数账的真值 —— 普通记账零交互。
    case spend

    /// 存进存钱罐（今天只有一只，`accountName` 保持 nil；多个存钱罐是 P4 的事，列已现成）。
    case savings

    /// 一张卡的两个动作。`name` 是**屏幕上那张卡的拼写**（分桶键，⛔ 别在调用点重拼）。
    case card(name: String, mode: CardMode)

    /// 还没有名字的卡（菜单里那条「新的卡…」）——名字由下面那一行「卡名」当场给。
    ///
    /// ⚠️ 值里**不带**名字：名字住在表单的 `accountName` @State 里。两处各存一份的那一天，
    /// 用户打字就会让这一行的值跟着变（= R-P 那块碑要挡的逐击键重排）。
    case newCard(mode: CardMode)

    /// 跟某个人的账（借出 / 借入 / 还款 / 回款，四象限方向全由**金额符号**表达）。
    case lending

    /// 人情往来（随礼 / 收礼）。
    ///
    /// ⚠️⚠️ **它落库与「花掉」逐位相同**（`entryKind = nil`、`accountName = nil`）：
    /// 人情今天的膜判据是**种子分类名**（S0 年代没有字段，碑在 `RelationsLedger` 文件头）。
    /// ⇒ 它在这一行上是一个**纯显示态**：改的是商户行的名字（「对方」）、人名胶囊、
    ///   以及退款开关那句方向语。⛔ 别为它发明一个新 rawValue —— 那是 P4 的 `gift` 档。
    case relations

    /// 垫付、等着报销回来。
    case claim

    /// ⭐⭐ **兜底格**：库里那对值落在这份菜单之外时，原样显示、保存不改写。
    ///
    /// 三种来源，处置完全相同：
    /// · 档位串这一版**认不出来**（来自更新版本的备份）；
    /// · 档位认得出、但**那一档的模块已经关了**（C4 那条过滤判据的表层升维）；
    /// · **组合本身菜单表达不了**（孤儿充值 = 充值而没有卡名；带着卡名的借贷账）。
    ///
    /// ⚠️ 没有它，`Menu` 的收起态会印一句**假话**（把一笔充值说成「花掉」），
    ///   而这正是 C4 落地时那道「名单外当前值兜一格」挡下来的东西 —— 表层从
    ///   「过滤档位」升级成「过滤组与实例」之后，那道兜底跟着升维成这一格。
    case legacy(kindRaw: String?, accountName: String?)

    /// 一张卡的两件事：把钱充进去、或者用它付。
    enum CardMode: Hashable {
        /// 充进去（钱还是自己的，只是换了个格子）。库里落 `topUp`。
        case topUp
        /// 用它付（钱真的花掉了，只是从卡里出）。库里落 **nil**（普通消费）+ 卡名。
        case spend
    }
}

// MARK: - 2. 落库映射（⭐ 全 App 唯一一份）

extension LedgerDestination {

    /// 卡名那一格该写什么。
    enum AccountSlot: Hashable {
        /// 清空（这一笔不属于任何卡）。
        case none
        /// 就是这个名字（菜单里挑中的那张卡）。
        case fixed(String)
        /// 由「卡名」那一行当场给（只有「新的卡…」这一档）。
        case typed
    }

    /// 这个去向对应库里 `entryKind` 那一格的**档位**。⭐ 判据只有这一处。
    ///
    /// ⚠️ 返回 `nil` **只**对兜底格成立 —— 它不参与写（落库走 `legacyKindRaw`）。
    /// ⛔ 别把它读成「普通消费」：普通消费是 `.plain`，而 `.plain` 的写侧才是 nil
    ///   （两者的处置完全相反，同 `LedgerQueryKind.fromStored` 头上那块碑）。
    var storedKind: LedgerQueryKind? {
        switch self {
        case .spend, .relations:            return .plain
        case .savings:                      return .savingsDeposit
        case .card(_, .topUp), .newCard(.topUp):  return .topUp
        case .card(_, .spend), .newCard(.spend):  return .plain
        case .lending:                      return .loan
        case .claim:                        return .reimbursable
        case .legacy:                       return nil
        }
    }

    /// 卡名那一格。
    var accountSlot: AccountSlot {
        switch self {
        case .card(let name, _):    return .fixed(name)
        case .newCard:              return .typed
        case .legacy(_, let name):  return name.map { .fixed($0) } ?? .none
        default:                    return .none
        }
    }

    /// 兜底格里库里原来那个档位串（其余档恒 nil）。
    var legacyKindRaw: String? {
        if case .legacy(let raw, _) = self { return raw }
        return nil
    }

    /// **新建**一笔账时，库里那两格该写什么。⭐ 判据只有这一处
    /// （编辑那条路走 `LedgerKindEdit.jointPlan` —— 它多背着四道 `.keep`）。
    ///
    /// 兜底格原样落库：包括没有卡名的充值，以及「等报销 + 卡名」等旧组合。
    /// 保存时不抹平成普通消费；是否计入合计由 LedgerEntryKind.counts 决定。
    /// 充值不计入，等报销自 2026-09-12 起计入；账单行用「不计入」文字说明。
    ///
    /// - Parameter typedAccountName: 「卡名」那一行此刻打着的字（只有「新的卡…」用得上）。
    ///   ⚠️ 归一交给 `TransactionManager`（`LedgerEntryKind.normalized`：trim + 空串折 nil），
    ///   ⛔ 这里不先折一遍：两处各折一次就是两份会漂的归一。
    func newRecordFields(typedAccountName: String) -> (kindRaw: String?, accountName: String?) {
        if case .legacy(let raw, let account) = self { return (raw, account) }
        switch accountSlot {
        case .none:            return (storedKind?.storedWriteValue, nil)
        case .fixed(let name): return (storedKind?.storedWriteValue, name)
        case .typed:           return (storedKind?.storedWriteValue, typedAccountName)
        }
    }

    /// 这一笔属于**卡族**吗（次数那一行的门控之一）。
    ///
    /// ⚠️ 兜底格里也可能是卡族：孤儿充值（`topUp` 而没有卡名）与带卡名的行都算 ——
    /// 判据是「这一笔跟一张卡有关」，⛔ 不是「菜单里选中了一张卡」。
    /// 少了这一半，一张**已经带着次数**的旧账在编辑页上会看不见自己那一格。
    var isCardFamily: Bool {
        switch self {
        case .card, .newCard: return true
        case .legacy(let raw, let name):
            return name != nil || raw == LedgerEntryKind.topUp.rawValue
        default: return false
        }
    }

    /// 商户那一格此刻装的是**人名**吗（借出借入 / 人情往来那条既有例外，
    /// 碑在 `IOUView` 文件头）。⇒ 行名改叫「对方」、上方出人名胶囊。
    var namesAPerson: Bool {
        switch self {
        case .lending, .relations: return true
        default: return false
        }
    }

    /// 方向语（退款开关那句话）按**哪一档**说。
    ///
    /// ⚠️⚠️ 判据是**这一笔的档位本身**，⛔ 不是「它在不在菜单里」：编辑一笔已经是
    /// `loanOut` 的账时，就算五个模块全关、这一行根本不渲染，那颗开关说
    /// 「钱到我这了」仍然是**实话**（那一笔确实是借贷，负号确实是钱回来了）。
    /// ⇒ 兜底格照样答得出自己的档位 —— 这条是 B 批那块碑的逐字继承。
    var directionKind: LedgerQueryKind? {
        if case .legacy(let raw, _) = self { return raw.flatMap(LedgerQueryKind.fromStored) }
        return storedKind
    }
}

// MARK: - 3. 菜单构造（纯函数，零环境读取）

/// 「去向」那个菜单**此刻长什么样**——⭐ 判据全 App 唯一一份，且**一格环境都不读**
/// （模块开关与卡名单由调用方递进来，测试才钉得住；同 `LedgerKindEdit.plan` 的分层）。
enum DestinationMenu {

    /// 五个相关模块此刻的姿势。
    ///
    /// ⚠️ 比 C4 那份 `selectableKinds` **多一个** `relationsLedger`：人情不是一个档位
    /// （它落库与普通消费逐位相同），所以它进不了「种类」那份名单，却**是**一个去向。
    /// ⇒ 「这一行会不会出现」的判据因此比 `ModuleToggle.ledgerKindRowVisible` 宽一个模块。
    struct ModuleFlags: Hashable {
        var storedValue: Bool = false
        var savingsGoal: Bool = false
        var iouLedger: Bool = false
        var relationsLedger: Bool = false
        var expenseClaims: Bool = false

        static let none = ModuleFlags()
        /// 全开。⚠️ 只给**只读重释**用（详情页 / 确认卡上那句去向短语要的是
        /// 「这对值本身是什么」，与「用户此刻开着哪几个模块」无关）。
        static let all = ModuleFlags(storedValue: true, savingsGoal: true, iouLedger: true,
                                     relationsLedger: true, expenseClaims: true)

        static func current(_ defaults: UserDefaults = .standard) -> ModuleFlags {
            ModuleFlags(storedValue: ModuleToggle.isOn(.storedValue, defaults),
                        savingsGoal: ModuleToggle.isOn(.savingsGoal, defaults),
                        iouLedger: ModuleToggle.isOn(.iouLedger, defaults),
                        relationsLedger: ModuleToggle.isOn(.relationsLedger, defaults),
                        expenseClaims: ModuleToggle.isOn(.expenseClaims, defaults))
        }

        /// **周期账模板那一行**够得着的模块（2026-09-01 P2 W2）。
        ///
        /// ⚠️⚠️ 比 `.current` **窄三个**，这是刻意的，⛔ 别合并成一个工厂：
        /// 一条模板只表达得完整 `topUp` / `savingsDeposit` 两档
        /// （名单与逐档否决理由在 `RecurringTemplate.selectableKinds` 上 ——
        /// `.loan` 是有可验证灾难的**硬否决**，`.reimbursable` 是软否决，
        /// 人情那一档则连库里的落法都与普通消费逐位相同、模板上根本分辨不出来）。
        /// 用宽名单去构造窄选项，会渲染出一个「只开了报销、却只能选充值/存钱罐」的菜单 ——
        /// 用户打开一行跟他刚打开的那个模块毫无关系的东西。
        /// ⇒ 这两格逐字对应 `ModuleToggle.recurringKindRowVisible` 的那两个 `isOn`，
        ///   两者的等价性由 `RecurringDestinationTests` 的四格矩阵钉着（⛔ 别只改一边）。
        static func recurring(_ defaults: UserDefaults = .standard) -> ModuleFlags {
            ModuleFlags(storedValue: ModuleToggle.isOn(.storedValue, defaults),
                        savingsGoal: ModuleToggle.isOn(.savingsGoal, defaults))
        }
    }

    /// 菜单里的一个组。⛔ 组内一件都没有时整组不出现（提案：「没开的模块整组不出现」）。
    enum GroupKind: String, Hashable, CaseIterable {
        /// 还是自己的钱，换了个格子：存钱罐 + 每一张卡 + 新的卡…
        case pocket
        /// 和别人的钱：欠账 / 人情。
        case people
        /// 和工作有关：等报销。
        case work
    }

    /// 一张卡在菜单里的那一条（点开是两个动作：充进去 / 用它付）。
    struct CardEntry: Hashable, Identifiable {
        /// nil = 「新的卡…」。
        let name: String?
        var id: String { name ?? "\u{1F}new-card" }
    }

    struct Group: Hashable, Identifiable {
        let kind: GroupKind
        /// 直接摆出来的那几档（`Picker` 那一段）。AX 档里被拍平的卡动作也落在这里。
        let leaves: [LedgerDestination]
        /// 要点开二级菜单的那几张卡。⚠️ **AX 档恒空**（见 `build` 的 `flattensCards`）。
        let cards: [CardEntry]
        var id: GroupKind { kind }
    }

    struct Model: Hashable {
        let groups: [Group]
        /// 兜底格：当前值不在这份菜单里时原样接一条（`LedgerDestination.legacy` 的载体，
        /// 但也接得住「模块刚被关掉」这类合法档）。
        let fallback: LedgerDestination?
        /// 卡的两个动作被拍平成了兄弟项（辅助功能字号档）。
        let flattensCards: Bool

        /// ⭐⭐ **这一行此刻出不出现**：判据 = **组里有东西**。
        ///
        /// ⚠️ ⛔ **兜底格不单独让这一行出现**：那正是 R-M0 第一道 `.keep` 的射程 ——
        /// 五个模块全关时用户没机会表态，这一行不该冒出来，而库里那两格
        /// 一个字节都不许被写（`LedgerKindEdit.jointPlan` 的 ①）。
        /// ⚠️ 只剩「花掉」一档时也不出现：一个只有一个选项的选择器是别踩清单上的东西
        /// （同 `ledgerKindRowVisible` 那句 `> 1` 的理由）。
        var rowVisible: Bool { !groups.isEmpty }
    }

    /// 造菜单。
    ///
    /// - Parameters:
    ///   - cards: 账本里**已经有的卡名**（`LedgerKindFootprint.accountNames` 的产物 ——
    ///     全 App 唯一一份 distinct 口径，折叠键去重、拼写取库里第一次出现的那个）。
    ///     ⚠️ 这正是 B 批那条卡名候选条的**同一份数据**：候选条被这份菜单结构性吸收，
    ///     ⛔ 别在这里换成别的口径（换了就会出现「胶囊亮着的那张卡与菜单里那张不是同一张」）。
    ///   - current: 此刻选中的去向（决定要不要兜底格、以及把它那张卡补进名单）。
    ///   - flattensCards: 把每张卡的两个动作拍平成兄弟项。⭐ 辅助功能字号档走 true
    ///     （形态裁定见 `DestinationMenuContent`）。
    ///   - cardModes: 一张卡在这份菜单里**摆得出哪几个动作**（2026-09-01 P2 W2 新增）。
    ///     ⭐ 记账表单走默认的两个（充进去 / 用它付）；**周期账模板只传 `[.topUp]`** ——
    ///     「用它付」落库是 `entryKind = nil` + 卡名（一笔普通消费），把它摆进模板
    ///     等于替用户开一个新的资金流动形态（「每月从健身卡扣一次课时」），
    ///     逐字理由写在 `RecurringTemplate.selectableKinds` 末尾那段。
    ///     ⚠️ 只剩一个动作时**恒拍平**（见下面 `flattens`）：一条点开只有一项的二级菜单
    ///     是别踩清单上的东西（同「只有一个选项的选择器」那条）。
    ///     ⛔ 空数组不是一种用法（那等于「储值卡开着但一张卡也摆不出来」）——
    ///     真要那样请把 `modules.storedValue` 关掉，两者的语义完全不同。
    static func build(cards: [String],
                      modules: ModuleFlags,
                      current: LedgerDestination,
                      flattensCards: Bool,
                      cardModes: [LedgerDestination.CardMode] = [.topUp, .spend]) -> Model {
        var groups: [Group] = []
        // 「拍平」的两个来源：辅助功能字号（形态裁定）与「动作只剩一个」（结构必然）。
        let flattens = flattensCards || cardModes.count < 2

        // ── 口袋 ──
        var pocketLeaves: [LedgerDestination] = []
        var pocketCards: [CardEntry] = []
        if modules.savingsGoal { pocketLeaves.append(.savings) }
        if modules.storedValue {
            let names = cardNames(cards, includingCurrent: current)
            if flattens {
                for name in names {
                    for mode in cardModes { pocketLeaves.append(.card(name: name, mode: mode)) }
                }
                for mode in cardModes { pocketLeaves.append(.newCard(mode: mode)) }
            } else {
                pocketCards = names.map { CardEntry(name: $0) } + [CardEntry(name: nil)]
            }
        }
        if !pocketLeaves.isEmpty || !pocketCards.isEmpty {
            groups.append(Group(kind: .pocket, leaves: pocketLeaves, cards: pocketCards))
        }

        // ── 别人 ──
        var peopleLeaves: [LedgerDestination] = []
        if modules.iouLedger { peopleLeaves.append(.lending) }
        if modules.relationsLedger { peopleLeaves.append(.relations) }
        if !peopleLeaves.isEmpty {
            groups.append(Group(kind: .people, leaves: peopleLeaves, cards: []))
        }

        // ── 工作 ──
        if modules.expenseClaims {
            groups.append(Group(kind: .work, leaves: [.claim], cards: []))
        }

        let fallback = contains(current, in: groups) ? nil : current
        return Model(groups: groups, fallback: fallback, flattensCards: flattens)
    }

    /// 卡名单 = 账本里那几张 ＋ **当前值那一张**（不在名单里时接进来；折叠键撞上、
    /// 而拼写不同时**换成当前值那个拼写**）。
    ///
    /// ⭐ 为什么要补这一张：① `accountNames` 是在 `onAppear` 里取的，首帧那一瞬名单是空的；
    /// ② 库里那笔账的拼写可能与名单里那张只差大小写/空白（名单取的是**第一次出现**的拼写）。
    /// 两种情形下菜单里都会没有它 —— 而 `Menu` 的收起态照旧要说得出自己是谁。
    /// ⚠️ 比较走**折叠键**（`LedgerKindFootprint.foldKey`，去空白 + 小写）= 余额分桶那一份，
    /// 于是「菜单里这一条」与「这一笔算进那张卡」结构上是同一件事（宪章⑨）。
    ///
    /// ⭐⭐ **为什么②那一支要「换拼写」而不是「原样放过」**（2026-09-01 P1 审查订正）：
    /// 成员判定走折叠键，而 `Picker` 的选中态走 `Hashable` **逐位相等** —— 名单里留着
    /// `Gym`、当前值是 `GYM` 时，两边不相等，于是**整个菜单一格勾都没有**（违反本文件
    /// 形态知识②「勾在选中项那一格上」：收起态那句短语只说得出「现在是什么」，
    /// 说不出「我站在哪一格」），而且收起态印「用GYM付」、菜单里印 `Gym` ——
    /// 同一张卡两种拼写同屏（宪章⑨）。换成当前值的拼写之后，tag 与 selection 恢复相等，
    /// 重选同一格也不再是一次「改了拼写」的伪改动（`formHasEdits` 会因此白问一句「放弃修改？」）。
    /// ⚠️ **位置不动**（就地替换那一格，⛔ 不是删掉再追加到末尾）：菜单的序是
    /// `accountNames` 那份稳定序，挪位置会让同一张卡在两次打开之间换行。
    private static func cardNames(_ cards: [String],
                                  includingCurrent current: LedgerDestination) -> [String] {
        guard case .card(let name, _) = current else { return cards }
        let key = LedgerKindFootprint.foldKey(name)
        guard let index = cards.firstIndex(where: { LedgerKindFootprint.foldKey($0) == key })
        else { return cards + [name] }
        guard cards[index] != name else { return cards }
        var out = cards
        out[index] = name
        return out
    }

    /// 「这个去向摆得出来吗」。⚠️ 卡按**折叠键**比（同上）。
    static func contains(_ destination: LedgerDestination, in groups: [Group]) -> Bool {
        if case .spend = destination { return true }        // 「花掉」恒在
        for group in groups {
            if group.leaves.contains(destination) { return true }
            switch destination {
            case .card(let name, _):
                let key = LedgerKindFootprint.foldKey(name)
                if group.cards.contains(where: {
                    $0.name.map { LedgerKindFootprint.foldKey($0) == key } ?? false
                }) { return true }
            case .newCard:
                if group.cards.contains(where: { $0.name == nil }) { return true }
            default:
                break
            }
        }
        return false
    }

    // MARK: 库里那两格 → 这一行的值

    /// ⭐⭐ **重释的唯一入口**：`(entryKind, accountName)` → 去向。
    ///
    /// ⚠️ 这是一个**读侧重释**，库里一格都不改写（提案 §五「同构映射，零改写」）。
    /// ⚠️ 落不进菜单的组合一律回 `.legacy` —— 于是「屏幕上原样显示」与
    ///   「保存时那两格 `.keep`」在结构上是同一件事（`LedgerKindEdit.jointPlan`）。
    ///
    /// - Parameters:
    ///   - isRelationsCategory: 这一笔的分类是不是人情往来的种子
    ///     （`ModuleToggle.isSeededCategory(.relationsLedger, named:)` 的产物）。
    ///     ⚠️ 由调用方算好递进来：这个函数一格环境都不读。
    static func derive(storedKindRaw: String?,
                       accountName: String?,
                       isRelationsCategory: Bool,
                       modules: ModuleFlags) -> LedgerDestination {
        // 归一走全 App 唯一那一份（trim + 空串折 nil）。
        let account = LedgerEntryKind.normalized(accountName)
        let rawKind = LedgerEntryKind.normalized(storedKindRaw)
        let legacy = LedgerDestination.legacy(kindRaw: rawKind, accountName: account)
        // 「认不出来的档位串」= 非空且 `fromStored` 回 nil（碑在那个函数头上）。
        guard let kind = LedgerQueryKind.fromStored(rawKind) else { return legacy }
        switch kind {
        case .plain:
            if let account { return modules.storedValue ? .card(name: account, mode: .spend) : legacy }
            if isRelationsCategory && modules.relationsLedger { return .relations }
            return .spend
        case .topUp:
            // ⚠️ 没有卡名的充值 = **孤儿充值**（那条黑洞的手动形态）：菜单里造不出来，
            //    于是它落进兜底格 —— 原样显示、保存不改写。根治在 P2（模板补列 + 口袋页
            //    那一行「没写卡名的充值 · N 笔」）。
            guard let account else { return legacy }
            return modules.storedValue ? .card(name: account, mode: .topUp) : legacy
        case .savingsDeposit:
            guard account == nil else { return legacy }     // 带名字的存钱罐是 P4
            return modules.savingsGoal ? .savings : legacy
        case .loan:
            guard account == nil else { return legacy }     // 带卡名的借贷账：菜单表达不了
            return modules.iouLedger ? .lending : legacy
        case .reimbursable:
            guard account == nil else { return legacy }
            return modules.expenseClaims ? .claim : legacy
        }
    }

    /// 同上，但入参是 `LedgerQueryKind`（`FormPrefill` / 草稿那两条路）。
    ///
    /// ⚠️ 转换走 `storedWriteValue`（写侧那一份）—— ⛔ 别在调用点自己拼字符串：
    /// `.loan` 一档对两档，写侧一律落 `loanOut`（碑在 `LedgerKindBridge` 文件头 ①）。
    static func derive(kind: LedgerQueryKind?,
                       accountName: String?,
                       isRelationsCategory: Bool,
                       modules: ModuleFlags) -> LedgerDestination {
        derive(storedKindRaw: kind?.storedWriteValue,
               accountName: accountName,
               isRelationsCategory: isRelationsCategory,
               modules: modules)
    }
}

// MARK: - 4. 上屏的词（⭐ 全 App 只有这一份）

/// 去向短语与方向语。**表单收起态 / 详情页那一行 / 一句话记账的确认卡共用这一份**。
///
/// ⭐⭐ 为什么必须只有一份：同一个去向会同时出现在这三个表面上，而「同一个表面两个名字」
/// 是本仓翻过最多次的车（「极速记账曾有 4 个中文名」那块碑）。
///
/// ⚠️ 措辞纪律：**短语，不是句子**（宪章①）。「充进健身卡」而不是「把钱充进健身卡里」；
/// 「不计入合计」这句解释归教程页，⛔ 不上这一行。
/// ⚠️⚠️ **五个 rawValue ⛔ 永不上屏**：认不出的**未来档位串**是唯一的例外，
/// 它原样印那个串 —— 印一句「花掉」是假话，整行不印是把一个真实存在的值藏起来
/// （与详情页那条裁定逐字同一条，失败方向同 `LedgerEntryKind.counts`）。
enum DestinationLabel {

    /// 行名。
    static func rowTitle(_ lang: String) -> String { L("去向", "Destination", lang) }

    /// 收起态那个值 / 详情页那一行的值。
    static func text(_ destination: LedgerDestination, lang: String) -> String {
        switch destination {
        case .spend:      return kindText(.plain, accountName: nil, lang: lang)
        case .savings:    return kindText(.savingsDeposit, accountName: nil, lang: lang)
        case .lending:    return kindText(.loan, accountName: nil, lang: lang)
        case .claim:      return kindText(.reimbursable, accountName: nil, lang: lang)
        // ⚠️ 人情落库与「花掉」逐位相同（碑在那个 case 上），所以它**只有**这一条路
        //    能说出自己的名字 —— 只有屏幕上那一行知道用户选的是它。
        case .relations:  return L("人情", "Gift", lang)
        case .card(let name, .topUp):  return kindText(.topUp, accountName: name, lang: lang)
        case .card(let name, .spend):  return kindText(.plain, accountName: name, lang: lang)
        case .newCard(.topUp):         return L("充进新的卡", "Into a new card", lang)
        case .newCard(.spend):         return L("用新的卡付", "Paid with a new card", lang)
        case .legacy(let raw, let account):
            guard let raw else { return kindText(.plain, accountName: account, lang: lang) }
            // ⚠️ 认不出来的**未来档位串**原样印（唯一一处 rawValue 上屏，理由见本 enum 头上那段）。
            guard let kind = LedgerQueryKind.fromStored(raw) else {
                return account.map { "\(raw) · \($0)" } ?? raw
            }
            return kindText(kind, accountName: account, lang: lang)
        }
    }

    /// ⭐⭐ **词汇本体**：`(档位, 卡名)` 这一对**任意**组合各叫什么。
    ///
    /// ⚠️⚠️ 它必须是**全的**（五档 × 有没有卡名 = 十格全部答得出）：菜单里造不出来的
    /// 那几格（没有卡名的充值、带着卡名的借贷账）正是兜底格要显示的东西 ——
    /// 少一格就会有一笔账在屏幕上说不出自己是谁。
    /// ⛔ **这里一个字都不许再落回 `LedgerKindLabel`**：那五个词（充值/存入/借还款/垫付/普通）
    /// 正是提案判定的病根本身，本批要让它们从表单、详情页、确认卡上消失。
    /// （`LedgerKindLabel` 仍然服务它自己那两个表面：AI 批量编辑的筛选句、助手动作流水
    ///   —— 那些是 P3 的射程，⛔ 不顺手改。⚠️ 2026-09-01 P2 W2 起**周期账那一行不在其中了**：
    ///   它换成了本文件这一份，⛔ 别照旧句子去找那颗 `Picker`。）
    ///   （本轮 S12 已把配动词确认卡 / 回执卡 / 操作流水字段行的 `ConfigValue.entryKind` 接到本份短语；
    ///   批量操作标题的档位筛选维度仍按 `LedgerKindBridge` 既有裁定。）
    static func kindText(_ kind: LedgerQueryKind, accountName: String?, lang: String) -> String {
        switch (kind, accountName) {
        case (.plain, nil):            return L("花掉", "Spent", lang)
        case (.plain, let name?):      return L("用\(name)付", "Paid with \(name)", lang)
        case (.topUp, let name?):      return L("充进\(name)", "Into \(name)", lang)
        // 孤儿充值（充值而没有卡名）：⛔ 不许印成「花掉」（那是假话），也⛔ 不许不印。
        // 它在 P2 的口袋页上会有一行「没写卡名的充值 · N 笔」把自己领回去。
        case (.topUp, nil):            return L("充进卡里", "Into a card", lang)
        case (.savingsDeposit, nil):   return L("存钱罐", "Savings jar", lang)
        case (.loan, nil):             return L("欠账", "IOU", lang)
        case (.reimbursable, nil):     return L("等报销", "Awaiting claim", lang)
        // 剩下三档带着卡名：菜单里造不出来（今天只可能来自导入/批量编辑/更早的表单）。
        // 两件事都是真的，就都说出来 —— ⛔ 别挑一件说。
        case (.savingsDeposit, let name?), (.loan, let name?), (.reimbursable, let name?):
            return "\(kindText(kind, accountName: nil, lang: lang)) · \(name)"
        }
    }

    /// 二级菜单里那两个动作。⚠️ 卡名是它们的**父项**，所以这里只说动作。
    static func cardAction(_ mode: LedgerDestination.CardMode, lang: String) -> String {
        switch mode {
        case .topUp: return L("充进去", "Top up", lang)
        case .spend: return L("用它付", "Pay with it", lang)
        }
    }

    /// 「新的卡…」那一条（点开仍是两个动作 —— ⛔ 别替用户猜第一笔是充值还是消费）。
    static func newCard(_ lang: String) -> String { L("新的卡…", "New card…", lang) }

    /// 组头。
    ///
    /// ⚠️ 中间那组提案里写的是「别人」，这里落成「**跟人**」是被**译文契约**逼出来的：
    /// `L()` 的 key 是中文那一侧，而「别人」这个 key 已经被 AA 计算器那颗
    /// 「谁垫的钱：我 / 别人」占着（英文侧是 `Someone else`）。同一个 key 两个英文串
    /// 是 `check-translations.py` 反方向第 8 条明写的缺陷 —— 更要命的是 fr/de/es/pt
    /// 按 key 查表：这个组头会渲染成「某个别人」，一个组头说不通的话。
    /// ⛔ 别「顺手」改 AA 那颗的文案去腾这个 key。
    static func groupTitle(_ kind: DestinationMenu.GroupKind, lang: String) -> String {
        switch kind {
        case .pocket: return L("口袋", "Pockets", lang)
        case .people: return L("跟人", "People", lang)
        case .work:   return L("工作", "Work", lang)
        }
    }

    /// 商户那一行此刻叫什么（去向是「欠账 / 人情」时就地改叫「对方」）。
    ///
    /// ⭐ 这是 B 批「退款开关按上下文换文案」那条先例的推广：**同一格在不同去向下
    /// 装的不是同一种东西**，名字就该跟着换（人名进商户格是既有例外，碑在 `IOUView` 文件头）。
    /// ⭐ 2026-09-23 小字收口批起它**同时是那一格的 placeholder**（行名删掉之后屏幕上那半个名字）：
    ///   原来占位另有一支 `merchantPlaceholder`，印的是示例句「例如：星巴克 / 例如：张三」——
    ///   示例是宪章①要删的那类解释，而且一格两个名字（屏幕上一个、VoiceOver 念另一个）。
    ///   ⇒ 那一支删了，屏幕与语音通道从此是同一个词（宿主 `AddTransactionFormView.merchantRows`）。
    static func merchantTitle(_ destination: LedgerDestination, lang: String) -> String {
        destination.namesAPerson ? L("对方", "Counterparty", lang) : L("商户", "Merchant", lang)
    }

    /// ⭐⭐ **方向语**：金额区那颗开关此刻叫什么（2026-09-01 P1，显示层单点）。
    ///
    /// ⛔⛔ **语义零变化**：开关做的事一个字节都没动（开 = 金额取负，判据仍在
    /// `signedAmount`；副标题那句输入约定也照旧）。换的只是这一行的**名字**。
    ///
    /// 逐档裁定（提案 §三 + 用户 2026-09-01 拍板）：
    /// · **花掉 →「退款」**（⭐ 2026-09-04 验收轮 2 · M-17 从「退款」收成两个字：
    ///   简报 §2.4、画稿 `canvas/parts/AddForm.body.html` 与裁定 123 正文写的都是「退款」，
    ///   而屏幕上印的是四个字；AX5 档（`53` 实截）这四个字还独占一整行）；
    /// · **存钱罐 →「取出来」** —— 这条流今天全 App 没有名字（`savingsDeposit` 负号那一支），
    ///   给它一个名字是本批唯一新增的**语义可见性**；
    /// · **卡 →「退款」**（⭐ 裁定：卡内消费的退款就是一次退款，语义如常；
    ///   「充进去」那一档的负号确实也读得通「退回来」，两者共用同一句话⛔ 不再细分 ——
    ///   细分要问「这是充错了还是买的东西退了」，而库里根本不区分）；
    /// · **欠账 →「钱到我这了」** —— ⭐ **借入自此有名分**：它诚实覆盖「他还我」与
    ///   「我借入」两种叙事，因为**存储模型本来就不区分**（写侧一律 `loanOut`、方向只有符号，
    ///   碑在 `LedgerKindBridge` 文件头 ①；`IOUView` 的四象限算术现成）。
    ///   「还款 = 把退款开关打开」这条术语跳整条消失；
    /// · **人情 →「收到的」**（收礼走的是同一颗开关）。
    ///
    /// ⚠️ 判据是 `directionKind` + 分类那一条，**两条口径刻意不同，⛔ 别合并**：
    /// · 档位那条问的是这一笔的档位本身，**不含**「这一行在不在屏幕上」（碑在 `directionKind`）；
    /// · 分类那条问的是 `ModuleToggle.isSeededCategory`（**按名字**）—— 模块关掉只收走界面，
    ///   那几个分类照常在库里，那时收一份礼仍然是「收到的」。
    /// ⚠️ 人情那一档有**两条路**通到同一句话（选了「人情」这一格 / 分类挑了一颗人情种子），
    ///   它们说的是同一件事，所以给同一个词（宪章⑨：同一数据两处显示必须同口径）。
    static func refundToggle(_ destination: LedgerDestination,
                             isRelationsCategory: Bool,
                             lang: String) -> String {
        switch destination.directionKind {
        case .loan:           return L("钱到我这了", "The money came to me", lang)
        case .savingsDeposit: return L("取出来", "Taking it out", lang)
        default:
            if case .relations = destination { return L("收到的", "Received", lang) }
            if isRelationsCategory { return L("收到的", "Received", lang) }
            // 单笔方向有自己的 key；聚合「退款 / Refunds」保持复数。
            return L("退回来的", "Refunded", lang)
        }
    }

    /// 库里那两格 → 一句去向短语（**详情页 / 确认卡专用的只读重释**）。
    ///
    /// ⚠️ **一格模块开关都不读**：这两个表面回答的是「这一笔账**是什么**」，
    /// 与「用户此刻开着哪几个模块」无关 —— 关掉储值卡之后，一笔标着健身卡的账
    /// 在它自己的页面上仍然该说自己属于健身卡（S1 的关闭语义是收走界面，
    /// ⛔ 不是把事实藏起来；同详情页那条既有裁定）。
    /// ⇒ 走的正是**兜底格那条读法**（`.legacy` 就是「这一对值本身」的载体）。
    /// ⚠️ 人情那一档**不进这条路**：它落库与普通消费逐位相同，
    ///   在只有 `(kind, account)` 两格的地方分辨不出来 —— 而分辨不出来时
    ///   宁可什么都不说（那两个表面本来就只在 `entryKind` / 卡名有值时才出现）。
    static func phrase(kindRaw: String?, accountName: String?, lang: String) -> String {
        text(.legacy(kindRaw: LedgerEntryKind.normalized(kindRaw),
                     accountName: LedgerEntryKind.normalized(accountName)),
             lang: lang)
    }

    /// 同上，入参是 AI 侧那张词表（一句话记账的确认卡）。
    static func phrase(kind: LedgerQueryKind, accountName: String?, lang: String) -> String {
        phrase(kindRaw: kind.storedWriteValue, accountName: accountName, lang: lang)
    }

}

