# Vitreus Palettes

The **22 colour palettes** adapted from [Noctalia](https://github.com/noctalia-dev/noctalia)
for Vitreus, as a headless add-on: no icon on the add-on pill and no panel. It works on
**every compositor**, since the shell reads the palette files itself.

Turn its switch on in **Settings > Add-ons** and it copies them into
`~/.config/pleamar/vitreus-palettes/` with `cp -n`, so a palette file of the same name you
already have is never overwritten. Open **Settings > Theme** to see the new cards.

Turning the add-on off leaves the palette files in place (you can keep or delete them);
the add-on does not touch any other setting or config file.

## Files and license

- Palettes adapted from Noctalia (`from = "Noctalia"` in each file), MIT; the original
  copyright and permission notice is in [`LICENSE-Noctalia`](LICENSE-Noctalia).
- The add-on itself: XimoCP, MIT; see [`LICENSE`](LICENSE).
