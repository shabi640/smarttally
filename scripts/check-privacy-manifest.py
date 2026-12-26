#!/usr/bin/env python3
"""隐私清单机检 —— 两份 `PrivacyInfo.xcprivacy` × 两个产物 target（`finance` / `PayLogWidgetExtension`）实际编进去的源码，逐类目对拍。

为什么需要这个脚本（G1 §6.2 建议，2026-10-13 落地，台账组 B072）：
  两份清单（`finance/PrivacyInfo.xcprivacy`、`PayLogWidget/PrivacyInfo.xcprivacy`）今天是对的，
  但「对」依赖一个**会漂移的前提**：源码里没有新长出 required-reason API 的调用点。
  有人在 widget 共享的文件里写一句 `ProcessInfo.processInfo.systemUptime`，编译过、单测过、
  模拟器上什么都看不出来 —— 只有提审时 Apple 的扫描会退回（ITMS-91053），或者更糟：清单写着
  一套、二进制做着另一套。2026-10-11 的 `required-reason-source-scan.txt` 是一次性快照，没人重跑。
  这道机检把那次扫描变成每次都跑的门：只读源码与 plist，不构建、不起模拟器。
  耗时是**秒级**，⚠️ 不是原写的「毫秒级」。实测（M3 8 核 / macOS 27，各 3 趟取范围）：
  · 2026-10-13，树 2f05dfef + B072：主跑 ≈1.8 s、`--self-test` ≈23 s（python3 3.12）；
  · 2026-10-14，树 b4877444 + N-C5（多了字符串探测器一遍）：主跑 3.12 下 2.6–2.9 s、/usr/bin/python3 3.9 下 3.9–4.1 s；
    `--self-test` 3.12 下 32–64 s、3.9 下 66–73 s —— ⚠️ 这一天同时有别的单元在编译（load average 54–196），只当上界看。
  · 2026-11-11，v7 树 187bc3e8 + 本次修改（M3 8 核 / macOS 27.2，`/usr/bin/time -p` 各 3 趟，load average 4.9 → 13.3，
    主 App 508 个 .swift，`--self-test` 27 个变异）：主跑 3.12（anaconda 3.12.7）下 2.0–2.2 s、/usr/bin/python3 3.9.6 下 3.7–4.8 s；
    `--self-test` 3.12 下 48–59 s、3.9 下 74–99 s。

断言（自检见 `selftest()` 与 `--self-test`）：
  1. 清单本体：两份都在、`plistlib` 读得动；根键**恰好**四个；`NSPrivacyTracking == false`、
     `NSPrivacyTrackingDomains == []`；`NSPrivacyCollectedDataTypes` **恰好**等于 `EXPECTED_COLLECTED` 那张表
     （2026-11-11 v7 AI 接口批起：主 App 四项 OtherUserContent / PurchaseHistory / OtherFinancialInfo / DeviceID；
     同日晚 RULINGS F2-9 加两项 PreciseLocation / PaymentInfo；RULINGS H5-124 第 13、14 小点（所有者 2026-11-16 23:57 UTC 定）：再加 OtherUsageData、DeviceID 与 PurchaseHistory 改标「关联」，
     之后所有者又定：OtherUsageData 也改标「关联」（总控 2026-11-17 10:1x UTC 转达；RULINGS 编号待总控记；理由：用量记录按设备编号 / 订阅交易号存，服务器上能对上）；
     现状共七项：DeviceID、PurchaseHistory、OtherUsageData 三项 Linked = true，其余四项 Linked = false；七项 Tracking 全是 false、Purposes 全是 [AppFunctionality]；
     小组件空表。出处 `docs/v7/ai/PRIVACY-DRAFT.md` §3）。
     多一项 / 少一项 / 重复 / 任一属性不同 ⇒ 红。⚠️ 这张表一变，App Store Connect 的隐私标签必须先改 —— 红字里会说。
  2. 结构：类目只能是 5 个之一、理由码只能是 17 个之一，且每个码挂在**自己的**类目下；
     一份清单里同一类目只出现一次、理由不为空。本机 Xcode 的
     `DVTCorePlistStructDefs.xcplugindata` 在时，再拿它的枚举集合对一遍硬编码表 ——
     Apple 加了类目或理由码 ⇒ 红（先看新码是不是该用，再改表）。
  3. 每个 target：源码里**用到的类目** = 清单**申报的类目**，两个方向都要成立
     （多报 = 提交材料说了假话；漏报 = ITMS-91053）。
  4. UserDefaults 的两个理由码按用法推导、与申报**完全相等**：
     · `1C8F.1` ⇔ 有 `UserDefaults(suiteName: <App Group>)`（实参是 `appGroupID` /
       `WidgetSnapshotStore.appGroupID` / `"group.…"` 字面串，且 `appGroupID` 的值以 `group.` 打头）；
     · `CA92.1` ⇔ 有 `UserDefaults.standard`、`: UserDefaults = .standard`、`… ?? .standard`
       （跟在 `UserDefaults(suiteName:)` 后面）、不带 `store:` 的 `@AppStorage(…)`、或 `UserDefaults()`；
       另外 `UserDefaults(suiteName: "<字面量>")` 也算这一档：字面量里没有插值（不含 `\\(`）、且不以 `group.` 开头
       （App 自己容器里的偏好；App Group 的 id 一定以 `group.` 打头）；
     · 认不出是哪种的 suite（带插值的字面量、变量实参：`UserDefaults(suiteName: 别的东西)`）⇒ 红，交给人判
       （实参是变量的，要么改成字面量，要么扩判据；`appGroupID` 那两个名字除外）。
  5. 没有清单的 target（`TARGETS` 里写成 `(名字, False)` 的）源码里**任何**类目命中 ⇒ 红：
     要么删掉那次调用，要么给它建一份自己的清单（G1 §2.5）。v7 今天没有这样的 target（1.0 的通知扩展
     `PayLogNotificationContent` 已删）；逻辑保留给以后的扩展，`--self-test` 在内存副本里造一个假 target 验它。
  6. 清单注释里不许出现 `xxx.swift:行号` 锚（2026-10-11 F5：清单会随 .app 交给 Apple，
     行号锚漂过两次；一律写「文件 + 符号名」）。
  7. 清单文件本身归属对：留在自己 target 的同步目录里、没被属主排除、也没被「加入」到别的 target。
  8. 零扫描闸：任何一个 target 的源码集为 0 个文件 ⇒ 红（读不懂工程不许报绿）。

源码集（与编译器看到的一致；同步组「磁盘上有什么就编什么」）：
  · 主 App `finance`               = `finance/**/*.swift` − 属主排除项（今天只排除 Info.plist）
  · widget `PayLogWidgetExtension` = `PayLogWidget/**/*.swift` − 属主排除项 + `finance/` 侧
                                     exception set 点名「加入」的 .swift（与 `check-widget-membership.py`
                                     的 `Membership` 交叉核对，两个读者必须给出同一份清单）
  2026-11-11 在 v7 树 187bc3e8 上：主 App 508 个、widget 27 个（= `PayLogWidget/` 2 个 + 加入的 25 个）；
  与 `find finance -name '*.swift'` 508、`find PayLogWidget -name '*.swift'` 2、pbxproj 那份 exception set 里 25 个 .swift 对得上。
  pbxproj 解析复用 `check-widget-membership.py` 的 `parse_section / scalar / listval`；
  剥注释复用 `check-uitest-seeds.py` 的 `mask_swift`：探测器跑在「注释剥掉、字符串内容抹掉」的骨架上；
  ⭐ 唯一的例外是**只能以字符串出现的 API 名**（今天只有 `sysctlbyname("kern.boottime", …)` 的
  `kern.boottime`）—— 它们跑在「注释剥掉、字符串原样」的那一份上（`STRING_DETECTORS`；2026-10-14 N-C5：
  改前这一条写在骨架探测器里，字符串内容早被抹掉，结构上永远命中不了）。

已知的过估与盲区（宁可多报，不许漏报）：
  · `#if PAYLOG_WIDGET_EXT` / `#if DEBUG` 分支两边都算（DesignSystem / OpenQuickAddIntent 里那几段
    条件编译今天只影响 UserDefaults 一类，结论不变）；
  · 只认源码里的**直接**调用；经字符串动态查找（`NSClassFromString`、selector 串）的访问看不见；
  · `\\.creationDate` / `\\.modificationDate` 按文件时间戳算（今天全仓 0 处）：哪天模型上长出同名属性，
    这条会多红一次 —— 那时改名或扩判据，⛔ 别直接删这一条；
  · Apple 的清单把 `getattrlist` / `fgetattrlist` / `getattrlistat` 同时列在 File Timestamp 与 Disk Space 两个类目下
    （`getattrlistbulk` 只在前者）：本脚本把这一族一律记到 File Timestamp（今天全仓 0 处）。哪天真用上、
    而用途其实是取卷空间，这里会要你申报 File Timestamp —— 那时按用途改这一族的归类，⛔ 别为了变绿去多报一个类目；
  · `kern.boottime` 在字符串里出现就算（包括日志串、测试数据里的字面量）—— 宁可多报。

用法：
  python3 scripts/check-privacy-manifest.py              # 判据自检 + 全仓判定，红 ⇒ exit 1
  python3 scripts/check-privacy-manifest.py --census     # 另外打印每个 target 的文件数与逐类目命中
  python3 scripts/check-privacy-manifest.py --self-test  # 对真树做内存变异（注入调用 / 改清单），每个都必须红
  python3 scripts/check-privacy-manifest.py --root <树>  # 换一棵树（git archive 出来的隔离树）

兼容 /usr/bin/python3 3.9（不用 match、不用 `X | Y` 类型）。
"""

