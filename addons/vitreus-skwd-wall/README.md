# Vitreus Skwd-wall

Headless Vitreus add-on that makes **Skwd-wall** the wallpaper and colour
source for Vitreus. No icon on the add-on pill, no panel, no drawer. Turning
its switch on in Settings > Add-ons wires everything and starts the two
systemd user units that keep the wallpaper and the colours in sync (durable
across reboots); turning it off gives the session back exactly as it was.
This add-on changes no Vitreus code: it uses the public add-on interface
(`addon.toml`, its own scene and logic, `stop_fact`) and the user's own
configuration, and every change it makes is reversible.

## What it does

- **Wallpaper**: `bin/vitreus-skwd-wall-bridge` watches Skwd-wall's events
  and writes `~/.cache/pleamar/vitreus/external-wallpaper.json` (the current
  still/poster and geometry). A query-only `awww` facade in `~/.local/bin`
  answers `awww query` from that file, so Vitreus, the lock screen and the
  glass lens see the current wallpaper without painting a surface of their
  own. `awww img` is a no-op: Skwd-wall's own picker applies wallpapers.
- **Colours**: `bin/vitreus-skwd-palette-watch` listens for
  `skwd.wall.theme_done`, converts Skwd-wall's M3 colours
  (`~/.cache/skwd-wall-v2/colors.json`) into a Vitreus palette
  (`~/.config/pleamar/vitreus-palettes/skwd-wall.toml`), refreshes
  `palettes.json` and tells Vitreus to re-read it. It emits
  `themes_refresh` twice with a wait for the palette list to refresh: the
  first pass races `vitreus-palettes` against `vitreus-themes` and can paint
  the stale palette, which `apply_palette`'s signature dedupe drops
  silently. Pick the **Skwd-wall** palette once in Settings > Theme >
  Tus paletas; from then on the shell follows the wallpaper's colours
  (Iris switches off, and apps follow through Pleamar Themes).
- **Gate**: `bin/skwd-wall-check` requires `skwd-walld`, `skwd-helm` and
  `skwd-wall-v2` to be installed. Without them, the switch sets up
  nothing and the scene starts nothing.
- **What is off while the add-on is on**: while it is on, Vitreus's own
  wallpaper layer (`wptrans`) is not started, so its parallax (the wallpaper
  leaning away from the mouse) and the right press on the wallpaper on
  Umbriel are off too; Skwd-wall's picker takes over the wallpaper.
  Switching the add-on off starts `wptrans` and `awww-daemon` again right
  away, without waiting for the next login.

## Enable

Turn the add-on on in **Settings > Add-ons**. The switch alone is enough,
wherever the add-on lives (bundled with Vitreus or in
`~/.config/pleamar/vitreus-addons/`): `bin/enable` runs and

- writes the two unit files into `~/.config/systemd/user`, with `ExecStart`
  pointing at this add-on's own folder;
- comments out the `wptrans` and `pgrep -x awww-daemon` lines in
  `~/.config/pleamar/autostart` and points `Super+W` at `skwd-wall-v2` in
  `~/.config/umbriel/configs/keybinds.toml` (inside its `[keybinds]` table,
  added there when there is no `Mod+W` line yet), each original line kept
  with a `# vitreus-skwd-wall-off:` tag;
- installs the query-only `awww` facade in `~/.local/bin` (a person's own
  `awww`, if present, is saved once as `awww.bak-vitreus-skwd-wall`);
- records `skwd-walld`'s state once and unmasks it;
- enables and starts the units.

Pick the **Skwd-wall** palette once in Settings > Theme > Tus paletas.

## Disable

Turn the switch off, or run `./install.sh --stop` to also remove a user copy
of the add-on. `bin/disable-cleanup` stops and removes the units, restores
only the lines it tagged off (edits made in those files while it was on
stay), removes the `awww` facade (restoring the saved `awww` if there was
one; it never removes a file without its marker) and marks the state file
disabled, and only then starts `awww-daemon` and `wptrans` again (its
restored autostart lines are run, since they were commented out when the
session started), so the daemon's own `awww img` reaches the real `awww`. It
then touches `~/.cache/awww/.vitreus-external`, as the bridge does, once the
real `awww query` answers, so Vitreus reads the wallpaper it has back; the
generated palette is removed, Iris takes the wallpaper's colours again
(after that trigger) and the palette list is refreshed; finally it puts a
`skwd-walld` mask back if it was masked before and stops `skwd-walld` if it
was not running before the add-on was enabled. Running it twice is safe.

## Install by hand (optional)

```sh
./install.sh
```

This only copies the add-on folder to
`~/.config/pleamar/vitreus-addons/vitreus-skwd-wall`; the switch does the
rest, as with a bundled copy.

## Tests

```sh
bash tests/run-tests.sh
```

Runs enable, disable and `install.sh --stop` in a throwaway HOME with stub
`systemctl`, `pleamar` and Skwd-wall binaries: units pointing at the add-on's
real folder, autostart and keybinds restored (later edits kept), awww facade
and backup, palette and Iris, masks, idempotency, and a foreign `awww` never
deleted.

## Requirements

- Skwd-wall (daemon, `skwd-helm`, `skwd-wall-v2`).
- Vitreus with the user palettes folder (`~/.config/pleamar/vitreus-palettes`).
- `ffmpeg` and `magick` for video posters.
