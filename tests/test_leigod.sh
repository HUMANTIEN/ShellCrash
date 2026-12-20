#!/bin/sh
# Run on Linux/OpenWrt with jq. No live firewall or vendor account is needed.
set -e
scripts=$(CDPATH= cd -- "$(dirname "$0")/../scripts" && pwd)
TMPDIR=$(mktemp -d)
trap 'rm -rf "$TMPDIR"' EXIT HUP INT TERM
BINDIR="$TMPDIR"
CRASHDIR="$scripts"
. "$scripts/libs/leigod.sh"
. "$scripts/libs/ebpf_lan.sh"
lg_conf="$TMPDIR/session.json"
leigod_rule_map='steam-phone:steam steam-pc:steam'
cat >"$lg_conf" <<'EOF'
{"acceleration":[{"Phone":{"state":1,"acc_conf":"{\"game\":{\"id\":\"steam-phone\"},\"rules\":[{\"host\":[\"*.steamstatic.com\",\"dns://proxy\",\"1.1.1.1\",\"853\",\"*\"],\"serv\":[\"s5d\"]}]}"},"PC":{"state":1,"acc_conf":"{\"game\":{\"id\":\"steam-pc\"},\"rules\":[]}"},"Host":{"state":1,"acc_conf":"{\"game\":{\"id\":\"console-game\"},\"rules\":[{\"host\":[\"game.example.net\",\"*.GAME.EXAMPLE.COM\",\"evil.example.com,REJECT\"],\"serv\":[\"s5x://node\"]},{\"host\":[\"unrelated.example.org\"],\"serv\":[\"dns://proxy\"]}]}"}}]}
EOF
[ "$(leigod_sessions "$lg_conf")" = "$(printf 'console Host console-game\npc PC steam-pc\nphone Phone steam-phone')" ]
# The session is not authorization to route every client's traffic.
clients=$(leigod_bindings 'phone=192.168.4.6/32 console=192.168.4.7/32')
ipset() { [ "$*" = 'test target_Phone 192.168.4.6' ]; }
leigod_session_bound "$clients" phone Phone
if leigod_session_bound "$clients" console Host || leigod_session_bound "$clients" pc PC; then exit 1; fi
# Ambiguous active sessions (even a malformed second ID) never select a slot.
ambiguous="$TMPDIR/ambiguous.json"
jq '.acceleration += [{"Phone":{"state":1,"acc_conf":"{\"game\":{\"id\":\"bad id\"}}"}}]' "$lg_conf" >"$ambiguous"
if leigod_sessions "$ambiguous" | grep -q '^phone '; then exit 1; fi
jq '.acceleration[0].Phone.state=0' "$lg_conf" >"$ambiguous"
if leigod_sessions "$ambiguous" | grep -q '^phone '; then exit 1; fi
[ "$(leigod_domains "$lg_conf" Phone)" = 'DOMAIN-WILDCARD,*.steamstatic.com' ]
leigod_empty_rules
leigod_render_slot console Host console-game
[ "$(wc -l <"$leigod_provider_dir/console.txt")" -eq 2 ]
grep -qxF 'DOMAIN-WILDCARD,*.game.example.com' "$leigod_provider_dir/console.txt"
grep -qxF 'DOMAIN,game.example.net' "$leigod_provider_dir/console.txt"
leigod_render_slot phone Phone steam-phone
[ ! -s "$leigod_provider_dir/phone.txt" ]
[ "$(cat "$leigod_provider_dir/phone-steam-phone-steam.txt")" = 'DOMAIN-WILDCARD,*' ]
[ ! -s "$leigod_provider_dir/phone-steam-pc-steam.txt" ]
# Session stops: remove both automatic and mapped rules, leaving ordinary rules.
leigod_render_slot phone '' ''
leigod_render_slot console '' ''
[ ! -s "$leigod_provider_dir/phone-steam-phone-steam.txt" ]
[ ! -s "$leigod_provider_dir/console.txt" ]
# Malformed/stopped sessions do not activate any outbound.
printf '{broken' >"$lg_conf"
[ -z "$(leigod_sessions "$lg_conf")" ]
# DNS-only TProxy rules are not used as general UDP endpoints.
endpoints=$(leigod_endpoints Phone <<'EOF'
-A GAMEACC -p udp -m set --match-set target_Phone src -m multiport --dports 53 -j TPROXY --on-port 10001 --on-ip 10.20.30.40 --tproxy-mark 0x99/0xffffffff
-A GAMEACC -p tcp -m set --match-set target_Phone src -j TPROXY --on-port 51343 --on-ip 10.20.30.40 --tproxy-mark 0x99/0xffffffff
-A GAMEACC -p udp -m set --match-set target_Phone src -j TPROXY --on-port 46852 --on-ip 10.20.30.40 --tproxy-mark 0x99/0xffffffff
-A GAMEACC -p tcp -m set --match-set target_PC src -j TPROXY --on-port 52855 --on-ip 10.20.30.40 --tproxy-mark 0x99/0xffffffff
EOF
)
[ "$endpoints" = "$(printf 'tcp 10.20.30.40 51343 0x99/0xffffffff\nudp 10.20.30.40 46852 0x99/0xffffffff')" ]
printf 'tcp 0 0 10.20.30.40:51343 0.0.0.0:* LISTEN 20881/acc-gw.router\n' | leigod_listener_ready tcp 10.20.30.40 51343
if printf 'tcp 0 0 10.20.30.40:51343 0.0.0.0:* LISTEN 1/unrelated\n' | leigod_listener_ready tcp 10.20.30.40 51343; then exit 1; fi
# Require distinct /32 hosts within resolved selectors and on their actual LAN.
leigod_netdir="$TMPDIR/net"
mkdir -p "$leigod_netdir/br-lan"
printf '1\n' >"$leigod_netdir/br-lan/type"
printf '0x1\n' >"$leigod_netdir/br-lan/flags"
ebpf_source_cidrs='192.168.4.0/25 fd00::/64'
ebpf_interfaces=br-lan
ip() {
    case "$*" in
        '-4 route get 192.168.4.6'|'-4 route get 192.168.4.7') printf '%s dev br-lan src 192.168.4.1\n' "$4" ;;
        '-4 route get 192.168.4.8') printf '192.168.4.8 dev tailscale0 src 100.64.0.1\n' ;;
        '-4 route show table all') printf 'default dev eth0\nlocal default dev lo table 10000\n' ;;
        '-4 rule show') printf '0: from all lookup local\n10000: from all lookup 10001\n32766: from all lookup main\n' ;;
        *) return 1 ;;
    esac
}
[ "$(leigod_validate_clients 'phone=192.168.4.6/32 console=192.168.4.7/32')" = "$clients" ]
for bad in 'phone=192.168.4.6/24' 'phone=192.168.04.6/32' 'phone=192.168.4.6/32 pc=192.168.4.6/32' 'phone=192.168.4.6/32 phone=192.168.4.7/32' 'phone=100.64.0.1/32' 'phone=192.168.4.200/32' 'phone=192.168.4.8/32'; do
    if leigod_validate_clients "$bad" >/dev/null; then exit 1; fi
