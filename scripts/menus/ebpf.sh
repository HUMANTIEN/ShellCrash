#!/bin/sh

ebpf_menu_scope_label() {
    case "$1" in
        1) printf '%s\n' "$SET_EBPF_SHARED" ;;
        2) printf '%s\n' "$SET_EBPF_LOCAL" ;;
        3) printf '%s\n' "$SET_EBPF_HYBRID" ;;
        *) printf '%s\n' "$COMMON_UNSET" ;;
    esac
}

ebpf_menu_target_scope() {
    case "${firewall_area:-}" in
        1|2|3) printf '%s\n' "$firewall_area" ;;
        *) printf '1\n' ;;
    esac
}

ebpf_menu_check() {
    if [ "$crashcore" != meta ]; then
        msg_alert -t 3 "$SET_EBPF_CORE_REQUIRED"
        return 1
    fi
    if [ "$disoverride" = 1 ]; then
        msg_alert -t 3 "$SET_EBPF_OVERRIDE_REQUIRED"
        return 1
    fi
}

# Resolve automatically discovered selectors only in the validation process.
# Leave both stored lists empty so startup can discover the current LAN.
ebpf_menu_validate() (
    firewall_area=$1
    . "$CRASHDIR/libs/ebpf_config.sh" || return 1
    . "$CRASHDIR/libs/ebpf_lan.sh" || return 1
    if ! ebpf_lan_resolve "${2:-}"; then
        printf '%s\n' "$SET_EBPF_LAN_FAILURE" >&2
        return 1
    fi
    ebpf_validate_config || return 1
    if [ "${ebpf_lan_kind:-}" = one-arm ]; then
        printf '%s\n' "$SET_EBPF_ONE_ARM"
    fi
)

set_ebpf_mode() {
    local target_scope feedback
    ebpf_menu_check || return 1
    target_scope=${2:-$(ebpf_menu_target_scope)}
    if ! feedback=$(ebpf_menu_validate "$target_scope" "${1:-}" 2>&1); then
        msg_alert -t 3 "\033[31m$feedback\033[0m" "$SET_EBPF_ADVANCED_HINT"
        return 1
    fi
    if ! setconfig firewall_area "$target_scope" || ! setconfig redir_mod Ebpf; then
        common_failed
        return 1
    fi
    firewall_area=$target_scope
    redir_mod=Ebpf
    ebpf_menu_success "$feedback"
}

choose_ebpf_mode() {
    local choice current
    ebpf_menu_check || return 1
    current=$(ebpf_menu_scope_label "$(ebpf_menu_target_scope)")
    comp_box "$SET_REDIR_EBPF — $SET_EBPF_SCOPE" "$SET_FW_AREA_CURRENT$current"
    if [ -n "${ebpf_tailscale_clients:-}" ]; then
        tui_choice 1 "$SET_EBPF_SHARED"
        content_line "$SET_EBPF_TAILSCALE_SCOPE_NOTE"
    else
        tui_choice 1 "$SET_EBPF_SHARED"
        tui_choice 2 "$SET_EBPF_LOCAL"
        tui_choice 3 "$SET_EBPF_HYBRID"
    fi
    btm_box "0) $COMMON_BACK"
    read -r -p "$COMMON_INPUT> " choice || return 0
    case "$choice" in
        ''|0) return 0 ;;
        1|2|3) set_ebpf_mode "${1:-}" "$choice" ;;
        *) errornum; return 1 ;;
    esac
}

set_ebpf_scope() {
    local feedback
    ebpf_menu_check || return 1
    if ! feedback=$(ebpf_menu_validate "$1" "${2:-}" 2>&1); then
        msg_alert -t 3 "\033[31m$feedback\033[0m" "$SET_EBPF_ADVANCED_HINT"
        return 1
    fi
    if ! setconfig firewall_area "$1"; then
        common_failed
        return 1
    fi
    firewall_area=$1
    ebpf_menu_success "$feedback"
}

ebpf_menu_success() {
    if [ -n "$1" ]; then
        msg_alert "\033[32m$COMMON_SUCCESS\033[0m" "$SET_REDIR_RESTART_HINT" "\033[33m$1\033[0m"
    else
        msg_alert "\033[32m$COMMON_SUCCESS\033[0m" "$SET_REDIR_RESTART_HINT"
    fi
}

set_ebpf_advanced() {
    ebpf_menu_check || return 1
    ebpf_advanced_menu "$(ebpf_menu_target_scope)" "${1:-}" || return 1
    . "${CFG_PATH:-$CRASHDIR/configs/ShellCrash.cfg}"
}

# setconfig writes the second argument as a shell assignment expression.
ebpf_menu_save_value() {
    setconfig "$1" "'$(printf '%s' "$2" | sed "s/'/'\\\\''/g")'"
}

