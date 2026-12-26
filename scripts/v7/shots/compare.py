#!/usr/bin/env python3
"""v7 Q · 实拍 × 稿图对照报告（每屏一行：稿图 / 实拍 / 差异热图）+ summary.json。

用法：python3 -I scripts/v7/shots/compare.py <out-dir> <mockups-dir> <report.html> [选项]
  <out-dir>      shoot-all.sh 的产出：<id>-<lang>-<theme>.png（@3x 1206×2622）、failed.txt、run-info.txt
  <mockups-dir>  design/v7-street/mockups（要有 screens.html、png/ 中文稿、png-en/ 英文稿，稿图 804×1750 @2x）
  <report.html>  报告。旁边写 summary.json 与 <报告名>-files/（稿图副本、缩到 804 宽的实拍、差异热图）；
                 报告只用相对路径引用 <报告名>-files/，整个文件夹拷走照样能看（点实拍看 @3x 原图的链接除外）。
选项：
  --summary <path>  summary.json 写到哪（默认和报告同目录）
  --repo <path>     从哪个仓库读 MockupScreenRegistry 判「未接线」（默认本脚本所在的仓库）
  --fresh           不复用上一份 summary.json 里算过的分数，全部重算
  --flag <n>        强差异占比 ≥ n% 记「差异大」（默认 12）

差异怎么算（数字的来源都在这里）：
  实拍 1206×2622 等比缩到 804 宽（高 1748，LANCZOS）。稿图高 1750 的比它多 2 行，多出来的在上还是在下逐张不定：
  取稿图哪 1748 行，偏移 0 / 1 / 2 三种都算，留强差异最小的（summary 里记在 mock_dy；2026-11-11 最终门那批 360 张：0 的 207、1 的 76、2 的 77）。
  —— 2026-11-11 之前只比前 1748 行。稿图在设计分支 6507fdb6 重出之后，有些屏整体低了 2px：45-income-add 中·昼的实拍与 11-10 gate3 那一轮
  几乎逐像素相同（两张实拍互比强差异 0.23%，全在屏底那条横条上），分数却从 3.34 变成 7.25；取第 2 行起是 1.90
  （7.25 / 1.90 是最终门同一批实拍改前改后各算一遍的数；同批还有 46-goal 中·昼 6.36 → 1.69、43-vault 英·昼 9.80 → 3.80、55-ob-close 中·夜 6.98 → 2.86）。
  360 张里 152 张的分数因此变小、没有变大的（先试偏移 0、严格更小才换）；≥ 12% 的 37 张一张没少。
  稿图 PNG 有 804 宽和 806 宽两种（2026-11-11 数：360 张里 804×1750 248 张、806×1750 88 张、804×1748 16 张、806×1748 4 张；
  806 的是出图时多带了 2 列画板，拿同一屏新旧两版互比过：多出来的有的两边各一列、有的全在左边）。实拍一律按 804 缩 ——
  2026-11-11 之前是按稿图自己的宽缩，806 宽的稿图会让实拍多放大 0.25%，屏底差约 4px、分数虚高（V2B 在 48 屏上查实的）；
  806 宽的稿图取哪 804 列：偏移 0 / 1 / 2 三种都算，留强差异最小的（summary 里记在 mock_dx）。
  两边先各做半径 1.0 的高斯模糊（吃掉抗锯齿和半像素错位），逐像素取 RGB 三通道差的最大值：
    ≥ 48 记「强差异」（热图红），16–47 记「弱差异」（热图黄）。
  不计分：顶上 54pt 状态栏（kit.css `.statusbar` 高 54；稿图钉 9:41，实拍是模拟器的钟）与四角 56pt 圆角之外
  （kit.css `.phone` border-radius 56，圆角外是稿图画板的底色）；热图上这两块蒙灰。
  分数 = 强差异像素占计分像素的百分比（score）；另记弱差异占比（weak）与平均差（mean，0–100）。
  「≈街区」：和同语言同主题的 01-street 实拍缩成 1/4 再比，强差异 < 3% —— 注册表里没有这个 id 或 prepare
  没跳页时，App 停在街区（MockupScreenRegistry.run 的兜底），拍出来就是这样。
没有 PIL 时：用 sips 缩放，只并排、不出热图和分数（summary 里 score 为 null）。
「不做」：本目录 not-built.tsv 里列的屏（稿图里有、App 里不做：苹果的系统弹层、用户裁定不做的屏）。它们照样列在报告和矩阵里，
  状态写「不做」+ 原因；不进「几屏 / 几组合 / 有图 / 缺 / 未接线 / 中位数 / 差异大」任何一个合计（shoot-all.sh 默认也不拍它们）。
"""
from __future__ import annotations

import argparse
import datetime as _dt
import html
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

try:
    from PIL import Image, ImageChops, ImageDraw, ImageFilter
    HAVE_PIL = True
except Exception:  # noqa: BLE001 —— 没有 PIL 就退到 sips
    HAVE_PIL = False

LANGS = ("zh", "en")
THEMES = ("dark", "light")
COMBOS = tuple(f"{l}-{t}" for l in LANGS for t in THEMES)
COMBO_LABEL = {"zh-dark": "中·夜", "zh-light": "中·昼", "en-dark": "英·夜", "en-light": "英·昼"}

# 差异参数（改了就把 PARAMS_VERSION +1，旧 summary 里的分数不再复用）
PARAMS_VERSION = 2   # 2：稿图竖向取哪 1748 行也试 0 / 1 / 2（2026-11-11）
BLUR = 1.0
WEAK = 16
STRONG = 48
MASK_TOP_PT = 54       # kit.css .statusbar { height: 54px }
CORNER_PT = 56         # kit.css .phone { border-radius: 56px }
PHONE_PT_W = 402       # kit.css .phone { width: 402px }
PHONE_PX_W = 804       # 稿图是 @2x：手机框 402pt = 804px（稿图 PNG 宽 804 或 806，见 diff_pair）
STREET_LIKE = 3.0      # 和 01-street 的强差异 < 3% ⇒ ≈街区
STREET_ID = "01-street"

