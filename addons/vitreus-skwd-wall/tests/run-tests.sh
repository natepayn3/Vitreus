#!/usr/bin/env bash
# tests/run-tests.sh — exercises the add-on's wiring without a real session.
#
# Every case runs in a throwaway HOME with stub `systemctl`, `pleamar` and
# Skwd-wall binaries on PATH, so nothing touches the machine's units, shell
# config or wallpaper. It covers what the maintainer asked for: the switch
# alone wires a bundled copy (units pointing at the add-on's real folder,
# autostart, keybinds, awww facade), switching off gives all of it back,
# `--stop`/cleanup never deletes a person's own awww, and edits made after
# enabling survive the disable. Exits 1 if any check fails.
set -u

here="$(cd "$(dirname "$0")" && pwd)"
addon_src="$(dirname "$here")"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

export HOME="$work/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_CACHE_HOME="$HOME/.cache"
export XDG_STATE_HOME="$HOME/.local/state"

stub="$work/stub"
calls="$work/calls.log"
export CALLS="$calls"

CONFIG="$XDG_CONFIG_HOME"
AUTOSTART="$CONFIG/pleamar/autostart"
KEYBINDS="$CONFIG/umbriel/configs/keybinds.toml"
UNITS="$CONFIG/systemd/user"
AWWW="$HOME/.local/bin/awww"
ADDON_DATA="$XDG_DATA_HOME/pleamar/vitreus-skwd-wall"
PALETTE="$CONFIG/pleamar/vitreus-palettes/skwd-wall.toml"
IRIS="$XDG_DATA_HOME/pleamar/vitreus/iris.json"
WALLSTATE="$XDG_CACHE_HOME/pleamar/vitreus/external-wallpaper.json"

fails=0
ok()   { printf 'ok   %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1"; fails=$((fails + 1)); }
check_eq() { # name, actual, expected
    if [ "$2" = "$3" ]; then ok "$1"; else fail "$1"; printf '  expected: %s\n  actual:   %s\n' "$3" "$2"; fi
}
check_contains() { # name, file, text
    if grep -q -- "$3" "$2" 2>/dev/null; then ok "$1"; else fail "$1 (missing \"$3\" in $2)"; fi
}
check_missing() { # name, file, text
    if grep -q -- "$3" "$2" 2>/dev/null; then fail "$1 (found \"$3\" in $2)"; else ok "$1"; fi
}

mkdir -p "$stub" "$HOME/.local/bin" "$CONFIG/pleamar/vitreus-palettes" \
    "$CONFIG/umbriel/configs" "$XDG_DATA_HOME/pleamar/vitreus" \
    "$XDG_CACHE_HOME/pleamar/vitreus" "$CONFIG/pleamar/shells/vitreus/addons"

for b in skwd-walld skwd-helm skwd-wall-v2; do
    printf '#!/bin/sh\nexit 0\n' > "$stub/$b"
    chmod +x "$stub/$b"
done
cat > "$stub/systemctl" <<'EOF'
#!/bin/sh
echo "systemctl $*" >> "$CALLS"
case "$*" in
    *"is-enabled skwd-walld.service"*)
        if [ "${SKWD_STATE:-disabled}" = enabled ]; then echo enabled; exit 0; fi
        echo "${SKWD_STATE:-disabled}"; exit 1;;
    *"is-active skwd-walld.service"*)
        if [ "${SKWD_RUNNING:-inactive}" = active ]; then echo active; exit 0; fi
        echo inactive; exit 3;;
