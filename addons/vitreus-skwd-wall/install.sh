#!/usr/bin/env bash
# Install the Vitreus Skwd-wall add-on. It writes the add-on folder, wires
# Skwd-wall in as the wallpaper owner (autostart, keybinds, awww facade) and
# installs the bridge systemd user units. Every edit is backed up first and
# written atomically (temp file + rename); --stop restores the backups and
# removes the units. The units themselves are enabled by the add-on's
# switch (the scene), not here, so nothing runs until the add-on is on.
#
# The gate comes first: without Skwd-wall installed (skwd-walld, skwd-helm,
# skwd-wall-v2) nothing is set up at all.
set -euo pipefail

src="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dest="${XDG_CONFIG_HOME:-$HOME/.config}/pleamar/vitreus-addons/vitreus-skwd-wall"
units_dir="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
autostart="${XDG_CONFIG_HOME:-$HOME/.config}/pleamar/autostart"
keybinds="${XDG_CONFIG_HOME:-$HOME/.config}/umbriel/configs/keybinds.toml"
awww_bin="$HOME/.local/bin/awww"
state_file="$dest/.install-state"

files=(addon.toml vitreus-skwd-wall.plm vitreus-skwd-wall.luau README.md LICENSE)

backup_once() {
    # Never overwrite an existing backup: it holds the pre-install state.
    if [ -f "$1" ] && [ ! -f "$1.bak-vitreus-skwd-wall" ]; then
        cp "$1" "$1.bak-vitreus-skwd-wall"
    fi
}

# --- --stop: restore everything ------------------------------------------------
if [ "${1:-}" = "--stop" ]; then
    systemctl --user disable --now vitreus-skwd-wall-bridge.service \
        vitreus-skwd-palette-watch.service 2>/dev/null || true
    rm -f "$units_dir/vitreus-skwd-wall-bridge.service" \
          "$units_dir/vitreus-skwd-palette-watch.service"
    systemctl --user daemon-reload 2>/dev/null || true
    # The generated palette goes with the bridge (only if it is ours).
    palette="${XDG_CONFIG_HOME:-$HOME/.config}/pleamar/vitreus-palettes/skwd-wall.toml"
    if [ -f "$palette" ] && grep -q 'from    = "skwd-wall (M3)"' "$palette"; then
        rm -f "$palette"
    fi
    # If the shell still has the Skwd-wall palette selected, hand the
    # colours back to Iris, so it does not point at a deleted palette.
    iris="${XDG_DATA_HOME:-$HOME/.local/share}/pleamar/vitreus/iris.json"
    if [ -f "$iris" ]; then
        python3 - "$iris" <<'EOF'
import json, os, sys
p = sys.argv[1]
try:
    d = json.load(open(p))
except Exception:
    sys.exit(0)
if d.get("palette") == "skwd-wall":
    d.pop("palette", None)
    d["enabled"] = True
    tmp = p + ".vitreus-skwd-wall.tmp"
    open(tmp, "w").write(json.dumps(d, indent=2) + "\n")
    os.replace(tmp, p)
EOF
    fi
    if [ -f "$autostart.bak-vitreus-skwd-wall" ]; then
        mv "$autostart.bak-vitreus-skwd-wall" "$autostart"
    fi
    if [ -f "$keybinds.bak-vitreus-skwd-wall" ]; then
        mv "$keybinds.bak-vitreus-skwd-wall" "$keybinds"
    fi
    if [ -f "$awww_bin.bak-vitreus-skwd-wall" ]; then
        mv "$awww_bin.bak-vitreus-skwd-wall" "$awww_bin"
    else
        rm -f "$awww_bin"
    fi
    if [ -f "$state_file" ]; then
        if grep -q '^skwd-walld=masked$' "$state_file"; then
            systemctl --user mask skwd-walld.service 2>/dev/null || true
        fi
        rm -f "$state_file"
    fi
    rm -rf "$dest"
    echo "Vitreus Skwd-wall removed; backups restored."
    exit 0
fi

# --- gate: no Skwd-wall, no setup ----------------------------------------------
if ! "$src/bin/skwd-wall-check"; then
    exit 1
fi

# --- add-on folder (exactly this list) -----------------------------------------
mkdir -p "$dest"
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

# --- wiring: Skwd-wall owns the wallpaper --------------------------------------
# autostart: wptrans (transitions/parallax, 96 MiB of VRAM) off, native
# awww-daemon off (the facade only answers queries).
if [ -f "$autostart" ] && grep -qE '^[[:space:]]*vitreus-keep .*wptrans/wptrans\.plm' "$autostart"; then
    backup_once "$autostart"
    python3 - "$autostart" <<'EOF'
import os, sys
p = sys.argv[1]
lines = open(p).read().splitlines(keepends=True)
out = []
for line in lines:
    if "vitreus-keep" in line and line.rstrip().endswith("wptrans/wptrans.plm") and not line.lstrip().startswith("#"):
        out.append("# vitreus-skwd-wall: transiciones/paralaje de Vitreus desactivadas (96 MiB de VRAM).\n")
        out.append("# " + line)
    elif line.strip().startswith("pgrep -x awww-daemon"):
        out.append("# vitreus-skwd-wall: sin awww-daemon (skwd-wall pinta el fondo)\n")
    else:
        out.append(line)
tmp = p + ".vitreus-skwd-wall.tmp"
open(tmp, "w").write("".join(out))
os.replace(tmp, p)
EOF
fi

# keybinds: Super+W opens the skwd-wall picker.
if [ -f "$keybinds" ] && ! grep -qE '^[[:space:]]*"Mod\+W".*skwd-wall-v2' "$keybinds"; then
    backup_once "$keybinds"
    python3 - "$keybinds" <<'EOF'
import os, sys
p = sys.argv[1]
lines = open(p).read().splitlines(keepends=True)
out = []
for line in lines:
    if line.lstrip().startswith('"Mod+W"'):
        out.append('"Mod+W" = "spawn /usr/bin/skwd-wall-v2" # Selector de fondos de skwd-wall (vitreus-skwd-wall)\n')
    else:
        out.append(line)
open(p + ".vitreus-skwd-wall.tmp", "w").write("".join(out))
os.replace(p + ".vitreus-skwd-wall.tmp", p)
EOF
fi

# awww facade: query-only, answers from the bridge state file.
if [ -f "$awww_bin" ] && ! cmp -s "$awww_bin" "$src/bin/awww-facade"; then
    backup_once "$awww_bin"
fi
install -m 755 "$src/bin/awww-facade" "$awww_bin"

# --- bridge units (installed, not enabled: the add-on switch enables them) -----
mkdir -p "$units_dir"
cp "$src"/systemd/*.service "$units_dir"/
systemctl --user daemon-reload
# Remember how skwd-walld was, so --stop can put it back. Only the first
# install records it: a reinstall must not overwrite the original state.
# `is-enabled` prints the state and exits 1 for masked/disabled, so take
# the printed word when there is one and only fall back when there is none.
if [ ! -f "$state_file" ]; then
    _state="$(systemctl --user is-enabled skwd-walld.service 2>/dev/null || true)"
    [ -n "$_state" ] || _state=disabled
    printf 'skwd-walld=%s\n' "$_state" > "$state_file"
    unset _state
fi
systemctl --user unmask skwd-walld.service 2>/dev/null || true

echo "Vitreus Skwd-wall installed. Enable it in Settings > Add-ons; pick the"
echo "\"Skwd-wall\" palette once in Settings > Theme > Tus paletas."
