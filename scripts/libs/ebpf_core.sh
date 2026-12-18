# Recognize an exact tag from mihomo -v or the Go build settings.
ebpf_core_has_tag() {
    LC_ALL=C awk -v source="$1" '
        (source == "version" && sub(/^Use tags:[[:blank:]]*/, "")) ||
        (source == "build" && sub(/^\t?build\t-tags=/, "")) {
            sub(/^"/, "")
            sub(/"$/, "")
            count = split($0, tags, /[[:blank:],]+/)
            for (i = 1; i <= count; i++) {
                if (tags[i] == "with_ebpf") {
                    found = 1
                    exit
                }
            }
        }
        END { exit !found }
    '
}

ebpf_core_supported() (
    version=$("$1" -v 2>/dev/null) || return 1
    printf '%s\n' "$version" | grep -qE '^Mihomo Meta [^[:space:]]+ (linux|android) ' || return 1
    if [ -n "${2:-}" ]; then
        printf '%s\n' "$version" | LC_ALL=C awk -v arch="$2" '$1 == "Mihomo" && $2 == "Meta" && $4 == "linux" && $5 == arch { found = 1 } END { exit !found }' || return 1
    fi
    printf '%s\n' "$version" | ebpf_core_has_tag version && return 0

    # Upstream can omit with_ebpf from -v even when it is compiled in.
    if command -v go >/dev/null 2>&1 && metadata=$(GOTOOLCHAIN=local go version -m "$1" 2>/dev/null); then
        printf '%s\n' "$metadata" | ebpf_core_has_tag build
    else
        LC_ALL=C strings -a "$1" 2>/dev/null | ebpf_core_has_tag build
    fi
)

ebpf_core_arch() {
    [ "$(uname -s)" = Linux ] || return 1
    case "$(uname -m)" in
        x86_64|amd64) printf '%s\n' amd64 ;;
        aarch64|arm64) printf '%s\n' arm64 ;;
        *) return 1 ;;
    esac
}

ebpf_core_fetch() {
    curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
        --connect-timeout 10 --max-time 240 -o "$1" "$2"
}

ebpf_core_download() (
    if ! arch=$(ebpf_core_arch); then
        logger "缺少 eBPF 专用内核；此架构 ($(uname -m)) 没有自动下载，需手动安装到 $CRASHDIR/CrashCore.ebpf！" 31
        return 1
    fi
    if ! command -v curl >/dev/null || ! command -v gzip >/dev/null || ! command -v sha256sum >/dev/null; then
        logger "缺少 eBPF 专用内核；自动下载需要 curl、gzip 和 sha256sum，也可手动安装到 $CRASHDIR/CrashCore.ebpf！" 31
        return 1
    fi

    stage=$(mktemp -d "$CRASHDIR/.ebpf-download.XXXXXX") || {
        logger "无法在 $CRASHDIR 暂存下载的 eBPF 内核！" 31
        return 1
    }
    trap 'rm -rf "$stage"' 0
    asset=CrashCore.ebpf-linux-$arch.gz
    url=https://github.com/HUMANTIEN/ShellCrash/releases/download/ebpf-core-03739401357a/$asset
    logger "正在下载 Mihomo eBPF 内核 (linux/$arch)…" 33
    if ! ebpf_core_fetch "$stage/$asset.sha256" "$url.sha256" || ! ebpf_core_fetch "$stage/$asset" "$url"; then
        logger "eBPF 内核下载失败 (linux/$arch)，请检查网络或手动安装到 $CRASHDIR/CrashCore.ebpf！" 31
        return 1
    fi
    if ! (
        cd "$stage" &&
        LC_ALL=C awk -v file="$asset" '
            NR == 1 && NF == 2 && length($1) == 64 && $1 ~ /^[0-9a-f]+$/ &&
                ($2 == file || $2 == "*" file) { valid = 1 }
            END { exit !(NR == 1 && valid) }
        ' "$asset.sha256" &&
        sha256sum -c "$asset.sha256"
    ); then
        logger 'eBPF 内核 SHA-256 校验失败，未安装下载文件！' 31
        return 1
    fi
    if ! gzip -dc "$stage/$asset" >"$stage/CrashCore.ebpf" || ! chmod 755 "$stage/CrashCore.ebpf" ||
        ! ebpf_core_supported "$stage/CrashCore.ebpf" "$arch"; then
        logger "下载的 eBPF 内核无法运行或无法确认架构和 with_ebpf 标签 (linux/$arch)！" 31
        return 1
    fi
    if ! mv -nT "$stage/CrashCore.ebpf" "$CRASHDIR/CrashCore.ebpf"; then
        logger "无法保存 eBPF 内核到 $CRASHDIR/CrashCore.ebpf！" 31
        return 1
    fi
)

ebpf_core_install() (
    if [ "$crashcore" != "meta" ]; then
        logger 'eBPF 模式需要先选择 Meta 内核！' 31
        return 1
    fi
    if [ ! -e "$CRASHDIR/CrashCore.ebpf" ] && [ ! -L "$CRASHDIR/CrashCore.ebpf" ]; then
        ebpf_core_download || return 1
    fi
    if [ ! -f "$CRASHDIR/CrashCore.ebpf" ] || [ ! -s "$CRASHDIR/CrashCore.ebpf" ]; then
        logger "eBPF 专用内核 $CRASHDIR/CrashCore.ebpf 不是有效的文件，请检查后重试！" 31
        return 1
    fi

    if ! stage=$(mktemp -d "$TMPDIR/.ebpf-core.XXXXXX"); then
        logger "无法在 $TMPDIR 暂存 eBPF 内核！" 31
        return 1
    fi
    trap 'rm -rf "$stage"' 0
    if ! cp "$CRASHDIR"/CrashCore.ebpf "$stage"/CrashCore || ! chmod 755 "$stage"/CrashCore; then
        logger "无法复制 eBPF 内核到 $TMPDIR！" 31
        return 1
    fi
    if ! ebpf_core_supported "$stage"/CrashCore; then
        logger 'eBPF 专用内核无法运行或无法确认 with_ebpf 构建标签；请检查设备架构、内核版本及 strings 命令！' 31
        return 1
    fi

    # Replace the runtime path, not the target of a normal core cache symlink.
    # Mark it so switching away cannot reuse the eBPF copy as the normal core.
    if ! touch "$TMPDIR"/.ebpf-core-installed || ! mv -fT "$stage"/CrashCore "$TMPDIR"/CrashCore; then
        logger "无法安装 eBPF 内核到 $TMPDIR/CrashCore！" 31
        return 1
    fi
)
