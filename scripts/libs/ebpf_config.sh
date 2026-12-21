#!/bin/sh
# Copyright (C) Juewuy

# The shell config contains whitespace-separated tokens, not YAML fragments.
ebpf_validate_config() (
    ebpf_config_error() { echo "eBPF: $*" >&2; return 1; }
    [ "$crashcore" = meta ] || { ebpf_config_error '需要先选择 Meta 内核'; exit 1; }
    [ "$disoverride" != 1 ] || { ebpf_config_error '必须启用配置文件覆写'; exit 1; }
    case "$firewall_area" in
        1|2|3) ;;
        *) ebpf_config_error '仅支持共享、本机或混合代理范围'; exit 1 ;;
    esac
    ebpf_validate_dns_policy "${ebpf_dns_profiles:-}" "${ebpf_dns_ipv6:-}" || exit 1
    case "${ebpf_local_plane:-tc}" in
        tc|cgroup) ;;
        *) ebpf_config_error '本机数据平面必须为 tc 或 cgroup'; exit 1 ;;
    esac
    case "$ebpf_cgroup_path" in
        '') ;;
        /*) case "$ebpf_cgroup_path/" in
                *[!a-zA-Z0-9._/-]*|*/../*|*/./*) ebpf_config_error '无效的 cgroup 路径'; exit 1 ;;
            esac ;;
        *) ebpf_config_error 'cgroup 路径必须为绝对路径'; exit 1 ;;
    esac
    if [ "$firewall_area" != 1 ] && [ "${ebpf_local_plane:-tc}" = cgroup ]; then
        if [ "$firewall_area" = 3 ]; then
            # Root includes container descendants. Also reject the cgroup2
            # mount root (including alternate mounts and symlink aliases).
            cgroup_root_check=$(printf '%s\n' "$ebpf_cgroup_path" | sed 's|//*|/|g; s|/$||')
            cgroup_resolved=$(readlink -f "$ebpf_cgroup_path" 2>/dev/null || :)
            if [ -z "$cgroup_root_check" ] || [ "$cgroup_root_check" = /sys/fs/cgroup ] ||
                [ "$cgroup_resolved" = /sys/fs/cgroup ] ||
                awk -v raw="$cgroup_root_check" -v resolved="$cgroup_resolved" '
                    / - cgroup2 / && ($5==raw || $5==resolved) { found=1 }
                    END { exit !found }
                ' /proc/self/mountinfo 2>/dev/null; then
                ebpf_config_error '混合模式的 cgroup 必须指定不含桥接容器的非根路径'; exit 1
            fi
        fi
    fi
    ebpf_validate_tailscale_clients "${ebpf_tailscale_clients:-}" || {
        ebpf_config_error 'Tailscale 来源 CIDR 必须完全位于 100.64.0.0/10 或 fd7a:115c:a1e0::/48 内，以空格分隔'; exit 1
    }
    if ebpf_tailscale_enabled && [ "$firewall_area" != 1 ]; then
        ebpf_config_error 'Tailscale 出口接管需要仅 LAN/容器范围，避免拦截 tailscaled 自身的出口连接'; exit 1
    fi
    [ "$firewall_area" = 2 ] && exit 0
    set -f
    set -- $ebpf_interfaces
    [ "$#" -gt 0 ] || { ebpf_config_error '必须指定下游网络接口'; exit 1; }
    for iface do
        case "$iface" in
            tailscale0) ebpf_config_error 'tailscale0 必须通过独立的 Tailscale 出口客户端设置接管'; exit 1 ;;
            lo|.|..|*[!a-zA-Z0-9_.-]*) ebpf_config_error "无效的下游接口: $iface"; exit 1 ;;
        esac
        [ "${#iface}" -le 15 ] || { ebpf_config_error "接口名过长: $iface"; exit 1; }
    done
    set -- $ebpf_source_cidrs
    [ "$#" -gt 0 ] || { ebpf_config_error '必须指定下游源地址 CIDR'; exit 1; }
    # Validate disabled-IPv6 entries too: the core ignores disabled scopes.
    ebpf_validate_cidrs "$@"
)

# An address in the Tailnet range and an equally narrow or longer prefix
# guarantee that masking the CIDR cannot include non-Tailscale addresses.
ebpf_validate_tailscale_clients() (
    [ -n "$1" ] || return 0
    set -f
    set -- $1
    [ "$#" -gt 0 ] && ebpf_validate_cidrs "$@" || return 1
    for client do
        bits=${client##*/}
        case "$client" in
            100.*)
                octet=${client#100.}; octet=${octet%%.*}
                [ "$bits" -ge 10 ] && [ "$octet" -ge 64 ] && [ "$octet" -le 127 ] || return 1
                ;;
            [fF][dD]7[aA]:115[cC]:[aA]1[eE]0:*) [ "$bits" -ge 48 ] || return 1 ;;
            *) return 1 ;;
        esac
    done
)

