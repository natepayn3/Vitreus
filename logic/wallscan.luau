-- bin/vitreus-wallscan: the wallpapers read by one program, a few at once on its own threads, instead of an ImageMagick started for each
-- (and a second one for its colour tags). It is started when the first picture is asked of it, kept while there are more, and let go a few
-- seconds after the last (its input is closed, and it ends).
--
--   wsc.scan(src, hex, done)   reads the picture `src`. `hex` = { path, w, h, pad } also writes its hexagon there (nil: only its colours).
--                              `done(square, whole)`: two histograms in the words ImageMagick's `histogram:info:` uses, of the picture's
--                              middle square (the picker's colours) and of the whole of it (the colour tags). `done(nil)`: it could not
--                              (not installed, a kind of picture it does not read, a broken file), and the caller asks ImageMagick.
--   wsc.wide(n)                how many to ask at once: many while the program answers, `n` (what suits ImageMagick) without it.
--
-- It hears no event and reads nothing of the shell's (see CLAUDE.md on a module's globals): everything comes in as an argument.
return function()
    local W = {}
    local id = nil                            -- the program, while it runs
    local off = false                         -- it could not be started, or ended without a word: ImageMagick does the work (tried again in a while)
    local spoke = false                       -- it has answered since it was started
    local jobs, waiting, seq = {}, 0, 0       -- what was asked and not yet answered: number -> done
    local idle = 0                            -- counts the times it had nothing left: only the last one closes it

    local function fail_all()
        local was = jobs
        jobs, waiting = {}, 0
        for _, done in pairs(was) do done(nil) end
    end

    local function heard(line)
        if type(line) ~= "string" then return end
        local n, what, rest = line:match("^(%d+)\t(%a+)\t?(.*)$")
        local done = n and jobs[tonumber(n)]
        if not done then return end
        spoke = true
        jobs[tonumber(n)] = nil
        waiting = waiting - 1
        if waiting == 0 and id then
            idle = idle + 1
            local mine, was = idle, id
            after(4000, function() if mine == idle and waiting == 0 and id == was then id = nil; pcall(write, was) end end)
        end
        if what == "ok" then
            local sq, whole = rest:match("^([^\t]*)\t([^\t]*)")
            if sq and sq ~= "" then done(sq, whole ~= "" and whole or nil) return end
        end
        done(nil)
    end

    local function start()
        if id then return true end
        if off then return false end
        spoke = false
        local mine
        local ok, got = pcall(spawn, "vitreus-wallscan", {}, heard, function()
            if id == mine then id = nil end
            -- gone with pictures still asked of it: they go to ImageMagick. One that never said a word is not installed (or does not run here).
            if not spoke and waiting > 0 then
                off = true
                after(600000, function() off = false end)
            end
            if id == nil then fail_all() end
        end, { stdin = "open" })
        if not ok or not got then
            off = true
            after(600000, function() off = false end)
            return false
        end
        id, mine = got, got
        return true
    end

    function W.scan(src, hex, done)
        -- (a tab or a line break in a name would be read as the next field: ImageMagick takes those)
        if type(src) ~= "string" or src:find("[\t\n\r]") or (hex and hex.path:find("[\t\n\r]")) or not start() then done(nil) return end
        seq = seq + 1
        local line = hex and string.format("%d\t%s\t%s\t%d\t%d\t%d\n", seq, src, hex.path, hex.w, hex.h, hex.pad) or string.format("%d\t%s\t-\n", seq, src)
        jobs[seq] = done
        waiting = waiting + 1
        idle = idle + 1
        local ok, sent = pcall(write, id, line)
        if not (ok and sent) and jobs[seq] then
            jobs[seq] = nil
            waiting = waiting - 1
            done(nil)
        end
    end

    function W.wide(n)
        return start() and 16 or n
    end

    return W
end
