//
//  LedgerKindOptionsTests.swift
//  financeTests
//
//  「档位」那一族的**两份判据**（2026-08-31 用户拍板 C4）：
//    ① `ModuleToggle.moduleKey(forKind:)` / `.selectableKinds` —— 摆得出哪几档；
//    ② `LedgerKindEdit.plan` —— 编辑一笔既有账时那一格该怎么写（四道 `.keep`）。
//  外加 ③ `ModuleToggle.isSeededCategory`（退款开关那句上下文文案的判据之一）。
//
//  ## ⚠️⚠️ 2026-09-01 P1 之后，这两份判据**各自的消费方变了**（判据本身一个字没改）
//
//  记账表单那一行已经换成了「去向」（`DestinationRow.swift`，三行合一），它的菜单
//  按**组与实例**过滤，判据在 `DestinationMenu.build`（会红读者在 `DestinationMenuTests`）。
//  ⇒ 这个文件里这两份判据**没有被推翻，是换了读者**：
//  · `selectableKinds` 今天服务的是**一句话记账那道上游闸**（`LedgerSentenceExtractor`）
//    与**周期账**那一行 —— 两处都还在按「档」问问题，所以这十六格一格都不许删；
//  · `LedgerKindEdit.plan` 成了 `jointPlan`（档位+卡名联合计划）的**档位那一半**，
//    四道 `.keep` 原样在跑；联合层那四道的升维在 `DestinationMenuTests` 里另钉一份。
//  ⛔ 别因为「表单不这么问了」就把这个文件删掉：删了之后，上游闸与周期账那一行
//  就再也没有会红的读者。
//
//  ## 为什么这三族值得各自钉住
//
//  C4 之前这一行是**五档全给**，碑文写着「⛔ 不按模块过滤选项」。审计实测出的账是：
//  只开了「存钱目标」的新手在这一行里看到「垫付」，选了它 → 那笔钱静默退出本月合计，
//  而能解释它的「报销账」页因为模块关着根本不存在（`docs/library-ux-audit-2026-08-31.md` §4）。
//  ⚠️⚠️ **上面那个后果是 2026-08-31 的实况，⛔ 别照它去复现**：用户 2026-09-12 把
//  `reimbursable` 也改判成**计入**（整段裁定在 `LedgerEntryKind` 文件头），
//  今天选「垫付」一分钱都不动合计，剩下的后果只有「那笔账去了一页看不见的地方」。
//  ⭐ 这道过滤闸的必要性**不靠那个后果**：它守的是第 ③ 节那件事（已关模块的档位
//  照样显示、照样存回去），而「一行里摆着一个没有页面能解释的档位」本身就够。
//  过滤落地之后，**原来那条顾虑变成了这个文件的第 ③ 节**：编辑一笔属于已关模块的账时，
//  那个档位必须照样显示、照样存回去 —— 一次「什么都没动、按一下保存，库里那一格变了」
//  是 typecheck / 四语门 / 九道机检**全部看不见**的静默改数。
//
//  ⚠️ `LedgerKindEdit.plan` 原来长在 `AddTransactionFormView` 的一个私有计算属性里
//     （一条测试都钉不住）—— 这一批把它抽进了纯函数层，⛔ 别再把它搬回视图。
//  ⚠️ UserDefaults 一律**注入**，绝不碰 `.standard`（本仓三处碑文）。
//  ⚠️ 零 `import FoundationModels`。
//

import Testing
import Foundation
@testable import finance

// MARK: - 脚手架

private func makeDefaults(_ label: String = #function) -> UserDefaults {
    let suite = "LedgerKindOptionsTests.\(label).\(UUID().uuidString)"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    return UserDefaults(suiteName: suite)!
}

private func dropDefaults(_ defaults: UserDefaults) {
    // v7（T）：模块开关是 shim（`ModuleToggle.isOn` 不读 defaults），1.0 那几个键都不存在了。
    for name in defaults.dictionaryRepresentation().keys { defaults.removeObject(forKey: name) }
}


