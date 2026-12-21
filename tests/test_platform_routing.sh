#!/bin/sh
set -e
export LC_ALL=C
scripts=$(CDPATH= cd -- "$(dirname "$0")/../scripts" && pwd)
CRASHDIR=$(mktemp -d)
trap 'rm -rf "$CRASHDIR"' EXIT HUP INT TERM
TMPDIR="$CRASHDIR/tmp"
BINDIR="$CRASHDIR/bin"
mkdir -p "$TMPDIR" "$BINDIR" "$CRASHDIR/configs" "$CRASHDIR/yamls" "$CRASHDIR/libs" "$CRASHDIR/menus"
crashcore=meta
redir_mod=Tun
disoverride=0
unset platform_optimize platform_fallback_group platform_default_group platform_steam_web platform_steam_downloads platform_epic_store platform_ea_store platform_ubisoft_store platform_battlenet_store
. "$scripts/libs/platform_routing.sh"
cp "$scripts/libs/platform_group_merge.sh" "$scripts/libs/platform_rule_match.sh" "$CRASHDIR/libs/"

cat >"$CRASHDIR/groups" <<'EOF'
  - name: Plain Group # a comment
    type: select
  - type: select
    proxies:
      - {name: Nested}
    name: '游戏 O''Reilly $(touch marker); # literal'
  - {proxies: [DIRECT, 'Quoted, item'], type: select, "name": "Flow \"name\" \\ west"}
  - # standalone sequence indicator
    name: '001'
EOF
cat >"$CRASHDIR/expected-groups" <<'EOF'
Plain Group
游戏 O'Reilly $(touch marker); # literal
Flow "name" \ west
001
EOF
platform_group_names <"$CRASHDIR/groups" >"$CRASHDIR/groups-got"
cmp "$CRASHDIR/expected-groups" "$CRASHDIR/groups-got"

cat >"$CRASHDIR/rules" <<'EOF'
 - DOMAIN,store.steampowered.com,REJECT #自定义规则
 - DOMAIN,node.example,DIRECT #节点绕过
 # general rules
 - GEOSITE,cn,DIRECT
 - MATCH,Plain Group
EOF
printf '    original: {type: file, path: ./original.yaml, behavior: domain}\n' >"$CRASHDIR/providers"
printf '%s\n' '- {name: Original node, type: direct}' >"$CRASHDIR/proxies"
reset_parts() {
    cp "$CRASHDIR/proxies" "$TMPDIR/proxies.yaml"
    cp "$CRASHDIR/groups" "$TMPDIR/proxy-groups.yaml"
    cp "$CRASHDIR/rules" "$TMPDIR/rules.yaml"
    cp "$CRASHDIR/providers" "$TMPDIR/rule-providers.yaml"
}
parts_unmodified() {
    cmp "$CRASHDIR/rules" "$TMPDIR/rules.yaml"
    cmp "$CRASHDIR/providers" "$TMPDIR/rule-providers.yaml"
}
outbound_unmodified() {
    cmp "$CRASHDIR/proxies" "$TMPDIR/proxies.yaml"
    cmp "$CRASHDIR/groups" "$TMPDIR/proxy-groups.yaml"
}
reset_parts
platform_prepare_yaml
parts_unmodified
assets="$BINDIR/shellcrash-platform-rules"
[ ! -e "$assets" ]

# Steam downloads can be DIRECT while Steam web retains the original rules.
platform_steam_downloads=DIRECT
platform_prepare_yaml
if grep -Fq 'shellcrash-platform-steam_web' "$TMPDIR/rule-providers.yaml"; then exit 1; fi
grep -qxF " - 'RULE-SET,shellcrash-platform-steam_downloads,DIRECT'" "$TMPDIR/rules.yaml"
grep -qxF "  - '+.steamcontent.com'" "$assets/shellcrash-platform-steam_downloads-v2.yaml"

# A malformed/stale route fails before affecting either YAML part, not by
# silently falling back to DIRECT or by accidentally selecting a proxy node.
reset_parts
for bad in Missing Nested 1 'Plain Group,' "$(printf 'Plain Group\n.')"; do
    platform_steam_web=${bad%.}
    if platform_prepare_yaml 2>"$CRASHDIR/error"; then exit 1; fi
    grep -Fq 'platform_steam_web must refer to one existing' "$CRASHDIR/error"
    parts_unmodified
