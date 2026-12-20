#!/bin/sh
# Run with sh tests/test_ebpf_lan.sh.
set -e
CRASHDIR=$(CDPATH= cd -- "$(dirname "$0")/../scripts" && pwd)
. "$CRASHDIR/libs/ebpf_lan.sh"
. "$CRASHDIR/libs/ebpf_config.sh"
. "$CRASHDIR/menus/ebpf.sh"
. "$CRASHDIR/menus/tui_lite.sh"
. "$CRASHDIR/lang/en/2_settings.lang"
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT HUP INT TERM
net=$test_dir/net
TMPDIR=$test_dir

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
link() {
    mkdir -p "$net/$1" "$net/$1/$2"
    printf '%s\n' "${3:-1}" >"$net/$1/type"
    printf '%s\n' 0x1 >"$net/$1/flags"
}
ip() {
    case "$*" in
        '-4 route show') printf '%s\n' "$fixture_routes4" ;;
        '-6 route show') printf '%s\n' "$fixture_routes6" ;;
        *) return 1 ;;
    esac
}
expect_lan() {
    actual=$(ebpf_lan_detect "$net") || fail "not detected: $1"
    [ "$actual" = "$1" ] || fail "expected '$1', got '$actual'"
}
expect_no_lan() {
    if actual=$(ebpf_lan_detect "$net"); then fail "$1: detected '$actual'"; fi
}
contains() { grep -Fq -- "$1" "$2" || fail "missing '$1' in $2"; }

link uplink0 device
link bridge-home bridge
link br-lan bridge
link lan2 bridge
link enp0s1 device
link enp0s2 device
link docker0 bridge
link wg0 device 65534
link lo device 772

# OpenWrt must use the logical LAN L3 device, even with multiple LAN-named
# bridges. Route data has the real /22, /27, and IPv6 prefixes.
(
    ubus() {
        case "$*" in
            'call network.interface.lan status') printf '{"l3_device":"%s"}\n' "$logical_lan" ;;
            'call network.interface.wan status') printf '{"l3_device":"%s"}\n' "$logical_wan" ;;
            'call network.interface.wan6 status') return 1 ;;
            *) return 1 ;;
        esac
    }
    jsonfilter() { sed -n 's/^.*"l3_device":"\([^"]*\)".*$/\1/p'; }
    logical_lan=bridge-home logical_wan=uplink0
    fixture_routes4='default via 100.64.0.1 dev uplink0
192.168.48.0/22 dev bridge-home proto kernel scope link src 192.168.50.7
10.53.4.32/27 dev bridge-home proto kernel scope link src 10.53.4.40
192.168.48.0/22 dev bridge-home proto kernel scope link src 192.168.50.8
169.254.0.0/16 dev bridge-home proto kernel scope link
127.0.0.0/8 dev bridge-home proto kernel scope link
192.168.33.1 dev bridge-home proto kernel scope link
10.80.0.0/16 via 192.168.50.1 dev bridge-home proto static
10.9.0.0/16 dev bridge-home proto kernel scope link linkdown
10.8.0.0/16 dev br-lan proto kernel scope link
172.17.0.0/16 dev docker0 proto kernel scope link'
    fixture_routes6='default via fe80::1 dev uplink0 proto ra
fd21:3456:78::/56 dev bridge-home proto kernel
2001:db8:100:2::/64 dev bridge-home proto ra
fe80::/64 dev bridge-home proto kernel
ff00::/8 dev bridge-home proto kernel
fd21:3456:78::1/128 dev bridge-home proto kernel
fd22::/64 via fe80::42 dev bridge-home proto static'
    ipv6_redir=ON
    expect_lan 'openwrt bridge-home 192.168.48.0/22 10.53.4.32/27 fd21:3456:78::/56 2001:db8:100:2::/64'
    ipv6_redir=OFF
    expect_lan 'openwrt bridge-home 192.168.48.0/22 10.53.4.32/27'
    logical_wan=bridge-home
    expect_no_lan 'ubus points LAN and WAN to the same device'
)

