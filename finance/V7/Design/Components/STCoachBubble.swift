//
//  STCoachBubble.swift —— kit.js `coach({ x, y, w, text, dir, n, flow })` / kit.css `.coach`（新手引导：荧光黄指引气泡）
//
//  .coach { position: absolute; background: --lime; color: --black; border: 3px solid --black; padding: 10px 12px;
//           font: 700 13px/1.5; box-shadow: 5px 5px 0 --black }
//  .coach b { font-weight: 900 }
//  .coach::after { content: ""; position: absolute; left: 26px; width: 14px; height: 14px; background: --lime;
//                  border: 3px solid --black; border-width: 0 3px 3px 0 }
//      ⇒ `* { box-sizing: border-box }` 不管伪元素：箭头是 content-box，外框 17×17（14 + 右 / 下边 3）；
//         位置相对内边距盒：左 = 外框左 + 3 + 26 = 29。
//  .coach.down::after { bottom: -10px; transform: rotate(45deg) }    ⇒ 箭头盒底在外框底下 7（−10 + 3 边）
//  .coach.up::after   { top: -10px;    transform: rotate(-135deg) }  ⇒ 箭头盒顶在外框顶上 7
//  .coach.up.right::after, .coach.down.right::after { left: auto; right: 26px }   ⇒ 离外框右 29
//      旋转后是个菱形：带边的那个角朝外（下 / 上），没边的半截压在气泡的边上（伪元素后画，盖住那段黑边）。
//  .coach.flow { position: relative; display: block; margin: 22px 6px 0 0 }   ⇒ 文档流版：上 22、右缩 6
//  .coach .n { position: absolute; top: -16px; left: -16px; width: 30px; height: 30px; background: --black; color: --lime;
//              place-items: center; font: 400 17px/1 Anton; border: 2px solid --lime }   ⇒ 相对内边距盒：外框左上角外 13
//  绝对定位版（x / y / w）由屏幕组自己放：组件只画气泡本体（箭头、编号方块画在框外，不占位）；给 width 就钉宽。
//  `nib`（默认 true = 带尖角，手机 54 / 55 的几个气泡一个像素不变）：false = 不画尖角（kit.css `.coach.nonib::after { display: none }`，稿图 231 / 232：
//  引导里掌柜被请到左格看答案时右格那一格里的气泡 ②，条已经不在它下面、尖角指不到东西）。用 `.opacity` 收在箭头自己身上、不加 `if`，免得每个气泡多一支视图分支（真机栈只有 1 MB）。
//

import SwiftUI

struct STCoachBubble: View {
    enum Direction: Hashable, Sendable { case down, up }

    var text: Text
    var direction: Direction = .down
    /// 箭头靠右（.right）
    var right: Bool = false
    /// 左上角的编号方块；nil = 没有
    var number: Int?
    /// 文档流版（.coach.flow：margin 22 6 0 0）
    var flow: Bool = false
    /// 绝对定位版的宽（kit.js w，默认 230）；nil = 跟着提议宽
    var width: CGFloat?
    /// 画不画尖角（kit.css `.coach.nonib::after { display: none }`）；默认画，= 手机上原来的样子。
    var nib: Bool = true

    /// 文字 + 要加粗（900）的词（kit 里的 `<b>`）。
    init(_ text: String, bold: [String] = [], direction: Direction = .down, right: Bool = false, number: Int? = nil,
         flow: Bool = false, width: CGFloat? = nil, nib: Bool = true) {
        self.text = STRich.text(STRich.runs(text, bold: bold), boldFont: STType.sans(.black, 13, lh: 1.5).font)
        self.direction = direction; self.right = right; self.number = number; self.flow = flow; self.width = width; self.nib = nib
    }

    /// 调用方自己拼好的 Text（加粗段请用 Noto 900：`STType.sans(.black, 13).font`）。
    init(text: Text, direction: Direction = .down, right: Bool = false, number: Int? = nil,
         flow: Bool = false, width: CGFloat? = nil, nib: Bool = true) {
        self.text = text
        self.direction = direction; self.right = right; self.number = number; self.flow = flow; self.width = width; self.nib = nib
    }

    var body: some View {
        bubble
            .frame(width: width)
            .padding(.trailing, flow ? 6 : 0)
            .stDefaultMargin(top: flow ? 22 : 0)
    }

    private var bubble: some View {
        text
            .stType(.sans(.bold, 13, lh: 1.5))
            .foregroundStyle(ST.Color.black)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 13, leading: 15, bottom: 13, trailing: 15))
            .background(ST.Color.lime)
            .stBorder(3, ST.Color.black)
            .stHardShadow(ST.Color.black, 5)
            .overlay(alignment: arrowAlignment) {
                arrow
                    .offset(x: right ? -29 : 29, y: direction == .down ? 7 : -7)
            }
            .overlay(alignment: .topLeading) {
                if let number {
                    Text(verbatim: "\(number)")
                        .stType(.display(17, lh: 1))
                        .foregroundStyle(ST.Color.lime)
                        .fixedSize()
                        .frame(width: 30, height: 30)
                        .background(ST.Color.black)
                        .stBorder(2, ST.Color.lime)
                        .offset(x: -13, y: -13)
                }
            }
    }

    private var arrowAlignment: Alignment {
        switch (direction, right) {
        case (.down, false): return .bottomLeading
        case (.down, true): return .bottomTrailing
        case (.up, false): return .topLeading
        case (.up, true): return .topTrailing
        }
    }

    /// 17×17：荧光黄底 + 右、下两条 3 黑边，转 45°（朝下）/ −135°（朝上）。
    private var arrow: some View {
        ST.Color.lime
            .frame(width: 17, height: 17)
            .overlay(alignment: .trailing) { ST.Color.black.frame(width: 3) }
            .overlay(alignment: .bottom) { ST.Color.black.frame(height: 3) }
            .rotationEffect(.degrees(direction == .down ? 45 : -135))
            .allowsHitTesting(false)
            .opacity(nib ? 1 : 0)
    }
}
