-- Settings > Keybinds: the shell's keybinds as the window manager has them, read from its own file and rewritten there when one is changed.
--   Hyprland: hypr_vitreus.lua  (`hl.bind("SUPER + SHIFT + D", hl.dsp.exec_cmd("... pleamar --say vitreus \"emit dash_toggle\""))`)
--   pleamar-wm: keys.conf       (`bind Super+d launch pleamar --say vitreus "emit desk_toggle"`)
-- Only the binds that talk to the shell (`pleamar --say ...`) are listed, the one that opens Files (`vitreus-files`), and Close window under
-- pleamar-wm and Hyprland (Super+q: one of pleamar-wm's own keys, and on Hyprland a bind in hyprland.lua; see CLOSE below). A bind is changed in place (its `unbind` line too), and Hyprland is
-- reloaded; pleamar-wm reads its keys when it starts. The scene shows the rows (`kb_rows`), the chips for the modifiers and a box that
-- records the next key (`kb_press`, the codes of pages/keybinds_keys.plm: modifiers * 100 + the key's place in KEYS).
return function()
    local trf = require("logic/i18n")()
    local KEYS = {}
    for k in ("a b c d e f g h i j k l m n o p q r s t u v w x y z F1 F2 F3 F4 F5 F6 F7 F8 F9 F10 F11 F12 space Return Tab Print BackSpace Delete Insert Home End Prior Next Left Right Up Down comma period slash semicolon apostrophe bracketleft bracketright backslash minus equal grave"):gmatch("%S+") do
        KEYS[#KEYS + 1] = k
    end
    local KEYIDX = {}
    for i, k in ipairs(KEYS) do KEYIDX[k:lower()] = i end
    local DISP = { space = "Space", Return = "Enter", Tab = "Tab", Print = "Print", BackSpace = "Backspace", Delete = "Delete", Insert = "Insert",
        Home = "Home", End = "End", Prior = "PgUp", Next = "PgDn", Left = "←", Right = "→", Up = "↑", Down = "↓", comma = ",", period = ".",
        slash = "/", semicolon = ";", apostrophe = "'", bracketleft = "[", bracketright = "]", backslash = "\\", minus = "-", equal = "=", grave = "`" }
    local function disp_key(k)
        if #k == 1 then return k:upper() end
        return DISP[k] or k
    end
    local MODS = { { 1, "Super" }, { 4, "Ctrl" }, { 8, "Alt" }, { 2, "Shift" } }   -- the order a combo is written in
    local MODBIT = { super = 1, mod = 1, mod4 = 1, win = 1, shift = 2, ctrl = 4, control = 4, alt = 8, mod1 = 8 }

    -- What each bind does, by what it says to the shell. Binds that are not here are left out.
    local ACTS = {
        ["vitreus emit launch_toggle"] = "Launcher",
        ["vitreus emit settings_toggle"] = "Settings",
        ["vitreus emit controls_toggle"] = "Control Center",
        ["lockscreen fact locked true"] = "Lock screen",
        ["vitreus emit wp_picker_toggle"] = "Wallpaper picker",
        ["vitreus emit desk_toggle"] = "myPad",
        ["vitreus emit dash_toggle"] = "Dashboard",
        ["vitreus emit hints_toggle"] = "Key hints",
        ["vitreus emit ov_toggle"] = "Workspace overview",
        ["vitreus emit shot 0"] = "Screenshot: region",
        ["vitreus emit shot 1"] = "Screenshot: whole screen",
        ["vitreus emit shot 2"] = "Screenshot: all monitors",       -- (no key of its own: listed without one, to be given one)
        ["vitreus emit rec_toggle"] = "Record the screen",
        ["launch vitreus-files"] = "Files",
        ["vitreus-files"] = "Files",
        ["close"] = "Close window",             -- (pleamar-wm and Hyprland)
    }
    -- The combos this shell ships with, per window manager, as (modifier bits, key); a second one is for an action that has two.
    local DEFAULTS = {
        hypr = {
            ["vitreus-files"] = { { 1, "e" } },
            ["vitreus emit launch_toggle"] = { { 1, "space" } }, ["vitreus emit settings_toggle"] = { { 3, "space" } }, ["vitreus emit controls_toggle"] = { { 1, "c" } },
            ["lockscreen fact locked true"] = { { 1, "l" } }, ["vitreus emit wp_picker_toggle"] = { { 1, "b" } },
            ["vitreus emit desk_toggle"] = { { 1, "d" } }, ["vitreus emit dash_toggle"] = { { 3, "d" } }, ["vitreus emit ov_toggle"] = { { 1, "Tab" } }, ["vitreus emit hints_toggle"] = { { 1, "f" } },
            ["vitreus emit shot 0"] = { { 1, "a" } }, ["vitreus emit shot 1"] = { { 5, "a" } }, ["vitreus emit shot 2"] = {}, ["vitreus emit rec_toggle"] = { { 3, "a" } },
        },
        niri = {
            ["vitreus-files"] = { { 1, "e" } },
            ["vitreus emit launch_toggle"] = { { 1, "space" } }, ["vitreus emit settings_toggle"] = { { 3, "space" } }, ["vitreus emit controls_toggle"] = { { 1, "c" } },
            ["lockscreen fact locked true"] = { { 1, "l" } }, ["vitreus emit wp_picker_toggle"] = { { 1, "b" } },
            ["vitreus emit desk_toggle"] = { { 1, "d" } }, ["vitreus emit dash_toggle"] = { { 3, "d" } }, ["vitreus emit ov_toggle"] = { { 1, "Tab" } }, ["vitreus emit hints_toggle"] = { { 1, "f" } },
            ["vitreus emit shot 0"] = { { 1, "a" } }, ["vitreus emit shot 1"] = { { 5, "a" } }, ["vitreus emit shot 2"] = {}, ["vitreus emit rec_toggle"] = { { 3, "a" } },
        },
        pwm = {
            ["vitreus emit launch_toggle"] = { { 1, "space" } }, ["vitreus emit settings_toggle"] = { { 3, "space" } }, ["vitreus emit controls_toggle"] = { { 1, "c" } },
            ["lockscreen fact locked true"] = { { 1, "l" } }, ["vitreus emit wp_picker_toggle"] = { { 1, "b" } },
            ["vitreus emit desk_toggle"] = { { 1, "d" } }, ["vitreus emit dash_toggle"] = { { 3, "d" } }, ["vitreus emit hints_toggle"] = { { 1, "f" } }, ["vitreus emit shot 0"] = { { 1, "a" } },
            ["vitreus emit shot 1"] = { { 5, "a" } }, ["vitreus emit shot 2"] = {}, ["vitreus emit rec_toggle"] = { { 3, "a" } },
            ["launch vitreus-files"] = { { 1, "e" } },
        },
    }

    -- What a bind taken out here starts with: the line stays in the file, commented, so it can be put back.
    local REMOVED = { hypr = "-- removed in Settings: ", pwm = "#removed# ", niri = "// removed in Settings: " }

    -- Close window, Super+q, is not this shell's: under pleamar-wm it is one of its own keys (`defaults` brings it), and on Hyprland a bind in
    -- hyprland.lua (`hl.bind(mainMod .. " + Q", hl.dsp.window.close())`, which hypr_vitreus.lua, required after it, can take away). So the file this
    -- page writes has no line for it until it is changed here, and until then its row is shown from where it is (`virtual`). Changing it adds an
    -- unbind of Super+q that stays (renaming leaves it alone: it has a comment after it, and on Hyprland only the close line is renamed) and a bind
    -- of the new key to close; Reset to defaults takes both away again, and Super+q closes as before. (niri keeps its close key in the person's own
    -- config.kdl, which this page does not write.)
    local CLOSE = { mask = 1, key = "q" }
    local CLOSE_TEXT = { pwm = "Super+q", hypr = "SUPER + Q" }
    local CLOSE_UNBIND = { pwm = "unbind Super+q  # Close window has another key (Settings > Keybinds)",
                           hypr = 'hl.unbind("SUPER + Q") -- Close window has another key (Settings > Keybinds)' }

    local K = { rows = {}, sel = 0, mask = 0, key = "" }     -- sel: 1-based, 0 = none
    local bind_lines        -- (further down, with Reset to defaults: a row with no key yet writes its first one with it)

    local function wm() return fact.wm_niri == true and "niri" or (fact.wm_hypr == true and "hypr" or "pwm") end
    local function home() return K.home or "" end
    local function path()
        if wm() == "hypr" then return home() .. "/.config/hypr/hypr_vitreus.lua" end
        if wm() == "niri" then return home() .. "/.config/niri/niri_vitreus.kdl" end
        return home() .. "/.config/pleamar/keys.conf"
    end
    -- (Close window's bind line, as this window manager writes it: see CLOSE above)
    local function close_bind(combo)
        if wm() == "hypr" then return 'hl.bind("' .. combo .. '", hl.dsp.window.close())' end
        return "bind " .. combo .. " close"
    end

    -- A combo as the file writes it, to (modifier bits, key); nil when it does not make sense.
    local function parse_combo(s)
        local parts = {}
        for p in (s or ""):gmatch("[^%+%s]+") do parts[#parts + 1] = p end
        if #parts == 0 then return nil end
        local mask = 0
        for i = 1, #parts - 1 do
            local b = MODBIT[parts[i]:lower()]
            if not b then return nil end
            mask = bit32.bor(mask, b)
        end
        local key = parts[#parts]
        local idx = KEYIDX[key:lower()]
        if not idx then return nil end
        return mask, KEYS[idx]
    end
    -- And back: Hyprland writes `SUPER + SHIFT + D`, pleamar-wm `Super+Shift+d`.
    local function write_combo(mask, key)
        local names = {}
        for _, m in ipairs(MODS) do
            if bit32.band(mask, m[1]) ~= 0 then names[#names + 1] = wm() == "hypr" and m[2]:upper() or (wm() == "niri" and m[2] == "Super" and "Mod" or m[2]) end
        end
        local k = key
        if wm() == "hypr" or wm() == "niri" then
            if #key == 1 then k = key:upper() elseif key == "space" then k = "Space" end    -- as the file has always written them
        end
        names[#names + 1] = k
        return table.concat(names, wm() == "hypr" and " + " or "+")
    end

    -- The words on the key caps: modifiers, then the key; each with its width (in the page's own units, which are 1.69 times the text's pixels: a
    -- cap is 11 of padding and about 4.4 per letter) and how far its middle is from the right end of the row.
    local function caps(mask, key)
        local parts = {}
        for _, m in ipairs(MODS) do if bit32.band(mask, m[1]) ~= 0 then parts[#parts + 1] = m[2] end end
        parts[#parts + 1] = disp_key(key)
        local w = {}
        for i, p in ipairs(parts) do w[i] = math.max(15, 11 + #p * 4.4) end
        local right, off = 0, {}
        for i = #parts, 1, -1 do
            off[i] = right + w[i] / 2
            right = right + w[i] + 5
        end
        return parts, w, off
    end

    local function show()
        local model_rows = {}
        for i, r in ipairs(K.rows) do
            local parts, w, off = caps(r.mask, r.key)
            if r.missing then parts, w, off = {}, {}, {} end
            local row = { name = tr(r.name), chg = r.changed, nokey = r.missing == true }
            local names = { "a", "b", "c", "d" }
            for j = 1, 4 do
                row[names[j]] = parts[j] or ""
                row["w" .. names[j]] = parts[j] and w[j] or 0
                row["r" .. names[j]] = parts[j] and off[j] or 0
            end
            model_rows[i] = row
        end
        model.kb_rows = model_rows
        fact.kb_ok = #K.rows > 0
    end

    -- Listening (`kb_cap`) has to be the only thing the keys do: on Hyprland its own binds would act on a shortcut before the shell hears it, so
    -- while it listens Hyprland is put in a submap with no binds (every key then reaches the shell). Escape leaves that submap by itself, so a shell
    -- that stopped while listening does not leave the desktop without its keys; it is made each time, a reload of Hyprland's config forgets it.
    local HYPR_IN = 'hl.define_submap("vitreus_keys", function() hl.bind("Escape", hl.dsp.submap("reset"), { non_consuming = true }) end) hl.dispatch(hl.dsp.submap("vitreus_keys"))'
    local HYPR_OUT = 'hl.dispatch(hl.dsp.submap("reset"))'
    local function listen(on)
        fact.kb_cap = on
        if wm() ~= "hypr" or K.grab == on then return end
        K.grab = on
        run("hyprctl", { "eval", on and HYPR_IN or HYPR_OUT }, function(out, code)
            if on and code ~= 0 then K.grab = false; text.kb_msg = tr("Hyprland keeps its own shortcuts while this listens") end
        end)
    end
    -- (a shell that starts while Hyprland is still in that submap: the last one stopped while listening)
    after(4000, function()
        if wm() ~= "hypr" then return end
        run("hyprctl", { "submap" }, function(out) if (out or ""):match("vitreus_keys") then run("hyprctl", { "eval", HYPR_OUT }, function() end) end end)
    end)
    local function dirty()
        local r = K.rows[K.sel]
        fact.kb_dirty = r ~= nil and K.key ~= "" and (K.mask ~= r.mask or K.key ~= r.key)
    end
    local function pick_text()
        text.kb_key = K.key ~= "" and disp_key(K.key) or ""
        fact.kb_has = K.key ~= ""
        fact.kb_kw = math.max(30, 18 + #disp_key(K.key) * 9)
    end

    local function read(fn)
        -- (Hyprland: whether hyprland.lua closes a window with Super+q, for the Close window row)
        if wm() == "hypr" and not K.hypr_looked then
            K.hypr_looked = true
            return run("cat", { home() .. "/.config/hypr/hyprland.lua" }, function(main)
                K.hypr_close = false
                local mod = (main or ""):match('local%s+mainMod%s*=%s*"([^"]+)"') or ""
                for line in (main or ""):gmatch("[^\n]+") do
                    if (mod:upper() == "SUPER" and line:match('^%s*hl%.bind%(%s*mainMod%s*%.%.%s*"%s*%+%s*[Qq]"%s*,%s*hl%.dsp%.window%.close%(%)'))
                        or line:match('^%s*hl%.bind%(%s*"SUPER %+ Q"%s*,%s*hl%.dsp%.window%.close%(%)') then K.hypr_close = true end
                end
                read(fn)
            end)
        end
        run("cat", { path() }, function(out, code)
            local rows = {}
            local seen = {}
            if code == 0 then
                for line in (out or ""):gmatch("[^\n]+") do
                    local combo, scene, cmd
                    if wm() == "niri" then
                        combo, scene, cmd = line:match("^%s*(%S+)%s*{%s*spawn%-sh%s+\"pleamar %-%-say (%S+) '(.-)'\"")
                        if not combo then combo, scene = line:match('^%s*(%S+)%s*{%s*spawn%s+"(vitreus%-files)"') end
                    elseif wm() == "hypr" then
                        combo, scene, cmd = line:match('^hl%.bind%("([^"]+)",.-pleamar %-%-say (%S+) \\"(.-)\\"')
                        if not combo then combo, scene, cmd = line:match('^hl%.bind%("([^"]+)", hl%.dsp%.exec_cmd%(".-(vitreus%-files)"%)') end
                        if not combo then combo, scene = line:match('^hl%.bind%("([^"]+)",%s*hl%.dsp%.window%.(close)%(%)%)') end
                    else
                        combo, scene, cmd = line:match('^bind%s+(%S+)%s+.-pleamar %-%-say (%S+) "(.-)"')
                        if not combo then combo, scene, cmd = line:match('^bind%s+(%S+)%s+(launch)%s+(vitreus%-files)%s*$') end
                        if not combo then combo, scene = line:match('^bind%s+(%S+)%s+(close)%s*$') end
                        if not combo then combo, scene = line:match('^bind%s+(%S+)%s+(close)%s+#') end
                    end
                    if combo then
                        local act = cmd and (scene .. " " .. cmd) or scene     -- Hyprland's Files bind has no scene
                        local name = ACTS[act]
                        local mask, key = parse_combo(combo)
                        if name and mask then
                            seen[act] = (seen[act] or 0) + 1
                            -- A bind is unchanged if it is any of the keys the action ships with (a file may keep only one of two, or have them in another order);
                            -- otherwise it is compared with the stock key of its place, which "Reset" puts back.
                            local list = DEFAULTS[wm()][act] or (act == "close" and { { CLOSE.mask, CLOSE.key } }) or {}
                            local d, same = list[seen[act]], nil
                            for _, x in ipairs(list) do if x[1] == mask and x[2] == key then same = x end end
                            if same then d = same end
                            rows[#rows + 1] = { order = #rows + 1, act = act, name = name, mask = mask, key = key, text = combo, def = d,
                                changed = d ~= nil and same == nil }
                        end
                    end
                end
            end
            -- Close window where it is not in this file yet, while this file does not take Super+q away: under pleamar-wm what `defaults` gives
            -- it, on Hyprland the bind hyprland.lua has (`K.hypr_close`, read just before)
            local w = wm()
            if code == 0 and (w == "pwm" or w == "hypr") and not seen["close"] then
                local there, unbound = w == "hypr" and K.hypr_close == true, false
                for line in (out or ""):gmatch("[^\n]+") do
                    if w == "pwm" and line:match("^%s*defaults%s*$") then there = true end
                    local u = w == "pwm" and line:match("^%s*unbind%s+(%S+)") or (w == "hypr" and line:match('^hl%.unbind%("([^"]+)"%)'))
                    if u then
                        local m, k = parse_combo(u)
                        if m == CLOSE.mask and k == CLOSE.key then unbound = true end
                    end
                end
                if there and not unbound then
                    rows[#rows + 1] = { order = #rows + 1, act = "close", name = ACTS["close"], mask = CLOSE.mask, key = CLOSE.key, text = CLOSE_TEXT[w],
                        def = { CLOSE.mask, CLOSE.key }, changed = false, virtual = true }
                end
            end
            -- An action of the shell's with no line in the file at all (a file written before it existed, as Key hints is for an older one) has a
            -- row with no key, so it can be given one here; one taken out on this page (its line kept as a comment) is not listed: Reset puts it back.
            if code == 0 then
                local acts = {}
                for act in pairs(DEFAULTS[w]) do acts[#acts + 1] = act end
                table.sort(acts)
                for _, act in ipairs(acts) do
                    if not seen[act] and ACTS[act] then
                        local cmd, gone = act:match("^%S+ (.+)$") or act, false
                        for line in (out or ""):gmatch("[^\n]+") do
                            if line:sub(1, #REMOVED[w]) == REMOVED[w] and line:find(cmd, 1, true) then gone = true end
                        end
                        if not gone then
                            rows[#rows + 1] = { order = #rows + 1, act = act, name = ACTS[act], mask = 0, key = "", text = "",
                                def = DEFAULTS[w][act][1], changed = false, missing = true }
                        end
                    end
                end
            end
            table.sort(rows, function(a, b)          -- alphabetical; two binds of one action keep the order they have in the file
                if a.name ~= b.name then return a.name:lower() < b.name:lower() end
                return a.order < b.order
            end)
            K.rows = rows
            -- Settings > Bar > "Key hints" names its key in the line under it: the one the file has now (the first, if there are two), or that there is none.
            local hk = nil
            for _, r in ipairs(rows) do
                if r.act == "vitreus emit hints_toggle" and not r.missing and not hk then
                    local names = {}
                    for _, m in ipairs(MODS) do if bit32.band(r.mask, m[1]) ~= 0 then names[#names + 1] = m[2]:upper() end end
                    names[#names + 1] = disp_key(r.key):upper()
                    hk = table.concat(names, " + ")
                end
            end
            if code == 0 then text.bar_hints_sub = hk and trf("{keys} puts a letter on all you can press", { keys = hk }) or tr("No key for it yet: add one in Settings > Keybinds") end
            show()
            if fn then fn() end
        end)
    end

    local function refresh()
        if K.home then read() return end
        run("printenv", { "HOME" }, function(out)
            K.home = (out or ""):gsub("%s+$", "")
            read()
        end)
    end

    on("kb_refresh", function()
        K.sel = 0
        fact.kb_sel = -1
        listen(false)
        fact.kb_dirty = false
        text.kb_msg = ""
        text.kb_where = wm() == "hypr" and "Hyprland  ·  hypr_vitreus.lua" or (wm() == "niri" and "niri  ·  niri_vitreus.kdl" or "Pleamar-WM  ·  keys.conf")
        refresh()
    end)

    on("kb_select", function(i)
        i = (tonumber(i) or 0) + 1
        local r = K.rows[i]
        if not r then return end
        K.sel, K.mask, K.key = i, r.mask, r.key
        fact.kb_sel = i - 1
        listen(true)          -- it listens from here on: the next shortcut pressed is the new one
        fact.kb_mod = r.mask
        text.kb_name = tr(r.name)
        text.kb_msg = ""
        pick_text()
        dirty()
    end)

    on("kb_mod_toggle", function(bit)
        bit = tonumber(bit) or 0
        if K.sel == 0 or bit == 0 then return end
        K.mask = bit32.bxor(K.mask, bit)
        fact.kb_mod = K.mask
        text.kb_msg = ""
        dirty()
    end)

    -- A key was pressed while recording: its place in KEYS and the modifiers that were down with it.
    on("kb_press", function(code)
        code = tonumber(code) or 0
        local key = KEYS[code % 100 + 1]
        if not key or K.sel == 0 then return end
        K.mask, K.key = math.floor(code / 100), key
        fact.kb_mod = K.mask        -- (and it goes on listening: another press replaces this one)
        text.kb_msg = ""
        pick_text()
        dirty()
    end)

    on("kb_cancel", function()
        K.sel = 0
        fact.kb_sel = -1
        listen(false)
        fact.kb_dirty = false
        text.kb_msg = ""
    end)

    -- Writes combo `mask`, `key` in place of what row `r` has, in the file; then reloads the window manager and reads the file again.
    local function apply(r, mask, key)
        local old, new = r.text, write_combo(mask, key)
        if r.missing then old = new end         -- (nothing in the file to rename)
        if not new:match("^[%w_ %+]+$") or not old:match("^[%w_ %+]+$") then text.kb_msg = tr("That key cannot be written to the file") return end
        for i, o in ipairs(K.rows) do
            if o ~= r and o.mask == mask and o.key == key then text.kb_msg = trf("Already used by {name}", { name = tr(o.name) }) return end
        end
        local script, args
        if r.missing then
            -- (a row with no key yet: its lines are added, at the end of the file; on niri inside its binds block, before the closing brace)
            args = { "-i", "--follow-symlinks" }
            for _, line in ipairs(bind_lines(wm(), r.act, new, {})) do
                args[#args + 1] = "-e"
                args[#args + 1] = (wm() == "niri" and "$i\\" or "$a\\") .. line:gsub("\\", "\\\\")
            end
            args[#args + 1] = path()
        elseif r.virtual then
            -- (nothing to rename: Super+q is taken away and the new key added, at the end of the file)
            script = "$a\\" .. CLOSE_UNBIND[wm()] .. "\\\n" .. close_bind(new)
        elseif wm() == "hypr" and r.act == "close" then
            script = 's|^hl\\.bind("' .. old .. '",\\([[:space:]]*hl\\.dsp\\.window\\.close()\\)|hl.bind("' .. new .. '",\\1|'
        elseif wm() == "hypr" then
            script = 's|"' .. old .. '"|"' .. new .. '"|g'
        elseif wm() == "niri" then
            script = 's|^\\([[:space:]]*\\)' .. old .. '\\([[:space:]]*{\\)|\\1' .. new .. '\\2|'
        else
            script = 's|^\\(unbind[[:space:]]\\{1,\\}\\)' .. old .. '[[:space:]]*$|\\1' .. new .. '|; ' ..
                     's|^\\(bind[[:space:]]\\{1,\\}\\)' .. old .. '\\([[:space:]]\\)|\\1' .. new .. '\\2|'
        end
        run("sed", args or { "-i", "--follow-symlinks", script, path() }, function(_, code)
            if code ~= 0 then text.kb_msg = trf("Could not write {path}", { path = path() }) return end
            local function done()
                read(function()
                    K.sel = 0
                    fact.kb_sel = -1
                    listen(false)
                    fact.kb_dirty = false
                    text.kb_msg = wm() == "hypr" and tr("Saved. Hyprland has the new key.") or (wm() == "niri" and tr("Saved. niri has the new key.") or tr("Saved. Pleamar-WM uses it from its next start."))
                end)
            end
            if wm() == "hypr" then run("hyprctl", { "reload" }, function() done() end) else done() end     -- (niri reloads a file it includes by itself)
        end)
    end

    on("kb_save", function()
        local r = K.rows[K.sel]
        if not r or K.key == "" then return end
        apply(r, K.mask, K.key)
    end)

    -- Takes the selected bind out of the file: its line is kept as a comment (Reset to defaults puts it back). Under pleamar-wm an `unbind` follows,
    -- so the key does nothing at all and not what `defaults` gives it.
    on("kb_delete", function()
        local r = K.rows[K.sel]
        if not r then return end
        if r.missing then text.kb_msg = tr("It has no key yet: there is nothing to delete") return end
        local old = r.text
        if not old:match("^[%w_ %+]+$") then text.kb_msg = tr("That key cannot be written to the file") return end
        local script
        if r.virtual then
            script = "$a\\" .. CLOSE_UNBIND[wm()]
        elseif wm() == "hypr" then
            script = 's|^\\(hl\\.bind("' .. old .. '",\\)|' .. REMOVED.hypr .. '\\1|'
        elseif wm() == "niri" then
            script = 's|^\\([[:space:]]*' .. old .. '[[:space:]]*{.*\\)$|' .. REMOVED.niri .. '\\1|'
        else
            script = 's|^\\(bind[[:space:]]\\{1,\\}' .. old .. '[[:space:]].*\\)$|' .. REMOVED.pwm .. '\\1\\nunbind ' .. old .. '|'
        end
        run("sed", { "-i", "--follow-symlinks", script, path() }, function(_, code)
            if code ~= 0 then text.kb_msg = trf("Could not write {path}", { path = path() }) return end
            local function done()
                read(function()
                    K.sel = 0
                    fact.kb_sel = -1
                    listen(false)
                    fact.kb_dirty = false
                    text.kb_msg = trf("Removed “{name}”. Reset to defaults puts it back.", { name = tr(r.name) })
                end)
            end
            if wm() == "hypr" then run("hyprctl", { "reload" }, function() done() end) else done() end
        end)
    end)

    -- Reset to defaults: every bind of this shell's goes back to the key it ships with, whether it was changed, taken out here or edited by hand.
    -- Its lines are dropped (and the ones Delete left as comments) and one block of the stock ones is written at the end of the file. Pressed
    -- twice (the first press only arms it): it overwrites the keys that were changed.
    local BLOCK = { hypr = { "-- >>> vitreus defaults (Settings > Keybinds)", "-- <<< vitreus defaults" },
                    pwm = { "# >>> vitreus defaults (Settings > Keybinds)", "# <<< vitreus defaults" },
                    niri = { "// >>> vitreus defaults (Settings > Keybinds)", "// <<< vitreus defaults" } }
    -- The lines that bind `combo` to `act`, as this window manager's file writes them (and before them, the unbind that frees the key).
    function bind_lines(w, act, combo, out)
        local scene, cmd = act:match("^(%S+) (.+)$")
        if w == "niri" then
            out[#out + 1] = (act == "vitreus-files") and ("    " .. combo .. ' { spawn "vitreus-files"; }')
                or ("    " .. combo .. " { spawn-sh \"pleamar --say " .. scene .. " '" .. cmd .. "'\"; }")
        elseif w == "hypr" then
            local run_it = (act == "vitreus-files") and 'PATH=\\"$HOME/.local/bin:$PATH\\" vitreus-files'
                or ('PATH=\\"$HOME/.local/bin:$PATH\\" pleamar --say ' .. scene .. ' \\"' .. cmd .. '\\"')
            out[#out + 1] = 'hl.unbind("' .. combo .. '")'
            out[#out + 1] = 'hl.bind("' .. combo .. '", hl.dsp.exec_cmd("' .. run_it .. '"))'
        else
            local run_it = (act == "launch vitreus-files") and "launch vitreus-files"
                or ('launch pleamar --say ' .. scene .. ' "' .. cmd .. '"')
            out[#out + 1] = "unbind " .. combo
            out[#out + 1] = "bind " .. combo .. " " .. run_it
        end
        return out
    end
    local function default_lines(w)
        local out = { BLOCK[w][1] }
        local acts = {}
        for act in pairs(DEFAULTS[w]) do acts[#acts + 1] = act end
        table.sort(acts)
        for _, act in ipairs(acts) do
            for _, d in ipairs(DEFAULTS[w][act]) do bind_lines(w, act, write_combo(d[1], d[2]), out) end
        end
        out[#out + 1] = BLOCK[w][2]
        if w == "niri" then out[#out + 1] = "}" end          -- (niri has one `binds` per file: the block goes inside it, before its closing brace)
        return out
    end
    on("kb_defaults", function()
        if not fact.kb_arm then
            fact.kb_arm = true
            after(4000, function() fact.kb_arm = false end)
            return
        end
        fact.kb_arm = false
        local w = wm()
        local cmds = {}
        for act in pairs(ACTS) do
            local cmd = act:match("^%S+ (emit .+)$") or act:match("^%S+ (fact .+)$")
            if cmd then cmds[#cmds + 1] = cmd end
        end
        table.sort(cmds)
        local alt = table.concat(cmds, "|")
        local drop = {}
        if w == "niri" then
            drop = { "-e", "/^[[:space:]]*[^[:space:]]+[[:space:]]*\\{[[:space:]]*(spawn-sh[[:space:]]+\"pleamar --say (vitreus|lockscreen) '(" .. alt .. ")'\"|spawn[[:space:]]+\"vitreus-files\")/d",
                     "-e", "/^\\/\\/ removed in Settings: /d",
                     "-e", "/^\\/\\/ >>> vitreus defaults/,/^\\/\\/ <<< vitreus defaults/d",
                     "-e", "${/^}[[:space:]]*$/d}" }
        elseif w == "hypr" then
            -- (first: an `hl.unbind` with the Vitreus bind under it goes with it. A key changed on the page rewrites both, and left behind, the
            -- unbind of the new key went on taking that key from whatever else had it)
            drop = { "-e", '/^hl\\.unbind\\("SUPER \\+ Q"\\) -- Close window has another key/d',
                     "-e", '/^hl\\.bind\\("[^"]+",[[:space:]]*hl\\.dsp\\.window\\.close\\(\\)\\)/d',
                     "-e", '/^hl\\.unbind\\(/{N;/\\nhl\\.bind\\(.*(--say (vitreus|lockscreen) \\\\"(' .. alt .. ')\\\\"|vitreus-files)/d;P;D}',
                     "-e", '/^hl\\.bind\\(.*(--say (vitreus|lockscreen) \\\\"(' .. alt .. ')\\\\"|vitreus-files)/d',
                     "-e", "/^-- removed in Settings: /d",
                     "-e", "/^-- >>> vitreus defaults/,/^-- <<< vitreus defaults/d" }
        else
            drop = { "-e", '/^bind[[:space:]].*(pleamar --say (vitreus|lockscreen) "(' .. alt .. ')"|launch vitreus-files)[[:space:]]*$/d',
                     "-e", "/^#removed# /{N;d}",
                     "-e", "/^bind[[:space:]]+[^[:space:]]+[[:space:]]+close[[:space:]]*(#.*)?$/d",
                     "-e", "/^unbind[[:space:]]+Super\\+q[[:space:]]+# Close window has another key/d",
                     "-e", "/^# >>> vitreus defaults/,/^# <<< vitreus defaults/d" }
        end
        local args = { "-i", "-E", "--follow-symlinks" }
        for _, a in ipairs(drop) do args[#args + 1] = a end
        args[#args + 1] = path()
        run("sed", args, function(_, code)
            if code ~= 0 then text.kb_msg = trf("Could not write {path}", { path = path() }) return end
            -- (a second pass: `$a` never fires when the last line is one of those just deleted)
            local add = { "-i", "--follow-symlinks" }
            for _, line in ipairs(default_lines(w)) do
                add[#add + 1] = "-e"
                add[#add + 1] = "$a\\" .. line:gsub("\\", "\\\\")
            end
            add[#add + 1] = path()
            run("sed", add, function(_, code2)
                if code2 ~= 0 then text.kb_msg = trf("Could not write {path}", { path = path() }) return end
                local function done()
                    read(function()
                        K.sel = 0
                        fact.kb_sel = -1
                        listen(false)
                        fact.kb_dirty = false
                        text.kb_msg = (w == "hypr" or w == "niri") and tr("Back to the default keys.") or tr("Back to the default keys. Pleamar-WM uses them from its next start.")
                    end)
                end
                if w == "hypr" then run("hyprctl", { "reload" }, function() done() end) else done() end
            end)
        end)
    end)

    --  What this module says and the rows' names are translated with tr(), and a sentence it joins with trf() (logic/i18n); the names in ACTS are
    --  changed at the two places they are written. Both are written again when the language changes (logic/language.luau runs these): `show` writes
    --  the rows, and `read` the Bar page's "Key hints" line beside them; a message is written again the next time the page does something.
    table.insert(lang_hooks, show)
    table.insert(lang_hooks, read)
    after(4000, refresh)        -- (once the window manager is known: the Bar page's "Key hints" line names its key before the Keybinds page is ever opened)

    on("kb_reset", function()
        local r = K.rows[K.sel]
        if not r or not r.def then text.kb_msg = tr("No stock key for this one") return end
        apply(r, r.def[1], r.def[2])
    end)
end
