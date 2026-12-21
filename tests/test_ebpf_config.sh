#!/bin/sh
# Run with sh tests/test_ebpf_config.sh.
set -e
scripts=$(CDPATH= cd -- "$(dirname "$0")/../scripts" && pwd)
. "$scripts/libs/ebpf_config.sh"
. "$scripts/starts/clash_modify.sh"
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT HUP INT TERM
fail() { echo "FAIL: $*" >&2; exit 1; }
logger() { :; }
contains() { grep -qFx -- "$1" "$2" || fail "missing line $1"; }
assert_rejected() { if ( "$@" ) >/dev/null 2>&1; then fail "unexpected success: $*"; fi; }

CRASHDIR="$test_dir/crash"
TMPDIR="$CRASHDIR/tmp"
BINDIR="$TMPDIR"
mkdir -p "$CRASHDIR/yamls" "$CRASHDIR/libs" "$TMPDIR"
cp "$scripts/libs/ebpf_config.sh" "$scripts/libs/dns_hijack.sh" "$CRASHDIR/libs/"
core_config="$CRASHDIR/yamls/config.yaml"
redir_mod=Ebpf
crashcore=meta
disoverride=0
firewall_area=1
ebpf_interfaces='br-lan docker0'
ebpf_source_cidrs='192.168.0.0/16 172.17.0.0/16 fd00::/8 ::ffff:192.0.2.0/120'
ebpf_local_plane=tc
ebpf_cgroup_path=
ipv6_redir=ON
dns_redir=ON
mix_port=7890
authentication='user:pass'
redir_port=7892
tproxy_port=7893
db_port=9090
dns_port=1053
dns_mod=redir_host
hosts_opt=OFF
skip_cert=OFF
fakeip4=198.18.0.1/16
fakeip6=fc00::/18
dns_resolver=223.5.5.5
dns_nameserver=223.5.5.5
routing_mark=666

# Each scope uses the current mihomo option shape; only shared gets selectors.
for firewall_area in 1 2 3; do
    : >"$TMPDIR/listeners.yaml"
    ebpf_write_listener || fail "scope $firewall_area"
    awk -v area="$firewall_area" '
        /    local:$/ { scope="local" }
        /    shared:$/ { scope="shared" }
        /      enable:/ { actual[scope]=$2 }
        END { exit !(actual["local"]==(area==1 ? "false" : "true") && actual["shared"]==(area==2 ? "false" : "true")) }
    ' "$TMPDIR/listeners.yaml" || fail "incorrect scope $firewall_area"
    contains '      data-plane: tc' "$TMPDIR/listeners.yaml"
    contains '      data-plane: packet_rewrite' "$TMPDIR/listeners.yaml"
    if [ "$firewall_area" != 2 ]; then
        contains '      default-interface: true' "$TMPDIR/listeners.yaml"
        contains "        - 'docker0'" "$TMPDIR/listeners.yaml"
        contains "        - '172.17.0.0/16'" "$TMPDIR/listeners.yaml"
        contains "        - 'fd00::/8'" "$TMPDIR/listeners.yaml"
        contains '      include-source-cidr:' "$TMPDIR/listeners.yaml"
    else
        ! grep -q 'include-source-cidr:' "$TMPDIR/listeners.yaml" || fail 'local includes shared selector'
        (ebpf_interfaces=; ebpf_source_cidrs=; ebpf_validate_config) || fail 'local needs no downstream selector'
    fi
    [ "$(grep -c '      dns-mode: respect_policy' "$TMPDIR/listeners.yaml")" -eq 2 ]
    [ "$(grep -c '      ipv6: true' "$TMPDIR/listeners.yaml")" -eq 2 ]
