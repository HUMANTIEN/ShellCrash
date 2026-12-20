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
    # Custom group comments are stripped by the merger. Parse the custom and
    # subscription lists separately: their sequence indentation need not match.
    if [ -s "$CRASHDIR/yamls/proxy-groups.yaml" ]; then
        sed '/^#/d; s/#.*//' "$CRASHDIR/yamls/proxy-groups.yaml" | platform_group_names "$1"
    fi
    if [ -s "$CRASHDIR/yamls/config.yaml" ]; then
        sed -n '/^proxy-groups:/,/^[a-z]/ { /^[a-z]/d; p; }' "$CRASHDIR/yamls/config.yaml" | platform_group_names "$1"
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

platform_menu_toggle() {
    if platform_optimize_enabled; then
        platform_menu_save platform_optimize OFF
    elif platform_routing_available; then
        platform_menu_save platform_optimize ON
    else
        msg_alert "$CORECFG_PLATFORM_REQUIREMENTS"
    fi
}

platform_menu_set() {
    local id groups choice group number target old offset
    id=$1
    groups= offset=2
    if platform_routing_available; then
        case "$id" in
            fallback_group) groups=$(platform_menu_targets backup) ;;
            *) groups=$(platform_menu_targets rule) ;;
        esac
    fi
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
            tui_choice 1 "$CORECFG_PLATFORM_UNSET"
            ;;
    esac
    if platform_routing_available; then
        [ "$offset" = 1 ] || tui_choice 2 DIRECT
        number=$offset
        printf '%s\n' "$groups" | while IFS= read -r group; do
            [ -n "$group" ] || continue
            number=$((number + 1))
            printf ' %s) %s\n' "$number" "$group"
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
        target=$(platform_target fallback_group | LC_ALL=C tr -d '[:cntrl:]')
        tui_choice b "$CORECFG_PLATFORM_FALLBACK: ${target:-$CORECFG_PLATFORM_FALLBACK_NONE}"
        target=$(platform_target default_group | LC_ALL=C tr -d '[:cntrl:]')
        tui_choice a "$legacy: ${target:-$CORECFG_PLATFORM_PRESET_OFF}"
        number=0
        for id in $(platform_ids); do
            number=$((number + 1))
            target=$(platform_effective_target "$id" | LC_ALL=C tr -d '[:cntrl:]')
            printf ' %s) %s: %s\n' "$number" "$(platform_menu_label "$id")" "${target:-$CORECFG_PLATFORM_UNSET}"
        done
        tui_choice l "$SET_MENU_LEIGOD"
        btm_box "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " choice || return 0
        case "$choice" in
            ''|0) return 0 ;;
            a) platform_menu_set default_group ;;
            o) platform_menu_toggle ;;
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
