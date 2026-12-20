#!/bin/sh
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
core_pid=
trap '[ -z "$core_pid" ] || kill "$core_pid" 2>/dev/null || :; rm -rf "$work"' EXIT
mkdir -p "$work/crash/starts" "$work/crash/libs" "$work/crash/configs" "$work/run"
CRASHDIR=$work/crash
TMPDIR=$work/run
export CRASHDIR TMPDIR
cp "$repo/scripts/starts/core_launch.sh" "$repo/scripts/starts/fw_start.sh" "$repo/scripts/starts/fw_stop.sh" "$CRASHDIR/starts/"
printf 'TMPDIR="%s"\n' "$TMPDIR" > "$CRASHDIR/configs/directories.env"
printf 'redir_mod=Ebpf\n' > "$CRASHDIR/configs/ShellCrash.cfg"
cat >"$CRASHDIR/libs/get_config.sh" <<'EOF'
. "$CRASHDIR/configs/ShellCrash.cfg"
. "$CRASHDIR/configs/directories.env"
EOF
# Any call into the legacy firewall implementation would be a test failure.
cat >"$CRASHDIR/starts/fw_getlanip.sh" <<'EOF'
exit 90
EOF
: >"$CRASHDIR/libs/check_cmd.sh"
cp "$repo/scripts/libs/ebpf_runtime.sh" "$repo/scripts/libs/dns_hijack.sh" "$CRASHDIR/libs/"
redir_mod=Ebpf
. "$CRASHDIR/starts/fw_start.sh"
[ -f "$TMPDIR/ebpf-started" ]
sh "$CRASHDIR/starts/fw_stop.sh"
[ -f "$TMPDIR/ebpf-started" ]
# Switching back must reach the old path, not continue skipping it.
redir_mod=Redir
if ( . "$CRASHDIR/starts/fw_start.sh" ); then
    echo 'legacy firewall was bypassed' >&2; exit 1
else
    [ "$?" -eq 90 ]
fi
[ ! -f "$TMPDIR/ebpf-started" ]

. "$repo/scripts/libs/ebpf_runtime.sh"
# Status must refer to a live core, not a leftover file from a prior run.
printf '%s\n' 'External controller listening' | ebpf_capture_startup "$$"
if ebpf_wait_ready; then echo 'controller-only startup accepted' >&2; exit 1; fi
printf '%s\n' 'Listener shellcrash-ebpf listen err: permission denied' | ebpf_capture_startup "$$"
if ebpf_wait_ready; then echo 'failed attach accepted' >&2; exit 1; fi
printf '%s\n' 'EBPF[shellcrash-ebpf] proxy listening at: 127.0.0.1:7890' | ebpf_capture_startup "$$"
ebpf_wait_ready
(
    ebpf_tailscale_clients=100.86.33.2/32
    lan_ready='EBPF[shellcrash-ebpf] proxy listening at: eBPF'
    tail_ready='EBPF[shellcrash-tailscale] proxy listening at: eBPF'
    printf '%s\n' "$lan_ready" | ebpf_capture_startup "$$"
    if ebpf_wait_ready; then echo 'missing Tailnet listener accepted' >&2; exit 1; fi
    printf '%s\n' "$lan_ready" 'Listener shellcrash-tailscale listen err: no attachment' | ebpf_capture_startup "$$"
    if ebpf_wait_ready; then echo 'failed Tailnet listener accepted' >&2; exit 1; fi
    printf '%s\n' "$tail_ready" "$lan_ready" | ebpf_capture_startup "$$"
    ebpf_wait_ready
)
rm -f "$TMPDIR/ebpf.status"
# The true core listener log, not generic controller or process readiness.
# A POSIX FIFO is required on the target Linux system.
if [ "$(uname -s)" = Linux ]; then
    # Systemd and OpenRC launch the wrapper without arguments; it must read the
    # configured command and retain the PID/attach result across exec.
    cat > "$TMPDIR/test-core" <<'EOF'
#!/bin/sh
echo 'controller active'
echo 'EBPF[shellcrash-ebpf] proxy listening at: 127.0.0.1:9999'
sleep 5
EOF
    chmod +x "$TMPDIR/test-core"
    printf 'COMMAND="sh %s/starts/core_launch.sh %s/test-core"\n' "$CRASHDIR" "$TMPDIR" > "$CRASHDIR/configs/command.env"
    sh "$CRASHDIR/starts/core_launch.sh" &
    core_pid=$!
    ebpf_wait_ready
    [ "$(cat "$TMPDIR/ebpf.status")" = "ready $core_pid" ]
    kill "$core_pid" 2>/dev/null || :
    wait "$core_pid" 2>/dev/null || :
    core_pid=
    rm -f "$TMPDIR/ebpf.status"
    sh "$CRASHDIR/starts/core_launch.sh" sh -c 'echo "controller active"; echo "Listener shellcrash-ebpf listen err: permission denied"; sleep 2' &
    core_pid=$!
    if ebpf_wait_ready; then echo 'failed eBPF listener accepted' >&2; exit 1; fi
    grep -q 'permission denied' "$TMPDIR/ebpf-start.log"
    wait "$core_pid"
    core_pid=
else
    echo 'SKIP Linux FIFO integration on this host'
fi
printf 'redir_mod=Redir\n' > "$CRASHDIR/configs/ShellCrash.cfg"
[ "$(sh "$CRASHDIR/starts/core_launch.sh" sh -c 'echo normal')" = normal ]
printf 'COMMAND="sh -c exit"\n' > "$CRASHDIR/configs/command.env"
sh "$CRASHDIR/starts/core_launch.sh"
echo 'eBPF runtime tests passed'