esac
exit 0
EOF
cat > "$stub/pleamar" <<'EOF'
#!/bin/sh
# whether the file Vitreus's watcher looks at is already there when the line is sent
if [ -f "$XDG_CACHE_HOME/awww/.vitreus-external" ]; then t=yes; else t=no; fi
echo "pleamar $* trigger=$t" >> "$CALLS"
exit 0
EOF
cat > "$stub/vitreus-keep" <<'EOF'
#!/bin/sh
echo "vitreus-keep $*" >> "$CALLS"
exit 0
EOF
cat > "$stub/awww-daemon" <<'EOF'
#!/bin/sh
# whether the facade is still in the way when the daemon starts
if grep -q vitreus-skwd-wall-facade "$HOME/.local/bin/awww" 2>/dev/null; then f=yes; else f=no; fi
echo "awww-daemon $* facade=$f" >> "$CALLS"
exit 0
EOF
cat > "$stub/awww" <<'EOF'
#!/bin/sh
echo "awww $*" >> "$CALLS"
exit 0
EOF
cat > "$stub/pgrep" <<'EOF'
#!/bin/sh
case "$*" in *awww-daemon*) exit 1;; esac
exec /usr/bin/pgrep "$@"
EOF
chmod +x "$stub/systemctl" "$stub/pleamar" "$stub/vitreus-keep" "$stub/awww-daemon" "$stub/awww" "$stub/pgrep"
export PATH="$stub:$PATH"

# The bundled copy: this is where a user normally gets it from, not
# ~/.config/pleamar/vitreus-addons/<id>.
BUNDLED="$CONFIG/pleamar/shells/vitreus/addons/vitreus-skwd-wall"
mkdir -p "$BUNDLED"
cp -a "$addon_src/addon.toml" "$addon_src/LICENSE" "$addon_src/README.md" \
      "$addon_src/vitreus-skwd-wall.plm" "$addon_src/vitreus-skwd-wall.luau" \
      "$addon_src/bin" "$addon_src/systemd" "$BUNDLED/"

# --- fixture: a person's files before the add-on is switched on ----------------
cat > "$AUTOSTART" <<'EOF'
# my autostart
vitreus-keep /home/someone/.config/pleamar/shells/vitreus/wptrans/wptrans.plm
vitreus-keep /home/someone/.config/pleamar/shells/vitreus/vitreus.plm
sleep 2; pgrep -x awww-daemon > /dev/null || awww-daemon
EOF
cat > "$KEYBINDS" <<'EOF'
[keybinds]
"Mod+W" = "spawn /usr/bin/nemo" # my file manager
"Mod+T" = "spawn kitty"
EOF
printf '#!/bin/sh\necho "my own awww"\n' > "$AWWW"
chmod +x "$AWWW"
printf 'from    = "skwd-wall (M3)"\nink = "#000000"\n' > "$PALETTE"
printf '{"palette": "skwd-wall", "enabled": false}\n' > "$IRIS"
printf '{"enabled": true, "image": "/x.png"}\n' > "$WALLSTATE"

cp "$AUTOSTART" "$work/autostart.orig"
cp "$KEYBINDS" "$work/keybinds.orig"
cp "$AWWW" "$work/awww.orig"

# --- switch on: enable (what the scene runs) -----------------------------------
SKWD_STATE=disabled "$BUNDLED/bin/enable"
check_eq "enable exits 0" "$?" 0

check_contains "bridge unit points at the add-on's real folder" \
    "$UNITS/vitreus-skwd-wall-bridge.service" "ExecStart=\"$BUNDLED/bin/vitreus-skwd-wall-bridge\" watch"
check_contains "palette unit points at the add-on's real folder" \
    "$UNITS/vitreus-skwd-palette-watch.service" "ExecStart=\"$BUNDLED/bin/vitreus-skwd-palette-watch\""
check_contains "autostart: wptrans line tagged off" "$AUTOSTART" "# vitreus-skwd-wall-off: vitreus-keep .*wptrans/wptrans.plm"
check_contains "autostart: awww-daemon line tagged off" "$AUTOSTART" "# vitreus-skwd-wall-off: sleep 2; pgrep -x awww-daemon"
check_missing "autostart: no active wptrans line left" "$AUTOSTART" "^vitreus-keep .*wptrans/wptrans.plm"
check_contains "keybinds: original Mod+W tagged off" "$KEYBINDS" '# vitreus-skwd-wall-off: "Mod+W" = "spawn /usr/bin/nemo"'
check_contains "keybinds: skwd-wall picker active" "$KEYBINDS" '"Mod+W" = "spawn /usr/bin/skwd-wall-v2" # vitreus-skwd-wall'
check_contains "awww: facade installed" "$AWWW" "vitreus-skwd-wall-facade"
check_eq "awww: person's own saved as backup" "$(cat "$AWWW.bak-vitreus-skwd-wall")" "#!/bin/sh
echo \"my own awww\""
check_eq "state records skwd-walld was disabled and not running" "$(cat "$ADDON_DATA/state")" "skwd-walld=disabled
skwd-walld-running=inactive"
check_contains "enable: unmask skwd-walld" "$calls" "systemctl --user unmask skwd-walld.service"

