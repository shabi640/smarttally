# 四语收入词块交接契约

`sRefusalIncome` 是工资、小费、分红等四语名词。它不应直接并入 normalized 子串拒绝表；消费者必须用严格整词，在真正带钱的单元内，并先区分收到的钱、支付的小费、工资来源与税费背景。只因为某个单元含 salaire / Trinkgeld / propina / salário 就拒为收入，会把真实支出拒掉。

`sIncomeAmountFollowsPatterns` 是“收到薪资/小费/分红 + 钱数”或同义金额前置形状。接入既有 incomeAmountFollowsPatterns 时仍只对 incomeMoneyUnits 的单元判断，不恢复整句跨小句扫描；退款、费用与实际付款方向护栏先行。模式使用 NSRegularExpression 原生数字类，不改变现有 prompt / schema / 生成参数。

本提交只冻结词块、登记与条数，暂不改 LedgerSentence。合流树正在修改收入方向结构，由父任务顺序接入消费者。配套 dev 将提供每门语言十条明确收入与十条支付/税费/工资背景反例；Python形状检查不能代替双runtime的 LedgerSentence.refusal 读者。
