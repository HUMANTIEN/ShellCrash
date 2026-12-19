#!/bin/sh
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/crash/starts" "$work/crash/configs" "$work/crash/libs" "$work/run"
CRASHDIR=$work/crash
TMPDIR=$work/run
export CRASHDIR TMPDIR
sed "s|/etc/ShellCrash|$CRASHDIR|; s|/run/shellcrash.pid|$work/shellcrash.pid|" \
    "$repo/scripts/starts/shellcrash.openrc" > "$work/service"
cp "$repo/scripts/starts/afstart.sh" "$CRASHDIR/starts/"
cp "$repo/scripts/libs/ebpf_runtime.sh" "$CRASHDIR/libs/"
printf 'TMPDIR="%s"\n' "$TMPDIR" > "$CRASHDIR/configs/directories.env"
printf 'redir_mod=Ebpf\nfirewall_area=5\n' > "$CRASHDIR/configs/ShellCrash.cfg"
cat > "$CRASHDIR/libs/get_config.sh" <<'EOF'
. "$CRASHDIR/configs/ShellCrash.cfg"
. "$CRASHDIR/configs/directories.env"
EOF
printf 'croncheck() { return 0; }\n' > "$CRASHDIR/libs/set_cron.sh"
printf 'logger() { :; }\n' > "$CRASHDIR/libs/logger.sh"
: > "$CRASHDIR/libs/check_cmd.sh"
printf '#!/bin/sh\nexit 0\n' > "$CRASHDIR/starts/bfstart.sh"
printf '#!/bin/sh\ntouch "$TMPDIR/firewall-stopped"\n' > "$CRASHDIR/starts/fw_stop.sh"
printf '#!/bin/sh\ntouch "$TMPDIR/recursive-stop"\n' > "$CRASHDIR/start.sh"
chmod +x "$CRASHDIR/starts/"*.sh "$CRASHDIR/start.sh"
ebegin() { :; }
eend() { return "$1"; }
supervise-daemon() {
    case " $* " in
        *' --start '*)
            touch "$work/shellcrash.pid"
            printf 'failed 1\n' > "$TMPDIR/ebpf.status"
            ;;
        *' --stop '*)
            touch "$TMPDIR/supervisor-stopped"
            ;;
        *) return 99 ;;
    esac
}
. "$work/service"
if start; then
    echo 'OpenRC accepted a failed eBPF attachment' >&2
    exit 1
fi
[ -f "$CRASHDIR/.start_error" ]
[ -f "$TMPDIR/supervisor-stopped" ]
[ -f "$TMPDIR/firewall-stopped" ]
[ ! -f "$TMPDIR/recursive-stop" ]
[ ! -f "$work/shellcrash.pid" ]
echo 'OpenRC failed-attach lifecycle test passed'
