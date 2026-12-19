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
strings() { [ "$1" = -a ] && cat "$2"; }
# Use real gzip/checksums, but no network. The fake curl requires bounded,
# HTTPS-only requests before replaying each fixture or simulating a stall.
arch_name=mips
uname() { case "$1" in -m) printf '%s\n' "$arch_name" ;; -s) printf 'Linux\n' ;; *) command uname "$@" ;; esac; }
curl() {
    [ "$1" = -q ] || fail 'curlrc was not disabled first'
    shift
    mode= globoff= fail_http= redirect= proto= redir_proto= connect= speed= stall= max= dest=
    while [ "$#" -gt 0 ]; do
        case "$1" in
            --silent|--progress-bar) mode=$1 ;;
            --globoff) globoff=$1 ;;
            --fail) fail_http=$1 ;;
            --location) redirect=$1 ;;
            --proto) proto=$2; shift ;;
            --proto-redir) redir_proto=$2; shift ;;
            --connect-timeout) connect=$2; shift ;;
            --speed-limit) speed=$2; shift ;;
            --speed-time) stall=$2; shift ;;
            --max-time) max=$2; shift ;;
            -o) dest=$2; shift ;;
            --) shift; break ;;
            *) fail "unexpected curl option: $1" ;;
        esac
        shift
    done
    [ "$#" = 1 ] && [ -n "$dest" ] || fail 'unexpected transfer arguments'
    [ -n "$mode" ] && [ -n "$globoff" ] && [ -n "$fail_http" ] && [ -n "$redirect" ] &&
        [ "$proto" = '=https' ] && [ "$redir_proto" = '=https' ] || fail 'unsafe curl transfer'
    [ "$connect" -gt 0 ] && [ "$connect" -le 10 ] && [ "$speed" -gt 0 ] &&
        [ "$stall" -gt 0 ] && [ "$stall" -le 10 ] || fail 'unbounded connect or stall timeout'
    case "$1" in *.sha256) cap=20 ;; *) cap=90 ;; esac
    [ "$max" -gt "$connect" ] && [ "$max" -le "$cap" ] || fail 'unbounded total timeout'
    case "$1" in
        https://mirror.example.org/*)
            printf '%s\n' "$1" >>"$sandbox/mirror-requests"
            if [ "${mirror_fixture:-}" = stalled ]; then
                printf 'partial archive' >"$dest"
                printf '\r#####  5.0%%\ncurl: (28) stalled: %s\n' "$1" >&2
                return 28
            fi
            cp "$sandbox/${mirror_fixture:-not-found}" "$dest" || return 22
            return 0
            ;;
        https://github.com/HUMANTIEN/ShellCrash/releases/download/"$EBPF_CORE_RELEASE"/CrashCore.ebpf-linux-*) ;;
        *) fail "unexpected core URL: $1" ;;
    esac
    printf '%s\n' "${1##*/}" >>"$sandbox/requests"
    cp "$sandbox/assets/${1##*/}" "$dest" 2>/dev/null || return 22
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
rc=0
ebpf_core_prepare || rc=$?
[ "$rc" = 1 ] || fail 'prepare did not reject an invalid local core with status 1'
[ -L "$TMPDIR/CrashCore" ] || fail 'wrong core changed the runtime path'

# A correct -v can still fail to execute (e.g. wrong architecture).
sed 's/with_ebpf_extra/with_ebpf/; s/exit 0/exit 126/' "$CRASHDIR/CrashCore.ebpf" >"$sandbox/nonworking"
cp "$sandbox/nonworking" "$CRASHDIR/CrashCore.ebpf"
expect_ebpf_rejected 'failing version command' '无法确认 with_ebpf'

# Match current upstream: -v does not report the tag, but Go build metadata does.
sed 's/with_gvisor, with_ebpf/with_gvisor/; s/exit 126/exit 0/' "$sandbox/nonworking" >"$CRASHDIR/CrashCore.ebpf"
printf 'build\t-tags="with_gvisor with_ebpf"\n' >>"$CRASHDIR/CrashCore.ebpf"
crashcore=clash
ebpf_core_prepare || fail 'could not prepare a local core before switching profiles'
[ "$crashcore" = clash ] && [ -L "$TMPDIR/CrashCore" ] && [ ! -e "$TMPDIR/.ebpf-core-installed" ] || fail 'prepare changed profile or runtime'
crashcore=meta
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
sed "s/Meta test linux/Meta HUMANTIEN-Alpha-${EBPF_CORE_RELEASE#ebpf-core-} linux/; s/Use tags: with_gvisor'/Use tags: with_gvisor, with_ebpf, ebpf_dns_policy'/" \
    "$sandbox/manual" >"$sandbox/release-amd64"
