# 月回顾短评的事实与质量读者

生产只在已结束月份生成短评。月 digest 不计算商户榜，因此唯一调用点的 topMerchant 恒为 nil；只有充值等非普通花费的月份还可出现 count 大于零、topCategory 为 nil。Bench 在六语中各补一组 no-category，并记录 topMerchant=null 和 factScope=month-digest。prompt、session、生成参数和生产输出闸均未改。

`check_fact_wiring.py` 静态核对月入口、商户榜开关与 Bench 的 nil 输入，并用三种变异证明失联会失败。`ReviewRemarkTests` 新增读者实际调用 ReviewDigest.make，再把它给出的 nil 事实传给生产 prompt；需要主任务运行 Swift 测试。这些检查不能代替模型实测。

`quality.py` 是有限规则的诊断器，覆盖法德西葡各一类月份性别/一致性错误、法语 Courses 被替成 cours，以及在案葡语 compartilhado 词族。四语分类名都报告原名是否出现；未原样出现可能是正常转述，需要人工复核。即使原分类名出现，也不能据此认定词义或语法正确。无命中永远是 unassessed，所有记录保留 humanReviewRequired。

`summarize.py <输入JSONL> <输出JSON>` 保留输出闸、语言识别、评价词、异常与 reasonMismatch 的原统计，追加质量诊断、nil 输入覆盖和事实元数据缺失数。`--check-known-issues` 只对已知上屏问题、异常和诊断不一致判红；退出 0 只表示没有这些已知失败，不代表语言质量通过。硬件与模型档位缺失时不再推断。

离线测试：在本目录运行 `python3.12 -m unittest -v test_quality.py`。覆盖四语坏/好对照、分类名保真证据、错语言不串计、葡语词形、nil/报错与旧统计保留，全部使用合成文本。原 topMerchant prompt 分支因本轮冻结 prompt / 签名而保留，明确属于未清理死分支；不以读者新增冒充删除完成。
