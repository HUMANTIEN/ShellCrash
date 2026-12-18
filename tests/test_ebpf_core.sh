#!/bin/sh
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
sandbox=$(mktemp -d)
trap 'rm -rf "$sandbox"' 0
CRASHDIR=$sandbox/install
BINDIR=$CRASHDIR
TMPDIR=$BINDIR
mkdir -p "$CRASHDIR"/configs "$CRASHDIR"/yamls
ln -s "$root/scripts/libs" "$CRASHDIR/libs"
: >"$CRASHDIR/configs/directories.env"
: >"$CRASHDIR/configs/command.env"
printf '%s\n' 'type: vless' 'GEOIP,CN' >"$CRASHDIR/yamls/config.yaml"
redir_mod=Ebpf
crashcore=meta
start_old=ON
dns_mod=redir_host
. "$root/scripts/starts/check_core.sh"
. "$root/scripts/starts/clash_check.sh"

logger() { printf '%s\n' "$1" >>"$sandbox/log"; }
core_exchange() { : >"$sandbox/exchange"; }
core_webget() { : >"$sandbox/download"; return 1; }
check_geo() { : >"$sandbox/geo"; }
# Exercise the real binary strings fallback regardless of the host's Go installation.
go() { return 127; }
# Use the real gzip and checksum tools on a local snapshot of released files.
arch_name=mips
uname() { case "$1" in -m) printf '%s\n' "$arch_name" ;; -s) printf 'Linux\n' ;; *) command uname "$@" ;; esac; }
ebpf_core_fetch() {
    case "$2" in
        https://github.com/HUMANTIEN/ShellCrash/releases/download/ebpf-core-03739401357a/CrashCore.ebpf-linux-*) ;;
        *) fail "unexpected core URL: $2" ;;
    esac
    printf '%s\n' "${2##*/}" >>"$sandbox/requests"
    cp "$sandbox/assets/${2##*/}" "$1" 2>/dev/null
}

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
expect_ebpf_rejected() {
    : >"$sandbox/log"
    rm -f "$sandbox/geo"
    clash_check && fail "$1 unexpectedly passed"
    grep -q "$2" "$sandbox/log" || fail "missing diagnostic for $1"
    [ ! -e "$sandbox/geo" ] || fail "checked geodata after rejecting $1"
    [ ! -e "$sandbox/download" ] || fail "attempted ordinary core download for $1"
}

# A normal cache symlink is disposable; its target and the dedicated file are not.
printf '%s\n' 'normal core bytes' >"$CRASHDIR/CrashCore.raw"
ln -s "$CRASHDIR/CrashCore.raw" "$TMPDIR/CrashCore"
expect_ebpf_rejected 'unsupported architecture without a dedicated core' '没有自动下载'
[ -L "$TMPDIR/CrashCore" ] || fail 'missing core changed the runtime path'
[ ! -e "$sandbox/requests" ] || fail 'requested a release for an unsupported architecture'

crashcore=clash
expect_ebpf_rejected 'incompatible selected core' '选择 Meta'
[ ! -e "$sandbox/exchange" ] || fail 'automatically exchanged the selected core'
crashcore=meta

cat >"$CRASHDIR/CrashCore.ebpf" <<'FIXTURE'
#!/bin/sh
[ "$1" = '-v' ] || exit 2
printf '%s\n' 'Mihomo Meta test linux amd64 with go1.26.11' 'Use tags: with_gvisor, with_ebpf_extra'
exit 0
Use tags: with_ebpf
FIXTURE
expect_ebpf_rejected 'prefix-only tag' '无法确认 with_ebpf'
[ -L "$TMPDIR/CrashCore" ] || fail 'wrong core changed the runtime path'

# A correct -v can still fail to execute (e.g. wrong architecture).
sed 's/with_ebpf_extra/with_ebpf/; s/exit 0/exit 126/' "$CRASHDIR/CrashCore.ebpf" >"$sandbox/nonworking"
cp "$sandbox/nonworking" "$CRASHDIR/CrashCore.ebpf"
expect_ebpf_rejected 'failing version command' '无法确认 with_ebpf'

