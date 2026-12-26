#!/usr/bin/env python3
"""六语言译文体检 —— 唯一能挡住「法国人看到英文/中文」的一层。

为什么需要这个脚本：译文缺一条**不会**编译报错、**不会**测试变红、**不会**在
中英文两种语言下露出任何破绽 —— `L()` 查不到表就静默回退英文。于是「漏了 30 条」
和「一条没漏」在开发机上长得一模一样，只有法国用户能看见差别。这个脚本就是那双眼睛。

它自己从源码抽 key，**不读 keys.json**（那是生成流程的中间产物，抽错了它也跟着错），
口径与 `Localization.swift` 的 `L()` 完全一致：
  · key = 调用点第一个实参那句**中文字面量**，插值位（`\\(x)`）记成 `%@`；
  · Swift 转义按编译器口径解开（`\\n` 是换行、`\\"` 是引号）——
    ⚠️ 这一条是有血的教训：早先的抽取器把 `\\n` 原样留成「反斜杠 + n」，
    于是三条带换行的长文案在表里的 key 与运行时的 key 差一个字符，
    四种语言全部静默回退英文，且一切绿灯。
  · 注释里的示例（`Localization.swift` 的文档注释里就写着 `L("中文", "English", …)`）
    先被剥掉，不算调用点。
  · `L(zh: 运行时String, en: …)` 那 4 处消费点（文案住在 `DraftAudit` 等数据模型里）
    语法上抽不出 key，靠 `DYNAMIC_KEYS` 手写登记补进来，每条都跑「这个串还在那个
    文件里吗」的存在性探针 —— 见那张表上面的长注释。

查的是**生成产物** `finance/Localization+Translations.swift`（真正编进二进制的那张表），
不是 `translations/*.json`；两者不一致时先报「生成文件过期，重跑 gen-translations.py」。

断言（每条都对应一种「只有外国用户能看见」的坏法）：
  1. fr/de/es/pt 四种语言里，源码中每一个 key 都有译文        → 漏译 = 那句话变英文
  2. 译文的 %@ 个数与中文模板一致                            → 少一个 = 金额/商户当场消失
  3. 需要单复数的 key（英文侧不是字面量而是 xxxCountEN(n)）    → 缺 = 「1 transactions」
     四种语言都给了 {one, other}；不需要的不许给
     （复数函数插在英文句子里那几条自动判据看不见，走 `BARE_COUNT_PLURALS` 手写登记）
  4. 表里没有源码里已经不存在的 key                          → 垃圾，且掩盖改名漏译
  5. 译文里没有汉字、没有裸 %                                → 法国人看到中文 = 彻底的 bug
  6. 同一个调用点的中英两侧**插值表达式逐位相同**            → 不同 = 法/德/西/葡拿到的是
                                                              「译文模板 + 中文实参」
  7. 第 6 条在**数据模型**里的那一半：`DraftAudit` 的 `reasonZH:`/`reasonEN:`、
     `evidenceZH:`/`evidenceEN:` 两侧插值逐位相同（它们是 `AuditText`，同样是
     「模板 + 实参」，同样由中文侧回填 %@，只是不长在 `L()` 调用点上）。
     三元/局部变量那种形状静态比不了，计数打印出来，由单测在运行时兜。
  8. **反方向的三条**（1–7 全部按中文侧分组，于是这三种坏法结构上查不到）：
     ① 同一句中文写成了两条 key（删掉空白之后重合）→ 两份译文、四种语言各多判一次
        「这两句要不要一样」，而中文界面上它们长得一模一样；
     ② 同一个英文串挂着多条中文 key（**按英文侧反向分组**）→ 英文那一层把两个意思
        并成了一个词，四种译文是各自跟着中文 key 走的，于是它们会各自分叉。
        合法多义（「Done / OK」那类）走 `EN_POLYSEMY_WAIVERS`；
     ③ 同一条中文 key 挂着多个**英文串**（**②的数据、方向翻过来**）→ 中文那一层把两种说法
        并成了一个 key，而四语按中文 key 查表、一个 key 只有一份译文 ⇒ 那几个英文义项在
        四种语言里必然塌成同一个词，英文界面上分得清清楚楚，法/德/西/葡界面上其中一档被印错。
        ⚠️ ③ 的修法与 ② **相反**：② 改英文侧字面量就够，③ 必须**拆中文 key**。
        无害的走 `ZH_POLYSEMY_WAIVERS`；已裁定为真缺陷、这一轮还没修的走
        `ZH_POLYSEMY_OPEN`（⛔ 不是豁免 —— 每轮单独打印一行，让它自己叫）。
     三张裁定表登记的都是**成员名单**：往一条已登记的撞点底下再挂第三个名字，
     名单对不上，照样红。

     ⚠️⚠️ **②③ 的射程**（本轮实测的数，⛔ 别把「全绿」读成对全量的结论）：
     ①按中文 key 分组，1349 个调用点全在射程里；②比的是英文串本身，只看得见
     **英文侧是单个字面量**的 **1272** 处；③在②的数据上多吃一层「替身 en_key」
     （`surrogate_en_key`：三元取 other 支、`xxxCountEN(n)` 取符号名），射程 **1305** 处。
     剩下的 **44** 条是 `DYNAMIC_KEYS` 合成条目（两侧都是运行时 String，天生没有英文串，
     见下面那张表上面的长注释）。⚠️ 替身管得住「同一条 key 的两处用了**不同的** helper」，
     管不住「同名 helper 的两份实现各自漂移」—— 后半边由
     `financeTests/HiddenCountCopyParityTests` 钉，⛔ 别指望这道门。
  9. **称呼档位**（de = du / fr = vous / es = tú / pt = você，CLAUDE.md 钉死的四档）
     → 混档 = 同一门语言里一半跟用户称「你」、一半称「您」，而中英两侧都看不出来。
     ⚠️ 它只认**明确标记**（代词/物主/附着词、只可能是二人称单数的词形、葡语的
     「动词 + 连字符附着代词」），看不见葡语**裸祈使**（`liga`/`tenta` 与第三人称陈述式
     同形）—— 完整射程、真判据与例外表写在 `ADDRESS_REGISTER_MARKERS` 上面那段。
 10. **「周期账」的界面名不许译成「订阅」**（§7-39④ 落地的那一半，2026-10-13）
     → 判据只执行 `ModuleRegistry.subscriptionOverview` 碑上那条已拍板的命名规则：承载页叫
       「周期账」、年化那一段叫「固定支出年化」，再叫「订阅」就是同一个表面的第三个名字。
       射程 = 中文 key 含「周期账」或「固定支出」、且 key 自己不含「订阅」的全部译文串；
       命中 `abonn|subscri|suscrip|assinatura|\\bAbos?\\b`（不分大小写）即红。
     ⚠️ 看不见德语复合词尾的 `-abo`（`Streamingabo`）；⚠️ **不管选词** —— 笔账 / 周期账
     四语各用哪个名词是上架后母语校对的事，⛔ 别把哪个词写成硬性要求。射程、盲区、
     空转保护与自检写在 `RECURRING_SURFACE_TERMS` 上面那段。
     ⭐ 先红后绿（2026-10-13 本机实跑，每例一份 scripts / finance / PayLogWidget / translations 的隔离副本）：
       干净 exit **0**；生成表里 de「删除这个周期账？」译文尾巴加 ` (Abos)` → exit **1**，点名那条 key；
       正则换成永不命中 → 自检报 5 例「期望红，实得绿」（2026-10-13 审查复跑：第 5 例是「固定支出年化 → Subscriptions per year」）、exit **1**；术语表换成不存在的词 →
       空转保护与自检一起报、exit **1**；恢复 → exit **0**。

 11. **法语标点前的空格不许折行**（D4，2026-10-31）：fr 译文里 `:` `;` `!` `?` 前面紧挨着的空白必须是不折行空格
     （U+00A0；U+202F 窄不折行空格同样接受），⛔ 不许是普通空格（或任何会折行的空白）
     → 普通空格在窄列 / 大字号里会被排版器拿来折行，标点就单独落到下一行行首（NF-9 在系统 alert 里实见过 `?` 甩到行首）。
     S81 先把 38 处 `?` 换了（数据），本条把判据做成机检并扩到四个标点；落地时（`bb159652` 起改）实数：
     改前 fr 产物里普通空格 + `:` 106 处 / `;` 41 / `?` 1 / `!` 0（JSON 33 个文件），全部换成 U+00A0 之后 0 处。
     ⚠️ 射程只有 fr（法语排版规则）；只看「紧挨着标点的前一个字符」，不管标点后面、不管 «» 内侧
     （那两处今天用的是 U+202F，另一件事）。URL（`https://`）、时刻（`12:30`）、格式符（`%@:`）前面本来就没有空白，天然不进射程。
     自检 `selftest_fr_punct_spacing`（该红的必须红、该绿的必须绿）每轮无条件跑；fr 表一条都没扫到 = 红（空转保护）。

第 8 条今天在仓库上是**全绿**的（命中的每一组都已逐条裁定 —— ①② 全是豁免，
③ 是 9 组豁免 + 0 组已登记的真缺陷）；⚠️ 这句「全绿」只在上面那段**射程**之内成立。
（10 → 9 是 2026-09-03 版式重排：合一横幅整族退役，「周报好了」那条豁免的第二个撞点没了；
 7 → 6 是 2026-09-28 拆「显示」；6 → 5 是 2026-10-02 按用户决定拆单笔「退回来的」，聚合「退款」保留。）
⚠️⚠️ 上面这**两个数是被断言的**（`selftest_reverse_naming` 的 ⑧：拿正则从本 docstring
里读回来，和 `len(ZH_POLYSEMY_WAIVERS)` / `len(ZH_POLYSEMY_OPEN)` 逐位比）——
⛔ 改表就得改这句话，反过来也一样。⭐ 这条断言是被逼出来的：这句散文原来写的是
「10 组豁免 + **9** 组」，批九 `c4c9c75` 把 `ZH_POLYSEMY_OPEN["关闭"]` 结清删掉之后没跟，
而这两个数**每轮都由 `len()` 现算并印在 stdout 上**（「同一中文 key 挂多个英文串 18 组
（10 组已裁定无害、8 组已登记为真缺陷）」）—— 文件头与屏幕当场打架，却没有任何读者。
上一批 `09c5e70` 还刚刚手工维护过同一句的**前半个**数（9 组豁免 → 10 组豁免），
可见靠人跟是跟不住的。
⭐ 先红后绿（四棵，2026-08-25 本机实跑，`git archive HEAD` 出的干净树 + 四份脚本副本）：
  · **批九留下的那一份原样**（头注 9 / 表 8）→ 补这条断言**之前** exit **0**，
    自检 **12** 例，「全部通过」照打不误 —— 这就是它要挡的那件事；
  · 同一份头注数字改回 9（其余一字不动）→ 今天 exit **1**，报
    「文件头说 10 / 9，两张表的实数是 10 / 8」；
  · **改表不改头注**（再结清一条 `ZH_POLYSEMY_OPEN`）→ exit **1**，报 10 / 8 vs 10 / 7
    ⇒ 两个方向都拦得住，⛔ 不是只挡「删表项」那一侧；
  · **改措辞让正则落空**（把那句写成「一批豁免加一批…」）→ exit **1**，报「找不到了」
    ⇒ 这条断言自己不会静默失效。
  · 零假红：干净树 exit **0**，自检从 12 例变 **13** 例（新增的就是 ⑧），
    仓根跑与 cwd=`/` 跑输出**逐字节相同**。
一道从没见过红的门与一道坏掉的门长得一模一样，
所以判据自己每次都拿几份小样本走一遍（`selftest_reverse_naming`）：
该红的必须红、登记了豁免的必须绿、裁定陈旧或成员漂移必须报出来。

第 6 条是这一层唯一能看见**运行时**泄漏的断言，值得单说：`L()` 渲染 fr/de/es/pt 时，
`%@` 一律由**中文侧**捕获的实参回填（`LStr` 只留住中文那一边）。于是调用点只要为中文侧
现算一个中文片段、为英文侧现算另一个英文片段（`monthZH` vs `monthEN(…)`、
`reviewClauseZH(…)` vs `reviewClauseEN(…)`），法语句子里就会嵌着汉字 ——
而中英两条路径**逐字正常**，上面 1–5 条与所有单测全绿（它们只看静态译文串，
`LocalizationTests` 那个「全表扫描」是用空 args 渲染的，`%@` 从不回填）。
这一整类缺陷**只**出现在两侧表达式不同的地方，所以直接钉「必须逐位相同」。
真正无害的例外（英文侧的单复数/序数 helper 之类）走 `ARG_SYMMETRY_WAIVERS`，
一条一行理由，改不动就得先说服自己。

用法：
    python3 scripts/check-translations.py           # 体检，0 = 全绿
    python3 scripts/check-translations.py --missing es   # 把缺的 key 打成待译 JSON
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GENERATED = ROOT / "finance" / "Localization+Translations.swift"
TRANSLATIONS_DIR = ROOT / "translations"

# 扫描范围 = 会被用户看见的两个 target 的源码。测试目录**故意排除**：
# `LocalizationTests` 里有「这句话没有任何译文」这种**存心不给译文**的探针，
# 把它算成调用点，这个脚本会永远红着。
SOURCE_DIRS = ["finance", "PayLogWidget"]
LANGUAGES = ["fr", "de", "es", "pt"]
PLACEHOLDER = "%@"

# 汉字区间（含扩展 A 与兼容表意文字）。译文里出现任意一个都算错。
CJK = re.compile(r"[㐀-䶿一-鿿豈-﫿]")

IDENT = set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_")

ESCAPES = {"n": "\n", "t": "\t", "r": "\r", '"': '"', "'": "'", "\\": "\\", "0": "\0"}


class ParseError(Exception):
    """源码里出现了这个抽取器没见过的写法。**当错误报出去**，不静默跳过 ——
    静默跳过一个调用点 = 少查一条译文，正是这个脚本要防的事。"""


# MARK: - Swift 源码扫描


def strip_comments(src: str) -> str:
    """把注释替换成等长空白（保留换行），字符串字面量原样留着。

    等长替换是为了行号还能直接由偏移量数出来。Swift 的块注释可以嵌套，
    多行字符串 `\"\"\"…\"\"\"` 里的 `//` 不是注释 —— 两条都得照顾到。
    """
    out = list(src)
    i, n, depth = 0, len(src), 0
    while i < n:
        if depth:
            if src.startswith("/*", i):
                depth += 1
                out[i] = out[i + 1] = " "
                i += 2
            elif src.startswith("*/", i):
                depth -= 1
                out[i] = out[i + 1] = " "
                i += 2
            else:
                if src[i] != "\n":
                    out[i] = " "
                i += 1
            continue
        if src.startswith("//", i):
            j = src.find("\n", i)
            j = n if j < 0 else j
            out[i:j] = " " * (j - i)
            i = j
        elif src.startswith("/*", i):
            depth = 1
            out[i] = out[i + 1] = " "
            i += 2
        elif src[i] == '"':
            i = skip_string(src, i)
        else:
            i += 1
    return "".join(out)


def skip_string(src: str, i: int) -> int:
    """跳过 src[i] 处的字符串字面量（多行/单行都认），返回其后的位置。"""
    n = len(src)
    if src.startswith('"""', i):
        i += 3
        while i < n and not src.startswith('"""', i):
            i += 2 if src[i] == "\\" else 1
        return min(i + 3, n)
    i += 1
    while i < n and src[i] != '"':
        if src[i] == "\\" and i + 1 < n and src[i + 1] == "(":
            i = skip_balanced(src, i + 1)  # 插值里可能再嵌字符串
            continue
        i += 2 if src[i] == "\\" else 1
    return i + 1


def skip_balanced(src: str, i: int) -> int:
    """src[i] ∈ `([{`，返回配对闭合符之后的位置。括号可嵌套，字符串里的不算数。"""
    pairs = {"(": ")", "[": "]", "{": "}"}
    stack = [pairs[src[i]]]
    i += 1
    n = len(src)
    while i < n:
        c = src[i]
        if c == '"':
            i = skip_string(src, i)
        elif c in pairs:
            stack.append(pairs[c])
            i += 1
        elif c in ")]}":
            if stack[-1] != c:
                raise ParseError(f"括号不配对：期望 {stack[-1]}，遇到 {c}")
            stack.pop()
            i += 1
            if not stack:
                return i
        else:
            i += 1
    raise ParseError("括号没闭合")


def normalize_expr(expr: str) -> str:
    """插值表达式的比较口径：折叠空白。

    两侧同一个表达式常常因为换行/缩进长得不一样（长调用点会把实参折行），
    那是排版差异，不是语义差异 —— 折叠成单空格再比。
    """
    return " ".join(expr.split())


def parse_string_literal(src: str, i: int) -> tuple[str, list[str], int]:
    """读 src[i] 处的单行字面量。

    返回 (模板, 插值表达式原文列表, 结束位置)：插值位在模板里写成 `%@`，转义按 Swift
    编译器口径解开 —— 表里的 key 必须与运行时 `LStr.pattern` 逐字节相同，差一个换行
    就永远查不到。**插值表达式的原文**留着给第 6 条断言（中英两侧逐位比对）用。
    """
    if src[i] != '"':
        raise ParseError("这里不是字符串字面量")
    i += 1
    n = len(src)
    buf: list[str] = []
    interps: list[str] = []
    while i < n:
        c = src[i]
        if c == '"':
            return "".join(buf), interps, i + 1
        if c == "\\":
            nxt = src[i + 1] if i + 1 < n else ""
            if nxt == "(":
                start = i + 2                       # `\(` 之后
                i = skip_balanced(src, i + 1)
                buf.append(PLACEHOLDER)
                interps.append(normalize_expr(src[start:i - 1]))
                continue
            if nxt in ESCAPES:
                buf.append(ESCAPES[nxt])
                i += 2
                continue
            if nxt == "u" and src[i + 2:i + 3] == "{":
                j = src.index("}", i)
                buf.append(chr(int(src[i + 3:j], 16)))
                i = j + 1
                continue
            raise ParseError(f"没见过的转义：\\{nxt}")
        if c == "\n":
            raise ParseError("单行字面量里出现换行")
        buf.append(c)
        i += 1
    raise ParseError("字面量没闭合")


def split_args(src: str, i: int) -> list[str]:
    """src[i] == '('，按**顶层**逗号切实参，返回每个实参的原文。"""
    inner = src[i + 1:skip_balanced(src, i) - 1]
    args, buf = [], []
    j, n = 0, len(inner)
    while j < n:
        c = inner[j]
        if c == '"':
            k = skip_string(inner, j)
            buf.append(inner[j:k])
            j = k
        elif c in "([{":
            k = skip_balanced(inner, j)
            buf.append(inner[j:k])
            j = k
        elif c == ",":
            args.append("".join(buf).strip())
            buf = []
            j += 1
        else:
            buf.append(c)
            j += 1
    tail = "".join(buf).strip()
    if tail:
        args.append(tail)
    return args


_CALL_HEAD = re.compile(r"^(?:[A-Za-z_][A-Za-z0-9_]*\s*\.\s*)*([A-Za-z_][A-Za-z0-9_]*)\s*\(")


def _other_branch_of_ternary(en: str) -> str | None:
    """`<条件> ? "…" : "…"`（两支都是单个字面量）→ **other 支**的模板；不是这形状就 None。

    取 other 支而不是 then 支：单数那支是特例，复数那支才是这句话的模板
    （`n == 1 ? "1 item" : "\\(n) items"` → `%@ items`）。
    """
    i, n = 0, len(en)
    while i < n:
        c = en[i]
        try:
            if c == '"':
                i = skip_string(en, i)
                continue
            if c in "([{":
                i = skip_balanced(en, i)
                continue
        except ParseError:
            return None
        if c == "?":
            if en.startswith("??", i) or en.startswith("?.", i):
                i += 2
                continue
            break
        i += 1
    else:
        return None
    j = _skip_space(en, i + 1)
    try:
        if j >= n or en[j] != '"':
            return None
        _then, _, j = parse_string_literal(en, j)
        j = _skip_space(en, j)
        if j >= n or en[j] != ":":
            return None
        j = _skip_space(en, j + 1)
        if j >= n or en[j] != '"':
            return None
        other, _, j = parse_string_literal(en, j)
    except ParseError:
        return None
    return other if _skip_space(en, j) >= n else None