HERE = Path(__file__).resolve().parent
DEFAULT_REPO = HERE.parent.parent.parent


# ---------------------------------------------------------------- 稿图清单

def read_screens(screens_html: Path) -> list[tuple[str, str]]:
    """screens.html 里全部 `S.push(['<id>', '<说明>'`，去掉 -ia 宽板；按文件里的顺序。"""
    text = screens_html.read_text("utf-8")
    out, seen = [], set()
    for m in re.finditer(r"S\.push\(\[\s*'([^']+)'\s*,\s*'((?:[^'\\]|\\.)*)'", text):
        sid, title = m.group(1), m.group(2).replace("\\'", "'")
        if sid.endswith("-ia") or sid in seen:
            continue
        seen.add(sid)
        out.append((sid, title))
    if not out:  # 说明文字不是单引号字符串时退回只抽 id
        for m in re.finditer(r"S\.push\(\['([^']+)'", text):
            sid = m.group(1)
            if not sid.endswith("-ia") and sid not in seen:
                seen.add(sid)
                out.append((sid, ""))
    return out


def read_not_built(path: Path) -> dict[str, str]:
    """not-built.tsv：<稿图 id><TAB><原因>，# 开头是注释。没有这份文件 = 空表。"""
    out: dict[str, str] = {}
    try:
        lines = path.read_text("utf-8").splitlines()
    except OSError:
        return out
    for line in lines:
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        sid, _, why = line.partition("\t")
        if sid.strip():
            out[sid.strip()] = why.strip()
    return out


# ---------------------------------------------------------------- 注册表（静态读 Swift 源码）

def parse_registry(repo: Path) -> dict:
    """读 MockupScreenRegistry.all() 里没被注释掉的 `MockupScreens<组>.screens`，再到各组文件里抽 id。

    抽 id 的两种写法：`MockupScreen(id: "<字面量>")`；`MockupScreen(id: <变量>)` 时再读同文件
    `static let ids = [ "…", … ]` 里的字面量（W 组就是这样写的）。
    行尾注释 `// 15 52 57 59（U6 …）` 用来给还没接线的 id 标归属组。
    """
    reg = repo / "finance/V7/Shell/MockupScreenRegistry.swift"
    info = {"parsed": False, "source": str(reg), "active_groups": [], "registered": {}, "planned": {}}
    if not reg.is_file():
        return info
    text = reg.read_text("utf-8")
    m = re.search(r"static func all\(\)(.*?)return groups", text, re.S)
    body = m.group(1) if m else text
    active: list[str] = []
    planned: dict[str, list[str]] = {}
    for line in body.splitlines():
        hit = re.search(r"MockupScreens(\w+)\.screens", line)
        if not hit:
            continue
        group = hit.group(1)
        code = line.split("//", 1)[0]
        if "MockupScreens" in code and group not in active:
            active.append(group)
        tail = line.split("//")[-1]
        nums = re.findall(r"\b(\d{2}[a-z]?)\b", tail.split("（")[0])
        planned.setdefault(group, [])
        for n in nums:
            if n not in planned[group]:
                planned[group].append(n)
    registered: dict[str, list[str]] = {}
    files: dict[str, str] = {}
    defs: dict[str, Path] = {}  # 组名 → 定义 `enum MockupScreens<组>` 的文件（整棵 finance/ 只扫一遍）
    for p in (repo / "finance").rglob("*.swift"):
        t = p.read_text("utf-8", errors="replace")
        if "MockupScreens" not in t:
            continue
        # 只认行首的定义（MockupScreenRegistry.swift 的注释里也写着 `enum MockupScreensU1 { … }`）
        for g in re.findall(r"(?m)^\s*(?:(?:public|internal|fileprivate|private)\s+)?enum\s+MockupScreens(\w+)\b", t):
            defs.setdefault(g, p)
    # 聚合组（`MockupScreensAI.screens = MockupScreensAIA1.screens + …`）：它自己那个文件里没有字面量 id，
    # 要把它引用的组也算进来，不然 73–92 那些屏会被标成「未接线」（A3 交付时指出，总控 11-11 修）。
    queue = list(active)
    while queue:
        g = queue.pop(0)
        src = defs.get(g)
        if src is None:
            continue
        for ref in re.findall(r"MockupScreens(\w+)\.screens", src.read_text("utf-8", errors="replace")):
            if ref != g and ref not in active and ref in defs:
                active.append(ref)
                queue.append(ref)
    for group in active:
        src = defs.get(group)
        if src is None:
            continue
        files[group] = str(src.relative_to(repo))
        s = src.read_text("utf-8", errors="replace")
        ids = re.findall(r'MockupScreen\(\s*id:\s*"([^"]+)"', s)
        if re.search(r"MockupScreen\(\s*id:\s*[A-Za-z_]", s):
            for block in re.findall(r"static\s+let\s+ids\s*(?::[^=]+)?=\s*\[(.*?)\]", s, re.S):
                ids += re.findall(r'"([^"]+)"', block)
        for sid in ids:
            registered.setdefault(sid, [])
            if group not in registered[sid]:
                registered[sid].append(group)
    info.update(parsed=True, active_groups=active, registered=registered, planned=planned, files=files)
    return info


def owner_groups(sid: str, reg: dict) -> list[str]:
    if sid in reg.get("registered", {}):
        return reg["registered"][sid]
    num = sid.split("-", 1)[0]
    return [g for g, nums in reg.get("planned", {}).items() if num in nums]


