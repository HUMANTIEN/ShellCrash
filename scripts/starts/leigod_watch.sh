#!/bin/sh
# Reconcile authenticated Leigod endpoints with client-scoped Mihomo providers.
CRASHDIR=$(cd "$(dirname "$0")/.." && pwd)
. "$CRASHDIR/libs/get_config.sh"
. "$CRASHDIR/libs/ebpf_lan.sh"
. "$CRASHDIR/libs/leigod.sh"

lg_pidfile="$TMPDIR/leigod-watch.pid"
lg_owner="$TMPDIR/leigod-owned"
lg_conf=/tmp/acc/acc_core_conf.json

# Never infer ownership from the presence of a kernel rule or a table number.
# An old/invalid marker is deliberately not interpreted as ownership.
lg_read_owner() {
    local extra
    read -r lg_table lg_priority lg_chain extra <"$lg_owner" || return 1
    case "$lg_table:$lg_priority:$lg_chain:$extra" in
        10[0-9][0-9][0-9]:10[0-9][0-9][0-9]:SC_LG_*) ;;
        *) return 1 ;;
    esac
    [ "$lg_chain" = "SC_LG_$lg_table" ] && [ -z "$extra" ]
}

lg_rule() { ip -4 rule "$1" pref "$lg_priority" fwmark "$(leigod_mark "$2")/0xffffffff" lookup "$lg_table"; }

lg_disable_routes() {
    local slot rules
    for slot in $leigod_slots; do lg_rule del "$slot" 2>/dev/null || :; done
    rules=$(ip -4 rule show) || return 1
    ! printf '%s\n' "$rules" | awk -v p="$lg_priority:" -v t="$lg_table" '$1==p && $0 ~ ("lookup " t "$") {found=1} END{exit !found}'
}

lg_jump() {
    iptables -w -t mangle "$1" PREROUTING -i lo -m mark --mark "$(leigod_mark "$2")/0xffffffff" -m comment --comment sc-leigod -j "$lg_chain"
}

lg_delete_route() {
    ip -4 route del local default dev lo table "$lg_table" proto 186 2>/dev/null || :
}

lg_cleanup() {
    [ -f "$lg_owner" ] || { rm -f "$lg_pidfile"; return 0; }
    lg_read_owner || return 1
    lg_disable_routes || :
    leigod_empty_rules || :
    lg_delete_route
    for slot in $leigod_slots; do
        lg_jump -D "$slot" 2>/dev/null || :
    done
    iptables -w -t mangle -F "$lg_chain" 2>/dev/null || :
    iptables -w -t mangle -X "$lg_chain" 2>/dev/null || :
    # Keep ownership if deletion could not be confirmed (e.g. firewall busy).
    local rules routes chains
    rules=$(ip -4 rule show) && routes=$(ip -4 route show table all) && chains=$(iptables -w -t mangle -S) || return 1
    if printf '%s\n' "$rules" | awk -v p="$lg_priority:" -v t="$lg_table" '$1==p && $0 ~ ("lookup " t "$") { found=1 } END{exit !found}' ||
        printf '%s\n' "$routes" | awk -v t="$lg_table" '{for(i=1;i<NF;i++) if($i=="table" && $(i+1)==t) found=1} END{exit !found}' ||
        printf '%s\n' "$chains" | grep -qw "$lg_chain"; then return 1; fi
    rm -f "$lg_owner" "$lg_pidfile"
}

lg_stop() {
    if [ -s "$lg_pidfile" ]; then
        read -r oldpid <"$lg_pidfile"
        case "$oldpid" in
            ''|*[!0-9]*) ;;
            *) if tr '\000' '\n' <"/proc/$oldpid/cmdline" 2>/dev/null | awk -v script="$CRASHDIR/starts/leigod_watch.sh" 'NR==2 && $0==script {watch=1} NR==3 && $0=="run" {run=1} END{exit !(watch && run)}'; then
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

