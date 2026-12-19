#!/bin/sh
# Copyright (C) Juewuy

if [ "${1:-}" = --standalone ]; then
    CRASHDIR=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd) || exit 1
    . "$CRASHDIR/libs/get_config.sh"
    . "$CRASHDIR/libs/check_cmd.sh"
    . "$CRASHDIR/libs/logger.sh"
fi
if [ "${redir_mod:-}" != Ebpf ] && [ -f /etc/openwrt_release ]; then
    . "$CRASHDIR/libs/openwrt_dependencies.sh" || exit 1
    [ -n "${firewall_mod:-}" ] || firewall_mod=$(shellcrash_default_firewall)
    if [ "${firewall_area:-}" = 5 ]; then
        openwrt_check_dependencies || exit 1
    fi
fi

#停止旧的IPv6前缀监听，避免防火墙重建期间并发更新
[ -f "$CRASHDIR"/starts/fw_ipv6_watch.sh ] && /bin/sh "$CRASHDIR"/starts/fw_ipv6_watch.sh stop
# eBPF 的透明代理与路由由 mihomo 管理，禁止叠加旧防火墙劫持。
if [ "$redir_mod" = Ebpf ]; then
    touch "$TMPDIR"/ebpf-started
    if [ -n "${ebpf_controller_host:-}" ]; then
        (
            umask 077
            printf '%s:%s\n' "$ebpf_controller_host" "$db_port" >"$TMPDIR/ebpf-controller" &&
                printf '%s\n' "$secret" >"$TMPDIR/ebpf-controller.secret"
        ) || exit 1
    else
        rm -f "$TMPDIR/ebpf-controller" "$TMPDIR/ebpf-controller.secret"
    fi
    return 0 2>/dev/null || exit 0
fi
rm -f "$TMPDIR/ebpf-started" "$TMPDIR/ebpf-controller" "$TMPDIR/ebpf-controller.secret"
#获取局域网host地址
. "$CRASHDIR"/starts/fw_getlanip.sh && getlanip
#缺省值
[ -z "$macfilter_type" ] && macfilter_type='黑名单'
[ -z "$common_ports" ] && common_ports='ON'
[ -z "$multiport" ] && multiport='22,80,443,8080,8443'
[ "$common_ports" = "ON" ] && ports="-m multiport --dports $multiport"
[ -z "$redir_mod" ] && [ "$USER" = "root" -o "$USER" = "admin" ] && redir_mod='Redir'
[ -z "$dns_mod" ] && dns_mod='redir_host'
[ -z "$redir_mod" ] && firewall_area='4'
. "$CRASHDIR"/libs/dns_hijack.sh

#设置策略路由
[ "$firewall_area" != 4 ] && {
    [ "$redir_mod" = "Tproxy" ] && ip route add local default dev lo table $table 2>/dev/null
    [ "$redir_mod" = "Tun" -o "$redir_mod" = "Mix" ] && {
        i=1
        while [ -z "$(ip route list | grep utun)" -a "$i" -le 29 ]; do
            sleep 1
            i=$((i + 1))
        done
        if [ -z "$(ip route list | grep utun)" ]; then
            logger "找不到tun模块，放弃启动tun相关防火墙规则！" 31
        else
            ip route add default dev utun table $table && tun_statu=true
        fi
    }
    [ "$firewall_area" = 5 ] && ip route add default via $bypass_host table $table 2>/dev/null
    [ "$redir_mod" != "Redir" ] && ip rule add fwmark $fwmark table $table 2>/dev/null
}
#添加ipv6路由
[ "$ipv6_redir" = "ON" -a "$firewall_area" -le 3 ] && {
    [ "$redir_mod" = "Tproxy" ] && ip -6 route add local default dev lo table $((table + 1)) 2>/dev/null
    [ -n "$(ip route list | grep utun)" ] && ip -6 route add default dev utun table $((table + 1)) 2>/dev/null
    [ "$redir_mod" != "Redir" ] && ip -6 rule add fwmark $fwmark table $((table + 1)) 2>/dev/null
}
#判断代理用途
[ "$firewall_area" = 2 -o "$firewall_area" = 3 ] && local_proxy=true
[ "$firewall_area" = 1 -o "$firewall_area" = 3 -o "$firewall_area" = 5 ] && {
	lan_proxy=true
	#检查IP转发
	[ "$(cat /proc/sys/net/ipv4/ip_forward)" = "0" ] && echo 'net.ipv4.ip_forward = 1' >>/etc/sysctl.conf && sysctl -w net.ipv4.ip_forward=1
}
#防火墙配置
[ "$firewall_mod" = 'iptables' ] && . "$CRASHDIR"/starts/fw_iptables.sh && start_iptables
[ "$firewall_mod" = 'nftables' ] && . "$CRASHDIR"/starts/fw_nftables.sh && start_nftables
#动态更新nftables中的IPv6局域网前缀集合
[ "$firewall_mod" = 'nftables' -a "$ipv6_redir" = "ON" ] &&
    /bin/sh "$CRASHDIR"/starts/fw_ipv6_watch.sh start
#修复部分虚拟机dns查询失败的问题
dns_hijack_enabled local && [ "$dns_mod" != custom ] && [ "$local_proxy" = true ] && [ -z "$(grep '127.0.0.1' /etc/resolv.conf 2>/dev/null)" ] && [ "$systype" != 'container' ] && {
    line=$(grep -n 'nameserver' /etc/resolv.conf | awk -F: 'FNR==1{print $1}')
    sed -i "$line i\nameserver 127.0.0.1 #shellcrash-dns-repair" /etc/resolv.conf >/dev/null 2>&1
}
#移除openwrt-dnsmasq的DNS重定向：保留 ON 的旧行为，LOCAL 不修改局域网 DNS。
{ [ "${dns_redir:-ON}" = ON ] || { [ "$dns_redir" = LAN ] && dns_hijack_active; }; } &&
    [ "$(uci get dhcp.@dnsmasq[0].dns_redirect 2>/dev/null)" = 1 ] && {
        uci del dhcp.@dnsmasq[0].dns_redirect
        uci commit dhcp.@dnsmasq[0]
}
