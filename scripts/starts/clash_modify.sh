#!/bin/sh
# Copyright (C) Juewuy

prepare_clash_base_config() {
    ##########需要变更的配置###########
    [ "$ipv6_dns" != "OFF" ] && dns_v6='true' || dns_v6='false'
    external="external-controller: 0.0.0.0:$db_port"
    dns_listen=":$dns_port"
    [ "$redir_mod" = Ebpf ] && dns_listen="127.0.0.1:$dns_port"
    if [ "$redir_mod" = "Mix" -o "$redir_mod" = "Tun" ]; then
        [ "$crashcore" = 'meta' ] && tun_meta=', device: utun, auto-route: false, auto-detect-interface: false'
        tun="tun: {enable: true, stack: mips$tun_meta}"
    else
        tun='tun: {enable: false}'
    fi
    exper='experimental: {ignore-resolve-fail: true, interface-name: en0}'
    #Meta内核专属配置
    [ "$crashcore" = 'meta' ] && {
        [ -z "$(grep 'PROCESS' "$CRASHDIR"/yamls/*.yaml)" ] && find_process='find-process-mode: "off"'
        #ecs优化
        [ "$dns_mod" != custom ] && [ "$ecs_subnet" = ON ] && {
            . "$CRASHDIR"/libs/get_ecsip.sh
            if [ -n "$ecs_address" ];then
                dns_fallback=$(echo "$dns_fallback, " | sed "s|, |#ecs-override=true\&ecs=$ecs_address, |g" | sed 's|, $||')
            else
                logger "自动获取ecs网段失败！" 33
            fi
        }
    }
    #dns配置
    if [ "$dns_mod" != custom ] && {
        { [ "$redir_mod" = Ebpf ] && [ -z "$ebpf_custom_dns" ]; } ||
        { [ "$redir_mod" != Ebpf ] && [ -z "$(cat "$CRASHDIR"/yamls/user.yaml 2>/dev/null | grep '^dns:')" ]; }
    }; then
        [ "$crashcore" != meta ] && dns_resolver='223.5.5.5'
        cat >"$TMPDIR"/dns.yaml <<EOF
dns:
  enable: true
  listen: $dns_listen
  use-hosts: true
  ipv6: $dns_v6
  default-nameserver: [ $dns_resolver ]
  direct-nameserver: [ $dns_nameserver ]
  enhanced-mode: fake-ip
  fake-ip-range: $fakeip4
  fake-ip-range6: $fakeip6
  fake-ip-filter:
EOF
        if [ "$dns_mod" = "mix" ] || [ "$dns_mod" = "fake-ip" ]; then
            cat "$CRASHDIR"/configs/fake_ip_filter "$CRASHDIR"/configs/fake_ip_filter.list 2>/dev/null | grep -v '#' | sed "s/^/    - '/" | sed "s/$/'/" >>"$TMPDIR"/dns.yaml
        else
            echo "    - '+.*'" >>"$TMPDIR"/dns.yaml #使用fake-ip模拟redir_host
        fi
        #mix模式fakeip绕过cn
        [ "$dns_mod" = "mix" ] && echo '    - "rule-set:cn"' >>"$TMPDIR"/dns.yaml
        #mix和route模式插入用户自定义直连域名
        if [ "$dns_mod" = "mix" ] || [ "$dns_mod" = "route" ]; then
            if [ -s "$CRASHDIR/configs/dns_direct_domains" ]; then
                cat "$CRASHDIR/configs/dns_direct_domains" | grep -v '^#' | sed "s/^/    - '/" | sed "s/$/'/" >>"$TMPDIR"/dns.yaml
            fi
        fi
        #mix模式和route模式插入分流设置
        if [ "$dns_mod" = "mix" ] || [ "$dns_mod" = "route" ]; then
            [ "$dns_protect" != "OFF" ] && dns_final="$dns_fallback" || dns_final="$dns_nameserver"
            # 构建nameserver-policy
            echo "  respect-rules: true" >>"$TMPDIR"/dns.yaml
            echo "  nameserver-policy:" >>"$TMPDIR"/dns.yaml
            # 添加用户自定义直连域名
            if [ -s "$CRASHDIR/configs/dns_direct_domains" ]; then
                cat "$CRASHDIR/configs/dns_direct_domains" | grep -v '^#' | while read domain; do
                    [ -n "$domain" ] && echo "    '$domain': [ $dns_nameserver ]" >>"$TMPDIR"/dns.yaml
                done
            fi
            # 添加CN规则集
            echo "    'rule-set:cn': [ $dns_nameserver ]" >>"$TMPDIR"/dns.yaml
            cat >>"$TMPDIR"/dns.yaml <<EOF
  proxy-server-nameserver : [ $dns_proxy_server ]
  nameserver: [ $dns_final ]
EOF
            if [ "$crashcore" = "meta" ] && [ "$dns_mod" = "route" ] && [ "$dns_protect" != "OFF" ] && [ "$dns_failover" = "ON" ]; then
                cat >>"$TMPDIR"/dns.yaml <<EOF
  fallback: [ $dns_nameserver ]
  fallback-filter:
    geoip: false
  fallback-lazy-query: true
EOF
            fi
        else
            cat >>"$TMPDIR"/dns.yaml <<EOF
  nameserver: [ $dns_nameserver ]
EOF
        fi
    fi
    #域名嗅探配置
    [ "$sniffer" = "ON" ] && [ "$crashcore" = "meta" ] && sniffer_set="sniffer: {enable: true, parse-pure-ip: true, skip-domain: ['+.push.apple.com', 'Mijia Cloud'], sniff: {http: {ports: [80, 8080-8880], override-destination: true}, tls: {ports: [443, 8443]}, quic: {ports: [443, 8443]}}}"
    [ "$crashcore" = "clashpre" ] && [ "$dns_mod" = "redir_host" -o "$sniffer" = "ON" ] && exper="experimental: {ignore-resolve-fail: true, interface-name: en0,sniff-tls-sni: true}"
}

