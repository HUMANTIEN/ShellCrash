# Keep the management endpoint separate from proxy and DNS listeners.
ebpf_controller_lan_interface() {
    case "$1" in
        10.*|172.*|192.168.*) ;;
        *) return 1 ;;
    esac
    case "$1" in *[!0-9.]*) return 1 ;; esac
    # Accept only an assigned RFC1918 address, never a wildcard/public target.
    ip -o -4 addr show scope global 2>/dev/null | LC_ALL=C awk -v want="$1" '
        $3 == "inet" {
            split($4, addr, "/")
            if (addr[1] != want) next
            split(addr[1], octet, ".")
            if (octet[1] == 10 || (octet[1] == 172 && octet[2] >= 16 && octet[2] <= 31) ||
                (octet[1] == 192 && octet[2] == 168)) {
                sub(/@.*/, "", $2)
                if (iface != "" && iface != $2) ambiguous=1
                iface=$2
            }
        }
        END { if (iface == "" || ambiguous) exit 1; print iface }
    '
}

ebpf_controller_lan_host() {
    ebpf_controller_lan_interface "$1" >/dev/null
}

ebpf_controller_secret_valid() {
    # HTTP header values cannot carry control characters, and trailing spaces
    # are stripped by the HTTP parser before Mihomo compares the bearer token.
    case "$1" in ''|*[[:cntrl:]]*|*' ') return 1 ;; esac
}

# The configured address must still be assigned locally. If the interface went
# away, fail closed to loopback instead of contacting some other LAN host.
controller_configured_lan_host() {
    [ "$redir_mod" = Ebpf ] && [ -n "${ebpf_controller_host:-}" ] &&
        ebpf_controller_secret_valid "${secret:-}" &&
        ebpf_controller_lan_host "$ebpf_controller_host"
}

controller_is_lan() {
    local endpoint endpoint_secret
    if [ -f "$TMPDIR/ebpf-started" ] && [ -s "$TMPDIR/ebpf-controller" ]; then
        [ -s "$TMPDIR/ebpf-controller.secret" ] || return 1
        IFS= read -r endpoint <"$TMPDIR/ebpf-controller"
        IFS= read -r endpoint_secret <"$TMPDIR/ebpf-controller.secret"
        case "$endpoint" in *:*) endpoint=${endpoint%:*} ;; *) return 1 ;; esac
        ebpf_controller_secret_valid "$endpoint_secret" && ebpf_controller_lan_host "$endpoint"
        return $?
    fi
    controller_configured_lan_host
}

controller_url() {
    local endpoint
    if controller_is_lan; then
        if [ -s "$TMPDIR/ebpf-controller" ]; then
            IFS= read -r endpoint <"$TMPDIR/ebpf-controller"
        else
            endpoint="$ebpf_controller_host:$db_port"
        fi
    else
        endpoint="127.0.0.1:$db_port"
    fi
    printf 'http://%s%s\n' "$endpoint" "${1:-}"
}

controller_auth_header() {
    local auth_secret=${secret:-}
    if [ -s "$TMPDIR/ebpf-controller.secret" ] && controller_is_lan; then
        IFS= read -r auth_secret <"$TMPDIR/ebpf-controller.secret" || return 1
    fi
    printf 'Authorization: Bearer %s\n' "$auth_secret"
}
