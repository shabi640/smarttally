//
//  DestinationMenuTests.swift
//  financeTests
//
//  记账表单那一行「**去向**」的全部判据（2026-09-01，方案三 P1）。
//
//  ## 这个文件盯的六件事（每一条都对应一次真的会出错的地方）
//
//  ① **菜单构造矩阵**（五个模块开关 × 有没有卡实例）：漏一个模块的表现是
//     「打开了一个功能，表单里什么都没变」——审计判过的那条「开了没反馈」死角。
//  ② **选择 → (档位, 卡名) 映射全表**：这两格是**存储契约**（rawValue 进数据库/导出/
//     AI 词表）。映射错一格 = 一笔账进错了口袋，而屏幕上看不出来。
//  ③ **重释（库 → 去向）全表**，重点是**兜底格**：认不出的档位串、模块已关、
//     孤儿充值、带卡名的借贷账 —— 四种都必须原样显示、保存不改写。
//  ④ **联合编辑计划四道 `.keep` 的升维**：每一道挡的都是一次**静默改数**
//     （用户什么都没动、按一下保存，库里那一格变了）。
//  ⑤ **方向语按去向换词**：换错了就是在一笔借入上写「退款」（审计判为
//     「全库最拧的术语跳」的那一处，B 档修了一半、P1 修完）。
//  ⑥ **`FormPrefill` 经新控件的等价性**：模块页那颗 ＋ 带进来的那几格，
//     必须与新控件重释出来的去向逐位相同 —— 否则「从储值卡页记一笔」会落进普通消费。
//
//  ⚠️ UserDefaults 一律**注入**（本仓三处碑文）；这一族的判据函数一格环境都不读，
//     所以绝大多数测试连 defaults 都不需要。
//  ⚠️ 零 `import FoundationModels`。
//  ⚠️ `#expect` 第二参是 `Comment?`、**只收单个字面量**（⛔ 不许拼接，本仓碑）——
//     要带上下文一律走 `Issue.record("…\(x)…")`。
//

import Testing
import Foundation
@testable import finance

// MARK: - 脚手架

private typealias Flags = DestinationMenu.ModuleFlags

/// 五个模块的一格。⚠️ 顺序 = 下面位掩码的位序，⛔ 改了要连着改断言里的名字。
private let allModuleNames = ["storedValue", "savingsGoal", "iouLedger",
                              "relationsLedger", "expenseClaims"]

private func flags(_ mask: Int) -> Flags {
    Flags(storedValue: mask & 1 != 0,
          savingsGoal: mask & 2 != 0,
          iouLedger: mask & 4 != 0,
          relationsLedger: mask & 8 != 0,
          expenseClaims: mask & 16 != 0)
}

private func onNames(_ mask: Int) -> String {
    allModuleNames.enumerated().filter { mask & (1 << $0.offset) != 0 }
        .map(\.element).joined(separator: "+")
}

/// `FieldEdit` 不是 `Equatable`（它是泛型 enum），测试里折成一个可比的串。
private func describe(_ edit: TransactionManager.FieldEdit<String?>) -> String {
    switch edit {
    case .keep:            return "keep"
    case .set(let value):  return value.map { "set(\($0))" } ?? "set(nil)"
    }
}

// MARK: - ① 菜单构造矩阵（32 格 × 有/无卡实例）

struct DestinationMenuMatrixTests {

    /// ⭐⭐ **三十二格全枚举**（五个模块各开各关）× 账本里有没有卡。逐格断言：
    /// 组只在自己那个模块开着时出现、组内容恰好是该有的那几件、
    /// 「这一行出不出现」与「组里有没有东西」是同一件事。
    /// ⛔ 别改成抽样几格 —— 这一行的缺陷形状恰恰是「某一个模块的那一组漏进/漏出」。
    @Test("三十二格：每一组只在自己那个模块开着时出现")
    func matrix() {
        for mask in 0..<32 {
            for cards in [[], ["健身卡"]] {
                let f = flags(mask)
                let model = DestinationMenu.build(cards: cards, modules: f,
                                                  current: .spend, flattensCards: false)
                let kinds = model.groups.map(\.kind)
                let wantsPocket = f.storedValue || f.savingsGoal
                let wantsPeople = f.iouLedger || f.relationsLedger
                var expected: [DestinationMenu.GroupKind] = []
                if wantsPocket { expected.append(.pocket) }
                if wantsPeople { expected.append(.people) }
                if f.expenseClaims { expected.append(.work) }
                if kinds != expected {
                    Issue.record("开着 \(onNames(mask)) / 卡 \(cards) 时组是 \(kinds)，应当是 \(expected)")
                }
                if model.rowVisible != !expected.isEmpty {
                    Issue.record("开着 \(onNames(mask)) 时门控 \(model.rowVisible) 与组数对不上")
                }
            }
        }
    }

    /// 组内容：口袋组 = 存钱罐（存钱开着）+ 每张卡一条 + 「新的卡…」（储值卡开着）。
    @Test("口袋组：存钱罐与卡实例各按自己那个模块出现")
    func pocketGroupContents() {
        // 只开存钱：一条叶子、零张卡。
        let savingsOnly = DestinationMenu.build(cards: ["健身卡"],
                                                modules: Flags(savingsGoal: true),
                                                current: .spend, flattensCards: false)
        #expect(savingsOnly.groups.count == 1)
        #expect(savingsOnly.groups.first?.leaves == [.savings])
        #expect(savingsOnly.groups.first?.cards.isEmpty == true,
                "存钱目标开着而储值卡关着，却摆出了卡")

