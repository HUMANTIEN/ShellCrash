#!/bin/sh
# Copyright (C) Juewuy

[ -n "$__IS_MODULE_9_UPGRADE_LOADED" ] && return
__IS_MODULE_9_UPGRADE_LOADED=1

. "$CRASHDIR"/libs/check_dir_avail.sh
. "$CRASHDIR"/libs/check_cpucore.sh
. "$CRASHDIR"/libs/web_get_bin.sh
load_lang 9_upgrade

error_down() {
    btm_box "\033[33m$UPG_ERR_TRY_OTHER_SOURCE\033[0m" \
        "$UPG_ERR_LOCAL_INSTALL"
    sleep 1
}

# 更新/卸载功能菜单
upgrade() {
    local displayed_core_version displayed_core_target displayed_core_name displayed_core_arch
    . "$CRASHDIR/libs/ebpf_core.sh" || return 1
    while true; do
        if [ -z "$version_new" ] && [ "${checkupdate:-}" != false ]; then
            checkupdate
        fi
        [ -z "$core_v" ] && core_v=$crashcore
        displayed_core_name=$UPG_MENU_CORE_NAME
        displayed_core_version=$core_v
        if [ "$redir_mod" = Ebpf ]; then
            displayed_core_name='Mihomo eBPF'
            displayed_core_version=$(ebpf_core_menu_version)
            displayed_core_arch=$(ebpf_core_arch 2>/dev/null || :)
            if [ -n "$displayed_core_arch" ] && ebpf_core_resolve_release "$displayed_core_arch"; then
                displayed_core_target=${EBPF_CORE_RELEASE#ebpf-core-}
            else
                displayed_core_target=$UPG_EBPF_LATEST_UNKNOWN
            fi
        else
            displayed_core_target=$(eval echo \$"$crashcore"_v)
        fi
        top_box "\033[30;47m$UPG_TITLE\033[0m" \
            "" \
            "$UPG_CUR_DIR_SPACE(\033[32m$CRASHDIR\033[0m)：\033[36m$(dir_avail "$CRASHDIR" -h)\033[0m"
        [ "$(dir_avail "$CRASHDIR")" -le 5120 ] && [ "$CRASHDIR" = "$BINDIR" ] && {
            content_line "\033[33m$UPG_LOW_SPACE_HINT\033[0m"
        }
        separator_line "="
        btm_box "1) $UPG_MENU_SCRIPT\033[36m$UPG_MENU_SCRIPT_NAME\t\033[33m$versionsh_l\033[0m > \033[32m$version_new \033[36m$release_type\033[0m" \
            "2) $UPG_MENU_CORE\033[33m$displayed_core_name\t\033[33m$displayed_core_version\033[0m > \033[32m$displayed_core_target\033[0m" \
            "3) $UPG_MENU_GEO\033[32m$UPG_MENU_GEO_NAME\033[0m" \
            "4) $UPG_MENU_DB\033[35m$UPG_MENU_DB_NAME\033[0m" \
            "5) $UPG_MENU_CRT\033[33m$UPG_MENU_CRT_NAME\033[0m" \
            "6) \033[32mPAC\033[0m$UPG_MENU_PAC" \
            "7) $UPG_MENU_SOURCE\033[36m$UPG_MENU_SOURCE_NAME\033[0m" \
            "8) \033[31m$UPG_MENU_UNINSTALL\033[0m" \
            "9) \033[36m$UPG_MENU_THANKS\033[0m" \
            "" \
            "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " num
        case "$num" in
        "" | 0)
            break
            ;;
        1)
            setscripts
            ;;
        2)
            setcore
            ;;
        3)
            setgeo
            ;;
        4)
            setdb
            ;;
        5)
            setcrt
            ;;
        6)
            msg_alert -t 2 "$UPG_PAC_LINK\033[30;47m http://$host:$db_port/ui/pac \033[0m" \
                "$UPG_PAC_GUIDE\033[4;32mhttps://juewuy.github.io/ehRUeewcv\033[0m"
            ;;
        7)
            setserver
            ;;
        8)
            . "$CRASHDIR"/menus/uninstall.sh && uninstall
            ;;
        9)
            comp_box "$UPG_THANKS_TITLE"
            btm_box "\033[32m$UPG_THANKS_ITEM_CLASH\033[0m" \
                "" \
                "\033[32m$UPG_THANKS_ITEM_SINGBOX\033[0m" \
                "$UPG_THANKS_ITEM_SINGBOX_URL" \
                "" \
                "\033[32m$UPG_THANKS_ITEM_METACUBE\033[0m" \
                "$UPG_THANKS_ITEM_METACUBE_URL" \
                "" \
                "\033[32m$UPG_THANKS_ITEM_YACD\033[0m" \
                "$UPG_THANKS_ITEM_YACD_URL" \
                "" \
                "\033[32m$UPG_THANKS_ITEM_ZASH\033[0m" \
                "$UPG_THANKS_ITEM_ZASH_URL" \
                "" \
                "\033[32m$UPG_THANKS_ITEM_SUB\033[0m" \
                "$UPG_THANKS_ITEM_SUB_URL" \
                "" \
                "\033[32m$UPG_THANKS_ITEM_REF1ND\033[0m" \
                "$UPG_THANKS_ITEM_REF1ND_URL" \
                "" \
                "\033[32m$UPG_THANKS_ITEM_DUSTIN\033[0m" \
                "$UPG_THANKS_ITEM_DUSTIN_URL" \
                ""
            btm_box "$UPG_THANKS_SPECIAL"
            sleep 2
            ;;
        *)
            errornum
            ;;
        esac
    done
}

# 检查更新
checkupdate() {
    line_break
    separator_line "="
    content_line "\033[32m$UPG_CHECKING\033[0m"
    while ! get_bin "$TMPDIR/version_new" version echooff; do
        content_line "\033[31m$UPG_CHECK_FAIL\033[0m"
        separator_line "="
        setserver
        [ "${checkupdate:-}" = false ] && return 1
    done
    IFS= read -r version_new <"$TMPDIR/version_new"
    case "$version_new" in
        ''|*[!A-Za-z0-9._+-]*) version_new=''; checkupdate=false ;;
    esac
    if get_bin "$TMPDIR/version_new" bin/version echooff; then
        bin_version_load "$TMPDIR/version_new"
    fi
    if [ -n "$version_new" ]; then
        content_line "\033[32m$UPG_CHECK_OK\033[0m"
    else
        content_line "\033[31m$UPG_CHECK_FAIL\033[0m"
    fi
    separator_line "="
    rm -f "$TMPDIR/version_new"
}

