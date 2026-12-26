#!/usr/bin/env python3
"""AppIntents 元数据契约检查 —— 唯一能挡住「返回类型漏声明 OpensIntent」的一层。

为什么需要这个脚本（2026-08-11 实证，用户手上真的翻过一次车）：
  `SmartLedgerImageIntent.perform()` 的签名漏了 `& OpensIntent`，而它有两条
  `return .result(opensIntent:…)`。**编译完全通过**（带 snippet 的那组重载把
  opensIntent 的泛型位擦成了 Never，且 `IntentResultContainer: OpensIntent`
  是无条件成立的），**单测也完全看不见**（这个缺陷只活在编译产物元数据里），
  但运行期 AppIntents 拿签名和实际返回值对账，直接 fault：

      perform() returned types not declared in method signature
        - Did not declare OpensIntent but provided one
      BackgroundShortcutRunner … Execution Metrics: … didForeground: NO

  用户看到的是「快捷指令报成功 + 一条『在 PayLog 里继续改这一笔』的横幅」，
  进 App 却一个字都没有。

断言三条（每条都对应一个会被静默改坏的承诺）：
  1. SmartLedgerImageIntent.outputFlags & 1 == 1
     → OpensIntent 在场，交接不会被框架丢弃。
  2. SmartLedgerImageIntent.openAppWhenRun == False
     → 背景运行的承诺没被改坏（Tier 0「2 次点击、不开 App」）。
  3. len(SmartLedgerImageIntent.parameters) == 1
     → 参数签名一字未动，用户手上那条 Apple 签名的快捷指令不会变「需要修复」。
  另加交接链两条：OpenDraftHandoffIntent / OpenQuickAddIntent 必须 openAppWhenRun == True
     → 它们是把 App 拉到前台的那一半，改成 false 就是交接又断一次。
  另加钱包自动化一行：LogWalletTransactionIntent 必须后台（openAppWhenRun == False）、
     outputFlags 整值 == 4（仅 ProvidesDialog，2026-08-12 编译产物实测）、参数恰好 5 个
     → 用户在「钱包」个人自动化里手动映射的就是这五个参数，动一个映射全断。

用法：
    python3 scripts/check-appintents-metadata.py <path-to-finance.app>
    python3 scripts/check-appintents-metadata.py <path-to-extract.actionsdata>
    # 不传参数时自动在 ~/Library/Developer/Xcode/DerivedData 里找最新的 finance.app
加 --dump 会把整份元数据打成 JSON 输出（做前后对照用）。

outputFlags 的位（从 2026-08-11 的对照实验反推，够用即可）：
    1 = OpensIntent   4 = ProvidesDialog   32 = ShowsSnippetIntent
    HEAD（坏）= 36，修好之后 = 37。
"""

from __future__ import annotations

import argparse
import datetime
import json
import plistlib
import sys
from pathlib import Path


def _stamp(t: float) -> str:
    return datetime.datetime.fromtimestamp(t).strftime("%Y-%m-%d %H:%M:%S")

METADATA_REL = "Metadata.appintents/extract.actionsdata"