        // 只开储值卡：零叶子、两条卡（健身卡 + 新的卡…）。
        let cardsOnly = DestinationMenu.build(cards: ["健身卡"],
                                              modules: Flags(storedValue: true),
                                              current: .spend, flattensCards: false)
        #expect(cardsOnly.groups.first?.leaves.isEmpty == true)
        #expect(cardsOnly.groups.first?.cards == [.init(name: "健身卡"), .init(name: nil)])
    }

    /// ⭐ **组内没实例就只剩「新的卡…」**（提案逐字）：空账本里那一组不是空的，
    /// 也不是不存在 —— 第一张卡永远要有地方被打出来。
    @Test("储值卡开着、账本里一张卡都没有 ⇒ 口袋组只剩「新的卡…」")
    func emptyLedgerStillOffersANewCard() {
        let model = DestinationMenu.build(cards: [], modules: Flags(storedValue: true),
                                          current: .spend, flattensCards: false)
        #expect(model.rowVisible)
        #expect(model.groups.first?.cards == [.init(name: nil)])
    }

    /// ⭐⭐ **五个模块全关 ⇒ 这一行整个不出现**（普通记账与今天逐像素相同）。
    /// ⚠️ 这一格同时是 `LedgerKindEdit.jointPlan` 第①道 `.keep` 的前提。
    @Test("五个模块全关：这一行不出现（⛔ 也不许剩一个只有「花掉」的选择器）")
    func allOffHidesTheRow() {
        let model = DestinationMenu.build(cards: ["健身卡"], modules: Flags(),
                                          current: .spend, flattensCards: false)
        #expect(model.groups.isEmpty)
        #expect(!model.rowVisible)
    }

    /// ⭐ **兜底格⛔ 不单独让这一行冒出来**：五个模块全关时用户没机会表态，
    /// 而库里那两格一个字节都不许被写（第①道 `.keep` 的射程）。
    @Test("全关 + 编辑一笔充值账：兜底格在、但这一行仍然不出现")
    func fallbackAloneNeverShowsTheRow() {
        let legacy = LedgerDestination.legacy(kindRaw: LedgerEntryKind.topUp.rawValue,
                                              accountName: "健身卡")
        let model = DestinationMenu.build(cards: [], modules: Flags(),
                                          current: legacy, flattensCards: false)
        #expect(model.fallback == legacy)
        #expect(!model.rowVisible)
    }

    /// ⭐ **AX 档：卡的两个动作拍平成兄弟项，一条二级菜单都不剩**
    /// （形态裁定见 `DestinationMenuContent`，照 `AASplitSheet.payerRow` 两套排布的先例）。
    @Test("辅助功能档：卡被拍平成叶子，二级菜单清零，信息一件不少")
    func accessibilityVariantFlattensCards() {
        let model = DestinationMenu.build(cards: ["健身卡"],
                                          modules: Flags(storedValue: true, savingsGoal: true),
                                          current: .spend, flattensCards: true)
        let pocket = model.groups.first
        #expect(pocket?.cards.isEmpty == true, "AX 档还留着二级菜单")
        #expect(pocket?.leaves == [.savings,
                                   .card(name: "健身卡", mode: .topUp),
                                   .card(name: "健身卡", mode: .spend),
                                   .newCard(mode: .topUp),
                                   .newCard(mode: .spend)])
        // 两套排布**摆得出的东西必须一样多**（AX 档不减信息，宪章⑩）。
        let normal = DestinationMenu.build(cards: ["健身卡"],
                                           modules: Flags(storedValue: true, savingsGoal: true),
                                           current: .spend, flattensCards: false)
        let normalCount = normal.groups.reduce(0) { $0 + $1.leaves.count + $1.cards.count * 2 }
        let axCount = model.groups.reduce(0) { $0 + $1.leaves.count }
        #expect(normalCount == axCount, "AX 档与默认档摆得出的去向数量不一样")
    }

    /// ⭐ 当前值那张卡不在名单里（首帧 @Query 还没到 / 拼写只差大小写）时补进来 ——
    /// 否则收起态会说不出自己是谁，而那正是币种那一格的历史相（`Picker` 找不到 tag 显示空白）。
    @Test("当前值那张卡不在名单里：接进口袋组，⛔ 不落兜底格")
    func currentCardIsAlwaysRepresentable() {
        let model = DestinationMenu.build(cards: [], modules: Flags(storedValue: true),
                                          current: .card(name: "私教卡", mode: .topUp),
                                          flattensCards: false)
        #expect(model.fallback == nil)
        #expect(model.groups.first?.cards.first == .init(name: "私教卡"))
        // 折叠键相同（差大小写/空白）就算同一张，⛔ 不重复摆一条。
        // ⭐ 2026-09-01 P1 审查修复：留下来的那个拼写换成**当前值那个**（理由见下一条）。
        let folded = DestinationMenu.build(cards: ["gym card"], modules: Flags(storedValue: true),
                                           current: .card(name: "Gym Card", mode: .spend),
                                           flattensCards: false)
        #expect(folded.groups.first?.cards == [.init(name: "Gym Card"), .init(name: nil)])
        #expect(folded.fallback == nil)
    }

    /// ⭐⭐ **菜单里那一格必须与当前值逐位相等**（2026-09-01 P1 审查修复，原来是红的）。
    ///
    /// 成员判定（`contains` / 兜底格豁免）与余额分桶都走**折叠键**，而 `Picker` 的
    /// 选中态走 `Hashable` **逐位相等** —— 同一折叠键下库里存着两种拼写
    /// （名单取首现的 `gym card`，编辑的这一行是 `GYM CARD`）时，tag 与 selection 不等 ⇒
    /// **整个菜单一格勾都没有**（违反本控件形态知识②），且收起态印一种拼写、
    /// 菜单里印另一种（宪章⑨同一数据两处必须同口径）。
    @Test("折叠键同、拼写异：菜单里那一格换成当前值的拼写（勾才画得出来）")
    func foldedCardTakesTheCurrentSpelling() {
        let current = LedgerDestination.card(name: "GYM CARD", mode: .spend)
        let model = DestinationMenu.build(cards: ["gym card", "私教卡"],
                                          modules: Flags(storedValue: true),
                                          current: current, flattensCards: false)
        // 位置不动（名单序是稳定序，⛔ 不许挪到末尾）。
        #expect(model.groups.first?.cards == [.init(name: "GYM CARD"),
                                              .init(name: "私教卡"),
                                              .init(name: nil)])
        #expect(model.fallback == nil)
        // AX 档（卡被拍平成兄弟项）：叶子里必须有一条与当前值**逐位相等**的 tag。
        let ax = DestinationMenu.build(cards: ["gym card", "私教卡"],
                                       modules: Flags(storedValue: true),
                                       current: current, flattensCards: true)
        #expect(ax.groups.first?.leaves.contains(current) == true)
        #expect(ax.fallback == nil)
    }
}

