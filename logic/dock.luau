-- The corner dock: the pinned apps in one row, in one of the two corners of the edge opposite the bar (see `cdk.*` in vitreus.plm). A pin keeps what it needs to be
-- drawn and started (`id`, `name`, `icon`, `exec`) so it shows before the apps list has arrived. Kept in dock-pins.json: `pins` in order, `corner` (0 or 1, the
-- scene's `cdk_corner`: where it was left) and `on` (the dock switched on). Pin from the launcher with a right click on an app's row (and again to let it go); in
-- the dock a click starts the app, a right click unpins it, and pulling it takes the dock to the other corner.
return function(with_dirs)
    local MAX = 8
    local pins = {}
    local shown = true
    local mid_on = false               -- Settings > Bar: on the Island, the app dock and the add-on pill are one dock in the middle of the bottom edge (`dock_mid`)
    local ahc_on = false               -- Settings > Bar: with auto-hide, the clock stays at the top edge while the bar is away (`bar_ah_clock`)
    local ahc_scale = 1                -- Settings > Bar: how big the kept clock is, 1 to 2.5 (100 to 250 %; `bar_ah_clock_scale`, saved as `ahcs`)
    local ahc_side = 1                 -- Edit Desktop: the edge the kept clock docked to (1 top, 2 bottom, 3 left, 4 right; `bar_ah_clock_side`, saved as `ahcd`)
    local ahc_px, ahc_py = 0.5, 0.5    -- and its place along that edge, a fraction of the travel between the two ends (`bar_ah_clock_x`/`bar_ah_clock_y`, 0 and 1 flush; saved as `ahcx`/`ahcy`)
    local ah_on = false                -- Settings > Bar: the bar and the docks hide until the pointer is pushed against their edge (`bar_ah`; only written to `dock_fx.ah`, as `room_on`)
    local room_on = true               -- Settings > Bar: windows keep clear of the docks (kept here and only written to `dock_fx`: a handler reads that table as it was when it was made)
    local known = {}                  -- id -> the app as the apps service reports it, to keep the icons right
    local tiles = false               -- Settings > Bar: the apps as single-colour marks (`cdk_tiles`); each pin keeps its mark in `logo` once found

    local function save()
        pcall(sys.call, "files.write", "dock-pins.json", { pins = pins, corner = (fact.cdk_corner == 1 or fact.cdk_corner == true) and 1 or 0, on = shown, room = room_on, mid = mid_on, ah = ah_on, ahc = ahc_on, ahcs = ahc_scale, ahcd = ahc_side, ahcx = ahc_px, ahcy = ahc_py, tiles = tiles })
    end
    local was = 0                 -- whether the dock was out at the last `render`, for the room the windows keep clear of it (`dock_fx`, vitreus.luau)
    local function render()
        local rows = {}
        for i, p in ipairs(pins) do rows[i] = { icon = p.icon or "", logo = p.logo or "", mono = (p.logo or "") ~= "" } end
        model.cdk_pins = rows
        fact.cdk_on = shown
        fact.cdk_tiles = tiles
        local out = shown and #pins or 0
        if out ~= was then was = out; dock_fx.nc = out; dock_fx.c = out > 0; dock_fx.changed() end
    end
    local function clean_exec(e)
        e = (e or ""):gsub("%%%%", "\1"):gsub("%%[fFuUdDnNickvm]", ""):gsub("\1", "%%")
        return (e:gsub("^%s+", ""):gsub("%s+$", ""))
    end
    local function take(list)
        for _, p in ipairs(type(list) == "table" and list or {}) do
            if type(p) == "table" and type(p.exec) == "string" and #pins < MAX then pins[#pins + 1] = p end
        end
    end

    local ok, saved = pcall(sys.ask, "files.read", "dock-pins.json", "json")
    if ok and type(saved) == "table" then
        take(saved.pins)
        take(saved.a)                 -- an earlier file had one list for each corner
        take(saved.b)
        if saved.on == false then shown = false end
        if saved.room == false then room_on = false; dock_fx.enabled = false end
        if saved.mid == true then mid_on = true; dock_fx.mid = true end
        if saved.ah == true then ah_on = true; dock_fx.ah = true end
        if saved.ahc == true then ahc_on = true end
        if type(saved.ahcs) == "number" then ahc_scale = math.max(1, math.min(2.5, saved.ahcs)) end
        if type(saved.ahcx) == "number" then ahc_px = math.max(0, math.min(1, saved.ahcx)) end
        if type(saved.ahcy) == "number" then ahc_py = math.max(0, math.min(1, saved.ahcy)) end
        if type(saved.ahcd) == "number" then ahc_side = math.max(1, math.min(4, math.floor(saved.ahcd + 0.5))) end
        if saved.tiles == true then tiles = true end
        fact.cdk_corner = saved.corner == 1 and 1 or 0
    end
    fact.bar_ah_clock_x = ahc_px
    fact.bar_ah_clock_y = ahc_py
    fact.bar_ah_clock_side = ahc_side
    render()

    -- The marks: a brand's logo from Simple Icons (simpleicons.org, CC0), fetched once into the data folder (dock-logos/), by the names its slugs are
    -- likely to be (the app's name squeezed, the last part of its id); else the icon theme's own `-symbolic` drawing of the app. A pin keeps what was
    -- found (`logo`, "" for nothing) and `looked`, so nothing is asked twice. Only while that look is on. A logo is fetched beside its place (`.part`)
    -- and moved there once whole, and one already there counts only when it has its closing tag: a download cut off by the time limit left half a
    -- drawing that was then taken for the logo ever after.
    local ALIAS = { ["google-chrome"] = "googlechrome", ["google-chrome-stable"] = "googlechrome", ["firefox"] = "firefoxbrowser", ["org.mozilla.firefox"] = "firefoxbrowser",
        ["signal-desktop"] = "signal", ["org.signal.Signal"] = "signal", ["com.discordapp.Discord"] = "discord", ["com.spotify.Client"] = "spotify",
        ["org.telegram.desktop"] = "telegram", ["steam"] = "steam", ["com.valvesoftware.Steam"] = "steam", ["obsidian"] = "obsidian", ["md.obsidian.Obsidian"] = "obsidian" }
    local function slugs(p)
        local out, seen = {}, {}
        local function add(v)
            v = (v or ""):lower():gsub("%+", "plus"):gsub("&", "and"):gsub("[^%w]", "")
            if #v > 1 and not seen[v] then seen[v] = true; out[#out + 1] = v end
        end
        local id = (p.id or ""):gsub("%.desktop$", "")
        add(ALIAS[id])
        add(p.name)
        local last = id:match("([^%.]+)$") or id
        add(last)
        add((last:gsub("%-stable$", ""):gsub("%-desktop$", ""):gsub("%-browser$", "")))
        add((p.name or ""):match("^(%S+)"))
        return out
    end
    local function brand(dir, list, k, done)
        if k > #list then return done(nil) end
        local f = dir .. "/" .. list[k] .. ".svg"
        run("grep", { "-q", "</svg>", f }, function(_, c)
            if c == 0 then return done(f) end
            run("curl", { "-fsSL", "--max-time", "8", "-o", f .. ".part", "https://cdn.jsdelivr.net/npm/simple-icons@latest/icons/" .. list[k] .. ".svg" }, function(_, c2)
                if c2 ~= 0 then return brand(dir, list, k + 1, done) end
                run("mv", { "-f", f .. ".part", f }, function(_, c3)
                    if c3 == 0 then done(f) else brand(dir, list, k + 1, done) end
                end)
            end)
        end)
    end
    local function symbolic(d, p, done)
        local base = (p.icon or ""):match("([^/]+)$") or ""
        base = base:gsub("%.svg$", ""):gsub("%.png$", ""):gsub("%.xpm$", "")      -- (an icon's name has dots of its own: org.remmina.Remmina)
        if base == "" then return done(nil) end
        run("find", { "/usr/share/icons", d.home .. "/.local/share/icons", "-name", base .. "-symbolic.svg", "-print", "-quit" }, function(out, c)
            local f = c == 0 and (out or ""):match("^([^\n]+)") or nil
            done(f)
        end)
    end
    local looking = false
    local function find_logos()
        if not tiles or looking then return end
        local p
        for _, q in ipairs(pins) do if not q.looked then p = q; break end end
        if not p then return end
        looking = true
        with_dirs(function(d)
            local dir = d.data .. "/dock-logos"
            run("mkdir", { "-p", dir }, function()
                brand(dir, slugs(p), 1, function(f)
                    local function took(g)
                        p.logo = g or ""; p.looked = true; looking = false
                        save(); render()
                        find_logos()
                    end
                    if f then took(f) else symbolic(d, p, took) end
                end)
            end)
        end)
    end
    for _, q in ipairs(pins) do if q.looked and (q.logo or "") == "" then q.looked = nil end end   -- nothing found last time: looked for again once a start
    -- A mark kept from before whose file has gone since (the data folder cleared, an icon theme removed) would leave its tile empty, the app's own
    -- icon being drawn only for a pin with no mark: it is forgotten and looked for again.
    for _, q in ipairs(pins) do
        if (q.logo or "") ~= "" then
            run("test", { "-s", q.logo }, function(_, c)
                if c == 0 then return end
                q.logo = ""; q.looked = nil
                save(); render()
                find_logos()
            end)
        end
    end
    find_logos()
    on("cdk_tiles_toggle", function()
        tiles = not tiles
        save(); render()
        find_logos()
    end)

    local function find(a)
        local id = a.id or a.name or ""
        for i, p in ipairs(pins) do if p.id == id then return i end end
    end
    -- Called by the launcher (vitreus.luau) with the app a row stands for.
    function cdk_pinned(a) return type(a) == "table" and find(a) ~= nil end
    -- A right click on an app's row: pin it, or let it go. True when pinned, false when unpinned, nil when nothing could be done.
    function cdk_toggle(a)
        if type(a) ~= "table" or not a.exec then return nil end
        local i = find(a)
        if i then
            table.remove(pins, i)
            save(); render()
            return false
        end
        if #pins >= MAX then return nil end
        local id = a.id or a.name or ""
        pins[#pins + 1] = { id = id, name = a.name or id, icon = a.icon or "", exec = a.exec, terminal = a.terminal == true or nil }
        save(); render()
        find_logos()
        return true
    end

    on("cdk_go", function(i)
        local p = pins[math.floor(i + 0.5) + 1]
        if p then exec_on_desktop(p.terminal and in_terminal(clean_exec(p.exec)) or clean_exec(p.exec)) end
    end)
    on("cdk_unpin", function(i)
        local n = math.floor(i + 0.5) + 1
        if not pins[n] then return end
        table.remove(pins, n)
        save(); render()
    end)
    on("fact:cdk_corner", function() save() end)
    fact.bar_dockroom = room_on
    fact.dock_mid = mid_on
    fact.bar_ah = ah_on
    fact.bar_ah_clock = ahc_on
    local function show_ahc_size()
        fact.bar_ah_clock_scale = ahc_scale
        text.bar_ah_clock_text = string.format("%d%%", math.floor(ahc_scale * 100 + 0.5))
    end
    show_ahc_size()
    on("bar_ah_clock_toggle", function()       -- Settings > Bar: keep the clock at the top edge while the bar is auto-hidden
        ahc_on = not ahc_on
        fact.bar_ah_clock = ahc_on
        save()
    end)
    local ahc_pending = 0
    on("bar_ah_clock_size", function(t)        -- Settings > Bar: how big the kept clock is (the slider's 0..1, 100 % to 250 % in 5 % steps)
        local v = math.max(0, math.min(1, tonumber(t) or 0))
        ahc_scale = math.floor((1 + 1.5 * v) * 20 + 0.5) / 20
        show_ahc_size()
        ahc_pending = ahc_pending + 1
        local mine = ahc_pending
        after(400, function()
            if mine ~= ahc_pending then return end
            save()
        end)
    end)
    on("bar_ah_clock_place", function(p)       -- Edit Desktop: the kept clock was let go (the edge it docked to and its place along it, a fraction of the travel between the ends)
        ahc_side = math.max(1, math.min(4, math.floor(((p and p.side) or 1) + 0.5)))
        ahc_px = math.max(0, math.min(1, (p and p.x) or 0.5))
        ahc_py = math.max(0, math.min(1, (p and p.y) or 0.5))
        fact.bar_ah_clock_side = ahc_side
        fact.bar_ah_clock_x = ahc_px
        fact.bar_ah_clock_y = ahc_py
        save()
    end)
    on("bar_ah_toggle", function()             -- Settings > Bar: auto-hide the bar and the docks (the windows take their room while it is on)
        ah_on = not ah_on
        dock_fx.ah = ah_on
        fact.bar_ah = ah_on
        save()
        dock_fx.changed()
    end)
    on("dock_mid_toggle", function()
        mid_on = not mid_on
        dock_fx.mid = mid_on
        fact.dock_mid = mid_on
        save()
        dock_fx.changed()          -- (the room the windows keep clear of it follows its height)
    end)
    on("bar_dockroom_toggle", function()       -- Settings > Bar: windows keep clear of the docks, or go under them
        room_on = not room_on
        dock_fx.enabled = room_on
        fact.bar_dockroom = room_on
        save()
        dock_fx.changed()
    end)
    on("cdk_show_toggle", function() shown = not shown; save(); render() end)
    on("fact:cdk_on", function(v) local b = v == true or v == 1; if b ~= shown then shown = b; save(); render() end end)

    -- An icon theme change or an app that came later: refresh the pins' icons from what the apps service says.
    sys.watch("apps", function(list)
        local changed = false
        for _, a in ipairs(list or {}) do known[a.id or a.name or ""] = a end
        for _, p in ipairs(pins) do
            local a = known[p.id]
            if a and a.icon and a.icon ~= p.icon then p.icon = a.icon; changed = true end
        end
        if changed then render() end
    end)
end