cp "$AUTOSTART" "$work/autostart.on"
cp "$KEYBINDS" "$work/keybinds.on"

# idempotent: a second enable changes nothing
"$BUNDLED/bin/enable"
check_eq "second enable leaves autostart identical" "$(cat "$AUTOSTART")" "$(cat "$work/autostart.on")"
check_eq "second enable leaves keybinds identical" "$(cat "$KEYBINDS")" "$(cat "$work/keybinds.on")"

# edits made while the add-on is on must survive switching off
printf 'vitreus-keep /home/someone/.config/pleamar/shells/vitreus/desktopnotes/desktopnotes.plm\n' >> "$AUTOSTART"
printf '"Mod+N" = "spawn kitty"\n' >> "$KEYBINDS"

# --- switch off: disable-cleanup ------------------------------------------------
"$BUNDLED/bin/disable-cleanup"
check_eq "cleanup exits 0" "$?" 0

check_missing "units: bridge unit removed" "$UNITS/vitreus-skwd-wall-bridge.service" "ExecStart"
check_missing "units: palette unit removed" "$UNITS/vitreus-skwd-palette-watch.service" "ExecStart"
check_missing "autostart: wptrans line restored active" "$AUTOSTART" "# vitreus-skwd-wall-off: vitreus-keep .*wptrans/wptrans.plm"
check_contains "autostart: wptrans line back" "$AUTOSTART" "^vitreus-keep /home/someone/.config/pleamar/shells/vitreus/wptrans/wptrans.plm$"
check_contains "autostart: awww-daemon line back" "$AUTOSTART" "^sleep 2; pgrep -x awww-daemon > /dev/null || awww-daemon$"
check_contains "autostart: later edit kept" "$AUTOSTART" "^vitreus-keep /home/someone/.config/pleamar/shells/vitreus/desktopnotes/desktopnotes.plm$"
check_contains "keybinds: original Mod+W back" "$KEYBINDS" '^"Mod+W" = "spawn /usr/bin/nemo" # my file manager$'
check_missing "keybinds: skwd-wall picker line gone" "$KEYBINDS" "skwd-wall-v2"
check_contains "keybinds: later edit kept" "$KEYBINDS" '^"Mod+N" = "spawn kitty"$'
check_eq "awww: person's own restored" "$(cat "$AWWW")" "$(cat "$work/awww.orig")"
check_missing "wallpaper state: marked disabled" "$WALLSTATE" '"enabled": true'
check_contains "wallpaper state: enabled false" "$WALLSTATE" '"enabled": false'
check_missing "palette: generated palette removed" "$PALETTE" "skwd-wall (M3)"
check_contains "iris: told to toggle back" "$calls" "pleamar --say vitreus emit iris_toggle"
check_missing "state file removed" "$ADDON_DATA/state" "skwd-walld="
check_contains "cleanup stops skwd-walld (was not running before enabling)" "$calls" "systemctl --user stop skwd-walld.service"
# the restored autostart lines run right away (the awww line sleeps 2 s first)
i=0
while [ "$i" -lt 100 ] && ! grep -q "awww-daemon" "$calls"; do sleep 0.1; i=$((i + 1)); done
check_contains "cleanup starts wptrans" "$calls" "vitreus-keep /home/someone/.config/pleamar/shells/vitreus/wptrans/wptrans.plm"
check_contains "cleanup starts awww-daemon" "$calls" "^awww-daemon"
check_contains "cleanup starts awww-daemon only after the facade is gone" "$calls" "facade=no"
if [ -f "$XDG_CACHE_HOME/awww/.vitreus-external" ]; then
    ok "cleanup tells Vitreus the wallpaper changed back"