done
# Allocation skips routes, table references, and used priorities.
[ "$(leigod_policy_ids)" = '10002 10001' ]
# Configuration must bind both vendor and mapped rules to the selected source;
# unbound PC is never added, and earlier subscription rules retain precedence.
leigod_mode=ON firewall_area=1 leigod_clients='phone=192.168.4.6/32 console=192.168.4.7/32'
mkdir -p "$TMPDIR/bin"
for cmd in iptables iptables-restore netstat; do
    printf '#!/bin/sh\nexit 0\n' >"$TMPDIR/bin/$cmd"
    chmod +x "$TMPDIR/bin/$cmd"
done
PATH="$TMPDIR/bin:$PATH"
export PATH
logger() { :; }
printf ' - {name: base, type: direct}\n' >"$TMPDIR/proxies.yaml"
printf '  steam: {type: file, path: steam.yaml}\n' >"$TMPDIR/rule-providers.yaml"
printf ' - DOMAIN,earlier.example,DIRECT\n - RULE-SET,steam,DIRECT\n - MATCH,DIRECT\n' >"$TMPDIR/rules.yaml"
leigod_prepare_yaml
[ "$(cat "$leigod_manifest")" = "$(printf '%s\nmap steam-phone:steam\nmap steam-pc:steam' "$clients")" ]
grep -qxF ' - AND,((SRC-IP-CIDR,192.168.4.7/32),(RULE-SET,sc-leigod-console)),SC-LEIGOD-console #雷神联动' "$TMPDIR/rules.yaml"
grep -qxF ' - AND,((SRC-IP-CIDR,192.168.4.6/32),(RULE-SET,steam),(RULE-SET,sc-leigod-phone-steam-phone-steam)),SC-LEIGOD-phone' "$TMPDIR/rules.yaml"
if grep -q 'SC-LEIGOD-pc' "$TMPDIR/rules.yaml"; then exit 1; fi
awk '/earlier.example/{earlier=NR} /sc-leigod-phone-steam-phone-steam/{mapped=NR} /^ - RULE-SET,steam,DIRECT$/{base=NR} END{exit !(earlier<mapped && mapped<base)}' "$TMPDIR/rules.yaml"
cp "$TMPDIR/rules.yaml" "$TMPDIR/previous"
leigod_clients='pc=192.168.4.200/32'
if leigod_prepare_yaml; then exit 1; fi
[ ! -f "$leigod_manifest" ] && cmp "$TMPDIR/rules.yaml" "$TMPDIR/previous"
# A stop without ownership must never remove external rules, and an invalid
# legacy marker must not be interpreted as ownership of the old fixed table.
watch_root="$TMPDIR/watch"
mkdir -p "$watch_root/starts" "$watch_root/libs"
cp "$scripts/starts/leigod_watch.sh" "$watch_root/starts/"
cp "$scripts/libs/leigod.sh" "$scripts/libs/ebpf_lan.sh" "$watch_root/libs/"
printf 'TMPDIR="%s"\nBINDIR="%s"\n' "$TMPDIR" "$BINDIR" >"$watch_root/libs/get_config.sh"
export LEIGOD_TEST_LOG="$TMPDIR/firewall.log"
for cmd in ip iptables; do
    cat >"$TMPDIR/bin/$cmd" <<'EOF'
