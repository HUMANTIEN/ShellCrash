#!/bin/sh
# Build the upgrade archive from the current scripts and retained data files.
set -eu
root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
stage=$(mktemp -d)
trap 'rm -rf "$stage"' 0
mkdir "$stage/seed" "$stage/package"
tar -xzf "$root/ShellCrash.tar.gz" -C "$stage/seed"
# Preserve bundled data, never executable code from an old package.
for data in clash_providers.list cn_ip.txt cn_ipv6.txt dns_direct_domains.list fake_ip_filter.list servers.list servers_chs.list servers_en.list singbox_providers.list task_chs.list task_en.list; do
    cp "$stage/seed/$data" "$stage/package/$data"
done
cp -R "$root/scripts/." "$stage/package/"
cp "$root/version" "$stage/package/version"
find "$stage/package" -type f -name '*.sh' -exec chmod 755 {} +
tar -czf "$root/ShellCrash.tar.gz.next" -C "$stage/package" .
mv -f "$root/ShellCrash.tar.gz.next" "$root/ShellCrash.tar.gz"
