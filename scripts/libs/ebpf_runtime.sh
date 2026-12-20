#!/bin/sh
# eBPF mode owns TC/cgroup interception, not the legacy ShellCrash firewall.

ebpf_preflight() {
    if [ "$(id -u)" != 0 ] || [ "$(uname -s)" != Linux ]; then
        logger 'eBPF 模式需要 Linux/Android root 权限' 31
        return 1
    fi
    if [ -n "${ebpf_tailscale_clients:-}" ]; then
        if ! ip link show dev tailscale0 >/dev/null 2>&1 ||
            [ "$(cat /sys/class/net/tailscale0/type 2>/dev/null)" != 65534 ]; then
            logger 'eBPF: 找不到三层 tailscale0。请先启动内核 TUN 模式的 Tailscale，再启动 ShellCrash。' 31
            return 1
        fi
    fi
    if [ "$firewall_area" = 1 ] || [ "$firewall_area" = 3 ]; then
        for ebpf_dev in $ebpf_interfaces; do
            if ! ip link show dev "$ebpf_dev" >/dev/null 2>&1; then
                logger "eBPF 下游接口不存在：$ebpf_dev（请先启动局域网/容器网络）" 31
                return 1
            fi
        done
    fi
    if [ "$firewall_area" = 2 ] || [ "$firewall_area" = 3 ]; then
        if [ "${ebpf_local_plane:-tc}" = cgroup ]; then
            if ! grep -q ' - cgroup2 ' /proc/self/mountinfo || { [ -n "$ebpf_cgroup_path" ] && [ ! -f "$ebpf_cgroup_path/cgroup.controllers" ]; }; then
                logger 'eBPF cgroup 模式需要可用的 cgroup v2 路径' 31
                return 1
            fi
        elif ! ip route get 1.1.1.1 >/dev/null 2>&1 && ! ip -6 route get 2606:4700:4700::1111 >/dev/null 2>&1; then
            logger 'eBPF 本机 TC 模式需要可用的默认出口接口' 31
            return 1
        fi
    fi
    return 0
}

# Keep a bounded startup log; drain later output until the core exits.
ebpf_capture_startup() {
    awk -v pid="$1" -v tailnet="${ebpf_tailscale_clients:-}" -v logfile="$TMPDIR/ebpf-start.log" -v status="$TMPDIR/ebpf.status" '
        function result(state) {
            print state, pid > status
            close(status)
            done=1
        }
        !done {
            if (NR <= 100) { print > logfile; fflush(logfile) }
            if (index($0, "Listener shellcrash-ebpf listen err:") ||
                (tailnet != "" && index($0, "Listener shellcrash-tailscale listen err:"))) {
                if (NR > 100) { print > logfile; fflush(logfile) }
                result("failed")
            } else {
                if (index($0, "EBPF[shellcrash-ebpf] proxy listening at:")) primary_ready=1
                if (index($0, "EBPF[shellcrash-tailscale] proxy listening at:")) tail_ready=1
                if (primary_ready && (tailnet == "" || tail_ready)) {
                    if (NR > 100) { print > logfile; fflush(logfile) }
                    result("ready")
                }
            }
        }
        END { if (!done) result("failed") }
    '
}

# The panel is not proof of a working listener: mihomo can start its HTTP API
# even if an individual listener fails. Require the real listener startup log.
ebpf_wait_ready() {
    ebpf_wait=0
    while [ "$ebpf_wait" -lt 30 ]; do
        if [ -s "$TMPDIR/ebpf.status" ] && read -r ebpf_state ebpf_pid < "$TMPDIR/ebpf.status"; then
            case "$ebpf_state" in
                failed) return 1 ;;
                ready)
                    case "$ebpf_pid" in ''|*[!0-9]*) return 1 ;; esac
                    kill -0 "$ebpf_pid" 2>/dev/null && return 0
                    return 1
                    ;;
            esac
        fi
        sleep 1
        ebpf_wait=$((ebpf_wait + 1))
    done
    return 1
}
