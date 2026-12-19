#!/bin/sh

# Stage all edits in a subshell. Cancel or failed validation must not change
# either the running menu's settings or ShellCrash.cfg.
set_ebpf() {
    if [ "$crashcore" != meta ]; then
        msg_alert -t 3 "$SET_EBPF_CORE_REQUIRED"
        return 1
    fi
    if ebpf_config_menu "${1:-}"; then
        . "$CRASHDIR/configs/ShellCrash.cfg"
        msg_alert "\033[32m$COMMON_SUCCESS\033[0m" "$SET_REDIR_RESTART_HINT"
    else
        return 1
    fi
}

# setconfig writes the second argument as a shell assignment expression.
ebpf_menu_save_value() {
    setconfig "$1" "'$(printf '%s' "$2" | sed "s/'/'\\\\''/g")'"
}

ebpf_config_menu() (
    . "$CRASHDIR/libs/ebpf_config.sh" || return 1
    . "$CRASHDIR/libs/ebpf_lan.sh" || return 1
    if [ -n "$1" ]; then
        firewall_area=$1
    elif [ "$redir_mod" != Ebpf ]; then
        firewall_area=''
    fi
    redir_mod=Ebpf
    ebpf_local_plane=${ebpf_local_plane:-tc}
    [ "$ebpf_local_plane" = tc ] && ebpf_cgroup_path=''
    lan_checked=

    while true; do
        if ebpf_lan_is_auto; then
            if [ "$lan_checked" != 1 ] && [ "$firewall_area" != 2 ]; then
                lan_checked=1
                lan_detected=$(ebpf_lan_detect "${2:-}") || lan_detected=
                IFS=' ' read -r lan_kind lan_device lan_cidrs <<EOF
$lan_detected
EOF
                if [ -z "$firewall_area" ] && [ -n "$lan_device" ]; then
                    firewall_area=1
                fi
            fi
            selector_mode=$SET_EBPF_AUTO
            interfaces_desc=${lan_device:-$SET_EBPF_NOT_DETECTED}
            cidrs_desc=${lan_cidrs:-$SET_EBPF_NOT_DETECTED}
        else
            selector_mode=$SET_EBPF_MANUAL
            interfaces_desc=${ebpf_interfaces:-$COMMON_UNSET}
            cidrs_desc=${ebpf_source_cidrs:-$COMMON_UNSET}
        fi
        case "$firewall_area" in
            1) scope_desc=$SET_EBPF_SHARED ;;
            2) scope_desc=$SET_EBPF_LOCAL ;;
            3) scope_desc=$SET_EBPF_HYBRID ;;
            *) scope_desc=$COMMON_UNSET ;;
        esac
        line_break
        separator_line "="
        tui_section "$SET_REDIR_EBPF"
        content_line "$SET_EBPF_SCOPE: \033[36m$scope_desc\033[0m"
        separator_line "-"
        tui_choice 1 "$SET_EBPF_SHARED"
        tui_choice 2 "$SET_EBPF_LOCAL"
        tui_choice 3 "$SET_EBPF_HYBRID"
        case "$firewall_area" in
            1|3)
                content_line "4) $SET_EBPF_INTERFACES ($selector_mode)：\033[36m$interfaces_desc\033[0m"
                content_line "5) $SET_EBPF_CIDRS ($selector_mode)：\033[36m$cidrs_desc\033[0m"
                if ebpf_lan_is_auto; then
                    if [ -z "$lan_device" ]; then
                        content_line "\033[33m$SET_EBPF_LAN_FAILURE\033[0m"
                    elif [ "$lan_kind" = one-arm ]; then
                        content_line "\033[33m$SET_EBPF_ONE_ARM\033[0m"
                    fi
                fi
                ;;
            '')
                ebpf_lan_is_auto && content_line "\033[33m$SET_EBPF_LAN_FAILURE\033[0m"
                ;;
        esac
        case "$firewall_area" in
            2|3)
                content_line "6) $SET_EBPF_LOCAL_PLANE：\033[36m$ebpf_local_plane\033[0m"
                if [ "$ebpf_local_plane" = cgroup ]; then
                    if [ "$firewall_area" = 3 ]; then
                        cgroup_desc=${ebpf_cgroup_path:-$COMMON_UNSET}
                    else
                        cgroup_desc=${ebpf_cgroup_path:-$SET_EBPF_AUTO}
                    fi
                    content_line "7) $SET_EBPF_CGROUP：\033[36m$cgroup_desc\033[0m"
                fi
                ;;
        esac
        case "$firewall_area" in
            1|3) content_line "8) $SET_EBPF_DNS_PROFILES：\033[36m${ebpf_dns_profiles:-$COMMON_UNSET}\033[0m" ;;
        esac
        content_line "9) $SET_EBPF_DNS_IPV6：\033[36m${ebpf_dns_ipv6:-$SET_EBPF_DNS_IPV6_DEFAULT}\033[0m"
        btm_box "a) $SET_EBPF_LAN_AUTO" "h) $SET_EBPF_HELP" "s) $SET_EBPF_APPLY" "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " num || return 1
        case "$num" in
            ''|0) return 1 ;;
            [1-3]) firewall_area=$num ;;
            4)
                case "$firewall_area" in
                    1|3)
                        comp_box "$SET_EBPF_INTERFACES_HINT"
                        IFS= read -r -p "$COMMON_INPUT> " ebpf_interfaces || return 1
                        ;;
                    *) errornum ;;
                esac
                ;;
            5)
                case "$firewall_area" in
                    1|3)
                        comp_box "$SET_EBPF_CIDRS_HINT"
                        IFS= read -r -p "$COMMON_INPUT> " ebpf_source_cidrs || return 1
                        ;;
                    *) errornum ;;
                esac
                ;;
            6)
                case "$firewall_area" in
                    2|3)
                        comp_box "$SET_EBPF_TC_HINT" "$SET_EBPF_CGROUP_HYBRID_HINT" \
                            "1) tc" "2) cgroup" "0) $COMMON_BACK"
                        read -r -p "$COMMON_INPUT> " num || return 1
                        case "$num" in
                            1) ebpf_local_plane=tc; ebpf_cgroup_path='' ;;
                            2) ebpf_local_plane=cgroup ;;
                            ''|0) ;;
                            *) errornum ;;
                        esac
                        ;;
                    *) errornum ;;
                esac
                ;;
            7)
                case "$firewall_area:$ebpf_local_plane" in
                    2:cgroup|3:cgroup)
                        if [ "$firewall_area" = 3 ]; then
                            comp_box "$SET_EBPF_CGROUP_HYBRID_HINT"
                        else
                            comp_box "$SET_EBPF_CGROUP_HINT"
                        fi
                        IFS= read -r -p "$COMMON_INPUT> " ebpf_cgroup_path || return 1
                        ;;
                    *) errornum ;;
                esac
                ;;
            8)
                case "$firewall_area" in
                    1|3)
                        comp_box "$SET_EBPF_DNS_PROFILES_HINT" "$SET_EBPF_DNS_POLICY_CORE"
                        IFS= read -r -p "$COMMON_INPUT> " ebpf_dns_profiles || return 1
                        ;;
                    *) errornum ;;
                esac
                ;;
            9)
                comp_box "$SET_EBPF_DNS_IPV6_HINT" "$SET_EBPF_DNS_POLICY_CORE" \
                    "1) $SET_EBPF_DNS_IPV6_DEFAULT" "2) off" "3) fake-ip" "0) $COMMON_BACK"
                read -r -p "$COMMON_INPUT> " num || return 1
                case "$num" in
                    1) ebpf_dns_ipv6='' ;;
                    2) ebpf_dns_ipv6=off ;;
                    3) ebpf_dns_ipv6=fake-ip ;;
                    ''|0) ;;
                    *) errornum ;;
                esac
                ;;
            a)
                ebpf_interfaces= ebpf_source_cidrs= lan_checked=
                ;;
            h)
                comp_box "$SET_EBPF_LAN_AUTO_NOTE" "$SET_EBPF_ONE_ARM" \
                    "$SET_EBPF_DNS_NOTE" "$SET_EBPF_DNS_LEGACY" "$SET_EBPF_IPV6_NOTE" \
                    "$SET_EBPF_TC_HINT" "$SET_EBPF_CGROUP_HYBRID_HINT" "$SET_EBPF_ACCESS_NOTE" \
                    "$SET_EBPF_CORE_AUTO" "$SET_EBPF_CORE_MANUAL" "$CRASHDIR/CrashCore.ebpf" \
                    "$SET_EBPF_DEPS" "$SET_EBPF_REQUIREMENTS" "$SET_EBPF_CANCEL_HINT" "0) $COMMON_BACK"
                read -r -p "$COMMON_INPUT> " num || return 1
                ;;
            s)
                if validation_error=$(
                    if ebpf_lan_is_auto && [ "$firewall_area" != 2 ]; then
                        if [ -z "$lan_device" ]; then
                            printf '%s\n' "$SET_EBPF_LAN_FAILURE"
                            exit 1
                        fi
                        ebpf_interfaces=$lan_device
                        ebpf_source_cidrs=$lan_cidrs
                    fi
                    ebpf_validate_config 2>&1
                ); then
                    ebpf_menu_save_value ebpf_interfaces "$ebpf_interfaces" &&
                    ebpf_menu_save_value ebpf_source_cidrs "$ebpf_source_cidrs" &&
                    ebpf_menu_save_value ebpf_dns_profiles "$ebpf_dns_profiles" &&
                    ebpf_menu_save_value ebpf_dns_ipv6 "$ebpf_dns_ipv6" &&
                    ebpf_menu_save_value ebpf_cgroup_path "$ebpf_cgroup_path" &&
                    setconfig ebpf_local_plane "$ebpf_local_plane" &&
                    setconfig firewall_area "$firewall_area" &&
                    setconfig redir_mod "$redir_mod" && return 0
                    common_failed
                    return 1
                else
                    msg_alert -t 3 "\033[31m$validation_error\033[0m"
                fi
                ;;
            *) errornum ;;
        esac
    done
)
