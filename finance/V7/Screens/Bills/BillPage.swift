//
//  BillPage.swift
//  finance · v7 屏幕组 U9（固定账单）—— 28 改一条（路由 `.bill(id)`）· 新建态「加一条」（`.bill(BillPage.newID)`）
//
//  screens.html BILL_PAGE：‹ 固定账单 ·「房租」→ 店招「BILL · 固定账单 / 房子」（margin-top −4）→ 字段：
//  NAME 房租〔改〕/ AMOUNT £1,200.00〔改〕/ DAY 每月 6 号 · 下一张 12.06〔改日期〕/ SHOP 房子铺〔换店〕/ NOTE 房东 · 自动缴〔改〕
//  → 两个开关：到日子自动打小票（开）· 算进电力（关）→ 掌柜「从 08.06 起打过 4 张，都在房子铺里。…」→「停掉」「保存」
//  → 橙字「删除这条（已打的小票不删）」。
//  去路（UI-SPEC §3.12 / §3.13）：NAME → 32 同款改名、AMOUNT → 41 同款金额层、NOTE → 39 同款备注（这三张本页自己托着，见 BillSheets.swift）；
//  「改日期」→ 35 `.billDay(billID:)`（U7）；「换店」→ 33 `.pickShop(.bill(billID:))`（U5，选完 `router.shopPick` 回来）；
//  「删除」→ 38 `.deleteBill`；「停掉」/「保存」→ 27。
//  写入：每张弹层「改好」/ 开关一拨就落库（一条回执、可撤销 —— `BillActions` → `BillsEngine.update`），所以「保存」只是回 27；
//  35（U7）也是确认即写，这样整页一个口径，不会出现「日子已经改了、名字没存」的半截。
//  停掉的那条：「停掉」换成「再开」（`BillsEngine.resume`，停着那几期不补）。
//  停掉的**固定进账**、而同来源同一天已经有一条在跑的（再开就会每月进两次）：掌柜那一句换成进账档撞上时那一句、「再开」变灰（`.dim`、不带图标）、
//  底下多一行「去改那一条」（同 195 的那一行，点了推 28 去改在跑的那一条）。判据 `BillsEngine.resumeClash`；引擎的 `resume` 也守着（`Refusal.duplicateFixedIncome`）。
//  新建态（27 的 ＋ /「加一条」）：同一页、全是占位字，改的都是本页的草稿；底下「取消」「加上」（`BillsEngine.add`，齐了才亮）。
//  新建态店招下面一排两档开关「账单｜进账」（稿图 192–196，R6A）：账单档 = 上面这一页原样；进账档 = 只设一条固定进账的日程、
//  现在不记账（`BillActions.addIncome`；整块在 `BillIncomeDraft.swift`）。两份草稿各记各的（`BillNewDrafts`）。
//  固定进账（27「工资」那行进来）：SHOP 是「钱庄 · 工资」不给换店、没有「算进电力」（进账不算电力）。
//

import SwiftUI
import SwiftData

struct BillPage: View {

    /// 「加一条」= 空的 28：`STRoute.bill(UUID)` 只收 id，没有新建档（契约 §3），用全 0 的 id 当「新的」。
    static let newID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    let billID: UUID

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    /// 新建态的两份草稿 + 现在在哪一档（改一条那一页用不到它们）。
    @State private var drafts = BillNewDrafts()
    @State private var local: BillLocalSheet? = BillLocalSheet.launchSheet
    /// 关的时候 `local` 已经是 nil，滑下去那 220ms 还得画它（同壳的 `lastSheet`）。
    @State private var lastLocal: BillLocalSheet? = BillLocalSheet.launchSheet
    @State private var failed: String?
    @State private var tick = 0
    /// AI 接口批 C3：掌柜带来的「改一条」新值（只给一进来就弹的那张小弹层当初值；那张关掉就清，之后照常读库）。
    @State private var proposed: AssistantPagePrefill.BillEdit?
    /// 稿图屏（实拍夹具）放的进账档预置只取一次。
    @State private var presetTaken = false