# Explicit LAN bridge wins over an otherwise eligible Ethernet link.
(
    printf '0x0\n' >"$net/lan2/flags"
    fixture_routes6=
    fixture_routes4='default via 100.64.0.1 dev uplink0
10.8.0.0/16 dev br-lan proto kernel scope link
192.168.96.0/20 dev enp0s1 proto kernel scope link'
    expect_lan 'bridge br-lan 10.8.0.0/16'
    printf '0x0\n' >"$net/br-lan/flags"
    expect_lan 'ethernet enp0s1 192.168.96.0/20'
)

fixture_routes4='default via 192.168.98.1 dev enp0s1 proto dhcp
192.168.96.0/20 dev enp0s1 proto kernel scope link src 192.168.98.77
172.17.0.0/16 dev docker0 proto kernel scope link'
fixture_routes6='default via fe80::1 dev enp0s1 proto ra
fd00:0123::/64 dev enp0s1 proto kernel
fe80::/64 dev enp0s1 proto kernel'
ipv6_redir=ON
expect_lan 'one-arm enp0s1 192.168.96.0/20 fd00:0123::/64'
(
    fixture_routes4=
    expect_lan 'one-arm enp0s1 fd00:0123::/64'
    ipv6_redir=OFF
    expect_no_lan 'only IPv6 prefixes and IPv6 interception off'
)
(
    fixture_routes4="$fixture_routes4
default via 172.21.0.1 dev enp0s2 metric 700
172.21.0.0/24 dev enp0s2 proto kernel scope link"
    expect_no_lan 'two uplinks with different metrics'
)
(
    fixture_routes4="$fixture_routes4
192.0.2.0/27 dev enp0s2 proto kernel scope link"
    expect_no_lan 'mixed public and private Ethernet networks'
)
(
    fixture_routes6='default via fe80::2 dev enp0s2 proto ra'
    ipv6_redir=OFF
    expect_no_lan 'different IPv4 and IPv6 uplinks, even with IPv6 interception off'
)
(
    fixture_routes4='default dev docker0
172.17.0.0/16 dev docker0 proto kernel scope link'
    fixture_routes6=
    expect_no_lan 'only container network'
    fixture_routes4='default dev wg0
10.50.0.0/16 dev wg0 proto kernel scope link'
    expect_no_lan 'only tunnel network'
    fixture_routes4='default via 192.0.2.1 dev enp0s1
192.0.2.0/27 dev enp0s1 proto kernel scope link'
    expect_no_lan 'public-only uplink'
    fixture_routes4='default via 192.168.4.1 dev enp0s1
192.168.8.0/24 dev enp0s1 proto kernel scope link'
    expect_no_lan 'gateway outside the connected network'
    fixture_routes4='default nhid 20 proto static
192.168.8.0/24 dev enp0s1 proto kernel scope link'
    expect_no_lan 'unknown default-route devices'
)
(
    fixture_routes4="$fixture_routes4
192.168.100.0/24 dev enp0s2 proto kernel scope link"
    expect_no_lan 'overlapping IPv4 on two links'
)
(
    fixture_routes6="$fixture_routes6
fd00:123::/56 dev enp0s2 proto kernel"
    expect_no_lan 'overlapping IPv6 on two links'
)

