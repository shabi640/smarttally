#!/usr/bin/env python3
"""iPhone Duo 实拍 × 稿图对照报告（D7a；duo-shoot-all.sh 拍完调它，也能单独跑）。

用法：python3 -I scripts/v7/duo/duo-report.py <out-dir> <mockups-dir> <report.html> [--langs zh,en] [--themes dark,light]
  <out-dir>      duo-shoot-all.sh 的产出：<id>-<lang>-<theme>.png、failed.txt、run-info.txt
  <mockups-dir>  design/v7-street/mockups（要有 screens.html、png/ 中文稿、png-en/ 英文稿）
  <report.html>  报告。旁边写 <报告名>-files/（稿图副本、缩小的实拍）；报告只用相对路径引用，整个文件夹拷走照样能看
                 （点实拍看原图的链接引用 <out-dir> 里的原图，和报告同目录时也是相对路径）。

每屏一段：屏号 · 姿态 · 应有的尺寸 · 稿图上的说明；底下四个组合（中·夜 / 中·昼 / 英·夜 / 英·昼）各一格，稿图和实拍并排，
标实拍的尺寸（和这个姿态该有的不一样就标 ⚠️）、没拍到的写失败原因（failed.txt）。
⛔ 不算差异分数：Duo 这一趟靠人看（手机那边的 compare.py 才算分）。
姿态规则（docs/v7/duo/D7a-NOTES.md ②，和 MockupScreensDuo.swift / matrix.py / duo-shoot-all.sh 同一条）：
  `-duo-out-` → out；`-duo-inp-` → in-port；`-duo-in-fold` → half；`-duo-in-split` / `-duo-split-` → split-left；其余 `-duo-in-` → in-land。
"""
from __future__ import annotations

import argparse
import html
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

try:
    from PIL import Image
    HAVE_PIL = True
except Exception:  # noqa: BLE001 —— 没有 PIL 就退到 sips
    HAVE_PIL = False

COMBO_LABEL = {"zh-dark": "中·夜", "zh-light": "中·昼", "en-dark": "英·夜", "en-light": "英·昼"}
# 各姿态截出来该有的尺寸（px，人看到的朝向；duo-shot.sh 文件头那张表）
EXPECT_SIZE = {"out": (1398, 2034), "in-land": (2853, 2007), "half": (2853, 2007), "in-port": (2007, 2853), "split-left": (2853, 2007)}
SHRINK_WIDTH = 900   # 报告里实拍缩到多宽（内屏横着的原图 2853 宽，一百多张原样放进页面太重）


def pose_of(sid: str) -> str:
    if "-duo-out-" in sid:
        return "out"
    if "-duo-inp-" in sid:
        return "in-port"
    if "-duo-in-fold" in sid:
        return "half"
    if "-duo-in-split" in sid or "-duo-split-" in sid:
        return "split-left"
    return "in-land"


def read_duo_screens(screens_html: Path) -> list[tuple[str, str]]:
    """screens.html 里全部带 -duo- 的 `S.push(['<id>', '<说明>'`，去掉 -ia 宽板；按文件里的顺序。"""
    text = screens_html.read_text("utf-8")
    out: list[tuple[str, str]] = []
    seen: set[str] = set()
    for m in re.finditer(r"S\.push\(\[\s*'([^']+)'\s*,\s*'((?:[^'\\]|\\.)*)'", text):
        sid, title = m.group(1), m.group(2).replace("\\'", "'")
        if "-duo-" in sid and not sid.endswith("-ia") and sid not in seen:
            seen.add(sid)
            out.append((sid, title))
    if not out:  # 说明文字不是单引号字符串时退回只抽 id
        for m in re.finditer(r"S\.push\(\['([^']+)'", text):
            sid = m.group(1)
            if "-duo-" in sid and not sid.endswith("-ia") and sid not in seen:
                seen.add(sid)
                out.append((sid, ""))
    return out


def png_size(path: Path) -> tuple[int, int] | None:
    try:
        with path.open("rb") as f:
            head = f.read(24)
        if head[:8] != b"\x89PNG\r\n\x1a\n":
            return None
        return int.from_bytes(head[16:20], "big"), int.from_bytes(head[20:24], "big")
    except OSError:
        return None


def copy_if_changed(src: Path, dst: Path) -> None:
    try:
        if dst.is_file() and dst.stat().st_size == src.stat().st_size and dst.stat().st_mtime >= src.stat().st_mtime:
            return
    except OSError:
        pass
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(src, dst)