// MARK: - ② 选择 → 库里那两格（全表）

struct DestinationStorageMappingTests {

    /// ⭐⭐ **映射全表**。左边是用户在菜单里挑的那一条，右边是库里那两格。
    /// ⛔ 五个 rawValue 一个字都不许改（存储契约：数据库列 / 导出 JSON / CSV / AI 词表）。
    @Test("八种去向 → (档位, 卡名) 逐条")
    func mapping() {
        let topUp = LedgerEntryKind.topUp.rawValue
        let cases: [(LedgerDestination, String?, String?)] = [
            (.spend,                              nil, nil),
            (.relations,                          nil, nil),      // 人情落库与花掉逐位相同
            (.savings,                            LedgerEntryKind.savingsDeposit.rawValue, nil),
            (.lending,                            LedgerEntryKind.loanOut.rawValue, nil),
            (.claim,                              LedgerEntryKind.reimbursable.rawValue, nil),
            (.card(name: "健身卡", mode: .topUp), topUp, "健身卡"),
            (.card(name: "健身卡", mode: .spend), nil, "健身卡"),
            (.newCard(mode: .topUp),              topUp, "私教卡"),   // 名字由卡名行给
            (.newCard(mode: .spend),              nil, "私教卡"),
        ]
        for (destination, kind, account) in cases {
            let fields = destination.newRecordFields(typedAccountName: "私教卡")
            if fields.kindRaw != kind || fields.accountName != account {
                Issue.record("\(destination) 落库成了 \(String(describing: fields))，应当是 (\(String(describing: kind)), \(String(describing: account)))")
            }
        }
    }

    /// ⭐ 「用它付」落的是 **nil 档位 + 卡名** —— 这一格是提案里那句「隐性双轴」的本体：
    /// 同一个卡名格，档位选充值时是钱的**去处**、留普通时是钱的**来源**。
    /// 新控件把这条暗规则变成了两条明选项，⛔ 别把它写成一个新档位。
    @Test("用卡付 ⇒ 档位仍是 nil（⛔ 别为它发明第六个 rawValue）")
    func payingWithACardStaysPlain() {
        #expect(LedgerDestination.card(name: "健身卡", mode: .spend).storedKind == .plain)
        #expect(LedgerDestination.card(name: "健身卡", mode: .spend)
            .newRecordFields(typedAccountName: "").kindRaw == nil)
    }

    /// ⭐ 兜底格**原样落库**：草稿带来一个菜单里造不出来的组合（没有卡名的充值）时，
    /// ⛔ 不许在保存这一刻替用户把它抹平成普通消费 —— 那一笔会静默进本月合计。
    @Test("兜底格：新建那条路原样落库，⛔ 不抹平")
    func legacyIsWrittenBackVerbatim() {
        let orphan = LedgerDestination.legacy(kindRaw: LedgerEntryKind.topUp.rawValue,
                                              accountName: nil)
        let fields = orphan.newRecordFields(typedAccountName: "私教卡")
        #expect(fields.kindRaw == LedgerEntryKind.topUp.rawValue)
        #expect(fields.accountName == nil, "兜底格把卡名行里的字顺手写进去了")
    }

    /// 次数那一行的门控之一：这一笔属于卡族吗。
    /// ⚠️ 兜底格里的孤儿充值与带卡名的行**也算** —— 判据是「跟一张卡有关」，
    /// ⛔ 不是「菜单里选中了一张卡」（少了这一半，带着次数的旧账在编辑页上看不见那一格）。
    @Test("卡族判据：卡 / 新卡 / 孤儿充值 / 带卡名的兜底格都算")
    func cardFamily() {
        #expect(LedgerDestination.card(name: "健身卡", mode: .spend).isCardFamily)
        #expect(LedgerDestination.newCard(mode: .topUp).isCardFamily)
        #expect(LedgerDestination.legacy(kindRaw: LedgerEntryKind.topUp.rawValue,
                                         accountName: nil).isCardFamily)
        #expect(LedgerDestination.legacy(kindRaw: LedgerEntryKind.loanOut.rawValue,
                                         accountName: "健身卡").isCardFamily)
        #expect(!LedgerDestination.spend.isCardFamily)
        #expect(!LedgerDestination.savings.isCardFamily)
        #expect(!LedgerDestination.lending.isCardFamily)
        #expect(!LedgerDestination.relations.isCardFamily)
    }

    /// 商户那一格此刻装的是人名吗（行名改叫「对方」+ 人名胶囊的门控）。
    @Test("人名判据：只有欠账与人情两档")
    func namesAPerson() {
        #expect(LedgerDestination.lending.namesAPerson)
        #expect(LedgerDestination.relations.namesAPerson)
        #expect(!LedgerDestination.spend.namesAPerson)
        #expect(!LedgerDestination.card(name: "健身卡", mode: .spend).namesAPerson)
        #expect(!LedgerDestination.claim.namesAPerson)
    }
}

