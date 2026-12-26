#!/usr/bin/env python3
"""冷启动首屏底色的机检 —— 「启动屏那一格与 `DS.Surface.page` 是不是同一个数」。

为什么需要这个脚本（2026-08-24，R-AI 修复批二 config#1 换来的）：
启动屏是 SpringBoard 在 App 进程起来**之前**画的那一屏，不归 SwiftUI 管 ——
宪章⑦的 `.background(DS.Surface.page)` 覆盖不到它。要让它和 App 页底同色，
只有一条路：`Info.plist` 的 `UILaunchScreen.UIColorName` 指向资产目录里的一个 color set。

⚠️ 而这一步**破了一条写在代码里的既定决策** —— `DesignSystem.swift` 的
「为什么不去 Assets.xcassets 建 color set」那段（token 全留在一个文件里，改一个数
就是改一行代码、diff 看得见；asset catalog 里的颜色是 JSON 分量，评审时谁也看不出改了什么）。
破例就得把破例的代价接住：`Surface.page` 从此有**两份真值**，能静默漂移。
⭐ 这个脚本就是那道闸 —— 它唯一的职责是让那两份真值**不许漂**。

断言（每条都对应一种「看上去没事、冷启动时露馅」的坏法）：
  1. colorset 的两槽分量与 `DesignSystem.swift` 里 `Surface.page` 的两个 hex **逐分量相等**。
     不等 = 冷启动首屏与随后的 App 页底差一个台阶（对比度很小、极易看漏，正是它危险的地方）。
  2. colorset 恰好两槽（基本档 + luminosity dark），**不许**多出 contrast 档。
     `Surface.page` 是 `Color(light:dark:)`、增强对比度两槽留空 = 回落基本档；
     colorset 里多一档就是又造了一份没有代码对应物的真值。
  3. 两槽都是 **sRGB**。Xcode 的取色器默认可能落成 Display P3 ——
     而 `DesignSystem.swift` 的 `UIColor(red:green:blue:alpha:)` 拼的是 sRGB 分量，
     色空间不同 = 同一组数字画出两个颜色。
  4. `Info.plist` 的 `UILaunchScreen.UIColorName` 逐字指向这个 colorset 的名字。
     改名只改一边 = 启动屏静默回落系统默认底（不报错、不崩、只是又白了一屏）。
  5. **整个 `INFOPLIST_KEY_UILaunch*` 家族**都不许出现在**任何一份构建设置源**里 ——
     ⚠️⚠️ **射程 = `project.pbxproj` ＋ 全仓每一份 `.xcconfig`**（2026-08-25 扩；
     `.git` / `.claude` 两个目录不下 —— 后者底下躺着整份仓库的 worktree 副本）。
     2026-08-25 前这一条**只读 pbxproj 一个文件**，而它够用的理由（「全仓零 `.xcconfig`」）
     只写在下面断言 6 的散文里、**没有任何可执行读者**。于是有一条静默逃逸口：
     把同一行写进 `Config/Shared.xcconfig`、在主 App 两个 config 上挂
     `baseConfigurationReference` —— 旧门原样 **exit 0**，还照旧印「整族 0 处」
     （实测，探针 lb-A / lb-A2；同一行**直接**写进 pbxproj 的阳性对照当场 exit 1）。
     ⛔ **找到 `.xcconfig` 本身不报红**：把构建设置搬进 xcconfig 是正当重构，
     这道门的正确反应是射程跟着扩大（探针 lb-E：新增一份与启动屏无关的 xcconfig ⇒ 照旧绿）。
     ⭐ 配一条**射程自检**：pbxproj 里每一处 `baseConfigurationReference` 都必须能按
     它的 UUID 在 `PBXFileReference` 段查到，且那条 file ref 的 `path` / `sourceTree`
     解析出来**恰好是上面扫过的某一份**仓内 `.xcconfig`；查不到 / 指到仓外 / 对不上号
     一律报红 —— 那种情况下上面这一圈是真的漏了（探针 lb-D / lb-D2 / lb-D3）。
     ⚠️⚠️ **2026-08-25 前这一条只比 basename**（`{p.name for p in xcconfigs}` +
     `named not in known_xcconfigs`），于是「基配置在仓外 + 仓内任何角落有一份**同名**
     `.xcconfig`」这一档整个逃逸：自检被诱饵满足、断言 5 扫的是诱饵、成功那一行还把
     **诱饵的路径**当作已覆盖的射程印出来 ⇒ 旧门原样 **exit 0**（实测，lb-D2 / lb-D3）。
     而这条引用指向哪儿**就明写在同一份 pbxproj 里**（`path = "../outside/Shared.xcconfig";
     sourceTree = SOURCE_ROOT;`），脚本早已整份读进内存 —— 判到底的那个字段一直在手里没用。
     ⭐ 旧探针 lb-D 之所以是红的，只因为它挑的名字在仓内**恰好没有**同名文件；
     名字碰撞那一支从来没被跑过。⛔ 别再拿 lb-D 当这条自检的验收 —— 它只盖了真假两侧里的一侧。
     ⚠️ **符号链接不归这条自检管**（旧文档把它与「仓外」并列，是错的）：仓内一份指向仓外的
     `Config/Shared.xcconfig` 符号链接实测**是红的**，而红在断言 5 —— `path.read_text()`
     会跟着链接读到真内容、当场抓住那一行。⛔ 别把两件事写成一句。
     ⚠️ 已知的相邻空白（本条**不**覆盖，⛔ 别装作覆盖了）：仓内 xcconfig 里的
     `#include "../外面.xcconfig"` 同样出射程，今天零读者。
     ⚠️⚠️ 2026-08-25 前这一条只数 `INFOPLIST_KEY_UILaunchScreen_Generation` 一个字面串。
     `_Generation` 把 `UILaunchScreen` 生成成一个空 dict（Xcode 的 CoreBuildSystem.xcspec
     原文 "to an empty dictionary"，`Type = Boolean`），生成的那份会**盖掉** Info.plist
     里手写的这份 —— 加回来当场无症状，只有冷启动首帧能看出来。
     而它的**同族兄弟** `INFOPLIST_KEY_UILaunchStoryboardName`（xcspec `Type = String`，
     "sets the value of the UILaunchStoryboardName key … to the value of this build setting"）
     是 Xcode 自己的模板在「给这个工程加一张启动 storyboard」时会**亲手写下**的那一行
     （`Cocoa Touch App Base.xctemplate` 的 `SharedSettings`），从这道门落地（2026-08-24）起
     就不在它的视野里 —— 而 docstring 当时**已经点了这个名字**，读起来像已经想过。
     ⇒ 判据改成**整族前缀匹配**（`UILAUNCH_ANY`）：命中任何一条即红。
     口径实数（Xcode 26.6，`strings SWBCore | grep -c '^INFOPLIST_KEY_'`）：全部 **96 个**
     `INFOPLIST_KEY_*` 里，`UILaunch` 家族恰好 **2 条** —— `_Generation` 与
     `UILaunchStoryboardName`，两条都与手写 `UILaunchScreen` 敌对 ⇒ 白名单为空。
     ⚠️ 别改用 `INFOPLIST_KEY_UILaunchScreen_UIColorName`：那 96 条里没有这一条，
     字面串在整个 Xcode.app 下零命中，写了不生效。
     ⚠️ **连 `_Generation = NO;` 都要看取值再判**：xcspec 说它是 Boolean，`NO` 是关着的档
     ⇒ 那一档放行（否则是与本条相反方向的假红）。⛔ 但**只有** `_Generation = NO` 这一档
     豁免：String 型的 `UILaunchStoryboardName` 无论取什么值一律红（空串是否会写键、
     以及它到底盖不盖得掉 `UILaunchScreen`，本仓**没有实拍证据**，粗糙的一侧留在假阳）。
  6. `INFOPLIST_FILE = finance/Info.plist;` 的**归属**：主 App（target `finance`）的
     **每一个** build config 里各**恰好 1 处**，主 App 之外**0 处**。
     ⭐ 这一条答的是断言 **4 与 7** 的前提（读源 plist 的就这两条）：它们读的是仓内那份
     **源** plist，而主 App 两个
     config 同时开着 `GENERATE_INFOPLIST_FILE = YES`（全仓 **10 处**，全是 `YES`）与
     `INFOPLIST_FILE = finance/Info.plist`（**2 处**）⇒ 产物是**合并结果**，
     源文件 ≠ 构建真正吃的那一份。少了这条断言，「`INFOPLIST_FILE` 改指别的 plist」和
     「两行 `INFOPLIST_FILE` 整删」两种坏法这道门都看不见（实测，探针 ③④）。
     ⚠️⚠️ **判据是归属不是总数**（2026-08-25 换）。旧判据是「全仓恰好 2 处」，
     它认不出**归属漂移**：把那两行从主 App 剪进 widget 的两个 config，总数仍是 2 ⇒
     旧门原样 **exit 0**，成功那一行还照旧印「= 主 App 的 Debug + Release」这句**假话**
     （实测，探针 lb-B）。而此时主 App 已经一处 `INFOPLIST_FILE` 都没有，
     `GENERATE_INFOPLIST_FILE = YES` 会整份生成，手写的 `UILaunchScreen` 连同
     `CFBundleURLTypes` 一起消失。
     ⛔ 两个 config 的 UUID **刻意不写死在脚本里**（今天是 Debug `036B2202…` /
     Release `036B2203…`，2026-08-25 实数）—— Xcode 重建 config 对象就会假红。
     脚本现场从 `Build configuration list for PBXNativeTarget "finance"` 那张表解出来，
     成功那一行把解到的 config 名逐个印出来。
     ⚠️ 「多一个 target 也用这份源 plist」这个**单向**坏法照旧红（落进「主 App 之外 0 处」
     那一半），报错换成了更对症的一句。先想清楚它要不要同一屏启动底，再来放宽这条。
  7. 源 `finance/Info.plist` 顶层**不许**出现 `UILaunchStoryboardName` /
     `UILaunchScreens` / `UILaunchStoryboards`。四个 `UILaunch*` 键在 iOS 26.5 模拟器
     runtime 的 `UIKitCore` 里**都在**（逐个 `strings | grep -x` 实读），
     而同屏挂两套启动屏声明是纯粹的歧义。
     ⚠️ **「`UILaunchStoryboardName` 到底盖不盖得掉 `UILaunchScreen`」本仓没证过** ——
     静态判不出优先级，也没做过首帧实拍。这条断言站的不是优先级，是「别让两套并存」。
     ⛔ 别在别处把那个优先级当已知写进注释。

⛔ 这个脚本管不到的那两半：
   ① **屏幕上真的是这个颜色吗** —— 首帧实拍（浅/暗各一次，取中心像素），归回归阶段的
      模拟器验收。两个方向刻意不对称：它绿了不等于首帧对，它红了一定是配置漂了。
   ② **产物 Info.plist 读回** —— 断言 6 只证明「源 plist 接在构建上」，没证明「合并出来的
      那一份里 `UILaunchScreen` 还是手写的这份」。⚠️ 这半边**曾经做过一次**（📗-⑫ 验收当天
      `plutil -p` 读回 `"UILaunchScreen" => {"UIColorName" => "LaunchBackground"}`，明写
      「不是空 dict」），但那是一次性人工动作，**没沉淀成常驻门**。
      ⛔ 刻意不在本脚本里接：它今天是九道 `check-*.py` 里能在**零构建的干净 checkout** 上跑的
      一道，接产物就要连带背上 `check-appintents-metadata.py` 的 `find_default_app()` 已经付过的两笔学费
      （找最新 `.app` + 一道陈旧闸），而那支脚本在找不到产物时是 `raise SystemExit` 直接红 ——
      一道常驻门不该有「没 build 就红」这种态。要接就走 `--product <path>` 的 opt-in 形状。

## 先红后绿（七个探针，2026-08-25 本机实跑；树全部来自 `git archive HEAD`，HEAD=`96d91b2`）

⚠️ 「旧门」= 本轮之前那一版（断言只到 5，且只数 `_Generation` 一个字面串）。
   ①②③④ 四档旧门**全部 exit 0** —— 而且照旧印那句让人放心的
   「pbxproj 里没有会盖掉它的 `INFOPLIST_KEY_UILaunchScreen_Generation`」。

  ①  pbxproj 两处 `INFOPLIST_FILE` 后各插 `INFOPLIST_KEY_UILaunchStoryboardName = LaunchScreen;`
      （字面值不是编的：Xcode 自己的 `Cocoa Touch App Base.xctemplate` 的 `SharedSettings`
      就是这一行）          → 旧门 **0** / 新门 **1**（断言 5 整族）
  ①' 同位置插 `INFOPLIST_KEY_UILaunchScreen_Generation = NO;`
                            → 旧门 **1**（假红，`count()` 不看取值）/ 新门 **0**，
                              且成功那一行把这条关着的档**印出来**
  ①″ 同位置插 `… _Generation = YES;`（正对照，旧门唯一看得见的那一档）
                            → 旧门 **1** / 新门 **1**
  ②  源 `finance/Info.plist` 写进 `UILaunchStoryboardName = "LaunchScreen"`
                            → 旧门 **0** / 新门 **1**（断言 7）
  ③  两处 `INFOPLIST_FILE` 改指 `finance/Info-Other.plist`（源 `finance/Info.plist` 一个字节不动）
                            → 旧门 **0** / 新门 **1**（断言 6）
  ④  两行 `INFOPLIST_FILE` 整删（`GENERATE_INFOPLIST_FILE = YES` 留着）
                            → 旧门 **0** / 新门 **1**（断言 6）
  ⑤  正对照（原有断言 1 仍活）：colorset 浅槽 `red` 由 `0xF5` 改成 `0x00`
                            → 旧门 **1** / 新门 **1**
  ⭐ ③④ 是这一批里**唯一不依赖任何优先级猜测**的两档：它们证的不是「谁盖得掉谁」，
     而是「这道门读的那份文件，压根不是构建吃的那份」—— 而那一档的产物后果是本仓
     已实测过的最重那档（`UILaunchScreen` 整项缺失 → 浅暗都是 #000000 + 信箱模式，见下文）。

## 先红后绿（承重前提那一批，九棵树，2026-08-25 本机实跑；`git archive HEAD`，HEAD=`09c5e70`）

⚠️ 「旧门」= 把承重前提焊进代码**之前**那一版（断言 5 只读 pbxproj；断言 6 只数全仓总数）。
   ⚠️ 每棵树里都放了两份脚本（新门 + `git show HEAD:` 出来的旧门），两个退出码都是真实
   `echo $?`，⛔ 不是管道假象。

| 树 | 改动 | 旧门 | 新门 |
|---|---|---|---|
| lb-base | 干净 HEAD | 0 | **0** |
| **lb-A** | `Config/Shared.xcconfig` 写 `INFOPLIST_KEY_UILaunchStoryboardName = LaunchScreen`，主 App 两个 config 各挂一行 `baseConfigurationReference` | **0**（且照旧印「整族 0 处」）| **1** |
| **lb-A2** | 同上，换成 `INFOPLIST_KEY_UILaunchScreen_Generation = YES` | **0** | **1** |
| lb-Actl | 阳性对照：`…StoryboardName` 那一行**直接**进 pbxproj | 1 | 1 |
| lb-A2ctl | 阳性对照：`…_Generation = YES` 直接进 pbxproj | 1 | 1 |
| **lb-B** | 两行 `INFOPLIST_FILE = finance/Info.plist;` 从主 App 两个 config **剪进** widget 的两个（全仓总数仍是 2）| **0**（成功行还印「= 主 App 的 Debug + Release」）| **1** |
| lb-C | 连 `INFOPLIST_FILE` 一起搬进 xcconfig（**整体**迁移）| 1（断言 6 自报「有 0 处」）| 1 |
| **lb-D** | `baseConfigurationReference` 指向 `Outside.xcconfig`，而仓内没有这份文件 | **0** | **1**（射程自检）|
| **lb-E** | **零假红对照**：新增一份与启动屏无关的 `Config/Shared.xcconfig`（`SWIFT_STRICT_CONCURRENCY`）并挂上 | 0 | **0** |

⭐ lb-Actl / lb-A2ctl 证明门本来就认得那两行 ⇒ lb-A / lb-B 的旧门 0 是**射程**问题，不是判据问题。
⭐ lb-C 与 lb-A 的对比说明只有**部分**迁移能穿门：整体迁移会撞上断言 6（等于自报），
   而「启动键进 xcconfig、`INFOPLIST_FILE` 留在 pbxproj」这一档旧门完全看不见。
⭐ lb-E 是这一批的**收敛条件**：一处假红都不许新增 —— 引入 xcconfig 本身永远不该报红。
⚠️⚠️ **上面这一批每棵树都要按真 Xcode 形状建**：挂 `baseConfigurationReference` 的同时
   必须在 `PBXFileReference` 段里加上那条 file ref（`path` + `sourceTree`）—— Xcode 自己
   就是这么写的。只注一行 `baseConfigurationReference = <编出来的 UUID>` 而不加 file ref
   的树**不是** lb-A/lb-E，那是下面的 lb-D3（悬空 UUID），它在新门下必红。

## 先红后绿（射程自检改按 pbxproj 结构解析那一批，七棵树，2026-08-25 本机实跑；HEAD=`c4c9c75`）

⚠️ 这里的「旧门」= `git show HEAD:` 出来的那一版（射程自检**只比 basename**）。
   两个退出码都是各自树里真实的 `echo $?`。

| 树 | 改动 | 旧门 | 新门 |
|---|---|---|---|
| **lb-D2** | 真 Xcode 形状：`PBXFileReference` 明写 `path = "../outside/Shared.xcconfig"; sourceTree = SOURCE_ROOT;`，仓外那份写 `INFOPLIST_KEY_UILaunchScreen_Generation = YES`；仓内另有一份完全正当的 `Config/Shared.xcconfig` | **0**（成功行把 `Config/Shared.xcconfig` 印成射程）| **1** |
| **lb-D3** | 悬空 UUID：只挂 `baseConfigurationReference`、`PBXFileReference` 段里查无此 UUID；仓内放一份同名诱饵 `docs/sample/Shared.xcconfig` | **0**（成功行把诱饵印成射程）| **1** |
| lb-D4 | 真 file ref、`path = Config/Outside.xcconfig` 形状对，但那份文件不存在（`hits == 0`）| 1 | 1 |
| lb-D5 | `path` 只写 basename（`sourceTree = "<group>"`），仓内有**两份**同名（`hits == 2`）| **0** | **1** |
| lb-D6 | `sourceTree = "<absolute>"`、`path = /etc/Shared.xcconfig`，仓内有同名诱饵 | **0** | **1** |
| lb-D7 | `path = "./../outside/Shared.xcconfig"`（前导 `./` 混着 `..`），仓内有同名诱饵 | **0** | **1** |
| lb-E2 | **零假红对照**：仓内正当引入 `Config/Shared.xcconfig` 并按真形状（file ref + 挂上）接线 | 0 | **0** |

⭐ lb-D2/D3 是这条自检真正的洞：旧判据 `{p.name for p in xcconfigs}` 只比 basename，
   仓内放一份同名诱饵就把它喂饱了。⛔ 旧探针 lb-D 盖不住这一档 —— 它挑的名字在仓内
   **恰好没有**同名文件，走的是「抓到 0 份」那一支。
⭐ **符号链接那一档（lb-Sym）实测两门都是 1，但它不归射程自检管**：仓内
   `Config/Shared.xcconfig -> 仓外/Shared.xcconfig`，`xcconfig_files()` 扫得到它、
   `path.read_text()` 跟着链接读到真内容 ⇒ 红在**断言 5**，报的是
   「`Config/Shared.xcconfig` 里出现了 `INFOPLIST_KEY_UILaunchScreen_Generation = YES`」。
   ⛔ 别再把「符号链接」和「仓外」并列写进射程自检的正文（旧文档就是那么写的，是错的）。
⭐ **零假红回归**：lb-base / lb-A / lb-A2 / lb-Actl / lb-A2ctl / lb-B / lb-C / lb-D / lb-E
   九棵旧树在新门下逐棵回跑，退出码与**本批口径的旧门**（`git show HEAD:`，射程已含
   xcconfig）**逐棵相同**：0 / 1 / 1 / 1 / 1 / 1 / 1 / 1 / 0。
   ⚠️ 与上一张表读到的数不一样是**正常的**：那张表的「旧门」是更早那一版（射程只读
   pbxproj），lb-A / lb-A2 在它下面才是 0。⛔ 两张表的「旧门」不是同一份脚本，别串着读。
   ⇒ 这一批只把「这条引用指到哪儿」判准了，一处判据都没动。

⚠️⚠️ **产物后果只许引实拍在案的那一档**：lb-A 用的 `UILaunchStoryboardName`
   **本仓没有首帧实拍**（断言 5 与 7 的正文里各写了一遍「没有实拍证据」）——
   ⛔ 别把它的后果写成已知。要给后果就引 lb-A2 那一档（`_Generation = YES` ⇒ 空 dict
   ⇒ 浅 #FFFFFF / 暗 #000000，下面三组实拍在案）。⇒ 会静默逃逸的那两档里，
   **有实拍后果的那一档（lb-A2）也在内**，所以这个洞的分量不靠猜。

⭐ 首帧实拍 2026-08-24：**浅 #F5F4F1 / 暗 #171614**，机器 83CF1E18
   （`83CF1E18-64D5-4989-AFB0-20BE76A7C49B`，iphone16p(ios26)，iOS 26.1，屏 1206×2622；
   产物是那天 HEAD 的 Debug-iphonesimulator 构建）。两档都与 `Surface.page` 的两个 hex
   **逐分量相等**。⚠️ 这是**一次点测**，本脚本并不复检它 —— 上面那句「它绿了不等于首帧对」照旧成立。
   · **取帧判据刻意不看颜色**（看颜色就成了循环论证）：数「与稳定态同色的像素有多少个」——
     杀后的桌面帧只有 1387（浅）/ 3016（暗）个偶然撞色的散点，App 窗口一出现就跳到
     262318 / 414663 个并连成一块。差一百倍以上，「窗口出现后的第一帧」没有歧义。
     ⚠️ 那一帧是 zoom-open 动画里从图标长出来的**小圆角窗**，窗内已经是启动底色，
     但**还没盖住屏幕几何中心** —— 所以「取中心像素」要么取窗内中心、要么等窗铺满，⛔ 别硬取帧中心。
   · 铺满后整屏 **98.36%** 的像素就是这个值（逐通道容差 2）；剩下的 1.64%
     （浅 51789px / 暗 51718px）全在状态栏＋灵动岛（y≤200，45341 / 45277px）
     和 Home 指示条（y 2583–2597，6448 / 6441px）—— 启动屏本身是一整块实色，没有渐变。
   ⚠️ **定色只能用 `simctl io screenshot`（无损 PNG），⛔ 视频帧不能当色源**：
     `simctl io recordVideo` 出的是 h264 / yuv420p / **color_range=tv**，同一屏抽出来读成
     #F4F2F0（浅）/ #161312（暗），比无损 PNG 各差 (1,2,1) / (1,3,2) 个台阶 —— 拿它对期望值
     会假红。视频只配用来定「是哪一帧」（`ffmpeg -vsync 0`；⛔ 别用 `-vf fps=N`，
     recordVideo 的时间戳是坏的）。

⭐ 同日顺带钉死「这道闸看住的东西真丢了会退到什么底」—— 上面那句「系统默认底」以前是**假设**，
   现在是三组实测（都拿**产物副本**改 Info.plist 跑的，⛔ 仓内 `finance/Info.plist` 一个字节没动）：
   · `UIColorName` 指向一个**不存在的名字**（= 断言 4 说的「两边改名只改一边」）
     → 浅 **#FFFFFF** / 暗 **#000000**。
   · `UILaunchScreen` = **空 dict**（= 断言 5 要防的那份 `_Generation` 产物）
     → 同上，浅 **#FFFFFF** / 暗 **#000000**。⇒ 这两种坏法在屏幕上**长得一模一样**。
   ⚠️ 所以断言 4 那句「只是又白了一屏」只在**浅档**成立；**暗档是整整黑一屏**。
     回落也**不是**「差一个台阶」那种细账：#FFFFFF 对 #F5F4F1 差 10/11/14，
     #000000 对 #171614 差 23/22/20 —— 醒目到不可能看漏，危险的是没人冷启动去看。
   · `UILaunchScreen` **整项删掉** → 浅暗**都是 #000000**（这一档**不跟随外观**），
     且 App 当场进信箱模式（上 78px / 下 407px 黑边）—— 印证代码里
     「⛔ 不是只丢一个颜色那么轻」那句报错。

用法：
    python3 scripts/check-launch-background.py     # 0 = 全绿
"""

