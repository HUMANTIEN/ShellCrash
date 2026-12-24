<h1 align="center">ShellCrash</h1>

GitHub and local Gitea mirrors:
- GitHub: https://github.com/HUMANTIEN/ShellCrash
- Gitea: http://192.168.50.50:3300/HTT0715/Shellcrash-ebpf

For this checkout, `remote.pushDefault=gitea` and `core.hooksPath=.githooks` push each normal commit to the same branch on Gitea. Fetch/upstream tracking remains unchanged. The hook never stages files or force-pushes; on network/authentication failure the commit remains local and prints the retry command. A new clone must configure the `gitea` remote and these two Git settings explicitly.


<p align="center">
  <a href="https://github.com/HUMANTIEN/ShellCrash/blob/dev/version"><img src="https://img.shields.io/badge/ShellCrash-Humeism%20dev-26836a?style=flat-square"></a>
  <a href="https://github.com/HUMANTIEN/ShellCrash/releases/tag/ebpf-core-ab6796512330"><img src="https://img.shields.io/badge/eBPF-sing--ebpf%20fa24777-4263eb?style=flat-square"></a>
</p>

<p align="center">
  <strong>A powerful script tool for the convenient deployment and management of mihomo/sing-box kernels in Shell environments.</strong>
</p>

<p align="center">
  <a href="README_CN.md">简体中文</a> | English
</p>

---

## :rocket: Core Features

- **Multi-Kernel Support**: Easily manage and switch between **mihomo** and **sing-box** kernels directly within the Shell environment.
- **Flexible Configuration Management**: Supports online import of subscription links and configuration files to simplify the setup process.
- **Automated Tasks**: Configure scheduled tasks for automatic updates of configuration files and rules.
- **Graphical Dashboard**: Support for online installation and use of local Web Dashboards to intuitively manage built-in rules and traffic.
- **Multiple Operation Modes**: Supports switching between various traffic forwarding modes, including Router mode and Local mode.
- **One-Click Maintenance**: Built-in online update functionality to keep the script and features up to date.

