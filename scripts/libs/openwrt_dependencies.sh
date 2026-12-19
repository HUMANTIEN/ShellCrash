#!/bin/sh
# Runtime dependencies for OpenWrt's original proxy modes. eBPF keeps its own checks.
openwrt_tun_ready() {
    [ -c "$1/dev/net/tun" ] || {
        modprobe tun >/dev/null 2>&1 && [ -c "$1/dev/net/tun" ]
    }
}

openwrt_nft_feature_ready() (
    # Check actual kernel support without installing any rules.
    probe=sc_dependency_$$
    case "$1" in
        nat) hook='type nat hook prerouting priority dstnat'; target='tcp dport 1 redirect to :1' ;;
        tproxy) hook='type filter hook prerouting priority mangle'; target='tcp dport 1 tproxy to :1' ;;
        *) exit 1 ;;
    esac
    nft -c -f - >/dev/null 2>&1 <<EOF
create table inet $probe
add chain inet $probe test { $hook; }
add rule inet $probe test $target
EOF
)

# Prefer nftables on a fresh installation, but respect an explicit choice.
shellcrash_default_firewall() {
    if nft list tables >/dev/null 2>&1; then printf '%s\n' nftables; else printf '%s\n' iptables; fi
}

openwrt_check_dependencies() (
    root=${1:-}
    [ -f "$root/etc/openwrt_release" ] && [ "${redir_mod:-}" != Ebpf ] || exit 0
    . "$CRASHDIR/libs/dns_hijack.sh" || exit 1
    . "$CRASHDIR/libs/openwrt_packages.sh" || exit 1
    firewall=${firewall_mod:-$(shellcrash_default_firewall)}
    mode=${redir_mod:-Redir}
    area=${firewall_area:-1}
    firewall_area=$area
    case "$firewall" in
        nftables|iptables) ;;
        *) logger "不支持的 ShellCrash 防火墙后端：$firewall" 31; exit 1 ;;
    esac

    missing() {
        if [ "$area" != 5 ]; then
            if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then printf '%s\n' curl; fi
            [ -s "$root/etc/ssl/certs/ca-certificates.crt" ] || printf '%s\n' ca-bundle
        fi
        vm=0 nat=0 tproxy=0
        if [ "${vm_redir:-}" = ON ] && [ -n "${vm_ipv4:-}" ]; then vm=1; fi
        case "$area" in
            1|2|3)
                case "$mode" in
                    Redir|Mix) nat=1 ;;
                    Tproxy) tproxy=1 ;;
                esac
                ;;
        esac
        if [ "$vm" = 1 ] || dns_hijack_active; then nat=1; fi
        if [ "$area" = 4 ] && [ "$vm" = 0 ] && [ "${fw_wan:-}" = OFF ]; then return 0; fi
        if ! ip route show scope link >/dev/null 2>&1 ||
            { [ "$area" != 4 ] && [ "$mode" != Redir ] && ! ip rule show >/dev/null 2>&1; }; then
            printf '%s\n' ip-full
        fi
        case "$area:$mode" in
            [123]:Tun|[123]:Mix)
                openwrt_tun_ready "$root" || printf '%s\n' kmod-tun ;;
        esac
        case "$firewall" in
            nftables)
                if ! command -v nft >/dev/null 2>&1; then
                    printf '%s\n' nftables-nojson
                    [ "$nat" = 0 ] || printf '%s\n' kmod-nft-nat
                    [ "$tproxy" = 0 ] || printf '%s\n' kmod-nft-tproxy
                else
                    if ! nft list tables >/dev/null 2>&1; then
                        printf '%s\n' kmod-nft-core
                    fi
                    if [ "$nat" = 1 ] && ! openwrt_nft_feature_ready nat; then printf '%s\n' kmod-nft-nat; fi
                    if [ "$tproxy" = 1 ] && ! openwrt_nft_feature_ready tproxy; then printf '%s\n' kmod-nft-tproxy; fi
                fi
                ;;
            iptables)
                iptables_backend=nft
                case "$(iptables -V 2>/dev/null)" in *legacy*) iptables_backend=legacy ;; esac
                if ! iptables -S INPUT >/dev/null 2>&1; then
                    case "$iptables_backend" in
                        legacy) printf '%s\n' iptables-zz-legacy ;;
                        nft) printf '%s\n' iptables-nft ;;
                    esac
                fi
                if [ "$nat" = 1 ] && ! iptables -t nat -S >/dev/null 2>&1; then
                    case "$iptables_backend" in
                        legacy) printf '%s\n' kmod-ipt-nat ;;
                        nft) printf '%s\n' kmod-nft-nat ;;
                    esac
                fi
                case "$area" in
                    2|3) if ! iptables -m owner -h 2>/dev/null | grep -q -- '--gid-owner'; then printf '%s\n' iptables-mod-extra; fi ;;
                esac
                if [ "$tproxy" = 1 ] && ! iptables -p tcp -j TPROXY -h 2>/dev/null | grep -q -- '--on-port'; then
                    printf '%s\n' iptables-mod-tproxy
                fi
                if [ "${ipv6_redir:-}" = ON ] || { [ -d "$root/proc/sys/net/ipv6" ] && dns_hijack_enabled shared && { [ "$area" = 1 ] || [ "$area" = 3 ]; }; }; then
                    if ! ip6tables -S INPUT >/dev/null 2>&1; then
                        case "$iptables_backend" in
                            legacy) printf '%s\n' ip6tables-zz-legacy ;;
                            nft) printf '%s\n' ip6tables-nft ;;
                        esac
                    fi
                    if [ "$nat" = 1 ] && [ "$iptables_backend" = legacy ] && ! ip6tables -t nat -S >/dev/null 2>&1; then
                        printf '%s\n' kmod-ipt-nat6
                    fi
                fi
                if [ "${dns_mod:-}" != fake-ip ] && [ "${cn_ip_route:-}" = ON ]; then
                    if ! command -v ipset >/dev/null 2>&1; then printf '%s\n' ipset; fi
                    if ! ipset list -n >/dev/null 2>&1 || ! iptables -m set -h 2>/dev/null | grep -q -- '--match-set'; then printf '%s\n' kmod-ipt-ipset; fi
                fi
                ;;
        esac
        return 0
    }

    required=$(missing) || exit 1
    [ -n "$required" ] || exit 0
    # Package names are fixed literals above. Do not pass user input as arguments.
    set -f
    openwrt_install_packages "$root" "$mode/$firewall" $required || exit 1
    required=$(missing) || exit 1
    if [ -n "$required" ]; then
        logger "OpenWrt 依赖安装后仍不可用：$(printf '%s' "$required" | tr '\n' ' ')。请检查正在运行的内核版本及防火墙权限。" 31
        exit 1
    fi
)
