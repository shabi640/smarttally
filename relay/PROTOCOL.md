# Smart Tally 转发服务 · 协议 v1

> 给写 Swift 客户端的人看：照这页实现，不用读服务器源码。
> 协议版本 **1**（`GET /healthz` 返回 `"protocol": 1`；路径前缀 `/v1`）。不兼容的改动会换成 `/v2`，v1 保留到 App 全部升级为止。
> （2026-11-12 的订阅修订对线上格式是不兼容的改动；App 没上架过、服务器没部署过，世上没有旧客户端，所以仍叫 v1，见 §13。）
> 依据：`docs/v7/ai/RULINGS.md`（A2 / A5 / A6 / B 段；**F8-46 五层验订阅、F8-47 沙盒**）。实现：`relay/src/`。
> 2026-11-24 起多一条可选的上游：订阅店面在内地的用户，掌柜联网改走阿里云百炼的通义千问（`QWEN_ENABLED`，默认关）。Anthropic 那一路的请求、响应、错误一个字节没变；换票回包多一格 `upstream_region`；千问路另有 §8.2a / §8.3 / §8.5 / §9 写的那些不同（§13）。

## 0. 总览

```
App（主进程）                                     relay                                    苹果 / Anthropic
 │ 1 POST /v1/attest/challenge ──────────────────▶ 发一次性挑战（5 分钟）
 │ 2 POST /v1/attest/register  （attestation）───▶ 验证书链 / nonce / key id …，存公钥
 │ 3 POST /v1/attest/challenge ──────────────────▶
 │ 4 POST /v1/session  （assertion + 订阅凭据）──▶ 验设备签名 / 计数器 → 验订阅凭据（苹果的证书链、bundle、商品、环境）
 │                                                  → 自己去问苹果这笔订阅现在的状态 ──────▶ App Store Server API
 │                                                  → 设备名额 → 发会话票（≤ 1 小时，绑设备钥匙 + 这笔订阅）
 │ 5 POST /v1/keeper/messages  Bearer <票>        ▶ 验票 → 订阅的代数 → **逐请求签名** → 钉死模型参数、
 │     + X-ST-Assertion / X-ST-Timestamp             每台设备 / 每笔订阅的配额、全局预算、硬闸 ─▶ Anthropic /v1/messages（流式）
 │ ◀──────────────────── 完整 message JSON（或 SSE 原样透传）◀──────────────────────────────
                                                   ▲ POST /v1/appstore/notifications ◀──────── 苹果的服务器通知（退款 / 撤销 / 到期）
                                                     验签 → 这笔订阅的票当场全部作废（§12；不是 App 调的）
```

- 第 1–2 步每台设备（每把 App Attest 密钥）**只做一次**；第 3–4 步在票过期 / 作废时重做；第 5 步是日常调用，**每一个请求都要用设备钥匙签名**（§8.0）。
- 五层各在哪（RULINGS F8-46）：① 正版 App + 每个请求都签名 = §4、§5、§8.0；② 订阅是真的、服务器自己问苹果 = §5；③ 退款 / 取消马上生效 = §12；
  ④ 票绑设备、短有效期 = §6；⑤ 限量封顶 = §8.5。任何一层验不过、查不到、配置缺、时间不对，都是拒绝——没有「先放行」这条路。
- 只走 HTTPS；只收 `Content-Type: application/json`（`/v1/attest/challenge` 不需要请求体）；没有 CORS。
- App Attest 只在主 App 进程可用；模拟器不支持（`DCAppAttestService.shared.isSupported == false`），那时走 §7 的开发旁路。

## 1. 通用约定

| 项 | 规定 |
|---|---|
| 编码 | 请求、响应都是 UTF-8 JSON。二进制字段（key id、attestation、assertion、client_data）用 **base64**（标准字母表，带不带 `=` 都行；也接受 base64url）。 |
| 请求体上限 | 掌柜端点默认 **4 MiB**（`MAX_BODY_BYTES`）；超了回 413 `payload_too_large`（`error.limit_bytes` 是这个端点的上限）。掌柜请求遇到它时，App 按「新开一段对话」处理（与 422 `context_too_large` 同一个落点）。之所以给得宽：`tools` 会话整段原样发，压缩之后请求体还会继续变大（§8.4 第 3 条）。**登记（§4）、换票（§5）是 256 KiB**（常量；合格的请求按各字段的上限算最大约 88 KB / 60 KB，第三轮 RS3 收的），苹果通知（§12）也是 256 KiB。 |
| 每个响应都带 | `X-Request-Id: req_…`（报问题时给这个号）、`Cache-Control: no-store`（SSE 是 `no-cache`）。 |
| 错误体 | `{"error": {"code": "…", "message": "…", "retry_after": 30, …}, "request_id": "req_…"}`。**App 只按 `code` 分支**；`message` 给人看，措辞会变。 |
| `Retry-After` | 凡是「等一会儿再试」的错误都同时带响应头 `Retry-After: <秒>` 和 `error.retry_after`。 |
| 时间 | 日额度按 **UTC** 零点翻篇。逐请求签名里的时间戳按**服务器的钟**（§5 的 `server_time`、§8.0）。 |
| 超时 | 服务器对**一次掌柜请求的全程**（硬闸计数 + SDK 重试 + 转发 + SSE 整条流）设总时限 `UPSTREAM_TIMEOUT_MS`（默认 **90 秒**，SDK 重试 `UPSTREAM_MAX_RETRIES` 默认 **1** 次；RULINGS H3-82，原来 180 秒、2 次），到点回 504 `upstream_timeout`（流已开始的话发 `event: error`）。所以 App 的非流式请求超时设 **≥ 100 秒**（90 秒 + 网络余量；App 现在就是 100 秒）就一定能拿到服务器的回答；流式请求服务器每 15 秒发一次 `ping`，可以用较短的空闲超时。依据（Windows 评测会话 2026-11-13 实测，直连 API 15,017 次调用）：工具路线首轮最长 7.70 秒、后续轮最长 8.02 秒，带压缩的一轮 6.5 / 11 秒，跑满 12,000 上限的两次 63.8 / 66.6 秒——90 秒让跑满上限的也能自然结束。**服务器调长这个数之前，App 要先跟着调**；而且别调过约 120 秒——请求经 Cloudflare 进来，它等源站最多 125 秒，过了回它自己的 524（README 第 2B 节）。 |

## 2. `GET /healthz`

`200 {"status": "ok", "protocol": 1}`。不需要鉴权，不计配额。

## 3. App Attest 第一步：`POST /v1/attest/challenge`

请求：无请求体（或空 JSON）。不按来源限速（服务器不读访客的 IP，§8.5 末尾）。

响应 `200`：

```json
{"challenge": "AQAAAZ…76 个 base64url 字符…", "expires_in": 300}
```

- 挑战是 76 个字符的 base64url（无填充）字符串，里面带着过期时间和服务器签名（服务器发挑战时不存任何东西）。**一次性**：被 register 或 session 用过一次就作废，无论成败；5 分钟后过期。
- 挑战是不透明字符串：App 不解码、不改写、不要假设长度，原样参与下面的哈希。

## 4. App Attest 第二步：`POST /v1/attest/register`

App 端：

```swift
let service = DCAppAttestService.shared
guard service.isSupported else { /* 走开发旁路或提示不支持 */ }
let keyId = try await service.generateKey()                        // base64 字符串，存进钥匙串
let challenge = try await fetchChallenge()                          // §3
let clientDataHash = Data(SHA256.hash(data: Data(challenge.utf8)))  // ← 哈希的是挑战字符串的 UTF-8 字节
let attestation = try await service.attestKey(keyId, clientDataHash: clientDataHash)
```

请求：

```json
{"key_id": "<generateKey() 返回的 base64 字符串，原样>",
 "attestation": "<attestKey 返回的 Data 的 base64>",
 "challenge": "<第 3 节拿到的挑战，原样>"}
```

服务器按苹果文档逐项校验（任何一项不过都回 403 `attestation_invalid`）：

1. attestation 是 CBOR：`{"fmt": "apple-appattest", "attStmt": {"x5c": [凭证证书, 中间证书], "receipt": …}, "authData": …}`；
2. 证书链：凭证证书 ← 中间证书 ← **Apple App Attestation Root CA**（服务器配置的根），且都在有效期内；
3. `clientDataHash = SHA256(UTF-8(challenge))`，`nonce = SHA256(authData ‖ clientDataHash)`；
4. `nonce` 等于凭证证书扩展 **OID 1.2.840.113635.100.8.2** 里的值（`SEQUENCE { [1] EXPLICIT OCTET STRING }`）；
5. `SHA256(凭证证书公钥的未压缩点 0x04‖X‖Y)` 等于 key id（base64 解码后的 32 字节）；
6. `authData[0..32] = SHA256(UTF-8("<TeamID>.<bundle id>"))`（服务器的 `APP_ID`）；
7. `authData[33..37]`（签名计数器，大端）等于 0；
8. `authData[37..53]`（aaguid）是 `"appattestdevelop"`（开发环境）或 `"appattest"` 后跟 7 个 `0x00`（生产环境），且在服务器 `APP_ATTEST_ENV` 允许的范围内；
9. `authData` 里的 credentialId 等于 key id。

成功 `201`：

```json
{"registered": true, "environment": "production"}
```

服务器存下：key id、凭证证书公钥、计数器 0、环境，以及 attestation 里的 `receipt`（留着以后向苹果查风险指标用，现在不查）。**不返回令牌**——接着走第 3、4 步拿令牌。

| 失败 | 状态 / code | App 该做的 |
|---|---|---|
| 挑战不存在 / 用过 / 过期 | 400 `challenge_invalid` | 重新领挑战再 attest；同一把 key 若被系统拒绝（`DCError.invalidKey`），就 `generateKey()` 新建一把 |
| 校验没过 | 403 `attestation_invalid` | 丢掉这把 key，`generateKey()` 新建一把再试一次；仍失败就当作设备不支持 |
| 新登记太多 | 429 `registration_limited` | 全服务当天的新登记超过上限（`REGISTRATIONS_PER_DAY`）；按 `Retry-After`（到 UTC 零点）再试，期间提示「现在连不上」 |
| 请求体超过 256 KiB | 413 `payload_too_large`（`error.limit_bytes`） | 客户端 bug（合格的登记请求体按字段上限算最大约 88 KB） |
| key id 已登记 | 409 `device_already_registered` | 说明之前已登记成功（例如响应丢了）：直接去换令牌 |
| 服务器没配苹果根证书 | 503 `relay_misconfigured` | 部署问题，提示「现在连不上」 |

## 5. App Attest 第三步：`POST /v1/session`（带订阅凭据）

App 端：

```swift
// 订阅凭据：苹果签名的交易 JWS（StoreKit 2 的 Status.transaction.jwsRepresentation；App 里从 SubscriptionService.credentials() 拿）。
// 拿不到（没订着 / 本机验签没过）⇒ 不建会话、不发任何请求。
let transactionJWS: String = credentials.transactionJWS
let challenge = try await fetchChallenge()                                            // §3
let clientData = try JSONSerialization.data(withJSONObject: [
    "challenge": challenge, "purpose": "session",
    "transaction_sha256": hexLowercase(SHA256.hash(data: Data(transactionJWS.utf8))), // ← 把「带的是哪一份凭据」签进去
])
let clientDataHash = Data(SHA256.hash(data: clientData))                              // ← 哈希的是 clientData 的字节
let assertion = try await service.generateAssertion(keyId, clientDataHash: clientDataHash)
```

请求：

```json
{"key_id": "<同上>",
 "assertion": "<generateAssertion 返回的 Data 的 base64>",
 "client_data": "<上面 clientData 的字节，原样 base64>",
 "subscription": {"transaction": "<交易 JWS，原样（三段，用 . 连着）>"}}
```

