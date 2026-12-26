# 帮助稿的写法（build-help.py 读这个目录下的 *.txt；README.txt 不读）
#
# 每一节：
#   @ <id> | <area> | <分组键> [| <page>]      （area 是 removed 的节 = v7 砍掉的功能，产物里 removed: true；没有 page 写 -）
#   refs: 清单 id, 清单 id          （对应 docs/v7/ai/spec 里的功能 / 口径 id；自测时「问法的功能 id → 应命中的节」靠它）
#   related: 另一节的 id, …         （最多 4 个；帮助页底部取前两个）
#   t: 中文标题 || English title
#   kz: 中文检索键; 中文检索键 …     （用户会怎么说；;分隔）
#   ke: english key; english key …
#   p: short|why|close|follows|change|instead     （一段；第一段必须是 short；标签：一句话 / 为什么这样 / 收摊 / 哪些跟着走 / 想改 / 现在怎么办）
#   z: 这一段的中文
#   e: 这一段的 English
#
# 纪律：中英各写各的、不是互译；每一句都要对得上 v7 的源码（核不实的不写）；第一段 ≤ 360 字、其余 ≤ 600 字；
# 不提代码名和内部编号；夹具 / 例子不用真公司名；数字口径与 basis 四种说法一致（spend_net / search_net / power / per_iou）。
#
# 内地这一路（App Store 账户在中国内地：掌柜联网走阿里云的通义千问、不调手机上的 Apple 模型）—— 有几段说法在那一路不对，另写一份：
#   z@cn: 这一段在内地这一路的中文      （只能紧跟在同一段的 z: / e: 之后、下一个 p: 或 @ 之前；中英都得有，缺一就报错）
#   e@cn: 这一段在内地这一路的 English
#   kz@cn: 内地这一路另加的中文检索键; …   （节级；追加在这一节原有的检索键后面，不替换）
#   ke@cn: english key; …                  （同上，英文）
#   记号 {{CN_FILING}}：只许写在 z@cn / e@cn 里；App 读入时换成 CNMainlandFiling.modelClause(该段的语言)（中文「，备案名称「X」，备案号 Y」、
#   英文「, registered as X, filing No. Y」；号码空着 = 空串），所以要写在能直接接上的位置（紧跟模型名，前面不带标点）。算长度时按 60 个字算。
#   别的 {{…}} 一律不许出现（基础的 z: / e: / 标题 / 检索键里更不许有）。
#   产物是另一份 Resources/AssistantHelpCN.json（段号从 0 起 = 这一节里 p: 的先后）；基础产物 AssistantHelp.json 不受这些行影响，一字节都不变。