# ---------------------------------------------------------------- 图像

def png_size(path: Path) -> tuple[int, int] | None:
    try:
        with path.open("rb") as f:
            head = f.read(24)
        if head[:8] != b"\x89PNG\r\n\x1a\n":
            return None
        return int.from_bytes(head[16:20], "big"), int.from_bytes(head[20:24], "big")
    except OSError:
        return None


def build_mask(w: int, h_full: int, h: int, scale: float):
    """计分掩膜（L：255 计分 / 0 不计）：圆角内、状态栏以下。"""
    mask = Image.new("L", (w, h_full), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, w - 1, h_full - 1), radius=round(CORNER_PT * scale), fill=255)
    ImageDraw.Draw(mask).rectangle((0, 0, w - 1, round(MASK_TOP_PT * scale) - 1), fill=0)
    return mask.crop((0, 0, w, h))


_MASKS: dict = {}


def diff_pair(mock_path: Path, shot_path: Path, out_shot: Path, out_diff: Path) -> dict:
    mock = Image.open(mock_path).convert("RGB")
    shot = Image.open(shot_path).convert("RGB")
    # 手机框是 402pt = 804px（@2x）。有些稿图出图时多带了 1–2 列画板（宽 806；多出来的在左、在右、还是两边各一列，逐张不定）：
    # 实拍一律按 804 宽缩，稿图取哪 804 列就把 0 … (宽 − 804) 几种都试一遍、留强差异最小的那种（见文件头「差异怎么算」）。
    w = min(mock.width, PHONE_PX_W)
    h_shot = round(shot.height * w / shot.width)
    shot_s = shot.resize((w, h_shot), Image.Resampling.LANCZOS)
    shot_s.save(out_shot, compress_level=4)
    h = min(h_shot, mock.height)
    sc = shot_s.crop((0, 0, w, h))
    sc_blur = sc.filter(ImageFilter.GaussianBlur(BLUR))
    key = (w, mock.height, h)
    if key not in _MASKS:
        _MASKS[key] = build_mask(w, mock.height, h, w / PHONE_PT_W)
    mask = _MASKS[key]
    best = None
    # 竖向同理：稿图高 1750 的比缩好的实拍（1748）多 2 行，多出来的在上还是在下逐张不定 —— 取哪 1748 行也把 0 … (高 − 1748) 都试一遍。
    # 先试 (0, 0)、严格更小才换：没有更好的对齐时结果与只比前 1748 行、前 804 列完全相同。
    for dy in range(0, mock.height - h + 1):
        for dx in range(0, mock.width - w + 1):
            mc_try = mock.crop((dx, dy, dx + w, dy + h))
            d = ImageChops.difference(mc_try.filter(ImageFilter.GaussianBlur(BLUR)), sc_blur)
            r, g, b = d.split()
            dm_try = ImageChops.lighter(ImageChops.lighter(r, g), b)
            hist_try = dm_try.histogram(mask=mask)
            strong_try = sum(hist_try[STRONG:]) / (sum(hist_try) or 1) * 100
            if best is None or strong_try < best[0]:
                best = (strong_try, dx, dy, mc_try, dm_try, hist_try)
    _, mock_dx, mock_dy, mc, dm, hist = best
    n = sum(hist) or 1
    strong = sum(hist[STRONG:]) / n * 100
    weak = sum(hist[WEAK:STRONG]) / n * 100
    mean = sum(i * c for i, c in enumerate(hist)) / n / 255 * 100
    # 热图：稿图压暗做底，弱差异黄、强差异红，不计分的地方蒙灰
    heat = mc.convert("L").point(lambda v: int(v * 0.3)).convert("RGB")
    yellow = Image.new("RGB", (w, h), (255, 205, 0))
    red = Image.new("RGB", (w, h), (255, 45, 45))
    heat = Image.composite(yellow, heat, dm.point(lambda v: 150 if WEAK <= v < STRONG else 0))
    heat = Image.composite(red, heat, dm.point(lambda v: 235 if v >= STRONG else 0))
    heat = Image.composite(Image.new("RGB", (w, h), (118, 118, 135)), heat, ImageChops.invert(mask).point(lambda v: 150 if v else 0))
    heat.save(out_diff, compress_level=4)
    return {"score": round(strong, 2), "weak": round(weak, 2), "mean": round(mean, 2),
            "shot_size": list(shot.size), "mock_size": list(mock.size), "mock_dx": mock_dx, "mock_dy": mock_dy}


def thumb(path: Path):
    """≈街区判定用的小图（宽 201，灰度）。"""
    im = Image.open(path).convert("L")
    w = 201
    return im.resize((w, round(im.height * w / im.width)), Image.Resampling.BILINEAR)


def strong_pct(a, b) -> float:
    h = min(a.height, b.height)
    d = ImageChops.difference(a.crop((0, 0, a.width, h)), b.crop((0, 0, b.width, h)))
    top = round(MASK_TOP_PT * a.width / PHONE_PT_W)
    d = d.crop((0, top, d.width, d.height))
    hist = d.histogram()
    return sum(hist[STRONG:]) / (sum(hist) or 1) * 100