def surrogate_en_key(en: str) -> str | None:
    """英文侧不是**单个字面量**时，给第 8 条③算一个替身 en_key（⛔ 只给③）。

    ③ 的分组身份是**中文 key**，全部调用点都有；缺的只是「成员串」。两种形状给得出
    一个稳定的名字：
      · 三元、两支都是字面量 → other 支的模板（`PayLogWidget` 里那两处就是这形状）；
      · `Xxx.fooCountEN(n)` 这类调用 → 那个**符号名**，写成 `«fooCountEN»`。
    其余形状（拼接、更复杂的表达式）返回 None —— 宁可看不见，也别造一个会漂的名字。

    ⛔ 替身**只喂③、不喂②**：②比的是英文串本身（「同一个英文串挂着多条中文 key」），
       塞一个符号名进去是凭空造撞点。
    ⚠️ 它管得住「同一条中文 key 的两处用了**不同的** helper」，管不住「同名 helper 的
       两份实现各自漂移」—— 后半边由 `financeTests/HiddenCountCopyParityTests` 钉。
    """
    en = en.strip()
    if not en or en.startswith('"'):
        return None
    other = _other_branch_of_ternary(en)
    if other is not None:
        return other
    m = _CALL_HEAD.match(en)
    if m and en.endswith(")"):
        return f"«{m.group(1)}»"
    return None


def extract_file(path: Path, rel: str, sites: dict, dynamic: list, problems: list,
                 arg_sites: list) -> None:
    """抽一个文件里的所有 `L(…)` 调用点，写进 sites（key → 元信息）。

    `arg_sites` 另外收一份「这个调用点中英两侧各插了哪些表达式」，供第 6 条断言用。
    """
    raw = path.read_text(encoding="utf-8")
    src = strip_comments(raw)
    i = 0
    while True:
        i = src.find("L(", i)
        if i < 0:
            return
        # `L` 前面是标识符字符或点 = 那是别的函数（`URL(`、`self.L(`…）。
        if i > 0 and (src[i - 1] in IDENT or src[i - 1] == "."):
            i += 2
            continue
        # `func L(…)` 是**声明**，不是调用点（`Localization.swift` 里那两行）。
        if src[max(0, i - 8):i].rstrip().endswith("func"):
            i += 2
            continue
        line = src.count("\n", 0, i) + 1
        try:
            args = split_args(src, i + 1)
        except ParseError as e:
            problems.append(f"{rel}:{line} 解不开这个 L() 调用点：{e}")
            i += 2
            continue
        i += 2
        if not args:
            problems.append(f"{rel}:{line} L() 没有实参？")
            continue
        if not args[0].startswith('"'):
            # `L(zh: someRuntimeString, en: …)` —— 两侧都是运行时变量，静态抽不出 key。
            # 不是错：它们查表用的 key 来自数据模型里的中文串，见交接说明第 ③ 条。
            dynamic.append(f"{rel}:{line}  {args[0]}")
            continue
        try:
            pattern, zh_exprs, end = parse_string_literal(args[0], 0)
        except ParseError as e:
            problems.append(f"{rel}:{line} 第一个实参解不开：{e}")
            continue
        if args[0][end:].strip():
            # `L("a" + b, …)` 这类拼接：模板不完整，查表必然落空。
            problems.append(f"{rel}:{line} 第一个实参不是**单个**字面量：{args[0][:60]}")
            continue
        # 英文侧是不是字面量 —— 不是（`Self.itemCountEN(n)` / 三元表达式）就说明
        # 这句话的英文是按数量算出来的，那么四种译文语言也必须给单复数。
        # 复数函数**插在英文句子里**（"Update \(Self.otherEntryCountEN(n))"）时这条判据
        # 看不见它，只能靠 BARE_COUNT_PLURALS 那张手写表补上，见那里的理由。
        en = args[1] if len(args) > 1 else ""
        en_is_literal = False
        en_pattern = ""
        en_exprs: list[str] = []
        if en.startswith('"'):
            try:
                en_pattern, en_exprs, e_end = parse_string_literal(en, 0)
                en_is_literal = not en[e_end:].strip()
            except ParseError:
                en_is_literal = False
        site = sites.setdefault(pattern, {"placeholders": len(zh_exprs), "plural": False,
                                          "files": set(), "sites": 0, "where": f"{rel}:{line}"})
        site["sites"] += 1
        site["files"].add(rel)
        if not en_is_literal or pattern in BARE_COUNT_PLURALS:
            site["plural"] = True
        if en_is_literal:
            # `en_key` = 英文侧那句**模板**（插值位同样记成 %@），第 8 条断言②靠它反向分组；
            # `zh`/`en` 是两侧的插值**表达式**，第 6 条断言逐位比它们。别混。
            arg_sites.append({"file": rel, "line": line, "key": pattern, "en_key": en_pattern,
                              "zh": zh_exprs, "en": en_exprs, "literal": True})
        elif (alt := surrogate_en_key(en)) is not None:
            # 英文侧是三元 / `xxxCountEN(n)` —— 没有可比的插值（第 6 条不看它，`literal` 就是
            # 那道闸），但第 8 条③按**中文 key** 分组，缺的只是一个成员名字，替身能补上。
            # 2026-08-25 之前这些调用点在③里是**结构性隐身**的：`还有 %@ 类没列出来。`
            # 的两份英文副本、`%@ 笔` 的 items/entries 分叉，都从没被送去裁定过。
            arg_sites.append({"file": rel, "line": line, "key": pattern, "en_key": alt,
                              "zh": zh_exprs, "en": [], "literal": False})


def extract_sources(problems: list) -> tuple[dict, list, list]:
    sites: dict[str, dict] = {}
    dynamic: list[str] = []
    arg_sites: list[dict] = []
    for d in SOURCE_DIRS:
        for path in sorted((ROOT / d).rglob("*.swift")):
            if path == GENERATED:
                continue
            extract_file(path, str(path.relative_to(ROOT)), sites, dynamic, problems, arg_sites)
    register_dynamic_keys(sites, problems)
    return sites, dynamic, arg_sites


# MARK: - 动态调用点（`L(zh: 运行时String, en: 运行时String)`）的中文串

# 上面那个抽取器只认「第一个实参是中文字面量」的调用点。可全仓还有 4 处 `L(zh:en:)` 消费点
# （下面那行统计打印的是 6 处 —— 多出来的两处是 `L(zh:en:)` 自己的定义体，以及
#  `AuditText.localized` 里那句「模板 + 已渲染实参」的 `L(LStr(…), …)`）：
# 两侧都是**运行时 String**，中文串写在数据模型里（`DraftField.labelZH`、
# `ConfirmStyle.titleZH`、`DraftAudit.councilFamilyLabel`），语法上抽不出来 —— 抽不出来 =
# `gen-translations.py` 的 `known_keys` 里没有它 = 译者写了译文也会被它那句
# `if k in known_keys` 过滤掉 = 那句话在 fr/de/es/pt 下**永远**是英文。
# 而第 1–6 条断言一条都不会响（它们只体检抽到的 key），跟当年漏掉 30 条时一模一样。
#
# 于是这里手写一张登记表。登记之后：
#   · `gen-translations.py` 把这些 key 编进 `Localization+Translations.swift`（它复用
#     的就是本文件的抽取器，一个字都不用改）；
#   · 本脚本第 1 条断言开始要求四种语言都给译文，第 2/5 条照常查 %@ 与汉字残留。
#
# ⚠️ 手写表一定会烂，所以每条都跑一次**存在性探针**：这个中文串必须仍然逐字出现在
#    登记的那个文件里（比的是剥掉注释后的源码）。文案改一个字立刻红 —— 这正是当年
#    `keys.json`「两份 key 各自漂移、四种语言静默回退英文而全绿」那次事故的解药。
#
# ⛔ 别把它换成「自动抽取所有中文字面量」：本轮实测过一版语法抽取器，41/54 命中、
#    漏 13 处（三元里的字面量、`zh = "…"` 局部赋值、闭包里的元组、插值内部的 `??` 兜底），
#    而放宽判据立刻中毒 —— `DraftAudit` 里还躺着 26 个 OCR 匹配词表字面量
#    （總計 / 小計 / 找零 / 現金 / 服務費 / 税…）和一条只进诊断日志的整句。
#    那些是**数据**，翻译它们等于去翻用户小票上印的字。手写 + 探针才对得住这份纪律。
#
# key → (文件, 这个串在界面上是什么)
DYNAMIC_KEYS = {
    "分类来自 AI 建议，请确认。": ("finance/Services/DraftAudit.swift", "一句话记账分类无证据"),
    # ① FieldSuspicion.reasonZH —— 快捷指令确认框第一行「⚠️ …」、表单里金额格下面那行黄字、
    #    卡片档 snippet。用户唯一能读到的「为什么这一格可疑」。
    "这个金额在原文里找不到，可能是拼出来的": ("finance/Services/DraftAudit.swift", "金额疑点 A1"),
    "网页把便士印成了上标，金额是还原出来的，确认一下": ("finance/Services/DraftAudit.swift", "金额疑点：上标便士还原"),
    "没认出商户名": ("finance/Services/DraftAudit.swift", "商户疑点"),
    "AI 没能归类": ("finance/Services/DraftAudit.swift", "分类疑点"),
    "第一次记这家店": ("finance/Services/DraftAudit.swift", "分类疑点：新商户"),
    "¥ 按页面语言判为日元，也可能是人民币": ("finance/Services/DraftAudit.swift", "币种疑点：¥ 裁决（script/Apple 票）"),
    "¥ 按页面域名判为日元，也可能是人民币": ("finance/Services/DraftAudit.swift", "币种疑点：¥ 裁决（TLD 票）"),
    "¥ 按你的账本习惯判为日元，也可能是人民币": ("finance/Services/DraftAudit.swift", "币种疑点：¥ 裁决（history 票）"),
    "没认出货币符号，可能被读成了字母": ("finance/Services/DraftAudit.swift", "币种疑点：零符号"),
    "小票上印着日期，但没读出来": ("finance/Services/DraftAudit.swift", "日期疑点"),
    # ② DraftCandidate.evidenceZH —— 候选胶囊后面括号里那半句（表单、确认卡片、
    #    以及 .list 档选项标题「Changer le montant en 12,34 € (sur le reçu)」）。
    "财政 QR": ("finance/Services/DraftAudit.swift", "金额候选证据：QR 铁证"),
    "3 位小数币种": ("finance/Services/DraftAudit.swift", "金额候选证据：§7-31 的 ÷1000 读法"),
    "原文": ("finance/Services/DraftAudit.swift", "商户候选证据"),
    "你的规则": ("finance/Services/DraftAudit.swift", "分类候选证据"),
    "AI": ("finance/Services/DraftAudit.swift", "分类/币种候选证据（两侧同串，翻不翻都一样，但得占位）"),
    "AI 建议": ("finance/Services/DraftAudit.swift", "分类候选证据：规则对调后降级的 AI 原值"),
    "原文符号": ("finance/Services/DraftAudit.swift", "币种候选证据"),
    "页面域名": ("finance/Services/DraftAudit.swift", "币种候选证据（另有 councilFamilyLabel 同串，英文侧措辞不同）"),
    "符号字形": ("finance/Services/DraftAudit.swift", "币种候选证据（同上）"),
    "你的账本": ("finance/Services/DraftAudit.swift", "币种候选证据（同上）"),
    "¥ 符号歧义": ("finance/Services/DraftAudit.swift", "币种候选证据：¥ 的另一半"),
    # ⭐ 2026-09-03 版式重排（记一笔表单）补登记。它**一直**是这条动态路上的串
    # （`push(code, zh: "常用", en: "recent")`），只是从前有一个**静态**调用点
    # 恰好写着同一句中文 —— 记一笔那一区的段头 `Section(L("常用", "Frequent", …))` ——
    # 于是抽取器从那儿抽到了 key，四语译文顺带把这条动态串也喂饱了。
    # 简报 §2.4 把那个段头删掉之后，静态调用点没了，四语译文当场变成孤儿
    # （生成器警告「表里有源码里已经没有的 key」并把它**排除出生成表**）——
    # 那不是「多余的译文」，那是**币种候选在 `.list` 确认档下的证据小字四语回落成英文**。
    # ⚠️ 已存的四条译文对这条动态串本来就是对的（de „Häufig verwendet“ = 常用），
    #    塌掉的只是英文侧从「Frequent」换成了「recent」。⛔ 别拿「反正没人看」删掉它。
    "常用": ("finance/Services/DraftAudit.swift", "币种候选证据：账本里最近常用的币种"),
    "小票上": ("finance/Services/DraftAudit.swift", "日期候选证据"),
    "按页面语言": ("finance/Services/DraftAudit.swift", "币种候选证据：¥ 裁决把当前值顶到第一位时"),
    # councilFamilyLabel 的 zh。多个强票家族时它们由 `councilBasisText` 在**渲染时**
    # 逐个走 L() 再用「和」（也是一条 key，静态抽得到）连起来 —— 拼的是**译文**不是中文，
    # 所以这几条一进表，「域名和你的账本」整句在四种语言下都成立。
    "页面文字": ("finance/Services/DraftAudit.swift", "币种候选证据：script 家族"),
    "小数写法": ("finance/Services/DraftAudit.swift", "币种候选证据：decimal 家族"),
    # ③ ConfirmStyle.titleZH —— 设置页 → 记账方式 → 「确认框」Picker 的三个选项名。
    #    括号里那半句是**代价**不是修饰（见 DraftEditSession.swift 那段注释），
    #    漏译 = 法国用户在一个中文/英文混排的 Picker 里选一条会静默关掉纠错回路的选项。
    "可选列表（可当场改）": ("finance/DraftEditSession.swift", "确认框 Picker：.list"),
    "卡片（实验）": ("finance/DraftEditSession.swift", "确认框 Picker：.card"),
    "纯文字（只能确认）": ("finance/DraftEditSession.swift", "确认框 Picker：.text"),

    # ④ **带插值**的疑点/证据（2026-08-13 起才查得到表）。
    #    从前这 15 条躺在下面那张 DYNAMIC_PARKED 里：`reasonZH` / `evidenceZH` 是 String，
    #    `reasonZH: "原文里印的是 \\(iso)"` 在**构造点**就 String 化成「原文里印的是 CNY」，
    #    拿它去查模板 key「原文里印的是 %@」永远落空 —— 译文写了也是死代码。
    #    现在 `FieldSuspicion` / `DraftCandidate` 存的是 `AuditText`（模板 + 实参分开留），
    #    消费点走 `reason(_:)` / `evidence(_:)`，查表用的是**模板**。
    #
    #    ⚠️ 加新句子的纪律：插值位一律**语言无关**（币种代码 / 符号 / 金额 /
    #    小票上印的标签 / 分类名）。唯一是「文案」的那个插值位是议会依据，它走
    #    `AuditText.Arg.councilBasis`、渲染时才按语言拼 —— 别再往这里加
    #    「实参本身是中文片段」的句子，那正是「译文模板 + 中文实参」那个 P0 的形状。
    "原文里印的是 %@": ("finance/Services/DraftAudit.swift", "币种疑点：唯一符号与草稿不符"),
    "原文里的符号看着像 %@": ("finance/Services/DraftAudit.swift", "币种疑点：多符号且都不是草稿值"),
    "「%@」不是有效的币种代码": ("finance/Services/DraftAudit.swift", "币种疑点：代码非法"),
    "你以前把这家记成「%@」": ("finance/Services/DraftAudit.swift", "分类疑点：与规则不一致"),
    "已按你的规则归为「%@」，AI 建议的是「%@」":
        ("finance/Services/DraftAudit.swift", "分类疑点：规则优先对调后，AI 原值降级"),
    "$ 按%@判为 %@，也可能是美元":
        ("finance/Services/DraftAudit.swift", "币种疑点：$ 类内裁决（位 1 = 议会依据，按语言现拼）"),
    "原文符号是 %@，但%@都指向 %@——可能是符号认错了":
        ("finance/Services/DraftAudit.swift", "币种疑点：弹劾成立（位 2 = 议会依据）"),
    "页面域名是 .%@，但印着的符号是 %@——可能是符号认错了":
        ("finance/Services/DraftAudit.swift", "币种疑点：H4b 域名与唯一符号矛盾"),
    "原文符号读成了 %@，但它的字形更像 %@——留意是否认错了":
        ("finance/Services/DraftAudit.swift", "币种疑点：字形单票反对"),
    "你的账本里这家常记 %@，但原文印着的符号是 %@——留意是否记对":
        ("finance/Services/DraftAudit.swift", "币种疑点：账本单票反对"),
    "页面域名是 .%@，但没认出货币符号，币种是猜的——可能应该是 %@":
        ("finance/Services/DraftAudit.swift", "币种疑点：H4c 域名与兜底猜测矛盾"),
    "没认出货币符号，但%@都指向 %@，已按此填入":
        ("finance/Services/DraftAudit.swift", "币种疑点：零符号议会升级（位 1 = 议会依据）"),
    "小票上的财政 QR 码里是 %@": ("finance/Services/DraftAudit.swift", "金额疑点 A2：铁证专用措辞"),
    "%@ 用 3 位小数，「%@」可能是 %@":
        ("finance/Services/DraftAudit.swift",
         "金额疑点 §7-31：3 位小数币种（位 1 = 币种码、位 2 = 票面原串、位 3 = 另一种读法，全是数据）"),
    "小票上「%@」那行是 %@":
        ("finance/Services/DraftAudit.swift", "金额疑点 A2（位 1 = 小票上印的标签，纯数据）"),
    "原文是 %@%@，没有便士":
        ("finance/SmartLedgerImageIntent.swift", "金额候选证据：上标便士还原档的反向候选"),
}

# 登记在案、但**今天查不到表**的动态串 —— 译文写了也是死代码，所以**故意不进 sites**。
#
# 为什么保留这张（现在是空的）表：不登记的话这类 key 在 `gen-translations.py` 里会被报成
# 「表里有源码里已经没有的 key」—— 那句话是假的（源码里在，只是查不到），
# 而且成片的假警告正好盖住真警告。下次再出现「源码里在、但查表落空」的串时登记到这里，
# 并把「为什么死」一条一行写清楚。
#
# ⭐ 2026-08-13 清零。原先躺着 17 条，两种死法各自结清：
#   ⓐ **带 %@ 的**（15 条）：`L(zh:en:)` 收到的中文侧是**已经替换完**的整句
#      （`reasonZH: "原文里印的是 \\(symbol)"` 在构造点就 String 化了），
#      拿它去查「原文里印的是 %@」永远落空（swiftc 实测过：表里有条目也照样出英文）。
#      → 产品代码改掉了：`FieldSuspicion` / `DraftCandidate` 存 `AuditText`
#        （模板 + 实参分开留，构造点一个字没改），`reasonZH` / `evidenceZH` 变成渲染后的
#        计算属性给那 100 多处测试断言用，消费点改走 `reason(_:)` / `evidence(_:)`。
#        15 条已并进上面的 DYNAMIC_KEYS ④。
#   ⓑ **压根不走 L() 的**（2 条）：它们是**实参**不是模板，会被原样拼进句子里 ——
#      ⓐ 一修好，这两条立刻变成真正的汉字泄漏（法语句子里嵌着「页面域名和你的账本」）。
#      · 「和」：`councilBasisZH` 的 `joined(separator: "和")`。→ 拆成
#        `CouncilBasis`（只留家族列表）+ `councilBasisText(_:_:)`（渲染时逐个走 L()、
#        用 `L("和", " and ", lang)` 连接），「和」于是成了**静态抽得到**的普通 key。
#      · 「总计」：`better.label ?? "总计"` 藏在插值内部。→ 那个兜底是**不可达**的
#        （`isTotalish` 蕴含 label != nil，见 moneyMentions），改成 `?? ""` 并把理由
#        写在调用点；这条 key 连同它的 pt 译文一并删掉。
DYNAMIC_PARKED: dict[str, tuple[str, str]] = {}


def _stripped_sources() -> dict[str, str]:
    """全仓 Swift 源码（剥掉注释）—— 登记表的存在性探针拿它做地面真值。"""
    out: dict[str, str] = {}
    for d in SOURCE_DIRS:
        for path in sorted((ROOT / d).rglob("*.swift")):
            if path == GENERATED:
                continue
            out[str(path.relative_to(ROOT))] = strip_comments(path.read_text(encoding="utf-8"))
    return out


