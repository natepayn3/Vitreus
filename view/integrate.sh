#!/bin/sh
# integrate.sh [--set | --no-set] [--set-pdf] [--remove]: puts View (vitreus-view) among the desktop's programs, and, when asked, makes it what opens pictures, videos and music.
#   always      the icon (~/.local/share/icons/hicolor/scalable/apps/vitreus-view.svg) and the entry (~/.local/share/applications/vitreus-view.desktop, with the path of
#               this copy in its Exec: the programs that start it do not have ~/.local/bin on their PATH). It says which pictures, videos and sounds it opens (MimeType), so «Open with»
#               lists it; what opens them by default is left alone
#   --set       also make it the default for every kind of picture, video and sound it lists (xdg-mime, in ~/.config/mimeapps.list)
#   --set-pdf   also make it what opens PDFs (asked apart: many people have a reader they like, so --set leaves PDFs alone)
#   --no-set    only the icon and the entry (the same as no option)
#   --remove    take all of it away, and put back what opened each kind of picture before
# What opened each kind before is kept in ~/.local/share/pleamar/vitreus/view-previous-handlers, one line a kind, the first time it is changed: «<type> <entry>» when the
# person had chosen one, «<type> -» when it was only the desktop's own order (then --remove takes out the line this wrote, and that order rules again).
set -e
here=$(cd "$(dirname "$0")" && pwd)
dest=$(cd "$here/.." && pwd)
data=${XDG_DATA_HOME:-$HOME/.local/share}
conf=${XDG_CONFIG_HOME:-$HOME/.config}
state=$data/pleamar/vitreus
mimeapps=$conf/mimeapps.list
mode=no
pdf=no
action=install
for a in "$@"; do
    case "$a" in
        --set|--yes|-y) mode=yes ;;
        --no-set) mode=no ;;
        --set-pdf) pdf=yes ;;
        --remove) action=remove ;;
        *) echo "integrate.sh: I do not know $a" >&2; exit 1 ;;
    esac
done
icon=$data/icons/hicolor/scalable/apps/vitreus-view.svg
entry=$data/applications/vitreus-view.desktop
prev=$state/view-previous-handlers
# Run by install.sh on a terminal (VITREUS_UI=1), its lines look like the installer's; otherwise the plain ones.
if [ "${VITREUS_UI:-}" = 1 ]; then
    say() { printf '  \033[38;5;45m•\033[0m %s\n' "$*"; }
else
    say() { printf 'vitreus · %s\n' "$*"; }
fi
have() { command -v "$1" > /dev/null 2>&1; }
types=$(sed -n 's/^MimeType=//p' "$here/vitreus-view.desktop" | tr ';' ' ')
# What the person chose for a kind (its line in the [Default Applications] part of mimeapps.list), not what the desktop's order would give.
# (`|| true`: on a new system there is no mimeapps.list yet, and awk's error for that ended the script before anything was set)
explicit() { awk -v t="$1" '/^\[/ { d = ($0 == "[Default Applications]") } d && index($0, t "=") == 1 { sub(/^[^=]*=/, ""); sub(/;.*/, ""); print; exit }' "$mimeapps" 2> /dev/null || true; }
refresh_caches() {
    have update-desktop-database && update-desktop-database "$data/applications" 2> /dev/null || true
    have gtk-update-icon-cache && [ -f "$data/icons/hicolor/index.theme" ] && gtk-update-icon-cache -q -t -f "$data/icons/hicolor" 2> /dev/null || true
}
# A line of mimeapps.list taken out, in place (a copy over the file: it may be a link into someone's dotfiles, which `sed -i` would turn into a file).
drop_line() {
    [ -f "$mimeapps" ] || return 0
    tmp=$(mktemp)
    grep -v -x -F "$1=vitreus-view.desktop" "$mimeapps" | grep -v -x -F "$1=vitreus-view.desktop;" > "$tmp" || true
    cat "$tmp" > "$mimeapps"
    rm -f "$tmp"
}

if [ "$action" = remove ]; then
    for t in $types; do
        [ "$(explicit "$t")" = vitreus-view.desktop ] || continue
        old=$(awk -v t="$t" '$1 == t { print $2; exit }' "$prev" 2> /dev/null)
        if [ -n "$old" ] && [ "$old" != - ]; then xdg-mime default "$old" "$t"; else drop_line "$t"; fi
    done
    rm -f "$prev" "$entry" "$icon"
    refresh_caches
    say "View is no longer registered with the desktop; pictures, videos and music open as they did before"
    exit 0
fi

before=$(xdg-mime query default image/png 2> /dev/null || true)      # read before the entry is there, which the desktop's order could pick
before_pdf=$(xdg-mime query default application/pdf 2> /dev/null || true)
mkdir -p "$(dirname "$icon")" "$(dirname "$entry")"
cp "$here/vitreus-view.svg" "$icon"
# The path is quoted in the entry only when it has to be (a space in the home gave a command that ran nothing): xdg-open, outside a desktop it knows, takes
# the quotes as part of the program's name, finds no such program and opens nothing (a double click in Files did nothing). Then its `|`, `&` or `\` escaped for sed.
bin=$dest/bin/vitreus-view
case $bin in *[!A-Za-z0-9/._+-]*) bin="\"$bin\"" ;; esac
bin_esc=$(printf '%s' "$bin" | sed 's/[\\&|]/\\&/g')
sed "s|@BIN@|$bin_esc|" "$here/vitreus-view.desktop" > "$entry"
refresh_caches
say "View has its icon and its entry ($entry)"
# With no reader chosen by the person, the desktop picks one from the entries, and now it could pick View: what opened PDFs until now is written down as the choice,
# so that only --set-pdf changes it.
if [ "$pdf" = no ] && [ -n "$before_pdf" ] && [ "$before_pdf" != vitreus-view.desktop ] && [ "$(xdg-mime query default application/pdf 2> /dev/null)" = vitreus-view.desktop ]; then
    xdg-mime default "$before_pdf" application/pdf
fi

[ "$mode" = yes ] || [ "$pdf" = yes ] || { say "left as it was: pictures, videos and music still open in what they opened in (PNG: ${before:-nothing in particular})"; exit 0; }

mkdir -p "$state"
for t in $types; do
    case $t in application/pdf) [ "$pdf" = yes ] || continue ;; *) [ "$mode" = yes ] || continue ;; esac
    had=$(explicit "$t")
    [ "$had" = vitreus-view.desktop ] && continue
    if ! awk -v t="$t" '$1 == t { f = 1 } END { exit !f }' "$prev" 2> /dev/null; then
        printf '%s %s\n' "$t" "${had:--}" >> "$prev"
    fi
    xdg-mime default vitreus-view.desktop "$t"
done
[ "$pdf" = yes ] && say "PDFs open in View; integrate.sh --remove puts back what opened them"
[ "$mode" = yes ] || exit 0
say "pictures, videos and music open in View (PNG opened in ${before:-nothing in particular}); integrate.sh --remove puts that back"