generate_set_and_hosts_yaml() {
    #生成set.yaml
    set_redir_port=$redir_port
    set_tproxy_port=$tproxy_port
    set_lan=true
    set_bind=
    set_controller=":$db_port"
    set_secret=$secret
    if [ "$redir_mod" = Ebpf ]; then
        set_redir_port=0
        set_tproxy_port=0
        if [ "$firewall_area" = 2 ]; then
            set_lan=false
            set_bind='bind-address: 127.0.0.1'
        else
            # Bind the mixed TCP/UDP listener for downstream clients. The
            # input firewall installed before core startup limits it to the
            # declared LAN/container interfaces and source CIDRs.
            set_lan=true
            set_bind="bind-address: '*'"
        fi
        set_controller="127.0.0.1:$db_port"
        if [ -n "${ebpf_controller_host:-}" ]; then
            # Controller access remains separately restricted by its own
            # interface/source firewall, independent of mixed proxy access.
            set_controller="$ebpf_controller_host:$db_port"
            set_secret="'$(printf '%s' "$secret" | sed "s/'/''/g")'"
        fi
    fi
    cat >"$TMPDIR"/set.yaml <<EOF
mixed-port: $mix_port
redir-port: $set_redir_port
tproxy-port: $set_tproxy_port
authentication: ["$authentication"]
allow-lan: $set_lan
$set_bind
mode: Rule
log-level: info
ipv6: true
external-controller: $set_controller
external-ui: ui
external-ui-url: "$external_ui_url"
secret: $set_secret
$tun
$exper
$sniffer_set
$find_process
routing-mark: $routing_mark
unified-delay: true
EOF
    #读取本机hosts并生成配置文件
    if [ "$dns_mod" != custom ] && [ "$hosts_opt" != "OFF" ] && [ -z "$(grep -aE '^hosts:' "$CRASHDIR"/yamls/user.yaml 2>/dev/null)" ]; then
        #NTP劫持
        cat >"$TMPDIR"/hosts.yaml <<EOF
use-system-hosts: true
hosts:
  'time.android.com': 203.107.6.88
  'time.facebook.com': 203.107.6.88
EOF
        if [ "$crashcore" = "meta" ]; then
            echo "  'services.googleapis.cn': services.googleapis.com" >>"$TMPDIR"/hosts.yaml
        fi
        #加载本机hosts
        sys_hosts=/etc/hosts
        [ -f /data/etc/custom_hosts ] && sys_hosts='/etc/hosts /data/etc/custom_hosts'
        cat $sys_hosts | while read line; do
            [ -n "$(echo "$line" | grep -oE "([0-9]{1,3}[\.]){3}")" ] &&
                [ -z "$(echo "$line" | grep -oE '^#')" ] &&
                hosts_ip=$(echo $line | awk '{print $1}') &&
                hosts_domain=$(echo $line | awk '{print $2}') &&
                [ -z "$(cat "$TMPDIR"/hosts.yaml | grep -oE "$hosts_domain")" ] &&
                echo "  '$hosts_domain': $hosts_ip" >>"$TMPDIR"/hosts.yaml
        done
    fi
}

