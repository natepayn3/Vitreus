-- Game mode: one switch (the Controls drawer's tile, or `emit game_toggle`) that trades looks and power for latency while you play.
-- On: Hyprland's blur, shadows, rounding, opacity and animations go off, tearing is allowed (a window may ask for it), variable refresh
-- is fullscreen-only, the audio visualiser stops listening (cava is stopped, which also frees its CPU), notifications are silenced (Do Not Disturb, put back after), a fullscreen window keeps drawing while it is on another workspace (else the game stalls waiting for frames it
-- never gets), and power-profiles-daemon goes to Performance. Off: `hyprctl reload` rereads the config, which drops every override
-- (nothing here is saved to a file, so a restart of Hyprland ends it too), and the profile it found is put back.
-- On niri the compositor part is its animations (off); on Umbriel all shader/effect presets go off, animations, shadows, blur and corner radius go off,
-- overview background blur is off, fullscreen windows are opaque, and each output allows tearing with fullscreen-only variable refresh, as runtime
-- overrides only; on pleamar-wm it is its windows (square, no shadow, opaque). Tearing and variable refresh are Hyprland and Umbriel only. The rest
-- (profile, visualiser, notifications) is the same everywhere.
-- AC only, on purpose: every one of these trades battery and heat for latency, so on battery it says no and changes nothing.
-- The privileged half of Ryoku's version (deep idle states, WiFi power save) is left out: it needs root, and a polkit rule.
return function()
    local G = { on = false, prior = nil, dnd = false, comp = "wm" }
    -- Which compositor this is, asked once: Hyprland has its signature in the environment, niri and Umbriel their sockets, and under pleamar-wm there is neither.
    -- What is on is also kept in a file (it was only in memory before: a restart of the shell or its logic while Game mode was on left the
    -- blur, animations and rounding off, Do Not Disturb on as if set by hand, and the profile on Performance, with the tile saying Off).
    local function save()
        pcall(sys.call, "files.write", "game-mode.json", { on = G.on, prior = G.prior, dnd = G.dnd })
    end
    local okf, was = pcall(sys.ask, "files.read", "game-mode.json", "json")
    if not (okf and type(was) == "table" and was.on == true) then was = nil end
    run("printenv", { "HYPRLAND_INSTANCE_SIGNATURE" }, function(o, c)
        if c == 0 and (o or "") ~= "" then
            G.comp = "hypr"
            if was then run("hyprctl", { "reload" }, function() end) end     -- (the file says it was on: the overrides are dropped, as `stop` does)
        end
    end)
    run("printenv", { "NIRI_SOCKET" }, function(o, c) if c == 0 and (o or "") ~= "" then G.comp = "niri" end end)
    run("printenv", { "UMBRIEL_SOCKET" }, function(o, c)
        if c == 0 and (o or "") ~= "" then
            G.comp = "umbriel"
            if was then game_fx.umbriel(false) end     -- (runtime overrides survive a shell restart: drop them, as `stop` does)
        end
    end)

    local ON = [[hl.config({ general = { allow_tearing = true }, decoration = { rounding = 0, active_opacity = 1.0, inactive_opacity = 1.0, blur = { enabled = false }, shadow = { enabled = false } }, animations = { enabled = false }, misc = { vrr = 2 } }) ]]
        .. [[hl.window_rule({ name = "game-mode-immediate", match = { class = ".*" }, immediate = true }) ]]
        .. [[hl.window_rule({ name = "game-mode-render-unfocused", match = { fullscreen = true }, render_unfocused = true })]]

    local function show()
        fact.game_on = G.on
        text.game_status = G.on and tr("On") or tr("Off")
    end
    local function say(title, body)
        pcall(run, "notify-send", { "-a", "Vitreus", title, body }, function() end)
    end

    local function start()
        -- A system battery (type Battery, scope not Device) that reports Discharging means the machine is not on the mains.
        -- Peripheral batteries (a wireless mouse: hidpp_battery_*, scope Device) and USB-C ports (type USB) also say Discharging,
        -- and must not count, or a desktop with a Logitech mouse is "on battery" forever.
        -- (Not `sh`: the scene may not run it. `find` + `grep -H` print "dir/field:value" for each, parsed here.)
        run("find", { "-L", "/sys/class/power_supply", "-maxdepth", "2", "(", "-name", "type", "-o", "-name", "scope", "-o", "-name", "status", ")",
                      "-exec", "grep", "-H", "", "{}", "+" }, function(out)
            local ps = {}
            for dir, field, val in (type(out) == "string" and out or ""):gmatch("([^\n]*)/(%a+):([^\n]*)") do
                ps[dir] = ps[dir] or {}
                ps[dir][field] = val
            end
            local discharging = false
            for _, p in pairs(ps) do
                if p.type == "Battery" and p.scope ~= "Device" and p.status == "Discharging" then discharging = true end
            end
            if discharging then
                fact.game_k = 0.45
                text.game_status = tr("Needs AC power")
                say(tr("Game Mode"), tr("Needs AC power: every lever trades battery and heat for latency"))
                after(2500, function() fact.game_k = 1; show() end)
                return
            end
            G.on = true
            game_fx.on = true
            game_fx.glass(true)               -- no glass: flat obsidian, nothing bent or captured over the game
            G.dnd = game_fx.dnd_start()       -- notifications off, unless something was silencing them already
            cava_want()                       -- the visualiser stops listening (cava is stopped)
            show()
            save()
            if G.comp == "hypr" then run("hyprctl", { "eval", ON }, function() end)
            elseif G.comp == "niri" then game_fx.niri(true)
            elseif G.comp == "umbriel" then game_fx.umbriel(true)
            else game_fx.wm(true) end
            run("powerprofilesctl", { "get" }, function(out, c)
                local p = (out or ""):match("%S+")
                if c == 0 and p and p ~= "performance" then
                    G.prior = p
                    if G.on then save() end
                    run("powerprofilesctl", { "set", "performance" }, function() end)
                end
            end)
        end)
    end

    local function stop()
        G.on = false
        game_fx.on = false
        game_fx.glass(false)
        if G.dnd then game_fx.dnd_stop(); G.dnd = false end
        cava_want()
        show()
        if G.comp == "hypr" then run("hyprctl", { "reload" }, function() end)
        elseif G.comp == "niri" then game_fx.niri(false)
        elseif G.comp == "umbriel" then game_fx.umbriel(false)
        else game_fx.wm(false) end
        if G.prior then
            run("powerprofilesctl", { "set", G.prior }, function() end)
            G.prior = nil
        end
        save()
    end

    -- It was on when the logic last stopped: what it changed is put back, and it starts off. (On niri and pleamar-wm the values the
    -- compositor had were only in memory, so those are not put back here. Umbriel's runtime overrides survive a shell restart, so its
    -- detection above drops them when the file said it was on.)
    if was then
        if was.dnd == true then pcall(game_fx.dnd_stop) end
        if type(was.prior) == "string" and was.prior:match("^[%w%-]+$") then
            run("powerprofilesctl", { "set", was.prior }, function() end)
        end
        save()
    end

    on("game_toggle", function()
        if G.on then stop() else start() end
    end)
    --  The status is translated with tr(), and written again when the language changes (logic/language.luau runs these).
    table.insert(lang_hooks, show)
    show()
end
