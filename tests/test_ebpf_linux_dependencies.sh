#!/bin/sh
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

. "$repo/scripts/libs/ebpf_core.sh"
. "$repo/scripts/libs/ebpf_dependencies.sh"

T="$work/host"
TEST_TOOLS="$work/bin"
CRASHDIR="$work/core"
TEST_AWK=$(command -v awk)
TEST_CAT=$(command -v cat)
TEST_CP=$(command -v cp)
TEST_GREP=$(command -v grep)
TEST_MKDIR=$(command -v mkdir)
TEST_MKTEMP=$(command -v mktemp)
TEST_RM=$(command -v rm)
release=6.8.0-51-generic
base=linux-modules-$release
extra=linux-modules-extra-$release
export T release TEST_TOOLS TEST_AWK TEST_CAT TEST_CP TEST_GREP TEST_MKDIR TEST_MKTEMP TEST_RM TEST_FAILURE TEST_UID

cat > "$work/fixture" <<'EOF'
#!/bin/sh
set -eu
cmd=${0##*/}
install() {
    [ "$TEST_FAILURE" != install ] || return 1
    [ "$TEST_FAILURE" != no_effect ] || return 0
    for package do
        case "$package" in
            iproute2) "$TEST_CP" "$TEST_TOOLS/uname" "$T/bin/ip" ;;
            binutils) "$TEST_CP" "$TEST_TOOLS/uname" "$T/bin/strings" ;;
            curl|gzip) "$TEST_CP" "$TEST_TOOLS/uname" "$T/bin/$package" ;;
            coreutils) "$TEST_CP" "$TEST_TOOLS/uname" "$T/bin/sha256sum" ;;
            ca-certificates|ca-certificates-bundle) echo trusted > "$T/etc/ssl/certs/ca-certificates.crt" ;;
            *.deb)
                name=${package##*/}; name=${name%%_*}
                : > "$T/installed/$name"
                while IFS= read -r path; do
                    case "$path" in
                        "./usr/lib/modules/$release/"*|"./lib/modules/$release/"*)
                            mod=${path##*/}; mod=${mod%%.ko*}
                            : > "$T/available/$mod"
                            ;;
                    esac
                done < "$package"
                ;;
            *) return 1 ;;
        esac
    done
}
case "$cmd" in
    awk) exec "$TEST_AWK" "$@" ;;
    grep) exec "$TEST_GREP" "$@" ;;
    mktemp) exec "$TEST_MKTEMP" "$@" ;;
    rm) exec "$TEST_RM" "$@" ;;
    id) echo "$TEST_UID" ;;
    uname)
        case "$1" in
            -s) echo Linux ;;
            -r) echo "$release" ;;
            -m) echo x86_64 ;;
            *) exit 1 ;;
        esac
        ;;
    modprobe)
        echo "$1" >> "$T/probes"
        [ -f "$T/available/$1" ] || exit 1
        [ "$TEST_FAILURE" = module ] || "$TEST_MKDIR" "$T/sys/module/$1"
        ;;
    modinfo) [ -f "$T/available/$2" ] ;;
    dpkg-query) [ -f "$T/installed/$3" ] && echo installed ;;
    apt-cache)
        printf 'apt-cache %s\n' "$*" >> "$T/commands"
        [ -f "$T/repo/$2" ]
        ;;
    dpkg-deb) exec "$TEST_CAT" "$2" ;;
    apt-get|apk)
        action=
        simulate=0
        while [ "$#" -gt 0 ]; do
            case "$1" in
                -s|--simulate) simulate=1; shift ;;
                -o) shift 2 ;;
                -y|--no-install-recommends|--no-upgrade|--no-remove) shift ;;
                update|download|install|add) action=$1; shift; break ;;
                *) exit 1 ;;
            esac
        done
        {
            printf '%s %s' "$cmd" "$action"
            [ "$simulate" = 0 ] || printf ' (simulate)'
            for package do printf ' %s' "${package##*/}"; done
            printf '\n'
        } >> "$T/commands"
        case "$action" in
            update) [ "$TEST_FAILURE" != update ] ;;
            download)
                [ "$TEST_FAILURE" != download ] || exit 1
                "$TEST_CP" "$T/repo/$1" "${1}_1_amd64.deb"
                ;;
            add|install)
                if [ "$simulate" = 1 ]; then
                    [ "$TEST_FAILURE" != plan ] || exit 1
                    if [ "$TEST_FAILURE" = unsafe ]; then
                        if [ "$cmd" = apk ]; then
                            echo '(1/1) Upgrading linux-lts (1 -> 2)'
                        else
                            echo 'Inst linux-image-generic (2 Ubuntu:24.04/noble [amd64])'
                        fi
                    else
                        for package do
                            case "$package" in
                                *.deb) name=${package##*/}; echo "Inst ${name%%_*} (1 local-deb [amd64])" ;;
                            esac
                        done
                    fi
                else
                    install "$@"
                fi
                ;;
            *) exit 1 ;;
        esac
        ;;
    ip|strings|go|curl|gzip|sha256sum) exit 0 ;;
    *) exit 1 ;;
