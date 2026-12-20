#!/bin/sh
# Reconcile live Leigod TProxy endpoints with Mihomo's file rule providers.
CRASHDIR=$(cd "$(dirname "$0")/.." && pwd)
. "$CRASHDIR/libs/get_config.sh"
. "$CRASHDIR/libs/leigod.sh"

lg_pidfile="$TMPDIR/leigod-watch.pid"
lg_owner="$TMPDIR/leigod-owned"
lg_conf=/tmp/acc/acc_core_conf.json

lg_rule() { ip -4 rule "$1" pref "$leigod_priority" fwmark "$(leigod_mark "$2")" lookup "$leigod_table"; }

lg_disable_routes() {
    for slot in $leigod_slots; do lg_rule del "$slot" 2>/dev/null || :; done
}

lg_cleanup() {
    [ -f "$lg_owner" ] || return 0
    leigod_empty_rules
    lg_disable_routes
    ip -4 route del local default dev lo table "$leigod_table" 2>/dev/null || :
    iptables -w -t mangle -D PREROUTING -j "$leigod_chain" 2>/dev/null || :
    iptables -w -t mangle -F "$leigod_chain" 2>/dev/null || :
    iptables -w -t mangle -X "$leigod_chain" 2>/dev/null || :
    if command -v ip6tables >/dev/null 2>&1; then
        for prefix in fd53:696e:672d:626f::/64 fd53:696e:672d:6270::/64; do
            ip6tables -w -t mangle -D PREROUTING -d "$prefix" -m comment --comment sc-leigod-ebpf -j ACCEPT 2>/dev/null || :
        done
    fi
    rm -f "$lg_owner" "$lg_pidfile"
}

lg_stop() {
    if [ -s "$lg_pidfile" ]; then
        read -r oldpid <"$lg_pidfile"
        case "$oldpid" in
            ''|*[!0-9]*) ;;
            *) if grep -aq 'leigod_watch.sh' "/proc/$oldpid/cmdline" 2>/dev/null; then
                kill "$oldpid" 2>/dev/null || :
                for attempt in 1 2 3 4 5; do
                    [ ! -f "$lg_pidfile" ] && break
                    sleep 1
                done
                [ ! -f "$lg_pidfile" ] || return 1
            fi ;;
        esac
    fi
    lg_cleanup
}

lg_init() {
    [ ! -f "$lg_owner" ] || return 1
    # Never take over an existing policy-routing table or priority.
    [ -z "$(ip -4 route show table "$leigod_table" 2>/dev/null)" ] || return 1
    [ -z "$(ip -4 rule show | awk -v p="$leigod_priority:" '$1==p')" ] || return 1
    ! iptables -w -t mangle -S "$leigod_chain" >/dev/null 2>&1 || return 1
    iptables -w -t mangle -N "$leigod_chain" || return 1
    : >"$lg_owner"
    lg_apply_chain '' || return 1
}

lg_apply_chain() {
    # Atomic replacement: never expose a half-written chain with marked local
    # sockets routed to loopback. The eBPF redirect guard is independent of
    # GAMEACC, which Leigod re-creates when switching APP games.
    {
        printf '*mangle\n-F %s\n' "$leigod_chain"
        printf '%s\n' "$1" | awk 'NF'
        printf -- '-A %s -d 127.64.0.0/10 -j ACCEPT\n-A %s -d 127.128.0.0/9 -j ACCEPT\n' "$leigod_chain" "$leigod_chain"
        # DNS addressed to this router belongs to ShellCrash/dnsmasq.
        for proto in tcp udp; do
            printf -- '-A %s -p %s --dport 53 -m addrtype --dst-type LOCAL -j ACCEPT\n' "$leigod_chain" "$proto"
        done
        printf 'COMMIT\n'
    } | iptables-restore -n || return 1
    lg_ensure_guard
}

lg_ensure_guard() {
    # Vendor appends its PREROUTING jump. Keep our exact chain ahead of it.
    if [ "$(iptables -w -t mangle -S PREROUTING | awk '/^-A / {print; exit}')" != "-A PREROUTING -j $leigod_chain" ]; then
        iptables -w -t mangle -D PREROUTING -j "$leigod_chain" 2>/dev/null || :
        iptables -w -t mangle -I PREROUTING 1 -j "$leigod_chain" || return 1
    fi
    if command -v ip6tables >/dev/null 2>&1; then
        for prefix in fd53:696e:672d:626f::/64 fd53:696e:672d:6270::/64; do
            ip6tables -w -t mangle -C PREROUTING -d "$prefix" -m comment --comment sc-leigod-ebpf -j ACCEPT 2>/dev/null ||
                ip6tables -w -t mangle -I PREROUTING 1 -d "$prefix" -m comment --comment sc-leigod-ebpf -j ACCEPT || return 1
        done
    fi
}