/// 四个 S1 模块，顺序与它们各自那一档在 `LedgerQueryKind.allCases` 里的声明序一致。
private let s1Modules: [ModuleKey] = [.expenseClaims, .iouLedger, .storedValue, .savingsGoal]
private let s1Kinds: [LedgerQueryKind] = [.reimbursable, .loan, .topUp, .savingsDeposit]

// MARK: - ① 档位 ↔ 模块的对应关系

struct LedgerKindModulePairingTests {

    @Test("每一档都答得出自己归哪个模块；普通不归任何模块")
    func pairing() {
        #expect(ModuleToggle.moduleKey(forKind: .reimbursable) == .expenseClaims)
        #expect(ModuleToggle.moduleKey(forKind: .loan) == .iouLedger)
        #expect(ModuleToggle.moduleKey(forKind: .topUp) == .storedValue)
        #expect(ModuleToggle.moduleKey(forKind: .savingsDeposit) == .savingsGoal)
        #expect(ModuleToggle.moduleKey(forKind: .plain) == nil)
    }

    /// ⭐ 加一档 `LedgerQueryKind` 而不回答「它归谁」时，穷举 `switch` 本身会编译期红；
    /// 这一条是它的运行期同伴 —— 有人图省事给新档回了 `nil`，那一档就会永远
    /// **不在名单里**（选择器少一格，而没有任何东西会告诉他）。
    @Test("除了普通，每一档都必须归属一个模块")
    func everyNonPlainKindHasAModule() {
        for kind in LedgerQueryKind.allCases where kind != .plain {
            if ModuleToggle.moduleKey(forKind: kind) == nil {
                Issue.record("档位 \(kind) 没有归属模块 —— 它永远进不了「种类」那一行的名单")
            }
        }
    }

    /// 两档共用一个模块 = 打开一个模块会同时冒出两个档位，而用户只打开了一件事。
    @Test("四个模块互不重复")
    func modulesAreDistinct() {
        let keys = s1Kinds.compactMap { ModuleToggle.moduleKey(forKind: $0) }
        #expect(keys.count == 4)
        #expect(Set(keys).count == 4)
    }
}

// MARK: - ③ 编辑一笔既有账：四道 .keep

/// ⭐ 判据本体 `LedgerKindEdit.plan`（纯函数层）。这四条各自对应一次**静默改数**：
/// 用户什么都没动、按一下保存，库里那一格就变了。
struct LedgerKindEditPlanTests {

    /// 名单的常用两档（模拟「只开了储值卡」）。
    private let storedValueOnly: [LedgerQueryKind] = [.plain, .topUp]

    /// ① 那一行根本没显示（四个模块全关）：⛔ 一个字节都不许写。
    @Test("① 那一行没显示：keep（⛔ 不许把一笔充值改成普通消费）")
    func hiddenRowKeeps() {
        let plan = LedgerKindEdit.plan(rowVisible: false,
                                       selected: .plain,
                                       selectable: [.plain],
                                       storedRaw: LedgerEntryKind.topUp.rawValue)
        guard case .keep = plan else {
            Issue.record("那一行没显示，档位那一格却被写了一次"); return
        }
    }

    /// ② 库里那个串这一版认不出来（来自更新版本的备份）且用户没动过。
    @Test("② 认不出来的档位串：keep（原样保住那个未来的档位）")
    func unknownStoredStringKeeps() {
        let plan = LedgerKindEdit.plan(rowVisible: true,
                                       selected: .plain,
                                       selectable: storedValueOnly,
                                       storedRaw: "cryptoStaking")
        guard case .keep = plan else {
            Issue.record("认不出来的档位串被静默抹掉了"); return
        }
    }

    /// ②的反面：认不出来、但用户**真的动过**那一行 ⇒ 照他选的写。
    /// ⛔ 别把 ② 写成「认不出来就永远不写」—— 那样这一笔的档位再也改不了。
    @Test("② 认不出来但用户动过：照他选的写")
    func unknownStoredStringYieldsToTheUser() {
        let plan = LedgerKindEdit.plan(rowVisible: true,
                                       selected: .topUp,
                                       selectable: storedValueOnly,
                                       storedRaw: "cryptoStaking")
        guard case .set(let raw) = plan, raw == LedgerEntryKind.topUp.rawValue else {
            Issue.record("用户明明改了档位，却没有写进去"); return
        }
    }