// MARK: - ③ 重释：库里那两格 → 去向（含四种兜底）

struct DestinationDeriveTests {

    private let all = Flags.all

    @Test("正路：五种组合各自落进菜单里那一格")
    func recognisedCombinations() {
        func derive(_ raw: String?, _ account: String?) -> LedgerDestination {
            DestinationMenu.derive(storedKindRaw: raw, accountName: account,
                                   isRelationsCategory: false, modules: all)
        }
        #expect(derive(nil, nil) == .spend)
        #expect(derive(nil, "健身卡") == .card(name: "健身卡", mode: .spend))
        #expect(derive(LedgerEntryKind.topUp.rawValue, "健身卡")
                == .card(name: "健身卡", mode: .topUp))
        #expect(derive(LedgerEntryKind.savingsDeposit.rawValue, nil) == .savings)
        #expect(derive(LedgerEntryKind.loanOut.rawValue, nil) == .lending)
        #expect(derive(LedgerEntryKind.loanRepay.rawValue, nil) == .lending)
        #expect(derive(LedgerEntryKind.reimbursable.rawValue, nil) == .claim)
    }

    /// ⭐ 人情：判据是**分类名**（种子分类），⛔ 不是库里那两格 ——
    /// 它落库与「花掉」逐位相同，只有屏幕上那一行知道用户选的是它。
    @Test("人情：分类是种子且模块开着才认；模块关着落回花掉")
    func relationsComesFromTheCategory() {
        #expect(DestinationMenu.derive(storedKindRaw: nil, accountName: nil,
                                       isRelationsCategory: true, modules: all) == .relations)
        #expect(DestinationMenu.derive(storedKindRaw: nil, accountName: nil,
                                       isRelationsCategory: true,
                                       modules: Flags()) == .spend)
    }

    /// ⭐⭐ **四种兜底**，逐条 —— 每一条都必须原样显示、保存不改写。
    @Test("兜底格四种来源：认不出的串 / 模块已关 / 孤儿充值 / 带卡名的借贷账")
    func fourFallbackShapes() {
        // ① 来自更新版本的备份。
        let future = DestinationMenu.derive(storedKindRaw: "cryptoStaking", accountName: nil,
                                            isRelationsCategory: false, modules: all)
        #expect(future == .legacy(kindRaw: "cryptoStaking", accountName: nil))
        // ② 档位认得出、模块已关（C4 那条过滤判据的表层升维）。
        let moduleOff = DestinationMenu.derive(storedKindRaw: LedgerEntryKind.reimbursable.rawValue,
                                               accountName: nil,
                                               isRelationsCategory: false, modules: Flags())
        #expect(moduleOff == .legacy(kindRaw: LedgerEntryKind.reimbursable.rawValue,
                                     accountName: nil))
        // ③ 孤儿充值（充值而没有卡名）——菜单里造不出来。
        let orphan = DestinationMenu.derive(storedKindRaw: LedgerEntryKind.topUp.rawValue,
                                            accountName: nil,
                                            isRelationsCategory: false, modules: all)
        #expect(orphan == .legacy(kindRaw: LedgerEntryKind.topUp.rawValue, accountName: nil))
        // ④ 带着卡名的借贷账（导入 / 批量编辑 / 更早的表单造得出来）。
        let both = DestinationMenu.derive(storedKindRaw: LedgerEntryKind.loanOut.rawValue,
                                          accountName: "健身卡",
                                          isRelationsCategory: false, modules: all)
        #expect(both == .legacy(kindRaw: LedgerEntryKind.loanOut.rawValue, accountName: "健身卡"))
    }

    /// 归一：库里那个**退化的空串**与首尾空白照 `LedgerEntryKind.normalized` 折。
    @Test("归一：空串档位读成花掉、卡名的首尾空白折掉")
    func normalisation() {
        #expect(DestinationMenu.derive(storedKindRaw: "", accountName: "  ",
                                       isRelationsCategory: false, modules: all) == .spend)
        #expect(DestinationMenu.derive(storedKindRaw: nil, accountName: " 健身卡 ",
                                       isRelationsCategory: false, modules: all)
                == .card(name: "健身卡", mode: .spend))
    }
}

// MARK: - ④ 联合编辑计划：四道 `.keep` 的升维

/// ⭐ 判据本体 `LedgerKindEdit.jointPlan`。这四条各自对应一次**静默改数**：
/// 用户什么都没动、按一下保存，库里那一格就变了。
/// ⚠️ 档位那一半的四道原版仍在 `LedgerKindOptionsTests`（那份判据没有被推翻）。
struct DestinationJointEditPlanTests {

    private func plan(_ destination: LedgerDestination,
                      typed: String = "",
                      storedRaw: String?,
                      rowVisible: Bool = true)
    -> (kind: String, account: String) {
        let result = LedgerKindEdit.jointPlan(rowVisible: rowVisible,
                                              destination: destination,
                                              typedAccountName: typed,
                                              storedKindRaw: storedRaw)
        return (describe(result.kind), describe(result.account))
    }

    /// ① 那一行根本没显示（五个模块全关）：⛔ 两格一个字节都不许写。
    @Test("① 那一行没显示：两格都 keep")
    func hiddenRowKeepsBoth() {
        let result = plan(.spend, storedRaw: LedgerEntryKind.topUp.rawValue, rowVisible: false)
        #expect(result.kind == "keep")
        #expect(result.account == "keep")
    }