done
platform_steam_web='Plain Group'
printf '  - {name: Plain Group, type: select}\n' >>"$TMPDIR/proxy-groups.yaml"
if platform_prepare_yaml 2>"$CRASHDIR/error"; then exit 1; fi
parts_unmodified
reset_parts

# The existing reserved name and a conflicting user asset are both diagnosed.
printf '    shellcrash-platform-steam_web: {type: file, path: ./mine.yaml, behavior: domain}\n' >>"$TMPDIR/rule-providers.yaml"
if platform_prepare_yaml 2>"$CRASHDIR/error"; then exit 1; fi
grep -Fq 'reserved provider name shellcrash-platform-steam_web' "$CRASHDIR/error"
reset_parts
printf 'live old provider\n' >"$assets/shellcrash-platform-steam_web-v1.yaml"
printf 'do not overwrite\n' >"$assets/shellcrash-platform-steam_web-v2.yaml"
if platform_prepare_yaml 2>"$CRASHDIR/error"; then exit 1; fi
grep -Fq 'provider file collision' "$CRASHDIR/error"
grep -qxF 'do not overwrite' "$assets/shellcrash-platform-steam_web-v2.yaml"
parts_unmodified
rm "$assets/shellcrash-platform-steam_web-v2.yaml"

platform_steam_web=$(sed -n '2p' "$CRASHDIR/expected-groups")
platform_epic_store='Flow "name" \ west'
redir_mod=Ebpf
platform_prepare_yaml
cat >"$CRASHDIR/expected-rules" <<'EOF'
 - DOMAIN,store.steampowered.com,REJECT #自定义规则
 - DOMAIN,node.example,DIRECT #节点绕过
 # general rules
 - 'RULE-SET,shellcrash-platform-steam_web,游戏 O''Reilly $(touch marker); # literal'
 - 'RULE-SET,shellcrash-platform-steam_downloads,DIRECT'
 - 'RULE-SET,shellcrash-platform-epic_store,Flow "name" \ west'
 - GEOSITE,cn,DIRECT
 - MATCH,Plain Group
EOF
cmp "$CRASHDIR/expected-rules" "$TMPDIR/rules.yaml"
grep -qxF "    shellcrash-platform-steam_web: {type: file, behavior: domain, format: yaml, path: './shellcrash-platform-rules/shellcrash-platform-steam_web-v2.yaml'}" "$TMPDIR/rule-providers.yaml"
grep -qxF 'live old provider' "$assets/shellcrash-platform-steam_web-v1.yaml"
grep -qxF "  - 'store.steampowered.com'" "$assets/shellcrash-platform-steam_web-v2.yaml"
if grep -Eq 'steamcontent|\+\.steampowered|\+\.steamstatic' "$assets/shellcrash-platform-steam_web-v2.yaml"; then exit 1; fi
grep -qxF "  - '+.store.epicgames.com'" "$assets/shellcrash-platform-epic_store-v2.yaml"

# No original rules/provider map also works, with only the chosen category.
: >"$TMPDIR/rules.yaml"
: >"$TMPDIR/rule-providers.yaml"
unset platform_steam_web platform_steam_downloads platform_epic_store
platform_battlenet_store=DIRECT
platform_prepare_yaml
grep -qxF "  - 'RULE-SET,shellcrash-platform-battlenet_store,DIRECT'" "$TMPDIR/rules.yaml"
[ "$(wc -l <"$TMPDIR/rule-providers.yaml" | tr -d ' ')" = 1 ]

# The preset fills every unset platform without binding individual LAN devices.
# Steam downloads stay direct by default, but an explicit choice wins.
unset platform_battlenet_store
reset_parts
platform_default_group='Plain Group'
platform_prepare_yaml
for id in steam_web epic_store ea_store ubisoft_store battlenet_store; do
    grep -qxF " - 'RULE-SET,shellcrash-platform-$id,Plain Group'" "$TMPDIR/rules.yaml"
