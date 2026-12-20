#!/bin/sh
# Run on Linux/OpenWrt with jq. No live firewall or vendor account is needed.
set -e
scripts=$(CDPATH= cd -- "$(dirname "$0")/../scripts" && pwd)
TMPDIR=$(mktemp -d)
trap 'rm -rf "$TMPDIR"' EXIT HUP INT TERM
BINDIR="$TMPDIR"
. "$scripts/libs/leigod.sh"
lg_conf="$TMPDIR/session.json"
leigod_rule_map='steam-phone:steam steam-pc:steam'
cat >"$lg_conf" <<'EOF'
{"acceleration":[{"Phone":{"state":1,"acc_conf":"{\"game\":{\"id\":\"steam-phone\"},\"rules\":[{\"host\":[\"*.steamstatic.com\",\"dns://proxy\",\"1.1.1.1\",\"853\",\"*\"],\"serv\":[\"s5d\"]}]}"},"PC":{"state":1,"acc_conf":"{\"game\":{\"id\":\"steam-pc\"},\"rules\":[]}"},"Host":{"state":1,"acc_conf":"{\"game\":{\"id\":\"console-game\"},\"rules\":[{\"host\":[\"game.example.net\",\"*.GAME.EXAMPLE.COM\",\"evil.example.com,REJECT\"],\"serv\":[\"s5x://node\"]},{\"host\":[\"unrelated.example.org\"],\"serv\":[\"dns://proxy\"]}]}"}}]}
EOF
[ "$(leigod_sessions "$lg_conf")" = "$(printf 'console Host console-game\npc PC steam-pc\nphone Phone steam-phone')" ]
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
printf 'Leigod session, rule updates, stop and endpoint selection passed\n'