def shrink(src: Path, dst: Path, width: int) -> bool:
    """实拍缩到 width 宽放进报告（已经比它窄就原样拷）。"""
    try:
        if dst.is_file() and dst.stat().st_mtime >= src.stat().st_mtime:
            return True
    except OSError:
        pass
    dst.parent.mkdir(parents=True, exist_ok=True)
    size = png_size(src)
    if size and size[0] <= width:
        shutil.copyfile(src, dst)
        return True
    if HAVE_PIL:
        try:
            im = Image.open(src).convert("RGB")
            im.resize((width, round(im.height * width / im.width)), Image.Resampling.LANCZOS).save(dst)
            return True
        except Exception:  # noqa: BLE001
            pass
    try:
        subprocess.run(["sips", "--resampleWidth", str(width), str(src), "--out", str(dst)],
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return True
    except (OSError, subprocess.CalledProcessError):
        return False


def read_failed(out_dir: Path) -> dict[str, str]:
    """failed.txt：<组合> TAB exit=<n> TAB 时刻 TAB 原因。"""
    out: dict[str, str] = {}
    try:
        lines = (out_dir / "failed.txt").read_text("utf-8").splitlines()
    except OSError:
        return out
    for line in lines:
        parts = line.split("\t")
        if parts and parts[0].strip():
            out[parts[0].strip()] = " · ".join(p for p in parts[1:] if p)
    return out


def last_run_info(out_dir: Path) -> str:
    """run-info.txt 最后一段（从最后一个「== … 开拍」起）。"""
    try:
        text = (out_dir / "run-info.txt").read_text("utf-8")
    except OSError:
        return ""
    idx = text.rfind("开拍")
    if idx < 0:
        return text.strip()
    start = text.rfind("\n", 0, idx) + 1
    return text[start:].strip()


def esc(s: object) -> str:
    return html.escape(str(s), quote=True)


CSS = """
:root { color-scheme: light dark; --bg: #f6f6f4; --fg: #1d1d1b; --mut: #6b6b66; --card: #fff; --line: #d8d8d2; --bad: #b3261e; --warn: #9a6700; }
@media (prefers-color-scheme: dark) { :root { --bg: #151514; --fg: #ecece8; --mut: #9a9a94; --card: #1f1f1d; --line: #38382f; --bad: #ff8a80; --warn: #e3b341; } }
body { margin: 0; padding: 16px; background: var(--bg); color: var(--fg); font: 14px/1.5 -apple-system, "PingFang SC", sans-serif; }
h1 { font-size: 20px; margin: 0 0 6px; }
.sub { color: var(--mut); margin: 0 0 14px; }
.stats { display: flex; flex-wrap: wrap; gap: 8px; margin: 0 0 14px; }
.stat { background: var(--card); border: 1px solid var(--line); border-radius: 8px; padding: 6px 10px; }
pre.info { background: var(--card); border: 1px solid var(--line); border-radius: 8px; padding: 8px 10px; white-space: pre-wrap; font-size: 12px; }
section.screen { background: var(--card); border: 1px solid var(--line); border-radius: 10px; padding: 10px 12px; margin: 0 0 16px; }
section.screen h2 { font-size: 15px; margin: 0 0 2px; font-family: ui-monospace, Menlo, monospace; }
.meta { color: var(--mut); margin: 0 0 8px; font-size: 12px; }
.combos { display: grid; grid-template-columns: repeat(auto-fit, minmax(380px, 1fr)); gap: 10px; }
.combo { border: 1px solid var(--line); border-radius: 8px; padding: 6px; }
.combo h3 { font-size: 12px; margin: 0 0 4px; color: var(--mut); }
.pair { display: flex; gap: 6px; align-items: flex-start; }
.pair figure { margin: 0; flex: 1 1 0; min-width: 0; }
.pair img { width: 100%; height: auto; display: block; border: 1px solid var(--line); border-radius: 4px; }
figcaption { font-size: 11px; color: var(--mut); margin-top: 2px; word-break: break-all; }
.missing { border: 1px dashed var(--line); border-radius: 4px; padding: 8px; font-size: 12px; color: var(--mut); }
.bad { color: var(--bad); }
.warn { color: var(--warn); }
"""


def main() -> int:
    ap = argparse.ArgumentParser(description="iPhone Duo 实拍 × 稿图对照报告（不算分，靠人看）")
    ap.add_argument("out_dir")
    ap.add_argument("mockups_dir")
    ap.add_argument("report")
    ap.add_argument("--langs", default="zh,en")
    ap.add_argument("--themes", default="dark,light")
    a = ap.parse_args()
    out_dir = Path(a.out_dir).resolve()
    mockups = Path(a.mockups_dir).resolve()
    report = Path(a.report).resolve()
    screens_html = mockups / "screens.html"
    if not out_dir.is_dir():
        print(f"duo-report: 没有实拍目录 {out_dir}", file=sys.stderr)
        return 2
    if not screens_html.is_file() or not (mockups / "png").is_dir():
        print(f"duo-report: {mockups} 里要有 screens.html 和 png/、png-en/", file=sys.stderr)
        return 2
    langs = [x for x in a.langs.split(",") if x in ("zh", "en")]
    themes = [x for x in a.themes.split(",") if x in ("dark", "light")]
    combos = [f"{l}-{t}" for l in langs for t in themes]
    screens = read_duo_screens(screens_html)
    failed = read_failed(out_dir)
    files_dir = report.parent / (report.stem + "-files")
    rel_files = os.path.relpath(files_dir, report.parent)
    for sub in ("mock", "shot"):
        (files_dir / sub).mkdir(parents=True, exist_ok=True)

    n_combos = len(screens) * len(combos)
    n_have = n_bad_size = n_failed = n_missing_mock = 0
    sections: list[str] = []
    for sid, title in screens:
        pose = pose_of(sid)
        want = EXPECT_SIZE[pose]
        cells: list[str] = []
        for combo in combos:
            lang, theme = combo.split("-")
            name = f"{sid}-{combo}"
            mock = mockups / ("png" if lang == "zh" else "png-en") / f"{sid}-{theme}.png"
            shot = out_dir / f"{name}.png"
            figs: list[str] = []
            # 稿图
            if mock.is_file():
                copy_if_changed(mock, files_dir / "mock" / f"{name}.png")
                msz = png_size(mock)
                figs.append(f"<figure><img loading='lazy' src='{esc(rel_files)}/mock/{esc(name)}.png' alt='稿图 {esc(name)}'>"
                            f"<figcaption>稿图{(' ' + str(msz[0]) + '×' + str(msz[1])) if msz else ''}</figcaption></figure>")
            else:
                n_missing_mock += 1
                figs.append(f"<figure><div class='missing'>稿图没有这一张（{esc(mock.relative_to(mockups))}）</div></figure>")
            # 实拍
            ssz = png_size(shot)
            if ssz:
                n_have += 1
                ok_size = ssz == want
                if not ok_size:
                    n_bad_size += 1
                small = files_dir / "shot" / f"{name}.png"
                if shrink(shot, small, SHRINK_WIDTH):
                    link = os.path.relpath(shot, report.parent)
                    img = f"<a href='{esc(link)}'><img loading='lazy' src='{esc(rel_files)}/shot/{esc(name)}.png' alt='实拍 {esc(name)}'></a>"
                else:
                    img = f"<div class='missing'>缩图失败，原图：<a href='{esc(os.path.relpath(shot, report.parent))}'>{esc(name)}.png</a></div>"
                size_note = f"{ssz[0]}×{ssz[1]}" + ("" if ok_size else f" <span class='bad'>⚠️ 该是 {want[0]}×{want[1]}</span>")
                figs.append(f"<figure>{img}<figcaption>实拍 {size_note}</figcaption></figure>")
            else:
                why = failed.get(name)
                if why:
                    n_failed += 1
                    figs.append(f"<figure><div class='missing'><span class='bad'>没拍成</span>：{esc(why)}</div></figure>")
                else:
                    figs.append("<figure><div class='missing'>还没拍</div></figure>")
            cells.append(f"<div class='combo'><h3>{esc(COMBO_LABEL.get(combo, combo))}</h3><div class='pair'>{''.join(figs)}</div></div>")
        sections.append(
            f"<section class='screen' id='{esc(sid)}'><h2>{esc(sid)}</h2>"
            f"<p class='meta'>姿态 {esc(pose)} · 实拍应为 {want[0]}×{want[1]}{(' · ' + esc(title)) if title else ''}</p>"
            f"<div class='combos'>{''.join(cells)}</div></section>")

    stats = [f"{len(screens)} 屏 × {len(combos)} 组合 = {n_combos}", f"有图 {n_have}", f"没拍成 {n_failed}",
             f"缺（还没拍）{n_combos - n_have - n_failed}"]
    if n_bad_size:
        stats.append(f"<span class='bad'>尺寸不对 {n_bad_size}</span>")
    if n_missing_mock:
        stats.append(f"<span class='warn'>稿图缺 {n_missing_mock}</span>")
    info = last_run_info(out_dir)
    doc = (
        "<!doctype html><html lang='zh'><head><meta charset='utf-8'>"
        "<meta name='viewport' content='width=device-width, initial-scale=1'>"
        "<title>iPhone Duo 实拍对照</title>"
        f"<style>{CSS}</style></head><body>"
        "<h1>iPhone Duo 实拍对照</h1>"
        "<p class='sub'>稿图（左）和实拍（右）并排，四个组合；不算差异分数，Duo 这一趟靠人看。点实拍看原图。</p>"
        f"<div class='stats'>{''.join(f'<div class=stat>{s}</div>' for s in stats)}</div>"
        + (f"<pre class='info'>{esc(info)}</pre>" if info else "")
        + "".join(sections) + "</body></html>")
    report.parent.mkdir(parents=True, exist_ok=True)
    report.write_text(doc, "utf-8")
    print(f"duo-report: {report}（{len(screens)} 屏 × {len(combos)} = {n_combos} 组合 · 有图 {n_have} · 没拍成 {n_failed} · 尺寸不对 {n_bad_size}）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