from __future__ import annotations

import json
import os
import plistlib
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

TOKEN_FILE = ROOT / "finance" / "DesignSystem.swift"
COLORSET_NAME = "LaunchBackground"
COLORSET = ROOT / "finance" / "Assets.xcassets" / f"{COLORSET_NAME}.colorset" / "Contents.json"
INFO_PLIST = ROOT / "finance" / "Info.plist"
PBXPROJ = ROOT / "finance.xcodeproj" / "project.pbxproj"

# `static let page  = Color(light: 0xF5F4F1, dark: 0x171614)`（两个空格是原文，用 \s* 兜住）
PAGE_TOKEN = re.compile(
    r"static\s+let\s+page\s*=\s*Color\(\s*light:\s*0x([0-9A-Fa-f]{6})\s*,"
    r"\s*dark:\s*0x([0-9A-Fa-f]{6})\s*\)"
)

# ── 断言 5：整个 `INFOPLIST_KEY_UILaunch*` 家族 ────────────────────────
# ⚠️ 两条正则**必须配对使用**：`UILAUNCH_ANY` 数「提到几次」，`UILAUNCH_ASSIGN` 数
#    「读得出取值的有几次」。两个数不相等 = 有一处写法我认不出来（多行值、变量插值……）
#    ⇒ 按「读不出取值」报红，⛔ 不静默放过（粗糙的一侧留在假阳）。
UILAUNCH_ANY = re.compile(r"\bINFOPLIST_KEY_UILaunch\w*")
# ⚠️ **两种终止符，按文件类型选**：pbxproj 的赋值一律 `;` 收尾；`.xcconfig` 的以**行尾**收尾。
#    ⛔ 别把两者合成一条「`;` 可选」的正则 —— pbxproj 里「有 `=` 没 `;`」本身就是一种
#    「我认不出来」，那一档必须落进上面 ANY≠ASSIGN 的假阳里，不许被相同的正则吞掉。
UILAUNCH_ASSIGN = re.compile(r"\b(INFOPLIST_KEY_UILaunch\w*)\s*=\s*([^;\n]*);")
#    ⚠️ xcconfig 那条**吃到行尾**，于是行尾注释（xcconfig 的注释也是 `//`）会被卷进取值里
#    ⇒ `… _Generation = NO  // 关着` 会落成红。已知的粗糙面，⛔ 留在假阳侧别去修软它。
UILAUNCH_ASSIGN_XCCONFIG = re.compile(r"\b(INFOPLIST_KEY_UILaunch\w*)[ \t]*=[ \t]*([^\n]*)")
# 唯一放行档：xcspec 里 `_Generation` 是 `Type = Boolean`，`NO` 就是关着的档。
# ⛔ 别把这张表扩到 String 型的 `UILaunchStoryboardName` —— 那一族取什么值都算红。
UILAUNCH_INERT = {"INFOPLIST_KEY_UILaunchScreen_Generation": {"NO"}}

