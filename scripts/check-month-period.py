#!/usr/bin/env python3
"""`MonthPeriod` 默认实参契约检查 —— 「明天又有人写一个读环境值的公开口」这一族的机检读者。

## 它挡的那件事

`MonthPeriod.range / start / nextStart / previousStart / label / navigationLabel /
shortLabel / previousLabel` 八个口每一个都带着同一条默认实参
`startDay: Int = MonthPeriod.current`（首个是 `finance/Services/MonthPeriod.swift:206`
的 `range(of:calendar:startDay:)`），而 `MonthPeriod.current` 一路通到
`UserDefaults.standard`（同文件 `:56-63`）。
默认实参是**在调用点求值**的 —— 于是任何一个不把 `startDay` 摆进自己签名的口，
都在**悄悄读这台机器上的一个环境值**：谁写的、什么时候写的、写的是不是同一个进程，
它一概不知道，调用方也没有任何办法把那个值换掉。

这一族已经栽过**四次**（PROJECT.md「📗 已裁定记录」②，逐条核实过）：
  · §7-76 —— **跨会话残留**：上一次有人用这台机截过图，把 `monthPeriodStartDay` 留在了那儿；
  · V9 三口 —— `periodTotals` / `periodAmounts` / `periodOverPeriodDelta` 走默认实参，
    单测钉的是绝对值，绿不绿取决于宿主机上的那个键；
  · 两条测试竞态 —— `SavingsGoalStoreTests` 与 `MonthPeriodTests.storageSemantics`
    在同一次运行里争同一个 `UserDefaults`。
四次的形状是同一个，那句话也原样留在 PROJECT.md 里：**一道门只要读得到「别人在这台机上
干了什么」—— 不管那个别人是昨天的截图轮还是同一秒钟的隔壁测试 —— 它给的绿就不是自证的绿。**

修法当时也是同一个：给声明补一个 `startDay: Int = MonthPeriod.current` 形参并透传下去
（默认值不变 ⇒ 生产调用点零改动）。姿势见 `TransactionManager.periodTotals(containing:startDay:)`
与 `Services/LedgerQueryEngine.swift` 的 `LedgerPeriodResolver.range` / `.previousRange`。
⭐ **「并透传下去」这半句 2026-08-25 起有可执行读者了**（判据②的后半截）：在此之前它是散文 ——
照着这句抄了签名、调用点漏写一个 `startDay: startDay`，环境读照旧发生、门 exit **0**、
`--census` 还盖章 `[startDay]`（实测，探针 L①④）。
⚠️ **这三个符号刻意只写名字、不写行号** —— 落地这一刻 `TransactionManager.swift` 与
`LedgerQueryEngine.swift` 正被同一批的另外两条工单改着，写下的行号出仓门就是错的
（本脚本落地时亲自撞过一次：`periodTotals` 在半小时里从 `:2421` 挪到了 `:2445`）。
⛔⛔ 而这条纪律当时**只贯彻到了那三个符号** —— 本文件别处写下的行号一天之内全漂了。
2026-08-25 逐条复量（落地时 `187d749` 全对，今天 `96d91b2` 全错）：
`hasRows(in:)` **857→860**、`private struct MonthOverviewCard` **2119→2159**、
`MonthOverviewCard.init` **2197→2237**、`struct SearchResultsView` **3380→3491**、
`SearchResultsView.init` **3494→3605**、`ContentView` 的 `private extension View` **1004→1010**。
⇒ 这 6 处已全部改写成**只写符号名**（同一条纪律，补齐而已）。
⭐ 同一天还抓了个现行：`SmartSettingsView.swift` 那三处（`private func periodLabel` 与它体内
两句 `MonthPeriod.label(`）本来写的是 `:1420/1425/1428`，**在本次会话进行当中**就被隔壁工单
顶走了 —— 复量那一刻落在 `:1455/1460/1463`，而这个落点你读到时多半又不是它了。
⇒ 那三处也一并改成只写符号名。
⛔ 别再往这份文档里写 `TransactionListView.swift` / `ContentView.swift` /
`SmartSettingsView.swift` 的行号 —— 这三个文件天天在长。
要看某个符号今天在第几行，跑 `--census`（它印的行号是当场量的，永远不会陈旧）。
全仓今天有 **20 处**签名带着这条默认实参。
⚠️ **本脚本挡的不是「今天有 bug」** —— 今天的剩余面全部核过、逐条登记在下面的 `EXEMPT` 里。
它挡的是**第 N+1 个**：下一轮有人再开一个公开口，把那个环境读留在自己够得着的地方，
而它**编译过、单测过、实截也过**（默认档 `natural == 1` 下所有行为逐字节相同）。
⇒ 又一个「失败长得像全绿」，与 `check-spending-basis.py` 挡的那件事同一个形状。
⚠️⚠️ **这句射程宣告 2026-08-25 订正过一次，⛔ 别把它读回原来那句**。原文写的是
「下一轮有人再开一个公开口，**忘了把 `startDay` 摆进签名**」—— 那把射程说宽了：
「忘了摆进签名」有三种长法，而当时只挡得住第一种（三种都实测过，探针 L）：
  · **写在自己体内**（`static func headline(...) { MonthPeriod.range(of: d) }`）→ 一直挡得住；
  · **签名摆了、调用点没透传**（判据②的缺口）→ 补判据②后半截之前 exit **0**（L①④）；
  · **挪进同文件一个 private 兄弟小助手**（判据①的缺口）→ 补判据①后半截之前 exit **0**（L⑧）。
今天三种都报红。⇒ 射程宣告与实际射程今天对得上了，⛔ 但下次再改判据请连这段一起改 ——
「一句没人查的绊线，和没写是一样的」（`EXEMPT_PREMISES` 那条立表规矩，这是它的第四个实例）。

## 判据

**红 = 一个「非 private」的声明体内出现一次**「读环境值的调用」**，而这个声明的
形参表里没有 `startDay`。**

「读环境值的调用」认**两种记号**，⚠️ 用哪一种由**所在位置**决定：

  ⓐ **带前缀**：`MonthPeriod.<八个口之一>(`（`ACCESSOR_CALL`）—— 全仓通用。
  ⓑ **自己人调用**：`<八个口之一>(`，前缀**要么没有**（前面既没有 `.` 也没有别的标识符
     字符），**要么是 `Self.` / `self.`**（`BARE_CALL`）——
     ⚠️ **只在 `MonthPeriod` 自己的地盘上认**（`bare_scopes`）：
     `finance/Services/MonthPeriod.swift` **整份** + 任何一段 `extension MonthPeriod { … }` 的体。
     ⛔ 别把 ⓑ 放开到全仓：`range(` / `start(` / `label(` 是极高频名字
     （`Calendar.range(`、`String.range(of:)`、各种 `label(`），全仓放开会把这道门
     淹成没人再看的假阳堆。
     ⛔ 也别把前缀那一档放开成「任意点前缀」，理由见 `BARE_CALL` 那条注释。

⚠️⚠️ **ⓑ 是 2026-08-25 补的，补之前那两块地是全黑的**（探针 I，实测）：
`enum MonthPeriod` 的体里、以及任何 `extension MonthPeriod` 里，调用**天生不带前缀**
（`range(of: date, calendar: calendar)`），于是 ⓐ 在这两块地上恒零命中 ——
补之前 `--census | grep Services/MonthPeriod.swift` 是 **0 行**，而往 enum 体里塞一个
非 private、签名无 `startDay`、体内裸调用的新口，本门输出**逐字节未变**、exit **0**。
⇒ 而「第 9 个兄弟」最自然的落点恰恰就是这两块地（八个被保护的口全住在这个 enum 里）。
⚠️⚠️ **ⓑ 落地那一版只认「完全无前缀」，于是那两块地只点亮了一半**（同日补齐，探针 I⑦⑧）：
同一个 enum 里写 `Self.range(of: date)` 是**同样惯用**的写法，而它 ⓐ 不命中（不是字面
`MonthPeriod.` 前缀）、ⓑ 也不命中（负向后顾把 `.` 那一支整族排掉了）⇒ **两种记号同时落空**。
实测：往 enum 体里塞一个非 private、签名无 `startDay`、体内写 `Self.range(of: date)` 的新口，
补齐前 exit **0** 且 `--census` 零条新增行；`extension MonthPeriod` 那块地同样中招。
⇒ 今天 ⓑ 认三种前缀形状：无前缀 / `Self.` / `self.`。本机 `swiftc` 实跑核对过：
这三种（连同 ⓐ 的 `MonthPeriod.`）在 `static` 上下文里**全部合法、全部在调用点求值默认实参**
（自足复刻里四种前缀各调一次，环境读计数 `envReads` 实测 = **4**，1:1），
语义完全等价 —— 少认一种就是给那一种开后门。
⚠️ 如实记，⛔ 别把这三个数读混：
· `Self.` / `self.` 这两种前缀在 ⓑ 的地盘上**今天 0 个实例**
  （`MonthPeriod.swift` 里 `Self.` 与 `self.` 计数都是 **0**；`extension MonthPeriod` 全仓 **0 段**）；
· 无前缀那一档**有 11 处现存实例**，全在 `MonthPeriod.swift` 里，
  而它们 **11 处全部**落在「签名带 startDay」桶（`--census` 实测，一处不在别的桶）。
⇒ 三种形状今天**一个违规都没有** —— ⓑ 连同这次的前缀补齐都是**前瞻性**覆盖，
不是在修今天屏幕上的哪个数（历史四次事故 4/4 都是 ⓐ 抓得住的那一档）。
⭐ 「惯用」不是纸上谈兵：`Services/WidgetSnapshotWriter.swift` 的 `static func refresh`
（本表 `EXEMPT` 里唯一一条真·服务层豁免）体内，`MonthPeriod.range(` / `Self.counts(` /
裸 `recentDailySpan(` **三种前缀风格并存于同一个函数体**。⛔ 别指望作者下一次抛硬币抛到哪面。

一处调用算「已交代」有三种方式（两种记号**共用**这三条）：
  ① 它所在的**声明链**上有任意一层标了 `private` / `fileprivate` ——
     读不到外面去的口，读环境值是它自己的事；
  ② 它所在的**声明链**上有任意一层的**形参表**里有 `startDay` —— 调用方换得掉那个值；
  ③ 这个声明在 `EXEMPT` 里（逐条写了理由）。

⚠️⚠️ **①② 各自带一条 2026-08-25 补的「后半截」**。它们不是第四、第五条判据，是把 ①②
**理由行里那半句原本没人查的话**变成断言 —— 两条理由都被实测证伪过，各只差一层间接：

  **①的后半截 · 「读不到外面去的口」≠「这个 API 面读不到外面去」**（探针 L⑧）。
  把 `MonthPeriod.range(of:)` 从非 private 的 `headline(for:)`（签名无 `startDay`）挪进同文件
  `private static func window(_:)`，那次读**确实**出不了这个文件，可它的**效果**经由 `headline`
  原样漏到 API 面上：调用方连 `startDay:` 这个词都写不出来（`extra argument in call`，
  本机 `swiftc` 实测），而补这条之前本门 exit **0**、`--census` 还把它印进 `[ private]` 桶。
  ⇒ 今天①还要求：这条 private 助手**没有被同文件一条「摆得下形参、却没摆」的公开口转手**
  （口径与代价见 `_laundered_private_read` 的碑）。

  **②的后半截 · 「调用方换得掉那个值」得这次调用真把它递下去**（探针 L①④）。
  判据②过去只问「声明链上某一层的**形参表**里有没有 `startDay`」，从不看这次调用本身。
  于是「照着修法抄了签名、调用点漏写一个 `startDay: startDay`」那一档：默认实参照旧在
  调用点求值（本机 `swiftc` 实测：调用方明写 `startDay: 3`，生效的仍是环境值），
  而门 exit **0**、`--census` 盖章 `[startDay]`。⇒ 今天②还要求：**这次调用自己的顶层实参里
  有 `startDay:`**（口径与嵌套蒙混的反例见 `_forwards_start_day` 的碑）。

⭐ 两条后半截共用同一个逃生口：**这次调用自己写了 `startDay:`** ⇒ 默认实参没求值。
它能救的是**已经落在①或②上**的两档（private 被同文件公开口转手 / 签名带 `startDay`
但这次没递下去）；⛔ 它**不是第三条独立放行** —— 非 private 且签名无 `startDay` 的声明
照旧报红（实测：加不加 `startDay: 1`，报文与 `--census` 逐字相同）。
那一档判的是**声明面**：调用方连 `startDay:` 这个词都写不出来（`extra argument in call`），
与这一次调用读没读环境是两件事。
刻意钉死自然月的公开口请走判据③（`EXEMPT`）并写下理由。
（这一档钉在探针 L⑭ 上，连同那次「去掉钉死输出逐字相同」的对照。）

「声明链」= 包住这一行的全部 `func` / `init` / `subscript` / `var` / `let`（含嵌套）。
链上任意一层满足①或②就算交代 —— 嵌套局部函数（Swift 里**不许**带访问修饰符）
与局部 `let` 绑定靠的就是这一条：`finance/TransactionListView.swift` 里那个
`func hasRows(in month: Date)` 是 `private func refreshMonthsWithData()` 的体内件，
按「链上有 private」放行，⛔ 不该逼它去要一条豁免。

**范围**：`finance/` + `PayLogWidget/` 的全部 `.swift`（`ROOTS`）。
测试目录天然不在内 —— 测试**应该**显式钉死 `startDay`，那是 §7-76 那一批修的事，
不是这道门的事。

## ⚠️ 三条「宁可假阳」的口径（仓库纪律：粗糙的一侧留在假阳，不是假阴）

① **`init` / `subscript` / 存储属性也算声明**，不只 func 与计算属性。
   `init` 正是本仓两个视图捕获月窗的地方（`TransactionListView.swift` 的
   `MonthOverviewCard.init` 与 `SearchResultsView.init`），
   而 `@State private var selectedMonth: Date = MonthPeriod.start(of: Date())`
   （同文件）那种存储属性初值同样是一次调用点求值。少认一类就是给那一类开后门。
② **只看声明自己的修饰符，不看它外面那层类型**：`private struct Foo { func bar() }`
   里的 `bar` 照样报红。本仓今天只有 1 处 `private extension`
   （`finance/ContentView.swift` 的 `private extension View`，里面零个 `MonthPeriod.` 调用），代价为 0。
③ **`private(set)` 不算 private**：那只锁了 setter，getter 仍然是 internal。

## ⛔ 八个口之外的两个近邻，刻意不在判据里

· `MonthPeriod.current` —— 它**就是**那条默认实参的来源，是被祝福的写法
  （`startDay: Int = MonthPeriod.current`）。把它列进来等于每条正确签名都报红。
· `MonthPeriod.isNatural`（`MonthPeriod.swift` 里那句 `static var isNatural: Bool { current == natural }`）
  —— 它**确实**也是一次环境读。今天**本门范围内**（`ROOTS` = `finance/` + `PayLogWidget/`）
  **1 处**调用：`Services/WidgetSnapshotWriter.swift` 的 `WidgetSnapshotWriter.refresh` 体内
  那句 `let periodLabel = MonthPeriod.isNatural`（与紧跟其后的 `MonthPeriod.label(`
  同属一个三元表达式），正好落在下面已经登记的那条豁免里。
  ⚠️ 「1 处」是**本门范围内**的数，⛔ 别读成「全仓」：`financeTests/MonthPeriodTests.swift`
  里另有两处 —— 测试里显式钉死这个值正是它该干的事（见「范围」那节）。
  ⚠️⚠️ **这句边界说明现在有可执行读者了**（`NEIGHBOR_EXPECTED`，2026-08-25 补）：
  调用点数与登记数一旦不等就报红并把每一处当场量出来印给你，成功那一行也把这个数印上屏。
  ⭐ 补它的直接原因是这条碑自己烂过一次：它原来靠一个**行号**指认那唯一一处，
  批八 `7a48b1c` 把那句调用挪走之后没人跟 —— 那个行号从此指着一句完全不相干的实参，
  而本门一声不吭（批八、批九两次都改过这份脚本，都没回头看它）。
  ⇒ 行号换成符号名，「1 处」换成断言，这条碑从此自己证自己。
  ⛔ 它**仍然不在判据里**（`isNatural` 没进 `ACCESSORS`）—— 只数不判，理由见上一条：
  把这一族拉进判据等于每条正确签名都报红。
· `naturalRange` / `yearRange` / `dayRange` / `weekRange` / `quarterRange`
  是纯历法边界，压根不读那个键 —— 不该进判据。

## ⛔⛔ 能力边界：**拆成两行的 fluent 调用看不见**，⛔ 别装作覆盖了

两条判据都是**逐行**子串匹配，于是

    let r = MonthPeriod
        .range(of: date)

这种写法 ⓐ 认不出（`MonthPeriod` 与 `.range(` 不同行）、ⓑ 也认不出
（`.range(` 那一行上前缀已经被换行切掉，剩下的 `.` 前缀不属于 ⓑ 认的三种形状）。
⇒ **它对这道门完全不可见**（实测：探针 I③ 单独一棵树，exit **0**，`--census` 零行）。

⛔ **刻意不修**，理由与 `EXEMPT_PREMISES` 那条 `#if DEBUG` 边界同款：
子串判据从原理上到不了跨行；硬上「行拼接」会牵动 `head_and_span` 那一整套
「粗糙的一侧留在假阳」的口径，而这种写法**全仓今天 0 处**（四个 target 目录 + UI 测试全扫）。
⇒ 照本仓的诚实原则，把边界写成一条读得懂的话，好过让下一个人把半真的绿当成全真的绿。
⚠️ 给下一个人的操作建议：**读月窗的调用请写在同一行上**。真要写成 fluent 链，
就自己在签名里摆一条 `startDay` —— 这道门帮不了你。

⚠️ **这条边界只管「跨行」这一档，⛔ 别拿它去解释同一行上的前缀**：
`Self.range(of: date)` / `self.range(of: date)` 就写在同一行上，子串判据完全够得着，
上面那条「原理上到不了」的免修理由一个字都用不上 —— 它们**已经在 ⓑ 的覆盖内**
（2026-08-25 同日补齐，探针 I⑦⑧）。这一段与那一档是两件事，⛔ 别混着读。

## ⛔⛔ 能力边界（第二条）：判据①后半截够得着，但**代价**摆在那儿 —— 边界是量出来的

⚠️ 这一条与上面那条 fluent 边界**不是同一种免修理由**，⛔ 别把「原理上到不了」那句抄过来：
私有转手这一档子串判据完全够得着，收窄之所以只收到今天这个宽度，是因为再宽就烧掉整个视图层。
这组数是本机实跑量的（干净树，`HEAD=60f9448`，`git archive HEAD` 出）：

  · **天真传递式**（「private 助手只要被同文件任意一条非 private、签名无 `startDay` 的声明
    提到就报红」）→ **11 处假阳**。调用方 kind 分布：`var` **5** / `let` **5** / `func` **3** ——
    其中 `CurrencyBreakdownSheet.monthTitle` ← `body`、`TransactionListView.ledgerScreen` ← `body`、
    `MonthOverviewCard.previousMonthAmounts` ← `body` 这一族是 SwiftUI 的 `var body`：
    它**必然**非 private（协议要求）、**必然**没有形参表，根本没地方摆一条 `startDay`。
  · 加上「**调用方必须摆得下形参**」（只认 `func` / `init` / `subscript`）→ 降到 **3 处**，
    在当时快照里全部是 `TransactionManager.surplusPeriods` 的三处调用点。
    （该推荐通道在 2026-10-02 已移除；这里记录历史探针，不是当前调用点清单。）
  · 再加上「**这次调用自己透传了**」→ **0 处**：那三处逐句写着 `startDay: startDay`，
    取值走的是可注入的 `defaults`（`let startDay = MonthPeriod.current(defaults)`），不是默认实参。
⇒ 落地口径 = 两条闸一起上，干净树**零假阳**（`--census` 与改前逐字节相同，四个数一个没变）。

⛔ **留在假阴侧的三档，⛔ 别装作覆盖了**（逐条实测，探针 L⑬ 钉的是第一档）：
  · private 助手是 **`var` / `let`**（计算属性版的同款洗白）—— 看不见。只认 `func` 是因为
    属性名撞名的代价不可控：一条 `private var range` 会让「按名字找调用方」在几乎每个
    函数体里命中，而本文件「粗糙的一侧留在假阳」是**有前提**的，前提是假阳可控（同 `BARE_CALL` 的碑）；
  · 转手的调用方是**存储属性初值**（`let cached = window()`）—— 同样只认那三种 kind；
  · **跨文件**转手 —— 只在同一份文件里找调用方（`private` 本来就出不了文件；`fileprivate`
    的同文件形状已在覆盖内）。
⚠️ 反方向（假阳侧）也如实记一条：调用方是**按名字**找的，不是调用图 —— 同文件另一个类型上
恰好同名的声明会被算成转手方。与口径②「只看声明自己的修饰符，不看它外面那层类型」同一条纪律。

## ⛔⛔ 能力边界（第三条）：判据②后半截只认**顶层实参**，别的都不算

`_forwards_start_day` 答的是「这次调用**自己**的那一层实参里有没有 `startDay:`」，⛔ 答不了：
  · **值对不对**：`startDay: 0` / `startDay: someBug` 照样通过 —— 那是一次写在源码里的决定，
    这道门只管「有没有人替你偷偷决定」，⛔ 不管决定得对不对；
  · **`startDay: MonthPeriod.current`** 这种把环境读**写明**在实参上的写法通过 ——
    同上，它在源码里看得见。⛔ **但别把它读成「调用方换得掉」**：这句写在一个自己带
    `startDay` 形参的声明体内时，那条形参就此**闲置**（swiftc 零诊断），调用方明写
    `startDay: 3` 也拿不回控制权 —— 本机 swiftc 实测「传 3 / 生效 25 / envReads=1」，
    与 L①④ 逐字同结果。放行的理由只有「写在源码里、看得见」这半句，
    ⛔ 不是「换得掉」那半句。
    ⚠️ 同一句话同样从「两条后半截共用的那个逃生口」绕过判据①的后半截
    （实测：private 助手写 `startDay: MonthPeriod.current` 被公开口转手 → exit 0；
    换成漏写 → exit 1）；
  · **实参表在 24 行内没配平**时按「已收到的顶层文本」判（假阴侧）。⚠️ 本仓今天
    **零处**这样的调用 —— 54 处里 **12 处**的实参表跨 **2 行**，最长就是 2 行，其余 42 处单行。
⭐ **跨行那一段不是摆设，是承重的**：那 12 处里有 **11 处**的 `startDay:` 就落在第二行上
（`LedgerPeriodResolver` 7 处、`MonthPeriod.previousStart` 1 处、`SmartSettingsView.periodLabel`
1 处、`TransactionListView.monthTitle` 1 处、`MonthOverviewCard.previousMonthLabel` 1 处）。
把 `_forwards_start_day` 改成只看当前行的那一版，干净树上当场 **exit 1、报 8 处假红**
（实测；11 减 8 的那 3 处落在 private 桶里，被判据①先吸收掉了）。

## 豁免表的姿势（照 `scripts/check-capability-registry.py`）

`EXEMPT` 是**显式清单 + 每条 `(声明条数, 理由)`**，键是 `<相对路径>::<类型>.<声明名>`。
⭐ 它还带一条**反向判据**（那边的第 ③ 条断言「清单里的键在源码里已经不存在了」）：
**一条豁免必须真的挡下了至少一次检出**，否则就是假名单 —— 下一个人会照着它做判断，
以为那个声明被这道门看过并放行了，而其实那个声明可能已经改名、已经标 private、
甚至已经不读 `MonthPeriod` 了。⇒ 表里出现源码不认识（或不再需要）的条目一律报红。

⭐⭐ **第四条反向判据：登记数**（2026-08-25 补，值里那个整数）。假名单答的是「这条键
还挡不挡得下检出」，它只在键抓到 **0** 条声明时说话 —— 答不了「它今天挡下的是**不是同一条**
声明」。而键的粒度只到**声明名**：一条理由对该名字下的任意多条声明无限次、无计数地生效，
`init` 更是结构性碰撞（`declarations()` 里 `m.group("name") or m.group("kind")` 让 `init`
的名字回落成 kind ⇒ 同一个类型上的**所有** `init` 塌成同一个键，不需要「恰好同名」这个巧合）。
于是「第 N+1 个公开口」只要落在三条已登记的声明名上，就**一个字都不报** —— 而
「它挡的是第 N+1 个」正是这道门的立身之本。⛔ 这不是理论：`SearchResultsView` /
`MonthOverviewCard` 各加一条第二 `init`、`WidgetSnapshotWriter` 加一条**自带那两条守卫**的
`refresh` 重载，补这条判据**之前**三棵树全部 exit **0** 并原样打 ✓（实测，探针 K①②③；
连 `EXEMPT_PREMISES` 都被绕过去了 —— 重载顺手把守卫抄过去，前提断言全过）。
⇒ 今天值里那个整数就是「这条键允许摊在几条声明上」，多了少了都报红，
并把每一条声明的首行**当场量出来**印给读者（照文件头那条「行号跑 `--census` 当场量」的纪律）。
⛔ **别改成按签名细化键**（`SearchResultsView.init(searchText:…)`）：本仓签名多行写
（`head_and_span` 的 24 行上限，最长一条 11 行），那样键会天天失配、次次报假名单 ——
把一个稳的键换成一个每次重构都响的键。
⚠️ 数的是**声明条数**不是调用处数：同一条已论证过的声明里再读一次月窗，理由原样成立
（`WidgetSnapshotWriter.refresh` 今天就是 1 条声明、2 处调用）。

⭐⭐ 还有**第二条**反向判据（`EXEMPT_PREMISES`，2026-08-25 补）：**一条豁免的理由本身
也是一条会过期的命题**。假名单那条答的是「它还挡不挡得下检出」，答不了「它给的**理由**
还成不成立」—— 两者互不覆盖。`WidgetSnapshotWriter.refresh` 那条豁免正是靠函数开头两条
测试进程守卫才安全的，而它自己写着「⛔ 哪天那两条守卫被删掉，这条豁免同时失效」：
把守卫整行删掉，那处调用照样非 private、照样没有 `startDay` 形参 ⇒ 豁免照样挡得下，
本门在补这条判据**之前**原样打 ✓、exit 0，`--census` 还把那句已经不成立的理由照印不误
（实测，探针 G）。⇒ 凡是理由里写了「因为源码里有 X」，X 就必须进 `EXEMPT_PREMISES`。

## 实数（2026-08-25 补上判据 ⓑ 之后，HEAD=`09c5e70`，`git archive HEAD` 出的干净树上量的）

**54 处**调用全部有归属：**private 26 处 / 签名带 startDay 23 处 / 显式豁免 5 处（3 条）**。
⚠️ 从仓根跑与从 `/` 跑**逐字相同**（默认根由 `__file__` 定），退出码都是 0。
⭐⭐ **2026-08-25 补上 ①② 两条后半截之后在 `HEAD=60f9448` 上复量：这四个数一个没变**，
干净树的 `--census` 与改前**逐字节相同**，活工作区的同一瞬间 A/B 也逐字节相同、两边 exit 0。
⇒ 两条后半截同样只把**过去看不见的形状**变成看得见（判据 ⓑ 那一批也是这么落的）。
⭐ **2026-09-20（裁定 279，分析页导航栏标题改走 `navigationLabel`）之后在活工作区复量：55 处**
（脚本自己印的原话：`private 24 / 签名带 startDay 26 / 显式豁免 5`）—— 多出来的唯一一处是
`AnalysisView.navigationMonthTitle`：两行实参表、`startDay:` 显式写死 `MonthPeriod.natural`、落 private 桶。
⚠️ 本文件别处那些「54 处 / 12 处跨 2 行」是各自那个 HEAD 上的快照，⛔ 没有逐句追平；要今天的数跑 `--census`。
⚠️ 这不是运气，是这两条的**归属条件今天 26/26 与 23/23 全中**：那 23 处 `[startDay]` 调用
**23 处全部**在自己的顶层实参里真写了 `startDay:`；那 26 处 `[ private]` 里**一处都没有**
被同文件「摆得下形参却没摆」的公开口转手（唯一够得着那条闸的 `TransactionManager.surplusPeriods`
三处调用点逐句显式透传，走的是可注入的 `defaults`）。⛔ 别因为「机检改了」就去动别处登记的那组数。
⭐ **同日两次改动（ⓑ 补前缀档 + `_own_decl_name_span`）之后在 `HEAD=7a48b1c` 上复量：
这四个数一个没变**，干净树的 `--census` 与改前**逐字节相同** —— 两次改动都只把
**过去看不见的形状**变成看得见，没有改动任何一处现存调用的归属（探针 I⑦⑧ / J 的零假阳档）。
⇒ ⛔ 别因为「机检改了」就去动别处登记的那组数。
⚠️⚠️ 那 5 处豁免摊在 **3 条声明**上，而「几条声明」这个数**今天是被断言的**：
`EXEMPT` 每条值里那个整数就是它，成功那一行印的是「3 条表项摊在 3 条声明上，逐条与登记数相等」，
逐条明细跑 `--census` 当场量（连每条声明的首行行号一起印）。
⛔ **别再往这份文档里抄一份逐键拆分**：落地时这里写的是「refresh 2 处 + MonthOverviewCard.init
2 处 + SearchResultsView.init 1 处」，那句拆分**只印不断言**，实测比值可以一路漂到 6/3、7/3
而这道门照旧打 ✓（探针 K①②③）—— 它正是本脚本在 `EXEMPT_PREMISES` 的碑上判定
必须消灭的那种「一句没人查的绊线」。今天它已经换成断言，⛔ 别再留第二份会过期的数。
⭐ **与判据 ⓑ 之前的差是 11 处，一处不多不少**：旧判据在**同一棵 `09c5e70` 干净树**上
量出来是 **43 处**（private 26 / startDay 12 / 豁免 5）—— 与 2026-08-24 在 `187d749` 上
记的那组数逐字相同。新可见的 11 处**全部**落在 `Services/MonthPeriod.swift`、
**全部**归到「签名带 startDay」桶（12 → 23）⇒ **零假阳**。
它们就是那个 enum 自己的八个口互相调用的地方：`start` 两条重载各 1 处与 3 处，
`previousStart` 2 处，`nextStart` / `label` / `navigationLabel` / `shortLabel` /
`previousLabel` 各 1 处（`range` 自己体内 0 处）。⛔ 别把这 11 处读成「新发现的问题」——
它们本来就都在透传 `startDay`，只是过去这道门看不见它们。

## 先红后绿（**十二族**探针 A–L，全部本机实跑过，可复跑）

  A. **最像真事的那个**：`git archive HEAD` 出一棵干净树，往 `finance/Services/` 扔一个
     `MonthlyRollup.totals(upTo:)` —— 非 private、签名无 `startDay`、体内 `MonthPeriod.range(of: date)`。
     → 1 条违规、exit 1。给它补上 `startDay: Int = MonthPeriod.current` 并透传
     → **55 处全部有归属、exit 0**。这就是这道门唯一要挡的形状。
     （2026-08-25 在 `HEAD=09c5e70` 上回跑；补判据 ⓑ 之前这个数是 44。）
  B. 合成小树（`finance/` + `PayLogWidget/` 各一个文件 + 三个豁免锚点的最小复刻）：
     8 处调用里 3 处违规、exit 1；分别用「补形参 / 标 private / 标 private」修掉
     → exit 0。这棵树顺带钉住四种写法：**多行签名**里 `startDay` 落在第三行（绿）、
     `private extension` 里的**嵌套局部函数**（绿，靠链上 private）、
     **extension 里的非 private 声明**（红）、**体内起一个同名局部 `let startDay`**（红 ——
     见 `param_list` 的碑）。
  C. `--root /nonexistent-xyz` → ROOTS 硬失败、exit 1。
  D. 两个 ROOT 都在但一处调用都没有 → exit 1。
  E. 同 D，但用一份把 `EXEMPT` 清空的脚本副本跑 → 打的是「一处调用都没扫到」那句、exit 1。
     ⚠️ **D 与 E 不是同一条门**：`EXEMPT` 非空时 0 处调用必然让三条豁免同时变成假名单，
     假名单那条先说话，「0 处」那条是**被遮住的兜底**。留着它是因为遮它的东西（豁免表）
     哪天可能被清空 —— ⛔ 别因为「跑不出来」把它删了。
  F. 豁免表的**反向**判据：把 `SearchResultsView.init` 标成 `private init`（文件还在）
     → 那条豁免立刻报「假名单」、exit 1，并指出是「文件在、声明变了」那一档。
  G. 豁免的**前提**判据（`EXEMPT_PREMISES`，2026-08-25 补）。四棵树都从 `git archive HEAD`
     出（`HEAD=96d91b2`），只动 `finance/Services/WidgetSnapshotWriter.swift` 里那两条守卫：
     ① 两行**整删** → exit 1（两条前提各报一行）；② 两行**注释掉** → exit 1
     （判据走 `code_lines` 而不是裸 `read_text`，就是为了这一档）；
     ③ 两行的 `== nil` **反写成 `!= nil`**（语义反转成「只在测试进程里跑」）→ exit 1
     （needle 含 `== nil`，白捡这一档）；④ 守卫**一个字没改、整段下移 20 行**
     （守卫从 `:21-22` 漂到 `:41-42`）→ **exit 0**，`--census` 照旧打「在用」。
     ⭐ ④ 是这条判据的立身之本：断言的是**子串**不是行号，行号漂动不许假红。
     ⚠️ 补这条判据**之前**，①②③ 三棵树全部 exit 0 并原样打 ✓（就是它要挡的那件事）。
  H. 前提判据的**作用域**（2026-08-25 从整份文件收窄到「挡下检出的那条声明的体」）。
     五棵树同样 `git archive HEAD` 出（`HEAD=93172e8`），只动那两条守卫的**位置**、内容一字不改：
     ① 剪进同文件新加的 `private static func refreshFromBackground`（`refresh` 从此裸奔）
        → **exit 1**，报「不在这条声明里」；
     ② 原地用 `#if DEBUG` / `#endif` 包起来（Release 编不进去）→ **exit 0**
        —— ⛔ **已知边界，不是漏网**，理由见 `EXEMPT_PREMISES` 的碑；
     ③ 仍在 `refresh` 体内、只挪到 `let range = MonthPeriod.range(of: now)` **之后**
        → **exit 1**，报「排在那次读之后」（理由行写的是「开头」，这两个字现在有读者了）；
     ④ `EXEMPT_PREMISES` 的键拼成 `…refreshTypo` → **exit 1**（第三条反向判据：孤儿前提）；
     ⑤ 把 `refresh` 标成 `private`（豁免变假名单）→ **exit 1**，且**只有**假名单那条说话、
        前提那条闭嘴 —— 刻意的，它的报错更对症。
     ⚠️ 收窄**之前** ①②③ 三棵树全部 exit 0 并原样打 ✓（②今天仍然如此）。
     ⚠️ 收窄**之后**回跑 base 与 G①②③④：绿 / 红红红 / **绿** —— 一处假红都没有，
     G④ 那条「行号漂动不许假红」的立身之本原样保住（比的是体内相对行序，不是文件行号）。
  I. **判据 ⓑ**（自己人调用，2026-08-25 补；同日 ⑦⑧ 补齐前缀档）。①–⑥ 六棵树出自
     `HEAD=09c5e70`，⑦⑧ 那三棵出自 `HEAD=7a48b1c`，都是 `git archive HEAD` 出的干净树，
     每棵只加一个**非 private、签名无 `startDay`、体内读默认实参**的新口：
     ① `enum MonthPeriod` 体末尾加 `probeLabel(of:calendar:)`，体内 `let period = range(of: date, calendar: calendar)`
        → 补 ⓑ **之前** exit **0** 且输出与 base **逐字节相同**；补之后 **exit 1**；
     ② 新文件 `finance/Services/ProbeExtras.swift` 里 `extension MonthPeriod` 加
        `probeExtensionLabel(of:calendar:)`，同样裸调用 → 之前 exit **0**；之后 **exit 1**；
     ③ **单独一棵树**（⛔ 别与 ② 同树，否则被 ② 的红遮住）：`enum ProbeFluent` 写成
        `let r = MonthPeriod` 换行 `    .range(of: date)`
        → 之前 exit 0、之后**仍然 exit 0**，`--census` 零行 —— ⛔ **已知边界，不是漏网**，
        碑在上面「⛔⛔ 能力边界」那节；
     ④ ①②③ 全上 → **exit 1**，①② 各报一行、③ 照旧隐身；
     ⑤ **阳性对照**（证明夹具是活的）：另起一棵树写**同一行带前缀**的
        `let r = MonthPeriod.range(of: date)` → 补 ⓑ **之前就 exit 1**
        ⇒ 病因是记号本身，**不是**任何文件级排除；
     ⑥ **零假阳回归**：base（干净树）与活工作区两边都 **exit 0**，
        且报错/`--census` 里裸调用印的是 `range(`、带前缀的印 `MonthPeriod.range(`
        —— 屏幕上是哪个记号就印哪个。
     ⚠️ 同批回跑过 A / C / D / F / G① 五棵：红（A 修完绿）/ 红 / 红 / 红 / 红，与补 ⓑ 之前同结论。
     ⚠️ **B 那棵合成小树本轮没重建**（它的树形只写在上面那段散文里，没有留在仓内）——
     它的数是补 ⓑ 之前那一轮的。判据 ⓑ 只在 `Services/MonthPeriod.swift` 与
     `extension MonthPeriod` 两块地上生效，⇒ 对 B 只可能**多**认出调用、不会少认。
     ── 以下两档同日补齐（`HEAD=7a48b1c`，`git archive HEAD` 出的树，新口形状与 ① 逐字相同，
        只改体内那一句的**前缀**）——
     ⑦ **`Self.` 前缀**：`enum MonthPeriod` 体内 `let p = Self.range(of: date)`
        → 补齐**前** exit **0**（`--census` 零条新增行，成功行与 base 逐字相同）；
        补齐**后** exit **1**，报错印的是 **`Self.range(`**。
        同棵形状的 `self.` 小写档同判（另一棵树，同样 0 → 1，印 `self.range(`）。
     ⑧ **`extension MonthPeriod` + `Self.` 前缀**：新文件 `finance/Services/ProbeExtras.swift`
        里 `probeExtensionLabel(of:)` 体内 `let period = Self.range(of: date)`
        → 补齐**前** exit **0**；补齐**后** exit **1** —— ⓑ 的**两块地**一起补上。
     ⚠️ ⑦⑧ 同批的三条不变式：⑤ 那棵带 `MonthPeriod.` 前缀的阳性对照照旧 **exit 1**（印
        `MonthPeriod.range(`）、① 那棵纯裸调用照旧 **exit 1**（印 `range(`）、③ 那棵跨行
        fluent 照旧 **exit 0**（已知边界没被顺手改掉）。
  J. **同名重载的一行式自委托**（`_own_decl_name_span`，2026-08-25 补）。**六棵树**同样
     `git archive HEAD` 出（`HEAD=7a48b1c`），除 ⑤ 是新建一个文件外，其余五棵都只往
     `enum MonthPeriod` 体里插**一行**：
     ① `static func start(of date: Date, quarter: Bool) -> Date { start(of: date) }`
        → 按名字过滤那一版 exit **0**（`--census` 零条新增行）；按位置过滤之后 **exit 1**；
     ② **异名对照**（证明夹具是活的）：`periodStart(of:)` 一行式委托给 `start(`
        → **两版都 exit 1**；
     ③ **同名但体写在下一行** → **两版都 exit 1**（逃逸要求「同一行」）；
     ④ **同名但体内调的是别的口**（`{ previousStart(before: date) }`）
        → **两版都 exit 1**（丢的只是同名那些）；
     ⑤ **`extension MonthPeriod` 那块地**：新文件里 `label(of:uppercased:) { label(of: date) }`
        → 之前 exit **0**；之后 **exit 1**。
     ⑥ **两件叠在一起**：`start(of:quarter:) { Self.start(of: date) }`（同名重载 + `Self.` 前缀，
        两个洞同时踩）→ 之前 exit **0**；之后 **exit 1**，印 `Self.start(`。
     ⚠️ **零假阳回归（I⑦⑧ 与 J 同一次量的）**：干净树 exit **0**，`--census` 与改前
     **逐字节相同**（`54 处：private 26 / 签名带 startDay 23 / 显式豁免 5`，一个数没变）；
     活工作区用**同一瞬间**的 A/B（改前那份脚本 vs 改后这份，都 `--root` 指同一棵活树）
     实测 `--census` 逐字节相同、两边都 exit 0。
     ⚠️ ⛔ 别拿「先跑改前、改完再跑改后」去比活工作区：本仓的活树在会话进行当中就被
     隔壁工单改着（本次实测：两次快照之间 `SmartSettingsView.swift` 的 2 个调用点整体 **+20**、
     `TransactionListView.swift` 的 4 个调用点 **+8 / +8 / +8 / +10**）——
     那个 diff 是别人的改动，不是这道门的回归。同一瞬间的 A/B 才比得出这道门自己的账。
  K. **豁免键的登记数**（`EXEMPT` 值里那个整数 + 近邻计数，2026-08-25 补）。**九档**：
     七棵树同样 `git archive HEAD` 出（`HEAD=c4c9c75`）+ 两份脚本副本
     （⑤ 只改登记数、⑨ 只把一条表项的形状退回裸串，都对着干净树跑）。
     每棵树只加一处「非 private、签名无 `startDay`、体内读月窗」的新声明，
     **且刻意让它落在已登记的那三个声明名上**：
     ① `struct SearchResultsView` 头下加第二条 `init(probeMonthFrom:)`（体内 `MonthPeriod.start(`）
        → 补这条判据**之前** exit **0**（`--census` 还把为**另一条** init 写的理由原样印给读者）；
        之后 **exit 1**，报「摊在 2 条声明上，登记 1 条」并把两条声明的首行都印出来；
     ② `private struct MonthOverviewCard` 同款第二条 init → 之前 exit **0**；之后 **exit 1**；
     ③ `WidgetSnapshotWriter` 加一条 `refresh(context:forMonthContaining:)` 重载，
        **自带那两条测试进程守卫**（复制粘贴加重载最自然的写法，于是 `EXEMPT_PREMISES`
        全过）→ 之前 exit **0**；之后 **exit 1**。⇒ 前提判据挡不住这一档，实测拴绳只有登记数。
     ④ **阳性对照（证明夹具是活的、病因就是键的名字粒度）**：同一颗 `SearchResultsView`、
        同一段体、同一个 accessor，**只把声明名从 `init` 换成 `probeMonthFrom`**
        → **两版都 exit 1**（旧版报的是违规行，不是登记数）⇒ 单变量只剩「声明名」，红绿翻面。
     ⑤ **登记数「少了」那一侧**：用一份把 `SearchResultsView.init` 登记数改成 `2` 的脚本副本
        跑干净树 → **exit 1**，报「登记 2 条、今天只摊在 1 条上」并印出还摊着的那一条。
     ⑥ **近邻计数**（`NEIGHBOR_EXPECTED`）：干净树上给 `WidgetSnapshotWriter` 加一个
        `probeNaturalHeadline()`，体内 `MonthPeriod.isNatural ? … : …`
        → 补之前 exit **0**；之后 **exit 1**，两处调用点逐个印出来。
     ⑦ 近邻的 **ⓑ 记号**：`MonthPeriod.swift` 里加 `static var probeNaturalFlag: Bool { isNatural }`
        （裸读，无前缀）→ 之前 exit **0**；之后 **exit 1**，印的是 `isNatural`（屏幕上的那个记号）。
     ⑧ **次生缺陷的回归**（`broken` 从不说是哪条声明）：`WidgetSnapshotWriter` 加一条
        **不带**守卫的 `refresh` 重载 → 旧门 exit 1 但报错指着**守卫完好**的那条 `refresh`
        说它「找不到守卫」（把下一个人送去改一条没坏的函数）；新门同样 exit 1，
        而报错把坏的那条声明的首行**当场量出来**印在「坏在这几条声明上」那一行。
     ⑨ **表项形状护栏**：把一条豁免的值退回裸理由串（下一个人照旧句子加豁免最可能的写法）
        → **exit 1**，报「值不是 `(声明条数, 理由)`」，且 `--census` 照样跑得出来不崩。
        ⛔ 这一档必须有：`EXEMPT[k][0]` 对着字符串会取到理由的**第一个汉字**，
        登记数判据从此拿一个汉字比大小 —— 那比不报还坏，所以形状不对时它整条闭嘴。
     ⚠️ **零假阳回归**：干净树 exit **0**；`--census` 里**八个口那一段**与改前**逐字节相同**
     （实测 56 行，一个字没动 —— 新增的只有豁免那段的「N/M 条声明 + 首行」与末尾的近邻段）；
     活工作区用**同一瞬间**的 A/B（改前那份脚本 vs 改后这份，都 `--root` 指同一棵活树）
     同样逐字节相同、两边都 exit 0。
     ⚠️ 同批回跑 C / D / F / G④ 四棵：红 / 红 / 红 / **绿** —— G④ 那条「守卫原样、整段下移
     20 行不许假红」的立身之本原样保住。
  L. **①② 两条后半截**（判据②「这次调用真透传了没」+ 判据①「private 助手被不被转手」，
     2026-08-25 补）。**十四档**（①–⑬ 落地当批，⑭ 同日补记），全部 `git archive HEAD` 出的
     干净树（①–⑬ 出自 `HEAD=60f9448`，⑭ 出自 `HEAD=85718fb`），
     ①–⑬ 每档都拿**同一瞬间**的 A/B 跑（改前那份脚本 vs 改后这份，都 `--root` 指同一棵树）：
     ── 判据② ──
     ① **抄了签名、忘了透传**：`finance/Services/ProbeForgotToForward.swift` 里
        `MonthlyRollup.totals(upTo:startDay:)` 体内写 `MonthPeriod.range(of: date)`
        → 改前 **exit 0**（`--census` 还盖章 `[startDay]`）；改后 **exit 1**，
        报「签名收得到 startDay，但这次 `MonthPeriod.range(` 没把它传下去」；
     ② **真透传**（正确修法）：同一颗，体内 `MonthPeriod.range(of: date, startDay: startDay)`
        → **两版都 exit 0**；
     ③ **阳性对照**（证明夹具是活的、病因就是那半句透传）：同一颗，把 `, startDay: Int = …`
        整条形参删掉（= 探针 A 的形状）→ **两版都 exit 1**，且改后打的是**旧那句**
        「签名收不到 startDay」⇒ 三种坏法的文案没混；
     ④ **落在既有生产声明上**（比 ① 更贴近历史事故的形状）：往 `TransactionManager.periodAmounts`
        （它本来就带 `startDay` 形参、本来就透传）体内插一句 `_ = MonthPeriod.start(of: date)`
        → 改前 **exit 0**，`--census` 两行都盖 `[startDay]`；改后 **exit 1**，只报新插的那一行；
     ⑤ **同一行两处调用**：`(MonthPeriod.start(of: date, startDay: startDay), MonthPeriod.start(of: date))`
        → 改后 **exit 1**，而这一行只报出 **1 处**违规（前一处透传了、后一处没有）
        ⇒ 判据是逐**次调用**的，不是逐行的；
     ⑥ **实参表跨行**：同一份文件里两条 —— `MonthPeriod.range(` 换行写、`startDay:` 落在
        **第四行**（绿），另一条同样跨行但**不带** `startDay:`（红）→ 改后 **exit 1**，只报后者；
     ⑦ **嵌套蒙混**（这一档必须有）：`MonthPeriod.range(of: MonthPeriod.start(of: date, startDay: startDay))`
        —— 外层漏传、内层带着标签 → 改后 **exit 1**。⛔ 整行子串口径会把它判成「透传了」。
     ── 判据① ──
     ⑧ **兄弟 private 小助手**（自报形状）：`finance/Services/ProbePrivateHelper.swift` 里
        非 private 的 `QuarterRollup.headline(for:)` 写 `Self.window(date)`，
        `private static func window(_:)` 体内 `MonthPeriod.range(of: date)`
        → 改前 **exit 0**（`--census` 印 `[ private] …ProbePrivateHelper.swift:9`）；
        改后 **exit 1**，报「`QuarterRollup.window` 是 private，可它被同文件换不掉月窗的
        公开口转手了：`headline`」；
     ⑨ **阳性对照**（单变量只剩「有没有抽出去」）：同一颗 `headline`，把那句读**写在自己体内**
        → **两版都 exit 1**；
     ⑩ **嵌套局部函数版**（把 `window` 写进 `headline` 体内）→ **两版都 exit 1** ⇒ 不漏；
     ⑪ **这一行显式钉死**：`private static func window` 体内写 `MonthPeriod.range(of: date, startDay: 1)`
        → **两版都 exit 0** ⇒ 逃生口是「这次调用自己写了 `startDay:`」，⛔ 不是「private 就完事」；
     ⑫ **转手的公开口签名带 startDay**：`headline(for:startDay:)` → `Self.window(date, startDay:)`
        → **两版都 exit 0** ⇒ 调用方摆得下、也真摆了，不是洗白；
     ⑬ **已知假阴边界**：把 `window` 从 `private static func` 换成 `private static var`
        （计算属性版的同款洗白）→ **两版都 exit 0**。⛔ **已知边界，不是漏网**，
        碑在上面「能力边界（第二条）」那节（只认 `func` 的代价换算写在那儿）。
     ── 逃生口的射程（⑭，2026-08-25 补记；⛔ 这一档**已知且刻意**，不是漏网） ──
     ⑭ **非 private + 签名无 `startDay` 形参 + 调用点显式钉死** —— 干净树
        （`HEAD=85718fb`，exit 0 / `54 处：private 26 / 签名带 startDay 23 / 显式豁免 5`）
        上加一个 `finance/Services/ProbePin.swift`：
        `enum ProbePin { static func headline(for date: Date) -> String
        { MonthPeriod.label(of: date, startDay: 1) } }`
        → **exit 1**，报「非 private 的 `ProbePin.headline` 读了 `MonthPeriod.label(`，
        而它的签名收不到 startDay」，`--census` 印 `[       ✗] …ProbePin.swift:5`。
        ⭐ **同批的对照档（决定性的那一半）**：另起一棵同样的树，把那句里的 `, startDay: 1`
        **整个去掉** → 同样 **exit 1**，两棵树的**整份输出 `diff` 为空**（实测，逐字节相同）
        ⇒ 显式钉死在这一档一个字节都不改变判决。
        ⛔ **别据此去改判据**（比如在 `scan()` 里给 `forwarded` 单开一支）：那会给
        「公开口 + 一行钉死」开一个不留痕的口子，而这一档判的是**声明面** ——
        调用方连 `startDay:` 这个词都写不出来。刻意钉死自然月的公开口走判据③（`EXEMPT`）。
        ⚠️ 本仓今天 **0 处**落在这一档（54 处调用全部有归属）⇒ 纯前瞻，记在这儿是因为
        文件头那句逃生口宣告曾把它外推成「第三条独立放行」（同日订正）。
     ⚠️ **零假阳回归**：干净树 exit **0**，`--census` 与改前**逐字节相同**
     （`54 处：private 26 / 签名带 startDay 23 / 显式豁免 5`，四个数一个没变）；
     活工作区用**同一瞬间**的 A/B 同样逐字节相同、两边 exit 0。
     ⚠️ **同批回跑 A–K 全部可复跑的树，一档都没有由绿转红、也没有由红转绿**（逐档 A/B 比对退出码）：
     A 红→（补形参并透传）绿 / C 红 / D 红 / E 红 / F 红 / G①②③ 红 · G④ **绿** /
     H①③④⑤ 红 · H② **绿** / I①②⑤⑦⑧ 红 · I③ **绿** / J①②③④⑤⑥ 全红 /
     K①②③④⑤⑥⑦⑧⑨ 全红。
     ⚠️⚠️ **B 那棵合成小树本轮同样没重建**（它的树形只写在上面那段散文里，没有留在仓内）——
     改为把它**钉住的四种写法**逐条搬到干净树上重放：多行签名里 `startDay` 落在第三行
     **且体内透传** → 两版都绿；`private extension` 里的嵌套局部函数 → 两版都绿；
     extension 里的非 private 声明 → 两版都红；体内起一个同名局部 `let startDay` → 两版都红。
     ⭐ 只有一处分岔，而它正是判据②要的那一处：**多行签名 + 体内不透传** → 改前绿、改后红。
     ⇒ B 那棵树的「修完 exit 0」写的是「补形参**并透传下去**」，落在绿的那一侧；
     ⛔ 但下次重建 B 时请照这句写，别只补形参。

用法（⚠️ 默认根由 `__file__` 定，**与 cwd 无关**，从哪个目录调都是同一个答案）：
    python3 scripts/check-month-period.py            # 退出码 0/1
    python3 scripts/check-month-period.py --census   # 打印全部调用点与它们的归属
    python3 scripts/check-month-period.py --root DIR # 对着别的目录跑（复跑旧 commit 用）

## ⛔ 三道防假绿（照 `check-spending-basis.py` 那三条，理由逐字相同）

  ① 默认根 = `Path(__file__).resolve().parent.parent`，`--root` 也 `.resolve()` ——
     否则同一道门会因为调用者的 cwd 给出好几种结论；
  ② `ROOTS` 里任何一个目录不存在 ⇒ 立刻红，⛔ 不静默 `continue`（探针 C 走的就是这条）；
  ③ **一处调用都没扫到 ⇒ 视为配置错误，红**。⚠️ 与 `check-spending-basis.py` 那条不同的是，
     本脚本里够得着它的形状是「两个 ROOT 都在、但那棵树里没有相关源码」（探针 E）——
     `--root /nonexistent-xyz` 会先撞上第②条。「✓ 0 处」是这一族机检最经典的假绿，
     ⛔ 两条都得留着。
另：成功那一行把量到的根印出来 —— 唯一能让「陈旧绿」现原形的低成本手段。
"""

