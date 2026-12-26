//
//  STIconData.swift
//  v7 设计层 · 图标原始数据
//
//  由 icons.js（stroke-width 1.8）与 kit.js 顶部 extra（stroke-width 2）逐字搬来的 SVG 内层标记，
//  运行时由 SVGPathParser 解析成 Path。⛔ 别手改这里的路径：改稿图源再重新生成（生成脚本见 docs/v7/DESIGN-NOTES.md）。
//  kit.js 的 I(n) = extra[n] || icons[n] ⇒ 同名时 extra 优先（cup 两边都有，用 extra 那份）。
//

import CoreGraphics

enum STIconData {
    struct Raw {
        let viewBox: String
        /// 根 <svg> 的 stroke-width；0 = 根上 stroke 没开（fill 型图标）
        let strokeWidth: CGFloat
        /// 根 <svg> 的 fill（"none" 或 "currentColor"）
        let fill: String
        let inner: String
    }
    /// icons.js（单色线性，stroke-width 1.8）
    static let icons: [String: Raw] = [
        "spark": Raw(viewBox: "0 0 24 24", strokeWidth: 0, fill: "currentColor", inner: "<path d=\"M12 2.5c.4 4.9 3.6 8.1 8.5 8.5-4.9.4-8.1 3.6-8.5 8.5-.4-4.9-3.6-8.1-8.5-8.5 4.9-.4 8.1-3.6 8.5-8.5z\"/><path d=\"M19 15.5c.2 1.9 1.4 3.1 3.3 3.3-1.9.2-3.1 1.4-3.3 3.3-.2-1.9-1.4-3.1-3.3-3.3 1.9-.2 3.1-1.4 3.3-3.3z\" opacity=\".7\"/>"),
        "plus": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M12 5v14M5 12h14\"/>"),
        "camera": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M4 8.5h3.2l1.6-2.5h6.4l1.6 2.5H20v10H4z\"/><circle cx=\"12\" cy=\"13\" r=\"3.2\"/>"),
        "gear": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<circle cx=\"12\" cy=\"12\" r=\"3\"/><path d=\"M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z\"/>"),
        "chevD": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M6 9l6 6 6-6\"/>"),
        "chevR": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M9 6l6 6-6 6\"/>"),
        "chevL": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M15 6l-6 6 6 6\"/>"),
        "check": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M5 12.5l4.5 4.5L19 7.5\"/>"),
        "checkC": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<circle cx=\"12\" cy=\"12\" r=\"9\"/><path d=\"M8.5 12.5l2.5 2.5 4.5-5\"/>"),
        "undo": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M9 14L4 9l5-5\"/><path d=\"M4 9h10a6 6 0 0 1 0 12h-3\"/>"),
        "search": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<circle cx=\"11\" cy=\"11\" r=\"6.5\"/><path d=\"M20 20l-4.3-4.3\"/>"),
        "mic": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<rect x=\"9\" y=\"3\" width=\"6\" height=\"11\" rx=\"3\"/><path d=\"M5 11a7 7 0 0 0 14 0M12 18v3\"/>"),
        "up": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M12 19V5M5 12l7-7 7 7\"/>"),
        "more": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<circle cx=\"5\" cy=\"12\" r=\"1.6\" fill=\"currentColor\"/><circle cx=\"12\" cy=\"12\" r=\"1.6\" fill=\"currentColor\"/><circle cx=\"19\" cy=\"12\" r=\"1.6\" fill=\"currentColor\"/>"),
        "list": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<rect x=\"4\" y=\"3\" width=\"16\" height=\"18\" rx=\"2\"/><path d=\"M8 8h8M8 12h8M8 16h5\"/>"),
        "chart": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M4 20V10M10 20V4M16 20v-7M22 20H2\"/>"),
        "wallet": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<rect x=\"3\" y=\"6\" width=\"18\" height=\"13\" rx=\"2.5\"/><path d=\"M3 10h18M16 14.5h2\"/>"),
        "cal": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<rect x=\"3\" y=\"5\" width=\"18\" height=\"16\" rx=\"2.5\"/><path d=\"M3 10h18M8 3v4M16 3v4\"/>"),
        "repeat": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M17 2l4 4-4 4\"/><path d=\"M3 11V9a4 4 0 0 1 4-4h14\"/><path d=\"M7 22l-4-4 4-4\"/><path d=\"M21 13v2a4 4 0 0 1-4 4H3\"/>"),
        "globe": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<circle cx=\"12\" cy=\"12\" r=\"9\"/><path d=\"M3 12h18M12 3a14 14 0 0 1 0 18M12 3a14 14 0 0 0 0 18\"/>"),
        "lock": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<rect x=\"5\" y=\"11\" width=\"14\" height=\"10\" rx=\"2.5\"/><path d=\"M8 11V8a4 4 0 0 1 8 0v3\"/>"),
        "eye": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M2 12s3.5-6 10-6 10 6 10 6-3.5 6-10 6S2 12 2 12z\"/><circle cx=\"12\" cy=\"12\" r=\"3\"/>"),
        "rows": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M4 7h16M4 12h16M4 17h16\"/>"),
        "approx": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M4 10c2.5-2 5-2 8 0s5.5 2 8 0M4 15c2.5-2 5-2 8 0s5.5 2 8 0\"/>"),
        "export": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M12 3v12M7 8l5-5 5 5\"/><path d=\"M4 15v4a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-4\"/>"),
        "import": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M12 15V3M7 10l5 5 5-5\"/><path d=\"M4 15v4a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-4\"/>"),
        "tax": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M6 3h9l5 5v13H6z\"/><path d=\"M14 3v6h6M9 14h6M9 18h6\"/>"),
        "book": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M4 4h7a3 3 0 0 1 3 3v13a2 2 0 0 0-2-2H4zM20 4h-7a3 3 0 0 0-3 3v13a2 2 0 0 1 2-2h8z\"/>"),
        "hand": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M8 13V5.5a1.5 1.5 0 0 1 3 0V12M11 12V4.5a1.5 1.5 0 0 1 3 0V12M14 12V6.5a1.5 1.5 0 0 1 3 0V13M17 13v-3a1.5 1.5 0 0 1 3 0v6a6 6 0 0 1-6 6h-2a6 6 0 0 1-5-2.7L4.5 15a1.6 1.6 0 0 1 2.6-1.8L8 15\"/>"),
        "info": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<circle cx=\"12\" cy=\"12\" r=\"9\"/><path d=\"M12 11v5M12 8h.01\"/>"),
        "bolt": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M13 2L4 14h7l-1 8 9-12h-7z\"/>"),
        "pocket": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M4 6a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v4a8 8 0 0 1-16 0z\"/><path d=\"M4 8h16\"/>"),
        "people": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<circle cx=\"9\" cy=\"8\" r=\"3.5\"/><path d=\"M2.5 20a6.5 6.5 0 0 1 13 0\"/><circle cx=\"17\" cy=\"9\" r=\"2.5\"/><path d=\"M15.5 14.5a5 5 0 0 1 6 5\"/>"),
        "star": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M12 3l2.7 5.6 6.1.9-4.4 4.3 1 6.1L12 17l-5.4 2.9 1-6.1L3.2 9.5l6.1-.9z\"/>"),
        "shield": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M12 3l8 3v6c0 5-3.5 8-8 9-4.5-1-8-4-8-9V6z\"/>"),
        "swap": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M4 7h13l-3-3M20 17H7l3 3\"/>"),
        "pig": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M5 12a7 7 0 0 1 13.5-2.5H21v4h-2.2A7 7 0 0 1 17 16v3h-3v-2H9v2H6v-3.5A7 7 0 0 1 5 12z\"/><path d=\"M2.5 11.5v2\"/><circle cx=\"15\" cy=\"11\" r=\".9\" fill=\"currentColor\"/>"),
        "card": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<rect x=\"3\" y=\"6\" width=\"18\" height=\"13\" rx=\"2.5\"/><path d=\"M3 10h18\"/>"),
        "sparkO": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M12 3c.4 4.4 3.2 7.2 7.6 7.6-4.4.4-7.2 3.2-7.6 7.6-.4-4.4-3.2-7.2-7.6-7.6C8.8 10.2 11.6 7.4 12 3z\"/>"),
        "ledgerEmpty": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<rect x=\"5\" y=\"3\" width=\"14\" height=\"18\" rx=\"2\"/><path d=\"M9 8h6M9 12h6M9 16h3\" stroke-dasharray=\"1.5 2.5\"/>"),
        "dining": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M7 3v8M5 3v5a2 2 0 0 0 4 0V3M7 11v10\"/><path d=\"M17 3c-2 2-2.5 4-2.5 7h2.5v11\"/>"),
        "groceries": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M4 8h16l-1.5 10H5.5z\"/><path d=\"M9 8V6a3 3 0 0 1 6 0v2M9 12v3M15 12v3\"/>"),
        "transport": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M5 13l1.6-5A2 2 0 0 1 8.5 6.5h7a2 2 0 0 1 1.9 1.5L19 13\"/><rect x=\"3.5\" y=\"13\" width=\"17\" height=\"5\" rx=\"1.5\"/><path d=\"M6.5 18v2M17.5 18v2\"/><circle cx=\"7.5\" cy=\"15.5\" r=\".9\" fill=\"currentColor\"/><circle cx=\"16.5\" cy=\"15.5\" r=\".9\" fill=\"currentColor\"/>"),
        "shopping": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M6 8h12l1 13H5z\"/><path d=\"M9 8V6a3 3 0 0 1 6 0v2\"/>"),
        "entertainment": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M4 8a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v2a2 2 0 0 0 0 4v2a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2v-2a2 2 0 0 0 0-4z\"/><path d=\"M10 6v12\" stroke-dasharray=\"2 2\"/>"),
        "bills": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M6 3h12v18l-2-1.5-2 1.5-2-1.5-2 1.5-2-1.5L6 21z\"/><path d=\"M9 8h6M9 12h6\"/>"),
        "subscriptions": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M20 11a8 8 0 0 0-14.3-4M4 13a8 8 0 0 0 14.3 4\"/><path d=\"M4 4v4h4M20 20v-4h-4\"/>"),
        "unfiled": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<circle cx=\"12\" cy=\"12\" r=\"8\" stroke-dasharray=\"2.6 2.6\"/>"),
        "signal": Raw(viewBox: "0 0 20 12", strokeWidth: 0, fill: "currentColor", inner: "<rect x=\"0\" y=\"8\" width=\"3\" height=\"4\" rx=\".8\"/><rect x=\"5\" y=\"6\" width=\"3\" height=\"6\" rx=\".8\"/><rect x=\"10\" y=\"3.5\" width=\"3\" height=\"8.5\" rx=\".8\"/><rect x=\"15\" y=\"1\" width=\"3\" height=\"11\" rx=\".8\"/>"),
        "wifi": Raw(viewBox: "0 0 18 13", strokeWidth: 0, fill: "currentColor", inner: "<path d=\"M9 11.2a1.5 1.5 0 1 1 0 .1zM5.5 8.1a5 5 0 0 1 7 0l-1.2 1.2a3.3 3.3 0 0 0-4.6 0zM2.7 5.3a9 9 0 0 1 12.6 0l-1.2 1.2a7.3 7.3 0 0 0-10.2 0zM0 2.6a12.9 12.9 0 0 1 18 0l-1.2 1.2a11.2 11.2 0 0 0-15.6 0z\"/>"),
        "battery": Raw(viewBox: "0 0 28 13", strokeWidth: 1.0, fill: "none", inner: "<rect x=\".8\" y=\".8\" width=\"23\" height=\"11.4\" rx=\"3\" stroke-opacity=\".4\"/><rect x=\"2.5\" y=\"2.5\" width=\"19.6\" height=\"8\" rx=\"1.8\" fill=\"currentColor\" stroke=\"none\"/><path d=\"M25.5 4.5a2.2 2.2 0 0 1 0 4\" stroke-opacity=\".4\"/>"),
        "kbGlobe": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<circle cx=\"12\" cy=\"12\" r=\"9\"/><path d=\"M3 12h18M12 3a14 14 0 0 1 0 18M12 3a14 14 0 0 0 0 18\"/>"),
        "kbMic": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<rect x=\"9\" y=\"3\" width=\"6\" height=\"11\" rx=\"3\"/><path d=\"M5 11a7 7 0 0 0 14 0M12 18v3\"/>"),
        "del": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M21 6H9l-6 6 6 6h12z\"/><path d=\"M12 9l6 6M18 9l-6 6\"/>"),
        "shift": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M12 4l8 8h-4.5v8h-7v-8H4z\"/>"),
        "warranty": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<path d=\"M12 3l8 3v6c0 5-3.5 8-8 9-4.5-1-8-4-8-9V6z\"/><path d=\"M9 12l2 2 4-4\"/>"),
        "split": Raw(viewBox: "0 0 24 24", strokeWidth: 1.8, fill: "none", inner: "<circle cx=\"7\" cy=\"7\" r=\"2.5\"/><circle cx=\"17\" cy=\"7\" r=\"2.5\"/><circle cx=\"12\" cy=\"17\" r=\"2.5\"/><path d=\"M8.8 8.8L11 14.5M15.2 8.8L13 14.5\"/>"),
    ]
    /// kit.js extra（stroke-width 2）：频道、街上的东西 32 件等
    static let extra: [String: Raw] = [
        "x": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M6 6l12 12M18 6L6 18\"/>"),
        "send": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M4 12h15M13 6l6 6-6 6\"/>"),
        "cup": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M5 8h11v6a5 5 0 0 1-5 5H10a5 5 0 0 1-5-5z\"/><path d=\"M16 10h2a2 2 0 0 1 0 4h-2M7 3v2M10 3v2M13 3v2\"/>"),
        "store": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M3 9l1.5-5h15L21 9\"/><path d=\"M3 9a3 3 0 0 0 6 0 3 3 0 0 0 6 0 3 3 0 0 0 6 0\"/><path d=\"M5 11v9h14v-9M10 20v-5h4v5\"/>"),
        "moon": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M20 14.5A8 8 0 1 1 9.5 4a6.5 6.5 0 0 0 10.5 10.5z\"/>"),
        "sun": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<circle cx=\"12\" cy=\"12\" r=\"4\"/><path d=\"M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4\"/>"),
        "seal": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<circle cx=\"12\" cy=\"12\" r=\"8\"/><path d=\"M8.5 12.5l2.5 2.5 5-5\"/>"),
        "stamp": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<rect x=\"4\" y=\"4\" width=\"16\" height=\"16\"/><path d=\"M8 12l3 3 5-6\"/>"),
        "lamp": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M12 3v4M8 7h8l-2 5H10z\"/><path d=\"M12 12v9M8 21h8\"/>"),
        "board": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<rect x=\"3\" y=\"4\" width=\"18\" height=\"14\"/><path d=\"M8 4v-2M16 4v-2M7 9h10M7 13h6\"/>"),
        "ledger": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M5 3h12a2 2 0 0 1 2 2v16H7a2 2 0 0 1-2-2z\"/><path d=\"M5 17a2 2 0 0 1 2-2h12M9 7h6M9 11h4\"/>"),
        "shopkeeper": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M4 10l2-5h12l2 5\"/><path d=\"M4 10a2.5 2.5 0 0 0 5 0 2.5 2.5 0 0 0 5 0 2.5 2.5 0 0 0 5 0\"/><path d=\"M6 12v8h12v-8\"/><path d=\"M9 20v-4h6v4\"/>"),
        "gym": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M6 8v8M18 8v8M3 10v4M21 10v4M6 12h12\"/>"),
        "pin": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M12 21s-6-5.5-6-11a6 6 0 0 1 12 0c0 5.5-6 11-6 11z\"/><circle cx=\"12\" cy=\"10\" r=\"2\"/>"),
        "yen": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M6 3l6 8 6-8M12 11v10M8 14h8M8 18h8\"/>"),
        "lights": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M2 7c5 7 15 7 20 0\"/><circle cx=\"7\" cy=\"13\" r=\"2\"/><circle cx=\"12\" cy=\"14.5\" r=\"2\"/><circle cx=\"17\" cy=\"13\" r=\"2\"/>"),
        "bunting": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M2 6c5 4 15 4 20 0\"/><path d=\"M5 8l2 5 2-4M11 10l1 5 1-5M17 9l2 4 2-5\"/>"),
        "snow": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M12 2v20M3.3 7l17.4 10M3.3 17L20.7 7\"/><path d=\"M12 2l-2.5 2.5M12 2l2.5 2.5M12 22l-2.5-2.5M12 22l2.5-2.5\"/>"),
        "stars": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M12 3l2.2 4.6 5 .7-3.6 3.5.9 5-4.5-2.4-4.5 2.4.9-5L4.8 8.3l5-.7z\"/>"),
        "balloons": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<ellipse cx=\"9\" cy=\"8\" rx=\"4\" ry=\"5\"/><ellipse cx=\"16\" cy=\"10\" rx=\"3.5\" ry=\"4.5\"/><path d=\"M9 13c0 4-1 6-2 9M16 14.5c0 3 1 5 2 7.5\"/>"),
        "umbrellas": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M3 12a9 9 0 0 1 18 0z\"/><path d=\"M12 12v7a2 2 0 0 0 4 0\"/>"),
        "lampC": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M12 22v-9\"/><path d=\"M8 13h8l-1-6H9z\"/><path d=\"M12 7V4M6 22h12\"/>"),
        "lampG": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M12 22v-8\"/><rect x=\"8\" y=\"6\" width=\"8\" height=\"8\"/><path d=\"M10 6l2-3 2 3M6 22h12\"/>"),
        "lampN": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<rect x=\"9\" y=\"3\" width=\"6\" height=\"18\" rx=\"3\"/><path d=\"M5 8c-2 2-2 6 0 8M19 8c2 2 2 6 0 8\"/>"),
        "lampB": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M12 22v-8\"/><circle cx=\"12\" cy=\"9\" r=\"5\"/><path d=\"M6 22h12\"/>"),
        "lampH": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M12 2v4\"/><path d=\"M8 6h8l-1 9H9z\"/><path d=\"M9 15l3 4 3-4\"/>"),
        "bench": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M3 11h18v4H3z\"/><path d=\"M5 15v5M19 15v5M3 8h18\"/>"),
        "planter": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M4 12h16l-2 9H6z\"/><path d=\"M12 12c-4-2-5-5-5-7 3 0 5 2 5 7zM12 12c4-2 5-5 5-7-3 0-5 2-5 7z\"/>"),
        "table": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<ellipse cx=\"12\" cy=\"8\" rx=\"8\" ry=\"2.5\"/><path d=\"M12 10.5V21M8 21h8\"/><path d=\"M3 14v6M21 14v6\"/>"),
        "bike": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<circle cx=\"6\" cy=\"16\" r=\"4\"/><circle cx=\"18\" cy=\"16\" r=\"4\"/><path d=\"M6 16l4-7h5l3 7M10 9l4 7\"/>"),
        "postbox": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M7 9a5 5 0 0 1 10 0v12H7z\"/><path d=\"M9 12h6M5 21h14\"/>"),
        "hydrant": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M8 8h8v13H8z\"/><path d=\"M12 3v5M5 12h14M9 3h6\"/>"),
        "aboard": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M12 3L5 21h14z\"/><path d=\"M9 14h6M10 17h4\"/>"),
        "cat": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M5 11l-1-7 5 3h6l5-3-1 7\"/><path d=\"M5 11a7 7 0 0 0 14 0\"/><path d=\"M9 13h.01M15 13h.01M2 15l5 1M22 15l-5 1\"/>"),
        "dog": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M7 7h10l3 4-2 2v4a6 6 0 0 1-12 0v-4L4 11z\"/><path d=\"M9 12h.01M15 12h.01M12 15v2\"/>"),
        "pigeon": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M3 13c4 0 7-3 9-6 2 2 5 3 9 3-2 3-6 5-10 5-3 0-6 1-8 3z\"/><path d=\"M13 15v5M11 20h4\"/>"),
        "rack": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<rect x=\"4\" y=\"5\" width=\"16\" height=\"16\"/><path d=\"M4 10h16M4 15h16M9 5v16\"/>"),
        "plant": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M8 14h8l-1 7H9z\"/><path d=\"M12 14V9\"/><path d=\"M12 9c-3 0-5-2-5-5 3 0 5 2 5 5zM12 9c3 0 5-2 5-5-3 0-5 2-5 5z\"/>"),
        "records": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<circle cx=\"12\" cy=\"12\" r=\"9\"/><circle cx=\"12\" cy=\"12\" r=\"2.5\"/><path d=\"M12 6a6 6 0 0 1 6 6\"/>"),
        "books": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M4 18h16v3H4zM6 13h12v5H6zM5 8h14v5H5z\"/>"),
        "cake": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<path d=\"M6 11h12l-1.5 10h-9z\"/><path d=\"M6 11a6 6 0 0 1 12 0M12 2v3\"/>"),
        "clock": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<circle cx=\"12\" cy=\"12\" r=\"9\"/><path d=\"M12 7v5l3 2\"/>"),
        "neonOpen": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<rect x=\"2\" y=\"7\" width=\"20\" height=\"10\" rx=\"2\"/><text x=\"12\" y=\"15\" text-anchor=\"middle\" font-size=\"6.5\" font-weight=\"700\" fill=\"currentColor\" stroke=\"none\" font-family=\"monospace\">OPEN</text>"),
        "plaqueE": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<rect x=\"3\" y=\"7\" width=\"18\" height=\"10\" rx=\"2\"/><path d=\"M7 12h10\"/><path d=\"M5.5 9.5h.01M18.5 9.5h.01\"/>"),
        "plaqueW": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<rect x=\"3\" y=\"7\" width=\"18\" height=\"10\"/><path d=\"M5 10h8M9 14h10\"/>"),
        "plaqueB": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<rect x=\"3\" y=\"7\" width=\"18\" height=\"10\"/><path d=\"M6 10h.01M18 10h.01M6 14h.01M18 14h.01M9 12h6\"/>"),
        "plaqueN": Raw(viewBox: "0 0 24 24", strokeWidth: 2.0, fill: "none", inner: "<rect x=\"3\" y=\"7\" width=\"18\" height=\"10\" rx=\"5\" stroke-dasharray=\"3 2\"/><path d=\"M8 12h8\"/>"),
    ]
    /// icons.js 的名字（源文件顺序）
    static let iconNames: [String] = ["spark", "plus", "camera", "gear", "chevD", "chevR", "chevL", "check", "checkC", "undo", "search", "mic", "up", "more", "list", "chart", "wallet", "cal", "repeat", "globe", "lock", "eye", "rows", "approx", "export", "import", "tax", "book", "hand", "info", "bolt", "pocket", "people", "star", "shield", "swap", "pig", "card", "sparkO", "ledgerEmpty", "dining", "groceries", "transport", "shopping", "entertainment", "bills", "subscriptions", "unfiled", "signal", "wifi", "battery", "kbGlobe", "kbMic", "del", "shift", "warranty", "split"]
    /// kit.js extra 的名字（源文件顺序）
    static let extraNames: [String] = ["x", "send", "cup", "store", "moon", "sun", "seal", "stamp", "lamp", "board", "ledger", "shopkeeper", "gym", "pin", "yen", "lights", "bunting", "snow", "stars", "balloons", "umbrellas", "lampC", "lampG", "lampN", "lampB", "lampH", "bench", "planter", "table", "bike", "postbox", "hydrant", "aboard", "cat", "dog", "pigeon", "rack", "plant", "records", "books", "cake", "clock", "neonOpen", "plaqueE", "plaqueW", "plaqueB", "plaqueN"]
}
