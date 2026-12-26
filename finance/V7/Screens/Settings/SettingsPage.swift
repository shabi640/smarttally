//
//  SettingsPage.swift
//  finance · v7 屏幕组 U7（16 / 16b 账本设置，`STRoute.settings`）
//
//  screens.html `settingsPage(scroll)`：.page.full { hdrBack(掌柜, 账本设置) · .scrollwin { sec(营业, HOURS) list(4) ·
//    sec(电力和额度, POWER · 可选) list(3) · sec(账本, LEDGER) .compact list(12) } · .more（只在没滚的时候） }
//  · 页眉不动、下面一块滚（kit.css `.scrollwin { top: 112px; left/right: 16px; bottom: 0 }`、第一节 `.sec` 的 margin-top 0）。
//  · 16b = 同一页往下翻（稿图 `settingsPage(584)`，第三轮加「订阅」一节之前是 470）：滚到「账本」节头停在滚动窗顶下 33（`ledgerTopGap`）；
//    这里按节头的真实位置算（固定账单那一行多折一行时 470 会把节头切掉），实拍的 prepare 与「往下翻」条走同一条路。
//  · `.more`「往下翻 · 店 · 钱庄 · …」：稿里 `${scroll ? '' : more}` —— 一滚就收；简报「滚到底不显示」也成立（到底也收）。
//    点它滚到「账本」一节（同 16b）。
//  · 小字、右边的值全部现算（`SettingsFacts` → `SettingsSummary`），回到这一页 / 关掉弹层时重算。
//  · 「掌柜联网」（F1，稿图没有这一行）：账本一节、掌柜的规则上面；开关只在真的联网（同意了 且 订阅着）时显示成开，
//    拨了之后做什么见 `SettingsConsentToggle.handleFlip`（第三轮 F9-61）。
//  · 最上面一节「订阅」（第三轮 S2b，稿图 16 第一行）与「掌柜联网」那一行在没订阅时的小字：`Screens/Subscription/SubscriptionSettingsViews.swift`。
//  · 四个开关改完都 `settingsChanged(key:)`；打开「22:00 收摊提醒」时顺手要通知权限（N 回报：全仓没人要）。
//

import SwiftUI
import SwiftData
import UserNotifications