done
grep -qxF " - 'RULE-SET,shellcrash-platform-steam_downloads,DIRECT'" "$TMPDIR/rules.yaml"
reset_parts
platform_steam_downloads='Plain Group' platform_epic_store=DIRECT
platform_prepare_yaml
grep -qxF " - 'RULE-SET,shellcrash-platform-steam_downloads,Plain Group'" "$TMPDIR/rules.yaml"
grep -qxF " - 'RULE-SET,shellcrash-platform-epic_store,DIRECT'" "$TMPDIR/rules.yaml"
unset platform_default_group platform_steam_downloads platform_epic_store
reset_parts
platform_prepare_yaml
parts_unmodified

# Optimized direct is the first explicit choice; no user proxy is selected or
# inferred from the legacy preset. Every category, including downloads, opts in.
platform_optimize=ON
platform_default_group='Plain Group'
platform_prepare_yaml
cat >"$CRASHDIR/expected-optimized-rules" <<'EOF'
 - DOMAIN,store.steampowered.com,REJECT #自定义规则
 - DOMAIN,node.example,DIRECT #节点绕过
 # general rules
 - 'RULE-SET,shellcrash-platform-steam_web,SC-PLATFORM'
 - 'RULE-SET,shellcrash-platform-steam_downloads,SC-PLATFORM'
 - 'RULE-SET,shellcrash-platform-epic_store,SC-PLATFORM'
 - 'RULE-SET,shellcrash-platform-ea_store,SC-PLATFORM'
 - 'RULE-SET,shellcrash-platform-ubisoft_store,SC-PLATFORM'
 - 'RULE-SET,shellcrash-platform-battlenet_store,SC-PLATFORM'
 - GEOSITE,cn,DIRECT
 - MATCH,Plain Group
EOF
cmp "$CRASHDIR/expected-optimized-rules" "$TMPDIR/rules.yaml"
grep -qxF -- "- {name: SC-PLATFORM-OPTIMIZED, type: platform-direct, doh: ['https://doh.pub/dns-query', 'https://doh.360.cn/dns-query']}" "$TMPDIR/proxies.yaml"
grep -qxF "  - {name: SC-PLATFORM, type: select, proxies: [SC-PLATFORM-OPTIMIZED, DIRECT]}" "$TMPDIR/proxy-groups.yaml"
grep -qxF "  - 'content.steampowered.com'" "$assets/shellcrash-platform-steam_downloads-v2.yaml"
grep -qxF "  - 'accounts.epicgames.com'" "$assets/shellcrash-platform-epic_store-v2.yaml"
grep -qxF "  - 'signin.ea.com'" "$assets/shellcrash-platform-ea_store-v2.yaml"
grep -qxF "  - 'connect.ubisoft.com'" "$assets/shellcrash-platform-ubisoft_store-v2.yaml"
grep -qxF "  - 'oauth.battle.net'" "$assets/shellcrash-platform-battlenet_store-v2.yaml"

reset_parts
platform_fallback_group=$(sed -n '2p' "$CRASHDIR/expected-groups")
platform_steam_downloads=DIRECT
platform_prepare_yaml
grep -qxF "  - {name: SC-PLATFORM, type: select, proxies: [SC-PLATFORM-OPTIMIZED, DIRECT, '游戏 O''Reilly \$(touch marker); # literal']}" "$TMPDIR/proxy-groups.yaml"
sed 's/shellcrash-platform-steam_downloads,SC-PLATFORM/shellcrash-platform-steam_downloads,DIRECT/' "$CRASHDIR/expected-optimized-rules" >"$CRASHDIR/expected-override-rules"
cmp "$CRASHDIR/expected-override-rules" "$TMPDIR/rules.yaml"
reset_parts
printf "  - {name: 'Backup, west', type: select}\n" >>"$TMPDIR/proxy-groups.yaml"
platform_fallback_group='Backup, west'
platform_prepare_yaml
grep -qxF "  - {name: SC-PLATFORM, type: select, proxies: [SC-PLATFORM-OPTIMIZED, DIRECT, 'Backup, west']}" "$TMPDIR/proxy-groups.yaml"
for bad in DIRECT SC-PLATFORM SC-PLATFORM-OPTIMIZED Missing 'Original node' "$(printf 'Plain Group\n.')"; do
    reset_parts
    platform_fallback_group=${bad%.}
    if platform_prepare_yaml 2>"$CRASHDIR/error"; then exit 1; fi
    grep -Fq 'platform_fallback_group must refer to one existing' "$CRASHDIR/error"
    parts_unmodified
    outbound_unmodified
