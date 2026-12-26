//
//  DuoFixtures.swift
//  financeTests · V7 / Duo（iPhone Duo 适配 D1）
//
//  读实测夹具（Fixtures/duo-*.jsonl，来源与抽取脚本见 docs/v7/duo/d1-extract-fixtures.py）、按读数回放换样子的规矩、比矩形与时刻的小工具。
//  ⛔ 不给任何已有类型加 extension、不写全局函数：小工具都是本文件自己类型里的 static func。
//
//  夹具一行 = 某个场景在某一刻的探针读数：
//    {"src":…,"seq":61,"t":273.237,"scene":"84368D76","size":[669,951],"safe":[82,0,34,0],"bar":"trailing",
//     "div":[[0,455.5,669,40,false]],"occ":[[611,677.333,37,58,false],[585,0,84,124,true]],"hinge":"fullyOpen"}
//  `safe` 的次序是 [top, leading, bottom, trailing]；`div` / `occ` 每条 [x, y, w, h, isActive]；t 是原件的 sinceLaunch（秒）。
//

import CoreGraphics
import Foundation
import SwiftUI
@testable import finance

/// `Bundle(for:)` 要一个类当锚点（Swift Testing 的 struct 不行）。
final class DuoFixtureAnchor {}

/// 夹具里的一条读数（一个场景、一个时刻）。
struct DuoReading: Equatable {
    let src: String
    let seq: Int
    let t: TimeInterval
    let scene: String
    let inputs: STPostureInputs
    let hinge: String?
}

/// 回放时每一次「族或样子变了」记一笔。
struct DuoCommit: Equatable {
    let t: TimeInterval
    let family: STLayoutFamily
    let posture: STPosture?
}

enum DuoFixtures {

    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    // MARK: 读

    /// 同步组拷资源时可能拍平，所以先找 `Fixtures/` 子目录，找不到再找包的根上。
    static func url(_ name: String) -> URL? {
        let bundle = Bundle(for: DuoFixtureAnchor.self)
        return bundle.url(forResource: name, withExtension: "jsonl", subdirectory: "Fixtures")
            ?? bundle.url(forResource: name, withExtension: "jsonl")
    }

    private struct Entry: Decodable {
        let rect: CGRect
        let isActive: Bool
        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            let x = try c.decode(Double.self), y = try c.decode(Double.self)
            let w = try c.decode(Double.self), h = try c.decode(Double.self)
            rect = CGRect(x: x, y: y, width: w, height: h)
            isActive = try c.decode(Bool.self)
        }
    }

    private struct Row: Decodable {
        let src: String
        let seq: Int
        let t: Double
        let scene: String
        let size: [Double]
        let safe: [Double]
        let bar: String?
        let div: [Entry]
        let occ: [Entry]
        let hinge: String?
    }

    /// 读一份夹具。`sawHinge` 在加载时算：**同一个场景**里到这一行为止（含这一行）出现过 `hinge != nil` 就是 true。
    static func load(_ name: String) throws -> [DuoReading] {
        guard let url = url(name) else { throw Failure(description: "测试包里找不到夹具 \(name).jsonl") }
        let text = try String(contentsOf: url, encoding: .utf8)
        let decoder = JSONDecoder()
        var sawHinge: [String: Bool] = [:]
        var readings: [DuoReading] = []
        for line in text.split(separator: "\n") where !line.isEmpty {
            let row = try decoder.decode(Row.self, from: Data(line.utf8))
            guard row.size.count == 2, row.safe.count == 4 else {
                throw Failure(description: "\(name) 第 \(row.seq) 条的 size / safe 长度不对")
            }
            if row.hinge != nil { sawHinge[row.scene] = true }
            let edge: HorizontalEdge?
            switch row.bar {
            case "leading": edge = .leading
            case "trailing": edge = .trailing
            case nil: edge = nil
            case let other?: throw Failure(description: "\(name) 第 \(row.seq) 条的 bar 不认识：\(other)")
            }
            let inputs = STPostureInputs(
                size: CGSize(width: row.size[0], height: row.size[1]),
                safe: EdgeInsets(top: row.safe[0], leading: row.safe[1], bottom: row.safe[2], trailing: row.safe[3]),
                barEdge: edge,
                divisions: row.div.map(\.rect),
                occlusions: row.occ.map { STOcclusion(frame: $0.rect, isActive: $0.isActive) },
                sawHinge: sawHinge[row.scene] ?? false)
            readings.append(DuoReading(src: row.src, seq: row.seq, t: row.t, scene: row.scene, inputs: inputs, hinge: row.hinge))
        }
        return readings
    }

    /// 场景名，按第一次出现的先后。
    static func scenes(_ rs: [DuoReading]) -> [String] {
        var seen: [String] = []
        for r in rs where !seen.contains(r.scene) { seen.append(r.scene) }
        return seen
    }

    static func only(_ rs: [DuoReading], scene: String) -> [DuoReading] {
        rs.filter { $0.scene == scene }
    }

    /// 按 seq 取一条；`scene` 为 nil 时要求这个 seq 只有一个场景。
    static func at(_ rs: [DuoReading], seq: Int, scene: String? = nil) throws -> DuoReading {
        let hits = rs.filter { $0.seq == seq && (scene == nil || $0.scene == scene) }
        guard let first = hits.first else { throw Failure(description: "没有 seq \(seq)（场景 \(scene ?? "任一")）这一条") }
        guard hits.count == 1 else { throw Failure(description: "seq \(seq) 有 \(hits.count) 个场景，要指定 scene") }
        return first
    }

    // MARK: 回放

    /// 把同一个场景的读数按时间喂给换样子的状态机（STPostureTracker），每次族 / 样子变了记一笔。
    /// 先把到点的 deadline 一个个走完（时刻 = deadline 本身），再收这一条读数（收的时候变了就记在读数的时刻上）；最后剩下的 deadline 也走完。
    static func replay(_ rs: [DuoReading], settle: TimeInterval = STPostureTracker.defaultSettle,
                       firstWait: TimeInterval = STPostureTracker.defaultFirstWait) -> [DuoCommit] {
        var tracker = STPostureTracker(settle: settle, firstWait: firstWait)
        var commits: [DuoCommit] = []
        for r in rs {
            while let d = tracker.deadline, d <= r.t {
                tracker.advance(to: d)
                commits.append(DuoCommit(t: d, family: tracker.family, posture: tracker.posture))
            }
            if tracker.receive(r.inputs, at: r.t) {
                commits.append(DuoCommit(t: r.t, family: tracker.family, posture: tracker.posture))
            }
        }
        while let d = tracker.deadline {
            tracker.advance(to: d)
            commits.append(DuoCommit(t: d, family: tracker.family, posture: tracker.posture))
        }
        return commits
    }
}

