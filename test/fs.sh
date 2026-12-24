#!/bin/sh
# fs_read and fs_edit, taken from ./tai.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sed -n '/^fs_read()/,/^if /p' ./tai | sed '$d' > "$tmp/fns.sh"
sed -n '/^is_bin()/,/^}/p' ./tai >> "$tmp/fns.sh"
# shellcheck disable=SC1091
. "$tmp/fns.sh"
f=$tmp/f

fail() { printf 'FAIL %s\n' "$1" >&2; exit 1; }

# reads name range want
reads() {
	got=$(fs_read "$f" "$2") || true
	[ "$got" = "$(printf "$3")" ] || fail "read $1: $got"
}
# edits name before old new multi after
edits() {
	printf "$2" > "$f"
	fs_edit "$f" "$(printf "$3")" "$4" "$5" > "$tmp/msg" || fail "edit $1: $(cat "$tmp/msg")"
	printf "$6" | cmp -s - "$f" || fail "edit $1: $(cat "$f")"
}

printf 'a:x\nb\nc\n' > "$f"
reads all '' '1: a:x\n2: b\n3: c'
reads one 2 '2: b'
reads pair 2:3 '2: b\n3: c'
reads past 2:99 '2: b\n3: c'
reads open '2:$' '2: b\n3: c'
reads tail '-2:$' '2: b\n3: c'
reads last '$' '3: c'
for r in 9 3:2 x 1:2:3 '-9:$' '$$'; do
	reads "bad $r" "$r" "Error: Invalid range $r"
done

edits space 'alpha  beta\ngamma\n' 'alpha beta' delta false 'delta\ngamma\n'
edits block 'a\n\tb  c\nd\n' 'a\nb c' 'x
y' false 'x\ny\nd\n'
edits multi 'one\none\n' one two true 'two\ntwo\n'
edits overlap 'a\na\na\n' 'a\na' b true 'b\na\n'
edits retry 'a\nx\na\nb\n' 'a\nb' z false 'a\nx\nz\n'
edits blank 'a\n\nb\n' '\nb' z false 'a\nz\n'
edits insert 'a\n' '' top false 'top\na\n'
edits noeol 'a\nb' b z false 'a\nz\n'
edits literal 'a.*[b]\\n&/\n' 'a.*[b]\\n&/' '\n & $x /' false '\\n & $x /\n'

printf 'one\nx\none\n' > "$f"
if fs_edit "$f" one two false > "$tmp/msg"; then fail "many matches allowed"; fi
grep -q 'matches 2 places, at lines 1, 3\.' "$tmp/msg" || fail "many text: $(cat "$tmp/msg")"
[ "$(cat "$f")" = "$(printf 'one\nx\none')" ] || fail "many changed the file"

printf 'keep\nthis\n' > "$f"
chmod 755 "$f"
if fs_edit "$f" "$(printf 'keep\nmissing')" x false > "$tmp/msg"; then fail miss; fi
grep -q 'Call read on this file.* 1/2 ' "$tmp/msg" || fail "miss text: $(cat "$tmp/msg")"
[ "$(cat "$f")" = "$(printf 'keep\nthis')" ] || fail "miss changed the file"
fs_edit "$f" keep kept false
[ -x "$f" ] || fail "mode lost"

is_bin "$f" && fail "text seen as binary"
printf 'a\000b' > "$f"
is_bin "$f" || fail "binary seen as text"
printf 'ok\n'
