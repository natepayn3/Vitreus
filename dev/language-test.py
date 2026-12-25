#!/usr/bin/env python3
"""dev/language-test.py — the languages of the shell, checked from outside.

Fast: reads the files and runs `pleamar --check`. Needs no display. Exits 0 when all holds.

  - a language is a folder, lang/<code>/, and no scene names one: each scene imports its list (lang/<scene>.plm);
  - the lists are what `dev/i18n.py imports` would write now (a folder added without running it is caught here);
  - there is nothing to choose: no `fact language`, no `fact locale`, no `env` service asked for;
  - the one override (the data folder's `language` file) is read by bin/vitreus-lang, and every launcher of a scene asks it;
  - every row keeps its slots, in every language;
  - the shell and every separate scene compile, with no error or warning.
"""
import os
import re
import shutil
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

# The override: bin/vitreus-lang answers with a locale the system has, or with nothing, and every launcher asks it.
import tempfile
with tempfile.TemporaryDirectory() as tmp:
    os.makedirs(os.path.join(tmp, "pleamar", "vitreus"))

    def lang(wrote, **session):
        p = os.path.join(tmp, "pleamar", "vitreus", "language")
        if wrote is None:
            if os.path.exists(p):
                os.remove(p)
        else:
            with open(p, "w", encoding="utf-8") as f:
                f.write(wrote + "\n")
        env = {k: v for k, v in os.environ.items() if k not in ("LC_ALL", "LC_MESSAGES", "LANG")}
        env.update(session, XDG_DATA_HOME=tmp)
        r = subprocess.run([os.path.join(ROOT, "bin", "vitreus-lang")], env=env, capture_output=True, text=True)
        return r.returncode, r.stdout.strip()

    have = subprocess.run(["locale", "-a"], capture_output=True, text=True).stdout.lower().split()
    other = codes[0]
    check(lang(None, LANG=other + "_XX.UTF-8") == (0, ""), "vitreus-lang: with no file, nothing (the session's language)")
    code, out = lang("en", LANG=other + "_XX.UTF-8")
    check(code == 0 and (out.lower().startswith("en_") or out == "C.UTF-8"), "vitreus-lang: `en` in a session in `%s` gives a locale for English (%s)" % (other, out))
    check(lang("en", LANG="en_US.UTF-8") == (0, ""), "vitreus-lang: the session's own language asks for nothing")
    check(lang("en", LANG=other + "_XX.UTF-8", LC_ALL=other + "_XX.UTF-8")[0] == 1, "vitreus-lang: LC_ALL set to another language is said, not overridden")
    code, out = lang(other, LANG="en_US.UTF-8")
    if any(l.startswith(other + "_") for l in have):
        check(code == 0 and out.lower().startswith(other + "_"), "vitreus-lang: `%s` in an English session gives one of its locales (%s)" % (other, out))
    else:
        check(code == 1 and out == "", "vitreus-lang: `%s` with none of its locales on this system is refused (nothing printed)" % other)
    check(lang("zz", LANG="en_US.UTF-8") == (1, ""), "vitreus-lang: a code with no folder in lang/ is refused")
    check(lang("$(id); x", LANG="en_US.UTF-8") == (1, ""), "vitreus-lang: what is not a code is refused")
for launcher in ("vitreus-keep", "vitreus-files", "vitreus-view", "vitreus-vetris", "vitreus-portal"):
    check("vitreus-lang" in read("bin/" + launcher), "bin/%s asks bin/vitreus-lang" % launcher)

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

# (the palettes are made when the shell first runs and are not in git: a fresh checkout is checked in a copy that has the default ones)
with tempfile.TemporaryDirectory() as tmp:
    where = ROOT
    if not all(os.path.exists(os.path.join(ROOT, p + ".plm")) for p in ("palette", "wm-palette")):
        where = os.path.join(tmp, "vitreus")
        shutil.copytree(ROOT, where, symlinks=True, ignore=shutil.ignore_patterns(".git", "screenshots", "target"))
        for p in ("palette", "wm-palette"):
            if not os.path.exists(os.path.join(where, p + ".plm")):
                shutil.copy(os.path.join(where, p + ".default.plm"), os.path.join(where, p + ".plm"))
    for scene in lists:
        path = "vitreus.plm" if scene == "vitreus" else "%s/%s.plm" % (scene, scene)
        r = subprocess.run(["pleamar", "--check", path], cwd=where, capture_output=True, text=True)
        bad = [l for l in (r.stdout + r.stderr).splitlines() if l.startswith(("error", "warn"))]
        check(r.returncode == 0 and not bad, "pleamar --check %s" % path)

sys.exit(0 if ok else 1)
