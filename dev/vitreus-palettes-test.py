#!/usr/bin/env python3
"""Checks for bin/vitreus-palettes. Run: python3 dev/vitreus-palettes-test.py

The palette files are the only input the shell's palette list has, so what the loader does with a
wrong one matters: it must name it and keep going, and it must not let a person's file be lost
behind a shipped one of the same name."""
import json, os, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.realpath(__file__))
BIN = os.path.join(HERE, "..", "bin", "vitreus-palettes")

ELEVEN = """ink     = "#cdd6f4"
faint   = "#a6adc8"
mint    = "#74c7ec"
mintlo  = "#47b5e6"
minthi  = "#bce4f6"
onmint  = "#1e1e2e"
tint    = "#1e1e2e"
panel   = "#313244"
deep    = "#89b4fa"
off     = "#6c7086"
alert   = "#f38ba8"
"""


def luminance(hex_colour):
    def channel(i):
        c = int(hex_colour[i:i + 2], 16) / 255
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return 0.2126 * channel(1) + 0.7152 * channel(3) + 0.0722 * channel(5)


def contrast(a, b):
    la, lb = luminance(a), luminance(b)
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)

failures = 0


def eq(what, got, want):
    global failures
    if got != want:
        failures += 1
        print("FAIL %s\n  got  %r\n  want %r" % (what, got, want))


def run(files):
    """Runs the loader with a throwaway home; `files` are the person's own palettes."""
    home = tempfile.mkdtemp()
    folder = os.path.join(home, ".config", "pleamar", "vitreus-palettes")
    os.makedirs(folder)
    for name, body in files.items():
        with open(os.path.join(folder, name), "w") as f:
            f.write(body)
    out = os.path.join(home, "out")
    os.makedirs(out)
    env = dict(os.environ, HOME=home)
    done = subprocess.run([BIN, out], env=env, capture_output=True, text=True)
    eq("the loader exits well with a person's folder", done.returncode, 0)
    with open(os.path.join(out, "palettes.json")) as f:
        got = json.load(f)
    shutil.rmtree(home)
    return got


def palette(name="Mine", extra="", terminal=""):
    body = 'name = "%s"\n\n[palette]\n%s' % (name, ELEVEN)
    body += extra
    body += terminal
    return body


# The shipped ones are there, with their credit.
plain = run({})
ids = [p["id"] for p in plain["palettes"]]
eq("the shipped Catppuccin is read", "catppuccin-mocha" in ids, True)
eq("nothing is wrong with the shipped set", plain["errors"], [])
cat = [p for p in plain["palettes"] if p["id"] == "catppuccin-mocha"][0]
eq("its credit is kept", cat["credit"]["from"], "Catppuccin")
eq("its licence is kept", cat["credit"]["licence"], "MIT")
eq("its group is kept", cat["group"], "common")

# A person's own file is read, and shown as theirs.
mine = run({"la-mia.toml": palette("La mía")})
own = [p for p in mine["palettes"] if p["id"] == "la-mia"]
eq("a person's palette is read", len(own), 1)
eq("and it is not a shipped one", own[0]["builtin"], False)
eq("and it has no group (Yours)", own[0]["group"], None)

# A file named like a shipped one replaces it, instead of being dropped.
shadow = run({"catppuccin-mocha.toml": palette("Mi Catppuccin")})
cat = [p for p in shadow["palettes"] if p["id"] == "catppuccin-mocha"]
eq("the person's file is the one kept", len(cat), 1)
eq("and it is theirs", cat[0]["name"], "Mi Catppuccin")

# A palette missing one of the eleven is left out, and said.
short = run({"corta.toml": 'name = "Corta"\n\n[palette]\nink = "#cdd6f4"\n'})
eq("a short palette is left out", [p["id"] for p in short["palettes"] if p["id"] == "corta"], [])
eq("and it is named", "corta.toml" in short["errors"][0], True)
eq("and the missing ones are listed", "faint" in short["errors"][0], True)

# A colour name the engine does not know is a typo: said, not stored and ignored.
typo = run({"tipo.toml": palette(extra='surface_container_hig = "#123456"\n')})
eq("a typo is left out", [p["id"] for p in typo["palettes"] if p["id"] == "tipo"], [])
eq("and the name is said", "surface_container_hig" in typo["errors"][0], True)

# A wider set is kept exactly as it comes.
wide = run({"ancha.toml": palette(extra='surface_container_high = "#45475a"\n')})
p = [q for q in wide["palettes"] if q["id"] == "ancha"]
eq("a wider palette is read", len(p), 1)
eq("with its extra colour", p[0]["palette"].get("surface_container_high"), "#45475a")

