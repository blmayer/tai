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
f="$tmp/a file"

fail() { printf 'FAIL %s\n' "$1" >&2; exit 1; }

# reads name range want
reads() {
	got=$(fs_read "$f" "$2" 2>&1) || true
	[ "$got" = "$(printf "$3")" ] || fail "read $1: $got"
}
# edits name before old new multi after
edits() {
	printf '%b' "$2" > "$f"
	old=$(printf '%b.' "$3")
	fs_edit "$f" "${old%.}" "$4" "$5" > "$tmp/msg" 2>&1 || fail "edit $1: $(cat "$tmp/msg")"
	printf '%b' "$6" | cmp -s - "$f" || fail "edit $1: $(cat "$f")"
}
# refuses name before old message. The file must not change.
refuses() {
	printf '%b' "$2" > "$f"
	if fs_edit "$f" "$(printf '%b' "$3")" NEW false > "$tmp/msg" 2>&1; then fail "allowed $1"; fi
	grep -qF -e "$4" "$tmp/msg" || fail "refuse $1: $(cat "$tmp/msg")"
	printf '%b' "$2" | cmp -s - "$f" || fail "refuse $1 changed the file"
}

printf 'a:x\nb\nc\n' > "$f"
reads all '' '1: a:x\n2: b\n3: c'
reads one 2 '2: b'
reads pair 2:3 '2: b\n3: c'
reads past 2:99 '2: b\n3: c'
reads open '2:$' '2: b\n3: c'
reads tail '-2:$' '2: b\n3: c'
reads last '$' '3: c'
reads zero 0 '1: a:x'
reads zeros 02 '2: b'
reads tailone '-1:$' '3: c'
reads tailall '-3:$' '1: a:x\n2: b\n3: c'
reads octal '-02:$' '2: b\n3: c'
for r in 9 3:2 x 1:2:3 '-9:$' '-08:$' '$$' '$:$' 2: :2 -2 ' 2' 99999999999999999999 1:99999999999999999999; do
	reads "bad $r" "$r" "Error: Invalid range $r"
done

printf '  a\n\tb \n\nend' > "$f"
reads indent '' '1:   a\n2: \tb \n3: \n4: end'
reads noeol '$' '4: end'
: > "$f"
reads empty '' '1: '
reads 'empty 1' 1 'Error: Invalid range 1'

# Whitespace at the ends of a line is ignored.
edits 'indent in file' '    a b\n' 'a b' z false 'z\n'
edits 'indent in old' 'a b\n' '    a b' z false 'z\n'
edits 'tab for spaces' '\ta b\n' '    a b' '  z' false '  z\n'
edits 'trailing in file' 'a b \t\n' 'a b' z false 'z\n'
edits 'trailing in old' 'a b\n' 'a b  ' z false 'z\n'
edits 'spaces on blank' 'a\n   \nb\n' 'a\n\nb' z false 'z\n'
edits 'only spaces' 'a\n \nb\n' '  ' z false 'a\nz\nb\n'
refuses 'indent only differs' 'if\n    a\nelse\n        a\n' '    a' 'at lines 2, 4.'

# Whitespace inside a line must match.
missing='old_text was not found'
refuses 'two in file' 'a  b\n' 'a b' "$missing"
refuses 'two in old' 'a b\n' 'a  b' "$missing"
refuses 'tab inside' 'a\tb\n' 'a b' "$missing"
refuses 'space in old' 'ab\n' 'a b' "$missing"
refuses 'space in file' 'a b\n' ab "$missing"
refuses 'inside a block' 'x\na  b\n' 'x\na b' "$missing"
edits 'same inside' 'a  b\n' 'a  b' z false 'z\n'
edits 'picks by inside' 'a b\na  b\na\tb\n' 'a  b' z false 'a b\nz\na\tb\n'
edits 'new kept' 'a\n' a '  x  y	z ' false '  x  y	z \n'