# 更新脚本
getscripts() {
    line_break
    separator_line "="
    get_bin "$TMPDIR"/ShellCrash.tar.gz ShellCrash.tar.gz

    if [ "$?" != "0" ]; then
        content_line "\033[33m$UPG_DOWNLOAD_FAIL\033[0m"
        error_down
    else
        "$CRASHDIR"/start.sh stop 2>/dev/null
        # 解压
        content_line "$UPG_EXTRACTING"
        mkdir -p "$CRASHDIR" >/dev/null
        tar -zxf "$TMPDIR/ShellCrash.tar.gz" ${tar_para} -C "$CRASHDIR"/
        if [ $? -ne 0 ]; then
            content_line "\033[33m$UPG_EXTRACT_FAIL\033[0m"
            error_down
        else
            . "$CRASHDIR"/init.sh >/dev/null
            echo "$release_type" | grep -qE '^[0-9]' && setconfig userguide #回退时重新新手引导
            content_line "\033[32m$UPG_SCRIPT_OK\033[0m"
            separator_line "="
        fi
    fi
    rm -rf "$TMPDIR"/ShellCrash.tar.gz
    exit
}

setscripts() {
    while true; do
        comp_box "\033[33m$UPG_SCRIPT_WARN\033[0m" \
            "" \
            "$UPG_SCRIPT_CUR_VER\033[36m$versionsh_l\033[0m" \
            "$UPG_SCRIPT_NEW_VER\033[32m$version_new\033[0m"
        btm_box "1) $UPG_UPDATE_NOW" \
            "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " res
        case "$res" in
        "" | 0)
            break
            ;;
        1)
            # 下载更新
            getscripts
            # 提示
            msg_alert "\033[32m$UPG_SCRIPT_MGR_OK\033[0m"
            line_break
            exit 0
            ;;
        *)
            errornum
            ;;
        esac
    done
}

# 更新内核
# 手动设置内核架构
setcpucore() {
    cpucore_list="armv5 armv7 arm64 386 amd64 mipsle-softfloat mipsle-hardfloat mips-softfloat"

    comp_box "\033[31m$UPG_CPUCORE_HINT1\033[0m" \
        "$UPG_CPUCORE_HINT2" \
        "$UPG_CPUCORE_HINT3\033[36;4mhttps://juewuy.github.io/bdaz\033[0m"
    content_line "$UPG_CPUCORE_LIST"
    separator_line "-"

    echo "$cpucore_list" |
        awk '{for(i=1;i<=NF;i++) print i") "$i}' |
        while IFS= read -r line; do
            content_line "$line"
        done

    separator_line "="
    read -r -p "$COMMON_INPUT> " num
    [ -n "$num" ] && setcpucore=$(echo "$cpucore_list" | awk '{print $"'"$num"'"}')
    if [ -z "$setcpucore" ]; then
        cpucore=""
        msg_alert "\033[31m$UPG_CPUCORE_ERR\033[0m"
    else
        cpucore=$setcpucore
        setconfig cpucore "$cpucore"
    fi
}

# 手动指定内核类型
setcoretype() {
    while true; do
        echo "$crashcore" | grep -q 'singbox' && core_old=singbox || core_old=clash
        comp_box "\033[33m$UPG_CORETYPE_CONFIRM\033[0m"
        btm_box "1) Mihomo(Meta)" \
            "2) Singbox-reF1nd" \
            "3) Singbox" \
            "4) Clash" \
            "" \
            "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " num
        case "$num" in
        "" | 0) ;;
        1)
            crashcore=meta
            ;;
        2)
            crashcore=singboxr
            ;;
        3)
            crashcore=singbox
            ;;
        4)
            crashcore=clash
            ;;
        *)
            errornum
            continue
            ;;
        esac
        echo "$crashcore" | grep -q 'singbox' && core_new=singbox || core_new=clash
        break
    done
}

# clash与singbox内核切换
switch_core() {
    # singbox和clash内核切换时提示是否保留文件
    [ "$core_new" != "$core_old" ] && {
        [ "$dns_mod" = "redir_host" ] && [ "$core_old" = "clash" ] && setconfig dns_mod mix                               #singbox自动切换dns
        [ "$dns_mod" = "mix" ] && [ "$crashcore" = 'clash' -o "$crashcore" = 'clashpre' ] && setconfig dns_mod redir_host #singbox自动切换dns
        comp_box "\033[33m$UPG_CORE_SWITCH_PREFIX$core_old$UPG_CORE_SWITCH_MID$core_new$UPG_CORE_SWITCH_SUFFIX\033[0m" \
            "\033[33m$UPG_CORE_SWITCH_WARN\033[0m" \
            "$UPG_CORE_SWITCH_KEEP"
        btm_box "1) $UPG_KEEP" \
            "0) $UPG_NOT_KEEP"
        read -r -p "$COMMON_INPUT> " res
        [ "$res" = '0' ] && {
            [ "$core_old" = "clash" ] && {
                geodate='Country.mmdb GeoSite.dat ruleset/*.mrs ruleset/*.yaml ruleset/*.yml'
                geodate_v='Country_v cn_mini_v geosite_v mrs_geosite_cn_v'
            }
            [ "$core_old" = "singbox" ] && {
                geodate='geoip.db geosite.db ruleset/*.srs ruleset/*.json'
                geodate_v='geoip_cn_v geosite_cn_v srs_geoip_cn_v srs_geosite_cn_v'
            }
            for text in ${geodate}; do
                rm -rf "$CRASHDIR"/${text}
            done
            for text in ${geodate_v}; do
                setconfig "$text"
            done
        }
    }
}

# 下载内核文件
getcore() {
    # 调用下载工具
    . "$CRASHDIR"/libs/core_tools.sh

    [ -z "$crashcore" ] && crashcore=meta
    [ -z "$cpucore" ] && check_cpucore
    [ "$crashcore" = unknow ] && setcoretype
    if echo "$crashcore" | grep -q 'singbox'; then
        core_new=singbox
    else
        core_new=clash
    fi
    # 获取在线内核文件
    line_break
    separator_line "="
    content_line "${UPG_GETTING_CORE_TEXT_PREFIX}${crashcore}${UPG_GETTING_CORE_TEXT_SUFFIX}"
    core_webget
    case "$?" in
    0)
        content_line "\033[32m${UPG_CORE_DOWNLOAD_OK_TEXT_PREFIX}${crashcore}${UPG_CORE_DOWNLOAD_OK_TEXT_SUFFIX}\033[0m"
        separator_line "="
        sleep 1
        switch_core
        ;;
    1)
        content_line "\033[31m$UPG_CORE_DOWNLOAD_FAIL_TEXT\033[0m"
        separator_line "="
        [ -z "$custcorelink" ] && error_down
        ;;
    *)
        content_line "\033[31m$UPG_CORE_DOWNLOAD_VERIFY_FAIL_TEXT\033[0m"
        content_line "\033[31m$UPG_CORE_DOWNLOAD_VERIFY_HINT_TEXT\033[0m"
        separator_line "="
        sleep 1
        rm -rf "${TMPDIR}"/core_new
        rm -rf "${TMPDIR}"/core_new.tar.gz
        setcpucore
        ;;
    esac
}