# First startup with no scope or selectors resolves to shared, sends those
# selectors to the real listener generator and leaves stored settings empty.
crashcore=meta
firewall_area= ebpf_interfaces= ebpf_source_cidrs=
(
    ebpf_lan_resolve "$net" || fail 'first startup did not detect LAN'
    : >"$TMPDIR/listeners.yaml"
    ebpf_write_listener || fail 'first startup listener could not be built'
    contains '        - '\''enp0s1'\''' "$TMPDIR/listeners.yaml"
    contains '        - '\''192.168.96.0/20'\''' "$TMPDIR/listeners.yaml"
    awk '
        /    (local|shared):$/ { scope=$1 }
        $1=="enable:" { enabled[scope]=$2 }
        END { exit !(enabled["local:"]=="false" && enabled["shared:"]=="true") }
    ' "$TMPDIR/listeners.yaml" || fail 'first startup did not enable shared only'
)
(
    firewall_area=1 ipv6_redir=OFF
    fixture_routes4='default via 10.44.80.1 dev enp0s1
10.44.80.0/21 dev enp0s1 proto kernel scope link'
    ebpf_lan_resolve "$net" || fail 'startup did not re-detect LAN'
    [ "$ebpf_source_cidrs" = '10.44.80.0/21' ] || fail 'cached or guessed prefix used'
)
(
    # With no IP route information, manual containers and local-only must
    # still bypass discovery, and a partial manual list must not be filled.
    ip() { return 1; }
    firewall_area=1 ebpf_interfaces=docker0 ebpf_source_cidrs=172.17.0.0/16
    ebpf_lan_resolve "$net" && ebpf_validate_config || fail 'manual container profile changed'
    [ "$ebpf_interfaces $ebpf_source_cidrs" = 'docker0 172.17.0.0/16' ] || fail 'manual selectors replaced'
    ebpf_source_cidrs=
    ebpf_lan_resolve "$net" || fail 'partial manual profile triggered autodetection'
    if ebpf_validate_config 2>/dev/null; then fail 'partial manual profile was accepted'; fi
    firewall_area=2 ebpf_interfaces=
    ebpf_lan_resolve "$net" && ebpf_validate_config || fail 'explicit local-only requires a LAN'
)

# Use the production routing menu with an isolated shell configuration.
CFG_PATH=$test_dir/saved
menu_output=$test_dir/menu
load_lang() { :; }
. "$CRASHDIR/menus/2_settings.sh"
setconfig() { printf '%s=%s\n' "$1" "$2" >>"$CFG_PATH"; }
btm_box() { :; }
comp_box() { content_line "$*"; }
top_box() { :; }
msg_alert() { content_line "$*"; }
common_success() { :; }
common_failed() { fail 'save failed'; }
errornum() { fail 'unexpected menu selection'; }
expect_saved() {
    actual=$(sort "$CFG_PATH")
    expected=$(printf '%s\n' "$1" | sort)
    [ "$actual" = "$expected" ] || fail "expected writes '$expected', got '$actual'"
}
redir_mod=Redir firewall_area= dns_mod=redir_host

# Direct activation defaults to LAN-only, without capturing the live selectors.
(
    : >"$CFG_PATH"
    set_ebpf_mode "$net" >"$menu_output"
    expect_saved 'firewall_area=1
redir_mod=Ebpf'
    [ "$firewall_area:$redir_mod:$ebpf_interfaces:$ebpf_source_cidrs" = '1:Ebpf::' ] || fail 'first activation pinned live selectors'
    contains 'Possible one-arm side router' "$menu_output"
)

(
    ip() { return 1; }
    : >"$CFG_PATH"
    if set_ebpf_mode "$net" >"$menu_output"; then fail 'activated without a LAN or explicit scope'; fi
    contains "$SET_EBPF_ADVANCED_HINT" "$menu_output"
    [ ! -s "$CFG_PATH" ] && [ -z "$firewall_area" ] && [ "$redir_mod" = Redir ] || fail 'failed activation changed configuration'

    firewall_area=2
    set_ebpf_mode "$net" >"$menu_output"
    expect_saved 'firewall_area=2
redir_mod=Ebpf'
)

(
    : >"$CFG_PATH"
    if (crashcore=clash; set_ebpf_mode "$net") >"$menu_output"; then fail 'activated without Meta'; fi
    if (disoverride=1; set_ebpf_mode "$net") >"$menu_output"; then fail 'activated with overrides disabled'; fi
    [ ! -s "$CFG_PATH" ] || fail 'a failed guard saved an eBPF profile'
)

