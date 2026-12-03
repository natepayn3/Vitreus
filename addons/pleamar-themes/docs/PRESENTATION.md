# Pleamar Themes — presentation pack

Published: repository https://github.com/XimoCP/pleamar-themes, proposal issue
https://github.com/natepayn3/Vitreus/issues/80. Nothing here is published
automatically: pushing, tagging and opening the PR are separate decisions.

## One-line pitch

Pleamar Themes is a Luau Vitreus add-on that turns the shell's palette into
theme files for the rest of the desktop — kitty, KDE, Qt, btop, Neovim, strata,
opencode, oh-my-posh, fastfetch, umbriel, Firefox (Pywalfox), GIMP, Steam and
Zen's CSS — using the `pal_*` facts Vitreus already pushes, with a panel that
says which apps it may touch and which variant they get.

## Why an add-on

- No changes to `vitreus.luau`, `install.sh`, the palette writer or the core.
- The palette arrives as facts; no file watcher, no daemon, no Python.
- The scene declares its permissions: `files`, `files.write`, `env`,
  `run: mkdir, cp, mv, cat, rm, ls, date, awww, pywalfox`.
- `pleamar --check pleamarthemes.plm` is clean and `vitreus-sync-addons lint .`
  passes.

## PR draft

Title: `Add-on: Pleamar Themes — app colour themes from the Vitreus palette`

Body:

> **What**
>
> A new bundled add-on, `addons/pleamar-themes/`, that renders app theme files
> from the palette Vitreus pushes as `pal_*` facts. It covers kitty, KDE, Qt
> 5/6, btop, Neovim, strata, opencode, oh-my-posh, fastfetch, umbriel, Pywalfox,
> GIMP, Steam and Zen's CSS.
>
> **The panel**
>
> A drawer with one `PSwitch` per app (fourteen, seven to a column), drawn to
> `addons/_template_drawer/STYLE.md` (pencil switches, the shell's margins, the
> content arriving as the Control Center's does). The choices are kept in the
> add-on's data folder (`settings.json`), so they survive a restart. GIMP,
> Steam and Pywalfox start off: they are the three that take over a file the
> person may own. GTK starts off too, because Vitreus already paints it.
>
> At the top, four words pick the variant the apps get: **Theme** (follow the
> palette), **Auto** (light 07:00–19:59, dark the rest), **Light** and **Dark**
> (force one). Forcing Dark turns the palette over — its darkest role becomes
> the ground with its own hue, its lightest the text — rather than inventing a
> grey.
>
> **Never overwriting a file it did not write**
>
> Every output carries a marker and a file without it is left alone. GIMP,
> Steam and Pywalfox have to own a file the app loads by name, so the first
> write copies the original to `<file>.pleamar-orig` once; **Restore originals**
> in the panel puts them back and removes a file the add-on created where there
> was no original. (Vitreus stops an add-on's scene when its switch goes off, so
> the add-on cannot run code at that moment; the panel button and the README say
> so.) GIMP's version is read from `~/.config/GIMP/`, Steam and Zen are only
> written when they are found.
>
> **Light themes**
>
> The mode comes from the palette (`tint`): Paper and Milk get near-white
> surfaces derived from the tint with the palette's ink as text. Text is pushed
> to a readable contrast (4.5:1, 3:1 for the dimmed one), because some themes are
> softer than small type can afford; Milkbox's `ink` is `#6c7390`.
>
> **Leftovers from the Noctalia port**
>
> Zen writes into the profile's `chrome/` folder, not `~/.cache/noctalia/`.
> VS Code is dropped: without an extension installed and chosen it did nothing,
> so the target and its manifest are gone. GTK becomes an opt-in switch (off by
> default): Vitreus already writes `gtk-3.0/gtk.css` and `gtk-4.0/gtk.css`, and
> the target is only for people whose own `gtk.css` imports `pleamar.css` — the
> README says so.
>
> **README**
>
> A table per app: the file it writes, what to set once, and whether it changes
> live. None of them reloads by itself except Pywalfox (its host watches the
> file); btop is told nothing, because `SIGUSR1` reloads its config and not its
> colour theme — checked against 1.4.0. Pywalfox is told which of its modes to
> use (`pywalfox light` / `pywalfox dark`) so Firefox follows the panel's choice.
>
> **`templates.luau`**
>
> It is generated from `templates/` by `tools/build_templates.lua`. It has to
> stay in the tree: `vitreus-sync-addons` fetches the repository tarball at the
> pinned commit, so a file built only at release time would not reach the
> bundled copy. CI runs the generator and fails if the two drift, and the README
> says which files to read instead of the generated one.
>
> **Testing**
>
> - `pleamar --check pleamarthemes.plm`: ok
> - `vitreus-sync-addons lint pleamar-themes`: passes
> - `lua5.4 tests/test_engine.lua`, `tests/test_addon.lua` and
>   `tests/test_addon_takeover.lua`: pass
> - Live on pleamar 0.7.31: switching to Paper renders light files (kitty
>   `#f3f3f1`, GIMP `#f9f9f8`, Pywalfox `color0` light) and switching back
>   restores the dark ones; forcing Dark on Milkbox gives `#16171d` with white
>   text and the same accent; the panel draws on the monitor the shell names only.
>
> **Notes**
>
> The add-on is a background scene with a panel: it draws nothing while the
> panel is shut. The repo also carries the source templates, the generator, the
> Lua tests and a screenshot.
>
> The add-on's icon sits in Vitreus's add-on pill, in the corner opposite the
> bar. While that pill is out, the shell keeps the windows clear of it — on
> Hyprland, a strip of about 67 px along that edge. **Settings > Bar >
> "Corner docks overlap windows"** turns that off, and the pill sits over the
> windows instead.
>
> Two of the shared pieces differ from `addons/_template_drawer/` on purpose, and
> the reason is written at the top of each: `addon-pencil.plm` draws the switch's
> off state as `vitreus.plm`'s `SettingsSwitch` does (two hollow bands and an
> `ink` ring, not one thick band and a `faint` ring), and `addon-theme.plm` insets
> the picker's thumb by 1 u instead of 2 u. Both are one-line changes if you would
> rather fold them into the template.
>
> Seen while testing, not part of this PR: in a light theme the Milk raise casts
> its shadow with `deep`, which Milkbox sets to `#a3acc2` — pale enough that
> panels do not separate from a white window; and the GTK skin shades with
> `rgba(deep, 0.30)`, so it has the same problem. A shadow tinted from the
> palette's ink fixes both.

