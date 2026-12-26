//
//  BankInput.swift
//  finance · v7 屏幕组 U8 钱庄 —— 弹层里共用的小件：数字键盘打出来的金额、系统键盘要起来的通知、分享面板、实拍预置
//

import SwiftUI
import SwiftData
import UIKit
import Combine

// MARK: - 数字键盘打出来的金额（44 / 45 / 46 / 48 / 37「收了一部分」「改金额」/ ＋ 记一张欠条）

/// 键盘一下一下按出来的金额：只收数字和一个小数点，小数位不超过这个币种的最小单位（GBP 2 位、JPY 0 位），
/// 整数部分最多 9 位。显示时整数部分按千分位分组（稿图 45「3,200」）、小数按打的样子留着（「68.4」「68.40」）。
struct BankAmountText: Equatable {
    var raw: String = ""
    var currency: String

    init(_ raw: String = "", currency: String) {
        self.currency = currency
        self.raw = ""
        for ch in raw {
            if ch == "." { apply(.dot) } else if let d = ch.wholeNumberValue { apply(.digit(d)) }
        }
    }

    /// 从一个数设（快捷芯片「£200」「一次存够 £400」）：整数就不带小数。
    init(value: Double, currency: String) {
        self.currency = currency
        let digits = BankMoney.digits(currency)
        if BankMoney.isWhole(value, currency) || digits == 0 {
            raw = String(Int(value.rounded()))
        } else {
            raw = BankMoney.number(value, fractionDigits: digits).replacingOccurrences(of: ",", with: "")
        }
    }

    var isEmpty: Bool { raw.isEmpty }

    /// 现在的数；空 / 只有「.」= nil。
    var value: Double? {
        guard !raw.isEmpty, raw != "." else { return nil }
        return Double(raw)
    }

    /// 金额框里那串（nil = 显示占位「0」）。
    var display: String? {
        guard !raw.isEmpty else { return nil }
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        let intPart = String(parts.first ?? "")
        let grouped = BankAmountText.group(intPart.isEmpty ? "0" : intPart)
        return parts.count > 1 ? grouped + "." + parts[1] : grouped
    }

    mutating func apply(_ key: STNumPad.Key) {
        switch key {
        case .digit(let d):
            let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
            if parts.count > 1 {
                guard parts[1].count < BankMoney.digits(currency) else { return }
            } else {
                guard (parts.first?.count ?? 0) < 9 else { return }
                if raw == "0" { raw = ""; if d == 0 { raw = "0"; return } }
            }
            raw += String(d)
        case .dot:
            guard BankMoney.digits(currency) > 0, !raw.contains(".") else { return }
            raw += raw.isEmpty ? "0." : "."
        case .delete:
            if !raw.isEmpty { raw.removeLast() }
            if raw == "0." { raw = "0" }
        }
    }

    static func group(_ digits: String) -> String {
        var out = ""
        for (i, ch) in digits.reversed().enumerated() {
            if i > 0, i % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        return String(out.reversed())
    }
}

// MARK: - 系统键盘要起来

/// 系统键盘要起来时通知一声（45 / ＋ 记一张欠条借这一下收起数字键盘：系统键盘和数字键盘不同时摆）。
/// 原来叫 `BankKeyboardLift`，还按「面板底边被键盘盖住多少」把面板抬上去；D2 起设计层的 `STSheetHost` 自己让键盘，
/// 垫高成了无操作（46 那个不带通知的调用点 K2 删了），只剩这声通知。
struct BankKeyboardWillShow: ViewModifier {
    let action: () -> Void

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                action()
            }
    }
}

extension View {
    func onBankKeyboardWillShow(_ action: @escaping () -> Void) -> some View { modifier(BankKeyboardWillShow(action: action)) }
}

@MainActor
enum BankKeyboard {
    /// 收起系统键盘（点金额框要摆数字键盘时、换到金额层时）。
    static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

// MARK: - 分享面板（37 催一下 · 发欠条图）

@MainActor
enum BankShare {
    /// 从最上面那个 ViewController 弹系统分享面板。`source` = 点它的那颗钮在全局坐标里的框（Duo 内屏 popover 指着它；nil = 照旧，见 `STShareSource`）。
    static func present(_ items: [Any], source: CGRect? = nil) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard let root = scene?.keyWindow?.rootViewController ?? scene?.windows.first?.rootViewController else { return }
        var top = root
        while let next = top.presentedViewController { top = next }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let pop = vc.popoverPresentationController {
            pop.sourceView = top.view
            pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 120, width: 1, height: 1)
        }
        STShareSource.apply(source, to: vc, presenter: top)
        top.present(vc, animated: true)
    }
}

// MARK: - 实拍预置（-v7Screen 44 / 45 / 46 / 48 要的「填到一半」的样子）

/// `MockupScreensU8` 的 prepare 往这里放这一屏的输入状态，弹层出现时取走（取一次就清）。App 正常用永远是 nil。
@MainActor
enum BankMockupPresets {
    struct VaultSave { var amount: String }
    struct IncomeAdd { var source: IncomeSource; var amount: String; var from: String; var date: Date; var repeatMonthly: Bool }
    struct NewGoal { var name: String; var target: Double; var autoSave: Double? }
    struct Claim { var received: String }

    static var vaultSave: VaultSave?
    static var incomeAdd: IncomeAdd?
    static var newGoal: NewGoal?
    static var claim: Claim?

    static func takeVaultSave() -> VaultSave? { defer { vaultSave = nil }; return vaultSave }
    static func takeIncomeAdd() -> IncomeAdd? { defer { incomeAdd = nil }; return incomeAdd }
    static func takeNewGoal() -> NewGoal? { defer { newGoal = nil }; return newGoal }
    static func takeClaim() -> Claim? { defer { claim = nil }; return claim }
}

// MARK: - 数据变了就重画

/// 引擎写完都 `context.save()`（`HistoryEngine.record`），这里听 `ModelContext.didSave` 把页面的版本号 +1，
/// 页面每次画都从引擎现读 —— 壳托管的弹层（44 / 45 / 46）里写完，底下的柜台跟着变。
struct BankDataVersion: ViewModifier {
    @Binding var version: Int
    func body(content: Content) -> some View {
        content.onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in version &+= 1 }
    }
}
