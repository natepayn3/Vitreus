#!/usr/bin/env python3
"""Draws peek.png, Peek's sheet of pictures for Peek Run: a pixel-art cat girl in a sailor uniform, 32 x 44 pixels a picture, each pixel SCALE across.

Five poses across (0 standing, 1 and 2 running, 3 rising, 4 falling) and ten rows down: her face as it is, happy (a fish), hurt; then as a shark
(a shark's hood with a fin and teeth round her face, a shark's tail), and the shark biting (her mouth wide and full of teeth); then the same five
facing left. The scene draws one with `cell: row * 5 + pose, 5, 10`. It also draws the program's icon (vitreus-peekrun.svg) from the same
map. Run it again after changing a picture:  python3 make_sprites.py  (needs Pillow; the game itself does not: both files are kept beside it).
A dark outline is drawn round each picture by itself: the maps below are only what is inside it.
"""
import os
from PIL import Image

SCALE = 6
CW, CH = 32, 44
COLORS = {
    "H": "#ff9ecf", "h": "#e06aae", "L": "#ffd3ea",      # hair (and ears, and tail): its colour, its shade, its shine
    "I": "#ffe0ee",                                      # inside an ear
    "S": "#ffe6d6", "s": "#f4bfa8", "b": "#ff9bb3",      # skin, its shade, a blush
    "k": "#3a2440", "E": "#6a4be0", "e": "#a89bf5", "p": "#2a1b4a", "W": "#ffffff",      # lashes, the eye, its lighter foot, its pupil, its glint (and socks, teeth)
    "m": "#c2476b", "M": "#8a1c3a",                      # mouth, and the inside of a shark's
    "C": "#ffffff", "c": "#d6deee",                      # shirt, and its shade
    "R": "#ff5c7a", "r": "#c23a58",                      # ribbon and bow
    "D": "#3d4f8f", "d": "#2c3a6e",                      # collar and skirt
    "B": "#7a4a3a",                                      # shoes
    "G": "#6f93b5", "g": "#cfe3f2",                      # a shark's hood and tail, and its pale underside
}
OUTLINE = "#2a1b33"


def face(mid):
    """A row of her face between her side hair: `mid` is its twenty pixels."""
    assert len(mid) == 20, mid
    return "..HHh" + mid + "hHH.."


