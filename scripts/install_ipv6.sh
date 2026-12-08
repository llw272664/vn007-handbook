#!/bin/sh
# 安装 ipv6_fix 自启（可重复执行）
R=/home/vn007
mount -o remount,rw / 2>/dev/null
cp -f $R/ipv6_fix-init /etc/init.d/ipv6_fix-init
chmod +x /etc/init.d/ipv6_fix-init /home/vn007/ipv6_fix.sh
ln -sf ../init.d/ipv6_fix-init /etc/rc3.d/S97ipv6_fix-init
ln -sf ../init.d/ipv6_fix-init /etc/rc5.d/S97ipv6_fix-init
sync
mount -o remount,ro /
echo "--- installed ---"
ls -l /etc/init.d/ipv6_fix-init /etc/rc3.d/S97ipv6_fix-init /etc/rc5.d/S97ipv6_fix-init 2>&1
