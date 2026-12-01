-- The shell's one AUR check: how many AUR packages have a newer version, asked of paru (or yay) with `-Qua`, which only asks the AUR (no root,
-- nothing installed). At the start and every half hour, and again when Home's card is pressed with nothing to update. The answer goes to Home's
-- card (pages/desk_home.plm) and to the desktop system monitor widget (`aur_txt`: it no longer asks itself), so the two never disagree. With
-- updates, a press on the card opens Term and types the update there (`aur_update`, logic/term.luau), to be seen and confirmed.
return function()
    local helper = nil
    local last = 0
    local busy = false
    local function check(force)
        if busy or not helper then return end
        if not force and os.time() - last < 1800 then return end       -- (a press on the card while a check is fresh asks again anyway)
        busy = true
        last = os.time()
        fact.aur_state = 1                                 -- checking
        run(helper, { "-Qua" }, function(out, code)
            busy = false
            local rows = {}
            for line in (out or ""):gmatch("[^\n]+") do
                local name, old, new = line:match("^(%S+)%s+(%S+)%s+%->%s+(%S+)")
                if name then rows[#rows + 1] = { name = name, ver = new, old = old } end
            end
            -- A failure is not "up to date": the AUR could not be reached. paru exits 1 for "nothing to update" and for an error both, so
            -- what it said tells them apart (its errors come with the output: `errors = true`). Read as up to date, the first check at
            -- start, often before the network is up, said "up to date" for half an hour.
            if #rows == 0 and code ~= 0 and (code ~= 1 or (out or ""):lower():find("error", 1, true)) then
                fact.aur_state = 3
                text.aur_msg = "Could not check"
                return
            end
            local shown = {}
            for i = 1, math.min(#rows, 24) do shown[i] = rows[i] end
            model.aur_list = shown
            fact.aur_n = #rows
            fact.aur_state = 2
            text.aur_msg = #rows == 0 and "Up to date" or (#rows == 1 and "1 update" or (#rows .. " updates"))
            -- the widget's line, kept here too for a widget that starts later (`get aur_line`)
            local line = #rows == 0 and "AUR · up to date" or string.format("AUR · %d update%s", #rows, #rows == 1 and "" or "s")
            text.aur_line = line
            run("pleamar", { "--say", "desktopsysmon", "text aur_txt " .. line }, function()
                run("pleamar", { "--say", "desktopsysmon", "fact aur_on true" }, function() end)
            end)
        end, { errors = true })
    end
    -- Which helper there is: paru, else yay (pacman itself cannot build from the AUR). Asked at the start and again by a check while there is
    -- none, so one installed later (the updater's Install paru) is found without a restart.
    local function detect(then_check)
        run("which", { "paru" }, function(_, c)
            if c == 0 then helper = "paru"; text.aur_cmd = "paru -Sua"; if then_check then check(true) end; return end
            run("which", { "yay" }, function(_, c2)
                if c2 == 0 then helper = "yay"; text.aur_cmd = "yay -Sua"; if then_check then check(true) end
                else fact.aur_state = 4; text.aur_msg = "No AUR helper" end
            end)
        end)
    end
    detect(true)
    every(1800000, function() check(true) end)
    on("aur_check", function() if helper then check(true) else detect(true) end end)
    -- for logic/term.luau: what to type to update (the helper found here)
    function desk_aur_cmd() return (helper or "paru") .. " -Sua" end
    -- The System tab's updater (pages/systab.plm): the same update, typed into the panel's own terminal (`aurt.<monitor>`), which the scene starts
    -- on the press (`aup_run`); a fresh one is given a moment for its prompt. When it ends, whatever way, the AUR is asked again.
    local function term_name()
        local i = tonumber(fact.aup_scr) or -1
        if i < 0 then i = tonumber(fact.panel_scr) or 0 end
        return "aurt." .. tostring(math.floor(i))
    end
    -- (`aup_busy` until the typed line has run to its end, however it ended: the scene's Update again is only there for a shell at its prompt)
    on("aup_done", function() fact.aup_busy = false; if helper then check(true) else detect(true) end end)
    -- It succeeded: a moment to see it end, then the shell is ended and the panel put away, back to the System tab. A failure (a wrong password,
    -- a build that broke) says only `aup_done`, so the terminal stays with what went wrong in it.
    on("aup_ok", function()
        fact.aup_busy = false
        if helper then check(true) else detect(true) end
        after(1500, function() fact.aup_run = false; fact.aup_open = false end)
    end)
    on("aup_go", function()
        local name = term_name()
        local fresh = fact[name .. ".alive"] ~= 1
        local typed = desk_aur_cmd() .. " && pleamar --say vitreus \"emit aup_ok\" >/dev/null || pleamar --say vitreus \"emit aup_done\" >/dev/null"
        fact.aup_busy = true
        after(fresh and 900 or 0, function() sys.call("terminal.write", name, typed .. "\r") end)
    end)
    -- No helper: paru's own way in, from the AUR (its prebuilt package, `paru-bin`), in a folder of its own that goes when it is done. pacman asks
    -- for the password for git and base-devel, makepkg to install it; then the AUR is asked again, which finds paru.
    on("aup_install", function()
        local name = term_name()
        local fresh = fact[name .. ".alive"] ~= 1
        -- (run by sh: the login shell it is typed into may be fish, which reads `d=$(…)` and `( … )` as mistakes)
        local typed = [[sh -c 'sudo pacman -S --needed git base-devel && d=$(mktemp -d) && git clone https://aur.archlinux.org/paru-bin.git "$d/paru-bin" && (cd "$d/paru-bin" && makepkg -si); rm -rf "$d"'; pleamar --say vitreus "emit aup_done" >/dev/null]]
        fact.aup_busy = true
        after(fresh and 900 or 0, function() sys.call("terminal.write", name, typed .. "\r") end)
    end)
end