import re
import sys
from pathlib import Path

ROOTS = ["finance", "PayLogWidget"]

# ── 八个读环境值的口 ────────────────────────────────────────────────────
# ⚠️ 顺序无所谓（Python 的 `|` 是最左优先，但这八个名字互不为前缀 —— `start` 与
#    `previousStart` 差在起始位置，`label` 与 `previousLabel` / `shortLabel` /
#    `navigationLabel` 同理）。收尾的 `\s*\(` 保证 `MonthPeriod.labelFoo(` 不命中，
#    也保证 `MonthPeriod.naturalRange(` 不命中（那是 `naturalRange`，不是 `range`）。
ACCESSORS = ["range", "start", "nextStart", "previousStart",
             "label", "navigationLabel", "shortLabel", "previousLabel"]
ACCESSOR_CALL = re.compile(r"\bMonthPeriod\.(" + "|".join(ACCESSORS) + r")\s*\(")

# ── 第二种记号：`MonthPeriod` 自己地盘里的**自己人调用** ───────────────────
# ⚠️ 前缀不是可选的修辞 —— 在 `enum MonthPeriod` 的体里、以及任何
#    `extension MonthPeriod { … }` 里，同一次调用**天生不带前缀**（`range(of:…)`），
#    而那正是「第 9 个兄弟」最自然的落点。`ACCESSOR_CALL` 在那两块地上恒零命中
#    （2026-08-25 实测：`--census | grep Services/MonthPeriod.swift` 一行都没有，
#    该文件里全部 `MonthPeriod.` 字面除文件名注释外都是默认值 `= MonthPeriod.current` 本身）。
# ⚠️ 认三种前缀形状：**无前缀** / `Self.` / `self.`。⛔ 少认任何一种都是给那一种开后门 ——
#    这三种（连同 ⓐ 的 `MonthPeriod.`）在 `static` 上下文里全部合法、全部在调用点求值
#    默认实参，语义完全等价（本机 `swiftc` 实跑核对：四种前缀各调一次，`envReads` 记 4）。
#    ⚠️ 这一档是 2026-08-25 补 ⓑ 的**同日**补齐的：落地那一版只写了 `(?<![\w.])`，
#    于是 `Self.range(` 被 `.` 那一支连坐排掉、又不是 ⓐ 要的字面 `MonthPeriod.` 前缀
#    ⇒ **两种记号同时落空**，正好在这道门声称要盖的两块地上（探针 I⑦⑧，补齐前 exit 0）。
# ⛔⛔ **别把前缀那一档放宽成「任意点前缀」** —— 只认 `Self.` / `self.` 两个**字面**词：
#    在 ⓑ 的这两块地上，这两个词只可能指 `MonthPeriod` 自己，语义上不可能误伤；
#    而放开到任意点前缀就会吃进 `String.range(of:)` —— 本文件 `withoutZeroPadding` 体内
#    那句 `out.range(of: "0\(value)")` 就是一例。它今天恰好被判据①（链上有 private）
#    吸收掉，所以放开也碰巧不报假阳 —— ⛔ 那是运气不是设计，那个函数哪天去掉 private
#    就是一条实打实的假阳。
# ⚠️ 负向后顾 `(?<![\w.])` 挡掉的仍是那两件事：`foo.range(`（别人的方法）与 `myrange(`
#    （长名字）；`MySelf.range(` 也照旧不命中（`Self` 前面是 `\w`）。
# ⚠️ 前缀吃进捕获组 `pfx` 而不是写成后顾断言，是为了让报错与 `--census` 印出**屏幕上
#    的那个记号**（`Self.range(` 而不是 `range(`）—— 同 `scan()` 里那条碑。
# ⛔ **别把这一条放开到全仓**：`range(` / `start(` / `label(` 是极高频名字
#    （`Calendar.range(`、`String.range(of:)`、各种 `label(` 修饰符），全仓放开会把这道门
#    淹成没人再看的假阳堆 —— 本文件「粗糙的一侧留在假阳」是有前提的，前提是假阳可控。
BARE_CALL = re.compile(r"(?<![\w.])(?P<pfx>(?:Self|self)\.)?(?P<name>"
                       + "|".join(ACCESSORS) + r")\s*\(")