def _literal_probe(key: str) -> str:
    """存在性探针要找的那一段：无插值的 key 找**带引号的整串**（`"AI"` 不会命中
    `"AI 建议"`），带 %@ 的找最长的那一段字面量（插值位的表达式随时会改名）。"""
    if PLACEHOLDER not in key:
        return f'"{key}"'
    return max(key.split(PLACEHOLDER), key=len)


def register_dynamic_keys(sites: dict, problems: list) -> None:
    """把手写登记的动态 key 并进 `sites`，并校验它们还逐字待在登记的那个文件里。"""
    srcs = _stripped_sources()
    for name, registry, live in (("DYNAMIC_KEYS", DYNAMIC_KEYS, True),
                                 ("DYNAMIC_PARKED", DYNAMIC_PARKED, False)):
        for key, (rel, _note) in registry.items():
            src = srcs.get(rel)
            if src is None:
                problems.append(f"{name} 登记的文件不在扫描范围里：{rel}  ←  {short(key)}")
                continue
            if _literal_probe(key) not in src:
                problems.append(
                    f"{name} 里这条中文串在 {rel} 里已经找不到了：{short(key)}\n"
                    "文案改过 / 调用点删了？登记表跟着改 —— 留着它 = 那条译文正在悄悄"
                    "变成没人看的死条目，而四种语言的界面上是英文。")
                continue
            if not live:
                continue
            if key in sites:
                problems.append(
                    f"DYNAMIC_KEYS 里这条已经能被静态抽取器自己抽到了，不用登记："
                    f"{short(key)}  ←  {sites[key]['where']}")
                continue
            sites[key] = {"placeholders": key.count(PLACEHOLDER), "plural": False,
                          "files": {rel}, "sites": 1,
                          "where": f"{rel}（动态，登记在 DYNAMIC_KEYS）"}


# MARK: - 生成产物（真正编进二进制的那张表）


LANG_HEADER = re.compile(r"^\s*static let (\w+): \[String: LocalizedValue\]")


def parse_generated(problems: list) -> dict[str, dict[str, object]]:
    """把 `Localization+Translations.swift` 读回成 {lang: {key: 值}}。

    读产物而不是读 translations/*.json：JSON 再漂亮，没重跑生成器就等于没生效。
    """
    tables: dict[str, dict[str, object]] = {lang: {} for lang in LANGUAGES}
    if not GENERATED.exists():
        problems.append(f"找不到生成产物 {GENERATED.relative_to(ROOT)}，先跑 gen-translations.py")
        return tables
    lang = None
    for lineno, line in enumerate(GENERATED.read_text(encoding="utf-8").splitlines(), 1):
        m = LANG_HEADER.match(line)
        if m:
            lang = m.group(1) if m.group(1) in LANGUAGES else None
            continue
        stripped = line.strip()
        if not stripped.startswith("t["):
            continue
        if lang is None:
            problems.append(f"生成产物 :{lineno} 有一行赋值不属于任何语言表")
            continue
        try:
            key, _, end = parse_string_literal(stripped, len("t["))
            rest = stripped[end:].strip()
            if not rest.startswith("] = "):
                raise ParseError("赋值语句形状不对")
            rest = rest[4:]
            if rest.startswith(".text("):
                value, _, _ = parse_string_literal(rest, len(".text("))
            elif rest.startswith(".plural(one: "):
                one, _, e1 = parse_string_literal(rest, len(".plural(one: "))
                tail = rest[e1:]
                marker = ", other: "
                if not tail.startswith(marker):
                    raise ParseError("复数结构形状不对")
                other, _, _ = parse_string_literal(tail, len(marker))
                value = {"one": one, "other": other}
            else:
                raise ParseError(f"没见过的值形态：{rest[:30]}")
        except (ParseError, ValueError) as e:
            problems.append(f"生成产物 :{lineno} 解不开：{e}")
            continue
        tables[lang][key] = value
    return tables


def load_json_tables(problems: list) -> dict[str, dict[str, object]]:
    tables: dict[str, dict[str, object]] = {}
    for lang in LANGUAGES:
        merged: dict[str, object] = {}
        for path in sorted(TRANSLATIONS_DIR.glob(f"{lang}.part*.json")):
            try:
                data = json.loads(path.read_text(encoding="utf-8"))
            except json.JSONDecodeError as e:
                problems.append(f"[{lang}] {path.name} 不是合法 JSON：{e}")
                continue
            for k, v in data.items():
                if k in merged and merged[k] != v:
                    problems.append(f"[{lang}] {path.name} 与前一个 part 给了不同译文：{k!r}")
                merged[k] = v
        tables[lang] = merged
    return tables


# MARK: - 体检


def short(s: str, n: int = 46) -> str:
    s = s.replace("\n", "⏎")
    return s if len(s) <= n else s[:n] + "…"


def report(lines: list[str]) -> None:
    """一条 failure 可能有好几行；只有第一行带 `·`，续行对齐缩进。"""
    for item in lines:
        first, *rest = item.split("\n")
        print(f"    · {first}")
        for r in rest:
            print(f"      {r.strip()}")


def check(sites: dict, tables: dict, failures: list) -> None:
    known = set(sites)
    for lang in LANGUAGES:
        table = tables[lang]
        missing = sorted(known - set(table))
        if missing:
            failures.append(
                f"[{lang}] 缺 {len(missing)} 条译文（这些话在 {lang} 界面上会变英文）：\n"
                + "\n".join(f"· {short(key)}   ← {sites[key]['where']}" for key in missing))
        extra = sorted(set(table) - known)
        if extra:
            failures.append(
                f"[{lang}] 表里有 {len(extra)} 条源码里已经不存在的 key"
                "（文案改过？改名的那条多半正在悄悄显示英文）：\n"
                + "\n".join(f"· {short(key)}" for key in extra))

        for key in sorted(known & set(table)):
            info = sites[key]
            value = table[key]
            forms = value if isinstance(value, dict) else {"other": value}
            if isinstance(value, dict):
                lack = {"one", "other"} - set(forms)
                if lack:
                    failures.append(f"[{lang}] 复数结构缺 {sorted(lack)}：{short(key)}")
                if not info["plural"]:
                    failures.append(
                        f"[{lang}] 这条不需要单复数（英文侧是固定字面量），却给了 one/other："
                        f"{short(key)}\n      渲染时按数量选串，选出来的那半永远只是其中一句。")
            elif info["plural"]:
                failures.append(
                    f"[{lang}] 这条需要 one/other，只给了一串：{short(key)}   ← {info['where']}"
                    "\n      英文侧是 xxxCountEN(n)，说明它按数量变形；译文不给复数 = 「1 transactions」。")
            for form, text in forms.items():
                if not isinstance(text, str):
                    failures.append(f"[{lang}] 译文不是字符串（{form}）：{short(key)}")
                    continue
                got = text.count(PLACEHOLDER)
                if got != info["placeholders"]:
                    failures.append(
                        f"[{lang}] %@ 个数对不上（中文 {info['placeholders']} 个，译文 {got} 个，{form}）："
                        f"{short(key)}\n      少一个 = 金额/商户在这句话里当场消失。")
                if re.search(r"%(?!@)", text):
                    failures.append(f"[{lang}] 译文里有裸 %（渲染只认 %@）：{short(key)}")
                if CJK.search(text):
                    failures.append(
                        f"[{lang}] 译文里有汉字：{short(key)}\n"
                        f"      → {short(text, 60)}\n      法国人看到中文不是降级，是一个字都读不懂。")


# MARK: - 第 6 条：中英两侧插值表达式必须逐位相同

# 已登记的豁免：(文件, key) → 为什么它是对的。
#
# ⚠️ 加一条之前先问：**中文侧那个实参，法国人读得懂吗？**
#    读不懂（中文月名、整句中文、全角标点、中文顿号）→ 那是缺陷，改调用点，不是加豁免。
#    读得懂（裸整数、商户名、金额、语言无关的月名）→ 英文侧套一层英文措辞是合理的，
#    此时四种译文必须把那层措辞写进**模板**（名词、序数后缀、单复数），
#    并且**按中文侧的实参顺序**排 `%@` —— 这两件事这个脚本看不见，只能靠这里的理由行说清。
#
# 用 (文件, key) 而不是 (文件, 行号)：行号一动就失效，key 跟着文案走。
ARG_SYMMETRY_WAIVERS = {
    # assistant-2：撤销卡和流水按源字段分别说；唯一插值为裸整数 / 英文笔数词，四语模板提供名词和复数。
    ("finance/Services/Customization/AssistantActionLog.swift", '把 %@ 笔账改回原来的种类'):
        "位 1 为实际还原笔数；英文 entryCountEN，四语模板按该整数选择 one/other。",
    ("finance/Services/Customization/AssistantActionLog.swift", '把 %@ 笔账的结清状态改回原样'):
        "位 1 为实际还原笔数；英文 entryCountEN，四语模板按该整数选择 one/other。",
    ("finance/Services/Customization/AssistantActionLog.swift", '已把 %@ 笔账的结清状态改回原样'):
        "位 1 为实际还原笔数；英文 entryCountEN，四语模板按该整数选择 one/other。",
    ("finance/Services/Customization/AssistantActionLog.swift", '把 %@ 笔账的归属卡改回原样'):
        "位 1 为实际还原笔数；英文 entryCountEN，四语模板按该整数选择 one/other。",
    ("finance/Services/Customization/AssistantActionLog.swift", '已把 %@ 笔账的归属卡改回原样'):
        "位 1 为实际还原笔数；英文 entryCountEN，四语模板按该整数选择 one/other。",
    ("finance/Services/Customization/AssistantActionLog.swift", '把 %@ 笔账的「共享」改回原样'):
        "位 1 为实际还原笔数；英文 entryCountEN，四语模板按该整数选择 one/other。",
    ("finance/Services/Customization/AssistantActionLog.swift", '把 %@ 笔账的「报税时要用」改回原样'):
        "位 1 为实际还原笔数；英文 entryCountEN，四语模板按该整数选择 one/other。",
    ("finance/Services/Customization/AssistantActionLog.swift", '删掉了 %@ 笔欠账和刚记的「%@ %@」'): "中文首参是计数，英文首参 iouCountEN 加上名词；四语模板自身给 one/other",
    ("finance/Services/Customization/AssistantActionLog.swift", '已删掉 %@ 笔欠账和那一笔「%@ %@」'): "中文首参是计数，英文首参 iouCountEN 加上名词；四语模板自身给 one/other",
    ("finance/Services/Customization/AssistantActionLog.swift", '已把 %@ 笔欠账和删掉的那一笔写回去'): "中文首参是计数，英文首参 iouCountEN 加上名词；四语模板自身给 one/other",
    ("finance/Services/SaveInsight.swift", "%@ · 本月第 %@ 次"):
        "中文侧传裸整数 n，英文侧套 ordinalEN(n) 出「4th」。fr/de/es/pt 的译文自带序数后缀"
        "（%@e fois / %@. Mal / %@.ª vez），要的正是裸整数 —— 把 ordinalEN 传过去会出「3rde fois」。",
    ("finance/Services/SaveInsight.swift", "%@ · %@第 %@ 次"):
        "同上（位 3 的 n vs ordinalEN(n)），外加英文语序把序数提到月份前面（「4th time in July」）"
        "而中文是「7月第 4 次」—— 位 2/位 3 在两种语言里天生互换。中文侧三个实参"
        "（merchant / monthName(…, lang:) / 裸整数 n）都已语言无关；"
        "⚠️ 四语译文必须按**中文侧**顺序写：%@ = 商户、月名、次数。",
    ("finance/RecurringTemplatesView.swift", "每月 %@ 日"):
        "周期账模板行的规则半句。中文侧传裸整数 anchorDay，英文侧套 SaveInsight.ordinalEN(n) "
        "出「Monthly on the 31st」—— 与上面 SaveInsight 那两条同一形态（英文的序数是英文"
        "自己的事）。fr/de/es/pt 的译文把各自的写法放在**模板**里（Mensuel le %@ / "
        "Monatlich am %@. / Mensual el %@ / Mensal no dia %@），要的正是裸整数："
        "把 ordinalEN 传过去会渲染成「Mensuel le 31st」。",
    # （CategoryRulesView 那条「%@ 条规则里匹配到 %@ 条。」2026-09-28 UI 简化第三轮随导航副标题删了。
    #  它留下的教训仍然成立：两侧都是裸整数、只是英文语序不同的句子，四语译文必须按**中文侧**
    #  顺序排 %@ —— pt 曾按英文语序写成「%@ de %@ regras correspondem.」，把事实说反了。）
    ("finance/ReviewView.swift", "%@ 笔 · %@"):
        "回顾页副标题的**外层**（2026-08-21 拆成两层，理由碑在 ReviewView.heroCaption）。"
        "位 1 中文侧裸整数 count、英文侧 itemCountEN(count) 把英文名词（items）拼进实参；"
        "位 2 两侧同为已渲好的「记了 N 天」半句（daysPart），逐字相同、不参与本条豁免。"
        "四语译文必须把名词写在**模板**里（de「%@ Einträge · %@」是正确示范），"
        "而不是指望实参自带。",
    # ⭐ 2026-09-01 P3：概念卡那张**合并**关闭确认框里逐项的一行。与紧邻的
    #    `ModuleLibraryView` 那两条（「库里有 %@ 条相关数据。…」）**逐字同一形态** ——
    #    中文侧裸整数 footprint，英文侧 `ModuleLibraryView.relatedItemCountEN(n)` 自带
    #    「related item / related items」。英文的名词+单复数是英文自己的事，
    #    裸整数对法/德/西/葡完全可读；四语译文把名词写进**模板**并给 {one, other}
    #    （见下面的 BARE_COUNT_PLURALS —— 豁免与复数是配套的两半，缺一半就漏）。
    #    ⚠️ 位 1（模块名）两侧逐字相同，已经是走过一层 `L()` 的成品串。
    ("finance/Services/Customization/ConceptCardRegistry.swift", "%@ · 库里有 %@ 条"):
        "概念卡合并确认框的逐项一行。位 1 = 模块名（两侧同一个成品串），"
        "位 2 中文裸整数 / 英文 relatedItemCountEN(n)。",
    ("finance/ReviewView.swift", "记了 %@ 天"):
        "同上那条的**内层**。中文侧裸整数 days，英文侧 daysEN(days) 自带「day / days」。"
        "四语译文把名词写在模板里（de「an %@ Tag erfasst」/「an %@ Tagen erfasst」），"
        "拿到的正是裸整数。",
    # ⚠️ 2026-09-01 波 2 · B2-07：这一条**跟着实现搬了文件**（`SettingsView` →
    #    `Services/LedgerImportFlow.swift`）—— 搬家的理由是 AI 那条导入能力让这条路
    #    有了第二个入口，而 key 一个字没换。⛔ 下次再搬，这里要一起改。
    ("finance/Services/LedgerImportFlow.swift", "、坏行跳过 %@"):
        "导入回执。中文侧裸整数 r.transactionsBad，英文侧 badRowCountEN(n) 自带"
        "「bad row / bad rows skipped」—— 与 ReviewView 那两条同一形态（英文的名词+单复数"
        "是英文自己的事，裸整数对法/德/西/葡完全可读）。四语译文早就把名词写在**模板**里"
        "并给了 {one, other}（见 BARE_COUNT_PLURALS），这次补的是英文那半边。",
    # （DraftConfirmCard 那条「以后这家店都记成「%@」」—— 全仓唯一「两侧插值个数不同」的调用点 ——
    #  2026-09-28 UI 简化第三轮随开关标题改写一起没了，这一条跟着删。）
    ("finance/SmartLedgerImageIntent.swift", "%@改为 %@%@"):
        "位 1 两侧都是 field.label(lang)（已语言无关），英文侧多一个 .lowercased() —— "
        "英文句中小写是英文自己的书写规则，德语名词必须大写、法/西/葡的表里也是大写起头，"
        "所以这层小写**只能**留在英文那一侧。",
    # 「批量改分类」那四句：中文侧一律传裸整数 batchCount / merchantHistoryCount，
    # 英文侧套 otherEntryCountEN(n)（"1 other entry" / "N other entries"）——
    # 与上面 ReviewView 那两条同一形态：英文的名词+单复数是英文自己的事，
    # 裸整数对法/德/西/葡完全可读。⚠️ 这四条的量词会随数量变形，所以译文必须给
    # {one, other}（见下面的 BARE_COUNT_PLURALS —— 豁免与复数是配套的两半，缺一半就漏）。
    ("finance/AddTransactionFormView.swift", "一并改掉这个商户的其他 %@ 笔"):
        "开关标题。中文侧裸整数 merchantHistoryCount，英文侧 otherEntryCountEN(n) 自带"
        "「other entry / other entries」。四语译文把名词写进**模板**并给 {one, other}。",
    ("finance/AddTransactionFormView.swift", "一并改掉其他 %@ 笔？"):
        "同上（弹窗标题）。位 1 = pendingSave.batchCount 裸整数。",
    ("finance/AddTransactionFormView.swift", "一并改这 %@ 笔"):
        "同上（那颗 .destructive 按钮）。位 1 = pending.batchCount 裸整数。",
    ("finance/AddTransactionFormView.swift",
     "这个商户的其他 %@ 笔（%@）现在归在「%@」，会一起改成「%@」。改完不能撤销。"):
        "弹窗正文。只有位 1 不同（裸整数 vs otherEntryCountEN(n)）；位 2/3/4 两侧逐字相同，"
        "且都已经是语言无关的成品串：who = merchantListLabel(…, lang:)、"
        "old/new = CategoryChip.displayName(…, lang:)，各自在里面走过一层 L()。"
        "⚠️ 四语译文必须按**中文侧**顺序写：%@ = 笔数、商户名单、旧分类、新分类。",
    # 「改」动词的批量卡那六句（2026-08-18 R-E）：与上面那四条**逐字同一形态** ——
    # 中文侧一律传裸整数（matchedCount / recordedCount / undoCap），英文侧套
    # `AssistantActionRecord.entryCountEN(n)`（"1 entry" / "N entries"）。
    # 英文的名词+单复数是英文自己的事，裸整数对法/德/西/葡完全可读，
    # 四语译文把名词写进**模板**并给 {one, other}（见下面的 BARE_COUNT_PLURALS）。
    # ⭐ 2026-09-02 波 4（B4-05 / B4-06）：单笔那一层的三句。与上面整族**逐字同形态** ——
    #   中文侧裸整数，英文侧 `AssistantActionRecord.entryCountEN(n)` 自带 entry/entries。
    ("finance/Services/Customization/AssistantActionLog.swift",
     "已记下「%@」的还款 %@，并归档 %@ 笔"):
        "门 A 的流水标题。位 1（人名）/ 位 2（金额串）两侧逐字相同；"
        "位 3 = archivedCount 裸整数 vs entryCountEN(n)。",
    ("finance/SmartSettingsView.swift", "会记一笔 %@ 的还款，并把 %@ 笔账收进已结清。"):
        "门 A 确认卡那一句。位 1（金额串）两侧逐字相同；位 2 = plan.archiveCount "
        "裸整数 vs entryCountEN(n)。",
    ("finance/SmartSettingsView.swift", "账本里一共才 %@ 笔，数不到你说的那一笔。"):
        "`EntryRefRefusal.notEnoughEntries` 那一句。位 1 = rejection.ledgerCount "
        "裸整数 vs entryCountEN(n)。",
    ("finance/Services/Customization/AssistantActionLog.swift", "已把 %@ 笔账改成「%@」"):
        "操作流水的标题。位 1 = bulk.matchedCount 裸整数；位 2（落地分类名）两侧逐字相同。",
    ("finance/Services/Customization/AssistantActionLog.swift", "已把 %@ 笔账改回原来的分类"):
        "同上（撤销那一条的标题：逐笔写回各自的旧分类，没有统一落点）。",
    ("finance/Services/Customization/AssistantActionLog.swift", "删掉了 %@ 笔账"):
        "同上（批量删除的流水标题）。",
    ("finance/SmartSettingsView.swift", "把 %@ 笔账改成「%@」"):
        "批量确认卡的标题；操作流水有独立的过去式 key（2026-10-02）。",
    ("finance/Services/Customization/AssistantActionLog.swift", "把 %@ 笔账改回原来的分类"):
        "撤销确认卡的标题。位 1 = plan.matchedCount 裸整数。",
    ("finance/SmartSettingsView.swift", "删掉 %@ 笔账"):
        "批量删除确认卡的标题。位 1 = plan.matchedCount 裸整数。",
    ("finance/SmartSettingsView.swift", "删掉这 %@ 笔账？删了就找不回来了。"):
        "二次确认 alert 的标题（破坏性确认必须点名条数）。位 1 = plan.matchedCount 裸整数。",
    ("finance/SmartSettingsView.swift", "改这 %@ 笔账？超过 %@ 笔就撤不回来了。"):
        "同上（改分类那一档）。只有位 1 不同；位 2 = BulkEditLimits.undoCap 两侧逐字相同，"
        "且它是个常量、永远选不走复数判据（渲染按**第一个**能解析成整数的实参选串）。",
    # ⭐ 详情页那颗「这家店的都标上（N 笔）」超过 undoCap 时的二次确认
    # （2026-09-02 波 3 收账批 —— 话术**逐字复用**上面那条，⛔ 没有第二种说法）。
    ("finance/TransactionDetailView.swift", "改这 %@ 笔账？超过 %@ 笔就撤不回来了。"):
        "同上，同一句话在详情页那颗批量按钮上的第二个渲染点。位 1 = merchantTaxCount 裸整数，"
        "位 2 = BulkEditLimits.undoCap 两侧逐字相同。",
    # 关模块前那句「库里还有多少条」（2026-08-18 R-G；**R-J 随开关一起搬去了功能库页**）。
    # 与上面那一族逐字同一形态：中文侧裸整数 footprint，英文侧
    # `ModuleLibraryView.relatedItemCountEN(n)` 自带「related item / related items」。
    # 四语译文把名词写进**模板**并给 {one, other}（见下面的 BARE_COUNT_PLURALS ——
    # 豁免与复数是配套的两半）。
    # ⚠️ 这条豁免是按 (文件, key) 登记的：那句话搬家时**文件名要跟着改** ——
    #    不改的话机检会同时报「有一条豁免没人用」与「有一个调用点两侧不对称」。
    # 2026-09-28 UI 简化第三轮：S0 / S1 两句都删了「重新开启后可查看」，key 跟着换（本表与
    # BARE_COUNT_PLURALS 同批改）。形态一个字没变。
    ("finance/ModuleLibraryView.swift",
     "关闭后将隐藏%@。%@ 条相关数据会保留。"):
        "关模块的确认框正文。位 1 = 两侧相同的 shortWhere；位 2 = footprint（≥1），"
        "中文裸整数，英文 relatedItemCountEN 自带单复数量词。四语量词住在模板里。",
    # 计数卡那一行（2026-08-18 R-H）。与上面那一族逐字同一形态：中文侧裸整数 count，
    # 英文侧 `TallyCounter.timesCountEN(n)` 自带「1 time / N times」。
    # 四语译文把量词写进**模板**并给 {one, other}（见 BARE_COUNT_PLURALS）。
    ("finance/CounterCard.swift", "%@ 次"):
        "计数卡里「这个分类这个月做了几次」。位 1 = 那一行的 count（可以是 0，"
        "也可以是 1 —— 一笔都没有的分类照样留一行），裸整数对法/德/西/葡完全可读。",
    # 全表删除护栏那两句 + 面包屑步数（2026-09-01 波 1 · B1-01 / B1-10）。
    # 与上面「批量卡那六句」**逐字同一形态**：中文侧裸整数，英文侧套一个只服务英文的
    # 单复数 helper。四语译文把名词写进**模板**并给 {one, other}（见 BARE_COUNT_PLURALS
    # —— 豁免与复数是配套的两半，缺一半就漏）。
    ("finance/SmartSettingsView.swift", "删掉账本里全部 %@ 笔账"):
        "全表档的确认卡标题（`isWholeLedger` **且** `coversEntireLedger`）。"
        "位 1 = plan.matchedCount 裸整数。",
    ("finance/SmartSettingsView.swift", "删掉账本里全部 %@ 笔账？"):
        "全表档那张**打字确认** alert 的标题（同上，整本账那一支）。"
        "位 1 = plan.matchedCount 裸整数。",
    # 全表档的**另一支**：零筛选维但时段被点了名（「上个月所有的账都删掉」实跑
    # period=.lastPeriod）。⚠️ 两句共用 `SmartSettingsView.wholeLedgerDeleteTitle`。
    ("finance/SmartSettingsView.swift", "删掉 %@ 笔账 —— %@的全部账"):
        "全表档「一段时间」那一支的确认卡标题。位 1 = plan.matchedCount 裸整数；"
        "位 2 = editPeriodText(period)（已语言无关，两侧逐字相同）。"
        "⚠️ count 排位 1 是判据不是排版：位 2 在年份档渲成裸 `2026`，"
        "解析得成整数，排前面会抢走 one/other 的判据。",
    ("finance/SmartSettingsView.swift", "删掉 %@ 笔账 —— %@的全部账？"):
        "同上，那张**打字确认** alert 的标题。",
    ("finance/Services/Customization/CapabilityRegistry.swift", "%@ 步"):
        "`ConfigValue.stepCount` —— 清诊断那张卡上「现有面包屑有几步」。"
        "位 1 = 步数裸整数，英文侧 `ConfigValue.stepCountEN(n)` 自带「1 step / N steps」。",
    # 「改」动词三个新 action 的卡与流水（2026-08-18 R-M0）。与上面「批量卡那六句」
    # **逐字同一形态**：中文侧裸整数 matchedCount，英文侧套
    # `AssistantActionRecord.entryCountEN(n)` / `Self.entryCountEN(n)`
    # （"1 entry" / "N entries"）。英文的名词+单复数是英文自己的事，裸整数对四语完全可读；
    # 四语译文把名词写进**模板**并给 {one, other}（见下面的 BARE_COUNT_PLURALS）。
    # ⚠️ 每一条的**第二个** %@ 两侧逐字相同（档位名 / 卡名，各自已经走过一层 L() 或是原样串）。
    ("finance/Services/Customization/AssistantActionLog.swift", "已把 %@ 笔账标成「%@」"):
        "操作流水：一次 `.setKind` 的标题。位 1 = bulk.matchedCount 裸整数；"
        "位 2 = LedgerKindLabel.text(…, lang:)（已语言无关）。",
    ("finance/Services/Customization/AssistantActionLog.swift", "已把 %@ 笔账改回原来的种类"):
        "同上（撤销那一条：逐笔写回各自的旧档位，没有统一落点）。",
    ("finance/Services/Customization/AssistantActionLog.swift", "已把 %@ 笔账收进已结清"):
        "同上（一次 `.settle` 的流水标题）。⚠️ 动词与借出借入那一页逐字同串（2026-09-01 统一）。",
    ("finance/Services/Customization/AssistantActionLog.swift", "已把 %@ 笔账从卡上摘掉"):
        "同上（一次 `.setAccount(nil)` 的流水标题）。",
    ("finance/Services/Customization/AssistantActionLog.swift", "已把 %@ 笔账归到「%@」"):
        "同上（一次 `.setAccount(名字)`）。位 2 = 落地账户名，两侧逐字相同。",
    ("finance/SmartSettingsView.swift", "把 %@ 笔账标成「%@」"):
        "批量确认卡的标题；操作流水有独立的过去式 key（2026-10-02）。",
    ("finance/SmartSettingsView.swift", "把 %@ 笔账收进已结清"):
        "同上（`.settle` 的确认卡标题）。⚠️ 动词与借出借入那一页逐字同串（2026-09-01 统一）。",
    ("finance/SmartSettingsView.swift", "把 %@ 笔账从这张卡上摘掉"):
        "同上（`.setAccount` 清空档的确认卡标题）。",
    ("finance/SmartSettingsView.swift", "把 %@ 笔账归到「%@」"):
        "同上（`.setAccount` 改名档）。位 2 = targetAccount，两侧逐字相同。",
    # ⭐ 波 3 两个新档（2026-09-02 · B3-02 / B3-03）。与上面那一整族**逐字同一形态**：
    # 中文侧裸整数 matchedCount，英文侧套 `entryCountEN(n)`（"1 entry" / "N entries"）。
    # ⚠️ 这两档的**方向写在 key 里**（标成 ↔ 去掉），⛔ 不是一个插值位 ——
    #    猜反一个布尔就是把一批账的状态整体翻过来，而那在账单列表上一个像素都看不出来。
    # ⚠️⚠️ 确认卡与流水**是两条 key**（后者中文起手多一个「已」）：英文侧天然分成
    #    Mark / Marked，而四语按中文 key 查表，共用一条必然有一档被印错
    #    （`recategorize` / `setAccount` 几档也已于 2026-10-02 拆开）。
    ("finance/SmartSettingsView.swift", "把 %@ 笔账标成「共享」"):
        "`.setSplit` 打标那一向的确认卡标题。",
    ("finance/SmartSettingsView.swift", "把 %@ 笔账的「共享」去掉"):
        "同上（取消那一向）。",
    ("finance/SmartSettingsView.swift", "把 %@ 笔账标成「报税时要用」"):
        "`.setTaxTag` 打标那一向的确认卡标题。",
    ("finance/SmartSettingsView.swift", "把 %@ 笔账的「报税时要用」去掉"):
        "同上（取消那一向）。",
    ("finance/Services/Customization/AssistantActionLog.swift", "已把 %@ 笔账标成「共享」"):
        "操作流水：一次 `.setSplit(true)` 的标题（过去式，与确认卡那条 key 分开）。",
    ("finance/Services/Customization/AssistantActionLog.swift", "已把 %@ 笔账的「共享」去掉"):
        "同上（`.setSplit(false)`）。",
    ("finance/Services/Customization/AssistantActionLog.swift", "已把 %@ 笔账的「共享」改回原样"):
        "同上（撤销那一条：逐笔写回各自的旧串，没有统一落点）。",
    ("finance/Services/Customization/AssistantActionLog.swift", "已把 %@ 笔账标成「报税时要用」"):
        "操作流水：一次 `.setTaxTag(true)` 的标题。",
    ("finance/Services/Customization/AssistantActionLog.swift", "已把 %@ 笔账的「报税时要用」去掉"):
        "同上（`.setTaxTag(false)`）。",
    ("finance/Services/Customization/AssistantActionLog.swift", "已把 %@ 笔账的「报税时要用」改回原样"):
        "同上（撤销那一条）。",
    # S1 档的关模块文案（2026-08-18 R-M0）。与上面 S0 那一条**逐字同一形态**
    # （位 1 = footprint 裸整数 vs `relatedItemCountEN(n)`），只是多了一句
    # 「合计的算法一个字都不会变」——本轮铁律①：关模块是收走界面，⛔ 不是改数据口径。
    ("finance/ModuleLibraryView.swift",
     "关闭后将隐藏%@。%@ 条相关数据会保留，账本合计不变。"):
        "S1 模块关闭确认。位 1 = 两侧相同的 shortWhere；位 2 = footprint（≥1），"
        "中文裸整数，英文 relatedItemCountEN 自带单复数量词。四语量词住在模板里。",
    # 固定支出年化那一件的关模块确认框**整句覆盖**（2026-08-31 A 档，
    # `LedgerModule.disableMessage`）。它的 footprint 数的是周期账模板 —— 那些模板
    # 不属于这个模块，通用那句「相关数据……重新开启就能看到」在这一件上是假话。
    # 与上面两条逐字同一形态：位 1 = 裸整数 vs `recurringTemplateCountEN(n)`；
    # 位 2 = `shortWhere`，两侧逐字相同。
    # ⚠️ 2026-08-31 审计修复批：`recurringTemplateCountEN(n)` 现在回的是**名词 + 那个
    #    代词从句**（`1 recurring item, and it is not affected`）—— 英语里 `1 … they`
    #    是病句，而 N=1 真的可达；中文侧同批改成不带复数代词的写法（key 也跟着换了）。
    ("finance/Services/Customization/ModuleRegistry.swift",
     "你有 %@ 条周期账模板，不受影响。关掉之后%@就不在了，重新开启就能看到。"):
        "位 1 = 那个模块的 footprint = 活跃 + 暂停的周期账模板总数（≥1 —— 为 0 时"
        "根本不弹这张框），裸整数对法/德/西/葡完全可读。",
}