split_and_customize_yaml_parts() {
    #分割配置文件
    yaml_char='proxies proxy-groups proxy-providers rules rule-providers sub-rules listeners'
    for char in $yaml_char; do
        [ "$redir_mod" = Ebpf ] && [ "$char" = listeners ] && continue
        sed -n "/^$char:/,/^[a-z]/ { /^[a-z]/d; p; }" $core_config >"$TMPDIR"/${char}.yaml
        #支持 Clash 常见的单行 flow-style 节点列表，例如 proxies: [{name: ..., type: ...}]
        if [ "$char" = proxies ] && [ ! -s "$TMPDIR"/proxies.yaml ]; then
            sed -n 's/^proxies:[[:space:]]*\[\(.*\)\][[:space:]]*$/  - \1/p' "$core_config" >"$TMPDIR"/proxies.yaml
        fi
    done
    #跳过本地tls证书验证
    [ "$skip_cert" != "OFF" ] && sed -i 's/skip-cert-verify: false/skip-cert-verify: true/' "$TMPDIR"/proxies.yaml ||
        sed -i 's/skip-cert-verify: true/skip-cert-verify: false/' "$TMPDIR"/proxies.yaml
    #插入自定义策略组
    sed -i "/#自定义策略组开始/,/#自定义策略组结束/d" "$TMPDIR"/proxy-groups.yaml
    sed -i "/#自定义策略组/d" "$TMPDIR"/proxy-groups.yaml
    [ -n "$(grep -Ev '^#' "$CRASHDIR"/yamls/proxy-groups.yaml 2>/dev/null)" ] && {
        #获取空格数
        space_name=$(grep -aE '^ *- \{?name: ' "$TMPDIR"/proxy-groups.yaml | head -n 1 | grep -oE '^ *')
        space_proxy="$space_name    "
        #合并自定义策略组到proxy-groups.yaml
        cat "$CRASHDIR"/yamls/proxy-groups.yaml | sed "/^#/d" | sed "s/#.*//g" | sed '1i\ #自定义策略组开始' | sed '$a\ #自定义策略组结束' | sed "s/^ */${space_name}  /g" | sed "s/^ *- /${space_proxy}- /g" | sed "s/^ *- name: /${space_name}- name: /g"  | sed "s/^ *- {name: /${space_name}- {name: /g" >"$TMPDIR"/proxy-groups_add.yaml
        cat "$TMPDIR"/proxy-groups.yaml >>"$TMPDIR"/proxy-groups_add.yaml
        mv -f "$TMPDIR"/proxy-groups_add.yaml "$TMPDIR"/proxy-groups.yaml
        oldIFS="$IFS"
        grep "\- name: " "$CRASHDIR"/yamls/proxy-groups.yaml | sed "/^#/d" | while read line; do #将自定义策略组插入现有的proxy-group
            new_group=$(echo $line | grep -Eo '^ *- name:.*#' | cut -d'#' -f1 | sed 's/.*name: //g')
            proxy_groups=$(echo $line | grep -Eo '#.*' | sed "s/#//")
            IFS="#"
            for name in $proxy_groups; do
                line_a=$(grep -n "\- name: $name" "$TMPDIR"/proxy-groups.yaml | head -n 1 | awk -F: '{print $1}') #获取group行号
                [ -n "$line_a" ] && {
                    line_b=$(grep -A 8 "\- name: $name" "$TMPDIR"/proxy-groups.yaml | grep -n "proxies:$" | head -n 1 | awk -F: '{print $1}') #获取proxies行号
                    line_c=$((line_a + line_b - 1))                                                                                           #计算需要插入的行号
                    space=$(sed -n "$((line_c + 1))p" "$TMPDIR"/proxy-groups.yaml | grep -oE '^ *')                                           #获取空格数
                    [ "$line_c" -gt 2 ] && sed -i "${line_c}a\\${space}- ${new_group} #自定义策略组" "$TMPDIR"/proxy-groups.yaml
                }
            done
            IFS="$oldIFS"
        done
    }
    #插入自定义代理
    sed -i "/#自定义代理/d" "$TMPDIR"/proxies.yaml
    sed -i "/#自定义代理/d" "$TMPDIR"/proxy-groups.yaml
    [ -n "$(grep -Ev '^#' "$CRASHDIR"/yamls/proxies.yaml 2>/dev/null)" ] && {
        space_proxy=$(cat "$TMPDIR"/proxies.yaml | grep -aE '^ *- ' | head -n 1 | grep -oE '^ *')                                                            #获取空格数
        cat "$CRASHDIR"/yamls/proxies.yaml | sed "s/^ *- /${space_proxy}- /g" | sed "/^#/d" | sed "/^ *$/d" | sed 's/#.*/ #自定义代理/g' >>"$TMPDIR"/proxies.yaml #插入节点
        oldIFS="$IFS"
        cat "$CRASHDIR"/yamls/proxies.yaml | sed "/^#/d" | while read line; do #将节点插入proxy-group
            proxy_name=$(echo $line | grep -Eo 'name: .+, ' | cut -d',' -f1 | sed 's/name: //g')
            proxy_groups=$(echo $line | grep -Eo '#.*' | sed "s/#//")
            IFS="#"
            for name in $proxy_groups; do
                line_a=$(grep -n "\- name: $name" "$TMPDIR"/proxy-groups.yaml | head -n 1 | awk -F: '{print $1}') #获取group行号
                [ -n "$line_a" ] && {
                    line_b=$(grep -A 8 "\- name: $name" "$TMPDIR"/proxy-groups.yaml | grep -n "proxies:$" | head -n 1 | awk -F: '{print $1}') #获取proxies行号
                    line_c=$((line_a + line_b - 1))                                                                                           #计算需要插入的行号
                    space=$(sed -n "$((line_c + 1))p" "$TMPDIR"/proxy-groups.yaml | grep -oE '^ *')                                           #获取空格数
                    [ "$line_c" -gt 2 ] && sed -i "${line_c}a\\${space}- ${proxy_name} #自定义代理" "$TMPDIR"/proxy-groups.yaml
                }
            done
            IFS="$oldIFS"
        done
    }
}

