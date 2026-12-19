#!/bin/sh
# Copyright (C) Juewuy

[ -n "$__IS_MODULE_DNS_LOADED" ] && return
__IS_MODULE_DNS_LOADED=1

load_lang dns

# DNS 模式设置
set_dns_mod() {
    while true; do
        [ -z "$hosts_opt" ] && hosts_opt=ON
        [ -z "$dns_protect" ] && dns_protect=ON
        [ -z "$ecs_subnet" ] && ecs_subnet=OFF
        line_break
        separator_line "="
        tui_section "$DNS_MENU_TITLE"
        content_line "$DNS_CURRENT_MODE \033[36m$dns_mod\033[0m"
        content_line "\033[33m$DNS_RESTART_NOTICE\033[0m"
        separator_line "-"
        tui_choice 1 "$DNS_SET_TO MIX: $DNS_MODE_MIX_DESC"
        tui_choice 2 "$DNS_SET_TO Route: $DNS_MODE_ROUTE_DESC"
        tui_choice 3 "$DNS_SET_TO Redir: $DNS_MODE_REDIR_DESC"
        tui_choice b "$DNS_MODE_CUSTOM"
        case "${dns_redir:-ON}" in
            LAN) dns_scope_label=$DNS_HIJACK_LAN ;;
            LOCAL) dns_scope_label=$DNS_HIJACK_LOCAL ;;
            OFF) dns_scope_label=$DNS_HIJACK_OFF ;;
            *) dns_scope_label=$DNS_HIJACK_ON ;;
        esac
        tui_choice c "$DNS_HIJACK_SWITCH: \033[36m$dns_scope_label\033[0m"
        if [ "$redir_mod" = Ebpf ]; then
            case "$firewall_area" in
                1|3) tui_choice d "$DNS_PROFILES: \033[36m${ebpf_dns_profiles:-$COMMON_UNSET}\033[0m" ;;
            esac
            tui_choice e "$DNS_IPV6: \033[36m${ebpf_dns_ipv6:-$DNS_IPV6_DEFAULT}\033[0m"
            sub_content_line "$DNS_EBPF_PORT_HINT"
        fi
        content_line ""
        if [ "$dns_mod" = custom ]; then
            content_line "\033[33m$DNS_CUSTOM_NOTICE\033[0m"
        else
            tui_choice 4 "$DNS_MENU_PROTECT: \033[36m$dns_protect\033[0m $DNS_PROTECT_DESC"
            tui_choice 5 "$DNS_MENU_HOSTS: \033[36m$hosts_opt\033[0m $DNS_HOSTS_DESC"
            tui_choice 6 "$DNS_MENU_ECS: \033[36m$ecs_subnet\033[0m $DNS_ECS_DESC"
        fi
        if [ "$redir_mod" != Ebpf ]; then
            tui_choice 7 "$DNS_MENU_REDIR: \033[36m$dns_redir_port\033[0m $DNS_REDIR_PORT_DESC"
        fi
        if [ "$dns_mod" != custom ]; then
            [ "$dns_mod" = "mix" ] &&
                content_line "8) \033[33m$DNS_FAKEIP_MENU\033[0m"
            content_line "9) \033[36m$DNS_ADV_MENU\033[0m"
            [ "$dns_mod" = "mix" ] || [ "$dns_mod" = "route" ] &&
                content_line "a) \033[32m$DNS_DIRECT_MENU\033[0m"
        fi
        content_line ""
        content_line "0) $COMMON_BACK"
        separator_line "="
        read -r -p "$COMMON_INPUT> " num || break
        case "$num" in
        "" | 0)
            break
            ;;
        1 | 2)
            if echo "$crashcore" | grep -q 'singbox' || [ "$crashcore" = meta ]; then
                [ "$num" = 1 ] && dns_mod=mix || dns_mod=route
                setconfig dns_mod "$dns_mod"
                msg_alert "\033[36m$DNS_SET_OK：$dns_mod\033[0m"
            else
                msg_alert "\033[31m$DNS_CORE_UNSUPPORTED\033[0m"
            fi
            ;;
        3)
            dns_mod=redir_host
            setconfig dns_mod "$dns_mod"
            msg_alert "\033[36m$DNS_SET_OK：$dns_mod\033[0m"
            ;;
        b)
            dns_mod=custom
            setconfig dns_mod "$dns_mod"
            msg_alert "\033[36m$DNS_SET_OK：$dns_mod\033[0m"
            ;;
        c)
            comp_box "$DNS_HIJACK_SWITCH" "$DNS_HIJACK_SCOPE_DESC"
            content_line "1) $DNS_HIJACK_ON"
            content_line "2) $DNS_HIJACK_LAN"
            content_line "3) $DNS_HIJACK_LOCAL"
            content_line "4) $DNS_HIJACK_OFF"
            content_line "0) $COMMON_BACK"
            read -r -p "$COMMON_INPUT> " num
            case "$num" in
                1) dns_redir=ON ;;
                2) dns_redir=LAN ;;
                3) dns_redir=LOCAL ;;
                4) dns_redir=OFF ;;
                *) continue ;;
            esac
            setconfig dns_redir "$dns_redir"
            common_success
            ;;
        d)
            case "$redir_mod:$firewall_area" in
                Ebpf:1|Ebpf:3) dns_edit_ebpf_policy ebpf_dns_profiles ;;
                *) errornum ;;
            esac
            ;;
        e)
            if [ "$redir_mod" = Ebpf ]; then
                dns_edit_ebpf_policy ebpf_dns_ipv6
            else
                errornum
            fi
            ;;
        4 | 5 | 6 | 8 | 9)
            if [ "$dns_mod" = custom ]; then
                msg_alert "\033[33m$DNS_CUSTOM_MANAGED_ONLY\033[0m"
                continue
            fi
            case "$num" in
        4)
            if [ "$dns_protect" = ON ]; then
                dns_protect=OFF
            else
                dns_protect=ON
            fi
            setconfig dns_protect "$dns_protect"
            common_success
            ;;
        5)
            if [ "$hosts_opt" = ON ]; then
                hosts_opt=OFF
            else
                hosts_opt=ON
            fi
            setconfig hosts_opt "$hosts_opt"
            common_success
            ;;
        6)
            if [ "$ecs_subnet" = ON ]; then
                ecs_subnet=OFF
            else
                ecs_subnet=ON
            fi
            setconfig ecs_subnet "$ecs_subnet"
            common_success
            ;;
        8) fake_ip_filter ;;
        9) set_dns_adv ;;
            esac
            ;;
        7)
            if [ "$redir_mod" = Ebpf ]; then
                msg_alert "$DNS_EBPF_PORT_HINT"
                continue
            fi
            while true; do
                if [ "$dns_mod" = custom ]; then
                    comp_box "\033[33m$DNS_CUSTOM_REDIR_HINT\033[0m" \
                        "\033[36m$DNS_CUSTOM_INPUT_REDIR_PORT\033[0m" \
                        "$DNS_INPUT_REDIR_RESET" \
                        "$DNS_INPUT_REDIR_BACK"
                else
                    comp_box "\033[31m$DNS_REDIR_WARN\033[0m" \
                        "\033[33m$DNS_REDIR_HINT 127.0.0.1:$dns_port\033[0m" \
                        "" \
                        "\033[36m$DNS_INPUT_REDIR_PORT\033[0m" \
                        "$DNS_INPUT_REDIR_RESET" \
                        "$DNS_INPUT_REDIR_BACK"
                fi
                read -r -p "$DNS_INPUT> " num
                case "$num" in
                0)
                    break
                    ;;
                r)
                    dns_redir_port="$dns_port"
                    setconfig dns_redir_port
                    common_success
                    break
                    ;;
                *)
                    if [ "$num" -ge 1 ] && [ "$num" -lt 65535 ]; then
                        if [ "$dns_mod" = custom ] || netstat -ntul 2>/dev/null | grep -q ":$num " || ss -ntul 2>/dev/null | grep -q ":$num "; then
                            dns_redir_port="$num"
                            setconfig dns_redir_port "$dns_redir_port"
                            common_success
                            break
                        else
                            msg_alert "\033[33m$DNS_REDIR_NO_SERVICE\033[0m"
                        fi
                    else
                        errornum
                    fi
                    ;;
                esac
            done
            ;;
        a)
            if [ "$dns_mod" = "mix" ] || [ "$dns_mod" = "route" ]; then
                dns_direct_domains
            else
                msg_alert "\033[33m直连域名功能仅在 mix/route 模式下可用！\033[0m"
            fi
            ;;
        *)
            errornum
            ;;
        esac
    done
}

