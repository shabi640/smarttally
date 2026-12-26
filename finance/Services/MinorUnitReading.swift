//
//  MinorUnitReading.swift
//  finance
//
//  **全 App 唯一一份「最后一个分隔符后面恰好 3 位数字，是小数点还是千分位」的判据。**
//
//  为什么它必须只有一份：3 位小数币种（BHD / KWD / OMR / TND / JOD / LYD）把
//  `12.500` 印成「12 第纳尔 500 菲尔」，而 2 位小数币种的同一串是「一万二千五」——
//  同一个形态、两个相差 **1000 倍**的读法。这个仓库已经七次撞上「一个判据两个副本」，
//  第七次的新形态正是「**修复动作本身制造了新副本**」（轮 18 的币种记号表）：
//  钱包侧（`WalletAmountParser.decode` 的第 ④ 条）先修好，识别侧照着抄一份 = 第八次。
//  所以判据搬到这里，两个方向相反的消费点各自只调它：
//
//    · `WalletAmountParser.decode` —— **读的时候就要定**。那条路是后台静默入库、
//      没有确认卡片，读错就是一笔放大 1000 倍的账落进库里。
//    · `DraftAudit.minorUnitAlternative` —— **读完之后重解释**（§7-31）。识别链路的
//      币种是在 AI **之后**才裁定的，而 `amountChoices`（模型的 anyOf）在 AI **之前**
//      就要出结果；前移币种裁定会动整条证据议会，也会塌掉
//      `TransactionAIAnalyzer.swift:181` 那条「模型能选的 = 用户能选的」不变量。
//      所以那一侧不改 `parseMoney` 的通用判据，只在事后**加一个候选 + 亮一个疑点**。
//
//  ⚠️ 纯 Foundation：零 UI、零 SwiftData、零 FoundationModels ——
//  两个消费点都要求能在 Mac 上离线单测。
//

import Foundation

enum MinorUnitReading {

    /// 3 位小数币种的最小单位位数。位数本身**永远从 `MoneyRounding.minorUnits` 实测**
    /// （它问的是 ICU），⛔ 别在任何地方手写一张 BHD/KWD/OMR/TND/JOD/LYD 的名单 ——
    /// 那就是第八份副本，而且会随 ISO 4217 改版静默过期。
    static let threeDecimalUnits = 3

    /// 「token 的最后一个分隔符后面恰好 3 位数字」这一形态，在最小单位为 3 位的币种上
    /// 读成**小数点**。
    ///
    /// - Parameters:
    ///   - token: 只含数字与 `.` `,`（可含千分位空格，不影响本判据）的原始数字串。
    ///   - minorUnits: 已经**无歧义**认出的币种的最小单位位数；认不出币种传 nil ——
    ///     此时本判据一律不成立（不引入任何新猜测）。0 位币种（JPY/ISK/CLP）也不成立：
    ///     它们的千分位读法本来就是对的（`JPY 1.234` = 1234）。
    ///
    /// ⚠️ 「只有一种分隔符且出现多次」（`1.234.567`）先于本判据被排除 ——
    /// 那是铁定的千分位串，任何币种都不例外。这一条写在**这里**而不是各调用点，
    /// 正是为了两侧不会有一侧漏掉它。
    static func trailingGroupIsDecimal(token: String, minorUnits: Int?) -> Bool {
        guard minorUnits == threeDecimalUnits else { return false }
        let separators = token.filter { $0 == "." || $0 == "," }
        guard !(Set(separators).count == 1 && separators.count > 1) else { return false }
        guard let last = token.lastIndex(where: { $0 == "." || $0 == "," }) else { return false }
        return token.distance(from: token.index(after: last), to: token.endIndex) == 3
    }
}