# 裸判据的作用域①：这份文件整份。⚠️ 用后缀匹配而不是绝对路径 —— `--root` 回放旧 commit 时
# 前缀会变，而这个文件在本仓从来只有一份（`rglob` 出来的 rel 一律用 `/` 分隔）。
MONTHPERIOD_FILE = "Services/MonthPeriod.swift"

# ── 声明头 ──────────────────────────────────────────────────────────────
# ⚠️ 同一行上的属性要吃掉（`@State private var …` / `@Environment(\.x) private var …`）；
#    属性单占一行的写法（`@ViewBuilder` 换行再 `private func`）不匹配这一条，
#    但下一行的 `private func` 自己会匹配 —— 修饰符与形参表都在那一行上，不丢信息。
DECL_HEAD = re.compile(
    r"^\s*(?:@\w+(?:\([^()]*\))?\s+)*"
    r"(?P<mods>(?:(?:private|fileprivate|internal|public|open|package)(?:\(set\))?\s+"
    r"|static\s+|class\s+|final\s+|override\s+|mutating\s+|nonmutating\s+|lazy\s+"
    r"|weak\s+|unowned\s+|required\s+|convenience\s+|dynamic\s+|indirect\s+"
    r"|discardableResult\s+)*)"
    r"(?P<kind>func|init|subscript|var|let)\b"
    r"(?:\s+(?P<name>\w+))?")