## Seen while testing on Hyprland (upstream, not this PR)

Two findings belong to the shell, not to this add-on. They are written down
here so the next person does not have to dig them out again.

**The add-on pill takes room.** The pill exists when an enabled add-on gives
an icon — this one does — and while it is out Vitreus keeps the windows clear
of it: `dock_fx.room()` works the strip out (67 px on Hyprland, sent as the
workspace's `gaps_out`) and the windows leave it. **Settings > Bar >
"Corner docks overlap windows"** turns that off. Enabling this add-on is
what makes the pill exist, so the strip appears with it.

**The pill's glass on a second monitor.** With the shell's main surface on
more than one monitor (`screens: each max 2`), the copy on the second
monitor drew the add-on pill's glass at `x = 0` and its icon at the screen's
edge, with no notch in the frame — the pill looked different there. The cause
is in `vitreus.plm`: the `follow cdk_cx.$screen` … `follow adk_ay.$screen`
that give each copy its own place are written *after* the first reading of
those props, and a copy only reads its own from the follow on. Moving those
eight follows above the first reading fixes it (a 35-line patch, kept in
`~/.config/pleamar/vitreus-per-copy-props.patch`). It is a shell fix, so it
belongs upstream, not in this PR.

## Publish checklist

1. ~~Decide the `author` line~~ — `XimoCP` (his GitHub handle).
2. Tag the release (`v0.2.0`) and publish it as a GitHub Release.
3. Fork Vitreus, add `addons/pleamar-themes/` plus the `bundled.toml` entry
   pinned to the tag and the full sha.
4. Run `vitreus-sync-addons lint pleamar-themes` and `pleamar --check`.
5. Open the PR with the body above.

## What is deliberately not in the PR

- No systemd unit.
- No Python.
- No GTK target (Vitreus's own skin writes GTK from the same palette).
- No changes to application include pointers: those are the user's choice.
