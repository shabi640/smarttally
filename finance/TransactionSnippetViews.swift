//
//  TransactionSnippetViews.swift
//  finance
//
//  Created by Mingzhou Li on 07/12/2025.
//
//  快捷指令里内联显示的结果卡片。
//
//  ⚠️ 这里的视图会被**归档后跨进程渲染**（和 widget 同一套模型），所以：
//    · 只吃纯值（`SavedSummary`），**绝不持有 SwiftData 的 `@Model` 对象** —— 见下面；
//    · 交互只能用 `Button(intent:)`（`_AppIntents_SwiftUI.swiftinterface:141`），
//      `Link` 在归档 snippet 里不是受支持的交互形式。
//

import SwiftUI

// v7（P0-A）：1.0 的 `DS.*` 已删，样式改读 `SnippetStyle.*`（最小样式 shim，值照抄 1.0，见 SnippetStyle.swift）。
import AppIntents

/// 保存成功后要显示的那几个值，**在 intent 里当场取好**。
///
/// ⚠️ 为什么不能直接把 `Transaction` 传进视图：那是个 SwiftData `@Model`，
/// 它依附的 `ModelContext` 是 `TransactionSharedLogic.saveAndFinish` 里的局部变量，
/// 函数一返回就没了。而视图是**之后**才渲染的，那时再去读 `.merchant` / `.amount`
/// 就是在访问一个上下文已经消失的托管对象 —— 轻则读到空，重则整张卡片静默画不出来。
/// （OPTIMIZATION.md 里早就记过这个风险，一直没修。）
struct SavedSummary: Sendable {
    let id: UUID
    let merchant: String
    let amount: Double
    let currencyCode: String
    let category: String

    @MainActor
    init(_ transaction: Transaction) {
        self.id = transaction.id
        self.merchant = transaction.merchant
        self.amount = transaction.amount
        self.currencyCode = transaction.currencyCode
        self.category = transaction.category
    }

    init(id: UUID, merchant: String, amount: Double, currencyCode: String, category: String) {
        self.id = id
        self.merchant = merchant
        self.amount = amount
        self.currencyCode = currencyCode
        self.category = category
    }
}

// SuccessSnippetView: 成功后的结果卡片
struct SuccessSnippetView: View {
    let saved: SavedSummary

    // v7（P0-A）：语言跟系统走、App 里没有语言开关（见 `Localization.swift`），
    // 1.0 这里的 `@AppStorage("appLanguage")` 会读到老版本存下的旧值，改成直接读 `AppLanguage.current`。
    private var appLanguage: String { AppLanguage.current }

