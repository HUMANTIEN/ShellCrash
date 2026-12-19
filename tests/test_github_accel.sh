#!/bin/sh
set -e
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
CRASHDIR=$work/install
TMPDIR=$work
mkdir -p "$CRASHDIR/configs"
# The real update menu, config writer and URL selection; only transport is mocked.
cp -R "$root/scripts/libs" "$CRASHDIR/libs"
cat >"$CRASHDIR/configs/servers_chs.list" <<'EOF'
101 jsDelivr https://cdn.jsdelivr.net/gh/juewuy/ShellCrash
102 GitHub https://raw.githubusercontent.com/juewuy/ShellCrash
103 ShellClash https://gh.jwsc.eu.org
104 Cloudflare https://testingcf.jsdelivr.net/gh/juewuy/ShellCrash
EOF
cp "$CRASHDIR/configs/servers_chs.list" "$CRASHDIR/configs/servers_en.list"
printf 'release_type=dev\nurl_id=102\n' >"$CRASHDIR/configs/ShellCrash.cfg"
. "$CRASHDIR/configs/ShellCrash.cfg"
. "$CRASHDIR/libs/set_config.sh"
i18n=en
load_lang() { . "$root/scripts/lang/en/$1.lang"; }
. "$root/scripts/menus/9_upgrade.sh"

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
content_line() { printf '%b\n' "$1"; }
top_box() { for row do content_line "$row"; done; }
btm_box() { top_box "$@"; }
comp_box() { top_box "$@"; }
line_break() { :; }
separator_line() { :; }
msg_alert() { top_box "$@"; }
common_success() { :; }
errornum() { fail 'unexpected menu choice'; }

status=ok
curl() {
    [ "$1" = -q ] && [ "$2" = --globoff ] || fail 'curlrc/globbing not disabled'
    case " $* " in *' --proto =https --proto-redir =https '*) ;; *) fail 'TLS redirects not enforced' ;; esac
    while [ "$#" -gt 2 ]; do shift; done
    printf 'accelerated %s\n' "$2" >>"$work/requests"
    [ "$status" = ok ] || return 22
    printf 'accelerated\n' >"$1"
}
webget() {
    printf 'original %s\n' "$2" >>"$work/requests"
    [ "$2" != "${unavailable:-}" ] || return 1
    printf 'original\n' >"$1"
}
expect_requests() {
    [ "$(cat "$work/requests")" = "$(printf '%s\n' "$@")" ] || fail "unexpected URLs: $(cat "$work/requests")"
    : >"$work/requests"
}

fork=https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev
archive=ShellCrash.tar.gz
get_bin "$work/out" "$archive"
expect_requests "original $fork/$archive"
url_id=101
get_bin "$work/out" version
expect_requests 'original https://cdn.jsdelivr.net/gh/HUMANTIEN/ShellCrash@dev/version'
unavailable=https://cdn.jsdelivr.net/gh/HUMANTIEN/ShellCrash@dev/version
get_bin "$work/out" version
expect_requests "original $unavailable" "original $fork/version"
unavailable=
url_id=104
get_bin "$work/out" "$archive"
expect_requests 'original https://testingcf.jsdelivr.net/gh/HUMANTIEN/ShellCrash@dev/ShellCrash.tar.gz'
url_id=103
get_bin "$work/out" "$archive"
expect_requests "original $fork/$archive"
release_type=stable url_id=102
get_bin "$work/out" "$archive"
expect_requests 'original https://raw.githubusercontent.com/juewuy/ShellCrash/stable/ShellCrash.tar.gz'
release_type=dev url_id= update_url=https://existing.example/shellcrash
get_bin "$work/out" version
expect_requests 'original https://existing.example/shellcrash/version'
update_url=$fork url_id=101

for invalid in 'http://example.org/' 'https:///path' 'https://user@example.org' 'https://example.org/?q=1' 'https://example.org/$(id)' 'https://example.org:abc/' 'https://example.org/a b'; do
    if github_accel_valid "$invalid"; then fail "accepted $invalid"; fi
done
before=$(cat "$CRASHDIR/configs/ShellCrash.cfg")
if set_github_accel >"$work/menu" <<'EOF_CANCEL'
0
EOF_CANCEL
then fail 'cancel unexpectedly succeeded'; fi
[ "$(cat "$CRASHDIR/configs/ShellCrash.cfg")" = "$before" ] || fail 'cancel wrote config'
setserver >"$work/menu" <<'EOF_CUSTOM'
f
3
https://mirror.example.org/?bad=1
3
https://mirror.example.org:8443/github/
EOF_CUSTOM
. "$CRASHDIR/configs/ShellCrash.cfg"
[ "$github_accel" = https://mirror.example.org:8443/github ] || fail 'custom prefix did not round-trip'
[ "$release_type:$url_id" = dev:102 ] || fail 'accelerator changed update channel or source'
grep -q 'Invalid prefix' "$work/menu" || fail 'no diagnostic for invalid prefix'
url_id=104 update_url=
get_bin "$work/out" version
expect_requests "accelerated $github_accel/$fork/version"
status=fail
get_bin "$work/out" "$archive"
expect_requests "accelerated $github_accel/$fork/$archive" "original $fork/$archive"
unavailable=$fork/$archive
get_bin "$work/out" "$archive"
expect_requests "accelerated $github_accel/$fork/$archive" "original $fork/$archive" 'original https://testingcf.jsdelivr.net/gh/HUMANTIEN/ShellCrash@dev/ShellCrash.tar.gz'
unavailable=
status=ok
url_id=102
get_bin "$work/out" bin/version
expect_requests "accelerated $github_accel/https://raw.githubusercontent.com/juewuy/ShellCrash/update/bin/version"
github_accel_webget "$work/out" 'https://github.com.attacker.invalid/foo'
expect_requests 'original https://github.com.attacker.invalid/foo'
set_github_accel >"$work/menu" <<'EOF_BUILTIN'
2
EOF_BUILTIN
[ "$github_accel" = https://gh-proxy.com ] || fail 'built-in accelerator was not saved'
set_github_accel >"$work/menu" <<'EOF_DIRECT'
1
EOF_DIRECT
. "$CRASHDIR/configs/ShellCrash.cfg"
[ -z "$github_accel" ] || fail 'direct did not disable acceleration'

# Changing the source must not turn an old fork installation into upstream.
release_type=master url_id= update_url=$fork
setserver >"$work/menu" <<'EOF_CDN'
1
EOF_CDN
. "$CRASHDIR/configs/ShellCrash.cfg"
[ "$release_type:$url_id" = dev:101 ] || fail 'changing CDN switched off the fork'
get_bin "$work/out" "$archive"
expect_requests 'original https://cdn.jsdelivr.net/gh/HUMANTIEN/ShellCrash@dev/ShellCrash.tar.gz'

cat >"$work/versions" <<EOF_METADATA
meta_v=v1.2.3
bad_v.bogus=unexpected
singboxr_v=\$(touch $work/executed)
touch $work/executed
EOF_METADATA
printf 'GeoIP_v=20261219' >>"$work/versions"
bin_version_load "$work/versions"
[ "$meta_v:$GeoIP_v" = v1.2.3:20261219 ] || fail 'version metadata was not read'
[ -z "$singboxr_v" ] && [ ! -e "$work/executed" ] || fail 'executed downloaded metadata'
printf 'GitHub acceleration download and menu tests passed\n'
