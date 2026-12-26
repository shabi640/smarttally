//
//  LedgerSentenceEntry.swift
//  finance
//
//  「记」动词的 App 侧那一半：**抽取那一跳的执行体** + **草稿 → 确认表单的预填**。
//
//  为什么与 `LedgerSentenceSchema.swift` 分成两个文件：那一份要能被
//  `scripts/ailab` 单独编译（零 App 依赖，见它的文件头），而这一份要读库里的分类与
//  币种、要认识 `TransactionDraft`、要调 `DraftAudit` 做最后一道币种校验。
//  同样的分法在前三轮各有一份先例：
//    `LedgerQuerySchema` ↔ `LedgerQueryEngine`、`LedgerEditSchema` ↔ `BulkLedgerEdit`。
//
//  ⛔ **这条链路不落库。** 它的终点是一份 `TransactionDraft` 交给
//  `AddTransactionFormView` 预填；落库由用户在那张表单上按「保存」触发，走
//  `TransactionSharedLogic.saveAndFinish` → `TransactionManager.save`。
//  （FoundationModels AUR 把 finance 列为 high-risk domain，一切写入过用户确认；
//   而「确认表单」本仓已经有一张验过的，⛔ 不许为 AI 另起一张。）
//

import Foundation
import FoundationModels

// MARK: - 抽取（唯一一次模型调用）

enum LedgerSentenceExtractor {

    /// 一句话 → 一份草稿。
    ///
    /// - Parameter homeCurrency: 主币种。做成参数而不是就地读 —— 与
    ///   `LogWalletTransactionIntent.makeDraft` 同一条纪律：把「⛔ 不许写死币种兜底」
    ///   钉在签名上，顺带让单测不碰 `UserDefaults`。
    ///
    /// ⚠️ 模型这一跳失败**不等于整句失败**：金额/币种/日期本来就是代码解析的，
    /// 「星巴克 32」丢掉模型那两格之后仍然是一份能用的草稿（少一个分类而已）。
    /// ⛔ 所以只有**连金额都没有**时才把错误抛出去。
    static func extract(utterance: String,
                        manager: TransactionManager,
                        homeCurrency: String) async throws -> LedgerSentenceDraft {
        // ⭐ N-C1（2026-10-14）：读库那一段跳回主 actor（碑在 `LedgerExtractionVocabulary`）；
        //   下面那一层的签名里没有 manager —— 全局执行器上结构上碰不到 ModelContext。
        //   模块闸读的 `defaults` 是 UserDefaults（线程安全），照旧在模型那一跳**之后**读（与改前同序）。
        let ledger = await LedgerExtractionVocabulary.read(manager, for: .sentence)
        let draft = try await extract(utterance: utterance, ledger: ledger, defaults: manager.defaults,
                                      homeCurrency: homeCurrency)
        return await applyingCategoryRule(to: draft, manager: manager)
    }

    /// 规则优先于无证据的模型分类；用户已明确点名的分类保留为本笔选择，不改长期规则。
    @MainActor
    static func applyingCategoryRule(to draft: LedgerSentenceDraft, manager: TransactionManager) -> LedgerSentenceDraft {
        guard !draft.categoryWasUserSelected else { return draft }
        var out = draft
        if draft.kind != .loan, let merchant = draft.merchant, let rule = manager.matchingRule(for: merchant) {
            out.category = rule.category
            out.categoryEvidence = .merchantRule
        } else if out.categoryEvidence == .merchantRule {
            // 换了商户后不能继续把旧店规则的分类当作新店证据。
            out.category = nil
            out.categoryEvidence = .noEvidence
        }
        return out
    }

