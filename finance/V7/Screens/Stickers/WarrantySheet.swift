//
//  WarrantySheet.swift
//  finance · v7 屏幕组 U10 —— 68 一件东西的保修（保修柜页托管的弹层；新登记一件也是它）
//
//  组装照 screens.html 68-warranty-item：sheet(title「洗衣机 · Bosch」, sub「房子铺 · 2025.01.14 · £449.00 · 小票 No.0133 · 还有 51 天过保」)
//    → fields.tight（BOUGHT〔改〕/ UNTIL · 还有 N 天〔改〕/ SERIAL〔改〕/ PHOTO 发票照片 · 1 张〔看〕）
//    → filters（保几年：1 / 2 / 3 / 5 年 / 自己填）→ list（到期前一个月提一句 · 那天掌柜在街上贴纸条 · 开关）
//    → btrow（取消 / 保存）→ foot（橙「坏了修过 · 记一笔」· 过保了 · 收起来）。
//  做法：
//  · 按「保存」之前只改草稿（`WarrantyDraft`），不碰库；保存走 `StickerEngine.updateWarranty`（只传变了的格；什么都没变 = 直接关）。
//  · BOUGHT / UNTIL〔改〕/「自己填」：就地展开系统日历（同 40 屏「更早 · 选个日期」），展开时暂时收起芯片和开关那两行（不然面板比屏幕高）；
//    芯片 = 买的日子 + N 年（`StickerEngine.until`），改买的日子时亮着的芯片跟着挪。
//  · SERIAL：点了就地输入（系统键盘，U2 的 `ReceiptTextField`），可不填。
//  · PHOTO：有照片〔看〕→ 全屏看（换一张 / 不要了）；没有〔拍〕（相机，模拟器没有就不摆）〔选〕（`PhotosPicker`）。
//    选好就存进 `PhotoStore`（Documents/Photos），按「保存」才写进这一件；取消 / 没用上的这一趟新存的照片删掉，原来那张不删（撤销要用）。
//  · 底下：「坏了修过 · 记一笔」→ 收弹层 + push 06 进店（原来那家店、备注「洗衣机维修」，金额自己填）；
//    「过保了 · 收起来」→ `archiveWarranty`；「删除」（简报要的橙色删除，稿图没画 ⇒ 接在 foot 末尾）→ 按钮行换成「算了 / 删掉」再确认一次 → `deleteWarranty`；
//    过保收着的那件：foot 换成「放回保修柜」（保到的日子还没过才给）· 删除。
//  · 新登记一件（67 右上 ＋ / dock）：多 NAME、PRICE 两格，按钮「登记」→ `addWarranty`；没有 foot。
//  每一下写入都是可撤销的回执（E6）。
//

import SwiftUI
import SwiftData
import PhotosUI
import UIKit

struct WarrantySheet: View {
    let target: WarrantyLocalSheet
    var close: () -> Void

    @Environment(\.modelContext) private var context

    init(target: WarrantyLocalSheet, close: @escaping () -> Void) {
        self.target = target
        self.close = close
    }

    var body: some View {
        switch target {
        case .new:
            WarrantySheetBody(item: nil, linked: nil, close: close)
        case .item(let id):
            if let item = StickerEngine.warranty(id: id, context: context) {
                WarrantySheetBody(item: item, linked: WarrantyLinkedReceipt.find(item, context: context), close: close)
            } else {
                StickerGoneSheet(close: close)
            }
        }
    }
}

enum WarrantyDateField: Hashable { case bought, until }

/// 贴「保」来的那件指回的小票（副标题的小票号 + RECEIPT 一行）。
struct WarrantyLinkedReceipt: Equatable {
    let id: UUID
    /// 小票号（U2 `ReceiptRules.receiptNumber`：整本账按时间排第几张）。
    let number: Int
    /// 「No.0521 · Nando's £24.50」。
    let line: String

    static func find(_ item: WarrantyItem, context: ModelContext) -> WarrantyLinkedReceipt? {
        guard let id = item.transactionID, let tx = StickerEngine.receipt(id, context: context) else { return nil }
        let number = ReceiptRules.receiptNumber(of: tx, context: context)
        let money = (tx.amount < 0 ? "+" : "") + StickerFormat.exact(abs(tx.amount), tx.currencyCode)
        return WarrantyLinkedReceipt(id: id, number: number, line: ReceiptFormat.receiptNo(number) + " · \(tx.merchant) \(money)")
    }
}