# 中文侧传**裸整数**、英文侧把名词与单复数拼在自己那一句里的 key：
# fr/de/es/pt 收到的就是那个裸整数，名词的变形只能由译文表自己做 → 必须给 {one, other}。
#
# 为什么要这么一张表：第 3 条断言的自动判据是「英文侧不是字面量」（`itemCountEN(n)` 整个
# 当实参那种）。可 `L("一并改这 \\(n) 笔", "Update \\(Self.otherEntryCountEN(n))", …)` 的
# 英文侧**是**字面量 —— 复数函数被插进句子里了，自动判据看不见它，于是这几条会被当成
# 「不需要复数」，译者给了 {one, other} 反而被判错。判据只能靠人写一行在这里。
#
# ⛔ 别把它扩成「凡是英文侧出现 xxxEN( 就算复数」：SaveInsight 那两条序数
#    （%@ · 本月第 %@ 次 / %@ · %@第 %@ 次）今天给的是单串译文，一刀切会把它们判红，
#    而那是译文分区的活，不是判据该顺手改掉的事。
#    （ReviewView 那几条从前也列在这儿，后来都补了 {one, other} 并登记进下表；
#     2026-08-21 「%@ 笔 · 记了 %@ 天」拆成两层后，那个 key 已经不存在了。）
#
# 与 ARG_SYMMETRY_WAIVERS 一样用 key（不用行号），加一条得写清楚数的是什么。
#
# ⚠️ 两条**机制边界**，登记之前先认清（它们不是 bug，是 `LocalizedValue.plural` 的判据本身）：
#   ① 一句话里有两个数时，只有**第一个**能选串（`args.lazy.compactMap(Int.init).first == 1`）。
#      下面标了「⚠️ 只管得住位 1」的那几条，第二个数管的名词/分词/动词永远修不好 ——
#      要彻底修得改机制（按「第 N 个整数」选串，或把句子拆成两次 L()）。
#   ② **零不算 one**：fr/pt 的 CLDR 把 0 也归 one（「0 ajoutée」），这里只判 ==1。
#      导入回执那三条的两个数都可能是 0，那一档仍落 other。要不要对齐 CLDR 是产品裁定。
BARE_COUNT_PLURALS = {
    # assistant-2：源动作撤销，首参 count；单笔与多笔均可达。
    '把 %@ 笔账改回原来的种类': "撤销卡或流水的实际笔数，首参整数选 one/other。",
    '把 %@ 笔账的结清状态改回原样': "撤销卡或流水的实际笔数，首参整数选 one/other。",
    '已把 %@ 笔账的结清状态改回原样': "撤销卡或流水的实际笔数，首参整数选 one/other。",
    '把 %@ 笔账的归属卡改回原样': "撤销卡或流水的实际笔数，首参整数选 one/other。",
    '已把 %@ 笔账的归属卡改回原样': "撤销卡或流水的实际笔数，首参整数选 one/other。",
    '把 %@ 笔账的「共享」改回原样': "撤销卡或流水的实际笔数，首参整数选 one/other。",
    '把 %@ 笔账的「报税时要用」改回原样': "撤销卡或流水的实际笔数，首参整数选 one/other。",
    '删掉了 %@ 笔欠账和刚记的「%@ %@」': "AA 关联欠账实际条数，首个参数为计数，英文由 iouCountEN 处理单复数",
    '已删掉 %@ 笔欠账和那一笔「%@ %@」': "AA 关联欠账实际条数，首个参数为计数，英文由 iouCountEN 处理单复数",
    '已把 %@ 笔欠账和删掉的那一笔写回去': "AA 关联欠账实际条数，首个参数为计数，英文由 iouCountEN 处理单复数",
    # 计数卡那一行（2026-08-18 R-H）。⚠️ es/pt 的量词真的会变形（vez / veces），
    # fr/de 的不变（fois / Mal）—— 不变的那两语照样要给 {one, other}，
    # 判据是「这个 key 需不需要按数选串」，不是「这门语言变不变形」。
    "%@ 次": "计数卡里那一行的 count，可以是 1（也可以是 0 —— 空分类照样留一行）",
    # 「改」动词三个新 action（2026-08-18 R-M0）。与下面那一族逐字同形态：
    # 中文侧裸整数 matchedCount，英文侧把 entry/entries 拼进自己那一句。
    "把 %@ 笔账标成「%@」": "matchedCount，可以是 1（「把 1 笔账标成垫付」）",
    "把 %@ 笔账收进已结清": "matchedCount，可以是 1",
    "把 %@ 笔账从这张卡上摘掉": "matchedCount，可以是 1",
    "把 %@ 笔账归到「%@」": "matchedCount，可以是 1",
    # ⭐ 2026-09-02 波 4：单笔那一层的三句（与上面一族同形态，见 ARG_SYMMETRY_WAIVERS）。
    "已记下「%@」的还款 %@，并归档 %@ 笔":
        "位 3 = archivedCount，可以是 1（一个人只有一笔借出时正是它）。"
        "⚠️ 位 1 是人名、位 2 是金额串，两者都解析不成整数 ⇒ 判据落在位 3 上",
    "会记一笔 %@ 的还款，并把 %@ 笔账收进已结清。":
        "位 2 = plan.archiveCount，可以是 1（位 1 是金额串，抢不走判据）",
    "账本里一共才 %@ 笔，数不到你说的那一笔。":
        "ledgerCount，可以是 1（账本里只有一笔而用户说「倒数第三笔」时正是它）",
    # 2026-09-28 UI 简化第三轮：句子缩成「事实 + 下一步」（删了「我不知道是哪一笔」），key 跟着换。
    "对上了 %@ 笔。说个金额或日期缩到一笔。":
        "matchedCount。⚠️ 它**结构上 ≥2**（恰好 1 笔时这条拒绝根本不出现）——"
        "登记它是为了让四语译文有一份可用的复数形，⛔ 不是因为 1 可达",
    # ⭐ 2026-09-01 P3：概念卡那张**合并**关闭确认框里逐项的一行
    #    （`ConceptCardRegistry.disableLine`）。与下面那两条 S0/S1 通用句同一形态。
    # ⚠️⚠️ **它撞在机制边界①上**：一句里两个数、只有第一个能选串 —— 而这一句的
    #    **位 1 是模块名**（一个短语，解析不成整数、抢不走判据），位 2 才是 footprint。
    #    ⇒ 判据落在 footprint 上，与那两条通用句逐字同理。
    "%@ · 库里有 %@ 条":
        "位 1 = 模块名（短语，抢不走判据）；位 2 = 那个模块的 footprint，可以是 1"
        "（≥1 —— 全组 footprint 都为 0 时根本不弹这张框）",
    "关闭后将隐藏%@。%@ 条相关数据会保留，账本合计不变。":
        "S1 档关模块的 footprint，可以是 1；位 1 是 shortWhere 短语，位 2 才是数。",
    "一并改掉这个商户的其他 %@ 笔": "merchantHistoryCount，可以是 1（「其他 1 笔」）",
    "一并改掉其他 %@ 笔？": "batchCount，可以是 1",
    "一并改这 %@ 笔": "batchCount，可以是 1",
    "这个商户的其他 %@ 笔（%@）现在归在「%@」，会一起改成「%@」。改完不能撤销。":
        "batchCount，可以是 1；渲染时按**第一个能解析成整数的实参**选串，正是它",

    # 周期账那一行（TransactionListView）：只在 `!due.isEmpty` 时出现 ⇒ count ≥ 1，1 可达。
    # 补之前 fr/de/es/pt 四语在 count==1 时全是复数名词（「1 paiements récurrents à confirmer」）。
    # ⚠️ 2026-09-03 版式重排：横幅换成「本月」状态卡里的一行，两条 key 原样保留
    #    （行名走前者、语音通道走后者）；合一横幅那两条随它一起退役，已从这张表里删掉。
    "%@ 笔周期账待确认": "due.count，那一行只在非空时出现 ⇒ ≥1，1 可达",
    "%@ 笔周期账待确认 · %@": "位 1 = due.count（位 2 是金额串，解析不成整数，抢不走判据）",

    # 周期账确认回执（RecurringTemplatesView.completionText）：(0,0) 已被前一支接走。
    "记了 %@ 笔，按各自到期日入账。": "logged ≥ 1（case (_, 0)）；es/pt 的过去分词是阳性复数",
    "记了 %@ 笔，进了%@的账本。": "位 1 = logged ≥ 1（位 2 是已走 appLocale 的月份标签）",
    "跳过了 %@ 期，没有记账。": "skipped ≥ 1（case (0, _)）",


    # 其余计数句
    "、坏行跳过 %@": "r.transactionsBad，经 clause(ifNonZero:) ⇒ ≥1。"
                     "英文侧从前也犯同一个错（写死「bad rows skipped」，1 时是「1 bad rows skipped」）——"
                     "2026-08-13 改成 SettingsView.badRowCountEN(n)，所以下面配了一条 ARG_SYMMETRY_WAIVERS",
    "、坏行 %@": "r.rulesBad / r.templatesBad，同样经 clause(ifNonZero:) ⇒ ≥1",
    # （「%@ 条规则里匹配到 %@ 条。」2026-09-28 UI 简化第三轮随规则页导航副标题一起删了，这一条跟着删。）
    # 回顾页副标题（2026-08-21 拆成两层）：外层按 count 选串、内层按 days 选串 ——
    # 「⚠️ 只管得住位 1」那条机制边界在这一句上**已经拆掉了**，⛔ 别再合回一个 key。
    "%@ 笔 · %@": "位 1 = digest.count ≥ 1（ReviewDigest 没有最小笔数阈值）；"
                  "位 2 是内层渲好的「记了 N 天」，Int() 解析不出来，抢不走判据",
    "记了 %@ 天": "digest.daysLogged ≥ 1；count>1 而 days==1 的那一档真的可达（一天里记了好几笔）。"
                  "补之前这个数根本没有自己的选串权：日子的单复数跟着**位 1 的 count** 走 —— "
                  "fr/es/pt 两支都焊着复数（jours/días/dias），de 的 one 支焊着单数 Tag，"
                  "于是 days==1 说错、de 还多错一档（count==1 且 days>1 时说「an 3 Tag erfasst」）",
    # 每个计数有自己的 key，第二个数量不能借用第一个数量的单复数。
    '交易：新增 %@': "唯一计数参数；单复数各自按这个数选择",
    '规则：新增 %@': "唯一计数参数；单复数各自按这个数选择",
    '模板：新增 %@': "唯一计数参数；单复数各自按这个数选择",
    '、已有跳过 %@': "唯一计数参数；单复数各自按这个数选择",
    '、与本机规则冲突已跳过 %@': "唯一计数参数；单复数各自按这个数选择",
    '记了 %@ 笔': "唯一计数参数；单复数各自按这个数选择",
    '，跳过 %@ 期。': "唯一计数参数；单复数各自按这个数选择",


    # Widget 里的 `.stacked` 档 ⇒ extra ≥ 1，恰好两种币时 == 1，语法上确实要复数。
    # 这条原先登记着「今天渲染不到 —— 译文表没编进 PayLogWidgetExtension，扩展里
    # `LocalizationTable.table(for:)` 恒为 nil、一律回退英文」。**2026-08-13 已经不成立**：
    # `Localization+Translations.swift` 进了 widget 的 membershipExceptions、
    # Localization.swift 里那段空表桩也删了，四语言在 widget 上是真的会渲染出来的
    # （模拟器实跑：fr「+1 devise / +2 devises」、de「+1 Währung / +2 Währungen」、
    #  es「+1 moneda / +2 monedas」、pt「+1 moeda / +2 moedas」）。
    "+%@ 币种": "max(0, 币种数 - 1)，两种币时 == 1；widget 的 .stacked 档真的会渲染到",

    # 「改」动词的批量卡（2026-08-18 R-E）。这六条的 1 都**真的可达**：
    # 「上个月所有 Tesco 改成日用」在只去过一次 Tesco 的账本上就是 1 笔，
    # 而 0 笔那一档根本不出卡（`bulkNoMatch` 是另一句话）。
    "把 %@ 笔账改成「%@」": "plan/bulk.matchedCount ≥ 1（0 笔走 bulkNoMatch，不出卡）。"
                            "⚠️ 只管得住位 1；位 2 是分类名，解析不成整数，抢不走判据",
    "把 %@ 笔账改回原来的分类": "撤销卡与撤销流水共用；matchedCount ≥ 1（0 笔那一档不给卡）",
    "删掉 %@ 笔账": "批量删除确认卡的标题；matchedCount ≥ 1",
    "删掉了 %@ 笔账": "批量删除的流水标题；matchedCount ≥ 1",
    "删掉这 %@ 笔账？删了就找不回来了。": "二次确认 alert；matchedCount ≥ 1",
    "改这 %@ 笔账？超过 %@ 笔就撤不回来了。":
        "同上（改分类档）。⚠️ 只管得住位 1（matchedCount）；位 2 是常量 undoCap = 200，"
        "永远不是 1，选不走判据",

    # 关模块的确认框（2026-08-18 R-G）。1 真的可达：只登记了一个周期账模板的账本上
    # 关「固定支出年化」就是 1；而 0 那一档**根本不弹这张框**（footprint 为 0 时直接关）。
    # 2026-09-28 UI 简化第三轮：S0 / S1 两句都删了「重新开启后可查看」（理由碑在
    # `ModuleSwitch.disableMessage`），两条 key 跟着换，本表与 ARG_SYMMETRY_WAIVERS 同批改。
    "关闭后将隐藏%@。%@ 条相关数据会保留。":
        "那个模块的 footprint ≥ 1（为 0 时不弹框）。位 1 是 shortWhere 短语，位 2 才是数。",
    # 固定支出年化那一件的整句覆盖（2026-08-31 A 档）。1 真的可达：只登记了一条
    # 周期账模板的账本上关这一件就是 1。
    "你有 %@ 条周期账模板，不受影响。关掉之后%@就不在了，重新开启就能看到。":
        "模板总数 ≥ 1（为 0 时不弹框）。位 2 是 shortWhere（短语，解析不成整数）",

    # 全表删除护栏那两句（2026-09-01 波 1 · B1-01）。1 真的可达：
    # 一本只记过一笔账的账本上说「清空账本」就是 1 笔，而 0 笔那一档不出卡
    # （`bulkNoMatch` 是另一句话）。
    "删掉账本里全部 %@ 笔账": "全表档确认卡标题（整本账那一支）；matchedCount ≥ 1",
    "删掉账本里全部 %@ 笔账？": "全表档打字确认 alert 的标题（整本账那一支）；matchedCount ≥ 1",
    # 全表档的另一支（2026-09-01 收尾修）：零筛选维 + 时段被点了名。
    # ⚠️⚠️ **位 1 必须是 count**：位 2 是时段串，而 `editPeriodText(.lastYear/.thisYear)`
    # 在四语下渲成裸年份（`2026`）—— 它**解析得成整数**，排在位 1 会把
    # `LocalizedValue.template(countedBy:)` 的判据抢走，于是 count == 1 时印 other 形。
    # 1 真的可达：只记过一笔账的账本上说「上个月所有的账都删掉」就是 1 笔。
    "删掉 %@ 笔账 —— %@的全部账":
        "全表档「一段时间」那一支的确认卡标题；位 1 = matchedCount ≥ 1 承担判据，"
        "位 2 = 时段串（年份档解析得成整数，所以⛔ 不许排位 1）",
    "删掉 %@ 笔账 —— %@的全部账？":
        "同上，打字确认 alert 的标题",
    # 面包屑步数（2026-09-01 波 1 · B1-10）。1 真的可达：`begin()` 写完第一步就是 1 步，
    # 而「一步都没有」那一档是 `.unset`（另一句话）。
    "%@ 步": "清诊断卡上的面包屑步数；≥ 1（没有记录时印的是「未设置」）",
    # 2026-10-02：流水过去式单独 key，首参 count，英文 entryCountEN 自带单复数。
    "已把 %@ 笔账改回原来的分类": "流水 matchedCount，首参为计数",
    "已把 %@ 笔账改成「%@」": "流水 matchedCount，首参为计数",
    "已把 %@ 笔账改回原来的种类": "流水 matchedCount，首参为计数",
    "已把 %@ 笔账标成「%@」": "流水 matchedCount，首参为计数",
    "已把 %@ 笔账收进已结清": "流水 matchedCount，首参为计数",
    "已把 %@ 笔账从卡上摘掉": "流水 matchedCount，首参为计数",
    "已把 %@ 笔账归到「%@」": "流水 matchedCount，首参为计数",

}


