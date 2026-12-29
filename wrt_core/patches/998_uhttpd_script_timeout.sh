#!/bin/sh
# 2026-12-30：放宽 uhttpd 的 CGI/Lua 脚本超时，修复 LuCI「软件包」页更新列表失败。
# 注入：wrt_core/modules/target_fixes.sh 安装到
#       package/base-files/files/etc/uci-defaults/998_uhttpd_script_timeout.sh，
#       固件首次启动时执行。
#
# 成因（已在京东云 IPQ60xx / LibWrt 25.12 实机复现）：
# - LuCI「软件包」页的「更新列表」按钮调用 /usr/libexec/package-manager-call update，
#   该脚本执行 `opkg update`，在脚本结束时一次性输出 JSON；
# - uhttpd 的 script_timeout 默认 60 秒（package/network/services/uhttpd/files/uhttpd.config），
#   超时后 uhttpd 以 HTTP 200、空响应体结束 CGI 请求；
# - 前端 fs.js 的 exec_direct(..., 'json') 对空响应执行 res.json()，抛出
#   "SyntaxError: Unexpected end of JSON input"，界面显示「失败 无法执行 opkg update 命令」；
# - SSH 下直接执行不经过 uhttpd，因此正常。
# 处理：把 uhttpd.main.script_timeout 放宽到 600 秒（opkg 5 个软件源串行下载在本机实测
#       约 2 分钟），并提交配置；脚本在固件首次启动的 uci-defaults 阶段执行，此时
#       uhttpd 尚未启动，无需 reload，开机后即按新超时运行。

if [ -f /etc/config/uhttpd ] && uci -q get uhttpd.main >/dev/null 2>&1; then
    uci -q set uhttpd.main.script_timeout=600
    uci -q commit uhttpd
fi

exit 0
