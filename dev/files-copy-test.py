#!/usr/bin/env python3
"""Checks for the copy and move of Files (files/files.luau), and for the archives it makes and opens. Run: python3 dev/files-copy-test.py

A USB stick (FAT, exFAT) takes "photo.jpg" and "Photo.jpg" for one file. Files compared names letter by letter, so the second
went over the first unasked, and Cancel or Undo then took away what had been there before.
The part of files.luau that copies is run as it is, by the `lua` of the system, with the real commands; no stick is needed: the
commands go through a stand-in that finds a file of the folder `usb` whatever the case of its letters."""
import os, shutil, subprocess, sys, tempfile, zipfile

HERE = os.path.dirname(os.path.realpath(__file__))
SRC = open(os.path.join(HERE, "..", "files", "files.luau"), encoding="utf-8").read()
LUA = next((l for l in ("luajit", "lua", "lua5.4", "lua5.1") if shutil.which(l)), None)
if not LUA:
    sys.exit("lua or luajit is needed for this test")


def part(a, b):
    i = SRC.index(a)
    return SRC[i:SRC.index(b, i)]


SHIM = '''#!%s
import os, sys
usb, real = os.environ["USB"], os.environ["REAL"]
def disk(a):
    if a.startswith(usb + "/"):
        at = usb
        for seg in a[len(usb) + 1:].split("/"):
            old = [n for n in (os.listdir(at) if os.path.isdir(at) else []) if n.lower() == seg.lower()]
            at = os.path.join(at, old[0] if old else seg)
        return at
    return a
cmd = os.path.basename(sys.argv[0])
os.execv(os.path.join(real, cmd), [cmd] + [disk(a) for a in sys.argv[1:]])
''' % sys.executable

# what the logic has around it: programs are run one after the other, and the question is answered with ANSWER
PRELUDE = r'''
F, s, fact, text, asked = {}, {}, {}, {}, 0
unpack = unpack or table.unpack
local function q(a) return "'" .. a:gsub("'", "'\\''") .. "'" end
local function sh(cmd, args)
    local l = { cmd }
    for _, a in ipairs(args) do l[#l + 1] = q(a) end
    local p = io.popen(table.concat(l, " ") .. " 2>&1; echo \"|$?\"")
    local out = p:read("*a"); p:close()
    local o, c = out:match("^(.*)|(%d+)\n$")
    return o, tonumber(c)
end
function run(cmd, args, cb) cb(sh(cmd, args)) end
-- (only the 700 ms of the progress card: the other waits are the progress being looked at, over and over)
function after(ms, fn) if ms == 700 then fn() end end
function F.job_text() end
function F.exec(job, cmd, args, cb)
    local o, c = sh(cmd, args)
    if job.cancel_at_copy and cmd == "cp" then job.cancel = true end
    cb(c == 0, o)
end
function F.conflict(_, _, _, cb) asked = asked + 1; cb(os.getenv("ANSWER"), false) end
'''
DRIVE = r'''
local job = { i = 1, names = {}, results = {}, errors = {}, st = {}, skipped = 0, failed = 0, spec = { src_info = {} },
    cancel_at_copy = os.getenv("CANCEL") == "1" }
s.job = job
for i = 2, #arg do job.spec.src_info[#job.spec.src_info + 1] = { path = arg[i], dir = os.getenv("DIR") == "1" } end
for i = 2, #arg do
    local ended = false
    if not job.cancel then
        TASK[arg[1]](job, { kind = arg[1], src = arg[i], into = os.getenv("USB") }, function() ended = true end)
        assert(ended, "the task did not end")
    end
end
if os.getenv("CARD") then print("card " .. tostring(fact["job.on"] == true)) end
print("asked " .. asked)
for _, e in ipairs(job.errors) do print("error " .. e) end
for _, r in ipairs(job.results) do print("undo " .. r.dst:match("[^/]+$")) end
'''
ARCHIVE = r'''
local dir, name = arg[2]:match("^(.*)/([^/]+)$")
local job = { i = 1, names = {}, results = {}, errors = {}, st = {}, failed = 0, spec = {} }
function picked_list() return { { path = arg[2], name = name, ik = 6 } } end
function F.pick(_, rows, cb) cb(rows[1]) end
function F.run_job(spec)
    local function step(i)
        if spec.tasks[i] then TASK[spec.tasks[i].kind](job, spec.tasks[i], function() step(i + 1) end) end
    end
    if os.getenv("CANCEL") == "1" then job.cancel = true end
    step(1)
end
F[arg[1]]()
for _, e in ipairs(job.errors) do print("error " .. e) end
for _, r in ipairs(job.results) do print("undo " .. r.dst:match("[^/]+$")) end
'''
CODE = "\n".join([
    PRELUDE,
    part("local function trim(", "local function clean("),
    part("local function why(", "\nend\n") + "\nend",
    part("function F.name_taken(", "-- how long is left, said roughly"),
    part("local function watch_progress(", "TASK.copy = transfer_task"),
    "TASK.copy = transfer_task TASK.move = transfer_task",
    DRIVE])

