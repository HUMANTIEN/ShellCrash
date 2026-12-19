#!/bin/sh
# Copyright (C) Juewuy

# Configuration scope only; callers also apply the effective proxy scope.
dns_hijack_enabled() {
    case "${dns_redir:-ON}:$1" in
        ON:local|ON:shared|LAN:shared|LOCAL:local) return 0 ;;
        *) return 1 ;;
    esac
}

# The legacy VM redirect is independent of the ordinary proxy area.
dns_hijack_active() {
    case "${firewall_area:-}" in
        2|3) dns_hijack_enabled local && return 0 ;;
    esac
    dns_hijack_enabled shared || return 1
    case "${firewall_area:-}" in
        1|3) return 0 ;;
    esac
    [ "${redir_mod:-}" != Ebpf ] && [ "${vm_redir:-}" = ON ] && [ -n "${vm_ipv4:-}" ]
}