private struct WarrantySheetBody: View {
    /// 写的时候用；画的时候只读 `snap`（删掉之后弹层滑下去那 220ms 还会画，别去碰已经删掉的模型）。
    let item: WarrantyItem?
    let snap: WarrantySnapshot?
    let linked: WarrantyLinkedReceipt?
    var close: () -> Void

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context

    @State private var draft: WarrantyDraft
    @State private var picking: WarrantyDateField?
    @State private var confirmDelete = false
    @State private var failed: String?
    /// 这一趟新存进 PhotoStore 的照片（没用上的关的时候删掉）。
    @State private var staged: [String] = []

    init(item: WarrantyItem?, linked: WarrantyLinkedReceipt?, close: @escaping () -> Void) {
        self.item = item
        self.snap = item.map { WarrantySnapshot($0) }
        self.linked = linked
        self.close = close
        let base = item.map { WarrantyDraft($0) } ?? WarrantyDraft.blank()
        // AI 接口批 C3：掌柜带来的预填（`propose_warranty`，取走即清；按「登记 / 保存 / 删掉」才写）。
        let pre = AssistantPagePrefill.takeWarranty(itemID: item?.id)
        _draft = State(initialValue: pre?.fields.map { AssistantPagePrefill.apply($0, to: base) } ?? base)
        if pre?.delete == true { _confirmDelete = State(initialValue: true) }
    }

    var body: some View {
        let lang = AppLanguage.current
        let now = StreetClock.now()
        STBottomSheet(title: title(lang), sub: sub(lang, now: now)) {
            StickerFailLine(text: failed ?? (draft.datesValid ? nil : StickerCopy.badDates(lang)))
            WarrantyFields(draft: $draft, picking: $picking, staged: $staged, isNew: item == nil, lang: lang, now: now,
                           source: linked?.line, onOpenSource: openSource)
            if let picking {
                WarrantyDatePicker(draft: $draft, field: picking, lang: lang, now: now)
            } else {
                WarrantyYearsChips(draft: $draft, picking: $picking, lang: lang)
                STList {
                    STListRow(label: StickerCopy.nudgeLabel(lang),
                              small: StickerCopy.nudgeSmall(on: draft.remind, until: draft.until, lang: lang),
                              toggle: $draft.remind)
                }
            }
            if confirmDelete {
                STNote(StickerCopy.deleteWarning(linked: snap?.transactionID != nil, lang: lang), center: true, color: ST.Color.orange)
            }
            STButtonRow { buttons(lang) }
            if snap != nil && !confirmDelete {
                STSheetFoot(parts: footParts(lang, now: now))
            }
        }
    }

    // MARK: 字

    private func title(_ lang: String) -> String {
        snap?.name ?? StickerCopy.newTitle(lang)
    }

    private func sub(_ lang: String, now: Date) -> String {
        guard let snap else { return StickerCopy.newSub(lang) }
        return StickerCopy.itemSub(shop: snap.shopName, boughtOn: snap.boughtOn, price: snap.price, currency: snap.currencyCode,
                                   receiptNo: linked?.number, until: snap.until, archivedAt: snap.archivedAt, now: now, lang: lang)
    }

    /// 点来源小票（简报「来源小票 · 有则一行 → .receipt」）：收弹层（没保存的改动不要了），进 14。
    private func openSource() {
        guard let id = linked?.id else { return }
        cancel()
        router.push(.receipt(id))
    }

    // MARK: 按钮 / 底下那行

    @ViewBuilder private func buttons(_ lang: String) -> some View {
        if confirmDelete {
            STButton(StickerCopy.deleteKeep(lang), style: .paper, small: true, expand: true) { confirmDelete = false }
            STButton(StickerCopy.deleteConfirm(lang), icon: "x", style: .orange, small: true, expand: true) { delete() }
        } else if item == nil {
            let ok = draft.datesValid && !draft.trimmedName.isEmpty
            STButton(StickerCopy.cancel(lang), style: .paper, small: true, expand: true) { cancel() }
            STButton(ok ? StickerCopy.register(lang) : (draft.trimmedName.isEmpty ? StickerCopy.needName(lang) : StickerCopy.register(lang)),
                     icon: ok ? "plus" : nil, style: ok ? .lime : .dim, small: true, expand: true) { save() }
        } else {
            STButton(StickerCopy.cancel(lang), style: .paper, small: true, expand: true) { cancel() }
            STButton(StickerCopy.save(lang), icon: draft.datesValid ? "check" : nil, style: draft.datesValid ? .lime : .dim,
                     small: true, expand: true) { save() }
        }
    }

