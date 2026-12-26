//
//  STPosture.swift
//  finance · V7 / Shell / Duo（iPhone Duo 适配 D1，契约 docs/v7/duo/CONTRACT.md §2）
//
//  判「手机还是 Duo」「Duo 现在是哪种样子」，以及什么时候换样子。三样都是纯值 / 纯函数，不碰任何视图：
//    · `STPostureRules`   —— 读数 → 族 / 样子（契约 §2.2、§2.3）
//    · `STPostureTracker` —— 什么时候换样子（契约 §2.5 的换样子规矩、§2.2 的第一次定样子），时间由调用方给：
//        靠折痕判的两格（dual / stacked）一出现、或现在的两格在新读数上不成立 ⇒ 立刻换；
//        只有「一格带条 ↔ 像手机」和竖条换边才要读数连续 0.35 s 没变；
//        第一次定样子：族已是 Duo 但保留区域还没来时先不定（posture == nil），区域一来立刻定，或等满 0.3 s；
//        例外（第 ⑤ 轮）：内屏竖着冷启动（regular 且短边 ≥ 640、高 > 宽、没竖条）不等，先按「折痕在正中」排上下两格，折痕来了照实测排；
//        猜的最多用 5 s（族判成 Duo 起算），到点折痕还没来就丢掉猜的、照真读数排（= 改前等满 0.3 s 之后的排法）。
//  读数从哪来：`STPostureProbe`（STPostureProbe.swift）；矩形怎么排：`DuoFrames`（DuoFrames.swift）。
//  这一单元（D1）没有任何地方引用这些类型，接进 `RootComposition` 是 D4 的事。
//
//  坐标：场景左上角为原点、x 向右。App 只有中文 / 英文，都是从左往右排，leading = 左边 = minX 那一侧。
//  回放用的实测夹具在 financeTests/V7/Duo/Fixtures/（来源与抽取脚本：docs/v7/duo/d1-extract-fixtures.py）。
//

import CoreGraphics
import SwiftUI

/// 族：手机走老壳，Duo 走新壳。定了就粘住（契约 §2.2）。
enum STLayoutFamily: Equatable { case phone, duo }

// 排法 `STArrangement` 归路由（D2），定义在 `finance/V7/Shell/AppRouterDuo.swift`；这里的 `arrangement` 直接用它（契约 §1、§3.1）。

/// 样子（契约 §1、§2.3）。
enum STPosture: Equatable {
    case strip(edge: HorizontalEdge)   // 一格带竖条（外屏、分屏）
    case dual                          // 内屏横着两格
    case stacked                       // 内屏竖着上下两格
    case plain                         // 兜底：一格、像手机

    /// strip / plain → .single；dual / stacked → .dual（契约 §1「排法」）。
    var arrangement: STArrangement {
        switch self {
        case .strip, .plain: return .single
        case .dual, .stacked: return .dual
        }
    }
}

struct STOcclusion: Equatable {
    var frame: CGRect
    var isActive: Bool
}

/// 契约 §2.1：判族、判样子要的全部读数。
struct STPostureInputs: Equatable {
    var size: CGSize
    /// 安全区（含键盘：键盘起来时 bottom 变大，FACTS §6）。
    var safe: EdgeInsets
    /// nil = 没有竖条。
    var barEdge: HorizontalEdge?
    /// division 的框（不管 isActive）。
    var divisions: [CGRect]
    var occlusions: [STOcclusion]
    var sawHinge: Bool
    /// 场景的横向尺寸类别是 regular（第 ⑤ 轮，契约 §2.2）。只读 `horizontalSizeClass == .regular`：还没定（nil）算 false。
    /// App 在 iPhone 上只许竖着（Info.plist），普通 iPhone 竖着恒为 compact（契约 §13.13 的 24 趟实测）；Duo 打开的内屏竖着是 regular（实测）。
    /// 别的宿主（iPad 兼容窗口、Mac、以后放开横屏的 iPhone）给不给 regular 没量过 ⇒ 只在短边够分成两格时才算数（`STPostureRules.wideRegular`）。
    /// 默认 false：D1 的回放夹具没录这一样，按 false 回放 = 第 ⑤ 轮之前的行为。
    var regularWidth: Bool = false
}

enum STPostureRules {

    /// 契约 §2.3 取值：一格要有一台手机宽（G3-4）里最窄的那一档。
    /// 实测五种姿态里 division 两边的宽 / 高要么 ≥ 455.5、要么 ≤ 13.5，阈值取这中间任何数结果都一样（契约 §2.3）。
    static let minPaneWidth: CGFloat = 320
    static let minPaneHeight: CGFloat = 320

