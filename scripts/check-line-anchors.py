#!/usr/bin/env python3
r"""跨文件行号锚点检查 —— 「明天又有人在注释里写一个 `X.swift:123`」这一族的机检读者。

## 它挡的那件事

本仓的碑文里到处是 `文件.swift:行号` 这样的锚点。**它们出仓门就开始烂** ——
锚点自己一个字没改，被指的那份文件长了几行，那句话就从此指着一句不相干的代码。
PROJECT.md §7-90 逐条实读过一批，并立了常设裁定：
**⛔⛔ 不许再群体重算 —— 只在改到那句话时顺手把它改成符号名。**
陈账 M 又补了一条通则：碑文面**按定义不会归零**（每修一批就新长出一批），
⇒ **收敛判定看行为面，⛔ 别等碑文面归零**。

那两条裁定合起来只留下一个可执行形态，也就是本脚本：
**存量放着不动，门只管增量 —— 谁今天新写一个跨文件行号锚，谁当场变红。**

⚠️⚠️ **这道门抓的是「新写的锚」，⛔ 不是「旧锚变陈」**。这两件事必须分清，
否则它会变成一道每次行号漂移都响、然后被所有人关掉的假门：
  · 被指的文件长了 40 行、锚点从此指偏 —— 锚点**文本一个字节没变** ⇒ **本门不响**（刻意）。
    那是 §7-90 常设裁定管的事，不是这道门的事。
  · 有人今天新写一句 `见 Foo.swift:123` —— 存量清单里没有这一条 ⇒ **当场红**。
  · 有人把 `ReviewView.swift:190` 手工改成 `:193`（= §7-90 明令禁止的「群体重算」）
    —— 锚点文本变了，旧的那条从清单里消失、新的那条清单里没有 ⇒ **红两次**。
    ⭐ 这是**刻意**的：这道门顺带就是 §7-90 那条「不许群体重算」的可执行读者。
  · 有人按 §7-90 的授权把锚点改成**符号名**（唯一被祝福的动作）——
    旧那条从清单里消失、没有新增 ⇒ 红一次，报文只有一句「跑 `--prune`」。
    ⛔ 这一条**必须**红，不能降级成告警：清单一旦允许「悄悄少一条」，
    它就成了一张空头支票 —— 那条锚点明天原样长回来时没有人会知道
    （这是本仓 `EXEMPT_PREMISES` 那条立表规矩的第 N 个实例：
    「一句没人查的绊线，和没写是一样的」）。

## 判据

**红 = 四个 target 目录的 `.swift` **注释文本**里出现一次跨文件锚点 `X.swift:N`，
而它既不在存量清单里、也不在 `EXEMPT` 里。**

「跨文件锚点」= `ANCHOR` 认的这个形状：可选路径前缀 + `<名>.swift` + `:` + 行号，
行号允许区间与并列（`:1178-1204`、`:1650/1688` 都是**一条**锚点，⛔ 不拆开数）。
⚠️ **同文件锚点（裸 `:1234`，不写文件名）刻意不在判据里** —— §7-90 说的是**跨文件**那一族，
而裸行号在本仓极其高频（一句话里指自己下面三行）。放开它等于把这道门淹成假阳堆。
实测：四个 target 目录里今天写出自己文件名的锚点 **0 处**（`--census` 末尾那行印的就是它）。

**范围**：`finance/` + `PayLogWidget/` + `financeTests/`（`PayLogNotificationContent/` 2026-11-09 删了）
（`ROOTS`，就是 CLAUDE.md「下次改任何全局文案，枚举口径必须含四个 target 目录」那四个）。
⚠️ `financeUITests/` **不在射程内**（那条口径只列到四个），但**锚点指向哪里不受限制** ——
指进 `financeUITests/` 的锚点照样被抓（今天存量里就有 2 条）。
⚠️ `scripts/` / `PROJECT.md` / `docs/` 同样不在射程内：那几处的锚点归人工，
⛔ 别顺手把 ROOTS 放开 —— PROJECT.md §7 本身就是一张按约定**必须带 `文件:行号`** 的清单
（CLAUDE.md「发现新 bug → §7 追加，**必须带 `文件:行号`**」），放开会与那条约定当场打架。

## 存量怎么固化：一份**只能变小**的清单，⛔ 不是 git 对比

存量在 `scripts/line-anchors-baseline.txt`（一行一条：`条数 <TAB> 文件 <TAB> 锚点`）。

⛔ **刻意不用 `git diff <基线 commit>`**，三条理由都不是风格问题：
  ① git 对比要挑一个基线 commit，而那个 commit 号**自己就是一个会烂的锚点** ——
     本文件正在挡的就是这一族；
  ② 注释整段位移（本仓的日常：`TransactionListView.swift` 一批加 482 行）会让 diff
     把**一个字没改**的碑文报成「新增」⇒ 那正是上面点名要避开的「每次漂移都响」；
  ③ 机检得能在 `git archive` 出的**无 .git 的树**上跑（本仓全部先红后绿探针都是这么跑的）。
⇒ 清单键 = `(所在文件, 锚点文本)`，**不含锚点所在的行号** —— 碑文在文件里上下漂多少行都不影响。

⭐⭐ **`--prune` 只会让清单变小，永远不会变大**（这是本文件最重要的一条安全性质）：
它把每条的条数收到今天实测的条数、删掉归零的条目，**⛔ 从不新增任何键**。
⇒ 「新写一个锚点 → 红了 → 跑一下 `--prune` 就绿」这条捷径**结构性地不存在**。
⛔ 别给它加一个 `--update-baseline`：那一刀下去这道门当天就废了。
（同 `check-month-period.py` 那句「⛔ 别只把数字改大就走 —— 那正好是这条判据要挡的动作」。）

## 豁免表的姿势（照 `check-month-period.py` / `check-capability-registry.py`）

`EXEMPT` 是**显式清单 + 每条 `(条数, 理由)`**，键是 `<相对路径>::<锚点文本>`。
按 §7-90 的规格，**它只放一种东西：含「原实现」/「原注释」字样的历史留档** ——
那种锚点指的是一段**已经不存在的**代码/注释，它天生不该被「改成符号名」，
因为根本没有符号可指；把行号写在那儿正是留档本身的内容。

三条反向判据（前两条逐字照 `check-month-period.py`，第三条是本文件的规格要求）：
  ① **假名单**：一条豁免必须真的挡下了至少一次检出。挡不下 ⇒ 红。
     下一个人会照着它做判断，以为那条锚点被这道门看过并放行了。
  ② **登记数**：值里那个整数就是「这条键允许摊在几处上」，多了少了都红。
     键的粒度只到「文件 × 锚点文本」，同一份文件里同一条锚点写两次会塌成同一个键 ——
     少了这条判据，第 N+1 次抄同一个锚点就一个字都不报。
  ③ **前提**（规格里那句「只放含『原实现 / 原注释』字样的历史留档」的可执行读者）：
     锚点**所在的那一整段连续注释块**里必须真的出现「原实现」或「原注释」。
     ⚠️ 判的是**注释块**不是**那一行** —— 碑文重排版（把一句话折成两行）不许假红；
     也不是**整份文件**（那样文件里别处的「原实现」会把这条豁免白送出去）。
     ⛔ 这一条是本表存在的全部理由：没有它，`EXEMPT` 就是一张「谁都能往里加一行」的白名单。

## ⛔⛔ 能力边界，⛔ 别装作覆盖了（逐条实测，都留在假阴侧）

  · **字符串里的锚点看不见**：`code_lines` 那条同款口径 —— 行内 `//` 只在它之前
    没有引号时才当注释切（否则 `"https://…"` 会把行截断）。代价是「字符串之后的
    行尾注释」里的锚点漏掉。实测四个 target 目录今天 **0 处**这种写法。
  · **锚点被字符串拼出来**（`"Foo.swift" + ":\(n)"`）—— 子串判据到不了，同 `check-month-period.py`
    那条「拆成两行的 fluent 调用看不见」的免修理由：原理上到不了，⛔ 别硬上。
  · **锚点跨行折断**（`Foo.swift:` 在行末、`123` 在下一行）—— 逐行匹配到不了。
    实测今天 0 处，且这种写法本身就读不通。
  · **同一条锚点在同一份文件里出现多次**时，配额按**行序**发给靠前的那几处，
    报出来的是多出来的那几处。⛔ 别读成「就是那一行错了」——
    键的粒度是「文件 × 锚点文本」，报的是**这一份文件里这条锚点多出来了几处**。

## 实数（2026-08-25 落地当天在 `HEAD=85718fb` + 本批两个新文件的树上量的）

四个 target 目录 **212 份 `.swift`**，跨文件锚点 **62 处**，散在 **38 份**文件里
（`finance/` 56 · `PayLogNotificationContent/` 1 · `financeTests/` 5 · `PayLogWidget/` **0**）；
按「文件 × 锚点文本」去重是 **59 个键**（只看锚点文本则是 **53 条**互不相同的）。
其中 **3 处**进 `EXEMPT`（含「原实现 / 原注释」字样的历史留档，摊在 **2 个键**上），
其余 **59 处**进存量清单 —— 清单 **57 行**（两条键各摊 2 处）。
⚠️ 同文件锚点（写出自己文件名的那种）**0 处** —— 本仓指自己一律写裸 `:1234`，不写文件名。
⚠️ 从仓根跑与从 `/` 跑**逐字相同**（默认根由 `__file__` 定），退出码都是 **0**。
⚠️ 这 62 处**是存量不是违规**：§7-90 立案时逐条实读过其中一批，常设裁定是「⛔ 不许群体重算」。
⛔ 别把这个数当成「待办 62 件」—— 门管的是第 63 个。

## 先红后绿（**六族**探针 A–F，全部本机实跑过，可复跑）

  ⚠️ 除 E① / E② 外都是 `git archive HEAD` 出的干净树（`HEAD=85718fb`）+ 把本脚本与
  存量清单两个新文件拷进去（它们那一刻还没进 commit），再 `--root` 指过去。

  A. **最像真事的那个**：往 `finance/Services/` 扔一个新文件 `ProbeAnchor.swift`，
     注释里写一句 `// 幂等守卫的口径见 TransactionManager.swift:1234。`
     → **exit 1**，报「`finance/Services/ProbeAnchor.swift:3` 新写了一个跨文件行号锚点：
     `TransactionManager.swift:1234`」，并把 §7-90 那条「改成符号名」的修法印出来。
     把那句改成符号名（`见 TransactionManager.saveOrRollback`）→ **exit 0**。
  B. **零假阳回归（这道门的立身之本）**：干净树 **exit 0**
     （`62 处全部有归属：存量 59 / 显式豁免 3`）；
     ⭐ 把 `finance/ContentView.swift` 整份**下移 40 行**（文件头插 40 行注释，
     该文件全部碑文的行号一起漂）→ **仍然 exit 0**，`--census` 除「锚点所在行号」那一列外
     **逐字相同**（实测比对，True）。⇒ 「旧锚变陈不许假红」这条钉住了。
  C. **手工改行号 = §7-90 明令禁止的动作**：把 `finance/CalendarView.swift` 里那条
     `Localization.swift:312` 改成 `Localization.swift:342`（把陈了的行号「修对」）
     → **exit 1**，**同时报两条**：「新写了一个跨文件行号锚点 `Localization.swift:342`」
     与「存量清单里这一条今天在源码里一处都找不到了：`Localization.swift:312`」。
     ⇒ 这道门顺带就是那条常设裁定的可执行读者。
  D. **豁免的三条反向判据**（四棵树）：
     ① **假名单**：把 `financeTests/ReviewDigestTests.swift` 里那两处锚点改成符号名
        → **exit 1**，且**只有**假名单那条说话（那两处在 `EXEMPT` 里、不在存量清单里，
        所以不会再多报一条「清单里不见了」）；
     ② **登记数**：在同一份文件里**再抄一遍**那条锚点（2 处变 3 处）→ **exit 1**，
        报**两条**：多出来的那一处按行序判成「新写的锚点」，外加
        「这条豁免今天摊在 3 处上，表里登记的是 2 处」；
     ③ **前提**：把 `finance/Services/ReceiptOCR.swift` 那段留档里的「**原注释**」三个字
        改成「这里」（锚点一个字节没动）→ **exit 1**，报「这条豁免的**前提**不成立」
        并把出问题的那一处**当场量出来**（`…ReceiptOCR.swift:618`）。
     ⭐ ③ 的**阳性对照**（证明夹具是活的、病因就是那三个字、且判的是**块**不是**行**）：
        同样把锚点那一行的「原注释」改成「这里」，只把「原注释」挪到**同一注释块下面两行**
        → **exit 0** ⇒ 碑文重排版不许假红。
  E. **三道防假绿**：
     ① `--root /nonexistent-xyz` → ROOTS 硬失败、**exit 1**，四个目录逐个点名；
     ② 四个 ROOT 都在、每个里放一份**不含任何锚点**的 `.swift`
        → **exit 1**（「一处跨文件行号锚点都没扫到」）。
        ⚠️ 这一档得用**一份把 `EXEMPT` 清空的脚本副本**才跑得出来，也够不着真仓：
        `EXEMPT` 非空时「锚点全体消失」必然先让两条假名单说话，
        「0 处」是**被遮住的兜底** —— ⛔ 别因为「跑不出来」把它删了
        （同 `check-month-period.py` 的 D/E 之别，理由逐字相同）。
     ③ 默认根由 `__file__` 定：从仓根与从 `/` 跑输出逐字相同（上面「实数」那节）。
  F. **`--prune` 只减不增**（这道门唯一的写操作，必须两面都钉）：
     ① 按 §7-90 授权把 `finance/CurrencyBreakdownSheet.swift` 那条
        `ReviewView.swift:137` 改成符号名 → **exit 1**（「清单里这一条找不到了」）；
        跑 `--prune` → `57 条 → 56 条（删掉 1 条、收小 0 条）`，再跑 **exit 0**（61 处 / 存量 58）；
     ② **阳性对照（这一档必须有）**：在 A 那棵树（新写了一个锚点）上跑 `--prune`
        → `57 条 → 57 条（删掉 0 条、收小 0 条）`，清单文件**逐字节未变**，
        再跑照旧 **exit 1** ⇒ 「红了就 prune 一下」这条捷径结构性不存在。

用法（⚠️ 默认根由 `__file__` 定，**与 cwd 无关**，从哪个目录调都是同一个答案）：
    python3 scripts/check-line-anchors.py            # 退出码 0/1
    python3 scripts/check-line-anchors.py --census   # 打印全部锚点与它们的归属
    python3 scripts/check-line-anchors.py --prune    # 只把存量清单**收小**（⛔ 从不新增）
    python3 scripts/check-line-anchors.py --root DIR # 对着别的目录跑（复跑旧 commit 用）

## ⛔ 三道防假绿（照 `check-month-period.py` 那三条，理由逐字相同）

  ① 默认根 = `Path(__file__).resolve().parent.parent`，`--root` 也 `.resolve()` ——
     否则同一道门会因为调用者的 cwd 给出好几种结论；
  ② `ROOTS` 里任何一个目录不存在 ⇒ 立刻红，⛔ 不静默 `continue`；
  ③ **一处锚点都没扫到 ⇒ 视为配置错误，红**（探针 E②）。
另：成功那一行把量到的根印出来 —— 唯一能让「陈旧绿」现原形的低成本手段。
"""

