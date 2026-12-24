#!/usr/bin/env python3
"""Checks for bin/vitreus-xfer (downloads paused for long) and bin/vitreus-calsync (events every few weeks). Run: python3 dev/xfer-calsync-test.py
Everything happens in a throwaway folder, with the clock given; only the last check runs the real program, on that folder."""
import json, os, subprocess, sys, tempfile, time
from datetime import date
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader

sys.dont_write_bytecode = True
BIN = os.path.join(os.path.dirname(os.path.realpath(__file__)), "..", "bin")
bad = 0


def load(name):
    l = SourceFileLoader(name.replace("-", "_"), os.path.join(BIN, name))
    m = module_from_spec(spec_from_loader(l.name, l))
    l.exec_module(m)
    return m


def check(what, got, want):
    global bad
    print(("ok   · " if got == want else "FAIL · ") + what + ("" if got == want else f"\n         got  {got}\n         want {want}"))
    bad += got != want


cal = load("vitreus-calsync")


def dates(start, rule):
    return [d.isoformat()[5:] for d in cal.expand(start, cal.parse_rule(rule), None, start, date(start.year + 1, 12, 31))]


# the two examples of the standard itself (RFC 5545, 3.8.5.3), which differ only in WKST
check("every second week, weeks from Monday", dates(date(1997, 8, 5), "FREQ=WEEKLY;INTERVAL=2;COUNT=4;BYDAY=TU,SU;WKST=MO"), ["08-05", "08-10", "08-19", "08-24"])
check("every second week, weeks from Sunday", dates(date(1997, 8, 5), "FREQ=WEEKLY;INTERVAL=2;COUNT=4;BYDAY=TU,SU;WKST=SU"), ["08-05", "08-17", "08-19", "08-31"])
check("no WKST is Monday", dates(date(1997, 8, 5), "FREQ=WEEKLY;INTERVAL=2;COUNT=4;BYDAY=TU,SU"), ["08-05", "08-10", "08-19", "08-24"])
check("Sunday and Monday, weeks from Sunday", dates(date(2026, 12, 6), "FREQ=WEEKLY;WKST=SU;INTERVAL=2;COUNT=4;BYDAY=SU,MO"), ["12-06", "12-07", "12-20", "12-21"])
check("every week is the same whichever day it begins on", dates(date(2026, 12, 6), "FREQ=WEEKLY;COUNT=4;BYDAY=SU,MO;WKST=SU"), ["12-06", "12-07", "12-13", "12-14"])

x = load("vitreus-xfer")
x.browser_total = lambda *a: (5000, "https://example.org/f")
with tempfile.TemporaryDirectory() as t:
    part, t0 = os.path.join(t, "film.mkv.part"), 1_000_000

    def write(n, at):
        with open(part, "ab") as f:
            f.write(b"x" * n)
        os.utime(part, (at, at))

    dl = x.Downloads(t)

    def at(s):
        dl.tick(t0 + s)
        return [(r["name"], r["state"], r["got"]) for r in dl.rows(t0 + s)]
    write(100, t0); at(0)
    write(100, t0 + 2); check("growing", at(2), [("film.mkv", "run", 200)])
    check("not written to for a while: paused", at(60), [("film.mkv", "paused", 200)])
    time.sleep(0.2)
    check("for more than ten minutes: put by, not failed", at(700), [])
    check("and still not, later", at(5000), [])
    write(100, t0 + 6000)
    check("written to again: back, where it was", at(6000), [("film.mkv", "run", 300)])
    check("with what was known of it", [(r["total"], r["src"]) for r in dl.rows(t0 + 6000)], [(5000, "example.org")])
    os.rename(part, os.path.join(t, "film.mkv")); check("finished", at(6002), [("film.mkv", "done", 300)])
    os.remove(os.path.join(t, "film.mkv")); dl = x.Downloads(t); write(100, t0); at(0); write(100, t0 + 2); at(2); os.remove(part)
    check("taken away while it was going: failed, as before", [r[1] for r in at(4)], ["failed"])
    dl = x.Downloads(t); write(100, t0); at(0); at(700); os.remove(part); check("taken away while put by: no word", at(800), [])

with tempfile.TemporaryDirectory() as t:
    os.mkdir(os.path.join(t, "Downloads")); part = os.path.join(t, "Downloads", "old.iso.part")
    open(part, "wb").write(b"x" * 100); os.utime(part, (time.time() - 700,) * 2)
    open(os.path.join(t, "user-dirs.dirs"), "w").write('XDG_DOWNLOAD_DIR="%s/Downloads"\n' % t)
    env = {**os.environ, "HOME": t, "XDG_CONFIG_HOME": t, "XDG_DOWNLOAD_DIR": t + "/Downloads"}
    p = subprocess.Popen([sys.executable, os.path.join(BIN, "vitreus-xfer")], env=env, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    time.sleep(1.5)
    for _ in range(4):
        with open(part, "ab") as f:
            f.write(b"x" * 100)
        time.sleep(0.6)
    p.terminate()
    names = {r["name"] for l in p.communicate()[0].splitlines() for r in json.loads(l)["rows"] if r["kind"] == "dl"}
    check("the program itself sees a long paused download go on", names, {"old.iso"})

print("FAIL" if bad else "PASS")
sys.exit(1 if bad else 0)
