//
//  ReceiptPhotoRow.swift
//  finance · v7 屏幕组 U2 · A6 一张小票的 PHOTO 一行（1.1：小票也能拍 / 加一张照片）
//
//  位置：小票页 `STFields(tight:)` 里 NOTE 之后、TAGS 之前，所有小票都有（别人付的 AA、钱庄的行、补记的一页一个样子）。
//  样子和行为就是 C9 保修页那一行（共用部件 `PhotoAttachRow` / `PhotoAttachViewer` / `PhotoAttachCamera`，`Screens/Photos/PhotoAttach.swift`）：
//  没照片 = 灰字「还没有 · 拍一张或选一张」+〔拍〕〔选〕（模拟器没有相机就不摆〔拍〕）；有照片 =「小票照片 · 1 张」+〔看〕→ C10 全屏看（换一张 / 不要了 / 好）。
//  相机、选图、全屏看的状态全在共用部件里，这里一个都不摊进 `ReceiptPage`（免得把页面的类型深度撑深）。
//
//  写库：照 A6 别的「改」的规矩，**当场写 + 记一条能撤销的回执**，不再问一次（拍好 / 选好 / 换一张 → `ReceiptWriter.editPhoto(to: 新文件名)`；
//  「不要了」→ `editPhoto(to: nil)`）。不发章。掌柜那一句不变；写不进去（账本打不开、存不下去）= 刚存的那张文件当场删（只删这一趟新存的，
//  原来那张不删）+ 掌柜那一句换成现成的「出票口卡纸了，再来一次」（`ReceiptCopy.paperJam`，降级时是「账本现在打不开，什么都没写。」）。
//  换 / 去掉时旧照片文件**不删**（撤销要拿得回来）。
//

import SwiftUI
import SwiftData

struct ReceiptPhotoRow: View {
    /// 这一行现在指着哪张（库里 `Transaction.photoFileName`；文件不在就当没有）。由页面传值，让页面的撤销钮等跟着一起刷新。
    let fileName: String?
    let receiptID: UUID
    /// 掌柜那一句的失败位（`ReceiptPage.failed`）：写成功清掉，写不进去放那一句。
    @Binding var failed: String?

    @Environment(\.modelContext) private var context

    var body: some View {
        PhotoAttachRow(fileName: fileName, valueText: ReceiptCopy.photoValue(), lang: AppLanguage.current,
                       onReplace: { save($0) }, onRemove: { save(nil) },
                       onSaveFailed: { failed = ReceiptCopy.paperJam })
    }

    private func save(_ photo: String?) {
        failed = Self.commit(photo, receiptID: receiptID, context: context)
    }

    /// 把「这张小票的照片」写成 `photo`（nil = 去掉）。返回 nil = 写成了（或本来就是这张）；否则是要放在掌柜那一句的失败话。
    /// 失败时 `photo`（这一趟刚存进 `PhotoStore` 的那张）当场删掉；库里原来那张不动。
    @MainActor static func commit(_ photo: String?, receiptID: UUID, context: ModelContext) -> String? {
        guard let tx = ReceiptRules.transaction(receiptID, context: context) else {
            if let photo { PhotoStore.delete(photo) }
            return ReceiptCopy.paperJam
        }
        do {
            try ReceiptWriter.editPhoto(tx, to: photo, context: context)
            return nil
        } catch {
            if let photo { PhotoStore.delete(photo) }
            return ReceiptCopy.paperJam
        }
    }
}
