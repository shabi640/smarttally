#!/usr/bin/env python3
"""export_onrecord.py <golden 目录（AFM 3）> <golden-afm2-2026-09 目录> [--json out.json] —— B070 A 段：
从现行 golden 导出「在案失败」（P4/P6/P7/P8/P9 的 [FAIL] 行 + P5 里 want≠A 的行），再与 AFM 2 归档逐 id 对拍，
分成「持续（两代都红）/ AFM 3 新增（只在 AFM 3 红）/ 已清（只在 AFM 2 红）」三类。只读、零模型。
⚠️ 计数以汇总行核对：导出的红行数必须等于各探针汇总行里 (全集 − 命中)。"""
import json, re, sys
from pathlib import Path

g3, g2 = Path(sys.argv[1]), Path(sys.argv[2])
out_json = sys.argv[sys.argv.index("--json") + 1] if "--json" in sys.argv else None
PROBES = ["P4", "P5", "P6", "P7", "P8", "P9"]

def body(p):
    return [l for l in p.read_text(encoding="utf-8").split("\n") if l and not l.startswith("#")]

def fails(probe, lines):
    rows = {}
    if probe == "P5":
        for i, l in enumerate(lines):
            m = re.match(r"^(\S+)\s+(\S+)\s+(dev|heldout)\s+want=(\S+)\s+A=(\S+)\s+B=(\S+)", l)
            if m and m.group(4) != m.group(5):
                rows[m.group(1)] = {"probe": probe, "id": m.group(1), "lang": m.group(2), "split": m.group(3),
                                    "want": m.group(4), "got": m.group(5), "line": l.strip()}
        return rows
    for i, l in enumerate(lines):
        m = re.match(r"^\[FAIL\]\s+(\S+)\s+(\S+)\s+(?:(\S+)\s+)?(dev|heldout)\s+(.*)$", l)
        if not m:
            continue
        nxt = lines[i + 1].strip() if i + 1 < len(lines) and lines[i + 1].startswith(" ") else ""
        rows[m.group(1)] = {"probe": probe, "id": m.group(1), "lang": m.group(2), "split": m.group(4),
                            "kind": m.group(3), "line": l.strip(), "detail": nxt}
    return rows

def totals(probe, lines):
    pat = {"P4": r"^case-level\s*:\s*(\d+)/(\d+)", "P5": r"^arm A 生产路由（全集）\s*:\s*(\d+)/(\d+)",
           "P6": r"^capability 命中（全集）:\s*(\d+)/(\d+)", "P7": r"^case-level\s*:\s*(\d+)/(\d+)",
           "P8": r"^case-level\s*:\s*(\d+)/(\d+)", "P9": r"^case-level\s*:\s*(\d+)/(\d+)"}[probe]
    for l in lines:
        m = re.match(pat, l.strip())
        if m:
            return int(m.group(1)), int(m.group(2))
    return None

report = {"probes": {}, "rows": []}
total_red = 0
for probe in PROBES:
    b3, b2 = body(g3 / f"{probe}.txt"), body(g2 / f"{probe}.txt")
    f3, f2 = fails(probe, b3), fails(probe, b2)
    hit, n = totals(probe, b3)
    assert len(f3) == n - hit, (probe, len(f3), n, hit)
    total_red += len(f3)
    persist = sorted(set(f3) & set(f2)); new = sorted(set(f3) - set(f2)); cleared = sorted(set(f2) - set(f3))
    report["probes"][probe] = {"red": len(f3), "summary": f"{hit}/{n}", "persist": persist, "afm3New": new, "cleared": cleared}
    for k in sorted(f3):
        r = dict(f3[k]); r["afm2"] = "红" if k in f2 else "绿"; r["class"] = "持续" if k in f2 else "AFM3 新增"
        r["afm2Line"] = f2[k]["line"] if k in f2 else None
        report["rows"].append(r)
    for k in cleared:
        r = dict(f2[k]); r["afm2"] = "红"; r["class"] = "已清"; r["afm3Line"] = None
        report["rows"].append(r)
    print(f"{probe}: 红 {len(f3)}（汇总 {hit}/{n}）· 持续 {len(persist)} · AFM3 新增 {len(new)} · 已清 {len(cleared)}")
    for k in persist: print(f"   持续     {k}")
    for k in new: print(f"   AFM3新增 {k}")
    for k in cleared: print(f"   已清     {k}")
print(f"合计红行 {total_red}")
report["totalRed"] = total_red
if out_json:
    Path(out_json).write_text(json.dumps(report, ensure_ascii=False, indent=1), encoding="utf-8")
