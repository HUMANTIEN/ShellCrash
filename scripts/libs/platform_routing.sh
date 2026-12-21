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
        fallback_group) printf '%s' "${platform_fallback_group:-}" ;;
    esac
}

platform_effective_target() {
    local explicit
    explicit=$(platform_target "$1"; printf .)
    explicit=${explicit%.}
    # Keep explicit optimized choices saved but dormant when switching off
    # the optimizer, since the generated selector no longer exists.
    if [ -n "$explicit" ] && [ "$explicit" != SC-PLATFORM ]; then
        printf '%s' "$explicit"
    elif platform_optimize_enabled; then
        printf '%s' SC-PLATFORM
    elif [ -n "${platform_default_group:-}" ]; then
        case "$1" in
            steam_downloads) printf 'DIRECT' ;;
            *) printf '%s' "$platform_default_group" ;;
        esac
    fi
}

platform_optimize_enabled() {
    [ "${platform_optimize:-}" = ON ]
}

platform_routing_available() {
    # bfstart uses Mihomo when no core has been selected yet.
    [ "${crashcore:-meta}" = meta ] && [ "${disoverride:-}" != 1 ]
}

platform_routing_enabled() {
    local target
    if platform_optimize_enabled || [ -n "${platform_default_group:-}" ]; then
        return 0
    fi
    # Saved explicit optimizer choices are dormant while the selector is off.
    for target in "${platform_steam_web:-}" "${platform_steam_downloads:-}" "${platform_epic_store:-}" \
        "${platform_ea_store:-}" "${platform_ubisoft_store:-}" "${platform_battlenet_store:-}"; do
        case "$target" in ''|SC-PLATFORM) ;; *) return 0 ;; esac
    done
    return 1
}

# Read the group names from the same block sequence used by the merger. Recognize
# block and single-line flow mapping entries, not nested `name` keys or aliases.
platform_group_names() {
    LC_ALL=C awk -v purpose="${1:-rule}" '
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
            if (s != "" && s !~ /[[:cntrl:]]/ && (purpose == "backup" || (s == trim(s) && s !~ /,/))) print s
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

platform_fallback_allowed() {
    case "$1" in
        ''|DIRECT|SC-PLATFORM|SC-PLATFORM-OPTIMIZED) return 1 ;;
    esac
}

# Match the split sequence's indentation, including a zero-indent subscription.
platform_sequence_indent() {
    local indent
    indent=$(awk '/^ *-([ \t]+|$)/ { match($0, /^ */); print "x" substr($0, 1, RLENGTH); exit }' "$1") || return 1
    indent=${indent:-'x  '}
    printf '%s' "${indent#x}"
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
                avatars.fastly.steamstatic.com avatars.cloudflare.steamstatic.com \
                api.steampowered.com login.steampowered.com login.steamcommunity.com \
                store.akamai.steamstatic.com store.fastly.steamstatic.com store.cloudflare.steamstatic.com \
                community.akamai.steamstatic.com community.fastly.steamstatic.com community.cloudflare.steamstatic.com \
                shared.akamai.steamstatic.com shared.fastly.steamstatic.com shared.cloudflare.steamstatic.com
            ;;
        steam_downloads) set -- +.steamcontent.com content.steampowered.com ;;
        epic_store)
            set -- +.store.epicgames.com www.epicgames.com accounts.epicgames.com \
                account-public-service-prod03.ol.epicgames.com launcher-public-service-prod06.ol.epicgames.com \
                catalog-public-service-prod06.ol.epicgames.com entitlement-public-service-prod08.ol.epicgames.com \
                download.epicgames.com download2.epicgames.com download3.epicgames.com download4.epicgames.com \
                cdn1.epicgames.com cdn2.epicgames.com static-assets-prod.epicgames.com
            ;;
        ea_store)
            set -- www.ea.com store.ea.com signin.ea.com accounts.ea.com help.ea.com \
                eaapp.ea.com download.ea.com eaassets-a.akamaihd.net origin-a.akamaihd.net
            ;;
        ubisoft_store)
            set -- store.ubisoft.com www.ubisoft.com account.ubisoft.com connect.ubisoft.com \
                ubisoftconnect.com staticctf.ubisoft.com public-ubiservices.ubi.com uplaypc-s-ubisoft.cdn.ubi.com
            ;;
        battlenet_store)
            set -- shop.battle.net us.shop.battle.net eu.shop.battle.net kr.shop.battle.net tw.shop.battle.net \
                account.battle.net oauth.battle.net us.battle.net eu.battle.net kr.battle.net tw.battle.net \
                download.battle.net blzddist1-a.akamaihd.net blzddist2-a.akamaihd.net \
                level3.blizzard.com blz-contentstack.com
            ;;
    esac
    printf "  - '%s'\n" "$@"
}

