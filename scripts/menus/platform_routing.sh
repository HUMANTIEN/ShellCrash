#!/bin/sh

. "$CRASHDIR/libs/platform_routing.sh"

platform_menu_label() {
    case "$1" in
        default_group) printf '%s' "$CORECFG_PLATFORM_PRESET" ;;
        fallback_group) printf '%s' "$CORECFG_PLATFORM_FALLBACK" ;;
        steam_web) printf '%s' "$CORECFG_PLATFORM_STEAM_WEB" ;;
        steam_downloads) printf '%s' "$CORECFG_PLATFORM_STEAM_DOWNLOADS" ;;
        epic_store) printf '%s' "$CORECFG_PLATFORM_EPIC_STORE" ;;
        ea_store) printf '%s' "$CORECFG_PLATFORM_EA_STORE" ;;
        ubisoft_store) printf '%s' "$CORECFG_PLATFORM_UBISOFT_STORE" ;;
        battlenet_store) printf '%s' "$CORECFG_PLATFORM_BATTLENET_STORE" ;;
    esac
}

platform_menu_targets() {
    local purpose=rule
    platform_routing_available || return 0
    case "$1" in
        fallback_group) purpose=backup ;;
        default_group) ;;
        *) if platform_optimize_enabled; then printf '%s\n' SC-PLATFORM; fi ;;
    esac
    # Custom group comments are stripped by the merger. Parse the custom and
    # subscription lists separately: their sequence indentation need not match.
    if [ -s "$CRASHDIR/yamls/proxy-groups.yaml" ]; then
        sed '/^#/d; s/#.*//' "$CRASHDIR/yamls/proxy-groups.yaml" | platform_group_names "$purpose"
    fi
    if [ -s "$CRASHDIR/yamls/config.yaml" ]; then
        sed -n '/^proxy-groups:/,/^[a-z]/ { /^[a-z]/d; p; }' "$CRASHDIR/yamls/config.yaml" | platform_group_names "$purpose"
    fi
    return 0
}

platform_menu_save() {
    local key target escaped
    key=$1 target=$2
    # setconfig persists shell assignments, not YAML. End the single-quoted
    # segment, emit a literal apostrophe, and open a new segment for each quote.
    escaped=$(printf '%s' "$target" | sed "s/'/'\\\\''/g") || return 1
    if setconfig "$key" "'$escaped'"; then
        IFS= read -r "$key" <<EOF
$target
EOF
        msg_alert "$COMMON_SUCCESS" "$CORECFG_PLATFORM_RESTART"
    else
        common_failed
    fi
}

# These overrides can explicitly use the generated group or its outbound.
# Match complete rule/list operands, not larger group names or comments.
platform_menu_selector_reference() {
    local part
    for part in rules proxy-groups proxies user others; do
        [ -s "$CRASHDIR/yamls/$part.yaml" ] || continue
        if LC_ALL=C awk '
            /^[ \t]*#/ { next }
            { sub(/\r$/, ""); sub(/[ \t]+#.*/, "") }
            /(^[ \t]*-[ \t]+|[:[,][ \t]*)["\047]?SC-PLATFORM(-OPTIMIZED)?["\047]?[ \t]*([]},]|$)/ { found = 1; exit }
            END { exit !found }
        ' "$CRASHDIR/yamls/$part.yaml"; then
            printf 'yamls/%s.yaml\n' "$part"
            return 0
        fi
    done
    return 1
}

platform_menu_toggle() {
    local reference
    if platform_optimize_enabled; then
        if reference=$(platform_menu_selector_reference); then
            msg_alert "$CORECFG_PLATFORM_DISABLE_REFERENCED" "$reference"
            return 0
        fi
        platform_menu_save platform_optimize OFF
    elif platform_routing_available; then
        platform_menu_save platform_optimize ON
    else
        msg_alert "$CORECFG_PLATFORM_REQUIREMENTS"
    fi
}

# Switch the running selector without parsing translated dashboard labels or
# editing the generated YAML. The controller rejects inactive or stale choices.
platform_menu_switch() {
    local choice target header body
    command -v curl >/dev/null || { msg_alert "$CORECFG_PLATFORM_SWITCH_CURL"; return 0; }
    btm_box "1) $CORECFG_PLATFORM_OPTIMIZED_CHOICE" "2) DIRECT" \
        "3) $CORECFG_PLATFORM_FALLBACK: ${platform_fallback_group:-$CORECFG_PLATFORM_FALLBACK_NONE}" "0) $COMMON_BACK"
    read -r -p "$COMMON_INPUT> " choice || return 0
    case "$choice" in
        ''|0) return 0 ;;
        1) target=SC-PLATFORM-OPTIMIZED ;;
        2) target=DIRECT ;;
        3) target=${platform_fallback_group:-}; [ -n "$target" ] || { msg_alert "$CORECFG_PLATFORM_FALLBACK_NONE"; return 0; } ;;
        *) errornum; return 0 ;;
    esac
    case "$target" in *[[:cntrl:]]*) msg_alert "$CORECFG_PLATFORM_SWITCH_FAILED"; return 0 ;; esac
    . "$CRASHDIR/libs/controller.sh" || return 1
    header=$(controller_auth_header) || return 1
    body=$(printf '%s' "$target" | sed 's/[\\"]/\\&/g') || return 1
    if curl -q --noproxy '*' -fsS --max-time 5 -o /dev/null -X PUT \
        -H "$header" -H 'Content-Type: application/json' \
        --data "{\"name\":\"$body\"}" "$(controller_url /proxies/SC-PLATFORM)"; then
        msg_alert "$COMMON_SUCCESS: $target"
    else
        msg_alert "$CORECFG_PLATFORM_SWITCH_FAILED"
    fi
}

