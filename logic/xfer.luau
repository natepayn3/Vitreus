-- What is on its way, in the status panel under the Island's title (pages/busy_card.plm, above the busy windows): downloads and the system's updates.
-- `bin/vitreus-xfer` watches the downloads folder, pacman (whoever started it: a terminal, paru, yay, the AUR panel) and makepkg, and prints a line of
-- JSON whenever what it shows changes; each line becomes the `xfer` model's rows, in words: `a` the name, `src` the website it comes from, `c` a word for where it is (45%, Paused, Done…),
-- `b` the detail under it, `p` how far (-1: nobody can say, the bar runs instead), `st` 0 going, 1 waiting, 2 done, 3 failed, `k` 0 download, 1 update.
-- A press (`xfer_go`): a finished download is shown in Files (its folder, the file chosen), one under way shows its folder, an update brings the terminal it runs in forward.
return function()
    local acts = {}
    local proc = nil
    local function size(n)
        n = tonumber(n) or 0
        if n >= 1e9 then return string.format("%.1f GB", n / 1e9) end
        if n >= 1e7 then return string.format("%d MB", math.floor(n / 1e6 + 0.5)) end
        if n >= 1e6 then return string.format("%.1f MB", n / 1e6) end
        return string.format("%d KB", math.floor(n / 1e3 + 0.5))
    end
    local function eta(s)                                    -- 40 s, 3 min, 1 h 12 min
        s = math.max(1, math.floor(s + 0.5))
        if s < 60 then return s .. " s" end
        if s < 3600 then return math.floor(s / 60 + 0.5) .. " min" end
        return math.floor(s / 3600) .. " h " .. math.floor(s % 3600 / 60) .. " min"
    end
    local function pair(a, b)                                -- 46 / 182 MB (one unit when both have it)
        local x, y = size(a), size(b)
        local ua, ub = x:match(" (%a+)$"), y:match(" (%a+)$")
        if ua == ub then return x:gsub(" %a+$", "") .. " / " .. y end
        return x .. " / " .. y
    end
    local function pct(p) return math.floor(p * 100) .. "%" end
    local function download(r)
        local got, total, rate = tonumber(r.got) or 0, tonumber(r.total) or 0, tonumber(r.rate) or 0
        local row = { a = tostring(r.name or ""), b = "", c = "", src = tostring(r.src or ""), p = -1, st = 0, k = 0 }
        if r.state == "done" then
            row.c, row.b, row.p, row.st = "Done", size(got), 1, 2
        elseif r.state == "failed" then
            row.c, row.b, row.p, row.st = "Stopped", "Cancelled or failed", total > 0 and got / total or 0, 3
        elseif total > 0 then
            row.p = math.min(1, got / total)
            row.c = pct(row.p)
            if r.state == "paused" then
                row.st, row.c, row.b = 1, "Paused", pair(got, total)
            elseif rate > 0 then
                row.b = pair(got, total) .. " · " .. eta((total - got) / rate)
            else
                row.b = pair(got, total)
            end
        else
            if r.state == "paused" then row.st, row.c = 1, "Paused" else row.c = rate > 0 and (size(rate) .. "/s") or "" end
            row.b = size(got)
        end
        return row, { path = r.path, done = r.state == "done" }
    end
    local function update(r)
        local n, of = tonumber(r.n) or 0, tonumber(r.of) or 0
        local got, total, rate = tonumber(r.got) or 0, tonumber(r.total) or 0, tonumber(r.rate) or 0
        local pkg = tostring(r.pkg or "")
        local row = { a = "", b = "", c = "", src = "", p = -1, st = 0, k = 1 }
        local stage = tostring(r.stage or "")
        if r.state == "done" then
            row.a = (stage == "upgrade" and "System updated") or (stage == "remove" and "Packages removed") or "Packages installed"
            row.p, row.st = 1, 2
            row.b = n == 1 and (pkg ~= "" and pkg or "1 package") or (n .. " packages")
            if r.note == "reboot" then row.c, row.b = "Restart", "New kernel: restart to use it" else row.c = "Done" end
        elseif r.state == "failed" then
            row.a, row.c, row.st, row.p = "Update failed", "Failed", 3, of > 0 and n / of or 0
            row.b = tostring(r.note or "") ~= "" and tostring(r.note) or "See its terminal"
        else
            if stage == "download" then
                row.a = "Downloading updates"
                if total > 0 then
                    row.p = math.min(1, got / total)
                    row.c = pct(row.p)
                    row.b = pair(got, total) .. (rate > 0 and (" · " .. size(rate) .. "/s") or "")
                end
            elseif stage == "install" or stage == "remove" then
                local verb = stage == "remove" and "Removing" or "Updating"
                row.a = pkg ~= "" and (verb .. " " .. pkg) or (verb .. " packages")
                if of > 0 then
                    row.p = math.min(1, n / of)
                    row.c = pct(row.p)
                    row.b = n .. " of " .. of .. " packages"
                else
                    row.b = n .. " done"
                end
            elseif stage == "hooks" then
                row.a, row.b = "Finishing up", n > 0 and (n .. " packages") or "Running hooks"
            elseif stage == "build" then
                row.a, row.b = pkg ~= "" and ("Building " .. pkg) or "Building a package", "From the AUR"
            else
                row.a, row.b = "Updating", "Reading the package lists"
            end
            if r.state == "password" then
                row.st, row.c, row.b = 1, "Password", "Waiting for your password"
            elseif r.state == "ask" then
                row.st, row.c, row.b = 1, "Answer", "Waiting for your answer"
            end
        end
        return row, { addr = tostring(r.addr or "") }
    end
    local function on_line(line)
        local ok, d = pcall(json.decode, line)
        if not ok or type(d) ~= "table" or type(d.rows) ~= "table" then return end
        local rows = {}
        acts = {}
        for _, r in ipairs(d.rows) do
            if #rows >= 4 then break end
            local row, act
            if r.kind == "up" then row, act = update(r) else row, act = download(r) end
            rows[#rows + 1] = row
            acts[#rows] = act
        end
        model.xfer = rows
    end
    local function start()
        local mine
        mine = spawn("vitreus-xfer", {}, function(line) if proc == mine then on_line(line) end end, function()
            if proc ~= mine then return end
            proc = nil
            model.xfer = {}
            after(15000, start)                              -- it ended (it should not): once more, later
        end)
        proc = mine
    end
    start()
    on("xfer_go", function(i)
        local a = acts[math.floor((tonumber(i) or -1) + 0.5) + 1]
        if not a then return end
        if a.addr and a.addr:match("^0x%x+$") then
            run("hyprctl", { "dispatch", 'hl.dsp.focus({ window = "address:' .. a.addr .. '" })' }, function() end)
        elseif a.path and a.path ~= "" then
            -- Shown in Files, not opened: finished, its folder with the file chosen in it; under way, the folder it is coming into. (Not `gio open`:
            -- that hands the file to whatever opens its kind, and an ISO went to the video player.)
            local p = a.done and a.path or (a.path:match("^(.*)/[^/]*$") or a.path)
            spawn('PATH="$HOME/.local/bin:$PATH" vitreus-files ' .. "'" .. p:gsub("'", "'\\''") .. "'")
        end
    end)
end