checkcustcore() {
    [ "$api_tag" = "latest" ] && api_url=latest || api_url="tags/$api_tag"
    # 通过githubapi获取内核信息
    line_break
    separator_line "="
    content_line "\033[32m$UPG_CORE_GET_LINK_TITLE\033[0m"
    github_accel_webget "$TMPDIR"/github_api https://api.github.com/repos/"${project}"/releases/"${api_url}"
    if [ "$?" = 0 ]; then
        release_tag=$(cat "$TMPDIR"/github_api | grep '"tag_name":' | awk -F '"' '{print $4}')
        release_date=$(cat "$TMPDIR"/github_api | grep '"published_at":' | awk -F '"' '{print $4}')
        update_date=$(cat "$TMPDIR"/github_api | grep '"updated_at":' | head -n 1 | awk -F '"' '{print $4}')
        echo "$cpucore" | grep -q 'mips' && cpu_type=mips || cpu_type=$cpucore
        cat "$TMPDIR"/github_api | grep "browser_download_url" | grep -oE "https://github.com/${project}/releases/download.*linux.*${cpu_type}.*\.(gz|upx)\"$" | sed 's/"//' >"$TMPDIR"/core.list
        rm -rf "$TMPDIR"/github_api

        if [ -s "$TMPDIR"/core.list ]; then
            separator_line "="

            comp_box "$UPG_CORE_INFO_TITLE\033[36m$release_tag\033[0m" \
                "$UPG_CORE_INFO_TIME1\033[33m$release_date\033[0m" \
                "$UPG_CORE_INFO_TIME2\033[32m$update_date\033[0m"
            content_line "\033[33m$UPG_CORE_INFO_SELECT\033[0m"
            separator_line "-"
            grep -oE "$release_tag.*" "$TMPDIR/core.list" |
                sed 's|.*/||' |
                awk '{print NR") "$1}' |
                while IFS= read -r line; do
                    content_line "$line"
                done
            btm_box "" \
                "0) $COMMON_BACK"
            read -r -p "$COMMON_INPUT> " num
            case "$num" in
            0)
                return 0
                ;;
            [1-9] | [1-9][0-9])
                if [ "$num" -le "$(wc -l <"$TMPDIR"/core.list)" ]; then
                    custcorelink=$(sed -n "$num"p "$TMPDIR"/core.list)
                    getcore
                else
                    errornum
                fi
                ;;
            *)
                errornum
                ;;
            esac
        else
            content_line "\033[31m$UPG_CORE_NOT_FOUND\033[0m"
            separator_line "="
            sleep 1
        fi
    else
        content_line "\033[31m$UPG_CORE_CHECK_FAIL_HINT\033[0m"
        separator_line "="
        sleep 1
    fi
    rm -rf "$TMPDIR"/core.list
}

# 自定义内核
setcustcore() {
    while true; do
        [ -z "$cpucore" ] && check_cpucore
        [ -n "$custcorelink" ] && custcore="$(echo "$custcorelink" | sed 's#.*github.com##; s#/releases/download/#@#')"
        line_break
        separator_line "="
        content_line "\033[36m$UPG_CUSTOM_CORE_SOURCE\033[0m"
        content_line "\033[33m$UPG_CUSTOM_CORE_WARN\033[0m"
        content_line "\033[31m$UPG_CUSTOM_CORE_TASK_WARN\033[0m"
        content_line "\033[32m$UPG_CUSTOM_CORE_NET_WARN\033[0m"
        [ -n "$custcore" ] && {
            content_line "$UPG_CUSTOM_CORE_CURRENT\033[36m$custcore\033[0m"
        }
        separator_line "="
        content_line "$UPG_CUSTOM_CORE_SELECT"
        separator_line "-"
        btm_box "1) \033[36mMetaCubeX/mihomo\033[32m@release\033[0m$UPG_CUSTOM_CORE_MENU_OFFICIAL" \
            "2) \033[36mvernesong/mihomo\033[32m@alpha\033[0m$UPG_CUSTOM_CORE_MENU_ALPHA" \
            "3) \033[36mSagerNet/sing-box\033[32m@release\033[0m$UPG_CUSTOM_CORE_MENU_OFFICIAL" \
            "4) \033[36mDustinWin/mihomo\033[0m$UPG_CUSTOM_CORE_MENU_MULTI" \
            "5) \033[36mDustinWin/sing-boxr\033[0m$UPG_CUSTOM_CORE_MENU_MULTI" \
            "9) $UPG_CUSTOM_CORE_LINK_MENU" \
            "" \
            "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " num
        case "$num" in
        "" | 0)
            break
            ;;
        1)
            project=MetaCubeX/mihomo
            api_tag=latest
            crashcore=meta
            checkcustcore
            ;;
        2)
            project=vernesong/mihomo
            api_tag=Prerelease-Alpha
            crashcore=meta
            checkcustcore
            ;;
        3)
            project=SagerNet/sing-box
            api_tag=latest
            crashcore=singbox
            checkcustcore
            ;;
        4)
            project=DustinWin/proxy-tools
            api_tag=mihomo
            crashcore=meta
            checkcustcore
            ;;
        5)
            project=DustinWin/proxy-tools
            api_tag=sing-box
            crashcore=singboxr
            checkcustcore
            ;;
        6)
            project=vernesong/mihomo-oix
            api_tag=Pre-Alpha
            crashcore=meta
            checkcustcore
            ;;
        9)
            comp_box "$UPG_CUSTOM_CORE_LINK_HINT" \
                "$UPG_CUSTOM_CORE_LINK_HINT2" \
                "" \
                "$UPG_CUSTOM_CORE_LINK_HINT3"
            read -r -p "$UPG_SOURCE_CUSTOM_INPUT" link
            if [ "$link" = 0 ]; then
                continue
            elif [ -n "$link" ]; then
                custcorelink="$link"
                setcoretype
                getcore
            fi
            ;;
        *)
            errornum
            ;;
        esac
    done
}

setziptype() {
    comp_box "\033[0m$UPG_ZIPTYPE_TITLE"
    content_line "$UPG_ZIPTYPE_1"
    sub_content_line "$UPG_CUSTOM_CORE_NOTE1"
    content_line "$UPG_ZIPTYPE_2"
    sub_content_line "$UPG_ZIPTYPE_2_HINT"
    content_line "$UPG_ZIPTYPE_3"
    sub_content_line "$UPG_ZIPTYPE_3_HINT"
    content_line "0) $COMMON_BACK"
    separator_line "="
    read -r -p "$COMMON_INPUT> " num
    case "$num" in
    "" | 0) ;;
    1)
        zip_type='upx'
        ;;
    2)
        zip_type='tar.gz'
        ;;
    3)
        zip_type='gz'
        ;;
    *)
        errornum
        ;;
    esac
    setconfig zip_type "$zip_type"
}

ebpf_core_menu_version() {
    if ebpf_core_missing; then
        printf '%s\n' "$UPG_EBPF_NOT_INSTALLED"
    else
        ebpf_core_installed_version || printf '%s\n' "$UPG_EBPF_INVALID"
    fi
}

