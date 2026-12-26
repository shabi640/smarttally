//
//  LayoutRebuildTests.swift
//  financeTests
//
//  版面重建（`ReceiptOCR.rebuildLines`）的判据钉子，以及财政 QR `O:` 字段的接受面。
//
//  ⭐ **为什么这个文件今天才出现**：版面重建产出的 `\t` 契约
//  （「每行一条记录，列与列之间用 TAB 分隔」）在全仓**没有任何代码消费** ——
//  唯一的读者是 `TransactionAIAnalyzer` prompt 里那句英文，**执行者是语言模型**。
//  于是版面重建一旦出错，没有任何机检、任何单测、任何断言会变红。
//  2026-08-15 VF3 逮到的那条 🔴 P1（大字金额行把下一行的标签吸上来）能长期无人发现，
//  正是这个结构。本文件是那道缺口上的第一块砖：**把判据本身抽成纯函数并钉住**。
//
//  ⚠️ 这里钉的是**几何 → 文本**这一跳，不含 Vision 识别层。
//     Vision 自己读错字（旋转 −50° 丢金额、透视 30% 把 `1,06` 读成 `1,86`）
//     是另一层的事，本文件构造不出也不该构造。
//

import Testing
import Foundation
@testable import finance

private typealias Frag = ReceiptOCR.LayoutFragment

/// 按「基线 + 字高」造片段，比直接写中心值好读（v 存的是中心）。
private func frag(_ text: String, u: Double, baseline: Double, height: Double) -> Frag {
    Frag(text: text, u: u, v: baseline + height / 2, height: height)
}

@Suite("版面重建：聚行判据")
struct LayoutRebuildRowGroupingTests {

    /// 🔴 P1 复现器。数字全部来自真机截图几何（1179×2556 合成付款页，真 Vision 观测值）：
    /// 屏幕上是「`99,90`（150pt 大字）」在上、「`Taxa de servico` + `12,00`（40pt）」在下。
    ///
    /// 旧判据 `abs(Δv) < max(h₁,h₂) * 0.6`：
    ///   · `99,90`(v=0.6286,h=0.0683) 与 `Taxa de servico`(v=0.5894) 差 0.0392 < 0.0410 → **并成一行**；
    ///   · `12,00`(v=0.5875) 与 `99,90` 差 0.0411 > 0.0410 → 掉到下一行。
    /// 输出 `Taxa de servico\t99,90` / `12,00` —— 标签→金额的配对整个搞反，
    /// 而**第四位小数决定谁跟谁一行**。
    @Test("大字金额行不许把下一行的小字标签吸上来")
    func bigAmountDoesNotStealNextLineLabel() {
        let big = Frag(text: "99,90", u: 0.62, v: 0.6286, height: 0.0683)
        let label = Frag(text: "Taxa de servico", u: 0.08, v: 0.5894, height: 0.0180)
        let small = Frag(text: "12,00", u: 0.62, v: 0.5875, height: 0.0180)

        let lines = ReceiptOCR.rebuildLines(from: [big, label, small])

        #expect(lines == ["99,90", "Taxa de servico\t12,00"])
    }

    /// 反方向的护栏：**基线对齐的「小字标签 + 大字总额」是真的同一行**，不许判开。
    /// 这一档正是「把容差改成 `min(height)` 配中心距离」会打死的那一档
    /// （中心差 (0.0683−0.018)/2 = 0.0252，已经大于 0.6×0.018）。
    @Test("同一行上的大字总额与小字标签仍然合并")
    func baselineAlignedMixedSizesStayTogether() {
        let base = 0.40
        let label = frag("TOTAL", u: 0.08, baseline: base, height: 0.0180)
        let total = frag("99,90", u: 0.62, baseline: base, height: 0.0683)

        #expect(ReceiptOCR.rebuildLines(from: [label, total]) == ["TOTAL\t99,90"])
    }

    /// **等高时新旧判据逐字节等价** —— 而 OCR 的行绝大多数是等高的。
    /// 判据：等高 h 时 overlap = h − |Δv|，`overlap > 0.4h ⟺ |Δv| < 0.6h`，
    /// 也就是旧的 `abs(Δv) < max(h,h)*0.6`。这条测试把等价性钉死：
    /// 0.59h 合并、0.61h 分开，两侧各一格。
    @Test("等高档与旧判据同界：0.59 行高合并、0.61 行高分开")
    func equalHeightsKeepOldThreshold() {
        let h = 0.02
        let a = Frag(text: "A", u: 0.10, v: 0.5, height: h)

        let near = Frag(text: "B", u: 0.60, v: 0.5 - 0.59 * h, height: h)
        #expect(ReceiptOCR.rebuildLines(from: [a, near]) == ["A\tB"])

        let far = Frag(text: "B", u: 0.60, v: 0.5 - 0.61 * h, height: h)
        #expect(ReceiptOCR.rebuildLines(from: [a, far]) == ["A", "B"])
    }

