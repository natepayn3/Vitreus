#!/usr/bin/env python3
"""dev/language-test.py — the languages of the shell, checked from outside.

Fast: reads the files and runs `pleamar --check`. Needs no display. Exits 0 when all holds.

  - a language is a folder, lang/<code>/, and no scene names one: each scene imports its list (lang/<scene>.plm);
  - the lists are what `dev/i18n.py imports` would write now (a folder added without running it is caught here);
  - there is nothing to choose: no `fact language`, no `fact locale`, no `env` service asked for;
  - every row keeps its slots, in every language;
  - the shell and every separate scene compile, with no error or warning.
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LANG = os.path.join(ROOT, "lang")
ok = True


def check(cond, msg, quiet=False):
    global ok
    if not cond or not quiet:
        print(("ok   · " if cond else "FAIL · ") + msg)
    ok = ok and cond


def read(p):
    with open(os.path.join(ROOT, p), encoding="utf-8") as f:
        return f.read()


codes = sorted(d for d in os.listdir(LANG) if os.path.isdir(os.path.join(LANG, d)))
check(len(codes) > 0, "there is a language folder in lang/ (%s)" % ", ".join(codes))

# The lists are current: `imports` writes nothing when they are.
r = subprocess.run([sys.executable, os.path.join(ROOT, "dev", "i18n.py"), "imports"], capture_output=True, text=True)
check(r.returncode == 0 and "0 list(s) written" in r.stdout, "the lists in lang/ are what `dev/i18n.py imports` writes (it wrote nothing)")

# Each scene imports its list, and names no language itself.
lists = sorted(f[:-4] for f in os.listdir(LANG) if f.endswith(".plm"))
for scene in lists:
    path = "vitreus.plm" if scene == "vitreus" else "%s/%s.plm" % (scene, scene)
    want = 'import "lang/vitreus.plm"' if scene == "vitreus" else 'import "../lang/%s.plm"' % scene
    text = read(path)
    check(want in text, "%s imports its list (%s)" % (path, want))
    check(re.search(r'import "[^"]*lang/[a-z_]+/', text) is None, "%s names no language's folder" % path)
    check(re.search(r'^\s*translations\s+\w+\s*\{', text, re.M) is None, "%s carries no table of its own" % path)

scene = read("vitreus.plm")
check(re.search(r'^\s*fact (locale|language)\b', scene, re.M) is None, "vitreus.plm declares no fact named locale or language")
check(re.search(r'services:[^\n]*"env"', scene) is None, "the env service is not asked for")
logic = read("logic/language.luau")
check("lang_hooks = hooks" in logic, "the global lang_hooks is the module's own table")
check('on("fact:locale"' in logic, "the writers run when locale changes")

# Every row of every language keeps its slots.
rows = 0
for code in codes:
    for f in sorted(os.listdir(os.path.join(LANG, code))):
        if not f.endswith(".plm"):
            continue
        for key, val in re.findall(r'^\s*"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*$', read("lang/%s/%s" % (code, f)), re.M):
            rows += 1
            slots = lambda s: sorted(re.findall(r'\{([^}]+)\}', s))
            check(slots(key) == slots(val), "lang/%s/%s: %r keeps its slots %s" % (code, f, key, slots(key)), quiet=True)
check(rows > 0, "%d rows read, each with the slots of its key" % rows)

for scene in lists:
    path = "vitreus.plm" if scene == "vitreus" else "%s/%s.plm" % (scene, scene)
    r = subprocess.run(["pleamar", "--check", path], cwd=ROOT, capture_output=True, text=True)
    bad = [l for l in (r.stdout + r.stderr).splitlines() if l.startswith(("error", "warn"))]
    check(r.returncode == 0 and not bad, "pleamar --check %s" % path)

sys.exit(0 if ok else 1)
