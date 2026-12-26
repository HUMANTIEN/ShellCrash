# A nonempty value supplied by the caller is a deliberate release pin. Values
# resolved from GitHub are refreshed for each check/update request.
: "${EBPF_CORE_RELEASE:=}"
: "${EBPF_CORE_RELEASE_AUTO:=0}"

# Recognize an exact tag from mihomo -v or the Go build settings.
ebpf_core_has_tag() {
    LC_ALL=C awk -v source="$1" -v tag="${2:-with_ebpf}" '
        (source == "version" && sub(/^Use tags:[[:blank:]]*/, "")) ||
        (source == "build" && sub(/^\t?build\t-tags=/, "")) {
            sub(/^"/, "")
            sub(/"$/, "")
            count = split($0, tags, /[[:blank:],]+/)
            for (i = 1; i <= count; i++) {
                if (tags[i] == tag) {
                    found = 1
                    exit
                }
            }
        }
        END { exit !found }
    '
}

ebpf_core_supported() {
    ebpf_core_read_version "$@" >/dev/null
}

ebpf_core_read_version() (
    version=$("$1" -v 2>/dev/null) || return 1
    printf '%s\n' "$version" | grep -qE '^Mihomo Meta [^[:space:]]+ (linux|android) ' || return 1
    if [ -n "${2:-}" ]; then
        printf '%s\n' "$version" | LC_ALL=C awk -v arch="$2" '$1 == "Mihomo" && $2 == "Meta" && $4 == "linux" && $5 == arch { found = 1 } END { exit !found }' || return 1
    fi
    # Upstream can omit with_ebpf from -v even when it is compiled in.
    if ! printf '%s\n' "$version" | ebpf_core_has_tag version; then
        ebpf_core_build_tag "$1" || return 1
    fi
    printf '%s\n' "$version" | LC_ALL=C awk '$1 == "Mihomo" && $2 == "Meta" && $4 ~ /^(linux|android)$/ { print $3; exit }'
)

ebpf_core_build_tag() (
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

# Verify the release revision, target architecture, DNS-policy capability and
# actual build tag independently before accepting an automatic download.
ebpf_core_release_supported() (
    ebpf_core_resolve_release "$2" || return 1
    version=$("$1" -v 2>/dev/null) || return 1
    printf '%s\n' "$version" | LC_ALL=C awk -v arch="$2" -v revision="HUMANTIEN-Alpha-${EBPF_CORE_RELEASE#ebpf-core-}" '
        $1 == "Mihomo" && $2 == "Meta" && $3 == revision && $4 == "linux" && $5 == arch { found = 1 }
        END { exit !found }
    ' || return 1
    printf '%s\n' "$version" | ebpf_core_has_tag version ebpf_dns_policy &&
        ebpf_core_build_tag "$1"
)

ebpf_core_digest() (
    checksum=$(sha256sum "$1" 2>/dev/null) || return 1
    printf '%s\n' "${checksum%% *}"
)

# Older automatic installs had no ownership marker. Match the exact released
# uncompressed bytes (ebpf-core-03739401357a), never just their version string.
ebpf_core_legacy_digest() {
    case "$1" in
        amd64) printf '%s\n' 1fd23005aedf2e5b18fb3c3482df25290c0c3cb22b58fac201b500af0be0f92a ;;
        arm64) printf '%s\n' 14504f54d870fd5c639c774c07481ed9ae6517bf79d8b625ee52a2246a9b838c ;;
        *) return 1 ;;
    esac
}

ebpf_core_missing() {
    [ ! -e "$CRASHDIR/CrashCore.ebpf" ] && [ ! -L "$CRASHDIR/CrashCore.ebpf" ]
}

