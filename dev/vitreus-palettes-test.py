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

if failures > 0:
    print("%d failure(s)" % failures)
    sys.exit(1)
print("vitreus-palettes: all checks passed")
