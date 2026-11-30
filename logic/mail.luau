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

    local function status(words, err)
        text.mail_status = words or ""
        fact.mail_st = (words or "") ~= ""
        fact.mail_err = err == true
    end

    local function refresh()
        if not have then model.mail_accts = {}; fact.mail_n = 0; return end
        run("vitreus-mail", { "list", "--json" }, function(out, code)
            local ok, list = pcall(json.decode, out or "")
            local rows = {}
            if code == 0 and ok and type(list) == "table" then
                for _, a in ipairs(list) do
                    if #rows >= 6 then break end
                    rows[#rows + 1] = { email = tostring(a.email or ""), info = tostring(a.label or "") .. "  ·  " .. tostring(a.host or "") }
                end
            end
            model.mail_accts = rows
            fact.mail_n = #rows
        end)
    end

    -- Is the program there? install.sh builds it only where cargo is; without it, what to do is said, and Build it does the rest.
    local function look(after_build)
        run("which", { "vitreus-mail" }, function(out, code)
            have = code == 0 and (out or "") ~= ""
            fact.mail_have = have
            if have then
                if after_build then status("Built. Add an account above", false) end
            else
                run("which", { "cargo" }, function(cout, ccode)
                    if ccode == 0 and (cout or "") ~= "" then
                        status(after_build and "It did not build: install.sh's log says why (~/.local/state/vitreus/install.log)" or "Mail needs vitreus-mail, which is not built yet: press Build it", true)
                    else
                        status("Mail needs Rust to build vitreus-mail: sudo pacman -S rust (or sudo apt install cargo), then Build it", true)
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
        status("Building vitreus-mail: a minute or two the first time…", false)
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
        if email == "" or not email:find("@", 1, true) then status("Type the email address first", true); return end
        if pass == "" then status("Type its password first (an app password for Gmail, iCloud and Yahoo)", true); return end
        busy = true
        fact.mail_busy = true
        status("Checking " .. email .. "…", false)
        run("vitreus-mail", { "add", "--stdin", email }, function(out, code)
            busy = false
            fact.mail_busy = false
            local last = ""
            for l in (out or ""):gmatch("[^\n]+") do last = l end
            if code == 0 and last:sub(1, 3) == "ok " then
                text.mail_email = ""
                status("Added. New mail from " .. email .. " comes in as notifications", false)
            else
                local why = last:match("^error (.*)$") or "It did not work (vitreus-mail add from a terminal says more)"
                status(why, true)
            end
            refresh()
        end, { input = pass .. "\n" })
    end)

    on("mail_remove", function(i)
        if busy then return end
        i = math.floor((tonumber(i) or -1) + 0.5)
        run("vitreus-mail", { "list", "--json" }, function(out)
            local ok, list = pcall(json.decode, out or "")
            local a = ok and type(list) == "table" and list[i + 1]
            if not a then return end
            run("vitreus-mail", { "remove", tostring(a.email) }, function(_, code)
                status(code == 0 and ("Removed " .. tostring(a.email)) or ("Could not remove " .. tostring(a.email)), code ~= 0)
                refresh()
            end)
        end)
    end)

    -- Coming to the page shows the list as it is now (an account added from a terminal included).
    on("fact:set_page", function(v) if v == "pg_nt" then refresh() end end)
end