- `client_data` 解码后必须是 JSON 对象，且 `"purpose": "session"`、`"challenge"` 是服务器发的未用过的挑战、`"transaction_sha256"` 是
  `subscription.transaction` 这串字符的 UTF-8 字节的 SHA-256（小写十六进制）。JSON 的键序、空格随意——服务器对**你发来的那串字节**算哈希，所以签名和上传的必须是同一份 `Data`。
- `subscription.transaction` 必带，≤ 32,768 个字符。**不带续订信息**（`renewalInfo`）：自动续订开没开、宽限期到哪天，服务器自己去问苹果。

服务器按这个顺序办（前一步不过，后一步不做）：

1. **设备**：assertion 是 CBOR `{"signature": …, "authenticatorData": …}`；`nonce = SHA256(authenticatorData ‖ SHA256(client_data 字节))`；用登记时存的公钥按
   **ECDSA P-256 / SHA-256** 验 `signature`（DER 编码）对 `nonce` 的签名；`authenticatorData[0..32] = SHA256(APP_ID)`；`authenticatorData[33..37]` 的计数器
   **严格大于**服务器存的上一次值（然后更新）；`client_data` 里的 `transaction_sha256` 与带来的凭据对得上。
   **这一步过了才数一次「这把钥匙」**（第三轮 RS3，总控定的）：这把钥匙最近一分钟里已经换过 `SESSION_EXCHANGES_PER_MINUTE_PER_DEVICE`（默认 6）次票
   ⇒ 429 `rate_limited`（带 `Retry-After`），不往下走（不验订阅凭据、不问苹果）。过了这一步的请求哪怕后面被拒，也算这把钥匙的一次；这一步没过的不算。
2. **订阅凭据**（App 带来的那份）：紧凑 JWS，头里 `alg` 是 `ES256`、`x5c` 正好三张证书；`x5c` 的根与服务器钉住的 **Apple Root CA - G3** 逐字节相同，
   叶 ← 中间 ← 根逐级签发、都在有效期内，叶证书带苹果的标记扩展 OID `1.2.840.113635.100.6.11.1`、中间证书带 `1.2.840.113635.100.6.2.1`；用叶证书的公钥验签名。
   然后核体里的字段：`bundleId` 是本 App（`APP_ID` 去掉 Team ID）、`productId` 是 `mingzhouli.paylog.personal.finance.monthly`（`APPSTORE_PRODUCT_ID`）、
   `environment` 是 `Production`（`Sandbox` 只在服务器开了沙盒开关时收；`Xcode` / `LocalTesting` 等一律不收）、有数字串的 `originalTransactionId`、
   没有 `revocationDate`、有 `expiresDate`（过没过期先记下来，结合第 3 步苹果的回答判——宽限期里手机上那份本来就是过了期的）。
   **家人共享来的不收**（RULINGS F9-58：用户不开家人共享）：`inAppOwnershipType` **正好是** `FAMILY_SHARED` ⇒ 403 `subscription_invalid`；
   没有这一格、或是别的值（`PURCHASED` 等）照常（字段名是照苹果文档的记忆写的：宁可漏拦，不可把所有人都拦掉）。
   **这一步过了才数一次「这笔订阅」**（同上）：这笔订阅（原始交易号）最近一分钟里已经换过 `SESSION_EXCHANGES_PER_MINUTE_PER_SUBSCRIPTION`（默认 12）次票（几把钥匙合计）
   ⇒ 429 `rate_limited`（带 `Retry-After`），不问苹果。管的是「一个人登记很多把钥匙、拿同一份凭据轮着换票」。
   这两道都不看 IP，也不是不看来源的总闸：键是验过签名的钥匙、验过苹果签名的订阅，只有拿着那把钥匙 / 那份凭据的人才数得到它头上（§8.5 末尾）。
3. **服务器自己去问苹果**：用 App Store Server API 按原始交易号查这笔订阅现在的状态（生产 / 沙盒各问各的主机）。回包里那份交易同样验证书链与签名，
   再核 bundle、商品、环境、原始交易号。只有苹果说 **1（订着）** 或 **4（扣款没成、还在宽限期）** 才往下走；2（到期）、3（扣款重试、不在宽限期）、5（撤销 / 退款）拒绝。
   苹果说 1 时，苹果回的那一期和手机带来的那份都得没过期（手机带的是过了期的 = 续订之后本机还没换新凭据：回 `subscription_expired`，App 刷新本机订阅状态后带新的来）；
   苹果说 4 时看宽限期截止时间。苹果回的那份交易同样不收家人共享来的（同第 2 步）。
   **查不到、连不上、超时、苹果限流、回包对不上，一律拒绝**（不拿手机带来的那份凭据顶替）。每次建会话都现问，不用上一次的结果。
   苹果说「暂时查不到、可以再试」的两种 404（`AccountNotFoundRetryableError` 4040002 / `AppNotFoundRetryableError` 4040004，苹果《Error codes》页的 "Errors to retry" 一组，这个接口的 404 响应表里只有这两个可重试的）服务器自己隔 1 秒、2 秒再问，最多一共 3 次，都在 `APPSTORE_TIMEOUT_MS` 那一个时限里；
   还是这样 ⇒ 503 `subscription_check_unavailable`（不是 `subscription_invalid`）。别的 404（这笔交易不存在等）照旧 403 `subscription_invalid`、不重试（2026-11-17 上架前那一批，§13）。
   主机名：默认 `api.storekit.apple.com` / `api.storekit-sandbox.apple.com`（苹果 2026-05-05 起推荐的；生产、沙盒两个都对过《Get All Subscription Statuses》页的原文，2026-11-17），`APPSTORE_API_LEGACY_HOSTS=true` 改回旧的 `…itunes.apple.com` 那一对。
   问完记下**这一期**（每期限额按它算，§8.5）：苹果回的那笔最新交易的 `purchaseDate` → `expiresDate`。开始时刻比记着的晚（续订了，苹果回的是新一期的交易）
   ⇒ 换成新的一期、花费从零记；开始时刻一样（同一期，或者扣款没成、宽限期里苹果回的还是旧的那笔）⇒ 花费接着记。
   那笔交易没有 `purchaseDate`（定不了这一期、封不了顶）或开始晚于结束 ⇒ 403 `subscription_invalid`。
   **读店面、定上游**（2026-11-24 起，只在服务器开了 `QWEN_ENABLED` 时；关着时店面不读不比、不写任何日志）：苹果回的那笔最新交易体里有 `storefront`（App Store 店面，ISO 3166-1 三字母大写码，是用户账户所在的国家 / 地区）。
   它在 `CN_STOREFRONTS`（默认 `CHN`）里 ⇒ 这笔订阅的掌柜走通义千问（`upstream_region: "cn"`），否则走 Anthropic（`"us"`）。依据只认**苹果回的那一笔**，手机带来的那份凭据里的 `storefront` 只拿来对照
   （两份都有且不同 ⇒ 记一条 `storefront_mismatch`，以苹果的为准）；苹果回的交易缺 `storefront` 或形状不是三个大写字母 ⇒ 走 Anthropic 并记 `storefront_missing`
   （缺字段时走老路，不会把外区的人送去内地）。店面**不影响收不收**这笔订阅，只决定上游。⛔ 两条告警只带请求号、订阅 hash 与固定文字，日志里绝不写店面的值。
4. **设备名额**（RULINGS F9-52：**按一天算**）：这笔订阅名下最近 `SUBSCRIPTION_DEVICE_WINDOW_SECONDS`（默认 86,400 秒 = 一天）里换过票的设备，
   算上这一台不超过 `SUBSCRIPTION_MAX_DEVICES`（默认 3）。每换一次票，这台设备的名额占到「此刻 + 窗口」，续期只往后延、不往前缩；
   已经占着名额的设备续票不受限。名额不跟票走：票最长一小时就过期，名额照样占到满一天。苹果的收紧类通知（§12）清掉这笔订阅的全部名额。
5. **发票**（§6）。

成功 `200`：

```json
{"token": "st2.eyJ2Ijoy….kq3…", "token_type": "Bearer", "expires_in": 3600, "expires_at": "2026-11-11T13:00:00.000Z", "server_time": 1794393600000, "upstream_region": "us"}
```

- `upstream_region`（2026-11-24 起，**总是带**，服务器没开千问时也带 `"us"`；旧 App 忽略这一格）：这张票的掌柜走哪家上游。`"us"` = Anthropic 那一路（与 `INFERENCE_GEO` 无关），`"cn"` = 阿里云百炼的通义千问（北京）。
  票绑着它（§6），同一笔订阅换区 / 换配置之后下一次换票才会变；App 看到它变了就该按新的上游重新摆同意（同意卡与上游是一对）。
- `expires_in` = `SESSION_TTL_SECONDS`（默认 3600，最长也只能 3600）与「这笔订阅眼下保证能用到的时刻」（本期到期日；宽限期里是宽限期截止）两者取早的那个：**票不会活过订阅**。
  所以它可能比一小时短得多（沙盒的订阅周期只有几分钟，票也就几分钟）。
- `server_time`：服务器此刻的钟（Unix 毫秒）。App 记下「服务器的钟 − 本机的钟」，之后逐请求签名的时间戳都按服务器的钟写（§8.0）——用户手机的钟不准也不会被拒。

| 失败 | 状态 / code | App 该做的 |
|---|---|---|
| 挑战问题 | 400 `challenge_invalid` | 重新领挑战再签 |
| `client_data` 格式不对 / 没带 `subscription.transaction` | 400 `invalid_request` | 客户端 bug |
| 请求体超过 256 KiB | 413 `payload_too_large`（`error.limit_bytes`） | 客户端 bug（合格的换票请求体按字段上限算最大约 60 KB） |
| 换票太频繁：这把钥匙一分钟里换票到了 `SESSION_EXCHANGES_PER_MINUTE_PER_DEVICE`（默认 6）次，或这笔订阅到了 `SESSION_EXCHANGES_PER_MINUTE_PER_SUBSCRIPTION`（默认 12）次（第 1、2 步之后） | 429 `rate_limited`（带 `Retry-After`，最长 60 秒） | 按 `Retry-After` 等；提示「现在连不上」（App 现成的落点）。正常使用碰不到：票一小时才换一次 |
| 设备没登记（例如服务器数据丢了） | 403 `device_unknown` | `generateKey()` 新建一把 key，重新走第 1–2 步 |
| 设备被停用 | 403 `device_revoked` | 停止重试，提示「现在连不上」 |
| 签名 / 计数器不过，或签名没盖住带来的凭据 | 403 `assertion_invalid` | 重领挑战重签一次；仍失败按 `device_unknown` 处理 |
| 订阅凭据验不过 / 苹果查不到这笔交易（苹果说「可以再试」的那两种 404 除外，见下面 `subscription_check_unavailable` 那行）/ 不是这个商品 / 家人共享来的 / 苹果回的交易没有 `purchaseDate` | 403 `subscription_invalid` | **不换 key**；让本机的订阅状态重新取一遍，**再取一次凭据：变了**（最常见的是续订之后头一句——票卡在上一期的结束，重握手时手机带的还是上一期的交易，本表下一行；刷新之后 StoreKit 给了新一期的）**就带新的重握一次，只这一次**；凭据没变、或者重握还是这四个码之一 ⇒ 本机仍认为订着 ⇒ 掌柜说「订阅没通过验证，这一句没发出去。」（RULINGS F9-50，不给「再试一次」）；本机也认为没订着了 ⇒ 照「订阅停了」那一套 |
| 苹果说这笔订阅现在不在有效期 | 403 `subscription_expired` | 同上 |
| 苹果说已撤销（退款 / 家人共享收回） | 403 `subscription_revoked` | 同上 |
| 沙盒订阅，而服务器没开沙盒开关 | 403 `subscription_sandbox_rejected` | 同上（TestFlight / 开发包对着正式服务器就是这个结果，§7.1；四种情况同一句，测试版不另说） |
| 服务器这会儿向苹果问不出结果（连不上、超时、限流、5xx、回包对不上，或苹果说「暂时查不到、可以再试」而服务器在时限里重试完仍是这样） | 503 `subscription_check_unavailable`（带 `Retry-After`） | 提示「现在连不上」，可以再试 |
| 这笔订阅最近一天里用过的设备到顶了（§5 第 4 步） | 429 `subscription_device_limit`（`Retry-After` = 最早一个名额让出来还要多少秒，最长一天；`error.limit` = 几台） | 不重试；掌柜说「这个订阅今天已经在 3 台设备上用过了，明天再来。」（RULINGS F9-51；「3」取 `error.limit`，没给就用 3；不给「再试一次」） |
| 服务器没配订阅校验 / 苹果不认服务器的 API 凭据 | 503 `relay_misconfigured` | 部署问题，提示「现在连不上」 |

