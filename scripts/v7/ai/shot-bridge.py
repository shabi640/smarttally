#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""截图记账评测 · Mac 这一侧的文件桥（`shot-eval-run.sh` 的 `bridge` 档在对面等的就是它）。

做的事：盯着 `<桥目录>/requests/`，按编号先后一个一个办 ——
  1. 读 `req-NNNNNN.json`（就是 App 会 POST 给 `/v1/keeper/messages` 的请求体，字节原样）；
  2. 原样 POST 给开发用的转发实例（只加 `Authorization: Bearer <令牌>` 和 `Content-Type: application/json` 两个头；开发旁路不要设备签名）；
  3. 把回话写成 `responses/resp-NNNNNN.json` = `{"status": <HTTP 状态码>, "headers": {"retry-after"?, "content-type"?, "x-request-id"?}, "body": <转发服务回的 JSON>}`
     （先写 `.resp-NNNNNN.json.tmp` 再改名）；
  4. 把办完的请求挪进 `done/`。
  办不成（请求体不是合法 JSON 对象 / 超过 4 MiB / 本机转发服务连不上或证书验不过 / 等不到回话）：写 `status: 0` +
  `body: {"bridge_error": "<原因>"}`，驱动那头当「连不上」。转发服务回 429（今天的配额用完等）：原样写 `status: 429`（带 `retry-after`），不重试。
  每 10 秒重写一次心跳 `bridge-alive.json` = `{"time", "started", "relay_ok", "served", "failed", "last_request"}`
  （`relay_ok` = 向 `GET /healthz` 问一声、200 才是 true；`served` = 转发服务回过话的次数（任何状态码）；`failed` = 写了 `status: 0` 的次数；
  `last_request` = 最近办的那份请求的文件名）；停了写 `{"time", "stopped": true}`。
  启动时先把 `requests/`、`responses/` 里剩下的文件都挪进 `done/`（重名的加 `.old<N>` 后缀），再写第一次心跳 ——
  驱动一定先等到新心跳才写第一个请求（`KeeperHeadlessUpstreams.swift` 文件头、`docs/v7/ai/W9-NOTES.md` §2.8 是格式的出处）。

用法（所有者在他自己的终端里开；这个终端要一直开着，Ctrl-C 停）：
    python3 -I scripts/v7/ai/shot-bridge.py <桥目录> [--relay <地址>] [--cafile <根证书.pem>] [--timeout 110]
  然后敲令牌（`getpass`，输入时屏幕不显示）。令牌 = 开发实例 `.env` 里 `DEV_BYPASS_TOKEN=` 那一串，**只能在终端里敲**：
  不收命令行参数、不读环境变量、不读文件、不接管道（标准输入不是终端就直接退出）。
  `<桥目录>` 随便一个本机目录（没有就建；里面会有 `requests/ responses/ done/ bridge-alive.json`）。
  跑题入口那头（`scripts/v7/ai/shot-eval-run.sh`）的两头怎么配：
    终端 1（所有者自己的终端，开着不关）：python3 -I scripts/v7/ai/shot-bridge.py <桥目录> --relay <地址> [--cafile <根证书.pem>]，再敲令牌
    终端 2：ST_SHOT_EVAL_UPSTREAM=bridge ST_SHOT_EVAL_BRIDGE_DIR=<同一个桥目录> bash scripts/v7/ai/shot-eval-run.sh <题目文件夹> <输出文件夹>
  （主名字是 `ST_SHOT_EVAL_BRIDGE_DIR`；shot-eval-run.sh 也认老名字 `ST_EVAL_BRIDGE_DIR`，两个都给时前者优先。要先让桥开着、心跳新了，跑题入口才肯开跑。）