    /// 读完库之后的那一段（全局执行器上跑；⛔ 这里拿不到 manager，要读库就加进 `LedgerExtractionVocabulary.read`）。
    private static func extract(utterance: String,
                                ledger: LedgerExtractionVocabulary,
                                defaults: UserDefaults,
                                homeCurrency: String) async throws -> LedgerSentenceDraft {
        let categories = ledger.categories
        let currencies = ledger.currencies
        // ⭐ 波 3 · B3-04：活卡名单。⚠️ **储值卡模块关着就一次全表都不走**（判据与
        //   `RecurringTemplateFormView.onAppear` / `AddTransactionFormView.rebuildAccountNames`
        //   那两处逐字同源；读在 `LedgerExtractionVocabulary.read`）—— 没开这个模块的人，`accountPrior` 结构上恒 nil。
        let accounts = ledger.accounts

        var vocabulary: [DeltaRuntimeVocabulary: [String]] = [:]
        if !categories.isEmpty { vocabulary[.category] = categories }

        var raw: [String: String] = [:]
        var modelError: Error?
        if let schema = try LedgerSentenceSchema.schema(vocabulary: vocabulary) {
            do {
                // ⚠️ 每轮全新 session（「保留历史第 5 轮就 `exceededContextWindowSize`」是 R-A P3 在 AFM 2 + 旧宽 schema 上的
                //    历史测量；归档的 AFM 2 golden（2026-09-06 录）与现行 AFM 3 golden（2026-09-22 录）的 P3 都是 5/5
                //    EQUIVALENT ⇒ 无状态是更简单的等价做法；`AssistantThread` 文件头 ① 同此结论，它只记现行 AFM 3 那一份）。
                let session = LanguageModelSession()
                let response = try await session.respond(
                    to: LedgerSentenceSchema.prompt(utterance: utterance),
                    schema: schema,
                    options: AssistantModelOptions.standard)
                raw = LedgerSentenceSchema.decode(response.content)
            } catch {
                modelError = error
            }
        }

        var draft = LedgerSentenceRules.resolve(utterance: utterance,
                                                raw: raw,
                                                categories: categories,
                                                currencies: currencies,
                                                accounts: accounts,
                                                homeCurrency: homeCurrency)
        // ⭐ 档位先验的模块闸（R-M4；2026-08-31 C4 收窄成**两道**）：
        //   ① `ledgerKindRowVisible` 为假时（四个 S1 **档位**模块全关）把档位在交接之前摘掉 ——
        //      否则草稿卡会承诺一个表单必然丢弃的档位（保存时那一格传的是 nil），卡与账对不上；
        //   ② ⭐ C4 起再问一句「**这一档此刻选得出来吗**」（`ModuleToggle.selectableKinds`）：
        //      那一行的选项按模块过滤，而这张词表照旧认得出全部四档 ——
        //      只开了储值卡的人说一句「借给张三 500」，没有这一道就会拿到一张印着
        //      借贷档的草稿卡，而那正是 C4 要让它别出现的那种档位
        //      （用户手上没有借出借入那个模块，这笔账之后没有任何页面解释得了它）。
        //   ⚠️⚠️ **2026-09-01 P1 改口（这道闸本身一个字没动，改的是它的理由句）**：
        //      表单那一行已经换成「去向」（`DestinationRow`），门控是
        //      `DestinationMenu.Model.rowVisible` —— 它比这里这道闸**宽一个模块**
        //      （人情不是一个档位，却是一个去向）。⇒ 这道闸比那一行**更严**，而更严是
        //      安全方向：档位这一维只有那四个 S1 模块答得上，`.plain` 摘不摘都是无操作。
        //      草稿卡今天印的也不再是「种类 · 存入」那种档位名，而是**去向短语**
        //      （`DestinationLabel.phrase`，见 `LogSentenceIntent` / `SmartSettingsView`）。
        //   ⚠️ 表单那边确实还有一格兜底（今天叫**兜底格** `LedgerDestination.legacy`，
        //      由 `DestinationMenu.build` 把名单外的当前值原样接住；P1 之前它叫
        //      `AddTransactionFormView.ledgerKindOptions` 的末尾那一格），
        //      但那一格的射程是**编辑既有账**（别替用户删掉库里已有的档位），
        //      ⛔ 不是「让一句新说的话绕过模块过滤」——两件事的失败方向相反。
        //   ⚠️ 判据与表单同一份（两个函数都在 `ModuleToggle`）；defaults 走 manager
        //      那份注入（测试隔离，⛔ 别写死 `.standard`）。
        if let kind = draft.kind {
            let selectable = ModuleToggle.selectableKinds(defaults)
            if !ModuleToggle.ledgerKindRowVisible(defaults) || !selectable.contains(kind) {
                draft.kind = nil
            }
        }
        // ⭐⭐ 共享标的模块闸（波 3 · B3-02）——**与上面那两道逐字同构**：
        //   表单那颗「共享」开关的门控是 `ModuleToggle.aaSplitKey`（`showsAASplit`），
        //   而 `commitEdit` 那一支写 `splitTag` 之前也要过同一道闸。
        //   ⇒ 模块关着时草稿这一格必须在**交接之前**摘掉，否则草稿卡会承诺一个
        //   表单必然丢弃的标（卡上说「共享」、库里那一格是空）——
        //   R-M4 已经为档位那一格立过同一条碑。
        if draft.shared, !ModuleToggle.isOn(.aaSplit, defaults) {
            draft.shared = false
        }
        // ⚠️ 名单（`splitNames`）的模块闸**不在这里**（2026-09-21 审查修复）：`resolve` 永不填名单，
        //   这里跑的时候那一格恒为 nil —— 第一版在这里写过一道同构的闸，是死代码。
        //   名单是在多轮那一支挂上草稿的，闸在**读它的那两处**：草稿卡渲染与交接，
        //   两处共用 `LedgerSentenceDraft.aaSplitGated(moduleOn:)`。
        // ⭐⭐ 上面共享标那道闸只管**说这句话时模块就关着**那一档：`shared` 从源头被摘掉 ⇒
        //   `needsSplitNames` 恒假 ⇒ 这一轮根本不会问「这笔分给谁？」，而且模块之后再打开
        //   也⛔ 不补问（存着的草稿里那一格已经是 false，这条路不回头）。
        //   ⚠️ **问过之后才把模块关掉**那一档不归这里（那时这段代码早跑完了）：它归
        //   `aaSplitGated` 与 `AssistantThread.listening` 在读的那一刻收，两者都⛔ 不改写存着的草稿。
        // ⭐ 卡名的模块闸：`accounts` 在上面取数时就已经被同一道闸挡住（空名单 ⇒ 恒 nil），
        //   ⛔ 这里不再判第二遍 —— 判据两处各写一份正是 W4 收掉的那件事。
        // ⭐ 次数先验的模块闸（W1-B）：与上面那道**逐字同构**，只是判据窄一档 ——
        //   次数那一行归储值卡一个模块（`ModuleToggle.sessionCountRowVisible`）。
        //   ⛔ 别并进上面那个 `if`：两行的门控是两个模块，合并之后
        //   「只开了报销模块」会连带把次数也摘掉/留下，两种都是错的。
        //   ⭐ W4 已把表单那一行改成读**同一个函数**（`showsSessionCountRow` 那段碑）——
        //   「同判据、两份实现」在仓里只过了一夜。⇒ 今天「卡上印得出次数」与
        //   「表单那一行会出现」在结构上是同一件事。
        if draft.sessionCount != nil, !ModuleToggle.sessionCountRowVisible(defaults) {
            draft.sessionCount = nil
        }
        // 模型挂了、代码也一格都没读出来 → 这一句真的什么都没有，如实抛。
        if let modelError, draft.amount == nil, draft.merchant == nil {
            throw FMErrorMapping.map(modelError)
        }
        return draft
    }

