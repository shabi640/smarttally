//
//  RecurringReminders.swift
//  finance
//
//  ⚠️ 纯搬运（P0-A，2026-11-09）：搬自已删除的 `finance/RecurringTemplatesView.swift`：
//    · `RecurringReminders`（周期账的本地通知助手，零 SwiftUI），代码一个字节没改；
//    · 页面上被别处读的三个静态纯函数，原样放进同名命名空间（调用点不用改）：
//      `RecurringTemplatesView.dueDateText / periodLabel`（`RecurringReminders.dueBody` 在用）、
//      `RecurringDueSheet.monthLabel`（`LogWalletTransactionIntent` 的回执在用；1.0 里它转调
//      `ReviewView.monthLabel`，那支函数体原样内联进来了）。
//  调用方：`WarrantyReminders`（09:00 归一 `reminderTime`）、`LogWalletTransactionIntent`。
//  ⚠️ 1.0 在 App 进前台时调 `registerCategories()` / `syncFromSharedContainer()`；v7 的
//  `financeApp` 不再调（通知由 E7 的 NotificationEngine 重做）。`registerCategories` 注册的展开卡
//  category 原本配 PayLogNotificationContent 扩展，那个 target 已删除。
//

import Foundation
import SwiftData
import UserNotifications

// MARK: - 本地通知助手（§0.8 ②）

/// 周期账的本地提醒。
///
/// 定位：**锦上添花**。到期的主通道是账单页顶部的 App 内横幅 —— 通知被拒、被关、
/// 被系统折叠都不影响功能。所以：
/// · 权限在用户**创建第一个模板**时才请求（那一刻他刚表达了「到期提醒我」的意图，
///   而不是启动 App 就被一个没头没脑的弹窗拦住）；
/// · 已拒绝（denied）就永远静默，不再弹、不再劝。
enum RecurringReminders {

    /// 本服务全部通知 identifier 的前缀（完整形态 `"recurring-<模板 UUID>"`，见 `sync`）。
    /// 作用域删除按它过滤 —— 改这个串必须连 `sync` 里的 identifier 一起改（现在同源）。
    static let notificationPrefix = "recurring-"

    /// 通知分组线程。月初是到期高峰（房租/水电/订阅同一天），不分组就是一屏平铺的
    /// 单条通知；同 thread 的通知被系统折叠成一摞，展开才逐条看。
    /// 与 `ReviewReminders.threadIdentifier`（"review"）分属两组：账单是待办，回顾是读物。
    static let threadIdentifier = "recurring"

    /// 展开卡的 category（R-Z 2026-08-19，用户拍板 D3 选 b）：长按通知时
    /// `PayLogNotificationContent` 扩展按这个 id 接管渲染。
    /// ⚠️ 扩展侧 Info.plist 的 `UNNotificationExtensionCategory` 与这里**各写一份**
    /// 逐字相同的字面量（理由在扩展文件头）；⛔ 发布后不改名 —— 旧通知还挂在通知中心。
    static let expandedCategory = "recurringDue"