ebpf_tailscale_enabled() {
    [ -n "${ebpf_tailscale_clients:-}" ]
}

ebpf_validate_dns_policy() (
    case "$2" in
        ''|off|fake-ip) ;;
        *) printf '%s\n' 'eBPF: AAAA 策略必须为 off 或 fake-ip' >&2; exit 1 ;;
    esac
    set -f
    for policy in $1; do
        case "$policy" in
            *=real-ip,off|*=real-ip,fake-ip|*=fake-ip,off|*=fake-ip,fake-ip) ;;
            *) printf '%s\n' "eBPF: 无效的 DNS 策略: $policy（格式 CIDR=real-ip|fake-ip,off|fake-ip）" >&2; exit 1 ;;
        esac
        ebpf_validate_cidrs "${policy%=*}" || exit 1
    done
)

ebpf_validate_cidrs() {
    printf '%s\n' "$@" | awk '
        function v4(s, a,n,i) {
            n=split(s,a,"[.]"); if(n!=4) return 0
            for(i=1;i<=4;i++)
                if(a[i]!~/^(0|[1-9][0-9]*)$/ || length(a[i])>3 || a[i]+0>255) return 0
            return 1
        }
        function groups(s, a,n,i) {
            if(s=="") return 0
            n=split(s,a,":")
            for(i=1;i<=n;i++) if(a[i]!~/^[0-9a-fA-F]+$/ || length(a[i])>4) return -1
            return n
        }
        function v6(s, pos,left,right,n,m,tail) {
            if(s~/\./) {
                tail=s; sub(/^.*:/,"",tail)
                if(!v4(tail)) return 0
                s=substr(s,1,length(s)-length(tail)) "0:0"
            }
            pos=index(s,"::")
            if(!pos) return groups(s)==8
            left=substr(s,1,pos-1); right=substr(s,pos+2)
            if(index(right,"::")) return 0
            n=groups(left); m=groups(right)
            return n>=0 && m>=0 && n+m<8
        }
        {
            if(split($0,p,"/")!=2 || p[2]!~/^(0|[1-9][0-9]*)$/ || length(p[2])>3 ||
                (index(p[1],":") ? (!v6(p[1]) || p[2]+0>128) : (!v4(p[1]) || p[2]+0>32))) {
                print "eBPF: 无效的源地址 CIDR: " $0; bad=1
            }
        }
        END { exit bad }
    ' >&2
}