import copy
import importlib.util
import plistlib
import re
import subprocess
import sys
from pathlib import Path
from typing import Dict, List, Optional, Set, Tuple

HERE = Path(__file__).resolve().parent


def _load(alias: str, filename: str):
    spec = importlib.util.spec_from_file_location(alias, HERE / filename)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


_seeds = _load("uitest_seeds", "check-uitest-seeds.py")
_member = _load("widget_membership", "check-widget-membership.py")
mask_swift = _seeds.mask_swift
line_of = _seeds.line_of
match_close = _seeds.match_close

# ---------------------------------------------------------------------------
# Apple 的枚举（G1 §1.3；本机 Xcode 27.0 的 DVTCorePlistStructDefs 同为 5 类目 / 17 码）
# ---------------------------------------------------------------------------

UD = "NSPrivacyAccessedAPICategoryUserDefaults"
FT = "NSPrivacyAccessedAPICategoryFileTimestamp"
BT = "NSPrivacyAccessedAPICategorySystemBootTime"
DS = "NSPrivacyAccessedAPICategoryDiskSpace"
AK = "NSPrivacyAccessedAPICategoryActiveKeyboards"
CATEGORIES = [UD, FT, BT, DS, AK]
REASONS: Dict[str, str] = {
    "3EC4.1": AK, "54BD.1": AK,
    "7D9E.1": DS, "85F4.1": DS, "B728.1": DS, "E174.1": DS,
    "0A2A.1": FT, "3B52.1": FT, "C617.1": FT, "DDA9.1": FT,
    "35F9.1": BT, "3D61.1": BT, "8FFB.1": BT,
    "1C8F.1": UD, "AC6B.1": UD, "C56D.1": UD, "CA92.1": UD,
}
SCHEMA_LABEL = {"Active Keyboard": AK, "Disk Space": DS, "File Timestamp": FT,
                "System Boot Time": BT, "User Defaults": UD}
ROOT_KEYS = {"NSPrivacyTracking", "NSPrivacyTrackingDomains", "NSPrivacyCollectedDataTypes",
             "NSPrivacyAccessedAPITypes"}
GROUP_REASON = "1C8F.1"
STANDARD_REASON = "CA92.1"

# target 名 -> 是否必须带清单。
# v7 工程里只有这两个产物 target（2026-11-11 核 pbxproj：4 个 PBXNativeTarget，另两个是 financeTests / financeUITests）；
# 1.0 时代的通知扩展 `PayLogNotificationContent` 在 v7 已删。以后加了不带清单的扩展，写成 `(名字, False)`：
# 断言 5（没有清单的 target 源码里任何类目命中 ⇒ 红）照样管它。
TARGETS = [("finance", True), ("PayLogWidgetExtension", True)]
MANIFEST_NAME = "PrivacyInfo.xcprivacy"

# ---------------------------------------------------------------------------
# ⭐ 断言 1 的期望：每份清单的 NSPrivacyCollectedDataTypes 必须**恰好**是这张表
#
# 出处：`docs/v7/ai/PRIVACY-DRAFT.md` §3（v7 AI 接口批 F1，2026-11-11；前四项为什么另见 `docs/v7/ai/F1-NOTES.md` ②-4、⑤；后两项见 `docs/v7/ai/N2-NOTES.md`）。
# 这七项只在用户同意「掌柜联网」后才发生（他那句话 + 查到的小票经转发服务交给云端模型；转发服务存 App Attest key id、订阅的原始交易号与限量用的使用数据）。
# RULINGS H5-124 第 13、14 小点（所有者 2026-11-16 23:57 UTC 定）：DeviceID（转发服务器长期存的 App Attest key id）与 PurchaseHistory（含订阅的原始交易号）标「关联」，用户来信时能据订单号对上；
# 另加 OtherUsageData（转发服务器记的每天请求数、token 数、花费、运行日志，不含对话内容、不记 IP），起初标不关联，之后改标「关联」；位置类不另加项（仍只有 PreciseLocation 那一项；RULINGS H5-127 第 26 小点）。
# OtherUsageData 改标「关联」：所有者定（总控 2026-11-17 10:1x UTC 转达；RULINGS 编号待总控记）；理由：用量记录按设备编号 / 订阅交易号存，日志里的设备号 / 订阅号哈希，服务器这一方能对上。现状三项 Linked = true（DeviceID、PurchaseHistory、OtherUsageData），其余四项 false。
# PreciseLocation / PaymentInfo 是 RULINGS F2-9（用户 2026-11-11 晚）：小票的地点名（`place`）、付款卡名（`card`）交给联网的掌柜，
# 位置报「精确」是用户在选择题里定的（地点名是一家店的名字，可以精确到那个地方）；经纬度本身仍不进任何接口。
# ⛔ 改这张表之前，先改 App Store Connect 的隐私标签（App Privacy），再改 `finance/PrivacyInfo.xcprivacy`，最后改这里 ——
#    三处必须一致；只改清单或只改这张表让机检变绿，等于提交材料说假话。
# 每项的值 = (Linked, Tracking, Purposes)。小组件不联网、不收集 ⇒ 空表。
# 新加一个带清单的 target，必须在这里给它一行（没有就红）。
# ---------------------------------------------------------------------------
PURPOSE_APP = "NSPrivacyCollectedDataTypePurposeAppFunctionality"
EXPECTED_COLLECTED: Dict[str, Dict[str, Tuple[bool, bool, List[str]]]] = {
    "finance": {
        "NSPrivacyCollectedDataTypeOtherUserContent":   (False, False, [PURPOSE_APP]),
        "NSPrivacyCollectedDataTypePurchaseHistory":    (True,  False, [PURPOSE_APP]),
        "NSPrivacyCollectedDataTypeOtherFinancialInfo": (False, False, [PURPOSE_APP]),
        "NSPrivacyCollectedDataTypeDeviceID":           (True,  False, [PURPOSE_APP]),
        "NSPrivacyCollectedDataTypePreciseLocation":    (False, False, [PURPOSE_APP]),
        "NSPrivacyCollectedDataTypePaymentInfo":        (False, False, [PURPOSE_APP]),
        "NSPrivacyCollectedDataTypeOtherUsageData":     (True,  False, [PURPOSE_APP]),
    },
    "PayLogWidgetExtension": {},
}
COLLECTED_KEYS = {"NSPrivacyCollectedDataType", "NSPrivacyCollectedDataTypeLinked",
                  "NSPrivacyCollectedDataTypeTracking", "NSPrivacyCollectedDataTypePurposes"}
ASC_HINT = "—— 先改 App Store Connect 的隐私标签与 docs/v7/ai/PRIVACY-DRAFT.md §3，再改清单与本脚本的 EXPECTED_COLLECTED，⛔ 别只改一处"

