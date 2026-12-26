# Smart Tally 掌柜转发服务 · 部署说明

这是 App 里的助手「掌柜」调用 Claude 时经过的转发服务（relay）。它做这几件事：

1. **只让订着的人用，而且验得很死**（五层，见下面「订阅：五层验证」一节）：用苹果的 **App Attest** 确认请求来自真的 Smart Tally（不是脚本盗刷），
   **每一个请求都要用设备钥匙签名**；App 带来的订阅凭据验过之后，服务器**自己再去苹果查一次**；退款 / 撤销的通知一到当场停；
   会话票最长 1 小时、绑在那台设备和那笔订阅上；
2. 把模型、effort、`max_tokens`、压缩参数**钉死在服务器上**，App 改不了；
3. 每台设备、每笔订阅每天限量，每笔订阅按花费封顶（每天 $1、每一期 $3），同一笔订阅一天内最多 3 台设备，每分钟限速，外加全局每天的美元预算；
4. **10 万 token 硬闸**：一次请求的输入（量出来）超过 95,000 token 就不转发（留 5,000 余量给计数误差，保证实际计费不过 10 万），让 App 新开一段对话；
5. 用你自己的 Anthropic API key 转发给 Claude（`claude-haiku-5-5`）。**key 只在这台服务器上，App 包里没有。**
   （2026-11-24 起另有一条**默认关着**的可选上游：订阅店面在内地的用户改走阿里云百炼的通义千问，见第 7 节「中国内地店面 · 通义千问」；关着时一切与以前一样。）

接口细节（给写 App 的人看）在 `PROTOCOL.md`。这页只讲怎么部署和运维。

**默认接法是 Cloudflare 隧道**（所有者 2026-11-17 定的「走隧道」）：`docker compose up -d` 起两个容器——`relay`（本服务）和 `cloudflared`（Cloudflare 的隧道程序）。
cloudflared 从这台电脑**往外**连 Cloudflare，Cloudflare 把发到你域名的请求从隧道里送进来、交给 `relay:8080`。**这台电脑不开任何入站端口，路由器什么都不用设，也不需要公网 IP、不需要自己的 HTTPS 证书**。
原来「这台电脑直接面对公网」的接法（Caddy 自动申请证书、对外开 80 / 443）留作备用，默认不起，见第 13 节。

---

## 1. 准备

- 一台能跑 Docker 的电脑（1 核 1 GB 内存足够），装好 Docker 与 Compose 插件（`docker compose version` 能出版本号）。家里的 Windows 电脑装 Docker Desktop 也行。
  它要一直开着、能上网；**不用公网 IP、不用开端口**。
- 域名放在 Cloudflare（在 Cloudflare 后台能看到这个域名、状态是 Active）。转发服务用一个子域名，例如 `api.example.com`。
- 一个 Anthropic API key：登录 <https://console.anthropic.com>（Claude Console）→ API Keys → Create Key。**建议单独建一个 workspace 专给这个服务用**，方便单独设消费上限、单独作废。

## 2. 填 `.env`

```bash
cd relay
cp .env.example .env
chmod 600 .env
```

用编辑器打开 `.env`，至少填下面这张表里的几项，**再加「订阅：五层验证」一节里的四项**（`APPSTORE_ISSUER_ID`、`APPSTORE_KEY_ID`、
`APPSTORE_PRIVATE_KEY_PATH`、`APPSTORE_ROOT_CA_SHA256`）——Docker 镜像里跑就是「生产配置」，这几项缺一样服务就不启动：

| 变量 | 填什么 |
|---|---|
| `TUNNEL_TOKEN` | Cloudflare 隧道的令牌（第 2B 节第 1 步拿到的那一长串）。**它等同一把密钥**：只填在这台电脑的 `.env` 里，不要发给任何人、不要提交进 git、不要贴进聊天 |
| `RELAY_DOMAIN` | 你的域名，例如 `api.example.com`（不带 `https://`）。隧道接法下用不到它（只有第 13 节的备用接法拿它申请证书），但照样填上 |
| `ANTHROPIC_API_KEY` | 上一步生成的 key（以 `sk-ant-` 开头）。**只填在这里**，不要发给任何人、不要提交进 git |
| `APP_ID` | 已经填好：`26NBW4S2AF.mingzhouli.paylog.personal.finance`（Team ID + bundle id）。换了签名团队才要改 |
| `SESSION_SECRET` | 运行 `openssl rand -base64 48`，把输出整串贴进来 |
| `APP_ATTEST_ROOT_CA_SHA256` | 苹果 App Attest 根证书的指纹。**接受生产环境设备时必填，没填服务拒绝启动**。怎么拿、去哪核对见第 3 节 |

其余项都有默认值，含义见第 7 节。

**自测时（用 Xcode 直接装到手机上的包）**：这种包走的是 App Attest 的 **development** 环境，而服务器默认只收 production——
不改的话，自测时每一句都是「现在连不上」（日志里是 `attestation_rejected`，detail 写「不接受 development 环境的设备」）。自测期间这样填：

```
APP_ATTEST_ENV=production,development
APP_ID=26NBW4S2AF.mingzhouli.paylog.personal.finance
APP_ATTEST_ROOT_CA_SHA256=<照第 3 节核对过的指纹>   # 含 production 就必填
```

TestFlight 与 App Store 的包不管 entitlement 里写什么，一律是 production。**上架后改回 `APP_ATTEST_ENV=production`**，再 `docker compose up -d`。
自测期间登记过的 development 设备留在库里无害（改回之后它们换令牌照样能用，因为令牌只看登记记录；要清掉可以用 `admin.js revoke`）。

**苹果根证书从哪来**（二选一）：
- 默认：构建镜像时从苹果官网 `https://www.apple.com/certificateauthority/Apple_App_Attestation_Root_CA.pem` 下载进镜像。
- 不想让构建去联网：自己把这份 `Apple_App_Attestation_Root_CA.pem` 放进 `relay/certs/`，构建时就直接用它（`docker compose build --build-arg FETCH_APPLE_ROOT=0` 可以确保不联网）。
  也可以不重建镜像，把文件挂进容器：见 `docker-compose.yml` 里 relay 的 `volumes` 注释。

## 2A. 订阅：五层验证（部署时要多做的事）

掌柜联网是订阅才有的功能。服务器不信手机说的「我订了」，照下面五层逐层验（用户定的方案，`docs/v7/ai/RULINGS.md` F8-46）：

| 层 | 大白话 | 你要配什么 |
|---|---|---|
| 1 正版 App，每个请求都签名 | 每台手机第一次用时苹果给这份 App 发一把钥匙，私钥锁在手机芯片里；之后**每个请求**都用它签名，服务器逐个验 | 已有的 `APP_ID`、`APP_ATTEST_*` |
| 2 订阅是真的，服务器自己问苹果 | 手机带来苹果签名的订阅凭据，服务器验完签名、App、商品、环境之后，**自己再去苹果查一次**这笔订阅现在的状态。查不到 / 连不上 = 拒绝 | `APPSTORE_ISSUER_ID`、`APPSTORE_KEY_ID`、`APPSTORE_PRIVATE_KEY_PATH`、`APPSTORE_ROOT_CA_SHA256` |
| 3 退款、撤销马上生效 | 苹果把退款 / 撤销 / 到期的通知发到服务器，服务器当场把这笔订阅的票全部作废 | 在 App Store Connect 里填通知地址（下面第 ③ 步） |
| 4 票绑设备、短有效期 | 前三样都过了才发票，最长 1 小时，绑在那把钥匙和那笔订阅上；别的设备拿到也用不了 | `SESSION_TTL_SECONDS`（默认 3600，最长 3600） |
| 5 限量封顶 | 每笔订阅按花费封顶：每天 $1、每一期（跟续费日走）$3；同一笔订阅一天内最多在 3 台设备上用；每天的次数与 token 另有一道外圈；全服务每天有美元上限，到顶就停 | `SUBSCRIPTION_*`、`GLOBAL_DAILY_BUDGET_USD` |

### ① App Store Server API 的密钥（让服务器能去苹果查订阅）

1. 登录 App Store Connect →「用户和访问」→「集成」→ 左边选「App 内购买项目」（In-App Purchase）→ 生成一把密钥（名字随便起，例如 `relay`）。
2. 记下三样：
   - **Issuer ID**：「集成」页上方的一串（形如 `xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx`）→ 填 `APPSTORE_ISSUER_ID`；
   - **Key ID**：密钥列表里那一行的编号（10 位）→ 填 `APPSTORE_KEY_ID`；
   - **私钥文件** `AuthKey_<Key ID>.p8`：**只能下载一次**，下载后放到服务器的 `relay/secrets/` 目录。
3. 在服务器上：

   ```bash
   cd relay
   mkdir -p secrets && chmod 700 secrets
   mv ~/AuthKey_XXXXXXXXXX.p8 secrets/
   # 容器里的进程不是 root：让它读得到这个文件。先看容器里的用户号——
   docker compose run --rm --no-deps relay id -u        # 打印一个数字，例如 1000
   sudo chown <上面那个数字> secrets secrets/AuthKey_XXXXXXXXXX.p8 && chmod 400 secrets/AuthKey_XXXXXXXXXX.p8
   ```

   然后在 `.env` 里写 `APPSTORE_PRIVATE_KEY_PATH=/run/secrets/appstore/AuthKey_XXXXXXXXXX.p8`（`docker-compose.yml` 已经把 `./secrets` 只读挂到容器的 `/run/secrets/appstore`）。
4. **这把私钥等同于你 App 的订阅数据的查询权**：只放在这台服务器上，不进 git（`.gitignore` 已排除 `secrets/` 与 `*.p8`），不贴进 `.env`，不发给任何人。
   怀疑泄露就在 App Store Connect 里吊销它、另生成一把。

### ② 苹果根证书 Apple Root CA - G3（验订阅凭据、苹果的回包、苹果的通知）

和 App Attest 的根证书同一个规矩（第 3 节）：构建镜像时从苹果官网 `https://www.apple.com/certificateauthority/AppleRootCA-G3.cer` 取，或者你自己把
`AppleRootCA-G3.cer` 放进 `relay/certs/`。构建之后算出指纹：

```bash
docker compose run --rm --no-deps relay node -e "const c=new (require('node:crypto').X509Certificate)(require('node:fs').readFileSync(process.env.APPSTORE_ROOT_CA_PATH));console.log(c.subject);console.log(c.fingerprint256)"
```

主题应含 `CN=Apple Root CA - G3`。到苹果 PKI 页面 <https://www.apple.com/certificateauthority/> 的「Apple Root CA - G3」条目核对 SHA-256 指纹，
核对无误后填进 `.env` 的 `APPSTORE_ROOT_CA_SHA256=`。没填，或者镜像里的证书对不上这个指纹，服务拒绝启动。
（这张是公开的证书，不是密钥。注意别拿成「Apple Root CA」或「- G2」：订阅凭据是 G3 这条链签的。）

### ③ 把苹果的服务器通知接过来（退款、撤销当场生效）

