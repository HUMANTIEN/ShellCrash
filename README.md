<h1 align="center">ShellCrash</h1>

<p align="center">
  <a target="_blank" href="https://github.com/MetaCubeX/mihomo/releases">
    <img src="https://img.shields.io/github/release/MetaCubeX/mihomo.svg?style=flat-square&label=Core">
  </a>
  <a target="_blank" href="https://github.com/juewuy/ShellCrash/releases">
    <img src="https://img.shields.io/github/release/juewuy/ShellCrash.svg?style=flat-square&label=ShellCrash&colorB=green">
  </a>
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

**OpenWrt dependencies:** Startup detects APK or opkg and installs missing tools or modules for the selected mode and nftables/iptables backend. Tun/Mix checks TUN, TProxy checks the configured backend, and eBPF uses its own data-plane checks. ShellCrash uses only the configured repositories and stops on kernel incompatibility; it does not force a kernel upgrade, replace dnsmasq, or install OpenClash, LuCI or Ruby.

### Install the eBPF-enabled fork

The eBPF integration is on this fork's `dev` branch. Log in to the device with SSH as root and install from this fork, not the upstream repository:

```sh
export url='https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev'
curl -fsSL "$url/install_en.sh" -o /tmp/install.sh && sh /tmp/install.sh
```

On devices with wget only:

```sh
export url='https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev'
wget -O /tmp/install.sh "$url/install_en.sh" && sh /tmp/install.sh
```

Choose the installation directory and command alias when prompted. Run `. /etc/profile` or reconnect, then launch the selected alias (for example, `crash`). If upgrading an existing installation, back up its configuration and stop the service first. Keep this fork's update source to avoid losing its additional features.

Import a valid Mihomo configuration or subscription before enabling eBPF below. Linux dependencies and the matching core are installed on the first eBPF startup, not when installing ShellCrash itself.

**GitHub acceleration:** Open **Update/Uninstall → Update source (7) → GitHub acceleration (f)**. Select direct access, the built-in accelerator, or a custom HTTPS prefix such as `https://mirror.example.com/`. Enter just the prefix; ShellCrash appends the full GitHub URL. Acceleration requires `curl` and falls back to the original source on failure. Existing jsDelivr, Cloudflare and custom update sources remain available. Repository CDNs cannot serve release assets; the eBPF core uses the GitHub accelerator and is checked against a built-in official SHA-256 before execution. Only trust accelerators you would trust to supply script updates.

### Optional eBPF transparent proxy