Original author: [Juewuy](https://github.com/juewuy/ShellCrash) · Fork contributor: Humeism.

## What's new in this fork

The original Mihomo, sing-box, Redir, TProxy, Tun and Mix support is retained.

| Feature | Addition |
| --- | --- |
| Mihomo eBPF | Local, side-router, LAN, container and hybrid transparent proxying with [HUMANTIEN/mihomo](https://github.com/HUMANTIEN/mihomo) and [CHIZI-0618/sing-ebpf](https://github.com/CHIZI-0618/sing-ebpf). |
| Upstream upgrade | sing-ebpf `fa247775343b` (eleven commits after beta.6): prompt TC return-route reclamation, socket-assignment UDP first-packet race fix, crash-safe resource restoration. Mihomo schedules released-route cleanup and does not run global orphan-route cleanup on shared interfaces. Linux/Android native UDP reception ports sagernet/sing's recvmmsg batching into Mihomo's packet API, with ordered delivery and preserved deadlines and buffer ownership. |
| LAN detection | Discover downstream interfaces and actual connected CIDRs; identify possible one-arm routers; manually specify container bridges when needed. |
| DNS | Preserve subscription DNS, independently select local/downstream hijacking, choose Real-IP/Fake-IP per source CIDR, and suppress AAAA or synthesize protected IPv6 answers. |
| LAN access | Shared/hybrid mode exposes the mixed HTTP/SOCKS TCP and UDP port to the declared interfaces and source CIDRs, using existing proxy authentication. Local-only mode uses loopback. Dashboard access retains its own address, secret and firewall scope. DNS uses the existing interception policy. |
| Maintenance | Detect architectures and distributions, install missing mode-specific dependencies, and verify and update managed amd64/arm64 cores without overwriting manual binaries. |
| Downloads and menus | Installation and updates support GitHub accelerator prefixes, custom sources and integrated routing, DNS and panel settings in responsive terminal layouts. |

Earlier eBPF releases were tested on ImmortalWrt hardware with isolated local, side-router, hybrid, TCP/UDP and DNS traffic. The current upstream revision passed isolated raw TUN IPv4/IPv6 TCP, UDP, DNS, strict-source and Ethernet coexistence regressions on hardware.

**OpenWrt dependencies:** Startup detects APK or opkg and installs missing tools or modules for the selected mode and nftables/iptables backend. Tun/Mix checks TUN, TProxy checks the configured backend, and eBPF uses its own data-plane checks. ShellCrash uses only the configured repositories and stops on kernel incompatibility; it does not force a kernel upgrade, replace dnsmasq, or install OpenClash, LuCI or Ruby.

### Install the eBPF-enabled fork

OpenWrt, ImmortalWrt, Debian, Ubuntu and Alpine use the same `dev` installation method. Log in with SSH as root. Installing the management scripts does not immediately intercept traffic.

**Direct GitHub installation:**

```sh
export url='https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev'
curl -q -fL --proto '=https' --proto-redir '=https' --connect-timeout 8 --max-time 30 -o /tmp/install.sh "$url/install_en.sh" && sh /tmp/install.sh
```

If curl is missing on OpenWrt, install it and the CA bundle from the firmware's repositories (choose the native package manager):

```sh
# APK
apk update && apk add curl ca-bundle
# opkg
opkg update && opkg install curl ca-bundle
```

Debian/Ubuntu: `apt-get update && apt-get install curl ca-certificates`. Alpine: `apk add curl ca-certificates`. Curl is recommended; the installer accepts GNU wget with certificate verification and restricted redirects, not an insecure BusyBox wget configuration.

**Installation on networks with slow or blocked GitHub access (including mainland China):**

The following command tries direct access, then the three accelerators, and enables installation-stage fallback. **Running it opts into trusting all three built-in accelerators.** If you trust only one service, use the custom-prefix method below.

```sh
(
  export url='https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev'
  export GITHUB_ACCEL_AUTO=1
  installer=$(mktemp /tmp/shellcrash-install.XXXXXX) || exit 1
  trap 'rm -f "$installer"' EXIT
  for proxy in '' https://gh-proxy.com/ https://ghfast.top/ https://ghproxy.net/; do
    echo "Downloading installer: ${proxy:-GitHub direct}"
    if curl -q -fsSL --proto '=https' --proto-redir '=https' \
      --connect-timeout 8 --speed-limit 1024 --speed-time 10 --max-time 30 \
      -o "$installer" "${proxy}${url}/install_en.sh" && [ -s "$installer" ] &&
      [ "$(head -n 1 "$installer")" = '#!/bin/sh' ] && sh -n "$installer"; then
      if [ -n "$proxy" ]; then export github_accel=${proxy%/}; fi
      sh "$installer"
      exit $?
    fi
  done
  echo 'All sources failed; check your network or use a trusted accelerator.' >&2
  exit 1
)
```

The installer includes `gh-proxy.com`, `ghfast.top` and `ghproxy.net`. After direct access fails, automatic mode prefers the successful bootstrap accelerator, then the remaining sources. The accelerator that successfully delivers the archive is saved in the update settings. Mirror availability may vary.

Use only third-party acceleration services you trust to deliver files executed as root. HTTPS authenticates the connection to the service, not the contents it relays. Prefer direct access when available. To use only one custom accelerator, substitute your trusted domain:

```sh
export url='https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev'
export GITHUB_ACCEL_AUTO=0
export github_accel='https://mirror.example.com'
curl -q -fL --proto '=https' --proto-redir '=https' --connect-timeout 8 --max-time 30 \
  -o /tmp/install.sh "$github_accel/$url/install_en.sh" && sh /tmp/install.sh
```

`GITHUB_ACCEL_AUTO=0` disables the built-in fallback list; without `github_accel` it uses direct access only. Do not append a GitHub URL to the custom prefix.

Choose a download method, installation directory and command alias when prompted. Run `. /etc/profile` or reconnect, then launch the alias (for example, `crash`). Back up existing configurations before upgrading and select overwrite installation to preserve them. Keep this fork's update source.

Import a valid Mihomo configuration or subscription before enabling eBPF below. Linux dependencies and the matching core are installed on the first eBPF startup, not when installing ShellCrash itself.

**GitHub acceleration:** Open **Update/Uninstall → Update source (7) → GitHub acceleration (f)**. Select direct access, the built-in accelerator, or a custom HTTPS prefix such as `https://mirror.example.com/`. Enter just the prefix; ShellCrash appends the full GitHub URL. Acceleration requires `curl` and falls back to the original source on failure. Existing jsDelivr, Cloudflare and custom update sources remain available. Repository CDNs cannot serve release assets; the eBPF core uses the GitHub accelerator and is checked against a built-in official SHA-256 before execution. Only trust accelerators you would trust to supply script updates.

### Optional eBPF transparent proxy

The dedicated core is based on [sing-ebpf `fa247775343b`](https://github.com/CHIZI-0618/sing-ebpf/tree/fa247775343bbcdb0b19d782c1f183fb2e0a6382). DNS policies, IPv6 protection and neighbor repair are retained. The shared-route reclaim API is not invoked globally on shared interfaces. Managed older cores upgrade on next startup; manually supplied cores are preserved.

The `Ebpf` routing mode is additional: Redir, Mix, TProxy, Tun, pure proxy and bypass modes are unchanged.

1. Select Meta in core management, then press `a` under **Settings → Routing mode** and choose LAN/container traffic, local traffic, or both. You can change the scope later with **Set Routing Hijack Scope (7)**.
2. Shared/hybrid mode detects the LAN interface and its directly connected source prefixes by default. It prefers OpenWrt's `lan` device, then an identifiable LAN bridge or an unambiguous Ethernet link. Detection does not change client gateways. If detection is ambiguous, or you need a container bridge, use **Routing mode → Advanced settings** and set both interfaces and source CIDRs. Example: interfaces `br-lan docker0`, sources `192.168.1.0/24 172.17.0.0/16`. Only forwarded TCP/UDP matching the ingress interface and source network is intercepted.
3. Local TC (the default) intercepts locally originated traffic on the default egress interface and excludes forwarded packets. Alternatively select cgroup v2. For hybrid cgroup mode, specify a non-root host-only cgroup hierarchy excluding bridged containers, so their sockets are not redirected before reaching shared TC.
4. Save and restart. Startup checks the actual eBPF inbound ready log, not merely the controller. Failures do not fall back to another transparent mode. See `ebpf-start.log` in the runtime directory and `error.yaml` for a failed config test.

**Core:** On Linux amd64 (x86-64) and arm64 (AArch64), ShellCrash automatically downloads the architecture-matched core from the latest compatible [eBPF release](https://github.com/HUMANTIEN/ShellCrash/releases) at eBPF startup if there is no `CrashCore.ebpf` in the ShellCrash installation directory. It checks the compressed download's SHA-256, checks the unpacked executable's release version, architecture and eBPF/DNS-policy tags, and records its release and uncompressed SHA-256 in `.ebpf-core-release`. On subsequent starts, it upgrades an older automatically installed core only if its checksum still matches that record; the exact binaries from the previous pinned release are also recognized without a record. A current core needs no download. An unsuccessful download or validation leaves the existing core unchanged. Other manually supplied or modified cores are not overwritten; the regular core stays separate.

In **Update/Uninstall → Core (2) → Mihomo eBPF (8)**, press `1` to check the installed core against the latest compatible release discovered from GitHub without downloading anything, or `2` to install or update it. In eBPF mode, **Update current core (7)** also updates the dedicated core. The update preserves manually installed or modified cores and takes effect at the next restart.

For other systems or architectures, or for offline installation, place a compatible `CrashCore.ebpf` in that directory yourself. Linux amd64/arm64 builds are also available as artifacts from **Build eBPF core** in Actions (verify `CrashCore.ebpf.sha256`), or build [HUMANTIEN/mihomo](https://github.com/HUMANTIEN/mihomo) with `with_gvisor,with_ebpf` and retain Go build metadata. Automatic downloads need `curl`, CA certificates, `gzip`, `sha256sum`, and `strings` or Go to check the build tag.

**Linux dependencies:** OpenWrt and its derivatives detect `apk` or `opkg`; Debian and Ubuntu use APT, and Alpine uses APK. Startup installs missing dependencies only, without replacing or upgrading the running kernel. Debian/Ubuntu install separate module packages only if they match the exact running kernel and contain a missing module. Missing bundled kernel modules or inadequate container privileges require host-side remediation. Other distributions require manual setup. ImmortalWrt was tested on hardware; Debian/Ubuntu/Alpine package and service compatibility has regression coverage but has not been tested on those systems.

Requires Linux/Android root, kernel BPF support, network capabilities and sufficient memlock. TC needs a BPF classifier (`CONFIG_NET_CLS_BPF`); the cgroup data plane needs cgroup v2 and cgroup BPF. Host routing, forwarding, NAT and security policy remain the system's responsibility. IPv6 follows the existing IPv6 proxy switch. DNS respects source selection and can be disabled with the existing DNS hijack switch.

Mihomo evaluates routing rules with private destinations bypassed by default. Transparent interception uses eBPF. Scoped input firewall rules permit HTTP/SOCKS connections to the mixed port from the declared downstream interfaces and CIDRs in shared/hybrid mode, for both TCP and SOCKS UDP association. Point LAN applications at the router's LAN IP and the mixed port configured in Settings, and use the existing proxy credentials. Local-only mode binds the mixed port to loopback. The DNS listener retains its loopback binding and DNS interception settings.

**Dashboard:** Manage the dashboard port (5), secret (6), and listen address (7) on the same **Settings (2) → Custom Ports and Secrets (6)** page. For LAN access, enter the router's private IPv4 and reuse the existing panel secret. The secret must be non-empty and cannot contain control characters or end in a space. Restart and open `http://<side-router-LAN-IP>:<dashboard-port>/ui/`. With LAN access disabled, SSH tunneling remains available, for example `ssh -L 9999:127.0.0.1:9999 root@<device>`. Explicit ordinary custom listeners remain user-managed; additional transparent listeners are rejected.

Stop the service or select another routing mode and restart to return to the ordinary core and firewall path. Mihomo cleans up its eBPF attachments, routes and temporary shared-interface ARP announcement settings.

When the LAN dashboard is enabled, ShellCrash detects OpenWrt fw4/nftables or iptables and opens only the dashboard TCP port to the configured IPv4 proxy source networks before starting the core. Other interfaces and source addresses are not granted access. LAN binding fails closed without an explicit IPv4 source range, with `/0`, or if the rules cannot be installed. In local-only proxy mode, save an explicit source range before enabling the LAN dashboard. If a system firewall reload removes the allow rules, restart ShellCrash to restore them.

**Side router:** Point LAN clients' gateway and DNS at the side router's LAN address (DNS port 53, not the core's private port 1053). Select shared or hybrid mode with the actual ingress interfaces and source CIDRs. With downstream DNS hijacking enabled, TCP/UDP port 53 queries to the router itself enter the core's DNS policy. Unselected clients retain the system's ordinary DNS service.

**Manual core installation (optional):** For an offline device or a pre-downloaded core, open the [ShellCrash eBPF releases](https://github.com/HUMANTIEN/ShellCrash/releases), choose the newest non-draft, non-prerelease `ebpf-core-*` release that contains the asset for your Linux architecture, and download both the `.gz` asset and its matching `.gz.sha256` file. The core releases are published with `latest=false`, so GitHub's generic `/releases/latest/download` URL does not select them. Verify and unpack the files:

```sh
sha256sum -c CrashCore.ebpf-linux-ARCH.gz.sha256
gzip -dc CrashCore.ebpf-linux-ARCH.gz > CrashCore.ebpf
chmod 755 CrashCore.ebpf
./CrashCore.ebpf -v
```

Replace `ARCH` with `amd64` or `arm64` and copy `CrashCore.ebpf` into the actual ShellCrash installation directory (`$CRASHDIR/CrashCore.ebpf`), without replacing the ordinary core.

To return from a custom installation to automatic core management, stop ShellCrash, move the dedicated core and any `.ebpf-core-release` record to a backup location, and restart in eBPF mode. See the [Mihomo fork](https://github.com/HUMANTIEN/mihomo) for standalone operation and source builds.

### Tailscale Exit Node (experimental, eBPF-only)

Enable and approve the router's Tailscale Exit Node in kernel TUN mode, leaving Tailscale's own firewall enabled. In **Settings → Routing mode → Advanced settings → Tailscale exit clients and subnets (8)**, enter source CIDRs, e.g. `100.100.88.0/24`, separated by spaces. Use `/32` for a single IPv4 address or `/128` for a single IPv6 address. Each CIDR must be wholly within `100.64.0.0/10` or `fd7a:115c:a1e0::/48`. Select eBPF shared-only (LAN/container) scope, save and restart ShellCrash, then select the exit node on the client. Clear the list and restart to disable. Do not add `tailscale0` to the Ethernet interface list.

Requires a dedicated core advertising `ebpf_strict_source`. The TUN uses its own TC `socket_assign` listener while Ethernet keeps `packet_rewrite`. No extra TProxy rules intercept exit traffic. Only selected TCP/UDP sources enter Mihomo's rules, with private destinations bypassed by default. Downstream DNS interception can affect a selected client's Tailnet DNS; disable that interception if you need to preserve it. AAAA is suppressed by default. IPv6 forwarding also depends on the IPv6 interception switch and a usable upstream route. This is not a Tailnet ACL or an IPv6 kill switch.

### Gaming platform routing and optional Leigod

**Optimized direct (`o`):** Enable under **Configuration management → Gaming platform routing (`f`)**. ShellCrash finds dedicated `select` groups from the subscription's platform rules and prepends `SC-PLATFORM` to their choices in the generated config. Existing rules, nodes and `steamCN` domestic routing remain. Supplements are generated only for unmatched platforms; explicit per-platform choices and custom rules take precedence. `SC-PLATFORM` initially uses `SC-PLATFORM-OPTIMIZED` without a relay. If needed, select an original node in the platform group or configure a manual backup via `b`. If the dashboard restores an earlier choice, select `SC-PLATFORM` in the original group once.

In Zashboard, look under **Proxies → Proxy groups** for `SC-PLATFORM`. Expand it to choose `SC-PLATFORM-OPTIMIZED`, `DIRECT`, or the configured backup. It is not a subscription provider node. If the group is missing, check that the dashboard points to the active controller, clear search or folder filters, and refresh. ShellCrash's gaming menu also offers `s` to switch the running group without restarting. With optimization enabled, you can explicitly select `SC-PLATFORM` for an individual platform.

The outbound collects candidates from direct DNS and two DoH services (`doh.pub`, `doh.360.cn`), then performs bounded certificate-verified TLS probes for TCP port 443. Probes send no HTTP requests or client data and do not alter client handshakes. UDP and other ports use ordinary direct connections. This does not guarantee a complete page load, successful game login, or low gameplay latency.

If optimized direct is disabled, open **Configuration management → Gaming platform routing (f) → Platform preset (a)** and select an existing Mihomo strategy group, then restart. Known Steam web/community and Epic, EA, Ubisoft and Battle.net storefront domains use that group. Steam downloads default to `DIRECT`. All LAN devices already intercepted by ShellCrash can use the preset without individual bindings, Leigod or Tailscale. Mihomo must be in rule mode with configuration overrides enabled.

Individual settings override the preset, and explicit custom rules retain priority. Assign Steam downloads to the same group if direct access is unreliable. Disabling the preset preserves individual settings. Use a group with working nodes; a subscription `fallback` group can provide failover. This is domain routing, not a provider of proxy nodes, a gameplay accelerator or a guarantee of access to every login endpoint. [LanCache](https://lancache.net/) can separately cache repeated downloads; it does not proxy storefront access.

**Leigod (l)** on the same page is optional. It requires OpenWrt, eBPF LAN-only mode, the original Leigod plugin using iptables TProxy, plus `jq`, `ip-full`, `iptables`, `iptables-restore`, `ipset` and `netstat`. Bind the device's IPv4 `/32`, e.g. `pc=192.168.50.21/32`, start an authorized game session for that device in the official app, then enable the integration and restart ShellCrash. A flow must match the intercepted LAN scope, bound device, official session and platform rules. Other flows retain their normal rules. Optional game-ID mappings reference existing `RULE-SET` entries; file providers follow session changes without restarting Mihomo. The final vendor handoff still uses TProxy, does not handle Tailnet clients and does not modify vendor configuration. The updated scoping and cleanup have regression tests; no live gameplay or latency claim is made.

### Use DNS from configuration (disable DNS override)

Under **Settings → DNS settings**, select `b) Use DNS from configuration (disable DNS override)` and restart. ShellCrash preserves the configuration's DNS settings instead of generating its MIX, Route or Redir DNS settings. Select a previous DNS mode to restore automatic generation.

Disabling DNS override is not the same as disabling traffic DNS hijacking. Use `c) Traffic DNS hijacking` to select both scopes, off, downstream only, or local only. This does not change which ordinary traffic is proxied. With traditional firewall routing, ensure the DNS redirect port (menu `7`) points to a working DNS service. eBPF uses the core's internal DNS resolver (no DNS listen port required). Wildcard DNS listeners in a subscription are narrowed to loopback in the generated configuration, retaining the port and other DNS settings; explicit custom overrides must still use loopback. If DNS is disabled in the configuration and there is no external DNS service, turn off DNS hijacking. For custom Fake-IP ranges, adjust legacy common-port limits and CN IP bypass if they interfere with traffic interception.


### Per-subnet eBPF DNS and AAAA protection

In **Settings → DNS settings**, option `d` accepts space-separated `CIDR=A-policy,AAAA-policy` entries, for example:

```text
172.17.0.0/16=fake-ip,off 172.17.2.0/24=real-ip,fake-ip
```

The `/16` receives synthetic A and no AAAA; the more specific `/24` receives real A and may receive synthetic AAAA. Profiles only affect DNS already intercepted on selected downstream interfaces and source networks. Option `e` on the same page sets the default AAAA policy for intercepted queries. With source profiles but no explicit default, unmatched downstream queries receive no AAAA.

Protected `fake-ip` AAAA requires upstream A and AAAA answers, DNS IPv6 and a `fake-ip-range6` pool, an active IPv6 eBPF data path, and a usable kernel IPv6 egress route. Otherwise it returns no AAAA, never a real IPv6 address. A kernel route does not establish Internet reachability. Protected answers also suppress HTTPS/SVCB address hints; the policy does not cover bypassed DNS, DoH/DoT, or direct IPv6 connections.

The feature requires `CrashCore.ebpf -v` to advertise `ebpf_dns_policy`. Managed cores are automatically upgraded as described above. Older custom cores remain compatible with existing modes, but must be manually updated or replaced with the managed core before enabling these policies.

## :computer: Device Support

ShellCrash is designed to be compatible with the vast majority of network devices based on the Linux kernel:

* **Router Devices**: Supports various firmwares based on OpenWrt or its derivatives (e.g., Xiaomi, Netgear etc.).
* **Linux Servers**: Supports devices running standard Linux/GNU distributions (e.g., Debian, CentOS, Armbian, Ubuntu, etc.).
* **Third-Party Firmware**: Compatible with Padavan (Conservative Mode), Pandora, and ASUS/Merlin firmware.
* **Other Devices**: Compatible with other devices based on Linux/GNU or Linux/busybox.
* **Docker**：Compatible with Docker environments (e.g., Synology, PVE, etc.).

> For fork-specific device issues, open an [Issue](https://github.com/HUMANTIEN/ShellCrash/issues) with the device model and `uname -a` output, but no subscription credentials. Upstream community: [Telegram Group](https://t.me/ShellClash).

---

## :hammer_and_wrench: Installation and upgrades

- **Routers, standard Linux and Alpine VMs:** use the [fork installation commands above](#install-the-ebpf-enabled-fork), including the acceleration option on restricted networks.
- **Existing fork installation:** `crash` → Update and support → Update management scripts. Restart the service to upgrade the managed core when needed.
- **Containers:** the upstream [Docker image](https://hub.docker.com/r/juewuy/shellcrash) belongs to the original project, not this fork. eBPF also requires suitable host kernel and network, BPF, namespace or cgroup privileges.
- **Offline core:** download the appropriate release asset, verify it and follow the manual core installation above.

---

## :book: Usage Instructions

After installation, enter the following commands in the terminal to launch the management interface:

```shell
crash        # Launch the interactive script menu
crash -h     # View the list of command help
```

### Running Dependencies
| Component | Necessity | Description |
| :--- | :--- | :--- |
| curl / wget | Mandatory | Required for node saving, online installation, and update operations. |
| iptables / nftables | Mode-specific | Used by traditional transparent modes; eBPF does not use their interception rules but LAN dashboard access still needs firewall rules. |
| eBPF / TC / cgroup v2 | Mode-specific | Required according to the selected eBPF data plane and actual kernel capabilities. |
| crontab | Low | Required for scheduled tasks; otherwise, they will not function. |
| net-tools | Very Low | Used for automatic port occupancy detection. |
| ubus / iproute-doc | Very Low | Used for automatically obtaining the local Host address. |

---

## :link: Related Links
- FAQ: [Juewuy's Blog](https://juewuy.github.io/chang-jian-wen-ti/)
- This fork: [Core releases](https://github.com/HUMANTIEN/ShellCrash/releases) · [Issues](https://github.com/HUMANTIEN/ShellCrash/issues)
- Upstream: [Juewuy/ShellCrash](https://github.com/juewuy/ShellCrash) · [CHIZI-0618/sing-ebpf](https://github.com/CHIZI-0618/sing-ebpf)
- Discussion: [Telegram Group](https://t.me/ShellClash)

## :scroll: License

This project is licensed under the [GNU General Public License v3.0](LICENSE.txt).
