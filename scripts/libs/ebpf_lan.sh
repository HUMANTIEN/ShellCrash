#!/bin/sh

# Both lists must be empty to opt into live discovery. In particular, never
# complete a partially specified manual profile with broader automatic values.
ebpf_lan_is_auto() {
    [ -z "${ebpf_interfaces:-}${ebpf_source_cidrs:-}" ]
}

ebpf_lan_ubus_device() {
    ubus call "network.interface.$1" status 2>/dev/null | jsonfilter -e '@.l3_device' 2>/dev/null
}

ebpf_lan_link_name() {
    case "$1" in
        ''|.|..|*[!a-zA-Z0-9_.-]*|lo|wan|wan[0-9._-]*|wwan*|uplink*|docker*|veth*|podman*|cni*|virbr*|lxc*|lxdbr*|incus*|tailscale*|wg[0-9]*|tun*|tap*|ppp*) return 1 ;;
    esac
    [ "${#1}" -le 15 ]
}

ebpf_lan_ethernet() {
    ebpf_lan_link_name "${1##*/}" &&
        [ ! -e "$1/master" ] &&
        [ -r "$1/type" ] && read -r ebpf_lan_type < "$1/type" && [ "$ebpf_lan_type" = 1 ] &&
        [ -r "$1/flags" ] && read -r ebpf_lan_flags < "$1/flags" &&
        [ "$((ebpf_lan_flags & 1))" -eq 1 ]
}

# Read the main routing table, not host addresses: kernel/RA connected routes
# carry the network address and real prefix length. Do not broaden it by assuming
# a mask or by interpreting gateway, policy, or host routes as LAN prefixes.
ebpf_lan_routes() {
    LC_ALL=C awk -v ipv6="${ipv6_redir:-}" '
        function v4num(s, a,n,i,v) {
            n=split(s,a,"[.]"); if (n!=4) return -1
            for (i=1;i<=4;i++) {
                if (a[i]!~/^[0-9]+$/ || a[i]+0>255) return -1
                v=v*256+a[i]
            }
            return v
        }
        BEGIN {
            zero=v4num("0.255.255.255"); multicast=v4num("224.0.0.0")
            loopLow=v4num("127.0.0.0"); loopHigh=v4num("127.255.255.255")
            llLow=v4num("169.254.0.0"); llHigh=v4num("169.254.255.255")
            aLow=v4num("10.0.0.0"); aHigh=v4num("10.255.255.255")
            bLow=v4num("172.16.0.0"); bHigh=v4num("172.31.255.255")
            cLow=v4num("192.168.0.0"); cHigh=v4num("192.168.255.255")
        }
        $1=="@4" || $1=="@6" { family=substr($1,2); next }
        $1=="default" || $1=="0.0.0.0/0" || $1=="::/0" {
            dev=gateway=""; found=0
            for (i=2;i<=NF+1;i++) {
                if (i>NF || $i=="nexthop") {
                    if (dev!="") {
                        if (family==4) printf "default 4 %s %.0f\n",dev,v4num(gateway)
                        else print "default 6",dev,(tolower(gateway)~/^fe[89ab][0-9a-f]:/ ? "link" : "unknown")
                        found=1
                    }
                    dev=gateway=""
                }
                if ($i=="via") gateway=$(++i)
                if ($i=="dev") dev=$(++i)
            }
            if (!found) print "default",family,"?"
            next
        }
        family==6 && ipv6!="ON" { next }
        split($1,p,"/")==2 && p[2]~/^[0-9]+$/ {
            dev=proto=scope=""; nonlocal=0
            for (i=2;i<=NF;i++) {
                if ($i=="dev") dev=$(i+1)
                if ($i=="proto") proto=$(i+1)
                if ($i=="scope") scope=$(i+1)
                if ($i=="via" || $i=="linkdown" || $i=="dead" || $i=="nexthop" || $i=="nhid") nonlocal=1
            }
            if (!length(dev) || nonlocal || p[2]+0==0) next
            if (family==4) {
                if (proto!="kernel" || scope!="link" || p[2]+0>=32) next
                start=v4num(p[1]); span=2^(32-p[2]); if (start<0 || start%span!=0) next
                end=start+span-1
                if (start<=zero || end>=multicast ||
                    (start<=loopHigh && end>=loopLow) || (start<=llHigh && end>=llLow)) next
                private=(start>=aLow && end<=aHigh) || (start>=bLow && end<=bHigh) || (start>=cLow && end<=cHigh)
                printf "lan 4 %s %s %s %.0f %.0f\n",dev,$1,(private ? "private" : "global"),start,end
            } else {
                if ((proto!="kernel" && proto!="ra") || p[2]+0>=128) next
                dest=tolower(p[1])
                if (dest~/^f[cd][0-9a-f][0-9a-f]:/ && p[2]+0>=7) print "lan 6",dev,$1,"private"
                else if (dest~/^[23][0-9a-f][0-9a-f][0-9a-f]:/ && p[2]+0>=3) print "lan 6",dev,$1,"global"
            }
        }
    '
}

