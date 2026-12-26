//
//  SheetDestinations.swift
//  finance · v7 导航壳（P1-N 建骨架）
//
//  ⚠️ **这份由总控维护**：`STSheet → View`（视图本身是一张 `STBottomSheet`；暗幕、从底部滑入、点暗幕关由壳的 `STSheetHost` 管）。
//     屏幕组在 NOTES 里给出构造语句，总控合流时接进来（占位页 Placeholders.swift 已于 2026-11-09 全部接完后删除）。屏幕组⛔ 不直接改这份。
//  关弹层：`router.dismissSheet()`；33 选店的结果：`router.deliverShopPick(id, for: purpose)`。
//

import SwiftUI

enum SheetDestinations {

    @MainActor @ViewBuilder
    static func view(for sheet: STSheet) -> some View {
        switch sheet {
        case .limit(let id):    LimitSheet(shopID: id)                          // U5：41
        case .rename(let id):   RenameSheet(shopID: id)                         // U5：32
        case .pickShop(let p):  PickShopSheet(purpose: p)                       // U5：33
        case .closeShop(let id): CloseShopSheet(shopID: id)                     // U5：34
        case .billDay(let id):  BillDaySheet(billID: id)                  // U7（总控 11-09 接）35
        case .deleteBill(let id): DeleteBillSheet(id)                           // U9：38
        case .note(let id):     NoteSheet(receiptID: id)                        // U2：39
        case .time(let id):     TimeSheet(receiptID: id)                        // U2：40
        case .vaultSave(let goalID, let withdraw): VaultSaveSheet(goalID: goalID, withdraw: withdraw)   // U8：44
        case .incomeAdd:        IncomeAddSheet()                                // U8：45
        case .newGoal:          NewGoalSheet()                                  // U8：46
        case .deleteEntry(let id): DeleteEntrySheet(id)                          // U2：47
        case .dueBill(let id):  DueBillSheet(id)                               // U9：50
        case .pickEntryShop(let id): PickEntryShopSheet(receiptID: id)            // U2：58
        case .amount(let id):   AmountSheet(receiptID: id)                      // U2：60
        case .power:            PowerSheet()                              // U7（总控 11-09 接）61
        case .period:           PeriodSheet()                             // U7（总控 11-09 接）62
        case .tags(let id):     TagsSheet(receiptID: id)                        // U2：64
        case .taxExport(let year): TaxExportSheet(taxYear: year)                 // U10：66
        case .exportBackup:     ExportBackupSheet()                       // U7（总控 11-09 接）16b
        case .keeperConfirm(let p): KeeperConfirmSheet(proposal: p)               // U6：掌柜确认小票
        case .reorderShops:     ReorderShopsSheet()                             // U5：36
        }
    }
}
