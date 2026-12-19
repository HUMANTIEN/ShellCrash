#!/bin/sh
# Allow only selected LAN sources to reach the explicitly configured eBPF
# dashboard/API. Proxy and DNS listeners stay loopback-only.

ebpf_controller_firewall_log() {
    command -v logger >/dev/null 2>&1 && logger "$1" 31 || printf '%s\n' "$1" >&2
}

ebpf_controller_firewall_nft() {
    command -v nft >/dev/null 2>&1 || return 1
    nft list chain inet fw4 input >/dev/null 2>&1 || return 1
    ebpf_controller_firewall_nft_added=0
    for source in ${ebpf_source_cidrs:-}; do
        case "$source" in
            *:*) continue ;; # this endpoint is IPv4; do not widen it to IPv6
        esac
        nft list chain inet fw4 input 2>/dev/null | grep -Fq 'comment "shellcrash-ebpf-controller"' &&
            nft list chain inet fw4 input 2>/dev/null | grep -Fq "ip saddr $source ip daddr $ebpf_controller_host tcp dport $db_port" && continue
        if nft add rule inet fw4 input ip saddr "$source" ip daddr "$ebpf_controller_host" \
            tcp dport "$db_port" counter accept comment 'shellcrash-ebpf-controller' >/dev/null 2>&1; then
            ebpf_controller_firewall_nft_added=1
        else
            return 1
        fi
    done
    [ "$ebpf_controller_firewall_nft_added" = 1 ]
}

ebpf_controller_firewall_iptables() {
    command -v iptables >/dev/null 2>&1 || return 1
    ebpf_controller_firewall_iptables_added=0
    for source in ${ebpf_source_cidrs:-}; do
        case "$source" in
            *:*) continue ;;
        esac
        rule="-s $source -d $ebpf_controller_host -p tcp --dport $db_port -m comment --comment shellcrash-ebpf-controller -j ACCEPT"
        # shellcheck disable=SC2086
        iptables -C INPUT $rule >/dev/null 2>&1 && continue
        # shellcheck disable=SC2086
        iptables -I INPUT 1 $rule >/dev/null 2>&1 || return 1
        ebpf_controller_firewall_iptables_added=1
    done
    [ "$ebpf_controller_firewall_iptables_added" = 1 ]
}

ebpf_controller_firewall_allow() {
    [ "$redir_mod" = Ebpf ] || return 0
    [ -n "${ebpf_controller_host:-}" ] || return 0
    [ -n "${ebpf_source_cidrs:-}" ] || {
        ebpf_controller_firewall_log 'eBPF: 未找到可用于面板访问的 LAN 源网段，未修改系统防火墙。'
        return 1
    }
    ebpf_controller_firewall_nft && return 0
    ebpf_controller_firewall_iptables && return 0
    if command -v nft >/dev/null 2>&1 || command -v iptables >/dev/null 2>&1; then
        ebpf_controller_firewall_log 'eBPF: 无法为局域网面板添加防火墙放行规则，请检查 fw4/iptables 权限。'
        return 1
    fi
    # No packet filter is installed on this host; the bound private address is
    # reachable directly and no rule needs to be added.
    return 0
}

ebpf_controller_firewall_cleanup() {
    [ -n "${ebpf_controller_host:-}" ] || return 0
    if command -v nft >/dev/null 2>&1 && nft list chain inet fw4 input >/dev/null 2>&1; then
        for handle in $(nft -a list chain inet fw4 input 2>/dev/null | awk '/shellcrash-ebpf-controller/ {print $NF}'); do
            case "$handle" in ''|*[!0-9]*) continue ;; esac
            nft delete rule inet fw4 input handle "$handle" >/dev/null 2>&1 || :
        done
    fi
    if command -v iptables >/dev/null 2>&1; then
        for source in ${ebpf_source_cidrs:-}; do
            case "$source" in *:*) continue ;; esac
            rule="-s $source -d $ebpf_controller_host -p tcp --dport $db_port -m comment --comment shellcrash-ebpf-controller -j ACCEPT"
            while :; do
                # shellcheck disable=SC2086
                iptables -C INPUT $rule >/dev/null 2>&1 || break
                # shellcheck disable=SC2086
                iptables -D INPUT $rule >/dev/null 2>&1 || break
            done
        done
    fi
}
