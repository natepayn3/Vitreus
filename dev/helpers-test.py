#!/usr/bin/env python3
"""Checks for small helpers that once got something wrong, each run as it is, in throwaway folders. Run: python3 dev/helpers-test.py

  view/integrate.sh     View becomes the default on a system with no mimeapps.list yet
  bin/vitreus-umbriel   the include goes into `files = [...]` whatever way its commas are, and comes out again
  logic/clipboard.luau  "Tidy JSON" changes the blanks and nothing else
  vitreus.luau          the launcher's units read a comma after a nought as the decimal point
  view/pics.py          a camera's JPEG with a second picture in it (MPO) keeps its quality when cropped
  bin/vitreus-feedfetch, bin/vitreus-lyrics   titles"""
import importlib.machinery
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import tomllib

ROOT = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
LUA = next((l for l in ("luajit", "lua", "lua5.4", "lua5.1") if shutil.which(l)), None)
sys.dont_write_bytecode = True
bad = 0


def ok(cond, what, got=""):
    global bad
    print(("ok   · " if cond else "FAIL · ") + what + ("" if cond else " · got %r" % (got,)))
    bad += not cond


def read(p):
    with open(os.path.join(ROOT, p), encoding="utf-8") as f:
        return f.read()


def load(name, path):
    ld = importlib.machinery.SourceFileLoader(name, os.path.join(ROOT, path))
    m = importlib.util.module_from_spec(importlib.util.spec_from_loader(name, ld))
    ld.exec_module(m)
    return m


def lua(code, *args):
    r = subprocess.run([LUA, "-", *args], input=code, capture_output=True, text=True)
    return r.stdout if r.returncode == 0 else r.stderr


def script(path, text):
    with open(path, "w") as f:
        f.write("#!/bin/sh\n" + text + "\n")
    os.chmod(path, 0o755)


