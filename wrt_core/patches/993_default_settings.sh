#!/bin/sh
# 2026-11-09：固件默认设置（适用于所有设备，不限于 X86_64）。
# 注入方式：wrt_core/modules/target_fixes.sh 的 install_default_settings() 把本脚本
#           安装到 package/base-files/files/etc/uci-defaults/，固件首次启动时执行；
#           编译期把占位符替换为 build.sh 导出的设备值。
#
# 一、SmartDNS（用户要求所有设备一致，未做要求的项保持原预设）
# 字段依据：pymumu/smartdns 的 UCI 定义（smartdns 段的 port / auto_set_dnsmasq / ui；
#           server 段的 name / ip / type）与 pymumu/smartdns 的 /etc/config/smartdns。
# 2026-12-22：按用户最新要求重新加入 luci-app-smartdns（LuCI 管理页面）并加入内置
#           smartdns-ui WebUI（ui=1）；smartdns 核心默认不启用，由用户自行在页面决定启用。
#
# 二、Argon 在线壁纸来源（仅 X86_64 为 bing，其余为 none 内建壁纸）
# 取值依据：上游 jerrykuku/luci-theme-argon（3.2.3）的 uci-defaults/30_luci-theme-argon
#           迁移逻辑 uci set 'argon.@global[0].online_wallpaper=bing'。
#
# 三、LAN DHCPv4 显式下发 DNS = 当前 LAN IP（option 6）
# 2026-12-23：dnsmasq 默认在未配置 option 6 时会下发自身地址，但旧租约 / 部分客户端
#           可能出现 IPv4 DNS 为空而绕过 AdGuardHome；这里始终显式写入
#           dhcp.lan.dhcp_option="6,$LAN_IP"，取值来自 network.lan.ipaddr，支持自定义
#           lan_ip（如 192.168.10.1），已存在 6, 项时不重复添加，保证幂等。

# --- SmartDNS：默认不启用核心服务（由用户自行决定），本地端口 6053，不勾选自动设置 Dnsmasq，启用内置 WebUI 插件 ---
if [ -f /etc/config/smartdns ]; then
    uci -q get 'smartdns.@smartdns[0]' >/dev/null || uci -q add smartdns smartdns >/dev/null
    uci -q set 'smartdns.@smartdns[0].enabled=0'
    uci -q set 'smartdns.@smartdns[0].port=6053'
    uci -q set 'smartdns.@smartdns[0].auto_set_dnsmasq=0'
    uci -q set 'smartdns.@smartdns[0].ui=1'

    # 清空原有上游服务器段，再按用户给出的 6 个 UDP 服务器重建。
    while uci -q get 'smartdns.@server[0]' >/dev/null; do
        uci -q delete 'smartdns.@server[0]' || break
    done

    add_udp_server() {
        uci -q add smartdns server >/dev/null
        uci -q set 'smartdns.@server[-1].enabled=1'
        uci -q set "smartdns.@server[-1].name=$1"
        uci -q set "smartdns.@server[-1].ip=$2"
        uci -q set 'smartdns.@server[-1].type=udp'
    }

    add_udp_server '114DNS' '114.114.114.114'
    add_udp_server '阿里' '223.5.5.5'
    add_udp_server '腾讯' '119.29.29.29'
    add_udp_server '谷歌' '8.8.8.8'
    add_udp_server '字节跳动' '180.184.1.1'
    add_udp_server 'Cloudflare' '1.1.1.1'

    uci -q commit smartdns
fi

# --- Argon 在线壁纸来源（占位符由编译期注入） ---
if [ -f /etc/config/argon ]; then
    uci -q get 'argon.@global[0]' >/dev/null || uci -q add argon global >/dev/null
    uci -q set 'argon.@global[0].online_wallpaper=@ARGON_ONLINE_WALLPAPER@'
    uci -q commit argon
fi

# --- LAN DHCPv4 显式下发 DNS = 当前 LAN IP ---
if [ -f /etc/config/dhcp ] && uci -q get dhcp.lan >/dev/null 2>&1; then
    LAN_IP="$(uci -q get network.lan.ipaddr 2>/dev/null | cut -d/ -f1)"
    if [ -n "$LAN_IP" ]; then
        DHCP_OPTS="$(uci -q get dhcp.lan.dhcp_option 2>/dev/null | tr ' ' '\n')"
        # 每项前补换行后匹配行首的 "6,"，避免 16, 之类误判；重复执行不重复添加。
        case "
$DHCP_OPTS
" in
            *"
6,"*)
                ;;
            *)
                uci -q add_list "dhcp.lan.dhcp_option=6,$LAN_IP"
                uci -q commit dhcp
                ;;
        esac
    fi
fi

exit 0
