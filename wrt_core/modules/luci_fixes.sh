#!/usr/bin/env bash
# LuCI 展示、菜单和前端相关修正。

set_build_signature() {
    local file="$BUILD_DIR/feeds/luci/modules/luci-mod-status/htdocs/luci-static/resources/view/status/include/10_system.js"
    if [ -d "$(dirname "$file")" ] && [ -f $file ]; then
        sed -i "s/(\(luciversion || ''\))/(\1) + (' \/ build by ZqinKing')/g" "$file"
    fi
}

update_menu_location() {
    local samba4_path="$BUILD_DIR/feeds/luci/applications/luci-app-samba4/root/usr/share/luci/menu.d/luci-app-samba4.json"
    if [ -d "$(dirname "$samba4_path")" ] && [ -f "$samba4_path" ]; then
        sed -i 's/nas/services/g' "$samba4_path"
    fi

    local tailscale_path="$(get_custom_feed_worktree_dir)/luci-app-tailscale/root/usr/share/luci/menu.d/luci-app-tailscale.json"
    if [ -d "$(dirname "$tailscale_path")" ] && [ -f "$tailscale_path" ]; then
        sed -i 's/services/vpn/g' "$tailscale_path"
    fi
}


# 2026-12-29：按用户要求从京东云 IPQ60xx 固件中移除 LuCI「LED 配置」页面（插件）。
# 仅当设备 ini 声明 REMOVE_LED_CONFIG=1 时由 build.sh 导出、update.sh 调用。
# 上游 ImmortalWrt LuCI（OpenWrt 25.12）中该页面并非独立插件，而属于 luci-mod-system：
#   - 视图：htdocs/luci-static/resources/view/system/leds.js
#   - 触发器视图：htdocs/luci-static/resources/view/system/led-trigger/
#   - 菜单：root/usr/share/luci/menu.d/luci-mod-system.json 的 "admin/system/leds" 项
# 仅删文件会让菜单项点击 404，仅删菜单项则页面文件仍留在固件中，因此两者同时移除。
# 菜单项通过 awk 按大括号深度整块删除（只处理该键，不动其它菜单），并用 python3
# 校验修改后的 JSON 仍可解析；最终检查页面文件与菜单项均已消失，否则中止构建。
remove_led_config() {
    [ "${REMOVE_LED_CONFIG:-0}" = "1" ] || return 0

    local system_dir="$BUILD_DIR/feeds/luci/modules/luci-mod-system"
    local view_dir="$system_dir/htdocs/luci-static/resources/view/system"
    local menu_file="$system_dir/root/usr/share/luci/menu.d/luci-mod-system.json"
    local tmp_file

    if [ ! -d "$system_dir" ]; then
        echo "错误：未找到 luci-mod-system 源码目录，无法移除 LED 配置页面：$system_dir" >&2
        return 1
    fi

    if [ -f "$view_dir/leds.js" ]; then
        rm -f "$view_dir/leds.js"
    fi
    if [ -d "$view_dir/led-trigger" ]; then
        rm -rf "$view_dir/led-trigger"
    fi

    if [ ! -f "$menu_file" ]; then
        echo "错误：未找到 luci-mod-system 菜单文件，无法移除 LED 菜单项：$menu_file" >&2
        return 1
    fi

    if grep -qE "^[[:space:]]*\"admin/system/leds\"[[:space:]]*:" "$menu_file"; then
        tmp_file=$(mktemp)
        awk '
            BEGIN { skip = 0; depth = 0 }
            skip == 0 && $0 ~ /^[[:space:]]*"admin\/system\/leds"[[:space:]]*:/ { skip = 1 }
            skip == 1 {
                for (i = 1; i <= length($0); i++) {
                    c = substr($0, i, 1)
                    if (c == "{") depth++
                    else if (c == "}") depth--
                }
                if (depth <= 0) skip = 0
                next
            }
            { print }
        ' "$menu_file" > "$tmp_file"
        mv -f "$tmp_file" "$menu_file"
    fi

    if command -v python3 >/dev/null 2>&1; then
        if ! python3 -c 'import json, sys; json.load(open(sys.argv[1], encoding="utf-8"))' "$menu_file"; then
            echo "错误：移除 LED 菜单项后的 JSON 无法解析：$menu_file" >&2
            return 1
        fi
    fi

    if [ -e "$view_dir/leds.js" ] || [ -d "$view_dir/led-trigger" ] \
        || grep -qE "^[[:space:]]*\"admin/system/leds\"[[:space:]]*:" "$menu_file"; then
        echo "错误：LED 配置页面移除不完整（上游 LuCI 结构可能已变化）：$system_dir" >&2
        return 1
    fi

    echo "已移除 LuCI LED 配置页面：leds.js、led-trigger/ 与菜单项 admin/system/leds（$system_dir）。"
}


update_nginx_ubus_module() {
    local makefile_path="$BUILD_DIR/feeds/packages/net/nginx/Makefile"
    local source_date="2024-03-02"
    local source_version="564fa3e9c2b04ea298ea659b793480415da26415"
    local mirror_hash="92c9ab94d88a2fe8d7d1e8a15d15cfc4d529fdc357ed96d22b65d5da3dd24d7f"

    if [ -f "$makefile_path" ]; then
        sed -i "s/SOURCE_DATE:=2020-09-06/SOURCE_DATE:=$source_date/g" "$makefile_path"
        sed -i "s/SOURCE_VERSION:=b2d7260dcb428b2fb65540edb28d7538602b4a26/SOURCE_VERSION:=$source_version/g" "$makefile_path"
        sed -i "s/MIRROR_HASH:=515bb9d355ad80916f594046a45c190a68fb6554d6795a54ca15cab8bdd12fda/MIRROR_HASH:=$mirror_hash/g" "$makefile_path"
        echo "已更新 nginx-mod-ubus 模块的 SOURCE_DATE, SOURCE_VERSION 和 MIRROR_HASH。"
    else
        echo "错误：未找到 $makefile_path 文件，无法更新 nginx-mod-ubus 模块。" >&2
    fi
}
