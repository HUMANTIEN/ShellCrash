#!/bin/sh
# The LAN controller is a separate opt-in endpoint, not a transparent rule.

# Select the real input filter, not merely a binary installed on the host.
# fw4 owns its nftables chain even when iptables-nft is also installed.
ebpf_controller_nft_input() {
    if nft list chain inet fw4 input >/dev/null 2>&1; then
        printf '%s\n' 'inet fw4 input'
    else
        ruleset=$(LC_ALL=C nft list ruleset) || return 1
        printf '%s\n' "$ruleset" | LC_ALL=C awk '
            $1 == "table" { family=$2; table=$3 }
            $1 == "chain" { chain=$2 }
            (family=="inet" || family=="ip") && /type filter hook input priority filter[ ;]/ {
                if (table!="shellcrash_ebpf_api" && table!~/^"/ && chain!~/^"/) print family, table, chain
            }
        '
    fi
}

# Delete only our tagged legacy/current accept rules. The independent guard
# table remains live across fw4 reloads even if fw4 removes its accept rule.
ebpf_controller_nft_cleanup_rules() {
    ruleset=$(LC_ALL=C nft -a list ruleset) || return 1
    printf '%s\n' "$ruleset" | LC_ALL=C awk '
        $1=="table" { family=$2; table=$3 }
        $1=="chain" { chain=$2 }
        /comment "shellcrash-ebpf-controller" # handle [0-9]+$/ && table!="shellcrash_ebpf_api" {
            print "delete rule",family,table,chain,"handle",$NF
        }
    '
}