lg_validate_start() {
    [ "${leigod_mode:-OFF}" = ON ] && [ "$redir_mod" = Ebpf ] && [ "$firewall_area" = 1 ] && [ "$crashcore" = meta ] && [ "$disoverride" != 1 ] || return 1
    for cmd in jq iptables iptables-restore ipset netstat ip; do command -v "$cmd" >/dev/null 2>&1 || return 1; done
    ebpf_lan_resolve || return 1
    [ -n "$ebpf_interfaces" ] && [ -n "$ebpf_source_cidrs" ] || return 1
    local maps
    lg_clients=$(leigod_validate_clients "$leigod_clients") && maps=$(leigod_mappings) || return 1
    [ "$(leigod_manifest_content "$lg_clients" "$maps")" = "$(cat "$leigod_manifest" 2>/dev/null)" ]
}

lg_init() {
    [ ! -e "$lg_owner" ] || return 1
    local ids
    ids=$(leigod_policy_ids) || return 1
    read -r lg_table lg_priority <<EOF_IDS
$ids
EOF_IDS
    lg_chain="SC_LG_$lg_table"
    ! iptables -w -t mangle -S "$lg_chain" >/dev/null 2>&1 || return 1
    # Record ownership atomically before changing the kernel. No fixed table
    # or priority is reused, and cleanup removes only these exact rules.
    local marker="$lg_owner.new.$$"
    (umask 077; printf '%s %s %s\n' "$lg_table" "$lg_priority" "$lg_chain" >"$marker") || return 1
    if ! ln "$marker" "$lg_owner"; then rm -f "$marker"; return 1; fi
    rm -f "$marker"
    if ! iptables -w -t mangle -N "$lg_chain"; then
        rm -f "$lg_owner"
        return 1
    fi
    lg_ensure_jumps || { lg_cleanup; return 1; }
}

lg_ensure_jumps() {
    local slot
    for slot in $leigod_slots; do
        [ -n "$(leigod_slot_client "$lg_clients" "$slot")" ] || continue
        # Append only a loopback + exact dedicated-mark predicate. The observed
        # vendor TProxy rules match target client IP sets, not marked local
        # Mihomo sockets. No unmarked, DNS or internal traffic is exempted.
        lg_jump -C "$slot" 2>/dev/null || lg_jump -A "$slot" || return 1
    done
}

lg_apply_chain() {
    {
        printf '*mangle\n-F %s\n' "$lg_chain"
        printf '%s\n' "$1" | awk 'NF'
        printf 'COMMIT\n'
    } | iptables-restore -w -n || return 1
    lg_ensure_jumps
}

lg_route_ready() {
    ip -4 route get 1.1.1.1 mark "$(leigod_mark "$1")" 2>/dev/null | awk -v t="$lg_table" '
        NR==1 && $1=="local" {for(i=1;i<NF;i++) if($i=="dev" && $(i+1)=="lo") lo=1; else if($i=="table" && $(i+1)==t) table=1}
        END {exit !(lo && table)}'
}