1. App Store Connect → 你的 App → General › App Information → App Store Server Notifications。这里**分两格**：「Production Server URL」与「Sandbox Server URL」。
2. 在 **Production Server URL** 点 Set Up URL，填 `https://<你的域名>/v1/appstore/notifications`，版本选 **Version 2**。
3. **Sandbox Server URL 那格留空**。苹果原文：不填沙盒的地址，两种环境的通知都自动发到 Production 那个地址（"If you do not provide a Sandbox URL … the App Store will automatically send notifications for both environments to the Production URL"，
   ASC 帮助「Enter server URLs for App Store Server Notifications」，另一路领班 2026-11-17 读的）。沙盒开关关着时服务器会把沙盒的通知拒掉，苹果重投几次后放弃，无害；送审那几天开关开着，它们就会被处理。
4. **怎么验收到了**：App Store Connect 里**没有**「发测试通知」的按钮——苹果的测试通知要用服务器那把 App Store Server API 的密钥去调接口（Request a Test Notification），你在后台做不了，这台服务也还没带这个命令。
   所以这样验：服务器开着沙盒开关（`APPSTORE_ALLOW_SANDBOX=true`），用一个**沙盒测试账号**在 TestFlight 包里订一次，再 `docker compose logs relay | grep appstore_notification`，应该看到一行（`detail` 以 `SUBSCRIBED` 开头）。
   看到的是 `notification_rejected` 就看它的 `detail` 写的是哪一步没过；什么都没有，先查第 2 步的地址与第 2B 节的隧道。

没接这一步的后果：退款 / 撤销不会「当场」停，要等那台设备手里的票过期（最长 1 小时）、下次握手时服务器去问苹果才停。

### ④ 沙盒开关 `APPSTORE_ALLOW_SANDBOX`（送审前必看）

**苹果审核员和 TestFlight 用的都是沙盒订阅**（不花真钱的测试订阅）。这台服务器默认**拒收**沙盒订阅（用户定的，免得有人拿免费的沙盒账号蹭额度）。所以：

- **送审前**：把 `.env` 里的 `APPSTORE_ALLOW_SANDBOX` 改成 `true`，`docker compose up -d`。不开的话，**审核员订阅之后掌柜联不上网**，多半会被拒审。
  TestFlight 上自己和朋友测试也一样要开着。
- **过审、正式上架之后**：改回 `false`，`docker compose up -d`。服务一重启，开关开着那几天发给沙盒订阅的会话票**当场作废**（不用等它们一小时内自己过期）；
  正式订阅的票不受影响。日志里那几台设备的下一个请求会记一条 `sandbox_ticket_rejected`，随后换票被拒（`subscription_sandbox_rejected`）。
- 开着的那几天：任何人用沙盒账号订阅都能用你的额度。兜底的是每笔订阅每天的限量、设备数封顶和全局日预算——这几天可以把 `GLOBAL_DAILY_BUDGET_USD` 调低一点。
- 启动时开关开着会打一行醒目的 `appstore_sandbox_allowed` 警告，提醒你它还开着。
- 用 Xcode 直接装到手机上、**没有**挂本地 StoreKit 配置文件时，订阅也走沙盒：自测时同样要开着开关（还要 `APP_ATTEST_ENV=production,development`，见第 2 节）。
  挂了本地 StoreKit 配置文件（`.storekit`）的交易不是苹果签的，开不开都不收——那种只能用模拟器 + 开发旁路（第 8 节）。

### ⑤ 限量（都有默认值，可以先不动）

| 变量 | 默认 | 意思 |
|---|---|---|
| `SUBSCRIPTION_PERIOD_BUDGET_USD` | `3` | 一笔订阅**每一期**最多花多少美元（估算）。「一期」跟这笔订阅的续费日走：从这次扣款 / 开始那一刻到下一次续费日；首月免费那一期也算一期、同样封顶。到顶回 `subscription_period_quota_exceeded`，App 说「这个月联网的次数用完了，12 月 1 日恢复。」（日子 = 下一次续费日；自动续关着或在宽限期里就不说日子） |
| `SUBSCRIPTION_DAILY_BUDGET_USD` | `1` | 一笔订阅**每天**（UTC）最多花多少美元（估算，名下几台设备合计）。到顶回 `subscription_quota_exceeded`，App 说「今天掌柜联网的次数用完了，明天再来」 |
| `SUBSCRIPTION_DAILY_REQUESTS` | `1000` | 一笔订阅每天最多多少次请求（合计）。外圈：花费那两道之外再兜一层，到顶同样回 `subscription_quota_exceeded` |
| `SUBSCRIPTION_DAILY_TOKENS` | `10000000` | 一笔订阅每天最多多少 token（合计）。同上 |
| `SUBSCRIPTION_MAX_DEVICES` | `3` | 一笔订阅**一天内**最多在几台设备上用。第 4 台被拒，App 说「这个订阅今天已经在 3 台设备上用过了，明天再来。」 |
| `SUBSCRIPTION_DEVICE_WINDOW_SECONDS` | `86400` | 上一行的「一天」有多长（秒，3600–2592000）：一台设备每换一次票，名额就占到那时 + 这么久，票过期了也照样占着 |
| `GLOBAL_DAILY_BUDGET_USD` | `5` | 全服务每天的美元上限（估算），到顶所有人停到 UTC 零点 |

**这两道花费限是什么意思**（用户定的，`docs/v7/ai/RULINGS.md` F9-53）：服务器每转发一次，就按 `usage` × 配置里的单价估一笔花费（和全局日预算同一套单价、同一批数），
记在这笔订阅名下。这一期花到 $3、或者今天花到 $1，这笔订阅就先停（几台设备合在一起算）。两道同时到顶时先说「这一期的用完了」（期限更久）。
续订之后服务器握手时会从苹果那里拿到新一期的交易，这一期的花费从零记；扣款没成（宽限期 / 重试期）没有新交易，接着记在旧的那一期上。
花费是事后记的，所以到顶前的最后那一次会多放过去（一次请求的花费，通常远小于 $1）。开发旁路不记在任何订阅名下。

**调多少怎么想**：
- **每一期 $3 ≈ 一份订阅一期的净收入**：一期净收入 ≈ £2.99 ÷ 1.2（英国价含 20% VAT）×（1 − 苹果的抽成：小企业计划 15% / 标准 30%）
  = £2.12（15%）/ £1.74（30%），再乘当时的英镑兑美元汇率。⚠️ VAT 率和两档抽成是凭记忆写的、汇率没核：部署前按 App Store Connect 里实际到账的数核一遍，
  想保证「一期不亏」就把它调到不超过算出来的美元数。首月免费那一期没有收入，同样封顶 $3（用户定的：试用期一样的限制）。
- **每天 $1**：一天最多花掉一期上限的三分之一，正常用远到不了。参考：规格作者量过约 $0.0023 / 任务（`docs/v7/ai/RULINGS.md` C 段，旧的大工具集，不是本服务实测），$1 ÷ $0.0023 ≈ 435 个任务。
  Windows 评测会话 2026-11-13 用真 API 量的（本服务这套工具）：工具路线一轮热缓存的对话（两次调用）约 $0.0007；缓存冷的时候多一次约 17,000 token 的缓存写入，约 $0.002。
  中途断开 / 超时的请求怎么记（PROTOCOL §8.5）：收到上游第一个事件之后才断的，输出按「经过的秒数 × 400」估（例如 0.2 秒记 80 token），封顶这条路线的 `max_tokens`；
  第一个事件之前客户端就断了的不记；本服务自己的总时限到点、上游一个事件都没发的，按上限记（tools 路线输出 12,000 × $0.50 / 百万 = $0.006，外加输入的估算）。
- **设备「一天内 3 台」**：调长（例如一周）更严，但换手机、重装 App 的人会被卡得更久（重装 = 新钥匙 = 新设备）；最短 1 小时（= 票最长的有效期，再短就管不住手里有票的设备）。
- **别忘了全局日预算**：默认 `GLOBAL_DAILY_BUDGET_USD=5`、每笔订阅每天 $1，5 笔订阅当天都用满就把全服务顶满了。订阅的人多了，记得把全局调高（它是整个服务每天的总刹车）。

**家人共享**（RULINGS F9-58）：用户在 App Store Connect 里不开家人共享；服务器也不收家人共享来的订阅凭据（交易里 `inAppOwnershipType` 是 `FAMILY_SHARED` 的，回 `subscription_invalid`）。

## 2B. Cloudflare 隧道（默认接法）

> 菜单名照 Cloudflare 文档现在的叫法写（另一路领班 2026-11-17 对过 developers.cloudflare.com 的隧道文档），后台改版了以实际为准。原理不会变：建一条隧道 → 拿到令牌 → 起服务、隧道连上 → 给隧道加一条路由指向 `http://relay:8080`。
> **顺序要紧**：向导里的 Continue 要等隧道连上才出现，所以是「建隧道拿令牌 → 填 `.env`、起服务 → 回来加路由」。

1. **建隧道、拿令牌**：Cloudflare 后台 → **Networking › Tunnels › Create Tunnel** → 起个名字（例如 `smart-tally-relay`）→ 再点 **Create Tunnel**。
   **Setup Environment** 那一页会给出各种系统「安装 cloudflared」的命令（选 **Docker** 那一行最好认：`docker run cloudflare/cloudflared:latest tunnel --no-autoupdate run --token <一长串>`）。
   **这些命令都不要运行**（`docker-compose.yml` 里已经带了 cloudflared 容器）；只把 `--token` 后面那一长串拷出来，填进 `.env` 的 `TUNNEL_TOKEN=` 后面（一整行，不加引号、不加空格）。
   **令牌等同密钥**：拿到它的人能把你的域名接到他自己的机器上。怀疑泄露就在后台重新生成令牌（或删掉这条隧道重建），改 `.env` 后 `docker compose up -d`。这一页先别关。
2. **填好 `.env` 的其余各项、起服务**（第 2、2A、3 节）。`docker compose up -d` 之后 cloudflared 会连上 Cloudflare，后台这条隧道变成 **Healthy**，向导里的 **Continue** 才出现。
3. **加路由**：打开这条隧道 → **Routes › Add route › Published application**。**Hostname** 填子域名 `api`（或你要的名字），再从下拉里选你的域名；**Service URL 填 `http://relay:8080`**（带 `http://`；类型和地址现在是合成一格的）。保存。
   从这里加路由，Cloudflare 会自动建好这个子域名的解析记录（Cloudflare 文档原话 "automatically creates a DNS record pointing the hostname to your tunnel subdomain"）；这个名字要是早有一条旧的解析记录，先删掉旧的（这一句凭已有知识，没核原文）。
   ⚠️ 不是 `http://localhost:8080`：cloudflared 跑在 Docker 里，要按 compose 的服务名找 `relay`。这一条盖住整个主机名，所以 `/healthz`、`/v1/session`、`/v1/keeper/messages`、苹果的通知入口 `/v1/appstore/notifications` 都从这里进来。
