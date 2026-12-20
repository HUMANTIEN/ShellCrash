#!/bin/sh

platform_ids() {
    printf '%s\n' steam_web steam_downloads epic_store ea_store ubisoft_store battlenet_store
}

platform_target() {
    case "$1" in
        steam_web) printf '%s' "${platform_steam_web:-}" ;;
        steam_downloads) printf '%s' "${platform_steam_downloads:-}" ;;
        epic_store) printf '%s' "${platform_epic_store:-}" ;;
        ea_store) printf '%s' "${platform_ea_store:-}" ;;
        ubisoft_store) printf '%s' "${platform_ubisoft_store:-}" ;;
        battlenet_store) printf '%s' "${platform_battlenet_store:-}" ;;
        default_group) printf '%s' "${platform_default_group:-}" ;;
    esac
}

platform_effective_target() {
    local explicit
    explicit=$(platform_target "$1"; printf .)
    explicit=${explicit%.}
    if [ -n "$explicit" ]; then
        printf '%s' "$explicit"
    elif [ -n "${platform_default_group:-}" ]; then
        case "$1" in
            steam_downloads) printf 'DIRECT' ;;
            *) printf '%s' "$platform_default_group" ;;
        esac
    fi
}

platform_routing_enabled() {
    [ -n "${platform_default_group:-}${platform_steam_web:-}${platform_steam_downloads:-}${platform_epic_store:-}${platform_ea_store:-}${platform_ubisoft_store:-}${platform_battlenet_store:-}" ]
}

