#!/usr/bin/env python3
# 两遍全量跑的确定性对比：抹掉墙钟相关的行，其余逐行比。
import re, sys, pathlib, difflib

DROP = re.compile(r"(总耗时|平均 |^\d+ 笔：|---- ⭐ 延迟)")

def load(p):
    out = []
    for line in pathlib.Path(p).read_text(encoding="utf-8").splitlines():
        if DROP.search(line):
            continue
        out.append(line)
    return out

a, b = load(sys.argv[1]), load(sys.argv[2])
diff = [l for l in difflib.unified_diff(a, b, lineterm="", n=0)]
body = [l for l in diff if l[:1] in "+-" and not l.startswith(("+++", "---"))]
print(f"两遍非计时行数：{len(a)} vs {len(b)} · 差异行 {len(body)}")
for l in body[:60]:
    print(l)
if not body:
    print("✓ 两遍逐字一致（除墙钟）")