# Match current upstream: -v does not report the tag, but Go build metadata does.
sed 's/with_gvisor, with_ebpf/with_gvisor/; s/exit 126/exit 0/' "$sandbox/nonworking" >"$CRASHDIR/CrashCore.ebpf"
printf 'build\t-tags="with_gvisor with_ebpf"\n' >>"$CRASHDIR/CrashCore.ebpf"
clash_check || fail 'valid embedded build tag rejected'
[ -x "$TMPDIR/CrashCore" ] && [ ! -L "$TMPDIR/CrashCore" ] || fail 'runtime core is not a regular executable copy'
cmp -s "$CRASHDIR/CrashCore.ebpf" "$TMPDIR/CrashCore" || fail 'installed the wrong core'
[ "$(cat "$CRASHDIR/CrashCore.raw")" = 'normal core bytes' ] || fail 'overwrote ordinary core cache'
[ ! -e "$sandbox/requests" ] || fail 'downloaded over a manually installed core'

mv "$CRASHDIR/CrashCore.ebpf" "$sandbox/manual"
mkdir "$sandbox/assets"
arch_name=x86_64
expect_ebpf_rejected 'missing release' '下载失败'
[ ! -e "$CRASHDIR/CrashCore.ebpf" ] || fail 'cached a core after a failed download'
asset=CrashCore.ebpf-linux-amd64.gz
gzip -c "$sandbox/manual" >"$sandbox/assets/$asset"
printf '%064d  %s\n' 0 "$asset" >"$sandbox/assets/$asset.sha256"
expect_ebpf_rejected 'corrupt release' 'SHA-256 校验失败'
[ ! -e "$CRASHDIR/CrashCore.ebpf" ] || fail 'cached a checksum mismatch'
(cd "$sandbox/assets" && sha256sum "$asset" >"$asset.sha256")
check_core || fail 'valid amd64 release rejected'
[ "$(tail -n 2 "$sandbox/requests")" = "$(printf '%s\n' "$asset.sha256" "$asset")" ] || fail 'requested the wrong amd64 assets'
cmp -s "$sandbox/manual" "$CRASHDIR/CrashCore.ebpf" || fail 'cached incorrect amd64 content'

rm "$CRASHDIR/CrashCore.ebpf"
arch_name=aarch64
asset=CrashCore.ebpf-linux-arm64.gz
cp "$sandbox/assets/CrashCore.ebpf-linux-amd64.gz" "$sandbox/assets/$asset"
(cd "$sandbox/assets" && sha256sum "$asset" >"$asset.sha256")
expect_ebpf_rejected 'release with a wrong architecture' '无法确认架构'
[ ! -e "$CRASHDIR/CrashCore.ebpf" ] || fail 'cached a mislabeled binary'
# Give the correct arm64 asset different executable bytes from the amd64 asset.
sed 's/linux amd64/linux arm64/' "$sandbox/manual" >"$sandbox/manual-arm64"
gzip -c "$sandbox/manual-arm64" >"$sandbox/assets/$asset"
(cd "$sandbox/assets" && sha256sum "$asset" >"$asset.sha256")
check_core || fail 'valid arm64 release rejected'
[ "$(tail -n 2 "$sandbox/requests")" = "$(printf '%s\n' "$asset.sha256" "$asset")" ] || fail 'requested the wrong arm64 assets'
cmp -s "$sandbox/manual-arm64" "$TMPDIR/CrashCore" || fail 'installed incorrect arm64 content'
rm -r "$sandbox/assets"
check_core || fail 'cached core required network access'
[ "$(tail -n 1 "$sandbox/requests")" = "$asset" ] || fail 're-downloaded a cached core'

# When leaving eBPF, ordinary cache discovery must never move or select the dedicated core.
dd if=/dev/zero bs=1024 count=1024 >>"$CRASHDIR/CrashCore.raw" 2>/dev/null
redir_mod=Redir
BINDIR=$sandbox/normal-cache
mkdir -p "$BINDIR"
check_core || fail 'ordinary core rejected after leaving eBPF'
[ -L "$TMPDIR/CrashCore" ] && cmp -s "$BINDIR/CrashCore.raw" "$TMPDIR/CrashCore" || fail 'did not restore ordinary cache'
[ -f "$CRASHDIR/CrashCore.ebpf" ] && [ ! -e "$BINDIR/CrashCore.ebpf" ] || fail 'ordinary discovery moved the dedicated core'
[ ! -e "$sandbox/download" ] || fail 'downloaded despite existing ordinary cache'

printf '%s\n' 'eBPF core installation tests passed'