    /// 多轮里「店名改成 X」那一跳（2026-08-19 R-O）：**只抽商户一格**。
    ///
    /// ⭐ 落地照旧过 `LedgerSentenceRules.sanitizedMerchant` 的五道闸 ——
    /// 多轮改的是「听懂哪一格」，⛔ 不是把已经关死的那扇门重新打开
    /// （自由 String 是这条链路唯一的漏斗口，整句话灌进来 / 切一半店名下来都在那儿挡）。
    ///
    /// - Returns: nil = 这一句里没读出一个能用的店名。⛔ 调用方**如实说**，别静默不动。
    static func followUpMerchant(reply: String,
                                 manager: TransactionManager) async -> String? {
        guard let schema = try? LedgerSentenceSchema.merchantOnlySchema() else { return nil }
        let raw: [String: String]
        do {
            // ⚠️ 每轮全新 session（P3）。这一跳与别的跳是**两次独立请求**。
            let session = LanguageModelSession()
            let response = try await session.respond(
                to: LedgerSentenceSchema.merchantFollowUpPrompt(reply: reply),
                schema: schema,
                options: AssistantModelOptions.standard)
            raw = LedgerSentenceSchema.decode(response.content)
        } catch {
            // 模型这一跳挂了 = 这一格读不出来。⛔ 不抛：草稿卡原样留着，用户再说一遍即可。
            return nil
        }
        // ⭐ N-C1（2026-10-14）：分类名单在模型那一跳**之后**读（与改前同序），读库跳回主 actor
        //   （碑在 `LedgerExtractionVocabulary`）；闸门本身是纯计算，回到全局执行器上跑。
        let categories = await LedgerExtractionVocabulary.read(manager, for: .sentenceFollowUp).categories
        // ⚠️ 闸门吃的是**用户这一句回话**（店名要在这句话里真的出现过）。
        return LedgerSentenceRules.sanitizedMerchant(raw["merchant"],
                                                     in: reply,
                                                     categories: categories,
                                                     amountTokens: LedgerSentenceRules.amountTokens(in: reply))
    }
}

