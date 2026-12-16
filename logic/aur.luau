-- The shell's update check: how many packages have a newer version — the official repositories (asked with `checkupdates`, from
-- pacman-contrib, which syncs the databases into a temporary folder: no root, nothing installed) and the AUR (asked of paru or yay with
-- `-Qua`, which only asks the AUR). At the start and every half hour, and again when Home's card is pressed with nothing to update. The
-- answer goes to Home's card (pages/desk_home.plm) and to the desktop system monitor widget (`aur_txt`: it no longer asks itself), so
-- the two never disagree. With updates, a press on the card opens Term and types the update there (`aur_update`, logic/term.luau), to be
-- seen and confirmed. What that runs is the helper's own `-Syu` unless the person writes another command in
-- `~/.config/pleamar/updates.conf` (`update topgrade`, one line, `#` starts a comment): it is typed as it is written, so a script of
-- their own does too.
return function()
    local trf = require("logic/i18n")()
    local helper = nil
    local last = 0
    local busy = false
    local custom = nil                    -- the person's own update command, from ~/.config/pleamar/updates.conf
    local function update_cmd() return custom or ((helper or "paru") .. " -Syu") end
    -- What the card and the widget's line said the last time they were worked out (the state and how many updates there were), so that a language
    -- change writes them again without asking anything.
    local said_state, said_n = nil, 0
    local function labels()
        if said_state == nil then return end
        if said_state == 4 then
            text.aur_msg = said_n == 0 and tr("No AUR helper")
                or (said_n == 1 and tr("1 update (AUR not checked)") or trf("{n} updates (AUR not checked)", { n = said_n }))
            return
        elseif said_state == 3 then
            text.aur_msg = tr("Could not check")
            return
        end
        text.aur_msg = said_n == 0 and tr("Up to date") or (said_n == 1 and tr("1 update") or trf("{n} updates", { n = said_n }))
        text.aur_line = said_n == 0 and tr("System · up to date") or (said_n == 1 and tr("System · 1 update") or trf("System · {n} updates", { n = said_n }))
    end
    local function read_update()
        -- (the scene's own `files` are its folder: the person's config is read as the session reads it)
        run("printenv", { "HOME", "XDG_CONFIG_HOME" }, function(out)
            local home, xdg = (out or ""):match("^([^\n]*)\n?([^\n]*)")
            home, xdg = (home or ""):gsub("%s+$", ""), (xdg or ""):gsub("%s+$", "")
            local dir = xdg ~= "" and xdg or (home ~= "" and (home .. "/.config") or nil)
            if not dir then return end
            run("cat", { dir .. "/pleamar/updates.conf" }, function(out)
                local cmd = nil
                for line in (out or ""):gmatch("[^\n]+") do
                    local v = line:match("^%s*update%s+(.-)%s*$")
                    if v and v ~= "" then cmd = v end
                end
                custom = cmd
                text.aur_cmd = update_cmd()
            end)
        end)
    end
    local function check(force)
        if busy then return end
        if not force and os.time() - last < 1800 then return end       -- (a press on the card while a check is fresh asks again anyway)
        read_update()
        busy = true
        last = os.time()
        fact.aur_state = 1                                 -- checking
        local repo, aur = {}, {}
        local repo_ok, aur_ok = nil, nil
        -- The official repositories are asked whether there is a helper or not: the panel's `Install paru` is for the AUR.
        local pending = helper and 2 or 1
        local function parse(into, out)
            for line in (out or ""):gmatch("[^\n]+") do
                local name, old, new = line:match("^(%S+)%s+(%S+)%s+%->%s+(%S+)")
                if name then into[#into + 1] = { name = name, ver = new, old = old } end
            end
        end
        local function finish()
            pending = pending - 1
            if pending > 0 then return end
            busy = false
            local all = {}
            for _, r in ipairs(repo) do all[#all + 1] = r end
            for _, r in ipairs(aur) do all[#all + 1] = r end
            local shown = {}
            for i = 1, math.min(#all, 24) do shown[i] = all[i] end
            model.aur_list = shown
            fact.aur_n = #all
            -- No helper: the AUR cannot be asked, and what the repositories say is still worth showing (the panel keeps
            -- its Install paru).
            if helper == nil then
                fact.aur_state = 4
                said_state, said_n = 4, #all
                labels()
                return
            end
            -- What was not asked is not "up to date" (no network, no `checkupdates`, or a helper that failed): with
            -- nothing to show, say so instead of guessing.
            if #all == 0 and (repo_ok == false or aur_ok == false) then
                fact.aur_state = 3
                said_state = 3
                labels()
                return
            end
            fact.aur_state = 2
            said_state, said_n = 2, #all
            labels()
            -- the widget's line, kept here too for a widget that starts later (`get aur_line`)
            local line = text.aur_line
            text.aur_line = line
            run("pleamar", { "--say", "desktopsysmon", "text aur_txt " .. line }, function()
                run("pleamar", { "--say", "desktopsysmon", "fact aur_on true" }, function() end)
            end)
        end
        -- The official repositories, fresh: checkupdates ends 2 when there is nothing to update, 0 with the list, anything else
        -- when it could not ask (no network, a lock, or `pacman-contrib` missing).
        run("checkupdates", {}, function(out, code)
            if code == 0 then parse(repo, out) end
            repo_ok = code == 0 or code == 2
            finish()
        end, { errors = true })
        -- The AUR: paru exits 1 both for "nothing to update" and for an error, so what it said tells them apart (its errors come
        -- with the output: `errors = true`). Read as up to date, the first check at start, often before the network is up, said
        -- "up to date" for half an hour.
        if helper then
            run(helper, { "-Qua" }, function(out, code)
                parse(aur, out)
                local wrongly = #aur == 0 and code ~= 0 and (code ~= 1 or (out or ""):lower():find("error", 1, true))
                aur_ok = not wrongly
                finish()
            end, { errors = true })
        end
    end
    -- Which helper there is: paru, else yay (pacman itself cannot build from the AUR). Asked at the start and again by a check while
    -- there is none, so one installed later (the updater's Install paru) is found without a restart.
    local function detect(then_check)
        run("which", { "paru" }, function(_, c)
            if c == 0 then helper = "paru"; text.aur_cmd = update_cmd(); if then_check then check(true) end; return end
            run("which", { "yay" }, function(_, c2)
                if c2 == 0 then helper = "yay"; text.aur_cmd = update_cmd(); if then_check then check(true) end
                else fact.aur_state = 4; said_state, said_n = 4, 0; labels(); if then_check then check(true) end end
            end)
        end)
    end
    read_update()
    detect(true)
    every(1800000, function() check(true) end)
    on("aur_check", function() if helper then check(true) else detect(true) end end)
    -- for logic/term.luau: what to type to update (the helper found here, or the command the person keeps)
    function desk_aur_cmd() return update_cmd() end
    -- The System tab's updater (pages/systab.plm): the same update, typed into the panel's own terminal (`aurt.<monitor>`), which the
    -- scene starts on the press (`aup_run`); a fresh one is given a moment for its prompt. When it ends, whatever way, the updates are
    -- asked again.
    local function term_name()
        local i = tonumber(fact.aup_scr) or -1
        if i < 0 then i = tonumber(fact.panel_scr) or 0 end
        return "aurt." .. tostring(math.floor(i))
    end
    -- Types a line into the panel's terminal once its shell is there. A fresh one is asked for by the press (`aup_run`) and takes a moment, more
    -- under load: a fixed wait sometimes wrote before it existed, the write failed out of sight, and the panel sat at an empty prompt with
    -- `aup_busy` stuck. So it is tried every fifth of a second until it lands (bash keeps what is typed before its prompt), and given up after
    -- ten seconds, with the panel freed instead of stuck.
    local function type_into(name, typed, tries)
        tries = tries or 0
        if fact[name .. ".alive"] == 1 and pcall(sys.call, "terminal.write", name, typed .. "\r") then return end
        if tries >= 50 then fact.aup_busy = false; return end
        after(200, function() type_into(name, typed, tries + 1) end)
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
        local typed = desk_aur_cmd() .. " && pleamar --say vitreus \"emit aup_ok\" >/dev/null || pleamar --say vitreus \"emit aup_done\" >/dev/null"
        fact.aup_busy = true
        type_into(name, typed)
    end)
    -- No helper: paru's own way in, from the AUR (its prebuilt package, `paru-bin`), in a folder of its own that goes when it is done. pacman asks
    -- for the password for git and base-devel, makepkg to install it; then the AUR is asked again, which finds paru.
    on("aup_install", function()
        local name = term_name()
        -- (run by sh: the login shell it is typed into may be fish, which reads `d=$(…)` and `( … )` as mistakes)
        local typed = [[sh -c 'sudo pacman -S --needed git base-devel && d=$(mktemp -d) && git clone https://aur.archlinux.org/paru-bin.git "$d/paru-bin" && (cd "$d/paru-bin" && makepkg -si); rm -rf "$d"'; pleamar --say vitreus "emit aup_done" >/dev/null]]
        fact.aup_busy = true
        type_into(name, typed)
    end)
    --  What this module writes itself is translated with tr(), and written again when the language changes (logic/language.luau runs these).
    table.insert(lang_hooks, labels)
end