    /// ② 认不出来的档位串（来自更新版本的备份）落在兜底格上：两格都 keep。
    @Test("② 认不出来的档位串：两格都 keep（原样保住那个未来的档位）")
    func unknownStoredStringKeepsBoth() {
        let result = plan(.legacy(kindRaw: "cryptoStaking", accountName: nil),
                          storedRaw: "cryptoStaking")
        #expect(result.kind == "keep")
        #expect(result.account == "keep")
    }

    /// ②的反面：用户**真的从兜底格选走了** ⇒ 照他选的写。
    /// ⛔ 别把 ② 写成「认不出来就永远不写」—— 那样这一笔的去向再也改不了。
    @Test("② 用户从兜底格选走：照他选的写")
    func unknownStoredStringYieldsToTheUser() {
        let result = plan(.card(name: "健身卡", mode: .topUp), storedRaw: "cryptoStaking")
        #expect(result.kind == "set(topUp)")
        #expect(result.account == "set(健身卡)")
    }

    /// ③ 档位认得出、模块已关（C4 那条的升维）：两格都 keep。
    @Test("③ 模块已关的那一档：两格都 keep")
    func moduleOffKeepsBoth() {
        let result = plan(.legacy(kindRaw: LedgerEntryKind.reimbursable.rawValue,
                                  accountName: nil),
                          storedRaw: LedgerEntryKind.reimbursable.rawValue)
        #expect(result.kind == "keep")
        #expect(result.account == "keep")
    }

    /// ③ 的**卡名侧**（P1 新长出来的那一半）：带着卡名的借贷账落在兜底格上，
    /// ⭐ 于是卡名**不会被顺手清掉**。
    /// 没有这一道，编辑一笔「借给张三 + 卡名健身卡」的账、连碰都没碰这一行，
    /// 那张卡的余额就变了 —— 而屏幕上没有任何东西解释它。
    @Test("③ 带卡名的借贷账：卡名 keep（⛔ 不许顺手清掉）")
    func loanWithCardNameKeepsTheCardName() {
        let destination = DestinationMenu.derive(storedKindRaw: LedgerEntryKind.loanOut.rawValue,
                                                 accountName: "健身卡",
                                                 isRelationsCategory: false,
                                                 modules: .all)
        let result = plan(destination, storedRaw: LedgerEntryKind.loanOut.rawValue)
        #expect(result.kind == "keep")
        #expect(result.account == "keep")
    }

    /// ④ 一档对两档：`loanRepay` 与 `loanOut` 在这一行上是同一格，写侧一律落 `loanOut`。
    /// ⭐ 没有这一道，编辑一笔「他还钱」的账、连碰都没碰这一行，
    ///   库里那一格就从 `loanRepay` 变成了 `loanOut`。
    @Test("④ 库里是 loanRepay、用户没动过：档位 keep（⛔ 不许改写成 loanOut）")
    func loanRepayKeeps() {
        let result = plan(.lending, storedRaw: LedgerEntryKind.loanRepay.rawValue)
        #expect(result.kind == "keep")
        // ⚠️ 卡名那格照常写 nil：带着卡名的借贷账落在兜底格上（上一条），
        //    所以这里的库里那一格本来就是 nil —— 这不是一次改写。
        #expect(result.account == "set(nil)")
    }

    /// ④ 只挡「同一档、不同串」那一种。库里本来就是 `loanOut` 时照常写回去。
    @Test("④ 库里是 loanOut：照常写（判据没有过度收紧）")
    func loanOutStillWrites() {
        let result = plan(.lending, storedRaw: LedgerEntryKind.loanOut.rawValue)
        #expect(result.kind == "set(loanOut)")
    }

    /// 正路：挑一张卡 ⇒ **两格一起写**。
    @Test("正路：挑一张卡 ⇒ 档位与卡名原子同走")
    func normalWriteIsAtomic() {
        let result = plan(.card(name: "健身卡", mode: .topUp), storedRaw: nil)
        #expect(result.kind == "set(topUp)")
        #expect(result.account == "set(健身卡)")
    }

    /// 正路的另一半：从一张卡改回「花掉」= **两格一起清空**，那是一个明确的动作。
    /// ⛔ 别让四道 `.keep` 把这一支吃掉 —— 卡名留着的话，这笔账会继续算进那张卡的余额，
    /// 而屏幕上说它是一笔普通消费（那正是联合计划要挡的那种组合）。
    @Test("正路：改回花掉 ⇒ 两格都清空")
    func switchingBackToSpendClearsBoth() {
        let result = plan(.spend, storedRaw: LedgerEntryKind.topUp.rawValue)
        #expect(result.kind == "set(nil)")
        #expect(result.account == "set(nil)")
    }

    /// 「新的卡…」：名字由卡名那一行给。
    @Test("新的卡…：卡名取输入行里的字")
    func newCardTakesTheTypedName() {
        let result = plan(.newCard(mode: .topUp), typed: "私教卡", storedRaw: nil)
        #expect(result.kind == "set(topUp)")
        #expect(result.account == "set(私教卡)")
    }

    /// 边界：库里那一格是**退化的空串**（读成「花掉」）⇒ 归一成 `set(nil)`，⛔ 不是 keep。
    @Test("边界：库里是空串 ⇒ set(nil)")
    func degenerateEmptyStringIsNormalized() {
        let result = plan(.spend, storedRaw: "")
        #expect(result.kind == "set(nil)")
    }