# Output kind, interface, and CIDRs on one line. No routes or system settings
# are changed. The sysfs path may be supplied by fixture-based tests.
ebpf_lan_detect() (
    net=${1:-/sys/class/net}
    routes4=$(ip -4 route show 2>/dev/null) || exit 1
    routes6=$(ip -6 route show 2>/dev/null) || { [ "${ipv6_redir:-}" != ON ] || exit 1; routes6=; }
    routes=$(printf '%s\n' @4 "$routes4" @6 "$routes6" | ebpf_lan_routes) || exit 1
    defaults=$(printf '%s\n' "$routes" | awk '$1=="default" && !seen[$3]++ { print $3 }')
    case "$defaults" in *\?*) exit 1 ;; esac
    openwrt= lan= wan= wan6=
    if command -v ubus >/dev/null 2>&1; then
        openwrt=1
        if command -v jsonfilter >/dev/null 2>&1; then
            lan=$(ebpf_lan_ubus_device lan) || lan=
            wan=$(ebpf_lan_ubus_device wan) || wan=
            wan6=$(ebpf_lan_ubus_device wan6) || wan6=
        fi
    elif [ -f /etc/openwrt_release ]; then
        openwrt=1
    fi

    if [ -n "$lan" ]; then
        ebpf_lan_link_name "$lan" && [ "$lan" != "$wan" ] && [ "$lan" != "$wan6" ] &&
            ebpf_lan_ethernet "$net/$lan" || exit 1
        kind=openwrt
    else
        # Prefer actual LAN-named bridges, not arbitrary virtual switches.
        for link in "$net"/br-lan* "$net"/lan*; do
            name=${link##*/}
            [ -d "$link/bridge" ] && [ "$name" != "$wan" ] && [ "$name" != "$wan6" ] && ebpf_lan_ethernet "$link" || continue
            case "$name" in br-lan|br-lan[0-9._-]*|lan|lan[0-9._-]*) ;; *) continue ;; esac
            [ -z "$lan" ] || exit 1
            lan=$name
        done
        kind=bridge
    fi

    if [ -z "$lan" ]; then
        # Without authoritative LAN metadata, multiple uplinks are ambiguous.
        case "$defaults" in *'
