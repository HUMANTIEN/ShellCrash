#!/bin/sh
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

. "$repo/scripts/libs/ebpf_core.sh"
. "$repo/scripts/libs/ebpf_dependencies.sh"

# The fake PATH contains no real package manager, module loader or userspace tools.
TEST_GREP=$(command -v grep)
TEST_GZIP=$(command -v gzip)
TEST_MKDIR=$(command -v mkdir)
TEST_CP=$(command -v cp)
TEST_AWK=$(command -v awk)
TEST_SHA256SUM=$(command -v sha256sum)
TEST_ROOT="$work/firmware"
export TEST_ROOT TEST_ARCH TEST_FAILURE TEST_GREP TEST_GZIP TEST_MKDIR TEST_CP TEST_AWK TEST_SHA256SUM
TEST_ROOT_BIN="$TEST_ROOT/bin"
CRASHDIR="$work/crash"

cat >"$work/fixture" <<'EOF'
#!/bin/sh
case "${0##*/}" in
    grep) exec "$TEST_GREP" "$@" ;;
    gzip) exec "$TEST_GZIP" "$@" ;;
    awk) exec "$TEST_AWK" "$@" ;;
    sha256sum) exec "$TEST_SHA256SUM" "$@" ;;
    uname)
        case "$1" in
            -r) echo '6.6.99-test' ;;
            -s) echo Linux ;;
            -m) echo "$TEST_ARCH" ;;
            *) exit 1 ;;
        esac
        ;;
    modprobe)
        printf '%s\n' "$*" >> "$TEST_ROOT/probes"
        [ -e "$TEST_ROOT/available/$1" ] || exit 1
        [ "$TEST_FAILURE" = module ] || "$TEST_MKDIR" -p "$TEST_ROOT/sys/module/$1"
        ;;
    apk|opkg)
        case "$1" in --simulate|--noaction) exit 0 ;; esac
        printf '%s %s\n' "${0##*/}" "$*" >> "$TEST_ROOT/transactions"
        case "$1" in
            --version)
                case "${0##*/}" in
                    apk) echo 'apk-tools 2.14.0, compiled for aarch64.' ;;
                    opkg) echo 'opkg version 2024.10.18~abcdef' ;;
                esac
                ;;
            update) [ "$TEST_FAILURE" != update ] ;;
            add|install)
                [ "$TEST_FAILURE" != install ] || exit 1
                shift
                for package do
                    case "$package" in
                        ip-tiny) "$TEST_CP" "$TEST_ROOT/bin/uname" "$TEST_ROOT/bin/ip" ;;
                        binutils) "$TEST_CP" "$TEST_ROOT/bin/uname" "$TEST_ROOT/bin/strings" ;;
                        curl) "$TEST_CP" "$TEST_ROOT/bin/uname" "$TEST_ROOT/bin/curl" ;;
                        ca-bundle) echo 'test CA bundle' > "$TEST_ROOT/etc/ssl/certs/ca-certificates.crt" ;;
                        kmod-sched-core) : > "$TEST_ROOT/available/sch_ingress" ;;
                        kmod-sched-bpf) : > "$TEST_ROOT/available/cls_bpf" ;;
                        kmod-veth) : > "$TEST_ROOT/available/veth" ;;
                        *) exit 1 ;;
                    esac || exit 1
                done
                ;;
            *) exit 1 ;;
        esac
        ;;
    *) exit 0 ;;
esac
EOF
chmod +x "$work/fixture"

logger() { printf '%s\n' "$1" >> "$TEST_ROOT/log"; }

commands() {
    for name do cp "$work/fixture" "$TEST_ROOT_BIN/$name"; done
}

fixture() {
    rm -rf "$TEST_ROOT" "$CRASHDIR"
    mkdir -p "$TEST_ROOT_BIN" "$TEST_ROOT/etc/ssl/certs" "$TEST_ROOT/sys/module" \
        "$TEST_ROOT/lib/modules/6.6.99-test" "$TEST_ROOT/lib/apk/db" "$TEST_ROOT/usr/lib/opkg" \
        "$TEST_ROOT/available" "$TEST_ROOT/proc" "$CRASHDIR"
    : > "$TEST_ROOT/etc/openwrt_release"
    : > "$TEST_ROOT/transactions"
    : > "$TEST_ROOT/probes"
    mkdir -p "$CRASHDIR/libs"
    cp "$repo/scripts/libs/openwrt_packages.sh" "$CRASHDIR/libs/"
    echo 'manual core' > "$CRASHDIR/CrashCore.ebpf"
    commands grep gzip uname apk opkg modprobe awk sha256sum
    firewall_area=2
    ebpf_local_plane=cgroup
    TEST_ARCH=aarch64
    TEST_FAILURE=
}

prepare() { PATH="$TEST_ROOT_BIN" ebpf_dependencies_prepare "$TEST_ROOT"; }
fail_prepare() {
    if prepare; then echo 'unexpected successful OpenWrt preparation' >&2; exit 1; fi
}
expect_transactions() {
    actual=$(cat "$TEST_ROOT/transactions")
    if [ "$actual" != "$1" ]; then
        printf 'expected package commands:\n%s\nactual package commands:\n%s\n' "$1" "$actual" >&2
        exit 1
    fi
}

# Neither package manager nor a module probe may run on other Linux systems.
fixture
rm "$TEST_ROOT/etc/openwrt_release" "$CRASHDIR/CrashCore.ebpf"
: > "$TEST_ROOT/lib/apk/db/installed"
firewall_area=3
prepare
expect_transactions ''
[ ! -s "$TEST_ROOT/probes" ]