    /// D1 取值：判「贯穿全高 / 全宽」「贴边」时的容差。14 份夹具 155 条 division 读数，各边离场景边
    /// （minY / maxY 对 0 与场景高、minX / maxX 对 0 与场景宽）的差，要么正好是 0，要么至少 26.5 pt
    /// （最小的是分屏过渡那条 (-26.5, 0, 40 × 669) 的 minX，夹具 duo-1113-split-prom 第 6 条），没有一条落在 0 到 1 pt 之间（D1 量过）；
    /// 半个点只是给浮点留的余量，比实测里最窄的一截（分屏时折痕被截剩 13.5 宽，夹具 duo-1113-split-sheet）小得多，也不会把差一个点的当成贴边。
    static let edgeTolerance: CGFloat = 0.5

    /// 契约 §2.2：`barEdge` / `divisions` / `sawHinge` / `regularWidth` 四样有一样就是 Duo，四样都没有 = 手机。
    /// ⛔ occlusion 不参与：普通 iPhone 也有一条 active 的 (0, 0, 402 × 54)（夹具 duo-1116-phone 第 2 条）。
    /// `regularWidth` 是第 ⑤ 轮加的：内屏竖着冷启动的第一条读数没有竖条、没有折痕，原来要等折痕来（实测 0.43–1.20 s）才认出是 Duo，
    /// 这段时间先画了手机壳（第 ④ 轮逐帧「先出一整格约 0.5 s」）；那条读数里尺寸类别已经是 regular（实测），普通 iPhone 竖着恒为 compact。
    /// 加固（复核 1a）：regular 要配上 `wideRegular` 的短边闸才算。
    static func family(_ i: STPostureInputs) -> STLayoutFamily {
        (i.barEdge != nil || !i.divisions.isEmpty || i.sawHinge || wideRegular(i)) ? .duo : .phone
    }

    /// 第 ⑤ 轮加固（复核 1a）：regular 且场景短边 ≥ 2 × `minPaneWidth`（640，够分成两格）才算数。内屏竖着 669 × 951、横着 951 × 669 都过；
    /// iPhone 竖着的宽 / 横着的高都不超过 440、iPad 兼容窗口 410 × 1180（`STPhoneTier`），都不过 ⇒ 就算宿主报 regular 也照改前（只看竖条 / 折痕 / 铰链）。
    static func wideRegular(_ i: STPostureInputs) -> Bool {
        i.regularWidth && min(i.size.width, i.size.height) >= 2 * minPaneWidth
    }

    /// 契约 §2.3 第 1 行：第一条「竖贯全高、是条状、场景横着、左右两边都够宽」的 division 的框。
    /// 「场景横着」按场景的宽高读（对应 G3-4：只有拿到整块内屏、横着的时候才两格）。
    static func verticalSplit(_ i: STPostureInputs) -> CGRect? {
        guard i.size.width > i.size.height else { return nil }
        return i.divisions.first { d in
            d.minY <= edgeTolerance && d.maxY >= i.size.height - edgeTolerance
                && d.height > d.width
                && d.minX >= minPaneWidth && i.size.width - d.maxX >= minPaneWidth
        }
    }

    /// 契约 §2.3 第 2 行：`verticalSplit` 横竖对调（横贯全宽、场景竖着、上下两边都够高）。
    static func horizontalSplit(_ i: STPostureInputs) -> CGRect? {
        guard i.size.height > i.size.width else { return nil }
        return i.divisions.first { d in
            d.minX <= edgeTolerance && d.maxX >= i.size.width - edgeTolerance
                && d.width > d.height
                && d.minY >= minPaneHeight && i.size.height - d.maxY >= minPaneHeight
        }
    }

    /// 契约 §2.3：按顺序先中先算。只看 division 的框、不看 `isActive`（半开与平放同一个样子，FACTS §6.4）。
    static func posture(_ i: STPostureInputs) -> STPosture {
        if verticalSplit(i) != nil { return .dual }
        if horizontalSplit(i) != nil { return .stacked }
        if let edge = i.barEdge { return .strip(edge: edge) }
        return .plain
    }

    /// 第 ⑤ 轮「照类推定」（RULINGS G8）：猜的折痕上下各让多少。实测内屏竖着的 division 是 (0, 455.5, 669 × 40)、margins 上 20 / 下 20，
    /// 横着是 (455.5, 0, 40 × 669)、margins 左 20 / 右 20，两种都正好在场景正中（FACTS §5、契约 §2.3 表里的例子）。
    static let predictedFoldMargin: CGFloat = 20