# ---------------------------------------------------------------------------
# 探测器（跑在「注释剥掉、字符串内容抹掉」的骨架上）
# ---------------------------------------------------------------------------

DETECTORS: Dict[str, List[str]] = {
    UD: [r"\bUserDefaults\b", r"@AppStorage\b", r"\bNSUserDefaults\b"],
    FT: [r"\b(?:creationDate|contentModificationDate|contentAccessDate|attributeModificationDate|addedToDirectoryDate)Key\b",
         r"\.(?:creationDate|modificationDate)\b",
         r"\b(?:fileModificationDate|fileCreationDate)\b",
         r"\bNSFile(?:Creation|Modification)Date\b",
         r"\battributesOfItem\b", r"\b(?:fgetattrlist|getattrlist(?:bulk|at)?)\b", r"\bfstatat\b",
         r"(?<![\w.])(?:f|l)?stat\s*\("],
    BT: [r"\bsystemUptime\b", r"\bmach_absolute_time\b", r"\bCACurrentMediaTime\b",
         r"\bclock_gettime\b", r"\bKERN_BOOTTIME\b"],
    DS: [r"\bvolume(?:Available|Total)Capacity\w*Key\b", r"\bsystemFreeSize\b", r"\bsystemSize\b",
         r"\bf?statv?fs\b", r"\battributesOfFileSystem\b", r"\bNSFileSystem(?:Free)?Size\b"],
    AK: [r"\bactiveInputModes\b", r"\bUITextInputMode\b"],
}
_DETECT = {cat: [re.compile(p) for p in pats] for cat, pats in DETECTORS.items()}

# 只能以**字符串**出现的 API 名：跑在「注释剥掉、字符串原样」的 `nc` 上（骨架里字符串内容已被抹掉，
# 写在上面那张表里结构上永远命中不了 —— 2026-10-14 N-C5 之前 `kern.boottime` 就是这么白写了一条）。
STRING_DETECTORS: Dict[str, List[str]] = {
    BT: [r"kern\.boottime"],
}
_DETECT_STR = {cat: [re.compile(p) for p in pats] for cat, pats in STRING_DETECTORS.items()}

STANDARD_PATTERNS = [
    re.compile(r"\bUserDefaults\s*\.\s*standard\b"),
    re.compile(r"\bUserDefaults\s*\??\s*=\s*\.standard\b"),
    re.compile(r"\bUserDefaults\s*\(\s*suiteName\s*:[^)]*\)\s*\?\?\s*\.standard\b"),
    re.compile(r"\bUserDefaults\s*\(\s*\)"),
    re.compile(r"\bNSUserDefaults\s*\.\s*standard\w*"),
]
SUITE_CALL = re.compile(r"\bUserDefaults\s*\(\s*suiteName\s*:")
APPSTORAGE = re.compile(r"@AppStorage\s*\(")
APP_GROUP_DECL = re.compile(r'\bstatic\s+let\s+appGroupID\s*(?::\s*String\s*)?=\s*"([^"]*)"')
LINE_ANCHOR = re.compile(r"[\w+\-]+\.swift:\d+")


_MASK_CACHE: Dict[str, Tuple[str, str]] = {}


class SourceFile:
    def __init__(self, rel: str, text: str) -> None:
        self.rel = rel
        self.text = text
        # 按正文缓存：`--self-test` 十几趟分析里只有被变异的那一个文件需要重新剥
        if text not in _MASK_CACHE:
            _MASK_CACHE[text] = mask_swift(text)
        self.nc, self.sk = _MASK_CACHE[text]


class Hit:
    def __init__(self, rel: str, line: int, what: str) -> None:
        self.rel = rel
        self.line = line
        self.what = what

    def __str__(self) -> str:
        return f"{self.rel}:{self.line} `{self.what}`"


def scan_categories(f: SourceFile) -> Dict[str, List[Hit]]:
    out: Dict[str, List[Hit]] = {}
    for cat, rxs in _DETECT.items():
        for rx in rxs:
            for m in rx.finditer(f.sk):
                out.setdefault(cat, []).append(Hit(f.rel, line_of(f.sk, m.start()), m.group(0).strip()))
    for cat, rxs in _DETECT_STR.items():
        for rx in rxs:
            for m in rx.finditer(f.nc):
                out.setdefault(cat, []).append(Hit(f.rel, line_of(f.nc, m.start()), m.group(0).strip()))
    return out


def classify_defaults(f: SourceFile, group_ids: Set[str]) -> Tuple[List[Hit], List[Hit], List[Hit]]:
    """→ (standard 用法, App Group 用法, 认不出的 suite)。"""
    std: List[Hit] = []
    grp: List[Hit] = []
    unknown: List[Hit] = []
    for rx in STANDARD_PATTERNS:
        for m in rx.finditer(f.sk):
            std.append(Hit(f.rel, line_of(f.sk, m.start()), re.sub(r"\s+", " ", m.group(0))))
    for m in APPSTORAGE.finditer(f.sk):
        open_at = m.end() - 1
        close = match_close(f.sk, open_at)
        args = f.sk[open_at:close + 1] if close > 0 else ""
        if not re.search(r"\bstore\s*:", args):
            std.append(Hit(f.rel, line_of(f.sk, m.start()), "@AppStorage（无 store:）"))
    for m in SUITE_CALL.finditer(f.sk):
        open_at = f.sk.find("(", m.start())
        close = match_close(f.sk, open_at)
        arg = f.nc[m.end():close].strip() if close > 0 else ""
        line = line_of(f.sk, m.start())
        lit = re.fullmatch(r'"([^"]*)"', arg)
        if arg in ("appGroupID", "WidgetSnapshotStore.appGroupID") and group_ids:
            grp.append(Hit(f.rel, line, f"UserDefaults(suiteName: {arg})"))
        elif lit and lit.group(1).startswith("group."):
            grp.append(Hit(f.rel, line, f"UserDefaults(suiteName: \"{lit.group(1)}\")"))
        elif lit and "\\(" not in lit.group(1):
            # 不带插值、不以 `group.` 开头的字面量 suite = App 自己容器里的偏好（CA92.1）。
            # 后面跟着 `?? .standard` 的那种 `STANDARD_PATTERNS` 已经记过一次，不重复记。
            if not re.match(r"\s*\?\?\s*\.standard\b", f.sk[close + 1:]):
                std.append(Hit(f.rel, line, f"UserDefaults(suiteName: \"{lit.group(1)}\")"))
        else:
            unknown.append(Hit(f.rel, line, f"UserDefaults(suiteName: {arg or '?'})"))
    return std, grp, unknown


# ---------------------------------------------------------------------------
# 树：源码集 + 清单（内存里一份，`--self-test` 在它的副本上做变异）
# ---------------------------------------------------------------------------


class Tree:
    def __init__(self) -> None:
        self.root: Optional[Path] = None
        self.targets: List[Tuple[str, bool]] = list(TARGETS)  # `--self-test` 会往副本里加假 target
        self.sources: Dict[str, Dict[str, str]] = {}      # target -> {rel: text}
        self.manifests: Dict[str, Optional[object]] = {}  # target -> plist 对象（None = 没有清单）
        self.manifest_text: Dict[str, str] = {}
        self.manifest_path: Dict[str, str] = {}
        self.target_dirs: Dict[str, List[str]] = {}
        self.membership_notes: List[str] = []
        self.problems: List[str] = []


