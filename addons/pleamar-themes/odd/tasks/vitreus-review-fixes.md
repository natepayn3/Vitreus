# Vitreus review fixes

Objective: resolve all seven points of the Vitreus maintainer review (issue #80) on the Luau add-on, then tag a release and open the PR.
Branch: `main`. Delivery: `single-pr` (PR opened only after the user says so). Runner: `lua5.4 tests/test_engine.lua && lua5.4 tests/test_addon.lua`.

## Specs

- **S1 (safe writes).** "Never overwrite a file you didn't write." Pywalfox: `~/.cache/wal/colors.json` "has no marker, so it's replaced on every change"; it must be written "only when the file is missing or was yours, or keep a backup and say so." GIMP and Steam: "copy the original aside once (e.g. `gimp.css.pleamar-orig`) and put it back when the add-on is switched off." GIMP: "find the installed version rather than hard-coding `3.2`."
- **S2 (panel).** "add a drawer panel with one `PSwitch` per app, drawn to the add-on style in `addons/_template_drawer/STYLE.md`, and save the choices in the add-on's data folder. Pywalfox, GIMP and Steam should start off".
- **S3 (light themes).** "The palette is always built as `"dark"` … Please decide light or dark from the palette (e.g. from the brightness of `tint`)."
- **S4 (Noctalia leftovers).** Zen files must not go to `~/.cache/noctalia/zen-browser/`: "They should go somewhere of the add-on's own, or straight to Zen's profile `chrome/` folder." VS Code: "Without a `package.json` there, VS Code won't load it. Either write a small extension manifest too, or drop VS Code for now."
- **S5 (README).** "add a short table to the README: for each app, the file it writes, what to set once, and whether it changes live." Reloads where easy, "as long as the program is named in `permissions`."
- **S6 (GTK).** "I'd drop the GTK target, or have the README say it's for people who switch the built-in skin off."
- **S7 (bundling).** "A real name in `author`." "Screenshots in the README." "A line saying whether an AI assistant helped." `templates.luau`: "Could it be left out of the repo and built at release time? If it has to stay, please tell me which files to read, and keep CI checking that it matches `templates/`."

## Tasks

- T1 — S1 — inline — done — `takeover` writes: `<file>.pleamar-orig` once, `restore_originals`, GIMP version from `~/.config/GIMP/`, Steam skin and Zen profile detected with `ls`.
- T2 — S4 — inline — done — Zen writes `<profile>/chrome/`; VS Code gets `package.json` with `contributes.themes`.
- T3 — S6 — inline — done — GTK targets removed; README says Vitreus already writes GTK.
- T4 — S3 — inline — done — `detect_mode` from `tint`, light surfaces from the tint, `{{theme_type}}`/`{{ui_theme}}`.
- T5 — S5 — inline — done — README table per app; btop reloads with `pkill -USR1 -x btop`.
- T6 — S2 — inline — done — drawer with 15 `PSwitch`es in two columns, `settings.json`, GIMP/Steam/Pywalfox off by default.
- T7 — S7 — inline — partial — screenshot and AI line done; the `author` name needs the person's decision.

## Log

**L1** (user request, verbatim): "ya ha contestado y quiero que me hagas la traducción de cada punto que muestra... que lo escalones de mayor a menos en dificultad y que lo ataquemos punto por punto." — followed by: "Se tienen que atacar por dependencia y ir resolviendo todos los puntos. La pregunta... se puede hacer en paralelo con subajentes. Todos los puntos que se puedan hazlo... te parece?"

**L2**: Dependency order agreed: 1 → 4 → 6 → 3 → 5 → 2 → 7. Parallel writers are unsafe because #1/#2/#5 share `addon.luau`, `catalog.luau` and `addon.plm`; the whole add-on is under 800 lines, so inline is both safer and faster than coordinating subagents.

**L3** (2026-11-30): `templates.luau` cannot be left out: `bin/vitreus-sync-addons` fetches the repository tarball at the pinned sha, so the generated file must be in the tree. Resolution: keep it, document which files it is built from, and keep the CI check. `git archive`-time generation is not an option the bundler supports.

**L4** (2026-11-30): The scene was renamed `pleamarthemes.plm` (+ `.luau`): the data folder is the scene file's name, and `addon` was both generic and a collision risk. `install.sh` now removes files that are no longer part of the add-on, so a rename does not leave the old scene behind.

**L5**: The panel has to fit what the shell gives it. A 380 px drawer lands on a 302 px slot (the room below the pill on a 1920x1200 screen), so the row height is worked out from `slot_h` (`clamp((slot_h - 82u)/8, 22u, 36u)`), never fixed. The first version drew the panel on every monitor: the `screen.K.name` match against `slot_mon` was missing from the logic (it is in `addons/_template_drawer/addon.luau`); without it `mon_known` stays false and both monitors of the same size draw.

**L6** (evidence, live): Paper renders light files — kitty `background #f3f3f1`, VS Code `"type": "light"` and `"uiTheme": "vs"`, GIMP `#f9f9f8`, Pywalfox `color0 #f3f3f1`/`color15 #3b3631` — and Glass restores `#16171d`/`dark`. Switching an app on in the panel writes its file and persists the choice; Pywalfox kept the pywal file as `colors.json.pleamar-orig`.

**L7**: `templates/neovim/pleamar.lua` was another Noctalia leftover: its SIGUSR1 handler re-required a `matugen` module that does not exist here. It now re-runs `M.setup()`, warns when `base16-colorscheme` is missing, and the add-on never sends Neovim SIGUSR1 (that signal ends a Neovim that did not load the file).

**L8**: Checks: `lua5.4 tests/test_engine.lua`, `tests/test_addon.lua`, `tests/test_addon_takeover.lua` pass; `pleamar --check pleamarthemes.plm` ok (520 properties); `vitreus-sync-addons lint .` "follows the style guide".

**L9** (2026-11-30, user report): On Milkbox the Firefox tab had white text on a white tab. Cause: Pywalfox treats `colors.json` as a pywal file (always dark) and builds its own light mode from it — `backgroundLight = color0 * 1.25` for the selected tab and `textFocus = #ffffff` in dark mode, `text = color0 * 1.25` in light mode. A light `color0` therefore produced a white tab with white text. Fix: `wal_background`/`wal_foreground` in `expand()` are the darkest and lightest tokens of the palette whatever its mode, and the Pywalfox template uses them for `color0` and `color7`/`color15`. Both of its own modes are readable now; which one it uses is its setting (Light, Dark, Auto by the hour).

**L10** (user report, not ours): On Milkbox the shell's drawers do not separate from the windows behind. `pages/bar_glass.plm:342` draws the Milk raise as `shadow: 3u, 4u, 10u, 28%, deep`, and `milk.toml` sets `deep = "#a3acc2"` — a light blue-grey, so the "dark" side of the shadow is invisible on white. Dark themes work because their `deep` is dark (Glass `#0b0e11`, Paper `#5a4d3d`). The GTK skin has the same problem: `rgba(p.deep, 0.30)` shades with the same light colour. It is a shell/theme bug, not the add-on's; reported to the user with the exact lines.

**L11** (2026-11-30, user report and decisions): GTK comes back, as an opt-in switch (`gtk` in `apps.luau`, off by default, entries `gtk3`/`gtk4` writing `gtk-{3,4}.0/pleamar.css`). The maintainer's own alternative allowed it ("or have the README say it's for people who switch the built-in skin off"), and this machine needs it: `~/.config/gtk-4.0/gtk.css` is the user's `@import url("pleamar.css")`, so Vitreus's skin never writes there and dropping the target left a stale dark file. KDE and Qt share one switch (`kdeqt`) so the panel keeps 15 rows in two columns; 16 did not fit the 248 px the shell gives the drawer on a 1440p monitor. "Restore originals" moved from a footer button to a pill in the header, which frees the rows their full height.

**L12** (2026-11-30, shell, not the add-on): the blue shadow and the Firefox host. Two local fixes outside the repo, made with the user's approval: `pages/bar_glass.plm` now draws Milk's dark side of the raise with `mix(mix(ink, mint, 0.45), #000000, 0.38)` at 30% instead of `deep` (Milkbox's `deep` is #a3acc2, a pale blue-grey that casts nothing on white), and `logic/gtk_skin.luau` shades with the same dark tint when `deep` is pale. `~/.mozilla/native-messaging-hosts/pywalfox.json` pointed at `/usr/bin/noctalia` (a Noctalia leftover that forces its own `theme_mode`); it now points at `/usr/bin/pywalfox`.

**L13** (2026-11-30, user design): the palette's two variants are chosen from the panel: `Theme` (follow the palette), `Auto` (light 07:00–19:59, dark the rest, checked every ten minutes), `Light` and `Dark` (forced). A forced dark variant is the palette turned over, not a grey: the darkest role is the ground with its own hue (`hsl(h, min(s, 0.30), 0.10)`), the lightest is the text, the accents are untouched. `theme_type`/`ui_theme` and Pywalfox's `wal_*` follow it. `mode` lives in `settings.json` beside the apps.

**L14**: an add-on restarted by `vitreus-keep` mid-session kept the default `pal_*` facts from `addon.plm` until the next theme change (the shell pushes on start and on a change, not when a scene comes back). The panel then drew with Glass's ink on Milkbox's glass and looked washed out, and the app themes were written with the wrong palette. The logic now reads `~/.local/share/pleamar/vitreus/palette.json` at start and seeds the facts from it. Separately, a light theme's `ink` is darkened for the panel's own small text (`mix(ink, #000000, 0.35)` when the palette is light), because Milkbox's `#6c7390` is made for large handwritten text.