// MARK: - 草稿 → 确认表单的预填

extension TransactionDraft {
    /// 分类来源的类型化视图。存储是 `categoryEvidenceRawValue`（JSON 键 `categoryEvidence`，碑在那一格上）——
    /// 枚举住在只编进 App 的 `LedgerSentenceSchema.swift`，这个扩展因此也只在 App 侧。读不出的原始串 ⇒ nil。
    var categoryEvidence: LedgerCategoryEvidence? {
        get { categoryEvidenceRawValue.flatMap(LedgerCategoryEvidence.init(rawValue:)) }
        set { categoryEvidenceRawValue = newValue?.rawValue }
    }
}

extension LedgerSentenceDraft {

    /// Card rendering and form handoff read the same current form capabilities.
    /// The original draft stays intact, so switching modules back on restores its fields.
    func formGated(modules: DestinationMenu.ModuleFlags, sessionCountRowVisible: Bool,
                   aaSplitOn: Bool) -> LedgerSentenceDraft {
        var out = aaSplitGated(moduleOn: aaSplitOn)
        let destination = DestinationMenu.derive(kind: kind, accountName: accountName,
                                                isRelationsCategory: false, modules: modules)
        let menu = DestinationMenu.build(cards: [accountName].compactMap { $0 },
                                         modules: modules, current: destination,
                                         flattensCards: false)
        if !menu.rowVisible {
            out.kind = nil
            out.accountName = nil
        }
        if !(sessionCountRowVisible && (destination.isCardFamily || sessionCount != nil)) {
            out.sessionCount = nil
        }
        return out
    }

    /// **AA 计算器模块此刻关着时，这份草稿还剩哪几格。** 开着时恒等（原样返回 self）。
    ///
    /// ⭐ 只摘两格：`shared` 与 `splitNames`。为什么是这两格 —— 表单那一侧它们仨全挂在
    ///   同一个 `showsAASplit` 下：「AA 计算器」那一行、「共享」那颗开关、`commitEdit`
    ///   写 `splitTag` 那一支。模块关着 ⇒ 表单接不住 ⇒ 卡上就不该承诺。
    /// ⭐ **读时投影，⛔ 不改写存着的草稿**：模块再打开时这两格原样回来
    ///   （理由三条写在 `AssistantThread.listening` 上）。
    /// ⭐ **两个调用点共用这一份判据**（`SmartSettingsView.logCard` 渲染那一刻、
    ///   `handOffToForm` 按下那一刻），所以交出去的 ⊆ 卡上印的。它是幂等的，
    ///   而且 `gated(false).gated(true) == gated(false)` —— 渲染时关、按下时刚开，
    ///   交出去的也不会比卡上多。
    /// ⚠️ 它与**抽取闸**是两件事：抽取闸管「说这句话时模块就关着」那一档，从源头把
    ///   `shared` 摘掉（`LedgerSentenceExtractor.extract`，`LogSentenceIntent` 只靠它）；
    ///   这一份管「问过之后才关」那一档。
    func aaSplitGated(moduleOn: Bool) -> LedgerSentenceDraft {
        guard !moduleOn else { return self }
        var out = self
        out.shared = false
        out.splitNames = nil
        return out
    }