def _target_sets(root: Path) -> Tuple[Dict[str, List[str]], Dict[str, List[str]], Dict[str, Set[str]], Dict[str, Set[str]]]:
    """pbxproj → (target -> 源码相对路径, target -> 属主目录, target -> 属主排除的相对名, target -> 加入的相对路径(含非 .swift))。"""
    pbx = root / "finance.xcodeproj" / "project.pbxproj"
    text = pbx.read_text(encoding="utf-8")
    targets = _member.parse_section(text, "PBXNativeTarget")
    groups = _member.parse_section(text, "PBXFileSystemSynchronizedRootGroup")
    excsets = _member.parse_section(text, "PBXFileSystemSynchronizedBuildFileExceptionSet")
    name_to_uuid = {_member.scalar(b, "name"): u for u, b in targets.items()}
    sources: Dict[str, List[str]] = {}
    owned_dirs: Dict[str, List[str]] = {}
    excluded: Dict[str, Set[str]] = {}
    added: Dict[str, Set[str]] = {}
    for tname, _required in TARGETS:
        if tname not in name_to_uuid:
            raise _member.Gate(f"pbxproj 里找不到 target `{tname}` —— 工程结构变了，先更新本脚本")
        tuuid = name_to_uuid[tname]
        tblock = targets[tuuid]
        owned = set()
        for ref in _member.listval(tblock, "fileSystemSynchronizedGroups"):
            m = re.match(r"([0-9A-Fa-f]{24})", ref)
            if m:
                owned.add(m.group(1))
        if not owned:
            raise _member.Gate(f"`{tname}` 没有 fileSystemSynchronizedGroups —— 先更新本脚本")
        files: List[str] = []
        owned_dirs[tname] = []
        excluded[tname] = set()
        added[tname] = set()
        for guid, gblock in groups.items():
            gpath = _member.scalar(gblock, "path") or ""
            names: List[str] = []
            for ref in _member.listval(gblock, "exceptions"):
                eid = re.match(r"([0-9A-Fa-f]{24})", ref)
                if not eid or eid.group(1) not in excsets:
                    continue
                eblock = excsets[eid.group(1)]
                if _member.target_uuid_of(eblock) != tuuid:
                    continue
                names += _member.listval(eblock, "membershipExceptions")
            if guid in owned:
                owned_dirs[tname].append(gpath)
                excluded[tname] |= {f"{gpath}/{n}" for n in names}
                for p in sorted((root / gpath).rglob("*.swift")):
                    rel = str(p.relative_to(root))
                    if rel[len(gpath) + 1:] not in names:
                        files.append(rel)
            else:
                for n in names:
                    added[tname].add(f"{gpath}/{n}")
                    if n.endswith(".swift"):
                        files.append(f"{gpath}/{n}")
        sources[tname] = sorted(set(files))
    return sources, owned_dirs, excluded, added


def load_tree(root: Path) -> Tree:
    tree = Tree()
    tree.root = root
    try:
        sets, owned_dirs, excluded, added = _target_sets(root)
    except (OSError, SystemExit) as e:  # Gate 是 SystemExit 的子类
        tree.problems.append(f"8 读不懂工程：{e}")
        return tree
    tree.target_dirs = owned_dirs
    for tname, required in TARGETS:
        texts: Dict[str, str] = {}
        for rel in sets[tname]:
            p = root / rel
            if p.is_file():
                texts[rel] = p.read_text(encoding="utf-8")
            else:
                tree.problems.append(f"8 `{tname}` 的源码集点名了 `{rel}`，磁盘上没有")
        tree.sources[tname] = texts
        dirs = owned_dirs[tname]
        manifest_rel = f"{dirs[0]}/{MANIFEST_NAME}" if dirs else MANIFEST_NAME
        tree.manifest_path[tname] = manifest_rel
        mp = root / manifest_rel
        if mp.is_file():
            raw = mp.read_bytes()
            tree.manifest_text[tname] = raw.decode("utf-8", errors="replace")
            try:
                tree.manifests[tname] = plistlib.loads(raw)
            except Exception as e:  # noqa: BLE001 — 任何解析错都是红
                tree.manifests[tname] = None
                tree.problems.append(f"1 `{manifest_rel}` plistlib 读不动：{e}")
            # 7 归属：没被属主排除、没被加进别的 target
            if manifest_rel in excluded[tname]:
                tree.problems.append(f"7 `{manifest_rel}` 被 `{tname}` 的属主 exception set 排除了 —— 清单不会进产物")
            for other, _r in tree.targets:
                if other != tname and manifest_rel in added[other]:
                    tree.problems.append(f"7 `{manifest_rel}` 被「加入」了 `{other}` —— 两份清单会撞在同一个产物里")
        else:
            tree.manifests[tname] = None
            if required:
                tree.problems.append(f"1 `{manifest_rel}` 不存在（`{tname}` 必须自带一份隐私清单）")
    # widget 源码集与 check-widget-membership 的 Membership 交叉核对
    try:
        old_root, old_pbx = _member.ROOT, _member.PBX
        _member.ROOT, _member.PBX = root, root / "finance.xcodeproj" / "project.pbxproj"
        try:
            m = _member.Membership()
            theirs = sorted(set(m.owned + m.shared))
        finally:
            _member.ROOT, _member.PBX = old_root, old_pbx
        ours = sorted(tree.sources.get("PayLogWidgetExtension", {}).keys())
        if theirs != ours:
            tree.problems.append(f"8 widget 源码集两个读者对不上：本脚本 {len(ours)} 个、Membership {len(theirs)} 个 "
                                 f"（多 {sorted(set(ours) - set(theirs))}，少 {sorted(set(theirs) - set(ours))}）")
    except SystemExit as e:
        tree.problems.append(f"8 check-widget-membership 的 Membership 读不懂工程：{e}")
    return tree


# ---------------------------------------------------------------------------
# Xcode 的 schema
# ---------------------------------------------------------------------------


def xcode_schema() -> Tuple[Optional[Set[str]], Optional[Dict[str, str]], str]:
    """→ (类目集合, 码 -> 类目, 出处说明)；找不到 schema 时前两项为 None。"""
    candidates = []
    try:
        dev = subprocess.run(["xcode-select", "-p"], capture_output=True, text=True, timeout=10).stdout.strip()
        if dev:
            candidates.append(Path(dev).parent / "PlugIns" / "DVTCorePlistStructDefs.dvtplugin" / "Contents"
                              / "Resources" / "DVTCorePlistStructDefs.xcplugindata")
    except (OSError, subprocess.SubprocessError):
        pass
    candidates.append(Path("/Applications/Xcode.app/Contents/PlugIns/DVTCorePlistStructDefs.dvtplugin/Contents/"
                           "Resources/DVTCorePlistStructDefs.xcplugindata"))
    for path in candidates:
        if not path.is_file():
            continue
        try:
            data = plistlib.loads(path.read_bytes())
        except Exception:  # noqa: BLE001
            continue
        blobs: List[str] = []

        def walk(o) -> None:
            if isinstance(o, str):
                if "app-privacy.privacy" in o:
                    blobs.append(o)
            elif isinstance(o, dict):
                for v in o.values():
                    walk(v)
            elif isinstance(o, list):
                for v in o:
                    walk(v)

        walk(data)
        for blob in blobs:
            cat_m = re.search(r'name="NSPrivacyAccessedAPITypeCategoryClass".*?<allowableValues>(.*?)</allowableValues>', blob, re.S)
            rea_m = re.search(r'name="NSPrivacyAccessedAPITypeReasonsClass".*?<allowableValues>(.*?)</allowableValues>', blob, re.S)
            if not cat_m or not rea_m:
                continue
            cats = set(re.findall(r'<value name="([^"]+)"', cat_m.group(1)))
            codes: Dict[str, str] = {}
            for code, label in re.findall(r'<value name="([^"]+)" localizedString="([^"]+)"', rea_m.group(1)):
                prefix = label.split(" - ", 1)[0].strip()
                codes[code] = SCHEMA_LABEL.get(prefix, f"?{prefix}")
            return cats, codes, str(path)
    return None, None, "本机找不到 DVTCorePlistStructDefs.xcplugindata（只用硬编码表）"


# ---------------------------------------------------------------------------
# 判定
# ---------------------------------------------------------------------------