else
    fail "cleanup did not write $XDG_CACHE_HOME/awww/.vitreus-external"
fi
check_contains "iris is toggled after Vitreus is told" "$calls" "emit iris_toggle trigger=yes"

# disabling again is safe and touches nothing
cp "$AWWW" "$work/awww.after"
"$BUNDLED/bin/disable-cleanup"
check_eq "second cleanup leaves awww alone" "$(cat "$AWWW")" "$(cat "$work/awww.after")"
check_eq "second cleanup leaves autostart alone" "$(cat "$AUTOSTART")" "$(cat "$work/autostart.orig")"$'\n'"vitreus-keep /home/someone/.config/pleamar/shells/vitreus/desktopnotes/desktopnotes.plm"

# --- enable refuses when its unit templates are missing ------------------------
BROKEN="$work/broken-addon"
mkdir -p "$BROKEN"
cp -a "$BUNDLED/bin" "$BUNDLED/addon.toml" "$BROKEN/"
if "$BROKEN/bin/enable" > /dev/null 2>&1; then
    fail "enable must fail without its unit templates"
else
    ok "enable fails without its unit templates"
fi

# --- the package carries no odd/ task log --------------------------------------
if git -C "$addon_src" rev-parse --git-dir > /dev/null 2>&1; then
    if git -C "$addon_src" ls-files odd | grep -q .; then
        fail "odd/ is tracked in the add-on repository"
    else
        ok "odd/ is not tracked in the add-on repository"
    fi
fi

# --- a person's own awww with no backup is never deleted -----------------------
printf '#!/bin/sh\necho "not ours"\n' > "$AWWW"
chmod +x "$AWWW"
"$BUNDLED/bin/disable-cleanup"
check_eq "cleanup keeps a foreign awww" "$(cat "$AWWW")" '#!/bin/sh
echo "not ours"'

# --- skwd-walld was masked before: cleanup puts the mask back ------------------
rm -f "$ADDON_DATA/state"
mkdir -p "$ADDON_DATA"
printf 'skwd-walld=masked\n' > "$ADDON_DATA/state"
"$BUNDLED/bin/disable-cleanup"
check_contains "cleanup restores the mask" "$calls" "systemctl --user mask skwd-walld.service"

# --- install.sh: copies the folder, --stop delegates to cleanup ----------------
bash "$addon_src/install.sh" > /dev/null
USER_COPY="$CONFIG/pleamar/vitreus-addons/vitreus-skwd-wall"
if [ -f "$USER_COPY/addon.toml" ] && [ -x "$USER_COPY/bin/enable" ]; then
    ok "install.sh copies the add-on to the user folder"
else
    fail "install.sh did not copy the add-on"
fi
if [ ! -f "$UNITS/vitreus-skwd-wall-bridge.service" ] && grep -q '^vitreus-keep .*wptrans' "$AUTOSTART"; then
    ok "install.sh itself wires nothing"
else
    fail "install.sh wired the session instead of leaving it to the switch"
fi
cp "$AWWW" "$work/awww.before-stop"
bash "$addon_src/install.sh" --stop > /dev/null
if [ ! -d "$USER_COPY" ]; then ok "install.sh --stop removes the user folder"; else fail "install.sh --stop left the user folder"; fi
check_eq "install.sh --stop keeps a foreign awww" "$(cat "$AWWW")" "$(cat "$work/awww.before-stop")"

# --- keybinds with no Mod+W: ours goes inside [keybinds], not another table ---
# and skwd-walld that WAS running before enabling is left running after cleanup
KBHOME="$work/kb/home"
KBCFG="$KBHOME/.config"
mkdir -p "$KBCFG/umbriel/configs" "$KBCFG/pleamar" "$KBHOME/.local/bin"
cat > "$KBCFG/umbriel/configs/keybinds.toml" <<'EOF'
[keybinds]
"Mod+T" = "spawn kitty"

