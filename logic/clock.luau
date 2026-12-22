-- Settings > Widgets: first the desktop clock, then (below) the desktop system monitor. The desktop clock is a scene of its own (desktopclock/) and keeps its settings in its own desktopclock.json: this page asks it for
-- them when it opens (`pleamar --say desktopclock "get ..."`) and tells it each change (`fact`), and it saves them. `ck_ok` is false when it does not
-- answer, which is when it is not running; the switch then starts it. A widget that is off is not running (it leaves after a while: desktopclock/widget_place.luau):
-- the page then reads what it saved, and a setting changed meanwhile starts it, to keep it.
return function()
    local SIZES = { 70, 100, 140, 190 }
    local function say(cmd, fn) run("pleamar", { "--say", "desktopclock", cmd }, fn or function() end) end
    -- A widget's scene, started if it is not running, and told `cmds` once it answers.
    local function start_and_say(scene, cmds)
        exec_on_desktop('vitreus-keep "${XDG_CONFIG_HOME:-$HOME/.config}/pleamar/shells/vitreus/' .. scene .. "/" .. scene .. '.plm"')
        scene_say_when_up(scene, cmds)
    end
    -- A setting: told to the widget, which saves it.
    local function set(scene, cmd)
        run("pleamar", { "--say", scene, cmd }, function(_, code) if code ~= 0 then start_and_say(scene, { cmd }) end end)
    end
    -- What a widget that does not answer has saved, when it was left off; nil otherwise (it should be running, or never has been).
    local function saved_off(scene, fn)
        run("sh", { "-c", 'cat "${XDG_DATA_HOME:-$HOME/.local/share}/pleamar/' .. scene .. "/" .. scene .. '.json"' }, function(out, code)
            local ok, t = pcall(json.decode, out or "")
            fn(code == 0 and ok and type(t) == "table" and t.shown == false and t or nil)
        end)
    end
    local function mon_of(t) return type(t.monitor) == "string" and t.monitor:match("^[%w%._%-]+$") or "" end
    local function trim(s) return ((s or ""):gsub("%s+$", "")) end
    -- Which monitor shows the clock and the system monitor: their chips (the same names as the visualiser's, `cv_m.N.name`) light the one they are on.
    local cv_names = {}
    local ck_pref, sy_pref, su_pref = "", "", ""
    local function show_wd_mons()
        local ck_at, sy_at, su_at = 0, 0, 0
        for i, n in ipairs(cv_names) do
            if n == ck_pref then ck_at = i end
            if n == sy_pref then sy_at = i end
            if n == su_pref then su_at = i end
        end
        fact.ck_mon, fact.sy_mon, fact.su_mon = ck_at, sy_at, su_at
    end
    local function refresh()
        say_many("desktopclock", { "get shown", "get sty", "get px", "get d0", "get d1", "get d2", "get d3", "get h12", "get mon_name",
                                   "get ck_tm", "get ck_ap", "get ck_wd", "get ck_wdl", "get ck_dt", "get ck_dts", "get ck_dtl" }, function(r)
            if not r then
                saved_off("desktopclock", function(t)
                    fact.ck_ok = t ~= nil
                    if not t then return end
                    fact.ck_on = false
                    if type(t.style) == "number" then fact.ck_sty = t.style end
                    if type(t.size) == "number" then fact.ck_px = t.size end
                    if type(t.use_12_hour) == "boolean" then fact.ck_12h = t.use_12_hour end
                    ck_pref = mon_of(t); show_wd_mons()
                end)
                return
            end
            ck_pref = trim(r[9]):match("^[%w%._%-]+$") and trim(r[9]) or ""; show_wd_mons()
            fact.ck_ok = true
            fact.ck_on = trim(r[1]):match("true") ~= nil
            local function num(i, key) local n = tonumber(trim(r[i])); if n then fact[key] = n end end
            num(2, "ck_sty"); num(3, "ck_px"); num(4, "ck_d0"); num(5, "ck_d1"); num(6, "ck_d2"); num(7, "ck_d3")
            fact.ck_12h = trim(r[8]):match("true") ~= nil
            -- the time and date as the clock words them (a text answers as itself, maybe quoted)
            for i, key in ipairs({ "ck_tm", "ck_ap", "ck_wd", "ck_wdl", "ck_dt", "ck_dts", "ck_dtl" }) do
                local v = trim(r[9 + i]):gsub('^"(.*)"$', "%1")
                text[key] = v
            end
        end)
    end
    -- The desktop system monitor (desktopsysmon/) is the same: its own scene, asked when the page opens, told each change.
    local function say_sy(cmd, fn) run("pleamar", { "--say", "desktopsysmon", cmd }, fn or function() end) end
    local function refresh_sy()
        say_many("desktopsysmon", { "get shown", "get cli", "get where", "get mon_name" }, function(r)
            if not r then
                saved_off("desktopsysmon", function(t)
                    fact.sy_ok = t ~= nil
                    if not t then return end
                    fact.sy_on = false
                    if type(t.clarity) == "number" then fact.sy_cl = t.clarity end
                    sy_pref = mon_of(t); show_wd_mons()
                end)
                return
            end
            sy_pref = trim(r[4]):match("^[%w%._%-]+$") and trim(r[4]) or ""; show_wd_mons()
            fact.sy_ok = true
            fact.sy_on = trim(r[1]):match("true") ~= nil
            local n = tonumber(trim(r[2])); if n then fact.sy_cl = n end
        end)
    end
    -- The Sun Clock (desktopsun/), the same again.
    local function say_su(cmd, fn) run("pleamar", { "--say", "desktopsun", cmd }, fn or function() end) end
    local function refresh_su()
        say_many("desktopsun", { "get shown", "get cli", "get where", "get mon_name" }, function(r)
            if not r then
                saved_off("desktopsun", function(t)
                    fact.su_ok = t ~= nil
                    if not t then return end
                    fact.su_on = false
                    if type(t.clarity) == "number" then fact.su_cl = t.clarity end
                    su_pref = mon_of(t); show_wd_mons()
                end)
                return
            end
            su_pref = trim(r[4]):match("^[%w%._%-]+$") and trim(r[4]) or ""; show_wd_mons()
            fact.su_ok = true
            fact.su_on = trim(r[1]):match("true") ~= nil
            local n = tonumber(trim(r[2])); if n then fact.su_cl = n end
        end)
    end
    -- The chips of the clock and the system monitor are the monitors plugged in now (the order hyprctl lists them in).
    local function show_cv_mons()
        for i = 0, 3 do
            local n = cv_names[i + 1]
            fact["cv_m." .. i .. ".on"] = n ~= nil
            text["cv_m." .. i .. ".name"] = n or ""
        end
    end
    local function read_cv_mons()
        run("hyprctl", { "monitors", "-j" }, function(out, code)
            if code ~= 0 or not out then return end
            local names = {}
            local ok, list = pcall(json.decode, out)
            if ok and type(list) == "table" then
                table.sort(list, function(a, b) return (a.id or 0) < (b.id or 0) end)
                for _, m in ipairs(list) do names[#names + 1] = m.name end
            else
                -- pleamar-wm's `hyprctl monitors` is text: "Monitor <name> (ID 1):"
                for name in out:gmatch("Monitor (%S+) %(ID %d+%):") do names[#names + 1] = name end
            end
            cv_names = names
            show_cv_mons()
            show_wd_mons()
        end)
    end
    local function refresh_cv() read_cv_mons() end
    read_cv_mons()
    -- (`ui_gen`, vitreus.plm: the panel or the page changed, whoever changed it; `fact:set_page` is not told of a page the logic opened, nor of Settings opened again on the same page)
    on("fact:ui_gen", function() if fact.panel == "settings" and fact.set_page == "pg_clock" then refresh(); refresh_sy(); refresh_su(); refresh_cv() end end)
    -- The settings open again on the page they were left on, and the desktop editor can switch the widgets while it is showing: the page
    -- asks again when the panel opens, and while it is in view it asks (only whether they are on) every couple of seconds.
    local function refresh_shown()
        run("pleamar", { "--say", "desktopclock", "get shown" }, function(out, code) if code == 0 then fact.ck_on = (out or ""):match("true") ~= nil end end)
        run("pleamar", { "--say", "desktopsysmon", "get shown" }, function(out, code) if code == 0 then fact.sy_on = (out or ""):match("true") ~= nil end end)
        run("pleamar", { "--say", "desktopsun", "get shown" }, function(out, code) if code == 0 then fact.su_on = (out or ""):match("true") ~= nil end end)
    end
    every(2000, function() if fact.panel == "settings" and fact.set_page == "pg_clock" then refresh_shown() end end)

    on("ck_toggle", function()
        local b = not fact.ck_on
        fact.ck_on = b
        -- Just tell it. Only when it does not answer at all (no scene running) is one started: asking `ck_ok` here started a second
        -- clock on top of the first whenever the page had not read the first yet (a reload, a page left open).
        say("fact shown " .. tostring(b), function(_, code)
            if code ~= 0 and b then
                -- (told to show, as the system monitor is: a clock saved as hidden started hidden, and the switch flipped back off)
                start_and_say("desktopclock", { "fact shown true" })
                after(3000, refresh)
            else
                refresh()
            end
        end)
    end)
    local function pick(event, key, remote, hi)
        on(event, function(i)
            local v = math.max(0, math.min(hi, math.floor(i + 0.5)))
            fact[key] = v
            set("desktopclock", "fact " .. remote .. " " .. v)
        end)
    end
    pick("ck_sty_set", "ck_sty", "sty", 4)
    on("ck_12h_set", function(i)
        local b = i >= 0.5
        fact.ck_12h = b
        set("desktopclock", "fact h12 " .. tostring(b))
    end)
    on("ck_size_set", function(i)
        local v = SIZES[math.floor(i + 0.5) + 1]
        if v then fact.ck_px = v; set("desktopclock", "fact px " .. v) end
    end)

    on("sy_toggle", function()
        local b = not fact.sy_on
        fact.sy_on = b
        say_sy("fact shown " .. tostring(b), function(_, code)
            if code ~= 0 and b then
                start_and_say("desktopsysmon", { "fact shown true" })
                after(3000, refresh_sy)
            else
                refresh_sy()
            end
        end)
    end)
    on("sy_cl_set", function(i)
        local v = math.max(0, math.min(2, math.floor(i + 0.5)))
        fact.sy_cl = v
        set("desktopsysmon", "fact cli " .. v)
    end)

    on("ck_mon_set", function(i)
        local n = cv_names[math.floor(i + 0.5)]
        if not n then return end
        ck_pref = n; show_wd_mons()
        set("desktopclock", "text mon_name " .. n)
    end)
    on("su_toggle", function()
        local b = not fact.su_on
        fact.su_on = b
        say_su("fact shown " .. tostring(b), function(_, code)
            if code ~= 0 and b then
                start_and_say("desktopsun", { "fact shown true" })
                after(3000, refresh_su)
            else
                refresh_su()
            end
        end)
    end)
    on("su_cl_set", function(i)
        local v = math.max(0, math.min(2, math.floor(i + 0.5)))
        fact.su_cl = v
        set("desktopsun", "fact cli " .. v)
    end)
    on("su_mon_set", function(i)
        local n = cv_names[math.floor(i + 0.5)]
        if not n then return end
        su_pref = n; show_wd_mons()
        set("desktopsun", "text mon_name " .. n)
    end)
    on("sy_mon_set", function(i)
        local n = cv_names[math.floor(i + 0.5)]
        if not n then return end
        sy_pref = n; show_wd_mons()
        set("desktopsysmon", "text mon_name " .. n)
    end)
end
