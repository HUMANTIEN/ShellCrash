#!/bin/sh
# Keep the normal CrashCore process/argv. In eBPF mode retain bounded startup
# diagnostics, including the actual inbound attach result, on every launch.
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
rm -f "$TMPDIR/ebpf.status" "$TMPDIR/ebpf-start.log"
if [ -s "$TMPDIR/leigod-clients" ]; then
    /bin/sh "$CRASHDIR/starts/leigod_watch.sh" start "$$" ||
        printf '%s\n' 'Leigod watcher unavailable; starting Mihomo without it.' >&2
fi
fifo="$TMPDIR/ebpf-log.$$"
mkfifo "$fifo" || exit 1
# Capture the attach result without storing a persistent log stream in RAM.
ebpf_capture_startup "$$" < "$fifo" >/dev/null 2>&1 &
exec 3>"$fifo"
rm -f "$fifo"
exec "$@" >&3 2>&1 3>&-