ARCHIVES = "\n".join([
    PRELUDE,
    part("local function trim(", "local function clean("),
    part("local function why(", "\nend\n") + "\nend",
    part("local function stem_of(", "\nend\n") + "\nend",
    part("function F.name_taken(", "-- how long is left, said roughly"),
    "TASK = {}",
    part("function TASK.mkdir(", "function TASK.touch("),
    part("function TASK.exec(", "-- into the Trash: all at once"),
    part("local ARCHIVES = {", "function F.from_template()"),
    ARCHIVE])

bad = 0


def check(what, got, want):
    global bad
    print(("ok   · " if got == want else "FAIL · ") + what + ("" if got == want else f"\n         got  {got}\n         want {want}"))
    bad += got != want


def tree(d):
    out = {}
    for at, _, files in os.walk(d):
        for f in files:
            p = os.path.join(at, f)
            out[os.path.relpath(p, d)] = open(p).read()
    return out


def go(kind, there, coming, **env):
    """`there` is on the stick, `coming` is brought: {path: text}. Returns (what the run said, what is on the stick, what is left)."""
    with tempfile.TemporaryDirectory() as t:
        t = os.path.realpath(t)
        usb, home, shim = (os.path.join(t, n) for n in ("usb", "home", "shim"))
        for d, files in ((usb, there), (home, coming)):
            os.mkdir(d)
            for n, v in files.items():
                os.makedirs(os.path.dirname(os.path.join(d, n)), exist_ok=True)
                open(os.path.join(d, n), "w").write(v)
        os.mkdir(shim)
        for c in ("stat", "cp", "mv", "rm", "find", "mkdir", "rmdir", "bsdtar"):
            open(os.path.join(shim, c), "w").write(SHIM)
            os.chmod(os.path.join(shim, c), 0o755)
        # the Trash, or a disk that has none (never the real one)
        trash = "echo 'Trashing on system internal mounts is not supported' >&2; exit 1" if env.get("NOTRASH") else 'rm -rf -- "$3"'
        open(os.path.join(shim, "gio"), "w").write("#!/bin/sh\n" + trash + "\n")
        os.chmod(os.path.join(shim, "gio"), 0o755)
        code = os.path.join(t, "part.lua")
        open(code, "w").write(CODE)
        tops = list(dict.fromkeys(n.split("/")[0] for n in coming))
        r = subprocess.run([shutil.which(LUA), code, kind] + [os.path.join(home, n) for n in tops], text=True, capture_output=True,
                           env={"PATH": shim + ":" + os.environ["PATH"], "USB": usb, "REAL": os.path.dirname(os.path.realpath(shutil.which("cp"))), **env})
        if r.returncode:
            sys.exit("the copy did not run:\n" + r.stderr)
        return r.stdout.split("\n")[:-1], tree(usb), tree(home)


def archive(do, there, **env):
    """Compress or extract what is on the stick: `there` as {path: text, or a dict for a zip of those}."""
    with tempfile.TemporaryDirectory() as t:
        t = os.path.realpath(t)
        usb, shim = os.path.join(t, "usb"), os.path.join(t, "shim")
        for n, v in there.items():
            p = os.path.join(usb, n)
            os.makedirs(os.path.dirname(p), exist_ok=True)
            if isinstance(v, dict):
                with zipfile.ZipFile(p, "w") as z:
                    for a, b in v.items():
                        z.writestr(a, b)
            else:
                open(p, "w").write(v)
        os.mkdir(shim)
        for c in ("stat", "rm", "find", "mkdir", "rmdir", "bsdtar"):
            open(os.path.join(shim, c), "w").write(SHIM)
            os.chmod(os.path.join(shim, c), 0o755)
        code = os.path.join(t, "part.lua")
        open(code, "w").write(ARCHIVES)
        r = subprocess.run([shutil.which(LUA), code, do, os.path.join(usb, next(iter(there)).split("/")[0])], text=True, capture_output=True,
                           env={"PATH": shim + ":" + os.environ["PATH"], "USB": usb, "REAL": os.path.dirname(os.path.realpath(shutil.which("bsdtar"))), **env})
        if r.returncode:
            sys.exit("the archive did not run:\n" + r.stderr)
        left = {}
        for at, _, files in os.walk(usb):
            for f in files:
                p = os.path.join(at, f)
                left[os.path.relpath(p, usb)] = sorted(zipfile.ZipFile(p).namelist()) if zipfile.is_zipfile(p) else open(p).read()
        return r.stdout.split("\n")[:-1], left