done
(
    firewall_area=1
    ebpf_tailscale_clients='100.100.88.0/24 100.90.33.2/32 fd7a:115c:a1e0:88::/64 fd7a:115c:a1e0::2/128'
    : >"$TMPDIR/listeners.yaml"
    ebpf_write_listener
    awk '/^  - name: / { name=$3 } name=="shellcrash-tailscale" {print}' "$TMPDIR/listeners.yaml" >"$TMPDIR/tail.yaml"
    contains '      interface: [tailscale0]' "$TMPDIR/tail.yaml"
    contains '      data-plane: socket_assign' "$TMPDIR/tail.yaml"
    contains '      strict-source: true' "$TMPDIR/tail.yaml"
    contains "        - '100.100.88.0/24'" "$TMPDIR/tail.yaml"
    contains "        - '100.90.33.2/32'" "$TMPDIR/tail.yaml"
    contains "        - 'fd7a:115c:a1e0:88::/64'" "$TMPDIR/tail.yaml"
    contains "        - 'fd7a:115c:a1e0::2/128'" "$TMPDIR/tail.yaml"
    ! grep -q 'br-lan\|192.168.0.0/16' "$TMPDIR/tail.yaml" || fail 'LAN selectors leaked into Tailnet'
    contains '      default-interface: false' "$TMPDIR/tail.yaml"
    awk '/^  - name: / { name=$3 } name=="shellcrash-ebpf" {print}' "$TMPDIR/listeners.yaml" >"$TMPDIR/lan.yaml"
    contains '      data-plane: packet_rewrite' "$TMPDIR/lan.yaml"
    contains '      default-interface: true' "$TMPDIR/lan.yaml"
    contains "        - 'br-lan'" "$TMPDIR/lan.yaml"
    ! grep -q 'tailscale0\|100.100.88.0/24' "$TMPDIR/lan.yaml" || fail 'Tailnet selectors leaked into LAN'
    assert_rejected ebpf_check_tailscale_core /dev/null
    printf '#!/bin/sh\nprintf "Use tags: with_ebpf,ebpf_strict_source\\n"\n' >"$TMPDIR/tags"
    chmod +x "$TMPDIR/tags"
    ebpf_check_tailscale_core "$TMPDIR/tags" || fail 'compatible Tailnet core rejected'
    (firewall_area=3; assert_rejected ebpf_validate_config)
    (ebpf_interfaces=tailscale0; assert_rejected ebpf_validate_config)
    ebpf_validate_tailscale_clients '100.64.0.0/10 100.127.255.255/32 FD7A:115C:A1E0::/48'
    for bad in 100.100.88.0/9 100.63.255.255/32 100.128.0.0/24 100.100.88.256/32 100.100.88.0/33 192.168.0.1/32 fd7a:115c:a1e0::/47 fd7a:115c:a1e1::/48 '100.90.33.2/32 *'; do
        (ebpf_tailscale_clients=$bad; assert_rejected ebpf_validate_config)
    done
)
(ebpf_local_plane=cgroup; ebpf_cgroup_path=/sys/fs/cgroup/host.slice; ipv6_redir=OFF; dns_redir=OFF; : >"$TMPDIR/listeners.yaml"; ebpf_write_listener)
contains '      data-plane: cgroup' "$TMPDIR/listeners.yaml"
contains "      cgroup-path: '/sys/fs/cgroup/host.slice'" "$TMPDIR/listeners.yaml"
contains '      ipv6: false' "$TMPDIR/listeners.yaml"
contains '      dns-mode: off' "$TMPDIR/listeners.yaml"
(
    firewall_area=3
    ebpf_dns_profiles='172.17.0.0/16=fake-ip,off 172.17.2.0/24=real-ip,fake-ip'
    for dns_redir in ON OFF LAN LOCAL; do
        : >"$TMPDIR/listeners.yaml"
        ebpf_write_listener || fail "DNS scope $dns_redir"
        awk -v mode="$dns_redir" '
            /    local:$/ { scope="local" }
            /    shared:$/ { scope="shared" }
            /      dns-mode:/ { actual[scope]=$2 }
            END {
                exit !(actual["local"]==(mode=="ON" || mode=="LOCAL" ? "respect_policy" : "off") &&
                    actual["shared"]==(mode=="ON" || mode=="LAN" ? "respect_policy" : "off"))
            }
        ' "$TMPDIR/listeners.yaml" || fail "incorrect DNS scope $dns_redir"
        case "$dns_redir" in
            ON|LAN)
                contains '      dns-ipv6: off' "$TMPDIR/listeners.yaml"
                contains "        - source-cidr: ['172.17.0.0/16']" "$TMPDIR/listeners.yaml"
                contains "        - source-cidr: ['172.17.2.0/24']" "$TMPDIR/listeners.yaml"
                contains '          mode: real-ip' "$TMPDIR/listeners.yaml"
                contains '          ipv6: fake-ip' "$TMPDIR/listeners.yaml"
                ;;
            *)
                ! grep -q 'dns-source-policy:' "$TMPDIR/listeners.yaml" || fail "inactive shared policy emitted ($dns_redir)"
                ;;
        esac
    done
    dns_redir=LAN
    test_core="$TMPDIR/version-test"
    printf '#!/bin/sh\nprintf "Use tags: with_ebpf\\n"\n' >"$test_core"
    chmod +x "$test_core"
    assert_rejected ebpf_check_dns_policy_core "$test_core"
    printf '#!/bin/sh\nprintf "Use tags: with_ebpf,ebpf_dns_policy\\n"\n' >"$test_core"
    ebpf_check_dns_policy_core "$test_core" || fail 'policy-capable core rejected'
    dns_redir=OFF
    ebpf_check_dns_policy_core /nonexistent || fail 'OFF unnecessarily requires policy-capable core'
)
(ebpf_dns_profiles='172.17.0.0/33=real-ip,off'; assert_rejected ebpf_validate_config)
(ebpf_dns_profiles='172.17.0.0/16=real-ip,on'; assert_rejected ebpf_validate_config)
(ebpf_dns_ipv6=real-ip; assert_rejected ebpf_validate_config)
for invalid in '' / /sys/fs/cgroup /sys//fs/cgroup/ ../bad '/sys/fs/cgroup/../bad' '/sys/fs/cgroup/host:bad'; do
    (ebpf_local_plane=cgroup; ebpf_cgroup_path=$invalid; assert_rejected ebpf_validate_config)
