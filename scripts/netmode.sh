#!/bin/sh
# netmode.sh  sa | nsa | lte | status
# sa  = 5G SA+NSA/4G   -> 真 5G（SA 注册），本机固件在 SA 下无法收发短信
# nsa = 5G NSA Only    -> 中国移动无 NSA，实际驻留 LTE，短信可用
# lte = 4G Only        -> 短信可用，最稳
CGI=http://127.0.0.1/cgi-bin/http.cgi
U=superadmin
P="${VN007_PASS:-}"              # 从环境变量读取，或直接填自己的超管密码
LOG=/home/vn007/netmode.log

post(){ curl -s -m 25 -H 'Content-Type: application/json' -d "$1" "$CGI"; }

login(){
  TOK=$(post '{"cmd":232,"method":"GET","sessionId":""}' | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')
  [ -z "$TOK" ] && { echo "ERR: no token" >&2; return 1; }
  SID=$(dd if=/dev/urandom bs=32 count=1 2>/dev/null | md5sum | cut -c1-32)
  H=$(printf '%s%s' "$TOK" "$P" | sha256sum | cut -d' ' -f1)
  R=$(post "{\"cmd\":100,\"method\":\"POST\",\"sessionId\":\"$SID\",\"username\":\"$U\",\"passwd\":\"$H\",\"isAutoUpgrade\":\"0\"}")
  ASID=$(printf '%s' "$R" | sed -n 's/.*"sessionId":"\([^"]*\)".*/\1/p')
  if [ -z "$ASID" ]; then
    echo "ERR: login failed" >&2
    echo "$R" >> "$LOG"
    return 1
  fi
  printf '%s' "$ASID"
}

ASID=$(login) || exit 1

case "$1" in
  sa)      NM=131; M5=1 ;;
  nsa)     NM=131; M5=0 ;;
  lte)     NM=3;   M5=0 ;;
  status|"")
           R=$(post "{\"cmd\":218,\"method\":\"POST\",\"sessionId\":\"$ASID\",\"language\":\"CN\"}")
           echo "raw: $R"
           printf 'mode5g=%s\n' "$(printf '%s' "$R" | sed -n 's/.*"message":"\([^"]*\)".*/\1/p')"
           exit 0 ;;
  *)       echo "usage: $0 sa|nsa|lte|status"; exit 1 ;;
esac

echo "set $1 -> networkMode=$NM mode5g=$M5"
post "{\"cmd\":218,\"method\":\"POST\",\"sessionId\":\"$ASID\",\"networkMode\":\"$NM\",\"mode5g\":\"$M5\"}"
echo
