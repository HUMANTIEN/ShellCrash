#!/bin/sh
# Run with sh tests/test_ebpf_proxy.sh.
set -e
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT HUP INT TERM
mkdir -p "$work/install/libs" "$work/run"
CRASHDIR=$work/install
TMPDIR=$work/run
redir_mod=Ebpf
firewall_area=3
crashcore=meta
disoverride=0
mix_port=7890
ebpf_interfaces='br-lan docker0'
ebpf_source_cidrs='192.168.50.0/24 172.17.0.0/16 fd00:1234::/64'
ebpf_local_plane=tc
ebpf_cgroup_path=
ebpf_dns_profiles=
ebpf_dns_ipv6=
ebpf_tailscale_clients=
ipv6_redir=ON
db_port=9090
cp "$root/scripts/libs/ebpf_config.sh" "$CRASHDIR/libs/"
. "$root/scripts/libs/ebpf_proxy.sh"

# Model fw4 and inspect the exact transaction without touching host firewall.
backend=fw4
nft() {
    case "$*" in
        'list tables') [ "$backend" != iptables ] ;;
        'list chain inet fw4 input') [ "$backend" != native6 ] ;;
        'list ruleset')
            if [ "$backend" = native6 ]; then
                printf '%s\n' 'table ip6 filter {' 'chain INPUT {' 'type filter hook input priority filter; policy drop;' '}' '}'
            else
                printf '%s\n' 'table inet fw4 {' 'chain input {' 'type filter hook input priority filter; policy drop;' '}' '}'
            fi ;;
        '-a list ruleset')
            if [ -f "$work/nft-installed" ]; then
                printf '%s\n' 'table inet fw4 {' 'chain input {' \
                    'accept comment "shellcrash-ebpf-proxy" # handle 41' \
                    'accept comment "other-service" # handle 42' '}' '}'
            fi ;;
        'list table inet shellcrash_ebpf_proxy') [ -f "$work/nft-installed" ] ;;
        '-f -')
            cat >"$work/nft-batch"
            if [ "$backend" = native6 ] && grep -Fq 'insert rule ip6 ' "$work/nft-batch" && grep -Fq 'ip saddr 192.168.0.0/16' "$work/nft-batch"; then return 1; fi
            if grep -q '^delete table' "$work/nft-batch"; then rm -f "$work/nft-installed"; else : >"$work/nft-installed"; fi ;;
        *) return 1 ;;
    esac
}
iptables() { return 1; }
ip6tables() {
    printf '%s\n' "$*" >>"$work/ip6tables.log"
    case "$*" in
        '-w -S INPUT') return 0 ;;
        '-w -S SC_EBPF_PROXY6') [ -f "$work/ipt6-installed" ] ;;
        '-w -N SC_EBPF_PROXY6') : >"$work/ipt6-installed" ;;
        '-w -I INPUT 1 -j SC_EBPF_PROXY6') : ;;
        '-w -C INPUT -j SC_EBPF_PROXY6') [ -f "$work/ipt6-installed" ] ;;
        '-w -X SC_EBPF_PROXY6') rm -f "$work/ipt6-installed" ;;
        *) : ;;
    esac
}
ebpf_proxy_firewall_allow
for expected in \
    'add rule inet shellcrash_ebpf_proxy input iifname "br-lan" ip saddr 192.168.50.0/24 tcp dport 7890 return' \
    'add rule inet shellcrash_ebpf_proxy input iifname "docker0" ip saddr 172.17.0.0/16 udp dport 7890 return' \
    'add rule inet shellcrash_ebpf_proxy input iifname "br-lan" ip6 saddr fd00:1234::/64 tcp dport 7890 return' \
    'add rule inet shellcrash_ebpf_proxy input iifname != "lo" tcp dport 7890 drop' \
    'add rule inet shellcrash_ebpf_proxy input iifname != "lo" udp dport 7890 drop' \
    'insert rule inet fw4 input iifname "br-lan" ip6 saddr fd00:1234::/64 udp dport 7890 counter accept comment "shellcrash-ebpf-proxy"'; do
    grep -Fqx "$expected" "$work/nft-batch" || { echo "missing nft rule: $expected" >&2; exit 1; }