# ⛔ `os.walk` 不下这两个目录：`.git` 不必说，`.claude/worktrees/` 底下躺着**整份仓库的副本**
#    （今天 4 份），扫进去等于把别人的树当成本仓的构建设置。
SKIP_DIRS = {".git", ".claude"}

# ── 断言 5 的**承重前提**：pbxproj 里的 `baseConfigurationReference` 必须指得到仓内的 xcconfig ──
# ⚠️⚠️ **判据是 `PBXFileReference` 的 `path`，⛔ 不是 `/* 注释 */` 里的文件名**（2026-08-25 换）。
#    旧判据是 `{p.name for p in xcconfigs}` + `named not in known_xcconfigs` —— 只比 basename、
#    从不比路径。于是「基配置在仓外 + 仓内任何角落有一份**同名** `.xcconfig`」这一档，
#    自检被诱饵满足、断言 5 扫的是诱饵、成功那一行还把诱饵的路径当作已覆盖的射程印出来：
#    旧门原样 **exit 0**（实测，探针 lb-D2 / lb-D3）。而 pbxproj 里明写着这份文件在哪儿
#    （`path = "../outside/Shared.xcconfig"; sourceTree = SOURCE_ROOT;`），脚本早已整份读进内存。
#    ⭐ 旧探针 lb-D 之所以是红的，只因为它挑的名字在仓内**恰好没有**同名文件 ——
#    名字碰撞那一支从来没被跑过（lb-D2 就是补上的那一支）。
# ⚠️ UUID 现在是**捕获组**：先按它去 `PBXFileReference` 段查这条引用到底指哪份文件；
#    查不到（悬空 UUID）一律红 —— 那是「读不懂就报红」（同断言 5 的 ANY≠ASSIGN 那条）。
# ⚠️ 名字注释仍然解析，但**只用来把报错说得像人话**，不再承重。
BASE_CONFIG_REF = re.compile(
    r"baseConfigurationReference\s*=\s*(?P<uuid>[0-9A-Fa-f]{24})"
    r"(?:\s*/\*\s*(?P<name>[^*]*?)\s*\*/)?\s*;")