# The target is resolved from the newest compatible GitHub eBPF release.
check_ebpf_core() {
    local ebpf_version ebpf_status ebpf_release latest_arch
    latest_arch=$(ebpf_core_arch 2>/dev/null || :)
    if [ -n "$latest_arch" ] && ! ebpf_core_resolve_release "$latest_arch"; then
        EBPF_CORE_RELEASE=
    fi
    ebpf_release=${EBPF_CORE_RELEASE:+HUMANTIEN-Alpha-${EBPF_CORE_RELEASE#ebpf-core-}}
    ebpf_version=$(ebpf_core_menu_version)
    if ebpf_core_missing; then
        ebpf_status=$UPG_EBPF_CAN_INSTALL
        ebpf_core_arch >/dev/null || ebpf_status=$UPG_EBPF_MANUAL_ARCH
    elif ebpf_core_upgrade_digest >/dev/null; then
        ebpf_status=$UPG_EBPF_AVAILABLE
        ebpf_core_arch >/dev/null || ebpf_status=$UPG_EBPF_MANUAL_ARCH
    elif [ "$ebpf_version" = "$ebpf_release" ]; then
        ebpf_status=$UPG_EBPF_CURRENT
    else
        ebpf_status=$UPG_EBPF_MANUAL
    fi
    [ -n "$ebpf_release" ] || ebpf_release=$UPG_EBPF_LATEST_UNKNOWN
    comp_box "Mihomo eBPF" "$UPG_EBPF_INSTALLED$ebpf_version" "$UPG_EBPF_RELEASE$ebpf_release" "$ebpf_status"
}

set_ebpf_core() {
    local ebpf_choice
    while :; do
        check_ebpf_core
        btm_box "$UPG_EBPF_CHECK" "$UPG_EBPF_UPDATE" "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " ebpf_choice || return 0
        case "$ebpf_choice" in
            ''|0) return 0 ;;
            1) continue ;;
            2) get_ebpf_core || : ;;
            *) errornum ;;
        esac
    done
}

# Cache the dedicated core; choosing routing mode and restarting are separate.
get_ebpf_core() (
    local latest_arch
    latest_arch=$(ebpf_core_arch 2>/dev/null) || {
        check_ebpf_core
        return 1
    }
    if [ -z "$latest_arch" ]; then
        check_ebpf_core
        return 1
    fi
    # A user-triggered update must refresh the automatic release target. An
    # explicit EBPF_CORE_RELEASE with AUTO=0 remains a deliberate pin.
    if [ "${EBPF_CORE_RELEASE_AUTO:-0}" = 1 ] || [ -z "${EBPF_CORE_RELEASE:-}" ]; then
        EBPF_CORE_RELEASE_AUTO=1
        ebpf_core_resolve_release "$latest_arch" || {
            msg_alert "\033[31m$UPG_CORE_DOWNLOAD_FAIL_TEXT\033[0m" "$UPG_EBPF_RETRY_HINT"
            return 1
        }
    fi
    EBPF_CORE_RELEASE_AUTO=0
    if ! ebpf_core_needs_download; then
        check_ebpf_core
        return 0
    fi
    if (
        . "$CRASHDIR/libs/logger.sh" &&
        . "$CRASHDIR/libs/ebpf_dependencies.sh" &&
        ebpf_dependencies_prepare '' core &&
        ebpf_core_prepare --update
    ); then
        if [ "$redir_mod" = Ebpf ]; then
            msg_alert "\033[32m$UPG_EBPF_READY\033[0m" "$UPG_EBPF_RESTART_HINT"
        else
            msg_alert "\033[32m$UPG_EBPF_READY\033[0m" "$UPG_EBPF_ENABLE_HINT"
        fi
    else
        msg_alert "\033[31m$UPG_CORE_DOWNLOAD_FAIL_TEXT\033[0m" "$UPG_EBPF_RETRY_HINT" "$CRASHDIR/CrashCore.ebpf"
        return 1
    fi
    return 0
)

# 内核选择菜单
setcore() {
    local ebpf_status active_core active_version
    . "$CRASHDIR/libs/ebpf_core.sh" || return 1
    while true; do
        # 获取核心及版本信息
        [ -z "$crashcore" ] && crashcore="unknow"
        [ -z "$zip_type" ] && zip_type="tar.gz"
        echo "$crashcore" | grep -q 'singbox' && core_old=singbox || core_old=clash

        [ -z "$cpucore" ] && check_cpucore

        ebpf_latest_release=
        if [ "$redir_mod" = Ebpf ]; then
            ebpf_latest_arch=$(ebpf_core_arch 2>/dev/null || :)
            if [ -n "$ebpf_latest_arch" ] && ebpf_core_resolve_release "$ebpf_latest_arch"; then
                ebpf_latest_release=${EBPF_CORE_RELEASE#ebpf-core-}
            else
                ebpf_latest_release=$UPG_EBPF_LATEST_UNKNOWN
            fi
        fi
        active_core=$crashcore active_version=$core_v
        if [ "$redir_mod" = Ebpf ]; then
            active_core='Mihomo eBPF'
            active_version=$(ebpf_core_read_version "$TMPDIR/CrashCore") || active_version=''
        fi
        comp_box "$UPG_CORE_MENU_CURRENT\033[42;30m$active_core\033[0m${active_version:+ $active_version}" \
            "$UPG_CORE_MENU_SYS\033[32m$cpucore\033[0m" \
            "\033[36m$UPG_CORE_MENU_LOCAL_HINT\033[0m" \
            "" \
            "\033[33m$UPG_CORE_MENU_SELECT\033[0m"

        content_line "${UPG_CORE_V1_PREFIX}${meta_v}${UPG_CORE_V1_SUFFIX}"
        sub_content_line "$UPG_CORE_V1_DOC"

        ebpf_status=$(ebpf_core_menu_version)
        tui_choice 8 "Mihomo eBPF  ·  $ebpf_status"
        sub_content_line "$UPG_EBPF_RELEASE$ebpf_latest_release"

        content_line "${UPG_CORE_V2_PREFIX}${singboxr_v}${UPG_CORE_V2_SUFFIX}"
        sub_content_line "$UPG_CORE_V2_DOC"

        [ "$zip_type" = 'upx' ] && {
            content_line "${UPG_CORE_V3_PREFIX}${singbox_v}${UPG_CORE_V3_SUFFIX}"
            sub_content_line "$UPG_CORE_V3_DOC"
        }
        [ "$zip_type" = 'upx' ] && {
            content_line "${UPG_CORE_V4_PREFIX}${clash_v}${UPG_CORE_V4_SUFFIX}"
            sub_content_line "$UPG_CORE_V4_DOC"
        }
        btm_box "${UPG_CORE_MENU_5_PREFIX}${zip_type}${UPG_CORE_MENU_5_SUFFIX}" \
            "${UPG_CORE_MENU_6_PREFIX}${UPG_CORE_MENU_6_SUFFIX}" \
            "$UPG_CORE_MENU_7" \
            "$UPG_CORE_MENU_9" \
            "" \
            "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " num || return 0
        case "$num" in
        "" | 0)
            break
            ;;
        1)
            [ -d "/jffs" ] && {
                msg_alert -t 2 "\033[31m$UPG_CORE_ASUS_WARN\033[0m"
            }
            crashcore=meta
            custcorelink=''
            getcore
            break
            ;;
        2)
            crashcore=singboxr
            custcorelink=''
            getcore
            break
            ;;
        3)
            crashcore=singbox
            custcorelink=''
            getcore
            break
            ;;
        4)
            crashcore=clash
            custcorelink=''
            getcore
            break
            ;;
        5)
            setziptype
            ;;
        6)
            setcustcore
            ;;
        7)
            if [ "$redir_mod" = Ebpf ]; then
                get_ebpf_core || :
            else
                getcore
                break
            fi
            ;;
        8)
            set_ebpf_core
            ;;
        9)
            setcpucore
            break
            ;;
        *)
            errornum
            ;;
        esac
    done
}

