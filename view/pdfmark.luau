-- Marking up View's PDFs: a highlighter, a line under or through words, a pen (to draw or to sign), typed text, notes. Nothing here is drawn and the document
-- opened is never written: the marks are a list, `mark.py` puts them all into a copy in View's runtime folder, and that copy's pages are the ones shown
-- (pdf.luau's `marked`). So a mark looks here as it will anywhere, and taking the last one back is making the copy again without it.
--
-- The marks are kept in ~/.local/share/pleamar/vitreus/view-marks until they are saved, a file a document, so closing View (or losing it) loses none:
-- they are there when the document is opened again. (Not those of a locked document: what was written on it would lie there unlocked.)
-- Saving writes `NAME marked.pdf` beside the document, as annotations any reader shows, and opens it.
--
-- `require("pdfmark")(h, pdf, words)`: `h` as pdf.luau has it, and what `pdf` and `words` hand back.
return function(h, pdf, words)
    local st, say, trim = h.st, h.say, h.trim
    local UNIT = 96 / 72                     -- the scene's pixels of a page, by its points
    local M = {}
    local WORDS = { [0] = "highlight", "underline", "strike" }
    local COLORS = { [0] = "#ffd84d", "#8fe08a", "#4a90e2", "#e0483e", "#1c1c1c" }      -- (the scene draws the same ones)
    local PEN = { [0] = 1.2, 2.4, 5 }        -- in points
    local LETTER = { [0] = 10, 14, 22 }
    local path, marks = nil, {}              -- the document they are on
    local live = {}                          -- pen lines not yet in the page shown: { mark, segs, ver }
    local now = nil                          -- the one being drawn
    local busy, again = false, false
    local made = 0
    local dirty = {}                         -- the pages whose marks changed since the copy shown was made
    local good = {}                          -- the marks known to go in (written once, or kept from another day): the others are given up if they cannot be written

    local past = {}                          -- the marks as they were before each change, for taking it back: { list, page }
    local theirs = {}                        -- the notes the document came with: { page, box, text }

    local function num(v) return math.floor((tonumber(v) or 0) * 100 + 0.5) / 100 end

    local function draw_live()
        local out, p = {}, pdf.shown()
        local function put(l)
            if l.mark.page ~= p then return end
            for _, s in ipairs(l.segs) do if #out < 1024 then out[#out + 1] = s end end
        end
        for _, l in ipairs(live) do put(l) end
        if now then put(now) end
        model.pen = out
    end

    -- a script that finds mark.py, whichever copy of the shell this View is from; what it is given comes on its standard input
    local PY = 'v="${VIEW_SHELL:-$HOME/.config/pleamar/shells/vitreus}/view/mark.py"; [ -f "$v" ] && command -v python3 > /dev/null || exit 3; '
    local function job() return json.encode({ password = pdf.password(), marks = marks }) end
    local WHY = {
        [3] = "Marking needs poppler-glib and python-gobject",
        [6] = "Drawing needs a newer poppler",
    }

    -- ── kept until they are saved ──
    local storing, store_again = false, false
    local KEEP = 'd="${XDG_DATA_HOME:-$HOME/.local/share}/pleamar/vitreus/view-marks"; f="$d/$(printf %s "$1" | sha1sum | cut -c1-40).json"; '
    local function store()
        if not path or pdf.password() ~= "" then return end
        if storing then store_again = true return end
        storing = true
        local text_ = #marks > 0 and json.encode({ path = path, marks = marks }) or ""
        run("sh", { "-c", KEEP .. 'umask 077; if [ "$2" = 0 ]; then rm -f -- "$f"; else mkdir -p "$d" && cat > "$f.new" && mv -f -- "$f.new" "$f"; fi', "sh", path, tostring(#marks) }, function(_, code)
            storing = false
            if code ~= 0 then say("These marks could not be kept: save a copy") end
            if store_again then store_again = false store() end
        end, { input = text_ })
    end

    -- ── the copy shown ──
    local function apply()
        if not path or not st.tmp then return end
        if busy then again = true return end
        fact.marks_n = #marks
        fact.mk_past = #past + #marks
        local of = path
        local pages = dirty
        dirty = {}
        if #marks == 0 then
            live = {}
            pdf.marked(nil, pages)
            draw_live()
            return
        end
        busy = true
        made = made + 1
        local target = st.tmp .. "/marked" .. made .. ".pdf"
        local with = {}
        for _, m in ipairs(marks) do with[m] = true end
        run("sh", { "-c", PY .. 'exec python3 "$v" "$1" "$2"', "sh", path, target }, function(_, code)
            busy = false
            if path ~= of then
                run("sh", { "-c", 'rm -f -- "$1"', "sh", target }, function() end)
                apply()
                return
            end
            if code ~= 0 then
                for p in pairs(pages) do dirty[p] = true end
                -- the newest of those tried that never went in is given up, and what is left is tried again
                local bad
                for i = #marks, 1, -1 do
                    if with[marks[i]] and not good[marks[i]] then bad = table.remove(marks, i) break end
                end
                if bad then
                    local before
                    for i, was in ipairs(past) do
                        local k = table.find(was[1], bad)
                        if k then table.remove(was[1], k) before = before or i - 1 end
                    end
                    before = before or #past
                    if before > 0 then table.remove(past, before) end
                    local left = {}
                    for _, l in ipairs(live) do if l.mark ~= bad then left[#left + 1] = l end end
                    live = left
                    store()
                end
                fact.marks_n = #marks
                fact.mk_past = #past + #marks
                draw_live()
                say(WHY[code] or "That mark could not be written")
                local more = again
                again = false
                if bad or more then apply() end
                return
            end
            good = with
            local ver = pdf.marked(target, pages)
            for _, l in ipairs(live) do if with[l.mark] and not l.ver then l.ver = ver end end
            if again then again = false apply() end
        end, { input = job() })
    end

    -- a page has been drawn from the copy numbered `ver`: the pen's own lines over it have done their part (once it is on the screen)
    function M.page_drawn(p, ver)
        after(120, function()
            local left = {}
            for _, l in ipairs(live) do
                if not (l.mark.page == p and l.ver and l.ver <= ver) then left[#left + 1] = l end
            end
            live = left
            draw_live()
        end)
    end
    function M.page_shown() fact.mk_typing = 0 fact.mk_reading = false now = nil draw_live() end

    local function remember(page)
        past[#past + 1] = { table.clone(marks), page }
        if #past > 100 then table.remove(past, 1) end
    end
    local function add(m)
        m.page = pdf.shown()
        if not m.page then return end
        remember(m.page)
        marks[#marks + 1] = m
        dirty[m.page] = true
        fact.marks_n = #marks
        store()
        apply()
    end

    function M.all_dirty() for _, m in ipairs(marks) do dirty[m.page] = true end end

    -- a document has been opened (or read again: the same one, whose marks are still here)
    function M.opened(p)
        now = nil
        live = {}
        if path == p then draw_live() fact.marks_n = #marks if #marks > 0 then M.all_dirty() apply() end return end
        path, marks = p, {}
        good, dirty = {}, {}
        fact.marks_n = 0
        theirs = {}
        past = {}
        fact.mk_past = 0
        run("sh", { "-c", PY .. 'exec nice python3 "$v" --notes "$1"', "sh", p }, function(out, code)
            local ok, j = pcall(json.decode, out or "")
            if path == p and code == 0 and ok and type(j) == "table" then theirs = j end
        end, { input = json.encode({ password = pdf.password() }) })
        draw_live()
        if pdf.password() ~= "" then return end
        run("sh", { "-c", KEEP .. 'cat -- "$f" 2> /dev/null', "sh", p }, function(out)
            if path ~= p or #marks > 0 or trim(out or "") == "" then return end
            local ok, j = pcall(json.decode, out)
            if not ok or type(j) ~= "table" or type(j.marks) ~= "table" or #j.marks == 0 then return end
            marks = j.marks
            for _, m in ipairs(marks) do good[m] = true end
            M.all_dirty()
            say("Your marks are back, not saved yet")
            apply()
        end)
    end

    -- ── what is done with the mouse ──
    -- the note under the pointer, read out beside it (a mark of this sitting, or one the document had)
    on("doc_over", function(p)
        local x, y, page = (tonumber(p.x) or 0) / UNIT, (tonumber(p.y) or 0) / UNIT, pdf.shown()
        local said = nil
        for _, m in ipairs(marks) do
            if m.kind == "note" and m.page == page and x >= m.at[1] and x <= m.at[1] + 20 and y >= m.at[2] and y <= m.at[2] + 20 then said = m.text end
        end
        for _, n in ipairs(theirs) do
            local b = n.box
            if not said and n.page == page and x >= b[1] and x <= b[3] and y >= b[2] and y <= b[4] then said = n.text end
        end
        if said and text.mk_note ~= said then text.mk_note = said end
        fact.mk_reading = said ~= nil
    end)
    local function tone(words_) return COLORS[math.floor(words_ and fact.mk_tone_w or fact.mk_tone_p)] or COLORS[0] end

    -- the words chosen become a mark
    function M.words(tool)
        local kind = WORDS[math.floor(tonumber(tool) or fact.mk_tool or 0)]
        if not kind then return end
        local boxes = {}
        for _, b in ipairs(words.take()) do
            boxes[#boxes + 1] = { num(b.x / UNIT), num(b.y / UNIT), num((b.x + b.w) / UNIT), num((b.y + b.h) / UNIT) }
        end
        if #boxes > 0 then add({ kind = kind, color = tone(kind == "highlight"), boxes = boxes }) end
    end
    on("mk_words", M.words)

    local spot = nil
    local function near(m, x, y)                    -- is this place on that mark
        local r = 4
        local function inside(a, b, c, d) return x >= a - r and x <= c + r and y >= b - r and y <= d + r end
        if m.boxes then
            for _, b in ipairs(m.boxes) do if inside(b[1], b[2], b[3], b[4]) then return true end end
        elseif m.lines then
            for _, l in ipairs(m.lines) do
                for i = 1, #l - 3, 2 do
                    local ax, ay, bx, by = l[i], l[i + 1], l[i + 2], l[i + 3]
                    local dx, dy = bx - ax, by - ay
                    local t = math.max(0, math.min(1, ((x - ax) * dx + (y - ay) * dy) / math.max(dx * dx + dy * dy, 0.001)))
                    local ex, ey = ax + dx * t - x, ay + dy * t - y
                    if ex * ex + ey * ey <= (r + m.width / 2) ^ 2 then return true end
                end
            end
        elseif m.kind == "note" then return inside(m.at[1], m.at[2], m.at[1] + 20, m.at[2] + 20)
        elseif m.kind == "text" then return inside(m.at[1], m.at[2], m.at[1] + (utf8.len(m.text) or #m.text) * m.size * 0.58, m.at[2] + m.size * 1.4) end
        return false
    end

    local function finish()
        if not now then return end
        local l = now
        now = nil
        live[#live + 1] = l
        add(l.mark)
    end
    local function start(x, y)
        local w = PEN[math.floor(fact.mk_size or 1)] or 2.4
        now = { mark = { kind = "ink", page = pdf.shown(), color = tone(), width = w, lines = { { num(x / UNIT), num(y / UNIT) } } }, segs = {}, x = x, y = y }
    end
    on("mk_press", function(p)
        local x, y = tonumber(p.x) or 0, tonumber(p.y) or 0
        local tool = math.floor(fact.mk_tool or 0)
        if x < 0 or y < 0 or x > fact.iw or y > fact.ih then
            fact.mk_typing = 0
            return
        end
        if tool == 3 then start(x, y)
        elseif tool == 4 or tool == 5 then
            spot = { x, y }
            fact.mk_x, fact.mk_y = x, y
            text.mk_in = ""
            fact.mk_typing = tool == 4 and 1 or 2
            emit("mk_write")
        elseif tool == 6 then
            local px, py = x / UNIT, y / UNIT
            for i = #marks, 1, -1 do
                if marks[i].page == pdf.shown() and near(marks[i], px, py) then
                    remember(marks[i].page)
                    dirty[marks[i].page] = true
                    table.remove(marks, i)
                    fact.marks_n = #marks
                    store()
                    apply()
                    return
                end
            end
            say(#marks > 0 and "No mark of yours here" or "Only marks not saved yet can be rubbed out")
        end
    end)
    on("mk_drag", function(p)
        if not now then return end
        local x = math.max(0, math.min(fact.iw, tonumber(p.x) or 0))
        local y = math.max(0, math.min(fact.ih, tonumber(p.y) or 0))
        if (x - now.x) ^ 2 + (y - now.y) ^ 2 < 1 then return end
        local line = now.mark.lines[1]
        line[#line + 1] = num(x / UNIT)
        line[#line + 1] = num(y / UNIT)
        now.segs[#now.segs + 1] = { x0 = now.x, y0 = now.y, x1 = x, y1 = y, w = now.mark.width * UNIT, c = math.floor(fact.mk_tone_p) }
        now.x, now.y = x, y
        draw_live()
        if #now.segs >= 900 then finish() start(x, y) end           -- (a very long line goes in in pieces: the scene draws so many)
    end)
    on("mk_up", function()
        if not now then return end
        local line = now.mark.lines[1]
        if #line == 2 then line[3], line[4] = line[1] + 0.1, line[2] end      -- (a dot)
        finish()
    end)
    on("mk_written", function()
        local t = trim(text.mk_in or "")
        local kind = fact.mk_typing
        fact.mk_typing = 0
        if t == "" or not spot then return end
        local at = { num(spot[1] / UNIT), num(spot[2] / UNIT) }
        if kind == 1 then
            local size = LETTER[math.floor(fact.mk_size or 1)] or 14
            at[2] = num(math.max(0, at[2] - size * 0.7))              -- (the letters' middle where the press was)
            add({ kind = "text", color = tone(), at = at, size = size, text = t, turn = pdf.turn() })
        else add({ kind = "note", color = tone(true), at = { math.max(0, at[1] - 10), math.max(0, at[2] - 10) }, text = t }) end
    end)
    on("mk_undo", function()
        local page
        if #past > 0 then
            local was = table.remove(past)
            marks, page = was[1], was[2]
        elseif #marks > 0 then page = table.remove(marks).page         -- (marks of another day: the last one first)
        else return end
        dirty[page] = true
        local has = {}
        for _, m in ipairs(marks) do has[m] = true end
        local left = {}
        for _, l in ipairs(live) do if has[l.mark] then left[#left + 1] = l end end
        live = left
        fact.marks_n = #marks
        draw_live()
        store()
        if pdf.shown() ~= page then pdf.go(page) end
        apply()
    end)

    -- ── saved: a copy beside the document, then opened in its place ──
    local saving = false
    on("mk_save", function()
        if saving or not path then return end
        if #marks == 0 then say("There is nothing marked to save") return end
        saving = true
        local of, page, was = path, pdf.shown(), table.clone(marks)
        local function same()
            if #marks ~= #was then return false end
            for i, m in ipairs(marks) do if m ~= was[i] then return false end end
            return true
        end
        local script = PY .. 'd=$(dirname -- "$1"); b=$(basename -- "$1"); b=${b%.*}; b=$(printf %s "$b" | sed -E "s/ marked( [0-9]+)?$//"); t="$d/$b marked.pdf"; k=2; '
            .. 'while [ -e "$t" ]; do t="$d/$b marked $k.pdf"; k=$((k + 1)); done; [ -w "$d" ] || exit 7; python3 "$v" "$1" "$t"; c=$?; [ $c = 0 ] && printf %s "$t"; exit $c'
        run("sh", { "-c", script, "sh", path }, function(out, code)
            saving = false
            if code ~= 0 then
                say(code == 7 and "This folder cannot be written in" or WHY[code] or "The copy could not be written")
                return
            end
            local copy = out or ""
            if path ~= of or not same() then say("Saved as " .. h.base_of(copy)) return end      -- (marked meanwhile: those are not in it)
            local pw = pdf.password()
            marks = {}
            fact.marks_n = 0
            store()
            path = nil
            h.open_copy(copy, page, pw)
            say("Saved as " .. h.base_of(copy))
        end, { input = job() })
    end)

    pdf.marks(M)
    return M
end