# `private(set)` 只锁 setter，getter 还是 internal ⇒ 不算 private（宁可假阳）。
IS_PRIVATE = re.compile(r"\b(?:private|fileprivate)\b(?!\s*\()")

TYPE_HEAD = re.compile(
    r"^\s*(?:@\w+(?:\([^()]*\))?\s+)*"
    r"(?:(?:private|fileprivate|internal|public|open|package)(?:\(set\))?\s+"
    r"|final\s+|indirect\s+)*"
    r"(?:struct|enum|class|actor|protocol|extension)\s+(?P<name>\w+)")

# 行尾是「这条声明还没写完」的记号 —— 用来判断一条没有 `{` 的声明在哪儿收束。
# ⚠️ `->` 必须排在 `-` 前面：`$` 是锚点，`-` 那一支在 `foo ->` 上永远配不上
#    （它匹配到 `-` 之后 `$` 落在 `>` 上就失败），少了 `->` 这一支
#    「返回类型换行写」的签名会在箭头处被截断。本仓 `.swift` 里今天**0 行**这么写，
#    加它是为了下一个人 —— ⛔ 别当成死代码删掉。
CONTINUES = re.compile(r"(?:->|,|=|\+|-|\*|/|&&|\|\||\?\?|\.|:|\(|\[|\bwhere)$")