# 数据库
# 下载Geo文件
getgeo() {
    # 生成链接
    line_break
    separator_line "="
    content_line "$UPG_GEO_GETTING"
    get_bin "$TMPDIR"/"${geoname}" bin/geodata/"$geotype"
    if [ "$?" = "1" ]; then
        content_line "\033[31m$UPG_DOWNLOAD_FAIL\033[0m"
        error_down
    else
        echo "$geoname" | grep -Eq '.mrs|.srs|.tar.gz' && {
            geofile='ruleset/'
            [ ! -d "$BINDIR"/ruleset ] && mkdir -p "$BINDIR"/ruleset
        }
        if echo "$geoname" | grep -Eq '.tar.gz'; then
            tar -zxf "$TMPDIR"/"${geoname}" ${tar_para} -C "$BINDIR"/"${geofile}" >/dev/null
            if [ $? -ne 0 ]; then
                content_line "$UPG_EXTRACT_FAIL"
                separator_line "="
                sleep 1
                line_break
                rm -rf "$TMPDIR"/${geoname}
                exit 1
            fi
            rm -rf "$TMPDIR"/${geoname}
        else
            mv -f "$TMPDIR"/"${geoname}" "$BINDIR"/"${geofile}""${geoname}"
        fi
        content_line "\033[32m${UPG_GEO_OK_PREFIX}${geotype}${UPG_GEO_OK_SUFFIX}\033[0m"
        geo_v="$(echo "$geotype" | awk -F "." '{print $1}')_v"
        setconfig "$geo_v" "$GeoIP_v"
    fi
    sleep 1
}

getcustgeo() {
    line_break
    separator_line "="
    content_line "$UPG_GEO_LINKING"
    github_accel_webget "$TMPDIR"/"$geoname" "$custgeolink"
    if [ "$?" = "1" ]; then
        content_line "\033[31m$UPG_DOWNLOAD_FAIL\033[0m"
        error_down
    else
        echo "$geoname" | grep -Eq '.mrs|.srs' && {
            geofile='ruleset/'
            [ ! -d "$BINDIR"/ruleset ] && mkdir -p "$BINDIR"/ruleset
        }
        mv -f "$TMPDIR"/"${geoname}" "$BINDIR"/"${geofile}""${geoname}"
        content_line "\033[32m${UPG_GEO_OK_PREFIX}${geotype}${UPG_GEO_OK_SUFFIX}\033[0m"
        separator_line "="
    fi
    sleep 1
}

checkcustgeo() {
    while true; do
        [ "$api_tag" = "latest" ] && api_url=latest || api_url="tags/$api_tag"
        [ ! -s "$TMPDIR"/geo.list ] && {
            comp_box "\033[32m$UPG_GEO_FIND_TITLE\033[0m"
            github_accel_webget "$TMPDIR"/github_api "https://api.github.com/repos/$project/releases/$api_url"
            release_tag=$(cat "$TMPDIR"/github_api | grep '"tag_name":' | awk -F '"' '{print $4}')
            cat "$TMPDIR"/github_api | grep "browser_download_url" | grep -oE 'releases/download.*' | grep -oiE 'geosite.*\.dat"$|country.*\.mmdb"$|.*.mrs|.*.srs' | sed 's|.*/||' | sed 's/"//' >"$TMPDIR"/geo.list
            rm -rf "$TMPDIR"/github_api
        }
        if [ -s "$TMPDIR"/geo.list ]; then
            comp_box "$UPG_GEO_SELECT"
            awk '{print NR") "$1}' "$TMPDIR/geo.list" |
                while IFS= read -r line; do
                    content_line "$line"
                done
            content_line ""
            content_line "0) $COMMON_BACK"
            separator_line "="
            read -r -p "$COMMON_INPUT> " num
            case "$num" in
            "" | 0)
                break
                ;;
            *[!0-9]*)
                errornum
                ;;
            *)
                if [ "$num" -le "$(wc -l < "$TMPDIR/geo.list")" ]; then
                    geotype=$(sed -n "$num"p "$TMPDIR"/geo.list)
                    echo "$geotype" | grep -qiE 'GeoSite\.dat' && geoname=GeoSite.dat
                    echo "$geotype" | grep -qiE 'Country\.mmdb' && geoname=Country.mmdb
                    echo "$geotype" | grep -qiE '\.(srs|mrs)$' && geoname="$geotype"
                    custgeolink=https://github.com/${project}/releases/download/${release_tag}/${geotype}
                    getcustgeo
                else
                    errornum
                    break
                fi
                ;;
            esac
        else
            msg_alert "\033[31m$UPG_CORE_CHECK_FAIL_HINT\033[0m"
        fi
    done
}