#!/bin/sh
printf '%s %s\n' "${0##*/}" "$*" >>"$LEIGOD_TEST_LOG"
case "$*" in
    '-4 rule show'|'-4 route show table all'|'-w -t mangle -S') exit 0 ;;
esac
exit 0
EOF
    chmod +x "$TMPDIR/bin/$cmd"
done
stop_watch() { sh "$watch_root/starts/leigod_watch.sh" stop; }
stop_watch
[ ! -e "$LEIGOD_TEST_LOG" ]
: >"$TMPDIR/leigod-owned"
if stop_watch; then exit 1; fi
[ ! -e "$LEIGOD_TEST_LOG" ]
printf '10012 10017 SC_LG_10012\n' >"$TMPDIR/leigod-owned"
stop_watch
[ ! -e "$TMPDIR/leigod-owned" ]
grep -qxF 'ip -4 rule del pref 10017 fwmark 1396899841/0xffffffff lookup 10012' "$LEIGOD_TEST_LOG"
grep -qxF 'ip -4 route del local default dev lo table 10012 proto 186' "$LEIGOD_TEST_LOG"
grep -qxF 'iptables -w -t mangle -D PREROUTING -i lo -m mark --mark 1396899841/0xffffffff -m comment --comment sc-leigod -j SC_LG_10012' "$LEIGOD_TEST_LOG"
# No global first jump or fixed table cleanup is permitted.
if grep -Eq 'table 199|pref 98|PREROUTING -j' "$LEIGOD_TEST_LOG"; then exit 1; fi
cp "$LEIGOD_TEST_LOG" "$TMPDIR/stopped"
stop_watch
cmp "$LEIGOD_TEST_LOG" "$TMPDIR/stopped"
printf 'Leigod client scope, session authorization, rule updates, stop and endpoint selection passed\n'
