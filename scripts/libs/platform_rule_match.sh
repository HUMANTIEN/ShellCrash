#!/bin/sh

# The group list contains one eligible select group name per line. Emit IDs in
# platform_ids order; a provider can serve both Steam IDs without duplicating rows.
platform_existing_groups() {
    LC_ALL=C awk '
        function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
        function rule_scalar(s,    q, i, c, value, rest) {
            if (!sub(/^[ \t]*-[ \t]+/, "", s)) return ""
            q = substr(s, 1, 1)
            if (q != sq && q != "\"") {
                if (match(s, /[ \t]+#/)) {
                    if (generated(substr(s, RSTART))) return ""
                    s = substr(s, 1, RSTART - 1)
                }
                return trim(s)
            }
            for (i = 2; i <= length(s); ++i) {
                c = substr(s, i, 1)
                if (q == sq && c == sq && substr(s, i + 1, 1) == sq) {
                    ++i
                } else if (q == "\"" && c == "\\") {
                    c = substr(s, ++i, 1)
                    if (c != "\"" && c != "\\" && c != "/" && c != " ") return ""
                } else if (c == q) {
                    rest = substr(s, i + 1)
                    if (rest !~ /^([ \t]+#.*|[ \t]*)$/ || generated(rest)) return ""
                    return value
                }
                value = value c
            }
            return ""
        }
        function generated(comment) {
            return comment ~ /#[ \t]*(自定义规则|节点绕过|雷神联动)([ \t]|$)/
        }
        function provider(p) {
            if (p == "steam") return "steam"
            if (p ~ /^(steam[-_ ]?(web|store|community))$/) return "steam_web"
            if (p ~ /^(steam[-_ ]?(download(s)?|cdn|content))$/) return "steam_downloads"
            if (p ~ /^(epic|epic[-_ ]?games|epic[-_ ]?(games[-_ ]?)?store)$/) return "epic_store"
            if (p ~ /^(ea|ea[-_ ]?(app|store|games)|origin|electronic[-_ ]?arts)$/) return "ea_store"
            if (p ~ /^(ubisoft|ubisoft[-_ ]?(connect|store)|uplay)$/) return "ubisoft_store"
            if (p ~ /^(battle[-_. ]?net([-_ ]?store)?|blizzard|blizzard[-_ ]?entertainment)$/) return "battlenet_store"
            return ""
        }
        function named_platform(g,    p, n) {
            g = tolower(g)
            if (g ~ /(^|[^a-z0-9])steam[-_ ]?(cn|china)([^a-z0-9]|$)/) return "domestic"
            if (g ~ /(^|[^a-z0-9])steam([-_ ]?(web|store|community|downloads?|cdn|content))?([^a-z0-9]|$)/) { p = "steam"; ++n }
            if (g ~ /(^|[^a-z0-9])epic([-_ ]?games)?([^a-z0-9]|$)/) { p = "epic_store"; ++n }
            if (g ~ /(^|[^a-z0-9])(ea([-_ ]?app)?|origin|electronic[-_ ]?arts)([^a-z0-9]|$)/) { p = "ea_store"; ++n }
            if (g ~ /(^|[^a-z0-9])(ubisoft([-_ ]?connect)?|uplay)([^a-z0-9]|$)|育碧/) { p = "ubisoft_store"; ++n }
            if (g ~ /(^|[^a-z0-9])(battle[-_. ]?net|blizzard)([^a-z0-9]|$)|暴雪|战网|戰網/) { p = "battlenet_store"; ++n }
            return n > 1 ? "shared" : p
        }
        function generic(g) {
            g = tolower(g)
            return g ~ /游戏选择|遊戲選擇|国内游戏|國內遊戲|游戏平台|遊戲平台|节点选择|節點選擇|漏网之鱼|漏網之魚/ ||
                g ~ /(^|[^a-z0-9])(games?|gaming|gaming[-_ ]?(select|proxy)|game[-_ ]?(select(ion)?|proxy)|fallback|global|proxy|select|default|final|others?|match)([^a-z0-9]|$)/
        }
        function record(id, g, family) {
            if (!(id in target)) target[id] = g
            else if (target[id] != g) conflict[id] = 1
            if (!(g in eligible)) return
            if (!(g in group_family)) group_family[g] = family
            else if (group_family[g] != family) blocked[g] = 1
        }
        BEGIN {
            sq = sprintf("%c", 39)
            count = split("steam_web steam_downloads epic_store ea_store ubisoft_store battlenet_store", ids, " ")
        }
        { sub(/\r$/, "") }
        FILENAME == ARGV[1] { if ($0 != "" && $0 !~ /[[:cntrl:]]/) ++eligible[$0]; next }
        {
            rule = rule_scalar($0)
            if (rule == "") next
            n = split(rule, fields, ",")
            kind = toupper(trim(fields[1]))
            if (kind == "AND" || kind == "OR" || kind == "NOT" || kind == "SUB-RULE") {
                # A logical rule can target a selector too, but does not prove
                # that the selector is dedicated to a platform.
                while (n > 2 && tolower(trim(fields[n])) ~ /^(no-resolve|src|dst)$/) --n
                g = trim(fields[n])
            } else {
                dest = kind == "MATCH" ? 2 : 3
                if (n < dest) next
                g = trim(fields[dest])
            }
            if (g == "") next
            alias = tolower(trim(fields[2]))
            p = kind ~ /^(RULE-SET|GEOSITE)$/ ? provider(alias) : ""
            if (p == "") {
                # Dedicated named groups may also carry explicit game aliases
                # (e.g. DOMAIN-KEYWORD,playbattlegrounds,Steam). Never infer
                # from a catch-all or broad non-platform provider.
                if (g in eligible) {
                    if (kind ~ /^(DOMAIN|DOMAIN-SUFFIX|DOMAIN-KEYWORD)$/ && named_platform(g) != "") extra_domain[g] = 1
                    else blocked[g] = 1
                }
                next
            }
            family = p ~ /^steam/ ? "steam" : p
            if (p == "steam") {
                record("steam_web", g, family)
                record("steam_downloads", g, family)
            } else record(p, g, family)
            if ((g in eligible) && !evidence[g,kind,alias]++) ++sources[g]
        }
        END {
            for (i = 1; i <= count; ++i) {
                id = ids[i]
                if (!(id in target) || conflict[id]) continue
                g = target[id]
                if (eligible[g] != 1 || blocked[g]) continue
                p = named_platform(g)
                # A neutral name needs independent matching evidence, and an
                # explicitly generic selector is never used on that basis.
                if (p == group_family[g] || (p == "" && !extra_domain[g] && sources[g] > 1 && !generic(g)))
                    printf "%s\t%s\n", id, g
            }
        }
    ' "$2" "$1"
}
