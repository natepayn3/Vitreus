#!/usr/bin/env python3
"""Writes View's marks into a copy of a PDF, as the annotations every PDF reader knows (they can be moved or taken out again elsewhere).

  mark.py SOURCE TARGET < marks.json      exit 0: written; 3: poppler's library is not here; 4: the document could not be opened; 5: not written; 6: poppler is too old to draw

marks.json: {"password": "", "marks": [...]}. Places are in points from the top left of the page as it is seen, turned and cropped:
  {"page": 1, "kind": "highlight" | "underline" | "strike", "color": "#ffd84d", "boxes": [[x0, y0, x1, y1], ...]}
  {"page": 1, "kind": "ink",  "color": "#d33", "width": 2, "lines": [[x, y, x, y, ...], ...]}
  {"page": 1, "kind": "note", "color": "#ffd84d", "at": [x, y], "text": "..."}
  {"page": 1, "kind": "text", "color": "#111111", "at": [x, y], "size": 12, "text": "...", "turn": 0}       turn: how the file turns the page (90, 180, 270)
  mark.py --notes SOURCE < {"password": ""}      the notes it has already: a line of JSON, [{"page": 1, "box": [x0, y0, x1, y1], "text": "..."}]
The source is only read. The target is written under another name and moved into place, so a half-written one is never left."""
import ctypes, json, math, os, sys

try:
    import cairo
    import gi
    gi.require_version("Poppler", "0.18")
    from gi.repository import GLib, Poppler
except (ImportError, ValueError):
    sys.exit(3)


def colour(text):
    text = text.lstrip("#")
    c = Poppler.Color.new()
    c.red, c.green, c.blue = (int(text[i:i + 2], 16) * 257 for i in (0, 2, 4))
    return c


def rect(x0, y0, x1, y1):
    r = Poppler.Rectangle.new()
    r.x1, r.y1, r.x2, r.y2 = min(x0, x1), min(y0, y1), max(x0, x1), max(y0, y1)
    return r


def point(x, y):
    p = Poppler.Point.new()
    p.x, p.y = x, y
    return p


def draw(annot, lines):
    """The lines of a drawing. (The Python bindings cannot hand over a list of points: the library itself is called.)"""
    lib, glib = ctypes.CDLL("libpoppler-glib.so.8"), ctypes.CDLL("libglib-2.0.so.0")
    glib.g_malloc.restype, glib.g_malloc.argtypes = ctypes.c_void_p, [ctypes.c_size_t]
    lib.poppler_path_new_from_array.restype = ctypes.c_void_p
    lib.poppler_path_new_from_array.argtypes = [ctypes.c_void_p, ctypes.c_size_t]
    lib.poppler_annot_ink_set_ink_list.restype = None
    lib.poppler_annot_ink_set_ink_list.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_size_t]
    paths = (ctypes.c_void_p * len(lines))()
    for i, places in enumerate(lines):
        flat = [v for p in places for v in p]
        room = glib.g_malloc(8 * len(flat))         # (the path keeps it, and frees it)
        ctypes.memmove(room, (ctypes.c_double * len(flat))(*flat), 8 * len(flat))
        paths[i] = lib.poppler_path_new_from_array(room, len(places))
    lib.poppler_annot_ink_set_ink_list(hash(annot), paths, len(lines))


def picture(rows, size, tone, wide, tall, turn):
    k = 4                                              # four dots a point: sharp when printed
    w, h = int(wide * k), int(tall * k)
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, *((h, w) if turn % 180 else (w, h)))
    c = cairo.Context(s)
    c.translate(s.get_width() / 2, s.get_height() / 2)
    c.rotate(-turn * math.pi / 180)
    c.translate(-w / 2, -h / 2)
    c.scale(k, k)
    c.set_source_rgb(*(int(tone.lstrip("#")[i:i + 2], 16) / 255 for i in (0, 2, 4)))
    c.select_font_face("sans-serif")
    c.set_font_size(size)
    for i, r in enumerate(rows):
        c.move_to(2, 2 + size + i * size * 1.3)
        c.show_text(r)
    return s


