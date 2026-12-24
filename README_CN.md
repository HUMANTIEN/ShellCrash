<h1 align="center">ShellCrash</h1>

GitHub 与本地 Gitea 开发镜像：
- GitHub：https://github.com/HUMANTIEN/ShellCrash
- Gitea：http://192.168.50.50:3300/HTT0715/Shellcrash-ebpf

本工作树设置 `remote.pushDefault=gitea`、`core.hooksPath=.githooks`，每次正常提交后自动推送 Gitea 同名分支；拉取和上游跟踪保持不变。钩子不会自动暂存文件或强制推送；网络或认证失败时保留本地提交并显示重试命令。新克隆需显式配置 `gitea` 远端及以上两项 Git 设置。


<p align="center">
  <a href="https://github.com/HUMANTIEN/ShellCrash/blob/dev/version"><img src="https://img.shields.io/badge/ShellCrash-Humeism%20dev-26836a?style=flat-square"></a>
  <a href="https://github.com/HUMANTIEN/ShellCrash/releases/tag/ebpf-core-ab6796512330"><img src="https://img.shields.io/badge/eBPF-sing--ebpf%20fa24777-4263eb?style=flat-square"></a>
</p>

<p align="center">
  <strong>一款在 Shell 环境下便捷部署与管理 mihomo/sing-box 内核的脚本工具</strong>
</p>

<p align="center">
  简体中文 | <a href="README.md">English</a>
</p>

---

## :rocket: 核心特性

- **多内核支持**：在 Shell 环境下便捷管理及切换 **mihomo** 与 **sing-box** 内核。
- **灵活配置管理**：支持在线导入订阅连结及配置文件，简化配置流程。
- **自动化任务**：支持配置定时任务，实现配置文件与规则的自动定时更新。
- **图形化面板**：支持在线安装并使用本地 Web 面板（Dashboard），直观管理内置规则与流量。
- **多模式运行**：支持路由模式、本机模式等多种流量转发模式切换。
- **一键维护**：内置脚本在线更新功能，保持版本与功能的及时更迭。

