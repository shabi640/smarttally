//
//  TransactionAIAnalyzer.swift
//  finance
//
//  Created by Mingzhou Li on 07/12/2025.
//

import Foundation
import FoundationModels

/// ✅ 统一的 AI 分析结果结构
@Generable(description: "A financial transaction extracted from text.")
struct AITransactionResult {
    let merchant: String
    let amount: Double
    let currency: String
    let category: String
    /// yyyy-MM-dd，或 "none"（小票上没印日期）
    let date: String
    /// 支付方式原文，或 "none"
    let cardName: String
}

/// 🧠 AI 分析服务：负责将文本转换为结构化数据
struct TransactionAIAnalyzer {
    
    /// 检查模型是否可用
    ///
    /// ⚠️ 抛的是 LedgerIntentError 而不是本地的 LocalizedError ——
    /// AppIntents 只显示遵循 CustomLocalizedStringResourceConvertible 的错误文案。
    /// 用 LocalizedError 的话这些中文提示用户一个字都看不到。
    func checkModelAvailability() throws {
        let model = SystemLanguageModel.default

        switch model.availability {
        case .available:
            break

        case .unavailable(.deviceNotEligible):
            throw LedgerIntentError.deviceNotSupported

        case .unavailable(.appleIntelligenceNotEnabled):
            throw LedgerIntentError.appleIntelligenceNotEnabled

        case .unavailable(.modelNotReady):
            throw LedgerIntentError.modelNotReady

        case .unavailable(let other):
            // ⛔ 关联值是**要上屏的半句话**，别把 `String(describing:)` 塞进去 ——
            //    那是个英文标识符（`deviceNotEligible`），中文界面上原样印出来
            //    （§7-51 同族）。真正的取值进面包屑。
            LedgerDiagnostics.step("模型不可用（SDK 新增分支）：\(String(describing: other))")
            throw LedgerIntentError.modelUnavailable(
                LedgerIntentError.AIFailureReason.unknown.text)
        }
    }
    
    /// 输入文本的形态。决定用哪一套 schema + prompt。
    enum InputLayout {
        /// 💀 **死分支**：快捷指令「从图像中提取文本」直出的扁平字符串，行列关系已丢失。
        /// 唯一喂它的入口 `SmartLedgerIntent` 早已删除，全仓两个调用点
        /// （`SmartLedgerImageIntent` / `PhotoBackfill`）都显式传 `.reconstructed`。
        /// ⚠️ 留着是因为下面 `legacyProperties` / `legacyPrompt` 记着一组**实测数字**
        /// （2×2 实测：把调优版用在扁平文本上会让荷兰 14,21 粘成 142.21、阿鲁巴抓 77.02、
        /// 币种 5 张错 4 张），删掉等于删掉那份证据。
        /// ⛔ 但它**不再是默认值** —— 从前 `layout: InputLayout = .flat` 让任何新调用点
        /// 漏写实参就静默拿到这一档退化质量。要恢复扁平入口请显式传。
        case flat
        /// ReceiptOCR 版面重建后的文本（制表符分列 + 正确阅读顺序）。
        case reconstructed
    }

    /// 调优版 amount 描述里那句 `Prefer a line labelled:` 的代表词表 —— **9 个词**，用 ` / ` 分隔。
    ///
    /// ⚠️ **它和 `DraftAudit.totalKeywords` 是刻意不同步的两张表**（那边是启发式一侧的
    /// 全量表 **46 条**，本机实测计数）：prompt 里塞 46 个词会稀释注意力，
    /// 而这两张表之间从前**零机检闸门、注释是唯一的不变量载体**（注释会漂）。
    /// 抽成常量的唯一目的就是给单测一个读得到的把手 ——
    /// `financeTests/RecognitionHardeningTests.swift` 的 `PromptTotalLabelParityTests`
    /// 同时钉住两件事：① 这 9 个词的逐字内容（改一个字就变红）；
    /// ② 每个词都能被 `DraftAudit.totalKeywords` 认出（子集不变量，方向是单向的）。
    ///
    /// ⛔ **改这个常量 = 改 prompt**：prompt 输入形态的改动必须过全量评测台
    /// （下面 `analyze` 里那段实测碑：只改 prompt 措辞 → 完全无效）。⛔ 别为了让单测变绿而改词。
    ///
    /// ⚠️ 抽常量这一步**零行为**：命令行探针把 amount 描述的多行字面量新旧两版逐字节比过 ——
    /// `==` 为真、两版 UTF-8 都是 **889 字节**（2026-08-24 本机实测）。
    static let totalLabelHints = "TOTAL / TOTALE COMPLESSIVO / SUMA PLN / TOTAAL / 總計 / 合计 / 合計 / Amount Due / Importo pagato"