    /// 注册展开卡的 category。启动时调一次（`financeApp`）。
    /// ⚠️ `setNotificationCategories` 是**全量替换**语义 —— 全 App 目前只有这一个
    /// category；将来加第二个时必须并进同一次调用，⛔ 别在别处再各注册各的。
    /// ⚠️ 这一口坏了单测看不见（`RecurringExpandedPayloadTests` 钉的只是 payload），只能长按实看。
    /// 2026-10-11 iOS 27.0 模拟器实测：扩展漏链 `UserNotificationsUI` 时长按得到**空白卡 + 扩展进程 SIGTRAP**，
    /// ⛔ 不是「静默降级成系统默认展开」（门禁 `scripts/check-notification-extension-link.py`）；漏注册本身的表现没实测过。
    static func registerCategories() {
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: expandedCategory, actions: [],
                                   intentIdentifiers: [], options: []),
        ])
    }

    /// 待发列表里属于**本服务**的那些 identifier。抽成纯函数是为了让单测钉住
    /// 「recurring 只清 `recurring-*`、绝不碰 `review-*`」这条互不越界约束
    /// （对侧的同款函数是 `ReviewReminders.reviewIdentifiers(toClear:)`）。
    static func recurringIdentifiers(toClear identifiers: [String]) -> [String] {
        identifiers.filter { $0.hasPrefix(notificationPrefix) }
    }

    /// 提醒时刻：**到期当天早上 9:00**（本地时区）。
    ///
    /// 为什么钉死一个时刻，而不是用 `nextDueDate` 自己的时分：那个时分是**创建模板那一刻**
    /// 的墙钟时间（表单默认值带时分，`DatePicker(.date)` 只编辑年月日、时分秒原样留着），
    /// 而 `advanceDueDate` 又逐期保留它 —— 半夜 02:47 建的房租模板，此后**每一期**
    /// 都在 02:47 带声音弹「房租到期」，一次建错跟一辈子。通知的时机得可预期、不打扰。
    static let reminderHour = 9

    /// 把任意时刻归一到同一天的提醒时刻。
    ///
    /// ⚠️ **绝不能归一到 00:00**：午夜在某些时区的某些天根本不存在 ——
    /// 实测圣保罗 2018-11-04 直接从 23:59 跳到 01:00，`.nextTime` 于是给出 01:00。
    /// 09:00 在实测的四个时区（含英国 2026 年两个夏令时切换日 3-29 / 10-25）
    /// 都稳定落在同一天的 09:00。
    static func reminderTime(on date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(bySettingHour: reminderHour, minute: 0, second: 0,
                      of: date, matchingPolicy: .nextTime) ?? date
    }

    /// 只在 `.notDetermined`（从来没问过）时请求权限 ——
    /// 实际效果就是「创建第一个模板时弹一次」，拒了以后所有路径都静默跳过。
    static func requestPermissionIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        // 被拒也不影响功能（横幅才是主通道），错误直接吞掉。
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    /// 同步策略保持最简：**作用域全删重排** —— 取消本服务（`recurring-` 前缀）的
    /// 全部待发通知，再为每个启用中模板排一条，时刻是**到期当天 09:00**（`reminderTime`），
    /// 不是 nextDueDate 自己带的那个偶然时分。
    ///
    /// 为什么不做增量：模板总数是个位数，逐条 diff 换不来任何东西，
    /// 却要维护「哪条通知对应哪个模板的哪一期」的对账逻辑。
    /// 调用时机：每次模板 CRUD / 到期确认 / App 进前台（见 financeApp）。
    ///
    /// ⚠️ 通知里带商户但**不带金额** —— 通知会出现在锁屏上，
    /// 谁都看得到；「房租到期」可以给人看，「房租 £1,800」不行。
    ///
    /// 呈现层（thread 分组 / `.active` / relevanceScore 0.8 / 正文 `dueBody`）只影响
    /// **怎么显示**：排程条件、时刻、权限判定一个字都没动 —— 那三样各有自己的红线注释。
    @MainActor
    static func sync(templates: [RecurringTemplate]) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        // 没授权就什么都不排（也**不**在这里请求 —— 请求只发生在创建第一个模板时）。
        guard settings.authorizationStatus == .authorized else { return }

        // ⚠️ **只删自己家的 `recurring-*`，绝不 `removeAllPendingNotificationRequests()`**。
        // 这个 sync 在每次模板 CRUD / 到期确认 / 进前台都跑，全删会把月报周报的
        // 待发通知（`review-*`，`ReviewReminders` 排的）一并清光 —— 且 `center.add`
        // 总是成功，表现为随排随删、无声失效，常规测试根本发现不了。
        // 两个服务各自「作用域全删重排」：`add` 对同 identifier 是替换语义，
        // 所以互不越界且各自幂等。互不越界由 `ReviewRemindersTests` 的回归点钉着。
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(
            withIdentifiers: recurringIdentifiers(toClear: pending.map(\.identifier)))

        let now = Date()
        let lang = AppLanguage.current
        for template in templates where template.isActive {
            // 触发时刻：**首选到期当天 09:00**（见 reminderTime 的注释）——
            // 这一支让**存量**模板不用等用户去编辑就拿到文明的提醒时刻。
            //
            // ⚠️ 但 09:00 已经过去时必须退回 `nextDueDate` 自己的时分：
            // `repeats: false` 的日历触发器对过去的时刻**永远不投递**，硬排 09:00
            // 就是把「今天 23:47 到期、而现在已经 10:00」这类提醒静默丢掉
            // （实测：旧代码 23:47 正常响，硬排 09:00 则一声不响）。
            // 两个候选都在过去（逾期未确认）才真的不排 —— 那种情况由 App 内横幅兜着。
            let preferred = reminderTime(on: template.nextDueDate)
            let fireDate = preferred > now ? preferred : template.nextDueDate
            guard fireDate > now else { continue }

            let content = UNMutableNotificationContent()
            content.title = L("\(template.merchant) 到期", "\(template.merchant) is due")
            // 正文说**期次事实**（「每月 · 房租」/「每月 · 28 Feb」），不是「打开 App 去做某事」
            // —— 后者是 HIG 明文反对的写法：用户看得见的那一行应该已经是内容本身。
            content.body = dueBody(for: template, lang: lang)
            content.sound = .default
            content.threadIdentifier = threadIdentifier
            // 到期是**当天要处理的待办**（错过就得等下一期，只有 App 内横幅兜着）：
            // .active = 正常投递（点亮屏幕、进通知中心），但不越过专注模式 ——
            // 一笔房租还不值得 .timeSensitive（那是「现在必须看」那一档）。
            content.interruptionLevel = .active
            // 通知摘要（Scheduled Summary）里的排序权重。账单待办排在回顾（0.3）之前。
            content.relevanceScore = 0.8
            // 展开卡（R-Z）：长按时由 PayLogNotificationContent 扩展接管渲染。
            // userInfo 里全是**预本地化字符串**（扩展进程读不到库、读不到 App 语言），
            // ⚠️⚠️ 永不带金额 —— 长按展开在锁屏上同样可用（同上面那条红线）。
            content.categoryIdentifier = expandedCategory
            content.userInfo = expandedPayload(for: template, lang: lang)

            // 从**算好的** fireDate 抽组件，而不是「抽年月日 + 硬写 hour = 9」：
            // 万一某地某天 09:00 不存在，reminderTime 已经把它挪成了一个真实存在的时刻，
            // 硬写的 comps 则会指向一个日历上没有的时间点。
            let comps = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute],
                from: fireDate
            )
            let request = UNNotificationRequest(
                identifier: notificationPrefix + template.id.uuidString,
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            )
            // 点通知打开 App 即可 —— 横幅就在首页，不需要深链到具体模板。
            try? await center.add(request)
        }
    }

    /// 通知正文：**这一期是什么**。
    ///
    /// 形态：「每月 · 房租」（模板带分类）／「每月 · 28 Feb」（没分类就回落到到期日）。
    /// 标题已经点名商户，正文补的是「哪一档周期 + 哪一期」——
    /// 原来那句「打开 PayLog 确认记账」是 HIG 点名反对的「去 App 里做某事」，
    /// 且对着一条已经把用户带进 App 的通知说「打开 App」是纯废话（哲学①：能删的字删）。
    ///
    /// ⚠️ **永不带金额**：这行字出现在锁屏上，谁都看得到（同 `sync` 头上那条红线）。
    /// 周期名走本页现成的 `periodLabel`（与表单那颗周期分段同一组词，⛔ 别在这里另起一种说法）；
    /// 模板行第二行说的是带日子的规则（「每月 31 日」/「每周一」/「每年 3月2日」，`datedRuleText`），
    /// 这里只要周期名 —— 「哪一期」由后半句的分类或日期回答。
    /// 日期这里比 `dueDateText`（模板行逾期那一档用它）更短一档 —— 那一档在列表里要能区分年份，
    /// 锁屏上这一行只回答「哪一天」。
    static func dueBody(for template: RecurringTemplate,
                        lang: String = AppLanguage.current) -> String {
        let period = RecurringTemplatesView.periodLabel(template.period, lang)
        let category = (template.categoryName ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !category.isEmpty { return "\(period) · \(category)" }
        // 日 + 月缩写（「28 Feb」/「2月28日」）：不带年（下一期永远在一年内），
        // 也不带星期 —— 锁屏上这一行只要回答「哪一天」。
        let day = template.nextDueDate.formatted(
            .dateTime.day().month(.abbreviated).locale(appLocale(lang)))
        return "\(period) · \(day)"
    }

    /// 展开卡的数据（R-Z）。键表与 `PayLogNotificationContent` 的 `Payload` 逐字对应。
    ///
    /// 四格（⛔ 没有金额，也永远不许有）：
    /// · `expandedMerchant` —— 商户原样（卡上的锚点，宪章⑥）；
    /// · `expandedPeriodLine` —— 与锁屏正文同一句（`dueBody`，两处不许有两种说法）；
    /// · `expandedDueLine` —— 比锁屏正文**多说的那一格**：完整到期日带星期 + 一句状态陈述
    ///   （「确认后才会记账」—— D2 裁定保留的三类之一：它说的是这条通知的**事实状态**，
    ///   不是使用说明；没有它，「到期提醒」很容易被读成「已经自动记上了」）；
    /// · `expandedKindLine` / `expandedKindSymbol` —— 只在充值/存入模板出现
    ///   （与模板列表行、到期确认行共用同一颗 `arrow.left.arrow.right` 记号；
    ///   ⭐ 用户长按时有权先知道这一笔**进不进「已花」** —— R-R 那条裁定的延伸）。
    static func expandedPayload(for template: RecurringTemplate,
                                lang: String = AppLanguage.current) -> [String: String] {
        // 完整到期日：带星期与月份（锁屏正文那行刻意只答「哪一天」，这里是展开态，
        // 空间管够）。不带年 —— 下一期永远在一年之内。
        let day = template.nextDueDate.formatted(
            .dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(appLocale(lang)))
        var info: [String: String] = [
            "expandedMerchant": template.merchant,
            "expandedPeriodLine": dueBody(for: template, lang: lang),
            "expandedDueLine": L("\(day) 到期 · 确认后才会记账",
                                 "Due \(day) · logs only after you confirm", lang),
        ]
        if let kind = LedgerQueryKind.fromStored(template.entryKind),
           kind == .topUp || kind == .savingsDeposit {
            // ⭐ 2026-09-01 P2 W2：这一句换成**去向短语**（`DestinationLabel.phrase`，
            //   全 App 唯一一份）。原来印的是档位名（`LedgerKindLabel`，「充值」/「存入」）——
            //   而模板从 V8 起带得动卡名，于是同一条模板会在表单上说「充进健身卡」、
            //   在通知里说「充值」，同一件事两个名字（宪章⑨）。
            //   ⚠️ 那两个词本身也正是提案判定的病根，P1 已经让它们从三个表面上消失。
            info["expandedKindLine"] = DestinationLabel.phrase(kindRaw: template.entryKind,
                                                              accountName: template.accountName,
                                                              lang: lang)
            info["expandedKindSymbol"] = LedgerEntryKind.excludedSymbol
        }
        return info
    }

    /// App 进前台时的同步入口（financeApp 的 scenePhase 钩子用）。
    /// nextDueDate 可能已被上次会话推进过，待发通知要跟上模板的当前状态。
    @MainActor
    static func syncFromSharedContainer() async {
        guard !SharedModelContainer.shared.isDegraded else { return }
        let manager = TransactionManager(context: SharedModelContainer.shared.container.mainContext)
        await sync(templates: manager.allTemplates())
    }
}


