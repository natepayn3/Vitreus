# Pleamar Themes

A Vitreus add-on that turns the shell's palette into theme files for the rest of
the desktop: kitty, KDE, Qt 5/6, btop, Neovim, strata, opencode, oh-my-posh,
fastfetch, umbriel, Ghostty, Discord (Vencord, Vesktop and the like), Zed,
Obsidian, Limusic, Pywalfox (Firefox), GIMP, Steam and Zen's CSS.

*Built with an AI assistant, on how [Noctalia](https://github.com/noctalia-dev/noctalia-shell)
turns a palette into app themes; supervised by XimoCP.*

![The add-on's panel: one switch per app](docs/panel.png)

## In use

| Milkbox, light | Milkbox with the apps forced dark | A dark theme |
| --- | --- | --- |
| ![Milkbox in light](docs/theme-light.jpg) | ![Milkbox with Dark picked](docs/theme-milkbox-dark.jpg) | ![A dark theme](docs/theme-dark.jpg) |

The middle one is the panel's **Dark** on a light shell: the bar and the panel
keep Milkbox, the apps around them go dark. The third is a dark shell theme with
everything following it.

Every target reads its file when the app starts, so a theme change reaches an
open window only where the app watches the file itself (Pywalfox's host does).
The table below says, per app, whether it follows live.

## How it works

It is a **Luau add-on scene**. Vitreus pushes the palette to it as `pal_*`
facts; the add-on renders the templates in Luau and writes the app files with
`run("cp"/"mv"/"mkdir")`. A drawer panel with one switch per app decides which
files it writes. There is no systemd unit.

**Frame fill (opt-in):** the panel's last switch, **Frame fill**, writes
Umbriel's `accent_secondary` (the palette slot the window shaders read as the
frame fill) as the window background instead of the palette's secondary. Off by
default; the outline keeps the accent colour either way.

**On demand:** the add-on does not stay running all day. After 20 s with the
panel closed and nothing changed, the scene leaves (stopping its keeper first);
a small graphics-less watcher (`bin/pleamar-themes-watch`, Python standard
library only) starts it again when it is needed: the shell opens the panel
(`slot_open`), the palette changes (a `pal_*` fact or `palette.json`), or Auto
crosses 07:00 / 19:00. While the scene is down the watcher answers on the
scene's `pleamar --say` socket (`$XDG_RUNTIME_DIR/pleamar`, or `PLEAMAR_SOCKETS`),
so a panel open starts the scene and replays the shell's lines to it. The scene
only leaves once the watcher's `--daemon` confirmed a watcher holds the lock
(it checks again right before leaving, and starts one if it had gone); without
`python3` the scene simply stays running as before. Turning the switch off
writes `watch.stop` (the add-on's `stop_fact`) and the watcher leaves too.

## Install

```sh
./install.sh
```

Then enable **Pleamar Themes** in **Vitreus > Settings > Add-ons**. Its icon on
the add-on pill opens the panel. It starts with the shell and follows every
theme change, and leaves again when it has nothing to do (see **On demand**
above; `python3` is only needed for that part). To remove it, turn the switch
off (the watcher leaves with it) and delete
`~/.config/pleamar/vitreus-addons/pleamar-themes/`. `./install.sh --stop` stops
the scene and its watcher at once (the switch stays on, so it starts again with
the shell unless you turn it off).

For a bundled PR into Vitreus, the folder is the add-on: copy it under
`addons/pleamar-themes/`, add a pinned entry to `addons/bundled.toml`, and run
`vitreus-sync-addons lint pleamar-themes`.

## The panel

One switch per app, saved in the add-on's data folder
(`~/.local/share/pleamar/pleamarthemes/settings.json`), so the choices survive a
restart.

Switching an app off means two different things, and it is worth knowing which:

- **GIMP, Steam and Pywalfox** had a file of yours that the add-on took over, so
  switching one off gives it back (the copy at `<file>.pleamar-orig` goes back
  where it was). A file you edited after the add-on took it over is left alone,
  and the note under the panel says so.
- **Ghostty** gets a file of its own that goes away when it is switched off, so
  its windows go back to the colours they had.
- **Obsidian** gets a snippet in each vault, and they go away when it is
  switched off.
- **The others** read a file the add-on owns by name and points at, so
  there is nothing to give back: switching one off stops writing it, keeps its
  last colours, and switching it on again resumes.

The icon in the pill opens and shuts the panel, and so does a key bound to
`pleamar --say vitreus "emit ax_toggle"`. A press outside it does not shut it in
this layout: that is the shell's, and its pill drawers stay until their X (or
their icon) shuts them.

**`Super+F`** with the panel in front offers every control a letter
(`as`, `ad`, `af`…): type it and the control is pressed; `Escape` ends the walk,
`Backspace` takes a letter back. It is the shell's walk, forwarded to the panel
that is open; the letters come from the add-on and the keyboard is lent to it
only while the walk lasts.

The four words at the top choose which variant the apps get:

- **Theme** — follow the palette: a light shell theme (Paper, Milkbox) gives
  light apps, a dark one (Glass, Cyber) gives dark apps.
- **Auto** — light from 07:00 to 19:59 and dark the rest of the day, checked
  every ten minutes while the add-on runs.
- **Light** and **Dark** — force one, whatever the shell is doing. Handy for a
  white bar over dark windows, or the other way round.

A forced **Dark** is the palette turned over, not a grey: its darkest role
becomes the background (same hue) and its lightest the text, with the accents
untouched.

**GIMP, Steam, Pywalfox, GTK, Ghostty and Obsidian start off.** The first three take over a
file the person may have set up themselves; GTK is off because Vitreus already
paints GTK unless you switched its built-in skin off; Ghostty is off because
Vitreus's own Ghostty settings read the file as soon as it exists, and a terminal
should not change colour before you ask it to; Obsidian is off because its file
goes inside your vaults, which you may be syncing or keeping in git.

### The pill in the corner, and the room it takes

The add-on's icon lives in Vitreus's add-on pill, in the corner opposite the
bar. While that pill is out, the shell keeps the windows clear of it: on
Hyprland it reserves a strip along that edge (about 67 px with the pill's
size), so enabling this add-on can leave a gap under the windows. Turn on
**Settings > Bar > "Corner docks overlap windows"** to have the pill sit over
the windows instead.

## What each app needs

Most of these are theme files an app has to be pointed at once. Only a few
reload by themselves.

| App | File it writes | Set it up once | Live |
| --- | --- | --- | --- |
| kitty | `~/.config/kitty/themes/pleamar.conf` | `include themes/pleamar.conf` in `kitty.conf`; for live colours also `allow_remote_control socket-only` | Yes, through `kitty @ set-colors`: a running window changes at once (it goes quiet if kitty has no remote control, and a new window still reads the file) |
| Ghostty | `~/.config/ghostty/themes/pleamar` | nothing with Vitreus's terminal look; otherwise `config-file = ?themes/pleamar` in `~/.config/ghostty/config` | Yes: it is asked over D-Bus (`busctl`) to read its files again, and is never started by it |
| Discord | `<mod>/themes/pleamar.theme.css`, for each of Vencord, Equicord, Vesktop, Equibop and BetterDiscord that is installed (Vencord and Vesktop from Flatpak too) | Discord itself takes no themes, only these mods do: turn **Pleamar** on in the mod's Themes page | Yes, in the ones that watch their themes folder (Vencord and its relatives do) |
| Zed | `~/.config/zed/themes/pleamar.json` | pick **Pleamar** in the theme selector (`theme selector: toggle`), or `"theme": "Pleamar"` in `settings.json` | Yes: Zed watches its themes folder |
| Obsidian | `<vault>/.obsidian/snippets/pleamar.css`, in every vault Obsidian knows (its Flatpak too) | turn **pleamar** on in Settings > Appearance > CSS snippets, once per vault; set its base colour scheme to the same light or dark | Should be: Obsidian watches its snippets; if not, press the reload button beside them |
| Limusic | `~/.config/limusic/matugen.css` | turn on **Wallpaper palette** in Settings > Appearance, and set its light or dark mode to match. A `matugen.css` of your own (from Matugen, wallust or pywal) is left alone: delete it to use this one | Yes: Limusic watches the file |
| Neovim | `~/.config/nvim/lua/pleamar.lua` | install [base16-colorscheme](https://github.com/RRethy/base16-nvim) and call `require("pleamar").setup()` | No: `:lua require("pleamar").setup()`, or send Neovim `SIGUSR1` |
| btop | `~/.config/btop/themes/pleamar.theme` | `color_theme = "pleamar"` in `btop.conf` | No: btop reads its theme when it starts, `SIGUSR1` only reloads its config |
| fastfetch | `~/.config/fastfetch/themes/pleamar.jsonc` | nothing: fastfetch draws with the terminal's colours; load the file with `--load-config` only if you want the logo colours | Yes, through the terminal |
| oh-my-posh | `~/.config/oh-my-posh/pleamar.omp.json` (theme) and `pleamar-palette.json` (palette for your own theme) | use `oh-my-posh init zsh --config ~/.config/oh-my-posh/pleamar.omp.json`, run `oh-my-posh enable reload`, and source `prompt/pleamar-prompt.zsh` from the add-on folder to repaint idle shells on a palette change | Yes, once the shell sources `prompt/pleamar-prompt.zsh` (FIFO watch, no polling) |
| opencode | `~/.config/opencode/themes/pleamar.json` | pick **Pleamar** in `/theme`, or `"theme": "pleamar"` in `opencode.json` | No: restart |
| strata | `~/.config/strata/themes/pleamar.toml` | `theme = "pleamar"` in `settings.toml` | No: restart |
| umbriel | `~/.config/umbriel/pleamar.toml` | add it to `[include]` in `~/.config/umbriel/config.toml` | No: `umbriel config validate` then reload |
| KDE / Qt 5/6 | `~/.local/share/color-schemes/pleamar.colors`, `~/.config/qt5ct/colors/pleamar.conf` and `qt6ct/...` | pick **Pleamar** in System Settings > Colours and **pleamar** in qt5ct/qt6ct > Appearance | No |
| Zen | `<profile>/chrome/userChrome.css` and `userContent.css` | `toolkit.legacyUserProfileCustomizations.stylesheets = true` in `about:config`, then restart | No: restart Zen |
| GIMP | `~/.config/GIMP/<version>/gimp.css` | nothing: GIMP loads it as the user CSS | No: restart GIMP |
| Steam | `…/steamui/skins/Material-Theme/css/main/colors/matugen.css` | install the Material skin | No: restart Steam |
| GTK 3/4 | `~/.config/gtk-3.0/pleamar.css`, `gtk-4.0/pleamar.css` | `@import url("pleamar.css");` in your own `gtk.css` — only if you switch Vitreus's built-in skin off | No: reopen the app |
| Pywalfox | `~/.cache/wal/colors.json` | install the [Pywalfox](https://github.com/Frewacom/pywalfox) extension and its native host; pick Light or Dark in its settings | Yes: the host watches the file |
| Telegram | `~/.config/pleamar-themes/telegram.tdesktop-theme` | load the file once (Settings > Chat background > Choose from file); afterwards Telegram watches it | Yes: Telegram watches the applied theme file |
| Spotify (Spicetify) | `~/.config/spicetify/Themes/pleamar/color.ini` | install [Spicetify](https://spicetify.app/) and set the theme to `pleamar` (`spicetify config current_theme pleamar`); the add-on runs `spicetify apply` after a write, which restarts Spotify | No: `spicetify apply` restarts Spotify |
| Nimbra | `~/.local/share/nimbra/settings.json` (merged, never replaced) | close Nimbra; the add-on merges only `theme_colors`/`custom_colors` and keeps the original as `settings.json.pleamar-orig` | No: Nimbra reads settings once at startup |

Pywalfox reads a pywal file, and those are always dark: `color0` is the
background and `color7`/`color15` the text. The add-on keeps that shape in light
themes too (the darkest and lightest colours of the palette), because Pywalfox
derives its own light mode from it — writing the light palette straight in gave
it white text on a white tab. The add-on also tells Pywalfox which of its modes to use (`pywalfox light` or
`pywalfox dark`, from the `pywalfox` command), so Firefox follows the mode picked
in the panel instead of the hour; without that command it keeps its own setting.

GIMP's version is read from `~/.config/GIMP/`, never assumed.

**Most of these apps read their theme file only when they start.** Changing the
Vitreus theme rewrites the files at once, but a window that is already open
keeps the colours it read: open a new one (kitty), reopen the app (Files, GIMP,
Steam, Zen, umbriel), reload it where it has a command (Neovim:
`:lua require("pleamar").setup()`, btop: quit and start it again), or pick the
theme again (opencode, qt5ct/qt6ct, KDE). Pywalfox follows on its own, because
its native host watches `~/.cache/wal/colors.json`, and kitty does too when it
has remote control on: the add-on tells it to read the file it just wrote. The
**Live** column above says which is which.

## Files it takes over

Every file the add-on writes carries a marker. A file **without** the marker is
never replaced, with one exception: GIMP, Steam and Pywalfox have to own a file
the app loads by name. For those three, the file is copied aside before the
add-on writes over it:

```
~/.config/GIMP/3.2/gimp.css.pleamar-orig
…/Material-Theme/css/main/colors/matugen.css.pleamar-orig
~/.cache/wal/colors.json.pleamar-orig
```

**Restore originals** in the panel puts each copy back, removes a file the
add-on created where there was no original (Ghostty's and Obsidian's always are),
and switches GIMP, Steam, Pywalfox, Ghostty and Obsidian off so the next palette change does not write over what it just put
back. A file you edited after the add-on took it over is left alone, and the
note under the panel says so. The copy is taken again every time the add-on
writes over a file that is not its own: if pywal (or you) writes `colors.json`
again, Restore gives back that one, not the one from the first time. The files the add-on owns by name — its own themes
and colour files — stay where they are: the apps simply stop being written.

Vitreus stops an add-on's scene the moment its switch goes off, so the add-on
cannot run code at that point: switching those off one by one, or the
button, is what gives the copies back. With the add-on switched off entirely,
put them back by hand with `mv`.

## Light and dark themes

In **Theme** mode the variant comes from the palette itself: a bright `tint`
(Paper, Milk) means the shell is light, and the apps take the palette's **own**
paper. An app's window is the palette's `tint` — the colour the shell paints its
windows and its add-on panels with — and its cards are the palette's `panel`, the
colour it paints cards with. So a cream theme gives a terminal the same cream as
the panel beside it, and the hue and saturation the palette carries survive: the
surfaces are not washed into white.

What cannot match exactly is the shell's glass: a Vitreus window is translucent
over the wallpaper, so the colour on screen is a few shades off the palette. An
app window is opaque and gets the palette's colour.

Text and accents are taken to the contrast they need on that paper: 4.5:1 for
the body text, the dimmed text and any accent used as text, and the same on the
accent's own fill and its pale chip. The hue is always kept: on a light ground an
accent is darkened, never tinted grey; on a bright one, the text on it goes dark.

The cards start from the palette's `panel` when it is a step from the window and
not a world away, and are pushed from there until they can be seen: that is the
palette's panel as written in a theme whose panel is already a step (Retro), and
one step further in a theme whose panel is not (Milk's `#e6eaf2` is 1.048, so the
card is `#dbdee4`). When the panel is a world away — a forced mode carries the
other mode's panel — the cards are worked out from the window instead. A
near-white theme's own panel (`#eeeeee`, 1.083 from its paper) is kept, because a
step of 8 % is a step; one that cannot be seen is not.

A dark `tint` (Glass, Cyber) is the window in the same way, and its `panel` the
cards. A palette asked for the mode it is not in has no such paper: forcing
**Light** on a dark palette takes its lightest role as the window, and **Dark**
on a light one takes its darkest down to a ground; the text follows the same
rule, because a light palette's ink is invisible on the ground it is being
forced into. A tint that is neither clearly light nor clearly dark (between 90
and 140 of luminance) has no paper of its own either, and takes the same way
out; none of the shipped themes sits there.

The terminal is the one place where a palette with a single accent cannot give
what a terminal needs: green, yellow, blue, magenta and cyan are placed at the
hues a terminal expects, carrying the accent's saturation at a lightness that
reads on the ground, because eight reds are not a terminal. A palette that names
its own terminal colours keeps them exactly as written.

The palette's own surfaces are what the apps paint with: `tint` is the window and
`panel` the cards, as written in the theme. `off` is the line, and the steps
between them are the ones this add-on works out.

## GTK

Vitreus already writes `gtk-3.0/gtk.css` and `gtk-4.0/gtk.css` from the same
palette (`logic/gtk_skin.luau`), so the add-on keeps its GTK target **off** by
default: two skins writing GTK would only fight. Turn it on when the built-in
skin is not what paints your apps — for example if your own `gtk.css` is an
`@import url("pleamar.css");`. It writes that file, and only that file, with its
marker; it never touches `gtk.css`.

## Brave, Helium and other Chromium browsers

These have no switch, because they read no theme file: a Chromium theme is an
extension that has to be loaded by hand and loaded again after every change.
They can take their colours from GTK instead, which Vitreus already paints:
choose **Use GTK** in the browser's Settings > Appearance, and restart the
browser after a theme change. It colours the browser's own frame, tabs and
toolbar, not the pages.

## Templates and generated files

Every template lives in `templates/` (the source) and is embedded into
`templates.luau` by `tools/build_templates.lua`. `catalog.luau` lists each
output; `engine.luau` renders it; `apps.luau` lists the switches.

`templates.luau` is generated but **has to be in the repository**:
`vitreus-sync-addons` fetches the repository tarball at the pinned commit, so a
file built only at release time would not reach the bundled copy. CI runs the
generator and fails if `templates.luau` does not match `templates/`, so the two
cannot drift.

To review a change, read `templates/<app>/…` and `catalog.luau`; the generated
file is the same text.

## Permissions

`pleamarthemes.plm` declares the `pal_*` facts and the permissions:

- services: `files`, `files.write` (settings in the data folder), `env` (HOME and
  the XDG folders).
- `run`: `mkdir`, `cp`, `mv`, `cat`, `rm` (atomic writes and restoring
  originals), `ls` (finding GIMP, Steam, Zen, Discord's mods and Obsidian's vaults), `date` (the hour, for Auto),
  `busctl` (asking a running Ghostty to read its colours again), `awww` (the
  wallpaper path for Pywalfox), `pywalfox` (its light/dark
  switch), `pleamar` (asking the shell to shut the panel), `python3
  bin/pleamar-themes-watch` (only the on-demand watcher) and `pkill` (stopping this
  scene's keeper when it leaves on its own).

## Tests

```sh
lua5.4 tests/test_engine.lua
lua5.4 tests/test_addon.lua
lua5.4 tests/test_addon_takeover.lua
python3 tests/test_watch.py
lua5.4 tools/build_templates.lua   # regenerate templates.luau after editing templates/
```

`lua5.4` is in `extra/lua` on Arch; the add-on itself needs it only for tests,
not at runtime. `tests/test_addon.lua` fakes Pleamar's APIs and checks the
defaults, the marker guard, the switch that persists a choice and the on-demand
leaving (watcher started, stop fact, idle ticks);
`tests/test_addon_takeover.lua` checks the backup, the second write and the
restore; `tests/test_watch.py` checks what wakes the watcher, the socket and the
keeper it starts.

## Layout

- `pleamarthemes.plm`, `pleamarthemes.luau` — the Vitreus scene (panel) and its logic.
- `engine.luau` — colours, palette expansion, light/dark, rendering, paths (pure, no I/O).
- `catalog.luau` — the output of each template, its app, marker and takeover rule.
- `apps.luau` — the apps the panel switches, in order, with their defaults.
- `templates/` — source templates; `templates.luau` is generated from them.
- `tools/build_templates.lua` — regenerates `templates.luau`.
- `bin/pleamar-themes-watch` — the on-demand watcher (Python standard library).
- `tests/` — engine, add-on, takeover and watcher tests.
- `install.sh` — copies the add-on into `~/.config/pleamar/vitreus-addons/`.

## Credit

By [XimoCP](https://github.com/XimoCP), with the help of an AI assistant
(OpenCode), which wrote the engine and the templates under his direction.
MIT licensed.

The way a palette is turned into each app's files started from
[Noctalia](https://github.com/noctalia-dev/noctalia-shell)'s theme engine (MIT,
© its authors); the templates here are this add-on's own.
