#!/bin/sh

. "$CRASHDIR/libs/leigod.sh"
. "$CRASHDIR/libs/ebpf_lan.sh"

leigod_menu_validate_clients() (
    ebpf_lan_resolve && leigod_validate_clients "$1" >/dev/null
)

leigod_menu_validate_map() {
    local map provider
    for map in $1; do
        provider=${map#*:}
        if ! { sed -n '/^rules:/,/^[a-z]/ { /^[a-z]/d; p; }' "$CRASHDIR/yamls/config.yaml" 2>/dev/null; cat "$CRASHDIR/yamls/rules.yaml" 2>/dev/null; } | leigod_rule_exists "$provider"; then
            msg_alert "$SET_LEIGOD_MAPPING_MISSING $provider"
            return 1
        fi
    done
}

set_leigod() {
    local choice next input maps sessions clients
    while true; do
        line_break
        separator_line "="
        tui_section "$SET_MENU_LEIGOD"
        content_line "$SET_LEIGOD_REQUIREMENTS"
        content_line "$SET_LEIGOD_USAGE"
        content_line "$SET_LEIGOD_DEPS"
        separator_line "-"
        tui_choice 1 "$SET_LEIGOD_TOGGLE: \033[36m${leigod_mode:-OFF}\033[0m"
        tui_choice 2 "$SET_LEIGOD_MAPPING: ${leigod_rule_map:-$SET_EBPF_AUTO}"
        tui_choice 3 "$SET_LEIGOD_SESSIONS"
        tui_choice 4 "$SET_LEIGOD_CLIENTS: ${leigod_clients:-$COMMON_UNSET}"
        btm_box "" "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " choice || return 0
        case "$choice" in
            ''|0) return 0 ;;
            1)
                next=OFF
                if [ "${leigod_mode:-OFF}" != ON ]; then
                    if [ "$redir_mod" != Ebpf ] || [ "$firewall_area" != 1 ] || [ "$crashcore" != meta ] || [ "$disoverride" = 1 ]; then
                        msg_alert "$SET_LEIGOD_REQUIREMENTS"
                        continue
                    fi
                    if ! leigod_menu_validate_clients "$leigod_clients"; then
                        msg_alert "$SET_LEIGOD_CLIENTS_INVALID"
                        continue
                    fi
                    if ! maps=$(leigod_mappings); then
                        msg_alert "$SET_LEIGOD_MAPPING_INVALID"
                        continue
                    fi
                    leigod_menu_validate_map "$maps" || continue
                    next=ON
                fi
                if setconfig leigod_mode "$next"; then
                    leigod_mode=$next
                    msg_alert "$COMMON_SUCCESS" "$SET_LEIGOD_RESTART"
                else
                    common_failed
                fi
                ;;
            2)
                comp_box "$SET_LEIGOD_MAPPING_HINT" "$SET_LEIGOD_SESSIONS"
                if sessions=$(leigod_sessions /tmp/acc/acc_core_conf.json) && [ -n "$sessions" ]; then
                    printf '%s\n' "$sessions"
                else
                    content_line "$SET_LEIGOD_NO_SESSION"
                fi
                IFS= read -r -p "$COMMON_INPUT> " input || return 0
                if ! maps=$(printf '%s\n' "$input" | awk '{for(i=1;i<=NF;i++){if($i !~ /^[A-Za-z0-9_-]+:[A-Za-z0-9_-]+$/) exit 1; if(!seen[$i]++){printf "%s%s", sep, $i; sep=" "}}}'); then
                    msg_alert "$SET_LEIGOD_MAPPING_INVALID"
                    continue
                fi
                leigod_menu_validate_map "$maps" || continue
                if setconfig leigod_rule_map "'$maps'"; then
                    leigod_rule_map=$maps
                    msg_alert "$COMMON_SUCCESS" "$SET_LEIGOD_RESTART"
                else
                    common_failed
                fi
                ;;
            3)
                if sessions=$(leigod_sessions /tmp/acc/acc_core_conf.json) && [ -n "$sessions" ]; then
                    comp_box "$SET_LEIGOD_SESSIONS" "$sessions"
                else
                    msg_alert "$SET_LEIGOD_NO_SESSION"
                fi
                ;;
            4)
                content_line "$SET_LEIGOD_CLIENTS_HINT"
                IFS= read -r -p "$COMMON_INPUT> " input || return 0
                if ! clients=$(leigod_bindings "$input"); then
                    msg_alert "$SET_LEIGOD_CLIENTS_INVALID"
                    continue
                fi
                clients=$(printf '%s\n' "$clients" | awk 'NF {printf "%s%s=%s", sep,$1,$2; sep=" "}')
                if [ -n "$clients" ] && ! leigod_menu_validate_clients "$clients"; then
                    msg_alert "$SET_LEIGOD_CLIENTS_INVALID"
                    continue
                fi
                if setconfig leigod_clients "'$clients'"; then
                    leigod_clients=$clients
                    msg_alert "$COMMON_SUCCESS" "$SET_LEIGOD_RESTART"
                else
                    common_failed
                fi
                ;;
            *) errornum ;;
        esac
    done
}