    init(_ billID: UUID) {
        self.billID = billID
        // AI 接口批 C3：掌柜带来的预填（`propose_bill(add | edit)`，取走即清；只填格子，按「加上」/「改好」才写）。
        if let p = AssistantPagePrefill.takeBill(billID: billID, isNew: billID == Self.newID) {
            if let d = p.draft { _drafts = State(initialValue: BillNewDrafts(bill: d)) }
            if let e = p.edit {
                _proposed = State(initialValue: e)
                _local = State(initialValue: e.sheet)
                _lastLocal = State(initialValue: e.sheet)
            }
        }
    }

    private var isNew: Bool { billID == Self.newID }

    /// 账单档那份草稿（原来的 `draft`）。
    private var draft: BillDraft {
        get { drafts.bill }
        nonmutating set { drafts.bill = newValue }
    }
    private var incomeMode: Bool { isNew && drafts.mode == .income }
    /// 切档：两份草稿都留着；卡纸句不带到另一档。
    private var modeBinding: Binding<BillNewMode> {
        Binding(get: { drafts.mode }, set: { drafts.mode = $0; failed = nil })
    }

    var body: some View {
        let _ = tick
        let form = currentForm()
        STPage(full: true) {
            STBackHeader(back: BillCopy.backLabel(path: router.path, channel: router.channel, billID: billID,
                                                  revealed: router.backLabelChannel),
                         title: form?.title ?? BillCopy.pageTitle(), onBack: { router.pop() })
            if incomeMode {
                incomeContent()
            } else if let form {
                content(form)
            } else {
                STNote(BillCopy.goneLine())
            }
        }
        .overlay { localSheets(form) }
        .onChange(of: local) { _, s in if let s { lastLocal = s } else { proposed = nil } }
        .onChange(of: router.shopPick) { _, _ in consumeShopPick() }
        .onAppear(perform: takeMockupPreset)
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: RunLoop.main)) { _ in
            tick &+= 1
        }
    }

    private func currentForm() -> BillForm? {
        if isNew { return BillForm.draft(draft, context: context) }
        return BillsEngine.bill(id: billID, context: context).map { BillForm.load($0, context: context) }
    }

    // MARK: - 页面

    @ViewBuilder private func content(_ form: BillForm) -> some View {
        // 店招（稿里 `<div style="margin-top:-4px">`；inline-flex，不铺满）。点它 = 换店（同 SHOP〔换店〕）。
        HStack(spacing: 0) {
            Button { if form.shopChangeable { pickShop() } } label: {
                STShopSign(icon: form.signIcon, name: form.signName, small: form.signSmall)
            }
            .buttonStyle(STPressStyle())
            .disabled(!form.shopChangeable)
            Spacer(minLength: 0)
        }
        .stMargin(top: -4)
        if form.isNew { BillNewModeSwitch(mode: modeBinding) }
        STFields {
            field("NAME", form.name, BillCopy.namePlaceholder(), tag: BillCopy.editTag()) { local = .name }
            field("AMOUNT", form.amount, BillCopy.amountPlaceholder(), tag: BillCopy.editTag()) { local = .amount }
            field("DAY", form.day, BillCopy.dayPlaceholder(), tag: BillCopy.dayTag()) {
                if isNew { local = .day } else { router.present(.billDay(billID: billID)) }
            }
            if form.shopChangeable {
                field("SHOP", form.shop, BillCopy.shopPlaceholder(), tag: BillCopy.moveTag()) { pickShop() }
            } else {
                field("SHOP", form.shop, "", tag: nil, action: nil)
            }
            field("NOTE", form.note, BillCopy.notePlaceholder(), tag: BillCopy.editTag()) { local = .note }
        }
        STList {
            STListRow(label: BillCopy.autoLabel(), small: BillCopy.autoSmall(), toggle: autoBinding(form))
            if !form.isIncome {
                STListRow(label: BillCopy.powerLabel(), small: BillCopy.powerSmall(), toggle: powerBinding(form))
            }
        }
        BillKeeperBlock(bubble: failed.map { STStripPart($0) } ?? form.bubble, dup: form.resumeClash,
                        onDuplicate: { router.push(.bill($0)) })
        STButtonRow {
            if form.isNew {
                STButton(BillCopy.cancel(), style: .paper, small: true, expand: true) { router.pop() }
                STButton(BillCopy.add(), icon: form.canAdd ? "check" : nil, style: form.canAdd ? .lime : .dim,
                         small: true, expand: true, action: addBill)
            } else {
                if form.isActive {
                    STButton(BillCopy.pause(), icon: "x", style: .paper, small: true, expand: true, action: stop)
                } else {
                    STButton(BillCopy.resume(), icon: form.resumeClash == nil ? "repeat" : nil,
                             style: form.resumeClash == nil ? .paper : .dim, small: true, expand: true, action: resume)
                }
                STButton(BillCopy.save(), icon: "check", style: .lime, small: true, expand: true) { router.pop() }
            }
        }
        if !form.isNew {
            Button { router.present(.deleteBill(billID)) } label: {
                STNote(BillCopy.deleteLink(), center: true, color: ST.Color.orange)
                    .contentShape(Rectangle())
            }
            .buttonStyle(STPressStyle())
            .stTouchTarget()
            .stMargin(top: 12)
        }
        Color.clear.frame(height: 24)
    }

    /// 新建态的进账档（稿图 193–195）：整块是 `BillIncomeDraftSection` 一个具体类型，这里只喂 form、bindings 和闭包。
    private func incomeContent() -> BillIncomeDraftSection {
        BillIncomeDraftSection(form: BillIncomeForm.load(drafts.income, context: context), mode: modeBinding,
                               auto: $drafts.income.auto, failed: failed,
                               onSource: { drafts.income.source = $0 }, onField: { local = $0 },
                               onDuplicate: { router.push(.bill($0)) }, onCancel: { router.pop() }, onAdd: addIncome)
    }

    /// 稿图屏（`-v7Screen 193…195`）放的预置：进了新建页取走一次（App 正常用永远是 nil，同 `IncomeAddSheet.setUp`）。
    private func takeMockupPreset() {
        guard isNew, !presetTaken else { return }
        presetTaken = true
        if let p = BillMockupPresets.takeNewPage() {
            drafts.mode = p.mode
            drafts.income = p.income
        }
    }

    /// 一个字段：整格可点（触区 ≥ 44：.fld min-height 44），右边灰标签「改」「改日期」「换店」（稿里 tg(…, 'ghost')）。
    private func field(_ k: String, _ v: String?, _ placeholder: String, tag: String?, action: (() -> Void)?) -> some View {
        Button { action?() } label: {
            BillNewField(k: k, v: v, placeholder: placeholder, tag: tag, newPage: isNew)
                .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
        .disabled(action == nil)
    }

    // MARK: - 开关（改一条：一拨就落库；新建态：改草稿）

    private func autoBinding(_ form: BillForm) -> Binding<Bool> {
        Binding(get: { form.auto }, set: { on in
            if isNew { draft.auto = on } else { write { try BillActions.setAuto(billID, on, context: context) } }
        })
    }

    private func powerBinding(_ form: BillForm) -> Binding<Bool> {
        Binding(get: { form.countsInPower }, set: { on in
            if isNew { draft.countsInPower = on } else { write { try BillActions.setCountsInPower(billID, on, context: context) } }
        })
    }

    // MARK: - 动作

    private func write(_ body: () throws -> Void) {
        do {
            try body()
            failed = nil
        } catch {
            failed = BillCopy.paperJam()
        }
    }

    private func pickShop() {
        router.present(.pickShop(.bill(billID: isNew ? nil : billID)))
    }

    /// 33 选完回来：改一条 → 落库；新建态 → 草稿记下那家店的规范名。
    private func consumeShopPick() {
        guard let shopID = router.consumeShopPick(for: .bill(billID: isNew ? nil : billID)) else { return }
        if isNew {
            draft.shopName = ShopsEngine.shop(id: shopID, context: context)?.name
        } else {
            write { try BillActions.setShop(billID, shopID: shopID, context: context) }
        }
    }

    private func stop() {
        do {
            try BillActions.stop(billID, context: context)
            router.pop()
        } catch {
            failed = BillCopy.paperJam()
        }
    }

    private func resume() {
        // 再开就撞（同来源同一天已经有一条在跑的）：钮本来就灰，这里兜一道。
        if let bill = BillsEngine.bill(id: billID, context: context), BillsEngine.resumeClash(bill, context: context) != nil { return }
        do {
            try BillActions.resume(billID, context: context)
            router.pop()
        } catch {
            failed = BillCopy.paperJam()
        }
    }

    private func addBill() {
        guard draft.isComplete else { return }
        do {
            try BillActions.add(draft, context: context)
            router.pop()
        } catch {
            failed = BillCopy.paperJam()
        }
    }

    private func addIncome() {
        guard drafts.income.isComplete else { return }
        do {
            try BillActions.addIncome(drafts.income, context: context)
            router.pop()
        } catch {
            failed = BillCopy.paperJam()
        }
    }

    // MARK: - 本页托着的弹层

    private func closeLocal() { local = nil }

    private func localSheets(_ form: BillForm?) -> some View {
        STSheetHost(isPresented: Binding(get: { local != nil }, set: { if !$0 { local = nil } })) {
            if let s = local ?? lastLocal, let form {
                sheet(s, form: form)
            }
        }
        .ignoresSafeArea()
    }

    /// 新建页的进账档开的是进账档那几张（FROM / AMOUNT / DAY / NOTE）；其余照旧。
    @ViewBuilder private func sheet(_ s: BillLocalSheet, form: BillForm) -> some View {
        if incomeMode {
            BillIncomeSheet(sheet: s, draft: $drafts.income, onClose: closeLocal)
        } else {
            billSheet(s, form: form)
        }
    }

    @ViewBuilder private func billSheet(_ s: BillLocalSheet, form: BillForm) -> some View {
        switch s {
        case .name:
            BillTextSheet(title: BillCopy.nameSheetTitle(name: form.isNew ? nil : form.name),
                          sub: BillCopy.nameSheetSub(isNew: form.isNew), key: "NAME", placeholder: BillCopy.namePlaceholder(),
                          ghost: BillCopy.printedGhost(form.printed), required: true, initial: proposed?.name ?? form.name ?? "",
                          onCancel: closeLocal) { text in
                if isNew { draft.name = text } else { try BillActions.rename(billID, to: text, context: context) }
                closeLocal()
            }
        case .amount:
            let bill = isNew ? nil : BillsEngine.bill(id: billID, context: context)
            let code = BillFormat.code(bill?.currency ?? draft.currency)
            BillAmountSheet(title: BillCopy.amountSheetTitle(name: form.isNew ? nil : form.name),
                            sub: BillCopy.amountSheetSub(current: bill.map { BillFormat.exact(abs($0.amount), code) }),
                            currency: code,
                            chips: bill.map { BillsModel.amountChips($0, context: context) } ?? [],
                            initial: proposed?.amount ?? bill.map { abs($0.amount) } ?? draft.amount,
                            onCancel: closeLocal) { value in
                if isNew { draft.amount = value } else { try BillActions.setAmount(billID, value, context: context) }
                closeLocal()
            }
        case .note:
            BillTextSheet(title: BillCopy.noteSheetTitle(name: form.isNew ? nil : form.name), sub: BillCopy.noteSheetSub(),
                          key: "NOTE", placeholder: BillCopy.notePlaceholder(),
                          suggestions: BillsModel.noteSuggestions(context: context), initial: proposed?.note ?? form.note ?? "",
                          onCancel: closeLocal) { text in
                if isNew { draft.note = text } else { try BillActions.setNote(billID, text, context: context) }
                closeLocal()
            }
        case .day:
            BillDraftDaySheet(initial: draft.day, onCancel: closeLocal) { day in
                draft.day = day
                closeLocal()
            }
        case .from:
            EmptyView()   // FROM 只有进账档有
        }
    }
}

// MARK: - 掌柜那一句 + 撞上的那一行

/// 28 改一条那页的掌柜那一句，加上「再开就撞」时紧跟着的一行「去改那一条」（稿里 `.list.golist`，margin-top 10，同 195）。
/// 单独一个具体类型（类型深度纪律：真机栈 1 MB）：`BillPage.content` 里这一处还是一个子视图，没多出 `if`；body 是并列的两个子视图、不外包容器，
/// 页面的竖排（`STFlow`）照常读它们各自的 margin（`BillIncomeDraftSection` 里掌柜那一句 + `duplicateRow` 是同一种写法）。没撞上时只有掌柜那一句。
private struct BillKeeperBlock: View {
    let bubble: STStripPart
    let dup: BillIncomeForm.Dup?
    let onDuplicate: (UUID) -> Void

    var body: some View {
        STKeeperBubble(text: bubble)
        duplicateRow
    }

    @ViewBuilder private var duplicateRow: some View {
        if let dup {
            STList {
                STListRow(label: dup.label, small: dup.small, onTap: { onDuplicate(dup.id) })
            }
            .stMargin(top: 10)
        }
    }
}