# 契约表：identifier -> 断言。None = 不检查这一项。
CONTRACT = {
    "SmartLedgerImageIntent": {
        "opens_intent": True,      # outputFlags & 1
        "open_app_when_run": False,
        "parameter_count": 1,
    },
    "OpenDraftHandoffIntent": {
        "open_app_when_run": True,
    },
    "OpenQuickAddIntent": {
        "open_app_when_run": True,
    },
    "HandOffDraftIntent": {
        "open_app_when_run": True,
    },
    # 2026-08-30 新增（真机缺陷 #1 修复）：成功卡片「修改」按钮背后的接力 intent。
    # 它是把 App 拉到前台的那一半 —— 改成 false 就是那颗按钮第二次变成死按钮。
    "OpenSavedTransactionIntent": {
        "open_app_when_run": True,
    },
    # Missing-state recovery is internal and parameter-free. Foreground declaration still needs host proof.
    "OpenAppForReceiptIntent": {
        "open_app_when_run": True,
        "parameter_count": 0,
        "is_discoverable": False,
        "supported_modes": 2,  # Same foreground(.immediate) metadata as HandOffDraftIntent.
    },
    # 下面四个值是 2026-08-12 从编译产物 --dump 核对过的**真值**，不是预期值。
    "LogWalletTransactionIntent": {
        # 整值钉死而不只是查 bit-1：4 = 仅 ProvidesDialog。钱包自动化在后台无场景模式跑，
        # OpensIntent(1) 和 ShowsSnippetIntent(32) 位一个都不该长出来 ——
        # 产品选择只返回对话，outputFlags == 4 契约钉死；确认框限制见 DraftEditSession.ConfirmStyle，不能推及返回卡片。
        "output_flags": 4,
        "opens_intent": False,       # 冗余但便宜：整值断言若哪天放宽，这条还兜着最要命的那一位
        "open_app_when_run": False,  # 后台静默是钱包自动化能跑的前提，true = 每刷一次卡弹一次 App
        # amount/merchant/card/date/currency —— 用户在自动化编辑器里手动映射的就是这五个，
        # 动一个都会让已配好的自动化变「需要修复」。v7 E6 新增第六个可选参数 Location（CLPlacemark?），原五个一字未动。
        "parameter_count": 6,
    },
    # 2026-08-18 轮 R-F 新增，四个值是从编译产物 --dump 核对过的**真值**。
    "LogSentenceIntent": {
        # 整值 4 = 仅 ProvidesDialog。⛔ 32(ShowsSnippetIntent) 位不该长出来：
        # 产品选择只返回对话；确认框限制见 DraftEditSession.ConfirmStyle，不能推及返回卡片。
        # ⚠️ `requestConfirmation` **不进 outputFlags** —— 它是 perform 里的一次调用，
        #    不是返回类型上的协议。这一条写下来免得下一轮看到 4 以为确认被删了。
        "output_flags": 4,
        "opens_intent": False,
        # 记完就该回到用户手上；true = 每记一笔都把 App 顶到脸上。
        "open_app_when_run": False,
        # sentence —— 用户会把这个动作拖进自己的快捷指令并接上别的输出，
        # 改签名会让他配好的那条当场变「需要修复」。
        "parameter_count": 1,
    },
    # 2026-08-18 轮 R-G 新增，三个值是从编译产物 --dump 核对过的**真值**。
    "ToggleModuleIntent": {
        # 整值 4 = 仅 ProvidesDialog。⛔ 32(ShowsSnippetIntent) 位不该长出来（本动作产品选择只返回对话）。
        "output_flags": 4,
        "opens_intent": False,
        # 翻一个可见性开关不该把 App 顶到用户脸上。
        "open_app_when_run": False,
        # module + state —— 两个 AppEnum 参数。⚠️ 用户会把这个动作拖进自己的快捷指令
        # （「工作 Focus 打开时开某个模块」），改签名会让那条当场变「需要修复」。
        # ⭐ `ModuleAppValue` 刻意列出**全部 L1 模块**而不是只列已就绪的，
        #   正是为了让 R-H/R-I 把模块做完时**这份签名一个字都不用动**。
        "parameter_count": 2,
    },
}

OPENS_INTENT_BIT = 1


def load_metadata(path: Path) -> dict:
    """extract.actionsdata 既可能是 JSON 也可能是 plist，两种都试。"""
    raw = path.read_bytes()
    try:
        return json.loads(raw)
    except (json.JSONDecodeError, UnicodeDecodeError):
        pass
    try:
        return plistlib.loads(raw)
    except Exception as exc:  # noqa: BLE001
        raise SystemExit(f"✗ 解不开元数据文件（既不是 JSON 也不是 plist）：{path}\n  {exc}")


def newest_source_mtime() -> float:
    """仓库里最新一个 .swift 的 mtime。判「自动选中的产物是不是陈的」用。"""
    repo = Path(__file__).resolve().parent.parent
    newest = 0.0
    for d in ("finance", "PayLogWidget"):
        base = repo / d
        if not base.is_dir():
            continue
        for f in base.rglob("*.swift"):
            try:
                newest = max(newest, f.stat().st_mtime)
            except OSError:
                pass
    return newest


def find_default_app() -> Path | None:
    """DerivedData 里最新的 `.app`。

    ⚠️ **别把 glob 写死成 `finance.app`**（2026-08-17 轮 22 实证的一次假绿）：
    `PRODUCT_NAME` 一改（工作区里现在是 `smart tally`），产物就叫 `smart tally.app`，
    而 `finance.app` 那份 **Aug 15 的陈旧产物还躺在同一个目录里** ——
    于是这个「集成必跑」的闸门会**对着一个三个 commit 之前的二进制打勾**并印「✓ 契约全部满足」。
    ⭐ 这是本仓「失败长得像全绿」那一族的又一个实例，判据是**产物比源码新**（见下面的陈旧闸）。
    """
    root = Path.home() / "Library/Developer/Xcode/DerivedData"
    if not root.is_dir():
        return None
    candidates = [
        p for p in root.glob("finance-*/Build/Products/*/*.app")
        if (p / METADATA_REL).is_file()
    ]
    if not candidates:
        return None
    return max(candidates, key=lambda p: p.stat().st_mtime)