def check_collected(tname: str, mrel: str, collected) -> List[str]:
    """断言 1 的收集数据那半：与 EXPECTED_COLLECTED[tname] 逐项、逐属性相等（顺序不论，重复算红）。"""
    out: List[str] = []
    if tname not in EXPECTED_COLLECTED:
        return [f"1 `{mrel}`：`{tname}` 在 EXPECTED_COLLECTED 里没有一行 —— 带清单的 target 必须写明期望（空表也要写）"]
    want = EXPECTED_COLLECTED[tname]
    if not isinstance(collected, list):
        return [f"1 `{mrel}` NSPrivacyCollectedDataTypes 不是数组：{collected!r}"]
    got: Dict[str, dict] = {}
    for i, e in enumerate(collected):
        if not isinstance(e, dict) or set(e.keys()) != COLLECTED_KEYS:
            keys = sorted(e.keys()) if isinstance(e, dict) else type(e).__name__
            out.append(f"1 `{mrel}` NSPrivacyCollectedDataTypes 第 {i} 项的键 {keys} 不是恰好 {sorted(COLLECTED_KEYS)}")
            continue
        dtype = e["NSPrivacyCollectedDataType"]
        if dtype in got:
            out.append(f"1 `{mrel}` NSPrivacyCollectedDataTypes 里 `{dtype}` 出现了两次")
        got[dtype] = e
    for dtype in sorted(set(got) - set(want)):
        out.append(f"1 `{mrel}` NSPrivacyCollectedDataTypes 多报了 `{dtype}`（期望表里没有它）{ASC_HINT}")
    for dtype in sorted(set(want) - set(got)):
        out.append(f"1 `{mrel}` NSPrivacyCollectedDataTypes 少报了 `{dtype}`{ASC_HINT}")
    for dtype in sorted(set(want) & set(got)):
        linked, tracking, purposes = want[dtype]
        e = got[dtype]
        if e["NSPrivacyCollectedDataTypeLinked"] is not linked:
            out.append(f"1 `{mrel}` `{dtype}` 的 Linked = {e['NSPrivacyCollectedDataTypeLinked']!r}（期望 {linked!r}）{ASC_HINT}")
        if e["NSPrivacyCollectedDataTypeTracking"] is not tracking:
            out.append(f"1 `{mrel}` `{dtype}` 的 Tracking = {e['NSPrivacyCollectedDataTypeTracking']!r}（期望 {tracking!r}）{ASC_HINT}")
        if e["NSPrivacyCollectedDataTypePurposes"] != purposes:
            out.append(f"1 `{mrel}` `{dtype}` 的 Purposes = {e['NSPrivacyCollectedDataTypePurposes']!r}（期望 {purposes!r}）{ASC_HINT}")
    return out


def analyze(tree: Tree, schema: Tuple[Optional[Set[str]], Optional[Dict[str, str]], str]) -> Tuple[List[str], dict]:
    problems = list(tree.problems)
    census = {"targets": {}, "schema": schema[2]}

    # 2' 硬编码表 vs Xcode schema
    s_cats, s_codes, _src = schema
    if s_cats is not None and s_codes is not None:
        if set(s_cats) != set(CATEGORIES):
            problems.append(f"2 Xcode schema 的类目 {sorted(s_cats)} ≠ 本脚本的 {sorted(CATEGORIES)} —— Apple 改了枚举，先改表")
        if s_codes != REASONS:
            extra = sorted(set(s_codes) - set(REASONS))
            gone = sorted(set(REASONS) - set(s_codes))
            moved = sorted(c for c in set(s_codes) & set(REASONS) if s_codes[c] != REASONS[c])
            problems.append(f"2 Xcode schema 的理由码与本脚本的表不同：新增 {extra}、消失 {gone}、换类目 {moved} —— 先改表")

    sources = {tname: [SourceFile(rel, text) for rel, text in sorted(tree.sources.get(tname, {}).items())]
               for tname, _req in tree.targets}
    group_ids: Set[str] = set()
    seen_decl: Set[str] = set()
    for tname, _req in tree.targets:
        for f in sources[tname]:
            if f.rel in seen_decl:
                continue
            seen_decl.add(f.rel)
            for m in APP_GROUP_DECL.finditer(f.nc):
                if m.group(1).startswith("group."):
                    group_ids.add(m.group(1))
                else:
                    problems.append(f"4 {f.rel}:{line_of(f.nc, m.start())}：`appGroupID` 的值 `{m.group(1)}` 不是 `group.` 打头的 App Group")

    for tname, required in tree.targets:
        files = sources[tname]
        tc = {"files": len(files), "hits": {}, "standard": [], "group": [], "unknown": []}
        census["targets"][tname] = tc
        if not files and not tree.problems:
            problems.append(f"8 `{tname}` 的源码集是 0 个 .swift —— 读不懂工程不许报绿")
        found: Dict[str, List[Hit]] = {}
        std: List[Hit] = []
        grp: List[Hit] = []
        unk: List[Hit] = []
        for f in files:
            for cat, hits in scan_categories(f).items():
                found.setdefault(cat, []).extend(hits)
            s, g, u = classify_defaults(f, group_ids)
            std += s
            grp += g
            unk += u
        tc["hits"] = found
        tc["standard"], tc["group"], tc["unknown"] = std, grp, unk
        for h in unk:
            problems.append(f"4 `{tname}` {h}：认不出这个 suite 是不是 App Group —— 先判它该挂 1C8F.1 还是 CA92.1，再扩判据")

        manifest = tree.manifests.get(tname)
        mrel = tree.manifest_path.get(tname, "?")
        if manifest is None:
            if found and not required:
                for cat, hits in sorted(found.items()):
                    problems.append(f"5 `{tname}` 没有隐私清单，源码却用到 {cat}：{hits[0]}"
                                    f"{f' 等 {len(hits)} 处' if len(hits) > 1 else ''} —— 删掉调用或给它建一份清单（G1 §2.5）")
            continue

        # 1 根键、两个「零」、收集的数据恰好等于 EXPECTED_COLLECTED
        if not isinstance(manifest, dict):
            problems.append(f"1 `{mrel}` 根不是字典")
            continue
        keys = set(manifest.keys())
        if keys != ROOT_KEYS:
            problems.append(f"1 `{mrel}` 根键 {sorted(keys)} ≠ 恰好四个 {sorted(ROOT_KEYS)}")
        if manifest.get("NSPrivacyTracking") is not False:
            problems.append(f"1 `{mrel}` NSPrivacyTracking = {manifest.get('NSPrivacyTracking')!r}（应为 false）"
                            " —— 改它就要同步改 App Store Connect 隐私答卷与 ATT 流程")
        if manifest.get("NSPrivacyTrackingDomains") != []:
            problems.append(f"1 `{mrel}` NSPrivacyTrackingDomains = {manifest.get('NSPrivacyTrackingDomains')!r}（应为空表）")
        problems += check_collected(tname, mrel, manifest.get("NSPrivacyCollectedDataTypes"))

        # 2 结构
        declared: Dict[str, List[str]] = {}
        entries = manifest.get("NSPrivacyAccessedAPITypes")
        if not isinstance(entries, list):
            problems.append(f"2 `{mrel}` NSPrivacyAccessedAPITypes 不是数组")
            entries = []
        for i, e in enumerate(entries):
            if not isinstance(e, dict) or set(e.keys()) != {"NSPrivacyAccessedAPIType", "NSPrivacyAccessedAPITypeReasons"}:
                problems.append(f"2 `{mrel}` 第 {i} 项的键不是恰好 NSPrivacyAccessedAPIType + NSPrivacyAccessedAPITypeReasons")
                continue
            cat = e["NSPrivacyAccessedAPIType"]
            reasons = e["NSPrivacyAccessedAPITypeReasons"]
            if cat not in CATEGORIES:
                problems.append(f"2 `{mrel}` 类目 `{cat}` 不在 Apple 的 5 个之列")
                continue
            if cat in declared:
                problems.append(f"2 `{mrel}` 类目 `{cat}` 出现了两次")
            if not isinstance(reasons, list) or not reasons:
                problems.append(f"2 `{mrel}` `{cat}` 的理由为空")
                reasons = []
            for code in reasons:
                if code not in REASONS:
                    problems.append(f"2 `{mrel}` 理由码 `{code}` 不在 Apple 的 17 个之列")
                elif REASONS[code] != cat:
                    problems.append(f"2 `{mrel}` 理由码 `{code}` 属于 {REASONS[code]}，却挂在 {cat} 下")
            declared.setdefault(cat, []).extend(reasons)

        # 3 类目对拍（两个方向）
        for cat in CATEGORIES:
            used = cat in found
            said = cat in declared
            if used and not said:
                h = found[cat]
                problems.append(f"3 `{tname}` 源码用到 {cat} 却没申报：{h[0]}{f' 等 {len(h)} 处' if len(h) > 1 else ''}"
                                " —— 提审会被 ITMS-91053 退回")
            if said and not used:
                problems.append(f"3 `{mrel}` 申报了 {cat}，`{tname}` 的源码里一处都没有 —— 提交材料不许说假话")

        # 4 UserDefaults 理由码按用法推导
        if UD in found or UD in declared:
            want: Set[str] = set()
            if grp:
                want.add(GROUP_REASON)
            if std:
                want.add(STANDARD_REASON)
            have = set(declared.get(UD, []))
            for code in sorted(want - have):
                ev = (grp if code == GROUP_REASON else std)[0]
                problems.append(f"4 `{mrel}` 缺 UserDefaults 理由 {code}：`{tname}` 里有 {ev}")
            for code in sorted(have - want):
                why = {GROUP_REASON: "没有任何 `UserDefaults(suiteName: <App Group>)`",
                       STANDARD_REASON: "没有任何 `.standard` / 不带 store: 的 `@AppStorage` / `UserDefaults()`"}
                problems.append(f"4 `{mrel}` 申报了 UserDefaults 理由 {code}，但 `{tname}` {why.get(code, '的源码推不出这个理由')}")

        # 6 清单注释里的行号锚
        text = tree.manifest_text.get(tname, "")
        for m in LINE_ANCHOR.finditer(text):
            problems.append(f"6 `{mrel}`:{line_of(text, m.start())} 有行号锚 `{m.group(0)}` —— 清单会随产物交给 Apple，"
                            "一律写「文件 + 符号名」（F5）")
    return problems, census