    private func footParts(_ lang: String, now: Date) -> [STSheetFootPart] {
        guard let snap else { return [] }
        if snap.archivedAt != nil {
            var parts: [STSheetFootPart] = []
            // 同 `StickerEngine.canUnarchive`：保到的日子还没过才给放回去。
            if snap.until > now {
                parts.append(.init(id: "back", text: StickerCopy.putBack(lang), orange: false) { putBack() })
            }
            parts.append(.init(id: "delete", text: StickerCopy.delete(lang), orange: true) { confirmDelete = true })
            return parts
        }
        return [.init(id: "repair", text: StickerCopy.repair(lang), orange: true) { repair() },
                .init(id: "away", text: StickerCopy.putAway(lang), orange: false) { putAway() },
                .init(id: "delete", text: StickerCopy.delete(lang), orange: true) { confirmDelete = true }]
    }

    // MARK: 写

    private func save() {
        guard draft.datesValid else { failed = StickerCopy.badDates(); return }
        do {
            try WarrantyWriter.save(draft, item: item, context: context)
            finish()
        } catch StickerEngine.Refusal.invalidDate {
            failed = StickerCopy.badDates()
        } catch StickerEngine.Refusal.emptyName {
            failed = StickerCopy.needName()
        } catch {
            failed = StickerCopy.paperJam()
        }
    }

    private func putAway() {
        guard let item else { return }
        write { try StickerEngine.archiveWarranty(item, context: context) }
    }

    private func putBack() {
        guard let item else { return }
        write { try StickerEngine.unarchiveWarranty(item, context: context) }
    }

    private func delete() {
        guard let item else { return }
        write { try StickerEngine.deleteWarranty(item, context: context) }
    }

    /// 「坏了修过 · 记一笔」：收弹层，进原来那家店记一笔（备注「洗衣机维修」，金额自己填）。
    private func repair() {
        guard let snap else { return }
        let lang = AppLanguage.current
        let shop = snap.shopName.flatMap { ShopNaming.resolve($0, context: context) }
        let d = ReceiptDraft(shopID: shop?.id, currencyCode: snap.currencyCode ?? StreetSettings.homeCurrency,
                             date: StreetClock.now(), note: StickerCopy.repairNote(snap.name, lang: lang),
                             source: ReceiptSource.manual, shopName: snap.shopName)
        cancel()
        router.push(.shopPay(shopID: shop?.id, draft: d))
    }

    private func write(_ body: () throws -> ChangeRecord) {
        do {
            _ = try body()
            finish()
        } catch StickerEngine.Refusal.unchanged {
            finish()
        } catch {
            failed = StickerCopy.paperJam()
        }
    }

    /// 写好了：这一趟新存、最后没用上的照片删掉，关弹层。
    private func finish() {
        for name in staged where name != draft.photoFileName { PhotoStore.delete(name) }
        staged = []
        close()
    }

    /// 取消：这一趟新存的照片都没用上（原来那张不在 staged 里，不删）。
    private func cancel() {
        for name in staged { PhotoStore.delete(name) }
        staged = []
        close()
    }
}

// MARK: - 写（从弹层里拆出来，单测直接调）

enum WarrantyWriter {
    enum Outcome: Equatable { case saved, unchanged }

