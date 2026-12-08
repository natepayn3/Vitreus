-- The wallpaper library: what is remembered about each wallpaper, and how the pickers narrow and order them.
--
-- Kept in `wallpaper-library.json`, by path: { fav = true, skip = true, n = times it was put up, at = when it last was, mt = the file's own date,
-- w =, h = its size (0, 0: could not be read), iris = { i = intensity, g = ground } }. And in `wallpaper-filters.json` what the picker's bar is set to,
-- so it opens as it was left: { sort, type, shape, favs, dir, dark, base }.
--
--   sort   0 by colour (the tray's ramp) · 1 newest file · 2 last put up · 3 most colourful · 4 least colourful · 5 largest
--   type   0 all · 1 pictures · 2 videos
--   shape  0 any · 1 wide · 2 tall
--   favs   only the favourites
--   dir    a folder inside the wallpaper folder ("" all of them, "." the wallpaper folder's own pictures)
--   dark   the slideshow takes the darker wallpapers at night (Settings > Wallpaper)
--   base   the Iris intensity and ground last chosen by hand: what a wallpaper with none of its own takes
--
-- It hears no event and reads nothing of the shell's: vitreus.luau asks it, and tells it. (A module's handler reads the shell's globals as they were
-- when it loaded, see CLAUDE.md; so everything it needs comes in as an argument.)
return function()
    local L = {}
    local D = {}                              -- path -> record
    local V = { sort = 0, type = 0, shape = 0, favs = false, dir = "", dark = false, base = nil }
    local Q = {}                              -- the words typed in the picker's field, lower case: a wallpaper's name must hold each
    local last = nil                          -- the wallpaper last put up (so the same one, put up again, does not count twice)
    local wait_d, wait_v = false, false

    do
        local ok, t = pcall(sys.ask, "files.read", "wallpaper-library.json", "json")
        if ok and type(t) == "table" then
            if type(t.last) == "string" then last = t.last end
            if type(t.files) == "table" then
                for f, r in pairs(t.files) do if type(f) == "string" and type(r) == "table" then D[f] = r end end
            end
        end
        local ok2, v = pcall(sys.ask, "files.read", "wallpaper-filters.json", "json")
        if ok2 and type(v) == "table" then
            if type(v.sort) == "number" and v.sort >= 0 and v.sort <= 5 then V.sort = math.floor(v.sort) end
            if v.type == 1 or v.type == 2 then V.type = v.type end
            if v.shape == 1 or v.shape == 2 then V.shape = v.shape end
            V.favs = v.favs == true
            if type(v.dir) == "string" then V.dir = v.dir end
            V.dark = v.dark == true
            if type(v.base) == "table" and type(v.base.i) == "string" and type(v.base.g) == "string" then V.base = { i = v.base.i, g = v.base.g } end
        end
    end

    -- Written a moment after the last change: a run of them (a scan of the folder) is one file.
    local function save()
        if wait_d then return end
        wait_d = true
        after(1500, function()
            wait_d = false
            pcall(sys.call, "files.write", "wallpaper-library.json", { last = last, files = D })
        end)
    end
    local function save_view()
        if wait_v then return end
        wait_v = true
        after(400, function()
            wait_v = false
            pcall(sys.call, "files.write", "wallpaper-filters.json", V)
        end)
    end
    local function rec(f)
        local r = D[f]
        if not r then r = {}; D[f] = r end
        return r
    end

    function L.get(f) return D[f] end
    function L.view() return V end
    function L.set(k, v) V[k] = v; save_view() end
    -- Put up (not a try): counted once, however many times the same one is asked for in a row.
    function L.applied(f)
        if type(f) ~= "string" or f == "" or f == last then return end
        last = f
        local r = rec(f)
        r.n = (r.n or 0) + 1
        r.at = os.time()
        save()
    end
    -- `key`: "fav" or "skip". Answers what it is now.
    function L.toggle(f, key)
        local r = rec(f)
        r[key] = (not r[key]) or nil
        save()
        return r[key] == true
    end
    function L.is(f, key) local r = D[f]; return r ~= nil and r[key] == true end
    -- A picture sent to the trash: what was known of it goes with it.
    function L.forget(f) if D[f] then D[f] = nil; save() end end

    -- Iris, per wallpaper: the intensity and ground chosen while it was up; with none, the pair last chosen by hand; with neither, nil (nothing to change).
    function L.iris(f)
        local r = D[f]
        return (r and type(r.iris) == "table" and r.iris.i and r.iris.g) and r.iris or V.base
    end
    function L.set_iris(f, i, g)
        V.base = { i = i, g = g }
        save_view()
        if type(f) == "string" and f ~= "" then rec(f).iris = { i = i, g = g }; save() end
    end

    -- Any filter of the bar on (the colour swatches are the shell's own, and the words in the field are only the picker's).
    function L.active() return V.type ~= 0 or V.shape ~= 0 or V.favs or V.dir ~= "" end
    function L.set_q(s)
        Q = {}
        for w in tostring(s or ""):lower():gmatch("%S+") do Q[#Q + 1] = w end
    end
    function L.has_q() return #Q > 0 end
    -- The folder a wallpaper is in, as the bar names it: the first folder of its path inside the wallpaper folder, "." for one right in it.
    local function top(rel) return rel:match("^([^/]+)/") or "." end
    -- `rel`: its path inside the wallpaper folder; `video`: it is one; `words`: the field's words count too.
    function L.keep(f, rel, video, words)
        if V.type == 1 and video then return false end
        if V.type == 2 and not video then return false end
        local r = D[f]
        if V.favs and not (r and r.fav) then return false end
        if V.shape ~= 0 then
            if not (r and r.w and r.h and r.w > 0 and r.h > 0) then return false end
            if (V.shape == 1) ~= (r.w >= r.h) then return false end
        end
        if V.dir ~= "" and top(rel) ~= V.dir then return false end
        if words and #Q > 0 then
            local name = rel:lower()
            for _, w in ipairs(Q) do if not name:find(w, 1, true) then return false end end
        end
        return true
    end
    -- The folders the bar's menu offers: at most eight, by name, the wallpaper folder's own pictures first when there are folders beside them.
    -- A folder that was chosen and is gone is let go.
    function L.dirs(rels)
        local seen, out, own = {}, {}, false
        for _, rel in ipairs(rels) do
            local d = top(rel)
            if d == "." then own = true elseif not seen[d] then seen[d] = true; out[#out + 1] = d end
        end
        table.sort(out)
        while #out > 8 do table.remove(out) end
        if #out > 0 and own then table.insert(out, 1, ".") end
        if V.dir ~= "" then
            local there = false
            for _, d in ipairs(out) do if d == V.dir then there = true end end
            if not there then V.dir = ""; save_view() end
        end
        return out
    end

    -- The order, for every sort but the colour ramp (the picker's own). `colour(f)` gives { h, s, v } of a wallpaper.
    function L.order(files, colour)
        local key = {}
        for _, f in ipairs(files) do
            local r = D[f] or {}
            local k
            if V.sort == 1 then k = -(r.mt or 0)
            elseif V.sort == 2 then k = -(r.at or 0)
            elseif V.sort == 3 then k = -((colour(f) or {}).s or 0)
            elseif V.sort == 4 then k = (colour(f) or {}).s or 0
            else k = -((r.w or 0) * (r.h or 0)) end
            key[f] = k
        end
        table.sort(files, function(a, b)
            if key[a] ~= key[b] then return key[a] < key[b] end
            return a < b
        end)
        return files
    end

    -- What the sorts and the shape filter need of each file, read once in the background: its date (`stat`, sixty files a call) and its size
    -- (`magick identify`, or ffprobe for a video; two at a time). `done` is called when something new was learned.
    local gen = 0
    function L.scan(files, is_video, done)
        gen = gen + 1
        local mine = gen
        local dates, sizes = {}, {}
        for _, f in ipairs(files) do
            local r = D[f]
            if not (r and r.mt) then dates[#dates + 1] = f end
            if not (r and r.w) then sizes[#sizes + 1] = f end
        end
        if #dates == 0 and #sizes == 0 then return end
        local at, busy = 1, 0
        local function size_pump()
            if mine ~= gen then return end
            if at > #sizes and busy == 0 then save(); done(); return end
            while busy < 2 and at <= #sizes do
                local f = sizes[at]
                at = at + 1
                busy = busy + 1
                local function got(w, h)
                    busy = busy - 1
                    local r = rec(f)
                    r.w, r.h = tonumber(w) or 0, tonumber(h) or 0
                    if at % 40 == 0 then save() end
                    size_pump()
                end
                if is_video(f) then
                    run("ffprobe", { "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height", "-of", "default=nw=1", f }, function(out)
                        got((out or ""):match("width=(%d+)"), (out or ""):match("height=(%d+)"))
                    end)
                else
                    run("magick", { "identify", "-ping", "-format", "%w %h", f .. "[0]" }, function(out)
                        local w, h = (out or ""):match("(%d+)%s+(%d+)")
                        got(w, h)
                    end)
                end
            end
        end
        local function date_pump(from)
            if mine ~= gen then return end
            if from > #dates then
                if #dates > 0 then save(); done() end
                size_pump()
                return
            end
            local args = { "-L", "-c", "%Y %n" }
            local upto = math.min(from + 59, #dates)
            for k = from, upto do args[#args + 1] = dates[k] end
            run("stat", args, function(out)
                for line in (out or ""):gmatch("[^\n]+") do
                    local t, f = line:match("^(%d+) (.+)$")
                    if t and f then rec(f).mt = tonumber(t) end
                end
                -- (one that could not be read is not asked about again)
                for k = from, upto do local r = rec(dates[k]); if not r.mt then r.mt = 0 end end
                date_pump(upto + 1)
            end)
        end
        date_pump(1)
    end

    return L
end