import re
import sys
from pathlib import Path

# 现在还在的三个 target 目录（`PayLogNotificationContent/` 通知扩展 2026-11-09 `da2aba6a` 故意删了）。
ROOTS = ["finance", "PayLogWidget", "financeTests"]

BASELINE_NAME = "line-anchors-baseline.txt"

# ── 锚点记号 ──────────────────────────────────────────────────────────────
# `[可选路径/]<名>.swift:<行号>`，行号允许区间（`:1178-1204`）与并列（`:1650/1688`）。
# ⚠️ 区间与并列整个吃进 `line` 组 ⇒ 它们是**一条**锚点，⛔ 别拆成两条数。
# ⚠️ 前面那个负向后顾挡的是「已经被更长的路径吃掉一半」的情形。
ANCHOR = re.compile(
    r"(?<![\w/.-])"
    r"(?P<path>(?:[A-Za-z0-9_.+-]+/)*(?P<base>[A-Za-z0-9_+-]+)\.swift)"
    r":(?P<line>\d+(?:\s*[-–]\s*\d+)?(?:/\d+)*)"
)

# ── 豁免表 ───────────────────────────────────────────────────────────────
# 键 `<相对路径>::<锚点文本>`，值 `(条数, 理由)`。
# ⛔ 按 §7-90 的规格，这里**只放**含「原实现 / 原注释」字样的历史留档 ——
#    那种锚点指的是一段已经不存在的代码/注释，没有符号可以指，行号就是留档本身。
#    每一条都由 `PREMISE_WORDS` 当场验证（判据③），⛔ 不是一句没人查的话。
EXEMPT = {
    "finance/Services/ReceiptOCR.swift::DraftAudit.swift:1132": (
        1,
        "历史留档：这一整段写的就是「原注释写的是「见 DraftAudit.swift:1132」—— 行号是错的且已漂」。"
        "锚点是被留档的对象本身，⛔ 改对它等于把这段留档的内容删掉（§7-90 点名的两条假阳之一）。",
    ),
    "financeTests/ReviewDigestTests.swift::TransactionListView.swift:1178-1204": (
        2,
        "历史留档：`ReviewDigest` 是概览卡**原实现**的逐字搬迁，这两处指的是搬迁前那段代码的位置，"
        "用来交代「这份复刻是照着哪一段抄的」。⛔ 那段代码已经不在那儿了，没有符号名可以替代。",
    ),
}

