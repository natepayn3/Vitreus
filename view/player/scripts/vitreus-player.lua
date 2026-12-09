-- View's controls for videos: what view/view.plm draws for pictures, drawn by mpv (ASS on its OSD) in the shell's colours and look.
--
-- bin/vitreus-view starts mpv with view/player as its config folder and passes the palette (../palette.plm, the theme's colours) and the look
-- (Settings > Theme, as View asks it of Vitreus) as script-opts: 0 Glass, 1 Retro (square corners, a dark outline, a hard shadow), 2 UwU (candy
-- plastic, a thick grape outline, a hard pink shadow), 3 Cyber (near-black glass, a neon hairline, corner brackets), 4 Doodle (paper, an ink
-- outline, a solid ink shadow).
--
-- What it draws: the name's chip at the top left (which of how many, the size, how long), and the pill at the bottom: the one before, play/pause,
-- the timeline along its top, as long as the pill (a click goes there, a drag scrubs): a strip of film, the video's own pictures from its start to
-- its end between two rows of sprocket holes (a file on this computer; a link keeps the pencil slider), and under it the one before, play/pause,
-- the one after, the time, the sound and its slider, subtitles, the speed, looping, the details and full screen. They show
-- while the pointer moves, while it is over them and while the video is paused, and fade out after a moment of stillness.
-- A click on the video plays or pauses it, a double click fills the screen; the wheel seeks (over the sound, it is the volume).

local mp = require "mp"
local opts = {
    look = 0,
    ink = "dfefdf", faint = "dfe4ea", mint = "e9e4d1", minthi = "faf9f5", onmint = "10161a",
    tint = "2f4056", panel = "3c526d", deep = "1a232f", alert = "d1be94",
    shell = "",            -- the shell's folder (Peek's button opens Files from it)
    palette = "",          -- the shell's palette.plm: watched, so a new theme (or a new wallpaper's colours) reaches a video that is already playing
}
require("mp.options").read_options(opts, "vitreus-player")
local look = math.max(0, math.min(4, math.floor(tonumber(opts.look) or 0)))

-- ── colours ──
local function rgb(hex)
    hex = tostring(hex):gsub("^#", "")
    return tonumber(hex:sub(1, 2), 16) or 0, tonumber(hex:sub(3, 4), 16) or 0, tonumber(hex:sub(5, 6), 16) or 0
end
local function mix(a, b, t)
    local r1, g1, b1 = rgb(a)
    local r2, g2, b2 = rgb(b)
    return string.format("%02x%02x%02x", math.floor(r1 + (r2 - r1) * t + 0.5), math.floor(g1 + (g2 - g1) * t + 0.5), math.floor(b1 + (b2 - b1) * t + 0.5))
end
local function ass(hex)                                  -- ASS writes colours blue, green, red
    local r, g, b = rgb(hex)
    return string.format("&H%02X%02X%02X&", b, g, r)
end
local C = {
    ink = opts.ink, faint = opts.faint, mint = opts.mint, minthi = opts.minthi, onmint = opts.onmint,
    tint = opts.tint, panel = opts.panel, deep = opts.deep, alert = opts.alert,
    candy = "ffcfe8", pink_shadow = mix(opts.deep, "ff6ec7", 0.75), black = "000000",
}
-- the colours that come from the theme, and those worked out from them
local THEMED = { "ink", "faint", "mint", "minthi", "onmint", "tint", "panel", "deep", "alert" }
local function derive()
    C.pink_shadow = mix(C.deep, "ff6ec7", 0.75)
    -- the bars beside a video: the theme's deep colour, nearly black (on Cyber its deep is magenta, and its tint is the near-black instead)
    mp.set_property("background-color", "#" .. mix(look == 3 and C.tint or C.deep, C.black, 0.75))
end
derive()

-- ── the state ──
local st = {
    w = 0, h = 0, s = 1,                 -- the OSD's size and the monitor's scale
    mx = -1, my = -1, inside = false,    -- the pointer
    moved = 0,                           -- when it last moved
    shown = 0,                           -- how shown the controls are (0 to 1), and where that is going
    want = 1,
    hits = {},                           -- what is under the pointer: { x, y, w, h, id }
    hover = nil,
    drag = nil,                          -- "seek" or "vol" while the button is held on one
    toast = nil, toast_until = 0,
    info = false,
    err = nil,
    click_timer = nil,
}
local overlay = mp.create_osd_overlay("ass-events")
local SPEEDS = { 0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 3 }

local function now() return mp.get_time() end
local function prop(name, default)
    local v = mp.get_property_native(name)
    if v == nil then return default end
    return v
end

-- ── drawing helpers: everything is drawn with absolute coordinates from \pos(0,0) ──
local function alpha(o)                                  -- an opacity (0 to 1), times how shown the controls are, as ASS's alpha (0 is opaque)
    local a = 255 - math.floor(255 * math.max(0, math.min(1, o)) + 0.5)
    return string.format("&H%02X&", a)
end
local function n(v) return string.format("%.1f", v) end
local function rr(x, y, w, h, r)
    r = math.max(0, math.min(r, w / 2, h / 2))
    local k = r * 0.4477
    return table.concat({
        "m", n(x + r), n(y), "l", n(x + w - r), n(y),
        "b", n(x + w - k), n(y), n(x + w), n(y + k), n(x + w), n(y + r),
        "l", n(x + w), n(y + h - r),
        "b", n(x + w), n(y + h - k), n(x + w - k), n(y + h), n(x + w - r), n(y + h),
        "l", n(x + r), n(y + h),
        "b", n(x + k), n(y + h), n(x), n(y + h - k), n(x), n(y + h - r),
        "l", n(x), n(y + r),
        "b", n(x), n(y + k), n(x + k), n(y), n(x + r), n(y),
    }, " ")
end
-- a filled shape: fill colour and opacity, outline width, colour and opacity, blur
local function shape(path, fill, fo, bw, bc, bo, blur)
    return string.format("{\\an7\\pos(0,0)\\shad0\\bord%s\\blur%s\\1c%s\\1a%s\\3c%s\\3a%s\\p1}%s{\\p0}",
        n(bw or 0), n(blur or 0), ass(fill), alpha(fo * st.shown), ass(bc or fill), alpha((bo or 0) * st.shown), path)
end
-- a line: a path there and back again, with no fill and an outline half as wide as the line
local function stroke(pts, width, colour, o)
    local f = { "m", n(pts[1][1]), n(pts[1][2]) }
    for i = 2, #pts do f[#f + 1] = "l"; f[#f + 1] = n(pts[i][1]); f[#f + 1] = n(pts[i][2]) end
    for i = #pts - 1, 1, -1 do f[#f + 1] = "l"; f[#f + 1] = n(pts[i][1]); f[#f + 1] = n(pts[i][2]) end
    return string.format("{\\an7\\pos(0,0)\\shad0\\bord%s\\blur0.6\\1a&HFF&\\3c%s\\3a%s\\p1}%s{\\p0}",
        n(width / 2), ass(colour), alpha(o * st.shown), table.concat(f, " "))
