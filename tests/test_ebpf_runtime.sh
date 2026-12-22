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
# Keep the legacy handoff check independent of the host package manager.
cat >"$CRASHDIR/libs/openwrt_dependencies.sh" <<'EOF'
shellcrash_default_firewall() { printf '%s\n' nftables; }
EOF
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
# EOF must fail even when no output was produced, and markers beyond the
# startup cap must remain available without growing the initial log forever.
: | ebpf_capture_startup "$$"
[ "$(cat "$TMPDIR/ebpf.status")" = "failed $$" ]
awk 'BEGIN { for (i=1; i<=150; i++) print "startup " i; print "Listener shellcrash-ebpf listen err: late failure" }' |
    ebpf_capture_startup "$$"
[ "$(wc -l < "$TMPDIR/ebpf-start.log")" -eq 101 ]
grep -q 'late failure' "$TMPDIR/ebpf-start.log"
awk 'BEGIN { for (i=1; i<=150; i++) print "startup " i; print "EBPF[shellcrash-ebpf] proxy listening at: eBPF" }' |
    ebpf_capture_startup "$$"
[ "$(cat "$TMPDIR/ebpf.status")" = "ready $$" ]
[ "$(wc -l < "$TMPDIR/ebpf-start.log")" -eq 101 ]
grep -q 'proxy listening at:' "$TMPDIR/ebpf-start.log"

# Capture continues after readiness, including Go panic frames and EOF without
# changing the readiness protocol. Ordinary traffic does not enter the tail.
cat <<'EOF' | ebpf_capture_startup "$$"
initial startup
EBPF[shellcrash-ebpf] proxy listening at: eBPF
time="now" level=info msg="[TCP] normal traffic"
panic: deterministic runtime failure

goroutine 17 [running]:
example.org/proxy.worker(0x123)
	/build/proxy/worker.go:42 +0x12
created by example.org/proxy.start in goroutine 1
	/build/proxy/start.go:19 +0x20
EOF
[ "$(cat "$TMPDIR/ebpf.status")" = "ready $$" ]
grep -q 'initial startup' "$TMPDIR/ebpf-start.log"
grep -q 'panic: deterministic runtime failure' "$TMPDIR/ebpf-runtime.log"
grep -q 'worker.go:42' "$TMPDIR/ebpf-runtime.log"
grep -q 'created by' "$TMPDIR/ebpf-runtime.log"
if grep -q 'normal traffic' "$TMPDIR/ebpf-runtime.log"; then exit 1; fi

# A line cap alone would allow an unbounded file from large core messages.
awk 'BEGIN {
    print "EBPF[shellcrash-ebpf] proxy listening at: eBPF"
    for (i=1; i<=2000; i++) print "time=now level=info msg=normal-traffic-" i
    for (i=1; i<=150; i++) printf "error: sequence-%03d\n", i
    printf "error: huge "
    for (i=1; i<=5000; i++) printf "x"
    print ""
}' | ebpf_capture_startup "$$"
[ "$(wc -l < "$TMPDIR/ebpf-start.log")" -eq 1 ]
[ "$(wc -l < "$TMPDIR/ebpf-runtime.log")" -eq 100 ]
[ "$(wc -c < "$TMPDIR/ebpf-runtime.log")" -le 204900 ]
if grep -q 'sequence-051\|normal-traffic' "$TMPDIR/ebpf-runtime.log"; then exit 1; fi
grep -q 'sequence-052' "$TMPDIR/ebpf-runtime.log"
grep -q 'sequence-150' "$TMPDIR/ebpf-runtime.log"
grep -q '\[truncated\]' "$TMPDIR/ebpf-runtime.log"

# Redact before both startup storage and tail retention. Do not evaluate input
# as shell code, including quote/backslash/control characters in credentials.
awk 'BEGIN {
    key="pass" "word"
    print "error: fetch https://" "sample-user" ":" "test-value-one" "@example.invalid/subscription"
    print "error: Authorization: Bearer sample-bearer"
    printf "error: \033[31mAuthorization\033[0m: Bearer sample-control\n"
    print "error: {\"" key "\": \"sample pass with spaces\", \"message\": \"failed\"}"
    print "error: url=https://example.invalid/?access_token=sample-query&other=value"
    print "error: secret=\"$(touch SHOULD_NOT_EXIST)\" sample-secret"
    print "EBPF[shellcrash-ebpf] proxy listening at: eBPF"
    print "secret=sample-postready error: diagnostic after credential"
    print "panic: endpoint socks5://" "another-user" ":" "test-value-two" "@example.invalid:1080"
}' | ebpf_capture_startup "$$"
for log in "$TMPDIR/ebpf-start.log" "$TMPDIR/ebpf-runtime.log"; do
    if grep -qE 'sample-(user|bearer|control|query|secret|postready)|another-user|test-value-(one|two)|sample pass|SHOULD_NOT_EXIST' "$log"; then exit 1; fi
    grep -q '\[REDACTED\]' "$log"
