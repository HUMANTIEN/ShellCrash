#!/bin/sh
# Copyright (C) Juewuy

#初始化目录
[ -z "$CRASHDIR" ] && CRASHDIR=$(
    cd $(dirname $0)
    cd ..
    pwd
)
. "$CRASHDIR"/libs/get_config.sh
[ -z "$BINDIR" -o -z "$TMPDIR" -o -z "$COMMAND" ] && . "$CRASHDIR"/init.sh >/dev/null 2>&1
[ ! -d "$TMPDIR" ] && mkdir -p "$TMPDIR"

#当上次启动失败时终止自启动
[ -f "$CRASHDIR"/.start_error ] && exit 1
#加载工具
. "$CRASHDIR"/libs/check_cmd.sh
. "$CRASHDIR"/libs/check_target.sh
. "$CRASHDIR"/libs/logger.sh
. "$CRASHDIR"/libs/web_get_bin.sh
. "$CRASHDIR"/libs/compare.sh
. "$CRASHDIR"/starts/check_geo.sh
. "$CRASHDIR"/starts/check_core.sh
#缺省值
[ -z "$redir_mod" ] && [ "$USER" = "root" -o "$USER" = "admin" ] && redir_mod='Redir'
[ -z "$dns_mod" ] && dns_mod='redir_host'
[ -z "$redir_mod" ] && firewall_area='4'
routing_mark=$((fwmark + 2))

set_udp_buffer_limit() {
    [ "$udp_buffer" = "ON" ] || return 0

    udp_buffer_limit=16777216
    #同时提高上限与默认值：部分Mihomo/quic-go构建不显式setsockopt，仅继承default
    for udp_buffer_file in /proc/sys/net/core/rmem_max /proc/sys/net/core/wmem_max \
        /proc/sys/net/core/rmem_default /proc/sys/net/core/wmem_default; do
        [ -w "$udp_buffer_file" ] || continue
        udp_buffer_current=$(cat "$udp_buffer_file" 2>/dev/null)
        case "$udp_buffer_current" in
            '' | *[!0-9]*) continue ;;
        esac
        [ "$udp_buffer_current" -lt "$udp_buffer_limit" ] &&
            printf '%s\n' "$udp_buffer_limit" >"$udp_buffer_file"
    done
    unset udp_buffer_limit udp_buffer_file udp_buffer_current
}

