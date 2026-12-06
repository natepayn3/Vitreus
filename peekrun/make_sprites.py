#!/usr/bin/env python3
"""Draws peek.png, Peek's sheet of pictures for Peek Run: a pixel-art cat girl in a sailor uniform, 48 x 66 pixels a picture, each pixel SCALE across.

Five poses across (0 standing, 1 and 2 running, 3 rising, 4 falling) and ten rows down: her face as it is, happy (a fish), hurt; then as a shark
(a shark's hood with a fin and teeth round her face, a shark's tail), and the shark biting (her mouth wide and full of teeth); then the same five
facing left. The scene draws one with `cell: row * 5 + pose, 5, 10`. It also draws the program's icon (vitreus-peekrun.svg) from the same
picture. Run it again after changing a picture:  python3 make_sprites.py [folder]  (needs Pillow; the game itself does not: both files are kept
beside it; with a folder, they are written there instead, to look at them first).

She is drawn, not typed: each part is a few shapes on the 48 x 66 grid with no smoothing (so every pixel is one of the colours below), back to
front: tail, the hair behind her, legs, body and arms, head, face. A dark outline is put round the whole picture afterwards. The sheet is as big
as it always was (960 x 2640) and her feet are where they were (the last row but one), so the scene does not change with her.
"""
import math
import os
import sys
from PIL import Image, ImageDraw

SCALE = 4
CW, CH = 48, 66
C = {
    "hair": "#ffb0cc", "hair_d": "#f287ad", "hair_dd": "#d2608c", "hair_l": "#ffd2e2", "hair_ll": "#fff3f7",
    "ear_in": "#ffc4d8", "ear_in_d": "#f79bbb",
    "skin": "#ffeee3", "skin_d": "#f8cbb8", "blush": "#ff9fa9", "blush_l": "#ffc6c8",
    "lash": "#4a2142", "iris_d": "#4a2fb0", "iris": "#7d5cf0", "iris_l": "#c9b8ff", "pupil": "#241445", "white": "#ffffff",
    "mouth": "#c2476b", "mouth_in": "#96203f", "tongue": "#ff8fa8", "tear": "#8fd4ff",
    "shirt": "#ffffff", "shirt_d": "#d3dbee",
    "navy": "#3d4f8f", "navy_d": "#2b396d", "navy_l": "#5a6db3",
    "red": "#ff5c7a", "red_d": "#c23a58", "red_l": "#ff93a6",
    "shoe": "#7a4a3a", "shoe_d": "#553026", "shoe_l": "#a26b56",
    "bell": "#ffd84a", "bell_d": "#d9a520",
    "shark": "#6f93b5", "shark_d": "#557a9c", "shark_dd": "#44627f", "shark_l": "#8fb0cd", "belly": "#d6e8f5",
}
OUTLINE = "#5a2440"        # a dark rose, not black: softer round pastel colours


def rgb(name):
    h = C.get(name, name)
    return tuple(int(h[i:i + 2], 16) for i in (1, 3, 5)) + (255,)


SHIFT = 3        # she stands this far right of the middle of her picture: her tail, behind her, needs the room
PAD = 6          # and the picture is drawn with this much to spare each side, cut off at the end


