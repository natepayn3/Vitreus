#!/bin/sh
# dev/language-rig-test.sh — S8 at runtime, in the rig: the session's language, the save, the read-back at start.
#
#   dev/language-rig-test.sh          (about 90 s; it starts and stops two rigs)
#
# The last stage makes the rig start on a chosen language: the rig seeds its data from ~/.local/share/pleamar/vitreus,
# so the file is put there for a moment and any file of yours with that name is put back at the end.
set -eu
cd "$(dirname "$0")/.."
export RIG=${RIG:-/tmp/vlang-rig}
DATA=$HOME/.local/share/pleamar/vitreus
fail=0
expect() { if [ "$2" = "$3" ]; then echo "ok   · $1"; else echo "FAIL · $1: got '$2', wanted '$3'"; fail=1; fi; }
json() { tr -d ' \n' < "$RIG/data/pleamar/vitreus/language.json"; }

backup=""
if [ -f "$DATA/language.json" ]; then backup=$(mktemp); cp "$DATA/language.json" "$backup"; fi
restore() {
    if [ -n "$backup" ]; then mv "$backup" "$DATA/language.json"; else rm -f "$DATA/language.json"; fi
}
trap restore EXIT INT TERM

dev/rig stop >/dev/null 2>&1 || true
rm -rf "$RIG"
LANG=es_ES.UTF-8 LC_ALL= LC_MESSAGES= dev/rig start 300 >/dev/null
expect "S8: fresh start, system on es_ES" "$(dev/rig say 'get locale')" "es"
expect "S8: the choice starts as system" "$(dev/rig say 'get language')" "system"

dev/rig say "fact language english" >/dev/null
sleep 1
expect "S8: english -> en" "$(dev/rig say 'get locale')" "en"
expect "S8: language.json after english" "$(json)" '{"language":"english"}'
expect "S8: english is saved by name" "$(dev/rig say 'get language')" "english"
dev/rig say "fact language spanish" >/dev/null
sleep 1
expect "S8: spanish -> es" "$(dev/rig say 'get locale')" "es"
expect "S8: language.json after spanish" "$(json)" '{"language":"spanish"}'
dev/rig stop

mkdir -p "$DATA"
printf '{"language":"english"}' > "$DATA/language.json"
LANG=es_ES.UTF-8 dev/rig start 300 >/dev/null
expect "S8: read back at start" "$(dev/rig say 'get language') $(dev/rig say 'get locale')" "english en"
dev/rig stop

[ "$fail" = 0 ] && echo "all good" || { echo "failures above"; exit 1; }