gzip -c "$sandbox/release-amd64" >"$sandbox/assets/$asset"
printf '%064d  %s\n' 0 "$asset" >"$sandbox/assets/$asset.sha256"
expect_ebpf_rejected 'corrupt release' 'SHA-256 校验失败'
[ ! -e "$CRASHDIR/CrashCore.ebpf" ] || fail 'cached a checksum mismatch'
(cd "$sandbox/assets" && sha256sum "$asset" >"$asset.sha256")
cp "$TMPDIR/CrashCore" "$sandbox/runtime-before-prepare"
ebpf_core_prepare || fail 'could not prepare a missing dedicated core'
cmp -s "$TMPDIR/CrashCore" "$sandbox/runtime-before-prepare" || fail 'download preparation replaced the runtime core'
check_core || fail 'valid amd64 release rejected'
[ "$(tail -n 2 "$sandbox/requests")" = "$(printf '%s\n' "$asset.sha256" "$asset")" ] || fail 'requested the wrong amd64 assets'
cmp -s "$sandbox/release-amd64" "$CRASHDIR/CrashCore.ebpf" || fail 'cached incorrect amd64 content'
marker="$CRASHDIR/.ebpf-core-release"
expected_marker="$EBPF_CORE_RELEASE $(ebpf_core_digest "$sandbox/release-amd64")"
[ "$(cat "$marker")" = "$expected_marker" ] || fail 'did not record release ID and raw binary checksum'
requests=$(wc -l <"$sandbox/requests")
check_core || fail 'current managed core rejected'
[ "$(wc -l <"$sandbox/requests")" = "$requests" ] || fail 'current managed core triggered a download'

# A managed old core must survive fetch, checksum, and capability failures.
cp "$sandbox/manual" "$CRASHDIR/CrashCore.ebpf"
printf '%s %s\n' ebpf-core-03739401357a "$(ebpf_core_digest "$sandbox/manual")" >"$marker"
cp "$marker" "$sandbox/stale-marker"
mv "$sandbox/assets/$asset" "$sandbox/release.gz"
expect_ebpf_rejected 'missing upgrade asset' '下载失败'
cmp -s "$sandbox/manual" "$CRASHDIR/CrashCore.ebpf" || fail 'failed upgrade replaced the existing core'
cmp -s "$sandbox/stale-marker" "$marker" || fail 'failed upgrade changed ownership'
mv "$sandbox/release.gz" "$sandbox/assets/$asset"
printf '%064d  %s\n' 0 "$asset" >"$sandbox/assets/$asset.sha256"
expect_ebpf_rejected 'corrupt upgrade asset' 'SHA-256 校验失败'
cmp -s "$sandbox/manual" "$CRASHDIR/CrashCore.ebpf" || fail 'checksum failure replaced the existing core'
cmp -s "$sandbox/stale-marker" "$marker" || fail 'checksum failure changed ownership'
# A matching checksum alone cannot prove policy capability, revision or build tag.
for bad in ebpf_dns_policy revision build; do
    case "$bad" in
        ebpf_dns_policy) sed 's/ebpf_dns_policy/ebpf_dns_policy_extra/' "$sandbox/release-amd64" ;;
        revision) sed 's/HUMANTIEN-Alpha-[0-9a-f]*/HUMANTIEN-Alpha-000000000000/' "$sandbox/release-amd64" ;;
        build) sed '/^build/s/with_ebpf/with_ebpf_extra/' "$sandbox/release-amd64" ;;
    esac | gzip -c >"$sandbox/assets/$asset"
    (cd "$sandbox/assets" && sha256sum "$asset" >"$asset.sha256")
    expect_ebpf_rejected "upgrade with invalid $bad" '无法确认架构'
    cmp -s "$sandbox/manual" "$CRASHDIR/CrashCore.ebpf" || fail "invalid $bad replaced the existing core"
    cmp -s "$sandbox/stale-marker" "$marker" || fail "invalid $bad changed ownership"
