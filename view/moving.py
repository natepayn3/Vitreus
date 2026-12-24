#!/usr/bin/env python3
"""Plays a picture that moves (a GIF, an animated WebP or PNG) for View: its frames, one after another and round again, as pleamar's `stream` reads them.

  moving.py FILE SOCKET      exit 0: one picture, nothing to play; 3: Pillow is not here; 4: not read

The frames go out on the Unix socket SOCKET (made here; pleamar connects to it, and answers `seen N` for each one painted). What View wants comes on the
input, a line at a time, and what it is told goes on the output:

  pause · play · step 1 · step -1 · save FILE        ->   frames N (how many there are) · at K (the one held, from 1) · saved FILE · unsaved

pleamar plays such a file by itself only when the scene names it; View's is chosen while it runs, and of those pleamar draws the first frame. Each frame
lasts what the file says, see-through ones stay so, and none is made while nobody looks: the next waits until pleamar says the one before was painted."""
import os, queue, socket, struct, sys, threading, time

try:
    from PIL import Image
except ImportError:
    sys.exit(3)

MOST = (2560, 1440)              # frames are made no bigger than this: about the monitor
KEEP = 96 << 20                  # a short one is kept as it was decoded (96 MB at most); a longer one is decoded again every round

news = queue.Queue()             # what comes in: ("seen", n) from pleamar, ("say", line) from View, ("gone", None)


def say(words):
    print(words, flush=True)


def from_view():
    for line in sys.stdin:
        news.put(("say", line.rstrip("\n")))
    news.put(("gone", None))


def from_pleamar(conn):
    try:
        for line in conn.makefile("r"):
            word, _, n = line.partition(" ")
            if word == "seen" and n.strip().isdigit():
                news.put(("seen", int(n)))
    except OSError:
        pass
    news.put(("gone", None))


class Film:
    def __init__(self, path):
        self.im = Image.open(path)
        self.n = getattr(self.im, "n_frames", 1)
        w, h = self.im.size
        self.kept = {} if w * h * 4 * self.n <= KEEP else None

    def whole(self, k):
        self.im.seek(k)
        self.im.load()
        return self.im.convert("RGBA")

    def get(self, k):
        """Frame k, ready to send, and how long it lasts."""
        if self.kept and k in self.kept:
            return self.kept[k]
        f = self.whole(k)
        ms = self.im.info.get("duration") or 0
        f.thumbnail(MOST)
        r = f.size, f.convert("RGBa").tobytes(), 0.1 if ms <= 10 else ms / 1000      # (premultiplied; 0 and 10 ms mean 100, as in a browser)
        if self.kept is not None:
            self.kept[k] = r
        return r


def main():
    try:
        film = Film(sys.argv[1])
        if film.n < 2:
            return 0
        film.get(0)
    except Exception:
        return 4
    try:
        os.unlink(sys.argv[2])
    except FileNotFoundError:
        pass
    srv = socket.socket(socket.AF_UNIX)
    srv.bind(sys.argv[2])
    srv.listen(1)
    srv.settimeout(10)
    say("ready")                 # (View connects pleamar to it now)
    try:
        conn = srv.accept()[0]
    except OSError:
        return 0
    finally:
        srv.close()
        os.unlink(sys.argv[2])
    threading.Thread(target=from_view, daemon=True).start()
    threading.Thread(target=from_pleamar, args=(conn,), daemon=True).start()
    say(f"frames {film.n}")
    conn.sendall(b"PLMS")
    sent = seen = 0
    k, due, held = 0, time.monotonic(), False

    def send(k):
        nonlocal sent
        size, data, lasts = film.get(k)
        conn.sendall(struct.pack("<IBIIQ", len(data), ord("R"), *size, 0))
        conn.sendall(data)
        sent += 1
        return lasts

    due += send(0)
    while True:
        # what has come, waiting for it only as long as there is nothing to paint: held, or the last frame not looked at yet, or not its moment
        wait = None if held or seen < sent else max(0, due - time.monotonic())
        try:
            what, v = news.get(timeout=wait)
        except queue.Empty:
            what = None
        if what == "gone":
            return 0
        if what == "seen":
            seen = v
            continue
        if what == "say":
            word, _, arg = v.partition(" ")
            if word == "pause" and not held:
                held = True
                say(f"at {k + 1}")
            elif word == "play" and held:
                held = False
                due = time.monotonic()
            elif word == "step":
                held = True
                k = (k + int(arg)) % film.n
                send(k)
                say(f"at {k + 1}")
            elif word == "save":
                try:
                    with open(arg, "xb") as f:
                        film.whole(k).save(f, "PNG")
                    say(f"saved {arg}")
                except Exception:
                    say("unsaved")
            continue
        now = time.monotonic()
        if now - due > 0.25:
            due = now            # (it was out of sight, or slow: it goes on from here, it does not run to catch up)
        k = (k + 1) % film.n
        due += send(k)


try:
    code = main()
except (BrokenPipeError, ConnectionError):
    code = 0
sys.stdout = None
os._exit(code)                   # (the thread reading the input would hold the way out)
