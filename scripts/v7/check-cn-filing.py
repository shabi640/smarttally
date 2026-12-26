#!/usr/bin/env python3
"""中国内地版发版前的备案号机检 —— 三个备案号填了没有，帮助里的备案记号还在不在。

为什么需要这个脚本：
  下一版要在中国内地 App Store 上架，掌柜联网走阿里云的通义千问。两条规定要求把备案信息摆出来：
  · 国家网信办 2024-04-02 公告：提供生成式 AI 服务的，要注明所用模型的名称及备案号
    ——App 里掌柜联网的同意说明、帮助里「掌柜的话会发到哪里」那一段，用 `CNMainlandFiling.modelClause` 把它接在模型名后面；
  · 工信部信管〔2023〕105 号第（八）条：App 要在显著位置标明 App 的备案编号，并链接备案系统的网址。
  这三个值（`modelFilingName` 模型备案名称 / `modelFilingNumber` 模型备案号 / `appFilingNumber` App 备案编号）在
  `finance/V7/Assistant/Cloud/KeeperRegion.swift` 的 `enum CNMainlandFiling` 里写成 `static let … = "…"`，备案没下来时都是空串。
  空串时 `modelClause` 回空串、关于页不显示备案行 —— App 照样能编、能跑、能通过所有测试，所以**没有任何东西会提醒你还没填**。
  这个脚本就是那一道提醒：发内地版之前跑一次，三个值有一个是空的就红。

怎么跑（在仓库根目录；全程不联网、不读任何密钥）：
  python3 -I scripts/v7/check-cn-filing.py
  python3 -I scripts/v7/check-cn-filing.py --region <KeeperRegion.swift 的路径> --help-json <AssistantHelpCN.json 的路径>   # 路径可覆盖（自测用）
  exit：0 全过；1 有不过的（每条原因一行，中文；三行里任何一行读不到也算红）；2 用法错。**最后一行**永远是一句话的总结。输出全部走 stdout。

核什么：
  ① `KeeperRegion.swift` 里 `modelFilingName` / `modelFilingNumber` / `appFilingNumber` 三个 `static let … = "…"` 都读得到、值去掉首尾空白后非空；
  ② `AssistantHelpCN.json` 里至少有一处 `{{CN_FILING}}`（App 读入时换成备案那一句；一处都没有 = 内地版的帮助里没有备案信息），
     除了 `{{CN_FILING}}` 没有别的 `{{…}}`（没人替换的记号会原样露给用户和模型）。

⛔ 不接进任何门：备案号没下来之前它必然是红的，接进门就是门永远红。它只在发内地版之前手动跑。
兼容 /usr/bin/python3 3.9（不用 match、不用 `X | Y` 类型）。
"""

import re
import sys
from pathlib import Path
from typing import Dict, List, Optional

ROOT = Path(__file__).resolve().parents[2]
REGION_SWIFT = ROOT / "finance/V7/Assistant/Cloud/KeeperRegion.swift"
HELP_CN_JSON = ROOT / "finance/V7/Assistant/Resources/AssistantHelpCN.json"

NAMES = ("modelFilingName", "modelFilingNumber", "appFilingNumber")
MARK = "{{CN_FILING}}"


def read_declared(swift_text: str) -> Dict[str, Optional[str]]:
    """→ {名: 值（去掉首尾空白）；读不到这一行 = None}。只认行首（可带修饰词）的 `static let 名[: String] = "…"`，注释里的不算。"""
    out = {}  # type: Dict[str, Optional[str]]
    for name in NAMES:
        pattern = re.compile(
            r'^[ \t]*(?:(?:public|internal|fileprivate|private|nonisolated)[ \t]+)*static[ \t]+let[ \t]+' + name +
            r'[ \t]*(?::[ \t]*String[ \t]*)?=[ \t]*"((?:[^"\\\n]|\\.)*)"', re.M)
        m = pattern.search(swift_text)
        out[name] = re.sub(r'\\(["\\])', r"\1", m.group(1)).strip() if m else None
    return out


def check_region(path: Path) -> List[str]:
    """① 三个备案值。→ 不过的原因（每条一行）。"""
    try:
        text = path.read_text(encoding="utf-8")
    except OSError as e:
        return ["读不了 %s：%s" % (path, e)]
    problems = []
    declared = read_declared(text)
    print("读 %s：" % path)
    for name in NAMES:
        value = declared[name]
        if value is None:
            print("  %-18s 没读到（要有一行 `static let %s = \"…\"`）" % (name, name))
            problems.append("%s 没读到" % name)
        elif value == "":
            print("  %-18s （空）" % name)
            problems.append("%s 是空的" % name)
        else:
            print("  %-18s = %s" % (name, value))
    return problems


def check_help_json(path: Path) -> List[str]:
    """② 帮助覆盖里的备案记号。→ 不过的原因。"""
    try:
        text = path.read_text(encoding="utf-8")
    except OSError as e:
        return ["读不了 %s：%s" % (path, e)]
    problems = []
    count = text.count(MARK)
    rest = text.replace(MARK, "")
    strays = sorted(set(re.findall(r"\{\{[^{}]*\}\}", rest)))
    print("读 %s：%s 共 %d 处" % (path, MARK, count))
    if count == 0:
        problems.append("%s 里一处 %s 都没有" % (path.name, MARK))
    if strays:
        problems.append("%s 里有别的记号：%s" % (path.name, " ".join(strays)))
    elif "{{" in rest or "}}" in rest:
        problems.append("%s 里有落单的 {{ 或 }}" % path.name)
    return problems


def main(argv: List[str]) -> int:
    region, help_json = REGION_SWIFT, HELP_CN_JSON
    args = list(argv)
    while args:
        flag = args.pop(0)
        if flag in ("--region", "--help-json") and args:
            value = Path(args.pop(0))
            if flag == "--region":
                region = value
            else:
                help_json = value
        else:
            print("用法：python3 -I scripts/v7/check-cn-filing.py [--region KeeperRegion.swift] [--help-json AssistantHelpCN.json]")
            return 2
    problems = check_region(region) + check_help_json(help_json)
    if problems:
        for p in problems:
            print("不过：" + p)
        print("红：内地版现在还不能发（%d 项不过：%s）" % (len(problems), "；".join(problems)))
        return 1
    print("全过：三个备案值都填了，帮助里的 %s 在、没有别的记号" % MARK)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