makehtml() { #生成面板跳转文件
    cat >"$BINDIR"/ui/index.html <<EOF
<!DOCTYPE html>
<html lang="en">
<meta http-equiv="Cache-Control" content="no-cache, no-store, must-revalidate">
<meta http-equiv="Pragma" content="no-cache">
<meta http-equiv="Expires" content="0">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>ShellCrash面板提示</title>
</head>
<body>
    <div style="text-align: center; margin-top: 50px;">
        <h1>您还未安装本地面板</h1>
        <h3>请在脚本更新功能中(9-4)安装<br>或者使用在线面板：</h3>
        <h4>请复制当前地址/ui(不包括)前面的内容，填入url位置即可连接</h3>
        <a href="http://board.zash.run.place" style="font-size: 24px;">Zashboard面板(推荐)<br></a>
        <a style="font-size: 21px;"><br>如已安装，请使用Ctrl+F5强制刷新此页面！<br></a>
    </div>
</body>
</html
EOF
}
catpac() { #生成pac文件
    #获取本机host地址
    [ -n "$host" ] && host_pac=$host
    [ -z "$host_pac" ] && host_pac=$(ubus call network.interface.lan status 2>&1 | grep \"address\" | grep -oE '[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}')
    [ -z "$host_pac" ] && host_pac=$(ip a 2>&1 | grep -w 'inet' | grep 'global' | grep -E ' 1(92|0|72)\.' | sed 's/.*inet.//g' | sed 's/\/[0-9][0-9].*$//g' | head -n 1)
    cat >"$TMPDIR"/shellcrash_pac <<EOF
function FindProxyForURL(url, host) {
    if (
        isInNet(host, "0.0.0.0", "255.0.0.0")||
        isInNet(host, "10.0.0.0", "255.0.0.0")||
        isInNet(host, "127.0.0.0", "255.0.0.0")||
        isInNet(host, "224.0.0.0", "224.0.0.0")||
        isInNet(host, "240.0.0.0", "240.0.0.0")||
        isInNet(host, "172.16.0.0",  "255.240.0.0")||
        isInNet(host, "192.168.0.0", "255.255.0.0")||
        isInNet(host, "169.254.0.0", "255.255.0.0")
    )
        return "DIRECT";
    else
        return "PROXY $host_pac:$mix_port; DIRECT; SOCKS5 $host_pac:$mix_port"
}
EOF
    compare "$TMPDIR"/shellcrash_pac "$BINDIR"/ui/pac
    [ "$?" = 0 ] && rm -rf "$TMPDIR"/shellcrash_pac || mv -f "$TMPDIR"/shellcrash_pac "$BINDIR"/ui/pac
}

#检测网络连接
[ "$network_check" != "OFF" ] && [ ! -f "$TMPDIR"/crash_start_time ] && ckcmd ping && . "$CRASHDIR"/starts/check_network.sh && check_network
[ ! -d "$BINDIR"/ui ] && mkdir -p "$BINDIR"/ui
[ -z "$crashcore" ] && crashcore=meta
#按需提高UDP套接字缓冲上限，改善Hysteria2等QUIC协议的吞吐
set_udp_buffer_limit
#执行条件任务
[ -s "$TASKCFGDIR"/bfstart ] && . "$TASKCFGDIR"/bfstart
if [ "$redir_mod" = Ebpf ]; then
    . "$CRASHDIR"/libs/ebpf_config.sh
    . "$CRASHDIR"/libs/ebpf_core.sh
    . "$CRASHDIR"/libs/ebpf_dependencies.sh
    . "$CRASHDIR"/libs/ebpf_runtime.sh
    . "$CRASHDIR"/libs/ebpf_lan.sh || exit 1
    # On a fresh Linux install, dependency preparation may supply iproute2.
    if [ -z "$firewall_area" ] && ebpf_lan_is_auto; then firewall_area=1; fi
    if ebpf_lan_is_auto && [ "$firewall_area" != 2 ] && ! command -v ip >/dev/null; then
        ebpf_dependencies_prepare || exit 1
    fi
    if ! ebpf_lan_resolve; then
        logger 'eBPF: 无法安全检测到局域网接口和来源网段，请在设置中手动填写。' 31
        exit 1
    fi
    [ "$ebpf_lan_kind" != one-arm ] || logger "eBPF: 单臂旁路由候选 $ebpf_interfaces，仅为检测结果，不会修改客户端网关。" 33
    ebpf_validate_config && ebpf_dependencies_prepare && ebpf_preflight || exit 1
    rm -f "$TMPDIR"/ebpf.status "$TMPDIR"/ebpf-start.log
fi
# The selected mode is known now; do not install modules for unused modes.
if [ "$redir_mod" != Ebpf ] && [ -f /etc/openwrt_release ]; then
    . "$CRASHDIR/libs/openwrt_dependencies.sh" || exit 1
    [ -n "$firewall_mod" ] || firewall_mod=$(shellcrash_default_firewall)
    openwrt_check_dependencies || exit 1
fi
# Do not silently discard explicitly selected platform rules when changing cores.
if [ -r "$CRASHDIR/libs/platform_routing.sh" ]; then
    . "$CRASHDIR/libs/platform_routing.sh" || exit 1
    if platform_routing_enabled && { [ "$crashcore" != meta ] || [ "$disoverride" = 1 ]; }; then
        logger '游戏平台分流需要 Mihomo 和配置覆写；请在配置文件管理中清除这些策略，或切回 Mihomo。' 31
        exit 1
    fi
fi
#检查内核配置文件
if [ ! -f "$core_config" ]; then
    if [ -n "$Url" -o -n "$Https" ]; then
        logger "未找到配置文件，正在下载！" 33
        . "$CRASHDIR"/starts/core_config.sh && get_core_config
    else
        logger "未找到配置文件链接，请先导入配置文件！" 31
        exit 1
    fi
fi
#检查dashboard文件
if [ -f "$CRASHDIR"/ui/CNAME -a ! -f "$BINDIR"/ui/CNAME ]; then
    cp -rf "$CRASHDIR"/ui "$BINDIR"
fi
[ ! -s "$BINDIR"/ui/index.html ] && makehtml #如没有面板则创建跳转界面
catpac                                       #生成pac文件
#内核及内核配置文件检查
[ "$CRASHDIR" != "$BINDIR" ] && {
    mkdir -p "$BINDIR"/providers
    ln -sf "$CRASHDIR"/providers/* "$BINDIR"/providers/
}
if echo "$crashcore" | grep -q 'singbox'; then
    . "$CRASHDIR"/starts/singbox_check.sh && singbox_check
    [ -d "$TMPDIR"/jsons ] && rm -rf "$TMPDIR"/jsons/* || mkdir -p "$TMPDIR"/jsons #准备目录
    if [ "$disoverride" != "1" ]; then
        . "$CRASHDIR"/starts/singbox_modify.sh && modify_json || exit 1
    else
        ln -sf "$core_config" "$TMPDIR"/jsons/config.json
    fi
else
    . "$CRASHDIR"/starts/clash_check.sh && clash_check || exit 1
    if [ "$disoverride" != "1" ]; then
        . "$CRASHDIR"/starts/clash_modify.sh && modify_yaml || exit 1
    else
        ln -sf "$core_config" "$TMPDIR"/config.yaml
    fi
fi
# The LAN API must not listen until its source guard is in place. Use the
# resolved LAN profile from this pre-start process, including auto detection.
if [ "$redir_mod" = Ebpf ]; then
    touch "$TMPDIR/ebpf-started" || exit 1
    if [ -n "${ebpf_controller_host:-}" ]; then
        . "$CRASHDIR/libs/ebpf_controller_firewall.sh" || exit 1
        touch "$TMPDIR/ebpf-controller-firewall" || exit 1
        if ! ebpf_controller_firewall_allow; then
            logger 'eBPF: 无法限制局域网面板的访问范围。请检查防火墙、IPv4 代理网段（不能为 /0）或关闭局域网面板。' 31
            exit 1
        fi
    fi
    . "$CRASHDIR/libs/ebpf_proxy.sh" || exit 1
    if [ "$firewall_area" != 2 ]; then
        touch "$TMPDIR/ebpf-proxy-firewall" || exit 1
        if ! ebpf_proxy_firewall_allow; then
            logger 'eBPF: 无法限制混合代理端口的 LAN 访问范围。请检查防火墙、下游接口和来源 CIDR。' 31
            exit 1
        fi
    else
        ebpf_proxy_firewall_cleanup || exit 1
        rm -f "$TMPDIR/ebpf-proxy-firewall"
    fi
fi
#检查下载cnip绕过相关文件
[ "$redir_mod" != Ebpf ] && [ "$cn_ip_route" = "ON" ] && [ "$dns_mod" != "fake-ip" ] && {
    [ "$firewall_mod" = nftables ] || ckcmd ipset && {
        . "$CRASHDIR"/starts/check_cnip.sh
        ck_cn_ipv4
        [ "$ipv6_redir" = "ON" ] && ck_cn_ipv6
    }
}
#添加shellcrash用户
[ "$firewall_area" = 2 ] || [ "$firewall_area" = 3 ] || [ "$(cat /proc/1/comm)" = "systemd" ] &&
    ! grep -q '^shellcrash:[^:]*:0:' /etc/passwd 2>/dev/null && {
    ckcmd userdel && userdel shellcrash 2>/dev/null
    sed -i '/0:7890/d' /etc/passwd
    sed -i '/x:7890/d' /etc/group
    if ckcmd useradd; then
        useradd shellcrash -u 7890
        sed -Ei s/7890:7890/0:7890/g /etc/passwd
    else
        echo "shellcrash:x:0:7890:::" >>/etc/passwd
    fi
}
#加载系统内核组件
[ ! -f /etc/openwrt_release ] && { [ "$redir_mod" = "Tun" ] || [ "$redir_mod" = "Mix" ]; } && ckcmd modprobe && modprobe tun 2>/dev/null
#清理debug日志
rm -rf /tmp/ShellCrash/debug.log
rm -rf "$CRASHDIR"/debug.log
exit 0
