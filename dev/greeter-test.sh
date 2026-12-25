#!/bin/sh
# Checks for turning the login screen off (bin/vitreus-greeter use off, sddm/install.sh --remove): SDDM goes back to the theme it had, or to none. Run: dev/greeter-test.sh
# It runs copies of the two scripts with SDDM's folders moved into a throwaway one, and stand-ins for root: nothing of the real SDDM is read or changed.
top=$(dirname "$(dirname "$(realpath "$0")")")
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; bad=0
mkdir "$T/bin"
printf '#!/bin/sh\necho 0\n' > "$T/bin/id"
printf '#!/bin/sh\nexec "$@"\n' > "$T/bin/sudo"
# `install -d -o root ...`: only the folder is made
printf '#!/bin/sh\nfor d; do :; done\nmkdir -p "$d"\n' > "$T/bin/install"
chmod +x "$T/bin/"*
export PATH="$T/bin:$PATH"
R=$T/root
for s in bin/vitreus-greeter sddm/install.sh; do
    sed "s#/usr/share/sddm#$R/share#g; s#/usr/lib/sddm#$R/lib#g; s#/usr/local/share/vitreus-greeter#$R/shared#g; s#/var/lib/vitreus-greeter#$R/var#g; s#/etc/sddm#$R/etc/sddm#g" "$top/$s" > "$T/$(basename "$s")"
    # (a path these do not know would be the real one)
    if grep -v '^ *#' "$T/$(basename "$s")" | grep -E '/(etc|var)/|/usr/(share|lib|local)/[a-z.-]*(sddm|greeter)' | grep -vF "$R"; then echo "FAIL · $s names a folder this test does not move"; exit 1; fi
done
conf=$R/etc/sddm.conf.d/theme.conf
fresh() { # the theme set before ("" for none)
    rm -rf "$R"; mkdir -p "$R/share/themes/vitreus" "$R/share/themes/breeze" "$R/lib/sddm.conf.d" "$R/etc/sddm.conf.d" "$R/shared"
    printf '[Theme]\nCurrent=\n' > "$R/lib/sddm.conf.d/default.conf"
    [ -z "$1" ] || printf '[Theme]\nCurrent=%s\n' "$1" > "$conf"
    out=$(sh "$T/vitreus-greeter" use-root on 2>&1) || { echo "FAIL · turning it on: $out"; bad=1; }
    grep -qx 'Current=vitreus' "$conf" || { echo "FAIL · it was not turned on"; bad=1; }
}
off() { out=$(sh "$T/vitreus-greeter" use-root off 2>&1); code=$?; now=$(sed -n 's/^Current=//p' "$conf"); }
remove() { out=$(sh "$T/install.sh" --remove 2>&1); code=$?; now=$(sed -n 's/^Current=//p' "$conf"); }
ok() { if eval "$2"; then echo "ok   · $1"; else echo "FAIL · $1 (code $code, theme '$now', said '$out')"; bad=1; fi; }
fresh "";     off;    ok "off, no theme before: SDDM's own"          '[ $code = 0 ] && [ -z "$now" ]'
fresh breeze; off;    ok "off, a theme before: it is back"           '[ $code = 0 ] && [ "$now" = breeze ]'
fresh "";     remove; ok "--remove, no theme before: SDDM's own"     '[ $code = 0 ] && [ -z "$now" ] && [ ! -e "$R/share/themes/vitreus" ]'
fresh breeze; remove; ok "--remove, a theme before: it is back"      '[ $code = 0 ] && [ "$now" = breeze ] && [ ! -e "$R/share/themes/vitreus" ]'
# an install from before kept the whole file, and no note of the name
fresh breeze; rm -rf "$R/var"; printf '[Theme]\nCurrent=breeze\n' > "$R/shared/theme.conf.before-vitreus"
off;                  ok "off, only an older install's backup: its theme is back" '[ $code = 0 ] && [ "$now" = breeze ]'
fresh breeze; rm -rf "$R/var"; printf '[Theme]\nCurrent=breeze\n' > "$R/shared/theme.conf.before-vitreus"
remove;               ok "--remove, only an older install's backup: its theme is back" '[ $code = 0 ] && [ "$now" = breeze ]'
[ $bad = 0 ] && echo PASS || echo FAIL; exit $bad
