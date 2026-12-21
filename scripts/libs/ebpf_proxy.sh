#!/bin/sh
# Restrict the wildcard mixed proxy listener to declared downstream networks.

ebpf_proxy_nft_input() {
    if nft list chain inet fw4 input >/dev/null 2>&1; then
        printf '%s\n' 'inet fw4 input'
    else
        ruleset=$(LC_ALL=C nft list ruleset) || return 1
        printf '%s\n' "$ruleset" | LC_ALL=C awk '
            $1 == "table" { family=$2; table=$3 }
            $1 == "chain" { chain=$2 }
            (family=="inet" || family=="ip" || family=="ip6") && /type filter hook input priority filter[ ;]/ {
                if (table!="shellcrash_ebpf_proxy" && table!~/^"/ && chain!~/^"/) print family, table, chain
            }
        '
    fi
}

ebpf_proxy_nft_cleanup_rules() {
    ruleset=$(LC_ALL=C nft -a list ruleset) || return 1
    printf '%s\n' "$ruleset" | LC_ALL=C awk '
        $1=="table" { family=$2; table=$3 }
        $1=="chain" { chain=$2 }
        /comment "shellcrash-ebpf-proxy" # handle [0-9]+$/ && table!="shellcrash_ebpf_proxy" {
            print "delete rule",family,table,chain,"handle",$NF
        }
    '
}

ebpf_proxy_iptables_cleanup_one() (
    command_name=$1
    chain=$2
    rules=$($command_name -w -S "$chain" 2>/dev/null) || exit 0
    [ -n "$rules" ] || exit 0
    $command_name -w -C INPUT -j "$chain" >/dev/null 2>&1 &&
        $command_name -w -D INPUT -j "$chain" || :
    $command_name -w -F "$chain" && $command_name -w -X "$chain"
)

ebpf_proxy_firewall_cleanup() (
    if command -v nft >/dev/null 2>&1 && nft list tables >/dev/null 2>&1; then
        rules=$(ebpf_proxy_nft_cleanup_rules 2>/dev/null) || exit 1
        if nft list table inet shellcrash_ebpf_proxy >/dev/null 2>&1; then
            rules=$(printf '%s\ndelete table inet shellcrash_ebpf_proxy\n' "$rules")
        fi
        [ -z "$rules" ] || printf '%s\n' "$rules" | nft -f - || exit 1
    fi
    if command -v iptables >/dev/null 2>&1; then
        ebpf_proxy_iptables_cleanup_one iptables SC_EBPF_PROXY || exit 1
    fi
    if command -v ip6tables >/dev/null 2>&1; then
        ebpf_proxy_iptables_cleanup_one ip6tables SC_EBPF_PROXY6 || exit 1
    fi
)

ebpf_proxy_nft_family() {
    case "$1" in *:*) printf ip6 ;; *) printf ip ;; esac
}

 ebpf_proxy_require_ipv6_filter() {
    [ ! -s /proc/net/if_inet6 ] || {
        command -v ip6tables >/dev/null 2>&1 && ip6tables -w -S INPUT >/dev/null 2>&1
    }
}

ebpf_proxy_firewall_nft() {
    {
        printf '%s\n' 'add table inet shellcrash_ebpf_proxy' \
            'add chain inet shellcrash_ebpf_proxy input { type filter hook input priority -1; policy accept; }'
        for source in $sources; do
            family=$(ebpf_proxy_nft_family "$source")
            for iface in $interfaces; do
                for proto in tcp udp; do
                    printf 'add rule inet shellcrash_ebpf_proxy input iifname "%s" %s saddr %s %s dport %s return\n' \
                        "$iface" "$family" "$source" "$proto" "$mix_port"
                done
            done
        done
        printf 'add rule inet shellcrash_ebpf_proxy input iifname != "lo" tcp dport %s drop\n' "$mix_port"
        printf 'add rule inet shellcrash_ebpf_proxy input iifname != "lo" udp dport %s drop\n' "$mix_port"
        while IFS=' ' read -r family table chain; do
            [ -n "$family" ] || continue
            for source in $sources; do
                nft_family=$(ebpf_proxy_nft_family "$source")
                case "$family" in
                    inet) ;;
                    ip|ip6) [ "$family" = "$nft_family" ] || continue ;;
                    *) continue ;;
                esac
                for iface in $interfaces; do
                    for proto in tcp udp; do
                        printf 'insert rule %s %s %s iifname "%s" %s saddr %s %s dport %s counter accept comment "shellcrash-ebpf-proxy"\n' \
                            "$family" "$table" "$chain" "$iface" "$nft_family" "$source" "$proto" "$mix_port"
                    done
                done
            done
        done <<EOF
