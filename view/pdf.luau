-- View's PDFs: a document is read a page at a time, in the picture's place. Nothing here is drawn: poppler's `pdfinfo` says how many pages there are and
-- how big each is, `pdftoppm` draws the page shown (and the two beside it, so turning to one is at once) as a PNG in View's runtime folder, and the scene
-- shows it as it shows a picture. The scene says how many pixels wide the page is on the screen (`doc_need`) each time that settles, after a zoom or a
-- window made bigger, and the page is drawn again at that size: its letters stay sharp.
--
-- `require("pdf")(h)`: `h` is what view.luau lends (`st`, `say`, `human`, `nothing`, `trim`, `base_of`). It hands back the functions view.luau calls.
-- A document's password is given to poppler on its command line (it takes it no other way), and is kept only while the document is open.
return function(h)
    local st, say, trim = h.st, h.say, h.trim
    local P = {}
    local doc = nil         -- the document open: { path, id, n, page, sizes = { {w, h} }, files = { page -> { file, src, w } }, bad = { page -> true }, pw, mtime, rest }
    local ids = 0           -- goes up with every document opened: what is still being drawn for an older one is let go
    local busy = false      -- one page is drawn at a time, the one shown first
    local shown = 0
    local turned = false    -- a page was just turned by the wheel (below)
    local push = 0
    local UNIT = 96 / 72    -- a page's points as the scene's pixels: its size on paper at 100%
    local LONGEST = 4800    -- the longest side a page is drawn at: past it the card scales it
    local NEAR = 2600       -- and a neighbour's, which may never be looked at

    local function drop(files)
        if #files > 0 then run("sh", { "-c", 'rm -f -- "$@"', "sh", table.unpack(files) }, function() end) end
    end

    local pump
    function P.path() return doc and doc.path or nil end
    function P.shown() return doc and doc.shown or nil end
    function P.password() return doc and doc.pw or "" end
    -- its words are pdftext.luau's, which is told of each page shown and of the document closed
    local words = nil
    function P.hook(t) words = t end
    -- and its marks pdfmark.luau's: a copy of the document with them in it is drawn in its place (nil: the document itself). `pages`: those that changed,
    -- which are drawn anew. It hands back the number of this copy, which `page_drawn` says again once a page has been drawn from it.
    local marks = nil
    function P.marks(m) marks = m end
    function P.marked(file, pages)
        local d = doc
        if not d then return 0 end
        local old = d.marked
        d.marked = file
        d.ver = d.ver + 1
        for p in pairs(pages) do d.since[p] = d.ver d.bad[p] = nil end
        if old then after(4000, function() drop({ old }) end) end        -- (a page may still be being drawn from it)
        pump()
        return d.ver
    end
    -- how the file itself turns the page shown
    function P.turn()
        local s = doc and doc.sizes[doc.shown or 0]
        return s and s.turn or 0
    end
    -- the page shown, as a picture's file (for Snap and for Copy)
    function P.page_file()
        local f = doc and doc.files[doc.shown or 0]
        return f and f.file or nil
    end
    function P.line()
        if not doc then return "" end
        local where = string.format("Page %d of %d", doc.page, doc.n)
        return doc.rest ~= "" and (where .. "  ·  " .. doc.rest) or where
    end

    -- the page, kept in the runtime folder: a new theme reloads View, which then opens the document where it was
    local function note()
        if doc and st.tmp then run("sh", { "-c", 'printf "%s" "$2" > "$1/page"', "sh", st.tmp, tostring(doc.page) }, function() end) end
    end

    -- how wide a page is drawn, in real pixels: as wide as it is on the screen (all pages at the zoom of the one shown)
    local function width_of(p, most)
        local s = doc.sizes[p]
        local w = math.max(s.w * doc.scale, 64)
        local long = w * math.max(1, s.h / s.w)
        if long > most then w = w * most / long end
        return math.max(1, math.floor(w + 0.5))
    end

    local function commit(p)
        local f = doc.files[p]
        if not f then return end
        if doc.shown == p then
            -- the same page, drawn again at another size: the one before stays under it until it is there
            fact.iw = doc.sizes[p].w
            fact.ih = doc.sizes[p].h
            if text.src ~= f.src then text.under = text.src; text.src = f.src end
            if marks then marks.page_drawn(p, f.ver) end
            return
        end
        doc.shown = p
        shown = shown + 1
        fact.iw = doc.sizes[p].w
        fact.ih = doc.sizes[p].h
        text.under = ""
        text.src = f.src
        fact.has_msg = false
        text.msg = ""
        fact.ready = true
        fact.doc_gen = shown
        if words then words.page_shown(p) end
        if marks then marks.page_shown() marks.page_drawn(p, f.ver) end
    end

    local function draw(p, w)
        busy = true
        local d = doc
        local s = d.sizes[p]
        local ver, from = d.ver, d.marked or d.path
        d.made = d.made + 1
        local base = string.format("%s/pdf%d-%d", st.tmp, d.id, d.made)
        -- (as a resolution: given a width and a height, pdftoppm swaps them for a page the file has on its side, and it came out squashed)
        local dpi = string.format("%.4f", 96 * w / s.w)
        -- (the fastest compression: these files live a moment, in memory; an older pdftoppm does not know the word, and draws without it)
        local script = 'export LC_ALL=C; f=$1; p=$2; r=$3; b=$4; pw=$5; '
            .. 'set -- -f "$p" -l "$p" -singlefile -cropbox -png -r "$r"; [ -n "$pw" ] && set -- "$@" -upw "$pw"; '
            .. 'pdftoppm -pngcompression 1 "$@" "$f" "$b" 2> /dev/null; [ -s "$b.png" ] || pdftoppm "$@" "$f" "$b" 2> /dev/null; [ -s "$b.png" ]'
        run("sh", { "-c", script, "sh", from, tostring(p), dpi, base, d.pw or "" }, function(_, code)
            busy = false
            if doc ~= d then drop({ base .. ".png" }) pump() return end
            if code ~= 0 then
                d.bad[p] = true
                if p == d.page then
                    d.shown = nil
                    h.nothing("This page could not be drawn", "The document may be damaged", true, "Show it in Files", d.path)
                end
            else
                local old = d.files[p]
                d.files[p] = { file = base .. ".png", src = base .. ".png?1", w = w, ver = ver }
                if p == d.page then commit(p) end
                -- (the one it replaces is on the screen until the new one has been read)
                if old then after(1500, function() drop({ old.file }) end) end
            end
            pump()
        end)
    end

    pump = function()
        if busy or not doc or not st.tmp then return end
        local p = doc.page
        local function wants(q, most)
            if q < 1 or q > doc.n or doc.bad[q] then return nil end
            local f, w = doc.files[q], width_of(q, most)
            if f and f.ver < (doc.since[q] or 0) then return w end        -- (marked since)
            if f and math.abs(f.w - w) <= 1 then return nil end
            -- (a neighbour drawn already, bigger than a neighbour has to be, is left)
            if f and most == NEAR and f.w > w then return nil end
            return w
        end
        local w = wants(p, LONGEST)
        if w then draw(p, w) return end
        for _, q in ipairs({ p + (doc.way or 1), p - (doc.way or 1) }) do
            w = wants(q, NEAR)
            if w then draw(q, w) return end
        end
        local a, b = doc.files[p + 1], doc.files[p - 1]
        text.pre_a = a and a.src or ""
        text.pre_b = b and b.src or ""
    end

    -- To a page. `low` shows it from its bottom (the wheel, or Page Up, going back past the top of the one after it).
    function P.go(p, low)
        if not doc then return end
        p = math.max(1, math.min(doc.n, math.floor(p)))
        if p == doc.page and doc.shown == p then return end
        doc.way = p >= doc.page and 1 or -1
        doc.page = p
        fact.idx = p
        fact.doc_low = low and true or false
        text.sub = P.line()
        if doc.bad[p] then
            doc.shown = nil
            h.nothing("This page could not be drawn", "The document may be damaged", true, "Show it in Files", doc.path)
        end
        -- only the pages near this one are kept: the runtime folder is memory
        local gone = {}
        for q, f in pairs(doc.files) do
            if math.abs(q - p) > 2 and q ~= doc.shown then gone[#gone + 1] = f.file; doc.files[q] = nil end
        end
        drop(gone)
        if doc.files[p] then commit(p) end
        note()
        pump()
    end

    function P.close()
        ids = ids + 1          -- (one still being opened is let go too: it came up over the picture opened after it)
        if not doc then return end
        local gone = {}
        for _, f in pairs(doc.files) do gone[#gone + 1] = f.file end
        if doc.marked then gone[#gone + 1] = doc.marked end
        doc = nil
        if words then words.closed() end
        drop(gone)
        fact.is_doc = false
        fact.need_pw = false
        text.pw_in = ""
        text.under = ""
        text.pre_a = ""
        text.pre_b = ""
    end

    -- Opens a document at a page (the first one). `o.pw` its password; `o.again` it is the one already open, written again meanwhile (a paper being made):
    -- it stays as it was if it cannot be read, half written.
    function P.open(path, page, o)
        o = o or {}
        ids = ids + 1
        local id = ids
        if not st.tmp then h.nothing("There is no room to open this document", "", true) return end
        -- how many pages, then each one's size and how it is turned, then how big the file is and when it was last changed
        local script = 'command -v pdfinfo > /dev/null && command -v pdftoppm > /dev/null || exit 9; f=$1; pw=$2; set --; [ -n "$pw" ] && set -- -upw "$pw"; '
            .. 'LC_ALL=C pdfinfo -f 1 -l 99999 "$@" "$f" 2>&1; c=$?; stat -c "@stat %s %Y" "$f" 2> /dev/null; exit $c'
        run("sh", { "-c", script, "sh", path, o.pw or "" }, function(out, code)
            if id ~= ids then return end
            out = out or ""
            local sizes, n = {}, tonumber(out:match("\nPages:%s+(%d+)") or out:match("^Pages:%s+(%d+)"))
            for p, w, hh in out:gmatch("Page%s+(%d+) size:%s+([%d.]+) x ([%d.]+) pts") do
                sizes[tonumber(p)] = { w = tonumber(w) * UNIT, h = tonumber(hh) * UNIT }
            end
            for p, r in out:gmatch("Page%s+(%d+) rot:%s+(%d+)") do
                local s = sizes[tonumber(p)]
                if s then s.turn = tonumber(r) % 360 end
                if s and s.turn % 180 == 90 then s.w, s.h = s.h, s.w end
            end
            if code ~= 0 or not n or n < 1 or not sizes[1] or sizes[1].w <= 0 or sizes[1].h <= 0 then
                if o.again then return end
                P.close()
                st.locked = nil        -- (a locked one asked for before this: the trash and Show in Files took that one instead)
                text.sub = ""
                if out:find("Incorrect password", 1, true) then
                    h.nothing("This document is locked", "Write its password to read it", false, "Show it in Files", path)
                    st.locked = path
                    st.locked_page = page
                    fact.need_pw = true
                    text.pw_in = ""
                    emit("ask_pw")
                    if o.pw then say("That is not its password") end
                elseif code == 9 then
                    h.nothing("PDFs need poppler", "Install it (pdfinfo and pdftoppm), then open this again", true, "Show it in Files", path)
                else
                    h.nothing("This document could not be read", "It may be damaged", true, "Show it in Files", path)
                end
                return
            end
            for p = 1, n do
                local s = sizes[p]
                if not s or s.w <= 0 or s.h <= 0 then sizes[p] = sizes[1] end
            end
            local size, mtime = out:match("@stat (%d+) (%d+)")
            local old = doc
            if o.again and old then page = old.page end                -- (turned meanwhile)
            local keep = o.again and old and old.shown == old.page and fact.ready
            P.close()
            fact.is_video = false
            doc = {
                path = path, id = id, n = n, sizes = sizes, files = {}, bad = {}, made = 0, ver = 0, since = {}, pw = o.pw, mtime = mtime,
                page = math.max(1, math.min(n, page or 1)),
                -- until the scene has said how wide the page is on the screen: about a window's height
                scale = keep and old.scale or 900 * math.max(fact.dpr or 1, 1) / sizes[1].h,
                rest = (size and h.human(size) .. "  ·  " or "") .. "PDF",
            }
            if keep then doc.shown = doc.page end          -- (the page seen stays, where it was moved to, until it is drawn anew)
            st.locked = nil
            fact.need_pw = false
            text.pw_in = ""
            note()
            fact.is_doc = true
            if keep and words then words.page_shown(doc.page, true) end
            fact.count = n
            fact.idx = doc.page
            fact.has_name = true
            fact.doc_low = false
            if not keep then fact.ready = false; fact.has_msg = false; emit("doc_fresh") end
            text.sub = P.line()
            if fact.info_on then h.fill_info() end
            pump()
            if marks then marks.opened(path) end
        end)
    end

    -- Written again since it was opened: read again, at the same page
    function P.check()
        local d = doc
        if not d then return end
        run("sh", { "-c", 'stat -c %Y -- "$1"', "sh", d.path }, function(out)
            local v = trim(out)
            if doc == d and v ~= "" and v ~= d.mtime then P.open(d.path, d.page, { pw = d.pw, again = true }) end
        end)
    end

    -- the rows of the details card
    function P.info(add, done)
        local d = doc
        if not d then return end
        local script = 'f=$1; pw=$2; set --; [ -n "$pw" ] && set -- -upw "$pw"; LC_ALL=C pdfinfo -isodates "$@" "$f" 2> /dev/null; stat -c "@when %y" "$f" 2> /dev/null'
        run("sh", { "-c", script, "sh", d.path, d.pw or "" }, function(out)
            if doc ~= d then return end
            out = "\n" .. (out or "")
            local function get(k) local v = out:match("\n" .. k .. ":[ \t]*([^\n]*)") return v and trim(v) or nil end
            local s = d.sizes[d.page]
            local function mm(v) return math.floor(v / UNIT * 25.4 / 72 + 0.5) end
            add("Title", get("Title"))
            add("Author", get("Author"))
            add("Subject", get("Subject"))
            add("Pages", tostring(d.n))
            add("Page size", string.format("%d × %d mm", mm(s.w), mm(s.h)))
            add("Made with", get("Creator") or get("Producer"))
            local made = get("CreationDate")
            add("Made", made and (made:gsub("^(%d+%-%d+%-%d+)T(%d+:%d+).*$", "%1 %2")))
            add("Modified", out:match("@when (%S+ %d+:%d+)"))
            add("Format", "PDF " .. (get("PDF version") or ""))
            done()
        end)
    end

    -- ── what the scene says ──
    -- how many pixels of the screen one of the scene's own is, for the page shown
    on("doc_need", function(k)
        k = tonumber(k)
        if not doc or not k or k <= 0 then return end
        doc.scale = k
        pump()
    end)
    -- the wheel at a page's end: a notch turns the page. A touchpad's small steps add up to one, and what is left of a flick does not turn several.
    on("doc_push", function(w)
        w = tonumber(w) or 0
        if not doc or turned or w == 0 then return end
        if push * w < 0 then push = 0 end
        push = push + w
        if math.abs(push) < 0.99 then return end
        local back = push > 0
        push = 0
        turned = true
        after(130, function() turned = false end)
        P.go(doc.page + (back and -1 or 1), back)
    end)
    on("doc_back", function() if doc then P.go(doc.page - 1, true) end end)
    on("doc_jump", function()
        local n = tonumber(trim(text.page_in or ""):match("^%d+"))
        if doc and n then
            if n < 1 or n > doc.n then say("There are " .. doc.n .. " pages") end
            P.go(n)
        end
    end)
    on("doc_unlock", function()
        local pw = text.pw_in or ""
        if st.locked and pw ~= "" then P.open(st.locked, st.locked_page, { pw = pw }) end
    end)
    return P
end
