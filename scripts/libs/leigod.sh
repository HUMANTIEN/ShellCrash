#!/bin/sh
# Leigod keeps ownership of its authenticated game sessions. ShellCrash owns
# LAN interception; only explicitly selected Mihomo sockets enter GAMEACC's
# live TProxy listeners. No device identity or vendor configuration is changed.

leigod_slots='phone pc console'
leigod_provider_dir="$BINDIR/sc-leigod"
leigod_manifest="$TMPDIR/leigod-clients"

# The user may leave individual slots unbound. An empty or duplicate binding,
# noncanonical IPv4, subnet, or Tailnet address must not broaden a rule.
leigod_bindings() {
    printf '%s\n' "$1" | awk '
        function host(s,a,i) {
            if (split(s,a,"[.]")!=4) return 0
            for(i=1;i<=4;i++) if(a[i]!~/^(0|[1-9][0-9]*)$/ || length(a[i])>3 || a[i]+0>255) return 0
            return a[1]>0 && a[1]!=127 && a[1]<224 && !(a[1]==169 && a[2]==254) && !(a[1]==100 && a[2]>=64 && a[2]<=127)
        }
        { for(i=1;i<=NF;i++) {
            if(split($i,b,"=")!=2 || b[1]!~/^(phone|pc|console)$/ || b[2]!~/\/32$/) { bad=1; continue }
            addr=substr(b[2],1,length(b[2])-3)
            if(!host(addr) || slot[b[1]] || seen[addr]++) { bad=1; continue }
            slot[b[1]]=b[2]
        } }
        END {
            if(bad) exit 1
            if(slot["phone"]) print "phone",slot["phone"]
            if(slot["pc"]) print "pc",slot["pc"]
            if(slot["console"]) print "console",slot["console"]
        }'
}

# Test containment numerically; comparing CIDR strings or textual prefixes
# would accept hosts outside a non-octet-aligned selector.
leigod_client_in_cidrs() {
    printf '%s\n' "$2" | awk -v host="$1" '
        function num(s,a,i,v) {
            if(split(s,a,"[.]")!=4) return -1
            for(i=1;i<=4;i++) {
                if(a[i]!~/^(0|[1-9][0-9]*)$/ || length(a[i])>3 || a[i]+0>255) return -1
                v=v*256+a[i]
            }
            return v
        }
        BEGIN { sub(/\/32$/,"",host); h=num(host) }
        { for(i=1;i<=NF;i++) if(split($i,p,"/")==2 && p[2]~/^(0|[1-9][0-9]*)$/ && p[2]<=32) {
            n=num(p[1]); size=2^(32-p[2]); if(h>=0 && n>=0 && int(h/size)==int(n/size)) found=1
        } }
        END { exit !found }'
}

# The actual routing decision must also identify a directly connected Ethernet
# LAN interface, not another network that happens to overlap the selector.
leigod_client_on_lan() {
    local route dev iface
    route=$(ip -4 route get "${1%/32}" 2>/dev/null) || return 1
    dev=$(printf '%s\n' "$route" | awk 'NR==1 && $1!~/^(local|broadcast|unreachable|blackhole|prohibit)$/ {
        d=""; for(i=1;i<=NF;i++) { if($i=="via") exit 1; if($i=="dev") d=$(i+1) } print d
    }') || return 1
    [ -n "$dev" ] || return 1
    for iface in $ebpf_interfaces; do
        [ "$iface" = "$dev" ] && ebpf_lan_ethernet "${leigod_netdir:-/sys/class/net}/$dev" && return 0
    done
    return 1
}

leigod_validate_clients() (
    bindings=$(leigod_bindings "${1:-}") || return 1
    [ -n "$bindings" ] || return 1
    while read -r slot client; do
        leigod_client_in_cidrs "$client" "$ebpf_source_cidrs" && leigod_client_on_lan "$client" || return 1
    done <<EOF
$bindings
EOF
    printf '%s\n' "$bindings"
)

leigod_slot_client() {
    printf '%s\n' "$1" | awk -v slot="$2" '$1==slot {print $2}'
}

leigod_manifest_content() {
    printf '%s\n' "$1"
    printf '%s\n' "$2" | awk 'NF {print "map", $0}'
}

leigod_session_bound() {
    local client
    client=$(leigod_slot_client "$1" "$2")
    [ -n "$client" ] && ipset test "target_$3" "${client%/32}" >/dev/null 2>&1
}

