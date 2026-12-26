#!/usr/bin/env python3
"""v7 Q · 屏幕矩阵：从 compare.py 的 summary.json 生成 docs/v7/SCREEN-MATRIX.md（稿图 id × 中英 × 夜街 / 白天）。

用法：python3 -I scripts/v7/shots/matrix.py <summary.json> [--out <path>]
  --out   写到哪（默认本脚本所在仓库的 docs/v7/SCREEN-MATRIX.md）；`-` = 打到标准输出

每格的口径和 compare.py 是同一份（状态在 summary.json 里已经算好，这里只排版）：
  `3.1`      有实拍，强差异像素占 3.1%（compare.py 的 score）
  `14.2 ⚠️`  score ≥ summary 里的 params.flag（默认 12）
  `≈街区`    已接线，但实拍和 01-street 几乎一样（prepare 没跳页）
  `缺` / `缺·败`  没有实拍 / 最近一次拍失败（failed.txt）
  `未接线`   MockupScreenRegistry 里没有这个 id（拍到的是街区兜底，不算数）
  `不做`     scripts/v7/shots/not-built.tsv 里列的屏（苹果的系统弹层、用户裁定不做的）：不拍、不进任何合计
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
DEFAULT_OUT = HERE.parent.parent.parent / "docs/v7/SCREEN-MATRIX.md"
LABEL = {"zh-dark": "中·夜", "zh-light": "中·昼", "en-dark": "英·夜", "en-light": "英·昼"}


def cell(c: dict) -> str:
    st = c.get("status")
    if st == "不做":
        return "不做"
    if st == "未接线":
        return "未接线"
    if st == "缺":
        return "缺·败" if c.get("failed") else "缺"
    if c.get("street_like"):
        return "≈街区" + ("" if c.get("score") is None else f" {c['score']:.1f}")
    if c.get("score") is None:
        return "有"
    s = f"{c['score']:.1f}"
    return f"**{s}** ⚠️" if c.get("big_diff") else s


def md_escape(s: str) -> str:
    return str(s).replace("|", "\\|").replace("\n", " ")


def render(sm: dict, summary_path: Path) -> str:
    t = sm["totals"]
    p = sm["params"]
    combos = sm["combos"]
    phone = [r for r in sm["screens"] if r.get("in_mockups")]
    extra = [r for r in sm["screens"] if not r.get("in_mockups")]
    med = t.get("median_score")
    lines: list[str] = []
    w = lines.append
    nb = t.get("not_built") or []
    w(f"# v7 屏幕矩阵：{t['screens']} 屏 × 中英 × 夜街 / 白天")
    w("")
    w("> ⚙️ 由 `scripts/v7/shots/matrix.py` 从 compare.py 的 `summary.json` 生成，⛔ 别手改。总控每轮："
      "`bash scripts/v7/shots/shoot-all.sh <out-dir>`（拍完自动出报告并刷新这份）；"
      "只重排版：`python3 -I scripts/v7/shots/matrix.py <out-dir>/summary.json`。")
    w(f"> 生成 {sm.get('generated', '')} · 报告 `{sm.get('report', '')}` · 实拍 `{sm.get('out_dir', '')}` · "
      f"对照时仓库头 `{sm.get('repo_head', '')}`")
    ri = [x for x in (sm.get("run_info") or "").splitlines() if x.startswith(("repo:", "app:", "== "))]
    if ri:
        w("> 实拍那趟：" + " · ".join(md_escape(x.lstrip("= ").strip()) for x in ri))
    w("")
    w("## 汇总")
    w("")
    w(f"- {t['screens']} 屏 · {t['combos']} 组合：**有图 {t['have']}** · 缺 {t['missing']}（其中拍失败 {t['failed']}）· "
      f"未接线 {t['unwired_screens']} 屏（{t['unwired_screens'] * len(combos)} 组合）")
    if nb:
        w(f"- 稿图一共 {t.get('mockup_screens', '—')} 屏，其中 {len(nb)} 屏不做（见下面「不做的屏」），不进这里的任何一个数")
    if p.get("pil"):
        w(f"- 强差异像素占比（越小越像）：中位数 {'—' if med is None else f'{med:.1f}%'}；"
          f"≥ {p['flag']:g}% 的 {len(t['big_diff'])} 个组合；已接线却≈街区的 {len(t['street_like_registered'])} 个组合")
    else:
        w("- ⚠️ 对照时没有 PIL：只并排、没有差异分数")
    pc = t.get("per_combo", {})
    w("- 按组合：" + " · ".join(
        f"{LABEL[k]} 有 {pc[k]['have']} / 缺 {pc[k]['missing']}"
        + ("" if pc[k].get("median") is None else f"（中位 {pc[k]['median']:.1f}%）") for k in combos if k in pc))
    w("")
    w("## 图例")
    w("")
    w("| 格子 | 意思 |")
    w("|---|---|")
    w(f"| `3.1` | 有实拍：@3x 实拍缩到 804 宽、和稿图两边各模糊 {p.get('blur')}px，RGB 差 ≥ {p.get('strong')} 的像素占 3.1%"
      f"（顶上 {p.get('mask_top_pt')}pt 状态栏、{p.get('corner_pt')}pt 圆角外不计）。越小越像，不是百分之几「对」 |")
    w(f"| `**14.2** ⚠️` | ≥ {p.get('flag', 12):g}%：多半有版式 / 数据 / 弹层位置对不上，进报告看热图（红 = 强差异，黄 = 弱差异） |")
    w("| `≈街区` | 已接线，但实拍和 01-street 几乎一样：prepare 没跳页（App 停在了街区） |")
    w("| `缺` / `缺·败` | 没有实拍 / 最近一次拍失败（原因见下面「拍失败」） |")
    w("| `未接线` | `MockupScreenRegistry.all()` 里还没有这个 id（拍出来是街区兜底，不算数） |")
    w("| `不做` | `scripts/v7/shots/not-built.tsv` 里列的屏：苹果的系统弹层、用户裁定不做的。不拍、不对照 |")
    w("")
    w("## 矩阵")
    w("")
    w("| # | id | 组 | " + " | ".join(LABEL[k] for k in combos) + " |")
    w("|---|---|---|" + "---|" * len(combos))
    for i, r in enumerate(phone, 1):
        g = "/".join(r.get("groups") or []) or "—"
        w(f"| {i} | `{r['id']}` | {g} | " + " | ".join(cell(r["combos"][k]) for k in combos) + " |")
    w("")
    fails = [(r["id"], k, r["combos"][k]["failed"]) for r in sm["screens"] for k in combos
             if r["combos"][k].get("failed") and not r["combos"][k].get("shot")]
    w("## 拍失败（failed.txt）")
    w("")
    if fails:
        w("| id | 组合 | 原因 |")
        w("|---|---|---|")
        for sid, k, why in fails:
            w(f"| `{sid}` | {LABEL[k]} | {md_escape(why)} |")
    else:
        w("没有。")
    w("")
    w("## 未接线（按归属组）")
    w("")
    unw = [r for r in phone if r.get("registered") is False and r.get("not_built") is None]
    if unw:
        by: dict[str, list[str]] = {}
        for r in unw:
            by.setdefault("/".join(r.get("groups") or []) or "？", []).append(r["id"])
        for g in sorted(by, key=lambda x: (len(x), x)):
            w(f"- {g}：" + " ".join(f"`{x}`" for x in by[g]))
    elif sm.get("registry", {}).get("parsed"):
        w("没有：稿图里的 id 都在注册表里。")
    else:
        w("（没读到 MockupScreenRegistry.swift，判不了。）")
    w("")
    big = sorted(((r["id"], k, r["combos"][k]["score"]) for r in phone for k in combos
                  if r["combos"][k].get("score") is not None and r.get("registered") is not False
                  and r.get("not_built") is None),
                 key=lambda x: -x[2])[:15]
    if big:
        w("## 差异最大的 15 个组合（已接线的）")
        w("")
        w("| id | 组合 | 强差异 |")
        w("|---|---|---|")
        for sid, k, s in big:
            w(f"| `{sid}` | {LABEL[k]} | {s:.1f}% |")
        w("")
    if nb:
        w("## 不做的屏")
        w("")
        w("| id | 为什么不做 |")
        w("|---|---|")
        for x in nb:
            w(f"| `{x['id']}` | {md_escape(x.get('reason') or '')} |")
        w("")
    reg_only = sm.get("registry", {}).get("registry_only_ids") or []
    if reg_only or extra:
        w("## 稿图里没有的 id")
        w("")
        if reg_only:
            w("- 注册表里有（自检用）：" + " ".join(f"`{x}`" for x in reg_only))
        if extra:
            w("- 这趟实拍里有：" + " ".join(f"`{r['id']}`" for r in extra))
        w("")
    return "\n".join(lines)


def main() -> int:
    ap = argparse.ArgumentParser(description="v7 屏幕矩阵（从 summary.json 生成 SCREEN-MATRIX.md）")
    ap.add_argument("summary")
    ap.add_argument("--out", default=str(DEFAULT_OUT))
    a = ap.parse_args()
    sp = Path(a.summary).resolve()
    try:
        sm = json.loads(sp.read_text("utf-8"))
    except (OSError, ValueError) as e:
        print(f"matrix: 读不了 {sp}：{e}", file=sys.stderr)
        return 2
    text = render(sm, sp)
    if a.out == "-":
        sys.stdout.write(text)
        return 0
    out = Path(a.out).resolve()
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(text, "utf-8")
    t = sm["totals"]
    print(f"matrix: {out}（{t['screens']} 屏 · 有图 {t['have']} · 缺 {t['missing']} · 未接线 {t['unwired_screens']} 屏"
          f" · 不做 {len(t.get('not_built') or [])} 屏）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
