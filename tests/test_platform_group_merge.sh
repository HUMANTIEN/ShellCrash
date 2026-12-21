#!/bin/sh
set -eu
scripts=$(CDPATH= cd -- "$(dirname "$0")/../scripts" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT HUP INT TERM
. "$scripts/libs/platform_group_merge.sh"

cat >"$work/groups" <<'EOF'
  # Subscription groups, in original order
  - name: 🎮 国内游戏
    type: select
    proxies: [DIRECT, 🚀 游戏选择]
  - name: 🎮 Steam # exact match, not steamCN
    type: select
    proxies:
      # provider's existing choices
      - ✅ 游戏直连 # keep this
      - 🚀 游戏选择
      - 香港 01
  - {"type":"select", "name":"🎮 \u0045pic, West", proxies: [DIRECT, 'Quote''d, node', "Spot [C]"], icon: 'https://a/b'} # group
  - 'name': 'EA O''Reilly # game'
    proxies: [ ] # an empty list
    'type': 'select'
  - # group name follows
    name: 🎮 Ubisoft
    type: select
    use:
    - game-provider # indentless sequence
  - {name: Battlenet, type: select, include-all: true,}
  - type: select
    proxies: # indentless sequence
    - DIRECT
    name: 🎮 More
  - {name: Existing, type: select, proxies: [DIRECT, 'SC-PLATFORM', OTHER]}
  - {name: Existing Escaped, type: select, proxies: ["SC-PLAT\u0046ORM", DIRECT]}
  - {name: Not a select, type: url-test, proxies: [DIRECT]}
  - name: Unsupported
    type: select
    proxies: &shared [DIRECT]
  - {name: Unsupported flow items, type: select, proxies: [{name: Nested}]}
  - {name: Duplicate, type: select, proxies: [DIRECT]}
  - name: Duplicate
    type: url-test
    proxies: [DIRECT]
  - {name: 'bad\name', type: select, proxies: [DIRECT]}
  - {name: "Control\x01Name", type: select, proxies: [DIRECT]}
EOF
cat >"$work/expected-names" <<'EOF'
🎮 国内游戏
🎮 Steam
🎮 Epic, West
EA O'Reilly # game
🎮 Ubisoft
Battlenet
🎮 More
Existing
Existing Escaped
bad\name
EOF
platform_select_group_names "$work/groups" >"$work/names"
cmp "$work/expected-names" "$work/names"
cat >"$work/selected" <<'EOF'
🎮 Steam
🎮 Epic, West
EA O'Reilly # game
🎮 Ubisoft
Battlenet
🎮 More
Existing
Existing Escaped
EOF
cat >"$work/expected" <<'EOF'
  # Subscription groups, in original order
  - name: 🎮 国内游戏
    type: select
    proxies: [DIRECT, 🚀 游戏选择]
  - name: 🎮 Steam # exact match, not steamCN
    type: select
    proxies:
      # provider's existing choices
      - SC-PLATFORM
      - ✅ 游戏直连 # keep this
      - 🚀 游戏选择
      - 香港 01
  - {"type":"select", "name":"🎮 \u0045pic, West", proxies: [SC-PLATFORM, DIRECT, 'Quote''d, node', "Spot [C]"], icon: 'https://a/b'} # group
  - 'name': 'EA O''Reilly # game'
    proxies: [ SC-PLATFORM] # an empty list
    'type': 'select'
  - # group name follows
    name: 🎮 Ubisoft
    proxies: [SC-PLATFORM]
    type: select
    use:
    - game-provider # indentless sequence
  - {proxies: [SC-PLATFORM], name: Battlenet, type: select, include-all: true,}
  - type: select
    proxies: # indentless sequence
    - SC-PLATFORM
    - DIRECT
    name: 🎮 More
  - {name: Existing, type: select, proxies: [DIRECT, 'SC-PLATFORM', OTHER]}
  - {name: Existing Escaped, type: select, proxies: ["SC-PLAT\u0046ORM", DIRECT]}
  - {name: Not a select, type: url-test, proxies: [DIRECT]}
  - name: Unsupported
    type: select
    proxies: &shared [DIRECT]
  - {name: Unsupported flow items, type: select, proxies: [{name: Nested}]}
  - {name: Duplicate, type: select, proxies: [DIRECT]}
  - name: Duplicate
    type: url-test
    proxies: [DIRECT]
  - {name: 'bad\name', type: select, proxies: [DIRECT]}
  - {name: "Control\x01Name", type: select, proxies: [DIRECT]}
EOF
platform_prepend_select_groups "$work/selected" "$work/groups" >"$work/output"
cmp "$work/expected" "$work/output"
platform_prepend_select_groups "$work/selected" "$work/output" >"$work/again"
cmp "$work/output" "$work/again"

# Reject an unsafe selection before emitting even the supported group's changes.
for name in Unsupported 'Unsupported flow items' Duplicate 'Not a select' Absent; do
    printf '%s\n' '🎮 Steam' "$name" >"$work/selected"
    if platform_prepend_select_groups "$work/selected" "$work/groups" >"$work/output" 2>"$work/error"; then
        exit 1
    fi
    [ ! -s "$work/output" ]
    grep -Fq "not a unique supported select group: $name" "$work/error"
done

# Multiline flow maps cannot be identified reliably by this line parser.
cat >"$work/opaque" <<'EOF'
- {name: Safe, type: select, proxies: []}
- { name: Multiline,
    type: select, proxies: [] }
EOF
platform_select_group_names "$work/opaque" >"$work/names"
[ ! -s "$work/names" ]
printf 'Multiline\n' >"$work/selected"
if platform_prepend_select_groups "$work/selected" "$work/opaque" >"$work/output" 2>"$work/error"; then
    exit 1
fi
[ ! -s "$work/output" ]
grep -Fq 'unsupported proxy-groups syntax' "$work/error"