## 6. 会话票

- 不透明字符串，形如 `st2.<base64url>.<base64url>`（HMAC-SHA256 签名，只有服务器能验）。App **不要解析**，只存在内存里，原样放进 `Authorization: Bearer <票>`。
- **绑着两样东西**：换票的那把设备钥匙（之后每个请求都得再用它签名，§8.0——别的设备拿到票也用不了）；那笔订阅的原始交易号和它的「代」。
  苹果的退款 / 撤销 / 到期通知一到（§12），这笔订阅的代数加一，**之前发的票当场全部作废**（下一次用就是 401 `token_invalid`）。
- **第三样：上游**（2026-11-24 起）。票的 payload 里只在这笔订阅走通义千问时多一格 `"up": "qwen"`；没有 `up` = Anthropic。所以千问总开关关着时发出的票与以前**逐字节相同**、旧票照常能用（旧票全是 Anthropic 的），票仍是 `st2` / `v: 2`。
  带了 `up` 而值不是 `"qwen"` ⇒ 票无效（401 `token_invalid`）。掌柜端点按票上的上游走，**不再问苹果**；票说 `qwen` 而服务器现在没开千问（`QWEN_ENABLED=false`，重启之后）⇒ 401 `token_invalid`，
  App 照常重握手、拿到 `upstream_region: "us"` 的新票。⛔ 绝不把一张千问票的话转给 Anthropic，反之亦然。
- 有效期见 §5 的 `expires_in`（最长 1 小时，不会活过订阅）。建议在过期前 1 分钟主动换新，**但提前量不超过这张票寿命（`expires_in`）的四分之一**：
  票不会活过订阅，一期最后一分钟里发的票只有几十秒（沙盒的一期只有几分钟，更常见）——固定提前 1 分钟会让这种票一拿到就「该换了」，
  每个请求都换一次票，一分钟第 7 次撞上 §5 第 1 步「每把钥匙每分钟 6 次」的换票限速（第四轮 W6，审查清单 B4）。收到 401（`token_expired` / `token_invalid` / `request_signature_invalid`）时
  重新握手一次再重发**同一个请求**（只重试一次，重发的那一发要重新签名）。订阅现在到底行不行，由握手时苹果的回答说了算。
- 服务器换了 `SESSION_SECRET` 时，旧票一律变 401 `token_invalid`：同样换一次票即可。以前的 `st1` 票（没绑订阅）不认。
- **沙盒开关关着时，绑在沙盒订阅上的票不认**（401 `token_invalid`）：开关开着那几天发出去的票，关掉开关、重启服务之后当场作废，不等它过期（§7.1）。
  App 照常重握手，握手那头回 403 `subscription_sandbox_rejected`。
- 每张票都是在服务器记下「这一期」（§5 第 3 步）之后才发的；这笔订阅在服务器上没记着这一期的票同样 401 `token_invalid`（重握手时记上）。
- **设备名额不跟票走**（§5 第 4 步）：票最长一小时，名额按一天算——票过期了、这台设备一天之内照样占着这笔订阅的一个名额。

## 7. 开发旁路（模拟器 / 自动化测试）

- 只在**开发配置**下存在：服务器的 `NODE_ENV` 不是 `production`，**而且** `APP_ATTEST_ENV` 不含 `production`（不接受正式包的设备），再设了 `DEV_BYPASS_TOKEN`。
  **生产配置下没有旁路**：设了 `DEV_BYPASS_TOKEN` 也不生效，而且服务拒绝启动；没有任何开关能在生产配置下打开它（以前的 `DEV_BYPASS_ALLOW_IN_PRODUCTION` 取消了）。
- 开着时，`Authorization: Bearer <DEV_BYPASS_TOKEN>` 直接被当作一台叫 `dev-bypass` 的设备：**不验设备、不验订阅、不要逐请求签名**（模拟器没有设备钥匙，
  本地 StoreKit 配置文件造的交易也不是苹果签的，验不了）。所有旁路请求共用一份**单独的小配额**（默认每天 50 次、50 万 token），不记在任何订阅名下，全局日预算照管，日志里每条都标 `"auth":"bypass"`。
- 旁路走哪家上游：`DEV_BYPASS_UPSTREAM=anthropic|qwen`（只认这两个值；没设 = anthropic）。`qwen` 要 `QWEN_ENABLED=true`（否则配置错，服务起不来）；**生产配置下设了它（任何非空值）服务拒绝启动**，同 `DEV_BYPASS_TOKEN` 的写法。
- 旁路只开掌柜端点这一个口子：换会话票（§5）照样要设备签名 + 订阅凭据 + 问苹果，旁路令牌换不出票。
- App 里这串字符只能来自 DEBUG 构建的本地配置（例如 scheme 的环境变量），不能编进 Release 包。
- 没开时拿任何字符串当旁路令牌，都按伪造的票回 401 `token_invalid`。

### 7.1 沙盒（`APPSTORE_ALLOW_SANDBOX`，RULINGS F8-47）

- 默认 `false`：沙盒环境的订阅凭据一律 403 `subscription_sandbox_rejected`，沙盒的苹果通知也不收。
- **TestFlight、苹果审核员、Xcode 直接装的包（没挂本地 StoreKit 配置文件时）用的都是沙盒订阅。** 所以对着一台没开开关的服务器，这些包订阅之后掌柜联不上网——这是用户定的。
  送审那几天把开关打开（服务器另问苹果的沙盒主机），过审后关掉。
- **关掉开关并重启之后，之前发给沙盒订阅的票当场作废**：掌柜端点验票时看这笔订阅记的环境，是沙盒而开关关着 ⇒ 401 `token_invalid`（与票的代数对不上同一种处理），
  重握手落 `subscription_sandbox_rejected`。正式订阅的票不受影响。
- 本地 StoreKit 配置文件（`.storekit`）造的交易环境是 `Xcode`，不是苹果签的：开不开沙盒都不收，只有模拟器 + 开发旁路那条路。

## 8. 掌柜：`POST /v1/keeper/messages`

### 8.0 逐请求签名（每一个请求都要）

票只说明「这台设备、这笔订阅在不久前验过」；**每一个请求**还要用那把设备钥匙现签一份 App Attest assertion，放在两个请求头里：

```swift
let timestamp = String(Int64((Date().timeIntervalSince1970 + clockOffset) * 1000))     // 服务器的钟（§5 的 server_time 对出来的差），毫秒
let clientData = Data([
    "ST-RELAY-REQ-1",                       // 版本
    "POST",                                 // 方法（大写）
    "/v1/keeper/messages",                  // 路径（固定这一串，不带查询串；前面有没有反向代理的前缀都签它）
    hexLowercase(SHA256(请求体的字节)),       // 就是你放进 httpBody 的那份 Data
    hexLowercase(SHA256(Data(token.utf8))), // 会话票
    timestamp,
].joined(separator: "\n").utf8)
let assertion = try await service.generateAssertion(keyId, clientDataHash: Data(SHA256.hash(data: clientData)))
request.setValue(assertion.base64EncodedString(), forHTTPHeaderField: "X-ST-Assertion")
request.setValue(timestamp, forHTTPHeaderField: "X-ST-Timestamp")
```

- `clientData` **不上传**：服务器拿它眼前这次请求的方法、路径、收到的请求体字节、`Authorization` 里的票、`X-ST-Timestamp` 照同一个写法重拼一遍，
  再照 §5 的办法验 assertion（公钥是票上那把设备钥匙登记时存的；`rpIdHash` 要对）。拼出来的和你签的不是同一串，签名就验不过。
- **计数器**：assertion 里自带一个计数器，设备钥匙每签一次加一。服务器只收**严格大于**上一次的（与换票时的 assertion 共用同一个计数）——
  所以**每发一次都要现签**：重握手之后的重发、`upstream_bad_output` 的原样重发，都是新的一份签名。
- **时间戳**与服务器的钟相差超过 `REQUEST_SIGNATURE_MAX_SKEW_SECONDS`（默认 300 秒）就拒绝。
- 顺序：验票 → 订阅的代数 → 读请求体 → **验签名** → 才解析 JSON。没签过名的内容不进解析器。
- 任何一样不对（缺头、签名不对、计数器没变大、时间戳过期、头不是合法 base64）都是 **401 `request_signature_invalid`**，不转发。App 的处理与票被拒一样：
  重新握手一次（顺便对一次钟）、重新签名、重发同一个请求；再不过就报错。
- 流式请求（`"stream": true`）一样要签。开发旁路不签（§7）。
- **两个请求别抢跑**：计数器严格递增，意味着后签的那个若先到，先签的那个会被拒（然后走上面的重握手重发，能自己恢复，只是多一趟）。App 现在同一时刻只发一个掌柜请求。

**它防住了什么**：
- 票被偷走（抓包、从内存里抠、从日志里捡）→ 别的设备没有那把私钥（锁在原设备的芯片里，导不出来），签不出来，票没用；
- 脚本 / 改过的 App 直接调接口 → 没有 App Attest 的钥匙就没有签名；
- 重放（把抓到的整个请求再发一遍）→ 计数器没变大，拒绝；
- 中途改请求体、把给这张票签的名拿去配另一张票、把换票时的签名拿来当请求签名 → 被签的字节对不上，拒绝；
- 截下一个请求压着不发、过很久再放出去 → 时间戳过期，拒绝（票本身也早过期了）。

**它防不住什么**：
- 越狱 / 被完全控制的设备上，攻击者可以让**真的 App 进程**替他签名（钥匙导不出来，但能被「借用」）。这种情况下他是在用那台设备、那笔订阅自己的额度，上面有每日限量和设备数封顶；
- 签名只盖住请求，不盖住响应（响应的完整性靠 HTTPS）；
- 服务器的钟不准会误拒所有人：服务器要开时间同步。

### 8.1 请求

```http
POST /v1/keeper/messages
Authorization: Bearer <会话票>
X-ST-Assertion: <逐请求签名，base64>
X-ST-Timestamp: <服务器的钟，Unix 毫秒>
Content-Type: application/json

{"route": "tools",
 "conversation_id": "c_7f3a9c21",
 "request": {
   "system": "…静态规则…",
   "tools": [ … ],
   "messages": [ {"role": "user", "content": "星巴克 32"} ],
   "tool_choice": {"type": "auto"},
   "output_config": {"format": {"type": "json_schema", "schema": { … }}},
   "stream": false
 }}
```

- 顶层只有 `route`、`conversation_id`（可选）与 `request` 三个键。
- `route`：`"extract"`（抽取：简单的记 / 问 / 改；**单次、无状态**）或 `"tools"`（带工具、带历史的会话：掌柜办不了的才升级到这里）。一段对话只属于一条路线，两者不混用（§8.4）。
- `conversation_id`：App 为每段 `tools` 对话生成的不透明串，1–64 个 `[A-Za-z0-9_-]`（例如 UUID 去掉连字符或保留都行），同一段对话的每次请求带同一个值，新开一段就换一个。**`tools` 路线建议必带**：服务器据此记住上一轮的上下文规模，长对话会被提前计数（§8.5），不带也能用，但长对话只靠字节数触发计数。`extract` 路线带了也不用。
- `request` 是 Messages API 的形状，但**只允许**下表这些字段：