# Return the owned stale binary's digest; a missing/invalid marker, manual
# replacement or symlink never grants permission to overwrite the binary.
ebpf_core_upgrade_digest() (
    core="$CRASHDIR/CrashCore.ebpf"
    marker="$CRASHDIR/.ebpf-core-release"
    [ -f "$core" ] && [ ! -L "$core" ] || return 1
    if [ -e "$marker" ] || [ -L "$marker" ]; then
        [ -f "$marker" ] && [ ! -L "$marker" ] || return 1
        expected=$(LC_ALL=C awk -v current="$EBPF_CORE_RELEASE" '
            NR == 1 && NF == 2 && $1 != current &&
                $1 ~ /^ebpf-core-[0-9a-f]+$/ && length($1) >= 17 && length($1) <= 50 &&
                length($2) == 64 && $2 ~ /^[0-9a-f]+$/ { digest = $2 }
            END { if (NR == 1 && digest != "") print digest; else exit 1 }
        ' "$marker") || return 1
    else
        arch=$(ebpf_core_arch) || return 1
        expected=$(ebpf_core_legacy_digest "$arch") || return 1
    fi
    digest=$(ebpf_core_digest "$core") || return 1
    [ "$digest" = "$expected" ] || return 1
    printf '%s\n' "$digest"
)

ebpf_core_needs_download() {
    ebpf_core_missing || ebpf_core_upgrade_digest >/dev/null
}

# Latest releases are selected from GitHub's ordered release list. The asset
# checksum is always downloaded from the selected release and verified before
# installation; no digest table is needed here.
ebpf_core_latest_release() (
    arch=${1:-$(ebpf_core_arch)} || return 1
    asset=CrashCore.ebpf-linux-$arch.gz
    api=https://api.github.com/repos/HUMANTIEN/ShellCrash/releases?per_page=100
    stage=$(mktemp "${TMPDIR:-/tmp}/.ebpf-release-query.XXXXXX") || return 1
    trap 'rm -f "$stage"' 0
    command -v curl >/dev/null 2>&1 || return 1
    fetch_url=$api
    if command -v github_accel_url >/dev/null 2>&1 && mirror=$(github_accel_url "$api"); then
        fetch_url=$mirror
    fi
    if ! curl -q --globoff --fail --silent --location \
        --proto '=https' --proto-redir '=https' --connect-timeout 8 --max-time 20 \
        -o "$stage" "$fetch_url"; then
        [ "$fetch_url" != "$api" ] || return 1
        curl -q --globoff --fail --silent --location \
            --proto '=https' --proto-redir '=https' --connect-timeout 8 --max-time 20 \
            -o "$stage" "$api" || return 1
        fetch_url=$api
    fi
    # Parse JSON structurally: only direct release fields and names in its own
    # assets array are candidates. Nested metadata and quoted body text cannot
    # supply a tag, a release flag, or a missing asset.
    parse_latest_release() { LC_ALL=C awk -v asset="$asset" '
        function ws() { while (substr(json, pos, 1) ~ /^[[:space:]]$/) pos++ }
        function string(    c, out, hex, j, number) {
            if (substr(json, pos++, 1) != "\"") exit 1
            out = ""
            while (pos <= length(json)) {
                c = substr(json, pos++, 1)
                if (c == "\"") return out
                if (c ~ /[[:cntrl:]]/) exit 1
                if (c == "\\") {
                    c = substr(json, pos++, 1)
                    if (c == "u") {
                        hex = substr(json, pos, 4)
                        if (length(hex) != 4 || hex ~ /[^0-9a-fA-F]/) exit 1
                        pos += 4; number = 0
                        for (j = 1; j <= 4; j++) number = number * 16 + index("0123456789abcdef", tolower(substr(hex, j, 1))) - 1
                        c = number >= 32 && number < 127 ? sprintf("%c", number) : "?"
                    } else if (c ~ /^[bfnrt]$/) c = " "
                    else if (c != "\"" && c != "\\" && c != "/") exit 1
                }
                out = out c
            }
            exit 1
        }
        function value(scope,    c, key, child, type, text, token, seen) {
            ws(); c = substr(json, pos, 1)
            if ((scope == "release" || scope == "asset") && c != "{") exit 1
            if ((scope == "releases" || scope == "assets") && c != "[") exit 1
            if (c == "{") {
                pos++; ws()
                if (substr(json, pos, 1) != "}") {
                    while (1) {
                        ws(); key = string()
                        if (seen[key]++) exit 1
                        ws(); if (substr(json, pos++, 1) != ":") exit 1
                        child = scope == "release" && key == "assets" ? "assets" : ""
                        type = value(child); text = scalar
                        if (scope == "release") {
                            if (key == "tag_name") { if (type != "string") exit 1; tag = text }
                            if (key == "draft") draft = type == "boolean" && text == "false"
                            if (key == "prerelease") prerelease = type == "boolean" && text == "false"
                        } else if (scope == "asset" && key == "name" && type == "string") {
                            if (text == asset) binary = 1
                            if (text == asset ".sha256") checksum = 1
                        }
                        ws(); c = substr(json, pos++, 1)
                        if (c == "}") break
                        if (c != ",") exit 1
                    }
                } else pos++
                return "object"
            }
            if (c == "[") {
                pos++; ws()
                if (substr(json, pos, 1) != "]") {
                    while (1) {
                        child = scope == "releases" ? "release" : (scope == "assets" ? "asset" : "")
                        if (scope == "releases") { tag = ""; draft = prerelease = binary = checksum = 0 }
                        value(child)
                        if (scope == "releases" && result == "" && tag ~ /^ebpf-core-[0-9a-f]+$/ && length(tag) >= 17 && length(tag) <= 50 && draft && prerelease && binary && checksum) result = tag
                        ws(); c = substr(json, pos++, 1)
                        if (c == "]") break
                        if (c != ",") exit 1
                    }
                } else pos++
                return "array"
            }
            if (c == "\"") { scalar = string(); return "string" }
            token = substr(json, pos)
            if (!match(token, /^(true|false|null|-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?)/)) exit 1
            scalar = substr(token, 1, RLENGTH); pos += RLENGTH
            return scalar == "true" || scalar == "false" ? "boolean" : "literal"
        }
        { json = json $0 "\n" }
        END {
            pos = 1; value("releases"); ws()
            if (pos <= length(json) || result == "") exit 1
            print result
        }
    ' "$stage"
    }
    release=$(parse_latest_release) || {
        [ "$fetch_url" = "$api" ] && return 1
        curl -q --globoff --fail --silent --location \
            --proto '=https' --proto-redir '=https' --connect-timeout 8 --max-time 20 \
            -o "$stage" "$api" || return 1
        release=$(parse_latest_release) || return 1
    }
    printf '%s\n' "$release"
)

ebpf_core_resolve_release() {
    if [ "${EBPF_CORE_RELEASE_AUTO:-0}" = 1 ] || [ -z "${EBPF_CORE_RELEASE:-}" ]; then
        EBPF_CORE_RELEASE_AUTO=1
        EBPF_CORE_RELEASE=$(ebpf_core_latest_release "${1:-$(ebpf_core_arch)}") || {
            EBPF_CORE_RELEASE=
            return 1
        }
    fi
    printf '%s\n' "$EBPF_CORE_RELEASE" | LC_ALL=C awk '
        NR == 1 && $0 ~ /^ebpf-core-[0-9a-f]+$/ && length($0) >= 17 && length($0) <= 50 { valid = 1 }
        END { exit !(NR == 1 && valid) }
    '
}

ebpf_core_fetch() (
    set -- --globoff --fail --location --proto '=https' --proto-redir '=https' \
        --connect-timeout 8 --speed-limit 1024 --speed-time 10 --max-time "$3" -o "$1" -- "$2"
    if [ ! -t 0 ] || [ ! -t 2 ]; then
        curl -q --silent "$@" 2>/dev/null
        return $?
    fi

    # Forward only the native progress bar, never curl's URL/host diagnostics.
    # Keep the exit status even though the meter is passed through a pipe.
    {
        rc=0
        LC_ALL=C curl -q --progress-bar "$@" 2>&1 || rc=$?
        printf '\rcurl_exit=%d\r' "$rc"
    } | LC_ALL=C awk '
        BEGIN { RS = "\r"; rc = 1 }
        /^curl_exit=[0-9]+$/ { rc = substr($0, 11) + 0; next }
        {
            sub(/\n.*/, "")
            if (/^[# ]*[0-9]+[.][0-9]+% *$/ || /^ *[#=O-][#=O -]*$/) {
                printf "\r%s", $0
                fflush()
                shown = 1
            }
        }
        END { if (shown) print ""; exit rc }
    ' >&2
)

ebpf_core_fetch_phase() (
    logger "正在下载 Mihomo eBPF $3…" 33 off
    if ebpf_core_fetch "$1" "$2" "$4"; then
        return 0
    else
        rc=$?
    fi
    case "$rc" in
        28) reason='连接超时、传输停滞或超过总时限' ;;
        5|6) reason='DNS 解析失败' ;;
        7) reason='无法建立连接' ;;
        22) reason='服务器拒绝请求或文件不可用' ;;
        35|60|77) reason='TLS 连接或证书校验失败' ;;
        *) reason='传输失败' ;;
    esac
    logger "eBPF $3下载失败：$reason (curl $rc)。" 33 off
    return 1
)