# `PBXFileReference` 正文里的两个字段。⚠️ 值可能带引号（`path = "../x.xcconfig";`），
# 也可能不带（`path = Config/Shared.xcconfig;`）—— 两种都是 Xcode 会写出来的形状。
PBX_FILEREF_PATH = re.compile(r"\bpath\s*=\s*(?:\"([^\"]*)\"|([^;\s]+))\s*;")
PBX_FILEREF_SOURCETREE = re.compile(r"\bsourceTree\s*=\s*(?:\"([^\"]*)\"|([^;\s]+))\s*;")
# ⛔ **刻意不做 `PBXGroup` 树回溯**：`sourceTree = "<group>"` 的 `path` 要顺着父 group
#    一层层往上拼，而本仓的组是 `PBXFileSystemSynchronizedRootGroup`（`objectVersion = 77`），
#    回溯成本高、且每一层都是新的假红面。这里改用一条**可判定、失误一律偏假阳**的规则：
#    `sourceTree` 必须是下面这两种之一（都以「仓内某处」为基准），`path` 不许含 `..`，
#    且全仓扫到的 `.xcconfig` 里**恰好一份**的仓内相对路径以这个 `path` 收尾。
#    其余（`"<absolute>"` / `DEVELOPER_DIR` / `SDKROOT` / `BUILT_PRODUCTS_DIR` / 含 `..` /
#    匹配 0 份或 ≥2 份）一律红 —— 那几档要么真的出了射程，要么本脚本对不上号。
IN_REPO_SOURCE_TREES = {"<group>", "SOURCE_ROOT"}

