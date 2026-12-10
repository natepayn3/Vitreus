-- Wallhaven in the wallpaper gallery (Settings > Wallpaper): the pill beside the gallery's title switches its source from the folder to wallhaven.cc. With Wallhaven on, the grid
-- shows sixteen results of the search (thumbnails fetched into the cache), the arrows page through them sixteen at a time, and a pick downloads the full picture into the wallpaper
-- folder and sets it. bin/vitreus-wallhaven does the network (`--list` for a window of the results, `--one` for a picture). Which purities to ask for (SFW, sketchy, NSFW) and the API key
-- are kept in wallhaven.json in the data folder (mode 600); the key reaches the script by that file's path, never on a command line. NSFW needs a key (Wallhaven's rule).
-- The Wallhaven card under the gallery draws the three rating switches, the username and key fields (the key auto-saves once a whole one is pasted; Enter saves
-- either), and Sync: `--sync` downloads every picture of the account's collections that the wallpaper folder lacks, its lines streamed as progress.
-- vitreus.luau's gallery handlers ask `wh_hook` first: while this is on, the pager, the arrows and the picks are this file's.
-- The pill's third option is Bing: its picture of the day, the last sixteen (`--bing`), in the same grid; a pick downloads the largest (`--bing-one`) into the
-- wallpaper folder and sets it. No account, no search, one page; asked for again after an hour.
return function(with_dirs, reload, apply, refresh_local)
    local W = { sfw = true, sketchy = false, nsfw = false, key = "", user = "" }
    local DIR, CACHE, FOLDER
    local live, page, pages, results, token, busy = false, 0, 1, {}, 0, false
    local src = 0                         -- the gallery's source: 0 the folder, 1 Wallhaven, 2 Bing (`live`: not the folder)
    local B = { rows = nil, at = 0 }      -- Bing's sixteen, and when they were asked for
    local SORTS = { { "toplist", "Top" }, { "date_added", "New" }, { "views", "Views" }, { "favorites", "Faves" }, { "random", "Random" }, { "relevance", "Match" } }
    local sort = 1
    local syncing, note_n = false, 0
    local function say(s) text.wh_status = s end
    local function idle_line()
        return (W.key == "" or W.user == "") and tr("Needs your username and API key") or tr("Download everything in your collections")
    end
    local function note(s)                -- a word on the card's sync line, for four seconds (not while a sync is talking there)
        if syncing then return end
        note_n = note_n + 1
        local mine = note_n
        text.wh_sync_t = s
        after(4000, function() if note_n == mine and not syncing then text.wh_sync_t = idle_line() end end)
    end

    local function purity() return (W.sfw and "1" or "0") .. (W.sketchy and "1" or "0") .. (W.nsfw and "1" or "0") end
    local function show_page()
        local rows = {}
        for i, r in ipairs(results) do rows[i] = { thumb = r.thumb } end
        model.wps = rows
        fact.wp_sel = -1
        text.wp_pager = string.format("%d / %d", page + 1, pages)
    end
    local function show_keys()
        fact.wh_sfw, fact.wh_sk, fact.wh_nsfw = W.sfw, W.sketchy, W.nsfw
        fact.wh_key = W.key ~= ""
        text.wh_keyinfo = W.key ~= "" and tr("Key saved") or tr("No key")
        text.wh_key_ph = W.key ~= "" and tr("Saved · paste a new one to replace it") or tr("Paste your API key (wallhaven.cc › Settings › Account)")
        if not syncing then text.wh_sync_t = idle_line() end
        text.wh_sort_t = SORTS[sort][2]
        fact.wh_sort_i = sort - 1
    end
    local function save()
        pcall(sys.call, "files.write", "wallhaven.json", W)
        if DIR then run("chmod", { "600", DIR .. "/wallhaven.json" }, function() end) end
    end

    local function search(p)
        if not DIR or not CACHE then return end
        if W.nsfw and W.key == "" then results = {}; show_page(); say(tr("NSFW needs an API key: set it below (wallhaven.cc > Account)")); return end
        local q = (text.wh_q or ""):gsub("^%s+", ""):gsub("%s+$", "")
        local s = SORTS[sort][1]
        if s == "relevance" and q == "" then s = "toplist" end
        token = token + 1
        local mine = token
        busy = true
        model.wps = {}                    -- (the grid empties at once: the folder's pictures would hide the note, and look like nothing happened)
        fact.wp_sel = -1
        local dots = 0
        local function tick()             -- "Searching" with dots that come and go, while the search and the thumbnails are on their way
            if mine ~= token or not busy then return end
            say("Searching" .. string.rep(".", dots % 4))
            dots = dots + 1
            after(350, tick)
        end
        tick()
        run("vitreus-wallhaven", { "--list", "--offset", tostring(p * 16), "--count", "16", "--thumbs", CACHE, "--sort", s, "--range", "1y",
            "--purity", purity(), "--config", DIR .. "/wallhaven.json", "--", q }, function(out, code)
            if mine ~= token then return end
            busy = false
            if code ~= 0 then results = {}; page = 0; pages = 1; show_page(); say(tr("Could not reach Wallhaven: check the network and the key")); return end
            local rows = {}
            for line in (out or ""):gmatch("[^\n]+") do
                local id, thumb, res = line:match("^R\t([^\t]+)\t([^\t]+)\t?(.*)$")
                if id then rows[#rows + 1] = { id = id, thumb = thumb, res = res }
                else
                    local n = line:match("^META\t(%d+)")
                    if n then pages = math.min(tonumber(n), 40) end
                end
            end
            results, page = rows, p
            show_page()
            if #rows == 0 then say(tr("Nothing found")) end
        end)
    end

    local function leave_busy_note(msg)
        local keep = text.wp_pager
        text.wp_pager = msg
        after(2500, function() if live then text.wp_pager = string.format("%d / %d", page + 1, pages) end end)
    end

    local function bing_load()
        if not CACHE then return end
        if B.rows and os.time() - B.at < 3600 then results, page, pages = B.rows, 0, 1; show_page(); return end
        token = token + 1
        local mine = token
        busy = true
        model.wps = {}
        fact.wp_sel = -1
        say(tr("Asking Bing…"))
        run("vitreus-wallhaven", { "--bing", "--thumbs", CACHE }, function(out, code)
            if mine ~= token then return end
            busy = false
            local rows = {}
            for line in (out or ""):gmatch("[^\n]+") do
                local id, thumb, res = line:match("^R\t([^\t]+)\t([^\t]+)\t?(.*)$")
                if id then rows[#rows + 1] = { id = id, thumb = thumb, res = res } end
            end
            results, page, pages = rows, 0, 1
            if code == 0 and #rows > 0 then B.rows, B.at = rows, os.time() end
            show_page()
            if #rows == 0 then say(tr("Could not reach Bing: check the network")) end
        end)
    end

    on("wp_src_set", function(i)
        i = math.floor((tonumber(i) or 0) + 0.5)
        if i == src or i < 0 or i > 2 then return end
        token = token + 1                 -- (an answer still on its way is for the source that was left)
        busy = false
        src = i
        live = i ~= 0
        fact.wp_src = i
        results = {}
        if i == 0 then refresh_local()
        elseif i == 1 then search(0)
        else bing_load() end
    end)
    on("wh_search", function() if src == 1 then search(0) end end)
    on("wh_sort_set", function(i)
        i = math.floor((tonumber(i) or 0) + 0.5) + 1
        if not SORTS[i] or i == sort then return end
        sort = i
        show_keys()
        if src == 1 then search(0) end
    end)

    wh_hook.active = function() return live end
    wh_hook.next = function() if src == 1 and not busy then search((page + 1) % pages) end end
    wh_hook.prev = function() if src == 1 and not busy then search((page - 1) % pages) end end
    wh_hook.pick = function(i)
        local r = results[i + 1]
        if not r or not FOLDER or FOLDER == "" then return end
        text.wp_pager = tr("Downloading…")
        local args = src == 2 and { "--bing-one", r.id, "--dir", FOLDER } or { "--one", r.id, "--dir", FOLDER, "--config", DIR .. "/wallhaven.json" }
        run("vitreus-wallhaven", args, function(out, code)
            local path = (out or ""):match("[^\n]+")
            if code ~= 0 or not path then leave_busy_note(tr("Download failed")); return end
            reload()
            apply(path)
            text.wp_pager = string.format("%d / %d", page + 1, pages)
        end)
    end

    on("wh_toggle", function(which)
        local k = ({ [0] = "sfw", [1] = "sketchy", [2] = "nsfw" })[math.floor((tonumber(which) or 0) + 0.5)]
        if not k then return end
        if k == "nsfw" and not W.nsfw and W.key == "" then note(tr("NSFW needs your API key first")); show_keys(); return end
        W[k] = not W[k]
        if not (W.sfw or W.sketchy or W.nsfw) then W.sfw = true end        -- (one of them stays on)
        say("")
        show_keys(); save()
        if src == 1 then search(0) end
    end)

    local function take_key(quiet)        -- what is in the key field, if it looks like a key: saved, and the field emptied (an empty field changes nothing)
        local k = (text.wh_key_in or ""):gsub("%s+", "")
        if k == "" then return end
        if k:match("^[%w]+$") and #k >= 16 and #k <= 64 then
            W.key = k; text.wh_key_in = ""
            show_keys(); save(); note(tr("Key saved"))
        elseif not quiet then note(tr("That does not look like an API key")) end
    end
    local function take_user()
        local u = (text.wh_user_in or ""):gsub("%s+", "")
        if u == W.user or (u ~= "" and not u:match("^[%w_.-]+$")) then return end
        W.user = u
        show_keys(); save()
    end
    on("wh_savekey", function() take_key(false) end)
    on("wh_saveuser", function() take_user(); if W.user ~= "" then note(tr("Username saved")) end end)
    local key_typed, user_typed = 0, 0
    on("text:wh_key_in", function(v)           -- a pasted key (Wallhaven's are 32 letters and digits) is kept at once
        key_typed = key_typed + 1
        local mine = key_typed
        if (v or ""):gsub("%s+", ""):match("^%w+$") and #((v or ""):gsub("%s+", "")) == 32 then
            after(300, function() if key_typed == mine then take_key(true) end end)
        end
    end)
    on("text:wh_user_in", function()
        user_typed = user_typed + 1
        local mine = user_typed
        after(800, function() if user_typed == mine then take_user() end end)
    end)

    on("wh_sync", function()
        if syncing or not DIR then return end
        take_user(); take_key(true)
        if W.user == "" or W.key == "" then note(tr("Needs your username and API key")); return end
        if not FOLDER or FOLDER == "" then note(tr("No wallpaper folder yet")); return end
        syncing = true
        fact.wh_syncing, fact.wh_sync_p = true, 0
        text.wh_sync_btn = "0 %"
        text.wh_sync_t = tr("Starting…")
        local got_new, summary = 0, nil
        spawn("vitreus-wallhaven", { "--sync", W.user, "--dir", FOLDER, "--config", DIR .. "/wallhaven.json" }, function(line)
            local tag, a, b, c = line:match("^(%u)\t([^\t]*)\t?([^\t]*)\t?([^\t]*)$")
            if tag == "S" then text.wh_sync_t = a
            elseif tag == "P" then
                local done, total = tonumber(a) or 0, tonumber(b) or 0
                local p = total > 0 and done / total or 1
                fact.wh_sync_p = p
                text.wh_sync_btn = string.format("%d %%", math.floor(p * 100))
                text.wh_sync_t = string.format("Downloading · %d of %d", done, total)
            elseif tag == "D" then
                got_new = tonumber(a) or 0
                local total, failed = tonumber(b) or 0, tonumber(c) or 0
                summary = got_new == 0 and string.format("Up to date · %d pictures", total)
                    or string.format("%d new · %d in your collections", got_new, total)
                if failed > 0 then summary = summary .. string.format(" · %d failed", failed) end
            end
        end, function(_, code)
            syncing = false
            fact.wh_syncing, fact.wh_sync_p = false, 0
            text.wh_sync_btn = tr("Sync")
            if summary then text.wh_sync_t = summary
            elseif code ~= 0 and (text.wh_sync_t == tr("Starting…") or (text.wh_sync_t or ""):match("…$")) then text.wh_sync_t = tr("Sync failed") end
            if got_new > 0 then reload() end
        end)
    end)

    with_dirs(function(d)
        DIR = d.data
        CACHE = d.cache .. "/wallhaven"
        local ok, saved = pcall(sys.ask, "files.read", "wallhaven.json", "json")
        if ok and type(saved) == "table" then
            W.sfw, W.sketchy, W.nsfw = saved.sfw ~= false, saved.sketchy == true, saved.nsfw == true
            if type(saved.key) == "string" then W.key = saved.key end
            if type(saved.user) == "string" then W.user = saved.user end
        end
        text.wh_user_in = W.user
        show_keys()
        --  What this module writes itself is translated with tr(), and written again when the language changes (logic/language.luau runs these).
        table.insert(lang_hooks, show_keys)
        -- (the wallpaper folder: wpv.dir, set by the gallery once it has found it)
        every(2000, function() FOLDER = (text.wp_dirpath or "") end)
        FOLDER = text.wp_dirpath or ""
    end)
end