done
reset_parts
platform_fallback_group='Plain Group'
printf '  - {name: Plain Group, type: select}\n' >>"$TMPDIR/proxy-groups.yaml"
if platform_prepare_yaml 2>"$CRASHDIR/error"; then exit 1; fi
grep -Fq 'platform_fallback_group must refer to one existing' "$CRASHDIR/error"
parts_unmodified

# A reserved name is unavailable in either namespace, regardless of quoting.
for part in proxies proxy-groups; do
    for reserved in SC-PLATFORM SC-PLATFORM-OPTIMIZED; do
        reset_parts
        indent='  '
        [ "$part" != proxies ] || indent=
        printf "%s- {type: direct, 'name': '%s'}\n" "$indent" "$reserved" >>"$TMPDIR/$part.yaml"
        cp "$TMPDIR/$part.yaml" "$CRASHDIR/collision"
        if platform_prepare_yaml 2>"$CRASHDIR/error"; then exit 1; fi
        grep -Fq "reserved proxy or group name $reserved already used" "$CRASHDIR/error"
        parts_unmodified
        cmp "$CRASHDIR/collision" "$TMPDIR/$part.yaml"
    done
done

# If replacing a later split fails, restore every original split before returning.
reset_parts
platform_fallback_group='Plain Group'
if (
    mv() {
        case "$2" in
            */merged/proxy-groups.yaml) return 1 ;;
            *) command mv "$@" ;;
        esac
    }
    platform_prepare_yaml
) 2>"$CRASHDIR/error"; then exit 1; fi
grep -Fq 'cannot install generated proxy-groups.yaml' "$CRASHDIR/error"
parts_unmodified
outbound_unmodified

# Disabling the switch restores the old preset and does not validate or clear
# saved choices pointing to the generated group. It no longer exists when off.
reset_parts
platform_optimize=OFF platform_fallback_group=Missing platform_steam_web=SC-PLATFORM
platform_prepare_yaml
outbound_unmodified
grep -qxF " - 'RULE-SET,shellcrash-platform-steam_web,Plain Group'" "$TMPDIR/rules.yaml"
grep -qxF " - 'RULE-SET,shellcrash-platform-steam_downloads,DIRECT'" "$TMPDIR/rules.yaml"
platform_check_core "$CRASHDIR/absent core"

# A saved optimized choice alone must not break startup after disabling it,
# including when switching to a different core or disabling config overrides.
reset_parts
unset platform_default_group platform_steam_downloads platform_epic_store platform_ea_store platform_ubisoft_store platform_battlenet_store
if platform_routing_enabled; then exit 1; fi
crashcore=singbox disoverride=1 platform_prepare_yaml
parts_unmodified
outbound_unmodified

platform_optimize=ON
fake_core="$TMPDIR/CrashCore"
cat >"$fake_core" <<'EOF'
#!/bin/sh
case "$1" in
    -v) printf 'Mihomo Meta test linux amd64\nUse tags: with_gvisor,%s with_ebpf\n' "$FAKE_TAG" ;;
    -t) exit 0 ;;
    *) exit 1 ;;
esac
EOF
chmod +x "$fake_core"
if FAKE_TAG=without_platform_direct platform_check_core "$fake_core" 2>"$CRASHDIR/error"; then exit 1; fi
grep -Fq 'requires a Mihomo build with the platform_direct tag' "$CRASHDIR/error"
FAKE_TAG=platform_direct platform_check_core "$fake_core"
unset platform_optimize platform_fallback_group platform_default_group platform_steam_downloads platform_steam_web

