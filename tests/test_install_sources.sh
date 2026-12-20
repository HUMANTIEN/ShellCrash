#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' 0
mkdir -p "$work/bin" "$work/payload" "$work/tmp" "$work/home/.local/share"
export HOME="$work/home" TMPDIR="$work/tmp" USER=root
export work root
fork=https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev
one=https://gh-proxy.com
two=https://ghfast.top
three=https://ghproxy.net
custom="https://raw.githubusercontent.com.example.test/master/branch'quoted"
archive=ShellCrash.tar.gz
export fork one two three archive

# Exercise the actual late init configuration writes without running the installer
# hooks that write to system startup files or user accounts.
sed -n '/^# 旧配置迁移后再保存本次安装的下载源。/,$p' "$root/scripts/init.sh" > "$work/sources.sh"
cat > "$work/payload/init.sh" <<'EOF'
CFG_PATH=$CRASHDIR/configs/ShellCrash.cfg
. "$root/scripts/libs/set_config.sh"
. "$work/sources.sh"
printf 'init\n' >> "$work/events"
EOF
mkdir "$work/payload/libs"
cp "$root/scripts/libs/github_accel.sh" "$work/payload/libs/"
tar -czf "$work/valid.tgz" -C "$work/payload" .
: > "$work/payload/init.sh"
tar -czf "$work/empty-init.tgz" -C "$work/payload" .
# Keep the tar stream intact but remove part of the gzip trailer.
bytes=$(wc -c < "$work/valid.tgz")
dd if="$work/valid.tgz" of="$work/truncated.tgz" bs=1 count="$((bytes - 4))" 2>/dev/null

cat > "$work/bin/respond" <<'EOF'
#!/bin/sh
printf '%s\n' "$2" >> "$work/events"
case "$scenario:$2" in
    combined:"$fork/version") printf '<html>not a version</html>\n' > "$1" ;;
    combined:"$two/$fork/version") printf '1.9.6alpha1-humeism.8\n' > "$1"; exit 18 ;;
    directives:"$fork/version") printf '1.9.6alpha1-humeism.8\ntouch "%s"\n' "$work/ran-version" > "$1" ;;
    combined:"$fork/$archive") cp "$work/truncated.tgz" "$1" ;;
    combined:"$two/$fork/$archive") printf '<html>no package</html>\n' > "$1" ;;
    combined:"$one/$fork/$archive") cp "$work/empty-init.tgz" "$1" ;;
    implicit:*|direct-only:*) exit 28 ;;
    custom-fail:*/"$archive"|remove:*/"$archive"|trusted:"$fork/$archive") exit 28 ;;
    *:*/version) printf '1.9.6alpha1-humeism.8\r\n' > "$1" ;;
    *:*/"$archive") cp "$work/valid.tgz" "$1" ;;
    *) exit 98 ;;
esac
EOF
cat > "$work/bin/curl" <<'EOF'
#!/bin/sh
[ "$1" = -q ] || exit 97
case " $* " in
    *' --proto-redir =https'*' --connect-timeout'*' --speed-time'*' --max-time '*) ;;
    *) exit 97 ;;
esac
case " $* " in *' -k '*|*' --insecure '*) exit 97 ;; esac
while [ "$#" -gt 2 ]; do shift; done
# A 200 is not enough if the HTTP client reports a transfer failure.
printf 200
exec "$work/bin/respond" "$@"
EOF
cat > "$work/bin/wget" <<'EOF'
#!/bin/sh
if [ "$1" = --version ]; then
    [ "$transport" != busybox ] || exit 1
    printf 'GNU Wget 1.21.3\n'
    exit 0
fi
case " $* " in
    *' --max-redirect=0'*' --tries=1'*' --timeout='*' --execute=check_certificate=on '*) ;;
    *) exit 97 ;;
esac
case " $* " in *' --no-check-certificate '*) exit 97 ;; esac
while [ "$#" -gt 2 ]; do shift; done
exec "$work/bin/respond" "$@"
EOF
cat > "$work/bin/timeout" <<'EOF'
#!/bin/sh
[ "$1" = -k ] && [ "$2" -gt 0 ] && [ "$3" -gt 0 ] && [ "$3" -le 120 ] && [ "$4" = wget ] || exit 97
printf 'timeout\n' >> "$work/events"
shift 4
exec "$work/bin/wget" "$@"
EOF
chmod +x "$work/bin/"*

