# The Settings' style

Every Settings page is built from the same few parts. A new setting picks its part from the table; it does not invent one.

## Which control

| The setting is… | Use | Component |
|---|---|---|
| on or off | the switch | `SettingsSwitch` |
| an amount (a percentage, pixels, a speed) | the slider | `PSlider` |
| one of many steps along a scale (more than six) | the slider with stops, its value named at the right (Idle's times) | `PSlider` over a row of dots |
| one of two to six named choices | the picker: one slot, the words in it, a shaded thumb that travels to the chosen one | `SetPick` |
| one of several things that are easier seen than named | picture tiles (Bar position, clock Layout, Theme) | drawn on the page |
| a time of day | the stepper (− value +) | drawn on the page |
| something that happens once (Reset, Apply, Test, Browse) | a pill | `PPillOutline` |

**A pill is always a verb.** A row of pills to choose from is a picker instead: the slot shows the choices belong together, and the thumb shows which one is on.

## The picker

`SetPick(x0, y, pitch, n, h, sel, hot, pu)` draws the slot and the thumb; the page draws each word and keeps each choice's zone and rule. `sel` is the chosen index
itself (a fact, not a spring): the thumb's leading edge goes there in 90 ms and its trailing edge in 280 ms, so it stretches, flattens and gathers, as a slider's knob does.
**Every picker ends at the card's right edge** (`spx + 424`, where switches and values end): its first choice is at `424 - (n - 0.5) * pitch`, so a picker of two
and a picker of four line up on the right, never on a column partway across. When the number of choices is only known at runtime (monitors, refresh rates), work
that out from the count (`let k_n = …`, then `424 - (k_n - 0.5) * pitch`). The one exception is a picker that shares its row with that row's own switch: it ends before the switch.
A grid adds `nr, rp, row`. `on` 0 hides the thumb when nothing is chosen. Under each word, a box at `7% * zone.hover` is the only per-choice drawing.

Choices made in a `repeat` cannot have their zones read from outside it: put a plain zone under the slot (`name_sl`), before the repeat, and pass its `.hover` as `hot`.

## The page

- **Across the page, use `pw`; down it, `pu`.** `pw` is `pu * 1.25`: x offsets from `spx`, card and slider widths, a picker's pitch and a repeat's step, and text wrap widths are on `pw`;
  heights, y offsets, type, corners, round things and small fixed controls (switches, short pills, icons) stay on `pu`. So the numbers below read the same on both.
  Pills side by side keep their gap: place the right one on `pw` and the others from it on `pu` (`spx + 392 * pw - 70 * pu`), or they drift apart.
- Cards are 438 wide, corner 14, with a hairline edge (`stroke: 1 * pu`, ink at `hair`, after the veil box), on `spx + 219`; content starts at `spx + 14` and controls end at `spx + 424`.
- **14 inside every card, on all four sides.** The first row's label sits at the card's top + 28, and the last row's bottom (a hint's descenders, a pill's edge)
  at 14 above the card's bottom, as the content is 14 in from either side. Nothing touches or crowds an edge.
- **40 from one row to the next, whatever the row holds**, a hint included: the same rhythm in every card, whether a row explains itself or not.
  The hint sits at `ty + 18`, so a row with one is 44 tall and a plain one 28; the rest is air, and it is what the next row's label needs above it.
  A hint that wraps to two lines makes its row taller, never the rhythm shorter. Measure, do not guess: the rows of a card read evenly only when every
  step in it is the same.
- **8 units between cards**, always: the bottom of one card to the top of the next. A loose caption or hint between two cards keeps 8 above and 8 below its line box. A page's length (`xx.h` in vitreus.plm) follows its last card.
- A page opens with what it is: a title card (19 / 700), a one-line hint, and the page's master switch when it has one.
- **A section's name sits above its card, never inside it**: small caps (16 / 700, faint) at `spx + 14`, its middle 13 above the card's top, with 17 from the
  card above's bottom to that middle (so 30 between the two cards). Every section on a page is named the same way, or none is.

## A page taller than the panel

A page that scrolls (its `xx.h` is more than `set.h`) gets both of these, at the end of the page's group so they draw over it. Copy them from `pages/display.plm`
or `pages/pleamar_wm.plm`, with the page's own prefix; there is no component for them.

- **The thumb**: a 3-wide track at `spx + 442` as tall as the view, and a thumb on it as tall as the view is of the page. Pressing or dragging it (`xx_bar_hit`, 14 wide) takes the page there.
- **The "More" cue**: while there is more below, the page's foot fades into the panel (16 strips of `deep` over the last 56) and a pill bobs there:
  76 × 26, corner 13, "More" (16.5 / 700, Space Grotesk) after a double chevron, in mint. Its strength is
  `clamp((xx.h - set.h - xx.sc) / 24, 0, 1)`, so it fades out over the last 24 of the scroll. Pressing it (`xx_cue_hit`, `label: "More"`) scrolls 342 down.
  Anything that opens over the page's foot (a list, a menu) hides the cue while it is open.

## Leaders and what can be pressed

- **A setting's name is joined to its control by a dotted leader** (`PLeader`): pencil dots from the end of the name to the control's edge, on the name's line,
  faint at rest and in the accent while the pointer is on the control. The name carries `measure: ldr_…` (declared just before it) and so must not sit in a
  fixed-width box (`width:`), or the dots start where the box ends. The leader is left out by itself when the gap is short; a section's heading never gets one.
  A name with a hint under it keeps its leader on the **control's** line, from the end of the name: the hint sits on the line below and never moves the dots (they start after `ldr_….width`, as in any row).
- **Every slider is one row**: its name on the left, the track in the middle (`spx + 122`, 250 long, 12 thick) and its value right-aligned at `spx + 424`, all on the name's line.
  A hint goes on its own line under the row (22 below it), never between the name and the track; labels under the track's ends (6500 K / 2500 K) sit there too.
- **A setting that cannot apply stays in place, dimmed, never hidden**: Speed under a spring curve is still drawn (35 %) and
  reads as off, so the card keeps its shape and the row is found where it was.
- **Only the control can be pressed**, never the whole row: a switch's zone is the switch (`at: rx - 19 * cu, cy; size: 44 * cu, 28 * cu`), with a `label:` naming the
  setting, since no words are inside it any more.

## The words

| | Size | Weight | Colour |
|---|---|---|---|
| Card title | 19 | 700 | ink |
| Row label | 17 | 600 | ink |
| Hint under a label | 13.5 | – | faint |
| Section caps | 16 | 700 | faint |
| A slider's value | 19.5 | 700 | mint, right-aligned at `spx + 424` |
| A word in a picker | 14 to 15.5 | 600–700 | ink, mint when chosen |

A label says what the setting is, in two or three words. The hint says what changes, in one line; leave it out when the label is enough.

## Sliders

Every slider sits on its label's line, between the label and the value (see *Leaders and what can be pressed*); a hint goes under the row.