done
for invalid in '' '  ' lo 'br-lan lo' 'br*' 'br0,eth0' '0123456789abcdef' 'x: y' '..'; do
    (ebpf_interfaces=$invalid; assert_rejected ebpf_validate_config)
done
for invalid in '' '  ' '10.0.0.0' '256.0.0.0/8' '10.01.0.0/8' '10.0.0.0/33' '10.0.0.0/-1' '10.0.0.0/8/9' '10.0.0.0/8 #x' 'fd00::/129' 'fd00:::1/64' 'fd00::1::2/64' 'fd00:abcd:0:0:0:0:0/64' '::ffff:999.1.1.1/128' 'fe80::1%eth0/64' '::/bogus'; do
    (ebpf_source_cidrs=$invalid; assert_rejected ebpf_validate_config)
done
(crashcore=clash; assert_rejected ebpf_validate_config)
(disoverride=1; assert_rejected ebpf_validate_config)
(firewall_area=5; assert_rejected ebpf_validate_config)
(ebpf_local_plane=bogus; assert_rejected ebpf_validate_config)

# User and subscription listener sequences must become one list; do not edit sources.
cat >"$core_config" <<'EOF'
proxies: []
listeners:
- name: existing-base
  type: socks
  port: 3128
rules:
 - MATCH,DIRECT
EOF
cat >"$CRASHDIR/yamls/user.yaml" <<'EOF'
tun: {enable: false}
allow-lan: true
log-level: info
listeners:
  - type: http
    name: existing-user
    port: 8080
EOF
cat >"$CRASHDIR/yamls/others.yaml" <<'EOF'
listeners:
    - name: existing-other
      type: mixed
      port: 8890
