#!/bin/sh
set -e

ROOT=$(cd "$(dirname "$0")/.." && pwd)
CRASHDIR=$ROOT/scripts
. "$CRASHDIR/libs/dns_hijack.sh"

# Capture firewall commands without invoking firewall tools or changing the host.
ckcmd() { return 1; }
iptables() {
    case "$*" in
        '-h') return 0 ;;
        '-j REDIRECT -h') echo '--to-ports' ;;
        *) printf 'iptables %s\n' "$*" ;;
    esac
}
ip6tables() {
    case "$*" in
        '-h') return 0 ;;
        '-j REDIRECT -h') echo '--to-ports' ;;
        *) printf 'ip6tables %s\n' "$*" ;;
    esac
}
nft() { printf 'nft %s\n' "$*"; }

fw_wan=OFF
ipv6_redir=OFF
quic_rj=OFF
common_ports=OFF
routing_mark=7894
redir_port=7892
dns_redir_port=1053
mix_port=7890
tproxy_port=7893
host_ipv4=192.0.2.0/24
local_ipv4=192.0.2.1
host_ipv6=2001:db8::/64
reserve_ipv6=::1/128

. "$CRASHDIR/starts/fw_iptables.sh"
. "$CRASHDIR/starts/fw_nftables.sh"

assert_rule() {
    if printf '%s\n' "$rules" | grep -Fq -e "$2"; then actual=yes; else actual=no; fi
    if [ "$actual" != "$1" ]; then
        echo "$backend: area=$firewall_area scope=${dns_redir:-default} vm=$vm_redir: expected $1: $2" >&2
        exit 1
    fi
}

# area scope VM expected-ordinary-LAN expected-local expected-VM
while read -r firewall_area dns_redir vm_redir shared local guest; do
    [ "$dns_redir" != default ] || dns_redir=
    vm_ipv4=198.51.100.0/24
    if [ "$vm_redir" = empty ]; then
        vm_redir=ON
        vm_ipv4=
    fi
    local_proxy=false lan_proxy=false
    case "$firewall_area" in 2|3) local_proxy=true ;; esac
    case "$firewall_area" in 1|3|5) lan_proxy=true ;; esac
    for redir_mod in Redir Ebpf; do
        expected=no
        if [ "$shared" = yes ] || [ "$local" = yes ] || { [ "$guest" = yes ] && [ "$redir_mod" != Ebpf ]; }; then
            expected=yes
        fi
        if dns_hijack_active; then actual=yes; else actual=no; fi
        if [ "$actual" != "$expected" ]; then
            echo "$redir_mod: area=$firewall_area scope=${dns_redir:-default} vm=$vm_redir: expected DNS active=$expected" >&2
            exit 1
        fi
    done

    redir_mod=Redir
    backend=iptables
    rules=$(start_iptables || :)
    for proto in udp tcp; do
        assert_rule "$shared" "-I PREROUTING -p $proto --dport 53 -j shellcrash_dns"
        assert_rule "$local" "-I OUTPUT -p $proto --dport 53 -j shellcrash_dns_out"
        assert_rule "$guest" "-I PREROUTING -p $proto --dport 53 -j shellcrash_vm_dns"
        [ "$local_proxy" != true ] || assert_rule yes "-A shellcrash_out -p $proto --dport 53 -j RETURN"
        [ "$lan_proxy" != true ] || assert_rule yes "-A shellcrash -p $proto --dport 53 -j RETURN"
    done

    backend=nftables
    rules=$(start_nftables || :)
    for proto in udp tcp; do
        assert_rule "$shared" "prerouting_dns $proto dport 53 redirect to 1053"
        assert_rule "$local" "output_dns $proto dport 53 redirect to 1053"
        assert_rule "$guest" "prerouting_vm_dns $proto dport 53 redirect to 1053"
        [ "$local_proxy" != true ] || assert_rule yes "output $proto dport 53 return"
        [ "$lan_proxy" != true ] || assert_rule yes "prerouting $proto dport 53 return"
    done
done <<'EOF'
3 default OFF yes yes no
3 ON OFF yes yes no
3 OFF ON no no no
3 LAN ON yes no yes
3 LOCAL ON no yes no
1 LOCAL OFF no no no
2 LAN OFF no no no
1 LAN OFF yes no no
2 LOCAL OFF no yes no
4 ON OFF no no no
4 LAN ON no no yes
4 LAN empty no no no
5 LAN OFF no no no
EOF

echo 'DNS hijack scope tests passed'
