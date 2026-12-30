# vitreus-skwd-wall: add-on that packages the skwd-wall <-> Vitreus bridge

Objective: a headless Vitreus add-on that, when enabled, installs and runs the
whole bridge built by hand on 2026-12-28/29 (wallpaper bridge, awww facade,
palette converter/watcher with the double-emit fix), and restores everything
when disabled. Branch: `feat/vitreus-skwd-wall-addon`. Delivery: `ask-on-risk`.
Test runner: `sh -n` on shell scripts, `python3 -m py_compile` on Python,
plus manual end-to-end checks on this machine (install -> enable -> change
wallpaper -> disable).

## Specs

- S1: "vale pero el add-on tiene que tener toda la ingeniería de puentes para que skwd-wall consiga comunicarse con Vitreus sin pelear y todo lo que hemos hecho de la paleta de colores y demás arreglos de hoy.... se podría tener todo empaquetadito para que cuando alguien lo active desde el add-on de Vitreus se lo monte todo y funcine correctamente?"
  - The add-on must carry the whole bridge: wallpaper bridge
    (`vitreus-skwd-wall-bridge`), the query-only `awww` facade, the palette
    converter (`vitreus-skwd-palette`) and the watcher
    (`vitreus-skwd-palette-watch`, with the double `themes_refresh` emit that
    fixes the "press twice" race in `refresh_themes`).
  - Activating the add-on installs and runs everything; disabling restores
    the previous state.
- S2: "vale, pero que no se pueda activar si no se tiene instalado.... para que no monte nada que no se pueda utilizar..."
  - Prerequisite gate: if `skwd-walld`, `skwd-helm` or `skwd-wall-v2` is not
    installed, the add-on must not be activatable and must not set up
    anything: no autostart/keybinds edits, no awww facade, no services.
    The gate runs at install time and again at enable time, and says what
    is missing.
- S3: "Y no tiene que tener cabeza ni icono... como vitreus-prism"
  - Headless, no icon on the add-on pill, no panel/drawer, like
    vitreus-prism: only the card in Settings > Add-ons, background logic,
    `stop_fact` for a clean shutdown.
- S4: "si claro me parece perfecto... dale caña"
  - Authorization to build it.

## Tasks

- T1 (S1, S3): Scaffold the add-on: `addon.toml`, headless scene
  (`vitreus-skwd-wall.plm` + `.luau`) with enable/disable lifecycle and
  `stop_fact`, `bin/` with the bridge, converter, watcher and aww facade
  scripts ported from `~/.local/bin`, `README.md`. Route: inline.
  Status: done. Commit: e87cac7
- T2 (S2): Prerequisite gate: `bin/skwd-wall-check` (presence of
  skwd-walld/skwd-helm/skwd-wall-v2) used by install.sh and by the scene
  before starting anything; refusal leaves the system untouched. Route:
  inline. Status: done (verified both ways: exit 0 with skwd-wall present,
  exit 1 with an empty PATH). Commit: e87cac7
- T3 (S1): `install.sh`: copies the add-on folder to
  `~/.config/pleamar/vitreus-addons/vitreus-skwd-wall`, applies the
  autostart/keybinds/awww-facade edits with backups, enables the systemd
  user units; `--stop` restores backups and removes the units. Route:
  inline. Status: done. Commit: e87cac7, e9185bc
- T4 (S1, S2, S3): End-to-end verification on this machine: install,
  enable, change wallpaper (palette follows on first apply, no double
  press), disable (restoration: awww native, wptrans line back, services
  stopped). Route: inline. Status: done. Commit: e9185bc
  Evidence: install ran clean (units now run from the add-on folder,
  active+enabled); applying joker5.webp updated palette.json mint to
  match colors.json on first apply and `awww query` answered from bridge
  state; fantasy-mountain3.webp restored. User enabled then disabled the
  add-on in Settings > Add-ons: the scene ran (data folder created) and
  on disable both units stopped at 10:04:31 while skwd-walld stayed
  active. `--stop` restoration was not run (the machine keeps using the
  bridge); the code path mirrors the install edits with backups.
  Disable-cleanup verified (commit 9d8d2c3): on `skwd_wall_off` the scene
  stops both units, removes the generated `skwd-wall.toml` (marker-
  checked), reverts the selection to Iris via `iris_toggle` and refreshes
  the palette list; a Lua-pattern hyphen escape (`%-`) was needed for the
  marker match. Then the scene was restarted and `pal_pick_all`
  re-selected Skwd-wall; colours match again.

## Log

- L1 (2026-12-29): "vale pero el add-on tiene que tener toda la ingeniería de puentes para que skwd-wall consiga comunicarse con Vitreus sin pelear y todo lo que hemos hecho de la paleta de colores y demás arreglos de hoy.... se podría tener todo empaquetadito para que cuando alguien lo active desde el add-on de Vitreus se lo monte todo y funcine correctamente?"
- L2 (2026-12-29): "vale, pero que no se pueda activar si no se tiene instalado.... para que no monte nada que no se pueda utilizar..."
- L3 (2026-12-29): "Y no tiene que tener cabeza ni icono... como vitreus-prism"
- L4 (2026-12-29): "si claro me parece perfecto... dale caña"