# Stage routing parameters in a subshell without changing mode or scope.
ebpf_advanced_menu() (
    . "$CRASHDIR/libs/ebpf_lan.sh" || return 1
    target_scope=$1
    tailnet_edited=
    ebpf_local_plane=${ebpf_local_plane:-tc}
    scope_desc=$(ebpf_menu_scope_label "$target_scope")

    while true; do
        if ebpf_lan_is_auto; then
            interfaces_desc=$SET_EBPF_AUTO
            cidrs_desc=$SET_EBPF_AUTO
        else
            interfaces_desc=${ebpf_interfaces:-$COMMON_UNSET}
            cidrs_desc=${ebpf_source_cidrs:-$COMMON_UNSET}
        fi
        line_break
        separator_line "="
        tui_section "$SET_EBPF_ADVANCED"
        content_line "$SET_EBPF_SCOPE: \033[36m$scope_desc\033[0m"
        separator_line "-"
        content_line "4) $SET_EBPF_INTERFACES：\033[36m$interfaces_desc\033[0m"
        content_line "5) $SET_EBPF_CIDRS：\033[36m$cidrs_desc\033[0m"
        content_line "6) $SET_EBPF_LOCAL_PLANE：\033[36m$ebpf_local_plane\033[0m"
        if [ "$ebpf_local_plane" = cgroup ]; then
            if [ "$target_scope" = 3 ]; then
                cgroup_desc=${ebpf_cgroup_path:-$COMMON_UNSET}
            else
                cgroup_desc=${ebpf_cgroup_path:-$SET_EBPF_AUTO}
            fi
            content_line "7) $SET_EBPF_CGROUP：\033[36m$cgroup_desc\033[0m"
        fi
        tui_choice 8 "$SET_EBPF_TAILSCALE: \033[36m${ebpf_tailscale_clients:-$COMMON_UNSET}\033[0m"
        btm_box "a) $SET_EBPF_LAN_AUTO" "h) $SET_EBPF_HELP" "s) $SET_EBPF_APPLY" "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " num || return 1
        case "$num" in
            ''|0) return 1 ;;
            4)
                comp_box "$SET_EBPF_INTERFACES_HINT"
                IFS= read -r -p "$COMMON_INPUT> " ebpf_interfaces || return 1
                ;;
            5)
                comp_box "$SET_EBPF_CIDRS_HINT"
                IFS= read -r -p "$COMMON_INPUT> " ebpf_source_cidrs || return 1
                ;;
            6)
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
            7)
                if [ "$ebpf_local_plane" != cgroup ]; then
                    errornum
                    continue
                fi
                if [ "$target_scope" = 3 ]; then
                    comp_box "$SET_EBPF_CGROUP_HYBRID_HINT"
                else
                    comp_box "$SET_EBPF_CGROUP_HINT"
                fi
                IFS= read -r -p "$COMMON_INPUT> " ebpf_cgroup_path || return 1
                ;;
            8)
                comp_box "$SET_EBPF_TAILSCALE_HINT"
                IFS= read -r -p "$COMMON_INPUT> " ebpf_tailscale_clients || return 1
                tailnet_edited=1
                ;;
            a)
                ebpf_interfaces= ebpf_source_cidrs=
                ;;
            h)
                comp_box "$SET_EBPF_LAN_AUTO_NOTE" "$SET_EBPF_ONE_ARM" "$SET_EBPF_IPV6_NOTE" \
                    "$SET_EBPF_TC_HINT" "$SET_EBPF_CGROUP_HYBRID_HINT" "$SET_EBPF_ACCESS_NOTE" \
                    "$SET_EBPF_CORE_AUTO" "$SET_EBPF_CORE_MANUAL" "$CRASHDIR/CrashCore.ebpf" \
                    "$SET_EBPF_DEPS" "$SET_EBPF_REQUIREMENTS" "$SET_EBPF_CANCEL_HINT" "0) $COMMON_BACK"
                read -r -p "$COMMON_INPUT> " num || return 1
                ;;
            s)
                validation_scope=$target_scope
                # A local-only profile can prepare manual LAN selectors for a future scope change.
                if [ "$target_scope" = 2 ] && ! ebpf_lan_is_auto; then
                    validation_scope=1
                fi
                if ! feedback=$(ebpf_menu_validate "$validation_scope" "${2:-}" 2>&1); then
                    msg_alert -t 3 "\033[31m$feedback\033[0m"
                    continue
                fi
                if ebpf_menu_save_value ebpf_interfaces "$ebpf_interfaces" &&
                    ebpf_menu_save_value ebpf_source_cidrs "$ebpf_source_cidrs" &&
                    ebpf_menu_save_value ebpf_cgroup_path "$ebpf_cgroup_path" &&
                    setconfig ebpf_local_plane "$ebpf_local_plane" &&
                    { [ -z "$tailnet_edited" ] || ebpf_menu_save_value ebpf_tailscale_clients "$ebpf_tailscale_clients"; }; then
                    ebpf_menu_success "$feedback"
                    return 0
                fi
                common_failed
                return 1
                ;;
            *) errornum ;;
        esac
    done
)