原作者：[Juewuy](https://github.com/juewuy/ShellCrash) · Fork 贡献者：Humeism。

## 本 Fork 新增功能

在原版的功能基础上扩展，不替换原有 mihomo、sing-box 或 Redir、TProxy、Tun、Mix 等模式。

| 功能 | 新增能力 |
| --- | --- |
| Mihomo eBPF | 基于 [HUMANTIEN/mihomo](https://github.com/HUMANTIEN/mihomo) 与 [CHIZI-0618/sing-ebpf](https://github.com/CHIZI-0618/sing-ebpf)；支持本机、旁路由、LAN、容器和混合透明代理。 |
| 上游升级 | sing-ebpf `fa247775343b`（beta.6 后 11 个提交）：及时回收 TC 回程记录、修复 socket_assign UDP 首包竞争、进程崩溃后恢复共享资源。Mihomo 按回收宽限期调度清理，不会在共享接口上运行全局孤儿路由清理。Linux/Android 原生 UDP 接收路径已将 sagernet/sing 的 recvmmsg 批量读取移植到 Mihomo 报文接口，保留顺序、缓冲区归属与超时语义。 |
| 网络识别 | 自动探测 LAN 接口和真实直连 CIDR，识别单臂旁路由候选；兼容手工指定容器网桥和网段。 |
| DNS | 保留订阅 DNS、独立控制本机/下游劫持、按源 CIDR 选择 Real-IP/Fake-IP、按策略抑制 AAAA 或返回 Fake-IPv6。 |
| 局域网访问 | 共享／混合模式开放 HTTP/SOCKS 混合端口的 TCP 与 UDP，仅放行声明的下游接口和源网段，沿用原代理认证；仅本机模式监听回环。面板 API 独立使用原地址、密码与防火墙设置。DNS 沿用原劫持策略。 |
| 自动维护 | 识别架构和发行版，按代理模式补齐缺失依赖；校验 AMD64/ARM64 专用核心并升级自动管理版本；保留手动内核。 |
| 下载与菜单 | 安装和更新支持 GitHub 加速列表及自定义 HTTPS 加速前缀，整合路由、DNS、面板设置，并改进宽窄终端布局。 |

此前 eBPF 版本已在 ImmortalWrt 真机隔离网络验证旁路由、本机、混合、TCP/UDP 及 DNS 策略；当前上游版本已在真机隔离环境重测 TUN IPv4/IPv6 TCP、UDP、DNS、严格来源筛选和 Ethernet 共存。

**OpenWrt 自动补依赖：** 启动时识别 APK／opkg，按已选模式和 nftables／iptables 后端安装实际缺少的工具与模块。Tun／Mix 检查 TUN，TProxy 检查对应后端，eBPF 继续按所选数据平面检查。仅使用设备配置的软件源；内核不匹配时停止并报错，不强制升级内核、不替换 dnsmasq，也不安装 OpenClash、LuCI 或 Ruby。

### eBPF 版本安装

OpenWrt、ImmortalWrt、Debian、Ubuntu、Alpine 均使用本 Fork 的 `dev` 分支。通过 SSH 登录设备，以 root 身份执行。安装管理脚本不会立即接管流量。

**GitHub 直连安装（网络畅通时）：**

```sh
export url='https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev'
curl -q -fL --proto '=https' --proto-redir '=https' --connect-timeout 8 --max-time 30 -o /tmp/install.sh "$url/install.sh" && sh /tmp/install.sh
```

如果 OpenWrt 尚未安装 curl，请先使用当前固件的软件源补齐（按设备的包管理器二选一）：

```sh
# APK
apk update && apk add curl ca-bundle
# opkg
opkg update && opkg install curl ca-bundle
```

Debian/Ubuntu 使用 `apt-get update && apt-get install curl ca-certificates`，Alpine 使用 `apk add curl ca-certificates`。推荐 curl；安装器仅接受支持证书验证及限制重定向的 GNU wget，不使用关闭证书验证的 BusyBox wget。

**中国大陆网络安装（GitHub 不通或速度很慢时）：**

以下命令在直连失败时依次尝试三个加速服务下载安装器，并启用安装阶段的自动回退。**执行即表示信任三个内置加速服务**；若只信任特定服务，请使用下方的自定义前缀方式。

```sh
(
  export url='https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev'
  export GITHUB_ACCEL_AUTO=1
  installer=$(mktemp /tmp/shellcrash-install.XXXXXX) || exit 1
  trap 'rm -f "$installer"' EXIT
  for proxy in '' https://gh-proxy.com/ https://ghfast.top/ https://ghproxy.net/; do
    echo "下载安装脚本：${proxy:-GitHub 直连}"
    if curl -q -fsSL --proto '=https' --proto-redir '=https' \
      --connect-timeout 8 --speed-limit 1024 --speed-time 10 --max-time 30 \
      -o "$installer" "${proxy}${url}/install.sh" && [ -s "$installer" ] &&
      [ "$(head -n 1 "$installer")" = '#!/bin/sh' ] && sh -n "$installer"; then
      if [ -n "$proxy" ]; then export github_accel=${proxy%/}; fi
      sh "$installer"
      exit $?
    fi
  done
  echo '所有安装源均下载失败，请检查网络或更换可信加速源。' >&2
  exit 1
)
```

安装脚本内置 `gh-proxy.com`、`ghfast.top`、`ghproxy.net` 列表，自动模式先试官方源，失败后优先尝试下载到安装器的加速源，再尝试其余服务。成功取得安装包的加速前缀会保存到更新设置中。镜像服务的实时可用性不作保证。

仅使用自己信任的第三方加速服务：它们传输需要以 root 运行的安装文件。HTTPS 验证服务连接，不代表第三方不能修改文件。网络正常时优先选择直连。也可仅使用一个自定义前缀（将域名替换为自己的可信服务）：

```sh
export url='https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev'
export GITHUB_ACCEL_AUTO=0
export github_accel='https://mirror.example.com'
curl -q -fL --proto '=https' --proto-redir '=https' --connect-timeout 8 --max-time 30 \
  -o /tmp/install.sh "$github_accel/$url/install.sh" && sh /tmp/install.sh
```

`GITHUB_ACCEL_AUTO=0` 不尝试其他内置加速源；未设置 `github_accel` 时仅使用直连。自定义前缀不要附加 GitHub URL。

按提示选择下载方式、安装位置和管理命令别名，执行 `. /etc/profile` 或重新登录，再运行所选别名（例如 `crash`）。已有 ShellCrash 安装请先备份配置，选择覆盖安装保留配置；不要切回旧上游更新源。

导入有效的 mihomo 配置文件或订阅后，按下方步骤启用 eBPF。首次启动 eBPF 时自动补齐依赖并下载匹配的核心。已自动管理的核心随脚本升级更新；手动安装的核心不被覆盖。

**GitHub 下载加速：** 进入 **更新/卸载 → 安装源（7）→ GitHub 加速（f）**，可选直连、内置加速源或自定义 HTTPS 前缀，例如 `https://mirror.example.com/`。填写前缀即可，程序会追加完整 GitHub URL。需要 `curl`；加速失败会回到原来源。原有 jsDelivr、Cloudflare 和自定义更新源仍可选；仓库 CDN 不提供 Release 资产，eBPF 核心使用 GitHub 加速设置，并在执行前核对预置的官方 SHA-256。只为脚本更新选择信任的加速服务。

### eBPF 透明代理（可选）

本版本的专用内核以 [sing-ebpf `fa247775343b`](https://github.com/CHIZI-0618/sing-ebpf/tree/fa247775343bbcdb0b19d782c1f183fb2e0a6382) 为基础，保留 DNS 策略、IPv6 保护与邻居修复。共享 TC 回程记录按宽限期及时回收；不会在共用接口上运行全局孤儿路由清理。已有自动管理的旧核心会在下次启动时升级，手动安装的核心不会被覆盖。当前 Mihomo Alpha 与 liuran001 的 Alpha 分支及 CHIZI sing-ebpf 后续提交已做过比对；涉及 nested PID 与 socket_assign 主机路由的后续变更尚未进入本核心，避免在未验证设备路由行为前改变运行路径。上游 UDP 批处理包装与 Mihomo 所用报文接口不兼容，当前没有宣称获得这项速度提升。

新增 `Ebpf` 路由模式，原有 Redir、Mix、TProxy、Tun、纯代理及主旁路模式保持不变。

1. 在核心管理中选择 Meta，然后在 **功能设置 → 路由模式** 按 `a`，选择仅 LAN/容器、仅本机或混合范围并确认。之后也可以用同一页的 **设置路由劫持范围（7）** 修改范围。
2. LAN/容器或混合模式默认探测 LAN 接口和直连网段。优先使用 OpenWrt 的 `lan` 设备，其次使用明确的 LAN 桥或唯一且可信的以太网接口。单臂旁路由只作为检测提示，不会改客户端网关。若检测有歧义，或要指定容器网桥，在 **路由模式 → 高级设置** 手动填写接口和源 CIDR，两项都要填。例如接口 `br-lan docker0`、网段 `192.168.1.0/24 172.17.0.0/16`。只有从匹配接口和网段、实际经设备转发的 TCP/UDP 才会被接管。
3. 本机默认使用 TC（仅默认出口的本机流量，不接管转发包）；可改用 cgroup v2。混合模式选择 cgroup 时必须指定不包含桥接容器的非根 cgroup 路径，避免容器 socket 在到达桥接接口前被重定向。
4. 保存并重启 ShellCrash。启动状态会检查实际 eBPF 入站就绪日志，失败不会回退到另一种透明代理。诊断文件为运行目录下的 `ebpf-start.log`；配置检测失败可查看 `error.yaml`。

**核心：** 在 Linux amd64（x86-64）和 arm64（AArch64）设备上，如果 ShellCrash 安装目录没有 `CrashCore.ebpf`，eBPF 启动时会从[最新兼容的 [eBPF 发布页](https://github.com/HUMANTIEN/ShellCrash/releases)下载对应架构的专用核心。下载时先校验压缩包的 SHA-256，再检查解压后核心的版本、架构及 eBPF/DNS 策略标签，并在 `.ebpf-core-release` 记录发布版本和未压缩核心的 SHA-256。后续启动时，仅当自动安装的核心版本已过期且校验值仍与记录一致，才会自动升级；之前固定发布版的原始核心也可在没有记录时被准确识别并升级。已是当前版本时不会重复下载。下载或校验失败时保留原核心。其他手动安装或修改过的核心不会被覆盖；普通核心不受影响。

进入 **更新／卸载 → 内核（2）→ Mihomo eBPF（8）**，按 `1` 查询 GitHub 并比对最新兼容核心，不下载核心文件；按 `2` 安装或更新。查询失败时保留已安装核心；手动安装或修改过的核心不会被覆盖。在 eBPF 模式下，**更新当前内核（7）** 也会更新专用核心。手动安装或修改过的核心不会被覆盖；更新在下次重启服务后生效。

其他系统或架构以及离线安装需手动将兼容的 `CrashCore.ebpf` 放入安装目录。也可从 Actions 的 **Build eBPF core** 下载 Linux amd64/arm64 构建产物（校验 `CrashCore.ebpf.sha256`），或从 [HUMANTIEN/mihomo](https://github.com/HUMANTIEN/mihomo) 自行编译 `with_gvisor,with_ebpf` 版本并保留 Go 构建信息。自动下载需要 `curl`、CA 证书、`gzip`、`sha256sum` 和用于检查构建标签的 `strings` 或 Go。

**Linux 依赖：** OpenWrt 及衍生系统自动识别 `apk` / `opkg`；Debian、Ubuntu 使用 APT，Alpine 使用 APK。仅补齐缺失依赖，不升级固件或系统内核。Debian/Ubuntu 仅安装与正在运行的内核精确匹配、实际包含缺失模块的独立模块包；发行版内核自带模块缺失、容器权限不足等情况会提示在宿主机修复。其他发行版需自行准备依赖。ImmortalWrt 已实测，Debian/Ubuntu/Alpine 的包管理流程与服务启动兼容性有回归测试，尚未在三者实机验证。

需要 Linux/Android root、系统内核的 BPF 支持、相应网络权限及 memlock。TC 需要 BPF 分类器（`CONFIG_NET_CLS_BPF`），cgroup 数据路径需要 cgroup v2 与 cgroup BPF。实际支持情况取决于设备内核及 SELinux/容器权限。LAN/容器的原有路由、转发、NAT 及安全策略仍由系统管理。IPv6 使用现有 IPv6 代理开关；DNS 使用核心 DNS 流程并遵守源网段策略，关闭 DNS 劫持时不接管 53 端口。

域名与规则分流由 Mihomo 执行，默认绕过私有目标地址；透明接管使用 eBPF。共享／混合模式通过受限的 INPUT 防火墙规则，为声明的下游接口和源网段开放混合端口，支持 HTTP、CONNECT、SOCKS5 TCP 与 UDP ASSOCIATE。局域网应用填写旁路由的 LAN IP 和「功能设置 → 端口设置」中的混合端口，认证沿用原代理账号密码。仅本机模式的混合端口监听回环。DNS 监听和 DNS 劫持范围保持各自设置。

**面板：** 在 **功能设置（2）→ 自定义端口及密钥（6）** 同页设置面板端口（5）、密码（6）和监听地址（7）。需要 LAN 访问时填写本机私有 IPv4，复用原面板密码。没有密码时请先设置，不能含控制字符或以空格结尾。重启后通过 `http://<旁路由 LAN 地址>:<面板端口>/ui/` 访问。仅本机监听时可使用 SSH 转发，例如 `ssh -L 9999:127.0.0.1:9999 root@<设备地址>`。自定义普通入站的监听地址和防火墙由用户管理；禁止同时配置其他透明代理入站。

停止服务或切换回原有路由模式后重启，mihomo 负责解除 eBPF 挂载及路由，并恢复共享接口运行期间临时调整的 ARP 公告设置，原有内核和转发方式恢复使用。

局域网面板开启时，ShellCrash 自动识别 OpenWrt fw4/nftables 或 iptables，在内核监听前仅向配置的 IPv4 代理源网段放行面板 TCP 端口。其他接口或源地址不会因此获得访问权限。不指定 IPv4 源网段、使用 `/0` 或无法安装规则时，不会启动 LAN 监听。仅本机代理模式也需要先保存明确的源网段才能开启 LAN 面板。系统防火墙重载后若选中客户端无法访问，重启 ShellCrash 重新安装放行规则。

**旁路由：** 将 LAN 客户端网关与 DNS 指向旁路由的 LAN 地址，DNS 端口为 53（无需把核心 1053 端口开放给 LAN），选择仅 LAN/容器或混合模式并填写实际入站接口及源 CIDR。开启下游 DNS 劫持后，选中客户端到旁路由地址的 TCP/UDP 53 查询同样进入核心的 DNS 分流。未选中客户端继续使用系统原有 DNS。

**手动安装核心（可选）：** 适用于离线设备或预下载核心。打开 [ShellCrash eBPF 发布页](https://github.com/HUMANTIEN/ShellCrash/releases)，选择最新的非草稿、非预发布 `ebpf-core-*` 版本，并下载对应架构的 `.gz` 核心及同版本 `.gz.sha256` 校验文件。核心发布使用 `latest=false`，GitHub 通用的 `/releases/latest/download` 地址不会指向这些核心。验证并解压：

```sh
sha256sum -c CrashCore.ebpf-linux-ARCH.gz.sha256
gzip -dc CrashCore.ebpf-linux-ARCH.gz > CrashCore.ebpf
chmod 755 CrashCore.ebpf
./CrashCore.ebpf -v
```

将 `ARCH` 替换为 `amd64` 或 `arm64`，再把 `CrashCore.ebpf` 放入 `$CRASHDIR/CrashCore.ebpf`，不要替换普通核心。

若要将手动安装的核心切回自动管理，请停止 ShellCrash，将专用核心及已有的 `.ebpf-core-release` 记录移至备份目录，再以 eBPF 模式启动。独立运行及源码编译见 [mihomo Fork](https://github.com/HUMANTIEN/mihomo)。

### Tailscale Exit Node（实验性，纯 eBPF）

先让路由器的 Tailscale 使用内核 TUN、启用并批准 Exit Node，保持 Tailscale 自身防火墙规则。在 **功能设置 → 路由模式 → 高级设置 → Tailscale 出口客户端／网段（8）** 填写来源 CIDR，例如 `100.100.88.0/24`；单个 IPv4 用 `/32`、单个 IPv6 用 `/128`，多个用空格分隔。CIDR 必须完全位于 `100.64.0.0/10` 或 `fd7a:115c:a1e0::/48` 内。使用 eBPF 的「仅 LAN/容器」范围，保存并重启 ShellCrash，然后让客户端选用此出口节点。留空并重启即关闭。不要把 `tailscale0` 手动填入 LAN 接口列表。

需支持 `ebpf_strict_source` 的专用核心。`tailscale0` 单独使用 TC `socket_assign`，LAN 保留 `packet_rewrite`，不会为 Exit Node 新增 TProxy 规则。仅接管从 `tailscale0` 进入且来源匹配的 TCP/UDP，由 Mihomo 规则决定直连或代理；私有地址默认绕过。不匹配的设备不经 ShellCrash 接管，是否仍可使用普通 Exit Node 由 Tailscale 决定。选择下游 DNS 劫持可能影响该客户端使用的 Tailnet DNS；如需保留，请关闭对应劫持。默认不生成 AAAA，IPv6 数据接管还受 IPv6 劫持开关和实际出口能力限制。这不是 Tailnet ACL 或防泄露防火墙。

### 游戏平台分流与雷神联动

**优化直连（`o`）**：进入 **配置文件管理 → 游戏平台分流（`f`）** 开启。ShellCrash 从订阅的平台规则匹配专用 `select` 组，只在生成配置中把 `SC-PLATFORM` 加到原组的代理列表首位。原规则、已有节点和 `steamCN` 国内分流保留；未匹配的平台才补充规则。显式单项设置和自定义规则仍优先。`SC-PLATFORM` 默认是 `SC-PLATFORM-OPTIMIZED`，不使用代理节点；如需恢复代理，可在原平台组选择原有节点，或在 `SC-PLATFORM` 选择通过 `b` 配置的备用组。已有的面板选择可能会恢复；若未走优化，在原平台组手动选一次 `SC-PLATFORM`。

在 Zashboard 中，请到 **代理 → 代理组** 搜索 `SC-PLATFORM`，展开后选择 `SC-PLATFORM-OPTIMIZED`、`DIRECT` 或已配置的备用组；它不是「节点池」里的订阅节点。找不到时，检查面板连接的是当前路由器的 Mihomo 控制器而非旧后端，清除搜索／文件夹筛选并刷新。也可以在 ShellCrash 的「游戏平台分流」按 `s` 切换运行中的出口，无需重启。为某个平台单独设定策略时，开启优化后也可显式选 `SC-PLATFORM`。

优化出口从直连解析和两个 DoH 服务（`doh.pub`、`doh.360.cn`）收集地址，对 TCP 443 进行有限并发的原域名 TLS 验证。探测不发送 HTTP 请求或客户端数据，不修改原握手；UDP 和其他端口沿用普通直连。没有可用地址时会失败，不保证平台登录、页面完整加载或对局体验。

不启用优化直连时，可在 **配置文件管理 → 游戏平台分流（f）→ 全局平台预设（a）** 选一个现有的 Mihomo 策略组并重启。Steam 商店／社区以及 Epic、EA、Ubisoft、Battle.net 的已知商店域名使用该组，Steam 内容下载默认 `DIRECT`。所有已被透明代理接管的 LAN 设备都能使用，不用逐台绑定，也不用雷神或 Tailscale。要求 Mihomo 规则模式、配置覆写开启，且 LAN 流量确实经过 ShellCrash。

单项设置优先于预设，显式自定义规则也保持原优先级。如果 Steam 下载直连不稳定，可单独给「Steam 内容下载」选同一策略组。关闭预设不删除单项设置。请使用有可用节点的策略组；可在订阅中用 `fallback` 组做故障切换。这是平台域名分流，不提供出口节点，也不保证所有登录域名、游戏对局或延迟改善。游戏下载的局域网缓存可另行使用 [LanCache](https://lancache.net/)，它不是商店访问代理。

同页的 **雷神联动（l）** 需 OpenWrt、eBPF 仅 LAN 模式和已安装的官方雷神插件（iptables TProxy 后端），以及 `jq`、`ip-full`、`iptables`、`iptables-restore`、`ipset`、`netstat`。填写所选设备的 IPv4 `/32`，例如 `pc=192.168.50.21/32`，在官方 APP 为该设备开启游戏会话，再启用联动并重启 ShellCrash。只有同时符合 LAN 接管范围、绑定设备、官方会话及平台规则的流量才交给雷神；其它流量走原规则。游戏 ID 可映射到已有 `RULE-SET`，会话变化无需重启核心。雷神最后一段仍用 TProxy，不接管 Tailnet 客户端，也不修改雷神账号或配置。新版的设备范围与清理逻辑有回归测试，不宣称真实游戏延迟或 UDP 对局已验证。

### 使用配置文件 DNS（关闭 DNS 覆写）

在 **功能设置 → DNS 设置** 选择 `b) 使用配置文件 DNS（关闭 DNS 覆写）`，保存后重启。ShellCrash 保留配置中的 DNS 设置，不再生成 MIX、Route 或 Redir 模式的 DNS 配置。切回原模式即可恢复 DNS 自动生成。

关闭覆写不等于关闭 DNS 流量劫持。通过同一菜单的 `c) DNS 流量劫持` 选择同时劫持、关闭、不劫持本机或仅劫持本机，这不会改变普通流量的代理范围。传统防火墙模式下须确保 DNS 劫持端口（菜单 `7`）对应实际可用的 DNS 服务；eBPF 模式使用核心内部 DNS 解析器（无需 DNS 监听端口）。订阅内 DNS 的通配监听地址会在生成配置中收窄到回环，端口与其他 DNS 设置保留；显式自定义覆写仍不允许非回环监听。若配置未启用 DNS，又不使用第三方 DNS 服务，请关闭 DNS 劫持。使用自定义 Fake-IP 范围时，传统模式中的常用端口限制和 CN IP 绕过设置可能影响流量接管，请按配置调整。


### eBPF 容器 DNS 策略与 AAAA 保护

在 **功能设置 → DNS 设置** 的 `d) 下游 DNS 按来源策略` 填写源网段，格式为 `CIDR=A 策略,AAAA 策略`，多项用空格分隔。例如：

```text
172.17.0.0/16=fake-ip,off 172.17.2.0/24=real-ip,fake-ip
```

此例的 `/16` 返回 Fake-IP A、不返回 AAAA；其中 `/24` 优先匹配，返回真实 A，并允许符合条件的 Fake-IP AAAA。网段必须已被下游接口和源 CIDR 接管，策略不会扩大代理范围。同页的 `e) 受劫持 DNS 的默认 AAAA 策略` 可单独保护本机和下游的受劫持查询；配置来源策略且默认选「沿用核心」时，未匹配下游的 AAAA 默认关闭。

`fake-ip` AAAA 仅在上游确认域名同时有 A 和 AAAA、DNS 配置已启用 IPv6 和 `fake-ip-range6`、eBPF IPv6 接管就绪且内核有可用 IPv6 出口路由时返回合成地址；否则返回无 AAAA 记录，不回退真实 IPv6。内核路由不等于公网可达。保护也会过滤 HTTPS/SVCB 地址提示，但不覆盖未接管的 DNS、DoH/DoT 或应用直接连接公网 IPv6。

此功能需要 `CrashCore.ebpf -v` 显示 `ebpf_dns_policy`。自动管理的核心按上述流程升级。旧的自定义核心仍可使用原有模式，但启用新策略前必须手动更新或切回自动管理的核心。

## :computer: 设备支持

ShellCrash 旨在兼容绝大多数基于 Linux 内核的网络设备：

* **路由器设备**：支持各种基于 OpenWrt 或其二次开发固件（如 小米路由、网件路由等设备）。
* **Linux 服务器**：支持运行标准 Linux/GNU发行版（如 Debian、CentOS、Armbian、Ubuntu 等）的设备。
* **第三方固件**：兼容 Padavan（保守模式）、潘多拉固件以及华硕/梅林固件。
* **其他设备**：兼容各种基于Linux/GNU或者Linux/busybox开发的设备。
* **Docker**：部分可能不兼容的设备（如群辉、PVE），支持docker环境运行。

> 如有本 Fork 的设备兼容问题，请提交 [Issue](https://github.com/HUMANTIEN/ShellCrash/issues)（附设备型号及 `uname -a` 输出，勿附订阅凭据）。上游交流：[Telegram 群组](https://t.me/ShellClash)。

---

## :hammer_and_wrench: 安装与升级

- **路由器、标准 Linux、Alpine 虚拟机：** 统一使用上方 [本 Fork 安装命令](#ebpf-版本安装)，中国大陆网络可选择安装加速列表。
- **已安装本 Fork：** `crash` → 更新与支持 → 更新管理脚本。升级后重启服务，自动管理的核心将按需更新。
- **容器：** 上游 [Docker 镜像](https://hub.docker.com/r/juewuy/shellcrash) 属于原版而非本 Fork。eBPF 需要宿主机内核支持及相应网络、BPF、命名空间或 cgroup 权限，不等同于普通容器安装。
- **离线核心：** 按上方手动核心安装步骤选择架构、下载并校验本 Fork Release。

---

## :book: 使用说明

安装完成后，在终端输入以下指令即可启动管理界面：

```shell
crash        # 启动脚本交互选单
crash -h     # 查看命令帮助列表
```

### 运行依赖说明
| 依赖组件 | 必要性 | 说明 |
| :--- | :--- | :--- |
| curl / wget | 必须 | 缺少时将无法进行节点保存、在线安装及更新操作 |
| iptables / nftables | 按模式 | 传统透明代理使用所选后端；eBPF 不依赖旧透明代理规则，开启 LAN 面板时仍需防火墙放行 |
| eBPF / TC / cgroup v2 | 按模式 | eBPF 依赖运行内核和选定数据平面的实际能力 |
| crontab | 较低 | 缺少时定时任务功能将失效 |
| net-tools | 极低 | 缺少时无法自动检测端口占用 |
| ubus / iproute-doc | 极低 | 缺少时无法自动获取本机 Host 地址 |

---

## :link: 相关链接
- 常见问题：[Juewuy's Blog](https://juewuy.github.io/chang-jian-wen-ti/)
- 本 Fork：[专用核心发布](https://github.com/HUMANTIEN/ShellCrash/releases) · [问题反馈](https://github.com/HUMANTIEN/ShellCrash/issues)
- 上游：[Juewuy/ShellCrash](https://github.com/juewuy/ShellCrash) · [CHIZI-0618/sing-ebpf](https://github.com/CHIZI-0618/sing-ebpf)
- 交流反馈：[Telegram 讨论组](https://t.me/ShellClash)

---

## :scroll: 许可协议

本项目采用[GNU通用公共许可证第3.0版](LICENSE.txt)授权。

---

## :airplane: 机场推荐

- [**大米**](https://1s.bigmeok.me/user#/register?code=2PuWY9I7)，群友力荐，流媒体解锁，月付推荐。
