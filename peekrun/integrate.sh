#!/bin/sh
# integrate.sh [--remove]: puts Peek Run (vitreus-peekrun) among the desktop's programs, so the launcher lists it with its icon:
# the icon (~/.local/share/icons/hicolor/scalable/apps/vitreus-peekrun.svg) and the entry (~/.local/share/applications/vitreus-peekrun.desktop, with the
# path of this copy in its Exec: the programs that start it do not have ~/.local/bin on their PATH). --remove takes both away.
set -e
here=$(cd "$(dirname "$0")" && pwd)
dest=$(cd "$here/.." && pwd)
data=${XDG_DATA_HOME:-$HOME/.local/share}
icon=$data/icons/hicolor/scalable/apps/vitreus-peekrun.svg
entry=$data/applications/vitreus-peekrun.desktop
# Run by install.sh on a terminal (VITREUS_UI=1), its lines look like the installer's; otherwise the plain ones.
if [ "${VITREUS_UI:-}" = 1 ]; then
    say() { printf '  \033[38;5;45m•\033[0m %s\n' "$*"; }
else
    say() { printf 'vitreus · %s\n' "$*"; }
fi
have() { command -v "$1" > /dev/null 2>&1; }
refresh_caches() {
    have update-desktop-database && update-desktop-database "$data/applications" 2> /dev/null || true
    have gtk-update-icon-cache && [ -f "$data/icons/hicolor/index.theme" ] && gtk-update-icon-cache -q -t -f "$data/icons/hicolor" 2> /dev/null || true
}
if [ "${1:-}" = --remove ]; then
    rm -f "$entry" "$icon"
    refresh_caches
    say "Peek Run is no longer among the desktop's programs"
    exit 0
fi
[ -z "${1:-}" ] || { echo "integrate.sh: I do not know $1" >&2; exit 1; }
mkdir -p "$(dirname "$icon")" "$(dirname "$entry")"
cp "$here/vitreus-peekrun.svg" "$icon"
# The path is quoted in the entry only when it has to be (as view/integrate.sh does, and why), then its `|`, `&` or `\` escaped for sed.
bin=$dest/bin/vitreus-peekrun
case $bin in *[!A-Za-z0-9/._+-]*) bin="\"$bin\"" ;; esac
bin_esc=$(printf '%s' "$bin" | sed 's/[\\&|]/\\&/g')
sed "s|@BIN@|$bin_esc|" "$here/vitreus-peekrun.desktop" > "$entry"
refresh_caches
say "Peek Run has its icon and its entry ($entry)"