lg_reconcile() {
    local sessions rules listeners active='' chain='' slot row category game endpoint tcp udp src expected actual
    # Revalidate clients while running as well: a route change must not silently
    # turn a configured LAN client into a different network's device.
    [ "$lg_clients" = "$(leigod_validate_clients "$leigod_clients")" ] || return 1
    sessions=$(leigod_sessions "$lg_conf") || sessions=''
    rules=$(iptables -w -t mangle -S GAMEACC 2>/dev/null) || rules=''
    listeners=$(netstat -lnptu 2>/dev/null) || listeners=''
    src=$(ip -4 route get 1.1.1.1 2>/dev/null | awk 'NR==1 {for(i=1;i<NF;i++) if($i=="src") {print $(i+1); exit}}')
    case "$src" in ''|*[!0-9.]*) sessions='' ;; esac
    # Require the observed vendor policy route and actual effective lookup.
    if ! ip -4 rule show | grep -Eq 'fwmark 0x99( |/0xffffffff )lookup 99$' ||
        ! ip -4 route show table 99 2>/dev/null | grep -q '^local default dev lo' ||
        ! ip -4 route get 1.1.1.1 mark 0x99 2>/dev/null | grep -Eq '^local .* dev lo .*table 99( |$)'; then sessions=''; fi
    for slot in $leigod_slots; do
        row=$(printf '%s\n' "$sessions" | awk -v s="$slot" '$1==s {print $2,$3}')
        [ -n "$row" ] || continue
        category=${row%% *}; game=${row#* }
        # Even an active category is insufficient: the selected client must
        # still belong to that vendor category's authenticated target set.
        leigod_session_bound "$lg_clients" "$slot" "$category" || continue
        endpoint=$(printf '%s\n' "$rules" | leigod_endpoints "$category")
        tcp=$(printf '%s\n' "$endpoint" | awk '$1=="tcp" {print $2,$3,$4}')
        udp=$(printf '%s\n' "$endpoint" | awk '$1=="udp" {print $2,$3,$4}')
        [ "$(printf '%s\n' "$tcp" | wc -w)" = 3 ] && [ "$(printf '%s\n' "$udp" | wc -w)" = 3 ] || continue
        set -- $tcp; printf '%s\n' "$listeners" | leigod_listener_ready tcp "$1" "$2" || continue
        set -- $udp; printf '%s\n' "$listeners" | leigod_listener_ready udp "$1" "$2" || continue
        active="$active
$slot $category $game"
        while read -r proto addr port mark; do
            [ -n "$proto" ] || continue
            chain="$chain
-A $lg_chain -i lo -m mark --mark $(leigod_mark "$slot")/0xffffffff -p $proto -j TPROXY --on-ip $addr --on-port $port --tproxy-mark $mark"
        done <<EOF_ENDPOINTS
$endpoint
EOF_ENDPOINTS
    done
    expected=$(printf '%s\n' "$chain" | awk 'NF{n++} END{print n+0}')
    actual=$(iptables -w -t mangle -S "$lg_chain" 2>/dev/null | awk '/^-A /{n++} END{print n+0}')
    if [ "$chain|$src|$active" != "${lg_last_chain:-}" ] || [ "$actual" != "$expected" ]; then
        # Remove policy before changing TProxy targets; old rule-provider
        # matches cannot enter a dead loopback route during reconciliation.
        lg_disable_routes || return 1
        leigod_empty_rules || return 1
        lg_delete_route
        lg_apply_chain "$chain" || return 1
        if [ -n "$chain" ]; then
            ip -4 route add local default dev lo src "$src" table "$lg_table" proto 186 || return 1
            for slot in $leigod_slots; do
                if printf '%s\n' "$active" | grep -q "^$slot "; then
                    lg_rule add "$slot" && lg_route_ready "$slot" || return 1
                fi
            done
        fi
        lg_last_chain="$chain|$src|$active"
    else
        lg_ensure_jumps || return 1
        for slot in $leigod_slots; do
            if printf '%s\n' "$active" | grep -q "^$slot "; then lg_route_ready "$slot" || return 1; fi
        done
    fi
    for slot in $leigod_slots; do
        row=$(printf '%s\n' "$active" | awk -v s="$slot" '$1==s {print $2,$3}')
        leigod_render_slot "$slot" "${row%% *}" "${row#* }" || return 1
    done
}

case "$1" in
    start)
        lg_stop || exit 1
        [ "${leigod_mode:-OFF}" = ON ] || exit 0
        leigod_empty_rules || exit 1
        lg_validate_start || exit 1
        lg_init || exit 1
        /bin/sh "$CRASHDIR/starts/leigod_watch.sh" run "${2:-}" >"$TMPDIR/leigod-watch.log" 2>&1 &
        echo $! >"$lg_pidfile"
        ;;
    stop) lg_stop ;;
    run)
        [ -e "/proc/$$/fd/1000" ] && eval 'exec 1000>&-'
        umask 077
        lg_read_owner || exit 1
        trap 'lg_cleanup' EXIT
        trap 'exit 0' INT TERM
        lg_validate_start || exit 1
        # Wait for the core's actual eBPF listener, including procd respawns.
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
                lg_disable_routes || :
                leigod_empty_rules || :
                lg_apply_chain '' || :
                lg_last_chain=''
            fi
            sleep 2
        done
        ;;
    *) exit 1 ;;
esac