with tempfile.TemporaryDirectory() as T:
    # ── View as the default, with no mimeapps.list ──
    home, bins, said = T + "/home", T + "/bin", T + "/said"
    os.makedirs(home)
    os.makedirs(bins)
    script(bins + "/xdg-mime", '[ "$1" = default ] && echo "$3" >> "%s"; exit 0' % said)
    for p in ("update-desktop-database", "gtk-update-icon-cache"):
        script(bins + "/" + p, "exit 0")
    env = {"HOME": home, "PATH": bins + ":" + os.environ["PATH"]}
    r = subprocess.run(["sh", ROOT + "/view/integrate.sh", "--set"], env=env, capture_output=True, text=True)
    kinds = open(said).read().split() if os.path.exists(said) else []
    ok(r.returncode == 0 and "image/png" in kinds and "application/pdf" not in kinds, "view/integrate.sh --set with no mimeapps.list", (r.returncode, r.stderr, kinds[:3]))

    # ── the include in Umbriel's config ──
    script(bins + "/umbriel", "exit 0")
    d = home + "/.config/umbriel"
    os.makedirs(d)
    for name, text, want in (
        ("a comma after the last", '[include]\nfiles = [\n  "a.toml",\n  "b.toml",\n]\n[x]\ny = 1\n', ["a.toml", "b.toml"]),
        ("no comma after the last", '[include]\nfiles = [\n  "a.toml",\n  "b.toml"\n]\n', ["a.toml", "b.toml"]),
        ("a comment after the last", '[include]\nfiles = [\n  "a.toml",\n  "b.toml" # mine, ] too\n  # "c.toml"\n]\n', ["a.toml", "b.toml"]),
        ("one line", '[include]\nfiles = ["a.toml"]\n', ["a.toml"]),
        ("one line, a comma at its end", '[include]\nfiles = ["a.toml", "b.toml",]  # [x]\n', ["a.toml", "b.toml"]),
        ("the bracket on the last entry's line", '[include]\nfiles = ["a.toml",\n  "b].toml"]\n', ["a.toml", "b].toml"]),
        ("empty", '[include]\nfiles = []\n', []),
        ("empty, on two lines", '[include]\nfiles = [\n]\n', []),
        ("no include", '[x]\ny = 1\n', None),
    ):
        shutil.rmtree(d)
        os.makedirs(d)
        with open(d + "/config.toml", "w") as f:
            f.write(text)
        r = subprocess.run(["sh", ROOT + "/bin/vitreus-umbriel", "set", "blur.passes", "3"], env=env, capture_output=True, text=True)
        now = open(d + "/config.toml").read()
        try:
            got = tomllib.loads(now)["include"]["files"]
        except (tomllib.TOMLDecodeError, KeyError) as e:
            got = "%s in %s" % (e, now)
        ok(r.returncode == 0 and got == (want or []) + ["configs/vitreus.toml"], "umbriel: " + name, (r.stderr, got))
        subprocess.run(["sh", ROOT + "/bin/vitreus-umbriel", "drop"], env=env, capture_output=True)
        try:
            got = tomllib.loads(open(d + "/config.toml").read()).get("include", {}).get("files", [])
        except tomllib.TOMLDecodeError as e:
            got = str(e)
        ok(got == (want or []), "umbriel: %s, taken out again" % name, got)

    # ── a fresh install, no config.toml: the system file is included by path (before ours) and never copied ──
    def umb(h, *args, xdg=None):
        e = dict(env, HOME=h)
        if xdg is not None:
            e["XDG_CONFIG_DIRS"] = xdg
        return subprocess.run(["sh", ROOT + "/bin/vitreus-umbriel", *args], env=e, capture_output=True, text=True)

    def toml_at(p):
        try:
            return tomllib.loads(open(p, encoding="utf-8").read())
        except (OSError, tomllib.TOMLDecodeError) as e:
            return {"_bad": str(e)}

    sysd = T + "/sysdir"
    os.makedirs(sysd + "/umbriel")
    with open(sysd + "/umbriel/config.toml", "w") as f:
        f.write('[appearance.blur]\nradius = 3\n')
    fresh = T + "/fresh"
    os.makedirs(fresh)
    r = umb(fresh, "set", "appearance.blur.radius", "8", xdg=sysd)
    main = fresh + "/.config/umbriel/config.toml"
    got = toml_at(main)
    ok(r.returncode == 0 and got.get("include", {}).get("files") == [sysd + "/umbriel/config.toml", "configs/vitreus.toml"]
       and got.get("appearance", {}).get("blur", {}).get("radius") is None,
       "umbriel: no config.toml starts with the system file included by path, ours after it", (r.returncode, r.stderr, got))
    r = umb(fresh, "drop", xdg=sysd)
    ok(r.returncode == 0 and not os.path.exists(main), "umbriel: drop takes a started config.toml away again", (r.returncode, r.stderr))

    # a system file (or one it includes) with [drm]: the main file must declare [drm] too
    sysd2 = T + "/sysdrm"
    os.makedirs(sysd2 + "/umbriel")
    os.makedirs(sysd2 + "/extra")
    with open(sysd2 + "/extra/gpu.toml", "w") as f:
        f.write("[drm]\nignored_devices = []\n")
    with open(sysd2 + "/umbriel/config.toml", "w") as f:
        f.write('[include]\nfiles = ["../extra/gpu.toml"]\n')
    fresh2 = T + "/fresh2"
    os.makedirs(fresh2)
    r = umb(fresh2, "set", "blur.passes", "3", xdg=sysd2)
    got = toml_at(fresh2 + "/.config/umbriel/config.toml")
    ok(r.returncode == 0 and "drm" in got, "umbriel: [drm] declared in the main file when an include has it", (r.returncode, r.stderr, got))

    # ── a value config.toml itself writes beats the kept file: set says so with exit 3 and writes nothing ──
    c3 = T + "/c3"
    os.makedirs(c3 + "/.config/umbriel")
    with open(c3 + "/.config/umbriel/config.toml", "w") as f:
        f.write('[output."DP-1"]\nworkspaces = 7\n\n[output.HDMI-A-1]\nmin_workspaces = 3\n')
    ours3 = c3 + "/.config/umbriel/configs/vitreus.toml"
    for key, val, want, why in (
        ('output."DP-1".workspaces', '"dynamic"', 3, "another value"),
        ('output."DP-1".workspaces', "7", 0, "the same value"),
        ('output.HDMI-A-1.min_workspaces', "5", 3, "a key under a bare section"),
        ('output."DP-1".min_workspaces', "5", 3, "a fixed count for that monitor"),
        ('output."DP-2".min_workspaces', "5", 0, "a key it does not write"),
    ):
        r = umb(c3, "set", key, val)
        kept = open(ours3, encoding="utf-8").read() if os.path.exists(ours3) else ""
        ok(r.returncode == want and (want != 3 or (key + " = ") not in kept),
           "umbriel: set %s = %s when config.toml has %s" % (key, val, why), (r.returncode, r.stderr, kept[-120:]))

    r = umb(c3, "own", 'output."DP-1".workspaces', 'output."HDMI-A-1".min_workspaces', 'output."DP-2".min_workspaces')
    ok(r.returncode == 0 and r.stdout == 'output."DP-1".workspaces=7\noutput."HDMI-A-1".min_workspaces=3\noutput."DP-2".min_workspaces=\n',
       "umbriel: own says what config.toml itself writes", (r.returncode, r.stdout, r.stderr))

    # ── the clipboard's Tidy JSON, and the launcher's units ──
    if LUA:
        s = read("logic/clipboard.luau")
        fn = s[s.index("    local function pretty(t)"):s.index('    on("clip_menu_open"')]
        for t in ('{"name":"x","email":null,"scores":[1,null,3],"id":1234567890123456789,"list":[null,2]}', '{"z":1,"a":{ },"e":[ ],"n":[[],[{}]],"f":1.50e+10}',
                  '"just, a: string"', '[true,false,null]', '{"s":"a \\"q\\" {[,:]} \\\\","t":"é ñ 日本"}', "[]", ' [1 , 2]\n'):
            out = lua(fn + "\nio.write(pretty(arg[1]))", t)
            flat = lambda x: json.loads(x, object_pairs_hook=lambda p: ("obj", p), parse_int=str, parse_float=str)
            try:
                same = flat(out) == flat(t)
            except ValueError:
                same = False
            ok(same and lua(fn + "\nio.write(pretty(arg[1]))", out) == out, "tidy JSON keeps all of " + t.strip()[:40], out)
        ok(lua(fn + "\nio.write(pretty(arg[1]))", '{"a":[1,{}],"b":null}') == '{\n  "a": [\n    1,\n    {}\n  ],\n  "b": null\n}', "tidy JSON's layout")
        s = read("vitreus.luau")
        line = next(l for l in s.splitlines() if 's = s:gsub("(%d+),(%d+)"' in l)
        for q, want in (("0,125 kg", "0.125 kg"), ("0,5 kg", "0.5 kg"), ("2,5 km", "2.5 km"), ("1,500 m", "1500 m"), ("10,125 m", "10125 m"), ("-0,750 l", "-0.750 l")):
            got = lua("local s = arg[1]\n" + line + "\nio.write(s)", q)
            ok(got == want, "units: %s is %s" % (q, want), got)
    else:
        print("skip · no lua here: Tidy JSON and the units")

    # ── a cropped MPO ──
    try:
        from PIL import Image
    except ImportError:
        Image = None
        print("skip · no Pillow here: the cropped camera picture")
    if Image:
        im = Image.effect_noise((320, 240), 60).convert("RGB")
        im.save(T + "/a.jpg", "MPO", save_all=True, append_images=[im.resize((80, 60))], quality=95)
        src = Image.open(T + "/a.jpg")
        kind, was = src.format, src.quantization
        pics = load("pics", "view/pics.py")
        pics.write(T + "/a.jpg", T + "/b.jpg", (16, 16, 160, 120), 0)
        out = Image.open(T + "/b.jpg")
        ok(kind == "MPO" and out.quantization == was and out.size == (160, 120), "a cropped MPO is kept as fine as it was", (kind, out.size, out.quantization == was))

