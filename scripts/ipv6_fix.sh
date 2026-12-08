#!/bin/sh
# ipv6_fix.sh
# 保证 LAN(br0) 只把「当前 WAN 前缀」当作可用前缀提供给下游，
# 历史遗留的其他前缀（包括已消失的旧 WAN 前缀）一律以 valid/preferred lifetime = 0 通告，
# 让客户端立即作废，避免它继续用旧前缀做源地址 -> 出 WAN 被上游源地址校验丢弃 -> IPv6 不通。
#
# 旧前缀来源有两处：
#   1) br0 自己身上残留的旧前缀地址（lan_pfxs）
#   2) 曾经见过、但已不再是当前 WAN 前缀的历史值（见 SEEN 状态文件）

LOG=/home/vn007/ipv6_fix.log
WAN=sipa_eth0
LAN=br0
CONF=/tmp/radvd.conf
TMP=/tmp/radvd_ipv6fix.conf
PIDF=/tmp/radvd.pid
SEEN=/home/vn007/ipv6_seen.txt
MAXSEEN=12

log() { echo "$(date '+%m-%d %H:%M:%S') $*" >> $LOG; }

# 取 WAN 侧第一个 global 地址的 /64 前缀（前 4 个冒号段）
wan_pfx() {
    ip -6 addr show dev "$WAN" 2>/dev/null \
    | awk '/inet6/ && /scope global/ {split($2,a,"/"); print a[1]}' \
    | cut -d: -f1-4 | sed -n '1p'
}

# 取 LAN 侧所有 global 地址的 /64 前缀，去重
lan_pfxs() {
    ip -6 addr show dev "$LAN" 2>/dev/null \
    | awk '/inet6/ && /scope global/ {split($2,a,"/"); print a[1]}' \
    | cut -d: -f1-4 | sort -u
}

# 记录见过的 WAN 前缀，保留最近 MAXSEEN 条
remember() {
    P="$1"
    [ -z "$P" ] && return 0
    touch "$SEEN" 2>/dev/null
    if ! grep -qxF "$P" "$SEEN" 2>/dev/null; then
        echo "$P" >> "$SEEN"
        N=$(wc -l < "$SEEN" 2>/dev/null)
        if [ "$N" -gt "$MAXSEEN" ]; then
            tail -n "$MAXSEEN" "$SEEN" > "$SEEN.new" 2>/dev/null && mv -f "$SEEN.new" "$SEEN"
        fi
    fi
}

# 从路由表里捞 WAN 用的 /64（固件重建 PDU 时会在 usb0/br0 上挂新前缀，
# 这些前缀可能从未被守护进程采样到，但确实被通告过，必须一并作废）
route_pfxs() {
    for T in main 181 200; do
        ip -6 route show table "$T" 2>/dev/null
    done | awk '/\/64/ && $1 ~ /^[23][0-9a-f][0-9a-f][0-9a-f]:/ {print $1}' | cut -d/ -f1 | cut -d: -f1-4 | sort -u
}

# 已作废前缀集合：见过的前缀（除当前）+ br0 上残留的旧前缀 + 路由表里的历史前缀，去重
# 数量由 SEEN 上限（MAXSEEN）间接约束，RA 长度可控（每前缀 32 字节，远小于 MTU 1280）
retired_pfxs() {
    P="$1"
    { cat "$SEEN" 2>/dev/null; lan_pfxs; route_pfxs; } \
    | awk '!seen[$0]++' | grep -vxF "$P"
}

# 回程路由修正：面板/拨号把 WAN 前缀写进了策略表 181(iif sipa_eth0) 和 200，
# 下一跳指向 usb0，导致从 WAN 回来的包到不了 LAN 客户端（表现为出得去、回不来）。
# 这里在当前 WAN 前缀上补一条 dev br0 的低 metric 路由，主表也补一条。
route_fix() {
    P="$1"
    [ -z "$P" ] && return 0
    for T in 181 200; do
        ip -6 route replace "$P::/64" dev "$LAN" metric 10 table "$T" 2>/dev/null
    done
    ip -6 route replace "$P::/64" dev "$LAN" metric 100 2>/dev/null
}

# 保留原配置里的 RDNSS 段（DNS 服务器），没有则留空
rndss_block() {
    [ -f "$CONF" ] || return 0
    awk '/^[ \t]*RDNSS/ {i=1} i==1 {print; if ($0 ~ /};/) exit}' "$CONF"
}

gen_conf() {
    P="$1"
    {
        echo "interface $LAN"
        echo "{"
        echo "	AdvSendAdvert on;"
        echo "	MinRtrAdvInterval 3;"
        echo "	MaxRtrAdvInterval 10;"
        echo "	AdvManagedFlag off;"
        echo "	AdvOtherConfigFlag on;"
        echo "	prefix $P::/64"
        echo "	{"
        echo "		AdvOnLink off;"
        echo "		AdvAutonomous on;"
        echo "		AdvValidLifetime 3600;"
        echo "		AdvPreferredLifetime 3600;"
        echo "		AdvRouterAddr off;"
        echo "	};"
        for X in $(retired_pfxs "$P"); do
            [ -z "$X" ] && continue
            echo "	prefix $X::/64"
            echo "	{"
            echo "		AdvOnLink on;"
            echo "		AdvAutonomous on;"
            echo "		AdvValidLifetime 0;"
            echo "		AdvPreferredLifetime 0;"
            echo "		AdvRouterAddr off;"
            echo "	};"
        done
        rndss_block
        echo "};"
    } > "$TMP"
}

check_once() {
    # radvd 未运行时不碰它的配置，等拨号/tethering 起来再说
    RPID=$(cat "$PIDF" 2>/dev/null)
    [ -z "$RPID" ] && return 1
    kill -0 "$RPID" 2>/dev/null || return 1
    P=$(wan_pfx)
    [ -z "$P" ] && return 1
    remember "$P"
    route_fix "$P"
    gen_conf "$P"
    A=$(md5sum "$TMP" 2>/dev/null | cut -d' ' -f1)
    B=$(md5sum "$CONF" 2>/dev/null | cut -d' ' -f1)
    if [ "$A" != "$B" ] && [ -n "$A" ]; then
        cp "$CONF" /tmp/radvd_conf.bak 2>/dev/null
        cp "$TMP" "$CONF"
        [ -n "$RPID" ] && kill -HUP "$RPID" 2>/dev/null
        log "reload: wan=$P retired=$(retired_pfxs "$P" | tr '\n' ' ')"
    fi
}

case "$1" in
    status)
        echo "wan_prefix=$(wan_pfx)"
        echo "lan_prefixes=$(lan_pfxs | tr '\n' ' ')"
        echo "seen_prefixes=$(cat $SEEN 2>/dev/null | tr '\n' ' ')"
        echo "retired=$(retired_pfxs "$(wan_pfx)" | tr '\n' ' ')"
        echo "conf=$(cat $CONF 2>/dev/null | grep -c prefix) prefix blocks"
        exit 0
        ;;
    once)
        check_once
        exit 0
        ;;
esac

log "start"
while true; do
    check_once
    sleep 20
done
