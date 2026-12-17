-- The Desk's Ask tab: a small chat with whichever assistants are installed. Claude Code (`claude -p`, streamed), Ollama (its HTTP API through curl,
-- streamed) and, in the same way, Codex and Gemini. Each one is a program the logic spawns: nothing here talks to a network itself.
-- Claude is run with no tools, no MCP servers, no settings and nothing saved, so it is a plain chat and does not leave sessions behind.
-- The conversation and the choice of assistant are kept in desk-ask.json between sessions.
return function()
    local trf = require("logic/i18n")()
    local KEEP = 40                                   -- messages kept (and shown)
    local CONTEXT = 12                                -- how many of them an assistant is shown with the new one
    local NAMES = { "claude", "ollama", "codex", "gemini" }
    local LABELS = { "Claude", "Ollama", "Codex", "Gemini" }
    local SYSTEM = "You are a concise assistant in a small panel on the user's Linux desktop. Answer in plain text, no Markdown headings, short paragraphs; code goes in indented lines."
    local OLLAMA = "http://localhost:11434"

    local have = { false, false, false, false }
    local state = { backend = 1, model = "", chats = { {}, {}, {}, {} } }   -- backend: 1 claude, 2 ollama, 3 codex, 4 gemini
    state.history = state.chats[1]                      -- each assistant keeps a conversation of its own; this is the one on show
    local attach, attach_label = nil, ""                -- text waiting to go with the next question (the clipboard, a card from the Shelf): { text } and what to call it
    local usage = nil                                 -- Claude's plan usage, as the last answer reported it: { u5, r5, u7, r7 } (fractions, and when each window resets)
    local models = {}
    local load_models                                 -- (below)
    local ollama_down = false                         -- `ollama list` could not talk to the server
    local proc = nil                                  -- the running answer, if any

    local function save()
        local chats = {}
        for b = 1, 4 do
            local h = {}
            for _, m in ipairs(state.chats[b]) do
                if m.role ~= "note" then h[#h + 1] = { role = m.role, text = m.text, who = m.who, attach = m.attach, alabel = m.alabel } end
            end
            chats[b] = { messages = h }
        end
        pcall(sys.call, "files.write", "desk-ask.json", { backend = state.backend, model = state.model, chats = chats, usage = usage })
    end

    -- Show the conversation of assistant b (1 to 4). An answer still arriving keeps going into the conversation it was asked in.
    local function show_chat(b)
        state.history = state.chats[b]
        fact.ask_busy = proc ~= nil and proc.chat == state.history
        fact.ask_follow = true
    end

    -- An agent counts as installed when its command is on the PATH (`which`): the Claude app or a web login is not Claude Code, the `claude`
    -- command. So what is missing is said as the command-line tool, with its command; Ollama's command is the app itself.
    local function not_installed(b, dot)
        if b == 2 then return trf(dot and "{name} is not installed." or "{name} is not installed", { name = LABELS[b] }) end
        return trf(dot and "{name}'s command-line tool (`{cmd}`) is not installed." or "{name}'s command-line tool (`{cmd}`) is not installed",
            { name = LABELS[b], cmd = NAMES[b] })
    end

    local function status()
        local b = state.backend
        if not (have[1] or have[2] or have[3] or have[4]) then
            text.ask_status = tr("No agents found: install one's command-line tool to use this feature")
        elseif not have[b] then
            text.ask_status = not_installed(b)
        elseif b == 2 then
            text.ask_status = ollama_down and tr("Ollama's server is not running: start `ollama serve`")
                or state.model == "" and tr("no model yet: run `ollama pull llama3.2`")
                or trf(#models > 1 and "model  {model}   (tap to change)" or "model  {model}   (the only one installed)", { model = state.model })
        elseif b == 1 then
            text.ask_status = tr("Claude Code · plain chat, no tools, nothing saved")
        else
            text.ask_status = trf("{name} · one answer at a time", { name = LABELS[b] })
        end
        fact.ask_nmodels = #models
        fact.ask_ok = have[b] == true and (b ~= 2 or state.model ~= "")
    end

    -- The conversation as rows the page lists: each message is one row, except an answer with code in it, which is cut at its ``` fences into prose
    -- and code pieces (the code in a card of its own, with its own Copy). The first row of a message carries its name. An answer still arriving may
    -- have a fence it has not closed yet: what follows it is code until it does.
    local function pieces(s)
        local out, i = {}, 1
        local function prose(t)
            t = t:gsub("^\n+", ""):gsub("%s+$", "")
            if t ~= "" then out[#out + 1] = { code = false, text = t } end
        end
        while i <= #s do
            local a, b = s:find("```", i, true)
            if not a then break end
            prose(s:sub(i, a - 1))
            local nl = s:find("\n", b + 1, true)
            local lang, from
            if nl then lang, from = s:sub(b + 1, nl - 1):match("^%s*([%w_%+%-%.#]*)"), nl + 1
            else lang, from = s:sub(b + 1):match("^%s*([%w_%+%-%.#]*)"), #s + 1 end
            local ca, cb = s:find("```", from, true)
            local body
            if ca then body, i = s:sub(from, ca - 1), cb + 1 else body, i = s:sub(from), #s + 1 end
            out[#out + 1] = { code = true, text = (body:gsub("\n+$", "")), lang = lang or "" }
        end
        if i <= #s then prose(s:sub(i)) end
        return out
    end

    local render_waiting = false
    local function render()
        render_waiting = false
        local rows = {}
        for mi, m in ipairs(state.history) do
            if m.role == "user" then
                rows[#rows + 1] = { kind = 0, who = tr("You"), body = m.text .. (m.alabel and ("\n" .. trf("[attached: {label}]", { label = m.alabel })) or ""), lang = "", first = true, mi = mi }
            elseif m.role == "note" then
                rows[#rows + 1] = { kind = 3, who = "", body = m.text, lang = "", first = false, mi = mi }
            else
                local ps = pieces(m.text)
                if #ps == 0 then ps = { { code = false, text = "…" } } end
                for k, p in ipairs(ps) do
                    rows[#rows + 1] = { kind = p.code and 2 or 1, who = m.who or tr("Assistant"), body = p.text, lang = p.lang or "", first = k == 1, mi = mi }
                end
            end
        end
        while #rows > 60 do table.remove(rows, 1) end                 -- the newest sixty rows are what the page unfolds
        model.ask_rows = rows
        fact.ask_n = #state.history
    end

    -- While an answer streams, the whole conversation is re-laid out for every token, which on a long one holds the painting up for a moment
    -- each time (and a key typed meanwhile shows late): so those updates are gathered, at most one every 80 ms.
    local function render_soon()
        if render_waiting then return end
        render_waiting = true
        after(80, function() if render_waiting then render() end end)
    end

    local function trim()
        while #state.history > KEEP do table.remove(state.history, 1) end
    end

    local function finish(mine)
        if proc ~= mine then return end
        proc = nil
        fact.ask_busy = false
        local last = mine.chat[#mine.chat]
        if last and last.role == "assistant" and last.text == "" then last.text = "(no answer)" end
        save()
        render()
    end

    local function append(mine, s)
        if proc ~= mine or type(s) ~= "string" or s == "" then return end
        local last = mine.chat[#mine.chat]
        if last and last.role == "assistant" then
            last.text = last.text .. s
            render_soon()
        end
    end

    local function fail(mine, msg)
        if proc ~= mine then return end
        local last = mine.chat[#mine.chat]
        if last and last.role == "assistant" then
            last.text = (last.text ~= "" and (last.text .. "\n\n") or "") .. "[" .. msg .. "]"
            render()
        end
    end

    -- Claude says how full its plan windows are (the five-hour and the seven-day) with every answer, and when each one resets: the page draws them
    -- as thin bars. A window whose reset time has passed is empty again, whatever was last said of it.
    local function clock(t, day)
        local f = day and "%a %I:%M %p" or "%I:%M %p"
        return (os.date(f, t):gsub("^0", ""):gsub(" 0(%d:)", " %1"))
    end
    local function show_usage()
        local now = os.time()
        local function one(u, r, day, fu, ft)
            if type(u) ~= "number" then fact[fu] = -1; text[ft] = ""; return end
            if type(r) == "number" and r <= now then u = 0 end
            fact[fu] = math.max(0, math.min(1, u))
            if type(r) ~= "number" then text[ft] = ""; return end
            local at = clock(r, day or r - now > 20 * 3600)
            text[ft] = r <= now and trf("reset {time}", { time = at }) or trf("resets {time}", { time = at })
        end
        one(usage and usage.u5, usage and usage.r5, false, "ask_u5", "ask_r5")
        one(usage and usage.u7, usage and usage.r7, true, "ask_u7", "ask_r7")
    end
    local function take_usage(info)
        local w = type(info) == "table" and info.unifiedWindows
        if type(w) ~= "table" then return end
        usage = usage or {}
        local five, seven = w.five_hour, w.seven_day
        if type(five) == "table" and tonumber(five.utilization) then usage.u5, usage.r5 = tonumber(five.utilization), tonumber(five.resetsAt) end
        if type(seven) == "table" and tonumber(seven.utilization) then usage.u7, usage.r7 = tonumber(seven.utilization), tonumber(seven.resetsAt) end
        show_usage()
        save()
    end

    -- `claude -p "/usage"` prints what /usage shows (the session and the week, and when each resets) without asking the model anything, so it costs nothing:
    -- it is asked when the shell starts, whenever the Ask tab opens, and every few minutes while it is open. (An answer brings the same numbers with it.)
    local MONTHS = { Jan = 1, Feb = 2, Mar = 3, Apr = 4, May = 5, Jun = 6, Jul = 7, Aug = 8, Sep = 9, Oct = 10, Nov = 11, Dec = 12 }
    local function reset_epoch(str)                     -- "Oct 7, 5:10pm", "Oct 14, 10am" or just "5:10pm", in this machine's own time
        local now = os.time()
        local t = os.date("*t", now)
        local mon, day, rest = str:match("^%s*(%a%a%a)%a*%s+(%d+),?%s*(.-)%s*$")
        if not mon then rest = str:match("^%s*(.-)%s*$") end
        local h, mi, ap = (rest or ""):match("(%d+):?(%d*)%s*([apAP][mM])")
        if not h then return nil end
        h = tonumber(h) % 12
        if ap:lower() == "pm" then h = h + 12 end
        local at = { year = t.year, month = mon and MONTHS[mon] or t.month, day = mon and tonumber(day) or t.day, hour = h, min = tonumber(mi) or 0 }
        -- `os.time` may read a table as UTC while `os.date` writes local time: how far apart they are, seen on now, is taken off
        local off = os.time(os.date("*t", now)) - now
        local e = os.time(at)
        if e and e < now - 2 * 86400 then at.year = at.year + 1; e = os.time(at) end
        -- (a time with no date is the next one: "1:10am" read at 11pm was put on today, already past, and the window showed as reset)
        if e and not mon and e - off <= now then e = e + 86400 end
        return e and (e - off)
    end
    local polled = 0
    local function poll_usage()
        if not have[1] or os.time() - polled < 60 then return end
        polled = os.time()
        local buf = {}
        spawn("claude", { "-p", "/usage", "--output-format", "json" }, function(line) buf[#buf + 1] = line end, function()
            local ok, d = pcall(json.decode, table.concat(buf, "\n"))
            local t = ok and type(d) == "table" and d.result
            if type(t) ~= "string" then return end
            local p5, m5 = t:match("Current session:%s*(%d+)%%%s*used[^\n]-resets%s+([^\n%(]+)")
            local p7, m7 = t:match("Current week %(all models%):%s*(%d+)%%%s*used[^\n]-resets%s+([^\n%(]+)")
            usage = usage or {}
            if p5 then usage.u5, usage.r5 = tonumber(p5) / 100, reset_epoch(m5) or usage.r5 end
            if p7 then usage.u7, usage.r7 = tonumber(p7) / 100, reset_epoch(m7) or usage.r7 end
            if p5 or p7 then show_usage(); save() end
        end)
    end

    -- The conversation as one prompt, for the programs that take a prompt and keep nothing: the last few messages, then the new one.
    local function prompt_for(msgs)
        local out = {}
        for i = math.max(1, #msgs - CONTEXT), #msgs - 1 do
            local m = msgs[i]
            if m.role ~= "note" then out[#out + 1] = (m.role == "user" and "User: " or "Assistant: ") .. m.text .. (m.attach and ("\n\n" .. m.attach) or "") end
        end
        local now = msgs[#msgs].text .. (msgs[#msgs].attach and ("\n\n" .. msgs[#msgs].attach) or "")
        if #out == 0 then return now end
        return "Conversation so far:\n" .. table.concat(out, "\n") .. "\n\nNew message from the user:\n" .. now
    end

    local function run_claude(mine, msgs)
        local sawdelta = false
        local args = { "-p", "--output-format", "stream-json", "--include-partial-messages", "--verbose", "--no-session-persistence",
                       "--tools", "", "--strict-mcp-config", "--disable-slash-commands", "--setting-sources", "", "--append-system-prompt", SYSTEM }
        return spawn("claude", args, function(line)
            local ok, d = pcall(json.decode, line)
            if not ok or type(d) ~= "table" then return end
            if d.type == "stream_event" and type(d.event) == "table" and d.event.type == "content_block_delta"
               and type(d.event.delta) == "table" and d.event.delta.type == "text_delta" then
                sawdelta = true
                append(mine, d.event.delta.text)
            elseif d.type == "rate_limit_event" then
                take_usage(d.rate_limit_info)
            elseif d.type == "result" then
                if d.is_error then fail(mine, tostring(d.result or "claude failed"))
                elseif not sawdelta then append(mine, tostring(d.result or "")) end
            end
        end, function(_, code)
            if code ~= 0 and not sawdelta then fail(mine, "claude exited with " .. tostring(code)) end
            finish(mine)
        end, { input = prompt_for(msgs) })
    end

    local function run_ollama(mine, msgs)
        local m = { { role = "system", content = SYSTEM } }
        for i = math.max(1, #msgs - CONTEXT), #msgs do
            if msgs[i].role ~= "note" then m[#m + 1] = { role = msgs[i].role, content = msgs[i].text .. (msgs[i].attach and ("\n\n" .. msgs[i].attach) or "") } end
        end
        local got = false
        return spawn("curl", { "-sN", "--max-time", "600", OLLAMA .. "/api/chat", "-d", "@-" }, function(line)
            local ok, d = pcall(json.decode, line)
            if not ok or type(d) ~= "table" then return end
            if d.error then fail(mine, tostring(d.error)) return end
            if type(d.message) == "table" and type(d.message.content) == "string" then
                got = true
                append(mine, d.message.content)
            end
        end, function(_, code)
            if code ~= 0 and not got then fail(mine, "can't reach Ollama: is `ollama serve` running?") end
            finish(mine)
        end, { input = json.encode({ model = state.model, stream = true, messages = m }) })
    end

    local function run_plain(mine, msgs, name)
        -- (the prompt on its input, as the others get it: in the arguments anyone on the machine could read it, attachments included, and a
        -- long one did not fit. `codex exec -` reads it from there; gemini answers what is piped to it and ends.)
        local args = name == "codex" and { "exec", "-" } or {}
        local first = true
        return spawn(name, args, function(line)
            append(mine, (first and "" or "\n") .. line)
            first = false
        end, function(_, code)
            if code ~= 0 then fail(mine, name .. " exited with " .. tostring(code)) end
            finish(mine)
        end, { input = prompt_for(msgs) })
    end

    local function ask(v)
        if type(v) ~= "string" then return end
        v = v:gsub("^%s+", ""):gsub("%s+$", "")
        if v == "" and attach then v = "Explain this." end
        if v == "" then return end
        if proc then
            -- One answer at a time: another assistant is still answering in its own tab.
            if proc.chat ~= state.history then
                for b = 1, 4 do
                    if state.chats[b] == proc.chat then
                        table.insert(state.history, { role = "note", text = trf("{name} is still answering in its tab. Ask again when it is done, or stop it there.", { name = LABELS[b] }), who = "Note" })
                    end
                end
                render()
            end
            text.ask_in = v                 -- (also when it is this chat that is answering: the field was emptied on Enter, and the question was lost)
            return
        end
        for i = #state.history, 1, -1 do
            if state.history[i].role == "note" then table.remove(state.history, i) end
        end
        if fact.ask_ok ~= true then
            -- It cannot answer: say why in the conversation (not as part of it) and give the text back, so nothing is lost silently.
            local b = state.backend
            local why
            if not have[b] then why = not_installed(b, true)
            elseif b == 2 and ollama_down then why = tr("Ollama's server is not running. Start it with `ollama serve`, then try again.")
            elseif b == 2 then why = tr("Ollama has no models yet. Run `ollama pull llama3.2` in a terminal, then try again.")
            else why = trf("{name} can't answer right now.", { name = LABELS[b] }) end
            table.insert(state.history, { role = "note", text = why, who = "Note" })
            text.ask_in = v
            render()
            if b == 2 and have[2] then load_models() end
            return
        end
        fact.ask_follow = true
        table.insert(state.history, { role = "user", text = v, attach = attach, alabel = attach and attach_label or nil })
        attach = nil
        fact.ask_att = 0
        table.insert(state.history, { role = "assistant", text = "", who = LABELS[state.backend] })
        trim()
        fact.ask_busy = true
        render()
        local msgs = {}
        for i = 1, #state.history - 1 do msgs[i] = state.history[i] end
        local mine = { chat = state.history }
        proc = mine
        -- (a program that cannot be started throws: it was left "answering" for good, and nothing else could be asked)
        local ok, id = pcall(function()
            if state.backend == 1 then return run_claude(mine, msgs)
            elseif state.backend == 2 then return run_ollama(mine, msgs)
            else return run_plain(mine, msgs, NAMES[state.backend]) end
        end)
        if not ok then fail(mine, "it could not be started"); finish(mine); return end
        mine.id = id
    end

    local function stop()
        local mine = proc
        if not mine then return end
        if mine.id then kill(mine.id) end
        fail(mine, "stopped")
        finish(mine)
    end

    local function pick(i)
        if type(i) ~= "number" then return end
        i = i + 1
        if i < 1 or i > 4 or not have[i] then return end
        state.backend = i
        fact.ask_backend = i - 1
        show_chat(i)
        render()
        status()
        save()
    end

    load_models = function()
        run("ollama", { "list" }, function(out, code)
            models = {}
            ollama_down = code ~= 0
            if code == 0 and type(out) == "string" then
                local first = true
                for line in out:gmatch("[^\r\n]+") do
                    if first then first = false
                    else
                        local name = line:match("^(%S+)")
                        if name then models[#models + 1] = name end
                    end
                end
            end
            local found = false
            for _, n in ipairs(models) do if n == state.model then found = true end end
            if not found then state.model = models[1] or "" end
            status()
        end)
    end

    -- Copy on a row: a piece of code copies that code; the Copy beside an answer's name copies the whole answer.
    on("ask_copy", function(i)
        local r = model.ask_rows[i + 1]
        if type(r) ~= "table" then return end
        local str
        if r.kind == 2 then str = r.body
        elseif r.kind == 1 then
            local m = state.history[r.mi]
            str = m and m.text
        end
        if type(str) == "string" and str ~= "" then run("wl-copy", {}, function() end, { input = str, output = false }) end
    end)
    -- The first `n` bytes of a text, less whatever would end in the middle of a letter (a plain `sub` left half an accented one, which shows as a box).
    local function cut(str, n)
        if #str <= n then return str end
        while n > 0 and (str:byte(n + 1) or 0) >= 0x80 and (str:byte(n + 1) or 0) < 0xC0 do n = n - 1 end
        return str:sub(1, n)
    end
    -- An answer kept as a note on the Desk (logic/notes.luau's `desk_note_add`): titled with the question it answered, its lines the answer's.
    on("ask_note", function(i)
        local r = model.ask_rows[(tonumber(i) or -1) + 1]
        if type(r) ~= "table" or not desk_note_add then return end
        local m = state.history[r.mi]
        if not m or type(m.text) ~= "string" or m.text == "" then return end
        local q = ""
        for k = (r.mi or 1) - 1, 1, -1 do
            local p = state.history[k]
            if p and p.role == "user" then q = p.text or ""; break end
        end
        local title = cut(q:match("[^\n]+") or "From Ask", 40)
        local lines = {}
        for line in (m.text .. "\n"):gmatch("([^\n]*)\n") do
            if line:match("%S") and #lines < 9 then lines[#lines + 1] = line end
        end
        desk_note_add(title, lines)
    end)
    -- Something to ask about, from elsewhere in the shell (the launcher's clipboard command, a card on the Shelf): it waits as a chip above the
    -- question and goes with the next one. It is never sent by itself: it may be a password.
    -- Shared with the rest of the logic, which cannot hear this module's events: `ask_attach_from("Clipboard", text)`.
    function ask_attach_from(src, t)
        if type(t) ~= "string" then return end
        t = t:gsub("^%s+", ""):gsub("%s+$", "")
        if t == "" then return end
        local cut_off = false
        if #t > 20000 then t = t:sub(1, 20000); cut_off = true end
        attach = t
        local n = tostring(#t):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
        local label = src ~= "" and src or tr("Text")
        attach_label = cut_off and trf("{label} · {n} characters (cut)", { label = label, n = n })
            or trf("{label} · {n} characters", { label = label, n = n })
        text.ask_att_label = attach_label
        fact.ask_att = #t
        emit("ask_attached")
    end
    on("ask_attach", function()
        local t, src = text.ask_attach_in, text.ask_attach_src
        text.ask_attach_in = ""
        ask_attach_from(src, t)
    end)
    on("fact:desk_tab", function(v) if tonumber(v) == 5 and fact.desk_open then poll_usage() end end)
    on("fact:desk_open", function(v) if (v == true or tostring(v) == "true") and tonumber(fact.desk_tab) == 5 then poll_usage() end end)
    every(300000, function() if fact.desk_open and tonumber(fact.desk_tab) == 5 then poll_usage() end end)
    on("ask_att_clear", function() attach = nil; fact.ask_att = 0 end)
    on("ask_pick", pick)
    on("ask_stop", stop)
    on("ask_new", function()
        if proc and proc.chat == state.history then stop() end
        state.chats[state.backend] = {}
        show_chat(state.backend)
        save()
        render()
    end)
    on("ask_cycle", function()
        if state.backend ~= 2 or #models == 0 then return end
        local at = 0
        for i, n in ipairs(models) do if n == state.model then at = i end end
        state.model = models[at % #models + 1]
        status()
        save()
    end)
    on("submit:ask_in", function(v)
        text.ask_in = ""
        ask(v)
    end)

    do
        local ok, saved = pcall(sys.ask, "files.read", "desk-ask.json", "json")
        if ok and type(saved) == "table" then
            if type(saved.backend) == "number" and saved.backend >= 1 and saved.backend <= 4 then state.backend = math.floor(saved.backend) end
            if type(saved.model) == "string" then state.model = saved.model end
            if type(saved.usage) == "table" then usage = { u5 = tonumber(saved.usage.u5), r5 = tonumber(saved.usage.r5), u7 = tonumber(saved.usage.u7), r7 = tonumber(saved.usage.r7) } end
            local function load(into, list)
                if type(list) ~= "table" then return end
                for _, m in ipairs(list) do
                    if type(m) == "table" and type(m.text) == "string" and (m.role == "user" or m.role == "assistant") then
                        into[#into + 1] = { role = m.role, text = m.text, who = type(m.who) == "string" and m.who or nil,
                                            attach = type(m.attach) == "string" and m.attach or nil, alabel = type(m.alabel) == "string" and m.alabel or nil }
                    end
                end
                while #into > KEEP do table.remove(into, 1) end
            end
            if type(saved.chats) == "table" then
                for b = 1, 4 do
                    local c = saved.chats[b]
                    if type(c) == "table" then load(state.chats[b], c.messages) end
                end
            else
                load(state.chats[state.backend], saved.history)  -- from before each assistant had its own: it was the chosen one's
            end
        end
    end
    fact.ask_backend = state.backend - 1
    show_chat(state.backend)
    render()
    status()
    --  What this module writes itself is translated with tr(), and written again when the language changes (logic/language.luau runs these).
    table.insert(lang_hooks, status)
    table.insert(lang_hooks, render)
    table.insert(lang_hooks, show_usage)
    show_usage()
    every(60000, show_usage)
    local waiting = #NAMES
    for i, name in ipairs(NAMES) do
        run("which", { name }, function(_, code)
            have[i] = code == 0
            fact["ask_have." .. (i - 1)] = have[i]
            waiting = waiting - 1
            if waiting == 0 then
                if not have[state.backend] then
                    for j = 1, 4 do if have[j] then state.backend = j; break end end
                    fact.ask_backend = state.backend - 1
                    show_chat(state.backend)
                    render()
                end
                status()
                if have[2] then load_models() end
                poll_usage()
            end
        end)
    end
end