# 判据③（前提）认的两个词 —— 规格逐字：「豁免表只放含『原实现 / 原注释』字样的历史留档」。
PREMISE_WORDS = ("原实现", "原注释")


def comment_segments(path):
    """把一份 `.swift` 切成 `[(行号, 注释文本)]`。⛔ 只回注释，不回代码。

    ⚠️ 行内 `//` 的口径逐字照 `check-month-period.code_lines`：只在 `//` 之前**没有引号**
    时才当注释切 —— `let u = "https://…"` 那种切掉会把一句代码当成注释读。
    代价是「字符串之后的行尾注释」漏掉（假阴侧，实测本仓 0 处含锚点）。
    ⚠️ 块注释 `/* … */` 认，且认 Swift 的**嵌套**块注释；块内的 `//` 与引号一律不再解释。
    """
    out = []
    depth = 0
    for lineno, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if depth > 0:
            seg, i = [], 0
            while i < len(raw):
                if raw.startswith("/*", i):
                    depth += 1
                    i += 2
                elif raw.startswith("*/", i):
                    depth -= 1
                    i += 2
                    if depth == 0:
                        break
                else:
                    seg.append(raw[i])
                    i += 1
            out.append((lineno, "".join(seg)))
            if depth > 0:
                continue
            raw = raw[i:]
        stripped = raw.strip()
        if stripped.startswith("//"):
            out.append((lineno, raw))
            continue
        if "/*" in raw:
            before, _, after = raw.partition("/*")
            if '"' not in before:
                depth = 1
                i, seg = 0, []
                while i < len(after):
                    if after.startswith("/*", i):
                        depth += 1
                        i += 2
                    elif after.startswith("*/", i):
                        depth -= 1
                        i += 2
                        if depth == 0:
                            break
                    else:
                        seg.append(after[i])
                        i += 1
                out.append((lineno, "".join(seg)))
                if depth > 0:
                    continue
                raw = after[i:]
                stripped = raw.strip()
        if "//" in raw:
            head, _, tail = raw.partition("//")
            if '"' not in head:
                out.append((lineno, tail))
    return out


