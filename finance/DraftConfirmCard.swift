//
//  DraftConfirmCard.swift
//  finance
//
//  快捷指令里那张「对不对？」确认卡片。
//
//  它取代的是一段纯文字 dialog（旧代码在 SmartLedgerImageIntent 里，只能「是 / 否」）。
//  区别只有一个但很关键：**认错了可以就地点一下改掉**，不用取消重来、也不用先存后改。
//
//  三个设计约束，改这个文件之前先读：
//
//  ① 卡片里不能打字。全 SDK 只有 Button(intent:) / Toggle(isOn:intent:) /
//     accessibilityAction(intent:) 能把用户的操作回传给 intent
//     （已对 _AppIntents_SwiftUI.swiftinterface 穷举核实：:141 / :80 / :94）。
//     不存在 TextField(_:intent:)。所以「编辑」在这里一律表现为「从候选里挑」，
//     候选由 `DraftAudit` 从 OCR 原文捞出来。真要打字就走底部的「在 App 里改」。
//
//  ② 这个视图必须是**纯值渲染**。系统会反复重新渲染它（每次按钮之后、切深色模式时），
//     而且渲染不保证发生在建视图的那个上下文里。所以它只吃一个 `DraftCardSnapshot`
//     值类型，**不在 body 里读 DraftEditStore.shared**。
//
//  ③ 一次只展开一条候选条。卡片高度有限（WWDC25 的建议上限约 340pt），
//     而且「满屏都是候选」会让人退化成无脑点确认 —— 那就白做了。
//

import SwiftUI

// v7（P0-A）：本文件在删除清单里，但它是极速记账「对不对？」确认卡（`DraftEditIntents` 的 snippet），
// 删了这条保留链路就没有确认卡了 —— 留下，`DS.*` 改读 `SnippetStyle.*`（最小样式 shim，见 SnippetStyle.swift）。
import AppIntents

// MARK: - 快照

/// 卡片渲染所需的全部数据。由 `ConfirmDraftSnippetIntent.perform()` 从
/// `DraftEditStore` 里拍一张快照，之后视图只认这个值。
struct DraftCardSnapshot: Sendable {
    let token: String

    let amountText: String
    let currency: String
    let merchant: String
    let category: String
    let dateText: String

    let tier: DraftAudit.Tier
    let focus: DraftField?
    let flagged: Set<DraftField>
    let edited: Set<DraftField>
    /// 已本地化好的可疑原因：展开的那一格铺出来；每个疑点格的 VoiceOver value 也念它。
    let reasons: [DraftField: String]
    let candidates: [DraftField: [DraftCandidate]]

    /// 用户改过分类时才显示「记住该商户的分类」开关。
    let showRememberToggle: Bool
    let rememberCategory: Bool
    /// AI 整条失败时的说明；nil 表示 AI 正常。
    let failureText: String?

    func value(for field: DraftField) -> String {
        switch field {
        case .amount:   return amountText
        case .currency: return currency
        case .merchant: return merchant
        // ⚠️ 这里**刻意没有**改去调 `CategoryChip.displayName`（哨兵显示写法的正主）：
        //    那是个 `View` 类型的静态方法，而 `View` 协议带 `@MainActor` ——
        //    本机实测（`-strict-concurrency=complete`）从这个**非隔离的 Sendable 快照**里调它
        //    会报「call to main actor-isolated static method in a synchronous nonisolated context」。
        //    这份快照的全部意义就是能安全地跨进程被渲染，不该为了少写一行判断给它挂上主线程依赖。
        //    ⚠️ 但**英文串必须逐字等于**组件那边（`CategoryChip.displayName`）：
        //    这里原来写的是英式 `Uncategorised`、组件那边是 `Uncategorized`，
        //    于是同一笔账在确认卡片上和在账单行里是两个词（轮 5「一个功能一个名字」）。
        //    取 `Uncategorized` 那一侧 —— 全仓另外 5 个消费点都是它，而且它逐字等于
        //    数据库里那个哨兵值本身。⛔ 少写一行判断的代价是主线程依赖，那笔账另算（见上）。
        case .category: return category == "Uncategorized" ? L("未分类", "Uncategorized") : category
        case .date:     return dateText
        }
    }