def check_arg_symmetry(arg_sites: list, failures: list) -> tuple[int, int]:
    """第 6 条断言。返回 (核对过的调用点数, 用掉的豁免数)。

    只比**两侧都是单个字面量**的调用点：英文侧不是字面量的那几处（`itemCountEN(n)`、
    三元）本来就没有可比的插值，它们由第 3 条（必须给单复数）管。
    ⚠️ 那几处如今也躺在 `arg_sites` 里（第 8 条③要拿它们的替身 en_key 分组），
       `literal` 就是把它们挡在本条之外的那道闸 —— ⛔ 别顺手删掉。
    """
    checked = 0
    used: set[tuple[str, str]] = set()
    for site in arg_sites:
        if not site["literal"]:
            continue
        checked += 1
        if site["zh"] == site["en"]:
            continue
        waiver = ARG_SYMMETRY_WAIVERS.get((site["file"], site["key"]))
        if waiver:
            used.add((site["file"], site["key"]))
            continue
        detail = []
        for idx in range(max(len(site["zh"]), len(site["en"]))):
            z = site["zh"][idx] if idx < len(site["zh"]) else "—（英文侧多一个插值）"
            e = site["en"][idx] if idx < len(site["en"]) else "—（中文侧多一个插值）"
            mark = "  " if z == e else "✗ "
            detail.append(f"{mark}%@ 第 {idx + 1} 位：中文 `{short(z, 52)}`   英文 `{short(e, 52)}`")
        failures.append(
            f"{site['file']}:{site['line']} 中英两侧的插值表达式不一样：{short(site['key'])}\n"
            + "\n".join(detail)
            + "\n渲染 fr/de/es/pt 时 %@ 是用**中文侧**的实参回填的（LStr 只留住那一边），"
            "\n于是法/德/西/葡拿到「译文模板 + 中文实参」—— 中英两条路径照常正确，看不出来。"
            "\n修法：把两侧合成**同一个吃 lang 的表达式**（月名走 appLocale(lang)，"
            "\n整句从句自己走一层 L()）。真无害的话去 ARG_SYMMETRY_WAIVERS 登记并写明理由。")
    stale = sorted(set(ARG_SYMMETRY_WAIVERS) - used)
    if stale:
        failures.append(
            f"ARG_SYMMETRY_WAIVERS 里有 {len(stale)} 条豁免已经没有对应的调用点了"
            "（文案改过 / 调用点已修好）—— 删掉它，别留着替下一个真缺陷挡子弹：\n"
            + "\n".join(f"· {f}  ←  {short(k)}" for f, k in stale))
    return checked, len(used)


# MARK: - 第 6 条断言在**数据模型**里的那一半（`AuditText` 的中英两侧）

# `DraftAudit` 的疑点/证据不写在 `L()` 调用点上，写在 `FieldSuspicion` / `DraftCandidate`
# 的构造点上（`reasonZH:` / `reasonEN:` / `evidenceZH:` / `evidenceEN:` 四个实参标签，
# 类型是 `AuditText`）。它们同样是「模板 + 实参」，渲染 fr/de/es/pt 时 `%@` 同样由
# **中文侧**的实参回填 —— 所以第 6 条那条纪律在这里一字不改地成立，只是上面那个
# `L(` 扫描器看不见它们。这里补上。
AUDIT_TEXT_LABELS = [("reasonZH:", "reasonEN:"), ("evidenceZH:", "evidenceEN:")]

AUDIT_TEXT_WAIVERS = {
    ("finance/Services/DraftAudit.swift", "$ 按%@判为 %@，也可能是美元"):
        "英文语序把币种提到前面（「$ was read as HKD from the site domain」），"
        "中文是「$ 按页面域名判为 HKD」—— 位 1/位 2 天生互换。两侧的表达式本身都已经"
        "语言无关：位「议会依据」是 `councilBasis(…)`（渲染时才按语言拼），位「币种」是 ISO 代码。"
        "⚠️ 四语译文必须按**中文侧**顺序写：%@ = 议会依据、币种。",
}


def check_audit_text_pairs(problems: list, failures: list) -> tuple[int, int]:
    """返回 (比对过的构造点数, 跳过的构造点数)。

    只认「两个标签的实参都是**单个**字面量」的形状。三元
    （`reasonZH: better.isIronclad ? "…" : "…"`）和局部变量
    （`let (zh, en): (AuditText, AuditText)` 之后 `reasonZH: zh`）静态比不了，
    计入 skipped 并打印出来 —— **别把这层当成 100% 覆盖**，那几处由
    `financeTests/LocalizationTests` 的 `interpolatedAuditTextsHitTheTable`
    在运行时兜住（它拿真的 audit() 渲染四种语言、断言不含汉字）。
    """
    checked = skipped = 0
    used: set[tuple[str, str]] = set()
    for rel, src in sorted(_stripped_sources().items()):
        for zh_label, en_label in AUDIT_TEXT_LABELS:
            i = 0
            while True:
                i = src.find(zh_label, i)
                if i < 0:
                    break
                i += len(zh_label)
                j = src.find(en_label, i)
                zh_start = _skip_space(src, i)
                if j < 0 or src[zh_start:zh_start + 1] != '"':
                    skipped += 1
                    continue
                en_start = _skip_space(src, j + len(en_label))
                if src[en_start:en_start + 1] != '"':
                    skipped += 1
                    continue
                try:
                    key, zh_exprs, _ = parse_string_literal(src, zh_start)
                    _, en_exprs, _ = parse_string_literal(src, en_start)
                except ParseError as e:
                    problems.append(f"{rel} 的 {zh_label} 构造点解不开：{e}")
                    continue
                checked += 1
                if zh_exprs == en_exprs:
                    continue
                if (rel, key) in AUDIT_TEXT_WAIVERS:
                    used.add((rel, key))
                    continue
                line = src.count("\n", 0, zh_start) + 1
                failures.append(
                    f"{rel}:{line} 数据模型里这条文案的中英两侧插值表达式不一样：{short(key)}\n"
                    f"  中文侧 {zh_exprs}\n  英文侧 {en_exprs}\n"
                    "渲染 fr/de/es/pt 时 %@ 是用**中文侧**的实参回填的 —— 两侧不同 = "
                    "法/德/西/葡拿到「译文模板 + 中文实参」。\n"
                    "修法：让产出那个片段的函数自己吃 lang（见 `AuditText.Arg.councilBasis`）；"
                    "真无害（纯语序差异）去 AUDIT_TEXT_WAIVERS 登记并写明四语译文按中文侧顺序。")
    stale = sorted(set(AUDIT_TEXT_WAIVERS) - used)
    if stale:
        failures.append(
            f"AUDIT_TEXT_WAIVERS 里有 {len(stale)} 条豁免已经没有对应的构造点了：\n"
            + "\n".join(f"· {f}  ←  {short(k)}" for f, k in stale))
    return checked, skipped


# MARK: - 第 8 条：反方向（按**英文侧**、按**空白**分组）

# 1–7 条全部按中文侧分组，于是「一个功能在别处叫了另一个名字」的反方向结构上查不到。
# 这一条补两个面，判据都只是「分组之后看有没有撞上」：
#   ① 删掉全部空白之后重合的两条中文 key —— 中文界面上它们长得一模一样，
#      而表里是两条，四种语言各要判一次「这两句要不要写成一样」，漏掉一条没人看得出来；
#   ② 反向分组：同一个英文串挂着多条中文 key —— 英文那一层把两个意思并成了一个词，
#      而四种译文是各自跟着**中文 key** 走的，于是它们会各自分叉（§7-39 当年点名的
#      「pt 的『%@ in Review』分叉」正是这个形状）。
#
# ⚠️ ②的口径是**逐字**比英文串，⛔ 别顺手加「折叠空白」之类的归一：
#    英文侧的尾随空格是承重的（`L("记一笔 ", "Log ")` 那条是助手输入框的半句）。
#    本轮实测过宽口径（折叠空白 + strip）：命中组数与逐字口径**同为 17 组**，白加。
#
# ⚠️ ①管的只是「**空白**这一种差法」。§7-39 原文举的那一对
#    （`%@ 年的回顾好了` / `%@的回顾好了`）除了空格还差一个「年」字，删空白之后仍是两串 ——
#    那一对当年是人眼看出来的，这条断言抓不到 —— 而且今天源码里只剩 `%@的回顾好了` 一条
#    （`%@ 年的回顾好了` 已在「月名换成语言无关表达式」那次塌回它，碑在
#    `TransactionListView.monthOnlyLabel` 的文档注释；实测本文件的抽取器抽不到它了）。
#    ⛔ 别把这条读成「§7-39 ① 已经全被机检覆盖」。

# MARK: - 第 9 条：称呼档位（de = du / fr = vous / es = tú / pt = você）
#
# CLAUDE.md 把这四档钉死了，⛔ 不许在同一门语言里混两档。可它在 2026-08-25 之前
# **没有任何机器读者** —— `scripts/` 底下没有一道机检查它，全绿也拦不住，于是
# 「pt tu→você 动词变位逐条过」那一遍还是漏了两处祈使式 + 四处非祈使，靠人眼在下一轮
# 才捞回来。这道门就是那根拴绳。
#
# ⚠️⚠️ **先读射程再信它的绿灯**：它只认**明确的标记** —— 代词/物主/附着词、
#    一小撮只可能是第二人称单数的词形、以及葡语「动词 + 连字符附着代词」这一形。
#    ⛔ 它看不见**裸祈使**：葡语规则动词的第三人称陈述式与 tu 肯定祈使**同形**
#       （`liga` 既是「[它]接通」也是「你去打开」，`tenta` 同理），单语视野里没有可判据。
#       自检里那条 `tenta outra vez` 就是拿来把这个盲区**钉成明账**的，⛔ 别当它是漏测。
#    ⇒ 复核 pt 称呼档位的真判据是**四语横切同一 key 的槽位**：es 那一侧的 tú 祈使与
#       陈述式不同形（`actívalo` vs `activa`），拿 es 当判据机比在 pt 里盯着 `liga`
#       想半天可靠得多。本轮那两处漏网正是这么找出来的。
#
# ⚠️ 扫的是**生成产物**里的译文串（和其余各条同口径）。中文 key 不看 —— 那是查表用的名字。

# 语言 → ((正则, 命中说明它掉进了哪一档), …)
ADDRESS_REGISTER_MARKERS: dict[str, tuple[tuple[str, str], ...]] = {
    "pt": (
        (r"\b(tu|teus?|tuas?|ti|contigo)\b", "tu 档的代词/物主/附着词（本档是 você）"),
        (r"\b(precisas|queres|tens|podes|deves|fazes|sabes|vais|estás|és|vês|dás"
         r"|compraste|fizeste|foste|viste|tiveste|escolheste"
         r"|confirmares|gastares|marcares|quiseres|teres|fizeres)\b",
         "只可能是第二人称单数的词形（本档是 você，走第三人称）"),
        (r"\b[a-zà-ÿ]{2,}a-(?:os|as|o|a|lo|la|los|las)\b",
         "「动词 + 连字符附着代词」且动词收在 -a —— **-ar 动词**的 tu 祈使就长这样"
         "（você 档收在 -e：`ligue-o` / `ative-o`）"),
    ),
    "de": ((r"\b(Sie|Ihre[nmrs]?|Ihr|Ihnen)\b", "敬语档（本档是 du）"),),
    "fr": ((r"\b(tu|ton|ta|tes|toi)\b", "tu 档（本档是 vous）"),),
    "es": ((r"\busted(es)?\b", "usted 档（本档是 tú）"),),
}

# ⚠️ de 必须**区分大小写**：`sie`（她/他们）与 `Sie`（您）只差一个大写字母。
#    其余三种语言的标记词没有这种同形，句首大写也要认得出来，所以忽略大小写。
ADDRESS_REGISTER_CASE_SENSITIVE = {"de"}