    /// 核心分析方法
    /// - Parameters:
    ///   - text: 原始文本 (OCR 或 网页文本)
    ///   - availableCategories: 当前数据库中的分类列表 (用于限制 AI 输出)
    ///   - layout: 文本形态。**必须如实声明**（刻意没有默认值，见 `InputLayout.flat`）——
    ///     形态和 schema 不匹配会让准确率低于调优前，实测见 OPTIMIZATION.md §0.2。
    ///   - ironcladTotal: 财政 QR 的金额（§0.13）。给 `amountChoices` 留一个固定名额。
    /// - Returns: 解析后的结构化数据
    func analyze(text rawText: String,
                 availableCategories: [String],
                 layout: InputLayout,
                 auxiliaryAmounts: [Double] = [],
                 ironcladTotal: Double? = nil) async throws -> AITransactionResult {
        
        // 🔍 首先检查模型是否可用
        try checkModelAvailability()

        // 端侧模型上下文有限。整屏截图 OCR 出来可能很长 —— 实测 16k 字必超限
        // （iOS 26 抛 GenerationError.exceededContextWindowSize，iOS 27 起是
        // LanguageModelError.contextSizeExceeded；当年原样透出去用户只看到没用的「-1」）。
        // 付款金额/商户几乎都在顶部，截断到安全长度既能防超限、又不丢关键信息。
        // 真实付款页/小票通常只有几百到一千字，远不会被截。
        //
        // ⚠️ **诚实标注**（2026-08-15 取证）：「几乎都在顶部」对**付款完成页**成立，
        // 对**纸质小票**不成立 —— 小票的 TOTAL 在最底下。25109 字的长页面实测：
        // 全文里有 99.99（页尾 TOTAL），截断后 mention = 0、`anyOf` = []。
        // 于是下面那条「模型能选的 = 用户能选的」不变量在长文本上**只成立一半**：
        // `audit` 吃的是**未截断**的全文（两个调用点都这么传），所以方向是安全的
        // （模型集 ⊂ 用户集，不会出现「模型选了用户点不到的值」），但长小票的真总额
        // 落在 4000 字之外时，prompt 与 anyOf 一起看不见它，模型只能在错的里面选。
        // ⛔ 别顺手改成「头 3000 + 尾 1000」：prompt 输入形态的改动必须过全量评测
        // （§7-2 的措辞改动就是被评测否决的先例）。
        //
        // ⭐ **2026-08-16 PM 结案：这条从「挂在 §7 等评测台」改成「已裁定接受」。**
        // 拍板的依据是**失败方向**，不是「不重要」：
        // · `audit` 吃的是**未截断的全文**（两个调用点都这么传），所以**确认卡片上的候选是完整的** ——
        //   页尾那个 TOTAL 仍然在用户点得到的名单里；
        // · 于是这条截断能造成的最坏后果是「**模型预选错了一个，用户在确认卡上点一下改过来**」，
        //   ⛔ **不是**「一个用户看不见、也够不着的错数静默落库」。
        //   与 §7-31 / §7-32 那两条拍板同一把尺：**失败方向必须落在「多一次点选」那一侧。**
        // ⚠️ 所以要动它必须先有全量评测台（重建法在 OPTIMIZATION §0.12），
        //    而**不是**因为它不疼 —— 长小票上模型确实会选错，只是选错有出口。
        let text = String(rawText.prefix(4000))
        
        // 1. 准备分类列表 (确保有保底选项)
        var categories = availableCategories
        if !categories.contains("Uncategorized") {
            categories.append("Uncategorized")
        }
        
        // 2. 🧬 定义动态 Schema
        //
        // ⚠️⚠️ 这里按输入形态分成两套，**不要合并**。
        //
        // 形态由调用方显式声明，不再靠嗅探内容猜。
        // 原来用 text.contains("\t") 判断，在只有一个输入来源时一直是对的；
        // 但图片链路接通后就会静默出错：单列的付款完成页（Apple Pay、
        // 微信支付那种「一个大金额居中」）经 ReceiptOCR 之后没有任何制表符，
        // 会被误判成扁平文本退回旧 schema —— 你以为接通了新链路，
        // 其实拿的是旧质量，而且完全无感知。
        //
        // 调优过的这一套（描述更详细 + date/cardName）只在 `ReceiptOCR` 输出的
        // 制表符分列文本上成立。拿真实小票实测过 2×2：把它用在扁平文本上会**变得更差** ——
        //   · 荷兰小票 14,21 被粘成 142.21
        //   · 阿鲁巴小票抓成 OCR 坏掉的 77.02（正确 7.02）
        //   · 币种 5 张里错 4 张（全判成 PLN）
        // 所以在图片链路接通之前，扁平文本必须原样走旧的那套。
        // 详见 OPTIMIZATION.md §0.2。
        let isLayoutReconstructed = (layout == .reconstructed)

        let legacyProperties: [DynamicGenerationSchema.Property] = [
            DynamicGenerationSchema.Property(
                name: "merchant",
                description: "The merchant name. Remove 'Payment to' etc.",
                schema: DynamicGenerationSchema(type: String.self, guides: []),
                isOptional: false
            ),
            DynamicGenerationSchema.Property(
                name: "amount",
                description: "The transaction amount (number only).",
                schema: DynamicGenerationSchema(type: Double.self, guides: []),
                isOptional: false
            ),
            DynamicGenerationSchema.Property(
                name: "currency",
                description: "Currency code (CNY, USD, GBP, etc).",
                schema: DynamicGenerationSchema(type: String.self, guides: []),
                isOptional: false
            ),
            DynamicGenerationSchema.Property(
                name: "category",
                description: "Select the most appropriate category from the list.",
                schema: DynamicGenerationSchema(name: "category", description: nil, anyOf: categories),
                isOptional: false
            ),
            // 旧链路不提取这两项，但 AITransactionResult 需要它们存在。
            DynamicGenerationSchema.Property(
                name: "date",
                description: "Always write exactly \"none\".",
                schema: DynamicGenerationSchema(type: String.self, guides: []),
                isOptional: false
            ),
            DynamicGenerationSchema.Property(
                name: "cardName",
                description: "Always write exactly \"none\".",
                schema: DynamicGenerationSchema(type: String.self, guides: []),
                isOptional: false
            )
        ]

        // 🔒 金额也用 anyOf 约束死 —— 只允许模型从「OCR 文本里真实出现过的金额」里挑一个。
        //
        // 为什么：2026-07-20 拿一张真实的 Amazon 购物车截图翻车了 ——
        // 页面上是 `Subtotal £42.28` 和单件 `£21.14`，模型输出 **63.42**，
        // 也就是把两个数**加起来**了。它不是选错了行，是凭空造了一个页面上不存在的数。
        // 这类错误最危险：金额看着完全合理，用户扫一眼就确认了。
        //
        // 实测（本机 macOS 26 端侧模型，temperature 0.0，完整 6 属性 schema，
        // 语料 = Amazon 购物车 + 香港酒家 + 荷兰 SAHAN + 意大利 + 微信支付页）：
        //   · 只改 prompt 措辞（加「购物车页的口径不同」「不许做加法」）→ **完全无效**，依旧 63.42；
        //   · 改成 anyOf 约束 → Amazon 修好（42.28），其余四张**一张都没变差**。
        // 所以这里选了后者。措辞那版没有可测收益，按本项目的规矩就不上。
        //
        // 候选集和确认卡片上给用户点的是**同一份**（都出自 DraftAudit.moneyMentions）——
        // 模型能选的，用户也能选；模型选错了，正确答案就在旁边那颗胶囊上。
        //
        // ⚠️ 代价，改之前先想清楚：
        //  ① `DraftAudit` 的「金额接地校验」（AI 报的数在原文里找不到 → 一定是拼的）
        //     从此恒为真、不再报警 —— 因为模型已经不可能造数了。它防的那类错误被
        //     从源头掐掉了，这是好事，但别再指望那条警告。「标签更像总额的更大数」那条还在。
        //  ② 万一 OCR 本身把金额读碎了（比如上标便士 `£42²⁸` 被读成 `42` 和 `28` 两段），
        //     候选集里根本没有正确答案，约束就会逼模型在错的里面选。
        //     所以候选集为空时**必须**退回自由 Double（见下面的 guard）。
        let amountChoices = Self.amountChoices(in: text,
                                               auxiliaryAmounts: auxiliaryAmounts,
                                               ironcladTotal: ironcladTotal)
        let constrainAmount = isLayoutReconstructed && amountChoices.count >= 2

        let amountSchema: DynamicGenerationSchema = constrainAmount
            ? DynamicGenerationSchema(name: "amount", description: nil, anyOf: amountChoices)
            : DynamicGenerationSchema(type: Double.self, guides: [])

        let tunedProperties: [DynamicGenerationSchema.Property] = [
                DynamicGenerationSchema.Property(
                    name: "merchant",
                    description: "The shop or business name, usually printed at the very top of the receipt. Prefer the fullest form if the name appears more than once. Strip payment verbs ('Payment to', 'Card purchase at'), branch codes, addresses, phone numbers, and tax IDs. A purchased product or line item is NOT the merchant. A document-type heading such as 'DOCUMENTO COMMERCIALE', 'PARAGON FISKALNY', 'KASSABON', 'Official Receipt', '收據' or '發票' is NOT the merchant. If no business name is present, write exactly \"none\".",
                    schema: DynamicGenerationSchema(type: String.self, guides: []),
                    isOptional: false
                ),
                DynamicGenerationSchema.Property(
                    name: "amount",
                    // ⚠️ 这段话是拿真实小票逐条调出来的，别随手简化。
                    // 旧版只写 "The transaction amount (number only)."，
                    // 在香港酒家单据上会把单道菜的 168.00 当成总额（正确答案是總計 711.5）。
                    description: (constrainAmount
                        ? "Pick exactly one of the offered values — they are the money amounts that actually appear in the text. "
                        : "") + """
                    The FINAL amount actually paid, as a positive number. \
                    Choose the grand total, which is the LAST and LARGEST total-like line. \
                    Prefer a line labelled: \(Self.totalLabelHints). \
                    CRITICAL — these are NOT the amount: any 'Balance', 'Net Sales', 'Subtotal', 'SUB TOTAL', '合共', 'SPRZEDAZ', tax lines \
                    ('Tax', 'VAT', 'IVA', 'BTW', 'PTU', '服務費'), 'Cash'/'Change'/'Teruggave' (money tendered and returned), \
                    per-item prices, unit prices ('1 x 3.29', '0.5484kg x 2.79/kg'), and discounts ('Rabat'). \
                    If a service charge is listed separately, use the final total that already includes it, not the pre-service subtotal. \
                    Decimal separator may be a comma (8,27 means 8.27) or a period. Digits may be OCR-corrupted \
                    (e.g. '77.02' where every other line says 7.02) — prefer the value consistent with the other totals.
                    """,
                    schema: amountSchema,
                    isOptional: false
                ),
                DynamicGenerationSchema.Property(
                    name: "currency",
                    // ⚠️ 不要在这里列「£=GBP、zł=PLN…」那种对照表。
                    // 实测列了之后，模型会把荷兰小票判成 PLN —— 例子本身成了干扰源。
                    description: "The ISO 4217 code of the currency THIS receipt is denominated in. Determine it from evidence on the receipt itself: a printed code, the currency symbol, or the country implied by the address and the language of the text. Do not guess from unrelated currencies. Report the ISO code even when the receipt prints a local abbreviation.",
                    schema: DynamicGenerationSchema(type: String.self, guides: []),
                    isOptional: false
                ),
                // 🔥 核心：动态限制分类
                DynamicGenerationSchema.Property(
                    name: "category",
                    // 实测 2026-07-20（10 张语料、完整 schema、temperature 0）：
                    // 只改这一段描述 → 分类 6/10 → 7/10，其余五个字段**一格没变差**
                    // （merchant 10 / amount 9 / currency 8 / date 9 / cardName 8），两轮可复现。
                    //
                    // ⚠️ 它**没有**修好 Amazon 购物车那张（依旧 Uncategorized）——
                    // 修好的是「银行明细页里买的是 TESCO」那种「页面主体不是消费对象」的情况。
                    // 别指望改措辞能修分类：这个模型对措辞基本不敏感（§0.5 同样的结论）。
                    description: """
                    Pick the single best fit from the provided list. Decide from BOTH the business and the \
                    goods or services actually listed on this receipt or page. A general retailer, marketplace \
                    or shopping cart sells many kinds of goods, so in that case the listed product decides the \
                    category, not the shop. Always choose the closest available option; use 'Uncategorized' \
                    only when the text gives no clue at all about what was bought.
                    """,
                    schema: DynamicGenerationSchema(
                        name: "category",
                        description: nil,
                        anyOf: categories
                    ),
                    isOptional: false
                ),
                DynamicGenerationSchema.Property(
                    name: "date",
                    // ⚠️ 描述里别写具体日期做例子。实测写了 "such as 2020-01-09" 之后，
                    // 一张没有日期的小票就直接把这个例子日期抄了出来。
                    description: "The transaction date, copied from THIS receipt only, converted to yyyy-MM-dd. Look for a line labelled Date / Datum / Data / 日期 / 結賬時間, or a bare date. Outside the United States the printed order is day-first, so a date printed as 30/03/2019 means the 30th of March. Never invent a date and never copy one from these instructions: if this receipt shows no date, write exactly \"none\".",
                    schema: DynamicGenerationSchema(type: String.self, guides: []),
                    isOptional: false
                ),
                DynamicGenerationSchema.Property(
                    name: "cardName",
                    description: "The payment method printed on the receipt, copied as shown (for example 'Karta Visa Debit', 'PIN Betaling', 'Pagamento elettronico', 'Cash', '微信支付'). Write the string \"none\" only if no payment method appears.",
                    schema: DynamicGenerationSchema(type: String.self, guides: []),
                    isOptional: false
                )
        ]

        let transactionSchema = DynamicGenerationSchema(
            name: "transaction",
            description: "A financial transaction extracted from text.",
            properties: isLayoutReconstructed ? tunedProperties : legacyProperties
        )

        // 3. 🚀 执行 AI 请求
        let session = LanguageModelSession()
        let schema = try GenerationSchema(root: transactionSchema, dependencies: [])

        // 提示词同样按形态分支，和上面的 schema 配套。
        let tunedPrompt = """
        You are extracting one transaction from OCR text of a receipt or payment screen.
        The text is machine-read and may contain errors; columns are separated by tabs.

        Work through this before answering:
        1. Find every money-like number and note the label to its LEFT on the same line.
        2. Discard subtotals, taxes, per-item prices, discounts, cash tendered and change.
        3. The amount is the final total actually paid.
        4. The merchant is the business name, not the document type.

        Text:
        \(text)
        """

        // 保持和调优前完全一致，一个字都不要改：这是已知能跑的行为。
        let legacyPrompt = """
        Analyze the following text and extract transaction details.

        RULES:
        - Merchant: Extract store name.
        - Amount: Real spent amount (ignore balance).
        - Category: MUST be one from the provided list.

        Text:
        \(text)
        """

        // ⚠️ respond() 抛的是端侧模型自己的错误类型 —— iOS 26 运行时是
        // LanguageModelSession.GenerationError，iOS 27 起（SDK 27 链接）是 LanguageModelError
        // 那一族 —— 原样透出去用户只看到「GenerationError error -1」这种没用的信息。
        // 这里翻译成能行动的中文（判据全在 FMErrorMapping，两代都认）。
        do {
            let response = try await session.respond(
                to: isLayoutReconstructed ? tunedPrompt : legacyPrompt,
                schema: schema,
                // 抽取任务要可复现：temperature 0 下同一张图三次结果完全一致。
                options: GenerationOptions(temperature: 0.0)
            )
            // 约束模式下 amount 是个字符串枚举（anyOf 只能是字符串），
            // 所以不能整体解成 AITransactionResult，得逐项取。
            guard constrainAmount else {
                return try response.content.value(AITransactionResult.self)
            }
            let picked = try response.content.value(String.self, forProperty: "amount")
            guard let amount = Double(picked) else {
                // 理论上不会发生（候选就是我们自己格式化的），真发生了当 AI 失败处理，
                // 上层会降级到启发式草稿，而不是把一个坏值记进账本。
                throw LedgerIntentError.invalidAmount
            }
            return AITransactionResult(
                merchant: try response.content.value(String.self, forProperty: "merchant"),
                amount: amount,
                currency: try response.content.value(String.self, forProperty: "currency"),
                category: try response.content.value(String.self, forProperty: "category"),
                date: try response.content.value(String.self, forProperty: "date"),
                cardName: try response.content.value(String.self, forProperty: "cardName")
            )
        } catch {
            // ⭐ 2026-09-22（iOS 27 / AFM 3 适配）：**两支 catch 合成一口 `FMErrorMapping.map`**。
            //    改前是 `catch let error as LanguageModelSession.GenerationError { throw mapGenerationError }`
            //    + 一支通用 catch（嗅 `looksLikeMissingModelAssets` → `.modelAssetsMissing`；否则面包屑
            //    + `.aiFailed(unknown)`）。iOS 27 上第一支**永远不命中** —— SDK 27 链接的二进制抛的是
            //    `LanguageModelError` 族（探针实测，碑在 `FMErrorMapping` 文件头），图片链路会把护栏 /
            //    超限 / 语言不支持全部塌成「AI 识别失败：原因不明」。
            //
            //    ⚠️ R-C 的碑「旧链路行为不许变」怎么守（iOS 26 运行时逐分支对照）：`map` 的三步 =
            //    ① `as? GenerationError` → `mapGenerationError`；② 嗅探 → `.modelAssetsMissing`；
            //    ③ 面包屑 + `.aiFailed(unknown)`。① 与原第一支是同一个动态转换（`catch let x as T`
            //    就是 `as? T` 的模式匹配），②③ 与原第二支两行逐句相同、次序相同；27 那道 `#available`
            //    门在 26 上为假、整段跳过。⇒ 26 上每一种抛出物落到的 `LedgerIntentError` 与改前同一支
            //    —— 含 do 块里那句 `throw LedgerIntentError.invalidAmount`：改前改后都被通用 catch
            //    接住、走到 ③ 变成 `.aiFailed(unknown)`（上面那行注释说的「当 AI 失败处理」就是它）。
            //    唯一的差别在 ③ 那条面包屑的措辞（改前「非 GenerationError」，现在带类型名；只进诊断、
            //    不上屏）。
            //    ⚠️ 原第二支上那段取证仍然成立、判据就住在 ② 嗅的那三个子串里：模型资源缺失时底层抛的是
            //    UnifiedAssetFramework 的 com.apple.modelcatalog 错误，框架自己都「couldn't be converted
            //    to a TokenGenerationError」、透出来是笼统的「GenerationError -1」，往往不落进
            //    GenerationError 的任何 case。
            //    ⛔ 27 那一族的判据只长在 `FMErrorMapping` 一处，别在这里再写一份。
            throw FMErrorMapping.map(error)
        }
    }