add_custom_inbounds_and_rules() {
    #添加自定义入站
    [ "$vms_service" = ON ] || [ "$sss_service" = ON ] && {
        . "$CRASHDIR"/configs/gateway.cfg
        . "$CRASHDIR"/libs/meta_listeners.sh
    }
    #节点绕过功能支持
    sed -i "/#节点绕过/d" "$TMPDIR"/rules.yaml
    [ "$proxies_bypass" = "ON" ] && {
        cat "$TMPDIR"/proxies.yaml | sed '/^proxy-/,$d' | sed '/^rule-/,$d' | grep -v '^\s*#' | grep -oE '[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}' | awk '!a[$0]++' | sed 's/^/\ -\ IP-CIDR,/g' | sed 's|$|/32,DIRECT,no-resolve #节点绕过|g' >>"$TMPDIR"/proxies_bypass
        cat "$TMPDIR"/proxies.yaml | sed '/^proxy-/,$d' | sed '/^rule-/,$d' | grep -v '^\s*#' | grep -vE '[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}' | grep -oE '[a-zA-Z0-9][-a-zA-Z0-9]{0,62}(\.[a-zA-Z0-9][-a-zA-Z0-9]{0,62})+\.?' | awk '!a[$0]++' | sed 's/^/\ -\ DOMAIN,/g' | sed 's/$/,DIRECT #节点绕过/g' >>"$TMPDIR"/proxies_bypass
        cat "$TMPDIR"/rules.yaml >>"$TMPDIR"/proxies_bypass
        mv -f "$TMPDIR"/proxies_bypass "$TMPDIR"/rules.yaml
    }
    #插入自定义规则
    sed -i "/#自定义规则/d" "$TMPDIR"/rules.yaml
    [ -s "$CRASHDIR"/yamls/rules.yaml ] && {
        cat "$CRASHDIR"/yamls/rules.yaml | sed "/^#/d" | sed '$a\' | sed 's/$/ #自定义规则/g' >"$TMPDIR"/rules.add
        cat "$TMPDIR"/rules.yaml >>"$TMPDIR"/rules.add
        mv -f "$TMPDIR"/rules.add "$TMPDIR"/rules.yaml
    }
}