# 已裁定的例外：(语言, 中文 key) → 为什么它命中了却是对的。
# ⚠️ 登记的是 key 不是那个词：同一条译文改了字仍然算这一条，而 key 一变就按「陈旧豁免」判红。
ADDRESS_REGISTER_WAIVERS: dict[tuple[str, str], str] = {
    ("pt", "已有规则「%@」，保存会改成「%@ → %@」。"):
        "`altera-a` 是**第三人称陈述式** + 附着代词（「保存**会把它改成**…」，主语是"
        "「保存」这个动作），不是祈使 —— 这一格屏幕上是一句陈述。",
    ("pt", "每次改动都会自动备份到「文件 → 我的 iPhone → Smart Tally」，但它会随 App 一起被删 —— "
           "想留底就用「设置 → 导出账本 → 完整备份（JSON）」另存一份。换手机时在新机上用"
           "「设置 → 导入备份」读那份文件：按 id 合并，同一份导两次也不会记重。"
           "另一档「表格（CSV）」是给表格软件看的，导不回来。"):
        "`elimina-as` 同上一条，长文案版；同句里的 `guarde` / `use` 两处祈使**已经是** "
        "você 档，正好反证这一句没有混档。",
    ("pt", "账单行左滑删除，或点开那一笔 →「删除此记录」"):
        "`abra-a` 是 **você 档**的祈使：`abrir` 是 -ir 动词，它的 você 祈使收在 -a"
        "（tu 档反而是 `abre-a`）—— 上面那条正则按 -ar 动词的形状写，-er/-ir 动词会反着撞，"
        "⛔ 别照它改文案。",
}


def address_register_hit(lang: str, text: str) -> tuple[str, str] | None:
    """这一串有没有掉出本语言的称呼档位？命中返回 (那个词, 说明)，没有返回 None。"""
    flags = 0 if lang in ADDRESS_REGISTER_CASE_SENSITIVE else re.IGNORECASE
    for pattern, why in ADDRESS_REGISTER_MARKERS.get(lang, ()):
        m = re.search(pattern, text, flags)
        if m:
            return m.group(0), why
    return None


def check_address_register(generated: dict, failures: list) -> tuple[int, int]:
    """第 9 条。返回 (扫过的译文串数, 用掉的豁免数)。"""
    used: set[tuple[str, str]] = set()
    scanned = 0
    # 新加一种语言却忘了给它写标记 = 这道门对那门语言**静默失效**（一条也不会红）。
    missing = [lang for lang in LANGUAGES if lang not in ADDRESS_REGISTER_MARKERS]
    if missing:
        failures.append(
            f"ADDRESS_REGISTER_MARKERS 里没有 {'、'.join(missing)} 的标记 —— "
            "第 9 条对这门语言是哑的。先去 CLAUDE.md 定它的称呼档位，再把标记写进那张表。")
    for lang in LANGUAGES:
        for key, value in sorted(generated[lang].items()):
            for text in ([value] if isinstance(value, str) else list(value.values())):
                scanned += 1
                hit = address_register_hit(lang, text)
                if not hit:
                    continue
                if (lang, key) in ADDRESS_REGISTER_WAIVERS:
                    used.add((lang, key))
                    continue
                word, why = hit
                failures.append(
                    f"[{lang}] 称呼档位混了两档：「{word}」是{why}\n"
                    f"  key：{short(key)}\n  译文：{short(text, 90)}\n"
                    "  CLAUDE.md 钉死的四档是 de = du / fr = vous / es = tú / pt = você，"
                    "⛔ 同一门语言里不许混。\n"
                    "  真无害（第三人称代词、-er/-ir 动词的 você 祈使…）就去 "
                    "ADDRESS_REGISTER_WAIVERS 登记，键 = (语言, 中文 key)，值 = 一行理由。")
    stale = sorted(set(ADDRESS_REGISTER_WAIVERS) - used)
    if stale:
        failures.append(
            f"ADDRESS_REGISTER_WAIVERS 里有 {len(stale)} 条豁免已经没有对应的命中了"
            "（译文改过 / key 改过 / 调用点删了）—— 跟着改或删掉它：\n"
            + "\n".join(f"· [{lang}] {short(key)}" for lang, key in stale))
    return scanned, len(used)


def selftest_address_register(failures: list) -> int:
    """第 9 条的判据自检。返回跑过的样本数。

    ⚠️ 最后两条样本**故意是绿的**：它们是这道门的**盲区证明**（裸祈使 `tenta` 与
    第三人称陈述式 `liga` 同形），⛔ 别把它们「修」成红的 —— 收紧到能抓 `tenta`
    就会把 `Registe`/`existe` 那一堆第三人称陈述式全打成红。
    """
    cases = (
        ("pt", "Está recolhido por predefinição: liga-o primeiro.", True),
        ("pt", "Está recolhido por predefinição: ligue-o primeiro.", False),
        ("pt", "Quando chega a declaração e precisas só dos registos fiscais.", True),
        ("pt", "Quando chega a declaração e precisa só dos registos fiscais.", False),
        ("pt", "só entra no registo depois de confirmares", True),
        ("pt", "só entra no registo depois de confirmar", False),
        ("de", "Bitte melden Sie sich zuerst an.", True),
        ("de", "Bitte melde dich zuerst an.", False),
        ("fr", "Ouvre ton livre de comptes.", True),
        ("fr", "Ouvrez votre livre de comptes.", False),
        ("es", "Puede usted continuar.", True),
        ("es", "Puedes continuar.", False),
        # 盲区（见上面那段射程）：裸祈使 `tenta` 与陈述式同形，这道门**看不见**。
        ("pt", "Não foi possível exportar — tenta outra vez.", False),
        ("pt", "Não foi possível exportar — tente novamente.", False),
    )
    broken = [f"[{lang}] 期望{'红' if want else '绿'}，实得"
              f"{'红（' + str(address_register_hit(lang, text)) + '）' if bool(address_register_hit(lang, text)) else '绿'}：{text}"
              for lang, text, want in cases if bool(address_register_hit(lang, text)) != want]
    if broken:
        failures.append("第 9 条（称呼档位）的**判据自检**没通过 —— 这道门的结果不可信：\n"
                        + "\n".join(broken))
    return len(cases)


# MARK: - 第 10 条：「周期账」的界面名不许译成「订阅」（§7-39④ 落地的那一半，2026-10-13）
#
# 判据只执行一条**已经拍板**的命名规则，出处是 `ModuleRegistry.subscriptionOverview` 的碑：
# 承载页叫「周期账」、年化那一段叫「固定支出年化」，再让哪一处叫「订阅」就是同一个表面的
# 第三个名字；那块碑也点名了四语现译（Récurrents / Daueraufträge / Recurrentes /
# Recorrentes；fr 2026-10-19 前是 Paiements récurrents，见那块碑），四语同样⛔ 不把「订阅」当它们的表面名。
#
# ⚠️ 射程：中文 key 含 `RECURRING_SURFACE_TERMS` 之一、且 key 自己**不含**「订阅」的全部译文串
#    （「房租、订阅这类…」那几条本来就在说订阅，不归这条管）。今天的实数每轮印在 stdout 上。
# ⚠️ 它**不管选词**：§7-39④ 原文那张「笔账 / 周期账 → 每语唯一批准名词」小表没有做成机检 ——
#    含「笔账」的 55 个 key 里有 37 个至少一语对不上那张表（2026-10-12 在 `716b4657` 上量、2026-10-13 在
#    `9ee604d2` + copy-l10n-fixes 改动上复量，数同；批准词按 fr `transaction` / de `eintr[aä]g` /
#    es `movimiento` / pt `transa[cç]` 认，不分大小写），德语主界面本身就用
#    `Buchung`（「账单」tab 是 Buchungen），而表上写的是 `Eintrag`。选哪个词正是用户 10-01 推到
#    「上架后母语校对」的事（PROJECT.md「六语言继续提供、母语校对上架后」）。
#    ⛔ 别把 de `Dauerauftrag` 或任何一个词写成硬性要求：它本身就在母语校对的清单上。
# ⚠️ 盲区：德语复合词尾的 `-abo`（`Streamingabo`）看不见。放宽成 `abo\b` 的代价是**将来的误报**、
#    不是现成的红：它会连带认下西 / 葡语里以 -abo 结尾的普通词（`llevar a cabo`、`acabo`）——
#    2026-10-13 实测放宽后在四语全部译文串上多出的命中是 **0** 条，今天不红。真要放宽，
#    把那一支只挂在 de 上。自检里那条 `Streamingabos` 把这个盲区钉成明账，⛔ 别「修」成红。
# ⚠️ 这道门落地那天就是 0 命中（从没见过红），所以两样东西每轮都无条件跑：
#    空转保护（射程里一条译文都没扫到 = 红，免得 key 改名后它静默变哑）与判据自检
#    （`selftest_recurring_surface_name`，该红的样本必须红、该绿的必须绿）。

RECURRING_SURFACE_TERMS = ("周期账", "固定支出")
RECURRING_SUBSCRIPTION_WORD = re.compile(r"abonn|subscri|suscrip|assinatura|\bAbos?\b",
                                         re.IGNORECASE)


def recurring_surface_in_scope(key: str) -> bool:
    """这条中文 key 归不归第 10 条管。"""
    return "订阅" not in key and any(term in key for term in RECURRING_SURFACE_TERMS)


def recurring_surface_hit(key: str, text: str) -> str | None:
    """这条译文有没有把「周期账」一族的界面名译成「订阅」？命中返回那个词，射程外或没命中返回 None。"""
    if not recurring_surface_in_scope(key):
        return None
    m = RECURRING_SUBSCRIPTION_WORD.search(text)
    return m.group(0) if m else None


def check_recurring_surface_name(generated: dict, failures: list) -> tuple[int, int]:
    """第 10 条。返回 (射程里的中文 key 数, 扫过的译文串数)。"""
    keys: set[str] = set()
    scanned = 0
    for lang in LANGUAGES:
        for key, value in sorted(generated[lang].items()):
            if not recurring_surface_in_scope(key):
                continue
            keys.add(key)
            for text in ([value] if isinstance(value, str) else list(value.values())):
                scanned += 1
                word = recurring_surface_hit(key, text)
                if word:
                    failures.append(
                        f"[{lang}] 「周期账」一族的界面名被译成了「订阅」：「{word}」\n"
                        f"  key：{short(key)}\n  译文：{short(text, 90)}\n"
                        "  命名规则在 `ModuleRegistry.subscriptionOverview` 的碑上：承载页叫「周期账」，"
                        "再叫「订阅」就是同一个表面的第三个名字 —— 换回本语言「周期账」那条 key 的现译名。")
    if scanned == 0:
        failures.append(
            "第 10 条一条译文都没扫到（射程里 0 条）—— 这道门已经哑了："
            "「周期账」/「固定支出」改了名，或者生成产物没读出来。先修射程再信它的绿灯。")
    return len(keys), scanned


def selftest_recurring_surface_name(failures: list) -> int:
    """第 10 条的判据自检。返回跑过的样本数。

    ⚠️ 最后一条样本**故意是绿的**：它是这道门的盲区证明（德语复合词尾 `-abo`），⛔ 别「修」成红。
    """
    cases = (
        ("会改写 %@ 个周期账。", "Überschreibt %@ Abos.", True),
        ("现在没有到期的周期账。", "Aktuell ist nichts fällig.", False),
        ("房租、订阅这类每月固定的支出，登记一次，到期提醒你确认。",
         "Loyer, abonnements… enregistrez-les une fois.", False),
        ("周期账", "Abonnements", True),
        ("周期账", "Suscripciones", True),
        ("周期账", "Assinaturas", True),
        ("固定支出年化", "Subscriptions per year", True),
        ("周期账", "Daueraufträge", False),
        ("记一笔", "Abo abschließen", False),
        # 盲区（见上面那段射程）：德语复合词尾的 `-abo` 看不见。
        ("周期账", "Streamingabos", False),
    )
    broken = [f"期望{'红' if want else '绿'}，实得{'红' if recurring_surface_hit(key, text) else '绿'}："
              f"{short(key, 20)} → {text}"
              for key, text, want in cases if bool(recurring_surface_hit(key, text)) != want]
    if broken:
        failures.append("第 10 条（周期账界面名）的**判据自检**没通过 —— 这道门的结果不可信：\n"
                        + "\n".join(broken))
    return len(cases)


# MARK: - 第 11 条：法语标点前的不折行空格（D4，2026-10-31）
#
# 法语排版：`:` `;` `!` `?` 前面要有空格，而且**不折行**（U+00A0；`; ! ?` 传统上用窄的 U+202F，两者都收）。
# 普通空格（U+0020）在窄列 / AX 大字号里会被拿来折行 ⇒ 标点单独落到下一行行首。
# 判据只看「紧挨着标点的那一个字符是不是会折行的空白」：`[^\S\u00a0\u202f\u2007]` = 除三种不折行空格以外的一切空白。
# ⚠️ 只管 fr；⛔ 不替别的语言加这条（de / es / pt / en 标点前本来就不空格）。

FR_BREAKABLE_SPACE_BEFORE_PUNCT = re.compile(r"[^\S\u00a0\u202f\u2007](?=[:;!?])")


def fr_breakable_space_hits(text: str) -> list[str]:
    """这条 fr 译文里，哪些标点前面是会折行的空白？返回那几个标点（按出现顺序）；干净返回空表。"""
    return [text[m.end()] for m in FR_BREAKABLE_SPACE_BEFORE_PUNCT.finditer(text)]


def check_fr_punct_spacing(generated: dict, failures: list) -> tuple[int, int]:
    """第 11 条。返回 (扫过的 fr 译文串数, 标点前已是不折行空格的处数)。"""
    scanned = 0
    nbsp = 0
    for key, value in sorted(generated["fr"].items()):
        for text in ([value] if isinstance(value, str) else list(value.values())):
            scanned += 1
            nbsp += len(re.findall(r"[\u00a0\u202f\u2007](?=[:;!?])", text))
            hits = fr_breakable_space_hits(text)
            if hits:
                failures.append(
                    f"[fr] 标点前是会折行的空格（{' '.join(hits)}）—— 法语排版要不折行空格 U+00A0\n"
                    f"  key：{short(key)}\n  译文：{short(text, 90)}\n"
                    "  改 translations/fr.part*.json 那一条（只换标点前那一个空格），再跑 gen-translations.py。")
    if scanned == 0:
        failures.append("第 11 条一条 fr 译文都没扫到 —— 这道门已经哑了（生成产物没读出来？）。先修射程再信它的绿灯。")
    return scanned, nbsp


def selftest_fr_punct_spacing(failures: list) -> int:
    """第 11 条的判据自检。返回跑过的样本数。"""
    cases = (
        ("Échec de la reconnaissance : %@", True),
        ("Échec de la reconnaissance\u00a0: %@", False),
        ("Quand commence un mois ?", True),
        ("Quand commence un mois\u00a0?", False),
        ("Désactiver «\u202fNotes de frais\u202f»\u202f?", False),
        ("dans votre devise principale ; un symbole", True),
        ("dans votre devise principale\u00a0; un symbole", False),
        ("C’est fait !", True),
        ("C’est fait\u202f!", False),
        ("Échec\t: %@", True),
        ("Voir https://example.com/aide", False),
        ("Rappel à 12:30", False),
        ("%@:%@", False),
        ("Aucun signe de ponctuation ici", False),
    )
    broken = [f"期望{'红' if want else '绿'}，实得{'红' if fr_breakable_space_hits(text) else '绿'}：{text!r}"
              for text, want in cases if bool(fr_breakable_space_hits(text)) != want]
    if broken:
        failures.append("第 11 条（法语标点前不折行空格）的**判据自检**没通过 —— 这道门的结果不可信：\n"
                        + "\n".join(broken))
    return len(cases)


_WHITESPACE = re.compile(r"\s+")


def _no_space(text: str) -> str:
    """①的归一口径：**整串删空白**（不是折叠成一个空格）—— 差别正是「有没有那个空格」。"""
    return _WHITESPACE.sub("", text)


def _collisions(pairs: list[tuple[str, str]]) -> dict[str, tuple[str, ...]]:
    """(撞点, 成员) 列表 → 只留下成员多于一个的那些撞点，成员排序后定死。"""
    groups: dict[str, set[str]] = {}
    for identity, member in pairs:
        groups.setdefault(identity, set()).add(member)
    return {i: tuple(sorted(m)) for i, m in groups.items() if len(m) > 1}


