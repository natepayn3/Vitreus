-- Settings > Display > "Text in pictures": the languages the shell reads pictures in (the screenshot card, Snap, the clipboard and the
-- shelf). The choice is bin/vitreus-ocr's, which everything that reads a picture goes through and which keeps it in the data folder
-- (`ocr-languages`); this only shows what it lists and passes on what is pressed. Automatic is the session's language with English.
-- A language is listed when its data is installed, so the page asks again each time it is opened. SLOTS is as many as it has places for.
return function()
    local SLOTS = 24
    local O = { rows = {}, auto = true, there = true, pkg = "tesseract-data-" }

    local function show()
        local on = {}
        for i = 0, SLOTS - 1 do
            local r = O.rows[i + 1]
            fact["ocr_l." .. i .. ".has"] = r ~= nil
            fact["ocr_l." .. i .. ".lit"] = r ~= nil and r.on
            text["ocr_l." .. i .. ".name"] = r and tr(r.name) or ""
        end
        for _, r in ipairs(O.rows) do if r.on then table.insert(on, tr(r.name)) end end
        fact.ocr_n = math.min(#O.rows, SLOTS)
        fact.ocr_auto = O.auto
        text.ocr_now = table.concat(on, ", ")
        text.ocr_pkg = O.pkg .. "fra"
        fact.ocr_there = O.there and #O.rows > 0
    end

    local function refresh()
        run("vitreus-ocr", { "list" }, function(out, code)
            O.rows, O.there = {}, code == 0
            for line in (out or ""):gmatch("[^\n]+") do
                local mode = line:match("^mode (%a+)$")
                local c, name, lit = line:match("^([%w_]+)\t([^\t]+)\t([01])$")
                if mode then O.auto = mode == "auto"
                elseif c then table.insert(O.rows, { code = c, name = name, on = lit == "1" }) end
            end
            show()
        end)
    end

    on("ocr_refresh", refresh)
    on("ocr_auto_toggle", function()
        if not O.auto then run("vitreus-ocr", { "set", "auto" }, refresh); return end
        local on = {}
        for _, r in ipairs(O.rows) do if r.on then table.insert(on, r.code) end end
        if #on > 0 then run("vitreus-ocr", { "set", table.concat(on, "+") }, refresh) end
    end)
    on("ocr_pick", function(i)
        local r = O.rows[(tonumber(i) or -1) + 1]
        if r then run("vitreus-ocr", { "toggle", r.code }, refresh) end
    end)
    -- (Debian and its kin name the packages otherwise)
    run("which", { "pacman" }, function(_, code) if code ~= 0 then O.pkg = "tesseract-ocr-"; show() end end)
    table.insert(lang_hooks, show)
end