    /// 第 ⑤ 轮：内屏竖着冷启动、保留区域还没来时先猜的那条读数 —— 原读数加一条「横在正中、上下各让 `predictedFoldMargin`」的 division。
    /// 只在「`wideRegular`、没有竖条、没有 division、场景高 > 宽、猜出来的两半都够高」时给，别的一律 nil（照原来的规矩等）。
    /// 669 × 951 猜出来是 (0, 455.5, 669 × 40)，和实测一点不差 ⇒ 区域来了之后排法不动。
    static func predictedStacked(_ i: STPostureInputs) -> STPostureInputs? {
        guard wideRegular(i), i.barEdge == nil, i.divisions.isEmpty, i.size.height > i.size.width else { return nil }
        var guess = i
        let m = predictedFoldMargin
        guess.divisions = [CGRect(x: 0, y: i.size.height / 2 - m, width: i.size.width, height: m * 2)]
        return horizontalSplit(guess) != nil ? guess : nil
    }

    /// 契约 §2.2：保留区域来了 = 这条读数里 occlusion 或 division 至少有一条（两样总在同一条读数里一起来）。
    static func regionsArrived(_ i: STPostureInputs) -> Bool {
        !i.occlusions.isEmpty || !i.divisions.isEmpty
    }
}

/// 契约 §2.5「换样子的规矩」与 §2.2「第一次定样子」。纯值，时间由调用方给（单位秒，同一个时钟）。
/// 「靠折痕判的」= `dual` / `stacked` = `posture.arrangement == .dual`。
///  1. 新读数判出靠折痕判的样子 ⇒ 立刻换；
///  2. 现在是靠折痕判的、而新读数上它不成立（合上、转向、进分屏的头一拍）⇒ 立刻换成新读数判出的样子；
///  3. 其余（`strip` ↔ `plain`、竖条换边）⇒ 读数连续 `settle` 没变才换，等的这段样子照旧；
///  4. 第一次定样子：族已是 Duo、保留区域还没来 ⇒ `posture == nil`；区域一来立刻定，或等满 `firstWait`。
///     例外（第 ⑤ 轮）：`STPostureRules.predictedStacked` 给得出猜的读数 ⇒ 不等，立刻定成 `stacked`、`inputs` 存猜的那条（真读数另存 `observed`）；
///     折痕没来之前再来的读数只要还猜得出就接着用猜的（不会因为铰链、安全区、occlusion 先到而掉成 `plain`）；**只认 division**：折痕一来按实测走第 1–3 条；
///     到 `familySince + predictionExpiry` 折痕还没来 ⇒ 丢掉猜的、按真读数定（分得清「还没来」和「不会来」：不会来的窗口落回改前的排法）。
struct STPostureTracker: Equatable {

    /// 0.35 是契约 §2.5 第 3 条取的值，**只管 `strip` ↔ `plain` 与竖条换边**。是保险、不是量出来的：
    /// 录到的 18 段里这一条一次都没用上（每一次换样子都是靠折痕判的，settle 取 0 回放结果完全一样，见 STPostureRulesTests 的 C 段）；
    /// 留着防竖条边短暂丢一拍（契约 §2.5 第 3 条引的 D0 UIKit 读数：合 → 开第 8 条 `verticalBarEdge` 报 unspecified，SwiftUI 那一路没丢）。
    /// 合 → 开从尺寸变到折痕来是 0.385 s（夹具 duo-1113-session 第 9 → 11 条，契约 §2.5）——这一段现在不靠等：折痕一来就立刻换。
    static let defaultSettle: TimeInterval = 0.35

    /// 契约 §2.2 取值。冷启动从第一条读数到保留区域来，14 份夹具里 Duo 最晚 0.232 s（duo-1113-in-land-kb 第 1 → 2 条），
    /// 最早 0.053 s（duo-1113-out-kb 第 1 → 2 条）；0.3 是「最晚的再留一点」。录到的数据里这一等从没等满过（区域都先来了）。
    static let defaultFirstWait: TimeInterval = 0.3

    /// 第 ⑤ 轮加固（复核 1b）：猜的上下两格最多用多久（族判成 Duo 起算）。实测（2026-12-20，Duo 模拟器竖着冷启动）第一条读数 → 折痕来
    /// 0.43 s（3 趟热启动）/ 0.92 / 1.20 s（试验构建），装探针后 1.16 s UIKit 的 `reservedRegions` 仍是空的；最晚 1.20 s，取 5.0（只是给「不会有折痕」的窗口兜底，今天没有这种窗口；取短了，折痕在到期之后才来会两格 → 一格 → 两格多跳一下，装包后第一趟冷启动白屏 2.9 s、折痕多晚没量过，复核第二遍）。
    /// 到点还没折痕 = 这个窗口不会有折痕 ⇒ 按真读数定（没竖条 = `plain`，和改前等满 `firstWait` 之后一样）。
    static let defaultPredictionExpiry: TimeInterval = 5.0

    let settle: TimeInterval
    let firstWait: TimeInterval
    let predictionExpiry: TimeInterval