# ── 断言 6：断言 4 与 7 读的那份源 plist，就是构建真正吃的那一份 ──────────
# ⚠️ 判据不是「全仓总数 == 2」而是「**主 App 的每个 config 各恰好 1 处、别处 0 处**」——
#    总数判据认不出**归属漂移**：把两行从主 App 剪到 widget 的两个 config，总数仍是 2
#    （实测，探针 lb-B：旧判据 exit 0，还照旧印「= 主 App 的 Debug + Release」这句假话）。
# ⛔ 两个 config 的 UUID **刻意不写死在这里**：Xcode 重建 config 对象就会假红。
#    现场从 `Build configuration list for PBXNativeTarget "finance"` 那张表解出来（`main()`）。
MAIN_APP_TARGET = "finance"
MAIN_APP_INFOPLIST_LINE = re.compile(r"^[ \t]*INFOPLIST_FILE = finance/Info\.plist;[ \t]*$", re.M)

# pbxproj 的对象切法：`/* Begin X section */ … /* End X section */` 之间，
# 相邻两个「24 位十六进制 + /* 注释 */ = {」对象头之间就是一个对象的正文。
# ⛔ 刻意**不做花括号配平**：值里带 `{` 的构建设置（shell 脚本等）会把配平带歪，
#    而本脚本只需要「这段正文里有没有那一行」，切粗一点的代价落在假阳侧。
PBX_OBJECT_HEAD = re.compile(r"^\t*([0-9A-Fa-f]{24}) /\* (.*?) \*/ = \{", re.M)
PBX_BUILD_CONFIGS = re.compile(r"buildConfigurations\s*=\s*\((.*?)\);", re.S)
PBX_UUID_ENTRY = re.compile(r"([0-9A-Fa-f]{24})\s*/\*\s*(.*?)\s*\*/")

# ── 断言 7：源 plist 顶层不许并存第二套启动屏声明 ──────────────────────
RIVAL_PLIST_KEYS = ("UILaunchStoryboardName", "UILaunchScreens", "UILaunchStoryboards")


