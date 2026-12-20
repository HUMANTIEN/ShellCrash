#!/bin/sh
# Leigod keeps ownership of its authenticated game sessions. ShellCrash owns
# LAN interception; only explicitly selected Mihomo sockets enter GAMEACC's
# live TProxy listeners. No device identity or vendor configuration is changed.

leigod_slots='phone pc console'
leigod_chain=SC_LEIGOD
leigod_table=199
leigod_priority=98
leigod_provider_dir="$BINDIR/sc-leigod"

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
    printf '%s\n' "${leigod_rule_map:-}" | awk '{for(i=1;i<=NF;i++) if($i ~ /^[A-Za-z0-9_-]+:[A-Za-z0-9_-]+$/ && !seen[$i]++) print $i}'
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

leigod_prepare_yaml() {
    [ "${leigod_mode:-OFF}" = ON ] || return 0
    [ "$firewall_area" = 1 ] || { logger '雷神分流目前需要 eBPF 仅 LAN 模式' 31; return 1; }
    for lg_cmd in jq iptables iptables-restore netstat ip; do
        command -v "$lg_cmd" >/dev/null 2>&1 || { logger "雷神分流缺少 $lg_cmd" 31; return 1; }
    done
    leigod_empty_rules || return 1
    local slot map id provider space proxy_space
    proxy_space=$(sed -n '/^[[:space:]]*-/ {s/-.*//;p;q;}' "$TMPDIR/proxies.yaml")
    space=$(sed -n '/^[[:space:]]*[A-Za-z0-9_].*:/ {s/[^[:space:]].*//;p;q;}' "$TMPDIR/rule-providers.yaml")
    space=${space:-'  '}
    for lg_file in proxies rule-providers; do
        [ -z "$(tail -c 1 "$TMPDIR/$lg_file.yaml")" ] || printf '\n' >>"$TMPDIR/$lg_file.yaml"
    done
    for map in $(leigod_mappings); do
        provider=${map#*:}
        if ! leigod_rule_exists "$provider" <"$TMPDIR/rules.yaml"; then
            logger "雷神分流找不到已有规则集规则：$provider" 31
            return 1
        fi
    done
    for slot in $leigod_slots; do
        printf '%s- {name: SC-LEIGOD-%s, type: direct, routing-mark: %s, ip-version: ipv4}\n' "${proxy_space:-  }" "$slot" "$(leigod_mark "$slot")" >>"$TMPDIR/proxies.yaml"
        printf '%ssc-leigod-%s: {type: file, behavior: classical, format: text, path: ./sc-leigod/%s.txt}\n' "$space" "$slot" "$slot" >>"$TMPDIR/rule-providers.yaml"
        for map in $(leigod_mappings); do
            id=${map%:*}; provider=${map#*:}
            printf '%ssc-leigod-%s-%s-%s: {type: file, behavior: classical, format: text, path: ./sc-leigod/%s-%s-%s.txt}\n' "$space" "$slot" "$id" "$provider" "$slot" "$id" "$provider" >>"$TMPDIR/rule-providers.yaml"
        done
    done
    # Supplement an existing RULE-SET at its original position, preserving
    # rules which precede it (e.g. SteamCN). Unmapped games use vendor domains.
    {
        for slot in $leigod_slots; do printf ' - RULE-SET,sc-leigod-%s,SC-LEIGOD-%s\n' "$slot" "$slot"; done
        awk -v maps="$(leigod_mappings | tr '\n' ' ')" -v slots="$leigod_slots" '
            BEGIN { n=split(maps,m," "); k=split(slots,s," ") }
            {
                line=$0; sub(/^[[:space:]]*-[[:space:]]*/,"",line); split(line,r,",")
                if (r[1]=="RULE-SET") for(i=1;i<=n;i++) {
                    split(m[i],p,":"); if(p[2]!="" && r[2]==p[2]) for(j=1;j<=k;j++)
                        printf " - AND,((RULE-SET,%s),(RULE-SET,sc-leigod-%s-%s-%s)),SC-LEIGOD-%s\n",p[2],s[j],p[1],p[2],s[j]
                }
                print
            }' "$TMPDIR/rules.yaml"
    } >"$TMPDIR/leigod-rules.yaml" && mv -f "$TMPDIR/leigod-rules.yaml" "$TMPDIR/rules.yaml"
}

# Only select fields required for routing; never export account data or tokens.
# A console slot accepts any single other official category; ambiguous sessions
# are left to the normal rules rather than picking the wrong game.
leigod_sessions() {
    local data
    data=$(jq -r '.acceleration[]? | to_entries[] | select(.value.state == 1) | .key as $cat | (.value.acc_conf | fromjson) as $c | [$cat,$c.game.id] | @tsv' "$1" 2>/dev/null) || return 1
    printf '%s\n' "$data" |
        awk -F '\t' '$1 ~ /^[A-Za-z0-9_]+$/ && $2 ~ /^[A-Za-z0-9_-]+$/ {s=($1=="Phone"?"phone":($1=="PC"?"pc":"console")); count[s]++; row[s]=s " " $1 " " $2} END{for(s in row) if(count[s]==1) print row[s]}' | sort
}

leigod_domains() {
    # s5d/s5x are the observed vendor acceleration domain rules. DNS, port-only,
    # IP and unknown service records must not become broad domain rules.
    jq -r --arg cat "$2" '.acceleration[]? | .[$cat]? | select(.state == 1) | .acc_conf | fromjson | .rules[]? | select(any(.serv[]?; (split("://")|first) as $scheme | $scheme=="s5d" or $scheme=="s5x")) | .host[]? | select(type=="string")' "$1" 2>/dev/null |
        awk 'length($0)<=253 && $0 ~ /^(\*\.)?([A-Za-z0-9-]+\.)+[A-Za-z][A-Za-z0-9-]*$/ { if ($0 ~ /^\*\./) print "DOMAIN-WILDCARD," tolower($0); else print "DOMAIN," tolower($0) }' | sort -u
}

leigod_endpoints() {
    # Extract only the general TCP/UDP listener, not the vendor DNS rule.
    awk -v category="target_$1" '
        $1=="-A" && $2=="GAMEACC" {
            p=target=addr=port=mark=dns=0
            for(i=3;i<=NF;i++) {
                if($i=="-p") p=$(i+1)
                if($i=="--match-set") target=$(i+1)
                if($i=="--on-ip") addr=$(i+1)
                if($i=="--on-port") port=$(i+1)
                if($i=="--tproxy-mark") mark=$(i+1)
                if($i=="--dports" || $i=="--dport") dns=1
            }
            if(!dns && target==category && (p=="tcp" || p=="udp") && addr ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ && port ~ /^[0-9]+$/ && port>0 && port<=65535 && mark=="0x99/0xffffffff") print p,addr,port,mark
        }'
}

leigod_listener_ready() {
    awk -v proto="$1" -v address="$2:$3" '$1==proto && $4==address && $NF ~ /\/acc-gw[.]router/ {found=1} END{exit !found}'
}

leigod_render_slot() {
    local slot="$1" category="$2" game="$3" map matched=0
    for map in $(leigod_mappings); do
        if [ "$game" = "${map%:*}" ]; then
            printf 'DOMAIN-WILDCARD,*\n' | leigod_publish "$leigod_provider_dir/$slot-${map%:*}-${map#*:}.txt" || return 1
            matched=1
        else
            leigod_publish "$leigod_provider_dir/$slot-${map%:*}-${map#*:}.txt" </dev/null || return 1
        fi
    done
    if [ "$matched" = 0 ] && [ -n "$category" ]; then
        leigod_domains "$lg_conf" "$category" | leigod_publish "$leigod_provider_dir/$slot.txt"
    else
        leigod_publish "$leigod_provider_dir/$slot.txt" </dev/null
    fi
}
