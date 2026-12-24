-- The panels opened from a key (the launcher, Settings, the desk) open on the monitor that has the focus. A press on the bar or on a notch
-- already says which copy of the scene it came from (`panel_scr = screen.index`); a key bind does not, so the panel came out wherever the
-- last one had been. The scene's own rules for these events are gone (vitreus.plm): here the focused monitor is asked of Hyprland first.
-- Which copy is on which monitor is learnt from the scene itself (`describe` says each copy's size), and matched by size; where two monitors
-- are the same size, Hyprland's order of monitors is what the copies follow when they are made. It is asked at each press (about 30 ms):
-- which copies are open changes without any monitor changing (the bar moved to another monitor, the others' copies closed or opened).
return function()
    local copies = nil       -- { { i = copy index, w = , h = } }: the open copies, from `describe`

    -- `describe` makes the renderer drop its composed frame and walk every zone of the scene, a stall of tens of milliseconds at each key press. What it says
    -- changes only when a copy opens or closes or a monitor changes, so it is asked again only when one of those facts has.
    local seen_sig = nil
    local function signature()
        local t = {}
        for k = 0, 3 do
            t[#t + 1] = tostring(fact["bar_c" .. k]) .. ":" .. tostring(text["screen." .. k .. ".name"]) .. ":" .. tostring(fact["screen." .. k .. ".width"]) .. "x" .. tostring(fact["screen." .. k .. ".height"])
        end
        t[#t + 1] = tostring(fact.bar_others)
        return table.concat(t, ",")
    end

    local function learn(done)
        local sig = signature()
        if copies ~= nil and seen_sig == sig then return done() end
        run("pleamar", { "--say", "vitreus", "describe" }, function(out)
            local list = {}
            -- Each open copy's header: "main (screen N) · panel W×H". The first copy says no "(screen 0)" when the bar was started with its monitors by
            -- name (`--screen`, bin/vitreus-keep since #67): a header with no number is copy 0.
            for line in (out or ""):gmatch("[^\n]+") do
                if line:match("^main[ ·]") then
                    local w, h = line:match("(%d+)×(%d+)")
                    if w then list[#list + 1] = { i = tonumber(line:match("^main %(screen (%d+)%)")) or 0, w = tonumber(w), h = tonumber(h) } end
                end
            end
            copies = list
            seen_sig = sig
            done()
        end)
    end

    -- The copy on the focused monitor, or nil when it cannot be told.
    local function focused_copy(done)
        hypr_monitors(0, function(out, code)
            if code ~= 0 or not out then return done(nil) end
            local ok, list = pcall(json.decode, out)
            if not ok or type(list) ~= "table" then
                -- Under pleamar-wm `hyprctl monitors` is its own text, one block a monitor ("Monitor DP-2 (ID 1):", "2560x1440@165 at 1440x730",
                -- "scale: 1.00", "focused: yes"), the size already turned for a rotated monitor: read that, and the copy is matched by size as below.
                list = {}
                for name, id, body in (out .. "\n\n"):gmatch("Monitor (%S+) %(ID (%d+)%):(.-)\n\n") do
                    local w, h = body:match("(%d+)x(%d+)@")
                    list[#list + 1] = { name = name, id = tonumber(id), width = tonumber(w), height = tonumber(h), transform = 0, scale = 1,
                                        focused = body:match("focused: yes") ~= nil }
                end
                if #list == 0 then return done(nil) end
            end
            local names, foc = {}, nil
            for _, j in ipairs(list) do
                names[#names + 1] = tostring(j.name)
                if j.focused then foc = j end
            end
            if not foc then return done(nil) end
            local t = foc.transform or 0
            local sc = (foc.scale and foc.scale > 0) and foc.scale or 1
            local w, h = math.floor((foc.width or 0) / sc + 0.5), math.floor((foc.height or 0) / sc + 0.5)
            if t == 1 or t == 3 or t == 5 or t == 7 then w, h = h, w end
            local function pick()
                local hit, n = nil, 0
                for _, c in ipairs(copies or {}) do
                    if math.abs(c.w - w) < 2 and math.abs(c.h - h) < 2 then hit, n = c.i, n + 1 end
                end
                if n == 1 then return done(hit) end
                -- the copies are made in Hyprland's order of monitors
                done(type(foc.id) == "number" and foc.id < math.max(#(copies or {}), #names) and foc.id or nil)
            end
            -- With one copy open (the bar on one monitor) the panel goes to that one; with none told apart (a scene with no copy per monitor) the toggle is the
            -- plain one, on the copy that is open (the bar's monitor switched off and on again left `panel_scr` on a copy that has closed since: the panels
            -- opened from a key were drawn there, unseen).
            local function pick_or_plain()
                if not copies or #copies == 0 then
                    for k = 0, 3 do
                        if fact["bar_c" .. k] == true and (text["screen." .. k .. ".name"] or "") ~= "" then return done(k) end
                    end
                    return done(nil)
                end
                if #copies == 1 then return done(copies[1].i) end
                pick()
            end
            learn(pick_or_plain)
        end)
    end

    local function same(a, b) return a ~= nil and b ~= nil and math.floor(a + 0.5) == math.floor(b + 0.5) end

    -- `is_open` / `open(bool)` for the thing; it closes when it is open on the focused monitor, moves there when it is open on another.
    local function toggle_here(is_open, open)
        -- (not `on_hyprland`: a module sees the globals as they were when it was required, and that one is only known later. Without Hyprland
        -- `hyprctl monitors -j` is pleamar-wm's text, not JSON, and the copy is not known: the toggle is then the plain one.)
        focused_copy(function(i)
            if i == nil then return open(not is_open()) end
            if is_open() then
                if same(fact.panel_scr, i) then return open(false) end
                open(false)
                after(220, function() fact.panel_scr = i; open(true) end)
                return
            end
            fact.panel_scr = i
            open(true)
        end)
    end

    local function panel_toggle(name)
        toggle_here(function() return tostring(fact.panel) == name end, function(v)
            if v then fact.panel = name elseif tostring(fact.panel) == name then fact.panel = "none" end
        end)
    end
    on("launch_toggle", function() panel_toggle("launch") end)
    on("settings_toggle", function() panel_toggle("settings") end)
    on("controls_toggle", function() panel_toggle("controls") end)
    -- `power_toggle` (from a key bind): the Control Center straight on its Power window (`powview`, the session
    -- buttons and the power profile). Another view of the drawer gives way to that one; pressed again there, it closes.
    local function is_power()
        return tostring(fact.panel) == "controls" and tostring(fact.panel_sub) == "powview"
    end
    on("power_toggle", function()
        toggle_here(is_power, function(v)
            if v then
                if tostring(fact.panel) == "controls" then
                    fact.panel_sub = "powview"
                else
                    -- `on change panel` resets `panel_sub`; the flag makes it land on the Power window instead.
                    fact.pow_pending = true
                    fact.panel = "controls"
                end
            elseif tostring(fact.panel) == "controls" then
                fact.panel = "none"
            end
        end)
    end)
    -- `Super+F`: the letters of whatever is clickable right now. The `hints` element is the scene's own
    -- (`panel_hints`), so nothing has to be written per panel: there is no list to keep, and a panel added
    -- later works without touching this file. The bar and the dock are what is left when no panel is out.
    -- Only while Settings > Bar > "Key hints" is on (`bar_hints`, logic/key_hints.luau). Off, the key is not the shell's: it goes back to what the
    -- window manager had on it (pleamar-wm's fullscreen, niri's maximized column; Hyprland binds nothing there).
    -- Whether the compositor can say which monitor is focused, which is where the pointer is with
    -- `follows_mouse`. Elsewhere (`which` fails) the walk starts as it always did.
    local have_umbriel = false
    run("which", { "umbriel" }, function(out, code) have_umbriel = code == 0 and out ~= nil and out:find("umbriel") ~= nil end)

    -- The handles' tabs are out while the walk is asked (`ph_arm`) and while it has rows (`ph_ok`).
    -- The engine republishes its rows as the walk settles and the count can pass through 0 there, so
    -- one check that finds none is not the end: three in a row (about 1.2 s) is.
    local arm_missing = 0
    local arm_watching = false
    local walk_epoch = 0
    local walk_pending = false
    local function watch_arm()
        if arm_watching then return end
        arm_watching = true
        local function look()
            if fact.ph_arm ~= 1 then arm_watching = false; arm_missing = 0; return end
            if fact.ph_ok == 1 then
                arm_missing = 0
            else
                arm_missing = arm_missing + 1
                if arm_missing >= 3 then fact.ph_arm = 0; arm_watching = false; arm_missing = 0; return end
            end
            after(400, look)
        end
        after(400, look)
    end
    on("hints_toggle", function()
        if fact.bar_hints ~= true then
            if fact.wm_niri == true then run("niri", { "msg", "action", "maximize-column" }, function() end)
            elseif fact.wm_hypr ~= true then run("pleamar", { "--say", "wm", "emit fullscreen" }, function() end) end
            return
        end
        -- With an add-on's panel in front the walk is its own (logic/addons.luau tells it): this scene's zones
        -- are behind that panel, and two walkings at once would fight for the keyboard.
        if fact.ax_open == true then return end
        local function walk_start()
            -- Before the walk: its zones are read when it starts, and the two scroll targets answer
            -- only while it lasts (`ph_any`). Set after, they were left out of the first walk. The scene
            -- sets `ph_ok` when it really has rows; if this one never started (nothing pressable), the
            -- keyboard and the targets would be kept for nothing, so they are let go here.
            -- A press while the walk has rows is the one that ends it: the handles go back in at once.
            local stopping = fact.ph_ok == 1
            -- A second press while the first is still waiting for the bar to slide out cancels it:
            -- nothing has been asked of the engine yet, so the bar goes back and no walk starts.
            if walk_pending and not stopping then
                walk_epoch = walk_epoch + 1
                walk_pending = false
                fact.ph_any = 0
                fact.ph_ok = 0
                fact.ph_arm = 0
                return
            end
            fact.ph_any = 1
            fact.ph_ok = 0
            fact.ph_arm = 0
            -- The handles are zones with `ph_arm` while the walk is asked (armed just before the
            -- engine reads the zones, and kept by `watch_arm` while it has rows); the edge tabs are
            -- not live while the bar is still sliding out.
            -- With the Island's bar on auto-hide and nothing open, the scene brings the bar out when
            -- `ph_any` goes up (`ah.bh`), and its controls only land on screen as the slide settles:
            -- the walk is asked once it is out (about 320 ms), or the walk finds nothing to offer.
            local wait = 30
            local panel_now = tostring(fact.panel)
            if not stopping and fact.bar_ah == true and fact.bar_anchor == "top" and fact.bar_frame ~= true
                and (panel_now == "none" or panel_now == "nil") and fact.desk_open ~= true and fact.ov_open ~= true and fact.dash_open ~= true and fact.wp_picker_open ~= true and fact.pk_open ~= true then
                wait = 320
            end
            walk_epoch = walk_epoch + 1
            local mine = walk_epoch
            if not stopping then walk_pending = true end
            -- Armed a little before the ask so the scene has the handles live when the walk reads
            -- its zones (a fact and an emit in the same tick can be read the other way round).
            if not stopping then
                after(math.max(0, wait - 40), function()
                    if mine == walk_epoch then fact.ph_arm = 1; arm_missing = 0 end
                end)
            end
            after(wait, function()
                if mine ~= walk_epoch then return end
                walk_pending = false
                emit("panel_hints")
                if not stopping then watch_arm() end
            end)
            -- If it never started (nothing pressable), the keyboard and the scroll targets would be
            -- kept for nothing: let go of them here (counted from when it was asked, not from the
            -- press, so the slide does not eat into the 1.5 s).
            after(wait + 1500, function()
                if mine == walk_epoch and fact.ph_ok ~= 1 then fact.ph_any = 0; fact.ph_arm = 0 end
            end)
        end
        -- Which monitor the walk is for: the one the pointer is on, which the compositor says as the
        -- focused output (Umbriel: `workspaces`, `(focused)`, with `follows_mouse`). Wayland keeps the
        -- pointer to itself, so this is how the scene knows; the bar of the other copies stands down
        -- while the walk lasts. The engine does the same from pleamar 0.8.14, from the pointer where
        -- there is one; this keeps an older engine right on a two-monitor desktop.
        -- (Without an answer the gate is off: a `walk_mon` left from an earlier walk would close the
        -- bar of the monitor the walk is on.)
        if not have_umbriel then
            fact.walk_mon = -1
            walk_start()
            return
        end
        run("umbriel", { "workspaces" }, function(out, code)
            local mon = ""
            if code == 0 and out then
                for line in out:gmatch("[^\n]+") do
                    if line:find("%(focused%)") then mon = (line:match("^%s*%*?%s*([^:]-)%s*:") or "") end
                end
            end
            local i = -1
            for k = 0, 4 do
                local name = text["screen." .. k .. ".name"]
                if name and name ~= "" and name == mon then i = k end
            end
            fact.walk_mon = i
            walk_start()
        end)
    end)
    on("desk_toggle", function()
        -- With the myPad strip (Settings > Bar) the key brings out the strip alone, on the focused monitor (`ms_pin`), and puts it away with whatever
        -- of its panels is open: the tablet is not opened.
        if fact.desk_strip == true then
            toggle_here(function() return fact.ms_pin == true or fact.desk_open == true end, function(v)
                fact.ms_pin = v
                if not v then fact.desk_open = false end
            end)
            return
        end
        toggle_here(function() return fact.desk_open == true end, function(v)
            if v then fact.desk_tab = tonumber(fact.desk_start) or 6 end   -- it opens on Home, or the tool chosen in Customize
            fact.desk_open = v
            if v and snd_hook and snd_hook.chime then snd_hook.chime() end   -- set from the logic, so the fact handler does not hear it
        end)
    end)
    return toggle_here      -- for the others opened from a key on the focused monitor (the wallpaper picker, in vitreus.luau)
end