# Exercise the real configuration menu, persist a group with shell syntax,
# clear only one choice, and enter/back out of the independent Leigod submenu.
cp "$scripts/libs/platform_routing.sh" "$scripts/libs/leigod.sh" "$scripts/libs/ebpf_lan.sh" "$CRASHDIR/libs/"
cp "$scripts/menus/platform_routing.sh" "$scripts/menus/leigod.sh" "$CRASHDIR/menus/"
config="$CRASHDIR/configs/ShellCrash.cfg"
: >"$config"
{ printf 'proxy-groups:\n'; cat "$CRASHDIR/groups"; printf 'rules:\n  - MATCH,DIRECT\n'; } >"$CRASHDIR/yamls/config.yaml"
unset platform_battlenet_store
load_lang() { . "$scripts/lang/en/$1.lang"; }
line_break() { :; }
separator_line() { :; }
comp_box() { :; }
btm_box() { :; }
tui_section() { [ "$1" != "${SET_MENU_LEIGOD:-}" ] || leigod_visited=1; }
tui_choice() { :; }
content_line() { :; }
msg_alert() { :; }
common_failed() { exit 1; }
errornum() { exit 1; }
error_letter() { exit 1; }
COMMON_INPUT= COMMON_INPUT_L= COMMON_BACK= COMMON_SUCCESS=
. "$scripts/libs/set_config.sh"
. "$scripts/menus/6_core_config.sh"
set_core_config >/dev/null <<'EOF'
f
1
4
2
2
l
0
0
0
EOF
[ "$leigod_visited" = 1 ]
[ "$platform_steam_web" = "$(sed -n '2p' "$CRASHDIR/expected-groups")" ]
[ "$platform_steam_downloads" = DIRECT ]
(
    cd "$CRASHDIR"
    expected=$platform_steam_web
    unset platform_steam_web platform_steam_downloads
    . "$config"
    [ "$platform_steam_web" = "$expected" ]
    [ "$platform_steam_downloads" = DIRECT ]
    [ ! -e marker ]
)
set_platform_routing >/dev/null <<'EOF'
1
1
0
EOF
[ -z "$platform_steam_web" ]
[ "$platform_steam_downloads" = DIRECT ]
set_platform_routing >/dev/null <<'EOF'
a
3
0
EOF
[ "$platform_default_group" = 'Plain Group' ]
( unset platform_default_group; . "$config"; [ "$platform_default_group" = 'Plain Group' ] )
set_platform_routing >/dev/null <<'EOF'
a
1
0
EOF
[ -z "$platform_default_group" ]
[ "$platform_steam_downloads" = DIRECT ]
set_platform_routing >"$CRASHDIR/menu" <<'EOF'
a
3
b
3
o
0
EOF
grep -Fq 'Steam web, store and community: Reuse matching platform group (otherwise SC-PLATFORM)' "$CRASHDIR/menu"
grep -Fq 'Steam content downloads: DIRECT' "$CRASHDIR/menu"
[ "$platform_optimize" = ON ]
[ "$platform_fallback_group" = "$(sed -n '2p' "$CRASHDIR/expected-groups")" ]
(
    cd "$CRASHDIR"
    expected=$platform_fallback_group
    unset platform_optimize platform_fallback_group platform_default_group
    . "$config"
    [ "$platform_optimize" = ON ]
    [ "$platform_fallback_group" = "$expected" ]
    [ "$platform_default_group" = 'Plain Group' ]
    [ ! -e marker ]
)
set_platform_routing >"$CRASHDIR/menu" <<'EOF'
o
0
EOF
grep -Fq 'Steam web, store and community: Plain Group' "$CRASHDIR/menu"
( unset platform_optimize; . "$config"; [ "$platform_optimize" = OFF ] )
[ "$platform_fallback_group" = "$(sed -n '2p' "$CRASHDIR/expected-groups")" ]

# Offer the generated selector even before the default Mihomo core is set
# explicitly and the saved subscription has any generated entries.
unset crashcore
set_platform_routing >"$CRASHDIR/menu" <<'EOF'
o
1
3
0
EOF
[ "$platform_optimize" = ON ]
[ "$platform_steam_web" = SC-PLATFORM ]
( unset platform_steam_web; . "$config"; [ "$platform_steam_web" = SC-PLATFORM ] )
crashcore=meta

# Start from the same files used by the config generator and chooser. Every
# platform overrides the optimizer default, so no generated rule targets it
# directly. A custom group explicitly opts in; subscription groups do not.
cat >"$CRASHDIR/yamls/config.yaml" <<'EOF'
proxies:
  - {name: Original node, type: direct}
proxy-groups:
  - {name: Subscription, type: select, include-all: true}
  - {name: Explicit, type: select, proxies: [Original node]}
rules:
  - MATCH,Subscription
EOF
cat >"$CRASHDIR/yamls/proxy-groups.yaml" <<'EOF'
  - name: Manual platform
    type: select
    proxies:
      - DIRECT
      - SC-PLATFORM
