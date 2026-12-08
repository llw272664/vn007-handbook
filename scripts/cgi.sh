#!/bin/bash
# cgi.sh —— 从 PC 侧调用 VN007+ 的 CGI（设备已改为 HTTPS-only，容器自签名证书需 -k）
# 用法：
#   bash cgi.sh get  80                      # 读设备信息
#   bash cgi.sh get  218                     # 读网络模式
#   bash cgi.sh post 237 adbSwitch=1         # 开 ADB
#   bash cgi.sh post 16  smsSw=1             # 开短信开关
#   bash cgi.sh post 218 networkMode=3 mode5g=0   # 切 4G Only
set -u
HOST="${VN007_HOST:-https://192.168.2.1}"
CGI="$HOST/cgi-bin/http.cgi"
U="${VN007_USER:-superadmin}"
P="${VN007_PASS:-}"     # 超管密码，从环境变量读取或直接填写
export http_proxy= https_proxy= HTTP_PROXY= HTTPS_PROXY=

post() { curl -sk -m 25 --noproxy '*' -H 'Content-Type: application/json' -d "$1" "$CGI"; }

login() {
  TOK=$(post '{"cmd":232,"method":"GET","sessionId":""}' | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')
  [ -z "$TOK" ] && { echo "ERR: no token" >&2; return 1; }
  SID=$(head -c 16 /dev/urandom | md5sum | cut -c1-32)
  H=$(printf '%s%s' "$TOK" "$P" | sha256sum | cut -d' ' -f1)
  R=$(post "{\"cmd\":100,\"method\":\"POST\",\"sessionId\":\"$SID\",\"username\":\"$U\",\"passwd\":\"$H\",\"isAutoUpgrade\":\"0\"}")
  ASID=$(printf '%s' "$R" | sed -n 's/.*"sessionId":"\([^"]*\)".*/\1/p')
  [ -z "$ASID" ] && { echo "ERR: login failed $R" >&2; return 1; }
  printf '%s' "$ASID"
}

ASID=$(login) || exit 1
MODE="${1:-get}"; CMD="${2:-80}"; shift 2 2>/dev/null || true

if [ "$MODE" = "post" ]; then
  EXTRA=""
  for kv in "$@"; do
    EXTRA="$EXTRA,\"${kv%%=*}\":\"${kv#*=}\""
  done
  post "{\"cmd\":$CMD,\"method\":\"POST\",\"sessionId\":\"$ASID\"$EXTRA}"
else
  post "{\"cmd\":$CMD,\"method\":\"GET\",\"sessionId\":\"$ASID\"}"
fi
echo
