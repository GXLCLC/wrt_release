#!/usr/bin/env bash

set -e

# 定位 wrt_core，兼容仓库根目录或上级目录调用。
if [ -d "wrt_core" ]; then
    WRT_CORE_PATH="wrt_core"
elif [ -d "../wrt_core" ]; then
    WRT_CORE_PATH="../wrt_core"
else
    echo "Error: wrt_core directory not found!"
    exit 1
fi

BASE_PATH=$(cd "$WRT_CORE_PATH" && pwd)

REPO_ROOT=$(cd "$BASE_PATH/.." && pwd)

Dev=$1
Build_Mod=$2

SUPPORTED_DEVS=()

# 只有 compilecfg 与 deconfig 同名成对存在的设备才可构建。
collect_supported_devs() {
    local ini_file
    local dev_key
    local IFS

    SUPPORTED_DEVS=()

    for ini_file in "$BASE_PATH"/compilecfg/*.ini; do
        [[ -f "$ini_file" ]] || continue

        dev_key=$(basename "$ini_file" .ini)
        if [[ -f "$BASE_PATH/deconfig/$dev_key.config" ]]; then
            SUPPORTED_DEVS+=("$dev_key")
        fi
    done

    if [[ ${#SUPPORTED_DEVS[@]} -eq 0 ]]; then
        return
    fi

    IFS=$'\n' SUPPORTED_DEVS=($(printf '%s\n' "${SUPPORTED_DEVS[@]}" | LC_ALL=C sort))
}

print_usage() {
    echo "Usage: $0 <device> [debug|container|container_debug|config_preview]"
    echo "       ./start.sh"
}

print_supported_devs() {
    local index

    echo "Supported devices:"
    for ((index = 0; index < ${#SUPPORTED_DEVS[@]}; index++)); do
        printf "  %d) %s\n" "$((index + 1))" "${SUPPORTED_DEVS[index]}"
    done
}

prompt_select_dev() {
    local input
    local selected_index

    while true; do
        print_supported_devs
        printf "Select device by number (q to quit): "

        if ! read -r input; then
            echo
            echo "Cancelled."
            exit 1
        fi

        if [[ "$input" =~ ^[[:space:]]*[qQ][[:space:]]*$ ]]; then
            echo "Cancelled."
            exit 1
        fi

        if [[ "$input" =~ ^[[:space:]]*([0-9]+)[[:space:]]*$ ]]; then
            selected_index=${BASH_REMATCH[1]}
            if ((selected_index >= 1 && selected_index <= ${#SUPPORTED_DEVS[@]})); then
                Dev=${SUPPORTED_DEVS[selected_index - 1]}
                return
            fi
        fi

        echo "Invalid selection. Please enter a number between 1 and ${#SUPPORTED_DEVS[@]}."
    done
}

prompt_select_build_mode() {
    local input

    while true; do
        echo "Build mode:"
        echo "  1) normal"
        echo "  2) debug"
        echo "  3) container"
        echo "  4) container_debug"
        echo "  5) config_preview"
        printf "Select build mode (1-5, q to quit): "

        if ! read -r input; then
            echo
            echo "Cancelled."
            exit 1
        fi

        if [[ "$input" =~ ^[[:space:]]*[qQ][[:space:]]*$ ]]; then
            echo "Cancelled."
            exit 1
        fi

        if [[ "$input" =~ ^[[:space:]]*1[[:space:]]*$ ]]; then
            Build_Mod=""
            return
        fi

        if [[ "$input" =~ ^[[:space:]]*2[[:space:]]*$ ]]; then
            Build_Mod="debug"
            return
        fi

        if [[ "$input" =~ ^[[:space:]]*3[[:space:]]*$ ]]; then
            Build_Mod="container"
            return
        fi

        if [[ "$input" =~ ^[[:space:]]*4[[:space:]]*$ ]]; then
            Build_Mod="container_debug"
            return
        fi

        if [[ "$input" =~ ^[[:space:]]*5[[:space:]]*$ ]]; then
            Build_Mod="config_preview"
            return
        fi

        echo "Invalid selection. Please enter 1, 2, 3, 4, or 5."
    done
}

is_interactive_terminal() {
    [[ -t 0 && -t 1 ]]
}

validate_build_mode() {
    case "$Build_Mod" in
        ""|debug|container|container_debug|config_preview)
            return 0
            ;;
        *)
            echo "Error: unsupported build mode: $Build_Mod" >&2
            print_usage >&2
            exit 1
            ;;
    esac
}

if [[ $# -eq 0 ]]; then
    collect_supported_devs

    if [[ ${#SUPPORTED_DEVS[@]} -eq 0 ]]; then
        echo "Error: no supported devices found."
        exit 1
    fi

    if ! is_interactive_terminal; then
        print_usage
        print_supported_devs
        exit 1
    fi

    prompt_select_dev

    if [[ -z $Build_Mod ]]; then
        prompt_select_build_mode
    fi
fi

CONFIG_FILE="$BASE_PATH/deconfig/$Dev.config"
INI_FILE="$BASE_PATH/compilecfg/$Dev.ini"

if [[ ! -f $CONFIG_FILE ]]; then
    echo "Config not found: $CONFIG_FILE"
    exit 1
fi

if [[ ! -f $INI_FILE ]]; then
    echo "INI file not found: $INI_FILE"
    exit 1
fi

validate_build_mode

read_ini_by_key() {
    local key=$1
    awk -F"=" -v key="$key" '$1 == key {print $2}' "$INI_FILE"
}

CONFIG_FRAGMENT_DIR="$BASE_PATH/deconfig/fragments"
DEFAULT_CONFIG_FRAGMENTS=()
ADD_CONFIG_FRAGMENT_LIST=()
REMOVE_CONFIG_FRAGMENT_LIST=()
EFFECTIVE_CONFIG_FRAGMENTS=()

parse_fragment_csv() {
    local csv=$1
    local output_array=$2
    local item
    local -n target_array="$output_array"

    target_array=()
    csv=${csv//[[:space:]]/}
    [[ -n $csv ]] || return 0

    IFS=',' read -r -a target_array <<< "$csv"
    for item in "${target_array[@]}"; do
        if [[ -z $item ]]; then
            echo "Error: empty config fragment name in '$csv'." >&2
            exit 1
        fi

        if [[ ! $item =~ ^[a-z0-9][a-z0-9_-]*$ ]]; then
            echo "Error: invalid config fragment name '$item'." >&2
            exit 1
        fi
    done
}

fragment_in_list() {
    local fragment=$1
    shift
    local item

    for item in "$@"; do
        [[ $item == "$fragment" ]] && return 0
    done

    return 1
}

append_unique_fragment() {
    local fragment=$1
    local output_array=$2
    local -n target_array="$output_array"

    fragment_in_list "$fragment" "${target_array[@]}" && return 0
    target_array+=("$fragment")
}

validate_enable_fragment() {
    local fragment=$1
    local fragment_path="$CONFIG_FRAGMENT_DIR/$fragment.config"

    if [[ ! -f $fragment_path ]]; then
        echo "Error: config fragment not found: $fragment_path" >&2
        exit 1
    fi
}

join_fragments() {
    local IFS=','
    echo "$*"
}

resolve_config_fragments() {
    local fragment
    local candidate_fragments=()

    parse_fragment_csv "$(read_ini_by_key "CONFIG_FRAGMENTS")" DEFAULT_CONFIG_FRAGMENTS
    parse_fragment_csv "${ADD_CONFIG_FRAGMENTS:-}" ADD_CONFIG_FRAGMENT_LIST
    parse_fragment_csv "${REMOVE_CONFIG_FRAGMENTS:-}" REMOVE_CONFIG_FRAGMENT_LIST

    for fragment in "${DEFAULT_CONFIG_FRAGMENTS[@]}" "${ADD_CONFIG_FRAGMENT_LIST[@]}" "${REMOVE_CONFIG_FRAGMENT_LIST[@]}"; do
        validate_enable_fragment "$fragment"
    done

    for fragment in "${DEFAULT_CONFIG_FRAGMENTS[@]}" "${ADD_CONFIG_FRAGMENT_LIST[@]}"; do
        append_unique_fragment "$fragment" candidate_fragments
    done

    EFFECTIVE_CONFIG_FRAGMENTS=()
    for fragment in "${candidate_fragments[@]}"; do
        if ! fragment_in_list "$fragment" "${REMOVE_CONFIG_FRAGMENT_LIST[@]}"; then
            EFFECTIVE_CONFIG_FRAGMENTS+=("$fragment")
        fi
    done

    for fragment in "${REMOVE_CONFIG_FRAGMENT_LIST[@]}"; do
        if [[ $fragment == "nss" ]]; then
            echo "Warning: removing platform fragment 'nss' is high risk." >&2
        fi
    done
}

print_config_fragment_summary() {
    echo "Config fragments:"
    echo "  Device: $Dev"
    echo "  Default fragments: $(join_fragments "${DEFAULT_CONFIG_FRAGMENTS[@]}")"
    echo "  Add fragments: $(join_fragments "${ADD_CONFIG_FRAGMENT_LIST[@]}")"
    echo "  Remove fragments: $(join_fragments "${REMOVE_CONFIG_FRAGMENT_LIST[@]}")"
    echo "  Effective fragments: $(join_fragments "${EFFECTIVE_CONFIG_FRAGMENTS[@]}")"
}

print_config_preview() {
    print_config_fragment_summary
    echo "Config assembly order:"
    echo "  1) $CONFIG_FILE"
    echo "  2) $BASE_PATH/deconfig/compile_base.config"

    local order=3
    local fragment
    for fragment in "${EFFECTIVE_CONFIG_FRAGMENTS[@]}"; do
        echo "  $order) $CONFIG_FRAGMENT_DIR/$fragment.config"
        order=$((order + 1))
    done

}

prepare_container_image() {
    local base_image=$1
    local image_name=$2
    local container_tmp_Dockerfile
    local container_default_user

    container_tmp_Dockerfile=$(mktemp Dockerfile.XXXXXX)

    cleanup_container_dockerfile() {
        rm -f "$container_tmp_Dockerfile"
    }

    trap cleanup_container_dockerfile RETURN

    docker pull "$base_image"
    container_default_user=$(docker run --rm "$base_image" whoami)
    cat > "$container_tmp_Dockerfile" <<EOF
FROM $base_image
USER root
RUN apt-get update && apt-get install -y sudo git jq build-essential cmake g++ clang bison flex libelf-dev libncurses5-dev python3-distutils zlib1g-dev python3 pkg-config libssl-dev
USER $container_default_user
RUN git config --global pull.rebase false
RUN git config --global advice.detachedHead false
CMD ["bash", "wrt_core/build_container.sh", "$image_name"]
EOF
    docker build -t "$image_name" -f "$container_tmp_Dockerfile" .
}

run_container_build() {
    local container_build_mod=$1
    local build_target_sdk
    local container_name

    build_target_sdk=$(read_ini_by_key "BUILD_TARGET_SDK")

    if [[ -z "$build_target_sdk" ]]; then
        echo "BUILD_TARGET_SDK not specified in $INI_FILE. Using default: openwrt-25.12"
        build_target_sdk="immortalwrt/sdk:openwrt-25.12"
    fi

    container_name="$(echo "$Dev" | tr '[:upper:]' '[:lower:]' | tr '/:' '-_')-build-container"

    prepare_container_image "$build_target_sdk" "$container_name"
    docker run --rm -it \
        -v "$REPO_ROOT":/build \
        -w /build \
        -e ADD_CONFIG_FRAGMENTS \
        -e REMOVE_CONFIG_FRAGMENTS \
        --shm-size=8g \
        --ipc=shareable \
        --ulimit nofile=65535:65535 \
        "$container_name" \
        bash wrt_core/build_container.sh "$Dev" "$container_build_mod"
}

# 2026-11-07：quickfile 已从固件移除，原先专为它删除 luci-light（uhttpd）依赖的
# remove_uhttpd_dependency 函数一并删除，LuCI 恢复默认的 uhttpd 依赖。

if [[ $Build_Mod == "container" ]]; then
    run_container_build ""
    exit 0
fi

if [[ $Build_Mod == "container_debug" ]]; then
    run_container_build "debug"
    exit 0
fi

apply_config() {
    local fragment

    \cp -f "$CONFIG_FILE" "$BASE_PATH/../$BUILD_DIR/.config"

    cat "$BASE_PATH/deconfig/compile_base.config" >> "$BASE_PATH/../$BUILD_DIR/.config"

    for fragment in "${EFFECTIVE_CONFIG_FRAGMENTS[@]}"; do
        cat "$CONFIG_FRAGMENT_DIR/$fragment.config" >> "$BASE_PATH/../$BUILD_DIR/.config"
    done

    # 2026-12-23：X64 支持按工作流输入覆盖 overlay 根分区大小（1G=1024MB、2G=2048MB）。
    if [[ $Dev == x64_immwrt && -n ${X64_OVERLAY_SIZE:-} ]]; then
        local overlay_partsize
        case "$X64_OVERLAY_SIZE" in
            1G) overlay_partsize=1024 ;;
            2G) overlay_partsize=2048 ;;
            *)
                echo "Error: invalid X64_OVERLAY_SIZE '$X64_OVERLAY_SIZE' (expected 1G or 2G)." >&2
                exit 1
                ;;
        esac
        sed -i '/^CONFIG_TARGET_ROOTFS_PARTSIZE=/d' "$BASE_PATH/../$BUILD_DIR/.config"
        echo "CONFIG_TARGET_ROOTFS_PARTSIZE=$overlay_partsize" >> "$BASE_PATH/../$BUILD_DIR/.config"
    fi
}

# 读取设备元信息，确定上游源码和构建目录。
REPO_URL=$(read_ini_by_key "REPO_URL")
REPO_BRANCH=$(read_ini_by_key "REPO_BRANCH")
REPO_BRANCH=${REPO_BRANCH:-main}
BUILD_DIR=$(read_ini_by_key "BUILD_DIR")
COMMIT_HASH=$(read_ini_by_key "COMMIT_HASH")
COMMIT_HASH=${COMMIT_HASH:-none}

resolve_config_fragments

if [[ $Build_Mod == "config_preview" ]]; then
    print_config_preview
    exit 0
fi

if [[ -d action_build ]]; then
    # GitHub Actions 使用 action_build 作为固定构建目录。
    BUILD_DIR="action_build"
fi

# 2026-11-07：设备级 LAN 地址覆盖。仅当设备 ini 显式声明 LAN_ADDR 时导出，
# 使 update.sh / update_default_lan_addr 只对该设备生效，其它型号仍用全局默认值。
# 2026-12-23：工作流传入的环境变量 LAN_ADDR（x64 lan_ip 输入）优先于 ini 默认值。
DEVICE_LAN_ADDR="${LAN_ADDR:-}"
if [[ -z $DEVICE_LAN_ADDR ]]; then
    DEVICE_LAN_ADDR=$(read_ini_by_key "LAN_ADDR")
fi
if [[ -n $DEVICE_LAN_ADDR ]]; then
    export LAN_ADDR="$DEVICE_LAN_ADDR"
fi

# 2026-11-09：设备级 Argon 在线壁纸来源覆盖。仅当设备 ini 显式声明
# ARGON_ONLINE_WALLPAPER 时导出；未声明的设备沿用主题内建壁纸（none）。
# 值由 target_fixes.sh 编译期注入 993_default_settings.sh 的占位符。
DEVICE_ARGON_WALLPAPER=$(read_ini_by_key "ARGON_ONLINE_WALLPAPER")
if [[ -n $DEVICE_ARGON_WALLPAPER ]]; then
    export ARGON_ONLINE_WALLPAPER="$DEVICE_ARGON_WALLPAPER"
fi

# 2026-11-09：X86_64 专属编译期开关，仅当设备 ini 显式声明 X64_DEVICE_DEFAULTS=1 时导出。
DEVICE_X64_DEFAULTS=$(read_ini_by_key "X64_DEVICE_DEFAULTS")
if [[ -n $DEVICE_X64_DEFAULTS ]]; then
    export X64_DEVICE_DEFAULTS="$DEVICE_X64_DEFAULTS"
fi

# 2026-12-29：设备级默认 LuCI 主题覆盖。仅当设备 ini 显式声明 THEME_SET 时导出；
# 未声明则 update.sh 沿用全局默认 argon。update.sh 的 fix_default_set 用它替换
# LuCI 默认主题依赖，target_fixes.sh 用它注入 997_default_theme.sh 设置 mediaurlbase。
DEVICE_THEME_SET=$(read_ini_by_key "THEME_SET")
if [[ -n $DEVICE_THEME_SET ]]; then
    export THEME_SET="$DEVICE_THEME_SET"
fi

# 2026-12-29：设备级移除 LuCI「LED 配置」页面开关（REMOVE_LED_CONFIG=1）。
# 由 luci_fixes.sh 的 remove_led_config() 在构建期删除 leds.js/led-trigger 与菜单项。
DEVICE_REMOVE_LED_CONFIG=$(read_ini_by_key "REMOVE_LED_CONFIG")
if [[ -n $DEVICE_REMOVE_LED_CONFIG ]]; then
    export REMOVE_LED_CONFIG="$DEVICE_REMOVE_LED_CONFIG"
fi

# 2026-12-29：IPQ60xx 芯片（qualcommax/ipq60xx）专属默认设置开关。
# 直接按设备 .config 的目标配置判定，而不是写死在某个设备名上，使全部 ipq60xx
# 设备（京东云 4 型号、红米 AX5、360v6、NN6000v2、兆能 M2 等）自动获得
# 「默认开启硬件流量卸载」；其它目标不导出该变量，行为不变。
if grep -qE '^CONFIG_TARGET_qualcommax_ipq60xx=y[[:space:]]*$' "$CONFIG_FILE"; then
    export IPQ60XX_DEVICE_DEFAULTS=1
fi

# 2026-11-07：统一 Wi-Fi 名称前缀，取消按机型命名。
# 判定依据为 compilecfg 命名约定：以 _libwrt 结尾的设备使用 LiBwrt/openwrt-6.x 源码，
# 其余设备统一按 ImmortalWrt 系处理；前缀在 target_fixes.sh 注入 uci-defaults 脚本。
if [[ $Dev == *_libwrt ]]; then
    export WIFI_SSID_PREFIX="LibWrt"
else
    export WIFI_SSID_PREFIX="Immortalwrt"
fi

"$BASE_PATH/update.sh" "$REPO_URL" "$REPO_BRANCH" "$BUILD_DIR" "$COMMIT_HASH"

apply_config
print_config_fragment_summary
# 2026-11-07：不再调用 remove_uhttpd_dependency（函数已随 quickfile 一并删除）。

cd "$BASE_PATH/../$BUILD_DIR"
make defconfig

if grep -qE "^CONFIG_TARGET_x86_64=y" "$CONFIG_FILE"; then
    DISTFEEDS_PATH="$BASE_PATH/../$BUILD_DIR/package/emortal/default-settings/files/99-distfeeds.conf"
    if [ -d "${DISTFEEDS_PATH%/*}" ] && [ -f "$DISTFEEDS_PATH" ]; then
        sed -i 's/aarch64_cortex-a53/x86_64/g' "$DISTFEEDS_PATH"
    fi
fi

if [[ $Build_Mod == "debug" ]]; then
    exit 0
fi

TARGET_DIR="$BASE_PATH/../$BUILD_DIR/bin/targets"
if [[ -d $TARGET_DIR ]]; then
    find "$TARGET_DIR" -type f \( -name "*.bin" -o -name "*.manifest" -o -name "*efi.img.gz" -o -name "*.itb" -o -name "*.fip" -o -name "*.ubi" -o -name "*rootfs.tar.gz" \) -exec rm -f {} +
fi

make download -j$(($(nproc) * 2))
make -j$(($(nproc) + 1)) || make -j1 V=s

FIRMWARE_DIR="$BASE_PATH/../firmware"
\rm -rf "$FIRMWARE_DIR"
mkdir -p "$FIRMWARE_DIR"
# 2026-12-26：X86_64 只收集 squashfs efi 合并镜像与 manifest；不收集/上传 EXT4 镜像、
# 内核文件（*-kernel.bin）与 rootfs 归档（*rootfs.tar.gz）。其中 ext4/targz 已在
# x64_immwrt.config 关闭生成，*-kernel.bin 由 target_fixes.sh 移除 KERNEL_INSTALL 后不再生成，
# 此处再按白名单过滤一次，防止残留文件进入 firmware/ 被工作流上传。
if [[ $Dev == x64* ]]; then
    find "$TARGET_DIR" -type f \( -name "*.manifest" -o -name "*efi.img.gz" \) ! -name "*ext4*" -exec cp -f {} "$FIRMWARE_DIR/" \;
else
    find "$TARGET_DIR" -type f \( -name "*.bin" -o -name "*.manifest" -o -name "*efi.img.gz" -o -name "*.itb" -o -name "*.fip" -o -name "*.ubi" -o -name "*rootfs.tar.gz" \) -exec cp -f {} "$FIRMWARE_DIR/" \;
fi
\rm -f "$BASE_PATH/../firmware/Packages.manifest" 2>/dev/null

if [[ -d action_build ]]; then
    make clean
fi