esac
EOF
chmod +x "$work/fixture"
mkdir "$TEST_TOOLS"
for name in awk grep mktemp rm id uname modprobe modinfo apt-cache apt-get dpkg-query dpkg-deb apk; do
    cp "$work/fixture" "$TEST_TOOLS/$name"
done

commands() { for cmd do cp "$work/fixture" "$T/bin/$cmd"; done; }
logger() { printf '%s\n' "$1" >> "$T/log"; }

fixture() {
    rm -rf "$T" "$CRASHDIR"
    mkdir -p "$T/bin" "$T/etc/ssl/certs" "$T/lib/modules/$release" "$T/proc/self" \
        "$T/repo" "$T/available" "$T/installed" "$T/sys/module" "$CRASHDIR"
    printf '\n%s\n' 'CapEff: 0000008000011000' > "$T/proc/self/status"
    printf 'ID=%s\n' "$1" > "$T/etc/os-release"
    : > "$T/commands"
    : > "$T/probes"
    : > "$T/log"
    echo 'manual core' > "$CRASHDIR/CrashCore.ebpf"
    firewall_area=2
    ebpf_local_plane=cgroup
    TEST_FAILURE=
    TEST_UID=0
}

prepare() { PATH="$T/bin:$TEST_TOOLS" ebpf_dependencies_prepare "$T"; }
fail_prepare() {
    if prepare; then echo 'unexpected successful Linux dependency preparation' >&2; exit 1; fi
}
expect_commands() {
    actual=$(cat "$T/commands")
    if [ "$actual" != "$1" ]; then
        printf 'expected commands:\n%s\nactual commands:\n%s\n' "$1" "$actual" >&2
        exit 1
    fi
}

# Ignore ID_LIKE and never execute os-release content; unknown IDs keep manual setup.
fixture other
printf '%s\n' 'ID_LIKE=debian' 'BAD=$(apk upgrade)' >> "$T/etc/os-release"
firewall_area=3
prepare
expect_commands ''
[ ! -s "$T/probes" ]

# Quoted Debian ID (without a final newline). Pure cgroup needs neither ip nor any module.
fixture '"debian"'
printf '%s' 'ID="debian"' > "$T/etc/os-release"
prepare
expect_commands 'apt-get update
apt-get install (simulate) binutils
apt-get install binutils'
[ ! -s "$T/probes" ]
prepare
expect_commands 'apt-get update
apt-get install (simulate) binutils
apt-get install binutils'

# Alpine only installs the missing download prerequisites. BusyBox gzip/checksum
# applets, if already present, suffice as well.
fixture "'alpine'"
commands go gzip
rm "$CRASHDIR/CrashCore.ebpf"
prepare
expect_commands 'apk update
apk add (simulate) ca-certificates-bundle curl coreutils
apk add ca-certificates-bundle curl coreutils'
[ ! -s "$T/probes" ]

fixture debian
commands go curl
rm "$CRASHDIR/CrashCore.ebpf"
echo trust > "$T/etc/ssl/certs/ca-certificates.crt"
prepare
expect_commands 'apt-get update
apt-get install (simulate) gzip coreutils
apt-get install gzip coreutils'

# A host with working hybrid dependencies needs neither downloads nor module loading.
fixture ubuntu
commands ip strings
firewall_area=3
mkdir "$T/sys/module/cls_bpf" "$T/sys/module/veth"
printf '%s\n' kernel/net/sched/sch_ingress.ko > "$T/lib/modules/$release/modules.builtin"
prepare
expect_commands ''
[ ! -s "$T/probes" ]

# Ubuntu TC installs only the archive containing the missing running-kernel module.
fixture ubuntu
commands ip strings
ebpf_local_plane=tc
mkdir "$T/sys/module/sch_ingress"
printf '%s\n' "./usr/lib/modules/$release/kernel/net/sched/cls_bpf.ko.zst" > "$T/repo/$base"
prepare
expect_commands "apt-get update
apt-cache show $base
apt-get download $base
apt-get install (simulate) ${base}_1_amd64.deb
apt-get install ${base}_1_amd64.deb"
[ -d "$T/sys/module/cls_bpf" ]