| 字段 | 规定 |
|---|---|
| `messages` | 必填，非空数组。每条消息**只能有 `role` 和 `content` 两个键**。`role` 是 `user` / `assistant` / `system`（会话中途的 system 消息，内容只能是非空文本）。`content` 是字符串或块数组，块类型只允许：`text`、`tool_use`、`tool_result`（其 `content` 只能是字符串或 `text` 块数组，可带 `is_error`）、`thinking`、`redacted_thinking`、`compaction`（后三种只能出现在 assistant 消息里、只能在 `tools` 路线）。**图片、文档、搜索结果、服务端工具块一律 400 `block_not_allowed`**（App 不发图片和文档）。**user 消息里的块**只收它自己的字段（如 `text` 块只收 `type`、`text`、`cache_control`；多出别的键 400 `field_not_allowed`）。**assistant 消息里的块**是上游写的、App 原样带回的，服务器只查类型、不查多余的键（例如上游块带的 `citations`、`caller`），原样转发。块一律原样转发，服务器不改。 |
| `system` | 可选，字符串或 `text` 块数组。可以在块上放 `cache_control`（见 8.4）。 |
| `tools` | 可选。**只允许 App 自己定义的工具**（不写 `type` 或 `type: "custom"`，要有 `name` 和 `input_schema`）。联网搜索、代码执行这类服务端工具回 400 `tool_not_allowed`。 |
| `tool_choice` | 可选，`type` 为 `auto` / `any` / `tool` / `none`。（Haiku 5.5 接受强制工具，但强制时没有思考块。） |
| `output_config.format` | 可选，`{"type": "json_schema", "schema": {…}}`。 |
| `stream` | 可选，默认 `false`。`true` 时用 SSE 回（§8.3）。 |

### 8.2 服务器钉死的字段（客户端带了也会被剥掉）

下面这些由服务器按配置决定。客户端带了**不报错、静默剥掉**，剥掉了哪些写在响应头 `X-Relay-Stripped: model,max_tokens,…` 里（App 开发时看到这个头就该把字段删掉）：

| 字段 | 服务器的值（默认） |
|---|---|
| `model` | `claude-haiku-5-5`（`MODEL`） |
| `output_config.effort` | extract **`low`**（`EXTRACT_EFFORT`；RULINGS H4-94，2026-11-13 用户定，原来 `high`）/ tools `high`（`TOOLS_EFFORT`） |
| `thinking` | `{"type": "adaptive"}`（思考文本默认不返回，`thinking` 块里只有签名） |
| `max_tokens` | extract 8,000 / tools 12,000（`EXTRACT_MAX_TOKENS` / `TOOLS_MAX_TOKENS`，起步值；思考也算在里面） |
| beta 头 | extract 不带；tools 带 `compact-2026-01-12`。App 发的 `anthropic-beta` / `anthropic-version` 请求头一律不转发。 |
| `context_management` | extract 不带；tools 带 `{"edits": [{"type": "compact_20260112", "trigger": {"type": "input_tokens", "value": 74000}}]}`（`COMPACT_TRIGGER_TOKENS`，默认 74,000，RULINGS H3-83） |
| `cache_control`（顶层） | tools 路线 `{"type": "ephemeral"}`（自动缓存对话尾巴）；extract 路线默认不加（`EXTRACT_PROMPT_CACHE` 默认 `false`，第四轮 W6 改的：单次请求的尾巴缓存永远读不到，固定前缀靠 App 在 `system` 末尾放的断点）；`PROMPT_CACHE=false` 两条都关 |
| `temperature` / `top_p` / `top_k` | 不传（Haiku 5.5 只接受默认采样） |

块里的 `cache_control`（`system` / 消息块 / 工具上）**只允许 `{"type": "ephemeral"}`**（5 分钟缓存）；带 `ttl` 的（如 1 小时缓存）回 400 `field_not_allowed`——计价表只认 5 分钟档。

服务器给每个转给上游的消息请求加顶层 `inference_geo`（`INFERENCE_GEO`，默认 `"us"` = 只在美国运行；2026-11-17 起，硬闸的计数请求不带）。它不在上表「静默剥掉」的名单里：App 不带、也不需要带，带了照下一句回 400 `field_not_allowed`。
服务器**不加** `fallbacks`（Haiku 5.5 没有服务端回退）。除上面两张表以外的任何字段（如 `metadata`、`stop_sequences`、`fallbacks`、`output_config.task_budget`、顶层多余的键）都回 400 `field_not_allowed`，`error.fields` 列出是哪些。

#### 8.2a 千问路（票上是 `up:"qwen"`，§6）钉死的字段

允许客户端决定的字段、被剥掉的字段、`field_not_allowed` 的规则与上面完全相同（同一个 `sanitizeKeeperBody`）；不同的只是服务器转给上游的参数（`relay/src/keeper/upstream-qwen.ts` 的 `buildQwenParams`）。
用**非 beta** 的 `messages.stream`，不带 `betas`、不发 `anthropic-beta` 头；请求头里的 key 是 `QWEN_API_KEY`（SDK 把它放在 `Authorization: Bearer`）；路径 `{QWEN_BASE_URL}/v1/messages`。开着千问时服务器环境里不能有 `ANTHROPIC_CUSTOM_HEADERS`（SDK 会无条件把它里面的头并进每个请求，千问客户端也会发给百炼）：设了服务拒绝启动、探针拒绝运行；千问客户端总是传非 null 的 apiKey，所以 SDK 不读环境里的 Anthropic 凭据。

| 字段 | 千问路的值（默认） |
|---|---|
| `model` | `qwen3.8-flash`（`QWEN_MODEL`） |
| `thinking` | extract `{"type":"disabled"}`（`QWEN_EXTRACT_THINKING`）/ tools `{"type":"enabled"}`（`QWEN_TOOLS_THINKING`）；工具路线设了 `QWEN_TOOLS_THINKING_BUDGET` 才带 `budget_tokens`。千问没有 `adaptive` |
| `max_tokens` | extract 8,000 / tools 12,000（`QWEN_EXTRACT_MAX_TOKENS` / `QWEN_TOOLS_MAX_TOKENS`，起步值）。对非 qwen4 模型「max_tokens 不限制思考长度」（兼容页原话） |
| `system` / `tools` / `tool_choice` / `messages` | 原样（块里的 `cache_control` 原样转发 = 显式缓存） |
| `output_config` | 只在有 `format` 时带 `{"format": …}`；**不带 `effort`**（qwen3.8-flash 能取哪些值没查到） |
| 不带 | `inference_geo`（运行地点由接入点决定：北京）、`betas`、`context_management`（千问没有压缩：长对话到硬闸就回 `context_too_large`，App 新开一段）、顶层 `cache_control`（兼容页只提块级；隐式缓存本来自动开）、`temperature` / `top_p` / `top_k` |

兼容页没写清的几处（`budget_tokens` 还收不收、错误体的形状、`DataInspectionFailed` 的 HTTP 状态、限流回不回 `Retry-After`、顶层 `cache_control`）靠接口探针在真接口上核一次，核出来对不上的在适配层补。

### 8.3 响应

**非流式（默认）**：`200`，body 是上游返回的**完整 message，原样**：

```json
{"id": "msg_…", "type": "message", "role": "assistant", "model": "claude-haiku-5-5",
 "content": [ {"type": "thinking", "thinking": "", "signature": "…"},
              {"type": "text", "text": "…"},
              {"type": "tool_use", "id": "toolu_…", "name": "…", "input": {…}} ],
 "stop_reason": "tool_use", "stop_sequence": null, "stop_details": null,
 "usage": {"input_tokens": 812, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 4096, "output_tokens": 211, "iterations": […], …}}
```

- `content` 里的 `thinking` / `compaction` / `tool_use` / `text` 块**一个字节都不改**，`usage`、`stop_reason`、`stop_details` 原样。服务器内部用流式调用上游再收成整条（防超时），只去掉了 SDK 自己加的 `parsed_output` 字段。
- `stop_reason: "refusal"` 是正常的 200 响应（`stop_details.category` 说明原因），由 App 处理（没有服务端回退）。
- `stop_reason: "max_tokens"` 说明撞到了服务器钉死的上限，App 记一次失败；回复可能是半句话。

**流式（`"stream": true`）**：`200 Content-Type: text/event-stream`，上游的事件按原顺序、原内容逐个转发（`event: <type>` + `data: <JSON>`），即 `message_start` → `content_block_start` / `content_block_delta`（`text_delta`、`thinking_delta`、`signature_delta`、`input_json_delta`、`compaction_delta`）/ `content_block_stop` … → `message_delta` → `message_stop`。另外：

- 服务器每 15 秒插一个 `event: ping` / `data: {"type":"ping"}`，忽略即可（上游自己的 ping 不转发）。
- **连接阶段出错**（鉴权、配额、硬闸、上游第一个事件之前就失败）照常回 JSON 错误和对应 HTTP 状态码，不是 SSE。
- **流开始后出错**：发一个 `event: error`，`data` 是 `{"type": "error", "error": {"code": "upstream_busy", …}, "request_id": "req_…"}`（code 同 §9），然后断开。App 丢弃这次的半截回复，按 code 处理。

**千问路**（票上是 `up:"qwen"`）的回包与上面不同的四处——服务器**一律先收整条**（`finalMessage()`）再回，所以上游的错误都发生在回包之前、一律回 JSON 错误和对应状态码（千问路没有「流开始后出错」的 `event: error`）：
1. **没有思考块**：回包里的 `thinking` / `redacted_thinking` 块被剥掉。qwen3.8-flash 的思考块没有签名（只有 qwen4-max 有），原样回去的话，App 把它接进历史、下一轮会撞「`thinking` 要 `signature`」的 400；千问也不需要回传思考。其余块（`text`、`tool_use`…）、`usage`、`stop_reason` 原样（`stop_sequence` / `stop_details` 没给的补 `null`）。回给 App 的 `usage` 是千问报的那四项。
2. **`"stream": true` 回的是合成的 SSE**：先收整条、剥掉思考块，再按标准序列合成——`message_start`（`content` 空、`usage.output_tokens` 为 0）→ 每个块 `content_block_start` / `content_block_delta` / `content_block_stop`（`text` 块一个 `text_delta` 装全文；`tool_use` 块一个 `input_json_delta`，`partial_json` 是 `input` 的 JSON；认不得的块类型只发 start（带整块）+ stop）→ `message_delta`（`stop_reason`、`stop_sequence`、`stop_details`、`usage`）→ `message_stop`。用标准 SDK 能拼回同一条 message。服务器不插 `ping`。
3. **内容审查拦截是 200 的拒答，不是错误**：上游回 `DataInspectionFailed` / `data_inspection_failed`（任一层的错误码，或错误文字里有 `inappropriate content`；DashScope 式 `{"code":…,"message":…}` 与 Anthropic 式 `{"type":"error","error":{…}}` 两种错误体、HTTP 错误或流里的 `error` 事件都认）⇒ 服务器回 **200** 与合成的 message：
   `{"id": "msg_relay_<随机>", "type": "message", "role": "assistant", "model": "qwen3.8-flash", "content": [], "stop_reason": "refusal", "stop_sequence": null, "stop_details": {"type": "refusal", "category": "content_inspection", "explanation": null}, "usage": {全 0}}`
   （`stream:true` 时同样合成 SSE：`message_start` → `message_delta` → `message_stop`）。App 现成的拒答落点（工具循环 `refusal`、抽取路 = 这一跳弃权）接得住；**不能**落到 `upstream_invalid_request`——App 会当成「历史太长」新开一段、原样重发、再被拦一次。服务器日志里 `code=upstream_content_blocked`、`stop=refusal`（§9）。记不记账照现有规则（§8.5）。