fail() {
    printf 'FAIL (%s / %s): %s\n' "$installer" "$scenario" "$*" >&2
    if [ -f "$work/log" ]; then cat "$work/log" >&2; fi
    exit 1
}
run_installer() (
    export scenario transport
    url=$1 github_accel=$2 GITHUB_ACCEL_AUTO=$3 CRASHDIR=$work/installed release_type=stable
    export url github_accel GITHUB_ACCEL_AUTO CRASHDIR release_type
    rm -rf "$CRASHDIR"
    mkdir -p "$CRASHDIR/configs"
    printf 'url_id=101\ngithub_accel=\047https://previous.example\047\n' > "$CRASHDIR/configs/ShellCrash.cfg"
    cat > "$CRASHDIR/start.sh" <<'EOF'
#!/bin/sh
printf '%s\n' "$1" >> "$work/events"
EOF
    chmod +x "$CRASHDIR/start.sh"
    : > "$work/events"
    # Explicit wrappers prevent the real downloaders from running even if PATH
    # resolution differs between test environments.
    printf '%s\n' "$4" | sh -c '
        curl() { "$work/bin/curl" "$@"; }
        wget() { "$work/bin/wget" "$@"; }
        timeout() { "$work/bin/timeout" "$@"; }
        command() {
            case "$1:$2:$transport" in
                -v:curl:wget|-v:curl:busybox|-v:curl:no-timeout|-v:timeout:no-timeout) return 1 ;;
            esac
            (unset -f command; command "$@")
        }
        . "$1"
    ' sh "$root/$installer" > "$work/log" 2>&1
)
expect_events() {
    actual=$(cat "$work/events")
    [ "$actual" = "$(printf '%s\n' "$@")" ] || fail "unexpected request or mutation order: $actual"
    set -- "$TMPDIR"/shellcrash-install.*
    [ ! -e "$1" ] || fail 'download workspace leaked'
}
expect_config() (
    . "$work/installed/configs/ShellCrash.cfg"
    [ "$update_url" = "$1" ] && [ "$release_type" = "$2" ] && [ "$github_accel" = "$3" ] && [ -z "$url_id" ] || fail 'persisted installation source was not usable'
)

for installer in install.sh install_en.sh; do
    transport=curl
    scenario=direct
    run_installer '' '' '' '1
sc-install-test' || fail 'canonical install failed'
    expect_events "$fork/version" "$fork/$archive" stop init
    expect_config "$fork" dev https://previous.example

    scenario=combined
    run_installer '' "$two///" 1 '1
sc-install-test' || fail 'mirror fallback did not recover'
    expect_events "$fork/version" "$two/$fork/version" "$one/$fork/version" \
        "$fork/$archive" "$two/$fork/$archive" "$one/$fork/$archive" "$three/$fork/$archive" stop init
    expect_config "$fork" dev "$three"

    scenario=directives
    run_installer '' '' 1 '1
sc-install-test' || fail 'invalid multiline version did not fall back'
    expect_events "$fork/version" "$one/$fork/version" "$fork/$archive" stop init
    [ ! -e "$work/ran-version" ] || fail 'version metadata was executed as shell'
    expect_config "$fork" dev https://previous.example

    scenario=invalid
    if run_installer '' 'http://mirror.example' 1 ''; then fail 'invalid accelerator was accepted'; fi
    expect_events

    scenario=trusted
    run_installer '' 'https://mirror.example/gh///' '' '1
sc-install-test' || fail 'trusted explicit accelerator did not recover'
    expect_events "$fork/version" "$fork/$archive" "https://mirror.example/gh/$fork/$archive" stop init
    expect_config "$fork" dev https://mirror.example/gh

    scenario=implicit
    if run_installer '' '' '' ''; then fail 'direct failure was accepted'; fi
    expect_events "$fork/version"
    scenario=direct-only
    if run_installer '' '' 0 ''; then fail 'direct-only failure was accepted'; fi
    expect_events "$fork/version"

    scenario=custom
    run_installer "$custom" "$two" 1 '1
sc-install-test' || fail 'explicit custom source did not survive installation'
    expect_events "$custom/version" "$custom/$archive" stop init
    expect_config "$custom" stable https://previous.example
    scenario=custom-fail
    if run_installer "$custom" "$two" 1 1; then fail 'custom package failure was accepted'; fi
    expect_events "$custom/version" "$custom/$archive"

    scenario=remove
    if run_installer '' '' 0 '2
3
1'; then fail 'reinstall accepted an unavailable package'; fi
    expect_events "$fork/version" "$fork/$archive"
    [ -x "$work/installed/start.sh" ] || fail 'failed download removed old install'

    scenario=direct
    transport=wget
    run_installer '' '' 0 '1
sc-install-test' || fail 'bounded GNU wget install failed'
    expect_events timeout "$fork/version" timeout "$fork/$archive" stop init
    for transport in busybox no-timeout; do
        if run_installer '' '' 0 ''; then fail 'unsafe wget installation was accepted'; fi
        expect_events
    done
done
printf 'Standalone installer source tests passed.\n'
