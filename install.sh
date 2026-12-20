#!/bin/sh
# Copyright (C) Juewuy

echo "***********************************************"
echo "**                 欢迎使用                  **"
echo "**                ShellCrash                 **"
echo "**                             by  Juewuy    **"
echo "***********************************************"

language=chs
url=${url:-https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev}

# 内置工具
cecho() {
    printf '%b\n' "$*"
}
dir_avail() {
    df -h >/dev/null 2>&1 && h="$2"
	df -P $h "${1:-.}" 2>/dev/null | awk 'NR==2 {print $4}'
}
ckcmd() {
    if command -v sh >/dev/null 2>&1; then
        command -v "$1" >/dev/null 2>&1
    else
        type "$1" >/dev/null 2>&1
    fi
}
# Keep this transport block identical in install.sh and install_en.sh.
# Match the runtime accelerator prefix format without fetching a helper.
install_accel_valid() (
    case "$1" in
        *[!A-Za-z0-9._:/~%-]*) return 1 ;;
        https://*) ;;
        *) return 1 ;;
    esac
    authority=${1#https://}
    authority=${authority%%/*}
    case "$authority" in
        ''|:*|.*|*:*:*) return 1 ;;
        *:*)
            case "${authority##*:}" in ''|*[!0-9]*) return 1 ;; esac
            authority=${authority%:*}
            ;;
    esac
    case "$authority" in *[!A-Za-z0-9.-]*|.) return 1 ;; esac
)
install_message() {
    if [ "$language" = chs ]; then printf '%s\n' "$1"; else printf '%s\n' "$2"; fi
}
configure_install_source() {
    # Custom bases remain direct. Never send credentials, parameters or private URLs to mirrors.
    install_base=${url%/}
    install_mirrors=
    case "$install_base" in
        *[[:space:][:cntrl:]]*)
            install_message '安装地址 url 不能包含空格或控制字符。' 'The installation base url must not contain whitespace or control characters.' >&2
            exit 1
            ;;
        https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev|\
        https://raw.githubusercontent.com/juewuy/ShellCrash/master|\
        https://raw.githubusercontent.com/juewuy/ShellCrash/stable|\
        https://raw.githubusercontent.com/juewuy/ShellCrash/dev|\
        https://github.com/HUMANTIEN/ShellCrash/raw/refs/heads/dev|\
        https://github.com/HUMANTIEN/ShellCrash/raw/dev)
            install_auto=${GITHUB_ACCEL_AUTO:-}
            if [ -n "${github_accel:-}" ]; then
                while [ "${github_accel%/}" != "$github_accel" ]; do github_accel=${github_accel%/}; done
                if ! install_accel_valid "$github_accel"; then
                    install_message 'github_accel 必须是有效的 HTTPS 加速前缀。' 'github_accel must be a valid HTTPS accelerator prefix.' >&2
                    exit 1
                fi
                install_mirrors=$github_accel
            elif [ -z "$install_auto" ] && [ -t 0 ]; then
                install_message '默认仅直连。是否允许直连失败后使用第三方镜像（gh-proxy.com、ghfast.top、ghproxy.net）？镜像可读取或修改下载内容。输入 1 同意，回车仅直连：' 'Direct only by default. Allow third-party mirrors (gh-proxy.com, ghfast.top, ghproxy.net) if direct downloads fail? They can see or modify downloads. Type 1 to allow, or press Enter for direct only:' >&2
                IFS= read -r install_auto || install_auto=
            fi
            if [ "$install_auto" = 1 ]; then
                for install_mirror in https://gh-proxy.com https://ghfast.top https://ghproxy.net; do
                    if [ "$install_mirror" != "${github_accel:-}" ]; then
                        install_mirrors=${install_mirrors:+$install_mirrors }$install_mirror
                    fi
                done
            fi
            ;;
        http://*|https://*) ;;
        *)
            install_message '安装地址 url 必须使用 HTTP 或 HTTPS。' 'The installation base url must use HTTP or HTTPS.' >&2
            exit 1
            ;;
    esac

    if ckcmd curl; then
        install_transport=curl
    elif ckcmd timeout && ckcmd wget && wget --version 2>/dev/null | grep -q '^GNU Wget '; then
        install_transport=wget
    else
        install_message '请安装 curl，或安装 GNU wget 和 timeout（不使用无法限制重定向和总时长的 wget）。' 'Install curl, or GNU wget and timeout; wget must support bounded downloads without insecure redirects.' >&2
        if [ -f /etc/openwrt_release ]; then
            if ckcmd apk; then
                printf '%s\n' 'apk update && apk add curl ca-bundle' >&2
            elif ckcmd opkg; then
                printf '%s\n' 'opkg update && opkg install curl ca-bundle' >&2
            fi
        fi
        exit 1
    fi
    install_work=$(mktemp -d "${TMPDIR:-/tmp}/shellcrash-install.XXXXXXXX") || exit 1
    trap 'rm -rf -- "$install_work"' 0
    trap 'exit 1' HUP INT TERM
}
install_download() (
    case "$2" in https://*) protocol='=https' ;; http://*) protocol='=http,https' ;; *) return 1 ;; esac
    if [ "$install_transport" = curl ]; then
        status=$(curl -q --globoff --fail --progress-bar --show-error --location --max-redirs 5 \
            --proto "$protocol" --proto-redir '=https' --connect-timeout 5 \
            --speed-limit 1 --speed-time 8 --max-time "$3" --write-out '%{http_code}' -o "$1" "$2") || return 1
        case "$status" in 2[0-9][0-9]) return 0 ;; *) return 1 ;; esac
    fi
    # GNU wget cannot limit redirect protocols like curl, so do not follow redirects.
    timeout -k 2 "$3" wget --no-config --max-redirect=0 --tries=1 --connect-timeout=5 \
        --timeout=8 --execute=check_certificate=on -q -O "$1" "$2"
)
install_version() (
    [ "$(wc -c < "$1")" -le 128 ] || return 1
    LC_ALL=C awk '
        NR != 1 { exit 1 }
        { sub(/\r$/, ""); if ($0 !~ /^[0-9]+\.[0-9]+\.[0-9]+[A-Za-z0-9]*([.+-][A-Za-z0-9]+)*$/) exit 1; version = $0 }
        END { if (!version || NR != 1) exit 1; print version }
    ' "$1"
)
install_archive_valid() (
    # A tar listing can stop at the tar end marker without checking the gzip trailer.
    gzip -t "$1" && tar -tzf "$1" > "$install_work/members" || return 1
    init_member=$(LC_ALL=C awk '
        /^\// || /(^|\/)\.\.(\/|$)/ { unsafe = 1 }
        $0 == "init.sh" || $0 == "./init.sh" { init = $0; count++ }
        END { if (unsafe || count != 1) exit 1; print init }
    ' "$install_work/members") || return 1
    tar -xOzf "$1" "$init_member" > "$install_work/init-check" && [ -s "$install_work/init-check" ]
)
fetch_install_file() {
    install_fallback=
    # Prefixes have no whitespace or glob characters. Always try the base URL first.
    for install_candidate in '' $install_mirrors; do
        if [ -n "$install_candidate" ]; then
            install_request=$install_candidate/$install_base/$1
            install_source=$install_candidate
        else
            install_request=$install_base/$1
            install_source=$(install_message '直连（原始地址）' 'direct (original URL)')
        fi
        install_message "尝试下载 $1：$install_source" "Trying $1 from $install_source" >&2
        install_file=$install_work/$1
        rm -f -- "$install_file"
        install_download "$install_file" "$install_request" "$2" || continue
        case "$1" in
            version) versionsh=$(install_version "$install_file") || continue ;;
            ShellCrash.tar.gz) install_archive_valid "$install_file" 2>/dev/null || continue ;;
        esac
        install_fallback=$install_candidate
        return 0
    done
    return 1
}
error_down() {
    cecho "请参考 \033[32mhttps://github.com/HUMANTIEN/ShellCrash/blob/dev/README_CN.md"
    cecho "\033[33m也可指定可信的 HTTPS github_accel 前缀；若使用 wget 遇到重定向，请改用 curl。\033[0m"
}

# 安装及初始化
set_alias() {
    while true; do
        echo "-----------------------------------------------"
        cecho "\033[36m请选择一个别名，或使用自定义别名：\033[0m"
        echo "-----------------------------------------------"
        cecho " 1 【\033[32mcrash\033[0m】"
        cecho " 2 【\033[32m sc \033[0m】"
        cecho " 3 【\033[32m mm \033[0m】"
        cecho " 0 退出安装"
        echo "-----------------------------------------------"
        read -p "请输入相应数字或自定义别名 > " res
        case "$res" in
        0)
            echo "安装已取消"
            exit 1
            ;;
        1)
            my_alias=crash
            ;;
        2)
            my_alias=sc
            ;;
        3)
            my_alias=mm
            ;;
        *)
            my_alias=$res
            ;;
        esac
        cmd=$(ckcmd "$my_alias" | grep 'menu.sh')
        ckcmd "$my_alias" && [ -z "$cmd" ] && {
            cecho "\033[33m此别名和当前系统内置命令/别名冲突，请换一个！\033[0m"
            sleep 1
            continue
        }
        break
    done
}
gettar() {
    if ! fetch_install_file ShellCrash.tar.gz 120; then
        cecho "\033[33m安装包下载失败或文件无效！\033[0m"
        error_down
        exit 1
    fi
    install_archive_accel=$install_fallback
    set_alias
    if [ -n "$install_old_dir" ] && [ "$install_old_dir" != / ]; then
        "$install_old_dir"/start.sh stop 2>/dev/null
        rm -rf -- "$install_old_dir" || exit 1
        cecho "\033[31m旧版本文件已卸载！\033[0m"
    fi
    mkdir -p "$CRASHDIR" || exit 1
    [ ! -x "$CRASHDIR/start.sh" ] || "$CRASHDIR"/start.sh stop 2>/dev/null
    echo "-----------------------------------------------"
    echo "开始解压文件！"
    if ! tar -zxf "$install_file" -C "$CRASHDIR"/ && ! tar -zxf "$install_file" --no-same-owner -C "$CRASHDIR"/; then
        cecho "\033[33m文件解压失败！\033[0m"
        exit 1
    fi
    if [ ! -s "$CRASHDIR/init.sh" ] || ! . "$CRASHDIR"/init.sh >/dev/null; then
        cecho "\033[33m初始化失败，请尝试本地安装！\033[0m"
        exit 1
    fi
}
set_usb_dir() {
    while true; do
        cecho "请选择安装目录"
        du -hL /mnt | awk '{print " "NR" "$2"  "$1}'
        read -p "请输入相应数字 > " num
        dir=$(du -hL /mnt | awk '{print $2}' | sed -n "$num"p)
        if [ -z "$dir" ]; then
            cecho "\033[31m输入错误！请重新设置！\033[0m"
            continue
        fi
        break 1
    done
}
set_xiaomi_dir() {
	cecho "\033[33m检测到当前设备为小米官方系统，请选择安装位置\033[0m"
	[ -d /data ] && cecho " 1 安装到 /data 目录,剩余空间：$(dir_avail /data -h)(支持软固化功能)"
	[ -d /userdisk ] && cecho " 2 安装到 /userdisk 目录,剩余空间：$(dir_avail /userdisk -h)(支持软固化功能)"
	[ -d /data/other_vol ] && cecho " 3 安装到 /data/other_vol 目录,剩余空间：$(dir_avail /data/other_vol -h)(支持软固化功能)"
	cecho " 4 安装到自定义目录(不推荐，不明勿用！)"
	cecho " 0 退出安装"
	echo "-----------------------------------------------"
	read -p "请输入相应数字 > " num
	case "$num" in
	1)
		dir=/data
		;;
	2)
		dir=/userdisk
		;;
	3)
		dir=/data/other_vol
		;;
	4)
		set_cust_dir
		;;
	*)
		exit 1
		;;
	esac
}
set_asus_usb() {
	while true; do
		echo -e "请选择U盘目录"
		du -hL /tmp/mnt | awk -F/ 'NF<=4' | awk '{print " "NR" "$2"  "$1}'
		read -p "请输入相应数字 > " num
		dir=$(du -hL /tmp/mnt | awk -F/ 'NF<=4' | awk '{print $2}' | sed -n "$num"p)
		if [ ! -f "$dir/asusware.arm/etc/init.d/S50downloadmaster" ]; then
			echo -e "\033[31m未找到下载大师自启文件：$dir/asusware.arm/etc/init.d/S50downloadmaster，请检查设置！\033[0m"
			sleep 1
		else
			break
		fi
	done
}
set_asus_dir() {
	cecho "\033[33m检测到当前设备为华硕固件，请选择安装方式\033[0m"
	cecho " 1 基于U盘+下载大师安装(支持所有固件，限ARM设备，须插入U盘或移动硬盘)"
	cecho " 2 基于自启脚本安装(仅支持部分梅林固件)"
	cecho " 0 退出安装"
	echo "-----------------------------------------------"
	read -p "请输入相应数字 > " num
	case "$num" in
	1)
		echo -e "请先在路由器网页后台安装下载大师并启用，之后选择外置存储所在目录！"
		sleep 2
		set_asus_usb
	;;
	2)
		cecho "如开机无法正常自启，请重新使用U盘+下载大师安装！"
		sleep 2
		dir=/jffs
	;;
	*)
		exit 1
	;;
	esac
}
set_cust_dir() {
    while true; do
        echo "-----------------------------------------------"
        echo '可用路径 剩余空间：'
        df -h | awk '{print $6,$4}' | sed 1d
        echo '路径是必须带 / 的格式，注意写入虚拟内存(/tmp,/opt,/sys...)的文件会在重启后消失！！！'
        read -p "请输入自定义路径 > " dir
        if [ "$(dir_avail "$dir")" = 0 ] || [ -n "$(echo "$dir" | grep -Eq '^/(tmp|opt|sys)(/|$)')" ]; then
            cecho "\033[31m路径错误！请重新设置！\033[0m"
            continue
        fi
        break 1
    done
}

setdir() {
    while true; do
        echo "-----------------------------------------------"
        cecho "\033[33m注意：安装ShellCrash至少需要预留约1MB的磁盘空间\033[0m"
        case "$systype" in
			Padavan) dir=/etc/storage ;;
			mi_snapshot) set_xiaomi_dir ;;
			asusrouter) set_asus_dir ;;
			ng_snapshot) dir=/tmp/mnt ;;
			*)
				cecho " 1 在\033[32m/etc目录\033[0m下安装(适合root用户)"
				cecho " 2 在\033[32m/usr/share目录\033[0m下安装(适合Linux系统)"
				cecho " 3 在\033[32m当前用户目录\033[0m下安装(适合非root用户)"
				cecho " 4 在\033[32m外置存储\033[0m中安装"
				cecho " 5 手动设置安装目录"
				cecho " 0 退出安装"
				echo "----------------------------------------------"
				read -p "请输入相应数字 > " num
				# 设置目录
				case "$num" in
				1)
					dir=/etc
					;;
				2)
					dir=/usr/share
					;;
				3)
					dir=~/.local/share
					mkdir -p ~/.config/systemd/user
					;;
				4)
					set_usb_dir
					;;
				5)
					set_cust_dir
					;;
				*)
					echo "安装已取消"
					exit 1
					;;
				esac
			;;
		esac

        if [ ! -w "$dir" ]; then
            cecho "\033[31m没有$dir目录写入权限！请重新设置！\033[0m"
            sleep 1
        else
            cecho "目标目录\033[32m$dir\033[0m空间剩余：$(dir_avail "$dir" -h)"
            read -p "确认安装？(1/0) > " res
            if [ "$res" = "1" ]; then
                CRASHDIR="$dir"/ShellCrash
                break
            fi
        fi
    done
}
install() {
    echo "-----------------------------------------------"
    echo "开始从服务器获取安装文件！"
    echo "-----------------------------------------------"
    gettar
    echo "-----------------------------------------------"
    echo "ShellCrash 已经安装成功!"
    [ "$profile" = "~/.bashrc" ] && echo "请执行【. ~/.bashrc > /dev/null】命令以更新环境变量！"
    [ -n "$(ls -l /bin/sh | grep -oE 'zsh')" ] && echo "请执行【. ~/.zshrc > /dev/null】命令以更新环境变量！"
    echo "-----------------------------------------------"
    cecho "\033[33m输入\033[30;47m $my_alias \033[0;33m命令即可管理！！！\033[0m"
    echo "-----------------------------------------------"
}
# 安装检查
check_systype() {
	[ -f "/etc/storage/started_script.sh" ] && {
		systype=Padavan #老毛子固件
		initdir='/etc/storage/started_script.sh'
	}
	[ -d "/jffs" ] && {
		systype=asusrouter #华硕固件
		[ -f "/jffs/.asusrouter" ] && initdir='/jffs/.asusrouter'
		[ -d "/jffs/scripts" ] && initdir='/jffs/scripts/nat-start'
	}
	[ -f "/data/etc/crontabs/root" ] && systype=mi_snapshot #小米设备
	[ -w "/var/mnt/cfg/firewall" ] && systype=ng_snapshot   #NETGEAR设备
}
check_user() {
	if [ "$USER" != "root" ] && [ -z "$systype" ]; then
		echo "当前用户:$USER"
		cecho "\033[31m请尽量使用root用户（不要直接使用sudo命令！）执行安装!\033[0m"
		echo "-----------------------------------------------"
		read -p "仍要安装？可能会产生未知错误！(1/0) > " res
		[ "$res" != "1" ] && exit 1
	fi
}
check_version() {
	if ! fetch_install_file version 15; then
		cecho "\033[33m版本下载失败或内容无效！\033[0m"
		error_down
		exit 1
	fi

	# 输出
	cecho "最新版本：\033[32m$versionsh\033[0m"
	echo "-----------------------------------------------"
	cecho "\033[44m如遇问题请加TG群反馈：\033[42;30m t.me/ShellClash \033[0m"
	cecho "\033[37m支持各种基于openwrt的路由器设备"
	cecho "\033[33m支持Debian、Centos等标准Linux系统\033[0m"
}
check_dir() {
	if [ -n "$CRASHDIR" ]; then
		echo "-----------------------------------------------"
		cecho "检测到旧的安装目录\033[36m$CRASHDIR\033[0m，是否覆盖安装？"
		cecho "\033[32m覆盖安装时不会移除配置文件！\033[0m"
		echo " 1 覆盖安装"
		echo " 2 卸载旧版本并安装"
		echo " 0 取消安装"
		read -p "请输入相应数字 > " num
		case "$num" in
		1)
			install
			;;
		2)
			install_old_dir=$CRASHDIR
			setdir
			install
			;;
		9)
			echo "测试模式，变更安装位置 $CRASHDIR"
			setdir
			install
			;;
		*)
			cecho "\033[31m已取消安装！\033[0m"
			exit 1
			;;
		esac
	else
		setdir
		install
	fi
}

install_old_dir=
check_systype
check_user
configure_install_source
check_version
check_dir