# ---------------------------------------------------------------------------
# 自检
# ---------------------------------------------------------------------------


def selftest() -> List[str]:
    """探测器与分类器的正负对照（不碰真树，每次运行都跑）。"""
    bad: List[str] = []
    cases = [
        ("let d = UserDefaults.standard", {UD}),
        ("@AppStorage(\"k\") var x = 1", {UD}),
        ("// UserDefaults.standard 只在注释里", set()),
        ("/* @AppStorage(\"k\") */ let y = 1", set()),
        ("let s = \"UserDefaults is a word in a string\"", set()),
        ("let a = try FileManager.default.attributesOfItem(atPath: p)", {FT}),
        ("let k: URLResourceKey = .contentModificationDateKey", {FT}),
        ("let v = values.creationDate", {FT}),
        ("var st = stat(); lstat(path, &st)", {FT}),
        ("let createdAt = transaction.createdAt  // 非文件时间戳", set()),
        ("let up = ProcessInfo.processInfo.systemUptime", {BT}),
        ("let t = CACurrentMediaTime()", {BT}),
        ("let c = ContinuousClock.now  // Apple 的 SystemBootTime 清单不含它", set()),
        ("let free = values.volumeAvailableCapacityForImportantUsageKey", {DS}),
        ("let fs = try FileManager.default.attributesOfFileSystem(forPath: p)", {DS}),
        ("let modes = UITextInputMode.activeInputModes", {AK}),
        ("let url = \"https://x.example/stat(1)\"", set()),
        ("self.status(code)", set()),
        # 2026-10-14 N-C5 补的五个 API 名（改前这几行全是 set()，见证据 checks-and-tests-r2/n-c5/）
        ("var tv = timeval(); var n = 16; sysctlbyname(\"kern.boottime\", &tv, &n, nil, 0)", {BT}),
        ("// sysctlbyname(\"kern.boottime\", …) 只在注释里", set()),
        ("_ = fstatfs(fd, bufPtr)", {DS}),
        ("_ = fstatvfs(fd, bufPtr)", {DS}),
        ("_ = fgetattrlist(fd, &al, &buf, size, 0)", {FT}),
        ("_ = getattrlistbulk(fd, &al, &buf, size, 0)", {FT}),
        ("_ = getattrlistat(fd, path, &al, &buf, size, 0)", {FT}),
        ("let s = \"fstatfs / getattrlistbulk are just words here\"", set()),
    ]
    for snippet, want in cases:
        got = set(scan_categories(SourceFile("t.swift", snippet)).keys())
        if got != want:
            bad.append(f"[探测器] {snippet!r}：期望 {sorted(want)}，实际 {sorted(got)}")
    groups = {"group.personal.finance"}
    cls = [
        ("let d = UserDefaults(suiteName: appGroupID)", (0, 1, 0)),
        ("let d = UserDefaults(suiteName: WidgetSnapshotStore.appGroupID) ?? .standard", (1, 1, 0)),
        ("init(defaults: UserDefaults = .standard) {}", (1, 0, 0)),
        ("@AppStorage(ApproxSymbol.storageKey, store: ApproxSymbol.suite) var on = true", (0, 0, 0)),
        ("@AppStorage(\"appLanguage\") private var appLanguage = \"en\"", (1, 0, 0)),
        ("let d = UserDefaults(suiteName: \"group.personal.finance\")", (0, 1, 0)),
        ("let d = UserDefaults(suiteName: \"test-\\(UUID())\")", (0, 0, 1)),
        ("let d = UserDefaults(suiteName: \"com.example.suite\")", (1, 0, 0)),
        ("let d = UserDefaults(suiteName: \"com.example.suite\") ?? .standard", (1, 0, 0)),
        ("let d = UserDefaults(suiteName: someSuiteName)", (0, 0, 1)),
        ("let d = UserDefaults()", (1, 0, 0)),
        ("func f(_ d: UserDefaults) {}", (0, 0, 0)),
    ]
    for snippet, want in cls:
        s, g, u = classify_defaults(SourceFile("t.swift", snippet), groups)
        got = (len(s), len(g), len(u))
        if got != want:
            bad.append(f"[分类] {snippet!r}：期望 (standard, group, unknown) = {want}，实际 {got}")
    if LINE_ANCHOR.search("见 `WidgetSnapshotStore.read()`（不写行号）"):
        bad.append("[行号锚] 符号名被误判成行号锚")
    if not LINE_ANCHOR.search("见 Services/WidgetSnapshotStore.swift:661"):
        bad.append("[行号锚] 漏了 file.swift:行号")
    return bad


