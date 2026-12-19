#!/bin/sh
# Run with sh tests/test_dns_config.sh.
set -e
scripts=$(CDPATH= cd -- "$(dirname "$0")/../scripts" && pwd)
. "$scripts/starts/clash_modify.sh"
. "$scripts/starts/singbox_modify.sh"
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT HUP INT TERM
fail() { echo "FAIL: $*" >&2; exit 1; }
logger() { :; }
contains() { grep -qFx -- "$1" "$2" || fail "missing $1 in $2"; }
assert_rejected() { if ( "$@" ) >/dev/null 2>&1; then fail "unexpected success: $*"; fi; }

CRASHDIR="$test_dir/crash"
TMPDIR="$CRASHDIR/tmp"
BINDIR="$TMPDIR"
mkdir -p "$CRASHDIR/yamls" "$CRASHDIR/jsons" "$CRASHDIR/libs" "$TMPDIR"
cp "$scripts/libs/ebpf_config.sh" "$scripts/libs/dns_hijack.sh" "$CRASHDIR/libs/"
core_config="$CRASHDIR/yamls/config.yaml"
redir_mod=Tproxy
crashcore=meta
firewall_area=1
firewall_mod=iptables
dns_mod=custom
dns_redir=ON
dns_redir_port=1053
dns_port=1053
mix_port=7890
redir_port=7892
tproxy_port=7893
db_port=9090
routing_mark=666
hosts_opt=ON
ecs_subnet=ON
dns_protect=OFF
skip_cert=OFF
cat >"$TMPDIR/CrashCore" <<'EOF'
#!/bin/sh
case "$1" in
    format) cat "$3" ;;
    -t|check) [ ! -f "$(dirname "$0")/reject-core" ] ;;
    *) exit 1 ;;