    /// 68「保存」/ 新登记「登记」：改的那件只传变了的格（`.keep` 的不动）；什么都没变 = `.unchanged`（不记回执）。
    @discardableResult
    static func save(_ draft: WarrantyDraft, item: WarrantyItem?, context: ModelContext) throws -> Outcome {
        guard let item else {
            guard !draft.trimmedName.isEmpty else { throw StickerEngine.Refusal.emptyName }
            try StickerEngine.addWarranty(name: draft.trimmedName, boughtOn: draft.boughtOn, until: draft.until,
                                          serialNumber: draft.serial, photoFileName: draft.photoFileName,
                                          price: draft.priceValue, currencyCode: StreetSettings.homeCurrency,
                                          remind: draft.remind, context: context)
            return .saved
        }
        let cal = StreetClock.calendar
        let serial = TransactionManager.normalizedNote(draft.serial)
        do {
            try StickerEngine.updateWarranty(
                item,
                boughtOn: cal.isDate(draft.boughtOn, inSameDayAs: item.boughtOn) ? .keep : .set(draft.boughtOn),
                until: cal.isDate(draft.until, inSameDayAs: item.until) ? .keep : .set(draft.until),
                serialNumber: serial == item.serialNumber ? .keep : .set(serial),
                photoFileName: draft.photoFileName == item.photoFileName ? .keep : .set(draft.photoFileName),
                remind: draft.remind, context: context)
            return .saved
        } catch StickerEngine.Refusal.unchanged {
            return .unchanged
        }
    }
}

// MARK: - 字段

private struct WarrantyFields: View {
    @Binding var draft: WarrantyDraft
    @Binding var picking: WarrantyDateField?
    @Binding var staged: [String]
    let isNew: Bool
    let lang: String
    let now: Date
    /// 来源小票那一行（贴「保」来的才有）：「No.0133 · Apple £89.00」。
    var source: String? = nil
    var onOpenSource: () -> Void = {}

