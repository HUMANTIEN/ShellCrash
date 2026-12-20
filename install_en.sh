#!/bin/sh
# Copyright (C) Juewuy

echo "***********************************************"
echo "**               Welcome to                  **"
echo "**               ShellCrash                  **"
echo "**                             by  Juewuy    **"
echo "***********************************************"

language=en
url=${url:-https://raw.githubusercontent.com/HUMANTIEN/ShellCrash/dev}

# Internal Tools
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
    cecho "Please refer to \033[32mhttps://github.com/HUMANTIEN/ShellCrash/blob/dev/README.md"
    cecho "\033[33mYou can specify a trusted HTTPS github_accel prefix. If wget encounters a redirect, use curl.\033[0m"
}

# Installation and Initialization
set_alias() {
    while true; do
        echo "-----------------------------------------------"
        cecho "\033[36mPlease select an alias or enter a custom one:\033[0m"
        echo "-----------------------------------------------"
        cecho " 1 【\033[32mcrash\033[0m】"
        cecho " 2 【\033[32m sc \033[0m】"
        cecho " 3 【\033[32m mm \033[0m】"
        cecho " 0 Exit Installation"
        echo "-----------------------------------------------"
        read -p "Enter number or custom alias > " res
        case "$res" in
        0)
            echo "Installation cancelled"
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
            cecho "\033[33mThis alias conflicts with a system command; please choose another!\033[0m"
            sleep 1
            continue
        }
        break
    done
}
gettar() {
    if ! fetch_install_file ShellCrash.tar.gz 120; then
        cecho "\033[33mInstallation package download failed or was invalid!\033[0m"
        error_down
        exit 1
    fi
    install_archive_accel=$install_fallback
    set_alias
    if [ -n "$install_old_dir" ] && [ "$install_old_dir" != / ]; then
        "$install_old_dir"/start.sh stop 2>/dev/null
        rm -rf -- "$install_old_dir" || exit 1
        cecho "\033[31mOld version uninstalled!\033[0m"
    fi
    mkdir -p "$CRASHDIR" || exit 1
    [ ! -x "$CRASHDIR/start.sh" ] || "$CRASHDIR"/start.sh stop 2>/dev/null
    echo "-----------------------------------------------"
    echo "Starting file extraction!"
    if ! tar -zxf "$install_file" -C "$CRASHDIR"/ && ! tar -zxf "$install_file" --no-same-owner -C "$CRASHDIR"/; then
        cecho "\033[33mFile extraction failed!\033[0m"
        exit 1
    fi
    if [ ! -s "$CRASHDIR/init.sh" ] || ! . "$CRASHDIR"/init.sh >/dev/null; then
        cecho "\033[33mInitialization failed; try local installation!\033[0m"
        exit 1
    fi
}
set_usb_dir() {
    while true; do
        cecho "Please select installation directory"
        du -hL /mnt | awk '{print " "NR" "$2"  "$1}'
        read -p "Enter number > " num
        dir=$(du -hL /mnt | awk '{print $2}' | sed -n "$num"p)
        if [ -z "$dir" ]; then
            cecho "\033[31mInvalid input! Please try again!\033[0m"
            continue
        fi
        break 1
    done
}
set_xiaomi_dir() {
	cecho "\033[33mXiaomi device detected, please select installation location\033[0m"
	[ -d /data ] && cecho " 1 Install to /data, Free space: $(dir_avail /data -h) (Supports soft-hardening)"
	[ -d /userdisk ] && cecho " 2 Install to /userdisk, Free space: $(dir_avail /userdisk -h) (Supports soft-hardening)"
	[ -d /data/other_vol ] && cecho " 3 Install to /data/other_vol, Free space: $(dir_avail /data/other_vol -h) (Supports soft-hardening)"
	cecho " 4 Custom directory (Not recommended for beginners!)"
	cecho " 0 Exit"
	echo "-----------------------------------------------"
	read -p "Enter number > " num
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
		echo -e "Please select USB directory"
		du -hL /tmp/mnt | awk -F/ 'NF<=4' | awk '{print " "NR" "$2"  "$1}'
		read -p "Enter number > " num
		dir=$(du -hL /tmp/mnt | awk -F/ 'NF<=4' | awk '{print $2}' | sed -n "$num"p)
		if [ ! -f "$dir/asusware.arm/etc/init.d/S50downloadmaster" ]; then
			echo -e "\033[31mDownload Master startup file not found: $dir/asusware.arm/etc/init.d/S50downloadmaster. Check settings!\033[0m"
			sleep 1
		else
			break
		fi
	done
}
set_asus_dir() {
	cecho "\033[33mAsus firmware detected, please select installation method\033[0m"
	cecho " 1 Via USB + Download Master (Supports all firmware, ARM only, USB required)"
	cecho " 2 Via startup script (Merlin firmware only)"
	cecho " 0 Exit"
	echo "-----------------------------------------------"
	read -p "Enter number > " num
	case "$num" in
	1)
		echo -e "Please install and enable Download Master in the router web UI first, then select the storage directory!"
		sleep 2
		set_asus_usb
	;;
	2)
		cecho "If auto-start fails after reboot, please use USB + Download Master method instead!"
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
        echo 'Path | Free Space:'
        df -h | awk '{print $6,$4}' | sed 1d
        echo 'Path must start with "/". Files in virtual memory (/tmp, /opt, /sys...) will be lost on reboot!!!'
        read -p "Enter custom path > " dir
        if [ "$(dir_avail "$dir")" = 0 ] || [ -n "$(echo "$dir" | grep -Eq '^/(tmp|opt|sys)(/|$)')" ]; then
            cecho "\033[31mInvalid path! Please try again!\033[0m"
            continue
        fi
        break 1
    done
}