class Pic:
    """A picture being drawn: shapes with no smoothing, in the colours' names. Its numbers are as if she stood in the middle (x 23.5)."""

    def __init__(self):
        self.im = Image.new("RGBA", (CW + 2 * PAD, CH), (0, 0, 0, 0))
        self.d = ImageDraw.Draw(self.im)
        self.o = PAD + SHIFT
        self.tf = lambda x, y: (x, y)          # where a part's own numbers land in the picture: see picture()

    def px(self, x, y, c):
        x, y = self.tf(x, y)
        x, y = int(round(x)) + self.o, int(round(y))
        if 0 <= x < self.im.width and 0 <= y < CH:
            self.im.putpixel((x, y), rgb(c))

    def get(self, x, y):
        x, y = self.tf(x, y)
        x, y = int(round(x)), int(round(y))
        x = int(x) + self.o
        if 0 <= x < self.im.width and 0 <= y < CH:
            return self.im.getpixel((x, int(y)))
        return (0, 0, 0, 0)

    def rect(self, x0, y0, x1, y1, c):
        (x0, y0), (x1, y1) = self.tf(x0, y0), self.tf(x1, y1)
        self.d.rectangle([round(x0) + self.o, round(y0), round(x1) + self.o, round(y1)], fill=rgb(c))

    def ell(self, x0, y0, x1, y1, c):
        (x0, y0), (x1, y1) = self.tf(x0, y0), self.tf(x1, y1)
        self.d.ellipse([x0 + self.o, y0, x1 + self.o, y1], fill=rgb(c))

    def poly(self, pts, c):
        pts = [self.tf(x, y) for x, y in pts]
        self.d.polygon([(x + self.o, y) for x, y in pts], fill=rgb(c))

    def line(self, pts, c, w=1):
        pts = [self.tf(x, y) for x, y in pts]
        self.d.line([(x + self.o, y) for x, y in pts], fill=rgb(c), width=w)

    def blob(self, x, y, r, c):
        """A round dot of radius r (a half counts)."""
        w = max(int(round(r * 2)), 1)
        x, y = self.tf(x, y)
        x0, y0 = round(x - (w - 1) / 2) + self.o, round(y - (w - 1) / 2)
        self.d.ellipse([x0, y0, x0 + w - 1, y0 + w - 1], fill=rgb(c))

    def limb(self, pts, c, w):
        """A thick bent line with round joints: a leg, an arm, a tail."""
        r = (w - 1) / 2
        pts = [self.tf(x, y) for x, y in pts]
        for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
            n = int(max(abs(x1 - x0), abs(y1 - y0)) * 2) + 1
            for i in range(n + 1):
                x, y = x0 + (x1 - x0) * i / n, y0 + (y1 - y0) * i / n
                self.d.ellipse([round(x - r) + self.o, round(y - r), round(x - r) + self.o + w - 1, round(y - r) + w - 1], fill=rgb(c))

    def outlined(self):
        """The picture, cut to its size, with a dark outline round what was drawn."""
        out = self.im.copy()
        o = rgb(OUTLINE)
        for y in range(CH):
            for x in range(self.im.width):
                near = ((x + dx, y + dy) for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
                if self.im.getpixel((x, y))[3] == 0 and any(self.im.getpixel(q)[3] for q in near if 0 <= q[0] < self.im.width and 0 <= q[1] < CH):
                    out.putpixel((x, y), o)
        return out.crop((PAD, 0, PAD + CW, CH))


def along(pts, t):
    """The point a share `t` of the way along a bent line."""
    lens = [math.hypot(b[0] - a[0], b[1] - a[1]) for a, b in zip(pts, pts[1:])]
    want = t * sum(lens)
    for (a, b), l in zip(zip(pts, pts[1:]), lens):
        if want <= l or (a, b) == (pts[-2], pts[-1]):
            k = want / l if l else 0
            return (a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k)
        want -= l


def part(pts, t0, t1):
    """The piece of a bent line between two shares of its length."""
    out = [along(pts, t0)]
    lens = [math.hypot(b[0] - a[0], b[1] - a[1]) for a, b in zip(pts, pts[1:])]
    total, run = sum(lens), 0
    for p, l in zip(pts[1:], lens):
        run += l
        if t0 * total < run < t1 * total:
            out.append(p)
    out.append(along(pts, t1))
    return out


# ── her parts ──
def tail(p, pts, shark):
    if shark:
        #  a shark's: a thick stem, and a forked fin at its end
        p.limb(pts, "shark", 4)
        p.limb(part(pts, 0, 0.6), "shark_d", 2)
        (x, y), (bx, by) = pts[-1], pts[-2]
        ux, uy = x - bx, y - by
        n = math.hypot(ux, uy) or 1
        ux, uy = ux / n, uy / n
        p.poly([(x - ux * 2, y - uy * 2), (x + ux * 3 - uy * 6, y + uy * 3 + ux * 6), (x + ux * 1.5, y + uy * 1.5), (x + ux * 3 + uy * 6, y + uy * 3 - ux * 6)], "shark")
        p.line([(x - ux, y - uy), (x + ux * 2 - uy * 4, y + uy * 2 + ux * 4)], "shark_l")
        return
    #  hers: a plume. Thin where it leaves her, full towards its end, fur standing off it all the way along, its underside in shade, and two
    #  white bands round it
    total = sum(math.hypot(b[0] - a[0], b[1] - a[1]) for a, b in zip(pts, pts[1:]))
    n = int(total * 2)

    def radius(t):
        return 1.8 + 2.4 * min(t / 0.4, 1) - 1.2 * max((t - 0.82) / 0.18, 0)

    def colour(t, k):
        j = t + 0.015 * (k % 3)                                            # two white bands, their edges ragged as fur is
        return "hair_ll" if 0.36 < j < 0.52 or 0.68 < j < 0.84 else "hair"

    for k in range(n + 1):
        t = k / n
        x, y = along(pts, t)
        p.blob(x, y, radius(t), colour(t, k))
    for k in range(n + 1):                                                 # the shade, down the middle of its underside
        t = k / n
        x, y = along(pts, t)
        if colour(t, k) == "hair":
            p.blob(x + 0.6, y + radius(t) * 0.45, radius(t) * 0.45, "hair_d")
    step = max(int(n / (total / 2.6)), 1)
    for k in range(step, n + 1, step):                                     # tufts of fur, a pixel proud of it, one side then the other
        t = k / n
        (x, y), (x2, y2) = along(pts, t), along(pts, min(t + 0.03, 1))
        ux, uy = x2 - x, y2 - y
        m = math.hypot(ux, uy) or 1
        side = 1 if (k // step) % 2 else -1
        r = radius(t) + 0.3
        p.px(x - uy / m * r * side - ux / m, y + ux / m * r * side - uy / m, colour(t, k))
    ex, ey = along(pts, 1)
    p.px(ex, ey, "white")


def back_hair(p, dy, sway=0):
    """The hair behind her: to her shoulders, a lock down each side with its end turning in, and what shows beside her neck. `sway` blows the
    ends back as she runs."""
    for s in (-1, 1):
        cx = 23.5 + s * 13.5
        lock = [(cx - s * 4, 20 + dy), (cx + s * 3.5, 20 + dy), (cx + s * 4.5 - sway, 33 + dy), (cx + s * 4 - sway * 1.5, 40 + dy),
                (cx + s * 1 - sway * 2.5, 44 + dy), (cx - s * 2 - sway * 2, 41 + dy), (cx - s * 2.5 - sway, 33 + dy)]
        p.poly(lock, "hair")
        #  the inside of the lock in shade, a strand of light down its outside, its end darker where it turns under
        p.line([(cx - s * 2 - sway * 0.5, 31 + dy), (cx - s * 1.5 - sway * 2, 41 + dy)], "hair_d")
        p.line([(cx - s * 1.5 - sway * 2, 42 + dy), (cx + s * 1 - sway * 2.5, 44 + dy)], "hair_d")
        p.line([(cx + s * 0.5 - sway * 1.2, 35 + dy), (cx + s * 0.5 - sway * 2, 41 + dy)], "hair_d")
        p.line([(cx + s * 2.5 - sway * 0.3, 26 + dy), (cx + s * 3 - sway, 37 + dy)], "hair_l")
    p.rect(17, 34 + dy, 30, 39 + dy, "hair_d")


def leg(p, pts, toe=1, shark=False):
    """A leg from the hip down: bare at the top, a white sock with a navy band, and a shoe (its toe to the side `toe`)."""
    p.limb(pts, "skin", 4)
    p.limb(part(pts, 0.3, 1), "shirt", 4)
    p.limb([(x + 1.5, y) for x, y in part(pts, 0.45, 1)], "shirt_d", 1)
    bx, by = along(pts, 0.36)
    bx, by = round(bx - 1.5), round(by)
    for x in range(bx, bx + 4):                                    # the band round the top of the sock
        if p.get(x, by) == rgb("shirt") or p.get(x, by) == rgb("shirt_d"):
            p.px(x, by, "navy")
    x, y = pts[-1]
    x, y = round(x), round(y)
    p.rect(x - 2, y - 1, x + 2 + toe, y + 1, "shoe")
    p.rect(x - 2, y + 1, x + 2 + toe, y + 1, "shoe_d")
    p.px(x + toe, y - 1, "shoe_l")
    p.px(x - 2 if toe > 0 else x + 2, y - 1, "shoe_d")


def arm(p, pts):
    """An arm from the shoulder: a short white sleeve with a navy cuff, then her arm, and a cat's paw for a hand: a white mitt, a pink pad."""
    p.limb(pts, "skin", 3)
    p.limb(part(pts, 0.78, 1), "white", 5)
    hx, hy = pts[-1]
    p.rect(round(hx) - 1, round(hy), round(hx), round(hy) + 1, "blush")
    wx, wy = along(pts, 0.8)
    p.px(wx, wy, "hair")                                           # its cuff, pink
    p.limb(part(pts, 0, 0.4), "shirt", 4)
    cx, cy = along(pts, 0.4)
    nx, ny = along(pts, 0.5)
    #  the cuff: the last of the sleeve, in navy, across the arm
    ux, uy = nx - cx, ny - cy
    n = math.hypot(ux, uy) or 1
    for k in (-1.5, -0.5, 0.5, 1.5):
        x, y = round(cx - uy / n * k), round(cy + ux / n * k)
        if p.get(x, y) == rgb("shirt"):
            p.px(x, y, "navy")


def body(p, dy, skirt=0, lift=0):
    """Her neck, shirt, collar, ribbon and skirt. `skirt` widens the skirt (as she falls), `lift` raises its hem."""
    p.rect(21, 35 + dy, 26, 37 + dy, "skin_d")
    #  the shirt, in shade down its far side and under the collar
    p.poly([(17, 37 + dy), (30, 37 + dy), (31, 46 + dy), (16, 46 + dy)], "shirt")
    p.line([(30, 39 + dy), (31, 46 + dy)], "shirt_d")
    p.line([(18, 44 + dy), (29, 44 + dy)], "shirt_d")
    #  the sailor collar: navy over her shoulders to a point, a white stripe just inside its edge, and the V of her neck
    p.poly([(16, 36 + dy), (31, 36 + dy), (31, 39 + dy), (24, 44 + dy), (23, 44 + dy), (16, 39 + dy)], "navy")
    p.line([(17, 39 + dy), (23, 43 + dy)], "white")
    p.line([(30, 39 + dy), (24, 43 + dy)], "white")
    p.line([(16, 38 + dy), (16, 39 + dy)], "navy_d")
    p.line([(31, 38 + dy), (31, 39 + dy)], "navy_d")
    p.poly([(21, 36 + dy), (26, 36 + dy), (24, 39 + dy), (23, 39 + dy)], "skin")
    p.line([(21, 36 + dy), (26, 36 + dy)], "skin_d")
    #  a cat's collar: a red band at her throat, and a gold bell
    p.rect(20, 37 + dy, 27, 38 + dy, "red")
    p.rect(22, 38 + dy, 25, 41 + dy, "bell")
    p.rect(22, 41 + dy, 25, 41 + dy, "bell_d")
    p.px(25, 40 + dy, "bell_d")
    p.px(22, 38 + dy, "red")
    p.px(25, 38 + dy, "red")
    p.px(23, 39 + dy, "white")
    p.rect(23, 40 + dy, 24, 40 + dy, "lash")
    #  the ribbon: a bow, its knot, and two tails
    kx, ky = 23, 43 + dy
    p.poly([(kx, ky), (kx - 3, ky - 2), (kx - 3, ky + 1)], "red")
    p.poly([(kx + 1, ky), (kx + 4, ky - 2), (kx + 4, ky + 1)], "red")
    p.px(kx - 3, ky + 1, "red_d")
    p.px(kx + 4, ky + 1, "red_d")
    p.px(kx - 2, ky - 1, "red_l")
    p.px(kx + 3, ky - 1, "red_l")
    p.line([(kx - 1, ky + 1), (kx - 1, ky + 3)], "red_d")
    p.line([(kx + 2, ky + 1), (kx + 2, ky + 3)], "red_d")
    p.rect(kx, ky - 1, kx + 1, ky + 1, "red_d")
    p.px(kx, ky - 1, "red")
    #  the skirt: pleated, wider at the hem, a pale line near it
    top, hem = 46 + dy, 52 + dy - lift
    w0, w1 = 7.5, 11.5 + skirt
    for y in range(top, hem + 1):
        k = (y - top) / max(hem - top, 1)
        half = w0 + (w1 - w0) * k
        x0, x1 = round(23.5 - half), round(23.5 + half)
        for x in range(x0, x1 + 1):
            u = (x - 23.5) / half                                  # where across the skirt, -1 to 1
            fold = math.floor((u + 1) * 3.5 + 0.0001)              # seven pleats
            edge = (u + 1) * 3.5 - fold
            c = "navy"
            if edge < 0.2:
                c = "navy_d"
            if y == hem - 1 and c != "navy_d":
                c = "navy_l"
            if y == hem and fold % 2 == 1:
                continue                                           # the hem, stepped by its pleats
            p.px(x, y, c)
    p.rect(16, top, 31, top, "navy_d")                            # the waistband


def head(p, dy, face, shark):
    hy = dy
    cx = 23.5
    if not shark:
        #  her ears, a cat's, and what says so first: big, wide apart and pointed, pink inside with tufts of white fluff
        for s in (-1, 1):
            ex = cx + s * 11.5
            p.poly([(ex - s * 8, 12 + hy), (ex + s * 3.5, 1 + hy), (ex + s * 7, 17 + hy)], "hair")
            p.poly([(ex - s * 4, 11 + hy), (ex + s * 3, 3 + hy), (ex + s * 5, 14 + hy)], "ear_in")
            p.line([(ex + s * 3, 4 + hy), (ex + s * 5, 13 + hy)], "ear_in_d")
            p.line([(ex + s * 3.5, 1 + hy), (ex + s * 7, 16 + hy)], "hair_d")
            #  the fluff: three tufts of white fur standing up from its foot
            p.poly([(ex - s * 4, 12 + hy), (ex - s * 2.5, 7 + hy), (ex - s * 0.5, 12 + hy)], "white")
            p.poly([(ex - s * 1.5, 13 + hy), (ex + s * 0.5, 5 + hy), (ex + s * 2, 13 + hy)], "white")
            p.poly([(ex + s * 1, 13 + hy), (ex + s * 3, 8 + hy), (ex + s * 4.5, 14 + hy)], "white")
    #  the hair on her head, then her face in front of it
    p.ell(7, 5 + hy, 40, 35 + hy, "hair")
    #  her face: round cheeks narrowing to a small chin, a little shade down the far side of her jaw
    p.ell(11, 13 + hy, 36, 33 + hy, "skin")
    p.poly([(12, 26 + hy), (35, 26 + hy), (33, 31 + hy), (27, 36 + hy), (20, 36 + hy), (14, 31 + hy)], "skin")
    p.line([(34, 29 + hy), (32, 32 + hy), (27, 36 + hy)], "skin_d")
    p.line([(23, 36 + hy), (26, 36 + hy)], "skin_d")
    #  the fringe: swept across her brow to one side, in shade along its edge
    #  each lock of it: where its tip is, how far down, and how fast it rises to its left and to its right. Swept to one side: long
    #  on the left of each tip, short on the right; and a longer lock framing her face at each side
    tufts = [(11, 6, 0.9, 0.9), (18.5, 3.4, 0.55, 1.8), (26, 5.2, 0.6, 1.8), (33, 4, 0.6, 1.8), (36.5, 6, 0.9, 0.9)]
    base = 17 + hy

    def fringe(x):
        return base + max(d - (tx - x) * bl if x < tx else d - (x - tx) * br for tx, d, bl, br in tufts)

    for x in range(9, 39):
        f = fringe(x)
        for y in range(12 + hy, int(f) + 1):
            if p.get(x, y) == rgb("skin"):
                p.px(x, y, "hair")
        if p.get(x, int(f)) == rgb("hair") and p.get(x, int(f) + 1) == rgb("skin"):
            p.px(x, int(f), "hair_d")
            if p.get(x, int(f) + 2) == rgb("skin"):
                p.px(x, int(f) + 1, "skin_d")                     # and its shadow on her brow
    #  strands, parting from the crown
    for tx, d, _, _ in tufts[1:4]:
        for y in range(11 + hy, int(base + d) - 1):
            x = round(tx + (tx - cx) * 0.06 * (y - 11 - hy) - (1 if tx < cx else 0))
            if p.get(x, y) == rgb("hair") and (y + int(tx)) % 5 != 0:
                p.px(x, y, "hair_d")
    #  the shine on her hair: a band round the crown, broken into strokes, and a spark
    for x in range(12, 36):
        y = round(10.5 + hy + ((x - cx) / 12) ** 2 * 3)
        if x % 5 == 2:
            continue
        for k in (0, 1):
            if p.get(x, y + k) == rgb("hair"):
                p.px(x, y + k, "hair_l")
    for x, y in ((16, 10), (17, 10), (16, 9), (27, 9), (28, 9)):
        if p.get(x, y + hy)[3]:
            p.px(x, y + hy, "hair_ll")
    #  shade under the crown's far side, so her head is round
    for a in range(-60, 50, 3):
        x = cx + 15.8 * math.cos(math.radians(a))
        y = 20 + hy + 14.4 * math.sin(math.radians(a))
        if p.get(round(x), round(y)) == rgb("hair"):
            p.px(x, y, "hair_d")
    if shark:
        hood(p, hy)
    else:
        #  a lock of hair standing up on her crown
        p.line([(23, 5 + hy), (24, 3 + hy), (26, 2 + hy)], "hair")
        p.px(27, 3 + hy, "hair_d")
        #  the bow by her ear
        bx, by = 37, 15 + hy
        p.poly([(bx, by), (bx - 3, by - 2), (bx - 3, by + 2)], "red")
        p.poly([(bx + 1, by), (bx + 4, by - 2), (bx + 4, by + 2)], "red")
        p.px(bx - 3, by + 2, "red_d")
        p.px(bx + 4, by + 2, "red_d")
        p.px(bx - 2, by - 1, "red_l")
        p.px(bx + 3, by - 1, "red_l")
        p.rect(bx, by - 1, bx + 1, by + 1, "red_d")
        p.px(bx, by - 1, "red_l")
    features(p, hy, face, shark)


def hood(p, hy):
    """A shark's hood over her hair: its back fin, small eyes of its own, gills, a pale lip and a row of teeth over her fringe."""
    cx = 23.5
    lip = 15 + hy
    for y in range(0, 37 + hy):
        for x in range(CW):
            c = p.get(x, y)
            if c[3] == 0:
                continue
            inside = ((x - cx) / 12.6) ** 2 + ((y - 25 - hy) / 11.2) ** 2 < 1        # her face and fringe show through
            if y <= lip or (not inside and c in (rgb("hair"), rgb("hair_d"), rgb("hair_l"), rgb("hair_ll")) and y < 34 + hy):
                p.px(x, y, "shark")
    #  the fin on its back, swept behind her
    p.poly([(17, 7 + hy), (20, 0 + hy), (22, 0 + hy), (29, 7 + hy)], "shark")
    p.line([(21, 1 + hy), (27, 6 + hy)], "shark_d")
    p.px(20, 1 + hy, "shark_l")
    #  its back lighter along the top, its sides in shade
    for x in range(12, 36):
        y = round(7.5 + hy + ((x - cx) / 12) ** 2 * 3)
        if p.get(x, y) == rgb("shark") and x % 6 != 3:
            p.px(x, y, "shark_l")
    for a in list(range(-70, 60, 3)):
        x = cx + 15.8 * math.cos(math.radians(a))
        y = 20 + hy + 14.4 * math.sin(math.radians(a))
        if p.get(round(x), round(y)) == rgb("shark"):
            p.px(x, y, "shark_d")
    #  eyes, and gills down each side
    for ex in (13, 34):
        p.rect(ex, 10 + hy, ex + 1, 11 + hy, "lash")
        p.px(ex, 10 + hy, "white")
    for s in (-1, 1):
        for k in range(3):
            gx = round(cx + s * (14 - k * 0.3))
            p.line([(gx, 21 + hy + k * 3), (gx - s, 22 + hy + k * 3)], "shark_dd")
    #  the lip, and the teeth hanging from it
    for x in range(8, 40):
        if p.get(x, lip) == rgb("shark") and abs(x - cx) < 14:
            p.px(x, lip, "belly")
            p.px(x, lip - 1, "belly")
            if p.get(x, lip + 1)[3]:
                k = (x - 10) % 4
                if k in (0, 1, 2):
                    p.px(x, lip + 1, "white")
                if k == 1 and p.get(x, lip + 2)[3]:
                    p.px(x, lip + 2, "white")


#  An eye, as anime draws one, seven across and eleven down: a heavy lash over it that comes down its outer side, the iris dark under the lash and lighter
#  towards its foot, a round pupil, a big glint up and to the left and a small one low on the right, the white of the eye on its inner side, and
#  a faint line for the lower lid. K lash, d i l the iris from dark to light, p pupil, W glint, w white, s the lid.
EYE_L = ["KKKKKK.",
         "KdddddK",
         "KWWppdw",
         "KWWppiw",
         ".ipppiw",
         ".ipppiw",
         ".iippiw",
         ".iiiiiw",
         ".iiiWi.",
         ".lllll.",
         "..sss.."]
EYE_R = [row[::-1] for row in EYE_L]
EYE_C = {"K": "lash", "d": "iris_d", "i": "iris", "l": "iris_l", "p": "pupil", "W": "white", "w": "white", "s": "skin_d"}


def eye(p, x0, y0, outer, squint=0):
    """One open eye at (x0, y0), `outer` the side its lash flicks to (-1 left, 1 right); `squint` takes rows from under its lash (biting)."""
    rows = EYE_L if outer < 0 else EYE_R
    rows = [rows[0]] + rows[1 + squint:]
    for r, line in enumerate(rows):
        for c, ch in enumerate(line):
            if ch != ".":
                p.px(x0 + c, y0 + squint + r, EYE_C[ch])
    p.px(x0 - 1 if outer < 0 else x0 + 7, y0 + squint + 1, "lash")        # the flick at its corner


def features(p, hy, face, shark):
    """Her face: brows, eyes, a touch of blush, a small nose and mouth: as she is, happy, hurt, or biting."""
    lx, rx, ey = 14, 27, 20 + hy
    mx, my = 23, 33 + hy
    if face in ("plain", "bite"):
        sq = 2 if face == "bite" else 0
        eye(p, lx, ey, -1, sq)
        eye(p, rx, ey, 1, sq)
    if face in ("plain", "happy"):
        #  thin brows, seen through her fringe
        p.line([(lx + 1, ey - 3), (lx + 4, ey - 4)], "hair_dd")
        p.line([(rx + 1, ey - 4), (rx + 4, ey - 3)], "hair_dd")
    if face == "happy":
        #  eyes shut in two arches, a lash at each outer end
        for x0, s in ((lx + 1, -1), (rx, 1)):
            for dx, d in ((0, 3), (1, 2), (2, 1), (3, 1), (4, 2), (5, 3)):
                p.px(x0 + dx, ey + 2 + d, "lash")
            p.px(x0 + (0 if s < 0 else 5), ey + 6, "lash")
            p.px(x0 + (-1 if s < 0 else 6), ey + 4, "lash")
    if face == "hurt":
        #  eyes screwed shut: > and <, and a tear
        for x0, s in ((lx, 1), (rx + 6, -1)):
            for k in range(5):
                d = min(k, 4 - k)
                p.px(x0 + s * (d * 2), ey + 2 + k, "lash")
                p.px(x0 + s * (d * 2 + 1), ey + 2 + k, "lash")
        p.px(rx + 6, ey + 6, "tear")
        p.rect(rx + 6, ey + 7, rx + 7, ey + 8, "tear")
        p.px(rx + 6, ey + 7, "white")
    if face != "bite":
        #  blush: a round rosy patch under the outer corner of each eye
        for bx in (lx - 1, rx + 4):
            for x, y, c in [(x, y, "blush") for x in range(4) for y in (10, 11)] + [(x, y, "blush_l") for x in (1, 2) for y in (9, 12)]:
                if p.get(bx + x, ey + y) == rgb("skin"):
                    p.px(bx + x, ey + y, c)
        p.px(mx + 1, ey + 10, "skin_d")                            # her nose: a dot
    if face == "plain":
        #  a small smile (as a shark, with a fang)
        for dx, d in ((0, 0), (1, 1), (2, 1), (3, 0)):
            p.px(mx + dx, my + d - 1, "mouth")
        if shark:
            p.px(mx + 3, my + 1, "white")
            p.px(mx + 3, my + 2, "white")
    elif face == "happy":
        #  open, with her tongue and a small fang
        p.rect(mx - 1, my - 1, mx + 4, my - 1, "mouth")
        p.rect(mx, my, mx + 3, my + 1, "mouth_in")
        p.rect(mx + 1, my + 1, mx + 2, my + 1, "tongue")
        p.px(mx + 3, my, "white")
    elif face == "hurt":
        for dx in range(-1, 5):
            p.px(mx + dx, my + (dx % 2), "mouth")
    elif face == "bite":
        #  her brows down, and her mouth most of her face: a row of teeth above and one below
        p.line([(lx, ey), (lx + 5, ey + 2)], "lash", 2)
        p.line([(rx + 5, ey), (rx, ey + 2)], "lash", 2)
        x0, x1, y0, y1 = 13, 34, ey + 11, ey + 16
        p.rect(x0, y0, x1, y1, "lash")
        p.rect(x0 + 1, y0 + 1, x1 - 1, y1 - 1, "mouth_in")
        for x in range(x0 + 1, x1):
            k = (x - x0 - 1) % 4
            if k != 3:
                p.px(x, y0 + 1, "white")                          # the upper teeth: points down
            if k == 1:
                p.px(x, y0 + 2, "white")
            k = (x - x0 + 1) % 4
            if k != 3:
                p.px(x, y1 - 1, "white")                          # the lower ones, between them
            if k == 1:
                p.px(x, y1 - 2, "white")
        for x in (x0, x1):
            p.px(x, y0, "skin")
            p.px(x, y1, "skin")


# ── the poses: where the tail goes, how the hair sways, the legs, the arms, how far down she sits, how wide and how high the skirt ──
POSES = [
    dict(name="stand", dy=0, sway=0, skirt=0, lift=0,
         tail=[(18, 50), (10, 54), (4, 51), (2.5, 44), (2.5, 36), (4, 31)],
         legs=[([(20, 52), (20, 58), (20, 62)], 1), ([(27, 52), (27, 58), (27, 62)], 1)],
         arms=[[(16, 39), (14, 44), (14, 49)], [(31, 39), (33, 44), (33, 49)]]),
    dict(name="run_a", dy=1, sway=1, skirt=1, lift=0,
         tail=[(18, 52), (11, 55), (5, 54), (1, 50)],
         legs=[([(20, 53), (15, 57), (9, 59)], -1), ([(27, 53), (31, 58), (35, 62)], 1)],
         arms=[[(16, 40), (20, 45), (25, 46)], [(31, 40), (35, 43), (38, 47)]]),
    dict(name="run_b", dy=0, sway=0.6, skirt=0, lift=0,
         tail=[(18, 50), (10, 52), (4, 48), (2, 42), (3, 37)],
         legs=[([(25, 52), (29, 56), (25, 59)], -1), ([(23, 52), (23, 58), (23, 62)], 1)],
         arms=[[(16, 39), (12, 43), (10, 47)], [(31, 39), (33, 44), (30, 47)]]),
    dict(name="rise", dy=0, sway=-0.4, skirt=0, lift=0,
         tail=[(18, 51), (11, 55), (6, 60), (3, 64)],
         legs=[([(20, 52), (17, 56), (18, 60)], 1), ([(27, 52), (31, 55), (30, 59)], 1)],
         arms=[[(16, 39), (11, 37), (8, 33)], [(31, 39), (36, 37), (39, 33)]]),
    dict(name="fall", dy=0, sway=0, skirt=3, lift=1,
         tail=[(18, 49), (11, 49), (5, 45), (3, 39), (5, 34)],
         legs=[([(20, 52), (19, 57), (18, 62)], 1), ([(27, 52), (28, 57), (30, 62)], 1)],
         arms=[[(16, 39), (10, 40), (6, 39)], [(31, 39), (37, 40), (41, 39)]]),
]
#  the rows of the sheet: the face, and whether she is a shark
ROWS = [("plain", False), ("happy", False), ("hurt", False), ("plain", True), ("bite", True)]


#  She is a chibi: a big head on a small body. The parts are drawn with the numbers of a taller girl, and put in the picture so: her body,
#  legs, arms and tail squeezed towards her feet (BODY of their height, a little narrower), her head brought down onto its shoulders, her
#  hair behind kept to her shoulders. The rows left empty over her ears (TOP) are made up for by the game, which draws the picture that much
#  bigger from her feet: so it is her head that grows.
BODY = 0.66
NECK = 37
TOP = round((CH - NECK) * (1 - BODY))


def picture(pose, face="plain", shark=False):
    p = Pic()
    dy = pose["dy"]
    small = lambda x, y: (23.5 + (x - 23.5) * 0.86, CH - (CH - y) * BODY)
    p.tf = small
    tail(p, [(x, y + dy) for x, y in pose["tail"]], shark)
    p.tf = lambda x, y: (x, y + TOP if y < 20 else 20 + TOP + (y - 20) * 0.72)
    back_hair(p, dy, pose["sway"])
    p.tf = small
    for pts, toe in pose["legs"]:
        leg(p, pts, toe, shark)
    #  the far arm behind her body, the near one in front of it
    body(p, dy, pose["skirt"], pose["lift"])
    for pts in pose["arms"]:
        arm(p, [(x, y + dy) for x, y in pts])
    p.tf = lambda x, y: (x, y + TOP)
    head(p, dy, face, shark)
    return p.outlined()


def main():
    where = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__))
    sheet = Image.new("RGBA", (CW * 5, CH * len(ROWS) * 2), (0, 0, 0, 0))
    for f, (face, shark) in enumerate(ROWS):
        for i, pose in enumerate(POSES):
            img = picture(pose, face, shark)
            sheet.paste(img, (i * CW, f * CH))
            sheet.paste(img.transpose(Image.FLIP_LEFT_RIGHT), (i * CW, (f + len(ROWS)) * CH))
    sheet = sheet.resize((sheet.width * SCALE, sheet.height * SCALE), Image.NEAREST)
    out = os.path.join(where, "peek.png")
    sheet.save(out)
    print(out, sheet.size)
    icon(where)


