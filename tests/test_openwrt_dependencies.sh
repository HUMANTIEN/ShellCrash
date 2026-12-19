#!/bin/sh
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
CRASHDIR=$work/install
mkdir -p "$CRASHDIR/libs"
cp "$repo/scripts/libs/openwrt_packages.sh" "$repo/scripts/libs/dns_hijack.sh" "$CRASHDIR/libs/"
. "$repo/scripts/libs/openwrt_dependencies.sh"

export fw awk_cmd grep_cmd tr_cmd
fw=$work/fw
awk_cmd=$(command -v awk)
grep_cmd=$(command -v grep)
tr_cmd=$(command -v tr)
cat >"$work/command" <<'EOF'
#!/bin/sh
name=${0##*/}
case "$name" in
    grep) exec "$grep_cmd" "$@" ;;
    tr) exec "$tr_cmd" "$@" ;;
    wget|curl) exit 0 ;;
    ip) [ -f "$fw/ip" ] ;;
    nft)
        case "$*" in
            'list tables') [ -f "$fw/nft" ] ;;
            '-c -f -')
                "$awk_cmd" -v root="$fw" '/redirect|tproxy to/ { f=root ( /redirect/ ? "/nat" : "/tproxy" ); ok=(getline <f)>0 } END {exit !ok}' ;;
            *) exit 1 ;;
        esac ;;
    iptables|ip6tables)
        case "$*" in
            -V) printf 'iptables v1.8.10 (legacy)\n' ;;
            '-S INPUT') [ -f "$fw/$name" ] ;;
            '-t nat -S') [ -f "$fw/nat-$name" ] ;;
            '-m owner -h') [ ! -f "$fw/owner" ] || echo --gid-owner ;;
            '-p tcp -j TPROXY -h') [ ! -f "$fw/tproxy" ] || echo --on-port ;;
            '-m set -h') [ ! -f "$fw/set" ] || echo --match-set ;;
            *) exit 1 ;;
        esac ;;
    ipset) [ -f "$fw/set" ] ;;
    modprobe) exit 1 ;;
    apk|opkg)
        printf '%s %s\n' "$name" "$*" >>"$fw/operations"
        case "$1" in
            --version) echo 'fixture' ;;
            update) [ ! -f "$fw/reject-update" ] ;;
            --simulate|--noaction)
                if [ -f "$fw/abi-conflict" ]; then echo '(1/2) Upgrading kernel (old -> new)'; fi
                if [ -f "$fw/reject-plan" ]; then exit 1; fi ;;
            add|install)
                [ ! -f "$fw/reject-install" ] || exit 1
                [ ! -f "$fw/unusable" ] || exit 0
                shift
                for pkg do
                    case "$pkg" in
                        nftables-nojson|kmod-nft-core) echo ok >"$fw/nft" ;;
                        kmod-nft-nat) echo ok >"$fw/nat" ;;
                        kmod-nft-tproxy|iptables-mod-tproxy) echo ok >"$fw/tproxy" ;;
                        iptables-zz-legacy|iptables-nft) echo ok >"$fw/iptables" ;;
                        ip6tables-zz-legacy|ip6tables-nft) echo ok >"$fw/ip6tables" ;;
                        kmod-ipt-nat) echo ok >"$fw/nat-iptables" ;;
                        kmod-ipt-nat6) echo ok >"$fw/nat-ip6tables" ;;
                        iptables-mod-extra) echo ok >"$fw/owner" ;;
                        ip-full) echo ok >"$fw/ip" ;;
                        ipset|kmod-ipt-ipset) echo ok >"$fw/set" ;;
                        ca-bundle) echo ca >"$fw/etc/ssl/certs/ca-certificates.crt" ;;
                        kmod-tun) ;; # simulated install cannot create a char device
                        *) exit 1 ;;
                    esac
                done ;;
            *) exit 1 ;;
        esac ;;
    *) exit 1 ;;