def comment_block(segments, lineno):
    """锚点所在的那一整段**连续**注释块的全文（判据③的搜索射程）。

    ⚠️ 判的是注释块不是那一行 —— 碑文重排版（把一句话折成两行）不许假红（探针 D③ 的阳性对照）。
    ⛔ 也不是整份文件：文件里别处的「原实现」会把这条豁免白送出去。
    """
    index = {ln: i for i, (ln, _) in enumerate(segments)}
    if lineno not in index:
        return ""
    i = index[lineno]
    lo = i
    while lo > 0 and segments[lo - 1][0] == segments[lo][0] - 1:
        lo -= 1
    hi = i
    while hi + 1 < len(segments) and segments[hi + 1][0] == segments[hi][0] + 1:
        hi += 1
    return "\n".join(t for _, t in segments[lo:hi + 1])


def scan(root):
    """回 `(hits, missing)`。`hits` 是 `[(相对路径, 行号, 锚点文本, 自指?)]`，按文件 + 行序。"""
    missing = [b for b in ROOTS if not (root / b).is_dir()]
    if missing:
        return [], missing
    hits = []
    for base in ROOTS:
        for path in sorted((root / base).rglob("*.swift")):
            rel = path.relative_to(root).as_posix()
            segments = comment_segments(path)
            for lineno, text in segments:
                for m in ANCHOR.finditer(text):
                    hits.append((rel, lineno, m.group(0), m.group("base") == path.stem))
    return hits, missing


