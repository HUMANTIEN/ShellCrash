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
arch=mips
get_ebpf_core >"$work/status"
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
printf '%s\n' 'eBPF core version check and update menu tests passed'