struct SettingsPage: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.stEnglish) private var en
    /// 往下翻条离底读 `dockBottom`（手机 30、SE 16）。
    @Environment(\.stPane) private var pane

    @State private var summary = SettingsSummary()
    @State private var toggles = SettingsToggle.snapshot()
    /// 联网同意的镜像（「掌柜联网」那一行；开关显示成什么还要看订阅，在 `SettingsConsentRow` 里合）。
    @State private var consent = AssistantConsentStore.current
    @State private var position = ScrollPosition(edge: .top)
    @State private var offset: CGFloat = 0
    @State private var atBottom = false
    @State private var ledgerY: CGFloat = 0
    @State private var showCurrency = false
    @State private var notificationsDenied = false
    @State private var wantsLedger = false
    @State private var wantsBottom = false

    /// 实拍 16b 用：下一次出现时直接滚到「账本」一节（`MockupScreensU7` 的 prepare 写，用完清掉）。
    @MainActor static var pendingScrollToLedger = false

    /// 实拍 16b（`16b-settings-more`）用：下一次出现时直接滚到列表最底下（新稿 `settingsPage(709)`：最底下是「快捷指令」「关于」两行；`MockupScreensU7` 的 prepare 写，用完清掉）。
    @MainActor static var pendingScrollToBottom = false

    /// 「账本」节头顶边在滚动窗里离顶多远：16b 稿图量的。第三轮（S2b）：稿图多了最上面一节「订阅」、滚动量从 470 改成 584，
    /// 节头的位置跟着变了 —— 中文稿夜 / 昼两张各量一遍：荧光黄竖条顶 145 − 滚动窗顶 112 = 33（原来那一版是 153 − 112 = 41）。
    /// 英文稿滚 584 之后节头已经滚出窗外（英文的小字折行不一样），App 两种语言都把节头停在这个位置。
    private static let ledgerTopGap: CGFloat = 33
    /// 一滚超过这么多就收起「往下翻」。
    private static let moreBarHideOffset: CGFloat = 8

    private var lang: String { en ? "en" : "zh-Hans" }

    /// 返回钮上的字（iPhone Duo · D5b）。一格 = 原来写死的「掌柜」，一个字不动：设置的正门是掌柜页右上的齿轮（掌柜栈），
    /// 手机上这一页的返回字一直是它（`ItemsPage` 的「账本设置」是从别的频道的栈里压进来的另一条路，那里原来就写「掌柜」，这里照旧、不改）。
    /// 两格 = 掌柜层退空之后露出右格的 `mainChannel`，字写那一格的名字（契约 §3.2 末条；返回搬到条上只有图标，内屏竖着上格没有条时字看得见）。
    static func backLabel(router: AppRouter, lang: String) -> String {
        if router.arrangement == .single { return L("掌柜", "Keeper", lang) }
        return router.backLabelChannel.title(english: !lang.hasPrefix("zh"))
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                STBackHeader(back: Self.backLabel(router: router, lang: lang), title: L("账本设置", "Settings", lang), onBack: { router.pop() })
                    // 左 16 / 右 16（手机）；Duo 的子页右边是 12（kit.css 1170 / 1171，读 `\.stPane`）。手机上 `pageLeading` / `pageTrailing` 都是 16 = 原来的 `.horizontal` 16。
                    .stPagePadding(full: true)
                ScrollView(.vertical) {
                    content
                        .stPagePadding(full: true)
                        .padding(.bottom, 50)
                }
                .scrollIndicators(.hidden)
                // 滚动窗一直铺到屏幕底（.scrollwin { bottom: 0 }）：ScrollView 自己会按 home 条那一截安全区收边，单独放开
                .ignoresSafeArea(.container, edges: .bottom)
                .scrollPosition($position)
                .onScrollGeometryChange(for: ScrollState.self) { geo in
                    let y = geo.contentOffset.y + geo.contentInsets.top
                    let maxY = geo.contentSize.height + geo.contentInsets.top + geo.contentInsets.bottom - geo.containerSize.height
                    return ScrollState(offset: y, atBottom: maxY <= 1 || y >= maxY - 1)
                } action: { _, s in
                    offset = s.offset
                    atBottom = s.atBottom
                }
                // 滚到底：内容高度每变一次（小字折行、`refresh()` 重算摘要）就再滚一次，一秒后不再管（见 onAppear）
                .onScrollGeometryChange(for: CGFloat.self) { geo in
                    geo.contentSize.height
                } action: { _, _ in
                    if wantsBottom { position.scrollTo(edge: .bottom) }
                }
            }
            if offset < Self.moreBarHideOffset && !atBottom {
                STMoreBar(L("往下翻 · 店 · 钱庄 · 规则 · 回执 · 备份 · 引导 · 关于 ›",
                            "Scroll for more · shops · bank · rules · history · guide · about ›", lang)) {
                    withAnimation(.easeOut(duration: 0.3)) { scrollToLedger() }
                }
                .padding(.horizontal, ST.M.pageLeading)
                .padding(.bottom, pane.dockBottom)
                .transition(.opacity)
            }
            STSheetHost(isPresented: $showCurrency) {   // D2 合流后设计层宿主自己让键盘，U7SheetHost 删了
                HomeCurrencySheet { showCurrency = false; refresh() }
            }
            // Duo 上宿主要铺到条那一列（暗幕连条一起压暗），面板由 `STSheetHost` 自己让开条宽一次（契约 §4）；外面那一句只忽略了竖向，
            // 横向的真安全区（竖条那一边 84，D4 实测）会先把框让掉一份、面板再让一份（D5-NOTES ⑥-5，写法同 `NewShopPage`）。手机竖屏横向安全区是 0，这一句不起作用。
            .ignoresSafeArea(.container, edges: .horizontal)
        }
        .ignoresSafeArea(.container, edges: .vertical)
        .background(ST.Color.page.ignoresSafeArea())
        .animation(.easeOut(duration: 0.15), value: offset < Self.moreBarHideOffset && !atBottom)
        .onAppear {
            refresh()
            if Self.pendingScrollToBottom {
                Self.pendingScrollToBottom = false
                wantsBottom = true
                position.scrollTo(edge: .bottom)
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1))
                    wantsBottom = false
                }
            }
            // 掌柜预选了主币种（C2 的 propose_setting）：设置页出现时看到预填槽就把弹层打开，槽由弹层自己取走。总控 11-11 接。
            if AssistantPrefill.homeCurrency != nil { showCurrency = true }
            if Self.pendingScrollToLedger {
                Self.pendingScrollToLedger = false
                wantsLedger = true
                if ledgerY > 0 { scrollToLedger() }
                // 小字折行要再过一两帧才定（固定账单那行 2 → 3 行时节头下移约 50pt），这一秒内节头每动一次就跟着再滚一次，然后不再管
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1))
                    wantsLedger = false
                }
            }
        }
        .onChange(of: router.sheet) { _, s in if s == nil { refresh() } }
        .task { await refreshNotificationStatus() }
    }

    private struct ScrollState: Equatable {
        var offset: CGFloat
        var atBottom: Bool
    }

    // MARK: - 三节

    private var content: some View {
        STFlow {
            // 订阅 SUBSCRIPTION（第三轮 S2b，稿图 16 最上面一节；`.scrollwin` 里第一节的 margin-top 是 0）
            SettingsSubscriptionSection(lang: lang)
            // 营业 HOURS
            STSectionHeader(L("营业", "Hours", lang), right: "HOURS")
            STList {
                STListRow(label: L("22:00 收摊提醒", "22:00 closing reminder", lang),
                          small: reminderSmall,
                          toggle: toggleBinding(.closeReminder),
                          onTap: { router.push(.widgetsGallery(page: 2)) })
                STListRow(label: L("周一换告示", "New board every Monday", lang), toggle: toggleBinding(.boardWeekly))
                STListRow(label: L("街上的东西", "Street items", lang), small: summary.itemsSmall,
                          value: L("目录", "Catalog", lang), onTap: { router.push(.items) })
            }

            // 电力和额度 POWER · 可选
            STSectionHeader(L("电力和额度", "Power and limits", lang), right: L("POWER · 可选", "POWER · OPTIONAL", lang))
            STList {
                STListRow(label: L("本月电力（总额度）", "Monthly power (total)", lang), small: summary.powerSmall,
                          value: summary.powerValue, onTap: { router.present(.power) })
                STListRow(label: L("按店定额度", "Limits by shop", lang), small: summary.limitsSmall,
                          value: summary.limitsValue, onTap: openLimits)
                STListRow(label: L("固定账单", "Fixed bills", lang), small: summary.billsSmall,
                          value: summary.billsValue, onTap: { router.push(.bills) })
            }

            // 账本 LEDGER（`.compact` 紧凑行距）
            STSectionHeader(L("账本", "Ledger", lang), right: "LEDGER")
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .named(Self.contentSpace)).minY
                } action: { y in
                    ledgerY = y
                    if wantsLedger && y > 0 { scrollToLedger() }
                }
                // onGeometryChange 套在外面会把组件自带的外边距（stDefaultMargin）挡住：照 .sec { margin: 20px 0 8px } 再给一次
                .stMargin(top: 20, bottom: 8)
            STList(compact: true) {
                STListRow(label: L("结账日 · 一个月从几号开始", "Month starts on", lang), small: summary.periodSmall,
                          value: summary.periodValue, onTap: { router.present(.period) })
                STListRow(label: summary.shopsLabel,
                          small: L("开新店、改名、合并、关店、排顺序；关店不删小票", "Open, rename, merge, close, reorder; closing keeps receipts", lang),
                          value: summary.shopsValue, onTap: { router.push(.shops) })
                STListRow(label: summary.currencyLabel, small: summary.currencySmall,
                          value: summary.currencyValue, onTap: { showCurrency = true })
                STListRow(label: L("小票带位置", "Location on receipts", lang),
                          small: L("记的时候顺手存一下；坐标只存在手机里，线上的不存", "Saved as you log; coordinates stay on this phone; not for online", lang),
                          toggle: toggleBinding(.location))
                STListRow(label: L("补记也盖章", "Late entries get stamps", lang),
                          small: L("小票上标「补记」，不扣不加", "Marked LATE on the receipt, nothing added or taken", lang),
                          toggle: toggleBinding(.lateStamps))
                STListRow(label: L("钱庄 · 进账、借还、金库", "Bank · income, IOUs, vault", lang), small: summary.bankSmall,
                          value: summary.bankValue, onTap: { router.push(.bank(.income)) })
                // 掌柜联网（F1）：稿图没有这一行；放在掌柜的规则上面，和它挨着（都是掌柜的事），样子照「小票带位置」的开关行
                // 第三轮（F9-61，S4）：只在真的联网时显示成开；同意了没订阅显示成关、点了去订阅页（`SettingsConsentRow`）
                SettingsConsentRow(lang: lang, consent: consent, onFlip: flipConsent)
                STListRow(label: L("掌柜的规则 · 商家 → 店", "Keeper's rules · place → shop", lang), small: summary.rulesSmall,
                          value: summary.rulesValue, onTap: { router.push(.rules) })
                STListRow(label: L("回执 · 最近 \(SettingsCopy.historyVisibleLimit) 条改动", "History · last \(SettingsCopy.historyVisibleLimit) changes", lang),
                          small: L("掌柜做的、我做的、自动的 · 每条都能撤销", "By the Keeper, by me, automatic · each can be undone", lang),
                          value: summary.historyValue, onTap: { router.push(.history) })
                STListRow(label: L("导出 / 备份", "Export / backup", lang), value: "CSV · JSON",
                          onTap: { router.present(.exportBackup) })
                STListRow(label: RestoreBackupCopy.title(lang), onTap: { router.push(.restoreBackup) })   // POST-1.0 4.1 过渡版：页面与逻辑都在 `RestoreBackupPage` / `RestoreBackupModel`
                STListRow(label: L("新手引导 · 再看一遍", "Guide · watch again", lang),
                          small: L("开街 · 记第一笔 · 收摊 · 要不要通电", "Open street · first receipt · close up · power?", lang),
                          value: summary.guideValue, onTap: { router.startOnboarding(at: .start, returningTo: router.channel) })   // F10-75：走完 / 跳过回设置
                STListRow(label: L("主屏小组件", "Home screen widgets", lang),
                          small: L("今天 · 记一笔 · 街 · 钱庄 · 本月已花 · 锁屏；不开 App 也看得见今天几张、收摊了没",   // 稿 a6a78010 加了本月已花小组件，这行跟着数
                                   "Today · Log · Street · Bank · Spent · lock screen; see today without opening the app", lang),
                          value: summary.widgetsValue, onTap: { router.push(.widgetsGallery(page: 0)) })   // 0 = 69 第一页（W 的页码；原来写成 1 进的是 70，R1 发现）
                STListRow(label: ShortcutsGuideCopy.settingsLabel(lang: lang), small: ShortcutsGuideCopy.settingsSmall(lang: lang),
                          value: summary.shortcutsValue, onTap: { router.push(.shortcutsGuide(.scan)) })
                STListRow(label: L("关于 Smart Tally", "About Smart Tally", lang), small: summary.aboutSmall,
                          value: summary.aboutValue, onTap: { router.push(.about) })
            }
        }
        .coordinateSpace(.named(Self.contentSpace))
    }

    private static let contentSpace = "u7.settings.content"

    /// 22:00 那一行的小字：稿图原句；通知权限被拒了就换成一句提醒（不然开着也不会响）。
    private var reminderSmall: String {
        if notificationsDenied && toggles[.closeReminder] == true {
            return L("通知没开 · 去系统设置里打开才会响", "Notifications are off · turn them on in Settings to hear it", lang)
        }
        return L("每天一条，当天收过就不发 · 点开看锁屏上长什么样", "One a day, skipped once you've closed · tap to see it on the lock screen", lang)
    }

    // MARK: - 动作

    private func toggleBinding(_ t: SettingsToggle) -> Binding<Bool> {
        Binding(get: { toggles[t] ?? t.isOn }, set: { on in
            toggles[t] = on
            t.set(on, context: context)
            if t == .closeReminder && on { askNotificationPermission() }
        })
    }

    /// 掌柜联网拨了开关（F8-35 / F9-61，`SettingsConsentToggle.handleFlip`）：真的在联网时拨到关 = 撤回同意；没同意过往开拨 = 回掌柜频道
    /// 摆同意卡；同意过、只差订阅 = 出订阅页。视图只留同意的镜像，拨完按存储重读（同意卡那一路不在这一页上答）。
    private func flipConsent(_ on: Bool) {
        SettingsConsentToggle.handleFlip(to: on, entitled: SubscriptionCenter.shared.snapshot.cloudEntitled,
                                         router: router, context: context)
        consent = AssistantConsentStore.current
    }

    /// 打开 22:00 提醒：要通知权限；给了就再发一次 `settingsChanged`，让 NotificationEngine 按有权限的状态重排。
    private func askNotificationPermission() {
        Task { @MainActor in
            let granted = await NotificationEngine.requestAuthorization()
            if granted { StreetEvents.post(.settingsChanged(key: SettingsToggle.closeReminder.storageKey), context: context) }
            await refreshNotificationStatus()
        }
    }

    private func refreshNotificationStatus() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        notificationsDenied = status == .denied
    }

    /// 「账本」节头停在滚动窗顶下面 `ledgerTopGap`（16b 的样子）。
    private func scrollToLedger() {
        position.scrollTo(y: max(0, ledgerY - Self.ledgerTopGap))
    }

    /// 按店定额度 → 定了额度的那家店的店页（稿 data-go 13-shop-budget）；一家都没定 → 店的管理。
    private func openLimits() {
        if let id = summary.limitTargetShopID { router.push(.shop(id)) } else { router.push(.shops) }
    }

    private func refresh() {
        summary = SettingsSummary.make(SettingsFacts.collect(context: context, lang: lang), lang: lang)
        toggles = SettingsToggle.snapshot()
        consent = AssistantConsentStore.current
    }
}