# Suitable scopes and selectors survive legacy mode switches; pure and bypass
# cannot be activated as eBPF scopes and use shared only after validation.
(
    firewall_area=3 ebpf_interfaces=docker0 ebpf_source_cidrs=172.17.0.0/16
    ip() { return 1; }
    : >"$CFG_PATH"
    set_redir_mod >"$menu_output" <<'EOF'
a
3
1
0
EOF
    expect_saved 'firewall_area=3
redir_mod=Ebpf
redir_mod=Redir
dns_mod=redir_host'
    [ "$firewall_area:$redir_mod:$ebpf_interfaces:$ebpf_source_cidrs" = '3:Redir:docker0:172.17.0.0/16' ] || fail 'legacy mode switch lost the profile'
)
for legacy_scope in 4 5; do
    (
        : >"$CFG_PATH"
        firewall_area=$legacy_scope ebpf_interfaces=docker0
        if set_ebpf_mode "$net" >"$menu_output"; then fail 'activated a partial manual profile'; fi
        [ ! -s "$CFG_PATH" ] && [ "$firewall_area" = "$legacy_scope" ] || fail 'failed activation reset a legacy scope'
        ebpf_interfaces=
        set_ebpf_mode "$net" >"$menu_output"
        expect_saved 'firewall_area=1
redir_mod=Ebpf'
    )
done

# The advanced editor remains reachable when detection fails. Cancel and failed
# validation leave the draft private; a successful save does not activate eBPF.
(
    ip() { return 1; }
    : >"$CFG_PATH"
    set_redir_mod >"$menu_output" <<'EOF'
a
0
b
4
docker0
s
0
7
0
0
EOF
    [ ! -s "$CFG_PATH" ] && [ -z "$ebpf_interfaces$ebpf_source_cidrs" ] && [ "$redir_mod" = Redir ] || fail 'invalid/canceled draft escaped the editor'

    set_redir_mod >"$menu_output" <<'EOF'
b
4
docker0
5
172.17.0.0/16
s
0
EOF
    expect_saved "ebpf_interfaces='docker0'
ebpf_source_cidrs='172.17.0.0/16'
ebpf_cgroup_path=''
ebpf_local_plane=tc"
    [ "$redir_mod" = Redir ] || fail 'advanced save activated eBPF'
    : >"$CFG_PATH"
    set_redir_mod >"$menu_output" <<'EOF'
a
0
0
EOF
    [ ! -s "$CFG_PATH" ] && [ "$redir_mod" = Redir ] || fail 'opening/canceling the picker changed the mode'
    contains "$SET_EBPF_SCOPE" "$menu_output"
    set_redir_mod >"$menu_output" <<'EOF'
a
1
0
EOF
    expect_saved 'firewall_area=1
redir_mod=Ebpf'
    [ "$redir_mod:$firewall_area" = 'Ebpf:1' ] || fail 'scope picker ignored the saved manual profile'
)

# Scope applies directly in the legacy scope menu, updating only firewall_area.
# Hybrid must still reject the local-only cgroup root behavior.
(
    redir_mod=Ebpf firewall_area=2 ebpf_local_plane=cgroup ebpf_cgroup_path=
    ebpf_interfaces=docker0 ebpf_source_cidrs=172.17.0.0/16
    ebpf_dns_profiles='172.17.0.0/16=fake-ip,off' ebpf_dns_ipv6=off
    : >"$CFG_PATH"
    set_redir_mod >"$menu_output" <<'EOF'
7
3
0
0
EOF
    [ ! -s "$CFG_PATH" ] && [ "$firewall_area" = 2 ] || fail 'invalid hybrid scope was saved'
    ebpf_local_plane=tc
    set_redir_mod >"$menu_output" <<'EOF'
7
3
0
0
EOF
    expect_saved 'firewall_area=3'
    [ "$redir_mod:$firewall_area:$ebpf_dns_ipv6" = 'Ebpf:3:off' ] || fail 'scope changed mode or DNS'

    : >"$CFG_PATH"
    set_redir_mod >"$menu_output" <<'EOF'
7
4
0
0
EOF
    expect_saved 'firewall_area=4
redir_mod='
    [ "$ebpf_dns_ipv6" = off ] || fail 'leaving eBPF discarded DNS preferences'
)

printf 'eBPF LAN discovery tests passed\n'
