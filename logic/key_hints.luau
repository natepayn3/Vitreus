-- Settings > Bar > "Key hints": SUPER + F puts a letter on whatever can be pressed right now, and typing it presses it (the `hints panel_hints`
-- at the end of vitreus.plm; the key's handlers are in logic/panel_monitor.luau and, for an add-on's panel, logic/addons.luau). It is off until
-- switched on: this keeps the choice in key-hints.json and says it as the fact `bar_hints`, which those handlers read at each press.
return function()
    local on_ = false
    local ok, saved = pcall(sys.ask, "files.read", "key-hints.json", "json")
    if ok and type(saved) == "table" and saved.on == true then on_ = true end
    fact.bar_hints = on_
    on("bar_hints_toggle", function()
        on_ = not on_
        fact.bar_hints = on_
        pcall(sys.call, "files.write", "key-hints.json", { on = on_ })
    end)
end