4. **日志的 `geo`** 写常量 `cn-beijing`（不是回包报的）；`inference_geo_mismatch` 告警只对 Anthropic 路。

### 8.4 App 必须遵守的会话规则（否则上游会拒绝或丢掉推理）

1. **回传时把 assistant 的 `content` 整个原样带上**（含 `thinking`、`compaction` 块，即使 `thinking` 文本是空串、`compaction.content` 是 `null`）。不要只取文字。
2. 会话只追加、不改写：不改前面的 `system`、`tools`、旧消息，否则带回去的思考块会被拒（Haiku 5.5 的历史编辑检查）。要改就新开一段。
3. **`tools` 路线的一段对话 = 一份只追加的 `messages` 列表，每次请求都发完整的那一份**：之前每次响应的 `content`（含 `thinking`、`compaction` 块）原样追加进去，不删、不改、不重排。**压缩之后也不裁剪**：响应里出现 `compaction` 块后，照样把整段历史连同新消息发出去，压缩块之前的内容（包括那些轮里的 `thinking` 块）由上游自己丢弃——这是文档保证的标准用法。不要求、也不建议 App 在压缩后裁剪历史；「从带压缩块的那条 assistant 消息开始发」是**未验证的做法，不要用**。代价是请求体在压缩后仍会变大，见 §1 的请求体上限；越限回 413 `payload_too_large`，App 新开一段。
4. **一段对话只属于一条路线**：`extract` 是单次、无状态的，请求里不能带 `thinking` / `redacted_thinking` / `compaction` 块（带了 400 `block_not_allowed`）；`tools` 才是带历史的会话。不要把 `tools` 会话的历史拿去走 `extract`，也不要把 `extract` 的结果接成 `tools` 会话的历史。
5. 5 分钟没接话就新开一段对话（规格 §7.4，换一个 `conversation_id`）；收到 `context_too_large` 也新开一段。
6. 上下文头（日期、时区等每次会变的东西）放在第一条 user 消息里，不要放进 `system`——否则缓存每次作废。
7. 缓存断点：服务器已经开了顶层自动缓存（占 1 个断点）；App 最多再在 `system` / `tools` / 消息块上放 3 个 `cache_control`（上游上限 4 个），且只能是 `{"type": "ephemeral"}`。

### 8.5 鉴权、配额、硬闸的顺序

验票（HMAC、没过期、设备在册且没停用、订阅的代数对得上、记着这一期、沙盒订阅的票只在沙盒开关开着时认）→ 读请求体（≤ 4 MiB）→ **逐请求签名**（§8.0）→ 解析 JSON、字段与内容块校验 → 每分钟限速 → 同时进行中的请求数 →
**订阅这一期的花费** → 设备日请求数 → 设备日 token 数 → **订阅日花费 / 日请求数 / 日 token 数** → 全局日预算 → **记一次请求**（设备与订阅各记一次）→ 硬闸（必要时数 token）→ 转发。
被转发之前任何一步拒绝的请求都没有到 Anthropic；在「记一次请求」之前被拒的（票、签名、格式、限速、额度、预算）不占设备与订阅的当日次数，也不记花费。

- **每笔订阅按花费封顶**（RULINGS F9-53，用户定的数；第三轮 RS2 加）。花费 = 与下面「全局日预算」**同一套单价、同一批增量**的估算（单位微美元），
  记在这笔订阅名下（几台设备**合在一起**算）；开发旁路不记在任何订阅名下。两道：
  - **每一期** ≥ `SUBSCRIPTION_PERIOD_BUDGET_USD`（默认 $3）⇒ 429 **`subscription_period_quota_exceeded`**。「一期」= 苹果回的那笔最新交易的 `purchaseDate` → `expiresDate`
    （§5 第 3 步，跟续费日走）；首月免费那一期同样算一期、同样两道限。续订之后（握手时苹果回了新一期的交易）从零记；扣款没成（宽限期 / 重试期）没有新交易，接着记在旧的那一期上。
    有下一次续费日（苹果说订着、自动续开着）时，错误体带 **`error.resets_at`**（ISO 8601 = 这一期的 `expiresDate`，如 `"2026-12-01T09:41:00.000Z"`）并带 `Retry-After`（到那一刻的秒数）；
    **没有下一次续费日**（苹果说自动续关着 / 没给续订信息不知道开没开 / 宽限期里）**这两样都不带**。App 掌柜说「这个月联网的次数用完了，X 月 X 日恢复。」，没有 `resets_at` 只说前半句。
  - **每天** ≥ `SUBSCRIPTION_DAILY_BUDGET_USD`（默认 $1）⇒ 429 `subscription_quota_exceeded`（现成的码，`Retry-After` = 到 UTC 零点的秒数；App 照旧「今天掌柜联网的次数用完了…」）。
  - **先判期限、再判日限**：期限更久，几道同时到顶时先说它（排在设备的日额度前面），免得说「明天再来」、明天来了还是不行。
  - 花费是转发之后按 `usage` 记的，所以**到顶之前的最后那一次请求会多放过去**（例如 $0.90 时再来一次花 $0.50 的，放过去，之后才拦）。
- **每笔订阅每天的次数 / token**（RULINGS F8-46 第 5 层，留着当外圈）：请求数到 `SUBSCRIPTION_DAILY_REQUESTS`（默认 1,000）或 token 数到
  `SUBSCRIPTION_DAILY_TOKENS`（默认 10,000,000）同样回 429 `subscription_quota_exceeded`。token 的记法与下面「设备日 token 数」同一口径。
- **每笔订阅同时在用的设备数**在换票时卡（§5 第 4 步）：默认 3 台，**按一天算**（`SUBSCRIPTION_DEVICE_WINDOW_SECONDS`，默认 86,400 秒）——一台设备换过票，
  名额就占到那时 + 一天，不管票还在不在。重装 App 会换一把新钥匙，算一台新设备。

- **硬闸**：两个条件**任一**成立，服务器就先用 token 计数接口量一次（与真请求同形：同样的 model / system / tools / messages / thinking，`tools` 路线还带同样的 beta 头和 `context_management`），再决定转发：
  ① 请求体 ≥ `COUNT_TOKENS_ABOVE_BYTES`（默认 90,000 字节——工具路线首轮请求体 53,106 字节（对拍样本 `tools-round1.body.json`，2026-11-13 晚重录），阈值太低会让几乎每轮都多一次计数往返；配置上不得大于 `MAX_PROMPT_TOKENS`——内容块只剩纯文本类，1 token 至少 1 字节，字节数不到上限的请求 token 数也到不了）；
  ② `tools` 路线、带 `conversation_id`，且同一会话上一次响应结束时的上下文规模（usage 输入侧之和 + 输出）≥ `COUNT_TOKENS_ABOVE_CONTEXT_TOKENS`（默认 60,000）。这一条盖住思考签名这类字节数估不准的部分。服务器在内存里记会话规模（默认保留 30 分钟），重启后忘掉。
  量到的数（**套用了历史里已有的压缩块之后的输入 token 数**）超过 `MAX_PROMPT_TOKENS`（默认 **95,000**：计数是估算值，留 5,000 余量，保证实际计费不过 100,000）就不转发，回 422 `context_too_large`，`error.prompt_tokens` 是量到的数、`error.limit` 是上限。计数接口本身出错或超时同样不转发（回对应的上游错误）。量过的请求响应头带 `X-Relay-Prompt-Tokens`。
  计数接口**不触发新的压缩**（Anthropic 的 compaction 文档原话 "does not trigger new compactions"；对方 2026-11-13 实测 96,845 token、没有压缩块的对话量出来就是 96,845）：
  所以压缩线必须低到「压缩线下面最高的一轮加满一步（单步 ≤ 20,000）也到不了硬闸」，否则那一步量到的是压缩前的数 ⇒ 不压缩就 422，App 新开一段、丢上下文（不花钱）。
  默认压缩线因此是 **74,000**（RULINGS H3-83，原来 80,000；= 95,000 − 20,000 − 1,000 余量），这个窗口没有了；部署的人把 `COMPACT_TRIGGER_TOKENS` 调回 75,000 以上，窗口就回来（第四轮 W6，审查清单 E3 第四项）。
  **代价**：每次计数是服务器到 Anthropic 计数接口多一次往返——不计费，但这一轮的时延多一段（多少没量过），计数出错或超时这一轮就不转发（回对应的上游错误）。压缩之后请求体不缩（整段原样发），所以越过字节阈值的长会话之后每轮都会先数；App 看到的只是这些轮次稍慢。
- **千问路的硬闸**（票上是 `up:"qwen"`）：千问**没有 token 计数接口**，所以不数 token（不设 `X-Relay-Prompt-Tokens`），改成两条，任一成立就不转发、回 422 `context_too_large`（只为封成本，千问上下文 100 万）：
  ① 请求体 ≥ `QWEN_MAX_PROMPT_BYTES`（默认 285,000 = 3 × 95,000：中文一个字 3 字节，按字节卡 95,000 会把对话砍到三分之一长），`error.prompt_bytes`、`error.limit_bytes`；
  ② `tools` 路线、带 `conversation_id`，同一会话上一轮的真实规模（输入三项 + 输出）≥ `QWEN_MAX_PROMPT_TOKENS`（默认 95,000），`error.prompt_tokens`、`error.limit`。
  代价：服务器重启后第一轮只靠字节卡；成本上界 ≈ 285,000 × 0.8 元 ÷ 百万 ≈ 0.23 元一次。`hard_gate_miss` 告警对千问路比的是 `QWEN_MAX_PROMPT_TOKENS`。千问没有压缩：长对话比外区早一点「新开一段」。
- **千问路的记账**：同一个 `priceOf` / `RequestMeter`，换一张价目——官方人民币价（`QWEN_PRICE_*_PER_MTOK_CNY`，默认输入 0.8、输出 2.7、缓存命中 0.1、缓存创建 1.25）÷ `CNY_PER_USD` 换成美元；地点倍数 1、没有长上下文档。记进同一份美元账：设备日 token、订阅每天 / 每期花费、全局日预算与 Anthropic 路**合计**。
  没拿到最终用量的补记同样三档；输出上界 = 路线 `max_tokens` ＋ 思考的那一份（这条路线思考关 ⇒ 0；开且设了 `QWEN_TOOLS_THINKING_BUDGET` ⇒ 预算；开且没设 ⇒ 262,144，最大思维链）；连 `message_start` 都没收到而要记时，输入 = min(`QWEN_MAX_PROMPT_BYTES`, max(请求体字节数, 会话记忆))。
  **内容审查拦截**：没收到 `message_start` 就被拦 ⇒ 不记（上游没干活）；收到 `message_start` 之后才被拦 ⇒ 按中止补记那一档记（上游已经干了活，日志带 `est`）。
- **内地这一路的花费上限单独配**（所有者定内地订阅 3.99 元 / 月，现行 $3 / 期、$1 / 天对它太高，**具体数待所有者定**）：`CN_SUBSCRIPTION_DAILY_BUDGET_CNY` / `CN_SUBSCRIPTION_PERIOD_BUDGET_CNY`（人民币元）。
  只对票上是千问的请求生效；不填 = 与 `SUBSCRIPTION_DAILY_BUDGET_USD` / `SUBSCRIPTION_PERIOD_BUDGET_USD` 相同；填了就必须有 `CNY_PER_USD`，比较时换成微美元 `round(元 ÷ CNY_PER_USD × 1e6)`。
  到顶的码、`error.resets_at`、`Retry-After` 与上面完全相同（`subscription_period_quota_exceeded` / `subscription_quota_exceeded`）。设备日额度、订阅的日次数 / 日 token、全局日预算**不分上游、合计**；开发旁路没有订阅，不受这两道影响。