platform_menu_set() {
    local id groups choice group number target old offset unset_label
    id=$1 offset=2
    groups=$(platform_menu_targets "$id")
    case "$id" in
        fallback_group)
            offset=1
            groups=$(printf '%s\n' "$groups" | while IFS= read -r group; do
                if platform_fallback_allowed "$group"; then printf '%s\n' "$group"; fi
            done)
            comp_box "$(platform_menu_label "$id")" "$CORECFG_PLATFORM_FALLBACK_HINT"
            tui_choice 1 "$CORECFG_PLATFORM_FALLBACK_NONE"
            ;;
        default_group)
            comp_box "$(platform_menu_label "$id")" "$CORECFG_PLATFORM_SELECT"
            tui_choice 1 "$CORECFG_PLATFORM_PRESET_OFF"
            ;;
        *)
            comp_box "$(platform_menu_label "$id")" "$CORECFG_PLATFORM_SELECT"
            unset_label=$CORECFG_PLATFORM_UNSET
            if platform_optimize_enabled; then unset_label=$CORECFG_PLATFORM_DEFAULT_OPTIMIZED; fi
            tui_choice 1 "$unset_label"
            ;;
    esac
    if platform_routing_available; then
        [ "$offset" = 1 ] || tui_choice 2 DIRECT
        number=$offset
        printf '%s\n' "$groups" | while IFS= read -r group; do
            [ -n "$group" ] || continue
            number=$((number + 1))
            if [ "$group" = SC-PLATFORM ] && platform_optimize_enabled; then
                tui_choice "$number" "$CORECFG_PLATFORM_OPTIMIZED_CHOICE"
            else
                printf ' %s) %s\n' "$number" "$group"
            fi
        done
    else
        content_line "$CORECFG_PLATFORM_REQUIREMENTS"
    fi
    btm_box "0) $COMMON_BACK"
    read -r -p "$COMMON_INPUT> " choice || return 0
    case "$choice" in
        ''|0) return 0 ;;
        1) target= ;;
        *[!0-9]*|0*) errornum; return 0 ;;
        *)
            if ! platform_routing_available; then
                msg_alert "$CORECFG_PLATFORM_REQUIREMENTS"
                return 0
            fi
            if [ "$offset" = 2 ] && [ "$choice" = 2 ]; then
                target=DIRECT
            else
                target=$(printf '%s\n' "$groups" | awk -v choice="$choice" -v offset="$offset" 'length($0) && NR + offset == choice { print; exit }')
                if [ -z "$target" ]; then
                    errornum
                    return 0
                fi
                if ! printf '%s\n' "$groups" | platform_group_unique "$target"; then
                    msg_alert "$CORECFG_PLATFORM_DUPLICATE"
                    return 0
                fi
            fi
            ;;
    esac
    old=$(platform_target "$id"; printf .)
    [ "${old%.}" != "$target" ] || return 0
    platform_menu_save "platform_$id" "$target"
}

set_platform_routing() {
    local choice id number target optimize legacy
    load_lang 2_settings
    while true; do
        comp_box "$CORECFG_PLATFORM_TITLE" "$CORECFG_PLATFORM_HINT"
        optimize=$CORECFG_PLATFORM_OPTIMIZE_OFF legacy=$CORECFG_PLATFORM_PRESET
        if platform_optimize_enabled; then
            optimize=$CORECFG_PLATFORM_OPTIMIZE_ON legacy=$CORECFG_PLATFORM_PRESET_SAVED
            content_line "$CORECFG_PLATFORM_OPTIMIZE_HINT"
        fi
        tui_choice o "$CORECFG_PLATFORM_OPTIMIZE: $optimize"
        if platform_optimize_enabled; then tui_choice s "$CORECFG_PLATFORM_SWITCH"; fi
        target=$(platform_target fallback_group | LC_ALL=C tr -d '[:cntrl:]')
        tui_choice b "$CORECFG_PLATFORM_FALLBACK: ${target:-$CORECFG_PLATFORM_FALLBACK_NONE}"
        target=$(platform_target default_group | LC_ALL=C tr -d '[:cntrl:]')
        tui_choice a "$legacy: ${target:-$CORECFG_PLATFORM_PRESET_OFF}"
        number=0
        for id in $(platform_ids); do
            number=$((number + 1))
            target=$(platform_effective_target "$id" | LC_ALL=C tr -d '[:cntrl:]')
            if platform_optimize_enabled && [ -z "$(platform_target "$id")" ]; then
                target=$CORECFG_PLATFORM_AUTO_GROUP
            fi
            printf ' %s) %s: %s\n' "$number" "$(platform_menu_label "$id")" "${target:-$CORECFG_PLATFORM_UNSET}"
        done
        tui_choice l "$SET_MENU_LEIGOD"
        btm_box "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " choice || return 0
        case "$choice" in
            ''|0) return 0 ;;
            a) platform_menu_set default_group ;;
            o) platform_menu_toggle ;;
            s) if platform_optimize_enabled; then platform_menu_switch; else errornum; fi ;;
            b) platform_menu_set fallback_group ;;
            l) . "$CRASHDIR/menus/leigod.sh" && set_leigod ;;
            [1-6])
                set -- $(platform_ids)
                shift "$((choice - 1))"
                platform_menu_set "$1"
                ;;
            *) errornum ;;
        esac
    done
}
