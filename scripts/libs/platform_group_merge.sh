#!/bin/sh

# The input is the split proxy-groups section (a block sequence, no header).
platform_select_group_names() {
    _platform_group_merge names '' "$1"
}

# Validate every requested name before emitting any YAML. The name file is a
# newline-delimited list of literal group names, not YAML.
platform_prepend_select_groups() {
    _platform_group_merge prepend "$1" "$2"
}

_platform_group_merge() {
    PLATFORM_GROUP_LIST="$2" PLATFORM_GROUP_YAML="$3" LC_ALL=C awk -v mode="$1" '
        function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
        function left(s) { match(s, /^[ \t]*/); return RLENGTH }
        function comment(s) { return s ~ /^[ \t]*($|#)/ }
        function trailing(s) { return s ~ /^([ \t]*$|[ \t]+#)/ }
        function ch(s, i) { return substr(s, i, 1) }
        function quote(s, i,    q, c) {
            q = ch(s, i)
            for (++i; i <= length(s); ++i) {
                c = ch(s, i)
                if (q == dq && c == "\\") ++i
                else if (q == sq && c == sq && ch(s, i+1) == sq) ++i
                else if (c == q) return i
            }
            return 0
        }
        function utf8(n) {
            if (n < 128) return sprintf("%c", n)
            if (n < 2048) return sprintf("%c%c", 192+int(n/64), 128+n%64)
            if (n < 65536) return sprintf("%c%c%c", 224+int(n/4096), 128+int(n/64)%64, 128+n%64)
            return sprintf("%c%c%c%c", 240+int(n/262144), 128+int(n/4096)%64, 128+int(n/64)%64, 128+n%64)
        }
        # Return a single-line scalar decoded for exact comparison. Empty or
        # unsupported scalars return empty (group names cannot be empty).
        function scalar(s,    q, end, i, j, c, out, width, n, d) {
            s = trim(s); q = ch(s, 1)
            if (q != sq && q != dq) {
                sub(/[ \t]+#.*/, "", s); s = trim(s)
                if (index("#&*!|>@`%{}[]", q) || s ~ /^[?:-]([ \t]|$)|:[ \t]|:$/) return ""
                return s
            }
            end = quote(s, 1)
            if (!end || !trailing(substr(s, end+1))) return ""
            for (i = 2; i < end; ++i) {
                c = ch(s, i)
                if (q == sq && c == sq) ++i
                else if (q == dq && c == "\\") {
                    c = ch(s, ++i)
                    if (c in escape) c = escape[c]
                    else if (c == "x" || c == "u" || c == "U") {
                        width = (c == "x" ? 2 : (c == "u" ? 4 : 8)); n = 0
                        if (i + width >= end) return ""
                        for (j = 0; j < width; ++j) {
                            d = index("0123456789abcdef", tolower(ch(s, ++i))) - 1
                            if (d < 0) return ""
                            n = n*16+d
                        }
                        if (!n || (n >= 55296 && n <= 57343) || n > 1114111) return ""
                        c = utf8(n)
                    } else if (c != dq && c != "\\" && c != "/" && c != " ") return ""
                }
                out = out c
            }
            return out
        }
        function safe_name(s) { return s != "" && s !~ /[[:cntrl:]]|\302[\200-\237]|\342\200[\250\251]/ }
        function string_name(raw,    c, s) {
            s = scalar(raw); c = ch(trim(raw), 1)
            if (!safe_name(s)) return ""
            if (c != dq && c != sq && (tolower(s) ~ /^(true|false|null|[+-]?\.inf|\.nan|~)$/ ||
                s ~ /^[+-]?([0-9][0-9_]*(\.[0-9_]*)?|\.[0-9_]+)([eE][+-]?[0-9_]+)?$/ ||
                s ~ /^[+-]?0([xX][0-9a-fA-F_]+|[oO][0-7_]+|[bB][01_]+)$/ ||
                s ~ /^[0-9][0-9][0-9][0-9]-[0-9]+-[0-9]+([Tt ]|$)/)) return ""
            return s
        }
        function dash(s) { return s ~ /^ *-([ \t]|$)/ }
        function pad(n,    s) { while (n-- > 0) s = s " "; return s }
        function add_before(n, s, ending) { inserted[n] = s ending }
        function splice(n, i, s) { pos[n] = i; replacement[n] = s }

        # A simple mapping key followed by its value; retain byte offsets.
        function field(s,    c, i, end, key) {
            c = ch(s, 1)
            if (c == sq || c == dq) {
                end = quote(s, 1)
                if (!end) return ""
                i = end+1+left(substr(s, end+1))
                if (ch(s, i) != ":") return ""
                key = scalar(substr(s, 1, end))
            } else {
                if (!match(s, /:([ \t]|$)/)) return ""
                i = RSTART
                key = scalar(substr(s, 1, i-1))
            }
            valuepos = i+1+left(substr(s, i+1))
            return key
        }
        # Visit top-level fields/items in a single-line flow collection while
        # matching nested delimiters and ignoring those inside quoted scalars.
        function flow(s, mapping, lineno, at,    i, c, stack, prev, end, from, root, part, more, key, value, first) {
            root = mapping ? "}" : "]"; stack = root; prev = ch(s, 1); from = 2
            for (i = 2; i <= length(s); ++i) {
                c = ch(s, i)
                if ((c == sq || c == dq) && index("{[:,", prev)) {
                    end = quote(s, i); if (!end) return 0
                    i = end; prev = dq; continue
                }
                if (c == "#" && ch(s, i-1) ~ /[ \t]/) return 0
                if (length(stack) == 1 && (c == "," || c == root)) {
                    part = substr(s, from, i-from)
                    if (trim(part) != "") {
                        more = 1; first = left(part)+1
                        if (mapping) {
                            key = field(substr(part, first))
                            if (key == "") return 0
                            value = substr(part, first+valuepos-1)
                            property(key, value, lineno, at+from+first+valuepos-3)
                        } else {
                            value = scalar(part)
                            if (!safe_name(value)) return 0
                            if (value == member) has_member = 1
                        }
                    } else if (c == ",") return 0
                    if (c == root) {
                        if (!trailing(substr(s, i+1))) return 0
                        if (!mapping && !has_member) {
                            first = 2 + left(substr(s, 2))
                            proxy_line = lineno; proxy_pos = at+first-1
                            proxy_text = member (more ? ", " : "")
                        }
                        return 1
                    }
                    from = i+1
                }
                if (c == "[" || c == "{") stack = (c == "[" ? "]" : "}") stack
                else if (c == "]" || c == "}") {
                    if (c != ch(stack, 1)) return 0
                    stack = substr(stack, 2)
                }
                if (c !~ /[ \t]/) prev = c
            }
            return 0
        }
        function property(key, value, n, at,    name) {
            active = key
            if (key == "name") {
                ++name_fields
                name = string_name(value)
                if (name != "") group_names[++name_count] = name
                else if (scalar(value) == "") hidden_name = 1
            } else if (key == "type") {
                ++type_fields; select_type = (scalar(value) == "select")
            } else if (key == "proxies") {
                if (++proxy_fields != 1) bad = 1
                else if (!in_flow && comment(value)) proxy_block = 1
                else if (ch(value, 1) != "[" || !flow(value, 0, n, at)) bad = 1
            } else if (key == "<<") { bad = 1; merged = 1 }
        }
        function block_field(s, n, at,    key) {
            if (!next_field && field_count++) { next_field = n; next_field_eol = eol }
            key = field(s)
            if (key == "") { bad = 1; hidden_name = 1; active = ""; return }
            property(key, substr(s, valuepos), n, at+valuepos-1)
        }
        function block_item(s, n, indent,    entry, name) {
            if (active == "proxies" && proxy_block && indent >= map_indent && dash(s)) {
                if (!list_count) {
                    list_indent = indent; proxy_line = n; proxy_eol = eol
                    proxy_text = pad(indent) "- " member
                }
                ++list_count
                entry = substr(s, indent+2); name = scalar(entry)
                if (indent != list_indent || !safe_name(name)) bad = 1
                if (name == member) has_member = 1
                return
            }
            if (indent == map_indent) {
                if (!dash(s)) block_field(substr(s, indent+1), n, indent+1)
                else if (active == "proxies" || active == "type" || active == "name" || active == "") bad = 1
            }
            else if (indent < map_indent || active == "proxies" || active == "type" || active == "name") {
                bad = 1
                if (active == "name") hidden_name = 1
            }
        }
        function finish(    i, name, id) {
            if (!group_line) return
            if (hidden_name || (merged && !name_count)) opaque = 1
            for (i = 1; i <= name_count; ++i) {
                name = group_names[i]; id = "n" name
                if (++seen[id] == 1) ordered[++count] = name
                if (name_fields != 1 || type_fields != 1 || !select_type || bad ||
                    (proxy_block && !list_count)) continue
                eligible[id] = 1
                if (mode != "prepend" || !(id in want) || has_member) continue
                if (proxy_fields) {
                    if (proxy_block) add_before(proxy_line, proxy_text, proxy_eol)
                    else splice(proxy_line, proxy_pos, proxy_text)
                } else if (in_flow) splice(group_line, group_at+1, "proxies: [" member "], ")
                else add_before(next_field, pad(map_indent) "proxies: [" member "]", next_field_eol)
            }
        }
        function parse(s, n,    indent, entry) {
            if (comment(s)) return
            match(s, /^ */); indent = RLENGTH
            if (seq < 0) seq = indent
            if (indent == seq && dash(s)) {
                finish()
                group_line = n; name_count = name_fields = type_fields = proxy_fields = 0
                field_count = next_field = bad = hidden_name = merged = select_type = proxy_block = list_count = has_member = 0
                active = ""; proxy_line = proxy_pos = 0; map_indent = -1
                group_at = indent+2+left(substr(s, indent+2)); entry = substr(s, group_at)
                in_flow = (ch(entry, 1) == "{")
                if (in_flow) {
                    if (!flow(entry, 1, n, group_at)) { bad = 1; hidden_name = 1 }
                } else if (!comment(entry)) {
                    map_indent = group_at-1; block_field(entry, n, group_at)
                }
            } else if (!group_line || indent <= seq || in_flow) {
                opaque = 1
            } else {
                if (map_indent < 0) map_indent = indent
                block_item(s, n, indent)
            }
        }
        function fail(message) { print "ShellCrash platform groups: " message > "/dev/stderr"; exit 1 }
        BEGIN {
            source = ENVIRON["PLATFORM_GROUP_YAML"]; list = ENVIRON["PLATFORM_GROUP_LIST"]
            sq = sprintf("%c", 39); dq = "\""; member = "SC-PLATFORM"; seq = -1
            escape["a"] = "\a"; escape["b"] = "\b"; escape["t"] = escape["\t"] = "\t"
            escape["n"] = "\n"; escape["v"] = "\v"; escape["f"] = "\f"; escape["r"] = "\r"
            escape["e"] = sprintf("%c", 27); escape["N"] = utf8(133); escape["_"] = utf8(160)
            escape["L"] = utf8(8232); escape["P"] = utf8(8233)
            if (mode == "prepend") {
                while ((rc = (getline name < list)) > 0) {
                    sub(/\r$/, "", name)
                    if (!safe_name(name)) fail("invalid name in selection file: " list)
                    want["n" name] = name
                }
                if (rc < 0) fail("cannot read selection file: " list)
                close(list)
            }
            while ((rc = (getline line < source)) > 0) {
                eol = (sub(/\r$/, "", line) ? "\r" : "")
                parse(line, ++n)
            }
            if (rc < 0) fail("cannot read proxy groups: " source)
            finish(); close(source)
            if (mode == "names") {
                if (!opaque) for (i = 1; i <= count; ++i) {
                    name = ordered[i]; id = "n" name
                    if (eligible[id] && seen[id] == 1) print name
                }
                exit
            }
            for (id in want) {
                if (opaque) fail("cannot resolve " want[id] ": unsupported proxy-groups syntax")
                if (seen[id] != 1 || !eligible[id]) fail("not a unique supported select group: " want[id])
            }
            n = 0
            while ((rc = (getline line < source)) > 0) {
                ++n
                if (n in inserted) print inserted[n]
                if (n in pos) line = substr(line, 1, pos[n]-1) replacement[n] substr(line, pos[n])
                print line
            }
            if (rc < 0) fail("cannot read proxy groups: " source)
        }
    '
}
