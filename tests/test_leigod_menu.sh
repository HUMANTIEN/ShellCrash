#!/bin/sh
# Exercise the settings menu and persisted configuration without touching networking.
set -e
scripts=$(CDPATH= cd -- "$(dirname "$0")/../scripts" && pwd)
CRASHDIR=$(mktemp -d)
trap 'rm -rf "$CRASHDIR"' EXIT HUP INT TERM
mkdir -p "$CRASHDIR/configs" "$CRASHDIR/libs" "$CRASHDIR/menus" "$CRASHDIR/yamls"
cp "$scripts/libs/leigod.sh" "$scripts/libs/ebpf_lan.sh" "$CRASHDIR/libs/"
cp "$scripts/menus/leigod.sh" "$CRASHDIR/menus/"
config="$CRASHDIR/configs/ShellCrash.cfg"
cat >"$config" <<'EOF'
redir_mod=Ebpf
firewall_area=1
crashcore=meta
ebpf_interfaces=br-lan
ebpf_source_cidrs=192.168.1.0/24
EOF
leigod_netdir="$CRASHDIR/net"
mkdir -p "$leigod_netdir/br-lan"
printf '1\n' >"$leigod_netdir/br-lan/type"
printf '0x1\n' >"$leigod_netdir/br-lan/flags"
ip() {
    case "$*" in
        '-4 route get 192.168.1.10'|'-4 route get 192.168.1.20') printf '%s dev br-lan src 192.168.1.1\n' "$4" ;;
        *) return 1 ;;
    esac
}
cat >"$CRASHDIR/yamls/config.yaml" <<'EOF'
rule-providers:
  steam: {type: file, path: ./steam.yaml, behavior: domain}
rules:
  - RULE-SET,steam,DIRECT
  - MATCH,DIRECT
EOF
printf ' - RULE-SET,custom,DIRECT\n' >"$CRASHDIR/yamls/rules.yaml"
load_lang() { . "$scripts/lang/en/$1.lang"; }
line_break() { :; }
separator_line() { :; }
tui_section() { :; }
tui_choice() { :; }
content_line() { :; }
btm_box() { :; }
comp_box() { :; }
msg_alert() { :; }
common_failed() { echo 'Unexpected save failure' >&2; exit 1; }
errornum() { echo 'Unexpected menu selection' >&2; exit 1; }
. "$scripts/libs/set_config.sh"
. "$config"
. "$scripts/lang/en/2_settings.lang"
. "$CRASHDIR/menus/leigod.sh"

# New installations start disabled; enabling without a client is refused.
[ "${leigod_mode:-OFF}" = OFF ]
set_leigod <<'EOF'
1
0
EOF
[ "${leigod_mode:-OFF}" = OFF ]
set_leigod <<'EOF'
4
phone=192.168.1.10/32 pc=192.168.1.20/32
1
2
steam-phone:steam  steam-pc:custom steam-phone:steam
0
EOF
[ "$leigod_mode" = ON ]
[ "$leigod_clients" = 'phone=192.168.1.10/32 pc=192.168.1.20/32' ]
[ "$leigod_rule_map" = 'steam-phone:steam steam-pc:custom' ]
[ "$(sed -n 's/^leigod_mode=//p' "$config")" = ON ]
cp "$config" "$CRASHDIR/expected"

# Malformed mappings, nonexistent providers and canceled input leave the old value intact.
set_leigod <<'EOF'
2
bad:steam;touch
2
steam-phone:missing
4
phone=192.168.1.10/32 pc=192.168.1.10/32
4
phone=192.168.1.10/24
4
phone=192.168.2.10/32
4
EOF
cmp "$config" "$CRASHDIR/expected"
[ "$leigod_rule_map" = 'steam-phone:steam steam-pc:custom' ]

# Clear mappings, then disable routing even if the current profile is incompatible.
firewall_area=3
set_leigod <<'EOF'
2

1
0
EOF
[ "$leigod_mode" = OFF ]
[ -z "$leigod_rule_map" ]
grep -qxF "leigod_rule_map=''" "$config"
grep -qxF 'leigod_mode=OFF' "$config"
cp "$config" "$CRASHDIR/expected"
for profile in local hybrid tun wrong-core no-overrides; do
    redir_mod=Ebpf firewall_area=1 crashcore=meta disoverride=0
    case "$profile" in
        local) firewall_area=2 ;;
        hybrid) firewall_area=3 ;;
        tun) redir_mod=Tun ;;
        wrong-core) crashcore=singbox ;;
        no-overrides) disoverride=1 ;;
    esac
    set_leigod <<'EOF'
1
0
EOF
    [ "$leigod_mode" = OFF ]
    cmp "$config" "$CRASHDIR/expected"
done
printf 'Leigod menu enable, mapping, cancellation, disable and scope checks passed\n'
