# Vitreus Skwd-wall

Headless Vitreus add-on that makes **Skwd-wall** the wallpaper and colour
source for Vitreus. No icon on the add-on pill, no panel, no drawer: while
its switch is on in Settings > Add-ons, the logic enables the two systemd
user units that keep the wallpaper and the colours in sync (durable across
reboots), and disables them when the switch goes off — removing the
generated palette and handing the colours back to Iris.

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
  `skwd-wall-v2` to be installed. Without them, `install.sh` sets up
  nothing and the scene starts nothing.

## Install

```sh
./install.sh
```

It copies the add-on folder to
`~/.config/pleamar/vitreus-addons/vitreus-skwd-wall`, then wires Skwd-wall
in as the wallpaper owner (commenting the `wptrans` and `awww-daemon` lines
in `~/.config/pleamar/autostart`, pointing `Super+W` at `skwd-wall-v2`,
installing the `awww` facade) and installs the bridge units. Every edit is
backed up first (`*.bak-vitreus-skwd-wall`). Then enable the add-on in
Settings > Add-ons (its switch enables the units) and pick the
**Skwd-wall** palette once.

## Uninstall

```sh
./install.sh --stop
```

Stops and removes the units, restores the backups (autostart, keybinds,
`awww`) and removes the add-on folder.

## Requirements

- Skwd-wall (daemon, `skwd-helm`, `skwd-wall-v2`).
- Vitreus with the user palettes folder (`~/.config/pleamar/vitreus-palettes`).
- `ffmpeg` and `magick` for video posters.
