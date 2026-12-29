# 编译指南

本仓库用于按设备配置自动拉取 OpenWrt / ImmortalWrt / LiBwrt 源码、应用自定义补丁与软件包配置，并输出固件到 `firmware/` 目录。

## 1. 环境准备

推荐使用 Ubuntu LTS 或其他主流 Linux 发行版。OpenWrt 编译对磁盘空间、内存和文件系统大小写敏感性有要求，建议预留充足磁盘空间并在原生 Linux 文件系统中编译。

## 2. 安装编译依赖

```bash
sudo apt -y update
sudo apt -y full-upgrade
sudo apt install -y dos2unix libfuse-dev
sudo bash -c 'bash <(curl -sL https://build-scripts.immortalwrt.org/init_build_environment.sh)'
```

容器构建还需要已安装并可正常运行的 Docker。

## 3. 获取源码

```bash
git clone https://github.com/ZqinKing/wrt_release.git
cd wrt_release
```

## 4. 编译用法

### 交互式选择

直接运行脚本会列出当前 `wrt_core/compilecfg/*.ini` 与 `wrt_core/deconfig/*.config` 同时存在的设备配置，并提示选择构建模式：

```bash
./build.sh
```

### 直接指定设备

```bash
./build.sh <设备配置名> [debug|container|container_debug|config_preview]
```

构建模式说明：

| 模式 | 命令示例 | 说明 |
| --- | --- | --- |
| 默认 | `./build.sh x64_immwrt` | 拉取源码、应用配置、下载依赖并完整编译固件。 |
| `debug` | `./build.sh x64_immwrt debug` | 执行到 `make defconfig` 后停止，用于检查配置，不产出固件。 |
| `container` | `./build.sh x64_immwrt container` | 使用 Docker 容器执行完整构建，减少本机环境差异。 |
| `container_debug` | `./build.sh x64_immwrt container_debug` | 在 Docker 容器中执行 debug 流程并进入交互 shell。 |
| `config_preview` | `./build.sh x64_immwrt config_preview` | 只预览配置片段组合，不拉取源码、不写构建目录。 |

可通过环境变量临时追加或移除配置片段：

```bash
ADD_CONFIG_FRAGMENTS=docker_deps ./build.sh gemtek_w1701k_immwrt config_preview
REMOVE_CONFIG_FRAGMENTS=proxy ./build.sh x64_immwrt config_preview
```

GitHub Actions 的手动构建也提供 `add_fragments` 与 `remove_fragments` 输入项，语义与上述环境变量一致。

编译完成后，脚本会从 `<BUILD_DIR>/bin/targets/` 收集固件文件到仓库根目录的 `firmware/`。每次完整构建前会清理旧的目标固件文件，`firmware/Packages.manifest` 会被移除。X86_64 自 2026-12-26 起仅按白名单收集 squashfs efi 合并镜像与 `*.manifest`，不收集/不上传 EXT4 镜像、内核文件与 rootfs 归档（见后文「X86_64 产物裁剪」）。

## 5. 支持设备

设备配置名来自 `wrt_core/compilecfg/` 和 `wrt_core/deconfig/` 中同名文件。当前支持：

| 厂商 / 平台 | 设备 | 配置名 |
| --- | --- | --- |
| 京东云 | 雅典娜(02)、亚瑟(01)、太乙(07)、AX5(JDC版) | `jdcloud_ipq60xx_immwrt` |
| 京东云 | 雅典娜(02)、亚瑟(01)、太乙(07)、AX5(JDC版) - LiBwrt | `jdcloud_ipq60xx_libwrt` |
| 京东云 | 百里 / AX6000 | `jdcloud_ax6000_immwrt` |
| 阿里云 | AP8220 | `aliyun_ap8220_immwrt` |
| 阿里云 | AP8220 - LiBwrt | `aliyun_ap8220_libwrt` |
| Linksys | MX4200v1、MX4200v2、MX4300 | `linksys_mx4x00_libwrt` |
| Link | NN6000v2 | `link_nn6000v2_immwrt` |
| 奇虎 | 360v6 | `qihoo_360v6_immwrt` |
| 红米 | AX5 | `redmi_ax5_immwrt` |
| 红米 | AX6 | `redmi_ax6_immwrt` |
| 红米 | AX6 - LiBwrt | `redmi_ax6_libwrt` |
| 红米 | AX6000 | `redmi_ax6000_immwrt21` |
| CMCC（中国移动） | RAX3000M | `cmcc_rax3000m_immwrt` |
| 斐讯 | N1 | `n1_immwrt` |
| 兆能 | M2 | `zn_m2_immwrt` |
| 兆能 | M2 - LiBwrt | `zn_m2_libwrt` |
| Gemtek | W1701K | `gemtek_w1701k_immwrt` |
| SuperGateway | S20M | `supergateway_s20m_immwrt` |
| Nokia | XG-040G-MD UBI | `nokia_040g_immwrt` |
| x86 | X64 | `x64_immwrt` |