# Manual core, working hybrid dependencies: no package metadata traffic, even
# without a native database. Go avoids binutils and loaded modules bypass modprobe.
fixture
commands ip go
firewall_area=3
mkdir "$TEST_ROOT/sys/module/sch_ingress" "$TEST_ROOT/sys/module/cls_bpf" "$TEST_ROOT/sys/module/veth"
prepare
expect_transactions ''
[ ! -s "$TEST_ROOT/probes" ]

# Built-ins may be absent from sysfs; another dependency can be loadable but not
# loaded. Hybrid still requires TC even when the local plane is cgroup.
fixture
commands ip strings
firewall_area=3
printf '%s\n' 'kernel/net/sched/sch_ingress.ko' > "$TEST_ROOT/lib/modules/6.6.99-test/modules.builtin"
printf '%s\n' '# CONFIG_VETH is not set' 'CONFIG_NET_CLS_BPF=y' | gzip -c > "$TEST_ROOT/proc/config.gz"
: > "$TEST_ROOT/available/veth"
prepare
expect_transactions ''
[ "$(cat "$TEST_ROOT/probes")" = veth ]

# Prefer APK when both native databases exist, even with an old apk-tools version.
# Existing ip, strings and cls_bpf are untouched. Installs only missing hybrid modules
# and loads them before succeeding.
fixture
commands ip strings
firewall_area=3
mkdir "$TEST_ROOT/sys/module/cls_bpf"
: > "$TEST_ROOT/lib/apk/db/installed"
: > "$TEST_ROOT/usr/lib/opkg/status"
printf '%s\n' 'ID=alpine' > "$TEST_ROOT/etc/os-release"
prepare
expect_transactions 'apk --version
apk update
apk add kmod-sched-core kmod-veth'
grep -Fq 'apk-tools 2.14.0' "$TEST_ROOT/log"
[ -d "$TEST_ROOT/sys/module/sch_ingress" ]
[ -d "$TEST_ROOT/sys/module/veth" ]

# A command or a database alone is not native. Cgroup-only needs no TC or veth.
# A plain wget is not the HTTPS-only core downloader; install curl and trust.
fixture
commands wget
rm "$CRASHDIR/CrashCore.ebpf"
: > "$TEST_ROOT/usr/lib/opkg/status"
prepare
expect_transactions 'opkg --version
opkg update
opkg install ip-tiny binutils ca-bundle curl'
grep -Fq 'opkg version 2024.10.18~abcdef' "$TEST_ROOT/log"
[ ! -s "$TEST_ROOT/probes" ]
prepare
expect_transactions 'opkg --version
opkg update
opkg install ip-tiny binutils ca-bundle curl'

# A verified stale managed binary requires the same HTTPS dependencies as a
# first install. Current and modified binaries must not trigger an upgrade.
fixture
commands ip strings
: > "$TEST_ROOT/lib/apk/db/installed"
checksum=$(ebpf_core_digest "$CRASHDIR/CrashCore.ebpf")
printf '%s %s\n' ebpf-core-03739401357a "$checksum" > "$CRASHDIR/.ebpf-core-release"
prepare
expect_transactions 'apk --version
apk update
apk add ca-bundle curl'

fixture
commands ip strings
: > "$TEST_ROOT/lib/apk/db/installed"
printf '%s %s\n' "$EBPF_CORE_RELEASE" "$checksum" > "$CRASHDIR/.ebpf-core-release"
prepare
expect_transactions ''
printf '%s %s\n' ebpf-core-03739401357a "$checksum" > "$CRASHDIR/.ebpf-core-release"
echo 'modified' >> "$CRASHDIR/CrashCore.ebpf"
prepare
expect_transactions ''

# A stale APK database with no command must not hide a usable opkg installation.
# Local TC uses sched modules but not veth; existing download tools are sufficient.
fixture
commands ip go curl
rm "$CRASHDIR/CrashCore.ebpf" "$TEST_ROOT_BIN/apk"
echo 'already installed' > "$TEST_ROOT/etc/ssl/certs/ca-certificates.crt"
: > "$TEST_ROOT/lib/apk/db/installed"
: > "$TEST_ROOT/usr/lib/opkg/status"
ebpf_local_plane=tc
prepare
expect_transactions 'opkg --version
opkg update
opkg install kmod-sched-core kmod-sched-bpf'

fixture
TEST_ARCH=mips
rm "$CRASHDIR/CrashCore.ebpf"
: > "$TEST_ROOT/lib/apk/db/installed"
fail_prepare
expect_transactions ''
grep -Fq "$CRASHDIR/CrashCore.ebpf" "$TEST_ROOT/log"

# No native database: don't run unrelated host package managers.
fixture
fail_prepare
expect_transactions ''
grep -Fq 'ip-tiny binutils' "$TEST_ROOT/log"

fixture
: > "$TEST_ROOT/lib/apk/db/installed"
TEST_FAILURE=update
fail_prepare
expect_transactions 'apk --version
apk update'

: > "$TEST_ROOT/transactions"
TEST_FAILURE=install
fail_prepare
expect_transactions 'apk --version
apk update
apk add ip-tiny binutils'

# Package success is not proof of an available module (e.g. blacklist).
fixture
commands ip strings
: > "$TEST_ROOT/lib/apk/db/installed"
TEST_FAILURE=module
ebpf_local_plane=tc
fail_prepare
expect_transactions 'apk --version
apk update
apk add kmod-sched-core kmod-sched-bpf'
grep -Fq '当前无法使用：kmod-sched-core' "$TEST_ROOT/log"

echo 'eBPF OpenWrt dependency tests passed'
