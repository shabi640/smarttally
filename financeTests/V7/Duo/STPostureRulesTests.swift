//
//  STPostureRulesTests.swift
//  financeTests · V7 / Duo（iPhone Duo 适配 D1，契约 docs/v7/duo/CONTRACT.md §2.2、§2.3、§2.5）
//
//  A 实测的每一种姿态（用夹具里的那一条）· B 规则的边界（手造）· C 回放实测夹具（新规矩：靠折痕判的立刻换、第一次定样子等保留区域，逐笔对表）·
//  D 换样子的时序（手造）· E `STLayoutModel` · F 探针在这台 iPhone 上判成手机（真跑一次）。
//  夹具 = D0 / 11-16 的实测读数（financeTests/V7/Duo/Fixtures/，抽取脚本 docs/v7/duo/d1-extract-fixtures.py）。
//

import CoreGraphics
import Observation
import SwiftUI
import Testing
import UIKit
@testable import finance

struct STPostureRulesTests {

    // MARK: 手造读数的底子

    private static let stripT = STPosture.strip(edge: .trailing)
    private static let stripL = STPosture.strip(edge: .leading)

    /// 内屏横 951 × 669、折痕 (455.5, 0, 40 × 669)、条在 trailing（夹具 duo-1113-session 第 11 条的样子）。
    private static func base() -> STPostureInputs {
        STPostureInputs(size: CGSize(width: 951, height: 669),
                        safe: EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84),
                        barEdge: .trailing,
                        divisions: [CGRect(x: 455.5, y: 0, width: 40, height: 669)],
                        occlusions: [STOcclusion(frame: CGRect(x: 867, y: 0, width: 84, height: 124), isActive: true)],
                        sawHinge: true)
    }

    /// 内屏竖 669 × 951、折痕 (0, 455.5, 669 × 40)、没有竖条（夹具 duo-1113-session 第 63 条的样子）。
    private static func basePortrait() -> STPostureInputs {
        STPostureInputs(size: CGSize(width: 669, height: 951),
                        safe: EdgeInsets(top: 82, leading: 0, bottom: 34, trailing: 0),
                        barEdge: nil,
                        divisions: [CGRect(x: 0, y: 455.5, width: 669, height: 40)],
                        occlusions: [STOcclusion(frame: CGRect(x: 525, y: 0, width: 144, height: 82), isActive: true)],
                        sawHinge: true)
    }

    /// 三样都没有、带一条 active occlusion (0, 0, 402 × 54)：普通 iPhone（夹具 duo-1116-phone 第 2 条的样子）。
    private static func bare() -> STPostureInputs {
        STPostureInputs(size: CGSize(width: 402, height: 874),
                        safe: EdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0),
                        barEdge: nil, divisions: [],
                        occlusions: [STOcclusion(frame: CGRect(x: 0, y: 0, width: 402, height: 54), isActive: true)],
                        sawHinge: false)
    }

    // MARK: A · 实测的每一种姿态

    private struct Case {
        let fixture: String
        let seq: Int?          // nil = 取最后一条
        let scene: String?
        let family: STLayoutFamily
        let posture: STPosture?   // nil = 不判（手机）
        var label: String { "\(fixture) · \(seq.map(String.init) ?? "最后一条") · \(scene ?? "-")" }
    }

    @Test("A · 实测的每一种姿态判出的族与样子")
    func measuredPostures() throws {
        let cases: [Case] = [
            Case(fixture: "duo-1116-phone", seq: 1, scene: nil, family: .phone, posture: nil),
            Case(fixture: "duo-1116-phone", seq: 2, scene: nil, family: .phone, posture: nil),
            Case(fixture: "duo-1113-session", seq: 3, scene: nil, family: .duo, posture: Self.stripT),       // 外屏
            Case(fixture: "duo-1113-session", seq: 11, scene: nil, family: .duo, posture: .dual),            // 内屏横、平放
            Case(fixture: "duo-1113-session", seq: 44, scene: nil, family: .duo, posture: .dual),            // 半开、折痕 active
            Case(fixture: "duo-1113-session", seq: 63, scene: nil, family: .duo, posture: .stacked),         // 内屏竖
            Case(fixture: "duo-1116-half-port", seq: 4, scene: nil, family: .duo, posture: .stacked),        // 半开、设备横着
            Case(fixture: "duo-1116-half-sheet", seq: 3, scene: nil, family: .duo, posture: .dual),          // 半开、设备竖着
            Case(fixture: "duo-1113-split-sheet", seq: 9, scene: "0E7DBEB0", family: .duo, posture: Self.stripL),   // 分屏左
            Case(fixture: "duo-1113-split-sheet", seq: 11, scene: "A4B8DDA9", family: .duo, posture: Self.stripT),  // 分屏右
            Case(fixture: "duo-1113-out-kb", seq: 5, scene: nil, family: .duo, posture: Self.stripT),        // 键盘起着
            Case(fixture: "duo-1113-in-land-kb", seq: 5, scene: nil, family: .duo, posture: .dual),
            Case(fixture: "duo-1113-in-port-kb", seq: 5, scene: nil, family: .duo, posture: .stacked),
            Case(fixture: "duo-1113-split-kb", seq: nil, scene: "0E7DBEB0", family: .duo, posture: Self.stripL),
            Case(fixture: "duo-1113-split-kb", seq: nil, scene: "535B8A22", family: .duo, posture: Self.stripT),
        ]
        var diffs: [String] = []
        for c in cases {
            let rs = try DuoFixtures.load(c.fixture)
            let r: DuoReading
            if let seq = c.seq {
                r = try DuoFixtures.at(rs, seq: seq, scene: c.scene)
            } else {
                let last = DuoFixtures.only(rs, scene: try #require(c.scene)).last
                r = try #require(last)
            }
            let family = STPostureRules.family(r.inputs)
            if family != c.family { diffs.append("\(c.label)：族 \(family)，期望 \(c.family)") }
            if let want = c.posture {
                let got = STPostureRules.posture(r.inputs)
                if got != want { diffs.append("\(c.label)：样子 \(got)，期望 \(want)") }
            }
        }
        #expect(diffs.isEmpty)
    }

    // MARK: B · 规则的边界

    @Test("B · 族：barEdge / division / sawHinge 有一样就是 Duo，三样都没有（带 active occlusion）是手机")
    func familyFromAnyOfThree() {
        var onlyBar = Self.bare(); onlyBar.barEdge = .trailing
        var onlyDivision = Self.bare(); onlyDivision.divisions = [CGRect(x: 455.5, y: 0, width: 40, height: 669)]
        var onlyHinge = Self.bare(); onlyHinge.sawHinge = true
        #expect(STPostureRules.family(onlyBar) == .duo)
        #expect(STPostureRules.family(onlyDivision) == .duo)
        #expect(STPostureRules.family(onlyHinge) == .duo)
        #expect(STPostureRules.family(Self.bare()) == .phone)
        #expect(Self.bare().occlusions.first?.isActive == true)
    }

    @Test("B · dual：折痕两边正好 320 / 320 是 dual，一边 319.9 不是（有竖条 → strip，没竖条 → plain）")
    func dualMinPaneWidth() {
        var exact = Self.base()
        exact.size = CGSize(width: 680, height: 669)
        exact.divisions = [CGRect(x: 320, y: 0, width: 40, height: 669)]   // 左 320、右 680 − 360 = 320
        #expect(STPostureRules.posture(exact) == .dual)

        var rightExact = Self.base()
        rightExact.divisions = [CGRect(x: 591, y: 0, width: 40, height: 669)]   // 左 591、右 951 − 631 = 320
        #expect(STPostureRules.posture(rightExact) == .dual)

        var leftShort = Self.base()
        leftShort.divisions = [CGRect(x: 319.9, y: 0, width: 40, height: 669)]
        var rightShort = Self.base()
        rightShort.divisions = [CGRect(x: 591.1, y: 0, width: 40, height: 669)]   // 右 951 − 631.1 = 319.9
        for short in [leftShort, rightShort] {
            #expect(STPostureRules.verticalSplit(short) == nil)
            #expect(STPostureRules.posture(short) == Self.stripT)
            var noBar = short
            noBar.barEdge = nil
            #expect(STPostureRules.posture(noBar) == .plain)
        }
    }

    @Test("B · dual：折痕没竖贯全高不是 dual，在容差（0.5）以内是")
    func dualFullHeight() {
        var shortByOne = Self.base()
        shortByOne.divisions = [CGRect(x: 455.5, y: 0, width: 40, height: 668)]     // 高 = H − 1
        #expect(STPostureRules.verticalSplit(shortByOne) == nil)
        #expect(STPostureRules.posture(shortByOne) == Self.stripT)

        var lowered = Self.base()
        lowered.divisions = [CGRect(x: 455.5, y: 1, width: 40, height: 668)]        // minY = 1、maxY = H
        #expect(STPostureRules.verticalSplit(lowered) == nil)

        var within = Self.base()
        within.divisions = [CGRect(x: 455.5, y: 0.4, width: 40, height: 669 - 0.8)] // minY = 0.4、maxY = H − 0.4
        #expect(STPostureRules.posture(within) == .dual)
    }

    @Test("B · dual：场景竖着时，竖贯全高、两边都 ≥ 320 的竖折痕也不是 dual")
    func dualNeedsLandscapeScene() {
        var portrait = Self.base()
        portrait.size = CGSize(width: 700, height: 951)
        portrait.divisions = [CGRect(x: 320, y: 0, width: 40, height: 951)]        // 左 320、右 700 − 360 = 340
        #expect(STPostureRules.verticalSplit(portrait) == nil)
        #expect(STPostureRules.posture(portrait) == Self.stripT)
    }

    @Test("B · stacked：横贯全宽、上下两边正好 320 / 320 是，一边 319.9 不是，场景横着不算")
    func stackedBoundaries() {
        #expect(STPostureRules.posture(Self.basePortrait()) == .stacked)

        var exact = Self.basePortrait()
        exact.size = CGSize(width: 669, height: 680)
        exact.divisions = [CGRect(x: 0, y: 320, width: 669, height: 40)]           // 上 320、下 680 − 360 = 320
        #expect(STPostureRules.posture(exact) == .stacked)

        var bottomExact = Self.basePortrait()
        bottomExact.divisions = [CGRect(x: 0, y: 591, width: 669, height: 40)]     // 上 591、下 951 − 631 = 320
        #expect(STPostureRules.posture(bottomExact) == .stacked)

        var topShort = Self.basePortrait()
        topShort.divisions = [CGRect(x: 0, y: 319.9, width: 669, height: 40)]
        var bottomShort = Self.basePortrait()
        bottomShort.divisions = [CGRect(x: 0, y: 591.1, width: 669, height: 40)]   // 下 951 − 631.1 = 319.9
        for short in [topShort, bottomShort] {
            #expect(STPostureRules.horizontalSplit(short) == nil)
            #expect(STPostureRules.posture(short) == .plain)
            var withBar = short
            withBar.barEdge = .leading
            #expect(STPostureRules.posture(withBar) == Self.stripL)
        }

        var shortByOne = Self.basePortrait()
        shortByOne.divisions = [CGRect(x: 0, y: 455.5, width: 668, height: 40)]    // 宽 = W − 1
        #expect(STPostureRules.horizontalSplit(shortByOne) == nil)

        var within = Self.basePortrait()
        within.divisions = [CGRect(x: 0.4, y: 455.5, width: 669 - 0.8, height: 40)] // minX = 0.4、maxX = W − 0.4
        #expect(STPostureRules.posture(within) == .stacked)

        var landscape = Self.basePortrait()
        landscape.size = CGSize(width: 951, height: 680)
        landscape.divisions = [CGRect(x: 0, y: 320, width: 951, height: 40)]       // 上 320、下 680 − 360 = 320，但场景是横着的
        #expect(STPostureRules.horizontalSplit(landscape) == nil)
    }

    @Test("B · 先后：dual 条件成立又有竖条 → dual；stacked 条件成立又有竖条（实测 duo-1113-session 第 61 条）→ stacked")
    func dualAndStackedBeatStrip() throws {
        let i = Self.base()
        #expect(i.barEdge != nil)
        #expect(STPostureRules.posture(i) == .dual)

        let session = try DuoFixtures.load("duo-1113-session")
        let r61 = try DuoFixtures.at(session, seq: 61)
        #expect(r61.inputs.barEdge == .trailing)
        #expect(STPostureRules.posture(r61.inputs) == .stacked)
    }

    @Test("B · 两条 division：第一条不合格、第二条合格 → dual，verticalSplit 返回第二条")
    func firstQualifyingDivisionWins() {
        let second = CGRect(x: 455.5, y: 0, width: 40, height: 669)
        var i = Self.base()
        i.divisions = [CGRect(x: 0, y: 0, width: 13.5, height: 669), second]   // 第一条贴着左边：左 0，不够 320
        #expect(STPostureRules.verticalSplit(i) == second)
        #expect(STPostureRules.posture(i) == .dual)
    }

    @Test("B · arrangement：strip / plain → single，dual / stacked → dual")
    func arrangementOfPosture() {
        #expect(STPosture.strip(edge: .leading).arrangement == .single)
        #expect(STPosture.strip(edge: .trailing).arrangement == .single)
        #expect(STPosture.plain.arrangement == .single)
        #expect(STPosture.dual.arrangement == .dual)
        #expect(STPosture.stacked.arrangement == .dual)
    }

    // MARK: C · 回放实测夹具（契约 §2.5 换样子的规矩 + §2.2 第一次定样子）

    /// 样子为 nil = 族已是 duo、样子还在等保留区域。
    private typealias Step = (t: TimeInterval, posture: STPosture?)

    private struct ReplayCase {
        let fixture: String
        let scene: String?     // nil = 夹具里只有一个场景
        let want: [Step]
    }

    @Test("C · 回放实测夹具（新规矩）：每一笔的时刻与样子逐笔等于表")
    func replayMatchesTable() throws {
        let t = Self.stripT, l = Self.stripL
        let cases: [ReplayCase] = [
            ReplayCase(fixture: "duo-1113-session", scene: nil, want: [
                (0.962, nil), (1.032, t), (117.641, .dual), (273.237, .stacked), (297.665, .dual), (302.551, .stacked),
                (332.499, .dual), (416.403, t)]),
            ReplayCase(fixture: "duo-1113-out-kb", scene: nil, want: [(0.761, nil), (0.814, t)]),
            ReplayCase(fixture: "duo-1113-in-land", scene: nil, want: [(0.634, nil), (0.822, .dual)]),
            ReplayCase(fixture: "duo-1113-in-land-kb", scene: nil, want: [(0.642, nil), (0.874, .dual)]),
            ReplayCase(fixture: "duo-1113-in-port", scene: nil, want: [(0.787, .stacked)]),
            ReplayCase(fixture: "duo-1113-in-port-kb", scene: nil, want: [(1.009, .stacked)]),
            ReplayCase(fixture: "duo-1113-split-kb", scene: "0E7DBEB0", want: [(0.596, nil), (0.672, .dual), (2.849, l)]),
            ReplayCase(fixture: "duo-1113-split-kb", scene: "535B8A22", want: [(3.218, t)]),
            ReplayCase(fixture: "duo-1113-split-prom", scene: "0E7DBEB0", want: [(0.590, nil), (0.660, .dual), (2.831, l)]),
            ReplayCase(fixture: "duo-1113-split-prom", scene: "3AA3C2DA", want: [(3.067, t)]),
            ReplayCase(fixture: "duo-1113-split-sheet", scene: "0E7DBEB0", want: [(0.579, nil), (0.654, .dual), (2.826, l)]),
            ReplayCase(fixture: "duo-1113-split-sheet", scene: "A4B8DDA9", want: [(2.991, t)]),
            ReplayCase(fixture: "duo-1113-newscene-std", scene: "84368D76", want: [(0.725, nil), (0.800, .dual)]),
            ReplayCase(fixture: "duo-1113-newscene-std", scene: "0E7DBEB0", want: [(3.240, .dual)]),
            ReplayCase(fixture: "duo-1116-half-port", scene: nil, want: [(1.284, .stacked)]),
            ReplayCase(fixture: "duo-1116-half-sheet", scene: nil, want: [(1.119, nil), (1.331, .dual)]),
            ReplayCase(fixture: "duo-1116-half-alert", scene: nil, want: [(1.060, nil), (1.269, .dual)]),
        ]
        var diffs: [String] = []
        for c in cases {
            let all = try DuoFixtures.load(c.fixture)
            let rs: [DuoReading]
            if let scene = c.scene {
                rs = DuoFixtures.only(all, scene: scene)
            } else {
                rs = all
                if DuoFixtures.scenes(all).count != 1 { diffs.append("\(c.fixture)：本该只有一个场景") }
            }
            if let d = DuoCompare.commits(DuoFixtures.replay(rs), c.want) { diffs.append("\(c.fixture) · \(c.scene ?? "-")：\(d)") }
        }
        #expect(diffs.isEmpty)
    }

    @Test("C · 普通 iPhone 的夹具：回放一笔都没有（族一直是手机）")
    func replayOfPhoneIsEmpty() throws {
        let rs = try DuoFixtures.load("duo-1116-phone")
        #expect(rs.count == 2)
        #expect(DuoFixtures.replay(rs).isEmpty)
    }

    private static let allFixtures = [
        "duo-1113-session", "duo-1113-out-kb", "duo-1113-in-land", "duo-1113-in-land-kb", "duo-1113-in-port", "duo-1113-in-port-kb",
        "duo-1113-split-kb", "duo-1113-split-prom", "duo-1113-split-sheet", "duo-1113-newscene-std",
        "duo-1116-phone", "duo-1116-half-port", "duo-1116-half-sheet", "duo-1116-half-alert",
    ]

    @Test("C · 所有夹具、所有场景：回放完 = 最后一条读数判出来的；每一笔的时刻都正好是某一条读数的时刻")
    func replayInvariantsOnEveryFixtureAndScene() throws {
        var diffs: [String] = []
        var scenesChecked = 0
        for name in Self.allFixtures {
            let all = try DuoFixtures.load(name)
            for scene in DuoFixtures.scenes(all) {
                scenesChecked += 1
                let rs = DuoFixtures.only(all, scene: scene)
                let commits = DuoFixtures.replay(rs)
                let label = "\(name) · \(scene)"
                let last = try #require(rs.last)

                // 回放完的族 / 样子 = 最后一条读数用规则判出来的。
                let wantFamily = STPostureRules.family(last.inputs)
                let gotFamily = commits.last?.family ?? .phone
                if gotFamily != wantFamily { diffs.append("\(label)：回放完的族 \(gotFamily)，最后一条判出 \(wantFamily)") }
                if wantFamily == .duo {
                    let wantPosture = STPostureRules.posture(last.inputs)
                    if commits.last?.posture != wantPosture {
                        diffs.append("\(label)：回放完的样子 \(String(describing: commits.last?.posture))，最后一条判出 \(wantPosture)")
                    }
                } else if !commits.isEmpty {
                    diffs.append("\(label)：手机族不该有任何一笔，得到 \(commits.count) 笔")
                }

                // 每一笔都落在某一条读数的时刻上：录到的数据里没有一笔是「等满 0.35」或「等满 0.3」等出来的。
                for (i, commit) in commits.enumerated() where !rs.contains(where: { DuoCompare.sameTime($0.t, commit.t) }) {
                    diffs.append("\(label)：第 \(i + 1) 笔在 \(commit.t)，不是任何一条读数的时刻")
                }
            }
        }
        #expect(scenesChecked == 18)
        #expect(diffs.isEmpty)
    }

    @Test("C · 录到的数据里 0.35 那条规矩一次都没用上：settle 取 0 回放，每个场景的每一笔完全一样（含时刻）")
    func recordedDataNeverUsesTheSettleRule() throws {
        var diffs: [String] = []
        var scenesChecked = 0
        for name in Self.allFixtures {
            let all = try DuoFixtures.load(name)
            for scene in DuoFixtures.scenes(all) {
                scenesChecked += 1
                let rs = DuoFixtures.only(all, scene: scene)
                let label = "\(name) · \(scene)"
                let normal = DuoFixtures.replay(rs)
                let instant = DuoFixtures.replay(rs, settle: 0)
                guard instant.count == normal.count else {
                    diffs.append("\(label)：settle 0 换了 \(instant.count) 次，0.35 换了 \(normal.count) 次")
                    continue
                }
                for (i, pair) in zip(instant, normal).enumerated()
                where pair.0.family != pair.1.family || pair.0.posture != pair.1.posture || !DuoCompare.sameTime(pair.0.t, pair.1.t) {
                    diffs.append("\(label)：第 \(i + 1) 笔 settle 0 是 (\(pair.0.t), \(String(describing: pair.0.posture)))，0.35 是 (\(pair.1.t), \(String(describing: pair.1.posture)))")
                }
            }
        }
        #expect(scenesChecked == 18)
        #expect(diffs.isEmpty)
    }

    @Test("C · 横着冷启动不再先出一格带条：第一笔是 (启动那一刻, nil)，第一个定下来的样子是 dual；对照 firstWait 取 0 会先出 strip(trailing)")
    func landscapeColdStartDoesNotFlashAStrip() throws {
        let cases: [(fixture: String, scene: String?)] = [
            ("duo-1113-in-land", nil), ("duo-1113-in-land-kb", nil), ("duo-1116-half-sheet", nil), ("duo-1116-half-alert", nil),
            ("duo-1113-split-kb", "0E7DBEB0"), ("duo-1113-split-prom", "0E7DBEB0"), ("duo-1113-split-sheet", "0E7DBEB0"),
            ("duo-1113-newscene-std", "84368D76"),
        ]
        var diffs: [String] = []
        for c in cases {
            let all = try DuoFixtures.load(c.fixture)
            let rs = c.scene.map { DuoFixtures.only(all, scene: $0) } ?? all
            let label = "\(c.fixture) · \(c.scene ?? "-")"
            let first = try #require(rs.first)

            let commits = DuoFixtures.replay(rs)
            if let head = commits.first {
                if head.posture != nil || !DuoCompare.sameTime(head.t, first.t) {
                    diffs.append("\(label)：第一笔是 (\(head.t), \(String(describing: head.posture)))，期望 (\(first.t), nil)")
                }
            } else {
                diffs.append("\(label)：回放一笔都没有")
            }
            guard let decided = commits.firstIndex(where: { $0.posture != nil }) else {
                diffs.append("\(label)：样子一直没定下来")
                continue
            }
            if commits[decided].posture != .dual { diffs.append("\(label)：第一个定下来的样子是 \(String(describing: commits[decided].posture))，期望 dual") }
            if !commits[..<decided].allSatisfy({ $0.posture == nil }) { diffs.append("\(label)：dual 之前出现过别的样子") }

            // 对照：不等保留区域（firstWait 取 0）就会先排成一格带条，说明是这一等修好的。
            let eager = DuoFixtures.replay(rs, firstWait: 0)
            let eagerFirst = eager.first(where: { $0.posture != nil })?.posture
            if eagerFirst != Self.stripT { diffs.append("\(label)：firstWait 取 0 时第一个定下来的样子是 \(String(describing: eagerFirst))，期望 strip(trailing)") }
        }
        #expect(diffs.isEmpty)
    }

    // MARK: D · 换样子的时序（手造）

    /// 外屏：466 × 678、条在 trailing，带保留区域、没有 division → strip(trailing)。
    private static func screenA() -> STPostureInputs {
        STPostureInputs(size: CGSize(width: 466, height: 678),
                        safe: EdgeInsets(top: 0, leading: 0, bottom: 34, trailing: 84),
                        barEdge: .trailing, divisions: [],
                        occlusions: [STOcclusion(frame: CGRect(x: 382, y: 0, width: 84, height: 174), isActive: true)],
                        sawHinge: false)
    }

    private static func withoutRegions(_ i: STPostureInputs) -> STPostureInputs {
        var o = i
        o.occlusions = []
        o.divisions = []
        return o
    }

    private static func withoutBar(_ i: STPostureInputs) -> STPostureInputs {
        var o = i
        o.barEdge = nil
        return o
    }

    private static let settle = STPostureTracker.defaultSettle
    private static let firstWait = STPostureTracker.defaultFirstWait

    /// 外屏定着的 tracker（第一条就带保留区域 → 立刻 strip(trailing)）。
    private static func settledStrip(at t: TimeInterval, settle: TimeInterval = STPostureTracker.defaultSettle) -> STPostureTracker {
        var tr = STPostureTracker(settle: settle)
        tr.receive(screenA(), at: t)
        return tr
    }

    @Test("D · 靠折痕判的立刻换：strip(trailing) 定着，来 base() → dual、来 basePortrait() → stacked，都不等")
    func foldsDecideAtOnce() {
        var landscape = Self.settledStrip(at: 10)
        #expect(landscape.posture == Self.stripT)
        let movedToDual = landscape.receive(Self.base(), at: 11)
        #expect(movedToDual)
        #expect(landscape.posture == .dual)
        #expect(landscape.deadline == nil)

        var portrait = Self.settledStrip(at: 10)
        let movedToStacked = portrait.receive(Self.basePortrait(), at: 11)
        #expect(movedToStacked)
        #expect(portrait.posture == .stacked)
        #expect(portrait.deadline == nil)
    }

    @Test("D · 两格不成立立刻换：dual → 外屏读数 / 内屏竖读数 / 手机读数，stacked → 内屏横读数，都立刻换")
    func brokenTwoPaneChangesAtOnce() {
        var toStrip = STPostureTracker()
        toStrip.receive(Self.base(), at: 10)
        #expect(toStrip.posture == .dual)
        let m1 = toStrip.receive(Self.screenA(), at: 11)
        #expect(m1)
        #expect(toStrip.posture == Self.stripT)
        #expect(toStrip.deadline == nil)

        var toStacked = STPostureTracker()
        toStacked.receive(Self.base(), at: 10)
        let m2 = toStacked.receive(Self.basePortrait(), at: 11)
        #expect(m2)
        #expect(toStacked.posture == .stacked)

        var backToDual = STPostureTracker()
        backToDual.receive(Self.basePortrait(), at: 10)
        #expect(backToDual.posture == .stacked)
        let m3 = backToDual.receive(Self.base(), at: 11)
        #expect(m3)
        #expect(backToDual.posture == .dual)

        var toPlain = STPostureTracker()
        toPlain.receive(Self.base(), at: 10)
        let m4 = toPlain.receive(Self.bare(), at: 11)           // 三样都没有：族粘住，样子立刻是 plain
        #expect(m4)
        #expect(toPlain.family == .duo)
        #expect(toPlain.posture == .plain)
        #expect(toPlain.deadline == nil)
    }

    @Test("D · strip → plain 要等：不换、deadline = t + 0.35；0.349 不换、0.35 换")
    func stripToPlainWaits() throws {
        var tr = Self.settledStrip(at: 10)
        let t: TimeInterval = 20
        let moved = tr.receive(Self.withoutBar(Self.screenA()), at: t)
        #expect(!moved)
        #expect(tr.posture == Self.stripT)
        let deadline = try #require(tr.deadline)
        #expect(DuoCompare.sameTime(deadline, t + Self.settle))
        let early = tr.advance(to: t + 0.349)
        #expect(!early)
        #expect(tr.posture == Self.stripT)
        let onTime = tr.advance(to: t + 0.35)
        #expect(onTime)
        #expect(tr.posture == .plain)
        #expect(tr.deadline == nil)
    }

    @Test("D · 竖条边丢一拍又回来不换样子：样子一直是 strip(trailing)；丢的那一拍上条照旧在 trailing")
    func railEdgeDroppedForABeatDoesNotChangeTheLook() throws {
        var tr = Self.settledStrip(at: 10)
        let t: TimeInterval = 20
        let dropped = Self.withoutBar(Self.screenA())
        let movedOnDrop = tr.receive(dropped, at: t)
        #expect(!movedOnDrop)
        #expect(tr.posture == Self.stripT)
        #expect(tr.deadline != nil)
        // 丢的那一拍上用当时的样子算矩形：竖条边读不到就用上一次的边。
        let frames = DuoFrames.make(posture: try #require(tr.posture), inputs: dropped)
        #expect(frames.rail?.edge == .trailing)

        let movedOnReturn = tr.receive(Self.screenA(), at: t + 0.1)
        #expect(!movedOnReturn)
        #expect(tr.deadline == nil)
        let later = tr.advance(to: t + 10)
        #expect(!later)
        #expect(tr.posture == Self.stripT)
    }

    @Test("D · 竖条换边要等：不换，t + 0.35 换成 strip(leading)")
    func railEdgeSwapWaits() throws {
        var tr = Self.settledStrip(at: 10)
        let t: TimeInterval = 20
        var swapped = Self.screenA()
        swapped.barEdge = .leading
        let moved = tr.receive(swapped, at: t)
        #expect(!moved)
        #expect(tr.posture == Self.stripT)
        let deadline = try #require(tr.deadline)
        #expect(DuoCompare.sameTime(deadline, t + Self.settle))
        let onTime = tr.advance(to: deadline)
        #expect(onTime)
        #expect(tr.posture == Self.stripL)
    }

    @Test("D · 等的时候输入又变了（候选不变）→ 重新计时：deadline = 那一条 + 0.35")
    func inputChangeWhileWaitingRestartsTheClock() throws {
        var tr = Self.settledStrip(at: 10)
        let t: TimeInterval = 20
        tr.receive(Self.withoutBar(Self.screenA()), at: t)
        var keyboard = Self.withoutBar(Self.screenA())
        keyboard.safe.bottom = 304
        tr.receive(keyboard, at: t + 0.2)
        let deadline = try #require(tr.deadline)
        #expect(DuoCompare.sameTime(deadline, t + 0.2 + Self.settle))
        let atFirstDeadline = tr.advance(to: t + Self.settle)    // 「第一条 + 0.35」那一刻不换
        #expect(!atFirstDeadline)
        #expect(tr.posture == Self.stripT)
    }

    @Test("D · 同一份输入重复来（整个值相等）→ 不重新计时：deadline 不变、lastInputChange 还是 t")
    func identicalInputDoesNotRestartTheClock() throws {
        var tr = Self.settledStrip(at: 10)
        let t: TimeInterval = 20
        let noBar = Self.withoutBar(Self.screenA())
        tr.receive(noBar, at: t)
        let before = try #require(tr.deadline)
        let moved = tr.receive(noBar, at: t + 0.3)
        #expect(!moved)
        #expect(tr.deadline == before)
        #expect(tr.lastInputChange == t)
    }

    @Test("D · 调用方漏了定时器：过了 deadline 才来下一条 → receive 自己先把该换的换了")
    func receiveAdvancesFirst() {
        var tr = Self.settledStrip(at: 10)
        let t: TimeInterval = 20
        let noBar = Self.withoutBar(Self.screenA())
        tr.receive(noBar, at: t)
        let moved = tr.receive(noBar, at: t + 1)                // 还是同一份：也只做第 1 步，并返回它
        #expect(moved)
        #expect(tr.posture == .plain)
        #expect(tr.deadline == nil)
    }

    @Test("D · 第一次定样子等保留区域：只剩竖条 → duo、posture nil、deadline = t0 + 0.3；区域一来立刻定")
    func firstDecisionWaitsForRegions() throws {
        var tr = STPostureTracker()
        var phoneLike = Self.bare()
        phoneLike.occlusions = []
        let phoneMoved = tr.receive(phoneLike, at: 1)           // 还是手机
        #expect(!phoneMoved)
        #expect(tr.family == .phone)

        let t0: TimeInterval = 2
        let moved = tr.receive(Self.withoutRegions(Self.base()), at: t0)   // 只剩竖条
        #expect(moved)
        #expect(tr.family == .duo)
        #expect(tr.posture == nil)
        #expect(tr.arrangement == .single)
        let deadline = try #require(tr.deadline)
        #expect(DuoCompare.sameTime(deadline, t0 + Self.firstWait))

        let arrived = tr.receive(Self.base(), at: t0 + 0.188)    // 区域来了：立刻定，不等满 0.3
        #expect(arrived)
        #expect(tr.posture == .dual)
        #expect(tr.deadline == nil)
    }

    @Test("D · 等满 0.3：只剩竖条的读数之后不再来 → 0.299 不定、0.3 定成 strip(trailing)")
    func firstWaitExpires() {
        var tr = STPostureTracker()
        let t0: TimeInterval = 2
        tr.receive(Self.withoutRegions(Self.base()), at: t0)
        let early = tr.advance(to: t0 + 0.299)
        #expect(!early)
        #expect(tr.posture == nil)
        let onTime = tr.advance(to: t0 + 0.3)
        #expect(onTime)
        #expect(tr.posture == Self.stripT)
    }

    @Test("D · 只靠铰链判成 duo、区域没来：posture nil；等满 0.3 → plain")
    func hingeOnlyFamily() {
        var tr = STPostureTracker()
        var input = Self.bare()
        input.occlusions = []
        input.sawHinge = true
        let t0: TimeInterval = 2
        let moved = tr.receive(input, at: t0)
        #expect(moved)
        #expect(tr.family == .duo)
        #expect(tr.posture == nil)
        let onTime = tr.advance(to: t0 + Self.firstWait)
        #expect(onTime)
        #expect(tr.posture == .plain)
    }

    @Test("D · 第一条就带保留区域 → 立刻 strip(trailing)，没有 deadline")
    func firstReadingWithRegionsDecidesAtOnce() {
        var tr = STPostureTracker()
        let moved = tr.receive(Self.screenA(), at: 1)
        #expect(moved)
        #expect(tr.family == .duo)
        #expect(tr.posture == Self.stripT)
        #expect(tr.deadline == nil)
    }

    @Test("D · 手机族：deadline 恒为 nil、posture 恒为 nil")
    func phoneFamilyNeverHasADeadline() {
        var tr = STPostureTracker()
        var wide = Self.bare(); wide.size = CGSize(width: 440, height: 956)
        for (i, reading) in [Self.bare(), wide, Self.bare()].enumerated() {
            tr.receive(reading, at: TimeInterval(i))
            #expect(tr.family == .phone)
            #expect(tr.posture == nil)
            #expect(tr.deadline == nil)
        }
        let moved = tr.advance(to: 1_000)
        #expect(!moved)
        #expect(tr.posture == nil)
        #expect(tr.arrangement == .single)
    }

    @Test("D · 参数：默认 settle 0.35、firstWait 0.3；settle 0.1 时 strip → plain 在 t + 0.1；firstWait 0.05 时第一次定样子在 t0 + 0.05")
    func parameters() throws {
        #expect(STPostureTracker().settle == 0.35)
        #expect(STPostureTracker().firstWait == 0.3)

        var quick = Self.settledStrip(at: 10, settle: 0.1)
        let t: TimeInterval = 20
        quick.receive(Self.withoutBar(Self.screenA()), at: t)
        let deadline = try #require(quick.deadline)
        #expect(DuoCompare.sameTime(deadline, t + 0.1))

        var eager = STPostureTracker(firstWait: 0.05)
        let t0: TimeInterval = 2
        eager.receive(Self.withoutRegions(Self.base()), at: t0)
        let eagerDeadline = try #require(eager.deadline)
        #expect(DuoCompare.sameTime(eagerDeadline, t0 + 0.05))
        let moved = eager.advance(to: t0 + 0.05)
        #expect(moved)
        #expect(eager.posture == Self.stripT)
    }

    // MARK: E · STLayoutModel

    /// 可调的时钟 + 把 `wake(after, action)` 收进数组、由测试手动调。
    @MainActor
    final class ModelHarness {
        var now: TimeInterval = 100
        private(set) var wakes: [(after: TimeInterval, action: @MainActor () -> Void)] = []
        var model: STLayoutModel!

        init() {
            model = STLayoutModel(clock: { [unowned self] in self.now },
                                  wake: { [unowned self] after, action in self.wakes.append((after, action)) })
        }
    }

    @Test("E · 第一条就带保留区域 → duo、strip(trailing)，没有排 wake")
    @MainActor
    func modelFirstReading() {
        let h = ModelHarness()
        h.model.receive(Self.screenA())
        #expect(h.model.family == .duo)
        #expect(h.model.posture == Self.stripT)
        #expect(h.model.arrangement == .single)
        #expect(h.wakes.isEmpty)
        #expect(h.model.frames?.rail != nil)
    }

    @Test("E · 第一条没有保留区域 → duo、posture nil、frames nil，排一次 wake（0.3）；时刻拨到 +0.3 调它 → strip(trailing)")
    @MainActor
    func modelWaitsForRegions() throws {
        let h = ModelHarness()
        h.model.receive(Self.withoutRegions(Self.screenA()))
        #expect(h.model.family == .duo)
        #expect(h.model.posture == nil)
        #expect(h.model.frames == nil)
        #expect(h.wakes.count == 1)
        let first = try #require(h.wakes.first)
        #expect(DuoCompare.sameTime(first.after, Self.firstWait))
        h.now = 100 + Self.firstWait
        first.action()
        #expect(h.model.posture == Self.stripT)
        #expect(h.model.frames != nil)
    }

    @Test("E · 同上，但 +0.1 时来了带区域的读数 → 立刻 strip(trailing)；再调第一次排的那个 wake → 什么都不变")
    @MainActor
    func modelRegionsArriveBeforeTheWait() throws {
        let h = ModelHarness()
        h.model.receive(Self.withoutRegions(Self.screenA()))
        let first = try #require(h.wakes.first)
        h.now = 100.1
        h.model.receive(Self.screenA())
        #expect(h.model.posture == Self.stripT)
        #expect(h.wakes.count == 1)                              // 定下来了没有待办：不再排
        h.now = 100 + Self.firstWait
        first.action()
        #expect(h.model.posture == Self.stripT)
        #expect(h.wakes.count == 1)
    }

    @Test("E · strip → plain：排 wake（0.35）；中途输入变了再排一次；第一个是过期的（不换），第二个才换成 plain")
    @MainActor
    func modelStripToPlainWithStaleWake() throws {
        let h = ModelHarness()
        h.model.receive(Self.screenA())
        h.now = 101
        let noBar = Self.withoutBar(Self.screenA())
        h.model.receive(noBar)
        #expect(h.model.posture == Self.stripT)
        #expect(h.wakes.count == 1)
        let first = try #require(h.wakes.first)
        #expect(DuoCompare.sameTime(first.after, Self.settle))
        h.now = 101.2
        var keyboard = noBar
        keyboard.safe.bottom = 304
        h.model.receive(keyboard)
        #expect(h.wakes.count == 2)
        h.now = 101 + Self.settle
        first.action()                                           // 过期的 token
        #expect(h.model.posture == Self.stripT)
        h.now = 101.2 + Self.settle
        h.wakes[1].action()
        #expect(h.model.posture == .plain)
        #expect(h.model.inputs == keyboard)
    }

    @Test("E · 手机读数 → frames 是 nil；dual 时把 span 设 true → frames.spanned 为 true")
    @MainActor
    func modelFramesAndSpan() throws {
        let phone = ModelHarness()
        phone.model.receive(Self.bare())
        #expect(phone.model.family == .phone)
        #expect(phone.model.posture == nil)
        #expect(phone.model.frames == nil)
        #expect(phone.wakes.isEmpty)

        let h = ModelHarness()
        h.model.receive(Self.base())                             // 第一次就是 dual
        #expect(h.model.posture == .dual)
        #expect(h.model.frames?.spanned == false)
        h.model.span = true
        let frames = try #require(h.model.frames)
        #expect(frames.spanned)
        #expect(DuoCompare.same(frames.main, CGRect(x: 0, y: 0, width: 867, height: 669)))
    }

    @Test("E · 同族同样子的新读数不让 family 的观察者收到通知（RootComposition 只读 family）")
    @MainActor
    func modelDoesNotNotifyFamilyReaders() {
        final class Flag { var fired = false }
        let h = ModelHarness()
        h.model.receive(Self.screenA())
        let flag = Flag()
        withObservationTracking {
            _ = h.model.family
        } onChange: {
            flag.fired = true
        }
        var other = Self.screenA()
        other.safe.bottom = 264
        h.model.receive(other)
        #expect(h.model.inputs == other)
        #expect(!flag.fired)
    }

    // MARK: F · 探针在这台 iPhone 上判成手机（真跑一次，不是回放）

    @Test("F · 普通 iPhone 上跑 STPostureProbe：判成手机，读数与实测一致", .v7Serial)
    @MainActor
    func probeOnThisPhoneReadsAsPhone() async throws {
        guard #available(iOS 27.1, *) else {
            Issue.record("这台设备不是 iOS 27.1+，STPostureProbe 不可用，这一条没法真跑")
            return
        }
        let model = STLayoutModel()
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = try #require(scenes.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Color.clear.background { STPostureProbe(model: model) })
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        // 最多等 3 秒：普通 iPhone 的保留区域比第一条读数晚 0.227 s 才来（夹具 duo-1116-phone 第 1 → 2 条）。
        for _ in 0..<60 {
            if let inputs = model.inputs, !inputs.occlusions.isEmpty { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        let inputs = try #require(model.inputs)
        #expect(model.family == .phone)
        #expect(model.posture == nil)
        #expect(inputs.size == CGSize(width: 402, height: 874))
        #expect(inputs.safe == EdgeInsets(top: 62, leading: 0, bottom: 34, trailing: 0))
        #expect(inputs.barEdge == nil)
        #expect(inputs.divisions.isEmpty)
        #expect(inputs.occlusions == [STOcclusion(frame: CGRect(x: 0, y: 0, width: 402, height: 54), isActive: true)])
        #expect(inputs.sawHinge == false)
        #expect(inputs.regularWidth == false, "第 ⑤ 轮：普通 iPhone 竖着是 compact")
    }

    // MARK: G · 第 ⑤ 轮：内屏竖着冷启动不先出一整格（契约 §2.2，RULINGS G8 照类推定）

    /// 实测（2026-12-20，Duo 模拟器竖着冷启动 3 趟）的第一条读数：669 × 951、安全区 82 / 0 / 34 / 0、没竖条、没有保留区域、铰链没回调，尺寸类别 regular。
    private static func portraitFirstReading() -> STPostureInputs {
        var i = Self.withoutRegions(Self.basePortrait())
        i.sawHinge = false
        i.regularWidth = true
        return i
    }

    @Test("G · 族：regular 一样就是 Duo；同一条读数不是 regular（改前）是手机；普通 iPhone 的读数不变")
    func regularWidthAloneMeansDuo() {
        #expect(STPostureRules.family(Self.portraitFirstReading()) == .duo)
        var before = Self.portraitFirstReading()
        before.regularWidth = false
        #expect(STPostureRules.family(before) == .phone, "改前：要等折痕来才认得出")
        #expect(STPostureRules.family(Self.bare()) == .phone)
        #expect(Self.bare().regularWidth == false, "默认 false（回放夹具没录这一样）")
    }

    @Test("G · 猜的折痕：669 × 951 → (0, 455.5, 669 × 40)，和实测一样；不是 regular / 有竖条 / 横着 / 已有折痕 / 两半不够高都不猜")
    func predictedFoldMatchesTheMeasuredOne() throws {
        let guess = try #require(STPostureRules.predictedStacked(Self.portraitFirstReading()))
        #expect(guess.divisions == Self.basePortrait().divisions)
        #expect(guess.divisions == [CGRect(x: 0, y: 455.5, width: 669, height: 40)])
        #expect(STPostureRules.posture(guess) == .stacked)
        // 只加了折痕，别的一样都没动
        var rest = guess
        rest.divisions = []
        #expect(rest == Self.portraitFirstReading())
        // 猜出来的排法和实测折痕来了之后的排法一点不差
        #expect(DuoFrames.make(posture: .stacked, inputs: guess) == DuoFrames.make(posture: .stacked, inputs: Self.basePortrait()))

        var compact = Self.portraitFirstReading(); compact.regularWidth = false
        var bar = Self.portraitFirstReading(); bar.barEdge = .trailing
        var landscape = Self.withoutRegions(Self.base()); landscape.barEdge = nil; landscape.regularWidth = true
        var hasFold = Self.basePortrait(); hasFold.regularWidth = true; hasFold.occlusions = []
        var short = Self.portraitFirstReading(); short.size = CGSize(width: 669, height: 679)   // 猜出来两半各 319.5（< 320）
        for (name, i) in [("compact", compact), ("有竖条", bar), ("横着", landscape), ("已有折痕", hasFold), ("两半不够高", short)] {
            #expect(STPostureRules.predictedStacked(i) == nil, "\(name)")
        }
    }

    @Test("G · 竖着冷启动：第一条读数就定成 stacked（不等区域；deadline 是猜的到期 t0 + 5）；铰链先来也不掉成 plain；折痕来了样子不动、只换成实测读数")
    func portraitColdStartDecidesStackedAtOnce() throws {
        var tr = STPostureTracker()
        let t0: TimeInterval = 2
        let moved = tr.receive(Self.portraitFirstReading(), at: t0)
        #expect(moved)
        #expect(tr.family == .duo)
        #expect(tr.posture == .stacked)
        #expect(tr.arrangement == .dual)
        #expect(tr.predicted)
        // 加固（复核 1b）：猜的有到期 —— deadline 是 t0 + 5.0（不是 firstWait 的 t0 + 0.3）
        let expiry = try #require(tr.deadline)
        #expect(DuoCompare.sameTime(expiry, t0 + STPostureTracker.defaultPredictionExpiry), "不等 firstWait，只等猜的到期")
        let guess = try #require(tr.inputs)
        #expect(guess.divisions == [CGRect(x: 0, y: 455.5, width: 669, height: 40)])
        let expired = tr.advance(to: t0 + Self.firstWait)
        #expect(!expired, "等满 0.3 也不换")

        // 区域没来、铰链先来了（读数整个值变了）：接着用猜的，不掉成 plain
        var hinge = Self.portraitFirstReading()
        hinge.sawHinge = true
        let hingeMoved = tr.receive(hinge, at: t0 + 0.2)
        #expect(!hingeMoved)
        #expect(tr.posture == .stacked && tr.predicted)
        #expect(tr.inputs?.divisions == guess.divisions && tr.inputs?.sawHinge == true)

        // 折痕来了（实测 0.43–1.20 s 后）：样子不变、不算一次变化；inputs 换成实测的那条、不再猜
        var real = Self.basePortrait()
        real.regularWidth = true
        let realMoved = tr.receive(real, at: t0 + 0.62)
        #expect(!realMoved)
        #expect(tr.posture == .stacked)
        #expect(!tr.predicted)
        #expect(tr.inputs == real)
        #expect(tr.deadline == nil)
    }

    @Test("G · 猜着的时候转横了 / 来了竖条：不再猜，照 §2.5 第 2 条立刻换（stacked 是靠折痕判的）")
    func predictionStopsWhenTheReadingNoLongerFits() {
        var tr = STPostureTracker()
        tr.receive(Self.portraitFirstReading(), at: 2)
        var turned = Self.withoutRegions(Self.base())
        turned.regularWidth = true
        let moved = tr.receive(turned, at: 2.1)
        #expect(moved)
        #expect(!tr.predicted)
        #expect(tr.posture == Self.stripT)
        #expect(tr.inputs == turned)
    }

    @Test("G · 横着冷启动不受影响：第一条有竖条、regular ⇒ 照旧等区域（posture nil、deadline t0 + 0.3）")
    func landscapeColdStartStillWaitsForRegions() throws {
        var tr = STPostureTracker()
        var first = Self.withoutRegions(Self.base())
        first.sawHinge = false
        first.regularWidth = true
        let t0: TimeInterval = 2
        let firstMoved = tr.receive(first, at: t0)
        #expect(firstMoved)
        #expect(tr.family == .duo)
        #expect(tr.posture == nil)
        #expect(!tr.predicted)
        let deadline = try #require(tr.deadline)
        #expect(DuoCompare.sameTime(deadline, t0 + Self.firstWait))
    }

    @Test("G · STLayoutModel：竖着第一条读数 ⇒ duo、stacked、frames 是上下两格；只排一个猜的到期 wake（5 s）")
    @MainActor
    func modelPortraitFirstReading() throws {
        let h = ModelHarness()
        h.model.receive(Self.portraitFirstReading())
        #expect(h.model.family == .duo)
        #expect(h.model.posture == .stacked)
        #expect(h.model.arrangement == .dual)
        #expect(h.wakes.count == 1, "加固：猜的到期")
        #expect(DuoCompare.sameTime(try #require(h.wakes.first).after, STPostureTracker.defaultPredictionExpiry))
        let frames = try #require(h.model.frames)
        #expect(frames.main == CGRect(x: 0, y: 0, width: 669, height: 455.5))
        #expect(frames.keeper == CGRect(x: 0, y: 495.5, width: 669, height: 455.5))
    }

    // MARK: G · 第 ⑤ 轮加固（总控 12-20 照复核定的：猜的会到期、短边闸、猜着时只认 division）

    @Test("G · 猜着时折痕一直不来：到 familySince + 5 丢掉猜的、按真读数排成 plain（= 改前等满 0.3 之后的排法）；之后折痕来了照常立刻两格")
    func predictionExpiresWhenTheFoldNeverComes() throws {
        var tr = STPostureTracker()
        let t0: TimeInterval = 2
        tr.receive(Self.portraitFirstReading(), at: t0)
        var hinge = Self.portraitFirstReading()
        hinge.sawHinge = true
        tr.receive(hinge, at: t0 + 0.2)
        #expect(tr.observed == hinge, "真读数另存")
        #expect(tr.inputs?.divisions == [CGRect(x: 0, y: 455.5, width: 669, height: 40)], "排版用的仍是猜的")
        let early = tr.advance(to: t0 + 1.99)
        #expect(!early && tr.posture == .stacked && tr.predicted, "还没到期")
        let early2 = tr.advance(to: t0 + 4.99)
        #expect(!early2 && tr.posture == .stacked && tr.predicted, "2 s 过了也还没到期（到期 5 s）")
        let expired = tr.advance(to: t0 + STPostureTracker.defaultPredictionExpiry)
        #expect(expired)
        #expect(!tr.predicted)
        #expect(tr.posture == .plain)
        #expect(tr.inputs == hinge, "排版换回真读数")
        #expect(tr.deadline == nil)
        // 改前同一串读数（不是 regular）：铰链来了才认 Duo、等满 0.3 定成 plain —— 落点一样
        var old = STPostureTracker()
        var oldFirst = Self.portraitFirstReading(); oldFirst.regularWidth = false
        var oldHinge = hinge; oldHinge.regularWidth = false
        old.receive(oldFirst, at: t0)
        old.receive(oldHinge, at: t0 + 0.2)
        old.advance(to: t0 + 0.2 + Self.firstWait)
        #expect(old.posture == tr.posture)
        // 到期之后折痕才来：照 §2.5 第 1 条立刻换成 stacked
        var real = Self.basePortrait(); real.regularWidth = true
        let late = tr.receive(real, at: t0 + 3)
        #expect(late && tr.posture == .stacked && !tr.predicted)
    }

    @Test("G · 猜着时 occlusion 比 division 先到：不算折痕来了，接着两格、不闪成一格；division 来了样子不动")
    func occlusionBeforeDivisionDoesNotFlash() {
        var tr = STPostureTracker()
        let t0: TimeInterval = 2
        tr.receive(Self.portraitFirstReading(), at: t0)
        var occOnly = Self.portraitFirstReading()
        occOnly.occlusions = Self.basePortrait().occlusions
        occOnly.sawHinge = true
        let first = tr.receive(occOnly, at: t0 + 0.4)
        #expect(!first, "没变")
        #expect(tr.posture == .stacked && tr.predicted)
        #expect(tr.inputs?.divisions == [CGRect(x: 0, y: 455.5, width: 669, height: 40)])
        #expect(tr.observed == occOnly)
        var real = Self.basePortrait(); real.regularWidth = true
        let second = tr.receive(real, at: t0 + 0.45)
        #expect(!second)
        #expect(tr.posture == .stacked && !tr.predicted && tr.inputs == real)
    }

    @Test("G · 短边闸：regular 但短边 < 640（iPad 兼容窗口 410 × 1180、Pro Max 竖 440 × 956 / 横 956 × 440）⇒ 不判 Duo、不猜；内屏 669 照样过")
    func regularNeedsAShortSideThatFitsTwoPanes() {
        for (name, size) in [("iPad 兼容窗口", CGSize(width: 410, height: 1180)), ("Pro Max 竖着", CGSize(width: 440, height: 956)),
                             ("Pro Max 横着", CGSize(width: 956, height: 440)), ("短边 639", CGSize(width: 639, height: 1000))] {
            var i = Self.portraitFirstReading()
            i.size = size
            #expect(!STPostureRules.wideRegular(i), "\(name)")
            #expect(STPostureRules.family(i) == .phone, "\(name)")
            #expect(STPostureRules.predictedStacked(i) == nil, "\(name)")
            var tr = STPostureTracker()
            tr.receive(i, at: 2)
            #expect(tr.family == .phone && tr.posture == nil && !tr.predicted, "\(name)")
        }
        var edge = Self.portraitFirstReading(); edge.size = CGSize(width: 640, height: 1000)
        #expect(STPostureRules.wideRegular(edge) && STPostureRules.family(edge) == .duo, "短边正好 640")
        #expect(STPostureRules.wideRegular(Self.portraitFirstReading()), "内屏竖着 669")
        var land = Self.withoutRegions(Self.base()); land.regularWidth = true
        #expect(STPostureRules.wideRegular(land), "内屏横着 951 × 669")
    }

    @Test("G · STLayoutModel：折痕一直不来 ⇒ 到期的 wake 跑了就变成 plain、frames 是一整格")
    @MainActor
    func modelPredictionExpires() throws {
        let h = ModelHarness()
        h.model.receive(Self.portraitFirstReading())
        let wake = try #require(h.wakes.first)
        h.now += wake.after
        wake.action()
        #expect(h.model.posture == .plain)
        #expect(h.model.arrangement == .single)
        let frames = try #require(h.model.frames)
        #expect(frames.keeper == nil)
    }

    @Test("G · 折痕 0.6 s 到了以后，猜的到期那个旧 wake 响了：排法不变（stacked、真读数）、也没有新的待办")
    @MainActor
    func staleExpiryWakeAfterTheFoldArrivedChangesNothing() throws {
        let h = ModelHarness()
        h.model.receive(Self.portraitFirstReading())
        let stale = try #require(h.wakes.first, "猜的到期那个 wake")
        #expect(DuoCompare.sameTime(stale.after, STPostureTracker.defaultPredictionExpiry))
        h.now += 0.6
        var real = Self.basePortrait(); real.regularWidth = true
        h.model.receive(real)
        #expect(h.model.posture == .stacked && h.model.arrangement == .dual)
        let frames = try #require(h.model.frames)
        let wakesBefore = h.wakes.count
        h.now = 100 + STPostureTracker.defaultPredictionExpiry
        stale.action()
        #expect(h.model.posture == .stacked && h.model.arrangement == .dual, "旧闹钟响了排法不变")
        #expect(h.model.frames == frames, "框一个没动")
        #expect(h.wakes.count == wakesBefore, "也没有排新的 wake（没有待办）")
        // 纯值层同一件事：折痕来了之后到期时刻到了，advance 不换、没有 deadline
        var tr = STPostureTracker()
        tr.receive(Self.portraitFirstReading(), at: 2)
        tr.receive(real, at: 2.6)
        #expect(tr.deadline == nil)
        let changed = tr.advance(to: 2 + STPostureTracker.defaultPredictionExpiry)
        #expect(!changed)
        #expect(tr.posture == .stacked && tr.inputs == real)
    }
}