    /// ⭐⭐ ②的**另一半腿**（2026-09-01 P1 审查修复，这三条原来全是红的）：
    /// 从兜底格选走到任何一个「档位 = 普通」的去向（花掉 / 用某张卡付 / 人情）时，
    /// `plan` 的②靠**值比较**（`selected == .plain`）代理「用户没动过」——
    /// 那份判据是旧「种类」选择器的形态知识，在去向这一行上**不成立**
    /// （认不出的串在这里显示成兜底格，选中值落在 `.plain` 族本身就是触碰证据）。
    /// 原来的后果是**撕裂写入**：档位 `.keep`（用户的编辑被丢掉、重开表单又是兜底格）
    /// 而卡名照写 —— 正是 `jointPlan` 碑文自己声称「菜单里根本选不出来」的那种组合。
    /// ⛔ 别把这三条改成「两格一起 keep」：那与上面那条「用户从兜底格选走：照他选的写」
    /// 以及 `plan` 头上「⛔ 别把②写成认不出来就永远不写」两条在案裁定直接冲突。
    @Test("② 从兜底格选走「花掉」：两格一起清空（⛔ 不许只写卡名）")
    func unknownStoredStringYieldsToSpend() {
        let result = plan(.spend, storedRaw: "cryptoStaking")
        #expect(result.kind == "set(nil)")
        #expect(result.account == "set(nil)")
    }

    @Test("② 从兜底格选走「用某张卡付」：档位清空 + 卡名写上（两格原子同走）")
    func unknownStoredStringYieldsToCardSpend() {
        let result = plan(.card(name: "健身卡", mode: .spend), storedRaw: "cryptoStaking")
        #expect(result.kind == "set(nil)")
        #expect(result.account == "set(健身卡)")
    }

    @Test("② 从兜底格选走「人情」：两格一起清空（人情落库与花掉逐位相同）")
    func unknownStoredStringYieldsToRelations() {
        let result = plan(.relations, storedRaw: "cryptoStaking")
        #expect(result.kind == "set(nil)")
        #expect(result.account == "set(nil)")
    }
}

// MARK: - ⑤ 方向语（退款开关那句话）

struct DestinationDirectionWordTests {

    private func word(_ destination: LedgerDestination,
                      relations: Bool = false,
                      lang: String = "zh-Hans") -> String {
        DestinationLabel.refundToggle(destination, isRelationsCategory: relations, lang: lang)
    }

    /// ⭐⭐ **逐档全表**（提案 §三 + 2026-09-01 拍板）。
    @Test("五种去向各自的方向语")
    func perDestination() {
        #expect(word(.spend) == "退回来的")
        #expect(word(.savings) == "取出来")
        #expect(word(.lending) == "钱到我这了")
        #expect(word(.relations) == "收到的")
        #expect(word(.claim) == "退回来的")
        // ⭐ 卡：单笔方向说「退回来的」（卡内消费的退款语义如常，裁定写在
        //    `DestinationLabel.refundToggle` 上）。
        #expect(word(.card(name: "健身卡", mode: .spend)) == "退回来的")
        #expect(word(.card(name: "健身卡", mode: .topUp)) == "退回来的")
        #expect(word(.newCard(mode: .topUp)) == "退回来的")
    }

    /// ⭐⭐ **借入自此有名分**：这句话诚实覆盖「他还我」与「我借入」两种叙事，
    /// 因为存储模型本来就不区分（写侧一律 `loanOut`、方向只有符号）。
    /// 「还款 = 把退款开关打开」这条术语跳整条消失。
    @Test("借入/回款共用一句「钱到我这了」——⛔ 不再说「退款」")
    func borrowingFinallyHasAName() {
        #expect(word(.lending) != "退款")
        #expect(DestinationLabel.refundToggle(.lending, isRelationsCategory: false, lang: "en")
                == "The money came to me")
    }

    /// ⭐⭐ **判据是这一笔的档位本身，⛔ 不是「它在不在菜单里」**：
    /// 编辑一笔已经是 `loanOut` 的账时，就算五个模块全关、那一行根本不渲染，
    /// 这颗开关说「钱到我这了」仍然是实话（B 档那块碑的逐字继承）。
    @Test("模块全关的兜底格照样答得出方向语")
    func fallbackStillAnswers() {
        let legacy = DestinationMenu.derive(storedKindRaw: LedgerEntryKind.loanRepay.rawValue,
                                            accountName: nil,
                                            isRelationsCategory: false,
                                            modules: Flags())
        #expect(word(legacy) == "钱到我这了")
        let savings = DestinationMenu.derive(storedKindRaw: LedgerEntryKind.savingsDeposit.rawValue,
                                             accountName: nil,
                                             isRelationsCategory: false,
                                             modules: Flags())
        #expect(word(savings) == "取出来")
    }

    /// ⭐ 人情有**两条路**通到同一句话：选了「人情」那一格 / 分类挑了一颗人情种子。
    /// 后者是 B 档那条判据的原样继承（模块关掉只收走界面，那几个分类照常在库里）。
    @Test("人情两条路同一句话（分类那条判据原样继承）")
    func relationsHasTwoRoutes() {
        #expect(word(.relations) == "收到的")
        #expect(word(.spend, relations: true) == "收到的")
        #expect(word(.spend, relations: false) == "退回来的")
    }

    /// 认不出来的未来档位串：落回「退款」（今天也是这样，⛔ 别让它变成一句猜测）。
    @Test("认不出来的档位串：方向语落回「退款」")
    func unknownKindFallsBack() {
        #expect(word(.legacy(kindRaw: "cryptoStaking", accountName: nil)) == "退回来的")
    }

    /// 六种语言下每一句都出得来（⛔ 空串会在界面上变成一块无声的空白）。
    @Test("六种语言下五句方向语都出得来")
    func rendersInEveryLanguage() {
        for lang in AppLanguage.all {
            for destination in [LedgerDestination.spend, .savings, .lending, .relations, .claim] {
                if word(destination, lang: lang).isEmpty {
                    Issue.record("\(destination) 在 \(lang) 下没有方向语")
                }
            }
        }
    }
}