- **设备日 token 数**按上游 `usage` 记：`input + cache_creation + cache_read + output`，再加上压缩那一步（`usage.iterations` 里 `type: "compaction"` 的条目）的同样四项。上游一发出 `message_start` 就先记输入侧。
  **没拿到最终用量（上游的 `message_delta`）就结束的请求**按下面三档补记（第四轮 W6，审查清单 E1；对方用真上游复查之后收紧过一次）：
  - **收到过 `message_start`**（之后客户端断开、`UPSTREAM_TIMEOUT_MS` 到点、流中途出错）：输入照 `message_start`；
    **输出 = min(这条路线的 `max_tokens`, max(已知的 `output_tokens`, ⌈收到 `message_start` 之后经过的秒数 × `MAX_OUTPUT_TOKENS_PER_SECOND`⌉))**，
    后者默认 400——对方 2026-11-13 实测 3,054 次不少于 400 token 的生成，最快每秒 348，按 400 估不会少记。例：收到第一个事件 0.2 秒后断开记 80。
    （更早按「已收到的内容」估，思考文本默认不返回，「想」的那一段估出来是 0——对方实测「发出去 0.9 秒就断开」的请求，日志里没有任何用量和花费；
    第一版改成一律按 `max_tokens`，对方量出来一次断开要记正常请求的 28 倍。）
  - **连 `message_start` 都没收到**：按谁结束的分。**客户端断开的不记**（对方用提示词缓存当旁证：发出 0.15 / 0.4 秒后断开的请求，上游没处理完输入）；
    **本服务的总时限到点**（上游一直没有任何事件）、SDK 自己超时这类上游可能已经在算的，按估算记：输入量过 token（硬闸那一步）就用量的数，
    没量就按请求体字节数（`tools` 路线不小于上一轮记下的会话规模），不超过 `MAX_PROMPT_TOKENS`；输出按 `max_tokens`。
  - **上游其实没被调到的不记**：上游明确回了错（HTTP 错误码，或者 200 之后第一个事件就是 `error`）、根本没连上、被本服务自己挡在转发之前（票、签名、格式、限速、额度、预算、硬闸 422、计数出错，或者客户端在计数的路上就断了）。
  这几种记法对设备日 token、订阅的每天 / 每期花费、全局日预算是同一批增量；日志里带 `"est": true`。**估算的那一笔不写进会话规模的记忆**（下面硬闸的条件 ②）：
  写进去的话下一次断开的输入估算一次比一次大，过了 60,000 这段对话之后每句都要先数一次 token（对方复查时撞到的）。压缩那一步的用量只在最终 usage 里出现，中止时补不进来（已知的漏）。
- 「每台设备」的配额实际按 App Attest 的 key 计（一台手机可以生成很多把 key）；服务器另有「全服务每天的新登记数」一道闸（§4 的 `registration_limited`）。
- **全局日预算**按 usage × 配置单价估算美元（提示超过 100,000 的那一次按长上下文价）。这是转发服务自己的刹车，不是账单。
- **没有任何按来源的限制**（RULINGS F10-70，第三轮 RS3 去掉的）：服务器不读访客的 IP（不看 `X-Forwarded-For`，也不取连接的来源地址）。
  未鉴权的几个端点（领挑战、登记、换票）与苹果通知端点（§12）靠的是：挑战无状态、请求体上限（登记 / 换票 256 KiB，§1）、登记要过苹果的设备证明、换票要设备签名 + 订阅凭据、通知要苹果的签名、全服务每天的新登记数，
  以及**换票的两道限速**（§5 第 1、2 步：每把钥匙每分钟、每笔订阅每分钟，总控定的）——堵的是「无限次换票 → 无限次问苹果」。那两道的键是验过签名的钥匙、验过苹果签名的订阅，
  只有拿着那把钥匙 / 那份凭据的人才数得到它头上，所以**不是**不看来源的总闸（那种谁都能替别人刷满，不做）。
  **这些端点都没有按来源的限速，洪水式的请求要靠前面的代理 / 网络层挡。**
  全服务每天的新登记数不看来源：有人拿真 iPhone 写脚本可以把它刷满，那一天新装的人连不上（已经登记过的不受影响；钱那一侧不受影响——没订阅换不到票，花费封顶照旧）。

## 9. 错误码全表

| HTTP | code | 含义 | App 怎么办 | 可重试 |
|---|---|---|---|---|
| 400 | `invalid_json` | 请求体不是合法 JSON | 客户端 bug | 否 |
| 400 | `invalid_request` | 结构不对（缺 messages、route 写错、base64 坏等） | 客户端 bug | 否 |
| 400 | `field_not_allowed` | 有不允许的字段；`error.fields` 列出 | 客户端 bug | 否 |
| 400 | `tool_not_allowed` | 用了服务端工具；`error.index` | 客户端 bug | 否 |
| 400 | `block_not_allowed` | 内容块类型不允许（图片、文档、服务端工具块，或 `extract` 带了思考 / 压缩历史）；`error.path`、`error.block_type` | 客户端 bug | 否 |
| 400 | `challenge_invalid` | 挑战不存在 / 用过 / 过期 | 重领挑战 | 是（重领后） |
| 400 | `upstream_invalid_request` | Anthropic 拒绝了请求（多半是会话历史或工具定义有问题）；`error.message` 是上游原话 | 新开一段对话；开发时看 message | 否 |
| 401 | `unauthorized` | 没带 `Authorization: Bearer` | 先换票 | 是（换票后） |
| 401 | `token_invalid` | 票伪造 / 损坏 / 服务器换了密钥 / **这笔订阅被收紧后作废了**（§6、§12） | 换票后重发一次 | 是（一次） |
| 401 | `token_expired` | 令牌过期 | 换令牌后重发一次 | 是（一次） |
| 403 | `device_unknown` | 设备没登记 | 重新登记（§4） | 是（登记后） |
| 403 | `device_revoked` | 设备被运维停用 | 不再重试 | 否 |
| 403 | `attestation_invalid` | 设备证明没过 | 新建 key 再试一次 | 一次 |
| 403 | `assertion_invalid` | 设备签名没过（换票时） | 重签一次，再不行重新登记 | 一次 |
| 401 | `request_signature_invalid` | 逐请求签名没过（缺头 / 签名不对 / 计数器没变大 / 时间戳过期，§8.0） | 重新握手、重新签名、重发一次 | 是（一次） |
| 403 | `subscription_invalid` | 订阅凭据验不过，或苹果那边查不到（「可以再试」的两种 404 除外）/ 对不上；家人共享来的；苹果回的交易没有 `purchaseDate` | 不重试；刷新本机的订阅状态。仍认为订着 ⇒「订阅没通过验证，这一句没发出去。」（RULINGS F9-50）；也没订着了 ⇒「订阅停了」那一套 | 否 |
| 403 | `subscription_expired` | 苹果说这笔订阅现在不在有效期 | 同上 | 否 |
| 403 | `subscription_revoked` | 苹果说已撤销（退款 / 家人共享收回） | 同上 | 否 |
| 403 | `subscription_sandbox_rejected` | 沙盒订阅，服务器没开沙盒开关（§7.1） | 同上（同一句，测试版不另说） | 否 |
| 503 | `subscription_check_unavailable` | 服务器这会儿向苹果问不出订阅状态（含苹果说「可以再试」、服务器重试完仍是这样） | 按 `Retry-After` 等；提示「现在连不上」 | 是 |
| 429 | `subscription_device_limit` | 这笔订阅最近一天里用过的设备到顶（默认 3，按一天算，§5 第 4 步）；`error.limit`、`Retry-After`（最长一天） | 不重试；「这个订阅今天已经在 3 台设备上用过了，明天再来。」（RULINGS F9-51；「3」取 `error.limit`） | 名额让出后 |
| 429 | `subscription_quota_exceeded` | 这笔订阅今天的花费（默认 $1）/ 次数 / token 用完；`Retry-After` = 到 UTC 零点 | 提示明天再来（与 `quota_requests_exceeded` 同一句） | 次日 |
| 429 | `subscription_period_quota_exceeded` | 这笔订阅这一期（跟续费日走）的花费用完（默认 $3，§8.5）；有下一次续费日才带 `error.resets_at`（ISO 8601）与 `Retry-After` | 不重试；「这个月联网的次数用完了，X 月 X 日恢复。」（RULINGS F9-53；日子取 `resets_at`；没有 `resets_at` 只说前半句） | 下一期 |
| 400 / 403 | `notification_invalid` | 只出现在苹果通知端点（§12）：通知验不过 | —（不是 App 调的） | — |
| 404 | `not_found` | 没有这个端点 | — | 否 |
| 409 | `device_already_registered` | key 已登记 | 直接换令牌 | — |
| 413 | `payload_too_large` | 请求体超过上限（掌柜端点默认 4 MiB；登记 / 换票、苹果通知 256 KiB，§1）；`error.limit_bytes` | **新开一段对话**再发（与 `context_too_large` 同一个落点；登记 / 换票上出现只可能是客户端 bug） | 是（新对话） |
| 415 | `unsupported_media_type` | 不是 `application/json` | 客户端 bug | 否 |
| 422 | `context_too_large` | 输入超过 `MAX_PROMPT_TOKENS`（默认 95,000）token；`error.prompt_tokens`、`error.limit`。**千问路**（§8.5）不数 token：请求体字节超过 `QWEN_MAX_PROMPT_BYTES` 时错误体是 `error.prompt_bytes`、`error.limit_bytes`；同会话上一轮的规模超过 `QWEN_MAX_PROMPT_TOKENS` 时同样是 `error.prompt_tokens`、`error.limit` | **新开一段对话**再发 | 是（新对话） |
| 429 | `rate_limited` | 每分钟的次数超了：掌柜端点按这台设备（`DEVICE_REQUESTS_PER_MINUTE`）；换票按这把钥匙 / 这笔订阅（§5 第 1、2 步）。都不看 IP | 按 `Retry-After` 等 | 是 |
| 429 | `too_many_concurrent` | 同一设备同时进行的请求太多（默认 2） | 等前一个结束 | 是 |
| 429 | `quota_requests_exceeded` | 今天的请求次数用完；`Retry-After` = 到 UTC 零点的秒数 | 提示明天再来 | 次日 |
| 429 | `quota_tokens_exceeded` | 今天的 token 额度用完；同上 | 同上 | 次日 |
| 429 | `registration_limited` | 全服务当天的新登记太多；`Retry-After` 到 UTC 零点 | 提示「现在连不上」 | 次日 |
| 503 | `budget_exhausted` | 服务今天的总预算用完；同上 | 提示「现在连不上」 | 次日 |
| 503 | `upstream_rate_limited` | Anthropic 限流（**被限流**） | 按 `Retry-After` 等 | 是 |
| 503 | `upstream_busy` | Anthropic 过载 529（**忙**） | 按 `Retry-After` 等 | 是 |
| 502 | `upstream_unavailable` | Anthropic 5xx | 稍后再试 | 是 |
| 502 | `upstream_unreachable` | 连不上 Anthropic（**连不上**） | 稍后再试 | 是 |
| 504 | `upstream_timeout` | Anthropic 超时 | 稍后再试 | 是 |
| 502 | `upstream_bad_output` | 上游输出解析不了（如工具参数 JSON 坏了） | 重发一次 | 是（一次） |
| 200（不是错误） | `upstream_content_blocked` | **只进服务器日志**（千问路，§8.3 第 3 条）：千问的内容审查拦下了这一句。App 收到的是 **200** + `stop_reason: "refusal"` 的合成 message，不是错误体 | 按拒答处理（现成的 `refusal` 落点） | — |
| 502 / 503 | `relay_misconfigured` | 服务器的 key / 计费 / 模型名 / 根证书有问题 | 提示「现在连不上」 | 否 |
| 500 | `internal_error` | 服务器内部错误 | 稍后再试 | 是 |

