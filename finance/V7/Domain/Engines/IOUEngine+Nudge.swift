//
//  IOUEngine+Nudge.swift
//  finance · v7 引擎（P1-E3 立的口，U8 换的实现）—— 37 屏「催一下 · 发欠条图」
//
//  欠条图 = 设计层的 `STIOUCard(who:amount:what:no:)`（37 屏弹层里那一张）用 `ImageRenderer` 渲成图：
//  · 画布 360 × 460 pt、@3x（E3 占位卡的尺寸，`IOUEngineTests.nudgeImageIsACard` 钉着它，签名与尺寸都不变）；
//    纸色底（白天 --page），卡片左右各留 20、竖向居中；卡片永远是纸白 + 荧光黄硬影（kit.css `.iou` 没有夜街覆盖）。
//  · 四个字段与 37 屏弹层同一份文案（`BankCopy.cardFields`：谁 · 多少 · 哪顿 · No.IOU-编号），语言跟 App。
//  · 找不到这张欠条（刚删 / 撤销）：只画一个「IOU · 欠条」的空卡，分享面板不至于空着。
//  ⚠️ 引擎文件里引用了屏幕组的 `BankCopy` / `BankIOUsModel`（同一个 target；这个文件是 E3 → U8 的例外归属，见 U8-NOTES）。
//

import Foundation
import SwiftData
import SwiftUI
import UIKit

extension IOUEngine {

    /// 欠条图的画布（pt）。
    static let nudgeCanvas = CGSize(width: 360, height: 460)

    /// 欠条图（分享用）。`ImageRenderer` 要在主线程渲。
    @MainActor
    static func nudgeImage(_ id: UUID, context: ModelContext) -> UIImage {
        let card: AnyView
        if let row = IOUEngine.row(id, context: context) {
            let f = BankCopy.cardFields(row, number: BankIOUsModel.number(of: row.iouID, context: context))
            card = AnyView(STIOUCard(who: f.who, amount: f.amount, what: f.what, no: f.no))
        } else {
            card = AnyView(NudgeEmptyCard())
        }
        let canvas = ZStack {
            ST.Color.page
            card
                .padding(.leading, 20)
                .padding(.trailing, 20 + 5)   // 右边多留卡片荧光黄硬影的 5
        }
        .frame(width: nudgeCanvas.width, height: nudgeCanvas.height)
        .environment(\.colorScheme, .light)

        let renderer = ImageRenderer(content: canvas)
        renderer.scale = 3
        if let image = renderer.uiImage { return image }
        // 渲不出来（极少见）：给一张同尺寸的纸色空图，别让分享面板空着。
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        return UIGraphicsImageRenderer(size: nudgeCanvas, format: format).image { ctx in
            UIColor(red: 0xED / 255, green: 0xEB / 255, blue: 0xE4 / 255, alpha: 1).setFill()   // tokens.css 白天 --page
            ctx.fill(CGRect(origin: .zero, size: nudgeCanvas))
        }
    }
}

/// 找不到欠条时的空卡：只写「IOU · 欠条」（kit.css `.iou .h` 的字样）。
private struct NudgeEmptyCard: View {
    var body: some View {
        Text(verbatim: L("IOU · 欠条", "IOUs"))
            .stType(.mono(9, bold: true, lh: 1, em: 0.2))
            .foregroundStyle(ST.Color.hex(0x666666))
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
            .padding(EdgeInsets(top: 13, leading: 17, bottom: 15, trailing: 17))
            .background(ST.Color.pureWhite)
            .stBorder(3, ST.Color.black)
            .stHardShadow(ST.Color.lime, 5)
    }
}
