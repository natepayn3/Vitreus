-- The bar's size (Settings > Bar > Size): a slider from 70 to 125 % of its size on every layout (`bz` in vitreus.plm: the bar's own unit is `u * bz`).
-- Kept in bar-size.json (`size`, 0.7 to 1.25). The room the strip takes round the windows follows it (`bar_fx.size`, see iris_fx.gaps_code and wm_frame_sync):
-- sent when the slider rests, not at every step of it.
return function()
    local MIN, MAX = 0.7, 1.25
    local function clamp(v) return math.max(MIN, math.min(MAX, v)) end
    local function show(size)
        fact.bar_size = size
        text.bar_size_text = string.format("%d%%", math.floor(size * 100 + 0.5))
        bar_fx.size = size
    end
    local size = 1
    local ok, saved = pcall(sys.ask, "files.read", "bar-size.json", "json")
    if ok and type(saved) == "table" and type(saved.size) == "number" then size = clamp(saved.size) end
    show(size)
    local pending = 0
    local function pick(t)
        size = math.floor(clamp(MIN + (MAX - MIN) * math.max(0, math.min(1, t))) * 100 + 0.5) / 100
        show(size)
        pending = pending + 1
        local mine = pending
        after(400, function()
            if mine ~= pending then return end
            pcall(sys.call, "files.write", "bar-size.json", { size = size })
            iris_fx.apply_hypr()
            if wm_frame_sync then wm_frame_sync() end
        end)
    end
    on("bar_pick_size", pick)
    -- The size's number is also a field: pressing it turns the value into one, so the percent can be typed as it is
    -- (pages/bar.plm). It opens empty, with what the row reads now as its placeholder, and Enter keeps what was typed:
    -- the number is held to the row's own range (70 to 125) and written through the same path as a drag (`pick`).
    on("bar_num_open", function()
        text.bar_num_ph = text.bar_size_text         -- what it has now, said while the field is empty
        text.bar_num_seen = text.bar_num_ph          -- what the field shows now, measured to keep it at the right edge
        text.bar_num_in = ""
        fact.bar_num_edit = 1
        focus("bar_num_in")
    end)
    on("bar_num_close", function()
        if fact.bar_num_edit > 0.5 then focus(); fact.bar_num_edit = 0 end
    end)
    on("text:bar_num_in", function(v)
        v = (v or ""):gsub("%D", "")
        if #v > 5 then v = v:sub(1, 5) end
        v = v:gsub("^0+(%d)", "%1")                    -- leading zeros go, but a lone 0 stays: zero is a value
        if v ~= text.bar_num_in then text.bar_num_in = v end
        text.bar_num_seen = if v ~= "" then v else text.bar_num_ph
    end)
    on("submit:bar_num_in", function(v)
        local digits = (v or ""):gsub("%D", "")      -- `gsub` gives two values: the text, and how many it changed
        local n = tonumber(digits)
        if n and fact.bar_num_edit > 0.5 then
            n = math.max(MIN * 100, math.min(MAX * 100, n))   -- empty keeps what the row has; past the end is held to it
            pick(math.max(0, math.min(1, (n / 100 - MIN) / (MAX - MIN))))
        end
        focus()
        fact.bar_num_edit = 0
    end)
    on("fact:br_scroll_to", function()
        if fact.bar_num_edit > 0.5 then focus(); fact.bar_num_edit = 0 end   -- any scroll of the page closes the field
    end)
end
