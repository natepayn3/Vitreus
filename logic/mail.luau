-- Settings > Notifications > Mail: the accounts bin/vitreus-mail watches (new mail comes in as notifications, in the dashboard's
-- Notifications tab), listed with a Remove pill each, and a row to add one: the address, its password (an app password for Gmail, iCloud
-- and Yahoo) and Add. The password is read out of its field and emptied at once, and handed to `vitreus-mail add --stdin` on its input
-- only (never its arguments, which other users can see); the program logs in, keeps it in the keyring (or a file only its owner reads)
-- and switches its service on. It answers one line, `ok <label>` or `error <why>`, which is shown under the row.
-- Where vitreus-mail is not built (install.sh builds it with cargo; Rust came in after the install, say), Add is Build it: the same
-- `install.sh --refresh` an update runs, without sudo or questions, and then the section looks again.
return function(with_dirs)
    local busy = false
    local have = false
    local emails = {}       -- the rows as they are shown, by address: what Remove on a row means, whatever the list has become since
    local turn = 0          -- which add is being waited for (one that never answers is given up on)

    local function status(words, err)
        text.mail_status = words or ""
        fact.mail_st = (words or "") ~= ""
        fact.mail_err = err == true
    end

    local function refresh(after)
        if not have then emails = {}; model.mail_accts = {}; fact.mail_n = 0; if after then after() end; return end
        run("vitreus-mail", { "list", "--json" }, function(out, code)
            local ok, list = pcall(json.decode, out or "")
            local rows, shown = {}, {}
            if code == 0 and ok and type(list) == "table" then
                for _, a in ipairs(list) do
                    if #rows >= 6 then break end
                    rows[#rows + 1] = { email = tostring(a.email or ""), info = tostring(a.label or "") .. "  ·  " .. tostring(a.host or "") }
                    shown[#rows] = tostring(a.email or "")
                end
            end
            emails = shown
            model.mail_accts = rows
            fact.mail_n = #rows
            if after then after() end
        end)
    end

    -- Is the program there? install.sh builds it only where cargo is; without it, what to do is said, and Build it does the rest.
    local function look(after_build)
        run("which", { "vitreus-mail" }, function(out, code)
            have = code == 0 and (out or "") ~= ""
            fact.mail_have = have
            if have then
                if after_build then status(tr("Built. Add an account above"), false) end
            else
                run("which", { "cargo" }, function(cout, ccode)
                    if ccode == 0 and (cout or "") ~= "" then
                        status(after_build and tr("It did not build: install.sh's log says why (~/.local/state/vitreus/install.log)") or tr("Mail needs vitreus-mail, which is not built yet: press Build it"), true)
                    else
                        status(tr("Mail needs Rust to build vitreus-mail: sudo pacman -S rust (or sudo apt install cargo), then Build it"), true)
                    end
                end)
            end
            refresh()
        end)
    end
    look(false)

    on("mail_build", function()
        if busy or have then return end
        busy = true
        fact.mail_busy = true
        status(tr("Building vitreus-mail: a minute or two the first time…"), false)
        with_dirs(function(d)
            run("setsid", { "-w", "sh", d.conf .. "/install.sh", "--refresh" }, function()
                busy = false
                fact.mail_busy = false
                look(true)
            end)
        end)
    end)

    on("mail_add", function()
        if busy or not have then return end
        local email = ((text.mail_email or ""):gsub("^%s+", ""):gsub("%s+$", ""))
        local pass = text.mail_pass or ""
        text.mail_pass = ""
        if email == "" or not email:find("@", 1, true) then status(tr("Type the email address first"), true); return end
        if pass == "" then status(tr("Type its password first (an app password for Gmail, iCloud and Yahoo)"), true); return end
        busy = true
        fact.mail_busy = true
        turn = turn + 1
        local mine = turn
        status("Checking " .. email .. "…", false)
        -- vitreus-mail gives up by itself after 90 s (a server that does not answer); should even that not come back, Add is not left
        -- greyed for good.
        after(100000, function()
            if turn ~= mine or not busy then return end
            turn = turn + 1
            busy = false
            fact.mail_busy = false
            status(tr("The mail server did not answer: try again"), true)
        end)
        run("vitreus-mail", { "add", "--stdin", email }, function(out, code)
            if turn ~= mine then refresh(); return end
            turn = turn + 1
            busy = false
            fact.mail_busy = false
            local last = ""
            for l in (out or ""):gmatch("[^\n]+") do last = l end
            if code == 0 and last:sub(1, 3) == "ok " then
                text.mail_email = ""
                status("Added. New mail from " .. email .. " comes in as notifications", false)
            else
                local why = last:match("^error (.*)$") or tr("It did not work (vitreus-mail add from a terminal says more)")
                status(why, true)
            end
            refresh()
        end, { input = pass .. "\n" })
    end)

    -- Remove on a row: the address that row shows (not whatever is at that place in the list by now), one at a time, and the rows are
    -- read again before the next press counts.
    on("mail_remove", function(i)
        if busy then return end
        local email = emails[math.floor((tonumber(i) or -1) + 0.5) + 1]
        if not email or email == "" then return end
        busy = true
        fact.mail_busy = true
        run("vitreus-mail", { "remove", email }, function(_, code)
            status(code == 0 and ("Removed " .. email) or ("Could not remove " .. email), code ~= 0)
            refresh(function()
                busy = false
                fact.mail_busy = false
            end)
        end)
    end)

    -- Coming to the page shows the list as it is now (an account added from a terminal included).
    -- (`ui_gen`, vitreus.plm: the panel or the page changed, whoever changed it; `fact:set_page` is not told of a page the logic opened, nor of Settings opened again on the same page)
    on("fact:ui_gen", function() if fact.panel == "settings" and fact.set_page == "pg_nt" and not busy then refresh() end end)
end