示例：

```bash
./build.sh jdcloud_ipq60xx_immwrt
./build.sh aliyun_ap8220_libwrt
./build.sh redmi_ax6_libwrt container
```

## 6. 配置来源

每个设备由两类文件共同定义：

- `wrt_core/compilecfg/<设备配置名>.ini`：定义源码仓库、分支、构建目录、默认配置片段、可选提交哈希和容器 SDK 镜像。
- `wrt_core/deconfig/<设备配置名>.config`：定义 OpenWrt 目标平台、设备和软件包配置。

不同设备会使用不同上游源码，例如 `VIKINGYFY/immortalwrt`、`immortalwrt/immortalwrt`、`LiBwrt/openwrt-6.x`、`padavanonly/immortalwrt-mt798x` 或本仓库维护的特定分支。`BUILD_TARGET_SDK` 未配置时，容器构建默认使用 `immortalwrt/sdk:openwrt-25.12`。

构建时会按顺序组合配置：

1. 设备专用 `.config`
2. `compile_base.config`
3. `wrt_core/deconfig/fragments/<name>.config` 中的有效配置片段

默认片段由 `compilecfg/*.ini` 的 `CONFIG_FRAGMENTS` 指定：

- 所有设备默认加载 `proxy` 片段；2026-11-07 起该片段不再选择任何软件包（Passwall 已移除），保留文件是因为设备 `compilecfg` 仍列出该片段。
- X86_64（`x64_immwrt`）额外加载 `apk` 片段：覆盖 `compile_base.config` 的 `CONFIG_USE_APK=n` 为 `CONFIG_USE_APK=y`，并关闭本地/第三方 feed 的 APK 源（详见后文 X86_64 说明）。
- IPQ60xx / IPQ807x 设备默认额外包含 `nss`。
- 只有已显式选择 Dockerman 或明确适合运行 Docker 的设备默认包含 `docker_deps`，用于预置手动安装 Docker 所需的运行依赖，避免 NAND 空间紧张或无 USB 设备被默认加入 Docker 依赖。

`ADD_CONFIG_FRAGMENTS` 会在默认片段后追加，`REMOVE_CONFIG_FRAGMENTS` 会从最终片段中移除对应配置片段。移除只表示“不追加这个 fragment”，不会反向修改设备 `.config` 或 `compile_base.config` 中已经写明的配置。

### 默认主题与 Wi-Fi 名称（2026-11-07 起）

