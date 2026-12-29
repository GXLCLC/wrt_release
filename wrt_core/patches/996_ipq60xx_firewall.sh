#!/bin/sh
# 2026-12-29：IPQ60xx 芯片专属默认设置（全部 qualcommax/ipq60xx 设备）。
# 注入：wrt_core/modules/target_fixes.sh 的 apply_ipq60xx_device_defaults() 安装到
#       package/base-files/files/etc/uci-defaults/996_ipq60xx_firewall.sh，固件首次启动时执行。
#
# 一、默认开启硬件流量卸载
#     依据 ImmortalWrt LuCI firewall zones.js 的 offloading_type 映射：
#       flow_offloading=='1' && flow_offloading_hw=='1' => 硬件流量卸载
#       flow_offloading=='1' && flow_offloading_hw=='0' => 软件流量卸载
#     上游 qualcommax/ipq60xx 的 firewall.config 默认 flow_offloading=0，
#     这里在首次启动时明确写入 flow_offloading=1、flow_offloading_hw=1。
#
# 二、与 TurboACC 出厂配置同步（TurboACC 推荐设置）
#     luci-app-turboacc 的 /etc/init.d/turboacc（START=90）每次开机都会按
#     /etc/config/turboacc 的 sw_flow / hw_flow / fullcone_nat / bbr_cca 重写
#     firewall.@defaults[0].flow_offloading / flow_offloading_hw / fullcone，
#     并设置 TCP 拥塞控制为 bbr（bbr_cca=1）或 cubic（bbr_cca=0）。
#     这里写入与编译期固化一致的出厂值：
#       sw_flow=1, hw_flow=1, sfe_flow=0, bbr_cca=1, fullcone_nat=1, fullcone6=0
#     未安装 TurboACC 的设备没有 /etc/config/turboacc，仅执行防火墙默认值部分。

[ -f /etc/config/firewall ] || exit 0

uci -q set 'firewall.@defaults[0].flow_offloading=1'
uci -q set 'firewall.@defaults[0].flow_offloading_hw=1'
uci -q commit firewall

if [ -f /etc/config/turboacc ]; then
    uci -q set 'turboacc.config.sw_flow=1'
    uci -q set 'turboacc.config.hw_flow=1'
    uci -q set 'turboacc.config.sfe_flow=0'
    uci -q set 'turboacc.config.bbr_cca=1'
    uci -q set 'turboacc.config.fullcone_nat=1'
    uci -q set 'turboacc.config.fullcone6=0'
    uci -q commit turboacc
fi

exit 0
