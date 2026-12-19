# A GitHub acceleration service prepends its own HTTPS URL to the full target URL.
# A restricted prefix can be stored as a quoted ShellCrash.cfg value and displayed safely.
github_accel_valid() (
    case "$1" in
        *[!A-Za-z0-9._:/~%-]*) return 1 ;;
        https://*) ;;
        *) return 1 ;;
    esac
    authority=${1#https://}
    authority=${authority%%/*}
    case "$authority" in
        ''|:*|.*|*:*:*) return 1 ;;
    esac
    case "$authority" in
        *:*)
            case "${authority##*:}" in ''|*[!0-9]*) return 1 ;; esac
            authority=${authority%:*}
            ;;
    esac
    case "$authority" in
        *[!A-Za-z0-9.-]*|.) return 1 ;;
    esac
)

github_accel_url() {
    case "$1" in
        https://github.com/*|https://raw.githubusercontent.com/*|https://api.github.com/*) ;;
        *) return 1 ;;
    esac
    [ -n "${github_accel:-}" ] && github_accel_valid "$github_accel" || return 1
    printf '%s/%s\n' "${github_accel%/}" "$1"
}

# Disable curlrc and URL globbing. Verify TLS on every hop.
github_https_fetch() {
    curl -q --globoff --fail --silent --show-error --location \
        --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 240 \
        -o "$1" "$2"
}

# Only project updates and explicit GitHub downloads opt in. Never send a
# subscription or another arbitrary download to a third-party accelerator.
github_accel_webget() (
    if command -v curl >/dev/null && [ "${4:-}" != rediroff ] && [ -z "${6:-}" ] &&
        mirror=$(github_accel_url "$2"); then
        github_https_fetch "$1" "$mirror" && return 0
    fi
    webget "$@"
)
