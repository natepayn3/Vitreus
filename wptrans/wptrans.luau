-- The wallpaper's own layer: its transitions (the pickers' picks and tries, and the shell's own changes while the parallax is on) and the parallax.
-- It is told what was picked (`text target`; `ox`, `oy` for where it starts; `tkind`, `dur`) and then `go` or `try` (see «A change», below).

local busy = false
local home = ""
local counter = 0
run("printenv", { "HYPRLAND_INSTANCE_SIGNATURE" }, function(out, code)
    if code == 0 and (out or "") ~= "" then fact.wp_dec = 1 return end
    -- Umbriel: a right press on the bare wallpaper reaches this layer too (pleamar-wm keeps it in its window manager's scene instead, see vitreus.luau)
    run("printenv", { "UMBRIEL_SOCKET" }, function(o, c)
        fact.wp_dec = (c == 0 and (o or "") ~= "") and 1 or 0
    end)
end)
run("printenv", { "HOME" }, function(out) home = (out or ""):gsub("%s+$", "") end)

-- A dissolve leaves the picture and the shader's work on the card (~115 MB more, for good: emptying `src` does not give it back). A while after the
-- last one the scene starts again, clean: it quits and its keeper starts it again in ~3 s. 35 s, so that it has always been up over the 30 s within
-- which the keeper counts a stop as a quick one (twenty of those and it gives up), and so that picking several wallpapers in a row restarts it once.
local REFRESH_MS = 35000
local done_n = 0
local function refresh_later()
    done_n = done_n + 1
    local mine = done_n
    after(REFRESH_MS, function()
        if mine ~= done_n or busy or fact.para then return end      -- with the parallax on it stays: its picture would be gone for the seconds a restart takes
        run("pleamar", { "--say", "wptrans", "quit" }, function() end)
    end)
end

-- ── The pictures ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────
-- Each wallpaper is made ready once (`prep`): turned the way its camera says, made smaller where it is bigger than 4096 a side, kept in its own shape (the
-- scene covers each monitor with it, `fit: cover`, cut to that monitor's shape). Eight names in turn, remembered by wallpaper: going back to a card
-- just passed finds its picture made. (A name is only reused eight pictures later; at most three are on screen or on their way.)
-- Most wallpapers need none of that (upright, no bigger than 4096 a side, a plain 8-bit JPEG or PNG): those are drawn from their own file, which saves the
-- fifth of a second the copy takes (`AS_IS`, asked of `identify` once each, a few milliseconds). Only one big enough to be a texture of its own, though:
-- a smaller one goes into the atlas, where every new name takes new room, so it still gets one of the eight names.
local PREP, RING, ring_at, prep_wait, AS_IS = {}, {}, 0, {}, {}
local make
local function prep(path, done)
    if PREP[path] then done(PREP[path]) return end
    if AS_IS[path] then done(path) return end
    if AS_IS[path] == false or path:find("?", 1, true) then make(path, done) return end
    if prep_wait[path] then table.insert(prep_wait[path], done) return end
    prep_wait[path] = { done }
    run("magick", { "identify", "-ping", "-format", "%w %h %[orientation] %m %[colorspace] %z", path .. "[0]" }, function(out, code)
        local w, h, turn, kind, space, depth = (out or ""):match("^(%d+) (%d+) (%S+) (%S+) (%S+) (%d+)")
        w, h = tonumber(w) or 0, tonumber(h) or 0
        AS_IS[path] = code == 0 and w <= 4096 and h <= 4096 and (w > 2046 or h > 2046 or w * h > 1100000)
            and (turn == "Undefined" or turn == "TopLeft") and (kind == "JPEG" or kind == "PNG") and (space == "sRGB" or space == "Gray") and depth == "8"
        local list = prep_wait[path]
        prep_wait[path] = nil
        for _, fn in ipairs(list or {}) do prep(path, fn) end
    end)
end
make = function(path, done)
    if PREP[path] then done(PREP[path]) return end
    if prep_wait[path] then table.insert(prep_wait[path], done) return end
    prep_wait[path] = { done }
    local dir = home .. "/.cache/pleamar/wptrans"
    run("mkdir", { "-p", dir }, function()
        ring_at = ring_at % 8 + 1
        local old = RING[ring_at]
        if old then PREP[old] = nil end
        RING[ring_at] = path
        local file = dir .. "/prep-" .. ring_at .. ".jpg"
        run("magick", { path .. "[0]", "-auto-orient", "-resize", "4096x4096>", "-quality", "92", file }, function(_, code)
            if code == 0 then PREP[path] = file else RING[ring_at] = nil; file = nil end
            local list = prep_wait[path]
            prep_wait[path] = nil
            for _, fn in ipairs(list or {}) do fn(file) end
        end)
    end)
end

-- ── The parallax ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────
-- The wallpaper's picture, drawn a little larger than the screen and moved against the mouse. The shell says when (`para_set`, with `para_want` and
-- `pwall`): at its start, when the switch is pressed, when the wallpaper changes. It has two pictures, `pa` and `pb`: `pfront` says which is the one shown;
-- a change comes in on the other, and when it is over the two trade places (nothing is loaded again, so nothing flickers).
local para_n, para_path = 0, nil
local function slot_text(back) return ((fact.pfront == 0) == (back == true)) and "pb_src" or "pa_src" end
-- The first picture, or one after the parallax was off: the shown one fades out (awww's own wallpaper is under it), and the new one fades in.
local function para_make(path)
    run("vitreus-wallpaper", { "query" }, function(out)
        path = path or (out or ""):match("currently displaying: image: ([^\n]+)")
        if not path or home == "" then return end
        if path == para_path and fact.pshow then return end
        para_n += 1
        local mine = para_n
        fact.pshow = false
        prep(path, function(file)
            if not file or mine ~= para_n then return end
            after(200, function()
                if mine ~= para_n or not fact.para then return end
                counter = counter + 1
                text[slot_text(false)] = file .. "?" .. counter
                para_path = path
                after(150, function() if mine == para_n and fact.para then fact.pshow = true end end)
            end)
        end)
    end)
end

-- ── A change ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────
-- `job`: { path, kind, dur, ox, oy, cen, try, shell }. `kind` is the transition (trans.wgsl: 0 fade … 5 ink), from `ox`, `oy` or the middle (`cen`).
-- A pick (`go`) or a card being tried (`try`) switches awww when the new picture covers the screen (a try without telling the shell it is the wallpaper
-- now); a change the shell made itself (`shell`, told by `para_set`) has awww switched already, and only plays on the parallax's picture.
-- With the parallax on it plays on its leaning picture; off, over awww, on `nimg`.
-- One plays at a time. One asked for meanwhile is made ready at once and, when it is, cuts the one playing short (that one jumps to its end) and starts:
-- going through the cards never waits for the one before to finish. Only the last one asked for is kept waiting.
local cur, waiting = nil, nil
local STAGE = 120                  -- ms the new picture is drawn, unseen, before it plays: a picture is only read in while it is drawn
local start
local function tell_shell(job)
    if not job.try and not job.shell and not job.told then
        job.told = true
        run("pleamar", { "--say", "vitreus", "emit wp_hex_done" }, function() end)
    end
end
local function next_one()
    busy, cur = false, nil
    refresh_later()
    local j = waiting
    waiting = nil
    if j then start(j) end
end
-- The end of one (on time, or cut short): awww gets it, the parallax's two pictures trade places or the overlay goes. `fn` once that is done.
local function land(job, fn)
    if job.landed then if fn then fn() end return end
    job.landed = true
    local switch = not job.shell and not job.void
    if job.para then
        if job.stage == "play" then
            fact.pfront = 1 - fact.pfront           -- the one that came in is the shown one now, already read in
            para_path = job.path
            fact.pshow = true
        end
        fact.pt_on = false
        fact.pstage = false
        if switch then
            run("vitreus-wallpaper", { "img", job.path, "--transition-type", job.stage == "play" and "none" or "fade" }, function() tell_shell(job) end)
        else
            tell_shell(job)
        end
        if fn then fn() end
        return
    end
    local function gone()
        tell_shell(job)
        -- awww has to have drawn it before the overlay goes, or the old wallpaper shows for a frame
        after(job.stage == "play" and 350 or 0, function()
            fact.active = false
            fact.nstage = false
            if fact.para and not job.void then para_make(job.path) end      -- (the parallax was on with no picture yet: it is made now)
            if fn then fn() end
        end)
    end
    if switch then
        run("vitreus-wallpaper", { "img", job.path, "--transition-type", job.stage == "play" and "none" or "fade" }, gone)
    else
        gone()
    end
end
start = function(job)
    busy, cur = true, job
    job.stage = "prep"
    job.para = fact.para and fact.pshow
    if job.para then fact.pstage = false else fact.nstage = false end
    prep(job.path, function(file)
        if cur ~= job then return end
        if not file then
            -- No picture to play (magick missing, or it cannot read this one): the wallpaper is still changed, with awww's own fade.
            job.stage = "none"
            land(job, next_one)
            return
        end
        counter = counter + 1
        job.stage = "stage"
        if job.para then
            text[slot_text(true)] = file .. "?" .. counter
            fact.pstage = true
        else
            text.src = file .. "?" .. counter
            fact.nstage = true
        end
        after(STAGE, function()
            if cur ~= job or job.landed then return end
            job.stage = "play"
            if job.para then
                fact.ptk, fact.pcen, fact.pdur, fact.pox, fact.poy = job.kind, job.cen, job.dur, job.ox, job.oy
                fact.pt_on = true
            else
                fact.gkind, fact.gox, fact.goy, fact.gcen, fact.gdur = job.kind, job.ox, job.oy, job.cen, job.dur
                fact.active = true
            end
            after(math.floor(job.dur * 1000) + 60, function()
                if cur ~= job or job.landed then return end
                land(job, next_one)
            end)
        end)
    end)
end
local function request(job)
    if home == "" then return end
    if not busy then start(job) return end
    if cur and cur.path == job.path and not cur.landed then           -- (the same one again: it is already on its way)
        if not job.try and not job.shell then cur.try, cur.shell = false, false end
        return
    end
    local old = waiting
    if old and not old.try and not old.shell then                     -- (a pick passed over still gets awww and the shell's word)
        old.stage = "none"; land(old)
    end
    waiting = job
    prep(job.path, function()
        if waiting ~= job or not cur then return end
        -- ready: the one playing jumps to its end, and this one starts
        waiting = nil
        local c = cur
        if c.try and c.stage ~= "play" then c.void = true end         -- (a card passed over before it showed: awww is not sent to it)
        land(c, function() if cur == c then busy, cur = false, nil end start(job) end)
    end)
end

on("para_set", function()
    fact.para = fact.para_want == true
    local dur = tonumber(fact.ptr_dur) or 0
    local kind = math.floor((tonumber(fact.ptr_kind) or 0) + 0.5)
    fact.ptr_dur, fact.ptr_kind = 0, 0
    if not fact.para then
        para_n += 1
        fact.pshow = false
        fact.pt_on = false
        fact.pstage = false
        para_path = nil
        return
    end
    local p = text.pwall ~= "" and text.pwall or nil
    -- (the same change, told again by the shell's watcher, or one already on its way here)
    if p and ((cur and cur.path == p) or (waiting and waiting.path == p) or (p == para_path and fact.pshow)) then return end
    if p and fact.pshow and dur > 0 then
        request({ path = p, kind = kind, dur = dur, ox = 0, oy = 0, cen = true, shell = true })
    else
        para_make(p)
    end
end)
-- This scene starts again by itself (below, and after an update): it asks the shell, which answers with `para_set`.
after(1500, function() run("pleamar", { "--say", "vitreus", "emit para_ask" }, function() end) end)

local function ask(try)
    local path = text.target
    if path == "" then return end
    request({ path = path, kind = math.floor((tonumber(fact.tkind) or 1) + 0.5), dur = tonumber(fact.dur) or 1.5,
              ox = tonumber(fact.ox) or 0, oy = tonumber(fact.oy) or 0, cen = fact.tcen == true, try = try })
end
on("go", function() ask(false) end)
on("try", function() ask(true) end)
-- The picker closed: a try waiting is dropped, and the one playing does not switch awww when it ends (the shell has put back, or kept, what it wants).
on("untry", function()
    if waiting and waiting.try then waiting = nil end
    if cur and cur.try then cur.void = true end
end)

-- Hyprland only: a right press on the wallpaper opens the desktop editor (desktopedit/), started if it is not running (it leaves a while after it is closed:
-- see desktopedit.luau). Once started it is told to open as soon as it answers, not after a fixed wait.
local function open_when_up(mon, tries)
    run("pleamar", { "--say", "desktopedit", "fact emon " .. mon, "fact open true" }, function(out, code)
        local up = code == 0 and (out or ""):find("?", 1, true) ~= 1
        if not up and tries < 30 then after(300, function() open_when_up(mon, tries + 1) end) end
    end)
end
on("edit_req", function()
    local mon = math.floor((tonumber(fact.mmon) or 0) + 0.5)
    run("pleamar", { "--say", "desktopedit", "fact emon " .. mon, "fact open true" }, function(_, code)
        if code ~= 0 then
            run("sh", { "-c", 'PATH="$HOME/.local/bin:$PATH" vitreus-keep "$HOME/.config/pleamar/shells/vitreus/desktopedit/desktopedit.plm" >/dev/null 2>&1 &' }, function() end)
            open_when_up(mon, 0)
        end
    end)
end)
