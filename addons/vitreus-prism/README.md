# Vitreus Prism

The Vitreus themes' extras for [Umbriel](https://github.com/noctalia-dev/umbriel), in one add-on:

- the **22 palettes** adapted from Noctalia (`~/.config/pleamar/vitreus-palettes/`), with each
  file's `from = "Noctalia"`;
- the **window border and inner overlay shaders** of the five shaped themes — UwU, Proxy, Retro,
  Cyber and Paper — for Umbriel's effect presets (border + window overlay pairs);
- the **UwU cursor trail**, ported from the shell's `cursortrail` scene to a native Umbriel
  cursor effect (`vitreus-uwu-cursor`): the pink blob chain turns into a tapered, goo-melted
  ribbon behind the pointer.

It is a **headless add-on**: no icon on the add-on pill and no panel. Turn its switch on in
**Settings > Add-ons** and it works from its card.

## What it does when it is on

At start (and again whenever it is started after a restart) the add-on installs its files:

| What | Where |
| --- | --- |
| 22 palettes (`adw.toml`, `cherry-blossom.toml`, …) | `~/.config/pleamar/vitreus-palettes/` — `cp -n`: a file of that name already there is left alone; open Settings > Theme to see the new cards |
| Border and overlay shaders | `~/.config/umbriel/shaders/vitreus-window/{uwu,proxy,retro,cyber,paper}/{shader,overlay}.glsl` and `uwu/cursor.glsl` |
| Preset definitions | `~/.config/umbriel/shaders/vitreus-window/prism-presets.toml` (all 5 borders, 5 overlays and the cursor) |
| One include line in Umbriel's config | `~/.config/umbriel/config.toml` `[include] files` gains `"shaders/vitreus-window/prism-presets.toml"`. The previous file is kept in the add-on's data folder (`config.toml.before-prism`) and `umbriel config validate` decides: if the edited file would not load, the old one is put back. |

Then it follows the active theme (the `theme` in `~/.local/share/pleamar/vitreus/iris.json`,
and the palette the shell pushes):

| Theme | `effects.border` | `effects.cursor` |
| --- | --- | --- |
| `uwu` | `vitreus-uwu-border` | `vitreus-uwu-cursor` |
| `proxy` | `vitreus-proxy-border` | — |
| `retro` | `vitreus-retro-border` | — |
| `cyber` | `vitreus-cyber-border` | — |
| `paper` | `vitreus-paper-border` | — |
| others (Glass, Milkbox, Doodle) | a `vitreus-*` value is unset; anything else is left alone | same |

A value the add-on did not choose itself (a name not beginning `vitreus-`) is never touched.
The border overrides are Umbriel runtime settings like the theme pages use; the shell's own
palette picks the colours of the shaders (`palette = true`), and the border/overlay pairs keep
the settings each theme's preset was tuned with (UwU `padding = 48`, Proxy 24, Retro 32, Cyber
32, Paper 28; UwU and Cyber are animated, the others static).

On Umbriel the shell's own `cursortrail` scene is not started under the UwU theme any more
(`vitreus.luau`: it relied on `cursor.x`, which Pleamar only knows on Hyprland and pleamar-wm);
the add-on's `vitreus-uwu-cursor` replaces it as an Umbriel cursor effect.

## Turning it off / taking it out

Switching the add-on off stops the sync immediately; **what it installed stays** (so the
palettes still show and the chosen border/cursor remain until changed). To remove everything:

1. In `~/.config/umbriel/config.toml`, remove `"shaders/vitreus-window/prism-presets.toml"` from
   `[include] files` (the copy from before the change is in
   `~/.local/share/pleamar/vitreus-prism/config.toml.before-prism`).
2. Delete `~/.config/umbriel/shaders/vitreus-window/` and, if you do not want them, the 22
   palette files in `~/.config/pleamar/vitreus-palettes/` (yours from before were never
   overwritten).
3. Delete the add-on's data folder `~/.local/share/pleamar/vitreus-prism/`.

## Notes

- If you had installed these shaders by hand before (a `vitreus-window/*/effect.toml` included
  from `config.toml`), remove those old include lines first: the preset names would otherwise
  be defined twice and Umbriel rejects a config with duplicate presets.
- The shaders follow the theme palette through Umbriel's `[colors]` (slot 0.0 accent, 0.25
  window background, 0.5/0.75 status colours) and keep each theme's own colours as fallbacks
  when no palette is supplied. The UwU cursor uses the accent colour for its head and a lighter
  tint for its tail.
- Works on Umbriel (the shaders use the Umbriel preset effects API, `512e2fb3` or newer). The
  add-on needs `umbriel` on PATH for the config check and the effect selection it makes; the
  palettes and the theme files are served by Vitreus itself.

## Attribution and license

Palettes adapted from [Noctalia](https://github.com/noctalia-dev/noctalia) (MIT; each palette
file carries `from = "Noctalia"`). Shaders, presets and this add-on: XimoCP, MIT, the same
license as Vitreus.
