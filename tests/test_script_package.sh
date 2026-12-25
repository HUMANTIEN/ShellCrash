#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' 0
tar -xzf "$root/ShellCrash.tar.gz" -C "$work"
(cd "$root/scripts" && find . -type f) | while IFS= read -r file; do
    relative=${file#./}
    cmp "$root/scripts/$relative" "$work/$relative" || {
        printf 'FAIL: upgrade package contains stale or missing %s\n' "$relative" >&2
        exit 1
    }
done
cmp "$root/version" "$work/version"
version=$(cat "$root/version")
grep -Fx "versionsh=$version" "$root/bin/version" >/dev/null
for obsolete in libs/leigod.sh libs/platform_group_merge.sh libs/platform_routing.sh libs/platform_rule_match.sh menus/leigod.sh menus/platform_routing.sh starts/leigod_watch.sh; do
    [ ! -e "$work/$obsolete" ] || { printf 'FAIL: retired script in archive: %s\n' "$obsolete" >&2; exit 1; }
done
printf '%s\n' 'Script upgrade package matches current sources and version; retired acceleration scripts absent'