4. **几项设置**（都在 Cloudflare 后台、这个域名下）：
   - **SSL/TLS 加密模式选 Full (strict)**。它**对隧道没有影响、也不会出问题**——Cloudflare 原文 "The connection between Cloudflare and cloudflared is encrypted independently of the zone SSL/TLS mode"；只在改回第 13 节的开端口接法时才起作用。
     注意它是整个域名的设置：同一个域名下别的走代理的记录，源站要是没有有效证书会受影响。
   - **别开 Bot Fight Mode、别开 Under Attack 模式、别给这个子域名加任何「质询」（Challenge）规则**。App 和苹果的服务器都不是浏览器，过不了质询：Cloudflare 自己回的 403 没有本服务的错误码，
     App 只看到 403，会当成「这台设备用不了联网的掌柜」并在 5 分钟内不再握手；苹果发来的订阅通知也会被拦（退款就不会当场生效）。Cloudflare 文档的原话是 Bot Fight Mode「may challenge API or mobile app traffic」（另一路领班 2026-11-17 读的）。
   - **请求日志留存保持关着**（Cloudflare 文档：默认不留）。
   - 可选：后台若有「Remove visitor IP headers」（托管转换）就打开，这样连本服务都收不到用户的 IP（本服务本来也不读，见第 9 节）。
5. **时限**：Cloudflare 等源站回话最多 **125 秒**，过了就回 524（另一路领班 2026-11-17 读的 Cloudflare 文档；隧道与开端口一样）。本服务等模型最多 90 秒（`UPSTREAM_TIMEOUT_MS`）、App 等 100 秒，撞不上。
   **以后别把 `UPSTREAM_TIMEOUT_MS` 调过约 120 秒**（还要先改 App 的超时，见 `PROTOCOL.md` §1）。
6. **流式**：隧道默认把回包攒齐了再转，只有 `Content-Type: text/event-stream` 才边收边转（同一来源）。本服务的流式回答就是这个类型（`test/keeper.test.ts`「客户端要 SSE 时逐个事件原样透传」钉着），
   流式时每 15 秒还发一次 `ping`。App 现在用的是非流式（攒齐一次回），所以这一条眼下不影响什么。

## 3. 启动

先构建镜像，算出镜像里那份苹果根证书的指纹：

```bash
docker compose build relay
docker compose run --rm --no-deps relay node -e "const c=new (require('node:crypto').X509Certificate)(require('node:fs').readFileSync(process.env.APP_ATTEST_ROOT_CA_PATH));console.log(c.subject);console.log(c.fingerprint256)"
```

构建时会编译 TypeScript、**跑一遍全部测试**（不过就不出镜像）、放进苹果根证书。上面第二条命令打印证书主题（应含 `CN=Apple App Attestation Root CA`）和 SHA-256 指纹。

**去哪里核对指纹**：打开苹果 PKI 页面 <https://www.apple.com/certificateauthority/>，找到「Apple App Attestation Root CA」条目核对 SHA-256 指纹。
如果页面上没列指纹，至少换一条独立的网络（例如手机热点）在另一台机器上从同一地址下载这份 PEM，用 `openssl x509 -in Apple_App_Attestation_Root_CA.pem -noout -fingerprint -sha256` 再算一次，两次一致才算数。
核对无误后把指纹（带不带冒号都行）填进 `.env` 的 `APP_ATTEST_ROOT_CA_SHA256=`。以后镜像里的根证书若被换掉，服务会拒绝启动。

然后启动：

```bash
docker compose up -d
```

会起 `relay` 和 `cloudflared` 两个容器（`caddy` 带着 `direct` 这个 profile，默认不起）。cloudflared 等 relay 健康之后才起，起来后往外连 Cloudflare。

看状态：

```bash
docker compose ps                      # relay 应该是 healthy，cloudflared 是 running（不是 Restarting）
docker compose logs cloudflared        # 应该看到连上了 Cloudflare 的几行（大意是 Registered tunnel connection；措辞凭已有知识，没核原文）
```

cloudflared 一直 Restarting：多半是 `TUNNEL_TOKEN` 没填 / 填错（看它的日志）。Cloudflare 后台这条隧道的状态也应该是 Healthy / Connected。

## 4. 验证

```bash
curl https://api.example.com/healthz
# 期望：{"status":"ok","protocol":1}（浏览器打开同一个地址也行）
```

再验一次「没有令牌就进不去」：

```bash
curl -s -X POST https://api.example.com/v1/keeper/messages \
  -H 'content-type: application/json' -d '{"route":"extract","request":{"messages":[{"role":"user","content":"hi"}]}}'
# 期望：{"error":{"code":"unauthorized",…}}，HTTP 401
```

再确认根证书已按指纹载入：`docker compose logs relay | grep attest_root_loaded`，这一行末尾的 `sha256=…` 应与你填的一致。

`curl` 拿到的不是上面那样的 JSON、而是 Cloudflare 的错误页：错误码 **1033** = 隧道没连上（看 `docker compose logs cloudflared`）；**502** = 隧道连上了、但它找不到 relay（多半是第 2B 节第 3 步的 Service URL 没写成 `http://relay:8080`，或 relay 不是 healthy）。
（这两个码的含义来自另一路领班 2026-11-17 读的 Cloudflare 隧道文档。）

## 5. 看日志

```bash
docker compose logs -f relay        # 实时看
docker compose logs --since 1h relay
```

每个请求一行 JSON（成功的 `/healthz` 不记，免得被健康检查刷屏），例如：

```json
{"t":"2026-11-11T09:00:00.000Z","level":"info","kind":"request","req_id":"req_…","path":"/v1/keeper/messages","status":200,"ms":1840,
 "auth":"session","dev":"3fa1c09b2e77","route":"extract","stream":false,"in_tok":812,"out_tok":211,"cache_r":4096,"cache_w":0,"compactions":0,"cost_usd":0.000228,"stop":"end_turn"}
```

值得留意的事件：

| 日志里出现 | 说明 |
|---|---|
| `"code":"budget_exhausted"` | 今天的全局预算用完了，所有人都在被拒。确认不是被刷后，可以调高 `GLOBAL_DAILY_BUDGET_USD` |
| `"code":"relay_misconfigured"` | key 失效 / 欠费 / 模型名不对，或者根证书没装上 |
| `"event":"hard_gate_miss"` | 有请求的输入实际超过了 `MAX_PROMPT_TOKENS` 却没被拦下：把 `COUNT_TOKENS_ABOVE_BYTES` 或 `COUNT_TOKENS_ABOVE_CONTEXT_TOKENS` 调小 |
| `"code":"registration_limited"` | 新设备登记撞到了全服务每天的上限（`REGISTRATIONS_PER_DAY`）：到 UTC 零点之前，新装 App 的人都连不上掌柜联网（已经登记过的不受影响）。正常用户一天不会登记很多把 key；大量出现说明有人在批量造 key |
| `"code":"client_closed"` | 客户端自己断开了（用户关掉了掌柜）。和 `upstream_timeout`（服务器到点中止）分开记 |
| `"est":true` | 这次请求没拿到最终用量就结束了（中止 / 超时 / 流中途出错），用量是补记的：收到过上游第一个事件的，输出按「经过的秒数 × `MAX_OUTPUT_TOKENS_PER_SECOND`」估、封顶 `max_tokens`；一个事件都没等到就被本服务的总时限切断的，输入按估算、输出按 `max_tokens`。第一个事件之前客户端断开的、上游明确回错、根本没连上的请求不记，也就没有这一格（PROTOCOL §8.5） |
| `"event":"meter_failed"` | 补记一笔用量时库写不进去（磁盘满、库被锁…）。这一笔没记上；偶尔一条看看磁盘，连着出现就是库坏了 |
| `"event":"attestation_rejected"` / `"assertion_rejected"` | 有设备证明没过。偶尔几条正常；大量出现说明有人在试 |
| `"event":"request_signature_rejected"` | 某个掌柜请求的签名没过，`detail` 写原因。偶尔的「计数器没有递增」「时间戳超出允许的偏差」正常（App 会自己重握手恢复）；「assertion 签名无效」大量出现说明有人拿着偷来的票在试 |
| `"event":"subscription_rejected"` | 建会话时订阅没过，`code` 是给 App 的错误码，`detail` 写原因（凭据验不过、苹果说到期 / 已撤销、沙盒被拒、「家人共享来的订阅，本服务不收」…） |
| `"event":"subscription_check_failed"` | 向苹果查订阅失败（连不上、超时、限流、回包对不上，或苹果说「暂时查不到、可以再试」而重试完仍是这样）。持续出现时所有人都换不到票：看 `detail`；写着「苹果不认本服务的 App Store Server API 凭据」就是 ① 那三样填错了；一直是「（unreachable）」见第 12 节第 16 条（可能是新主机名的问题，`APPSTORE_API_LEGACY_HOSTS`） |
| `"event":"inference_geo_mismatch"` | `INFERENCE_GEO=us`，而 Anthropic 回包报这次**不是**在美国运行的（`geo` 是它报的值，形状不对的记 `other`）。请求照常回给 App、钱照常记，只是告警。出现了就去 Anthropic 后台看这个工作区的 Data residency 设置，并告诉开发者 |
| `"event":"retention_purged"` | 定时清理按保留期删掉了到期的记录（第 9 节）：`n_devices` 台设备、`n_subscriptions` 笔订阅。只记数量，不带任何编号。没删东西的那一分钟不记 |
| `"event":"appstore_notification"` | 收到并处理了一条苹果通知：`detail` 是类型，`code` 是它的效果（`revoke` / `expire` / `billing_retry` = 这笔订阅的票已全部作废） |
| `"event":"notification_rejected"` | 一条通知没通过校验（伪造的、别的 App 的、沙盒的而开关关着）。偶尔有人乱打这个地址属正常 |
| `"event":"appstore_sandbox_allowed"` | 沙盒开关开着。**过审之后还看到这条就该关了**（2A ④） |
| `"event":"sandbox_ticket_rejected"` | 开关关着，有设备拿着开关开着时发的沙盒票来用：已拒（401）。关掉开关后的头一小时里出现几条属正常 |
| `"code":"subscription_device_limit"` / `"subscription_quota_exceeded"` / `"subscription_period_quota_exceeded"` | 某笔订阅一天内用过的设备数 / 当天的用量或花费 / 这一期的花费到顶了。个别出现正常；同一个 `sub` 天天到顶值得看一眼（`admin.js subscriptions` 里看它的 `today_usd` / `period_usd`） |
| `"event":"dev_bypass_enabled"` | 开发旁路开着。只可能出现在开发配置的服务上（第 8 节） |

运维小工具（在容器里跑）：

```bash
docker compose exec relay node dist/admin.js today            # 今天（UTC）的请求数、估算花费
docker compose exec relay node dist/admin.js devices          # 设备列表（只显示 hash）与今天的用量
docker compose exec relay node dist/admin.js revoke <hash>    # 停用某台设备（hash 就是日志里的 dev 字段）
docker compose exec relay node dist/admin.js unrevoke <hash>
docker compose exec relay node dist/admin.js subscriptions    # 订阅列表（只显示 hash，对应日志里的 sub 字段）：状态、票的代数、一天内用过的设备数、今天的用量，
                                                              # 以及 today_usd / period_usd = 这笔订阅今天 / 这一期的估算花费（美元，每天 / 每期两道限看的就是它们）
```

## 6. 换 key / 换密钥 / 升级

