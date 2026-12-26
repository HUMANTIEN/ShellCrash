#!/bin/sh
set -e
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' 0
CRASHDIR=$work/install
TMPDIR=$work/run
BINDIR=$CRASHDIR
mkdir -p "$CRASHDIR/libs" "$TMPDIR"
for lib in check_dir_avail check_cpucore web_get set_proxy web_get_bin github_accel ebpf_core; do
    cp "$root/scripts/libs/$lib.sh" "$CRASHDIR/libs/"
done
# Only the package-manager/fileserver boundary is stubbed, not the menu or ownership checks.
cat >"$CRASHDIR/libs/ebpf_dependencies.sh" <<'EOF'
ebpf_dependencies_prepare() {
    [ "$1:$2" = :core ] || exit 1
    printf 'prepare\n' >>"$work/deps"
}
# Simulate a verified download; the menu uses the real digest ownership checks.
ebpf_core_download() {
    if [ -e "$core" ]; then
        [ "${1:-}" = "$(ebpf_core_digest "$work/old")" ] || return 1
    else
        [ "$#" -eq 0 ] || return 1
    fi
    printf 'download\n' >>"$work/downloads"
    cp "$work/new" "$core" || return 1
    printf '%s %s\n' "$EBPF_CORE_RELEASE" "$(ebpf_core_digest "$core")" >"$marker"
}
EOF
printf '%s\n' 'logger() { :; }' >"$CRASHDIR/libs/logger.sh"
load_lang() {
    . "$root/scripts/lang/en/9_upgrade.lang"
    . "$root/scripts/lang/en/common.lang"
}
. "$root/scripts/menus/9_upgrade.sh"
. "$CRASHDIR/libs/ebpf_core.sh"
EBPF_CORE_RELEASE=ebpf-core-0123456789abcdef0123456789abcdef01234567
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
line_break() { :; }
separator_line() { :; }
content_line() { printf '%b\n' "$1"; }
sub_content_line() { content_line "$1"; }
comp_box() { for line do content_line "$line"; done; }
btm_box() { comp_box "$@"; }
top_box() { comp_box "$@"; }
tui_choice() { printf '%s) %s\n' "$1" "$2"; }
msg_alert() { comp_box "$@"; }
errornum() { fail 'unexpected menu choice'; }
arch=amd64
uname() { case "$1" in -s) echo Linux ;; -m) echo "$arch" ;; *) return 1 ;; esac; }
get_bin() { fail 'contacted an update source during local version check'; }
dir_avail() { echo 8192; }
redir_mod=Ebpf crashcore=meta core_v=ordinary-version cpucore=amd64 zip_type=gz
meta_v=ordinary-target singboxr_v=singbox-target versionsh_l=script-local version_new=script-remote release_type=dev
rev=HUMANTIEN-Alpha-${EBPF_CORE_RELEASE#ebpf-core-}
core="$CRASHDIR/CrashCore.ebpf"
marker="$CRASHDIR/.ebpf-core-release"
make_core() {
    printf '%s\n' '#!/bin/sh' '[ "$1" = -v ] || exit 2' \
        "printf '%s\\n' 'Mihomo Meta $2 linux amd64 with go1.26' 'Use tags: with_ebpf'" >"$1"
    chmod +x "$1"
}
make_core "$work/new" "$rev"
make_core "$work/old" HUMANTIEN-Alpha-0123456789ab
make_core "$TMPDIR/CrashCore" previous-runtime
check_ebpf_core >"$work/status"
grep -Fq "$UPG_EBPF_NOT_INSTALLED" "$work/status" || fail 'missing core status'
grep -Fq "$rev" "$work/status" || fail 'missing latest compatible target'
# Automatic menu checks refresh the target each time; a failed query must clear
# the displayed target instead of presenting the previous release as current.
menu_latest() {
    release_seq=$(cat "$work/release-seq" 2>/dev/null || printf '0')
    release_seq=$((release_seq + 1))
    printf '%s\n' "$release_seq" >"$work/release-seq"
    case "$release_seq" in
        1) printf '%s\n' ebpf-core-1111111111111111 ;;
        2) printf '%s\n' ebpf-core-2222222222222222 ;;
        *) return 1 ;;
    esac
}
ebpf_core_latest_release() { menu_latest; }
EBPF_CORE_RELEASE=; EBPF_CORE_RELEASE_AUTO=1
check_ebpf_core >"$work/status"
grep -Fq 'HUMANTIEN-Alpha-1111111111111111' "$work/status" || fail 'first menu refresh target mismatch'
check_ebpf_core >"$work/status"
grep -Fq 'HUMANTIEN-Alpha-2222222222222222' "$work/status" || fail 'second menu check reused stale target'
check_ebpf_core >"$work/status"
grep -Fq "$UPG_EBPF_LATEST_UNKNOWN" "$work/status" || fail 'failed lookup displayed a stale release'
# The selector must resolve an empty automatic target before displaying it.
# Stub only curl so the real release parser and menu path both execute.
selector_json='[{"tag_name":"ebpf-core-3333333333333333","draft":false,"prerelease":false,"assets":[{"name":"CrashCore.ebpf-linux-amd64.gz"},{"name":"CrashCore.ebpf-linux-amd64.gz.sha256"}]}]'
curl() {
    dest=
    while [ "$#" -gt 0 ]; do
        case "$1" in -o) dest=$2; shift ;; esac
        shift
    done
    [ -n "$dest" ] || return 2
    [ "${selector_fail:-0}" = 0 ] || return 22
    printf '%s\n' "$selector_json" >"$dest"
}
EBPF_CORE_RELEASE=
EBPF_CORE_RELEASE_AUTO=1
printf '0\n' | setcore >"$work/menu"
grep -Fq "${UPG_EBPF_RELEASE}3333333333333333" "$work/menu" || fail 'core selector did not display the latest release'
EBPF_CORE_RELEASE=
printf '0\n' | upgrade >"$work/menu"
grep -Fq '3333333333333333' "$work/menu" || fail 'upgrade overview did not resolve an empty latest target'
selector_json='[{"tag_name":"ebpf-core-4444444444444444","draft":false,"prerelease":false,"assets":[{"name":"CrashCore.ebpf-linux-amd64.gz"},{"name":"CrashCore.ebpf-linux-amd64.gz.sha256"}]}]'
EBPF_CORE_RELEASE=ebpf-core-3333333333333333
printf '0\n' | upgrade >"$work/menu"
grep -Fq '4444444444444444' "$work/menu" || fail 'upgrade overview retained a stale latest target'
if grep -Fq '3333333333333333' "$work/menu"; then fail 'upgrade overview displayed its cached target'; fi
selector_fail=1
printf '0\n' | upgrade >"$work/menu"
grep -Fq "$UPG_EBPF_LATEST_UNKNOWN" "$work/menu" || fail 'upgrade overview left latest blank on API failure'
if grep -Fq '3333333333333333' "$work/menu"; then fail 'failed overview lookup displayed its cached target'; fi
EBPF_CORE_RELEASE_AUTO=0
printf '0\n' | upgrade >"$work/menu"
grep -Fq '3333333333333333' "$work/menu" || fail 'upgrade overview ignored an explicit release pin'
EBPF_CORE_RELEASE_AUTO=1
redir_mod=Redir
printf '0\n' | upgrade >"$work/menu"
grep -Fq 'ordinary-target' "$work/menu" || fail 'ordinary core overview changed'
redir_mod=Ebpf
EBPF_CORE_RELEASE=
printf '0\n' | setcore >"$work/menu"
grep -Fq "$UPG_EBPF_LATEST_UNKNOWN" "$work/menu" || fail 'core selector hid a failed release query'
selector_fail=0
EBPF_CORE_RELEASE=ebpf-core-0123456789abcdef0123456789abcdef01234567
EBPF_CORE_RELEASE_AUTO=0
ebpf_core_latest_release() { printf '%s\n' ebpf-core-0123456789abcdef0123456789abcdef01234567; }
arch=mips
if get_ebpf_core >"$work/status"; then fail 'unsupported architecture reported success'; fi
grep -Fq "$UPG_EBPF_MANUAL_ARCH" "$work/status" || fail 'missing unsupported architecture guidance'
[ ! -e "$work/deps" ] && [ ! -e "$work/downloads" ] || fail 'check or unsupported install wrote state'
arch=amd64
cp "$work/old" "$core"
printf '%s %s\n' ebpf-core-0123456789ab "$(ebpf_core_digest "$core")" >"$marker"
# In the real update menu, 8 opens management and 1 is a read-only check.
printf '2\n8\n1\n0\n0\n0\n' | upgrade >"$work/menu"
grep -Fq "$UPG_EBPF_AVAILABLE" "$work/menu" || fail 'stale managed core not detected'
grep -Fq 'HUMANTIEN-Alpha-0123456789ab' "$work/menu" || fail 'installed revision not displayed'
grep -Fq 'previous-runtime' "$work/menu" || fail 'active core version not displayed'
grep -Fq "$UPG_EBPF_UPDATE" "$work/menu" || fail 'no eBPF update action'
if grep -Fq 'ordinary-version' "$work/menu"; then fail 'eBPF update page showed ordinary version'; fi
[ ! -e "$work/downloads" ] || fail 'version check downloaded an asset'
printf '8\n2\n0\n0\n' | setcore >"$work/menu"
cmp -s "$core" "$work/new" || fail 'independent update did not install latest compatible version'
grep -Fq "$UPG_EBPF_RESTART_HINT" "$work/menu" || fail 'missing restart hint'
grep -Fq "$UPG_EBPF_CURRENT" "$work/menu" || fail 'current managed build not detected'
# Updating a current eBPF core does not invoke the ordinary downloader or reinstall.
getcore() { : >"$work/ordinary-update"; }
printf '7\n0\n' | setcore >"$work/menu"
[ "$(wc -l <"$work/downloads")" -eq 1 ] && [ ! -e "$work/ordinary-update" ] || fail 'current eBPF update routed incorrectly'
cp "$work/old" "$core"
printf '# manual change\n' >>"$core"
get_ebpf_core >"$work/status"
grep -Fq "$UPG_EBPF_MANUAL" "$work/status" || fail 'manual core update did not explain preservation'
grep -Fq '# manual change' "$core" || fail 'modified core overwritten'
[ "$(wc -l <"$work/deps")" -eq 1 ] && [ "$(wc -l <"$work/downloads")" -eq 1 ] || fail 'manual core attempted dependency installation or download'
[ "$(ebpf_core_read_version "$TMPDIR/CrashCore")" = previous-runtime ] || fail 'cached update replaced running executable'
redir_mod=Redir
printf '7\n' | setcore >"$work/menu"
[ -e "$work/ordinary-update" ] || fail 'legacy mode stopped using the original current-core action'
# Consecutive updates in one shell refresh the automatic target without pinning
# future operations. Only the external download boundary is simulated.
redir_mod=Ebpf
cp "$work/new" "$core"
cp "$core" "$work/old"
printf '%s %s\n' "$EBPF_CORE_RELEASE" "$(ebpf_core_digest "$core")" >"$marker"
EBPF_CORE_RELEASE_AUTO=1
: >"$work/explicit-queries"
ebpf_core_latest_release() {
    printf 'query\n' >>"$work/explicit-queries"
    cat "$work/explicit-target"
}
for target in ebpf-core-aaaaaaaaaaaaaaaa ebpf-core-bbbbbbbbbbbbbbbb; do
    printf '%s\n' "$target" >"$work/explicit-target"
    make_core "$work/new" "HUMANTIEN-Alpha-${target#ebpf-core-}"
    get_ebpf_core >"$work/status" || fail 'automatic update failed'
    cmp -s "$core" "$work/new" || fail 'automatic update used stale target'
    grep -Fq "$target " "$marker" || fail 'release marker mismatched downloaded target'
    [ "$EBPF_CORE_RELEASE_AUTO" = 1 ] || fail 'update permanently pinned automatic mode'
    cp "$core" "$work/old"
done
[ "$(wc -l <"$work/explicit-queries")" -eq 2 ] || fail 'update mixed release queries'
ebpf_core_latest_release() { return 1; }
if get_ebpf_core >"$work/status"; then fail 'failed latest query reported successful update'; fi
if grep -Fq "$UPG_EBPF_READY" "$work/status"; then fail 'failed query displayed success'; fi
cmp -s "$core" "$work/old" || fail 'failed query modified existing core'
EBPF_CORE_RELEASE=ebpf-core-bbbbbbbbbbbbbbbb
EBPF_CORE_RELEASE_AUTO=0
get_ebpf_core >"$work/status" || fail 'explicit pin unexpectedly queried latest'
printf '%s\n' 'eBPF core version check and update menu tests passed'