# Select unused numeric policy identifiers from the kernel's complete IPv4
# inventories. Never assume that a failed lookup means an empty table.
leigod_policy_ids() {
    local routes rules names path
    routes=$(ip -4 route show table all) || return 1
    rules=$(ip -4 rule show) || return 1
    names=$(
        for path in /etc/iproute2/rt_tables /usr/lib/iproute2/rt_tables /etc/iproute2/rt_tables.d/*.conf /usr/lib/iproute2/rt_tables.d/*.conf; do
            [ ! -f "$path" ] || cat "$path" || exit 1
        done
    ) || return 1
    printf '%s\n' @routes "$routes" @rules "$rules" @names "$names" | awk '
        function number(s, i,v,d) {
            if(s~/^[0-9]+$/) return s+0
            if(s!~/^0x[0-9a-fA-F]+$/) return -1
            s=tolower(substr(s,3))
            for(i=1;i<=length(s);i++) {d=index("0123456789abcdef",substr(s,i,1))-1; v=v*16+d}
            return v
        }
        function matches(mark,value,mask, i) {
            for(i=0;i<32;i++) {
                if(mask%2 && mark%2!=value%2) return 0
                mark=int(mark/2); value=int(value/2); mask=int(mask/2)
            }
            return 1
        }
        $0=="@routes" {mode=1; next}
        $0=="@rules" {mode=2; next}
        $0=="@names" {mode=3; next}
        mode==1 {for(i=1;i<NF;i++) if($i=="table") used[$(i+1)]=1}
        mode==2 {
            p=$1; sub(/:$/,"",p); priority[p]=1
            for(i=1;i<NF;i++) {
                if($i=="lookup" || $i=="table") used[$(i+1)]=1
                if($i=="fwmark" && $0 !~ /(^| )not( |$)/) {
                    k=split($(i+1),m,"/"); value=number(m[1]); mask=(k==2?number(m[2]):4294967295)
                    if(value<0 || mask<0) conflict=1
                    for(mark=1396899841; mark<=1396899843; mark++) if(matches(mark,value,mask)) conflict=1
                }
            }
        }
        mode==3 && number($1)>=0 {used[number($1)]=1}
        END {
            if(conflict) exit 1
            for(t=10000;t<11000 && used[t];t++);
            for(p=10000;p<11000 && priority[p];p++);
            if(t>=11000 || p>=11000) exit 1
            print t,p
        }'
}

leigod_mark() {
    case "$1" in
        phone) echo 1396899841 ;;
        pc) echo 1396899842 ;;
        console) echo 1396899843 ;;
    esac
}

# Space-separated game-id:rule-provider mappings are optional. They augment
# the vendor's domain rules with an existing subscription rule provider.
leigod_mappings() {
    printf '%s\n' "${leigod_rule_map:-}" | awk '{for(i=1;i<=NF;i++) { if($i !~ /^[A-Za-z0-9_-]+:[A-Za-z0-9_-]+$/) bad=1; else if(!seen[$i]++) print $i }} END {exit bad}'
}

leigod_rule_exists() {
    awk -v provider="$1" '{line=$0; sub(/^[[:space:]]*-[[:space:]]*/,"",line); split(line,r,","); if(r[1]=="RULE-SET" && r[2]==provider) found=1} END{exit !found}'
}

leigod_publish() {
    # Atomic rename avoids a provider reading a partially written rule list.
    # Avoid notifications (and rebuilding the matcher) when nothing changed.
    local dst="$1" tmp="$1.new"
    cat >"$tmp" || return 1
    if [ -f "$dst" ] && cmp -s "$tmp" "$dst"; then rm -f "$tmp"; else mv -f "$tmp" "$dst"; fi
}

leigod_empty_rules() {
    mkdir -p "$leigod_provider_dir" || return 1
    for lg_slot in $leigod_slots; do
        leigod_publish "$leigod_provider_dir/$lg_slot.txt" </dev/null || return 1
        for lg_map in $(leigod_mappings); do
            leigod_publish "$leigod_provider_dir/$lg_slot-${lg_map%:*}-${lg_map#*:}.txt" </dev/null || return 1
        done
    done
}

