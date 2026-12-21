#!/bin/sh
set -e
scripts=$(CDPATH= cd -- "$(dirname "$0")/../scripts" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT HUP INT TERM
. "$scripts/libs/platform_rule_match.sh"

check_matches() {
    for row do
        printf '%s\t%s\n' "${row%%|*}" "${row#*|}"
    done >"$work/expected"
    platform_existing_groups "$work/rules" "$work/groups" >"$work/actual"
    cmp "$work/expected" "$work/actual"
}

cat >"$work/groups" <<'EOF'
🎮 国内游戏
🎮 Steam
🎮 Epic
🎮 EA
🎮 Ubisoft
🚀 游戏选择
🌀 Battle.net # West
EOF
cat >"$work/rules" <<'EOF'
  - RULE-SET,steamCN,🎮 国内游戏
  - RULE-SET,Ubisoft,🎮 Ubisoft
  - 'RULE-SET,steam,🎮 Steam' # Steam's subscription rule
  - DOMAIN-KEYWORD,playbattlegrounds,🎮 Steam
  - "RULE-SET,Epic,🎮 Epic"  # inline comment
  - RULE-SET,EA,🎮 EA
  - "GEOSITE,Blizzard,🌀 Battle.net # West"
  - MATCH,🚀 游戏选择
EOF
check_matches 'steam_web|🎮 Steam' 'steam_downloads|🎮 Steam' 'epic_store|🎮 Epic' 'ea_store|🎮 EA' 'ubisoft_store|🎮 Ubisoft' 'battlenet_store|🌀 Battle.net # West'

cat >"$work/groups" <<'EOF'
Steam Web
Steam downloads
Origin O'Reilly
Ubisoft "Connect"
Battle.net
EOF
cat >"$work/rules" <<'EOF'
- 'RULE-SET, ORIGIN, Origin O''Reilly'
- "geosite, UPlay, Ubisoft \"Connect\""
- GEOSITE,Battle-Net,Battle.net
- RULE-SET,STEAM-CDN,Steam downloads
- 'RULE-SET,steam_store,Steam Web'
- 'RULE-SET,SteamDownloads,Steam downloads'
- RULE-SET, steamCN, CN
EOF
check_matches 'steam_web|Steam Web' 'steam_downloads|Steam downloads' "ea_store|Origin O'Reilly" 'ubisoft_store|Ubisoft "Connect"' 'battlenet_store|Battle.net'

cat >"$work/groups" <<'EOF'
🚀 游戏选择
Epic
EA
Ubisoft
Steam
Steam downloads
Battle.net
Neutral Label
Generic fallback
EOF
cat >"$work/rules" <<'EOF'
- RULE-SET,epic,🚀 游戏选择
- GEOSITE,epicgames,🚀 游戏选择
- "RULE-SET,Epic,Epic" #自定义规则
- RULE-SET,ea,EA
- GEOSITE,geolocation-!cn,EA
- RULE-SET,ubisoft,Ubisoft
- AND,((NETWORK,UDP),(DOMAIN,example.com)),Ubisoft
- RULE-SET,steam,Steam
- GEOSITE,steam-downloads,Steam downloads
- RULE-SET,blizzard,Battle.net
- MATCH,Battle.net
- RULE-SET,steamish,Steam
- 'RULE-SET,ubisoft,Neutral Label' # 雷神联动 old
- RULE-SET,ubisoft,Neutral Label #节点绕过
EOF
check_matches

cat >"$work/rules" <<'EOF'
- RULE-SET,steam,Steam
- GEOSITE,steam-cdn,Steam downloads
- RULE-SET,steamCN,🚀 游戏选择
- RULE-SET,epic,epic
- RULE-SET,ea,Neutral Label
- GEOSITE,origin,Neutral Label
- RULE-SET,ea,EA #自定义规则
- 'RULE-SET,ea,EA' #节点绕过
- "GEOSITE,origin,EA" #雷神联动
EOF
check_matches 'steam_web|Steam' 'ea_store|Neutral Label'

cat >"$work/rules" <<'EOF'
- RULE-SET,steam,Steam
- RULE-SET,steamCN,Steam
- RULE-SET,epic,Epic
- GEOSITE,blizzard,Epic
- RULE-SET,ubisoft,Generic fallback
- GEOSITE,uplay,Generic fallback
- RULE-SET,origin,EA
- GEOSITE,origin,not an eligible group
EOF
check_matches

: >"$work/groups"
check_matches