// MARK: - ⑥ 上屏的词（收起态 / 详情页 / 确认卡共用一份）

struct DestinationLabelTests {

    /// ⭐⭐ **「存入」与「充值」从这三个表面上消失**（提案要治的病根本身）。
    /// ⛔ 这一条红了不许改断言 —— 该改的是把那两个词又端上来的那处代码。
    @Test("去向短语里⛔ 不再出现「充值 / 存入 / 借还款 / 垫付 / 普通」")
    func theOldFiveWordsAreGone() {
        let banned = LedgerQueryKind.allCases.map { LedgerKindLabel.text($0, lang: "zh-Hans") }
        let phrases = [LedgerDestination.spend, .savings, .lending, .relations, .claim,
                       .card(name: "健身卡", mode: .topUp),
                       .card(name: "健身卡", mode: .spend),
                       .newCard(mode: .topUp), .newCard(mode: .spend),
                       .legacy(kindRaw: LedgerEntryKind.topUp.rawValue, accountName: nil),
                       .legacy(kindRaw: LedgerEntryKind.savingsDeposit.rawValue, accountName: nil)]
            .map { DestinationLabel.text($0, lang: "zh-Hans") }
        for phrase in phrases where banned.contains(phrase) {
            Issue.record("去向短语「\(phrase)」还是那五个旧档位词之一")
        }
    }

    /// 详情页 / 确认卡那条只读重释（**一格模块开关都不读**）。
    @Test("配动词确认/回执/操作流水的去向值与详情页短语一致，六语不退回旧档名",
          arguments: ["zh-Hans", "en", "de", "fr", "es", "pt"])
    func configEntryKindUsesDestinationPhrase(_ lang: String) {
        let raws: [String?] = [nil, LedgerEntryKind.topUp.rawValue, LedgerEntryKind.savingsDeposit.rawValue,
                               LedgerEntryKind.loanOut.rawValue, LedgerEntryKind.loanRepay.rawValue,
                               LedgerEntryKind.reimbursable.rawValue, "futureDestination"]
        for raw in raws {
            #expect(ConfigValue.entryKind(raw).text(lang)
                    == DestinationLabel.phrase(kindRaw: raw, accountName: nil, lang: lang))
        }
        #expect(ConfigValue.entryKind(nil).text(lang) == DestinationLabel.text(.spend, lang: lang))
        #expect(ConfigValue.entryKind("futureDestination").text(lang) == "futureDestination")
    }

    @Test("库里那两格 → 去向短语（详情页 / 确认卡）")
    func phraseFromStoredFields() {
        func phrase(_ raw: String?, _ account: String?) -> String {
            DestinationLabel.phrase(kindRaw: raw, accountName: account, lang: "zh-Hans")
        }
        #expect(phrase(nil, nil) == "花掉")
        #expect(phrase(nil, "健身卡") == "用健身卡付")
        #expect(phrase(LedgerEntryKind.topUp.rawValue, "健身卡") == "充进健身卡")
        #expect(phrase(LedgerEntryKind.topUp.rawValue, nil) == "充进卡里")
        #expect(phrase(LedgerEntryKind.savingsDeposit.rawValue, nil) == "存钱罐")
        #expect(phrase(LedgerEntryKind.loanOut.rawValue, nil) == "欠账")
        #expect(phrase(LedgerEntryKind.loanRepay.rawValue, nil) == "欠账")
        #expect(phrase(LedgerEntryKind.reimbursable.rawValue, nil) == "等报销")
        // 认不出来的**未来档位串**原样印 —— 印一句「花掉」是假话，
        // 整行不印是把一个真实存在的值藏起来（与详情页那条既有裁定逐字同一条）。
        #expect(phrase("cryptoStaking", nil) == "cryptoStaking")
        #expect(phrase("cryptoStaking", "健身卡") == "cryptoStaking · 健身卡")
    }

    /// ⭐ **同一数据两处显示必须同口径**（宪章⑨）：表单收起态那句与详情页那句
    /// 是同一个函数的两个入口 —— ⛔ 别让它们分叉。
    @Test("收起态与详情页两处逐字相同")
    func rowAndDetailAgree() {
        for lang in AppLanguage.all {
            let destination = LedgerDestination.card(name: "健身卡", mode: .topUp)
            let row = DestinationLabel.text(destination, lang: lang)
            let detail = DestinationLabel.phrase(kindRaw: LedgerEntryKind.topUp.rawValue,
                                                 accountName: "健身卡", lang: lang)
            if row != detail {
                Issue.record("\(lang) 下收起态是「\(row)」、详情页是「\(detail)」")
            }
        }
    }

    /// 六种语言下每一格词都出得来，且**同一组里互不同名**
    /// （菜单里出现两行一样的字 = 用户没法分辨自己选的是哪一个）。
    @Test("六种语言：去向短语都出得来且互不同名")
    func labelsRenderEverywhere() {
        let leaves: [LedgerDestination] = [.spend, .savings, .lending, .relations, .claim,
                                           .newCard(mode: .topUp), .newCard(mode: .spend)]
        for lang in AppLanguage.all {
            var seen = Set<String>()
            for leaf in leaves {
                let text = DestinationLabel.text(leaf, lang: lang)
                if text.isEmpty { Issue.record("\(leaf) 在 \(lang) 下没有名字") }
                if !seen.insert(text).inserted {
                    Issue.record("\(lang) 下「\(text)」被两个去向共用 —— 菜单里会出现两行一样的字")
                }
            }
            // 组头三件同理。⚠️ 它们**不上屏**（系统菜单不渲染 `.displayInline` 的标题，
            // 实测记在 `DestinationMenuContent` 上）—— 这一条钉的是它们仍然是
            // 一份合法的结构名/语音名：空串或重名都会让语音通道读出两段一样的东西。
            var groups = Set<String>()
            for kind in DestinationMenu.GroupKind.allCases {
                let title = DestinationLabel.groupTitle(kind, lang: lang)
                if title.isEmpty { Issue.record("\(kind) 在 \(lang) 下没有组头") }
                if !groups.insert(title).inserted {
                    Issue.record("\(lang) 下组头「\(title)」重名")
                }
            }
        }
    }

    /// 商户那一行的名字按去向换（人名进商户格那条既有例外的可见化）。
    @Test("商户行：欠账/人情时叫「对方」")
    func merchantTitleFollowsTheDestination() {
        #expect(DestinationLabel.merchantTitle(.spend, lang: "zh-Hans") == "商户")
        #expect(DestinationLabel.merchantTitle(.lending, lang: "zh-Hans") == "对方")
        #expect(DestinationLabel.merchantTitle(.relations, lang: "zh-Hans") == "对方")
    }

    /// ⭐⭐ **「存入 = 存钱」同词塌陷**（sanity 审计 consistency 那条）—— 三段历史：
    ///
    /// ① **病**：两个词在法语/葡语里塌成同一个（`Épargne` / `Poupança`），于是**记账表单上**
    ///    会同时出现两个一模一样的词：「种类 · Épargne」与分类胶囊「Épargne」；
    ///    西语只差一个字母（`Ahorro` vs `Ahorros`），是同一个缺陷的轻症。
    /// ② **P1 修了表面**：表单那一行不再印档位名，去向那一格是一个**新 key**（「存钱罐」，
    ///    fr `Tirelire` / pt `Mealheiro` —— ⛔ **刻意不用**塌陷的那两个词，落回去这一条当场红）。
    ///    ⚠️ **2026-09-01 P2 W2 销账**：周期账那一行也换成了去向（`RecurringDestinationTests`）。
    /// ③ ⭐⭐ **2026-09-01 P3 文案批修了词本身**（提案 §七④ 那条公共项的最后一段）：
    ///    `LedgerKindLabel` 那五个词今天仍活在**两个**表面上（AI 批量编辑的筛选句、
    ///    助手的动作流水 —— 那两处的裁定是「一个字不改」，碑在 `LedgerKindBridge`；
    ///    2026-10-19 注：2026-09-02 `397036ae` 起还有第三处 —— 配动词确认卡上周期账模板「去向」那一行，
    ///    清单以 `LedgerKindBridge` 的碑为准；本条判据「与分类『存钱』不同词」对三处一样成立），
    ///    所以塌陷不会因为 P1/P2 自动消失，只能改译文：
    ///    **fr `Épargne` → `Dépôt`、pt `Poupança` → `Depósito`、es `Ahorro` → `Depósito`**
    ///    （de `Einlage` 本来就是干净的）。⇒ 这一条的判据从此**升了一档**：
    ///    ⛔ 不再假设「塌陷是真的」，而是**四种语言、两个词**都必须与分类「存钱」不同词。
    ///    ⚠️ 判据是**逐字不相等**，⛔ 不是「读着不像」：这句教学（「分类『存钱』只是个桶，
    ///    进度认的是『去向』」）在两个词同形的语言里根本读不通。
    @Test("四语：去向那一格与档位「存入」都与分类「存钱」⛔ 不同词")
    func savingsWordCollapseIsResolvedInEveryLanguage() {
        for lang in ["fr", "de", "es", "pt"] {
            let seedCategory = L("存钱", "Savings", lang)
            // ① 表单那一格（P1 的修法）。
            let destinationWord = DestinationLabel.text(.savings, lang: lang)
            if destinationWord == seedCategory {
                Issue.record("\(lang) 下「存钱罐」与分类「存钱」塌成同一个词了：\(destinationWord)")
            }
            // ② 仍在两个表面上的那个档位名（P3 的修法 —— 改的是译文本身）。
            let kindWord = LedgerKindLabel.text(.savingsDeposit, lang: lang)
            if kindWord == seedCategory {
                Issue.record("\(lang) 下「存入」与分类「存钱」又塌成同一个词了：\(kindWord)")
            }
        }
    }
}

