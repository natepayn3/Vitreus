#!/usr/bin/env python3
"""dev/language-test.py — the language plumbing (odd/tasks/vitreus-i18n.md T1: S1, S2, S8, S11).

Fast: reads the files and runs `pleamar --check`. Needs no display. Exits 0 when all holds.
"""
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ok = True


def check(cond, msg):
    global ok
    print(("ok   · " if cond else "FAIL · ") + msg)
    ok = ok and cond


def read(p):
    with open(os.path.join(ROOT, p), encoding="utf-8") as f:
        return f.read()


scene, logic, cat = read("vitreus.plm"), read("logic/language.luau"), read("lang/es/ui.plm")

check(re.search(r'^import "lang/es/ui\.plm"$', scene, re.M) is not None,
      "S1: vitreus.plm imports lang/es/ui.plm")
check(re.search(r'^\s*fact locale\b', scene, re.M) is None,
      "S1: vitreus.plm declares no fact named locale")
check(re.search(r'^\s*fact language: system \| english \| spanish = system$', scene, re.M) is not None,
      "S8: fact language: system | english | spanish = system")
for lang, code in (("english", "en"), ("spanish", "es")):
    check(re.search(r'%s\s*=\s*"%s"' % (lang, code), logic) is not None, "S8: %s -> %s" % (lang, code))
check('"LC_ALL", "LC_MESSAGES", "LANG"' in logic,
      "S8: system reads LC_ALL, LC_MESSAGES, LANG in that order")
check('"language.json"' in logic, "S8: the choice is kept in language.json")
check('"env"' in scene and re.search(r'services:[^\n]*"env"', scene) is not None,
      "S8: the env service is asked for under services:")
check("lang_hooks = hooks" in logic, "S11: the global lang_hooks is the module's own table")
h = re.search(r'on\("fact:language".*?\n\s*end\)', logic, re.S)
check(h is not None and "run_hooks()" in h.group(0) and "speak()" in h.group(0),
      "S11: speak and the hooks run on every language change")


def all_plm():
    """Every scene and page of the tree, joined: a key may be written in any of them."""
    out = []
    for dp, dn, fn in os.walk(ROOT):
        if ".git" in dp or "/dev/" in dp:
            continue
        out += [read(os.path.join(dp, f)) for f in fn if f.endswith(".plm")]
    return "\n".join(out)


everywhere = all_plm()


def slots(s):
    return sorted(re.findall(r'\{([^}]+)\}', s))


for key, val in re.findall(r'"([^"]+)"\s*=\s*"([^"]*)"', cat):
    check(slots(key) == slots(val), "S2: %r keeps its slots %s" % (key, slots(key)))
    check('"%s"' % key in everywhere, "S2: the key %r is written as is in a scene or page" % key)

r = subprocess.run(["pleamar", "--check", "vitreus.plm"], cwd=ROOT, capture_output=True, text=True)
check(r.returncode == 0, "S1: pleamar --check exits 0")
bad = [l for l in r.stdout.splitlines() if l.startswith(("error", "warn"))]
check(not bad, "S1: pleamar --check reports no error or warning (%d)" % len(bad))

sys.exit(0 if ok else 1)
