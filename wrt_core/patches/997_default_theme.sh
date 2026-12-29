#!/bin/sh
# 2026-12-29：按设备 ini 的 THEME_SET 设置固件出厂默认 LuCI 主题。
# 注入：wrt_core/modules/target_fixes.sh 的 install_default_settings() 安装到
#       package/base-files/files/etc/uci-defaults/997_default_theme.sh，
#       编译期把 @THEME_MEDIAURLBASE@ 替换为 /luci-static/<THEME_SET>。
#
# 说明：
# - uci-defaults 按文件名字典序执行。主题包自带的注册脚本为 30-luci-theme-maofan
#   （'-'，先执行）与 30_luci-theme-argon（'_'，后执行），Argon 的脚本会在
#   luci.themes.Argon 未登记时把 luci.main.mediaurlbase 设为 /luci-static/argon；
#   MaoFan 的脚本只登记 luci.themes.Maofan，不修改 mediaurlbase。本脚本以 997 开头，
#   在全部 30* 脚本之后执行，把 mediaurlbase 固定为 THEME_SET 对应的主题目录。
# - 仅当主题静态目录 /www/luci-static/<主题> 存在时才写入，避免 mediaurlbase
#   指向不存在的主题导致界面异常；uci commit 后 LuCI 首次访问即使用该主题。

THEME_MEDIAURLBASE='@THEME_MEDIAURLBASE@'

[ -n "$THEME_MEDIAURLBASE" ] || exit 0
[ -d "/www${THEME_MEDIAURLBASE}" ] || exit 0
[ -f /etc/config/luci ] || exit 0

uci -q set "luci.main.mediaurlbase=${THEME_MEDIAURLBASE}"
uci -q commit luci

exit 0
