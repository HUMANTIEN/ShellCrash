#!/bin/sh
# Resolve eBPF dependencies from the host's own package repositories.
# The optional filesystem prefix isolates host probes in tests.
ebpf_dependencies_prepare() (
    root=${1:-}
    purpose=${2:-runtime}
    builtin_config_checked=
    load_modules=1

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

        # A successful modprobe does not prove that the module was loaded.
        [ "$load_modules" = 1 ] && command -v modprobe >/dev/null 2>&1 &&
            modprobe "$1" >/dev/null 2>&1 && module_loaded "$1"
    }

    openwrt_package_ready() {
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

    prepare_openwrt() {
        required=binutils
        [ "$purpose" = core ] || required="ip-tiny $required"
        if ebpf_core_needs_download; then
            if ! ebpf_core_arch >/dev/null; then
                logger "此架构没有 eBPF 内核自动下载，请手动安装到 $CRASHDIR/CrashCore.ebpf！" 31
                return 1
            fi
            required="$required ca-bundle curl"
        fi
        if [ "$purpose" != core ] && { [ "$firewall_area" != 2 ] || [ "${ebpf_local_plane:-tc}" = tc ]; }; then
            kernel_release=$(uname -r) || return 1
            kernel_dir="$root/lib/modules/$kernel_release"
            required="$required kmod-sched-core kmod-sched-bpf"
            [ "$firewall_area" = 2 ] || required="$required kmod-veth"
        fi

        set --
        for package in $required; do
            openwrt_package_ready "$package" || set -- "$@" "$package"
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
            if ! openwrt_package_ready "$package"; then
                logger "OpenWrt 已安装 eBPF 依赖，但当前无法使用：$package" 31
                return 1
            fi
        done
    }

    if [ -f "$root/etc/openwrt_release" ]; then
        prepare_openwrt
        return $?
    fi

    # os-release is data, not a shell script. Unsupported IDs keep manual setup.
    distro=
    if [ -r "$root/etc/os-release" ]; then
        while IFS= read -r release_line || [ -n "$release_line" ]; do
            case "$release_line" in
                ID=*) distro=${release_line#ID=} ;;
            esac
        done < "$root/etc/os-release"
    fi
    case "$distro" in
        \"*\") distro=${distro#\"}; distro=${distro%\"} ;;
        \'*\') distro=${distro#\'}; distro=${distro%\'} ;;
    esac
    case "$distro" in
        alpine) manager=apk; ca_package=ca-certificates-bundle ;;
        debian|ubuntu) manager=apt-get; ca_package=ca-certificates ;;
        *) return 0 ;;
    esac

    if [ "$(uname -s)" != Linux ] || [ "$(id -u)" != 0 ]; then
        logger 'eBPF 模式需要 Linux root 权限，请在宿主机或有相应权限的容器中运行！' 31
        return 1
    fi
    if [ "$purpose" != core ]; then
        caps=$(awk '$1 == "CapEff:" { print $2; exit }' "$root/proc/self/status" 2>/dev/null) || caps=
        case "$caps" in
            ''|*[!0-9a-fA-F]*)
                logger '无法检查 eBPF 权限，请确认 /proc 已挂载且可读取！' 31
                return 1
                ;;
        esac
        # CAP_NET_ADMIN and either CAP_BPF or the legacy CAP_SYS_ADMIN.
        if [ "$((0x$caps & 0x1000))" -eq 0 ] || [ "$((0x$caps & 0x8000200000))" -eq 0 ]; then
            logger 'eBPF 缺少 CAP_NET_ADMIN 或 BPF 权限（CAP_BPF 或 CAP_SYS_ADMIN），请检查宿主机或容器配置！' 31
            return 1
        fi
    fi

    updated=
    update_repositories() {
        [ -z "$updated" ] || return 0
        if ! command -v "$manager" >/dev/null 2>&1; then
            logger "$distro 未找到 $manager，请通过系统包管理器手动安装 eBPF 依赖！" 31
            return 1
        fi
        if { [ "$manager" = apt-get ] && ! apt-get -o APT::Update::Error-Mode=any update; } ||
            { [ "$manager" = apk ] && ! apk update; }; then
            logger "$distro $manager 更新软件源失败，请检查系统软件源和网络！" 31
            return 1
        fi
        updated=1
    }

    apt_install() {
        # Do not let the resolver pull in or upgrade any kernel image, flavor
        # metapackage or module package other than verified new module archives.
        if ! plan=$(LC_ALL=C apt-get -s --no-install-recommends --no-upgrade --no-remove install "$@") ||
            ! printf '%s\n' "$plan" | awk -v allowed="${archives_packages:-}" '
                $1 == "Inst" || $1 == "Remv" {
                    name = $2; sub(/:.*/, "", name)
                    if (name ~ /^linux-/ && ($1 != "Inst" || $3 ~ /^\[/ ||
                        !index(" " allowed " ", " " name " "))) exit 1
                }
            '; then
            logger "$distro apt-get 无法在不升级、更换系统内核的情况下安装 eBPF 依赖：$*" 31
            return 1
        fi
        LC_ALL=C apt-get -y --no-install-recommends --no-upgrade --no-remove install "$@"
    }

    linux_package_ready() {
        case "$1" in
            iproute2) ip -V >/dev/null 2>&1 ;;
            binutils) command -v go >/dev/null 2>&1 || command -v strings >/dev/null 2>&1 ;;
            curl) command -v curl >/dev/null 2>&1 ;;
            ca-certificates|ca-certificates-bundle) [ -s "$root/etc/ssl/certs/ca-certificates.crt" ] ;;
            gzip) command -v gzip >/dev/null 2>&1 ;;
            coreutils) command -v sha256sum >/dev/null 2>&1 ;;
        esac
    }

    linux_module_ready() {
        case "$1" in
            sch_ingress) module_ready sch_ingress CONFIG_NET_SCH_INGRESS ;;
            cls_bpf) module_ready cls_bpf CONFIG_NET_CLS_BPF ;;
            veth) module_ready veth CONFIG_VETH ;;
        esac
    }

    install_module_archives() {
        update_repositories || return 1
        stage=$(mktemp -d) || return 1
        trap 'rm -rf "$stage"' 0
        archives_packages=
        remaining=$*
        set --
        for candidate in "linux-modules-$kernel_release" "linux-modules-extra-$kernel_release"; do
            # Never reinstall a package or try a different release/flavor.
            [ "$(dpkg-query -W -f='${db:Status-Status}' "$candidate" 2>/dev/null)" != installed ] || continue
            apt-cache show "$candidate" >/dev/null 2>&1 || continue
            if ! (cd "$stage" && apt-get download "$candidate"); then
                logger "$distro 无法下载当前内核的模块包：$candidate" 31
                return 1
            fi
            for archive in "$stage/${candidate}_"*.deb; do break; done
            if [ ! -f "$archive" ] || ! LC_ALL=C dpkg-deb --contents "$archive" > "$stage/contents"; then
                logger "$distro 无法读取模块包内容：$candidate" 31
                return 1
            fi
            provided=$(awk -v release="$kernel_release/" -v needed="$remaining" '
                $NF ~ /^\.\/(usr\/)?lib\/modules\// {
                    path = $NF; sub(/^\.\/(usr\/)?lib\/modules\//, "", path)
                    if (index(path, release) != 1) next
                    sub(/^.*\//, "", path)
                    if (path !~ /\.ko(\.(gz|xz|zst))?$/) next
                    sub(/\.ko(\.(gz|xz|zst))?$/, "", path)
                    if (index(" " needed " ", " " path " ")) print path
                }
            ' "$stage/contents") || return 1
            [ -n "$provided" ] || continue
            set -- "$@" "$archive"
            archives_packages="$archives_packages $candidate"
            missing=
            for module in $remaining; do
                printf '%s\n' "$provided" | grep -Fxq "$module" || missing="$missing $module"
            done
            remaining=${missing# }
            [ -n "$remaining" ] || break
        done
        if [ -n "$remaining" ]; then
            logger "$distro 当前内核 $kernel_release 无可用的独立模块包：$remaining。请恢复宿主机与当前内核同版本的模块（Debian 通常由 linux-image-$kernel_release 提供）；不会替换系统内核。" 31
            return 1
        fi
        if ! apt_install "$@"; then
            logger "$distro 安装当前内核 $kernel_release 的模块包失败！" 31
            return 1
        fi
        archives_packages=
    }

    prepare_linux_modules() {
        kernel_release=$(uname -r) || return 1
        case "$kernel_release" in
            ''|*[!a-zA-Z0-9._+~-]*) return 1 ;;
        esac
        kernel_dir="$root/lib/modules/$kernel_release"
        required_modules='sch_ingress cls_bpf'
        [ "$firewall_area" = 2 ] || required_modules="$required_modules veth"

        container=
        if [ -e "$root/.dockerenv" ] || [ -e "$root/run/.containerenv" ] || [ -e "$root/run/systemd/container" ] ||
            { [ -z "$root" ] && command -v systemd-detect-virt >/dev/null 2>&1 && systemd-detect-virt --quiet --container; }; then
            container=1
        fi
        if [ -n "$container" ] || [ "$((0x$caps & 0x10000))" -eq 0 ] ||
            { [ -r "$root/proc/sys/kernel/modules_disabled" ] &&
                read -r modules_disabled < "$root/proc/sys/kernel/modules_disabled" && [ "$modules_disabled" = 1 ]; }; then
            load_modules=0
        fi

        set --
        for module in $required_modules; do
            linux_module_ready "$module" || set -- "$@" "$module"
        done
        [ "$#" -gt 0 ] || return 0
        if [ "$load_modules" = 0 ]; then
            logger "当前内核 $kernel_release 的 eBPF 模块未启用：$*。容器、缺少 CAP_SYS_MODULE 或内核禁止加载模块时，请在宿主机启用这些模块！" 31
            return 1
        fi
        if ! command -v modprobe >/dev/null 2>&1; then
            logger "缺少 modprobe，请在宿主机安装模块加载工具并启用当前内核的 eBPF 模块：$*" 31
            return 1
        fi
        for module do
            if command -v modinfo >/dev/null 2>&1 && modinfo -n "$module" >/dev/null 2>&1; then
                logger "当前内核 $kernel_release 的模块 $module 已存在但无法加载，请检查 modprobe、模块 ABI 和宿主机安全策略！" 31
                return 1
            fi
        done
        if [ "$distro" = alpine ]; then
            logger "Alpine 当前内核 $kernel_release 缺少模块：$*。请在宿主机恢复同版本的内核模块或启用相应内核选项；不会更换系统内核。" 31
            return 1
        fi
        install_module_archives "$@" || return 1
        for module do
            if ! linux_module_ready "$module"; then
                logger "当前内核 $kernel_release 的模块已安装但无法加载：$module，请检查宿主机内核和权限！" 31
                return 1
            fi
        done
    }

    required=binutils
    if ebpf_core_needs_download; then
        if ! ebpf_core_arch >/dev/null; then
            logger "此架构没有 eBPF 内核自动下载，请手动安装到 $CRASHDIR/CrashCore.ebpf！" 31
            return 1
        fi
        required="$required $ca_package curl gzip coreutils"
    fi

    if [ "$purpose" != core ] && { [ "$firewall_area" != 2 ] || [ "${ebpf_local_plane:-tc}" = tc ]; }; then
        prepare_linux_modules || return 1
        required="iproute2 $required"
    fi
    set --
    for package in $required; do
        linux_package_ready "$package" || set -- "$@" "$package"
    done
    [ "$#" -gt 0 ] || return 0
    update_repositories || return 1
    logger "$distro $manager：安装 eBPF 依赖：$*" 33
    if [ "$manager" = apt-get ]; then
        apt_install "$@" || { logger "$distro 安装 eBPF 依赖失败：$*" 31; return 1; }
    else
        if ! plan=$(LC_ALL=C apk --simulate add "$@") ||
            ! printf '%s\n' "$plan" | awk '$1 ~ /^\(/ && $3 ~ /^linux-/ { exit 1 }'; then
            logger "$distro apk 无法在不升级、更换系统内核的情况下安装 eBPF 依赖：$*" 31
            return 1
        fi
        if ! apk add "$@"; then
            logger "$distro 安装 eBPF 依赖失败：$*" 31
            return 1
        fi
    fi
    for package do
        if ! linux_package_ready "$package"; then
            logger "$distro 已安装 eBPF 依赖，但当前无法使用：$package" 31
            return 1
        fi
    done
)