# Read the group names from the same block sequence used by the merger. Recognize
# block and single-line flow mapping entries, not nested `name` keys or aliases.
platform_group_names() {
    LC_ALL=C awk '
        function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
        function scalar(s,    q, i, c, out, rest) {
            s = trim(s); q = substr(s, 1, 1)
            if (q == sq || q == "\"") {
                for (i = 2; i <= length(s); ++i) {
                    c = substr(s, i, 1)
                    if (q == sq && c == sq && substr(s, i + 1, 1) == sq) { out = out sq; ++i; continue }
                    if (q == "\"" && c == "\\") {
                        c = substr(s, ++i, 1)
                        if (c != "\"" && c != "\\" && c != "/" && c != " ") return ""
                    } else if (c == q) {
                        rest = substr(s, i + 1)
                        if (rest !~ /^([ \t]+#.*|[ \t]*)$/) return ""
                        return out
                    }
                    out = out c
                }
                return ""
            }
            sub(/[ \t]+#.*/, "", s); s = trim(s)
            if (index("#&*!|>@`%{}[]", substr(s, 1, 1)) || s ~ /^[?:-]([ \t]|$)|:[ \t]|:$/) return ""
            # YAML can coerce unquoted values; select these only when quoted.
            if (tolower(s) ~ /^(true|false|null|[+-]?\.inf|\.nan|~)$/ ||
                s ~ /^[+-]?([0-9][0-9_]*(\.[0-9_]*)?|\.[0-9_]+)([eE][+-]?[0-9_]+)?$/ ||
                s ~ /^[+-]?0([xX][0-9a-fA-F_]+|[oO][0-7_]+|[bB][01_]+)$/ ||
                s ~ /^[0-9][0-9][0-9][0-9]-[0-9]+-[0-9]+([Tt ]|$)/) return ""
            return s
        }
        function emit(s) {
            s = scalar(s)
            # Mihomo splits RULE-SET operands on commas and trims spaces.
            if (s != "" && s == trim(s) && s !~ /[[:cntrl:],]/) print s
        }
        function field(s) {
            if (s ~ /^[ \t]*(name|"name"|\047name\047)[ \t]*:/) {
                sub(/^[^:]*:/, "", s); emit(s)
            }
        }
        function flow(s,    i, c, q, depth, start, prev) {
            depth = 1; start = 2; prev = "{"
            for (i = 2; i <= length(s); ++i) {
                c = substr(s, i, 1)
                if (q != "") {
                    if (q == "\"" && c == "\\") ++i
                    else if (q == sq && c == sq && substr(s, i + 1, 1) == sq) ++i
                    else if (c == q) { q = ""; prev = c }
                    continue
                }
                if ((c == sq || c == "\"") && (prev == "{" || prev == "[" || prev == ":" || prev == ",")) q = c
                if ((c == "," || c == "}") && depth == 1) {
                    field(substr(s, start, i - start)); start = i + 1
                    if (c == "}") return
                }
                if (c == "[" || c == "{") ++depth
                if (c == "]" || c == "}") --depth
                if (c !~ /[ \t]/) prev = c
            }
        }
        BEGIN { sq = sprintf("%c", 39); seq = field_indent = -1 }
        { sub(/\r$/, "") }
        /^[ \t]*($|#)/ { next }
        /^ *-([ \t]+|$)/ {
            match($0, /^ */); indent = RLENGTH
            if (seq < 0) seq = indent
            if (indent != seq) next
            match($0, /^ *-[ \t]*/); field_indent = RLENGTH
            entry = substr($0, field_indent + 1)
            if (entry ~ /^\{/) { flow(entry); field_indent = -1 }
            else if (entry ~ /^($|#)/) field_indent = -2
            else field(entry)
            next
        }
        field_indent != -1 {
            match($0, /^ */)
            if (field_indent == -2 && RLENGTH > seq) field_indent = RLENGTH
            if (RLENGTH == field_indent) field($0)
        }
    '
}

platform_group_unique() {
    TARGET="$1" LC_ALL=C awk '"x" $0 == "x" ENVIRON["TARGET"] { ++n } END { exit n != 1 }'
}

platform_payload() {
    printf 'payload:\n'
    case "$1" in
        steam_web)
            # Do not match all of steampowered.com or steamstatic.com: some
            # hosts under those domains are used by SteamPipe downloads.
            set -- store.steampowered.com checkout.steampowered.com help.steampowered.com \
                +.steamcommunity.com store.steamstatic.com community.steamstatic.com \
                shared.steamstatic.com avatars.steamstatic.com avatars.akamai.steamstatic.com \
                avatars.fastly.steamstatic.com avatars.cloudflare.steamstatic.com
            ;;
        steam_downloads) set -- +.steamcontent.com ;;
        epic_store) set -- store.epicgames.com www.epicgames.com launcher.store.epicgames.com ;;
        ea_store) set -- www.ea.com store.ea.com ;;
        ubisoft_store) set -- store.ubisoft.com ;;
        battlenet_store) set -- shop.battle.net us.shop.battle.net eu.shop.battle.net kr.shop.battle.net tw.shop.battle.net ;;
    esac
    printf "  - '%s'\n" "$@"
}

platform_routing_error() {
    printf 'ShellCrash platform routing: %s\n' "$*" >&2
    return 1
}

platform_prepare_yaml() (
    platform_routing_enabled || return 0
    if [ "${crashcore:-}" != meta ] || [ "${disoverride:-}" = 1 ]; then
        platform_routing_error 'Mihomo and config overrides are required.'
        return 1
    fi

    stage=$(mktemp -d "$TMPDIR/platform.XXXXXX") || {
        platform_routing_error 'cannot stage generated YAML.'
        return 1
    }
    trap 'rm -rf "$stage"' EXIT
    trap 'exit 1' HUP INT TERM

    rules="$TMPDIR/rules.yaml"
    providers="$TMPDIR/rule-providers.yaml"
    provider_dir="$BINDIR/shellcrash-platform-rules"
    provider_indent=$(awk '!/^[ \t\r]*($|#)/ { match($0, /^ */); print substr($0, 1, RLENGTH); exit }' "$providers") || return 1
    provider_indent=${provider_indent:-'  '}
    # A YAML sequence cannot mix indentation levels, including a zero-indent
    # subscription. Match its first item, or use two spaces for a new list.
    rule_indent=$(awk '/^ *-[ \t]+/ { match($0, /^ */); print "x" substr($0, 1, RLENGTH); exit }' "$rules") || return 1
    rule_indent=${rule_indent:-'x  '}
    rule_indent=${rule_indent#x}
    : >"$stage/providers" && : >"$stage/rules" || return 1
    groups_loaded=0

    for id in $(platform_ids); do
        key="platform_$id"
        # Command substitution removes trailing newlines; preserve the exact
        # persisted value so a malformed multiline name cannot pass validation.
        target=$(platform_effective_target "$id"; printf .)
        target=${target%.}
        [ -n "$target" ] || continue
        if [ "$target" != DIRECT ]; then
            if [ "$groups_loaded" = 0 ]; then
                groups=$(platform_group_names <"$TMPDIR/proxy-groups.yaml") || return 1
                groups_loaded=1
            fi
            if ! printf '%s\n' "$groups" | platform_group_unique "$target"; then
                platform_routing_error "$key must refer to one existing Mihomo strategy group or DIRECT."
                return 1
            fi
        fi

        provider="shellcrash-platform-$id"
        # Reserve both selected keys and their asset names against existing
        # references; the final Mihomo config check also catches YAML duplicates.
        for source in "$providers" "$rules" "$TMPDIR/sub-rules.yaml" "${core_config:-}" \
            "${CRASHDIR:-}/yamls/user.yaml" "${CRASHDIR:-}/yamls/others.yaml"; do
            [ -f "$source" ] || continue
            if LC_ALL=C grep -Fq -- "$provider" "$source"; then
                platform_routing_error "reserved provider name $provider already used in $source."
                return 1
            fi
        done

        # Version assets when a domain list changes; never overwrite a file
        # owned by another provider or an earlier running config.
        asset="$provider-v1.yaml"
        platform_payload "$id" >"$stage/$asset" || return 1
        printf "%s%s: {type: file, behavior: domain, format: yaml, path: './shellcrash-platform-rules/%s'}\n" \
            "$provider_indent" "$provider" "$asset" >>"$stage/providers" || return 1
        quoted=$(printf '%s\n' "$target" | sed "s/'/''/g") || return 1
        printf "%s- 'RULE-SET,%s,%s'\n" "$rule_indent" "$provider" "$quoted" >>"$stage/rules" || return 1
    done

    # Preserve ShellCrash custom rules and its node bypass, then insert before
    # the first subscription rule (including a terminal MATCH when present).
    awk '
        NR == FNR { injected[++n] = $0; next }
        function insert_rules(    i) { for (i = 1; i <= n; ++i) print injected[i]; done = 1 }
        !done && !/^[ \t]*(#|$)/ && !/ #自定义规则$| #节点绕过$| #雷神联动$/ { insert_rules() }
        { print }
        END { if (!done) insert_rules() }
    ' "$stage/rules" "$rules" >"$stage/rules-merged" || return 1
    awk '{ print }' "$providers" >>"$stage/providers" || return 1

    if [ -L "$provider_dir" ] || ! mkdir -p "$provider_dir"; then
        platform_routing_error "cannot use provider directory $provider_dir."
        return 1
    fi
    for file in "$stage"/shellcrash-platform-*.yaml; do
        dest="$provider_dir/${file##*/}"
        if [ -L "$dest" ] || { [ -e "$dest" ] && { [ ! -f "$dest" ] || ! cmp -s "$file" "$dest"; }; }; then
            platform_routing_error "provider file collision at $dest."
            return 1
        fi
        if [ ! -e "$dest" ] && ! (
            set -C
            exec 3>"$dest" || exit 1
            cat "$file" >&3 || { rm -f "$dest"; exit 1; }
        ); then
            platform_routing_error "cannot write provider file $dest."
            return 1
        fi
    done
    mv -f "$stage/providers" "$providers" && mv -f "$stage/rules-merged" "$rules"
)