esac
EOF
chmod +x "$TMPDIR/CrashCore"
cat >"$core_config" <<'EOF'
---
dns:
  enable: true
  listen: ':1053'
  enhanced-mode: fake-ip
  fake-ip-range: 198.19.0.0/16
  fake-ip-filter: ['+.example.test']
  nameserver: [https://dns.example.test/dns-query]
  nameserver-policy:
    'rule-set:custom': [tls://ns.example.test]
  proxy-server-nameserver: [10.0.0.1]
  ipv6: false
hosts:
  'a.example.test': 10.0.0.2
use-system-hosts: false
profile:
  store-fake-ip: true
rules:
 - MATCH,DIRECT
EOF
config="$TMPDIR/config.yaml"
modify_yaml || fail 'custom Clash configuration'
contains "  listen: ':1053'" "$config"
contains '  fake-ip-range: 198.19.0.0/16' "$config"
contains "  fake-ip-filter: ['+.example.test']" "$config"
contains '  nameserver: [https://dns.example.test/dns-query]' "$config"
contains "    'rule-set:custom': [tls://ns.example.test]" "$config"
contains '  proxy-server-nameserver: [10.0.0.1]' "$config"
contains '  ipv6: false' "$config"
contains "  'a.example.test': 10.0.0.2" "$config"
contains 'use-system-hosts: false' "$config"
contains '  store-fake-ip: true' "$config"
! grep -q 'time.android.com\|^rule-providers:\|ecs-override' "$config" || fail 'unexpected DNS optimization'

# Explicit fragments override individual top-level sections, without duplicate keys.
printf '"dns": {enable: true, listen: ":1053", nameserver: [tls://user.test]}\n' >"$CRASHDIR/yamls/user.yaml"
printf 'dns: {enable: true, listen: ":1053", nameserver: [tls://others.test]}\nhosts: {b.example.test: 10.0.0.3}\n' >"$CRASHDIR/yamls/others.yaml"
modify_yaml || fail 'explicit Clash DNS override'
contains '"dns": {enable: true, listen: ":1053", nameserver: [tls://user.test]}' "$config"
contains 'hosts: {b.example.test: 10.0.0.3}' "$config"
! grep -q 'tls://others.test\|a.example.test\|https://dns.example.test' "$config" || fail 'duplicate DNS/hosts'
rm -f "$CRASHDIR/yamls/user.yaml"
modify_yaml || fail 'others.yaml DNS override'
contains 'dns: {enable: true, listen: ":1053", nameserver: [tls://others.test]}' "$config"
rm -f "$CRASHDIR/yamls/others.yaml"

# A changed listener is not rewritten to the shell default; mismatched own-port hijack fails.
sed -i "s/:1053/:5353/" "$core_config"
assert_rejected modify_yaml
(dns_redir_port=5353; modify_yaml) || fail 'explicit external redirection port'
contains "  listen: ':5353'" "$config"
(dns_redir=OFF; modify_yaml) || fail 'no DNS redirection'
contains "  listen: ':5353'" "$config"

# Missing DNS is preserved when interception does not require it.
printf 'rules:\n - MATCH,DIRECT\n' >"$core_config"
assert_rejected modify_yaml
(dns_redir=OFF; modify_yaml) || fail 'missing DNS without interception'
! grep -q '^dns:\|^hosts:' "$config" || fail 'generated DNS for absent source'
(dns_redir_port=53; modify_yaml) || fail 'external DNS interception without core DNS'

# eBPF hijacks internally (no listener is necessary), but an explicit listener must be safe.
redir_mod=Ebpf
ebpf_interfaces=br-lan
ebpf_source_cidrs=192.168.0.0/16
printf 'dns:\n  enable: true\n  nameserver: [tls://ebpf.test]\nrules:\n - MATCH,DIRECT\n' >"$core_config"
modify_yaml || fail 'eBPF internal DNS without listener'
contains '  nameserver: [tls://ebpf.test]' "$config"
! grep -q '  listen:' "$config" || fail 'synthetic eBPF DNS listener'
sed -i '/  enable: true/a\  listen: 0.0.0.0:5353' "$core_config"
modify_yaml || fail 'eBPF subscription wildcard DNS narrowed'
contains '  listen: 127.0.0.1:5353' "$config"
contains '  listen: 0.0.0.0:5353' "$core_config"
cp "$core_config" "$CRASHDIR/yamls/user.yaml"
assert_rejected modify_yaml
rm -f "$CRASHDIR/yamls/user.yaml"
sed -i 's/0.0.0.0:5353/127.0.0.1:5353/' "$core_config"
modify_yaml || fail 'eBPF loopback override'
contains '  listen: 127.0.0.1:5353' "$config"
sed -i 's/enable: true/enable: false/' "$core_config"
assert_rejected modify_yaml
(dns_redir=OFF; modify_yaml) || fail 'eBPF disabled DNS without interception'
contains '  enable: false' "$config"
printf 'rules:\n - MATCH,DIRECT\n' >"$core_config"
(dns_redir=OFF; modify_yaml) || fail 'eBPF missing DNS without interception'
! grep -q '^dns:' "$config" || fail 'generated eBPF DNS for absent source'
touch "$TMPDIR/reject-core"
(dns_redir=OFF; assert_rejected modify_yaml)
[ ! -e "$config" ] || fail 'invalid custom YAML fallback'
rm -f "$TMPDIR/reject-core"

# Sing-box format emits pretty-printed JSON. Preserve DNS exactly, along with its
# route resolver/resolve rules and named HTTP/TLS dependencies.
redir_mod=Tproxy
crashcore=singbox
core_v=1.14.0
core_config="$CRASHDIR/jsons/config.json"
cat >"$core_config" <<'EOF'
{
  "dns": {
    "servers": [
      {
        "type": "https",
        "tag": "dns_proxy",
        "server": "9.9.9.9"
      },
      {
        "type": "fakeip",
        "tag": "fake-custom",
        "inet4_range": "198.19.0.0/16"
      }
    ],
    "rules": [
      {
        "domain_suffix": [
          "example.test"
        ],
        "server": "fake-custom"
      }
    ],
    "final": "dns_proxy",
    "reverse_mapping": false
  },
  "outbounds": [
    {"type": "direct", "tag": "DIRECT"},
    {"type": "block", "tag": "REJECT"},
    {"type": "selector", "tag": "GLOBAL", "outbounds": ["DIRECT"]}
  ],
  "certificate": {
    "store": "system"
  },
  "http_clients": [
    {"tag": "custom-http", "detour": "DIRECT"}
  ],
  "experimental": {
    "cache_file": {
      "enabled": true,
      "store_fakeip": true
    },
    "clash_api": {
      "external_controller": "127.0.0.1:9999"
    }
  },
  "route": {
    "default_domain_resolver": {
      "server": "dns_proxy"
    },
    "rules": [
      {
        "process_name": [
          "client"
        ],
        "action": "resolve",
        "server": "dns_proxy"
      }
    ]
  }
}
EOF
mkdir -p "$TMPDIR/jsons"
modify_json || fail 'custom Sing-box configuration'
# Compare the entire preserved DNS object and route, not only their tags.
{ echo '{'; sed -n '/^  "dns":/,/^  "outbounds":/p' "$core_config" | sed '$d' | sed '$s/,$//'; echo '}'; } >"$test_dir/expected-dns.json"
cmp "$test_dir/expected-dns.json" "$TMPDIR/jsons/dns.json" || fail 'Sing-box DNS changed'
{ echo '{'; sed -n '/^  "route":/,$p' "$core_config"; } >"$test_dir/expected-route.json"
cmp "$test_dir/expected-route.json" "$TMPDIR/jsons/route.json" || fail 'Sing-box route changed'
contains '    "store": "system"' "$TMPDIR/jsons/certificate.json"
contains '    {"tag": "custom-http", "detour": "DIRECT"}' "$TMPDIR/jsons/http_clients.json"
contains '      "store_fakeip": true' "$TMPDIR/jsons/experimental.json"
! grep -q '127.0.0.1:9999' "$TMPDIR/jsons/experimental.json" || fail 'subscription API binding overrode ShellCrash'
! grep -q 'dns_resolver\|dns_fakeip' "$TMPDIR/jsons/add_route.json" || fail 'generated resolver/ fake IP'
[ ! -e "$TMPDIR/jsons/add_hosts.json" ] || fail 'generated hosts DNS'
[ ! -e "$TMPDIR/jsons/add_rule_set.json" ] || fail 'generated DNS rule set'

# An explicit DNS fragment replaces the original (does not concatenate DNS servers).
printf '{"dns":{"servers":[{"type":"local","tag":"cust"}]}}\n' >"$CRASHDIR/jsons/dns.json"
rm -f "$TMPDIR/jsons/"*
modify_json || fail 'explicit Sing-box DNS override'
[ ! -e "$TMPDIR/jsons/dns.json" ] || fail 'duplicate Sing-box DNS'
cmp "$CRASHDIR/jsons/dns.json" "$TMPDIR/jsons/cust_dns.json" || fail 'explicit Sing-box DNS changed'
touch "$TMPDIR/reject-core"
assert_rejected modify_json
rm -f "$TMPDIR/reject-core" "$CRASHDIR/jsons/dns.json" "$TMPDIR/jsons/"*
# A source without DNS must not gain a managed DNS object.
printf '{\n  "outbounds": [\n    {"type": "direct", "tag": "DIRECT"}\n  ]\n}\n' >"$core_config"
modify_json || fail 'absent Sing-box DNS'
[ ! -e "$TMPDIR/jsons/dns.json" ] || fail 'generated missing DNS'
[ ! -e "$TMPDIR/jsons/add_hosts.json" ] || fail 'generated hosts DNS'
echo 'PASS: custom Clash/eBPF/Sing-box DNS, explicit override, interception compatibility and no fallback'