EOF
cat >"$TMPDIR/CrashCore" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$TMPDIR/CrashCore"
modify_yaml || fail 'configuration merge'
config="$TMPDIR/config.yaml"
contains '  - name: existing-base' "$config"
contains '  - type: http' "$config"
contains '    name: existing-user' "$config"
contains '  - name: existing-other' "$config"
contains '  - name: shellcrash-ebpf' "$config"
contains 'external-controller: 127.0.0.1:9090' "$config"
contains 'allow-lan: true' "$config"
contains "bind-address: '*'" "$config"
contains 'redir-port: 0' "$config"
contains 'tproxy-port: 0' "$config"
contains 'authentication: ["user:pass"]' "$config"
contains '  listen: 127.0.0.1:1053' "$config"
for key in listeners allow-lan tun log-level external-controller; do
    [ "$(grep -c "^$key:" "$config")" -eq 1 ] || fail "duplicate key $key"
done
! grep -q 'shellcrash-ebpf' "$core_config" || fail 'subscription modified'
! grep -q 'shellcrash-ebpf' "$CRASHDIR/yamls/user.yaml" || fail 'user config modified'

# Local-only explicitly keeps the main proxy listener private.
firewall_area=2
generate_set_and_hosts_yaml
contains 'allow-lan: false' "$TMPDIR/set.yaml"
contains 'bind-address: 127.0.0.1' "$TMPDIR/set.yaml"
firewall_area=3

# Conflicting/ambiguous listeners and WAN-exposing overrides must fail before test.
for line in 'tun: {enable: true}' 'allow-lan: false' 'bind-address: 127.0.0.1' 'redir-port: 7892' 'external-controller: :9090' '"external-controller": 0.0.0.0:9090' 'external-controller-tls: :9443' 'log-level: error' 'dns: {listen: ":53"}' 'listeners: [{name: hidden, type: tun}]'; do
    printf '%s\n' "$line" >"$CRASHDIR/yamls/user.yaml"
    assert_rejected ebpf_prepare_yaml
done
for type in ebpf tun tproxy redir; do
    printf 'listeners:\n  - name: conflicting\n    type: %s\n' "$type" >"$CRASHDIR/yamls/user.yaml"
    assert_rejected ebpf_prepare_yaml
done
printf 'listeners:\n  - name: shellcrash-ebpf\n    type: socks\n' >"$CRASHDIR/yamls/user.yaml"
assert_rejected ebpf_prepare_yaml
printf 'dns:\n  enable: true\n  listen: 0.0.0.0:53\n' >"$CRASHDIR/yamls/user.yaml"
assert_rejected ebpf_prepare_yaml
printf 'tun:\n  enable: true\n' >"$CRASHDIR/yamls/user.yaml"
assert_rejected ebpf_prepare_yaml
printf 'listeners:\n  - name: one\n    type: socks\n    "type": ebpf\n' >"$CRASHDIR/yamls/user.yaml"
assert_rejected ebpf_prepare_yaml
printf 'dns:\n  enable: true\n  listen: 127.0.0.1:15353\n  nameserver: [223.5.5.5]\n' >"$CRASHDIR/yamls/user.yaml"
modify_yaml || fail 'loopback custom DNS'
contains '  listen: 127.0.0.1:15353' "$config"
[ "$(grep -c '^dns:' "$config")" -eq 1 ] || fail 'duplicate custom DNS'

# A core rejection is fatal (not a successful fallback). Keep failed YAML for diagnosis.
printf '#!/bin/sh\nexit 1\n' >"$TMPDIR/CrashCore"
assert_rejected modify_yaml
[ ! -e "$config" ] || fail 'fallback config exists after eBPF validation failure'
contains '  - name: shellcrash-ebpf' "$TMPDIR/error.yaml"
echo 'PASS: eBPF selection, validation, listener merge, safe overrides and fatal core rejection'