    /// 正常两栏小票：等高、行距 1.2 倍字高 —— 逐行分开、行内插 TAB。
    @Test("正常两栏小票逐行还原")
    func twoColumnReceipt() {
        let h = 0.02
        let pitch = 0.024
        var frags: [Frag] = []
        let rows = [("Bread", "1,20"), ("Milk", "0,89"), ("TOTAL", "2,09")]
        for (i, row) in rows.enumerated() {
            let baseline = 0.60 - Double(i) * pitch
            frags.append(frag(row.0, u: 0.05, baseline: baseline, height: h))
            frags.append(frag(row.1, u: 0.60, baseline: baseline, height: h))
        }
        #expect(ReceiptOCR.rebuildLines(from: frags)
                == ["Bread\t1,20", "Milk\t0,89", "TOTAL\t2,09"])
    }

    /// 行内间隔小于阈值时是**空格**不是 TAB（TAB 那一半本批一个字没动，
    /// 这条只是把现状钉住，免得以后改聚行顺手把它带歪）。
    @Test("行内近邻用空格，不插 TAB")
    func adjacentFragmentsJoinWithSpace() {
        let h = 0.02
        let a = frag("EUR", u: 0.50, baseline: 0.5, height: h)
        let b = frag("14,21", u: 0.53, baseline: 0.5, height: h)
        #expect(ReceiptOCR.rebuildLines(from: [a, b]) == ["EUR 14,21"])
    }

    @Test("空输入 → 空行表")
    func emptyInput() {
        #expect(ReceiptOCR.rebuildLines(from: []).isEmpty)
    }
}

@Suite("财政 QR：O 字段的接受面")
struct FiscalQRAcceptanceTests {

    /// ⚠️ 这一组全部是**旧实现会接受**的载荷（`Double(String)` 认十六进制浮点、
    /// 科学计数、`inf`）。这个值是全链路唯一的铁证（`isIronclad`，
    /// `totalLikelihood` +10，压过一切），而 `deepRead` 会遍历图上**所有** QR
    /// 取第一个解得出的 —— 真实小票上常有 2 个以上 QR（会员码 / 营销码 / 财政码）。
    /// ⚠️ **诚实标注**：本仓没有构造出一条真实可发生的载荷（认证 POS + Reed-Solomon
    /// 纠错下的失败模式是「解不出」而不是「解错」）。所以这一组钉的是
    /// **解析器的接受面**，不是一条已证实的攻击路径。
    @Test("非财政格式的数字字面量一律拒收", arguments: [
        "A:1*O:1e3*B:2",        // 科学计数 → 旧实现 1000.0
        "A:1*O:0x10*B:2",       // 十六进制浮点 → 旧实现 16.0
        "A:1*O:0x1p4*B:2",      // 同上另一种写法 → 旧实现 16.0
        "A:1*O:inf*B:2",        // → 旧实现 inf，照样过 v > 0
        "A:1*O:INF*B:2",
        "A:1*O:nan*B:2",
        "A:1*O:+15.01*B:2",     // 财政格式没有正负号
        "A:1*O: 15.01*B:2",     // 带空格
        "A:1*O:15,01*B:2",      // 逗号小数是票面印刷体，不是机器值
        "A:1*O:1.2.3*B:2",
        "A:1*O:15.*B:2",
        "A:1*O:.5*B:2",
        "A:1*O:*B:2",
    ])
    func rejectsNonFiscalLiterals(payload: String) {
        #expect(ReceiptOCR.fiscalQRGrossTotal(payload: payload) == nil)
    }

    /// 合法载荷**逐字节照旧**（收紧不能误伤真实小票）。
    @Test("合法财政值原样解出", arguments: [
        ("A:1*O:15.01*B:2", 15.01),
        ("A:1*O:61.00*B:2", 61.0),
        ("A:1*O:1234*B:2", 1234.0),
        ("O:7.5*B:2", 7.5),
        ("A:1*O:0.05*B:2", 0.05),
    ])
    func acceptsFiscalValues(payload: String, expected: Double) {
        #expect(ReceiptOCR.fiscalQRGrossTotal(payload: payload) == expected)
    }
}