START_DAY = re.compile(r"\bstartDay\b")

# ── 这次调用**自己**有没有把 `startDay` 递下去 ──────────────────────────────
# ⚠️ `START_DAY` 搜的是**形参表**（「这个声明收不收得到」），本条搜的是**实参表**
#    （「这次调用有没有真的传」）—— 两件事，⛔ 别拿一个去当另一个用。
#    判据②（`scan()` 里 `has_sig` 那一支）过去只问前者，于是「照着修法抄了签名、调用点漏写一个
#    `startDay: startDay`」那一档：默认实参照旧在调用点求值、环境读照旧发生，
#    而门 exit 0、`--census` 还盖章 `[startDay]`（2026-08-25 实测，探针 L①④）。
# ⚠️ 冒号是**承重的**：`startDay` 三种出现里只有带冒号那一种是实参标签 ——
#    `startDay: startDay`（标签，传了）/ `foo(startDay)`（无标签的位置实参，Swift 里
#    八个口全部带外部标签 ⇒ 编不过）/ `let startDay = …`（局部绑定，跟这次调用无关）。
FORWARD_LABEL = re.compile(r"\bstartDay\s*:")

# ── 近邻 `MonthPeriod.isNatural`：**不进判据，只数调用点** ─────────────────
# ⚠️ 它确实也是一次环境读（`{ current == natural }`），但把它列进 `ACCESSORS` 的代价
#    见文件头「⛔ 八个口之外的两个近邻」那节 —— ⛔ 别顺手加进去。
#    这里做的是另一件事：把那节里「今天只有 1 处调用」这句**边界说明**变成一条断言。
#    在此之前它是一句散文，还靠一个**行号**指认那唯一一处 —— 批八把那句调用挪走之后，
#    那个行号指到了一句完全不相干的代码上，而本门一声不吭（本条就是那次事故的修法）。
# ⚠️ 认的记号与八个口同款两种：ⓐ `MonthPeriod.isNatural`（全仓）、
#    ⓑ 无前缀 / `Self.` / `self.`（只在 `bare_scopes` 那两块地上）。
# ⚠️ 粗糙面（已知，留在假阴侧）：ⓑ 那一支**整行跳过**声明头自己那一行（`NEIGHBOR_DECL`）——
#    `static var isNatural: Bool { current == natural }` 的体就写在同一行上，
#    要区分「声明名」与「体内的读」得按位置排（`_own_decl_name_span` 只管 func/init/subscript）。
#    今天那一行的体里一个 `isNatural` 都没有 ⇒ 代价为 0；⛔ 别把它读成「覆盖了」。
NEIGHBOR_CALL = re.compile(r"\bMonthPeriod\.isNatural\b")
NEIGHBOR_BARE = re.compile(r"(?<![\w.])(?P<pfx>(?:Self|self)\.)?(?P<name>isNatural)\b")
NEIGHBOR_DECL = re.compile(r"\b(?:var|let)\s+isNatural\b")
# 登记数：本门范围内（`ROOTS`）今天的调用点条数。⛔ 别为了变绿改这个数 ——
# 长出第二个调用点时先想清楚那一处该不该带 startDay（它**不在**八个口的覆盖里）。
NEIGHBOR_EXPECTED = 1

# ── 豁免：**每条都得写清为什么**，⛔ 别为了让脚本变绿往这里加 ──────────
# ⚠️ 键 = `<相对路径>::<类型>.<声明名>`。一条豁免必须真的挡下至少一次检出，
#    否则本脚本按「假名单」报红（见文件头「豁免表的姿势」）。
# ⚠️⚠️ **值 = `(声明条数, 理由)`**（2026-08-25 补前面那个整数）。键的粒度只到「声明名」，
#    于是一条理由对该名字下的**任意多条**声明生效 —— `init` 更狠：`declarations()` 里
#    `m.group("name") or m.group("kind")` 让 `init` 的名字回落成 kind，⇒ 同一个类型上的
#    **所有** `init` 无条件塌成同一个键，根本不需要「恰好同名」这个巧合。
#    这个整数就是那条键**允许摊在几条声明上**；对不上（多了 = 新声明静默继承了别人的免罪符，
#    少了 = 有一条不再需要豁免）当场报红。⛔ 别为了让脚本变绿去改这个数，先论证那条新声明。
# ⛔ **别改成按签名细化键**（`SearchResultsView.init(searchText:…)`）：本仓的签名多行写
#    （`head_and_span` 那条 24 行上限的碑：最长一条 11 行），键会天天失配、次次报假名单。
EXEMPT = {
    # ①-a 账单页概览卡（`TransactionListView.swift` 的 `MonthOverviewCard.init`）。
    "finance/TransactionListView.swift::MonthOverviewCard.init": (1,
        "概览卡的月窗捕获（`@Query` 谓词在 init 里建）。**跟随用户设置正是它的正确行为** ——"
        "B10 拍板「概览卡与账单页月窗必须是同一个窗」，而这颗视图拿不到、也不该拿到"
        "一条「别人替我决定的 startDay」。⛔ 没有绝对值单测建在它上面："
        "`financeTests/` 里 `MonthOverviewCard` 这个名字**只出现在注释里、零处实例化**"
        "（`OverviewChipTruncationTests` / `OverviewRefundChipTests` / "
        "`OverviewSpentCountBasisTests` 三份文件；⚠️ 刻意不写行号也不写处数 —— "
        "落地时写的 `OverviewSpentCountBasisTests.swift:22` 已被批八 `7a48b1c` 漂成 `:35`，"
        "而「2 处」也已被后来新加的注释漂成更多，两个数都没有读者，"
        "承重的只有「零处实例化」这半句）。⚠️ 它其实住在 `private struct MonthOverviewCard`"
        "（同文件）里，本来就出不了这个文件 —— "
        "它需要这一行**只因为**本门的口径②刻意不看外层类型（见文件头）。"),
    # ①-b 账单列表 / 搜索结果那一段（`TransactionListView.swift` 的 `SearchResultsView.init`）。
    "finance/TransactionListView.swift::SearchResultsView.init": (1,
        "列表那一段的 `@Query` 时间窗。与上一条同一个理由、同一个文件、同一颗屏幕："
        "没在搜索时列表只给选中的那一期，那一期的边界必须与概览卡逐字节同口径（B10）。"
        "⚠️ **它与上一条不同**：`struct SearchResultsView`（同文件）是 internal，"
        "是本文件里唯一一个真·非 private 的月窗捕获口 —— 这一行是实打实的豁免，"
        "不是口径②的代价。同样零绝对值单测（`financeTests/` 里只有 "
        "`SearchQueryTests.swift` 那句「谓词的 Swift 复刻」注释提到这个名字，"
        "⚠️ 同样刻意不写行号）。"),
    # ③ widget 快照写入侧。
    "finance/Services/WidgetSnapshotWriter.swift::WidgetSnapshotWriter.refresh": (1,
        "widget 快照的写入侧。它**必须**读这台机器上的真设置 —— 快照就是要给用户看他自己"
        "那一档的数（概览卡与 widget 是同一个数，B10）。§7-76 那条「跨会话/跨进程残留」"
        "在这里被一道更硬的闸挡住：`refresh` 开头两条守卫 "
        "`NSClassFromString(\"XCTestCase\") == nil` 与 "
        "`environment[\"XCTestSessionIdentifier\"] == nil` 把整个函数挡在测试进程之外，"
        "⇒ 它读到的永远是真用户的值，读不到任何「测试刚写进去的值」。"
        "⛔ 哪天那两条守卫被删掉，这条豁免同时失效 —— 它挂在守卫上，不挂在函数名上。"
        "⭐ 这句话现在有读者了：那两条守卫已登记在 `EXEMPT_PREMISES` 里逐串断言 —— "
        "删掉 / 注释掉 / 反写任何一条，或者把它们挪出 `refresh`、挪到那次读之后，"
        "本门当场报红（2026-08-25 补，同日收窄到声明级；在此之前它只是一句散文）。"
        "⚠️ 唯一检不出的形状是「原地包进 `#if DEBUG` / `if flag { … }`」—— "
        "已知边界，写在 `EXEMPT_PREMISES` 的碑上，⛔ 别当它是漏网。"
        "⚠️ 刻意不写守卫的行号 —— 断言的是字面串，行号会漂（同文件头那条纪律）。"
        "⚠️⚠️ 这条键**不是**只挡 `refresh` 这一个名字的一条声明：键的粒度只到声明名，"
        "再加一条 `refresh(...)` 重载（把那两条守卫顺手抄过去，前提断言全过）就会摊到"
        "第二条声明上 —— 那一档由值里那个登记数挡下（2026-08-25 补，探针 K③）。"),
    # ⛔⛔ **PROJECT.md §7-84 列的第 ② 类刻意不在这张表里** —— 落地前逐条核实过现状：
    # 「`SmartSettingsView` 的两处 `label`（纯显示）」说的是 `SmartSettingsView.swift` 里
    # **`private func periodLabel`** 体内那两句 `MonthPeriod.label(`
    # ⇒ 已经被判据①（链上有 private）放行，**根本走不到豁免这一步**。
    # （想看它们今天在第几行：`python3 scripts/check-month-period.py --census | grep SmartSettingsView`
    #   —— ⛔ 别把行号抄回这里，理由见文件头那条纪律。）
    # 给它加一行的后果是立刻报红：一条挡不下任何检出的豁免在本脚本里就是假名单
    # （与探针 F 同一条判据）。⛔ 别为了「和 PROJECT.md 那三条对齐」把它加回来。
    # ⭐ 这一段留着是因为它是这张表的**第一条被现状否掉的登记**：
    #   豁免的理由是一句关于源码今天长什么样的命题，命题会过期 ——
    #   照抄一份三个月前的清单，抄回来的可能是一份已经不成立的判断。
    #   （同款碑见 `check-spending-basis.py` 的 `EXEMPT_FILES`：那边是**前提消失**撤销的。）
    #
    # ⚠️ 顺带订正 §7-84 第 ① 类的措辞：「`TransactionListView` 视图体 / 计算属性」听上去像
    # 要豁免一大片，实数是**那个文件 23 处调用里 20 处本来就 private**（视图体、计算属性、
    # 私有方法全在内），真正需要登记的只有上面两颗 `init`。
}

# ── 豁免的**前提**：理由行里那句「因为源码里有 X」，逐条钉成断言 ─────────────
# ⛔ **这张表的立表规矩**：`EXEMPT` 里任何一条理由只要写了「因为源码里有 X，所以这处
#    读环境值是安全的」，X 就必须在这里有一行 —— 否则 X 被删掉那天这道门照旧全绿，
#    而 `--census` 会把一句**已经不成立**的话原样印给下一个人。
#    ⭐ 这条规矩是被逼出来的：`WidgetSnapshotWriter.refresh` 那条豁免自己写着
#    「⛔ 哪天那两条守卫被删掉，这条豁免同时失效 —— 它挂在守卫上」，而落地那一版里
#    这句话**没有任何可执行的读者** —— 把两条守卫整行删掉，本门原样打 ✓、exit 0
#    （实测；探针 G）。⇒ 一句没人查的绊线，和没写是一样的。
#    同族前车之鉴在隔壁 `check-spending-basis.py` 的 `EXEMPT_FILES`：那条
#    `RecurringAnnualized.swift` 的豁免正是**因为前提消失**被撤销的，而当时也没有任何
#    断言拦住它，是人工发现的。
# ⚠️ 断言的是**子串**，⛔ 不是行号 —— 行号会漂（本脚本落地时就撞过一次：`periodTotals`
#    在半小时里从 `:2421` 挪到 `:2445`）。守卫原样但整段下移，这道门必须照旧绿（探针 G④）。
# ⚠️ 判据走 `code_lines`（去注释）⇒「把守卫注释掉」与「整行删掉」同样报红（探针 G②）。
# ⚠️ needle 里刻意含 `== nil` 而不只是函数名 ⇒ 守卫被反写成 `!= nil`（语义反转成
#    「只在测试里跑」）也报红（探针 G③）。
# ⚠️⚠️ **搜索范围 = 挡下那次检出的那条声明的体**（2026-08-25 收窄；旧口径是整份文件）。
#    整份文件答的是「这个文件里某处有这两个串」，理由行说的却是「`refresh` **开头**有」——
#    两者之间差着一个真实的假绿：把那两行守卫从 `refresh` 剪进同文件新加的
#    `private static func refreshFromBackground`，`refresh` 从此裸奔，旧口径原样打 ✓、exit 0
#    （实测，探针 H①）。⇒ 今天它报红「不在这条声明里」。
# ⚠️ 「开头」那两个字也有读者了（`_precedes_first_read`）：守卫一个字没改、仍在 `refresh`
#    体内，只挪到 `let range = MonthPeriod.range(of: now)` **之后**（于是根本不支配那次读）
#    —— 旧口径 exit 0，今天报红「排在那次读之后」（实测，探针 H③）。
#    ⚠️ 比的是**这条声明体内的相对行序**，⛔ 不是文件行号：G④ 那棵「整段下移 20 行」实测仍绿。
# ⛔⛔ **能力边界，⛔ 别装作覆盖了**：本判据答的是「这两个串还在不在这条声明里、且排在
#    第一次读之前」，⛔ 答不了「它是否**无条件**支配那次读」—— 原地用 `#if DEBUG` 把守卫
#    包起来（Release 根本编不进去），或者包进 `if someFlag { … }`，串还在、位置也对，
#    今天仍然全绿（实测，探针 H②）。子串匹配从原理上到不了那一层，⛔ 别为它硬上解析器
#    （同文件头 `head_and_span` 那条「粗糙的一侧要留在假阳」）。照本仓的诚实原则，
#    写下一条真实的能力边界，好过让下一个人把半真的绿当成全真的绿。
# ⭐ 第三条反向判据（2026-08-25 同批补）：**这张表的键必须在 `EXEMPT` 里存在**。
#    收窄到声明级之后，前提断言只对「真的挡下了检出」的豁免生效 ⇒ 键拼错、或者豁免删了
#    而前提留着，这几行就永远不跑 —— 又一句没人查的绊线，正是这张表要消灭的那件事
#    （实测：把键改成 `…refreshTypo`，当场报红；探针 H④）。
EXEMPT_PREMISES = {
    "finance/Services/WidgetSnapshotWriter.swift::WidgetSnapshotWriter.refresh": [
        ('NSClassFromString("XCTestCase") == nil', "测试进程守卫①（XCTestCase 这个类在不在）"),
        ('environment["XCTestSessionIdentifier"] == nil', "测试进程守卫②（XCTest 会话环境变量）"),
    ],
}