# 已登记的豁免：撞点 → (成员名单, 为什么它是对的)。
#
# ⚠️ 登记的是**成员名单**不只是撞点：往一条已豁免的英文串底下再挂第三个中文名，
#    名单对不上，照样红 —— 只登记撞点的话，那个没人裁定过的新名字会被这条豁免静默盖住，
#    而那正是这条断言要抓的事。
#
# ⚠️ 加一条之前先问：**英文那一层把两个意思并成一个词，用户分得开吗？**
#    分得开（语境自带对象：alert 标题已经点名、旁边并排着对照钮、系统本来就这么写）→ 豁免。
#    分不开 → 那是缺陷，改**英文侧字面量**（中文 key 一动，四种译文全得跟着重判）。
#    ⚠️ 还有一种既不是豁免也不该在这里修的：**分叉在中文侧**（同一件事两种中文写法，
#    英文一致反而是对的）。收它得删掉一条中文 key、四语门总数跟着少一条 —— 那是文案裁定，
#    ⛔ 不是机检该顺手做的事。这类今天 **0 条**：最后一条「All caught up」（全部处理完了 /
#    都处理完了）2026-10-13 按 M15 默认归一成「都处理完了」，豁免随之删掉（墓碑在表里原位）；
#    另两条（Edit / Could not save it）更早已由 U28 归一。再出现这一类，照旧在理由行里点名并挂 §7-39。
#
# ⛔ 别「预防性」往这里登记：表里只放**今天真的撞着**的组，撞点没了就是陈旧豁免、当场红。
#    §7-39 原文点名的「Done」「Top merchants」今天**都不该进这张表** —— 它们已经在中文侧
#    收敛成一条 key，压根不构成撞点（实测：`Done` 的 4 个调用点全是「完成」、
#    `OK` 的 19 处全是「好」、`Top merchants` 的 2 处全是「消费最多」）。
#
# ⚠️ 理由行里**只点文件名与它在那个文件里的角色，⛔ 不写行号** —— 与 ARG_SYMMETRY_WAIVERS
#    用 (文件, key) 而不用 (文件, 行号) 是同一条理由：行号一动就是一个错的数字。
#    况且**报错时打的就是当场的 `文件:行号`**（`_check_collisions` 的 `locate`），
#    理由行再抄一遍只会多一份会漂的副本。
EN_POLYSEMY_WAIVERS: dict[str, tuple[tuple[str, ...], str]] = {
    "Open Smart Tally": (
        ("打开 Smart Tally", "打开 Smart Tally 更新"),
        "TransactionSnippetViews 的丢失状态恢复与 MonthSpendWidget 的旧缓存入口都是只打开App；"
        "新入口不承诺保存/刷新结果。保留widget既有中文提示，四语两key译文逐字相同，未产生功能名称分叉。",
    ),
    # ⚠️ 「%@ in Review」那条豁免 2026-09-03 删掉了：撞它的第二个调用点是账单页
    #    合一横幅 confirmationDialog 里那颗「看 %@回顾」按钮，而合一横幅整族随版式重排
    #    退役（简报 §2.1）。今天「%@回顾」只剩回顾页标题与分析页入口行两处，同一条 key、
    #    同一个英文串，⛔ 不需要豁免。
    "%@": (
        ("%@ 次", "%@ 步"),
        "英文侧这一句里**一个词都没有** —— 「%@」是纯骨架，词全在插值里"
        "（`CounterCard` 的 `TallyCounter.timesCountEN(n)` 出「1 time / N times」；"
        "`ConfigValue.stepCount` 的 `stepCountEN(n)` 出「1 step / N steps」）。"
        "骨架撞骨架不是「一个功能两个名字」——判据与紧邻那条「%@ · %@」逐字相同。"
        "⚠️ 两条中文 key 各自有自己的四语译文（「%@ 次」/「%@ 步」），⛔ 不会分叉到一起去。",
    ),
    "%@ · %@": (
        ("%@ · 库里有 %@ 条", "%@ 笔 · %@"),
        "英文侧这一句里**一个词都没有** —— 「%@ · %@」是纯标点骨架，词全在插值里"
        "（`ReviewView.heroCaption` 的 `itemCountEN(count)`；`AnalysisView` 那条分区表头的"
        "笔数与金额）。骨架撞骨架不是「一个功能两个名字」。"
        "⭐ 2026-09-01 P3 加进第三个成员：`ConceptCardRegistry.disableLine` —— "
        "概念卡那张**合并**关闭确认框里逐项的一行（「借出借入 · 库里有 12 条」），"
        "英文侧同样是「模块名 · relatedItemCountEN(n)」这副纯骨架。"
        "⚠️ 它的中文侧带着「库里有…条」三个字（英文侧那半由 `relatedItemCountEN` 自带"
        "「related item(s)」）—— 骨架相同、词不撞，同上。",
    ),
    ", ": (
        ("、", "，"),
        "中文有两个逗号（顿号列举 / 逗号断句），英文只有一个 —— 这是**语言事实**，不是漏改。"
        "「、」是名单分隔（`merchantListLabel` 那一族），「，」是日历格无障碍串里的断句"
        "（`CalendarView`）。",
    ),
    # ⚠️ 「All caught up」那条豁免 2026-10-13 删掉了：两处收工画面（周期账 `RecurringTemplatesView` /
    #    报销 `ExpenseClaimView`）的中文侧按 M15 默认归一成「都处理完了」，撞点没了。
    #    「全部处理完了」那条 key 连同四语译文一起删（fr / es 的周期账收工画面随之从
    #    「Tout est à jour」/「Todo al día」变成报销那边的「Tout est traité」/「Todo listo」，de / pt 原本就同词）。
    "Analysis": (
        ("分析", "看分析"),
        "「分析」是 tab 标签本身（`ContentView`）；「看分析」是功能库那条目录项的标题"
        "（`FeatureCatalog`，同族标题在中文侧一律是动宾短语）。英文侧目录项**照抄 tab 名**"
        "正是 §7-39 要的那条纪律，⛔ 别为了「不撞」把它改成别的词。",
    ),
    "Blur amounts": (
        ("把金额糊掉", "金额模糊"),
        "「把金额糊掉」是能力（动作）名 —— AI 确认卡的标题（本文件的 `amountBlurEnable`）；"
        "「金额模糊」是设置行名 / 字段名 / 功能库条目名（`SettingsView`、本文件的"
        "`CapabilityField.amountBlurred`、`FeatureCatalog`）。"
        "中文分动词/名词两档，英文 `Blur amounts` 两档都读得通。",
    ),
    "Category": (
        ("分类", "分类名"),
        "「分类名」全是**输入框占位符**（`CategoriesView` / `CategoryRulesView` / "
        "`RecurringTemplatesView`）与它对应的字段名（本文件的 `.newCategoryName`）；"
        "英文占位符写 `Category` 是惯例，`Category name` 反而啰嗦。"
        "「分类」是分区表头 / 图表图例 / 另外两个字段名。",
    ),
    "Confirm": (
        ("确定", "确认回款"),
        "三处都在**已经点名了对象**的语境里：两颗破坏性 alert 的确认钮（`SmartSettingsView`，"
        "标题自带条数）、教程三格预览的第三格（`TutorialView`，与「付款/点控件」并排）、"
        "差额 alert 的确认钮（`ExpenseClaimView`，标题是「差额要补记一笔」）。"
        "英文 alert 钮印 `Confirm` 是系统写法，⛔ 别为了「不撞」把对象塞回按钮里。",
    ),

    "Different amount…": (
        ("实收不一样…", "金额不一样…"),
        "报销页那颗说的是「**实收**与应收不一样」（`ExpenseClaimView`），周期账那颗是"
        "「这一期金额与模板不一样」（`RecurringTemplatesView`）。两处都紧挨着自己的对照钮"
        "（「全额回款」/「用模板金额」，同一颗按钮的另一个状态），英文靠那颗对照钮分得开。",
    ),

    "New category": (
        ("新分类", "新分类名", "新建分类"),
        "「新分类」是分类条上那颗胶囊（`AddTransactionFormView`）、「新分类名」是输入框占位符"
        "（`AddTransactionFormView` / `TransactionListView`）、「新建分类」是页名 / 无障碍名 / "
        "能力名（`CategoriesView`、本文件的 `categoryCreate`）。"
        "三档在中文里靠字数分轻重，英文 `New category` 三处都成立。",
    ),
    "Off": (
        ("关", "未设置"),
        "「关」是布尔档的值（本文件 `CapabilityValue.flag`）；「未设置」是预算/目标那两格没设值时"
        "的占位（`SettingsView`、本文件的 `.unset` —— 后者的碑文要求与设置页逐字同口径）。"
        "iOS 给未设值的那一格印 `Off` 是系统惯例。",
    ),
    "Paused": (
        ("已暂停", "暂停"),
        "「已暂停」是模板行上的**状态**徽标（`RecurringTemplatesView` 的 `titleLine`）；「暂停」是"
        "编辑页那颗 **Toggle** 的标题（同文件）与它的字段名（本文件的 `.isActive`）。"
        "英文 Toggle 按「打开之后是什么状态」命名（`Paused`）是系统写法，中文 Toggle 用动词也是。",
    ),
    "People": (
        ("几个人", "跟人"),
        "「几个人」是 AA 计算器那颗 `Stepper` 的行名（`AASplitSheet`，右边跟着一个数）；"
        "「跟人」是记账表单「去向」那个菜单里的**组头**（`DestinationRow`，组里是欠账 / 人情）。"
        "一个是「几位」、一个是「和谁」，英文两处都印 `People` 是最自然的写法，"
        "而四语各自分叉（组头要一个名词、Stepper 那行要一个量词短语）**正是对的**。",
    ),
    "Received": (
        ("实收", "收到的"),
        "「实收」是报销回款那张 sheet 里「实际收到多少钱」那一格的标签（`ExpenseClaimView`，"
        "后面跟着一个金额）；「收到的」是记账表单金额区那颗开关在**去向 = 人情**时的名字"
        "（`DestinationRow.DestinationLabel.refundToggle` —— 收礼与随礼共用那颗开关）。"
        "一个修饰金额、一个修饰这一笔账本身，英文两处都是 `Received`。",
    ),
    "Spent": (
        ("已花", "花掉"),
        "「已花」是**合计**的标签（账单页 Spent 卡 / 币种分解 sheet / widget —— 后面永远跟着一个数）；"
        "「花掉」是记账表单「去向」那一行的**默认档**（`DestinationRow`，与「存钱罐」「欠账」并排，"
        "答的是「这笔钱去哪儿了」）。四语里这两档本来就该分开（一个是过去分词式的合计名、"
        "一个是动作），⛔ 别为了不撞把去向那一档改成别的词：它是全表单最高频的那一格。",
    ),
    "This can’t be undone.": (
        ("删除后将无法恢复。", "这一步不能撤销。"),
        "详情页删除 alert 的 message（`TransactionDetailView` —— 中文点名「删除」，因为标题已经"
        "把那一笔印出来了）vs AI 确认卡的通用注记（本文件的 `.irreversible`，那张卡什么操作都"
        "可能是）。英文一句通用话两处都成立。",
    ),
    "Total": (
        ("合计", "总额"),
        "「合计」是助手查询的聚合档名（`SmartSettingsView` 的 `aggregateLabel`，与「按分类」并排）；"
        "「总额」是 AA 分账那一行的输入框标签与无障碍名（`AASplitSheet`）。",
    ),
    "Turn off": (
        ("关掉", "关闭目标", "关闭预算"),
        "三条 key、四颗钮，都长在**已经点名了对象**的容器里：「关掉」盖两处 —— 关模块的"
        " alert（标题就是「关掉「xxx」？」，`ModuleLibraryView`）与 AI 确认卡上关 App 锁那颗"
        "（`SmartSettingsView`，2026-08-25 批九从「关闭」key 换来，那次换 key 顺手结掉了"
        " ZH_POLYSEMY_OPEN 里「关闭」那条待拆账）；预算与目标各自那张 sheet 的最后一颗"
        "（`SettingsView`）。英文钮印 `Turn off` 是系统写法。",
    ),
}


# 同一张表在①那一侧：撞点 = 删空白之后的那一串。
ZH_NEAR_DUP_WAIVERS: dict[str, tuple[tuple[str, ...], str]] = {
    "记一笔": (
        ("记一笔", "记一笔 "),
        "尾随空格是**承重**的：`SmartSettingsView` 那条是助手输入框的**半句**"
        "（`L(\"记一笔 \", \"Log \")` —— 中英两侧都留着尾空格，用户接着往后打「星巴克 32」），"
        "而 `AddTransactionFormView` 那条是记账表单的导航标题。"
        "两串出现的位置不同、后面接不接得上东西也不同 —— ⛔ 别合并。",
    ),
}


# ③ 这一侧（同一条中文 key 挂着多个英文实参）的**真无害**登记：撞点 = 那条中文 key。
#
# ⚠️ 这一族与②的修法**方向相反**，别照②的直觉动手：②改英文侧字面量就够（fr/de/es/pt
#    是按中文 key 查表的，中文 key 不动 ⇒ 四语门总数不变）；③里英文侧的分叉正是**要保留**
#    的那一半，塌掉的是四语 —— 收它只能**拆中文 key**，多出来的那条要补四条译文。
#
# ⚠️ 加一条之前先问：**四种语言只能有一份译文，这几个英文义项塌成一个词之后还都成立吗？**
#    都成立（纯省略、同一件事的两种英文写法、容器已经把宾语点出来）→ 豁免。
#    有一档会被印错 → 那是缺陷，进下面的 `ZH_POLYSEMY_OPEN`，⛔ 不许塞进这张表。
#
# ⚠️ 理由行里**只点文件名与它在那个文件里的角色，⛔ 不写行号** —— 同 EN_POLYSEMY_WAIVERS
#    上面那条：报错时打的就是当场的 `文件:行号`，理由行再抄一遍只会多一份会漂的副本。
ZH_POLYSEMY_WAIVERS: dict[str, tuple[tuple[str, ...], str]] = {
    "%@ 笔": (
        ("%@ entries", "%@ items", "«entryCountEN»", "«itemCountEN»"),
        "全 App 副本最多的一条共用 key，英文侧两族写法：「N items」是账单/日历/分类/回顾"
        "那几处的量词（`TransactionListView` / `CalendarView` / `CategoriesView` / "
        "`ReviewView` 各持一份 `itemCountEN`），「N entries」是子账那几处的量词"
        "（今天在这条 key 上的只剩 `IOUView` 的 `IOULedger` 与 `CapabilityRegistry` 那一处 "
        "`AssistantActionRecord.entryCountEN`；`SavingsDepositView` / `RelationsLedger` / "
        "`TaxTagged` 那几份 2026-09-23 撤计数、2026-09-28 删函数，`ExpenseClaimLedger` 那份只剩单测当参照）。"
        "⚠️ `«…»` 那两个是**符号名替身**（英文侧不是字面量，见 `surrogate_en_key`）；"
        "`%@ items` / `%@ entries` 两条是 `PayLogWidget` 里就地写的同款三元"
        "（widget 够不着 app target 的 helper，那两处的碑自己写着）。"
        "四语一份计数译文（fr `%@ transaction` / `%@ transactions`、"
        "de `%@ Eintrag` / `%@ Einträge`、es `%@ transacción` / `%@ transacciones`、"
        "pt `%@ transação` / `%@ transações`）在两种语境下都成立，"
        "中文侧的调用点（2026-09-28 本脚本抽取器实数：8 个，散在 6 个文件里，含 widget 两处；"
        "改前写的是 21 个 / 10 个文件）也一律是「笔」—— 同一件事的两种英文写法。"
        "⛔ 别按③的「必须拆中文 key」去拆：那要多一条 key + 四条译文，"
        "换来的是零用户可见收益（今天没有任何一门语言印错）。"
        "⚠️ 这条豁免管的是**族与族之间**；同一族内两份实现漂移由 "
        "`financeTests/HiddenCountCopyParityTests` 钉。",
    ),
    "下次到期日": (
        ("Next due", "Next due date"),
        "「Next due」是 AI 确认卡上那一格的**字段名**（`CapabilityRegistry` 的 "
        "`CapabilityField.nextDueDate`，与 Repeat / Merchant 并排、宽度紧）；"
        "「Next due date」是周期账编辑页那个 `DatePicker` 的分区表头与它的无障碍名"
        "（`RecurringTemplatesView`）。纯省略（一串是另一串的前缀），"
        "四语一份译文（fr `Prochaine échéance`）两处读的是同一件事。",
    ),
    "从相册识别": (
        ("Log from Photos", "Scan from Photos"),
        "「Scan from Photos」是**屏幕上那颗控件**自己的标签（`TransactionListView` 长按 ＋ 的"
        "菜单项与它的 `accessibilityAction`；`TutorialView` 的英文指路串照抄的也是它）；"
        "「Log from Photos」是功能目录里那条**条目名**（`FeatureCatalog`）。"
        "⛔ 别顺手把条目名并成 Scan —— `FeatureCatalogTests.diagnosticsAvoidsTheLogVerb` 的碑文"
        "正引着它当「log = 这个 App 表示『记了一笔账』的英文动词」的实例。"
        "四语一份译文（fr `Scanner une photo`）两处都成立，"
        "而**两处指路串**（`FeatureCatalog` 的 path 与 `TutorialView` 的那一句）"
        "都已归到控件标签这一档、六语全对 —— ⚠️ 这句话曾经只对 `FeatureCatalog` 成立："
        "2026-08-25 归一那一遍漏了 `TutorialView`，fr 印着「Scanner depuis Photos」、"
        "pt 少一个 `das`，而当时的护栏 `FeatureCatalogPathNamingTests` 只遍历 "
        "`FeatureCatalog.all`，结构上够不着它。现在两处都在那条测试的取样面里"
        "（`extraPathHosts` 那张显式宿主白名单）。",
    ),
    "关闭预算": (
        ("Turn off", "Turn off budget"),
        "「Turn off」是预算那张 sheet 最后一颗钮（`SettingsView` —— 容器标题已经把「预算」"
        "印出来了）；「Turn off budget」是 AI 能力名（`CapabilityRegistry` 的 `budgetClear`，"
        "确认卡什么操作都可能是，英文侧必须自带宾语）。"
        "⚠️ 四语那份是**不带宾语**的 Désactiver / Ausschalten / Desactivar / Desativar ——"
        "与 sheet 那颗钮同口径，能力名那一侧靠确认卡自己的上下文补宾语。",
    ),
    # ⚠️ 「周报好了」那条豁免 2026-09-03 删掉了：撞它的是合一横幅里那半句从句
    #    （`TransactionListView.reviewClause`），而合一横幅整族随版式重排退役（简报 §2.1）。
    #    今天这条 key 只剩一个调用点（`reviewBannerText`，也就是「本月」状态卡里回顾那一行
    #    的行名），英文串只有整句那一份，⛔ 不需要豁免。
    "周期": (
        ("Repeat", "Repeats"),
        "「Repeat」是 AI 确认卡那一格的字段名（`CapabilityRegistry` 的 `CapabilityField.period`）；"
        "「Repeats」是周期账编辑页那个 `Section` 与 `Picker` 的标题（`RecurringTemplatesView`）。"
        "英文单/复数两档是各自语境里的系统写法，四语一份名词译文"
        "（fr `Récurrence` / de `Wiederholung`）两处都成立。",
    ),
    "手动记一笔": (
        ("Log by hand", "Log one manually"),
        "「Log by hand」是功能目录里那条**条目名**（`FeatureCatalog`）；「Log one manually」是"
        "识图失败那张 alert 的兜底钮与空态唯一 CTA 的标签（`TransactionListView`）。"
        "四语一份不定式译文（fr `Saisir à la main` / de `Manuell erfassen`）两处都成立。",
    ),
    "新建周期账": (
        ("New recurring", "New recurring item"),
        "「New recurring」是 AI 能力名（`CapabilityRegistry` 的 `recurringAdd`）；"
        "「New recurring item」是周期账编辑页的 `navigationTitle`（`RecurringTemplatesView`）。"
        "纯省略，四语一份译文（fr `Nouvel élément récurrent`）两处读的是同一件事。",
    ),
    "编辑周期账": (
        ("Edit recurring", "Edit recurring item"),
        "同上一条的另一半：能力名（`CapabilityRegistry` 的 `recurringUpdate`）vs 同一个"
        "`navigationTitle` 的编辑档（`RecurringTemplatesView`）。纯省略。",
    ),
    "记一笔": (
        ("Add transaction", "Log an entry"),
        "「Add transaction」是记账表单的导航标题、空态 CTA、＋ 的无障碍名"
        "（`AddTransactionFormView` / `AnalysisView` / `ReviewView` / `TransactionListView`）；"
        "「Log an entry」是记账助手那排**动词胶囊**的标题与结果卡标题（`SmartSettingsView`，"
        "与「查一笔」「改一批」并排，要的是动宾短语）。四语各一份译文两处都成立："
        "de/pt 是名词短语（de `Neue Buchung`），fr / es 是不定式 `Ajouter` / `Registrar`"
        "（fr：2026-10-11 fix-7-120 从 `Nouvelle transaction` 缩来：402pt iPhone 18 Pro / iOS 27.0 上"
        "字号 XXXL 起导航标题封顶 21pt，fr 标题最多 164.0pt 宽，原文按 21pt semibold 量宽要 196.7pt、"
        "屏上截成「Nouvelle trans…」；`Ajouter` 与同一槽的 `Modifier` / `Vérifier` 同形，"
        "也是法语文案里「手动记一笔」一族的那个动词，如 `ajoutez la transaction à la main`。"
        "es：2026-10-13 copy-l10n-fixes 从 `Nuevo movimiento` 缩来：375pt iPhone SE 3 / iOS 27.0 字号 AX5 上"
        "es 标题最多 165.0pt 宽，原文 21pt semibold 量宽 178.0pt、屏上截成「Nuevo movimie…」；"
        "`Registrar` 与助手输入框那半句（`记一笔 ` 那条 key 的 es 就是 `Registrar `）、"
        "「手动记一笔」的 `Registrar a mano` 是同一个动词，胶囊标题与点了填进去的半句从此同词）。"
        "⚠️ 史料（别再当新发现）：轮 16 的 `65504f4` 亲手把这个 key 的英文侧归一成过"
        "`Add transaction`（碑在 `financeUITests/DeepLinkSmokeTests.swift`），"
        "助手那一族落地时又分了出来 —— 这次是**裁定它可以分**，不是没看见。",
    ),
}


# ③ 的另一半：**已裁定为真缺陷、但还没修**。⛔ 它们不是豁免。
#
# 为什么单开一张表而不是塞进 WAIVERS：豁免的语义是「这样是对的」，一旦混进去，
# 下一个读表的人会照着那句话推理（PROJECT.md 把「注释里的断言是错的」列为最难发现的一类）。
# 这张表的语义是「这样是错的，修法写在下面，只是这一轮没动它」——
# 每次体检都单独打印一行，让它自己叫。
#
# ⚠️ 它们照样受「成员名单漂移」与「撞点没了」两条约束（与 WAIVERS 共用 `_check_collisions`），
#    所以登记完不等于永久静音：英文侧再挂第三个名字，照样红。
#
# ⛔ 修它们**都要动调用点**（拆中文 key + 补四语译文），不是改译文能收的账。
# 2026-10-02：五个确认/流水时态撞点全部拆 key；单笔退款已在 G 批结清。
ZH_POLYSEMY_OPEN: dict[str, tuple[tuple[str, ...], str]] = {}


def _check_collisions(hits: dict, waivers: dict, table: str, headline: str, harm: str,
                      locate, failures: list) -> None:
    """把一族撞点过一遍豁免表，红的写进 failures。"""
    for identity, members in sorted(hits.items()):
        waiver = waivers.get(identity)
        if waiver and waiver[0] == members:
            continue
        lines = [f"{headline}：{short(identity)}"]
        lines += [f"· {short(m)}   ← {locate(identity, m)}" for m in members]
        if waiver:
            lines.append(
                f"⚠️ {table} 里登记过这一组，但成员名单变了 —— 登记的是 "
                f"{'、'.join(short(x, 20) for x in waiver[0])}。")
            lines.append("对不上的那个名字**没有人裁定过**：要么它是真分叉（改英文侧字面量），"
                         "要么把它并进那条豁免、并把理由改到位。")
        else:
            lines.append(harm)
            lines.append(f"真无害就去 {table} 登记：键 = 上面那个撞点，"
                         "值 = (成员名单元组, 一行理由)。")
        failures.append("\n".join(lines))
    # 豁免表也会烂：撞点没了还留着 = 替下一个真缺陷挡子弹。
    stale = sorted(set(waivers) - set(hits))
    if stale:
        failures.append(
            f"{table} 里有 {len(stale)} 条豁免已经没有对应的撞点了"
            "（文案改过 / 调用点删了 / 已经归一）—— 删掉它：\n"
            + "\n".join(f"· {short(k)}" for k in stale))