done
gzip -c "$sandbox/release-amd64" >"$sandbox/assets/$asset"
(cd "$sandbox/assets" && sha256sum "$asset" >"$asset.sha256")
cp "$sandbox/manual" "$TMPDIR/CrashCore"
ebpf_core_prepare || fail 'stale managed core was not prepared'
cmp -s "$sandbox/manual" "$TMPDIR/CrashCore" || fail 'upgrade preparation replaced the runtime core'
check_core || fail 'prepared upgraded core was rejected'
cmp -s "$sandbox/release-amd64" "$CRASHDIR/CrashCore.ebpf" || fail 'stale managed core not replaced'
[ "$(cat "$marker")" = "$expected_marker" ] || fail 'stale marker not updated'

# An owner marker with a stale release ID does not authorize overwriting bytes
# changed by the user. A markerless installation likewise needs an exact legacy match.
cp "$sandbox/manual" "$CRASHDIR/CrashCore.ebpf"
cp "$sandbox/stale-marker" "$marker"
printf '# user modification\n' >>"$CRASHDIR/CrashCore.ebpf"
cp "$CRASHDIR/CrashCore.ebpf" "$sandbox/modified"
requests=$(wc -l <"$sandbox/requests")
check_core || fail 'modified manual core rejected for old modes'
cmp -s "$sandbox/modified" "$CRASHDIR/CrashCore.ebpf" || fail 'modified manual core overwritten'
[ "$(wc -l <"$sandbox/requests")" = "$requests" ] || fail 'downloaded over a modified core'
(
    . "$root/scripts/libs/ebpf_config.sh"
    firewall_area=3
    dns_redir=ON
    ebpf_dns_ipv6=off
    if ebpf_check_dns_policy_core "$TMPDIR/CrashCore" >"$sandbox/policy-log" 2>&1; then
        fail 'old modified core accepted for new DNS policy'
    fi
    grep -q 'ebpf_dns_policy' "$sandbox/policy-log" || fail 'missing manual-update DNS policy diagnostic'
)
rm "$marker"
# Supply an architecture-specific known legacy checksum for the local fixture.
# The production table contains the actual verified release hashes.
ebpf_core_legacy_digest() {
    [ "$1" = amd64 ] || return 1
    ebpf_core_digest "$sandbox/manual"
}
check_core || fail 'untracked non-legacy core rejected for old modes'
cmp -s "$sandbox/modified" "$CRASHDIR/CrashCore.ebpf" || fail 'nonmatching legacy core overwritten'
[ "$(wc -l <"$sandbox/requests")" = "$requests" ] || fail 'downloaded over untracked non-legacy core'
cp "$sandbox/manual" "$CRASHDIR/CrashCore.ebpf"
check_core || fail 'exact markerless legacy core was not upgraded'
cmp -s "$sandbox/release-amd64" "$CRASHDIR/CrashCore.ebpf" || fail 'exact legacy core not replaced'
[ "$(cat "$marker")" = "$expected_marker" ] || fail 'legacy migration did not create ownership marker'
(
    . "$root/scripts/libs/ebpf_config.sh"
    firewall_area=3
    dns_redir=ON
    ebpf_dns_ipv6=off
    ebpf_check_dns_policy_core "$TMPDIR/CrashCore" || fail 'upgraded core rejected for new DNS policy'
)

rm "$CRASHDIR/CrashCore.ebpf" "$marker"
arch_name=aarch64
asset=CrashCore.ebpf-linux-arm64.gz
cp "$sandbox/assets/CrashCore.ebpf-linux-amd64.gz" "$sandbox/assets/$asset"
(cd "$sandbox/assets" && sha256sum "$asset" >"$asset.sha256")
expect_ebpf_rejected 'release with a wrong architecture' '无法确认架构'
[ ! -e "$CRASHDIR/CrashCore.ebpf" ] || fail 'cached a mislabeled binary'
# Give the correct arm64 asset different executable bytes from the amd64 asset.
sed 's/linux amd64/linux arm64/' "$sandbox/release-amd64" >"$sandbox/release-arm64"
gzip -c "$sandbox/release-arm64" >"$sandbox/assets/$asset"
(cd "$sandbox/assets" && sha256sum "$asset" >"$asset.sha256")
check_core || fail 'valid arm64 release rejected'
[ "$(tail -n 2 "$sandbox/requests")" = "$(printf '%s\n' "$asset.sha256" "$asset")" ] || fail 'requested the wrong arm64 assets'
cmp -s "$sandbox/release-arm64" "$TMPDIR/CrashCore" || fail 'installed incorrect arm64 content'
[ "$(cat "$marker")" = "$EBPF_CORE_RELEASE $(ebpf_core_digest "$sandbox/release-arm64")" ] || fail 'wrong arm64 ownership marker'
requests=$(wc -l <"$sandbox/requests")
rm -r "$sandbox/assets"
check_core || fail 'cached core required network access'
[ "$(wc -l <"$sandbox/requests")" = "$requests" ] || fail 're-downloaded a cached core'