def hex_to_rgb(hex6: str) -> tuple[int, int, int]:
    """按 `DesignSystem.swift` 里 `UIColor(red:green:blue:alpha:)` 那段的拆法拆分量。"""
    value = int(hex6, 16)
    return ((value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF)


def component_to_byte(raw) -> int | None:
    """把 colorset 的一个分量归一成 0-255 的整数。

    ⚠️ 刻意认三种写法：Xcode 的取色器会按心情写成 `"0xF5"` / `"245"` / `"0.961"`，
    三种都是合法的 asset catalog 分量。只认一种 = 用户在 Xcode 里点一下就假红。
    浮点那档会有 1/255 的量化误差，所以是 round 不是 int。
    """
    if isinstance(raw, (int, float)) and not isinstance(raw, bool):
        text = repr(raw)
    elif isinstance(raw, str):
        text = raw.strip()
    else:
        return None
    try:
        if text.lower().startswith("0x"):
            return int(text, 16)
        if "." in text:
            return round(float(text) * 255)
        return int(text, 10)
    except ValueError:
        return None


def xcconfig_files() -> list[Path]:
    """全仓 `.xcconfig`。今天 **0 份**（2026-08-25 实数）——**这个 0 就是断言 5 的射程前提**。

    ⛔ 找到 `.xcconfig` **不报红**：把构建设置搬进 xcconfig 是完全正当的重构，
    这道门的正确反应是**射程跟着扩大**（下面断言 5 对每一份都跑一遍），
    不是逼下一个人把文件删掉。
    """
    out: list[Path] = []
    for dirpath, dirnames, filenames in os.walk(ROOT):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        out += [Path(dirpath) / n for n in filenames if n.endswith(".xcconfig")]
    return sorted(out)


def pbx_section(text: str, name: str) -> str | None:
    """pbxproj 里 `/* Begin <name> section */ … /* End <name> section */` 之间那段。"""
    m = re.search(r"/\* Begin " + name + r" section \*/(.*?)/\* End " + name + r" section \*/",
                  text, re.S)
    return m.group(1) if m else None


def pbx_objects(section: str) -> dict[str, tuple[str, str]]:
    """把一段 section 切成 `{uuid: (注释名, 正文)}`。正文含对象头自己那一行。"""
    heads = list(PBX_OBJECT_HEAD.finditer(section))
    out: dict[str, tuple[str, str]] = {}
    for i, m in enumerate(heads):
        end = heads[i + 1].start() if i + 1 < len(heads) else len(section)
        out[m.group(1)] = (m.group(2), section[m.start():end])
    return out


def slot_label(entry: dict) -> str:
    """把一槽的 appearances 压成一句人话，用来在报错里指名道姓。"""
    appearances = entry.get("appearances") or []
    if not appearances:
        return "基本档（浅色）"
    parts = [f"{a.get('appearance')}={a.get('value')}" for a in appearances]
    return "、".join(parts)


def main() -> int:
    problems: list[str] = []

    for path in (TOKEN_FILE, COLORSET, INFO_PLIST, PBXPROJ):
        if not path.exists():
            print(f"✗ 找不到 {path.relative_to(ROOT)} —— 文件搬家了？先更新本脚本再改代码。")
            return 1

    # ── 真值 A：DesignSystem.swift 里的 token ─────────────────────────
    match = PAGE_TOKEN.search(TOKEN_FILE.read_text(encoding="utf-8"))
    if match is None:
        print(f"✗ 在 {TOKEN_FILE.relative_to(ROOT)} 里找不到 `Surface.page` 的两个 hex —— ")
        print("  token 改写法了（比如补了增强对比度档）。⚠️ 先决定 colorset 要不要跟着变，")
        print("  再更新本脚本的正则，⛔ 别直接把这道闸删掉。")
        return 1
    want_light = hex_to_rgb(match.group(1))
    want_dark = hex_to_rgb(match.group(2))

    # ── 真值 B：colorset ─────────────────────────────────────────────
    try:
        catalog = json.loads(COLORSET.read_text(encoding="utf-8"))
    except json.JSONDecodeError as err:
        print(f"✗ {COLORSET.relative_to(ROOT)} 不是合法 JSON：{err}")
        return 1

    entries = catalog.get("colors") or []
    base_slots = [e for e in entries if not e.get("appearances")]
    dark_slots = [
        e for e in entries
        if any(a.get("appearance") == "luminosity" and a.get("value") == "dark"
               for a in (e.get("appearances") or []))
    ]

    # 断言 2：恰好两槽
    if len(entries) != 2 or len(base_slots) != 1 or len(dark_slots) != 1:
        got = "、".join(slot_label(e) for e in entries) or "（一槽都没有）"
        problems.append(
            f"colorset 应当恰好两槽（基本档 + luminosity dark），现在是 {len(entries)} 槽：{got}。"
            f" `Surface.page` 是 `Color(light:dark:)`、增强对比度两槽留空 = 回落基本档；"
            f" colorset 多一档就是又造一份没有代码对应物的真值")
    else:
        for slot, want, human in ((base_slots[0], want_light, "基本档（浅色）"),
                                  (dark_slots[0], want_dark, "luminosity dark")):
            color = slot.get("color") or {}
            # 断言 3：色空间
            space = color.get("color-space")
            if space != "srgb":
                problems.append(
                    f"{human}的 color-space 是 `{space}`，应当是 `srgb` —— "
                    f"`DesignSystem.swift` 的 `UIColor(red:green:blue:alpha:)` 拼的是 sRGB 分量，"
                    f"色空间不同 = 同一组数字画出两个颜色")
            # 断言 1：逐分量相等
            comps = color.get("components") or {}
            got = tuple(component_to_byte(comps.get(k)) for k in ("red", "green", "blue"))
            if None in got:
                problems.append(
                    f"{human}的分量读不出来（原文 {comps!r}）—— "
                    f"认得的写法是 `0xF5` / `245` / `0.961` 三种")
            elif got != want:
                problems.append(
                    f"{human}与 `Surface.page` 漂了："
                    f"colorset = #{got[0]:02X}{got[1]:02X}{got[2]:02X}，"
                    f"DesignSystem.swift = #{want[0]:02X}{want[1]:02X}{want[2]:02X}。"
                    f"⚠️ 修的方向是**让 colorset 跟着 token 走**（token 是主真值），"
                    f"⛔ 不是反过来改 `DesignSystem.swift` 迁就这份 JSON")
            alpha = component_to_byte(comps.get("alpha"))
            if alpha != 255:
                problems.append(
                    f"{human}的 alpha 不是不透明（原文 {comps.get('alpha')!r}）—— "
                    f"启动屏底必须是实色，半透明会露出系统底")

    # ── 真值 C：Info.plist 指向谁 ────────────────────────────────────
    with INFO_PLIST.open("rb") as handle:
        info = plistlib.load(handle)
    launch = info.get("UILaunchScreen")
    if not isinstance(launch, dict):
        problems.append(
            f"{INFO_PLIST.relative_to(ROOT)} 里没有 `UILaunchScreen` 字典 —— "
            f"没有它 iOS 会把 App 当成不支持现代屏幕尺寸（信箱模式），"
            f"⛔ 不是只丢一个颜色那么轻")
    else:
        named = launch.get("UIColorName")
        if named != COLORSET_NAME:
            problems.append(
                f"`UILaunchScreen.UIColorName` 是 {named!r}，应当逐字是 `{COLORSET_NAME}` —— "
                f"两边改名只改一边，启动屏会静默回落系统默认底（不报错、不崩，只是又白一屏）")

    # ── 断言 7：源 plist 顶层不许并存第二套启动屏声明 ────────────────
    for rival in RIVAL_PLIST_KEYS:
        if rival in info:
            problems.append(
                f"{INFO_PLIST.relative_to(ROOT)} 顶层出现了 `{rival}`（值 {info[rival]!r}）—— "
                f"它与手写的 `UILaunchScreen` 是同屏并存的两套启动屏声明。"
                f"⚠️ 本仓**没有**实拍证据说清谁盖得掉谁（静态判不出优先级），"
                f"所以这道门的态度是「不许并存」而不是「让优先级说话」。"
                f"⛔ 要么删掉它，要么先做一次浅/暗首帧实拍再来改这道闸")

    # ── 断言 5：整个 `INFOPLIST_KEY_UILaunch*` 家族不许出现 ──────────────
    # ⚠️⚠️ **射程 = pbxproj ＋ 全仓每一份 `.xcconfig`**（2026-08-25 扩）。
    #    只读 pbxproj 那一版有一个静默逃逸口：同一行写进 `Config/Shared.xcconfig`、
    #    在两个 config 上挂 `baseConfigurationReference` ⇒ 旧门原样 exit 0，
    #    还照旧印「整族 0 处」（实测，探针 lb-A / lb-A2）。
    pbx = PBXPROJ.read_text(encoding="utf-8")
    xcconfigs = xcconfig_files()
    launch_sources: list[tuple[str, str, bool]] = [
        (str(PBXPROJ.relative_to(ROOT)), pbx, False)]
    for path in xcconfigs:
        launch_sources.append((str(path.relative_to(ROOT)),
                               path.read_text(encoding="utf-8"), True))

    mentions_total = 0
    inert: list[str] = []
    for where, text, is_xcconfig in launch_sources:
        mentions = UILAUNCH_ANY.findall(text)
        mentions_total += len(mentions)
        assigns = (UILAUNCH_ASSIGN_XCCONFIG if is_xcconfig else UILAUNCH_ASSIGN).findall(text)
        if len(mentions) != len(assigns):
            problems.append(
                f"`{where}` 里有 {len(mentions)} 处 `INFOPLIST_KEY_UILaunch*`，"
                f"但只有 {len(assigns)} 处读得出取值 —— 有一种写法本脚本认不出来。"
                f"⛔ 不放行：这道门的失效代价是整屏错色，读不懂就报红")
        for name, raw in assigns:
            value = raw.strip().rstrip(";").strip().strip('"')
            if value in UILAUNCH_INERT.get(name, ()):
                # `_Generation = NO`：xcspec 里它是 Boolean，这是关着的那一档 ⇒ 放行，
                # 但成功那一行要把它印出来（⛔ 别让一条「本来不该在这儿」的设置悄悄躺着）。
                inert.append(f"{where}: {name} = {value}")
                continue
            problems.append(
                f"`{where}` 里出现了 "
                f"`{name} = {value or '（空）'}{'' if is_xcconfig else ';'}` —— "
                f"整个 `INFOPLIST_KEY_UILaunch*` 家族都会经 `GENERATE_INFOPLIST_FILE = YES` "
                f"并进产物 Info.plist，与手写的 `UILaunchScreen` 抢同一屏。"
                f"（`_Generation` 把它生成成一个**空 dict**；`UILaunchStoryboardName` 另立一套。）"
                f"⛔ 也别改用 `INFOPLIST_KEY_UILaunchScreen_UIColorName`："
                f"Xcode 26.6 的 96 个 `INFOPLIST_KEY_*` 里没有这一条，写了不生效")

    # 射程自检：pbxproj 挂了 base config，那份 `.xcconfig` 就必须**确实是上面扫过的某一份**。
    # ⚠️ 判据走 `PBXFileReference` 的 `path`（碑在 `BASE_CONFIG_REF` 那段）——
    #    ⛔ 别退回按 `/* 文件名 */` 注释比对：仓内放一份同名诱饵就能把自检喂饱（探针 lb-D2）。
    # ⚠️ 已知的粗糙面（一律落在**假阳**侧）：`pbx_objects` 认的对象头必须带 `/* 注释 */`
    #    （Xcode 自己一律会写）。哪天有一条 file ref 不带注释，它会被并进上一条的正文里
    #    ⇒ 这里查不到那个 UUID ⇒ 报「工程文件自相矛盾」。⛔ 别为此把注释改成可选：
    #    读不懂就报红，是这道门一贯的态度。
    file_refs = pbx_objects(pbx_section(pbx, "PBXFileReference") or "")
    scanned = {str(p.relative_to(ROOT)).replace(os.sep, "/"): p for p in xcconfigs}
    base_refs = 0
    for m in BASE_CONFIG_REF.finditer(pbx):
        base_refs += 1
        uuid, named = m.group("uuid"), m.group("name")
        shown = f"`{named}`" if named else f"UUID `{uuid}`"
        found = file_refs.get(uuid)
        if found is None:
            problems.append(
                f"`project.pbxproj` 的 `baseConfigurationReference`（{shown}）在 "
                f"`PBXFileReference` 段里查不到 UUID `{uuid}` —— 这份工程文件自相矛盾，"
                f"本脚本读不出这条引用指向哪份文件，也就没法把断言 5 的射程扩到那儿。"
                f"⛔ 不放行：读不懂就报红（同断言 5 的 ANY≠ASSIGN 那条）")
            continue
        body = found[1]
        pm = PBX_FILEREF_PATH.search(body)
        sm = PBX_FILEREF_SOURCETREE.search(body)
        raw_path = (pm.group(1) or pm.group(2)) if pm else None
        source_tree = ((sm.group(1) or sm.group(2)) if sm else None)
        if not raw_path or not source_tree:
            problems.append(
                f"`project.pbxproj` 的 `baseConfigurationReference`（{shown}）指向的 "
                f"`PBXFileReference`（{uuid}）里读不出 `path` / `sourceTree` —— 本脚本认不出"
                f"这份 xcconfig 落在哪儿。⛔ 不放行，理由同上")
            continue
        # ⚠️ 只剥前导的 `./`，⛔ 别用 `lstrip("./")` —— 那是**字符集**剥除，
        #    `./../outside/x` 会被它剥成 `outside/x`，`..` 当场消失，下面那条判据就瞎了。
        rel = raw_path.replace("\\", "/")
        while rel.startswith("./"):
            rel = rel[2:]
        hits = [k for k in scanned if k == rel or k.endswith("/" + rel)]
        if source_tree not in IN_REPO_SOURCE_TREES or ".." in rel.split("/"):
            problems.append(
                f"`project.pbxproj` 的 `baseConfigurationReference`（{shown}）指向 "
                f"`{raw_path}`（`sourceTree = {source_tree}`）—— 这条路径**不落在仓内**"
                f"（`sourceTree` 不是 {' / '.join(sorted(IN_REPO_SOURCE_TREES))}，或路径里有 `..`），"
                f"断言 5 扫不到它。⛔ 不放行：那一份里写一行 "
                f"`INFOPLIST_KEY_UILaunchStoryboardName` 就能静默盖掉启动屏，"
                f"而仓内只要有一份**同名**的 `.xcconfig`，按名字比对的旧判据还会把那份诱饵"
                f"当成已覆盖的射程印在成功行上（探针 lb-D2）")
        elif len(hits) != 1:
            problems.append(
                f"`project.pbxproj` 的 `baseConfigurationReference`（{shown}）指向 "
                f"`{raw_path}`，而全仓扫到的 {len(xcconfigs)} 份 `.xcconfig`"
                f"{'（' + '、'.join(sorted(scanned)) + '）' if scanned else ''}里"
                f"以这个路径收尾的有 {len(hits)} 份，应当恰好 1 份 —— "
                f"{'一份都没有 ⇒ 它在仓外或是本脚本扫不到的地方' if not hits else '对不上号 ⇒ 本脚本说不清断言 5 扫的是哪一份'}。"
                f"⛔ 不放行：断言 5 的射程必须落在**这条引用真正指的那份**文件上")

    # ── 断言 6：断言 4 与 7 读的源 plist 就是构建吃的那一份 ─────────────────
    # ⚠️ 判据是**归属**不是总数：主 App 的每个 config 各恰好 1 处、别处 0 处。
    lists_section = pbx_section(pbx, "XCConfigurationList")
    configs_section = pbx_section(pbx, "XCBuildConfiguration")
    wired = len(MAIN_APP_INFOPLIST_LINE.findall(pbx))
    main_app_configs: list[tuple[str, str]] = []   # [(config 名, 正文)]
    if lists_section is None or configs_section is None:
        problems.append(
            "`project.pbxproj` 里找不到 `XCConfigurationList` / `XCBuildConfiguration` 的 "
            "`/* Begin … section */` 分段标记 —— 本脚本切不动这份工程文件（换了序列化格式？）。"
            "⛔ 不放行：断言 6 的归属判据在这份文件上没有读者了")
    else:
        wanted = f'Build configuration list for PBXNativeTarget "{MAIN_APP_TARGET}"'
        lists = [body for _, (name, body) in pbx_objects(lists_section).items() if name == wanted]
        objects = pbx_objects(configs_section)
        if len(lists) != 1:
            problems.append(
                f"`project.pbxproj` 里名为 `{wanted}` 的配置表有 {len(lists)} 张，应当恰好 1 张 —— "
                f"主 App target 改名了？⛔ 先更新本脚本的 `MAIN_APP_TARGET` 再改工程")
        else:
            group = PBX_BUILD_CONFIGS.search(lists[0])
            entries = PBX_UUID_ENTRY.findall(group.group(1)) if group else []
            if not entries:
                problems.append(
                    f"`{wanted}` 里一个 `buildConfigurations` 条目都读不出来 —— 本脚本切不动它")
            for uuid, config_name in entries:
                found = objects.get(uuid)
                if found is None:
                    problems.append(
                        f"配置表点名的 config `{config_name}`（{uuid}）在 "
                        f"`XCBuildConfiguration` 段里找不到 —— 工程文件自相矛盾")
                    continue
                main_app_configs.append((config_name, found[1]))
            for config_name, body in main_app_configs:
                inside = len(MAIN_APP_INFOPLIST_LINE.findall(body))
                if inside != 1:
                    problems.append(
                        f"主 App（target `{MAIN_APP_TARGET}`）的 `{config_name}` 里 "
                        f"`INFOPLIST_FILE = finance/Info.plist;` 有 {inside} 处，应当恰好 1 处。"
                        f"⭐ 这一条是断言 4 与 7 的**前提**：它们读的是仓内那份源 plist，"
                        f"接线一断（改指别的 plist / 整行删掉 / 剪去别的 target），"
                        f"那两条打的 ✓ 就与构建产物无关了 —— "
                        f"而 `GENERATE_INFOPLIST_FILE = YES` 会照样整份生成一个不带手写 "
                        f"`UILaunchScreen` 的 Info.plist")
            elsewhere = wired - sum(len(MAIN_APP_INFOPLIST_LINE.findall(b))
                                    for _, b in main_app_configs)
            if elsewhere:
                problems.append(
                    f"`INFOPLIST_FILE = finance/Info.plist;` 另有 {elsewhere} 处**不在**主 App"
                    f"（target `{MAIN_APP_TARGET}`）的 config 里 —— 又一个 target 也在用这份源 plist。"
                    f"先想清楚它要不要同一屏启动底，再来放宽这条断言")

    if problems:
        print("✗ 冷启动首屏底色契约不通过：")
        for p in problems:
            print(f"    · {p}")
        print(f"\n  主真值：{TOKEN_FILE.relative_to(ROOT)} 的 `Surface.page`"
              f" = #{want_light[0]:02X}{want_light[1]:02X}{want_light[2]:02X}"
              f" / #{want_dark[0]:02X}{want_dark[1]:02X}{want_dark[2]:02X}。")
        print(f"  副本：{COLORSET.relative_to(ROOT)}（它存在的唯一理由是启动屏读不了 Swift）。")
        return 1

    print(f"✓ 启动屏底与 `Surface.page` 同源："
          f"#{want_light[0]:02X}{want_light[1]:02X}{want_light[2]:02X}（浅）/ "
          f"#{want_dark[0]:02X}{want_dark[1]:02X}{want_dark[2]:02X}（暗），两槽 sRGB、不透明、无多余档；")
    print(f"  `UILaunchScreen.UIColorName` 逐字指向 `{COLORSET_NAME}`，"
          f"源 plist 顶层无 {' / '.join(f'`{k}`' for k in RIVAL_PLIST_KEYS)}；")
    family = (f"整族 {mentions_total} 处" if not inert
              else f"家族 {mentions_total} 处、全是关着的档（{'、'.join(inert)}）")
    # ⚠️ 把射程自检自己的工作量也印上屏：`baseConfigurationReference` 今天有几处、
    #    是不是每一处都按 `PBXFileReference` 的 `path` 解析到了上面扫过的那几份里。
    #    ⛔ 别只印「扫到了哪几份 xcconfig」—— 那句话会被读成「射程覆盖了哪几份」，
    #    而在按名字比对的旧判据下它可以是假话（诱饵，探针 lb-D2）。
    scope = (f"pbxproj + {len(xcconfigs)} 份 .xcconfig（"
             + "、".join(str(p.relative_to(ROOT)) for p in xcconfigs) + "）"
             if xcconfigs else "pbxproj（全仓 0 份 .xcconfig ⇒ 构建设置只此一处）")
    reach = (f"{base_refs} 处 `baseConfigurationReference` 逐处按 `PBXFileReference` 的 "
             f"`path` 解析到上面那几份里" if base_refs
             else f"{base_refs} 处 `baseConfigurationReference` ⇒ 射程自检今天无事可做")
    print(f"  {scope}里 `INFOPLIST_KEY_UILaunch*` {family}（{reach}），"
          f"`INFOPLIST_FILE = finance/Info.plist;` 全仓 {wired} 处，"
          f"逐条落在主 App（target `{MAIN_APP_TARGET}`）的 "
          f"{' + '.join(name for name, _ in main_app_configs)} 里、各 1 处、别处 0 处"
          f"（⇒ 上面读的那份源 plist 确实接在构建上）。")
    print("  ⚠️ 本脚本不复检屏幕和产物；两者 2026-08-24 各点测过一次，见文件头与 📗⑫。")
    print("     复检首帧取窗内中心或等窗口铺满，色源只认 simctl io screenshot 的 PNG；")
    print("     产物另读 Info.plist 的 UILaunchScreen，确认它仍是手写字典。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