HEAD = [
    "......HH..............HH......",
    ".....HHHH............HHHH.....",
    ".....HIIHH..........HHIIH.....",
    "....HHIIIHH........HHIIIHH....",
    "....HHIIIHHHHHHHHHHHHIIIHH....",
    "....HHHIHHHLLLLHHHHHHHIHHH....",
    "...HHHHHHLLLHHHHHHHHHHHHHHH...",
    "...HHHHHLLHHHHHHHHHHHHHHHHH...",
    "..HHHHHHHHHHHHHHHHHHHHHHHHHH..",
    "..HHHHHHHHHHHHHHHHHHHHHHHHHH..",
    "..HHHhHHHHHHhHHHHHhHHHHHhHHH..",
    "..HHhHHHSSHHhHHSSHHhHSSHHhHH..",
    "..HHhHSSSSSHHSSSSSSHSSSSHhHH..",
    face("SSSSSSSSSSSSSSSSSSSS"),
    face("SSkkkkSSSSSSSSkkkkSS"),
    face("SSEWpESSSSSSSSEWpESS"),
    face("SSEppESSSSSSSSEppESS"),
    face("SbeeeeSSSSSSSSeeeebS"),
    face("SbbSSSSSSmmSSSSSSbbS"),
    face("SSSSSSSSSSSSSSSSSSSS"),
    face("sSSSSSSSSSSSSSSSSSSs"),
    "...HHhsSSSSSSSSSSSSSSSSshHH...",
    "...HHHhssSSSSSSSSSSSSsshHHH...",
    "...HHH.hhssssSSSSsssshh.HHH...",
]
#  the rows that change for the other faces
HAPPY = {
    14: face("SSSSSSSSSSSSSSSSSSSS"),
    15: face("SSSkkSSSSSSSSSSkkSSS"),
    16: face("SSkSSkSSSSSSSSkSSkSS"),
    17: face("SbbSSSSSSSSSSSSSSbbS"),
    18: face("SbbSSSSSmmmmSSSSSbbS"),
    19: face("SSSSSSSSSmmSSSSSSSSS"),
}
HURT = {
    14: face("SSkkSSSSSSSSSSSSkkSS"),
    15: face("SSSSkkSSSSSSSSkkSSSS"),
    16: face("SSSSkkSSSSSSSSkkSSSS"),
    17: face("SSkkSSSSSSSSSSSSkkSS"),
    18: face("SSSSSSSSmmmmSSSSSSSS"),
    19: face("SSSSSSSSmSSmSSSSSSSS"),
}
#  the shark's hood: a fin, two small eyes of its own, a pale lip and a row of teeth over her fringe
HOOD = {
    0: "..............GG..............",
    1: ".............GGG..............",
    2: "............GGGG..............",
    3: "...........GGGGG..............",
    4: "......GGGGGGGGGGGGGGGGGG......",
    5: "....GGGGGGGGGGGGGGGGGGGGGG....",
    6: "...GGGGGGGGGGGGGGGGGGGGGGGG...",
    7: "...GGGkGGGGGGGGGGGGGGGGkGGG...",
    8: "..GGGGGGGGGGGGGGGGGGGGGGGGGG..",
    9: "..GGgggggggggggggggggggggGGG..",
    10: "..GGWHWHWHWHWHWHWHWHWHWHWHGG..",
    18: face("SbbSSSSSSmWSSSSSSbbS"),                    # and a fang
}
#  biting: her brows down, and her mouth most of her face, a row of teeth above and one below
BITE = {
    13: face("SSkkSSSSSSSSSSSSkkSS"),
    14: face("SSSkkkSSSSSSSSkkkSSS"),
    15: face("SSEWpESSSSSSSSEWpESS"),
    16: face("SSEppESSSSSSSSEppESS"),
    17: face("SSkkkkkkkkkkkkkkkkSS"),
    18: face("SkWWWWWWWWWWWWWWWWkS"),
    19: face("SkMWMWMWMWMWMWMWMMkS"),
    20: face("skMMMMMMMMMMMMMMMMks"),
    21: "...HHhskMWMWMWMWMWMWMMkshHH...",
    22: "...HHHhskWWWWWWWWWWWWkshHHH...",
    23: "...HHH.hhskkkkkkkkkkshh.HHH...",
}
BOW = (5, 22, ["RR.RR", "RRrRR", "RR.RR"])               # in her hair, by an ear: its row, its column
BODY = [
    "...HHH......sSSSSs......HHH...",
    "...HHH...DDDDCRRCDDDD...HHH...",
    "...Hh...SCDDDRRRRDDDCS...hH...",
    "...Hh...SCCDDCRRCDDCCS...hH...",
    "...h....SCCCCCRRCCCCCS....h...",
    "........sCCCCCCCCCCCCs........",
    ".........DDDDDDDDDDDD.........",
    "........DDdDDDdDDDdDDD........",
    ".......DDDdDDDdDDDdDDDD.......",
    ".......dDDdDDDdDDDdDDDd.......",
]
BODY_UP = [                                              # arms up, as she rises
    "...HHH......sSSSSs......HHH...",
    "...HHH.S.DDDDCRRCDDDD.S.HHH...",
    "...Hh..SSCDDDRRRRDDDCSS..hH...",
    "...Hh....CCDDCRRCDDCC....hH...",
    "...h.....CCCCCRRCCCCC.....h...",
    ".........CCCCCCCCCCCC.........",
    ".........DDDDDDDDDDDD.........",
    "........DDdDDDdDDDdDDD........",
    ".......DDDdDDDdDDDdDDDD.......",
    ".......dDDdDDDdDDDdDDDd.......",
]
BODY_OUT = [                                             # arms out and the skirt wide, as she falls
    "...HHH......sSSSSs......HHH...",
    "...HHH...DDDDCRRCDDDD...HHH...",
    "...Hh.SSSCDDDRRRRDDDCSSS.hH...",
    "...Hh....CCDDCRRCDDCC....hH...",
    "...h.....CCCCCRRCCCCC.....h...",
    ".........CCCCCCCCCCCC.........",
    ".........DDDDDDDDDDDD.........",
    ".......DDDdDDDdDDDdDDDD.......",
    "......DDDdDDDDdDDDDdDDDD......",
    ".....dDDDdDDDDDdDDDDdDDDd.....",
]
LEGS = {
    "stand": ["..........SSS....SSS..........", "..........SSS....SSS..........", "..........DDD....DDD..........", "..........WWW....WWW..........",
              "..........WWc....WWc..........", "..........WWc....WWc..........", "..........BBB....BBBB.........", "..........BBB....BBBB........."],
    "run_a": ["..........SSS....SSS..........", ".........SSS......SSS.........", "........DDD........DDD........", ".......WWW..........WWW.......",
              "......WWc...........WWc.......", ".....BBB............BBBB......"],
    "run_b": ["............SSSS..............", "............SSSS..............", "............DDDD..............", "...........WWWWW..............",
              "..........WW.WWW..............", ".........BB..WWc..............", ".............BBBB.............", ".............BBBB............."],
    "rise":  [".........SSS......SSS.........", "........SSS........SSS........", "........DDD........DDD........", "........WWW........WWW........",
              "........BBB........BBBB......."],
    "fall":  [".........SSS......SSS.........", ".........SSS......SSS.........", ".........DDD......DDD.........", ".........WWW......WWW.........",
              ".........WWc......WWc.........", ".........WWc......WWc.........", ".........BBB......BBBB........", ".........BBB......BBBB........"],
}
TAIL_UP = (26, ["LL", "HLL", "HHH", ".HHH", ".HHHH", "..HHHH", "...HHHHH", "....HHHHH"])
TAIL_OUT = (30, ["LL", "HHHH", ".HHHHHH", "...HHHHHH", ".....HHH"])
TAIL_DOWN = (31, ["....HHHHH", "..HHHHH", ".HHHH", "HHH", "HLL", "LL"])
#  a shark's, in each tail's place: a thick stem and a forked fin
FIN_UP = (25, ["GG", "GGG...G", ".GGG.GG", "..GGGGG", "..GGGG", "...GGGG", "....GGGGG", ".....GGGG", "......GGG"])
FIN_OUT = (28, ["GG", "GGG", ".GGGG", "GGGGGGG", "GG.GGGGGG", "......GGG"])
FIN_DOWN = (31, ["......GGG", "....GGGGG", ".GGGGGG", "GGGGG", "GG.GGG", "....GG", "....GG"])