'*) exit 1 ;; esac
        candidates=$(printf '%s\n' "$routes" | awk '
            $1=="lan" {
                connected[$3]=1
                if ($5=="private") plausible[$3]=1
                if ($2==4 && $5=="global") public4[$3]=1
            }
            END { for (dev in connected) print dev, (plausible[dev] && !public4[dev] ? "private" : "unknown") }
        ')
        kind=ethernet
        fallback=
        while IFS=' ' read -r name suitability; do
            [ "$name" != "$wan" ] && [ "$name" != "$wan6" ] &&
                [ -e "$net/$name/device" ] && ebpf_lan_ethernet "$net/$name" || continue
            if [ "$name" = "$defaults" ]; then
                [ "$suitability" = private ] && fallback=$name
                continue
            fi
            [ -z "$lan" ] && [ "$suitability" = private ] || exit 1
            lan=$name
        done <<EOF
$candidates
EOF
        if [ -z "$lan" ]; then
            # A default-route device is only a heuristic on generic Linux;
            # known OpenWrt WAN and virtual links are never inferred this way.
            [ -z "$openwrt" ] && [ -n "$fallback" ] || exit 1
            lan=$fallback
        fi
    fi

    # Never choose a device that has a default route alongside another uplink.
    case "
$defaults
" in
        *"
$lan
"*) [ "$defaults" = "$lan" ] || exit 1; kind=one-arm ;;
    esac

    cidrs=$(printf '%s\n' "$routes" | LC_ALL=C awk -v dev="$lan" -v kind="$kind" '
        function hex(s, i,n) {
            for (i=1;i<=length(s);i++) n=16*n+index("0123456789abcdef",substr(s,i,1))-1
            return n+0
        }
        function groups(s, out, halves,left,right,n,m,i) {
            split(tolower(s),halves,"::")
            n=split(halves[1],left,":"); m=split(halves[2],right,":")
            for (i=1;i<=8;i++) out[i]=0
            for (i=1;i<=n;i++) out[i]=hex(left[i])
            for (i=1;i<=m;i++) out[8-m+i]=hex(right[i])
        }
        function overlap6(a,b, pa,pb,ga,gb,bits,i,span) {
            split(a,pa,"/"); split(b,pb,"/")
            groups(pa[1],ga); groups(pb[1],gb)
            bits=(pa[2]+0<pb[2]+0 ? pa[2]+0 : pb[2]+0)
            for (i=1;bits>0;i++) {
                span=(bits>=16 ? 1 : 2^(16-bits))
                if (int(ga[i]/span)!=int(gb[i]/span)) return 0
                bits-=16
            }
            return 1
        }
        $1=="default" && $3==dev {
            if ($2==4) gw4[++gateways]=$4+0
            else if ($4!="link") bad6=1
        }
        $1=="lan" && $3==dev && !seen[$4]++ {
            prefix[++count]=$4
            if ($2==4) {
                low[count]=$6+0; high[count]=$7+0; private4[count]=($5=="private")
                if (!private4[count]) public4=1
            } else if ($5=="private") ula=1
        }
        $1=="lan" && $3!=dev {
            if ($2==4) { otherLow[++others]=$6+0; otherHigh[others]=$7+0 }
            else other6[$4]=1
        }
        END {
            if (!count) exit 1
            if (kind=="one-arm") {
                if (public4 || (!gateways && (!ula || bad6))) exit 1
                for (g=1;g<=gateways;g++) {
                    matches=0
                    for (i=1;i<=count;i++) if(private4[i] && gw4[g]>low[i] && gw4[g]<high[i]) matches++
                    if (matches!=1) exit 1
                }
            }
            for (i=1;i<=count;i++) {
                if (i in low) {
                    for (j=1;j<=others;j++) if (low[i]<=otherHigh[j] && high[i]>=otherLow[j]) exit 1
                } else {
                    for (p in other6) if (overlap6(prefix[i],p)) exit 1
                }
            }
            for (i=1;i<=count;i++) printf "%s%s", (i==1 ? "" : " "),prefix[i]
        }
    ') || exit 1
    printf '%s %s %s\n' "$kind" "$lan" "$cidrs"
)

# Apply to this process only, before validating or generating the listener.
# Local-only and existing manual profiles are untouched.
ebpf_lan_resolve() {
    case "${firewall_area:-}" in ''|1|3) ;; *) return 0 ;; esac
    ebpf_lan_is_auto || return 0
    ebpf_lan_current=$(ebpf_lan_detect "${1:-}") || return 1
    IFS=' ' read -r ebpf_lan_kind ebpf_interfaces ebpf_source_cidrs <<EOF
$ebpf_lan_current
EOF
    firewall_area=${firewall_area:-1}
}