dns_edit_ebpf_policy() {
    local value validation_error profiles='' ipv6=''
    case "$1" in
        ebpf_dns_profiles)
            comp_box "$DNS_PROFILES_HINT" "$DNS_POLICY_CORE"
            IFS= read -r -p "$COMMON_INPUT> " value || return 0
            profiles=$value
            ;;
        ebpf_dns_ipv6)
            comp_box "$DNS_IPV6_HINT" "$DNS_POLICY_CORE" \
                "1) $DNS_IPV6_DEFAULT" "2) off" "3) fake-ip" "0) $COMMON_BACK"
            read -r -p "$COMMON_INPUT> " value || return 0
            case "$value" in
                1) value='' ;;
                2) value=off ;;
                3) value=fake-ip ;;
                ''|0) return 0 ;;
                *) errornum; return 0 ;;
            esac
            ipv6=$value
            ;;
    esac
    . "$CRASHDIR/libs/ebpf_config.sh" || return 1
    if validation_error=$(ebpf_validate_dns_policy "$profiles" "$ipv6" 2>&1); then
        if setconfig "$1" "'$value'"; then
            case "$1" in
                ebpf_dns_profiles) ebpf_dns_profiles=$value ;;
                ebpf_dns_ipv6) ebpf_dns_ipv6=$value ;;
            esac
            common_success
        else
            common_failed
        fi
    else
        msg_alert -t 3 "\033[31m$validation_error\033[0m"
    fi
}