def icon(where):
    """vitreus-peekrun.svg, the program's icon: Peek standing on a strip of grass under a blue sky, a fish beside her. Each pixel a square."""
    img = picture(POSES[0])
    q, ox, oy = 3.25, 30, 5
    rects = []
    for y in range(CH):
        x = 0
        while x < CW:
            px = img.getpixel((x, y))
            if px[3] == 0:
                x += 1
                continue
            run = 1
            while x + run < CW and img.getpixel((x + run, y)) == px:
                run += 1
            rects.append('<rect x="%g" y="%g" width="%g" height="%g" fill="#%02x%02x%02x"/>' % (ox + x * q, oy + y * q, run * q + 0.05, q + 0.05, px[0], px[1], px[2]))
            x += run
    svg = """<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256">
  <title>Peek Run</title>
  <!-- Peek Run: Peek (the game's pixel-art cat girl, drawn by make_sprites.py) on a strip of grass, a fish to eat beside her. -->
  <defs>
    <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#6aa9e9"/><stop offset="1" stop-color="#c4e4fb"/></linearGradient>
    <clipPath id="in"><rect x="12" y="12" width="232" height="232" rx="52"/></clipPath>
  </defs>
  <rect x="12" y="12" width="232" height="232" rx="52" fill="url(#sky)"/>
  <g clip-path="url(#in)">
    <ellipse cx="196" cy="70" rx="30" ry="12" fill="#ffffff" opacity="0.9"/><circle cx="186" cy="60" r="13" fill="#ffffff" opacity="0.9"/><circle cx="204" cy="58" r="15" fill="#ffffff" opacity="0.9"/>
    <rect x="12" y="218" width="232" height="30" fill="#a8642a"/><rect x="12" y="212" width="232" height="12" rx="4" fill="#4caf50"/>
    <g shape-rendering="crispEdges">%s</g>
    <g transform="translate(206 150)"><path d="M10 0 L30 -14 L24 0 L30 14 Z" fill="#f08a2e" stroke="#2a1b33" stroke-width="3" stroke-linejoin="round"/><ellipse cx="0" cy="0" rx="20" ry="13" fill="#f08a2e" stroke="#2a1b33" stroke-width="3"/><circle cx="-9" cy="-3" r="2.6" fill="#1a1a1a"/></g>
  </g>
  <rect x="12" y="12" width="232" height="232" rx="52" fill="none" stroke="#ffffff" stroke-opacity="0.55" stroke-width="4"/>
</svg>
""" % "".join(rects)
    out = os.path.join(where, "vitreus-peekrun.svg")
    with open(out, "w") as f:
        f.write(svg)
    print(out)


if __name__ == "__main__":
    main()
