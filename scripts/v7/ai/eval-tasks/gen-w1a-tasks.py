#!/usr/bin/env python3
"""把 W1a 的例句表做成评测任务文件（第四轮 W9b，对方 WIN-019 的 Q9 / 请求二）。

读 docs/v7/ai/W1a-NOTES.md 第 11 节（这一组动了哪些句子的路由）与第 12.1 节（仍走抽取的例句），一句一题：
  · `steps`：表里「（先说「X」）Y」= 先说 X、再说 Y（同 W1a 单测的 setup）；其余一步。
  · `expect`（驱动不读，留给判分）：`first_hop` = 联网时第一跳（rules / extract / tools；表里「抽取→工具循环」的第一跳是 extract），
    `w1a_before` / `w1a_after` = 表里改前 / 改后那两格（英文写法：rules / extract / tools / extract_then_tools）。
  · 表里没写、W1a 单测（financeTests/V7/Assistant/W1/W1aSupport.swift）里有的两种前提：
    `extraIOU`（先多记一张「我欠小赵 £100」，三天前）⇒ `seed`；`pointAtStarbucks`（「刚才那笔」指今天那张星巴克）⇒ `last_receipt`。
  · 句子后面括着的「（上文：…）」是表里写的前提（例 W-52「工具路线刚摆了一张草稿卡」），不是要说的话：从句子里拿掉，
    记进 `expect.setup_note`、`tags` 加 `needs_setup`（只过闸的替身造不出这种前提，判第一跳时跳过这几题）。
  · `tags`：`w1a`、出处（`s11` / `s12.1`），两步的加 `two_step`。
  · 语言一律 zh-Hans、夹具 mockup、时间默认（2026-11-24 09:41）—— 与 W1a 单测跑这些句子时一样。
建议用只过闸的上游跑：`ST_EVAL_UPSTREAM=refuse bash scripts/v7/ai/eval-run.sh <本文件> <结果>`，对 `route.path` 与 `expect.first_hop`。
⚠️ 替身上游下「抽取→工具循环」那一类只看得到第一跳（抽取那一次就回错了，走不到升级）。

用法：python3 -I scripts/v7/ai/eval-tasks/gen-w1a-tasks.py [--notes docs/v7/ai/W1a-NOTES.md] [--out scripts/v7/ai/eval-tasks/w1a-routing.jsonl]
输出稳定（同一份说明跑两遍逐字节相同）。
"""

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]

LABELS = {"规则": "rules", "抽取": "extract", "工具循环": "tools", "抽取→工具循环": "extract_then_tools"}
FIRST_HOP = {"rules": "rules", "extract": "extract", "tools": "tools", "extract_then_tools": "extract"}

# W1aSupport.swift 里带前提的几句（表里没写这两种前提）。
EXTRA_IOU = {"A1-27", "W-49"}
POINT_AT_STARBUCKS = {"K-22", "K-26"}
EXTRA_IOU_SEED = {"base": "mockup",
                  "ious": [{"key": "xiaozhao", "person": "小赵", "dir": "i_owe", "amount": 100, "currency": "GBP",
                            "date": "2026-11-21T09:41"}]}

SETUP = re.compile(r"^（先说「(.+?)」）(.+)$")
CONTEXT = re.compile(r"^(.+?)（上文：(.+?)）$")


def section(lines, title_prefix):
    """从以 title_prefix 开头的标题起，到下一个同级或更高级标题为止。"""
    out, inside, level = [], False, 0
    for line in lines:
        if line.startswith("#"):
            hashes = len(line) - len(line.lstrip("#"))
            if line.lstrip("#").strip().startswith(title_prefix):
                inside, level = True, hashes
                continue
            if inside and hashes <= level:
                break
        if inside:
            out.append(line)
    return out


def rows(block):
    """表格里的数据行（跳过表头和分隔行）→ 每行的格子。"""
    cells = []
    for line in block:
        if not line.startswith("| ") or line.startswith("|---"):
            continue
        parts = [p.strip() for p in line.strip().strip("|").split("|")]
        if parts and parts[0] in ("编号",):
            continue
        cells.append(parts)
    return cells


def task(case_id, sentence, before, after, source):
    setup_note = None
    c = CONTEXT.match(sentence)
    if c:
        sentence, setup_note = c.group(1), c.group(2)
    m = SETUP.match(sentence)
    said = [m.group(1), m.group(2)] if m else [sentence]
    after_en = LABELS.get(after)
    before_en = LABELS.get(before)
    if after_en is None or before_en is None:
        raise SystemExit(f"{case_id}: 认不得的路「{before}」/「{after}」")
    t = {"id": f"w1a-{case_id}", "lang": "zh-Hans", "steps": [{"say": s} for s in said],
         "expect": {"first_hop": FIRST_HOP[after_en], "w1a_before": before_en, "w1a_after": after_en},
         "note": f"W1a-NOTES {source} {case_id}",
         "tags": ["w1a", "s" + source.lstrip("§")] + (["two_step"] if len(said) == 2 else [])}
    if setup_note:
        t["expect"]["setup_note"] = setup_note
        t["tags"].append("needs_setup")
    if case_id in EXTRA_IOU:
        t["seed"] = EXTRA_IOU_SEED
    if case_id in POINT_AT_STARBUCKS:
        t["last_receipt"] = "todayStarbucks"
    return t


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--notes", default=str(ROOT / "docs/v7/ai/W1a-NOTES.md"))
    ap.add_argument("--out", default=str(ROOT / "scripts/v7/ai/eval-tasks/w1a-routing.jsonl"))
    args = ap.parse_args()
    lines = Path(args.notes).read_text(encoding="utf-8").splitlines()
    tasks = []
    for cells in rows(section(lines, "11.")):
        case_id, sentence, before, after = cells[0], cells[1], cells[2], cells[3]
        tasks.append(task(case_id, sentence, before, after, "§11"))
    for cells in rows(section(lines, "12.1")):
        case_id, sentence, before, after = cells[0], cells[1], cells[2], cells[3]
        tasks.append(task(case_id, sentence, before, after, "§12.1"))
    ids = [t["id"] for t in tasks]
    dup = sorted({i for i in ids if ids.count(i) > 1})
    if dup:
        raise SystemExit("重复的编号：" + ", ".join(dup))
    with open(args.out, "w", encoding="utf-8") as f:
        f.write("# 由 scripts/v7/ai/eval-tasks/gen-w1a-tasks.py 从 docs/v7/ai/W1a-NOTES.md §11、§12.1 生成；别手改，改说明再重跑\n")
        for t in tasks:
            f.write(json.dumps(t, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n")
    hops = {}
    for t in tasks:
        hops[t["expect"]["first_hop"]] = hops.get(t["expect"]["first_hop"], 0) + 1
    print(f"{len(tasks)} 题 → {args.out}；第一跳：" + "，".join(f"{k} {v}" for k, v in sorted(hops.items())), file=sys.stderr)


if __name__ == "__main__":
    main()
