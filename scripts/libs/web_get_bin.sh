. "$CRASHDIR"/libs/web_get.sh
. "$CRASHDIR"/libs/github_accel.sh

# The fork publishes its scripts on dev; ordinary binaries and rules can still
# come from the original channels. The author-only mirror does not host forks.
get_bin() (
    rt=${release_type:-dev}
    source_id=${url_id:-}
    case "$2" in
        bin/*) rt=update ;;
        public/*|rules/*) rt=dev ;;
        version|ShellCrash.tar.gz)
            if [ "$rt" = dev ] && { [ -n "$source_id" ] || [ -z "${update_url:-}" ]; }; then
                upstream=https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev/$2
                if [ -n "${github_accel:-}" ]; then
                    github_accel_webget "$1" "$upstream" "${3:-}" "${4:-}" "${5:-}" "${6:-}" && return 0
                fi
                case "$source_id" in
                    101|104)
                        mirror=$(awk -v id="$source_id" '$1==id {print $3; exit}' "$CRASHDIR/configs/servers_chs.list")
                        if [ -n "$mirror" ]; then
                            webget "$1" "${mirror%/juewuy/ShellCrash}/HUMANTIEN/ShellCrash@dev/$2" "${3:-}" "${4:-}" "${5:-}" "${6:-}" && return 0
                        fi
                        ;;
                esac
                [ -z "${github_accel:-}" ] || return 1
                webget "$1" "$upstream" "${3:-}" "${4:-}" "${5:-}" "${6:-}"
                return $?
            fi
            ;;
    esac
    if [ -n "$source_id" ]; then
        mirror=$(awk -v id="$source_id" '$1==id {print $3; exit}' "$CRASHDIR/configs/servers_chs.list")
        [ -n "$mirror" ] || return 1
        case "$source_id" in
            101|104) bin_url="$mirror@$rt/$2" ;;
            *) bin_url="$mirror/$rt/$2" ;;
        esac
    else
        bin_url="${update_url:-https://testingcf.jsdelivr.net/gh/juewuy/ShellCrash@$rt}/$2"
    fi
    github_accel_webget "$1" "$bin_url" "${3:-}" "${4:-}" "${5:-}" "${6:-}"
)

# Version metadata is assignment data, not a shell script to execute.
bin_version_load() {
    local bin_version_key bin_version_value
    while IFS='=' read -r bin_version_key bin_version_value || [ -n "$bin_version_key" ]; do
        case "$bin_version_key" in
            *_v|versionsh)
                case "$bin_version_key" in [!A-Za-z_]*|*[!A-Za-z0-9_]*) continue ;; esac
                case "$bin_version_value" in *[!A-Za-z0-9_.+-]*) continue ;; esac
                IFS= read -r "$bin_version_key" <<EOF
$bin_version_value
EOF
                ;;
        esac
    done <"$1"
}