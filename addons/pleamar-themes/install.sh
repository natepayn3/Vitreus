#!/usr/bin/env bash
# Install the Pleamar Themes add-on for Vitreus. It writes only the add-on
# folder; enable it in Settings > Add-ons. No systemd unit, no Python.
set -euo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dest="${XDG_CONFIG_HOME:-$HOME/.config}/pleamar/vitreus-addons/pleamar-themes"

files=(addon.toml pleamarthemes.plm pleamarthemes.luau engine.luau catalog.luau
       apps.luau templates.luau addon-palette.plm addon-pencil.plm addon-theme.plm icon.svg
       LICENSE README.md)

mkdir -p "$dest"
# A renamed file must not stay behind: the folder is exactly this list.
for existing in "$dest"/*; do
    [ -e "$existing" ] || continue
    name="$(basename "$existing")"
    keep=0
    for file in "${files[@]}"; do
        if [ "$file" = "$name" ]; then keep=1; break; fi
    done
    if [ "$keep" = 0 ]; then rm -rf "$existing"; fi
done
for file in "${files[@]}"; do
    cp "$src/$file" "$dest/$file"
done

printf 'Installed in %s\n' "$dest"
printf 'Enable it in Vitreus: Settings > Add-ons > Pleamar Themes.\n'
printf 'Its icon on the add-on pill opens the panel with one switch per app.\n'