- **换 Anthropic key**：在 Console 新建一个 key → 改 `.env` 的 `ANTHROPIC_API_KEY` → `docker compose up -d`（只重建 relay 容器，几秒钟）→ 确认正常后回 Console 把旧 key 删掉。怀疑 key 泄露时直接先删旧 key。
- **换 `SESSION_SECRET`**：改 `.env` → `docker compose up -d`。所有已发的会话令牌立刻失效，App 会自动重新换令牌；设备登记不受影响。
- **换隧道令牌**（怀疑泄露、或重建了隧道）：Cloudflare 后台重新生成令牌 → 改 `.env` 的 `TUNNEL_TOKEN` → `docker compose up -d`（只重建 cloudflared 容器）。
- **升级代码**：`git pull` → `docker compose up -d --build`。SQLite 数据在 Docker 卷 `relay-data` 里，重建容器不会丢。
  cloudflared 用的是 `cloudflare/cloudflared:latest`（还没钉版本：开发时没法联网查该钉哪个号）。**第一次跑通之后**运行 `docker compose images`，把 cloudflared 那一行的版本告诉开发者，由开发者钉进 `docker-compose.yml`；**钉之前别随手 `docker compose pull`**（那样会拉到另一个版本）。它自己不自动升级（compose 里给了 `--no-autoupdate`）。
- **备份**：只有设备登记表值得备份（丢了的话每台设备会自动重新登记一次，问题不大）：
  `docker compose exec relay node -e "new (require('node:sqlite').DatabaseSync)('/data/relay.sqlite').exec(\"VACUUM INTO '/data/backup.sqlite'\")"`，
  然后 `docker compose cp relay:/data/backup.sqlite ./`。

## 7. 配置项一览

全部走环境变量（写在 `.env`）。标「占位」的数没用真实流量量过，上线后按 `admin.js today` 与 Anthropic 后台账单再调。

| 变量 | 默认 | 意思 |
|---|---|---|
| `TUNNEL_TOKEN` | 空 | Cloudflare 隧道的令牌（第 2B 节），**密钥**。只有 cloudflared 容器拿它（compose 里只把这一项交给 cloudflared）；relay 容器读的是整份 `.env`，环境里也有它，但代码只读本表点了名的变量、从不打印环境。空着 cloudflared 起不来；用第 13 节的备用接法时留空 |
| `RELAY_DOMAIN` | （必填） | 对外域名。只有第 13 节的备用接法（Caddy）拿它申请证书；隧道接法下用不到，但照样填上（`docker-compose.yml` 里 caddy 那段写着「没填就报错」；caddy 不起的时候 compose 还查不查它，开发机没有 Docker、没验过，填上最省事） |
| `ANTHROPIC_API_KEY` | （必填） | 你的 Anthropic key |
| `APP_ID` | （必填） | `<Team ID>.<bundle id>` |
| `SESSION_SECRET` | （必填） | 会话令牌签名密钥，≥ 32 字节 |
| `APP_ATTEST_ENV` | `production` | 接受哪种设备：`production`（App Store / TestFlight）、`development`（Xcode 直装），或 `production,development` |
| `APP_ATTEST_ROOT_CA_SHA256` | 空 | 苹果根证书指纹。`APP_ATTEST_ENV` 含 production 时必填，没填拒绝启动（第 3 节） |
| `APP_ATTEST_ROOT_CA_PATH` | `/app/certs/Apple_App_Attestation_Root_CA.pem` | 根证书路径（镜像里自带） |
| `SESSION_TTL_SECONDS` | `3600` | 会话票有效期（60–3600，最长 1 小时）。票不会活过订阅本身 |
| `REQUEST_SIGNATURE_MAX_SKEW_SECONDS` | `300` | 逐请求签名里的时间戳与服务器的钟最多差多少秒（30–900）。服务器要开时间同步 |
| `APPSTORE_PRODUCT_ID` | `mingzhouli.paylog.personal.finance.monthly` | 订阅的商品编号，和 App Store Connect 里建的一字不差 |
| `APPSTORE_ISSUER_ID` / `APPSTORE_KEY_ID` / `APPSTORE_PRIVATE_KEY_PATH` | 空 | App Store Server API 的凭据（2A ①）。**生产配置下缺一样服务拒绝启动** |
| `APPSTORE_ROOT_CA_SHA256` | 空 | Apple Root CA - G3 的指纹（2A ②）。**生产配置下必填** |
| `APPSTORE_ROOT_CA_PATH` | `/app/certs/AppleRootCA-G3.cer` | 根证书路径（镜像里自带） |
| `APPSTORE_ALLOW_SANDBOX` | `false` | 沙盒开关（2A ④）：送审前开、过审后关 |
| `APPSTORE_TIMEOUT_MS` | `10000` | 向苹果查订阅最多等多久（1000–60000 毫秒）。到点没回 = 拒绝（App 可以再试）。苹果说「暂时查不到、可以再试」的那两种 404 会在**同一个时限里**自动再问（见下一段），所以换票的最长耗时不会因为重试变长。App 换票等 30 秒，别调过它 |
| `APPSTORE_API_LEGACY_HOSTS` | `false` | 向苹果查订阅用哪一对主机名。`false` = 苹果 2026-05-05 起推荐的 `api.storekit.apple.com` / `api.storekit-sandbox.apple.com`；`true` = 旧的 `api.storekit.itunes.apple.com` / `api.storekit-sandbox.itunes.apple.com`（苹果说旧的继续支持）。只能二选一，不能填别的地址。新的一对生产、沙盒两个名字都对过苹果接口页《Get All Subscription Statuses》的原文（2026-11-17，另一路领班与另一台机器上的评测会话两路各自核过）；只有新地址连不通时（日志 `subscription_check_failed` 一直写「（unreachable）」）才改成 `true` 重启（第 12 节第 16 条） |
| `DEVICE_RETENTION_DAYS` | `90` | 设备编号（App Attest 的 key）这么多天没来就删（1–3650；所有者 2026-11-16 定 90 天）。「来过」= 登记，或最近一次设备签名验过（每次换票、每个掌柜请求）。被 `admin.js revoke` 停用的同样按这条删。删了之后那台手机再来，换票回 `device_unknown`，App 自己新建 key 重新登记（算进当天的新登记数） |
| `SUBSCRIPTION_RETENTION_DAYS` | `90` | 订阅那一行到期或退款之后这么多天删（1–3650；所有者 2026-11-16 定 90 天）。「到期」= 最后一次问苹果 / 收到通知时记下的到期时刻，与最后一次记这一行的时刻，取晚的；「退款」= 收到退款 / 撤销通知的那一刻（不看那一期本来还剩几天）。删了之后那个人再来，服务器照常去问苹果、重新记一行 |
| `SUBSCRIPTION_PERIOD_BUDGET_USD` | `3` | 每笔订阅每一期（跟续费日走）最多花多少美元（估算），2A ⑤（用户定的数，RULINGS F9-53） |
| `SUBSCRIPTION_DAILY_BUDGET_USD` | `1` | 每笔订阅每天（UTC）最多花多少美元（估算，几台设备合计），2A ⑤（同上） |
| `SUBSCRIPTION_DAILY_REQUESTS` / `SUBSCRIPTION_DAILY_TOKENS` | `1000` / `10000000` | 占位。每笔订阅每天的次数 / token（几台设备合计），花费两道之外的外圈；默认与每台设备的日额度同一个数 |
| `SUBSCRIPTION_MAX_DEVICES` | `3` | 每笔订阅一天内最多在几台设备上用 |
| `SUBSCRIPTION_DEVICE_WINDOW_SECONDS` | `86400` | 上一行的「一天」有多长（3600–2592000 秒）：每换一次票，名额占到那时 + 这么久 |
| `DEV_BYPASS_TOKEN` | 不设 | 开发旁路，**只在开发配置下存在；生产配置下设了服务拒绝启动**（第 8 节） |
| `DEV_BYPASS_DAILY_REQUESTS` / `DEV_BYPASS_DAILY_TOKENS` | `50` / `500000` | 占位。所有旁路请求共用的单独小配额 |
| `MODEL` | `claude-haiku-5-5` | 模型 |
| `INFERENCE_GEO` | `us` | 模型在哪儿运行（2026-11-17 所有者定：固定在美国）。服务器给每个发往 Anthropic 的消息请求都带顶层参数 `inference_geo`（硬闸的计数请求不带：计数接口没有这个参数）。只认 `us` / `global`（小写），写成别的值服务拒绝启动。`us` 时 Anthropic 对所有类别的 token 按标准价的 **1.1 倍**收费，服务器的花费估算（每笔订阅每天 / 每期、全局日预算）**自动 ×1.1**——下面的 `PRICE_*` 照填官方标准价、不用改；三道上限的数没变，所以会比 `global` 早一成到顶。回包里实际的运行地点记在请求日志的 `geo` 一格（第 5 节）。出处：https://platform.claude.com/docs/en/manage-claude/data-residency（2026-11-17 核） |
| `EXTRACT_EFFORT` / `TOOLS_EFFORT` | `low` / `high` | 两条路线的 effort（`low`–`max`），分开配。抽取 `low` 是用户 2026-11-13 定的（RULINGS H4-94，原来 `high`）：Windows 评测会话在真 Claude 上量，仍走抽取的 44 句三档各两遍动词全同，耗时中位 2.73 / 2.23 / 1.17 秒。换回去只改 `.env`，不用发 App 版本 |
| `EXTRACT_MAX_TOKENS` / `TOOLS_MAX_TOKENS` | `8000` / `12000` | 占位。一次回答的上限，思考也算在内 |
| `COMPACT_TRIGGER_TOKENS` | `74000` | tools 路线的服务端压缩触发线（≥ 50,000，且小于硬闸）。默认 74,000（RULINGS H3-83，原来 80,000）= 硬闸 95,000 − 单步上限 20,000 − 1,000：计数接口不触发新的压缩，压缩线要低到「压缩线下面最高的一轮加满一步也到不了硬闸」，调高之前想清楚这一条（`.env.example`） |
| `MAX_PROMPT_TOKENS` | `95000` | 硬闸：一次请求的输入上限（计数是估算值，比 10 万留 5,000 余量） |
| `COUNT_TOKENS_ABOVE_BYTES` | `90000` | 请求体 ≥ 这么多字节就先数 token（每次多一个计数接口往返）。不得大于 `MAX_PROMPT_TOKENS`；为什么是 90,000 见 `.env.example` |
| `COUNT_TOKENS_ABOVE_CONTEXT_TOKENS` | `60000` | 占位。同一会话上一轮的上下文规模 ≥ 这么多 token 就先数 |
| `CONVERSATION_MEMORY_TTL_SECONDS` / `CONVERSATION_MEMORY_MAX` | `1800` / `20000` | 会话规模记忆保留多久、最多记多少段（只在内存里） |
| `PROMPT_CACHE` | `true` | 顶层自动提示缓存的总开关（tools 路线只看它） |
| `EXTRACT_PROMPT_CACHE` | `false` | extract 路线是否也加顶层自动缓存。抽取是单次请求，这份缓存读不到，只多写一点尾巴（Windows 评测会话 2026-11-13 实测每句约 110 token）；第四轮 W6 起默认关（原来是 `true`） |
| `DEVICE_REQUESTS_PER_MINUTE` | `60` | 每台设备（每把 key）每分钟请求数。App 一句话最多 8 次请求（1 次抽取 + 工具最多 6 轮 + 1 次重发），一分钟连说 6 句走满 = 48，留 25% 余量 |
| `DEVICE_DAILY_REQUESTS` | `1000` | 每天请求数：每句走满时约 125 句，按规格目标每句 3–4 次请求约 250–330 句 |
| `DEVICE_DAILY_TOKENS` | `10000000` | 占位。每天 token 数（含缓存读写与输出）：一句走满的上界约 28 万 token，≈ 35 句走满；实际远多于此。算式见 `.env.example` |
| `DEVICE_MAX_CONCURRENT` | `2` | 每台设备同时进行中的请求数 |
| `GLOBAL_DAILY_BUDGET_USD` | `5` | 占位。全局每天预算（美元，估算） |
| `REGISTRATIONS_PER_DAY` | `500` | 占位。全服务每天最多登记几把新 key |
| `SESSION_EXCHANGES_PER_MINUTE_PER_DEVICE` | `6` | 占位（总控定的起步值）。换令牌（`/v1/session`）每把设备钥匙每分钟最多几次（1–600），设备签名验过之后才数；超了回 429 `rate_limited`，不去问苹果 |
| `SESSION_EXCHANGES_PER_MINUTE_PER_SUBSCRIPTION` | `12` | 占位（同上）。换令牌每笔订阅每分钟最多几次（1–600，几把钥匙合计），手机带来的订阅凭据验过之后才数；同上 |
| `PRICE_*_PER_MTOK` | 0.10 / 0.125 / 0.01 / 0.50 | 输入 / 缓存写 / 缓存读 / 输出单价（美元每百万 token，定价页 2026-11-10）。**一律填官方标准价**：`INFERENCE_GEO=us` 时的 1.1 倍由代码自动乘 |
| `PRICE_LONG_*_PER_MTOK` | 0.50 / 0.625 / 0.05 / 2.50 | 提示超过 `PRICE_LONG_CONTEXT_THRESHOLD`（100,000）那一次的单价 |
| `UPSTREAM_TIMEOUT_MS` | `90000` | 一次掌柜请求的总时限（含硬闸计数、重试、整条流）：90 秒（RULINGS H3-82，原来 180 秒）。依据（Windows 评测会话 2026-11-13 实测，直连 API 15,017 次调用）：工具路线首轮最长 7.70 秒、后续轮最长 8.02 秒，带压缩的一轮 6.5 / 11 秒，让模型写满 12,000 上限的两次 63.8 / 66.6 秒——90 秒让写满的也能自然结束。App 的请求超时是 100 秒（PROTOCOL §1），**往上调之前 App 要先跟着改**；**而且别调过约 120 秒**：Cloudflare 等源站最多 125 秒，过了回它自己的 524（第 2B 节第 5 步）。到点中止的请求照下一行的速度估输出（上游一个事件都没发的按 `max_tokens`） |
| `MAX_OUTPUT_TOKENS_PER_SECOND` | `400` | 没拿到最终用量就结束、但收到过上游第一个事件的请求，输出按「经过的秒数 × 这个数」估，封顶 `max_tokens`。出处：Windows 评测会话 2026-11-13 实测 3,054 次输出不少于 400 token 的调用，最快每秒 348、中位 237；取 400 不会少记。换模型或档位要重新量 |
| `UPSTREAM_MAX_RETRIES` | `1` | 上游 429 / 5xx / 连不上 / 超时时 SDK 自动重试次数（都在上面那个总时限里）。1 次（RULINGS H3-82，原来 2 次）：上游忙时连着重试多半还是忙，App 自己有「再试一次」 |
| `MAX_BODY_BYTES` | `4194304` | 请求体上限（4 MiB）。tools 会话整段原样发、压缩后请求体仍会长，所以给得宽；改大时同步改 `Caddyfile` 的 `max_size` |
| `HOST` / `PORT` / `DATABASE_PATH` | 由 compose 固定 | 不用改 |