def resolve_metadata_path(arg: str | None) -> Path:
    if arg:
        p = Path(arg)
    else:
        app = find_default_app()
        if app is None:
            raise SystemExit(
                "✗ 没给路径，也没在 DerivedData 里找到带 AppIntents 元数据的 .app。\n"
                "  先 build，或者显式传 <产物>.app / extract.actionsdata 的路径。"
            )
        print(f"· 自动选中最新产物：{app}")
        # ⛔ 陈旧闸：产物比源码旧 = 这一次的「✓」什么都没证明。宁可红，别给假绿。
        src = newest_source_mtime()
        app_mtime = app.stat().st_mtime
        if src and app_mtime < src:
            raise SystemExit(
                f"✗ 自动选中的产物比源码旧，拒绝对着陈旧二进制打勾。\n"
                f"  产物 mtime：{_stamp(app_mtime)}\n"
                f"  最新源码  ：{_stamp(src)}\n"
                "  → 先重新 build，或显式传本次构建产物的路径。\n"
                "  （`PRODUCT_NAME` 改过之后尤其容易撞上：旧名字的产物还躺在同一个目录里。）"
            )
        p = app
    if p.is_dir():
        app_bundle = p
        p = p / METADATA_REL
    else:
        app_bundle = None
    if not p.is_file():
        raise SystemExit(f"✗ 找不到元数据文件：{p}{_debug_dylib_hint(app_bundle)}")
    return p


def _debug_dylib_hint(app):
    """产物里根本没有 `Metadata.appintents/` 时，指出这多半不是代码的错。

    ## 2026-09-07 版式重排收官轮实测（⚠️ 只写量到的，机理**没查清**，别把它读成结论）

    同一棵源码树、同一台 Mac、同一个 destination，`ExtractAppIntentsMetadata` 对
    `finance` 这个 target 的结果**不稳定**：

    | 构建 | derivedDataPath | 日志里那一行 | `Metadata.appintents/` |
    |---|---|---|---|
    | `build-for-testing`（冷，空 DD） | `wf-final` 02:54 | `warning: Metadata extraction skipped. No AppIntents.framework dependency found.` | **没有** |
    | `build-for-testing`（增量，同一个 DD） | `wf-final` 03:27 | `Writing Metadata.appintents` | 有，13 个 action 全过 |
    | `build ENABLE_DEBUG_DYLIB=NO`（冷，新 DD） | `wf-final-plain` | `Writing Metadata.appintents` | 有，13 个 action 全过 |
    | `build-for-testing`（冷，新 DD，复现用） | `wf-exp` 04:08 | 同第一行 | **没有** |

    ⇒ 可复现的事实只有一条：**冷的 `build-for-testing` 会静默跳过这份元数据，
    同一个 DD 上再构建一次就有了。** ⛔ 这不是「intent 掉了 / 改名了 / 没进 target」。

    ⚠️ **一个看着像答案、但被自己的证据否掉的猜想**，写在这儿免得下一个人再走一遍：
    Xcode 16 起的 debug dylib（`ENABLE_DEBUG_DYLIB`）把代码搬进 `<产物>.app/<名字>.debug.dylib`，
    可执行文件只剩个壳 —— `otool -L` 实测那个壳只有 2 条 `LC_LOAD_DYLIB`
    （`@rpath/smart tally.debug.dylib` 与 `libSystem.B.dylib`），`AppIntents.framework`
    与 `_AppIntents_SwiftUI.framework` 都在 `.debug.dylib` 那一侧，正好对得上那句 warning。
    **但它解释不了第二行**：增量那次产物里 `.debug.dylib` 一样在，元数据却写出来了。
    ⇒ 壳只是「必要条件的一半」，⛔ 别把它当病因写进任何结论。

    要跑这道门：对着 `build`（而不是 `build-for-testing`）的产物跑，或在同一个
    derivedDataPath 上把 `build-for-testing` 再跑一次。
    """
    if app is None or not app.is_dir():
        return ""
    if not sorted(app.glob("*.debug.dylib")):
        return ""
    return (
        "\n  ⚠️ 这个产物一个 `Metadata.appintents/` 都没有，而它带 debug dylib"
        "（多半是 `build-for-testing` 出来的）。"
        "\n     实测：**冷**的 `build-for-testing` 会静默跳过这份元数据"
        "（构建日志里那句 `Metadata extraction skipped. No AppIntents.framework dependency found.`），"
        "\n     同一个 derivedDataPath 上**再构建一次**就有了；`build` 的产物也一直有。"
        "\n     ⛔ 这不是「intent 掉了」。重跑一次构建，或改对着 `build` 的产物跑。"
    )