// MARK: - ⑦ FormPrefill 经新控件的等价性

/// ⭐⭐ 模块页那颗 ＋（C3）带进表单的那几格，必须与新控件重释出来的去向**逐位等价**。
/// 断掉的表现是「从储值卡页点 ＋ 记一笔，落进了普通消费」—— 那一笔从卡余额里消失，
/// 而屏幕上没有任何东西解释它。
struct FormPrefillEquivalenceTests {

    /// ⭐ 预填进来的那一格**在菜单里摆得出来**（否则它会落进兜底格，
    /// 而兜底格保存时是 `.keep` —— 编辑一笔既有账时就成了「改了没保存」）。
    /// ⚠️ 唯一的例外是储值卡页级那颗 ＋（孤儿充值形状），它在**新建**那条路上
    /// 原样落库、⛔ 不受 `.keep` 影响。
    @Test("预填那一格在自己模块开着时摆得出来")
    func prefillsAreRepresentable() {
        let model = DestinationMenu.build(cards: ["健身卡"], modules: .all,
                                          current: .spend, flattensCards: false)
        for destination in [LedgerDestination.claim, .lending,
                            .card(name: "健身卡", mode: .topUp)] {
            if !DestinationMenu.contains(destination, in: model.groups) {
                Issue.record("\(destination) 在菜单里摆不出来 —— 模块页那颗 ＋ 会落进兜底格")
            }
        }
    }
}

// MARK: - ⑧ 人名胶囊的取数

struct DestinationPeopleTests {

}
