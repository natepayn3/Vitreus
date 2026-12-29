-- Settings > Theme > Zen Browser: a switch for each Zen profile found (bin/vitreus-zen json; the one Zen opens first leads). On puts Vitreus into that profile
-- (`vitreus-zen install`: its frame in the palette in use, see browser/zen/), off takes it out again (`remove`). Zen reads it when it starts, so a row that was
-- just switched says so until the page is opened again. The palette follows on its own afterwards (iris_fx.apply_palette runs `vitreus-zen sync`).
-- The section is not there at all when no Zen profile is (`zen_prof.count` 0).
return function(with_dirs)
    local trf = require("logic/i18n")()
    local list, changed, busy = {}, {}, false

    local function show()
        -- One profile (the usual case): the row is the setting itself. Several (Zen's profile manager): a row each, by the profile's name.
        local rows, one = {}, #list == 1
        for i, p in ipairs(list) do
            if i > 3 then break end
            local hint = changed[p.path] and trf("Restart Zen to see the change")
                or (one and trf("Its frame in the shell's colours, frosted over the wallpaper"))
                or (p.starts and trf("The profile Zen opens") or "")
            rows[#rows + 1] = { name = one and trf("Shell colours") or (p.name or trf("Profile")), hint = hint, on = p.on == true }
        end
        model.zen_prof = rows
    end

    local function refresh(fresh)
        if fresh then changed = {} end
        with_dirs(function(d)
            run("vitreus-zen", { "json" }, function(out, code)
                local ok, got = pcall(json.decode, out or "")
                list = (code == 0 and ok and type(got) == "table") and got or {}
                show()
            end)
        end)
    end

    -- (`ui_gen`, vitreus.plm: the panel or the page changed, whoever changed it; `fact:set_page` is not told of a page the logic opened, nor of Settings opened again on the same page)
    on("fact:ui_gen", function() if fact.panel == "settings" and fact.set_page == "pg_theme" then refresh(true) end end)
    on("zen_toggle", function(k)
        local p = list[(tonumber(k) or -1) + 1]
        if not p or busy then return end
        busy = true
        p.on = not p.on                                  -- (the switch moves at once; the list read back after says how it went)
        changed[p.path] = not changed[p.path]
        show()
        with_dirs(function(d)
            run("vitreus-zen", { p.on and "install" or "remove", p.path }, function()
                busy = false
                refresh(false)
            end)
        end)
    end)
    refresh(true)
end