/// 见文件头：1.0 周期账管理页的两个静态纯函数（原样）。
enum RecurringTemplatesView {
    /// 免得哪天只有其中一处跟着语言走。
    static func dueDateText(_ date: Date, _ lang: String) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(appLocale(lang)))
    }

    /// 周期的显示名。合法值只有三种（写入口校验），default 即 monthly。
    static func periodLabel(_ period: String, _ lang: String) -> String {
        switch period {
        case RecurringTemplate.periodWeekly: return L("每周", "Weekly", lang)
        case RecurringTemplate.periodYearly: return L("每年", "Yearly", lang)
        default:                             return L("每月", "Monthly", lang)
        }
    }
}

/// 见文件头：1.0 到期确认 sheet 的月名函数（原样；函数体内联自 1.0 的 `ReviewView.monthLabel`）。
enum RecurringDueSheet {
    /// 月名：今年只印月，不在今年才带年。中文 `.abbreviated`（「8月」），其余 `.wide`。
    static func monthLabel(_ month: Date, _ lang: String, now: Date = Date()) -> String {
        let calendar = Calendar.current
        let sameYear = calendar.component(.year, from: month)
            == calendar.component(.year, from: now)
        let style: Date.FormatStyle.Symbol.Month = lang.hasPrefix("zh") ? .abbreviated : .wide
        return sameYear
            ? month.formatted(.dateTime.month(style).locale(appLocale(lang)))
            : month.formatted(.dateTime.year().month(style).locale(appLocale(lang)))
    }
}