ebpf_core_download() (
    . "$CRASHDIR/libs/github_accel.sh" || return 1
    if ! arch=$(ebpf_core_arch); then
        logger "缺少 eBPF 专用内核；此架构 ($(uname -m)) 没有自动下载，需手动安装到 $CRASHDIR/CrashCore.ebpf！" 31
        return 1
    fi
    if ! ebpf_core_resolve_release "$arch"; then
        logger '无法查询 GitHub 最新 eBPF 核心；未替换现有核心，请检查网络或加速设置！' 31
        return 1
    fi
    # Freeze the selected tag for this download and its binary validation.
    EBPF_CORE_RELEASE_AUTO=0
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
    url=https://github.com/HUMANTIEN/ShellCrash/releases/download/$EBPF_CORE_RELEASE/$asset
    logger "正在准备 Mihomo eBPF 内核 (linux/$arch)…" 33 off
    mirror_ok=0
    if mirror_url=$(github_accel_url "$url"); then
        mirror_checksum=$mirror_url.sha256
        if ebpf_core_fetch_phase "$stage/$asset.sha256" "$mirror_checksum" '校验文件（GitHub 加速源）' 15 &&
            ebpf_core_fetch_phase "$stage/$asset" "$mirror_url" '内核包（GitHub 加速源）' 90 &&
            (cd "$stage" && LC_ALL=C awk -v file="$asset" 'NR == 1 && NF == 2 && length($1) == 64 && $1 ~ /^[0-9a-f]+$/ && ($2 == file || $2 == "*" file) { valid = 1 } END { exit !(NR == 1 && valid) }' "$asset.sha256" && sha256sum -c "$asset.sha256" >/dev/null 2>&1); then
            mirror_ok=1
        else
            logger 'GitHub 加速源下载或 SHA-256 校验失败，改用 GitHub 直连。' 33 off
        fi
    fi
    if [ "$mirror_ok" = 0 ]; then
        if ! ebpf_core_fetch_phase "$stage/$asset.sha256" "$url.sha256" '校验文件（GitHub 直连）' 15 ||
            ! ebpf_core_fetch_phase "$stage/$asset" "$url" '内核包（GitHub 直连）' 90; then
            logger "eBPF 内核下载失败 (linux/$arch)，请检查网络或 GitHub 加速设置，也可手动安装到 $CRASHDIR/CrashCore.ebpf！" 31
            return 1
        fi
        logger '正在校验 GitHub 直连内核包的 SHA-256…' 33 off
        if ! (
            cd "$stage" &&
            LC_ALL=C awk -v file="$asset" '
                NR == 1 && NF == 2 && length($1) == 64 && $1 ~ /^[0-9a-f]+$/ &&
                    ($2 == file || $2 == "*" file) { valid = 1 }
                END { exit !(NR == 1 && valid) }
            ' "$asset.sha256" &&
            sha256sum -c "$asset.sha256" >/dev/null 2>&1
        ); then
            logger 'eBPF 内核 SHA-256 校验失败，未安装下载文件！' 31
            return 1
        fi
    fi
    logger '正在解压并检查 eBPF 内核版本和构建标签…' 33 off
    if ! gzip -dc "$stage/$asset" >"$stage/CrashCore.ebpf" || ! chmod 755 "$stage/CrashCore.ebpf" ||
        ! ebpf_core_release_supported "$stage/CrashCore.ebpf" "$arch"; then
        logger "下载的 eBPF 内核无法运行或无法确认架构、发布版本和 with_ebpf/ebpf_dns_policy 标签 (linux/$arch)！" 31
        return 1
    fi
    if ! digest=$(ebpf_core_digest "$stage/CrashCore.ebpf") ||
        ! printf '%s %s\n' "$EBPF_CORE_RELEASE" "$digest" >"$stage/.ebpf-core-release" ||
        [ -d "$CRASHDIR/.ebpf-core-release" ]; then
        logger '无法记录自动安装的 eBPF 内核 SHA-256 和发布版本！' 31
        return 1
    fi

    # Recheck ownership after downloading: never replace a core the user
    # supplied while the release was being fetched. Rename only after all
    # checks, from the same filesystem so the executable is replaced atomically.
    if [ -n "${1:-}" ]; then
        if [ "$(ebpf_core_upgrade_digest)" != "$1" ] ||
            ! mv -fT "$stage/CrashCore.ebpf" "$CRASHDIR/CrashCore.ebpf"; then
            logger "无法升级 eBPF 内核，现有内核已变更或无法替换：$CRASHDIR/CrashCore.ebpf！" 31
            return 1
        fi
    elif ! mv -nT "$stage/CrashCore.ebpf" "$CRASHDIR/CrashCore.ebpf" || [ -e "$stage/CrashCore.ebpf" ]; then
        logger "无法保存 eBPF 内核到 $CRASHDIR/CrashCore.ebpf！" 31
        return 1
    fi
    # A missing or stale marker after an interruption cannot claim the new
    # binary. Future starts will conservatively treat it as manually supplied.
    if ! mv -fT "$stage/.ebpf-core-release" "$CRASHDIR/.ebpf-core-release"; then
        logger '无法保存自动安装的 eBPF 内核发布版本记录！' 31
        return 1
    fi
    logger "Mihomo eBPF 内核已准备就绪 (linux/$arch)。" 32 off
    return 0
)

