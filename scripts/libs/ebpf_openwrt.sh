#!/bin/sh
# Resolve eBPF dependencies using the running OpenWrt firmware and its own feeds.
# The optional filesystem prefix isolates firmware probes in tests.
ebpf_openwrt_prepare() (
    root=${1:-}
    [ -f "$root/etc/openwrt_release" ] || return 0
    builtin_config_checked=

    module_loaded() {
        [ -d "$root/sys/module/$1" ] ||
            { [ -r "$root/proc/modules" ] && grep -q "^$1 " "$root/proc/modules"; }
    }

    module_ready() {
        module_loaded "$1" && return 0
        if [ -r "$kernel_dir/modules.builtin" ] &&
            grep -qE "(^|/)$1\.ko$" "$kernel_dir/modules.builtin"; then
            return 0
        fi

        # Some firmware ships built-in drivers without a modules.builtin file.
        if [ -z "$builtin_config_checked" ]; then
            builtin_config_checked=1
            if [ -r "$root/proc/config.gz" ]; then
                builtin_config=$(gzip -dc "$root/proc/config.gz" 2>/dev/null |
                    grep -E '^CONFIG_(NET_SCH_INGRESS|NET_CLS_BPF|VETH)=y$') || builtin_config=
            elif [ -r "$root/boot/config-$kernel_release" ]; then
                builtin_config=$(grep -E '^CONFIG_(NET_SCH_INGRESS|NET_CLS_BPF|VETH)=y$' \
                    "$root/boot/config-$kernel_release") || builtin_config=
            else
                builtin_config=
            fi
        fi
        if [ -n "$builtin_config" ] && printf '%s\n' "$builtin_config" | grep -Fxq "$2=y"; then
            return 0
        fi

        # OpenWrt's modprobe can report success for a blacklisted module.
        command -v modprobe >/dev/null 2>&1 &&
            modprobe "$1" >/dev/null 2>&1 && module_loaded "$1"
    }

    package_ready() {
        case "$1" in
            kmod-sched-core) module_ready sch_ingress CONFIG_NET_SCH_INGRESS ;;
            kmod-sched-bpf) module_ready cls_bpf CONFIG_NET_CLS_BPF ;;
            kmod-veth) module_ready veth CONFIG_VETH ;;
            ip-tiny) command -v ip >/dev/null 2>&1 ;;
            binutils) command -v go >/dev/null 2>&1 || command -v strings >/dev/null 2>&1 ;;
            curl) command -v curl >/dev/null 2>&1 ;;
            ca-bundle) [ -f "$root/etc/ssl/certs/ca-certificates.crt" ] && [ -s "$root/etc/ssl/certs/ca-certificates.crt" ] ;;
        esac
    }

    required='ip-tiny binutils'
    if [ ! -e "$CRASHDIR/CrashCore.ebpf" ] && [ ! -L "$CRASHDIR/CrashCore.ebpf" ]; then
        if ! ebpf_core_arch >/dev/null; then
            logger "此架构没有 eBPF 内核自动下载，请手动安装到 $CRASHDIR/CrashCore.ebpf！" 31
            return 1
        fi
        required="$required ca-bundle curl"
    fi
    if [ "$firewall_area" != 2 ] || [ "${ebpf_local_plane:-tc}" = tc ]; then
        kernel_release=$(uname -r) || return 1
        kernel_dir="$root/lib/modules/$kernel_release"
        required="$required kmod-sched-core kmod-sched-bpf"
        [ "$firewall_area" = 2 ] || required="$required kmod-veth"
    fi

    set --
    for package in $required; do
        package_ready "$package" || set -- "$@" "$package"
    done
    [ "$#" -ne 0 ] || return 0

    if [ -f "$root/lib/apk/db/installed" ] && command -v apk >/dev/null 2>&1; then
        manager=apk
        install_action=add
    elif [ -f "$root/usr/lib/opkg/status" ] && command -v opkg >/dev/null 2>&1; then
        manager=opkg
        install_action=install
    else
        logger "未找到 OpenWrt 原生包管理器，请手动安装 eBPF 依赖：$*" 31
        return 1
    fi
    version=$("$manager" --version 2>/dev/null) || version=
    logger "OpenWrt $manager${version:+ ($version)}：安装 eBPF 依赖：$*" 33

    # Keep the firmware's repository, signing and kernel ABI policy unchanged.
    if ! "$manager" update; then
        logger "OpenWrt $manager 更新软件源失败，请检查固件配置和网络！" 31
        return 1
    fi
    if ! "$manager" "$install_action" "$@"; then
        logger "OpenWrt $manager 安装 eBPF 依赖失败：$*（内核模块需与当前固件匹配）" 31
        return 1
    fi
    for package do
        if ! package_ready "$package"; then
            logger "OpenWrt 已安装 eBPF 依赖，但当前无法使用：$package" 31
            return 1
        fi
    done
)