    var body: some View {
        STFields(tight: true) {
            if isNew {
                ReceiptTextField(k: "NAME", text: $draft.name, placeholder: StickerCopy.namePlaceholder(lang), tight: true,
                                 autoFocus: !SharedModelContainer.shared.isMockupFixture)
            }
            dateRow(.bought, k: "BOUGHT", value: StickerFormat.long(draft.boughtOn, lang: lang))
            dateRow(.until, k: "UNTIL", value: StickerCopy.untilValue(draft.until, now: now, lang: lang))
            ReceiptTextField(k: "SERIAL", text: $draft.serial, placeholder: StickerCopy.serialPlaceholder(lang),
                             ghost: StickerCopy.edit(lang), tight: true)
            if isNew {
                WarrantyPriceField(text: $draft.price, lang: lang)
            }
            WarrantyPhotoRow(fileName: $draft.photoFileName, staged: $staged, lang: lang)
            if let source {
                Button(action: onOpenSource) {
                    STField(k: "RECEIPT", v: source, tight: true) { STTag(StickerCopy.view(lang), style: .ghost) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(STPressStyle())
                .stTouchTarget()
            }
        }
    }

    private func dateRow(_ field: WarrantyDateField, k: String, value: String) -> some View {
        Button {
            picking = picking == field ? nil : field
        } label: {
            STField(k: k, v: value, tight: true) {
                STTag(picking == field ? StickerCopy.done(lang) : StickerCopy.edit(lang), style: .ghost)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
        .stTouchTarget()          // 字段 40 高（.fields.tight），点按区补到 44（不改样子）
    }
}

/// PRICE（新登记才有）：数字键盘就地输入，主币种，可不填。
private struct WarrantyPriceField: View {
    @Binding var text: String
    let lang: String

    var body: some View {
        STField(k: "PRICE", text: $text, placeholder: StickerCopy.pricePlaceholder(lang), tight: true) {
            STTag(ReceiptFormat.symbol(StreetSettings.homeCurrency) + " " + StreetSettings.homeCurrency, style: .ghost)
        }
        .keyboardType(.numbersAndPunctuation)
        .submitLabel(.done)
    }
}

/// PHOTO 一行：有照片〔看〕；没有〔拍〕〔选〕。
private struct WarrantyPhotoRow: View {
    @Binding var fileName: String?
    @Binding var staged: [String]
    let lang: String

    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var showViewer = false

    var body: some View {
        let has = fileName.map(PhotoStore.exists) ?? false
        Group {
            if has {
                Button { showViewer = true } label: {
                    STField(k: "PHOTO", v: StickerCopy.photoValue(lang), tight: true) {
                        STTag(StickerCopy.view(lang), style: .ghost)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(STPressStyle())
                .stTouchTarget()
            } else {
                STField(k: "PHOTO", v: nil, placeholder: StickerCopy.photoPlaceholder(lang), tight: true) {
                    HStack(spacing: 4) {
                        if WarrantyCameraPicker.isAvailable {
                            Button { showCamera = true } label: { STTag(StickerCopy.snap(lang), style: .ghost) }
                                .buttonStyle(STPressStyle())
                                .stTouchTarget()
                        }
                        PhotosPicker(selection: $pickerItem, matching: .images) {
                            STTag(StickerCopy.pick(lang), style: .ghost)
                        }
                        .buttonStyle(STPressStyle())
                        .stTouchTarget()
                    }
                }
            }
        }
        .onChange(of: pickerItem) { _, item in load(item) }
        .fullScreenCover(isPresented: $showCamera) {
            WarrantyCameraPicker { image in if let image { store(image) } }
                .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showViewer) {
            WarrantyPhotoViewer(fileName: fileName ?? "", lang: lang,
                                onRemove: { fileName = nil },
                                onReplace: { store($0) })
        }
    }

    private func load(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task { @MainActor in
            if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                store(image)
            }
            pickerItem = nil
        }
    }

    private func store(_ image: UIImage) {
        guard let name = try? PhotoStore.save(image) else { return }
        staged.append(name)
        fileName = name
    }
}

// MARK: - 日历 / 芯片 / foot

private struct WarrantyDatePicker: View {
    @Binding var draft: WarrantyDraft
    let field: WarrantyDateField
    let lang: String
    let now: Date

    var body: some View {
        DatePicker("", selection: binding, in: range, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .labelsHidden()
            .tint(ST.Color.limeText)
            .environment(\.locale, appLocale(lang))
            .stDefaultMargin(top: 8)
    }

    private var binding: Binding<Date> {
        switch field {
        case .bought: return Binding(get: { draft.boughtOn }, set: { draft.setBought($0) })
        case .until: return Binding(get: { draft.until }, set: { draft.until = $0 })
        }
    }

    /// 买的日子不晚于今天；保到的日子不早于买的那天。
    private var range: ClosedRange<Date> {
        switch field {
        case .bought: return Date.distantPast...max(now, draft.boughtOn)
        case .until: return StreetClock.startOfDay(draft.boughtOn)...Date.distantFuture
        }
    }
}

private struct WarrantyYearsChips: View {
    @Binding var draft: WarrantyDraft
    @Binding var picking: WarrantyDateField?
    let lang: String

    var body: some View {
        let items: [STFilterItem] = [.label(StickerCopy.yearsLabel(lang))]
            + WarrantyDraft.yearChips.map { STFilterItem.chip(StickerCopy.yearsChip($0, lang: lang), id: "y\($0)") }
            + [.chip(StickerCopy.customChip(lang), id: "custom")]
        let selected = draft.yearsChip.map { "y\($0)" } ?? "custom"
        STFilters(items: items, selected: [selected]) { item in
            if item.id == "custom" {
                picking = .until
            } else if let n = Int(item.id.dropFirst()) {
                draft.setYears(n)
            }
        }
    }
}


// MARK: - 相机 / 看照片

/// 拍一张（`UIImagePickerController` 的相机；模拟器没有相机就不摆这颗）。
struct WarrantyCameraPicker: UIViewControllerRepresentable {
    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var onDone: (UIImage?) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let vc = UIImagePickerController()
        vc.sourceType = .camera
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: WarrantyCameraPicker
        init(_ parent: WarrantyCameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            parent.onDone(info[.originalImage] as? UIImage)
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.onDone(nil)
            parent.dismiss()
        }
    }
}

/// 全屏看发票照片：换一张（`PhotosPicker`）/ 不要了 / 好。
private struct WarrantyPhotoViewer: View {
    let fileName: String
    let lang: String
    var onRemove: () -> Void
    var onReplace: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pickerItem: PhotosPickerItem?

    var body: some View {
        VStack(spacing: 16) {
            if let image = PhotoStore.load(fileName) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer()
            }
            HStack(spacing: 10) {
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    STButton(L("换一张", "Replace", lang), style: .paper, small: true, expand: true).label
                }
                .buttonStyle(STPressStyle())
                STButton(L("不要了", "Remove", lang), style: .danger, small: true, expand: true) {
                    onRemove()
                    dismiss()
                }
                STButton(StickerCopy.done(lang), style: .lime, small: true, expand: true) { dismiss() }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(ST.Color.black.ignoresSafeArea())
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { @MainActor in
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    onReplace(image)
                }
                pickerItem = nil
                dismiss()
            }
        }
    }
}