    /// 金额的**本地化**写法（`£42.28` / `42,28 €` / `¥4228`）。
    ///
    /// ⚠️ 卡片原来是手拼的「`GBP` + 空格 + `42.28`」两个 Text —— 那个写法对
    /// 任何一个非英国用户都是错的：德国人写 `42,28 €`（符号在后、逗号做小数点），
    /// 日元根本没有小数位。金额格式化在本仓一律走 `MoneyFormatter`（同
    /// `StatBlock.formatted`、保存后的 `SaveInsight`；这一格 2026-10-18 U84 才从
    /// 裸 `.formatted(.currency)` 迁过来 —— 负数 / ≥1000 的读者在 `MoneyFormatterOutletTests`）。
    ///
    /// ⚠️ 刻意是**计算属性**、从既有的 `amountText` 反解，而不是给快照加一个存储属性：
    /// 这个 struct 的逐成员 init 在 `DraftEditIntents.swift` 被调用（那是卡片与 intent
    /// 之间的契约），加字段就要改那边。`amountText` 是 `DraftAudit.formatAmount` 产出的
    /// `"%.2f"`，`Double(_:)` 一定解得回来；万一解不回来就原样显示那串数字
    /// （宁可少一个符号，也不许在金额这一格上显示 `—`）。
    /// money-blur: 豁免（**确认面**）。这张卡问的是「这一笔读对了吗」，
    /// 而它此刻**还没进账本** —— 糊掉那个数就等于要用户闭着眼睛按确认。
    /// ⭐ 判据（全仓统一）：模糊糊的是「**这本账里的钱**」，
    /// 不糊「你此刻正在输入或正在核对的那个数」。同族豁免：AA 计算器、
    /// 表单金额框、`TransactionSnippetViews` 的结果卡、AI 的记一笔/删一笔确认卡。
    var localizedAmount: String {
        guard let value = Double(amountText) else { return amountText }
        return MoneyFormatter.string(value, code: currency)
    }
}

// MARK: - 卡片

struct DraftConfirmCard: View {
    let snapshot: DraftCardSnapshot

    /// 位移动画的总开关（宪章⑧）。橙点那记 `.wiggle` 是**位移**，打开时不播。
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 只为让橙点那记提醒动效有个「从无到有」的跃迁 —— `.symbolEffect` 要的是**值变化**，
    /// 而卡片出现时疑点已经是最终状态了（同 `SettingsView.ExportedSheet.appeared` 的姿势）。
    @State private var appeared = false