/// 矩形和时刻的比较：矩形每个分量 0.001，时刻 1e-6。返回 nil = 相等，否则是一句说明（`#expect(diff == nil)` 红的时候能直接读到）。
enum DuoCompare {

    static let rectTolerance: CGFloat = 0.001
    static let timeTolerance: TimeInterval = 1e-6

    static func same(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) <= rectTolerance }

    static func same(_ a: CGRect, _ b: CGRect) -> Bool {
        same(a.minX, b.minX) && same(a.minY, b.minY) && same(a.width, b.width) && same(a.height, b.height)
    }

    static func same(_ a: CGRect?, _ b: CGRect?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case let (x?, y?): return same(x, y)
        default: return false
        }
    }

    static func sameTime(_ a: TimeInterval, _ b: TimeInterval) -> Bool { abs(a - b) <= timeTolerance }

    static func rect(_ got: CGRect?, _ want: CGRect?, _ label: String) -> String? {
        same(got, want) ? nil : "\(label)：得到 \(describe(got))，期望 \(describe(want))"
    }

    static func rail(_ got: DuoRail?, _ want: DuoRail?, _ label: String) -> String? {
        switch (got, want) {
        case (nil, nil): return nil
        case let (g?, w?):
            if g.edge != w.edge { return "\(label).edge：得到 \(g.edge)，期望 \(w.edge)" }
            if let d = rect(g.frame, w.frame, "\(label).frame") { return d }
            if !same(g.toolsTop, w.toolsTop) { return "\(label).toolsTop：得到 \(g.toolsTop)，期望 \(w.toolsTop)" }
            if !same(g.bottomInset, w.bottomInset) { return "\(label).bottomInset：得到 \(g.bottomInset)，期望 \(w.bottomInset)" }
            return nil
        default: return "\(label)：得到 \(got.map { "\($0)" } ?? "nil")，期望 \(want.map { "\($0)" } ?? "nil")"
        }
    }

    static func frames(_ got: DuoFrames, _ want: DuoFrames) -> String? {
        if let d = rect(got.main, want.main, "main") { return d }
        if let d = rect(got.keeper, want.keeper, "keeper") { return d }
        if let d = rect(got.crease, want.crease, "crease") { return d }
        if let d = rail(got.rail, want.rail, "rail") { return d }
        if got.spanned != want.spanned { return "spanned：得到 \(got.spanned)，期望 \(want.spanned)" }
        return nil
    }

    /// 回放结果逐笔对表（族都要是 duo，样子按表，时刻容差 1e-6）。期望里样子为 nil = 族已是 duo、样子还在等保留区域。
    static func commits(_ got: [DuoCommit], _ want: [(t: TimeInterval, posture: STPosture?)]) -> String? {
        guard got.count == want.count else {
            return "笔数：得到 \(got.count)（\(got.map { "(\($0.t), \(String(describing: $0.posture)))" })），期望 \(want.count)（\(want.map { "(\($0.t), \(String(describing: $0.posture)))" })）"
        }
        for (i, pair) in zip(got, want).enumerated() {
            let (g, w) = pair
            if g.family != .duo { return "第 \(i + 1) 笔的族是 \(g.family)，期望 duo" }
            if !sameTime(g.t, w.t) { return "第 \(i + 1) 笔的时刻：得到 \(g.t)，期望 \(w.t)" }
            if g.posture != w.posture { return "第 \(i + 1) 笔的样子：得到 \(String(describing: g.posture))，期望 \(String(describing: w.posture))" }
        }
        return nil
    }

    private static func describe(_ r: CGRect?) -> String {
        guard let r else { return "nil" }
        return "(\(r.minX), \(r.minY), \(r.width)×\(r.height))"
    }
}