# Extract simple block listener sequences without rewriting the users actual
# YAML. Complex listener/override forms are rejected rather than guessed at.
# The existing ShellCrash heading merger only understands block sections.
ebpf_extract_yaml() {
    override_lan=0
    [ "${firewall_area:-2}" != 2 ] && override_lan=1
    awk -v override="$2" -v override_lan="$override_lan" -v narrow_dns="${3:-0}" -v listeners="$TMPDIR/listeners.yaml" -v mix="$mix_port" -v db="$db_port" -v lan_controller="${ebpf_controller_host:-}" '
        function fail(msg) { print "eBPF: " FILENAME ":" FNR ": " msg > "/dev/stderr"; bad=1; exit 1 }
        function trim(s) { sub(/^[ \t]+/,"",s); sub(/[ \t]+$/,"",s); return s }
        function scalar(s, q) {
            s=trim(s); q=substr(s,1,1)
            if(q=="\047" || q=="\042") {
                if(!match(substr(s,2),q)) fail("ambiguous quoted scalar")
                if(trim(substr(s,RSTART+2))!~/^(#.*)?$/) fail("ambiguous quoted scalar")
                s=substr(s,2,RSTART-1)
                if(q=="\042" && s~/\\/) fail("escaped scalar is ambiguous")
            } else { sub(/[ \t]+#.*/,"",s); if(s~/^#/) s=""; s=trim(s) }
            return s
        }
        function key(s, k) {
            # No YAML merge keys, tags, escaped keys or complex mapping keys.
            if(s~/^[a-zA-Z0-9_-]+[ \t]*:/) { k=s; sub(/[ \t]*:.*/,"",k) }
            else if(s~/^\047[a-zA-Z0-9_-]+\047[ \t]*:/ || s~/^\042[a-zA-Z0-9_-]+\042[ \t]*:/) {
                k=s; sub(/[ \t]*:.*/,"",k); k=substr(k,2,length(k)-2)
            } else fail("ambiguous mapping key")
            return k
        }
        function value(s) { sub(/^[^:]*:/,"",s); return trim(s) }
        function finish_listener() {
            if(listitem && (lname=="" || ltype=="")) fail("listener needs explicit name and type")
            listitem=0; lname=ltype=listenerkey=""; fieldindent=-1
        }
        function listener_field(s, k,v) {
            k=key(s); listenerkey=k
            if(k=="name" || k=="type") {
                v=scalar(value(s))
                if(v=="" || index("&*!>|{}[]",substr(v,1,1))) fail("ambiguous listener name or type")
                if(k=="name") {
                    if(lname!="" || v=="shellcrash-ebpf" || v=="shellcrash-tailscale") fail("conflicting or duplicate listener name")
                    lname=v
                } else {
                    if(ltype!="" || v!~/^[a-zA-Z0-9_-]+$/ || v~/^(ebpf|tun|redir|tproxy)$/) fail("conflicting or ambiguous transparent listener type")
                    ltype=v
                }
            }
        }
        function end_section() {
            if(section=="listeners") finish_listener()
            section=""; drop=0; childindent=-1; listindent=-1; emptylist=0
            tun_enable=0; dns_listen=0; childkey=""
        }
        function safe_scalar(k,v) {
            if(k=="allow-lan") return v==(override_lan ? "true" : "false")
            if(k=="bind-address") return v==(override_lan ? "*" : "127.0.0.1")
            if(k=="mixed-port") return v==mix
            if(k=="external-controller") return v=="127.0.0.1:" db
            if(k=="log-level") return v=="info" || (lan_controller=="" && v=="debug")
            if(k~/^(port|socks-port|redir-port|tproxy-port)$/) return v=="0"
            return 0
        }
        { sub(/\r$/,"") }
        /^[ \t]*(#|$)/ { if(override && !drop && section!="listeners") print; next }
        /^---[ \t]*(#.*)?$/ { if(root_started || doc_started++) fail("multiple YAML documents"); next }
        /^\.\.\.[ \t]*(#.*)?$/ { fail("YAML document markers cannot be merged") }
        /^[^ \t-]/ {
            root_started=1
            end_section()
            section=key($0); v=value($0)
            if(section=="listeners") {
                if(seen_listeners++) fail("duplicate listeners section")
                v=scalar(v)
                if(v=="[]") emptylist=1
                else if(v!="") fail("listeners must use a block sequence")
                next
            }
            if(!override) next
            if(section=="tun" || section=="dns") {
                if(seen[section]++) fail("duplicate " section)
                v=scalar(v)
                if(section=="tun") {
                    if(v!="" && v!="{}" && v!~/^\{[ \t]*enable:[ \t]*false[ \t]*\}$/) fail("tun override must be disabled")
                    drop=1
                } else {
                    if(v!="" && v!="{}") fail("DNS override must use a block mapping")
                    print "dns:" (v=="{}" ? " {}" : "")
                }
                childindent=-1; next
            }
            if(section~/^(allow-lan|bind-address|mixed-port|redir-port|tproxy-port|socks-port|port|external-controller|log-level)$/) {
                if(!safe_scalar(section,scalar(v))) fail("unsafe override: " section)
                drop=1; next
            }
            if(lan_controller!="" && section~/^(secret|external-doh-server)$/)
                fail("controller authentication and exposure are managed by ShellCrash: " section)
            if(section~/^(external-controller-tls|external-controller-unix|external-controller-pipe|ss-config|vmess-config|tuic-server|iptables)$/)
                fail("conflicting extra inbound/controller override: " section)
            print; next
        }
        {
            if(section=="") fail("expected a top-level mapping key")
            s=$0; sub(/^ */,"",s); indent=length($0)-length(s)
            if(s~/^\t/) fail("ambiguous tab indentation")
            if(section=="listeners") {
                if(emptylist) fail("content after empty listeners")
                if(listindent<0) listindent=indent
                if(indent<listindent) fail("ambiguous listener indentation")
                if(indent==listindent) {
                    finish_listener()
                    if(s!~/^-( |$)/) fail("listener must be a block mapping")
                    rest=substr(s,2); sub(/^ +/,"",rest)
                    if(rest!="" && rest!~/^#/) {
                        fieldindent=indent+length(s)-length(rest)
                        listener_field(rest)
                    }
                    listitem=1
                } else if(fieldindent<0) {
                    fieldindent=indent; listener_field(s)
                } else if(indent==fieldindent) {
                    if(s!~/^-( |$)/) listener_field(s)
                    else if(listenerkey=="name" || listenerkey=="type") fail("ambiguous listener scalar")
                } else if(indent<fieldindent) fail("ambiguous listener mapping indentation")
                printf "%s%s\n", "  ", substr($0,listindent+1) >> listeners
                next
            }
            if(!override) next
            if(section=="dns" || section=="tun") {
                if(childindent<0) childindent=indent
                if(indent<childindent || indent==0) fail("ambiguous " section " mapping indentation")
                if(indent==childindent && s!~/^-[ \t]+/) {
                    k=key(s); v=value(s); childkey=k
                    if(section=="tun" && k=="enable") {
                        if(tun_enable++ || scalar(v)!="false") fail("tun override must be disabled")
                    }
                    if(section=="dns" && k=="listen") {
                        if(dns_listen++) fail("duplicate DNS listen")
                        v=scalar(v)
                        if(v!="" && v!~/^(127\.0\.0\.1|\[::1\]):[0-9]+$/) {
                            if(narrow_dns && v~/^(:|0\.0\.0\.0:|\[::\]:|\*:)[0-9]+$/) {
                                sub(/^.*:/,"",v)
                                $0=substr($0,1,indent) "listen: 127.0.0.1:" v
                            } else fail("DNS listen must be loopback")
                        }
                    }
                } else if(childkey=="listen" || childkey=="enable") fail("ambiguous " section " scalar")
            } else if(drop) fail("ambiguous override value")
            if(!drop) print
        }
        END { if(!bad && section=="listeners") finish_listener(); if(bad) exit 1 }
    ' "$1"
}

ebpf_prepare_yaml() {
    : >"$TMPDIR/listeners.yaml"
    ebpf_extract_yaml "$core_config" 0 >/dev/null || return 1
    ebpf_yaml_user= ebpf_yaml_others= ebpf_custom_dns=
    for ebpf_part in user others; do
        if [ -s "$CRASHDIR/yamls/$ebpf_part.yaml" ]; then
            ebpf_extract_yaml "$CRASHDIR/yamls/$ebpf_part.yaml" 1 >"$TMPDIR/ebpf_$ebpf_part.yaml" || return 1
            if grep -q '^dns:' "$TMPDIR/ebpf_$ebpf_part.yaml"; then
                [ -z "$ebpf_custom_dns" ] || { echo 'eBPF: 重复的 DNS 配置' >&2; return 1; }
                ebpf_custom_dns=1
            fi
            case "$ebpf_part" in
                user) ebpf_yaml_user="$TMPDIR/ebpf_user.yaml" ;;
                others) ebpf_yaml_others="$TMPDIR/ebpf_others.yaml" ;;
            esac
        fi
    done
}

# Protect unmatched downstream clients by default when any profile is configured.
ebpf_dns_ipv6_policy() {
    if [ -n "${ebpf_dns_ipv6:-}" ]; then
        printf '%s\n' "$ebpf_dns_ipv6"
    elif [ "$1" = shared ] && [ -n "${ebpf_dns_profiles:-}" ]; then
        printf '%s\n' off
    fi
}

ebpf_check_dns_policy_core() {
    . "$CRASHDIR/libs/dns_hijack.sh" || return 1
    dns_hijack_active || return 0
    [ -n "${ebpf_dns_ipv6:-}" ] || {
        [ -n "${ebpf_dns_profiles:-}" ] && [ "$firewall_area" != 2 ] && dns_hijack_enabled shared
    } || return 0
    if ! "$1" -v 2>/dev/null | LC_ALL=C awk '
        sub(/^Use tags:[[:blank:]]*/, "") {
            n=split($0,tags,/[[:blank:],]+/)
            for(i=1;i<=n;i++) if(tags[i]=="ebpf_dns_policy") found=1
        }
        END { exit !found }
    '; then
        echo 'eBPF: DNS 策略需要带 ebpf_dns_policy 的 Mihomo；请更新 CrashCore.ebpf' >&2
        return 1
    fi
}

ebpf_check_tailscale_core() {
    ebpf_tailscale_enabled || return 0
    if ! "$1" -v 2>/dev/null | awk '/^Use tags:/ { gsub(/,/, " "); for (i=3;i<=NF;i++) if ($i=="ebpf_strict_source") found=1 } END { exit !found }'; then
        printf '%s\n' 'eBPF: Tailscale 出口接管需要支持 ebpf_strict_source 的专用 Mihomo 核心。' >&2
        return 1
    fi
}

# Append the generated listener body only. merger_yaml adds one heading.
ebpf_write_listener() (
    ebpf_validate_config || exit 1
    . "$CRASHDIR/libs/dns_hijack.sh" || exit 1
    local_enabled=false shared_enabled=false ipv6_enabled=false
    local_dns_mode=off shared_dns_mode=off
    [ "$firewall_area" != 1 ] && local_enabled=true
    [ "$firewall_area" != 2 ] && shared_enabled=true
    [ "$ipv6_redir" = ON ] && ipv6_enabled=true
    dns_hijack_enabled local && local_dns_mode=respect_policy
    dns_hijack_enabled shared && shared_dns_mode=respect_policy
    local_dns_ipv6=$(ebpf_dns_ipv6_policy local)
    shared_dns_ipv6=$(ebpf_dns_ipv6_policy shared)
    local_plane=${ebpf_local_plane:-tc}
    set -f
    {
        cat <<EOF
  - name: shellcrash-ebpf
    type: ebpf
    local:
      enable: $local_enabled
      data-plane: $local_plane
      dns-mode: $local_dns_mode
      ipv6: $ipv6_enabled
      bypass-private-address: true
EOF
        if [ -n "$local_dns_ipv6" ] && [ "$local_enabled" = true ] && [ "$local_dns_mode" != off ]; then
            printf '      dns-ipv6: %s\n' "$local_dns_ipv6"
        fi
        if [ "$local_enabled" = true ] && [ "$local_plane" = cgroup ]; then
            printf "      cgroup-path: '%s'\n" "$ebpf_cgroup_path"
        fi
        cat <<EOF
    shared:
      enable: $shared_enabled
      data-plane: packet_rewrite
      dns-mode: $shared_dns_mode
      ipv6: $ipv6_enabled
      bypass-private-address: true
EOF
        if [ "$shared_enabled" = true ]; then
            # Keep the explicitly selected LAN when it is also the uplink.
            # The explicit interface list rejects tailscale0 above.
            printf '      default-interface: true\n      interface:\n'
            for iface in $ebpf_interfaces; do printf "        - '%s'\n" "$iface"; done
            printf '      include-source-cidr:\n'
            for cidr in $ebpf_source_cidrs; do printf "        - '%s'\n" "$cidr"; done
            if [ "$shared_dns_mode" != off ] && [ -n "$shared_dns_ipv6" ]; then
                printf '      dns-ipv6: %s\n' "$shared_dns_ipv6"
                if [ -n "${ebpf_dns_profiles:-}" ]; then
                    printf '      dns-source-policy:\n'
                    for profile in $ebpf_dns_profiles; do
                        policy=${profile#*=}
                        printf "        - source-cidr: ['%s']\n          mode: %s\n          ipv6: %s\n" \
                            "${profile%%=*}" "${policy%,*}" "${policy#*,}"
                    done
                fi
            fi
        fi
        if ebpf_tailscale_enabled; then
            cat <<EOF
  - name: shellcrash-tailscale
    type: ebpf
    network: [tcp, udp]
    local:
      enable: false
    shared:
      enable: true
      data-plane: socket_assign
      interface: [tailscale0]
      default-interface: false
      strict-source: true
      dns-mode: $shared_dns_mode
      dns-ipv6: ${ebpf_dns_ipv6:-off}
      ipv6: $ipv6_enabled
      bypass-private-address: true
      include-source-cidr:
EOF
            for cidr in $ebpf_tailscale_clients; do printf "        - '%s'\n" "$cidr"; done
            if [ "$shared_dns_mode" != off ] && [ -n "${ebpf_dns_profiles:-}" ]; then
                printf '      dns-source-policy:\n'
                for profile in $ebpf_dns_profiles; do
                    policy=${profile#*=}
                    printf "        - source-cidr: ['%s']\n          mode: %s\n          ipv6: %s\n" \
                        "${profile%%=*}" "${policy%,*}" "${policy#*,}"
                done
            fi
        fi
    } >>"$TMPDIR/listeners.yaml"
)
