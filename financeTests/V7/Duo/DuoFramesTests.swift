//
//  DuoFramesTests.swift
//  financeTests · V7 / Duo（iPhone Duo 适配 D1，契约 docs/v7/duo/CONTRACT.md §2.4）
//
//  用夹具里的实测读数当 inputs（不是手抄的数），只有「手造」那几条自己拼。
//  每一条的编号对应派工单 §6 DuoFramesTests 的表；矩形容差 0.001（DuoCompare）。
//

import CoreGraphics
import SwiftUI
import Testing
@testable import finance

struct DuoFramesTests {

    // MARK: 小工具

    private static func rc(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: x, y: y, width: w, height: h)
    }

    private static func rail(_ edge: HorizontalEdge, _ frame: CGRect, toolsTop: CGFloat, bottomInset: CGFloat) -> DuoRail {
        DuoRail(edge: edge, frame: frame, toolsTop: toolsTop, bottomInset: bottomInset)
    }

    private static func want(main: CGRect, keeper: CGRect? = nil, crease: CGRect? = nil, rail: DuoRail? = nil,
                             spanned: Bool = false) -> DuoFrames {
        DuoFrames(main: main, keeper: keeper, crease: crease, rail: rail, spanned: spanned)
    }

    private static func input(_ fixture: String, _ seq: Int, scene: String? = nil) throws -> STPostureInputs {
        try DuoFixtures.at(DuoFixtures.load(fixture), seq: seq, scene: scene).inputs
    }

    private static func lastInput(_ fixture: String, scene: String) throws -> STPostureInputs {
        let last = DuoFixtures.only(try DuoFixtures.load(fixture), scene: scene).last
        return try #require(last).inputs
    }

    // 同一份期望在几条里复用
    private static let stripOuter = want(
        main: Self.rc(0, 0, 382, 678),
        rail: Self.rail(.trailing, Self.rc(382, 0, 84, 678), toolsTop: 174, bottomInset: 34))

    private static let dualInner = want(
        main: Self.rc(495.5, 0, 371.5, 669), keeper: Self.rc(0, 0, 455.5, 669), crease: Self.rc(455.5, 0, 40, 669),
        rail: Self.rail(.trailing, Self.rc(867, 0, 84, 669), toolsTop: 124, bottomInset: 34))

    private static let stackedInner = want(
        main: Self.rc(0, 0, 669, 455.5), keeper: Self.rc(0, 495.5, 669, 455.5), crease: Self.rc(0, 455.5, 669, 40))

    private static let stripSplitLeft = want(
        main: Self.rc(84, 0, 371.5, 669),
        rail: Self.rail(.leading, Self.rc(0, 0, 84, 669), toolsTop: 0, bottomInset: 34))

    // MARK: 实测读数

    @Test("1 · 外屏（duo-1113-session 第 3 条）strip(trailing)")
    func outerScreen() throws {
        let got = DuoFrames.make(posture: .strip(edge: .trailing), inputs: try Self.input("duo-1113-session", 3))
        #expect(DuoCompare.frames(got, Self.stripOuter) == nil)
    }

    @Test("2 · 外屏弹键盘（duo-1113-out-kb 第 5 条）：同 1，bottomInset 304")
    func outerScreenKeyboard() throws {
        let got = DuoFrames.make(posture: .strip(edge: .trailing), inputs: try Self.input("duo-1113-out-kb", 5))
        let expected = Self.want(main: Self.rc(0, 0, 382, 678),
                                 rail: Self.rail(.trailing, Self.rc(382, 0, 84, 678), toolsTop: 174, bottomInset: 304))
        #expect(DuoCompare.frames(got, expected) == nil)
    }

    @Test("3 · 内屏横（duo-1113-session 第 11 条）dual")
    func innerLandscape() throws {
        let got = DuoFrames.make(posture: .dual, inputs: try Self.input("duo-1113-session", 11))
        #expect(DuoCompare.frames(got, Self.dualInner) == nil)
    }

    @Test("4 · 内屏横弹键盘（duo-1113-in-land-kb 第 5 条）：同 3，bottomInset 264")
    func innerLandscapeKeyboard() throws {
        let got = DuoFrames.make(posture: .dual, inputs: try Self.input("duo-1113-in-land-kb", 5))
        let expected = Self.want(
            main: Self.rc(495.5, 0, 371.5, 669), keeper: Self.rc(0, 0, 455.5, 669), crease: Self.rc(455.5, 0, 40, 669),
            rail: Self.rail(.trailing, Self.rc(867, 0, 84, 669), toolsTop: 124, bottomInset: 264))
        #expect(DuoCompare.frames(got, expected) == nil)
    }

    @Test("5 · 半开（duo-1113-session 第 44 条）：和 3 的结果完全相等")
    func halfOpenEqualsFlat() throws {
        let half = DuoFrames.make(posture: .dual, inputs: try Self.input("duo-1113-session", 44))
        let flat = DuoFrames.make(posture: .dual, inputs: try Self.input("duo-1113-session", 11))
        #expect(DuoCompare.frames(half, flat) == nil)
        #expect(DuoCompare.frames(half, Self.dualInner) == nil)
    }

    @Test("6 · 内屏横 + span：main 撑满条以外，keeper 不变，spanned")
    func innerLandscapeSpan() throws {
        let got = DuoFrames.make(posture: .dual, inputs: try Self.input("duo-1113-session", 11), span: true)
        let expected = Self.want(
            main: Self.rc(0, 0, 867, 669), keeper: Self.rc(0, 0, 455.5, 669), crease: Self.rc(455.5, 0, 40, 669),
            rail: Self.rail(.trailing, Self.rc(867, 0, 84, 669), toolsTop: 124, bottomInset: 34), spanned: true)
        #expect(DuoCompare.frames(got, expected) == nil)
    }

    @Test("7 · 内屏竖（duo-1113-session 第 63 条）stacked")
    func innerPortrait() throws {
        let got = DuoFrames.make(posture: .stacked, inputs: try Self.input("duo-1113-session", 63))
        #expect(DuoCompare.frames(got, Self.stackedInner) == nil)
    }

    @Test("8 · 内屏竖弹键盘（duo-1113-in-port-kb 第 5 条）：和 7 完全相等（键盘不改格子）")
    func innerPortraitKeyboard() throws {
        let got = DuoFrames.make(posture: .stacked, inputs: try Self.input("duo-1113-in-port-kb", 5))
        #expect(DuoCompare.frames(got, Self.stackedInner) == nil)
    }

    @Test("9 · 内屏竖 + span：和 7 完全相等（spanned false，契约 §10 Q3）")
    func innerPortraitIgnoresSpan() throws {
        let got = DuoFrames.make(posture: .stacked, inputs: try Self.input("duo-1113-session", 63), span: true)
        #expect(DuoCompare.frames(got, Self.stackedInner) == nil)
        #expect(!got.spanned)
    }

    @Test("10 · 半开、设备横着（duo-1116-half-port 第 4 条）：和 7 完全相等")
    func halfOpenPortrait() throws {
        let got = DuoFrames.make(posture: .stacked, inputs: try Self.input("duo-1116-half-port", 4))
        #expect(DuoCompare.frames(got, Self.stackedInner) == nil)
    }

    @Test("11 · 分屏左（duo-1113-split-sheet 第 9 条）strip(leading)：条在左、折痕贴着格右边被修掉")
    func splitLeft() throws {
        let got = DuoFrames.make(posture: .strip(edge: .leading), inputs: try Self.input("duo-1113-split-sheet", 9, scene: "0E7DBEB0"))
        #expect(DuoCompare.frames(got, Self.stripSplitLeft) == nil)
    }

    @Test("12 · 分屏左弹键盘（duo-1113-split-kb 最后一条）：同 11，bottomInset 264")
    func splitLeftKeyboard() throws {
        let got = DuoFrames.make(posture: .strip(edge: .leading), inputs: try Self.lastInput("duo-1113-split-kb", scene: "0E7DBEB0"))
        let expected = Self.want(main: Self.rc(84, 0, 371.5, 669),
                                 rail: Self.rail(.leading, Self.rc(0, 0, 84, 669), toolsTop: 0, bottomInset: 264))
        #expect(DuoCompare.frames(got, expected) == nil)
    }

    @Test("13 · 分屏右（duo-1113-split-sheet 第 11 条）strip(trailing)：折痕贴着格左边被修掉")
    func splitRight() throws {
        let got = DuoFrames.make(posture: .strip(edge: .trailing), inputs: try Self.input("duo-1113-split-sheet", 11, scene: "A4B8DDA9"))
        let expected = Self.want(main: Self.rc(13.5, 0, 371.5, 669),
                                 rail: Self.rail(.trailing, Self.rc(385, 0, 84, 669), toolsTop: 124, bottomInset: 34))
        #expect(DuoCompare.frames(got, expected) == nil)
    }

    // MARK: 换姿态那一小段（样子和读数对不上）

    @Test("14 · 分屏左、折痕 (-26.5, 0, 40×669) 还没对齐（duo-1113-split-prom 第 6 条）：折痕碰不到这一格，不修")
    func splitLeftCreaseNotYetAligned() throws {
        let got = DuoFrames.make(posture: .strip(edge: .leading), inputs: try Self.input("duo-1113-split-prom", 6, scene: "0E7DBEB0"))
        let expected = Self.want(main: Self.rc(84, 0, 385, 669),
                                 rail: Self.rail(.leading, Self.rc(0, 0, 84, 669), toolsTop: 0, bottomInset: 34))
        #expect(DuoCompare.frames(got, expected) == nil)
    }

    @Test("16 · 合上的那一刻（duo-1113-session 第 83 条）样子 dual、读数上排不出两格：按读数判出的样子排，等于 strip(trailing) 的排法")
    func closingMoment() throws {
        let inputs = try Self.input("duo-1113-session", 83)
        let got = DuoFrames.make(posture: .dual, inputs: inputs)
        let expected = Self.want(main: Self.rc(0, 0, 382, 678),
                                 rail: Self.rail(.trailing, Self.rc(382, 0, 84, 678), toolsTop: 0, bottomInset: 34))
        #expect(DuoCompare.frames(got, expected) == nil)
        #expect(got == DuoFrames.make(posture: .strip(edge: .trailing), inputs: inputs))
    }

    @Test("18 · 打开的那一刻（duo-1113-session 第 9 条）旧样子 strip(trailing)：toolsTop 取转过来的前摄（整个落在条里），不取只碰到条的那条")
    func openingMoment() throws {
        let got = DuoFrames.make(posture: .strip(edge: .trailing), inputs: try Self.input("duo-1113-session", 9))
        let expected = Self.want(main: Self.rc(0, 0, 867, 669),
                                 rail: Self.rail(.trailing, Self.rc(867, 0, 84, 669), toolsTop: 436.667, bottomInset: 34))
        #expect(DuoCompare.frames(got, expected) == nil)
    }

    @Test("19 · strip 碰到格中间的折痕不修（纯函数边界；新规矩下这条读数一来就换成两格，duo-1113-session 第 11 条）")
    func creaseInTheMiddleOfStrip() throws {
        let got = DuoFrames.make(posture: .strip(edge: .trailing), inputs: try Self.input("duo-1113-session", 11))
        let expected = Self.want(main: Self.rc(0, 0, 867, 669),
                                 rail: Self.rail(.trailing, Self.rc(867, 0, 84, 669), toolsTop: 124, bottomInset: 34))
        #expect(DuoCompare.frames(got, expected) == nil)
    }

    @Test("20 · 转竖的那一刻（duo-1113-session 第 61 条）样子 dual、读数上排不出两格：按读数判出的样子排，等于 stacked 的排法")
    func rotatingToPortraitFirstBeat() throws {
        let got = DuoFrames.make(posture: .dual, inputs: try Self.input("duo-1113-session", 61))
        #expect(DuoCompare.frames(got, Self.stackedInner) == nil)
    }

    @Test("22 · 转横的那一刻（duo-1113-session 第 64 条）样子 stacked、读数上排不出上下两格：按读数判出的样子排，等于 dual 的排法（这一拍没有竖条，没有条）")
    func rotatingToLandscape() throws {
        let got = DuoFrames.make(posture: .stacked, inputs: try Self.input("duo-1113-session", 64))
        let expected = Self.want(main: Self.rc(495.5, 0, 455.5, 669), keeper: Self.rc(0, 0, 455.5, 669), crease: Self.rc(455.5, 0, 40, 669))
        #expect(DuoCompare.frames(got, expected) == nil)
    }

    // MARK: 手造

    /// 内屏横读数（duo-1113-session 第 11 条）上改 条在 leading、安全区 0/84/34/0、状态那条 occlusion 挪到 (0, 0, 84×124)。
    private static func leadingBarInput() throws -> STPostureInputs {
        var i = try input("duo-1113-session", 11)
        i.barEdge = .leading
        i.safe = EdgeInsets(top: 0, leading: 84, bottom: 34, trailing: 0)
        i.occlusions = [STOcclusion(frame: Self.rc(677.333, 21, 58, 37), isActive: false),
                        STOcclusion(frame: Self.rc(0, 0, 84, 124), isActive: true)]
        return i
    }

    @Test("23 · plain：整块，其余 nil / false")
    func plainPosture() {
        let i = STPostureInputs(size: CGSize(width: 951, height: 669),
                                safe: EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 0),
                                barEdge: nil, divisions: [], occlusions: [], sawHinge: true)
        let got = DuoFrames.make(posture: .plain, inputs: i)
        #expect(DuoCompare.frames(got, Self.want(main: Self.rc(0, 0, 951, 669))) == nil)
    }

    @Test("24 · 条在 leading 的 dual（没实测到）：掌柜格仍在左（条的内边到折痕），App 格在右（G1-1）")
    func dualWithLeadingBar() throws {
        let got = DuoFrames.make(posture: .dual, inputs: try Self.leadingBarInput())
        let expected = Self.want(
            main: Self.rc(495.5, 0, 455.5, 669), keeper: Self.rc(84, 0, 371.5, 669), crease: Self.rc(455.5, 0, 40, 669),
            rail: Self.rail(.leading, Self.rc(0, 0, 84, 669), toolsTop: 124, bottomInset: 34))
        #expect(DuoCompare.frames(got, expected) == nil)
    }

    @Test("25 · 条在 leading 的 dual + span：main 撑满条以外，keeper 不变（同 24）")
    func dualWithLeadingBarSpan() throws {
        let got = DuoFrames.make(posture: .dual, inputs: try Self.leadingBarInput(), span: true)
        let expected = Self.want(
            main: Self.rc(84, 0, 867, 669), keeper: Self.rc(84, 0, 371.5, 669), crease: Self.rc(455.5, 0, 40, 669),
            rail: Self.rail(.leading, Self.rc(0, 0, 84, 669), toolsTop: 124, bottomInset: 34), spanned: true)
        #expect(DuoCompare.frames(got, expected) == nil)
    }

    @Test("26 · 窄到放不下条（W = 50、safe.trailing 0）：rail 宽 84，main 宽钳成 0，不出负数")
    func narrowerThanTheRail() {
        let i = STPostureInputs(size: CGSize(width: 50, height: 678),
                                safe: EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 0),
                                barEdge: .trailing, divisions: [], occlusions: [], sawHinge: false)
        let got = DuoFrames.make(posture: .strip(edge: .trailing), inputs: i)
        #expect(got.rail?.frame.width == 84)
        #expect(got.main.width == 0)
        #expect(got.main.height == 678)
        #expect(got.main.minX >= 0)
    }

    @Test("27 · 竖条边丢一拍：样子还是 strip(trailing)，读数没有竖条 ⇒ 条照旧在 trailing（等于第 1 条）")
    func railEdgeDroppedForABeat() throws {
        var inputs = try Self.input("duo-1113-session", 3)
        inputs.barEdge = nil
        let got = DuoFrames.make(posture: .strip(edge: .trailing), inputs: inputs)
        #expect(DuoCompare.frames(got, Self.stripOuter) == nil)
    }
}