千问路的上游错误（票上是 `up:"qwen"`，`mapQwenError`；错误码取自错误体的 `error.error.type` / `error.error.code` / `error.code` / `error.type`，两种错误体形状都认）落到同一批码：
403 欠费（`Arrearage` / `AllocationQuota.FreeTierOnly`，另记一条告警）、401、404 ⇒ `relay_misconfigured`；429 与各种 `Throttling*`（`Throttling.ServiceOverloaded` 除外）⇒ `upstream_rate_limited`（没有 `Retry-After` 用 30）；
503、`Throttling.ServiceOverloaded` ⇒ `upstream_busy`（没有 `Retry-After` 用 15）；500（含 `RequestTimeOut`）与其余 5xx ⇒ `upstream_unavailable`；其余 400 ⇒ `upstream_invalid_request`；连不上 / 超时 / 中止与 Anthropic 路共用同一批码。
进日志的 `upstream_type` 只收 `[A-Za-z0-9._-]{1,64}`，别的写 `other`。**内容审查拦截不在其中**——它回 200（§8.3）。

对用户的说法：凡是「连不上 / 忙 / 被限流 / 超时 / 预算用完 / 配置错」都落到稿图 88 那句「现在连不上，这句我答不了……」+「再试一次」；不自动退回端侧（RULINGS A4）。
订阅类的码（RULINGS F9-50 / 51 / 53，第三轮 RS2）：`subscription_quota_exceeded` =「今天的次数用完了」（现成的那句）；`subscription_check_unavailable` =「现在连不上」+「再试一次」；
订阅没过的四个码、`subscription_device_limit`、`subscription_period_quota_exceeded` 各有一句用户定的话（上表），**都不给「再试一次」**。
没有本服务错误码的回包（例如 Cloudflare 自己回的错误页）：App 只能按状态码落（`RelayTransport.swift` 现行的写法，2026-11-17 读的）——401 / 403 ⇒ 设备验证没过那一档（握手失败后 300 秒内不再握手）；
413 / 422 ⇒ 对话太长；429 ⇒ 忙；504 ⇒ 连不上；其余（含 524 / 52x）⇒ 服务器错，落「现在连不上」。所以部署时 Cloudflare 上不能开会质询 App 的功能（README 第 2B 节第 3 步）。

## 10. 响应头一览

| 头 | 何时有 | 含义 |
|---|---|---|
| `X-Request-Id` | 总是 | 本次请求号，报问题时给这个 |
| `Retry-After` | 可重试的错误 | 秒数 |
| `X-Relay-Stripped` | 客户端带了被钉死的字段 | 被剥掉的字段名，逗号分隔 |
| `X-Relay-Prompt-Tokens` | 触发了硬闸计数 | 量到的输入 token 数 |

请求头（App 发的）：`Authorization: Bearer <票>`、`X-ST-Assertion`、`X-ST-Timestamp`（§8.0）、`Content-Type: application/json`。

## 11. 服务器记录什么

只记：请求号、设备号的哈希（不可逆）、订阅（原始交易号）的哈希、路线、是否流式、token 数、估算花费、耗时、状态码、错误码与上游错误类型、上游回包报的模型运行地点（`geo`，2026-11-17 起；千问路写常量 `cn-beijing`）、
这次请求走哪家上游（`upstream`：`anthropic` / `qwen`，换票端点与掌柜端点都写；**只在千问总开关开着时写**，关着时日志与没有这一路时逐行相同）；
**绝不记订阅店面的值**（那是用户账户所在的国家）：`storefront_missing` / `storefront_mismatch` 两条告警只带请求号、订阅 hash 与固定文字；
订阅被拒 / 签名被拒 / 通知被拒的原因（本服务自己写的固定文字）。**不记**任何请求 / 响应正文、上游错误原文、访客的 IP（服务器根本不读它，§8.5 末尾）、key id 原值、票、订阅凭据（JWS）、原始交易号原值。
前面的 Caddy 不开访问日志；它的默认日志里会带访客 IP 的三类条目——处理出错的 `http.log.error`（带整个请求，含请求头）、Go 标准库 HTTP 服务的 `http.stdlib`
（panic 那一种带来源地址）、反向代理自己的 `http.handlers.reverse_proxy`（有的条目带请求）——在 `Caddyfile` 的全局选项里排除了（第四轮 W6，审查清单 E2；依据是 Caddy 的源码，没在 Caddy 上起过验证）。
没有任何遥测外发；服务器往外只连两处：Anthropic 的 API、苹果的 App Store Server API（开了千问总开关时多一处：阿里云百炼，`QWEN_BASE_URL`）。详见 `README.zh-CN.md`「它记录什么」。
**保留期**（所有者 2026-11-16 定，服务每 60 秒清一次）：设备那一行 90 天没来就删（`DEVICE_RETENTION_DAYS`；「来过」= 登记或设备签名验过）；订阅那一行到期或退款之后 90 天删（`SUBSCRIPTION_RETENTION_DAYS`）。
删了之后 App 不用做任何新的事：设备再来换票是 403 `device_unknown`（照 §5 那张表新建 key 重新登记），订阅再来服务器照常去问苹果。
**部署**（2026-11-17 起默认）：App 的请求经 Cloudflare 隧道进来（README 第 2B 节）；Cloudflare 那一层解得开请求、看得到访客的 IP，并把 IP 放进 `CF-Connecting-IP` / `X-Forwarded-For` 两个头转过来——本服务不读、不记它们。
Cloudflare 自己回的错误（例如被它质询拦下的 403、等源站超过 125 秒的 524）没有本服务的错误码，App 只能按状态码落（§9 末尾）。

## 12. 苹果的服务器通知：`POST /v1/appstore/notifications`（不是 App 调的）

苹果把 App Store Server Notifications V2 投到这个地址（在 App Store Connect 里填，见 README）。请求体 `{"signedPayload": "<JWS>"}`，≤ 256 KiB。

- **没有别的鉴权，只信签名**：`signedPayload` 照 §5 第 2 步的办法验证书链与签名；`data.bundleId` 必须是本 App；`data.environment` 是 `Production`
  （`Sandbox` 只在开了沙盒开关时收）；里面的 `signedTransactionInfo` 同样验过，从它取原始交易号；不是掌柜联网那个商品的通知只确认收到。
- **通知只收紧，不放行**：

| 通知 | 服务器做什么 |
|---|---|
| `REFUND`、`REVOKE` | 状态记成已撤销；**这笔订阅的代数加一 —— 名下所有设备的票当场作废**；在用设备的名额清掉 |
| `EXPIRED`、`GRACE_PERIOD_EXPIRED` | 状态记成到期；票同样当场全部作废 |
| `DID_FAIL_TO_RENEW`（没有 `GRACE_PERIOD` 子类型） | 状态记成扣款重试；票同样当场全部作废 |
| `DID_FAIL_TO_RENEW` / `GRACE_PERIOD` | 只记状态（宽限期里还能用；票本来就不会活过原到期日，下次握手由苹果说了算） |
| `DID_CHANGE_RENEWAL_STATUS`（关 / 开自动续） | 只记一笔（关了自动续，到期前照样能用；票不会活过到期日） |
| 续订成功、重新订上、退款被撤回等「好消息」，以及不认识的类型 | 只确认收到。**不会让作废的票活过来，也不会把状态改成订着**——要用就得重新握手，那时服务器自己去问苹果 |

- 幂等：按 `notificationUUID` 去重（记录留 30 天），重复投递回 `200 {"ok": true, "duplicate": true}`，不重复生效。首次处理回 `200 {"ok": true}`。
- 验不过回 400 `notification_invalid`；别的 App 的回 403 `notification_invalid`；沙盒通知而开关关着回 403 `subscription_sandbox_rejected`；服务器没配苹果根证书回 503 `relay_misconfigured`。
  （非 2xx 苹果会过一阵重投。）不按来源限速（服务器不读访客的 IP，§8.5 末尾）：伪造的通知过不了签名，条条回 400，但每一条都要验一遍签名。
- 因为通知只会收紧，重放一条旧的退款通知最多让那位用户多握一次手（握手时苹果说订着，照样拿到新票）。

## 13. 变更记录

- v1 修订（2026-11-24，内地店面 + 通义千问：`QWEN_ENABLED`，默认关）。不升版本号。**Anthropic 那一路的请求、响应、错误一个字节没变**（总开关开着、订阅店面不在 `CN_STOREFRONTS` 里的用户同样；对拍守门：`test/cn/qwen-parity.test.ts`）。变的是：
  - **换票成功的回包多一格 `upstream_region`**（`"us"` / `"cn"`，总是带，总开关关着也带 `"us"`；旧 App 忽略它）（§5）。
  - **千问路**（订阅店面在 `CN_STOREFRONTS` 里的用户，总开关开着才有）另有这些不同：钉死字段（§8.2a）；先收整条再回、剥掉思考块、`stream:true` 回合成的 SSE、内容审查拦截回 200 的合成拒答（§8.3）；
    不数 token 的硬闸（**422 `context_too_large` 的错误体多 `prompt_bytes` / `limit_bytes` 两格**）、记账与单独配的内地花费上限（§8.5）；上游错误映射（§9）；日志多 `upstream`、`geo` 写常量（§11）。
  - **§9 的错误码表多一行 `upstream_content_blocked`**：只进服务器日志，App 收到的是 200 的合成拒答，不是错误体。
  - 会话票：仍是 `st2` / `v:2`，只在千问时多一格 `up:"qwen"`（带了别的值一律无效）；千问票而服务器没开千问 ⇒ 401 `token_invalid`，App 重握手拿到 `upstream_region:"us"`（§6）。
  - 换票读店面（§5 第 3 步）；开发旁路多 `DEV_BYPASS_UPSTREAM`（§7）；新配置：`QWEN_*`、`CN_STOREFRONTS`、`CNY_PER_USD`、`CN_SUBSCRIPTION_*_BUDGET_CNY`、`DEV_BYPASS_UPSTREAM`（`.env.example`）；开着千问时环境里有 `ANTHROPIC_CUSTOM_HEADERS` ⇒ 拒绝启动。
  **总开关关着（默认）时**：千问的代码一行不进、不建千问客户端；会话票与以前逐字节相同（不带 `up`，旧票照常可用）；请求日志与以前逐行相同（`upstream` 一格只在总开关开着时写）；线上只多换票回包的 `upstream_region` 一格。
  接口事实的出处与「没查到」清单在 `DESIGN.md`（cn-qwen-20261124）A 段；没查到的几处靠接口探针（`src/probe-qwen.ts`，真跑要所有者点头）在真接口上核。
- v1 修订（2026-11-17，R8b：模型运行地点固定在美国，`docs/v7/ai/R8B-INFERENCE-US-NOTES.md`）。**线上格式一个字节没变**（App 发的请求、收到的响应、错误码表都没变），不升版本号，App 不用改。服务器转给上游的消息请求多了顶层 `inference_geo: "us"`（§8.2）；`us` 时花费估算 ×1.1，所以「今天 / 这一期的额度用完了」会比原来早一成来（三道上限的数没变）。
- v1 修订（2026-11-17，上架前那一批：`docs/v7/ai/SHIP-RELAY-NOTES.md`）。**线上格式一个字节没变**（请求体、响应体、错误码表都没变），不升版本号，App 不用改。变的是：
  - 苹果说「暂时查不到、可以再试」的两种 404：服务器在 `APPSTORE_TIMEOUT_MS` 里自己重试，重试完仍是这样回 503 `subscription_check_unavailable`（原来一律 403 `subscription_invalid`，App 会说「订阅没通过验证」、不给再试）。§5、§9。
  - App Store Server API 的主机名换成苹果 2026-05-05 起推荐的那一对；`APPSTORE_API_LEGACY_HOSTS` 可以改回旧的。§5。
  - 服务器上的设备与订阅记录有了保留期（各 90 天，可配）。§11。
  - 默认部署改走 Cloudflare 隧道（README 第 2B 节）；Cloudflare 等源站最多 125 秒，所以 `UPSTREAM_TIMEOUT_MS` 别调过约 120 秒（§1）。