done
grep -q '^secret=\[REDACTED\]$' "$TMPDIR/ebpf-runtime.log"
rm -f "$TMPDIR/ebpf.status"
# The true core listener log, not generic controller or process readiness.
# A POSIX FIFO is required on the target Linux system.
if [ "$(uname -s)" = Linux ]; then
    # Preserve regular logs from a pre-link launch during the first rotation.
    printf '%s\n' 'old startup' > "$TMPDIR/ebpf-start.log"
    printf '%s\n' 'panic: old runtime' > "$TMPDIR/ebpf-runtime.log"
    # Systemd and OpenRC launch the wrapper without arguments; it must read the
    # configured command and retain the PID/attach result across exec.
    cat > "$TMPDIR/test-core" <<'EOF'
#!/bin/sh
echo 'controller active'
echo 'EBPF[shellcrash-ebpf] proxy listening at: 127.0.0.1:9999'
exec sleep 5
EOF
    chmod +x "$TMPDIR/test-core"
    printf 'COMMAND="sh %s/starts/core_launch.sh %s/test-core"\n' "$CRASHDIR" "$TMPDIR" > "$CRASHDIR/configs/command.env"
    sh "$CRASHDIR/starts/core_launch.sh" &
    core_pid=$!
    ebpf_wait_ready
    [ "$(cat "$TMPDIR/ebpf.status")" = "ready $core_pid" ]
    grep -q 'old startup' "$TMPDIR/ebpf-start.log.previous"
    grep -q 'panic: old runtime' "$TMPDIR/ebpf-runtime.log.previous"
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

    # Every generation has separate paths, so a draining logger cannot
    # overwrite the next launch after a fast respawn.
    sh "$CRASHDIR/starts/core_launch.sh" sh -c 'echo "new startup"'
    if ebpf_wait_ready; then exit 1; fi
    old_start=$(readlink "$TMPDIR/ebpf-start.log")
    old_runtime=$(readlink "$TMPDIR/ebpf-runtime.log")
    old_status=$(readlink "$TMPDIR/ebpf.status")
    # bfstart must invalidate readiness before service activation. Its unlink
    # must still allow the private status file to rotate and be reclaimed.
    rm -f "$TMPDIR/ebpf.status"
    sh "$CRASHDIR/starts/core_launch.sh" sh -c 'echo "next startup"; exit 23' &
    core_pid=$!
    if wait "$core_pid"; then exit 1; else [ "$?" -eq 23 ]; fi
    core_pid=
    if ebpf_wait_ready; then exit 1; fi
    grep -q 'next startup' "$TMPDIR/ebpf-start.log"
    grep -q 'new startup' "$TMPDIR/ebpf-start.log.previous"
    [ "$(readlink "$TMPDIR/ebpf.status.previous")" = "$old_status" ]
    # Simulate a still-draining prior capture after rotation.
    printf '%s\n' 'late previous output' >> "$TMPDIR/$old_start"
    printf '%s\n' 'panic: late previous runtime' >> "$TMPDIR/$old_runtime"
    printf '%s\n' 'ready 1' > "$TMPDIR/$old_status"
    if grep -q 'late previous' "$TMPDIR/ebpf-start.log"; then exit 1; fi
    [ "$(cat "$TMPDIR/ebpf.status")" != 'ready 1' ]
    sh "$CRASHDIR/starts/core_launch.sh" sh -c ':'
    if ebpf_wait_ready; then exit 1; fi
    [ ! -e "$TMPDIR/$old_start" ]
    [ ! -e "$TMPDIR/$old_runtime" ]
    [ ! -e "$TMPDIR/$old_status" ]

    # A failed capture process must leave a reader in place while falling back
    # to a drain. A write larger than the FIFO buffer exposes broken pipes.
    mkdir "$work/bin"
    printf '#!/bin/sh\nexit 1\n' > "$work/bin/awk"
    chmod +x "$work/bin/awk"
    PATH="$work/bin:$PATH" sh "$CRASHDIR/starts/core_launch.sh" sh -c '
        dd if=/dev/zero bs=1024 count=256 2>/dev/null || exit 77
        echo survived > "$TMPDIR/core-survived"
    '
    [ "$(cat "$TMPDIR/core-survived")" = survived ]
else
    echo 'SKIP Linux FIFO integration on this host'
fi
printf 'redir_mod=Redir\n' > "$CRASHDIR/configs/ShellCrash.cfg"
[ "$(sh "$CRASHDIR/starts/core_launch.sh" sh -c 'echo normal')" = normal ]
printf 'COMMAND="sh -c exit"\n' > "$CRASHDIR/configs/command.env"
sh "$CRASHDIR/starts/core_launch.sh"
echo 'eBPF runtime tests passed'