preserve_geodata_yaml() {
    #保留订阅规则依赖的Geo数据设置，本地自定义同名配置优先
    : >"$TMPDIR"/geodata_base.yaml
    : >"$TMPDIR"/geodata.yaml
    for char in geodata-mode geodata-loader geosite-matcher geo-auto-update geo-update-interval geox-url; do
        awk -v key="$char" '
            /^[^[:space:]#]/ { emit = ($0 ~ ("^" key ":")) }
            emit { print }
        ' "$core_config" >>"$TMPDIR"/geodata_base.yaml
    done
    for char in geodata-mode geodata-loader geosite-matcher geo-auto-update geo-update-interval geox-url; do
        grep -qE "^$char:" "$CRASHDIR"/yamls/user.yaml "$CRASHDIR"/yamls/others.yaml 2>/dev/null && continue
        awk -v key="$char" '
            /^[^[:space:]#]/ { emit = ($0 ~ ("^" key ":")) }
            emit { print }
        ' "$TMPDIR"/geodata_base.yaml >>"$TMPDIR"/geodata.yaml
    done
}

# Extract or exclude complete top-level DNS mappings, without rewriting their values.
# This follows the block YAML layout used by the existing config merger.
clash_dns_yaml_parts() {
    awk -v wanted="$2" -v exclude="$3" '
        function key(s) {
            if(s ~ /^[a-zA-Z0-9_-]+[ \t]*:/) sub(/[ \t]*:.*/, "", s)
            else if(s ~ /^\047[a-zA-Z0-9_-]+\047[ \t]*:/ || s ~ /^\042[a-zA-Z0-9_-]+\042[ \t]*:/) {
                sub(/[ \t]*:.*/, "", s); s=substr(s, 2, length(s)-2)
            } else s=""
            return s
        }
        /^[^[:space:]#]/ {
            if($0 !~ /^[][}]/) active=key($0)
            if(exclude) emit=(active!="dns" && active!="hosts" && active!="use-system-hosts" && active!="profile")
            else emit=(active==wanted)
            if(!exclude && emit && key($0)==wanted && ++count>1) exit 1
        }
        emit || (exclude && !active) { print }
    ' "$1"
}

# Validate DNS interception without changing the configured listener or resolver.
validate_custom_clash_dns() {
    if [ "$redir_mod" = Ebpf ]; then
        ebpf_extract_yaml "$TMPDIR/dns.yaml" 1 "${dns_from_base:-0}" >"$TMPDIR/dns_safe.yaml" || return 1
        mv -f "$TMPDIR/dns_safe.yaml" "$TMPDIR/dns.yaml" || return 1
    fi
    . "$CRASHDIR"/libs/dns_hijack.sh || return 1
    dns_hijack_active || return 0
    if [ "$redir_mod" = Ebpf ]; then
        required_port=
    elif { [ "$firewall_mod" = iptables ] || [ "$firewall_mod" = nftables ]; } &&
        [ "${dns_redir_port:-$dns_port}" = "$dns_port" ]; then
        required_port=$dns_port
    else
        return 0
    fi
    if ! awk -v port="$required_port" '
        function value(s) {
            sub(/^[^:]*:[ \t]*/, "", s); sub(/[ \t]+#.*/, "", s); sub(/[ \t\r]+$/, "", s)
            if(s ~ /^\047.*\047$/ || s ~ /^\042.*\042$/) s=substr(s, 2, length(s)-2)
            return s
        }
        function field(s) {
            sub(/^[ \t]+/, "", s)
            if(s ~ /^(enable|\047enable\047|\042enable\042)[ \t]*:/) enabled=value(s)
            if(s ~ /^(listen|\047listen\047|\042listen\042)[ \t]*:/) listen=value(s)
        }
        # Split an inline flow mapping only on delimiters outside nested values and strings.
        function flow_fields(s, i,c,depth,q,piece) {
            for(i=1; i<=length(s); i++) {
                c=substr(s,i,1)
                if(q!="") {
                    piece=piece c
                    if(q=="\042" && c=="\\") piece=piece substr(s,++i,1)
                    else if(c==q) q=""
                } else if(c=="\047" || c=="\042") { q=c; piece=piece c }
                else if(c=="{" || c=="[") { if(depth++) piece=piece c }
                else if(c=="}" || c=="]") { if(--depth) piece=piece c; else { field(piece); return } }
                else if(c=="," && depth==1) { field(piece); piece="" }
                else if(depth) piece=piece c
            }
        }
        /^[ \t]*(#|$)/ { next }
        /^(dns|\047dns\047|\042dns\042)[ \t]*:[ \t]*\{/ { flow=1; flow_text=value($0); next }
        flow { flow_text=flow_text " " $0; next }
        /^[ \t]+/ {
            s=$0; sub(/^ +/, "", s); indent=length($0)-length(s)
            if(!child) child=indent
            if(indent==child) field(s)
        }
        END {
            if(flow) flow_fields(flow_text)
            if(enabled!="true" || (port!="" && listen !~ (":" port "$"))) exit 1
        }
    ' "$TMPDIR/dns.yaml"; then
        logger "自定义 DNS 劫持需要启用配置文件中的 DNS，并确保 DNS 监听端口与劫持端口一致！" 31
        return 1
    fi
}

prepare_custom_clash_dns() {
    dns_from_base=0
    # user.yaml 优先，其次 others.yaml，最后订阅；每个键仅合并一次。
    for dns_key in dns hosts use-system-hosts profile; do
        dns_part="$TMPDIR/$dns_key.yaml"
        : >"$dns_part"
        for dns_source in "$yaml_user_path" "$yaml_others_path" "$core_config"; do
            [ -s "$dns_source" ] || continue
            if ! clash_dns_yaml_parts "$dns_source" "$dns_key" 0 >"$dns_part"; then
                logger "自定义 DNS 配置中存在重复的 ${dns_key} 键！" 31
                return 1
            fi
            if [ -s "$dns_part" ]; then
                if [ "$dns_key" = dns ] && [ "$dns_source" = "$core_config" ]; then dns_from_base=1; fi
                break
            fi
        done
    done
    validate_custom_clash_dns || return 1
    cat "$TMPDIR/use-system-hosts.yaml" "$TMPDIR/profile.yaml" >>"$TMPDIR/hosts.yaml"
    # The selected DNS keys are in dns.yaml/hosts.yaml; remove them from overrides.
    for dns_override in user others; do
        case "$dns_override" in
            user) dns_source=$yaml_user_path ;;
            others) dns_source=$yaml_others_path ;;
        esac
        [ -s "$dns_source" ] || continue
        clash_dns_yaml_parts "$dns_source" '' 1 >"$TMPDIR/custom_$dns_override.yaml" || return 1
        case "$dns_override" in
            user) yaml_user_path="$TMPDIR/custom_user.yaml" ;;
            others) yaml_others_path="$TMPDIR/custom_others.yaml" ;;
        esac
    done
}

