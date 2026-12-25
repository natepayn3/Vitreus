#!/usr/bin/env python3
"""What View does with picture files beyond looking at them.

  pics.py thumbs                                   small pictures for the strip: a line `N<tab>FILE` on the input is answered `N<tab>THUMBNAIL?MTIME` (nothing
                                                   after the tab: it cannot be made; `-`: let go of, ask again). The last asked for is made first.
  pics.py see FILE                                 says `see` if some of the picture is see-through
  pics.py edit SRC FILE HOW X Y W H TURNS          turns it (quarters, clockwise) and then cuts it to that box (W 0: all of it). HOW `copy` writes a new file
                                                   beside FILE, `over` puts FILE in the trash and the new one in its place. SRC is what is read: FILE itself,
                                                   or View's PNG of it when Pillow cannot (then the new one is a PNG). Says the new file's path.
                                                   exit 5: the trash would not take it (nothing was changed); 6: it cannot be written there

The thumbnails are kept where every program keeps them (~/.cache/thumbnails/large, the freedesktop way), so those another program made are used too."""
import hashlib, os, shutil, subprocess, sys, tempfile, threading
from pathlib import Path

try:
    from PIL import Image, ImageOps, ImageSequence, PngImagePlugin
except ImportError:
    sys.exit(3)

VIDEO = set("mp4 m4v mkv webm mov avi wmv flv mpg mpeg m2ts mts ts ogv 3gp 3g2 vob divx f4v".split())
SIDE = 256
WAITING = 96                     # no more than about a strip's worth waits: what was scrolled past is let go of


def ext_of(path):
    return os.path.splitext(path)[1][1:].lower()


# ── the strip's small pictures ──
CACHE = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "thumbnails/large"


def thumb(path):
    st = os.stat(path)
    mtime = int(st.st_mtime)
    uri = Path(path).as_uri()
    out = CACHE / (hashlib.md5(uri.encode()).hexdigest() + ".png")
    try:
        with Image.open(out) as t:
            if t.info.get("Thumb::MTime") == str(mtime):
                return f"{out}?{mtime}"
    except Exception:
        pass
    im = None
    if ext_of(path) not in VIDEO:
        try:
            im = Image.open(path)
            im.draft("RGB", (SIDE * 2, SIDE * 2))
            im = ImageOps.exif_transpose(im)
            im = im.convert("RGBA" if im.has_transparency_data else "RGB")
        except Exception:
            im = None
    if im is None:
        with tempfile.TemporaryDirectory() as d:
            f = d + "/t.png"
            if ext_of(path) in VIDEO:
                for at in ("5", "0"):
                    subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-threads", "1", "-ss", at, "-i", path, "-frames:v", "1", "-an", "-vf",
                                    f"scale={SIDE}:{SIDE}:force_original_aspect_ratio=decrease", "-y", f], stderr=subprocess.DEVNULL, timeout=30)
                    if os.path.exists(f):
                        break
            else:
                subprocess.run(["magick", path + "[0]", "-auto-orient", "-thumbnail", f"{SIDE}x{SIDE}", f], stderr=subprocess.DEVNULL, timeout=60)
            im = Image.open(f)
            im.load()
    im.thumbnail((SIDE, SIDE))
    CACHE.mkdir(parents=True, exist_ok=True, mode=0o700)
    said = PngImagePlugin.PngInfo()
    said.add_text("Thumb::URI", uri)
    said.add_text("Thumb::MTime", str(mtime))
    said.add_text("Software", "Vitreus View")
    fd, tmp = tempfile.mkstemp(dir=CACHE, suffix=".png")      # (0600, as the freedesktop way asks)
    try:
        with os.fdopen(fd, "wb") as f:
            im.save(f, "PNG", pnginfo=said)
        os.replace(tmp, out)
    except BaseException:
        os.unlink(tmp)
        raise
    return f"{out}?{mtime}"


def thumbs():
    os.nice(10)
    asked, some, over = [], threading.Condition(), False

    def answer(n, what):
        with some:
            print(f"{n}\t{what}", flush=True)

    def work():
        while True:
            with some:
                some.wait_for(lambda: asked or over)
                if not asked:
                    return
                n, path = asked.pop()
            try:
                r = thumb(path)
            except Exception:
                r = ""
            answer(n, r)

    for _ in range(3):
        threading.Thread(target=work, daemon=True).start()
    for line in sys.stdin:
        n, _, path = line.rstrip("\n").partition("\t")
        with some:
            asked.append((n, path))
            gone = [asked.pop(0) for _ in range(len(asked) - WAITING)]
            some.notify()
        for n, _ in gone:
            answer(n, "-")
    os._exit(0)


# ── is it see-through ──
def see(path):
    im = Image.open(path)
    if im.has_transparency_data and im.convert("RGBA").getchannel("A").getextrema()[0] < 250:
        print("see")


# ── turned, cut, saved ──
def edited(im, box, turns):
    if turns:
        im = im.transpose({1: Image.Transpose.ROTATE_270, 2: Image.Transpose.ROTATE_180, 3: Image.Transpose.ROTATE_90}[turns])
    if box[2] > 0:
        x, y, w, h = box
        x, y = min(max(x, 0), im.width - 1), min(max(y, 0), im.height - 1)
        im = im.crop((x, y, min(x + w, im.width), min(y + h, im.height)))
    return im


