#!/bin/sh
R=/home/vn007
mount -o remount,rw / 2>/dev/null
cp -f $R/vn007-init /etc/init.d/vn007-init
cp -f $R/sms_cs-init /etc/init.d/sms_cs-init
chmod +x /etc/init.d/vn007-init /etc/init.d/sms_cs-init
ln -sf ../init.d/vn007-init /etc/rc5.d/S98vn007-init
ln -sf ../init.d/sms_cs-init /etc/rc3.d/S99sms_cs-init
ln -sf ../init.d/sms_cs-init /etc/rc5.d/S99sms_cs-init
sync
mount -o remount,ro /
echo "--- installed ---"
ls -l /etc/init.d/vn007-init /etc/init.d/sms_cs-init /etc/rc5.d/S98vn007-init /etc/rc3.d/S99sms_cs-init /etc/rc5.d/S99sms_cs-init 2>&1