def actions_of(meta: dict) -> dict:
    """`actions` 在实测产物里是 identifier -> action 的字典。也兼容列表形态。"""
    actions = meta.get("actions")
    if isinstance(actions, dict):
        return actions
    if isinstance(actions, list):
        out = {}
        for a in actions:
            if isinstance(a, dict):
                key = a.get("identifier") or a.get("intentClassName") or ""
                # identifier 可能带 bundle 前缀，取最后一段。
                out[str(key).split(".")[-1]] = a
        return out
    raise SystemExit("✗ 元数据里没有可识别的 `actions` 段。")


def main() -> int:
    ap = argparse.ArgumentParser(description="AppIntents 元数据契约检查")
    ap.add_argument("path", nargs="?", help="finance.app 或 extract.actionsdata 的路径")
    ap.add_argument("--dump", action="store_true", help="把整份元数据打成 JSON 输出")
    ap.add_argument("--baseline", type=Path,
                    help="同SDK基线元数据：逐个旧action比较全部字段，只允许新增中性打开App动作")
    args = ap.parse_args()

    meta_path = resolve_metadata_path(args.path)
    meta = load_metadata(meta_path)
    actions = actions_of(meta)

    if args.dump:
        json.dump(meta, sys.stdout, indent=1, ensure_ascii=False, default=str)
        print()

    print(f"· 元数据：{meta_path}")
    print(f"· 共 {len(actions)} 个 action")

    failures: list[str] = []
    if args.baseline is not None:
        baseline = actions_of(load_metadata(args.baseline))
        for name, old_action in baseline.items():
            if actions.get(name) != old_action:
                failures.append(f"{name}：既有 action 的完整元数据与基线不一致（包括参数身份/标题/模式）")
        additions = set(actions) - set(baseline)
        if additions != {"OpenAppForReceiptIntent"}:
            failures.append(f"相对基线新增 action 为 {sorted(additions)}，应仅有 OpenAppForReceiptIntent")

    for name, rules in CONTRACT.items():
        action = actions.get(name)
        if action is None:
            failures.append(f"{name}：元数据里根本没有这个 action（改名了？没进 target？）")
            continue

        flags = action.get("outputFlags", 0) or 0
        opens = bool(flags & OPENS_INTENT_BIT)
        open_app = bool(action.get("openAppWhenRun", False))
        nparams = len(action.get("parameters") or [])
        print(f"  {name}: outputFlags={flags} (OpensIntent={opens}) "
              f"openAppWhenRun={open_app} parameters={nparams}")

        want_flags = rules.get("output_flags")
        if want_flags is not None and flags != want_flags:
            failures.append(
                f"{name}.outputFlags={flags}，应为整值 {want_flags}。"
                "\n      perform() 的返回类型长出/丢掉了协议（1=OpensIntent 4=ProvidesDialog "
                "32=ShowsSnippetIntent）。运行期 AppIntents 拿签名和实际返回值对账，对不上直接 fault。")

        want_opens = rules.get("opens_intent")
        if want_opens is not None and opens != want_opens:
            failures.append(
                f"{name}.outputFlags={flags} → OpensIntent={opens}，应为 {want_opens}。"
                "\n      签名里的 `& OpensIntent` 被删了？"
                "整条 App 交接会在运行期被框架丢弃（didForeground: NO）。")

        want_open_app = rules.get("open_app_when_run")
        if want_open_app is not None and open_app != want_open_app:
            failures.append(
                f"{name}.openAppWhenRun={open_app}，应为 {want_open_app}。"
                + ("\n      背景运行的承诺被改坏了（Tier 0「2 次点击、不开 App」）。"
                   if want_open_app is False else
                   "\n      它是把 App 拉到前台的那一半，false 就是交接又断一次。"))

        for metadata_key, contract_key in [("isDiscoverable", "is_discoverable"),
                                           ("supportedModes", "supported_modes")]:
            if contract_key in rules and action.get(metadata_key) != rules[contract_key]:
                failures.append(f"{name}.{metadata_key}={action.get(metadata_key)!r}，应为 {rules[contract_key]!r}")

        want_params = rules.get("parameter_count")
        if want_params is not None and nparams != want_params:
            failures.append(
                f"{name} 有 {nparams} 个参数，应为 {want_params}。"
                "\n      参数签名一动，用户手上那条 Apple 签名的快捷指令就变「需要修复」。")

    if failures:
        print("\n✗ 元数据契约被破坏：")
        for f in failures:
            print(f"    · {f}")
        return 1

    print("\n✓ 元数据契约全部满足")
    return 0


if __name__ == "__main__":
    sys.exit(main())