merger_yaml() {
    #mix和route模式生成rule-providers
    [ "$dns_mod" = "mix" ] || [ "$dns_mod" = "route" ] && ! grep -Eq '^[[:space:]]*cn:' "$TMPDIR"/rule-providers.yaml && ! grep -q '^rule-providers' "$CRASHDIR"/yamls/others.yaml 2>/dev/null && {
        [ -n "$(tail -c1 "$TMPDIR"/rule-providers.yaml)" ] && echo >>"$TMPDIR"/rule-providers.yaml #结尾无换行时先补换行，防止下方追加内容粘行
        space=$(sed -n "1p" "$TMPDIR"/rule-providers.yaml | grep -oE '^ *') #获取空格数
        [ -z "$space" ] && space='  '
        echo "${space}cn: {type: http, behavior: domain, format: mrs, path: ./ruleset/cn.mrs, interval: 86400, url: https://testingcf.jsdelivr.net/gh/juewuy/ShellCrash@update/bin/geodata/mrs_geosite_cn.mrs}" >>"$TMPDIR"/rule-providers.yaml
    }
    #对齐rules中的空格
    sed -i 's/^ *-/ -/g' "$TMPDIR"/rules.yaml
    #合并文件
    yaml_user_path="$CRASHDIR/yamls/user.yaml"
    yaml_others_path="$CRASHDIR/yamls/others.yaml"
    if [ "$redir_mod" = Ebpf ]; then
        yaml_user_path=$ebpf_yaml_user
        yaml_others_path=$ebpf_yaml_others
    fi
    yaml_user= yaml_others= yaml_dns= yaml_hosts=
    if [ "$dns_mod" = custom ]; then
        prepare_custom_clash_dns || return 1
    fi
    [ -s "$yaml_user_path" ] && {
        yaml_user="$yaml_user_path"
        #set和user去重,且优先使用user.yaml
        cp -f "$TMPDIR"/set.yaml "$TMPDIR"/set_bak.yaml
        for char in mode allow-lan log-level tun experimental external-ui-url interface-name dns store-selected unified-delay; do
            [ -n "$(grep -E "^$char" $yaml_user)" ] && sed -i "/^$char/d" "$TMPDIR"/set.yaml
        done
    }
    [ -s "$TMPDIR"/dns.yaml ] && yaml_dns="$TMPDIR"/dns.yaml
    [ -s "$TMPDIR"/hosts.yaml ] && yaml_hosts="$TMPDIR"/hosts.yaml
    [ -s "$yaml_others_path" ] && yaml_others="$yaml_others_path"
    yaml_add=
    for char in $yaml_char; do #将额外配置文件合并
        [ -s "$TMPDIR"/${char}.yaml ] && {
            sed -i "1i\\${char}:" "$TMPDIR"/${char}.yaml
            yaml_add="$yaml_add $TMPDIR/${char}.yaml"
        }
    done
    preserve_geodata_yaml
    #合并完整配置文件
    cut -c 1- "$TMPDIR"/set.yaml "$TMPDIR"/geodata.yaml $yaml_dns $yaml_hosts $yaml_user $yaml_others $yaml_add >"$TMPDIR"/config.yaml
}