def sips_resize(src: Path, dst: Path, width: int) -> bool:
    try:
        subprocess.run(["sips", "--resampleWidth", str(width), str(src), "--out", str(dst)],
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return True
    except (OSError, subprocess.CalledProcessError):
        return False


# ---------------------------------------------------------------- 杂项

def read_failed(out_dir: Path) -> dict[str, str]:
    p = out_dir / "failed.txt"
    res: dict[str, str] = {}
    if p.is_file():
        for line in p.read_text("utf-8", errors="replace").splitlines():
            parts = line.split("\t")
            if parts and parts[0]:
                res[parts[0]] = " · ".join(x for x in parts[1:] if x)
    return res


def last_run_info(out_dir: Path) -> str:
    p = out_dir / "run-info.txt"
    if not p.is_file():
        return ""
    blocks = re.split(r"(?m)^(?=== .* 开拍$)", p.read_text("utf-8", errors="replace"))
    return blocks[-1].strip() if blocks else ""


def git_head(repo: Path) -> str:
    try:
        return subprocess.run(["git", "-C", str(repo), "rev-parse", "--short", "HEAD"], capture_output=True,
                              text=True, check=True).stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        return ""


def fstat(p: Path) -> list | None:
    try:
        st = p.stat()
        return [int(st.st_mtime), st.st_size]
    except OSError:
        return None


def copy_if_changed(src: Path, dst: Path) -> None:
    """稿图副本：大小和修改时刻都一样就不动；APFS 上用 `cp -c` 克隆（不占额外空间、改一边不影响另一边）。"""
    s = src.stat()
    try:
        d = dst.stat()
        if d.st_size == s.st_size and int(d.st_mtime) == int(s.st_mtime):
            return
    except OSError:
        pass
    try:
        dst.unlink()
    except OSError:
        pass
    r = subprocess.run(["cp", "-c", "-p", str(src), str(dst)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if r.returncode != 0:
        shutil.copy2(src, dst)


def median(xs: list[float]) -> float | None:
    xs = sorted(xs)
    if not xs:
        return None
    m = len(xs) // 2
    return xs[m] if len(xs) % 2 else (xs[m - 1] + xs[m]) / 2


# ---------------------------------------------------------------- 主流程

def main() -> int:
    ap = argparse.ArgumentParser(description="v7 实拍 × 稿图对照报告", add_help=True)
    ap.add_argument("out_dir")
    ap.add_argument("mockups_dir")
    ap.add_argument("report")
    ap.add_argument("--summary")
    ap.add_argument("--repo", default=str(DEFAULT_REPO))
    ap.add_argument("--fresh", action="store_true")
    ap.add_argument("--flag", type=float, default=12.0)
    a = ap.parse_args()

    out_dir = Path(a.out_dir).resolve()
    mockups = Path(a.mockups_dir).resolve()
    report = Path(a.report).resolve()
    repo = Path(a.repo).resolve()
    summary_path = Path(a.summary).resolve() if a.summary else report.parent / "summary.json"
    screens_html = mockups / "screens.html"
    if not out_dir.is_dir():
        print(f"compare: 没有实拍目录 {out_dir}", file=sys.stderr)
        return 2
    if not screens_html.is_file() or not (mockups / "png").is_dir():
        print(f"compare: {mockups} 里要有 screens.html 和 png/、png-en/", file=sys.stderr)
        return 2

    screens = read_screens(screens_html)
    known = {sid for sid, _ in screens}
    reg = parse_registry(repo)
    failed = read_failed(out_dir)
    not_built = read_not_built(HERE / "not-built.tsv")

    # 实拍目录里（或 failed.txt 里）稿图没有的 id（如 10-ledger-day）也放进来，只有实拍
    extra_ids: list[str] = []
    stems = [p.name[:-4] for p in sorted(out_dir.glob("*.png"))] + sorted(failed)
    for stem in stems:
        m = re.fullmatch(r"(.+)-(zh|en)-(dark|light)", stem)
        if m and m.group(1) not in known and m.group(1) not in extra_ids:
            extra_ids.append(m.group(1))
    registry_only = sorted(sid for sid in reg.get("registered", {}) if sid not in known)

    files_dir = report.parent / (report.stem + "-files")
    for sub in ("mock", "shot", "diff"):
        (files_dir / sub).mkdir(parents=True, exist_ok=True)
    rel_files = os.path.relpath(files_dir, report.parent)

    prev: dict = {}
    if summary_path.is_file() and not a.fresh:
        try:
            old = json.loads(summary_path.read_text("utf-8"))
            if old.get("params", {}).get("version") == PARAMS_VERSION and old.get("params", {}).get("pil") == HAVE_PIL:
                for sc in old.get("screens", []):
                    for combo, c in sc.get("combos", {}).items():
                        prev[f"{sc['id']}-{combo}"] = c
        except (OSError, ValueError):
            prev = {}

    rows = []
    n_new = n_reused = 0
    all_ids = [(sid, title, True) for sid, title in screens] + [(sid, "", False) for sid in extra_ids]
    street_thumbs: dict = {}
    for idx, (sid, title, in_mockups) in enumerate(all_ids, 1):
        registered = (sid in reg["registered"]) if reg["parsed"] else None
        row = {"id": sid, "order": idx, "title": title, "in_mockups": in_mockups, "registered": registered,
               "groups": owner_groups(sid, reg), "not_built": not_built.get(sid) if in_mockups else None, "combos": {}}
        for combo in COMBOS:
            lang, theme = combo.split("-")
            name = f"{sid}-{combo}"
            shot = out_dir / f"{name}.png"
            mock = mockups / ("png" if lang == "zh" else "png-en") / f"{sid}-{theme}.png"
            c = {"shot": png_size(shot) is not None, "mock": mock.is_file() and in_mockups,
                 "score": None, "weak": None, "mean": None, "street_like": None,
                 "failed": failed.get(name), "files": {}}
            if c["mock"]:
                dst = files_dir / "mock" / f"{name}.png"
                copy_if_changed(mock, dst)
                c["files"]["mock"] = f"{rel_files}/mock/{name}.png"
            if c["shot"]:
                c["files"]["orig"] = os.path.relpath(shot, report.parent)
                out_shot = files_dir / "shot" / f"{name}.png"
                out_diff = files_dir / "diff" / f"{name}.png"
                stamp = {"shot_stat": fstat(shot), "mock_stat": fstat(mock) if c["mock"] else None}
                old = prev.get(name)
                reuse = (old and old.get("stamp") == stamp and out_shot.is_file()
                         and (not c["mock"] or not HAVE_PIL or out_diff.is_file()))
                if reuse:
                    for k in ("score", "weak", "mean", "shot_size", "mock_size"):
                        if k in old:
                            c[k] = old[k]
                    n_reused += 1
                elif HAVE_PIL and c["mock"]:
                    c.update(diff_pair(mock, shot, out_shot, out_diff))
                    n_new += 1
                elif HAVE_PIL:
                    im = Image.open(shot).convert("RGB")
                    im.resize((804, round(im.height * 804 / im.width)), Image.Resampling.LANCZOS).save(out_shot)
                    c["shot_size"] = list(im.size)
                    n_new += 1
                else:
                    sips_resize(shot, out_shot, 804)
                    n_new += 1
                c["stamp"] = stamp
                c["files"]["shot"] = f"{rel_files}/shot/{name}.png"
                if HAVE_PIL and c["mock"]:
                    c["files"]["diff"] = f"{rel_files}/diff/{name}.png"
                # ≈街区：和同组合的 01-street 实拍比（01 自己不比）
                if HAVE_PIL and sid != STREET_ID:
                    ref = out_dir / f"{STREET_ID}-{combo}.png"
                    if png_size(ref):
                        if combo not in street_thumbs:
                            street_thumbs[combo] = thumb(ref)
                        c["street_like"] = strong_pct(thumb(out_shot), street_thumbs[combo]) < STREET_LIKE
            # 状态（matrix.py 和报告共用这一份口径）
            if row["not_built"] is not None:
                c["status"] = "不做"
            elif registered is False and in_mockups:
                c["status"] = "未接线"
            elif not c["shot"]:
                c["status"] = "缺"
            elif not c["mock"]:
                c["status"] = "有·无稿图"
            else:
                c["status"] = "有"
            c["big_diff"] = bool(c["score"] is not None and c["score"] >= a.flag)
            row["combos"][combo] = c
        rows.append(row)

    # ---------------- 汇总
    in_mock = [r for r in rows if r["in_mockups"]]
    skipped = [r for r in in_mock if r["not_built"] is not None]
    phone = [r for r in in_mock if r["not_built"] is None]   # 要做的屏：下面的合计只算它们
    combos_all = [(r, k, c) for r in phone for k, c in r["combos"].items()]
    have = sum(1 for _, _, c in combos_all if c["shot"])
    missing = sum(1 for _, _, c in combos_all if not c["shot"])
    failed_n = sum(1 for _, _, c in combos_all if not c["shot"] and c["failed"])
    unwired = [r["id"] for r in phone if r["registered"] is False]
    # 没接线的屏拍到的是街区兜底，分数没意义：中位数和「差异大」都不算它们
    wired = [(r, k, c) for r, k, c in combos_all if r["registered"] is not False]
    scores = [c["score"] for _, _, c in wired if c["score"] is not None]
    big = [(r["id"], k, c["score"]) for r, k, c in wired if c["big_diff"]]
    street_like = [(r["id"], k) for r, k, c in combos_all if c["street_like"] and r["registered"]]
    per_combo = {k: {"have": sum(1 for r in phone if r["combos"][k]["shot"]),
                     "missing": sum(1 for r in phone if not r["combos"][k]["shot"]),
                     "median": median([r["combos"][k]["score"] for r in phone
                                       if r["combos"][k]["score"] is not None and r["registered"] is not False])}
                 for k in COMBOS}
    totals = {"screens": len(phone), "combos": len(combos_all), "have": have, "missing": missing,
              "failed": failed_n, "unwired_screens": len(unwired), "unwired": unwired,
              "median_score": median(scores), "big_diff": big, "street_like_registered": street_like,
              "per_combo": per_combo,
              "mockup_screens": len(in_mock),
              "not_built": [{"id": r["id"], "reason": r["not_built"]} for r in skipped]}
    summary = {
        "generated": _dt.datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        "tool": "scripts/v7/shots/compare.py",
        "out_dir": str(out_dir), "mockups_dir": str(mockups), "report": str(report),
        "repo": str(repo), "repo_head": git_head(repo), "run_info": last_run_info(out_dir),
        "params": {"version": PARAMS_VERSION, "pil": HAVE_PIL, "blur": BLUR, "weak": WEAK, "strong": STRONG,
                   "mask_top_pt": MASK_TOP_PT, "corner_pt": CORNER_PT, "street_like": STREET_LIKE, "flag": a.flag},
        "combos": list(COMBOS),
        "registry": {"parsed": reg["parsed"], "source": reg["source"], "active_groups": reg["active_groups"],
                     "files": reg.get("files", {}), "planned": reg.get("planned", {}),
                     "registry_only_ids": registry_only},
        "totals": totals,
        "screens": rows,
    }
    summary_path.parent.mkdir(parents=True, exist_ok=True)
    summary_path.write_text(json.dumps(summary, ensure_ascii=False, indent=1), "utf-8")
    report.write_text(render_html(summary), "utf-8")
    med = totals["median_score"]
    print(f"compare: {totals['screens']} 屏"
          + (f"（稿图 {len(in_mock)} 屏，其中 {len(skipped)} 屏不做）" if skipped else "")
          + f" · {totals['combos']} 组合 · 有图 {have} · 缺 {missing}"
          f"（其中拍失败 {failed_n}）· 未接线 {len(unwired)} 屏 · 差异中位数 "
          f"{'—' if med is None else f'{med:.1f}%'} · 新算 {n_new} / 复用 {n_reused}"
          f"{'' if HAVE_PIL else ' · 没有 PIL：只并排、无热图'}")
    if big:
        top = sorted(big, key=lambda x: -x[2])[:10]
        print(f"compare: 差异 ≥ {a.flag:g}% 的 {len(big)} 个组合（前 10）：" + " · ".join(f"{i} {COMBO_LABEL[k]} {v:.1f}%" for i, k, v in top))
    if street_like:
        print("compare: 已接线却≈街区（prepare 没跳页？）：" + " · ".join(f"{i} {COMBO_LABEL[k]}" for i, k in street_like))
    if failed_n:
        print(f"compare: 拍失败 {failed_n} 个组合，原因见 {out_dir / 'failed.txt'}")
    print(f"compare: 报告 {report}")
    print(f"compare: 汇总 {summary_path}")
    return 0


# ---------------------------------------------------------------- HTML

CSS = """
:root{--bg:#f3f2ec;--fg:#17171b;--muted:#6a6a72;--card:#fff;--line:#dcdbd2;--chip:#ecebe4;--accent:#5b7c00;
--ok:#2d7a45;--warn:#a86b00;--bad:#c23a22;--unw:#6c5bb3;--w:300px;--onion:.5}
@media (prefers-color-scheme:dark){:root:not([data-theme=light]){--bg:#0e0e11;--fg:#ececef;--muted:#9a9aa4;--card:#18181d;
--line:#2b2b33;--chip:#23232a;--accent:#c8f000;--ok:#5fc27e;--warn:#e0a63a;--bad:#ff6b52;--unw:#a99cf0}}
:root[data-theme=dark]{--bg:#0e0e11;--fg:#ececef;--muted:#9a9aa4;--card:#18181d;--line:#2b2b33;--chip:#23232a;--accent:#c8f000;
--ok:#5fc27e;--warn:#e0a63a;--bad:#ff6b52;--unw:#a99cf0}
*{box-sizing:border-box}html,body{margin:0;background:var(--bg);color:var(--fg)}
body{font:14px/1.45 -apple-system,BlinkMacSystemFont,"PingFang SC","Helvetica Neue",sans-serif;padding:16px}
h1{font-size:20px;margin:0 0 4px}h2{font-size:15px;margin:20px 0 8px}
.meta{color:var(--muted);font-size:12px;white-space:pre-wrap;overflow-wrap:anywhere;margin:6px 0 10px}
.stats{display:flex;flex-wrap:wrap;gap:8px;margin:10px 0}
.stat{background:var(--card);border:1px solid var(--line);border-radius:8px;padding:8px 12px}
.stat b{font-size:18px;display:block}
.ctl{position:sticky;top:0;z-index:5;background:var(--bg);padding:8px 0;border-bottom:1px solid var(--line);
display:flex;flex-wrap:wrap;gap:8px 14px;align-items:center}
.ctl .grp{display:flex;gap:4px;align-items:center;flex-wrap:wrap}
button,.ctl input[type=search]{font:inherit;color:inherit;background:var(--chip);border:1px solid var(--line);
border-radius:6px;padding:4px 9px;cursor:pointer;min-height:30px}
button.on{background:var(--fg);color:var(--bg);border-color:var(--fg)}
.row{background:var(--card);border:1px solid var(--line);border-radius:10px;margin:12px 0;padding:10px 12px}
.row[hidden]{display:none}
.head{display:flex;flex-wrap:wrap;gap:6px 12px;align-items:baseline}
.head .id{font:600 15px ui-monospace,Menlo,monospace}.head .title{color:var(--muted);font-size:12px;flex:1 1 240px;min-width:0;overflow-wrap:anywhere}
.tag{font-size:11px;border-radius:4px;padding:1px 6px;border:1px solid var(--line);color:var(--muted)}
.tag.unw{color:var(--unw);border-color:var(--unw)}
.chips{display:flex;gap:6px;flex-wrap:wrap;margin:6px 0}
.chip{font-size:12px;border-radius:999px;padding:2px 10px;background:var(--chip);border:1px solid transparent;cursor:pointer}
.chip.sel{border-color:var(--fg)}
.s-ok{color:var(--ok)}.s-big{color:var(--warn)}.s-miss{color:var(--bad)}.s-unw{color:var(--unw)}
.trip{display:none;gap:10px;grid-template-columns:repeat(3,var(--w));overflow-x:auto}.trip.show{display:grid}
figure{margin:0;min-width:0}
figcaption{font-size:11px;color:var(--muted);margin-bottom:3px;overflow-wrap:anywhere}
.ph{position:relative;width:100%;aspect-ratio:804/1750;background:var(--chip);border-radius:8px;overflow:hidden;
display:flex;align-items:center;justify-content:center;color:var(--muted);font-size:12px;text-align:center;padding:8px}
.ph img{position:absolute;inset:0;width:100%;height:auto}
.ph img.over{display:none;opacity:var(--onion)}
body.onion .ph img.over{display:block}
.warn{color:var(--warn)}.bad{color:var(--bad)}
table{border-collapse:collapse;font-size:12px}td,th{border:1px solid var(--line);padding:3px 8px;text-align:left}
@media (max-width:700px){.trip{grid-template-columns:repeat(3,minmax(0,1fr));gap:6px}.row{padding:10px 8px}}
"""

JS = r"""
const $=s=>document.querySelector(s),$$=s=>[...document.querySelectorAll(s)];
let combo='zh-dark',onlyBad=false,sortBy='order';
function apply(){
  const q=($('#q').value||'').trim().toLowerCase();
  const rows=$$('.row');
  rows.forEach(r=>{
    r.querySelectorAll('.trip').forEach(t=>t.classList.toggle('show',t.dataset.c===r.dataset.sel));
    r.querySelectorAll('.chip').forEach(c=>c.classList.toggle('sel',c.dataset.c===r.dataset.sel));
    const bad=r.dataset['bad_'+r.dataset.sel.replace('-','_')]==='1';
    r.hidden=(q&&!r.dataset.id.toLowerCase().includes(q))||(onlyBad&&!bad);
  });
  const box=$('#rows');
  const key=r=>{if(sortBy==='order')return +r.dataset.order;const v=parseFloat(r.dataset['s_'+r.dataset.sel.replace('-','_')]);return isNaN(v)?1:-v;};
  rows.sort((a,b)=>key(a)-key(b)).forEach(r=>box.appendChild(r));
}
function setCombo(c){combo=c;$$('.row').forEach(r=>r.dataset.sel=c);$$('[data-combo]').forEach(b=>b.classList.toggle('on',b.dataset.combo===c));apply();}
document.addEventListener('click',e=>{
  const b=e.target.closest('[data-combo]');if(b){setCombo(b.dataset.combo);return;}
  const ch=e.target.closest('.chip');if(ch){ch.closest('.row').dataset.sel=ch.dataset.c;apply();return;}
  const f=e.target.closest('[data-filter]');if(f){onlyBad=f.dataset.filter==='bad';$$('[data-filter]').forEach(x=>x.classList.toggle('on',x===f));apply();return;}
  const s=e.target.closest('[data-sort]');if(s){sortBy=s.dataset.sort;$$('[data-sort]').forEach(x=>x.classList.toggle('on',x===s));apply();return;}
  if(e.target.id==='onion'){document.body.classList.toggle('onion');e.target.classList.toggle('on');}
});
$('#q').addEventListener('input',apply);
$('#size').addEventListener('input',e=>document.documentElement.style.setProperty('--w',e.target.value+'px'));
$('#op').addEventListener('input',e=>document.documentElement.style.setProperty('--onion',e.target.value/100));
setCombo('zh-dark');
"""


def esc(s) -> str:
    return html.escape(str(s), quote=True)


def chip_text(c: dict) -> tuple[str, str]:
    st = c["status"]
    if st == "不做":
        return "s-unw", "不做"
    if st == "未接线":
        return "s-unw", "未接线" + ("·街区兜底" if c["shot"] else "")
    if st == "缺":
        return "s-miss", "缺" + ("·拍失败" if c["failed"] else "")
    if c["score"] is None:
        return "s-ok", st
    tail = " ≈街区" if c.get("street_like") else ""
    return ("s-big" if c["big_diff"] or tail else "s-ok"), f"{c['score']:.1f}%{tail}"


def is_bad(c: dict) -> bool:
    if c["status"] == "不做":
        return False
    return c["status"] in ("未接线", "缺") or c["big_diff"] or bool(c.get("street_like"))


def render_html(sm: dict) -> str:
    t = sm["totals"]
    med = t["median_score"]
    out = ["<!doctype html><html lang='zh-Hans'><head><meta charset='utf-8'>",
           "<meta name='viewport' content='width=device-width, initial-scale=1'>",
           "<title>v7 实拍对照</title><style>", CSS, "</style></head><body>"]
    out.append("<h1>v7 实拍 × 稿图</h1>")
    out.append(f"<div class='meta'>生成 {esc(sm['generated'])} · 仓库头 {esc(sm['repo_head'])} · 实拍 {esc(sm['out_dir'])}\n"
               f"{esc(sm['run_info'])}</div>")
    out.append("<div class='stats'>")
    out.append(f"<div class='stat'><b>{t['screens']} 屏</b>{t['combos']} 组合</div>")
    out.append(f"<div class='stat'><b>{t['have']}</b>有实拍</div>")
    out.append(f"<div class='stat'><b class='{'bad' if t['missing'] else ''}'>缺 {t['missing']} 张</b>其中拍失败 {t['failed']}</div>")
    out.append(f"<div class='stat'><b>{t['unwired_screens']} 屏</b>未接线（注册表里没有）</div>")
    if t.get("not_built"):
        out.append(f"<div class='stat'><b>{len(t['not_built'])} 屏</b>不做（稿图共 {t.get('mockup_screens', '—')} 屏；不进以上各数）</div>")
    out.append(f"<div class='stat'><b>{'—' if med is None else f'{med:.1f}%'}</b>强差异中位数（已接线）</div>")
    out.append(f"<div class='stat'><b class='{'warn' if t['big_diff'] else ''}'>{len(t['big_diff'])}</b>差异 ≥ {sm['params']['flag']:g}%</div>")
    if t["street_like_registered"]:
        out.append(f"<div class='stat'><b class='warn'>{len(t['street_like_registered'])}</b>已接线却≈街区</div>")
    out.append("</div>")
    pc = t["per_combo"]
    out.append("<div class='meta'>" + " · ".join(
        f"{COMBO_LABEL[k]} 有 {pc[k]['have']} / 缺 {pc[k]['missing']}"
        + ("" if pc[k]["median"] is None else f"（中位 {pc[k]['median']:.1f}%）") for k in sm["combos"]) + "</div>")
    p = sm["params"]
    out.append(f"<div class='meta'>分数 = 强差异像素占比：实拍缩到 804 宽、两边模糊 {p['blur']}px 后 RGB 差 ≥ {p['strong']} 记强（热图红）、"
               f"{p['weak']}–{p['strong'] - 1} 记弱（黄）；顶上 {p['mask_top_pt']}pt 状态栏和 {p['corner_pt']}pt 圆角外不计分（热图蒙灰）。"
               f"「≈街区」= 和 01-street 实拍几乎一样（id 没注册或 prepare 没跳页时 App 停在街区）。"
               f"{'' if p['pil'] else ' ⚠️ 没有 PIL：只并排、无热图无分数。'}</div>")
    reg = sm["registry"]
    if reg["parsed"]:
        out.append(f"<div class='meta'>注册表（{esc(Path(reg['source']).name)}）已接的组：{esc(' '.join(reg['active_groups']))}"
                   + (f" · 注册表有、稿图没有：{esc(' '.join(reg['registry_only_ids']))}" if reg["registry_only_ids"] else "")
                   + "</div>")
    # 控件
    out.append("<div class='ctl'><div class='grp'>组合 "
               + "".join(f"<button data-combo='{k}'>{COMBO_LABEL[k]}</button>" for k in sm["combos"]) + "</div>"
               "<div class='grp'><button data-filter='all' class='on'>全部</button><button data-filter='bad'>只看有问题</button></div>"
               "<div class='grp'><button data-sort='order' class='on'>按编号</button><button data-sort='score'>差异大的在前</button></div>"
               "<div class='grp'><input id='q' type='search' placeholder='搜 id'></div>"
               "<div class='grp'>图宽 <input id='size' type='range' min='160' max='520' value='300'></div>"
               "<div class='grp'><button id='onion'>叠图</button> <input id='op' type='range' min='0' max='100' value='50'></div>"
               "</div>")
    out.append("<main id='rows'>")
    for r in sm["screens"]:
        attrs = [f"data-id='{esc(r['id'])}'", f"data-order='{r['order']}'", "data-sel='zh-dark'"]
        for k, c in r["combos"].items():
            kk = k.replace("-", "_")
            attrs.append(f"data-bad_{kk}='{1 if is_bad(c) else 0}'")
            attrs.append(f"data-s_{kk}='{'' if c['score'] is None else c['score']}'")
        out.append(f"<section class='row' {' '.join(attrs)}>")
        tags = []
        if r["groups"]:
            tags.append(f"<span class='tag'>{esc('/'.join(r['groups']))}</span>")
        if r.get("not_built") is not None:
            tags.append(f"<span class='tag unw'>不做：{esc(r['not_built'])}</span>")
        elif r["registered"] is False:
            tags.append("<span class='tag unw'>未接线</span>")
        if not r["in_mockups"]:
            tags.append("<span class='tag'>稿图没有</span>")
        out.append(f"<div class='head'><span class='id'>{esc(r['id'])}</span>{''.join(tags)}"
                   f"<span class='title'>{esc(r['title'])}</span></div>")
        out.append("<div class='chips'>")
        for k, c in r["combos"].items():
            cls, txt = chip_text(c)
            tip = esc(c["failed"]) if c["failed"] else ""
            out.append(f"<span class='chip' data-c='{k}' title='{tip}'>{COMBO_LABEL[k]} <span class='{cls}'>{esc(txt)}</span></span>")
        out.append("</div>")
        for k, c in r["combos"].items():
            f = c["files"]
            out.append(f"<div class='trip' data-c='{k}'>")
            # 稿图（叠图模式下把实拍半透明盖上来）
            if "mock" in f:
                over = f"<img class='over' loading='lazy' src='{esc(f['shot'])}' alt=''>" if "shot" in f else ""
                out.append(f"<figure><figcaption>稿图 {COMBO_LABEL[k]}</figcaption><a class='ph' href='{esc(f['mock'])}' target='_blank'>"
                           f"<img loading='lazy' src='{esc(f['mock'])}' alt='稿图'>{over}</a></figure>")
            else:
                out.append(f"<figure><figcaption>稿图</figcaption><div class='ph'>{'稿图没有这一屏' if not r['in_mockups'] else '没有稿图'}</div></figure>")
            if "shot" in f:
                size = "×".join(str(x) for x in c.get("shot_size") or [])
                out.append(f"<figure><figcaption>实拍 {esc(size)}（点开原图）</figcaption><a class='ph' href='{esc(f['orig'])}' target='_blank'>"
                           f"<img loading='lazy' src='{esc(f['shot'])}' alt='实拍'></a></figure>")
            else:
                why = ("不做：" + (r.get("not_built") or "")) if c["status"] == "不做" else (
                    "拍失败：" + c["failed"] if c["failed"] else "没有实拍")
                out.append(f"<figure><figcaption>实拍</figcaption><div class='ph'>{esc(why)}</div></figure>")
            if "diff" in f:
                sc = f"强 {c['score']:.1f}% · 弱 {c['weak']:.1f}% · 均 {c['mean']:.1f}"
                out.append(f"<figure><figcaption>差异 {esc(sc)}</figcaption><a class='ph' href='{esc(f['diff'])}' target='_blank'>"
                           f"<img loading='lazy' src='{esc(f['diff'])}' alt='差异'></a></figure>")
            else:
                out.append("<figure><figcaption>差异</figcaption><div class='ph'>—</div></figure>")
            out.append("</div>")
        out.append("</section>")
    out.append("</main>")
    # 失败清单
    fails = [(r["id"], k, c["failed"]) for r in sm["screens"] for k, c in r["combos"].items() if c["failed"] and not c["shot"]]
    if fails:
        out.append("<h2>拍失败（failed.txt）</h2><table><tr><th>id</th><th>组合</th><th>原因</th></tr>")
        out += [f"<tr><td>{esc(i)}</td><td>{COMBO_LABEL[k]}</td><td>{esc(w)}</td></tr>" for i, k, w in fails]
        out.append("</table>")
    out.append("<script>" + JS + "</script></body></html>")
    return "\n".join(out)


if __name__ == "__main__":
    sys.exit(main())
