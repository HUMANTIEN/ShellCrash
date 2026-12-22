#!/bin/sh
# Keep the normal CrashCore process/argv. Retain bounded eBPF startup/runtime
# diagnostics for the latest and previous launches.
CRASHDIR=$(cd "$(dirname "$0")/.." && pwd)
. "$CRASHDIR/configs/directories.env"
if [ "$#" -eq 0 ]; then
    . "$CRASHDIR/configs/command.env"
    exec $COMMAND
fi
. "$CRASHDIR/configs/ShellCrash.cfg"
[ "$redir_mod" = Ebpf ] || exec "$@"
[ ! -f "$CRASHDIR/.start_error" ] || exit 1

. "$CRASHDIR/libs/ebpf_runtime.sh"
umask 077
# Rotate links, not open files. An older capture must never reopen the new
# generation after a fast respawn. Also preserve logs from pre-link launches.
last_generation=$(readlink "$TMPDIR/ebpf-start.log" 2>/dev/null) || last_generation=
case "$last_generation" in
    ebpf-start.log.*) last_generation=${last_generation#ebpf-start.log.} ;;
    *) last_generation= ;;
esac
case "$last_generation" in ''|*[!a-zA-Z0-9]*) last_generation= ;; esac
# mktemp avoids reusing retained paths when the OS recycles a core PID.
start_log=$(mktemp "$TMPDIR/ebpf-start.log.XXXXXX") || exit 1
generation=${start_log##*.}
for name in ebpf-start.log ebpf-runtime.log ebpf.status; do
    previous=$(readlink "$TMPDIR/$name.previous" 2>/dev/null) || previous=
    case "$previous" in
        "$name".*)
            old_generation=${previous#"$name".}
            case "$old_generation" in
                ''|*[!a-zA-Z0-9]*) ;;
                *) rm -f "$TMPDIR/$previous" ;;
            esac
            ;;
    esac
    rm -f "$TMPDIR/$name.previous"
    if [ -e "$TMPDIR/$name" ] || [ -L "$TMPDIR/$name" ]; then
        mv -f "$TMPDIR/$name" "$TMPDIR/$name.previous" || exit 1
    elif [ "$name" = ebpf.status ] && [ -n "$last_generation" ] && [ -f "$TMPDIR/$name.$last_generation" ]; then
        # bfstart clears public readiness before scheduling the new launch.
        # Retain that private status without ever publishing stale readiness.
        ln -s "$name.$last_generation" "$TMPDIR/$name.previous" || exit 1
    fi
    : > "$TMPDIR/$name.$generation" || exit 1
    ln -s "$name.$generation" "$TMPDIR/$name" || exit 1
done
if [ -s "$TMPDIR/leigod-clients" ]; then
    /bin/sh "$CRASHDIR/starts/leigod_watch.sh" start "$$" ||
        printf '%s\n' 'Leigod watcher unavailable; starting Mihomo without it.' >&2
fi
fifo="$TMPDIR/ebpf-log.$$"
mkfifo "$fifo" || exit 1
# The subshell keeps the FIFO read end open across an awk failure. Continue
# draining on capture/storage errors so logging cannot give the core SIGPIPE.
(ebpf_capture_startup "$$" "$TMPDIR/ebpf-start.log.$generation" \
    "$TMPDIR/ebpf-runtime.log.$generation" "$TMPDIR/ebpf.status.$generation" || cat >/dev/null) < "$fifo" >/dev/null 2>&1 &
exec 3>"$fifo"
rm -f "$fifo"
exec "$@" >&3 2>&1 3>&-