def code_lines(path):
    """把源码切成「去注释」的行数组。⚠️ **行号必须对齐** —— 整行注释置空串而不是删掉。

    ⚠️ 行内注释只在 `//` 之前没有引号时才切（照 `check-spending-basis.statements()`
    的同一条口径）：`"https://…"` 那种字符串里的 `//` 切掉会把行截断。
    代价是「字符串之后的行尾注释」会留下来 —— 那一侧是假阳，不是假阴。
    """
    out = []
    for raw in path.read_text(encoding="utf-8").splitlines():
        if raw.strip().startswith("//"):
            out.append("")
            continue
        head = raw.split("//")[0]
        out.append(head if "//" in raw and '"' not in head else raw)
    return out


def brace_span(lines, open_idx):
    """从 `open_idx` 行上的那个 `{` 起，返回配平收束的行下标（含）。"""
    depth = 0
    j = open_idx
    while j < len(lines):
        depth += lines[j].count("{") - lines[j].count("}")
        if depth <= 0 and j >= open_idx:
            return j
        j += 1
    return len(lines) - 1


def head_and_span(lines, i):
    """从第 `i` 行的声明头出发，返回 `(header, end_idx)`。

    ⚠️⚠️ **签名会换行**（本仓到处都是 `func periodTotals(containing date: Date,` 那种），
    所以「声明头」不是一行，是从 `i` 起往下拼到**第一个括号外的 `{`** 为止；
    没有 `{` 的声明（存储属性 / 协议要求）拼到括号方括号都配平、且行尾不是续行记号为止。
    ⚠️ 往下最多看 **24 行** —— 本仓最长的一条相关签名是
    `TransactionListView.swift` 的 `SearchResultsView.init`，**11 行**（实数，2026-08-25 复量）。
    ⚠️ 收束之后还要再探一眼**下一行是不是单独一个 `{`**（`func foo()` 换行再 `{` 那种
    写法）。本仓 `.swift` 里今天**0 行**这么写（实测），但少了这一探，那种函数的**函数体
    整段不属于任何声明** —— 后果是它体内的调用报成 `<无声明>` 违规（假阳，安全的那一侧），
    可读性却很差。
    ⛔ 别升级成真解析器：这个函数只回答两个问题 ——「它标了 private 吗」与
    「它的形参表里有 startDay 吗」，粗糙的一侧要留在假阳。
    """
    header, paren, brack = "", 0, 0
    limit = min(i + 24, len(lines))
    j = i
    while j < limit:
        line = lines[j]
        for pos, ch in enumerate(line):
            if ch == "(":
                paren += 1
            elif ch == ")":
                paren -= 1
            elif ch == "[":
                brack += 1
            elif ch == "]":
                brack -= 1
            elif ch == "{" and paren <= 0 and brack <= 0:
                return header + line[:pos], brace_span(lines, j)
        header += line + " "
        stripped = line.strip()
        if paren <= 0 and brack <= 0 and stripped and not CONTINUES.search(stripped):
            # 下一条非空行如果**恰好**只有一个 `{`，那才是这条声明的体（判据故意收得很紧：
            # 只认「整行 == {」，⛔ 别放宽成「以 { 开头」—— 那会把尾随闭包认成函数体）。
            for k in range(j + 1, min(j + 3, len(lines))):
                if not lines[k].strip():
                    continue
                if lines[k].strip() == "{":
                    return header, brace_span(lines, k)
                break
            return header, j
        j += 1
    return header, min(limit - 1, len(lines) - 1)


def param_list(header):
    """声明头里第一对括号中间那段 = 形参表。取不到（存储属性/计算属性）返回空串。

    ⚠️ 必须只看形参表、⛔ 不能对整个 header 搜 `startDay`：函数体第一行常常就是
    `let startDay = MonthPeriod.current(defaults)`（`TransactionManager.surplusPeriods`
    就是这一句；行号不写死，理由见文件头），而那种局部绑定**换不掉任何东西** ——
    认它等于给这道门开一个「在体内起个同名局部变量就放行」的口子。
    ⭐ 合成树探针 B 的 `ProbeRed.disguised` 钉的就是这一条（实跑：报红）。
    """
    start = header.find("(")
    if start < 0:
        return ""
    depth = 0
    for pos in range(start, len(header)):
        if header[pos] == "(":
            depth += 1
        elif header[pos] == ")":
            depth -= 1
            if depth == 0:
                return header[start + 1:pos]
    return header[start + 1:]


def declarations(lines):
    """全部声明（含嵌套）：`{start, end, name, private, startday}`，行号 1-based。"""
    out = []
    for i, line in enumerate(lines):
        m = DECL_HEAD.match(line)
        if not m:
            continue
        header, end = head_and_span(lines, i)
        out.append({
            "start": i + 1,
            "end": end + 1,
            "kind": m.group("kind"),
            "name": m.group("name") or m.group("kind"),
            "private": bool(IS_PRIVATE.search(m.group("mods") or "")),
            "startday": bool(START_DAY.search(param_list(header))),
        })
    return out


def type_spans(lines):
    """`(起, 止, 类型名)` —— 只用来给报告和豁免键起一个人能读的名字。"""
    out = []
    for i, line in enumerate(lines):
        m = TYPE_HEAD.match(line)
        if not m or "{" not in line:
            continue
        out.append((i + 1, brace_span(lines, i) + 1, m.group("name")))
    return out


def bare_scopes(rel, types, total_lines):
    """裸访问器判据的作用域 —— `(起, 止)` 的列表，1-based 闭区间。

    两块地：
      ① `finance/Services/MonthPeriod.swift` **整份**（不只 `enum MonthPeriod` 的体）。
         今天这两个口径落点相同（`enum MonthPeriod` 起于文件的 `import` 之后、
         收于最后一行，外面只有文件头注释），取整份是为了兜住「将来在这个文件里
         加一个 `struct` / 自由函数、里面照样裸调用」那一档 —— 那一侧是假阳。
      ② 任何一段 `extension MonthPeriod { … }` 的体（**全仓**，今天 0 处）。
         ⚠️ 复用 `type_spans` ⇒ 与它同款粗糙：只认「`{` 与 `extension` 同一行」。
         `extension MonthPeriod` 换行再 `{` 那种写法本判据看不见（今天 0 行）——
         ⛔ 别当它是覆盖了，理由同文件头「⛔⛔ 能力边界」那节。
    """
    if rel.replace("\\", "/").endswith(MONTHPERIOD_FILE):
        return [(1, total_lines)]
    return [(s, e) for s, e, name in types if name == "MonthPeriod"]


def _own_decl_name_span(line):
    """这一行如果是一条 `func` / `init` / `subscript` 声明头，返回它**自己那个名字**
    在行内的 `(起, 止)`；否则 `None`。

    ⚠️⚠️ **返回的是位置，不是名字 —— 这两件事差着一个真实的假绿。**
    判据 ⓑ 要排掉的只有一处：声明头上 `func` 后面那个名字（它是声明，不是调用）。
    ⛔ **别退回按名字排除**（`m.group("name") == accessor` 那种）：那样一来，只要某一行
    **是**名为 X 的声明头，该行上**全部** X 的匹配就一起被丢 —— 包括写在同一行的
    函数体里那次**真调用**。于是
        static func start(of date: Date, quarter: Bool) -> Date { start(of: date) }
    这条「同名重载 + 一行式自委托」（给 `MonthPeriod` 加兄弟最省事的写法）
    整行隐身：非 private、签名无 `startDay`、体内经默认实参真读 `MonthPeriod.current`，
    而本门 exit **0**、`--census` 零条新增行（2026-08-25 实测，探针 J①；
    `extension MonthPeriod` 那块地同样中招，探针 J⑤）。
    ⚠️ 本机 `swiftc` 核对过这形状确实成立：重载解析选到另一条口，**不是**无限递归，
    两条一行式自委托各真读一次环境值（`envReads = 2`）。

    ⛔⛔ **同时也别退回更天真的写法**：不能用「`DECL_HEAD.match(line)` 就跳过整行」——
    `DECL_HEAD` 的 `kind` 含 `var` / `let`，而 `let period = range(…)` /
    `var cursor = start(…)` 这类**正是要抓的调用点**（2026-08-25 实测：
    `MonthPeriod.swift` 的 11 处裸调用里 **6 处**会被那个天真过滤器误杀）。
    ⇒ 两条陷阱各排掉一半，正确口径是**按位置排除、且只排 func/init/subscript 的名字那一处**。
    ⛔ 也别用「这一行上同名匹配只有一处」之类的计数护栏糊过去 —— 那是把位置问题降级成
    启发式，`start(of: date, from: start)` 这类行立刻又分叉。

    ⚠️ `init` / `subscript` 的 `name` 组本来就不参与匹配（`init(start: Date) {` 没有名字）
    ⇒ 返回 `None`，这一行上一处都不排 —— 与改前同行为。
    """
    m = DECL_HEAD.match(line)
    if m is None or m.group("kind") not in ("func", "init", "subscript"):
        return None
    return m.span("name") if m.group("name") else None


def _forwards_start_day(lines, idx, col):
    """这次调用**自己**的实参表里有没有顶层的 `startDay:` 标签。

    `idx` 是 0-based 行下标，`col` 是那次匹配收尾那个 `(` **之后**的位置
    （`ACCESSOR_CALL` / `BARE_CALL` 都以 `\\s*\\(` 收尾 ⇒ 直接用 `m.end()`）。

    ⚠️⚠️ **只认 depth == 1 的那一层，⛔ 不许对整行搜子串**：
        MonthPeriod.range(of: MonthPeriod.start(of: d, startDay: x))
    这一行上外层 `range(` 漏传，而整行子串会被**内层**那个 `startDay:` 蒙混过去
    （实测：探针 L⑦；照整行口径判成「透传了」，照本函数判成没传）。
    实现上靠「进嵌套就不再收字符」做到：`(`/`[`/`{` 一律加深、`)`/`]`/`}` 一律收浅，
    括号本身也不进 `top` ⇒ `top` 里剩下的就是顶层实参那一层的字面文本。
    ⚠️ 实参表**会换行**（本仓到处是），所以要跨行配平 —— 与 `head_and_span` 同款
    **24 行**上限（那条上限的依据是本仓最长的一条相关签名 11 行，见它的碑）。
    ⚠️ 换行处补一个空格（只在顶层补），⛔ 别让上一行结尾与下一行开头粘成一个 token。
    ⚠️ 配平不上（24 行内没收束）时按「已收到的顶层文本」判 —— 那一侧是假阴，
    但本仓今天一处这样的调用都没有：54 处实参表 **42 处单行 / 12 处跨 2 行**，
    最长就是 2 行（实测，2026-08-25）。
    """
    depth, top = 1, []
    limit = min(idx + 24, len(lines))
    j = idx
    while j < limit:
        line = lines[j]
        for pos in range(col if j == idx else 0, len(line)):
            ch = line[pos]
            if ch in "([{":
                depth += 1
            elif ch in ")]}":
                depth -= 1
                if depth == 0:
                    return bool(FORWARD_LABEL.search("".join(top)))
            elif depth == 1:
                top.append(ch)
        if depth == 1:
            top.append(" ")
        j += 1
    return bool(FORWARD_LABEL.search("".join(top)))