# Hybrid with cgroup still needs veth and TC. A foreign ABI in the exact-named
# base archive does not count; use the extra archive only for its exact modules.
fixture ubuntu
commands ip strings
firewall_area=3
mkdir "$T/sys/module/sch_ingress"
printf '%s\n' "./lib/modules/${release}-wrong/kernel/net/sched/cls_bpf.ko" > "$T/repo/$base"
printf '%s\n' "./lib/modules/$release/kernel/net/sched/cls_bpf.ko.xz" \
    "./lib/modules/$release/kernel/drivers/net/veth.ko.gz" > "$T/repo/$extra"
prepare
expect_commands "apt-get update
apt-cache show $base
apt-get download $base
apt-cache show $extra
apt-get download $extra
apt-get install (simulate) ${extra}_1_amd64.deb
apt-get install ${extra}_1_amd64.deb"
[ -d "$T/sys/module/cls_bpf" ]
[ -d "$T/sys/module/veth" ]

# An already installed exact module package is not reinstalled. The Debian
# image and Alpine flavor packages are never auto-installed or guessed.
fixture debian
commands ip strings
ebpf_local_plane=tc
mkdir "$T/sys/module/sch_ingress"
: > "$T/installed/$base"
: > "$T/repo/$base"
: > "$T/repo/linux-image-$release"
fail_prepare
expect_commands "apt-get update
apt-cache show $extra"
grep -Fq "$release 无可用的独立模块包：cls_bpf" "$T/log"

fixture alpine
commands ip strings
ebpf_local_plane=tc
mkdir "$T/sys/module/sch_ingress"
fail_prepare
expect_commands ''
grep -Fq "Alpine 当前内核 $release 缺少模块：cls_bpf" "$T/log"

# Non-root, unprivileged container, privileged container without host modules,
# and a host with module load failures all fail instead of changing the kernel.
fixture debian
TEST_UID=1000
fail_prepare
grep -Fq '需要 Linux root 权限' "$T/log"
TEST_UID=0
printf '%s\n' 'CapEff: 0000000000000000' > "$T/proc/self/status"
fail_prepare
grep -Fq 'CAP_NET_ADMIN' "$T/log"
expect_commands ''

fixture ubuntu
ebpf_local_plane=tc
: > "$T/.dockerenv"
fail_prepare
expect_commands ''
[ ! -s "$T/probes" ]
grep -Fq '请在宿主机启用' "$T/log"

fixture ubuntu
ebpf_local_plane=tc
mkdir "$T/sys/module/sch_ingress"
: > "$T/available/cls_bpf"
TEST_FAILURE=module
fail_prepare
expect_commands ''
grep -Fq 'cls_bpf 已存在但无法加载' "$T/log"

# Repository, install, post-install recheck and kernel-upgrade guards.
fixture debian
TEST_FAILURE=update
fail_prepare
expect_commands 'apt-get update'
grep -Fq '更新软件源失败' "$T/log"

fixture alpine
TEST_FAILURE=install
fail_prepare
expect_commands 'apk update
apk add (simulate) binutils
apk add binutils'

fixture debian
TEST_FAILURE=no_effect
fail_prepare
grep -Fq '当前无法使用：binutils' "$T/log"

fixture ubuntu
commands ip strings
ebpf_local_plane=tc
mkdir "$T/sys/module/sch_ingress"
printf '%s\n' "./lib/modules/$release/kernel/net/sched/cls_bpf.ko" > "$T/repo/$base"
TEST_FAILURE=module
fail_prepare
grep -Fq '模块已安装但无法加载：cls_bpf' "$T/log"

fixture ubuntu
commands ip strings
ebpf_local_plane=tc
mkdir "$T/sys/module/sch_ingress"
printf '%s\n' "./lib/modules/$release/kernel/net/sched/cls_bpf.ko" > "$T/repo/$base"
TEST_FAILURE=unsafe
fail_prepare
expect_commands "apt-get update
apt-cache show $base
apt-get download $base
apt-get install (simulate) ${base}_1_amd64.deb"

fixture alpine
TEST_FAILURE=unsafe
fail_prepare
expect_commands 'apk update
apk add (simulate) binutils'

echo 'eBPF Debian/Ubuntu/Alpine dependency tests passed'
