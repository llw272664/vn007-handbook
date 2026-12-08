# VN007+ 折腾手记

一台联通贴牌 5G CPE（展锐 UDX710 方案）的完整改造记录：短信转发到微信、5G 下收发短信、IPv6 打通、高级后台重装与存储预算。

所有结论都来自真机实测，包含大量失败尝试和最终的判定依据——不是"照抄就行"的教程，而是"为什么这样做"的排障笔记。

## 适用设备

| 项目 | 值 |
|---|---|
| 型号 | 联通 VN007+（OEM，公版为展锐 UDX710） |
| SoC | 紫光展锐 UDX710 |
| 系统 | udx710-module-pi（Yocto，内核 4.14.98） |
| 测试固件 | 1.12.8（build 20220309022107）、W22.30.4 |
| Modem | 5G_MODEM_20C_W22.01.3_P6 |
| 管理地址 | http://192.168.2.1（LAN 网段已改，出厂默认 `192.168.0.1`；`cgi.sh` 用 `VN007_HOST` 覆盖） |

> 同方案机型（UDX710 公版 CPE）大概率通用，但分区布局、CGI 命令号、短信落盘路径务必自行核对。

## 目录

| 章节 | 内容 |
|---|---|
| [01 设备与固件](docs/01-设备与固件.md) | 硬件、固件版本、分区布局、只读根文件系统 |
| [02 访问入口](docs/02-访问入口.md) | Web 超管、ADB 交互登录、CGI 接口全量命令号 |
| [03 短信子系统](docs/03-短信子系统.md) | sms_mgr 机制、落盘格式、短信开关、日志判读 |
| [04 5G 短信困局](docs/04-5G短信困局.md) | SA / NSA / LTE 与 CS 域、SMSoIP、VoLTE/IMS 的完整推演 |
| [05 短信转发到微信](docs/05-短信转发到微信.md) | 轮询落盘 → pushplus → 标已读，含自启设计 |
| [06 IPv6 排障](docs/06-IPv6排障.md) | 三层根因：旧前缀残留、策略路由指错网口、前缀轮换 |
| [07 高级后台与存储](docs/07-高级后台与存储.md) | udx710 面板、自启、存储预算与刷机取舍 |
| [08 脚本手册](docs/08-脚本手册.md) | 每个脚本干什么、怎么用、依赖什么 |
| [09 避坑清单](docs/09-避坑清单.md) | 踩过的坑与判据速查 |

## 快速上手

```sh
# 1. 打开 ADB（每次重启都要重开）
bash scripts/cgi.sh post 237 adbSwitch=1

# 2. 推送脚本（设备路径必须写 //，见 02 章）
adb connect 192.168.2.1:5555
adb push scripts/vn007.sh //home/vn007/vn007.sh
adb push scripts/vn007-init //home/vn007/vn007-init
# 另需 cacert.pem（可选，用于 pushplus HTTPS 证书校验；脚本无此文件会自动 --insecure）

# 3. 装自启
adb push scripts/reinstall.sh //home/vn007/reinstall.sh
adb shell "sh /home/vn007/reinstall.sh"
```

推送 token 通过环境变量传入，脚本里不留明文：

```sh
echo 'export PUSHPLUS_TOKEN=你的token' >> /etc/profile
```

## 三条最重要的结论

1. **5G SA 下收不到短信，不是固件不支持，是 VoLTE/IMS 没开。** `AT+CIREG` 返回 `2,0` 就是没注册 IMS；打开 VoLTE（CGI cmd 295，`volteSw=1`）后变 `2,1`，SA 下短信双向即通。
2. **短信承载要跟着制式自适应。** SA + IMS 注册走 `CGSMS=1`（SMSoIP）；LTE/NSA 走 `CGSMS=2`（CS 优先）。modem 每次重附着都会把 CGSMS 重置成 3，必须常驻校正。
3. **IPv6 打不开多半是"源地址选错"，不是没通。** 判据：同一台机器，绑定不同前缀的源地址分别 ping，一个通一个全丢，就是前缀问题；能出去但回不来，则查策略路由表把 WAN 前缀指到了哪个网口。

## 免责声明

- 本项目为个人折腾记录，涉及改系统分区、重装第三方面板、修改网络配置，**操作有变砖风险**，请自行评估。
- 刷机、改 `/etc`、装第三方面板可能影响保修与运营商合规，后果自负。
- 文中所有口令、Token、IMSI、手机号、公网 IP、设备序列号均已脱敏，替换为占位符或环境变量。

## 许可

MIT，见 [LICENSE](LICENSE)。
