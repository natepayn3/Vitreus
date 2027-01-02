#!/usr/bin/env bash
# Install the Vitreus Skwd-wall add-on into the user's add-ons folder
# (~/.config/pleamar/vitreus-addons/vitreus-skwd-wall). That is all it does:
# turning the add-on on in Settings > Add-ons wires everything (systemd user
# units pointing at the add-on's folder, autostart, keybinds, awww facade),
# and turning it off undoes it. A copy bundled with Vitreus needs none of
# this — its switch does the same job from where Vitreus keeps it.
#
# --stop runs the add-on's own cleanup (bin/disable-cleanup) and removes the
# user folder. It never touches a file the add-on did not put there.
set -euo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dest="${XDG_CONFIG_HOME:-$HOME/.config}/pleamar/vitreus-addons/vitreus-skwd-wall"

if [ "${1:-}" = "--stop" ]; then
    if [ -x "$dest/bin/disable-cleanup" ]; then
        "$dest/bin/disable-cleanup" || true
    elif [ -x "$src/bin/disable-cleanup" ]; then
        "$src/bin/disable-cleanup" || true
    fi
    # Whatever cleanup ran (ours, or an older version's when the copy was
    # stale), the bridge units must not be left behind pointing nowhere.
    units="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
    rm -f "$units/vitreus-skwd-wall-bridge.service" \
          "$units/vitreus-skwd-palette-watch.service"
    systemctl --user daemon-reload 2>/dev/null || true
    rm -rf "$dest"
    echo "Vitreus Skwd-wall removed from $dest."
    echo "If a copy bundled with Vitreus is still on, turn its switch off in Settings > Add-ons too."
    exit 0
fi

# --- gate: no Skwd-wall, no install -------------------------------------------
if ! "$src/bin/skwd-wall-check"; then
    exit 1
fi

files=(addon.toml vitreus-skwd-wall.plm vitreus-skwd-wall.luau README.md LICENSE)

mkdir -p "$dest"
# A renamed file must not stay behind: the folder is exactly this list.
for existing in "$dest"/*; do
    [ -e "$existing" ] || continue
    keep=0
    for f in "${files[@]}" bin systemd; do
        if [ "$(basename "$existing")" = "$f" ]; then keep=1; break; fi
    done
    [ "$keep" = 0 ] && rm -rf "$existing"
done
for f in "${files[@]}"; do
    [ -f "$src/$f" ] && cp "$src/$f" "$dest/$f"
done
mkdir -p "$dest/bin" "$dest/systemd"
cp "$src"/bin/* "$dest/bin/"
cp "$src"/systemd/*.service "$dest/systemd/"
chmod +x "$dest"/bin/*

echo "Vitreus Skwd-wall installed in $dest."
echo "Enable it in Settings > Add-ons; pick the \"Skwd-wall\" palette once"
echo "in Settings > Theme > Tus paletas."
