# syntax=docker/dockerfile:1.7
# Smart Tally 掌柜转发服务。多阶段构建：编译 + 跑测试 → 只装生产依赖 → 非 root 运行。

# ---- 1. 编译并跑测试（用 glibc 的 slim 镜像，测试工具链的原生二进制在这里最稳）----
FROM node:24-bookworm-slim AS build
WORKDIR /src
COPY package.json package-lock.json ./
RUN npm ci --no-audit --no-fund
# Caddyfile 也拷进构建阶段：下面默认要跑测试（RUN_TESTS=1），test/w6/e2-caddy-logging.test.ts 读它，/src/ 里没有它那条测试读不到、构建就挂。
# test/ship/deploy-tunnel.test.ts 读的 docker-compose.yml / .gitignore / .dockerignore / Dockerfile 不拷：那一组缺文件时整组跳过。运行阶段（第 3 段）不拷 Caddyfile。
COPY tsconfig.json tsconfig.test.json vitest.config.ts .env.example Caddyfile ./
COPY src ./src
COPY test ./test
COPY certs ./certs
# RUN_TESTS=0 可以跳过测试（不建议）。
ARG RUN_TESTS=1
RUN npm run build && if [ "$RUN_TESTS" = "1" ]; then npm run typecheck && npm test; fi
# 苹果的 App Attest 根证书：relay/certs/ 里已经放了就用它（不走网络）；没放且 FETCH_APPLE_ROOT=1 时从苹果官网取。
# 无论哪种来源，生产环境都必须在 .env 里用 APP_ATTEST_ROOT_CA_SHA256 钉住指纹，否则服务拒绝启动。
ARG FETCH_APPLE_ROOT=1
RUN if [ ! -f certs/Apple_App_Attestation_Root_CA.pem ] && [ "$FETCH_APPLE_ROOT" = "1" ]; then \
      node -e "fetch('https://www.apple.com/certificateauthority/Apple_App_Attestation_Root_CA.pem').then(async (r) => { if (!r.ok) throw new Error('HTTP ' + r.status); require('node:fs').writeFileSync('certs/Apple_App_Attestation_Root_CA.pem', Buffer.from(await r.arrayBuffer())); })"; \
    fi
# 苹果根证书 Apple Root CA - G3（验订阅凭据 / 苹果回包 / 苹果通知）：同样的规矩——certs/ 里有就用，没有才从苹果官网取；
# 生产配置下必须在 .env 里用 APPSTORE_ROOT_CA_SHA256 钉住指纹，否则服务拒绝启动。
RUN if [ ! -f certs/AppleRootCA-G3.cer ] && [ "$FETCH_APPLE_ROOT" = "1" ]; then \
      node -e "fetch('https://www.apple.com/certificateauthority/AppleRootCA-G3.cer').then(async (r) => { if (!r.ok) throw new Error('HTTP ' + r.status); require('node:fs').writeFileSync('certs/AppleRootCA-G3.cer', Buffer.from(await r.arrayBuffer())); })"; \
    fi

# ---- 2. 只装生产依赖 ----
FROM node:24-alpine AS deps
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --no-audit --no-fund && npm cache clean --force

# ---- 3. 运行镜像 ----
FROM node:24-alpine
ENV NODE_ENV=production \
    HOST=0.0.0.0 \
    PORT=8080 \
    DATABASE_PATH=/data/relay.sqlite \
    APP_ATTEST_ROOT_CA_PATH=/app/certs/Apple_App_Attestation_Root_CA.pem \
    APPSTORE_ROOT_CA_PATH=/app/certs/AppleRootCA-G3.cer
WORKDIR /app
RUN mkdir -p /data && chown node:node /data
COPY --from=build --chown=root:root --chmod=644 /src/certs/ /app/certs/
COPY --from=deps --chown=root:root /app/node_modules ./node_modules
COPY --from=build --chown=root:root /src/dist ./dist
COPY --chown=root:root package.json ./
USER node
EXPOSE 8080
VOLUME ["/data"]
HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
  CMD ["node", "-e", "fetch('http://127.0.0.1:'+(process.env.PORT||8080)+'/healthz').then(r=>process.exit(r.ok?0:1)).catch(()=>process.exit(1))"]
CMD ["node", "dist/server.js"]