- 默认 LuCI 主题：2026-12-29 起按设备 ini 的 `THEME_SET` 决定——`build.sh` 读取并导出该键（未声明时 `wrt_core/update.sh` 默认 `argon`），`fix_default_set()` 把 LuCI 默认主题依赖 `luci-theme-bootstrap` 替换为 `luci-theme-$THEME_SET`，`install_default_settings()` 另注入 `997_default_theme.sh`（运行在主题包 `30-*` 注册脚本之后）把 `luci.main.mediaurlbase` 固定为 `/luci-static/$THEME_SET`。**未声明 `THEME_SET` 的设备仍为 Argon**（`jdcloud_ipq60xx_immwrt` / `jdcloud_ipq60xx_libwrt` 在 ini 中声明 `THEME_SET=maofan`，默认主题为 MaoFan，详见「京东云 IPQ60xx 定制」）；主题包 `luci-theme-argon`（3.2.3-20261222）与配置兼容包 `luci-app-argon-config`（3.0.0-20261016）由 `custom_feed` 从 `kenzok8/openwrt-packages` 顶层目录同步（同步后会移除主题内嵌的 `compat/luci-app-argon-config` 兼容目录以避免重名），在全部设备上保留安装，可手动切换。`feed_source_fixes.sh` 的 `remove_unwanted_packages()` 会在 feeds install 前删除 ImmortalWrt `luci` feed 自带的同名 `themes/luci-theme-argon`（2.4.3）与 `applications/luci-app-argon-config`，避免其覆盖 custom_feed 中的 3.2.3 版本。构建时还会应用 `wrt_core/patches/argon-login-brand-font.patch`：把 `login-brand-font` 统一为 `var(--font-family-brand)`，并将登录页 `.brand-text` 字号由 `1.25rem` 放大至 `1.875rem`（约 30px），同时同步更新重编译后的 `base.css` 与 `cascade.css` 资源哈希，使登录页浅色模式与后台品牌字体一致使用 TypoGraphica；后台 `.brand` 字号与登录页其它元素不受影响。
- Wi-Fi 名称不再按机型命名：LibWrt 固件为 `LibWrt`（2.4G）/ `LibWrt_5G`（5G），其余（ImmortalWrt 系）固件为 `Immortalwrt` / `Immortalwrt_5G`。前缀由 `build.sh` 依据设备配置名判定，编译期注入 `wrt_core/patches/992_set-wifi-uci.sh`。
- 共享配置 `compile_base.config` 补充了 USB 核心与 USB 网络内核模块（`kmod-usb-core`、`kmod-usb3`、`kmod-usb-net` 及若干 `kmod-usb-net-*`）。

### 默认 DNS 配置与 X86_64 差异（2026-11-09 起）