ZH_DUP_HARM = ("中文界面上这两条长得一模一样，表里却是两条 —— 四种语言各要判一次"
               "「这两句要不要写成一样」，漏掉一条没人看得出来。"
               "\n修法：把调用点归一到同一句中文（连带删掉多出来的那条译文）。")

EN_POLYSEMY_HARM = ("英文那一层把这几个意思并成了一个词，而四种译文是各自跟着**中文 key** 走的，"
                    "于是它们会各自分叉 —— 英文界面看不出来，法/德/西/葡界面上就是两个词。"
                    "\n修法：如果这几条中文真的是不同的东西，改**英文侧字面量**让它们各叫各的名字"
                    "（中文 key 不动 ⇒ 四语门总数不变）。")

ZH_POLYSEMY_HARM = ("中文那一层把两种说法并成了一个 key，而 fr/de/es/pt 是按**中文 key** 查表的、"
                    "一个 key 只有一份译文 ⇒ 这几个英文义项在四种语言里必然塌成同一个词，"
                    "英文界面上分得清清楚楚，法/德/西/葡界面上就是其中一档被印错。"
                    "\n修法与②**相反**：②改英文侧字面量就够（中文 key 不动、四语门总数不变），"
                    "这一侧必须**拆中文 key**（多出来的那条 key 要补四语译文，门总数 +1）。"
                    "\n⛔ 别用「一串是另一串的子串就放过」这种廉价启发式代替逐条裁定："
                    "`退款`/`Refunds` 恰好长成子串，而它是这一族里最硬的一条真缺陷。")


def check_reverse_naming(sites: dict, arg_sites: list,
                         failures: list) -> tuple[int, int, int]:
    """第 8 条断言。返回 (①命中组数, ②命中组数, ③命中组数) —— 都是**含已裁定**的实数。"""
    zh_hits = _collisions([(_no_space(key), key) for key in sites])
    _check_collisions(
        zh_hits, ZH_NEAR_DUP_WAIVERS, "ZH_NEAR_DUP_WAIVERS",
        "同一句中文写成了两条 key（只差空白）", ZH_DUP_HARM,
        lambda _identity, key: sites[key]["where"], failures)

    # ⛔ ②只吃**字面量**英文侧：它比的是英文串本身，替身 en_key（`«itemCountEN»`）
    #    塞进来会凭空造出「同一个英文串挂着多条中文 key」的假撞点。
    literal_sites = [site for site in arg_sites if site["literal"]]
    where: dict[tuple[str, str], list[str]] = {}
    for site in literal_sites:
        where.setdefault((site["en_key"], site["key"]), []).append(f"{site['file']}:{site['line']}")
    en_hits = _collisions([(site["en_key"], site["key"]) for site in literal_sites])
    _check_collisions(
        en_hits, EN_POLYSEMY_WAIVERS, "EN_POLYSEMY_WAIVERS",
        "同一个英文串挂着多条中文 key", EN_POLYSEMY_HARM,
        lambda en, key: ", ".join(where[(en, key)][:3]), failures)

    # ③ 与②**方向翻过来**：按中文 key 分组，看它挂着几个英文串。
    # ⚠️ 数据面比②宽一格：③ 连英文侧非字面量的调用点也吃（`surrogate_en_key` 给的替身），
    #    因为③的分组身份是中文 key、全部调用点都有 —— 缺的只是成员名字。
    # ⚠️ 两张裁定表合起来喂给 `_check_collisions` —— OPEN 的那几条也必须挡住「成员漂移」
    #    与「撞点没了」，否则登记完就等于永久静音。区别只在**打印**：OPEN 每轮单独报一行。
    zh_poly_where: dict[tuple[str, str], list[str]] = {}
    for site in arg_sites:
        zh_poly_where.setdefault((site["key"], site["en_key"]), []).append(
            f"{site['file']}:{site['line']}")
    zh_poly_hits = _collisions([(site["key"], site["en_key"]) for site in arg_sites])
    _check_collisions(
        zh_poly_hits, ZH_POLYSEMY_WAIVERS | ZH_POLYSEMY_OPEN,
        "ZH_POLYSEMY_WAIVERS（真无害）/ ZH_POLYSEMY_OPEN（真缺陷、待拆 key）",
        "同一条中文 key 挂着多个英文串", ZH_POLYSEMY_HARM,
        lambda key, en: ", ".join(zh_poly_where[(key, en)][:3]), failures)
    return len(zh_hits), len(en_hits), len(zh_poly_hits)


def selftest_reverse_naming(failures: list) -> int:
    """判据自检。返回跑过的样本数。

    第 8 条今天在仓库上全绿（命中的每一组都已裁定成豁免）—— 一道从没见过红的门与一道
    坏掉的门长得一模一样。所以每次体检都拿几份小样本把判据自己走一遍；判据坏了就把
    **体检本身**判红，⛔ 不许在「结果不可信」的情况下出绿灯。
    """
    broken: list[str] = []

    # ① 只差一个空格的两条中文 key 必须撞上，第三条（真的不一样）不许跟进来。
    zh = _collisions([(_no_space(k), k)
                      for k in ("%@ 年的回顾好了", "%@年的回顾好了", "回顾好了")])
    if set(zh) != {"%@年的回顾好了"} or set(zh.get("%@年的回顾好了", ())) != {
            "%@ 年的回顾好了", "%@年的回顾好了"}:
        broken.append(f"① 空白归一化认不出「只差一个空格」了：{zh}")

    # ② 同一个英文串下的两条中文 key 必须撞上，只有一条 key 的英文串不许算命中。
    sample = [{"file": "A.swift", "line": 1, "key": "确定", "en_key": "Done"},
              {"file": "B.swift", "line": 2, "key": "完成", "en_key": "Done"},
              {"file": "C.swift", "line": 3, "key": "取消", "en_key": "Cancel"}]
    en = _collisions([(s["en_key"], s["key"]) for s in sample])
    if set(en) != {"Done"} or set(en.get("Done", ())) != {"确定", "完成"}:
        broken.append(f"② 反向分组认不出「一个英文串两条中文 key」了：{en}")

    # ③ 同一条中文 key 下的两个英文串必须撞上，只挂一个英文串的中文 key 不许算命中。
    # ⚠️ 与②**同一份数据、方向翻过来**：②那三条样本里 `确定`/`完成` 各只挂一个英文串 ⇒
    #    在③里必须一条都不命中。这一对正是「一个方向红、一个方向哑」的最小复现。
    poly_sample = [{"file": "A.swift", "line": 1, "key": "关闭", "en_key": "Close"},
                   {"file": "B.swift", "line": 2, "key": "关闭", "en_key": "Turn off"},
                   {"file": "C.swift", "line": 3, "key": "取消", "en_key": "Cancel"}]
    poly = _collisions([(s["key"], s["en_key"]) for s in poly_sample])
    if set(poly) != {"关闭"} or set(poly.get("关闭", ())) != {"Close", "Turn off"}:
        broken.append(f"③ 正向分组认不出「一条中文 key 两个英文串」了：{poly}")
    if _collisions([(s["key"], s["en_key"]) for s in sample]):
        broken.append("③ 把②的样本（每条中文 key 只挂一个英文串）也算成命中了")

    # ③b 替身 en_key（③ 比 ② 多吃的那一层）。这段判据 2026-08-25 才写，而它一旦
    #     悄悄退回 None，③ 的射程会从 1305 缩回 1272，**报出来的组数一个不变**
    #     —— 缩水完全静默，正是这份自检存在的理由。
    surrogate_cases = (
        # 三元、两支都是字面量 → 取 other 支的模板（单数那支是特例）。
        ('count == 1 ? "1 item" : "\\(count) items"', "%@ items"),
        # 调用 → 符号名。带不带类型前缀都要认得出同一个名字，否则同一族会被拆成两组。
        ("Self.itemCountEN(n)", "«itemCountEN»"),
        # ⚠️ 夹具输入是任意串（测的是解析器），但用活符号名免得下一个 grep 旧名的人迷路：
        # hiddenCategoryCountEN 已于 2026-08-25 批八与 hiddenMerchantCountEN 合并成 hiddenCountEN。
        ("SmartSettingsView.hiddenCountEN(count)", "«hiddenCountEN»"),
        # 单个字面量走正路（第 6 条要比它的插值），⛔ 不许在这里造替身。
        ('"1 item"', None),
        # 拼接：模板不完整，宁可看不见也别造一个会漂的名字。
        ('"Update " + tail', None),
    )
    for expr, want in surrogate_cases:
        got = surrogate_en_key(expr)
        if got != want:
            broken.append(f"③b 替身 en_key 认错了 `{expr}`：期望 {want!r}，实得 {got!r}")

    # ④～⑦ 裁定表的四种行为：没登记 = 红；登记对了 = 绿；成员漂移 = 红；撞点没了 = 红。
    def run(hits, waivers) -> int:
        box: list[str] = []
        _check_collisions(hits, waivers, "样本表", "样本撞点", "样本危害",
                          lambda _i, _m: "样本", box)
        return len(box)

    exact = {"Done": (("完成", "确定"), "样本：合法多义")}
    drifted = {"Done": (("确定",), "样本：只登记了一个成员")}
    waiver_cases = ((1, run(en, {}), "④ 没登记裁定的撞点没被判红"),
                    (0, run(en, exact), "⑤ 登记了豁免的撞点还在红"),
                    (1, run(en, drifted), "⑥ 裁定的成员名单漂移了却没报出来"),
                    (1, run({}, exact), "⑦ 撞点已经没了的陈旧裁定没报出来"))
    for want, got, what in waiver_cases:
        if got != want:
            broken.append(f"{what}（期望 {want} 条，实得 {got} 条）")

    # ⑧ 文件头那句「③ 是 N 组豁免 + M 组已登记的真缺陷」必须与两张表的实数逐位相等。
    # ⚠️ 这两个数**每轮都由 `len()` 现算并印在 stdout 上**，而文件头那句是全文件唯一
    #    硬编码它们的散文 —— 一旦分家，屏幕与文件头当场打架却没人吭声。实测就发生过：
    #    批九 `c4c9c75` 把 `ZH_POLYSEMY_OPEN["关闭"]` 结清删掉（commit message 里
    #    减员与墓碑都写了），只漏了头段这一个数，本门照旧 exit 0。
    # ⛔ 别改成「不写数、只说以屏幕为准」：这句话的用处正是让**打开文件的人**（docstring
    #    不上屏，只有读源码的人看得到）一眼知道第 8 条的绿建立在多少条在办账上。
    #    把数留下 + 焊一条断言，比把数删掉更符合本仓「注释里的数字必须是屏幕上的数字」。
    # ⚠️ 正则贴着那一行的字面写。改那句话的措辞时这条断言会红 —— 那是**对的**：
    #    它逼你顺手把数也核一遍。
    doc = __doc__ or ""
    m = re.search(r"③ 是 (\d+) 组豁免 \+ (\d+) 组已登记的真缺陷", doc)
    if m is None:
        broken.append("⑧ 文件头那句「③ 是 N 组豁免 + M 组已登记的真缺陷」找不到了 —— "
                      "改措辞了就顺手把这条断言的正则一起改，⛔ 别让它变成一句没人查的话")
    else:
        said = (int(m.group(1)), int(m.group(2)))
        real = (len(ZH_POLYSEMY_WAIVERS), len(ZH_POLYSEMY_OPEN))
        if said != real:
            broken.append(
                f"⑧ 文件头说「{said[0]} 组豁免 + {said[1]} 组已登记的真缺陷」，"
                f"两张表的实数是 {real[0]} / {real[1]} —— "
                f"改表没跟文件头（或反过来）。本轮 stdout 印的是实数，两者已经打架")

    if broken:
        failures.append("第 8 条断言的**判据自检**没通过 —— 体检结果不可信：\n"
                        + "\n".join(broken))
    # ①②③ 三条分组判据 + ③b 的替身样本 + 裁定表的四种行为 + ⑧ 文件头口径
    return 3 + len(surrogate_cases) + len(waiver_cases) + 1


def _skip_space(src: str, i: int) -> int:
    while i < len(src) and src[i] in " \t\n":
        i += 1
    return i


def main() -> int:
    ap = argparse.ArgumentParser(description="六语言译文体检")
    ap.add_argument("--missing", metavar="LANG", choices=LANGUAGES,
                    help=f"不体检，只把这种语言（{'/'.join(LANGUAGES)}）缺的 key "
                         "打成待译 JSON（补译时用）")
    args = ap.parse_args()

    problems: list[str] = []
    sites, dynamic, arg_sites = extract_sources(problems)
    if problems:
        print("✗ 源码抽取阶段就出错了（抽不干净 = 体检结果不可信）：")
        report(problems)
        return 1

    if args.missing:
        table = parse_generated(problems)[args.missing]
        out = {k: "" for k in sorted(set(sites) - set(table))}
        json.dump(out, sys.stdout, ensure_ascii=False, indent=1)
        print()
        return 0

    generated = parse_generated(problems)
    json_tables = load_json_tables(problems)

    print(f"· 源码：{', '.join(SOURCE_DIRS)}  →  {len(sites)} 个 key，"
          f"{sum(s['sites'] for s in sites.values())} 个调用点")
    print(f"· 其中需要单复数（英文侧按数量算）：{sum(1 for s in sites.values() if s['plural'])} 个")
    print(f"· 动态调用点（L(zh:en:)，两侧都是运行时 String，静态抽不出 key）：{len(dynamic)} 处")
    print(f"· 其中手写登记进表的中文串：{len(DYNAMIC_KEYS)} 条"
          f"（另有 {len(DYNAMIC_PARKED)} 条登记为「今天查不到」，故意不进表）")
    print(f"· 译文表：{GENERATED.relative_to(ROOT)}")

    # 生成产物必须与 translations/*.json 一致 —— 否则下面全套体检查的是一张过期的表。
    for lang in LANGUAGES:
        want = {k: v for k, v in json_tables[lang].items() if k in sites}
        if want != generated[lang]:
            only_json = sorted(set(want) - set(generated[lang]))
            only_gen = sorted(set(generated[lang]) - set(want))
            diff = [k for k in set(want) & set(generated[lang]) if want[k] != generated[lang][k]]
            problems.append(
                f"[{lang}] 生成产物与 translations/{lang}.part*.json 不一致"
                f"（JSON 独有 {len(only_json)}、产物独有 {len(only_gen)}、同 key 不同译文 {len(diff)}）"
                "\n      改完 JSON 没重跑 `python3 scripts/gen-translations.py`，"
                "或者重跑了但它自己那层校验拦下来没写出（先看它的报错）。"
                "\n      编进二进制的是产物，JSON 再漂亮也没生效。")

    failures: list[str] = list(problems)
    # 手写那张复数表也会烂：文案改一个字，它就再也对不上任何 key，而「多要一条复数」
    # 与「少要一条复数」都是静默的（前者把对的译文判红，后者放过「1 autres écritures」）。
    stale_plurals = sorted(set(BARE_COUNT_PLURALS) - set(sites))
    if stale_plurals:
        failures.append(
            f"BARE_COUNT_PLURALS 里有 {len(stale_plurals)} 条已经不是源码里的 key 了"
            "（文案改过 / 调用点删了）—— 跟着改或删掉它：\n"
            + "\n".join(f"· {short(k)}" for k in stale_plurals))
    check(sites, generated, failures)
    checked, waived = check_arg_symmetry(arg_sites, failures)
    print(f"· 中英两侧插值逐位比对：{checked} 个调用点，{waived} 处已登记豁免")
    pairs, skipped = check_audit_text_pairs(failures, failures)
    print(f"· 同一条纪律在数据模型里（AuditText 的 reasonZH/reasonEN、evidenceZH/evidenceEN）："
          f"{pairs} 个构造点，{skipped} 处静态比不了（三元/局部变量，由单测在运行时兜）")
    addr_scanned, addr_waived = check_address_register(generated, failures)
    addr_cases = selftest_address_register(failures)
    print(f"· 称呼档位（第 9 条，de=du / fr=vous / es=tú / pt=você）：{addr_scanned} 条译文串，"
          f"{addr_waived} 处已登记豁免；判据自检 {addr_cases} 例"
          "\n  ⚠️ 只认明确标记，看不见葡语裸祈使（`liga`/`tenta` 与第三人称陈述式同形）——"
          "复核靠四语横切，拿 es 当判据机")
    rec_keys, rec_scanned = check_recurring_surface_name(generated, failures)
    rec_cases = selftest_recurring_surface_name(failures)
    print(f"· 周期账界面名（第 10 条，⛔ 不许译成「订阅」）：射程 {rec_keys} 个中文 key、"
          f"{rec_scanned} 条译文串，命中即红；判据自检 {rec_cases} 例"
          "\n  ⚠️ 看不见德语复合词尾的 -abo；不管选词（批准名词交给上架后母语校对）")
    fr_scanned, fr_nbsp = check_fr_punct_spacing(generated, failures)
    fr_cases = selftest_fr_punct_spacing(failures)
    print(f"· 法语标点前不折行空格（第 11 条，: ; ! ? 前只许 U+00A0 / U+202F）：{fr_scanned} 条 fr 译文串，"
          f"标点前已是不折行空格 {fr_nbsp} 处，普通空格命中即红；判据自检 {fr_cases} 例")
    cases = selftest_reverse_naming(failures)
    zh_dups, en_dups, zh_poly = check_reverse_naming(sites, arg_sites, failures)
    # ⚠️ 三条的**分母各不相同**，一律印出来：光印组数的话，那个数会被读成对全部调用点的
    #    结论，而②③其实各自只看得见一部分（射程写在文件头第 8 条那段）。
    en_face = sum(1 for site in arg_sites if site["literal"])
    print(f"· 反方向（第 8 条）：只差空白的中文 key {zh_dups} 组"
          f"（{len(ZH_NEAR_DUP_WAIVERS)} 组已登记豁免）／分母 {len(sites)} 个 key；"
          f"\n  同一英文串挂多条中文 key {en_dups} 组（{len(EN_POLYSEMY_WAIVERS)} 组已登记豁免）"
          f"／分母 {en_face} 个字面量英文侧调用点；"
          f"\n  同一中文 key 挂多个英文串 {zh_poly} 组"
          f"（{len(ZH_POLYSEMY_WAIVERS)} 组已裁定无害、"
          f"{len(ZH_POLYSEMY_OPEN)} 组已登记为真缺陷）"
          f"／分母 {len(arg_sites)} 个调用点（含 {len(arg_sites) - en_face} 处替身 en_key）；"
          f"\n  判据自检 {cases} 例")
    if ZH_POLYSEMY_OPEN:
        # ⛔ 这几条**不是豁免**：它们是「已裁定为真缺陷、修法已写下、这一轮没动」。
        #    每轮单独打印，免得混进那一大串「全部通过」里再也没人看见。
        print(f"  ⚠️ 待拆中文 key（ZH_POLYSEMY_OPEN，{len(ZH_POLYSEMY_OPEN)} 组，"
              f"⛔ 不是豁免）：{'、'.join(short(k, 18) for k in sorted(ZH_POLYSEMY_OPEN))}")
        print("     每一条的修法都写在 scripts/check-translations.py 那张表的理由行上"
              "（都要改调用点 + 补四语译文）。")

    for lang in LANGUAGES:
        n = len(generated[lang])
        print(f"  {lang}: {n}/{len(sites)}")

    if failures:
        print("\n✗ 译文体检不通过：")
        report(failures)
        print(f"\n  共 {len(failures)} 处。译文类的修 translations/*.json 后重跑 "
              "`python3 scripts/gen-translations.py`，再跑本脚本；"
              "\n  「中英两侧插值表达式不一样」那类的修**调用点**，改译文没用。")
        return 1

    print(f"\n✓ 四种语言各 {len(sites)} 条，一条不缺、一条不多；%@ 个数、单复数结构、"
          "无汉字残留、中英两侧插值逐位一致、"
          "反方向三条（只差空白的中文 key / 同一英文串多条中文 key / 同一中文 key 多个英文串）"
          "无未裁定的撞点、称呼档位无未裁定的混档、周期账界面名没被译成「订阅」、"
          "法语标点前没有会折行的空格 —— 全部通过")
    return 0


if __name__ == "__main__":
    sys.exit(main())
