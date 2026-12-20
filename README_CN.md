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

**OpenWrt 自动补依赖：** 启动时识别 APK／opkg，按已选模式和 nftables／iptables 后端安装实际缺少的工具与模块。Tun／Mix 检查 TUN，TProxy 检查对应后端，eBPF 继续按所选数据平面检查。仅使用设备配置的软件源；内核不匹配时停止并报错，不强制升级内核、不替换 dnsmasq，也不安装 OpenClash、LuCI 或 Ruby。

### eBPF 版本安装

本 Fork 的 eBPF 功能位于 `dev` 分支。通过 SSH 登录设备并切换到 root，使用以下命令安装（不要使用上游仓库的安装地址）：

```sh
export url='https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev'
curl -fsSL "$url/install.sh" -o /tmp/install.sh && sh /tmp/install.sh
```

仅有 wget 的设备可使用：

```sh
export url='https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev'
wget -O /tmp/install.sh "$url/install.sh" && sh /tmp/install.sh
```

按提示选择安装位置和管理命令别名，执行 `. /etc/profile` 或重新登录，再运行所选别名（例如 `crash`）。已有 ShellCrash 安装请先备份配置并停止服务，再通过此 Fork 的安装/升级流程更新；不要切回上游更新源，否则可能覆盖新增功能。

导入有效的 mihomo 配置文件或订阅后，按下方步骤启用 eBPF。OpenWrt 首次启动 eBPF 时自动补齐依赖并下载匹配的核心；不是安装时就接管流量。

**GitHub 下载加速：** 进入 **更新/卸载 → 安装源（7）→ GitHub 加速（f）**，可选直连、内置加速源或自定义 HTTPS 前缀，例如 `https://mirror.example.com/`。填写前缀即可，程序会追加完整 GitHub URL。需要 `curl`；加速失败会回到原来源。原有 jsDelivr、Cloudflare 和自定义更新源仍可选；仓库 CDN 不提供 Release 资产，eBPF 核心使用 GitHub 加速设置，并在执行前核对预置的官方 SHA-256。只为脚本更新选择信任的加速服务。

### eBPF 透明代理（可选）