- AdGuard Home（**所有设备**）：`wrt_core/modules/service_fixes.sh` 的 `update_adguardhome()` 在克隆源码后用 `wrt_core/patches/AdGuardHome.yaml` 同时覆盖默认配置与恢复模板——黑名单只保留海哥的清单、anti-AD、刘淳的清单 3 条；上游 DNS 为 `114.114.114.114` 与 `223.5.5.5`；启用 DNSSEC；DNS 缓存 `4194304`，覆盖最小 / 最大 TTL 为 `120` / `7200`；其余字段保持上游默认。`luci-app-adguardhome` 的默认配置 `AdGuardHome.AdGuardHome.redirect` 为 `redirect`（53 端口劫持，启用后由 init 生成 nft 表 `inet AdGuardHome`，覆盖 IPv4/IPv6 的 UDP/TCP 53），`enabled` 仍为 `0` 不默认启用。；2026-12-25 起 `user_rules` 自定义过滤规则全部清空（`root/etc/AdGuardHome.yaml` 与 `root/usr/share/AdGuardHome/AdGuardHome_template.yaml` 同步），仅保留 3 条订阅黑名单。
- SmartDNS（**所有设备**）：`wrt_core/patches/993_default_settings.sh` 作为 uci-defaults 注入，本地端口 `6053`、不自动设置 Dnsmasq，并写入 6 个 `udp` 上游（114DNS / 阿里 / 腾讯 / 谷歌 / 字节跳动 / Cloudflare）；其它项保持原预设。同一脚本还会幂等地为 `dhcp.lan.dhcp_option` 写入 `6,$LAN_IP`（`LAN_IP` 取自 `network.lan.ipaddr`，支持自定义 `lan_ip`），确保 LAN DHCPv4 始终下发 Router 自身作为 DNS。
- X86_64 专属：`x64_immwrt.ini` 自 2026-12-24 起将源码分支由 `v24.10.7` 发布标签切换为 ImmortalWrt `openwrt-25.12` 分支（Linux 6.12 内核）；`x64_immwrt.config` 移除该分支已不存在的 `ntfs3-mount` / `sgdisk` / `xz-utils`，改用 `kmod-fs-ntfs3` 保留 NTFS3 读写支持，Mwan3 使用 25.12 feed 自带版本（`mwan3` 2.12.0 + `luci-app-mwan3` 25.12）；X64 通过 `wrt_core/deconfig/fragments/apk.config`（`CONFIG_FRAGMENTS=proxy,apk`）跟随 ImmortalWrt 25.12 默认启用 APK 包管理器（覆盖 `compile_base.config` 中的 `CONFIG_USE_APK=n`），并关闭 `custom_feed` / `openwrt_bandix` / `luci_app_bandix` 三个本地/第三方 feed 源，由 base-files 生成仅含官方 feed（core / base / luci / packages / routing / telephony）的 `25.12-SNAPSHOT` APK 源 `/etc/apk/repositories.d/distfeeds.list`；`service_fixes.sh` 的 `install_opkg_distfeeds()` 对 X64 直接跳过，不再注入 emortal 的 opkg distfeeds（25.12 官方源只发布 `packages.adb`，opkg 请求 `Packages.gz` 必然 404）。`x64_immwrt.config` 移除 `luci-app-dockerman` 并新增 `luci-app-wechatpush`、`nlbwmon` / `luci-app-nlbwmon`；`x64_immwrt.ini` 移除 `docker_deps` 片段，并通过 `ARGON_ONLINE_WALLPAPER=bing` 在 uci-defaults 中把 Argon 在线壁纸设为 Bing（其它设备为内建 `none`）；`wrt_core/patches/mwan3.config` 清空 Mwan3 默认接口 / 成员 / 策略，仅保留 `globals` 与规则段。
- X86_64 补充（2026-11-09 晚，2026-11-10 修订）：`x64_immwrt.ini` 新增 `X64_DEVICE_DEFAULTS=1` 开关，`target_fixes.sh` 的 `apply_x64_device_defaults()` 据此注入 `patches/tempinfo_x86`（修复「架构信息」页不显示 CPU 温度）与 `patches/994_x64_firewall.sh`（`firewall.@defaults[0]` 的入站 / 出站 / 转发改为 `ACCEPT`、流量卸载设为软件）；另在编译期把 Turboacc 出厂 `hw_flow` 从 `1` 固化为 `0`，并在首次启动脚本中同步改写 `turboacc.config.hw_flow=0`，因为 `luci-app-turboacc` 的 init 脚本每次开机都会按该值重写防火墙卸载字段。插件方面保留 `luci-app-wol` 并预装 `etherwake` 与 `wakeonlan` 两个唤醒核心程序（2026-12-25 新增 `/usr/bin/wakeonlan`）、显式选中 `autocore` 与 `kmod-hwmon-coretemp`；按要求移除 `luci-app-istorex` 及其生态残留（`quickstart` / `luci-app-quickstart` / `luci-i18n-quickstart-zh-cn`，连同「网络导向」与「NAS」运行时菜单入口），X64 回到未加 iStoreX 之前的状态；其余近期功能配置保持不变。
- X86_64 IPv6 与 bandix（2026-12-25）：保持 `995_x64_ipv6_network.sh` 的 IPv6 relay + ndproxy 配置不变，也不修改 TurboACC 默认值；`target_fixes.sh` 的 `apply_x64_device_defaults()` 将 `wrt_core/patches/bandix-v6prefix.hotplug` 安装为 `/etc/hotplug.d/iface/90-bandix-v6prefix`。该 hotplug 仅在 `wan6` 的 `ifup` / `ifupdate` 时通过 `ubus` + `jsonfilter` 取 WAN `l3_device` 的第一个 `/64` GUA，截取前 64 位前缀并结合 `br-lan` MAC 派生 EUI-64 后缀，以 `nodad noprefixroute` 挂载全局地址到 `br-lan`（不改 UCI、不添加路由、不删除非本脚本添加的地址，取不到 `/64` GUA 时安静退出），使 bandix 能识别客户端全局 IPv6 子网并正确统计流量。2026-12-25 修订：① 清理旧地址不再依赖 `/tmp/bandix-v6prefix.addr`（该文件可能为空或丢失，旧实现会在前缀变化后不断累积历史前缀地址），改为扫描 `br-lan` 上「scope global + /64 + nodad + noprefixroute + IID 等于本脚本 EUI-64」的地址；② 顺序改为「先确保当前前缀地址存在，再删除旧前缀地址」，避免 bandix 每 30 秒采样落在没有全局地址的空窗；③ PD 兼容：若 `br-lan` 已存在非本脚本生成的全局 `/64` 地址（例如将来 WAN6 拿到 PD 后由 netifd/odhcpd 分配给 LAN），只清理本脚本遗留地址并退出，bandix 直接使用真实 LAN 前缀，不再叠加 WAN 口前缀；④ `ifdown` 删除本脚本生成的全部地址；⑤ 地址比较统一规范化（展开 `::`、小写、去前导零），修复 `0204:` 与 `204:` 文本差异导致「地址已存在」判断失败、状态文件写不进去的问题。2026-12-26 修订：⑥ 同一 hotplug 增加 nlbwmon 的 IPv6 本地网段同步——算出（或 PD 模式下检测到）当前 LAN /64 后，把规范化后的 `<前缀>::/64` 写入 `nlbwmon.@nlbwmon[0].local_network`：先对列表中所有含 `:` 的旧 IPv6 项执行 `uci del_list`，再 `uci add_list` 新值；仅列表变化时 `uci commit nlbwmon` 并重启 nlbwmon（nlbwmon 退出时落盘、启动时恢复数据库，重启不丢历史统计），列表未变化时不写 UCI 也不重启（幂等）；`ifdown` 时移除该 IPv6 项。这样 nlbwmon 的 `-s` 本地网段覆盖 LAN 的 IPv6 前缀，IPv6 流量可被正常计入；由于 fw4 生成的 flowtable 默认带 `counter` 标志而内核 6.12 软件卸载路径逐包调用 `nf_ct_acct_update`，保留 TurboACC 软件流量卸载时 IPv4/IPv6 统计仍与 bandix 一致（实测卸载开启下 IPv4 32.88MB 下载 nlbw +38.85MB / bandix +38.76MB，IPv6 41.10MB 下载 nlbw +42.72MB / bandix 同步增长）。
- MaoFan（猫点饭）主题（2026-12-26 新增源，2026-12-29 起在京东云 IPQ60xx 预装并设为默认）：`custom_feed.sh` 从 `huladabang/luci-theme-maofan`（`main` 分支）按 `packages/<包名>` 稀疏同步 4 个包——`luci-theme-maofan`、`luci-app-maofan`、`maofan-data`、`maofan-stun`（`sync_sparse_packages_to_feed_dir` 按目录 basename 落点），`required_feed_dirs` 增加这四个目录校验。当前仅 `jdcloud_ipq60xx_immwrt.config` 与 `jdcloud_ipq60xx_libwrt.config` 选中这四个包，并在对应 ini 中声明 `THEME_SET=maofan` 设为默认主题；`x64_immwrt.config` 不选中，固件不包含 MaoFan。注意 `luci-app-maofan` 的 `menu.d` 会把 `admin/dashboard` 指向 `maofan/overview`；主题自带的 `30-luci-theme-maofan` 只登记 `luci.themes.Maofan` 不改 `luci.main.mediaurlbase`，且按字典序先于 Argon 的 `30_luci-theme-argon` 执行，因此默认主题由 `997_default_theme.sh` 完成激活（见下条）。
- 京东云 IPQ60xx 定制（2026-12-29，`jdcloud_ipq60xx_immwrt` / `jdcloud_ipq60xx_libwrt`）：
  1. **移除 LuCI「LED 配置」页面**：ini 声明 `REMOVE_LED_CONFIG=1`，`luci_fixes.sh` 的 `remove_led_config()` 在构建期从 `feeds/luci/modules/luci-mod-system` 删除视图 `htdocs/luci-static/resources/view/system/leds.js`、`led-trigger/` 目录以及菜单文件 `root/usr/share/luci/menu.d/luci-mod-system.json` 中的 `admin/system/leds` 项（awk 按大括号深度整块删除，python3 校验 JSON，最终检查页面与菜单均已消失，否则中止构建）。仅影响声明该键的设备。
  2. **MaoFan 主题并设为默认**：设备配置选中 `luci-theme-maofan`、`luci-app-maofan`、`maofan-data`、`maofan-stun`；ini 声明 `THEME_SET=maofan` 替换 LuCI 默认主题依赖，`target_fixes.sh` 注入 `997_default_theme.sh`（晚于所有 `30*` 主题注册脚本执行）把 `luci.main.mediaurlbase` 设为 `/luci-static/maofan`，避免首次启动被 `30_luci-theme-argon` 改回 Argon。Argon 主题保留安装，可在界面手动切换。
  3. **SmartDNS UI 预装**：`compile_base.config` 已包含 `smartdns`、`smartdns-ui`、`luci-app-smartdns` 与 `luci-app-smartdns_INCLUDE_smartdns_ui=y`，设备配置无需重复选择；`993_default_settings.sh` 默认 `ui=1`、端口 `6053`、`enabled=0`（由用户自行启用）。
  4. **默认开启硬件流量卸载（全部 IPQ60xx 芯片设备）**：`build.sh` 按设备 `.config` 中 `CONFIG_TARGET_qualcommax_ipq60xx=y` 自动导出 `IPQ60XX_DEVICE_DEFAULTS=1`（覆盖 `jdcloud_ipq60xx_*`、`redmi_ax5_immwrt`、`qihoo_360v6_immwrt`、`link_nn6000v2_immwrt`、`zn_m2_immwrt`、`zn_m2_libwrt` 等全部 ipq60xx 设备，含 ImmortalWrt / LiBwrt 上游）；`apply_ipq60xx_device_defaults()` 注入 `996_ipq60xx_firewall.sh`，首次启动写入 `firewall.@defaults[0].flow_offloading=1` 与 `flow_offloading_hw=1`（ImmortalWrt LuCI 的 offloading_type 映射为「硬件流量卸载」）。
  5. **TurboACC 按推荐设置**：设备配置选中 `luci-app-turboacc`，`INCLUDE_BBR_CCA=y`、`INCLUDE_OFFLOADING=y`（依赖 `kmod-tcp-bbr` 与 `kmod-nft-offload`，上游均自动加载并默认设 `tcp_congestion_control=bbr`），`INCLUDE_SHORTCUT_FE` / `_CM` / `_DRV=n`、`INCLUDE_NFT_FULLCONE=n`（ImmortalWrt / LiBwrt 的 firewall4 已原生支持 fullcone，不需要 `kmod-nft-fullcone`）。编译期 `apply_ipq60xx_device_defaults()` 把出厂 `/etc/config/turboacc` 固化为 `sw_flow=1`、`hw_flow=1`（硬件流量卸载）、`sfe_flow=0`、`bbr_cca=1`、`fullcone_nat=1`（与 `996_ipq60xx_firewall.sh` 的运行期写入一致），因为 TurboACC 的 `/etc/init.d/turboacc`（`START=90`）每次开机都会按该配置重写 `firewall.@defaults[0]` 并设置拥塞控制；TurboACC 仅提供 `bbr_cca` 开关（`bbr` / `cubic` 二选一），界面不提供多种拥塞控制算法下拉选择。
