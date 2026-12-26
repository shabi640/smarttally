#!/usr/bin/env python3
"""把 Sources/Arms.swift 的三段**逐行切片**拼进 Arms3.swift。

⭐ 存在的理由：F1/F2/F1+F2 三条臂与 B′ 的对照只有在「下游一个字没改」时才算数。
   手抄不可证，行号切片可证 —— 而且 verify-verbatim.py 会把它再拆出来比对一次。
"""
import pathlib, sys

ROOT = pathlib.Path(__file__).parent
SRC = (ROOT / "Sources" / "Arms.swift").read_text(encoding="utf-8").splitlines(keepends=True)
HEAD = (ROOT / "parts" / "Arms3.head.swift.in").read_text(encoding="utf-8")

# 1-indexed, inclusive
SLICES = {
    "resolveSegment":  (242, 274),
    "armBDownstream":  (345, 423),
    "distance":        (427, 431),
}

# 切片起止行的**锚点**（防止 Arms.swift 变了行号还闷头拼）
ANCHORS = {
    "resolveSegment":  ("    private static func resolveSegment(_ segment: String,", "    }"),
    "armBDownstream":  ("        let ns = p.remainder as NSString", "        out.seconds = Date().timeIntervalSince(started)"),
    "distance":        ("    private static func distance(_ a: NSRange, _ b: NSRange) -> Int {", "    }"),
}

out = HEAD
for name, (lo, hi) in SLICES.items():
    first, last = SRC[lo - 1].rstrip("\n"), SRC[hi - 1].rstrip("\n")
    want_first, want_last = ANCHORS[name]
    if first != want_first or last != want_last:
        sys.exit(f"✗ 切片 {name} 锚点对不上：\n  首 {first!r}\n  末 {last!r}")
    body = "".join(SRC[lo - 1:hi])
    marker = f"    // <<<VERBATIM:{name}>>>"
    if marker not in out:
        sys.exit(f"✗ parts/Arms3.head.swift.in 里找不到标记 {marker}")
    out = out.replace(marker, body.rstrip("\n"))

(ROOT / "Sources3" / "Arms3.swift").write_text(out, encoding="utf-8")
print("✓ Arms3.swift 已拼装（三段逐行切片：resolveSegment 242-274 · armBDownstream 345-423 · distance 427-431）")