地址：
  - 默认 `https://127.0.0.1:8443`：本机 https 前置，转给 `http://127.0.0.1:8081` 的开发实例（`docs/v7/launch/ops/RELAY-DEPLOY.md` §9.4）。
    它的证书是自建根证书签的、系统不认，所以要 `--cafile <那份根证书的路径>`（证书放哪、用哪份由所有者定；本脚本只把它交给 `ssl` 做验证，不读别的）。
    ⛔ 没有「不验证书」的开关：证书验不过就是 `status: 0` + `bridge_error`。
  - 也可以 `--relay http://127.0.0.1:8081`：直接连开发实例本身（它只说明文 http、只听回环地址），不需要证书。
    （App 自己只收 https，那是 `RelayConfig.httpsURL` 的限制；这座桥是 Python，不受它管。令牌只在本机回环上走。）
  - ⛔ 主机名只许 `127.0.0.1` 或 `localhost`（并且解析出来的地址都得是回环），别的一律拒绝启动。不走系统代理。

用量（开发旁路的每日配额，别的订阅 / 设备的额度不管它）：
  出处 `relay/.env.example` 的 `DEV_BYPASS_DAILY_REQUESTS=50`、`DEV_BYPASS_DAILY_TOKENS=500000`（`relay/src/config.ts` 里同样是默认 50 / 500,000；
  `relay/PROTOCOL.md` §7「所有旁路请求共用一份单独的小配额（默认每天 50 次、50 万 token）」）。按 UTC 零点翻篇；超了回 429
  `quota_requests_exceeded` / `quota_tokens_exceeded`（`retry-after` = 到 UTC 零点的秒数）；另有每分钟 60 次（`DEVICE_REQUESTS_PER_MINUTE`）和
  同时 2 个（`DEVICE_MAX_CONCURRENT`）的闸，这座桥一次只办一个，碰不到。本脚本在回 429 时把那一次原样写成 `status: 429` 交回。
  一趟评测约 540 次调用、估 150 万 token 以上：要么让所有者把那台开发实例 `.env` 里这两个数调高（比如 600 / 2,500,000）再重启它，要么分好几天跑（每天 50 次 ≈ 11 天）。

⛔ 不做的事：不打印、不落盘、不写进任何日志 / 心跳 / 回复文件 / 报错的令牌（令牌只在内存里，任何要打印或落盘的字符串都先把它换成 [token]）；
   不连 127.0.0.1 / localhost 以外的任何地方；不改请求体、不重试、不替转发服务拿主意；不打印请求体和回话正文（里面有抹过的截图文字）。