leigod_prepare_yaml() (
    rm -f "$leigod_manifest"
    [ "${leigod_mode:-OFF}" = ON ] || return 0
    [ "$firewall_area" = 1 ] || { logger '雷神分流目前需要 eBPF 仅 LAN 模式' 31; return 1; }
    for lg_cmd in jq iptables iptables-restore ipset netstat ip; do
        command -v "$lg_cmd" >/dev/null 2>&1 || { logger "雷神分流缺少 $lg_cmd" 31; return 1; }
    done
    . "$CRASHDIR/libs/ebpf_lan.sh" || return 1
    bindings=$(leigod_validate_clients "$leigod_clients") || { logger '雷神分流需要互不重复且属于当前 LAN 代理范围的 IPv4 /32 设备' 31; return 1; }
    maps=$(leigod_mappings) || { logger '雷神分流游戏 ID 与规则集映射无效' 31; return 1; }
    for map in $maps; do
        provider=${map#*:}
        if ! leigod_rule_exists "$provider" <"$TMPDIR/rules.yaml"; then
            logger "雷神分流找不到已有规则集规则：$provider" 31
            return 1
        fi
    done
    # Perform all validation before changing the base configuration. Stage the
    # three YAML sections so a vendor dependency failure leaves them untouched.
    leigod_empty_rules || return 1
    work=$(mktemp -d "$TMPDIR/leigod-yaml.XXXXXX") || return 1
    trap 'rm -rf "$work"' EXIT
    for file in proxies rule-providers rules; do cp "$TMPDIR/$file.yaml" "$work/$file.yaml" || return 1; done
    if grep -qiE 'sc-leigod-(phone|pc|console)' "$work/proxies.yaml" "$work/rule-providers.yaml"; then
        logger '雷神分流保留名称与现有配置冲突' 31
        return 1
    fi
    proxy_space=$(sed -n '/^[[:space:]]*-/ {s/-.*//;p;q;}' "$work/proxies.yaml")
    space=$(sed -n '/^[[:space:]]*[A-Za-z0-9_].*:/ {s/[^[:space:]].*//;p;q;}' "$work/rule-providers.yaml")
    space=${space:-'  '}
    for lg_file in proxies rule-providers; do
        [ -z "$(tail -c 1 "$work/$lg_file.yaml")" ] || printf '\n' >>"$work/$lg_file.yaml" || return 1
    done
    while read -r slot client; do
        printf '%s- {name: SC-LEIGOD-%s, type: direct, routing-mark: %s, ip-version: ipv4}\n' "${proxy_space:-  }" "$slot" "$(leigod_mark "$slot")" >>"$work/proxies.yaml" || return 1
        printf '%ssc-leigod-%s: {type: file, behavior: classical, format: text, path: ./sc-leigod/%s.txt}\n' "$space" "$slot" "$slot" >>"$work/rule-providers.yaml" || return 1
        for map in $maps; do
            id=${map%:*}; provider=${map#*:}
            printf '%ssc-leigod-%s-%s-%s: {type: file, behavior: classical, format: text, path: ./sc-leigod/%s-%s-%s.txt}\n' "$space" "$slot" "$id" "$provider" "$slot" "$id" "$provider" >>"$work/rule-providers.yaml" || return 1
        done
    done <<EOF
$bindings
EOF
    # Default vendor rules follow explicit ShellCrash overrides; mapped rules
    # are inserted at the referenced subscription rule's original position.
    awk -v maps="$(printf '%s\n' "$maps" | tr '\n' ' ')" -v bindings="$bindings" '
        BEGIN { n=split(maps,m," "); k=split(bindings,b,"\n"); for(j=1;j<=k;j++) {split(b[j],p," "); s[j]=p[1]; cidr[j]=p[2]} }
        function defaults(indent, j) {
            for(j=1;j<=k;j++) printf "%s- AND,((SRC-IP-CIDR,%s),(RULE-SET,sc-leigod-%s)),SC-LEIGOD-%s #雷神联动\n",indent,cidr[j],s[j],s[j]
            emitted=1
        }
        /^[ \t]*-/ {
            match($0,/^[ \t]*/); indent=substr($0,1,RLENGTH)
            if(!emitted && !/ #自定义规则$| #节点绕过$/) defaults(indent)
            line=$0; sub(/^[[:space:]]*-[[:space:]]*/,"",line); split(line,r,",")
            if(r[1]=="RULE-SET") for(i=1;i<=n;i++) {
                split(m[i],p,":"); if(p[2]!="" && r[2]==p[2]) for(j=1;j<=k;j++)
                    printf "%s- AND,((SRC-IP-CIDR,%s),(RULE-SET,%s),(RULE-SET,sc-leigod-%s-%s-%s)),SC-LEIGOD-%s\n",indent,cidr[j],p[2],s[j],p[1],p[2],s[j]
            }
        }
        { print }
        END { if(!emitted) defaults("  ") }
    ' "$work/rules.yaml" >"$work/merged.yaml" || return 1
    leigod_manifest_content "$bindings" "$maps" >"$work/clients" || return 1
    mv -f "$work/proxies.yaml" "$work/rule-providers.yaml" "$TMPDIR/" &&
        mv -f "$work/merged.yaml" "$TMPDIR/rules.yaml" &&
        mv -f "$work/clients" "$leigod_manifest"
)

# Only select fields required for routing; never export account data or tokens.
# A console slot accepts any single other official category; ambiguous sessions
# are left to the normal rules rather than picking the wrong game.
leigod_sessions() {
    local data
    data=$(jq -r '.acceleration[]? | to_entries[] | select(.value.state == 1) | .key as $cat | (.value.acc_conf | fromjson) as $c | [$cat,$c.game.id] | @tsv' "$1" 2>/dev/null) || return 1
    printf '%s\n' "$data" |
        awk -F '\t' 'NF {s=($1=="Phone"?"phone":($1=="PC"?"pc":"console")); count[s]++; if($1 ~ /^[A-Za-z0-9_]+$/ && $2 ~ /^[A-Za-z0-9_-]+$/) row[s]=s " " $1 " " $2} END{for(s in row) if(count[s]==1) print row[s]}' | sort
}

leigod_domains() {
    # s5d/s5x are the observed vendor acceleration domain rules. DNS, port-only,
    # IP and unknown service records must not become broad domain rules.
    local domains
    domains=$(jq -r --arg cat "$2" '.acceleration[]? | .[$cat]? | select(.state == 1) | .acc_conf | fromjson | .rules[]? | select(any(.serv[]?; (split("://")|first) as $scheme | $scheme=="s5d" or $scheme=="s5x")) | .host[]? | select(type=="string")' "$1" 2>/dev/null) || return 1
    printf '%s\n' "$domains" |
        awk 'length($0)<=253 && $0 ~ /^(\*\.)?([A-Za-z0-9-]+\.)+[A-Za-z][A-Za-z0-9-]*$/ { if ($0 ~ /^\*\./) print "DOMAIN-WILDCARD," tolower($0); else print "DOMAIN," tolower($0) }' | sort -u
}

leigod_endpoints() {
    # Extract only the general TCP/UDP listener, not the vendor DNS rule.
    awk -v category="target_$1" '
        $1=="-A" && $2=="GAMEACC" {
            p=target=addr=port=mark=jump=bad=0
            for(i=3;i<=NF;i++) {
                if($i=="-p") p=$(++i)
                else if($i=="-m" && ($(i+1)=="set" || $(i+1)=="tcp" || $(i+1)=="udp")) i++
                else if($i=="--match-set") { target=$(++i); if($(++i)!="src") bad=1 }
                else if($i=="--on-ip") addr=$(++i)
                else if($i=="--on-port") port=$(++i)
                else if($i=="--tproxy-mark") mark=$(++i)
                else if($i=="-j") jump=$(++i)
                else bad=1
            }
            if(split(addr,a,"[.]")!=4) bad=1
            for(i=1;i<=4;i++) if(a[i]!~/^(0|[1-9][0-9]*)$/ || length(a[i])>3 || a[i]+0>255) bad=1
            if(!bad && target==category && jump=="TPROXY" && (p=="tcp" || p=="udp") && port ~ /^[0-9]+$/ && port>0 && port<=65535 && mark=="0x99/0xffffffff") print p,addr,port,mark
        }'
}

leigod_listener_ready() {
    awk -v proto="$1" -v address="$2:$3" '$1==proto && $4==address && (proto!="tcp" || $6=="LISTEN") && $NF ~ /^[0-9]+\/acc-gw[.]router$/ {found=1} END{exit !found}'
}

leigod_render_slot() {
    local slot="$1" category="$2" game="$3" map matched=0 domains
    for map in $(leigod_mappings); do
        if [ "$game" = "${map%:*}" ]; then
            printf 'DOMAIN-WILDCARD,*\n' | leigod_publish "$leigod_provider_dir/$slot-${map%:*}-${map#*:}.txt" || return 1
            matched=1
        else
            leigod_publish "$leigod_provider_dir/$slot-${map%:*}-${map#*:}.txt" </dev/null || return 1
        fi
    done
    if [ "$matched" = 0 ] && [ -n "$category" ]; then
        domains=$(leigod_domains "$lg_conf" "$category") || return 1
        if [ -n "$domains" ]; then printf '%s\n' "$domains"; fi | leigod_publish "$leigod_provider_dir/$slot.txt"
    else
        leigod_publish "$leigod_provider_dir/$slot.txt" </dev/null
    fi
}