$chains
EOF
    } | nft -f -
}

ebpf_proxy_firewall_iptables_one() {
    command_name=$1
    chain=$2
    $command_name -w -N "$chain" || return 1
    for source in $sources; do
        case "$source" in *:*) [ "$command_name" = ip6tables ] || continue ;; *) [ "$command_name" = iptables ] || continue ;; esac
        for iface in $interfaces; do
            for proto in tcp udp; do
                $command_name -w -A "$chain" -i "$iface" -s "$source" -p "$proto" --dport "$mix_port" -j ACCEPT || return 1
            done
        done
    done
    for proto in tcp udp; do
        $command_name -w -A "$chain" ! -i lo -p "$proto" --dport "$mix_port" -j DROP || return 1
    done
    $command_name -w -I INPUT 1 -j "$chain"
}

ebpf_proxy_firewall_allow() (
    [ "$redir_mod" = Ebpf ] && [ "${firewall_area:-}" != 2 ] || exit 0
    . "$CRASHDIR/libs/ebpf_config.sh" || exit 1
    case "$mix_port" in ''|*[!0-9]*) exit 1 ;; esac
    [ "${#mix_port}" -le 5 ] && [ "$mix_port" -ge 1 ] && [ "$mix_port" -le 65535 ] || exit 1
    ebpf_validate_config || exit 1
    set -f
    interfaces=${ebpf_interfaces:-}
    sources=
    for source in ${ebpf_source_cidrs:-}; do
        ebpf_validate_cidrs "$source" || exit 1
        case "$source" in */0) exit 1 ;; esac
        sources="$sources $source"
    done
    [ -n "$interfaces" ] && [ -n "$sources" ] || exit 1
    ebpf_proxy_firewall_cleanup || exit 1
    if command -v nft >/dev/null 2>&1 && nft list tables >/dev/null 2>&1; then
        chains=$(ebpf_proxy_nft_input) || exit 1
        case "$chains" in
            ''|'ip filter INPUT')
                if command -v iptables >/dev/null 2>&1 && iptables -w -S INPUT >/dev/null 2>&1; then
                    ebpf_proxy_require_ipv6_filter || exit 1
                    ebpf_proxy_firewall_iptables_one iptables SC_EBPF_PROXY || {
                        ebpf_proxy_firewall_cleanup
                        exit 1
                    }
                    if command -v ip6tables >/dev/null 2>&1 && ip6tables -w -S INPUT >/dev/null 2>&1; then
                        ebpf_proxy_firewall_iptables_one ip6tables SC_EBPF_PROXY6 || {
                            ebpf_proxy_firewall_cleanup
                            exit 1
                        }
                    fi
                    exit 0
                fi
                ;;
        esac
        ebpf_proxy_firewall_nft
    elif command -v iptables >/dev/null 2>&1 && iptables -w -S INPUT >/dev/null 2>&1; then
        ebpf_proxy_require_ipv6_filter || exit 1
        ebpf_proxy_firewall_iptables_one iptables SC_EBPF_PROXY || {
            ebpf_proxy_firewall_cleanup
            exit 1
        }
        if command -v ip6tables >/dev/null 2>&1 && ip6tables -w -S INPUT >/dev/null 2>&1; then
            ebpf_proxy_firewall_iptables_one ip6tables SC_EBPF_PROXY6 || {
                ebpf_proxy_firewall_cleanup
                exit 1
            }
        fi
    else
        exit 1
    fi
)