EOF
set_platform_routing >"$CRASHDIR/menu" <<'EOF'
1
4
0
EOF
[ "$platform_steam_web" = 'Manual platform' ]
(
    . "$scripts/starts/clash_modify.sh"
    core_config="$CRASHDIR/yamls/config.yaml"
    redir_mod=Redir dns_mod=fake-ip hosts_opt=OFF
    mix_port=7890 redir_port=7892 tproxy_port=7893 dns_port=1053 db_port=9090 routing_mark=0
    platform_fallback_group= platform_epic_store=Subscription platform_ea_store=DIRECT
    platform_ubisoft_store=Explicit platform_battlenet_store=DIRECT
    FAKE_TAG=platform_direct modify_yaml || exit 1
    generated="$TMPDIR/config.yaml"
    grep -qxF '  - {name: SC-PLATFORM, type: select, proxies: [SC-PLATFORM-OPTIMIZED, DIRECT]}' "$generated"
    grep -qxF '  - {name: Subscription, type: select, include-all: true}' "$generated"
    grep -qxF '  - {name: Explicit, type: select, proxies: [Original node]}' "$generated"
    grep -qxF '      - SC-PLATFORM' "$generated"
    grep -qxF " - 'RULE-SET,shellcrash-platform-steam_web,Manual platform'" "$generated"
    grep -qxF ' - MATCH,Subscription' "$generated"
    if grep -Eq 'RULE-SET,shellcrash-platform-[a-z_]+,SC-PLATFORM' "$generated"; then exit 1; fi
)

# Reuse the subscription's same platform rules, even if Steam also has
# a domestic split and an explicitly assigned game rule.
(
    reset_parts
    unset platform_steam_web platform_steam_downloads platform_epic_store platform_ea_store platform_ubisoft_store platform_battlenet_store platform_fallback_group
    cat >"$TMPDIR/proxy-groups.yaml" <<'EOF'
  - {name: 🎮 国内游戏, type: select, proxies: [DIRECT]}
  - name: 🎮 Steam
    type: select
    proxies:
      - DIRECT
      - Plain Group
  - {name: 🎮 Epic, type: select, proxies: [DIRECT, Plain Group]}
  - {name: 🎮 EA, type: select, proxies: [DIRECT, Plain Group]}
  - {name: 🎮 Ubisoft, type: select, proxies: [DIRECT, Plain Group]}
  - {name: Plain Group, type: select, proxies: [DIRECT]}
EOF
    cat >"$TMPDIR/rules.yaml" <<'EOF'
  - RULE-SET,steamCN,🎮 国内游戏
  - RULE-SET,steam,🎮 Steam
  - DOMAIN-KEYWORD,playbattlegrounds,🎮 Steam
  - RULE-SET,Epic,🎮 Epic
  - RULE-SET,EA,🎮 EA
  - RULE-SET,Ubisoft,🎮 Ubisoft
  - MATCH,Plain Group
EOF
    cp "$TMPDIR/rules.yaml" "$CRASHDIR/subscription-rules"
    cp "$TMPDIR/proxy-groups.yaml" "$CRASHDIR/subscription-groups"
    if platform_fallback_group='🎮 Steam' platform_prepare_yaml 2>"$CRASHDIR/error"; then exit 1; fi
    grep -Fq 'cannot also contain its own SC-PLATFORM' "$CRASHDIR/error"
    cmp "$CRASHDIR/subscription-groups" "$TMPDIR/proxy-groups.yaml"
    platform_prepare_yaml
    grep -Fq '  - {name: 🎮 国内游戏, type: select, proxies: [DIRECT]}' "$TMPDIR/proxy-groups.yaml"
    grep -Fq '  - {name: Plain Group, type: select, proxies: [DIRECT]}' "$TMPDIR/proxy-groups.yaml"
    for group in Epic EA Ubisoft; do
        grep -Fq "  - {name: 🎮 $group, type: select, proxies: [SC-PLATFORM, DIRECT, Plain Group]}" "$TMPDIR/proxy-groups.yaml"
    done
    awk '/name: 🎮 Steam/{on=1; next} on && /proxies:/{getline; found=($0 == "      - SC-PLATFORM"); exit} END { exit !found }' "$TMPDIR/proxy-groups.yaml"
    grep -Fxq "  - 'RULE-SET,shellcrash-platform-battlenet_store,SC-PLATFORM'" "$TMPDIR/rules.yaml"
    if grep -Eq 'RULE-SET,shellcrash-platform-(steam|epic|ea|ubisoft)' "$TMPDIR/rules.yaml"; then exit 1; fi
    grep -v 'RULE-SET,shellcrash-platform-battlenet_store,' "$TMPDIR/rules.yaml" >"$CRASHDIR/retained-rules"
    cmp "$CRASHDIR/subscription-rules" "$CRASHDIR/retained-rules"
)

