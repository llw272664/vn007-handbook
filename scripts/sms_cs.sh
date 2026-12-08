#!/bin/sh
# 按当前制式维护短信承载：
#   SA(act=11) + IMS 已注册 -> CGSMS=1（短信走 IMS/PS，5G SA 收短信必须）
#   LTE/NSA                 -> CGSMS=2（CS 优先，走电路域）
# atcmd 是串行队列，一个客户端卡死会拖垮全部 AT，所以每次查询都限时并清理残留。
LOG=/home/vn007/sms_cs.log

run_at() {   # $1=命令  $2=输出文件
  atcmd "$1" > "$2" 2>&1 &
  _p=$!
  sleep 4
  kill -9 $_p 2>/dev/null
  pkill -f "atcmd $1" 2>/dev/null
}

while true; do
  act=""; ims=""
  run_at 'AT+CEREG?' /tmp/_cereg
  act=$(tr -d '\r' < /tmp/_cereg 2>/dev/null | grep CEREG | tail -n 1 | awk -F, '{print $NF}' | tr -cd '0-9')

  if [ "$act" = "11" ]; then
    run_at 'AT+CIREG?' /tmp/_cireg
    ims=$(tr -d '\r' < /tmp/_cireg 2>/dev/null | grep CIREG | sed -n 's/.*[Cc][Ii][Rr][Ee][Gg]: *2 *, *\([0-9]*\).*/\1/p')
    if [ "$ims" = "1" ]; then want=1; else want=2; fi
  else
    want=2
  fi

  run_at 'AT+CGSMS?' /tmp/_cgsms
  cur=$(tr -d '\r' < /tmp/_cgsms 2>/dev/null | sed -n 's/.*+CGSMS:[ ]*\([0-9]*\).*/\1/p')

  if [ "$cur" != "$want" ]; then
    atcmd "AT+CGSMS=$want" >/dev/null 2>&1 &
    _p=$!
    sleep 4
    kill -9 $_p 2>/dev/null
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] act=${act:-?} ims=${ims:-?} CGSMS ${cur:-none} -> $want" >> $LOG
  fi

  rm -f /tmp/_cereg /tmp/_cireg /tmp/_cgsms
  sleep 6
done
