#!/bin/sh
set -e
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/install/configs" "$work/run"
CRASHDIR=$work/install
TMPDIR=$work/run
BINDIR=$work/run
redir_mod=Ebpf
db_port=9090
secret='test_secret_0123456789'
ebpf_controller_host=192.168.50.1
printf '2: br-lan    inet 192.168.50.1/24 scope global br-lan\n' >"$work/addr"
ip() { [ "$1" = -o ] && [ "$2" = -4 ] && [ "$3" = addr ] && cat "$work/addr"; }
. "$root/scripts/libs/controller.sh"
# The helper must reject wildcards, public addresses and invalid tokens.
! ebpf_controller_lan_host 0.0.0.0
! ebpf_controller_lan_host 8.8.8.8
! ebpf_controller_lan_host '192.168.50.1;touch'
ebpf_controller_lan_host 192.168.50.1
ebpf_controller_secret_valid "$secret"
! ebpf_controller_secret_valid short

printf '192.168.50.1:9090\n' >"$TMPDIR/ebpf-controller"
printf '%s\n' "$secret" >"$TMPDIR/ebpf-controller.secret"
touch "$TMPDIR/ebpf-started"
[ "$(controller_url /ui/)" = 'http://192.168.50.1:9090/ui/' ]
[ "$(controller_auth_header)" = "Authorization: Bearer $secret" ]
rm -f "$TMPDIR/ebpf-controller.secret"
! controller_is_lan
[ "$(controller_url /ui/)" = 'http://127.0.0.1:9090/ui/' ]

# The generated Clash config must expose only the controller, never the proxy
# listeners, when LAN dashboard access is enabled.
mkdir -p "$work/config"
TMPDIR="$work/run"
CRASHDIR="$work/install"
BINDIR="$TMPDIR"
redir_mod=Ebpf
mix_port=7890
redir_port=7892
tproxy_port=7893
db_port=9090
secret="$secret"
ebpf_controller_host=192.168.50.1
authentication=''
generate_set_and_hosts_yaml() { :; }
. "$root/scripts/starts/clash_modify.sh"
generate_set_and_hosts_yaml || :
[ "$(awk -F': ' '/^external-controller:/ {print $2}' "$TMPDIR/set.yaml")" = '192.168.50.1:9090' ]
grep -q '^secret: '\''test_secret_0123456789'\''$' "$TMPDIR/set.yaml"
grep -q '^bind-address: 127.0.0.1$' "$TMPDIR/set.yaml"
grep -q '^mixed-port: 7890$' "$TMPDIR/set.yaml"

# Exercise the firewall command boundary without modifying the host firewall.
mkdir -p "$CRASHDIR/libs"
cp "$root/scripts/libs/controller.sh" "$root/scripts/libs/ebpf_config.sh" "$CRASHDIR/libs/"
. "$root/scripts/libs/ebpf_controller_firewall.sh"
nft() {
    case "$*" in
        'list tables') [ "$backend" != iptables ] ;;
        'list chain inet fw4 input') [ "$backend" = fw4 ] ;;
        'list ruleset') printf '%s\n' 'table ip filter {' 'chain INPUT {' 'type filter hook input priority filter; policy drop;' '}' '}' ;;
        'list table inet shellcrash_ebpf_api') [ -f "$work/nft-installed" ] ;;
        '-a list ruleset')
            if [ -f "$work/nft-installed" ]; then
                printf '%s\n' 'table inet fw4 {' 'chain input {' \
                    'accept comment "shellcrash-ebpf-controller" # handle 99' \
                    'accept comment "other-service" # handle 100' '}' '}'
            fi ;;
        '-f -')
            cat >"$work/nft-batch"
            if grep -q '^delete table' "$work/nft-batch"; then rm -f "$work/nft-installed"; else : >"$work/nft-installed"; fi ;;
        *) return 1 ;;
    esac
}
iptables() {
    printf '%s\n' "$*" >>"$work/iptables.log"
    case "$*" in
        '-w -S INPUT') [ "$backend" != native ] ;;
        '-w -S SC_EBPF_API'|'-w -C INPUT -j SC_EBPF_API') [ -f "$work/ipt-installed" ] ;;
        '-w -I INPUT 1 -j SC_EBPF_API') : >"$work/ipt-installed" ;;
        '-w -X SC_EBPF_API') rm -f "$work/ipt-installed" ;;
    esac
}
firewall_area=1
ebpf_interfaces='br-lan docker0'
ebpf_source_cidrs='192.168.50.0/24 172.17.0.0/16 fd00::/64'
backend=fw4
ebpf_controller_firewall_allow
grep -Fq 'insert rule inet fw4 input iifname { "br-lan", "docker0" } ip saddr 192.168.50.0/24 ip daddr 192.168.50.1 tcp dport 9090' "$work/nft-batch"
grep -Fq 'ip saddr 172.17.0.0/16 ip daddr 192.168.50.1 tcp dport 9090 return' "$work/nft-batch"
grep -Fq 'iifname != "lo" ip daddr 192.168.50.1 tcp dport 9090 drop' "$work/nft-batch"
if grep -Eq 'fd00| 0\.0\.0\.0' "$work/nft-batch"; then exit 1; fi
ebpf_controller_firewall_allow
[ -f "$work/nft-installed" ]
(ebpf_controller_host= ebpf_source_cidrs=; ebpf_controller_firewall_cleanup)
[ "$(sed -n '/^delete /p' "$work/nft-batch")" = "$(printf '%s\n' 'delete rule inet fw4 input handle 99' 'delete table inet shellcrash_ebpf_api')" ]

backend=native
(firewall_area=2; ebpf_interfaces=unused; ebpf_controller_firewall_allow)
grep -Fq 'insert rule ip filter INPUT iifname { "br-lan" }' "$work/nft-batch"
ebpf_controller_firewall_cleanup
backend=iptables
: >"$work/iptables.log"
ebpf_controller_firewall_allow
grep -Fq -- '-A SC_EBPF_API -i br-lan -s 192.168.50.0/24 -d 192.168.50.1 -p tcp --dport 9090 -j ACCEPT' "$work/iptables.log"
grep -Fq -- '-A SC_EBPF_API ! -i lo -d 192.168.50.1 -p tcp --dport 9090 -j DROP' "$work/iptables.log"
(ebpf_controller_host= ebpf_source_cidrs=; ebpf_controller_firewall_cleanup)
[ ! -f "$work/ipt-installed" ]
for invalid in '' '0.0.0.0/0' 'fd00::/64' '192.168.50.0/33'; do
    if (ebpf_source_cidrs=$invalid; ebpf_controller_firewall_allow); then exit 1; fi
done
printf 'eBPF controller LAN binding and firewall tests passed\n'