esac
EOF
chmod +x "$work/command"
logger() { printf '%s\n' "$1" >>"$fw/log"; }
fixture() {
    rm -rf "$fw"
    mkdir -p "$fw/bin" "$fw/etc/ssl/certs" "$fw/lib/apk/db" "$fw/usr/lib/opkg" "$fw/proc/sys/net"
    : >"$fw/etc/openwrt_release"
    echo ca >"$fw/etc/ssl/certs/ca-certificates.crt"
    : >"$fw/operations"
    for name in apk opkg nft iptables ip6tables ip ipset wget curl modprobe grep tr; do cp "$work/command" "$fw/bin/$name"; done
    firewall_mod= firewall_area=1 redir_mod=Redir dns_redir=OFF fw_wan=OFF ipv6_redir=OFF vm_redir=OFF vm_ipv4= cn_ip_route=OFF
}
prepare() { PATH="$fw/bin" openwrt_check_dependencies "$fw"; }
expect_failure() { if prepare; then echo 'unexpected dependency success' >&2; exit 1; fi; }
expect() {
    [ "$(cat "$fw/operations")" = "$(printf '%s\n' "$@")" ] || { cat "$fw/operations" >&2; exit 1; }
}

# fw4/OpenWrt APK: keep existing nftables, add only TProxy and policy routing.
fixture
: >"$fw/lib/apk/db/installed"
: >"$fw/usr/lib/opkg/status"
: >"$fw/nft"
redir_mod=Tproxy
prepare
expect 'apk --version' 'apk update' 'apk --simulate add ip-full kmod-nft-tproxy' 'apk add ip-full kmod-nft-tproxy'
prepare
expect 'apk --version' 'apk update' 'apk --simulate add ip-full kmod-nft-tproxy' 'apk add ip-full kmod-nft-tproxy'

# Preserve explicit iptables on an fw4 host; opkg and the legacy IPv6 variant.
fixture
: >"$fw/usr/lib/opkg/status"
for cap in nft iptables ip; do : >"$fw/$cap"; done
firewall_mod=iptables firewall_area=3 ipv6_redir=ON cn_ip_route=ON
prepare
expect 'opkg --version' 'opkg update' 'opkg --noaction install kmod-ipt-nat iptables-mod-extra ip6tables-zz-legacy kmod-ipt-nat6 kmod-ipt-ipset' 'opkg install kmod-ipt-nat iptables-mod-extra ip6tables-zz-legacy kmod-ipt-nat6 kmod-ipt-ipset'

# No TUN package is requested for Redir or pure proxy; unavailable TUN fails startup.
fixture
: >"$fw/lib/apk/db/installed"
: >"$fw/nft"
echo ok >"$fw/nat"
: >"$fw/ip"
prepare
expect ''
redir_mod=Mix
expect_failure
expect 'apk --version' 'apk update' 'apk --simulate add kmod-tun' 'apk add kmod-tun'
fixture
firewall_area=4
prepare
expect ''

# Unsupported firmware and eBPF take other paths, and no real tools run here.
fixture
redir_mod=Ebpf
prepare
rm "$fw/etc/openwrt_release"
redir_mod=Tproxy
prepare
expect ''

# Never execute an incompatible kernel transaction, nor start after failure.
for failure in reject-update reject-plan abi-conflict reject-install unusable; do
    fixture
    : >"$fw/lib/apk/db/installed"
    : >"$fw/nft"
    : >"$fw/$failure"
    redir_mod=Tproxy
    expect_failure
    case "$failure" in
        reject-update) expect 'apk --version' 'apk update' ;;
        reject-plan|abi-conflict) expect 'apk --version' 'apk update' 'apk --simulate add ip-full kmod-nft-tproxy' ;;
        *) expect 'apk --version' 'apk update' 'apk --simulate add ip-full kmod-nft-tproxy' 'apk add ip-full kmod-nft-tproxy' ;;
    esac
done
printf 'OpenWrt legacy proxy dependency tests passed\n'