    /// 供 `anyOf` 用的金额候选集：OCR 文本里真实出现过的金额，去重。
    ///
    /// 和确认卡片给用户点的候选**同源**（`DraftAudit.moneyMentions`）——
    /// 这不是巧合，是设计：模型能选的和用户能选的必须是同一个集合，
    /// 否则「AI 选错了，用户一点就改对」这条路会出现选不到的空洞。
    ///
    /// 上限 20 个：先按「有多像总额」排序截断，再还原成原文顺序喂给 schema
    /// （不按可能性排序呈现，免得位置本身变成一种诱导）。
    ///
    /// - Parameter ironcladTotal: 财政 QR 解出来的金额（§0.13，只有相册入口有）。
    ///   它**独占一个名额**，永不被主读挤掉 —— 见下面那段注释。
    static func amountChoices(in text: String,
                              auxiliaryAmounts: [Double] = [],
                              ironcladTotal: Double? = nil) -> [String] {
        // ⚠️ 这里**刻意保留诱饵行**（`Cash` / `Change` / `找零`），别去掉 —— 试过，更差。
        //
        // 想法很自然：`DraftAudit.amountCandidates` 早就把诱饵从**给用户**的候选里滤掉了，
        // 而阿鲁巴小票上模型恰恰挑了「Cash 10.00」（递出去的现金，正确答案是 7.02），
        // 那把诱饵也从**给模型**的候选里滤掉，不是顺理成章吗？
        //
        // 实测（10 张语料、完整 schema、temperature 0）：
        //   只修标签抽取（让诱饵真的能被识别出来）          → 52/60
        //   在此基础上把诱饵从 anyOf 里排除                → **49/60**
        // 阿鲁巴那一格**依然没修好**，反而把币种、分类、支付方式各带坏一格。
        //
        // 原因和 §0.2 是同一个：约束解码是**联合分布**，缩小任何一个属性的取值集合
        // 都会把其余五个字段一起搅动。「逻辑上更干净」不等于「测出来更好」。
        let mentions = DraftAudit.moneyMentions(in: text)

        // ⭐ **铁证独占一个名额**（2026-08-15 修）。从前它和补读值一起排在主读**之后**、
        // 走同一道「先到先得、满 20 截断」—— `PhotoBackfill` 那句「铁证排在补读值前面：
        // 那 20 个名额是先到先得，而最不该被截掉的就是它」于是与实现相反：
        // 排在 `auxAmounts` 内部的第一位救不了它，主读排满 20 个循环体一次都不执行。
        // 临界点实测（22 行行项目的葡萄牙小票，本轮驱动台）：**18 条行项目还在、19 条起丢** ——
        // 而 20+ 行的超市小票正是 OCR 最容易读错、也最需要铁证的那一档。
        // 20 这个上限本身不动（§0.13 联合分布的理由照旧），改的只是「谁被截掉」。
        let ironcladKey = ironcladTotal.map(DraftAudit.formatAmount)
        let primaryBudget = 20 - (ironcladKey == nil ? 0 : 1)

        let kept = mentions
            .sorted { DraftAudit.totalLikelihood($0) > DraftAudit.totalLikelihood($1) }
            .prefix(primaryBudget)
            .sorted { $0.lineIndex < $1.lineIndex }

        var seen = Set<String>()
        var choices = kept.compactMap { m -> String? in
            let key = DraftAudit.formatAmount(m.value)
            return seen.insert(key).inserted ? key : nil
        }

        // 铁证接在主读之后（**不**放最前面：位置本身就是一种诱导，见上面那段）。
        if let ironcladKey, seen.insert(ironcladKey).inserted { choices.append(ironcladKey) }

        // 补读通道的值（§0.13）追加在最后，同样受 20 上限约束（前面排满就不补）。
        // 上限不动的理由同上面那段注释：约束解码是联合分布，扩大取值集合会搅动其余字段。
        for v in auxiliaryAmounts where choices.count < 20 {
            let key = DraftAudit.formatAmount(v)
            if seen.insert(key).inserted { choices.append(key) }
        }
        return choices
    }

    // ⚠️ `mapGenerationError` / `looksLikeMissingModelAssets` 原来是这里的两个
    //    private static（2026-08-17 轮 R-C 前）。R-C 起有**三个**调用方要用同一份判据
    //    （本链路 / `AssistantRouter` / `AssistantDeltaExtractor`），所以它们**原样搬**
    //    进了 `Services/FMErrorMapping.swift` —— 逐字节照抄，一个分支都没改。
    //    ⛔ 别在这里再长一份出来：一个判据两个副本的分家不会当场出事，只会在某天
    //    以「同一台设备上两条 AI 路给出两种解释」的形状显形。
}