- ddnsto 页面宽屏适配（2026-12-26，所有同步该插件的设备）：`custom_feed.sh` 新增 `fix_ddnsto_layout()`，同步 `luci-app-ddnsto` 后把前端 `root/www/luci-static/ddnsto/index.js`（React + Shadow DOM 打包产物）内联 CSS 的 `.max-w-5xl{max-width:var(--container-5xl)}`（`--container-5xl: 64rem`，即 1024px；主容器类 `max-w-5xl mx-auto px-6 py-8`）改为 `.max-w-5xl{max-width:none}`，解决大屏下内容居中、两侧留白、看起来被缩放的问题；已是 `none` 时跳过，`index.js` 缺失或未找到预期规则（上游改版）时报错中止构建，避免静默漏修。
- uhttpd 脚本超时修复（2026-12-30，所有设备）：`target_fixes.sh` 的 `install_default_settings()` 注入 `998_uhttpd_script_timeout.sh`，固件首次启动时把 `uhttpd.main.script_timeout` 从上游默认的 60 秒放宽到 600 秒。原因：LuCI「软件包」页的「更新列表」经 `/cgi-bin/cgi-exec` 执行 `/usr/libexec/package-manager-call update`（即 `opkg update`），5 个软件源串行下载在京东云 IPQ60xx / LibWrt 25.12 实测约 2 分钟；超过 60 秒时 uhttpd 以 HTTP 200、空响应体终止 CGI 请求，前端 `fs.js` 的 `exec_direct(..., 'json')` 对空串调用 `res.json()` 抛出 `SyntaxError: Unexpected end of JSON input`，界面报「无法执行 opkg update 命令」；SSH 直接执行不经过 uhttpd，因此正常。已实机验证：放宽到 600 秒后同一请求 123 秒返回 `{"code":0,...}` 完整 JSON。
- X86_64 产物裁剪（2026-12-26）：构建不生成、也不收集/上传 EXT4 镜像、内核文件与 rootfs 根文件系统。① `x64_immwrt.config` 的 Image Options 写入 `# CONFIG_TARGET_ROOTFS_EXT4FS is not set`（不再产出 `*-ext4-combined(-efi).img.gz`、`*-ext4-rootfs*.img.gz`）与 `# CONFIG_TARGET_ROOTFS_TARGZ is not set`（不再产出 `*-rootfs.tar.gz`、`*-targz-rootfs.tar.gz`），并保留 `CONFIG_TARGET_ROOTFS_SQUASHFS=y`；② `target_fixes.sh` 的 `apply_x64_device_defaults()` 删除 `target/linux/x86/image/Makefile` 中 `Device/Default` 的 `KERNEL_INSTALL := 1`（保留 `KERNEL := kernel-bin`，镜像构建仍正常），使 `*-kernel.bin` 不再安装到 `bin/targets`；③ `build.sh` 对 `x64*` 设备仅按白名单把 `*.manifest` 与 `*efi.img.gz`（排除 `*ext4*`）收集到 `firmware/`，其余设备逻辑不变。X64 Release 固件产物为 `*-squashfs-combined-efi.img.gz`、`*.manifest` 与 kmods 归档。