fake_ip_filter() {
    while true; do
        comp_box "\033[32m$DNS_FAKEIP_DESC\033[0m" \
            "\033[31m$DNS_FAKEIP_TIP\033[0m" \
            "\033[36m$DNS_FAKEIP_EXAMPLE\033[0m"
        if [ -s "$CRASHDIR/configs/fake_ip_filter" ]; then
            content_line "\033[33m$DNS_FAKEIP_EXIST\033[0m"
            content_line ""
            awk '{print NR") "$1}' "$CRASHDIR/configs/fake_ip_filter" |
                while IFS= read -r line; do
                    content_line "$line"
                done
        else
            content_line "\033[33m$DNS_FAKEIP_EMPTY\033[0m"
        fi
        btm_box "" \
            "0) $COMMON_BACK"
        read -r -p "$DNS_FAKEIP_EDIT> " input
        case "$input" in
        "" | 0)
            break
            ;;
        *)
            if [ "$input" -ge 1 ] 2>/dev/null; then
                if sed -i "${input}d" "$CRASHDIR/configs/fake_ip_filter"; then
                    msg_alert "\033[32m$DNS_REMOVE_OK\033[0m"
                else
                    msg_alert "\033[31m$DNS_REMOVE_FAIL\033[0m"
                fi
            else
                comp_box "$DNS_CONFIRM_ADD\033[32m$input\033[0m"
                btm_box "1) $DNS_CONFIRM_OK" \
                    "0) $COMMON_BACK"
                read -r -p "$COMMON_INPUT>" res
                if [ "$res" = 1 ]; then
                    if echo "$input" >>"$CRASHDIR/configs/fake_ip_filter"; then
                        msg_alert "\033[32m$DNS_ADD_OK\033[0m"
                    else
                        msg_alert "\033[31m$DNS_ADD_FAIL\033[0m"
                    fi
                else
                    break
                fi
            fi
            ;;
        esac
    done
}