**苹果说「暂时查不到、可以再试」的 404**（上架前那一批加的）：服务器问的那个接口（Get All Subscription Statuses）会回两种这样的 404——`AccountNotFoundRetryableError`（4040002）、`AppNotFoundRetryableError`（4040004），苹果《Error codes》页把它们归在 "Errors to retry" 一组（2026-11-17 两路各自核过《Error codes》《Get All Subscription Statuses》原文）。
服务器碰到这两种会隔 1 秒、再隔 2 秒各再问一次（最多一共 3 次，都在 `APPSTORE_TIMEOUT_MS` 那一个时限里）；还是这样，就回 App 503 `subscription_check_unavailable`（App 说「现在连不上」+「再试一次」），
**不再**当成「订阅没通过验证」。别的 404（例如「这笔交易不存在」4040010）、400、401 / 403、429、5xx 的处理都没变、也不重试。苹果只说 "Please try again."，没给间隔和次数，1 秒 / 2 秒 / 两次是工程取值。
同一组里另外两个没加：`OriginalTransactionIdNotFoundRetryableError`（4040006）不在这个接口的响应表里（这个接口不回它）；500 的 `GeneralInternalRetryableError` 不在这里原地重试，因为所有 5xx 本来就回 App 503 `subscription_check_unavailable`（「再试一次」），结果上已经是可以再试。

以前还有四项，第三轮 RS3 去掉了（RULINGS F10-70「ip验证不要了」）：`UNAUTH_REQUESTS_PER_MINUTE_PER_IP`、`REGISTRATIONS_PER_IP_PER_DAY`、`NOTIFICATIONS_PER_MINUTE_PER_IP`、`TRUST_PROXY`。
旧 `.env` 里留着也照常启动（服务不看这四个变量，写什么值都一样），删不删都行。

**「每台设备」的配额其实是「每把 key」的配额**：App Attest 只能证明请求来自真的 Smart Tally、跑在真的苹果设备上，但一台手机可以反复删装 App、生成很多把 key，每把 key 都拿到一份完整的日配额。所以真正兜底的防线是这几道，缺一不可：
1. 新登记的闸：全服务每天的新登记数（`REGISTRATIONS_PER_DAY`）。它不看来源——有人拿真 iPhone 写脚本可以把它刷满，那一天新装 App 的人连不上掌柜联网（已经登记过的不受影响），到 UTC 零点恢复；
2. 全局日预算（`GLOBAL_DAILY_BUDGET_USD`）——到线后所有人都暂停到 UTC 零点；
3. Anthropic 后台的消费上限（见下）——唯一真正封顶账单的一道。
登记时存下的 receipt 以后可以拿去向苹果查「这台设备生成了多少把 key」的风险指标，现在没做。

**这个服务不按来源限速**（RULINGS F10-70）：服务不读访客的 IP，领挑战 / 登记 / 换令牌这几个不用登录的端点和苹果通知端点都没有「每个来源每分钟多少次」这一道。
它们靠的是：挑战无状态（领多少都不占服务器的东西）、请求体上限（登记 / 换令牌 256 KiB）、登记要过苹果的设备证明、换令牌要设备签名 + 订阅凭据、通知要苹果的签名、全服务每天的新登记数。
**洪水式的请求（同一个来源短时间里大量地打）这个服务自己不挡，要靠前面的代理 / 网络层挡**（隧道接法下前面就是 Cloudflare；但第 2B 节第 4 步那几样「质询」别开，App 过不了）。
换令牌另有两道按钥匙 / 按订阅的限速（上表的 `SESSION_EXCHANGES_PER_MINUTE_PER_DEVICE` / `…_PER_SUBSCRIPTION`，总控定的）：每把设备钥匙每分钟、每笔订阅每分钟，超了回 429、不去问苹果——堵的是「无限次换令牌 → 无限次问苹果」。
这两道也不看 IP：键是验过签名的钥匙和验过苹果签名的订阅，只有拿着那把钥匙、那份凭据的人才数得到它头上，别人刷不满（和上面说的「不看来源的总闸」不是一回事）。

**去 Anthropic 后台设消费上限**（必须做）：本服务的「全局日预算」只是按单价估算的刹车，不是账单，也挡不住 key 泄露后被别处使用。请在 Claude Console 的 Limits / Billing 设置里给这个 workspace（或整个组织）设一个**月度消费上限**，并打开额度提醒邮件。

### 中国内地店面 · 通义千问（默认关）

- **是什么**：订阅交易的店面（苹果交易里的 `storefront`，服务器自己去问苹果时读的那笔最新交易）在 `CN_STOREFRONTS`（默认 `CHN`）里的用户，掌柜联网改走阿里云百炼的通义千问 `qwen3.8-flash`（它的 Anthropic 兼容接口）；其他地区照旧走 Anthropic。
  设计稿 2026-11-24 的 `cn-qwen` DESIGN.md，线上协议见 `PROTOCOL.md`（§5 §6 §8.2a §8.3 §8.5 §9 §13）。
- **默认关**（`QWEN_ENABLED=false`）。关着时千问的代码一行不进、不建千问客户端，会话票、日志与 Anthropic 那一路都与以前一样；线上只多一处：换票成功的回包多一格 `upstream_region`（`"us"`，旧 App 忽略它）。
- **开它要填**：`QWEN_ENABLED=true`、`QWEN_API_KEY`（阿里云百炼的 key，**密钥**，只放在这份 `.env`）、`CNY_PER_USD`（一美元兑多少人民币，部署时填当时汇率）——开着时缺了任何一个服务都起不来；
  可选：`CN_STOREFRONTS`（哪些店面走千问）、`QWEN_BASE_URL`（生产推荐换成百炼的业务空间专属域名）、`QWEN_*_THINKING` / `QWEN_*_MAX_TOKENS` / `QWEN_MAX_PROMPT_*`、四个 `QWEN_PRICE_*_PER_MTOK_CNY`、
  内地订阅自己的花费上限 `CN_SUBSCRIPTION_DAILY_BUDGET_CNY` / `CN_SUBSCRIPTION_PERIOD_BUDGET_CNY`（人民币元；**数待所有者定**，不填 = 与上面 `SUBSCRIPTION_DAILY_BUDGET_USD` / `SUBSCRIPTION_PERIOD_BUDGET_USD` 相同）。每一项的详细说明在 `.env.example` 千问那一节。
- **开着千问时 `.env` 里不能有 `ANTHROPIC_CUSTOM_HEADERS`**：Anthropic 的 SDK 会无条件读它、把里面的头并进每个请求，千问的客户端也会把这些头发给百炼，所以设了它服务拒绝启动。
- **往外多连一处**：开着时服务器除了 Anthropic、苹果之外还会连阿里云百炼（`QWEN_BASE_URL`）；请求日志多一格 `upstream`（`anthropic` / `qwen`，只在千问开着时写）；日志里绝不写店面的值（那是用户账户所在的国家）。
- **去百炼后台设消费预警**（开千问前必须做）：和上面 Anthropic 那条一样，本服务的「全局日预算」只是估算的刹车，不是账单。
- **接口探针**（把设计稿里「没查到」的几处在真接口上核一次，只打印字段级结论、不打印 key 和任何回答原文）：`npm run build && QWEN_API_KEY=… node dist/probe-qwen.js [--fixture <relay/test/review2/fixtures/tools-round1.body.json>]`。
  **要所有者点头才跑，key 由他自己填**（约 16 次调用）；详细步骤见 `docs/v7/ai/CN-QWEN-RELAY-NOTES.md`。