测试口子：`--self-test`（只给对着假服务自测用）才让令牌从标准输入的第一行读；平常别用。
"""
import argparse
import datetime
import getpass
import http.client
import ipaddress
import json
import os
import re
import signal
import socket
import ssl
import sys
import threading
import time
import urllib.parse

DEFAULT_RELAY = "https://127.0.0.1:8443"
ALLOWED_HOSTS = ("127.0.0.1", "localhost")
KEEPER_PATH = "/v1/keeper/messages"
HEALTH_PATH = "/healthz"
MAX_REQUEST_BYTES = 4 * 1024 * 1024   # 转发服务的 MAX_BODY_BYTES 默认值（4194304），超了它回 413；这里先不发
MAX_RESPONSE_BYTES = 8 * 1024 * 1024
REQ_RE = re.compile(r"^req-(\d+)\.json$")
KEEP_HEADERS = ("content-type", "retry-after", "x-request-id")


def now_iso():
    return datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"


def die(msg, code=2):
    sys.stderr.write("shot-bridge: %s\n" % msg)
    sys.exit(code)


class Scrubber:
    """把令牌从一切要打印 / 落盘的字符串里换掉。令牌只放在这里和发请求的那一行里。"""

    def __init__(self):
        self._token = None

    def set(self, token):
        self._token = token

    def __call__(self, s):
        s = str(s)
        if self._token:
            s = s.replace(self._token, "[token]")
        return s


scrub = Scrubber()


def log(msg):
    sys.stdout.write("%s  %s\n" % (time.strftime("%H:%M:%S"), scrub(msg)))
    sys.stdout.flush()


# ───────────────────────────── 地址 ─────────────────────────────

class Relay:
    def __init__(self, url, cafile, timeout):
        u = urllib.parse.urlsplit(url)
        if u.scheme not in ("http", "https"):
            die("--relay 只认 http:// 或 https://（现在是 %r）" % url)
        if u.username or u.password:
            die("--relay 里不许带用户名密码")
        host = u.hostname
        if host not in ALLOWED_HOSTS:
            die("--relay 的主机名只许 127.0.0.1 或 localhost（现在是 %r）：这座桥只连本机" % host)
        if u.path not in ("", "/") or u.query or u.fragment:
            die("--relay 只写到端口，不带路径 / 查询串（现在是 %r）" % url)
        try:
            port = u.port or (443 if u.scheme == "https" else 80)
        except ValueError:
            die("--relay 的端口不对：%r" % url)
        try:
            infos = socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)
        except OSError as e:
            die("解析不了 %s：%s" % (host, e))
        for info in infos:
            if not ipaddress.ip_address(info[4][0]).is_loopback:
                die("%s 解析出了不是回环的地址（%s），拒绝" % (host, info[4][0]))
        self.scheme, self.host, self.port, self.timeout = u.scheme, host, port, timeout
        self.ctx = None
        if u.scheme == "https":
            if cafile:
                if not os.path.isfile(cafile):
                    die("--cafile 不是文件：%s" % cafile)
                try:
                    self.ctx = ssl.create_default_context(cafile=cafile)   # 只信这一份；主机名照常核（证书的 SAN 要含 127.0.0.1 / localhost）
                except (ssl.SSLError, OSError) as e:
                    die("--cafile 读不进来：%s" % e)
            else:
                self.ctx = ssl.create_default_context()
        elif cafile:
            sys.stderr.write("shot-bridge: 提醒：--relay 是 http，--cafile 用不上\n")

    def label(self):
        return "%s://%s:%d" % (self.scheme, self.host, self.port)

    def _conn(self, timeout):
        if self.scheme == "https":
            return http.client.HTTPSConnection(self.host, self.port, timeout=timeout, context=self.ctx)
        return http.client.HTTPConnection(self.host, self.port, timeout=timeout)

    def health(self):
        """GET /healthz（不带令牌）：200 ⇒ True；连不上 / 别的状态 ⇒ False。"""
        try:
            c = self._conn(3)
            try:
                c.request("GET", HEALTH_PATH, headers={"Accept": "application/json"})
                r = c.getresponse()
                r.read(4096)
                return r.status == 200
            finally:
                c.close()
        except Exception:
            return False

    def post(self, body, token):
        """原样 POST 请求体。返回 (status, headers, text)。网络层的错误抛出去，由调用方写成 status 0。"""
        c = self._conn(self.timeout)
        try:
            c.request("POST", KEEPER_PATH, body=body,
                      headers={"Authorization": "Bearer " + token, "Content-Type": "application/json",
                               "Accept": "application/json", "User-Agent": "smarttally-shot-bridge/1"})
            r = c.getresponse()
            data = r.read(MAX_RESPONSE_BYTES + 1)
            headers = {}
            for k, v in r.getheaders():
                if k.lower() in KEEP_HEADERS:
                    headers[k.lower()] = v
            return r.status, headers, data
        finally:
            c.close()


# ───────────────────────────── 文件 ─────────────────────────────

def atomic_write(path, data):
    d, name = os.path.split(path)
    tmp = os.path.join(d, "." + name + ".tmp")
    with open(tmp, "wb") as f:
        f.write(data)
    os.replace(tmp, path)


def prepare_dirs(bridge_dir):
    for sub in ("requests", "responses", "done"):
        os.makedirs(os.path.join(bridge_dir, sub), exist_ok=True)
    moved = 0
    for sub in ("requests", "responses"):
        d = os.path.join(bridge_dir, sub)
        for name in sorted(os.listdir(d)):
            src = os.path.join(d, name)
            if not os.path.isfile(src):
                continue
            dst = os.path.join(bridge_dir, "done", name)
            n = 0
            while os.path.exists(dst):
                n += 1
                dst = os.path.join(bridge_dir, "done", "%s.old%d" % (name, n))
            os.replace(src, dst)
            moved += 1
    return moved


def pending(bridge_dir):
    d = os.path.join(bridge_dir, "requests")
    out = []
    for name in os.listdir(d):
        m = REQ_RE.match(name)
        if m and os.path.isfile(os.path.join(d, name)):
            out.append((int(m.group(1)), name, m.group(1)))
    out.sort()
    return out


# ───────────────────────────── 心跳 ─────────────────────────────

class Heartbeat:
    def __init__(self, bridge_dir, relay, interval):
        self.path = os.path.join(bridge_dir, "bridge-alive.json")
        self.relay = relay
        self.interval = interval
        self.started = now_iso()
        self.lock = threading.Lock()
        self.served = 0
        self.failed = 0
        self.last_request = None
        self.relay_ok = None
        self.stopped = False
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._run, daemon=True)

    def beat(self):
        ok = self.relay.health()
        with self.lock:
            if self.stopped:
                return
            self.relay_ok = ok
            body = {"time": now_iso(), "started": self.started, "relay_ok": ok, "served": self.served,
                    "failed": self.failed, "last_request": self.last_request}
            atomic_write(self.path, (json.dumps(body, ensure_ascii=False) + "\n").encode("utf-8"))

    def _run(self):
        while not self._stop.wait(self.interval):
            try:
                self.beat()
            except Exception as e:   # 心跳写不了不该打断办事；下一拍再试
                sys.stderr.write("shot-bridge: 心跳没写成：%s\n" % scrub(e))

    def start(self):
        self.beat()
        self._thread.start()

    def note(self, name, served=0, failed=0):
        with self.lock:
            self.served += served
            self.failed += failed
            self.last_request = name

    def stop(self):
        self._stop.set()
        with self.lock:
            self.stopped = True
            body = {"time": now_iso(), "stopped": True}
            try:
                atomic_write(self.path, (json.dumps(body) + "\n").encode("utf-8"))
            except OSError:
                pass


# ───────────────────────────── 办一份请求 ─────────────────────────────

def bridge_error(msg):
    return 0, {}, {"bridge_error": scrub(msg)}


def forward(relay, token, body):
    """返回 (status, headers, body 对象)。办不成 ⇒ status 0。"""
    if len(body) > MAX_REQUEST_BYTES:
        return bridge_error("请求体 %d 字节，超过 4 MiB（%d）上限，没有转发" % (len(body), MAX_REQUEST_BYTES))
    try:
        obj = json.loads(body.decode("utf-8"))
    except (UnicodeDecodeError, ValueError):
        return bridge_error("请求体不是合法的 UTF-8 JSON，没有转发")
    if not isinstance(obj, dict):
        return bridge_error("请求体不是 JSON 对象，没有转发")
    try:
        status, headers, data = relay.post(body, token)
    except ssl.SSLCertVerificationError as e:
        return bridge_error("证书验不过（--cafile 给的是签这个地址的那份根证书吗？）：%s" % (getattr(e, "verify_message", None) or e))
    except ssl.SSLError as e:
        return bridge_error("TLS 出错：%s" % e)
    except (socket.timeout, TimeoutError):
        return bridge_error("转发服务 %s 秒内没回话" % relay.timeout)
    except ConnectionRefusedError:
        return bridge_error("连不上 %s（转发服务没起？）" % relay.label())
    except (OSError, http.client.HTTPException) as e:
        return bridge_error("连转发服务出错：%s: %s" % (type(e).__name__, e))
    if len(data) > MAX_RESPONSE_BYTES:
        return bridge_error("转发服务的回话超过 %d 字节，丢掉了" % MAX_RESPONSE_BYTES)
    text = scrub(data.decode("utf-8", errors="replace"))
    try:
        parsed = json.loads(text)
    except ValueError:
        parsed = text   # 不是 JSON（比如前置程序的错误页）：原样当字符串交回，驱动那头自己判
    return status, headers, parsed


def serve_one(bridge_dir, relay, token, hb, num, name, digits):
    path = os.path.join(bridge_dir, "requests", name)
    try:
        with open(path, "rb") as f:
            body = f.read()
    except FileNotFoundError:
        return
    t0 = time.time()
    status, headers, resp_body = forward(relay, token, body)
    ms = int((time.time() - t0) * 1000)
    reply = {"status": status, "headers": headers, "body": resp_body}
    out = os.path.join(bridge_dir, "responses", "resp-%s.json" % digits)
    atomic_write(out, json.dumps(reply, ensure_ascii=False).encode("utf-8"))
    try:
        os.replace(path, os.path.join(bridge_dir, "done", name))
    except FileNotFoundError:
        pass
    hb.note(name, served=1 if status else 0, failed=0 if status else 1)
    extra = ""
    if status == 0:
        extra = "  办不成：" + str(resp_body.get("bridge_error"))
    elif status >= 300:
        code = resp_body.get("error", {}).get("code") if isinstance(resp_body, dict) and isinstance(resp_body.get("error"), dict) else None
        extra = "  错误码 %s%s" % (code or "（没有）", "；retry-after %s" % headers["retry-after"] if "retry-after" in headers else "")
    log("%s  %s 字节 → %s  %d 毫秒%s%s" % (name, format(len(body), ","), "HTTP %d" % status if status else "status 0", ms,
                                          "  %s" % headers["x-request-id"] if "x-request-id" in headers else "", extra))


# ───────────────────────────── 令牌 ─────────────────────────────

def read_token(self_test):
    if self_test:
        sys.stderr.write("shot-bridge: ⚠️ --self-test：令牌从标准输入第一行读（只给对着假服务自测用）\n")
        token = sys.stdin.readline().strip()
    else:
        if not sys.stdin.isatty():
            die("令牌只能在终端里用 getpass 敲进去：标准输入不是终端（不接管道、不读文件、不读环境变量、不收命令行参数）。请在你自己的终端里直接运行本脚本。")
        token = getpass.getpass("开发旁路令牌（输入时不显示；敲完回车）：").strip()
    if not token:
        die("没有敲令牌")
    if any(ord(c) < 33 or ord(c) > 126 for c in token):
        die("令牌里有空白或不可见 / 非 ASCII 字符（多半是复制多了）")
    return token


# ───────────────────────────── 入口 ─────────────────────────────

def main(argv=None):
    ap = argparse.ArgumentParser(description="截图记账评测 · Mac 这一侧的文件桥（用法见本文件开头的说明）")
    ap.add_argument("bridge_dir", help="桥目录（里面会有 requests/ responses/ done/ bridge-alive.json）")
    ap.add_argument("--relay", default=DEFAULT_RELAY, help="开发实例地址，只许 127.0.0.1 / localhost（默认 %s）" % DEFAULT_RELAY)
    ap.add_argument("--cafile", help="https 用：签这个地址的证书的根证书（.pem）路径")
    ap.add_argument("--timeout", type=float, default=110.0, help="等转发服务回话最多几秒（默认 110；转发服务自己 90 秒到点）")
    ap.add_argument("--poll", type=float, default=0.2, help="多久看一次 requests/（秒，默认 0.2）")
    ap.add_argument("--self-test", action="store_true", help="只给对着假服务自测用：令牌从标准输入第一行读")
    ap.add_argument("--heartbeat-interval", type=float, default=10.0, help=argparse.SUPPRESS)
    args = ap.parse_args(argv)

    relay = Relay(args.relay, args.cafile, args.timeout)
    token = read_token(args.self_test)
    scrub.set(token)

    bridge_dir = os.path.abspath(args.bridge_dir)
    moved = prepare_dirs(bridge_dir)
    hb = Heartbeat(bridge_dir, relay, args.heartbeat_interval)

    def on_signal(signum, frame):
        raise KeyboardInterrupt

    signal.signal(signal.SIGINT, on_signal)
    signal.signal(signal.SIGTERM, on_signal)

    hb.start()
    log("桥开着：目录 %s ；转发服务 %s（%s）；挪走了 requests/ responses/ 里剩下的 %d 个文件；Ctrl-C 停。" % (
        bridge_dir, relay.label(), "健康检查通过" if hb.relay_ok else "⚠️ 健康检查没通过（转发服务没起 / 证书不对？）", moved))
    try:
        while True:
            todo = pending(bridge_dir)
            if not todo:
                time.sleep(args.poll)
                continue
            num, name, digits = todo[0]
            serve_one(bridge_dir, relay, token, hb, num, name, digits)
    except KeyboardInterrupt:
        pass
    finally:
        signal.signal(signal.SIGINT, signal.SIG_IGN)
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
        hb.stop()
        log("桥停了（办了 %d 份，办不成 %d 份）。" % (hb.served, hb.failed))
    return 0


if __name__ == "__main__":
    sys.exit(main())