test_yaml() {
    # eBPF 和自定义 DNS 模式不能在校验失败时回退并丢失用户 DNS 配置。
    if [ "$redir_mod" = Ebpf ] || [ "$dns_mod" = custom ] || [ -n "$platform_rules_active" ]; then
        if ! ebpf_test_output=$("$TMPDIR"/CrashCore -t -d "$BINDIR" -f "$TMPDIR"/config.yaml 2>&1); then
            logger "$ebpf_test_output" 31
            logger "配置文件校验失败，已停止启动！" 31
            mv -f "$TMPDIR"/config.yaml "$TMPDIR"/error.yaml
            return 1
        fi
        return 0
    fi
    #测试自定义配置文件
    "$TMPDIR"/CrashCore -t -d "$BINDIR" -f "$TMPDIR"/config.yaml >/dev/null
    if [ "$?" != 0 ]; then
        logger "$("$TMPDIR"/CrashCore -t -d "$BINDIR" -f "$TMPDIR"/config.yaml | grep -Eo 'error.*=.*')" 31
        logger "自定义配置文件校验失败！将使用基础配置文件启动！" 33
        logger "错误详情请参考 "$TMPDIR"/error.yaml 文件！" 33
        mv -f "$TMPDIR"/config.yaml "$TMPDIR"/error.yaml >/dev/null 2>&1
        sed -i "/#自定义策略组开始/,/#自定义策略组结束/d" "$TMPDIR"/proxy-groups.yaml
        mv -f "$TMPDIR"/set_bak.yaml "$TMPDIR"/set.yaml >/dev/null 2>&1
        #合并基础配置文件
        cut -c 1- "$TMPDIR"/set.yaml "$TMPDIR"/geodata_base.yaml $yaml_dns $yaml_add >"$TMPDIR"/config.yaml
        sed -i "/#自定义/d" "$TMPDIR"/config.yaml
    fi
}

