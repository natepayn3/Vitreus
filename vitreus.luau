-- The brightness service reads the backlight straight from sysfs, but setting
-- it shells out to brightnessctl - so a real backlight can still report a
-- level with nothing able to move it, if the binary itself is missing.
run("which", { "brightnessctl" }, function(_, code)
    fact.bright_avail = code == 0
end)

-- Workspaces only: what moves is moved by the renderer.
ws_urgent = {}
addon_scenes = {}                          -- the sockets of the running add-ons (logic/addons.luau), told the palette, the bar's room, the look and the weather
lang_hooks = {}                            -- what must be written again when the language changes (logic/language.luau runs it; a module adds with `table.insert`)

-- Umbriel numbers each monitor's workspaces from 1, so two of them share an `id`: the bar keeps the ones of the monitor it
-- follows (its own, or the one with the keyboard when it is on every monitor, as under pleamar-wm). Hyprland's ids are one set
-- for the whole session: there, all of them.
ws_last = nil                              -- the last `workspaces` report, told again when the monitor the bar follows changes
ws_follow = ""                             -- that monitor's name, from the `window` service (the one with the focus)
ws_marks_hooks = {}                        -- logic/ws_marks.luau leaves `umb_sync` here, to read Umbriel's workspace floor once the session is known
function ws_apply()
    local w = ws_last
    if not w then return end
    local mine = bar_mon and bar_mon.name
    if fact.wm_umb then
        if mine == nil or mine == "all" then
            -- The monitor with the keyboard first (the focused window's, from the `window` service: the one signal that says
            -- which of two monitors each numbering from 1 it is). With no window focused, the one whose active workspace is
            -- the one the service says is in view.
            if ws_follow ~= "" then
                mine = ws_follow
            else
                for _, d in ipairs(w.list) do
                    if d.active and d.id == w.active then mine = d.monitor; break end
                end
            end
        end
    end
    local busy, nwin = {}, {}
    for _, d in ipairs(w.list) do
        if not fact.wm_umb or mine == nil or d.monitor == mine then busy[d.id] = d.windows > 0; nwin[d.id] = d.windows end
    end
    for i = 1, 10 do fact["ws." .. i .. ".busy"] = busy[i] or false; fact["ws." .. i .. ".n"] = nwin[i] or 0 end
    -- The one in view on the bar's own monitor (Umbriel numbers each one from 1, and the service's `active` is the focused
    -- monitor's): a bar on the monitor beside must not light the other's.
    local shown = w.active
    if fact.wm_umb and mine then
        for _, d in ipairs(w.list) do if d.active and d.monitor == mine then shown = d.id; break end end
    end
    fact["ws.active"] = shown
    -- No window on the workspace in view (one that is not in the list at all is empty too): see `ws_empty` in the scene.
    fact.ws_empty = not busy[shown]
    -- Going to a workspace answers whatever was asking for attention on it. (Globals: this chunk is at Luau's limit of locals.)
    if ws_urgent[w.active] then ws_urgent[w.active] = nil; fact["ws." .. w.active .. ".urgent"] = false end
end
sys.watch("workspaces", function(w) ws_last = w; ws_apply() end)
-- Which monitor has the focus: what the bar follows when it is on every monitor (Umbriel numbers each monitor's workspaces from 1).
sys.watch("window", function(w) local m = w.monitor or ""; if m ~= ws_follow then ws_follow = m; ws_apply() end end)
-- Starting a program "on the desktop" (not as this shell's child). On Hyprland that is its own `exec_cmd`, so the program comes from the
-- compositor; Hyprland's environment says whether this is Hyprland. On any other desktop (pleamar-wm) there is no such command, and the
-- program is started directly, in a session of its own. Either way it has ~/.local/bin on its PATH, which Hyprland's has not.
on_hyprland = false                       -- (globals, not locals: this chunk is at Luau's limit of 200 locals)
run("printenv", { "HYPRLAND_INSTANCE_SIGNATURE" }, function(out, code)
    on_hyprland = code == 0 and (out or "") ~= ""
    -- The Settings show the Hyprland page on Hyprland and the Pleamar-WM one anywhere else (as the rest of this file takes it: no Hyprland means pleamar-wm).
    fact.wm_hypr = on_hyprland
    fact.wm_pwm = not on_hyprland
    -- niri: its environment says so (NIRI_SOCKET). Neither the Hyprland page nor the Pleamar-WM one is in the Settings there, and the windows and workspaces are asked of
    -- `hyprctl`, which is pleamar-wm/hyprctl-niri's answer in Hyprland's words (see below).
    if not on_hyprland then
        run("printenv", { "NIRI_SOCKET" }, function(o, c)
            on_niri = c == 0 and (o or "") ~= ""
            if on_niri then fact.wm_pwm = false; fact.wm_niri = true end
        end)
        -- Umbriel: its own socket is in the environment of what it starts. It keeps the
        -- windows out of the bar's way with `layout.struts` (one number a side, for the
        -- session), so the shell tells it the room instead of keeping it with a reserved
        -- strip: a `reserve` is a plain number and cannot follow the bar's size, and this
        -- bar is not always at 100 % (`umb_room_sync`, below).
        run("printenv", { "UMBRIEL_SOCKET" }, function(o, c)
            on_umb = c == 0 and (o or "") ~= ""
            if on_umb then
                fact.wm_pwm = false; fact.wm_umb = true
                after(800, function() if ws_marks_hooks.umb_sync then ws_marks_hooks.umb_sync() end end)
                run("umbriel", { "config", "get", "layout.gap" }, function(g)
                    local n = tonumber((g or ""):match("%-?[%d.]+"))
                    if n then umb_gap = n end
                end)
                after(1200, function() if wm_frame_sync then wm_frame_sync() end end)
            end
        end)
    end
end)
on_niri = false
on_umb = false
umb_gap = 8
-- Asking one of our other scenes (the lock screen, the desktop clock and system monitor) for several of its values at once. `pleamar --say`
-- answers one question per command, and starting a command from this shell costs about 30 ms, so a settings page that asked ten questions froze
-- the shell for a third of a second each time it opened. A scene listens on a socket and answers one line per line it is sent, in order: one
-- `socat` carries all the questions. `done` gets the answers (a list, in the order asked), or nothing when the scene does not answer.
rt_dir = "/run/user/1000"
run("printenv", { "XDG_RUNTIME_DIR" }, function(out, code) if code == 0 and (out or ""):match("%S") then rt_dir = (out:gsub("%s+$", "")) end end)
-- Where the other scenes' sockets are: `pleamar` on Hyprland, and `pleamar-<display>` under pleamar-wm (WAYLAND_DISPLAY is `pleamar-1` there). The
-- old folder is still there after a Hyprland session, with sockets nobody listens on. A table, asked once: a global would keep its value from load.
sock_dir = { dir = nil }
function with_sock_dir(fn)
    if sock_dir.dir then return fn(sock_dir.dir) end
    run("printenv", { "WAYLAND_DISPLAY" }, function(out, code)
        local d = (out or ""):gsub("%s+$", "")
        sock_dir.dir = rt_dir .. ((code == 0 and d:match("^pleamar")) and ("/pleamar-" .. d) or "/pleamar")
        fn(sock_dir.dir)
    end)
end
-- Commands that get no answer (`fact x y`): all down one connection, which is let go a moment after.
function say_batch(scene, cmds)
    if #cmds == 0 then return end
    with_sock_dir(function(dir)
        local id = spawn("socat", { "-t1", "-", "UNIX-CONNECT:" .. dir .. "/" .. scene .. ".sock" }, function() end, function() end, { stdin = "open" })
        write(id, table.concat(cmds, "\n") .. "\n")
        after(500, function() kill(id, "term") end)
    end)
end
function say_many(scene, cmds, done)
    with_sock_dir(function(dir)
        local got, finished, id = {}, false, nil
        local function finish(ok)
            if finished then return end
            finished = true
            if id then kill(id, "term") end
            done(ok and got or nil)
        end
        id = spawn("socat", { "-t1", "-", "UNIX-CONNECT:" .. dir .. "/" .. scene .. ".sock" },
            function(line) got[#got + 1] = line; if #got >= #cmds then finish(true) end end,
            function() finish(false) end, { stdin = "open" })
        write(id, table.concat(cmds, "\n") .. "\n")
        after(2500, function() finish(false) end)
    end)
end
-- `hyprctl monitors -j`, shared. The bar's monitors, the scene's monitor height and the Display page's watch each started it on their own
-- timer, every four or five seconds. A caller that can use an answer up to `max_age` seconds old gets the last one, and one already on
-- its way is waited for instead of starting another; with 0 it is always asked again.
-- `fed`: bin/vitreus-watch is saying when the monitors change (under pleamar-wm, see `watchd`), and the answer was asked after the last change:
-- it is good until the next one (and asked again after two minutes all the same). A caller that says 0 still always asks.
mon_cache = { out = nil, code = nil, at = -1, waiting = nil, fed = false }
function hypr_monitors(max_age, cb)
    local c = mon_cache
    if c.out and max_age > 0 and os.time() - c.at <= (c.fed and 120 or max_age) then return cb(c.out, c.code) end
    -- (one who says 0 wants an answer asked after now: joined to a call already on its way, it got one from before the change it was asking
    -- about, and `fed` then trusted that for two minutes. Those wait for the call after this one.)
    if c.waiting and max_age <= 0 then c.next = c.next or {}; table.insert(c.next, cb); return end
    if c.waiting then table.insert(c.waiting, cb); return end
    mon_cache.ask({ cb })
end
function mon_cache.ask(list)
    local c = mon_cache
    c.waiting = list
    run("hyprctl", { "monitors", "-j" }, function(out, code)
        c.out, c.code, c.at = out, code, os.time()
        local w, nx = c.waiting, c.next
        c.waiting, c.next = nil, nil
        for _, f in ipairs(w) do f(out, code) end
        if not nx then return end
        if c.waiting then          -- (one of those just told has asked again already: these go with it, it is after the change too)
            for _, f in ipairs(nx) do table.insert(c.waiting, f) end
        else
            mon_cache.ask(nx)
        end
    end)
end
-- The monitors' names by id (`[0] = "DP-1"`) from what `hyprctl monitors` answered: Hyprland's JSON, or pleamar-wm's (a newer one answers
-- JSON to `-j`, an older one its own text, "Monitor <name> (ID 1):"). The parts that only read the text left the bar no room under a newer one.
function mon_names(out)
    local names = {}
    if not out then return names end
    local ok, list = pcall(json.decode, out)
    if ok and type(list) == "table" then
        for _, m in ipairs(list) do
            if m.name and tonumber(m.id) then names[tonumber(m.id)] = tostring(m.name) end
        end
    else
        for name, id in out:gmatch("Monitor (%S+) %(ID (%d+)%)") do names[tonumber(id)] = name end
    end
    return names
end
function exec_on_desktop(cmd)
    local line = 'export PATH="$HOME/.local/bin:$PATH"; ' .. cmd
    if on_hyprland then
        local quoted = (string.format("%q", line):gsub("\\\n", "\\n"))
        run("hyprctl", { "dispatch", "hl.dsp.exec_cmd(" .. quoted .. ")" }, function() end)
    else
        -- What the bar starts gets the bar's environment, and the bar's is whatever started it: restarted from a terminal, it carried that
        -- terminal's (SHELL=/bin/bash, TERM, GHOSTTY_*, an agent's CLAUDE_*), so Ghostty from the dock opened bash, not the login shell, and
        -- vitfetch (in config.fish) never showed. The login shell from passwd, and no terminal leftovers.
        local clean = [[unset TERM TERM_PROGRAM TERM_PROGRAM_VERSION COLORTERM TERMINFO SHLVL STARSHIP_SESSION_KEY STARSHIP_SHELL GIT_EDITOR ]]
            .. [[AI_AGENT NoDefaultCurrentDirectoryInExePath COREPACK_ENABLE_AUTO_PIN; ]]
            .. [[for v in $(env | sed -n 's/^\(GHOSTTY_[A-Za-z0-9_]*\|KITTY_[A-Za-z0-9_]*\|CLAUDE[A-Za-z0-9_]*\)=.*/\1/p'); do unset "$v"; done; ]]
            .. [[s=$(getent passwd "$(id -un)" | cut -d: -f7); [ -x "$s" ] && export SHELL="$s"; ]]
        -- (`output = false`: what the program writes is not waited for. Collected, the bar held a pipe to every program it started for as long as
        -- that program lived, kept all it printed, and a bar that restarted left the program writing into a shut pipe, which ends it)
        run("setsid", { "-f", "sh", "-c", clean .. line }, function() end, { output = false })
    end
end
-- A program whose entry says `Terminal=true` (htop, a text editor) is started in a terminal: the desktop's own choice first, then whichever is there.
function in_terminal(cmd)
    return 't=$(command -v xdg-terminal-exec kitty foot ghostty alacritty wezterm konsole gnome-terminal xterm | head -n1); '
        .. '[ -n "$t" ] || { notify-send -a Vitreus "No terminal to open it in" "Install a terminal (kitty, foot, alacritty…) to start programs that need one"; exit 1; }; '
        .. 'case "$t" in *xdg-terminal-exec|*kitty|*foot) exec "$t" ' .. cmd .. ' ;; *gnome-terminal) exec "$t" -- ' .. cmd
        .. ' ;; *wezterm) exec "$t" start -- ' .. cmd .. ' ;; *) exec "$t" -e ' .. cmd .. ' ;; esac'
end
-- A desktop scene that is not needed now is stopped for good (`rel`: its .plm under the shell's folder, e.g. "cursortrail/cursortrail.plm"): its keeper
-- first, or the keeper starts it again, then the scene. A scene that waits, drawing nothing, still costs its 60 to 70 MB.
function scene_stop(rel)
    run("pkill", { "-f", "vitreus-keep .*/vitreus/" .. rel }, function()
        run("pkill", { "-f", "^([^ ]*/)?pleamar --scene .*/vitreus/" .. rel }, function() end)
    end)
end
-- Says `cmds` to a scene just started, once it answers (every 300 ms, for up to 9 s): a fixed wait was either too short on a busy start or a
-- needless pause on a quick one.
function scene_say_when_up(name, cmds, tries)
    tries = tries or 0
    local args = { "--say", name }
    for _, c in ipairs(cmds) do args[#args + 1] = c end
    run("pleamar", args, function(out, code)
        local up = code == 0 and (out or ""):find("?", 1, true) ~= 1
        if not up and tries < 30 then after(300, function() scene_say_when_up(name, cmds, tries + 1) end) end
    end)
end
-- Under pleamar-wm there is no `workspaces` service (it comes from Hyprland); the window manager is a scene, so its workspaces are asked of
-- it over its socket: which one is shown, and which one each window is on.
-- bin/vitreus-watch: one small program that stays running and says a line when something it watches changes, instead of a command started
-- on a timer to learn that nothing did. What it watches is `watchd.conf` (its lines are explained at the top of its source), and each line it
-- says goes to `watchd.subs[name]` as its fields; `nil` when it has ended, so whoever listens goes back to asking for itself. Started once,
-- after everyone has said what they want (`watchd_start`, below with the workspaces). Not installed, it is tried again less and less often.
watchd = { conf = {}, subs = {}, wait = 5000, started = false }
function watchd_start()
    if watchd.started or #watchd.conf == 0 then return end
    watchd.started = true
    local function start()
        local ok = pcall(spawn, "vitreus-watch", {}, function(line)
            if type(line) ~= "string" then return end
            local f = {}
            for v in (line .. "\t"):gmatch("(.-)\t") do f[#f + 1] = v end
            local to = watchd.subs[table.remove(f, 1) or ""]
            if to then watchd.wait = 5000; to(f) end
        end, function()
            for _, to in pairs(watchd.subs) do to(nil) end
            after(watchd.wait, start)
            watchd.wait = math.min(600000, watchd.wait * 2)
        end, { input = table.concat(watchd.conf, "\n") .. "\n" })
        if not ok then for _, to in pairs(watchd.subs) do to(nil) end end
    end
    start()
end
function wm_get(name, done) run("pleamar", { "--say", "wm", "get " .. name }, function(out) done(tonumber((out or ""):match("%-?[%d.]+")) or ((out or ""):match("true") and 1) or ((out or ""):match("false") and 0) or nil) end) end
desk_seen = nil                          -- the last count of right presses on the bare desktop that was looked at
bar_mon = { name = nil, set = nil }      -- the monitor the bar is on ("all" for two), and the set of the names of the ones it is on; set by logic/bar_monitors.luau
-- The questions are the same every time: made once (`wm_q`, a global table: this chunk is at Luau's limit of locals). `wm_q.live` is whether
-- bin/vitreus-watch is the one asking (it holds the connections open and says only what changed), and `wm_q.last` what it last said.
wm_q = { cmds = nil, slots = 16, desk_at = 0, app_at = 0, vit_at = 0, live = false, last = nil, icons = nil, on_vit = nil, vit = nil, mons = nil, ticks = 0 }
function wm_asks()
    if wm_q.cmds then return wm_q.cmds end
    -- One connection for every question (`say_many`): a `pleamar --say` process for each one, ten times a second, was what made the shell stutter.
    -- The workspace shown is per monitor: the bar's own, which is the one named in its `screens:` (the order of pleamar-wm's monitors is
    -- the order `hyprctl monitors` gives them: "Monitor <name> (ID 1)"), or the one the pointer is on when the bar is on all of them.
    local cmds = { "get mon", "get win.shown.0", "get win.shown.1", "get win.shown.2", "get win.shown.3" }
    -- (pleamar-wm has 16 window slots, `windows win max 16`: only the first six were asked, so a workspace holding only later windows showed empty)
    local slots = wm_q.slots
    for i = 0, slots - 1 do cmds[#cmds + 1] = "get win." .. i .. ".open" end
    for i = 0, slots - 1 do cmds[#cmds + 1] = "get win." .. i .. ".workspace" end
    wm_q.desk_at = 6 + 2 * slots
    -- (the four after the windows) a right press on the bare desktop, which the window manager's scene counts: the desktop menu opens where it was (see `desk_n` in wm/session.plm)
    for _, k in ipairs({ "desk_n", "desk_x", "desk_y", "desk_mon" }) do cmds[#cmds + 1] = "get " .. k end
    -- (last, so nothing before them moves: each window's program, for the workspaces' icons, logic/ws_marks.luau)
    wm_q.app_at = #cmds + 1
    for i = 0, slots - 1 do cmds[#cmds + 1] = "get win." .. i .. ".app" end
    -- (and whether the window manager still has what this shell chose for it: its scene forgets when it is read in again, see `wm_q.on_vit`)
    cmds[#cmds + 1] = "get vit"
    wm_q.vit_at = #cmds
    wm_q.cmds = cmds
    return cmds
end
function wm_workspaces()
    say_many("wm", wm_asks(), function(r) if r then wm_apply(r) end end)
end
-- What the window manager answered (`r`, in the order of `wm_asks`), put on the bar.
function wm_apply(r)
    local slots, desk_at = wm_q.slots, wm_q.desk_at
    hypr_monitors(30, function(mons)
        local name = bar_mon.name
        local idx = nil
        if name and name ~= "all" and mons then
            for id, n in pairs(mon_names(mons)) do if n == name then idx = id end end
        end
        do
            local n = idx or tonumber((r[1] or ""):match("%d+")) or 0
            local shown = tonumber((r[2 + n] or ""):match("%-?[%d.]+"))
            if shown and fact["ws.active"] ~= shown then fact["ws.active"] = shown end
            -- Windows take slots 0 to 15 (`win.count` is only the ones on the shown workspace).
            local busy, nwin = {}, {}
            for i = 0, slots - 1 do
                if (r[6 + i] or ""):match("true") then
                    local w = tonumber((r[6 + slots + i] or ""):match("%-?[%d.]+"))
                    if w then busy[w] = true; nwin[w] = (nwin[w] or 0) + 1 end
                end
            end
            for k = 1, 10 do
                local v = busy[k] or false
                if fact["ws." .. k .. ".busy"] ~= v then fact["ws." .. k .. ".busy"] = v end
                if fact["ws." .. k .. ".n"] ~= (nwin[k] or 0) then fact["ws." .. k .. ".n"] = nwin[k] or 0 end
            end
            -- (the scene's `ws_empty` was only ever set on Hyprland and niri: here it stayed as it started)
            local empty = not (shown and busy[shown])
            if fact.ws_empty ~= empty then fact.ws_empty = empty end
            local dn = tonumber((r[desk_at] or ""):match("%-?[%d.]+"))
            if dn then
                -- (the window manager's facts start from 0 again when its scene is read in again: that is not a press)
                if desk_seen ~= nil and dn > 0 and dn ~= desk_seen then
                    local x, y, m = tonumber((r[desk_at + 1] or ""):match("%-?[%d.]+")) or 0, tonumber((r[desk_at + 2] or ""):match("%-?[%d.]+")) or 0, tonumber((r[desk_at + 3] or ""):match("%-?[%d.]+")) or 0
                    -- (the desktop editor, desktopedit/, is what a right press opens; it is started if it is not running)
                    -- (the window manager numbers the monitors its own way: the editor is told the name too, and finds its own copy on it)
                    local ecmds = { "text emon_name " .. (mon_names(mons)[math.floor(m)] or ""), "fact emon " .. math.floor(m), "fact open true" }
                    local function say_editor(cb) run("pleamar", { "--say", "desktopedit", table.unpack(ecmds) }, cb) end
                    say_editor(function(_, code)
                        if code ~= 0 then
                            exec_on_desktop('vitreus-keep "${XDG_CONFIG_HOME:-$HOME/.config}/pleamar/shells/vitreus/desktopedit/desktopedit.plm"')
                            scene_say_when_up("desktopedit", ecmds)
                        end
                    end)
                end
                desk_seen = dn
            end
        end
    end)
end
-- niri: its workspaces (one list on each monitor, numbered from 1) are asked of `hyprctl workspaces -j`, which pleamar-wm/hyprctl-niri answers from `niri msg`. The
-- one on the bar's monitor (or the focused one when the bar is on all of them) is the one shown; a workspace is busy when a window is on it.
function niri_workspaces()
    run("hyprctl", { "workspaces", "-j" }, function(out, code)
        if code ~= 0 or not out then return end
        local ok, list = pcall(json.decode, out)
        if not ok or type(list) ~= "table" then return end
        local want = bar_mon.name
        local mine = false
        if want ~= nil and want ~= "all" then for _, w in ipairs(list) do if w.monitor == want then mine = true end end end      -- (a name that is not plugged in: the focused monitor's)
        local active, busy, nwin = nil, {}, {}
        for _, w in ipairs(list) do
            if (not mine or w.monitor == want) and (w.windows or 0) > 0 then busy[w.id] = true; nwin[w.id] = w.windows end
            if w.active and ((mine and w.monitor == want) or (not mine and w.focused)) then active = w.id end
        end
        if active and fact["ws.active"] ~= active then fact["ws.active"] = active end
        for k = 1, 10 do
            local v = busy[k] or false
            if fact["ws." .. k .. ".busy"] ~= v then fact["ws." .. k .. ".busy"] = v end
            if fact["ws." .. k .. ".n"] ~= (nwin[k] or 0) then fact["ws." .. k .. ".n"] = nwin[k] or 0 end
        end
        local empty = not (active and busy[active])
        if fact.ws_empty ~= empty then fact.ws_empty = empty end
    end)
end
after(1500, function()
    if on_niri then every(1000, niri_workspaces); watchd_start()
    elseif not on_hyprland then
        -- (not Hyprland and not niri was taken to be pleamar-wm: on any other compositor this was a `socat` to a missing socket twice a second, for ever)
        with_sock_dir(function(dir)
            run("ls", { dir .. "/wm.sock" }, function(_, code)
                if code ~= 0 then return watchd_start() end
                -- bin/vitreus-watch asks instead, ten times a second down connections it keeps, and says a line when an answer changes: the
                -- `socat` twice a second was a third of every program this desktop started. Without it (not built), the timer asks as before.
                local conf = { "sock wm 100 21 " .. dir .. "/wm.sock" }
                for _, c in ipairs(wm_asks()) do conf[#conf + 1] = "ask " .. c end
                watchd.conf[#watchd.conf + 1] = table.concat(conf, "\n")
                watchd.subs.wm = function(f)
                    if not f or f[1] == "-" then
                        wm_q.live = false
                        if wm_q.icons then wm_q.icons(nil) end
                        return
                    end
                    wm_q.live, wm_q.last = true, f
                    wm_apply(f)
                    if wm_q.icons then wm_q.icons(f, 6, 6 + wm_q.slots, wm_q.app_at) end
                    local vit = f[wm_q.vit_at]
                    if wm_q.on_vit and vit ~= wm_q.vit then wm_q.vit = vit; wm_q.on_vit(vit) end
                end
                -- The monitors: the window manager keeps a file that says which there are, where, turned how, and which has the focus. When
                -- those lines change `hyprctl monitors` is asked once, and until they do its last answer is good (`mon_cache.fed`).
                watchd.conf[#watchd.conf + 1] = "file mon 250 " .. dir .. "/desktop\nkeep monitor \nkeep turn "
                watchd.subs.mon = function(m)
                    mon_cache.fed = false
                    if not m then return end
                    -- (which monitor has the focus is the eighth word of its line: that moving is not a monitor changing, for the frame's room)
                    local where = {}
                    for i, l in ipairs(m) do where[i] = (l:gsub("^(monitor %S+ %S+ %S+ %S+ %S+ %S+) %S+", "%1")) end
                    where = table.concat(where, "|")
                    local moved = where ~= wm_q.mons
                    wm_q.mons = where
                    hypr_monitors(0, function()
                        mon_cache.fed = true
                        if moved and wm_frame_sync then wm_frame_sync() end
                    end)
                end
                every(500, function() if not wm_q.live then wm_workspaces() end end)
                -- (the bar moved to another monitor: the same answers, read for that one)
                every(3000, function() if wm_q.live and wm_q.last then wm_apply(wm_q.last) end end)
                watchd_start()
            end)
        end)
    else
        watchd_start()
    end
end)
function goto_workspace(i)
    if on_hyprland or on_umb then sys.call("workspaces.focus", i)
    elseif on_niri then run("hyprctl", { "dispatch", "hl.dsp.focus({ workspace = " .. tonumber(i) .. " })" }, function() niri_workspaces() end)
    else run("pleamar", { "--say", "wm", "emit workspace " .. tonumber(i) }, function() wm_workspaces() end) end
end
on("go", goto_workspace)
-- From the overview: the overview holds the keyboard while it is open, and when it lets go Hyprland gives the focus back to the window
-- you came from, which would take you straight back. So it closes first and the switch comes once it has let go.
on("ov_go", function(i) after(250, function() goto_workspace(i) end) end)

-- The clock, written the way it is read here: 12 hours with am/pm (or 24, Settings > Bar), and the long date.
-- The two tables are the English names, which are the keys of the translation rows (`lang/es/ui-logic.plm`): `tr` gives the language's,
-- and the place where the name sits in the date is a row with slots, so the order changes with the language too.
local days = { [0] = "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
local months = { "January", "February", "March", "April", "May", "June", "July",
                 "August", "September", "October", "November", "December" }
--  The bar's day and the clock card's month, short and in caps (MON, DEC); their rows are the English ones (LUN, DIC are the Spanish):
--  shortened here rather than in Luau, whose `upper` leaves an accented letter alone (MIéRCOLES). A table, not a local: this file is at Luau's limit of 200 locals.
clk_abbr = { day = { [0] = "SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT" },
             mon = { "JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC" } }

-- A time of day and a number are written one way everywhere but in the clocks with a setting of their own (the bar, the lock screen,
-- the desktop clock, the greeter). A time is in 24 hours when Settings > Bar > "24-hour clock" says so, or when the session writes it
-- so (`date +%p` is empty: that locale has no am/pm); the decimal mark is the session's (`locale decimal_point`: LC_NUMERIC, not the
-- language of the words). Both are asked at the start and now and then (a changed locale or setting), and what is written once is
-- written again through `lang_hooks` when either changes (`fmt_changed`). Globals, for the modules to call and because this file is
-- at Luau's limit of 200 locals; `fmt` is written only here and read only inside these functions (a module would read a stale copy).
local clk24, clk_last = false, nil
fmt = { dec = "." }
function clock_24() return clk24 or bar_clk.c24 == true end
-- `style`: nil "9:05 PM", "lower" "9:05 pm", "tight" "9:05pm", "hour" "9p"; in 24 hours "21:05", and "21" for "hour".
function clock_text(h, m, style)
    h, m = math.floor(h) % 24, math.floor(m or 0) % 60
    if clock_24() then return style == "hour" and string.format("%02d", h) or string.format("%02d:%02d", h, m) end
    local h12 = h % 12
    if h12 == 0 then h12 = 12 end
    if style == "hour" then return h12 .. (h < 12 and "a" or "p") end
    if style == "tight" then return string.format("%d:%02d%s", h12, m, h < 12 and "am" or "pm") end
    if style == "lower" then return string.format("%d:%02d %s", h12, m, h < 12 and "am" or "pm") end
    return string.format("%d:%02d %s", h12, m, h < 12 and "AM" or "PM")
end
-- `string.format`, with the session's decimal mark between the digits ("31,3 GB"). For what is read, never for a command's argument.
function num_text(f, ...)
    local s = string.format(f, ...)
    if fmt.dec == "." then return s end
    return (s:gsub("(%d)%.(%d)", function(a, b) return a .. fmt.dec .. b end))
end
local function dash_time(c)
    local h12 = c.hour % 12
    if h12 == 0 then h12 = 12 end
    local c24 = clock_24()
    text.dsh_hh = c24 and string.format("%02d", c.hour) or tostring(h12)
    text.dsh_ap = c24 and "" or (c.hour < 12 and "AM" or "PM")
    fact.dsh_ap_on = not c24
    text.dsh_m1 = string.format("%d", math.floor(c.minute / 10))
    text.dsh_m2 = string.format("%d", c.minute % 10)
end
function fmt_changed()
    fact.clk_24 = clock_24()
    bar_clk_paint()
    for _, fn in ipairs(lang_hooks) do
        local ok, err = pcall(fn)
        if not ok then log("format · a hook could not rewrite its texts:", err) end
    end
end
local function clk_detect()
    run("date", { "+%p" }, function(out)
        local v = tostring(out or ""):match("%S") == nil
        if v ~= clk24 then clk24 = v; fmt_changed() end
    end)
    run("locale", { "decimal_point" }, function(out, code)
        local d = tostring(out or ""):match("%S+")
        if code == 0 and d and d ~= fmt.dec then fmt.dec = d; fmt_changed() end
    end)
end
clk_detect()
every(600000, clk_detect)

-- The bar's clock reads what Settings > Bar > "24-hour clock" says: 12 hours with am/pm (the default) or 24 (23:05).
-- `bar_clk` is a global table, and `bar_clk_paint` a global function, because this file is at Luau's limit of 200 locals:
-- logic/bar_clock.luau keeps the choice in bar-clock.json, sets `bar_clk.c24`, and repaints at once through it.
bar_clk = { c24 = false, c = nil }
function bar_clk_paint(c)
    c = c or bar_clk.c      -- (`c` is nil from logic/bar_clock.luau: a module reads a global table as it was at load, so it hands no payload)
    if not c then return end
    bar_clk.c = c
    clk_last = c
    local h = c.hour % 12
    if h == 0 then h = 12 end
    local trf = require("logic/i18n")()
    text.clock12 = string.format("%d:%02d %s", h, c.minute, c.hour < 12 and "am" or "pm")
    -- The bar clock's three parts: the hour (two digits in 24 hours), the minutes, and am/pm (faded out in 24).
    text.clock_h = bar_clk.c24 and string.format("%02d", c.hour) or tostring(h)
    text.clock_mm = string.format(":%02d", c.minute)
    text.clock_mn = string.format("%02d", c.minute)     -- for the clock stacked down the left bar
    text.bar_ap = c.hour < 12 and "am" or "pm"     -- kept in 24 hours too: the scene fades it out (`bar_c24_pill`), and the column keeps its width
    text.bar_ap1 = c.hour < 12 and "a" or "p"
    text.bar_date = tr(clk_abbr.day[c.weekday])      -- just the day: MON
    text.datelong = trf("{day}, {month} {d}, {year}", { day = tr(days[c.weekday]), month = tr(months[c.month]), d = c.day, year = c.year })
    -- The dashboard's clock: the hour in the system's format, and the minute's two digits apart (they are set staggered).
    dash_time(c)
    -- The clock card's pieces.
    text.clock_hm = string.format("%d:%02d", h, c.minute)
    text.clock_ap = c.hour < 12 and "AM" or "PM"
    text.date_wd = days[c.weekday]:upper()
    text.date_md = tr(clk_abbr.mon[c.month]) .. " " .. c.day
end

sys.watch("clock", bar_clk_paint)

-- The player: whether there is one, and what the three buttons do.
-- cava listens to what is playing and prints one line per frame: 24 bars, 0..1000.
-- It only runs while something plays, and the bass is the mean of the low three.
local cava = nil
local last = 0
local spec_last = {}
local watching = false      -- the player's panel is open: when the equalizer is worth feeding (or while its card floats, `eq_float`)
function fw_on() return fact.fw_on == true or fact.fw_on == 1 end    -- the bottom frame rises into waves with the music (`fw_on`: Frame layout)
-- the media card is floating on the desktop, or the dashboard or the Desk's Home (its player) is showing the spectrum (a global: this chunk is at Luau's limit of locals)
function eq_float() return fact.mf_out == true or fact.mf_out == 1 or (fact.panel == "calendar" and fact.dash_tab == "dtab_med") or fact.dash_open == true or (fact.desk_open == true and fact.desk_tab == 6) end

-- cava wants its config as a file. It is kept here rather than in a file next to the scene, so
-- nothing depends on where Vitreus is installed: it is written into the scene's own data folder (where
-- `dnd.json` and `calendar.json` already live) and cava is pointed at it. That folder is
-- `$XDG_DATA_HOME/pleamar/vitreus`, or `$HOME/.local/share/pleamar/vitreus`, and the sandbox has no
-- `os.getenv`, so the environment is asked of the system once. A player that starts before the
-- answer arrives waits for it.
local CAVA_CONF = table.concat({
    "[general]", "bars = 24", "framerate = 60",
    "[input]", "method = pipewire",
    "[smoothing]", "noise_reduction = 25",     -- cava's own smoothing, low: the springs of `spec.s.*` (vitreus.plm) smooth what is drawn, and the bass keeps its spikes
    "[output]", "method = raw", "raw_target = /dev/stdout", "data_format = ascii",
    "ascii_max_range = 1000", "bar_delimiter = 59", "frame_delimiter = 10",
}, "\n") .. "\n"
local cava_conf = nil
local want_listen = false
local listen

local function conf_ready(base)
    base = (base or ""):gsub("%s+$", "")
    if base == "" then return false end
    cava_conf = base .. "/pleamar/vitreus/cava.conf"
    if want_listen then listen() end
    return true
end
pcall(sys.call, "files.write", "cava.conf", CAVA_CONF)
run("printenv", { "XDG_DATA_HOME" }, function(out, code)
    if code == 0 and conf_ready(out) then return end
    run("printenv", { "HOME" }, function(home)
        conf_ready((home or ""):gsub("%s+$", "") .. "/.local/share")
    end)
end)

listen = function()
    want_listen = true
    if cava or not cava_conf then return end
    -- `mine` is this run of cava: one that was asked to stop can still print a last line, and its exit can arrive
    -- after a new one has started, so neither may touch what the new one is doing.
    local mine
    mine = spawn("cava", { "-p", cava_conf }, function(line)
        if cava ~= mine then return end
        local b = {}
        for v in string.gmatch(line, "(%d+);") do b[#b + 1] = tonumber(v) / 1000 end
        if #b < 2 then return end
        local bass = math.min(1, (b[1] + b[2] + (b[3] or 0)) / 3)
        -- the equalizer in the media card: only worth sending while that panel is showing
        if watching or eq_float() or fw_on() then
            for i = 1, 24 do
                local v = math.min(1, b[i] or 0)
                if math.abs(v - (spec_last[i] or 0)) > 0.02 then
                    spec_last[i] = v
                    fact["spec." .. (i - 1)] = v
                end
            end
        end
        -- only report when it moved enough to be seen: the renderer springs the rest
        if math.abs(bass - last) > 0.03 then
            last = bass
            fact.bass = bass
        end
    end, function() if cava == mine then cava = nil end end,
    -- cava asks PipeWire for 512/48000: joining, it dropped the whole graph's quantum mid-stream (2048 -> 512 with a remote-desktop
    -- stream playing), and the sound playing then (the panel chime, opening the player) took a step, a click. Asking for more than the
    -- graph's largest quantum means cava never pulls it down: it takes whatever the graph already runs at.
    { env = { PIPEWIRE_LATENCY = "8192/48000" } })
    cava = mine
end

local function hush()
    want_listen = false
    -- Asked to stop, not killed: pleamar only collects (wait()s for) a process that leaves by itself, so a plain
    -- `kill` leaves a zombie behind every time (measured: 22 of them after less than an hour).
    if cava then kill(cava, "term"); cava = nil end
    last = 0
    fact.bass = 0
    for i = 1, 24 do spec_last[i] = 0; fact["spec." .. (i - 1)] = 0 end
end

-- cava only runs while what it feeds is on screen: the bar's swell on the beat, which only the Island layout
-- has (in the Frame layout the bar is the frame, and `pv` is 0), and the equalizer in the player's panel. Left
-- running in the Frame layout it kept the `pulse` spring moving for nothing, and so the whole scene painting at the
-- monitor's rate for as long as music played. The Island is the one layout that is not a frame: Segments and the
-- top and bottom frames are anchored at the top or the bottom too, and with a panel open (60 fps) the beat kept
-- the screen-wide glass painting at about 23 fps. (Globals: this chunk is at Luau's limit of locals.)
cava_playing = false
game_fx = { on = false }          -- Game mode (logic/gamemode.luau) sets `on`: nothing listens to the music while it is
function cava_want()
    -- The frame's slow ripple (`fr_wv`, wave.wgsl) is part of the audio visualiser: it runs while the visualiser is on and something plays, and not in Game
    -- mode. It used to have a switch of its own (Settings > Bar > Frame movement), and on it kept the clock turning and the whole screen-wide glass painting
    -- a dozen times a second forever: the shell never rested and the card never left its top clocks. Now it rests whenever the music does.
    fact.fr_wv = (not game_fx.on and cava_playing and fw_on()) and 1 or 0
    if game_fx.on then hush() return end
    if cava_playing and ((fact.bar_frame ~= true and fact.bar_beat ~= false and (fact.bar_anchor == "top" or fact.bar_anchor == "bottom")) or watching or eq_float() or fw_on()) then listen() else hush() end
end

-- The cover. Every player publishes it the same way (MPRIS `mpris:artUrl`), and
-- `playerctl` reads it: a local file (browsers write theirs into /tmp, mpv and VLC
-- point at the folder) or a link (Spotify and most streaming apps). A file is used
-- where it is; a link is fetched once into /tmp and cached under a name made from it.
local art_url = ""

local function hash(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
    return string.format("%08x", h)
end

local function unpercent(s)
    return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

-- The cover is drawn in a square tile and a picture is fitted inside its cell, so a wide one (a video's thumbnail, most
-- of them) would leave empty bands above and below: crop it to its middle square first.
local art_seq = 0
local function show_art(path)
    art_seq = art_seq + 1
    local mine = art_seq
    if path == "" then
        text.arturl = ""
        fact.art_on = false
        return
    end
    local sq = rt_dir .. "/vitreus-art-" .. hash(path) .. "-sq.png"   -- (the user's own runtime folder, not /tmp: a name anyone can work out, in a folder anyone can write to)
    run("magick", { path .. "[0]", "-gravity", "center", "-crop", "1:1", "+repage", "-resize", "256x256", sq }, function(_, code)
        if mine ~= art_seq then return end
        text.arturl = code == 0 and sq or path
        fact.art_on = true
    end)
end

-- The covers pile up in /tmp (memory) with every new song, one or two files each: every half hour, those not looked at for two hours go,
-- never the one on show. (No new local: this file is at Luau's limit of 200.)
every(30 * 60 * 1000, function()
    local cur = (text.arturl or ""):match("([^/]+)$") or "-"
    run("find", { rt_dir, "-maxdepth", "1", "-name", "vitreus-art-*", "-mmin", "+120", "-not", "-name", cur, "-delete" }, function() end)
end)
local function use_art(url)
    if url == art_url then return end
    art_url = url
    if url == "" then show_art("") return end
    if url:sub(1, 7) == "file://" then
        show_art(unpercent(url:sub(8)))
    elseif url:match("^https?://") then
        -- (the URL is whatever a player says: at most 16 MB of it lands in /tmp, which is memory, and a redirect stays on http(s))
        local path = rt_dir .. "/vitreus-art-" .. hash(url) .. ".img"
        run("curl", { "-fsSL", "--max-time", "8", "--max-filesize", "16M", "--proto-redir", "=http,https", "-o", path, url }, function(_, code)
            if art_url ~= url then return end
            -- A cover that could not be fetched: no cover, rather than the last song's for the whole of this one (and the next report may try again).
            if code == 0 then show_art(path) else art_url = ""; show_art("") end
        end)
    else
        show_art("")
    end
end

local function fetch_art(player)
    run("playerctl", { "-p", player, "metadata", "mpris:artUrl" }, function(out, code)
        local url = tostring(out or ""):gsub("%s+$", "")
        if code == 0 and url ~= "" then
            use_art(url)
        else
            -- the name the service gave may not be one playerctl knows: ask without it
            run("playerctl", { "metadata", "mpris:artUrl" }, function(out2, code2)
                use_art(code2 == 0 and (tostring(out2 or ""):gsub("%s+$", "")) or "")
            end)
        end
    end)
end

local song = ""
-- A live video's own clock: a browser reports a stream's position inside the segment it has at hand, and that went back to zero every 15 seconds. So for a
-- stream with no end the time shown is counted here, from when the song came up, a second at a time while it plays. (A global: this chunk is at Luau's limit of locals.)
mpl = { sec = 0 }

sys.watch("media", function(m)
    -- playerctld stays on the bus as a phantom player even with nothing open:
    -- it reports a player name but no title, so the name alone doesn't count.
    local has_media = m.player ~= "" and m.title ~= ""
    cava_playing = m.playing == true
    cava_want()
    -- Skipping a track, most players report no title for a moment between the two songs. Taking that as "no player" made the whole card vanish and come
    -- back, and the next song count as the first one (so no `trackchange`, and nothing of what a new song does). So a player that goes is only believed
    -- once it has stayed gone a second and a half; one that is back before that never left. (`mpl.gone` counts, so an older wait knows it was overtaken.)
    mpl.gone = (mpl.gone or 0) + 1
    if not has_media then
        local mine = mpl.gone
        after(1500, function()
            if mpl.gone ~= mine then return end
            fact.media_on = false
            song = ""
            use_art("")
        end)
        return
    end
    fact.media_on = true
    local now = m.player .. "|" .. tostring(m.title) .. "|" .. tostring(m.artist)
    if now ~= song then
        local first = song == ""
        song = now
        mpl.sec = 0
        fetch_art(m.player)
        -- players often publish the cover a moment after the title
        after(900, function() fetch_art(m.player) end)
        -- a browser fetches a video's thumbnail on its own time and can be several seconds: while this song has no cover yet, ask again
        -- (stopping as soon as one is there, or the song changes)
        for _, d in ipairs({ 2500, 6000, 12000, 25000 }) do
            after(d, function()
                if song == now and not fact.art_on then fetch_art(m.player) end
            end)
        end
        if not first then emit("trackchange") end
    end
end)
-- The seek row. MPRIS does not say where a song is as it plays, so while the player is open and something plays, `playerctl position` is read once
-- a second; the length comes with the song. A seek goes to the same player (or, if the name the service gave is not one playerctl knows, to whichever is).
local mp_player, mp_quiet = "", 0               -- `mp_quiet`: a seek was just asked for; readings wait, a player takes a moment to get there
local function mp_clock(sec)
    sec = math.max(0, math.floor((sec or 0) + 0.5))
    local h, m, s2 = sec // 3600, (sec % 3600) // 60, sec % 60
    if h > 0 then return string.format("%d:%02d:%02d", h, m, s2) end
    return string.format("%d:%02d", m, s2)
end
local function mp_show(pos)
    if (fact.mp_len or 0) <= 0 then pos = mpl.sec end       -- a stream with no end: our own count (see `mpl`)
    fact.mp_pos = pos
    text.mp_el = mp_clock(pos)
    if lyr_pos then lyr_pos(pos) end                     -- the lyrics on the cassette's side B follow it (logic/lyrics.luau)
end
-- Paused, the place is held where the first reading after the pause had it: Firefox (and Zen) say "Paused" yet keep counting their position on, and
-- the bar and side B's lyrics went on moving with nothing playing. `mpl.hold` is that place; playing again (or a seek, or another song) lets it go.
local function mp_take(v)
    if cava_playing then mpl.hold = nil mp_show(v) return end
    if not mpl.hold then mpl.hold = v end
    mp_show(mpl.hold)
end
local function mp_read()
    if mp_player == "" or mp_quiet > 0 then return end
    run("playerctl", { "-p", mp_player, "position" }, function(out, code)
        local v = code == 0 and tonumber((tostring(out or "")):match("[%d%.]+")) or nil
        if v then mp_take(v) return end
        run("playerctl", { "position" }, function(out2, code2)
            local w = code2 == 0 and tonumber((tostring(out2 or "")):match("[%d%.]+")) or nil
            if w then mp_take(w) end
        end)
    end)
end
every(1000, function()
    if (fact.mp_len or 0) <= 0 and fact.media_on and cava_playing then mpl.sec = mpl.sec + 1 end
    if ((fact.panel == "calendar" and fact.dash_tab == "dtab_med") or fact.mf_out or fact.dash_open == true) and fact.media_on and not fact.mp_drag then
        if (fact.mp_len or 0) <= 0 then mp_show(0) else mp_read() end
    end
end)
on("fact:panel", function(v) if v == "calendar" and fact.dash_tab == "dtab_med" then mp_read() end cava_want() end)
on("fact:dash_tab", function(v) if v == "dtab_med" and fact.panel == "calendar" then mp_read() end cava_want() end)
on("fact:mf_out", function(v)
    if eq_float() then mp_read() end
    cava_want()
end)
sys.watch("media", function(m)
    mp_player = m.player or ""
    -- the place to hold while paused is read as the pause comes, before the player's own count runs on (see `mp_take`)
    local key = mp_player .. "|" .. tostring(m.title) .. "|" .. tostring(m.artist)
    if m.playing == true or key ~= mpl.hold_key then mpl.hold = nil end
    mpl.hold_key = key
    if m.playing ~= true and not mpl.hold and (fact.mp_len or 0) > 0 then mp_read() end
    -- What is playing it, for the card's badge: the name the program gives itself over MPRIS ("Chrome", where its bus name says chromium for every browser
    -- of that family), and until that answers, or if it never does, its bus name without the instance and with a capital.
    if mp_player ~= mpl.src_of then
        mpl.src_of = mp_player
        local short = (mp_player:gsub("%.instance.*$", ""))
        text.wk_src = (short:gsub("^%l", string.upper))
        if mp_player ~= "" then
            -- the service names the player without its instance (chromium), and the bus name has it (chromium.instance1564587): playerctl lists the whole ones
            local asked = mp_player
            run("playerctl", { "-l" }, function(list, lcode)
                local bus = asked
                if lcode == 0 then
                    for line in tostring(list or ""):gmatch("[^\n]+") do
                        if line == asked or line:sub(1, #asked + 1) == asked .. "." then bus = line break end
                    end
                end
                run("busctl", { "--user", "get-property", "org.mpris.MediaPlayer2." .. bus, "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2", "Identity" }, function(out, code)
                    local id = code == 0 and tostring(out or ""):match('^s "(.-)"') or nil
                    if id and id ~= "" and mpl.src_of == asked then text.wk_src = id end
                end)
            end)
        end
    end
    local len = tonumber(m.length) or 0
    if len > 43200 then len = 0 end                       -- half a day or more is a stream with no real end (its "length" is a made-up number)
    fact.mp_len = len
    text.mp_tot = len > 0 and mp_clock(len) or ""
end)
on("mp_seek", function(f)
    if type(f) ~= "number" or (fact.mp_len or 0) <= 0 or mp_player == "" then return end
    local to = math.max(0, math.min(1, f)) * fact.mp_len
    mp_show(to)                                            -- the bar stays where it was let go, not where the last reading had it
    if not cava_playing then mpl.hold = to end             -- (paused, it is held there)
    mp_quiet = mp_quiet + 1
    after(1500, function() mp_quiet = math.max(0, mp_quiet - 1) end)
    local secs = string.format("%.2f", to)
    run("playerctl", { "-p", mp_player, "position", secs }, function(_, code)
        if code ~= 0 then run("playerctl", { "position", secs }, function() end) end
    end)
end)
on("mcmd", function(k)
    sys.call(k == 0 and "media.previous" or (k == 1 and "media.toggle" or "media.next"))
end)

-- The volume slider: the scene turns the pointer into 0..1, the mixer takes it.
-- A drag sends a value for every step of the pointer; each used to start its own call, and they queued up behind each other (the slider answered up to a second late). Now only
-- the latest value waits its turn: one call at most every 40 ms, and the last one always goes.
local function coalesced(service)
    local pending, busy = nil, false
    local function pump()
        if pending ~= nil then
            local v = pending
            pending = nil
            pcall(sys.call, service, v)   -- (a service that refuses, with no sound server or no brightnessctl, must not leave `busy` set: the slider was dead from then on)
            after(40, pump)
        else
            busy = false
        end
    end
    return function(v)
        pending = v
        if not busy then busy = true; pump() end
    end
end
on("setvol", coalesced("audio.volume"))
on("setbright", coalesced("brightness.level"))
on("setmic", coalesced("audio.input"))

-- An event's payload crosses over as a plain number (1/0), not a Luau
-- boolean, even for something written `not net.wifi` in the scene - and
-- these two services insist on a real true/false, not a 1 or a 0.
-- The Wi-Fi tile only names a Wi-Fi connection: `kind` is text, which the scene cannot compare.
-- `kind` is the machine's main connection, so with a cable plugged in it says "wired" even while Wi-Fi is
-- connected too; the tile asks whether any network in range is the one in use instead.
sys.watch("network", function(n)
    local joined = false
    for _, w in n.networks or {} do
        if w.active then joined = true; break end
    end
    fact.on_wifi = n.wifi == true and (joined or n.kind == "wifi")
end)

-- (Either can refuse: "BlueZ is not running" on a machine whose Bluetooth service is stopped.)
on("togglewifi", function(v)
    pcall(sys.call, "network.wifi", v == 1)
end)

on("togglebt", function(v)
    pcall(sys.call, "bluetooth.power", v == 1)
end)

-- Do Not Disturb, with a timer, and the notification history: one module. `dnd` is whether it is in effect,
-- either switched on by hand or by a timer that has not run out. Reading a fact back is not guaranteed to be a
-- boolean, so the logic keeps its own copies. The state is saved in `dnd.json` ({ manual, ends, len }); the
-- history in `notification-history.json`. pleamar's own history only holds what expired unseen, and Vitreus
-- handles every notification itself, so it keeps its own: every arrival goes in, including those Do Not
-- Disturb holds back (which is what a history is for).
local dnd = false
local dnd_manual = false
local dnd_until = 0                       -- the time a running timer ends, in seconds; 0 for none
local dnd_len = 0                         -- how many minutes it was set for: which chip is lit
local nt_hist = {}                        -- newest first: { app, title, body, t, id, icon, acts = { { key, label } }, open, seen }

-- Quiet hours and "silence while a window is fullscreen" (Settings > Notifications): Do Not Disturb that turns itself on. `DQ.active()` says whether either
-- is holding notifications back right now; pressing the tile's pill while only they are `skip`s them until they would have ended.
local DQ = { on = false, from = 22 * 60, to = 7 * 60, fullscreen = false, fs = false, skip = false }
function DQ.clock(m)
    return clock_text((m // 60) % 24, m % 60)
end
function DQ.quiet()
    if not DQ.on or DQ.from == DQ.to then return false end
    local t = os.date("*t")
    local m = t.hour * 60 + t.min
    if DQ.from < DQ.to then return m >= DQ.from and m < DQ.to end
    return m >= DQ.from or m < DQ.to
end
function DQ.active()
    local q, f = DQ.quiet(), DQ.fullscreen and DQ.fs
    if not q and not f then DQ.skip = false end
    return (q or f) and not DQ.skip
end
local function dnd_save()
    -- (what Game mode set is not kept as "manual": a restart while it was on left Do Not Disturb on for good)
    pcall(sys.call, "files.write", "dnd.json", { manual = dnd_manual and not game_fx.dnd_held, ends = dnd_until, len = dnd_len,
        quiet = { on = DQ.on, from = DQ.from, to = DQ.to, fullscreen = DQ.fullscreen } })
end
local function nt_save()
    pcall(sys.call, "files.write", "notification-history.json", { items = nt_hist })
end

local function nt_when(t)
    local d, now = os.date("*t", t), os.date("*t")
    if d.year == now.year and d.yday == now.yday then
        local h = d.hour % 12
        if h == 0 then h = 12 end
        return string.format("%d:%02d %s", h, d.min, d.hour < 12 and "am" or "pm")
    end
    return os.date("%b ", t) .. d.day
end

-- A notification's whole message, for a row opened to read it: line breaks kept, blank runs squeezed to one.
local function nt_full(body)
    local full = ((body or ""):gsub("\r", ""):gsub("[ \t]+\n", "\n"):gsub("\n\n\n+", "\n\n"):gsub("^%s+", ""):gsub("%s+$", ""))
    if #full > 3000 then full = full:sub(1, 3000) .. "…" end
    return full
end

-- The dashboard's Notifications tab ("The inbox", below): which notifications pleamar still holds (their app still listens to their buttons), the
-- app its chips pick (nil for All) and the one picked (its record in `nt_hist`). A global table: vitreus.luau is at its limit of locals.
NI = { live = {}, app = nil, sel = nil }

local function nt_render()
    if NI.render then NI.render() end
    local rows = {}
    for i, h in ipairs(nt_hist) do
        if i > 50 then break end
        -- one line each: a body with line breaks (a list) would otherwise spill over the row under it
        local title = ((h.title or ""):gsub("%s+", " "))
        local body = ((h.body or ""):gsub("%s+", " "))
        -- the whole of it, for a row opened to read it: line breaks kept, blank runs squeezed to one
        rows[i] = { title = title, sub = body ~= "" and (h.app .. "  ·  " .. body) or h.app, when = nt_when(h.t) }
    end
    model.nt_hist = rows
end

-- The time a timer has left, as m:ss (h:mm:ss past an hour).
local function dnd_left_text()
    local r = math.max(0, dnd_until - os.time())
    if r >= 3600 then return string.format("%d:%02d:%02d", r // 3600, (r % 3600) // 60, r % 60) end
    return string.format("%d:%02d", r // 60, r % 60)
end

local NTR = {}                           -- the notification rules (see "Notification rules and sounds"): decide, play, sync
local function dnd_refresh()
    if dnd_until > 0 and os.time() >= dnd_until then
        dnd_until, dnd_len = 0, 0
        dnd_save()
    end
    local was = dnd
    dnd = dnd_manual or dnd_until > 0 or DQ.active()
    if dnd ~= was and NTR.sync then NTR.sync() end   -- an app's explanation says whether Do Not Disturb holds it back
    fact.dnd_on = dnd
    fact.dnd_len = dnd_until > 0 and dnd_len or 0
    fact.dnd_frac = 0
    if dnd_until > 0 then
        text.dnd_left = require("logic/i18n")()("{time} left", { time = dnd_left_text() })
        text.nt_tile_sub = require("logic/i18n")()("Silenced · {time}", { time = dnd_left_text() })
        text.dnd_big = dnd_left_text()
        text.dnd_small = tr("left, notifications silenced")
        if dnd_len > 0 then fact.dnd_frac = math.min(1, math.max(0, (dnd_until - os.time()) / (dnd_len * 60))) end
    elseif dnd_manual then
        text.dnd_left = tr("Until turned off")
        text.nt_tile_sub = tr("Silenced")
        text.dnd_big = tr("On")
        text.dnd_small = tr("silenced until you turn it off")
    elseif dnd and DQ.quiet() then
        text.dnd_left = require("logic/i18n")()("Quiet until {time}", { time = DQ.clock(DQ.to) })
        text.nt_tile_sub = require("logic/i18n")()("Quiet until {time}", { time = DQ.clock(DQ.to) })
        text.dnd_big = tr("Quiet")
        text.dnd_small = require("logic/i18n")()("quiet hours until {time}", { time = DQ.clock(DQ.to) })
    elseif dnd then
        text.dnd_left = tr("Fullscreen")
        text.nt_tile_sub = tr("Silenced · fullscreen")
        text.dnd_big = tr("Quiet")
        text.dnd_small = tr("silenced while a window is fullscreen")
    else
        text.dnd_left = tr("Off")
        text.nt_tile_sub = #nt_hist > 0 and require("logic/i18n")()("{n} in history", { n = #nt_hist }) or tr("All clear")
        text.dnd_big = tr("Off")
        text.dnd_small = tr("notifications come through")
    end
end

-- (the notification service hands the title and the body as plain text already, markup removed and entities read once: doing it again here
-- ate "<no subject>" out of a title that had been `&lt;no subject&gt;`, and read `&amp;lt;` as `<`)
local function nt_strip(s)
    return s or ""
end
local function nt_add(n)
    -- (its id, buttons and icon are kept for the inbox: while pleamar still holds it, by its id, its buttons still reach its app)
    local acts, open = {}, false
    for _, a in ipairs(n.actions or {}) do
        if a.key == "default" then open = true
        elseif a.label and a.label ~= "" and #acts < 3 then acts[#acts + 1] = { key = a.key, label = a.label } end
    end
    table.insert(nt_hist, 1, {
        app = NI.app_name(n),
        desktop = n.desktop or "",
        title = nt_strip((n.title ~= nil and n.title ~= "") and n.title or "Notification"),
        body = nt_strip(n.body),
        t = os.time(),
        id = n.id,
        icon = n.icon or "",
        pic = n.image or "",
        acts = acts,
        open = open,
        seen = false,
    })
    NI.live[n.id] = true
    if not NI.visible() then NI.sel = nil end            -- (the tab opens on the newest)
    while #nt_hist > 50 do
        local old = table.remove(nt_hist)
        if old.id and NI.live[old.id] then pcall(sys.call, "notifications.dismiss", old.id) end
    end
    nt_save()
    nt_render()
    dnd_refresh()
end

do
    local ok, saved = pcall(sys.ask, "files.read", "dnd.json", "json")
    if ok and type(saved) == "table" then
        dnd_manual = saved.manual == true
        if type(saved.quiet) == "table" then
            DQ.on = saved.quiet.on == true
            DQ.fullscreen = saved.quiet.fullscreen == true
            if type(saved.quiet.from) == "number" then DQ.from = saved.quiet.from % 1440 end
            if type(saved.quiet.to) == "number" then DQ.to = saved.quiet.to % 1440 end
        end
        if type(saved.ends) == "number" and saved.ends > os.time() then
            dnd_until = saved.ends
            dnd_len = type(saved.len) == "number" and saved.len or 0
        end
    end
    local okh, hist = pcall(sys.ask, "files.read", "notification-history.json", "json")
    if okh and type(hist) == "table" and type(hist.items) == "table" then nt_hist = hist.items end
end
nt_render()
dnd_refresh()

-- The tile's pill: off if anything is silencing, else on until turned off.
on("togglednd", function()
    game_fx.dnd_held = nil                                -- (set by hand from here on: no longer Game mode's to lift or to leave unsaved)
    if dnd then
        dnd_manual, dnd_until, dnd_len = false, 0, 0
        if DQ.active() then DQ.skip = true end            -- only quiet hours or a fullscreen window were holding: let notifications through until they would end
    else
        dnd_manual = true
    end
    dnd_save()
    dnd_refresh()
end)

-- Game mode (logic/gamemode.luau) silences notifications for as long as it is on, as a manual Do Not Disturb. `start` says whether it did
-- (false: something was silencing already, which is then left alone); `stop` lifts only what `start` set.
game_fx.dnd_start = function()
    if dnd then return false end
    dnd_manual = true
    game_fx.dnd_held = true
    dnd_save()
    dnd_refresh()
    return true
end
game_fx.dnd_stop = function()
    if not dnd_manual or not game_fx.dnd_held then game_fx.dnd_held = nil; return end      -- turned off (or on again) by hand in the meantime: nothing to undo
    game_fx.dnd_held = nil
    dnd_manual, dnd_until, dnd_len = false, 0, 0
    dnd_save()
    dnd_refresh()
end

-- Game mode on niri: animations off, through the same vitreus.kdl the Hyprland page's switch writes (niri reads it again by itself).
-- What was set is put back; nothing is saved to niri-set.json, so a restart of the shell ends it.
game_fx.niri = function(on)
    iris_fx.niri_load()
    if on then
        if game_fx.niri_prior == nil then game_fx.niri_prior = { niri_set.anim } end
        niri_set.anim = false
    else
        local p = game_fx.niri_prior
        if not p then return end
        niri_set.anim = p[1]
        game_fx.niri_prior = nil
    end
    iris_fx.apply_niri()
end
-- And on Umbriel: all shader/effect presets (border, window, screen, screen_cast, cursor) go off, animations, shadows, blur and corner radius go off,
-- overview background blur is off and fullscreen windows are opaque, as runtime overrides only (`umbriel config set` until the compositor exits;
-- nothing is written to a config file). Per output, tearing is allowed and variable refresh is fullscreen-only. On saves each key's current value
-- (as a TOML literal, in memory and in game-mode-umbriel.json). Off unsets the keys that live in the configuration (Settings > Umbriel keeps its own
-- there), so it applies again and later edits to it still do. The corner radius and the effects (`live` below) are runtime overrides of the theme and
-- its add-on, which an unset would lose: those get their saved value back with `config set`, or are unset if they had none.
game_fx.umbriel = function(on)
    local SET = {
        { "animation.enabled", "false" },
        { "appearance.shadow.enabled", "false" },
        { "appearance.blur.enabled", "false" },
        { "appearance.corner_radius", "0", live = true },
        { "appearance.opaque_fullscreen", "true" },
        { "overview.background_blur", "false" },
        { "effects.border", '""', live = true },
        { "effects.window", '""', live = true },
        { "effects.screen", '""', live = true },
        { "effects.screen_cast", '""', live = true },
        { "effects.cursor", '""', live = true },
    }
    if on then
        if game_fx.umbriel_prior or game_fx.umbriel_asking then return end      -- already on (or reading): keep the first saved values
        game_fx.umbriel_asking = true
        game_fx.umbriel_prior = {}
        game_fx.umbriel_gen = (game_fx.umbriel_gen or 0) + 1
        local gen, n = game_fx.umbriel_gen, 0
        for _, kv in ipairs(SET) do
            run("umbriel", { "config", "get", kv[1] }, function(out, c)
                if gen ~= game_fx.umbriel_gen then return end                     -- switched off while reading: do not apply or save
                local v = (out or ""):gsub("^%s+", ""):gsub("%s+$", "")
                if c == 0 and v ~= "null" then                                   -- (`null`: a key with no value, unset again on Off)
                    if v == "" then game_fx.umbriel_prior[kv[1]] = '""'
                    elseif v == "true" or v == "false" or v:match("^%-?%d+%.?%d*$") then game_fx.umbriel_prior[kv[1]] = v
                    else game_fx.umbriel_prior[kv[1]] = '"' .. v:gsub("\\", "\\\\"):gsub('"', '\\"') .. '"' end
                end
                n = n + 1
                if n == #SET then
                    game_fx.umbriel_asking = nil
                    pcall(sys.call, "files.write", "game-mode-umbriel.json", { prior = game_fx.umbriel_prior })
                    for _, kv2 in ipairs(SET) do run("umbriel", { "config", "set", kv2[1], kv2[2] }, function() end) end
                end
            end)
        end
    else
        game_fx.umbriel_gen = (game_fx.umbriel_gen or 0) + 1                     -- invalidate any reads still pending
        local asking = game_fx.umbriel_asking
        game_fx.umbriel_asking = nil
        local prior = game_fx.umbriel_prior
        game_fx.umbriel_prior = nil
        if asking then prior = nil                                               -- switched off before the values were read: none of the keys was changed
        elseif not (type(prior) == "table" and next(prior)) then
            local ok, saved = pcall(sys.ask, "files.read", "game-mode-umbriel.json", "json")
            if ok and type(saved) == "table" and type(saved.prior) == "table" then prior = saved.prior end
        end
        if type(prior) == "table" and next(prior) then                           -- (nothing saved: nothing was changed, the values are saved first)
            for _, kv in ipairs(SET) do
                if kv.live and prior[kv[1]] then run("umbriel", { "config", "set", kv[1], prior[kv[1]] }, function() end)
                else run("umbriel", { "config", "unset", kv[1] }, function() end) end
            end
        end
        pcall(sys.call, "files.write", "game-mode-umbriel.json", { prior = {} })
    end
    -- Per output: tearing and fullscreen-only variable refresh, asked from the connected outputs (a bad or empty answer changes nothing).
    run("umbriel", { "outputs", "--json" }, function(out)
        local ok, list = pcall(json.decode, out or "")
        if not ok or type(list) ~= "table" then return end
        for _, o in ipairs(list) do
            if type(o) == "table" and type(o.name) == "string" and o.name ~= "" then
                local tearing = 'output."' .. o.name .. '".tearing'
                local vrr = 'output."' .. o.name .. '".vrr'
                if on then
                    run("umbriel", { "config", "set", tearing, "true" }, function() end)
                    run("umbriel", { "config", "set", vrr, '"fullscreen"' }, function() end)
                else
                    run("umbriel", { "config", "unset", tearing }, function() end)
                    run("umbriel", { "config", "unset", vrr }, function() end)
                end
            end
        end
    end)
end
-- And on pleamar-wm: its windows go square, shadowless and fully opaque (the scene's own facts, as Settings > Pleamar-WM sets them).
-- The values it had are asked first and sent back after.
game_fx.wm = function(on)
    local NAMES = { "rad", "shd", "wo_a", "wo_i" }
    if on then
        game_fx.wm_want = true
        if game_fx.wm_prior or game_fx.wm_asking then return end
        game_fx.wm_asking = true
        local prior, n = {}, 0
        for _, k in ipairs(NAMES) do
            wm_get(k, function(v)
                prior[k] = v
                n = n + 1
                if n == #NAMES then
                    game_fx.wm_asking = nil
                    -- (switched off before the four answers landed: the windows went square after it, and nothing put them back)
                    if not game_fx.wm_want then return end
                    game_fx.wm_prior = prior
                    wm_say("fact rad 0")
                    wm_say("fact shd 0")
                    wm_say("fact wo_a 100")
                    wm_say("fact wo_i 100")
                end
            end)
        end
    else
        game_fx.wm_want = false
        local p = game_fx.wm_prior
        if not p then return end
        game_fx.wm_prior = nil
        for _, k in ipairs(NAMES) do if p[k] then wm_say("fact " .. k .. " " .. p[k]) end end
    end
end

-- The Notifications page's card: the schedule and the fullscreen switch, shown through facts (`nt_quiet`, `nt_fs`, and the two times as text).
local function dq_sync()
    fact.nt_quiet = DQ.on
    fact.nt_fs = DQ.fullscreen
    text.nt_qfrom_t = DQ.clock(DQ.from)
    text.nt_qto_t = DQ.clock(DQ.to)
    fact.nt_qfrom = DQ.from
    fact.nt_qto = DQ.to
end
on("nt_q_toggle", function() DQ.on = not DQ.on; DQ.skip = false; dnd_save(); dq_sync(); dnd_refresh() end)
on("nt_fs_toggle", function() DQ.fullscreen = not DQ.fullscreen; DQ.fs = false; DQ.skip = false; dnd_save(); dq_sync(); dnd_refresh(); DQ.check() end)
dq_fx = { save_n = 0 }              -- (a global: vitreus.luau is at Luau's 200 locals)
on("nt_q_set", function(v)        -- a handle of the 24-hour track: which * 10000 + minutes (which: 1 the start, 2 the end), in half hours
    v = math.floor((tonumber(v) or 0) + 0.5)
    local k = v // 10000
    local m = (math.floor((v % 10000) / 30 + 0.5) * 30) % 1440
    if k == 1 then DQ.from = m elseif k == 2 then DQ.to = m else return end
    DQ.skip = false
    dq_sync()
    dq_fx.save_n = dq_fx.save_n + 1        -- it comes many times a drag: saved once it rests
    local n = dq_fx.save_n
    after(400, function() if n == dq_fx.save_n then dnd_save(); dnd_refresh() end end)
end)
dq_sync()
table.insert(lang_hooks, function() dq_sync(); dnd_refresh() end)      -- (the two times, and "Quiet until …": written on a change, not on every open)
every(20000, dnd_refresh)                                   -- quiet hours begin and end by the clock
-- A fullscreen window is asked of Hyprland (the `fullscreen` of the focused window is 2 for a real fullscreen), only while that switch is on:
-- when Hyprland's event socket says a window went fullscreen or back, or the focus or the workspace moved (`DQ.poke`, from watch_urgent),
-- and every half minute in case an event was missed. (It used to be asked every 2.5 s, and still is without Hyprland.)
function DQ.check()
    if not DQ.fullscreen then return end
    -- Off Hyprland, the `window` service says it (and says when it changes). niri's `hyprctl` stand-in always answered 0, so the switch did nothing there.
    if not on_hyprland then
        if DQ.wfs ~= DQ.fs then DQ.fs = DQ.wfs; dnd_refresh() end
        return
    end
    run("hyprctl", { "activewindow", "-j" }, function(out)
        local ok, j = pcall(json.decode, out or "")
        local fs = ok and type(j) == "table" and (tonumber(j.fullscreen) or 0) >= 2
        if fs ~= DQ.fs then DQ.fs = fs; dnd_refresh() end
    end)
end
function DQ.poke()
    if not DQ.fullscreen or DQ.poking then return end
    DQ.poking = true
    after(120, function() DQ.poking = false; DQ.check() end)      -- a burst of events (a workspace switch says several) is asked once
end
DQ.wfs = false
pcall(sys.watch, "window", function(w)
    DQ.wfs = type(w) == "table" and w.fullscreen == true
    if not on_hyprland then DQ.check() end
end)
DQ.ticks = 0
every(2500, function()
    DQ.ticks = DQ.ticks + 1
    if on_hyprland and DQ.ticks % 12 == 0 then DQ.check() end
end)
-- A timer chip; pressing the one that is lit again cancels it.
on("dnd_for", function(m)
    if dnd_until > 0 and dnd_len == m then
        dnd_until, dnd_len = 0, 0
    else
        dnd_until, dnd_len, dnd_manual = os.time() + m * 60, m, false
    end
    game_fx.dnd_held = nil
    dnd_save()
    dnd_refresh()
end)
every(1000, function() if dnd_until > 0 then dnd_refresh() end end)   -- the countdown
-- The dashboard's picture: pressing it opens a browser inside the dashboard (it starts in Pictures): folders to go into, and the
-- pictures in them as square thumbnails (cropped once into a cache, so they are all the same shape). One pressed is cropped square and kept
-- as ~/.face (the lock screen reads it too), and the card reloads it (its path is cleared for a moment, so the same path is read again).
-- (A global table: this chunk is at Luau's limit of locals.)
FACE = { dir = "", ent = {}, token = 0, cache = "", vid = false }     -- vid: videos too (Settings > Greeter's browser), each with a frame of it as its picture
FACE_MAX = 72
-- The home folder is asked of the system once: the system monitor (`sm_face`) only runs while the dashboard or the System page is open,
-- so the Wallpaper page's browser cannot count on it.
FACE.h = ""
-- With it, the picture is looked for at once (~/.face, then ~/.face.icon), so the Desk's Home shows it from the start, not only once the
-- system monitor has run and said where it is.
run("printenv", { "HOME" }, function(out, code)
    if code ~= 0 then return end
    FACE.h = ((out or ""):gsub("%s+$", ""))
    local function try(names, i)
        if i > #names or fact.sm_has_avatar then return end
        run("test", { "-f", names[i] }, function(_, c)
            if c == 0 and not fact.sm_has_avatar then text.sm_avatar = names[i]; fact.sm_has_avatar = true else try(names, i + 1) end
        end)
    end
    if FACE.h ~= "" then try({ FACE.h .. "/.face", FACE.h .. "/.face.icon" }, 1) end
end)
function FACE.home() return FACE.h ~= "" and FACE.h or (text.sm_face:match("^(.*)/[^/]*$") or "") end
function FACE.show(ready)
    local rows = {}
    for k, e in ipairs(FACE.ent) do
        rows[k] = { thumb = (not e.dir and ready[e.key]) and (FACE.cache .. "/" .. e.key .. ".png") or "", name = e.name, dir = e.dir, vid = e.vid or false }
    end
    model.face_pics = rows
end
function FACE.load(dir)
    local home = FACE.home()
    if home == "" then return end
    FACE.token = FACE.token + 1
    local tok = FACE.token
    FACE.cache = home .. "/.cache/pleamar/vitreus/face"
    run("find", { "-L", dir, "-maxdepth", "1", "-mindepth", "1", "-printf", "%y\t%T@\t%f\n" }, function(out, code)
        if tok ~= FACE.token then return end
        if code ~= 0 then if dir ~= home then FACE.load(home) end return end
        FACE.dir = dir
        text.face_path = dir == home and "~" or (dir:sub(1, #home + 1) == home .. "/" and "~" .. dir:sub(#home + 1) or dir)
        fact.face_at_top = dir == "/"
        fact.fp_to = 0
        local ds, fs = {}, {}
        for line in (out or ""):gmatch("[^\n]+") do
            local ty, t, name = line:match("^(%a)\t([%d%.]+)\t(.+)$")
            if name and name:sub(1, 1) ~= "." then
                if ty == "d" then ds[#ds + 1] = { name = name, dir = true, path = (dir == "/" and "" or dir) .. "/" .. name }
                else
                    local n = name:lower()
                    local vid = FACE.vid and (n:match("%.mp4$") or n:match("%.m4v$") or n:match("%.mkv$") or n:match("%.webm$") or n:match("%.mov$")) and true or false
                    if vid or n:match("%.png$") or n:match("%.jpe?g$") or n:match("%.webp$") or n:match("%.avif$") or n:match("%.bmp$") then
                        local p = (dir == "/" and "" or dir) .. "/" .. name
                        fs[#fs + 1] = { name = name, dir = false, path = p, t = tonumber(t) or 0, key = hash(p .. "@" .. t), vid = vid }
                    end
                end
            end
        end
        table.sort(ds, function(a, b) return a.name:lower() < b.name:lower() end)
        table.sort(fs, function(a, b) return a.t > b.t end)
        FACE.ent = {}
        for _, e in ipairs(ds) do if #FACE.ent < FACE_MAX then FACE.ent[#FACE.ent + 1] = e end end
        for _, e in ipairs(fs) do if #FACE.ent < FACE_MAX then FACE.ent[#FACE.ent + 1] = e end end
        local ready = {}
        FACE.show(ready)
        run("mkdir", { "-p", FACE.cache }, function()
            run("find", { FACE.cache, "-name", "*.png", "-printf", "%f\n" }, function(have)
                if tok ~= FACE.token then return end
                for f in (have or ""):gmatch("[^\n]+") do ready[f:gsub("%.png$", "")] = true end
                FACE.show(ready)
                local todo = {}
                for _, e in ipairs(FACE.ent) do if not e.dir and not ready[e.key] then todo[#todo + 1] = e end end
                local nexti, active = 1, 0
                local function pump()
                    while active < 3 and nexti <= #todo do
                        local e = todo[nexti]
                        nexti = nexti + 1
                        active = active + 1
                        local function made(_, c)
                            active = active - 1
                            if tok ~= FACE.token then return end
                            if c == 0 then ready[e.key] = true end
                            if active == 0 and nexti > #todo or (nexti - 1) % 6 == 0 then FACE.show(ready) end
                            pump()
                        end
                        local out = FACE.cache .. "/" .. e.key .. ".png"
                        if e.vid then
                            -- a video: a frame a second in (the first is often black), or the first one if it is shorter
                            local vf = "scale=200:200:force_original_aspect_ratio=increase,crop=200:200"
                            run("ffmpeg", { "-v", "error", "-y", "-ss", "1", "-i", e.path, "-frames:v", "1", "-vf", vf, out }, function(o, c)
                                if c == 0 then made(o, c) else run("ffmpeg", { "-v", "error", "-y", "-i", e.path, "-frames:v", "1", "-vf", vf, out }, made) end
                            end)
                        else
                            run("magick", { "-define", "jpeg:size=400x400", e.path .. "[0]", "-auto-orient", "-thumbnail", "200x200^", "-gravity", "center", "-extent", "200x200", "PNG:" .. out }, made)
                        end
                    end
                end
                pump()
            end)
        end)
    end)
end
on("face_list", function()
    FACE.vid = false
    local home = FACE.home()
    if home ~= "" then FACE.load(home .. "/Pictures") end
end)
on("face_nav", function(i)
    local e = FACE.ent[(tonumber(i) or 0) + 1]
    if e and e.dir then FACE.load(e.path) end
end)
on("face_up", function()
    if FACE.dir ~= "" and FACE.dir ~= "/" then FACE.load(FACE.dir:match("^(.*)/[^/]*$") ~= "" and FACE.dir:match("^(.*)/[^/]*$") or "/") end
end)
on("face_home", function() local h = FACE.home(); if h ~= "" then FACE.load(h) end end)
on("face_set", function(i)
    local e = FACE.ent[(tonumber(i) or 0) + 1]
    -- where ~/.face is: the system monitor says, but it only runs while the dashboard or System page is open, so the home folder serves too
    local face = text.sm_face
    if face == "" and FACE.h ~= "" then face = FACE.h .. "/.face" end
    if not e or e.dir or face == "" then return end
    run("magick", { e.path .. "[0]", "-auto-orient", "-resize", "512x512^", "-gravity", "center", "-extent", "512x512", "PNG:" .. face }, function(_, code)
        if code ~= 0 then return end
        -- A file written again under the same name is read again when asked for with a new version (`?n`).
        FACE.ver = (FACE.ver or 0) + 1
        text.sm_avatar = face .. "?" .. FACE.ver
        fact.sm_has_avatar = true
        -- the login screen shows the same picture: it reads it from a folder install.sh made for it (nothing happens if there is none)
        run("cp", { "-f", face, "/usr/local/share/vitreus-greeter/avatar.png" }, function() end)
    end)
end)

on("nt_clear", function()
    for _, h in ipairs(nt_hist) do
        if h.id and NI.live[h.id] then pcall(sys.call, "notifications.dismiss", h.id) end
    end
    nt_hist = {}
    nt_save()
    nt_render()
    dnd_refresh()
end)
-- The dashboard's notification opened to read it all: its whole title, app and message.
-- The Notifications page's row opened to read it all.
on("fact:nt_px", function(i)
    local h = i and i >= 0 and nt_hist[i + 1]
    if not h then return end
    text.nt_popen_title = ((h.title or ""):gsub("%s+", " "))
    text.nt_popen_app = h.app or ""
    text.nt_popen_body = nt_full(h.body)
end)
on("fact:nt_dx", function(i)
    local h = i and i >= 0 and nt_hist[i + 1]
    if not h then return end            -- closed: the texts stay while it fades
    text.nt_open_title = ((h.title or ""):gsub("%s+", " "))
    text.nt_open_app = h.app or ""
    text.nt_open_body = nt_full(h.body)
end)
on("nt_hist_del", function(i)
    local h = table.remove(nt_hist, i + 1)
    if h and h.id and NI.live[h.id] then pcall(sys.call, "notifications.dismiss", h.id) end
    nt_save()
    nt_render()
    dnd_refresh()
end)

-- ── The inbox: the dashboard's Notifications tab (pages/inbox.plm) ──
-- The history as a mail client shows it: chips for All and each app (the most recent first, with how many each has), the list of the app picked, and
-- the one picked read in full beside it, with its buttons while its app still listens. A notification that is recorded is no longer closed when its
-- banner goes (see `finish_notification`): pleamar keeps it, so its buttons and Open still work from here, until it is deleted, falls off the end of the
-- fifty, or its app closes it. Picking one marks it read; the tab's badge is how many are not.
function NI.ago(t, short)
    local d = os.time() - (t or 0)
    if d < 60 then return short and "now" or tr("just now") end
    if d < 3600 then return short and ((d // 60) .. "m") or require("logic/i18n")()("{n} min ago", { n = d // 60 }) end
    if d < 6 * 3600 then return short and ((d // 3600) .. "h") or require("logic/i18n")()("{n} h ago", { n = d // 3600 }) end
    return nt_when(t)
end
-- An app's real icon: its .desktop entry's, found by the name it sends (Firefox, kitty, discord, "Zen Browser"…), by its id or its window class, then by
-- a name that contains it; then the icon the notification named; then a bell. Shell names (Vitreus, System) get the bell too.
NI.apps, NI.applist = {}, {}
-- Who sent it: its app name, or for one that leaves that empty (GLib's apps: Ghostty) its .desktop file's Name, found by the `desktop-entry` hint
-- (pleamar's `desktop`); else "System".
function NI.app_name(n)
    if n.app ~= nil and n.app ~= "" then return n.app end
    local d = tostring(n.desktop or "")
    if d ~= "" then
        for _, a in ipairs(NI.applist) do
            if tostring(a.id or "") == d then return (a.local_name ~= nil and a.local_name ~= "") and a.local_name or a.name end
        end
        return d:match("([^%.]+)$") or d
    end
    return "System"
end
function NI.app_icon(h, only_app)
    local d = tostring(h.desktop or ""):lower()
    if d ~= "" and NI.apps[d] and NI.apps[d] ~= "" then return NI.apps[d] end
    local app = tostring(h.app or ""):lower()
    if app ~= "" and app ~= "system" and app ~= "vitreus" and app ~= "notify-send" then
        local hit = NI.apps[app] or NI.apps[(app:gsub("%s+", "-"))] or NI.apps[(app:gsub("%s+", ""))]
        if not hit then
            for _, a in ipairs(NI.applist) do
                local nm = tostring(a.name or ""):lower()
                if a.icon and a.icon ~= "" and (nm:find(app, 1, true) or (#nm > 2 and app:find(nm, 1, true))) then hit = a.icon; break end
            end
        end
        if hit and hit ~= "" then return hit end
    end
    if only_app then return "" end
    if (h.icon or "") ~= "" then return h.icon end
    if (h.pic or "") ~= "" then return h.pic end
    return "preferences-system-notifications"
end
function NI.initial(app)
    local c = tostring(app or "?"):match("[%w]") or "?"
    return c:upper()
end
function NI.visible()
    return fact.panel == "calendar" and fact.dash_tab == "dtab_ntf"
end
function NI.render()
    -- the chips: All, then each app, the one heard from most recently first
    local order, count, unread = {}, {}, 0
    NI.first_icon = {}
    for _, h in ipairs(nt_hist) do
        if not count[h.app] then order[#order + 1] = h.app; count[h.app] = 0; NI.first_icon[h.app] = { h.icon, h.desktop } end
        count[h.app] = count[h.app] + 1
        if not h.seen then unread = unread + 1 end
    end
    if NI.app and not count[NI.app] then NI.app = nil end
    local chips = { { label = "All", n = #nt_hist, on = NI.app == nil } }
    for _, app in ipairs(order) do
        if #chips >= 12 then break end
        chips[#chips + 1] = { label = app, n = count[app], on = NI.app == app, icon = NI.app_icon({ app = app, icon = NI.first_icon[app][1], desktop = NI.first_icon[app][2] }), has_icon = true }
    end
    model.ni_chips = chips
    fact.ni_unread = unread
    text.ni_clear_label = NI.app and require("logic/i18n")()("Clear {app}", { app = NI.app }) or tr("Clear all")
    -- the list
    NI.shown = {}
    local still = false
    for _, h in ipairs(nt_hist) do
        if NI.app == nil or h.app == NI.app then NI.shown[#NI.shown + 1] = h; if h == NI.sel then still = true end end
    end
    if not still then NI.sel = NI.shown[1] end
    if NI.sel and NI.visible() and not NI.sel.seen then
        NI.sel.seen = true
        unread = unread - 1
        fact.ni_unread = unread
        nt_save()
    end
    local rows = {}
    for i, h in ipairs(NI.shown) do
        local body = ((h.body or ""):gsub("%s+", " "))
        rows[i] = {
            title = ((h.title or ""):gsub("%s+", " ")),
            sub = body ~= "" and body or h.app,
            when = NI.ago(h.t, true),
            icon = NI.app_icon(h),
            has_icon = true,
            initial = NI.initial(h.app),
            seen = h.seen == true,
            sel = h == NI.sel,
        }
    end
    model.ni_rows = rows
    -- the reader
    local h = NI.sel
    fact.ni_has = h ~= nil
    if not h then model.ni_acts = {}; fact.ni_open_ok = false; fact.ni_gone = false; return end
    local live = h.id ~= nil and NI.live[h.id] == true
    text.ni_app = h.app or ""
    text.ni_when = NI.ago(h.t, false) .. (os.time() - (h.t or 0) >= 6 * 3600 and "" or ("  ·  " .. nt_when(h.t)))
    text.ni_title = ((h.title or ""):gsub("%s+", " "))
    text.ni_body = nt_full(h.body)
    text.ni_initial = NI.initial(h.app)
    text.ni_iconpath = NI.app_icon(h)
    text.ni_picpath = h.pic or ""
    fact.ni_icon_on = true
    fact.ni_pic_on = (h.pic or "") ~= ""
    local acts = {}
    if live then for i, a in ipairs(h.acts or {}) do acts[i] = { label = a.label } end end
    model.ni_acts = acts
    fact.ni_open_ok = live and h.open == true
    fact.ni_gone = not live and #(h.acts or {}) > 0
end
-- After one of its buttons or Open: the app has its answer, so it is closed (and stays in the history, read).
function NI.used(h)
    if h.id and NI.live[h.id] then pcall(sys.call, "notifications.dismiss", h.id); NI.live[h.id] = nil end
    NI.render()
end
on("ni_chip", function(i)
    i = math.floor(i + 0.5)
    if i == 0 then NI.app = nil else
        -- (the chips are rebuilt the same way: walk the history to the i-th app)
        local seen, k = {}, 0
        for _, h in ipairs(nt_hist) do
            if not seen[h.app] then seen[h.app] = true; k = k + 1; if k == i then NI.app = h.app; break end end
        end
    end
    NI.sel = nil
    NI.render()
end)
on("ni_pick", function(i)
    NI.sel = NI.shown and NI.shown[math.floor(i + 0.5) + 1] or NI.sel
    NI.render()
end)
-- Out of the history (and closed, if pleamar still holds it); the next one down takes its place in the reader.
function NI.forget(h)
    for i, x in ipairs(nt_hist) do
        if x == h then
            local nxt
            for k, y in ipairs(NI.shown or {}) do if y == h then nxt = NI.shown[k + 1] or NI.shown[k - 1] end end
            table.remove(nt_hist, i)
            if h.id and NI.live[h.id] then pcall(sys.call, "notifications.dismiss", h.id); NI.live[h.id] = nil end
            if NI.sel == h then NI.sel = nxt end
            break
        end
    end
    nt_save()
    nt_render()
    dnd_refresh()
end
-- Buttons that put it away (vitreus-mail's Archive and Delete, and the like): once pressed it leaves the inbox too.
NI.away = { archive = true, trash = true, delete = true, dismiss = true }
on("ni_act", function(i)
    local h = NI.sel
    local a = h and h.acts and h.acts[math.floor(i + 0.5) + 1]
    if a and h.id and NI.live[h.id] then
        pcall(sys.call, "notifications.invoke", h.id, a.key)
        if NI.away[a.key] then NI.forget(h) else NI.used(h) end
    end
end)
on("ni_open", function()
    local h = NI.sel
    if h and h.id and NI.live[h.id] then
        pcall(sys.call, "notifications.invoke", h.id, "default")
        NI.used(h)
    end
end)
on("ni_del", function()
    if NI.sel then NI.forget(NI.sel) end
end)
-- Clear all: what the list shows (everything, or the picked app's), out of the history and closed.
on("ni_clear", function()
    local gone = {}
    for _, h in ipairs(NI.shown or {}) do gone[h] = true end
    for i = #nt_hist, 1, -1 do
        local h = nt_hist[i]
        if gone[h] then
            if h.id and NI.live[h.id] then pcall(sys.call, "notifications.dismiss", h.id); NI.live[h.id] = nil end
            table.remove(nt_hist, i)
        end
    end
    NI.app, NI.sel = nil, nil
    nt_save()
    nt_render()
    dnd_refresh()
end)
on("ni_seen_all", function()
    for _, h in ipairs(nt_hist) do h.seen = true end
    nt_save()
    NI.render()
end)
on("fact:dash_tab", function() if NI.visible() then NI.render() end end)
on("fact:panel", function() if NI.visible() then NI.render() end end)
every(30000, function() if NI.visible() then NI.render() end end)
NI.render()

-- Caffeine: what keeps the machine awake is hypridle being stopped, so the
-- truth is asked of the system, not remembered. A timer is the one thing that is remembered: when it ends,
-- hypridle is started again. It is kept in `caffeine.json`, so a shell that restarts while it runs picks it up.
-- (In a block of its own, like the Display page's: the file's top level is near Luau's limit of 200 locals in one scope.)
do
local caf_on, caf_avail = false, true
local caf_until = 0                       -- the time a running timer ends, in seconds; 0 for none
local caf_len = 0                         -- how many minutes it was set for: which chip is lit
local caf_busy = false                    -- a change is under way: the poll must not read hypridle half-changed

local function caf_save()
    pcall(sys.call, "files.write", "caffeine.json", { ends = caf_until, len = caf_len })
end

-- The time a timer has left, as m:ss (h:mm:ss past an hour).
local function caf_left_text()
    local r = math.max(0, caf_until - os.time())
    if r >= 3600 then return string.format("%d:%02d:%02d", r // 3600, (r % 3600) // 60, r % 60) end
    return string.format("%d:%02d", r // 60, r % 60)
end

local function caf_refresh()
    fact.caf_on = caf_on
    fact.caf_len = (caf_on and caf_until > 0) and caf_len or 0
    if caf_on and caf_until > 0 then
        text.caf_left = require("logic/i18n")()("{time} left", { time = caf_left_text() })
        text.caf_tile_sub = require("logic/i18n")()("Awake · {time}", { time = caf_left_text() })
        text.caf_big = caf_left_text()
        text.caf_small = tr("left until it may sleep")
        fact.caf_frac = (caf_len > 0) and math.min(1, math.max(0, (caf_until - os.time()) / (caf_len * 60))) or 0
    elseif caf_on then
        text.caf_left = tr("On until turned off")
        text.caf_tile_sub = tr("Awake")
        text.caf_big = tr("On")
        text.caf_small = tr("awake until you turn it off")
        fact.caf_frac = 0
    else
        text.caf_left = tr("Off")
        text.caf_tile_sub = tr("Off")
        text.caf_big = tr("Off")
        text.caf_small = tr("the screen may sleep")
        fact.caf_frac = 0
    end
end
-- (what it says is rewritten when the language changes, not only on the next tick)
table.insert(lang_hooks, caf_refresh)

local function caf_poll(after_poll)
    -- Awake is the idle inhibitor (vitreus-inhibit) running: it is what keeps pleamar-wm's screens on, and what the tile shows.
    run("pgrep", { "-x", "vitreus-inhibit" }, function(_, code)
        caf_on = code == 0
        -- the helper is gone on its own (or was never started): whatever timer was running has no meaning
        if not caf_on and caf_until > 0 and not caf_busy then
            caf_until, caf_len = 0, 0
            caf_save()
        end
        caf_refresh()
        if after_poll then after_poll() end
    end)
end

-- Keep the machine awake (the inhibitor runs, and hypridle, where there is one, is stopped), or let it sleep again (the
-- inhibitor ends and hypridle is started), then read what happened.
local function caf_set(awake)
    caf_busy = true
    local done = function() caf_poll(function() caf_busy = false end) end
    if awake then
        run("pkill", { "-x", "hypridle" }, function()
            run("systemctl", { "--user", "stop", "hypridle.service" }, function()
                -- the helper is looked for first: a second press must not start a second one
                run("pgrep", { "-x", "vitreus-inhibit" }, function(_, found)
                    if found ~= 0 then run("setsid", { "-f", "vitreus-inhibit" }, function() after(400, done) end) else done() end
                end)
            end)
        end)
    else
        run("pkill", { "-x", "vitreus-inhibit" }, function()
            -- systemctl returns before the daemon is there to be found: a moment's wait before reading.
            -- The installer starts hypridle from pleamar's autostart, not as a unit, and the unit does nothing in a session whose systemd has no
            -- WAYLAND_DISPLAY: if it is still not there, it is started as the autostart does. (Without this the machine never locked or slept again.)
            run("systemctl", { "--user", "start", "hypridle.service" }, function()
                after(400, function()
                    run("pgrep", { "-x", "hypridle" }, function(_, found)
                        if found ~= 0 then run("setsid", { "-f", "hypridle" }, function() after(400, done) end) else done() end
                    end)
                end)
            end)
        end)
    end
end

run("which", { "vitreus-inhibit" }, function(_, code)
    caf_avail = code == 0
    fact.caf_avail = caf_avail
    if code == 0 then
        -- a timer that was running when the shell went away: still running, or over
        local ok, saved = pcall(sys.ask, "files.read", "caffeine.json", "json")
        local ends = (ok and type(saved) == "table" and type(saved.ends) == "number") and saved.ends or 0
        caf_poll(function()
            if ends > 0 and caf_on then
                if ends > os.time() then
                    caf_until = ends
                    caf_len = type(saved.len) == "number" and saved.len or 0
                    caf_refresh()
                else
                    caf_until, caf_len = 0, 0
                    caf_save()
                    caf_set(false)
                end
            end
        end)
        -- Whether the inhibitor is running: every five seconds while the Controls panel (where the Caffeine tile is) is open, every thirty otherwise.
        caf_ticks = 0
        every(5000, function()
            caf_ticks = caf_ticks + 1
            if fact.panel == "controls" or caf_ticks % 6 == 0 then caf_poll() end
        end)
    end
end)

-- The tile's pill: off if it is on, else on until turned off.
on("togglecaf", function()
    if not caf_avail then return end
    caf_until, caf_len = 0, 0
    caf_save()
    caf_set(not caf_on)
end)
-- A timer chip (minutes); 0 is "until off". Pressing the one that is lit again turns it off.
on("caf_for", function(m)
    if not caf_avail then return end
    if caf_on and ((m == 0 and caf_until == 0) or (m > 0 and caf_until > 0 and caf_len == m)) then
        caf_until, caf_len = 0, 0
        caf_save()
        caf_set(false)
        return
    end
    if m == 0 then
        caf_until, caf_len = 0, 0
    else
        caf_until, caf_len = os.time() + m * 60, m
    end
    caf_save()
    if caf_on then caf_refresh() else caf_set(true) end
end)
every(1000, function()
    if caf_until > 0 then
        if os.time() >= caf_until then
            caf_until, caf_len = 0, 0
            caf_save()
            caf_set(false)
        else
            caf_refresh()
        end
    end
end)
end

-- Bluetooth only says a device's name inside its `devices` list, not as a
-- top-level field - so the connected one (there is at most one that matters
-- here) is picked out here, the same way the audio watcher below picks the
-- default output out of its list. `bt_list` is the same list again, kept only
-- so a row's tap (a position - see the Wi-Fi list below for why) can find its
-- address.
-- (In a block of its own, like the Display page's: the file's top level is near Luau's limit of 200 locals in one scope.)
do
local bt_list = {}
local bt_last = nil                       -- the last thing the service said
local bt_sig = nil                        -- what the list said last time it was handed over
local bt_scanning = false                 -- a scan is running (see `bt_scan` below)
-- Devices a scan found stay in the list (Nearby) for as long as the Bluetooth window is open, not just while the scan runs: BlueZ forgets an
-- unpaired device some seconds after discovery stops, but the list used to drop them the moment the scan ended. `rows` keeps the last row of
-- each by address; one BlueZ has dropped meanwhile is still listed (`gone`), and pressing it scans again for a few seconds before connecting.
-- (A global: this chunk is at Luau's limit of locals.)
BT_SEEN = { rows = {} }

-- The list is built here: what is connected first, then what is paired, then the
-- rest, named ones alphabetically and the anonymous ones (BLE beacons, mostly, which are dozens) last, by
-- address. Unpaired devices are only shown while a scan is running: BlueZ goes on reporting what walked past
-- for minutes afterwards, and a stale list of strangers is worse than none.
-- What a device is, from the icon name BlueZ gives it (or, failing that, its name): the glyph on its row.
-- 0 generic, 1 headphones, 2 keyboard, 3 mouse, 4 phone, 5 game controller, 6 speaker, 7 computer
local function bt_kind(icon, name)
    local i = (icon or ""):lower()
    local n = (name or ""):lower()
    if i:find("headset") or i:find("headphone") or n:find("airpods") or n:find("buds") or n:find("headphone") or n:find("headset") then return 1 end
    if i:find("keyboard") or n:find("keyboard") then return 2 end
    if i:find("mouse") or i:find("tablet") or n:find("mouse") or n:find("trackpad") then return 3 end
    if i:find("phone") then return 4 end
    if i:find("gaming") or n:find("controller") or n:find("gamepad") then return 5 end
    if i:find("audio") or i:find("speaker") or n:find("speaker") or n:find("soundbar") then return 6 end
    if i:find("computer") or i:find("laptop") then return 7 end
    return 0
end
local function bt_is_mac(n) return n:match("^%x%x[-:]%x%x[-:]%x%x[-:]%x%x[-:]%x%x[-:]%x%x$") ~= nil end

-- What a tap has asked for and BlueZ has not answered yet, by address: connecting or disconnecting takes
-- seconds, and BlueZ can drop the device from its list while it works. Until it answers the row stays where it
-- was (remembered from the last time it was seen), says what it is doing, and only then takes its new place.
local bt_pending = {}                     -- address -> { kind = 1 connecting | 2 disconnecting | 3 failed, row = last row, gen = n }
local bt_gen = 0
local bt_open_addr = nil                  -- the address of the row that is open: its index moves when the list re-sorts
local bt_prof_refresh = function() end   -- the open device's audio profiles (set below)
local bt_dev_refresh = function() end    -- the open device's trust and name, and this computer's own details (set below)

local function pick_sec_name(sec) return sec == 1 and "CONNECTED" or (sec == 2 and "PAIRED" or "NEARBY") end

-- How tall the rows above the open one are together, for the scene to bring that row into view (it adds the gaps); -1 with none open.
local function bt_place_open()
    local at, h = fact.bt_open_row, 0
    if not bt_open_addr or at < 0 then
        fact.bt_open_top = -1
        return
    end
    for i = 1, math.min(at, #bt_list) do h = h + (bt_list[i].hd > 0 and 20 or 30) end
    fact.bt_open_top = h
end

local function bt_render()
    local b = bt_last
    if not b then return end
    local name, name_bat = "", -1
    local rows = {}
    local seen = {}
    for _, d in ipairs(b.devices or {}) do
        if d.connected then name = d.name; name_bat = d.battery or -1 end
        if d.paired or d.connected or bt_scanning or bt_pending[d.address] or BT_SEEN.rows[d.address] then
            local nm = (d.name ~= nil and d.name ~= "") and d.name or d.address
            local row = {
                name = nm, address = d.address, paired = d.paired and true or false,
                connected = d.connected and true or false, battery = d.battery or -1,
                anon = bt_is_mac(nm), busy = 0, hd = 0, kind = bt_kind(d.icon, nm),
            }
            local p = bt_pending[d.address]
            if p then
                -- BlueZ has answered: connecting is over once it is connected, disconnecting once it is not
                if (p.kind == 1 and row.connected) or (p.kind == 2 and not row.connected) then
                    bt_pending[d.address] = nil
                else
                    p.row = row
                    row.busy = p.kind
                end
            end
            seen[d.address] = true
            rows[#rows + 1] = row
            if not row.paired and not row.connected then BT_SEEN.rows[d.address] = row end
        end
    end
    -- found by a scan, then forgotten by BlueZ: still listed while the window is open
    for addr, r in pairs(BT_SEEN.rows) do
        if not seen[addr] and not bt_pending[addr] then
            local row = {}
            for k, v in pairs(r) do row[k] = v end
            row.busy, row.gone = 0, true
            seen[addr] = true
            rows[#rows + 1] = row
        end
    end
    -- a device BlueZ dropped while it was busy stays, as it was last seen
    for addr, p in pairs(bt_pending) do
        if not seen[addr] and p.row then
            local row = {}
            for k, v in pairs(p.row) do row[k] = v end
            row.busy = p.kind
            rows[#rows + 1] = row
        end
    end
    table.sort(rows, function(x, y)
        if x.connected ~= y.connected then return x.connected end
        if x.paired ~= y.paired then return x.paired end
        if x.anon ~= y.anon then return not x.anon end
        return x.name:lower() < y.name:lower()
    end)
    while #rows > 22 do table.remove(rows) end
    -- Sections: a heading row goes in front of each run (Connected, Paired, Nearby). It is a row of the list like the others,
    -- so positions stay what the scene sends back; `hd` says which heading it is and a tap on it does nothing.
    local with_heads, last_sec = {}, 0
    for _, r in ipairs(rows) do
        local sec = r.connected and 1 or (r.paired and 2 or 3)
        if sec ~= last_sec then
            last_sec = sec
            with_heads[#with_heads + 1] = {
                name = pick_sec_name(sec), address = "", paired = false, connected = false, battery = -1,
                anon = false, busy = 0, hd = sec, kind = 0,
            }
        end
        with_heads[#with_heads + 1] = r
    end
    rows = with_heads
    local list_h = 0
    for _, r in ipairs(rows) do list_h = list_h + (r.hd > 0 and 20 or 30) end
    fact.bt_list_h = list_h                   -- without the gaps between them: the scene adds those
    local working = false
    for _, r in ipairs(rows) do if r.busy == 1 or r.busy == 2 then working = true end end
    fact.bt_working = working
    fact.bt_connected = name ~= ""
    -- the Power window lists the charge of every connected device that reports one
    local bats = {}
    for _, r in ipairs(rows) do
        if r.hd == 0 and r.connected and r.battery >= 0 and #bats < 6 then bats[#bats + 1] = { name = r.name, level = r.battery } end
    end
    fact.bat_n = #bats
    model.bat_devs = bats
    -- the tile says the name and, when the device reports one, its charge: Headphones · 80 %
    text.bt_name = (name ~= "" and name_bat >= 0) and (name .. " · " .. math.floor(name_bat * 100 + 0.5) .. "%") or name
    bt_list = rows
    local sig = {}
    for i, r in ipairs(rows) do
        sig[i] = r.hd .. "|" .. r.kind .. "|" .. r.address .. "|" .. r.name .. "|" .. tostring(r.paired) .. "|" .. tostring(r.connected) .. "|" .. tostring(r.battery) .. "|" .. r.busy
    end
    local joined = table.concat(sig, "\n")
    if joined ~= bt_sig then
        bt_sig = joined
        model.bt_devices = rows
        -- the open row follows its device to wherever the sort put it, so the open space slides there
        if bt_open_addr then
            local at = -1
            for i, r in ipairs(rows) do
                if r.address == bt_open_addr then at = i - 1 end
            end
            if at ~= fact.bt_open_row then fact.bt_open_row = at end
        end
        bt_prof_refresh()
        bt_dev_refresh()
        bt_place_open()
    end
end

sys.watch("bluetooth", function(b)
    bt_last = b
    bt_render()
end)

on("fact:bt_open_row", function(i)
    local d = i >= 0 and bt_list[i + 1] or nil
    if d and d.hd > 0 then d = nil end
    bt_open_addr = d and d.address or nil
    bt_prof_refresh()
    bt_dev_refresh()
    bt_place_open()
end)

-- The audio profile of the open, connected device (High Fidelity, Headset, Off...). PipeWire keeps it on the device's card, so it is read with
-- `pactl -f json list cards` and set with `pactl set-card-profile`, as the mixer does. A call flips a headset to the telephone profile (mono, mic on)
-- and nothing flips it back, which is what this is for. A profile the device does not offer right now is left out: its pill would do nothing.
-- It is read when a row opens, when the list changes (a connection) and every few seconds while one is open, since a call can change it.
do
local BTP = { card = nil, profs = {}, active = nil }

local function bt_prof_label(name)
    local n = name:lower()
    if n == "off" then return tr("Off") end
    local codec = (n:match("^a2dp%-sink[-_]?(.*)$"))
    if codec then return codec == "" and "Hi-Fi" or ("Hi-Fi (" .. codec:upper():gsub("_", " ") .. ")") end
    codec = (n:match("^headset%-head%-unit[-_]?(.*)$")) or (n:match("^handsfree%-head%-unit[-_]?(.*)$"))
    if codec then return codec == "" and tr("Headset") or (tr("Headset") .. " (" .. codec:upper():gsub("_", " ") .. ")") end
    if n:find("^a2dp%-source") then return tr("Audio source") end
    return name
end

local function bt_prof_rank(name)
    local n = name:lower()
    if n:find("^a2dp%-sink") then return 0 end
    if n:find("^headset") or n:find("^handsfree") then return 1 end
    if n == "off" then return 9 end
    return 5
end

local function bt_prof_show()
    local n = #BTP.profs
    for i = 0, 5 do
        local pr = BTP.profs[i + 1]
        fact["bt_po." .. i] = pr ~= nil
        fact["bt_pa." .. i] = pr ~= nil and pr.name == BTP.active
        text["bt_pl." .. i] = pr and pr.label or ""
    end
    -- the heading and its hairline (30), then two to a line, 26 apart; nothing to choose between with fewer than two
    fact.bt_pf_h = n >= 2 and (math.ceil(n / 2) * 26 + 30) or 0
end

local function bt_prof_clear()
    BTP.card, BTP.profs, BTP.active = nil, {}, nil
    bt_prof_show()
end

bt_prof_refresh = function()
    local addr = bt_open_addr
    local dev
    for _, r in ipairs(bt_list) do if r.address == addr then dev = r end end
    if not addr or not dev or not dev.connected then
        if BTP.card ~= nil or #BTP.profs > 0 then bt_prof_clear() end
        return
    end
    local want = ("bluez_card." .. addr:gsub(":", "_")):upper()
    run("pactl", { "-f", "json", "list", "cards" }, function(out, code)
        if code ~= 0 or bt_open_addr ~= addr then return end
        local ok, cards = pcall(json.decode, out or "")
        if not ok or type(cards) ~= "table" then return end
        local found
        for _, c in ipairs(cards) do
            if type(c) == "table" and type(c.name) == "string" and c.name:upper() == want then found = c end
        end
        if not found or type(found.profiles) ~= "table" then
            -- the card is not there (yet): nothing to choose from
            bt_prof_clear()
            return
        end
        local profs = {}
        for pn, p in pairs(found.profiles) do
            local off = type(p) == "table" and (p.available == false or p.available == "no")
            if not off then profs[#profs + 1] = { name = pn, label = bt_prof_label(pn) } end
        end
        table.sort(profs, function(x, y)
            local rx, ry = bt_prof_rank(x.name), bt_prof_rank(y.name)
            if rx ~= ry then return rx < ry end
            return x.name < y.name
        end)
        while #profs > 6 do table.remove(profs) end
        BTP.card, BTP.profs, BTP.active = found.name, profs, found.active_profile
        bt_prof_show()
    end)
end

on("bt_prof_set", function(i)
    local pr = BTP.profs[math.floor(i + 0.5) + 1]
    if not pr or not BTP.card then return end
    BTP.active = pr.name                      -- the pill answers at once; the next read says what PipeWire did
    bt_prof_show()
    run("pactl", { "set-card-profile", BTP.card, pr.name }, function()
        after(600, bt_prof_refresh)
    end)
end)

every(3000, function()
    if bt_open_addr then bt_prof_refresh() end
end)
end

-- What the open device lets you change (its name, and whether it may reconnect by itself) and what this computer shows
-- of itself. BlueZ keeps "trusted" on the device: a trusted one may connect without asking, which is the auto-connect.
-- A device's name is its Alias, set over D-Bus (`bluetoothctl` can only rename the adapter). Both are read when a row
-- opens and when the list changes; the adapter every few seconds, since "discoverable" times out by itself.
do
local adapter = "hci0"
local trusted = false
local discoverable = false
local rename_for = nil

run("busctl", { "--system", "tree", "org.bluez", "--list" }, function(out, code)
    if code ~= 0 then return end
    for path in (out or ""):gmatch("[^\n]+") do
        local a = path:match("^/org/bluez/(hci%d+)%s*$")
        if a then adapter = a; return end
    end
end)

local function adapter_refresh()
    if not (bt_last and bt_last.powered) then return end
    run("bluetoothctl", { "show" }, function(out, code)
        if code ~= 0 then return end
        out = out or ""
        text.bt_adapter = out:match("\n%s*Alias: ([^\n]*)") or ""
        text.bt_adapter_addr = out:match("Controller (%x%x:%x%x:%x%x:%x%x:%x%x:%x%x)") or ""
        discoverable = out:match("\n%s*Discoverable: (%a+)") == "yes"
        fact.bt_discoverable = discoverable
    end)
end

bt_dev_refresh = function()
    local addr = bt_open_addr
    local dev
    for _, r in ipairs(bt_list) do if r.address == addr then dev = r end end
    if not addr or not dev or not (dev.paired or dev.connected) then
        fact.bt_set_h = 0
        rename_for = nil
        return
    end
    fact.bt_set_h = 74
    if rename_for ~= addr then
        rename_for = addr
        text.bt_rename = dev.name
    end
    run("bluetoothctl", { "info", addr }, function(out, code)
        if code ~= 0 or bt_open_addr ~= addr then return end
        trusted = (out or ""):match("Trusted: (%a+)") == "yes"
        fact.bt_trusted = trusted
    end)
end

on("bt_trust_toggle", function()
    local addr = bt_open_addr
    if not addr then return end
    trusted = not trusted
    fact.bt_trusted = trusted
    run("bluetoothctl", { trusted and "trust" or "untrust", addr }, function() bt_dev_refresh() end)
end)

on("bt_rename_go", function()
    local addr = bt_open_addr
    local name = (text.bt_rename or ""):match("^%s*(.-)%s*$")
    if not addr or name == "" then return end
    local path = "/org/bluez/" .. adapter .. "/dev_" .. addr:gsub(":", "_")
    run("busctl", { "--system", "set-property", "org.bluez", path, "org.bluez.Device1", "Alias", "s", name }, function() end)
end)

on("bt_disc_toggle", function()
    local want = not discoverable
    discoverable = want
    fact.bt_discoverable = want
    if want then
        run("bluetoothctl", { "pairable", "on" }, function()
            run("bluetoothctl", { "discoverable", "on" }, function() adapter_refresh() end)
        end)
    else
        run("bluetoothctl", { "discoverable", "off" }, function() adapter_refresh() end)
    end
end)

adapter_refresh()
-- The adapter's name and "discoverable" are only drawn in the Bluetooth window: read while it is open, not all day.
on("fact:panel_sub", function(v) if tostring(v) == "btview" then adapter_refresh() end end)
every(5000, function() if tostring(fact.panel) == "controls" and tostring(fact.panel_sub) == "btview" then adapter_refresh() end end)
end

-- Asks BlueZ for something slow, and shows that it was asked. `kind` 1 connecting, 2 disconnecting. If BlueZ has
-- not answered in twenty seconds the row says it could not, for three, and goes back to what it was.
local function bt_ask(d, kind, call)
    bt_gen = bt_gen + 1
    local gen = bt_gen
    bt_pending[d.address] = { kind = kind, row = d, gen = gen }
    bt_render()
    pcall(sys.call, call, d.address)   -- (it can refuse, `busy` while another device pairs: the timers below must still be set, or the row says "connecting" for good)
    after(20000, function()
        local p = bt_pending[d.address]
        if p and p.gen == gen then
            p.kind = 3
            bt_render()
            after(3000, function()
                local q = bt_pending[d.address]
                if q and q.gen == gen then
                    bt_pending[d.address] = nil
                    bt_render()
                end
            end)
        end
    end)
end

on("bt_pick", function(i)
    local d = bt_list[i + 1]
    if not d or d.hd > 0 or d.busy == 1 or d.busy == 2 then return end
    if d.connected then
        bt_ask(d, 2, "bluetooth.disconnect")
    elseif d.gone then
        -- BlueZ has forgotten it: look for it again (shown as connecting meanwhile), and connect once it is back; after ten seconds without it,
        -- the row says it could not, as a connection that is not answered does
        bt_pending[d.address] = { kind = 1, row = d, gen = -1 }
        bt_render()
        BT_SEEN.scan(10)
        local tries = 0
        local function look()
            tries = tries + 1
            for _, x in ipairs((bt_last and bt_last.devices) or {}) do
                if x.address == d.address then
                    bt_pending[d.address] = nil
                    return bt_ask(d, 1, "bluetooth.connect")
                end
            end
            if tries < 20 then return after(500, look) end
            local p = bt_pending[d.address]
            if p and p.gen == -1 then
                p.kind = 3
                bt_render()
                after(3000, function()
                    local q = bt_pending[d.address]
                    if q and q.gen == -1 then bt_pending[d.address] = nil; bt_render() end
                end)
            end
        end
        after(500, look)
    else
        bt_ask(d, 1, "bluetooth.connect")
    end
end)

on("bt_forget", function(i)
    local d = bt_list[i + 1]
    if not d or d.hd > 0 then return end
    bt_pending[d.address] = nil
    pcall(sys.call, "bluetooth.forget", d.address)
    fact.bt_open_row = -1
    bt_open_addr = nil   -- (a fact the logic sets fires no `fact:` handler: left set, the row opened again by itself when the device was next seen)
end)

-- A scan gives the scene no sign of its own, so it is told to show one. Discovery is held open by
-- `bluetoothctl --timeout 12 scan on`: pleamar's own `bluetooth.scan` answers
-- without an error but BlueZ never starts discovering (`Discovering` stays "no"), while this does, and the
-- service picks up what it finds. It ends by itself after twelve seconds.
function BT_SEEN.scan(secs)
    if bt_scanning then return end
    if not (bt_last and bt_last.powered) then return end   -- nothing to scan with while Bluetooth is off
    bt_scanning = true
    fact.bt_scanning = true
    bt_render()
    run("bluetoothctl", { "--timeout", tostring(secs), "scan", "on" }, function()
        bt_scanning = false
        fact.bt_scanning = false
        bt_render()
    end)
end
on("bt_scan", function() BT_SEEN.scan(12) end)
-- The window closed: what the scans found is let go (BlueZ has forgotten most of it by now anyway).
function BT_SEEN.clear()
    if next(BT_SEEN.rows) == nil then return end
    BT_SEEN.rows = {}
    bt_render()
end
on("fact:panel_sub", function(v) if tostring(v) ~= "btview" then BT_SEEN.clear() end end)
on("fact:panel", function(v) if tostring(v) ~= "controls" then BT_SEEN.clear() end end)
end

-- Wi-Fi asks NetworkManager once and the answer arrives within a few seconds, so its spinner is timed. As with
-- Bluetooth, pleamar's own `network.scan` returns without an error but NetworkManager's `LastScan` never moves;
-- `nmcli device wifi rescan` does move it, so the rescan goes through that. NetworkManager refuses a rescan
-- straight after another one, and says so: the spinner is shown regardless, since the list is fresh anyway.
local wifi_scanning = false
on("wifi_scan", function()
    if wifi_scanning then return end
    wifi_scanning = true
    fact.wifi_scanning = true
    run("nmcli", { "device", "wifi", "rescan" }, function()
        after(3500, function()
            wifi_scanning = false
            fact.wifi_scanning = false
            emit("wifi_scan_done", 1)
        end)
    end)
end)

-- The Wi-Fi window's list is built here from `nmcli`, because the network service has no band, channel or speed. A network
-- shows up once however many access points carry it (the one in use, else the strongest), sorted: in use, saved, then by
-- signal. The one in use also gets its address details from `nmcli device show`. As with Bluetooth, the open row is
-- remembered by name, since its position moves when the list re-sorts.
do
local WF = { rows = {}, sig = nil, open = nil, dev = nil, known = {}, busy = {}, gen = 0 }

-- `nmcli -t` puts a backslash before a ":" or "\" inside a value
local function nm_fields(line)
    local f, cur, i = {}, "", 1
    while i <= #line do
        local c = line:sub(i, i)
        if c == "\\" then cur = cur .. line:sub(i + 1, i + 1); i = i + 2
        elseif c == ":" then f[#f + 1] = cur; cur = ""; i = i + 1
        else cur = cur .. c; i = i + 1 end
    end
    f[#f + 1] = cur
    return f
end

local function wf_security(s)
    s = s or ""
    if s == "" or s == "--" then return "Open" end
    if s:find("WPA3") then return "WPA3" end
    if s:find("WPA2") then return "WPA2" end
    if s:find("WPA1") or s:find("WPA") then return "WPA" end
    if s:find("WEP") then return "WEP" end
    return s
end

local wf_details
local function wf_show()
    local open_row
    for _, r in ipairs(WF.rows) do if r.ssid == WF.open then open_row = r end end
    -- the details block under the connected network's buttons: six lines of 16 and a little air
    fact.wifi_pf_h = (open_row and open_row.active) and 104 or 0
    if open_row and open_row.active then wf_details() end
end

local function wf_render(rows)
    for _, r in ipairs(rows) do
        local b = WF.busy[r.ssid]
        r.busy = 0
        if b then
            if (b.kind == 1 and r.active) or (b.kind == 2 and not r.active) then WF.busy[r.ssid] = nil
            else r.busy = b.kind end
        end
    end
    local parts = {}
    for i, r in ipairs(rows) do
        parts[i] = table.concat({ r.bands or "", r.ssid, tostring(r.active), tostring(r.known), tostring(r.secure), r.band, r.chan, r.rate, r.sec, r.busy, math.floor(r.strength * 20) }, "|")
    end
    local sig = table.concat(parts, "\n")
    WF.rows = rows
    if sig ~= WF.sig then
        WF.sig = sig
        model.wifi_nets = rows
        if WF.open then
            local at = -1
            for i, r in ipairs(rows) do if r.ssid == WF.open then at = i - 1 end end
            if at ~= fact.wifi_open_row then fact.wifi_open_row = at end
        end
    end
    wf_show()
end

local function wf_refresh()
    run("nmcli", { "-t", "-f", "NAME,TYPE", "connection", "show" }, function(out, code)
        if code == 0 then
            local known = {}
            for line in (out or ""):gmatch("[^\n]+") do
                local f = nm_fields(line)
                if f[2] == "802-11-wireless" then known[f[1]] = true end
            end
            WF.known = known
        end
        run("nmcli", { "-t", "-f", "IN-USE,SSID,SIGNAL,FREQ,CHAN,RATE,SECURITY", "device", "wifi", "list" }, function(o2, c2)
            if c2 ~= 0 then return end
            local best, bandset = {}, {}
            for line in (o2 or ""):gmatch("[^\n]+") do
                local f = nm_fields(line)
                local ssid = f[2] or ""
                if ssid ~= "" then
                    local mhz = tonumber((f[4] or ""):match("%d+")) or 0
                    local row = {
                        ssid = ssid, active = f[1] == "*", known = WF.known[ssid] == true,
                        strength = (tonumber(f[3]) or 0) / 100,
                        band = mhz >= 5925 and 6 or (mhz >= 4900 and 5 or (mhz > 0 and 2 or 0)),
                        chan = tonumber(f[5]) or 0, rate = tonumber((f[6] or ""):match("%d+")) or 0,
                        sec = wf_security(f[7]), busy = 0,
                    }
                    row.secure = row.sec ~= "Open"
                    local old = best[ssid]
                    bandset[ssid] = bandset[ssid] or {}
                    bandset[ssid][row.band] = true
                    if not old or (row.active and not old.active) or (not old.active and row.strength > old.strength) then
                        best[ssid] = row
                    end
                end
            end
            local rows = {}
            for _, r in pairs(best) do
                -- a network on several bands says all of them; the details are those of the strongest access point
                local names = {}
                for _, b in ipairs({ 2, 5, 6 }) do
                    if bandset[r.ssid][b] then names[#names + 1] = b == 2 and "2.4" or tostring(b) end
                end
                r.bands = #names > 0 and (table.concat(names, "/") .. " GHz") or ""
                r.bandw = #names > 0 and math.floor(14 + 5.6 * #r.bands) or 0
                rows[#rows + 1] = r
            end
            table.sort(rows, function(x, y)
                if x.active ~= y.active then return x.active end
                if x.known ~= y.known then return x.known end
                if x.strength ~= y.strength then return x.strength > y.strength end
                return x.ssid:lower() < y.ssid:lower()
            end)
            while #rows > 16 do table.remove(rows) end
            wf_render(rows)
        end)
    end)
end

wf_details = function()
    local function show(ip, gw, mac)
        text.wf_ip, text.wf_gw, text.wf_mac = ip or "", gw or "", mac or ""
    end
    local function read(dev)
        run("nmcli", { "-t", "-f", "IP4.ADDRESS,IP4.GATEWAY,GENERAL.HWADDR", "device", "show", dev }, function(out, code)
            if code ~= 0 then return end
            local ip, gw, mac
            for line in (out or ""):gmatch("[^\n]+") do
                local k, v = line:match("^([%w%.]+)[^:]*:(.*)$")
                if k == "IP4.ADDRESS" and not ip then ip = (v:gsub("\\", ""):gsub("/%d+$", ""))
                elseif k == "IP4.GATEWAY" then gw = v
                elseif k == "GENERAL.HWADDR" then mac = (v:gsub("\\", "")) end
            end
            show(ip, gw, mac)
        end)
    end
    if WF.dev then return read(WF.dev) end
    run("nmcli", { "-t", "-f", "DEVICE,TYPE", "device" }, function(out)
        for line in (out or ""):gmatch("[^\n]+") do
            local f = nm_fields(line)
            if f[2] == "wifi" then WF.dev = f[1]; return read(f[1]) end
        end
    end)
end

-- Whether this machine has a Wi-Fi adapter at all (a desktop with only a cable does not): the Control Center's Wi-Fi tile is greyed out without one. Asked of NetworkManager now and every
-- half minute (a USB adapter can be plugged in); if it does not answer, the tile is left as it was.
do
    local function wifi_hw_check()
        run("nmcli", { "-t", "-f", "DEVICE,TYPE", "device" }, function(out, code)
            if code ~= 0 or type(out) ~= "string" or out == "" then return end
            local has = false
            for line in out:gmatch("[^\n]+") do
                if nm_fields(line)[2] == "wifi" then has = true break end
            end
            if fact.wifi_hw ~= has then fact.wifi_hw = has end
        end)
    end
    wifi_hw_check()
    every(30000, wifi_hw_check)
end

on("fact:wifi_open_row", function(i)
    local r = i >= 0 and WF.rows[i + 1] or nil
    WF.open = r and r.ssid or nil
    wf_show()
end)

local function wf_ask(r, kind, call, ...)
    WF.gen = WF.gen + 1
    local gen = WF.gen
    WF.busy[r.ssid] = { kind = kind, gen = gen }
    wf_render(WF.rows)
    pcall(sys.call, call, ...)   -- (it can refuse: the timer below must still be set, or the row stays busy for good)
    after(15000, function()
        local b = WF.busy[r.ssid]
        if b and b.gen == gen then
            WF.busy[r.ssid] = nil
            wf_refresh()
        end
    end)
    after(3000, wf_refresh)
end

on("wifi_pick", function(i)
    local r = WF.rows[math.floor(i + 0.5) + 1]
    if not r or r.busy ~= 0 then return end
    if r.active then wf_ask(r, 2, "network.disconnect")
    else wf_ask(r, 1, "network.connect", r.ssid) end
end)

on("wifi_join_go", function(i)
    local r = WF.rows[math.floor(i + 0.5) + 1]
    local pw = text.wifi_pw
    if not r or r.busy ~= 0 or not pw or pw == "" then return end
    text.wifi_pw = ""
    wf_ask(r, 1, "network.connect", r.ssid, pw)
end)

on("wifi_forget", function(i)
    local r = WF.rows[math.floor(i + 0.5) + 1]
    if not r then return end
    pcall(sys.call, "network.forget", r.ssid)
    fact.wifi_open_row = -1
    WF.open = nil        -- (a fact the logic sets fires no `fact:` handler: left set, the row opened again by itself at the next refresh)
    after(1500, wf_refresh)
end)

on("wifi_copy_ip", function()
    local ip = text.wf_ip
    if ip and ip ~= "" then run("wl-copy", {}, function() end, { input = ip, output = false }) end
end)

-- The list is only drawn in the Controls drawer's Wi-Fi window, so it is only read while that is open (and once as it opens): `nmcli device wifi
-- list` starts a scan of the air whenever the last one is older than half a minute, so asking it all day kept the radio scanning all day.
function WF.shown() return tostring(fact.panel) == "controls" and tostring(fact.panel_sub) == "netview" end
sys.watch("network", function() if WF.shown() then wf_refresh() end end)
on("fact:panel_sub", function(v) if tostring(v) == "netview" then wf_refresh() end end)
every(6000, function() if WF.shown() then wf_refresh() end end)
on("wifi_scan_done", wf_refresh)
end

-- Where the sound can go. PipeWire's names come with the whole card model in
-- them, so they are only tidied (spaces); the scene truncates to fit its row.
-- The ids stay here: the scene only knows positions, and asks for one by number.
local out_ids = {}

sys.watch("audio", function(a)
    local rows, ids, current = {}, {}, ""
    for _, o in ipairs(a.outputs or {}) do
        local name = tostring(o.name):gsub("%s+", " ")
        rows[#rows + 1] = { name = name, current = o.default == true }
        ids[#ids + 1] = o.id
        if o.default == true then current = name end
    end
    out_ids = ids
    model.outlist = rows
    text.outname = current
end)

on("pick_out", function(i)
    local id = out_ids[i + 1]
    if id ~= nil then sys.call("audio.default", id) end
end)

-- The speaker icon: silence it, or bring the sound back.
on("mute", function()
    sys.call("audio.mute")
end)

-- ── the calendar ────────────────────────────────────────────────────
--  Reminders kept in `calendar.json`, a month on screen (six weeks) and the day
--  that is chosen. Writing «3:30pm Call mom» makes a reminder at that time; with
--  no time it is for the whole day. When its time comes, a notification goes out
--  (`notify-send`, to whoever receives them), once: it is marked so that a restart
--  does not say it again. The layout of the month and the way of saving are
--  Marea's calendar's, with weeks that start on Sunday and times in 12 hours.
local function key(y, m, d) return string.format("%04d-%02d-%02d", y, m, d) end
local function today()
    local t = os.date("*t")
    return t.year, t.month, t.day
end
-- (In a block of its own, like the Display page's: the file's top level is near Luau's limit of 200 locals in one scope.)
do
local SUNDAY_FIRST = true
local MONTHS = { "January", "February", "March", "April", "May", "June", "July",
                 "August", "September", "October", "November", "December" }
local DAYS = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }

local cal = { events = {}, year = 0, month = 0, sel = nil, rows = {} }

local function days_in(y, m)
    if m == 2 and (y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0)) then return 29 end
    return ({ 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 })[m]
end
--  0 for the first day of the week, whichever that is.
local function weekday(y, m, d)
    local w = os.date("*t", os.time({ year = y, month = m, day = d, hour = 12 })).wday   -- 1 is Sunday
    if SUNDAY_FIRST then return w - 1 end
    return (w + 5) % 7
end
local function parse_key(k)
    local y, m, d = k:match("^(%d+)-(%d+)-(%d+)$")
    return tonumber(y), tonumber(m), tonumber(d)
end
local function time12(hhmm)
    local h, mi = hhmm:match("^(%d+):(%d+)$")
    return clock_text(tonumber(h), tonumber(mi), "tight")
end
local function on_day(k)
    local list = {}
    for _, e in ipairs(cal.events) do
        if e.date == k then list[#list + 1] = e end
    end
    -- and the calendars from the web (logic/calsync.luau), read-only
    if cal.sync then for _, e in ipairs(cal.sync.day(k)) do list[#list + 1] = e end end
    --  Whole-day ones first, then by time.
    table.sort(list, function(a, b) return (a.time or "") < (b.time or "") end)
    return list
end

local function save_calendar()
    pcall(sys.call, "files.write", "calendar.json", { events = cal.events })
end
do
    local ok, loaded = pcall(sys.ask, "files.read", "calendar.json", "json")
    if ok and type(loaded) == "table" and type(loaded.events) == "table" then cal.events = loaded.events end
end

local function paint_calendar()
    local trf = require("logic/i18n")()
    local y, m = cal.year, cal.month
    text["cal.month"] = trf("{month} {year}", { month = tr(MONTHS[m]), year = y })
    text["cal.mname"] = tr(MONTHS[m])
    text["cal.yr"] = tostring(y)
    --  The week's letters, one row a language and split here: seven keys would repeat "T" and "S", and a key written twice is a compile error.
    local wdl = string.split(tr(SUNDAY_FIRST and "S M T W T F S" or "M T W T F S S"), " ")
    for w = 1, 7 do text["cal.wd." .. w] = wdl[w] end
    --  The grid starts on the first day of the week the 1st falls in.
    local py, pm = y, m - 1
    if pm < 1 then py, pm = y - 1, 12 end
    local lead = weekday(y, m, 1)
    local ty, tm, td = today()
    local d, gy, gm = days_in(py, pm) - lead + 1, py, pm
    if lead == 0 then d, gy, gm = 1, y, m end
    local counts = {}
    for _, e in ipairs(cal.events) do counts[e.date] = (counts[e.date] or 0) + 1 end
    if cal.sync then cal.sync.count(counts) end
    for k = 0, 41 do
        local kk = key(gy, gm, d)
        fact["cal.day." .. k] = d
        fact["cal.in." .. k] = gm == m
        fact["cal.today." .. k] = gy == ty and gm == tm and d == td
        fact["cal.n." .. k] = counts[kk] or 0
        if kk == cal.sel then fact["cal.sel"] = k end
        d = d + 1
        if d > days_in(gy, gm) then
            d, gm = 1, gm + 1
            if gm > 12 then gm, gy = 1, gy + 1 end
        end
    end
    local sy, sm, sd = parse_key(cal.sel)
    local wday = os.date("*t", os.time({ year = sy, month = sm, day = sd, hour = 12 })).wday   -- 1 is Sunday
    text["cal.sel_title"] = trf("{day}, {month} {d}", { day = tr(DAYS[wday]), month = tr(MONTHS[sm]), d = sd })
    fact["cal.twd"] = weekday(ty, tm, td)
    --  The chosen day in big: its number, weekday and month apart; which day of the forecast it is (-1: none), and whether it is today.
    text["cal.sel_dnum"] = tostring(sd)
    text["cal.sel_wday"] = tr(DAYS[wday])
    text["cal.sel_mon"] = tr(MONTHS[sm])
    local ahead = math.floor((os.time({ year = sy, month = sm, day = sd, hour = 12 }) - os.time({ year = ty, month = tm, day = td, hour = 12 })) / 86400 + 0.5)
    fact["cal.sel_wx"] = (ahead >= 0 and ahead < 7) and ahead or -1
    fact["cal.sel_today"] = ahead == 0
    local nt = os.date("*t")
    fact["cal.dayfrac"] = (nt.hour * 60 + nt.min) / 1440
    local list = on_day(cal.sel)
    text["cal.sel_sub"] = #list == 0 and tr("Free day") or (#list == 1 and tr("1 reminder") or require("logic/i18n")()("{n} reminders", { n = #list }))
    local rows = {}
    cal.rows = {}
    for i, e in ipairs(list) do
        if i <= 12 then          -- (`cal_events`' max; the list scrolls, and with calendars from the web a day has more than four)
            local hh, mm = (e.time or ""):match("^(%d+):(%d+)$")
            rows[#rows + 1] = { time = e.time ~= "" and time12(e.time) or tr("all day"), title = e.title, done = e.done == true,
                                at = hh and (tonumber(hh) * 60 + tonumber(mm)) / 1440 or -1, synced = e.synced == true }
            cal.rows[#cal.rows + 1] = e
        end
    end
    model.cal_events = rows
end

--  The day line's "now" moves with the clock (a fact a minute: nothing repaints while the panel is shut).
every(60000, function()
    local nt = os.date("*t")
    fact["cal.dayfrac"] = (nt.hour * 60 + nt.min) / 1440
end)

local function show_month(y, m, sel)
    cal.year, cal.month = y, m
    cal.sel = sel or key(y, m, 1)
    paint_calendar()
end

--  Changing month is animated by the scene: it is told which way (`cal_leave`, -1 back, 1 forward) and slides the grid out, then the
--  new month is painted and `cal_flip` slides it in from the other side. The month being gone to is kept apart (`cal_to`), so a run
--  of presses counts from the last one, and only the last paints.
cal_to = { y = nil, m = nil, seq = 0, wheel = 0 }
function cal_go(y, m, sel)
    local fy, fm = cal_to.y or cal.year, cal_to.m or cal.month
    local dir = (y * 12 + m) - (fy * 12 + fm)
    if dir == 0 and cal_to.y == nil then show_month(y, m, sel) return end
    dir = dir > 0 and 1 or (dir < 0 and -1 or -(cal_to.last or 1))     -- (back where a run of presses started: it comes back the way it went)
    cal_to.last = dir
    cal_to.y, cal_to.m = y, m
    cal_to.seq = cal_to.seq + 1
    local my = cal_to.seq
    emit("cal_leave", dir)
    after(150, function()
        if my ~= cal_to.seq then return end
        cal_to.y, cal_to.m = nil, nil
        show_month(y, m, sel)
        emit("cal_flip", dir)
    end)
end
local function open_today()
    local y, m, d = today()
    cal_to.y, cal_to.m = nil, nil
    cal_to.seq = cal_to.seq + 1
    show_month(y, m, key(y, m, d))
end
on("cal_open", open_today)
on("cal_today", function()
    local y, m, d = today()
    cal_go(y, m, key(y, m, d))
end)
function cal_step(n)
    local y, m = cal_to.y or cal.year, (cal_to.m or cal.month) + n
    if m < 1 then y, m = y - 1, 12 end
    if m > 12 then y, m = y + 1, 1 end
    cal_go(y, m)
end
on("cal_prev", function() cal_step(-1) end)
on("cal_next", function() cal_step(1) end)
--  The wheel over the month: one month a notch, at most one every 180 ms (a touchpad sends a stream).
on("cal_wheel", function(dy)
    local now = os.clock()
    if now - cal_to.wheel < 0.18 then return end
    cal_to.wheel = now
    cal_step((dy or 0) > 0 and -1 or 1)
end)
--  A day of the grid: chosen; if it belongs to the month before or after, that month comes in.
on("cal_pick", function(k)
    k = math.floor(k or 0)
    local lead = weekday(cal.year, cal.month, 1)
    local n = k - lead + 1
    local y, m = cal.year, cal.month
    if n < 1 then
        m = m - 1
        if m < 1 then y, m = y - 1, 12 end
        n = days_in(y, m) + n
    elseif n > days_in(y, m) then
        n = n - days_in(y, m)
        m = m + 1
        if m > 12 then y, m = y + 1, 1 end
    end
    if y == cal.year and m == cal.month then show_month(y, m, key(y, m, n)) else cal_go(y, m, key(y, m, n)) end
end)

--  «3:30pm Call mom», «3pm call», «15:30 dentist», «18h gym», «18.30 dinner»;
--  anything else is for the whole day. Returns the time as "HH:MM", and the words.
local function parse_line(line)
    local h, mi, ap, rest = line:match("^(%d%d?):(%d%d)%s*([aApP][mM])%s+(.+)$")
    if not h then
        h, ap, rest = line:match("^(%d%d?)%s*([aApP][mM])%s+(.+)$")
        mi = "00"
    end
    if h then
        h, mi = tonumber(h), tonumber(mi)
        if h >= 1 and h <= 12 and mi < 60 then
            local pm = ap:lower() == "pm"
            if h == 12 then h = pm and 12 or 0 else h = pm and h + 12 or h end
            return string.format("%02d:%02d", h, mi), rest
        end
    end
    h, mi, rest = line:match("^(%d%d?)[:%.h](%d%d)%s+(.+)$")
    if not h then
        h, rest = line:match("^(%d%d?)h%s+(.+)$")
        mi = "00"
    end
    if h and tonumber(h) < 24 and tonumber(mi) < 60 then
        return string.format("%02d:%02d", tonumber(h), tonumber(mi)), rest
    end
    return "", line
end

local function add_line(value)
    local line = (value or ""):match("^%s*(.-)%s*$")
    if line == "" then return end
    local time, title = parse_line(line)
    table.insert(cal.events, { date = cal.sel, time = time, title = title })
    save_calendar()
    text.cal_new = ""
    paint_calendar()
end
on("submit:cal_new", add_line)
on("cal_add", function() add_line(text.cal_new) end)

on("cal_check", function(i)
    local e = cal.rows[(i or 0) + 1]
    if e == nil then return end
    if e.synced then cal.sync.toggle(e.key); paint_calendar() return end
    e.done = not (e.done == true)
    save_calendar()
    paint_calendar()
end)
on("cal_delete", function(i)
    local e = cal.rows[(i or 0) + 1]
    if e == nil or e.synced then return end     -- (one from a calendar on the web is not drawn with a cross)
    for k, x in ipairs(cal.events) do
        if x == e then table.remove(cal.events, k); break end
    end
    save_calendar()
    paint_calendar()
end)

--  Every twenty seconds: tell what is due, and once. A reminder is due for five
--  minutes after its time, so a slept laptop does not read out the whole morning.
--  Also, if the day has turned over, the grid moves its «today» ring.
local painted_day = ""
every(20000, function()
    local y, m, d = today()
    local t = os.date("*t")
    local now = t.hour * 60 + t.min
    local k = key(y, m, d)
    local changed = false
    for _, e in ipairs(cal.events) do
        if e.date == k and e.time ~= "" and not e.told and not e.done then
            local eh, em = e.time:match("^(%d+):(%d+)$")
            local at = tonumber(eh) * 60 + tonumber(em)
            if now >= at and now < at + 5 then
                -- Do Not Disturb holds it back, but it still counts as told.
                if not dnd then
                    run("notify-send", { "-a", "Reminder", "--", e.title, time12(e.time) }, function() end)   -- (`--`: a reminder that starts with a dash is not an option)
                end
                e.told = true
                changed = true
            end
        end
    end
    if changed then save_calendar(); paint_calendar() end
    if painted_day ~= k then
        painted_day = k
        if cal.year == 0 or (cal.sel == nil) then open_today() else paint_calendar() end
    end
end)
cal.sync = require("logic/calsync")(function() if cal.year ~= 0 and cal.sel then paint_calendar() end end, function() return dnd == true end, time12)
--  The card's own words (the week's letters, the month, the quiet day) are written again when the language changes.
table.insert(lang_hooks, function() if cal.year ~= 0 and cal.sel then paint_calendar() end end)
open_today()
painted_day = key(today())

end
-- The running windows. Hyprland is asked for them (`hyprctl clients`), since the window service
-- gives no list there; the panel under the window title keeps them fresh while it is open. A row's
-- icon is the icon of the app whose `.desktop` file that window's class belongs to (by id,
-- StartupWMClass or name), else the class as an icon name.
local apps_by_class = {}
local task_addrs = {}
local last_task_sig = nil

local function parse_clients(out)
    local list, cur = {}, nil
    for line in out:gmatch("[^\n]+") do
        local addr = line:match("^Window (%x+) %->")
        if addr then
            cur = { addr = addr }
            list[#list + 1] = cur
        elseif cur then
            local k, v = line:match("^%s+([%w]+): ?(.*)$")
            if k then cur[k] = v end
        end
    end
    return list
end

-- How many windows each workspace row of the dashboard's Apps tab has (`tw.1`..`tw.9`: the ninth holds any other: scratchpad, none).
monnames = {}            -- pleamar-wm's monitors' names, by index (refresh_tasks_wm)
-- The live pictures on the Apps tab's window tiles. `tpx.wins` is the list as the tab shows it (each window's program and title, in the
-- order of `model.tasks`); each is matched to its entry in pleamar's `thumbnails` service (by program and title, then by program alone) and
-- the scene is told that entry's picture (`tpic.N`, with `tsnap.N` saying there is one). Only while the tab is open are those windows
-- copied live; shut, nothing is asked for. The service's reports come through the overview's watch (`tpx.thumbs`).
tpx = { wins = {}, list = {}, open = false, sig = "", said = {} }
function tpx.sync()
    if not tpx.open then return end
    local taken, ids = {}, {}
    local function find(w, strict)
        local app = (w.app or ""):lower()
        for t, e in ipairs(tpx.list) do
            if not taken[t] and (e.app or ""):lower() == app and (not strict or (e.title or "") == w.title) then return t end
        end
    end
    local hit = {}
    for i = 1, 12 do local w = tpx.wins[i]; if w then hit[i] = find(w, true); if hit[i] then taken[hit[i]] = true end end end
    for i = 1, 12 do local w = tpx.wins[i]; if w and not hit[i] then hit[i] = find(w, false); if hit[i] then taken[hit[i]] = true end end end
    for i = 1, 12 do
        local e = hit[i] and tpx.list[hit[i]]
        local pic = (e and e.picture) or ""
        if e and e.id then ids[#ids + 1] = tostring(e.id) end
        local asp = tpx.wins[i] and tpx.wins[i].asp or 0
        if asp < 0.1 or asp > 10 then asp = 16 / 9 end
        fact["tasp." .. (i - 1)] = asp                                   -- the window's own shape: its picture fills the tile without being squashed
        if tpx.said[i] ~= pic then
            tpx.said[i] = pic
            text["tpic." .. (i - 1)] = pic
            fact["tsnap." .. (i - 1)] = pic ~= ""
        end
    end
    THUMB_UNTIL = math.max(THUMB_UNTIL or 0, os.time() + 5)             -- these captures are ours: the screen-sharing light ignores them
    local raw = {}
    for i = 1, 12 do local e = hit[i] and tpx.list[hit[i]]; if e and e.id then raw[#raw + 1] = e.id end end
    table.sort(ids)
    local sig = table.concat(ids, ",")
    if sig ~= tpx.sig then
        tpx.sig = sig
        if fact.ov_open == true then return end                        -- the overview has every window live already
        if #raw > 0 then sys.call("thumbnails.live", raw) else sys.call("thumbnails.live") end
    end
end
function tpx.thumbs(list) tpx.list = list; tpx.sync() end
function tpx.set(v)
    if v == tpx.open then return end
    tpx.open = v
    tpx.sig = "\0"                                                     -- ask again whatever was asked before
    if v then return tpx.sync() end
    if fact.ov_open ~= true then sys.call("thumbnails.live"); THUMB_UNTIL = os.time() + 4 end
end
task_cards = {}          -- each Apps card's first window, by card (pleamar-wm)
function task_ws_counts(rows, keys, labels, act)
    for k = 1, 9 do
        text["twl." .. k] = (labels and labels[k]) or tostring(k)
        fact["twa." .. k] = (act == k)
    end
    fact.tw_map = labels ~= nil
    local n, by = {}, {}
    for k = 1, 9 do n[k] = 0; by[k] = {} end
    for i, r in ipairs(rows) do n[r.wsn] = n[r.wsn] + 1; by[r.wsn][#by[r.wsn] + 1] = i end
    for k = 1, 9 do
        -- each window's place among its workspace's (`wi`, for the mock monitors): by a key that does not change while the window lives, so they do not shuffle as the focus moves
        table.sort(by[k], function(a, b) return tostring(keys[a]) < tostring(keys[b]) end)
        for j, i in ipairs(by[k]) do rows[i].wi = j - 1 end
        fact["tw." .. k] = n[k]
    end
end

-- Under pleamar-wm the list comes from its scene: every slot (0 to 15) that is open, with its title, program, workspace and focus.
-- Two connections in all (`say_many`): which slots are open, then the four things about each open one.
function refresh_tasks_wm()
    local function finish(slots)
        local list = {}
        for i = 0, 15 do if slots[i] then list[#list + 1] = slots[i] end end
        table.sort(list, function(a, b)
            if a.active ~= b.active then return a.active end
            if a.wsn ~= b.wsn then return a.wsn < b.wsn end
            return a.title:lower() < b.title:lower()
        end)
        -- Each monitor has workspaces of its own here (workspace 1 on one is not workspace 1 on the other), so a card is a workspace on a
        -- monitor: the cards in order of monitor, then workspace, the first eight given a card, the rest (and workspaces past 8) in Other.
        local groups, seen = {}, {}
        for _, w in ipairs(list) do
            local g = tostring(w.screen) .. ":" .. tostring(w.wsn)
            if not seen[g] and w.wsn >= 1 then seen[g] = true; groups[#groups + 1] = { screen = w.screen, wsn = w.wsn, key = g } end
        end
        table.sort(groups, function(a, b) if a.screen ~= b.screen then return a.screen < b.screen end return a.wsn < b.wsn end)
        local card, labels, act = {}, {}, nil
        local many = (monnames[1] or "") ~= ""
        for c, g in ipairs(groups) do
            if c > 8 then break end
            card[g.key] = c
            local name = monnames[g.screen] or ""
            labels[c] = (many and name ~= "") and (tostring(g.wsn) .. "  ·  " .. name) or tostring(g.wsn)
        end
        local rows, keys = {}, {}
        task_addrs = {}
        task_cards = {}
        tpx.wins = {}
        for i, w in ipairs(list) do
            if i > 12 then break end
            local c = card[tostring(w.screen) .. ":" .. tostring(w.wsn)] or 9
            keys[i] = "s" .. tostring(w.slot)
            rows[i] = { title = w.title, ws = tostring(w.wsn), wsn = c, active = w.active, icon = apps_by_class[w.app:lower()] or w.app:lower() }
            task_addrs[i] = w
            tpx.wins[i] = { app = w.app, title = w.title, asp = w.asp }
            if w.active and c <= 8 then act = c end
            if not task_cards[c] then task_cards[c] = i end
        end
        local sig = {}
        for i, r in ipairs(rows) do sig[i] = r.title .. "|" .. r.ws .. "|" .. r.wsn .. "|" .. tostring(r.active) .. "|" .. tostring(r.icon) end
        local joined = table.concat(sig, "\n") .. "|" .. table.concat(labels, ",")
        if joined ~= last_task_sig then
            last_task_sig = joined
            task_ws_counts(rows, keys, labels, act)
            model.tasks = rows
        end
        tpx.sync()
    end
    local first = {}
    for i = 0, 15 do first[#first + 1] = "get win." .. i .. ".open" end
    for k = 0, 4 do first[#first + 1] = "get monname." .. k end
    say_many("wm", first, function(r)
        if not r then return end
        monnames = {}
        for k = 0, 4 do monnames[k] = tostring(r[17 + k] or ""):gsub("%s+$", ""):gsub("^%?.*", "") end
        local open, cmds = {}, {}
        for i = 0, 15 do
            if (r[i + 1] or ""):match("true") then
                open[#open + 1] = i
                for _, f in ipairs({ "title", "app", "workspace", "focused", "screen", "width", "height" }) do cmds[#cmds + 1] = "get win." .. i .. "." .. f end
            end
        end
        if #open == 0 then return finish({}) end
        say_many("wm", cmds, function(d)
            if not d then return end
            local slots = {}
            for n, i in ipairs(open) do
                local base = (n - 1) * 7
                local w = { slot = i, title = (d[base + 1] or ""):gsub("%s+$", ""), app = (d[base + 2] or ""):gsub("%s+$", "") }
                w.wsn = tonumber(d[base + 3]) or 0
                w.active = (d[base + 4] or ""):match("true") ~= nil
                w.screen = tonumber(d[base + 5]) or 0
                w.asp = (tonumber(d[base + 6]) or 0) / math.max(1, tonumber(d[base + 7]) or 0)
                if w.title == "" then w.title = w.app ~= "" and w.app or "Window" end
                slots[i] = w
            end
            finish(slots)
        end)
    end)
end

local function refresh_tasks()
    if not on_hyprland and not on_niri then return refresh_tasks_wm() end
    run("hyprctl", { "clients" }, function(out, code)
        if code ~= 0 then return end
        local list = {}
        local pc = parse_clients(out)
        for _, w in ipairs(pc) do
            if w.mapped == "1" then list[#list + 1] = w end
        end
        -- The one with the keyboard first, then by workspace, then by title.
        table.sort(list, function(a, b)
            local aa, ab = a.focusHistoryID == "0", b.focusHistoryID == "0"
            if aa ~= ab then return aa end
            local wa = tonumber((a.workspace or ""):match("^(-?%d+)")) or 0
            local wb = tonumber((b.workspace or ""):match("^(-?%d+)")) or 0
            if wa ~= wb then return wa < wb end
            return (a.title or ""):lower() < (b.title or ""):lower()
        end)
        local rows, keys = {}, {}
        task_addrs = {}
        tpx.wins = {}
        for i, w in ipairs(list) do
            if i > 12 then break end
            keys[i] = w.addr
            tpx.wins[i] = { app = w.class or "", title = w.title or "", asp = (function() local a, b = (w.size or ""):match("(%d+),%s*(%d+)"); return (tonumber(a) or 0) / math.max(1, tonumber(b) or 0) end)() }
            local class = (w.class or ""):lower()
            local title = w.title
            if title == nil or title == "" then title = (w.class ~= nil and w.class ~= "") and w.class or "Window" end
            rows[i] = {
                title = title,
                ws = (w.workspace or ""):match("%((.-)%)") or "",
                wsn = (function() local n = tonumber((w.workspace or ""):match("%((.-)%)") or "") or 0; return (n >= 1 and n <= 8) and n or 9 end)(),
                active = w.focusHistoryID == "0",
                icon = apps_by_class[class] or class,
            }
            task_addrs[i] = w.addr
        end
        -- Only hand the scene a new list when something in it changed: rewriting an identical one
        -- every second restarts the rows' layout for nothing.
        local sig = {}
        for i, r in ipairs(rows) do sig[i] = r.title .. "|" .. r.ws .. "|" .. tostring(r.active) .. "|" .. tostring(r.icon) end
        local joined = table.concat(sig, "\n")
        if joined ~= last_task_sig then
            last_task_sig = joined
            task_ws_counts(rows, keys)
            model.tasks = rows
        end
        tpx.sync()
    end)
end

-- Hyprland says `urgent>>ADDRESS` on its event socket when a window asks for attention. If it is on a workspace that is out of view, that
-- workspace's dot warms until it is visited (see the workspaces watch at the top).
function window_urgent(addr)
    run("hyprctl", { "clients" }, function(out, code)
        if code ~= 0 then return end
        for _, w in ipairs(parse_clients(out)) do
            if w.addr == addr then
                local n = tonumber((w.workspace or ""):match("^(-?%d+)"))
                if n and n >= 1 and n <= 10 and n ~= tonumber(fact["ws.active"]) then
                    ws_urgent[n] = true
                    fact["ws." .. n .. ".urgent"] = true
                end
                return
            end
        end
    end)
end
-- Which mark a special workspace gets on the bar: 1 for `special:music`, 2 for `special:private`, 0 for the rest (the sparkle).
local function special_kind(name)
    local n = name:gsub("^special:", "")
    if n == "music" then return 1 elseif n == "private" then return 2 end
    return 0
end
local sc_active, sc_gen = 0, 0                       -- screencasts running now, and a counter that tells a later event from the one a timer was set for
function watch_urgent()
    run("printenv", { "XDG_RUNTIME_DIR" }, function(rt)
        run("printenv", { "HYPRLAND_INSTANCE_SIGNATURE" }, function(sig)
            rt, sig = (rt or ""):gsub("%s+$", ""), (sig or ""):gsub("%s+$", "")
            if rt == "" or sig == "" then return end
            spawn("socat", { "-u", "UNIX-CONNECT:" .. rt .. "/hypr/" .. sig .. "/.socket2.sock", "-" }, function(line)
                -- what can change whether the focused window is fullscreen (Do Not Disturb's "while fullscreen")
                if line:match("^configreloaded>>") and game_fx.hg_check then game_fx.hg_check() end      -- hyprglass loaded or unloaded
                -- A reload of Hyprland's config (any file of ours written to its folder, such as the Gaps slider's vitreus_hypr.lua) drops what was sent live: the workspace rules
                -- that carry the bar's and the docks' room. Send them again (only the command: writing the files again would reload it once more).
                if line:match("^configreloaded>>") and iris_fx and iris_fx.resend_gaps then iris_fx.resend_gaps() end
                if line:match("^activelayout>>") and LOCKKEYS and LOCKKEYS.layout then LOCKKEYS.layout() end           -- the keyboard layout changed (logic/lockkeys.luau)
                if line:match("^fullscreen>>") or line:match("^activewindowv2>>") or line:match("^workspacev2>>") or line:match("^closewindow>>") then DQ.poke() end
                -- A special workspace (the scratchpads) shown or put away: `activespecial>>special:magic,<name>`, with no name when it is put away.
                local spn = line:match("^activespecial>>([^,]*),")
                if spn then
                    fact["ws.special"] = spn ~= ""
                    fact["ws.spk"] = special_kind(spn)
                end
                local addr = line:match("^urgent>>(%x+)")
                if addr then window_urgent(addr) end
                -- the screen being shared or recorded through the portal (logic/privacy.luau has the rest of the privacy lights)
                -- (Hyprland also says it for a photo of a patch of screen, "region": that is what the glass of this shell and any
                -- screenshot tool take all the time, so only a whole monitor or window counts as sharing.)
                -- A capture only counts as sharing once it has lasted 1.5 s: the overview's window thumbnails (and anything else that grabs a window
                -- for a moment) start and stop within a blink and are not sharing, while a call or a recording goes on far longer. Several clients may
                -- capture at once, each with its own start (1) and stop (0), so they are counted; the light goes out the moment none is left.
                local sc, what = line:match("^screencast>>(%d),(%a+)")
                if sc and what ~= "region" then
                    if sc == "1" then sc_active = sc_active + 1 else sc_active = math.max(0, sc_active - 1) end
                    sc_gen = sc_gen + 1
                    local gen = sc_gen
                    if sc_active > 0 then
                        -- The pictures of windows that this shell asks pleamar for itself (the overview's, THUMB_UNTIL) are captures too, and
                        -- last longer than that wait: they are not sharing. While one is expected the light waits, and goes on only if the
                        -- capture is still there after it.
                        local function light()
                            if gen ~= sc_gen or sc_active <= 0 then return end
                            if os.time() <= (THUMB_UNTIL or 0) then return after(1000, light) end
                            fact.priv_scr = true
                            text.priv_scr_who = tr("Your screen is being shared")
                        end
                        after(1500, light)
                    else
                        fact.priv_scr = false
                        text.priv_scr_who = ""
                    end
                end
            end, function()
                -- (the stream ended: a screencast's stop could be in what was missed, and the light stayed on after every later share was over)
                sc_active, sc_gen = 0, sc_gen + 1
                fact.priv_scr = false
                text.priv_scr_who = ""
                after(3000, watch_urgent)
            end)
        end)
    end)
end
-- The desktop's own scenes (the stickers, which live under the windows) are programs of their own. They are not in the autostart file: this starts whichever of them is
-- not running, once, a few seconds after the shell does. (The clock, the system monitor and the wallpaper's layer, wptrans/, which also hears the right press on the
-- wallpaper, are started by the autostart file.) The desktop editor is not among them: the right press starts it (wptrans.luau) and it leaves once it has been closed a while. Nor are
-- the calendar and the reminders unless one of them is on (desktopcards.json, in that scene's own data folder): the editor's tiles start them, and they leave when both are off.
-- (the privacy light's words are written when a share starts; a language change rewrites them from the fact)
table.insert(lang_hooks, function() if fact.priv_scr then text.priv_scr_who = tr("Your screen is being shared") end end)
after(4000, function()
    if not on_hyprland then return end
    local function keep(dir, file)
        run("pgrep", { "-f", dir .. "/" .. file .. ".plm" }, function(_, code)
            if code ~= 0 then
                exec_on_desktop('vitreus-keep "${XDG_CONFIG_HOME:-$HOME/.config}/pleamar/shells/vitreus/' .. dir .. '/' .. file .. '.plm"')
            end
        end)
    end
    -- (The right press on the wallpaper was a scene of its own, desktopmenu_hypr.plm, until wptrans took it over: one left from before is stopped.)
    scene_stop("desktopmenu/desktopmenu_hypr.plm")
    -- (the data folder by hand: `with_dirs` is a local made further down)
    run("printenv", { "XDG_DATA_HOME" }, function(xdg)
        run("printenv", { "HOME" }, function(home)
            xdg, home = (xdg or ""):match("^%s*(.-)%s*$"), (home or ""):match("^%s*(.-)%s*$")
            local base = xdg ~= "" and xdg or (home .. "/.local/share")
            -- The stickers: only when there is one (a new one starts the scene, see `new_sticker`), or when the file is not there yet (an older
            -- install's notes are carried over from desktopnotes-items.json by the scene itself; with none, it leaves again).
            run("cat", { base .. "/pleamar/desktopnotes/desktopnotes-stickers.json" }, function(out, code)
                if code ~= 0 or (out and out:match('"slot"')) then keep("desktopnotes", "desktopnotes") end
            end)
            run("cat", { base .. "/pleamar/desktopcards/desktopcards.json" }, function(out, code)
                if code ~= 0 or not out then return end         -- (no file: never started, and both cards start off)
                for _, c in ipairs({ "cal", "rem" }) do
                    if out:match('"' .. c .. '"%s*:%s*{[^}]-"shown"%s*:%s*true') then keep("desktopcards", "desktopcards") return end
                end
            end)
        end)
    end)
end)
after(2000, function()
    if not on_hyprland then return end
    watch_urgent()
    -- One may already be in view when the shell starts.
    hypr_monitors(0, function(out)
        local sn = out and out:match('"specialWorkspace":%s*{[^}]*"name":%s*"(special:[^"]*)"')
        if sn then fact["ws.special"] = true; fact["ws.spk"] = special_kind(sn) end
    end)
end)

sys.watch("apps", function(list)
    apps_by_class = {}
    for _, a in ipairs(list) do
        for _, k in ipairs({ a.name, a.wmclass, a.id }) do
            if k and k ~= "" then apps_by_class[k:lower()] = a.icon end
        end
    end
    NI.apps, NI.applist = apps_by_class, list
    if NI.render then NI.render() end
end)
on("fact:tasks_watch", function(v)
    watching = v == 1 or v == true
    tpx.set(watching)
    if watching then refresh_tasks() end
    cava_want()
end)
on("fact:bar_anchor", function() cava_want() end)
-- The Desk's Home has a player with the spectrum: the scene says when the Desk comes out, changes tool or goes (its own events, so a Desk opened
-- by the logic is heard too).
on("desk_shown", function() cava_want() end)
on("desk_gone", function() cava_want() end)
on("fact:fw_on", function() cava_want() end)
on("fact:dash_open", function() cava_want() end)
every(1000, function() if watching then refresh_tasks() end end)
-- This Hyprland takes its dispatchers in Lua. `close` has no way to name a window that is not the
-- focused one (a selector it does not understand is ignored, and the focused window closes), so a
-- row's close button first focuses that window, checks it really has the focus, and only then closes.
local function focus_window(addr, then_fn)
    run("hyprctl", { "dispatch", 'hl.dsp.focus({ window = "address:0x' .. addr .. '" })' }, then_fn or function() end)
end
function wm_say(line, fn) run("pleamar", { "--say", "wm", line }, fn or function() end) end
function emit_task_focus(i)
    local addr = task_addrs[i + 1]
    if type(addr) == "table" then
        -- the focus first: that makes its monitor the one a workspace change goes to (each monitor has its own), then its workspace, then it again
        wm_say("emit focus_slot " .. addr.slot, function()
            after(80, function() wm_say("emit workspace " .. addr.wsn)
                after(150, function() wm_say("emit focus_slot " .. addr.slot, function() after(300, refresh_tasks) end) end) end)
        end)
    elseif addr then focus_window(addr) end
end
on("task_focus", emit_task_focus)
-- A card in the Apps tab: under pleamar-wm, a workspace on one monitor, reached through its first window; elsewhere the workspace k.
on("wcard", function(k)
    k = tonumber(k) or 0
    if fact.tw_map and task_cards and task_cards[k] then return emit_task_focus(task_cards[k] - 1) end
    goto_workspace(k)
end)
on("task_close", function(i)
    local addr = task_addrs[i + 1]
    if type(addr) == "table" then wm_say("emit close_slot " .. addr.slot, function() after(400, refresh_tasks) end) return end
    if not addr then return end
    focus_window(addr, function()
        after(250, function()
            run("hyprctl", { "activewindow" }, function(out)
                if out and out:match("^Window (%x+)") == addr then
                    run("hyprctl", { "dispatch", "hl.dsp.window.close()" }, function() after(250, refresh_tasks) end)
                end
            end)
        end)
    end)
end)

-- ── The volume and notification drawer ───────────────────────────────────────────────────
-- Two transient panels share one drawer under the bar. Neither may take a panel the user opened:
-- the volume shows only when nothing is open, and a notification waits its turn (in a queue) until
-- nothing but another of these is. `cur_panel` follows the scene's `panel`.
local cur_panel = "none"
local osd_gen = 0            -- bumped every time the drawer is shown, so an old timer cannot close a new one
local nt_now = nil           -- the notification on screen: { id, keys }
local nt_queue = {}
local nt_seen = {}
local nt_first = true
local nt_boot = os.time()   -- the notifications that turn up in the first seconds are the backlog from before login: never announced
-- The drawer's own state ("volume", "notif" or "none", in `nt_queue.osd`), mirrored into the scene's `osd_on`. It is not a value of `panel`,
-- so it shows beside Settings, the search, the desk... and never takes the place of a panel the user opened. (Kept on `nt_queue`, not in
-- locals of their own: a chunk may only have 200 of those, and this file is at the limit.)
nt_queue.osd = "none"
fact.osd_on = false         -- a reload of the logic leaves the scene's drawer out with nothing in it to close it: start from shut
function nt_queue.set_osd(name)
    nt_queue.osd = name
    fact.osd_on = name ~= "none"
end

-- The scene tells the logic when `panel` changes from its side, not when the logic changes it, so
-- every write from here also updates the local copy.
local function set_panel(name)
    cur_panel = name
    nt_queue.want = name     -- what was asked for: the scene closes an open panel before opening another (it goes through "none"), see below
    fact.panel = name
end

local function hide_osd(kind)
    if nt_queue.osd == (kind == "vol" and "volume" or "notif") then nt_queue.set_osd("none") end
end

-- What Settings was left on: the page always, and — for the long Umbriel page — the place inside it, but only for a while: 15 minutes since it
-- was last seen. Reopening the panel inside that window lands where you were (a setting tested and reverted without hunting for the row again);
-- after it, the page opens at its top, as every page always did. The page is kept in `settings.json` beside the rest and read once as the
-- logic loads. A page this session does not have any more — `pg_wm` off Pleamar-WM and Umbriel, `pg_hypr` off Hyprland and niri, `pg_keys`
-- on Umbriel — is left as it was: the default one stays.
do
    local PAGES = { pg_wall = true, pg_glass = true, pg_disp = true, pg_bar = true, pg_ws = true, pg_night = true, pg_hypr = true,
                    pg_about = true, pg_sys = true, pg_nt = true, pg_lock = true, pg_wm = true, pg_vpn = true, pg_clock = true,
                    pg_theme = true, pg_keys = true, pg_addons = true, pg_idle = true, pg_greeter = true, pg_style = true }
    local HOLD = 900                                    -- seconds the Umbriel page keeps its place (15 minutes)
    local left, umb, at = nil, 0, 0
    local ok, saved = pcall(sys.ask, "files.read", "settings.json", "json")
    if ok and type(saved) == "table" then
        if PAGES[tostring(saved.page)] then left = tostring(saved.page) end
        if type(saved.at) == "number" then at = saved.at end
        if type(saved.scroll) == "table" and type(saved.scroll.umb) == "number" then umb = saved.scroll.umb end
    end
    if umb > 0 and os.time() - at <= HOLD then fact.umb_scroll_to = umb end
    if left then
        after(1500, function()                   -- once the session knows its compositor (`wm_umb`, `wm_pwm`, `wm_hypr` are asked of it)
            if fact.panel == "settings" then return end
            local wm = fact.wm_umb == true or fact.wm_pwm == true
            if (left == "pg_wm" and not wm) or (left == "pg_hypr" and not (fact.wm_hypr == true or fact.wm_niri == true)) or (left == "pg_keys" and fact.wm_umb == true) then return end
            fact.set_page = left
        end)
    end
    local kept = nil
    local function keep_settings()
        local page = tostring(fact.set_page)
        if not PAGES[page] then return end
        if fact.panel == "settings" and page == "pg_wm" then
            if os.time() - at > HOLD then fact.umb_scroll_to = 0 end   -- the visit that left it there is old: this one starts at the top
            at = os.time()                               -- seen now: the hold counts from the last time it was in front of one
        end
        local stamp = page .. "|" .. tostring(fact.umb_scroll_to) .. "|" .. tostring(at)
        if stamp == kept then return end
        kept = stamp
        pcall(sys.call, "files.write", "settings.json", { page = page, at = at, scroll = { umb = fact.umb_scroll_to } })
    end
    on("fact:ui_gen", keep_settings)
    --  The page is scrolled while it is open, and `ui_gen` does not move for that: it is written when the panel goes (the last `ui_gen` of the
    --  visit) and every few seconds while it is, so a shell that stops mid-page still remembers it.
    every(4000, function() if tostring(fact.panel) == "settings" then keep_settings() end end)
end

-- Volume and brightness: whenever one changes, its row comes out in the volume drawer for two seconds (each on its own timer; with both, the drawer
-- holds both, one above the other). The drawer goes back once neither is out. The brightness has no row while the controls are open: their slider shows it.
local lvl_gen = { v = 0, b = 0, m = 0 }
local function show_level(row)
    if nt_queue.osd == "notif" and nt_now and nt_now.n then
        -- The level comes first: the notification on screen goes back to the front of the queue and shows again once the level has gone.
        if nt_now.n._d then nt_now.n._d.sound = false end   -- (it has already chimed: it does not chime again when it comes back)
        table.insert(nt_queue, 1, nt_now.n)
        nt_now = nil
    end
    osd_gen = osd_gen + 1
    lvl_gen[row] = lvl_gen[row] + 1
    local gen = lvl_gen[row]
    nt_queue.hold = true            -- no notification is shown while a level is (see `pump`)
    fact["osd_" .. row] = true
    fact.osd_kind = "vol"
    nt_queue.set_osd("volume")
    after(2000, function()
        if gen ~= lvl_gen[row] then return end
        for _, other in ipairs({ "v", "b", "m" }) do
            if other ~= row and fact["osd_" .. other] then
                fact["osd_" .. row] = false                 -- another is still out: this row goes and the drawer shrinks to the rest
                return
            end
        end
        hide_osd("vol")
        nt_queue.hold = false
        if nt_queue.pump then nt_queue.pump() end           -- `pump` is declared further down
        -- the row stays drawn while the drawer folds away, and goes once it is in
        after(450, function() if gen == lvl_gen[row] then fact["osd_" .. row] = false end end)
    end)
end
-- The microphone has no row of its own any more (the user did not want a banner for it, 2026-10-15): its state shows on the mic buttons.
on("mic_toggle", function() sys.call("audio.input_mute") end)
local last_vol, last_mute = nil, nil
sys.watch("audio", function(a)
    local vol = math.floor((a.volume or 0) * 100 + 0.5)
    local mute = a.muted and true or false
    local changed = last_vol ~= nil and (vol ~= last_vol or mute ~= last_mute)
    last_vol, last_mute = vol, mute
    if changed then show_level("v") end
end)
local last_bright = nil
sys.watch("brightness", function(b)
    if not b or not b.present then return end
    local lv = math.floor((b.level or 0) * 100 + 0.5)
    local changed = last_bright ~= nil and lv ~= last_bright
    last_bright = lv
    fact.bright_now = b.level or 0
    if changed and fact.panel ~= "controls" then show_level("b") end
end)
-- A brightness key says the new level itself, at once (hypr_vitreus.lua): the row follows the key, and the service's later look finds nothing new.
on("bright_key", function(f)
    if type(f) ~= "number" then return end
    fact.bright_now = math.max(0, math.min(1, f))
    last_bright = math.floor(fact.bright_now * 100 + 0.5)
    if fact.panel ~= "controls" then show_level("b") end
end)

-- Notifications: Vitreus is the notification server now, so this is where they arrive.
-- (plain text as the service gives it: it has removed the markup and read the entities, `&apos;` too; a second pass here lost text, see `nt_strip`)
local function strip(s)
    return s or ""
end

-- (all of it in one scope, exposing three names: a Lua chunk may only have 200 local variables, and this file is long)
do
-- ── Notification rules and sounds ──────────────────────────────────────────────────────────────────────────────
-- ONE place decides what happens to an arriving notification (`decide`): is it recorded in
-- the history, is it shown, does it make a sound, how long does it stay. A rule belongs to an app (its name, lower-cased: the
-- notification service does not say more than that), and only what differs from the defaults is kept. The rules, the apps that have
-- spoken (so the list of them does not depend on a history that is cleared) and the global switches are in `notification-rules.json`.
--
--   mute    no popup (still in the history)        silent   no sound           bypass   shows even in Do Not Disturb
--   hide    not even in the history                sound    one of the sounds below (0: the default one)
--   timeout 0 the usual, else milliseconds, -1 until dismissed         urgency  0 as sent, 1 low, 2 normal, 3 critical
local NT_SOUNDS = {
    { "message-new-instant", "Message" }, { "message", "Soft" }, { "bell", "Bell" }, { "dialog-information", "Info" },
    { "complete", "Done" }, { "device-added", "Device" }, { "alarm-clock-elapsed", "Alarm" }, { "dialog-warning", "Warning" },
}
local NT_SOUND_DIR = "/usr/share/sounds/freedesktop/stereo/"
local NT_TIMEOUTS = { 0, 4000, 8000, 15000, -1 }
local nt_rules = {}                          -- key -> { mute, silent, bypass, hide, sound, timeout, urgency } (sparse)
local nt_apps = {}                           -- key -> { label, count }
local nt_glob = { sounds = true, sound = 1, allow_critical = true }
local nt_sel = nil                           -- the app whose rules are open in Settings
local nt_dirty = false
local nt_list = {}                           -- the apps as Settings lists them (sorted), by position
local nt_sync_ui                             -- (defined below: `decide` needs it before it exists)

local RULE_DEFAULTS = { mute = false, silent = false, bypass = false, hide = false, sound = 0, timeout = 0, urgency = 0 }
local function nt_key(app) return ((app or ""):gsub("^%s+", ""):gsub("%s+$", "")):lower() end
local function rule_for(key)
    local r, stored = {}, nt_rules[key] or {}
    for k, v in pairs(RULE_DEFAULTS) do if stored[k] ~= nil then r[k] = stored[k] else r[k] = v end end
    return r
end
local function nt_save()
    nt_dirty = false
    pcall(sys.call, "files.write", "notification-rules.json", { rules = nt_rules, apps = nt_apps, global = nt_glob })
end
local function nt_play(idx)
    local snd = NT_SOUNDS[idx] or NT_SOUNDS[1]
    -- (`timeout`: with PipeWire up but nothing to route it, pw-play waits for ever, and every chime left one more of them behind)
    run("timeout", { "15", "pw-play", "--volume=0.7", NT_SOUND_DIR .. snd[1] .. ".oga" }, function() end)
end

-- What becomes of this one: recorded, shown, heard, and for how long.
local function decide(n)
    local who = NI.app_name(n)                     -- (Ghostty and other GLib apps send no name: their .desktop file says who they are)
    local key = nt_key(who ~= "System" and who or "system")
    local a = nt_apps[key]
    if not a then a = { label = who, count = 0 }; nt_apps[key] = a end
    a.count = a.count + 1
    if not nt_dirty then nt_dirty = true; after(4000, function() if nt_dirty then nt_save() end end) end
    nt_sync_ui()                                   -- the list in Settings follows what has been heard

    local r = rule_for(key)
    local u = tostring(n.urgency)
    local sent = (u == "critical" or u == "2") and 3 or ((u == "low" or u == "0") and 1 or 2)
    local eff = r.urgency > 0 and r.urgency or sent
    local critical = eff == 3
    local d = { key = key, record = true, show = true, sound = false, critical = critical, timeout = 4000, sound_idx = 1 }
    if r.hide then d.record = false; d.show = false; return d end
    if r.mute then d.show = false; return d end
    if dnd and not r.bypass and not (critical and nt_glob.allow_critical) then d.show = false; return d end
    d.sound = nt_glob.sounds and not r.silent
    d.sound_idx = r.sound > 0 and r.sound or nt_glob.sound
    if r.timeout == -1 then d.timeout = 0
    elseif r.timeout > 0 then d.timeout = r.timeout
    elseif critical then d.timeout = 0
    else d.timeout = (n.actions ~= nil and #n.actions > 0) and 8000 or 4000 end
    return d
end

-- A plain account of what would happen to an ordinary notification from this app right now, for Settings.
local function nt_explain(key)
    local r = rule_for(key)
    local lines = {}
    if r.hide then lines[#lines + 1] = tr("Hidden: no popup, no sound, not in the history.")
    elseif r.mute then lines[#lines + 1] = tr("Muted: kept in the history only.")
    elseif dnd and not r.bypass then lines[#lines + 1] = tr("Held back by Do Not Disturb: kept in the history only.")
    else
        local quiet = r.silent or not nt_glob.sounds
        lines[#lines + 1] = quiet and tr("Shown, without sound.")
            or require("logic/i18n")()("Shown, with {sound}.", { sound = NT_SOUNDS[r.sound > 0 and r.sound or nt_glob.sound][2] })
    end
    if r.urgency > 0 then lines[#lines + 1] = require("logic/i18n")()("Urgency is always {level}.", { level = tr(({ "low", "normal", "critical" })[r.urgency]) }) end
    if r.timeout == -1 then lines[#lines + 1] = tr("Stays until you dismiss it.")
    elseif r.timeout > 0 then lines[#lines + 1] = require("logic/i18n")()("Stays {n} seconds.", { n = r.timeout // 1000 }) end
    if r.bypass then lines[#lines + 1] = tr("Ignores Do Not Disturb.") end
    if not nt_rules[key] then lines[#lines + 1] = tr("No rule of its own: the shell's defaults.") end
    return table.concat(lines, " ")
end

-- The facts and models Settings reads.
nt_sync_ui = function()
    fact.ntg_sounds = nt_glob.sounds
    fact.ntg_crit = nt_glob.allow_critical
    fact.ntg_snd = nt_glob.sound - 1
    local list = {}
    for k, a in pairs(nt_apps) do list[#list + 1] = { key = k, label = a.label, count = a.count } end
    table.sort(list, function(x, y) if x.count ~= y.count then return x.count > y.count end return x.label:lower() < y.label:lower() end)
    local rows = {}
    local sel_idx = -1
    for i, e in ipairs(list) do
        if i > 14 then break end
        rows[i] = { name = e.label, info = e.count == 1 and tr("1 notification") or require("logic/i18n")()("{n} notifications", { n = e.count }), rule = nt_rules[e.key] ~= nil }
        if e.key == nt_sel then sel_idx = i - 1 end
    end
    model.nta_apps = rows
    fact.nta_sel = sel_idx
    fact.nta_count = #rows
    nt_list = list
    if nt_sel and sel_idx >= 0 then
        local r = rule_for(nt_sel)
        fact.nta_mute, fact.nta_silent, fact.nta_bypass, fact.nta_hide = r.mute, r.silent, r.bypass, r.hide
        fact.nta_urg = r.urgency
        local ti = 0
        for i, v in ipairs(NT_TIMEOUTS) do if v == r.timeout then ti = i - 1 end end
        fact.nta_to = ti
        fact.nta_snd = r.sound
        text.nta_name = nt_apps[nt_sel] and nt_apps[nt_sel].label or nt_sel
        text.nta_explain = nt_explain(nt_sel)
        fact.nta_has_rule = nt_rules[nt_sel] ~= nil
    end
end
-- (the rules page's words are written once per change; the language change re-runs them through here)
table.insert(lang_hooks, nt_sync_ui)

-- Settings > Notifications: what the page presses comes back here.
do
    local ok, saved = pcall(sys.ask, "files.read", "notification-rules.json", "json")
    if ok and type(saved) == "table" then
        if type(saved.rules) == "table" then nt_rules = saved.rules end
        if type(saved.apps) == "table" then nt_apps = saved.apps end
        if type(saved.global) == "table" then for k, v in pairs(saved.global) do nt_glob[k] = v end end
    end
    if type(nt_glob.sound) ~= "number" or not NT_SOUNDS[nt_glob.sound] then nt_glob.sound = 1 end
    nt_sync_ui()
end
local function rule_set(field, value)
    if not nt_sel then return end
    local r = nt_rules[nt_sel] or {}
    if value == RULE_DEFAULTS[field] then r[field] = nil else r[field] = value end
    if next(r) == nil then nt_rules[nt_sel] = nil else nt_rules[nt_sel] = r end
    nt_save()
    nt_sync_ui()
end
on("nta_pick", function(i)
    i = math.floor(i + 0.5)
    local e = nt_list[i + 1]
    if not e then return end
    nt_sel = (nt_sel == e.key) and nil or e.key
    nt_sync_ui()
end)
on("nta_flag", function(k)
    k = math.floor(k + 0.5)
    local f = ({ "mute", "silent", "bypass", "hide" })[k + 1]
    if f and nt_sel then rule_set(f, not rule_for(nt_sel)[f]) end
end)
on("nta_urgency", function(v) rule_set("urgency", math.floor(v + 0.5)) end)
on("nta_timeout", function(v) rule_set("timeout", NT_TIMEOUTS[math.floor(v + 0.5) + 1] or 0) end)
on("nta_sound", function(v)
    v = math.floor(v + 0.5)
    rule_set("sound", v)
    if v > 0 then nt_play(v) end
end)
on("nta_reset", function()
    if nt_sel and nt_rules[nt_sel] then nt_rules[nt_sel] = nil; nt_save(); nt_sync_ui() end
end)
on("ntg_flag", function(k)
    k = math.floor(k + 0.5)
    if k == 0 then nt_glob.sounds = not nt_glob.sounds else nt_glob.allow_critical = not nt_glob.allow_critical end
    nt_save()
    nt_sync_ui()
end)
on("ntg_sound", function(v)
    v = math.floor(v + 0.5) + 1
    if NT_SOUNDS[v] then nt_glob.sound = v; nt_save(); nt_sync_ui(); nt_play(v) end
end)
on("nt_test", function()
    run("notify-send", { "-a", "Vitreus", tr("Notification test"), tr("This is how a notification looks and sounds with the rules as they are.") }, function() end)
end)

NTR.decide, NTR.play, NTR.sync = decide, nt_play, nt_sync_ui
end

local function finish_notification()
    if nt_now then
        -- (one kept in the history stays with pleamar, so the inbox can still press its buttons: it is closed when it leaves the history)
        local d = nt_now.n and nt_now.n._d
        if not (d and d.record) then pcall(sys.call, "notifications.dismiss", nt_now.id) end
        nt_now = nil
    end
    hide_osd("note")
end

local pump
local function show_notification(n)
    local d = n._d or { critical = tostring(n.urgency) == "critical" or tostring(n.urgency) == "2", sound = false, timeout = nil }
    local critical = d.critical
    if d.sound then NTR.play(d.sound_idx) end
    local keys, rows = {}, {}
    for _, a in ipairs(n.actions or {}) do
        if a.key ~= "default" and a.label and a.label ~= "" and #rows < 3 then
            rows[#rows + 1] = { label = a.label }
            keys[#keys + 1] = a.key
        end
    end
    local icon = (n.image ~= nil and n.image ~= "") and n.image or (n.icon or "")
    if icon == "" then icon = NI.app_icon({ app = n.app, desktop = n.desktop }, true) end     -- the app's own icon, from its .desktop entry (else the pencil bell)
    local body = strip(n.body)
    nt_now = { id = n.id, keys = keys, n = n }
    text.nt_app = NI.app_name(n):upper()
    text.nt_title = strip((n.title ~= nil and n.title ~= "") and n.title or "Notification")
    text.nt_body = body
    text.nt_iconpath = icon
    fact.nt_icon_on = icon ~= ""
    fact.nt_body_on = body ~= ""
    fact.nt_urgent = critical
    model.nt_acts = rows
    osd_gen = osd_gen + 1
    local gen = osd_gen
    fact.osd_kind = "note"
    nt_queue.set_osd("notif")
    emit("ntnew")
    -- How long it stays is decided with the rest (`decide`): a critical one until it is dismissed, one with buttons longer, and
    -- an app's own rule over both. 0 is "until it is dismissed".
    local stay = d.timeout or (critical and 0 or (#rows > 0 and 8000 or 4000))
    if stay > 0 then
        after(stay, function()
            if gen == osd_gen and nt_now and nt_now.id == n.id then
                finish_notification()
                after(400, pump)
            end
        end)
    end
end

pump = function()
    if nt_now or #nt_queue == 0 or nt_queue.hold then return end
    show_notification(table.remove(nt_queue, 1))
end
nt_queue.pump = pump

sys.watch("notifications", function(list)
    -- They stop expiring on their own (pleamar's six seconds), so the inbox can still press their buttons. Asked here, once the service runs:
    -- asked before `sys.watch` it failed quietly ("the notifications service is not running"), and every notification expired after six seconds.
    if not NI.kept then NI.kept = pcall(sys.call, "notifications.keep", true) end
    -- The newest come first. What was already there when Vitreus started is not announced.
    for i = #list, 1, -1 do
        local n = list[i]
        -- (a notification replaced in place keeps its id, so its new words were ignored: what it said is kept beside the id, and a change
        -- reaches the one on screen or the one waiting; it is not announced or recorded a second time)
        local sig = tostring(n.title) .. "\n" .. tostring(n.body)
        if nt_seen[n.id] and nt_seen[n.id] ~= sig then
            nt_seen[n.id] = sig
            if nt_now and nt_now.id == n.id then
                nt_now.n = n
                text.nt_title = strip((n.title ~= nil and n.title ~= "") and n.title or "Notification")
                text.nt_body = strip(n.body)
                fact.nt_body_on = text.nt_body ~= ""
            else
                for qi, q in ipairs(nt_queue) do if q.id == n.id then n._d = q._d; nt_queue[qi] = n end end
            end
        elseif not nt_seen[n.id] then
            nt_seen[n.id] = sig
            local crit = tostring(n.urgency) == "critical" or tostring(n.urgency) == "2"
            local kept = false
            if nt_first then
                -- (the logic reloaded under the same pleamar: one the inbox already has is still its app's, so it stays open, unannounced)
                for _, h in ipairs(nt_hist) do
                    if h.id == n.id and h.title == ((n.title ~= nil and n.title ~= "") and n.title or "Notification") then kept = true; break end
                end
            end
            if kept then
                -- nothing: it stays as it was
            elseif (nt_first or os.time() - nt_boot < 10) and not crit then
                pcall(sys.call, "notifications.dismiss", n.id)   -- already there at login (or replayed just after): not announced, and gone for good; only a critical one (the update notice) survives it
            else
                local d = NTR.decide(n)
                n._d = d
                if d.record then nt_add(n) end
                if d.show then
                    nt_queue[#nt_queue + 1] = n
                elseif not d.record then
                    pcall(sys.call, "notifications.dismiss", n.id)   -- muted or hidden: it never shows (one Do Not Disturb holds back is kept for the inbox)
                end
            end
        end
    end
    if nt_first then
        -- an id in the history that pleamar no longer holds belongs to an earlier pleamar: forgotten, so a new one with the same number is not taken for it
        local now = {}
        for _, n in ipairs(list) do now[n.id] = true end
        for _, h in ipairs(nt_hist) do if h.id and not now[h.id] then h.id = nil end end
    end
    nt_first = false
    -- which the inbox can still press: those pleamar still holds (an app that closes its own leaves only its words)
    local live, changed = {}, false
    for _, n in ipairs(list) do live[n.id] = true; if not NI.live[n.id] then changed = true end end
    for id in pairs(NI.live) do if not live[id] then changed = true end end
    NI.live = live
    if changed and NI.render then NI.render() end
    pump()
end)

on("nt_close", function()
    finish_notification()
    nt_queue.set_osd("none")   -- the cross always closes, even when the logic no longer knows what is on screen
    after(400, pump)
end)
on("nt_act", function(i)
    if nt_now and nt_now.keys[i + 1] then
        pcall(sys.call, "notifications.invoke", nt_now.id, nt_now.keys[i + 1])
        pcall(sys.call, "notifications.dismiss", nt_now.id)   -- answered: its app has what it wanted
        if NI.away[nt_now.keys[i + 1]] then               -- (Archive, Delete: out of the inbox as well)
            for _, h in ipairs(nt_hist) do if h.id == nt_now.id then NI.forget(h); break end end
        end
    end
    finish_notification()
    after(400, pump)
end)

-- Which panel is open, as the scene has it: a panel the user closes lets the next notification in.
on("fact:panel", function(v)
    -- The scene closes the panel that is open before it opens the one asked for, so on its way it says "none": that is not a panel being
    -- closed by the user, and the notification on screen must not count as seen because of it.
    if tostring(v) == "none" and nt_queue.want and nt_queue.want ~= "none" then return end
    nt_queue.want = nil
    cur_panel = v
    pump()
end)

-- The drawer closed from the scene (a press on the volume plate): a notification on screen counts as seen, and the next one may come.
on("fact:osd_on", function(v)
    if v == true or tostring(v) == "true" then return end
    nt_queue.osd = "none"
    if nt_now then
        -- (one kept in the history stays with pleamar, as in `finish_notification`: the inbox can still press its buttons)
        local d = nt_now.n and nt_now.n._d
        if not (d and d.record) then pcall(sys.call, "notifications.dismiss", nt_now.id) end
        nt_now = nil
    end
    pump()
end)

-- ── Iris: the palette from the wallpaper ─────────────────────────────────────────────────
-- Iris is run as `iris --json-only <wallpaper>` and its bg / surface / fg / dim / accent / red are used,
-- with a legibility floor on the text and a subtle / medium / bold push on the accent. The result
-- goes to the scene as facts (`pal_*`, three per colour), which `palette-live.plm` turns into its `let` colours with
-- `rgb(...)`; the lock screen, another program, still gets `palette.plm`. `iris.json` in Vitreus's data folder
-- holds the two settings: { enabled = true, intensity = "medium" | "subtle" | "bold" }.
local iris_cfg = { enabled = true, intensity = "bold", ground = "tinted", palette = nil, keep = true }       -- how far the wallpaper's accent is pushed (Subtle, Normal, Vivid: subtle, medium, bold here; Vivid unless chosen) and the ground it takes (Tinted, Plain)
local iris_last_wp = nil
local iris_last_text = nil
local iris_last_sig = nil

local function hex_to_rgb(h)
    return tonumber(h:sub(2, 3), 16) / 255, tonumber(h:sub(4, 5), 16) / 255, tonumber(h:sub(6, 7), 16) / 255
end
local function rgb_to_hex(r, g, b)
    local function byte(v) return math.floor(math.max(0, math.min(1, v)) * 255 + 0.5) end
    return string.format("#%02x%02x%02x", byte(r), byte(g), byte(b))
end
local function rgb_to_hsl(r, g, b)
    local mx, mn = math.max(r, g, b), math.min(r, g, b)
    local l = (mx + mn) / 2
    if mx == mn then return 0, 0, l end
    local d = mx - mn
    local s = l > 0.5 and d / (2 - mx - mn) or d / (mx + mn)
    local h
    if mx == r then h = (g - b) / d + (g < b and 6 or 0)
    elseif mx == g then h = (b - r) / d + 2
    else h = (r - g) / d + 4 end
    return h / 6, s, l
end
local function hsl_to_rgb(h, s, l)
    if s == 0 then return l, l, l end
    local q = l < 0.5 and l * (1 + s) or l + s - l * s
    local p = 2 * l - q
    local function chan(t)
        if t < 0 then t = t + 1 elseif t > 1 then t = t - 1 end
        if t < 1 / 6 then return p + (q - p) * 6 * t end
        if t < 1 / 2 then return q end
        if t < 2 / 3 then return p + (q - p) * (2 / 3 - t) * 6 end
        return p
    end
    return chan(h + 1 / 3), chan(h), chan(h - 1 / 3)
end
local function lin(v) return v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
local function luminance(hex)
    local r, g, b = hex_to_rgb(hex)
    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
end
local function contrast(a, b)
    local la, lb = luminance(a), luminance(b)
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05)
end
local function shade(hex, dl)                       -- the same colour, lighter (+) or darker (-)
    local h, s, l = rgb_to_hsl(hex_to_rgb(hex))
    return rgb_to_hex(hsl_to_rgb(h, s, math.max(0.03, math.min(0.97, l + dl))))
end
local function blend(a, b, t)                       -- a toward b
    local ar, ag, ab = hex_to_rgb(a)
    local br, bg, bb = hex_to_rgb(b)
    return rgb_to_hex(ar + (br - ar) * t, ag + (bg - ag) * t, ab + (bb - ab) * t)
end
-- Nudge a colour's lightness, in the direction it already leans, until it clears `min_ratio`
-- against the background: hue and saturation are kept, so Iris's choice survives.
-- `dir` (1 lighter, -1 darker) forces the way it moves; without it, away from the background's lightness.
local function ensure_contrast(hex, bg, min_ratio, dir)
    if contrast(hex, bg) >= min_ratio then return hex end
    local h, s, l = rgb_to_hsl(hex_to_rgb(hex))
    local _, _, bl = rgb_to_hsl(hex_to_rgb(bg))
    dir = dir or (l >= bl and 1 or -1)
    for _ = 1, 30 do
        l = math.max(0.03, math.min(0.97, l + dir * 0.03))
        local cand = rgb_to_hex(hsl_to_rgb(h, s, l))
        if contrast(cand, bg) >= min_ratio then return cand end
        if l <= 0.03 or l >= 0.97 then break end
    end
    return rgb_to_hex(hsl_to_rgb(h, s, dir > 0 and 0.97 or 0.03))
end
-- Iris has no vibrance knob; "subtle" and "bold" are a saturation (and mild lightness) push on
-- its accent, and "medium" leaves it as Iris gave it.
local function intensity_accent(hex, intensity)
    local h, s, l = rgb_to_hsl(hex_to_rgb(hex))
    if intensity == "subtle" then
        s = s * 0.45
        l = l + (0.55 - l) * 0.3
    elseif intensity == "bold" then
        s = math.min(1, s * 1.5)
        l = l + (l > 0.5 and 0.08 or -0.08)
    end
    l = math.max(0.15, math.min(0.85, l))
    return rgb_to_hex(hsl_to_rgb(h, s, l))
end

-- The ground the wallpaper gives, with its hue taken out: "Plain" on the Wallpaper page keeps the
-- wallpaper's lightness and a tenth of its colour, so a red one no longer paints the desktop red. It
-- is the ground only; the accent still comes from the wallpaper, as it is (Iris's own accent, not pushed).
local NEUTRAL_KEEP = 0.10
local function neutral_ground(hex)
    local h, s, l = rgb_to_hsl(hex_to_rgb(hex))
    return rgb_to_hex(hsl_to_rgb(h, s * NEUTRAL_KEEP, l))
end

-- Where the palette goes, and where Vitreus's data folder is, both resolved from the environment
-- (`$XDG_CONFIG_HOME` / `$XDG_DATA_HOME`, else under `$HOME`) the same way as cava's config.
local dirs = nil
local dirs_waiting = {}
local function with_dirs(fn)
    if dirs then return fn(dirs) end
    dirs_waiting[#dirs_waiting + 1] = fn
    if #dirs_waiting > 1 then return end
    local got = {}
    local function finish()
        if not (got.home and got.xdg_data ~= nil and got.xdg_conf ~= nil and got.xdg_cache ~= nil) then return end
        dirs = {
            home = got.home,
            cache = (got.xdg_cache ~= "" and got.xdg_cache or (got.home .. "/.cache")) .. "/pleamar/vitreus/wp",
            data = (got.xdg_data ~= "" and got.xdg_data or (got.home .. "/.local/share")) .. "/pleamar/vitreus",
            conf = (got.xdg_conf ~= "" and got.xdg_conf or (got.home .. "/.config")) .. "/pleamar/shells/vitreus",
        }
        for _, f in ipairs(dirs_waiting) do f(dirs) end
        dirs_waiting = {}
    end
    local function clean(o) return ((o or ""):gsub("%s+$", "")) end
    run("printenv", { "HOME" }, function(o) got.home = clean(o); finish() end)
    run("printenv", { "XDG_DATA_HOME" }, function(o) got.xdg_data = clean(o); finish() end)
    run("printenv", { "XDG_CONFIG_HOME" }, function(o) got.xdg_conf = clean(o); finish() end)
    run("printenv", { "XDG_CACHE_HOME" }, function(o) got.xdg_cache = clean(o); finish() end)
end

local function json_hex(json, key)
    return json:match('"' .. key .. '"%s*:%s*"(#%x%x%x%x%x%x)"')
end

-- Hyprland's window border follows the palette: the active border is the accent running to its lighter shade (as it did
-- under Synoptik), the inactive one a quiet shade of the background. It is sent to Hyprland at once (`hyprctl eval`) and kept in
-- vitreus_colors.lua, which hyprland.lua loads at its end (the installer adds the line, also to an older install) so it wins on the next start.
iris_fx = {}
function iris_fx.rgba(hex, alpha) return string.format('"rgba(%s%s)"', hex:sub(2), alpha) end
function iris_fx.border_code(pal)
    return string.format(
        "hl.config({ general = { col = { active_border = { colors = { %s, %s }, angle = 45 }, inactive_border = %s } } })",
        iris_fx.rgba(pal.mint, "ff"), iris_fx.rgba(pal.minthi, "ff"), iris_fx.rgba(pal.off, "aa"))
end

-- The palette's names, in the order `palette.plm` lists them. The scene's colours are three facts each (`pal_ink_r`, `_g`, `_b`…, read by
-- `palette-live.plm` as `rgb(...)`), so a new palette is a change of facts: nothing is written for the scene and it does not reload.
iris_fx.order = { "ink", "faint", "mint", "mintlo", "minthi", "onmint", "tint", "panel", "deep", "off", "alert" }
function iris_fx.set_facts(pal)
    for _, k in ipairs(iris_fx.order) do
        local r, g, b = hex_to_rgb(pal[k])
        fact["pal_" .. k .. "_r"], fact["pal_" .. k .. "_g"], fact["pal_" .. k .. "_b"] = r, g, b
    end
end
-- The last palette is kept in `palette.json` (the scene does not import it), so a start paints the colours it ended with from its first frame,
-- not the stock ones until Iris has answered.
do
    local ok, saved = pcall(sys.ask, "files.read", "palette.json", "json")
    if ok and type(saved) == "table" then
        local whole = true
        for _, k in ipairs(iris_fx.order) do
            if type(saved[k]) ~= "string" or not saved[k]:match("^#%x%x%x%x%x%x$") then whole = false end
        end
        if whole then
            iris_fx.set_facts(saved)
            iris_fx.saved = saved
        end
    end
end

-- The desktop clock takes the palette as facts too (a file import made it reload the scene on every theme change, a few seconds): one `--say` with all of them.
function iris_fx.push_pal(pal)
    pal = pal or iris_fx.last_pal or iris_fx.saved
    if not pal then return end
    local facts = {}
    for _, k in ipairs(iris_fx.order) do
        local r, g, b = hex_to_rgb(pal[k])
        facts[#facts + 1] = string.format("fact pal_%s_r %.4f", k, r)
        facts[#facts + 1] = string.format("fact pal_%s_g %.4f", k, g)
        facts[#facts + 1] = string.format("fact pal_%s_b %.4f", k, b)
    end
    -- (the desktop editor, desktopedit/, reads them the same way)
    local scenes = { "desktopclock", "desktopedit", "desktopcards" }
    for _, sk in ipairs(addon_scenes or {}) do scenes[#scenes + 1] = sk end
    if tour_fx and tour_fx.on then scenes[#scenes + 1] = "tour" end
    for _, scene in ipairs(scenes) do
        local args = { "--say", scene }
        for _, f in ipairs(facts) do args[#args + 1] = f end
        run("pleamar", args, function() end)
    end
end

-- The room the bar's frame takes round the screen (a framed bar: 76 px on its side, 24 on the others, which is what the windows keep out of; the Island on top: 56 px
-- along the top), told to the desktop scenes so that the grid their widgets sit on starts inside it and nothing can be put under the bar.
iris_fx.rooms = {
    left = { 24, 24, 24, 76 }, right = { 24, 76, 24, 24 }, top = { 76, 24, 24, 24 }, bottom = { 24, 24, 76, 24 },   -- top, right, bottom, left
    seg = { 59, 24, 24, 24 },                                                                                         -- the top frame in pieces: thin, with room at the top for the pieces only
}
function iris_fx.push_room()
    local r = { 0, 0, 0, 0 }
    if fact.bar_frame == true then r = iris_fx.rooms[(fact.bar_seg == true) and "seg" or fact.bar_anchor] or r
    elseif fact.bar_anchor == "top" then r = { 56, 0, 0, 0 } end
    local scenes = { "desktopclock", "desktopsysmon", "desktopsun", "desktopcards", "desktopedit" }
    for _, sk in ipairs(addon_scenes or {}) do scenes[#scenes + 1] = sk end
    for _, scene in ipairs(scenes) do
        run("pleamar", { "--say", scene, "fact room_t " .. r[1], "fact room_r " .. r[2], "fact room_b " .. r[3], "fact room_l " .. r[4] }, function() end)
    end
end
--  The bar's room in the compositor (`layout.struts`) follows where the bar is and whether it has a frame: without a
--  sync here, a frame or a side turned on after the shell loaded left the windows under the bar for the whole session.
on("fact:bar_anchor", function() iris_fx.push_room(); wm_frame_sync() end)
on("fact:bar_frame", function() iris_fx.push_room(); wm_frame_sync() end)
on("fact:bar_seg", function() iris_fx.push_room() end)

on("pal_push", function() iris_fx.push_pal(); iris_fx.push_room() end)

-- The first-run tour (tour/): a scene of its own, started once after a new install (install.sh leaves `tour.json` with `pending`), and from the
-- launcher ("Tour"). It is told the shell's colours once it is up, and while it is open (`on`: a few minutes at most) with every change of them.
tour_fx = { on = false, seq = 0 }
function tour_fx.open()
    run("pgrep", { "-f", "shells/vitreus/tour/tour.plm" }, function(_, code)
        if code == 0 then return end                     -- (already open)
        -- Only on the monitor in use: asked of Hyprland (JSON), or of pleamar-wm's hyprctl (its own text, a block a monitor, "focused: yes").
        run("hyprctl", { "monitors", "-j" }, function(out)
            local name
            local ok, list = pcall(json.decode, out or "")
            if ok and type(list) == "table" then
                for _, m in ipairs(list) do if m.focused then name = m.name end end
            else
                for n, body in ((out or "") .. "\n\n"):gmatch("Monitor (%S+) %(ID %d+%):(.-)\n\n") do
                    if body:match("focused: yes") then name = n end
                end
            end
            local scr = (name and name:match("^[%w%-_.]+$")) and (" --screen " .. name) or ""
            -- (the log's folder made first, where the data is: without it the redirect fails and the tour never starts)
            exec_on_desktop('l="${XDG_DATA_HOME:-$HOME/.local/share}/pleamar/vitreus/logs"; mkdir -p "$l"; '
                .. 'pleamar --scene "${XDG_CONFIG_HOME:-$HOME/.config}/pleamar/shells/vitreus/tour/tour.plm" --no-hud' .. scr .. ' > "$l/tour.log" 2>&1')
        end)
        tour_fx.on = true
        tour_fx.seq = tour_fx.seq + 1
        local my = tour_fx.seq
        after(900, function() iris_fx.push_pal() end)
        after(2500, function() iris_fx.push_pal() end)   -- (a slow start: the first one found no scene to tell)
        after(600000, function() if my == tour_fx.seq then tour_fx.on = false end end)
    end)
end
do
    local ok, t = pcall(sys.ask, "files.read", "tour.json", "json")
    if ok and type(t) == "table" and t.pending == true then
        -- (marked as shown when it is opened, not five seconds before: a logic that loaded again meanwhile, as the first start's does, lost it)
        after(5000, function()
            pcall(sys.call, "files.write", "tour.json", { pending = false, shown = os.time() })
            tour_fx.open()
        end)
    end
end

local function palette_signature(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do
        local v = t[k]
        if type(v) == "table" then v = palette_signature(v) end
        parts[#parts + 1] = k .. "=" .. tostring(v)
    end
    return table.concat(parts, ";")
end

function iris_fx.apply_palette(pal)
    iris_fx.last_pal = pal
    local order = iris_fx.order
    local tr, tg, tb = hex_to_rgb(pal.tint)
    local wink = (0.2126 * tr + 0.7152 * tg + 0.0722 * tb) > 0.45 and "#f7f4fb" or pal.ink
    local lines = {
        "//  Written by Vitreus's logic from the wallpaper (Iris); edits here are overwritten.",
        "//  `let`s only: the lock screen imports this. (The shell's own scene takes its colours as facts: palette-live.plm.)",
        "",
        "library Palette {",
    }
    for _, k in ipairs(order) do lines[#lines + 1] = string.format("    let %-7s= %s", k, pal[k]) end
    lines[#lines + 1] = string.format("    let %-7s= %s", "wink", wink)
    -- (`wink`: the writing the desktop widgets put straight on the wallpaper, the system monitor's: the palette's ink, unless that palette is a light one
    -- (Retro, UwU), whose ink is dark and would be lost on a wallpaper: then a near-white, which the widgets' own shadow lifts.)
    lines[#lines + 1] = "}"
    local text_out = table.concat(lines, "\n") .. "\n"
    local keep = {}
    for _, k in ipairs(order) do keep[k] = pal[k] end
    keep.wink = wink
    for k, v in pairs(pal) do
        if keep[k] == nil and type(v) == "string" then keep[k] = v end
    end
    if type(pal.terminal) == "table" then keep.terminal = pal.terminal end
    local sig = palette_signature(keep)
    if sig == iris_last_sig then return end
    iris_last_sig, iris_last_text = sig, text_out
    iris_fx.set_facts(pal)
    iris_fx.push_pal(pal)
    iris_fx.saved = keep
    pcall(sys.call, "files.write", "palette.json", keep)
    with_dirs(function(d)
        -- The lock screen's file, and what pleamar-wm's scene takes from the palette (the focused window's border: the accent's lighter
        -- shade, which shows on glass). Each of those is another program, and reloads itself on a change.
        pcall(sys.call, "files.write", "palette.plm", text_out)
        run("cp", { d.data .. "/palette.plm", d.conf .. "/palette.plm" }, function() end)
        -- (and Zen, in the profiles that wear Vitreus (bin/vitreus-zen install): silent and nothing to do when none does)
        run("vitreus-zen", { "sync" }, function() end)
        -- (and the whole palette as wm_*: its title bars, menus, dock, overview cards and buttons, build-session.py's "theme" pass)
        local wm_lines = {
            "//  Written by Vitreus's logic from the wallpaper (Iris); edits here are overwritten.",
            "//  What pleamar-wm's scene takes from it: the colour of the focused window's border, and the palette its own drawing wears.",
            "",
            "library WmPalette {",
            "    let wm_border = " .. pal.minthi,
        }
        for _, k in ipairs(order) do wm_lines[#wm_lines + 1] = string.format("    let wm_%-7s= %s", k, pal[k]) end
        wm_lines[#wm_lines + 1] = "}"
        local wm_text = table.concat(wm_lines, "\n") .. "\n"
        if wm_text ~= iris_cfg.last_wm then
            iris_cfg.last_wm = wm_text
            pcall(sys.call, "files.write", "wm-palette.plm", wm_text)
            run("cp", { d.data .. "/wm-palette.plm", d.conf .. "/wm-palette.plm" }, function() end)
        end
        iris_fx.apply_hypr()
    end)
end

-- What Hyprland is told: the window borders from the palette, and, with the bar down the left (bar_fx.left), the room the strip and the frame
-- take round the windows (gaps_out: the layer's own reserved zone is not moved when the surface changes edge). It is sent at once and kept in
-- vitreus_colors.lua, which hyprland.lua loads last (the installer adds the line). Up on the top, the gaps go back to what they were (bar_fx.orig, read once).
-- Which docks are out (set by logic/dock.luau and logic/addons.luau): the windows keep clear of them (`wm_frame_sync`).
dock_fx = { c = false, a = false, nc = 0, na = 0, enabled = true, ah = false }     -- `enabled`: Settings > Bar > "Corner docks overlap windows" (off); `ah`: "Auto-hide the bar and docks" (no room for either)
-- The corner dock and the add-on pill stand over the windows' area, against the edge opposite the bar (the bottom for the Island and the top frame, the top for the
-- bottom frame; down a side strip it is the far edge, the right one for the strip on the left and the left one for the strip on the right, where each pill stands upright in the top
-- or the bottom corner and reaches in as far as it is thick). While one is out, that edge keeps the room for it: how far from the screen's edge the windows start, in pixels:
-- the frame's 8 * u, the pill (`cdk.t`, 40 * bu high, or `cdk.L`, 35 * bu for each icon and 9 * bu, wide; bu being 1.35 at the bar's size) and a few pixels.
-- `nc`, `na`: how many icons the dock and the add-on pill hold while they are out (0 when not). `room()` is `{ top = n, right = n, bottom = n, left = n }` for the edges that need it.
function dock_fx.room()
    local r = {}
    local c, a = dock_fx.c, dock_fx.a
    if not dock_fx.enabled or not (c or a) then return r end
    if dock_fx.ah and not bar_fx.left then return r end           -- auto-hidden (the Island only): the windows go under where the docks come out
    local anchor = fact.bar_anchor
    local bu = 1.35 * (bar_fx and bar_fx.size or 1)
    local k = 40 / 34                                         -- a dock is as thick as the Island's bar in every layout (`dbu` in vitreus.plm)
    if anchor == "left" or anchor == "right" then
        r[anchor == "left" and "right" or "left"] = math.floor(40 * bu + 13 + 0.5)       -- (in a frame the dock stands on its edge and ends as far out as the strip, 40 * u)       -- (the pills stand upright down a side strip: as thick as along the top)
    elseif not bar_fx.left then
        -- The Island: as the bar's room on top (8 over it, the bar, then the user's gap), so the windows are as far from the dock as from the bar. The centred dock floats 8 above
        -- the edge (`dkm`); in the corners the pills stand on it.
        local gap = (bar_fx.orig and bar_fx.orig[3]) or 20
        r.bottom = math.floor((dock_fx.mid and 8 or 0) + 34 * bu * k + gap + 0.5)
    else
        r[anchor == "bottom" and "top" or "bottom"] = math.floor(40 * bu + 13 + 0.5)
    end
    return r
end
-- Raises the gaps `g` ({ top, right, bottom, left }) where a dock needs the room. Not for the gaps as they were (`left == false`), and not for what is written to Hyprland's file.
-- `side` (optional): what Hyprland's scrolling layout adds at the left and right on top of gaps_out (`iris_fx.side_comp`), taken off a dock's room there,
-- so the windows are as far from a dock down a side as from the frame (it was 8 more: 21 against 13).
function dock_fx.raise(g, side)
    local r = dock_fx.room()
    local c = side or 0
    local out = { g[1], g[2], g[3], g[4] }
    if r.top then out[1] = math.max(out[1], r.top) end
    if r.right then out[2] = math.max(out[2], r.right - c) end
    if r.bottom then out[3] = math.max(out[3], r.bottom) end
    if r.left then out[4] = math.max(out[4], r.left - c) end
    return out
end
function dock_fx.on() local r = dock_fx.room(); return r.top ~= nil or r.right ~= nil or r.bottom ~= nil or r.left ~= nil end
function dock_fx.changed()
    if iris_fx and iris_fx.apply_hypr then iris_fx.apply_hypr() end
    if wm_frame_sync then wm_frame_sync() end
end
bar_fx = { left = false, edge = "top", orig = nil, on = "all", mons = {}, thin = false, size = 1 }   -- `left`: a strip and a frame are in use, on `edge` (left, right, top or bottom)
bar_fx.restart = [[
P="$1"; L="$2"
export PATH="$HOME/.local/bin:$PATH"
pleamar --say vitreus quit >/dev/null 2>&1
i=0
while pgrep -f "^([^ ]*/)?pleamar --scene $P" >/dev/null && [ $i -lt 15 ]; do sleep 0.2; i=$((i+1)); done
pkill -f "^([^ ]*/)?pleamar --scene $P"
pkill -f "^([^ ]*/)?pleamar --scene .*/vitreus/desktop"  # the desktop widgets restart with the shell (their keepers start them again)
sleep 0.3
[ "$(stat -c %s "$L" 2>/dev/null || echo 0)" -gt 1048576 ] && mv -f "$L" "$L.1"
# under its keeper when there is one (bin/vitreus-keep): a keeper already looking after it starts it again itself
command -v vitreus-keep >/dev/null 2>&1 && exec vitreus-keep "$P" "$L"
exec pleamar --scene "$P" --no-hud >>"$L" 2>&1
]]
-- The room round the windows is per monitor: only a monitor the bar is on gets the strip's and the frame's room. `bar_fx.mons` is what is plugged in
-- and `bar_fx.on` where the bar is ("all", or a monitor's name); the Bar page below keeps both. A rule for each monitor (`m[NAME]`) says what its
-- own gaps are, and the global gaps are what a monitor without a rule gets, so a monitor plugged in later does not borrow the bar's room.
-- `left` says where the bar is for this code (false: the gaps as they were before us); left out, it is where the bar is now.
function iris_fx.island_min() return math.abs((bar_fx.size or 1) - 1) > 0.005 and not bar_fx.left and bar_fx.edge == "top" and not dock_fx.ah end   -- the Island below 100 %: no reserved strip (a reserve is a plain number)
function iris_fx.island_room() return math.floor(8 + 1.35 * 40 * (bar_fx.size or 1) + 0.5) end                  -- what it keeps above the windows instead: 8 and the bar (62 at 100 %): the window gap does the rest
function iris_fx.gaps_code(left, nodock)
    local isl = left == nil and iris_fx.island_min()     -- (asked for the gaps as they were: `left` false, then none of this)
    local docked = left == nil and not nodock and dock_fx.on()      -- (`left` false asks for the gaps as they were, and `nodock` for what Hyprland keeps in its file: with no docks)
    local even = left == nil and not nodock                          -- the Island's sides evened out (below); not for the gaps as they were, nor for Hyprland's file
    if left == nil then left = bar_fx.left or isl end
    local o = bar_fx.orig
    if not left and not o then return nil end
    o = o or { 20, 20, 20, 20 }
    local px = math.floor(1.35 * 8 + 0.5) + 13            -- the frame's thickness (8 * u) and a gap
    local bz = bar_fx.size or 1                           -- Settings > Bar > Size: the bar's size, 0.7 to 1.25 (`bz` in vitreus.plm)
    local lp = math.floor(1.35 * 40 * bz + 0.5) + 13       -- the strip (as thick as the Island's bar, 40 * u) and the same gap as the frame's
    local function cfg(g)
        return string.format("hl.config({ general = { gaps_out = { top = %d, right = %d, bottom = %d, left = %d } } })", g[1], g[2], g[3], g[4])
    end
    local function rule(name, g)
        return string.format('hl.workspace_rule({ workspace = "m[%s]", gaps_out = { top = %d, right = %d, bottom = %d, left = %d } })', name, g[1], g[2], g[3], g[4])
    end
    local WIDE = { top = { lp, px, px, px }, right = { px, lp, px, px }, bottom = { px, px, lp, px }, left = { px, px, px, lp } }   -- top, right, bottom, left: the wide one is the strip's
    local bar_gaps = WIDE[bar_fx.edge] or WIDE.left
    if bar_fx.seg then bar_gaps = { math.floor(1.35 * 36 * bz + 0.5) + 13, px, px, px } end       -- the top frame in pieces: thin, but the windows start below the pieces (36 * u) and a gap
    -- The scrolling layout keeps `gaps_in` between a column and the screen's left and right edges on top of `gaps_out` (the windows sat 8 px further in at the sides than on top, with the default),
    -- so the room we give is that much less there: `iris_fx.side_comp`, set from Settings > Hyprland (the layout and the gaps_in it reads). Only the room the frame asks for, not the user's own gaps.
    local function comp(g)
        local c = iris_fx.side_comp or 0
        if c <= 0 then return g end
        return { g[1], math.max(0, g[2] - c), g[3], math.max(0, g[4] - c) }
    end
    bar_gaps = comp(bar_gaps)
    if isl then bar_gaps = comp({ o[1] + iris_fx.island_room(), o[2], o[3], o[4] }) end
    local everywhere = (bar_fx.on or "all") == "all"      -- the bar is on every monitor there is
    -- The global gaps stay the user's own, also with the bar on every monitor: each monitor's rule below carries the bar's room. On the next start
    -- they are read back as the gaps as they were (logic/bar_position.luau), and a Vitreus restarted with the Island's room in them (the bar on
    -- every monitor because the one it was set to was still off) took it for the original and gave that monitor the room twice.
    -- (Until the monitors are known, or with a scene file from before the copies, there are no rules: then the global gaps carry it, as before.)
    local ruled = #(bar_fx.mons or {}) > 0
    local base = (left and everywhere and not ruled) and bar_gaps or o
    if docked and everywhere and not ruled then base = dock_fx.raise(base, iris_fx.side_comp) end
    local parts = { cfg(base) }
    for _, name in ipairs(bar_fx.mons or {}) do
        if name:match("^[%w%._%-]+$") then
            local has_bar = left and (everywhere or (bar_fx.sel ~= nil and bar_fx.sel[name] == true))
            -- a monitor with only the frame (Settings > Bar, "Frame on the other monitors"; logic/bar_monitors.luau) gets the frame's room on every side
            local g = has_bar and bar_gaps or ((left and bar_fx.thin and not isl) and comp({ px, px, px, px }) or o)
            -- The Island (no frame): the user's own gaps, but the scrolling layout's extra room at the sides taken off them (`comp`), so the windows sit as far from every edge.
            -- Only in this monitor's rule: the global gaps stay the user's, which is what is read back as the original at the next start (logic/bar_position.luau).
            if even and not left and (everywhere or (bar_fx.sel ~= nil and bar_fx.sel[name] == true)) then g = comp(o) end
            -- the docks are on the monitors the bar is on, framed or not
            if docked and (everywhere or (bar_fx.sel ~= nil and bar_fx.sel[name] == true)) then g = dock_fx.raise(g, iris_fx.side_comp) end
            parts[#parts + 1] = rule(name, g)
        end
    end
    return table.concat(parts, " ")
end
-- niri: the same room round the windows, as `struts` in a KDL file of its own (niri reloads its config when a file it includes changes), and the palette's accent as
-- the focus ring. The user's config.kdl has `include "vitreus.kdl"` at the end (the installer adds it). A strut is what the windows keep clear of on top of niri's own
-- `gaps` (read from the config; 16 is niri's default), so it is the room Hyprland would be given, less that gap. Each monitor the bar is on gets its own `output` block.
-- Settings > niri (below): what the page has changed, kept in niri-set.json. A key that is nil is niri's own (config.kdl's), so nothing is written for it.
niri_set = { gaps = nil, round = nil, border = nil, sens = nil, follow = nil, nat = nil, anim = nil, center = nil, colw = nil, single = nil }
-- It is read when first needed, not when this file is loaded: at that moment the data folder is not there to read yet, and vitreus.kdl was written without the page's values.
niri_set_loaded = false
function iris_fx.niri_load()
    if niri_set_loaded then return end
    local ok, saved = pcall(sys.ask, "files.read", "niri-set.json", "json")
    if ok and type(saved) == "table" then
        niri_set_loaded = true
        for _, k in ipairs({ "gaps", "round", "border", "sens", "follow", "nat", "anim", "center", "colw", "single" }) do      -- (a table of nil keys has none to walk with pairs)
            if saved[k] ~= nil then niri_set[k] = saved[k] end
        end
    end
end
function iris_fx.niri_set_code()
    iris_fx.niri_load()
    local n = niri_set
    local lay, rule, inp, extra = {}, {}, {}, {}
    if n.gaps then lay[#lay + 1] = string.format("gaps %d", n.gaps) end
    if n.center ~= nil then lay[#lay + 1] = string.format('center-focused-column "%s"', ({ [0] = "never", "always", "on-overflow" })[n.center] or "never") end
    -- (a flag can be turned on here, not off again: a config.kdl that has it keeps it)
    if n.single then lay[#lay + 1] = "always-center-single-column" end
    if n.colw ~= nil then lay[#lay + 1] = string.format("default-column-width { proportion %s; }", ({ [0] = "0.33333", "0.5", "0.66667", "1.0" })[n.colw] or "0.5") end
    if n.round then rule[#rule + 1] = string.format("geometry-corner-radius %d\n    clip-to-geometry true", n.round) end
    if n.anim == false then extra[#extra + 1] = "animations {\n    off\n}" end
    if n.follow and n.follow > 0 then inp[#inp + 1] = "focus-follows-mouse" end
    local dev = {}
    if n.nat then dev[#dev + 1] = "natural-scroll" end
    if n.sens and n.sens ~= 0 then dev[#dev + 1] = string.format("accel-speed %.2f", n.sens) end
    return lay, rule, inp, dev, extra
end
function iris_fx.niri_code(gap)
    local px = math.floor(1.35 * 8 + 0.5) + 13
    local bz = bar_fx.size or 1
    local lp = math.floor(1.35 * 40 * bz + 0.5) + 13       -- the strip (as thick as the Island's bar, 40 * u) and the same gap as the frame's
    local WIDE = { top = { lp, px, px, px }, right = { px, lp, px, px }, bottom = { px, px, lp, px }, left = { px, px, px, lp } }
    local bar_gaps = WIDE[bar_fx.edge] or WIDE.left
    if bar_fx.seg then bar_gaps = { math.floor(1.35 * 36 * bz + 0.5) + 13, px, px, px } end
    local isl = iris_fx.island_min()
    local everywhere = (bar_fx.on or "all") == "all"
    local function struts(g)
        local t = {}
        for i = 1, 4 do t[i] = math.max(0, math.floor(g[i] - gap + 0.5)) end
        return string.format("struts {\n            top %d\n            right %d\n            bottom %d\n            left %d\n        }", t[1], t[2], t[3], t[4])
    end
    local function room(has_bar)
        local g
        if has_bar then
            g = bar_fx.left and bar_gaps or { isl and iris_fx.island_room() or 0, 0, 0, 0 }
            g = dock_fx.raise(g)
        else
            g = (bar_fx.left and bar_fx.thin) and { px, px, px, px } or { 0, 0, 0, 0 }
        end
        return g
    end
    local parts = { "// Written by Vitreus (the room round the windows, and the focus ring from the palette); edits here are overwritten.\n// config.kdl includes it: include \"vitreus.kdl\"\n" }
    local pal = iris_fx.last_pal
    local ring_in = {}
    if niri_set.border == 0 then ring_in[1] = "off"
    else
        if niri_set.border then ring_in[#ring_in + 1] = string.format("width %d", niri_set.border) end
        if pal then
            ring_in[#ring_in + 1] = string.format('active-color "%s"', pal.mint)
            ring_in[#ring_in + 1] = string.format('inactive-color "%s"', pal.off)
        end
    end
    local ring = #ring_in > 0 and ("\n        focus-ring {\n            " .. table.concat(ring_in, "\n            ") .. "\n        }") or ""
    local lay, rule, inp, dev, extra = iris_fx.niri_set_code()
    local lay_txt = ""
    for _, l in ipairs(lay) do lay_txt = lay_txt .. "\n        " .. l end
    parts[#parts + 1] = "layout {" .. lay_txt .. ring .. "\n        " .. struts(room(everywhere)) .. "\n}\n"
    -- A window that opens maximized to the edges (Chrome asks for it) is laid over the whole monitor, struts and all: so nothing opens that way.
    parts[#parts + 1] = "window-rule {\n    open-maximized-to-edges false" .. (#rule > 0 and ("\n    " .. table.concat(rule, "\n    ")) or "") .. "\n}\n"
    for _, e in ipairs(extra) do parts[#parts + 1] = e .. "\n" end
    if #inp > 0 or #dev > 0 then
        local t = "input {"
        for _, l in ipairs(inp) do t = t .. "\n    " .. l end
        if #dev > 0 then
            t = t .. "\n    touchpad {\n        " .. table.concat(dev, "\n        ") .. "\n    }"
            local m = {}
            for _, l in ipairs(dev) do if l:match("^accel") then m[#m + 1] = l end end
            if #m > 0 then t = t .. "\n    mouse {\n        " .. table.concat(m, "\n        ") .. "\n    }" end
        end
        parts[#parts + 1] = t .. "\n}\n"
    end
    -- What Settings > Display kept for each monitor (display.json, `saved`: mode, scale, transform, position), in niri's words.
    local TRANSFORM = { [0] = "normal", "90", "180", "270", "flipped", "flipped-90", "flipped-180", "flipped-270" }
    local disp = {}
    local okd, fd = pcall(sys.ask, "files.read", "display.json", "json")
    if okd and type(fd) == "table" and type(fd.saved) == "table" then disp = fd.saved end
    local names, seen, is_mon = {}, {}, {}
    for _, name in ipairs(bar_fx.mons or {}) do is_mon[name] = true; if not seen[name] then seen[name] = true; names[#names + 1] = name end end
    local extra = {}
    for name in pairs(disp) do if not seen[name] then seen[name] = true; extra[#extra + 1] = name end end
    table.sort(extra)
    for _, name in ipairs(extra) do names[#names + 1] = name end
    for _, name in ipairs(names) do
        if name:match("^[%w%._%-]+$") then
            local lines = {}
            local d = disp[name]
            if type(d) == "table" and d.res and d.hz then lines[#lines + 1] = string.format('    mode "%s@%d.000"', d.res, d.hz) end
            if type(d) == "table" and type(d.scale) == "number" then lines[#lines + 1] = string.format("    scale %s", (string.format("%.6f", d.scale):gsub("0+$", ""):gsub("%.$", ""))) end
            if type(d) == "table" and TRANSFORM[d.transform or 0] then lines[#lines + 1] = string.format('    transform "%s"', TRANSFORM[d.transform or 0]) end
            if type(d) == "table" and d.x and d.y then lines[#lines + 1] = string.format("    position x=%d y=%d", d.x, d.y) end
            local has_bar = everywhere or (bar_fx.sel ~= nil and bar_fx.sel[name] == true)
            if not everywhere and is_mon[name] then
                lines[#lines + 1] = string.format("    layout {\n        %s\n    }", struts(room(has_bar)))
            end
            if #lines > 0 then parts[#parts + 1] = string.format('output "%s" {\n%s\n}\n', name, table.concat(lines, "\n")) end
        end
    end
    return table.concat(parts, "")
end
function iris_fx.apply_niri()
    with_dirs(function(d)
        local cfg = d.conf:gsub("/pleamar/shells/vitreus$", "/niri")
        run("grep", { "-m1", "-E", "^[[:space:]]*gaps[[:space:]]+[0-9.]+", cfg .. "/config.kdl" }, function(out)
            iris_fx.niri_load()
            local gap = niri_set.gaps or tonumber((out or ""):match("gaps%s+([%d%.]+)")) or 16
            local code = iris_fx.niri_code(gap)
            pcall(sys.call, "files.write", "vitreus.kdl", code)
            run("mkdir", { "-p", cfg }, function()
                -- Copied whole then renamed over (cp truncates first: niri can read the half-written file and miss the rewrite), then niri is told to read it again.
                run("cp", { "-f", d.data .. "/vitreus.kdl", cfg .. "/vitreus.kdl.tmp" }, function()
                    run("mv", { "-f", cfg .. "/vitreus.kdl.tmp", cfg .. "/vitreus.kdl" }, function()
                        run("niri", { "msg", "action", "load-config-file" }, function() end)
                    end)
                end)
            end)
        end)
    end)
end
iris_fx.resend_gaps_wait = false
function iris_fx.resend_gaps()
    if iris_fx.resend_gaps_wait or on_niri then return end
    iris_fx.resend_gaps_wait = true
    after(400, function()          -- (a reload may come as several events: one answer for them all)
        iris_fx.resend_gaps_wait = false
        local g = iris_fx.gaps_code()
        if g then run("hyprctl", { "eval", g }, function() end) end
    end)
end
function iris_fx.apply_hypr()
    if on_niri then return iris_fx.apply_niri() end
    local pal = iris_fx.last_pal
    local parts, keep = {}, {}
    if pal then local c = iris_fx.border_code(pal); parts[#parts + 1] = c; keep[#keep + 1] = c end
    local g = iris_fx.gaps_code()
    if g then parts[#parts + 1] = g; if bar_fx.left or iris_fx.island_min() then keep[#keep + 1] = iris_fx.gaps_code(nil, true) end end
    -- The gaps are Hyprland's settings, so they outlive the shell (a layer's reserved zone does not). gaps-undo.lua says how to give
    -- them back, and bin/vitreus-keep sends it when it stops for good; empty with the bar on the top, where there is nothing to undo.
    pcall(sys.call, "files.write", "gaps-undo.lua", (bar_fx.left or iris_fx.island_min() or dock_fx.on() or (iris_fx.side_comp or 0) > 0) and (iris_fx.gaps_code(false) or "") or "")
    if #parts == 0 then return end
    run("hyprctl", { "eval", table.concat(parts, " ") }, function() end)
    with_dirs(function(d)
        pcall(sys.call, "files.write", "vitreus_colors.lua",
            "-- Written by Vitreus (the wallpaper's colours, Iris, or greys with Iris off; and the room round the windows with the bar on the left);\n" ..
            "-- edits here are overwritten. hyprland.lua loads it at its end, so it wins over the values there.\n" ..
            table.concat(keep, "\n") .. "\n")
        local hypr = d.conf:gsub("/pleamar/shells/vitreus$", "/hypr")
        -- Copied only when it differs: Hyprland reloads its whole config when a file of it is written, and that puts every monitor back to
        -- its saved mode, so the same colours written again at each start undid a new resolution on trial (and its restart came round again).
        local src, dst = d.data .. "/vitreus_colors.lua", hypr .. "/vitreus_colors.lua"
        run("cmp", { "-s", src, dst }, function(_, code) if code ~= 0 then run("cp", { "-f", src, dst }, function() end) end end)
    end)
end

function iris_fx.build_palette(bg, surface, fg, dim, accent, red)
    -- Text on the accent: whichever of a near-black and a near-white reads better on it.
    local onmint = contrast("#10161a", accent) >= contrast("#f5f7f5", accent) and "#10161a" or "#f5f7f5"
    return {
        ink = fg, faint = dim, mint = accent,
        mintlo = shade(accent, -0.10), minthi = shade(accent, 0.16),
        onmint = onmint, tint = bg, panel = surface,
        deep = blend(bg, "#000000", 0.45), off = blend(bg, fg, 0.22), alert = red,
    }
end

-- The text is not on Iris's `surface`: it is on the glass, which shows the blurred wallpaper through the tint and reads dark whatever the
-- wallpaper (measured behind the Settings text on a light one: #263746 to #434D4C). So Iris is asked for a dark scheme for glass, and every
-- colour that is read is held to 4.5:1 against a reference a little LIGHTER than that glass (the worst case for light text), moving only
-- lighter. The accent counts as text: it labels the chosen page, the breadcrumb, the values. An alert only has to be seen: 3:1.
local function iris_palette(json, raw)       -- `raw`: a named palette, whose accent is not pushed by the intensity
    local surface = json_hex(json, "surface") or "#1e202b"
    local bg = json_hex(json, "bg") or "#12131a"
    -- "Plain": the ground gives up its hue before anything else is worked out from it, so `deep`
    -- (blended from the ground) and `off` (blended with the text) come out neutral with it.
    if not raw and iris_cfg.ground == "plain" then
        surface, bg = neutral_ground(surface), neutral_ground(bg)
    end
    local glass = blend(surface, "#ffffff", 0.12)
    local accent = json_hex(json, "accent") or "#94a3b8"
    if not raw then accent = intensity_accent(accent, iris_cfg.intensity) end
    accent = ensure_contrast(accent, glass, 4.5, 1)
    local fg = ensure_contrast(json_hex(json, "fg") or "#e6e6e6", glass, 4.5, 1)
    local dim = ensure_contrast(json_hex(json, "dim") or "#a0a4ab", glass, 4.5, 1)
    local red = ensure_contrast(json_hex(json, "red") or "#ef4444", glass, 3.0, 1)
    return iris_fx.build_palette(bg, surface, fg, dim, accent, red)
end

-- The wallpaper's colours as Iris reads them, kept apart from the palette in use: the first card of Settings > Theme shows these whichever
-- theme is chosen (so it does not follow a named palette, or the greys). Five of the palette's colours, as facts, and in iris-card.json so
-- that a start has them from its first frame.
local CARD_KEYS = { "tint", "panel", "ink", "mint", "alert" }
local function set_card(pal)
    for _, k in ipairs(CARD_KEYS) do
        local r, g, b = hex_to_rgb(pal[k])
        fact["wcol_" .. k .. "_r"], fact["wcol_" .. k .. "_g"], fact["wcol_" .. k .. "_b"] = r, g, b
    end
end
do
    local ok, saved = pcall(sys.ask, "files.read", "iris-card.json", "json")
    if ok and type(saved) == "table" then
        local whole = true
        for _, k in ipairs(CARD_KEYS) do
            if type(saved[k]) ~= "string" or not saved[k]:match("^#%x%x%x%x%x%x$") then whole = false end
        end
        if whole then set_card(saved) end
    end
end

-- With Iris off the shell is monochrome: neutral greys, and no hue anywhere but the red of an alert (a low battery, a failed
-- action), which has to stay something you notice.
function iris_fx.apply_mono()
    iris_fx.apply_palette(iris_fx.build_palette("#161616", "#232323", "#ececec", "#9c9c9c", "#d6d6d6", "#ef4444"))
end

local function run_iris(path, card_only)
    -- Dark, and for glass (`--glass` adjusts the background for transparency): see iris_palette. `card_only`: only the Theme card's colours
    -- are updated, the shell keeps the palette it has (a named one, or the greys).
    run("iris", { "--json-only", "--dark", "1", "--glass", path }, function(out, code)
        if code ~= 0 or not out then return end
        local json = out:match("%b{}")
        if json and json_hex(json, "bg") then
            local pal = iris_palette(json)
            set_card(pal)
            local keep = {}
            for _, k in ipairs(CARD_KEYS) do keep[k] = pal[k] end
            pcall(sys.call, "files.write", "iris-card.json", keep)
            if not card_only then iris_fx.apply_palette(pal) end
        end
    end)
end

-- ── Video wallpapers ─────────────────────────────────────────────────────────────────────────────────
-- A video (mp4, webm, mov) is played by mpvpaper, over awww's wallpaper. awww is given a frame of the video (the poster, taken a second in
-- by ffmpeg and kept in the cache) so that everything which reads "the wallpaper" as a picture still can: Iris, the thumbnails, the colour
-- filter, the hexagon dissolve and the lock screen. What awww says it shows is then mapped back to the video (`wpv.from_poster`).
wpv = { exts = { mp4 = true, webm = true, mov = true }, frames = nil, dir = nil, cur = nil, next = nil, busy = {} }   -- `dir`: the wallpaper folder
-- The wallpaper folder's listing: `deep` also walks the folders inside it (Settings > Wallpaper's browser, "Include subfolders"). `pick` is
-- the browser's switch while it is open: "Use this folder" and "Default" keep it with the folder, closing the browser does not.
wpr = { deep = false, pick = false }
function wpr.list(dir, done)
    if not wpr.deep then
        run("ls", { "-1", dir }, function(list, code)
            local out = {}
            if code == 0 and list then
                for name in list:gmatch("[^\n]+") do out[#out + 1] = dir .. "/" .. name end
            end
            done(out)
        end)
        return
    end
    -- Hidden entries are pruned: a folder of wallpapers does not hold its own cache, and a home folder does. `-mindepth 1` keeps the folder itself
    -- (one whose own name starts with a dot), `-H` follows it when it is a link, `-xtype f` keeps linked pictures (`ls` showed them), and three folders
    -- down is far enough for a wallpaper folder without walking a whole home folder.
    run("find", { "-H", dir, "-mindepth", "1", "-maxdepth", "4", "-name", ".*", "-prune", "-o", "(", "-type", "f", "-o", "-xtype", "f", ")", "-print" }, function(out)
        local files = {}
        -- (what it found is kept when it fails: one folder it may not read made it exit 1, which emptied the whole list)
        if out then
            for path in out:gmatch("[^\n]+") do files[#files + 1] = path end
        end
        table.sort(files)
        done(files)
    end)
end

-- A feed's name where the wallpaper's name is shown: never the link itself.
function wp_stream_name(u) return tr("Video link") end
-- A link (a page with a live video, an m3u8, rtsp) is a video too: a live feed, played the same way (mpv asks yt-dlp to find the stream in a page).
function wpv.url(f) return type(f) == "string" and f:match("^%a[%w+.-]*://") ~= nil end
-- (for logic/*.luau modules, which may read this table as it was when they were made: these read it as it is)
function wpv.now() return wpv.cur end
function wpv.ready() return wpv.frames ~= nil end
function wpv.is(f)
    if wpv.url(f) then return true end
    local ext = f and f:match("%.(%w+)$")
    return ext ~= nil and wpv.exts[ext:lower()] == true
end

-- (the folder is in the name too, as a short hash: by the file name alone, two folders with a picture of the same name shared one poster)
function wpv.poster(f)
    if wpv.url(f) then return wpv.frames .. "/stream-" .. hash(f) .. ".jpg" end
    return wpv.frames .. "/" .. hash(f:match("^(.*)/") or "") .. "-" .. (f:match("([^/]+)$") or f) .. ".jpg"
end

-- The video a poster was taken from, or nil when `path` is not a poster.
function wpv.from_poster(path)
    -- a stream's poster is named by the link's hash: the one playing (or coming) is the only one that can be asked about
    if wpv.frames and path then
        for _, u in ipairs({ wpv.cur or false, wpv.next and wpv.next[1] or false }) do
            -- (a video's too: one in a folder inside the wallpaper folder has that folder's hash, which `wpv.dir` below cannot give back)
            if u and wpv.is(u) and path == wpv.poster(u) then return u end
        end
    end
    if not (wpv.frames and wpv.dir and path) then return nil end
    local name = path:match("^" .. wpv.frames:gsub("%p", "%%%0") .. "/([^/]+)%.jpg$")
    if not name then return nil end
    -- (the name starts with the folder's hash, `wpv.poster`: without taking it off, the video "was not the one shown" and the watcher stopped it)
    local h, rest = name:match("^(%w+)%-(.+)$")
    if h and h == hash(wpv.dir) then name = rest end
    return wpv.dir .. "/" .. name
end

-- Calls `fn` with the picture to read for `f`: `f` itself, or its poster (made first when there is none yet; nil when it cannot be).
function wpv.src(f, fn)
    if not wpv.is(f) then fn(f) return end
    if not wpv.frames then fn(nil) return end
    local p = wpv.poster(f)
    local waiting = wpv.busy[p]
    if waiting then waiting[#waiting + 1] = fn return end
    wpv.busy[p] = { fn }
    local function finish(ok)
        local list = wpv.busy[p]
        wpv.busy[p] = nil
        for _, cb in ipairs(list) do cb(ok and p or nil) end
    end
    local function grab(ss, then_fn)
        local args = { "-y", "-loglevel", "error" }
        if ss then args[#args + 1] = "-ss"; args[#args + 1] = ss end
        for _, a in ipairs({ "-i", f, "-frames:v", "1", "-vf", "scale=960:-1", "-q:v", "2", p }) do args[#args + 1] = a end
        run("ffmpeg", args, then_fn)
    end
    if wpv.url(f) then
        -- A stream's frame is taken now, not kept from the last time (it is live): yt-dlp finds the video in a page, and a link that is
        -- already a stream (m3u8, rtsp) goes to ffmpeg as it is. Taken again at most once a minute (the gallery, the wallpaper and the restore all ask).
        wpv.fresh = wpv.fresh or {}
        if wpv.fresh[f] and os.time() - wpv.fresh[f] < 60 then finish(true) return end
        local function take(src)
            run("ffmpeg", { "-y", "-loglevel", "error", "-rw_timeout", "15000000", "-i", src, "-frames:v", "1", "-vf", "scale=960:-1", "-q:v", "2", p }, function(_, code)
                if code == 0 then wpv.fresh[f] = os.time() end
                finish(code == 0)
            end)
        end
        -- `wpv.early[f]`: called as soon as the video is found, before its frame is taken (the link field starts the player then, not a second or two later)
        local function found()
            local e = wpv.early and wpv.early[f]
            if e then wpv.early[f] = nil; e() end
        end
        run("mkdir", { "-p", wpv.frames }, function()
            if f:match("%.m3u8") or not f:match("^https?://") then found(); take(f) return end
            run("yt-dlp", { "-g", "-f", "bv*[height<=1080]+ba/b[height<=1080]/b", "--no-warnings", "--socket-timeout", "15", "--", f }, function(out, code)
                local lines = {}
                for l in (out or ""):gmatch("[^\n]+") do if l:match("^https?://") then lines[#lines + 1] = l end end
                if code ~= 0 or not lines[1] then finish(false) return end
                -- what yt-dlp found is kept a moment: the player is given it (`wpv.target`) instead of the page, which it would look up all over again (3 to 4 s)
                wpv.direct = wpv.direct or {}
                wpv.direct[f] = { v = lines[1], a = lines[2], t = os.time() }
                found()
                take(lines[1])
            end)
        end)
        return
    end
    run("stat", { "-c", "%s", p }, function(out, code)
        if code == 0 and (tonumber((out or ""):match("%d+")) or 0) > 0 then finish(true) return end
        run("mkdir", { "-p", wpv.frames }, function()
        -- a clip shorter than a second has no frame at 00:00:01: the first one then
        grab("00:00:01", function(_, code)
            if code == 0 then finish(true) return end
            grab(nil, function(_, code2) finish(code2 == 0) end)
        end)
        end)
    end)
end

local function wpv_save()
    -- (`before`: the wallpaper a video link replaced, put back if the link goes dead: see `wpv.drop`)
    pcall(sys.call, "files.write", "wallpaper-video.json", { path = wpv.cur or "", before = wpv.url(wpv.cur) and wpv.before or "" })
end

-- The wallpaper `f` is now what awww shows: stop the video that was playing, and play `f` if it is one. mpvpaper is stopped with SIGKILL: with `-s` its
-- watcher, while the wallpaper is hidden, ignores SIGTERM and stayed behind, a second one playing. The video is decoded on the card (`hwdec=auto-safe`):
-- a 4K60 one decoded on the CPU took cores while the wallpaper showed.
-- mpvpaper's options for `f`: a file plays silent; a feed has its sound as the speaker under the picker's cards says (`wpv.sound`), and a socket (`wpv.sock`)
-- through which that speaker mutes it or not while it plays.
-- What the player opens for `f`: a link's video as yt-dlp found it a moment ago (and its sound, apart, when the site keeps them apart), or the link itself,
-- which the player looks up through yt-dlp (slower: at login, or a long while after it was found). Found addresses expire, so they are only used fresh.
function wpv.target(f)
    local d = wpv.direct and wpv.direct[f]
    if d and os.time() - d.t < 120 then return d.v, d.a end
    return f, nil
end
function wpv.opts(f)
    local o = "input-terminal=no loop-file=inf panscan=1.0 video-unscaled=no hwdec=auto-safe"
    if not wpv.url(f) then return o .. " no-audio" end
    local v = wpv.target(f)
    if v == f then o = o .. " ytdl-format=bv*[height<=1080]+ba/b[height<=1080]/b" end
    o = o .. " mute=" .. (wpv.sound and "no" or "yes")
    if wpv.sock then o = o .. " input-ipc-server=" .. wpv.sock end
    return o
end
-- The command that starts the player on `f` (after `exec`, in a shell line). A site that keeps the sound apart from the picture: the picture starts alone, and
-- the sound is added through the socket once the player answers (`audio-add`). Opened together, the player waited for both, and the picture took twice
-- as long to move (2.7 s against 1.4). (`-t 8`: socat waits for the answer; opening the sound takes over a second, and with socat's half second the answer never
-- came, and the loop added the sound again and again.)
function wpv.launch(f)
    local v, a = wpv.target(f)
    local q = function(x) return "'" .. x:gsub("'", "'\\''") .. "'" end
    local cmd = "exec mpvpaper -vs -o '" .. wpv.opts(f) .. "' '*' " .. q(v) .. " < /dev/null > /dev/null 2>&1"
    if not (a and wpv.sock) then return cmd end
    local msg = q('{"command":["audio-add",' .. string.format("%q", a) .. ',"select"]}')
    return "{ (i=0; while [ $i -lt 100 ]; do case $(printf '%s\\n' " .. msg .. " | socat -t 8 - UNIX-CONNECT:" .. q(wpv.sock)
        .. " 2>/dev/null) in *success*) break;; esac; i=$((i+1)); sleep 0.3; done) > /dev/null 2>&1 & " .. cmd .. "; }"
end
function wpv.settle(f, keep_running)
    local was = wpv.cur
    -- `wpv.keep`: the picker's cards are already playing this video as a try; it is kept running, not started again from the top
    if wpv.keep and wpv.keep == f then keep_running = true end
    wpv.keep = nil
    wpv.cur = wpv.is(f) and f or nil
    fact.st_feed = wpv.url(wpv.cur)        -- (the picker's field shows the speaker only while a link plays)
    wpv_save()
    local line = "pkill -9 -x mpvpaper"
    if wpv.cur then
        -- `keep_running`: the shell restarted, and the video it left playing is the one wanted
        line = (keep_running and "pgrep -x mpvpaper > /dev/null || " or (line .. "; ")) .. wpv.launch(f)
    end
    exec_on_desktop(line)
    -- a feed that is no longer the wallpaper leaves nothing behind: its frames and thumbnails go
    if wpv.url(was) and was ~= wpv.cur and wpv.forget then wpv.forget(was) end
end

-- The hexagon dissolve is still bringing the wallpaper in: it is settled when the dissolve is over (see `check_wallpaper`).
function wpv.flush()
    local n = wpv.next
    wpv.next = nil
    if n then wpv.settle(n[1]) end
end

-- The wallpaper hook (logic/wallpaper_hook.luau): `rec` is the picture an add-on made for the screen and the wallpaper it was made from, read here at
-- once, so the first look at awww (below) knows that picture is that wallpaper (else Iris would read the frame, and the page would show it as the
-- wallpaper). `busy`: an add-on is making one, and awww still shows the old wallpaper, which is not a change from outside. A global: this chunk is at Luau's limit of locals.
wph = { busy = false, rec = nil, frame = nil, t0 = os.time() }
do
    local ok, r = pcall(sys.ask, "files.read", "wallpaper-frame.json", "json")
    if ok and type(r) == "table" and type(r.out) == "string" and type(r.src) == "string" then wph.rec = r end
end
function wph.src_of(p)
    local r = wph.rec
    if p and r and r.out == p then return r.src end
    return nil
end
-- The wallpaper is asked of awww every six seconds; when it changes, Iris is run on the new one.
local wp_on_change = function(path) end       -- the wallpaper page, further down, takes this over
-- A wallpaper that the hexagon dissolve is bringing in: awww is told about it only when the dissolve is over, a couple of seconds on, and
-- until then it still says the old one. Taking that for a change made from outside would run Iris on the old wallpaper again (the colours
-- went back, and then, when awww caught up, forward again). So what awww says is not believed until it says this, or the time is up.
local wp_pending, wp_pending_until = nil, 0
-- The wallpaper picker's cards change the wallpaper while they are shifted through; the colours are only worked out once one is kept. Until then what
-- awww shows is not a change made from outside (a global: this chunk is at Luau's limit of locals).
wp_prev = { on = false, touched = false, cancel = false, orig = nil, shown = nil }
-- The glass bends a copy of the wallpaper instead of a capture of the screen (the scene's `lens = image`, in vitreus.plm): half
-- the screen's size is plenty under the frosting. Pleamar looks at the file twice a second and reads it again when it changes (a half-written one fails to decode and is tried again). Called wherever the wallpaper changes
-- (the watcher below, and `wp_apply`, which marks the change as seen so the watcher never notices it). A global: this chunk is at Luau's limit of locals.
function lens_image(path)
    if not path then return end
    run("printenv", { "HOME" }, function(h)
        h = (h or ""):gsub("%s+$", "")
        if h == "" then return end
        run("magick", { path .. "[0]", "-auto-orient", "-resize", "960x540^", "-gravity", "center", "-extent", "960x540", "PNG:" .. h .. "/.cache/pleamar/vitreus/lens.png" }, function() end)
    end)
end
local function check_wallpaper()
    run("awww", { "query" }, function(out, code)
        -- (not there to ask: in the first minute and a half that is awww-daemon still coming up, and it is asked again, `dirty` kept; later it is let be)
        if code ~= 0 or not out then wph.dirty = os.time() - wph.t0 < 90; return end
        if wp_prev.on then return end
        if wph.busy then return end          -- an add-on is making the picture: awww shows the old one, which is not a change from outside
        wph.dirty = false                    -- (looked at: see the timer below)
        local path = out:match("currently displaying: image: ([^\n]+)")
        if wp_pending then
            if path == wp_pending then wp_pending = nil
            elseif os.time() < wp_pending_until then return
            else wp_pending = nil end
            wpv.flush()                      -- the dissolve is over: the video that goes with it starts (or the old one stops)
        end
        -- awww shows a video's poster; the wallpaper is the video. One that is playing while awww shows something else was replaced
        -- from outside.
        local framed = wph.src_of(path)      -- a picture an add-on made: the wallpaper is the one it was made from
        local shown = wpv.from_poster(path) or framed or path
        if path and wpv.cur and shown ~= wpv.cur and not wpv.next then
            if wpv.url(wpv.cur) and wpv.forget then wpv.forget(wpv.cur) end
            wpv.cur = nil
            fact.st_feed = false
            wpv_save()
            exec_on_desktop("pkill -9 -x mpvpaper")
        end
        if path and shown ~= iris_last_wp then
            iris_last_wp = shown
            if wpl_iris then wpl_iris(shown) end
            lens_image(path)
            if para_fx then para_fx.tell(path, wpv.from_poster(path) ~= nil) end
            wp_on_change(shown)
            run_iris(framed or path, not (iris_cfg.enabled and not iris_cfg.preset and not iris_cfg.palette))
        end
    end)
end

-- Settings > Theme has themes, each a file in themes/ (Vitreus's own) or in ~/.config/pleamar/vitreus-themes/ (a person's; themes/_template.toml is the
-- model to copy). bin/vitreus-themes reads them and leaves `themes.json` here; this is that list. A theme wears one of four shapes (`look`: Glass nil,
-- Retro 8, UwU 9, Cyber 10, the numbers iris.json has always used) and has a palette of its own, or none (Glass takes the wallpaper's: Iris).
-- Picking one takes its palette (`iris_cfg.preset` is its look, or 100 for a person's theme on the Glass shape). The palette can then be changed to the
-- wallpaper's (Iris, `preset` nil) without leaving the theme. Everything that follows the palette follows it: the shell, the lock screen, pleamar-wm's
-- border, Hyprland's borders. `iris_cfg.theme` is the theme's id (nil: Glass); its font, window corners and fonts.json entry are all keyed by it.
iris_fx.CASSETTE = 8
iris_fx.UWU = 9
iris_fx.CYBER = 10
iris_fx.MILK = 11
iris_fx.PROXY = 12
iris_fx.PAPER = 13
iris_fx.DOODLE = 14
iris_fx.CUSTOM = 100
vtheme = { list = {}, by_id = {}, errors = {}, folder = "" }
vtheme.look_id = { [8] = "retro", [9] = "uwu", [10] = "cyber", [11] = "milk", [12] = "proxy", [13] = "paper", [14] = "doodle" }
function vtheme.load()
    local ok, f = pcall(sys.ask, "files.read", "themes.json", "json")
    if not ok or type(f) ~= "table" or type(f.themes) ~= "table" then return false end
    local list, by_id = {}, {}
    for _, t in ipairs(f.themes) do
        if type(t) == "table" and type(t.id) == "string" and type(t.name) == "string" and not by_id[t.id] then
            list[#list + 1] = t
            by_id[t.id] = t
        end
    end
    if #list == 0 then return false end
    vtheme.list, vtheme.by_id = list, by_id
    vtheme.loaded = true
    vtheme.errors = type(f.errors) == "table" and f.errors or {}
    vtheme.folder = type(f.folder) == "string" and f.folder or ""
    return true
end
-- Without themes.json (the keeper makes it before the shell starts; a shell started by hand, or one just updated, may not have it yet) there is Glass, the
-- helper is asked, and the theme that was in use is trusted until the list is there: `current()` stands in for it, so nothing is reset meanwhile.
vtheme.loaded = false
if not vtheme.load() then
    vtheme.list = { { id = "glass", name = "Glass", tagline = "Wallpaper", base = "glass", font = "Space Grotesk", round = 22, builtin = true } }
    vtheme.by_id = { glass = vtheme.list[1] }
end
-- Settings > Theme also has palettes: a colour set of its own, chosen over whatever shape the theme gives. A theme and a
-- palette answer two questions (the shape, the colours). bin/vitreus-palettes reads the files and leaves `palettes.json`
-- in the data folder; this is that list.
vpal = { list = {}, by_id = {}, errors = {}, folder = "" }
pal_view = {}      -- which palette each chip in view is (an event carries a number, not a name)
function vpal.load()
    local ok, f = pcall(sys.ask, "files.read", "palettes.json", "json")
    if not ok or type(f) ~= "table" or type(f.palettes) ~= "table" then return false end
    local list, by_id = {}, {}
    for _, q in ipairs(f.palettes) do
        if type(q) == "table" and type(q.id) == "string" and type(q.name) == "string" and type(q.palette) == "table" and not by_id[q.id] then
            list[#list + 1] = q
            by_id[q.id] = q
        end
    end
    if #list == 0 then return false end
    vpal.list, vpal.by_id = list, by_id
    vpal.loaded = true
    vpal.errors = type(f.errors) == "table" and f.errors or {}
    vpal.folder = type(f.folder) == "string" and f.folder or ""
    return true
end
vpal.loaded = false
vpal.load()
function vtheme.of_look(look) return vtheme.look_id[look] or "glass" end
function vtheme.current()
    local id = iris_cfg.theme or "glass"
    return vtheme.by_id[id] or (not vtheme.loaded and { id = id, name = id, tagline = "", base = "glass" }) or vtheme.list[1]
end
function vtheme.index(t) for k, v in ipairs(vtheme.list) do if v == t then return k end end return 1 end
function vtheme.font_of(id) local t = vtheme.by_id[id]; return t and t.font or "Space Grotesk" end
function vtheme.round_of(id) local t = vtheme.by_id[id]; return t and t.round end
do
    local ok, saved = pcall(sys.ask, "files.read", "iris.json", "json")
    if ok and type(saved) == "table" then
        if saved.enabled ~= nil then iris_cfg.enabled = saved.enabled and true or false end
        if saved.intensity == "subtle" or saved.intensity == "medium" or saved.intensity == "bold" then iris_cfg.intensity = saved.intensity end
        if saved.ground == "tinted" or saved.ground == "plain" then iris_cfg.ground = saved.ground end
        if type(saved.palette) == "string" and vpal.by_id[saved.palette] then iris_cfg.palette = saved.palette end
        if saved.keep ~= nil then iris_cfg.keep = saved.keep and true or false end
        local pr = tonumber(saved.preset)
        if pr and (math.floor(pr) == iris_fx.CASSETTE or math.floor(pr) == iris_fx.UWU or math.floor(pr) == iris_fx.CYBER or math.floor(pr) == iris_fx.MILK or math.floor(pr) == iris_fx.PROXY or math.floor(pr) == iris_fx.PAPER or math.floor(pr) == iris_fx.DOODLE or math.floor(pr) == iris_fx.CUSTOM) then iris_cfg.preset = math.floor(pr) end
        -- The look (the shape of the shell) is its own setting, apart from where the colours come from: Iris may colour a Retro or UwU shell and it stays one.
        local lk = tonumber(saved.look)
        if lk and (math.floor(lk) == iris_fx.CASSETTE or math.floor(lk) == iris_fx.UWU or math.floor(lk) == iris_fx.CYBER or math.floor(lk) == iris_fx.MILK or math.floor(lk) == iris_fx.PROXY or math.floor(lk) == iris_fx.PAPER or math.floor(lk) == iris_fx.DOODLE) then iris_cfg.look = math.floor(lk)
        elseif lk == nil then iris_cfg.look = iris_cfg.preset ~= iris_fx.CUSTOM and iris_cfg.preset or nil end      -- an older file: the look was the palette
        -- The theme itself. An older file has only the look, which names one of Vitreus's own; a theme whose file has gone leaves Glass.
        if type(saved.theme) == "string" then iris_cfg.theme = saved.theme
        elseif iris_cfg.look then iris_cfg.theme = vtheme.of_look(iris_cfg.look) end
        if vtheme.loaded and iris_cfg.theme and not vtheme.by_id[iris_cfg.theme] then iris_cfg.theme, iris_cfg.look, iris_cfg.preset = nil, nil, nil end
    else
        pcall(sys.call, "files.write", "iris.json", iris_cfg)     -- so there is a file to edit
    end
end
hy_theme_changed = nil            -- set by Settings > Hyprland (below): the window corners follow the theme
do
    local INTENSITIES = { "subtle", "medium", "bold" }
    -- The desktop clock and system monitor draw themselves as plastic with Retro and UwU: they are told the theme (0 Glass, 1 Retro, 2 UwU).
    local function push_look()
        local v = iris_cfg.look == iris_fx.CASSETTE and 1 or iris_cfg.look == iris_fx.UWU and 2 or iris_cfg.look == iris_fx.CYBER and 3 or iris_cfg.look == iris_fx.MILK and 4 or iris_cfg.look == iris_fx.PROXY and 3 or iris_cfg.look == iris_fx.PAPER and 6 or iris_cfg.look == iris_fx.DOODLE and 7 or 0
        local av = iris_cfg.look == iris_fx.PROXY and 5 or iris_cfg.look == iris_fx.PAPER and 4 or v             -- add-ons know Proxy as 5 (the desktop widgets below still take it as Cyber's 3)
        addon_look = av
        fact.look_a = av
        local vw = iris_cfg.look == iris_fx.PROXY and 5 or v       -- the clock, system monitor and cards know Proxy as 5 (the other desktop scenes still take it as Cyber's 3)
        fact.look_w = vw          -- and kept, for a widget that starts later to ask for
        fact.look_v = v
        run("pleamar", { "--say", "desktopclock", "fact look " .. vw }, function() end)
        run("pleamar", { "--say", "desktopsysmon", "fact look " .. vw }, function() end)
        run("pleamar", { "--say", "desktopsun", "fact look " .. vw }, function() end)
        run("pleamar", { "--say", "desktopcards", "fact look " .. vw }, function() end)
        run("pleamar", { "--say", "desktopedit", "fact look " .. vw }, function() end)
        run("pleamar", { "--say", "desktopnotes", "fact look " .. v }, function() end)
        run("pleamar", { "--say", "files", "fact look " .. v }, function() end)
        -- The cursor trail is drawn on UwU only: its scene runs while UwU is the theme and is stopped on any other, where it only waited (not on niri,
        -- which cannot say where the mouse is, nor on Umbriel, which cannot either: there the UwU trail is a cursor effect, addons/vitreus-prism). Started
        -- here, it is told the theme once it answers.
        if v == 2 and not on_umb then
            run("pgrep", { "-f", "pleamar --scene .*/cursortrail/cursortrail.plm" }, function(_, code)
                if code == 0 then run("pleamar", { "--say", "cursortrail", "fact look 2" }, function() end) return end
                exec_on_desktop('[ -n "$NIRI_SOCKET" ] || vitreus-keep "${XDG_CONFIG_HOME:-$HOME/.config}/pleamar/shells/vitreus/cursortrail/cursortrail.plm"')
                scene_say_when_up("cursortrail", { "fact look 2" })
            end)
        else
            scene_stop("cursortrail/cursortrail.plm")
        end
        for _, sk in ipairs(addon_scenes or {}) do run("pleamar", { "--say", sk, "fact look " .. av }, function() end) end      -- the sparkle trail behind the mouse: UwU only
    end
    local function show()
        push_look()
        after(1200, push_look)         -- the palette file is rewritten with the theme and the desktop widgets reload: tell them again once they are back
        fact.iris_on = iris_cfg.enabled and not iris_cfg.preset and not iris_cfg.palette
        fact.theme_sel = iris_cfg.theme and (vtheme.index(vtheme.current()) - 1) or (iris_cfg.enabled and 0 or -1)       -- the card's place on the Theme page (-1: Iris switched off on the Wallpaper page, greys)
        fact.cas = iris_cfg.look == iris_fx.CASSETTE
        fact.uwu = iris_cfg.look == iris_fx.UWU
        fact.cyber_on = iris_cfg.look == iris_fx.CYBER
        fact.milk = iris_cfg.look == iris_fx.MILK
        fact.proxy_on = iris_cfg.look == iris_fx.PROXY
        fact.paper_on = iris_cfg.look == iris_fx.PAPER
        fact.doodle_on = iris_cfg.look == iris_fx.DOODLE
        if hy_theme_changed then hy_theme_changed(vtheme.current().id) end
        for k, name in ipairs(INTENSITIES) do if name == iris_cfg.intensity then fact.iris_int = k - 1 end end
        fact.iris_ground = iris_cfg.ground == "plain" and 1 or 0
    end
    local function save()
        pcall(sys.call, "files.write", "iris.json", { enabled = iris_cfg.enabled, intensity = iris_cfg.intensity, ground = iris_cfg.ground, palette = iris_cfg.palette, preset = iris_cfg.preset, look = iris_cfg.look, theme = iris_cfg.theme, keep = iris_cfg.keep })
    end
    local function follow_wallpaper()
        if iris_last_wp then run_iris(iris_last_wp) else check_wallpaper() end
    end
    -- The cards of the Theme page: each theme's name, its small line and its five stripes (three numbers a colour: the model has no colour field).
    -- Glass is `live`: its stripes are the wallpaper's, which the scene already holds. A line under the cards says what is wrong with a file of the
    -- person's, or where to put one.
    local CARDS = 16
    local function fill_cards()
        local rows = {}
        for k, t in ipairs(vtheme.list) do
            if k > CARDS then break end
            local row = { name = tr(t.name), tag = t.tagline ~= nil and t.tagline ~= "" and tr(t.tagline) or "", live = t.palette == nil }
            for j = 1, 5 do
                local r, g, b = hex_to_rgb(type(t.card) == "table" and t.card[j] or "#808080")
                row["c" .. (j - 1) .. "r"], row["c" .. (j - 1) .. "g"], row["c" .. (j - 1) .. "b"] = r, g, b
            end
            rows[#rows + 1] = row
        end
        model.themes = rows
        local errs = vtheme.errors
        if #errs > 0 then
            text.th_note = errs[1] .. (#errs > 1 and ("  " .. require("logic/i18n")()("(+{n} more)", { n = #errs - 1 })) or "")
        elseif #vtheme.list > CARDS then
            text.th_note = require("logic/i18n")()("Only the first {n} themes are shown", { n = CARDS })
        else
            text.th_note = tr("Your themes:") .. " ~/.config/pleamar/vitreus-themes"
        end
        fact.th_err = #errs > 0
    end
    table.insert(lang_hooks, fill_cards)      -- (the line under the cards is written once, not on every open)
    -- The palettes, each kind on one page: Vitreus's own (the common ones first), or the reader's
    -- (~/.config/pleamar/vitreus-palettes; `pal_group` 1). Five cards to a row, the themes' a little smaller, and the card grows by a row for
    -- every five (`pal_rows`). `pal_view` remembers which palette each card is, for `pal_pick` (an
    -- event carries one number, not a name).
    function fill_palettes()
        local own = fact.pal_group == 1
        local all = {}
        for _, q in ipairs(vpal.list) do
            if (q.builtin == false) == own then all[#all + 1] = q end
        end
        fact.pal_rows = math.max(1, math.ceil(math.min(#all, 32) / 5))
        local chips = {}
        pal_view = {}
        fact.pal_sel = -1
        for i = 1, math.min(#all, 32) do
            local q = all[i]
            local row = { name = q.name }
            for j, role in ipairs({ "tint", "panel", "mint", "alert", "ink" }) do
                local r, g, b = hex_to_rgb(q.palette[role] or "#808080")
                row["c" .. (j - 1) .. "r"], row["c" .. (j - 1) .. "g"], row["c" .. (j - 1) .. "b"] = r, g, b
            end
            chips[#chips + 1] = row
            pal_view[i] = q.id
            if iris_cfg.palette == q.id then fact.pal_sel = i - 1 end
        end
        model.paletas = chips
        fact.pal_keep = iris_cfg.keep and true or false
        --  Where the reader's own go, as the themes' card says where its own live. The credit each
        --  palette carries stays in its file and in palettes.json: it is not the panel's business.
        text.pal_note = tr("Your palettes:") .. " ~/.config/pleamar/vitreus-palettes"
        text.pal_cap = tr("COLOUR") .. "  (" .. #all .. ")"
    end
    table.insert(lang_hooks, fill_palettes)

    -- The files are read again (a person's file may have been added or changed): the list, the cards and, if the theme in use was edited, its colours.
    local function refresh_themes()
        local folder = sys.ask("files.folder")
        if type(folder) ~= "string" then return end
        run("vitreus-palettes", { folder }, function() vpal.load(); fill_palettes() end)
        run("vitreus-themes", { folder }, function(_, code)
            local first = not vtheme.loaded
            if code ~= 0 or not vtheme.load() then return end
            if iris_cfg.theme and not vtheme.by_id[iris_cfg.theme] then iris_cfg.theme, iris_cfg.look, iris_cfg.preset = nil, nil, nil; save() end
            local cur = vtheme.current()
            if iris_cfg.preset and not cur.palette then iris_cfg.preset = nil; save() end
            paint_source(true)       -- a palette chosen on the page outlives both the theme and its refresh
            fill_cards()
            show()
            if fonts_refresh then fonts_refresh(first) end
        end)
    end
    on("themes_refresh", refresh_themes)
    if vtheme.loaded and iris_cfg.preset and not vtheme.current().palette then iris_cfg.preset = nil end      -- a theme that has lost its palette follows the wallpaper
    fill_cards()
    fill_palettes()
    fact.th_first = math.max(0, math.min((iris_cfg.theme and vtheme.index(vtheme.current()) or 1) - 4, #vtheme.list - 4))       -- the strip opens with the theme in use in view
    after(500, refresh_themes)       -- a shell started by hand may have no themes.json yet
    show()
    function paint_source(live)
        local q = iris_cfg.palette and vpal.by_id[iris_cfg.palette]
        if q then iris_fx.apply_palette(q.palette)
        elseif iris_cfg.preset and vtheme.current().palette then iris_fx.apply_palette(vtheme.current().palette)
        elseif not iris_cfg.enabled then iris_fx.apply_mono()
        elseif live then follow_wallpaper() end
    end
    paint_source(false)
    -- The switch on the Wallpaper page. Off: greys at once. On: Iris is run on the wallpaper in use, and the colours come back (a theme's own palette is
    -- let go too: the switch says Iris is off while one is in use, and turning it on is asking for the wallpaper's colours). The look stays: Retro or UwU
    -- with the wallpaper's colours is still Retro or UwU.
    on("iris_toggle", function()
        if iris_cfg.palette then
            iris_cfg.palette, iris_cfg.enabled = nil, true       -- the palette lets go: Iris takes the wallpaper's colours
        elseif iris_cfg.preset then
            iris_cfg.preset, iris_cfg.palette, iris_cfg.enabled = nil, nil, true
        else
            iris_cfg.enabled = not iris_cfg.enabled
        end
        save()
        fill_palettes()                                      -- the card's ring goes with the palette
        show()
        if iris_cfg.enabled then follow_wallpaper() else iris_fx.apply_mono() end
    end)
    -- Settings > Theme: a palette is a colour set of its own, chosen over whatever shape the theme gives. The
    -- event carries its place in the list (an event's payload is one number, not a name); -1 is "the theme's own".
    -- Choosing one switches Iris off (the palette is the colours now); choosing "the theme's own" gives them back
    -- to the theme, or to the wallpaper when the theme has none.
    -- Choosing one switches Iris off (a palette is the colours now); giving the id back as nil returns them to the
    -- theme, or to the wallpaper when the theme has none. Pressing the one in use does the same.
    function apply_palette(id)
        if id == nil or iris_cfg.palette == id then
            iris_cfg.palette, iris_cfg.enabled = nil, true
        else
            iris_cfg.palette, iris_cfg.enabled = id, false
        end
        save()
        fill_palettes()
        show()
        paint_source(true)
    end
    -- The chips: the event carries the place of the chip in the view (an event is one number, not a name); -1 is
    -- "the theme's own", which the command palette sends by that number.
    on("pal_pick", function(k)
        local i = math.floor((tonumber(k) or -1) + 0.5)
        if i < 0 then return apply_palette(nil) end
        local id = pal_view[i + 1]
        if id then apply_palette(id) end
    end)
    -- The same from the command palette, which knows a palette by its place in the whole list (a person's ones
    -- included), not by the chip in view.
    on("pal_pick_all", function(k)
        local q = vpal.list[math.floor((tonumber(k) or -1) + 0.5) + 1]
        if q then apply_palette(q.id) end
    end)
    -- The palette's policy: while it is kept, choosing another theme leaves the colours alone; with it off, the theme
    -- takes its own back (which is the same as pressing the chosen palette again).
    on("pal_keep_toggle", function()
        iris_cfg.keep = not iris_cfg.keep
        fact.pal_keep = iris_cfg.keep and true or false
        save()
        show()
    end)
    -- And which ones it shows: the ones Vitreus comes with, or the reader's own.
    on("pal_group_set", function(k)
        fact.pal_group = (tonumber(k) or 0) >= 0.5 and 1 or 0
        fill_palettes()
        show()
    end)
    -- Settings > Theme: a card is a theme, by its place in the list (0 is Glass, the wallpaper's colours).
    on("theme_pick", function(k)
        local t = vtheme.list[math.floor((tonumber(k) or 0) + 0.5) + 1]
        if not t then return end
        iris_cfg.theme = t.id ~= "glass" and t.id or nil
        iris_cfg.look = t.look
        iris_cfg.enabled = true
        if not iris_cfg.keep then iris_cfg.palette = nil end      -- the switch says a new theme takes its colours back
        if not iris_cfg.keep then fill_palettes() end              -- and the card's ring goes with it
        iris_cfg.preset = t.palette and (t.look or iris_fx.CUSTOM) or nil
        save()
        show()
        paint_source(true)
        -- A theme switch is live: nothing restarts. The typeface is the one thing a scene cannot change while it runs (its font names are fixed), so the
        -- font picker (below) says when the new theme's font is not the one in use and offers Apply, which is what starts the shell again.
        if fonts_refresh then fonts_refresh() end
    end)
    -- Iris per wallpaper: the intensity and the ground chosen while a wallpaper was up are kept with it (logic/wp_library.luau) and come back when it does; one that
    -- was never given any takes the pair last chosen by hand. Called as the wallpaper changes, before Iris reads it; it only sets what `run_iris` then uses.
    function wpl_iris(path)
        local m = wpl.iris(path)
        if not m or (m.i == iris_cfg.intensity and m.g == iris_cfg.ground) then return end
        local known = false
        for _, name in ipairs(INTENSITIES) do if name == m.i then known = true end end
        if not known or (m.g ~= "plain" and m.g ~= "tinted") then return end
        iris_cfg.intensity, iris_cfg.ground = m.i, m.g
        save()
        for k, name in ipairs(INTENSITIES) do if name == iris_cfg.intensity then fact.iris_int = k - 1 end end
        fact.iris_ground = iris_cfg.ground == "plain" and 1 or 0
    end
    -- How strongly the wallpaper's accent is pushed (Subtle, Medium, Bold): it was only a line in iris.json.
    on("iris_int_set", function(k)
        local name = INTENSITIES[math.floor((tonumber(k) or 1) + 0.5) + 1]
        if not name then return end
        iris_cfg.intensity = name
        save()
        show()
        wpl.set_iris(iris_last_wp, iris_cfg.intensity, iris_cfg.ground)       -- kept for this wallpaper (and what one with none of its own takes)
        if iris_cfg.enabled and not iris_cfg.preset and not iris_cfg.palette then follow_wallpaper() elseif iris_last_wp then run_iris(iris_last_wp, true) end
    end)
    -- The ground: the wallpaper's own colour as it is (Tinted), or with its hue taken out so only the accents carry it (Plain).
    on("iris_ground_set", function(k)
        iris_cfg.ground = (math.floor((tonumber(k) or 0) + 0.5) == 1) and "plain" or "tinted"
        save()
        show()
        wpl.set_iris(iris_last_wp, iris_cfg.intensity, iris_cfg.ground)
        if iris_cfg.enabled and not iris_cfg.preset and not iris_cfg.palette then follow_wallpaper() elseif iris_last_wp then run_iris(iris_last_wp, true) end
    end)
end
-- ── Settings > Theme: the font picker ─────────────────────────────────────────────────────────────────────
-- Each theme has a typeface: Space Grotesk on Glass, Audiowide on Retro, or whichever is picked here (`fonts.json`: { glass = name, retro = name }). A
-- scene's font names are fixed, so a different typeface is shown by starting the shell with a font setup (see bin/vitreus-fonts, which the keeper runs):
-- Apply saves the choice and stops the shell, and its keeper starts it again. The dropdown is a window of eight rows (`top`) over the list as the search
-- has narrowed it (`view`); a picture of the chosen typeface (ImageMagick, from its file) is the preview, since a scene can only draw in its own font.
-- The arrows move the choice with the dropdown open or shut, and typing opens it and searches.
do
    local ROWS = 8
    local saved = {}                       -- what the shell is drawn in; a theme with no entry has its default
    local all = { { label = "", value = nil } }       -- the theme's default first, then the installed families, sorted
    local view = all                       -- `all` narrowed by what is typed (the default only while nothing is)
    local query = ""
    local chosen = nil                     -- the family chosen on the page (nil: the theme's default)
    local inuse                            -- the family the running shell is drawn in (set once the choice is read; only a start changes it)
    local top = 0                          -- the first row shown
    local pv_n, pv_token = 0, 0
    local function theme() return vtheme.current().id end
    local function label() return vtheme.current().name end
    local function default_font() return vtheme.font_of(theme()) end
    local function index_of(v)
        for i, e in ipairs(view) do if e.value == v then return i end end
        return nil
    end
    local function rows()
        for i = 0, ROWS - 1 do
            local e = view[top + i + 1]
            fact["font_r." .. i .. ".on"] = e ~= nil
            fact["font_r." .. i .. ".lit"] = e ~= nil and e.value == chosen
            text["font_r." .. i .. ".text"] = e and e.label or ""
        end
        local n = #view
        fact.font_sb_h = math.min(1, ROWS / math.max(n, 1))
        fact.font_sb_y = n > ROWS and top / n or 0
        fact.font_none = n == 0
    end
    local function show()
        all[1].label = require("logic/i18n")()("Default · {font}", { font = default_font() })
        text.font_for = string.upper(require("logic/i18n")()("Font for {name}", { name = label() }))
        text.font_name = chosen or default_font()
        local same = (chosen or default_font()) == inuse
        if same then
            text.font_note = chosen and tr("In use") or require("logic/i18n")()("The default for {name}", { name = label() })
        else
            text.font_note = tr("Not applied yet")
        end
        fact.font_dirty = not same
        rows()
    end
    table.insert(lang_hooks, show)      -- (the family list's line and the note under it are written once, on a change)
    local function narrow()
        if query == "" then
            view = all
        else
            view = {}
            for i = 2, #all do
                if all[i].label:lower():find(query, 1, true) then view[#view + 1] = all[i] end
            end
        end
    end
    local function keep_in_view()
        local i = index_of(chosen)
        if not i then return end
        if i <= top then top = i - 1 elseif i > top + ROWS then top = i - ROWS end
        top = math.max(0, math.min(math.max(0, #view - ROWS), top))
    end
    -- (Both fc programs run with the system's own FONTCONFIG_FILE, not the shell's font setup, which makes "Space Grotesk" the typeface in use and would answer for it.
-- Set through `run`'s own `env`, not by running them under `env -u`: `env` in the permissions would let the logic run any command at all.)
    -- The preview: the typeface's file (fc-match answers with the one the name stands for), drawn as three lines in the text colour.
    local function preview()
        local fam = chosen or default_font()
        local pat = ":family=" .. fam:gsub("[-:,=\\]", "\\%0")
        run("fc-match", { pat, "-f", "%{file}" }, function(file, code)
            if code ~= 0 or not file or file == "" then return end
            local pal = iris_fx.last_pal or iris_fx.saved or {}
            with_dirs(function(d)
                pv_n = pv_n + 1
                local out = d.data .. "/font-preview.png"
                run("magick", { "-background", "none", "-fill", "#ffffff", "-font", file,
                    -- as wide as the card (1775 x 290 is 410 x 84 on `pw`, `pu`), in two columns: a big sample, a sentence and a line of the shell
                    -- on the left; the alphabet, the figures and the signs on the right
                    "(", "-pointsize", "84", "label:Aa Bb Cc 0123", "-size", "1x26", "xc:none", "+size",
                    "-pointsize", "40", "label:The quick brown fox jumps over the lazy dog", "-size", "1x26", "xc:none", "+size",
                    "-pointsize", "32", "label:Settings · 12:45 PM · Wi-Fi 78%",
                    "-gravity", "west", "-background", "none", "-append", "+repage", "-gravity", "northwest", "-extent", "1010x290", "+repage", ")",
                    "(", "+gravity", "-pointsize", "36", "label:ABCDEFGHIJKLM", "-size", "1x10", "xc:none", "+size",
                    "-pointsize", "36", "label:NOPQRSTUVWXYZ", "-size", "1x10", "xc:none", "+size",
                    "-pointsize", "36", "label:abcdefghijklm", "-size", "1x10", "xc:none", "+size",
                    "-pointsize", "36", "label:nopqrstuvwxyz", "-size", "1x10", "xc:none", "+size",
                    "-pointsize", "36", "label:0123456789  ! ? & @ # ( ) / %",
                    "-gravity", "west", "-background", "none", "-append", "+repage", "-gravity", "northwest", "-extent", "765x290", "+repage", ")",
                    "+gravity", "+append", "+repage", out },
                    function(_, c2) if c2 == 0 then text.font_prevurl = out .. "?" .. pv_n end end)
            end)
        end, { env = { FONTCONFIG_FILE = "/etc/fonts/fonts.conf" } })
    end
    -- Each key would start two programs, so the picture is made once the choosing stops.
    local function preview_soon()
        pv_token = pv_token + 1
        local mine = pv_token
        after(250, function() if mine == pv_token then preview() end end)
    end
    local ok, file = pcall(sys.ask, "files.read", "fonts.json", "json")
    if ok and type(file) == "table" then
        for id, family in pairs(file) do
            if type(id) == "string" and type(family) == "string" and family ~= "" then saved[id] = family end      -- by theme id: glass, retro, uwu, cyber, a person's
        end
    end
    chosen = saved[theme()]
    inuse = chosen or default_font()
    show()
    -- A theme was just picked: the picker shows that theme's font (and Apply, if it is not the one in use).
    function fonts_refresh(started_with_stub)
        chosen = saved[theme()]
        if started_with_stub then inuse = chosen or default_font() end      -- the list of themes came after the shell: the font it runs in is the theme's own
        if #all > 0 then
            narrow()
            keep_in_view()
        end
        show()
        preview()
    end
    local SKIP = { "symbol", "emoji", "icon", "awesome", "dingbat", "material", "webdings", "wingdings" }
    run("fc-list", { ":", "family" }, function(out, code)
        if code ~= 0 or not out then return end
        local seen, names = {}, {}
        for line in out:gmatch("[^\n]+") do
            local name = line:match("^([^,:]+)")
            name = name and name:gsub("\\(.)", "%1"):gsub("^%s+", ""):gsub("%s+$", "")      -- fc-list escapes a hyphen: Ari\-W9500
            if name and name ~= "" and not seen[name] and name:sub(1, 1) ~= "." then
                local low, skip = name:lower(), false
                for _, w in ipairs(SKIP) do if low:find(w, 1, true) then skip = true end end
                if not skip then seen[name] = true; names[#names + 1] = name end
            end
        end
        table.sort(names, function(a, b) return a:lower() < b:lower() end)
        local first = all[1]
        all = { first }
        for _, n in ipairs(names) do all[#all + 1] = { label = n, value = n } end
        narrow()
        show()
        preview()
    end, { env = { FONTCONFIG_FILE = "/etc/fonts/fonts.conf" } })
    on("font_open", function()                         -- the dropdown opens with the chosen one in view, and nothing searched for
        query = ""
        text.font_q = ""
        narrow()
        local i = index_of(chosen) or 1
        top = math.max(0, math.min(math.max(0, #view - ROWS), i - 3))
        rows()
    end)
    -- Closing it (by any way) clears the search, so the arrows go through the whole list again.
    -- (A moment later: a row pressed closes the dropdown in the same breath, and its pick must still see the list as the search left it.)
    local is_open = false
    on("fact:font_dd_open", function(open)
        is_open = open and true or false
        if open then return end
        after(120, function()
            if is_open then return end
            if query ~= "" or text.font_q ~= "" then
                query = ""
                text.font_q = ""
                narrow()
                keep_in_view()
                rows()
            end
        end)
    end)
    -- A letter typed with the dropdown shut: it opens with that letter searched for.
    on("font_char", function(code)
        query = string.char(math.floor((tonumber(code) or 97) + 0.5))
        text.font_q = query
        narrow()
        top = 0
        if #view > 0 then chosen = view[1].value end
        show()
        preview_soon()
    end)
    -- What is typed in the box: the list narrows, and the choice is the first name that has it.
    on("text:font_q", function()
        local q = (text.font_q or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
        if q == query then return end
        query = q
        narrow()
        top = 0
        if #view > 0 and not index_of(chosen) then chosen = view[1].value end
        if query ~= "" and #view > 0 then chosen = view[1].value end
        show()
        preview_soon()
    end)
    on("font_scroll", function(w)
        w = tonumber(w) or 0
        top = math.max(0, math.min(math.max(0, #view - ROWS), top - math.floor(w * 3 + 0.5)))
        rows()
    end)
    -- The scrollbar as a handle: `frac` is where the pointer is along the track (0 top, 1 bottom); the thumb's middle goes there.
    on("font_bar", function(frac)
        local n = #view
        if n <= ROWS then return end
        frac = math.max(0, math.min(1, tonumber(frac) or 0))
        top = math.max(0, math.min(n - ROWS, math.floor((frac - ROWS / n / 2) * n + 0.5)))
        rows()
    end)
    -- The arrow keys, Page Up and Down, Home and End: the choice moves in the list as it stands, which follows it.
    on("font_step", function(d)
        d = tonumber(d) or 0
        if #view == 0 then return end
        local i = index_of(chosen) or (d > 0 and 0 or #view + 1)
        i = math.max(1, math.min(#view, i + math.floor(d + 0.5)))
        chosen = view[i].value
        keep_in_view()
        show()
        preview_soon()
    end)
    on("font_pick", function(i)
        local e = view[top + math.floor((tonumber(i) or 0) + 0.5) + 1]
        if not e then return end
        chosen = e.value
        show()
        preview()
    end)
    on("font_apply", function()
        if (chosen or default_font()) == inuse and chosen == saved[theme()] then return end
        if fact.font_applying then return end
        fact.font_applying = true
        after(10000, function() fact.font_applying = false end)      -- if nothing started the shell again, the button is not left stuck
        saved[theme()] = chosen
        pcall(sys.call, "files.write", "fonts.json", saved)
        show()
        -- The lock screen is drawn in the same typeface, so it starts again too, unless the session is locked right now (that would unlock it).
        after(500, function()
            run("pleamar", { "--say", "lockscreen", "get locked" }, function(locked)
                local pat = tostring(locked):match("true") and "(desktop|addons/)" or "(desktop|addons/|lockscreen/lockscreen\\.plm)"
                run("pkill", { "-f", "pleamar --scene .*/vitreus/" .. pat }, function() end)
                -- The shell itself through `bar_fx.restart`, as the Bar page does: killed outright it came back only under a keeper, and one
                -- started by hand was simply gone.
                with_dirs(function(d)
                    run("setsid", { "-f", "sh", "-c", bar_fx.restart, "sh", d.conf .. "/vitreus.plm", d.data .. "/vitreus.log" }, function() end)
                end)
            end)
        end)
    end)
end
-- A wallpaper that Vitreus sets is known at once (see `wp_apply`); this is only for one changed from elsewhere, so it
-- does not need to look often. Every look starts a program (`awww query`): twice a second was most of what the shell
-- launched while doing nothing, and every two seconds was still a third of it: every six.
-- With bin/vitreus-watch running, awww is only asked when its own files change (it keeps one a monitor in its cache folder): `wph.fed`.
-- A change that could not be looked at yet (`wph.dirty`: the picker is open, an add-on is drawing) and a dissolve that is awaited are
-- still looked at every six seconds, and without the watcher every look is, as before.
wph.fed, wph.dirty = false, false
watchd.conf[#watchd.conf + 1] = "tree wp 1000 ~cache/awww"
watchd.subs.wp = function(f)
    wph.fed = f ~= nil
    if f then wph.dirty = true; check_wallpaper() end
end
every(6000, function() if not wph.fed or wph.dirty or wp_pending then check_wallpaper() end end)
check_wallpaper()
-- A video link that stopped (the address it was given expired, the stream dropped) is started again from its link, at most every 30 s while it stays
-- the wallpaper. Not while the picker's cards are trying others (they stop it on purpose).
every(10000, function()
    if not wpv.url(wpv.cur) or wp_prev.on or wpv.next or wpv.stuck == wpv.cur then return end
    if os.time() - (wpv.healed or 0) < 30 then return end
    run("pgrep", { "-x", "mpvpaper" }, function(_, code)
        if code ~= 0 and wpv.url(wpv.cur) and not wp_prev.on then
            wpv.healed = os.time()
            local u = wpv.cur
            if wpv.direct then wpv.direct[u] = nil end
            if wpv.fresh then wpv.fresh[u] = nil end
            -- looked up again first: a link gone dead (private, removed) is dropped, and the wallpaper before it comes back (`wpv.failed`)
            wpv.src(u, function(src)
                if wpv.cur ~= u then return end
                if not src then wpv.failed(u, function() if wpv.cur == u then wpv.drop(u) end end) return end
                wpv.fails[u] = nil
                -- (found, and the player stopped again: a video it cannot play, or no player. Five times running and it is left as the still picture)
                if wpv.tries_of ~= u then wpv.tries_of, wpv.tries = u, 0 end
                wpv.tries = wpv.tries + 1
                if wpv.tries > 5 then wpv.stuck = u return end
                wpv.settle(u, true)
            end)
        elseif code == 0 then
            wpv.tries = 0
        end
    end)
end)
-- A video that was playing comes back with the desktop (awww restores its poster; mpvpaper is not restored by anything).
with_dirs(function(d)
    wpv.frames = d.cache .. "/frames"
    wpv.sock = d.cache .. "/feed.sock"
    local okf, feed = pcall(sys.ask, "files.read", "wallpaper-feed.json", "json")
    wpv.sound = okf and type(feed) == "table" and feed.sound == true
    fact.st_sound = wpv.sound
    local ok, saved = pcall(sys.ask, "files.read", "wallpaper-video.json", "json")
    local f = ok and type(saved) == "table" and saved.path
    if ok and type(saved) == "table" and type(saved.before) == "string" and saved.before ~= "" then wpv.before = saved.before end
    if type(f) == "string" and f ~= "" and wpv.is(f) then
        if not wpv.url(f) then wpv.dir = f:match("^(.*)/[^/]+$") end
        wpv.src(f, function(src)
            -- Not found: at login that is nearly always the network not being up yet, so the link is kept, and the watch above (which starts a
            -- link whose player is not running) asks again every 30 s; it is the one that drops a link really gone (`wpv.failed`).
            if not src then if wpv.url(f) then wpv.cur = f; fact.st_feed = true end check_wallpaper() return end
            wpv.settle(f, true)
            iris_last_wp = nil                       -- awww's poster was taken for the wallpaper before this was known
            check_wallpaper()
        end)
    else
        check_wallpaper()
    end
end)

-- ── Settings: the wallpaper picker ───────────────────────────────────────────────────────
-- The folder is `<Pictures>/Wallpapers` (`xdg-user-dir PICTURES`, else `$HOME/Pictures`). It is listed
-- once and shown sixteen at a time: the scene only ever holds one page of thumbnails, since the folder
-- can hold hundreds of full-size images. Choosing one asks awww to fade to it; the wallpaper watcher
-- above then sees the change, which is also what re-runs Iris.
local WP_PER_PAGE = 16
wh_hook = { active = function() return false end }      -- Wallhaven's view of the gallery (logic/wallhaven.luau) fills in the rest
-- What is remembered of each wallpaper (favourite, left out of the slideshow, how often and when it was put up, its date and size, its Iris) and what the picker's
-- library bar is set to (logic/wp_library.luau). A global: this chunk is at Luau's limit of locals. `wpl.bright` is the picker's, further down.
wpl = require("logic/wp_library")()
-- bin/vitreus-wallscan (logic/wallscan.luau): the wallpapers read by one program instead of an ImageMagick each. `wsc.scan` answers nil where it
-- cannot (not installed, a picture it does not read), and ImageMagick is asked as before.
wsc = require("logic/wallscan")()
fact.wp_dark = wpl.view().dark == true
local wp_files = {}
local wp_view = {}                        -- wp_files narrowed by the colour filter: what the gallery pages over
local wp_page = 0
local wp_cur = nil
local wp_dir = nil
-- A wallpaper's name where it is shown, with the folders inside the wallpaper folder ("live/sea.mp4"): two of one name in two of them differ.
function wpr.rel(f)
    if type(f) ~= "string" then return "" end
    if wp_dir and f:sub(1, #wp_dir + 1) == wp_dir .. "/" then return f:sub(#wp_dir + 2) end
    return f:match("([^/]+)$") or f
end
-- What a picture made from a wallpaper is kept by: its name, and for one in a folder inside the wallpaper folder that folder's short hash too
-- (by the name alone, two of one name shared a picture). One right in the folder keeps the name it always had.
function wpr.key(f)
    local parent, name = f:match("^(.*)/([^/]+)$")
    if not parent then return f end
    if parent == wp_dir then return name end
    return hash(parent) .. "-" .. name
end
local clock_seed = 1

sys.watch("clock", function(c)
    clock_seed = ((c.day * 24 + c.hour) * 60 + c.minute) * 60 + c.second
end)

local function wp_pages() return math.max(1, math.ceil(#wp_view / WP_PER_PAGE)) end

-- ── colour filter ──────────────────────────────────────────────────────────────────────────────────────
-- Each wallpaper is tagged with every colour it really has, not the one that covers the most. (Keeping
-- only that one, a dark night scene with neon signs is then just "black": the red, orange and pink that
-- make it what it is never count. Counting every bucket with a few percent of the area is no better: the haze
-- and tan of a landscape then make it "orange".) ImageMagick reduces it to 32 colours, each is put in a bucket
-- (red, orange, ... black) and the areas are added up. A hue bucket is a tag when
--   · it covers a lot (15 %): a dark blue night is blue, however dim, or
--   · 3 % of the picture is VIVID in it (saturation and value both 0.4 or more): neon and flame count, haze does not;
--   · for pink only, 3 % is enough of a soft, pale magenta (saturation 0.12): a glow reads as pink at a saturation
--     where a tan would not read as orange.
-- Black, white, gray and brown, which are about area, need 5 %. Once each, in the background, kept in
-- `wallpaper-colors.json`. The filter, Random and the slideshow all work on what the filter leaves.
local WP_BUCKETS = { "red", "orange", "yellow", "green", "cyan", "blue", "purple", "pink", "brown", "white", "gray", "black" }
local WP_TAG_SHARE = 0.03
local WP_RULE = 3                          -- which rule made the tags in the file: an older file is read again
local wp_tags = {}                        -- path -> { bucket, ... }, the biggest first
local wp_filter = nil                     -- a bucket name, or nil for every wallpaper
local wp_analysing = 0                    -- how many are still waiting to be tagged

local function wp_bucket(r, g, b)         -- 0..255 each; answers the bucket, the saturation and the value
    r, g, b = r / 255, g / 255, b / 255
    local mx, mn = math.max(r, g, b), math.min(r, g, b)
    local v, d = mx, mx - mn
    local sat = mx == 0 and 0 or d / mx
    local h = 0
    if d > 0 then
        if mx == r then h = ((g - b) / d) % 6
        elseif mx == g then h = (b - r) / d + 2
        else h = (r - g) / d + 4 end
        h = h * 60
    end
    local bucket
    if v < 0.16 then bucket = "black"
    elseif sat < 0.10 then bucket = v > 0.85 and "white" or "gray"
    -- brown is a dark, only moderately saturated orange; a saturated dark red still reads as red
    elseif h >= 10 and h <= 50 and v >= 0.15 and v <= 0.55 and sat >= 0.20 and sat <= 0.75 then bucket = "brown"
    elseif h < 15 or h >= 345 then bucket = "red"
    elseif h < 45 then bucket = "orange"
    elseif h < 65 then bucket = "yellow"
    elseif h < 170 then bucket = "green"
    elseif h < 200 then bucket = "cyan"
    elseif h < 255 then bucket = "blue"
    elseif h < 290 then bucket = "purple"
    else bucket = "pink" end
    return bucket, sat, v
end

local function wp_count_text()
    local n = #wp_files
    local t = (wp_filter or wpl.active()) and require("logic/i18n")()("{n} of {total}", { n = #wp_view, total = n })
        or require("logic/i18n")()("{n} wallpapers", { n = n })
    if wp_analysing > 0 then t = require("logic/i18n")()("{list} · reading colours", { list = t }) end
    text.wp_count = t
end

-- What the gallery, Random and the slideshow work on: the folder, narrowed by the colour swatch and by the picker's library bar (kind, shape, favourites, folder).
local function wp_rebuild_view()
    if wp_filter or wpl.active() then
        wp_view = {}
        for _, f in ipairs(wp_files) do
            local keep = wpl.keep(f, wpr.rel(f), wpv.is(f) and true or false, false)
            if keep and wp_filter then
                keep = false
                for _, tag in ipairs(wp_tags[f] or {}) do
                    if tag == wp_filter then keep = true break end
                end
            end
            if keep then wp_view[#wp_view + 1] = f end
        end
    else
        wp_view = wp_files
    end
    wp_count_text()
end

local wp_load_tags                        -- set below, once the analysis is defined
local wp_picker_start = function() if wph.tags_go then wph.tags_go() end end   -- the picker takes this over, further down: it builds as soon as the folder is listed (and starts the colour tags, `wph.tags_go`, when it has read what it lacks)

-- Thumbnails are cropped to exactly 16:9 by ImageMagick into a cache folder (`$XDG_CACHE_HOME/pleamar/
-- vitreus/wp`, else under `$HOME/.cache`), once each: every tile the scene draws is then the same shape and
-- size with the same corners, and a full-size wallpaper is never decoded just to fill a small tile. The
-- wallpaper in use gets a bigger crop (`p`) for the preview card. nil = not made, "busy", true, false.
local wp_made = {}
local wp_cache = nil

-- (with its folder's short hash, as the posters: a picture of the same name in another folder showed this one's thumbnail)
local function crop_path(f, kind)
    if wpv.url(f) then return wp_cache .. "/stream-" .. hash(f) .. "." .. kind .. ".jpg" end
    return wp_cache .. "/" .. hash(f:match("^(.*)/") or "") .. "-" .. (f:match("([^/]+)$") or f) .. "." .. kind .. ".jpg"
end

-- Make whichever of `files` has no cropped copy yet, then call `done`.
-- A video link that has stopped being the wallpaper is forgotten: its frames (the poster) and every thumbnail of it are deleted, and what yt-dlp found for it
-- is let go; nothing remembers it. (wallpaper-video.json is written again by `wpv.settle`.)
function wpv.forget(u)
    if wpv.fresh then wpv.fresh[u] = nil end
    if wpv.direct then wpv.direct[u] = nil end
    if wpv.early then wpv.early[u] = nil end
    if wp_cache then for _, k in ipairs({ "t", "p", "v", "c" }) do wp_made[crop_path(u, k)] = nil end end
    local args = {}
    if wpv.frames then args[#args + 1] = wpv.frames end
    if wp_cache then args[#args + 1] = wp_cache end
    if #args == 0 then return end
    -- (`*-stream-*.jpg.*`: thumbnails made of a link's frame itself, when the watcher saw it after the link was gone)
    -- (this link's only, by the name its frame has: `stream-*` took the poster and thumbnails of the link that had just replaced it too)
    local stem = "stream-" .. hash(u)
    for _, a in ipairs({ "-maxdepth", "1", "(", "-name", stem .. "*", "-o", "-name", "*-" .. stem .. ".jpg.*", ")", "-delete" }) do args[#args + 1] = a end
    run("find", args, function() end)
end
local function wp_crop(files, kind, w, h, done)
    local todo = {}
    for _, f in ipairs(files) do
        if wp_made[crop_path(f, kind)] == nil then todo[#todo + 1] = f end
    end
    if #todo == 0 then done() return end
    local left = #todo
    for _, f in ipairs(todo) do
        local out = crop_path(f, kind)
        wp_made[out] = "busy"
        wpv.src(f, function(src)
        if not src then wp_made[out] = false; left = left - 1; if left == 0 then done() end return end
        -- `jpeg:size` lets the decoder shrink while it reads (a 4K picture is not decoded whole to make a thumbnail), and one
        -- thread each keeps a page of these from taking every core.
        local args = { "-limit", "thread", "1", "-define", "jpeg:size=" .. (w * 2) .. "x" .. (h * 2), src .. "[0]",
                       "-auto-orient", "-thumbnail", w .. "x" .. h .. "^", "-gravity", "center",
                       "-extent", w .. "x" .. h, "-quality", "88", out }
        run("magick", args, function(_, code)
            wp_made[out] = code == 0
            left = left - 1
            if left == 0 then done() end
        end)
        end)
    end
end

local function wp_show_page()
    if wh_hook.active() then return end           -- (the gallery is showing Wallhaven's results)
    local rows, sel, ask = {}, -1, -1
    for i = 1, WP_PER_PAGE do
        local f = wp_view[wp_page * WP_PER_PAGE + i]
        if not f then break end
        local t = crop_path(f, "t")
        rows[i] = { thumb = wp_made[t] == true and t or (wpv.is(f) and "" or f) }
        if f == wp_cur then sel = i - 1 end
        if wp_delq and wp_delq.asked == f then ask = i - 1 end
    end
    model.wps = rows
    fact.wp_sel = sel
    fact.wp_ask = ask
    text.wp_pager = string.format("%d / %d", wp_page + 1, wp_pages())
end

local function wp_refresh()
    if wp_page >= wp_pages() then wp_page = wp_pages() - 1 end
    if wp_page < 0 then wp_page = 0 end
    if not wp_cache then return end
    local page, on = wp_page, {}
    for i = 1, WP_PER_PAGE do
        local f = wp_view[wp_page * WP_PER_PAGE + i]
        if f then on[#on + 1] = f end
    end
    wp_crop(on, "t", 260, 146, function()
        if page == wp_page then wp_show_page() end
    end)
end

wp_on_change = function(path)
    wp_cur = path
    if wsw_note then wsw_note(path) end      -- one wallpaper per workspace: the workspace in view keeps it (logic/ws_wallpaper.luau)
    text.wp_name = (wpv.url(path) and wp_stream_name(path)) or wpr.rel(path)
    if wp_cache then
        wp_crop({ path }, "p", 320, 180, function()
            if wp_cur == path then
                local pp = crop_path(path, "p")
                text.wp_curpath = wp_made[pp] == true and pp or (wpv.is(path) and "" or path)
            end
        end)
    else
        text.wp_curpath = wpv.is(path) and "" or path
    end
    for i, f in ipairs(wp_view) do
        if f == path then wp_page = (i - 1) // WP_PER_PAGE break end
    end
    wp_refresh()
end

-- The hexagon dissolve is a scene of its own (wptrans). It is told what was picked, and where on the screen (pixels from the top left),
-- and it has awww switch to the picture itself once it covers the screen. When it is not running there is no answer, and `fail_fn` has
-- awww do the change with a transition of its own.
local function wp_hex(path, x, y, ok_fn, fail_fn, cen)
    local function say(cmd, fn) run("pleamar", { "--say", "wptrans", cmd }, fn) end
    say("text target " .. path, function(_, code)
        if code ~= 0 then fail_fn() return end
        wp_pending, wp_pending_until = path, os.time() + 8
        run("pleamar", { "--say", "wptrans", "fact ox " .. x, "fact oy " .. y, "fact tkind " .. wtr.kind, "fact tcen " .. (cen and "true" or "false"),
                         "fact dur " .. wtr.PICK[wtr.kind + 1], "emit go" }, function() ok_fn() end)
    end)
end

-- The dissolve says when it is over (awww shows the new picture): the video that goes with it starts now, not at the watcher's next look.
on("wp_hex_done", function()
    wp_pending = nil
    wpv.flush()
    -- the parallax was held off for a video and a picture came through the dissolve: it comes back (wptrans asks awww, which already shows it)
    if para_fx.held and not wpv.cur then para_fx.tell() end
end)

-- `how`: awww's transition flags. `hex`, `{ x =, y = }`: the dissolve from that point instead (the wallpaper picker's).
-- `quiet`: a try, not a change: no video, no colours (Iris), and the wallpaper in use is not changed (the cards' live preview).
local function wp_apply(path, how, started, hex, quiet)
    -- `src`: the picture awww is given: the wallpaper itself, or a video's poster (made first, once)
    wpv.src(path, function(src)
        -- (no picture: whoever waits is still told, or the picker's try stayed on and the watcher never looked at the wallpaper again)
        if not src then if started then started() end return end
        -- `pic`: what awww is given: `src`, or the picture the add-on that frames wallpapers made of it (a quick try from the cards is never sent: it can take seconds)
        local function show(pic)
            local function by_awww()
                local args = { "img", pic }
                for _, a in ipairs(how or { "--transition-type", "fade", "--transition-duration", "0.8" }) do args[#args + 1] = a end
                run("awww", args, function()
                    if not quiet then wpv.settle(path) end
                    if started then started() end     -- `started`: awww has the picture, the change is under way
                end)
            end
            -- The parallax draws its own copy of the wallpaper over awww's: it is told at once which picture is coming (a try from the cards too), or the old
            -- one would cover the change. (The dissolve hands its own picture over itself.)
            -- A video through the dissolve is told before it starts: at its end the dissolve lays the parallax's still of the poster over the
            -- wallpaper, which covered mpvpaper a few frames in (the video looked frozen).
            if not hex or wpv.is(path) then
                -- (how long awww's own change takes: the parallax plays it on its picture for as long)
                local h, dur = how or { "--transition-duration", "0.8" }, 0.8
                for i, a in ipairs(h) do
                    if a == "--transition-duration" then dur = tonumber(h[i + 1]) or dur end
                    if a == "--transition-type" and h[i + 1] == "none" then dur = 0; break end
                end
                para_fx.tell(pic, wpv.is(path), dur)
            end
            if hex then
                -- the video (or the stop of the one playing) waits for the end of the dissolve: see `wp_hex_done`
                wp_hex(pic, hex.x, hex.y, function() wpv.next = { path }; if started then started() end end, by_awww, hex.cen)
            else
                by_awww()
            end
        end
        -- (a request an add-on is still working on when a newer one comes is dropped, and says `started` so whoever waits for it is not left waiting)
        if quiet or not wph.frame then show(src) else wph.frame(path, src, show, function() if started then started() end end) end
        if quiet then return end
        wpl.applied(path)                    -- (the library: how often and when it was put up, for the picker's "Recent")
        wp_on_change(path)
        -- The path is known: Iris starts now, while the fade plays, not when the watcher next notices the
        -- change. Marking it seen stops the watcher running it a second time.
        lens_image(src)
        if iris_last_wp ~= path then
            iris_last_wp = path
            if wpl_iris then wpl_iris(path) end      -- the intensity and ground this wallpaper was given, before its colours are worked out
            run_iris(src, not (iris_cfg.enabled and not iris_cfg.preset and not iris_cfg.palette))      -- a named palette or the greys: only the Theme card follows
        end
    end)
end

-- Tag every wallpaper that has no colour yet, three at a time so the shell stays quick.
local function wp_tags_write()
    local out = { rule = WP_RULE }
    for path, tags in pairs(wp_tags) do out[path] = tags end
    pcall(sys.call, "files.write", "wallpaper-colors.json", out)
end

local WP_NEUTRAL = { black = true, white = true, gray = true, brown = true }

-- A wallpaper's colour tags, from a 32-colour histogram of the whole picture (ImageMagick's, or bin/vitreus-wallscan's in the same words).
function wph.tag_from(f, out)
            local area, vivid, soft_pink, total = {}, {}, 0, 0
            for count, r, g, b in out:gmatch("(%d+):%s*%(%s*([%d%.]+)%s*,%s*([%d%.]+)%s*,%s*([%d%.]+)") do
                local n = tonumber(count)
                local bk, sat, val = wp_bucket(tonumber(r), tonumber(g), tonumber(b))
                area[bk] = (area[bk] or 0) + n
                total = total + n
                if sat >= 0.40 and val >= 0.40 then vivid[bk] = (vivid[bk] or 0) + n end
                if bk == "pink" and sat >= 0.12 and val >= 0.25 then soft_pink = soft_pink + n end
            end
            local order = {}
            for bk in pairs(area) do order[#order + 1] = bk end
            table.sort(order, function(x, y) return area[x] > area[y] end)
            local tags = {}
            for _, bk in ipairs(order) do
                local share, live = area[bk] / total, (vivid[bk] or 0) / total
                local keep
                if WP_NEUTRAL[bk] then
                    keep = share >= 0.05
                else
                    keep = share >= 0.15 or live >= WP_TAG_SHARE or (bk == "pink" and soft_pink / total >= WP_TAG_SHARE)
                end
                if keep then tags[#tags + 1] = bk end
            end
            if #tags == 0 and order[1] then tags[1] = order[1] end
            if #tags > 0 then wp_tags[f] = tags end
end

local function wp_analyse_one(f, done)
  wpv.src(f, function(src)
    if not src then done() return end
    wsc.scan(src, nil, function(_, whole)
        if whole then wph.tag_from(f, whole); done() return end
        run("magick", { src .. "[0]", "-thumbnail", "100x100", "-colors", "32", "-format", "%c", "histogram:info:" }, function(out, code)
            if code == 0 and out then wph.tag_from(f, out) end
            done()
        end)
    end)
  end)
end

local function wp_analyse_missing()
    -- (the picker's own reading of a new wallpaper gives its tags too, `wph.tags_new`: kept now, and the page told)
    if wph.tags_new then
        wph.tags_new = false
        wp_tags_write()
        if wp_filter then wp_rebuild_view(); wp_refresh() end
    end
    local todo = {}
    for _, f in ipairs(wp_files) do
        if wp_tags[f] == nil then todo[#todo + 1] = f end
    end
    wp_analysing = #todo
    wp_count_text()
    if #todo == 0 then return end
    -- (each listing of the folder started another of these beside the one still going: a pump that is no longer the newest stops)
    wph.an_gen = (wph.an_gen or 0) + 1
    local mine = wph.an_gen
    local nexti, active, finished = 1, 0, 0
    local function pump()
        if mine ~= wph.an_gen then return end
        while nexti <= #todo and active < wsc.wide(3) do
            local f = todo[nexti]
            nexti = nexti + 1
            active = active + 1
            wp_analyse_one(f, function()
                if mine ~= wph.an_gen then return end
                active = active - 1
                finished = finished + 1
                wp_analysing = #todo - finished
                if finished % 8 == 0 or wp_analysing == 0 then
                    wp_tags_write()
                    if wp_filter then
                        wp_rebuild_view()
                        wp_refresh()
                    else
                        wp_count_text()
                    end
                end
                pump()
            end)
        end
    end
    pump()
end
-- Started by the picker (`start`, further down) once it has read the wallpapers it lacks: with bin/vitreus-wallscan that one reading gives the tags
-- too, so only what it did not read is left for this one. It was started beside it, and every new wallpaper was decoded twice.
wph.tags_go = wp_analyse_missing

wp_load_tags = function()
    local ok, saved = pcall(sys.ask, "files.read", "wallpaper-colors.json", "json")
    if ok and type(saved) == "table" and saved.rule == WP_RULE then
        for path, tags in pairs(saved) do
            if type(tags) == "table" then wp_tags[path] = tags end
        end
    end
    wp_rebuild_view()
end

local function wp_load()
    with_dirs(function(d)
        run("xdg-user-dir", { "PICTURES" }, function(out)
            local pics = ((out or ""):gsub("%s+$", ""))
            -- With no user-dirs config xdg-user-dir answers with the home folder itself: then it is ~/Pictures.
            if pics == "" or pics == d.home then pics = d.home .. "/Pictures" end
            wp_dir = pics .. "/Wallpapers"
            -- Settings > Wallpaper can point it elsewhere (wallpaper-dir.json): "~" is the home folder.
            local okd, saved = pcall(sys.ask, "files.read", "wallpaper-dir.json", "json")
            if okd and type(saved) == "table" then
                if type(saved.dir) == "string" and saved.dir ~= "" then wp_dir = saved.dir end
                wpr.deep = saved.recursive == true
            end
            wpv.dir = wp_dir
            local shown = wp_dir
            if shown:sub(1, #d.home) == d.home then shown = "~" .. shown:sub(#d.home + 1) end
            text.wp_dirtext = shown
            text.wp_dirpath = wp_dir
            wp_cache = d.cache
            run("mkdir", { "-p", d.cache }, function() end)
            wpr.list(wp_dir, function(list)
                -- (a folder that is not there is an empty one: left as it was, the page named the new folder over the old one's pictures)
                wp_files = {}
                for _, path in ipairs(list) do
                    local ext = path:match("%.(%w+)$")
                    ext = ext and ext:lower()
                    if ext == "jpg" or ext == "jpeg" or ext == "png" or ext == "webp" or ext == "gif" or ext == "bmp" or wpv.exts[ext] then
                        wp_files[#wp_files + 1] = path
                    end
                end
                wp_rebuild_view()
                if wp_cur then wp_on_change(wp_cur) else wp_refresh() end
                wp_load_tags()
                wp_picker_start()
            end)
        end)
    end)
end

-- The folder is chosen in the browser (the dashboard picture's: FACE lists and walks folders): "Use this folder" keeps the one being looked at, "Default" goes back
-- to <Pictures>/Wallpapers. A folder that is kept is saved in wallpaper-dir.json and listed at once.
local function wp_dir_use(want)
    with_dirs(function(d)
        if want:sub(1, 1) == "~" then want = d.home .. want:sub(2) end
        if want == "" then
            pcall(sys.call, "files.write", "wallpaper-dir.json", { dir = "", recursive = wpr.pick })
            wp_page = 0
            wp_load()
            return
        end
        run("test", { "-d", want }, function(_, code)
            if code ~= 0 then
                local shown = text.wp_dirtext
                text.wp_dirtext = tr("No such folder")
                after(2500, function() text.wp_dirtext = shown end)
                return
            end
            pcall(sys.call, "files.write", "wallpaper-dir.json", { dir = want, recursive = wpr.pick })
            wp_page = 0
            wp_load()
        end)
    end)
end
on("wp_dir_browse", function()
    wpr.pick = wpr.deep
    fact.wp_deep = wpr.pick
    FACE.vid = false
    local h = FACE.home()
    local start = wp_dir or (h ~= "" and (h .. "/Pictures") or "")
    if start ~= "" then FACE.load(start) end
end)
on("wp_dir_choose", function() if FACE.dir ~= "" then wp_dir_use(FACE.dir) end end)
on("wp_dir_default", function() wp_dir_use("") end)
on("wp_recursive_toggle", function()
    -- (only the switch: the browser shows another folder than the one in use, so the folder in use is not listed again under it)
    wpr.pick = not wpr.pick
    fact.wp_deep = wpr.pick
end)
on("wp_pick", function(i)
    if wh_hook.active() then wh_hook.pick(i) return end
    local f = wp_view[wp_page * WP_PER_PAGE + i + 1]
    if f then wp_apply(f) end
end)
-- The bin in a gallery thumbnail's corner (not Wallhaven's results, nor the wallpaper in use: the scene does not offer it there). The first press asks, and the
-- thumbnail says so for 4 s; the second sends the picture to the trash (`gio trash`, so it can be put back; without it, into removed-wallpapers/ in the data
-- folder), and the folder is listed again. (`wp_delq` is a global table: this file is at Luau's limit of locals.)
wp_delq = { asked = nil, undo = {} }      -- (`undo`: what was sent away, newest last: { orig = where it was, kept = where it went if not to the trash })
local function wp_undo_arm()                  -- the Undo pill stays for 10 s after the last deletion, then the list is let go (the files stay in the trash)
    fact.wp_undo = #wp_delq.undo > 0
    -- (which arming this is, not how long the list is: delete, Undo, delete again left the first timer finding the same length and taking the pill away early)
    wp_delq.gen = (wp_delq.gen or 0) + 1
    local g = wp_delq.gen
    after(10000, function() if wp_delq.gen == g and #wp_delq.undo > 0 then wp_delq.undo = {}; fact.wp_undo = false end end)
end
wp_delq.arm = wp_undo_arm
wp_delq.reload = function() wp_load() end
-- (the picker's Delete sends one away through this too)
function wp_delq.trash(f)
    run("gio", { "trash", f }, function(_, code)
        if code == 0 then
            wp_delq.undo[#wp_delq.undo + 1] = { orig = f }
            wp_delq.arm()
            wp_delq.reload()
            return
        end
        with_dirs(function(d)
            local dest = d.data .. "/removed-wallpapers"
            run("mkdir", { "-p", dest }, function()
                run("mv", { "-f", f, dest .. "/" }, function()
                    wp_delq.undo[#wp_delq.undo + 1] = { orig = f, kept = dest .. "/" .. f:match("[^/]+$") }
                    wp_delq.arm()
                    wp_delq.reload()
                end)
            end)
        end)
    end)
end
on("wp_del", function(i)
    if wh_hook.active() then return end
    local f = wp_view[wp_page * WP_PER_PAGE + (tonumber(i) or -1) + 1]
    if not f or f == wp_cur then return end
    if wp_delq.asked ~= f then
        wp_delq.asked = f
        wp_show_page()
        after(4000, function() if wp_delq.asked == f then wp_delq.asked = nil; wp_show_page() end end)
        return
    end
    wp_delq.asked = nil
    wp_delq.trash(f)
end)
-- Undo: puts the last picture sent away back where it was (from the trash with `gio move`, found by the path it came from; or out of removed-wallpapers/).
on("wp_undo_do", function()
    local e = table.remove(wp_delq.undo)
    fact.wp_undo = #wp_delq.undo > 0
    if not e then return end
    if e.kept then
        run("mv", { "-n", e.kept, e.orig }, function() wp_load() end)
        return
    end
    run("gio", { "list", "-a", "trash::orig-path", "-u", "trash:///" }, function(out)
        for line in (out or ""):gmatch("[^\n]+") do
            local uri, path = line:match("^([^\t]+)\t.-trash::orig%-path=(.+)$")
            if uri and path == e.orig then
                run("gio", { "move", uri, e.orig }, function() wp_load() end)
                return
            end
        end
    end)
end)
on("wp_prev", function()
    if wh_hook.active() then wh_hook.prev() return end
    wp_page = wp_page - 1
    if wp_page < 0 then wp_page = wp_pages() - 1 end
    wp_refresh()
end)
on("wp_next", function()
    if wh_hook.active() then wh_hook.next() return end
    wp_page = wp_page + 1
    if wp_page >= wp_pages() then wp_page = 0 end
    wp_refresh()
end)
-- Seeded once, here, from the time: seeding on every pick from the clock service's time (which only changes now and then) gave the same
-- number to every press in between, so Random flipped between two wallpapers.
math.randomseed(os.time())
-- A random one from what the filters leave, never the one already in use. `auto`: the slideshow's own pick, which leaves out the wallpapers marked so in the picker
-- ("Skip in slideshow") and, with "Darker at night" on, keeps to the dark ones at night (Night mode on, or from nine to six), when there are at least three.
local function wp_random_pick(auto)
    local pool = wp_view
    if auto then
        local keep = {}
        for _, f in ipairs(pool) do if not wpl.is(f, "skip") then keep[#keep + 1] = f end end
        pool = keep
        if wpl.view().dark and wpl.bright then
            local hour = os.date("*t").hour
            if fact.night_on == true or hour >= 21 or hour < 6 then
                local dark = {}
                for _, f in ipairs(pool) do
                    local v = wpl.bright(f)
                    if v and v < 0.36 then dark[#dark + 1] = f end
                end
                if #dark >= 3 then pool = dark end
            end
        end
    end
    if #pool == 0 or (#pool == 1 and pool[1] == wp_cur) then return nil end
    local f
    repeat f = pool[math.random(1, #pool)] until f ~= wp_cur
    return f
end
-- A video link that cannot be played any more (made private, offline, removed): it stops being the wallpaper, and the one it replaced comes back
-- (`wpv.before`), or a random one when that is not known; changing it forgets the link (`wpv.settle`, then `wpv.forget`).
-- A link that could not be looked up is only gone when the network is there and it has failed three times running: with no network (a login
-- before the Wi-Fi, a resume, a cable out) every link fails, and a good one was dropped for good.
wpv.fails = {}
function wpv.failed(u, dead)
    run("nmcli", { "-t", "networking", "connectivity" }, function(out, code)
        if code ~= 0 or not (out or ""):match("full") then return end
        wpv.fails[u] = (wpv.fails[u] or 0) + 1
        if wpv.fails[u] >= 3 then wpv.fails[u] = nil; dead() end
    end)
end
function wpv.drop(u)
    if wpv.cur ~= u then wpv.forget(u) return end
    local back = wpv.before
    wpv.before = nil
    if not back or back == "" or wpv.url(back) then back = wp_random_pick() end
    if back then wp_apply(back) else wpv.settle(nil); wpv.forget(u) end
end
on("wp_random", function()
    local f = wp_random_pick()
    if f then wp_apply(f) end
end)

-- A colour swatch: filters the gallery, Random and the slideshow to it; the lit one, pressed again, clears it.
on("wp_filter_set", function(i)
    local name = WP_BUCKETS[i + 1]
    wp_filter = (name ~= nil and wp_filter ~= name) and name or nil
    fact.wp_filter = wp_filter and i or -1
    wp_page = 0
    wp_rebuild_view()
    wp_refresh()
end)

-- ── slideshow ────────────────────────────────────────────────────────────────────────────────────────
-- A timer that puts a random wallpaper (from what the filter leaves) on every so many minutes. The setting
-- is kept in `wallpaper.json`. A wallpaper change re-runs Iris, so the palette follows.
local WP_STEPS = { 1, 2, 5, 10, 15, 30, 60, 120, 240, 480 }
local wp_show, wp_mins, wp_next = false, 5, 0

-- A video from a link (the field under the picker's cards) holds the slideshow while it plays: its countdown starts again in full once something else is
-- the wallpaper. A video file from the folder does not.
function wpv.held_show() return wpv.url(wpv.cur) end
local function wp_show_save()
    pcall(sys.call, "files.write", "wallpaper.json", { slideshow = wp_show, minutes = wp_mins })
end
local function wp_show_refresh()
    fact.wp_show = wp_show
    text.wp_mins_text = wp_mins < 60 and require("logic/i18n")()("{n} min", { n = wp_mins })
        or (wp_mins == 60 and tr("1 hour") or require("logic/i18n")()("{n} hours", { n = wp_mins // 60 }))
    if wp_show and wpv.held_show() then
        text.wp_show_sub = tr("Paused while a video link plays")
    elseif wp_show then
        local r = math.max(0, wp_next - os.time())
        if r >= 3600 then
            text.wp_show_sub = require("logic/i18n")()("Next change in {time}", { time = string.format("%d:%02d:%02d", r // 3600, (r % 3600) // 60, r % 60) })
        else
            text.wp_show_sub = require("logic/i18n")()("Next change in {time}", { time = string.format("%d:%02d", r // 60, r % 60) })
        end
    else
        text.wp_show_sub = tr("Puts a random wallpaper on, on a timer")
    end
end

do
    local ok, saved = pcall(sys.ask, "files.read", "wallpaper.json", "json")
    if ok and type(saved) == "table" then
        wp_show = saved.slideshow == true
        if type(saved.minutes) == "number" and saved.minutes >= 1 then wp_mins = saved.minutes end
    end
    if wp_show then wp_next = os.time() + wp_mins * 60 end
    wp_show_refresh()
end

-- Parallax: the wallpaper leans away from the mouse. The wallpaper's own layer draws it (wptrans/: the picture, a little larger than the screen, over
-- awww's); this keeps the switch (`parallax.json`) and tells that scene whether it is wanted and which picture awww shows. Not while a video is the
-- wallpaper: mpvpaper's is the picture then. A global: this chunk is at Luau's limit of locals.
para_fx = { on = false, amt = 40, mode = 1, due = false, held = false }       -- `amt`: pixels at the screen's edge (10 to 120); `mode`: 0 tight, 1 smooth, 2 floaty
do
    local ok, saved = pcall(sys.ask, "files.read", "parallax.json", "json")
    if ok and type(saved) == "table" then
        para_fx.on = saved.on == true
        if type(saved.amt) == "number" then para_fx.amt = math.max(10, math.min(120, saved.amt)) end
        if saved.mode == 0 or saved.mode == 1 or saved.mode == 2 then para_fx.mode = saved.mode end
    end
end
function para_fx.refresh()
    fact.wp_para = para_fx.on
    fact.wp_para_lv = (para_fx.amt - 10) / 110
    fact.wp_para_mode = para_fx.mode
    text.wp_para_text = para_fx.amt .. " px"
end
para_fx.refresh()
function para_fx.save() pcall(sys.call, "files.write", "parallax.json", { on = para_fx.on, amt = para_fx.amt, mode = para_fx.mode }) end
-- Strength and Motion, to the scene: by themselves (a slider being dragged says it at most every 80 ms, and the picture is not made again).
function para_fx.look()
    if para_fx.due then return end
    para_fx.due = true
    after(80, function()
        para_fx.due = false
        run("pleamar", { "--say", "wptrans", "fact para_amt " .. para_fx.amt, "fact para_mode " .. para_fx.mode }, function() end)
        para_fx.save()
    end)
end
-- `pic`: what awww is showing or about to show, when it is known (else the scene asks awww). `video`: that picture is a video's poster.
-- `dur`: the change is played on the parallax's own picture, a fade of that many seconds (the one awww would have played under it, unseen); none: it is just shown.
function para_fx.tell(pic, video, dur, kind)
    local want = para_fx.on and not video and not (pic == nil and wpv.cur)
    para_fx.held = para_fx.on and not want          -- on, but kept off for a video
    run("pleamar", { "--say", "wptrans", "fact para_amt " .. para_fx.amt, "fact para_mode " .. para_fx.mode, "text pwall " .. (pic or ""),
                     "fact para_want " .. (want and "true" or "false"), "fact ptr_dur " .. string.format("%.2f", tonumber(dur) or 0), "fact ptr_kind " .. (kind or 0), "emit para_set" }, function() end)
end
on("wp_para_toggle", function()
    para_fx.on = not para_fx.on
    para_fx.refresh()
    para_fx.save()
    para_fx.tell()
end)
-- The strength's write path, shared by the slider and by the field (pages/wallpaper.plm): a level (0 to 1) to even pixels (10 to 120).
function para_fx.strength_set(t)
    para_fx.amt = math.floor((10 + 110 * math.max(0, math.min(1, tonumber(t) or 0))) / 2 + 0.5) * 2
    para_fx.refresh()
    para_fx.look()
end
on("wp_para_lv_set", function(t) para_fx.strength_set(t) end)
on("wp_para_mode_set", function(i)
    i = math.floor((tonumber(i) or 1) + 0.5)
    if i < 0 or i > 2 then return end
    para_fx.mode = i
    para_fx.refresh()
    para_fx.look()
end)
on("para_ask", function() para_fx.tell() end)
-- The strength's number is also a field: pressing it turns the value into one, so the pixels can be typed as they are
-- (pages/wallpaper.plm). It opens empty, with what the row reads now as its placeholder, and Enter keeps what was typed:
-- the number is held to 10 to 120 pixels and written through the same path as a drag (`para_fx.strength_set`).
do
    on("wp_num_open", function()
        text.wp_num_ph = text.wp_para_text         -- what the row reads now, said while the field is empty
        text.wp_num_seen = text.wp_num_ph          -- what the field shows now, measured to keep it at the right edge
        text.wp_num_in = ""
        fact.wp_num_edit = 1
        focus("wp_num_in")
    end)
    on("wp_num_close", function()
        if fact.wp_num_edit > 0.5 then focus(); fact.wp_num_edit = 0 end
    end)
    on("text:wp_num_in", function(v)
        v = (v or ""):gsub("%D", "")                       -- digits only
        if #v > 5 then v = v:sub(1, 5) end                 -- at most 5 digits
        v = v:gsub("^0+(%d)", "%1")                        -- leading zeros go, but a lone 0 stays: zero is a value
        if v ~= text.wp_num_in then text.wp_num_in = v end
        text.wp_num_seen = if v ~= "" then v else text.wp_num_ph
    end)
    on("submit:wp_num_in", function(v)
        local digits = (v or ""):gsub("%D", "")      -- `gsub` gives two values: the text, and how many it changed
        local n = tonumber(digits)
        if n and fact.wp_num_edit > 0.5 then
            para_fx.strength_set((math.max(10, math.min(120, n)) - 10) / 110)   -- empty keeps what the row has; past the end is held to it
        end
        focus()
        fact.wp_num_edit = 0
    end)
    on("fact:wp_scroll_to", function()
        if fact.wp_num_edit > 0.5 then focus(); fact.wp_num_edit = 0 end   -- any scroll of the page closes the field
    end)
end

-- The picker's transition (Settings > Wallpaper > Transition): how a hexagon picked, Random, and a card being tried come in. Played by wptrans/ (trans.wgsl),
-- on the parallax's leaning picture when that is on. `kind`: 0 fade, 1 honeycomb, 2 ripple, 3 pixel, 4 wipe, 5 ink. A pick plays it from where it was picked,
-- a card from the middle of the screen, and a card's is shorter, so that going through them stays quick. A global: this chunk is at Luau's limit of locals.
wtr = { kind = 1, PICK = { 1.0, 3.0, 1.4, 1.3, 1.2, 1.6 }, TRY = { 0.5, 2.0, 0.9, 0.8, 0.7, 0.9 } }   -- seconds, by kind (the honeycomb's front crosses the whole screen: it needs the longest)
do
    local ok, saved = pcall(sys.ask, "files.read", "wallpaper-transition.json", "json")
    if ok and type(saved) == "table" and type(saved.kind) == "number" and saved.kind >= 0 and saved.kind <= 5 then wtr.kind = math.floor(saved.kind) end
    fact.wp_trans = wtr.kind
end
on("wp_trans_set", function(i)
    i = math.floor((tonumber(i) or 1) + 0.5)
    if i < 0 or i > 5 then return end
    wtr.kind = i
    fact.wp_trans = i
    pcall(sys.call, "files.write", "wallpaper-transition.json", { kind = i })
end)
-- A card tried: played by wptrans as a try (awww switched at its end, the wallpaper in use unchanged). `fallback`: wptrans is not running.
function wtr.try(pic, fallback)
    run("pleamar", { "--say", "wptrans", "text target " .. pic, "fact tkind " .. wtr.kind, "fact tcen true",
                     "fact dur " .. wtr.TRY[wtr.kind + 1], "emit try" }, function(_, code) if code ~= 0 then fallback() end end)
end
function wtr.untry() run("pleamar", { "--say", "wptrans", "emit untry" }, function() end) end

on("wp_dark_toggle", function()
    wpl.set("dark", not wpl.view().dark)
    fact.wp_dark = wpl.view().dark
end)
on("wp_show_toggle", function()
    wp_show = not wp_show
    if wp_show then wp_next = os.time() + wp_mins * 60 end
    wp_show_save()
    wp_show_refresh()
end)
-- The interval's stepper: the next value up or down a short list (a minute, ... eight hours).
on("wp_mins_step", function(d)
    local at = 1
    for i, m in ipairs(WP_STEPS) do
        if m <= wp_mins then at = i end
    end
    wp_mins = WP_STEPS[math.max(1, math.min(#WP_STEPS, at + d))]
    if wp_show then wp_next = os.time() + wp_mins * 60 end
    wp_show_save()
    wp_show_refresh()
end)
every(1000, function()
    if not wp_show then return end
    if wpv.held_show() then
        wp_next = os.time() + wp_mins * 60
    elseif os.time() >= wp_next then
        -- Not while the session is locked: each change re-runs Iris and rewrites palette.plm, and the lock screen and pleamar-wm's scene
        -- reload for it (300 times in one night's lock). Asked again a minute later. Only a plain "false" lets it change: with the
        -- monitors off the lock screen's render sleeps and it answers "? the render does not answer", which once counted as unlocked
        -- (900 reloads over a weekend's lock). No answer at all (no lock screen running) still changes.
        wp_next = os.time() + 60
        run("pleamar", { "--say", "lockscreen", "get locked" }, function(locked)
            local a = tostring(locked or ""):match("^%s*(.-)%s*$")
            if a ~= "false" and a ~= "" then return end
            wp_next = os.time() + wp_mins * 60
            local f = wp_random_pick(true)
            -- by the chosen transition (Settings > Wallpaper > Transition), from the middle of each screen
            if f then wp_apply(f, nil, nil, { x = 0, y = 0, cen = true }) end
        end)
    end
    -- the countdown is only words on the Wallpaper page: written every second with the page shut, it had the scene put together again each time
    if fact.panel == "settings" and fact.set_page == "pg_wall" then wp_show_refresh() end
end)

wp_load()

-- ── glass ─────────────────────────────────────────────────────────────────────────────────────────────
-- The Glass page's `opacity`: how solid the bar and the drawers are, from 30 % to 100 % (its track is 0 to 100 %, the first 30 %
-- of it shaded; below 30 % no blur is asked of the compositor). It is a number from 0 to 1 that the
-- scene reads, kept in `glass.json` a moment after the last change so a drag does not write a file per pixel.
-- Four more, all of them multipliers or switches the scene reads: `rim` (how bright the light along the edge is, 0 to 2, 1 as it
-- was), `refr` (how thick the glass is, 0 to 3) and `disp` (the rainbow at the edge, 0 to 2.5) only show when `bend` is on,
-- which swaps the compositor's blur for glass that really bends what is behind it. The blur's own strength is Hyprland's, and
-- lives in the Hyprland section below (it puts its setter in `glass.set_blur`).
-- `clear` (0 clear glass .. 1 frosted, pleamar's `frost:`) and `auto` (frost only where what is behind is busy) are the glass that bends's own
-- frost, and only show with `bend`. (There was once a "glass amount" slider, the scene's `glass:`: it overlapped Opacity and the Glass switch, and is always 100 % now.)
local glass = { opacity = 1, rim = 1, refr = 1, disp = 1, dome = 0, milk = 0, smoke = 0, bend = false, live = false, bend_mon = nil, obsidian = false, clear = 1, auto = false, cap_ms = 300, rest = true }
local GLASS_OP_MIN = 0.3
local glass_save_waiting = false

-- "Bend on": the glass bends on every monitor, or only on the one named in `glass.bend_mon`. Each copy of the bar knows its monitor by `screen.K.name`
-- (empty until it knows: it bends then), the page's tiles are the Bar page's (`bar_m.i.name`). Only sets what changed.
local function glass_mons()
    for k = 0, 3 do
        local name = text["screen." .. k .. ".name"]
        local on = glass.bend_mon == nil or name == nil or name == "" or name == glass.bend_mon
        if fact["glass_b" .. k] ~= on then fact["glass_b" .. k] = on end
        local lit = glass.bend_mon ~= nil and text["bar_m." .. k .. ".name"] == glass.bend_mon
        if fact["glass_bm." .. k] ~= lit then fact["glass_bm." .. k] = lit end
    end
end
local function glass_refresh()
    glass_mons()
    fact.glass_op = glass.opacity
    text.glass_op_text = string.format("%d%%", math.floor(glass.opacity * 100 + 0.5))
    fact.glass_rim = glass.rim
    fact.glass_refr = glass.refr
    fact.glass_disp = glass.disp
    fact.glass_dome = glass.dome
    fact.glass_milk = glass.milk
    fact.glass_smoke = glass.smoke
    fact.glass_bend = (glass.bend or glass.live) and not glass.game      -- the lens: either switch turns it on (Live bend does not need X-Bend); never in Game Mode
    fact.files_bend = (glass.bend or glass.live) and not glass.game and not glass.hg      -- Files asks for this one as it starts (files.luau)
    fact.glass_x = glass.bend
    fact.glass_live = glass.live
    fact.glass_rest = glass.rest
    fact.lens_interval_ms = glass.cap_ms             -- pleamar reads this one: the least time between two captures for Live bend
    fact.glass_clear = glass.clear
    fact.glass_auto = glass.auto
    text.glass_clear_text = string.format("%d%%", math.floor(glass.clear * 100 + 0.5))
    fact.glass_obs = glass.obsidian
    text.glass_rim_text = string.format("%d%%", math.floor(glass.rim * 100 + 0.5))
    text.glass_refr_text = string.format("%d%%", math.floor(glass.refr * 100 + 0.5))
    text.glass_disp_text = string.format("%d%%", math.floor(glass.disp * 100 + 0.5))
    text.glass_dome_text = string.format("%d%%", math.floor(glass.dome * 100 + 0.5))
    text.glass_milk_text = string.format("%d%%", math.floor(glass.milk * 100 + 0.5))
    text.glass_smoke_text = string.format("%d%%", math.floor(glass.smoke * 100 + 0.5))
    text.glass_cap_text = (glass.cap_ms <= 16) and tr("Every frame") or string.format("%d ms", glass.cap_ms)
end
-- The desktop clock and system monitor are scenes of their own: they are told when the glass goes off or on (they ask for it themselves when they start).
function glass.push_obs()
    local v = (glass.obsidian or glass.game) and "true" or "false"
    run("pleamar", { "--say", "desktopclock", "fact obs " .. v }, function() end)
    run("pleamar", { "--say", "desktopsysmon", "fact obs " .. v }, function() end)
    run("pleamar", { "--say", "desktopsun", "fact obs " .. v }, function() end)
    run("pleamar", { "--say", "desktopcards", "fact obs " .. v }, function() end)
    run("pleamar", { "--say", "desktopedit", "fact obs " .. v }, function() end)
    run("pleamar", { "--say", "files", "fact obs " .. v }, function() end)
    run("pleamar", { "--say", "desktopnotes", "fact obs " .. v }, function() end)
    run("pleamar", { "--say", "files", "fact gop " .. glass.opacity, "fact gbend " .. tostring((glass.bend or glass.live) and not glass.game and not glass.hg), "fact grefr " .. glass.refr, "fact gdisp " .. glass.disp,
        "fact gclear " .. glass.clear, "fact gdome " .. glass.dome, "fact gmilk " .. glass.milk, "fact gsmoke " .. glass.smoke, "fact grim " .. glass.rim, "fact glive " .. tostring(glass.live), "fact gcap " .. glass.cap_ms }, function() end)     -- Files wears the same glass
end
-- Game Mode (logic/gamemode.luau) takes the glass away while it is on: the bar and the drawers go flat obsidian (`game_on` in the scene's `obs`) and
-- nothing bends, so nothing is captured behind them, every frame of a game being "something behind that changed"; and with Hyprland's blur off
-- (Game Mode turns it off too) the glass would only be a thin tint over the game. The desktop's own scenes and Files are told as for "glass off".
-- The Glass page keeps showing the person's own settings; nothing is saved.
function game_fx.glass(on)
    glass.game = on and true or false
    glass_refresh()
    glass.push_obs()
end
-- hyprglass (on trial with Files only): when the plugin is loaded in Hyprland, the compositor draws the glass behind the Files window
-- (hypr_vitreus.lua says how), so Files stops bending its own copy of the wallpaper (`gbend`, in glass.push_obs); the shell keeps its own. Looked at as the shell starts and whenever Hyprland's
-- config is read again (a plugin is loaded or unloaded, then `hyprctl reload`: watch_urgent's listener calls this on `configreloaded`).
function game_fx.hg_check()
    if not on_hyprland then return end
    run("hyprctl", { "plugin", "list" }, function(out, code)
        if code ~= 0 then return end
        local on = (out or ""):find("hyprglass", 1, true) ~= nil
        if on ~= (glass.hg == true) then
            glass.hg = on
            glass_refresh()
            glass.push_obs()
        end
    end)
end
after(3000, function() game_fx.hg_check() end)
local function glass_save_soon()
    -- (the other scenes are told with the save, not on every step of a drag: telling them starts seven commands each time, and a slider stuttered)
    if glass_save_waiting then return end
    glass_save_waiting = true
    after(500, function()
        glass_save_waiting = false
        glass.push_obs()
        pcall(sys.call, "files.write", "glass.json", { opacity = glass.opacity, rim = glass.rim, refr = glass.refr, disp = glass.disp, dome = glass.dome, milk = glass.milk, smoke = glass.smoke, bend = glass.bend, live = glass.live, bend_mon = glass.bend_mon, obsidian = glass.obsidian, clear = glass.clear, auto = glass.auto, cap_ms = glass.cap_ms, rest = glass.rest })
    end)
end

do
    -- Live bend starts on where a dedicated card draws the desktop (bin/vitreus-glass-card looks, before the first start); glass.json, once anything on
    -- the Glass page has been changed, has the person's own choice and wins.
    local seen, card = pcall(sys.ask, "files.read", "glass-card.json", "json")
    if seen and type(card) == "table" and card.live == true then glass.live = true; fact.glass_live_ok = true end
    local ok, saved = pcall(sys.ask, "files.read", "glass.json", "json")
    if ok and type(saved) == "table" then
        if type(saved.opacity) == "number" then glass.opacity = math.max(GLASS_OP_MIN, math.min(1, saved.opacity)) end
        if type(saved.rim) == "number" then glass.rim = math.max(0, math.min(2, saved.rim)) end
        if type(saved.refr) == "number" then glass.refr = math.max(0, math.min(3, saved.refr)) end
        if type(saved.disp) == "number" then glass.disp = math.max(0, math.min(2.5, saved.disp)) end
        if type(saved.dome) == "number" then glass.dome = math.max(0, math.min(1, saved.dome)) end
        if type(saved.milk) == "number" then glass.milk = math.max(0, math.min(1, saved.milk)) end
        if type(saved.smoke) == "number" then glass.smoke = math.max(0, math.min(1, saved.smoke)) end
        if type(saved.bend) == "boolean" then glass.bend = saved.bend end
        if type(saved.live) == "boolean" then glass.live = saved.live end
        if type(saved.rest) == "boolean" then glass.rest = saved.rest end
        if type(saved.bend_mon) == "string" and saved.bend_mon ~= "" then glass.bend_mon = saved.bend_mon end
        if type(saved.obsidian) == "boolean" then glass.obsidian = saved.obsidian end
        if type(saved.clear) == "number" then glass.clear = math.max(0, math.min(1, saved.clear)) end
        if type(saved.auto) == "boolean" then glass.auto = saved.auto end
        if type(saved.cap_ms) == "number" then glass.cap_ms = math.max(16, math.min(1000, saved.cap_ms)) end
    end
    glass_refresh()
end

-- (In a block of its own: the file is at Luau's limit of 200 locals in one scope, and the pick functions below are the block's own.)
do
-- The write path every change goes through, a slider's drag and a typed number's alike: normalise, set it, show it, keep it.
local function op_pick(t)
    -- the track is 0 to 100 %, like the Glass one; a press in the shaded first 30 % gives the least it can be
    local v = math.max(GLASS_OP_MIN, math.min(1, t))
    glass.opacity = math.floor(v * 100 + 0.5) / 100
    glass_refresh()
    glass_save_soon()
end
on("glass_op_set", op_pick)
-- A slider's track is 0 to 1; these turn it into the value, in steps of 5 %.
function glass.step(t, top) return math.floor(math.max(0, math.min(1, t)) * top * 20 + 0.5) / 20 end
local function rim_pick(t) glass.rim = glass.step(t, 2); glass_refresh(); glass_save_soon() end
local function refr_pick(t) glass.refr = glass.step(t, 3); glass_refresh(); glass_save_soon() end
local function disp_pick(t) glass.disp = glass.step(t, 2.5); glass_refresh(); glass_save_soon() end
on("glass_rim_set", rim_pick)
on("glass_refr_set", refr_pick)
on("glass_disp_set", disp_pick)
local function clear_pick(t) glass.clear = glass.step(t, 1); glass_refresh(); glass_save_soon() end
local function dome_pick(t) glass.dome = glass.step(t, 1); glass_refresh(); glass_save_soon() end
local function milk_pick(t) glass.milk = glass.step(t, 1); glass_refresh(); glass_save_soon() end
local function smoke_pick(t) glass.smoke = glass.step(t, 1); glass_refresh(); glass_save_soon() end
-- The far left is every frame (16 ms). Cheap only where the engine copies captures on the card (pleamar branch zerocopy-0.7); through shared memory it costs a core.
local function cap_pick(t)
    local k = math.floor(math.max(0, math.min(1, t)) * 20 + 0.5)
    glass.cap_ms = (k == 0) and 16 or k * 50
    glass_refresh(); glass_save_soon()
end
on("glass_clear_set", clear_pick)
on("glass_dome_set", dome_pick)
on("glass_milk_set", milk_pick)
on("glass_smoke_set", smoke_pick)
on("glass_cap_set", cap_pick)
-- The ten slider numbers are also fields: pressing the number shown turns it into one, so it can be typed as it is
-- (pages/glass.plm). It opens empty, with what the row reads now as its placeholder, and Enter keeps what was typed:
-- the number is held to the row's own range and written through the same path as a drag.
on("gl_num_open", function()
    local row = fact.gl_num_row
    if row == 0 then text.gl_num_ph = text.hy_blur_text                       -- what the row reads now, said while the field is empty
    elseif row == 1 then text.gl_num_ph = text.glass_op_text
    elseif row == 2 then text.gl_num_ph = text.glass_rim_text
    elseif row == 3 then text.gl_num_ph = text.glass_refr_text
    elseif row == 4 then text.gl_num_ph = text.glass_disp_text
    elseif row == 5 then text.gl_num_ph = text.glass_clear_text
    elseif row == 6 then text.gl_num_ph = text.glass_dome_text
    elseif row == 7 then text.gl_num_ph = text.glass_milk_text
    elseif row == 8 then text.gl_num_ph = text.glass_smoke_text
    else text.gl_num_ph = text.glass_cap_text end     -- live bend refresh: "Every frame" or "N ms", as the row reads now
    text.gl_num_seen = text.gl_num_ph          -- what the field shows now, measured to keep it at the right edge
    text.gl_num_in = ""
    fact.gl_num_edit = 1
    focus("gl_num_in")
end)
on("gl_num_close", function()
    if fact.gl_num_edit > 0.5 then focus(); fact.gl_num_edit = 0 end
end)
on("text:gl_num_in", function(v)
    v = (v or ""):gsub("%D", "")                       -- digits only
    if #v > 5 then v = v:sub(1, 5) end                 -- at most 5 digits
    v = v:gsub("^0+(%d)", "%1")                        -- leading zeros go, but a lone 0 stays: zero is a value
    if v ~= text.gl_num_in then text.gl_num_in = v end
    text.gl_num_seen = if v ~= "" then v else text.gl_num_ph
end)
on("submit:gl_num_in", function(v)
    local n = tonumber(v or "")
    if n and fact.gl_num_edit > 0.5 then
        local row = fact.gl_num_row
        if row == 0 then                               -- blur: 0 to 20, 0 being Off
            glass.set_blur(math.max(0, math.min(20, n)))
        elseif row == 1 then                           -- opacity: 30 to 100 %
            op_pick(math.max(30, math.min(100, n)) / 100)
        elseif row == 2 then                           -- edge light: 0 to 200 %
            rim_pick((math.max(0, math.min(200, n)) / 100) / 2)
        elseif row == 3 then                           -- edge thickness: 0 to 300 %
            refr_pick((math.max(0, math.min(300, n)) / 100) / 3)
        elseif row == 4 then                           -- rainbow fringe: 0 to 250 %
            disp_pick((math.max(0, math.min(250, n)) / 100) / 2.5)
        elseif row == 5 then                           -- frost: 0 to 100 %
            clear_pick(math.max(0, math.min(100, n)) / 100)
        elseif row == 6 then                           -- dome: 0 to 100 %
            dome_pick(math.max(0, math.min(100, n)) / 100)
        elseif row == 7 then                           -- milk: 0 to 100 %
            milk_pick(math.max(0, math.min(100, n)) / 100)
        elseif row == 8 then                           -- smoke: 0 to 100 %
            smoke_pick(math.max(0, math.min(100, n)) / 100)
        else                                           -- live bend refresh: 16 to 1000 ms; 33 or less is every frame, else the nearest step of 50 from 50 up
            local ms = math.max(16, math.min(1000, n))
            local cap = (ms <= 33) and 16 or math.max(1, math.min(20, math.floor(ms / 50 + 0.5))) * 50
            cap_pick(cap == 16 and 0 or (cap / 50) / 20)
        end
    end
    focus()
    fact.gl_num_edit = 0
end)
on("fact:gl_scroll_to", function()
    if fact.gl_num_edit > 0.5 then focus(); fact.gl_num_edit = 0 end   -- any scroll of the page closes the field
end)
end
on("glass_obs_toggle", function() glass.obsidian = not glass.obsidian; glass_refresh(); glass_save_soon() end)
on("glass_bend_mon", function(i)
    local name = text["bar_m." .. math.floor(i) .. ".name"]
    if name == nil or name == "" then return end
    glass.bend_mon = (glass.bend_mon ~= name) and name or nil
    glass_refresh(); glass_save_soon()
end)
-- the monitors' names arrive after the shell starts, and change when one is plugged in
every(2000, glass_mons)
on("glass_live_toggle", function() glass.live = not glass.live; glass_refresh(); glass_save_soon() end)
on("glass_rest_toggle", function() glass.rest = not glass.rest; glass_refresh(); glass_save_soon() end)
on("glass_bend_toggle", function() glass.bend = not glass.bend; glass_refresh(); glass_save_soon() end)
on("glass_auto_toggle", function() glass.auto = not glass.auto; glass_refresh(); glass_save_soon() end)

-- ── Display ───────────────────────────────────────────────────────────────────────────────────────────
-- The Display page of the settings: what the desktop reports for each monitor (`hyprctl monitors -j`)
-- is read into a DRAFT that the page edits (the mode, its position, scale, rotation and the SDR levels).
-- On Hyprland Apply sends it with `hyprctl eval` (`hl.monitor{…}`, since this Hyprland reads a Lua config). On
-- pleamar-wm and Umbriel it is tried at once with `wlr-randr`, and once kept it is written to session.conf
-- (pleamar-wm, read at the next login) or to Umbriel's own config with `vitreus-umbriel set` (`output.<name>.*`,
-- so it holds past the session). On Hyprland it is also written to `vitreus_monitors.lua`, which `hyprland.lua` loads.
-- A change to how the screen looks can leave you with a screen you cannot read, so an applied change is on trial
-- for 15 seconds: Keep makes it stay, and anything else, including not answering, puts back what was there.
-- (In a block of its own: the file is at Luau's limit of 200 locals in one scope, and this section's are its own.)
do
local DISP_SCALES = { "auto", 1.0, 1.25, 1.333333, 1.5, 1.75, 2.0 }
-- Hyprland says a scale with two decimals: 1.333333 comes back as 1.33, which was then saved and given to Hyprland at the next start, where it
-- is not a scale that divides the mode. The nearest of the list is what was meant.
function disp_snap_scale(s)
    for _, v in ipairs(DISP_SCALES) do if v ~= "auto" and math.abs(v - s) < 0.01 then return v end end
    return s
end
local DISP_TRIAL = 15
local disp_mons = {}                      -- what Hyprland says: { name, desc, key, w, h, hz, x, y, scale, transform, modes, sdrb, sdrs }
local disp_draft = {}                     -- name -> { res, hz, x, y, scale, transform, sdrb, sdrs }: what the page edits
local disp_saved = {}                     -- name -> the spec last kept, for monitors that are not connected now too
local disp_profiles = {}                  -- { name, key, mons = { name -> spec } }
local disp_auto = true
local disp_ro = false                     -- under pleamar-wm: what the monitors are is shown, and it cannot be changed from here (session.conf says it)
local disp_sel = 1
local disp_key_seen = nil                 -- the set of connected displays the last time it was looked at
local disp_trial = 0                      -- seconds left of a change on trial; 0 for none
local disp_before = nil                   -- the eval that puts back what a change on trial replaced
local disp_grab = nil                     -- a monitor being dragged on the canvas: { i, dx, dy } in canvas pixels
local disp_wp = {}                        -- monitor name -> the wallpaper it shows (what awww says)
local disp_grab_origin = nil               -- how the canvas maps to the desk (`f` the scale): set each time it is drawn

local function disp_num(n, d) return (string.format("%." .. (d or 2) .. "f", n):gsub("0+$", ""):gsub("%.$", "")) end

-- A display is told apart by what it is and not by its name, which is only the order it was plugged in: make,
-- model and serial when there are, else its description, else its name.
local function disp_key_of(m)
    local serial, make, model = m.serial or "", m.make or "", m.model or ""
    if serial ~= "" and model ~= "" then return make .. "|" .. model .. "|" .. serial end
    if (m.description or "") ~= "" then return "desc:" .. m.description end
    return "name:" .. (m.name or "?")
end

-- "3440x1440@59.999" or "3440x1440@60.00Hz" -> "3440x1440", 60
local function disp_parse_mode(str)
    local w, h, hz = str:match("^(%d+)x(%d+)@([%d%.]+)")
    if not w then return nil end
    return w .. "x" .. h, math.floor(tonumber(hz) + 0.5)
end

local function disp_rotated(t) return t == 1 or t == 3 or t == 5 or t == 7 end
local function disp_size(m, d)            -- the size on the desk: the mode, turned if it is rotated, and shrunk by the scale
    local w, h = tonumber((d.res or ""):match("^(%d+)")) or m.w, tonumber((d.res or ""):match("x(%d+)$")) or m.h
    if disp_rotated(d.transform or 0) then w, h = h, w end
    -- Hyprland lays the monitors out in scaled pixels: a 1920 x 1080 one at scale 2 takes 960 x 540 of the desk
    local scale = d.scale == "auto" and m.scale or d.scale or 1
    return math.floor(w / scale + 0.5), math.floor(h / scale + 0.5)
end

-- The resolutions a monitor offers, biggest first, and for each the refresh rates it has.
local function disp_options(m)
    local by, order = {}, {}
    for _, mode in ipairs(m.modes) do
        local res, hz = disp_parse_mode(mode)
        if res then
            if not by[res] then
                by[res] = {}
                order[#order + 1] = res
            end
            local seen = false
            for _, v in ipairs(by[res]) do if v == hz then seen = true end end
            if not seen then by[res][#by[res] + 1] = hz end
        end
    end
    table.sort(order, function(a, b)
        local aw, ah = a:match("^(%d+)x(%d+)")
        local bw, bh = b:match("^(%d+)x(%d+)")
        return tonumber(aw) * tonumber(ah) > tonumber(bw) * tonumber(bh)
    end)
    for _, res in ipairs(order) do table.sort(by[res], function(a, b) return a > b end) end
    return order, by
end

-- The code that tells Hyprland how a set of monitors is to be.
local function disp_spec_code(specs)
    local parts = {}
    for name, d in pairs(specs) do
        local scale = d.scale == "auto" and '"auto"' or disp_num(d.scale, 6)
        parts[#parts + 1] = string.format(
            'hl.monitor({ output = "%s", mode = "%s@%d", position = "%dx%d", scale = %s, transform = %d, sdrbrightness = %s, sdrsaturation = %s })',
            name, d.res, d.hz, d.x, d.y, scale, d.transform or 0, disp_num(d.sdrb or 1, 2), disp_num(d.sdrs or 1, 2))
    end
    table.sort(parts)
    return table.concat(parts, "\n")
end

local function disp_spec_of(m)            -- what a monitor is at this moment, as a spec
    local res = m.w .. "x" .. m.h
    return { res = res, hz = math.floor(m.hz + 0.5), x = m.x, y = m.y, scale = m.scale, transform = m.transform,
             sdrb = m.sdrb, sdrs = m.sdrs }
end

local function disp_copy(d)
    local c = {}
    for k, v in pairs(d) do c[k] = v end
    return c
end

local function disp_changed(m, d)
    local cur = disp_spec_of(m)
    local changed = cur.res ~= d.res or cur.hz ~= d.hz or cur.x ~= d.x or cur.y ~= d.y or math.abs(cur.scale - (d.scale == "auto" and cur.scale or d.scale)) > 0.001
        or d.scale == "auto" or cur.transform ~= d.transform
    if changed or on_umb then return changed end       -- Umbriel has no SDR brightness or saturation of its own
    return math.abs((cur.sdrb or 1) - (d.sdrb or 1)) > 0.004
        or math.abs((cur.sdrs or 1) - (d.sdrs or 1)) > 0.004
end

-- What the page shows: the canvas (each monitor a box, all fitted into 400 x 190), the rows of choices for the
-- monitor that is selected, and how far its draft is from what is on the screen.
local function disp_render()
    local n = #disp_mons
    fact.disp_count = n
    if disp_sel > n then disp_sel = math.max(1, n) end
    fact.disp_sel = disp_sel - 1
    local dirty = false
    for _, m in ipairs(disp_mons) do
        if disp_changed(m, disp_draft[m.name]) then dirty = true end
    end
    fact.disp_dirty = dirty
    if n == 0 then
        text.disp_title, text.disp_desc, text.disp_cur = tr("No monitor"), "", ""
        for i = 0, 3 do fact["disp_b." .. i .. ".on"] = false end
        for i = 0, 5 do fact["disp_hz." .. i .. ".on"] = false end
        for i = 0, 13 do fact["disp_r." .. i .. ".on"] = false end
        fact.disp_res_count = 0
        return
    end
    -- the canvas
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, m in ipairs(disp_mons) do
        local d = disp_draft[m.name]
        local w, h = disp_size(m, d)
        x0, y0 = math.min(x0, d.x), math.min(y0, d.y)
        x1, y1 = math.max(x1, d.x + w), math.max(y1, d.y + h)
    end
    local cw, ch, pad = 400, 190, 12
    local f, ox, oy
    if disp_grab and disp_grab_origin then
        -- while a box is being dragged the canvas holds still: refitting it on every move shifts the ground under
        -- the pointer, which is what made the drag jump to the top or bottom
        f, ox, oy, x0, y0 = disp_grab_origin.f, disp_grab_origin.ox, disp_grab_origin.oy, disp_grab_origin.x0, disp_grab_origin.y0
    else
        -- the monitors fill the canvas: one alone takes nearly all of it, and more shrink only as far as they need to
        -- fit side by side. With more than one, a little room round them (a tenth of the biggest on each side) so a
        -- box can still be pulled past the edge of the others; while dragging the canvas holds still anyway.
        if n > 1 then
            local mw, mh = 0, 0
            for _, m in ipairs(disp_mons) do
                local w, h = disp_size(m, disp_draft[m.name])
                mw, mh = math.max(mw, w), math.max(mh, h)
            end
            x0, y0, x1, y1 = x0 - mw / 10, y0 - mh / 10, x1 + mw / 10, y1 + mh / 10
        end
        f = math.min((cw - 2 * pad) / math.max(1, x1 - x0), (ch - 2 * pad) / math.max(1, y1 - y0))
        ox = (cw - (x1 - x0) * f) / 2
        oy = (ch - (y1 - y0) * f) / 2
    end
    for i = 0, 3 do
        local m = disp_mons[i + 1]
        if not m then
            fact["disp_b." .. i .. ".on"] = false
        else
            local d = disp_draft[m.name]
            local w, h = disp_size(m, d)
            fact["disp_b." .. i .. ".on"] = true
            fact["disp_b." .. i .. ".x"] = ox + (d.x - x0) * f
            fact["disp_b." .. i .. ".y"] = oy + (d.y - y0) * f
            fact["disp_b." .. i .. ".w"] = math.max(14, w * f)
            fact["disp_b." .. i .. ".h"] = math.max(10, h * f)
            fact["disp_b." .. i .. ".sel"] = i + 1 == disp_sel
            fact["disp_b." .. i .. ".dirty"] = disp_changed(m, d)
            text["disp_b." .. i .. ".name"] = m.name
            text["disp_b." .. i .. ".mode"] = d.res:gsub("x", " × ") .. " · " .. d.hz .. " Hz"
            text["disp_b." .. i .. ".scale"] = (d.scale == "auto" and "auto" or num_text("%s", disp_num(d.scale, 2))) .. "×"
            text["disp_b." .. i .. ".wp"] = disp_wp[m.name] or ""
            fact["disp_b." .. i .. ".main"] = d.x == 0 and d.y == 0
        end
    end
    disp_grab_origin = { f = f, x0 = x0, y0 = y0, ox = ox, oy = oy }
    -- the selected monitor
    local m = disp_mons[disp_sel]
    local d = disp_draft[m.name]
    text.disp_title = m.name
    text.disp_desc = m.desc ~= "" and m.desc or tr("Unknown display")
    text.disp_cur = require("logic/i18n")()("On now: {w}x{h} @ {hz} Hz · scale {scale}{turned}", {
        w = m.w, h = m.h, hz = math.floor(m.hz + 0.5), scale = num_text("%s", disp_num(m.scale, 2)),
        turned = m.transform ~= 0 and require("logic/i18n")()(" · turned {deg}°", { deg = (m.transform % 4) * 90 }) or "" })
    local order, by = disp_options(m)
    text.disp_res_text = (d.res:gsub("x", " × "))
    -- the dropdown's options, biggest first (at most 14)
    fact.disp_res_count = math.min(#order, 14)
    local longest = 0
    for i = 1, math.min(#order, 14) do longest = math.max(longest, #(order[i]:gsub("x", " × "))) end
    fact.disp_res_chars = longest
    for i = 0, 13 do
        local r = order[i + 1]
        fact["disp_r." .. i .. ".on"] = r ~= nil
        fact["disp_r." .. i .. ".lit"] = r ~= nil and r == d.res
        text["disp_r." .. i .. ".text"] = r and (r:gsub("x", " × ")) or ""
    end
    local hzs = by[d.res] or {}
    for i = 0, 5 do
        local hz = hzs[i + 1]
        fact["disp_hz." .. i .. ".on"] = hz ~= nil
        fact["disp_hz." .. i .. ".lit"] = hz ~= nil and hz == d.hz
        text["disp_hz." .. i .. ".text"] = hz and (hz .. " Hz") or ""
    end
    -- the monitors, for the inspector's pills
    for i = 0, 3 do
        local mm = disp_mons[4 - i]       -- the slots run right to left, and slot i selects monitor 3 - i (0-based)
        fact["disp_pill." .. i .. ".on"] = mm ~= nil and n > 1
        text["disp_pill." .. i .. ".text"] = mm and mm.name or ""
    end
    local si = 0
    for i, v in ipairs(DISP_SCALES) do
        if (d.scale == "auto" and v == "auto") or (v ~= "auto" and d.scale ~= "auto" and math.abs(v - d.scale) < 0.02) then si = i end
    end
    fact.disp_scale = si - 1
    fact.disp_rot = (d.transform or 0) < 4 and (d.transform or 0) or -1
    fact.disp_sdrb = d.sdrb or 1
    fact.disp_sdrs = d.sdrs or 1
    text.disp_sdrb_text = num_text("%s", disp_num(d.sdrb or 1, 2))
    text.disp_sdrs_text = num_text("%s", disp_num(d.sdrs or 1, 2))
    -- the topology and the profiles
    local keys = {}
    for _, mm in ipairs(disp_mons) do keys[#keys + 1] = mm.key end
    table.sort(keys)
    local names = {}
    for _, mm in ipairs(disp_mons) do names[#names + 1] = mm.name end
    text.disp_topo = table.concat(names, " + ")
    local current = table.concat(keys, " + ")
    for i = 0, 3 do
        local p = disp_profiles[i + 1]
        fact["disp_p." .. i .. ".on"] = p ~= nil
        if p then
            local pn = {}
            for name in pairs(p.mons) do pn[#pn + 1] = name end
            table.sort(pn)
            text["disp_p." .. i .. ".name"] = p.name
            text["disp_p." .. i .. ".sub"] = table.concat(pn, " + ")
            fact["disp_p." .. i .. ".active"] = p.key == current
        end
    end
    fact.disp_auto = disp_auto
    fact.disp_pcount = math.min(#disp_profiles, 4)
end
table.insert(lang_hooks, disp_render)     -- (the page's own words are written on a change, not on every open: the language rewrites them)

local function disp_profiles_save()
    pcall(sys.call, "files.write", "display-profiles.json", { auto = disp_auto, profiles = disp_profiles })
end

-- Under pleamar-wm nothing can be changed on the fly (the compositor has no output management): the page edits drafts as on Hyprland, and Apply writes
-- the `monitor` lines of session.conf, which pleamar-wm reads at the next login. What `hyprctl monitors` cannot say is read from files: the lines already in
-- session.conf (a monitor on its side is said there as `transform 90`, while its size is given already turned) and the resolutions the kernel lists for each
-- connector. It lists no refresh rates, so a few usual ones, at or under the current one, are offered. (A global table: this chunk is at Luau's limit of locals.)
disp_wm = { conf = {}, modes = {}, loaded = false }
function disp_wm.path(fn)
    with_dirs(function(d) fn((d.conf:gsub("/shells/vitreus$", "")) .. "/session.conf") end)
end
function disp_wm.load(done)
    disp_wm.path(function(path)
        run("cat", { path }, function(out)
            local conf = {}
            for line in ((out or "") .. "\n"):gmatch("([^\n]*)\n") do
                local name, rest = line:match("^monitor%s+(%S+)%s*(.*)$")
                if name then
                    local t = tonumber(rest:match("transform%s+(%d+)")) or 0
                    conf[name] = { transform = ({ [90] = 1, [180] = 2, [270] = 3 })[t] or 0, vrr = (" " .. rest .. " "):find("%svrr%s") ~= nil }
                end
            end
            disp_wm.conf = conf
            run("find", { "-L", "/sys/class/drm", "-maxdepth", "2", "-name", "modes" }, function(found)
                local paths = {}
                for f in (found or ""):gmatch("%S+") do paths[#paths + 1] = f end
                if #paths == 0 then return done() end
                -- (`done` once, when every connector has answered: it was called once per monitor with modes, and never when none had any)
                local left = #paths
                local function answered() left = left - 1; if left == 0 then done() end end
                for _, f in ipairs(paths) do
                    -- /sys/class/drm/card<N>-<name>/modes -> <name>
                    local name = f:match("/card%d+%-([^/]+)/modes$")
                    run("cat", { f }, function(list)
                        if name then
                            local seen, res = {}, {}
                            for r in (list or ""):gmatch("(%d+x%d+)") do
                                if not seen[r] then seen[r] = true; res[#res + 1] = r end
                            end
                            -- (a connector with nothing plugged in has an empty list, and may not answer at all: each one that does is a reason to look again)
                            if #res > 0 then disp_wm.modes[name] = res end
                        end
                        answered()
                    end)
                end
            end)
        end)
    end)
end
-- The modes a monitor offers, in the page's words ("2560x1440@165Hz"): each resolution the kernel lists, with the current refresh rate and the usual ones under it.
function disp_wm.modes_of(name, w, h, hz)
    local rates, seen = {}, {}
    for _, r in ipairs({ hz, 144, 120, 60 }) do
        if r <= hz and not seen[r] then seen[r] = true; rates[#rates + 1] = r end
    end
    local res = {}
    for _, r in ipairs(disp_wm.modes[name] or {}) do res[#res + 1] = r end
    local cur = w .. "x" .. h
    local have = false
    for _, r in ipairs(res) do if r == cur then have = true end end
    if not have then res[#res + 1] = cur end
    local out = {}
    for _, r in ipairs(res) do
        for _, v in ipairs(rates) do out[#out + 1] = string.format("%s@%dHz", r, v) end
    end
    return out
end
-- The same layout, now: every monitor in one wlr-randr call, which pleamar-wm takes whole or not at all (so two monitors never
-- cover each other half-way). Its modes must be named exactly (164.834, not 165): the nearest of that size is read from `wlr-randr --json`.
-- `done` is told how it went: "ok", "noask" (no wlr-randr to ask), "nomode" (and the monitor that has no such size), "refused".
function disp_wm.live(drafts, done)
    run("wlr-randr", { "--json" }, function(out, code)
        local ok, list = pcall(json.decode, out or "")
        if code ~= 0 or not ok or type(list) ~= "table" then return done("noask") end
        local by = {}
        for _, o in ipairs(list) do by[o.name] = o end
        local args = {}
        for _, d in ipairs(drafts) do
            local o = by[d.name]
            local w, h = string.match(d.res or "", "^(%d+)x(%d+)$")
            local best
            for _, md in ipairs((o and o.modes) or {}) do
                if md.width == tonumber(w) and md.height == tonumber(h) and (not best or math.abs(md.refresh - d.hz) < math.abs(best.refresh - d.hz)) then best = md end
            end
            if not best then return done("nomode", require("logic/i18n")()("{monitor} has no mode {mode}", { monitor = d.name, mode = tostring(d.res) })) end
            local list_args = { "--output", d.name, "--mode", string.format("%dx%d@%.3f", best.width, best.height, best.refresh),
                "--pos", string.format("%d,%d", d.x, d.y), "--transform", ({ [0] = "normal", [1] = "90", [2] = "180", [3] = "270" })[d.transform % 4] }
            for _, a in ipairs(list_args) do args[#args + 1] = a end
            if d.scale ~= "auto" then args[#args + 1] = "--scale"; args[#args + 1] = disp_num(d.scale, 6) end
        end
        run("wlr-randr", args, function(_, c)
            after(900, function() disp_wm.read() end)
            done(c == 0 and "ok" or "refused")
        end)
    end)
end
-- The monitors' lines in session.conf, for the next login: the file is read, those monitors' old lines left out and the new ones put at the
-- end, and the whole written back (through the data folder and `cp`, which writes into a session.conf that is a link instead of replacing
-- it). Two passes of `sed -i` did it before: the second, `$a`, adds nothing to a file the first left empty, and said nothing about it, so
-- a session.conf that held only its monitors was emptied.
function disp_wm.write(lines, names, done)
    disp_wm.path(function(path)
        run("cat", { path }, function(out)
            local keep, drop = {}, {}
            for _, n in ipairs(names) do drop[n] = true end
            for line in ((out or "") .. "\n"):gmatch("([^\n]*)\n") do
                local name = line:match("^monitor%s+(%S+)")
                if not (name and drop[name]) then keep[#keep + 1] = line end
            end
            while keep[#keep] == "" do keep[#keep] = nil end
            for _, l in ipairs(lines) do keep[#keep + 1] = l end
            if not pcall(sys.call, "files.write", "session.conf.new", table.concat(keep, "\n") .. "\n") then return done(false) end
            with_dirs(function(d)
                run("cp", { d.data .. "/session.conf.new", path }, function(_, code)
                    disp_wm.load(function() end)
                    done(code == 0)
                end)
            end)
        end)
    end)
end

-- Apply: the layout is tried first, and written to session.conf once it is kept (`on_trial`, the same fifteen seconds Hyprland's gets: a mode
-- the monitor lists but cannot hold was saved before it was tried, and came back black at every login). Without wlr-randr nothing can be
-- tried, and it is saved for the next login as before; one pleamar-wm refuses is not saved at all.
function disp_wm.apply(on_trial)
    local mx, my = math.huge, math.huge
    for _, m in ipairs(disp_mons) do
        local d = disp_draft[m.name]
        mx, my = math.min(mx, d.x), math.min(my, d.y)
    end
    local lines, names, drafts = {}, {}, {}
    for _, m in ipairs(disp_mons) do
        local d = disp_draft[m.name]
        local scale = (on_umb and d.scale == "auto") and 1 or d.scale
        drafts[#drafts + 1] = { name = m.name, res = d.res, hz = d.hz, x = d.x - mx, y = d.y - my, scale = scale, transform = d.transform or 0 }
        local line = string.format("monitor %s %s@%d at %d,%d", m.name, d.res, d.hz, d.x - mx, d.y - my)
        if d.scale ~= "auto" and math.abs(d.scale - 1) > 0.001 then line = line .. " scale " .. disp_num(d.scale, 6) end
        local t = ({ [1] = " transform 90", [2] = " transform 180", [3] = " transform 270" })[d.transform or 0]
        if t then line = line .. t end
        if (disp_wm.conf[m.name] or {}).vrr then line = line .. " vrr" end
        lines[#lines + 1] = line
        names[#names + 1] = m.name
    end
    if #lines == 0 then return end
    -- what is on the screens now, to put back
    local before = {}
    for _, m in ipairs(disp_mons) do
        before[#before + 1] = { name = m.name, res = m.w .. "x" .. m.h, hz = m.hz, x = m.x, y = m.y, scale = m.scale, transform = m.transform or 0 }
    end
    text.disp_msg = tr("Applying…")
    disp_wm.live(drafts, function(how, why)
        if how == "ok" then
            on_trial({ before = before, lines = lines, names = names, drafts = drafts })
        elseif how == "noask" then
            if on_umb then
                text.disp_msg = tr("wlr-randr is not installed: nothing was changed.")
            else
                disp_wm.write(lines, names, function(ok)
                    text.disp_msg = ok and tr("Saved to session.conf: it applies at your next login (wlr-randr is not installed, so the monitors cannot be changed now).")
                        or tr("Could not write session.conf.")
                end)
            end
        elseif how == "nomode" then
            text.disp_msg = require("logic/i18n")()("{why}: nothing was changed.", { why = why })
        elseif on_umb then
            text.disp_msg = tr("Umbriel would not take that layout: nothing was changed.")
        else
            text.disp_msg = tr("pleamar-wm would not take that layout: nothing was changed.")
        end
    end)
end

-- What Keep writes on Umbriel: each monitor's output keys through `vitreus-umbriel set`, which keeps them in the file of
-- Vitreus's own that the person's config includes (the same file Settings > Umbriel uses). Written one key at a time so
-- two keys never race for the helper's lock; any refusal stops there and is told to the page.
function disp_wm.keep_umb(wm, done)
    local writes = {}
    for _, d in ipairs(wm.drafts or {}) do
        local name = (tostring(d.name):gsub('"', '\\"'))
        local base = 'output."' .. name .. '".'
        writes[#writes + 1] = { base .. "mode", '"' .. d.res .. "@" .. string.format("%.0f", tonumber(d.hz) or 60) .. '"' }
        writes[#writes + 1] = { base .. "position", string.format("[%d, %d]", d.x, d.y) }
        writes[#writes + 1] = { base .. "scale", disp_num(d.scale == "auto" and 1 or d.scale, 6) }
        local t = ({ [0] = "normal", [1] = "90", [2] = "180", [3] = "270" })[tonumber(d.transform) or 0] or "normal"
        writes[#writes + 1] = { base .. "transform", '"' .. t .. '"' }
    end
    if #writes == 0 then return done(false) end
    local i = 0
    local function step()
        i = i + 1
        if i > #writes then return done(true) end
        run("vitreus-umbriel", { "set", writes[i][1], writes[i][2] }, function(_, code)
            if code ~= 0 then return done(false) end
            step()
        end)
    end
    step()
end

-- Read what Hyprland says, and keep the draft of every monitor that is there.
local function disp_read(done, max_age)
    hypr_monitors(max_age or 0, function(out, code)
        if code ~= 0 or not out then return done and done() end
        local ok, list = pcall(json.decode, out)
        if (not ok or type(list) ~= "table") and out:find("^Monitor ") then
            -- pleamar-wm's `hyprctl monitors` is text: "Monitor <name> (ID 1):", "2560x1440@164.83 at 1440x747", "scale: 1.00" (sizes already turned by the
            -- rotation, no list of modes). Shown as it is, and read-only (disp_ro): that desktop's monitors are said in ~/.config/pleamar/session.conf.
            list = {}
            for name, body in (out .. "\n\n"):gmatch("Monitor (%S+) %(ID %d+%):\n(.-)\n\n") do
                local w, h, hz, x, y = body:match("(%d+)x(%d+)@([%d%.]+) at (%-?%d+)x(%-?%d+)")
                if w then
                    -- the size is given already turned: back to the monitor's own when session.conf stands it on its side
                    local t = (disp_wm.conf[name] or {}).transform or 0
                    local nw, nh = tonumber(w), tonumber(h)
                    if t == 1 or t == 3 then nw, nh = nh, nw end
                    list[#list + 1] = { name = name, description = disp_wm.says(), width = nw, height = nh,
                        refreshRate = tonumber(hz), x = tonumber(x), y = tonumber(y), scale = tonumber(body:match("scale:%s*([%d.]+)")) or 1, transform = t,
                        availableModes = disp_wm.modes_of(name, nw, nh, math.floor(tonumber(hz) + 0.5)) }
                end
            end
            if #list == 0 then return done and done() end
            ok, disp_ro = true, true
            if not disp_wm.loaded then
                disp_wm.loaded = true
                disp_wm.load(function() disp_read(done) end)
                return
            end
        elseif ok and type(list) == "table" and #list > 0 and not on_niri and not list[1].availableModes then
            -- a newer pleamar-wm answers `hyprctl monitors -j` in Hyprland's JSON, but with no list of modes and no way to change a monitor on the fly
            -- (Hyprland and hyprctl-niri both list `availableModes`): the same read-only page as the text answer, saved to session.conf.
            if not disp_wm.loaded then
                disp_wm.loaded = true
                disp_wm.load(function() disp_read(done) end)
                return
            end
            for _, j in ipairs(list) do
                j.description = disp_wm.says()
                j.availableModes = disp_wm.modes_of(j.name, j.width, j.height, math.floor((j.refreshRate or 60) + 0.5))
            end
            disp_ro = true
        else
            -- Hyprland and niri answer with their modes and take `hl.monitor`; Umbriel's shim answers in
            -- Hyprland's words too, but there the change goes through wlr-randr and is kept in its config.
            disp_ro = on_umb
        end
        if not ok or type(list) ~= "table" then return done and done() end
        local mons = {}
        for _, j in ipairs(list) do
            local modes = {}
            for _, mode in ipairs(j.availableModes or {}) do modes[#modes + 1] = mode end
            mons[#mons + 1] = {
                name = j.name, desc = j.description or "", key = disp_key_of(j), w = j.width, h = j.height, hz = j.refreshRate or 60,
                x = j.x, y = j.y, scale = disp_snap_scale(j.scale or 1), transform = j.transform or 0, modes = modes,
                sdrb = j.sdrBrightness or 1, sdrs = j.sdrSaturation or 1,
            }
        end
        disp_mons = mons
        local fresh = {}
        for _, m in ipairs(mons) do
            -- a draft that is untouched follows the screen; one being edited is left alone
            local d = disp_draft[m.name]
            if not d or not disp_changed(m, d) then fresh[m.name] = disp_spec_of(m) else fresh[m.name] = d end
        end
        disp_draft = fresh
        disp_render()
        if done then done() end
        -- the wallpaper each monitor shows, for the canvas's tiles: only while the Display page is open (the 5-second watch asked for them for
        -- the life of the shell, on every machine, awww or not)
        if not (fact.panel == "settings" and fact.set_page == "pg_disp") then return end
        run("awww", { "query" }, function(o, c)
            if c ~= 0 or not o then return end
            local wp = {}
            for line in o:gmatch("[^\n]+") do
                local name, path = line:match("^:%s*([^:]+):.-currently displaying: image: (.+)$")
                if name then wp[name] = path end
            end
            disp_wp = wp
            disp_render()
        end)
    end)
end
disp_wm.read = disp_read                  -- for disp_wm.live, written above it
-- (what each monitor's card says: at once only where wlr-randr is there to do it)
run("which", { "wlr-randr" }, function(_, c) disp_wm.randr = c == 0 end)
function disp_wm.says()
    if disp_wm.randr == false then return tr("pleamar-wm: kept in session.conf for the next login (with wlr-randr installed, changed at once)") end
    return tr("pleamar-wm: tried at once, and kept in session.conf")
end

-- The file `hyprland.lua` loads: every monitor that has been kept, connected or not.
local function disp_write_file()
    local lines = {
        "-- Written by Vitreus (Settings > Display); edits here are overwritten.",
        "-- hyprland.lua loads it at its end, so it wins for the monitors it names.",
    }
    local names = {}
    for name in pairs(disp_saved) do names[#names + 1] = name end
    table.sort(names)
    local specs = {}
    for _, name in ipairs(names) do specs[name] = disp_saved[name] end
    lines[#lines + 1] = disp_spec_code(specs)
    local body = table.concat(lines, "\n") .. "\n"
    with_dirs(function(d)
        pcall(sys.call, "files.write", "vitreus_monitors.lua", body)
        local hypr = d.conf:gsub("/pleamar/shells/vitreus$", "/hypr")
        run("cp", { "-f", d.data .. "/vitreus_monitors.lua", hypr .. "/vitreus_monitors.lua" }, function() end)
        pcall(sys.call, "files.write", "display.json", { saved = disp_saved })
        if on_niri then iris_fx.apply_niri() end           -- niri keeps them in vitreus.kdl, beside the room round the windows
    end)
end

-- Sends specs to the compositor; answers whether it took them. Under Umbriel this is wlr-randr (already kept
-- profiles are applied at once, without a trial); on Hyprland it is `hl.monitor` through `hyprctl eval`.
local function disp_send(specs, then_)
    if on_umb then
        local drafts = {}
        for name, d in pairs(specs) do
            drafts[#drafts + 1] = { name = name, res = d.res, hz = d.hz, x = d.x, y = d.y,
                scale = d.scale == "auto" and 1 or d.scale, transform = d.transform or 0 }
        end
        table.sort(drafts, function(a, b) return a.name < b.name end)
        disp_wm.live(drafts, function(how, why)
            if how == "ok" then
                then_(true)
            elseif how == "nomode" then
                text.disp_msg = require("logic/i18n")()("{why}: nothing was changed.", { why = why })
            elseif how == "noask" then
                text.disp_msg = tr("wlr-randr is not installed: nothing was changed.")
            else
                text.disp_msg = tr("Umbriel would not take that layout: nothing was changed.")
            end
        end)
        return
    end
    run("hyprctl", { "eval", disp_spec_code(specs) }, function(out, code)
        local ok = code == 0 and (out or ""):match("^%s*ok") ~= nil
        if not ok then text.disp_msg = require("logic/i18n")()("Hyprland did not take it: {why}", { why = (out or ""):gsub("%s+$", "") }) end
        after(900, function() disp_read(function() then_(ok) end) end)
    end)
end

local function disp_trial_text()
    text.disp_trial_text = require("logic/i18n")()("Keep these display settings? Putting them back in {n} s", { n = disp_trial })
end

-- A new mode makes the shell start again at once, trial or not (logic/monitor_height.luau: its surface keeps the size it had, and the Keep button
-- could be off the new screen). So a trial is written down as it starts and picked up by the next run, which asks again on the page at the new
-- size; a trial held only in memory would be lost with the restart, the question gone and nothing to put back.
local function disp_trial_save(ends, restored)
    pcall(sys.call, "files.write", "display-trial.json", { ends = ends, before = disp_before, restored = restored == true, wm = disp_wm.trial })
end
local function disp_trial_clear()
    pcall(sys.call, "files.write", "display-trial.json", {})
end

local function disp_keep()
    local wm = disp_wm.trial
    disp_wm.trial = nil
    disp_trial, disp_before = 0, nil
    disp_trial_clear()
    fact.disp_trial = 0
    if wm and on_umb then   -- Umbriel: kept means written to the file of Vitreus's own in its config
        disp_wm.keep_umb(wm, function(ok)
            text.disp_msg = ok and tr("Kept, and saved to your Umbriel config.") or tr("Kept for now, but the Umbriel config could not be written.")
        end)
        return
    end
    if wm then           -- pleamar-wm: kept means written down for the next login
        disp_wm.write(wm.lines, wm.names, function(ok) text.disp_msg = ok and tr("Kept, and saved to session.conf.") or tr("Kept for now, but session.conf could not be written.") end)
        return
    end
    for _, m in ipairs(disp_mons) do
        disp_saved[m.name] = disp_spec_of(m)
        disp_draft[m.name] = disp_spec_of(m)
    end
    disp_render()
    disp_write_file()
    text.disp_msg = tr("Kept, and saved for the next start.")
end

local function disp_revert()
    if disp_wm.trial then
        local wm = disp_wm.trial
        disp_wm.trial = nil
        disp_trial, disp_before = 0, nil
        fact.disp_trial = 0
        disp_trial_clear()
        disp_wm.live(wm.before, function(how)
            text.disp_msg = how == "ok" and tr("Put back.") or tr("The monitors could not be put back now: they are as before at your next login.")
        end)
        return
    end
    if not disp_before then return end
    local before = disp_before
    disp_trial, disp_before = 0, nil
    fact.disp_trial = 0
    disp_trial_clear()
    disp_send(before, function()
        for _, m in ipairs(disp_mons) do disp_draft[m.name] = disp_spec_of(m) end
        disp_render()
        text.disp_msg = tr("Put back.")
    end)
end

local function disp_apply()
    if disp_trial > 0 then return end
    if disp_ro then
        return disp_wm.apply(function(trial)
            disp_wm.trial = trial
            disp_before = { wm = true }
            disp_trial = DISP_TRIAL
            fact.disp_trial = DISP_TRIAL
            disp_trial_save(os.time() + DISP_TRIAL)
            disp_trial_text()
            text.disp_msg = ""
        end)
    end
    local specs = {}
    -- every position is measured from the top left of the whole arrangement
    local mx, my = math.huge, math.huge
    for _, m in ipairs(disp_mons) do
        local d = disp_draft[m.name]
        mx, my = math.min(mx, d.x), math.min(my, d.y)
    end
    for _, m in ipairs(disp_mons) do
        local d = disp_copy(disp_draft[m.name])
        d.x, d.y = d.x - mx, d.y - my
        -- only what is different from what is on the screen is sent: a monitor that was not touched is not told anything
        if disp_changed(m, d) then specs[m.name] = d end
    end
    if next(specs) == nil then
        text.disp_msg = tr("Nothing to change.")
        return
    end
    disp_before = {}
    for name in pairs(specs) do
        for _, m in ipairs(disp_mons) do
            if m.name == name then disp_before[name] = disp_spec_of(m) end
        end
    end
    text.disp_msg = tr("Applying…")
    disp_trial_save(os.time() + DISP_TRIAL)
    disp_send(specs, function(ok)
        if not ok then
            disp_before = nil
            disp_trial_clear()
            return
        end
        disp_trial = DISP_TRIAL
        fact.disp_trial = DISP_TRIAL
        disp_trial_save(os.time() + DISP_TRIAL)
        disp_trial_text()
        text.disp_msg = ""
    end)
end

every(1000, function()
    if disp_trial <= 0 then return end
    disp_trial = disp_trial - 1
    fact.disp_trial = disp_trial
    if disp_trial <= 0 then
        disp_revert()
    else
        disp_trial_text()
    end
end)

-- ── the page's events ──
local function disp_edit(fn)
    local m = disp_mons[disp_sel]
    if not m then return end
    fn(m, disp_draft[m.name])
    disp_render()
end
on("disp_pick_mon", function(i) disp_sel = math.max(1, math.min(#disp_mons, i + 1)); disp_render() end)
on("disp_pick_res", function(i)
    disp_edit(function(m, d)
        local order, by = disp_options(m)
        local res = order[i + 1]
        if not res then return end
        d.res = res
        -- keep the refresh rate if the new resolution has it, else the highest
        local has = false
        for _, hz in ipairs(by[res]) do if hz == d.hz then has = true end end
        if not has then d.hz = by[res][1] end
    end)
end)
on("disp_pick_hz", function(i)
    disp_edit(function(m, d)
        local _, by = disp_options(m)
        local hz = (by[d.res] or {})[i + 1]
        if hz then d.hz = hz end
    end)
end)
on("disp_pick_scale", function(i) disp_edit(function(_, d) d.scale = (on_umb and i == 0) and 1 or DISP_SCALES[i + 1] or d.scale end) end)
on("disp_rot_mon", function(i)
    local m = disp_mons[i + 1]
    if not m then return end
    disp_sel = i + 1
    disp_edit(function(_, d) d.transform = ((d.transform or 0) % 4 + 1) % 4 end)
end)
on("disp_pick_rot", function(i) disp_edit(function(_, d) d.transform = i end) end)
-- The sliders: SDR brightness from 1.0 to 2.0, saturation from 0.9 to 1.1, in hundredths.
local function sdrb_pick(t) disp_edit(function(_, d) d.sdrb = math.floor((1 + math.max(0, math.min(1, t))) * 100 + 0.5) / 100 end) end
local function sdrs_pick(t) disp_edit(function(_, d) d.sdrs = math.floor((0.9 + 0.2 * math.max(0, math.min(1, t))) * 100 + 0.5) / 100 end) end
on("disp_sdrb_set", sdrb_pick)
on("disp_sdrs_set", sdrs_pick)
-- The SDR values are also fields: pressing the number shown turns it into one, so the decimal can be typed as it is
-- (pages/display.plm). It opens empty, with what the row reads now as its placeholder, and Enter keeps what was typed:
-- the number is held to the row's own range (1.00 to 2.00, or 0.90 to 1.10) and written through the same path as a drag.
on("disp_num_open", function()
    text.disp_num_ph = if fact.disp_num_row > 0.5 then text.disp_sdrs_text else text.disp_sdrb_text   -- what it has now, said while the field is empty
    text.disp_num_seen = text.disp_num_ph          -- what the field shows now, measured to keep it at the right edge
    text.disp_num_in = ""
    fact.disp_num_edit = 1
    focus("disp_num_in")
end)
on("disp_num_close", function()
    if fact.disp_num_edit > 0.5 then focus(); fact.disp_num_edit = 0 end
end)
on("text:disp_num_in", function(v)
    v = (v or ""):gsub(",", ".")                    -- a typed comma is the decimal point
    v = v:gsub("[^%d%.]", "")                       -- digits and the point only
    local dot = v:find("%.")                        -- at most one point: only the first stays
    if dot then v = v:sub(1, dot) .. v:sub(dot + 1):gsub("%.", "") end
    if #v > 5 then v = v:sub(1, 5) end              -- at most 5 characters: 1.25, 0.95, 2; leading zeros stay
    if v ~= text.disp_num_in then text.disp_num_in = v end
    text.disp_num_seen = if v ~= "" then v else text.disp_num_ph
end)
on("submit:disp_num_in", function(v)
    local n = tonumber(v or "")
    if n and fact.disp_num_edit > 0.5 then
        if fact.disp_num_row > 0.5 then             -- saturation: 0.90 to 1.10
            n = math.max(0.9, math.min(1.1, n))     -- empty keeps what the row has; past the end is held to it
            sdrs_pick(math.max(0, math.min(1, (n - 0.9) / 0.2)))
        else                                        -- brightness: 1.00 to 2.00
            n = math.max(1, math.min(2, n))
            sdrb_pick(math.max(0, math.min(1, n - 1)))
        end
    end
    focus()
    fact.disp_num_edit = 0
end)
on("fact:disp_scroll_to", function()
    if fact.disp_num_edit > 0.5 then focus(); fact.disp_num_edit = 0 end   -- any scroll of the page closes the field
end)
on("disp_apply", disp_apply)
on("disp_keep", disp_keep)
on("disp_revert", disp_revert)
on("disp_reset", function()
    for _, m in ipairs(disp_mons) do disp_draft[m.name] = disp_spec_of(m) end
    disp_render()
end)
on("disp_refresh", function() disp_read() end)

-- Dragging a monitor on the canvas: the page says where the pointer is (canvas units, in `fact.disp_px/py`) when it
-- grabs a box and as it moves; the box keeps the distance it was grabbed at, and snaps to the edges of the others.
on("disp_grab", function()
    local i = fact.disp_grab_i + 1
    local m = disp_mons[i]
    if not m or not disp_grab_origin then return end
    disp_sel = i
    local d = disp_draft[m.name]
    local o = disp_grab_origin
    local f = o.f
    disp_grab = { i = i, dx = fact.disp_px - (o.ox + (d.x - o.x0) * f), dy = fact.disp_py - (o.oy + (d.y - o.y0) * f) }
    disp_render()
end)
on("disp_drag", function()
    if not disp_grab or not disp_grab_origin then return end
    local m = disp_mons[disp_grab.i]
    if not m then return end
    local d = disp_draft[m.name]
    local o = disp_grab_origin
    local f = o.f
    local x = o.x0 + (fact.disp_px - disp_grab.dx - o.ox) / f
    local y = o.y0 + (fact.disp_py - disp_grab.dy - o.oy) / f
    local w, h = disp_size(m, d)
    local snap = 4 / f                     -- four canvas units, in desk pixels: close enough to feel the edge, not to fight the pointer
    for _, other in ipairs(disp_mons) do
        if other ~= m then
            local od = disp_draft[other.name]
            local ow, oh = disp_size(other, od)
            -- edge to edge, and lined up on the other axis
            local xs = { od.x + ow, od.x - w, od.x, od.x + ow - w }
            local ys = { od.y + oh, od.y - h, od.y, od.y + oh - h }
            for _, c in ipairs(xs) do if math.abs(x - c) < snap then x = c end end
            for _, c in ipairs(ys) do if math.abs(y - c) < snap then y = c end end
        end
    end
    d.x, d.y = math.floor(x + 0.5), math.floor(y + 0.5)
    disp_render()
end)
on("disp_drop", function() disp_grab = nil end)
-- Buttons over the canvas: side by side, or the two swapped.
on("disp_arrange", function()
    local x = 0
    for _, m in ipairs(disp_mons) do
        local d = disp_draft[m.name]
        local w = disp_size(m, d)
        d.x, d.y = x, 0
        x = x + w
    end
    disp_render()
end)
on("disp_swap", function()
    -- the order left to right, turned round, and packed side by side again
    if #disp_mons < 2 then return end
    local order = {}
    for _, m in ipairs(disp_mons) do order[#order + 1] = m end
    table.sort(order, function(a, b) return disp_draft[a.name].x < disp_draft[b.name].x end)
    local x = 0
    for i = #order, 1, -1 do
        local d = disp_draft[order[i].name]
        local w = disp_size(order[i], d)
        d.x, d.y = x, 0
        x = x + w
    end
    disp_render()
end)

-- ── profiles ──
local function disp_topology_key()
    local keys = {}
    for _, m in ipairs(disp_mons) do keys[#keys + 1] = m.key end
    table.sort(keys)
    return table.concat(keys, " + ")
end
on("disp_profile_save", function()
    if #disp_mons == 0 then return end
    local key = disp_topology_key()
    local specs = {}
    for _, m in ipairs(disp_mons) do specs[m.name] = disp_spec_of(m) end
    -- a set of displays has one profile: saving again replaces it
    for i, p in ipairs(disp_profiles) do
        if p.key == key then table.remove(disp_profiles, i) break end
    end
    local name = ((text.disp_profile_name or ""):gsub("^%s+", ""):gsub("%s+$", ""))
    if name == "" then name = require("logic/i18n")()("Profile {n}", { n = #disp_profiles + 1 }) end
    table.insert(disp_profiles, 1, { name = name, key = key, mons = specs })
    while #disp_profiles > 4 do table.remove(disp_profiles) end   -- (four: the page has four rows; a fifth and sixth were kept, unseen, and still put on by themselves)
    text.disp_profile_name = ""
    disp_profiles_save()
    disp_render()
    text.disp_msg = require("logic/i18n")()("Saved “{name}”.", { name = name })
end)
on("disp_profile_apply", function(i)
    local p = disp_profiles[i + 1]
    if not p then return end
    for name, spec in pairs(p.mons) do
        if disp_draft[name] then
            local c = disp_copy(spec)
            if on_umb and c.scale == "auto" then c.scale = 1 end   -- Umbriel has no automatic scale
            disp_draft[name] = c
        end
    end
    disp_render()
    disp_apply()
end)
on("disp_profile_delete", function(i)
    table.remove(disp_profiles, i + 1)
    disp_profiles_save()
    disp_render()
end)
on("disp_auto_toggle", function()
    disp_auto = not disp_auto
    disp_profiles_save()
    fact.disp_auto = disp_auto
end)

-- Plugging a display in or out: the set of displays that is there changes, and if a profile was saved for exactly
-- that set (and automatic arrangement is on) it is put on, without the trial: it is one the user has already kept.
local function disp_watch()
    disp_read(function()
        local key = disp_topology_key()
        if disp_key_seen ~= nil and key ~= disp_key_seen and disp_auto and disp_trial <= 0 then
            for _, p in ipairs(disp_profiles) do
                if p.key == key then
                    local specs = {}
                    for name, spec in pairs(p.mons) do
                        if disp_draft[name] then specs[name] = disp_copy(spec) end
                    end
                    disp_key_seen = key
                    if next(specs) == nil then return end   -- (none of its monitors is here by those names: nothing to send, rather than an empty change that "failed")
                    disp_send(specs, function() text.disp_msg = require("logic/i18n")()("Put on the profile “{name}”.", { name = p.name }) end)
                    return
                end
            end
        end
        disp_key_seen = key
    end, 4)
end

do
    local ok, saved = pcall(sys.ask, "files.read", "display-profiles.json", "json")
    if ok and type(saved) == "table" then
        if type(saved.auto) == "boolean" then disp_auto = saved.auto end
        if type(saved.profiles) == "table" then disp_profiles = saved.profiles end
    end
    local ok2, kept = pcall(sys.ask, "files.read", "display.json", "json")
    if ok2 and type(kept) == "table" and type(kept.saved) == "table" then disp_saved = kept.saved end
end
-- A change was on trial when the shell last stopped (it starts again on a new mode): ask again, here on the page, with the time it had, or a fresh
-- fifteen seconds the first time (the start itself ate most of the first lot). One that has already had its second chance is put back.
do
    local ok, t = pcall(sys.ask, "files.read", "display-trial.json", "json")
    if ok and type(t) == "table" and type(t.before) == "table" and next(t.before) ~= nil then
        disp_before = t.before
        if type(t.wm) == "table" and type(t.wm.before) == "table" then disp_wm.trial = t.wm end
        if t.restored and (tonumber(t.ends) or 0) <= os.time() then
            disp_revert()
        else
            disp_trial = DISP_TRIAL
            fact.disp_trial = DISP_TRIAL
            disp_trial_save(os.time() + DISP_TRIAL, true)
            disp_trial_text()
            text.disp_msg = ""
            after(1500, function() fact.set_page = "pg_disp"; set_panel("settings") end)
        end
    end
end
disp_read()
every(5000, function() if disp_trial <= 0 and disp_grab == nil then disp_watch() end end)
end

-- ── Weather, for the calendar panel ──────────────────────────────────────────────────────
-- Fetched from Open-Meteo: the place is found by IP (ipwho.is) unless `location` is set
-- in `weather-config.json` in Vitreus's data folder, when it is looked up by name; then the current
-- conditions and the next seven days. `units` there is "fahrenheit" (the default) or "celsius".
-- The sandbox has no JSON parser for what curl brings, so curl writes each answer into the data folder
-- and `files.read` parses it.
-- (In a block of its own, like the Display page's: the file's top level is near Luau's limit of 200 locals in one scope.)
do
local wx_cfg = { location = "", units = "fahrenheit" }
local wx_loc = nil                        -- { lat, lon }
local wx_busy = false
local WX_DESC = {
    [0] = "Clear sky", [1] = "Mainly clear", [2] = "Partly cloudy", [3] = "Overcast",
    [45] = "Foggy", [48] = "Rime fog", [51] = "Light drizzle", [53] = "Drizzle", [55] = "Dense drizzle",
    [56] = "Freezing drizzle", [57] = "Freezing drizzle", [61] = "Slight rain", [63] = "Rain", [65] = "Heavy rain",
    [66] = "Freezing rain", [67] = "Freezing rain", [71] = "Light snow", [73] = "Snow", [75] = "Heavy snow",
    [77] = "Snow grains", [80] = "Light showers", [81] = "Showers", [82] = "Violent showers",
    [85] = "Snow showers", [86] = "Heavy snow showers", [95] = "Thunderstorm", [96] = "Thunderstorm, hail",
    [99] = "Severe thunderstorm",
}
-- (The strip's day names are one row a language, split where they are written: a key for each would clash with "Sun", the sky's own word.)

-- 0 clear · 1 partly cloudy · 2 cloud · 3 fog · 4 rain · 5 snow · 6 storm
local function wx_kind(code)
    if code == 0 then return 0 end
    if code == 1 or code == 2 then return 1 end
    if code == 3 then return 2 end
    if code == 45 or code == 48 then return 3 end
    if (code >= 51 and code <= 67) or (code >= 80 and code <= 82) then return 4 end
    if (code >= 71 and code <= 77) or code == 85 or code == 86 then return 5 end
    if code >= 95 then return 6 end
    return 2
end

local function wx_round(x) return math.floor(x + 0.5) end
local function urlenc(s) return (s:gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end)) end

--  The sky over the calendar: where the sun is between sunrise and sunset (0 to 1), how much daylight there is (0 night, 1 day, the twilight in between),
--  the moon's phase, and the next 24 hours of temperature. Worked out again every few minutes, so the sun crosses the card through the day.
wx_sky = { rise = nil, set = nil, hours = nil }
function wx_sky.hm(iso)          -- "2026-11-14T07:12" -> minutes since midnight
    local h, m = tostring(iso or ""):match("T(%d+):(%d+)")
    if not h then return nil end
    return tonumber(h) * 60 + tonumber(m)
end
function wx_sky.clock(mins)
    return clock_text(math.floor(mins / 60), math.floor(mins % 60), "lower")
end
function wx_sky_tick()
    -- The clock of the place the weather is for: its sunrise, sunset and hours are in its own time (`timezone=auto`), so the machine's own
    -- clock put a Tokyo forecast's day in the night of a machine in Madrid.
    local t = wx_sky.off and os.date("!*t", os.time() + wx_sky.off) or os.date("*t")
    local now = t.hour * 60 + t.min + t.sec / 60
    local r, st = wx_sky.rise, wx_sky.set
    if r and st and st > r then
        fact.wx_sun = math.max(0, math.min(1, (now - r) / (st - r)))
        local edge = math.min(now - r, st - now)              -- minutes into the day from the nearer end (negative at night)
        fact.wx_dl = math.max(0, math.min(1, (edge + 35) / 70))
    else
        fact.wx_sun = 0.5
        fact.wx_dl = (t.hour >= 7 and t.hour < 18) and 1 or 0
    end
    --  The moon: days since a known new moon (2000-01-06 18:14 UTC), over the synodic month.
    local days = (os.time() - 947182440) / 86400
    fact.wx_moon = (days / 29.530588853) % 1
    --  The hours: from the one we are in, 25 of them.
    local hrs = wx_sky.hours
    if type(hrs) == "table" and type(hrs.time) == "table" then
        local stamp = string.format("%04d-%02d-%02dT%02d:00", t.year, t.month, t.day, t.hour)
        local first = nil
        for i, ts in ipairs(hrs.time) do if ts == stamp then first = i break end end
        -- (an hour not in the forecast, an old one kept from offline: its first hour was shown as "Now", hours stale. The strip is left as it was.)
        if not first then return end
        local rows, lo, hi = {}, 1e9, -1e9
        for j = 0, 24 do
            local i = first + j
            local v = hrs.temperature_2m and hrs.temperature_2m[i]
            if type(v) ~= "number" then break end
            local hh = tonumber(tostring(hrs.time[i]):match("T(%d+)")) or 0
            rows[#rows + 1] = {
                t = v, deg = wx_round(v) .. "°",
                label = j == 0 and tr("Now") or clock_text(hh, 0, "hour"),
                kind = wx_kind((hrs.weather_code and hrs.weather_code[i]) or 3),
                p = (hrs.precipitation_probability and hrs.precipitation_probability[i]) or 0,
            }
            lo, hi = math.min(lo, v), math.max(hi, v)
        end
        if #rows > 1 then
            model.wx_hrs = rows
            fact.wx_hlo = lo
            fact.wx_hhi = hi
            fact.wx_hn = #rows
        end
    end
end
function wx_sky_take(w)
    local dd = w.daily or {}
    wx_sky.rise = wx_sky.hm(dd.sunrise and dd.sunrise[1])
    wx_sky.set = wx_sky.hm(dd.sunset and dd.sunset[1])
    text.wx_rise = wx_sky.rise and wx_sky.clock(wx_sky.rise) or "—"
    text.wx_set = wx_sky.set and wx_sky.clock(wx_sky.set) or "—"
    wx_sky.hours = w.hourly
    wx_sky.off = tonumber(w.utc_offset_seconds)
    local c = w.current or {}
    fact.wx_wind_n = type(c.wind_speed_10m) == "number" and c.wind_speed_10m or 5
    if type(c.wind_direction_10m) == "number" then
        -- which way the clouds drift across the card: wind from the west (270) pushes them right
        fact.wx_wdir = math.sin(math.rad(c.wind_direction_10m)) > 0 and -1 or 1
    end
    wx_sky_tick()
end

local function wx_show(w)
    if type(w) ~= "table" or type(w.current) ~= "table" or type(w.daily) ~= "table" then return false end
    local sym = wx_cfg.units == "celsius" and "°C" or "°F"
    local code = w.current.weather_code or 3
    text.wx_temp = wx_round(w.current.temperature_2m or 0) .. sym
    text.wx_desc = WX_DESC[code] and tr(WX_DESC[code]) or "—"
    fact.wx_kind = wx_kind(code)
    -- The details beside the temperature (an older cached forecast has none of them: a dash until the next one arrives).
    local c = w.current
    local function nz(v, f) if type(v) == "number" then return f(v) end return "—" end
    text.wx_feels = nz(c.apparent_temperature, function(v) return wx_round(v) .. "°" end)
    text.wx_hum = nz(c.relative_humidity_2m, function(v) return wx_round(v) .. "%" end)
    local dirs = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
    text.wx_wind = nz(c.wind_speed_10m, function(v)
        local d = type(c.wind_direction_10m) == "number" and (" " .. dirs[math.floor((c.wind_direction_10m + 22.5) / 45) % 8 + 1]) or ""
        return wx_round(v) .. (wx_cfg.units == "celsius" and " km/h" or " mph") .. d
    end)
    local pp = w.daily.precipitation_probability_max
    text.wx_rain = nz(type(pp) == "table" and pp[1] or nil, function(v) return wx_round(v) .. "%" end)
    local rows = {}
    local dd = w.daily
    local wxd = string.split(tr("Sun Mon Tue Wed Thu Fri Sat"), " ")
    for i = 1, math.min(7, #(dd.time or {})) do
        local y, m, d = dd.time[i]:match("^(%d+)-(%d+)-(%d+)$")
        local label = "—"
        if y then
            local wd = os.date("*t", os.time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 })).wday
            label = wxd[wd]
        end
        rows[i] = {
            label = label, kind = wx_kind(dd.weather_code[i] or 3),
            hi = wx_round(dd.temperature_2m_max[i]) .. "°", lo = wx_round(dd.temperature_2m_min[i]) .. "°",
            today = i == 1,
        }
    end
    model.wx_days = rows
    --  The calendar's sky: each day's high and low as numbers (the week's range bars), the hours ahead (its temperature curve), and where the sun is.
    local wlo, whi = 1e9, -1e9
    for i = 1, #rows do
        local hn, ln = dd.temperature_2m_max[i] or 0, dd.temperature_2m_min[i] or 0
        rows[i].hn, rows[i].ln = hn, ln
        rows[i].pop = type(pp) == "table" and pp[i] or 0
        local wcode = dd.weather_code[i] or 3
        rows[i].desc = WX_DESC[wcode] and tr(WX_DESC[wcode]) or ""
        local y, m, d = tostring(dd.time[i] or ""):match("^(%d+)-(%d+)-(%d+)$")
        -- (`days`, the top one, starts at 0 with Sunday; the calendar's `DAYS` lives inside its own block and is nil here: it stopped every forecast)
        rows[i].full = i == 1 and tr("Today") or (y and tr(days[os.date("*t", os.time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 })).wday - 1]) or rows[i].label)
        rows[i].popt = math.floor((rows[i].pop or 0) + 0.5) .. "%"
        wlo, whi = math.min(wlo, ln), math.max(whi, hn)
    end
    if #rows > 0 then fact.wx_wlo = wlo; fact.wx_whi = whi end
    model.wx_days = rows
    wx_sky_take(w)
    fact.wx_ok = true
    if addon_push_wx then addon_push_wx() end
    return true
end

local function wx_read(name)
    local ok, v = pcall(sys.ask, "files.read", name, "json")
    if ok and type(v) == "table" then return v end
    return nil
end
-- (the card's words are written with each forecast, every half hour: the language change rewrites them from the answer already kept)
table.insert(lang_hooks, function() pcall(wx_show, wx_read("wx.json")) end)

local wx_again = false                -- the place was changed while a fetch was out: ask again when it is back
local function wx_done(ok)
    wx_busy = false
    if wx_again then wx_again = false; wx_refresh_now() return end
    if not ok then after(60000, function() if not wx_busy then wx_refresh_now() end end) end
end

local function wx_forecast(d)
    local unit = wx_cfg.units == "celsius" and "celsius" or "fahrenheit"
    local url = "https://api.open-meteo.com/v1/forecast?latitude=" .. wx_loc.lat .. "&longitude=" .. wx_loc.lon
        .. "&current=temperature_2m,weather_code,is_day,apparent_temperature,relative_humidity_2m,wind_speed_10m,wind_direction_10m&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset"
        .. "&hourly=temperature_2m,weather_code,precipitation_probability&forecast_hours=48"
        .. "&wind_speed_unit=" .. (unit == "celsius" and "kmh" or "mph") .. "&temperature_unit=" .. unit .. "&timezone=auto&forecast_days=7"
    run("curl", { "-s", "-L", "--max-time", "10", "-o", d.data .. "/wx.json", url }, function(_, code)
        local shown, fine = pcall(wx_show, wx_read("wx.json"))   -- (an answer with a piece missing is no weather, not an error)
        wx_done(code == 0 and shown and fine)
    end)
end

function wx_refresh_now()
    if wx_busy then return end
    wx_busy = true
    with_dirs(function(d)
        if wx_loc then wx_forecast(d) return end
        local loc = wx_cfg.location
        local url = loc ~= "" and ("https://geocoding-api.open-meteo.com/v1/search?name=" .. urlenc(loc) .. "&count=1&format=json")
            or "https://ipwho.is/"
        run("curl", { "-s", "-L", "--max-time", "10", "-o", d.data .. "/wx-loc.json", url }, function(_, code)
            -- (the place was changed while this was out: its answer is for the old one, and taking it set the old place back, which the
            -- asking-again then fetched instead of the new one)
            if wx_again then return wx_done(true) end
            local r = code == 0 and wx_read("wx-loc.json") or nil
            local lat, lon
            if r and loc ~= "" and type(r.results) == "table" and r.results[1] then
                local g = r.results[1]
                lat, lon = g.latitude, g.longitude
                text.wx_name = tostring(g.name or loc) .. (g.admin1 and (", " .. g.admin1) or "") .. ((g.country_code and g.country_code ~= "US") and (", " .. g.country_code) or "")
                text.wx_place = tostring(g.name or loc)
            elseif r and loc == "" and r.success then
                lat, lon = r.latitude, r.longitude
                text.wx_name = require("logic/i18n")()("Automatic · {place}", { place = tostring(r.city or tr("by your IP")) })
                text.wx_place = tostring(r.city or tr("Here"))
            elseif r and loc ~= "" then
                text.wx_name = tr("Not found")
                wx_done(true)              -- nothing to retry (a place that is not there stays not there), but a change made meanwhile is still asked for
                return
            end
            if lat and lon then
                wx_loc = { lat = lat, lon = lon }
                fact.wx_lat = tonumber(lat) or 0; fact.wx_lon = tonumber(lon) or 0; fact.wx_loc_ok = true
                wx_forecast(d)
            else
                wx_done(false)
            end
        end)
    end)
end

do
    local ok, saved = pcall(sys.ask, "files.read", "weather-config.json", "json")
    if ok and type(saved) == "table" then
        if type(saved.location) == "string" then wx_cfg.location = saved.location end
        if saved.units == "celsius" or saved.units == "fahrenheit" then wx_cfg.units = saved.units end
    else
        pcall(sys.call, "files.write", "weather-config.json", wx_cfg)   -- so there is a file to edit
    end
    pcall(wx_show, wx_read("wx.json"))   -- what was fetched last time, while the new answer is on its way (protected: an error here, at load, stopped the whole logic)
    text.wx_in = wx_cfg.location
    fact.wx_c = wx_cfg.units == "celsius"
end
local function wx_save() pcall(sys.call, "files.write", "weather-config.json", wx_cfg) end
local function wx_apply(q)
    wx_cfg.location = ((q or ""):gsub("^%s+", ""):gsub("%s+$", ""))
    text.wx_in = wx_cfg.location
    wx_save()
    wx_loc = nil
    text.wx_name = tr("Looking…")
    if wx_busy then wx_again = true else wx_refresh_now() end
end
on("wx_set", function() wx_apply(text.wx_in) end)
on("submit:wx_in", function() wx_apply(text.wx_in) end)
on("wx_auto", function() wx_apply("") end)
on("wx_units_set", function(i)
    local c = i >= 0.5
    wx_cfg.units = c and "celsius" or "fahrenheit"
    fact.wx_c = c
    wx_save()
    if wx_busy then wx_again = true else wx_refresh_now() end
end)
wx_refresh_now()
every(1800000, wx_refresh_now)           -- every half hour
every(120000, function() pcall(wx_sky_tick) end)   -- the sun and the hours move on between fetches
end

-- ── Settings > Hyprland ───────────────────────────────────────────────────────────────────────────────────────
-- Window-manager knobs: layout, gaps, border resize, tearing, animations and input. The values
-- shown are what Hyprland says now. A change is sent with `hyprctl eval` at once, and once it has settled it is
-- written to vitreus_hypr.lua, which hyprland.lua loads at its end (the installer adds the line, also to an older install) so it wins on the next start.
do
    local LAYOUTS = { "dwindle", "master", "scrolling" }
    local hy = { layout = 3, gaps = 5, round = 10, border = 3, blur = 3, blur_on = true, passes = 1, resize = false, tear = false, anim = true, sens = 0, follow = 1, nat = false, center = 0, colw = 1, single = false }
    local hy_waiting = false

    -- The windows' corners follow the theme: each theme has its own rounding (concentric with the shell's frame: Retro and Cyber are squarer, by the 73 % the drawers take),
    -- and the slider edits the current theme's, which is kept in hy-round.json and comes back when that theme is picked again.
    -- The frame's inner corner is `rc` in vitreus.plm: (26 - 19 * sq) * 1.35, 35 px on Glass and UwU, 9 on Retro and Cyber. A window sits about 13 px inside it
    -- (24 gap - 8 * 1.35 frame), so the window's own corner, concentric with the frame's, is that minus 13: 22 and (almost) square.
    local hy_round_by = {}
    local hy_theme = nil
    do
        local ok, saved = pcall(sys.ask, "files.read", "hy-round.json", "json")
        if ok and type(saved) == "table" then
            for k, v in pairs(saved) do if type(v) == "number" then hy_round_by[k] = math.floor(math.max(0, math.min(30, v))) end end
        end
    end

    -- Reading the options answers twelve times, each answer used to write every fact again; they are written once, when the answers have settled.
    local hy_dirty = false
    local function hy_show_now()
        hy_dirty = false
        fact.hy_layout = hy.layout
        fact.hy_gaps = hy.gaps
        fact.hy_round = (not on_hyprland and not on_niri and pwm_round) or hy.round      -- (on pleamar-wm the shell's corners are its windows', Settings > Pleamar-WM: wm_send)
        fact.hy_border = hy.border
        fact.hy_blur = hy.blur_on and hy.blur or 0
        text.hy_blur_text = hy.blur_on and string.format("%d", hy.blur) or "Off"
        fact.hy_resize = hy.resize
        fact.hy_tear = hy.tear
        fact.hy_anim = hy.anim
        fact.hy_sens = hy.sens
        fact.hy_follow = hy.follow
        fact.hy_nat = hy.nat
        fact.ni_center = hy.center
        fact.ni_colw = hy.colw
        fact.ni_single = hy.single
        text.hy_gaps_text = string.format("%d px", hy.gaps)
        local sc = (LAYOUTS[hy.layout] == "scrolling") and hy.gaps or 0          -- the scrolling layout's extra room at the sides (see iris_fx.gaps_code)
        if sc ~= iris_fx.side_comp then
            iris_fx.side_comp = sc
            if iris_fx.apply_hypr then iris_fx.apply_hypr() end
        end
        text.hy_round_text = string.format("%d px", hy.round)
        text.hy_border_text = string.format("%d px", hy.border)
        text.hy_sens_text = num_text("%.2f", hy.sens)
    end
    local function hy_show()
        if hy_dirty then return end
        hy_dirty = true
        after(80, hy_show_now)
    end

    local function b(v) return v and "true" or "false" end
    local hy_reduced = false      -- the system asks for less motion: Hyprland's animations are off meanwhile, live only (never written to vitreus_hypr.lua)
    local function hy_code(saved)
        return string.format(
            "hl.config({ general = { gaps_in = %d, border_size = %d, layout = \"%s\", resize_on_border = %s, allow_tearing = %s }, " ..
            "decoration = { rounding = %d, blur = { enabled = %s, size = %d, passes = %d } }, animations = { enabled = %s }, input = { sensitivity = %.2f, follow_mouse = %d, touchpad = { natural_scroll = %s } } })",
            hy.gaps, hy.border, LAYOUTS[hy.layout], b(hy.resize), b(hy.tear), hy.round, b(hy.blur_on), hy.blur, hy.passes, b(hy.anim and (saved or not hy_reduced)), hy.sens, hy.follow, b(hy.nat))
    end

    local function hy_write_file()
        local body = "-- Written by Vitreus (Settings > Hyprland); edits here are overwritten.\n" ..
            "-- hyprland.lua loads it at its end, so it wins over the values there.\n" .. hy_code(true) .. "\n"
        with_dirs(function(d)
            pcall(sys.call, "files.write", "vitreus_hypr.lua", body)
            local hypr = d.conf:gsub("/pleamar/shells/vitreus$", "/hypr")
            run("cp", { "-f", d.data .. "/vitreus_hypr.lua", hypr .. "/vitreus_hypr.lua" }, function() end)
        end)
    end

    -- niri: the same facts, from and to niri-set.json / vitreus.kdl (see `iris_fx.niri_code`) in place of hyprctl. What config.kdl has is what the page shows until it is changed.
    local niri_apply_waiting, niri_ready = false, false
    local niri_read
    local function niri_changed()
        iris_fx.niri_load()
        if not niri_ready then            -- nothing of niri's has been read yet: read it first, so the values written are config.kdl's but for the one that changed
            local r = hy.round
            niri_read(function() niri_ready = true; hy.round = r; niri_changed() end)
            return
        end
        hy_show()
        local n = niri_set
        n.gaps, n.round, n.border, n.sens, n.follow = hy.gaps, hy.round, hy.border, hy.sens, hy.follow
        n.nat, n.anim, n.center, n.colw, n.single = hy.nat, hy.anim, hy.center, hy.colw, hy.single
        pcall(sys.call, "files.write", "niri-set.json", n)
        if niri_apply_waiting then return end
        niri_apply_waiting = true
        after(250, function()
            niri_apply_waiting = false
            iris_fx.apply_niri()
        end)
    end
    niri_read = function(after_read)
        iris_fx.niri_load()
        with_dirs(function(d)
            local cfg = d.conf:gsub("/pleamar/shells/vitreus$", "/niri") .. "/config.kdl"
            run("cat", { cfg }, function(out, code)
                local t = {}
                for line in ((code == 0 and out) or ""):gmatch("[^\n]+") do t[#t + 1] = (line:gsub("//.*$", "")) end
                local txt = table.concat(t, "\n")
                local function has(pat) return txt:find(pat) ~= nil end
                hy.gaps = tonumber(txt:match("\n%s*gaps%s+([%d%.]+)")) or 16
                hy.round = 0
                hy.border = tonumber(txt:match("focus%-ring%s*{[^}]-width%s+([%d%.]+)")) or 4
                if has("focus%-ring%s*{%s*off") then hy.border = 0 end
                hy.follow = has("\n%s*focus%-follows%-mouse") and 1 or 0
                hy.nat = has("\n%s*natural%-scroll")
                hy.anim = not has("animations%s*{[^}]-\n%s*off")
                local c = txt:match('center%-focused%-column%s+"([%a%-]+)"')
                hy.center = c == "always" and 1 or (c == "on-overflow" and 2 or 0)
                hy.single = has("\n%s*always%-center%-single%-column")
                local pr = tonumber(txt:match("default%-column%-width%s*{%s*proportion%s+([%d%.]+)"))
                hy.colw = pr and (pr < 0.4 and 0 or (pr < 0.6 and 1 or (pr < 0.9 and 2 or 3))) or 1
                hy.sens = 0
                -- what the page itself has changed wins
                local n = niri_set
                if n.gaps then hy.gaps = n.gaps end
                if n.round then hy.round = n.round end
                if n.border then hy.border = n.border end
                if n.sens then hy.sens = n.sens end
                if n.follow ~= nil then hy.follow = n.follow end
                if n.nat ~= nil then hy.nat = n.nat end
                if n.anim ~= nil then hy.anim = n.anim end
                if n.center ~= nil then hy.center = n.center end
                if n.colw ~= nil then hy.colw = n.colw end
                if n.single ~= nil then hy.single = n.single end
                niri_ready = true
                hy_show()
                if after_read then after_read() end
            end)
        end)
    end

    local function hy_changed()
        if on_niri then return niri_changed() end
        hy_show()
        -- Only on Hyprland, and only once its own values have been read: a change of theme comes here under pleamar-wm too, and `hy` is then still
        -- the defaults (the scrolling layout, gaps of 5...), which were sent nowhere but SAVED, into ~/.config/hypr, for the next Hyprland login.
        if not on_hyprland then return end
        if not hy.ready then return hy_read_again() end
        hy_dirty = true
        run("hyprctl", { "eval", hy_code() }, function() end)
        if hy_waiting then return end
        hy_waiting = true
        after(800, function()
            hy_waiting = false
            hy_write_file()
        end)
    end

    -- One `hyprctl --batch` for all twelve options, not twelve commands: starting a command from this shell costs about 30 ms each, so reading
    -- them one by one froze the whole shell for half a second. Each answer is a line like `int: 3` (or `str:`, `float:`, `bool:`, `css gap data:`).
    local HY_OPTS = { "general:layout", "general:gaps_in", "general:border_size", "decoration:rounding", "decoration:blur:size",
        "decoration:blur:passes", "general:resize_on_border", "general:allow_tearing", "animations:enabled", "input:sensitivity",
        "input:follow_mouse", "input:touchpad:natural_scroll", "decoration:blur:enabled" }
    local function hy_read()
        if on_niri then return niri_read() end
        local cmd = {}
        for i, n in ipairs(HY_OPTS) do cmd[i] = "getoption " .. n end
        run("hyprctl", { "--batch", table.concat(cmd, " ; ") }, function(out, code)
            if code ~= 0 then return end
            local vals = {}
            for line in (out or ""):gmatch("[^\n]+") do
                local k, v = line:match("^([%a ]+): (.*)$")
                if k and k ~= "set" then vals[#vals + 1] = v end
            end
            if #vals < #HY_OPTS then return end
            for i, n in ipairs(LAYOUTS) do if n == vals[1] then hy.layout = i end end
            hy.gaps = tonumber(vals[2]:match("^(%d+)")) or hy.gaps
            hy.border = tonumber(vals[3]) or hy.border
            hy.round = tonumber(vals[4]) or hy.round
            hy.blur = tonumber(vals[5]) or hy.blur
            hy.passes = tonumber(vals[6]) or hy.passes
            hy.resize = vals[7] == "true"
            hy.tear = vals[8] == "true"
            if not hy_reduced then hy.anim = vals[9] == "true" end
            hy.sens = tonumber(vals[10]) or 0
            hy.follow = tonumber(vals[11]) or 1
            hy.nat = vals[12] == "true"
            hy.blur_on = vals[13] ~= "false"
            hy.ready = true
            hy_show()
        end)
    end
    hy_read_again = hy_read
    table.insert(lang_hooks, hy_show)      -- (the sensitivity is a number written on a change: the session's decimal mark rewrites it)

    hy_show()
    hy_read()

    hy_theme = vtheme.current().id   -- at start Hyprland already holds what was kept
    hy_theme_changed = function(key)
        if key == hy_theme then return end
        hy_theme = key
        hy.round = hy_round_by[key] or (on_niri and niri_set.round) or vtheme.round_of(key) or hy.round     -- (on niri a value set on the page is kept, whatever theme comes up)
        hy_changed()
    end

    on("hy_layout_set", function(i) hy.layout = math.max(1, math.min(3, math.floor(i + 0.5))); hy_changed() end)
    local function gaps_pick(t) hy.gaps = math.floor(math.max(0, math.min(1, t)) * 30 + 0.5); hy_changed() end
    local function round_pick(t)
        hy.round = math.floor(math.max(0, math.min(1, t)) * 30 + 0.5)
        if hy_theme then
            hy_round_by[hy_theme] = hy.round
            pcall(sys.call, "files.write", "hy-round.json", hy_round_by)
        end
        hy_changed()
    end
    local function border_pick(t) hy.border = math.floor(math.max(0, math.min(1, t)) * 10 + 0.5); hy_changed() end
    local function sens_pick(t)
        hy.sens = math.floor((math.max(0, math.min(1, t)) * 2 - 1) * 20 + 0.5) / 20
        hy_changed()
    end
    on("hy_gaps_set", gaps_pick)
    on("hy_border_set", border_pick)
    on("hy_round_set", round_pick)
    on("hy_sens_set", sens_pick)
    -- The slider numbers are also fields (pages/hyprland.plm): the field opens empty, with what the row reads now as its
    -- placeholder, and Enter holds the number to the row's own range and writes it through the same path as a drag.
    on("hy_num_open", function()
        local row = fact.hy_num_row
        if row == 0 then text.hy_num_ph = text.hy_gaps_text
        elseif row == 1 then text.hy_num_ph = text.hy_round_text
        elseif row == 2 then text.hy_num_ph = text.hy_border_text
        else text.hy_num_ph = text.hy_sens_text end   -- what the row reads now, said while the field is empty
        text.hy_num_seen = text.hy_num_ph          -- what the field shows now, measured to keep it at the right edge
        text.hy_num_in = ""
        fact.hy_num_edit = 1
        focus("hy_num_in")
    end)
    on("hy_num_close", function()
        if fact.hy_num_edit > 0.5 then focus(); fact.hy_num_edit = 0 end
    end)
    on("text:hy_num_in", function(v)
        v = v or ""
        if fact.hy_num_row > 2.5 then                       -- sensitivity: an optional leading minus, digits and at most one decimal point
            local neg = v:sub(1, 1) == "-"
            if neg then v = v:sub(2) end
            v = v:gsub(",", "."):gsub("[^%d%.]", "")       -- the body: digits and the point only
            local dot = v:find("%.")
            if dot then v = v:sub(1, dot) .. v:sub(dot + 1):gsub("%.", "") end   -- at most one point: only the first stays
            v = (neg and "-" or "") .. v
            if #v > 6 then v = v:sub(1, 6) end             -- at most 6 characters: -1.00, 0.05; leading zeros stay
        else
            v = (v:gsub("%D", ""))                       -- digits only
            if #v > 5 then v = v:sub(1, 5) end                 -- at most 5 digits
            v = v:gsub("^0+(%d)", "%1")                        -- leading zeros go, but a lone 0 stays: zero is a value
        end
        if v ~= text.hy_num_in then text.hy_num_in = v end
        text.hy_num_seen = if v ~= "" then v else text.hy_num_ph
    end)
    on("submit:hy_num_in", function(v)
        local n = tonumber(v or "")
        if n and fact.hy_num_edit > 0.5 then
            local row = fact.hy_num_row
            if row == 0 then                               -- gaps: 0 to 30 px
                gaps_pick(math.max(0, math.min(30, n)) / 30)
            elseif row == 1 then                           -- corner rounding: 0 to 30 px
                round_pick(math.max(0, math.min(30, n)) / 30)
            elseif row == 2 then                           -- border thickness: 0 to 10 px
                border_pick(math.max(0, math.min(10, n)) / 10)
            else                                           -- sensitivity: -1 to 1, in steps of 0.05
                sens_pick((math.max(-1, math.min(1, n)) + 1) / 2)
            end
        end
        focus()
        fact.hy_num_edit = 0
    end)
    on("fact:hy_scroll_to", function()
        if fact.hy_num_edit > 0.5 then focus(); fact.hy_num_edit = 0 end   -- any scroll of the page closes the field
        if fact.ni_num_edit > 0.5 then focus(); fact.ni_num_edit = 0 end   -- (the Niri page's field too: the same scroll fact)
    end)
    -- The Niri page (pages/niri.plm) shares the four rows and the write path, but holds its own field state:
    -- the same open/close/filter/submit shape as `hy_num_*`, on `ni_num_*`.
    on("ni_num_open", function()
        local row = fact.ni_num_row
        if row == 0 then text.ni_num_ph = text.hy_gaps_text
        elseif row == 1 then text.ni_num_ph = text.hy_round_text
        elseif row == 2 then text.ni_num_ph = text.hy_border_text
        else text.ni_num_ph = text.hy_sens_text end   -- what the row reads now, said while the field is empty
        text.ni_num_seen = text.ni_num_ph          -- what the field shows now, measured to keep it at the right edge
        text.ni_num_in = ""
        fact.ni_num_edit = 1
        focus("ni_num_in")
    end)
    on("ni_num_close", function()
        if fact.ni_num_edit > 0.5 then focus(); fact.ni_num_edit = 0 end
    end)
    on("text:ni_num_in", function(v)
        v = v or ""
        if fact.ni_num_row > 2.5 then                      -- sensitivity: an optional leading minus, digits and at most one decimal point
            local neg = v:sub(1, 1) == "-"
            if neg then v = v:sub(2) end
            v = v:gsub(",", "."):gsub("[^%d%.]", "")       -- the body: digits and the point only
            local dot = v:find("%.")
            if dot then v = v:sub(1, dot) .. v:sub(dot + 1):gsub("%.", "") end   -- at most one point: only the first stays
            v = (neg and "-" or "") .. v
            if #v > 6 then v = v:sub(1, 6) end             -- at most 6 characters: -1.00, 0.05; leading zeros stay
        else
            v = (v:gsub("%D", ""))                       -- digits only
            if #v > 5 then v = v:sub(1, 5) end                 -- at most 5 digits
            v = v:gsub("^0+(%d)", "%1")                        -- leading zeros go, but a lone 0 stays: zero is a value
        end
        if v ~= text.ni_num_in then text.ni_num_in = v end
        text.ni_num_seen = if v ~= "" then v else text.ni_num_ph
    end)
    on("submit:ni_num_in", function(v)
        local n = tonumber(v or "")
        if n and fact.ni_num_edit > 0.5 then
            local row = fact.ni_num_row
            if row == 0 then                               -- gaps: 0 to 30 px
                gaps_pick(math.max(0, math.min(30, n)) / 30)
            elseif row == 1 then                           -- corner rounding: 0 to 30 px
                round_pick(math.max(0, math.min(30, n)) / 30)
            elseif row == 2 then                           -- border thickness: 0 to 10 px
                border_pick(math.max(0, math.min(10, n)) / 10)
            else                                           -- sensitivity: -1 to 1, in steps of 0.05
                sens_pick((math.max(-1, math.min(1, n)) + 1) / 2)
            end
        end
        focus()
        fact.ni_num_edit = 0
    end)
    -- The blur behind the shell, from the Glass page: its size, 1 to 20, and more passes as it grows so a big blur stays smooth. 0 is off
    -- (Hyprland's `blur.enabled`; the size is kept at 1 so that turning it back on is a plain step up).
    local function set_blur(size, passes)
        local v = math.max(0, math.min(20, math.floor(size + 0.5)))
        hy.blur_on = v > 0
        hy.blur = math.max(1, v)
        hy.passes = passes or (1 + math.floor((hy.blur - 1) / 6))
        if on_niri then hy_show() return end         -- (no blur to set on niri)
        hy_changed()
    end
    glass.set_blur = set_blur
    on("glass_blur_set", function(t) set_blur(math.max(0, math.min(1, t)) * 20) end)
    on("hy_follow_set", function(i) hy.follow = math.max(0, math.min(3, math.floor(i + 0.5))); hy_changed() end)
    on("ni_center_set", function(i) hy.center = math.max(0, math.min(2, math.floor(i + 0.5))); hy_changed() end)
    on("ni_colw_set", function(i) hy.colw = math.max(0, math.min(3, math.floor(i + 0.5))); hy_changed() end)
    on("ni_toggle", function(k)
        k = math.floor(k + 0.5)
        if k == 0 then hy.single = not hy.single
        elseif k == 1 then hy.anim = not hy.anim
        else hy.nat = not hy.nat end
        hy_changed()
    end)
    on("hy_toggle", function(k)
        k = math.floor(k + 0.5)
        if k == 0 then hy.resize = not hy.resize
        elseif k == 1 then hy.tear = not hy.tear
        elseif k == 2 then hy.anim = not hy.anim
        else hy.nat = not hy.nat end
        hy_changed()
    end)
    on("hy_refresh", function() hy_read() end)
    on("motion_reduced", function(v)
        local r = v > 0.5
        if r == hy_reduced or on_niri then return end
        hy_reduced = r
        if hy.anim then run("hyprctl", { "eval", hy_code() }, function() end) end
    end)
end

-- ── Settings > Pleamar-WM ─────────────────────────────────────────────────────────────────────────────────────
-- The window manager is a scene, so its layout, gaps and effects are facts of it, set over its socket at once and kept in wm.json (the scene
-- forgets them when it reloads; they are put back when this shell starts). The input lines (pointer, touchpad, idle) are session.conf's,
-- which pleamar-wm reads when it starts: they are rewritten here and apply at the next login.
do
    local wm = { layout = 0, lays = {}, share = 0.56, gap = 12, free = false, rain = false, snow = false, bw = 1.5, ba = 70, rad = 12, shd = 100, tb = 22, tbo = 72, wa = 100, wi = 100, fr = 80, wst = 0, tbt = true }
    -- The windows' corners follow the theme here too, as on Hyprland (same per-theme values, kept apart in wm-round.json): the slider edits the current theme's.
    local wm_round_by, wm_theme = {}, "glass"
    do
        local ok, saved = pcall(sys.ask, "files.read", "wm-round.json", "json")
        if ok and type(saved) == "table" then
            for k, v in pairs(saved) do if type(v) == "number" then wm_round_by[k] = math.floor(math.max(0, math.min(24, v))) end end
        end
    end
    local function wm_theme_key()
        return vtheme.current().id
    end
    -- The layout is each monitor's own, by its name (wm.lays); wm.layout is the one a monitor gets that has none chosen yet. `wm_names` are the
    -- monitors in the window manager's own order (its `lay.N`), `wm_sel` the one the Layout chips are for.
    local wm_names, wm_sel, wm_names_ok = {}, 1, false
    local function layout_of(name) return (name and wm.lays[name]) or wm.layout end
    local inp = { ms = 0, ts = 0, nat = false, tap = false, idle = 7, maccel = "adaptive", taccel = "adaptive", dwt = nil, has = {} }   -- (`has`: the lines the file had, or the page changed)
    local wm_waiting, in_waiting = false, false

    local function say(line) run("pleamar", { "--say", "wm", line }, function() end) end
    local function b(v) return v and "true" or "false" end

    local function wm_show()
        fact.wm_layout = layout_of(wm_names[wm_sel])
        fact.wm_mon_sel = wm_sel - 1
        for i = 1, 4 do
            fact["wm_m." .. (i - 1) .. ".on"] = wm_names[i] ~= nil
            text["wm_m." .. (i - 1) .. ".name"] = wm_names[i] or ""
        end
        fact.wm_share = wm.share
        fact.wm_gap = wm.gap
        fact.wm_free = wm.free
        fact.wm_rain = wm.rain
        fact.wm_snow = wm.snow
        fact.wm_ms = inp.ms
        fact.wm_ts = inp.ts
        fact.wm_nat = inp.nat
        fact.wm_tap = inp.tap
        fact.wm_idle = inp.idle
        fact.wm_bw, fact.wm_ba, fact.wm_rad = wm.bw, wm.ba, wm.rad
        fact.wm_shd, fact.wm_tb, fact.wm_tbo = wm.shd, wm.tb, wm.tbo
        text.wm_bw_text = num_text("%.1f px", wm.bw)
        text.wm_ba_text = string.format("%d%%", wm.ba)
        text.wm_rad_text = string.format("%d px", wm.rad)
        text.wm_shd_text = string.format("%d%%", wm.shd)
        text.wm_tb_text = string.format("%d px", wm.tb)
        text.wm_tbo_text = string.format("%d%%", wm.tbo)
        fact.wm_wa, fact.wm_wi = wm.wa, wm.wi
        text.wm_wa_text = string.format("%d%%", wm.wa)
        text.wm_wi_text = string.format("%d%%", wm.wi)
        fact.wm_fr = wm.fr
        fact.wm_wst = wm.wst
        fact.wm_tbt = wm.tbt
        text.wm_fr_text = string.format("%d%%", wm.fr)
        text.wm_share_text = string.format("%d%%", math.floor(wm.share * 100 + 0.5))
        text.wm_gap_text = string.format("%d px", wm.gap)
        text.wm_ms_text = num_text("%.2f", inp.ms)
        text.wm_ts_text = num_text("%.2f", inp.ts)
        text.wm_idle_text = string.format("%d min", inp.idle)
    end

    -- The room the shell's frame keeps round the bar's monitor, which pleamar-wm keeps the windows out of (its `fr.MONITOR.EDGE`; Hyprland has the
    -- same in `gaps_out`, see `iris_fx.gaps_code`): with the bar on the left, 24 px on the top, right and bottom and 76 on the left, from the edge of
    -- the screen; none on a monitor without the bar, or with the bar on top. The window manager puts its gap on top of whatever is set, so that gap is taken off.
    -- The frame's room on each edge: 24 (its 11 and a gap of 13) on the thin sides, the strip (as thick as the Island's bar, 40 * u at the bar's size) and the same 13 on its own.
    local FRAME_ROOM = { top = 24, right = 24, bottom = 24, left = 67 }
    local FRAME_ROOMS, FRAME_SEG
    local function frame_rooms()
        local bz = bar_fx.size or 1
        local w = math.floor(1.35 * 40 * bz + 0.5) + 13
        FRAME_ROOM = { top = 24, right = 24, bottom = 24, left = w }
        FRAME_ROOMS = {
            left = FRAME_ROOM,
            right = { top = 24, right = w, bottom = 24, left = 24 },
            top = { top = w, right = 24, bottom = 24, left = 24 },
            bottom = { top = 24, right = 24, bottom = w, left = 24 },
        }
        FRAME_SEG = { top = math.floor(1.35 * 36 * bz + 0.5) + 13, right = 24, bottom = 24, left = 24 }
    end
    frame_rooms()
    local EDGES = { "top", "right", "bottom", "left" }
    -- Umbriel keeps the windows out of the bar's way with `layout.struts`: one number a side for the whole session. That is exact
    -- when the bar is on every monitor (the usual desk) and gives the rest its room on the one without it. Less the gap Umbriel
    -- leaves by itself (`layout.gap`): it puts it on top of the struts, as pleamar-wm does with its own.
    local umb_room = {}
    -- The theme's roundness of the window corners (`corner_rounding`: what Hyprland takes in `hl.config` and pleamar-wm's scene
    -- draws). Umbriel draws the decorations itself, so it is told too (`appearance.corner_radius`), and the shell's own corners
    -- (`hy_round`) follow, as they do under pleamar-wm: the frame and the windows stay concentric. Every theme brings its own.
    local umb_look = nil
    function umb_look_sync()
        if not on_umb then return end
        local n = math.max(0, math.min(30, math.floor((tonumber(wm.rad) or 0) + 0.5)))
        pwm_round = n
        if fact.hy_round ~= n then fact.hy_round = n end
        if umb_look == n then return end
        umb_look = n
        run("umbriel", { "config", "set", "appearance.corner_radius", tostring(n) }, function(_, code)
            -- A write the compositor refused is not remembered as done: the next sync asks again.
            if code ~= 0 and umb_look == n then umb_look = nil end
        end)
    end
    -- Settings > Umbriel has its own corners' slider, on the same key: the last value sent is kept in step here (and `wm.rad`, which the theme's
    -- rounding goes through), or the round the theme brings would be put back at the next bar change. The shell's own corners are the page's
    -- business: it sets `pwm_round` and `fact.hy_round` as `umb_look_sync` does.
    function umb_round_note(n) wm.rad = n; umb_look = n end
    local function umb_room_sync()
        if not on_umb then return end
        frame_rooms()
        local room = FRAME_ROOMS[fact.bar_anchor] or FRAME_ROOM
        if fact.bar_seg == true and fact.bar_anchor == "top" then room = FRAME_SEG end
        local island_min = iris_fx.island_min() and fact.bar_anchor == "top"
        local dock = dock_fx.room()
        for _, e in ipairs(EDGES) do
            local want = fact.bar_frame and math.max(0, (room[e] or 0) - umb_gap) or 0
            if island_min and e == "top" then want = math.max(0, iris_fx.island_room() - umb_gap) end
            if dock[e] then want = math.max(want, math.max(0, dock[e] - umb_gap)) end
            if umb_room[e] ~= want then
                local w = want
                umb_room[e] = w
                run("umbriel", { "config", "set", "layout.struts." .. e, tostring(w) }, function(_, code)
                    -- Refused (no compositor, or the value was not taken): not remembered as applied, so the next sync sends it again.
                    if code ~= 0 and umb_room[e] == w then umb_room[e] = nil end
                end)
            end
        end
    end
    function wm_frame_sync()
        if on_umb then umb_room_sync(); umb_look_sync(); return end
        if on_hyprland or on_niri then return end   -- (niri has no window-manager scene to ask either)
        frame_rooms()
        hypr_monitors(30, function(mons)
            if not mons then return end
            local names = mon_names(mons)
            local framed = fact.bar_frame == true and bar_mon.name ~= nil
            local room = FRAME_ROOMS[fact.bar_anchor] or FRAME_ROOM
            if fact.bar_seg == true and fact.bar_anchor == "top" then room = FRAME_SEG end   -- the top frame in pieces: windows start below the pieces, as on Hyprland (`iris_fx.gaps_code`)
            local island_min = not framed and bar_mon.name ~= nil and iris_fx.island_min() and fact.bar_anchor == "top"   -- the Island below 100 % reserves nothing: its room is kept here
            local want, cmds = {}, {}
            local dock = dock_fx.room()
            for id = 0, 3 do
                local has = framed and names[id] ~= nil and (bar_mon.set ~= nil and bar_mon.set[names[id]] == true)
                -- a monitor with only the frame (Settings > Bar, "Frame on the other monitors") gets the frame's room on every side
                local thin = framed and not has and names[id] ~= nil and fact.bar_others == true
                for _, e in ipairs(EDGES) do
                    want[#want + 1] = has and math.max(0, room[e] - wm.gap) or (thin and math.max(0, FRAME_ROOM.top - wm.gap) or 0)
                    if island_min and e == "top" and names[id] ~= nil and (bar_mon.set ~= nil and bar_mon.set[names[id]] == true) then want[#want] = iris_fx.island_room() end
                    -- the docks are on the monitors the bar is on only
                    if dock[e] and names[id] ~= nil and bar_mon.set ~= nil and bar_mon.set[names[id]] == true then want[#want] = math.max(want[#want], math.max(0, dock[e] - wm.gap)) end
                    cmds[#cmds + 1] = "get fr." .. id .. "." .. e
                end
            end
            say_many("wm", cmds, function(r)
                if not r then return end
                local out, k = {}, 0
                for id = 0, 3 do
                    for _, e in ipairs(EDGES) do
                        k = k + 1
                        if tonumber((r[k] or ""):match("%-?[%d.]+")) ~= want[k] then out[#out + 1] = "fact fr." .. id .. "." .. e .. " " .. want[k] end
                    end
                end
                say_batch("wm", out)
            end)
        end)
    end

    on("fact:bar_seg", function() wm_frame_sync() end)
    on("fact:bar_others", function() wm_frame_sync() end)

    local function wm_send()
        if on_umb then return end   -- (no window manager's scene there: the room and the look are umb_room_sync/umb_look_sync)
        if not wm_names_ok then
            say_many("wm", { "get monname.0", "get monname.1", "get monname.2", "get monname.3" }, function(r)
                if not r then return end
                wm_names = {}
                for i = 1, 4 do wm_names[i] = ((r[i] or ""):match("^%s*([%w%._%-]+)")) end
                wm_names_ok = true
                if wm_sel > 4 or not wm_names[wm_sel] then wm_sel = 1 end
                wm_show()
                wm_send()
            end)
            return
        end
        local cmds = {}
        local function say(line) cmds[#cmds + 1] = line end
        say("fact gap " .. wm.gap)
        say("fact ratio " .. wm.share)
        for m = 0, 3 do
            say("fact lay." .. m .. " " .. layout_of(wm_names[m + 1]))
            say("fact free." .. m .. " " .. (wm.free and 1 or 0))
        end
        say("fact rain " .. b(wm.rain))
        say("fact snow " .. b(wm.snow))
        say("fact bw " .. wm.bw)
        say("fact ba " .. wm.ba)
        say("fact rad " .. wm.rad)
        -- The shell's own corners (the frame round the windows, Files, View) go with the windows' on pleamar-wm, as they go with Hyprland's rounding there. A global: this chunk is at its limit of locals.
        if not on_hyprland and not on_niri then pwm_round = wm.rad; fact.hy_round = wm.rad end
        say("fact shd " .. wm.shd)
        say("fact tb " .. wm.tb)
        say("fact tbo " .. wm.tbo)
        say("fact wo_a " .. wm.wa)
        say("fact wo_i " .. wm.wi)
        say("fact wfr " .. wm.fr)
        say("fact wst " .. wm.wst)
        say("fact tbt " .. (wm.tbt and 1 or 0))
        say("fact vit 1")
        say_batch("wm", cmds)
        wm_frame_sync()
    end

    -- Nothing is written to wm.json until the saved choices have been read back (below, a few seconds after the shell starts): a theme is applied at once on
    -- starting, and saving then wrote the first values (no layouts at all) over the file, which the restore then read.
    local wm_restored = false
    local function wm_save()
        if not wm_restored then return end
        pcall(sys.call, "files.write", "wm.json", { layout = wm.layout, lays = wm.lays, share = wm.share, gap = wm.gap, free = wm.free, rain = wm.rain, snow = wm.snow, bw = wm.bw, ba = wm.ba, rad = wm.rad, shd = wm.shd, tb = wm.tb, tbo = wm.tbo, wa = wm.wa, wi = wm.wi, fr = wm.fr, wst = wm.wst, tbt = wm.tbt })
    end

    local function wm_changed()
        wm_show()
        wm_send()
        if on_umb then wm_frame_sync() end
        if wm_waiting then return end
        wm_waiting = true
        after(800, function() wm_waiting = false; wm_save() end)
    end

    local function conf_path(fn)
        with_dirs(function(d) fn((d.conf:gsub("/shells/vitreus$", "")) .. "/session.conf") end)
    end

    local function onoff(v) return v and "on" or "off" end
    local function in_write()
        conf_path(function(path)
            local pt = string.format("pointer accel %s speed %.2f", inp.maccel, inp.ms)
            local tp = string.format("touchpad accel %s speed %.2f natural %s tap %s", inp.taccel, inp.ts, onoff(inp.nat), onoff(inp.tap))
            if inp.dwt ~= nil then tp = tp .. " dwt " .. inp.dwt end
            -- Only the lines the file had or the page changed: all three were written from the page's defaults, so one toggle put a pointer and a
            -- touchpad line in a session.conf that had none, over what Hyprland's config gave. (Two passes: `$a` never fires when the last line
            -- is one of those just deleted.)
            local kinds, add = {}, {}
            for _, k in ipairs({ "pointer", "touchpad", "idle" }) do
                if inp.has[k] then
                    kinds[#kinds + 1] = k
                    add[#add + 1] = "-e"
                    add[#add + 1] = "$a\\" .. (k == "pointer" and pt or k == "touchpad" and tp or ("idle off-after " .. inp.idle * 60))
                end
            end
            if #kinds == 0 then return end
            run("sed", { "-i", "-E", "-e", "/^(" .. table.concat(kinds, "|") .. ") /d", path }, function()
                table.insert(add, 1, "-i")
                add[#add + 1] = path
                run("sed", add, function() end)
            end)
        end)
    end

    table.insert(lang_hooks, wm_show)      -- (the border and the speeds are numbers written on a change: the session's decimal mark rewrites them)
    local function in_changed()
        wm_show()
        if in_waiting then return end
        in_waiting = true
        after(700, function() in_waiting = false; in_write() end)
    end

    local function wm_read()
        -- Pleamar-WM answers only when it is the window manager; on Hyprland each of these would start a command to get nothing back.
        if on_hyprland or on_niri then return end   -- (niri has no window-manager scene to ask either)
        -- One connection for all of them (`say_many`): a `pleamar --say` program for each of these fifteen made the page stall when it opened.
        local names = { "gap", "ratio", "monname.0", "free.0", "rain", "snow", "bw", "ba", "rad", "shd", "tb", "tbo", "wo_a", "wo_i", "wfr", "wst", "tbt", "vit" }
        local cmds = {}
        for i, n in ipairs(names) do cmds[i] = "get " .. n end
        -- (after those: each monitor's name and the layout it has now, to show what is really there)
        for m = 0, 3 do cmds[#cmds + 1] = "get monname." .. m; cmds[#cmds + 1] = "get lay." .. m end
        say_many("wm", cmds, function(r)
            if not r then return end
            local base = #names
            -- The scene was read in again (a theme or the wallpaper changed its palette) and has its first values, not the ones chosen: taking those as what is
            -- there would forget every layout and setting. The chosen ones go back in instead.
            if (tonumber(((r[base] or ""):match("%-?[%d.]+"))) or 0) ~= 1 then wm_send(); return end
            wm_names = {}
            for m = 0, 3 do
                local n = (r[base + m * 2 + 1] or ""):match("^%s*([%w%._%-]+)")
                wm_names[m + 1] = n
                local l = tonumber(((r[base + m * 2 + 2]) or ""):match("%-?%d+"))
                if n and l then wm.lays[n] = math.max(0, math.min(7, l)) end
            end
            wm_names_ok = true
            if not wm_names[wm_sel] then wm_sel = 1 end
            local function val(i)
                local out = r[i] or ""
                return tonumber(out:match("%-?[%d.]+")) or (out:match("true") and 1) or (out:match("false") and 0) or nil
            end
            local v = {}
            for i = 1, #names do v[i] = val(i) end
            if v[1] then wm.gap = v[1] end
            if v[2] then wm.share = v[2] end
            if v[4] then wm.free = v[4] == 1 end
            if v[5] then wm.rain = v[5] == 1 end
            if v[6] then wm.snow = v[6] == 1 end
            if v[7] then wm.bw = v[7] end
            if v[8] then wm.ba = v[8] end
            if v[9] then wm.rad = v[9] end
            if v[10] then wm.shd = v[10] end
            if v[11] then wm.tb = v[11] end
            if v[12] then wm.tbo = v[12] end
            if v[13] then wm.wa = v[13] end
            if v[14] then wm.wi = v[14] end
            if v[15] then wm.fr = v[15] end
            if v[16] then wm.wst = v[16] end
            if v[17] then wm.tbt = v[17] == 1 end
            wm_show()
        end)
        conf_path(function(path)
            run("grep", { "-E", "^(pointer|touchpad|idle) ", path }, function(out)
                for line in (out or ""):gmatch("[^\n]+") do
                    local kind = line:match("^(%S+)")
                    inp.has[kind] = true
                    local v = {}
                    for k, val in line:gsub("^%S+%s+", ""):gmatch("(%S+)%s+(%S+)") do v[k] = val end
                    if kind == "pointer" then
                        inp.ms = tonumber(v.speed) or inp.ms
                        inp.maccel = v.accel or inp.maccel
                    elseif kind == "touchpad" then
                        inp.ts = tonumber(v.speed) or inp.ts
                        inp.taccel = v.accel or inp.taccel
                        if v.natural then inp.nat = v.natural == "on" end
                        if v.tap then inp.tap = v.tap == "on" end
                        inp.dwt = v.dwt or inp.dwt
                    elseif kind == "idle" then
                        local secs = tonumber(v["off-after"])
                        if secs then inp.idle = math.max(1, math.min(30, math.floor(secs / 60 + 0.5))) end
                    end
                end
                wm_show()
            end)
        end)
        after(400, wm_show)
    end

    wm_show()
    -- The saved choices go back into the window manager when this shell starts (it forgets them when it reloads).
    after(3000, function()
        if on_hyprland or on_niri then return end   -- (niri has no window-manager scene to ask either)
        local ok, saved = pcall(sys.ask, "files.read", "wm.json", "json")
        wm_restored = true
        if ok and type(saved) == "table" then
            wm.layout = math.max(0, math.min(7, tonumber(saved.layout) or 0))
            wm.lays = {}
            if type(saved.lays) == "table" then
                for k, v in pairs(saved.lays) do
                    if type(k) == "string" and tonumber(v) then wm.lays[k] = math.max(0, math.min(7, math.floor(tonumber(v)))) end
                end
            end
            wm.share = tonumber(saved.share) or wm.share
            wm.gap = tonumber(saved.gap) or wm.gap
            wm.free, wm.rain, wm.snow = saved.free == true, saved.rain == true, saved.snow == true
            wm.bw, wm.ba, wm.rad = tonumber(saved.bw) or wm.bw, tonumber(saved.ba) or wm.ba, tonumber(saved.rad) or wm.rad
            wm.shd, wm.tb, wm.tbo = tonumber(saved.shd) or wm.shd, tonumber(saved.tb) or wm.tb, tonumber(saved.tbo) or wm.tbo
            wm.wa, wm.wi = tonumber(saved.wa) or wm.wa, tonumber(saved.wi) or wm.wi
            wm.fr = tonumber(saved.fr) or wm.fr
            wm.wst = math.max(0, math.min(3, math.floor(tonumber(saved.wst) or wm.wst)))
            if saved.tbt ~= nil then wm.tbt = saved.tbt == true end
            wm_theme = wm_theme_key()
            wm.rad = wm_round_by[wm_theme] or vtheme.round_of(wm_theme) or wm.rad
            wm_show()
            wm_send()
            if on_umb then umb_look_sync() end
        end
    end)

    -- The scene is read in again when the wallpaper changes the palette (its border takes a colour from it), and that puts every fact back to its
    -- first value: when the gap is not what was chosen, everything chosen is sent again.
    -- With bin/vitreus-watch asking (`wm_q.live`), it says when that happens (`on_vit`) and when a monitor changes (`watchd.subs.mon`), and this
    -- timer only looks every half minute; without it, every five seconds as before (a command and a connection each time).
    wm_q.on_vit = function(v)
        if not (v == "1" or v == "true") then wm_send() end
        wm_frame_sync()
    end
    every(5000, function()
        if on_hyprland or on_niri or on_umb then return end   -- (niri and Umbriel have no window-manager scene to ask either)
        wm_q.ticks = wm_q.ticks + 1
        if wm_q.live and wm_q.ticks % 6 ~= 0 then return end
        wm_get("vit", function(v)
            if v ~= nil and v ~= 1 then wm_send() end
        end)
        wm_frame_sync()
    end)

    on("wm_layout_set", function(i)
        local l = math.max(0, math.min(7, math.floor(i + 0.5)))
        local n = wm_names[wm_sel]
        if n then wm.lays[n] = l else wm.layout = l end
        wm_changed()
    end)
    on("wm_mon_pick", function(i)
        local k = math.floor(i + 0.5) + 1
        if wm_names[k] then wm_sel = k; wm_show() end
    end)
    on("wm_wst_set", function(i) wm.wst = math.max(0, math.min(3, math.floor(i + 0.5))); wm_changed() end)
    local function share_pick(t) wm.share = math.floor((0.3 + math.max(0, math.min(1, t)) * 0.5) * 100 + 0.5) / 100; wm_changed() end
    local function gap_pick(t) wm.gap = math.floor(math.max(0, math.min(1, t)) * 32 + 0.5); wm_changed() end
    on("wm_share_set", share_pick)
    on("wm_gap_set", gap_pick)
    on("wm_toggle", function(k)
        k = math.floor(k + 0.5)
        if k == 0 then wm.free = not wm.free; wm_changed()
        elseif k == 1 then wm.rain = not wm.rain; wm_changed()
        elseif k == 2 then wm.snow = not wm.snow; wm_changed()
        elseif k == 5 then wm.tbt = not wm.tbt; wm_changed()
        elseif k == 3 then inp.nat = not inp.nat; inp.has.touchpad = true; in_changed()
        else inp.tap = not inp.tap; inp.has.touchpad = true; in_changed() end
    end)
    local prev_theme_changed = hy_theme_changed
    hy_theme_changed = function(key)
        if prev_theme_changed then prev_theme_changed(key) end
        if on_hyprland or key == wm_theme then return end
        wm_theme = key
        wm.rad = wm_round_by[key] or vtheme.round_of(key) or wm.rad
        wm_changed()
    end

    local function style_pick(i, t)
        t = math.max(0, math.min(1, t))
        if i == 0 then wm.bw = math.floor(t * 12 + 0.5) / 2
        elseif i == 1 then wm.ba = math.floor(20 + t * 80 + 0.5)
        elseif i == 2 then
            wm.rad = math.floor(t * 24 + 0.5)
            wm_round_by[wm_theme] = wm.rad
            pcall(sys.call, "files.write", "wm-round.json", wm_round_by)
        elseif i == 3 then wm.shd = math.floor(t * 200 + 0.5)
        elseif i == 4 then wm.tb = math.floor(16 + t * 18 + 0.5)
        elseif i == 5 then wm.tbo = math.floor(40 + t * 60 + 0.5)
        elseif i == 6 then wm.wa = math.floor(40 + t * 60 + 0.5)
        elseif i == 7 then wm.wi = math.floor(40 + t * 60 + 0.5)
        else wm.fr = math.floor(t * 100 + 0.5) end
        wm_changed()
    end
    on("wm_style_set", function(v)
        local i = math.floor(v / 10)
        style_pick(i, v - i * 10)
    end)
    local function input_pick(i, t)
        t = math.max(0, math.min(1, t))
        if i == 0 then inp.ms = math.floor((t * 2 - 1) * 20 + 0.5) / 20
        elseif i == 1 then inp.ts = math.floor((t * 2 - 1) * 20 + 0.5) / 20
        else inp.idle = math.floor(1 + t * 29 + 0.5) end
        inp.has[({ [0] = "pointer", "touchpad" })[i] or "idle"] = true
        in_changed()
    end
    on("wm_input_set", function(v)
        local i = math.floor(v / 10)
        input_pick(i, v - i * 10)
    end)
    -- The slider numbers are also fields (pages/pleamar_wm.plm): the field opens empty, with what the row reads now as its
    -- placeholder, and Enter holds the number to the row's own range and writes it through the same path as a drag.
    on("wm_num_open", function()
        local row = fact.wm_num_row
        if row == 0 then text.wm_num_ph = text.wm_share_text
        elseif row == 1 then text.wm_num_ph = text.wm_gap_text
        elseif row == 2 then text.wm_num_ph = text.wm_ms_text
        elseif row == 3 then text.wm_num_ph = text.wm_ts_text
        elseif row == 4 then text.wm_num_ph = text.wm_idle_text
        elseif row == 5 then text.wm_num_ph = text.wm_bw_text
        elseif row == 6 then text.wm_num_ph = text.wm_ba_text
        elseif row == 7 then text.wm_num_ph = text.wm_rad_text
        elseif row == 8 then text.wm_num_ph = text.wm_shd_text
        elseif row == 9 then text.wm_num_ph = text.wm_tb_text
        elseif row == 10 then text.wm_num_ph = text.wm_tbo_text
        elseif row == 11 then text.wm_num_ph = text.wm_wa_text
        elseif row == 12 then text.wm_num_ph = text.wm_wi_text
        else text.wm_num_ph = text.wm_fr_text end   -- what the row reads now, said while the field is empty
        text.wm_num_seen = text.wm_num_ph          -- what the field shows now, measured to keep it at the right edge
        text.wm_num_in = ""
        fact.wm_num_edit = 1
        focus("wm_num_in")
    end)
    on("wm_num_close", function()
        if fact.wm_num_edit > 0.5 then focus(); fact.wm_num_edit = 0 end
    end)
    on("text:wm_num_in", function(v)
        v = v or ""
        local row = fact.wm_num_row
        if row == 2 or row == 3 then                       -- the speeds: an optional leading minus, digits and at most one decimal point
            local neg = v:sub(1, 1) == "-"
            if neg then v = v:sub(2) end
            v = v:gsub(",", "."):gsub("[^%d%.]", "")       -- the body: digits and the point only
            local dot = v:find("%.")
            if dot then v = v:sub(1, dot) .. v:sub(dot + 1):gsub("%.", "") end   -- at most one point: only the first stays
            v = (neg and "-" or "") .. v
            if #v > 6 then v = v:sub(1, 6) end             -- at most 6 characters: -0.25, 0.05; leading zeros stay
        elseif row == 5 then                               -- the border width: digits and at most one decimal point, no minus, leading zeros stay
            v = v:gsub(",", "."):gsub("[^%d%.]", "")       -- the body: digits and the point only
            local dot = v:find("%.")
            if dot then v = v:sub(1, dot) .. v:sub(dot + 1):gsub("%.", "") end   -- at most one point: only the first stays
            if #v > 5 then v = v:sub(1, 5) end             -- at most 5 characters: 12.5, 0.5
        else
            v = (v:gsub("%D", ""))                       -- digits only
            if #v > 5 then v = v:sub(1, 5) end                 -- at most 5 digits
            v = v:gsub("^0+(%d)", "%1")                        -- leading zeros go, but a lone 0 stays: zero is a value
        end
        if v ~= text.wm_num_in then text.wm_num_in = v end
        text.wm_num_seen = if v ~= "" then v else text.wm_num_ph
    end)
    on("submit:wm_num_in", function(v)
        local n = tonumber(v or "")
        if n and fact.wm_num_edit > 0.5 then
            local row = fact.wm_num_row
            if row == 0 then                               -- leader width: 30 to 80 %
                share_pick(math.max(0, math.min(1, (math.max(30, math.min(80, n)) / 100 - 0.3) / 0.5)))
            elseif row == 1 then                           -- gaps: 0 to 32 px
                gap_pick(math.max(0, math.min(32, n)) / 32)
            elseif row == 2 or row == 3 then               -- the speeds: -1 to 1, in steps of 0.05
                input_pick(row - 2, (math.max(-1, math.min(1, n)) + 1) / 2)
            elseif row == 4 then                           -- screen off after: 1 to 30 minutes
                input_pick(2, (math.max(1, math.min(30, n)) - 1) / 29)
            elseif row == 5 then                           -- border width: 0 to 6 px, held to 0.5 steps by style_pick
                style_pick(0, math.max(0, math.min(6, n)) / 6)
            elseif row == 6 then                           -- border strength: 20 to 100 %
                style_pick(1, (math.max(20, math.min(100, n)) - 20) / 80)
            elseif row == 7 then                           -- corner radius: 0 to 24 px
                style_pick(2, math.max(0, math.min(24, n)) / 24)
            elseif row == 8 then                           -- shadow: 0 to 200 %
                style_pick(3, math.max(0, math.min(200, n)) / 200)
            elseif row == 9 then                           -- title bar height: 16 to 34 px
                style_pick(4, (math.max(16, math.min(34, n)) - 16) / 18)
            elseif row == 10 then                          -- title bar glass: 40 to 100 %
                style_pick(5, (math.max(40, math.min(100, n)) - 40) / 60)
            elseif row == 11 then                          -- window opacity: 40 to 100 %
                style_pick(6, (math.max(40, math.min(100, n)) - 40) / 60)
            elseif row == 12 then                          -- unfocused opacity: 40 to 100 %
                style_pick(7, (math.max(40, math.min(100, n)) - 40) / 60)
            else                                           -- frosted backing: 0 to 100 %
                style_pick(8, math.max(0, math.min(100, n)) / 100)
            end
        end
        focus()
        fact.wm_num_edit = 0
    end)
    on("fact:wm_scroll_to", function()
        if fact.wm_num_edit > 0.5 then focus(); fact.wm_num_edit = 0 end   -- any scroll of the page closes the field
    end)
    on("wm_refresh", function() wm_read() end)
end

-- ── Settings > Umbriel, the window-manager row there ─────────────────────────────────────────────────────────
-- Under Umbriel the window manager is the compositor itself, and this page is its config: the windows' look and blur, what moves,
-- the shaders it draws on borders, windows, the screen and the cursor, and how it lays windows out. One row each, numbered as the
-- scene's `umbv` records are; the scene sends what it read off the row and the logic turns it into the compositor's own key and
-- value. Every row is applied the moment it is touched, with `umbriel config set` (an override the compositor keeps until it
-- exits), and then kept by `vitreus-umbriel set` in a file of its own, included from the person's config, so it holds past the
-- session (`bin/vitreus-umbriel`; the scene's permissions give no `sh`, so the helper does the writing). It is the same panel row
-- as Settings > Pleamar-WM, and only one of the two pages is there (see `wm_umb` in vitreus.plm).
do
    -- A row: `key`, then what it is, then (for a slider) its two ends and what the end reads, or (for a picker and a hot corner)
    -- the words it offers, in the compositor's spelling. "int" and "float" are sliders, "bool" a switch, "word" a picker, "fx" a
    -- shader stepped along its list, "corner" a hot corner (two keys: whether it is on, and what it does).
    local C = {
        [1]  = { "appearance.corner_radius", "int", 0, 100, "px" },
        [2]  = { "appearance.border_width", "int", 0, 100, "px" },
        [3]  = { "appearance.outer_border_width", "int", 0, 100, "px" },
        [4]  = { "layout.gap", "int", 0, 500, "px" },
        [5]  = { "appearance.shadow.enabled", "bool" },
        [6]  = { "appearance.shadow.softness", "int", 0, 200, "px" },
        [7]  = { "appearance.drag_opacity", "float", 0, 1, "pct" },
        [8]  = { "appearance.opaque_fullscreen", "bool" },
        -- 9 writes two keys (see FRAMES): what the app does with its decoration, and whether Umbriel's bar is there
        [9]  = { "appearance.prefer_no_csd", "frame" },
        [10] = { "appearance.blur.enabled", "bool" },
        [11] = { "appearance.blur.radius", "int", 0, 100, "px" },
        [12] = { "appearance.blur.passes", "int", 0, 8, "raw" },
        [13] = { "appearance.blur.saturation", "float", 0, 2, "pct" },
        [14] = { "appearance.blur.brightness", "float", 0, 2, "pct" },
        [15] = { "appearance.blur.contrast", "float", 0, 2, "pct" },
        [16] = { "appearance.blur.noise", "float", 0, 1, "pct" },
        [17] = { "appearance.blur.client_requests", "bool" },
        [18] = { "appearance.blur.optimized", "bool" },
        [19] = { "animation.enabled", "bool" },
        [20] = { "animation.duration_ms", "int", 1, 1500, "ms" },
        -- 21's fourth word is a spring: it fixes its own duration, so Umbriel refuses the value while a duration is set
        -- ("animation.duration_ms has no effect: every animation curve is a spring"). The page drops the duration it
        -- kept before applying it, and its Speed row is dimmed and cannot be touched while a spring is chosen.
        [21] = { "animation.curve", "word", nil, nil, nil, { "linear", "easeout", "easeinout", "spring:1,900" } },
        [22] = { "animation.windows_in.style", "word", nil, nil, nil, { "popin", "fade", "zoom", "slide", "none" } },
        [23] = { "animation.windows_in.scale", "float", 0.1, 1, "pct" },
        [24] = { "animation.windows_out.style", "word", nil, nil, nil, { "popin", "fade", "zoom", "slide" } },
        [25] = { "animation.windows_out.scale", "float", 0.1, 1, "pct" },
        [26] = { "animation.workspaces.style", "word", nil, nil, nil, { "slide", "reveal" } },
        -- 27 and 29 are `enabled`, which turns the *fade* of the shade off, not the shade (zero is the off): the page draws
        -- the amount only (28, 30) and never writes them, so a person's own `enabled` stays as it is.
        [27] = { "animation.dim_unfocused.enabled", "bool" },
        [28] = { "animation.dim_unfocused.dim", "float", 0, 1, "pct" },
        [29] = { "animation.dialogs.enabled", "bool" },
        [30] = { "animation.dialogs.dim", "float", 0, 1, "pct" },
        [31] = { "animation.windows_in.effect", "fx" },
        [32] = { "animation.windows_out.effect", "fx" },
        [33] = { "animation.windows_move.effect", "fx" },
        [34] = { "animation.workspaces.effect", "fx" },
        [35] = { "animation.overview.effect", "fx" },
        [36] = { "animation.windows_drag.physics", "bool" },
        -- 37 keeps 10..200 of a schema's 1..10000: on a 250-px track a drag would jump by hundreds, and the default is 36
        [37] = { "animation.windows_drag.stiffness", "float", 10, 200, "num" },
        [38] = { "animation.windows_drag.damping", "float", 1, 100, "num" },
        [39] = { "effects.border", "fx" },
        [40] = { "effects.window", "fx" },
        [41] = { "effects.screen", "fx" },
        [42] = { "effects.cursor", "fx" },
        [43] = { "effects.border_unfocused", "bool" },
        [44] = { "effects.in_capture", "bool" },
        [45] = { "effects.max_fps", "int", 0, 240, "fps" },
        [46] = { "layout.mode", "word", nil, nil, nil, { "scrolling", "dwindle", "master", "stacking" } },
        [47] = { "layout.master.position", "word", nil, nil, nil, { "left", "right", "center" } },
        [48] = { "layout.master.default_width_fraction", "float", 0.1, 0.9, "pct" },
        [49] = { "layout.master.new_on_top", "bool" },
        [50] = { "layout.master.new_becomes_master", "bool" },
        [51] = { "layout.dwindle.new_toward_cursor", "bool" },
        [52] = { "layout.dwindle.preserve_split", "bool" },
        [53] = { "layout.scrolling.center_focused", "word", nil, nil, nil, { "never", "always", "on_overflow" } },
        [54] = { "layout.scrolling.scroll_step", "int", 1, 1000, "raw" },
        [55] = { "layout.client_maximize", "word", nil, nil, nil, { "column", "edges" } },
        [56] = { "layout.tabs.default_display", "word", nil, nil, nil, { "normal", "tabbed" } },
        [57] = { "layout.tabs.wrap_focus", "bool" },
        [58] = { "layout.tabs.scroll_switches_tabs", "bool" },
        [59] = { "layout.tabs.middle_click_closes", "bool" },
        [60] = { "overview.zoom", "float", 0.1, 0.75, "pct" },
        [61] = { "overview.titles", "bool" },
        [62] = { "overview.shortcuts", "bool" },
        [63] = { "overview.close_buttons", "bool" },
        [64] = { "overview.background_blur", "bool" },
        [65] = { "overview.workspace_wallpaper", "bool" },
        [66] = { "overview.scroll_factor_horizontal", "float", 0.1, 10, "pct" },
        [67] = { "overview.scroll_factor_vertical", "float", 0.1, 10, "pct" },
        [68] = { "hot_corners.top_left", "corner", nil, nil, nil, { "", "overview-open", "overview-open spread" } },
        [69] = { "hot_corners.top_right", "corner", nil, nil, nil, { "", "overview-open", "overview-open spread" } },
        [70] = { "hot_corners.bottom_left", "corner", nil, nil, nil, { "", "overview-open", "overview-open spread" } },
        [71] = { "hot_corners.bottom_right", "corner", nil, nil, nil, { "", "overview-open", "overview-open spread" } },
        [72] = { "animation.windows_drag.on_moves", "bool" },
        [73] = { "animation.windows_drag.on_resize", "bool" },
        -- 74..77: one animation event's own speed. Under a spring the length lives in the event's own `curve`
        -- ("spring:damping,stiffness"), under any other curve in its `duration_ms`; `umb_speed` reads and writes
        -- whichever the event really uses. The row's key is the event table, the two keys hang off it.
        [74] = { "animation.windows_in", "speed", 120, 2000, "ms" },
        [75] = { "animation.windows_out", "speed", 120, 2000, "ms" },
        [76] = { "animation.windows_move", "speed", 120, 2000, "ms" },
        [77] = { "animation.workspaces", "speed", 120, 2000, "ms" },
    }
    local LAST = 77

    -- The four per-event speeds. New top-level state lives on a global table: the chunk is at Luau's 200-local
    -- limit. A spring derives its own duration from stiffness and damping, so the speed row keeps the ms it shows
    -- in step with the curve the event really has: for a spring it turns the ms into a stiffness (keeping the
    -- damping and so the shape), for anything else it writes `duration_ms`.
    umb_speed = {
        ev = { [74] = "windows_in", [75] = "windows_out", [76] = "windows_move", [77] = "workspaces" },
        -- Each event's curve when the global one is unset: Umbriel's defaults (src/config/config.h).
        def = { windows_in = { 1, 900 }, windows_out = { 1, 1400 }, windows_move = { 1, 800 }, workspaces = { 1, 800 } },
        keys = {
            ["animation.windows_in.curve"] = 74, ["animation.windows_in.duration_ms"] = 74,
            ["animation.windows_out.curve"] = 75, ["animation.windows_out.duration_ms"] = 75,
            ["animation.windows_move.curve"] = 76, ["animation.windows_move.duration_ms"] = 76,
            ["animation.workspaces.curve"] = 77, ["animation.workspaces.duration_ms"] = 77,
        },
        evc = {}, evd = {},          -- each event's own curve and duration_ms, as the compositor reports them
        gcurve = false, gdur = false, -- the shared animation.curve and animation.duration_ms
    }
    -- The shaders the compositor knows, one list each kind (`vitreus-umbriel presets`).
    local LISTS = { border = {}, window = {}, screen = {}, cursor = {}, animation = {} }
    -- The frame row's five pairs, in its picker's order: prefer_no_csd, and title_bar.mode.
    local FRAMES = { { true, "off" }, { false, "off" }, { true, "negotiated" }, { true, "on" }, { true, "forced" } }
    local FRAME = { prefer = nil, mode = nil }
    local FXKIND = { [31] = "animation", [32] = "animation", [33] = "animation", [34] = "animation", [35] = "animation",
                     [39] = "border", [40] = "window", [41] = "screen", [42] = "cursor" }
    local R, BYKEY = {}, {}                     -- what each row reads now, and the row a key belongs to
    local want, sent, busy = {}, {}, {}         -- the last value asked for each key, the last written, and whether a write is on its way
    local have_presets, loaded, have_read, reads_failed = false, false, false, 0
    local ask_row

    for id = 1, LAST do
        local k = C[id][1]
        local kind = C[id][2]
        if kind ~= "speed" then BYKEY[k] = id end
        if kind == "corner" then BYKEY[k .. ".enabled"] = id; BYKEY[k .. ".action"] = id end
        if kind == "frame" then BYKEY["appearance.title_bar.mode"] = id end
        R[id] = { v = 0, s = 0, on = 0, t = "", n = 0 }
    end

    -- Every row, whole: a model is written as a list, not a record at a time, and its first record is the list's first
    -- element (`rows.0`), so a row's record `n` is the list's `n + 1`. Only once the compositor has been read: a logic
    -- that reloads (a save) starts with every row at nought, and writing that while the page shows would empty the page.
    local function flush()
        if not loaded then return end
        local rows = { R[0] or { v = 0, s = 0, on = 0, t = "" } }
        for i = 1, LAST do rows[i + 1] = R[i] end
        model.umbv = rows
    end

    -- A shader's name as the row can show it: the catalogue's own names run long (`after-dark.somethings-watching`).
    local function short(name)
        if #name <= 26 then return name end
        return name:sub(1, 25) .. "…"
    end

    local function note(s) text.umb_note = s end

    local function frame_row()
        if FRAME.prefer == nil then return end
        local i
        if FRAME.prefer == "false" then i = 1
        elseif FRAME.mode == "off" then i = 0
        elseif FRAME.mode == "negotiated" then i = 2
        elseif FRAME.mode == "on" then i = 3
        else i = 4 end
        R[9].s = i
    end

    -- What the end of a slider reads: pixels, milliseconds, a share as %, a plain number, or the frames' cap (`0` is none).
    local function text_for(id, n)
        local u = C[id][5]
        if u == "px" then return math.floor(n + 0.5) .. " px" end
        if u == "ms" then return math.floor(n + 0.5) .. " ms" end
        if u == "pct" then return math.floor(n * 100 + 0.5) .. " %" end
        if u == "num" then return string.format("%.0f", n) end
        if u == "fps" then return n < 0.5 and tr("No cap") or math.floor(n + 0.5) .. " fps" end
        return tostring(math.floor(n + 0.5))
    end

    -- Per-event speed: a curve string as the compositor wrote it (quoted or bare), and whether it is a spring.
    function umb_speed.parse(raw)
        if raw == nil or raw == false or raw == "" or raw == "null" then return nil end
        raw = raw:gsub('"', "")
        local d, k = raw:match("^spring:([%d%.]+),([%d%.]+)$")
        if d and k then
            return { spring = true, damping = tonumber(d) or 1, stiffness = tonumber(k) or 100 }
        end
        return { spring = false }
    end

    -- The wall-clock length of a spring, as src/core/animation.cpp `springDurationMs` derives it: the unit step from
    -- rest has to settle within 1e-4 of its target. A spring owns its duration, so this is the number the row shows.
    function umb_speed.spring_ms(d, k)
        k = math.max(1e-4, k or 100)
        d = math.max(0, d or 0.75)
        local w0 = math.sqrt(k)
        local beta = d * w0
        local function remain(t)
            local env = math.exp(-beta * t)
            local pos, vel
            if math.abs(d - 1) < 1e-5 then
                pos = 1 - env * (1 + w0 * t)
                vel = env * (w0 * w0 * t)
            elseif d < 1 then
                local wd = w0 * math.sqrt(1 - d * d)
                local c2 = -beta / wd
                local x = wd * t
                pos = 1 + env * (-math.cos(x) + c2 * math.sin(x))
                vel = env * (w0 * w0 / wd) * math.sin(x)
            else
                local wd = w0 * math.sqrt(d * d - 1)
                local c2 = -beta / wd
                local ep, em = math.exp(wd * t), math.exp(-wd * t)
                local ch, sh = (ep + em) / 2, (ep - em) / 2
                pos = 1 + env * (-ch + c2 * sh)
                vel = env * (-wd + beta * beta / wd) * sh
            end
            return math.sqrt((1 - pos) ^ 2 + (vel / w0) ^ 2)
        end
        local lo, hi = 0, 10
        for _ = 1, 40 do
            local mid = (lo + hi) / 2
            if remain(mid) > 1e-4 then lo = mid else hi = mid end
        end
        return math.max(1, math.min(10000, math.ceil(hi * 1000)))
    end

    -- The curve an event really runs: its own if set, else the shared one, else Umbriel's default for that event.
    function umb_speed.effective(ev)
        local own = umb_speed.parse(umb_speed.evc[ev])
        if own then return own end
        local g = umb_speed.parse(umb_speed.gcurve)
        if g then return g end
        local d = umb_speed.def[ev]
        return { spring = true, damping = d[1], stiffness = d[2] }
    end

    function umb_speed.ms_for(ev)
        local eff = umb_speed.effective(ev)
        if eff.spring then return umb_speed.spring_ms(eff.damping, eff.stiffness) end
        local n = umb_speed.parse_num(umb_speed.evd[ev])
        if not n then n = umb_speed.parse_num(umb_speed.gdur) end
        return math.floor((n or 250) + 0.5)
    end

    function umb_speed.parse_num(raw)
        if raw == nil or raw == false or raw == "" or raw == "null" then return nil end
        return tonumber(raw)
    end

    function umb_speed.sync_row(id)
        local ev = umb_speed.ev[id]
        if not ev then return end
        local ms = umb_speed.ms_for(ev)
        local lo, hi = C[id][3], C[id][4]
        R[id].n = ms
        R[id].v = math.max(0, math.min(1, (ms - lo) / (hi - lo)))
        R[id].t = text_for(id, ms)
    end

    function umb_speed.fmt(d)
        if math.abs(d - math.floor(d + 0.5)) < 1e-6 then return tostring(math.floor(d + 0.5)) end
        return tostring(d)
    end

    -- A value as the compositor's TOML says it: numbers bare, words in quotes.
    local function toml_num(id, n)
        if C[id][2] == "int" then return tostring(math.floor(n + 0.5)) end
        return string.format("%.3f", n)
    end

    -- One key as the compositor has it, its row filled. `null` and a blank line are what it prints for a key it does not set: the
    -- row keeps its own default and the picker shows no word chosen.
    local function apply(id, raw)
        local kind = C[id][2]
        if kind == "speed" then return end
        raw = (raw or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if kind == "word" then
            local w = raw:gsub('"', "")
            local found = -1
            for k, name in ipairs(C[id][6]) do if name == w then found = k - 1 end end
            if id == 21 and w:match("^spring:") then found = #C[id][6] - 1 end
            R[id].s = found
        elseif kind == "bool" then
            R[id].on = (raw == "true") and 1 or 0
        elseif kind == "fx" then
            local list = LISTS[FXKIND[id]]
            local at = 0
            if raw ~= "" and raw ~= "null" then
                for k, name in ipairs(list) do if name == raw then at = k end end
                R[id].t = (at > 0) and short(raw) or tr("None")
            else
                R[id].t = tr("None")
            end
            R[id].s = at
        elseif kind == "corner" then
            if raw == "true" then R[id].s = math.max(1, R[id].s) elseif raw == "false" then R[id].s = 0 end
        else
            local n = tonumber(raw)
            if not n then return end
            -- What the compositor has, even past the slider's own ends: the knob stops at its end, the number does not
            -- lie. Only what is *written* is held to the page's range (a value there must be reachable).
            R[id].v = math.max(0, math.min(1, (n - C[id][3]) / math.max(1e-9, C[id][4] - C[id][3])))
            R[id].n = n
            R[id].t = text_for(id, n)
        end
    end

    -- One `umbriel config set` at a time for a key: a drag along a slider asks for a dozen values, and only the last is written. One
    -- the compositor refuses is not shown as applied: the row goes back to what it really has.
    local function push(key, v)
        want[key] = v
        if busy[key] then return end
        busy[key] = true
        local function step()
            local n = want[key]
            if n == sent[key] then busy[key] = nil; return end
            sent[key] = n
            run("umbriel", { "config", "set", key, n }, function(_, code)
                if want[key] ~= n then step() return end
                busy[key] = nil
                if code ~= 0 then sent[key] = nil; ask_row(key) end
            end)
        end
        step()
    end

    -- Kept past the session, when the row rests: the helper writes it in its file, which the compositor watches.
    local keep_seq = {}
    local function keep(key, v)
        keep_seq[key] = (keep_seq[key] or 0) + 1
        local mine = keep_seq[key]
        after(250, function()
            if keep_seq[key] ~= mine then return end
            run("vitreus-umbriel", { "set", key, v }, function(_, code)
                if code ~= 0 then note(tr("A change could not be kept; it holds until you log out")) end
            end)
        end)
    end

    -- One speed slider moved: the ms the row asks for becomes the event's own duration or spring stiffness.
    function umb_speed.write(id, f)
        local ev = umb_speed.ev[id]
        if not ev then return end
        local eff = umb_speed.effective(ev)
        local lo, hi = C[id][3], C[id][4]
        local n = math.floor(lo + math.max(0, math.min(1, f)) * (hi - lo) + 0.5)
        if eff.spring then
            -- Settle time scales as 1 / sqrt(stiffness): keep the damping (the shape) and move the stiffness.
            local cur = umb_speed.spring_ms(eff.damping, eff.stiffness)
            local k = math.max(1, math.min(10000, math.floor(eff.stiffness * (cur / math.max(1, n)) ^ 2 + 0.5)))
            local cs = "spring:" .. umb_speed.fmt(eff.damping) .. "," .. tostring(k)
            local key = "animation." .. ev .. ".curve"
            umb_speed.evc[ev] = '"' .. cs .. '"'
            push(key, '"' .. cs .. '"')
            keep(key, '"' .. cs .. '"')
            local actual = umb_speed.spring_ms(eff.damping, k)
            R[id].n = actual
            R[id].v = math.max(0, math.min(1, (actual - lo) / (hi - lo)))
            R[id].t = text_for(id, actual)
        else
            local key = "animation." .. ev .. ".duration_ms"
            umb_speed.evd[ev] = tostring(n)
            R[id].n = n
            R[id].v = f
            R[id].t = text_for(id, n)
            push(key, tostring(n))
            keep(key, tostring(n))
        end
    end

    -- The rows that also move something of the shell: the corners are the frame's (concentric with the windows'), and the gap is the
    -- room the bar keeps (the struts are the room less the gap, worked out once the slider rests: `wm_frame_sync`).
    local gap_asks = 0
    local gap_writes = 0
    local function settled(id)
        if id == 1 then
            local n = math.floor(C[1][3] + R[1].v * (C[1][4] - C[1][3]) + 0.5)
            pwm_round = n
            if fact.hy_round ~= n then fact.hy_round = n end
            if umb_round_note then umb_round_note(n) end
        elseif id == 4 then
            local n = math.floor(C[4][3] + R[4].v * (C[4][4] - C[4][3]) + 0.5)
            umb_gap = n
            gap_asks = gap_asks + 1
            local mine = gap_asks
            after(250, function() if mine == gap_asks and wm_frame_sync then wm_frame_sync() end end)
        end
    end

    -- One row, given its place along the track (0..1): dragging its slider and typing into its field are the same
    -- write — the same special cases for the rows that move something of the shell (the frame's corners, the bar's
    -- gap) and for the shared length (Speed). The event parses its table and calls this (see `umb_set`).
    local function set_row(id, raw)
        local c = C[id]
        if not c then return end
        local kind = c[2]
        local f = math.max(0, math.min(1, raw or 0))
        if kind == "int" or kind == "float" then
            local n = c[3] + f * (c[4] - c[3])
            if kind == "int" then n = math.floor(n + 0.5) end
            R[id].v = f
            R[id].n = n
            R[id].t = text_for(id, n)
            if id == 20 then
                -- The shared length moved: the speeds that fall back to it follow.
                umb_speed.gdur = tostring(n)
                for sid = 74, 77 do umb_speed.sync_row(sid) end
            end
            if id == 4 then
                -- El hueco se escribe cuando el deslizador reposa: cada paso recompone las ventanas (y en los valores
                -- altos las deja diminutas), así que en pleno arrastre no se ve el ajuste, solo el traqueteo. El
                -- número de la fila sigue la mano igual; el escritorio recoge el valor al parar.
                gap_writes = gap_writes + 1
                local mine = gap_writes
                local v = toml_num(id, n)
                after(200, function()
                    if mine ~= gap_writes then return end
                    push(C[4][1], v); keep(C[4][1], v)
                end)
            else
                push(c[1], toml_num(id, n)); keep(c[1], toml_num(id, n))
            end
        elseif kind == "bool" then
            local on = (raw or 0) > 0.5
            R[id].on = on and 1 or 0
            push(c[1], tostring(on)); keep(c[1], tostring(on))
        elseif kind == "speed" then
            umb_speed.write(id, f)
        elseif kind == "word" then
            local i = math.max(0, math.min(#c[6] - 1, math.floor((raw or 0) + 0.5)))
            R[id].s = i
            local v = '"' .. c[6][i + 1] .. '"'
            if id == 21 then
                local spring = i == #c[6] - 1
                -- The per-event overrides go first, and under a spring the durations too (or the compositor refuses a
                -- duration beside a spring); then the shared curve goes in. The rows are read again so Speed and the
                -- per-event speeds show what there is now.
                local args = { "reset", "animation.windows_in.curve", "animation.windows_out.curve",
                               "animation.windows_move.curve", "animation.workspaces.curve" }
                if spring then
                    args[#args + 1] = "animation.duration_ms"
                    args[#args + 1] = "animation.windows_in.duration_ms"
                    args[#args + 1] = "animation.windows_out.duration_ms"
                    args[#args + 1] = "animation.windows_move.duration_ms"
                    args[#args + 1] = "animation.workspaces.duration_ms"
                end
                umb_speed.gcurve = v
                for ev in pairs(umb_speed.def) do
                    umb_speed.evc[ev] = false
                    if spring then umb_speed.evd[ev] = false end
                end
                for sid = 74, 77 do umb_speed.sync_row(sid) end
                run("vitreus-umbriel", args, function()
                    push(c[1], v); keep(c[1], v)
                    after(600, function() if on_umb then umb_read() end end)
                end)
                flush()
                return
            end
            push(c[1], v); keep(c[1], v)
        elseif kind == "frame" then
            local i = math.max(0, math.min(#FRAMES - 1, math.floor((raw or 0) + 0.5)))
            R[id].s = i
            local f = FRAMES[i + 1]
            push("appearance.prefer_no_csd", tostring(f[1])); keep("appearance.prefer_no_csd", tostring(f[1]))
            push("appearance.title_bar.mode", '"' .. f[2] .. '"'); keep("appearance.title_bar.mode", '"' .. f[2] .. '"')
        elseif kind == "corner" then
            local i = math.max(0, math.min(2, math.floor((raw or 0) + 0.5)))
            R[id].s = i
            push(c[1] .. ".enabled", tostring(i > 0)); keep(c[1] .. ".enabled", tostring(i > 0))
            if i > 0 then
                push(c[1] .. ".action", '"' .. c[6][i + 1] .. '"'); keep(c[1] .. ".action", '"' .. c[6][i + 1] .. '"')
            end
        end
        flush()
        settled(id)
    end
    on("umb_set", function(t)
        if type(t) ~= "table" then return end
        set_row(math.floor((t.id or 0) + 0.5), t.v)
    end)

    -- A shader row stepped along its list (None first: `""`, the compositor draws nothing).
    local function set_fx(id, at)
        local list = LISTS[FXKIND[id]]
        if #list == 0 then return end                    -- the catalogue has not answered: nothing to step to
        at = math.max(0, math.min(#list, at))
        R[id].s = at
        R[id].t = at == 0 and tr("None") or short(list[at])
        local v = '"' .. (at == 0 and "" or list[at]) .. '"'
        push(C[id][1], v); keep(C[id][1], v)
        flush()
    end
    -- One taken from the whole list (the page's own, `pages/umbriel.plm`), not stepped to: it is the same write.
    on("umb_fx_at", function(t)
        if type(t) ~= "table" then return end
        local id = math.floor((t.id or 0) + 0.5)
        if not FXKIND[id] then return end
        set_fx(id, math.floor((t.at or 0) + 0.5))
    end)
    -- The Speed row's number, typed: the slider stops at 1 500 ms (a track 250 long cannot ask for 10 000), so the value
    -- itself opens the row's line as a field (`umb_ms_open`), the digits are taken as they come and written once the typing
    -- rests, and Enter keeps them and closes it. What is typed past the compositor's own end (10 000) is held to it.
    local MS_MAX = 10000
    local ms_seq = 0
    local function set_ms(n)
        n = math.max(1, math.min(MS_MAX, math.floor(n + 0.5)))
        R[20].n = n
        R[20].v = math.max(0, math.min(1, (n - C[20][3]) / (C[20][4] - C[20][3])))
        R[20].t = text_for(20, n)
        push(C[20][1], tostring(n)); keep(C[20][1], tostring(n))
        flush()
    end
    on("umb_ms_open", function()
        if not on_umb or not loaded then return end
        if R[21].s == 3 then return end                 -- a spring owns the time: the row is dimmed and does nothing
        if fact.umb_num_edit > 0.5 then fact.umb_num_edit = 0 end
        local n = math.floor((R[20].n or 0) + 0.5)
        if n < 1 then n = 1 end
        text.umb_ms_ph = n .. " ms"                     -- what it has now, said while the field is empty
        text.umb_ms_in = ""
        fact.umb_ms_edit = 1
        focus("umb_ms_in")
    end)
    on("umb_ms_close", function()
        if fact.umb_ms_edit > 0.5 then focus(); fact.umb_ms_edit = 0 end
    end)
    on("text:umb_ms_in", function(v)
        v = (v or ""):gsub("%D", "")
        if #v > 5 then v = v:sub(1, 5) end
        v = v:gsub("^0+", "")
        if v ~= text.umb_ms_in then text.umb_ms_in = v end
        local n = tonumber(v)
        if not n or fact.umb_ms_edit < 0.5 then return end
        ms_seq = ms_seq + 1
        local mine = ms_seq
        after(450, function()
            if mine == ms_seq and fact.umb_ms_edit > 0.5 then set_ms(n) end
        end)
    end)
    on("submit:umb_ms_in", function(v)
        ms_seq = ms_seq + 1
        local digits = (v or ""):gsub("%D", "")      -- `gsub` gives two values: the text, and how many it changed
        local n = tonumber(digits)
        if n then set_ms(n) end                      -- empty keeps what the row has
        focus()
        fact.umb_ms_edit = 0
    end)

    -- The numeric rows in general: any slider's number is also a field. The row's id says which one opens
    -- (`umb_num_open`), the digits are taken as they come and nothing is applied while typing, and Enter keeps them:
    -- the number shown (what the row's end reads) is turned back into the row's own value and written through the
    -- same path as a drag (`set_row`). What is typed past the row's end is held to it.
    on("umb_num_open", function(t)
        if not on_umb or not loaded then return end
        if fact.umb_ms_edit > 0.5 then fact.umb_ms_edit = 0 end
        -- An event with a named argument arrives as a table (`event umb_num_open(id)`); a bare number is taken too.
        local id = type(t) == "table" and (t.id or 0) or (t or 0)
        id = math.floor(id + 0.5)
        local c = C[id]
        if not c then return end
        local kind = c[2]
        if kind ~= "int" and kind ~= "float" and kind ~= "speed" then return end
        text.umb_num_ph = text_for(id, R[id].n or 0)     -- what it has now, said while the field is empty
        text.umb_num_seen = text.umb_num_ph              -- what the field shows now, measured to keep it at the right edge
        text.umb_num_in = ""
        fact.umb_num_id = id
        fact.umb_num_edit = 1
        focus("umb_num_in")
    end)
    on("umb_num_close", function()
        if fact.umb_num_edit > 0.5 then focus(); fact.umb_num_edit = 0 end
    end)
    on("text:umb_num_in", function(v)
        v = (v or ""):gsub("%D", "")
        if #v > 5 then v = v:sub(1, 5) end
        v = v:gsub("^0+(%d)", "%1")                    -- leading zeros go, but a lone 0 stays: zero is a value
        if v ~= text.umb_num_in then text.umb_num_in = v end
        text.umb_num_seen = if v ~= "" then v else text.umb_num_ph
    end)
    on("submit:umb_num_in", function(v)
        local id = math.floor((fact.umb_num_id or 0) + 0.5)
        local c = C[id]
        local digits = (v or ""):gsub("%D", "")      -- `gsub` gives two values: the text, and how many it changed
        local n = tonumber(digits)
        if c and n and fact.umb_num_edit > 0.5 then
            -- The number shown is what the row's end reads: a share as %, everything else as it is. Held to the
            -- row's own end in the spelling shown, rounded when the row is an integer or a speed (whole ms), then
            -- turned back into the fraction along the track that `set_row` takes.
            local lo, hi = c[3], c[4]
            local slo, shi = lo, hi
            if c[5] == "pct" then slo, shi = lo * 100, hi * 100 end
            n = math.max(slo, math.min(shi, n))
            if c[2] == "int" or c[2] == "speed" then n = math.floor(n + 0.5) end
            if c[5] == "pct" then n = n / 100 end
            set_row(id, math.max(0, math.min(1, (n - lo) / (hi - lo))))
        end
        focus()
        fact.umb_num_edit = 0
    end)

    -- One row, asked again (a write the compositor refused), and every row, as the page opens: one helper call, one line a row.
    ask_row = function(key)
        local sid = umb_speed.keys[key]
        if sid then
            local ev = umb_speed.ev[sid]
            local ck = "animation." .. ev .. ".curve"
            local dk = "animation." .. ev .. ".duration_ms"
            run("vitreus-umbriel", { "get", ck, dk }, function(out)
                for line in (out or ""):gmatch("[^\n]+") do
                    local k, v = line:match("^(.-)=(.*)$")
                    if k == ck then umb_speed.evc[ev] = v
                    elseif k == dk then umb_speed.evd[ev] = v end
                end
                umb_speed.sync_row(sid)
                flush()
            end)
            return
        end
        local cid = BYKEY[key]
        if cid == 9 then
            run("vitreus-umbriel", { "get", "appearance.prefer_no_csd", "appearance.title_bar.mode" }, function(out)
                for line in (out or ""):gmatch("[^\n]+") do
                    local k, v = line:match("^(.-)=(.*)$")
                    if k == "appearance.prefer_no_csd" then FRAME.prefer = v end
                    if k == "appearance.title_bar.mode" then FRAME.mode = v end
                end
                frame_row()
                flush()
            end)
            return
        end
        if cid and C[cid][2] == "corner" then
            local base = C[cid][1]
            run("vitreus-umbriel", { "get", base .. ".enabled", base .. ".action" }, function(out)
                local en, ac
                for line in (out or ""):gmatch("[^\n]+") do
                    local k, v = line:match("^(.-)=(.*)$")
                    if k == base .. ".enabled" then en = v end
                    if k == base .. ".action" then ac = v end
                end
                R[cid].s = en ~= "true" and 0 or (ac == "overview-open spread" and 2 or 1)
                flush()
            end)
            return
        end
        run("vitreus-umbriel", { "get", key }, function(out)
            local k, v = (out or ""):match("^(.-)=(.*)")
            local id = k and BYKEY[k]
            if id then apply(id, v); flush() end
        end)
    end
    local function umb_read()
        if not on_umb then return end
        local args = { "get" }
        for id = 1, LAST do
            if C[id][2] == "corner" then
                args[#args + 1] = C[id][1] .. ".enabled"
                args[#args + 1] = C[id][1] .. ".action"
            elseif C[id][2] == "frame" then
                args[#args + 1] = "appearance.prefer_no_csd"
                args[#args + 1] = "appearance.title_bar.mode"
            elseif C[id][2] == "speed" then
                args[#args + 1] = "animation." .. umb_speed.ev[id] .. ".duration_ms"
                args[#args + 1] = "animation." .. umb_speed.ev[id] .. ".curve"
            else
                args[#args + 1] = C[id][1]
            end
        end
        run("vitreus-umbriel", args, function(out, code)
            if code ~= 0 then
                reads_failed = reads_failed + 1
                note(tr("The compositor could not be read; the page asks again"))
                -- Read once already: the rows keep what the compositor gave them. Never read (a logic that has just
                -- reloaded): the scene's model is left as it was, and the gate stays closed until a read lands.
                if have_read then flush() end
                if reads_failed < 4 then after(3000, function() if on_umb then umb_read() end end) end
                return
            end
            reads_failed = 0
            have_read = true
            local corners = {}
            for line in (out or ""):gmatch("[^\n]+") do
                local k, v = line:match("^(.-)=(.*)$")
                if k then
                    if k == "appearance.prefer_no_csd" then FRAME.prefer = v
                    elseif k == "appearance.title_bar.mode" then FRAME.mode = v
                    end
                    if k == "animation.curve" then
                        umb_speed.gcurve = v
                    elseif k == "animation.duration_ms" then
                        umb_speed.gdur = v
                    else
                        local sid = umb_speed.keys[k]
                        if sid then
                            local ev = umb_speed.ev[sid]
                            if k:match("%.curve$") then umb_speed.evc[ev] = v else umb_speed.evd[ev] = v end
                        end
                    end
                    local base, what = k:match("^(hot_corners%.[%a_]+)%.(%a+)$")
                    if base then
                        corners[base] = corners[base] or {}
                        corners[base][what] = v
                    elseif BYKEY[k] and BYKEY[k] ~= 9 then
                        apply(BYKEY[k], v)
                    end
                end
            end
            frame_row()
            for base, t in pairs(corners) do
                local id = BYKEY[base .. ".enabled"]
                if id then
                    local on = t.enabled == "true"
                    R[id].s = not on and 0 or (t.action == "overview-open spread" and 2 or 1)
                end
            end
            for sid = 74, 77 do umb_speed.sync_row(sid) end
            loaded = true                          -- every row is the compositor's now: from here the page may be written
            flush()
            text.umb_note = tr("Changes apply at once, and are kept for the next sessions")
        end)
        -- The catalogue, once: what the compositor can draw in each slot (`vitreus-umbriel presets`). A border's inner
        -- fill (`overlay`, a window preset the border draws while it applies) is part of its border, not a window effect
        -- of its own: it is left out of the window list, so the Border row is one choice and the fill comes with it.
        if have_presets then return end
        run("vitreus-umbriel", { "presets" }, function(out)
            local all, fills = {}, {}
            for line in (out or ""):gmatch("[^\n]+") do
                local kind, name, fill = line:match("^(%a+)\t([^\t]+)\t?(.*)$")
                if kind and name ~= "" then
                    all[#all + 1] = { kind = kind, name = name }
                    if kind == "border" and fill ~= "" then fills[fill] = true end
                end
            end
            local got = false
            for _, e in ipairs(all) do
                if LISTS[e.kind] and not (e.kind == "window" and fills[e.name]) then
                    LISTS[e.kind][#LISTS[e.kind] + 1] = e.name
                    got = true
                end
            end
            if got then
                have_presets = true
                --  The catalogues as the page's lists show them: record 0 is "None" (the compositor's ""), then a record
                --  per preset in the rows' own order, with `ix` the number `set_fx` takes. `ix` is also the key the row
                --  copies are walked by, so a copy always answers with its own record however far the list is scrolled.
                local function catalogue(kind)
                    local rows = { { label = "None", ix = 0 } }
                    for i, n in ipairs(LISTS[kind] or {}) do rows[i + 1] = { label = n, ix = i } end
                    return rows
                end
                --  How wide each list must be: the longest preset name of its kind, in characters, so a list is never wider
                --  than the words in it nor narrower. (6.2 units a letter at 14, measured on the page.)
                local function longest(kind)
                    local n = 0
                    for _, name in ipairs(LISTS[kind] or {}) do n = math.max(n, #name) end
                    return n
                end
                fact.fxw_an = longest("animation")
                fact.fxw_bo = longest("border")
                fact.fxw_wi = longest("window")
                fact.fxw_sc = longest("screen")
                fact.fxw_cu = longest("cursor")
                model.fxnames = catalogue("animation")
                model.fxbord = catalogue("border")
                model.fxwin = catalogue("window")
                model.fxscr = catalogue("screen")
                model.fxcur = catalogue("cursor")
                umb_read()   -- the names are known now: read again, so the shader rows show theirs
            end
        end)
    end
    -- Reset: the compositor drops the overrides this page made and the helper forgets them, so the person's own
    -- configuration is what the rows show again. One helper call for every key; the page reads itself back after.
    on("umb_reset", function()
        if not on_umb then return end
        if fact.umb_ms_edit > 0.5 then focus(); fact.umb_ms_edit = 0 end
        local args = { "reset" }
        for id = 1, LAST do
            if C[id][2] == "corner" then
                args[#args + 1] = C[id][1] .. ".enabled"
                args[#args + 1] = C[id][1] .. ".action"
            elseif C[id][2] == "frame" then
                args[#args + 1] = "appearance.prefer_no_csd"
                args[#args + 1] = "appearance.title_bar.mode"
            elseif C[id][2] == "speed" then
                args[#args + 1] = "animation." .. umb_speed.ev[id] .. ".duration_ms"
                args[#args + 1] = "animation." .. umb_speed.ev[id] .. ".curve"
            else
                args[#args + 1] = C[id][1]
            end
        end
        run("vitreus-umbriel", args, function(_, code)
            if code ~= 0 then note(tr("The settings could not be forgotten; they still apply until you log out")) return end
            after(600, function() if on_umb then umb_read() end end)
        end)
    end)
    on("umb_refresh", umb_read)
    -- A logic that has just loaded has read nothing: ask once, so a page already open is filled before it is touched
    -- (`flush` writes nothing until then). The page's own open asks again, which costs one helper call.
    after(1500, function() if on_umb then umb_read() end end)
end

-- ── The launcher (SUPER + Space) ──────────────────────────────────────────────────────────────────────────────
-- The launcher. The scene has a field (`text.lq`) and a list (`model.lres`, six rows at most, with
-- the chosen one in the middle of the window; the wheel scrolls the window, and the chosen one stays inside it). What is typed picks the search: apps by default (and a sum, if the text
-- is one), and after a first character `#` files, `>` commands, `:` emoji, `^` the clipboard, `~` wallpapers.
;(function()
    local schedule_preview_fwd
    local S = { desc = {}, apps = {}, res = {}, sel = 1, start = 1, last = nil, seq = 0, counts = {}, emoji = nil, clip = nil }
    local ROWS = 6
    local MODES = { ["#"] = "files", [">"] = "commands", [":"] = "emoji", ["^"] = "clipboard", ["~"] = "wallpapers", ["@"] = "windows", ["?"] = "web", ["!"] = "web", ["$"] = "snippets", ["="] = "calc", ["+"] = "packages" }
    local LABEL = { apps = "Apps", calc = "Calc", files = "Files", commands = "Commands", emoji = "Emoji", clipboard = "Clipboard", wallpapers = "Wallpapers", windows = "Windows", web = "Web", snippets = "Snippets", packages = "Packages" }

    local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
    local function lq() return text.lq or "" end

    -- The window of rows shown: the chosen one is kept in view.
    local function render(keep)
        local n = #S.res
        S.sel = math.max(1, math.min(math.max(1, n), S.sel))
        if keep then S.start = math.max(1, math.min(S.start, n - ROWS + 1))
        else S.start = math.max(1, math.min(S.sel - math.floor(ROWS / 2), n - ROWS + 1)) end
        local rows = {}
        for i = 0, ROWS - 1 do
            local r = S.res[S.start + i]
            if not r then break end
            rows[#rows + 1] = {
                title = r.title, sub = r.sub or "", desc = r.desc or "", hasdesc = (r.desc or "") ~= "", glyph = r.glyph or ((r.title or "?"):match("^[%z\1-\127\194-\244][\128-\191]*") or "?"):upper(),   -- (the first letter, not its first byte: "Übersicht" gave half a character)
                sel = (S.start + i) == S.sel, hasicon = (r.icon or "") ~= "", icon = r.icon or "", deletable = r.del ~= nil,
                pinnable = r.app ~= nil, pin = r.app ~= nil and cdk_pinned(r.app),
            }
        end
        model.lres = rows
        fact.lcount = #rows
        text.lfoot = n > 0 and string.format("%d / %d", S.sel, n) or ""
        S.shown = S.res[S.sel]
        if S.shown ~= S.prev then S.prev = S.shown; schedule_preview_fwd(S.shown) end
    end

    local function show(list, msg)
        S.res = list
        S.sel = 1
        text.lmsg = (#list == 0) and (msg or tr("No results")) or ""
        render()
    end

    local function lua_quote(s) return string.format("%q", s):gsub("\\\n", "\\n") end
    local function spawn(cmd)              -- start it on the desktop, detached from this shell
        exec_on_desktop(cmd)
    end
    local function set_panel(name) cur_panel = name; fact.panel = name end
    local function close() set_panel("none") end

    -- Launch counts, so what is used most comes first when nothing is typed.
    do
        local ok, saved = pcall(sys.ask, "files.read", "launcher.json", "json")
        if ok and type(saved) == "table" and type(saved.counts) == "table" then S.counts = saved.counts end
    end
    local function bump(id)
        if not id or id == "" then return end
        S.counts[id] = (S.counts[id] or 0) + 1
        pcall(sys.call, "files.write", "launcher.json", { counts = S.counts })
    end

    sys.watch("apps", function(list) S.apps = list or {}; if S.last ~= nil and S.mode == "apps" then S.last = nil end end)

    -- What each app says about itself (the Comment of its .desktop file, else its GenericName): one pass over the
    -- folders the apps live in, with `find` running `grep` on the files it finds.
    with_dirs(function(d)
        local dirs = { "/usr/share/applications", d.home .. "/.local/share/applications",
                       "/var/lib/flatpak/exports/share/applications", d.home .. "/.local/share/flatpak/exports/share/applications" }
        local args = {}
        for _, dir in ipairs(dirs) do args[#args + 1] = dir end
        for _, x in ipairs({ "-name", "*.desktop", "-exec", "grep", "-H", "-E", "^(Comment|GenericName)=", "{}", "+" }) do args[#args + 1] = x end
        run("find", args, function(out)
            local comment, generic = {}, {}
            for path, key, val in (out or ""):gmatch("([^\n:]+%.desktop):(%a+)=([^\n]*)") do
                local id = path:match("([^/]+)%.desktop$")
                if key == "Comment" then comment[id] = comment[id] or val else generic[id] = generic[id] or val end
            end
            for id, v in pairs(generic) do S.desc[id] = v end
            for id, v in pairs(comment) do S.desc[id] = v end
            S.last = nil                      -- the rows are made again, now with their lines
        end)
    end)

    -- ── the preview beside the rows (files, the clipboard, wallpapers) ──
    local P = { n = 0, seq = 0 }
    local IMG = { jpg = true, jpeg = true, png = true, webp = true, gif = true, bmp = true, tiff = true, avif = true, jxl = true }
    local function fmt_size(n)
        n = tonumber(n) or 0
        if n < 1024 then return string.format("%d B", n) end
        local units = { "KiB", "MiB", "GiB", "TiB" }
        local v = n
        for _, u in ipairs(units) do
            v = v / 1024
            if v < 1024 or u == "TiB" then return num_text(v < 10 and "%.1f %s" or "%.0f %s", v, u) end
        end
    end
    local function detail(i, k, v) text["lp_k" .. i] = k or ""; text["lp_v" .. i] = v or "" end
    local function clear_preview()
        text.lp_kind, text.lp_title, text.lp_path, text.lp_body = "", "", "", ""
        for i = 1, 4 do detail(i) end
        fact.lp_img_on = false
    end
    local function short(path, home) return (path:gsub("^" .. home:gsub("%p", "%%%0"), "~")) end

    -- A small copy of a picture (the scene draws a fixed 480 x 320 image, asked for again with a new version).
    local function thumb(src, seq)
        with_dirs(function(d)
            local out = d.cache .. "/lp.png"
            run("mkdir", { "-p", d.cache }, function()
                run("magick", { src .. "[0]", "-auto-orient", "-thumbnail", "480x320", "-background", "none",
                                "-gravity", "center", "-extent", "480x320", out }, function(_, code)
                    if code == 0 and seq == P.seq then
                        P.n = P.n + 1
                        text.lp_imgpath = out .. "?" .. P.n
                        fact.lp_img_on = true
                    end
                end)
            end)
        end)
    end

    -- A file: its name and place, then size, date and type as they come in, and the picture if it is one.
    local function preview_file(path, kind, seq)
        with_dirs(function(d)
            text.lp_kind = kind
            text.lp_title = path:match("([^/]+)$") or path
            text.lp_path = short(path:match("^(.*)/[^/]*$") or "", d.home)
        end)
        detail(1, tr("Size"), "…"); detail(2, tr("Modified"), "…"); detail(3, tr("Type"), "…"); detail(4)
        run("stat", { "-c", "%s|%Y|%F", path }, function(out)
            if seq ~= P.seq then return end
            local size, mtime, kindname = (out or ""):match("^(%d+)|(%d+)|(.-)%s*$")
            if not size then detail(1, tr("Size"), tr("gone")); detail(2); detail(3); return end
            detail(1, tr("Size"), kindname == "directory" and tr("Folder") or fmt_size(size))
            detail(2, tr("Modified"), os.date("%Y-%m-%d %H:%M", tonumber(mtime)))
        end)
        run("file", { "--mime-type", "-b", path }, function(out)
            if seq ~= P.seq then return end
            local m = (out or ""):gsub("%s+$", "")
            if m ~= "" then detail(3, "Type", m) end
        end)
        local ext = (path:match("%.(%w+)$") or ""):lower()
        if IMG[ext] then
            run("magick", { "identify", "-format", "%wx%h", path .. "[0]" }, function(out, code)
                if seq == P.seq and code == 0 then detail(4, tr("Size px"), (out or ""):gsub("%s+$", "")) end
            end)
            thumb(path, seq)
        end
    end

    -- Called with the chosen row: the preview follows a moment after the selection settles.
    local function schedule_preview(r)
        P.seq = P.seq + 1
        local seq = P.seq
        if not (r and r.pv) then return clear_preview() end
        after(110, function()
            if seq ~= P.seq then return end
            clear_preview()
            r.pv(seq)
        end)
    end

    schedule_preview_fwd = schedule_preview
    -- cliphist wants the entry's line on its input, and `run` has an input from a file: write the id, decode.
    local function clip_decode(c, cb)
        with_dirs(function(d)
            pcall(sys.call, "files.write", "lp-line.txt", c.id .. "\t")
            run("cliphist", { "decode" }, cb, { stdin = d.data .. "/lp-line.txt" })
        end)
    end

    -- Taking an entry out of the history: cliphist reads the entry's line (its id first) on its input, as `decode` does. It has its own
    -- file, so a preview being decoded at the same moment does not read a half-written one.
    local function clip_delete(c)
        with_dirs(function(d)
            pcall(sys.call, "files.write", "lp-del.txt", c.id .. "\t")
            run("cliphist", { "delete" }, function() end, { stdin = d.data .. "/lp-del.txt" })
        end)
    end

    local function preview_clip(c, seq)
        if c.image then
            text.lp_kind = tr("IMAGE")
            text.lp_title = tr("Copied image")
            local size, fmt, dims = c.text:match("binary data ([%d%.]+ %a+) (%a+) (%d+x%d+)")
            detail(1, tr("Size"), size); detail(2, tr("Format"), fmt and fmt:upper()); detail(3, tr("Size px"), dims); detail(4)
            with_dirs(function(d)
                local out = d.cache .. "/lp.png"
                run("mkdir", { "-p", d.cache }, function()
                    run("vitreus-clipimg", { "thumb", c.id, out }, function(_, code)
                        if code == 0 and seq == P.seq then
                            P.n = P.n + 1
                            text.lp_imgpath = out .. "?" .. P.n
                            fact.lp_img_on = true
                        end
                    end)
                end)
            end)
            return
        end
        clip_decode(c, function(o)
            if seq ~= P.seq then return end
            o = o or ""
            local one = o:gsub("%s+$", "")
            if not one:find("\n") and (one:find("^/") or one:find("^file://")) then
                return preview_file((one:gsub("^file://", "")), tr("FILE"), seq)
            end
            text.lp_kind = tr("TEXT")
            text.lp_title = require("logic/i18n")()("{n} characters", { n = #o })
            text.lp_body = o:sub(1, 600)
        end)
    end


    -- ── apps ──
    local function clean_exec(e)
        e = (e or ""):gsub("%%%%", "\1"):gsub("%%[fFuUdDnNickvm]", ""):gsub("\1", "%%")
        return trim(e)
    end
    local function app_row(a)
        return { title = a.name or a.id or "?", sub = "", desc = S.desc[((a.id or ""):gsub("%.desktop$", ""))] or "", icon = a.icon or "", app = a,
                 run = function() bump(a.id or a.name); spawn(a.terminal and in_terminal(clean_exec(a.exec)) or clean_exec(a.exec)) end }
    end
    local function search_apps(q)
        local out = {}
        q = q:lower()
        if q == "" then
            local list = {}
            for _, a in ipairs(S.apps) do list[#list + 1] = a end
            table.sort(list, function(x, y)
                local cx, cy = S.counts[x.id or x.name] or 0, S.counts[y.id or y.name] or 0
                if cx ~= cy then return cx > cy end
                return (x.name or ""):lower() < (y.name or ""):lower()
            end)
            for _, a in ipairs(list) do out[#out + 1] = app_row(a) end
            return out
        end
        local scored = {}
        for _, a in ipairs(S.apps) do
            local name = (a.name or ""):lower()
            local sc = 0
            if name == q then sc = 100
            elseif name:sub(1, #q) == q then sc = 80
            elseif name:find(" " .. q, 1, true) then sc = 60
            elseif name:find(q, 1, true) then sc = 40
            elseif (a.id or ""):lower():find(q, 1, true) or (a.wmclass or ""):lower():find(q, 1, true) then sc = 20 end
            if sc > 0 then
                sc = sc + math.min(10, S.counts[a.id or a.name] or 0)
                scored[#scored + 1] = { sc = sc, a = a }
            end
        end
        table.sort(scored, function(x, y)
            if x.sc ~= y.sc then return x.sc > y.sc end
            return (x.a.name or ""):lower() < (y.a.name or ""):lower()
        end)
        for _, e in ipairs(scored) do out[#out + 1] = app_row(e.a) end
        return out
    end

    -- ── a sum ──
    local function calc(src)
        local pos = 1
        local s = src:gsub("%s+", ""):lower()
        local function peek() return s:sub(pos, pos) end
        local expr
        local FUN = { sqrt = math.sqrt, sin = math.sin, cos = math.cos, tan = math.tan, abs = math.abs,
                      floor = math.floor, ceil = math.ceil, log = math.log10, ln = math.log,
                      round = function(x) return math.floor(x + 0.5) end }
        local function atom()
            local c = peek()
            if c == "(" then
                pos = pos + 1
                local v = expr()
                if peek() ~= ")" then error("paren") end
                pos = pos + 1
                return v
            elseif c == "-" then pos = pos + 1; return -atom()
            elseif c == "+" then pos = pos + 1; return atom() end
            local num = s:match("^%d*%.?%d+", pos) or s:match("^%d+", pos)
            if num then pos = pos + #num; return tonumber(num) end
            local id = s:match("^%a+", pos)
            if id then
                pos = pos + #id
                if id == "pi" then return math.pi elseif id == "e" then return math.exp(1) end
                local f = FUN[id]
                if not f or peek() ~= "(" then error("name") end
                pos = pos + 1
                local v = expr()
                if peek() ~= ")" then error("paren") end
                pos = pos + 1
                return f(v)
            end
            error("token")
        end
        local function pow()
            local v = atom()
            if peek() == "^" then pos = pos + 1; return v ^ pow() end
            return v
        end
        local function term()
            local v = pow()
            while true do
                local c = peek()
                if c == "*" then pos = pos + 1; v = v * pow()
                elseif c == "/" then pos = pos + 1; v = v / pow()
                elseif c == "%" then pos = pos + 1; v = v % pow()
                else return v end
            end
        end
        expr = function()
            local v = term()
            while true do
                local c = peek()
                if c == "+" then pos = pos + 1; v = v + term()
                elseif c == "-" then pos = pos + 1; v = v - term()
                else return v end
            end
        end
        local v = expr()
        if pos <= #s then error("trailing") end
        return v
    end
    local function try_calc(q)
        if not q:find("%d") or not q:find("[%+%-%*/%%%^%(]") and not q:find("%a%(") then return nil end
        if q:find("[^%d%a%s%.%+%-%*/%%%^%(%)]") then return nil end
        local ok, v = pcall(calc, q)
        if not ok or type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return nil end
        local str = string.format("%.10g", v)
        return { title = "= " .. str, sub = require("logic/i18n")()("{sum} · Enter copies", { sum = q }), glyph = "=",
                 run = function() run("wl-copy", {}, function() end, { input = str, output = false }) end }
    end

    -- A card on the desktop with its own scene: asked how it is, started if it is not running, and shown or put away. (The desktop editor, desktopedit/, says
    -- these over `pleamar --say`; a widget that is off is not running, see desktopclock/widget_place.luau.)
    local function toggle_scene(name, dir)
        run("pleamar", { "--say", name, "get shown" }, function(out, code)
            if code ~= 0 then
                exec_on_desktop('vitreus-keep "${XDG_CONFIG_HOME:-$HOME/.config}/pleamar/shells/vitreus/' .. dir .. '/' .. dir .. '.plm"')
                scene_say_when_up(name, { "fact shown true" })       -- (asked until it answers: a fixed 2.5 s was too short for a slow start, and the widget ran unseen)
                return
            end
            local on = (out or ""):match("true") ~= nil
            run("pleamar", { "--say", name, "fact shown " .. (on and "false" or "true") }, function() end)
        end)
    end
    -- (`cam_toggle`, the webcam: the Desk's Camera now, pages/desk_decl.plm opens it; logic/desk_cam.luau runs the camera)
    -- A new sticky note: the sticker scene is started if it is not running, then asked for one where the menu said (or the middle).
    local function new_sticker(mon, x, y)
        local function send()
            run("pleamar", { "--say", "desktopnotes", "fact shown true" }, function()
                run("pleamar", { "--say", "desktopnotes", "fact nmon " .. mon }, function()
                    run("pleamar", { "--say", "desktopnotes", "fact nx " .. x }, function()
                        run("pleamar", { "--say", "desktopnotes", "fact ny " .. y }, function()
                            run("pleamar", { "--say", "desktopnotes", "emit note_new" }, function() end)
                        end)
                    end)
                end)
            end)
        end
        run("pleamar", { "--say", "desktopnotes", "get shown" }, function(_, code)
            if code ~= 0 then
                exec_on_desktop('vitreus-keep "${XDG_CONFIG_HOME:-$HOME/.config}/pleamar/shells/vitreus/desktopnotes/desktopnotes.plm"')
                -- Not a fixed wait: ask again until the scene answers (it takes about a second to start), for five seconds at most.
                local tries = 0
                local function wait()
                    tries = tries + 1
                    run("pleamar", { "--say", "desktopnotes", "get shown" }, function(_, c)
                        if c == 0 or tries >= 25 then send() else after(200, wait) end
                    end)
                end
                after(300, wait)
            else
                send()
            end
        end)
    end
    -- The Desk's Notes put a note on the desktop with this (a global: the modules cannot hear this chunk's events): the sticker scene gets the
    -- text first, then a new sticker in the middle of the screen the pointer is on.
    function desk_sticky_new(str)
        local one = (tostring(str or ""):gsub("\r", ""):gsub("\n", "\\n"))
        run("pleamar", { "--say", "desktopnotes", "text nt_seed " .. one }, function() new_sticker(0, -1, -1) end)
    end
    on("sticky_new", function()
        new_sticker(math.floor((tonumber(fact.sn_mon) or 0) + 0.5), math.floor(tonumber(fact.sn_x) or -1), math.floor(tonumber(fact.sn_y) or -1))
        fact.sn_mon, fact.sn_x, fact.sn_y = 0, -1, -1
    end)
    on("dclock_toggle", function() toggle_scene("desktopclock", "desktopclock") end)
    on("dsys_toggle", function() toggle_scene("desktopsysmon", "desktopsysmon") end)
    on("dsun_toggle", function() toggle_scene("desktopsun", "desktopsun") end)
    -- The Sun Clock card (desktopsun/) is not in the autostart file: it is started here at login, only when it was left on (its scene keeps that in its
    -- desktopsun.json), so that a card nobody turned on costs nothing. Started any other time by Settings > Widgets or the launcher.
    after(5000, function()
        with_dirs(function(d)
            run("grep", { "-qE", '"shown": *true', d.data .. "/../desktopsun/desktopsun.json" }, function(_, code)
                if code ~= 0 then return end
                run("pleamar", { "--say", "desktopsun", "get shown" }, function(_, up)
                    if up ~= 0 then exec_on_desktop('vitreus-keep "${XDG_CONFIG_HOME:-$HOME/.config}/pleamar/shells/vitreus/desktopsun/desktopsun.plm"') end
                end)
            end)
        end)
    end)

    -- ── commands ──
    local function open_settings(page)
        return function() fact.set_page = page; set_panel("settings"); return true end
    end
    -- Each command: title, what it is, what it does, and words that find it besides its title (all searched, spaces ignored).
    local COMMANDS = {
        { "Settings: Wallpaper", "open", open_settings("pg_wall"), "background picture image folder slideshow desktop parallax depth mouse" },
        { "Settings: Glass", "open", open_settings("pg_glass"), "blur transparency frosted liquid look appearance theme" },
        { "Settings: Display", "open", open_settings("pg_disp"), "monitor screen resolution refresh rate scale arrangement vrr position" },
        { "Settings: Idle and sleep", "open", open_settings("pg_idle"), "lock screen off sleep suspend timeout hypridle inactivity minutes" },
        { "Settings: Greeter", "open", open_settings("pg_greeter"), "login screen sddm greeter sign in background video picture wallpaper clock" },
        { "Settings: Night mode", "open", open_settings("pg_night"), "nightlight blue light warm tint redshift filter schedule eyes" },
        { "Game mode: toggle", "action", function() spawn('pleamar --say vitreus "emit game_toggle"') end, "game gaming play performance fullscreen tearing latency fps on off" },
        { "Night mode: toggle", "action", function() spawn('pleamar --say vitreus "emit night_toggle"') end, "nightlight blue light warm tint redshift filter on off" },
        { "Settings: Hyprland", "open", open_settings("pg_hypr"), "window manager gaps border layout animations tearing input keyboard mouse touchpad" },
        { "Settings: Pleamar-WM", "open", open_settings("pg_wm"), "pleamar wm umbriel window manager gaps layout columns rows grid leader floating free rain snow weather pointer mouse touchpad speed natural scroll tap idle screen off keybinds session corners border round radius" },
        { "Settings: Update", "open", open_settings("pg_about"), "about version info credits vitreus pleamar update updates upgrade check changelog news" },
        { "Settings: System monitor", "open", open_settings("pg_sys"), "cpu gpu ram memory disk network temperature fan processes task manager performance usage" },
        { "Settings: Text in pictures", "open", open_settings("pg_disp"), "ocr language languages tesseract read recognise text image screenshot translate" },
        { "Settings: Notifications", "open", open_settings("pg_nt"), "alerts do not disturb dnd sounds rules apps banner mute" },
        { "Settings: Bar", "open", open_settings("pg_bar"), "panel widgets order clock tray media title items layout island frame top left position" },
        { "Settings: Lock screen", "open", open_settings("pg_lock"), "lockscreen lock password mask blur clock date format media player shapes dots asterisks symbols special palette colours colors example live test glyphs vibrant neon pastel monochrome security idle" },
        { "Calendar", "panel", function() set_panel("calendar"); return true end, "date month day reminders schedule" },
        { "Controls", "panel", function() set_panel("controls"); return true end, "quick settings wifi bluetooth volume brightness power profile capture screenshot record" },
        { "Player", "panel", function() fact.dash_tab = "dtab_med"; set_panel("calendar"); return true end, "music media playback spotify song pause play next" },
        { "Wallpaper picker", "action", function() spawn('pleamar --say vitreus "emit wp_picker_toggle"') end, "backgrounds wallpapers hexagons colour choose change" },
        { "Screenshot: all monitors", "action", function() spawn('pleamar --say vitreus "emit shot 2"') end, "screenshot capture picture every screen both displays desktop" },
        { "Workspace overview", "action", function() spawn('pleamar --say vitreus "emit ov_toggle"') end, "workspaces windows switch expose desktops" },
        { "Random wallpaper", "action", function() local f = wp_random_pick(); if f then wp_apply(f) end end, "shuffle background change surprise" },
        { "Lyrics: ask before looking them up again", "action", function() spawn('pleamar --say vitreus "emit lyr_forget"') end, "lyrics words song lrclib cassette side b privacy off stop" },
        { "Tour", "action", function() tour_fx.open() end, "welcome help keys shortcuts guide tutorial intro first start how" },
        { "Lock session", "action", function() spawn('pleamar --say lockscreen "fact locked true"') end, "lockscreen lock screen secure away password" },
        { "Settings: Style", "open", open_settings("pg_style"), "style pencil sketch boil wobble hand drawn ink clean shading hatching lines look" },
        { "Settings: Theme", "open", open_settings("pg_theme"), "colours colors palette theme glass retro cassette plastic iris accent wallpaper" },
        { "Settings: Keybinds", "open", open_settings("pg_keys"), "keybinds keyboard shortcuts keys hotkeys bindings shortcut super combo remap" },
        { "Settings: Widgets", "open", open_settings("pg_clock"), "widgets clock system monitor sun clock world map sunrise sunset audio visualiser visualizer cava desktop clock glass digits time wallpaper layout inline stacked staggered hero position corner size weight tint 12 24 hour" },
        { "Settings: Network", "open", open_settings("pg_vpn"), "network ethernet wired cable wifi connection ip address router gateway dns name servers static dhcp manual traffic speed vpn wireguard openvpn nordvpn split tunnel skip bypass exclude exempt sites apps" },
        { "Settings: Weather location", "open", open_settings("pg_vpn"), "weather forecast location city zip code place celsius fahrenheit units vpn calendar temperature" },
        { "Desktop clock: toggle", "action", function() toggle_scene("desktopclock", "desktopclock") end, "clock desktop glass digits time wallpaper show hide on off" },
        { "Desktop system monitor: toggle", "action", function() toggle_scene("desktopsysmon", "desktopsysmon") end, "system monitor desktop widget card cpu memory gpu network show hide on off" },
        { "Desktop sun clock: toggle", "action", function()
            -- The Sun Clock card (desktopsun/), its own scene: started if it is not running, as the system monitor is.
            run("pleamar", { "--say", "desktopsun", "get shown" }, function(out, code)
                if code ~= 0 then
                    exec_on_desktop('vitreus-keep "${XDG_CONFIG_HOME:-$HOME/.config}/pleamar/shells/vitreus/desktopsun/desktopsun.plm"')
                    after(2500, function() run("pleamar", { "--say", "desktopsun", "fact shown true" }, function() end) end)
                    return
                end
                local on = (out or ""):match("true") ~= nil
                run("pleamar", { "--say", "desktopsun", "fact shown " .. (on and "false" or "true") }, function() end)
            end)
        end, "sun clock sunclock world map day night sunrise sunset daylight terminator desktop widget card show hide on off" },
        { "Audio visualiser: toggle", "action", function() spawn('pleamar --say vitreus "emit fw_toggle"') end, "audio visualiser visualizer cava spectrum music bars wave equalizer desktop widget show hide on off" },
        { "Settings: Workspaces", "open", open_settings("pg_ws"), "workspace marks indicators dots pips numbers numerals rings capsule apps icons bar" },
        { "Camera (on myPad)", "action", function() spawn('pleamar --say vitreus "emit cam_toggle"') end, "webcam camera self view mirror face round window record screen show hide on off" },
        { "Sticky note: new", "action", function() spawn('pleamar --say vitreus "emit sticky_new"') end, "sticky note sticker new add notes desktop paper write" },
        { "Files", "action", function() spawn('PATH="$HOME/.local/bin:$PATH" vitreus-files') end, "files file manager folder folders browse explorer home documents downloads search sonda nautilus" },
        { "Ask about the clipboard", "action", function()
            -- The last thing copied goes to the Desk's Ask tab as an attachment, to be sent with whatever is typed there (never by itself).
            run("cliphist", { "list" }, function(o)
                local id, txt = (o or ""):match("^(%d+)\t([^\n]*)")
                if not id or txt:find("^%[%[ binary data") then return end
                clip_decode({ id = id }, function(t) ask_attach_from("Clipboard", t or "") end)
            end)
        end, "ai assistant claude ollama question explain paste copied text chat" },
        { "Suspend", "action", function() run("systemctl", { "suspend" }, function() end) end, "sleep standby" },
        { "Reload Hyprland", "action", function() run("hyprctl", { "reload" }, function() end) end, "restart config refresh compositor" },
    }
    COMMANDS[#COMMANDS + 1] = { "Colour: the theme's own", "palette", function() spawn('pleamar --say vitreus "emit pal_pick -1"'); return true end, "colours palette theme own default" }
    for k, q in ipairs(vpal.list) do
        COMMANDS[#COMMANDS + 1] = { require("logic/i18n")()("Colour: {name}", { name = q.name }), "palette", function() spawn('pleamar --say vitreus "emit pal_pick_all ' .. (k - 1) .. '"'); return true end,
            "colours palette theme " .. (q.credit and q.credit.from and (q.credit.from .. " ") or "") .. q.name:lower() }
    end
    local function search_commands(q)
        q = q:lower()
        local qn = q:gsub("%s+", "")
        local out = {}
        for _, c in ipairs(COMMANDS) do
            -- found by the title or by its words; every word typed has to be in them, or what was typed (spaces and all) is in them with
            -- the spaces left out, so "lockscreen" finds "Lock screen" and "settings: lockscreen" finds its page
            local hay = (c[1] .. " " .. tr(c[1]) .. " " .. (c[4] or "")):lower()      -- (the title as written and as shown: the language's)
            local match = q == ""
            if not match then
                match = hay:gsub("%s+", ""):find(qn, 1, true) ~= nil
                if not match then
                    match = true
                    for word in q:gmatch("%S+") do
                        if not hay:find(word, 1, true) then match = false break end
                    end
                end
            end
            if match then
                out[#out + 1] = { title = tr(c[1]), sub = tr(c[2]), glyph = ">", run = c[3] }
            end
        end
        return out
    end

    -- ── wallpapers ──
    local function search_wallpapers(q)
        q = q:lower()
        local out = {}
        for _, f in ipairs(wp_files) do
            local name = wpr.rel(f)          -- (with its folder inside the wallpaper folder, when it is in one)
            if q == "" or name:lower():find(q, 1, true) then
                out[#out + 1] = { title = name, sub = tr("wallpaper"), glyph = "▣", run = function() wp_apply(f) end,
                                  pv = function(seq) preview_file(f, tr("WALLPAPER"), seq) end }
                if #out >= 60 then break end
            end
        end
        return out
    end

    -- ── emoji ──
    local function search_emoji(q, done)
        local function go()
            q = q:lower()
            local scored = {}
            for i, e in ipairs(S.emoji) do
                local sc = 0
                if q == "" then
                    if e.g == "Smileys" then sc = 1000 - i end
                else
                    local n, k = (e.n or ""):lower(), (e.k or ""):lower()
                    if n == q or k == q then sc = 100
                    elseif n:sub(1, #q) == q then sc = 80
                    elseif n:find(" " .. q, 1, true) then sc = 60
                    elseif n:find(q, 1, true) or k:find(q, 1, true) then sc = 40 end
                end
                if sc > 0 then scored[#scored + 1] = { sc = sc, i = i, e = e } end
            end
            table.sort(scored, function(a, b) if a.sc ~= b.sc then return a.sc > b.sc end return a.i < b.i end)
            local out = {}
            for _, x in ipairs(scored) do
                local ch = x.e.c
                out[#out + 1] = { title = x.e.n, sub = x.e.g, glyph = ch,
                                  run = function() run("wl-copy", {}, function() end, { input = ch, output = false }) end }
                if #out >= 80 then break end
            end
            done(out)
        end
        if S.emoji then return go() end
        with_dirs(function(d)
            run("cp", { "-n", d.conf .. "/assets/emoji.json", d.data .. "/emoji.json" }, function()
                local ok, data = pcall(sys.ask, "files.read", "emoji.json", "json")
                S.emoji = (ok and type(data) == "table") and data or {}
                go()
            end)
        end)
    end

    -- ── the clipboard (cliphist) ──
    -- `^clear` (or `^wipe`) puts a row first that empties the clipboard history, as the Desk's Clip tab's Clear does: the Desk's pins stay, pictures too.
    -- It takes a second Enter within a few seconds (the first one only arms it and says so), so a search for copied text that has "clear" in it never
    -- wipes anything by itself. The thumbnails of pictures that were in the history go with it (their ids start again after a wipe).
    -- (kept in `S`: this chunk is near Luau's limit of locals)
    S.clip_arm = 0
    S.wipe_row = function()
        local row
        row = { title = tr("Clear clipboard history"), sub = tr("pins in myPad stay  ·  Enter to clear"), glyph = "×",
            run = function()
                local now = os.time()
                if now - S.clip_arm > 4 then
                    S.clip_arm = now
                    row.title = tr("Press Enter again to clear")
                    row.sub = tr("every entry in the history goes; pins stay")
                    render(true)
                    return true
                end
                S.clip_arm = 0
                run("cliphist", { "wipe" }, function()
                    with_dirs(function(d) run("find", { d.cache .. "/clip", "-type", "f", "-name", "*.png", "-delete" }, function() end) end)
                    S.clip = {}
                end)
            end }
        return row
    end
    local function search_clip(q, done)
        local function go()
            q = q:lower()
            local out = {}
            local qt = q:gsub("^%s+", ""):gsub("%s+$", "")
            -- (the whole word: `cle` and `clea` put it first too, and two Enters while looking for something copied that begins so emptied the history)
            if qt == "clear" or qt == "clear history" or qt == "wipe" then out[1] = S.wipe_row() end
            for _, c in ipairs(S.clip) do
                if q == "" or c.text:lower():find(q, 1, true) then
                    out[#out + 1] = { title = c.text, sub = c.image and tr("image") or tr("text"), glyph = c.image and "▣" or "T",
                        pv = function(seq) preview_clip(c, seq) end,
                        del = function() clip_delete(c) end,
                        run = function()
                            if c.image then return run("vitreus-clipimg", { "copy", c.id }, function() end) end
                            clip_decode(c, function(o) run("wl-copy", {}, function() end, { input = o or "", output = false }) end)
                        end }
                    if #out >= 60 then break end
                end
            end
            done(out)
        end
        run("cliphist", { "list" }, function(o)
            S.clip = {}
            for line in (o or ""):gmatch("[^\n]+") do
                local id, txt = line:match("^(%d+)\t(.*)$")
                if id then
                    S.clip[#S.clip + 1] = { id = id, text = txt, image = txt:find("^%[%[ binary data") ~= nil }
                end
            end
            go()
        end)
    end

    -- ── files ──
    local function search_files(q, done)
        if #q < 2 then return done({}, tr("Type two letters to search your files")) end
        with_dirs(function(d)
            -- (the typed text as plain letters: a `*`, `?` or `[` in it was a pattern to `find`)
            local glob = q:gsub("[%*%?%[%]\\]", "\\%0")
            run("find", { d.home, "-maxdepth", "5", "(", "-name", ".*", "-prune", ")", "-o", "-iname", "*" .. glob .. "*", "-print" },
                function(o)
                    local out = {}
                    for path in (o or ""):gmatch("[^\n]+") do
                        local name = path:match("([^/]+)$") or path
                        local dir = (path:match("^(.*)/[^/]*$") or ""):gsub("^" .. d.home:gsub("%p", "%%%0"), "~")
                        out[#out + 1] = { title = name, sub = dir, glyph = "F",
                                          run = function() spawn("xdg-open " .. "'" .. path:gsub("'", "'\\''") .. "'") end,
                                          pv = function(seq) preview_file(path, tr("FILE"), seq) end }
                        if #out >= 2000 then break end
                    end
                    -- (sorted, then cut: cut at the first 60 `find` printed, the best short match deeper down was never seen)
                    table.sort(out, function(a, b) return #a.title < #b.title end)
                    for i = #out, 61, -1 do out[i] = nil end
                    done(out)
                end)
        end)
    end

    local function urlenc(s) return (tostring(s):gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end)) end
    -- ── units and percentages ──
    -- "5 km to mi", "20 c in f", "2 gb to mib", "15% of 80": worked out here, with nothing to install.
    local UNIT, TEMP = {}, { c = true, f = true, k = true }
    do
        local function add(dim, factor, names) for n in names:gmatch("%S+") do UNIT[n] = { dim = dim, f = factor } end end
        add("len", 1, "m meter meters metre metres"); add("len", 1000, "km kilometer kilometers kilometre kilometres")
        add("len", 0.01, "cm centimeter centimeters"); add("len", 0.001, "mm millimeter millimeters"); add("len", 1e-6, "um micron microns")
        add("len", 1609.344, "mi mile miles"); add("len", 0.9144, "yd yard yards"); add("len", 0.3048, "ft foot feet")
        add("len", 0.0254, "in inch inches"); add("len", 1852, "nmi")
        add("mass", 1, "kg kilogram kilograms kilo kilos"); add("mass", 0.001, "g gram grams"); add("mass", 1e-6, "mg milligram milligrams")
        add("mass", 0.45359237, "lb lbs pound pounds"); add("mass", 0.028349523, "oz ounce ounces"); add("mass", 1000, "t tonne tonnes")
        add("mass", 6.35029318, "st stone")
        add("vol", 1, "l liter liters litre litres"); add("vol", 0.001, "ml milliliter milliliters"); add("vol", 3.785411784, "gal gallon gallons")
        add("vol", 0.946352946, "qt quart quarts"); add("vol", 0.473176473, "pt pint pints"); add("vol", 0.2365882365, "cup cups")
        add("vol", 0.0295735296, "floz"); add("vol", 0.0147867648, "tbsp"); add("vol", 0.00492892159, "tsp")
        add("data", 1, "b byte bytes"); add("data", 0.125, "bit bits"); add("data", 1e3, "kb kilobyte kilobytes"); add("data", 1e6, "mb megabyte megabytes")
        add("data", 1e9, "gb gigabyte gigabytes"); add("data", 1e12, "tb terabyte terabytes"); add("data", 1024, "kib"); add("data", 1048576, "mib")
        add("data", 1073741824, "gib"); add("data", 1099511627776, "tib")
        add("time", 1, "s sec secs second seconds"); add("time", 0.001, "ms millisecond milliseconds"); add("time", 60, "min mins minute minutes")
        add("time", 3600, "h hr hrs hour hours"); add("time", 86400, "d day days"); add("time", 604800, "wk week weeks"); add("time", 31557600, "yr year years")
        add("speed", 1, "m/s mps"); add("speed", 0.277777778, "km/h kph kmh"); add("speed", 0.44704, "mph"); add("speed", 0.514444444, "kn knot knots")
        add("speed", 0.3048, "ft/s")
        add("area", 1, "m2 sqm"); add("area", 1e6, "km2"); add("area", 1e-4, "cm2"); add("area", 1e4, "ha hectare hectares")
        add("area", 4046.8564224, "acre acres"); add("area", 0.09290304, "ft2 sqft"); add("area", 0.00064516, "in2 sqin"); add("area", 2589988.11, "mi2 sqmi")
    end
    local function num_str(v)
        -- (a whole number as it is, and ten figures for the rest: six figures gave `1e+12` for a terabyte in bytes, and rounded 1234.567 to 1234.57)
        if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%.0f", v) end
        return (string.format("%.10g", v))
    end
    local function to_kelvin(v, u) if u == "c" then return v + 273.15 elseif u == "f" then return (v - 32) * 5 / 9 + 273.15 end return v end
    local function from_kelvin(v, u) if u == "c" then return v - 273.15 elseif u == "f" then return (v - 273.15) * 9 / 5 + 32 end return v end
    local function try_units(q)
        -- A comma is a decimal point when it is the only one and is not followed by exactly three digits ("2,5 km"); otherwise it groups
        -- thousands ("1,500 m") and goes; after a nought alone it can only be the point ("0,125 kg"). (It always went, and 2,5 km was read as 25.)
        local s = q:lower():gsub("°", "")
        s = s:gsub("(%d+),(%d+)", function(a, b) if #b == 3 and not a:match("^0+$") then return a .. b end return a .. "." .. b end)
        s = s:gsub(",", "")
        -- a percentage: "15% of 80"
        local p, of = s:match("^([%d%.]+)%s*%%%s*of%s+([%d%.]+)$")
        if not p then p, of = s:match("^([%d%.]+)%s*percent%s+of%s+([%d%.]+)$") end
        if p and tonumber(p) and tonumber(of) then
            local str = num_str(tonumber(p) * tonumber(of) / 100)
            return { title = "= " .. str, sub = require("logic/i18n")()("{p}% of {total} · Enter copies", { p = p, total = of }), glyph = "%",
                     run = function() run("wl-copy", {}, function() end, { input = str, output = false }) end }
        end
        local n, a, b = s:match("^(%-?[%d%.]+)%s*([%a/%d]+)%s+to%s+([%a/%d]+)$")
        if not n then n, a, b = s:match("^(%-?[%d%.]+)%s*([%a/%d]+)%s+in%s+([%a/%d]+)$") end
        if not n then n, a, b = s:match("^(%-?[%d%.]+)%s*([%a/%d]+)%s+as%s+([%a/%d]+)$") end
        if not n then return nil end
        local v = tonumber(n)
        if not v then return nil end
        local out
        if TEMP[a] and TEMP[b] then
            out = from_kelvin(to_kelvin(v, a), b)
        else
            local ua, ub = UNIT[a], UNIT[b]
            if not ua or not ub or ua.dim ~= ub.dim then return nil end
            out = v * ua.f / ub.f
        end
        local str = num_str(out)
        return { title = "= " .. str .. " " .. b, sub = require("logic/i18n")()("{value} {from} → {to} · Enter copies", { value = n, from = a, to = b }), glyph = "=",
                 run = function() run("wl-copy", {}, function() end, { input = str, output = false }) end }
    end

    -- ── the web ──
    -- `?` then what to look for, or `!bang` first: the bang says where (!yt, !gh, !w, !aw …); with none it is DuckDuckGo.
    local BANGS = {
        { "g", "Google", "https://www.google.com/search?q=%s" }, { "ddg", "DuckDuckGo", "https://duckduckgo.com/?q=%s" },
        { "yt", "YouTube", "https://www.youtube.com/results?search_query=%s" }, { "gh", "GitHub", "https://github.com/search?q=%s" },
        { "w", "Wikipedia", "https://en.wikipedia.org/w/index.php?search=%s" }, { "aw", "Arch Wiki", "https://wiki.archlinux.org/index.php?search=%s" },
        { "aur", "AUR", "https://aur.archlinux.org/packages?K=%s" }, { "pkg", "Arch packages", "https://archlinux.org/packages/?q=%s" },
        { "so", "Stack Overflow", "https://stackoverflow.com/search?q=%s" }, { "r", "Reddit", "https://www.reddit.com/search/?q=%s" },
        { "maps", "Maps", "https://www.openstreetmap.org/search?query=%s" }, { "imdb", "IMDb", "https://www.imdb.com/find/?q=%s" },
        { "npm", "npm", "https://www.npmjs.com/search?q=%s" }, { "crates", "crates.io", "https://crates.io/search?q=%s" },
        { "mdn", "MDN", "https://developer.mozilla.org/en-US/search?q=%s" }, { "amazon", "Amazon", "https://www.amazon.com/s?k=%s" },
        { "tr", "Translate", "https://translate.google.com/?sl=auto&tl=en&text=%s&op=translate" },
        { "img", "Images", "https://duckduckgo.com/?q=%s&iax=images&ia=images" }, { "wa", "Wolfram Alpha", "https://www.wolframalpha.com/input?i=%s" },
        { "hn", "Hacker News", "https://hn.algolia.com/?q=%s" }, { "sp", "Spotify", "https://open.spotify.com/search/%s" },
    }
    local BANG = {}
    for _, b in ipairs(BANGS) do BANG[b[1]] = b end
    BANG.wiki, BANG.youtube, BANG.google, BANG.github = BANG.w, BANG.yt, BANG.g, BANG.gh
    local function open_url(url) return function() spawn("xdg-open '" .. url:gsub("'", "'\\''") .. "'") end end
    local function search_web(raw, seq, done)
        local q = trim(raw)
        local bang, rest = q:match("^!(%S+)%s*(.*)$")
        local site = BANG[bang or "ddg"]
        if bang and not site then rest, site = q, BANG.ddg; bang = nil end       -- "!" and nothing known after it: a plain search
        rest = trim(rest or q)
        local out = {}
        if rest == "" then
            -- nothing to look for yet: the places one can ask
            for _, b in ipairs(BANGS) do
                out[#out + 1] = { title = "!" .. b[1] .. "  " .. b[2], sub = require("logic/i18n")()("Type !{bang} then what to look for", { bang = b[1] }), glyph = "!",
                                  run = function() text.lq = "!" .. b[1] .. " "; focus("lq"); return true end }
            end
            return done(out)
        end
        local looks_url = rest:match("^https?://%S+$") or (not rest:find("%s") and rest:match("^[%w%-]+%.[%a][%w%.%-/%?=&#_%%]*$"))
        if looks_url and not bang then
            local u = rest:match("^https?://") and rest or ("https://" .. rest)
            out[#out + 1] = { title = require("logic/i18n")()("Open {what}", { what = rest }), sub = u, glyph = "W", run = open_url(u) }
        end
        local u = string.format(site[3], urlenc(rest))
        out[#out + 1] = { title = require("logic/i18n")()("Search {site} for “{query}”", { site = site[2], query = rest }), sub = tr("Enter opens the results in the browser"), glyph = "?", run = open_url(u) }
        if not bang then
            for _, b in ipairs({ BANG.g, BANG.yt, BANG.w }) do
                out[#out + 1] = { title = require("logic/i18n")()("{site} for “{query}”", { site = b[2], query = rest }), sub = "!" .. b[1], glyph = "?", run = open_url(string.format(b[3], urlenc(rest))) }
            end
        end
        done(out)
        -- DuckDuckGo's instant answer (a definition, a calculation, a summary), if it has one: put first when it comes.
        after(350, function()
            if seq ~= S.seq then return end
            run("curl", { "-s", "-m", "4", "https://api.duckduckgo.com/?format=json&no_html=1&skip_disambig=1&q=" .. urlenc(rest) }, function(body, code)
                if seq ~= S.seq or code ~= 0 or not body then return end
                local ok, j = pcall(json.decode, body)
                if not ok or type(j) ~= "table" then return end
                local ans = (j.Answer and j.Answer ~= "") and j.Answer or ((j.AbstractText and j.AbstractText ~= "") and j.AbstractText or nil)
                if not ans then return end
                local url = (j.AbstractURL and j.AbstractURL ~= "") and j.AbstractURL or u
                local row = { title = (j.Heading and j.Heading ~= "" and j.Heading or tr("Answer")), sub = ans:sub(1, 160), desc = ans, glyph = "i", run = open_url(url) }
                table.insert(out, 1, row)
                done(out)
            end)
        end)
    end

    -- ── open windows ──
    -- Off Hyprland the windows come from the `window` service, which every compositor with wlr-foreign-toplevel gives (pleamar-wm, niri):
    -- `hyprctl clients` is Hyprland's, and there the search always said that no window matched.
    local WL = { list = {} }
    pcall(sys.watch, "window", function(w) WL.list = (type(w) == "table" and type(w.list) == "table") and w.list or {} end)
    local function window_rows(q, limit, fn)
        if not on_hyprland then
            local rows, ql = {}, q:lower()
            for _, w in ipairs(WL.list) do
                local class, title = tostring(w.class or ""), tostring(w.title or "")
                if (class ~= "" or title ~= "") and (ql == "" or (title .. " " .. class):lower():find(ql, 1, true)) and #rows < limit then
                    local cl, id = class:lower(), w.id
                    rows[#rows + 1] = { title = title ~= "" and title or class, sub = class, glyph = "W", icon = apps_by_class[cl] or cl,
                                        run = function() pcall(sys.call, "window.activate", id) end }
                end
            end
            return fn(rows)
        end
        run("hyprctl", { "clients" }, function(out, code)
            if code ~= 0 or not out then return fn({}) end
            local list = {}
            local ql = q:lower()
            for _, w in ipairs(parse_clients(out)) do
                local class, title = w.class or "", w.title or ""
                local ws = (w.workspace or ""):match("%((.-)%)") or (w.workspace or ""):match("^(-?%d+)") or ""
                if class ~= "" and (ql == "" or (title .. " " .. class .. " " .. ws):lower():find(ql, 1, true)) then
                    local cl = class:lower()
                    list[#list + 1] = { addr = w.addr, order = (w.focusHistoryID == "0") and -1 or (tonumber(w.focusHistoryID) or 99),
                        row = { title = title ~= "" and title or class, sub = require("logic/i18n")()("{class}  ·  workspace {n}", { class = class, n = ws }), glyph = "W", icon = apps_by_class[cl] or cl,
                                run = function() focus_window(w.addr) end } }
                end
            end
            table.sort(list, function(a, b) return a.order < b.order end)
            local rows = {}
            for i, e in ipairs(list) do if i > limit then break end rows[#rows + 1] = e.row end
            fn(rows)
        end)
    end

    -- ── snippets and quicklinks ──
    -- `snippets.json` in the shell's data folder (made with a few examples the first time): "snippets" are text to copy ({date}, {time}, {clipboard}, {uuid} are filled in),
    -- "links" are searches, each with a keyword: `$gh pleamar` opens its url with {query} replaced.
    local SN = { data = nil, path = nil }
    local SN_DEFAULT = {
        snippets = {
            { name = "Today's date", text = "{date}" },
            { name = "Time now", text = "{time}" },
            { name = "Date and time", text = "{date} {time}" },
            { name = "New UUID", text = "{uuid}" },
            { name = "Clipboard, as it is", text = "{clipboard}" },
        },
        links = {
            { name = "GitHub search", keyword = "gh", url = "https://github.com/search?q={query}" },
            { name = "YouTube search", keyword = "yt", url = "https://www.youtube.com/results?search_query={query}" },
            { name = "Arch Wiki", keyword = "aw", url = "https://wiki.archlinux.org/index.php?search={query}" },
        },
    }
    local function snippets_load(fn)
        if SN.data then return fn(SN.data) end
        with_dirs(function(d)
            SN.path = d.data .. "/snippets.json"
            local ok, saved = pcall(sys.ask, "files.read", "snippets.json", "json")
            if ok and type(saved) == "table" and (type(saved.snippets) == "table" or type(saved.links) == "table") then
                SN.data = { snippets = saved.snippets or {}, links = saved.links or {} }
            else
                -- The defaults are written only where there is no file. One that does not parse (a comma missing after editing it) is the
                -- person's snippets: it is left alone, and asked again next time, so mending it is enough.
                local there, is = pcall(sys.ask, "files.exists", "snippets.json")
                if there and is == false then
                    SN.data = SN_DEFAULT
                    pcall(sys.call, "files.write", "snippets.json", SN_DEFAULT)
                else
                    return fn(SN_DEFAULT)
                end
            end
            fn(SN.data)
        end)
    end
    local function expand(textv, fn)
        local function fill(clip, uuid)
            local out = textv:gsub("{date}", os.date("%Y-%m-%d")):gsub("{time}", os.date("%H:%M")):gsub("{datetime}", os.date("%Y-%m-%d %H:%M"))
            out = out:gsub("{clipboard}", function() return clip or "" end):gsub("{uuid}", function() return uuid or "" end)
            fn(out)
        end
        local function with_uuid(clip)
            if textv:find("{uuid}", 1, true) then
                run("cat", { "/proc/sys/kernel/random/uuid" }, function(u) fill(clip, (u or ""):gsub("%s+$", "")) end)
            else fill(clip, nil) end
        end
        if textv:find("{clipboard}", 1, true) then
            run("wl-paste", { "-n" }, function(c) with_uuid(c or "") end)
        else with_uuid(nil) end
    end
    local function search_snippets(q, done)
        snippets_load(function(data)
            local out = {}
            local kw, rest = q:match("^(%S+)%s+(.+)$")
            for _, l in ipairs(data.links or {}) do
                if kw and l.keyword and kw:lower() == l.keyword:lower() and l.url then
                    -- (the replacement as a function: in a replacement string `%20` is a capture, and every query with a space in it was an error)
                    out[#out + 1] = { title = (l.name or l.keyword) .. ": " .. rest, sub = tr("Enter opens it"), glyph = "$", run = open_url((l.url:gsub("{query}", function() return urlenc(rest) end))) }
                end
            end
            local ql = q:lower()
            for _, sn in ipairs(data.snippets or {}) do
                local name, body = sn.name or "", sn.text or ""
                if ql == "" or name:lower():find(ql, 1, true) or body:lower():find(ql, 1, true) then
                    out[#out + 1] = { title = name, sub = require("logic/i18n")()("{text}  ·  Enter copies", { text = (body:gsub("%s+", " ")):sub(1, 70) }), glyph = "$",
                                      run = function() expand(body, function(t) run("wl-copy", {}, function() end, { input = t, output = false }) end) end }
                end
            end
            for _, l in ipairs(data.links or {}) do
                if (not kw or not out[1]) and (ql == "" or (l.name or ""):lower():find(ql, 1, true) or (l.keyword or ""):lower():find(ql, 1, true)) then
                    out[#out + 1] = { title = (l.name or l.keyword or tr("Link")), sub = require("logic/i18n")()("${keyword} then what to look for", { keyword = l.keyword or "" }), glyph = "$",
                                      run = function() text.lq = "$" .. (l.keyword or "") .. " "; focus("lq"); return true end }
                end
            end
            out[#out + 1] = { title = tr("Edit snippets…"), sub = SN.path or "snippets.json", glyph = "+", run = function() if SN.path then SN.data = nil; spawn("xdg-open '" .. SN.path:gsub("'", "'\\''") .. "'") end end }
            done(out)
        end)
    end


    -- ── packages (Arch) ──
    -- `+` then a name: the repositories are searched with `pacman -Ss`, or with `paru` or `yay` when there is one, which looks in the AUR too. Enter installs the package in a terminal window of its own: it
    -- may ask for a password, or which of several to take, and the terminal is the progress. The exact name comes first, the official repositories before the AUR, then names that start with what was typed.
    local PK = { tool = nil }
    local function pk_tool(fn)
        if PK.tool then return fn(PK.tool) end
        run("which", { "paru" }, function(_, c1)
            if c1 == 0 then PK.tool = "paru"; return fn("paru") end
            run("which", { "yay" }, function(_, c2)
                if c2 == 0 then PK.tool = "yay"; return fn("yay") end
                run("which", { "pacman" }, function(_, c3)
                    PK.tool = c3 == 0 and "pacman" or "none"
                    fn(PK.tool)
                end)
            end)
        end)
    end
    local function pk_rank(rows, q)
        local needle = q:lower()
        local function group(r) return r.name:lower() == needle and 0 or (r.repo == "aur" and 2 or 1) end
        local function match(r)
            local n = r.name:lower()
            if n:sub(1, #needle) == needle then return 0 end
            if n:find(needle, 1, true) then return 1 end
            return r.desc:lower():find(needle, 1, true) and 2 or 3
        end
        for i, r in ipairs(rows) do r.i = i; r.g = group(r); r.m = match(r) end
        table.sort(rows, function(a, b)
            if a.g ~= b.g then return a.g < b.g end
            if a.m ~= b.m then return a.m < b.m end
            return a.i < b.i
        end)
    end
    local function pk_install(r)
        if r.installed then                                       -- already there: say so, as a notification, instead of doing nothing
            run("notify-send", { "-a", "Vitreus", require("logic/i18n")()("{package} is already installed", { package = r.name }) }, function() end)
            return
        end
        local inner = 'tool="$1"; pkg="$2"; if [ "$tool" = pacman ]; then sudo pacman -S -- "$pkg"; else "$tool" -S -- "$pkg"; fi; ec=$?; '
            .. 'if [ "$ec" -eq 0 ]; then notify-send -a Vitreus "$pkg installed"; else notify-send -a Vitreus "$pkg install failed (exit $ec)"; fi; '
            .. 'echo; printf "Press Enter to close… "; read _x; exit "$ec"'
        local args = "_ " .. PK.tool .. " " .. r.name
        -- (the desktop's own choice first, xdg-terminal-exec; and with no terminal at all it says so: the launcher closed and nothing happened)
        spawn('t=$(command -v xdg-terminal-exec kitty foot alacritty ghostty wezterm konsole gnome-terminal xterm | head -n1); '
            .. '[ -n "$t" ] || { notify-send -a Vitreus "No terminal to install in" "Install a terminal (kitty, foot, alacritty…) to install packages from here"; exit 1; }; '
            .. 'case "$t" in *xdg-terminal-exec|*kitty) "$t" sh -c \'' .. inner .. '\' ' .. args
            .. ' ;; *gnome-terminal) "$t" -- sh -c \'' .. inner .. '\' ' .. args
            .. ' ;; *) "$t" -e sh -c \'' .. inner .. '\' ' .. args .. ' ;; esac')
    end
    local function search_packages(q, seq, done)
        q = trim(q):gsub("^%-+", "")
        if q == "" then return done({}, tr("Type a package's name to search the repositories and the AUR")) end
        if #q < 2 then return done({}, tr("Keep typing…")) end
        text.lmsg = tr("Searching…")
        after(280, function()
            if seq ~= S.seq then return end
            pk_tool(function(tool)
                if seq ~= S.seq then return end
                if tool == "none" then return done({}, tr("pacman was not found: Packages is for Arch and its relatives")) end
                run(tool, { "--color=never", "-Ss", q }, function(out)   -- (in English, below: `[installed]` is a translated word)
                    if seq ~= S.seq then return end
                    local lines, rows = {}, {}
                    for l in (out or ""):gmatch("[^\n]+") do lines[#lines + 1] = l end
                    for i, l in ipairs(lines) do
                        local repo, name, ver = l:match("^([%w%-_.]+)/(%S+)%s+(%S+)")
                        if repo and name:match("^[%w@._+%-]+$") then
                            rows[#rows + 1] = { repo = repo, name = name, ver = ver, installed = l:lower():find("[installed", 1, true) ~= nil or l:lower():find("(installed", 1, true) ~= nil,   -- paru and pacman: [Installed]; yay: (Installed…)
                                                desc = (lines[i + 1] or ""):match("^%s+(.+)$") or "" }
                        end
                    end
                    pk_rank(rows, q)
                    local out_rows = {}
                    for i = 1, math.min(#rows, 40) do
                        local r = rows[i]
                        out_rows[i] = { title = r.name, sub = r.ver, desc = (r.installed and (tr("Installed") .. "  ·  ") or "") .. r.repo .. (r.desc ~= "" and ("  ·  " .. r.desc:sub(1, 90)) or ""),
                                        glyph = r.installed and "✓" or "+", run = function() return pk_install(r) end }
                    end
                    done(out_rows, tr("No package matches"))
                end, { env = { LC_ALL = "C" } })
            end)
        end)
    end

    -- ── what is typed → what is shown ──
    -- The kind of search shown in the header chip; a change of kind also tells the scene (`sr_n`: the Search icon turns a quarter).
    local shown_mode, mode_turns = nil, 0
    local function set_mode(label)
        if label ~= shown_mode then
            if shown_mode ~= nil then mode_turns = mode_turns + 1; fact.sr_n = mode_turns end
            shown_mode = label
        end
        text.lmode = label
    end
    local function search()
        local raw = lq()
        S.last = raw
        S.seq = S.seq + 1
        local seq = S.seq
        local first = raw:sub(1, 1)
        local mode = MODES[first] or "apps"
        local q = trim(MODES[first] and raw:sub(2) or raw)
        if first == "!" then q = trim(raw) end            -- a bang is part of what is said: "!yt lofi"
        S.mode = mode
        fact.lcalc = (mode == "calc")
        local function done(list, msg) if seq == S.seq then show(list, msg) end end
        if mode == "apps" then
            local c = try_units(q) or try_calc(q)
            local list = search_apps(q)
            -- the tour, found among the apps too (the other commands only after ">"): "tou", "tour", "welcome"
            do
                local ql = q:lower()
                if #ql >= 3 and (("tour"):sub(1, #ql) == ql or ("welcome tour"):sub(1, #ql) == ql) then
                    list[#list + 1] = { title = "Tour", sub = tr("a look round Vitreus"), glyph = ">", run = function() tour_fx.open() end }
                end
            end
            if c then table.insert(list, 1, c); mode = "calc" end
            set_mode(tr(LABEL[mode]))
            fact.lp_on = false
            done(list)
            -- open windows that match, a few, after the apps (they come from Hyprland a moment later)
            if #q >= 2 and not c then
                window_rows(q, 3, function(rows)
                    if seq ~= S.seq or #rows == 0 then return end
                    local all = {}
                    for _, r in ipairs(list) do all[#all + 1] = r end
                    for _, r in ipairs(rows) do all[#all + 1] = r end
                    show(all)
                end)
            end
            return
        end
        set_mode(tr(LABEL[mode]))
        fact.lp_on = (mode == "files" or mode == "clipboard" or mode == "wallpapers")
        if mode == "calc" then
            local c = try_units(q) or try_calc(q)
            -- the keypad's display: the sum as typed (with the signs a calculator shows), and its answer when there is one
            local res = c and (c.title or ""):gsub("^=%s*", "") or ""
            S.calc_val = c and (c.title or ""):match("^=%s*([%-%d%.eE%+]+)$") or nil     -- a plain number, to go on from with =
            text.lc_expr = (q == "" and "0" or q:gsub("%*", "×"):gsub("/", "÷"):gsub("%-", "−"))
            text.lc_res = res
            fact.lc_has = res ~= ""
            done(c and { c } or {}, tr("Type a sum, a conversion (5 km to mi, 20 c to f) or a percentage (15% of 80)"))
        elseif mode == "web" then search_web(q, seq, done)
        elseif mode == "windows" then window_rows(q, 30, function(rows) done(rows, tr("No open window matches")) end)
        elseif mode == "snippets" then search_snippets(q, done)
        elseif mode == "packages" then search_packages(q, seq, done)
        elseif mode == "commands" then done(search_commands(q))
        elseif mode == "wallpapers" then done(search_wallpapers(q))
        elseif mode == "emoji" then search_emoji(q, done)
        elseif mode == "clipboard" then search_clip(q, done)
        elseif mode == "files" then
            text.lmsg = tr("Searching…")
            after(220, function()
                if seq == S.seq then search_files(q, done) end
            end)
        end
    end

    -- What is typed is looked at every 90 ms, but only while the launcher is open: the timer starts when it opens or something is typed in it, and
    -- ends itself once it has shut (one that turned for ever woke the logic eleven times a second all day).
    local function watch_query()
        if S.poll then return end
        S.poll = every(90, function()
            if cur_panel ~= "launch" then cancel(S.poll); S.poll = nil; return end
            if lq() ~= S.last then search() end
        end)
    end
    on("text:lq", watch_query)

    on("launch_open", function()
        watch_query()
        text.lq = ""
        S.last = nil
        S.sel = 1
        search()
    end)
    on("launch_move", function(d)
        local n = #S.res
        if n == 0 then return end
        S.sel = S.sel + math.floor(d + 0.5)
        if S.sel < 1 then S.sel = n elseif S.sel > n then S.sel = 1 end
        render()
    end)
    -- The wheel: the window moves a row a notch (a touchpad's fractions add up), and the chosen one is carried along
    -- when it would fall out of view.
    local wheel_left = 0
    on("launch_scroll", function(d)
        local n = #S.res
        if n <= ROWS then return end
        wheel_left = wheel_left + d
        local steps = wheel_left >= 0 and math.floor(wheel_left) or math.ceil(wheel_left)
        if steps == 0 then return end
        wheel_left = wheel_left - steps
        S.start = math.max(1, math.min(S.start + steps, n - ROWS + 1))
        S.sel = math.max(S.start, math.min(S.sel, S.start + ROWS - 1))
        render(true)
    end)
    local function run_result(r)
        if not r or not r.run then return end
        if not r.run() then close() end
    end
    -- Remove a row that can be removed (the clipboard's): it goes from the list at once, and the chosen place stays where it was, so
    -- that Shift + Delete can be pressed again for the next one.
    local function remove_result(r)
        if not r or not r.del then return end
        r.del()
        for i, x in ipairs(S.res) do
            if x == r then table.remove(S.res, i) break end
        end
        if #S.res == 0 then text.lmsg = tr("Nothing in the clipboard history") end
        S.prev = nil
        render(true)
    end
    on("launch_del", function(i) remove_result(S.res[S.start + math.floor(i + 0.5)]) end)
    on("launch_delsel", function() remove_result(S.res[S.sel]) end)
    on("launch_pick", function(i) run_result(S.res[S.start + math.floor(i + 0.5)]) end)
    on("launch_run", function() run_result(S.res[S.sel]) end)
    on("launch_ctx", function(i)
        local r = S.res[S.start + math.floor(i + 0.5)]
        if r and r.app and cdk_toggle(r.app) ~= nil then render(true) end
    end)
    -- The calculator's keypad: a key types into the field, as the keyboard does. C clears, ⌫ takes the last character back, and = puts the answer
    -- in place of the sum (when it is a plain number), to go on from it. The field is searched again at once, not at the next look (`watch_query`).
    local KEYS = { "C", "(", ")", "/", "7", "8", "9", "*", "4", "5", "6", "-", "1", "2", "3", "+", "0", ".", "DEL", "=" }
    on("launch_key", function(i)
        local k = KEYS[math.floor(i + 0.5) + 1]
        if not k then return end
        local cur = lq()
        if cur:sub(1, 1) ~= "=" then cur = "=" end
        if k == "C" then cur = "="
        elseif k == "DEL" then if #cur > 1 then cur = cur:sub(1, -2) end
        elseif k == "=" then if S.calc_val then cur = "=" .. S.calc_val end
        else cur = cur .. k end
        text.lq = cur
        focus("lq")
        search()
    end)
    on("launch_hint", function(i)
        text.lq = ({ "#", ">", ":", "^", "~", "@", "?", "$", "=", "+" })[math.floor(i + 0.5) + 1] or ""
        focus("lq")
    end)
end)()

-- ── The mixer under the volume slider ─────────────────────────────────────────────────────────────────────────
-- Right-click the volume plate in Controls: one slider for each app that is playing sound.
-- pleamar's audio service has no per-app streams, so these are `pactl` sink inputs: listed while the mixer is
-- open (once a second), set with `set-sink-input-volume`, silenced with `set-sink-input-mute`.
;(function()
    local M = { ids = {}, rows = {}, open = false, busy_until = 0, pending = nil, waiting = false }

    local function now_ms() return math.floor(os.clock() * 1000) end

    local function show()
        model.mixer = M.rows
    end

    -- A row's icon: the one the app names, else its .desktop entry's (Zen only sends its binary, `zen-bin`, which is no icon:
    -- by its name it is found as zen-browser); the EQ's own sink has no app at all, so it gets the add-on's icon.
    local eq_icon = ""
    with_dirs(function(d) eq_icon = d.conf .. "/addons/eq/icon.svg" end)
    function M.icon(p, name)
        if p["node.name"] == "vitreus_eq_out" then return eq_icon end
        local own = p["application.icon_name"]
        if own and own ~= "" then return own end
        local hit = NI.app_icon({ app = name, desktop = p["pipewire.access.portal.app_id"] or p["application.id"] }, true)
        if hit == "" and p["application.process.binary"] then hit = NI.app_icon({ app = p["application.process.binary"] }, true) end
        return hit ~= "" and hit or (p["application.process.binary"] or name)
    end

    local function refresh()
        if M.pending or now_ms() < M.busy_until then return end
        run("pactl", { "-f", "json", "list", "sink-inputs" }, function(out, code)
            if code ~= 0 or M.pending or now_ms() < M.busy_until then return end
            local ok, list = pcall(json.decode, out or "[]")
            if not ok or type(list) ~= "table" then return end
            local ids, rows = {}, {}
            for _, s in ipairs(list) do
                local p = s.properties or {}
                local name = p["application.name"] or p["media.name"] or "Unknown"
                -- (not the shell's own sounds: a panel's click or a notification's chime is a `pw-play` that lasts a moment, and its row came and went each time)
                local own_sound = name == "pw-play" or p["application.process.binary"] == "pw-play" or p["node.name"] == "pw-play"
                if #rows < 6 and not own_sound and not (name == "quickshell" and not p["application.name"]) then
                    local vol = s.volume and (s.volume["front-left"] or s.volume["mono"] or select(2, next(s.volume)))
                    local pct = vol and tonumber((tostring(vol.value_percent or "0")):match("(%d+)")) or 0
                    ids[#ids + 1] = s.index
                    rows[#rows + 1] = {
                        name = name, pct = pct, muted = s.mute == true, corked = s.corked == true,
                        icon = M.icon(p, name),
                    }
                end
            end
            M.ids, M.rows = ids, rows
            show()
        end)
    end

    on("fact:vm_open", function(v)
        M.open = (v == true or v == 1)
        if M.open then refresh() end
    end)
    -- Listed while Controls is open, open mixer or not: the dots only show when there is an app to turn down.
    every(1000, function() if M.open or cur_panel == "controls" or (fact.panel == "calendar" and fact.dash_tab == "dtab_med") then refresh() end end)

    -- The slider is sent a moment after the last movement, and the row shows the new number at once.
    local function flush()
        M.waiting = false
        local pend = M.pending
        M.pending = nil
        if not pend then return end
        run("pactl", { "set-sink-input-volume", tostring(pend.id), pend.pct .. "%" }, function() end)
        M.busy_until = now_ms() + 700
    end
    on("mix_set", function(v)
        local row = math.floor(v / 4)
        local ratio = math.max(0, math.min(1, v - row * 4))
        local id = M.ids[row + 1]
        if not id then return end
        local pct = math.floor(ratio * 100 + 0.5)
        M.rows[row + 1].pct = pct
        show()
        M.pending = { id = id, pct = pct }
        M.busy_until = now_ms() + 700
        if not M.waiting then M.waiting = true; after(60, flush) end
    end)
    on("mix_mute", function(row)
        row = math.floor(row + 0.5)
        local id, r = M.ids[row + 1], M.rows[row + 1]
        if not id then return end
        r.muted = not r.muted
        show()
        M.busy_until = now_ms() + 700
        run("pactl", { "set-sink-input-mute", tostring(id), r.muted and "1" or "0" }, function() end)
    end)
end)()

-- bar monitors: see logic/bar_monitors.luau
require("logic/bar_monitors")(with_dirs)

-- Settings > Theme > Zen Browser: see logic/zen.luau
require("logic/zen")(with_dirs)

-- which graphics card draws the shell (Settings > Display): see logic/gpu.luau
require("logic/gpu")(with_dirs)

-- the languages pictures are read in (Settings > Display): see logic/ocr.luau
require("logic/ocr")()

-- panels from a key, on the focused monitor: see logic/panel_monitor.luau
snd_hook = {}   -- filled by the panel sound below (the key bind sets desk_open from the logic, which fires no fact handler)
here_toggle = require("logic/panel_monitor")()   -- a global: the wallpaper picker's toggle (further down) opens it on the focused monitor too
-- The dashboard too: the shared fact alone opened it on every screen.
on("dash_toggle", function()
    here_toggle(function() return fact.dash_open == true end, function(v) fact.dash_open = v end)
end)

-- bar position: see logic/bar_position.luau
require("logic/bar_position")()
-- the desktop-click zone of the window manager leaves holes where the desktop widgets are: see logic/desk_holes.luau
require("logic/desk_holes")()

-- bar size: see logic/bar_size.luau
require("logic/bar_size")()
-- the Island moving to the music (Settings > Bar): see logic/bar_beat.luau
require("logic/bar_beat")()
-- Soft edges on the bar's glass (Settings > Bar): see logic/glass_soft.luau
require("logic/glass_soft")()
-- the bulge under the pointer (Settings > Bar): see logic/bar_bulge.luau
require("logic/bar_bulge")()

-- bar layout: see logic/bar_layout.luau
require("logic/bar_layout")()
-- the language is the session's (the engine starts in it); this runs the modules' writers again if `locale` is changed by hand: see logic/language.luau
require("logic/language")()
-- the bar's clock, 12 or 24 hours (Settings > Bar): see logic/bar_clock.luau
require("logic/bar_clock")()
-- key hints on SUPER + F, off until switched on (Settings > Bar): see logic/key_hints.luau
require("logic/key_hints")()
-- how the shell's pencil is drawn (Settings > Style): see logic/pencil_style.luau
require("logic/pencil_style")()
-- Settings > Network, the connection in use and its address (the two cards over the VPN's): see logic/network.luau
require("logic/network")()
require("logic/vpn_split")()   -- Settings > Network > Skip the VPN: sites and apps that go around it
-- the workspace marks' look and options (Settings > Bar > Workspaces), and the Apps look's icons: see logic/ws_marks.luau
require("logic/ws_marks")({
    icon_for = function(class) return apps_by_class[class] or class end,
    clients = function(done)
        run("hyprctl", { "clients" }, function(out, code)
            if code ~= 0 or not out then return done(nil) end
            done(parse_clients(out))
        end)
    end,
    where = function()
        if on_hyprland then return "hypr" elseif on_niri then return "niri" elseif fact.wm_pwm then return "wm" end
        return nil
    end,
    umbriel = function() return on_umb end,
    hooks = ws_marks_hooks,
    refresh_icons = function() end,
})

-- updates: see logic/updates.luau
require("logic/updates")(key, with_dirs)

-- tray: see logic/tray.luau
require("logic/tray")(set_panel)

-- nightmode: see logic/nightmode.luau
require("logic/nightmode")(with_dirs)
-- wallhaven (Settings > Wallpaper): see logic/wallhaven.luau
require("logic/wallhaven")(with_dirs, function() wp_load() end, function(f) wp_apply(f) end, function() wp_refresh() end)
-- idle and sleep: see logic/idle.luau
require("logic/idle")(with_dirs)
-- the login screen (Settings > Greeter): see logic/greeter.luau
require("logic/greeter")(
    function(dir) FACE.vid = true; FACE.load(dir or FACE.home()) end,      -- its browser: the folder browser's listing, with videos
    function(i) return FACE.ent[(tonumber(i) or 0) + 1] end,
    function() return FACE.home() end)
-- game mode: see logic/gamemode.luau
require("logic/gamemode")()

-- the audio visualiser (the bottom edge rising into the music): see logic/visualizer.luau
require("logic/visualizer")()

-- add-ons people write (Settings > Add-ons): see logic/addons.luau. It hands back what others need of it: their desktop widgets, which
-- Settings > Theme > Pin widgets keeps with the shell's own (the desktop widgets that come with a theme): see logic/theme_widgets.luau
do
    local addons = require("logic/addons")()
    require("logic/theme_widgets")({
        theme = function() if not vtheme.loaded then return nil end local t = vtheme.current(); return t.id, t.name end,
        start = function(dir) exec_on_desktop('vitreus-keep "${XDG_CONFIG_HOME:-$HOME/.config}/pleamar/shells/vitreus/' .. dir .. '/' .. dir .. '.plm"') end,
        addons = addons.widgets,
    })
end

-- the wallpaper hook for the add-on that frames wallpapers: see logic/wallpaper_hook.luau
require("logic/wallpaper_hook")(wp_apply, function() return wp_cur end)
lyr_pos = require("logic/lyrics")()     -- side B's lyrics (a global: this chunk is at Luau's limit of locals)
-- (a workspace's own wallpaper comes in by the chosen transition, Settings > Wallpaper > Transition, from the middle of each screen)
wsw_note = require("logic/ws_wallpaper")(function(f, how) wp_apply(f, how, nil, { x = 0, y = 0, cen = true }) end, function() return wp_cur end)     -- (a global: this chunk is at Luau's limit of locals)

-- Settings > Theme > Pin wallpaper (a wallpaper that comes with a theme): see logic/theme_wallpaper.luau
require("logic/theme_wallpaper")({
    apply = function(f) wp_apply(f) end,
    cur = function() return wp_cur end,
    files = function() return wp_files end,
    crop = function(fs, done) if wp_cache then wp_crop(fs, "t", 260, 146, done) else done() end end,
    thumb = function(f) local t = wp_cache and crop_path(f, "t"); return (t and wp_made[t] == true) and t or (wpv.is(f) and "" or f) end,
    theme = function() if not vtheme.loaded then return nil end local t = vtheme.current(); return t.id, t.name end,
})

-- how big a notification is (Settings > Notifications): see logic/notif_size.luau
require("logic/notif_size")()
-- Settings > Notifications > Mail: the accounts vitreus-mail watches, and adding one without a terminal: see logic/mail.luau
require("logic/mail")(with_dirs)

-- Settings > Keybinds.
require("logic/keybinds")()

-- The wallpaper picker (SUPER + B): every wallpaper as a glass hexagon in a tray under the bar. This is the logic side: one
-- reading of each wallpaper (bin/vitreus-wallscan's, or an ImageMagick pass without it) makes its hexagon picture (already cut to the shape) and reads its
-- colours (the same 32-colour histogram the colour filter uses), the wallpapers are ordered by hue (greys last, by
-- brightness) so the tray reads as a colour ramp, and what was learned is kept in the data folder so this happens
-- once. How big the hexagons are, and where each one goes, is worked out by the scene from how many there are (see
-- the end of vitreus.plm).
;(function()
    local RULE = 10                                     -- which version made the file: an older one is made again (the two before only have their colours read again: `recolour`)
    local TW, TH = 120, 139                              -- the hexagon picture, in pixels (a pointy-top hexagon is 0.866 as wide as tall)
    local PAD = 2                                        -- the transparent margin round it (the file is TW + 2 PAD by TH + 2 PAD: see vitreus.plm)
    local HERO = 260                                     -- the square picture the hexagon is cut from
    local MAX = 200                                      -- what the model holds
    local G = { data = {}, dir = nil, busy = 0, queue = {}, started = false, laid = false, total = 0, have = {} }
    local atan2 = math.atan2 or math.atan

    local function name_of(f) return f:match("([^/]+)$") or f end
    local function stem(f) return (wpr.rel(f):gsub("%.%w+$", "")) end
    local key_of = wpr.key
    local show_bar                                       -- the bar's own, further down
    local cards_relist = function() end                  -- the cards', further down: the list under them changed (a filter, the order, a picture gone)
    wpl.bright = function(f) local d = G.data[f]; return d and d.v end      -- how bright a wallpaper is, 0 to 1 (the slideshow's "Darker at night")

    local function hsv(r, g, b)                          -- 0..255 in; hue 0..360, saturation and value 0..1
        r, g, b = r / 255, g / 255, b / 255
        local mx, mn = math.max(r, g, b), math.min(r, g, b)
        local d = mx - mn
        local h = 0
        if d > 0 then
            if mx == r then h = ((g - b) / d) % 6 elseif mx == g then h = (b - r) / d + 2 else h = (r - g) / d + 4 end
            h = h * 60
        end
        return h, mx == 0 and 0 or d / mx, mx
    end
    local function seed_hue(f)                            -- a grey has no hue: any steady angle will do
        local h = 5381
        for i = 1, #f do h = (h * 33 + f:byte(i)) % 360007 end
        return h % 360
    end

    -- What a 32-colour histogram says of a wallpaper: its hue, its saturation and its brightness. The hue is the DOMINANT one, not an average of all of them: a snowy
    -- blue village with orange roofs has two opposite hues, and their average cancels out to an angle that is in neither (it came out pink). Each colour counts by its
    -- area, its saturation and its brightness (so a big pale-blue sky outweighs a few orange roofs, and a bright neon sign outweighs the dark it hangs in); the hue is the
    -- middle of the 60-degree stretch of the wheel that holds the most, as the mean of what lies in it.
    local function colours_of(f, res)
        local total, sat_sum, val_sum = 0, 0, 0
        local entries = {}
        for count, r, g, b in res:gmatch("(%d+):%s*%(%s*([%d%.]+)%s*,%s*([%d%.]+)%s*,%s*([%d%.]+)") do
            local n = tonumber(count)
            local h, sa, v = hsv(tonumber(r), tonumber(g), tonumber(b))
            total = total + n
            val_sum = val_sum + n * v
            if v > 0.12 then sat_sum = sat_sum + n * sa end
            entries[#entries + 1] = { h = h, w = n * sa * math.max(v, 0.1) }
        end
        if total <= 0 then return nil end
        local best, most = 0, -1
        for c = 0, 350, 10 do
            local sum = 0
            for _, e in ipairs(entries) do
                if math.abs((e.h - c + 180) % 360 - 180) <= 30 then sum = sum + e.w end
            end
            if sum > most then best, most = c, sum end
        end
        local x, y, wsum = 0, 0, 0
        for _, e in ipairs(entries) do
            if math.abs((e.h - best + 180) % 360 - 180) <= 30 then
                x = x + e.w * math.cos(math.rad(e.h))
                y = y + e.w * math.sin(math.rad(e.h))
                wsum = wsum + e.w
            end
        end
        local hue = (wsum > 1e-6 and (x * x + y * y) > 1e-9) and (math.deg(atan2(y, x)) % 360) or seed_hue(f)
        return { h = hue, s = sat_sum / total, v = val_sum / total }
    end

    local function hex_of(f) return G.dir .. "/" .. key_of(f) .. ".hex.png" end

    -- One wallpaper: its square picture and its colours (one ImageMagick pass), then its hexagon: that picture cut to the
    -- shape, with a little gloss on it. One small picture per wallpaper, already the right shape, keeps the atlas (one
    -- texture for every image and letter on screen) from filling up.
    -- bin/vitreus-wallscan is asked first (logic/wallscan.luau): the same hexagon and the same histogram from one program that reads them all,
    -- a JPEG shrunk while it is decoded, and the whole picture's histogram with them, which is its colour tags (`wph.tag_from`). Where it cannot,
    -- ImageMagick as before.
    local function analyse(f, done)
      wpv.src(f, function(src)
        if not src then done() return end
       wsc.scan(src, { path = hex_of(f), w = TW, h = TH, pad = PAD }, function(sq, whole)
        local d = sq and colours_of(f, sq)
        if d then
            G.data[f] = d
            if whole and wp_tags[f] == nil then wph.tag_from(f, whole); wph.tags_new = true end
            done()
            return
        end
        local hw = TW / 2
        local poly = string.format("polygon %g,0 %d,%g %d,%g %g,%d 0,%g 0,%g", hw, TW, TH * 0.25, TW, TH * 0.75, hw, TH, TH * 0.75, TH * 0.25)
        -- One pass, one thread: the picture is read once (shrunk while it is decoded, `jpeg:size`), cut to the hexagon and written,
        -- and the same square picture gives the colour histogram. This was two programs per wallpaper, the first reading the whole
        -- picture with every core, and the second reading back the square picture it had written.
        run("magick", { "-limit", "thread", "1", "-define", "jpeg:size=" .. (HERO * 2) .. "x" .. (HERO * 2), src .. "[0]",
                        "-thumbnail", HERO .. "x" .. HERO .. "^", "-gravity", "center", "-extent", HERO .. "x" .. HERO,
                        "(", "+clone", "-resize", TW .. "x" .. TH .. "^", "-extent", TW .. "x" .. TH, "-alpha", "set",
                             "(", "-size", TW .. "x" .. TH, "xc:none", "-fill", "white", "-draw", poly, ")",
                             "-compose", "DstIn", "-composite",
                             -- two transparent pixels all round: the picture's own edge is never a hexagon's, so it never shows as a hairline
                             -- (back to Over first: `-extent` and `-border` composite with the DstIn still set above, and erase the picture)
                             "-compose", "Over", "-background", "none", "-gravity", "center", "-extent", (TW + 2 * PAD) .. "x" .. (TH + 2 * PAD),
                             "-write", "PNG32:" .. hex_of(f), "+delete", ")",
                        "-thumbnail", "100x100", "-colors", "32", "-format", "%c", "histogram:info:" },
            function(res, code)
                if code == 0 and res then
                    local d = colours_of(f, res)
                    if d then G.data[f] = d end
                end
                done()
            end)
       end)
      end)
    end

    local function save()
        local out = { rule = RULE }
        for f, d in pairs(G.data) do out[f] = { h = d.h, s = d.s, v = d.v } end
        pcall(sys.call, "files.write", "wallpaper-picker.json", out)
    end

    -- The tray's order: the colourful ones round the colour wheel, then the greys from dark to light; or the library bar's (newest, last used, most or least
    -- colourful, largest). Only what the bar leaves (kind, shape, favourites, folder) and, while words are in the cards' field, the ones whose name holds them:
    -- words that none of them holds narrow nothing (`G.q_none`: they are for Wallhaven).
    local function ordered()
        local function pass(words)
            local out = {}
            for _, f in ipairs(wp_files) do
                if G.data[f] and G.have[key_of(f)] and wpl.keep(f, wpr.rel(f), wpv.is(f) and true or false, words) then out[#out + 1] = f end
            end
            return out
        end
        local files = pass(true)
        G.q_none = false
        if #files == 0 and wpl.has_q() then files = pass(false); G.q_none = true end
        if wpl.view().sort ~= 0 then return wpl.order(files, function(f) return G.data[f] end) end
        local function key(f)
            local d = G.data[f]
            if d.s < 0.12 then return 1000 + d.v * 100 end
            return d.h
        end
        table.sort(files, function(a, b)
            local ka, kb = key(a), key(b)
            if ka ~= kb then return ka < kb end
            return a < b
        end)
        return files
    end

    local function set_name(i)
        local f = G.files and G.files[i + 1]
        if not f then return end
        fact.wp_picker_hero_cur = f == wp_cur         -- (the name and its description are written by `describe`, below)
    end
    on("fact:wp_picker_hot", function(v) if type(v) == "number" and v >= 0 then set_name(math.floor(v + 0.5)) end end)

    -- The hexagons hold `MAX`: `G.all` is the whole list (the cards go through all of it), `G.files` the `MAX` of it the hexagons show (`G.page`).
    local function build()
        -- the folders the bar's menu offers, first: one that was chosen and is gone is let go before the list is narrowed by it
        local rels = {}
        for _, f in ipairs(wp_files) do rels[#rels + 1] = wpr.rel(f) end
        G.dirs = wpl.dirs(rels)
        local menu, at = { { name = tr("All folders") } }, 0
        for i, d in ipairs(G.dirs) do
            menu[i + 1] = { name = d == "." and tr("Wallpaper folder") or d }
            if d == wpl.view().dir then at = i end
        end
        model.wpl_dirs = #G.dirs > 0 and menu or {}
        fact.wpl_dir = at
        text.wpl_dirname = menu[at + 1].name
        local rows = {}
        local all = ordered()
        G.all = all
        local pages = math.max(1, math.ceil(#all / MAX))
        G.page = math.max(0, math.min(pages - 1, G.page or 0))
        local files = {}
        for i = 1, MAX do files[i] = all[G.page * MAX + i] end
        fact.wpl_pages = pages
        text.wpl_pagetext = pages > 1 and require("logic/i18n")()("{from}–{to} of {total}", { from = G.page * MAX + 1, to = G.page * MAX + #files, total = #all }) or ""
        if G.laid then text.wp_picker_status = (#all == 0 and #wp_files > 0) and tr("No wallpaper matches these filters") or "" end
        for i, f in ipairs(files) do
            local d = G.data[f]
            local dim = false
            if wp_filter then
                dim = true
                for _, tag in ipairs(wp_tags[f] or {}) do if tag == wp_filter then dim = false; break end end
            end
            rows[i] = { img = hex_of(f), hue = d.h, cur = f == wp_cur, dim = dim, name = stem(f) }
        end
        G.files = files
        model.wp_picker = rows
    end

    -- Only a wallpaper's colours, again (its hexagon is already made): after the way the hue is worked out changed (the file's rule before this one), two at a time in the
    -- background, and the tray is laid out once more when they are done.
    local function recolour(f, done)
        wpv.src(f, function(src)
            if not src then done() return end
            wsc.scan(src, nil, function(sq)
                local d = sq and colours_of(f, sq)
                if d then G.data[f] = d; done() return end
                run("magick", { "-limit", "thread", "1", "-define", "jpeg:size=200x200", src .. "[0]", "-thumbnail", "100x100^", "-gravity", "center", "-extent", "100x100",
                                "-colors", "32", "-format", "%c", "histogram:info:" }, function(res, code)
                    if code == 0 and res then
                        local d = colours_of(f, res)
                        if d then G.data[f] = d end
                    end
                    done()
                end)
            end)
        end)
    end
    local function recolour_all()
        if not G.redo then return end
        G.redo = false
        local todo = {}
        for _, f in ipairs(wp_files) do if G.data[f] and G.have[key_of(f)] then todo[#todo + 1] = f end end
        local at, busy = 1, 0
        local function step()
            while at <= #todo and busy < wsc.wide(2) do
                local f = todo[at]
                at = at + 1
                busy = busy + 1
                recolour(f, function()
                    busy = busy - 1
                    if at > #todo and busy == 0 then save(); build() else step() end
                end)
            end
        end
        step()
    end

    -- Each file's date and size, for the bar's Newest and Largest and its Wide and Tall: read once, in the background, after the tray is laid out; what was learned
    -- lays it out again when the order or the filter in use needs it.
    function G.scan()
        wpl.scan(wp_files, function(f) return wpv.is(f) and true or false end, function()
            local v = wpl.view()
            if v.sort ~= 1 and v.sort ~= 5 and v.shape == 0 then return end
            wp_rebuild_view()
            wp_refresh()
            if G.laid then build() end
            cards_relist()
        end)
    end
    local function finish()
        save()
        G.laid = true
        build()
        recolour_all()
        cards_relist()
        G.scan()
        wph.tags_go()                                    -- the colour tags of what this did not read (and the ones it did are kept)
    end

    local function pump()
        while #G.queue > 0 and G.busy < wsc.wide(3) do
            local f = table.remove(G.queue)
            G.busy = G.busy + 1
            analyse(f, function()
                G.busy = G.busy - 1
                G.have[key_of(f)] = G.data[f] ~= nil
                text.wp_picker_status = require("logic/i18n")()("Reading your wallpapers…  {n} of {total}", { n = G.total - #G.queue - G.busy, total = G.total })
                if G.busy == 0 and #G.queue == 0 then text.wp_picker_status = ""; finish() else pump() end
            end)
        end
    end

    -- Start once the wallpaper folder has been read: what is already known is used at once, the rest is made.
    local function start()
        -- Built already: the folder was listed again (a Wallhaven download, a picture dropped in, another folder chosen). What is new is made and
        -- the tray laid out again. (It returned here, and a new wallpaper had no hexagon until the shell restarted.)
        if G.started then
            if not (G.dir and G.laid) or G.busy > 0 or #G.queue > 0 then return end
            local missing = 0
            for _, f in ipairs(wp_files) do
                if not (G.data[f] and G.have[key_of(f)]) then G.data[f] = nil; G.queue[#G.queue + 1] = f; missing = missing + 1 end
            end
            if missing == 0 then build(); cards_relist(); G.scan(); wph.tags_go(); return end
            G.total = missing
            text.wp_picker_status = require("logic/i18n")()("Reading your wallpapers…  0 of {total}", { total = missing })
            return pump()
        end
        if #wp_files == 0 then wph.tags_go() return end
        G.started = true
        with_dirs(function(d)
            G.dir = d.cache .. "/wp_picker"
            run("mkdir", { "-p", G.dir }, function()
                -- the earlier versions' pictures are not used any more
                run("find", { G.dir, "-maxdepth", "1", "(", "-name", "*.bead.png", "-o", "-name", "*.jpg", ")", "-delete" }, function() end)
                run("find", { G.dir, "-maxdepth", "1", "-name", "*.hex.png", "-printf", "%f\n" }, function(out)
                    for line in (out or ""):gmatch("[^\n]+") do G.have[line:gsub("%.hex%.png$", "")] = true end
                    local ok, saved = pcall(sys.ask, "files.read", "wallpaper-picker.json", "json")
                    if ok and type(saved) == "table" and (type(saved.rule) == "number" and saved.rule >= RULE - 2 and saved.rule <= RULE) then
                        for f, e in pairs(saved) do
                            if type(e) == "table" and e.h then G.data[f] = e end
                        end
                        G.redo = saved.rule ~= RULE
                    end
                    local missing = 0
                    for _, f in ipairs(wp_files) do
                        if not (G.data[f] and G.have[key_of(f)]) then
                            G.data[f] = nil
                            G.queue[#G.queue + 1] = f
                            missing = missing + 1
                        end
                    end
                    if missing == 0 then
                        G.laid = true
                        build()
                        recolour_all()
                        G.scan()
                        wph.tags_go()
                    else
                        G.total = missing
                        text.wp_picker_status = require("logic/i18n")()("Reading your wallpapers…  0 of {total}", { total = missing })
                        pump()
                    end
                end)
            end)
        end)
    end
    wp_picker_start = start                              -- built at once when the folder is listed, not when the picker is first opened
    every(2000, function() if not G.started then start() end end)    -- and again if the first listing found nothing

    -- ── The cards (the picker's second page) ─────────────────────────────────────────────────────────────────────────
    -- A row of slanted slices with the card in focus opened out (see the scene). The scene holds fifteen slots around the focus (`wp_cards`: a window onto
    -- the list, since every picture would not fit the atlas), each a narrow tall crop of its wallpaper, and two big pictures (`wp_big`: the one in focus and the
    -- one that has just left it, which shrinks back). Shifting through the cards changes the wallpaper as it goes, with a quick fade, once the card has been
    -- still for a moment, and without the colours (Iris) or a video; the wallpaper is only kept (and its colours worked out) when the picker closes, unless Escape
    -- was pressed, which puts the old one back. `wp_prev` (a global, so that the colour watcher can see it) says what is going on.
    local R = 7                              -- slots either side of the focus
    local C = { sel = 0, base = -R, tok = 0, thumbs = 0, flip = 0, big = {}, info = {}, list = {} }
    -- The slots are in drawing order: the left side and the focus from the far end in, then the right side from the far end in again, so that a
    -- slice nearer the focus lies over a farther one.
    local function slot_ix(s) if s <= R then return C.base + s else return C.base + 3 * R + 1 - s end end
    local function strip_path(f) return wp_cache and crop_path(f, "v") or nil end
    local function big_path(f) return wp_cache and crop_path(f, "c") or nil end
    -- What the cards go through: every wallpaper in the picker's order, or, with a colour lit (the same swatches as Settings' wallpaper page, and the same filter),
    -- only the ones of that colour.
    local function card_list()
        local out = {}
        for _, f in ipairs(G.all or {}) do
            local keep = true
            if wp_filter then
                keep = false
                for _, tag in ipairs(wp_tags[f] or {}) do if tag == wp_filter then keep = true break end end
            end
            if keep then out[#out + 1] = f end
        end
        -- A video feed in use is the first card, whatever the colour: a frame of it taken as the picker opens. It is only here while it is the wallpaper.
        if C.S then C.list = C.S.list return end          -- (a Wallhaven search from the field is showing: its results are the cards)
        local feed = wp_prev.orig or wp_cur
        if wpv.url(feed) then table.insert(out, 1, feed) end
        C.list = out
    end
    -- (a feed's frame is taken again under the same name each time the picker opens: the number after `?` makes the scene read it again)
    local function vq(f) return wpv.url(f) and ("?" .. (C.fv or 0)) or "" end
    local function card_rows()
        local files = C.list or {}
        local rows = {}
        local inuse = wp_prev.orig or wp_cur
        for s = 0, 2 * R do
            local ix = slot_ix(s)
            local f = files[ix + 1]
            if f then
                local t = strip_path(f)
                rows[s + 1] = { img = (t and wp_made[t] == true) and (t .. vq(f)) or "", ix = ix, cur = f == inuse, ok = true }
            else
                rows[s + 1] = { img = "", ix = ix, cur = false, ok = false }
            end
        end
        model.wp_cards = rows
        local big = {}
        for k = 1, 2 do
            local e = C.big[k]
            local f = e and files[e.ix + 1]
            if f then
                local t = big_path(f)
                if C.S and C.S.by[f] and wp_made[crop_path(f, "h")] == true then t = crop_path(f, "h") end
                big[k] = { img = (t and wp_made[t] == true) and (t .. vq(f)) or "", ix = e.ix, cur = f == inuse, ok = true }
            else
                big[k] = { img = "", ix = 0, cur = false, ok = false }
            end
        end
        model.wp_big = big
    end
    -- The strips (small, so every wallpaper gets one), the ones near the focus first, a few at a time, so the shell stays quick.
    local function card_thumbs()
        if not wp_cache or not G.all or C.thumbs > 0 then return end
        local todo = {}
        for i, f in ipairs(G.all) do
            if wp_made[crop_path(f, "v")] == nil then todo[#todo + 1] = { f = f, d = math.abs(i - 1 - C.sel) } end
        end
        if #todo == 0 then return end
        table.sort(todo, function(a, b) return a.d < b.d end)
        local at = 1
        local function chunk()
            if at > #todo or not fact.wp_picker_open then C.thumbs = 0; return end
            local part = {}
            for k = at, math.min(at + 3, #todo) do part[#part + 1] = todo[k].f end
            at = at + 4
            wp_crop(part, "v", 96, 216, function()
                card_rows()
                chunk()
            end)
        end
        C.thumbs = 1
        chunk()
    end
    -- What the focus is: its colour (from the picture's own analysis, brightened so it reads on any wallpaper), and its size, kind and weight.
    local function hsv_rgb(h, s, v)
        local c = v * s
        local hp = (h % 360) / 60
        local x = c * (1 - math.abs(hp % 2 - 1))
        local r, g, b = 0, 0, 0
        if hp < 1 then r, g = c, x elseif hp < 2 then r, g = x, c elseif hp < 3 then g, b = c, x
        elseif hp < 4 then g, b = x, c elseif hp < 5 then r, b = x, c else r, b = c, x end
        local m = v - c
        return r + m, g + m, b + m
    end
    -- Where a description goes: the cards' words under the focused card, or the hexagons' under the one the pointer is on (the same words, the same accent). `still`
    -- says the thing described is still the one in view when a slow answer comes back; `pos` and `n` its place in the list and the length of it.
    local DEST_CARD = { name = "wp_card_name", info = "wp_card_info", r = "wp_card_cr", g = "wp_card_cg", b = "wp_card_cb",
        still = function(f) return C.list and C.list[C.sel + 1] == f end, pos = function() return C.sel + 1 end, n = function() return #(C.list or {}) end }
    local DEST_HEX = { name = "wp_picker_hero_name", info = "wp_hex_info", r = "wp_hex_cr", g = "wp_hex_cg", b = "wp_hex_cb",
        still = function(f) local h = tonumber(fact.wp_picker_hot); return h ~= nil and h >= 0 and G.files ~= nil and G.files[math.floor(h + 0.5) + 1] == f end,
        pos = function() return (G.page or 0) * MAX + math.floor((tonumber(fact.wp_picker_hot) or 0) + 0.5) + 1 end, n = function() return #(G.all or {}) end }
    -- A Wallhaven result (the search from the field): what was searched, its size, where it is in the results, and its accent from its thumbnail.
    local function describe_result(f, ix, n, dest)
        local r = C.S.by[f]
        text[dest.name] = require("logic/i18n")()("{what} on Wallhaven", { what = C.S.q ~= "" and ("“" .. C.S.q .. "”") or "Top" })
        local res = (r.res or ""):gsub("x", " × ")
        text[dest.info] = (res ~= "" and (res .. "  ·  ") or "") .. require("logic/i18n")()("{n} of {total}", { n = ix + 1, total = n })
        run("magick", { "-limit", "thread", "1", f, "-thumbnail", "100x100", "-colors", "32", "-format", "%c", "histogram:info:" }, function(out, code)
            local d = code == 0 and out and colours_of(f, out)
            if not d or not dest.still(f) then return end
            local cr, cg, cb = hsv_rgb(d.h, 0.35 + 0.4 * math.min(1, d.s * 1.5), 0.95)
            fact[dest.r], fact[dest.g], fact[dest.b] = cr, cg, cb
        end)
    end
    -- What the library knows of one, before its size and weight: a favourite, left out of the slideshow, how often it was put up.
    local function marks(f)
        local r = wpl.get(f)
        if not r then return "" end
        local t = ""
        if r.skip then t = t .. tr("No slideshow  ·  ") end
        if r.n and r.n > 1 then t = t .. require("logic/i18n")()("Used {n} ×  ·  ", { n = r.n }) end
        return t
    end
    -- The pills under the cards say what the one in focus is (and whether Delete is waiting for its second press).
    local function act_state(f)
        fact.wpl_fav = f ~= nil and wpl.is(f, "fav")
        fact.wpl_skip = f ~= nil and wpl.is(f, "skip")
        if C.ask and C.ask ~= f then C.ask = nil end
        fact.wpl_ask = C.ask ~= nil
    end
    local function describe(f, ix, n, dest)
        if C.S and C.S.by[f] then describe_result(f, ix, n, dest) return end
        if wpv.url(f) then
            text[dest.name] = tr("Video link")
            text[dest.info] = require("logic/i18n")()("From a link  ·  {n} of {total}", { n = ix + 1, total = n })
            -- its accent as every card's: the main colour of its frame (the one taken as the picker opened: `wpv.src` waits for it), worked out the same way
            wpv.src(f, function(src)
                if not src then return end
                run("magick", { "-limit", "thread", "1", src, "-thumbnail", "100x100", "-colors", "32", "-format", "%c", "histogram:info:" }, function(res, code)
                    local d = code == 0 and res and colours_of(f, res)
                    if not d or not dest.still(f) then return end
                    local r, g, b = hsv_rgb(d.h, 0.35 + 0.4 * math.min(1, d.s * 1.5), 0.95)
                    fact[dest.r], fact[dest.g], fact[dest.b] = r, g, b
                end)
            end)
            return
        end
        local d = G.data[f]
        if d then
            local r, g, b = hsv_rgb(d.h, 0.35 + 0.4 * math.min(1, d.s * 1.5), 0.95)
            fact[dest.r], fact[dest.g], fact[dest.b] = r, g, b
        end
        text[dest.name] = stem(f)
        local ext = (name_of(f):match("%.(%w+)$") or ""):upper()
        local pos = require("logic/i18n")()("{n} of {total}", { n = ix + 1, total = n })
        local have = C.info[f]
        if have then text[dest.info] = marks(f) .. have .. pos; return end
        text[dest.info] = marks(f) .. (ext ~= "" and ext .. "  ·  " or "") .. pos
        local function done(parts)
            C.info[f] = #parts > 0 and (table.concat(parts, "  ·  ") .. "  ·  ") or ""
            if dest.still(f) then text[dest.info] = marks(f) .. C.info[f] .. require("logic/i18n")()("{n} of {total}", { n = dest.pos(), total = dest.n() }) end
        end
        local function weight(parts, fn)
            run("stat", { "-L", "-c", "%s", f }, function(sz)
                local bytes = tonumber((sz or ""):match("%d+"))
                if bytes then parts[#parts + 1] = bytes >= 1048576 and num_text("%.1f MB", bytes / 1048576) or string.format("%d KB", math.floor(bytes / 1024 + 0.5)) end
                fn()
            end)
        end
        if wpv.is(f) then
            -- A video: its size on the screen and how long it runs (ffprobe), and its weight.
            run("ffprobe", { "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height:format=duration", "-of", "default=nw=1", f }, function(out)
                local w, h, dur = (out or ""):match("width=(%d+)"), (out or ""):match("height=(%d+)"), tonumber((out or ""):match("duration=([%d%.]+)"))
                local parts = { tr("VIDEO") }
                if w and h then parts[#parts + 1] = w .. " × " .. h end
                if dur then parts[#parts + 1] = string.format("%d:%02d", math.floor(dur / 60), math.floor(dur % 60)) end
                weight(parts, function() parts[#parts + 1] = ext; done(parts) end)
            end)
            return
        end
        run("magick", { "identify", "-ping", "-format", "%w %h", f .. "[0]" }, function(out)
            local w, h = (out or ""):match("(%d+)%s+(%d+)")
            local parts = {}
            if w then parts[#parts + 1] = w .. " × " .. h end
            weight(parts, function() if ext ~= "" then parts[#parts + 1] = ext end; done(parts) end)
        end)
    end
    local function card_focus(f, ix, n) describe(f, ix, n, DEST_CARD) end
    -- The pointer on a hexagon: the same description of that wallpaper under the hexagons.
    on("fact:wp_picker_hot", function(v)
        if type(v) ~= "number" or v < 0 then return end
        local ix = math.floor(v + 0.5)
        local f = G.files and G.files[ix + 1]
        if f then describe(f, (G.page or 0) * MAX + ix, #(G.all or {}), DEST_HEX); act_state(f) end
    end)
    -- The focus's big picture: into the slot that is not the one it just left, made if it is not yet (and shown when it is).
    local function card_big(f, ix, instant)
        local last = C.big[C.flip == 0 and 1 or 2]
        if last and last.ix == ix then return end
        C.flip = 1 - C.flip
        C.big[C.flip + 1] = { ix = ix }
        card_rows()
        local t = big_path(f)
        if t and wp_made[t] == nil then
            -- Made once the focus has stayed here for a moment (not for every card passed over); `C.tok` is no use for this, the preview changes it at once.
            after(instant and 0 or 30, function()
                if C.sel ~= ix or not fact.wp_picker_open then return end
                wp_crop({ f }, "c", 768, 432, function() card_rows() end)
            end)
        end
    end
    -- A Wallhaven result at full size: downloaded once into the cache (not the wallpaper folder: only the one kept goes there), with a crop of it for the big card.
    local function search_full(f, cb)
        local S = C.S
        local r = S and S.by[f]
        if not r then cb(nil) return end
        if r.full then cb(r.full) return end
        if r.wait then r.wait[#r.wait + 1] = cb return end
        r.wait = { cb }
        run("vitreus-wallhaven", { "--one", r.id, "--dir", S.cache .. "/full", "--config", S.data .. "/wallhaven.json" }, function(out, code)
            local p = code == 0 and (out or ""):match("[^\n]+") or nil
            r.full = p
            local waiting = r.wait
            r.wait = nil
            if p and wp_cache then
                local h = crop_path(f, "h")
                if wp_made[h] == nil then
                    wp_made[h] = "busy"
                    run("magick", { "-limit", "thread", "1", "-define", "jpeg:size=1536x864", p .. "[0]", "-auto-orient", "-thumbnail", "768x432^",
                                    "-gravity", "center", "-extent", "768x432", "-quality", "88", h }, function(_, c2)
                        wp_made[h] = c2 == 0
                        if C.S == S then card_rows() end
                    end)
                end
            end
            for _, fn in ipairs(waiting) do fn(p) end
        end)
    end
    local function card_publish()
        fact.wp_card_base = C.base
        fact.wp_card_sel = C.sel
        card_rows()
        local files = C.list or {}
        local f = files[C.sel + 1]
        if f then card_focus(f, C.sel, #files) else text.wp_card_name = ""; text.wp_card_info = tr("No wallpaper matches") end
        act_state((f and not (C.S and C.S.by[f]) and not wpv.url(f)) and f or nil)
    end
    -- The big pictures of the two cards either side of the focus, made ahead (once each, in the background): a step on to one finds it there.
    local function card_ahead()
        if not wp_cache or C.S then return end
        local near = {}
        for d = -2, 2 do
            local f = d ~= 0 and C.list and C.list[C.sel + 1 + d]
            if f and not wpv.url(f) and wp_made[big_path(f)] == nil then near[#near + 1] = f end
        end
        if #near > 0 then wp_crop(near, "c", 768, 432, function() if fact.wp_picker_open then card_rows() end end) end
    end
    local function card_preview()
        C.tok = C.tok + 1
        local t = C.tok
        after(60, function()
            if t ~= C.tok or not fact.wp_picker_open then return end
            local f = C.list and C.list[C.sel + 1]
            if not f or f == wp_prev.shown then return end
            wp_prev.on, wp_prev.shown = true, f
            -- A video in use plays over awww's picture (mpvpaper), so nothing tried through awww could be seen: it is stopped for as long as the cards are in use (put
            -- back, or the kept one started, when the picker closes). A video card is tried as its poster, a still frame of it, and then plays over it once awww has
            -- it (stopped again when the focus moves on to a picture).
            if not wpv.is(f) and (C.vid or (wpv.cur and not wp_prev.stopped)) then
                C.vid = nil
                wp_prev.stopped = true
                exec_on_desktop("pkill -9 -x mpvpaper")
            end
            if C.S and C.S.by[f] then
                search_full(f, function(full)
                    if t ~= C.tok or not fact.wp_picker_open or not full then return end
                    wtr.try(full, function()
                        wp_apply(full, { "--transition-type", "fade", "--transition-duration", "0.35", "--transition-fps", "60" }, nil, nil, true)
                    end)
                end)
                return
            end
            -- a picture comes in by the chosen transition (wptrans plays it, and switches awww at its end); a video by awww's fade, then plays over it
            if not wpv.is(f) then
                wtr.try(f, function()
                    wp_apply(f, { "--transition-type", "fade", "--transition-duration", "0.35", "--transition-fps", "60" }, nil, nil, true)
                end)
                return
            end
            wp_apply(f, { "--transition-type", "fade", "--transition-duration", "0.35", "--transition-fps", "60" }, function()
                if t ~= C.tok or not fact.wp_picker_open or not wpv.is(f) then return end
                C.vid = f
                wp_prev.stopped = true
                exec_on_desktop("pkill -9 -x mpvpaper; " .. wpv.launch(f))
            end, nil, true)
        end)
    end
    local function card_set(i)
        if C.closing then return end
        local n = #(C.list or {})
        if n == 0 then return end
        -- Past either end it goes round to the other (the folder's own cards: a search's results end where they end). The row jumps there (`wp_card_wrap`).
        if i ~= C.sel then fact.wp_card_dir = i > C.sel and 1 or -1 end      -- (the way it went: the row's overshoot carries on that way)
        local wrap = false
        if not C.S and n > 1 then
            if i < 0 then i, wrap = n - 1, true elseif i >= n then i, wrap = 0, true end
        end
        C.sel = math.max(0, math.min(n - 1, i))
        C.base = C.sel - R
        wp_prev.touched = true
        wp_prev.on = true                    -- from the first step the watcher leaves awww alone, until the picker closes
        if wrap then C.big, C.flip = {}, 0 end
        card_big(C.list[C.sel + 1], C.sel, wrap)
        card_publish()
        card_ahead()
        if wrap then C.wrap = (C.wrap or 0) + 1; fact.wp_card_wrap = C.wrap end
        card_preview()
        if C.S and C.more and C.sel >= #C.S.list - 6 then C.more() end
    end
    -- Which page it was left on (the cards or the hexagons) is where it opens next time, and the time after a restart. The cards are the first page
    -- and the default: only a saved `view = "hexagons"` opens it on the hexagons (the older `page` key, from when the hexagons came first, is ignored).
    do
        local ok, saved = pcall(sys.ask, "files.read", "wallpaper-view.json", "json")
        fact.wp_pg = (ok and type(saved) == "table" and saved.view == "hexagons") and 0 or 1
    end
    on("fact:wp_pg", function(v)
        pcall(sys.call, "files.write", "wallpaper-view.json", { view = (tonumber(v) or 0) > 0.5 and "cards" or "hexagons" })
    end)
    -- A swatch pressed (the handler on the wallpaper page sets the filter; this one runs a moment after it): the cards narrow to that colour, keeping the focus where it
    -- is if that one is still among them. Nothing is tried on the desktop for it.
    on("wp_filter_set", function()
        after(50, function()
            if G.laid then build() end              -- the hexagons fade the ones not of that colour: laid out again now, not only when the picker next opens
            cards_relist()
            show_bar()
        end)
    end)
    -- The list under the cards changed (a swatch, the library bar, words in the field, a picture sent away, the folder listed again): they are laid out again,
    -- the focus kept where it is if that one is still among them, else on the one that took its place. Only then is anything tried on the desktop for it, and
    -- only if the cards were already trying: what shows is always the card in focus.
    cards_relist = function()
        if not fact.wp_picker_open or C.S then return end
        local cur, old = C.list[C.sel + 1], C.sel
        card_list()
        C.sel = math.max(0, math.min(#C.list - 1, old))
        for i, f in ipairs(C.list) do if f == cur then C.sel = i - 1 break end end
        C.base = C.sel - R
        C.big, C.flip = {}, 0
        local f = C.list[C.sel + 1]
        if f then card_big(f, C.sel, true) end
        card_publish()
        card_thumbs()
        if f and f ~= cur and wp_prev.touched then card_preview() end
    end
    -- ── The library bar (the scene's, at the head of the picker; logic/wp_library.luau keeps it) ──
    -- (and what the pill that opens it reads while it is shut: "Filters", or what is set, "Newest, Videos")
    function show_bar()
        local v = wpl.view()
        fact.wpl_sort, fact.wpl_type, fact.wpl_shape, fact.wpl_favs = v.sort, v.type, v.shape, v.favs
        local set = {}
        if v.sort ~= 0 then set[#set + 1] = tr(({ "Newest", "Recent", "Vivid", "Calm", "Largest" })[v.sort]) end
        if v.type ~= 0 then set[#set + 1] = v.type == 1 and tr("Pictures") or tr("Videos") end
        if v.shape ~= 0 then set[#set + 1] = v.shape == 1 and tr("Wide") or tr("Tall") end
        if v.favs then set[#set + 1] = tr("Favourites") end
        if v.dir ~= "" then set[#set + 1] = v.dir == "." and tr("Wallpaper folder") or v.dir end
        if wp_filter then set[#set + 1] = tr(wp_filter:sub(1, 1):upper() .. wp_filter:sub(2)) end
        fact.wpl_on = #set > 0
        text.wpl_summary = #set > 0 and table.concat(set, ", ") or tr("Filters")
    end
    show_bar()
    table.insert(lang_hooks, show_bar)      -- (the pill's words are written on a change, not on every open)
    -- Something on the bar changed: the gallery, Random and the slideshow follow it (the page's view), the hexagons start at their first 200, the cards are laid out again.
    local function relist()
        G.page = 0
        wp_rebuild_view()
        wp_page = 0
        wp_refresh()
        if G.laid then build() end
        cards_relist()
        show_bar()
    end
    local function bar_set(key, most)
        return function(i)
            i = math.floor((tonumber(i) or 0) + 0.5)
            if i < 0 or i > most or wpl.view()[key] == i then return end
            wpl.set(key, i)
            show_bar()
            relist()
        end
    end
    on("wpl_sort_set", bar_set("sort", 5))
    on("wpl_type_set", bar_set("type", 2))
    on("wpl_shape_set", bar_set("shape", 2))
    on("wpl_favs_toggle", function()
        wpl.set("favs", not wpl.view().favs)
        show_bar()
        relist()
    end)
    on("wpl_dir_set", function(i)
        i = math.floor((tonumber(i) or 0) + 0.5)
        local d = i == 0 and "" or (G.dirs or {})[i]
        if not d or wpl.view().dir == d then return end
        wpl.set("dir", d)
        relist()
    end)
    on("wpl_page", function(d)
        local pages = math.max(1, math.ceil(#(G.all or {}) / MAX))
        if pages < 2 or not G.laid then return end
        G.page = ((G.page or 0) + math.floor((tonumber(d) or 0) + 0.5)) % pages
        fact.wp_picker_hot = -1
        build()
    end)
    -- A word for a moment on the field's status line (and, on the hexagons, where the hovered one is described).
    local function act_note(msg, cards)
        if not cards then text.wp_hex_info = msg return end
        text.st_status = msg
        C.note = (C.note or 0) + 1
        local mine = C.note
        after(3200, function() if C.note == mine and text.st_status == msg then text.st_status = "" end end)
    end
    -- The pills under the cards, and their keys on either page (F, S, O, C, Delete): on the card in focus, or the hexagon under the pointer. Not on a search's
    -- result nor on a video link: those are not files of the folder.
    on("wpl_act", function(k)
        if not fact.wp_picker_open or C.closing then return end
        k = math.floor((tonumber(k) or -1) + 0.5)
        local cards = (tonumber(fact.wp_pg) or 1) > 0.5
        local f
        if cards then
            f = (not C.S) and C.list and C.list[C.sel + 1] or nil
        else
            local h = tonumber(fact.wp_picker_hot)
            f = (h and h >= 0 and G.files) and G.files[math.floor(h + 0.5) + 1] or nil
        end
        if not f or wpv.url(f) then return end
        if k == 0 or k == 1 then
            local on_now = wpl.toggle(f, k == 0 and "fav" or "skip")
            if k == 0 and wpl.view().favs then
                relist()                             -- only the favourites are showing: it joins or leaves them
            elseif cards then
                card_publish()
            else
                act_state(f)
            end
            if k == 0 then act_note(on_now and tr("Added to the favourites") or tr("No longer a favourite"), cards)
            else act_note(on_now and tr("The slideshow leaves this one out") or tr("Back in the slideshow"), cards) end
        elseif k == 2 then
            -- the file manager shows it, selected (FileManager1); where there is none to ask, its folder is opened. The picker goes: the old wallpaper comes back.
            local uri = "file://" .. (f:gsub("[^%w%-%._~/]", function(ch) return string.format("%%%02X", ch:byte()) end))
            run("busctl", { "--user", "call", "org.freedesktop.FileManager1", "/org/freedesktop/FileManager1", "org.freedesktop.FileManager1", "ShowItems", "ass", "1", uri, "" }, function(_, code)
                if code ~= 0 then run("gio", { "open", f:match("^(.*)/") or "/" }, function() end) end
            end)
            wp_prev.cancel = true
            fact.wp_picker_open = false
            wp_prev.close()
        elseif k == 3 then
            run("wl-copy", {}, function() end, { input = f, output = false })
            act_note(tr("Path copied"), cards)
        elseif k == 4 then
            if f == wp_cur or f == wp_prev.orig then act_note(tr("That one is in use: pick another first"), cards) return end
            if C.ask ~= f then
                C.ask = f
                fact.wpl_ask = true
                act_note(tr("Delete once more sends it to the trash"), cards)
                after(4000, function() if C.ask == f then C.ask = nil; fact.wpl_ask = false end end)
                return
            end
            C.ask = nil
            fact.wpl_ask = false
            wpl.forget(f)
            wp_delq.trash(f)                         -- (the folder is listed again, which lays the hexagons and the cards out again)
            act_note(tr("Sent to the trash"), cards)
        end
    end)
    local function cards_open()
        C.S, C.sq, C.kept = nil, (C.sq or 0) + 1, false
        fact.st_found = false
        wp_prev.orig, wp_prev.shown, wp_prev.on, wp_prev.touched, wp_prev.cancel, wp_prev.stopped = wp_cur, nil, false, false, false, false
        C.closing = false
        C.opened = (C.opened or 0) + 1
        card_list()
        -- A feed in use: a fresh frame of it for its card (the big picture is made by `card_big` below, the strip here; both wait on the one grab)
        local feed = wpv.url(wp_cur) and wp_cur or nil
        if feed and wp_cache then
            if wpv.fresh then wpv.fresh[feed] = nil end
            wp_made[crop_path(feed, "v")], wp_made[crop_path(feed, "c")] = nil, nil
            C.fv = (C.fv or 0) + 1
            wp_crop({ feed }, "v", 96, 216, function()
                -- no frame: the link is dead; it is dropped (the wallpaper before it comes back) and the cards are laid out again without it
                -- (only one that is really gone, `wpv.failed`: no frame is also what being offline for a moment gives)
                if wp_made[crop_path(feed, "v")] == false and wpv.cur == feed then
                    wpv.failed(feed, function()
                        if wpv.cur ~= feed then return end
                        wpv.drop(feed)
                        local gone = tr("That video link is no longer available")
                        text.st_status = gone
                        after(6000, function() if text.st_status == gone then text.st_status = "" end end)
                        if not fact.wp_picker_open then return end
                        wp_prev.orig = wp_cur
                        card_list()
                        C.sel = 0
                        for i, f in ipairs(C.list or {}) do if f == wp_cur then C.sel = i - 1 break end end
                        C.base = C.sel - R
                        C.big, C.flip = {}, 0
                        local f = C.list[C.sel + 1]
                        if f then card_big(f, C.sel, true) end
                        card_publish()
                    end)
                end
                card_rows()
            end)
        end
        C.sel = 0
        for i, f in ipairs(C.list or {}) do if f == wp_cur then C.sel = i - 1 break end end
        C.base = C.sel - R
        C.tok = C.tok + 1
        C.big, C.flip = {}, 0
        local f = C.list and C.list[C.sel + 1]
        if f then card_big(f, C.sel, true) end
        card_publish()
        card_thumbs()
    end
    -- The picker closes: what the cards left showing is kept (its colours are worked out now, with a plain fade over what is there), or, for Escape,
    -- the old wallpaper comes back. A close that starts here (Enter, a press on the focused card, Escape on the cards) says so itself: a fact the logic
    -- sets does not reach `on("fact:...")`, and the wallpaper would stay as a try that is never made the one in use. One that starts in the scene (a press
    -- outside, Escape on the hexagons) arrives by that handler. Either way it is done once (the flags are cleared as they are read).
    local function cards_close()
        C.tok = C.tok + 1                    -- a try still waiting for its moment is dropped
        local touched, cancel, orig = wp_prev.touched, wp_prev.cancel, wp_prev.orig
        if touched then wtr.untry() end      -- (and one waiting in wptrans, or playing there, no longer switches awww: what is kept or put back is set below)
        -- (a Wallhaven result is only kept when asked: Enter, or a click on the focused card. Closed any other way, a click outside or Super+B, the old one comes back)
        if C.S and not C.kept then cancel = true end
        C.kept = false
        wp_prev.touched, wp_prev.cancel, wp_prev.stopped = false, false, false
        if touched then
            local target = cancel and orig or (C.list and C.list[C.sel + 1])
            local function done() wp_prev.on, wp_prev.shown = false, nil end
            -- Not quiet even for putting the old one back: that starts its video again if it was one (the colours are not worked out twice: it is the one they were
            -- worked out for, and `iris_last_wp` still says so).
            if target and C.S and C.S.by[target] then
                -- a Wallhaven result: its full picture (downloaded already, for the try) goes into the wallpaper folder, and that copy is the wallpaper
                local fade = { "--transition-type", "fade", "--transition-duration", "0.35", "--transition-fps", "60" }
                search_full(target, function(full)
                    if not full then
                        if orig then wp_apply(orig, fade, done, nil, false) else done() end
                        return
                    end
                    local folder = text.wp_dirpath or ""
                    if folder == "" then wp_apply(full, fade, done, nil, false) return end
                    local dest = folder .. "/" .. full:match("([^/]+)$")
                    run("cp", { "--update=none", full, dest }, function(_, code)
                        if code ~= 0 then wp_apply(full, fade, done, nil, false) return end
                        wp_load()
                        wp_apply(dest, fade, done, nil, false)
                    end)
                end)
            elseif target then
                if C.vid and C.vid == target then wpv.keep = target end      -- the try playing now is the one kept: it goes on playing
                C.vid = nil
                wp_apply(target, { "--transition-type", "fade", "--transition-duration", "0.35", "--transition-fps", "60" }, done, nil, false)
            else
                done()
            end
        end         -- (untouched: nothing was tried, so `wp_prev.on` is already off; and a second call, when both ways of closing arrive, finds nothing to do)
        if C.S or fact.st_found then C.S = nil; C.sq = (C.sq or 0) + 1; fact.st_found = false; text.st_status = "" end
    end
    on("fact:wp_picker_open", function(v) if not v then cards_close() end end)
    wp_prev.close = cards_close             -- for the other places that close the picker from the logic (the overview opening)
    local function card_done(cancel)
        if C.closing then return end
        wp_prev.cancel = cancel
        C.kept = not cancel
        if cancel then
            fact.wp_picker_open = false
            cards_close()
            return
        end
        -- Keeping one: a ripple runs out of the card first (the scene's, off `wp_card_rip`: the card's own edge), and the picker goes when it has run.
        C.closing = true
        C.rip = (C.rip or 0) + 1                -- (counted here: a fact the logic has not set may not read back)
        fact.wp_card_rip = C.rip
        local opened = C.opened
        after(760, function()
            -- (the picker shut and opened again meanwhile: this ripple was for the one before, and closing now shut the new one)
            if C.opened ~= opened then return end
            C.closing = false
            if not fact.wp_picker_open then return end
            fact.wp_picker_open = false
            cards_close()
        end)
    end
    on("wp_card_step", function(d) card_set(C.sel + math.floor((tonumber(d) or 0) + 0.5)) end)
    on("wp_card_go", function(i)
        i = math.floor((tonumber(i) or 0) + 0.5)
        if i == C.sel then card_done(false) else card_set(i) end
    end)
    -- (Enter in the field at the foot is the field's: it can reach the picker's own Enter too, which kept the card in focus and closed the picker as the search
    -- started. A keep that comes with the field's Enter, before or after it, is not one: it waits a moment to see whether the field's comes.)
    on("wp_card_pick", function()
        after(90, function() if C.field_enter then return end card_done(false) end)
    end)
    on("wp_card_cancel", function() if C.S then C.leave() return end card_done(true) end)
    -- ── The field at the foot of the cards: a link plays as a video feed (below), anything else searches Wallhaven ──
    -- A link: no spaces, and a scheme (rtsp://…), www., or a name with a dot that goes on to a path or a port ("youtube.com/watch…", "192.168.1.5:8554/cam"),
    -- or a bare domain ("example.com"). Everything else is words to search for. The tag at the field's left end says which it will be as it is typed.
    function C.is_link(u)
        if u:find("%s") then return false end
        return u:match("^%a[%w+.-]*://") ~= nil or u:match("^www%.") ~= nil or u:match("^[%w-]+%.[%w.-]+[/:]") ~= nil
            or u:match("^[%w-]+%.[%w-]*%a%a$") ~= nil or u:match("^[%w-]+%.[%w-]+%.%a%a+$") ~= nil
    end
    on("text:st_url", function(v)
        local u = (v or ""):gsub("^%s+", ""):gsub("%s+$", "")
        fact.st_islink = u ~= "" and C.is_link(u)
        -- Words (not a link) also narrow the folder's own wallpapers to the ones whose name or folder holds each of them, as they are typed: the cards and the
        -- hexagons both. Enter still searches Wallhaven for them. Words that none of them holds narrow nothing.
        local words = (u ~= "" and not C.is_link(u)) and u or ""
        if words == (C.q or "") then return end
        C.q = words
        C.qt = (C.qt or 0) + 1
        local mine = C.qt
        after(180, function()
            if mine ~= C.qt then return end
            wpl.set_q(words)
            if not G.laid then return end
            G.page = 0
            build()
            if C.S or not fact.wp_picker_open then return end
            cards_relist()
            if words == "" then
                if C.qnote then text.st_status = "" end
                C.qnote = false
            else
                text.st_status = G.q_none and tr("None of yours match  ·  Enter searches Wallhaven") or require("logic/i18n")()("{n} of yours match  ·  Enter searches Wallhaven", { n = #G.all })
                C.qnote = true
            end
        end)
    end)
    -- A search: Wallhaven's results by relevance, 24 at a time (the purities and the key are Settings > Wallpaper's, wallhaven.json), as the cards. They are tried
    -- on the desktop as the cards are, from a full-size download in the cache; Enter (or a click on the focused one) keeps one, which is copied into the wallpaper
    -- folder. Esc, or Enter on an empty field, goes back to the folder's own; closing the picker ends the search.
    local function search_fetch(S, pg, done)
        S.busy = true
        run("vitreus-wallhaven", { "--list", "--offset", tostring(pg * 24), "--count", "24", "--thumbs", S.cache, "--sort", S.sort,
            "--purity", S.purity, "--config", S.data .. "/wallhaven.json", "--", S.q }, function(out, code)
            S.busy = false
            if code ~= 0 then done(nil) return end
            local add = {}
            for line in (out or ""):gmatch("[^\n]+") do
                local id, th, res = line:match("^R\t([^\t]+)\t([^\t]+)\t?(.*)$")
                if id then
                    if not S.by[th] then S.by[th] = { id = id, res = res }; S.list[#S.list + 1] = th; add[#add + 1] = th end
                else
                    local n = line:match("^META\t(%d+)")
                    if n then S.pages = math.min(tonumber(n) or 1, 10) end
                end
            end
            S.page = pg
            done(add)
        end)
    end
    -- Words +sfw, +sketchy and +nsfw in the search (any case, any place) choose the purities for that one search, in place of Settings > Wallpaper's:
    -- "cats +nsfw" is NSFW only, "cats +sfw +sketchy" both. They are taken out of what is searched for; with nothing else left, it is the toplist.
    function C.search(q)
        local tags = {}
        local words = {}
        for w in q:gmatch("%S+") do
            local t = w:lower():match("^%+(%a+)$")
            if t == "sfw" or t == "sketchy" or t == "nsfw" then tags[t] = true else words[#words + 1] = w end
        end
        local tagged = tags.sfw or tags.sketchy or tags.nsfw
        if tagged then q = table.concat(words, " ") end
        with_dirs(function(d)
            C.sq = (C.sq or 0) + 1
            local mine = C.sq
            local ok, W = pcall(sys.ask, "files.read", "wallhaven.json", "json")
            if not ok or type(W) ~= "table" then W = {} end
            local key = type(W.key) == "string" and W.key ~= ""
            if tagged and tags.nsfw and not key then
                text.st_status = tr("NSFW needs an API key: Settings > Wallpaper > Wallhaven")
                return
            end
            local purity
            if tagged then
                purity = (tags.sfw and "1" or "0") .. (tags.sketchy and "1" or "0") .. (tags.nsfw and "1" or "0")
            else
                purity = (W.sfw ~= false and "1" or "0") .. (W.sketchy == true and "1" or "0") .. ((W.nsfw == true and key) and "1" or "0")
                if purity == "000" then purity = "100" end
            end
            local label = q ~= "" and ("“" .. q .. "”") or "Top"
            if tagged then
                local names = {}
                if tags.sfw then names[#names + 1] = "SFW" end
                if tags.sketchy then names[#names + 1] = "Sketchy" end
                if tags.nsfw then names[#names + 1] = "NSFW" end
                label = label .. "  ·  " .. table.concat(names, " + ")
            end
            local S = { q = q, list = {}, by = {}, page = -1, pages = 1, busy = false, cache = d.cache .. "/wallhaven", data = d.data, purity = purity,
                sort = q ~= "" and "relevance" or "toplist", label = label }
            local dots = 0
            local function tick()
                if C.sq ~= mine or not S.busy then return end
                text.st_status = tr("Searching Wallhaven") .. string.rep(".", dots % 4)
                dots = dots + 1
                after(350, tick)
            end
            S.busy = true
            tick()
            run("find", { S.cache .. "/full", "-maxdepth", "1", "-type", "f", "-mmin", "+1440", "-delete" }, function() end)     -- (full-size tries from earlier searches)
            search_fetch(S, 0, function(add)
                if C.sq ~= mine or not fact.wp_picker_open then return end
                if not add then text.st_status = tr("Could not reach Wallhaven") return end
                if #add == 0 then text.st_status = require("logic/i18n")()("Nothing on Wallhaven for {what}", { what = S.label }) return end
                C.S = S
                fact.st_found = true
                text.st_status = require("logic/i18n")()("Wallhaven  ·  {what}", { what = S.label })
                C.list = S.list
                C.big, C.flip = {}, 0
                wp_crop(add, "v", 96, 216, function() if C.S == S then card_rows() end end)
                card_set(0)
            end)
        end)
    end
    function C.more()
        local S = C.S
        if not S or S.busy or S.page + 1 >= S.pages then return end
        search_fetch(S, S.page + 1, function(add)
            if C.S ~= S or not add or #add == 0 then return end
            wp_crop(add, "v", 96, 216, function() if C.S == S then card_rows() end end)
            card_publish()
        end)
    end
    function C.leave()
        if not C.S then return end
        C.S, C.sq = nil, (C.sq or 0) + 1
        fact.st_found = false
        text.st_status = ""
        card_list()
        C.sel = 0
        for i, f in ipairs(C.list or {}) do if f == wp_prev.orig then C.sel = i - 1 break end end
        C.base = C.sel - R
        C.big, C.flip = {}, 0
        local f = C.list[C.sel + 1]
        if f then card_big(f, C.sel, true) end
        card_publish()
        if wp_prev.touched then card_preview() end       -- the wallpaper from before the search comes back on the desktop
    end
    -- A video feed from the field at the foot of the cards (`st_url`): its frame is taken first, which says whether there is a live video at that link at all
    -- (`wpv.src`: yt-dlp finds it in a page); then the cards' try is dropped, so the picker closing does not put a card back over it, and the feed plays.
    -- The speaker at the end of the field: the feed's sound, remembered; a feed that plays is told at once through its socket (mpv's `mute`).
    on("st_sound_toggle", function()
        wpv.sound = not wpv.sound
        fact.st_sound = wpv.sound
        pcall(sys.call, "files.write", "wallpaper-feed.json", { sound = wpv.sound })
        if wpv.sock and (wpv.url(wpv.cur) or wpv.url(C.vid)) then
            -- (a feed started before it had a socket, or by an older Vitreus, cannot be told: it is started again with its sound as now asked)
            run("test", { "-S", wpv.sock }, function(_, code)
                if code == 0 then
                    exec_on_desktop("printf '%s\\n' '{\"command\":[\"set_property\",\"mute\"," .. (wpv.sound and "false" or "true") .. "]}' | socat - UNIX-CONNECT:'" .. wpv.sock .. "'")
                elseif wpv.url(wpv.cur) and not C.vid then
                    wpv.settle(wpv.cur)
                end
            end)
        end
    end)
    on("st_play", function()
        C.field_enter = (C.field_enter or 0) + 1
        local fe = C.field_enter
        after(400, function() if C.field_enter == fe then C.field_enter = nil end end)
        local u = (text.st_url or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if u == "" then if C.S then C.leave() end return end
        if not C.is_link(u) then C.search(u) return end
        if not u:match("^%a[%w+.-]*://") then u = "https://" .. u end      -- "example.com/feed"
        C.st = (C.st or 0) + 1
        local mine, dots = C.st, 0
        local function tick()
            if C.st ~= mine then return end
            text.st_status = tr("Finding the video") .. string.rep(".", dots % 4)
            dots = dots + 1
            after(350, tick)
        end
        tick()
        -- the player starts as soon as the video is found, while its frame is still being taken; the wallpaper change below then leaves it running
        local early = false
        wpv.early = wpv.early or {}
        wpv.early[u] = function()
            if C.st ~= mine then return end
            early = true
            wpv.keep = u
            exec_on_desktop("pkill -9 -x mpvpaper; " .. wpv.launch(u))
        end
        wpv.src(u, function(src)
            if wpv.early then wpv.early[u] = nil end
            if C.st ~= mine then return end
            C.st = C.st + 1
            if not src then
                -- (found but no frame: the player started early goes, and the wallpaper there was plays again)
                if early then wpv.keep = nil; wpv.settle(wpv.cur, false) end
                text.st_url = ""                 -- (the field empties: a dead link is not left in it)
                text.st_status = tr("No video at that link (offline, private, or not a video)")
                local gone = C.st
                after(6000, function() if C.st == gone then text.st_status = "" end end)
                return
            end
            text.st_status = ""
            text.st_url = ""
            if not wpv.url(wp_cur) then wpv.before = wp_cur end
            if fact.wp_picker_open then
                C.tok = C.tok + 1                -- a card's try still waiting is dropped
                wp_prev.touched, wp_prev.cancel, wp_prev.on, wp_prev.shown = false, false, false, nil
                C.vid = nil
                fact.wp_picker_leaving = true
                after(350, function() fact.wp_picker_open = false end)
                after(1800, function() fact.wp_picker_leaving = false end)
            end
            wp_apply(u)
        end)
    end)

    -- Opened on the focused monitor only, like the panels (`panel_scr`, logic/panel_monitor.luau): the shared fact alone opened it on every screen.
    on("wp_picker_toggle", function()
        local function go(opening)
            if opening then fact.wp_picker_leaving = false; set_panel("none"); if G.laid then build() end end
            fact.wp_picker_open = opening
            if opening then cards_open() else cards_close() end          -- after the fact: the thumbnails are only made while the picker is open; and a close from here (Super+B) is not seen by the fact's handler
        end
        if here_toggle then here_toggle(function() return fact.wp_picker_open == true end, go) else go(not fact.wp_picker_open) end
    end)

    -- A hexagon was pressed: its wallpaper blooms out of it. `wp_picker_px`, `wp_picker_py` are where it is on the screen, from the
    -- bottom left, which is where awww counts from. Then the tray leaves, and the desktop is what is left.
    on("wp_picker_pick", function(i)
        local f = G.files and G.files[i + 1]
        if not f then return end
        wp_prev.on, wp_prev.touched = false, false          -- a hexagon was chosen: whatever the cards were showing is not kept or put back
        local px, py = math.floor((fact.wp_picker_px or 0) + 0.5), math.floor((fact.wp_picker_py or 0) + 0.5)
        local mh = tonumber(fact.mon_h) or 1080
        wp_apply(f, { "--transition-type", "grow", "--transition-pos", px .. "," .. py, "--transition-duration", "1.6",
                      "--transition-fps", "60", "--transition-step", "60" }, function()
            -- Only now does the tray leave: before, the desktop would show the old wallpaper while it is being made ready.
            fact.wp_picker_leaving = true
            after(350, function() fact.wp_picker_open = false end)
            -- `leaving` stays up until the tray has shut: its opacity is `show` times `veil`, so letting `veil` go back to 1 while `show` is still
            -- on its way to 0 brings the tray back for a moment. Opening it again puts it back (see wp_picker_toggle).
            after(1800, function() fact.wp_picker_leaving = false end)
        end, { x = px, y = mh - py })           -- the dissolve counts from the top left; awww's position counts from the bottom
    end)
    -- Random: any wallpaper, from the middle of the screen.
    on("wp_picker_random", function()
        local f = wp_random_pick()
        if not f then return end
        wp_prev.on, wp_prev.touched = false, false
        local mh = tonumber(fact.mon_h) or 1080
        wp_apply(f, { "--transition-type", "grow", "--transition-pos", "center", "--transition-duration", "1.6",
                      "--transition-fps", "60", "--transition-step", "60" }, function()
            fact.wp_picker_leaving = true
            after(350, function() fact.wp_picker_open = false end)
            -- `leaving` stays up until the tray has shut: its opacity is `show` times `veil`, so letting `veil` go back to 1 while `show` is still
            -- on its way to 0 brings the tray back for a moment. Opening it again puts it back (see wp_picker_toggle).
            after(1800, function() fact.wp_picker_leaving = false end)
        end, { x = math.floor(mh * 16 / 9 / 2), y = math.floor(mh / 2) })
    end)
end)()


-- ── The workspace overview ───────────────────────────────────────────────────────────────────────────────────────────
-- A card for each of the five workspaces, and on it a live picture of each of its windows. The pictures come from pleamar's `thumbnails`
-- service (the compositor's own copy of each window, 30 times a second while the overview is open; the scene reads them straight from
-- the service into `wthumbs`, so the logic never touches a frame). `ovw` is built in the same order as that list: slot n is thumbnail n, and
-- it says which workspace the window is on, where it lies in that workspace's grid and what it is called (from `hyprctl clients`, matched to
-- the service's windows by app and title). A window the compositor is not drawing (another workspace) keeps its last picture; one that has
-- never been seen shows its icon. Pictures are asked for (`thumbnails.want`) for a moment after arriving on a workspace, so those windows
-- have one for the next time, and live (`thumbnails.live`) for as long as the overview is open.
;(function()
    local PER = 9
    local addrs = {}
    local open = false
    local last_sig = ""
    local TH = {}                            -- the service's windows, in its order: { id, title, app, picture, stale }
    local TH_sig = ""
    local clients = {}                       -- the windows as last read from `hyprctl clients`; a move edits this at once, so its card does not wait for Hyprland
    local mv_gen = 0                         -- which drop `moving` is for
    local moving = false                     -- a window was dropped on another workspace and Hyprland has not caught up: do not read the old place back yet
    local front_ids = {}                     -- the service ids of the windows on the workspace in front
    local last_open = false                  -- what `set_open` last did

    -- The windows on the five workspaces, each matched to its entry in the service's list (by app and title; then by app alone).
    local function match()
        local per = { {}, {}, {}, {}, {} }
        local elsewhere = 0
        for _, w in ipairs(clients) do
            if w.mapped == "1" then
                local id = tonumber((w.workspace or ""):match("^(-?%d+)")) or 0
                if id >= 1 and id <= 5 then table.insert(per[id], w) else elsewhere = elsewhere + 1 end
            end
        end
        local taken = {}
        local function find(w, strict)
            local class, title = (w.class or ""):lower(), w.title or ""
            for t, e in ipairs(TH) do
                if not taken[t] and (e.app or ""):lower() == class and (not strict or (e.title or "") == title) then return t end
            end
        end
        local by = {}                        -- thumbnail index -> { w, ws }
        local front = tonumber(fact["ws.active"]) or 1
        front_ids = {}
        for id = 1, 5 do
            -- In a fixed order, so that windows do not swap places as you use them.
            table.sort(per[id], function(a, b) return (a.addr or "") < (b.addr or "") end)
            for k, w in ipairs(per[id]) do
                local t = find(w, true) or find(w, false)
                if t then
                    taken[t] = true
                    if k <= PER then by[t] = { w = w, ws = id, k = k, n = math.min(#per[id], PER) } end
                    if id == front and TH[t].id then front_ids[#front_ids + 1] = TH[t].id end
                end
            end
        end
        return per, by, elsewhere
    end

    local function render()
        local per, by, elsewhere = match()
        local rows, sig = {}, {}
        addrs = {}
        for id = 1, 5 do fact["ov_cnt." .. (id - 1)] = #per[id] end
        fact.ov_else = elsewhere
        for slot = 1, 45 do
            local m = by[slot]
            if m then
                local w = m.w
                local class = (w.class or ""):lower()
                local title = w.title
                if title == nil or title == "" then title = (w.class ~= nil and w.class ~= "") and w.class or "Window" end
                local gc = m.n <= 1 and 1 or (m.n <= 4 and 2 or 3)
                local gr = math.max(1, math.ceil(m.n / gc))
                local e = TH[slot]
                rows[slot] = { ws = m.ws - 1, gx = (m.k - 1) % gc, gy = math.floor((m.k - 1) / gc), gc = gc, gr = gr, title = title,
                               active = w.focusHistoryID == "0", used = true, icon = apps_by_class[class] or class, snap = (e.picture or "") ~= "" }
                addrs[slot] = w.addr
            else
                rows[slot] = { ws = 0, gx = 0, gy = 0, gc = 1, gr = 1, title = "", active = false, used = false, icon = "application-x-executable", snap = false }
            end
            local r = rows[slot]
            sig[slot] = r.ws .. "," .. r.gx .. "," .. r.gy .. "," .. r.gc .. "," .. r.gr .. "|" .. r.title .. "|" .. tostring(r.active) .. "|" .. tostring(r.used) .. "|" .. tostring(r.snap) .. "|" .. r.icon
        end
        local joined = table.concat(sig, "\n")
        if joined ~= last_sig then
            last_sig = joined
            model.ovw = rows
        end
    end
    local function read_clients(fn)
        run("hyprctl", { "clients" }, function(out, code)
            if code ~= 0 then return end
            clients = parse_clients(out)
            if fn then fn() end
        end)
    end
    local function refresh()
        if moving then return end
        read_clients(function() if open and not moving then render() end end)
    end

    -- The service's list: a change in which windows there are (or in whether they have a picture) rebuilds the cards; a new frame does not.
    sys.watch("thumbnails", function(t)
        local list = (type(t) == "table" and t.list) or {}
        local parts = {}
        for i, e in ipairs(list) do parts[i] = (e.id or "") .. "|" .. (e.app or "") .. "|" .. (e.title or "") .. "|" .. ((e.picture or "") ~= "" and "1" or "0") end
        local s = table.concat(parts, "\n")
        TH = list
        tpx.thumbs(list)
        if s ~= TH_sig then
            TH_sig = s
            if open then render() end
        end
    end)

    -- Pictures of the windows on the workspace in front, for a moment: so each has one when its workspace is not in front.
    local want_gen = 0
    local last_front = { sig = "", at = 0 }                              -- the windows last copied this way, and when
    local function want_front(ms)
        if open then return end
        want_gen = want_gen + 1
        local g = want_gen
        read_clients(function()
            if g ~= want_gen or open then return end                     -- a newer ask came while this one read: that one decides
            match()
            if #front_ids == 0 then return sys.call("thumbnails.want") end   -- nothing here to copy: let go of the last workspace's windows
            -- The same windows copied less than a minute ago: their pictures are fresh enough (the overview, opened, makes them live anyway).
            -- Something that hides the desktop behind an empty workspace and gives it back (a full-screen launcher opened and shut, again
            -- and again) brought you back here each time, and each time every window was copied again for a second and a half.
            local sig = table.concat(front_ids, ",")
            -- Still let go: an earlier ask's let-go was cancelled by this one (want_gen), so whatever it still holds is let go here.
            if sig == last_front.sig and os.time() - last_front.at < 60 then return sys.call("thumbnails.want") end
            last_front = { sig = sig, at = os.time() }
            THUMB_UNTIL = os.time() + math.ceil(ms / 1000) + 4           -- these captures are ours: the screen-sharing light ignores them
            sys.call("thumbnails.want", front_ids)
            after(ms,function() if g == want_gen and not open then sys.call("thumbnails.want") end end)
        end)
    end

    -- Opening and closing: live pictures while it is open. Called from the scene's own changes (the bar button, a press outside) through the
    -- fact, and from `ov_toggle` below: a change the logic makes itself is not told back to it.
    local function set_open(v)
        if v == open and v == last_open then return end
        open = v
        last_open = v
        if v then
            want_gen = want_gen + 1
            last_sig = ""
            THUMB_UNTIL = os.time() + 86400                              -- live pictures all the while it is open
            sys.call("thumbnails.live", "all")
            refresh()
        else
            THUMB_UNTIL = os.time() + 4
            sys.call("thumbnails.live")
            if tpx.open then tpx.sig = "\0"; tpx.sync() end             -- the Apps tab is open: its windows stay live
            want_front(1200)
        end
    end
    on("fact:ov_open", function(v) set_open(v == 1 or v == true) end)
    every(1000, function() if open then refresh() end end)
    -- Arriving on a workspace: its windows are copied a moment later, when the switch has settled.
    local was_front = nil
    sys.watch("workspaces", function(w)
        if was_front ~= nil and w.active ~= was_front then after(700, function() want_front(1500) end) end
        was_front = w.active
    end)
    after(4000, function() want_front(2000) end)
    on("ov_toggle", function()
        -- niri has an overview of its own, and pleamar-wm too (Super+Tab): the button and the launcher toggle that one. (niri was taken for
        -- pleamar-wm, and the order went to a window-manager scene that is not there.)
        if on_niri then run("niri", { "msg", "action", "toggle-overview" }, function() end) return end
        if not on_hyprland then
            wm_get("overview", function(v) wm_say("fact overview " .. (v == 1 and "false" or "true")) end)
            return
        end
        if fact.ov_open then
            fact.ov_open = false
            set_open(false)
            return
        end
        fact.wp_picker_open = false
        if wp_prev.close then wp_prev.close() end
        if tostring(fact.panel) ~= "none" then fact.panel = "none" end
        fact.ov_open = true
        set_open(true)
        read_clients(render)
    end)
    -- A window dropped on a column: move it to that workspace, and keep the overview open.
    on("ov_move", function(n)
        local col = fact.ov_col
        local addr = addrs[n + 1]
        local ws = math.floor((tonumber(col) or -1) + 1)
        if not addr or ws < 1 or ws > 5 then return end
        -- The card goes to its new workspace now, and what Hyprland says is not read back until it has done it (otherwise the card shows on the old
        -- workspace again for a moment, until the next read).
        -- (which move this is: two drops within a second and a half, and the first one's timers let go of `moving` while the second was on its way)
        mv_gen = mv_gen + 1
        local mine = mv_gen
        moving = true
        for _, w in ipairs(clients) do
            if w.addr == addr then w.workspace = tostring(ws) end
        end
        render()
        run("hyprctl", { "dispatch", string.format('hl.dsp.window.move({ workspace = %d, follow = false, window = "address:0x%s" })', ws, addr) }, function()
            after(250, function() if mine == mv_gen then moving = false; refresh() end end)
        end)
        after(1500, function() if mine == mv_gen then moving = false end end)         -- whatever happens, the overview does not stay frozen
    end)
    on("ov_focus", function(n)
        local addr = addrs[n + 1]
        if addr then after(250, function() focus_window(addr) end) end       -- once the overview has let go (see `ov_go`)
    end)
end)()

-- monitor height: see logic/monitor_height.luau
require("logic/monitor_height")()

-- capture power: see logic/capture_power.luau
require("logic/capture_power")(set_panel)
-- the Capture window's recent screenshots: see logic/capture_recent.luau
require("logic/capture_recent")(with_dirs, set_panel)

-- The authentication dialog. Vitreus is this session's polkit agent: `bin/vitreus-polkit-agent` (started here) registers with
-- polkit, and when something asks for admin rights it sets `pk_open` and the dialog's texts in the scene. The scene handles the
-- dialog's own keys and buttons itself (Enter sets `pk_go`, Cancel and Escape close it), and the agent watches those facts and
-- reads the password out of the scene's `pk_pw` field itself (never through a command line). Nothing in this file is needed for
-- that: it only starts the agent. If another agent already holds the session (polkit-gnome, hyprpolkitagent...), ours says so and
-- ends, and that one keeps answering.
;(function()
    -- When the logic is read in again, the old logic's agent is still registered for a moment: the new one steps aside (it ends with 1) and
    -- then the old one goes with its logic, leaving no agent at all. So one that stepped aside tries again a little later, a few times.
    local tries = 0
    local function start()
        spawn("vitreus-polkit-agent", { "--scene", "vitreus" },
            function(line) log("polkit agent:", line) end,
            function(_, code)
                log("polkit agent ended:", code)
                tries = tries + 1
                if code == 1 and tries <= 3 then after(3000 * tries, start) end
            end)
    end
    start()
end)()

-- Settings > System monitor. `bin/vitreus-sysmon` prints what the machine is doing once a second (as a line of JSON); it is started when
-- that page is showing and stopped (asked to, with "term": a plain kill would leave a zombie, as it did with cava) when it is not, so
-- nothing runs while nobody looks. Every line is turned into the facts, texts and models the page reads (see the top of vitreus.plm).
;(function()
    local N = 60
    local hist = {}                       -- the last minute: { cpu, mem, gpu, rx, tx, dr, dw }, raw (rates in bytes a second)
    local proc = nil
    local mounts_cache = {}

    local function clamp(v) return math.max(0, math.min(1, v or 0)) end
    local function size(b)
        b = b or 0
        local units = { "B", "KB", "MB", "GB", "TB", "PB" }
        local i = 1
        while b >= 1024 and i < #units do b = b / 1024; i = i + 1 end
        if i == 1 then return string.format("%d B", b) end
        if b >= 100 then return string.format("%.0f %s", b, units[i]) end
        if b >= 10 then return num_text("%.1f %s", b, units[i]) end
        return num_text("%.2f %s", b, units[i])
    end
    local function rate(b) return size(b) .. "/s" end
    local function kb(v) return size((v or 0) * 1024) end
    local function uptime(s)
        s = s or 0
        local d, h, m = math.floor(s / 86400), math.floor(s % 86400 / 3600), math.floor(s % 3600 / 60)
        if d > 0 then return string.format("%dd %dh", d, h) end
        if h > 0 then return string.format("%dh %dm", h, m) end
        return string.format("%dm", m)
    end

    -- The network card's lines under the graph: the connection (and its signal), the Bluetooth adapter and what is connected to it, and the
    -- address of the interface the traffic goes over. The first two are told by the services; the address is asked of nmcli when the interface changes.
    local LK = { kind = "none", name = "", strength = 0, bt = nil, iface = nil, ip = "" }
    local function link_show()
        -- the dashboard's line between the network's name and its badge: how strong, and the address
        local parts = {}
        if LK.kind == "wifi" then parts[#parts + 1] = string.format("%d%%", LK.strength) end
        if LK.ip ~= "" then parts[#parts + 1] = LK.ip end
        text.sm_netinfo = table.concat(parts, "  ·  ")
        text.sm_link = LK.kind == "wifi" and ((LK.name ~= "" and LK.name or "Wi-Fi") .. string.format("  ·  %d%%", LK.strength))
            or LK.kind == "wired" and tr("Wired  ·  connected") or tr("Not connected")
        local b = LK.bt
        if not b or b.present == false then text.sm_bt = tr("No adapter")
        elseif not b.powered then text.sm_bt = tr("Off")
        else
            local names = {}
            for _, dv in ipairs(b.devices or {}) do if dv.connected then names[#names + 1] = dv.name or dv.address end end
            text.sm_bt = #names > 0 and table.concat(names, ", ") or tr("On  ·  nothing connected")
        end
    end
    sys.watch("network", function(n)
        -- the service gives 0 to 1 in practice (its docs say 0 to 100): both are taken, as the dashboard's bars do
        local s = n.strength or 0
        if s <= 1 then s = s * 100 end
        LK.kind, LK.name, LK.strength = n.kind or "none", n.name or "", math.floor(s + 0.5)
        link_show()
    end)
    sys.watch("bluetooth", function(b) LK.bt = b; link_show() end)
    local function ip_read(iface)
        text.sm_ip = ""
        LK.ip = ""
        link_show()
        if not iface or iface == "" then return end
        run("nmcli", { "-t", "-f", "IP4.ADDRESS", "device", "show", iface }, function(out, code)
            if code ~= 0 or iface ~= LK.iface then return end
            for line in (out or ""):gmatch("[^\n]+") do
                local v = line:match("^IP4%.ADDRESS[^:]*:(.*)$")
                if v then
                    local ip = (v:gsub("\\", ""):gsub("/%d+$", ""))
                    text.sm_ip = ip
                    LK.ip = ip
                    link_show()
                    return
                end
            end
        end)
    end

    local function on_line(line)
        local ok, d = pcall(json.decode, line)
        if not ok or type(d) ~= "table" or not d.cpu then return end
        if d.info then
            text.sm_host = d.info.host or ""
            text.sm_cpu_name = d.info.cpu or ""
            text.sm_kernel = d.info.kernel or ""
            text.sm_user = d.info.user or ""
            text.sm_name = (d.info.name or "") ~= "" and d.info.name or (d.info.user or "")
            if demo_on then text.sm_user = "user"; text.sm_name = "user" end
            text.sm_distro = d.info.distro or ""
            text.sm_avatar = d.info.avatar or ""
            text.sm_face = d.info.face or ""
            fact.sm_has_avatar = (d.info.avatar or "") ~= ""
            text.sm_threads = require("logic/i18n")()("{n} threads", { n = d.info.threads or 0 })
        end

        -- the processor
        local c = d.cpu
        local total = c.total or 0
        fact.sm_cpu = clamp(total / 100)
        text.sm_cpu_txt = string.format("%d%%", math.floor(total + 0.5))
        local sum, n = 0, 0
        for _, f in ipairs(c.mhz or {}) do if f > 0 then sum = sum + f; n = n + 1 end end
        local meta = n > 0 and num_text("%.1f GHz", sum / n / 1000) or ""
        for _, t in ipairs(d.temps or {}) do
            if t.l == "CPU package" then meta = (meta ~= "" and (meta .. " · ") or "") .. string.format("%d°C", math.floor(t.c + 0.5)); break end
        end
        text.sm_cpu_meta = meta
        if c.load then text.sm_load = num_text("%.2f  %.2f  %.2f", c.load[1] or 0, c.load[2] or 0, c.load[3] or 0) end
        text.sm_uptime = uptime(d.up)
        local cores = {}
        for i, p in ipairs(c.cores or {}) do cores[i] = { pct = clamp(p / 100) } end
        model.sm_core = cores

        -- memory
        local m = d.mem or {}
        local mt = math.max(m.total or 1, 1)
        fact.sm_mem_f = clamp((m.used or 0) / mt)
        fact.sm_cache_f = clamp((m.cache or 0) / mt)
        text.sm_mem_pct = string.format("%d%%", math.floor(clamp((m.used or 0) / mt) * 100 + 0.5))
        text.sm_mem_total = require("logic/i18n")()("{size} installed", { size = kb(m.total) })
        text.sm_mem_used = kb(m.used)
        text.sm_mem_cache = kb(m.cache)
        text.sm_mem_free = kb(m.free)
        fact.sm_swap_f = (m.swap_total or 0) > 0 and clamp((m.swap_used or 0) / m.swap_total) or 0
        text.sm_swap_txt = (m.swap_total or 0) > 0 and require("logic/i18n")()("{used} of {total}", { used = kb(m.swap_used), total = kb(m.swap_total) }) or tr("none")

        -- the graphics card
        local g = d.gpu
        fact.sm_gpu_on = g ~= nil
        if g then
            fact.sm_gpu_f = clamp((g.util or 0) / 100)
            fact.sm_vram_f = (g.mem_total or 0) > 0 and clamp((g.mem_used or 0) / g.mem_total) or 0
            fact.sm_pw_f = (g.power_max or 0) > 0 and clamp((g.power or 0) / g.power_max) or 0
            text.sm_gpu_name = g.name or ""
            text.sm_gpu_txt = string.format("%d%%", math.floor((g.util or 0) + 0.5))
            text.sm_gpu_vram = (g.mem_total or 0) > 0 and num_text("%.1f / %.1f GB", (g.mem_used or 0) / 1024, g.mem_total / 1024) or ""
            text.sm_gpu_power = (g.power_max or 0) > 0 and string.format("%.0f / %.0f W", g.power or 0, g.power_max) or "—"
            text.sm_gpu_temp = g.temp and string.format("%d°C", math.floor(g.temp + 0.5)) or "—"
            text.sm_gpu_fan = g.fan and string.format("%d%%", math.floor(g.fan + 0.5)) or "—"
            text.sm_gpu_clock = g.clock and string.format("%d MHz", math.floor(g.clock + 0.5)) or "—"
        end

        -- the network and the drives
        local nt = d.net or {}
        text.sm_iface = nt.iface or ""
        if nt.iface ~= LK.iface then LK.iface = nt.iface; ip_read(nt.iface) end
        text.sm_rx_txt = rate(nt.rx)
        text.sm_tx_txt = rate(nt.tx)
        text.sm_rx_total = require("logic/i18n")()("{size} received", { size = size(nt.rx_total) })
        text.sm_tx_total = require("logic/i18n")()("{size} sent", { size = size(nt.tx_total) })
        local dk = d.disk or {}
        text.sm_dr_txt = rate(dk.read)
        text.sm_dw_txt = rate(dk.write)
        local mts = {}
        for i, mo in ipairs(dk.mounts or {}) do
            mts[i] = { name = mo.m, info = require("logic/i18n")()("{used} of {total}", { used = size(mo.used), total = size(mo.total) }), pct = clamp(mo.total > 0 and mo.used / mo.total or 0) }
        end
        if #mts > 0 or #mounts_cache == 0 then mounts_cache = mts end
        model.sm_mnt = mounts_cache

        -- temperatures and fans
        local tmps = {}
        for i, t in ipairs(d.temps or {}) do
            tmps[i] = { label = t.l, txt = string.format("%d°C", math.floor(t.c + 0.5)), f = clamp((t.c - 25) / 70), heat = clamp((t.c - 70) / 25) }
        end
        model.sm_tmp = tmps
        local fans = {}
        for _, f in ipairs(d.fans or {}) do fans[#fans + 1] = string.format("%s %d rpm", f.l or tr("Fan"), f.rpm or 0) end
        text.sm_fans = #fans > 0 and table.concat(fans, "   ·   ") or ""

        -- the busiest programs
        local prs = {}
        for i, p in ipairs(d.procs or {}) do
            prs[i] = { name = p.n, cpu = clamp((p.cpu or 0) / 100), cpu_txt = num_text("%.1f%%", p.cpu or 0), mem_txt = num_text("%.1f%%", p.mem or 0) }
        end
        model.sm_proc = prs

        -- the last minute of it: rates are drawn against the biggest one in view
        hist[#hist + 1] = { cpu = clamp(total / 100), mem = clamp((m.used or 0) / mt), gpu = g and clamp((g.util or 0) / 100) or 0,
                            rx = nt.rx or 0, tx = nt.tx or 0, dr = dk.read or 0, dw = dk.write or 0 }
        if #hist > N then table.remove(hist, 1) end
        local mx_net, mx_dk = 50 * 1024, 1024 * 1024
        for _, h in ipairs(hist) do
            mx_net = math.max(mx_net, h.rx, h.tx)
            mx_dk = math.max(mx_dk, h.dr, h.dw)
        end
        local rows = {}
        for i, h in ipairs(hist) do
            rows[i] = { cpu = h.cpu, mem = h.mem, gpu = h.gpu, rx = h.rx / mx_net, tx = h.tx / mx_net, dr = h.dr / mx_dk, dw = h.dw / mx_dk }
        end
        model.sm_hist = rows
    end

    local function refresh()
        -- The page, or the dashboard's System tile (pages/dashboard.plm).
        local want = (fact.panel == "settings" and fact.set_page == "pg_sys") or fact.dash_open == true
            or (fact.panel == "calendar" and fact.dash_tab == "dtab_sys")      -- the calendar drawer's System tab (pages/systab.plm)
        if want and not proc then
            hist = {}
            local mine
            mine = spawn("vitreus-sysmon", {}, function(line) if proc == mine then on_line(line) end end,
                function() if proc == mine then proc = nil end end)
            proc = mine
        elseif not want and proc then
            kill(proc, "term")
            proc = nil
        end
    end
    -- (`ui_gen`, vitreus.plm: the panel, the page or the tab changed, also when the logic changed it, which `fact:panel` does not tell: the feed
    -- kept running once a second after a key bind or the overview took the panel away)
    on("fact:ui_gen", refresh)
    on("fact:dash_open", refresh)
    refresh()
end)()

-- lockscreen: see logic/lockscreen.luau
require("logic/lockscreen")(key, with_dirs)

-- clock: see logic/clock.luau
require("logic/clock")()

-- Settings > VPN. NetworkManager owns the profiles (WireGuard ones, and the ones a VPN plugin such as OpenVPN makes), and this page
-- drives it through nmcli: the list, connect / disconnect, delete, and three ways to add one (a WireGuard form, an OpenVPN form, or a
-- .conf / .ovpn file). nmcli's `-t` output escapes ":" and "\"; its error text goes to stderr, which `run` does not give back, so a
-- failure is explained from nmcli's exit code. Profiles are named by UUID: two can share a name.
;(function()
    local MAX = 8
    local profs, kinds, ips = {}, {}, {}
    local home = ""
    local working = false
    local arm = nil
    local want_ip = nil
    -- NordVPN: its own CLI and daemon (NordLynx), not NetworkManager, so it is a card of its own (`vpn_nord` shows it once `nordvpn` is found).
    local nord = { have = false, on = false, country = "", city = "", host = "", ip = "", tech = "" }

    run("printenv", { "HOME" }, function(out) home = ((out or ""):gsub("%s+$", "")) end)

    local function terse(line)
        local f, cur, i = {}, {}, 1
        while i <= #line do
            local c = line:sub(i, i)
            if c == "\\" then cur[#cur + 1] = line:sub(i + 1, i + 1); i = i + 2
            elseif c == ":" then f[#f + 1] = table.concat(cur); cur = {}; i = i + 1
            else cur[#cur + 1] = c; i = i + 1 end
        end
        f[#f + 1] = table.concat(cur)
        return f
    end

    local function nm(args, done) run("nmcli", args, done) end
    local NM_CODE = {
        [2] = "NetworkManager did not accept those settings (for OpenVPN, is the networkmanager-openvpn plugin installed?)",
        [3] = "it took too long",
        [4] = "the connection could not be started: check the keys, the endpoint and the password",
        [5] = "it could not be disconnected",
        [7] = "it could not be deleted",
        [8] = "NetworkManager is not running",
        [10] = "NetworkManager has no such profile",
    }

    local function trim(s) return ((s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
    local function say(msg) text.vpn_msg = msg or "" end
    local function why(_, code) return NM_CODE[code] and tr(NM_CODE[code]) or require("logic/i18n")()("nmcli failed with code {code}", { code = tostring(code) }) end
    local function set_working(v) working = v; fact.vpn_busy = v end

    local function kind_label(p)
        if p.type == "wireguard" then return "WireGuard" end
        local k = kinds[p.uuid]
        if k == nil then return "VPN" end
        return k
    end

    local function render()
        local active
        for _, p in ipairs(profs) do if p.active and not active then active = p end end
        fact.vpn_count = #profs
        fact.vpn_on = active ~= nil
        if active then
            text.vpn_title = active.name
            local sub = kind_label(active)
            if ips[active.uuid] and ips[active.uuid] ~= "" then sub = sub .. " · " .. ips[active.uuid] end
            text.vpn_sub = sub
        else
            text.vpn_title = tr("Not connected")
            text.vpn_sub = #profs == 0 and tr("No profiles yet: add one below") or tr("Pick a profile to connect")
        end
        if nord.on and active then           -- both at once: the card names both, and its Disconnect ends both (`vpn_down`)
            text.vpn_title = require("logic/i18n")()("NordVPN + {name}", { name = active.name })
            text.vpn_sub = tr("Two VPNs connected: Disconnect ends both")
        elseif nord.on then
            fact.vpn_on = true
            text.vpn_title = "NordVPN"
            text.vpn_sub = nord.country .. (nord.ip ~= "" and (" · " .. nord.ip) or "")
        end
        for i = 0, MAX - 1 do
            local p = profs[i + 1]
            fact["vpn_r." .. i .. ".on"] = p ~= nil
            if p then
                text["vpn_r." .. i .. ".name"] = p.name
                text["vpn_r." .. i .. ".sub"] = kind_label(p)
                fact["vpn_r." .. i .. ".active"] = p.active
            else
                fact["vpn_r." .. i .. ".active"] = false
            end
        end
    end
    table.insert(lang_hooks, render)          -- (the card's words are written on a change, not on every open)

    local function learn_kinds()
        for _, p in ipairs(profs) do
            if p.type ~= "wireguard" and kinds[p.uuid] == nil then
                kinds[p.uuid] = "VPN"
                nm({ "-g", "vpn.service-type", "connection", "show", "uuid", p.uuid }, function(out, code)
                    local s = trim(out)
                    if code == 0 and s ~= "" then
                        local last = s:match("([^.]+)$") or s
                        kinds[p.uuid] = last == "openvpn" and "OpenVPN" or last
                        render()
                    end
                end)
            end
        end
    end

    local function learn_ip(p)
        if not p or want_ip == p.uuid then return end
        want_ip = p.uuid
        nm({ "-g", "IP4.ADDRESS", "connection", "show", "uuid", p.uuid }, function(out, code)
            ips[p.uuid] = code == 0 and (trim(out):match("[^\n]+") or "") or ""
            render()
        end)
    end

    -- ── NordVPN ───────────────────────────────────────────────────────────────────────────────────────────
    -- `nordvpn status` / `connect [country or city]` / `disconnect`. Its output draws a spinner with carriage returns: each line is taken
    -- after its last \r. Its errors come on stdout, so the last line it printed is what is said when it fails.
    local function nord_lines(out)
        local lines = {}
        for raw in ((out or ""):gsub("\27%[[%d;]*%a", "") .. "\n"):gmatch("([^\n]*)\n") do
            local l = trim(raw:match("([^\r]*)$") or raw)
            if l ~= "" and not l:match("^[%-\\|/]+$") then lines[#lines + 1] = l end
        end
        return lines
    end
    local function nord_render()
        fact.vpn_nord = nord.have
        fact.vpn_nd_on = nord.on
        if not nord.have then return end
        if nord.on then
            text.vpn_nd_title = nord.country .. (nord.city ~= "" and (", " .. nord.city) or "")
            text.vpn_nd_sub = nord.host .. (nord.ip ~= "" and (" · " .. nord.ip) or "")
        elseif nord.err then
            text.vpn_nd_title = tr("Not ready")
            text.vpn_nd_sub = nord.err
        else
            text.vpn_nd_title = tr("Disconnected")
            text.vpn_nd_sub = tr("Quick connect picks the fastest server; or type a country or city")
        end
        text.vpn_nd_note = nord.tech
    end
    table.insert(lang_hooks, nord_render)
    local function nord_refresh()
        -- Only where NordVPN is installed: a command that is not there still answers with text, so it is looked for first.
        run("which", { "nordvpn" }, function(_, found)
        if found ~= 0 then nord.have = false; nord.on = false; nord_render(); render(); return end
        run("nordvpn", { "status" }, function(out, code)
            if code ~= 0 and (out or "") == "" then nord.have = false; nord.on = false; nord_render(); render(); return end
            nord.have = true
            local f = {}
            for _, l in ipairs(nord_lines(out)) do
                local k, v = l:match("^([%w%s%-]+):%s*(.*)$")
                if k then f[k:lower()] = v end
            end
            local all = table.concat(nord_lines(out), " "):lower()
            nord.err = nil
            if all:match("permission denied") then nord.err = tr("Permission denied: log out and in again (the nordvpn group)")
            elseif all:match("not logged in") then nord.err = tr("Not logged in: run `nordvpn login` in a terminal") end
            nord.on = (f["status"] or ""):lower() == "connected"
            nord.country, nord.city = f["country"] or "", f["city"] or ""
            nord.host, nord.ip = f["hostname"] or "", f["ip"] or ""
            local t = (f["current technology"] or f["current protocol"] or ""):upper()          -- (newer CLIs call it the protocol)
            if t ~= "" then nord.tech = t == "NORDLYNX" and "NordLynx" or t end
            nord_render()
            render()
        end)
        end)
    end
    local function nord_run(args, label, after_fn)        -- `after_fn`: run once it has finished (the status card's Disconnect, with a profile up too)
        if working then return end
        set_working(true)
        say(label)
        run("nordvpn", args, function(out, code)
            set_working(false)
            local lines = nord_lines(out)
            local last = lines[#lines] or ""
            if code ~= 0 then say(require("logic/i18n")()("NordVPN: {message}", { message = last ~= "" and last or require("logic/i18n")()("failed with code {code}", { code = tostring(code) }) }))
            elseif args[1] == "connect" then say(last ~= "" and last or tr("Connected."))
            else say("") end
            nord_refresh()
            if after_fn then after_fn() end
        end)
    end
    local function nord_go()
        local q = trim(text.vpn_nd_q)
        if q == "" then nord_run({ "connect" }, tr("Connecting NordVPN to the fastest server…")) return end
        nord_run({ "connect", (q:gsub("%s+", "_")) }, require("logic/i18n")()("Connecting NordVPN to {place}…", { place = q }))
    end
    on("vpn_nd_quick", function() nord_run({ "connect" }, tr("Connecting NordVPN to the fastest server…")) end)
    on("vpn_nd_go", nord_go)
    on("submit:vpn_nd_q", nord_go)
    on("vpn_nd_down", function() nord_run({ "disconnect" }, tr("Disconnecting NordVPN…")) end)
    -- what technology it uses, once (`nordvpn settings`), for the card's corner while it is not connected
    run("nordvpn", { "settings" }, function(out)
        for _, l in ipairs(nord_lines(out)) do
            local t = l:match("^Technology:%s*(%S+)") or l:match("^Protocol:%s*(%S+)")
            if t then nord.tech = t:upper() == "NORDLYNX" and "NordLynx" or t end
        end
        if nord.have then nord_render() end
    end)

    local function refresh()
        nord_refresh()
        nm({ "-t", "-f", "NAME,UUID,TYPE,ACTIVE", "connection", "show" }, function(out, code)
            if code ~= 0 then
                profs = {}
                render()
                text.vpn_sub = tr("NetworkManager did not answer")
                return
            end
            local list = {}
            for line in (out or ""):gmatch("[^\n]+") do
                local f = terse(line)
                if #f >= 4 and (f[3] == "wireguard" or f[3] == "vpn") then
                    list[#list + 1] = { name = f[1], uuid = f[2], type = f[3], active = f[4] == "yes" }
                end
            end
            -- connected first, then by name
            table.sort(list, function(a, b)
                if a.active ~= b.active then return a.active end
                return a.name:lower() < b.name:lower()
            end)
            profs = list
            local active
            for _, p in ipairs(profs) do if p.active and not active then active = p end end
            if not active then want_ip = nil end
            render()
            learn_kinds()
            learn_ip(active)
        end)
    end

    local function arm_clear() arm = nil; fact.vpn_arm = -1 end

    on("vpn_refresh", refresh)

    local function toggle(i)
        local p = profs[i + 1]
        if not p or working then return end
        arm_clear()
        set_working(true)
        say(p.active and require("logic/i18n")()("Disconnecting {name}…", { name = p.name }) or require("logic/i18n")()("Connecting {name}…", { name = p.name }))
        nm({ "connection", p.active and "down" or "up", "uuid", p.uuid }, function(out, code)
            set_working(false)
            local w = why(out, code)
            local msg = p.active and require("logic/i18n")()("Could not disconnect: {why}", { why = w })
                or require("logic/i18n")()("Could not connect: {why}", { why = w })
            say(code == 0 and "" or msg)
            refresh()
        end)
    end
    on("vpn_toggle", toggle)
    on("vpn_down", function()
        local up
        for i, p in ipairs(profs) do if p.active then up = i - 1; break end end
        if nord.on then nord_run({ "disconnect" }, tr("Disconnecting NordVPN…"), up and function() toggle(up) end) return end
        if up then return toggle(up) end
    end)

    on("vpn_arm_ask", function(i)
        local p = profs[i + 1]
        if not p then return end
        if arm == p.uuid then arm_clear() else arm = p.uuid; fact.vpn_arm = i end
    end)

    on("vpn_delete", function(i)
        local p = profs[i + 1]
        arm_clear()
        if not p or working then return end
        set_working(true)
        nm({ "connection", "delete", "uuid", p.uuid }, function(out, code)
            set_working(false)
            say(code == 0 and require("logic/i18n")()("Deleted {name}.", { name = p.name }) or require("logic/i18n")()("Could not delete: {why}", { why = why(out, code) }))
            refresh()
        end)
    end)

    -- After an import or add: give the new profile the name the user typed, then say how it went.
    local function added(out, code, label, rename)
        set_working(false)
        if code ~= 0 then say(require("logic/i18n")()("Could not add it: {why}", { why = why(out, code) })) return end
        local uuid = (out or ""):match("%(([%x%-]+)%)")
        local function done()
            say(require("logic/i18n")()("Added {name}.", { name = label }))
            refresh()
        end
        if rename and uuid and rename ~= "" then
            nm({ "connection", "modify", "uuid", uuid, "connection.id", rename }, function() done() end)
        else
            done()
        end
    end

    local function ifname_of(name)
        local s = name:gsub("[^%w_%-]", "-"):gsub("%-+", "-"):gsub("^%-", ""):gsub("%-$", "")
        if s == "" then s = "vpn" end
        return s:sub(1, 15)
    end

    local function data_dir()
        return cava_conf and cava_conf:match("^(.*)/cava%.conf$") or nil
    end

    -- Both WireGuard paths end here: a wg-quick file in the shell's folder (only the user may read it), imported and removed.
    local function import_conf(path, label, rename, temp, kind, file)
        set_working(true)
        say(require("logic/i18n")()("Adding {name}…", { name = label }))
        local function finish(out, code)
            if temp then pcall(sys.call, "files.remove", file) end
            added(out, code, label, rename)
        end
        local function go() nm({ "connection", "import", "type", kind, "file", path }, finish) end
        if temp then run("chmod", { "600", path }, function() go() end) else go() end
    end

    local function clean_path(p)
        p = trim(p)
        if p:sub(1, 2) == "~/" then p = home .. p:sub(2) end
        return p
    end

    on("vpn_import", function()
        if working then return end
        local path = clean_path(text.vpn_file)
        if path == "" then say(tr("Type the path of a .conf or .ovpn file.")) return end
        local kind = path:lower():match("%.conf$") and "wireguard" or (path:lower():match("%.ovpn$") and "openvpn" or nil)
        if not kind then say(tr("That is not a .conf (WireGuard) or .ovpn (OpenVPN) file.")) return end
        run("stat", { path }, function(_, code)
            if code ~= 0 then say(require("logic/i18n")()("No file there: {path}", { path = path })) return end
            import_conf(path, path:match("([^/]+)$"), nil, false, kind, nil)
            text.vpn_file = ""
        end)
    end)

    local function b64(s) return s:match("^[A-Za-z0-9+/]+=?$") ~= nil and #s == 44 end

    on("vpn_add_wg", function()
        if working then return end
        local name, addr = trim(text.vpnw_name), trim(text.vpnw_addr)
        local key, peer = trim(text.vpnw_key), trim(text.vpnw_peer)
        local endpoint, dns = trim(text.vpnw_end), trim(text.vpnw_dns)
        local allowed, psk = trim(text.vpnw_ips), trim(text.vpnw_psk)
        if name == "" then say(tr("Give the profile a name.")) return end
        if not b64(key) then say(tr("The private key should be 44 characters of base64.")) return end
        if addr == "" or not addr:match("%d") then say(tr("Add the address this device gets, e.g. 10.2.0.2/32.")) return end
        if not b64(peer) then say(tr("The peer's public key should be 44 characters of base64.")) return end
        if not endpoint:match("^[%w%.%-%[%]:]+:%d+$") then say(tr("The endpoint should look like host:51820.")) return end
        if psk ~= "" and not b64(psk) then say(tr("The preshared key should be 44 characters of base64.")) return end
        if allowed == "" then allowed = "0.0.0.0/0, ::/0" end
        local dir = data_dir()
        if not dir then say(tr("Not ready yet, try again in a moment.")) return end
        local ifn = ifname_of(name)
        local conf = { "[Interface]", "PrivateKey = " .. key, "Address = " .. addr }
        if dns ~= "" then conf[#conf + 1] = "DNS = " .. dns end
        conf[#conf + 1] = ""
        conf[#conf + 1] = "[Peer]"
        conf[#conf + 1] = "PublicKey = " .. peer
        if psk ~= "" then conf[#conf + 1] = "PresharedKey = " .. psk end
        conf[#conf + 1] = "AllowedIPs = " .. allowed
        conf[#conf + 1] = "Endpoint = " .. endpoint
        conf[#conf + 1] = "PersistentKeepalive = 25"
        local file = ifn .. ".conf"
        if not pcall(sys.call, "files.write", file, table.concat(conf, "\n") .. "\n") then say(tr("Could not write the temporary file.")) return end
        for _, k in ipairs({ "vpnw_name", "vpnw_addr", "vpnw_key", "vpnw_peer", "vpnw_end", "vpnw_dns", "vpnw_ips", "vpnw_psk" }) do text[k] = "" end
        import_conf(dir .. "/" .. file, name, name ~= ifn and name or nil, true, "wireguard", file)
    end)

    on("vpn_add_ovpn", function()
        if working then return end
        local name, server = trim(text.vpno_name), trim(text.vpno_server)
        local port, user = trim(text.vpno_port), trim(text.vpno_user)
        local pw, ca = text.vpno_pw or "", clean_path(text.vpno_ca)
        if name == "" then say(tr("Give the profile a name.")) return end
        if server == "" then say(tr("Type the server's host name or address.")) return end
        if port == "" then port = "1194" end
        if not port:match("^%d+$") then say(tr("The port should be a number.")) return end
        if user == "" then say(tr("Type the user name.")) return end
        local data = { "remote=" .. server .. ":" .. port, "connection-type=password", "username=" .. user, "password-flags=" .. (pw ~= "" and "0" or "2") }
        if fact.vpn_tcp then data[#data + 1] = "proto-tcp=yes" end
        if ca ~= "" then data[#data + 1] = "ca=" .. ca end
        local args = { "connection", "add", "type", "vpn", "vpn-type", "openvpn", "con-name", name, "ifname", "--", "vpn.data", table.concat(data, ", ") }
        set_working(true)
        say(require("logic/i18n")()("Adding {name}…", { name = name }))
        nm(args, function(out, code)
            local function over(o, c)
                if c == 0 then for _, k in ipairs({ "vpno_name", "vpno_server", "vpno_port", "vpno_user", "vpno_pw", "vpno_ca" }) do text[k] = "" end end
                added(o, c, name, nil)
            end
            local uuid = code == 0 and (out or ""):match("%(([%x%-]+)%)") or nil
            if pw == "" or not uuid then return over(out, code) end
            -- The password goes to nmcli on its input, never as an argument (`vpn.secrets password=…` on the command line could be read by
            -- anyone on the machine for as long as nmcli ran).
            run("nmcli", { "connection", "edit", "uuid", uuid }, function(o2, c2)
                if c2 ~= 0 then
                    set_working(false)
                    return say(require("logic/i18n")()("Added {name}, but its password could not be saved: it will be asked for when connecting.", { name = name }))
                end
                over(out, code)
            end, { input = "set vpn.secrets password=" .. pw:gsub("[\r\n]", "") .. "\nsave persistent\nquit\n", errors = true })
        end)
    end)

    -- The file browser of the Import tab: one folder at a time, folders first, only .conf and .ovpn files. It starts in Downloads.
    local ROWS = 8
    local dir, entries, first = nil, {}, 0
    local function brender()
        text.vpn_dir = dir or ""
        for i = 0, ROWS - 1 do
            local e = entries[first + i + 1]
            fact["vpn_f." .. i .. ".on"] = e ~= nil
            if e then
                text["vpn_f." .. i .. ".name"] = e.name
                fact["vpn_f." .. i .. ".dir"] = e.dir
            end
        end
        fact.vpn_fmore = #entries > ROWS
    end
    local function browse(path, fallback)
        run("find", { "-L", path, "-maxdepth", "1", "-mindepth", "1", "-printf", "%y\t%f\n" }, function(out, code)
            if code ~= 0 and fallback then return browse(fallback) end
            if code ~= 0 then return end
            dir, first = path, 0
            local ds, fs = {}, {}
            for line in (out or ""):gmatch("[^\n]+") do
                local ty, name = line:match("^(%a)\t(.+)$")
                if name and name:sub(1, 1) ~= "." then
                    if ty == "d" then ds[#ds + 1] = { name = name, dir = true }
                    else
                        local l = name:lower()
                        if l:match("%.conf$") or l:match("%.ovpn$") then fs[#fs + 1] = { name = name, dir = false } end
                    end
                end
            end
            local function by(a, b) return a.name:lower() < b.name:lower() end
            table.sort(ds, by); table.sort(fs, by)
            entries = {}
            if path ~= "/" then entries[1] = { name = "..", dir = true } end
            for _, e in ipairs(ds) do entries[#entries + 1] = e end
            for _, e in ipairs(fs) do entries[#entries + 1] = e end
            brender()
        end)
    end
    local function start_browser()
        if dir then return end
        browse(home .. "/Downloads", home)
    end
    on("vpn_fpick", function(i)
        local e = entries[first + i + 1]
        if not e or not dir then return end
        if e.dir then
            if e.name == ".." then browse(dir:match("^(.*)/[^/]*$") ~= "" and dir:match("^(.*)/[^/]*$") or "/")
            else browse((dir == "/" and "" or dir) .. "/" .. e.name) end
        else
            text.vpn_file = (dir == "/" and "" or dir) .. "/" .. e.name
        end
    end)
    on("vpn_fscroll", function(w)
        local max = math.max(0, #entries - ROWS)
        first = math.max(0, math.min(max, first - (w > 0 and 1 or -1) * 2))
        brender()
    end)

    -- Only while the page is in view.
    local function open() return fact.panel == "settings" and fact.set_page == "pg_vpn" end
    on("fact:ui_gen", function() arm_clear(); if fact.panel == "settings" and fact.set_page == "pg_vpn" then refresh(); start_browser() end end)
    every(4000, function() if open() and not working then refresh() end end)
    render()
end)()

-- focus: see logic/focus.luau
require("logic/focus")()
-- Caps Lock, Num Lock and the keyboard layout: see logic/lockkeys.luau (it fills LOCKKEYS.layout, called by watch_urgent's listener)
LOCKKEYS = { show = show_level }     -- (the volume drawer's rows: the lock keys have the third, "m")
require("logic/lockkeys")()

-- ── A screenshot, as a card ───────────────────────────────────────────────────────────────────────────
-- Capture (logic/capture_power.luau) says `text shot_path <file>` and `emit shot_done` once a picture is taken. It comes up in the volume's and the
-- notifications' drawer (low, out of the right frame) with a big thumbnail, its name, and Open / Copy text / Ask / Delete (the text ones only when
-- tesseract is installed, `shot_ocr`). It waits like the volume does: a notification on screen goes back in the queue until the card has gone.
do
    local SHOT = { path = nil, n = 0, gen = 0 }
    local function shot_hide()
        if nt_queue.osd == "shot" then nt_queue.set_osd("none") end
        nt_queue.hold = false
        if nt_queue.pump then nt_queue.pump() end
    end
    local function quote(path) return "'" .. path:gsub("'", "'\\''") .. "'" end
    run("which", { "tesseract" }, function(_, code) fact.shot_ocr = code == 0 end)
    on("shot_done", function()
        local path = text.shot_path
        if type(path) ~= "string" or path == "" then return end
        SHOT.path = path
        with_dirs(function(d)
            local out = d.cache .. "/shot.png"
            run("mkdir", { "-p", d.cache }, function()
                run("magick", { path .. "[0]", "-auto-orient", "-thumbnail", "394x222^", "-gravity", "center", "-extent", "394x222", out }, function(_, code)
                    if code ~= 0 then
                        -- no thumbnail: say it the plain way
                        exec_on_desktop("notify-send -a Vitreus 'Screenshot copied and saved' " .. quote(path))
                        return
                    end
                    SHOT.n = SHOT.n + 1
                    text.shot_imgpath = out .. "?" .. SHOT.n
                    text.shot_name = path:match("([^/]+)$") or path
                    if nt_queue.osd == "notif" and nt_now and nt_now.n then
                        table.insert(nt_queue, 1, nt_now.n)
                        nt_now = nil
                    end
                    osd_gen = osd_gen + 1
                    SHOT.gen = osd_gen
                    nt_queue.hold = true
                    fact.osd_kind = "shot"
                    nt_queue.set_osd("shot")
                    after(10000, function() if SHOT.gen == osd_gen then shot_hide() end end)
                end)
            end)
        end)
    end)
    on("shot_close", function() osd_gen = osd_gen + 1; shot_hide() end)
    on("shot_act", function(i)
        local path = SHOT.path
        if not path then return end
        if i == 0 then
            exec_on_desktop("xdg-open " .. quote(path))
        elseif i == 1 then
            exec_on_desktop('"$HOME/.config/pleamar/shells/vitreus/bin/vitreus-ocr" read ' .. quote(path) .. " 2>/dev/null | wl-copy && notify-send -a Vitreus 'Text copied' 'The text of the screenshot is on the clipboard.'")
        elseif i == 2 then
            run("vitreus-ocr", { "read", path }, function(out)
                if type(out) == "string" and out:match("%S") then ask_attach_from(tr("Screenshot text"), out) end
            end)
        elseif i == 3 then
            exec_on_desktop("rm -f " .. quote(path))
        end
        osd_gen = osd_gen + 1
        shot_hide()
    end)
end

-- privacy lights: see logic/privacy.luau
require("logic/privacy")()

-- corner docks: see logic/dock.luau
require("logic/dock")(with_dirs)

-- shelf: see logic/shelf.luau
require("logic/shelf")(with_dirs)

-- pad: see logic/pad.luau
require("logic/pad")()

-- draw: see logic/draw.luau
require("logic/draw")()

-- term: see logic/term.luau
require("logic/term")(key)

-- the status panel under the Island's title: what is on its way (logic/xfer.luau)
require("logic/xfer")()

-- ask: see logic/ask.luau
require("logic/ask")()
-- clipboard history and pins, for the Desk's Clip tab: see logic/clipboard.luau
require("logic/clipboard")(with_dirs)
-- the Desk as a tablet: its local AI (Ollama, optional), Home, Notes, the Camera, Home's photo frame: see each module
require("logic/desk_llm")()
require("logic/desk_home")()
require("logic/notes")()
require("logic/desk_cam")()
require("logic/desk_frame")(with_dirs)
require("logic/memos")(with_dirs)
require("logic/aur")()
-- the charger, read from the kernel instead of pleamar's 20 s battery poll: see logic/charger.luau
require("logic/charger")()
-- the battery card under the bar's battery icon: health and charging options (logic/battery_card.luau)
require("logic/battery_card")()
-- Demo mode: ~/.config/vitreus/demo exists -> a made-up battery (69 %, on battery) and the user shown as "user" (globals: this chunk is at Luau's limit of locals)
demo_on = false
run("printenv", { "HOME" }, function(out, code)
    local h = (out or ""):gsub("%s+$", "")
    if code ~= 0 or h == "" then return end
    run("stat", { h .. "/.config/vitreus/demo" }, function(_, c)
        if c ~= 0 then return end
        demo_on = true
        fact.demo = true
        text.sm_user = "user"; text.sm_name = "user"
        text.bat_state = tr("On battery · 5 h 12 min left")
    end)
end)

-- Fake battery for a desktop: ~/.config/vitreus/fake-battery exists -> a made-up battery at 69 % (nothing else changes, unlike demo)
run("printenv", { "HOME" }, function(out, code)
    local h = (out or ""):gsub("%s+$", "")
    if code ~= 0 or h == "" then return end
    run("stat", { h .. "/.config/vitreus/fake-battery" }, function(_, c)
        if c ~= 0 then return end
        fact.fakebat = true
        if not demo_on then text.bat_state = tr("On battery") end
    end)
end)

-- The panel sound (Settings > Theme): Synoptik's own click, once each time a panel opens. The OSDs (volume, notifications) are not panels.
do
    local snd_on, home, last_at = true, nil, 0
    local file = "sounds.json"
    local ok, saved = pcall(sys.ask, "files.read", file, "json")
    if ok and type(saved) == "table" and type(saved.panel) == "boolean" then snd_on = saved.panel end
    fact.snd_on = snd_on
    with_dirs(function(d) home = d.conf end)       -- (the shell's own folder, wherever XDG_CONFIG_HOME puts it: it was always ~/.config)
    on("snd_toggle", function()
        snd_on = not snd_on
        fact.snd_on = snd_on
        pcall(sys.call, "files.write", file, { panel = snd_on })
    end)
    local function chime()
        if not snd_on or not home or home == "" then return end
        local now = os.clock()
        if now - last_at < 0.25 then return end   -- one sound at a time, however fast the panels change
        last_at = now
        -- (`timeout`: with PipeWire up but nothing to route it, pw-play waits for ever, and every panel left one more of them behind)
        run("timeout", { "15", "pw-play", "--volume", "0.25", home .. "/assets/panel.wav" }, function() end)
    end
    snd_hook.chime = chime
    local quiet = { none = true, volume = true, notif = true }
    on("fact:panel", function(v) if not quiet[tostring(v)] then chime() end end)
    on("fact:desk_open", function(v) if v == true then chime() end end)   -- the Desk is not one of the panels: it has its own fact
    on("fact:ax_chime", function() chime() end)   -- an add-on's drawer: the logic opens it, so the scene counts its openings
end
