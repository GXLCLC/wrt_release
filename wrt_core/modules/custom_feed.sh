#!/usr/bin/env bash
# custom_feed 同步、注册和路径辅助。

get_custom_feed_name() {
    printf '%s\n' "custom_feed"
}


get_custom_feed_source_dir() {
    # install 前本地 src-link 的源目录。
    printf '%s\n' "$BUILD_DIR/$(get_custom_feed_name)"
}


get_custom_feed_worktree_dir() {
    # feeds update 后生成的 feeds/custom_feed 工作树。
    printf '%s\n' "$BUILD_DIR/feeds/$(get_custom_feed_name)"
}


get_custom_feed_package_dir() {
    # feeds install 后生成的 package/feeds/custom_feed 目录。
    printf '%s\n' "$BUILD_DIR/package/feeds/$(get_custom_feed_name)"
}


sync_sparse_packages_to_feed_dir() {
    local repo_url="$1"
    local repo_branch="$2"
    local target_dir="$3"
    local repo_label="$4"
    shift 4

    local packages=("$@")
    local tmp_dir
    local missing_packages=()
    local clone_args=(clone --depth 1 --filter=blob:none --sparse)
    local pkg
    local target_pkg

    tmp_dir=$(mktemp -d)

    if [ -n "$repo_branch" ]; then
        clone_args+=(-b "$repo_branch")
    fi

    clone_args+=("$repo_url" "$tmp_dir")

    echo "正在从 $repo_label 稀疏同步指定目录..."
    if ! git_retry "${clone_args[@]}"; then
        echo "错误：从 $repo_url 拉取仓库骨架失败" >&2
        rm -rf "$tmp_dir"
        return 1
    fi

    if ! git_retry -C "$tmp_dir" sparse-checkout set "${packages[@]}"; then
        echo "错误：配置 $repo_label 稀疏检出目录失败" >&2
        rm -rf "$tmp_dir"
        return 1
    fi

    for pkg in "${packages[@]}"; do
        if [ -d "$tmp_dir/$pkg" ]; then
            # 2026-12-26：兼容仓库内嵌套路径（如 packages/<包名>），落点统一按目录名（basename）。
            target_pkg="$target_dir/$(basename "$pkg")"
            if ! mkdir -p "$(dirname "$target_pkg")" || ! rm -rf "$target_pkg" || ! mv "$tmp_dir/$pkg" "$target_pkg"; then
                echo "错误：无法将 $repo_label 的 $pkg 移动到 $target_pkg" >&2
                rm -rf "$tmp_dir"
                return 1
            fi
        else
            missing_packages+=("$pkg")
        fi
    done

    rm -rf "$tmp_dir"

    if [ ${#missing_packages[@]} -ne 0 ]; then
        printf '错误：%s 仓库缺少以下必要目录：\n' "$repo_label" >&2
        printf '  - %s\n' "${missing_packages[@]}" >&2
        return 1
    fi
}


sync_repo_root_package_to_feed_dir() {
    local repo_url="$1"
    local repo_branch="$2"
    local target_dir="$3"
    local repo_label="$4"
    local package_name="$5"
    local tmp_dir
    local clone_args=(clone --depth 1 --filter=blob:none)

    tmp_dir=$(mktemp -d)

    if [ -n "$repo_branch" ]; then
        clone_args+=(-b "$repo_branch")
    fi

    clone_args+=("$repo_url" "$tmp_dir")

    echo "正在从 $repo_label 同步单包仓库..."
    if ! git_retry "${clone_args[@]}"; then
        echo "错误：从 $repo_url 克隆 $repo_label 失败" >&2
        rm -rf "$tmp_dir"
        return 1
    fi

    if [ ! -f "$tmp_dir/Makefile" ]; then
        echo "错误：$repo_label 仓库根目录缺少 OpenWrt 软件包 Makefile" >&2
        rm -rf "$tmp_dir"
        return 1
    fi

    rm -rf "$tmp_dir/.git"
    rm -rf "$target_dir/$package_name"

    if ! mv "$tmp_dir" "$target_dir/$package_name"; then
        echo "错误：无法将 $repo_label 移动到 $target_dir/$package_name" >&2
        rm -rf "$tmp_dir"
        return 1
    fi
}


remove_nested_airoha_npu_package() {
    local package_dir="$1"
    local nested_package_dir="$package_dir/luci-app-airoha-npu"

    if [ -f "$package_dir/Makefile" ] && [ -f "$nested_package_dir/Makefile" ]; then
        if ! rm -rf "$nested_package_dir"; then
            return 1
        fi
        echo "已移除 luci-app-airoha-npu 的重复嵌套包目录：$nested_package_dir"
    fi
}


fix_emmc_health_luci_js_deps() {
    local package_dir="$1"
    local makefile_path="$package_dir/Makefile"

    if [ ! -f "$makefile_path" ]; then
        echo "错误：luci-app-emmc-health Makefile 不存在：$makefile_path" >&2
        return 1
    fi

    if grep -q "luci-js-deps" "$makefile_path"; then
        sed -i '/^[[:space:]]*DEPENDS:=/ s/[[:space:]]*+luci-js-deps//g' "$makefile_path"
        echo "已移除 luci-app-emmc-health 的 luci-js-deps 兼容性依赖。"
    fi
}


fix_airoha_npu_luci_mk() {
    local package_dir="$1"
    local makefile_path

    while IFS= read -r -d '' makefile_path; do
        if grep -qE '^[[:space:]]*include[[:space:]]+\.\./\.\./luci\.mk[[:space:]]*$' "$makefile_path"; then
            sed -i 's|^[[:space:]]*include[[:space:]]\+\.\./\.\./luci\.mk[[:space:]]*$|include $(TOPDIR)/feeds/luci/luci.mk|' "$makefile_path"
            echo "已修复 luci-app-airoha-npu 的 LuCI Makefile 引用：$makefile_path"
        fi
    done < <(find "$package_dir" -type f -name Makefile -print0)
}


fix_oaf_acl_conflict() {
    local custom_feed_dir="$1"
    local appfilter_dir="$custom_feed_dir/open-app-filter"
    local appfilter_acl="$appfilter_dir/files/luci-app-oaf.json"
    local renamed_acl="$appfilter_dir/files/appfilter.json"
    local appfilter_mk="$appfilter_dir/Makefile"
    local luci_oaf_acl="$custom_feed_dir/luci-app-oaf/root/usr/share/rpcd/acl.d/luci-app-oaf.json"

    if [ ! -f "$appfilter_acl" ] || [ ! -f "$luci_oaf_acl" ]; then
        return 0
    fi

    # 2026-12-25：appfilter 与 luci-app-oaf 都安装
    # /usr/share/rpcd/acl.d/luci-app-oaf.json，但两者内容不同（前者授权 fwx 的
    # UCI/ubus 访问，后者授权 appfilter 的 UCI 访问）。opkg 下会互相覆盖，
    # APK 下直接报 "trying to overwrite ... owned by appfilter" 导致构建失败。
    # 将 appfilter 的 ACL 文件改名为 appfilter.json 并同步 Makefile 安装路径，
    # rpcd 会加载 acl.d 下的全部 *.json，两份 ACL 可共存且权限不丢失。
    if ! mv -f "$appfilter_acl" "$renamed_acl"; then
        echo "错误：无法重命名 appfilter 的 ACL 文件：$appfilter_acl" >&2
        return 1
    fi

    if [ -f "$appfilter_mk" ] && grep -q '\./files/luci-app-oaf\.json' "$appfilter_mk"; then
        if ! sed -i 's#\./files/luci-app-oaf\.json#./files/appfilter.json#g' "$appfilter_mk"; then
            echo "错误：无法更新 appfilter Makefile 的 ACL 安装路径：$appfilter_mk" >&2
            return 1
        fi
    fi

    echo "已将 appfilter 的 ACL 文件重命名为 appfilter.json，避免与 luci-app-oaf 的同名 ACL 文件冲突。"
}


# 2026-12-26：修复 ddnsto LuCI 页面在大屏下未铺满（内容居中、两侧留白，看起来像被缩放）。
# luci-app-ddnsto/root/www/luci-static/ddnsto/index.js 是前端打包产物（React + Shadow DOM），
# 主容器「max-w-5xl mx-auto px-6 py-8」使用 Tailwind 类 max-w-5xl，内联 CSS 规则为
#   .max-w-5xl{max-width:var(--container-5xl)}   且 --container-5xl: 64rem（即 1024px）
# 构建期改为 .max-w-5xl{max-width:none}，让内容按可用宽度铺满。
# 文件缺失或规则不符（上游改版）时直接报错中止，避免静默漏修。
fix_ddnsto_layout() {
    local custom_feed_dir="$1"
    local ddnsto_js="$custom_feed_dir/luci-app-ddnsto/root/www/luci-static/ddnsto/index.js"
    local old_rule='.max-w-5xl{max-width:var(--container-5xl)}'
    local new_rule='.max-w-5xl{max-width:none}'

    if [ ! -f "$ddnsto_js" ]; then
        echo "错误：未找到 luci-app-ddnsto 前端 index.js：$ddnsto_js" >&2
        return 1
    fi

    if grep -qF "$old_rule" "$ddnsto_js"; then
        if ! sed -i 's/\.max-w-5xl{max-width:var(--container-5xl)}/.max-w-5xl{max-width:none}/g' "$ddnsto_js"; then
            echo "错误：无法替换 ddnsto 前端 max-w-5xl 规则：$ddnsto_js" >&2
            return 1
        fi
        echo "已修复 ddnsto 前端布局：.max-w-5xl 的 max-width 由 var(--container-5xl)（64rem/1024px）改为 none。"
    elif grep -qF "$new_rule" "$ddnsto_js"; then
        echo "ddnsto 前端布局已是 .max-w-5xl{max-width:none}，无需修改。"
    else
        echo "错误：ddnsto 前端 index.js 未找到预期的 $old_rule 规则，上游可能已更新：$ddnsto_js" >&2
        return 1
    fi
    return 0
}

register_local_feed_source() {
    local custom_feed_dir="$1"
    local feeds_path="$2"
    local feed_name
    feed_name=$(get_custom_feed_name)

    sed -i "/[[:space:]]$feed_name[[:space:]]/d" "$feeds_path"
    [ -z "$(tail -c 1 "$feeds_path")" ] || echo "" >>"$feeds_path"
    echo "src-link $feed_name $custom_feed_dir" >>"$feeds_path"
    echo "已将 $feed_name 作为本地源 (src-link) 添加到 $feeds_path"
}


install_custom_feed() {
    local feeds_path
    local fullconenat_nft_dir="$BUILD_DIR/package/network/utils/fullconenat-nft"
    local fullconenat_dir="$BUILD_DIR/package/network/utils/fullconenat"
    local custom_feed_dir
    local custom_feed_worktree_dir
    local custom_feed_name

    # 2026-11-07：DDNSTO 远程访问插件。已核实本仓库在用的第三方源
    # https://github.com/kenzok8/small-package.git 顶层已包含 ddnsto 与 luci-app-ddnsto，
    # 因此复用现有 small-package 源稀疏同步，不额外注册新的 feed。
    # luci-app-ddnsto 的 LUCI_DEPENDS 为 +ddnsto +block-mount，两个包需一并同步。
    # 2026-11-07：默认主题改为 Argon。
    # 2026-12-24：Argon 主题及配置插件改为从 kenzok8/openwrt-packages 仓库同步
    # （luci-theme-argon 3.2.3-20261222、luci-app-argon-config 兼容包），不再使用
    # jerrykuku 单包仓库，也不再列入 small-package 稀疏同步。
    # 2026-11-09：X86_64 新增微信推送 luci-app-wechatpush。
    # 已核实仓库在用的 https://github.com/kenzok8/small-package.git 顶层
    # 已有该包目录（Makefile 中 PKG_NAME:=luci-app-wechatpush），其 LUCI_DEPENDS 为
    # +iputils-arping +curl +jq +bash +luci-lua-runtime，故复用现有源稀疏同步，不额外注册 feed。
    local base_custom_feed_packages=(
        xray-core xray-plugin dns2tcp dns2socks haproxy hysteria \
        naiveproxy shadowsocks-rust sing-box v2ray-core v2ray-geodata geoview v2ray-plugin \
        tuic-client chinadns-ng ipt2socks tcping trojan-plus simple-obfs shadowsocksr-libev \
        v2dat ddns-go \
        luci-app-ddns-go taskd luci-lib-xterm luci-lib-taskd luci-app-store quickstart \
        luci-app-quickstart luci-app-istorex luci-app-cloudflarespeedtest netdata luci-app-netdata \
        lucky luci-app-lucky luci-app-openclash luci-app-homeproxy luci-app-amlogic \
        oaf open-app-filter luci-app-oaf easytier luci-app-easytier \
        msd_lite luci-app-msd_lite cups luci-app-cupsd \
        ddnsto luci-app-ddnsto \
        luci-app-wechatpush
    )
    # 2026-11-07：DDNSTO 两个目录加入安装后路径校验，确保稀疏同步生效后再继续编译。
    local required_feed_dirs=(
        cups tcping v2ray-geodata luci-lib-taskd luci-app-openclash
        luci-app-quickstart luci-app-store luci-app-homeproxy luci-app-mosdns geo2txt
        luci-app-passwall nikki luci-app-nikki mihomo-meta
        open-app-filter luci-app-oaf lucky luci-app-lucky luci-app-easytier
        luci-app-emmc-health luci-app-airoha-npu
        ddnsto luci-app-ddnsto luci-theme-argon luci-app-argon-config luci-app-turboacc luci-app-wechatpush
        luci-theme-maofan luci-app-maofan maofan-data maofan-stun
    )
    local custom_feed_sources=()
    local missing_feed_dirs=()
    local source_entry
    local repo_label
    local repo_url
    local repo_branch
    local repo_packages
    local repo_package_array=()

    if [ ! -d "$fullconenat_nft_dir" ]; then
        base_custom_feed_packages+=(fullconenat-nft)
    fi
    if [ ! -d "$fullconenat_dir" ]; then
        base_custom_feed_packages+=(fullconenat)
    fi

    # 统一从外部仓库同步指定包，避免分散维护 feeds.conf。
    custom_feed_sources=(
        "kenzok8/small-package|https://github.com/kenzok8/small-package.git||${base_custom_feed_packages[*]}"
        # 2026-12-24：Argon 主题与配置插件统一取自 kenzok8/openwrt-packages 顶层目录。
        "kenzok8/openwrt-packages|https://github.com/kenzok8/openwrt-packages.git|master|luci-theme-argon luci-app-argon-config"
        "sbwml/luci-app-mosdns|https://github.com/sbwml/luci-app-mosdns.git|v5|mosdns luci-app-mosdns geo2txt"
        "Openwrt-Passwall/openwrt-passwall|https://github.com/Openwrt-Passwall/openwrt-passwall.git|main|luci-app-passwall"
        "nikkinikki-org/OpenWrt-nikki|https://github.com/nikkinikki-org/OpenWrt-nikki.git|main|nikki luci-app-nikki mihomo-meta"
        # 2026-11-09：X86_64 的 Turboacc。已核实 immortalwrt/luci 未收录 luci-app-turboacc，
        # kenzok8/small-package 只有 other/lean/luci-app-turboacc（非顶层目录）；
        # 本仓库 luci 分支顶层即 luci-app-turboacc 包目录，可稀疏同步后直接落到 custom_feed 根。
        # 2026-12-29：京东云 IPQ60xx（immwrt / libwrt）配置也开始选中该包，按推荐设置启用。
        "chenmozhijin/turboacc|https://github.com/chenmozhijin/turboacc.git|luci|luci-app-turboacc"
        # 2026-12-26：按用户要求新增 MaoFan（猫点饭）主题与配套仪表盘套件。
        # 该仓库把源码包放在根目录 packages/ 下而非顶层包目录，故以 "packages/<包名>" 形式
        # 稀疏同步，由 sync_sparse_packages_to_feed_dir 按目录 basename 落到 custom_feed 根
        # （luci-theme-maofan / luci-app-maofan / maofan-data / maofan-stun）。
        # 2026-12-29：京东云 IPQ60xx（immwrt / libwrt）配置选中四个包并作为默认主题
        # （ini 中 THEME_SET=maofan）；x64_immwrt.config 不选中，仅保留源。
        "huladabang/luci-theme-maofan|https://github.com/huladabang/luci-theme-maofan.git|main|packages/luci-theme-maofan packages/luci-app-maofan packages/maofan-data packages/maofan-stun"
    )

    feeds_path=$(get_feeds_path)
    custom_feed_name=$(get_custom_feed_name)
    custom_feed_dir=$(get_custom_feed_source_dir)
    custom_feed_worktree_dir=$(get_custom_feed_worktree_dir)

    if [ -d "$custom_feed_dir" ]; then
        echo "清理旧的自定义 feed 目录..."
        rm -rf "$custom_feed_dir"
    fi
    mkdir -p "$custom_feed_dir"

    for source_entry in "${custom_feed_sources[@]}"; do
        IFS='|' read -r repo_label repo_url repo_branch repo_packages <<< "$source_entry"
        read -r -a repo_package_array <<< "$repo_packages"

        if ! sync_sparse_packages_to_feed_dir "$repo_url" "$repo_branch" "$custom_feed_dir" "$repo_label" "${repo_package_array[@]}"; then
            rm -rf "$custom_feed_dir"
            return 1
        fi
    done

    if ! sync_repo_root_package_to_feed_dir "https://github.com/adminchenyu/eMMC-Health.git" "main" "$custom_feed_dir" "adminchenyu/eMMC-Health" "luci-app-emmc-health"; then
        rm -rf "$custom_feed_dir"
        return 1
    fi

    # 2026-12-24：kenzok8/openwrt-packages 的 luci-theme-argon 同样内嵌
    # compat/luci-app-argon-config 兼容包，会与同源同步的顶层
    # luci-app-argon-config 同名导致 feed 中出现重复包名；
    # 这里移除主题内的嵌套副本，继续使用顶层同步的 luci-app-argon-config。
    if [ -d "$custom_feed_dir/luci-theme-argon/compat" ]; then
        if ! rm -rf "$custom_feed_dir/luci-theme-argon/compat"; then
            rm -rf "$custom_feed_dir"
            return 1
        fi
        echo "已移除 luci-theme-argon 内嵌的 compat 兼容包目录，避免与 luci-app-argon-config 重名。"
    fi

    # 2026-12-24：修复 Argon 登录页浅色模式品牌字体回退为无衬线体的问题，
    # 并将登录页品牌文字 .brand-text 的字号由 1.25rem 放大至 1.875rem（约 30px）。
    # 补丁将 less/theme.less 的 login-brand-font 统一为 var(--font-family-brand)、
    # 修改 less/sysauth.less 的字号，并同步更新 less@4.1.3 重新编译后的 base.css
    # 与 cascade.css 资源哈希；不修改后台 .brand 字号与登录图标尺寸。
    local argon_font_patch="$BASE_PATH/patches/argon-login-brand-font.patch"
    if [ ! -f "$argon_font_patch" ]; then
        echo "错误：未找到 Argon 登录页品牌字体补丁：$argon_font_patch" >&2
        rm -rf "$custom_feed_dir"
        return 1
    fi
    if ! (cd "$custom_feed_dir/luci-theme-argon" && patch --dry-run --batch --fuzz=0 -p1 < "$argon_font_patch" >/dev/null); then
        echo "错误：Argon 登录页品牌字体补丁无法应用，可能是上游主题源码已变化：$argon_font_patch" >&2
        rm -rf "$custom_feed_dir"
        return 1
    fi
    if ! (cd "$custom_feed_dir/luci-theme-argon" && patch --batch --fuzz=0 -p1 < "$argon_font_patch" >/dev/null); then
        echo "错误：应用 Argon 登录页品牌字体补丁失败：$argon_font_patch" >&2
        rm -rf "$custom_feed_dir"
        return 1
    fi
    echo "已应用 Argon 登录页品牌字体补丁（统一为 TypoGraphica，.brand-text 字号放大至 1.875rem）。"

    if ! sync_repo_root_package_to_feed_dir "https://github.com/rchen14b/luci-app-airoha-npu.git" "main" "$custom_feed_dir" "rchen14b/luci-app-airoha-npu" "luci-app-airoha-npu"; then
        rm -rf "$custom_feed_dir"
        return 1
    fi

    # 2026-12-22：AdGuardHome 改为仓库内置维护（已从 kenzok8/small-package 拉取到
    # wrt_core/packages 并本地修改配置与修复），构建时不再从上游同步覆盖。
    if [ ! -d "$BASE_PATH/packages/adguardhome" ] || [ ! -d "$BASE_PATH/packages/luci-app-adguardhome" ]; then
        echo "错误：缺少仓库内置的 AdGuardHome 包目录（wrt_core/packages）" >&2
        rm -rf "$custom_feed_dir"
        return 1
    fi
    cp -a "$BASE_PATH/packages/adguardhome" "$custom_feed_dir/"
    cp -a "$BASE_PATH/packages/luci-app-adguardhome" "$custom_feed_dir/"
    echo "已将仓库内置的 adguardhome / luci-app-adguardhome 注入 custom_feed。"

    if ! remove_nested_airoha_npu_package "$custom_feed_dir/luci-app-airoha-npu"; then
        rm -rf "$custom_feed_dir"
        return 1
    fi

    if ! fix_airoha_npu_luci_mk "$custom_feed_dir/luci-app-airoha-npu"; then
        rm -rf "$custom_feed_dir"
        return 1
    fi

    if ! fix_emmc_health_luci_js_deps "$custom_feed_dir/luci-app-emmc-health"; then
        rm -rf "$custom_feed_dir"
        return 1
    fi

    if ! fix_oaf_acl_conflict "$custom_feed_dir"; then
        rm -rf "$custom_feed_dir"
        return 1
    fi

    if ! fix_ddnsto_layout "$custom_feed_dir"; then
        rm -rf "$custom_feed_dir"
        return 1
    fi

    register_local_feed_source "$custom_feed_dir" "$feeds_path"

    echo "正在更新 $custom_feed_name 本地 feed 索引..."
    network_retry ./scripts/feeds update "$custom_feed_name"

    collect_missing_directories "$custom_feed_worktree_dir" required_feed_dirs missing_feed_dirs

    if [ ${#missing_feed_dirs[@]} -ne 0 ]; then
        printf '错误：%s 本地 feed 未生成以下仓库依赖路径：\n' "$custom_feed_name" >&2
        printf '  - %s\n' "${missing_feed_dirs[@]}" >&2
        return 1
    fi

    echo "$custom_feed_name 指定包处理完成并已成功加载到 feeds 体系中！"
}


collect_missing_directories() {
    local base_dir="$1"
    local -n required_dirs_ref="$2"
    local -n missing_dirs_ref="$3"
    local dir_name

    for dir_name in "${required_dirs_ref[@]}"; do
        if [ ! -d "$base_dir/$dir_name" ]; then
            missing_dirs_ref+=("${base_dir#$BUILD_DIR/}/$dir_name")
        fi
    done
}