# Prepare the dedicated core without changing the selected profile or runtime.
# Startup defers local execution validation to the staged executable it will use.
ebpf_core_prepare() (
    core="$CRASHDIR/CrashCore.ebpf"
    if ! ebpf_core_resolve_release "$(ebpf_core_arch)"; then
        if [ "${1:-}" != --update ] && [ -f "$core" ] && ebpf_core_installed_version >/dev/null; then
            logger '无法查询 GitHub 最新 eBPF 核心；保留当前核心，稍后可重试。' 33
            return 0
        fi
        logger '无法查询 GitHub 最新 eBPF 核心；未执行更新。' 31
        return 1
    fi
    EBPF_CORE_RELEASE_AUTO=0
    if ebpf_core_missing; then
        ebpf_core_download || return 1
        return 0
    elif digest=$(ebpf_core_upgrade_digest); then
        ebpf_core_download "$digest" || return 1
        return 0
    fi
    if [ ! -f "$core" ] || [ ! -s "$core" ]; then
        logger "eBPF 专用内核 $core 不是有效的文件，请检查后重试！" 31
        return 1
    fi
    [ "${1:-}" = --defer-validation ] && return 0

    if ! ebpf_core_installed_version >/dev/null; then
        logger 'eBPF 专用内核无法运行或无法确认 with_ebpf 构建标签；请检查设备架构、内核版本及 strings 命令！' 31
        return 1
    fi
)

ebpf_core_installed_version() (
    core="$CRASHDIR/CrashCore.ebpf"
    [ -f "$core" ] && [ -s "$core" ] || return 1
    # A manually provided file can be non-executable until startup copies it.
    # Probe a private copy in that case without changing the original's mode.
    if [ ! -x "$core" ]; then
        stage=$(mktemp -d "$CRASHDIR/.ebpf-check.XXXXXX") || return 1
        trap 'rm -rf "$stage"' 0
        cp "$core" "$stage/CrashCore" && chmod 755 "$stage/CrashCore" || return 1
        core="$stage/CrashCore"
    fi
    ebpf_core_read_version "$core"
)

ebpf_core_install() (
    if [ "$crashcore" != "meta" ]; then
        logger 'eBPF 模式需要先选择 Meta 内核！' 31
        return 1
    fi
    ebpf_core_prepare --defer-validation || return 1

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
