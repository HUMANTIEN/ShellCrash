#!/bin/sh
# Run with sh tests/test_ebpf_dns_menu.sh.
set -e
scripts=$(CDPATH= cd -- "$(dirname "$0")/../scripts" && pwd)
CRASHDIR=$(mktemp -d)
trap 'rm -rf "$CRASHDIR"' EXIT HUP INT TERM
mkdir -p "$CRASHDIR/configs" "$CRASHDIR/libs"
cp "$scripts/libs/ebpf_config.sh" "$CRASHDIR/libs/"
config="$CRASHDIR/configs/ShellCrash.cfg"

load_lang() { . "$scripts/lang/en/$1.lang"; }
line_break() { :; }
separator_line() { :; }
tui_section() { :; }
tui_choice() { :; }
content_line() { :; }
sub_content_line() { :; }
comp_box() { :; }
common_success() { :; }
common_failed() { fail 'save failed'; }
msg_alert() { rejected=1; }
errornum() { rejected=1; }
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
. "$scripts/libs/set_config.sh"
. "$scripts/menus/dns.sh"

cat >"$config" <<'EOF'
redir_mod=Ebpf
firewall_area=3
ebpf_local_plane=cgroup
ebpf_interfaces=''
ebpf_source_cidrs=''
dns_mod=route
dns_redir=LAN
ebpf_dns_profiles='172.17.0.0/16=real-ip,off'
ebpf_dns_ipv6='off'
EOF
. "$config"

# Invalid routing for auto detection without its library: DNS must not enter
# the routing menu, resolve selectors or validate the rest of the eBPF config.
grep -v '^ebpf_dns_profiles=' "$config" >"$CRASHDIR/expected"
printf "%s\n" "ebpf_dns_profiles='fd00::/8=fake-ip,fake-ip'" >>"$CRASHDIR/expected"
set_dns_mod <<'EOF'
d
fd00::/8=fake-ip,fake-ip
0
EOF
cmp "$config" "$CRASHDIR/expected" || fail 'source policy changed another setting'
[ "$ebpf_dns_profiles" = 'fd00::/8=fake-ip,fake-ip' ] || fail 'live source policy not updated'

grep -v '^ebpf_dns_ipv6=' "$config" >"$CRASHDIR/expected"
printf "%s\n" "ebpf_dns_ipv6='fake-ip'" >>"$CRASHDIR/expected"
set_dns_mod <<'EOF'
e
3
0
EOF
cmp "$config" "$CRASHDIR/expected" || fail 'AAAA policy changed another setting'
[ "$ebpf_dns_ipv6" = fake-ip ] || fail 'live AAAA policy not updated'

for invalid in 'fd00::/129=real-ip,off' 'fd00::/8=real-ip,on' 'fd00::/8==real-ip,off'; do
    rejected=0
    set_dns_mod <<EOF
d
$invalid
0
EOF
    [ "$rejected" = 1 ] || fail "source policy accepted: $invalid"
    cmp "$config" "$CRASHDIR/expected" || fail 'invalid source policy changed config'
    [ "$ebpf_dns_profiles" = 'fd00::/8=fake-ip,fake-ip' ] || fail 'invalid input changed live source policy'
done
rejected=0
set_dns_mod <<'EOF'
e
4
0
EOF
[ "$rejected" = 1 ] || fail 'invalid AAAA selection accepted'
cmp "$config" "$CRASHDIR/expected" || fail 'invalid AAAA selection changed config'
[ "$ebpf_dns_ipv6" = fake-ip ] || fail 'invalid selection changed live AAAA policy'

set_dns_mod <<'EOF'
d
EOF
cmp "$config" "$CRASHDIR/expected" || fail 'EOF cleared the source policy'

grep -v '^ebpf_dns_profiles=' "$config" >"$CRASHDIR/expected"
printf "%s\n" "ebpf_dns_profiles=''" >>"$CRASHDIR/expected"
set_dns_mod <<'EOF'
d

0
EOF
cmp "$config" "$CRASHDIR/expected" || fail 'Enter did not clear just the source policy'
[ -z "$ebpf_dns_profiles" ] || fail 'live source policy not cleared'

cp "$config" "$CRASHDIR/expected"
rejected=0
set_dns_mod <<'EOF'
7
0
EOF
[ "$rejected" = 1 ] || fail 'ineffective redirect control accepted in eBPF mode'
cmp "$config" "$CRASHDIR/expected" || fail 'redirect control changed eBPF config'
printf 'eBPF DNS menu tests passed\n'
