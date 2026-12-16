-- Idle and sleep (Settings > Idle): after how long without input the screen locks, goes dark and the machine sleeps; each can be Never (0). hypridle does the
-- waiting, because it already honours every reason to stay awake (Caffeine's inhibitor, a browser's video, a Wayland idle inhibitor). This writes what it waits for to
-- `idle.conf` in the data folder, which pleamar-wm/hypridle.conf reads (`source =`), and starts hypridle again. Kept in idle.json. On pleamar-wm the screen-off time is also
-- written into `idle off-after` in session.conf, which that window manager reads at login. The numbers are minutes; the Hyprland screen-off line is hypridle's DPMS.
return function(with_dirs)
    local trf = require("logic/i18n")()
    local STEPS = { 0, 1, 2, 3, 5, 7, 10, 15, 20, 30, 45, 60, 90, 120 }
    local I = { lock = 5, off = 7, sleep = 0, force = 0 }   -- force: 1 locks even while a video holds idle off
    local KEYS = { "lock", "off", "sleep" }
    local ROOT = nil
    local pending = 0

    local function words(m)
        if m == 0 then return tr("Never") end
        if m < 60 then return trf(m == 1 and "{n} minute" or "{n} minutes", { n = m }) end
        if m % 60 == 0 then return trf(m == 60 and "{n} hour" or "{n} hours", { n = m // 60 }) end
        return trf("{h} h {m} min", { h = m // 60, m = m % 60 })
    end
    local function show()
        text.idle_lock_t, text.idle_off_t, text.idle_sleep_t = words(I.lock), words(I.off), words(I.sleep)
        fact.idle_lock, fact.idle_off, fact.idle_sleep = I.lock, I.off, I.sleep
        fact.idle_force = I.force
        for _, k in ipairs(KEYS) do
            for i, m in ipairs(STEPS) do if m == I[k] then fact["idle_" .. k .. "_i"] = i - 1 end end
        end
    end

    local function conf()
        local say = 'PATH="$HOME/.local/bin:$PATH" pleamar --say lockscreen "fact locked true"'
        local out = { "# Written by Vitreus (Settings > Idle): do not edit, it is written again with every change.\n" }
        if I.lock > 0 then out[#out + 1] = string.format("listener {\n    timeout = %d\n    on-timeout = %s\n%s}\n", I.lock * 60, say, I.force == 1 and "    ignore_inhibit = true\n" or "") end
        -- (niri turns its screens off with its own action and wakes them on input: `hyprctl dispatch dpms` is Hyprland's, and niri's stand-in
        -- for hyprctl does not know it, so the time set did nothing there)
        if I.off > 0 and fact.wm_niri == true then
            out[#out + 1] = string.format("listener {\n    timeout = %d\n    on-timeout = niri msg action power-off-monitors\n}\n", I.off * 60)
        elseif I.off > 0 then
            out[#out + 1] = string.format("listener {\n    timeout = %d\n    on-timeout = hyprctl dispatch 'hl.dsp.dpms({ action = \"disable\" })'\n    on-resume = hyprctl dispatch 'hl.dsp.dpms({ action = \"enable\" })'\n}\n", I.off * 60)
        end
        if I.sleep > 0 then out[#out + 1] = string.format("listener {\n    timeout = %d\n    on-timeout = systemctl suspend\n}\n", I.sleep * 60) end
        return table.concat(out)
    end

    local function apply()
        pcall(sys.call, "files.write", "idle.json", I)
        pcall(sys.call, "files.write", "idle.conf", conf())
        if ROOT then
            local line = I.off > 0 and ("idle off-after " .. I.off * 60) or "#idle off-after 600"
            run("sed", { "-i", "-E", "s/^#?idle off-after .*/" .. line .. "/", ROOT .. "/.config/pleamar/session.conf" }, function() end)
        end
        pending = pending + 1
        local mine = pending
        after(1500, function()          -- (a few presses in a row restart it once)
            if mine ~= pending then return end
            run("pkill", { "-x", "hypridle" }, function()
                run("setsid", { "-f", "hypridle" }, function() end)
            end)
        end)
    end

    local function set_code(code)
        code = math.floor((tonumber(code) or 0) + 0.5)
        local k, at = KEYS[code // 100 + 1], code % 100 + 1
        if not k or not STEPS[at] or I[k] == STEPS[at] then return end
        I[k] = STEPS[at]
        show()
        apply()
    end

    on("idle_set", set_code)

    -- The three times are also fields: pressing the shown value turns it into one, so the minutes can be typed as they are
    -- (pages/idle.plm). It opens empty, with what the row reads now as its placeholder, and Enter keeps what was typed: the number is
    -- held to 0..120 and snapped to the nearest step of the slider's list (a tie keeps the lower step, 4 -> 3), written through the
    -- same path as a drag (`set_code`).
    on("idle_num_open", function()
        local row = fact.idle_num_row
        local ph = text.idle_lock_t
        if row == 1 then ph = text.idle_off_t elseif row == 2 then ph = text.idle_sleep_t end
        text.idle_num_ph = ph                        -- what it has now, said while the field is empty
        text.idle_num_seen = text.idle_num_ph        -- what the field shows now, measured to keep it at the right edge
        text.idle_num_in = ""
        fact.idle_num_edit = 1
        focus("idle_num_in")
    end)
    on("idle_num_close", function()
        if fact.idle_num_edit > 0.5 then focus(); fact.idle_num_edit = 0 end
    end)
    on("text:idle_num_in", function(v)
        v = (v or ""):gsub("%D", "")
        if #v > 5 then v = v:sub(1, 5) end
        v = v:gsub("^0+(%d)", "%1")                  -- leading zeros go, but a lone 0 stays: zero is a value
        if v ~= text.idle_num_in then text.idle_num_in = v end
        text.idle_num_seen = if v ~= "" then v else text.idle_num_ph
    end)
    on("submit:idle_num_in", function(v)
        local digits = (v or ""):gsub("%D", "")      -- `gsub` gives two values: the text, and how many it changed
        local n = tonumber(digits)
        if n and fact.idle_num_edit > 0.5 then
            n = math.max(0, math.min(120, n))       -- held to the list's range; empty keeps what the row has
            local best, at = STEPS[1], 1            -- nearest step; strict `<` keeps the lower one on a tie (4 -> 3)
            for i = 2, #STEPS do
                if STEPS[i] - n < n - best then best, at = STEPS[i], i end
            end
            set_code(fact.idle_num_row * 100 + (at - 1))
        end
        focus()
        fact.idle_num_edit = 0
    end)

    on("idle_toggle", function()
        I.force = 1 - I.force
        show()
        apply()
    end)

    with_dirs(function(d)
        ROOT = d.home
        local ok, saved = pcall(sys.ask, "files.read", "idle.json", "json")
        if ok and type(saved) == "table" then
            for _, k in ipairs(KEYS) do
                if type(saved[k]) == "number" and saved[k] >= 0 and saved[k] <= 240 then I[k] = saved[k] end
            end
            if saved.force == 1 then I.force = 1 end
        else
            -- First start: write the file hypridle needs now that hypridle.conf reads it, with the times the shipped config always had.
            apply()
        end
        show()
    end)
end
