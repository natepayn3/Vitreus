-- Soft edges (Settings > Bar > "Soft edges"): the bar's glass, its docks and its panels drawn as the desktop widgets are, with a soft shadow for an edge
-- instead of the lit rim: no edge light, highlight or mirror sheen (`gsk` in vitreus.plm, bar_glass.plm); the Glass page's Dome, Edge thickness, Rainbow fringe and Live bend still apply. Kept in glass-soft.json (`on`), off by default.
return function()
    local on_ = false
    local ok, saved = pcall(sys.ask, "files.read", "glass-soft.json", "json")
    if ok and type(saved) == "table" and type(saved.on) == "boolean" then on_ = saved.on end
    fact.glass_soft = on_
    on("glass_soft_toggle", function()
        on_ = not on_
        fact.glass_soft = on_
        pcall(sys.call, "files.write", "glass-soft.json", { on = on_ })
    end)
end
