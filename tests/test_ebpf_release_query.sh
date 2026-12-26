#!/bin/sh
# Exercise real release selection with only the HTTPS transport stubbed.
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' 0
TMPDIR=$work
. "$root/scripts/libs/github_accel.sh"
. "$root/scripts/libs/ebpf_core.sh"
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
cat >"$work/valid" <<'EOF'
[{"tag_name":"ebpf-core-1234567890abcdef","draft":false,"prerelease":false,"assets":[{"name":"CrashCore.ebpf-linux-amd64.gz"},{"name":"CrashCore.ebpf-linux-amd64.gz.sha256"},{"name":"CrashCore.ebpf-linux-arm64.gz"},{"name":"CrashCore.ebpf-linux-arm64.gz.sha256"}]}]
EOF
printf '<html>API not supported</html>\n' >"$work/html"
printf '[]\n' >"$work/empty"
# A failed request may leave a complete body: a failed transport must still
# never authorize release selection from those bytes.
curl() {
    local dest url fixture route
    dest= url=
    while [ "$#" -gt 0 ]; do
        case "$1" in
            -o) dest=$2; shift ;;
            https://*) url=$1 ;;
        esac
        shift
    done
    case "$url" in
        https://mirror.example.org/gh/https://api.github.com/repos/HUMANTIEN/ShellCrash/releases\?per_page=100)
            fixture=$mirror_fixture; route=mirror ;;
        https://api.github.com/repos/HUMANTIEN/ShellCrash/releases\?per_page=100)
            fixture=$official_fixture; route=official ;;
        *) fail 'unexpected release API destination' ;;
    esac
    printf '%s\n' "$route" >>"$work/requests"
    case "$fixture" in
        fail) cp "$work/valid" "$dest"; return 22 ;;
        *) cp "$work/$fixture" "$dest" ;;
    esac
}
check_case() (
    github_accel=$1 mirror_fixture=$2 official_fixture=$3
    expected_routes=$4 expected_tag=$5
    : >"$work/requests"
    if tag=$(ebpf_core_latest_release "$6"); then
        [ "$expected_tag" != fail ] || fail 'failed lookup accepted response bytes'
        [ "$tag" = "$expected_tag" ] || fail 'wrong compatible release selected'
    else
        [ "$expected_tag" = fail ] || fail 'latest compatible release not found'
        [ -z "$tag" ] || fail 'failed lookup returned a release'
    fi
    actual_routes=$(awk 'NR > 1 { printf "," } { printf "%s", $0 } END { print "" }' "$work/requests")
    [ "$actual_routes" = "$expected_routes" ] || fail "unexpected fallback path: $actual_routes"
)
mirror=https://mirror.example.org/gh
tag=ebpf-core-1234567890abcdef
for arch in amd64 arm64; do
    check_case '' valid valid official "$tag" "$arch"
    check_case "$mirror" valid fail mirror "$tag" "$arch"
    check_case "$mirror" fail valid mirror,official "$tag" "$arch"
    check_case "$mirror" html valid mirror,official "$tag" "$arch"
    check_case "$mirror" empty valid mirror,official "$tag" "$arch"
    check_case "$mirror" fail fail mirror,official fail "$arch"
    check_case "$mirror" html html mirror,official fail "$arch"
    check_case '' valid fail official fail "$arch"
    check_case '' valid empty official fail "$arch"
done
printf '%s\n' 'eBPF release API discovery and accelerator fallback tests passed'