ebpf_controller_iptables_cleanup() (
    rules=$(iptables -w -S INPUT 2>/dev/null) || exit 0
    # The previous implementation installed simple tagged ACCEPT rules.
    old_rules=$(printf '%s\n' "$rules" | awk '
        /--comment "?shellcrash-ebpf-controller"? -j ACCEPT$/ {
            src=dst=port=""
            for(i=1;i<NF;i++) {
                if($i=="-s") src=$(i+1); if($i=="-d") dst=$(i+1); if($i=="--dport") port=$(i+1)
            }
            if(src~/^[0-9.\/]+$/ && dst~/^[0-9.\/]+$/ && port~/^[0-9]+$/) print src,dst,port
        }')
    while IFS=' ' read -r src dst port; do
        [ -n "$src" ] || continue
        iptables -w -D INPUT -s "$src" -d "$dst" -p tcp --dport "$port" \
            -m comment --comment shellcrash-ebpf-controller -j ACCEPT || exit 1
    done <<EOF
$old_rules
EOF
    if iptables -w -S SC_EBPF_API >/dev/null 2>&1; then
        if iptables -w -C INPUT -j SC_EBPF_API >/dev/null 2>&1; then
            iptables -w -D INPUT -j SC_EBPF_API || exit 1
        fi
        iptables -w -F SC_EBPF_API && iptables -w -X SC_EBPF_API || exit 1
    fi
)

ebpf_controller_firewall_cleanup() (
    if command -v nft >/dev/null 2>&1 && nft list tables >/dev/null 2>&1; then
        rules=$(ebpf_controller_nft_cleanup_rules 2>/dev/null) || exit 1
        if nft list table inet shellcrash_ebpf_api >/dev/null 2>&1; then
            rules=$(printf '%s\ndelete table inet shellcrash_ebpf_api\n' "$rules")
        fi
        [ -z "$rules" ] || printf '%s\n' "$rules" | nft -f - || exit 1
    fi
    if command -v iptables >/dev/null 2>&1; then
        ebpf_controller_iptables_cleanup || exit 1
    fi
)

ebpf_controller_firewall_nft() {
    # The deny guard is separate so reloading a managed filter cannot expose
    # the listener. Allow rules precede zone jumps / terminal reject rules.
    {
        printf '%s\n' 'add table inet shellcrash_ebpf_api' \
            'add chain inet shellcrash_ebpf_api input { type filter hook input priority -1; policy accept; }'
        for source in $sources; do
            printf 'add rule inet shellcrash_ebpf_api input %sip saddr %s ip daddr %s tcp dport %s return\n' \
                "$nft_ifaces" "$source" "$ebpf_controller_host" "$db_port"
        done
        printf 'add rule inet shellcrash_ebpf_api input iifname != "lo" ip daddr %s tcp dport %s drop\n' \
            "$ebpf_controller_host" "$db_port"
        while IFS=' ' read -r family table chain; do
            [ -n "$family" ] || continue
            for source in $sources; do
                printf 'insert rule %s %s %s %sip saddr %s ip daddr %s tcp dport %s counter accept comment "shellcrash-ebpf-controller"\n' \
                    "$family" "$table" "$chain" "$nft_ifaces" "$source" "$ebpf_controller_host" "$db_port"
            done
        done <<EOF
$chains
EOF
    } | nft -f -
}

ebpf_controller_firewall_iptables() {
    # Assemble the chain before linking it into INPUT. Bind every rule to the
    # endpoint so the jump cannot affect any other local service.
    iptables -w -N SC_EBPF_API || return 1
    for source in $sources; do
        for iface in $interfaces; do
            iptables -w -A SC_EBPF_API -i "$iface" -s "$source" -d "$ebpf_controller_host" \
                -p tcp --dport "$db_port" -j ACCEPT || return 1
        done
    done
    iptables -w -A SC_EBPF_API ! -i lo -d "$ebpf_controller_host" -p tcp --dport "$db_port" -j DROP &&
        iptables -w -I INPUT 1 -j SC_EBPF_API
}

ebpf_controller_firewall_allow() (
    [ "$redir_mod" = Ebpf ] && [ -n "${ebpf_controller_host:-}" ] || exit 0
    . "$CRASHDIR/libs/controller.sh" && . "$CRASHDIR/libs/ebpf_config.sh" || exit 1
    ebpf_controller_lan_host "$ebpf_controller_host" || exit 1
    case "$db_port" in ''|*[!0-9]*) exit 1 ;; esac
    [ "${#db_port}" -le 5 ] && [ "$db_port" -ge 1 ] && [ "$db_port" -le 65535 ] || exit 1
    set -f
    sources=
    for source in ${ebpf_source_cidrs:-}; do
        case "$source" in *:*) continue ;; esac
        ebpf_validate_cidrs "$source" || exit 1
        case "$source" in */0) exit 1 ;; esac
        sources="$sources $source"
    done
    [ -n "$sources" ] || exit 1
    case "${firewall_area:-}" in
        1|3) interfaces=${ebpf_interfaces:-} ;;
        2) interfaces=$(ebpf_controller_lan_interface "$ebpf_controller_host") || exit 1 ;;
        *) exit 1 ;;
    esac
    [ -n "$interfaces" ] || exit 1
    nft_ifaces=
    for iface in $interfaces; do
        case "$iface" in lo|.|..|*[!A-Za-z0-9_.-]*) exit 1 ;; esac
        [ "${#iface}" -le 15 ] || exit 1
        nft_ifaces="$nft_ifaces, \"$iface\""
    done
    nft_ifaces="iifname { ${nft_ifaces#, } } "
    ebpf_controller_firewall_cleanup || exit 1
    if command -v nft >/dev/null 2>&1 && nft list tables >/dev/null 2>&1; then
        chains=$(ebpf_controller_nft_input) || exit 1
        case "$chains" in
            ''|'ip filter INPUT')
                if command -v iptables >/dev/null 2>&1 && iptables -w -S INPUT >/dev/null 2>&1; then
                    ebpf_controller_firewall_iptables && exit 0
                    ebpf_controller_iptables_cleanup
                    exit 1
                fi
                ;;
        esac
        ebpf_controller_firewall_nft
    elif command -v iptables >/dev/null 2>&1 && iptables -w -S INPUT >/dev/null 2>&1; then
        ebpf_controller_firewall_iptables && exit 0
        ebpf_controller_iptables_cleanup
        exit 1
    else
        exit 1
    fi
)