本版本的专用内核采用 [sing-ebpf v0.1.0-beta.6](https://github.com/CHIZI-0618/sing-ebpf/tree/v0.1.0-beta.6) 上游后端，包括 TC UDP 查找兼容回退和运行时诊断改进；原有 DNS 策略、IPv6 保护与邻居修复保留。已有自动管理的旧核心会在下次启动时升级，手动安装的核心不会被覆盖。

新增 `Ebpf` 路由模式，原有 Redir、Mix、TProxy、Tun、纯代理及主旁路模式保持不变。

1. 在核心管理中选择 Meta，然后在 **功能设置 → 路由模式** 选择 eBPF。仍用同一页的 **设置路由劫持范围（7）** 切换仅 LAN/容器、仅本机或混合模式。
2. LAN/容器或混合模式默认探测 LAN 接口和直连网段。优先使用 OpenWrt 的 `lan` 设备，其次使用明确的 LAN 桥或唯一且可信的以太网接口。单臂旁路由只作为检测提示，不会改客户端网关。若检测有歧义，或要指定容器网桥，在 **路由模式 → 高级设置** 手动填写接口和源 CIDR，两项都要填。例如接口 `br-lan docker0`、网段 `192.168.1.0/24 172.17.0.0/16`。只有从匹配接口和网段、实际经设备转发的 TCP/UDP 才会被接管。
3. 本机默认使用 TC（仅默认出口的本机流量，不接管转发包）；可改用 cgroup v2。混合模式选择 cgroup 时必须指定不包含桥接容器的非根 cgroup 路径，避免容器 socket 在到达桥接接口前被重定向。
4. 保存并重启 ShellCrash。启动状态会检查实际 eBPF 入站就绪日志，失败不会回退到另一种透明代理。诊断文件为运行目录下的 `ebpf-start.log`；配置检测失败可查看 `error.yaml`。

**核心：** 在 Linux amd64（x86-64）和 arm64（AArch64）设备上，如果 ShellCrash 安装目录没有 `CrashCore.ebpf`，eBPF 启动时会从[固定版本的 eBPF 发布页](https://github.com/HUMANTIEN/ShellCrash/releases/tag/ebpf-core-918398a227f4)下载对应架构的专用核心。下载时先校验压缩包的 SHA-256，再检查解压后核心的版本、架构及 eBPF/DNS 策略标签，并在 `.ebpf-core-release` 记录发布版本和未压缩核心的 SHA-256。后续启动时，仅当自动安装的核心版本已过期且校验值仍与记录一致，才会自动升级；之前固定发布版的原始核心也可在没有记录时被准确识别并升级。已是当前版本时不会重复下载。下载或校验失败时保留原核心。其他手动安装或修改过的核心不会被覆盖；普通核心不受影响。

其他系统或架构以及离线安装需手动将兼容的 `CrashCore.ebpf` 放入安装目录。也可从 Actions 的 **Build eBPF core** 下载 Linux amd64/arm64 构建产物（校验 `CrashCore.ebpf.sha256`），或从 [HUMANTIEN/mihomo](https://github.com/HUMANTIEN/mihomo) 自行编译 `with_gvisor,with_ebpf` 版本并保留 Go 构建信息。自动下载需要 `curl`、CA 证书、`gzip`、`sha256sum` 和用于检查构建标签的 `strings` 或 Go。

**Linux 依赖：** OpenWrt 及衍生系统自动识别 `apk` / `opkg`；Debian、Ubuntu 使用 APT，Alpine 使用 APK。仅补齐缺失依赖，不升级固件或系统内核。Debian/Ubuntu 仅安装与正在运行的内核精确匹配、实际包含缺失模块的独立模块包；发行版内核自带模块缺失、容器权限不足等情况会提示在宿主机修复。其他发行版需自行准备依赖。ImmortalWrt 已实测，Debian/Ubuntu/Alpine 的包管理流程与服务启动兼容性有回归测试，尚未在三者实机验证。

需要 Linux/Android root、系统内核的 BPF 支持、相应网络权限及 memlock。TC 需要 BPF 分类器（`CONFIG_NET_CLS_BPF`），cgroup 数据路径需要 cgroup v2 与 cgroup BPF。实际支持情况取决于设备内核及 SELinux/容器权限。LAN/容器的原有路由、转发、NAT 及安全策略仍由系统管理。IPv6 使用现有 IPv6 代理开关；DNS 使用核心 DNS 流程并遵守源网段策略，关闭 DNS 劫持时不接管 53 端口。

此模式不添加 ShellCrash 的 iptables/nftables 透明代理规则、传统 MAC/端口过滤、CN IP 内核绕过或虚拟机劫持规则；域名/规则分流仍由 mihomo 执行。默认绕过私有目标地址。内置混合端口和 DNS 仍只监听本机。

**面板：** 在 **功能设置（2）→ 自定义端口及密钥（6）** 同页设置面板端口（5）、密码（6）和监听地址（7）。需要 LAN 访问时填写本机私有 IPv4，复用原面板密码。没有密码时请先设置，不能含控制字符或以空格结尾。重启后通过 `http://<旁路由 LAN 地址>:<面板端口>/ui/` 访问。仅本机监听时可使用 SSH 转发，例如 `ssh -L 9999:127.0.0.1:9999 root@<设备地址>`。自定义普通入站的监听地址和防火墙由用户管理；禁止同时配置其他透明代理入站。

停止服务或切换回原有路由模式后重启，mihomo 负责解除 eBPF 挂载及路由，并恢复共享接口运行期间临时调整的 ARP 公告设置，原有内核和转发方式恢复使用。

局域网面板开启时，ShellCrash 自动识别 OpenWrt fw4/nftables 或 iptables，在内核监听前仅向配置的 IPv4 代理源网段放行面板 TCP 端口。其他接口或源地址不会因此获得访问权限。不指定 IPv4 源网段、使用 `/0` 或无法安装规则时，不会启动 LAN 监听。仅本机代理模式也需要先保存明确的源网段才能开启 LAN 面板。系统防火墙重载后若选中客户端无法访问，重启 ShellCrash 重新安装放行规则。

**旁路由：** 将 LAN 客户端网关与 DNS 指向旁路由的 LAN 地址，DNS 端口为 53（无需把核心 1053 端口开放给 LAN），选择仅 LAN/容器或混合模式并填写实际入站接口及源 CIDR。开启下游 DNS 劫持后，选中客户端到旁路由地址的 TCP/UDP 53 查询同样进入核心的 DNS 分流。未选中客户端继续使用系统原有 DNS。

**手动安装核心（可选）：** 适用于预下载、离线安装或自定义编译。将以下命令在有网络的 Linux 设备上执行：

```sh
(
  set -e
  case "$(uname -m)" in
    x86_64|amd64) arch=amd64 ;;
    aarch64|arm64) arch=arm64 ;;
    *) echo '没有对应的预编译核心' >&2; exit 1 ;;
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

将文件复制到实际 ShellCrash 安装目录（`$CRASHDIR/CrashCore.ebpf`），不要替换普通核心。若要将手动安装的核心切回自动管理，请停止 ShellCrash，将专用核心及已有的 `.ebpf-core-release` 记录移至备份目录，再以 eBPF 模式启动。跨架构预下载时手动选择目标架构的资产。独立运行及源码编译见 [mihomo Fork](https://github.com/HUMANTIEN/mihomo)。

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

> 更多设备支持，请提交 [Issue](https://github.com/juewuy/ShellCrash/issues) 或前往 [Telegram 群组](https://t.me/ShellClash) 反馈（请附上设备型号及 `uname -a` 命令的输出信息）。

---

## :hammer_and_wrench: 安装指南

> 本 Fork 请使用上方 [eBPF 版本安装](#ebpf-版本安装)。以下为上游 ShellCrash 的通用安装参考，不包含本 Fork 的新增功能。

> [!TIP]
> 若遇到连接失败或SSL相关问题，请尝试切换至其他安装镜像站。

### 前置条件
1. 确保设备已开启 **SSH** 并获得 **Root 权限**（带图形介面的 Linux 系统可直接使用终端）。
2. 使用 SSH 工具（如 Putty、JuiceSSH、或系统自带终端）连接至设备。

### :penguin: 标准 Linux 设备安装

> [!IMPORTANT]
> 请以 root 用户进行安装。

> 使用 wget 安装（jsDelivr CDN 源）
```sh
export url='https://testingcf.jsdelivr.net/gh/juewuy/ShellCrash@master' \
  && wget -q --no-check-certificate -O /tmp/install.sh $url/install.sh \
  && bash /tmp/install.sh \
  && . /etc/profile &> /dev/null
```

> 或使用 curl 安装（作者私人源）

```sh
export url='https://gh.jwsc.eu.org/master' \
  && bash -c "$(curl -kfsSl $url/install.sh)" \
  && . /etc/profile &> /dev/null
```

### :satellite: 路由器设备安装

**使用 `curl` 安装：**
> GitHub 源（推荐海外环境或具备代理环境使用）
```sh
export url='https://raw.githubusercontent.com/juewuy/ShellCrash/master' \
  && sh -c "$(curl -kfsSl $url/install.sh)" \
  && . /etc/profile &> /dev/null
```

> 或 jsDelivr CDN 源

```sh
export url='https://testingcf.jsdelivr.net/gh/juewuy/ShellCrash@master' \
  && sh -c "$(curl -kfsSl $url/install.sh)" \
  && . /etc/profile &> /dev/null
```

> 或作者私人源
```sh
export url='https://gh.jwsc.eu.org/master' \
  && sh -c "$(curl -kfsSl $url/install.sh)" \
  && . /etc/profile &> /dev/null
```

**使用 `wget` 安装：**
> GitHub 源（推荐海外环境或具备代理环境使用）
```sh
export url='https://raw.githubusercontent.com/juewuy/ShellCrash/master' \
  && wget -q --no-check-certificate -O /tmp/install.sh $url/install.sh \
  && sh /tmp/install.sh \
  && . /etc/profile &> /dev/null
```

> 或 jsDelivr CDN 源
```sh
export url='https://testingcf.jsdelivr.net/gh/juewuy/ShellCrash@master' \
  && wget -q --no-check-certificate -O /tmp/install.sh $url/install.sh \
  && sh /tmp/install.sh \
  && . /etc/profile &> /dev/null
```

### :pager: 老旧设备使用低版本 `wget` 安装

> 作者私人 http 内测源
```sh
export url='http://t.jwsc.eu.org' \
  && wget -q -O /tmp/install.sh $url/install.sh \
  && sh /tmp/install.sh \
  && . /etc/profile &> /dev/null
```


### :cloud: 虚拟机
- **Alpine Linux 虚拟机**：强烈建议使用 Alpine 镜像以获得最佳兼容性
```sh
# 安装必要依赖
apk add --no-cache wget openrc ca-certificates tzdata nftables iproute2 dcron

# 执行安装命令
export url='https://testingcf.jsdelivr.net/gh/juewuy/ShellCrash@master' \
  && wget -q --no-check-certificate -O /tmp/install.sh $url/install.sh \
  && sh /tmp/install.sh \
  && . /etc/profile &> /dev/null
```

 ### :whale: Docker 

 请访问官方 Docker 镜像：

- [ShellCrash on Docker Hub](https://hub.docker.com/r/juewuy/shellcrash)


### :package: 本地安装

若无法进行在线安装，请参照以下指南执行本地安装：

- [本地安装ShellCrash教程 | Juewuy's Blog](https://juewuy.github.io/bdaz)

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
| iptables / nftables | 重要 | 缺少时仅能运行于纯淨模式 |
| crontab | 较低 | 缺少时定时任务功能将失效 |
| net-tools | 极低 | 缺少时无法自动检测端口占用 |
| ubus / iproute-doc | 极低 | 缺少时无法自动获取本机 Host 地址 |

---

## :link: 相关链接
- 常见问题：[Juewuy's Blog](https://juewuy.github.io/chang-jian-wen-ti/)
- 更新日志：[Release History](https://github.com/juewuy/ShellCrash/releases)
- 交流反馈：[Telegram 讨论组](https://t.me/ShellClash)

---

## :scroll: 许可协议

本项目采用[GNU通用公共许可证第3.0版](LICENSE.txt)授权。

---

## :airplane: 机场推荐

- [**大米**](https://1s.bigmeok.me/user#/register?code=2PuWY9I7)，群友力荐，流媒体解锁，月付推荐。