    /// 折成表单认识的那份草稿。⛔ **它还没落库**（见文件头）。
    ///
    /// - Parameter today: 相对日期的锚点。⚠️ 必传 —— ⛔ 别在这里读 `Date()`，
    ///   那会让单测的期望值随日子漂（同 `LedgerSentenceRules.date(for:today:)`）。
    ///
    /// ⚠️ 三条口径写死在这里，⛔ 别在调用点各写一份：
    ///  · **金额缺了就不该走到这里**（`canConfirm` 是唯一闸门）—— 兜底给 0 只是
    ///    防御性的，表单的 `canSave` 要求 > 0，用户按不下保存；
    ///  · 币种再过一次 `DraftAudit` 的 ISO 校验（`canonicalCurrency` + `isKnownCurrencyCode`）：
    ///    `LedgerSentenceRules` 那一层是从**封闭词表**里挑的，这一层挡的是词表本身脏了
    ///    （账本里存着一个坏币种码时 `recentCurrencies` 会把它端上来）。
    ///    ⚠️ 这与 `LogWalletTransactionIntent.makeDraft` 是同一道闸、同一个理由：
    ///    一个 `currencyCode = "TESCO STORES"` 的分组会让那笔钱从此不进任何合计。
    ///  · 商户空串是**合法**的（列表/详情/回执都有「未知商户」兜底），
    ///    ⛔ 别折成 "Unknown" 哨兵 —— 存一个假名字进库，事后就分不清真假。
    func transactionDraft(today: Date, calendar: Calendar = .current) -> TransactionDraft {
        let canonical = DraftAudit.canonicalCurrency(currency)
        let safeCurrency = DraftAudit.isKnownCurrencyCode(canonical) ? canonical : HomeCurrency.current
        return TransactionDraft(
            amount: amount ?? 0,
            currency: safeCurrency,
            merchant: merchant ?? "",
            // 空串 → `saveAndFinish` 还原成 nil → `TransactionManager.save` 内走
            // `suggestCategory` 规则引擎：用户自建规则天然优先。
            categoryName: category ?? "",
            categoryWasUserSelected: categoryWasUserSelected,
            categoryEvidenceRawValue: categoryEvidence.rawValue,
            date: LedgerSentenceRules.date(for: day, today: today, calendar: calendar),
            // 档位先验（R-M4）。写侧口径走 `LedgerKindBridge`（`.loan` 一律落
            // `loanOut`）；nil = 普通，表单照旧从「普通」起步。
            entryKind: kind?.storedWriteValue,
            // 次数先验（W1）。⚠️ 恒为正 —— 符号在表单里跟着金额定
            //（`StoredValueBalance.sessionCount` 是全 App 唯一判它的地方）。
            // ⚠️ 单位不跟着走：它由写侧从 `Transaction.sessionUnit` 取（碑在
            //   `TransactionDraft.quantity` 上）。
            quantity: sessionCount,
            // ⭐ 波 3 的四格（B3-01…B3-04）+ 2026-09-20 的名单那一格。
            // ⚠️ 四条口径写在这里，⛔ 别在调用点各写一份：
            //  · **备注原样递**（已过 `notePrior` 的空白折叠与长度闸）；
            //  · **两个布尔折成契约值**（`sharedSplitTag` / `taxRelevantTag`）——
            //    值的写法只有这一处，⛔ 调用点不许再拼一个串；
            //  · **卡名原样递**（`accountPrior` 给的就是活名单里那个拼写，
            //    而那份名单已经按 `LedgerKindFootprint.foldKey` 折叠去重过）；
            //  · **名单原样递**（已过 `LedgerSentenceRules.splitNames` 的闸：
            //    零规范化、不去重、整份过或整份 nil）——⛔ 调用点不许再切一次，
            //    也⛔ 不许在这里去重（去重会改 K ⇒ 改每份金额，而那是一次
            //    用户看不见的算术改动；重名由 `AASplitIOUBridge.shares` 的
            //    「其他人」合成行**可见地**接住）。
            //  · ⭐ **`[]` 在这里折回 nil**（2026-09-21，§7-103 ④）：空数组是助手页上
            //    「这一问问过、用户回绝了」的记号（碑在 `LedgerSentenceDraft.splitNames`），
            //    ⛔ 不出那一页。⚠️ 这一折**今天在屏上、在库里都是零差别**，⛔ 别把它读成在挡一个
            //    可见缺陷：表单那一侧是 `draft?.splitNames ?? []`（`AddTransactionFormView.init(draft:token:)`），
            //    nil 与 `[]` 落到同一个 @State；`.badge(0)` 本来就不显示（碑在 `aaSplitRow`）；
            //    `AASplitPrefill.seed` 对两者同给 `.notSeeded`。它是**口径收敛**（2026-09-22 审查改口）。
            //    判据走 `hasSplitRoster`（全 App 唯一那条「有没有名单」）；「整份过或整份 nil」
            //    这条口径照旧逐字成立。⚠️ 另一个调用方（`LogSentenceIntent`）那一格恒为 nil，行为不变。
            note: note,
            accountName: accountName,
            splitTag: shared ? Transaction.sharedSplitTag : nil,
            taxTag: taxRelevant ? Transaction.taxRelevantTag : nil,
            splitNames: hasSplitRoster ? splitNames : nil
        )
    }
}
