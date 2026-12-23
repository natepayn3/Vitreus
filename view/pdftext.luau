-- The words of View's PDFs: choosing them with the mouse to copy them, and finding them. Nothing here is drawn: poppler's `pdftotext` says which words a
-- page has, in reading order, and the box of each, and the scene draws what this puts in `sel` (the words chosen) and `hits` (those found).
--
-- The boxes are in the page's own pixels (`iw` by `ih` in the scene: points at 96 to the inch), as the page is seen: poppler has turned and cropped it already.
-- The page shown is read each time one is (`page_shown`). The whole document is read once, the first time something is looked for, and only its words are
-- kept, so finding is at once after that. Both come from the same reading, so what is counted is what is marked.
--
-- `require("pdftext")(h, pdf)`: `h` as pdf.luau has it, `pdf` its functions.
return function(h, pdf)
    local st, say, trim = h.st, h.say, h.trim
    local UNIT = 96 / 72
    local T = {}
    local page = nil           -- the page shown: { p, words = { { t, f, x0, y0, x1, y1, line } } } (`f` as it is compared)
    local all = nil            -- the document: { path, pages = { its words as they are compared, one line }, any }
    local from, to = nil, nil  -- the words chosen: where the drag began and where it is
    local pressed = nil        -- the word under the last press
    local hits, at = {}, 0     -- what was found: { page, nth on that page }, and which one is shown
    local asked = 0            -- goes up with every thing looked for
    local reading = false
    local reads = 0            -- which reading of the document is the one waited for

    -- ── words as they are compared: small letters, without accents ──
    local FOLD = {}
    do
        local function put(plain, letters) for _, c in utf8.codes(letters) do FOLD[utf8.char(c)] = plain end end
        put("a", "àáâãäåāăąÀÁÂÃÄÅĀĂĄ") put("c", "çćĉċčÇĆĈĊČ") put("d", "ďđĎĐ") put("e", "èéêëēĕėęěÈÉÊËĒĔĖĘĚ") put("g", "ĝğġģĜĞĠĢ")
        put("h", "ĥħĤĦ") put("i", "ìíîïĩīĭįıÌÍÎÏĨĪĬĮİ") put("k", "ķĶ") put("l", "ĺļľłĹĻĽŁ") put("n", "ñńņňÑŃŅŇ") put("o", "òóôõöøōŏőÒÓÔÕÖØŌŎŐ")
        put("r", "ŕŗřŔŖŘ") put("s", "śŝşšșŚŜŞŠȘ") put("t", "ţťțŢŤȚ") put("u", "ùúûüũūŭůűųÙÚÛÜŨŪŬŮŰŲ") put("w", "ŵŴ") put("y", "ýÿŷÝŸŶ") put("z", "źżžŹŻŽ")
        put("ae", "æÆ") put("oe", "œŒ") put("ss", "ß") put("fi", "ﬁ") put("fl", "ﬂ") put("ff", "ﬀ") put("ffi", "ﬃ") put("ffl", "ﬄ")
        put("'", "‘’") put('"', "“”") put("-", "‐‑–—")
        for c = 0x391, 0x3A9 do FOLD[utf8.char(c)] = utf8.char(c + 0x20) end     -- Greek and Cyrillic have capitals too
        for c = 0x410, 0x42F do FOLD[utf8.char(c)] = utf8.char(c + 0x20) end
        for c = 0x400, 0x40F do FOLD[utf8.char(c)] = utf8.char(c + 0x50) end
    end
    local function fold(s) return (s:lower():gsub("[\xC2-\xF4][\x80-\xBF]+", FOLD)) end
    local ENT = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", ["#39"] = "'" }
    local function plain(s) return (s:gsub("&(#?%w+);", ENT)) end

    -- ── the page shown ──
    local function draw_sel()
        local rows = {}
        if page and from and to then
            local a, b = math.min(from, to), math.max(from, to)
            -- one box for each line's words
            local r
            for i = a, b do
                local w = page.words[i]
                if r and r.line == w.line then
                    r.x0 = math.min(r.x0, w.x0) r.y0 = math.min(r.y0, w.y0) r.x1 = math.max(r.x1, w.x1) r.y1 = math.max(r.y1, w.y1)
                else
                    r = { line = w.line, x0 = w.x0, y0 = w.y0, x1 = w.x1, y1 = w.y1 }
                    rows[#rows + 1] = r
                end
            end
        end
        local out = {}
        for i = 1, math.min(#rows, 256) do
            local r = rows[i]
            out[i] = { x = r.x0, y = r.y0, w = r.x1 - r.x0, h = r.y1 - r.y0 }
        end
        model.sel = out
        fact.has_sel = #out > 0
    end

    local function clear()
        if from then from, to = nil, nil draw_sel() end
    end

    -- the words found on the page shown, and the page moved to the one chosen
    local function draw_hits(go)
        local rows, cur = {}, nil
        local q = st.find or ""
        if page and q ~= "" then
            -- the page's words on one line, and where each begins
            local parts, starts, n = {}, {}, 1
            for i, w in ipairs(page.words) do parts[i] = w.f starts[i] = n n = n + #w.f + 1 end
            local line = table.concat(parts, " ")
            local pos, nth, i = 1, 0, 1
            while #rows < 256 do
                local a, b = line:find(q, pos, true)
                if not a then break end
                nth = nth + 1
                pos = b + 1
                while i < #starts and starts[i + 1] <= a do i = i + 1 end
                local now = hits[at] and hits[at][1] == page.p and hits[at][2] == nth or false
                local j, last = i, nil
                while j <= #starts and starts[j] <= b and #rows < 256 do
                    local w = page.words[j]
                    -- (part of a word: that much of its box, the letters taken as all as wide)
                    local len = math.max(#w.f, 1)
                    local fa = math.max(a - starts[j], 0) / len
                    local fb = math.min(b - starts[j] + 1, len) / len
                    local up = w.y1 - w.y0 > (w.x1 - w.x0) * 1.5 and len > 1          -- a word on its side
                    local r = up and { x0 = w.x0, x1 = w.x1, y0 = w.y0 + (w.y1 - w.y0) * fa, y1 = w.y0 + (w.y1 - w.y0) * fb }
                        or { y0 = w.y0, y1 = w.y1, x0 = w.x0 + (w.x1 - w.x0) * fa, x1 = w.x0 + (w.x1 - w.x0) * fb }
                    if last and last.line == w.line then
                        last.x = math.min(last.x, r.x0) last.y = math.min(last.y, r.y0)
                        last.w = math.max(last.x1, r.x1) - last.x last.h = math.max(last.y1, r.y1) - last.y
                        last.x1 = math.max(last.x1, r.x1) last.y1 = math.max(last.y1, r.y1)
                    else
                        last = { line = w.line, x = r.x0, y = r.y0, w = r.x1 - r.x0, h = r.y1 - r.y0, x1 = r.x1, y1 = r.y1, now = now }
                        rows[#rows + 1] = last
                        if now and not cur then cur = last end
                    end
                    j = j + 1
                end
            end
        end
        local out = {}
        for i, r in ipairs(rows) do out[i] = { x = r.x, y = r.y, w = r.w, h = r.h, now = r.now } end
        model.hits = out
        if go and cur then fact.look_x = cur.x + cur.w / 2 fact.look_y = cur.y + cur.h / 2 emit("doc_look") end
    end

    local want = false         -- the page is to be moved to the word found, once its words are known
    function T.page_shown(p, again)
        if page and page.p == p and not again then return end
        page = nil
        clear()
        from, to, pressed = nil, nil, nil
        fact.over_text = false
        draw_hits(false)
        local path = pdf.path()
        local script = 'f=$1; p=$2; pw=$3; set -- -f "$p" -l "$p" -bbox-layout -cropbox; [ -n "$pw" ] && set -- "$@" -upw "$pw"; '
            .. "pdftotext \"$@\" \"$f\" - 2> /dev/null | sed -n 's/^ *<word xMin=\"\\([^\"]*\\)\" yMin=\"\\([^\"]*\\)\" xMax=\"\\([^\"]*\\)\" yMax=\"\\([^\"]*\\)\">\\(.*\\)<\\/word>$/\\1 \\2 \\3 \\4 \\5/p; s/^ *<line .*/<l>/p'"
        run("sh", { "-c", script, "sh", path, tostring(p), pdf.password() }, function(out)
            if pdf.path() ~= path or pdf.shown() ~= p then return end
            local words, line = {}, 0
            for l in (out or ""):gmatch("[^\n]+") do
                if l == "<l>" then line = line + 1
                else
                    local a, b, c, d, t = l:match("^(%S+) (%S+) (%S+) (%S+) (.+)$")
                    a, b, c, d = tonumber(a), tonumber(b), tonumber(c), tonumber(d)
                    if a and b and c and d then
                        t = plain(t)
                        words[#words + 1] = { t = t, f = fold(t), x0 = a * UNIT, y0 = b * UNIT, x1 = c * UNIT, y1 = d * UNIT, line = line }
                    end
                end
            end
            page = { p = p, words = words }
            draw_hits(want)
            want = false
        end)
    end

    function T.closed()
        page, all, from, to, pressed, hits, at = nil, nil, nil, nil, nil, {}, 0
        asked = asked + 1
        reading = false
        model.sel = {}
        model.hits = {}
        fact.has_sel = false
        fact.over_text = false
        fact.finding = false
        fact.find_n = 0
        fact.find_i = 0
        fact.find_state = 0
        st.find = ""
    end

    -- ── choosing words ──
    -- the word at a place of the page: the one there, or (`near`) the nearest, a line's own before another's
    local function word_at(x, y, near)
        if not page then return nil end
        local best, how = nil, near and math.huge or 1
        for i, w in ipairs(page.words) do
            local gap = (w.y1 - w.y0) * 0.35                -- (the room between two words, and a little over and under them)
            local dx = math.max(w.x0 - x, x - w.x1, 0)
            local dy = math.max(w.y0 - y, y - w.y1, 0)
            if near then
                local d = dx * dx + 9 * dy * dy
                if d < how then best, how = i, d end
            elseif dy <= gap * 0.4 and dx <= gap and dx / math.max(gap, 0.1) < how then
                best, how = i, dx / math.max(gap, 0.1)
            end
        end
        return best
    end
    local function xy(p) return tonumber(p.x) or 0, tonumber(p.y) or 0 end

    on("doc_over", function(p) fact.over_text = word_at(xy(p)) ~= nil end)
    on("doc_press", function(p)
        clear()
        pressed = word_at(xy(p))
        fact.selecting = pressed ~= nil
    end)
    on("doc_drag", function(p)
        if not pressed or not page then return end
        local i = word_at(p.x, p.y, true)
        if i and (from ~= pressed or to ~= i) then from, to = pressed, i draw_sel() end
    end)
    -- two clicks on a word choose it (view.luau asks before it zooms)
    function T.double()
        if not pressed or not page then return false end
        from, to = pressed, pressed
        draw_sel()
        return true
    end
    on("doc_all", function()
        if not page then return end
        if #page.words == 0 then say("This page has no text to copy") return end
        from, to = 1, #page.words
        draw_sel()
    end)
    on("sel_clear", clear)

    -- the boxes of the words chosen, which are then let go (they become a mark: pdfmark.luau)
    function T.take()
        local rows = {}
        for i, r in ipairs(model.sel) do rows[i] = { x = r.x, y = r.y, w = r.w, h = r.h } end
        clear()
        return rows
    end

    -- the words chosen, as they are read: a space between two, a line's end where one ends
    function T.copy()
        if not page or not from then return false end
        local out, line = {}, nil
        for i = math.min(from, to), math.max(from, to) do
            local w = page.words[i]
            if line then out[#out + 1] = w.line == line and " " or "\n" end
            out[#out + 1] = w.t
            line = w.line
        end
        run("wl-copy", { "--type", "text/plain;charset=utf-8" }, function(_, code)
            if code == 0 then say("Text copied") else say("The text could not be copied") end
        end, { input = table.concat(out), output = false })
        return true
    end

    -- ── finding ──
    local function show_hit()
        fact.find_i = at
        local hit = hits[at]
        if not hit then draw_hits(false) return end
        if page and page.p == hit[1] and pdf.shown() == hit[1] then draw_hits(true)
        else want = true pdf.go(hit[1]) end
    end

    local function look()
        asked = asked + 1
        local q = fold(trim(text.find_in or "")):gsub("%s+", " ")
        st.find = q
        hits, at = {}, 0
        if q == "" or not all then
            fact.find_n = 0
            fact.find_i = 0
            fact.find_state = 0
            draw_hits(false)
            return
        end
        local here = pdf.shown() or 1
        for p, line in ipairs(all.pages) do
            local pos, nth = 1, 0
            while #hits < 9999 do
                local a, b = line:find(q, pos, true)
                if not a then break end
                nth = nth + 1
                hits[#hits + 1] = { p, nth }
                if at == 0 and p >= here then at = #hits end
                pos = b + 1
            end
        end
        if at == 0 and #hits > 0 then at = 1 end
        fact.find_n = #hits
        fact.find_state = not all.any and 2 or (#hits == 0 and 3 or 0)
        show_hit()
    end

    -- the whole document's words, the first time
    local function read()
        local path = pdf.path()
        if not path or reading then return end
        if all then look() return end
        reading = true
        fact.find_state = 1
        local script = 'f=$1; pw=$2; set -- -bbox-layout -cropbox; [ -n "$pw" ] && set -- "$@" -upw "$pw"; '
            .. "nice pdftotext \"$@\" \"$f\" - 2> /dev/null | sed -n 's/^ *<word [^>]*>\\(.*\\)<\\/word>$/\\1/p; s/^ *<page .*/<p>/p'"
        reads = reads + 1
        local mine = reads
        run("sh", { "-c", script, "sh", path, pdf.password() }, function(out)
            if mine ~= reads or pdf.path() ~= path or not reading then return end
            reading = false
            local pages, any = {}, false
            local words
            for l in (out or ""):gmatch("[^\n]+") do
                if l == "<p>" then
                    if words then pages[#pages + 1] = table.concat(words, " ") end
                    words = {}
                elseif words then
                    words[#words + 1] = fold(plain(l))
                    any = true
                end
            end
            if words then pages[#pages + 1] = table.concat(words, " ") end
            all = { path = path, pages = pages, any = any }
            fact.find_state = 0
            look()
            if not any then fact.find_state = 2 end
        end)
    end

    local typed = 0
    on("text:find_in", function()
        if not fact.finding then return end
        typed = typed + 1
        local mine = typed
        after(180, function() if typed == mine and fact.finding then read() end end)
    end)
    on("fact:finding", function(open)
        if open then
            if pdf.path() then read() end
        else
            st.find = ""
            hits, at = {}, 0
            fact.find_n = 0
            fact.find_i = 0
            draw_hits(false)
        end
    end)
    on("find_step", function(d)
        d = tonumber(d) or 1
        if #hits == 0 then return end
        at = (at - 1 + d) % #hits + 1
        show_hit()
    end)

    pdf.hook(T)
    return T
end