- v1 修订（2026-11-13 夜，第四轮 W6 · 用户裁定 RULINGS H3-82 / 83、H4-94）。**线上格式一个字节没变**，不升版本号；三个默认值变了：
  - `UPSTREAM_TIMEOUT_MS` 180 秒 → **90 秒**、`UPSTREAM_MAX_RETRIES` 2 → **1**；App 的请求超时跟着 190 秒 → **100 秒**（§1）。
    新旧混用：旧 App（190 秒）对新服务器照常；新 App（100 秒）对没改的旧服务器（180 秒），100–180 秒之间才回来的请求 App 先断开（照 §8.5 记账）——对方实测的耗时都在 67 秒以内，碰到的机会很小。所以先改服务器、后发 App。
  - `COMPACT_TRIGGER_TOKENS` 80,000 → **74,000**（§8.2、§8.5）：一步从压缩线下面跳过硬闸、不压缩就 422 的那个窗口在默认配置下没有了。
  - `EXTRACT_EFFORT` `high` → **`low`**（§8.2；H4-94）：抽取那一跳快一倍多、便宜一半；工具路线照旧 `high`。App 不带这个字段，换回去只改服务器的 `.env`。
- v1 修订（2026-11-13 晚，第四轮 W6 · 对方用真上游复查之后，`docs/v7/ai/win/win-w6-review-20261113.zh-CN.md`）。**线上格式一个字节没变**，不升版本号。记账再收紧三处（§8.5）：
  - 收到过 `message_start`、没拿到最终用量：输出从「一律 `max_tokens`」改成 min(`max_tokens`, max(已知的 `output_tokens`, ⌈经过的秒数 × `MAX_OUTPUT_TOKENS_PER_SECOND`⌉))，新配置项默认 400；
  - 连 `message_start` 都没收到：客户端断开的改成不记；本服务的总时限到点那种照旧按估算记；
  - 估算的那一笔不再写进会话规模的记忆（原来连续断开会让输入估算一次比一次大、这段对话之后每句都先数一次 token）。
- v1 修订（2026-11-13，第四轮 W6：照 Windows 评测会话的审查清单 B4、E1、E2、E3 改）。**线上格式一个字节没变**（请求体、响应体、错误码表都没变），不升版本号；
  新旧 App 与新旧服务器怎么混着用都照常通。变的是：
  - **记账**（E1，§8.5）：没拿到最终用量就结束的请求，输出按这条路线的 `max_tokens` 记；连 `message_start` 都没收到、但已经发给上游的，输入按估算记。
    上游没被调到的照旧不记。所以中途断开、超时的请求现在会让「今天 / 这一期的额度用完了」来得比以前早一点（以前它们几乎不记）。
  - **内容块类型白名单**（E3）：`{"type": "constructor"}`、`"toString"`、`"__proto__"` 这类 JavaScript 原型链上的名字，以前在 user 消息里回 500 `internal_error`、
    在 assistant 消息里会被转发给上游；现在一律 400 `block_not_allowed`（现成的码）。App 从来不发这种块。
  - `EXTRACT_PROMPT_CACHE` 默认改成 `false`（E3，§8.2）：extract 路线不再加顶层自动缓存（对方实测每句多写约 110 token 读不到的缓存）。
  - 流式路径上补记那一笔写库失败时，并发名额、计时器、日志照样收（E3；原来这台设备的并发名额会一直占着，直到重启）。App 现在不用流式。
  - `Caddyfile` 的全局选项排除了 Caddy 默认日志里带访客 IP 的三类条目（E2，§11）。
  - 给 App 的建议（B4，§5 表里 `subscription_*` 那几行、§6）：订阅被拒之后再取一次凭据、变了就重握一次（只一次）；提前换票的量不超过票寿命的四分之一。
    这两条是 App 自己的做法，服务器不管；旧 App 不这么做也照常能用，只是续订之后头一句会落「订阅没通过验证」、一期最后一分钟里每句都换票。
- v1 修订（2026-11-12，第三轮 RS3：RULINGS F10-70「ip验证不要了」，加上总控随后定的两件）。**线上格式一个字节没变**（请求体、响应体、错误码表都没变），App 不用改，不升版本号；
  变的只是什么时候会出现：领挑战 / 登记与苹果通知端点不会再回 `rate_limited`；换票的 `rate_limited` 从按 IP 改成按钥匙 / 按订阅；
  `registration_limited` 不会再因为「同一网络」出现；登记 / 换票的请求体超过 256 KiB 就回 413。
  - 去掉三道按访客 IP 的限：未鉴权端点（领挑战 / 登记 / 换票）每个 IP 每分钟的次数、每个 IP 每天的新登记数、苹果通知端点每个 IP 每分钟的条数（§3、§4、§12）。
    服务器不再读访客的 IP（不看 `X-Forwarded-For`，也不取连接的来源地址）；也没有拿「全服务每分钟多少次」之类不看来源的总闸顶替（§8.5 末尾）。
  - 换票加两道不看 IP 的限速（总控定的）：每把钥匙每分钟（`SESSION_EXCHANGES_PER_MINUTE_PER_DEVICE`，默认 6，设备签名验过之后才数）、
    每笔订阅每分钟（`SESSION_EXCHANGES_PER_MINUTE_PER_SUBSCRIPTION`，默认 12，手机带来的凭据本机验过之后才数）；超了 429 `rate_limited`，不问苹果（§5 第 1、2 步）。
  - 登记 / 换票的请求体上限从 4 MiB 收到 256 KiB（常量，不是配置项；合格的请求按字段上限算最大约 88 KB / 60 KB，§1）。掌柜端点的 4 MiB、苹果通知的 256 KiB 不变。
  - 配置少四个：`UNAUTH_REQUESTS_PER_MINUTE_PER_IP`、`REGISTRATIONS_PER_IP_PER_DAY`、`NOTIFICATIONS_PER_MINUTE_PER_IP`、`TRUST_PROXY`（旧 `.env` 里留着也照常启动：服务不看不认识的变量）；多两个：上面换票那两个。
  - 错误码一个没删：`rate_limited` 现在是掌柜端点「这台设备每分钟」与换票那两道在用，`registration_limited` 只剩「全服务每天」那一道在用（§9）。
- v1 修订（2026-11-12，第三轮 RS2：RULINGS F9-50…53、F9-58）。请求体一个字节没变；只多了一个错误码、错误体里一格、三个配置。不升版本号。
  - 「同时在用的设备」改成**按一天算**：每换一次票，名额占到「此刻 + `SUBSCRIPTION_DEVICE_WINDOW_SECONDS`（默认 86,400）」，续期只往后延；
    不再是「手里有没过期的票」。`subscription_device_limit` 的 `Retry-After` 因此最长一天（§5 第 4 步、§8.5）。
  - **每笔订阅按花费封顶**：每天 `SUBSCRIPTION_DAILY_BUDGET_USD`（默认 $1，到顶回现成的 `subscription_quota_exceeded`）、每一期 `SUBSCRIPTION_PERIOD_BUDGET_USD`（默认 $3，
    到顶回**新码 `subscription_period_quota_exceeded`**，有下一次续费日时带 `error.resets_at` 与 `Retry-After`）。一期 = 苹果回的最新交易的 `purchaseDate` → `expiresDate`；先判期限、再判日限（§8.5）。
  - 建会话：家人共享来的订阅（`inAppOwnershipType` = `FAMILY_SHARED`，手机带来的、苹果回的都看）回 403 `subscription_invalid`；苹果回的交易没有 `purchaseDate` 同样拒（§5）。
  - 服务器没记着「这一期」的订阅，它的票回 401 `token_invalid`（§6）。
  - App 端：订阅没过的四个码（本机刷新后仍认为订着）、`subscription_device_limit`、`subscription_period_quota_exceeded` 各落一句用户定的话（§9）。
- v1 修订（2026-11-12，第三轮 RS1：五层验订阅，RULINGS F8-46 / F8-47）。**对线上格式不兼容**；App 没上架过、服务器没部署过，不升版本号。
  - `POST /v1/session`：请求多 `subscription.transaction`（苹果签名的交易 JWS，必带），`client_data` 多 `transaction_sha256`；服务器验凭据并**自己去问苹果**；
    响应多 `server_time`，`expires_in` 不再恒等于配置值（票不会活过订阅）。
  - 会话票改成 `st2`：绑设备钥匙 + 订阅的原始交易号与代数；`st1` 不认；`SESSION_TTL_SECONDS` 上限从 24 小时收到 1 小时。
  - `POST /v1/keeper/messages`：**每个请求**都要 `X-ST-Assertion` / `X-ST-Timestamp`（§8.0）；先验签名再解析请求体；多一道「每笔订阅每天」的限量。
  - 新端点 `POST /v1/appstore/notifications`（§12）。
  - 新错误码：`request_signature_invalid`、`subscription_invalid`、`subscription_expired`、`subscription_revoked`、`subscription_sandbox_rejected`、
    `subscription_check_unavailable`、`subscription_device_limit`、`subscription_quota_exceeded`、`notification_invalid`。
  - 沙盒开关关着时，绑在沙盒订阅上的票不认（401 `token_invalid`）：关掉开关重启后，之前发的沙盒票当场作废（总控复核后追加）。
  - 开发旁路：只在开发配置下存在（§7）；`DEV_BYPASS_ALLOW_IN_PRODUCTION` 取消；生产配置下设了 `DEV_BYPASS_TOKEN` 服务拒绝启动。
  - 新配置：`APPSTORE_*`、`SUBSCRIPTION_*`、`REQUEST_SIGNATURE_MAX_SKEW_SECONDS`、`NOTIFICATIONS_PER_MINUTE_PER_IP`（README 第 7 节）。

- v1（2026-11-11）：首版。
- v1 修订（2026-11-11，复审修复轮；尚未有客户端实现，不升版本号）：挑战改成无状态（76 字符）；IPv6 按 /64 限速；新增 `registration_limited`；
  内容块白名单与 `block_not_allowed`；消息只收 `role` / `content`；`cache_control` 只收 `{"type":"ephemeral"}`；
  新增顶层 `conversation_id` 与按会话规模触发的计数；`MAX_PROMPT_TOKENS` 默认 95,000；总时限覆盖计数在内的全程（App 超时 ≥ 190 秒）；
  中止的请求也记账；旁路的生产护栏与单独配额；§8.4 补「一段对话只属于一条路线」。
- v1 修订（2026-11-11，收尾）：撤回「压缩后从压缩块那条开始发」与对应的拒收校验——`tools` 会话一律整段原样追加着发，压缩后也不裁剪；
  请求体上限默认改为 4 MiB，越限 413 `payload_too_large` 由 App 当作新开一段。
- v1 修订（2026-11-11，复审 R3 修复）：**assistant 消息里的块不再按键拒收**——只查块类型，多出来的键（如上游块带的 `citations: null`、`caller`）
  原样转发；user / system 消息里的块照旧严查键。**Swift 客户端不用改**（App 本来就原样带回上游的 `content`），只是这条路从此不会因为上游多一个键而 400。
  另：`COUNT_TOKENS_ABOVE_BYTES` 默认 90,000；每分钟限速默认 60、每天 1,000 次 / 1,000 万 token；新增 `EXTRACT_PROMPT_CACHE`。