lg_reconcile() {
    local sessions rules listeners active='' chain='' slot row category game endpoint tcp udp src
    sessions=$(leigod_sessions "$lg_conf") || sessions=''
    rules=$(iptables -w -t mangle -S GAMEACC 2>/dev/null) || rules=''
    listeners=$(netstat -lnptu 2>/dev/null)
    src=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="src") {print $(i+1); exit}}')
    case "$src" in ''|*[!0-9.]*) sessions='' ;; esac
    # Validate the vendor's own policy route as well as its live sockets.
    if ! ip -4 rule show | grep -Eq 'fwmark 0x99( |/0xffffffff )lookup 99$' ||
        ! ip -4 route show table 99 2>/dev/null | grep -q '^local default dev lo'; then sessions=''; fi
    for slot in $leigod_slots; do
        row=$(printf '%s\n' "$sessions" | awk -v s="$slot" '$1==s {print $2,$3}')
        [ -n "$row" ] || continue
        category=${row%% *}; game=${row#* }
        endpoint=$(printf '%s\n' "$rules" | leigod_endpoints "$category")
        tcp=$(printf '%s\n' "$endpoint" | awk '$1=="tcp" {print $2,$3,$4}')
        udp=$(printf '%s\n' "$endpoint" | awk '$1=="udp" {print $2,$3,$4}')
        # Require both protocols, unambiguous endpoints and live vendor owners.
        [ "$(printf '%s\n' "$tcp" | wc -w)" = 3 ] && [ "$(printf '%s\n' "$udp" | wc -w)" = 3 ] || continue
        set -- $tcp; printf '%s\n' "$listeners" | leigod_listener_ready tcp "$1" "$2" || continue
        set -- $udp; printf '%s\n' "$listeners" | leigod_listener_ready udp "$1" "$2" || continue
        active="$active
$slot $category $game"
        while read -r proto addr port mark; do
            [ -n "$proto" ] || continue
            chain="$chain
-A $leigod_chain -i lo -m mark --mark $(leigod_mark "$slot") -p $proto -j TPROXY --on-ip $addr --on-port $port --tproxy-mark $mark"
        done <<EOF
$endpoint
EOF
    done
    # When targets disappear, remove policy routing before removing TProxy.
    # During the rule-provider refresh window old marked connections fall back
    # to direct routing, not a dead loopback route.
    local expected actual
    expected=$((4 + $(printf '%s\n' "$chain" | awk 'NF{n++} END{print n+0}')))
    actual=$(iptables -w -t mangle -S "$leigod_chain" 2>/dev/null | awk '/^-A /{n++} END{print n+0}')
    if [ "$chain|$src" != "${lg_last_chain:-}" ] || [ "$actual" != "$expected" ]; then
        lg_disable_routes
        iptables -w -t mangle -S "$leigod_chain" >/dev/null 2>&1 || iptables -w -t mangle -N "$leigod_chain" || return 1
        lg_apply_chain "$chain" || return 1
        if [ -n "$chain" ]; then
            ip -4 route replace local default dev lo src "$src" table "$leigod_table" || return 1
            for slot in $leigod_slots; do
                printf '%s\n' "$active" | grep -q "^$slot " && { lg_rule add "$slot" || return 1; }
            done
        else
            ip -4 route del local default dev lo table "$leigod_table" 2>/dev/null || :
        fi
        lg_last_chain="$chain|$src"
    else
        lg_ensure_guard || return 1
    fi
    for slot in $leigod_slots; do
        row=$(printf '%s\n' "$active" | awk -v s="$slot" '$1==s {print $2,$3}')
        leigod_render_slot "$slot" "${row%% *}" "${row#* }" || return 1
    done
}

case "$1" in
    start)
        [ "${leigod_mode:-OFF}" = ON ] && [ "$redir_mod" = Ebpf ] && [ "$firewall_area" = 1 ] || exit 0
        lg_stop || exit 1
        leigod_empty_rules || exit 1
        lg_init || { lg_cleanup; exit 1; }
        /bin/sh "$0" run "${2:-}" >"$TMPDIR/leigod-watch.log" 2>&1 &
        echo $! >"$lg_pidfile"
        ;;
    stop) lg_stop ;;
    run)
        [ -e "/proc/$$/fd/1000" ] && eval 'exec 1000>&-'
        umask 077
        [ -f "$lg_owner" ] || exit 1
        trap 'lg_cleanup' EXIT
        trap 'exit 0' INT TERM
        # core_launch starts this before exec'ing Mihomo. Wait for the actual
        # listener, including on automatic procd respawns of the core.
        for attempt in $(seq 1 30); do
            if [ -s "$TMPDIR/ebpf.status" ] && read -r state corepid <"$TMPDIR/ebpf.status"; then
                [ "$state" != failed ] || exit 1
                [ "$state" != ready ] || break
            fi
            [ -z "${2:-}" ] || kill -0 "$2" 2>/dev/null || exit 1
            sleep 1
        done
        while read -r state corepid <"$TMPDIR/ebpf.status" && [ "$state" = ready ] && { [ -z "${2:-}" ] || [ "$2" = "$corepid" ]; } && kill -0 "$corepid" 2>/dev/null; do
            if ! lg_reconcile; then
                lg_disable_routes
                leigod_empty_rules
                lg_last_chain=''
            fi
            sleep 2
        done
        ;;
    *) exit 1 ;;
esac