    var body: some View {
        // 对照组用的面包屑：如果**这张**卡片的 body 也从没被求值，
        // 那就不是「确认卡片」的问题，而是这个 App 的 snippet 一律画不出来。
        //
        // ⚠️ 编号 2026-08-25 从 ⑦ 改成 **④g**（编号台账在 `LedgerDiagnostics`）：
        // 原来的 ⑦ 和 `ContentView` 那条「草稿已在 App 里打开」撞号。
        // 落到 ④g 而不是往主干后面顺延，是因为这一条的**唯一用途**就是给
        // `DraftConfirmCard` 的 ④d 当对照组 —— 对照组要和被对照的那条同族、
        // 挨着读才有用；而它本来也只在卡片档（④a~④f 那一族）里才可能出现。
        let _ = LedgerDiagnostics.step("④g 成功卡片 body 被求值了")

        // 「修改」按过了吗（2026-08-31 B 档，修「按了之后浮层留在原地像卡死」）。
        //
        // ⭐ 判据 = **编辑交接槽里躺着的正是这一笔**（`OpenSavedTransactionIntent.perform()`
        //   写的那一格，App Group suite 落盘，跨进程读得到）。按下那一刻的时序是：
        //   perform() 写槽 → 系统重跑 snippet intent 把这张卡**重画一遍**（真机实测过
        //   「按下只重画卡片」，见下面那段病史）→ 这一遍就看见了槽 → 画成终态；
        //   而卡片此后不会再自己重画，所以用户从 App 切回来时看到的仍是终态。
        // ⚠️ **它不是一道保证**：App 前台化之后会把这个槽消费掉
        //   （`ContentView.drainEditHandoff` → `consumeEditTransaction`），
        //   drain 抢在重画之前跑完时这张卡会**照旧画成可按态** —— 那也无害：
        //   再按一次就是再打开一次详情页，这条路刻意没有「消费是终局的」那道守卫
        //   （碑在 `DraftHandoffRouter.handOffEditTransaction`：重开详情页是幂等的浏览动作）。
        // ⛔ 别改用 `@State` 记「按过了」：这张卡是**归档后跨进程渲染**的，按一下
        //   系统重跑的是 snippet intent，拿到的是一个全新的视图值，@State 当场归零。
        let handedOff = DraftHandoffRouter.shared.editTransactionSlot?.transactionID
            == saved.id.uuidString

        // Full-width rows keep the status and action from squeezing each other at AX5.
        // Put the transaction values before the action so the amount stays near the top.
        VStack(alignment: .leading, spacing: SnippetStyle.Spacing.md) {
            SavedStatusHeading(appLanguage: appLanguage)
            SavedSummaryLines(saved: saved, appLanguage: appLanguage)
            Divider()
            if handedOff { openedInAppLabel } else { editButton }
        }
        // 和确认卡片同样的加固：宽度承诺 + 不透明底，见 DraftConfirmCard 的注释。
        // 底色走 `DS.Surface.card`（卡片必须比它坐着的面亮，见 `DS.Surface`）。
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SnippetStyle.Spacing.lg)
        .background(SnippetStyle.Surface.card)
    }

    /// 「修改」——打开 App 到这一笔的详情页。
    ///
    /// ⚠️ 这里栽过两跤，都别改回去：
    ///   ① `Link(destination:)` —— 归档 snippet 里的交互要走 `Button(intent:)`，
    ///      `Link` 未必被支持；
    ///   ② `Button(intent: OpenURLIntent(paylog://edit?id=…))` —— 2026-08-30 真机
    ///      实测（诊断面包屑连续四组 ④a/④e/④g、零 ⑥/⑦）：按下只重画卡片，
    ///      App 不开、交接槽不写。`OpenURLIntent` 不放行自订 scheme（碑在
    ///      `DraftHandoffIntent.swift` 文件头），在 snippet 按钮位上是**静默**失败 ——
    ///      一颗按了没反应的死按钮，正是审核员会按的东西。
    /// 现在绑自家 `OpenSavedTransactionIntent`（openAppWhenRun = true + 编辑交接槽），
    /// 完整机制与病史见那个 intent 的注释。
    /// ⚠️ 这张卡片**真实可达，不再是 `.card` 档专属**（旧话「出厂配置下这颗按钮
    ///    不可达」已被真机证伪，⛔ 别再抄）：它是 `ConfirmDraftSnippetIntent.perform`
    ///    已保存分支的视图，而 `.list` 档的每条收场都把该 snippet 附在
    ///    `.result(snippetIntent:)` 上 —— 真机上确实画出来了（④g 有据）。
    /// ⚠️ `paylog://edit` 从此**没有生产者**（只剩 `DeepLinkSmokeTests` 与手工调试）；
    ///    消费侧保留，碑在 `ContentView.handleDeepLink` 的 edit 分支。
    private var editButton: some View {
        Button(intent: OpenSavedTransactionIntent(transactionID: saved.id.uuidString)) {
            HStack(spacing: SnippetStyle.Spacing.xs) {
                Image(systemName: "pencil")
                Text(L("编辑", "Edit", appLanguage))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // `meta`（2026-09-23 小字收口批起 15pt，与 `DS.Font.chip` 同号、字重不同；
            //  2026-09-06 验收轮 6 · r6-M01 之前是废弃档 `.caption` 12pt）。
            // ⭐ 15pt 下各语言在宿主宽度里的换行 2026-10-19 实截过（round2 · shots-2 · B021；iOS 27.0 模拟器
            //    iPhone 18 Pro 402pt、默认字号、地区 en_PT，快捷指令里跑「获取最新的照片 → Log Expense from Image」走 `.list` 档
            //    到这张卡；en / de / pt 浅暗两档、fr / es 浅档）：en「Edit」、fr「Modifier」、es / pt「Editar」一行装得下
            //    （胶囊 AX 框 83.3 / 127.3 / 103.0pt 宽、44pt 高）。de 原译「Bearbeiten」在这里断成两行（胶囊 140.7 × 63.7pt），
            //    还把同卡金额「£5,54」挤到 AX 框 42.0pt 宽（同卡 en 67.7pt）；译文改成「Ändern」后一行、118.0 × 44pt，
            //    金额回到 67.7pt（浅暗同值；裁定 334）。旧水平头在 AX5 把此按钮逐字挤窄；
            //    本次改为独占全宽的末行，宿主高度与点击仍须重新实测。
            //    证据 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/shots-2/shortcut-host/`。
            //    下面那句「与确认卡片那颗次级按钮同一套」说的是**底色与前景那一对**（neutralChip + accentInk），不是字号。
            .font(SnippetStyle.Font.meta)
            .fontWeight(.semibold)
            // 中性底 + `accentInk` 绿字，与确认卡片那颗次级按钮**同一套**
            // （文字一律走 ink 档，⛔ 不直用 `accent` 压字，纪律见
            // `DS.Palette.accentInk`）。对比度那笔账与它逐字同源：见
            // `DraftConfirmCard.capsuleLabel` 的注释（chip 实色化后为实底直算：
            // 浅 #005639 压 #F3F1EC **7.78:1** / 暗 #64B893 压 #2C2A24 **6.03:1**）。
            .foregroundStyle(SnippetStyle.Palette.accentInk)
            .padding(.horizontal, SnippetStyle.Spacing.md)
            .padding(.vertical, SnippetStyle.Spacing.xs)
            .background(SnippetStyle.Fill.neutralChip)
            .clipShape(Capsule())
            // 胶囊本身只有二十来点高，而它是这张卡上唯一的动作。
            .frame(minHeight: SnippetStyle.Hit.min)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 按过「修改」之后那一格的终态（2026-08-31 B 档）：**一句话 + 一个记号，
    /// 不再是可按态** —— 修的是「按下去 App 开了，可这张浮层还在原地，像卡死了」。
    ///
    /// ⛔ 不留胶囊底：胶囊在这张卡上就是「这里能按」的全部表达，留着它就是一颗
    ///   按了没反应的假按钮（幽灵可供性）。
    /// ⛔ 不上 `accentInk`：单一强调色纪律（宪章④）—— accent 只给「按下去会发生事」
    ///   的东西，纯展示态一律中性。**零新色**（宪章⑤，无需新的 `Color.resolve` 实算）。
    /// ⚠️ 名字纪律：印的是**显示名 Smart Tally**，⛔ 不是项目代号 PayLog。
    /// ⚠️ `checkmark` 那一族记号刻意不用：卡片左上角已经有一枚「已保存」的对勾，
    ///   两枚对勾会读成同一件事说了两遍；这里说的是「它去了哪儿」。
    private var openedInAppLabel: some View {
        HStack(spacing: SnippetStyle.Spacing.xs) {
            Image(systemName: "arrow.up.forward.app")
            Text(L("已在 Smart Tally 里打开", "Opened in Smart Tally", appLanguage))
        }
        // `meta`（2026-09-23 小字收口批起 15pt，与 `DS.Font.chip` 同号、字重不同；
        //  2026-09-06 验收轮 6 · r6-M01 之前是废弃档 `.caption` 12pt）。
        // 与上面那颗「修改」胶囊同档 —— 它俩是同一个槽位的两个态，字号不该在换态时跳。
        .font(SnippetStyle.Font.meta)
        .fontWeight(.semibold)
        .foregroundStyle(SnippetStyle.Ink.secondary)
        // 六语里最长的那句（de/pt）在窄卡上会换行 —— 让它换，⛔ 别省略号吃字。
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: SnippetStyle.Hit.min, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The status owns a full row; the edit action lives below the transaction values.
private struct SavedStatusHeading: View {
    let appLanguage: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SnippetStyle.Spacing.xs) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(SnippetStyle.Palette.success)
                .font(.title2)
            Text(L("已保存", "Saved", appLanguage))
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// 成功卡片的三行：金额 → 商户 → 分类，**不带字段名**。
///
/// ⭐ 2026-09-28 UI 简化第三轮：原来是三行 `DraftFieldRow`（「商户  Tesco」「金额  £42.28」
/// 「分类  餐饮」），每行左边一枚 15pt 灰字段名，而右边的值自己就说得清它是什么（规格 R7）。
/// 改成确认卡片自己的那套层级：金额最大、是这张卡的锚点（宪章⑥），商户一行正文，分类一行次级灰字。
/// 三行都点不开（这张卡是**结果**），所以也没有 chevron 这回事。
/// ⚠️ 刻意是**具名 struct**：写成 `SuccessSnippetView` 里的 `some View` 计算属性不建立类型边界，
///    这三行会原样叠进它的 body 类型；具名 struct 在父类型里只占一个节点。
/// ⚠️ 只吃纯值（`SavedSummary` + 语言码）—— 同文件头那条：这里的视图归档后跨进程渲染。
private struct SavedSummaryLines: View {
    let saved: SavedSummary
    let appLanguage: String

    var body: some View {
        VStack(alignment: .leading, spacing: SnippetStyle.Spacing.xs) {
            // money-blur: 豁免（确认面 —— 快捷指令回执卡，判据见 `DraftConfirmCard`）。
            // 本地化写法（`£42.28` / `42,28 €` / `¥4228`），不再手拼「GBP 42.28」——
            // 那对任何一个非英国用户都是错的（德语是符号在后 + 逗号做小数点，日元没有小数位）。
            // ⚠️ 金额**宁可小一号，也不许被截成一个能读错的数**（同 `EvidenceChip.scalesValueToFit`）：
            //    原来它走 `DraftFieldRow` 的值槽（`.lineLimit(1)` + 中间截断），挨着「金额」两个字，
            //    辅助功能大字号下四位数以上的金额可能被截成「£1,2…56」。
            // ⭐ 2026-10-19 实截（round2 · shots-2 · B021；iOS 27.0 模拟器 iPhone 18 Pro 402pt、AX5，合成小票 £1,234.56，
            //    快捷指令 `.list` 档存下后的这张卡）：这一行**没被截** —— 地区 en_GB 印「£1,234.56」、AX 框 242.3pt，
            //    en_PT 印「£1 234,56」、236.0pt（三行可用 303.3pt）。但 AX5 下整张卡装不下：宿主卡片高度有上限、超出的部分被卡底切掉（没试过在卡里滑动），
            //    头一行「✓ Saved」「✎ Edit」逐字断行（「Save / d」「E / di / t」，de「Gesp / eich- / ert」「Ä / n / d / er / n」）
            //    把这三行往下推 —— en 浅两趟金额完整；商户名（下面那行 `.lineLimit(1)` + 中间截断）两趟都按设计截成「ATLAS…UPPLY」
            //    （原串「ATLAS OFFICE SUPPLY」，AX 框宽 303.3pt = 三行可用宽）；只有 en_PT 那趟（宿主头上多一句「Largest this month」）
            //    商户那一行又被卡底切掉下半（行 578.7–633.7pt，卡底 606.0pt）；分类两趟都看不见。de 浅与 en 暗两趟（后者宿主头上那句
            //    洞察占 325.7pt 高）这一笔的金额整行落在卡外、屏上看不见（en 暗那趟屏上的数只有洞察句里的本周 / 上周合计）。
            //    金额是版式缺口、不是截断（shots-2 的 NF-6），⛔ 别拿它当「金额会被截」的证据。
            //    证据 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/shots-2/shortcut-host/ax5/`。
            //    以上为改前历史。本次将状态、数据、动作纵排；能否完整呈现仍以新的真实宿主高度/滑动取证为准。
            Text(MoneyFormatter.string(saved.amount, code: saved.currencyCode))
                .font(SnippetStyle.Font.rowAmount)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(saved.merchant)
                .font(SnippetStyle.Font.rowTitle)
                .lineLimit(1)
                .truncationMode(.middle)
            // 哨兵 `"Uncategorized"` 的显示写法只有一份（`CategoryChip.displayName`）——
            // 原来这里是裸值，一笔没分类的账会当着用户的面印出内部哨兵值。
            Text(ShopNaming.displayName(canonical: saved.category, lang: appLanguage))   // v7：规范名按语言翻成店名（吃饭 / Food），同快捷指令回执那一行
                .font(SnippetStyle.Font.meta)
                .foregroundStyle(SnippetStyle.Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        // 字段名删了之后，三行合成一个 VoiceOver 元素念（「£42.28，Tesco，餐饮」）——
        // 挨在一起念才听得出是同一笔，而不是三条互不相干的字。
        .accessibilityElement(children: .combine)
    }
}

/// No token is not evidence of an unsaved transaction. Keep this recovery card neutral.
/// Opening the App is a browsing action: there is deliberately no save/retry button.
struct ExpiredDraftSnippetView: View {
    private var appLanguage: String { AppLanguage.current }   // v7：同上，跟系统走

    var body: some View {
        VStack(alignment: .leading, spacing: SnippetStyle.Spacing.md) {
            Text(DraftSnippetFallbackText.message(lang: appLanguage))
                .font(SnippetStyle.Font.meta)
                .foregroundStyle(SnippetStyle.Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(intent: OpenAppForReceiptIntent()) {
                Text(L("打开 Smart Tally", "Open Smart Tally", appLanguage))
                    .font(SnippetStyle.Font.meta)
                    .fontWeight(.semibold)
                    .foregroundStyle(SnippetStyle.Palette.accentInk)
                    .frame(maxWidth: .infinity, minHeight: SnippetStyle.Hit.min, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(SnippetStyle.Spacing.lg)
        .background(SnippetStyle.Surface.card)
    }
}
