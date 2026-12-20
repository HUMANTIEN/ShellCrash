#!/bin/sh

. "$CRASHDIR/libs/platform_routing.sh"

platform_menu_label() {
    case "$1" in
        default_group) printf '%s' "$CORECFG_PLATFORM_PRESET" ;;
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
        sed '/^#/d; s/#.*//' "$CRASHDIR/yamls/proxy-groups.yaml" | platform_group_names
    fi
    if [ -s "$CRASHDIR/yamls/config.yaml" ]; then
        sed -n '/^proxy-groups:/,/^[a-z]/ { /^[a-z]/d; p; }' "$CRASHDIR/yamls/config.yaml" | platform_group_names
    fi
    return 0
}

platform_menu_set() {
    local id key groups choice group number target old escaped
    id=$1 key="platform_$1"
    groups=
    if [ "${crashcore:-}" = meta ] && [ "${disoverride:-}" != 1 ]; then
        groups=$(platform_menu_targets)
    fi
    comp_box "$(platform_menu_label "$id")" "$CORECFG_PLATFORM_SELECT"
    if [ "$id" = default_group ]; then
        tui_choice 1 "$CORECFG_PLATFORM_PRESET_OFF"
    else
        tui_choice 1 "$CORECFG_PLATFORM_UNSET"
    fi
    if [ "${crashcore:-}" = meta ] && [ "${disoverride:-}" != 1 ]; then
        tui_choice 2 DIRECT
        number=2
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
            if [ "${crashcore:-}" != meta ] || [ "${disoverride:-}" = 1 ]; then
                msg_alert "$CORECFG_PLATFORM_REQUIREMENTS"
                return 0
            fi
            if [ "$choice" = 2 ]; then
                target=DIRECT
            else
                target=$(printf '%s\n' "$groups" | CHOICE="$choice" awk 'length($0) && NR + 2 == ENVIRON["CHOICE"] { print; exit }')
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

set_platform_routing() {
    local choice id number target
    load_lang 2_settings
    while true; do
        comp_box "$CORECFG_PLATFORM_TITLE" "$CORECFG_PLATFORM_HINT"
        target=$(platform_target default_group | LC_ALL=C tr -d '[:cntrl:]')
        tui_choice a "$CORECFG_PLATFORM_PRESET: ${target:-$CORECFG_PLATFORM_PRESET_OFF}"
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
