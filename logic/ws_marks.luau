-- Settings > Bar > Workspaces: how the workspace marks look and behave, kept in ws.json, and what the Apps look shows: the icons of up to three apps
-- on each workspace (`wsic.N.K`, `ws.N.ni` in the scene). The scene morphs between the looks, so each choice is at once.
-- How many windows each workspace has (`ws.N.n`, for the pips and the rings) is set where the workspaces are read, in vitreus.luau.
--
-- `shared`: `icon_for(class)` (the icon of a program from its class, the apps' own table in vitreus.luau), `clients(done)` (Hyprland's and niri's windows,
-- parsed `hyprctl clients`), `where()` ("hypr", "niri" or "wm", once it is known), `umbriel()` (whether this is an Umbriel session),
-- `hooks` (the table vitreus.luau keeps, which gets `umb_sync` so the Umbriel configuration can be read again once the session is known).
return function(shared)
    local O = { style = 0, all = false, count = 5, nums = false, plus = true, motion = 0, pulse = false, size = 1, gap = 9, accent = 0, numerals = 0 }

    local function show()
        fact.ws_style = O.style
        fact.ws_all = O.all
        fact.ws_count = O.count
        fact.ws_nums = O.nums
        fact.ws_plus_on = O.plus
        fact.ws_motion = O.motion
        fact.ws_pulse = O.pulse
        fact.ws_size = O.size
        fact.ws_gap = O.gap
        fact.ws_accent = O.accent
        fact.ws_numerals = O.numerals
        text.ws_size_text = string.format("%d%%", math.floor(O.size * 100 + 0.5))
        text.ws_gap_text = tostring(math.floor(O.gap + 0.5))
    end
    local function save() pcall(sys.call, "files.write", "ws.json", O) end

    -- What was kept; from before ws.json, the look bar.json had (squares, dots, numbers, lines: the nearest new one).
    local ok, saved = pcall(sys.ask, "files.read", "ws.json", "json")
    if ok and type(saved) == "table" then
        local function num(k, lo, hi) if type(saved[k]) == "number" and saved[k] >= lo and saved[k] <= hi then O[k] = saved[k] end end
        local function bool(k) if type(saved[k]) == "boolean" then O[k] = saved[k] end end
        num("style", 0, 4); num("motion", 0, 2); num("accent", 0, 2); num("numerals", 0, 2); num("size", 0.75, 1.5); num("gap", 4, 16)
        if saved.count == 5 or saved.count == 10 then O.count = saved.count end
        bool("all"); bool("nums"); bool("plus"); bool("pulse")
        O.style = math.floor(O.style); O.motion = math.floor(O.motion); O.accent = math.floor(O.accent); O.numerals = math.floor(O.numerals)
    else
        local okb, bar = pcall(sys.ask, "files.read", "bar.json", "json")
        if okb and type(bar) == "table" and type(bar.ws_style) == "number" then
            O.style = ({ [0] = 0, [1] = 1, [2] = 3, [3] = 0 })[math.floor(bar.ws_style)] or 0
        end
    end
    show()

    -- Under Umbriel the switches mean what its own configuration says about workspaces: a dynamic monitor
    -- holds at least `min_workspaces` positions (the one empty at the end, and more as they are filled), a
    -- fixed one (`workspaces` = N) exactly N. "Show every workspace" is on when every enabled monitor with a
    -- plain count keeps at least five (Ten: ten); turning it on or off applies that floor at once with
    -- `umbriel config set` and keeps it through `vitreus-umbriel set`, in Vitreus's own file (included last
    -- among its includes, so the person's files are left as they are), and the picker moves it. What the files
    -- say is read back, so a line written by hand shows too. A monitor whose section is named by its identity
    -- (`config_name`) is read and written there: Umbriel prefers that section over the connector's.
    --
    -- Switching off forgets the floor (`vitreus-umbriel reset`): kept at 1 it would clash with a `workspaces`
    -- = N the person writes later, which Umbriel refuses while a minimum is set. Only a higher minimum their
    -- own files keep is written over, with a 1. A value the person writes in config.toml itself beats the
    -- kept file at the next login (`vitreus-umbriel set` exits 3): the page says so under the switch instead
    -- of making it look kept (`ws_note_on`), for as long as what runs now is not what that file says.
    --
    -- `umb_gen` is the last ask, and an older one stops; `umb_busy` is true while one is writing, and the
    -- configuration is not read then: a read is an ask too, and the page opened again in the middle of a write
    -- would leave it half done (one monitor changed, the next not).
    local umb_gen, umb_busy = 0, false
    local function umb_on() return shared.umbriel and shared.umbriel() end
    local function umb_note(s)
        text.ws_note = s or ""
        fact.ws_note_on = s ~= nil and s ~= ""
    end
    local function umb_read(done)
        run("umbriel", { "outputs", "--json" }, function(out, code)
            local ok, list = pcall(json.decode, out or "")
            if code ~= 0 or not ok or type(list) ~= "table" then return done(nil) end
            run("umbriel", { "config", "get", "output" }, function(o2, c2)
                local ok2, cfg = pcall(json.decode, o2 or "")
                if c2 ~= 0 or not ok2 or type(cfg) ~= "table" then cfg = {} end
                local entries, lo = {}, nil
                for _, o in ipairs(list) do
                    local name = o.name
                    if name and o.enabled ~= false then
                        local cn = o.config_name
                        local sec = (type(cn) == "string" and cn ~= "" and type(cfg[cn]) == "table") and cn or name
                        local e = type(cfg[sec]) == "table" and cfg[sec] or nil
                        local w = e and e.workspaces or nil
                        local kind, n = "dyn", 1
                        if type(w) == "number" then
                            kind = "fixed"; n = math.floor(w)
                        elseif w == nil or w == "dynamic" then
                            n = math.floor(tonumber(e and e.min_workspaces or nil) or 1)
                            if n < 1 then n = 1 end
                        else
                            kind = "other"          -- named or listed: no plain count of positions to raise
                        end
                        entries[#entries + 1] = { name = sec, kind = kind, n = n }
                        if kind ~= "other" and (lo == nil or n < lo) then lo = n end
                    end
                end
                done(entries, lo or 1)
            end)
        end)
    end
    local function umb_key(name, what)
        return 'output."' .. tostring(name):gsub('\\', '\\\\'):gsub('"', '\\"') .. '".' .. what
    end
    -- The line under the switch: shown while a monitor runs with something else than what the person's own
    -- config.toml writes for it, since that is what the next login has.
    local function umb_say_kept(mine, entries)
        local keys, of = {}, {}
        for _, e in ipairs(entries) do
            if e.kind ~= "other" then
                for _, what in ipairs({ "workspaces", "min_workspaces" }) do
                    keys[#keys + 1] = umb_key(e.name, what)
                    of[#of + 1] = { e = e, what = what }
                end
            end
        end
        if #keys == 0 then return umb_note(nil) end
        local args = { "own" }
        for _, k in ipairs(keys) do args[#args + 1] = k end
        run("vitreus-umbriel", args, function(out, code)
            if mine ~= umb_gen or code ~= 0 then return end
            local i, loses = 0, false
            for line in (out or ""):gmatch("[^\n]+") do
                i = i + 1
                local o = of[i]
                if o and line:sub(1, #keys[i] + 1) == keys[i] .. "=" then
                    local v = line:sub(#keys[i] + 2)
                    local n = tonumber(v)
                    if o.what == "workspaces" then
                        if n then loses = loses or o.e.kind ~= "fixed" or o.e.n ~= n
                        elseif v ~= "" then loses = loses or o.e.kind == "fixed" end
                    elseif n then loses = loses or o.e.kind ~= "dyn" or o.e.n ~= math.max(1, n) end
                end
            end
            umb_note(loses and tr("Set in config.toml: it holds only until you log out") or nil)
        end)
    end
    local function umb_write(level, done)
        local mine = umb_gen
        umb_busy = true
        umb_read(function(entries)
            if mine ~= umb_gen then return end
            if not entries then return done(false) end
            local writes, any = {}, false
            for _, e in ipairs(entries) do
                if e.kind == "dyn" then
                    -- The level, or nothing (a reset: `step` reads what the files then say)
                    writes[#writes + 1] = { umb_key(e.name, "min_workspaces"), level >= 5 and tostring(level) or nil }
                    any = true
                elseif e.kind == "fixed" then
                    if level >= 5 then
                        writes[#writes + 1] = { umb_key(e.name, "workspaces"), tostring(level) }
                    else
                        -- `min_workspaces` is refused while `workspaces` is fixed: the dynamic comes first
                        writes[#writes + 1] = { umb_key(e.name, "workspaces"), '"dynamic"' }
                        writes[#writes + 1] = { umb_key(e.name, "min_workspaces"), nil }
                    end
                    any = true
                end
            end
            if not any then return done(false) end       -- only named or listed monitors: nothing this switch can set
            local i = 0
            local function failed(c)
                if c ~= 0 and c ~= 3 then done(false); return true end      -- (3: set, but config.toml beats it: `umb_say_kept`)
                return false
            end
            local function step()
                if mine ~= umb_gen then return end       -- a newer ask took over: this one stops writing
                i = i + 1
                if i > #writes then return done(true) end
                local key, val = writes[i][1], writes[i][2]
                if val == nil then
                    -- Off: forget our floor and the runtime one behind it, then see what the files leave. A
                    -- floor of their own above 1 is the one case that still needs a 1 written over it. The
                    -- compositor reloads the file a moment after it is written, so read until the value just
                    -- removed no longer answers (or a short wait passes): reading at once saw the old floor
                    -- and kept it at 1.
                    run("umbriel", { "config", "get", key }, function(before)
                        if mine ~= umb_gen then return end
                        local old = ((before or ""):gsub("^%s+", ""):gsub("%s+$", ""))
                        run("vitreus-umbriel", { "reset", key }, function(_, c)
                            if mine ~= umb_gen or failed(c) then return end
                            local tries = 0
                            local function leaving()
                                if mine ~= umb_gen then return end
                                run("umbriel", { "config", "get", key }, function(out)
                                    if mine ~= umb_gen then return end
                                    local v = ((out or ""):gsub("^%s+", ""):gsub("%s+$", ""))
                                    tries = tries + 1
                                    if v == old and tries < 10 then after(100, leaving); return end
                                    local n = tonumber(v)
                                    if not n or n <= 1 then return step() end
                                    run("umbriel", { "config", "set", key, "1" }, function(_, c1)
                                        if mine ~= umb_gen or failed(c1) then return end
                                        run("vitreus-umbriel", { "set", key, "1" }, function(_, c2)
                                            if mine ~= umb_gen or failed(c2) then return end
                                            step()
                                        end)
                                    end)
                                end)
                            end
                            leaving()
                        end)
                    end)
                    return
                end
                -- At once in the running compositor (the same as every row of Settings > Umbriel; also when it
                -- was started with `-c other` and does not read the kept file), then kept for the next sessions.
                run("umbriel", { "config", "set", key, val }, function(_, c1)
                    if mine ~= umb_gen or failed(c1) then return end
                    run("vitreus-umbriel", { "set", key, val }, function(_, c2)
                        if mine ~= umb_gen or failed(c2) then return end
                        step()
                    end)
                end)
            end
            step()
        end)
    end
    local function umb_sync()
        if not umb_on() or umb_busy then return end
        umb_gen = umb_gen + 1
        local mine = umb_gen
        umb_read(function(entries, lo)
            if mine ~= umb_gen or not entries then return end
            if lo >= 5 then O.all = true; O.count = lo >= 10 and 10 or 5 else O.all = false end
            show()
            umb_say_kept(mine, entries)
        end)
    end
    if type(shared.hooks) == "table" then shared.hooks.umb_sync = umb_sync end
    -- What to do with the answer to a write asked with `mine`: one that went through says under the switch
    -- whether config.toml beats it, any other reads the configuration again (the switch goes back to what it
    -- really has).
    local function umb_result(mine)
        return function(ok)
            if mine ~= umb_gen then return end
            umb_busy = false
            if not ok then after(400, umb_sync) return end
            umb_read(function(entries)
                if mine == umb_gen and entries then umb_say_kept(mine, entries) end
            end)
        end
    end

    local function pick(key, n, hi)
        n = math.floor(tonumber(n) or -1)
        if n < 0 or n > hi then return end
        O[key] = n
        show(); save()
    end
    on("ws_pick_style", function(n) pick("style", n, 4); shared.refresh_icons() end)
    on("ws_pick_motion", function(n) pick("motion", n, 2) end)
    on("ws_pick_accent", function(n) pick("accent", n, 2) end)
    on("ws_pick_numerals", function(n) pick("numerals", n, 2) end)
    on("ws_pick_count", function(n)
        n = math.floor(tonumber(n) or -1)
        if n ~= 0 and n ~= 1 then return end
        O.count = n == 1 and 10 or 5
        show(); save()
        if umb_on() and O.all then
            umb_gen = umb_gen + 1
            umb_write(O.count, umb_result(umb_gen))
        end
    end)
    on("ws_pick_urgent", function(n)
        n = math.floor(tonumber(n) or -1)
        if n ~= 0 and n ~= 1 then return end
        O.pulse = n == 1
        show(); save()
    end)
    on("ws_toggle_all", function()
        if umb_on() then
            local on = not O.all
            O.all = on
            show(); save()
            local level = on and (O.count == 10 and 10 or 5) or 1
            umb_gen = umb_gen + 1
            umb_note(nil)
            umb_write(level, umb_result(umb_gen))
            return
        end
        O.all = not O.all; show(); save()
    end)
    -- Opening the page reads Umbriel's configuration again: a line edited by hand shows without restarting the shell.
    on("fact:ui_gen", function()
        if fact.panel == "settings" and fact.set_page == "pg_ws" then umb_sync() end
    end)
    on("ws_toggle_nums", function() O.nums = not O.nums; show(); save() end)
    on("ws_toggle_plus", function() O.plus = not O.plus; show(); save() end)
    -- The sliders: the level along them, 0..1. Size in steps of 5 %, spacing in whole steps. Written a little after the last move of a drag, not at every step.
    local pending = 0
    local function save_soon()
        pending = pending + 1
        local mine = pending
        after(400, function() if mine == pending then save() end end)
    end
    local function size_pick(v)
        v = math.max(0, math.min(1, tonumber(v) or 0))
        local s = math.floor((0.75 + 0.75 * v) * 20 + 0.5) / 20
        if s == O.size then return end
        O.size = s
        show(); save_soon()
    end
    local function gap_pick(v)
        v = math.max(0, math.min(1, tonumber(v) or 0))
        local g = math.floor(4 + 12 * v + 0.5)
        if g == O.gap then return end
        O.gap = g
        show(); save_soon()
    end
    on("ws_set_size", size_pick)
    on("ws_set_gap", gap_pick)
    -- The two numbers are also fields: pressing the number turns the value into one, so it can be typed as it is
    -- (pages/workspaces.plm). It opens empty, with what the row reads now as its placeholder, and Enter keeps what
    -- was typed: the number is held to the row's own range (75 to 150 %, 4 to 16) and written through the same path
    -- as a drag (`size_pick`, `gap_pick`).
    on("ws_num_open", function()
        local row = fact.ws_num_row
        text.ws_num_ph = if row == 0 then text.ws_size_text else text.ws_gap_text   -- what it has now, said while the field is empty
        text.ws_num_seen = text.ws_num_ph          -- what the field shows now, measured to keep it at the right edge
        text.ws_num_in = ""
        fact.ws_num_edit = 1
        focus("ws_num_in")
    end)
    on("ws_num_close", function()
        if fact.ws_num_edit > 0.5 then focus(); fact.ws_num_edit = 0 end
    end)
    on("text:ws_num_in", function(v)
        v = (v or ""):gsub("%D", "")
        if #v > 5 then v = v:sub(1, 5) end
        v = v:gsub("^0+(%d)", "%1")                    -- leading zeros go, but a lone 0 stays: zero is a value
        if v ~= text.ws_num_in then text.ws_num_in = v end
        text.ws_num_seen = if v ~= "" then v else text.ws_num_ph
    end)
    on("submit:ws_num_in", function(v)
        local digits = (v or ""):gsub("%D", "")      -- `gsub` gives two values: the text, and how many it changed
        local n = tonumber(digits)
        if n and fact.ws_num_edit > 0.5 then
            if fact.ws_num_row == 0 then
                n = math.max(75, math.min(150, n))   -- the percent, held to the row's range; empty keeps what the row has
                size_pick(math.max(0, math.min(1, (n / 100 - 0.75) / 0.75)))
            else
                n = math.max(4, math.min(16, n))
                gap_pick(math.max(0, math.min(1, (n - 4) / 12)))
            end
        end
        focus()
        fact.ws_num_edit = 0
    end)
    on("fact:wsg_scroll_to", function()
        if fact.ws_num_edit > 0.5 then focus(); fact.ws_num_edit = 0 end   -- any scroll of the page closes the field
    end)

    -- The Apps look: for each of workspaces 1 to 10, its programs (one icon each, however many windows it has), in a stable order (by when the program was first
    -- seen there), up to three. Only asked for while the Apps look is chosen: on a change of workspaces, and every few seconds for what that does not say
    -- (a window moved from one workspace to another, a program that changed its class).
    local last = ""
    local shown = {}                       -- what each icon slot was last given
    local function publish(per)
        local sig = {}
        for i = 1, 10 do sig[i] = table.concat(per[i] or {}, ",") end
        local joined = table.concat(sig, "|")
        if joined == last then return end
        last = joined
        for i = 1, 10 do
            local l = per[i] or {}
            fact["ws." .. i .. ".ni"] = math.min(3, #l)
            for k = 0, 2 do
                local v, name = l[k + 1] or "", "wsic." .. i .. "." .. k
                if shown[name] ~= v then shown[name] = v; text[name] = v end
            end
        end
    end
    local function add(per, seen, wsn, class)
        if not wsn or wsn < 1 or wsn > 10 or class == "" then return end
        local icon = shared.icon_for(class)
        per[wsn] = per[wsn] or {}
        seen[wsn] = seen[wsn] or {}
        if not seen[wsn][icon] then seen[wsn][icon] = true; per[wsn][#per[wsn] + 1] = icon end
    end
    local busy = false
    local function refresh()
        if O.style ~= 2 or busy then return end
        local where = shared.where()
        if where == nil then return end
        busy = true
        if where == "wm" then
            local cmds = {}
            for i = 0, 15 do for _, f in ipairs({ "open", "app", "workspace" }) do cmds[#cmds + 1] = "get win." .. i .. "." .. f end end
            say_many("wm", cmds, function(r)
                busy = false
                if not r then return end
                local per, seen = {}, {}
                for i = 0, 15 do
                    local b = i * 3
                    if (r[b + 1] or ""):match("true") then
                        add(per, seen, math.floor(tonumber((r[b + 3] or ""):match("%-?[%d.]+")) or 0), ((r[b + 2] or ""):gsub("%s+$", "")):lower())
                    end
                end
                publish(per)
            end)
        else
            shared.clients(function(list)
                busy = false
                if not list then return end
                -- in the order the windows were opened (their address grows), so the icons keep their places
                table.sort(list, function(a, b) return tostring(a.addr) < tostring(b.addr) end)
                local per, seen = {}, {}
                for _, w in ipairs(list) do
                    if w.mapped ~= "0" then
                        add(per, seen, tonumber((w.workspace or ""):match("^(%-?%d+)")), (w.class or ""):lower())
                    end
                end
                publish(per)
            end)
        end
    end
    shared.refresh_icons = function() last = ""; refresh() end
    local soon = false
    sys.watch("workspaces", function()
        if soon then return end
        soon = true
        after(150, function() soon = false; refresh() end)
    end)
    -- Under pleamar-wm with bin/vitreus-watch running, the workspaces' answers come from it whenever one changes (`wm_q.icons`, called from
    -- vitreus.luau with where the windows' answers are in them): no question of its own every 2.5 s. `fed` is a local: a handler here reads
    -- the shared tables as they were.
    local fed = false
    wm_q.icons = function(f, open_at, ws_at, app_at)
        if not f then fed = false; return end
        fed = true
        if O.style ~= 2 then return end
        local per, seen = {}, {}
        for i = 0, 15 do
            if (f[open_at + i] or ""):match("true") then
                add(per, seen, math.floor(tonumber((f[ws_at + i] or ""):match("%-?[%d.]+")) or 0), ((f[app_at + i] or ""):gsub("%s+$", "")):lower())
            end
        end
        publish(per)
    end
    every(2500, function() if not fed then refresh() end end)
    after(2000, refresh)
end