# ── titles ──
feed = load("feed", "bin/vitreus-feedfetch")
got = feed.clean_html("<b>Google&#8217;s</b> new phone &#8212; it&#039;s here &amp; now&nbsp;&hellip; 1 &lt; 2")
ok(got == "Google\u2019s new phone \u2014 it's here & now \u2026 1 < 2", "a feed's title, its codes read", got)
ly = load("lyrics", "bin/vitreus-lyrics")
for artist, title, want in (
    ("A", "Left Behind", [("A", "Left Behind")]),
    ("A", "Drift Away", [("A", "Drift Away")]),
    ("A", "Song (Birthday)", [("A", "Song (Birthday)")]),
    ("A", "Song ft. B", [("A", "Song ft. B"), ("A", "Song")]),
    ("A", "Song (feat. B)", [("A", "Song (feat. B)"), ("A", "Song")]),
    ("A", "Song [Official Music Video]", [("A", "Song")]),
    ("A", "Song (2011 Remastered) (HD)", [("A", "Song")]),
    ("Roxy Music", "Avalon", [("Roxy Music", "Avalon"), ("Roxy", "Avalon")]),
    ("SomebodyVEVO", "Song", [("Somebody", "Song")]),
    ("Somebody - Topic", "Song", [("Somebody", "Song")]),
):
    got = ly.candidates(artist, title)
    ok(got == want, "lyrics: %s, %s" % (artist, title), got)

print("FAIL" if bad else "PASS")
sys.exit(bool(bad))