# An accelerator serves the archive only. The expected hash comes from the
# installed script; a bad mirror is never used as an executable.
arch_name=x86_64
asset=CrashCore.ebpf-linux-amd64.gz
mkdir "$sandbox/assets"
gzip -c "$sandbox/release-amd64" >"$sandbox/assets/$asset"
(cd "$sandbox/assets" && sha256sum "$asset" >"$asset.sha256")
cp "$sandbox/assets/$asset" "$sandbox/good-mirror"
printf 'not the released binary\n' >"$sandbox/bad-mirror"
ebpf_core_mirror_digest() {
    [ "$1" = amd64 ] || return 1
    ebpf_core_digest "$sandbox/good-mirror"
}
github_accel=https://mirror.example.org/gh
rm "$CRASHDIR/CrashCore.ebpf" "$marker"
mirror_fixture=good-mirror
check_core || fail 'verified mirror download failed'
[ "$(wc -l <"$sandbox/requests")" = "$requests" ] || fail 'official server contacted after accepted mirror download'
[ "$(cat "$sandbox/mirror-requests")" = "$github_accel/https://github.com/HUMANTIEN/ShellCrash/releases/download/$EBPF_CORE_RELEASE/$asset" ] || fail 'mirror archive URL incorrect'
cmp -s "$CRASHDIR/CrashCore.ebpf" "$sandbox/release-amd64" || fail 'incorrect mirror content installed'
rm "$CRASHDIR/CrashCore.ebpf" "$marker"
mirror_fixture=bad-mirror
check_core || fail 'bad mirror did not fall back to official release'
[ "$(tail -n 2 "$sandbox/requests")" = "$(printf '%s\n' "$asset.sha256" "$asset")" ] || fail 'fallback did not fetch both official files'
cmp -s "$CRASHDIR/CrashCore.ebpf" "$sandbox/release-amd64" || fail 'bad mirror was installed'

rm "$CRASHDIR/CrashCore.ebpf" "$marker"
mirror_fixture=stalled
: >"$sandbox/log"
check_core 2>"$sandbox/transport-errors" || fail 'stalled mirror did not fall back to the official release'
grep -q '传输停滞.*curl 28' "$sandbox/log" || fail 'stalled mirror did not report its timeout'
grep -q '改用 GitHub 直连' "$sandbox/log" || fail 'fallback source was not reported'
[ ! -s "$sandbox/transport-errors" ] || fail 'raw curl diagnostics were displayed'
if grep -Fq "$github_accel" "$sandbox/log"; then fail 'accelerator URL leaked to logs'; fi
[ "$(tail -n 2 "$sandbox/requests")" = "$(printf '%s\n' "$asset.sha256" "$asset")" ] || fail 'stall fallback did not fetch both official files'
cmp -s "$CRASHDIR/CrashCore.ebpf" "$sandbox/release-amd64" || fail 'stalled mirror bytes were installed'

rm "$CRASHDIR/CrashCore.ebpf" "$marker" "$sandbox/assets/$asset.sha256"
expect_ebpf_rejected 'stalled mirror with unavailable GitHub checksum' '请检查网络或 GitHub 加速设置'
[ ! -e "$CRASHDIR/CrashCore.ebpf" ] && [ ! -e "$marker" ] || fail 'failed fallback cached unverified bytes'
cmp -s "$TMPDIR/CrashCore" "$sandbox/release-amd64" || fail 'failed fallback changed the runtime core'
cp "$sandbox/release-amd64" "$CRASHDIR/CrashCore.ebpf"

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