def mutation_selftest(base: Tree, schema) -> Tuple[List[str], List[str]]:
    """`--self-test`：在真树的内存副本上做变异，每个都必须红；注释那一例必须绿。"""
    lines: List[str] = []
    bad: List[str] = []
    probs, _ = analyze(base, schema)
    lines.append(f"{'OK ' if not probs else 'BAD'} 真树本身：{len(probs)} 处问题（应为 0）")
    if probs:
        bad.append("真树本身就红，变异实验没有意义")

    def app_file(t: Tree) -> str:
        return sorted(t.sources["finance"])[0]

    def shared_file(t: Tree) -> str:
        shared = sorted(set(t.sources["finance"]) & set(t.sources["PayLogWidgetExtension"]))
        return shared[0]

    fake_t, fake_rel = "FakeNoManifestExtension", "FakeNoManifestExtension/FakeView.swift"

    def add_fake_target(code: str):
        """在副本里造一个**没有清单**的假 target（v7 今天没有这样的 target；断言 5 的逻辑要留着给以后的扩展用）。"""
        def f(t: Tree) -> None:
            t.targets.append((fake_t, False))
            t.sources[fake_t] = {fake_rel: "import SwiftUI\n\nstruct FakeView: View {\n    var body: some View { Text(\"x\") }\n}\n"
                                           + ("\n" + code + "\n" if code else "")}
            t.manifests[fake_t] = None
            t.manifest_path[fake_t] = f"FakeNoManifestExtension/{MANIFEST_NAME}"
        return f

    def collected(tname: str, fn):
        return edit_manifest(tname, lambda m: fn(m["NSPrivacyCollectedDataTypes"]))

    def set_attr(dtype: str, key: str, value):
        def fn(items) -> None:
            for e in items:
                if e["NSPrivacyCollectedDataType"] == dtype:
                    e[key] = value
        return fn

    def crash_item() -> dict:
        return {"NSPrivacyCollectedDataType": "NSPrivacyCollectedDataTypeCrashData", "NSPrivacyCollectedDataTypeLinked": False,
                "NSPrivacyCollectedDataTypeTracking": False, "NSPrivacyCollectedDataTypePurposes": [PURPOSE_APP]}

    def inject(target_files: List[str], code: str):
        def f(t: Tree) -> None:
            for tn in t.sources:
                for rel in target_files:
                    if rel in t.sources[tn]:
                        t.sources[tn][rel] = t.sources[tn][rel] + "\n" + code + "\n"
        return f

    def edit_manifest(tname: str, fn):
        def f(t: Tree) -> None:
            fn(t.manifests[tname])
        return f

    def drop_reason(code: str):
        def fn(m) -> None:
            for e in m["NSPrivacyAccessedAPITypes"]:
                if code in e["NSPrivacyAccessedAPITypeReasons"]:
                    e["NSPrivacyAccessedAPITypeReasons"].remove(code)
        return fn

    def add_reason(code: str):
        def fn(m) -> None:
            m["NSPrivacyAccessedAPITypes"][0]["NSPrivacyAccessedAPITypeReasons"].append(code)
        return fn

    def anchor(tname: str):
        def f(t: Tree) -> None:
            t.manifest_text[tname] += "\n<!-- 见 Services/WidgetSnapshotStore.swift:661 -->\n"
        return f

    mutations = [
        # v7 主 App 已申报 File Timestamp（DDA9.1）与 System Boot Time（35F9.1），往主 App 注入这两类不再会红 ——
        # 1.0 那例「主 App 注入 attributesOfItem」改成注入 widget 共享文件（widget 没申报 FT），另加主 App 注入 Active Keyboards，
        # 以及反方向「主 App 清单删掉 FT 那一项」（真树里 `AboutInfo.builtDate` 的 contentModificationDateKey 必须让它红）。
        ("widget 共享文件注入 attributesOfItem(atPath:)",
         lambda t: inject([shared_file(t)], "let _ = try? FileManager.default.attributesOfItem(atPath: \"/\")")(t),
         "3 `PayLogWidgetExtension` 源码用到 NSPrivacyAccessedAPICategoryFileTimestamp", True),
        ("主 App 文件注入 UITextInputMode.activeInputModes（Active Keyboards）",
         lambda t: inject([app_file(t)], "let _ = UITextInputMode.activeInputModes")(t),
         "3 `finance` 源码用到 NSPrivacyAccessedAPICategoryActiveKeyboards", True),
        ("主 App 清单删掉 File Timestamp 那一项",
         edit_manifest("finance", lambda m: m.__setitem__("NSPrivacyAccessedAPITypes",
                                                         [e for e in m["NSPrivacyAccessedAPITypes"] if e["NSPrivacyAccessedAPIType"] != FT])),
         "3 `finance` 源码用到 NSPrivacyAccessedAPICategoryFileTimestamp 却没申报", True),
        ("widget 共享文件注入 systemUptime", lambda t: inject([shared_file(t)], "let _ = ProcessInfo.processInfo.systemUptime")(t),
         "3 `PayLogWidgetExtension` 源码用到 NSPrivacyAccessedAPICategorySystemBootTime", True),
        ("widget 共享文件注入 sysctlbyname(\"kern.boottime\")（字符串探测器）",
         lambda t: inject([shared_file(t)], "var n = 0; _ = sysctlbyname(\"kern.boottime\", nil, &n, nil, 0)")(t),
         "3 `PayLogWidgetExtension` 源码用到 NSPrivacyAccessedAPICategorySystemBootTime", True),
        ("主 App 文件注入 fstatfs（Disk Space）", lambda t: inject([app_file(t)], "_ = fstatfs(0, nil)")(t),
         "3 `finance` 源码用到 NSPrivacyAccessedAPICategoryDiskSpace", True),
        ("假的无清单 target 注入 UserDefaults.standard", add_fake_target("let _ = UserDefaults.standard"),
         f"5 `{fake_t}` 没有隐私清单，源码却用到 NSPrivacyAccessedAPICategoryUserDefaults", True),
        ("假的无清单 target 注入 systemUptime", add_fake_target("let _ = ProcessInfo.processInfo.systemUptime"),
         f"5 `{fake_t}` 没有隐私清单，源码却用到 NSPrivacyAccessedAPICategorySystemBootTime", True),
        ("假的无清单 target 只在注释里提 UserDefaults（必须仍绿）", add_fake_target("// UserDefaults.standard 只是注释"),
         None, False),
        ("widget 清单删掉 1C8F.1", edit_manifest("PayLogWidgetExtension", drop_reason("1C8F.1")),
         "4 `PayLogWidget/PrivacyInfo.xcprivacy` 缺 UserDefaults 理由 1C8F.1", True),
        ("主 App 清单在 UserDefaults 下挂 C617.1", edit_manifest("finance", add_reason("C617.1")),
         "属于 NSPrivacyAccessedAPICategoryFileTimestamp，却挂在 NSPrivacyAccessedAPICategoryUserDefaults 下", True),
        ("主 App 清单 CollectedDataTypes 多一项（CrashData）", collected("finance", lambda c: c.append(crash_item())),
         "多报了 `NSPrivacyCollectedDataTypeCrashData`", True),
        ("主 App 清单 CollectedDataTypes 少一项（删 DeviceID）",
         collected("finance", lambda c: c.__setitem__(slice(None), [e for e in c if e["NSPrivacyCollectedDataType"] != "NSPrivacyCollectedDataTypeDeviceID"])),
         "少报了 `NSPrivacyCollectedDataTypeDeviceID`", True),
        ("主 App 清单 CollectedDataTypes 少一项（删 PreciseLocation）",
         collected("finance", lambda c: c.__setitem__(slice(None), [e for e in c if e["NSPrivacyCollectedDataType"] != "NSPrivacyCollectedDataTypePreciseLocation"])),
         "少报了 `NSPrivacyCollectedDataTypePreciseLocation`", True),
        ("主 App 清单 CollectedDataTypes 少一项（删 PaymentInfo）",
         collected("finance", lambda c: c.__setitem__(slice(None), [e for e in c if e["NSPrivacyCollectedDataType"] != "NSPrivacyCollectedDataTypePaymentInfo"])),
         "少报了 `NSPrivacyCollectedDataTypePaymentInfo`", True),
        ("主 App 清单 PreciseLocation 换成 CoarseLocation（位置报粗了）",
         collected("finance", set_attr("NSPrivacyCollectedDataTypePreciseLocation", "NSPrivacyCollectedDataType",
                                       "NSPrivacyCollectedDataTypeCoarseLocation")),
         "多报了 `NSPrivacyCollectedDataTypeCoarseLocation`", True),
        # RULINGS H5-124 第 13、14 小点（所有者 2026-11-16 23:57 UTC 定）的三处变更各钉一条，加上之后 OtherUsageData 也改标「关联」（总控 2026-11-17 10:1x UTC 转达；RULINGS 编号待总控记）：
        # 关联的三项（DeviceID、PurchaseHistory、OtherUsageData）改回不关联必须红；OtherUsageData 删掉必须红。
        ("主 App 清单 DeviceID 的 Linked 改回 false",
         collected("finance", set_attr("NSPrivacyCollectedDataTypeDeviceID", "NSPrivacyCollectedDataTypeLinked", False)),
         "`NSPrivacyCollectedDataTypeDeviceID` 的 Linked = False", True),
        ("主 App 清单 PurchaseHistory 的 Linked 改回 false",
         collected("finance", set_attr("NSPrivacyCollectedDataTypePurchaseHistory", "NSPrivacyCollectedDataTypeLinked", False)),
         "`NSPrivacyCollectedDataTypePurchaseHistory` 的 Linked = False", True),
        ("主 App 清单 CollectedDataTypes 少一项（删 OtherUsageData）",
         collected("finance", lambda c: c.__setitem__(slice(None), [e for e in c if e["NSPrivacyCollectedDataType"] != "NSPrivacyCollectedDataTypeOtherUsageData"])),
         "少报了 `NSPrivacyCollectedDataTypeOtherUsageData`", True),
        ("主 App 清单 OtherUsageData 的 Linked 改回 false",
         collected("finance", set_attr("NSPrivacyCollectedDataTypeOtherUsageData", "NSPrivacyCollectedDataTypeLinked", False)),
         "`NSPrivacyCollectedDataTypeOtherUsageData` 的 Linked = False", True),
        ("主 App 清单 PaymentInfo 的 Linked 改成 true",
         collected("finance", set_attr("NSPrivacyCollectedDataTypePaymentInfo", "NSPrivacyCollectedDataTypeLinked", True)),
         "`NSPrivacyCollectedDataTypePaymentInfo` 的 Linked = True", True),
        ("主 App 清单 CollectedDataTypes 同一项写两次",
         collected("finance", lambda c: c.append(copy.deepcopy(c[0]))), "出现了两次", True),
        ("主 App 清单 OtherUserContent 的 Linked 改成 true",
         collected("finance", set_attr("NSPrivacyCollectedDataTypeOtherUserContent", "NSPrivacyCollectedDataTypeLinked", True)),
         "`NSPrivacyCollectedDataTypeOtherUserContent` 的 Linked = True", True),
        ("主 App 清单 PurchaseHistory 的 Tracking 改成 true",
         collected("finance", set_attr("NSPrivacyCollectedDataTypePurchaseHistory", "NSPrivacyCollectedDataTypeTracking", True)),
         "`NSPrivacyCollectedDataTypePurchaseHistory` 的 Tracking = True", True),
        ("主 App 清单 OtherFinancialInfo 的 Purposes 换成 Analytics",
         collected("finance", set_attr("NSPrivacyCollectedDataTypeOtherFinancialInfo", "NSPrivacyCollectedDataTypePurposes",
                                       ["NSPrivacyCollectedDataTypePurposeAnalytics"])),
         "`NSPrivacyCollectedDataTypeOtherFinancialInfo` 的 Purposes", True),
        ("widget 清单 CollectedDataTypes 加一项（空表不再空）",
         collected("PayLogWidgetExtension", lambda c: c.append(crash_item())),
         "1 `PayLogWidget/PrivacyInfo.xcprivacy` NSPrivacyCollectedDataTypes 多报了 `NSPrivacyCollectedDataTypeCrashData`", True),
        ("widget 清单 Tracking=true", edit_manifest("PayLogWidgetExtension", lambda m: m.__setitem__("NSPrivacyTracking", True)),
         "NSPrivacyTracking = True", True),
        ("主 App 清单多报 DiskSpace", edit_manifest("finance", lambda m: m["NSPrivacyAccessedAPITypes"].append(
            {"NSPrivacyAccessedAPIType": DS, "NSPrivacyAccessedAPITypeReasons": ["E174.1"]})),
         "申报了 NSPrivacyAccessedAPICategoryDiskSpace", True),
        ("主 App 清单删掉 CA92.1", edit_manifest("finance", drop_reason("CA92.1")),
         "缺 UserDefaults 理由 CA92.1", True),
        ("主 App 清单根上多一个键", edit_manifest("finance", lambda m: m.__setitem__("NSPrivacyExtra", 1)),
         "根键", True),
        ("widget 清单注释写回行号锚", anchor("PayLogWidgetExtension"), "行号锚", True),
        ("主 App 加一个认不出的 suite（变量实参）", lambda t: inject([app_file(t)], "let _ = UserDefaults(suiteName: someSuiteName)")(t),
         "认不出这个 suite", True),
        ("主 App 加一个非 group. 的字面量 suite（归 CA92.1，必须仍绿）",
         lambda t: inject([app_file(t)], "let _ = UserDefaults(suiteName: \"com.example.other\")")(t),
         None, False),
    ]
    # schema 那一层：Apple 加了一个理由码 / 一个类目（硬编码表没跟）必须红；schema 找不到时只用硬编码表、照常绿。
    s_cats, s_codes, s_src = schema
    schema_cases = [
        ("Xcode schema 多一个理由码（硬编码表没跟）",
         (set(CATEGORIES), dict(REASONS, **{"NEW1.1": UD}), "变异 schema"), "新增 ['NEW1.1']", True),
        ("Xcode schema 多一个类目（硬编码表没跟）",
         (set(CATEGORIES) | {"NSPrivacyAccessedAPICategoryNew"}, dict(REASONS), "变异 schema"), "Apple 改了枚举", True),
        ("找不到 Xcode schema（只用硬编码表，必须仍绿）", (None, None, "无"), None, False),
    ]
    for name, sch, needle, must_red in schema_cases:
        probs, _ = analyze(copy.deepcopy(base), sch)
        hit = [p for p in probs if needle and needle in p]
        ok = bool(hit) if must_red else not probs
        lines.append(f"{'OK ' if ok else 'BAD'} {name} → {'红' if probs else '绿'}{'：' + hit[0] if hit else ''}")
        if not ok:
            bad.append(name)
    if s_cats is None:
        lines.append("（注：本机没找到 Xcode schema，真树那一行只对了硬编码表）")

    for name, apply, needle, must_red in mutations:
        t = copy.deepcopy(base)
        try:
            apply(t)
        except Exception as e:  # noqa: BLE001
            bad.append(f"{name}：变异本身失败 {e!r}")
            lines.append(f"BAD {name}：变异本身失败 {e!r}")
            continue
        probs, _ = analyze(t, schema)
        if must_red:
            hit = [p for p in probs if needle in p]
            ok = bool(hit)
            lines.append(f"{'OK ' if ok else 'BAD'} {name} → {'红' if probs else '绿'}"
                         f"{'：' + hit[0] if hit else '（没有出现期望的那条：' + repr(needle) + '）'}")
        else:
            ok = not probs
            lines.append(f"{'OK ' if ok else 'BAD'} {name} → {'绿' if not probs else '红：' + probs[0]}")
        if not ok:
            bad.append(name)
    return lines, bad