# 直连域名管理
dns_direct_domains() {
    while true; do
        comp_box "\033[32m$DNS_DIRECT_DESC\033[0m" \
            "\033[36m$DNS_DIRECT_TIP\033[0m" \
            "$DNS_DIRECT_EXAMPLE"
        if [ -s "$CRASHDIR/configs/dns_direct_domains" ]; then
            content_line "\033[33m$DNS_DIRECT_EXIST\033[0m"
            content_line ""
            awk '{print NR") "$1}' "$CRASHDIR/configs/dns_direct_domains" |
                while IFS= read -r line; do
                    content_line "$line"
                done
        else
            content_line "\033[33m$DNS_DIRECT_EMPTY\033[0m"
        fi
        btm_box "" \
            "a) $DNS_DIRECT_ADD_LAN" \
            "r) $DNS_DIRECT_LOAD_PRESET" \
            "t) $DNS_DIRECT_TEST" \
            "0) $COMMON_BACK"
        read -r -p "$DNS_DIRECT_EDIT> " input
        case "$input" in
        "" | 0)
            break
            ;;
        a)
            comp_box "$DNS_DIRECT_INPUT_HINT"
            btm_box "1) $DNS_CONFIRM_OK" \
                "0) $COMMON_BACK"
            read -r -p "$DNS_INPUT> " domain
            case "$domain" in
            0)
                continue
                ;;
            *)
                if echo "$domain" >>"$CRASHDIR/configs/dns_direct_domains"; then
                    msg_alert "\033[32m$DNS_ADD_OK\033[0m"
                else
                    msg_alert "\033[31m$DNS_ADD_FAIL\033[0m"
                fi
                ;;
            esac
            ;;
        r)
            if [ -s "$CRASHDIR/public/dns_direct_domains.list" ]; then
                cat "$CRASHDIR/public/dns_direct_domains.list" >>"$CRASHDIR/configs/dns_direct_domains"
                msg_alert "\033[32m$DNS_DIRECT_LOAD_OK\033[0m"
            else
                msg_alert "\033[31m预设文件不存在！\033[0m"
            fi
            ;;
        t)
            comp_box "$DNS_DIRECT_TEST_INPUT"
            btm_box "1) $DNS_CONFIRM_OK" \
                "0) $COMMON_BACK"
            read -r -p "$DNS_INPUT> " test_domain
            case "$test_domain" in
            0)
                continue
                ;;
            *)
                # 使用本地 DNS 解析
                result=$(nslookup "$test_domain" 127.0.0.1:$dns_port 2>&1 || echo "解析失败")
                comp_box "$DNS_DIRECT_TEST_RESULT" \
                    "$result"
                # 判断是否在直连列表中
                if [ -f "$CRASHDIR/configs/dns_direct_domains" ] && grep -qF "$test_domain" "$CRASHDIR/configs/dns_direct_domains"; then
                    content_line "\033[32m$DNS_DIRECT_TEST_IN_LIST\033[0m"
                else
                    content_line "\033[33m$DNS_DIRECT_TEST_NOT_IN_LIST\033[0m"
                fi
                btm_box "0) $COMMON_BACK"
                read -r -p "$COMMON_INPUT> " res
                ;;
            esac
            ;;
        *)
            if [ "$input" -ge 1 ] 2>/dev/null; then
                if sed -i "${input}d" "$CRASHDIR/configs/dns_direct_domains"; then
                    msg_alert "\033[32m$DNS_REMOVE_OK\033[0m"
                else
                    msg_alert "\033[31m$DNS_REMOVE_FAIL\033[0m"
                fi
            fi
            ;;
        esac
    done
}