    /// ③ 串认得出、但那一档的模块已经关了（C4 过滤之后的新情形）。
    @Test("③ 当前档位不在名单里（模块已关）：keep")
    func kindOutsideTheListKeeps() {
        let plan = LedgerKindEdit.plan(rowVisible: true,
                                       selected: .reimbursable,
                                       selectable: [.plain, .savingsDeposit],
                                       storedRaw: LedgerEntryKind.reimbursable.rawValue)
        guard case .keep = plan else {
            Issue.record("报销模块关着，那笔垫付账的档位却被改写了"); return
        }
    }

    /// ④ 一档对两档：`loanRepay` 与 `loanOut` 在表单上是同一档，而写侧一律落 `loanOut`。
    /// ⭐ 没有这一道，编辑一笔「他还钱」的账、连碰都没碰这一行，
    ///   库里那一格就从 `loanRepay` 变成了 `loanOut`。
    @Test("④ 库里是 loanRepay、用户没动过：keep（⛔ 不许改写成 loanOut）")
    func loanRepayKeeps() {
        let plan = LedgerKindEdit.plan(rowVisible: true,
                                       selected: .loan,
                                       selectable: [.plain, .loan],
                                       storedRaw: LedgerEntryKind.loanRepay.rawValue)
        guard case .keep = plan else {
            Issue.record("loanRepay 被静默改写成了 loanOut"); return
        }
    }

    /// ④ 只挡「同一档、不同串」那一种。库里本来就是 `loanOut` 时照常写回去
    /// （值相同，`.set` 与 `.keep` 在库里等价 —— 这一条钉的是判据没有**过度**收紧）。
    @Test("④ 库里是 loanOut：照常写（判据没有过度收紧）")
    func loanOutStillWrites() {
        let plan = LedgerKindEdit.plan(rowVisible: true,
                                       selected: .loan,
                                       selectable: [.plain, .loan],
                                       storedRaw: LedgerEntryKind.loanOut.rawValue)
        guard case .set(let raw) = plan, raw == LedgerEntryKind.loanOut.rawValue else {
            Issue.record("库里是 loanOut，却没有照常写回去"); return
        }
    }

    /// 正路：名单里的档、用户选了它 ⇒ 写。
    @Test("正路：选了名单里的档就写进去")
    func normalWrite() {
        let plan = LedgerKindEdit.plan(rowVisible: true,
                                       selected: .topUp,
                                       selectable: storedValueOnly,
                                       storedRaw: nil)
        guard case .set(let raw) = plan, raw == LedgerEntryKind.topUp.rawValue else {
            Issue.record("选中的档位没有写进去"); return
        }
    }

    /// ④ 的边界：库里那一格是**退化的空串**（`fromStored` 把它读成「普通」）。
    /// ⛔ 它不能被 ④ 留住 —— `.plain` 的写侧是 nil，而「空串 ≠ nil」是一句
    /// 关于两种「没有档位」的写法的话，不是一次真的语义差别。
    @Test("④ 边界：库里是空串、选中普通 ⇒ 归一成 set(nil)，⛔ 不是 keep")
    func degenerateEmptyStringIsNormalized() {
        let plan = LedgerKindEdit.plan(rowVisible: true,
                                       selected: .plain,
                                       selectable: storedValueOnly,
                                       storedRaw: "")
        guard case .set(let raw) = plan, raw == nil else {
            Issue.record("库里那个退化的空串没有被归一成 nil"); return
        }
    }

    /// 正路的另一半：从「充值」改回「普通」= **清空那一格**，那是一个明确的动作。
    /// ⛔ 别让四道 `.keep` 把这一支也吃掉。
    @Test("正路：改回普通 ⇒ set(nil)，⛔ 不是 keep")
    func clearingIsAnExplicitAction() {
        let plan = LedgerKindEdit.plan(rowVisible: true,
                                       selected: .plain,
                                       selectable: storedValueOnly,
                                       storedRaw: LedgerEntryKind.topUp.rawValue)
        guard case .set(let raw) = plan, raw == nil else {
            Issue.record("用户把档位改回「普通」，那一格却没被清空"); return
        }
    }
}