# 下载自定义数据库文件
setcustgeo() {
    while true; do
        rm -rf "$TMPDIR"/geo.list
        comp_box "\033[36m$UPG_GEO_CUSTOM_HINT\033[0m" \
            "\033[32m$UPG_GEO_CUSTOM_HINT2\033[0m" \
            "\033[31m$UPG_GEO_CUSTOM_HINT3\033[0m" \
            "\033[33m$UPG_GEO_CUSTOM_HINT4\033[0m"

        content_line "\033[0m$UPG_GEO_SOURCE_TITLE\033[0m"
        separator_line "-"
        content_line "1) \033[36;4mhttps://github.com/MetaCubeX/meta-rules-dat\033[0m"
        sub_content_line "$UPG_GEO_LOCAL_ONLY1"

        content_line "2) \033[36;4mhttps://github.com/DustinWin/ruleset_geodata\033[0m"
        sub_content_line "$UPG_GEO_LOCAL_ONLY1"

        content_line "3) \033[36;4mhttps://github.com/DustinWin/ruleset_geodata\033[0m"
        sub_content_line "$UPG_GEO_LOCAL_ONLY2"

        content_line "4) \033[36;4mhttps://github.com/DustinWin/ruleset_geodata\033[0m"
        sub_content_line "$UPG_GEO_LOCAL_ONLY3"

        content_line "5) \033[36;4mhttps://github.com/Loyalsoldier/geoip\033[0m"
        sub_content_line "$UPG_GEO_LOCAL_ONLY4"

        content_line "$UPG_GEO_CUSTOM_LINK"
        content_line ""
        content_line "0) $COMMON_BACK"
        separator_line "="
        read -r -p "$COMMON_INPUT> " num
        case "$num" in
        "" | 0)
            break
            ;;
        1)
            project=MetaCubeX/meta-rules-dat
            api_tag=latest
            checkcustgeo
            ;;
        2)
            project=DustinWin/ruleset_geodata
            api_tag=mihomo-geodata
            checkcustgeo
            ;;
        3)
            project=DustinWin/ruleset_geodata
            api_tag=sing-box-ruleset
            checkcustgeo
            ;;
        4)
            project=DustinWin/ruleset_geodata
            api_tag=mihomo-ruleset
            checkcustgeo
            ;;
        5)
            project=Loyalsoldier/geoip
            api_tag=latest
            checkcustgeo
            ;;
        9)
            line_break
            read -r -p "$UPG_GEO_LINK_HINT" link
            [ -n "$link" ] && custgeolink="$link"
            getgeo
            ;;
        *)
            errornum
            ;;
        esac
    done
}