finalize_clash_yaml() {
    #建立软连接
    [ ""$TMPDIR"" = ""$BINDIR"" ] || ln -sf "$TMPDIR"/config.yaml "$BINDIR"/config.yaml 2>/dev/null || cp -f "$TMPDIR"/config.yaml "$BINDIR"/config.yaml
    #清理缓存
    for char in $yaml_char set set_bak dns hosts geodata geodata_base ebpf_user ebpf_others custom_user custom_others use-system-hosts profile; do
        rm -f "$TMPDIR"/${char}.yaml
    done
}

#修饰clash配置文件
modify_yaml() {
    local platform_rules_active= platform_output
    rm -f "$TMPDIR/leigod-clients"
    if [ "$redir_mod" = Ebpf ]; then
        . "$CRASHDIR"/libs/ebpf_config.sh || return 1
        ebpf_validate_config || return 1
        if [ -n "${ebpf_controller_host:-}" ]; then
            . "$CRASHDIR/libs/controller.sh" || return 1
            if ! ebpf_controller_lan_host "$ebpf_controller_host"; then
                logger 'eBPF: 面板地址必须是本机当前持有的私有 IPv4 地址；请在「功能设置 → 自定义端口及密钥 → 面板监听地址」修改。' 31
                return 1
            fi
            if ! ebpf_controller_secret_valid "$secret"; then
                logger 'eBPF: 局域网面板需要非空密码，不能包含控制字符或以空格结尾；请检查「自定义端口及密钥 → 面板访问密码」。' 31
                return 1
            fi
        fi
        ebpf_check_dns_policy_core "$TMPDIR/CrashCore" || return 1
        ebpf_check_tailscale_core "$TMPDIR/CrashCore" || return 1
        ebpf_prepare_yaml || return 1
    fi
    # A failed earlier attempt must not leak generated DNS or hosts into a custom one.
    rm -f "$TMPDIR"/dns.yaml "$TMPDIR"/hosts.yaml
    prepare_clash_base_config
    generate_set_and_hosts_yaml
    split_and_customize_yaml_parts
    add_custom_inbounds_and_rules
    if [ "$redir_mod" = Ebpf ]; then
        ebpf_write_listener || return 1
        if [ "${leigod_mode:-OFF}" = ON ] && [ "$firewall_area" = 1 ]; then
            if ! . "$CRASHDIR/libs/leigod.sh" || ! leigod_prepare_yaml; then
                logger '雷神联动未就绪；继续使用原有 Mihomo 规则。' 33
            fi
        fi
    fi
    if [ -r "$CRASHDIR/libs/platform_routing.sh" ]; then
        . "$CRASHDIR/libs/platform_routing.sh" || return 1
        if platform_routing_enabled; then
            platform_output=$(platform_check_core "$TMPDIR/CrashCore" 2>&1) || { logger "$platform_output" 31; return 1; }
            platform_output=$(platform_prepare_yaml 2>&1) || { logger "$platform_output" 31; return 1; }
            platform_rules_active=1
        fi
    fi
    merger_yaml || return 1
    test_yaml || return 1
    finalize_clash_yaml
}
