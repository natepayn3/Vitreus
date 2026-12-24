# Vitreus Prism

The Vitreus themes' window borders, inner overlays and UwU cursor trail for
[Umbriel](https://github.com/noctalia-dev/umbriel), in one headless add-on:

- the **window border and inner overlay shaders** of the five shaped themes — UwU, Proxy,
  Retro, Cyber and Paper — for Umbriel's effect presets (border + window overlay pairs);
- the **UwU cursor trail**, ported from the shell's `cursortrail` scene to a native Umbriel
  cursor effect (`vitreus-uwu-cursor`): the pink blob chain turns into a tapered, goo-melted
  ribbon behind the pointer.

The 22 palettes adapted from Noctalia are in their own add-on, **Vitreus Palettes**
(`addons/vitreus-palettes/`), so they can be used on any compositor without this one.

It is a **headless add-on**: no icon on the add-on pill and no panel. Turn its switch on in
**Settings > Add-ons** and it works from its card. **On any compositor other than Umbriel it
does nothing**: no folder is made and no Umbriel config is touched (it checks `UMBRIEL_SOCKET`,
the same test the shell uses, and the `umbriel` binary first). On another compositor the shell
still keeps this add-on's scene running while its switch is on: it just sits idle.

## What it does when it is on

At start (and again whenever it is started after a restart) the add-on installs its files on
Umbriel:

| What | Where |
| --- | --- |
| Border and overlay shaders | `~/.config/umbriel/shaders/vitreus-window/{uwu,proxy,retro,cyber,paper}/{shader,overlay}.glsl` and `uwu/cursor.glsl` |
| Preset definitions | `~/.config/umbriel/shaders/vitreus-window/prism-presets.toml` (all 5 borders, 5 overlays and the cursor) |
| One include line in Umbriel's config | `~/.config/umbriel/config.toml` `[include] files` gains `"shaders/vitreus-window/prism-presets.toml"`. The previous file is copied to the add-on's data folder (`config.toml.before-prism`) and `umbriel config validate` decides: if the edited file would not load, the old one is put back byte for byte. When the untouched config already defines every preset itself (the old per-theme `effect.toml` includes), no line is added and the add-on uses those presets. |

Then it follows the active theme by its **shape** (`look` in
`~/.local/share/pleamar/vitreus/iris.json`, so a custom theme made on the UwU or Cyber shape
also gets its border; an older file without `look` falls back to the theme id):

| Shape (`look`) | `effects.border` | `effects.cursor` |
| --- | --- | --- |
| Retro (8) | `vitreus-retro-border` | — |
| UwU (9) | `vitreus-uwu-border` | `vitreus-uwu-cursor` |
| Cyber (10) | `vitreus-cyber-border` | — |
| Milkbox (11) | a `vitreus-*` value is unset; anything else is left alone | same |
| Proxy (12) | `vitreus-proxy-border` | — |
| Paper (13) | `vitreus-paper-border` | — |
| Doodle (14), Glass (none) | a `vitreus-*` value is unset; anything else is left alone | same |

On a shape with a preset the add-on sets its `vitreus-*` preset; on a shape without one it
only unsets its own `vitreus-*` values, leaving any other value (one you chose yourself) alone.
The border overrides are Umbriel runtime settings like the theme pages use; the shell's own
palette picks the colours of the shaders (`palette = true`), and the border/overlay pairs keep
the settings each theme's preset was tuned with (UwU `padding = 48`, Proxy 24, Retro 32, Cyber
32, Paper 28). UwU and Cyber are **animated** (`animated = true`): their border clock drives
the UwU twinkle and Cyber's digital-rain overlay, and an overlay follows its border's clock, so
`animated = false` froze the rain at its first frame. Proxy, Retro and Paper remain static
(`animated = false`); their shaders do not read `umbriel_time`, so Umbriel does not request
frames for them. On modest iGPUs, leave Vitreus Prism off or pick a static shape (Proxy, Retro
or Paper). You can also cap the animated effects with `max_fps` under `[effects]` in
Umbriel's config (for example `max_fps = 30`): by default they follow the monitor's refresh
rate, so a cap keeps the animation at a lower cost. It is a global setting, so it is best
left to the user rather than set by Prism.

On Umbriel the shell's own `cursortrail` scene is not started under the UwU theme any more
(`vitreus.luau`: it relied on `cursor.x`, which Pleamar only knows on Hyprland and pleamar-wm);
the add-on's `vitreus-uwu-cursor` replaces it as an Umbriel cursor effect.

## On demand

Once installed and synced the scene has nothing to do until the theme changes, so it does
not stay running all day. After 20 s with nothing pending it leaves (stopping its keeper
first). A small graphics-less watcher (`bin/vitreus-prism-watch`, Python standard library)
keeps the scene's `pleamar --say` socket while it is down and starts it again when it is
needed: the shell sends a theme fact (`fact look ...`, `fact pal_...`) or `iris.json`
changes. The shell's lines are replayed to the scene once it has painted its first frame.

On switch-off, `prism_off` is passed to a scene started for the cleanup if the scene was
sleeping; the logic writes `watch.stop` and the watcher leaves too. The shell saves
`addons-state.json` right before it sends that fact, so an "off" state alone does not make
the watcher leave: it keeps listening for a few seconds (`STATE_OFF_GRACE`) and only then,
if the order never arrived, hands it to a scene itself so the cleanup still runs. Without
`python3` the scene simply stays running as before.

## Turning it off / taking it out

Turning the add-on off (whether the scene is running or sleeping) tells it (`prism_off` from
the shell) to **undo what it changed** in Umbriel:

1. `effects.border` and `effects.cursor` are unset when they still point at one of its own
   `vitreus-*` values (anything else is left alone);
2. `"shaders/vitreus-window/prism-presets.toml"` is removed from `[include] files` in
   `~/.config/umbriel/config.toml`, with the previous file copied to
   `~/.local/share/pleamar/vitreus-prism/config.toml.before-prism-off` and validated with
   `umbriel config validate` (restored byte for byte if the edit would not load).

The shader files themselves stay in `~/.config/umbriel/shaders/vitreus-window/`; delete that
folder if you want them gone.

## Notes

- If you had installed these shaders by hand before (a `vitreus-window/*/effect.toml` included
  from `config.toml`): if those files define every preset, the add-on uses them and stays
  active without adding its own include line. If they define only some of them, remove the
  old include lines first: the remaining preset names would otherwise be defined twice and
  Umbriel rejects a config with duplicate presets.
- The shaders follow the theme palette through Umbriel's `[colors]` (slot 0.0 accent, 0.25
  window background, 0.5/0.75 status colours) and keep each theme's own colours as fallbacks
  when no palette is supplied. The UwU cursor uses the accent colour for its head and a lighter
  tint for its tail.
- Works on Umbriel (the shaders use the Umbriel preset effects API, `512e2fb3` or newer). The
  add-on needs `umbriel` on PATH for the config check and the effect selection it makes.

## Tests

```sh
lua5.4 tests/test_prism.lua
python3 tests/test_watch.py
```

## License

Shaders, presets and this add-on: XimoCP, MIT (see [`LICENSE`](LICENSE)).