setdir() {
    while true; do
        echo "-----------------------------------------------"
        cecho "\033[33mNote: ShellCrash requires at least 1MB of disk space\033[0m"
        case "$systype" in
			Padavan) dir=/etc/storage ;;
			mi_snapshot) set_xiaomi_dir ;;
			asusrouter) set_asus_dir ;;
			ng_snapshot) dir=/tmp/mnt ;;
			*)
				cecho " 1 Install in \033[32m/etc\033[0m (Best for root users)"
				cecho " 2 Install in \033[32m/usr/share\033[0m (Standard Linux systems)"
				cecho " 3 Install in \033[32mUser Directory\033[0m (Best for non-root users)"
				cecho " 4 Install on \033[32mExternal Storage\033[0m"
				cecho " 5 Manual path entry"
				cecho " 0 Exit"
				echo "----------------------------------------------"
				read -p "Enter number > " num
				# Set Dir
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
					echo "Installation cancelled"
					exit 1
					;;
				esac
			;;
		esac

        if [ ! -w "$dir" ]; then
            cecho "\033[31mNo write permission for $dir! Please reset!\033[0m"
            sleep 1
        else
            cecho "Target directory: \033[32m$dir\033[0m | Free space: $(dir_avail "$dir" -h)"
            read -p "Confirm installation? (1/0) > " res
            if [ "$res" = "1" ]; then
                CRASHDIR="$dir"/ShellCrash
                break
            fi
        fi
    done
}
install() {
    echo "-----------------------------------------------"
    echo "Retrieving installation files from server..."
    echo "-----------------------------------------------"
    gettar
    echo "-----------------------------------------------"
    echo "ShellCrash installed successfully!"
    [ "$profile" = "~/.bashrc" ] && echo "Please run [. ~/.bashrc > /dev/null] to update environment variables!"
    [ -n "$(ls -l /bin/sh | grep -oE 'zsh')" ] && echo "Please run [. ~/.zshrc > /dev/null] to update environment variables!"
    echo "-----------------------------------------------"
    cecho "\033[33mType \033[30;47m $my_alias \033[0;33m to start management dashboard!!!\033[0m"
    echo "-----------------------------------------------"
}
# Pre-Install Checks
check_systype() {
	[ -f "/etc/storage/started_script.sh" ] && {
		systype=Padavan # Padavan Firmware
		initdir='/etc/storage/started_script.sh'
	}
	[ -d "/jffs" ] && {
		systype=asusrouter # Asus Firmware
		[ -f "/jffs/.asusrouter" ] && initdir='/jffs/.asusrouter'
		[ -d "/jffs/scripts" ] && initdir='/jffs/scripts/nat-start'
	}
	[ -f "/data/etc/crontabs/root" ] && systype=mi_snapshot # Xiaomi device
	[ -w "/var/mnt/cfg/firewall" ] && systype=ng_snapshot   # NETGEAR device
}
check_user() {
	if [ "$USER" != "root" ] && [ -z "$systype" ]; then
		echo "Current User: $USER"
		cecho "\033[31mPlease use the root user (do not use sudo directly!) to install!\033[0m"
		echo "-----------------------------------------------"
		read -p "Install anyway? Unknown errors may occur! (1/0) > " res
		[ "$res" != "1" ] && exit 1
	fi
}
check_version() {
	if ! fetch_install_file version 15; then
		cecho "\033[33mVersion download failed or was invalid!\033[0m"
		error_down
		exit 1
	fi

	# Output
	cecho "Latest Version: \033[32m$versionsh\033[0m"
	echo "-----------------------------------------------"
	cecho "\033[44mFor issues, please join the TG group: \033[42;30m t.me/ShellClash \033[0m"
	cecho "\033[37mSupports various OpenWrt-based router devices"
	cecho "\033[33mSupports Debian, Centos and standard Linux systems\033[0m"
}
check_dir() {
	if [ -n "$CRASHDIR" ]; then
		echo "-----------------------------------------------"
		cecho "Old installation detected at \033[36m$CRASHDIR\033[0m. Overwrite?"
		cecho "\033[32mConfiguration files will NOT be removed during overwrite!\033[0m"
		echo " 1 Overwrite Installation"
		echo " 2 Uninstall old version and reinstall"
		echo " 0 Cancel"
		read -p "Enter number > " num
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
			echo "Test Mode: Changing installation path $CRASHDIR"
			setdir
			install
			;;
		*)
			cecho "\033[31mInstallation cancelled!\033[0m"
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