    /// 只会 phone → duo，永远不回 phone（契约 §2.2「粘住」）。之后读数再像手机，族不变、样子变成 `.plain`：从两格 / 上下两格立刻变，从一格带条等 `settle`（契约 §2.5）。
    private(set) var family: STLayoutFamily = .phone
    /// `family == .phone` 时 nil；`family == .duo` 但还在等保留区域时**也是 nil**；定过一次之后恒不为 nil。
    private(set) var posture: STPosture? = nil
    /// 排版用的读数：平常 = 最近一次收到的；猜着的时候 = 猜的那条（真读数加一条正中的折痕）。
    private(set) var inputs: STPostureInputs? = nil
    /// 最近一次收到的真读数（整个值和上一次不一样的那一次）。不猜的时候和 `inputs` 一样。
    private(set) var observed: STPostureInputs? = nil
    private(set) var lastInputChange: TimeInterval? = nil
    /// 族变成 duo 的那一刻。
    private(set) var familySince: TimeInterval? = nil
    /// 现在的 `stacked` 是猜的（折痕还没来过）。折痕一来、转横 / 来了竖条、或到期，就清掉，之后不再猜。
    private(set) var predicted = false

    init(settle: TimeInterval = STPostureTracker.defaultSettle, firstWait: TimeInterval = STPostureTracker.defaultFirstWait,
         predictionExpiry: TimeInterval = STPostureTracker.defaultPredictionExpiry) {
        self.settle = settle
        self.firstWait = firstWait
        self.predictionExpiry = predictionExpiry
    }

    var arrangement: STArrangement { posture?.arrangement ?? .single }

    /// 下一次该定 / 换样子的时刻；没有待办的 = nil。
    var deadline: TimeInterval? {
        guard family == .duo, let inputs else { return nil }
        if predicted { return familySince.map { $0 + predictionExpiry } }
        if posture == nil { return familySince.map { $0 + firstWait } }
        guard let lastInputChange, STPostureRules.posture(inputs) != posture else { return nil }
        return lastInputChange + settle
    }

    /// 到了该定 / 换的时刻就定 / 换；换了返回 true。
    @discardableResult
    mutating func advance(to now: TimeInterval) -> Bool {
        guard let deadline, now >= deadline, let inputs else { return false }
        if predicted {
            // 猜的到期、折痕没来：丢掉猜的，按真读数定（改前这时早已等满 firstWait、按真读数定了）。
            predicted = false
            let real = observed ?? inputs
            self.inputs = real
            posture = STPostureRules.posture(real)
            return true
        }
        posture = STPostureRules.posture(inputs)
        return true
    }

    /// 收一条读数。返回 true = 族或样子这一下变了。
    @discardableResult
    mutating func receive(_ new: STPostureInputs, at now: TimeInterval) -> Bool {
        // 调用方漏了定时器，也不会错过该定 / 换的那一下。
        let advanced = advance(to: now)
        // 整个值相等：不重新计时。
        if new == observed { return advanced }
        observed = new
        inputs = new
        lastInputChange = now

        if family == .phone {
            guard STPostureRules.family(new) == .duo else { return advanced }
            family = .duo
            familySince = now
            // 区域已经在这条读数里就立刻定；猜得出（内屏竖着冷启动）就先按猜的定；否则 posture 留 nil，等区域来或等满 firstWait。
            if STPostureRules.regionsArrived(new) { posture = STPostureRules.posture(new) } else { predict(new) }
            return true
        }

        if posture == nil {
            guard STPostureRules.regionsArrived(new) else { return predict(new) || advanced }
            posture = STPostureRules.posture(new)
            return true
        }

        if predicted {
            if !new.divisions.isEmpty {
                predicted = false   // 折痕来了：照下面第 1–3 条（猜得对 ⇒ 还是 stacked、只换 inputs）。只认 division（复核 1c）：occlusion 先到不算
            } else if let guess = STPostureRules.predictedStacked(new) {
                inputs = guess      // 折痕还没来、还猜得出：接着用猜的（occlusion 先到也是这一支，不闪成一格）
                return advanced
            } else {
                predicted = false   // 转横了 / 来了竖条：不再猜，照下面第 1–3 条
            }
        }

        // 契约 §2.5 第 1、2 条：换样子的两头只要有一头是靠折痕判的就立刻换；第 3 条（strip ↔ plain、竖条换边）等 deadline。
        let candidate = STPostureRules.posture(new)
        if candidate != posture, candidate.arrangement == .dual || posture?.arrangement == .dual {
            posture = candidate
            return true
        }
        return advanced
    }

    /// 猜得出就定成猜的 `stacked`，返回 true；猜不出什么都不动，返回 false。
    private mutating func predict(_ new: STPostureInputs) -> Bool {
        guard let guess = STPostureRules.predictedStacked(new) else { return false }
        inputs = guess
        posture = .stacked
        predicted = true
        return true
    }
}