    var body: some View {
        // ⚠️ 这句刻意放在 body 里，不是放在 perform 里。
        //
        // 之前的面包屑 ④c 打在 `return .result(view: DraftConfirmCard(...))` 之前，
        // 它只证明**结构体被初始化了** —— struct 的 memberwise init 跑一下什么都不说明。
        // 「SwiftUI 到底有没有求值过这个 body」是完全不同的一件事，而两者的现象
        // （屏幕上一片空白）一模一样、含义相反：
        //   · body 跑了 → 画出来了但看不见（配色/尺寸/归档），是我能修的；
        //   · body 没跑 → 宿主压根没跟 SwiftUI 要这张图，App 侧改一万行也没用。
        // 分不清这两者，后面每一步都是瞎猜。
        let _ = LedgerDiagnostics.step("④d 卡片 body 被求值了")

        VStack(alignment: .leading, spacing: SnippetStyle.Spacing.md) {
            // ⚠️ 裸 `.orange` 收编进 `DS.Palette.caution`：系统橙浅色档压白底只有 **2.31:1**
            //    （iOS 26 的 #FF8D28，本仓 2026-08-11 实测），而这是「建议看一眼」的
            //    唯一视觉标记。token 那支在这张卡的底（`DS.Surface.card`）上：
            //    浅 #A6540B **5.39:1** / 暗 #FF9F0A **8.00:1**（2026-08-20 暗卡换
            //    `#211F1C` 后 8-bit 重算；旧数 8.28 是压旧暗页 `#1C1C1E` 算的）。
            //    ⛔ 别改成红：疑点**不是错误**（同 `DraftFieldRow.flagged` 的注释）。
            // ⭐ 2026-09-23 小字收口批：Tier 2 那条「识别可能不准，建议核对一下」横幅删了（规格 R5）——
            //    它说的事卡上已经说了两遍：可疑的那几格各亮一颗橙点、「在 App 里改」加粗。
            //    每一格为什么可疑，VoiceOver 在那一格按钮的 value 里念：`row(_:)` 的每一行、`amountHeader`
            //    的金额与币种两颗，都挂着 `.accessibilityValue(snapshot.reasons[…] ?? "")`（没疑点的格子是空串，不念）。
            //    ⚠️ 这几处 2026-09-28 才补上：横幅删掉之后到那天为止，橙点是 VoiceOver 读不到的无名圆点，
            //    这里原来写的「在那一格自己的标签里念（`spokenLabel`）」—— 那个符号在这张卡上并不存在。
            //    只剩 AI 整条失败这一句：它是警示，不是注脚。
            if let failure = snapshot.failureText {
                banner(icon: "exclamationmark.triangle.fill", tint: SnippetStyle.Palette.caution, text: failure)
            }

            amountHeader

            VStack(spacing: SnippetStyle.Spacing.sm) {
                row(.merchant)
                row(.category)
                row(.date)
            }

            // 没有候选、也没有疑点原因的格子点开什么都不铺（`canExpand`）。没有候选时原来那句
            // 「没有可选的候选，点下面『在 App 里改』」2026-09-24 删了；疑点原因那句留着
            // （限制事实，表单那边同一句也在）。
            if let focus = snapshot.focus, canExpand(focus) {
                candidateStrip(for: focus)
            }

            if snapshot.showRememberToggle {
                Toggle(isOn: snapshot.rememberCategory,
                       intent: ToggleRememberRuleIntent(session: snapshot.token)) {
                    // ⭐ 2026-09-28 UI 简化第三轮：开关名换成表单那颗同款开关的名字
                    //   （`AddTransactionFormView.rememberRuleToggle`，教程页也这么叫）—— 一个功能一个名字。
                    //   原来是「以后这家店都记成「X」」：X 就是正上方那一行刚改过、`accentInk` 亮着的分类，
                    //   开关名里再点一遍名是同一个值印两次。零新 key（表单那句的译文现成）。
                    Text(L("记住该商户的分类", "Remember this merchant’s category"))
                        // `meta`：2026-09-23 小字收口批起 15pt（2026-09-06 验收轮 6 · r6-M01 之前是废弃档 `.caption` 12pt）。
                        .font(SnippetStyle.Font.meta)
                }
                .toggleStyle(.switch)
                // 全仓开关统一挂强调绿（碑在 `SettingsView` 的「显示」段第一颗）：UISwitch **不读**
                // AccentColor 资产，不挂 tint 的轨道就是系统绿（实测 2026-08-21
                // iPhone 17 / iOS 26.5：浅 `#34C759` / 暗 `#30D158`），换肤后同屏出现两支
                // 对不齐的绿（暗档 ΔEok 仅 12.21，撞宪章④）。
                //
                // ⚠️ **全仓唯一取 `accentFill` 而不是 `accent` 的一处。**
                //    `accent` 是 `Color("AccentColor")`，走 **`Bundle.main`** 的资产解析
                //    （`DesignSystem.swift` 那支 token 自己写着「拿不到资产会静默变黑」），
                //    而这张卡是**快捷指令 snippet**、渲染路径不在自家窗口里 —— 同下面
                //    「不用 glassEffect」那段碑的顾虑。`accentFill` 是 `Color(light:dark:)`
                //    的字面量常量，不碰资产；一个静默变黑的开关比系统绿糟得多。
                //    两支 token 的**基础档逐位同值**，所以正常档没有任何视觉差：
                //    浅 `#0E6244` 压卡 `#FFFFFF` **7.37:1**、暗 `#64B893` 压 `#211F1C`
                //    **6.90:1**（今天的系统绿浅档只有 **2.22**，⛔ 不过 UI 部件 3:1）。
                //    代价只是丢掉资产的「增强对比度」槽（`accent` 开 HC 后是
                //    `#005639`/`#78CCA5`）—— snippet 卡这一格可接受。
                // ⚠️ **这一处仍没取到色，原因换了**（换肤批的其余 14 颗开关都逐像素核过）。
                //    2026-10-19 在 iOS 27.0 模拟器上实截（round2 · shots-2 · B021 的 `.card` 一次性探针：iPhone 18 Pro 402pt、
                //    默认字号、en、浅 / 暗；把 `confirmStyle=card` 写进 App 偏好、经快捷指令跑一趟图片记账，点分类行 → 选候选
                //    让这一行出来）：卡片画出来了（面包屑 ④c / ④d 都在），但**这颗开关被宿主画成系统的「不支持的视图」占位**
                //    （9.33pt 见方的黄底红禁止符，浅暗同一个；AX 树里是 10 × 10 的 Switch）—— 没有轨道可取色。
                //    「宿主驱不动截图工具」那条旧理由在 27.0 模拟器上已不成立，⛔ 别再抄。
                //    旧注里的反证（同文件 `HandedOffSnippetView` 的图标一直用 `DS.Palette.accent`、没人报过黑图标）也已失效：
                //    `.list` 档的「在 App 里改」2026-09-28 起改挂 `EmptySnippetIntent`，出厂档已经看不到那张卡。
                //    这一档本身出厂不可达（`ConfirmStyle.defaultStyle` 是 `.list`；设置页不给选，一进设置页就把存量值迁回 `.list`）。
                //    ⇒ 撤这个例外的条件不变：得先在一个真画这颗开关的宿主里把两支 token 同屏取一次色，⛔ 别凭推理改。
                //    证据 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/shots-2/shortcut-host/card-probe/`。
                .tint(SnippetStyle.Palette.accentFill)
            }

            // ⚠️ 卡片自带「保存」，因为它现在是 intent 的**返回值**而不是确认框 ——
            // intent 返回的那一刻就结束了，没有谁在等一个「确认」。
            // 语义反而更干净：不点保存就什么都没发生，草稿从没进过数据库。
            //
            // 两颗按钮现在是**同构的胶囊**（同尺寸、同形状、同 44pt 触区），只有轻重不同：
            // 主 = `accentFill` 实底 + `onAccent` 前景；次 = 中性底 + `accentInk` 绿字。
            // 原来「一颗实心胶囊 + 一行裸文字链接」在 snippet 那种小卡片里读起来像
            // 「只有一个按钮」—— 而「在 App 里改」恰恰是 Tier 2（识别不可信）时该走的那条路。
            // ⛔ 不用 `.glassProminent` / `glassEffect`：这张卡跑在快捷指令宿主里，
            //    那边支持什么材质是未知数（本仓的玻璃只进自家 toolbar / tab bar）。
            HStack(spacing: SnippetStyle.Spacing.md) {
                Button(intent: SaveDraftIntent(session: snapshot.token)) {
                    capsuleLabel(L("保存", "Save"), prominent: true)
                }
                .buttonStyle(.plain)

                handOffButton
                Spacer(minLength: 0)
            }
        }
        // ⬇️ 下面三行是「归档渲染安全」的加固，别当成装饰删掉。
        //
        // ① 宽度承诺：原来根节点只有 padding，宿主要是给一个退化的宽度提案，
        //    每一行的文字会被截成空、padding 照样占高度 —— 看起来就是一片空白。
        // ② 不透明底：没有自己的背景时，卡片文字用的是语义色（.primary/.secondary），
        //    而宿主给的是一层模糊背景。万一 snippet 里的 colorScheme 判定和宿主对不上，
        //    黑字压深色底 = 肉眼全白。自带一层配对好的底色，这个变量就消失了。
        // ③ 顺带：有了不透明底，「画了但看不见」再也不能伪装成「没画」——
        //    下次真机上只要看到这块底色，就知道渲染是通的。
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SnippetStyle.Spacing.lg)
        // 卡片底走设计系统的卡面色（`secondarySystemGroupedBackground`）而不是
        // `systemBackground`：宿主给的是一层模糊背景，而「卡片必须比它坐着的面亮」
        // 是本仓表面极性的唯一依据（见 `DS.Surface` 的事故说明）。
        // ⛔ 仍然**不能**换成材质/玻璃 —— 这张卡跑在别人的进程里。
        .background(SnippetStyle.Surface.card)
        // 橙点那记 wiggle 的扳机（见 `cautionDot`）。翻一次就够，卡片在场期间不再动。
        .onAppear { appeared = true }
    }

    // MARK: 金额（卡片的主角，单独放大）

    private var amountHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: SnippetStyle.Spacing.sm) {
            Button(intent: FocusDraftFieldIntent(session: snapshot.token,
                                                 field: DraftField.amount.rawValue)) {
                HStack(alignment: .firstTextBaseline, spacing: SnippetStyle.Spacing.xs) {
                    if snapshot.flagged.contains(.amount) {
                        cautionDot
                    }
                    // 本地化写法（`£42.28` / `42,28 €`），不再手拼「GBP 42.28」——
                    // 见 `DraftCardSnapshot.localizedAmount`。
                    Text(snapshot.localizedAmount)
                        .font(SnippetStyle.Font.heroAmount)
                        // 改过的值用 `accentInk` 而不是 `accent`：这是**文字**，文字一律走
                        // ink 档（同 `DraftFieldRow.edited`；2026-08-20 8-bit 实算：浅 `#005639`
                        // 压白卡 8.79:1 / 暗 `#64B893` 压暗卡 6.90:1）。
                        .foregroundStyle(snapshot.edited.contains(.amount) ? SnippetStyle.Palette.accentInk : .primary)
                }
                // 胶囊/文字本身远低于 44pt 触区下限，而它是「改金额」的唯一入口。
                .frame(minHeight: SnippetStyle.Hit.min)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // 橙点那颗 `cautionDot` 是无名图形 ⇒ 「这一格为什么可疑」由按钮的 value 念（碑在 `body` 顶上）。
            // 没疑点时是空串 = VoiceOver 不念（`reasons` 与 `flagged` 同一条门槛，改过的格子两边一起摘掉）。
            .accessibilityValue(snapshot.reasons[.amount] ?? "")

            Button(intent: FocusDraftFieldIntent(session: snapshot.token,
                                                 field: DraftField.currency.rawValue)) {
                HStack(spacing: SnippetStyle.Spacing.xs) {
                    if snapshot.flagged.contains(.currency) {
                        cautionDot
                    }
                    // ⚠️ ISO 码**留着**，哪怕上面那个金额已经带了符号：「符号 + 码」是
                    // 两条同时存在的通道（见 `AddTransactionFormView.currencyLabel` 的注释）
                    // —— `US$` 和 `HK$` 在小卡片上一眼分不开，而这一格选错就是一笔记错钱的账。
                    // 它同时还是「改币种」的按钮，删了就没有别的入口。
                    Text(snapshot.currency)
                        .font(.headline)
                        .foregroundStyle(snapshot.edited.contains(.currency) ? SnippetStyle.Palette.accentInk : SnippetStyle.Ink.secondary)
                }
                .frame(minHeight: SnippetStyle.Hit.min)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // 同上那颗金额按钮：币种疑点（「¥ 按页面域名判为日元…」）由 value 念。
            .accessibilityValue(snapshot.reasons[.currency] ?? "")

            Spacer(minLength: 0)
        }
    }

    /// 「建议看一眼」的橙点。⚠️ 裸 `.orange` 浅色档压白底只有 2.31:1，收编进
    /// `DS.Palette.caution`（5.39:1）—— 与 `DraftFieldRow` 里那颗逐字同源。
    ///
    /// ⚠️ 形状从 `Circle()` 换成 `circle.fill` 符号，只为一件事：**`.wiggle` 只作用在
    /// SF Symbol 上**，而「提醒」正是动效四类语义里 wiggle 那一类（金额疑点是全 App
    /// 唯一的提醒态）。`.nonRepeating` —— 它是「看一眼」，不是警报，抖一下就安静。
    /// 版式不变：外框仍钉 8pt（`DS.Spacing.sm`）。
    /// ⭐⭐ **尺寸从「字号」改成「框」**（2026-09-06 验收轮 6 · r6-M01 · 机检②）：
    ///   改动前是 `.system(size: DS.Spacing.sm + 2)` = 写死 10pt 字号，靠「SF Symbol 的实心圆
    ///   约为字号的 0.78 倍」推出约 **7.8pt** 的圆 —— 既违宪章⑥（⛔ 永不写 `.system(size:)`），
    ///   又让这颗点比它逐字同源的那颗（`DraftFieldRow` 的 `Circle().frame(8, 8)`）**小 0.2pt**。
    ///   ⇒ 改成 `.resizable()` + 8×8 的框：`circle.fill` 的字身框就是那个圆，屏上得到
    ///   **正正 8.0pt**，与 `DraftFieldRow` 那颗**逐位相等**。
    ///   ⚠️ 这不是「把字缩成图」：它本来就是**图形**（一颗点），而图形的尺寸在本仓一律
    ///   由框给（`CategoryTile` / `legendDot` / `rankDot` 全是这个写法）；字阶是给**字**的。
    ///   ⚠️ 仍然是 `Image(systemName:)` ⇒ 下面那记 `.symbolEffect(.wiggle)` 照常成立。
    /// Reduce Motion 下扳机恒 false = 不抖，点照常在（同 `RecurringDueSheet` 收工那记 bounce）。
    private var cautionDot: some View {
        Image(systemName: "circle.fill")
            .resizable()
            .foregroundStyle(SnippetStyle.Palette.caution)
            .frame(width: SnippetStyle.Spacing.sm, height: SnippetStyle.Spacing.sm)
            .symbolEffect(.wiggle, options: .nonRepeating,
                          value: reduceMotion ? false : appeared)
    }

    // MARK: 其余字段

    private func row(_ field: DraftField) -> some View {
        Button(intent: FocusDraftFieldIntent(session: snapshot.token, field: field.rawValue)) {
            DraftFieldRow(label: L(zh: field.labelZH, en: field.labelEN),
                          value: snapshot.value(for: field),
                          flagged: snapshot.flagged.contains(field),
                          edited: snapshot.edited.contains(field),
                          expanded: snapshot.focus == field,
                          // 这一格**真的**点得开（下面会铺候选条）—— 只有没有候选、
                          // 也没有疑点原因可说的行才该收起 chevron，见 `canExpand`。
                          showsChevron: canExpand(field))
                // 行本身只有二十来点高，而整行都是「点开这一格」的按钮。
                .frame(minHeight: SnippetStyle.Hit.min)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // `DraftFieldRow` 那颗橙点是无名 `Circle` ⇒ 疑点原因由按钮的 value 念（碑在 `body` 顶上）；
        // 没疑点的行是空串，不念。
        .accessibilityValue(snapshot.reasons[field] ?? "")
    }

    /// 这一行点开之后有没有东西可看：候选、或者一句疑点原因。
    ///
    /// chevron 是一句承诺（「按这里会展开」）。一行**不可点**却画着 chevron 就是幽灵箭头 ——
    /// 用户按下去展开一片空白，然后不再相信这个界面里别的 chevron
    /// （`DraftFieldRow.showsChevron` 的注释说的就是这件事）。
    private func canExpand(_ field: DraftField) -> Bool {
        !(snapshot.candidates[field] ?? []).isEmpty || snapshot.reasons[field] != nil
    }

    // MARK: 候选条

    @ViewBuilder
    private func candidateStrip(for field: DraftField) -> some View {
        let candidates = snapshot.candidates[field] ?? []
        VStack(alignment: .leading, spacing: SnippetStyle.Spacing.sm) {
            // 疑点原因**永远**要显示。原来它嵌在「有候选」的判断里，于是一格既可疑、
            // 候选又为空时，用户点开看到的是一片空白 —— 既不知道哪里不对，也没得改。
            // 2026-09-28 UI 简化第三轮：行首那枚 `sparkle.magnifyingglass` 删了（规格 R6：行内装饰小图标删），
            // 裸写的 `.caption2`（11pt）换成 `meta`（15pt）—— 字阶里已经没有 11 这一档（宪章⑥：字号只取 `DS.Font`）。
            if let reason = snapshot.reasons[field] {
                Text(reason)
                    .font(SnippetStyle.Font.meta)
                    .foregroundStyle(SnippetStyle.Ink.secondary)
            }

            if !candidates.isEmpty {
                // ⚠️ 刻意不用 ScrollView：snippet 里横滑不可靠，而且滑动本身
                //    就违背「一眼看到、点一下就好」。候选在 DraftAudit 那边已经排过序、
                //    截断到 4~5 个，这里直接铺开。
                // ⭐ 2026-09-28 UI 简化第三轮：按胶囊里那行字的**首行基线**对齐（原来是默认的居中）——
                //   选中那颗底下不再印「当前」（碑在 `evidenceText`）⇒ 一条里有的胶囊带证据小字、有的不带，
                //   两种框不一样高；居中会把不带的那颗整颗往下推。与表单那条候选条同一刀
                //   （`AddTransactionFormView.candidateStrip`）。
                //   ⭐ 2026-10-19 实截（round2 · shots-2 · B021 的 `.card` 一次性探针；iOS 27.0 模拟器 iPhone 18 Pro 402pt、
                //   默认字号、en、暗）：一条四颗 ——「购物」带证据小字「your rule」（胶囊 56.3pt 高）、「交通 / 日用 / 订阅」不带（32pt 高）；
                //   四颗胶囊顶边同一个 y、首行字的 AX 框也同一个 y，不带证据的三颗没被往下推 ⇒ 首行基线对齐在宿主里成立。
                //   这一档出厂不可达（见上面 `.tint(DS.Palette.accentFill)` 那段）。
                //   证据 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/shots-2/shortcut-host/card-probe/`。
                HStack(alignment: .firstTextBaseline, spacing: SnippetStyle.Spacing.sm) {
                    ForEach(candidates.prefix(4)) { candidate in
                        let selected = candidate.value == rawValue(of: field)
                        Button(intent: SetDraftFieldIntent(session: snapshot.token,
                                                           field: field.rawValue,
                                                           value: candidate.value)) {
                            EvidenceChip(candidate.display,
                                         evidence: evidenceText(candidate),
                                         selected: selected)
                        }
                        .buttonStyle(.plain)
                        // 「哪一颗是当前值」原来靠它底下那行「当前」告诉 VoiceOver；那行删了（碑在
                        // `evidenceText`），语义挪到 trait 上 —— 同表单那边的 `candidateChip`。
                        .accessibilityAddTraits(selected ? [.isSelected] : [])
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.top, SnippetStyle.Spacing.xs)
    }

    /// 胶囊下面那行小字：候选**自己**的证据（小票上它左边的标签 / 来源）。
    ///
    /// ⭐ 2026-09-28 UI 简化第三轮：**选中那颗底下不再印「当前」**。选中态本来就画了两遍
    /// （实心强调底 + 加粗，`EvidenceChip(selected:)`），VoiceOver 由胶囊按钮上的 `.isSelected` 念；
    /// 底下再印一个「当前」是第三遍（规格 R6 / R7）。于是选中那颗照样印它自己的证据。
    /// 形参 `in field:` 随之删了（原来只拿它判「是不是当前值」）。
    /// ｜回退：补回 `in field:` 形参（调用点补回 `in: field`），在 `let stale = …` 那句**之后**补
    ///   `if candidate.value == rawValue(of: field) { return stale }`（⛔ 别放在它前面：`stale` 还没声明，编不过）。
    ///
    /// ⚠️ **哨兵词照旧要挡**：`DraftAudit` 审计那一刻把当时那个值的证据烤成了「当前」——
    /// 用户点过别的候选之后它就不成立了（留着就是撒谎）；没点过时它又是第三遍的「当前」。
    /// ⇒ 自己的证据恰好是哨兵词时一律不印。
    /// ⚠️ 表单那边的同款现算在 `AddTransactionFormView.candidateEvidence`：两处要同一个答案，
    ///    改一边就得改另一边。
    /// ⚠️ `stale` 那句 `L("当前", …)` ⛔ 别删、也别换成直比 `evidenceZH` 的写法：它是全仓最后一个
    ///    **静态**写着这个 key 的调用点。`DraftAudit` 烤进候选里的哨兵证据是运行时串，靠它留在译文表里
    ///    （`LocalizationTests.dynamicCallSitesActuallyHitTheTable` 查的就是这件事）——
    ///    要删就先把「当前」登记进 `scripts/check-translations.py` 的 `DYNAMIC_KEYS`。
    private func evidenceText(_ candidate: DraftCandidate) -> String {
        let stale = L("当前", "current")
        // 走 `evidence(_:)` 而不是自己拿 evidenceZH 去 `L(zh:en:)`：带插值的证据
        // （「原文是 £42，没有便士」）在后者手里是成品串，永远查不到译文表。
        let own = candidate.evidence() ?? ""
        return own == stale ? "" : own
    }

    /// 候选的 `value` 是原始字面量（金额 "711.50"、日期 "2019-03-30"），
    /// 而卡片上显示的是格式化后的文本 —— 判断「哪个候选是当前值」要拿原始值比。
    private func rawValue(of field: DraftField) -> String {
        switch field {
        case .amount:   return snapshot.amountText
        case .currency: return snapshot.currency
        case .merchant: return snapshot.merchant
        case .category: return snapshot.category
        case .date:     return snapshot.dateText
        }
    }

    // MARK: 交接

    private var handOffButton: some View {
        Button(intent: HandOffDraftIntent(session: snapshot.token)) {
            capsuleLabel(L("在 App 里改", "Edit in Smart Tally"), prominent: false)
        }
        .buttonStyle(.plain)
    }

    /// 底部那两颗按钮的**唯一**外形：同一颗胶囊，只有轻重两档。
    ///
    /// · `prominent`（保存）：`accentFill` 实底 + `onAccent` 前景（2026-08-20 8-bit 实算：
    ///   浅 = 白字 on `#0E6244` **7.37:1**；暗 = 近黑 `#141410` on `#64B893` **7.75:1**
    ///   —— H3：暗档实心底必须**抬亮配近黑**，白字压 `#64B893` 只有 2.38:1）。
    /// · 次级（在 App 里改）：`neutralChip` 中性底 + `accentInk` 绿字
    ///   （文字一律走 ink 档，纪律见 `DS.Palette.accentInk`，⛔ 不直用 `accent` 压字）。
    ///
    /// 「accentInk 压 neutralChip」的对比度账（2026-08-20 起是**实底直算**，不再是
    /// 半透明灰的合成估值）：`neutralChip` 已实色化 = `Surface.chip` `#F3F1EC / #2C2A24`
    /// （J17），8-bit 实算浅 **7.78:1** / 暗 **6.03:1** —— 两档都远在正文红线之上
    ///（同一组合在 `TransactionSnippetViews` 的「修改」胶囊上也有一处）。
    ///
    /// 尺寸两档完全相同（同 padding、同 `DS.Hit.min` 触区）—— 层级只由**底色轻重**交代，
    /// 不靠把次级那颗缩小或改成裸文字。原来次级是一行 `.caption` 的文字链接，
    /// 在 snippet 那种小卡片里读起来像「这张卡只有一个按钮」。
    /// ⛔ 不加 `.glassProminent`：宿主进程的材质支持未知（见上面那段注释）。
    private func capsuleLabel(_ title: String, prominent: Bool) -> some View {
        Text(title)
            .font(.subheadline)
            // Tier 2（识别不可信）时「在 App 里改」才是该走的路，加粗把它拎出来 ——
            // 但形状不变，避免两颗按钮看起来是两类东西。
            .fontWeight(prominent || snapshot.tier == .two ? .semibold : .regular)
            .lineLimit(1)
            .padding(.horizontal, SnippetStyle.Spacing.xl)
            .padding(.vertical, SnippetStyle.Spacing.md)
            .foregroundStyle(prominent ? SnippetStyle.Palette.onAccent : SnippetStyle.Palette.accentInk)
            .background(prominent ? AnyShapeStyle(SnippetStyle.Palette.accentFill)
                                  : AnyShapeStyle(SnippetStyle.Fill.neutralChip),
                        in: Capsule())
            .frame(minHeight: SnippetStyle.Hit.min)
            .contentShape(Rectangle())
    }

    private func banner(icon: String, tint: Color, text: String) -> some View {
        HStack(spacing: SnippetStyle.Spacing.sm) {
            Image(systemName: icon).foregroundStyle(tint)
            // 横幅正文：`meta`（2026-09-23 小字收口批起 15pt；2026-09-06 验收轮 6 · r6-M01 之前是废弃档 `.caption` 12pt）。
            Text(text).font(SnippetStyle.Font.meta).foregroundStyle(SnippetStyle.Ink.secondary)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - 已交接
//
// （保存成功那张是 `SuccessSnippetView`，在 `TransactionSnippetViews`。原来这里还有一张
//  「没有保存这一笔。」的 `NotSavedSnippetView`，全仓零调用点，2026-09-28 UI 简化第三轮删了；
//  那句话本身还在 —— `SmartLedgerImageIntent` 用它当取消时的对话框。）

/// 用户点过「在 App 里改」之后又回头点了「添加」时显示这个。
/// 刻意**不保存** —— 同一时刻只允许一条写入路径活着，否则就是两笔重复账。
struct HandedOffSnippetView: View {
    var body: some View {
        HStack(spacing: SnippetStyle.Spacing.md) {
            Image(systemName: "arrow.up.forward.app.fill")
                .foregroundStyle(SnippetStyle.Palette.accent)
                .font(.title2)
            Text(L("请在 Smart Tally 确认", "Confirm in Smart Tally"))
                .font(.headline)
            Spacer(minLength: 0)
        }
        .padding(SnippetStyle.Spacing.lg)
    }
}