def read_baseline(path):
    """读存量清单 ⇒ `{(文件, 锚点): 条数}`。⚠️ 文件不在 = 空清单（那时**全体**锚点都是新增）。"""
    out = {}
    if not path.is_file():
        return out
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) != 3 or not parts[0].isdigit():
            continue
        out[(parts[1], parts[2])] = int(parts[0])
    return out


BASELINE_HEADER = """\
# 跨文件行号锚点的**存量清单** —— `scripts/check-line-anchors.py` 的输入。
#
# ⛔⛔ 这不是一张「允许写行号锚点」的白名单，是一份**存量快照**：
#     门只管增量，清单里这些是 §7-90 立案那天就在的，按常设裁定「⛔ 不许群体重算」放着。
# ⭐ 它**只能变小**：`--prune` 会把条数收到今天实测的数、删掉归零的条目，⛔ 从不新增任何键。
#     ⇒ 「新写一个锚点 → 红了 → 跑一下 --prune 就绿」这条捷径结构性地不存在。
# ⛔ 别手工往这里加行 —— 那是把这道门当天废掉的唯一方式。
#     真要放行一条**新**锚点，只有一条路：它得是含「原实现 / 原注释」字样的历史留档，
#     进脚本里的 `EXEMPT` 并写下理由（那条会被前提判据当场验证）。
#
# 每行：`条数 <TAB> 锚点所在文件 <TAB> 锚点文本`
# ⚠️ 键里**没有锚点所在的行号** —— 碑文在文件里上下漂多少行都不该惊动这道门。
"""