done
! grep -Eq 'dport (9090|53|1053)|0\.0\.0\.0/0|::/0' "$work/nft-batch"
ebpf_proxy_firewall_allow
[ -f "$work/nft-installed" ]
ebpf_proxy_firewall_cleanup
[ ! -f "$work/nft-installed" ]
grep -Fqx 'delete rule inet fw4 input handle 41' "$work/nft-batch"
! grep -q 'handle 42' "$work/nft-batch"

# Native ip6 filter hooks must never receive IPv4 source selectors.
backend=native6
ebpf_source_cidrs='192.168.0.0/16'
ebpf_proxy_firewall_allow
! grep -Fq 'insert rule ip6 ' "$work/nft-batch"
ebpf_proxy_firewall_cleanup

# Existing iptables-only routers get the same TCP+UDP source/interface gate.
backend=iptables
ebpf_source_cidrs='192.168.50.0/24 172.17.0.0/16 fd00:1234::/64'
rm -f "$work/nft-installed"
iptables() {
    printf '%s\n' "$*" >>"$work/iptables.log"
    case "$*" in
        '-w -S INPUT') return 0 ;;
        '-w -S SC_EBPF_PROXY') [ -f "$work/ipt-installed" ] ;;
        '-w -N SC_EBPF_PROXY') : >"$work/ipt-installed" ;;
        '-w -I INPUT 1 -j SC_EBPF_PROXY') : ;;
        '-w -C INPUT -j SC_EBPF_PROXY') [ -f "$work/ipt-installed" ] ;;
        '-w -X SC_EBPF_PROXY') rm -f "$work/ipt-installed" ;;
        *) : ;;
    esac
}
ip6tables() {
    printf '%s\n' "$*" >>"$work/ip6tables.log"
    case "$*" in
        '-w -S INPUT') return 0 ;;
        '-w -S SC_EBPF_PROXY6') [ -f "$work/ipt6-installed" ] ;;
        '-w -N SC_EBPF_PROXY6') : >"$work/ipt6-installed" ;;
        '-w -I INPUT 1 -j SC_EBPF_PROXY6') : ;;
        '-w -C INPUT -j SC_EBPF_PROXY6') [ -f "$work/ipt6-installed" ] ;;
        '-w -X SC_EBPF_PROXY6') rm -f "$work/ipt6-installed" ;;
        *) : ;;
    esac
}
ebpf_proxy_firewall_allow
grep -Fqx -- '-w -A SC_EBPF_PROXY -i br-lan -s 192.168.50.0/24 -p tcp --dport 7890 -j ACCEPT' "$work/iptables.log"
grep -Fqx -- '-w -A SC_EBPF_PROXY -i docker0 -s 172.17.0.0/16 -p udp --dport 7890 -j ACCEPT' "$work/iptables.log"
grep -Fqx -- '-w -A SC_EBPF_PROXY ! -i lo -p tcp --dport 7890 -j DROP' "$work/iptables.log"
(ebpf_source_cidrs='0.0.0.0/0'; ebpf_proxy_firewall_allow) && { echo 'accepted IPv4 /0' >&2; exit 1; }
(ebpf_source_cidrs='::/0'; ebpf_proxy_firewall_allow) && { echo 'accepted IPv6 /0' >&2; exit 1; }
(ebpf_interfaces=''; ebpf_proxy_firewall_allow) && { echo 'accepted missing interface' >&2; exit 1; }
# Local-only does not install a LAN guard or publish its proxy listener.
(
    firewall_area=2
    ebpf_proxy_firewall_cleanup
    ebpf_proxy_firewall_allow
)
printf 'eBPF mixed proxy firewall tests passed\n'