def _laundered_private_read(decls, lines, chain):
    """判据①的收窄：这条 private 小助手是不是**被同文件一条换不掉月窗的公开口转手**。

    返回 `(私有声明, [(调用方名, 首行)])`；不是这一档就返回 `None`。

    ⚠️⚠️ **它要挡的形状**：公开口撞红之后，把那句读挪进同文件一个 private 兄弟声明 ——
        static func headline(for date: Date) -> String { Self.window(date).start.description }
        private static func window(_ date: Date) -> (start: Date, end: Date) { MonthPeriod.range(of: date) }
    那次读**确实**出不了这个文件（判据①的理由行没说错），可它的**效果**经由 `headline`
    原样漏到 API 面上：调用方连 `startDay:` 这个词都写不出来（`extra argument in call`，
    本机 `swiftc` 实测）。收窄之前本门 exit **0**、`--census` 还把它印进 `[ private]` 桶
    （2026-08-25 实测，探针 L⑧）。⇒ 「读不到外面去的口」与「这个 API 面读不到外面去」
    是两件事，差的就是这一层转手。

    ⛔⛔ **别退回天真的传递式**（「private 声明只要被任何非 private 声明提到就报红」）：
    本机实测那一版在干净树上（`HEAD=60f9448`）**报 11 处假阳**，调用方 kind 分布
    `var` **5** / `let` **5** / `func` **3**。`var` 那 5 处里有 3 处的调用方就是 SwiftUI 的
    `var body`（`CurrencyBreakdownSheet.monthTitle` ← `body`、
    `TransactionListView.ledgerScreen` ← `body`、`MonthOverviewCard.previousMonthAmounts`
    ← `body`）—— `body` **必然**非 private（协议要求）、**必然**没有形参表，
    它根本没有地方摆一条 `startDay`；`let` 那 5 处则全是**局部绑定**撞上了助手的名字。
    ⇒ 逼它们变红等于把整个视图层烧掉，而那正是文件头口径②当初刻意把代价压到 0 要避开的局面。
    所以这里同时钉两条闸：
      · **调用方必须摆得下形参**：只认 `func` / `init` / `subscript`，⛔ `var` / `let` 不算
        （`body` 与各种计算属性、局部绑定全在这一档里出局）—— 11 处降到 **3 处**；
      · **这次调用自己没透传**（`_forwards_start_day`，在 `scan()` 里先判）：真写了
        `startDay:` 就压根没有环境读，谁转手都无所谓 —— 剩下那 3 处
        （历史快照中 `TransactionManager.surplusPeriods` 的三处调用点；推荐通道已移除）
        正是被这一条救的：它 `let startDay = MonthPeriod.current(defaults)` 之后**逐句显式透传**，
        走的是可注入的 `defaults`，不是默认实参 —— 3 处降到 **0 处**。
    两条闸一起，干净树上**零假阳**（实测，探针 L 的零假阳回归档）。

    ⚠️ 取的是链上**最外层**那条 private（`min(start)`）—— 它才是「读逃不出去」的那道边界；
    嵌套局部函数（Swift 不许带修饰符）天然落在它里面，与收窄前同判。
    ⛔⛔ **已知能力边界，⛔ 别装作覆盖了**（都留在假阴侧，理由逐条写在文件头那节）：
      · 私有小助手是 **`var` / `let`**（计算属性版的同款洗白）→ 看不见。只认 `func`
        是因为属性名撞名的代价不可控：一条 `private var range` 会让
        `(?<![\\w.])range\\b` 在几乎每个函数体里命中（探针 L⑬ 钉的就是这一档）；
      · 转手发生在**别的文件**（`internal` 的 private 助手跨文件不可能，但 `fileprivate`
        小助手 + 同文件转手之外的形状不在此列）；
      · 调用方是用**存储属性初值**转手的（`let cached = window()`）—— 同样只认三种 kind。
    ⚠️ 调用方是按**名字**在同文件里找的，⛔ 不是调用图：同文件另一个类型上恰好同名的
    声明会被算成调用方 —— 那一侧是**假阳**，与口径②「只看声明自己的修饰符，不看它
    外面那层类型」同一条纪律。
    ⚠️⚠️ 名字前缀认三种形状：**无前缀** / `Self.` / `self.` —— 与 `BARE_CALL` 同一条碑，
    也是同一个坑：光写 `(?<![\\w.])window\\b` 时 `Self.window(date)` 会被 `.` 那一支
    连坐排掉（2026-08-25 实测：写成裸负向后顾的那一版对探针 L⑧ 原样 exit **0**，
    而 L⑧ 的转手写的正是 `Self.window(date)` —— 本仓这块地上最惯用的写法）。
    ⛔ 别放宽成「任意点前缀」：`foo.window(` 是别人的方法，不是这条助手。
    """
    privs = sorted((d for d in chain if d["private"]), key=lambda d: d["start"])
    if not privs:
        return None
    dp = privs[0]
    if dp["kind"] != "func":
        return None
    pat = re.compile(r"(?<![\w.])(?:(?:Self|self)\.)?" + re.escape(dp["name"]) + r"\b")
    callers = []
    for c in decls:
        if c["private"] or c["startday"]:
            continue
        if c["kind"] not in ("func", "init", "subscript"):
            continue
        # 包住它的外层（`dp` 写在 `c` 体内）不算「转手」，`dp` 自己也不算。
        if c["start"] <= dp["start"] and c["end"] >= dp["end"]:
            continue
        if dp["start"] <= c["start"] and dp["end"] >= c["end"]:
            continue
        if pat.search("\n".join(lines[c["start"] - 1:c["end"]])):
            callers.append((c["name"], c["start"]))
    return (dp, callers) if callers else None


def _precedes_first_read(body, needle):
    """`needle` 是不是排在这段声明体里**第一次**读 `MonthPeriod.` 之前。

    这就是豁免理由行里「`refresh` **开头**两条守卫」那两个字的可执行版本 ——
    守卫一个字没改、只是挪到那次读**之后**（于是根本不支配它），子串判据本身看不出来。
    ⚠️ 比的是**这段体内的相对行序**，⛔ 不是文件行号：整段上下漂动不许假红（探针 G④）。
    ⚠️ 声明体里一次 `MonthPeriod.` 都读不到时判**通过** —— 那种键根本进不了
    `used`（它是被检出喂出来的），走到这儿只可能是将来改了 scan 的口径，宁可假阴。
    ⚠️ 这里只看记号 ⓐ（`ACCESSOR_CALL`），**没**看 ⓑ（`BARE_CALL`）—— 今天够用：`EXEMPT`
    三条键没有一条住在 ⓑ 的作用域里（`bare_scopes`）。哪天真有一条豁免落进 `MonthPeriod`
    自己的地盘，这里要一起认 `BARE_CALL`，否则「开头」那两个字又会变成一句没人查的话。
    ⚠️ 2026-08-25 给 ⓑ 补上 `Self.` / `self.` 前缀之后**重新核过这条结论**：ⓑ 认的形状变宽了，
    但作用域一个字没动 —— 三条豁免键所在的两个文件 `bare_scopes` 实测**都是空表**
    （ⓑ 今天全仓只在 `Services/MonthPeriod.swift` 这**一个**文件上生效，
    `extension MonthPeriod` 今天 **0 段**）⇒ 结论不变，本函数不用动。
    """
    rows = body.split("\n")
    at = next((i for i, r in enumerate(rows) if needle in r), None)
    read = next((i for i, r in enumerate(rows) if ACCESSOR_CALL.search(r)), None)
    return at is not None and (read is None or at < read)


def scan(root):
    violations, sites, missing, neighbors = [], [], [], []
    # key → {(起, 止): 声明体文本}。⚠️ 从 `set` 改成这个形状是为了 `EXEMPT_PREMISES`：
    #   前提断言必须搜**挡下这次检出的那条声明**，不是整份文件（见那张表的碑）。
    #   同一个键可能摊在多条声明上（同名重载 / 多处 init），所以值是一张**表**不是单段。
    used_exemptions = {}
    for base in ROOTS:
        directory = root / base
        if not directory.exists():
            # ⛔ 不静默 `continue`：根一歪两个 ROOT 一起消失，脚本一处调用不扫却照样打 ✓。
            missing.append(base)
            continue
        for path in sorted(directory.rglob("*.swift")):
            rel = str(path.relative_to(root))
            if "/.claude/" in rel or rel.startswith(".claude"):
                continue
            lines = code_lines(path)
            decls = declarations(lines)
            types = type_spans(lines)
            scopes = bare_scopes(rel, types, len(lines))
            for lineno, line in enumerate(lines, 1):
                # ⓐ 带前缀（全仓）＋ ⓑ 自己人调用（只在 `MonthPeriod` 自己的地盘里）。
                # 两条互斥：`MonthPeriod.` 那一支照旧被 `BARE_CALL` 的负向后顾排掉
                # （ⓑ 额外认的只有 `Self.` / `self.` 两个字面前缀）⇒ 不会数重。
                # ⚠️ 记号跟着调用点走进报错与 `--census`：裸调用印的是 `range(`、
                #    带 `Self.` 前缀的印 `Self.range(`，
                #    ⛔ 别统一印成 `MonthPeriod.range(` —— 那是屏幕上没有的字。
                # ⚠️ 过滤器按**位置**排掉「声明头自己那个名字」那一处，⛔ 不是按名字
                #    整行排 —— 碑在 `_own_decl_name_span`（同名重载一行式自委托）。
                # ⚠️ 从 `findall` 换成 `finditer` 是为了留住**实参表的起点**
                #    （`m.end()` = 收尾那个 `(` 之后）—— 判据②要问「这次调用有没有
                #    把 startDay 递下去」，那件事只有位置答得了，⛔ 整行子串答不了。
                #    两条支路的先后与 `findall` 时代逐字相同 ⇒ `--census` 的行序不变。
                calls = [(f"MonthPeriod.{m.group(1)}", m.end())
                         for m in ACCESSOR_CALL.finditer(line)]
                in_bare_scope = any(s <= lineno <= e for s, e in scopes)
                if in_bare_scope:
                    own = _own_decl_name_span(line)
                    calls += [((m.group("pfx") or "") + m.group("name"), m.end())
                              for m in BARE_CALL.finditer(line)
                              if m.span("name") != own]
                # 近邻 `isNatural`：只登记、不判（碑在 `NEIGHBOR_CALL` 那段）。
                neighbors += [(rel, lineno, "MonthPeriod.isNatural")
                              for _ in NEIGHBOR_CALL.findall(line)]
                if in_bare_scope and not NEIGHBOR_DECL.search(line):
                    neighbors += [(rel, lineno, (m.group("pfx") or "") + m.group("name"))
                                  for m in NEIGHBOR_BARE.finditer(line)]
                for accessor, argcol in calls:
                    chain = [d for d in decls if d["start"] <= lineno <= d["end"]]
                    owner = min(chain, key=lambda d: (d["start"], -d["end"])) if chain else None
                    enclosing = [t for t in types if t[0] <= lineno <= t[1]]
                    type_name = max(enclosing, key=lambda t: t[0])[2] if enclosing else "<文件级>"
                    label = f"{type_name}.{owner['name']}" if owner else f"{type_name}.<无声明>"
                    key = f"{rel}::{label}"

                    # ⚠️ 这次调用**自己**透传了 `startDay:` ⇒ 默认实参根本没求值，
                    #    一次环境读都没发生 —— 那是最硬的一档「已交代」，
                    #    ①②两条判据都以它为前提（碑在 `FORWARD_LABEL` / `_forwards_start_day`）。
                    forwarded = _forwards_start_day(lines, lineno - 1, argcol)
                    is_private = any(d["private"] for d in chain)
                    has_sig = any(d["startday"] for d in chain)
                    # 判据①的收窄：private 小助手被同文件公开口转手 ⇒ 这次读照旧漏到 API 面上。
                    laundered = (_laundered_private_read(decls, lines, chain)
                                 if is_private and not forwarded else None)

                    if is_private and laundered is None:
                        verdict = "private"
                    elif has_sig and forwarded:
                        verdict = "startDay"
                    elif key in EXEMPT:
                        verdict = "豁免"
                        # ⚠️ `owner` 为 None（`<无声明>`）时退回整份文件 —— 那一档是旧口径，
                        #    今天三条豁免一条都走不到它，留着只为不崩。
                        span = (owner["start"], owner["end"]) if owner else (1, len(lines))
                        used_exemptions.setdefault(key, {})[span] = \
                            "\n".join(lines[span[0] - 1:span[1]])
                    else:
                        verdict = "✗"
                        # ⚠️ 三种坏法的**报错文案不一样**，⛔ 别合并成一句：
                        #    「签名都没有」的人要补形参，「签名有但没传」的人要补实参，
                        #    「挪进 private 助手」的人要动的是那条公开口 —— 说错了就是
                        #    把下一个人送去改一件没坏的东西（同 `broken` 那条碑）。
                        why = ("私有转手" if laundered
                               else "没透传" if has_sig else "无签名")
                        violations.append((rel, lineno, accessor, label, why, laundered))
                    sites.append((rel, lineno, accessor, label, verdict))
    return violations, sites, missing, used_exemptions, neighbors


