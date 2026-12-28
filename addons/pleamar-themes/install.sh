#!/usr/bin/env bash
# Install the Pleamar Themes add-on for Vitreus. It writes only the add-on
# folder; enable it in Settings > Add-ons. No systemd unit; its small watcher
# (bin/pleamar-themes-watch) is Python standard library, and without python3 the
# add-on simply stays running as before.
set -euo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dest="${XDG_CONFIG_HOME:-$HOME/.config}/pleamar/vitreus-addons/pleamar-themes"

if [ "${1:-}" = "--stop" ]; then
    # Stop the add-on now: the watcher (watch.stop and its process), its keeper and the scene.
    data="${XDG_DATA_HOME:-$HOME/.local/share}/pleamar/pleamarthemes"
    mkdir -p "$data"
    printf '1\n' > "$data/watch.stop"
    pkill -f 'bin/pleamar-themes-watch' 2>/dev/null || true
    pkill -f 'vitreus-keep .*/pleamarthemes[.]plm' 2>/dev/null || true
    pkill -f 'pleamar --scene .*/pleamarthemes[.]plm' 2>/dev/null || true
    printf 'Stopped the Pleamar Themes scene and its watcher.\n'
    printf 'Turn its switch off in Settings > Add-ons too, or it starts again with the shell.\n'
    exit 0
fi

files=(addon.toml pleamarthemes.plm pleamarthemes.luau engine.luau catalog.luau
       apps.luau templates.luau addon-palette.plm addon-pencil.plm addon-theme.plm icon.svg
       LICENSE README.md bin/pleamar-themes-watch bin/pleamar-prompt-nudge bin/pleamar-nimbra-merge prompt/pleamar-prompt.zsh)

mkdir -p "$dest"
# A renamed file must not stay behind: the folder is exactly this list.
for existing in "$dest"/*; do
    [ -e "$existing" ] || continue
    name="$(basename "$existing")"
    keep=0
    for file in "${files[@]}"; do
        case "$file" in
            "$name"|"$name"/*) keep=1; break ;;
        esac
    done
    if [ "$keep" = 0 ]; then rm -rf "$existing"; fi
done
# The helper folder is owned by the list too: nothing stale stays inside it.
rm -rf "$dest/bin"
for file in "${files[@]}"; do
    mkdir -p "$(dirname "$dest/$file")"
    cp "$src/$file" "$dest/$file"
done
chmod +x "$dest/bin/pleamar-themes-watch" 2>/dev/null || true

printf 'Installed in %s\n' "$dest"
printf 'Enable it in Vitreus: Settings > Add-ons > Pleamar Themes.\n'
printf 'Its icon on the add-on pill opens the panel with one switch per app.\n'
