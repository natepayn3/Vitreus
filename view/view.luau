-- View's logic: which picture is shown, and the others of its folder. Nothing here is drawn.
--
-- It starts with $VIEW_START (a file, or a folder: its first picture), lists the pictures of that folder in the order Files gives names (case left aside,
-- numbers as numbers: img2 before img10), measures the one shown with ImageMagick (`identify -ping`, which reads only its header), and shows it.
-- pleamar reads PNG, JPEG, GIF, WebP and BMP itself; anything else (HEIC, AVIF, JPEG XL, TIFF, ICO, PSD...), and a photo whose camera wrote that it was
-- held turned (EXIF orientation), is first made into a PNG in the runtime folder ($XDG_RUNTIME_DIR/vitreus-view/<pleamar's pid>), which is gone with the session.
--
-- A PDF is read a page at a time (pdf.luau; its words, to copy and to find, pdftext.luau): it is opened by its own name, and is not listed among a folder's pictures.
--
-- The look is asked of Vitreus (`get look_v`, as Files does) when View starts and each time its window gets the keyboard, so a theme changed meanwhile is
-- taken up; $VIEW_LOOK (0 Glass, 1 Retro, 2 UwU, 3 Cyber, 4 Doodle) names one instead, to see them all without Vitreus.

local NATIVE = { png = true, jpg = true, jpeg = true, jpe = true, jfif = true, gif = true, webp = true, bmp = true }
-- Those a changed picture (cut, turned) can be written back as; of any other, View makes a PNG beside it.
local CAN_OVER = { png = true, jpg = true, jpeg = true, jpe = true, jfif = true, webp = true, gif = true, bmp = true }
local PICTURES = { "png", "jpg", "jpeg", "jpe", "jfif", "gif", "webp", "bmp", "svg", "tif", "tiff", "avif", "heic", "heif", "jxl", "ico", "tga", "psd", "qoi", "ppm", "pgm", "pnm", "xcf", "dng", "cr2", "nef", "arw" }
-- Videos are listed with the pictures: what is drawn of one is its first picture (a frame from a few seconds in, made with ffmpeg into the runtime folder),
-- and it plays in View's player (bin/vitreus-view hands it to mpv, with the others of its folder after it).
local VIDEOS = { "mp4", "m4v", "mkv", "webm", "mov", "avi", "wmv", "flv", "mpg", "mpeg", "m2ts", "mts", "ts", "ogv", "3gp", "3g2", "vob", "divx", "f4v" }
-- A PDF is a document of its own, not one of the folder's pictures: the arrows turn its pages (pdf.luau).
local pdf
local IS_VIDEO = {}
for _, e in ipairs(VIDEOS) do IS_VIDEO[e] = true end
-- Orientations that mean the picture is stored turned a quarter (its width and height swap once it is the right way up).
local QUARTER = { RightTop = true, LeftBottom = true, LeftTop = true, RightBottom = true }
-- Vitreus's look numbers (`look_v`) as View's: 1 Retro, 2 UwU, 3 Cyber (and Proxy), 7 Doodle; Milk (4) and Paper (6) are drawn as Glass, as Snap does.
local LOOKS = { [0] = 0, [1] = 1, [2] = 2, [3] = 3, [7] = 4 }

local st = {
    dir = nil,          -- the folder
    names = {},         -- its pictures, in order
    i = 0,              -- the one shown
    tmp = nil,          -- the runtime folder for the copies
    meta = {},          -- path -> what was found out about it: { src = what pleamar is given, w, h, rest = the line's own part, copy = true if src is a copy } or { bad = true }
    waiting = {},       -- path -> the callbacks waiting for it to be found out (one look at a file at a time)
    n = 0,              -- how many copies have been made
    shown = 0,          -- how many times a picture was shown (for `gen`)
    tap_at = false,     -- a first click is waiting for a second
    look_fixed = false, -- $VIEW_LOOK set: Vitreus is not asked
    toast_n = 0,
    hidden = false,     -- the file opened is a hidden one: hidden files are listed too
    rest = "",          -- the part of the line under the name that is the picture's own
    home = nil,         -- the home folder, written ~ in the details card
}

local function trim(s) return ((s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function ext_of(name) return (name:match("%.([^./]+)$") or ""):lower() end
local function base_of(p) return p:match("([^/]+)/*$") or p end

local function say(words)
    st.toast_n = st.toast_n + 1
    local n = st.toast_n
    text.toast = words
    fact.toast_on = true
    after(1800, function() if st.toast_n == n then fact.toast_on = false end end)
end

local function cut_words(v) v = v or "" if #v > 70 then return v:sub(1, 69) .. "…" end return v end

-- A number that is read has the session's decimal mark between its digits ("31,3 GB"): `locale decimal_point` (LC_NUMERIC, not the
-- language of the words), asked once at the start, as the shell does (`num_text` in vitreus.luau). Globals: no local is spent on them.
num_dec = "."
run("locale", { "decimal_point" }, function(out, code)
    local d = tostring(out or ""):match("%S+")
    if code == 0 and d then num_dec = d end
end)
function num_text(f, ...)
    local s = string.format(f, ...)
    if num_dec == "." then return s end
    return (s:gsub("(%d)%.(%d)", function(a, b) return a .. num_dec .. b end))
end
local function human(bytes)
    bytes = tonumber(bytes) or 0
    if bytes < 1024 then return string.format("%d B", bytes) end
    local units = { "KB", "MB", "GB" }
    local v, u = bytes / 1024, 1
    while v >= 1024 and u < #units do v = v / 1024; u = u + 1 end
    return num_text(v < 10 and "%.1f %s" or "%.0f %s", v, units[u])
end

-- Nothing to show: why, a softer line under it, and whether it is a problem (Peek, the cat who keeps the empty window company, wakes up then). Under it
-- is a button to Files: `where` is the folder it opens (nil: the Pictures folder), `label` what it says.
local function nothing(why, hint, sad, label, where)
    fact.ready = false
    fact.is_video = false
    fact.has_msg = true
    fact.sad = sad and true or false
    text.msg = why or ""
    fact.has_why = (why or "") ~= ""
    text.hint = hint or ""
    fact.has_hint = (hint or "") ~= ""
    text.browse = label or "Open image or video"
    st.browse = where
    fact.need_pw = false
end

local function current()
    local d = pdf and (pdf.path() or st.locked)
    if d then return d end
    return st.names[st.i] and (st.dir .. "/" .. st.names[st.i]) or nil
end
local function path_at(i) return st.names[i] and (st.dir .. "/" .. st.names[i]) or nil end

-- The line under the name: which of how many, then `rest` (its size in pixels, how big the file is, its format).
local function sub_line()
    local count = #st.names
    local which = count > 1 and string.format("%d of %d", st.i, count) or ""
    if which ~= "" and st.rest ~= "" then return which .. "  ·  " .. st.rest end
    return which ~= "" and which or st.rest
end

-- Finds out what a file is and gets it ready to draw: measured, and copied into a PNG when pleamar cannot read it as it is. Done once per file; `done(m)`
-- gets what `st.meta` keeps. What pleamar is given carries the file's modification time as its version (`?mtime`), the same every time it is asked for,
-- so the picture decoded for a neighbour in advance (below) is the very one shown when it comes, and a file changed meanwhile is read again.
local function clock(t)
    t = math.floor(tonumber(t) or 0)
    local h, m, sec = math.floor(t / 3600), math.floor(t / 60) % 60, t % 60
    if h > 0 then return string.format("%d:%02d:%02d", h, m, sec) end
    return string.format("%d:%02d", m, sec)
end

local preload    -- (below: the neighbours got ready in advance)
local function prepare(path, done)
    local m = st.meta[path]
    if m then done(m) return end
    if st.waiting[path] then table.insert(st.waiting[path], done) return end
    st.waiting[path] = { done }
    local function finish(res)
        st.meta[path] = res
        local list = st.waiting[path] or {}
        st.waiting[path] = nil
        for _, f in ipairs(list) do f(res) end
    end
    -- a video: how long it is, its size and how big the file is (ffprobe reads only the header, so it is known at once and can start playing);
    -- then, after, its first picture (from 5 s in, or its very first for a shorter one), shown where it is not playing
    if IS_VIDEO[ext_of(path)] then
        if not st.tmp then finish({ bad = true, why = "There is no room to open this video" }) return end
        st.n = st.n + 1
        local out_path = st.tmp .. "/" .. st.n .. ".png"
        local script = 'ffprobe -v error -select_streams v:0 -show_entries stream=width,height:stream_side_data=rotation:format=duration -of default=nw=1 "$1" 2> /dev/null; '
            .. 'stat -c "size=%s" "$1" 2> /dev/null'
        run("sh", { "-c", script, "sh", path }, function(out, code)
            out = out or ""
            local vw, vh = tonumber(out:match("width=(%d+)")), tonumber(out:match("height=(%d+)"))
            if not vw or vw == 0 or not vh or vh == 0 then finish({ bad = true, why = "This video could not be opened", video = true }) return end
            local dur, size = tonumber(out:match("duration=([%d.]+)")), out:match("size=(%d+)")
            local rot = tonumber(out:match("rotation=(%-?%d+)")) or 0
            local parts = { string.format("%d × %d", vw, vh) }
            if dur then parts[#parts + 1] = clock(dur) end
            if size then parts[#parts + 1] = human(size) end
            parts[#parts + 1] = "Video"
            -- the size it is drawn at: the first picture's (turned as the phone held it, no wider than 1920), worked out ahead of it
            local w, h = vw, vh
            if rot % 180 ~= 0 then w, h = vh, vw end
            if w > 1920 then h = math.floor(h * 1920 / w / 2 + 0.5) * 2; w = 1920 end
            local m = { src = nil, file = out_path, copy = true, video = true, w = w, h = h, rest = table.concat(parts, "  ·  ") }
            finish(m)
            local poster = 'ffmpeg -nostdin -v error -ss 5 -i "$1" -frames:v 1 -vf "scale=min(1920\\,iw):-2" -y "$2" 2> /dev/null; '
                .. '[ -s "$2" ] || ffmpeg -nostdin -v error -i "$1" -frames:v 1 -vf "scale=min(1920\\,iw):-2" -y "$2" 2> /dev/null; '
                .. '[ -s "$2" ]'
            run("sh", { "-c", poster, "sh", path, out_path }, function(_, c2)
                if c2 ~= 0 or st.meta[path] ~= m then return end
                m.src = out_path .. "?1"
                if current() == path then text.src = m.src end
                preload()
            end)
        end)
        return
    end
    -- the header: width, height, how the camera held it, the format; then how big the file is and when it was last changed
    run("sh", { "-c", 'magick identify -ping -format "%w %h %[orientation] %m %A\\n" "$1[0]" 2> /dev/null | head -n 1; stat -c "%s %Y" "$1" 2> /dev/null; '
        .. 'case "$1" in *.[gG][iI][fF]) echo moves ;; *.[wW][eE][bB][pP]) head -c 65536 "$1" | grep -qa ANMF && echo moves ;; *.[pP][nN][gG]) head -c 65536 "$1" | grep -qa acTL && echo moves ;; esac', "sh", path }, function(out)
        local moves = (out or ""):find("\nmoves") ~= nil
        local w, h, orient, fmt, alpha, size, mtime = (out or ""):match("^(%d+) (%d+) (%S*) ?(%S*) ?(%S*)\n(%d*) ?(%d*)")
        w, h = tonumber(w), tonumber(h)
        if not w or w == 0 or not h or h == 0 then finish({ bad = true }) return end
        local turned = orient ~= nil and orient ~= "" and orient ~= "Undefined" and orient ~= "TopLeft"
        local real_w, real_h = w, h
        if QUARTER[orient or ""] then real_w, real_h = h, w end
        local parts = { string.format("%d × %d", real_w, real_h) }
        if size and size ~= "" then parts[#parts + 1] = human(size) end
        if fmt and fmt ~= "" then parts[#parts + 1] = fmt end
        local rest = table.concat(parts, "  ·  ")
        local version = (mtime and mtime ~= "") and mtime or "1"
        -- whether some of it is see-through: its header says only that it could be (most screenshots do), so those are looked at (view/pics.py)
        local plain = finish
        local function finish(res)
            if alpha == "Undefined" or alpha == "False" or alpha == "Off" then if (fmt or "") ~= "GIF" then plain(res) return end end
            run("python3", { "pics.py", "see", res.file }, function(o) res.see = (o or ""):find("see") ~= nil; plain(res) end)
        end
        if NATIVE[ext_of(path)] and not turned then
            finish({ src = path .. "?" .. version, file = path, w = w, h = h, rest = rest, moves = moves })
            return
        end
        -- a copy pleamar can read
        if not st.tmp then finish({ bad = true, why = "There is no room to open this picture" }) return end
        st.n = st.n + 1
        local out_path = st.tmp .. "/" .. st.n .. ".png"
        run("sh", { "-c", 'magick "$1[0]" -auto-orient -define png:compression-level=1 "$2" 2> /dev/null && magick identify -ping -format "%w %h" "$2"', "sh", path, out_path }, function(o2, c2)
            local cw, ch = (o2 or ""):match("(%d+) (%d+)")
            cw, ch = tonumber(cw), tonumber(ch)
            if c2 ~= 0 or not cw then finish({ bad = true, why = "This picture could not be opened" }) return end
            finish({ src = out_path .. "?" .. version, file = out_path, copy = true, native = NATIVE[ext_of(path)] or false, w = cw, h = ch, rest = rest })
        end)
    end)
end

-- The pictures either side are got ready while this one is looked at, and drawn out of sight (`pre_a`, `pre_b` in the scene), so going to one of them
-- shows it at once instead of after it has been measured, copied and decoded.
preload = function()
    local count = #st.names
    if count < 2 then text.pre_a = ""; text.pre_b = "" return end
    local i = st.i
    local nexti = i % count + 1
    local previ = (i - 2) % count + 1
    local function one(k, slot)
        local p = path_at(k)
        if not p then return end
        prepare(p, function(m)
            if st.i ~= i then return end
            text[slot] = m.src or ""
        end)
    end
    one(nexti, "pre_a")
    if previ ~= nexti then one(previ, "pre_b") else text.pre_b = "" end
end

local fill_info

-- A video, here: pleamar's `video` plays it in the picture's place (the scene draws `vid.picture` there). `inplay` while one is open;
-- moving to another file closes it. Where pleamar has no `video` (an older one), Play hands it to View's player (mpv), as it always did.
local reel = { gen = 0 }        -- (the film along the timeline: `make_reel`, below)
local REEL_N = 10
local function stop_video()
    if fact.inplay then
        pcall(sys.call, "video.close")
        fact.inplay = false
        reel.gen = reel.gen + 1
        reel.waiting = nil
        model.reel = {}
        fact.reel_n = 0
    end
end
-- A picture that moves, played by view/moving.py as the live picture `moving` (over a socket in the runtime folder: its output is left for what it says).
-- Until its first frame is here (and for good, without Pillow or on a pleamar with no `stream`) its still first frame is what is seen.
local function stop_moving()
    if not st.moving then return end
    st.moving = nil
    fact.moving = false
    text.moving_src = ""
    pcall(function() stream.close("moving") end)
    if st.mover then pcall(write, st.mover) end           -- (its input closed: it ends)
    st.mover = nil
end
local function play_moving(path)
    stop_moving()
    if not st.tmp then return end
    st.moving = path
    st.mover_n = (st.mover_n or 0) + 1
    local n = st.mover_n
    local sock = st.tmp .. "/moving" .. n
    fact.mv_held = false
    fact.mv_n = 0
    fact.mv_at = 0
    st.mover = spawn("python3", { "moving.py", path, sock }, function(line)
        if n ~= st.mover_n or not st.moving then return end
        local word, arg = line:match("^(%S+) ?(.*)$")
        if word == "ready" then
            local ok, id = pcall(function() return stream.open("moving", { connect = "unix:" .. sock }) end)
            if ok and id ~= false then text.moving_src = "stream:moving" else stop_moving() end
        elseif word == "frames" then fact.mv_n = tonumber(arg) or 0
        elseif word == "at" then fact.mv_at = tonumber(arg) or 0
        elseif word == "saved" then say("Saved as " .. cut_words(base_of(arg))); st.changed()
        elseif word == "unsaved" then say("It could not be saved here") end
    end, nil, { stdin = "open" })
end
on("stream:moving", function(e)
    if e.state == "live" then
        if st.moving and st.moving == current() then fact.moving = true end
    elseif e.state == "error" or e.state == "ended" then fact.moving = false end
end)
on("mv_hold", function()
    if not st.mover then return end
    fact.mv_held = not fact.mv_held
    write(st.mover, fact.mv_held and "pause\n" or "play\n")
end)
on("mv_step", function(d)
    if not st.mover then return end
    fact.mv_held = true
    write(st.mover, "step " .. ((tonumber(d) or 1) < 0 and "-1" or "1") .. "\n")
end)
-- The frame held, as a PNG beside the file: "name (frame 12).png" (the helper writes it only where there is no such file yet).
on("mv_save", function()
    if not st.mover or not fact.mv_held or not st.moving then return end
    write(st.mover, "save " .. st.moving:gsub("%.[^./]+$", "") .. string.format(" (frame %d).png", fact.mv_at) .. "\n")
end)

-- The strip: small pictures of the folder about the one in its middle, made by view/pics.py (one helper, started with the first strip) and kept where every
-- program keeps its thumbnails. The scene has room for 49 (`thumbs`): those are what is asked for, and given again as each one comes.
local strip = { got = {}, asked = {}, n = 0, at = 1 }
local HALF = 24
local function strip_rows()
    local rows = {}
    local count = #st.names
    local from = math.max(1, math.min(strip.at - HALF, count - 2 * HALF))
    for i = from, math.min(count, from + 2 * HALF) do
        local p = path_at(i)
        rows[#rows + 1] = { i = i, pic = strip.got[p] or "", name = st.names[i], video = IS_VIDEO[ext_of(st.names[i])] or false, pin = p == st.pin }
    end
    return rows
end
local function strip_draw()
    if strip.soon then return end
    strip.soon = true
    after(30, function()                    -- (several come together: they are given together)
        strip.soon = false
        if fact.strip_on and not fact.is_doc then model.thumbs = strip_rows() end
    end)
end
local function strip_ask(p)
    if strip.got[p] ~= nil or strip.asked[p] then return end
    if not strip.id then
        strip.of = {}
        strip.id = spawn("python3", { "pics.py", "thumbs" }, function(line)
            local n, file = line:match("^(%d+)\t(.*)$")
            local path = strip.of[n]
            if not path then return end
            strip.of[n] = nil
            strip.asked[path] = nil
            if file ~= "-" then strip.got[path] = file; strip_draw() end      -- ("" stays: it cannot be made)
        end, function() strip.id = nil; strip.asked = {} end, { stdin = "open" })
        if not strip.id then return end
    end
    strip.n = strip.n + 1
    strip.of[tostring(strip.n)] = p
    strip.asked[p] = true
    write(strip.id, strip.n .. "\t" .. p .. "\n")
end
local function strip_fill(at)
    if not fact.strip_on or fact.is_doc or #st.names < 2 then return end
    strip.at = math.max(1, math.min(at or st.i, #st.names))
    model.thumbs = strip_rows()
    -- from the ends in, so that the middle is asked for last and made first
    for d = HALF, 0, -1 do
        for _, i in ipairs(d == 0 and { strip.at } or { strip.at - d, strip.at + d }) do
            local p = path_at(i)
            if p then strip_ask(p) end
        end
    end
end
on("strip_at", function(i) strip_fill(tonumber(i)) end)
on("strip_go", function(i)
    i = tonumber(i)
    if i and i ~= st.i and st.names[i] then show(i) end
end)

-- What View remembers from one window to the next: whether the strip is out, and what lies behind a see-through picture.
local function keep_ways()
    run("sh", { "-c", 'd="${XDG_DATA_HOME:-$HOME/.local/share}/pleamar/vitreus"; mkdir -p "$d" && printf "strip=%s\\nback=%s\\n" "$1" "$2" > "$d/view-ways"', "sh",
        fact.strip_on and "1" or "0", tostring(math.floor(fact.back)) }, function() end)
end
run("sh", { "-c", 'cat "${XDG_DATA_HOME:-$HOME/.local/share}/pleamar/vitreus/view-ways" 2> /dev/null' }, function(out)
    out = out or ""
    if out:find("strip=0") then fact.strip_on = false end
    local b = tonumber(out:match("back=([0-3])"))
    if b then fact.back = b end
end)
on("strip_flip", function()
    fact.strip_on = not fact.strip_on
    strip_fill()
    keep_ways()
end)
on("do_back", function()
    fact.back = (math.floor(fact.back) + 1) % 4
    say(({ [0] = "Nothing behind it", "A checkerboard behind it", "Black behind it", "White behind it" })[fact.back])
    keep_ways()
end)

-- Two side by side: the one shown stays on the right (`st.pin`), and the next picture comes up on the left, from where the arrows and the strip go on.
local function end_compare()
    if not fact.cmp then return end
    fact.cmp = false
    st.pin = nil
    strip_draw()
end
on("do_compare", function()
    if fact.cmp then end_compare() return end
    local path = current()
    local m = path and st.meta[path]
    if not m or m.bad or m.video or fact.is_doc then return end
    local n, to = #st.names, nil
    for d = 1, n - 1 do
        local i = (st.i + d - 1) % n + 1
        if not IS_VIDEO[ext_of(st.names[i])] then to = i break end
    end
    if not to then say("There is no other picture here") return end
    st.pin = path
    text.pin_src = m.src
    text.pin_name = st.names[st.i]
    text.pin_sub = m.rest
    fact.pin_w = m.w
    fact.pin_h = m.h
    fact.pin_see = m.see or false
    fact.playing = false
    fact.cmp = true
    show(to)
end)

-- The film along the timeline: pictures of the video from its start to its end (`reel`), one from the middle of each tenth, made by ffmpeg into the
-- runtime folder five at a time once the video plays, each shown as it comes. Another video, or none, and what is still being made for this one is not shown.
local function make_reel(path)
    reel.gen = reel.gen + 1
    local gen = reel.gen
    model.reel = {}
    fact.reel_n = 0
    if not st.tmp or not path then return end
    run("ffprobe", { "-v", "error", "-show_entries", "format=duration", "-of", "default=nw=1:nk=1", path }, function(out, code)
        local dur = tonumber(trim(out or ""))
        if gen ~= reel.gen or code ~= 0 or not dur or dur <= 0 then return end
        local rows = {}
        for i = 1, REEL_N do rows[i] = { pic = "" } end
        fact.reel_n = REEL_N
        model.reel = rows
        local dir = st.tmp .. "/reel" .. gen
        run("sh", { "-c", 'rm -rf "$1"/reel*; mkdir -p "$2"', "sh", st.tmp, dir }, function()
            local nexti, busy = 1, 0
            local function pump()
                while busy < 5 and nexti <= REEL_N and gen == reel.gen do
                    local i = nexti
                    nexti = nexti + 1
                    busy = busy + 1
                    local file = string.format("%s/%02d.png", dir, i)
                    -- the key picture at or before that moment, the only one decoded (a picture between two key ones needs all those before it),
                    -- on one thread and at low priority each, so the video playing keeps the processor it needs
                    run("nice", { "-n", "15", "ffmpeg", "-nostdin", "-v", "error", "-threads", "1", "-skip_frame", "nokey", "-noaccurate_seek",
                        "-ss", string.format("%.3f", (i - 0.5) / REEL_N * dur), "-i", path, "-frames:v", "1", "-an", "-vf", "scale=256:-2", "-y", file }, function(_, c)
                        busy = busy - 1
                        if gen ~= reel.gen then return end
                        if c == 0 then rows[i].pic = file; model.reel = rows end
                        pump()
                    end)
                end
            end
            pump()
        end)
    end)
end

local function play_here(path)
    -- decoded at the size it can be shown at, at most: the monitor's (2560 × 1440 covers what View opens on)
    local ok = pcall(sys.call, "video.open", path, 2560, 1440)
    if not ok then return false end
    end_compare()
    fact.inplay = true
    fact.playing = false
    -- the film is made once the video is playing (the scene says `vloaded`), so it never holds up the start
    reel.gen = reel.gen + 1
    reel.waiting = path
    model.reel = {}
    fact.reel_n = 0
    return true
end
on("vloaded", function()
    local path = reel.waiting
    reel.waiting = nil
    if fact.inplay and path then make_reel(path) end
end)

show = function(i)
    pdf.close()
    st.locked = nil
    -- going on from a video playing here to another video: that one plays too, as a playlist would
    if fact.inplay and #st.names > 0 then
        local n = #st.names
        local j = (i < 1) and n or ((i > n) and 1 or i)
        local next_name = st.names[j]
        if next_name and IS_VIDEO[ext_of(next_name)] then st.autoplay = next_name end
    end
    stop_video()
    stop_moving()
    local count = #st.names
    fact.count = count
    if count < 2 then end_compare() end
    if count == 0 then
        fact.idx = 0
        fact.has_name = false
        text.name = ""
        text.sub = ""
        fact.playing = false
        nothing(nil)                          -- an empty folder: no words, just Peek and the button
        return
    end
    if i < 1 then i = count elseif i > count then i = 1 end
    st.i = i
    fact.idx = i
    local path = current()
    if st.tmp then run("sh", { "-c", 'printf "%s" "$2" > "$1/current"', "sh", st.tmp, path }, function() end) end
    fact.has_name = true
    text.name = st.names[i]
    strip_fill(i)
    -- The copies made for pictures pleamar cannot read as they are (EXIF-turned photos, HEIC, TIFF...) are full size and live in the runtime
    -- folder, which is memory: only this picture's and its two neighbours' are kept. (Every one looked at stayed until logout.)
    do
        local keep = { [path] = true }
        if st.pin then keep[st.pin] = true end
        if count > 1 then
            keep[st.dir .. "/" .. st.names[(i % count) + 1]] = true
            keep[st.dir .. "/" .. st.names[((i - 2) % count) + 1]] = true
        end
        local gone = {}
        for p, m in pairs(st.meta) do
            if m.copy and not keep[p] then gone[#gone + 1] = m.file; st.meta[p] = nil end
        end
        if #gone > 0 then run("sh", { "-c", 'rm -f -- "$@"', "sh", table.unpack(gone) }, function() end) end
    end
    local known = st.meta[path] ~= nil
    if not known then fact.ready = false; fact.has_msg = false end
    -- a video asked for (opened from Files, or started with one) plays at once: pleamar finds out what it is on its own, alongside what is found out here
    if IS_VIDEO[ext_of(path)] and st.autoplay and base_of(st.autoplay) == base_of(path) then st.autoplay = nil; play_here(path) end
    prepare(path, function(m)
        if st.i ~= i or current() ~= path then return end            -- gone on to another meanwhile
        if m.bad then
            fact.is_video = false
            st.rest = ""
            text.sub = sub_line()
            nothing(m.why or "This file could not be read as a picture", m.why and "" or "It may be damaged, or a kind of file View does not know", true, "Show it in Files", path)
            preload()
            return
        end
        st.rest = m.rest
        fact.is_video = m.video and true or false
        st.shown = st.shown + 1
        fact.iw = m.w
        fact.ih = m.h
        fact.see = m.see or false
        fact.can_over = CAN_OVER[ext_of(path)] and not m.video and (not m.copy or m.native) or false
        text.src = m.src or ""
        text.sub = sub_line()
        fact.has_msg = false
        text.msg = ""
        fact.gen = st.shown
        fact.ready = true
        if m.moves then play_moving(path) end
        if fact.info_on then fill_info() end
        preload()
    end)
end

-- The folder's pictures, in order, and the one named chosen (or the first). `keep` keeps the one shown when it is still there.
local function list(dir, pick, after_list)
    local tests = {}
    for _, e in ipairs(PICTURES) do tests[#tests + 1] = '-iname "*.' .. e .. '"' end
    for _, e in ipairs(VIDEOS) do tests[#tests + 1] = '-iname "*.' .. e .. '"' end
    local hide = st.hidden and "" or '! -name ".*" '
    local script = 'cd "$1" 2> /dev/null || exit 3; find . -maxdepth 1 -type f ' .. hide .. '\\( ' .. table.concat(tests, " -o ") .. ' \\) -printf "%f\\n" | LC_ALL=C sort -f -V'
    run("sh", { "-c", script, "sh", dir }, function(out, code)
        if code == 3 then
            st.names = {}
            fact.count = 0
            nothing("This folder could not be opened", "It may be gone, or not yours to look in", true)
            return
        end
        local names = {}
        for line in (out or ""):gmatch("[^\n]+") do names[#names + 1] = line end
        st.dir = dir
        st.names = names
        local at = nil
        if pick then for k, n in ipairs(names) do if n == pick then at = k break end end end
        if after_list then after_list(at) end
    end)
end

local function open(path)
    path = trim(path)
    if path == "" then path = "." end
    run("sh", { "-c", 'if [ -d "$1" ]; then cd "$1" && pwd && echo; elif [ -e "$1" ]; then cd "$(dirname "$1")" && pwd && basename "$1"; else exit 4; fi', "sh", path }, function(out, code)
        local dir, pick = (out or ""):match("^([^\n]*)\n?([^\n]*)")   -- a folder gives its path alone: `run` drops the blank line after it
        if code ~= 0 or not dir or dir == "" then
            fact.has_name = path ~= "."
            text.name = base_of(path)
            nothing("This file is not there any more", "It was moved, renamed or put in the trash", true, "Open its folder in Files", path:match("^(.*)/[^/]*$"))
            return
        end
        if pick == "" then pick = nil end
        st.hidden = pick ~= nil and pick:sub(1, 1) == "."
        if pick and ext_of(pick) == "pdf" then
            end_compare()
            stop_video()
            stop_moving()
            fact.playing = false
            pdf.close()
            st.locked = nil
            st.dir = dir
            st.names = { pick }
            st.i = 1
            st.meta = {}
            local full = (dir == "/" and "" or dir) .. "/" .. pick
            fact.has_name = true
            text.name = pick
            text.sub = ""
            if st.tmp then run("sh", { "-c", 'printf "%s" "$2" > "$1/current"', "sh", st.tmp, full }, function() end) end
            pdf.open(full, st.page_again)
            st.page_again = nil
            return
        end
        list(dir, pick, function(at)
            if pick and not at then
                -- not a picture by its name (a file with no extension, say): shown by itself, if ImageMagick can read it
                table.insert(st.names, 1, pick)
                at = 1
            end
            show(at or 1)
        end)
    end)
end

pdf = require("pdf")({ st = st, say = say, human = human, trim = trim, nothing = nothing, fill_info = function() fill_info() end })
local words = require("pdftext")({ st = st, say = say, trim = trim }, pdf)      -- its words: chosen, copied, found
local marking = require("pdfmark")({ st = st, say = say, trim = trim, base_of = base_of, open_copy = function(path, page, pw)
    st.names = { base_of(path) }
    text.name = st.names[1]
    if st.tmp then run("sh", { "-c", 'printf "%s" "$2" > "$1/current"', "sh", st.tmp, path }, function() end) end
    pdf.open(path, page, { pw = pw ~= "" and pw or nil })
end }, pdf, words)                                                                -- and its marks

-- ── what the scene says ──
on("nav", function(d)
    d = tonumber(d) or 1
    if #st.names == 0 then return end
    if fact.is_doc then
        if d == -2 then pdf.go(1) elseif d == 2 then pdf.go(fact.count)
        elseif fact.playing and fact.idx >= fact.count then fact.playing = false       -- the slideshow ends with the document
        else pdf.go(fact.idx + d) end
        return
    end
    if st.locked then return end
    if d == -2 then show(1) elseif d == 2 then show(#st.names) else show(st.i + d) end
end)

-- a double click is two clicks inside 350 ms, without moving the picture between them
on("tap", function(still)
    if tonumber(still) ~= 1 then st.tap_at = false return end
    if st.tap_at then
        st.tap_at = false
        if fact.is_doc and words.double() then if fact.marking then marking.words() end return end      -- (on a word: it is chosen)
        emit("dbl")
        return
    end
    st.tap_at = true
    local mine = {}
    st.tap_token = mine
    -- one click alone, on a video playing here: pause it, or play it on
    after(350, function()
        if st.tap_token == mine then
            st.tap_at = false
            if fact.inplay then pcall(sys.call, "video.toggle") end
        end
    end)
end)

-- Edit: Snap opens the picture to draw on, as the Capture window's recent screenshots do (SNAP_FILE, the whole-screen layout), on the monitor that has
-- the pointer's focus, in the shell's typeface (View's own font setup, which bin/vitreus-view took from the shell, goes on to it). The path goes in as an argument, never into the script.
on("do_edit", function()
    local path = fact.is_doc and pdf.page_file() or current()
    if not path then return end
    local script = 'v="${VIEW_SHELL:-$HOME/.config/pleamar/shells/vitreus}"; p="$v/snap/snap.plm"; [ -f "$p" ] || exit 3; '
        .. 'pgrep -f "pleamar --scene $p" > /dev/null && exit 4; '
        .. 'o=$(hyprctl -j monitors 2> /dev/null | jq -r ".[] | select(.focused) | .name" 2> /dev/null | head -n 1); '
        .. 'export SNAP_FILE="$1" SNAP_FULL=1; '
        .. 'if [ -n "$o" ]; then SNAP_OUTPUT="$o" setsid pleamar --scene "$p" --no-hud --screen "$o" > /dev/null 2>&1 & else setsid pleamar --scene "$p" --no-hud > /dev/null 2>&1 & fi'
    run("sh", { "-c", script, "sh", path }, function(_, code)
        if code == 3 then say("Snap is not there")
        elseif code == 4 then say("Snap is already open")
        elseif code ~= 0 then say("Snap could not be opened") end
    end)
end)

-- The button under Peek: Files, at the folder `nothing` said (the file itself is shown selected, as Show in Files does), or else at the Pictures folder
-- (the home folder, without one). The picture chosen there comes back to this window (`open_req`), and that Files window closes.
on("do_browse", function()
    -- the button says «Opening Files» for a while (the scene set `opening`): long enough for Files to come up, then it is a button again
    st.open_n = (st.open_n or 0) + 1
    local n = st.open_n
    after(2500, function() if st.open_n == n then fact.opening = false end end)
    -- this window waits for what is chosen there (bin/vitreus-view hands it over): its name, for `pleamar --say`
    local wait = 'n=$VIEW_NAME; if [ -n "$n" ]; then d="${XDG_RUNTIME_DIR:-/tmp}/vitreus-view"; mkdir -p "$d" && printf "%s\\n" "$n" > "$d/waiting"; fi; '
    local script = wait .. 'v="${VIEW_SHELL:-$HOME/.config/pleamar/shells/vitreus}"; p=$1; '
        .. 'if [ -z "$p" ] || [ ! -e "$p" ]; then p=$(xdg-user-dir PICTURES 2> /dev/null); [ -n "$p" ] && [ -d "$p" ] || p=$HOME; fi; '
        .. 'VIEW_PICKER="${XDG_RUNTIME_DIR:-/tmp}/vitreus-view/waiting" setsid "$v/bin/vitreus-files" "$p" > /dev/null 2>&1 &'
    run("sh", { "-c", script, "sh", st.browse or "" }, function() end)
end)

local to_player                 -- (below, with Play: the player takes this window's place)

-- A picture handed over by bin/vitreus-view (chosen in Files after the button above): opened here, and this window brought to the front.
on("text:open_req", function(p)
    p = trim(p or "")
    if p == "" then return end
    fact.opening = false
    -- a video: it plays at once, here
    if IS_VIDEO[ext_of(p)] then st.autoplay = p end
    open(p)
    run("sh", { "-c", 'hyprctl dispatch focuswindow "pid:$PPID" > /dev/null 2>&1' }, function() end)
end)

-- Show in Files: its folder, with it chosen.
on("do_reveal", function()
    local path = current() or (st.dir and st.dir)
    if not path then return end
    run("sh", { "-c", 'v="${VIEW_SHELL:-$HOME/.config/pleamar/shells/vitreus}"; setsid "$v/bin/vitreus-files" "$1" > /dev/null 2>&1 &', "sh", path }, function() end)
end)

-- What the video says of itself, kept for the words below (its tracks' names, how fast it goes, where it is for Copy): reported with each picture, kept, nothing more.
local vrep = {}
pcall(sys.watch, "video", function(r) if type(r) == "table" then vrep = r end end)
-- Copy: the picture itself to the clipboard, as a PNG (what every program can paste); a PNG goes as it is. A video: the frame at the playhead.
on("do_copy_text", function() words.copy() end)
on("do_copy", function()
    local path = current()
    if not path then return end
    if fact.is_video then
        -- (held a moment before the end: at the very end there is no frame left to read)
        local pos, dur = tonumber(vrep.position) or 0, tonumber(vrep.duration) or 0
        if dur > 0.1 then pos = math.min(pos, dur - 0.1) end
        local at = string.format("%.3f", math.max(0, pos))
        local script = 'f=$(mktemp) && ffmpeg -v error -y -ss "$2" -i "$1" -frames:v 1 -c:v png -f image2pipe - > "$f" && [ -s "$f" ] && wl-copy -t image/png < "$f"; c=$?; rm -f "$f"; exit $c'
        run("sh", { "-c", script, "sh", path, at }, function(_, code)
            if code == 0 then say("Frame copied") else say("The frame could not be copied") end
        end, { output = false })
        return
    end
    if fact.is_doc then path = pdf.page_file() end
    if not path then return end
    local script = 'case "$1" in *.png|*.PNG) wl-copy -t image/png < "$1" ;; *) magick "$1[0]" -auto-orient png:- | wl-copy -t image/png ;; esac'
    run("sh", { "-c", script, "sh", path }, function(_, code)
        if code == 0 then say("Copied") else say("It could not be copied") end
    end, { output = false })   -- (wl-copy stays behind holding the clipboard: waiting for its output ended only at the next copy)
end)

-- The trash: `gio trash`, so it can be taken back out of it in Files. Then the next one (or the one before, at the end).
on("do_trash", function()
    local path = current()
    if not path then return end
    local i = st.i
    run("gio", { "trash", path }, function(_, code)
        if code ~= 0 then say("It could not be put in the trash") return end
        st.meta[path] = nil
        if path == st.pin then end_compare() end
        table.remove(st.names, i)
        say("Moved to the trash")
        if #st.names == 0 then show(1) else show(math.min(i, #st.names)) end
    end)
end)

-- The wallpaper: given to awww, as Files does; Vitreus sees awww change (it asks it every few seconds) and takes it as its own, Iris's colours and all.
-- A picture shown from a copy (HEIC, a turned photo...) is copied again where it stays (the runtime folder goes with the session): the data folder's
-- view-wallpapers/, under its own name.
on("do_wall", function()
    local path = current()
    local m = path and st.meta[path]
    if not m or m.bad or m.video then return end
    local function set(pic)
        run("awww", { "img", pic, "--transition-type", "fade", "--transition-duration", "0.8" }, function(_, code)
            say(code == 0 and "That is the wallpaper now" or "The wallpaper could not be changed (is awww running?)")
        end)
    end
    if not m.copy then set(path) return end
    local script = 'd="${XDG_DATA_HOME:-$HOME/.local/share}/pleamar/vitreus/view-wallpapers"; mkdir -p "$d" && n=$(basename "$2"); f="$d/${n%.*}.png"; cp "$1" "$f" && echo "$f"'
    run("sh", { "-c", script, "sh", m.file, path }, function(out, code)
        local f = trim(out)
        if code ~= 0 or f == "" then say("The wallpaper could not be changed") return end
        set(f)
    end)
end)

-- The folder read again after something of View's changed it: `pick` is shown, or the one shown stays (`st.changed()`, only the count and the strip).
st.changed = function(pick)
    local stay = st.names[st.i]
    if not st.dir then return end
    list(st.dir, pick or stay, function(at)
        if pick and at then show(at) return end
        if at then
            st.i = at
            fact.idx = at
            fact.count = #st.names
            text.sub = sub_line()
            strip_fill()
            preload()
        elseif stay then show(math.min(st.i, #st.names)) end
    end)
end

-- The picture cut to its box or kept turned (view/pics.py): a copy beside it, or over the file itself, which goes to the trash first, so it can be had back.
on("save_edit", function(e)
    local path = current()
    local m = path and st.meta[path]
    if not m or m.bad or m.video or fact.is_doc then fact.saving = false return end
    local over = tonumber(e.over) == 1 and fact.can_over
    local function n(v) return tostring(math.floor((tonumber(v) or 0) + 0.5)) end
    local src = CAN_OVER[ext_of(path)] and path or m.file
    run("python3", { "pics.py", "edit", src, path, over and "over" or "copy", n(e.x), n(e.y), n(e.w), n(e.h), n(e.t) }, function(out, code)
        fact.saving = false
        out = trim(out)
        if code ~= 0 or out == "" then
            say(code == 5 and "Nothing was changed: the trash would not take the old one" or code == 6 and "This folder cannot be written in" or "It could not be saved")
            return
        end
        fact.cropping = false
        if over then
            if path == st.pin then end_compare() end
            if m.copy then run("sh", { "-c", 'rm -f -- "$1"', "sh", m.file }, function() end) end
            st.meta[path] = nil
            strip.got[path] = nil
            say("Saved. The old one is in the trash")
            if current() == path then show(st.i) end
        else
            say("Saved as " .. cut_words(base_of(out)))
            if current() == path then st.changed(base_of(out)) else st.changed() end
        end
    end)
end)

-- Its name written again (the name at the top pressed, or F2): its ending stays as it is. A document with marks not saved yet keeps its name until they are.
on("do_rename", function()
    local path = current()
    if not path or not st.names[st.i] and not fact.is_doc then return end
    if fact.is_doc and fact.marks_n > 0 then say("Save the marked copy first") return end
    local name = base_of(path)
    local stem, ext = name:match("^(.+)(%.[^.]+)$")
    st.renaming = path
    text.rename_in = stem or name
    text.rename_ext = ext or ""
    emit("rename_go")
end)
on("do_renamed", function()
    local path = st.renaming
    st.renaming = nil
    local stem = trim(text.rename_in)
    if not path or path ~= current() then return end
    local old = base_of(path)
    local new = stem .. text.rename_ext
    if stem == "" or new == old then return end
    if stem:find("/", 1, true) or stem:find("%c") then say("A name cannot have a / in it") return end
    if #new > 255 then say("That name is too long") return end
    local dir = path:match("^(.*)/[^/]*$") or ""
    local to = dir .. "/" .. new
    -- (never over another file: the name is asked for first, and `mv -n` would not either)
    run("sh", { "-c", '[ -e "$2" ] || [ -L "$2" ] && ! [ "$1" -ef "$2" ] && exit 7; mv -nT -- "$1" "$2" 2> /dev/null && [ ! -e "$1" -o "$1" -ef "$2" ]', "sh", path, to }, function(_, code)
        if code == 7 then say("There is already one with that name") return end
        if code ~= 0 then say("It could not be renamed") return end
        say("Renamed")
        if fact.is_doc or ext_of(new) == "pdf" then
            st.page_again = fact.is_doc and fact.idx or nil
            open(to)
            return
        end
        if path == st.pin then st.pin = to; text.pin_name = new end
        local m = st.meta[path]
        st.meta[path] = nil
        strip.got[to], strip.got[path] = strip.got[path], nil
        if m then
            if not m.copy and not m.video and m.src then m.src = to .. m.src:sub(#path + 1); m.file = to end
            st.meta[to] = m
        end
        if st.moving == path then st.moving = to end
        for i, n in ipairs(st.names) do if n == old then st.names[i] = new end end
        if current() == to then
            text.name = new
            if m and not m.copy and not m.video and m.src then text.src = m.src end
            if st.tmp then run("sh", { "-c", 'printf "%s" "$2" > "$1/current"', "sh", st.tmp, to }, function() end) end
            if fact.info_on then fill_info() end
        end
        st.changed()
    end)
end)

-- Play: the video shown, in View's player (bin/vitreus-view: mpv, with the others of its folder after it). pleamar cannot draw a video itself, so the
-- player takes this window's place: it is put where this window is (Hyprland: `VIEW_AT`, floating or not and where), this window closes, and closing
-- the player closes it for good (View does not come back; `back` is no longer used by bin/vitreus-view). The slideshow stops.
to_player = function(what, back)
    local script = 'g=$(hyprctl -j clients 2> /dev/null | jq -r --argjson p "$PPID" \'.[] | select(.pid == $p) | "\\(if .floating then 1 else 0 end) \\(.at[0]) \\(.at[1]) \\(.size[0]) \\(.size[1])"\' 2> /dev/null | head -n 1); '
        .. 'v="${VIEW_SHELL:-$HOME/.config/pleamar/shells/vitreus}"; VIEW_AT="$g" VIEW_BACK="$2" VIEW_FROM="$VIEW_NAME" setsid "$v/bin/vitreus-view" "$1" > /dev/null 2>&1 < /dev/null & '
        .. '[ -n "$VIEW_NAME" ] || exit 9'
    -- this window closes once the player's is up (bin/vitreus-view says `bye`); started without a name to be told by, after a moment
    run("sh", { "-c", script, "sh", what, back or "" }, function(_, code)
        if code == 9 then after(900, function() emit("bye") end) end
    end)
end
on("vtoggle", function() if fact.inplay then pcall(sys.call, "video.toggle") end end)
on("vseek", function(t)
    st.scrub_to = nil
    if fact.inplay then pcall(sys.call, "video.seek", tonumber(t) or 0) end
end)
-- The timeline held and dragged: the picture follows, at most five times a second (each seek starts the decoders again); where it is let go is `vseek`.
on("vscrub", function(t)
    if not fact.inplay then return end
    st.scrub_to = tonumber(t) or 0
    if st.scrub_wait then return end
    local function go()
        if st.scrub_to then
            pcall(sys.call, "video.seek", st.scrub_to)
            st.scrub_to = nil
            st.scrub_wait = true
            after(200, function() st.scrub_wait = false; go() end)
        end
    end
    go()
end)
local SPEEDS = { 0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 3 }
local function speed_step(d)
    if not fact.inplay then return end
    local cur, at = tonumber(vrep.speed) or 1, 4
    for i, s in ipairs(SPEEDS) do if math.abs(s - cur) < 0.01 then at = i end end
    local to = SPEEDS[math.max(1, math.min(#SPEEDS, at + d))]
    pcall(sys.call, "video.speed", to)
    say(string.format("Speed %g×", to))
end
on("vfaster", function() speed_step(1) end)
on("vspeed_round", function()
    local cur = tonumber(vrep.speed) or 1
    if cur >= SPEEDS[#SPEEDS] - 0.01 then
        if fact.inplay then pcall(sys.call, "video.speed", 1) say("Speed 1×") end
    else speed_step(1) end
end)
on("vslower", function() speed_step(-1) end)
on("vsubs", function()
    if not fact.inplay then return end
    local n, cur = tonumber(vrep.subtitles) or 0, tonumber(vrep.subtitle) or -1
    if n == 0 then say("No subtitles") return end
    local to = (cur + 1 >= n) and -1 or (cur + 1)
    pcall(sys.call, "video.subtitle", to)
    -- (its name comes with the next report)
    after(150, function() say(to < 0 and "Subtitles off" or ("Subtitles: " .. (vrep.subtitle_name ~= "" and vrep.subtitle_name or tostring(to + 1)))) end)
end)
on("vaudio", function()
    if not fact.inplay then return end
    local n, cur = tonumber(vrep.audio_tracks) or 0, tonumber(vrep.audio_track) or 0
    if n < 2 then say(n == 0 and "No sound" or "Only one sound track") return end
    pcall(sys.call, "video.audio", (cur + 1) % n)
    after(150, function() say("Sound: " .. (vrep.audio_name or "")) end)
end)
on("vmute", function() if fact.inplay then pcall(sys.call, "video.mute") end end)
on("vvol", function(v)
    if not fact.inplay then return end
    pcall(sys.call, "video.volume", tonumber(v) or 1)
    pcall(sys.call, "video.mute", false)
end)
on("vloop", function()
    if not fact.inplay then return end
    -- (the report says whether it is on now: told once it has come)
    pcall(sys.call, "video.loop")
    after(120, function() say(st.vloop and "Loop off" or "Loop on"); st.vloop = not st.vloop end)
end)

on("do_play", function()
    local path = current()
    local m = path and st.meta[path]
    if not m or not m.video then return end
    if fact.inplay then pcall(sys.call, "video.toggle") return end
    if play_here(path) then return end
    fact.playing = false
    say("Opening it in the player…")
    to_player(path, path)
end)

-- A link written under Peek's button: a video's page (or the video itself) on the web, played in View's player (mpv finds the video with yt-dlp).
on("do_link", function()
    local url = trim(text.link)
    if url == "" then return end
    if not url:find("^https?://") then
        if url:find("^[%w-]+%.[%w.-]+/") or url:find("^www%.") then url = "https://" .. url
        else say("That is not a web link") return end
    end
    text.link = ""
    say("Opening it in the player…")
    to_player(url, current() or st.dir or st.home or "")
end)

-- Cast: the picture or the video shown, on a TV (a Chromecast, or a TV with one built in), with catt. Pressing Cast opens the list of what is on the
-- network (`catt scan`, a few seconds; TVs and screens first, speakers after them, which only play the sound), with the one used last marked; the
-- one chosen is used, and kept as catt's default (`set_default`), so the video player's Cast and the next time start from it. Pressed again while
-- it plays (lit), Cast stops that TV.
-- catt serves a file of this computer to the TV for as long as the TV shows it, so it is started apart (setsid) and outlives View; it is watched for
-- ten seconds, and if it gave up by then (the TV said no, it was not there), its last words are said here. A picture shown from a copy (HEIC, a
-- turned photo) goes as that copy, which the TV can read. A device is named by its address: a name can carry spaces of its own at the end.
local CAST = 'command -v catt > /dev/null 2>&1 || exit 3; log=$(mktemp); setsid catt -d "$2" cast "$1" > "$log" 2>&1 < /dev/null & pid=$!; i=0; '
    .. 'while [ $i -lt 20 ] && kill -0 $pid 2> /dev/null; do sleep 0.5; i=$((i + 1)); done; '
    .. 'if kill -0 $pid 2> /dev/null; then rm -f "$log"; exit 0; fi; wait $pid; c=$?; '
    .. 'if [ $c -eq 0 ]; then rm -f "$log"; exit 0; fi; grep -v "^[[:space:]]*$" "$log" | tail -n 1; rm -f "$log"; exit 1'
local SCAN = 'command -v catt > /dev/null 2>&1 || exit 3; '
    .. 'd=$(sed -n "s/^device *= *//p" "${XDG_CONFIG_HOME:-$HOME/.config}/catt/catt.cfg" 2> /dev/null | head -n 1); printf "default\\t%s\\n" "$d"; '
    .. 'catt scan -j 2> /dev/null | jq -r \'to_entries[] | [.value.host, (.value.friendly_name | gsub("^\\\\s+|\\\\s+$"; "")), (.value.manufacturer // ""), (.value.model_name // "")] | @tsv\''
local SPEAKER = { "mini", "audio", "speaker", "home$", "max$", "chromecast audio" }
local cast_tvs = {}
local cast_host = nil
local function is_speaker(model)
    local m = (model or ""):lower()
    for _, k in ipairs(SPEAKER) do if m:find(k) then return true end end
    return false
end
local function scan()
    fact.scanning = true
    st.scan_n = (st.scan_n or 0) + 1
    local n = st.scan_n
    run("sh", { "-c", SCAN }, function(out, code)
        if n ~= st.scan_n then return end
        fact.scanning = false
        if code == 3 then fact.cast_pick = false; say("Casting needs catt (yay -S catt)") return end
        local def = ""
        local screens, speakers = {}, {}
        for line in (out or ""):gmatch("[^\n]+") do
            local a, b, c, d = line:match("^([^\t]*)\t([^\t]*)\t?([^\t]*)\t?([^\t]*)$")
            if a == "default" then def = trim(b or "")
            elseif a and a ~= "" then
                local tv = { host = a, name = b ~= "" and b or a, maker = c or "", model = d or "" }
                if is_speaker(tv.model) then tv.kind = "Speaker  ·  sound only"; speakers[#speakers + 1] = tv
                else tv.kind = trim(tv.maker .. " " .. tv.model); screens[#screens + 1] = tv end
            end
        end
        for _, tv in ipairs(speakers) do screens[#screens + 1] = tv end
        cast_tvs = {}
        local rows = {}
        for i, tv in ipairs(screens) do
            if i > 8 then break end
            cast_tvs[i] = tv
            local on = def ~= "" and (def == tv.host or def == tv.name)
            rows[i] = { name = tv.name, kind = tv.kind ~= "" and tv.kind or tv.host, on = on }
        end
        model.tvs = rows
        fact.tv_n = #rows
    end)
end
local function cast_to(tv)
    local path = current()
    local m = path and st.meta[path]
    if not m or m.bad then return end
    local what = (m.copy and not m.video) and m.file or path
    fact.playing = false
    fact.casting = true
    cast_host = tv.host
    say("Sending it to " .. tv.name .. "…")
    run("sh", { "-c", 'catt -d "$1" set_default > /dev/null 2>&1', "sh", tv.host }, function() end)
    run("sh", { "-c", CAST, "sh", what, tv.host }, function(out, code)
        if code == 0 then say("On " .. tv.name) return end
        fact.casting = false
        if code == 3 then say("Casting needs catt (yay -S catt)") return end
        local why = trim(out):gsub("^Error:%s*", "")
        say(why ~= "" and ("Could not cast: " .. cut_words(why)) or ("Could not cast: " .. tv.name .. " did not answer"))
    end)
end
on("do_cast", function()
    if fact.casting then
        fact.casting = false
        fact.cast_pick = false
        run("sh", { "-c", 'if [ -n "$1" ]; then catt -d "$1" stop; else catt stop; fi > /dev/null 2>&1', "sh", cast_host or "" }, function() end)
        say("Stopped the TV")
        return
    end
    if fact.cast_pick then fact.cast_pick = false return end
    local path = current()
    local m = path and st.meta[path]
    if not m or m.bad then return end
    fact.cast_pick = true
    scan()
end)
on("pick_tv", function(i)
    -- a video playing here goes on on the TV: here it waits
    if fact.inplay then pcall(sys.call, "video.pause") end
    local tv = cast_tvs[(tonumber(i) or -1) + 1]
    fact.cast_pick = false
    if tv then cast_to(tv) end
end)

-- The details card: what the file is, where, and what the camera wrote in it (EXIF), when it did. Filled again for each picture while it is open.
local function cut(v, n) if #v > n then return v:sub(1, n - 1) .. "…" end return v end
-- A video's details, from ffprobe (ImageMagick would decode every one of its pictures to count them, and the details never came).
local function fill_video_info(path, m, i)
    run("ffprobe", { "-v", "error", "-show_entries", "format=duration,bit_rate,format_long_name:stream=codec_type,codec_name,width,height,avg_frame_rate,channels,sample_rate:stream_tags=language,title", "-of", "json", path }, function(out, code)
        if st.i ~= i then return end
        local ok, j = pcall(json.decode, out or "")
        if code ~= 0 or not ok or type(j) ~= "table" then j = {} end
        local fmt, streams = j.format or {}, j.streams or {}
        local rows = {}
        local function add(k, v) if v and v ~= "" then rows[#rows + 1] = { k = k, v = v } end end
        add("Name", cut(st.names[i] or "", 44))
        local folder = st.dir or ""
        if st.home and st.home ~= "" and (folder == st.home or folder:sub(1, #st.home + 1) == st.home .. "/") then folder = "~" .. folder:sub(#st.home + 1) end
        if #folder > 44 then folder = "…" .. folder:sub(-43) end
        add("Folder", folder)
        local dur = tonumber(fmt.duration or "")
        if dur then
            local s = math.floor(dur + 0.5)
            add("Length", s >= 3600 and string.format("%d:%02d:%02d", s // 3600, (s // 60) % 60, s % 60) or string.format("%d:%02d", s // 60, s % 60))
        end
        local video, sounds, subs = nil, {}, {}
        for _, s in ipairs(streams) do
            if s.codec_type == "video" and not video and (tonumber(s.width) or 0) > 0 then video = s
            elseif s.codec_type == "audio" then sounds[#sounds + 1] = s
            elseif s.codec_type == "subtitle" then subs[#subs + 1] = s end
        end
        local function lang(s) local t = s.tags or {} return t.title or t.language end
        if video then
            add("Size", string.format("%d × %d px", video.width, video.height))
            local a, b = tostring(video.avg_frame_rate or ""):match("^(%d+)/(%d+)$")
            local fps = a and tonumber(b) > 0 and tonumber(a) / tonumber(b)
            add("Pictures", (string.upper(video.codec_name or "")) .. (fps and string.format("  ·  %g a second", math.floor(fps * 100 + 0.5) / 100) or ""))
        end
        if #sounds > 0 then
            local s = sounds[1]
            local ch = tonumber(s.channels or 0) or 0
            local say_ch = ({ [1] = "mono", [2] = "stereo", [6] = "5.1", [8] = "7.1" })[ch] or (ch > 0 and (ch .. " channels") or "")
            add("Sound", string.upper(s.codec_name or "") .. (say_ch ~= "" and ("  ·  " .. say_ch) or "") .. (#sounds > 1 and string.format("  ·  %d tracks", #sounds) or ""))
            if #sounds > 1 then
                local names = {}
                for k, x in ipairs(sounds) do names[#names + 1] = lang(x) or tostring(k) end
                add("Tracks", cut(table.concat(names, ", "), 44))
            end
        else
            add("Sound", "none")
        end
        if #subs > 0 then
            local names = {}
            for k, x in ipairs(subs) do names[#names + 1] = lang(x) or tostring(k) end
            add("Subtitles", cut(table.concat(names, ", "), 44))
        end
        local br = tonumber(fmt.bit_rate or "")
        if br then add("Bit rate", br >= 1e6 and num_text("%.1f Mb/s", br / 1e6) or string.format("%d kb/s", math.floor(br / 1000 + 0.5))) end
        add("Format", cut(fmt.format_long_name or "", 44))
        run("sh", { "-c", 'stat -c "%s|%y" "$1" 2> /dev/null', "sh", path }, function(o)
            if st.i ~= i then return end
            local size, when = (o or ""):match("^(%d+)|(%S+ %d+:%d+)")
            add("File", size and human(size) or nil)
            add("Modified", when)
            model.info = rows
            fact.info_n = #rows
        end)
    end)
end

fill_info = function()
    local path = current()
    local m = path and st.meta[path]
    if not path then model.info = {} fact.info_n = 0 return end
    local i = st.i
    if fact.is_doc then
        local rows = {}
        local function add(k, v) if v and v ~= "" then rows[#rows + 1] = { k = k, v = cut(v, 44) } end end
        add("Name", st.names[i])
        local folder = st.dir or ""
        if st.home and st.home ~= "" and (folder == st.home or folder:sub(1, #st.home + 1) == st.home .. "/") then folder = "~" .. folder:sub(#st.home + 1) end
        if #folder > 44 then folder = "…" .. folder:sub(-43) end
        add("Folder", folder)
        pdf.info(add, function() model.info = rows fact.info_n = #rows end)
        return
    end
    if m and m.video then fill_video_info(path, m, i) return end
    local fmt = '%m|%w|%h|%[colorspace]|%z|%n|%[EXIF:Make]|%[EXIF:Model]|%[EXIF:LensModel]|%[EXIF:DateTimeOriginal]|%[EXIF:ExposureTime]|%[EXIF:FNumber]|%[EXIF:PhotographicSensitivity]|%[EXIF:ISOSpeedRatings]|%[EXIF:FocalLength]\\n'
    -- (the frame count is not asked of a video: magick decodes every frame of one to count them, -ping or not, and a 15 s 1080p clip
    -- took 15+ GB; a few videos stepped through with this card open ran the machine out of memory and froze it)
    local count = (m and m.video) and "" or '; magick identify -ping -format "%n\\n" "$1" 2> /dev/null | tail -n 1'
    run("sh", { "-c", 'magick identify -format "' .. fmt .. '" "$1[0]" 2> /dev/null | head -n 1; stat -c "%s|%y" "$1" 2> /dev/null' .. count, "sh", path }, function(out)
        if st.i ~= i then return end
        local lines = {}
        for l in ((out or "") .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = l end
        local f = {}
        for v in ((lines[1] or "") .. "|"):gmatch("([^|]*)|") do f[#f + 1] = trim(v) end
        local size, when = (lines[2] or ""):match("^(%d+)|(%S+ %d+:%d+)")
        local frames = tonumber(lines[3] or "") or 1
        local rows = {}
        local function add(k, v) if v and v ~= "" then rows[#rows + 1] = { k = k, v = v } end end
        add("Name", cut(st.names[i] or "", 44))
        local folder = st.dir or ""
        if st.home and st.home ~= "" and (folder == st.home or folder:sub(1, #st.home + 1) == st.home .. "/") then folder = "~" .. folder:sub(#st.home + 1) end
        if #folder > 44 then folder = "…" .. folder:sub(-43) end        -- a long folder keeps its end, which is the part that says where it is
        add("Folder", folder)
        if m and not m.bad then add("Size", m.rest:match("^([^·]+)") and trim(m.rest:match("^([^·]+)")) .. " px") end
        add("File", size and human(size) or nil)
        add("Format", (f[1] or "") .. ((f[4] or "") ~= "" and ("  ·  " .. f[4]) or "") .. ((f[5] or "") ~= "" and ("  ·  " .. f[5] .. "-bit") or ""))
        if frames > 1 then add("Frames", tostring(frames)) end
        add("Modified", when)
        local cam = trim(((f[7] or "") .. " " .. (f[8] or "")))
        if f[8] and f[7] and f[8]:sub(1, #f[7]) == f[7] then cam = f[8] end     -- "Canon Canon EOS R6": the make is already in the model
        add("Camera", cut(cam, 44))
        add("Lens", cut(f[9] or "", 44))
        local taken = (f[10] or ""):gsub("^(%d+):(%d+):(%d+)", "%1-%2-%3")
        add("Taken", taken)
        local function num(v)
            local a, b = (v or ""):match("^(%d+)/(%d+)$")
            if a then return tonumber(a) / math.max(tonumber(b), 1) end
            return tonumber(v)
        end
        local ex = {}
        local et = num(f[11])
        if et then ex[#ex + 1] = et < 1 and string.format("1/%d s", math.floor(1 / et + 0.5)) or string.format("%g s", et) end
        local fn = num(f[12])
        if fn then ex[#ex + 1] = string.format("f/%g", math.floor(fn * 10 + 0.5) / 10) end
        local iso = (f[13] ~= "" and f[13]) or f[14]
        if iso and iso ~= "" then ex[#ex + 1] = "ISO " .. iso:match("^%d+") end
        local fl = num(f[15])
        if fl then ex[#ex + 1] = string.format("%g mm", math.floor(fl * 10 + 0.5) / 10) end
        add("Exposure", table.concat(ex, "  ·  "))
        model.info = rows
        fact.info_n = #rows
    end)
end
on("do_info", function()
    if not fact.is_doc and ext_of(current() or "") == "pdf" then return end      -- a document that is not open (locked, damaged) says nothing of itself
    fact.info_on = not fact.info_on
    if fact.info_on then fill_info() end
end)

-- Whether this window fills the screen, as Hyprland has it (`vfull`): asked after Full screen, and when the window comes back to the front (a key
-- of Hyprland's may have changed it meanwhile).
local function ask_full()
    run("sh", { "-c", [[hyprctl -j clients 2> /dev/null | jq -r --argjson p "$PPID" '.[] | select(.pid == $p) | .fullscreen' 2> /dev/null | head -n 1]] }, function(out)
        local n = tonumber(trim(out or ""))
        if n then fact.vfull = n > 0 end
    end)
end

-- The whole screen: Hyprland's fullscreen for this window, named by its process ($PPID of the shell run here), so it is this one whichever is active.
-- Hyprland 0.5x configured in Lua takes its dispatchers as Lua (`hl.dsp.window.fullscreen`), and answers anything else with an error: then the older words.
on("do_full", function()
    -- (the Lua is made by printf from a format in single quotes, so its own double quotes reach Hyprland as they are: inside the shell's double
    -- quotes they were taken for the shell's, and Hyprland got `mode = fullscreen`, a name it does not know)
    run("sh", { "-c", [[o=$(hyprctl dispatch "$(printf 'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle", window = "pid:%s" })' "$PPID")" 2>&1); ]]
        .. [[case $o in ok*) ;; *) hyprctl dispatch focuswindow "pid:$PPID" > /dev/null 2>&1; hyprctl dispatch fullscreen 0 > /dev/null 2>&1 ;; esac]] }, function()
        after(150, function() ask_full() end)
    end)
end)

-- ── the theme, asked of Vitreus ──
local GLASS_FACTS = { gop = "glass_op", gbend = "files_bend", grefr = "glass_refr", gdisp = "glass_disp", gclear = "glass_clear", gdome = "glass_dome", gmilk = "glass_milk", gsmoke = "glass_smoke", grim = "glass_rim" }
local function ask_theme()
    -- the shell's pencil (Settings > Style), for its slider drawn here
    for _, n in ipairs({ "pn_boil_i", "pn_wob_i", "pn_echo_i", "pn_shade_i", "pn_fill_i" }) do
        run("pleamar", { "--say", "vitreus", "get " .. n }, function(out, code)
            local v = code == 0 and out and tonumber(out:match("%-?%d+"))
            if v then fact[n] = v end
        end)
    end
    if not st.look_fixed then
        run("pleamar", { "--say", "vitreus", "get look_v" }, function(out, code)
            if code ~= 0 or not out then return end
            local v = tonumber(out:match("%-?%d+"))
            if v and v >= 0 then fact.look = LOOKS[v] or 0 end
        end)
    end
    run("pleamar", { "--say", "vitreus", "get glass_obs" }, function(out, code)
        if code == 0 and out then fact.obs = out:match("true") ~= nil end
    end)
    for mine, theirs in pairs(GLASS_FACTS) do
        run("pleamar", { "--say", "vitreus", "get " .. theirs }, function(out, code)
            if code ~= 0 or not out then return end
            if mine == "gbend" then fact.gbend = out:match("true") ~= nil
            else
                local n = tonumber(out:match("%-?[%d.]+"))
                if n then fact[mine] = n end
            end
        end)
    end
end

-- the window's corners, as Hyprland rounds them
local function ask_round()
    run("hyprctl", { "getoption", "decoration:rounding", "-j" }, function(out, code)
        local n = code == 0 and out and tonumber(out:match('"int"%s*:%s*(%-?%d+)'))
        if n and n >= 0 then fact.wr = n return end
        -- not Hyprland (pleamar-wm): the shell knows the windows' corners (Settings > Pleamar-WM)
        run("pleamar", { "--say", "vitreus", "get hy_round" }, function(o, c)
            local r = c == 0 and o and tonumber(o:match("%-?[%d.]+"))
            if r and r >= 0 then fact.wr = r end
        end)
    end)
end

-- the monitor's scale, for the real size
local function ask_scale()
    run("sh", { "-c", 'hyprctl -j monitors 2> /dev/null | jq -r ".[] | select(.focused) | .scale" 2> /dev/null | head -n 1' }, function(out)
        local s = tonumber(trim(out))
        if s and s > 0 then fact.dpr = s end
    end)
end

-- Back at the window: the theme may have changed, and so may the folder (a picture added or taken away elsewhere).
on("focused", function()
    ask_full()
    ask_theme()
    ask_round()
    if fact.is_doc or ext_of(current() or "") == "pdf" then pdf.check() return end
    -- The picture shown, changed meanwhile (the Edit button, another editor): read again. (The comment above `prepare` said so; nothing did.)
    local path = st.dir and st.names[st.i] and current() or nil
    local m = path and st.meta[path]
    -- (not a video: what is drawn of one is its first picture, a copy whose version is not the file's time, so it always looked changed, and the
    -- video playing here started again from its beginning every time the window came back to the front)
    if m and m.src and not m.video then
        run("sh", { "-c", 'stat -c %Y -- "$1"', "sh", path }, function(out)
            local v = trim(out)
            if v ~= "" and current() == path and not (m.src:sub(-#v - 1) == "?" .. v) then
                if m.copy then run("sh", { "-c", 'rm -f -- "$1"', "sh", m.file }, function() end) end
                st.meta[path] = nil
                strip.got[path] = nil
                show(st.i)
            end
        end)
    end
    if st.dir then
        local keep = st.names[st.i]
        list(st.dir, keep, function(at)
            if at then
                st.i = at
                fact.idx = at
                fact.count = #st.names
                text.sub = sub_line()          -- only the line under the name changes (which of how many)
                strip_fill()
            elseif keep then
                show(math.min(st.i, #st.names))         -- it went (renamed, deleted): the one in its place
            end
        end)
    end
end)

-- ── starting ──
run("printenv", { "VIEW_LOOK" }, function(out, code)
    local v = tonumber(trim(out))
    if code == 0 and v then st.look_fixed = true; fact.look = math.max(0, math.min(4, math.floor(v))) end
    ask_theme()
end)
run("printenv", { "HOME" }, function(out) st.home = trim(out) end)
ask_scale()
ask_round()
-- The runtime folder is named after pleamar's own process (the shell's $PPID), so it is the same when the scene reloads: a new theme rewrites ../palette.plm,
-- which reloads View and starts this logic again. The picture shown is kept there (`current`), and a reload opens it rather than the one View started with.
-- (the folders of View windows that have closed go first: each window left its own behind, copies and all, until logout)
run("sh", { "-c", 'for o in "${XDG_RUNTIME_DIR:-/tmp}"/vitreus-view/*/; do p=$(basename "$o"); case $p in *[!0-9]*) continue ;; esac; [ -d "/proc/$p" ] || rm -rf -- "$o"; done; '
    .. 'd="${XDG_RUNTIME_DIR:-/tmp}/vitreus-view/$PPID"; mkdir -p "$d" && chmod 700 "$d" && echo "$d" && { cat "$d/page" 2> /dev/null; echo; cat "$d/current" 2> /dev/null; true; }' }, function(out, code)
    local d, page, cur = (out or ""):match("^([^\n]*)\n?([^\n]*)\n?(.*)$")
    st.page_again = tonumber(page or "")          -- (a document's page, for the same reload)
    if code == 0 and d and d ~= "" then st.tmp = d end
    cur = trim(cur)
    if ext_of(cur) ~= "pdf" then st.page_again = nil end
    if cur ~= "" then open(cur) return end
    run("printenv", { "VIEW_START" }, function(o, c)
        local p = trim(o)
        if c ~= 0 or p == "" then p = "." end
        if IS_VIDEO[ext_of(p)] then st.autoplay = p end
        open(p)
    end)
end)