end
local function arc(cx, cy, r, a0, a1, steps)
    local pts = {}
    for i = 0, steps do
        local a = math.rad(a0 + (a1 - a0) * i / steps)
        pts[#pts + 1] = { cx + r * math.cos(a), cy + r * math.sin(a) }
    end
    return pts
end
local function esc(t) return (tostring(t):gsub("\\", "\\\\"):gsub("{", "\\{"):gsub("}", "\\}"):gsub("\n", " ")) end
local function text(x, y, an, size, colour, o, words, bold)
    return string.format("{\\an%d\\pos(%s,%s)\\fn%s\\fs%s\\b%d\\bord0\\shad0\\blur0\\1c%s\\1a%s}%s",
        an, n(x), n(y), "Space Grotesk", n(size), bold and 1 or 0, ass(colour), alpha(o * st.shown), esc(words))
end

-- ── a card in the look: View's Mat (view.plm), as near as ASS gets ──
local function card(out, x, y, w, h, r, o)
    o = o or 1
    if look == 0 then
        out[#out + 1] = shape(rr(x, y + 7 * st.s, w, h, r), C.black, 0.32 * o, 0, nil, 0, 14 * st.s)
        out[#out + 1] = shape(rr(x, y, w, h, r), C.tint, 0.86 * o, 1 * st.s, C.ink, 0.16 * o)
    elseif look == 1 then
        r = math.min(r, 7 * st.s)
        out[#out + 1] = shape(rr(x + 4 * st.s, y + 5 * st.s, w, h, r), C.deep, 0.55 * o)
        out[#out + 1] = shape(rr(x, y, w, h, r), C.tint, o, 1.7 * st.s, C.deep, o)
    elseif look == 2 then
        out[#out + 1] = shape(rr(x + 4 * st.s, y + 5 * st.s, w, h, r), C.pink_shadow, 0.9 * o)
        out[#out + 1] = shape(rr(x, y, w, h, r), C.candy, o, 3 * st.s, C.deep, o)
    elseif look == 3 then
        r = 5 * st.s
        out[#out + 1] = shape(rr(x, y, w, h, r), mix(C.tint, C.black, 0.8), 0.92 * o, 1.2 * st.s, C.mint, 0.9 * o)
        local b = 12 * st.s
        for c = 0, 3 do
            local bx = (c % 2 == 0) and x - 5 * st.s or x + w + 5 * st.s
            local by = (c < 2) and y - 5 * st.s or y + h + 5 * st.s
            local sx = (c % 2 == 0) and 1 or -1
            local sy = (c < 2) and 1 or -1
            out[#out + 1] = stroke({ { bx, by + sy * b }, { bx, by }, { bx + sx * b, by } }, 2 * st.s, C.deep, o)
        end
    else
        r = 4 * st.s
        out[#out + 1] = shape(rr(x + 4 * st.s, y + 4 * st.s, w, h, r), C.ink, o)
        out[#out + 1] = shape(rr(x, y, w, h, r), C.tint, o, 2.4 * st.s, C.ink, o)
    end
end
local function corner(r) return ({ [0] = r, [1] = math.min(r, 7 * st.s), [2] = r, [3] = 5 * st.s, [4] = 4 * st.s })[look] end

-- ── the shell's pencil slider (PSlider in vitreus.plm), as near as ASS gets ──
-- The track pinched in two round the knob, so the level and what is left read as two shapes, each with round outer ends and tighter corners at the cut,
-- each outlined twice in pencil (the second pass fainter and a hair off), still and a little crooked at rest and redrawn five times a second under the
-- pointer; the level coloured in with up-and-down pencil columns (pencilhatch.wgsl, point for point), grey when the sound is off; the knob a pencil ring
-- squeezed into a rounded upright bar. Doodle fills the pieces (the level, and a cream track) and draws them in one thick ink line.
local DD_CREAM = "fffdf6"
local function wob(fr, speed, phase) return math.sin(math.rad((fr * speed + phase) % 360)) end
-- the outline of a rounded box from xa to xb round y, h tall, corner rl on its left and rr on its right, as points, each moved by the pencil (jt, fr, seed)
local function seg_points(xa, xb, y, h, rl, rr_, jt, fr, sd)
    local t, b = y - h / 2, y + h / 2
    local pts = {}
    local function corner(cx, cy, r, a0)
        for i = 0, 4 do
            local a = math.rad(a0 + 90 * i / 4)
            pts[#pts + 1] = { cx + r * math.cos(a), cy + r * math.sin(a) }
        end
    end
    corner(xb - rr_, t + rr_, rr_, -90)
    corner(xb - rr_, b - rr_, rr_, 0)
    corner(xa + rl, b - rl, rl, 90)
    corner(xa + rl, t + rl, rl, 180)
    for i, q in ipairs(pts) do
        q[1] = q[1] + jt * wob(fr, 47 + (i * 7) % 31, sd + i * 61)
        q[2] = q[2] + jt * wob(fr, 52 + (i * 11) % 29, sd + i * 61 + 31)
    end
    pts[#pts + 1] = { pts[1][1], pts[1][2] }
    return pts
end
local function pencil_seg(out, xa, xb, y, h, rl, rr_, hot, sd, o, fill)
    local s = st.s
    if xb - xa < 1 then return end
    rl = math.max(0, math.min(rl, (xb - xa) / 2)); rr_ = math.max(0, math.min(rr_, (xb - xa) / 2))
    if look == 4 then
        if fill then out[#out + 1] = shape(rr(xa, y - h / 2, xb - xa, h, math.min(rl, rr_)), fill, 1) end
        out[#out + 1] = stroke(seg_points(xa, xb, y, h, rl, rr_, 0, 0, sd), 3.2 * s, C.ink, math.min(o, 1))
        return
    end
    local fr = hot and math.floor(now() * 5) or 0
    local jt = (0.18 + (hot and 0.25 or 0)) * s
    out[#out + 1] = stroke(seg_points(xa, xb, y, h, rl, rr_, jt, fr, sd), 1.5 * s, C.ink, math.min(0.6 * o, 1))
    local faint = seg_points(xa, xb, y, h, rl, rr_, jt, fr, sd + 2440)
    for _, q in ipairs(faint) do q[1] = q[1] + 0.35 * s; q[2] = q[2] + 0.28 * s end
    out[#out + 1] = stroke(faint, 1.05 * s, C.ink, 0.2 * o)
end
-- pencilhatch.wgsl's columns: down, up, up, down, each leaning a little, folded onto the level's end
local function hatch(out, xs, xe, y, h, sp, hot, colour, o)
    local s = st.s
    if xe - xs < 1 then return end
    local fr = hot and math.floor(now() * 5) or 0
    local jt = (0.18 + (hot and 0.25 or 0)) * s
    for pass = 0, 1 do
        local pts = {}
        local cols = math.floor((xe - xs) / sp) + 1
        for j = 0, cols * 2 - 1 do
            local col, half, q = math.floor(j / 2), j % 2, j % 4
            local sx = (q == 0 or q == 3) and 1 or -1
            local ax = (pass == 1 and 50 or 0) + 67 * col + 41 * half
            local ay = (pass == 1 and 90 or 0) + 29 * col + 73 * half
            local x = math.min(xs + col * sp, xe) + h * 0.1 * sx + h * 0.02 * math.sin(math.rad(ax % 360)) + jt * wob(fr, 43 + (7 * j) % 31, 97 * j)
            local yy = y - h * 0.38 * sx + h * 0.05 * math.sin(math.rad(ay % 360)) + jt * wob(fr, 48 + (7 * j) % 31, 97 * j + 60)
            if pass == 1 then x = x + 0.3 * s; yy = yy + 0.25 * s end
            pts[#pts + 1] = { x, yy }
        end
        if #pts >= 2 then
            out[#out + 1] = stroke(pts, (pass == 0 and 1.1 or 0.8) * s, colour, (pass == 0 and 0.5 or 0.22) * o)
        end
    end
end
-- the whole slider: x0 its left end, y its middle, w its length, lv the level (0 to 1), hot under the pointer, mute grey
local function pslider(out, x0, y, w, lv, hot, mute, sd)
    local s = st.s
    local h = 11 * s
    local kmin, kmax = x0 + h * 0.6, x0 + w - h * 0.6
    local kx = math.max(kmin, math.min(kmax, x0 + w * lv))
    local kw = h * 0.78
    local kh = h * 2.0
    local kl, kq = kx - kw / 2, kx + kw / 2
    local g = 3 * s
    local lb, ra = kl - g, kq + g
    local ri = h * 0.26
    local lcol = mute and C.faint or C.mint
    if lb - x0 > h * 0.6 then
        pencil_seg(out, x0, lb, y, h, h / 2, ri, hot, sd + 15900, 1, lcol)
        local xs = x0 + h * 0.5
        local xe = math.max(math.min(x0 + w * lv - h * 0.1, lb - h * 0.2), xs)
        if look ~= 4 then hatch(out, xs, xe, y, h, math.max(2.5 * s, (w - h) / 86), hot, lcol, mute and 0.45 or 1) end
    end
    if x0 + w - ra > h * 0.6 then pencil_seg(out, ra, x0 + w, y, h, ri, h / 2, hot, sd + 24100, 1, DD_CREAM) end
    -- the knob
    out[#out + 1] = shape(rr(kl, y - kh / 2, kw, kh, kw * 0.45), look == 4 and DD_CREAM or C.ink, look == 4 and 1 or 0.14)
    pencil_seg(out, kl, kq, y, kh, kw * 0.45, kw * 0.45, hot, sd + 31700, 1.5)
end

-- ── icons: View's own (view.plm, `Tb`), line for line: drawn about their middle (x, y), in pixels times the scale, thin round-ended lines in ink ──
local function icon(out, name, x, y, colour, o)
    local s = st.s
    local function P(px, py) return { x + px * s, y + py * s } end
    local function line(w, ...)
        local pts = {}
        for _, q in ipairs({ ... }) do pts[#pts + 1] = P(q[1], q[2]) end
        out[#out + 1] = stroke(pts, w * s, colour, o)
    end
    local function ring(cx, cy, r, w, a0, a1)
        out[#out + 1] = stroke(arc(x + cx * s, y + cy * s, r * s, a0 or 0, a1 or 360, 32), w * s, colour, o)
    end
    local function solid(...)
        local f = {}
        for i, q in ipairs({ ... }) do
            local pt = P(q[1], q[2])
            f[#f + 1] = (i == 1) and "m" or "l"; f[#f + 1] = n(pt[1]); f[#f + 1] = n(pt[2])
        end
        out[#out + 1] = shape(table.concat(f, " "), colour, o, 0.4 * s, colour, o)
    end
    local function bar(cx, cy, w, h, r)
        out[#out + 1] = shape(rr(x + (cx - w / 2) * s, y + (cy - h / 2) * s, w * s, h * s, r * s), colour, o)
    end
    if name == "prev" then line(2.6, { 4, -8 }, { -4, 0 }, { 4, 8 })
    elseif name == "next" then line(2.6, { -4, -8 }, { 4, 0 }, { -4, 8 })
    elseif name == "play" then solid({ -4.5, -7.5 }, { 7.5, 0 }, { -4.5, 7.5 })
    elseif name == "pause" then bar(-3.5, 0, 3.6, 14, 1); bar(3.5, 0, 3.6, 14, 1)
    elseif name == "replay" then                                   -- View's «turn left»: three quarters of a circle, its head at the top
        ring(0, 0, 7, 2.2, -90, 180)
        line(2.2, { 3.5, -10.5 }, { 0, -7 }, { 3.5, -3.5 })
    elseif name == "vol" or name == "vol0" or name == "mute" then
        line(2, { -8, -3 }, { -4.5, -3 }, { 0.5, -7.5 }, { 0.5, 7.5 }, { -4.5, 3 }, { -8, 3 }, { -8, -3 })
        if name == "mute" then
            line(2, { 4, -3.5 }, { 9.5, 3.5 })
            line(2, { 9.5, -3.5 }, { 4, 3.5 })
        else
            ring(1, 0, 4.5, 2, -42, 42)
            if name == "vol" then ring(1, 0, 8.5, 2, -42, 42) end
        end
    elseif name == "full" or name == "unfull" then                 -- View's «fit»: four corners (pointing out to fill, in to leave)
        for c = 0, 3 do
            local sx = (c % 2 == 0) and -1 or 1
            local sy = (c < 2) and -1 or 1
            if name == "full" then
                line(2.2, { sx * 8, sy * 8 - sy * 5 }, { sx * 8, sy * 8 }, { sx * 8 - sx * 5, sy * 8 })
            else
                line(2.2, { sx * 3, sy * 8 }, { sx * 3, sy * 3 }, { sx * 8, sy * 3 })
            end
        end
    elseif name == "subs" then                                     -- a screen (as View's «wallpaper») with two lines of words on it
        out[#out + 1] = shape(rr(x - 9.5 * s, y - 6.5 * s, 19 * s, 13 * s, 2 * s), colour, 0, 1 * s, colour, o)
        line(2, { -5.5, 1.5 }, { -1.5, 1.5 })
        line(2, { 1, 1.5 }, { 5.5, 1.5 })
        line(2, { -5.5, -2 }, { 3, -2 })
    elseif name == "loop" then                                     -- two arrows going round
        line(2.1, { -7.5, 1.5 }, { -7.5, -4 }, { 6.5, -4 })
        line(2.1, { 3.5, -7 }, { 6.5, -4 }, { 3.5, -1 })
        line(2.1, { 7.5, -1.5 }, { 7.5, 4 }, { -6.5, 4 })
        line(2.1, { -3.5, 1 }, { -6.5, 4 }, { -3.5, 7 })
    elseif name == "cast" then                                     -- a screen, its corner below on the left giving way to waves going out to it
        line(2.1, { -9.5, -2 }, { -9.5, -7 }, { 9.5, -7 }, { 9.5, 7 }, { 2.5, 7 })
        ring(-9.5, 7, 4.5, 2, -90, 0)
        ring(-9.5, 7, 8.5, 2, -90, 0)
        out[#out + 1] = shape(rr(x - 10.5 * s, y + 6 * s, 2.2 * s, 2.2 * s, 1.1 * s), colour, o)
    elseif name == "close" then line(2.6, { -6, -6 }, { 6, 6 }); line(2.6, { 6, -6 }, { -6, 6 })
    elseif name == "info" then                                     -- an i in a ring
        ring(0, 0, 8.5, 2)
        bar(0, 2, 2.4, 7, 1)
        out[#out + 1] = shape(rr(x - 1.5 * s, y - 5.5 * s, 3 * s, 3 * s, 1.5 * s), colour, o)
    end
end

-- ── what is said about the video ──
local function clock(t)
    t = math.max(0, math.floor(t or 0))
    local h, m, s = math.floor(t / 3600), math.floor(t / 60) % 60, t % 60
    if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
    return string.format("%d:%02d", m, s)
end
local function say(words, secs)
    st.toast = words
    st.toast_until = now() + (secs or 1.6)
    st.moved = now()
end
local function tracks(kind)
    local list = {}
    for _, t in ipairs(prop("track-list", {})) do if t.type == kind then list[#list + 1] = t end end
    return list
end
local function track_name(t)
    if not t then return "off" end
    local bits = {}
    if t.title then bits[#bits + 1] = t.title end
    if t.lang then bits[#bits + 1] = t.lang end
    if #bits == 0 then bits[1] = "track " .. t.id end
    return table.concat(bits, " · ")
end
local function selected(kind)
    for _, t in ipairs(tracks(kind)) do if t.selected then return t end end
end

-- ── the picture of it all ──
local render
local function hit(x, y, w, h, id) st.hits[#st.hits + 1] = { x = x, y = y, w = w, h = h, id = id } end

-- ── while casting, the player is the TV's remote: what it shows is the TV's (asked every second, `catt info`), what it is told goes to the TV ──
local tv = { on = false }
local function tv_now()                                   -- where the TV is now: the last answer, and the time since, while it plays
    if not tv.dur then return tv.pos or 0 end
    if tv.paused then return tv.pos or 0 end
    return math.min(tv.dur, (tv.pos or 0) + (now() - (tv.at or now())))
end

-- ── music, and anything else with sound and no pictures ──
local mu = require "mp.utils"
-- A file with no pictures of its own (a song with no cover in it) is given one to look at: its sound from its start to its end, drawn once
-- (ffmpeg's showwavespic) in the theme's mint on its deep colour, as wide as the window: a timeline of it. Over that, as it plays (draw_wave,
-- below): what is still to come is dimmed, and a line stands where it has got to; a click on the wave goes there. A song with a cover shows
-- its cover, as mpv does. Decided as each file is opened, before it plays: the one after it in the list may be the other kind. A song that
-- ffmpeg cannot draw (or one from the web) has its sound drawn as it plays instead (showwaves).
local wave = { on = false, n = 0 }
local WAVE_W, WAVE_H, WAVE_BAND = 1180, 664, 420             -- the picture, and how much of its height the wave has (in its middle)
local function sound_only()
    local has_sound = false
    for _, t in ipairs(mp.get_property_native("track-list") or {}) do
        if t.type == "video" then return false end
        if t.type == "audio" then has_sound = true end
    end
    return has_sound
end
local function wave_bg() return mix(look == 3 and C.tint or C.deep, C.black, 0.6) end
local function wave_drop()
    if wave.file then os.remove(wave.file); wave.file = nil end
end
mp.add_hook("on_preloaded", 50, function()
    local graph = ""
    wave.on = false
    if sound_only() then
        local size = WAVE_W .. "x" .. WAVE_H
        local path = mp.get_property("path", "")
        local made
        if path ~= "" and not path:find("^%a[%w+.-]*://") then
            if path:sub(1, 1) ~= "/" then path = mu.join_path(mp.get_property("working-directory", ""), path) end
            wave_drop()
            wave.n = wave.n + 1
            local png = string.format("%s/vitreus-view-wave-%d-%d.png", os.getenv("XDG_RUNTIME_DIR") or "/tmp", mu.getpid(), wave.n)
            local r = mp.command_native({ name = "subprocess", playback_only = false, capture_stderr = true, args = { "ffmpeg", "-v", "error", "-y", "-i", path,
                "-filter_complex", "aformat=channel_layouts=mono,showwavespic=s=" .. WAVE_W .. "x" .. WAVE_BAND .. ":scale=sqrt:colors=0x" .. C.mint,
                "-frames:v", "1", png } })
            if r and r.status == 0 then made = png; wave.file = png end
        end
        if made then
            -- (the picture's times are the sound's: a wave drawn as it plays, painted over, with the whole one laid on it)
            graph = "[aid1]asplit[ao][w];[w]showwaves=s=" .. size .. ":rate=30,format=rgb24,drawbox=c=0x" .. wave_bg() .. ":t=fill[bg];"
                .. "movie=" .. made .. "[wv];[bg][wv]overlay=y=" .. math.floor((WAVE_H - WAVE_BAND) / 2) .. "[vo]"
            wave.on = true
        else
            graph = "[aid1]asplit[ao][w];[w]aformat=channel_layouts=mono,showwaves=s=" .. size .. ":mode=cline:rate=30:scale=sqrt:colors=0x" .. C.mint .. "[wv];"
                .. "color=c=0x" .. wave_bg() .. ":s=" .. size .. ":r=30[bg];[bg][wv]overlay=shortest=1[vo]"
        end
    end
    if mp.get_property("lavfi-complex", "") ~= graph then mp.set_property("lavfi-complex", graph) end
end)
mp.register_event("shutdown", wave_drop)
-- where the wave is in the window (the picture keeps its shape: bars beside it or over and under it), or nothing while there is none
local function wave_rect()
    if not wave.on then return nil end
    local d = mp.get_property_native("osd-dimensions") or {}
    local x, y = d.ml or 0, d.mt or 0
    local w, h = (d.w or 0) - x - (d.mr or 0), (d.h or 0) - y - (d.mb or 0)
    if w <= 0 or h <= 0 then return nil end
    local band = h * WAVE_BAND / WAVE_H
    return x, y + (h - band) / 2, w, band, y, h
end
local function draw_wave(out)
    local x, y, w, h, top, tall = wave_rect()
    local dur = mp.get_property_number("duration", 0)
    if not x or dur <= 0 then return end
    local k = math.max(0, math.min(1, mp.get_property_number("time-pos", 0) / dur))
    local at = x + w * k
    -- (the whole height of the picture, so that what is to come is one darker ground and not a box on it)
    if k < 1 then out[#out + 1] = shape(rr(at, top, x + w - at, tall, 0), wave_bg(), 0.66) end
    out[#out + 1] = shape(rr(at - st.s, y - 6 * st.s, 2 * st.s, h + 12 * st.s, st.s), C.ink, 0.95)
end
-- a click on the wave: to there in the song
local function wave_click(mx, my)
    local x, y, w, h = wave_rect()
    local dur = mp.get_property_number("duration", 0)
    if not x or dur <= 0 or mx < x or mx > x + w or my < y or my > y + h then return false end
    mp.commandv("seek", tostring((mx - x) / w * dur), "absolute+exact")
    return true
end

-- ── the film: the video's own pictures along the timeline ──
-- ASS cannot draw a picture, so each one is made by ffmpeg (the frame at its place in the video, already the size it is drawn, as raw BGRA in the
-- runtime folder) and laid over the controls with mpv's overlay-add; so is the playhead, which has to lie over them. Three are made at a time, and
-- again when the room for them changes (another video, another window size). They cannot fade: they come and go with the controls half shown.
local strip = { gen = 0, ready = {}, at = {}, queue = {}, busy = 0 }
local HEAD_ID, STRIP_MAX = 62, 40
local function strip_dir()
    if not strip.dir then
        strip.dir = (os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/vitreus-view/strip-" .. tostring(mu.getpid())
        -- (and what a player that was killed left behind goes: the folders of players that are no longer running)
        mp.command_native({ name = "subprocess", playback_only = false, args = { "sh", "-c",
            'mkdir -p "$1"; for d in "${1%/*}"/strip-*; do [ -d "/proc/${d##*strip-}" ] || rm -rf "$d"; done', "sh", strip.dir } })
    end
    return strip.dir
end
local function strip_hide()
    for id in pairs(strip.at) do mp.commandv("overlay-remove", tostring(id)) end
    strip.at = {}
end
local function strip_pump()
    while strip.busy < 3 and #strip.queue > 0 do
        local j = table.remove(strip.queue, 1)
        strip.busy = strip.busy + 1
        mp.command_native_async({ name = "subprocess", playback_only = false, capture_stderr = true, args = {
            "ffmpeg", "-v", "error", "-nostdin", "-ss", string.format("%.3f", j.t), "-noaccurate_seek", "-i", j.path, "-frames:v", "1", "-an", "-sn",
            "-vf", string.format("scale=%d:%d:force_original_aspect_ratio=increase,crop=%d:%d", j.w, j.h, j.w, j.h),
            "-f", "rawvideo", "-pix_fmt", "bgra", "-y", j.file } },
            function(ok, r)
                strip.busy = strip.busy - 1
                local info = ok and r and r.status == 0 and mu.file_info(j.file)
                if j.gen == strip.gen and info and info.size == j.w * j.h * 4 then
                    strip.ready[j.i] = j.file
                    if strip.wake then strip.wake() end
                else
                    os.remove(j.file)
                end
                strip_pump()
            end)
    end
end
-- what is wanted now: `count` pictures of `path`, each tw by th; made again only when that changes (a moment after, so a window being resized settles)
local function strip_plan(path, dur, count, tw, th)
    local key = table.concat({ path, count, tw, th, math.floor(dur) }, "|")
    if key == strip.key then return end
    strip.key, strip.gen = key, strip.gen + 1
    strip_hide()
    for _, f in pairs(strip.ready) do os.remove(f) end
    strip.ready, strip.queue = {}, {}
    if strip.timer then strip.timer:kill() end
    local gen = strip.gen
    strip.timer = mp.add_timeout(0.3, function()
        local d = strip_dir()
        for i = 0, count - 1 do
            strip.queue[#strip.queue + 1] = { i = i, gen = gen, path = path, t = (i + 0.5) / count * dur, w = tw, h = th,
                file = string.format("%s/%d-%d.bgra", d, gen, i) }
        end
        strip_pump()
    end)
end
-- the playhead: a bar of the theme's bright colour with a dark edge, as a picture
local function strip_head(w, h, colour)
    local key = w .. "x" .. h .. "-" .. colour
    if strip.head_key == key then return strip.head_file end
    if strip.head_file then os.remove(strip.head_file) end
    local r, g, b = rgb(colour)
    local dark, lit = string.char(0, 0, 0, 255), string.char(b, g, r, 255)
    local file = strip_dir() .. "/head-" .. key .. ".bgra"
    local f = io.open(file, "wb")
    if not f then return nil end
    f:write((dark .. lit:rep(w - 2) .. dark):rep(h))
    f:close()
    strip.head_key, strip.head_file = key, file
    return file
end
local function strip_put(id, x, y, file, w, h)
    local pos = x .. "," .. y .. "," .. file
    if strip.at[id] == pos then return end
    mp.command_native({ name = "overlay-add", id = id, x = x, y = y, file = file, offset = 0, fmt = "bgra", w = w, h = h, stride = w * 4 })
    strip.at[id] = pos
end
-- after each drawing: the pictures and the playhead where the film was drawn (st.film), or away
local function strip_sync()
    local g = st.film
    if not g or st.shown < 0.5 then strip_hide(); return end
    for i, f in pairs(strip.ready) do
        if i < g.count then strip_put(i, g.x + i * (g.tw + g.gap), g.y, f, g.tw, g.th) end
    end
    local hf = strip_head(g.hw, g.hh, C.minthi)
    if hf then strip_put(HEAD_ID, g.hx, g.hy, hf, g.hw, g.hh) end
end
mp.register_event("shutdown", function()
    strip.gen = strip.gen + 1
    if strip.dir then mp.command_native({ name = "subprocess", args = { "rm", "-rf", strip.dir }, playback_only = false }) end
end)
-- the video as a file ffmpeg can read: one on this computer (a link's pictures would each be a download)
local function strip_path()
    local p = prop("path", "")
    if p == "" or p:find("^%a[%w+.-]*://") then return nil end
    if p:sub(1, 1) ~= "/" then p = mu.join_path(prop("working-directory", ""), p) end
    return p
end

local function draw_controls(out)
    local s, w, h = st.s, st.w, st.h
    local pos, dur = prop("time-pos", 0), prop("duration", 0)
    local paused, ended = prop("pause", false), prop("eof-reached", false)
    local vol, muted = prop("volume", 100), prop("mute", false)
    if tv.on then
        pos, dur, paused, ended = tv_now(), tv.dur or dur, tv.paused and true or false, false
        vol, muted = tv.vol or vol, tv.muted and true or false
    end
    local full = prop("fullscreen", false)
    local count, at = prop("playlist-count", 1), prop("playlist-pos", 0) + 1

    -- the name's chip
    local name = prop("media-title", prop("filename", ""))
    local vw, vh = prop("width", 0), prop("height", 0)
    if sound_only() then vw, vh = 0, 0 end                        -- (a song: the wave drawn for it is not its size, and there is no film of it)
    local sub = {}
    if count > 1 then sub[#sub + 1] = string.format("%d of %d", at, count) end
    if vw > 0 then sub[#sub + 1] = string.format("%d × %d", vw, vh) end
    if dur > 0 then sub[#sub + 1] = clock(dur) end
    local subline = table.concat(sub, "  ·  ")
    if name ~= "" and not st.err then
        local cw = math.min(w - 88 * s, math.max(#name * 8.4, #subline * 6.6) * s + 32 * s)
        card(out, 16 * s, 16 * s, cw, 50 * s, corner(16 * s))
        out[#out + 1] = text(32 * s, 23 * s, 7, 16 * s, C.ink, 1, name, true)
        out[#out + 1] = text(32 * s, 43 * s, 7, 12 * s, C.faint, 0.75, subline)
    end

    -- paused (or at its end): a big Play in the middle of the video, on a round card; a click on it plays on, as the pill's small one does
    if (paused or ended) and not tv.on and not st.err and not prop("idle-active", false) and st.drag ~= "seek" then
        local d = 104 * s
        local x, y = (w - d) / 2, (h - d) / 2
        card(out, x, y, d, d, corner(d / 2))
        if st.hover == "bigplay" then out[#out + 1] = shape(rr(x, y, d, d, corner(d / 2)), C.mint, 0.24) end
        local cx, cy0 = w / 2, h / 2
        if ended then
            out[#out + 1] = stroke(arc(cx, cy0, 20 * s, -60, 210, 24), 5 * s, C.ink, 1)        -- again: most of a circle, and its arrowhead
            local ax, ay = cx + 20 * s * math.cos(math.rad(-60)), cy0 + 20 * s * math.sin(math.rad(-60))
            out[#out + 1] = shape(table.concat({ "m", n(ax - 11 * s), n(ay - 9 * s), "l", n(ax + 5 * s), n(ay + 3 * s), "l", n(ax - 11 * s), n(ay + 11 * s) }, " "), C.ink, 1)
        else
            out[#out + 1] = shape(table.concat({ "m", n(cx - 13 * s), n(cy0 - 22 * s), "l", n(cx + 23 * s), n(cy0), "l", n(cx - 13 * s), n(cy0 + 22 * s) }, " "),
                C.ink, 1, 2 * s, C.ink, 1)
        end
        hit(x, y, d, d, "bigplay")
    end

    -- the way out, in the other top corner: an X on a round card of its own (as Q and Esc: the player closes)
    do
        local d = 40 * s
        local x, y = w - 16 * s - d, 16 * s
        local hv = st.hover == "close"
        card(out, x, y, d, d, corner(d / 2))
        if hv then out[#out + 1] = shape(rr(x, y, d, d, corner(d / 2)), C.alert, 0.5) end
        icon(out, "close", x + d / 2, y + d / 2, C.ink, 1)
        hit(x, y, d, d, "close")
    end

    -- the pill: View's (round ends), two rows high: the timeline, and the buttons under it; with its trims: UwU's ears at the two ends, Retro's
    -- accent tab, Doodle's tape
    local pw = math.min(w - 32 * s, 800 * s)
    -- the film: as many pictures as fit, 40 high and as wide as the video is, stretched a hair so that they fill the strip
    local film
    local fpath = strip_path()
    if fpath and dur > 0 and vw > 0 and vh > 0 and pw > 300 * s then
        local th, gap = math.floor(40 * s + 0.5), math.max(1, math.floor(2 * s + 0.5))
        local room = math.floor(pw - 40 * s)
        local count = math.max(1, math.min(STRIP_MAX, math.floor((room + gap) / (th * math.max(0.5, math.min(2.4, vw / vh)) + gap))))
        local tw = math.floor((room + gap) / count) - gap
        film = { count = count, tw = tw, th = th, gap = gap, sw = count * (tw + gap) - gap }
        strip_plan(fpath, dur, count, tw, th)
    end
    local ph = (film and 112 or 80) * s
    local px, py = (w - pw) / 2, h - 18 * s - ph
    card(out, px, py, pw, ph, corner(26 * s))
    if look == 2 then
        for side = 0, 1 do
            local ex = (side == 0) and px + 46 * s or px + pw - 46 * s
            local sg = (side == 0) and -1 or 1
            local function ear(k, col, fo, bw)
                local pts = { { ex - 21 * k * s, py + 8 * k * s }, { ex + sg * 12 * k * s, py - 27 * k * s }, { ex + 21 * k * s, py + 8 * k * s } }
                local f = { "m", n(pts[1][1]), n(pts[1][2]), "l", n(pts[2][1]), n(pts[2][2]), "l", n(pts[3][1]), n(pts[3][2]) }
                out[#out + 1] = shape(table.concat(f, " "), col, fo, bw, C.deep, bw > 0 and 1 or 0)
            end
            ear(1, side == 0 and C.candy or "d2fff0", 1, 1.5 * s)
            ear(0.62, "ff8fc8", 1, 0)
        end
    elseif look == 1 then
        out[#out + 1] = shape(rr(px + 22 * s, py - 4 * s, 30 * s, 6 * s, 2 * s), C.mint, 1, 0.75 * s, C.deep, 1)
    elseif look == 4 then
        local cx0, cy0, a = px + 34 * s, py + 1 * s, math.rad(-6)
        local function R(dx, dy) return n(cx0 + dx * math.cos(a) - dy * math.sin(a)), n(cy0 + dx * math.sin(a) + dy * math.cos(a)) end
        local x1, y1 = R(-30 * s, -8 * s); local x2, y2 = R(30 * s, -8 * s); local x3, y3 = R(30 * s, 8 * s); local x4, y4 = R(-30 * s, 8 * s)
        out[#out + 1] = shape(table.concat({ "m", x1, y1, "l", x2, y2, "l", x3, y3, "l", x4, y4 }, " "), "f7a8c4", 0.78)
    end
    hit(px, py, pw, ph, "pill")
    local ty = py + 20 * s                                -- the timeline's row, and the buttons'
    local cy = py + ph - 28 * s
    local B = 38 * s
    local function sep(x)
        out[#out + 1] = shape(rr(x - 0.5 * s, cy - 12 * s, 1 * s, 24 * s, 0), C.ink, 0.22)
    end
    local function hover_box(x, wd, id)
        local hv = st.hover == id
        if not hv then return end
        local r = ({ [0] = 13, 4, 13, 3, 2 })[look] * s
        out[#out + 1] = shape(rr(x, cy - B / 2, wd, B, r), C.mint, 0.24)
        if look == 1 or look == 2 or look == 4 then out[#out + 1] = shape(rr(x, cy - B / 2, wd, B, r), C.ink, 0, 0.8 * s, C.ink, 0.7) end
    end
    local function button(id, ic, x, tip, en, sel)
        if en ~= false then
            if sel then out[#out + 1] = shape(rr(x, cy - B / 2, B, B, ({ [0] = 13, 4, 13, 3, 2 })[look] * s), C.mint, 0.45) end
            hover_box(x, B, id)
        end
        icon(out, ic, x + B / 2, cy, C.ink, (en == false) and 0.35 or 1)
        if en ~= false then hit(x, cy - B / 2, B, B, id) end
        if st.hover == id and tip then st.tip = { x = x + B / 2, y = py - 10 * s, words = tip } end
    end
    local G = 44 * s                                      -- one button to the next, as View's
    local x = px + 30 * s - B / 2
    button("prev", "prev", x, "The one before (Page Up)", count > 1); x = x + G
    button("play", ended and "replay" or (paused and "play" or "pause"), x, ended and "Again" or (paused and "Play (Space)" or "Pause (Space)")); x = x + G
    button("next", "next", x, "The one after (Page Down)", count > 1); x = x + B + 3 * s
    sep(x); x = x + 6 * s
    local left = x

    -- from the right
    local r = px + pw - 30 * s - B / 2
    button("full", full and "unfull" or "full", r, full and "Leave full screen (F)" or "Full screen (F)"); r = r - G
    button("cast", "cast", r, st.casting and "Stop playing on the TV (Shift+T)" or "Play on the TV (T)", true, st.casting or st.pick); st.cast_x, st.pill_y = r, py; r = r - G
    button("info", "info", r, "Details (I)", true, st.info); r = r - G
    local looping = prop("loop-file", "no")
    button("loop", "loop", r, "Loop (L)", true, looping ~= "no" and looping ~= false); r = r - G
    -- the speed, as words (as View's zoom: 13, bold)
    local sp = prop("speed", 1)
    hover_box(r, B, "speed")
    out[#out + 1] = text(r + B / 2, cy, 5, (({ 24, 24, 19, 16 })[#string.format("%g", sp)] or 16) * s, C.ink, 1, (string.format("%g", sp)) .. "×", true)
    hit(r, cy - B / 2, B, B, "speed")
    if st.hover == "speed" then st.tip = { x = r + B / 2, y = py - 10 * s, words = "Speed ([ and ])" } end
    r = r - G
    local has_subs = #tracks("sub") > 0
    button("subs", "subs", r, has_subs and "Subtitles (C)" or "No subtitles", has_subs, selected("sub") ~= nil)
    r = r - 6 * s
    sep(r)
    r = r - 12 * s
    -- the sound and its slider
    local vsw = 84 * s
    r = r - vsw
    local vk = math.max(0, math.min(1, vol / 100))
    local vhot = st.hover == "vol" or st.drag == "vol"
    pslider(out, r, cy, vsw, vk, vhot, muted, 0)
    if vhot then st.tip = { x = r + vsw * vk, y = py - 10 * s, words = string.format("%d %%", math.floor(vol + 0.5)) } end
    hit(r - 4 * s, cy - B / 2, vsw + 8 * s, B, "vol")
    st.vol_x, st.vol_w = r, vsw
    r = r - B - 2 * s
    button("mute", muted and "mute" or (vol < 50 and "vol0" or "vol"), r, muted and "Sound on (M)" or "Mute (M)")
    r = r - 6 * s
    sep(r)
    r = r - 12 * s

    -- the time, in the room left between the buttons: where it is, big, and of how long, small beside it (both on one baseline)
    local tl = clock(pos)
    local tr = "/ " .. (dur > 0 and clock(dur) or "--:--")
    local function wide(words, size)                      -- about how wide the digits come out (a colon, a stroke and a space are narrower)
        local c = select(2, words:gsub("[:/ ]", ""))
        return ((#words - c) * 0.47 + c * 0.22) * size
    end
    local big, small = 30 * s, 21 * s
    local wl, wr = wide(tl, big), wide(tr, small)
    if r - left >= wl + wr + 16 * s then
        local x0 = (left + r) / 2 - (wl + 5 * s + wr) / 2
        out[#out + 1] = text(x0, cy + big * 0.52, 1, big, C.ink, 1, tl, true)
        out[#out + 1] = text(x0 + wl + 5 * s, cy + big * 0.52 - (big - small) * 0.3, 1, small, C.ink, 0.6, tr, true)
    elseif r - left >= wl + 10 * s then
        out[#out + 1] = text((left + r) / 2, cy, 5, big, C.ink, 1, tl, true)
    end

    local k = (dur > 0) and math.max(0, math.min(1, pos / dur)) or 0
    local hv = st.hover == "seek" or st.drag == "seek"
    if film then
        -- the timeline as film: a dark strip, sprocket holes over and under the pictures (lit as far as the video has got), and a frame waiting for
        -- each picture that is still being made; the pictures themselves and the playhead are laid over it (strip_sync)
        local fh = film.th + 12 * s
        local fx, fy, fw = px + 14 * s, py + 9 * s, pw - 28 * s
        local x0 = math.floor(fx + (fw - film.sw) / 2 + 0.5)
        local y0 = math.floor(fy + 6 * s + 0.5)
        out[#out + 1] = shape(rr(fx, fy, fw, fh, 5 * s), mix(C.deep, C.black, 0.6), 0.92, look == 4 and 1.6 * s or 0, C.ink, look == 4 and 1 or 0)
        local kx = x0 + film.sw * k
        local lit, dim = {}, {}
        local pitch, hw_, hh_ = 10 * s, 5 * s, 2.6 * s
        local holes = math.floor((fw - 10 * s) / pitch)
        local hx0 = fx + (fw - (holes - 1) * pitch - hw_) / 2
        for i = 0, holes - 1 do
            local hx = hx0 + i * pitch
            local into = (hx + hw_ / 2 <= kx) and lit or dim
            for row = 0, 1 do
                local hy = (row == 0) and fy + 1.7 * s or fy + fh - 1.7 * s - hh_
                into[#into + 1] = table.concat({ "m", n(hx), n(hy), "l", n(hx + hw_), n(hy), "l", n(hx + hw_), n(hy + hh_), "l", n(hx), n(hy + hh_) }, " ")
            end
        end
        if #lit > 0 then out[#out + 1] = shape(table.concat(lit, " "), C.mint, 0.95) end
        if #dim > 0 then out[#out + 1] = shape(table.concat(dim, " "), C.ink, 0.3) end
        local wait = {}
        for i = 0, film.count - 1 do
            if not strip.ready[i] then
                local cx = x0 + i * (film.tw + film.gap)
                wait[#wait + 1] = table.concat({ "m", n(cx), n(y0), "l", n(cx + film.tw), n(y0), "l", n(cx + film.tw), n(y0 + film.th), "l", n(cx), n(y0 + film.th) }, " ")
            end
        end
        if #wait > 0 then out[#out + 1] = shape(table.concat(wait, " "), C.panel, 0.55) end
        local hw = math.max(3, math.floor(4 * s + 0.5))
        film.x, film.y = x0, y0
        film.hw, film.hh = hw, math.floor(fh + 6 * s + 0.5)
        film.hx, film.hy = math.floor(kx - hw / 2 + 0.5), math.floor(fy - 3 * s + 0.5)
        st.film = film
        if hv then
            local mx = math.max(x0, math.min(x0 + film.sw, st.mx))
            st.tip = { x = mx, y = py - 10 * s, words = clock((mx - x0) / film.sw * dur) }
        end
        hit(fx, fy - 3 * s, fw, fh + 6 * s, "seek")
        st.seek_x, st.seek_w = x0, film.sw
        return
    end

    -- the timeline as the pencil slider (a link, or sound alone): the pill's whole length, over the buttons
    local bx, bw = px + 26 * s, pw - 52 * s
    if bw > 40 * s then
        pslider(out, bx, ty, bw, k, hv, false, 5000)
        if hv and dur > 0 then
            local mx = math.max(bx, math.min(bx + bw, st.mx))
            st.tip = { x = mx, y = py - 10 * s, words = clock((mx - bx) / bw * dur) }
        end
        hit(bx - 6 * s, ty - 14 * s, bw + 12 * s, 28 * s, "seek")
        st.seek_x, st.seek_w = bx, bw
    else
        st.seek_x, st.seek_w = nil, nil
    end
end

local function draw_tip(out)
    local t = st.tip
    if not t then return end
    local s = st.s
    local tw = #t.words * 7.4 * s + 22 * s
    local x = math.max(8 * s, math.min(st.w - tw - 8 * s, t.x - tw / 2))
    card(out, x, t.y - 30 * s, tw, 28 * s, corner(14 * s))
    out[#out + 1] = text(x + tw / 2, t.y - 16 * s, 5, 12.5 * s, C.ink, 1, t.words)
end

local function draw_toast(out)
    if not st.toast or now() > st.toast_until then return end
    local s = st.s
    local tw = #st.toast * 8 * s + 36 * s
    card(out, (st.w - tw) / 2, 22 * s, tw, 40 * s, corner(20 * s))
    out[#out + 1] = text(st.w / 2, 42 * s, 5, 14 * s, C.ink, 1, st.toast, true)
end

local function draw_info(out)
    if not st.info then return end
    local s = st.s
    local rows = {}
    local function row(k, v) if v and v ~= "" then rows[#rows + 1] = { k, tostring(v) } end end
    row("Name", prop("filename", ""))
    local size = prop("file-size", 0)
    if size > 0 then
        local u, v = { "KB", "MB", "GB" }, size / 1024
        local i = 1
        while v >= 1024 and i < #u do v = v / 1024; i = i + 1 end
        row("Size", string.format(v < 10 and "%.1f %s" or "%.0f %s", v, u[i]))
    end
    local vw, vh = prop("width", 0), prop("height", 0)
    local song = sound_only()
    if vw > 0 and not song then row("Picture", string.format("%d × %d", vw, vh)) end
    local fps = prop("container-fps", 0)
    if fps > 0 and not song then row("Frames", string.format("%.3g a second", fps)) end
    if not song then row("Video", prop("video-codec", "")) end
    row("Sound", prop("audio-codec-name", ""))
    local dur = prop("duration", 0)
    if dur > 0 then row("Length", clock(dur)) end
    row("Decoded by", prop("hwdec-current", "no") ~= "no" and "the graphics card" or "the processor")
    local w = 420 * s
    local h = (24 + #rows * 26) * s
    local x, y = st.w - w - 16 * s, 16 * s
    card(out, x, y, w, h, corner(18 * s))
    for i, r in ipairs(rows) do
        local ry = y + 12 * s + (i - 1) * 26 * s + 13 * s
        out[#out + 1] = text(x + 18 * s, ry, 4, 12.5 * s, C.faint, 0.75, r[1])
        local v = r[2]
        if #v > 44 then v = v:sub(1, 42) .. "…" end
        out[#out + 1] = text(x + 120 * s, ry, 4, 13 * s, C.ink, 1, v)
    end
end

-- ── Peek, when a video cannot be played: View's cat (view.plm, «nothing to show»), drawn here line for line ──
-- A picture frame that is a cat: ears on its top corners (pink inside, pricking up while it is petted), its paws over the frame's lower edge, a tail from
-- behind its right side, and on the picture (a night sky with a moon, two hills, faint stripes) a cat's face, awake with a «?» by its ear, because
-- something went wrong. It breathes. Under the pointer it is petted: it squashes a little and purrs, its eyes turn to happy arches, the tail wags
-- faster and pixel hearts float up. Under it, why, on View's card, and a button to Files, at the file that would not play.
local PK = { pet = 0 }
local function qcurve(pts, x0, y0, x1, y1, qx, qy, steps)     -- a quadratic curve from (x0, y0) to (x1, y1) by (qx, qy), as points
    for i = 1, steps do
        local t = i / steps
        local a, b, c = (1 - t) * (1 - t), 2 * (1 - t) * t, t * t
        pts[#pts + 1] = { a * x0 + b * qx + c * x1, a * y0 + b * qy + c * y1 }
    end
end
local function poly(pts)
    local f = { "m", n(pts[1][1]), n(pts[1][2]) }
    for i = 2, #pts do f[#f + 1] = "l"; f[#f + 1] = n(pts[i][1]); f[#f + 1] = n(pts[i][2]) end
    return table.concat(f, " ")
end
local function oval(cx, cy, rx, ry)
    local pts = {}
    for i = 0, 31 do
        local a = math.rad(i * 360 / 32)
        pts[#pts + 1] = { cx + rx * math.cos(a), cy + ry * math.sin(a) }
    end
    return pts
end

local function draw_peek(out)
    if not st.err then return end
    local t = now()
    local u = st.s * math.min(1, st.h / 640, st.w / 600)           -- one unit: View's pixels, smaller in a small window
    local cx = st.w / 2
    local my = st.h / 2 - 66 * u
    local pet = PK.pet
    local br = (math.sin(math.rad(t * 70)) + 1) / 2 * 0.5 + pet * 1.5
    local tw = math.sin(math.rad(t * 55)) * (1 + 3 * pet)
    local cr = ({ [0] = 34, 6, 38, 8, 4 })[look] * u
    local olw = ({ [0] = 2, 3, 4, 1.4, 2.6 })[look] * u
    local olc = ({ [0] = C.ink, C.deep, "a77bd6", C.mint, C.ink })[look]
    local olo = ({ [0] = 0.3, 1, 1, 0.9, 1 })[look]
    local eye = mix(C.deep, "ffffff", 0.9)
    -- the glow behind it, like a watermark
    for g = 0, 4 do out[#out + 1] = shape(poly(oval(cx, my - 10 * u, (250 - g * 34) * u, (250 - g * 34) * u)), C.mint, 0.016) end
    -- its shadow on the floor
    out[#out + 1] = shape(poly(oval(cx, my + 112 * u, 120 * u, 12 * u)), C.black, 0.2, 0, nil, 0, 3 * u)
    -- everything of the cat, squashed about its feet while it breathes and purrs
    local px0, py0 = cx, my + 100 * u
    local sx, sy = 1 + 0.012 * br + 0.04 * pet, 1 + 0.02 * br - 0.03 * pet
    local jx, jy = 0.6 * pet * math.sin(math.rad(t * 2880)) * u, 0.2 * pet * math.sin(math.rad(t * 2160)) * u
    local function B(x, y) return { px0 + (cx + x * u - px0) * sx + jx, py0 + (my + y * u - py0) * sy + jy } end
    local function Bs(list) local r = {} for i, q in ipairs(list) do r[i] = B(q[1], q[2]) end return r end
    local function rbox(x, y, w, h, r)                               -- a rounded box about (x, y), in the cat's units, as points
        local pts = {}
        local function c(ccx, ccy, a0) for i = 0, 6 do local a = math.rad(a0 + 90 * i / 6); pts[#pts + 1] = B(ccx + r * math.cos(a), ccy + r * math.sin(a)) end end
        c(x + w / 2 - r, y - h / 2 + r, -90); c(x + w / 2 - r, y + h / 2 - r, 0); c(x - w / 2 + r, y + h / 2 - r, 90); c(x - w / 2 + r, y - h / 2 + r, 180)
        return pts
    end
    local function closed(pts) local r = {} for i, q in ipairs(pts) do r[i] = q end r[#r + 1] = pts[1] return r end
    -- the tail, from behind the frame's right side, curling up
    local tail = { B(100, 74) }
    do
        local raw = { { 100, 74 } }
        qcurve(raw, 100, 74, 152, 64, 140, 96, 10)
        qcurve(raw, 152, 64, 146 + 8 * tw, 12, 170, 36, 10)
        tail = Bs(raw)
    end
    out[#out + 1] = stroke(tail, 15 * u + 2 * olw, olc, olo)
    out[#out + 1] = stroke(tail, 15 * u, C.tint, 1)
    -- the ears
    for side = -1, 1, 2 do
        local ex, ey = 84 * side, -84
        local up = 3 * pet
        out[#out + 1] = shape(poly(Bs({ { ex - side * 30, ey + 8 }, { ex - side * 4, ey - 38 - up }, { ex + side * 26, ey + 4 } })), C.tint, 1)
        out[#out + 1] = stroke(Bs({ { ex - side * 30, ey + 6 }, { ex - side * 4, ey - 38 - up }, { ex + side * 26, ey + 2 } }), olw, olc, olo)
        out[#out + 1] = shape(poly(Bs({ { ex - side * 18, ey + 4 }, { ex - side * 5, ey - 22 - up }, { ex + side * 12, ey + 2 } })), "ff9bb3", 0.55)
    end
    -- the frame, with the look's shadow, and its outline
    local frame = rbox(0, 0, 232, 184, cr / u)
    local shd = ({ [0] = { 0, 14, 34, 0.4, C.black }, { 5, 6, 0, 0.55, C.deep }, { 5, 6, 0, 0.9, C.pink_shadow }, { 0, 0, 16, 0.45, C.mint }, { 4, 4, 0, 1, C.ink } })[look]
    local moved = {}
    for i, q in ipairs(frame) do moved[i] = { q[1] + shd[1] * u, q[2] + shd[2] * u } end
    out[#out + 1] = shape(poly(moved), shd[5], shd[4], 0, nil, 0, shd[3] * u * 0.5)
    out[#out + 1] = shape(poly(frame), C.tint, 1)
    out[#out + 1] = stroke(closed(frame), olw, olc, olo)
    -- the picture in it: a night sky, a moon, two hills, faint stripes (the hills and stripes kept inside it)
    local pr = math.max(cr / u - 14, 2)
    out[#out + 1] = shape(poly(rbox(0, -4, 184, 136, pr)), C.deep, 1)
    local tl, br_ = B(-92 + pr * 0.3, -72), B(92 - pr * 0.3, 64)
    local clip = string.format("\\clip(%d,%d,%d,%d)", math.floor(tl[1]), math.floor(tl[2]), math.ceil(br_[1]), math.ceil(br_[2]))
    local function clipped(ev) return (ev:gsub("^{\\an7", "{\\an7" .. clip, 1)) end
    local function boval(x, y, rx, ry) local r = {} for i, q in ipairs(oval(x, y, rx, ry)) do r[i] = B(q[1], q[2]) end return r end
    out[#out + 1] = clipped(shape(poly(boval(62, -48, 13, 13)), C.alert, 0.7))
    out[#out + 1] = clipped(shape(poly(boval(68, -52, 11, 11)), C.deep, 1))
    out[#out + 1] = clipped(shape(poly(Bs({ { -100, 64 }, { -100, 30 }, { -50, 2 }, { -10, 30 }, { 30, 12 }, { 100, 46 }, { 100, 64 } })), C.panel, 0.7))
    for k = 0, 2 do out[#out + 1] = clipped(shape(poly(rbox(-20 + k * 20, -66, 8, 22, 4)), C.mint, 0.12)) end
    -- the face: awake, round eyes with a glint; petted, happy arches
    local ey = -6
    local hp = math.max(0, math.min(1, pet * 4 - 1))
    local op = 1 - math.max(0, math.min(1, pet * 4))
    for side = -1, 1, 2 do
        local fx = 40 * side
        out[#out + 1] = shape(poly(rbox(fx, ey - 2, 20, 24, 10)), eye, op)
        out[#out + 1] = shape(poly(boval(fx + 4, ey - 8, 3.5, 3.5)), C.deep, 0.9 * op)
        local arcp = {}
        qcurve(arcp, fx - 12, ey + 4, fx + 12, ey + 4, fx, ey - 14, 10)
        table.insert(arcp, 1, { fx - 12, ey + 4 })
        out[#out + 1] = stroke(Bs(arcp), 4 * u, eye, hp)
        out[#out + 1] = shape(poly(boval(66 * side, 14, 14.3, 7.7)), "ff8fc0", 0.4)
        out[#out + 1] = stroke(Bs({ { 58 * side, 16 }, { 128 * side, 8 } }), 2 * u, C.ink, 0.45)
        out[#out + 1] = stroke(Bs({ { 58 * side, 22 }, { 126 * side, 28 } }), 2 * u, C.ink, 0.45)
    end
    -- the nose, and an «o» of a mouth (awake, and surprised)
    out[#out + 1] = shape(poly(Bs({ { -6, 9 }, { 6, 9 }, { 0, 16 } })), "ff9bb3", 1)
    out[#out + 1] = shape(poly(boval(0, 25, 4.5, 5.4)), eye, 1)
    -- the paws, over the frame's lower edge
    for side = -1, 1, 2 do
        local px = 46 * side
        local paw = rbox(px, 92 - 2 * pet, 46, 26, 13)
        out[#out + 1] = shape(poly(paw), C.tint, 1)
        out[#out + 1] = stroke(closed(paw), olw, olc, olo)
        out[#out + 1] = stroke(Bs({ { px - 7, 96 - 2 * pet }, { px - 7, 103 - 2 * pet } }), 2 * u, olc, olo)
        out[#out + 1] = stroke(Bs({ { px + 7, 96 - 2 * pet }, { px + 7, 103 - 2 * pet } }), 2 * u, olc, olo)
    end
    -- a «?» by its ear
    out[#out + 1] = text(cx + 132 * u, my - 118 * u, 5, 34 * u, C.mint, 0.85, "?", true)
    -- petted: pixel hearts floating up
    for h = 0, 2 do
        local p = (t * 0.9 + h / 3) % 1
        local o = pet * math.sin(math.rad(p * 180))
        if o > 0.01 then
            local hx, hy, q = cx + (-70 + h * 70 + 9 * math.sin(math.rad(p * 360))) * u, my + (-104 - p * 70) * u, 4 * u
            for _, r in ipairs({ { -2, -1, 1, 1 }, { 1, -1, 1, 1 }, { -2.5, 0, 5, 1 }, { -1.5, 1, 3, 1 }, { -0.5, 2, 1, 1 } }) do
                out[#out + 1] = shape(rr(hx + r[1] * q, hy + r[2] * q, r[3] * q, r[4] * q, 0), "ff9bb3", o)
            end
        end
    end
    hit(cx - 130 * u, my - 126 * u, 260 * u, 240 * u, "peek")
    -- why, on View's card, and the way to the file (none for a stream: start-file leaves err_path empty for a web link)
    card(out, cx - 250 * u, my + 130 * u, 500 * u, 68 * u, corner(20 * u))
    out[#out + 1] = text(cx, my + 150 * u, 5, 18 * u, C.ink, 1, "This video could not be played", true)
    out[#out + 1] = text(cx, my + 178 * u, 5, 13 * u, C.faint, 0.7, st.err)
    if st.err_path then
        local bw, bh, by = 260 * u, 46 * u, my + 240 * u
        local hv = st.hover == "peek_files"
        local bc = (look == 1 or look == 3 or look == 4) and 8 * u or 23 * u
        out[#out + 1] = shape(rr(cx - bw / 2, by - bh / 2 + (4 + 2 * (hv and 1 or 0)) * u, bw, bh, bc), C.deep, 0.3, 0, nil, 0, 7 * u)
        out[#out + 1] = shape(rr(cx - bw / 2, by - bh / 2, bw, bh, bc), hv and C.minthi or C.mint, 1)
        local fx = cx - 86 * u
        out[#out + 1] = stroke({ { fx - 10 * u, by - 7 * u }, { fx - 3 * u, by - 7 * u }, { fx, by - 4 * u }, { fx + 10 * u, by - 4 * u }, { fx + 10 * u, by + 7 * u }, { fx - 10 * u, by + 7 * u }, { fx - 10 * u, by - 7 * u } }, 1.8 * u, C.onmint, 1)
        out[#out + 1] = text(cx + 10 * u, by, 5, 14 * u, C.onmint, 1, "Show it in Files", true)
        hit(cx - bw / 2, by - bh / 2, bw, bh, "peek_files")
    end
end

-- ── Cast's list: which TV to play it on (view.plm's, the same), over the pill by the Cast button ──
local cast_tvs = {}
local function draw_picker(out)
    if not st.pick then return end
    st.moved = now()                                      -- the controls stay while it is open
    local s = st.s
    local w = 360 * s
    local nrows = math.max(#cast_tvs, 1)
    local h = (66 + nrows * 60) * s
    local x = math.min((st.cast_x or (st.w - 400 * s)) + 40 * s - w, st.w - w - 16 * s)
    local y = (st.pill_y or (st.h - 70 * s)) - 14 * s - h
    card(out, x, y, w, h, corner(18 * s))
    hit(x, y, w, h, "pick")
    out[#out + 1] = text(x + 22 * s, y + 30 * s, 4, 16 * s, C.ink, 1, "Play on", true)
    if st.scanning then out[#out + 1] = text(x + w - 22 * s, y + 30 * s, 6, 13 * s, C.faint, 0.7, "looking…") end
    if #cast_tvs == 0 then
        out[#out + 1] = text(x + 22 * s, y + 88 * s, 4, 14.5 * s, C.ink, 0.6, st.scanning and "Looking for TVs…" or "No TVs found on this network")
        return
    end
    for i, tv in ipairs(cast_tvs) do
        local ry = y + 58 * s + (i - 1) * 60 * s
        local id = "tv" .. i
        if st.hover == id then out[#out + 1] = shape(rr(x + 10 * s, ry, 340 * s, 58 * s, corner(14 * s)), C.mint, 0.2) end
        if tv.on then out[#out + 1] = shape(rr(x + 23.5 * s, ry + 24.5 * s, 9 * s, 9 * s, 4.5 * s), C.mint, 1) end
        out[#out + 1] = text(x + 46 * s, ry + 20 * s, 4, 16 * s, C.ink, 1, tv.name, true)
        out[#out + 1] = text(x + 46 * s, ry + 40 * s, 4, 13 * s, C.ink, 0.62, tv.kind)
        hit(x + 10 * s, ry, 340 * s, 58 * s, id)
    end
end

local function draw_remote(out)
    if not tv.on then return end
    local s, w, h = st.s, st.w, st.h
    out[#out + 1] = shape(rr(0, 0, w, h, 0), C.deep, 0.78)
    local cw, ch = 440 * s, 112 * s
    local x, y = (w - cw) / 2, (h - ch) / 2 - 30 * s
    local keep = st.shown
    st.shown = 1
    card(out, x, y, cw, ch, corner(22 * s))
    icon(out, "cast", x + 48 * s, y + ch / 2, C.mint, 1)
    out[#out + 1] = text(x + 84 * s, y + 44 * s, 4, 20 * s, C.ink, 1, "Playing on " .. (tv.name or "the TV"), true)
    out[#out + 1] = text(x + 84 * s, y + 72 * s, 4, 14 * s, C.ink, 0.65, tv.paused and "Paused there  ·  the buttons here control it" or "The buttons here control it")
    st.shown = keep
end

render = function()
    if st.w <= 0 then return end
    local keep = st.shown
    st.hits, st.tip, st.film = {}, nil, nil
    local out = {}
    st.shown = 1                                          -- (a song's wave is there whether the controls are or not, and under them)
    draw_wave(out)
    st.shown = keep
    draw_remote(out)
    if st.shown > 0.01 then
        draw_controls(out)
        draw_info(out)
    end
    st.shown = 1                                          -- these stay up whatever the controls do
    draw_toast(out)
    draw_picker(out)
    draw_peek(out)
    st.shown = keep
    draw_tip(out)
    overlay.res_x, overlay.res_y = st.w, st.h
    overlay.data = table.concat(out, "\n")
    overlay:update()
    strip_sync()
end

-- ── showing and hiding ──
local function over_controls()
    for _, h in ipairs(st.hits) do
        if st.mx >= h.x and st.mx <= h.x + h.w and st.my >= h.y and st.my <= h.y + h.h then return true end
    end
    return false
end
local function wanted()
    if st.drag or st.info or st.err then return 1 end
    if prop("pause", false) or prop("eof-reached", false) or prop("idle-active", false) then return 1 end
    if st.inside and over_controls() then return 1 end
    if now() - st.moved < 1.8 then return 1 end
    return 0
end
local ticker
ticker = mp.add_periodic_timer(1 / 30, function()
    PK.pet = PK.pet + (((st.err and st.hover == "peek") and 1 or 0) - PK.pet) * 0.22    -- Peek's petting comes and goes softly
    st.want = wanted()
    local d = st.want - st.shown
    if math.abs(d) > 0.01 then
        st.shown = st.shown + d * 0.28
        if math.abs(st.want - st.shown) < 0.02 then st.shown = st.want end
    end
    render()
    -- nothing moving and nothing shown: rest (a property change or the pointer wakes it)
    -- (but a song's wave has a line that moves as it plays)
    if st.shown == 0 and st.want == 0 and not (st.toast and now() < st.toast_until) and not wave.on then ticker:kill() end
end)
local function wake()
    if not ticker:is_enabled() then ticker:resume() end
end
strip.wake = wake

-- ── the pointer ──
local function under(x, y)
    for i = #st.hits, 1, -1 do
        local h = st.hits[i]
        if h.id ~= "pill" and x >= h.x and x <= h.x + h.w and y >= h.y and y <= h.y + h.h then return h.id end
    end
    for _, h in ipairs(st.hits) do
        if h.id == "pill" and x >= h.x and x <= h.x + h.w and y >= h.y and y <= h.y + h.h then return "pill" end
    end
end
local utils = require "mp.utils"
-- a word to the TV (catt -d its address ...); what the player shows is changed at once, and the TV's answers are not taken for two seconds after,
-- so a step does not jump back while the TV catches up
local function tv_cmd(...)
    local args = { "catt", "-d", tv.host, ... }
    tv.hold = now() + 2
    mp.command_native_async({ name = "subprocess", args = args, capture_stdout = true, capture_stderr = true, playback_only = false }, function(ok, r)
        if tv.on and not (ok and r and r.status == 0) then say("The TV did not answer", 2) end
        wake()
    end)
end
local function tv_seek(t)
    t = math.max(0, math.min(t, (tv.dur or t + 1) - 1))
    tv.pos, tv.at = t, now()
    tv_cmd("seek", tostring(math.floor(t)))
    say(clock(t), 0.8)
end
local function tv_toggle()
    tv.pos, tv.at = tv_now(), now()
    tv.paused = not tv.paused
    tv_cmd(tv.paused and "pause" or "play")
end
local function tv_vol(v)
    tv.vol = math.max(0, math.min(100, math.floor(v + 0.5)))
    tv.muted = false
    tv.hold = now() + 2
    say(string.format("TV sound %d %%", tv.vol), 0.8)
    if tv.vt then tv.vt:kill() end                       -- (a drag sends the last of it, not every step)
    tv.vt = mp.add_timeout(0.25, function() tv.vt = nil; tv_cmd("volume", tostring(tv.vol)) end)
end
local function tv_mute()
    tv.muted = not tv.muted
    tv_cmd("volumemute", tv.muted and "true" or "false")
    say(tv.muted and "TV muted" or "TV sound on", 1)
end
local remote_stop
-- the TV's answer, every second: where it is, how long, paused or not, its sound. It ending (or something else put on it) ends the remote.
local function tv_poll()
    if not tv.on or tv.busy then return end
    tv.busy = true
    mp.command_native_async({ name = "subprocess", args = { "catt", "-d", tv.host, "info", "-j" }, capture_stdout = true, capture_stderr = true, playback_only = false }, function(ok, r)
        tv.busy = false
        if not tv.on then return end
        local j = ok and r and r.status == 0 and utils.parse_json(r.stdout or "") or nil
        if type(j) ~= "table" or not j.player_state then
            tv.fails = (tv.fails or 0) + 1
            if tv.seen and tv.fails >= 4 then remote_stop("The TV stopped playing it") end
            return
        end
        tv.fails = 0
        local state = j.player_state
        if state == "PLAYING" or state == "PAUSED" or state == "BUFFERING" then tv.seen = true end
        if state == "IDLE" and tv.seen then
            remote_stop(j.idle_reason == "FINISHED" and ("Finished on " .. tv.name) or "The TV stopped playing it")
            return
        end
        if tv.content and j.content_id and j.content_id ~= tv.content and tv.seen then remote_stop("The TV is playing something else now") return end
        tv.content = tv.content or j.content_id
        if now() < (tv.hold or 0) then return end
        if tonumber(j.duration) then tv.dur = tonumber(j.duration) end
        if tonumber(j.current_time) then tv.pos, tv.at = tonumber(j.current_time), now() end
        if state == "PAUSED" then tv.paused = true elseif state == "PLAYING" then tv.paused = false end
        if tonumber(j.volume_level) then tv.vol = math.floor(tonumber(j.volume_level) * 100 + 0.5) end
        if j.volume_muted ~= nil then tv.muted = j.volume_muted and true or false end
        wake()
    end)
end
-- the keys that would move the video here move the TV's instead, while it plays there
local REMOTE_KEYS = {
    { "SPACE", function() tv_toggle() end }, { "k", function() tv_toggle() end },
    { "LEFT", function() tv_seek(tv_now() - 5) end }, { "RIGHT", function() tv_seek(tv_now() + 5) end },
    { "Shift+LEFT", function() tv_seek(tv_now() - 30) end }, { "Shift+RIGHT", function() tv_seek(tv_now() + 30) end },
    { "HOME", function() tv_seek(0) end },
    { "UP", function() tv_vol((tv.vol or 50) + 5) end }, { "DOWN", function() tv_vol((tv.vol or 50) - 5) end },
    { "m", function() tv_mute() end },
}
local function remote_start(dev, at)
    tv = { on = true, host = dev.host, name = dev.name, pos = at, at = now(), dur = prop("duration", nil), paused = false, fails = 0 }
    mp.set_property_bool("pause", true)
    for i, k in ipairs(REMOTE_KEYS) do mp.add_forced_key_binding(k[1], "tv-remote-" .. i, function() k[2](); wake() end) end
    tv.timer = mp.add_periodic_timer(1, tv_poll)
    wake()
end
remote_stop = function(words)
    if tv.timer then tv.timer:kill() end
    if tv.vt then tv.vt:kill() end
    local was = tv.pos and tv_now()
    for i = 1, #REMOTE_KEYS do mp.remove_key_binding("tv-remote-" .. i) end
    tv = { on = false }
    st.casting = false
    if was and was > 0 then mp.commandv("seek", tostring(math.floor(was)), "absolute") end      -- here, from where the TV got to
    if words then say(words, 2.5) end
    wake()
end
-- the video here stays still while the TV plays it
mp.observe_property("pause", "bool", function(_, p) if tv.on and p == false then mp.set_property_bool("pause", true) end end)

local function seek_to(x, exact)
    if not st.seek_x then return end
    local dur = tv.on and (tv.dur or 0) or prop("duration", 0)
    if dur <= 0 then return end
    local k = math.max(0, math.min(1, (x - st.seek_x) / st.seek_w))
    if tv.on then
        if exact then tv_seek(k * dur) else tv.pos, tv.at, tv.hold = k * dur, now(), now() + 2 end
        return
    end
    mp.commandv("seek", tostring(k * dur), exact and "absolute+exact" or "absolute+keyframes")
end
local function vol_to(x)
    if not st.vol_x then return end
    local k = math.max(0, math.min(1, (x - st.vol_x) / st.vol_w))
    if tv.on then tv_vol(k * 100) return end
    mp.set_property_number("volume", math.floor(k * 100 + 0.5))
    if prop("mute", false) then mp.set_property_bool("mute", false) end
end
mp.observe_property("mouse-pos", "native", function(_, p)
    if not p then return end
    local moved = (p.x ~= st.mx or p.y ~= st.my)
    st.mx, st.my, st.inside = p.x, p.y, p.hover
    if moved then st.moved = now() end
    st.hover = st.shown > 0.5 and under(p.x, p.y) or nil
    if st.drag == "seek" then seek_to(p.x, false) elseif st.drag == "vol" then vol_to(p.x) end
    wake()
end)

local function cycle_speed(up)
    local sp = prop("speed", 1)
    local pick = sp
    if up then
        for _, v in ipairs(SPEEDS) do if v > sp + 0.001 then pick = v break end end
    else
        for i = #SPEEDS, 1, -1 do if SPEEDS[i] < sp - 0.001 then pick = SPEEDS[i] break end end
    end
    mp.set_property_number("speed", pick)
    say(string.format("Speed %g×", pick))
end
local function cycle_track(kind, what)
    local list = tracks(kind)
    if #list == 0 then say(kind == "sub" and "This video has no subtitles" or "This video has no sound") return end
    mp.command(kind == "sub" and "cycle sub" or "cycle audio")
    mp.add_timeout(0.05, function()
        local t = selected(kind)
        say(what .. ": " .. track_name(t))
        wake()
    end)
end
local function toggle_loop()
    local l = prop("loop-file", "no")
    local on = (l == "no" or l == false)
    mp.set_property("loop-file", on and "inf" or "no")
    say(on and "Looping this one" or "Not looping")
end

-- Cast: what plays here goes on to the TV (a Chromecast, or a TV with one built in) with catt, from where it is now, and here it pauses.
-- A web link is handed over as it is (catt finds the video on the page with yt-dlp, and the TV fetches it itself); a file of this computer is served to
-- the TV by catt (below).
-- The TV is catt's default (`catt set_default`), or else the first one it finds. Shift+T, or the lit button, stops the TV.
local function has_catt()
    local r = mp.command_native({ name = "subprocess", args = { "sh", "-c", "command -v catt" }, capture_stdout = true, playback_only = false })
    return r and r.status == 0
end
-- catt serves a file of this computer to the TV for as long as the TV plays it, so it is started apart (setsid) and outlives the player; it is watched
-- for ten seconds, and if it gave up by then (the TV said no, it was not there), its last words are said. (View's own Cast does the same: view.luau, CAST.)
-- Cast opens the list of what is on the network (`catt scan`; TVs and screens first, speakers, which only play the sound, after them), the one used last
-- marked; the one chosen is kept as catt's default, which View's list marks too. A device is named by its address: a name can end in spaces.
local CAST = 'log=$(mktemp); setsid catt -d "$3" cast -t "$2" "$1" > "$log" 2>&1 < /dev/null & pid=$!; i=0; '
    .. 'while [ $i -lt 20 ] && kill -0 $pid 2> /dev/null; do sleep 0.5; i=$((i + 1)); done; '
    .. 'if kill -0 $pid 2> /dev/null; then rm -f "$log"; exit 0; fi; wait $pid; c=$?; '
    .. 'if [ $c -eq 0 ]; then rm -f "$log"; exit 0; fi; grep -v "^[[:space:]]*$" "$log" | tail -n 1; rm -f "$log"; exit 1'
local SCAN = 'command -v catt > /dev/null 2>&1 || exit 3; '
    .. 'd=$(sed -n "s/^device *= *//p" "${XDG_CONFIG_HOME:-$HOME/.config}/catt/catt.cfg" 2> /dev/null | head -n 1); printf "default\\t%s\\n" "$d"; '
    .. 'catt scan -j 2> /dev/null | jq -r \'to_entries[] | [.value.host, (.value.friendly_name | gsub("^\\\\s+|\\\\s+$"; "")), (.value.manufacturer // ""), (.value.model_name // "")] | @tsv\''
local SPEAKER = { "mini", "audio", "speaker", "home$", "max$", "chromecast audio" }
local cast_host = nil
local function scan()
    st.scanning = true
    cast_tvs = {}
    mp.command_native_async({ name = "subprocess", args = { "sh", "-c", SCAN }, capture_stdout = true, playback_only = false }, function(ok, r)
        st.scanning = false
        if not ok or not r then wake() return end
        if r.status == 3 then st.pick = false; say("Casting needs catt (yay -S catt)", 3); wake() return end
        local def, screens, speakers = "", {}, {}
        for line in (r.stdout or ""):gmatch("[^\n]+") do
            local a, b, c, d = line:match("^([^\t]*)\t([^\t]*)\t?([^\t]*)\t?([^\t]*)$")
            if a == "default" then def = (b or ""):gsub("^%s+", ""):gsub("%s+$", "")
            elseif a and a ~= "" then
                local tv = { host = a, name = (b ~= "" and b or a) }
                local m = (d or ""):lower()
                local spk = false
                for _, k in ipairs(SPEAKER) do if m:find(k) then spk = true end end
                tv.kind = spk and "Speaker  ·  sound only" or (((c or "") .. " " .. (d or "")):gsub("^%s+", ""):gsub("%s+$", ""))
                if tv.kind == "" then tv.kind = a end
                tv.on = def ~= "" and (def == tv.host or def == tv.name)
                if spk then speakers[#speakers + 1] = tv else screens[#screens + 1] = tv end
            end
        end
        for _, tv in ipairs(speakers) do screens[#screens + 1] = tv end
        for i = 1, math.min(#screens, 8) do cast_tvs[i] = screens[i] end
        wake()
    end)
end
local function cast_to(dev)
    local path = mp.get_property("path")
    if not path or path == "" or not dev then return end
    local at = tostring(math.floor(prop("time-pos", 0) or 0))
    st.pick = false
    st.casting = true
    cast_host = dev.host
    say("Sending it to " .. dev.name .. "…", 12)
    mp.command_native_async({ name = "subprocess", args = { "catt", "-d", dev.host, "set_default" }, playback_only = false }, function() end)
    mp.command_native_async({ name = "subprocess", args = { "sh", "-c", CAST, "sh", path, at, dev.host }, capture_stdout = true, playback_only = false }, function(ok, r)
        if ok and r and r.status == 0 then
            remote_start(dev, tonumber(at) or 0); say("Playing on " .. dev.name, 2.5)
        else
            st.casting = false
            local why = r and (r.stdout or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("^Error:%s*", "")
            say("Could not cast: " .. ((why and why ~= "") and why or (dev.name .. " did not answer")), 4)
        end
        wake()
    end)
    wake()
end
local function cast()
    if st.casting then return end
    if st.pick then st.pick = false; wake() return end
    local path = mp.get_property("path")
    if not path or path == "" then return end
    if not has_catt() then say("Casting needs catt (yay -S catt)", 3); wake(); return end
    st.pick = true
    scan()
    wake()
end
local function cast_stop()
    if not has_catt() then say("Casting needs catt (yay -S catt)", 3); wake(); return end
    local args = cast_host and { "catt", "-d", cast_host, "stop" } or { "catt", "stop" }
    mp.command_native_async({ name = "subprocess", args = args, playback_only = false }, function() end)
    remote_stop("Stopped the TV")
end
local function press(id)
    if (id == "play" or id == "bigplay") and tv.on then tv_toggle()
    elseif id == "mute" and tv.on then tv_mute()
    elseif id == "play" or id == "bigplay" then
        if prop("eof-reached", false) then mp.commandv("seek", "0", "absolute"); mp.set_property_bool("pause", false)
        else mp.command("cycle pause") end
    elseif id == "prev" then mp.command("playlist-prev")
    elseif id == "next" then mp.command("playlist-next")
    elseif id == "full" then mp.command("cycle fullscreen")
    elseif id == "close" then mp.command("quit")
    elseif id == "info" then st.info = not st.info
    elseif id == "loop" then toggle_loop()
    elseif id == "speed" then if prop("speed", 1) >= SPEEDS[#SPEEDS] then mp.set_property_number("speed", 1); say("Speed 1×") else cycle_speed(true) end
    elseif id == "subs" then cycle_track("sub", "Subtitles")
    elseif id == "mute" then mp.command("cycle mute")
    elseif id == "cast" then if st.casting then cast_stop() else cast() end
    elseif id:match("^tv%d+$") then cast_to(cast_tvs[tonumber(id:sub(3))])
    elseif id == "peek_files" and st.err_path then
        local files = (opts.shell ~= "" and (opts.shell .. "/bin/vitreus-files")) or "vitreus-files"
        mp.command_native_async({ name = "subprocess", args = { "setsid", files, st.err_path }, detach = true, playback_only = false }, function() end)
    end
    wake()
end

mp.add_forced_key_binding("MBTN_LEFT", "vp-click", function(e)
    local id = under(st.mx, st.my)
    if st.shown < 0.5 then id = nil end
    if e.event == "down" and st.pick and not (id and (id == "pick" or id == "cast" or id:match("^tv%d+$"))) then
        st.pick = false; wake(); return
    end
    if e.event == "down" then
        if id == "seek" then st.drag = "seek"; seek_to(st.mx, false)
        elseif id == "vol" then st.drag = "vol"; vol_to(st.mx)
        elseif id and id ~= "pill" then press(id)
        elseif not id and wave_click(st.mx, st.my) then wake()
        elseif not id then
            -- on the video: play or pause, unless it was the first half of a double click
            if st.click_timer then st.click_timer:kill() end
            st.click_timer = mp.add_timeout(0.26, function() st.click_timer = nil; press("play") end)
        end
    elseif e.event == "up" then
        if st.drag == "seek" then seek_to(st.mx, true) end
        st.drag = nil
    end
    wake()
end, { complex = true })
mp.add_forced_key_binding("MBTN_LEFT_DBL", "vp-dbl", function()
    if st.click_timer then st.click_timer:kill(); st.click_timer = nil end
    if st.shown > 0.5 and under(st.mx, st.my) then return end
    mp.command("cycle fullscreen")
end)

-- ── the keys input.conf hands here ──
mp.add_key_binding(nil, "subs", function() cycle_track("sub", "Subtitles") end)
mp.add_key_binding(nil, "audio", function() cycle_track("audio", "Sound") end)
mp.add_key_binding(nil, "faster", function() cycle_speed(true); wake() end)
mp.add_key_binding(nil, "slower", function() cycle_speed(false); wake() end)
mp.add_key_binding(nil, "loop", function() toggle_loop(); wake() end)
mp.add_key_binding(nil, "info", function() st.info = not st.info; wake() end)
mp.add_key_binding(nil, "escape", function()
    if st.pick then st.pick = false; wake()
    elseif prop("fullscreen", false) then mp.set_property_bool("fullscreen", false)
    elseif st.info then st.info = false; wake()
    else mp.command("quit") end
end)
local function wheel(dir)
    if tv.on then
        if st.shown > 0.5 and (under(st.mx, st.my) == "vol" or under(st.mx, st.my) == "mute") then tv_vol((tv.vol or 50) + 5 * dir)
        else tv_seek(tv_now() + 5 * dir) end
        st.moved = now(); wake()
        return
    end
    if st.shown > 0.5 and (under(st.mx, st.my) == "vol" or under(st.mx, st.my) == "mute") then
        mp.commandv("add", "volume", tostring(5 * dir))
        say(string.format("Sound %d %%", math.floor(prop("volume", 100) + 0.5)), 0.8)
    else
        mp.commandv("seek", tostring(5 * dir))
    end
    st.moved = now()
    wake()
end
mp.add_key_binding(nil, "cast", cast)
mp.add_key_binding(nil, "cast_stop", cast_stop)
mp.add_key_binding(nil, "wheel_up", function() wheel(1) end)
mp.add_key_binding(nil, "wheel_down", function() wheel(-1) end)

-- ── what changes it ──
local function size()
    local d = prop("osd-dimensions", {})
    st.w, st.h = d.w or 0, d.h or 0
    st.s = prop("display-hidpi-scale", 1) or 1
    wake()
end
mp.observe_property("osd-dimensions", "native", size)
mp.observe_property("display-hidpi-scale", "native", size)
for _, p in ipairs({ "pause", "eof-reached", "fullscreen", "volume", "mute", "speed", "loop-file", "playlist-pos", "track-list", "duration" }) do
    mp.observe_property(p, "native", function() wake() end)
end
mp.register_event("start-file", function() st.err = nil; st.err_path = mp.get_property("path"); if st.err_path and st.err_path:find("^%a[%w+.-]*://") then st.err_path = nil end; st.moved = now(); wake() end)
mp.register_event("end-file", function(e)
    if e.reason == "error" then
        st.err = e.file_error or "mpv could not read it"
        wake()
    end
end)

-- ── the theme, on the fly ──
-- A new theme (Settings > Theme) and a new wallpaper's colours (Iris) rewrite the shell's palette.plm, as they do for View, which reloads with it. Nothing
-- here polls: ../watch-palette.py waits on the file, asleep (inotify), until it changes, and then the colours are read from it again and the look is asked of Vitreus
-- again (`look_v`, as View and bin/vitreus-view ask it: 1 Retro, 2 UwU, 3 Cyber and Proxy, 7 Doodle; the rest Glass), and the watch starts again.
-- The watcher goes with the player. VIEW_LOOK, set to try a look, keeps the one it gave.
local LOOK_OF = { [0] = 0, [1] = 1, [2] = 2, [3] = 3, [7] = 4 }
local function read_palette()
    local f = io.open(opts.palette, "r")
    if not f then return end
    local body = f:read("*a")
    f:close()
    for _, k in ipairs(THEMED) do
        local hex = body:match("let%s+" .. k .. "%s*=%s*#(%x%x%x%x%x%x)")
        if hex then C[k] = hex:lower() end
    end
    derive()
end
local function ask_look()
    if os.getenv("VIEW_LOOK") then return end
    mp.command_native_async({ name = "subprocess", args = { "pleamar", "--say", "vitreus", "get look_v" }, capture_stdout = true, capture_stderr = true, playback_only = false },
        function(ok, r)
            if not ok or not r or r.status ~= 0 then return end
            local v = tonumber((r.stdout or ""):match("%-?%d+"))
            if v then
                local new = LOOK_OF[v] or 0
                if new ~= look then look = new; derive(); wake() end
            end
        end)
end
-- ../watch-palette.py: one python process asleep on inotify until the file changes, then it ends (mpv ending kills it, and nothing is left)
local WATCHER = mp.command_native({ "expand-path", "~~/watch-palette.py" })
local watcher = nil
local stopping = false
local function watch()
    if stopping then return end
    watcher = mp.command_native_async({ name = "subprocess", args = { "python3", "-I", WATCHER, opts.palette }, playback_only = false, capture_stdout = true },
        function(ok, r)
            watcher = nil
            if stopping then return end
            if not ok or not r or r.status ~= 0 then return end          -- (no python, or it could not watch: the theme is the one it started with)
            -- a theme writes the file in one go, but give it a moment, and gather what comes with it
            mp.add_timeout(0.3, function() read_palette(); ask_look(); wake(); watch() end)
        end)
end
if opts.palette ~= "" then read_palette(); watch() end
mp.register_event("shutdown", function()
    stopping = true
    if watcher then mp.abort_async_command(watcher) end
end)