## 8. 开发旁路（`DEV_BYPASS_TOKEN`）

模拟器不支持 App Attest，本地 StoreKit 配置文件造的订阅也不是苹果签的，自动化测试更拿不到设备证明。设了 `DEV_BYPASS_TOKEN` 之后，`Authorization: Bearer <这串字符>` 可以直接调用掌柜——
**不验设备、不验订阅、不要逐请求签名**。所以它管得很死：

- **只在「开发配置」下存在**：`NODE_ENV` 不是 `production`，**而且** `APP_ATTEST_ENV` 不含 `production`（这台服务不接受正式包的设备）。两条都满足才行。
- **生产配置下没有旁路，也没有任何开关能打开它**：设了 `DEV_BYPASS_TOKEN`，服务**拒绝启动**并告诉你删掉这一行。以前的 `DEV_BYPASS_ALLOW_IN_PRODUCTION` 已经取消，
  `.env` 里还留着它（值为 true）同样拒绝启动。Docker 镜像默认 `NODE_ENV=production`，所以照这份 compose 起的服务天然没有旁路。
- 要用旁路：**另起一台只给开发用的服务**（另一个 Anthropic workspace 和 key，消费上限设得很低），在它的 `.env` 里写 `NODE_ENV=development`、`APP_ATTEST_ENV=development`，再设 `DEV_BYPASS_TOKEN`。
  这台服务收不了 TestFlight / App Store 的包，也就不会被真用户连上。
- 旁路流量走一份**单独的小配额**（默认每天 50 次、50 万 token，所有旁路请求共用），不记在任何订阅名下，全局日预算照管。
- 旁路只开掌柜端点：换会话票照样要设备签名 + 订阅凭据 + 问苹果，旁路令牌换不出票。
- 走旁路的每个请求在日志里都标 `"auth":"bypass"`；启动时打醒目警告。

## 9. 它记录什么 / 不记录什么

**记录**（标准输出，由 Docker 收集，compose 里 relay 这个容器最多保留 5 × 10 MB，按体积滚动、不按天数）：
请求号、时间、路径、HTTP 状态、耗时、设备号的**哈希**（12 位，不可逆，换 `SESSION_SECRET` 后会变）、鉴权方式、路线、是否流式、token 数（输入 / 输出 / 缓存读写 / 压缩次数）、估算花费、`stop_reason`、本服务的错误码、上游错误的类型名（如 `overloaded_error`）、Anthropic 回包报的模型运行地点（`geo`，如 `us`；回包没报就没有这一格；千问路写常量 `cn-beijing`）、开着千问时这次请求走哪家上游（`upstream`：`anthropic` / `qwen`；千问关着时没有这一格）。
日志只收白名单里的字段（`src/log.ts`），类型上就塞不进请求头、IP、正文。

**存进 SQLite**（卷 `relay-data`）：每把 App Attest key 的 key id、公钥、计数器、环境、登记 / 最近一次验过签名的时间、是否停用，以及登记时苹果给的 receipt（留着以后查风险指标用）；每把 key 每天的请求数与 token 数（只留今天和昨天）；全局每天的请求数、token 数、估算花费与新登记数；用过的挑战（到过期为止，最长 5 分钟）。
订阅这一侧：每笔订阅的**原始交易号**（苹果给这笔订阅的编号，不含姓名、Apple 账户、付款信息）、环境、状态、票的代数、到期时刻、自动续订开没开、最近一次问苹果 / 收到通知的时间与通知类型、
眼下这一期的起止时刻与这一期的估算花费；这笔订阅下占着名额的设备（key id + 名额到期时刻，过期即删）；每笔订阅每天的请求数、token 数与估算花费（只留今天和昨天）；收到过的苹果通知的编号、类型与时间（留 30 天，用来去重）。
**订阅凭据（JWS）本身不存**，验完就丢。

**保留期（到期自动删，所有者 2026-11-16 定）**：服务每 60 秒清理一次，不用重启、不用人工——
- **设备那一行**（key id、公钥、receipt……）：**90 天没来就删**（`DEVICE_RETENTION_DAYS`）。「来过」= 登记，或设备签名验过（每次换票、每个掌柜请求）。
- **订阅那一行**（原始交易号、状态、这一期的花费……）：**到期或退款之后 90 天删**（`SUBSCRIPTION_RETENTION_DAYS`）。到期时刻是服务器最后一次问苹果、或收到苹果通知时记下的；退款按收到退款 / 撤销通知的那一刻算。
  还在有效期里的订阅不会被删。删了之后那个人再来，服务器照常去问苹果、重新记一行。
- 在用设备的名额（最长 `SUBSCRIPTION_DEVICE_WINDOW_SECONDS`，默认一天）与每天的用量（今天和昨天）照旧按各自的短期限删，不跟着上面两行一起删（这样删了再来的人，「一天 3 台」「每天限量」照样数得到）。
- 运行日志按体积滚动（上面那段），这次没改。用户来信要求删：凭订单号能对上那笔订阅（所有者定的做法，隐私政策里写）；服务器上的记录不含名字。

**只在内存里**（重启清零）：每台设备每分钟限速的计数、换令牌按钥匙 / 按订阅每分钟的计数（键是 key id 与原始交易号；超过一分钟的记录由每分钟一次的定时清理删掉）、同时进行数、会话规模记忆（`conversation_id` 的哈希键与一个 token 数，30 分钟过期）。

**服务不读访客的 IP，内存、数据库、日志里都没有它**（第三轮 RS3 起；以前它只在内存里拿来按 IP 限速）。没有任何一道限制看 IP，所以请求全都从 cloudflared（或备用接法里的 Caddy）进来、来源地址都一样，也不会让哪道限制失效或误伤。
隧道接法下，Cloudflare 会把访客的 IP 放进转给我们的请求头 `CF-Connecting-IP` 和 `X-Forwarded-For`（Cloudflare 文档，另一路领班 2026-11-17 读的）；本服务的代码不读任何请求头里的地址（`test/no-client-ip.test.ts` 扫源码钉着），
日志不记请求头，请求结束就随连接没了。想让这两个头根本到不了这台电脑，见第 2B 节第 4 步的「Remove visitor IP headers」。

**Cloudflare 那一层**（隧道和开端口都一样）：Cloudflare 为了过滤恶意流量会**解开**请求——它看得到访客的 IP、App 发来的整个请求（用户的话、查到的账、订阅凭据、设备签名）和服务器的回答（Cloudflare 文档，另一路领班 2026-11-17 读的）。
它自己留多久没公布具体天数；给你看的请求日志默认不留（第 2B 节第 4 步保持关着）。隐私政策要把 Cloudflare 写成经手方——这是写政策的人的事，本服务改不了。

**cloudflared 容器自己的日志**（Docker 收着，最多 3 × 10 MB）：凭已有知识，它正常时只记连上 / 断开 Cloudflare 这类事，转发出错时记一条带出错原因的；**会不会带上访客的 IP 或请求头，没核原文、没起过验证**——第一次部署时照第 12 节第 27 条看一遍。

**备用接法（第 13 节）里 Caddy 的日志也不留访客的 IP**（第四轮 W6）：访问日志没开；但不开访问日志，Caddy 的默认日志（写 stderr，Docker 收着，Caddy 这个容器最多 3 × 10 MB）照样会记三类带访客 IP 的条目——
relay 连不上 / 回 5xx 时的 `http.log.error`（带 `remote_ip`、`client_ip`、路径、请求头）、反向代理自己的 `http.handlers.reverse_proxy`（有的条目带请求）、Go 标准库 HTTP 服务的 `http.stdlib`（例如 `http: panic serving <IP:端口>`）。
`Caddyfile` 的全局选项把这三类排除了；证书申请 / 续期的日志照常有。代价是 relay 挂了的时候 Caddy 那头不再留「502 了」的记录——看 relay 好不好用 `docker compose ps` 与 relay 自己的日志。
⚠️ 这一条是照 Caddy 的源码写的，写的时候没在 Caddy 上起过验证：第一次部署时照第 12 节第 26 条验一遍。
（RULINGS F10 的前提是 Windows 上的 Docker Desktop 看不到访客的真实 IP，那样 Caddy 拿到的是 Docker 内部的地址；换成 Linux 服务器、或者以后前面再套一层会转发来源头的代理，这一条才真正要紧——照样排除着。）

**不记录**：任何请求或响应的正文（用户说的话、小票、模型的回答、工具定义、系统提示）、上游错误的原文、JSON 解析错误的原文、IP 地址（服务根本不读它）、key id 原值（日志里只有哈希）、
原始交易号原值（日志里只有哈希，字段 `sub`）、订阅凭据、会话票、任何 key 与私钥。Caddy 没开访问日志，默认日志里带请求的三类条目也排除了（见上一段）。没有任何遥测或统计外发——服务往外只连两处：Anthropic 的 API、苹果的 App Store Server API
（给苹果的只有原始交易号和服务器自己的 API 凭据；开了千问总开关时多一处：阿里云百炼，`QWEN_BASE_URL`）。旁边的 cloudflared 容器另外往外连 Cloudflare（隧道本身就是这条连接）。

（注意：请求正文会发给 Anthropic 处理，按 Anthropic 的数据政策留存；这一点要写进 App 的隐私说明，见 RULINGS A7 / C 段。开了千问时，店面在内地的订阅的请求正文改发给阿里云百炼处理，
留存与训练政策是另一家的（中国站北京地域留多久设计稿里没查到）；这一点同样要写进 App 的隐私说明。）

## 10. 上线前自查清单