def write(src, out, box, turns):
    """The picture changed, written to `out` in the format of its name, as close to how it was kept as can be."""
    kind = ext_of(out)
    head = open(src, "rb").read(32)
    # a turned JPEG is only its blocks put another way round, with nothing lost, when its size lets it be
    if kind in ("jpg", "jpeg", "jpe", "jfif") and turns and box[2] <= 0:
        with Image.open(src) as im:
            straight = im.getexif().get(0x0112, 1) == 1
        if straight and shutil.which("jpegtran"):
            r = subprocess.run(["jpegtran", "-copy", "all", "-perfect", "-rotate", str(turns * 90), "-outfile", out, src], stderr=subprocess.DEVNULL)
            if r.returncode == 0 and os.path.getsize(out) > 0:
                return
    # a PNG of 16 bits a colour: Pillow would make it 8
    if head[:4] == b"\x89PNG" and head[24] == 16 and kind == "png":
        cut = ["-crop", f"{box[2]}x{box[3]}+{box[0]}+{box[1]}", "+repage"] if box[2] > 0 else []
        subprocess.run(["magick", src, "-rotate", str(turns * 90), "+repage", *cut, "PNG:" + out], check=True)
        return
    im = Image.open(src)
    fine = kind == "webp" and b"VP8L" in open(src, "rb").read(4096)
    how = {}
    if getattr(im, "n_frames", 1) > 1 and kind in ("gif", "webp", "png"):
        # one that moves: every frame of it
        shots, lasts = [], []
        for f in ImageSequence.Iterator(im):
            f.load()
            lasts.append(f.info.get("duration") or 100)
            shots.append(edited(f.convert("RGBA"), box, turns))
        how = dict(save_all=True, append_images=shots[1:], duration=lasts, loop=im.info.get("loop", 0))
        if kind == "gif":
            how["disposal"] = 2
        if kind == "webp":
            how.update(lossless=fine, quality=100 if fine else 90)
        shots[0].save(out, **how)
        return
    icc, dpi, kept = im.info.get("icc_profile"), im.info.get("dpi"), dict(getattr(im, "text", {}) or {})
    # (MPO: a JPEG with a second picture in it, as many cameras and phones write)
    if im.format in ("JPEG", "MPO") and kind in ("jpg", "jpeg", "jpe", "jfif"):
        from PIL import JpegImagePlugin
        how = dict(qtables=im.quantization, optimize=True)     # (as fine as it was)
        sub = JpegImagePlugin.get_sampling(im)
        if sub >= 0:
            how["subsampling"] = sub
    im = ImageOps.exif_transpose(im)
    exif = im.getexif()
    im = edited(im, box, turns)
    if len(exif):
        how["exif"] = exif.tobytes()
    if icc:
        how["icc_profile"] = icc
    if dpi and kind in ("jpg", "jpeg", "jpe", "jfif", "png"):
        how["dpi"] = dpi
    if kind == "webp":
        how.update(lossless=fine, quality=100 if fine else 92)
    if kind == "png" and kept:
        said = PngImagePlugin.PngInfo()
        for k, v in kept.items():
            if isinstance(v, str) and not k.startswith("XML:"):
                said.add_text(k, v)
        how["pnginfo"] = said
    if kind == "bmp":
        how = {}
    fmt = {"jpg": "JPEG", "jpeg": "JPEG", "jpe": "JPEG", "jfif": "JPEG"}.get(kind, kind.upper())
    im.save(out, fmt, **how)


def edit(src, path, how, x, y, w, h, turns):
    path = os.path.realpath(path) if how == "over" else path
    folder, name = os.path.split(path)
    stem, ext = os.path.splitext(name)
    if src != path and os.path.realpath(src) != os.path.realpath(path):
        ext = ".png"
    try:
        fd, tmp = tempfile.mkstemp(dir=folder, prefix=".view-", suffix=ext.lower())
        os.close(fd)
    except OSError:
        return 6
    try:
        write(src, tmp, (x, y, w, h), turns % 4)
        shutil.copymode(path, tmp)
        if how == "over":
            if subprocess.run(["gio", "trash", "--", path], stderr=subprocess.DEVNULL).returncode != 0:
                return 5
            os.rename(tmp, path)
            print(path)
            return 0
        n = 1
        while True:
            out = os.path.join(folder, f"{stem} (edited{'' if n == 1 else ' ' + str(n)}){ext}")
            try:
                os.close(os.open(out, os.O_CREAT | os.O_EXCL | os.O_WRONLY))      # (the name is taken before it is written over)
                break
            except FileExistsError:
                n += 1
        os.replace(tmp, out)
        print(out)
        return 0
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


if __name__ == "__main__":
    a = sys.argv[1:]
    if a[0] == "thumbs":
        thumbs()
    elif a[0] == "see":
        see(a[1])
    else:
        sys.exit(edit(a[1], a[2], a[3], *(int(v) for v in a[4:9])))