def write_baseline(path, counts):
    lines = [BASELINE_HEADER]
    for (rel, anchor), n in sorted(counts.items()):
        lines.append(f"{n}\t{rel}\t{anchor}\n")
    path.write_text("".join(lines), encoding="utf-8")


def main():
    args = sys.argv[1:]
    # ⛔ 默认根跟着**脚本自己**走，不跟着 cwd 走（同全仓另外 8 道 check-*.py）。
    root = Path(__file__).resolve().parent.parent
    if "--root" in args:
        root = Path(args[args.index("--root") + 1]).resolve()
    census = "--census" in args
    prune = "--prune" in args
    baseline_path = root / "scripts" / BASELINE_NAME

    hits, missing = scan(root)
    if missing:
        print(f"✗ 根目录不对：{root} 下没有 " + "、".join(f"{b}/" for b in missing))
        print("  这道门只在仓根形状下才有意义 —— 少一个 target 目录就是少一块覆盖，"
              "打出来的 ✓ 是假的。")
        print("  · 默认根由脚本位置决定，正常不该走到这里；")
        print("  · 若是 `--root` 回放旧 commit：那份树里必须同时有 "
              + "、".join(f"{b}/" for b in ROOTS) + "。")
        return 1

    cross = [h for h in hits if not h[3]]
    self_ref = [h for h in hits if h[3]]
    baseline = read_baseline(baseline_path)

    # ── 逐 (文件, 锚点) 发配额：先 EXEMPT、再存量清单，多出来的按行序判红 ──
    grouped = {}
    for rel, lineno, anchor, _ in cross:
        grouped.setdefault((rel, anchor), []).append(lineno)

    violations, verdicts = [], {}
    used_exempt, used_baseline = {}, {}
    for (rel, anchor), linenos in sorted(grouped.items()):
        linenos.sort()
        key = f"{rel}::{anchor}"
        ex_n = EXEMPT[key][0] if key in EXEMPT and isinstance(EXEMPT[key], tuple) \
            and len(EXEMPT[key]) == 2 and isinstance(EXEMPT[key][0], int) else 0
        base_n = baseline.get((rel, anchor), 0)
        if key in EXEMPT:
            used_exempt[key] = len(linenos)
        if (rel, anchor) in baseline:
            used_baseline[(rel, anchor)] = len(linenos)
        for i, lineno in enumerate(linenos):
            if i < ex_n:
                verdicts[(rel, lineno, anchor)] = "豁免"
            elif i < ex_n + base_n:
                verdicts[(rel, lineno, anchor)] = "存量"
            else:
                verdicts[(rel, lineno, anchor)] = "✗"
                violations.append((rel, lineno, anchor))

    # ── 存量清单的反向判据：清单里有、源码里没了（或少了） ──
    baseline_gone, baseline_shrunk = [], []
    for (rel, anchor), n in sorted(baseline.items()):
        actual = len(grouped.get((rel, anchor), []))
        key = f"{rel}::{anchor}"
        ex_n = EXEMPT[key][0] if key in EXEMPT and isinstance(EXEMPT[key], tuple) else 0
        room = max(actual - (ex_n if isinstance(ex_n, int) else 0), 0)
        if room == 0:
            baseline_gone.append((rel, anchor, n))
        elif room < n:
            baseline_shrunk.append((rel, anchor, n, room))

    # ── 豁免表的三条反向判据 ──
    malformed = [k for k, v in EXEMPT.items()
                 if not (isinstance(v, tuple) and len(v) == 2 and isinstance(v[0], int))]
    stale = [k for k in EXEMPT if k not in malformed and k not in used_exempt]
    miscount = [(k, used_exempt[k], EXEMPT[k][0]) for k in EXEMPT
                if k not in malformed and k in used_exempt and used_exempt[k] != EXEMPT[k][0]]
    broken = []
    segcache = {}
    for key in EXEMPT:
        if key in malformed or key not in used_exempt:
            continue
        rel, anchor = key.split("::", 1)
        path = root / rel
        if rel not in segcache:
            segcache[rel] = comment_segments(path)
        bad = []
        for lineno in grouped.get((rel, anchor), []):
            block = comment_block(segcache[rel], lineno)
            if not any(w in block for w in PREMISE_WORDS):
                bad.append(lineno)
        if bad:
            broken.append((key, bad))

    if prune:
        pruned = {}
        for (rel, anchor), n in baseline.items():
            actual = len(grouped.get((rel, anchor), []))
            key = f"{rel}::{anchor}"
            ex_n = EXEMPT[key][0] if key in EXEMPT and isinstance(EXEMPT[key], tuple) \
                and isinstance(EXEMPT[key][0], int) else 0
            room = max(actual - ex_n, 0)
            keep = min(n, room)
            if keep > 0:
                pruned[(rel, anchor)] = keep
        removed = len(baseline) - len(pruned)
        shrunk = sum(1 for k, v in pruned.items() if v != baseline[k])
        write_baseline(baseline_path, pruned)
        print(f"✓ 存量清单已收小：{len(baseline)} 条 → {len(pruned)} 条"
              f"（删掉 {removed} 条、收小 {shrunk} 条）：{baseline_path}")
        print("  ⛔ `--prune` **从不新增**任何键 —— 上面那些违规（如果有）一条都没被它放行，"
              "再跑一次本门就知道。")
        return 0

    if census:
        print(f"跨文件行号锚点共 {len(cross)} 处（根：{root}）：")
        for rel, lineno, anchor, _ in cross:
            print(f"  [{verdicts[(rel, lineno, anchor)]:>4}] {rel}:{lineno}  → {anchor}")
        print(f"\n存量清单 {len(baseline)} 条：{baseline_path}")
        print(f"显式豁免 {len(EXEMPT)} 条（只收含「"
              + " / ".join(PREMISE_WORDS) + "」字样的历史留档）：")
        for key, value in EXEMPT.items():
            # ⚠️ 容忍形状不对的表项（`malformed` 会点名报它）—— `--census` 是用来查现状的，
            #    ⛔ 不该在这里崩掉，那样最需要它的那一刻反而看不到东西。
            expected, why = (value if isinstance(value, tuple) and len(value) == 2
                             else ("?", value))
            print(f"  · {key}  —— 登记 {expected} 处 / 今天 {used_exempt.get(key, 0)} 处")
            print(f"      {why}")
        print(f"\n⚠️ 同文件锚点（写出自己文件名的那种）{len(self_ref)} 处 —— "
              "⛔ 不在判据内，只数（理由见文件头「判据」那节）。")

    if violations or baseline_gone or baseline_shrunk or stale or miscount or malformed or broken:
        for rel, lineno, anchor in violations:
            print(f"✗ {rel}:{lineno} 新写了一个跨文件行号锚点：`{anchor}`")
            print("    → 行号出仓门就开始烂（PROJECT.md §7-90 逐条实读过一批，"
                  "陈账 M 实证「每修一批就新长出一批」）。")
            print("    → 改成**符号名**：`见 TransactionManager.saveOrRollback`、"
                  "`见 ReviewView 的 .close 钮` —— 符号名重构会跟着改，行号不会。")
            print("    ⛔ 别把它写进存量清单：那张表是 §7-90 立案那天的快照，只减不增"
                  "（`--prune` 结构上不会新增任何键）。")
            print("    ⚠️ 真要留一条行号（指的是一段**已经不存在**的代码/注释）："
                  "把话写成含「" + " / ".join(PREMISE_WORDS)
                  + "」字样的历史留档，并进本脚本 `EXEMPT` 写下理由。")
        for rel, anchor, n in baseline_gone:
            print(f"✗ 存量清单里这一条今天在源码里一处都找不到了：{rel} → `{anchor}`（登记 {n} 处）")
            print("    → 若你刚按 §7-90 的授权把它改成了符号名：✅ 那正是被祝福的动作，"
                  "跑一次 `python3 scripts/check-line-anchors.py --prune` 把清单收小就行。")
            print("    ⛔ 若你是把行号「改对」了（`:190` → `:193`）：那是 §7-90 明令禁止的"
                  "群体重算 —— 上面多半还有一条「新写了一个锚点」在报同一句话。")
            print("    ⛔ 清单不许留一条挡不下任何检出的旧账：留着它，"
                  "这条锚点明天原样长回来时没有人会知道。")
        for rel, anchor, n, actual in baseline_shrunk:
            print(f"✗ 存量清单登记 {n} 处，今天只剩 {actual} 处：{rel} → `{anchor}`")
            print("    → 同上：改成符号名了就跑 `--prune`；⛔ 别让清单留着用不掉的额度。")
        for key in malformed:
            print(f"✗ `EXEMPT` 里这一条的值不是 `(条数, 理由)`：{key}")
            print("    → 写成 `\"键\": (1, \"理由…\")`。⛔ 形状不对时登记数与前提判据整条闭嘴，"
                  "别让它带着一个错的期望值瞎报。")
        for key in stale:
            print(f"✗ 豁免表里这一条没挡下任何检出，它已经是一份假名单：{key}")
            print("    → 那条锚点已经被删掉 / 改写 / 改成符号名了。核实后把这一行删掉。")
            print("    ⚠️ 若是 `--root` 回放旧 commit：这张表描述的是**今天**的源码，"
                  "回放时它整体失配是正常的，看上面那几行违规就够了。")
        for key, actual, expected in miscount:
            print(f"✗ 这条豁免今天摊在 {actual} 处上，表里登记的是 {expected} 处：{key}")
            print("    → 键的粒度只到「文件 × 锚点文本」，同一份文件里再抄一遍同一条锚点"
                  "会**静默继承**这条免罪符 —— 而这道门的立身之本正是「挡的是第 N+1 个」。")
            print(f"    → 核实新那几处确实也是历史留档之后，再把登记数改成 {actual}。")
            print("    ⛔ 别只把数字改大就走 —— 那正好是这条判据要挡的动作。")
        for key, bad in broken:
            rel = key.split("::", 1)[0]
            where = "、".join(f"{rel}:{ln}" for ln in bad)
            print(f"✗ 这条豁免的**前提**不成立，它现在是一句假话：{key}")
            print("    → 规格只允许这张表放**含「" + " / ".join(PREMISE_WORDS)
                  + "」字样的历史留档**，而这几处锚点所在的注释块里这两个词一个都没有：" + where)
            print("    → 二选一：把话写清楚（说明它指的是一段**已经不存在**的代码/注释），"
                  "或者删掉这条豁免、把锚点改成符号名。")
            print("    ⛔ 别把前提写软（「历史原因」那种）—— 那是把一件真承重的事降级成免责声明。")
        return 1

    # ⛔ 一处锚点都没扫到 = 配置错误，不是「仓里真没有」。
    if not hits:
        print(f"✗ 一处跨文件行号锚点都没扫到（根：{root}）—— 这不可能是真的。")
        print("  多半是根指错了目录，或 --root 指向的树里没有源码。⛔ 不发绿灯。")
        return 1

    print(f"✓ 跨文件行号锚点零新增：{len(cross)} 处全部有归属"
          f"（存量 {sum(1 for v in verdicts.values() if v == '存量')} /"
          f" 显式豁免 {sum(1 for v in verdicts.values() if v == '豁免')} 处 = "
          f"{len(EXEMPT)} 条表项，逐条与登记数相等且前提成立）；"
          f"同文件锚点 {len(self_ref)} 处（⛔ 不在判据内，只数）（根：{root}）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