- [ ] Cloudflare 后台这条隧道是 Healthy / Connected；路由（Routes › Published application）的 Service URL 是 `http://relay:8080`（第 2B 节）；`docker compose ps` 里 relay 是 healthy、cloudflared 是 running。
- [ ] 路由器**没有**为这台电脑转发任何端口（隧道接法不需要；第 13 节的备用接法才要 80 / 443）。
- [ ] Cloudflare 后台：加密模式 Full (strict)；Bot Fight Mode、Under Attack 模式关着，这个子域名上没有任何质询规则；请求日志留存关着（第 2B 节第 4 步）。
- [ ] `.env` 权限是 600，且没有被 git 跟踪（`git status` 里看不到它）；`TUNNEL_TOKEN` 只在这份 `.env` 里，没发给任何人。
- [ ] `ANTHROPIC_API_KEY` 是专门为这个服务建的 key，在独立 workspace 里。
- [ ] Anthropic Console 里已设**月度消费上限**和提醒。
- [ ] `SESSION_SECRET` 是 `openssl rand` 生成的，不是手写的。
- [ ] 千问总开关 `QWEN_ENABLED` 没打算开就保持 `false`（默认）；要开才照第 7 节「中国内地店面 · 通义千问」那一小节填 key 与汇率，先在百炼后台设好消费预警，且 `.env` 里没有 `ANTHROPIC_CUSTOM_HEADERS`。
- [ ] `DEV_BYPASS_TOKEN` **没有设**（生产配置下设了服务根本起不来；`docker compose logs relay | grep dev_bypass_enabled` 应该什么都没有）。
- [ ] `APPSTORE_ISSUER_ID` / `APPSTORE_KEY_ID` / `APPSTORE_PRIVATE_KEY_PATH` 填了，私钥文件在 `relay/secrets/` 下、容器里的用户读得到、没有被 git 跟踪（2A ①）。
- [ ] 已核对并填写 `APPSTORE_ROOT_CA_SHA256`（Apple Root CA - G3；`docker compose logs relay | grep appstore_root_loaded` 末尾的指纹与你填的一致）。
- [ ] App Store Connect 的 **Production Server URL** 填了 `https://<域名>/v1/appstore/notifications`（Version 2），Sandbox 那格留空；开着沙盒开关用沙盒账号订一次，日志里有 `appstore_notification`（2A ③；后台没有「发测试通知」的按钮）。
- [ ] **送审前** `APPSTORE_ALLOW_SANDBOX=true`；**过审后**改回 `false`（2A ④）。日历上记一笔，别忘了关。
- [ ] 服务器开着时间同步（Linux：`timedatectl` 里 `System clock synchronized: yes`；Windows：设置里「自动设置时间」开着）：逐请求签名与票的有效期都看服务器的钟。
- [ ] `docker compose logs relay | grep listening` 那一行末尾是 `appstore_hosts=current inference_geo=us`（用苹果的新主机名；模型固定在美国运行）。只有苹果新主机名连不上时才是 `legacy`（第 12 节第 16 条）。
- [ ] `APP_ATTEST_ENV=production`（TestFlight 与 App Store 包都是 production；只有 Xcode 直接装的开发包是 development）。
- [ ] 已核对并填写 `APP_ATTEST_ROOT_CA_SHA256`（不填服务起不来）。
- [ ] `docker compose logs relay | grep dev_bypass` 什么都没有。
- [ ] `curl https://<域名>/healthz` 返回 `{"status":"ok","protocol":1}`，证书有效（浏览器打开不报警；隧道接法下证书是 Cloudflare 的）。
- [ ] 不带令牌调 `/v1/keeper/messages` 返回 401。
- [ ] 用一台真 iPhone（装 TestFlight 包，服务器开着沙盒开关）走一遍：首次打开掌柜 → 同意联网 → 订阅（沙盒）→ 问一句 → 有回答；`docker compose logs relay` 里能看到 `/v1/attest/register` 201、`/v1/session` 200、`/v1/keeper/messages` 200。（**这一步在开发时没法做，是第一次真正验证 App Attest、订阅凭据、苹果的查询接口与真实数据对得上**，细项见第 12 节。）
- [ ] 配额数字按自己的预算改过（默认值都是占位）。
- [ ] App Store 审核期间服务要一直在线（苹果审核清单的要求）：家里那台电脑别自动睡眠，Docker（Desktop）开机自己起来，compose 里三个服务都是 `restart: unless-stopped`。

## 11. 开发者：本地跑测试

需要 Node 22.13 以上（开发时用的是 Node 24）。

```bash
cd relay
npm ci
npm test           # vitest：假上游 + 合成 App Attest 证书，不连真的 Anthropic，不需要任何 key
npm run typecheck  # tsc 严格模式（含测试代码）
npm run build      # 输出到 dist/
```

本地直接起服务（例如接一个本地假上游）：`UPSTREAM_BASE_URL=http://127.0.0.1:xxxx ANTHROPIC_API_KEY=fake… APP_ID=… SESSION_SECRET=… DATABASE_PATH=./relay.sqlite DEV_BYPASS_TOKEN=… npm start`。

## 12. 首次用真 key 联调时要核对的事

开发时不碰真 API、不碰真设备，下面这些**没法验证**。第一次用真 key、真 iPhone 联调时，按顺序做，结果记下来（越靠前的越可能当场翻车）：

1. **先让服务器收 development 设备**：照第 2 节「自测时」把 `APP_ATTEST_ENV` 设成 `production,development`，`docker compose up -d`。
2. **第一次真机登记**：打开掌柜、同意联网、说一句。`docker compose logs relay` 里应依次看到 `/v1/attest/register` 201、`/v1/session` 200、`/v1/keeper/messages` 200。
   登记 403 时，`attestation_rejected` 那行的 `detail` 会说是哪一步不过（证书链、nonce、key id、rpIdHash、aaguid…）。合成证书链上的测试全过，但从没见过苹果真实的 attestation，这是第一次真正的验证。
3. **工具路线走满一轮以上**：说一句掌柜要查账才答得了的话（会升级到 tools 路线），看同一个会话的第二次 `/v1/keeper/messages` 是不是 200。
   如果是 400、`code` 为 `field_not_allowed` 或 `block_not_allowed`，说明上游回来的块里有我们没预料的东西——把那几行日志的 `req_id` 记下来报给开发者（服务器已经不再按键拒收 assistant 块，这一步应当是 200）。
4. **改写过的历史上游认不认**：继续聊到第三四轮。出现 400 `upstream_invalid_request` 时，App 侧能看到上游原话（服务器日志里只有 `upstream_type`）；
   如果原话说 thinking 块的签名不对（bound to a different conversation 之类），是 App 回传时改动了历史，报给开发者。
5. **缓存命中**：在 `docker compose logs relay` 里看同一会话第二轮起的 `cache_r` 是否大于 0、并且接近上一轮的输入规模；第二次抽取的 `cache_r` 是否大于 0。
   一直是 0 说明前缀里混进了每次都变的东西（或前缀不足 512 token 不缓存）。
6. **硬闸计数的频率与数**：长一点的对话里看 `gate`、`counted_tokens`、`counted_original_tokens` 出现的频率和数值；`X-Relay-Prompt-Tokens` 出现得太频繁就是计数往返太多。
   日志里**不应出现** `hard_gate_miss`；出现就调小 `COUNT_TOKENS_ABOVE_BYTES` / `COUNT_TOKENS_ABOVE_CONTEXT_TOKENS`。
7. **压缩**：聊到上下文过 74,000 token（默认压缩线；日志里 `compactions` 变成 1）。核对：下一轮 `counted_tokens`（压缩后）明显小于 `counted_original_tokens`；
   整段原样发（含压缩块之前的 thinking）是 200；上下文在 74,000–95,000 之间时是先压缩再回答，而不是 422 `context_too_large`。
   为什么是 74,000（RULINGS H3-83，原来 80,000）：计数接口只套用已有的压缩块、不触发新的压缩（Anthropic 文档原话 "does not trigger new compactions"），
   压缩线若是 80,000，上一轮停在 75,000–80,000 之间、这一轮一步涨过 95,000 的（单步最多约 20,000）会直接 422、App 新开一段——丢的是上下文，不是钱。
   74,000 加满一步到不了 95,000，这个窗口就没了；日志里若还见到这种 422，看是不是 `COMPACT_TRIGGER_TOKENS` 被调高了。
8. **抽取的上限**：数一下日志里 `route: "extract"` 的请求 `stop` 为 `max_tokens` 的比例。不为 0 就调大 `EXTRACT_MAX_TOKENS`。工具路线同理看 `TOOLS_MAX_TOKENS`。
9. **限速与节奏**：正常节奏连说几句，日志里不应出现 `rate_limited`。出现了先看那一行的 `path`：`/v1/keeper/messages` 就按实际节奏调 `DEVICE_REQUESTS_PER_MINUTE`；
   `/v1/session` 是换令牌太频繁（第 7 节的 `SESSION_EXCHANGES_PER_MINUTE_*` 两项）——正常一小时才换一次，常见就说明 App 在反复重握手，报给开发者。
10. **超时与后台**：说一句要长思考的话，看耗时（`ms`）离 90,000 有多远；请求在途时把 App 切到后台，日志应记 `client_closed`。
    收到过上游第一个事件才断的，这次请求照样记了账（带 `est`，`out_tok` ≈ 收到第一个事件之后的秒数 × 400，封顶 `max_tokens`）；第一个事件之前就断的不记（没有 `est`）。
11. **中途结束的请求 Anthropic 到底收多少**：服务器对没拿到最终用量的请求按上面那套补记（PROTOCOL §8.5：收到第一个事件之后按秒数 × 400 估输出；
    第一个事件之前客户端断开的不记；本服务的总时限到点、上游一个事件都没发的按 `max_tokens` 加输入估算记）。
    每秒 400 是按「宁可多记」定的，第一个事件之前断开不记是照对方的提示词缓存旁证定的；Anthropic 对中途断开的请求到底怎么计费没核过。用一个单独的 workspace 做一次：正常问几句、在途时断开几句（收到第一个事件前 / 后各几次）、
    让上游中途报错几次，拿 `admin.js today` 的估算与 Anthropic 后台当天的用量和花费对一次；差得多就调单价或改记法。
12. **请求体大小**：长会话（尤其压缩之后）的请求体会一直长，确认没有出现 413 `payload_too_large`；出现得多就调大 `MAX_BODY_BYTES`（同时调 `Caddyfile` 的 `max_size`）。
13. **消息级 effort**：服务器拒收消息上的 `output_config`；若发现别的「按消息改 effort」的写法能到达上游，上游在缺 beta 头时是报错还是忽略，没核过。
14. **收尾**：联调完、上架前把 `APP_ATTEST_ENV` 改回 `production`，确认没有设 `DEV_BYPASS_TOKEN`，再过一遍第 10 节的自查清单。

**订阅那五层（2026-11-12 加）第一次见真东西时要核的**——开发时苹果这一侧全是测试里现造的假货，下面每一条都**没验过**：

15. **订阅凭据验得过吗**：真机（沙盒订阅，服务器开着沙盒开关）第一次换票。`/v1/session` 若是 403 `subscription_invalid`，看 `subscription_rejected` 那行的 `detail`：
    - 「x5c 的根证书不是信任的苹果根证书」→ 根证书拿错了（要 Apple Root CA - **G3**）或指纹填的是别的证书；
    - 「叶证书缺苹果的标记扩展」/「中间证书缺苹果的标记扩展」→ 代码里那两个 OID（`relay/src/appstore/jws.ts`）与苹果实际用的不一致，报给开发者；
    - 「x5c 应正好有三张证书」「JWS 的 alg 不是 ES256」→ 苹果的 JWS 头与预期不同，报给开发者；
    - 「交易的 bundle id 不是本 App」「交易的商品不是…」→ `APP_ID` 或 `APPSTORE_PRODUCT_ID` 与 App Store Connect 里的不一致；
    - 「交易的环境不是 Production / Sandbox」→ 这笔交易来自本地 StoreKit 配置文件（Xcode 环境），换成真的沙盒订阅再试。
