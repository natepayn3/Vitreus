-- The monitor's real height, for the scene to centre on (`mon_h`): its surface is a fixed 1440 tall, which is only the screen on a
-- 1440 monitor. Hyprland's logical size of the focused monitor (its height over its scale, swapped when it is turned on its side);
-- where there is no hyprctl it stays 0 and the scene uses its surface.
--
-- It also restarts the shell when a monitor changes (a new mode, scale or rotation): the surface keeps the size it had, so the bar and the
-- panels were left laid out for the old screen. Not for a monitor plugged in or unplugged (or switched on or off): pleamar gives it a copy of
-- its own, or takes it away, and the other monitors keep theirs as they are. (Restarting then made the bar, already on its new monitor, and the
-- desktop widgets vanish and come back a few seconds later.) The restart is the keeper's (bin/vitreus-keep starts the scene again when
-- it stops), and the new run takes the monitors as they are as its starting point, so it does not go round again.
-- A change that is on trial (Settings > Display: "Keep these display settings?") restarts it too, at once: held at the old size, the page and its
-- Keep button could be off the new screen, with no way to answer. The trial is written down (display-trial.json), so the new run opens the
-- Display page again and asks there, with a fresh countdown; Keep then has nothing to restart, and Revert restarts it back to the old mode.
return function()
    local base = nil      -- the monitors the shell is laid out for: name -> "width,height,scale,transform"
    local latest = nil    -- the monitors as they are now
    -- Whether a monitor that is in both has changed (one that came or went is taken as it is)
    local function changed()
        if not base or not latest then return false end
        for name, v in pairs(latest) do
            if base[name] ~= nil and base[name] ~= v then return true end
        end
        return false
    end
    local calm = 0        -- how many looks in a row found the monitors changed (Hyprland can report a mode switch in two steps)
    local function maybe_restart()
        if not changed() then
            calm = 0
            base = latest or base
            return
        end
        calm = calm + 1
        if calm < 2 then return end
        calm = 0
        base = latest
        -- a moment first, for the mode switch to finish (Hyprland can report two steps in a row)
        -- (the wallpaper scene too: its picture is drawn at `screen.width` x `screen.height`, which stay the old size, and it was left
        -- in a corner of the new screen over awww's)
        exec_on_desktop("sleep 1.5; pkill -f '^([^ ]*/)?pleamar --scene .*/vitreus/(vitreus.plm|desktop|wptrans/wptrans.plm)'")
    end
    local function check_change(list)
        local now = {}
        for _, m in ipairs(list) do
            now[tostring(m.name)] = table.concat({ tostring(m.width), tostring(m.height), tostring(m.scale), tostring(m.transform) }, ",")
        end
        latest = now
        base = base or latest
        maybe_restart()
    end
    local function sync(max_age)
        hypr_monitors(max_age or 4, function(out, code)
            if code ~= 0 or not out then return end
            local ok, list = pcall(json.decode, out)
            if not ok or type(list) ~= "table" then
                -- pleamar-wm's `hyprctl monitors` is text: "1920x1080@60 at 0x0" and "scale: 1.00" under each monitor (the first one).
                local h = tonumber(out:match("%d+x(%d+)@"))
                local scale = tonumber(out:match("scale:%s*([%d.]+)")) or 1
                if h and scale > 0 then
                    local v = math.floor(h / scale + 0.5)
                    if v ~= fact.mon_h then fact.mon_h = v end
                end
                return
            end
            check_change(list)
            local pick = nil
            for _, m in ipairs(list) do
                if m.focused then pick = m end
            end
            pick = pick or list[1]
            if not pick then return end
            local h = ((tonumber(pick.transform) or 0) % 2 == 1) and pick.width or pick.height
            local scale = tonumber(pick.scale) or 1
            if h and scale > 0 then
                local v = math.floor(h / scale + 0.5)
                if v ~= fact.mon_h then fact.mon_h = v end
            end
        end)
    end
    sync()
    every(4000, sync)
    -- once a change is seen, look again soon, so that the restart comes at once
    -- (asked afresh: from the 4-second cache the second look was the same answer as the first, and one in-between state restarted the shell)
    every(1000, function() if changed() then sync(0) end end)
end