The dedicated core uses the upstream [sing-ebpf v0.1.0-beta.6](https://github.com/CHIZI-0618/sing-ebpf/tree/v0.1.0-beta.6) backend, including TC UDP lookup fallback and runtime diagnostic improvements. Existing DNS policies, IPv6 protection and the neighbor repair are retained. Managed older cores upgrade on the next startup; manually supplied cores are preserved.

The `Ebpf` routing mode is additional: Redir, Mix, TProxy, Tun, pure proxy and bypass modes are unchanged.

1. Select Meta in core management, then select eBPF under **Settings → Routing mode**. Use **Set Routing Hijack Scope (7)** on that page to choose LAN/container traffic, local traffic, or both.
2. Shared/hybrid mode detects the LAN interface and its directly connected source prefixes by default. It prefers OpenWrt's `lan` device, then an identifiable LAN bridge or an unambiguous Ethernet link. Detection does not change client gateways. If detection is ambiguous, or you need a container bridge, use **Routing mode → Advanced settings** and set both interfaces and source CIDRs. Example: interfaces `br-lan docker0`, sources `192.168.1.0/24 172.17.0.0/16`. Only forwarded TCP/UDP matching the ingress interface and source network is intercepted.
3. Local TC (the default) intercepts locally originated traffic on the default egress interface and excludes forwarded packets. Alternatively select cgroup v2. For hybrid cgroup mode, specify a non-root host-only cgroup hierarchy excluding bridged containers, so their sockets are not redirected before reaching shared TC.
4. Save and restart. Startup checks the actual eBPF inbound ready log, not merely the controller. Failures do not fall back to another transparent mode. See `ebpf-start.log` in the runtime directory and `error.yaml` for a failed config test.

**Core:** On Linux amd64 (x86-64) and arm64 (AArch64), ShellCrash automatically downloads the architecture-matched core from the [pinned eBPF release](https://github.com/HUMANTIEN/ShellCrash/releases/tag/ebpf-core-918398a227f4) at eBPF startup if there is no `CrashCore.ebpf` in the ShellCrash installation directory. It checks the compressed download's SHA-256, checks the unpacked executable's release version, architecture and eBPF/DNS-policy tags, and records its release and uncompressed SHA-256 in `.ebpf-core-release`. On subsequent starts, it upgrades an older automatically installed core only if its checksum still matches that record; the exact binaries from the previous pinned release are also recognized without a record. A current core needs no download. An unsuccessful download or validation leaves the existing core unchanged. Other manually supplied or modified cores are not overwritten; the regular core stays separate.

For other systems or architectures, or for offline installation, place a compatible `CrashCore.ebpf` in that directory yourself. Linux amd64/arm64 builds are also available as artifacts from **Build eBPF core** in Actions (verify `CrashCore.ebpf.sha256`), or build [HUMANTIEN/mihomo](https://github.com/HUMANTIEN/mihomo) with `with_gvisor,with_ebpf` and retain Go build metadata. Automatic downloads need `curl`, CA certificates, `gzip`, `sha256sum`, and `strings` or Go to check the build tag.

**Linux dependencies:** OpenWrt and its derivatives detect `apk` or `opkg`; Debian and Ubuntu use APT, and Alpine uses APK. Startup installs missing dependencies only, without replacing or upgrading the running kernel. Debian/Ubuntu install separate module packages only if they match the exact running kernel and contain a missing module. Missing bundled kernel modules or inadequate container privileges require host-side remediation. Other distributions require manual setup. ImmortalWrt was tested on hardware; Debian/Ubuntu/Alpine package and service compatibility has regression coverage but has not been tested on those systems.

Requires Linux/Android root, kernel BPF support, network capabilities and sufficient memlock. TC needs a BPF classifier (`CONFIG_NET_CLS_BPF`); the cgroup data plane needs cgroup v2 and cgroup BPF. Host routing, forwarding, NAT and security policy remain the system's responsibility. IPv6 follows the existing IPv6 proxy switch. DNS respects source selection and can be disabled with the existing DNS hijack switch.

No legacy transparent iptables/nftables, MAC/port filters, CN IP kernel bypass or VM interception rules are installed in this mode. Mihomo still evaluates routing rules, with private destinations bypassed by default. The mixed and DNS services remain loopback-only.

**Dashboard:** Manage the dashboard port (5), secret (6), and listen address (7) on the same **Settings (2) → Custom Ports and Secrets (6)** page. For LAN access, enter the router's private IPv4 and reuse the existing panel secret. The secret must be non-empty and cannot contain control characters or end in a space. Restart and open `http://<side-router-LAN-IP>:<dashboard-port>/ui/`. With LAN access disabled, SSH tunneling remains available, for example `ssh -L 9999:127.0.0.1:9999 root@<device>`. Explicit ordinary custom listeners remain user-managed; additional transparent listeners are rejected.

Stop the service or select another routing mode and restart to return to the ordinary core and firewall path. Mihomo cleans up its eBPF attachments, routes and temporary shared-interface ARP announcement settings.

When the LAN dashboard is enabled, ShellCrash detects OpenWrt fw4/nftables or iptables and opens only the dashboard TCP port to the configured IPv4 proxy source networks before starting the core. Other interfaces and source addresses are not granted access. LAN binding fails closed without an explicit IPv4 source range, with `/0`, or if the rules cannot be installed. In local-only proxy mode, save an explicit source range before enabling the LAN dashboard. If a system firewall reload removes the allow rules, restart ShellCrash to restore them.

**Side router:** Point LAN clients' gateway and DNS at the side router's LAN address (DNS port 53, not the core's private port 1053). Select shared or hybrid mode with the actual ingress interfaces and source CIDRs. With downstream DNS hijacking enabled, TCP/UDP port 53 queries to the router itself enter the core's DNS policy. Unselected clients retain the system's ordinary DNS service.

**Manual core installation (optional):** For an offline device, a pre-downloaded core, or a custom build, download and verify the appropriate Linux asset:

```sh
(
  set -e
  case "$(uname -m)" in
    x86_64|amd64) arch=amd64 ;;
    aarch64|arm64) arch=arm64 ;;
    *) echo 'No prebuilt core for this architecture' >&2; exit 1 ;;
  esac
  asset="CrashCore.ebpf-linux-$arch.gz"
  base='https://github.com/HUMANTIEN/ShellCrash/releases/download/ebpf-core-918398a227f4'
  curl -fL -O "$base/$asset"
  curl -fL -O "$base/$asset.sha256"
  sha256sum -c "$asset.sha256"
  gzip -dc "$asset" > CrashCore.ebpf
  chmod 755 CrashCore.ebpf
  ./CrashCore.ebpf -v
)
```

Copy the file to the actual ShellCrash installation directory (`$CRASHDIR/CrashCore.ebpf`), without replacing the ordinary core. To return from a custom installation to automatic core management, stop ShellCrash, move the dedicated core and any `.ebpf-core-release` record to a backup location, and restart in eBPF mode. When downloading on a different architecture, select the target architecture manually. See the [Mihomo fork](https://github.com/HUMANTIEN/mihomo) for standalone operation and source builds.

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

> For additional device support, please submit an [Issue](https://github.com/juewuy/ShellCrash/issues) or provide feedback in the [Telegram Group](https://t.me/ShellClash) (please include the device model and the output of the `uname -a` command).

---

## :hammer_and_wrench: Installation Guide

> For this fork, use [Install the eBPF-enabled fork](#install-the-ebpf-enabled-fork) above. The following commands refer to the upstream ShellCrash installation and do not include this fork's additions.

> [!TIP]
> If you encounter connection failures or SSL-related issues, please try switching to an alternative installation mirror.

### Prerequisites
1. Ensure the device has **SSH** enabled and **Root privileges** obtained (Linux systems with a GUI can use the terminal directly).
2. Connect to the device using an SSH tool (such as PuTTY, JuiceSSH, or the system's built-in terminal).

### :penguin: Standard Linux Device Installation

> [!IMPORTANT]
> Please perform the installation as the root user.

> Install via wget (jsDelivr CDN source)
```sh
export url='https://testingcf.jsdelivr.net/gh/juewuy/ShellCrash@dev' \
  && wget -q --no-check-certificate -O /tmp/install.sh $url/install_en.sh \
  && bash /tmp/install.sh \
  && . /etc/profile &> /dev/null
```

> Or install via curl (Author's private source)

```sh
export url='https://gh.jwsc.eu.org/dev' && bash -c "$(curl -kfsSl $url/install_en.sh)" && . /etc/profile &> /dev/null
```

### :satellite: Router Device Installation

**Installation via `curl`:**
> GitHub Source (Recommended for overseas environments or environments with proxy access)
```sh
export url='https://raw.githubusercontent.com/juewuy/ShellCrash/dev' \
  && sh -c "$(curl -kfsSl $url/install_en.sh)" \
  && . /etc/profile &> /dev/null
```

> Or jsDelivr CDN source

```sh
export url='https://testingcf.jsdelivr.net/gh/juewuy/ShellCrash@dev' \
  && sh -c "$(curl -kfsSl $url/install_en.sh)" \
  && . /etc/profile &> /dev/null
```

> Or Author's private source
```sh
export url='https://gh.jwsc.eu.org/dev' && sh -c "$(curl -kfsSl $url/install_en.sh)" && . /etc/profile &> /dev/null
```

**Installation via `wget`:**
> GitHub Source (Recommended for overseas environments or environments with proxy access)
```sh
export url='https://raw.githubusercontent.com/juewuy/ShellCrash/dev' \
  && wget -q --no-check-certificate -O /tmp/install.sh $url/install_en.sh \
  && sh /tmp/install.sh \
  && . /etc/profile &> /dev/null
```

> Or jsDelivr CDN source
```sh
export url='https://testingcf.jsdelivr.net/gh/juewuy/ShellCrash@dev' \
  && wget -q --no-check-certificate -O /tmp/install.sh $url/install_en.sh \
  && sh /tmp/install.sh \
  && . /etc/profile &> /dev/null
```

### :pager: Installation for Legacy Devices with Older `wget` Versions

> Author's private HTTP beta source
```sh
export url='http://t.jwsc.eu.org' \
  && wget -q -O /tmp/install.sh $url/install_en.sh \
  && sh /tmp/install.sh \
  && . /etc/profile &> /dev/null
```


### :cloud: Virtual Machines
- **Alpine Linux VM**: It is highly recommended to use an Alpine image for optimal compatibility.
```sh
# Install necessary dependencies
apk add --no-cache wget openrc ca-certificates tzdata nftables iproute2 dcron
# Execute installation command
export url='https://testingcf.jsdelivr.net/gh/juewuy/ShellCrash@dev' \
  && wget -q --no-check-certificate -O /tmp/install.sh $url/install_en.sh \
  && sh /tmp/install.sh \
  && . /etc/profile &> /dev/null
```

 ### :whale: Docker 

 Please visit the official Docker image:

- [ShellCrash on Docker Hub](https://hub.docker.com/r/juewuy/shellcrash)


### :package: Local Installation

If online installation is not possible, please follow the guide for local installation:

- [Local ShellCrash Installation Tutorial | Juewuy's Blog](https://juewuy.github.io/bdaz)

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
| iptables / nftables | Critical | Without these, the script can only run in Pure Mode. |
| crontab | Low | Required for scheduled tasks; otherwise, they will not function. |
| net-tools | Very Low | Used for automatic port occupancy detection. |
| ubus / iproute-doc | Very Low | Used for automatically obtaining the local Host address. |

---

## :link: Related Links
- FAQ: [Juewuy's Blog](https://juewuy.github.io/chang-jian-wen-ti/)
- Changelog: [Release History](https://github.com/juewuy/ShellCrash/releases)
- Discussion: [Telegram Group](https://t.me/ShellClash)

## :scroll: License

This project is licensed under the [GNU General Public License v3.0](LICENSE.txt).