def main():
    args = sys.argv[1:]
    # ⛔ 默认根跟着**脚本自己**走，不跟着 cwd 走。
    #    实测：`scripts/check-*.py` 今天共 **8 个**，含本文件在内**8 个全部**是这一句
    #    —— 那条「根随 cwd 分叉」的老账（`check-spending-basis.py` 文件头的三道防假绿）
    #    到此没有第二份。
    root = Path(__file__).resolve().parent.parent
    if "--root" in args:
        root = Path(args[args.index("--root") + 1]).resolve()
    census = "--census" in args

    violations, sites, missing, used, neighbors = scan(root)

    if missing:
        print(f"✗ 根目录不对：{root} 下没有 " + "、".join(f"{b}/" for b in missing))
        print("  这道门只在仓根形状下才有意义 —— 少一个 ROOT 就是少一半覆盖，打出来的 ✓ 是假的。")
        print("  · 默认根由脚本位置决定，正常不该走到这里；")
        print("  · 若是 `--root` 回放旧 commit：那份树里必须同时有 "
              + "、".join(f"{b}/" for b in ROOTS) + "。")
        return 1

    if census:
        print(f"`MonthPeriod` 八个口的调用点共 {len(sites)} 处（根：{root}）：")
        for rel, lineno, accessor, label, verdict in sites:
            print(f"  [{verdict:>8}] {rel}:{lineno}  {accessor}(  ← {label}")
        print(f"\n显式豁免 {len(EXEMPT)} 条：")
        for key, value in EXEMPT.items():
            # ⚠️ 容忍形状不对的表项（`malformed` 那条判据会点名报它）—— `--census` 是用来
            #    查现状的，⛔ 不该在这里崩掉，那样最需要它的那一刻反而看不到东西。
            expected, why = (value if isinstance(value, tuple) and len(value) == 2
                             else ("?（表项形状不对）", value))
            spans = used.get(key)
            # ⚠️ 印的是「摊在几**条声明**上」，不是「挡下几处调用」—— 登记数断言的是前者。
            mark = (f"在用 {len(spans)}/{expected} 条声明" if spans
                    else "⚠️ 没挡住任何检出")
            where = ("，首行 " + "、".join(f"{key.split('::', 1)[0]}:{s}"
                                          for s, _ in sorted(spans))) if spans else ""
            print(f"  [{mark}{where}] {key}\n      —— {why}")
        print(f"\n近邻 `MonthPeriod.isNatural`（⛔ 不在判据内，只数）"
              f"{len(neighbors)} 处 / 登记 {NEIGHBOR_EXPECTED} 处：")
        for rel, lineno, token in neighbors:
            print(f"  [    近邻] {rel}:{lineno}  {token}")
        print()

    # 假名单：豁免必须真的挡下至少一次检出（照 check-capability-registry 第 ③ 条断言）。
    stale = [k for k in EXEMPT if k not in used]

    # 登记数对不上：一条豁免摊在了几**条声明**上（⛔ 不是几处调用）。
    # ⚠️ 与「假名单」是同族的另一半，两者互不覆盖：假名单只在这条键抓到 **0** 条声明时说话，
    #    而这道门真正要挡的是「第 N+1 个」—— 键的粒度只到声明名，新加的同名声明
    #    （尤其 `init`：`declarations()` 让它的名字回落成 kind ⇒ 同类型上全部 `init` 塌成一个键）
    #    会**静默继承**为另一条写的理由，`used` 里多一条声明而三条反向判据一条都不响
    #    （实测：`SearchResultsView` / `MonthOverviewCard` 各加一条 init、`refresh` 加一条
    #    自带守卫的重载，改前三棵树全 exit 0；探针 K①②③）。
    # ⚠️ 数的是 `used[key]` 的**声明条数**而不是调用处数：同一条已论证过的声明里再多读一次
    #    月窗，理由原样成立 —— 那一档不该报红（`refresh` 今天就是 1 条声明 2 处调用）。
    # ⛔ 表项形状护栏：值必须是 `(声明条数, 理由)`。漏掉那个整数（照旧写成裸理由串）时，
    #    `EXEMPT[k][0]` 会取到理由的**第一个字**，登记数判据从此对着一个汉字比大小 ——
    #    那比不报还坏。所以先把形状本身判一遍，⛔ 不许它静默降级。
    malformed = [k for k, v in EXEMPT.items()
                 if not (isinstance(v, tuple) and len(v) == 2
                         and isinstance(v[0], int) and not isinstance(v[0], bool))]
    miscount = [] if malformed else [
        (k, len(used[k]), EXEMPT[k][0])
        for k in EXEMPT if k in used and len(used[k]) != EXEMPT[k][0]]

    # 前提消失：豁免的理由行里点名的源码事实，今天必须还在（见 `EXEMPT_PREMISES` 的碑）。
    # ⚠️ 这一条与「假名单」是两种坏法，互不覆盖：假名单答的是「这条豁免还挡不挡得下检出」，
    #    本条答的是「它给出的**理由**还成不成立」—— 守卫删光了，那处调用照样非 private、
    #    照样没有 startDay 形参 ⇒ 豁免照样挡得下，假名单那条一个字都不会说。
    # ⚠️⚠️ 搜索范围是**挡下检出的那条声明的体**，⛔ 不是整份文件（2026-08-25 收窄，
    #    理由与残留见 `EXEMPT_PREMISES` 的碑）：整文件口径答的是「这个文件里某处有这两个串」，
    #    而理由行说的是「`refresh` **开头**有」—— 把守卫剪进同文件另一个函数，旧口径原样打 ✓。
    orphan = [k for k in EXEMPT_PREMISES if k not in EXEMPT]
    broken = []
    for key, needles in EXEMPT_PREMISES.items():
        scopes = used.get(key)
        if not scopes:
            # 键在 `used` 里查不到 = 这条豁免本身已失配（文件没了 / 声明改名或标了 private）。
            # ⛔ 别在这儿另起一句报错：上面「假名单」那条的报错更对症，让它先说话。
            continue
        for needle, what in needles:
            # ⚠️ 报错必须说清是**哪一条**声明（`scopes` 是按声明分桶的表）：一个键可能摊在
            #    多条声明上，而坏的往往只是新加的那一条 —— 不说 span 就会指着一条守卫完好
            #    的声明说它「找不到守卫」，把下一个人送去改一条没坏的函数。
            missing_in = [s for s, body in scopes.items() if needle not in body]
            if missing_in:
                broken.append((key, needle, what, "不在这条声明里", missing_in))
                continue
            late_in = [s for s, body in scopes.items() if not _precedes_first_read(body, needle)]
            if late_in:
                broken.append((key, needle, what, "排在那次读之后", late_in))

    # 近邻 `isNatural` 的调用点数与登记数对不上（碑在 `NEIGHBOR_CALL` 那段）。
    neighbor_drift = len(neighbors) != NEIGHBOR_EXPECTED

    if violations or stale or malformed or miscount or broken or orphan or neighbor_drift:
        for rel, lineno, accessor, label, why, laundered in violations:
            if why == "没透传":
                # 判据②的后半截：签名收得到，可这次调用没把它递下去 ⇒ 默认实参照旧
                # 在这里求值，调用方换不掉那个值。文件头「② …调用方换得掉那个值」
                # 与「修法三条」首选那句「**并透传下去**」，说的就是这一行。
                print(f"✗ {rel}:{lineno} `{label}` 的签名收得到 startDay，"
                      f"但这次 `{accessor}(` 没把它传下去")
                print("    → 默认实参是在**调用点**求值的：少写一个 `startDay: startDay`，"
                      "这一句照旧偷偷读 `UserDefaults`，而调用方明明传了值也换不掉它。")
                print(f"    → 改成 `{accessor}(…, startDay: startDay)`（形参已经在签名里了，"
                      "补实参就行）。")
                print("    ⛔ 别把外层漏传靠内层蒙混：`range(of: start(of: d, startDay: x))` "
                      "这种写法本判据只看**顶层**那一层实参，内层那个不算。")
            elif why == "私有转手":
                dp, callers = laundered
                who = "、".join(f"`{n}`（{rel}:{s}）" for n, s in callers)
                print(f"✗ {rel}:{lineno} `{label}` 是 private，可它被同文件"
                      f"换不掉月窗的公开口转手了：{who}")
                print(f"    → 判据①放行的理由是「读不到外面去的口，读环境值是它自己的事」，"
                      f"而 `{dp['name']}` 这次读的**效果**经由上面那几条公开口原样漏到 API 面上"
                      "：调用方连 `startDay:` 这个词都写不出来（`extra argument in call`）。")
                print("    → 三选一：给那条**公开口**补 `startDay: Int = MonthPeriod.current` "
                      "形参并一路透传到这一行；或者在这一行显式写死一个**常量** "
                      "`startDay:`（⛔ 不是 `MonthPeriod.current` —— 那一句本门照旧放行，"
                      "可它把环境读原样搬到了实参上，一个字都没堵住）；"
                      "或者把那几条转手的公开口也标 `private`。")
                print("    ⛔ 别把这条读再往里挪一层 —— 换个 private 助手接着藏，这道门照样报。")
            else:
                print(f"✗ {rel}:{lineno} 非 private 的 `{label}` 读了 "
                      f"`{accessor}(`，而它的签名收不到 startDay")
        for key in stale:
            path = key.split("::", 1)[0]
            print(f"✗ 豁免表里这一条没挡下任何检出，它已经是一份假名单：{key}")
            if not (root / path).is_file():
                print(f"    → 这棵树里根本没有 {path}。"
                      "若是 `--root` 回放旧 commit：这张表描述的是**今天**的源码，"
                      "回放时它整体失配是正常的，看上面那几行违规就够了。")
            else:
                print("    → 文件在，但那个声明已经不是「非 private + 签名无 startDay + 读 MonthPeriod」了："
                      "改名 / 标了 private / 补了 startDay 形参 / 不再读 MonthPeriod，"
                      "四种可能任选其一 —— 核实后把这一行删掉。")
        for key in malformed:
            print(f"✗ `EXEMPT` 里这一条的值不是 `(声明条数, 理由)`：{key}")
            print("    → 每条豁免都要写清它**允许摊在几条声明上**（键的粒度只到声明名，"
                  "同名重载 / 同类型的第二条 `init` 会静默继承这条理由）。")
            print("    → 写成 `\"键\": (1, \"理由…\")`；今天三条全是 1。"
                  "⛔ 形状不对时登记数判据整条闭嘴，别让它带着一个错的期望值瞎报。")
        for key, actual, expected in miscount:
            path = key.split("::", 1)[0]
            where = "、".join(f"{path}:{s}" for s, _ in sorted(used[key]))
            if actual > expected:
                print(f"✗ 这条豁免今天摊在 {actual} 条声明上，表里登记的是 {expected} 条：{key}")
                print(f"    → 键的粒度只到「类型.声明名」，一条理由对该名字下的**每一条**声明生效"
                      "（`init` 更狠：它的名字回落成 kind ⇒ 同一个类型上的所有 `init` "
                      "无条件塌成同一个键）。")
                print(f"    → 多出来的那 {actual - expected} 条**静默继承**了为另一条写的免罪符 —— "
                      "没有人论证过它们，而这道门的立身之本正是「挡的是第 N+1 个」。")
                print(f"    → 这个键今天摊在这几条声明上（首行行号当场量的）：{where}。")
                print("    → 二选一：给新那条声明按下面的「修法三条」自己论证"
                      "（补 startDay / 标 private / 另起一条写得出理由的豁免键），"
                      "或者逐条核实它与原条同理由之后再把登记数改成今天这个数。")
                print("    ⛔ 别只把数字改大就走 —— 那正好是这条判据要挡的动作。")
            else:
                print(f"✗ 这条豁免登记了 {expected} 条声明，今天只摊在 {actual} 条上：{key}")
                print(f"    → 少掉的那 {expected - actual} 条已经不需要豁免了"
                      "（改名 / 标了 private / 补了 startDay 形参 / 不再读 MonthPeriod）——"
                      "与「假名单」同一种坏法，只是还没坏到整条键失配那一步。")
                print(f"    → 今天还摊着的是：{where}。核实后把登记数改成 {actual}。")
        for key in orphan:
            print(f"✗ `EXEMPT_PREMISES` 里这个键在 `EXEMPT` 里不存在，它的断言从此没人跑：{key}")
            print("    → 前提断言只对**真的挡下了检出**的豁免生效（搜索范围就是那条声明的体）。"
                  "键拼错 / 豁免已删而前提留着，都会让这几行变成一句没人查的绊线。")
            print("    → 二选一：把键改成 `EXEMPT` 里的那一个，或者把这条前提一起删掉。")
        for key, needle, what, kind, spans in broken:
            path = key.split("::", 1)[0]
            where = "、".join(f"{path}:{s}" for s, _ in sorted(spans))
            print(f"✗ 这条豁免的**理由**已经不成立（{what} {kind}），它现在是一句假话：{key}")
            if kind == "不在这条声明里":
                print(f"    → 理由行里点名的 `{needle}` 在 `{key.split('::', 1)[1]}` 这条声明的体内"
                      "已经找不到（被删掉、被改写、被注释掉，或者被挪去了同文件的别处）。")
            else:
                print(f"    → `{needle}` 还在这条声明里，但它排在这条声明**第一次**读 "
                      "`MonthPeriod.` 之后 —— 那次读因此不受它保护，而理由行写的是「开头」。")
            # ⚠️ 一个键可能摊在多条同名声明上，坏的常常只是新加的那一条 ——
            #    ⛔ 不指名就等于把下一个人送去改一条没坏的函数。
            print(f"    → 坏在这几条声明上（首行行号当场量的）：{where}。")
            print("    → 二选一：把那条前提改回去，或者删掉这条豁免、按上面的「修法三条」重新论证。")
            print("    ⛔ 别改成把理由行写软（「人工复核时请留意」那种）—— 那是把一件真承重的事"
                  "降级成免责声明，与这道门「挡的是第 N+1 个」的立身之本相反。")
        if neighbor_drift:
            print(f"✗ 近邻 `MonthPeriod.isNatural` 今天有 {len(neighbors)} 处调用，"
                  f"登记的是 {NEIGHBOR_EXPECTED} 处（根：{root}）")
            for rel, lineno, token in neighbors:
                print(f"    · {rel}:{lineno}  {token}")
            print("    → `isNatural` 也是一次环境读（`{ current == natural }`），但它**刻意不在**"
                  "八个口的判据里（理由见文件头「⛔ 八个口之外的两个近邻」）—— "
                  "⇒ 这几处一个都没有被上面那三条归属判据看过。")
            print("    → 先人工核新增的那一处：它是不是一个非 private、签名收不到 startDay 的公开口？"
                  "是就按「修法三条」修；确实该跟随用户设置就写下理由，再把 "
                  "`NEIGHBOR_EXPECTED` 改成今天这个数。")
            print("    ⛔ 别为了变绿直接改那个数，也别顺手把 `isNatural` 塞进 `ACCESSORS` —— "
                  "那样每一条正确签名都会报红（`startDay: Int = MonthPeriod.current` 本身就读它）。")
            print("    ⚠️ 若是 `--root` 回放旧 commit：这个数描述的是**今天**的源码，"
                  "回放时对不上是正常的。")
        if violations:
            print()
            print("修法三条，按顺序试：")
            print("  · 首选：给这个声明补一个 `startDay: Int = MonthPeriod.current` 形参并透传下去。")
            print("    ⭐「并透传下去」这半句现在有读者了：签名补上而调用点漏写 "
                  "`startDay: startDay`，本门照旧报红（上面那句「签名收得到…没把它传下去」）。")
            print("    默认值不变 ⇒ 生产调用点零改动，姿势照 "
                  "TransactionManager.periodTotals(containing:startDay:)。")
            print("  · 它本来就只给自己人用 → 标 `private`（链上任意一层 private 即可）。")
            print("    ⛔ 但**别只把这句读挪进一个 private 小助手了事**：那条助手要是被同文件"
                  "一条换不掉月窗的公开口转手，本门照旧报红（上面那句「被同文件…公开口转手了」）。")
            print("  · 它确实该跟随用户设置（视图 / 显示层），**或**：它刻意钉死了某个固定档"
                  "（比如恒自然月，调用点写 `startDay: 1`）→ 进本脚本 EXEMPT 并写下**为什么**。")
            print("    ⚠️ 钉死那一档**不会**让这一行自己变绿：本判据看的是**声明面**"
                  "（调用方能不能写出 `startDay:`），不是这一次调用读没读环境 —— "
                  "加不加 `startDay: 1`，本门的报文与 `--census` 逐字相同（探针 L⑭）。")
            print("  默认实参的来源见 finance/Services/MonthPeriod.swift:56-63。")
        return 1

    # ⛔ 一处调用都没扫到 = 配置错误，不是「契约满足」。
    if not sites:
        print(f"✗ 一处 `MonthPeriod.` 调用都没扫到（根：{root}）—— 这不可能是真的。")
        print("  多半是根指错了目录，或 --root 指向的树里没有源码。⛔ 不发绿灯。")
        return 1

    by = {}
    for *_, verdict in sites:
        by[verdict] = by.get(verdict, 0) + 1
    # ⚠️ 豁免那一格印**两个**数：`{处}` 是调用处、`{条声明}` 是登记数断言的那个粒度。
    #    ⛔ 别把它们读成一个数 —— 一条已论证的声明里可以有多处调用（`refresh` 就是 1 条 2 处）。
    exempt_decls = sum(len(v) for v in used.values())
    print(f"✓ MonthPeriod 默认实参契约满足：{len(sites)} 处调用全部有归属"
          f"（private {by.get('private', 0)} / 签名带 startDay {by.get('startDay', 0)} /"
          f" 显式豁免 {by.get('豁免', 0)} 处 = {len(EXEMPT)} 条表项摊在 {exempt_decls} 条声明上，"
          f"逐条与登记数相等）；近邻 `MonthPeriod.isNatural` {len(neighbors)} 处"
          f"（⛔ 不在判据内，只数）（根：{root}）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