#  pose: the body, the legs, the tail (hers, a shark's), and how far down everything above the legs sits
POSES = [
    (BODY, "stand", TAIL_UP, FIN_UP, 0),
    (BODY, "run_a", TAIL_OUT, FIN_OUT, 1),
    (BODY, "run_b", TAIL_UP, FIN_UP, 0),
    (BODY_UP, "rise", TAIL_DOWN, FIN_DOWN, 0),
    (BODY_OUT, "fall", TAIL_UP, FIN_UP, 0),
]
#  the rows of the sheet: the face, and whether she is a shark
ROWS = [(None, False), (HAPPY, False), (HURT, False), (None, True), (BITE, True)]


def blit(grid, rows, x, y):
    for r, line in enumerate(rows):
        for c, ch in enumerate(line):
            if ch != "." and 0 <= y + r < CH and 0 <= x + c < CW:
                grid[y + r][x + c] = ch


def picture(pose, face_rows=None, shark=False):
    body, legs, tail, fin, drop = pose
    grid = [["."] * CW for _ in range(CH)]
    head = list(HEAD)
    for row, line in (face_rows or {}).items():
        head[row] = line
    if shark:
        for row, line in HOOD.items():
            if row < 11 or row not in (face_rows or {}):
                head[row] = line
        #  the hood comes down her sides, over the outer hair
        for row in range(11, len(head)):
            line = head[row]
            head[row] = "".join("G" if ch == "H" and (i <= 3 or i >= 26) else ch for i, ch in enumerate(line))
    for line in head + body:
        assert len(line) == 30, line
    part = fin if shark else tail
    blit(grid, part[1], 1, 1 + part[0] + drop)
    blit(grid, LEGS[legs], 1, 1 + 34)
    blit(grid, body, 1, 1 + 24 + drop)
    blit(grid, head, 1, 1 + drop)
    if not shark:
        blit(grid, BOW[2], 1 + BOW[1], 1 + BOW[0] + drop)
    img = Image.new("RGBA", (CW, CH), (0, 0, 0, 0))
    for y in range(CH):
        for x in range(CW):
            ch = grid[y][x]
            if ch != ".":
                img.putpixel((x, y), tuple(int(COLORS[ch][i:i + 2], 16) for i in (1, 3, 5)) + (255,))
            elif any(0 <= y + dy < CH and 0 <= x + dx < CW and grid[y + dy][x + dx] != "." for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1))):
                img.putpixel((x, y), tuple(int(OUTLINE[i:i + 2], 16) for i in (1, 3, 5)) + (255,))
    return img


def main():
    sheet = Image.new("RGBA", (CW * 5, CH * len(ROWS) * 2), (0, 0, 0, 0))
    for f, (face_rows, shark) in enumerate(ROWS):
        for p, pose in enumerate(POSES):
            img = picture(pose, face_rows, shark)
            sheet.paste(img, (p * CW, f * CH))
            sheet.paste(img.transpose(Image.FLIP_LEFT_RIGHT), (p * CW, (f + len(ROWS)) * CH))
    sheet = sheet.resize((sheet.width * SCALE, sheet.height * SCALE), Image.NEAREST)
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "peek.png")
    sheet.save(out)
    print(out, sheet.size)
    icon()


def icon():
    """vitreus-peekrun.svg, the program's icon: Peek standing on a strip of grass under a blue sky, a fish beside her. Each pixel a square."""
    img = picture(POSES[0], None)
    q, ox, oy = 5, 30, 5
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
            rects.append('<rect x="%d" y="%d" width="%d" height="%d" fill="#%02x%02x%02x"/>' % (ox + x * q, oy + y * q, run * q, q, px[0], px[1], px[2]))
            x += run
    svg = """<svg xmlns="http://www.w3.org/2000/svg" width="256" height="256" viewBox="0 0 256 256">
  <title>Peek Run</title>
  <!-- Peek Run: Peek (the game's pixel-art cat girl, drawn from make_sprites.py's own map) on a strip of grass, a fish to eat beside her. -->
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
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "vitreus-peekrun.svg")
    with open(out, "w") as f:
        f.write(svg)
    print(out)


if __name__ == "__main__":
    main()
