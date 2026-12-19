#!/bin/sh
# Install only from the firmware's native, configured repositories.
# The optional filesystem prefix is for package-manager detection in tests.
openwrt_install_packages() (
    root=$1
    feature=$2
    shift 2
    [ "$#" -gt 0 ] || exit 0
    if [ -f "$root/lib/apk/db/installed" ] && command -v apk >/dev/null 2>&1; then
        manager=apk action=add
    elif [ -f "$root/usr/lib/opkg/status" ] && command -v opkg >/dev/null 2>&1; then
        manager=opkg action=install
    else
        logger "未找到 OpenWrt 原生包管理器，请手动安装 $feature 依赖：$*" 31
        exit 1
    fi
    version=$("$manager" --version 2>/dev/null) || version=
    plan_failed=0
    logger "OpenWrt $manager${version:+ ($version)}：安装 $feature 依赖：$*" 33
    if ! "$manager" update; then
        logger "OpenWrt $manager 更新软件源失败，请检查固件软件源和网络！" 31
        exit 1
    fi
    case "$manager" in
        apk) plan=$(LC_ALL=C apk --simulate add "$@" 2>&1) || plan_failed=1 ;;
        opkg) plan=$(LC_ALL=C opkg --noaction install "$@" 2>&1) || plan_failed=1 ;;
    esac
    if [ "$plan_failed" = 1 ] || printf '%s\n' "$plan" | grep -Eq '(^|[[:blank:]])(Installing|Upgrading|Downgrading|Reinstalling|Purging|Removing|Replacing) kernel([[:blank:]]|$)'; then
        logger "OpenWrt $manager 无法在保留当前内核的情况下安装 $feature 依赖：$*，请检查软件源与固件版本。" 31
        exit 1
    fi
    if ! "$manager" "$action" "$@"; then
        logger "OpenWrt $manager 安装 $feature 依赖失败：$*（内核模块需与当前固件匹配）" 31
        exit 1
    fi
)