platform_routing_error() {
    printf 'ShellCrash platform routing: %s\n' "$*" >&2
    return 1
}

platform_check_core() {
    platform_optimize_enabled || return 0
    local version
    if ! platform_routing_available; then
        platform_routing_error 'optimization requires Mihomo and config overrides.'
        return 1
    fi
    version=$("$1" -v 2>/dev/null) && printf '%s\n' "$version" | LC_ALL=C awk '
        /^Mihomo / { mihomo = 1 }
        sub(/^Use tags:[[:blank:]]*/, "") {
            n = split($0, tags, /[[:blank:],]+/)
            for (i = 1; i <= n; ++i) if (tags[i] == "platform_direct") found = 1
        }
        END { exit !(mihomo && found) }
    ' || platform_routing_error 'optimization requires a Mihomo build with the platform_direct tag.'
}

platform_prepare_yaml() (
    platform_routing_enabled || return 0
    if ! platform_routing_available; then
        platform_routing_error 'Mihomo and config overrides are required.'
        return 1
    fi

    stage=$(mktemp -d "$TMPDIR/platform.XXXXXX") || {
        platform_routing_error 'cannot stage generated YAML.'
        return 1
    }
    committed=0
    trap '
        trap "" HUP INT TERM
        if [ "$committed" = 0 ]; then
            for original in "$stage"/original/*.yaml; do
                [ -e "$original" ] || continue
                mv -f "$original" "$TMPDIR/${original##*/}" || {
                    platform_routing_error "cannot restore split YAML; backups are in $stage/original."
                    exit 1
                }
            done
        fi
        rm -rf "$stage"
    ' EXIT
    trap 'exit 1' HUP INT TERM
    mkdir "$stage/original" "$stage/merged" || return 1

    rules="$TMPDIR/rules.yaml"
    providers="$TMPDIR/rule-providers.yaml"
    provider_dir="$BINDIR/shellcrash-platform-rules"
    provider_indent=$(awk '!/^[ \t\r]*($|#)/ { match($0, /^ */); print substr($0, 1, RLENGTH); exit }' "$providers") || return 1
    provider_indent=${provider_indent:-'  '}
    rule_indent=$(platform_sequence_indent "$rules") || return 1
    : >"$stage/merged/rule-providers.yaml" && : >"$stage/rules" || return 1
    parts=
    groups_loaded=0

    if platform_optimize_enabled; then
        proxies="$TMPDIR/proxies.yaml"
        proxy_groups="$TMPDIR/proxy-groups.yaml"
        groups=$(platform_group_names <"$proxy_groups") || return 1
        groups_loaded=1
        nodes=$(platform_group_names <"$proxies") || return 1
        reserved=$(printf '%s\n' "$groups" "$nodes" | LC_ALL=C awk '/^SC-PLATFORM(-OPTIMIZED)?$/ { print; exit }') || return 1
        if [ -n "$reserved" ]; then
            platform_routing_error "reserved proxy or group name $reserved already used."
            return 1
        fi
        fallback=${platform_fallback_group:-}
        if [ -n "$fallback" ]; then
            backup_groups=$(platform_group_names backup <"$proxy_groups") || return 1
            if ! platform_fallback_allowed "$fallback" || ! printf '%s\n' "$backup_groups" | platform_group_unique "$fallback"; then
                platform_routing_error 'platform_fallback_group must refer to one existing Mihomo strategy group other than DIRECT or a reserved name.'
                return 1
            fi
            fallback=$(printf '%s\n' "$fallback" | sed "s/'/''/g") || return 1
        fi
        proxy_indent=$(platform_sequence_indent "$proxies") || return 1
        group_indent=$(platform_sequence_indent "$proxy_groups") || return 1
        # Reuse dedicated subscription selectors instead of shadowing their
        # rules. Explicit per-platform overrides still use generated rules.
        . "$CRASHDIR/libs/platform_group_merge.sh" || return 1
        . "$CRASHDIR/libs/platform_rule_match.sh" || return 1
        platform_select_group_names "$proxy_groups" >"$stage/select-groups" || return 1
        platform_existing_groups "$rules" "$stage/select-groups" >"$stage/mappings" || return 1
        : >"$stage/matched"
        for id in $(platform_ids); do
            explicit=$(platform_target "$id"; printf .)
            explicit=${explicit%.}
            [ -z "$explicit" ] || continue
            group=$(LC_ALL=C awk -F '\t' -v id="$id" '$1 == id {print $2; exit}' "$stage/mappings") || return 1
            [ -n "$group" ] || continue
            if [ "$group" = "${platform_fallback_group:-}" ]; then
                platform_routing_error "backup group $group cannot also contain its own SC-PLATFORM selector; choose another backup."
                return 1
            fi
            printf '%s\t%s\n' "$id" "$group" >>"$stage/matched" || return 1
        done
        cut -f2 "$stage/matched" | LC_ALL=C awk '!seen[$0]++' >"$stage/groups-to-merge" || return 1
        if [ -s "$stage/groups-to-merge" ]; then
            platform_prepend_select_groups "$stage/groups-to-merge" "$proxy_groups" >"$stage/existing-groups.yaml" || return 1
        else
            cp "$proxy_groups" "$stage/existing-groups.yaml" || return 1
        fi
        {
            awk '{ print }' "$proxies" &&
                printf "%s- {name: SC-PLATFORM-OPTIMIZED, type: platform-direct, doh: ['https://doh.pub/dns-query', 'https://doh.360.cn/dns-query']}\n" "$proxy_indent"
        } >"$stage/merged/proxies.yaml" || return 1
        {
            awk '{ print }' "$stage/existing-groups.yaml" &&
                printf '%s- {name: SC-PLATFORM, type: select, proxies: [SC-PLATFORM-OPTIMIZED, DIRECT' "$group_indent" &&
                { [ -z "$fallback" ] || printf ", '%s'" "$fallback"; } &&
                printf ']}\n'
        } >"$stage/merged/proxy-groups.yaml" || return 1
        parts='proxies.yaml proxy-groups.yaml'
    fi

    for id in $(platform_ids); do
        key="platform_$id"
        if platform_optimize_enabled && LC_ALL=C awk -F '\t' -v id="$id" '$1 == id {found=1} END {exit !found}' "$stage/matched"; then
            continue
        fi
        # Command substitution removes trailing newlines; preserve the exact
        # persisted value so a malformed multiline name cannot pass validation.
        target=$(platform_effective_target "$id"; printf .)
        target=${target%.}
        [ -n "$target" ] || continue
        if [ "$target" != DIRECT ] && { [ "$target" != SC-PLATFORM ] || ! platform_optimize_enabled; }; then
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
        asset="$provider-v2.yaml"
        platform_payload "$id" >"$stage/$asset" || return 1
        printf "%s%s: {type: file, behavior: domain, format: yaml, path: './shellcrash-platform-rules/%s'}\n" \
            "$provider_indent" "$provider" "$asset" >>"$stage/merged/rule-providers.yaml" || return 1
        quoted=$(printf '%s\n' "$target" | sed "s/'/''/g") || return 1
        printf "%s- 'RULE-SET,%s,%s'\n" "$rule_indent" "$provider" "$quoted" >>"$stage/rules" || return 1
    done

    if [ -s "$stage/rules" ]; then
        # Preserve custom rules and node bypass, then insert before the first
        # subscription rule (including a terminal MATCH when present).
        awk '
            NR == FNR { injected[++n] = $0; next }
            function insert_rules(    i) { for (i = 1; i <= n; ++i) print injected[i]; done = 1 }
            !done && !/^[ \t]*(#|$)/ && !/ #自定义规则$| #节点绕过$| #雷神联动$/ { insert_rules() }
            { print }
            END { if (!done) insert_rules() }
        ' "$stage/rules" "$rules" >"$stage/merged/rules.yaml" || return 1
        awk '{ print }' "$providers" >>"$stage/merged/rule-providers.yaml" || return 1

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
        done
        for file in "$stage"/shellcrash-platform-*.yaml; do
            dest="$provider_dir/${file##*/}"
            if [ ! -e "$dest" ] && ! (
                set -C
                exec 3>"$dest" || exit 1
                cat "$file" >&3 || { rm -f "$dest"; exit 1; }
            ); then
                platform_routing_error "cannot write provider file $dest."
                return 1
            fi
        done
        parts="rule-providers.yaml rules.yaml $parts"
    fi
    for part in $parts; do
        if ! mv -f "$TMPDIR/$part" "$stage/original/$part" || ! mv -f "$stage/merged/$part" "$TMPDIR/$part"; then
            platform_routing_error "cannot install generated $part."
            return 1
        fi
    done
    committed=1
)
