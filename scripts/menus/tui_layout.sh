# Shared terminal layout. Lite mode skips the formatter and lets the terminal wrap.
TUI_STYLE=styled
TUI_WIDTH=72
TUI_RULE=----------------------------------------------------------------------------

# Shared UTF-8 cell estimate for wrapping and columns. Run under LC_ALL=C.
TUI_AWK_CELLS='
    function char_bytes(ch) {
        if (ch >= "\360") return 4
        if (ch >= "\340") return 3
        if (ch >= "\300") return 2
        return 1
    }

    function char_cells(ch, bytes) {
        return (bytes == 4 || (ch >= "\343\200\200" && ch <= "\357\277\246")) ? 2 : 1
    }
'

line_break() {
    local width=${COLUMNS:-72} size
    if [ -t 0 ] && [ -t 1 ]; then
        size=$(stty size 2>/dev/null) && width=${size##* }
    fi
    case "$width" in
        ''|0|*[!0-9]*) width=72 ;;
    esac
    [ "$width" -gt 76 ] && width=76
    TUI_WIDTH=$width
    printf '\n'
}

content_line() {
    local LC_ALL=C
    if [ -z "$1" ]; then
        printf '\n'
        return
    fi
    if [ "$TUI_STYLE" = lite ] || [ "$TUI_WIDTH" -lt 4 ]; then
        printf ' %b\n' "$1"
        return
    fi

    # In the C locale the byte length bounds the visible width, except for tabs.
    case "$1" in
        *'\t'*|*'\011'*|*'\11'*|*'\x09'*|*'	'*) ;;
        *)
            if [ "${#1}" -lt "$TUI_WIDTH" ]; then
                printf ' %b\n' "$1"
                return
            fi
            ;;
    esac

    printf '%b\n' "$1" | LC_ALL=C awk -v width="$((TUI_WIDTH - 1))" "$TUI_AWK_CELLS"'
            BEGIN { esc = sprintf("%c", 27); reset = esc "[0m" }

            function emit_line(next_style) {
                printf " %s%s\n", line, reset
                line = next_style
                col = 0
            }

            function emit_word(    i) {
                if (cells && col + gap + cells > width) {
                    if (col) emit_line(word_style)
                    gap = 0
                }
                if (cells) {
                    for (i = 0; i < gap; i++) line = line " "
                    col += gap + cells
                    gap = 0
                }
                line = line word
                word = ""
                cells = 0
                word_style = style
            }

            {
                for (p = 1; p <= length($0); p += bytes) {
                    ch = substr($0, p, 1)
                    bytes = 1
                    if (ch == esc && match(substr($0, p + 1), /^\[[0-9;]*m/)) {
                        bytes = RLENGTH + 1
                        seq = substr($0, p, bytes)
                        word = word seq
                        style = (seq == reset || seq == esc "[m") ? "" : style seq
                        continue
                    }
                    if (ch == " " || ch == "\t") {
                        emit_word()
                        gap += ch == "\t" ? 2 : 1
                        continue
                    }

                    # Read a whole UTF-8 character. Wide CJK characters can wrap individually.
                    bytes = char_bytes(ch)
                    ch = substr($0, p, bytes)
                    size = char_cells(ch, bytes)
                    if (size == 2) emit_word()
                    if (cells + size > width) {
                        emit_word()
                        emit_line(style)
                    }
                    word = word ch
                    cells += size
                    if (size == 2) emit_word()
                }
                emit_word()
                emit_line(style)
                gap = 0
            }
        '
}

sub_content_line() {
    if [ -n "$1" ]; then
        content_line "   $1"
    else
        content_line ""
    fi
}

separator_line() {
    local width=$TUI_WIDTH
    if [ "$TUI_STYLE" = lite ]; then
        [ "$width" -gt 28 ] && width=28
        if [ "$1" = "=" ]; then
            printf '%.*s\n' "$width" "$TUI_RULE"
        else
            printf '\n'
        fi
    elif [ "$1" = "=" ]; then
        printf '\033[36m%.*s\033[0m\n' "$width" "$TUI_RULE"
    else
        printf '\033[2m%.*s\033[0m\n' "$width" "$TUI_RULE"
    fi
}

tui_section() {
    if [ "$TUI_STYLE" = lite ]; then
        content_line "[$1]"
    else
        content_line "\033[1;36m$1\033[0m"
    fi
}

tui_choice() {
    if [ "$TUI_STYLE" = lite ]; then
        content_line "$1) $2"
    else
        content_line "\033[1;36m$1)\033[0m $2"
    fi
}

# Pair two rendered panels separated by a blank line. Print nothing if they do not fit.
tui_columns() {
    LC_ALL=C awk -v width="$TUI_WIDTH" "$TUI_AWK_CELLS"'
        BEGIN { esc = sprintf("%c", 27); middle = int(width / 2) }

        function visible_width(line,    col, p, ch, bytes) {
            for (p = 1; p <= length(line); p += bytes) {
                ch = substr(line, p, 1)
                if (ch == esc && match(substr(line, p + 1), /^\[[0-9;]*m/)) {
                    bytes = RLENGTH + 1
                    continue
                }
                bytes = char_bytes(ch)
                col += char_cells(substr(line, p, bytes), bytes)
            }
            return col + 0
        }

        /^$/ { second = 1; next }
        {
            cells = visible_width($0)
            if (second) {
                if (middle + cells > width) overflow = 1
                right[++r] = $0
            } else {
                if (cells > middle - 2) overflow = 1
                left[++l] = $0
                left_width[l] = cells
            }
        }
        function spaces(n,    out, j) {
            out = ""
            for (j = 0; j < n; j++) out = out " "
            return out
        }
        END {
            if (overflow) exit 1
            for (i = 1; (i <= l || i <= r); i++) {
                if (i <= r) printf "%s%s%s\n", left[i], spaces(middle - left_width[i]), right[i]
                else print left[i]
            }
        }
    '
}
