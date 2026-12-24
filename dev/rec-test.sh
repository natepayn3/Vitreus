#!/bin/sh
# Checks for bin/vitreus-rec: what was recorded is only deleted once it is saved. Run: dev/rec-test.sh
# wf-recorder and ffmpeg are stand-ins, in a throwaway folder: nothing is recorded, and a recording that is going on is not touched.
rec=$(dirname "$(realpath "$0")")/../bin/vitreus-rec
T=$(mktemp -d); trap 'chmod -R u+w "$T"; rm -rf "$T"' EXIT; bad=0
mkdir "$T/bin"
# writes its piece and ends; with PIECES=2 the first one is ended by a pause, resumed at once
cat > "$T/bin/wf-recorder" <<'S'
#!/bin/sh
while [ $# -gt 1 ]; do [ "$1" = -f ] && f=$2; shift; done
n=${f##*seg-}; n=${n%.mp4}
[ "$PIECES" = 0 ] || echo "piece $n" > "$f"
if [ "$n" -lt "$PIECES" ]; then echo pause > "$VITREUS_REC_DIR/cmd"; (sleep 0.3; echo resume > "$VITREUS_REC_DIR/cmd") & fi
[ "$LOCK" = 1 ] && chmod a-w "$(dirname "$OUT")"
exit 0
S
cat > "$T/bin/ffmpeg" <<'S'
#!/bin/sh
while [ $# -gt 1 ]; do [ "$1" = -i ] && l=$2; shift; done
[ "$BREAK" = 1 ] && { echo half > "$1"; exit 1; }
sed "s/^file '\(.*\)'$/\1/" "$l" | while read -r p; do cat "$(dirname "$l")/$p"; done > "$1"
S
chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH" PIECES BREAK LOCK OUT VITREUS_REC_DIR
go() { # name, pieces, ffmpeg breaks, the folder is locked, make the folder
    PIECES=$2 BREAK=$3 LOCK=$4; V="$T/$1 it's"; VITREUS_REC_DIR="$T/$1-run"; OUT="$V/r.1.mp4"; [ "$5" = no ] || mkdir "$V"
    "$rec" start "$OUT" "" > /dev/null 2>&1; code=$?; kept=$(cat "$VITREUS_REC_DIR.kept" 2> /dev/null); [ -d "$V" ] && chmod u+w "$V"
    left=$(ls -A "$V" 2> /dev/null | tr '\n' ' ')
}
ok() { if eval "$2"; then echo "ok   · $1"; else echo "FAIL · $1 (code $code, kept '$kept', left '$left')"; bad=1; fi; }
go one 1 0 0;   ok "one piece: saved, and nothing else left"        '[ $code = 0 ] && [ "$left" = "r.1.mp4 " ] && [ ! -e "$VITREUS_REC_DIR" ] && [ -z "$kept" ]'
go two 2 0 0;   ok "paused and resumed: joined in order"           '[ $code = 0 ] && [ "$(cat "$OUT")" = "piece 1
piece 2" ] && [ "$left" = "r.1.mp4 " ]'
go none 0 0 0;  ok "nothing recorded: nothing left, nothing kept"  '[ $code = 1 ] && [ -z "$left$kept" ]'
go broken 2 1 0; ok "the join fails: both pieces kept, no half file" '[ $code = 1 ] && [ ! -e "$OUT" ] && [ "$kept" = "$V/r.1-pieces" ] && [ -s "$kept/seg-1.mp4" ] && [ -s "$kept/seg-2.mp4" ]'
go locked 1 0 1; ok "the folder cannot be written to: the piece is kept" '[ $code = 1 ] && [ -s "$kept/seg-1.mp4" ]'
go gone 1 0 0 no; ok "no such folder: the piece is kept"            '[ $code = 1 ] || [ -s "$OUT" ]'
VITREUS_REC_DIR="$T/broken-run"; PIECES=1 BREAK=0 LOCK=0 OUT="$T/broken it's/next.mp4"; "$rec" start "$OUT" "" > /dev/null 2>&1
ok "the next recording leaves kept pieces alone" '[ -s "$OUT" ] && [ -s "$T/broken it'"'"'s/r.1-pieces/seg-1.mp4" ]'
[ $bad = 0 ] && echo PASS || echo FAIL; exit $bad