16. **服务器问得到苹果吗**：`/v1/session` 若是 503，看 `subscription_check_failed` 的 `detail`：
    - 「苹果不认本服务的 App Store Server API 凭据」→ Issuer ID / Key ID / 私钥三样有填错的，或这把密钥不是「App 内购买项目」那一类；
    - 「向苹果查订阅状态失败（unreachable）」→ 服务器连不上苹果的主机：默认是 `api.storekit.apple.com` / `api.storekit-sandbox.apple.com`（苹果接口页的原文，生产、沙盒都对过）。
      先查这台电脑的网络（防火墙、DNS）；网络没问题而新地址就是连不通，`.env` 里 `APPSTORE_API_LEGACY_HOSTS=true`、`docker compose up -d`，回到苹果说继续支持的旧地址 `api.storekit.itunes.apple.com` / `api.storekit-sandbox.itunes.apple.com`，并告诉开发者；
    - 「苹果说暂时查不到这笔订阅（可以重试的 404）…」→ 苹果回了「暂时找不到、可以再试」，服务器已在时限里重试过；App 那边是「现在连不上」+「再试一次」。偶尔几条正常；一直出现报给开发者。
    - 「（malformed）」「苹果的回包缺 data」「苹果回包里的 … 验不过」→ 苹果的接口地址或回包的样子与代码里写的不一致（`relay/src/appstore/serverApi.ts`、`subscription.ts`），报给开发者。
17. **状态对得上吗**：订着的时候能用；在沙盒里等订阅到期（沙盒的月付几分钟一期，续几次后自己停）之后，下一次换票应是 403 `subscription_expired`，App 的掌柜退回手机自带的。
18. **每个请求的签名**：连说几句，日志里**不应**出现 `request_signature_rejected`。出现「时间戳超出允许的偏差」看服务器的钟；出现「assertion 签名无效」说明 App 与服务器对「被签的那串字节」的拼法不一致，报给开发者。
19. **通知收得到吗**：开着沙盒开关用沙盒账号订一次，日志里应有 `appstore_notification`（2A ③ 第 4 步；后台没有测试按钮）；再在沙盒里退一笔款 / 让订阅到期，日志里应有 `appstore_notification`，`code` 是 `revoke` / `expire`，那台手机下一句话会重新握手。
    `notification_rejected` 的 `detail` 会说哪一步不过。苹果真实通知里的类型名若与 `relay/src/appstore/notifications.ts` 里写的不一致，退款就不会「当场」生效（仍会在票过期后、下次握手时被苹果的回答挡住）。
20. **设备数与当日限量**：同一个 Apple 账户一天内在第 4 台设备上用，应被拒（`subscription_device_limit`，App 说「这个订阅今天已经在 3 台设备上用过了，明天再来。」）；
    最早那台换票满一天后第 4 台才进得来。
21. **沙盒开关关着时**：TestFlight 包换票应是 403 `subscription_sandbox_rejected`，App 说「订阅没通过验证，这一句没发出去。」——确认这就是你要的样子，再决定送审前什么时候开。

**花费封顶与家人共享（2026-11-12 RS2 加）第一次见真东西时要核的**——同样只对着假苹果测过：

22. **这一期从哪天算**：`admin.js subscriptions` 里有了这笔订阅之后，在服务器上用 `sqlite3`（或 `node -e`）看 `subscriptions` 表的 `period_start` / `period_end`：
    应是这一期的开始（扣款 / 开始那一刻）与下一次续费日（Unix 毫秒）。换票被拒、日志 `detail` 是「苹果回的交易没有这一期的开始时间（purchaseDate）」⇒
    苹果交易体里那一格不叫 `purchaseDate`（代码在 `relay/src/appstore/subscription.ts`），**所有人都会被拒**，报给开发者。
23. **续订之后从零记**：沙盒的月付几分钟一期。续过一期后，`period_start` 应换成新的、`period_usd` 回到 0。
24. **到顶的那句**：把 `SUBSCRIPTION_PERIOD_BUDGET_USD` 临时调成很小（例如 `0.001`）、重启，说两句：第二句 App 应说「这个月联网的次数用完了，X 月 X 日恢复。」，
    X 月 X 日 = 下一次续费日；在苹果的订阅管理里关掉自动续之后再试，应只说前半句。核完改回去。
25. **家人共享**：用户不开家人共享，正常见不到。若见到「家人共享来的订阅，本服务不收」大量出现，说明 `inAppOwnershipType` 的取值与代码里写的不一致或者家人共享被打开了，报给开发者。
    反过来，代码里那一格的名字 / 取值若写错了，表现是「家人共享来的照样能用」（宁可漏拦，不会把所有人拦掉）。

**Caddy 的日志（2026-11-13 第四轮 W6 加；只在第 13 节的备用接法里有 Caddy）**——`Caddyfile` 的全局日志排除是照 Caddy 源码写的，开发机上没有 Caddy / Docker，没起过：

26. **relay 连不上时 Caddy 记什么**：`docker compose up -d` 之后先看 `docker compose logs caddy` 没有配置报错（Caddyfile 写错了 Caddy 起不来）。
    然后 `docker compose stop relay`（Caddy 留着），从另一台设备 `curl -i https://<域名>/healthz`（应是 502），再随便带个头 POST 一次
    `curl -i -X POST https://<域名>/v1/keeper/messages -H 'content-type: application/json' -H 'x-probe: hello' -d '{}'`；
    `docker compose logs --since 5m caddy` 里**不应出现** `remote_ip`、`client_ip`、`x-probe`、`/v1/keeper/messages`。最后 `docker compose start relay`。
    想确认这一条确实有用：把 `Caddyfile` 开头那个全局块整段删掉、`docker compose restart caddy`、重做一遍，应能看到一行 `"logger":"http.log.error"`、带 `remote_ip` 的 ERROR；看完改回去。

**Cloudflare 隧道、保留期、苹果的新主机名（2026-11-17 上架前加）**——cloudflared 没起过、没连过 Cloudflare；保留期与重试只对着假时钟、假苹果测过：

27. **cloudflared 的日志里有没有访客的 IP / 请求头**：`docker compose stop relay`（cloudflared 留着），用手机（关掉 Wi-Fi）打开 `https://<域名>/healthz`（应是 Cloudflare 的 502 页），
    再从另一台设备 `curl -i -X POST https://<域名>/v1/keeper/messages -H 'content-type: application/json' -H 'x-probe: hello' -d '{}'`；然后 `docker compose start relay`。
    `docker compose logs --since 5m cloudflared` 里**不应出现** `x-probe`、`Cf-Connecting-Ip`、`X-Forwarded-For`，也不应出现那两台设备的公网 IP
    （在那台设备上打开 `https://<域名>/cdn-cgi/trace`，`ip=` 那一行就是它的公网 IP——这个地址是凭已有知识写的，没核原文）。出现了就报给开发者：隐私政策「我们的服务器不记访客 IP」那句要等改好才能发。
28. **隧道把三样入口都送进来了**：浏览器打开 `https://<域名>/healthz` 是 `{"status":"ok","protocol":1}`；手机上掌柜联网说一句，`docker compose logs relay` 里有 `/v1/session` 200、`/v1/keeper/messages` 200；
    开着沙盒开关用沙盒账号订一次（2A ③ 第 4 步），relay 的日志里有 `appstore_notification`。三样都过，隧道的路由就配对了。
29. **Cloudflare 有没有拦 App**：App 说「这台设备用不了联网的掌柜」，而 relay 的日志里那个时刻**根本没有**这台手机的请求 ⇒ 是 Cloudflare 自己回了 403（质询 / 机器人拦截），回第 2B 节第 4 步把那几样关掉。
30. **苹果的新主机名**：第一次真机换票（生产、沙盒各一次）之后，`docker compose logs relay | grep subscription_check_failed` 里不应有「（unreachable）」。
    两个名字都对过苹果原文；万一连不通，照第 16 条处理。
31. **保留期**：服务起来之后头 90 天里 `docker compose logs relay | grep retention_purged` 一般什么都没有（还没有到期的记录）；之后偶尔出现一行、只带 `n_devices` / `n_subscriptions` 两个数，属正常。
    想核删得对不对，满 90 天后在服务器上数一下「早该删、却还在」的行（应是 0）：
    `docker compose exec relay node -e "const d=new (require('node:sqlite').DatabaseSync)('/data/relay.sqlite');const t=Date.now()-90*86400000;console.log(d.prepare('SELECT COUNT(*) AS n FROM devices WHERE last_seen_at<=?').get(t))"`
    （改过 `DEVICE_RETENTION_DAYS` 就把 90 换成你填的数。）

**模型运行地点（2026-11-17 加）**——只对着假上游测过：

32. **真的在美国跑吗**：第一次真机说一句之后，`docker compose logs relay | grep '"path":"/v1/keeper/messages"'` 那几行应带 `"geo":"us"`；`docker compose logs relay | grep inference_geo_mismatch` 应该什么都没有。
    请求日志里一直没有 `geo` 这一格：Anthropic 没在回包里报运行地点——请求照样带着 `inference_geo: "us"`，但我们没法从回包核对，告诉开发者。
    想再加一道保险（可选，要 Anthropic 组织的管理员权限，你自己去做）：Claude Console 里这个服务用的工作区 → Data residency，把允许的运行地点设成只有 `us`、默认 `us`。这样即使哪天有人把 `INFERENCE_GEO` 改成 `global`，请求会被 Anthropic 拒掉、不会悄悄跑到别处（拒的时候具体回什么错没核过，日志里会是一个上游错误码）。

## 13. 备用接法：这台电脑直接面对公网（Caddy + 开端口）

默认的隧道接法用不了的时候才用它（例如 Cloudflare 隧道出了状况）。它就是隧道之前的老接法，配置一个字没改，只是 `caddy` 这个服务带上了 `direct` profile、默认不起。

要多做的事：
- 家里要有公网 IP；路由器把 **443**（还有 Let's Encrypt 的 HTTP 验证要用的 **80**）转发到这台电脑；家里的 IP 会变的话，要有自动更新 DNS 记录的办法。
- Cloudflare 的 DNS 里给子域名加一条 A 记录指向家里的 IP（云朵橙色 = 走 Cloudflare 代理；灰色 = 不走）。加密模式 Full (strict)。
- Caddy 会自动向 Let's Encrypt 申请证书。在橙色云后面：走 443 的验证方式过不了，走 80 的一般能过（凭已有知识，没核原文）；申请不下来时 `docker compose logs caddy` 里看得到，
  Full (strict) 下 Cloudflare 连不上源站，App 只会说「现在连不上」。
- 开了端口，谁都能绕过 Cloudflare 直接打你家的 443（服务器照样有设备证明和订阅两道闸，不会白给，但 Cloudflare 的防护就绕过了）：Windows 防火墙最好只放 Cloudflare 公布的 IP 段进来。
- 第 2B 节第 4 步那几样（别开质询、日志留存关着）同样适用；第 12 节第 26 条（Caddy 的日志）在这种接法下要验。

切换：

```bash
# 隧道 → 开端口
docker compose stop cloudflared
docker compose --profile direct up -d relay caddy
docker compose ps          # relay 应该是 healthy，caddy 是 running

# 开端口 → 隧道
docker compose stop caddy
docker compose up -d       # 起 relay + cloudflared
```

（`--profile direct` 的用法是照 Docker Compose 的 profiles 写的，开发机上没有 Docker、没跑过。）