## 7. 三方插件

三方插件主要通过 feeds 机制加入，其中 small-package 源自：

```text
https://github.com/kenzok8/small-package.git
```

相关增删和同步逻辑位于 `wrt_core/update.sh` 编排的 `wrt_core/modules/` 静态阶段。配置片段只选择 Kconfig，不负责 clone 仓库、修改 feeds 或安装 feeds。

## 8. 项目结构说明

- `build.sh`：主编译入口，负责设备选择、模式选择、配置组合、容器构建和固件收集。
- `firmware/`：完整构建后的固件输出目录，由脚本自动创建和刷新。
- `wrt_core/build_container.sh`：容器内构建入口。
- `wrt_core/update.sh`：源码更新、feeds 调整、软件包同步和补丁应用主流程。
- `wrt_core/pre_clone_action.sh`：GitHub Actions 预克隆辅助脚本。
- `wrt_core/compilecfg/`：设备构建元信息 `.ini`。
- `wrt_core/deconfig/`：设备和共享默认配置 `.config`。
- `wrt_core/deconfig/fragments/`：可组合配置片段。
- `wrt_core/modules/`：模块化脚本，包括仓库准备、网络重试、feeds/custom_feed、源码修正、LuCI 修正、服务修正、验证、Docker、CUPS 等静态职责模块（CUPS、PBR 相关修正随插件精简已停用调用）。
- `wrt_core/patches/`：补丁、默认设置、Wi-Fi 初始化、NSS 诊断、PBR 规则和其他构建时注入文件（PBR 规则文件随插件精简已不再注入）。

## 9. OAF（应用过滤）功能说明

2026-11-07 起，固件默认启用 OAF（应用过滤）功能。OAF 驱动可能对网络栈产生影响，启用前请确认能够接受该影响。

构建时 `wrt_core/modules/feed_source_fixes.sh` 的 `enable_oaf_by_default()` 会把 `appfilter.init` 中 `appfilter` / `macfilter` / `record` 的 `option enable` 显式校正为 `1`，并让 `ensure_default_configs` 正常生成默认配置；`wrt_core/update.sh` 已不再调用原先的禁用逻辑。

如需关闭，可在 LuCI 中停用对应功能，或通过 `uci` 把 `fwx` 下相关 `enable` 项设为 `0` 并提交后重启 appfilter 服务。