# ---------------------------------------------------------------------------
# 入口
# ---------------------------------------------------------------------------


def main() -> int:
    args = sys.argv[1:]
    root = HERE.parent
    if "--root" in args:
        root = Path(args[args.index("--root") + 1]).resolve()

    bad = selftest()
    if bad:
        print("✗ check-privacy-manifest 判据自检失败（结论不可信）：")
        for b in bad:
            print("  · " + b)
        return 1

    schema = xcode_schema()
    tree = load_tree(root)

    if "--self-test" in args:
        if tree.problems:
            print("✗ 真树读不动，变异实验做不了：")
            for p in tree.problems:
                print("  · " + p)
            return 1
        lines, mbad = mutation_selftest(tree, schema)
        print("── --self-test：真树的内存变异 ──")
        for l in lines:
            print("  " + l)
        if mbad:
            print(f"✗ {len(mbad)} 个变异没有按预期红/绿：{mbad}")
            return 1
        print(f"✓ {len(lines) - 1} 个变异全部按预期（{sum(1 for l in lines[1:] if '→ 红' in l)} 红 / "
              f"{sum(1 for l in lines[1:] if '→ 绿' in l)} 绿）")
        return 0

    problems, census = analyze(tree, schema)
    print(f"· 根：{root}")
    print(f"· schema：{census['schema']}")
    for tname, tc in census["targets"].items():
        cats = "，".join(f"{c.replace('NSPrivacyAccessedAPICategory', '')} {len(h)}" for c, h in sorted(tc["hits"].items())) or "无"
        print(f"· {tname}：{tc['files']} 个 .swift；类目命中 {cats}；"
              f"UserDefaults 用法 standard {len(tc['standard'])} / App Group {len(tc['group'])} / 认不出 {len(tc['unknown'])}")
    if "--census" in args:
        print("── census ──")
        for tname, tc in census["targets"].items():
            print(f"  [{tname}] {tc['files']} 个文件")
            for cat, hits in sorted(tc["hits"].items()):
                print(f"    {cat}: {len(hits)} 处（前 5 处）")
                for h in hits[:5]:
                    print(f"      {h}")
            for label in ("group", "standard", "unknown"):
                hs = tc[label]
                print(f"    {label}: {len(hs)} 处")
                for h in hs[:8]:
                    print(f"      {h}")
    if problems:
        print(f"✗ 隐私清单契约 {len(problems)} 处不满足：")
        for p in problems:
            print("  · " + p)
        return 1
    print("✓ 隐私清单契约全部满足（清单本体 / 枚举结构 / 类目对拍 / UserDefaults 两码 / 无清单 target 零命中 / 无行号锚 / 归属）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