# The runtime choice calls the controller for this selector only and preserves
# names with quotes or backslashes in the JSON body.
cat > "$CRASHDIR/libs/controller.sh" <<'EOF'
controller_auth_header() { printf '%s\n' 'X-Test-Authorization: fixture-only'; }
controller_url() { printf 'http://127.0.0.1:9090%s\n' "$1"; }
EOF
curl() {
    printf '%s\n' "$@" >"$CRASHDIR/request"
    return "${curl_status:-0}"
}
msg_alert() { printf '%s\n' "$*"; }
set_platform_routing >"$CRASHDIR/menu" <<'EOF'
s
1
0
EOF
grep -qxF 'http://127.0.0.1:9090/proxies/SC-PLATFORM' "$CRASHDIR/request"
grep -qxF '{"name":"SC-PLATFORM-OPTIMIZED"}' "$CRASHDIR/request"
grep -qxF 'X-Test-Authorization: fixture-only' "$CRASHDIR/request"
platform_fallback_group='Flow "name" \ west'
platform_menu_switch >"$CRASHDIR/menu" <<'EOF'
3
EOF
grep -qxF '{"name":"Flow \"name\" \\ west"}' "$CRASHDIR/request"
curl_status=22
platform_menu_switch >"$CRASHDIR/menu" <<'EOF'
2
EOF
grep -Fq 'Not switched.' "$CRASHDIR/menu"
grep -qxF '{"name":"DIRECT"}' "$CRASHDIR/request"

# Prevent disabling the selector while explicit custom rules/groups use it.
platform_menu_toggle >"$CRASHDIR/menu"
grep -Fq 'yamls/proxy-groups.yaml' "$CRASHDIR/menu"
[ "$platform_optimize" = ON ]
cat >"$CRASHDIR/yamls/proxy-groups.yaml" <<'EOF'
  - {name: Manual platform, type: select, proxies: [DIRECT, 'SC-PLATFORM-OPTIMIZED']}
EOF
platform_menu_toggle >"$CRASHDIR/menu"
grep -Fq 'yamls/proxy-groups.yaml' "$CRASHDIR/menu"
[ "$platform_optimize" = ON ]
cat >"$CRASHDIR/yamls/proxy-groups.yaml" <<'EOF'
  - {name: SC-PLATFORM-backup, type: select, proxies: [DIRECT]} # not a reference to SC-PLATFORM
EOF
printf "%s\n" " - 'IP-CIDR,192.0.2.0/24,SC-PLATFORM,no-resolve' # custom rule" >"$CRASHDIR/yamls/rules.yaml"
platform_menu_toggle >"$CRASHDIR/menu"
grep -Fq 'yamls/rules.yaml' "$CRASHDIR/menu"
[ "$platform_optimize" = ON ]
printf '%s\n' '# - MATCH,SC-PLATFORM' >"$CRASHDIR/yamls/rules.yaml"
platform_menu_toggle >"$CRASHDIR/menu"
[ "$platform_optimize" = OFF ]
( unset platform_optimize; . "$config"; [ "$platform_optimize" = OFF ] )
# The existing custom-rule menu must offer the pending optimized selector
# without requiring a running controller or a restart.
cat >"$CRASHDIR/libs/web_save.sh" <<'EOF'
get_save() { return 1; }
EOF
platform_optimize=ON
. "$scripts/menus/override.sh"
setrules >"$CRASHDIR/menu" <<'EOF'
1
1
example.invalid
3
0
EOF
grep -Fxq -- '- DOMAIN-SUFFIX,example.invalid,SC-PLATFORM' "$CRASHDIR/yamls/rules.yaml"
printf 'Platform routing selection, quoting, optimization and precedence passed\n'