OLD, NEW = {"Photo.jpg": "old"}, {"photo.jpg": "new"}

said, usb, _ = go("copy", OLD, NEW, ANSWER="skip")
check("a name that differs only in case is asked about, and Skip leaves what was there", (said, usb), (["asked 1"], OLD))
said, usb, _ = go("copy", OLD, NEW, ANSWER="both")
check("Keep both: a name of its own", (said, usb), (["asked 1", "undo photo copy.jpg"], {**OLD, "photo copy.jpg": "new"}))
two = {**OLD, "Photo Copy.jpg": "older"}
said, usb, _ = go("copy", two, NEW, ANSWER="both")
check("Keep both: a name free on the stick too", (said, usb), (["asked 1", "undo photo copy 2.jpg"], {**two, "photo copy 2.jpg": "new"}))
said, usb, _ = go("copy", OLD, NEW, ANSWER="replace")
check("Replace: written over, and nothing for Undo to take away", (said, list(usb.values())), (["asked 1"], ["new"]))
said, usb, _ = go("copy", {"Trip/a": "old"}, {"trip/b": "new"}, ANSWER="replace", CANCEL="1", DIR="1")
check("Cancel while joining a folder leaves what was in it", (said, usb.get("Trip/a")), (["asked 1"], "old"))
said, usb, _ = go("copy", {}, {"a.txt": "one", "A.txt": "two"}, ANSWER="skip")
check("two that differ only in case, copied together: the second is asked about", (said, usb), (["asked 1", "undo a.txt"], {"a.txt": "one"}))
said, usb, home = go("move", OLD, NEW, ANSWER="skip")
check("a move is asked about, and Skip leaves both", (said, usb, home), (["asked 1"], OLD, NEW))
said, usb, _ = go("copy", {"other.jpg": "x"}, NEW, ANSWER="stop")
check("a free name is not asked about", (said, usb), (["asked 0", "undo photo.jpg"], {"other.jpg": "x", "photo.jpg": "new"}))
said, usb, _ = go("copy", {}, NEW, ANSWER="stop", CANCEL="1")
check("Cancel takes a half-made copy away", (said, usb), (["asked 0"], {}))

# a file brought over a folder of the same name, Replace: the folder goes to the Trash first
FOLDER, FILE = {"thing/a": "old"}, {"thing": "new"}
said, usb, _ = go("copy", FOLDER, FILE, ANSWER="replace")
check("Replace a folder with a file", (said, usb), (["asked 1", "undo thing"], FILE))
for kind in ("copy", "move"):
    said, usb, home = go(kind, FOLDER, FILE, ANSWER="replace", NOTRASH="1")
    check(f"{kind}, Replace on a disk with no Trash: nothing is touched, it says so, and Undo has nothing to take away",
          (said, usb, home), (["asked 1", 'error Could not replace "thing", the old one could not go to the Trash: that is not supported here'], FOLDER, FILE))

said, _, _ = go("copy", OLD, NEW, ANSWER="both", CARD="1")
check("the progress card, with Cancel, is back after the question", said[0], "card true")

TRIP = {"trip/a": "a", "Trip.zip": "an old one"}
check("an archive is made beside one whose name differs only in case", archive("compress", TRIP),
      (["undo trip copy.zip"], {**TRIP, "trip copy.zip": ["trip/", "trip/a"]}))
check("Cancel while it is made leaves the old one", archive("compress", TRIP, CANCEL="1"), ([], TRIP))
check("an archive is made where the name is free", archive("compress", {"trip/a": "a"}), (["undo trip.zip"], {"trip/a": "a", "trip.zip": ["trip/", "trip/a"]}))
check("an archive is opened beside a folder whose name differs only in case", archive("extract", {"trip.zip": {"a": "new"}, "Trip/a": "old"}),
      (["undo trip copy"], {"trip.zip": ["a"], "Trip/a": "old", "trip copy/a": "new"}))
check("an archive is opened where the name is free", archive("extract", {"trip.zip": {"a": "new"}}), (["undo trip"], {"trip.zip": ["a"], "trip/a": "new"}))

print("FAIL" if bad else "PASS")
sys.exit(1 if bad else 0)
