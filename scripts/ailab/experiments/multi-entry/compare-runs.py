#!/usr/bin/env python3
"""两遍确定性核对：除「总耗时」那一行（墙钟）外，两份报告必须逐字节一致。

⚠️ 温度 0 ≠ 保证确定性，所以这是**实测**，不是推断（round2 也是这么核的）。
"""
import pathlib, sys, difflib

ROOT = pathlib.Path(__file__).parent
a = (ROOT / "results" / sys.argv[1]).read_text(encoding="utf-8").splitlines()
b = (ROOT / "results" / sys.argv[2]).read_text(encoding="utf-8").splitlines()

def timing(line):
    return line.lstrip().startswith("总耗时")

diff = [d for d in difflib.unified_diff(a, b, sys.argv[1], sys.argv[2], lineterm="", n=0)]
substantive = []
i = 0
while i < len(diff):
    d = diff[i]
    if d.startswith(("---", "+++", "@@")):
        i += 1
        continue
    if d[0] in "+-" and timing(d[1:]):
        i += 1
        continue
    substantive.append(d)
    i += 1

print(f"两份报告行数 {len(a)} / {len(b)}")
print(f"差异行（含耗时）: {len([d for d in diff if d[0] in '+-' and not d.startswith(('---', '+++'))])}")
print(f"⭐ 差异行（去掉「总耗时」墙钟）: {len(substantive)}")
if substantive:
    print("✗ 两遍不一致，以下是实质差异（最多 60 行）：")
    for d in substantive[:60]:
        print("   " + d)
    sys.exit(1)
print("✓ 两遍全量逐字节一致（只有墙钟不同）")
