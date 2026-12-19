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

printf 'eBPF controller LAN binding tests passed\\n'

# Firewall helper must create a narrow rule for the selected LAN CIDR and
# remove it without touching other input policy. The command fakes avoid any
# host firewall mutation in this test.
FW="$work/fake-firewall"
mkdir -p "$FW/bin"
cat >"$FW/bin/iptables" <<'EOF_IPT'
#!/bin/sh
printf '%s\n' "$*" >>"$FW/iptables.log"
case "$1" in
    -C) [ -f "$FW/rule" ] ;;
    -I) : >"$FW/rule"; exit 0 ;;
    -D) rm -f "$FW/rule"; exit 0 ;;
esac
EOF_IPT
chmod +x "$FW/bin/iptables"
export FW
cat >"$FW/bin/nft" <<'EOF_NFT'
#!/bin/sh
exit 1
EOF_NFT
chmod +x "$FW/bin/nft"
PATH="$FW/bin:$PATH"
redir_mod=Ebpf
ebpf_controller_host=192.168.50.1
db_port=9090
ebpf_source_cidrs='192.168.50.0/24'
. "$root/scripts/libs/ebpf_controller_firewall.sh"
ebpf_controller_firewall_allow
 grep -q -- '-s 192.168.50.0/24 -d 192.168.50.1 -p tcp --dport 9090' "$FW/iptables.log"
ebpf_controller_firewall_cleanup
[ "$(grep -c -- '-D INPUT' "$FW/iptables.log")" -ge 1 ]
printf 'eBPF controller LAN binding tests passed\\n'