# DNS详细设置
set_dns_adv() {
    [ -z "$dns_failover" ] && dns_failover=OFF
    while true; do
        comp_box "\033[31m$DNS_ADV_SINGBOX_LIMIT\033[0m" \
            "$DNS_ADV_SPLIT" \
            "\033[33m$DNS_ADV_CERT\033[0m" \
            "" \
            "DIRECT-DNS：" \
            "\033[32m$dns_nameserver\033[0m" \
            "" \
            "PROXY-DNS：" \
            "\033[36m$dns_fallback\033[0m" \
            "" \
            "RESOLVER-DNS：" \
            "\033[33m$dns_resolver\033[0m" \
            "" \
            "PROXY-SERVER-DNS：" \
            "\033[33m$dns_proxy_server\033[0m" \
            ""
        btm_box "1) $DNS_ADV_EDIT_DIRECT" \
            "2) $DNS_ADV_EDIT_PROXY" \
            "3) $DNS_ADV_EDIT_RESOLVER" \
			"4) $DNS_ADV_EDIT_PROXY_SERVER" \
            "5) \033[32m$DNS_ADV_AUTO_ENCRYPT\033[0m" \
            "6) $DNS_ADV_FAILOVER：\t\033[36m$dns_failover\033[0m" \
            "9) \033[33m$DNS_ADV_RESET\033[0m" \
            "" \
            "0) $COMMON_BACK"
        read -r -p "$COMMON_INPUT> " num
        case "$num" in
        "" | 0)
            break
            ;;
        1)
            comp_box "$DNS_NOW\033[32m$dns_nameserver\033[0m"
            btm_box "\033[36m$DNS_INPUT_NEW\033[0m" \
                "$DNS_INPUT_RESET" \
                "$DNS_INPUT_REDIR_BACK"
            read -r -p "$DNS_INPUT> " res
            case "$res" in
            0)
                continue
                ;;
            r)
                dns_nameserver="127.0.0.1"
                setconfig dns_nameserver "'$dns_nameserver'"
                common_success
                ;;
            *)
                dns_nameserver=$(echo "$res" | sed 's#|#,\ #g')
                if [ -n "$dns_nameserver" ]; then
                    setconfig dns_nameserver "'$dns_nameserver'"
                    common_success
                else
                    common_failed
                fi
                ;;
            esac
            ;;
        2)
            comp_box "$DNS_NOW\033[32m$dns_fallback\033[0m"
            btm_box "\033[36m$DNS_INPUT_NEW\033[0m" \
                "$DNS_INPUT_RESET" \
                "$DNS_INPUT_REDIR_BACK"
            read -r -p "$DNS_INPUT> " res
            case "$res" in
            0)
                continue
                ;;
            r)
                dns_fallback="1.1.1.1, 8.8.8.8"
                setconfig dns_fallback "'$dns_fallback'"
                common_success
                ;;
            *)
                dns_fallback=$(echo "$res" | sed 's#|#,\ #g')
                if [ -n "$dns_fallback" ]; then
                    setconfig dns_fallback "'$dns_fallback'"
                    common_success
                else
                    common_failed
                fi
                ;;
            esac
            ;;
        3)
            comp_box "$DNS_NOW\033[32m$dns_resolver\033[0m"
            btm_box "\033[36m$DNS_INPUT_NEW\033[0m" \
                "$DNS_INPUT_RESET" \
                "$DNS_INPUT_REDIR_BACK"
            separator_line "="
            read -r -p "$DNS_INPUT> " res
            case "$res" in
            0)
                continue
                ;;
            "r")
                dns_resolver="223.5.5.5, 2400:3200::1"
                setconfig dns_resolver "'$dns_resolver'"
                common_success
                ;;
            *)
                if echo "$res" | grep -qE '://.*::'; then
                    msg_alert "\033[31m$DNS_IPV6_NOT_SUPPORT\033[0m"
                else
                    dns_resolver=$(echo "$res" | sed 's#|#,\ #g')
                    setconfig dns_resolver "'$dns_resolver'"
                    msg_alert "\033[32m$COMMON_SUCCESS\033[0m"
                fi
                ;;
            esac
            ;;
        4)
            comp_box "$DNS_NOW\033[32m$dns_proxy_server\033[0m"
            btm_box "\033[36m$DNS_INPUT_NEW\033[0m" \
                "$DNS_INPUT_RESET" \
                "$DNS_INPUT_REDIR_BACK"
            separator_line "="
            read -r -p "$DNS_INPUT> " res
            case "$res" in
            0)
                continue
                ;;
            "r")
                dns_proxy_server="$dns_resolver"
                setconfig dns_proxy_server "'$dns_proxy_server'"
                common_success
                ;;
            *)
                if echo "$res" | grep -qE '://.*::'; then
                    msg_alert "\033[31m$DNS_IPV6_NOT_SUPPORT\033[0m"
                else
                    dns_proxy_server=$(echo "$res" | sed 's#|#,\ #g')
                    setconfig dns_proxy_server "'$dns_proxy_server'"
                    msg_alert "\033[32m$COMMON_SUCCESS\033[0m"
                fi
                ;;
            esac
            ;;
		5)
            line_break
            separator_line "="
            if echo "$crashcore" | grep -qE 'meta|singbox'; then
                dns_nameserver='https://dns.alidns.com/dns-query, https://doh.pub/dns-query'
                dns_fallback='https://cloudflare-dns.com/dns-query, https://dns.google/dns-query, https://doh.opendns.com/dns-query'
                dns_resolver='https://223.5.5.5/dns-query, 2400:3200::1'
                setconfig dns_nameserver "'$dns_nameserver'"
                setconfig dns_fallback "'$dns_fallback'"
                setconfig dns_resolver "'$dns_resolver'"
                content_line "\033[32m$DNS_ENCRYPT_OK\033[0m"
            else
                content_line "\033[31m$DNS_CORE_REQUIRE\033[0m"
            fi
            separator_line "="
            ;;
        6)
            [ "$dns_failover" = "ON" ] && dns_failover=OFF || dns_failover=ON
            setconfig dns_failover "$dns_failover"
            if [ "$dns_failover" = "ON" ]; then
                msg_alert "\033[33m$DNS_ADV_FAILOVER_TIP\033[0m"
            else
                common_success
            fi
            ;;
        9)
            setconfig dns_nameserver
            setconfig dns_fallback
            setconfig dns_resolver
            . "$CRASHDIR/libs/get_config.sh"
            common_success
            ;;
        *)
            errornum
            ;;
        esac
    done
}
