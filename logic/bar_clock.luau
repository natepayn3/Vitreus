-- Settings > Bar > "24-hour clock": the bar's clock reads 23:05 instead of 11:05 pm. The writing of the clock is in
-- vitreus.luau (`bar_clk_paint`, from the `clock` service); this keeps the choice in bar-clock.json (as the bar's other
-- settings do) and repaints the clock the moment it changes, instead of waiting for the next minute of the service.
-- `bar_clk_paint` is called with nothing: a module reads a global table as it was when the module was made (CLAUDE.md),
-- so the payload must be read inside that function, in vitreus.luau, where the table is the live one. Only the write
-- below (`bar_clk.c24`) reaches the real table, as `fact` and `text` do.
return function()
    local c24 = false
    local ok, saved = pcall(sys.ask, "files.read", "bar-clock.json", "json")
    if ok and type(saved) == "table" and saved.c24 == true then c24 = true end
    bar_clk.c24 = c24
    fact.bar_c24 = c24
    fact.clk_24 = clock_24()
    bar_clk_paint()
    on("bar_c24_toggle", function()
        c24 = not c24
        bar_clk.c24 = c24
        fact.bar_c24 = c24
        fmt_changed()       -- (repaints the clock, and every time of day written once: Night mode, the quiet hours, the weather)
        pcall(sys.call, "files.write", "bar-clock.json", { c24 = c24 })
    end)
end