# Corner cases.
refuses 'part of a line' 'abc\n' b "$missing"
refuses 'old too long' 'a\n' 'a\nb' "$missing"
refuses 'empty file' '' a "$missing"
refuses 'two blanks' '\n\n' ' ' 'matches 2 places'
edits 'fill empty' '' '' z false 'z\n'
edits 'whole file' 'a\nb\n' 'a\nb' z false 'z\n'
edits 'last line' 'a\nb\n' b z false 'a\nz\n'
edits 'empty new' 'a\nb\nc\n' b '' false 'a\nc\n'
edits 'delete line' 'a\nb\nc\n' 'b\n' '' false 'a\nc\n'
edits 'delete first' 'a\nb\n' 'a\n' '' false 'b\n'
edits 'delete last' 'a\nb\n' 'b\n' '' false 'a\n'
edits 'delete block' 'a\n  b\nc\nd\n' 'b\nc\n' '' false 'a\nd\n'
edits 'many breaks in old' 'a\n\nb\n' 'a\n\n\n' z false 'z\n\nb\n'
edits 'delete blank' 'a\n\nb\n' '\n' '' false 'a\nb\n'
edits 'delete all' 'x\na\nx\n' 'x\n' '' true 'a\n'
edits 'delete crlf' 'a\r\nb\r\nc\r\n' 'b\n' '' false 'a\r\nc\r\n'
edits 'break in both' 'a\nb\nc\n' 'b\n' 'z
' false 'a\nz\nc\n'
edits 'break in old' 'a\nb\nc\n' 'b\n' z false 'a\nz\nc\n'
edits 'break in new' 'a\nb\nc\n' b 'z
' false 'a\nz\nc\n'
edits 'only breaks in new' 'a\nb\nc\n' b '

' false 'a\nc\n'
edits 'leave a blank' 'a\nb\nc\n' 'a\nb\nc' 'a

c' false 'a\n\nc\n'
edits 'blank before' 'a\nb\n' b '
b' false 'a\n\nb\n'
edits 'nothing to insert' 'a\n' '' '' false 'a\n'
edits 'insert with break' 'a\n' '' 'z
' false 'z\na\n'
edits 'new has old' 'a\n' a 'a
a' true 'a\na\n'
edits 'side by side' 'a\na\nb\na\n' a z true 'z\nz\nb\nz\n'
edits 'dashes' '-e\n-v\n' '-e' '-n' false '-n\n-v\n'
edits 'colons' '1:a\n1:b\n' '1:b' '2:c' false '1:a\n2:c\n'
edits 'utf8' 'é ü\nx\n' 'é ü' 'ñ' false 'ñ\nx\n'
edits 'bad utf8' '\0377\nb\n' b z false '\0377\nz\n'
edits 'crlf' 'a\r\nb\r\nc\r\n' b 'x
y' false 'a\r\nx\r\ny\r\nc\r\n'
edits 'crlf insert' 'a\r\n' '' z false 'z\r\na\r\n'
edits block 'a\n\tb c\nd\n' 'a\nb c' 'x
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

# The edit tool, from the JSON arguments to the file.
sed -n '/^tool_args()/,/^}/p;/^bad_path()/,/^}/p;/^run_edit()/,/^}/p' ./tai > "$tmp/tool.sh"
# shellcheck disable=SC1091
. "$tmp/tool.sh"
show_call() { :; }
show_out() { :; }
root=$tmp cache=$tmp state=$tmp/state.json resultf=$tmp/result
# tool name old new after, with old and new as JSON strings
tool() {
	printf 'a\nb\nc\n' > "$f"
	printf '{"file":"a file","old_text":%s,"new_text":%s}' "$2" "$3" |
		jq -Rs '{io: {tool: {function: {arguments: .}}}}' > "$state"
	run_edit
	printf '%b' "$4" | cmp -s - "$f" || fail "tool $1: $(cat "$f" "$resultf")"
}
for o in '"b"' '"b\n"' '"b\n\n"'; do
	for n in '"z"' '"z\n"' '"z\n\n"'; do
		tool "$o to $n" "$o" "$n" 'a\nz\nc\n'
	done
	for n in '""' '"\n"'; do
		tool "$o to $n" "$o" "$n" 'a\nc\n'
	done
done
tool 'two lines' '"a\nb\n"' '"x\ny"' 'x\ny\nc\n'
printf 'a\nb\nc\n' > "$f"
printf '%s' '{"file":"a file","old_text":"\n","new_text":"z"}' |
	jq -Rs '{io: {tool: {function: {arguments: .}}}}' > "$state"
run_edit
grep -q 'was not found' "$resultf" || fail "only breaks in old: $(cat "$resultf")"
printf 'ok\n'