[other]
"Mod+O" = "spawn something-else"
EOF
KBCALLS="$work/calls.kb"
: > "$KBCALLS"
HOME="$KBHOME" XDG_CONFIG_HOME="$KBCFG" XDG_DATA_HOME="$KBHOME/.local/share" \
    CALLS="$KBCALLS" SKWD_RUNNING=active "$BUNDLED/bin/enable"
check_contains "state records skwd-walld was running" \
    "$KBHOME/.local/share/pleamar/vitreus-skwd-wall/state" "skwd-walld-running=active"
python3 - "$KBCFG/umbriel/configs/keybinds.toml" <<'EOF'
import sys
text = open(sys.argv[1]).read()
kb, other = text.split("[other]", 1)
sys.exit(0 if '"Mod+W" = "spawn /usr/bin/skwd-wall-v2"' in kb else 1)
EOF
if [ $? -eq 0 ]; then ok "no Mod+W: picker added inside [keybinds]"; else fail "no Mod+W: picker left [keybinds] table"; fi
HOME="$KBHOME" XDG_CONFIG_HOME="$KBCFG" XDG_DATA_HOME="$KBHOME/.local/share" \
    CALLS="$KBCALLS" "$BUNDLED/bin/disable-cleanup"
check_missing "cleanup leaves a running skwd-walld alone" "$KBCALLS" "systemctl --user stop skwd-walld.service"
check_missing "keybinds: added picker removed on disable" "$KBCFG/umbriel/configs/keybinds.toml" "skwd-wall-v2"
check_contains "keybinds: restored file keeps [other] table" "$KBCFG/umbriel/configs/keybinds.toml" '^"Mod+O" = "spawn something-else"$'

# --- legacy state file (0.2.1, no running line) --------------------------------
printf 'skwd-walld=disabled\n' > "$KBHOME/.local/share/pleamar/vitreus-skwd-wall/state"
: > "$KBCALLS"
HOME="$KBHOME" XDG_CONFIG_HOME="$KBCFG" XDG_DATA_HOME="$KBHOME/.local/share" \
    CALLS="$KBCALLS" "$BUNDLED/bin/disable-cleanup"
check_contains "legacy disabled state stops skwd-walld" "$KBCALLS" "systemctl --user stop skwd-walld.service"
printf 'skwd-walld=enabled\n' > "$KBHOME/.local/share/pleamar/vitreus-skwd-wall/state"
: > "$KBCALLS"
HOME="$KBHOME" XDG_CONFIG_HOME="$KBCFG" XDG_DATA_HOME="$KBHOME/.local/share" \
    CALLS="$KBCALLS" "$BUNDLED/bin/disable-cleanup"
check_missing "legacy enabled state leaves skwd-walld running" "$KBCALLS" "systemctl --user stop skwd-walld.service"

# --- awww that never answers: the pass does not hang, and writes no trigger ---
HANG="$work/hang"
mkdir -p "$HANG/.cache" "$HANG/.local/bin"
printf '#!/bin/sh\nsleep 5\n' > "$HANG/.local/bin/awww"
chmod +x "$HANG/.local/bin/awww"
start=$(date +%s)
HOME="$HANG" XDG_CONFIG_HOME="$HANG/.config" XDG_DATA_HOME="$HANG/.local/share" \
    XDG_CACHE_HOME="$HANG/.cache" "$BUNDLED/bin/disable-cleanup"
elapsed=$(( $(date +%s) - start ))
if [ "$elapsed" -lt 4 ] && [ ! -e "$HANG/.cache/awww/.vitreus-external" ]; then
    ok "a hanging awww query neither holds the pass nor writes the trigger"
else
    fail "a hanging awww query: ${elapsed}s elapsed or the trigger was written"
fi

if [ "$fails" -gt 0 ]; then
    printf '\n%d check(s) failed\n' "$fails"
    exit 1
fi
printf '\nall checks passed\n'