# The terminal's own colours are checked too: a bad one costs the palette, not the list.
bad = run({"mala.toml": palette(terminal='\n[palette.terminal.normal]\nred = "no-es-un-color"\n')})
eq("a bad terminal colour is left out", [p["id"] for p in bad["palettes"] if p["id"] == "mala"], [])
eq("and it is named", "no-es-un-color" in bad["errors"][0], True)
eq("and the shipped ones survive", "catppuccin-mocha" in [p["id"] for p in bad["palettes"]], True)

# The terminal's colours come through in the shape the add-on reads.
term = run({"termi.toml": palette(terminal='\n[palette.terminal.normal]\ngreen = "#a6e3a1"\n')})
p = [q for q in term["palettes"] if q["id"] == "termi"]
eq("the terminal block is kept", p[0]["palette"]["terminal"]["normal"]["green"], "#a6e3a1")

# ── what the review caught ────────────────────────────────────────────────────────────────────────────────
# The template ships with `group` left blank, and a copied one must not be thrown away for it.
blank = run({"copied.toml": 'name = "Copied"\ngroup = ""\n\n[palette]\n' + ELEVEN})
copied = [q for q in blank["palettes"] if q["id"] == "copied"]
eq("a blank template group is accepted", len(copied), 1)
if copied:
    eq("a blank template group means yours", copied[0]["group"], None)

# Text has to read on the cards too, and a mid grey card is the case one direction cannot fix.
mid = run({"mid.toml": palette("Mid").replace('panel   = "#313244"', 'panel   = "#777777"')})
got = [q for q in mid["palettes"] if q["id"] == "mid"]
eq("a mid-gray card is accepted", len(got), 1)
if got:
    # A paper and a card this close cannot both reach 4.5: what must hold is that the paper still does, and
    # that the card gets as close as the two grounds allow instead of the loader lying about it.
    for role in ("ink", "faint"):
        eq("%s on a mid-gray card is as close as it can be" % role,
           round(contrast(got[0]["palette"][role], "#777777"), 2) >= 4.45, True)
    eq("ink on the paper still reaches 4.5:1", round(contrast(got[0]["palette"]["ink"], "#1e1e2e"), 2) >= 4.5, True)

# ── every role the shell paints text with reads on the paper and on the cards ─────────────────────────────
# `alert` went unchecked: a warning painted on the cards is text like any other, and a warning nobody can
# read is worse than none. `mint` and `minthi` are text too, not just an accent to look at.
dull = run({"apagada.toml": palette("Apagada")
            .replace('mint    = "#74c7ec"', 'mint    = "#4a4b60"')
            .replace('minthi  = "#bce4f6"', 'minthi  = "#4a4b60"')
            .replace('alert   = "#f38ba8"', 'alert   = "#4a4b60"')})
got = [q for q in dull["palettes"] if q["id"] == "apagada"]
eq("a palette with everything too close to the cards is accepted", len(got), 1)
if got:
    for role in ("mint", "minthi", "alert"):
        for ground in ("tint", "panel"):
            eq("%s reads on %s" % (role, "the paper" if ground == "tint" else "the cards"),
               round(contrast(got[0]["palette"][role], got[0]["palette"][ground]), 2) >= 4.5, True)

# `onmint` is text on the accent, so it is measured on the accent after `mint` has moved, not before: a
# ratio reached against the old accent is a ratio against a colour that is no longer there.
accent = run({"acento.toml": palette("Acento")
              .replace('mint    = "#74c7ec"', 'mint    = "#50516b"')
              .replace('onmint  = "#1e1e2e"', 'onmint  = "#5a5b72"')})
got = [q for q in accent["palettes"] if q["id"] == "acento"]
eq("a palette with a moved accent is accepted", len(got), 1)
if got:
    eq("the accent did move", got[0]["palette"]["mint"] != "#50516b", True)
    eq("onmint reads on the final accent",
       round(contrast(got[0]["palette"]["onmint"], got[0]["palette"]["mint"]), 2) >= 4.5, True)

# Nothing moves in a palette that already read: the pass is a repair, never a house style.
fine = [q for q in run({"fina.toml": palette("Fina")})["palettes"] if q["id"] == "fina"]
eq("a palette that already read is read", len(fine), 1)
if fine:
    for role, want in (("ink", "#cdd6f4"), ("faint", "#a6adc8"), ("mint", "#74c7ec"), ("minthi", "#bce4f6"),
                       ("alert", "#f38ba8"), ("onmint", "#1e1e2e")):
        eq("%s of a palette that already read is left as it was" % role, fine[0]["palette"][role], want)

if failures > 0:
    print("%d failure(s)" % failures)
    sys.exit(1)
print("vitreus-palettes: all checks passed")