setgeo() {
    while true; do
        . $CFG_PATH >/dev/null
        [ -n "$cn_mini_v" ] && geo_type_des=$UPG_GEO_TYPE_LITE || geo_type_des=$UPG_GEO_TYPE_FULL
        comp_box "\033[33m$UPG_GEO_CHOOSE_HINT\033[0m" \
            "$UPG_GEO_LATEST\033[32m$GeoIP_v\033[0m" \
            "" \
            "$UPG_GEO_CHOOSE"

        btm_box "$UPG_GEO_ITEM1	\033[33m$china_ip_list_v\033[0m" \
            "$UPG_GEO_ITEM2	\033[33m$china_ipv6_list_v\033[0m" \
            "" \
            "$UPG_GEO_ITEM3	\033[33m$cn_mini_v\033[0m" \
            "$UPG_GEO_ITEM4	\033[33m$geosite_v\033[0m" \
            "" \
            "$UPG_GEO_ITEM5" \
            "$UPG_GEO_ITEM6" \
            "" \
            "$UPG_GEO_ITEM8" \
            "$UPG_GEO_ITEM9" \
            "" \
            "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " num
        case "$num" in
        "" | 0)
            break
            ;;
        1)
            geotype=china_ip_list.txt
            geoname=cn_ip.txt
            getgeo
            ;;
        2)
            geotype=china_ipv6_list.txt
            geoname=cn_ipv6.txt
            getgeo
            ;;
        3)
            geotype=cn_mini.mmdb
            geoname=Country.mmdb
            getgeo
            ;;
        4)
            geotype=geosite.dat
            geoname=GeoSite.dat
            getgeo
            ;;
        5)
            geotype=mrs.tar.gz
            geoname=mrs.tar.gz
            getgeo
            ;;
        6)
            geotype=srs.tar.gz
            geoname=srs.tar.gz
            getgeo
            ;;
        8)
            setcustgeo
            ;;
        9)
            while true; do
                comp_box "\033[33m${UPG_GEO_CLEAN_HINT1_PREFIX}${CRASHDIR}${UPG_GEO_CLEAN_HINT1_SUFFIX}\033[0m" \
                    "$UPG_GEO_CLEAN_HINT2"
                btm_box "1) $UPG_GEO_CLEAN_CONFIRM" \
                    "0) $COMMON_BACK"
                read -r -p "$COMMON_INPUT> " res
                case "$res" in
                "" | 0)
                    break
                    ;;
                1)
                    for file in cn_ip.txt cn_ipv6.txt *.mmdb *.metadb *.dat geoip.db geosite.db; do
                        rm -rf "$CRASHDIR"/$file
                    done
                    for var in Country_v cn_mini_v china_ip_list_v china_ipv6_list_v geosite_v geoip_cn_v geosite_cn_v mrs_geosite_cn_v srs_geoip_cn_v srs_geosite_cn_v mrs_v srs_v; do
                        setconfig $var
                    done
                    rm -rf "$CRASHDIR"/ruleset/*
                    msg_alert "\033[33m$UPG_GEO_CLEAN_OK\033[0m"
                    break
                    ;;
                *)
                    errornum
                    ;;
                esac
            done
            ;;
        *)
            errornum
            ;;
        esac
    done
}

# Dashboard
getdb() {
    dblink="${update_url}/"
    line_break
    separator_line "="
    content_line "$UPG_DB_GETTING"
    get_bin "$TMPDIR"/clashdb.tar.gz bin/dashboard/${db_type}.tar.gz
    if [ "$?" = "1" ]; then
        content_line "\033[31m$UPG_DOWNLOAD_FAIL\033[0m"
        error_down
        return 1
    else
        content_line "\033[33m$UPG_DB_DOWNLOAD_OK\033[0m"
        mkdir -p "$dbdir" >/dev/null
        tar -zxf "$TMPDIR/clashdb.tar.gz" ${tar_para} -C "$dbdir" >/dev/null
        if [ $? -ne 0 ]; then
            content_line "$UPG_EXTRACT_FAIL"
            separator_line "="
            line_break
            sleep 1
            rm -rf "$TMPDIR"/clashfm.tar.gz
            exit 1
        fi

        #修改默认host和端口
        if [ "$db_type" = "clashdb" -o "$db_type" = "meta_db" -o "$db_type" = "zashboard" ]; then
            sed -i "s/127.0.0.1/${host}/g" "$dbdir"/assets/*.js
            sed -i "s/9090/${db_port}/g" "$dbdir"/assets/*.js
        elif [ "$db_type" = "meta_xd" ]; then
            sed -i "s/127.0.0.1:9090/${host}:${db_port}/g" "$dbdir"/_nuxt/*.js
        else
            sed -i "s/127.0.0.1:9090/${host}:${db_port}/g" "$dbdir"/*.html
        fi
        #写入配置文件
        setconfig hostdir "'$hostdir'"
        content_line "\033[32m$UPG_DB_OK\033[0m"
        content_line "\033[36m$UPG_DB_REFRESH_HINT\033[0m"
        separator_line "="
        sleep 1
        rm -rf "$TMPDIR"/clashdb.tar.gz
    fi
    sleep 1
}

dbdir() {
    if [ -f /www/clash/CNAME ] || [ -f "$CRASHDIR"/ui/CNAME ]; then
        comp_box "\033[33m$UPG_DB_INSTALLED\033[0m"
        btm_box "$UPG_DB_UPGRADE" \
            "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " res
        if [ "$res" = 1 ]; then
            rm -rf "$BINDIR"/ui
            [ -f /www/clash/CNAME ] && rm -rf /www/clash && dbdir=/www/clash
            [ -f "$CRASHDIR"/ui/CNAME ] && rm -rf "$CRASHDIR"/ui && dbdir="$CRASHDIR"/ui
            getdb
        else
            msg_alert "\033[33m$UPG_DB_CANCEL\033[0m"
            return 1
        fi
    elif [ -w /www ] && [ -n "$(pidof nginx)" ]; then
        comp_box "$UPG_DB_DIR_SELECT"
        btm_box "${UPG_DB_DIR_1_PREFIX}${CRASHDIR}${UPG_DB_DIR_1_SUFFIX}" \
            "$UPG_DB_DIR_2" \
            "" \
            "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " num
        case "$num" in
        "" | 0)
            return 0
            ;;
        1)
            dbdir="$CRASHDIR"/ui
            hostdir=": $db_port/ui"
            getdb
            ;;
        2)
            dbdir=/www/clash
            hostdir='/clash'
            getdb
            ;;
        *)
            errornum
            return 1
            ;;
        esac
    else
        dbdir="$CRASHDIR"/ui
        hostdir=":$db_port/ui"
        getdb
    fi
}

setdb() {
    while true; do
        comp_box "\033[36m$UPG_DB_TITLE\033[0m" \
            "\033[32m$UPG_DB_TITLE2\033[0m" \
            "" \
            "$UPG_DB_SELECT"
        btm_box "$UPG_DB_WIP" \
            "$UPG_DB_INSTALL_1" \
            "$UPG_DB_INSTALL_2" \
            "$UPG_DB_INSTALL_3" \
            "$UPG_DB_OLD" \
            "$UPG_DB_INSTALL_4" \
            "$UPG_DB_INSTALL_5" \
            "$UPG_DB_INSTALL_6" \
            "$UPG_DB_UNINSTALL" \
            "" \
            "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " num
        case "$num" in
        "" | 0)
            break
            ;;
        1)
            db_type=zashboard
            setconfig external_ui_url "https://github.com/Zephyruso/zashboard/releases/latest/download/dist-cdn-fonts.zip"
            dbdir
            ;;
        2)
            db_type=meta_xd
            setconfig external_ui_url "https://raw.githubusercontent.com/juewuy/ShellCrash/update/bin/dashboard/meta_xd.tar.gz"
            dbdir
            ;;
        3)
            db_type=meta_yacd
            dbdir
            ;;
        4)
            db_type=clashdb
            dbdir
            ;;
        5)
            db_type=meta_db
            dbdir
            ;;
        6)
            db_type=yacd
            dbdir
            ;;
        9)
            while true; do
                comp_box "$UPG_DB_UNINSTALL_CONFIRM"
                btm_box "$UPG_DB_UNINSTALL_YES" \
                    "0) $COMMON_BACK"
                read -r -p "$COMMON_INPUT> " res
                case "$res" in
                "" | 0)
                    break
                    ;;
                1)
                    rm -rf /www/clash
                    rm -rf "$CRASHDIR"/ui
                    rm -rf "$BINDIR"/ui
                    msg_alert "\033[31m$UPG_DB_UNINSTALL_OK\033[0m"
                    break
                    ;;
                *)
                    errornum
                    ;;
                esac
            done
            ;;
        *)
            errornum
            ;;
        esac
    done
}

# 根证书
getcrt() {
    line_break
    separator_line "="
    content_line "$UPG_DB_GETTING"
    get_bin "$TMPDIR"/ca-certificates.crt bin/fix/ca-certificates.crt echooff
    if [ "$?" = "1" ]; then
        content_line "\033[31m$UPG_DOWNLOAD_FAIL\033[0m"
        error_down
    else
        [ "$systype" = 'mi_snapshot' ] && cp -f "$TMPDIR"/ca-certificates.crt "$CRASHDIR"/tools #镜像化设备特殊处理
        [ -f "$openssldir"/certs ] && rm -rf "$openssldir"/certs                                #如果certs不是目录而是文件则删除并创建目录
        mkdir -p "$openssldir"/certs
        mv -f "$TMPDIR"/ca-certificates.crt "$crtdir"
        webget /dev/null https://baidu.com echooff rediron skipceroff
        if [ "$?" = "1" ]; then
            export CURL_CA_BUNDLE="$crtdir"
            echo "export CURL_CA_BUNDLE=$crtdir" >>/etc/profile
        fi
        content_line "\033[32m$UPG_CRT_DB_OK\033[0m"
        separator_line "="
        sleep 1
    fi
}

setcrt() {
    while true; do
        openssldir="$(openssl version -d 2>&1 | awk -F '"' '{print $2}')"
        if [ -d "$openssldir/certs/" ]; then
            crtdir="$openssldir/certs/ca-certificates.crt"
        else
            crtdir="/etc/ssl/certs/ca-certificates.crt"
        fi

        if [ -n "$openssldir" ]; then
            line_break
            separator_line "="
            content_line "$UPG_CRT_TITLE1"
            content_line "\033[33m$UPG_CRT_TITLE2\033[0m"
            content_line "\033[31m$UPG_CRT_TITLE3\033[0m"
            if [ -f "$crtdir" ]; then
                content_line ""
                content_line "\033[33m$UPG_CRT_EXISTS\033[0m"
                content_line "\033[33m（$crtdir）\033[0m"
            fi
            separator_line "="

            if [ -f "$crtdir" ]; then
                content_line "$UPG_CRT_UPDATE"
            else
                content_line "$UPG_CRT_INSTALL"
            fi
            content_line "0) $COMMON_BACK"
            separator_line "="
            read -r -p "$COMMON_INPUT> " res
            case "$res" in
            "" | 0)
                break
                ;;
            1)
                getcrt
                break
                ;;
            *)
                errornum
                continue
                ;;
            esac

        else
            msg_alert "\033[33m$UPG_CRT_WARN\033[0m"
            break
        fi

    done
}

# 写入配置文件
saveserver() {
    setconfig update_url "'$update_url'"
    setconfig url_id "$url_id"
    setconfig release_type "$release_type"
    version_new=''
    checkupdate=''
    msg_alert -t 0 "\033[32m$UPG_SOURCE_SWITCH_OK\033[0m"
}

set_github_accel() {
    local next_accel accel_choice
    while true; do
        top_box "\033[1;36m$UPG_ACCEL_TITLE\033[0m" \
            "$UPG_ACCEL_CURRENT${github_accel:-$UPG_ACCEL_DIRECT}"
        separator_line "-"
        content_line "$UPG_ACCEL_TRUST"
        btm_box "1) $UPG_ACCEL_DIRECT" "2) https://gh-proxy.com" \
            "3) $UPG_ACCEL_CUSTOM" "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " accel_choice || return 1
        case "$accel_choice" in
            ''|0) return 1 ;;
            1) next_accel='' ;;
            2) next_accel=https://gh-proxy.com ;;
            3)
                comp_box "$UPG_ACCEL_EXAMPLE"
                IFS= read -r -p "$UPG_ACCEL_INPUT" next_accel || return 1
                case "$next_accel" in ''|0) continue ;; esac
                if ! github_accel_valid "$next_accel"; then
                    msg_alert "\033[31m$UPG_ACCEL_INVALID\033[0m"
                    continue
                fi
                next_accel=${next_accel%/}
                ;;
            *) errornum; continue ;;
        esac
        if [ -n "$next_accel" ] && ! command -v curl >/dev/null; then
            msg_alert "$UPG_ACCEL_CURL"
        fi
        setconfig github_accel "'$next_accel'" || return 1
        github_accel=$next_accel
        version_new=''
        checkupdate=''
        common_success
        return 0
    done
}

# 安装源
setserver() {
    while true; do
        line_break
        LISTFILE="$CRASHDIR"/configs/servers_"$i18n".list
        [ -z "$release_type" ] && release_name=$UPG_SOURCE_DEV_TEXT
        [ -n "$release_type" ] && release_name="$release_type$UPG_SOURCE_ROLLBACK_TAG"
        [ "$release_type" = stable ] && release_name=$UPG_SOURCE_STABLE_TEXT
        [ "$release_type" = master ] && release_name=$UPG_SOURCE_MASTER_TEXT
        [ "$release_type" = dev ] && release_name=$UPG_SOURCE_DEV_TEXT
        [ -n "$url_id" ] && url_name=$(awk -v id="$url_id" '$1==id {print $2; exit}' "$LISTFILE") || url_name="$update_url"
        top_box "\033[1;36m$UPG_SOURCE_TITLE\033[0m" \
            "$UPG_SOURCE_CUR_VER$release_name" \
            "$UPG_SOURCE_CUR_URL${url_name:-$UPG_SOURCE_FORK_DEFAULT}" \
            "$UPG_ACCEL_CURRENT${github_accel:-$UPG_ACCEL_DIRECT}"
        separator_line "-"

        awk '$1 ~ /^[12][0-9][0-9]$/ {print ++i ") " $2}' "$LISTFILE" |
            while IFS= read -r line; do
                content_line "$line"
            done

        btm_box "" \
            "$UPG_SOURCE_SWITCH_STABLE" \
            "$UPG_SOURCE_SWITCH_MASTER" \
            "$UPG_SOURCE_SWITCH_DEV" \
            "" \
            "$UPG_SOURCE_CUSTOM" \
            "$UPG_SOURCE_ROLLBACK" \
            "$UPG_ACCEL_MENU" \
            "" \
            "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " num
        case "$num" in
        "" | 0)
            checkupdate=false
            break
            ;;
        [1-9]|[1-9][0-9])
            url_id_new=$(awk -v n="$num" '$1 ~ /^[12][0-9][0-9]$/ && ++i == n {print $1; exit}' "$LISTFILE")
            if [ -z "$url_id_new" ]; then
                errornum
                continue
            elif [ "$url_id_new" -ge 200 ]; then
                update_url=$(awk -v id="$url_id_new" '$1==id {print $3; exit}' "$LISTFILE")
                url_id=''
                saveserver
                break
            else
                # Older fork installations stored just the URL, sometimes with
                # a stale upstream channel. Preserve the fork when changing CDN.
                case "$update_url" in
                    https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev|https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev/) release_type=dev ;;
                esac
                url_id=$url_id_new
                update_url=''
                saveserver
                break
            fi
            ;;
        a)
            release_type=stable
            [ -z "$url_id" ] && url_id=101
            saveserver
            ;;
        b)
            release_type=master
            [ -z "$url_id" ] && url_id=101
            saveserver
            ;;
        c)
            while true; do
                comp_box "\033[33m$UPG_SOURCE_DEV_WARN1\033[0m" \
                    "\033[33m$UPG_SOURCE_DEV_WARN2\033[0m" \
                    "$UPG_SOURCE_DEV_WARN3"
                content_line "$UPG_SOURCE_DEV_CONFIRM"
                separator_line "-"
                btm_box "$UPG_SOURCE_DEV_YES" \
                    "0) $COMMON_BACK"
                read -r -p "$COMMON_INPUT> " res
                case "$res" in
                "" | 0)
                    break
                    ;;
                1)
                    release_type=dev
                    [ -z "$url_id" ] && url_id=101
                    saveserver
                    break
                    ;;
                *)
                    errornum
                    ;;
                esac
            done
            ;;
        d)
            comp_box "\033[36m$UPG_SOURCE_CUSTOM_HINT\033[0m" \
                "$UPG_SOURCE_CUSTOM_HINT2"
            IFS= read -r -p "$UPG_SOURCE_CUSTOM_INPUT" source_input || return 1
            case "$source_input" in ''|0) continue ;; esac
            case "$source_input" in
                *"'"*) msg_alert "$UPG_SOURCE_INVALID"; continue ;;
            esac
            update_url=${source_input%/}
            url_id=''
            release_type=''
            saveserver
            break
            ;;
        f)
            if set_github_accel; then break; fi
            ;;
        e)
            if [ -n "$url_id" ] && [ "$url_id" -lt 200 ]; then
                line_break
                separator_line "="
                content_line "\033[32m$UPG_SOURCE_VER_GETTING\033[0m"
                if github_accel_webget "$TMPDIR/tags" https://api.github.com/repos/juewuy/ShellCrash/tags echooff; then
                    list=$(grep -E '"name": "[0-9]' "$TMPDIR/tags" | cut -d '"' -f4)
                    rm -f "$TMPDIR/tags"
                    if [ -z "$list" ]; then
                        msg_alert "$UPG_SOURCE_ROLLBACK_FAIL"
                        continue
                    fi
                    content_line "\033[32m$UPG_SOURCE_VER_OK\033[0m"
                    separator_line "="

                    line_break
                    separator_line "="
                    content_line "\033[31m$UPG_SOURCE_ROLLBACK_SELECT\033[0m"
                    list_box "$list"
                    btm_box "" \
                        "0) $COMMON_BACK"
                    read -r -p "$COMMON_INPUT> " num
                    if [ -z "$num" ] || [ "$num" = 0 ]; then
                        continue
                    elif [ "$num" -le $(echo "$list" | awk 'END{print NR}') ]; then
                        release_type=$(echo "$list" | sed -n "$num"p)
                        update_url=''
                        saveserver
                    else
                        errornum
                        continue
                    fi
                else
                    content_line "\033[31m$UPG_SOURCE_ROLLBACK_FAIL\033[0m"
                    separator_line "="
                    sleep 1
                    continue
                fi
            else
                msg_alert "\033[31m$UPG_SOURCE_ROLLBACK_NOTSUP\033[0m" \
                    "\033[31m$UPG_SOURCE_ROLLBACK_HINT\033[0m"
                continue
            fi
            ;;
        *)
            errornum
            ;;
        esac
    done
}