def add(doc, page, m):
    high = page.get_size()[1]
    up = lambda y: high - y                     # a PDF counts from the bottom
    kind = m["kind"]
    if kind in ("highlight", "underline", "strike"):
        quads = []
        for x0, y0, x1, y1 in m["boxes"]:
            q = Poppler.Quadrilateral.new()
            q.p1, q.p2, q.p3, q.p4 = point(x0, up(y0)), point(x1, up(y0)), point(x0, up(y1)), point(x1, up(y1))
            quads.append(q)
        xs = [v for b in m["boxes"] for v in (b[0], b[2])]
        ys = [up(v) for b in m["boxes"] for v in (b[1], b[3])]
        make = {"highlight": "new_highlight", "underline": "new_underline", "strike": "new_strikeout"}[kind]
        a = getattr(Poppler.AnnotTextMarkup, make)(doc, rect(min(xs), min(ys), max(xs), max(ys)), quads)
    elif kind == "ink":
        w = m.get("width", 2)
        xs = [v for l in m["lines"] for v in l[0::2]]
        ys = [up(v) for l in m["lines"] for v in l[1::2]]
        a = Poppler.AnnotInk.new(doc, rect(min(xs) - w, min(ys) - w, max(xs) + w, max(ys) + w))
        a.set_border_width(w)
    elif kind == "note":
        x, y = m["at"]
        a = Poppler.AnnotText.new(doc, rect(x, up(y + 20), x + 20, up(y)))
        a.set_icon("Note")
    elif kind == "text":
        x, y = m["at"]
        size = m.get("size", 12)
        rows = m["text"].split("\n")
        pen = cairo.Context(cairo.ImageSurface(cairo.FORMAT_ARGB32, 1, 1))
        pen.select_font_face("sans-serif")
        pen.set_font_size(size)
        wide = max(pen.text_extents(r).x_advance for r in rows) * 1.06 + 8
        tall = len(rows) * size * 1.3 + 4
        where = rect(x, up(y + tall), x + wide, up(y))
        turn = m.get("turn", 0) % 360
        if turn:                                       # typed text would lie on its side there: it goes in as a picture of it, turned back
            a = Poppler.AnnotStamp.new(doc, where)
        else:
            a = Poppler.AnnotFreeText.new(doc, where)
            f = Poppler.FontDescription.new("sans-serif")
            f.size_pt = size
            a.set_font_desc(f)
            a.set_font_color(colour(m["color"]))
    else:
        return
    page.add_annot(a)
    if kind == "ink":                            # (once it is on its page: a page on its side turns it)
        draw(a, [[(x, up(y)) for x, y in zip(l[0::2], l[1::2])] for l in m["lines"]])
    if "text" in m:
        a.set_contents(m["text"])
    if kind == "text":
        if m.get("turn", 0) % 360:                     # (last, and on its page, or the stamp draws its own picture)
            a.set_custom_image(picture(rows, size, m["color"], wide, tall, turn))
        else:
            a.set_border_width(0)
    else:
        a.set_color(colour(m["color"]))


def notes(doc):
    found = []
    for i in range(min(doc.get_n_pages(), 2000)):
        page = doc.get_page(i)
        high = page.get_size()[1]
        for at in page.get_annot_mapping():
            a = at.annot
            if a.get_annot_type() == Poppler.AnnotType.TEXT and (a.get_contents() or "").strip():
                r = at.area
                found.append({"page": i + 1, "box": [r.x1, high - r.y2, r.x2, high - r.y1], "text": a.get_contents()[:2000]})
    print(json.dumps(found[:1000]))


def main():
    asked = sys.argv[1] == "--notes"
    if asked:
        sys.argv.pop(1)
    source, target = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[-1])
    job = json.load(sys.stdin)
    try:
        doc = Poppler.Document.new_from_file(GLib.filename_to_uri(source, None), job.get("password") or None)
    except GLib.Error as e:
        print(e.message, file=sys.stderr)
        return 4
    if asked:
        notes(doc)
        return 0
    for m in job["marks"]:
        if 1 <= m["page"] <= doc.get_n_pages():
            try:
                add(doc, doc.get_page(m["page"] - 1), m)
            except AttributeError as e:
                print(e, file=sys.stderr)
                return 6
    part = target + ".part"
    try:
        doc.save(GLib.filename_to_uri(part, None))
        os.replace(part, target)
    except (GLib.Error, OSError) as e:
        print(e, file=sys.stderr)
        if os.path.exists(part):
            os.unlink(part)
        return 5
    return 0


sys.exit(main())
