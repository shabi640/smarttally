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
