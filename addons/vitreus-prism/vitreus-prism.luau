-- Vitreus Prism: the Vitreus themes' window borders, overlays and UwU cursor for Umbriel.
-- A headless Vitreus add-on: no pill icon and no panel. On an Umbriel session, while its
-- switch is on, it
--   * installs the window border + inner overlay shaders of the five shaped themes, and the
--     UwU cursor trail, into ~/.config/umbriel/shaders/vitreus-window/<theme>/;
--   * writes their preset definitions (shaders/vitreus-window/prism-presets.toml) and adds
--     that file once to [include] files in ~/.config/umbriel/config.toml. The previous
--     config is copied into this add-on's data folder (config.toml.before-prism) and
--     `umbriel config validate` decides: if the edited config would not load, the old one
--     is put back byte for byte. When the untouched config already defines every preset
--     through its own includes (the old per-theme effect.toml files), the add-on uses
--     those instead and stays active;
--   * syncs Umbriel's effects with the active theme's shape (`look` in iris.json): the
--     border follows Retro, UwU, Cyber, Proxy and Paper, and UwU also gets the cursor.
--     On a shape without a preset (Glass, Milkbox, Doodle) its own vitreus-* values are
--     unset and any other value is left alone; on switch-off it unsets only its own
--     vitreus-* values.
-- Outside an Umbriel session it does nothing. When the shell switches it off it sets
-- `prism_off`; the logic unsets its own effects, removes the include line (validated and
-- restored the same way), and answers with `prism_off_done`.
--
-- On demand: once installed and synced the scene has nothing to do until the theme changes,
-- so it leaves after a while and a small watcher (bin/vitreus-prism-watch, Python standard
-- library) starts it again when the shell sends a theme fact (`look`, `pal_*`) or iris.json
-- changes. Without python3 the scene stays running as before.

local assets = require("assets")

local ENV = { HOME = sys.ask("env", "HOME") or "" }
for _, name in ipairs({ "XDG_CONFIG_HOME", "XDG_DATA_HOME" }) do
    ENV[name] = sys.ask("env", name)
end
local CONFIG = ENV.XDG_CONFIG_HOME or (ENV.HOME .. "/.config")
local DATA_HOME = ENV.XDG_DATA_HOME or (ENV.HOME .. "/.local/share")
local DATA = sys.ask("files.folder") or "."
local UMBRIEL = CONFIG .. "/umbriel"
local SHADERS = UMBRIEL .. "/shaders/vitreus-window"
local PRESETS_NAME = "shaders/vitreus-window/prism-presets.toml"
local CONFIG_FILE = UMBRIEL .. "/config.toml"
local IRIS_JSON = DATA_HOME .. "/pleamar/vitreus/iris.json"

-- ── on demand ────────────────────────────────────────────────────────────────
local IDLE_TICKS = 20
local idle_ticks, watch_ok, leave_started, activity, pending = 0, false, false, 0, 0
local function touch() idle_ticks = 0; activity = activity + 1 end

-- iris.json's `look` is the shape itself: 8 Retro, 9 UwU, 10 Cyber, 11 Milkbox,
-- 12 Proxy, 13 Paper, 14 Doodle. The fallback maps an older file that only had `theme`.
local LOOK_BORDER = {
    [8] = "vitreus-retro-border",
    [9] = "vitreus-uwu-border",
    [10] = "vitreus-cyber-border",
    [12] = "vitreus-proxy-border",
    [13] = "vitreus-paper-border",
}
local LOOK_CURSOR = { [9] = "vitreus-uwu-cursor" }
local THEME_BORDER = {
    retro = "vitreus-retro-border",
    uwu = "vitreus-uwu-border",
    cyber = "vitreus-cyber-border",
    proxy = "vitreus-proxy-border",
    paper = "vitreus-paper-border",
}
local THEME_CURSOR = { uwu = "vitreus-uwu-cursor" }

-- ── the Umbriel session guard ────────────────────────────────────────────────
-- The same test the shell uses (`on_umb` in vitreus.luau): Umbriel sets UMBRIEL_SOCKET
-- in the environment of everything it starts. A desktop name is not required.
local function umbriel_session()
    local v = sys.ask("env", "UMBRIEL_SOCKET")
    return type(v) == "string" and v:match("%S") ~= nil
end

local function on_umbriel(done)
    if not umbriel_session() then done(false); return end
    run("umbriel", { "--version" }, function(_, code)
        done(code == 0)
    end)
end

-- ── the config include ───────────────────────────────────────────────────────
-- Puts PRESETS_NAME in the [include] files array of an existing config.toml, or returns nil
-- when the text is not a shape this knows how to edit. Keeps every other byte as it was.
local function insert_include(s)
    local contentStart
    local _, b = s:find("\n[ \t]*%[include%][ \t]*\r*\n")
    if b then
        contentStart = b + 1
    else
        local _, b2 = s:find("^[ \t]*%[include%][ \t]*\r*\n")
        if b2 then contentStart = b2 + 1 end
    end
    if not contentStart then
        local sep = s:sub(-1) == "\n" and "" or "\n"
        return s .. sep .. '\n[include]\nfiles = ["' .. PRESETS_NAME .. '"]\n'
    end
    local nextA = s:find("\n[ \t]*%[", contentStart)
    local section = s:sub(contentStart, nextA and (nextA - 1) or #s)
    local fa, fb = section:find("files%s*=%s*%[")
    if not fa then
        return s:sub(1, contentStart - 1) .. 'files = ["' .. PRESETS_NAME .. '"]\n' .. s:sub(contentStart)
    end
    local bracket = contentStart + fb - 1 -- absolute index of '['
    -- the closing ']' on a line, ignoring comments after '#'
    local close, p = nil, bracket + 1
    while p <= #s do
        local nl = s:find("\n", p, true)
        local line = s:sub(p, (nl or (#s + 1)) - 1)
        local code = line:gsub("#.*$", "")
        local pos = code:find("]", 1, true)
        if pos then close = p + pos - 1; break end
        if not nl then break end
        p = nl + 1
    end
    if not close then return nil end
    local inner = s:sub(bracket + 1, close - 1)
    if inner:find("\n", 1, true) then
        return s:sub(1, bracket) .. '\n  "' .. PRESETS_NAME .. '",' .. s:sub(bracket + 1)
    end
    local trimmed = inner:gsub("^%s+", ""):gsub("%s+$", ""):gsub(",%s*$", "")
    local insertion = trimmed == "" and ('"' .. PRESETS_NAME .. '"')
        or (trimmed .. ', "' .. PRESETS_NAME .. '"')
    return s:sub(1, bracket) .. insertion .. s:sub(close)
end

-- Removes PRESETS_NAME from the [include] files array, leaving the rest of the file as it
-- was. Returns the original text when there is nothing to remove or no array to edit.
local function remove_include(s)
    local contentStart
    local _, b = s:find("\n[ \t]*%[include%][ \t]*\r*\n")
    if b then
        contentStart = b + 1
    else
        local _, b2 = s:find("^[ \t]*%[include%][ \t]*\r*\n")
        if b2 then contentStart = b2 + 1 end
    end
    if not contentStart then return s end
    local nextA = s:find("\n[ \t]*%[", contentStart)
    local section = s:sub(contentStart, nextA and (nextA - 1) or #s)
    local fa, fb = section:find("files%s*=%s*%[")
    if not fa then return s end
    local bracket = contentStart + fb - 1
    local close, p = nil, bracket + 1
    while p <= #s do
        local nl = s:find("\n", p, true)
        local line = s:sub(p, (nl or (#s + 1)) - 1)
        local code = line:gsub("#.*$", "")
        local pos = code:find("]", 1, true)
        if pos then close = p + pos - 1; break end
        if not nl then break end
        p = nl + 1
    end
    if not close then return s end
    local inner = s:sub(bracket + 1, close - 1)
    local token = '"' .. PRESETS_NAME .. '"'
    local rel = inner:find(token, 1, true)
    if not rel then
        token = "'" .. PRESETS_NAME .. "'"
        rel = inner:find(token, 1, true)
    end
    if not rel then return s end
    local ts = bracket + rel
    local te = ts + #token - 1
    local ls = ts
    while ls > 1 and s:sub(ls - 1, ls - 1) ~= "\n" do ls = ls - 1 end
    local nl = s:find("\n", te, true)
    local le = nl or (#s + 1)
    local line = s:sub(ls, le - 1)
    local rest = line:sub(1, ts - ls) .. line:sub(te - ls + 2)
    if rest:match("^[%s%,]*$") then
        local afterLine = nl and (nl + 1) or (#s + 1)
        return s:sub(1, ls - 1) .. s:sub(afterLine)
    end
    local before, after = s:sub(1, ts - 1), s:sub(te + 1)
    local gap = after:match("^[ \t]*,[ \t]*")
    if gap then
        return before .. after:sub(#gap + 1)
    end
    local trimmedBefore = before:match("^(.*),([ \t]*)$")
    if trimmedBefore then
        return trimmedBefore .. after
    end
    return before .. after
end

-- Replaces config.toml with `updated`, first copying the current file to DATA/<backup> and
-- asking `umbriel config validate`; if the edited config would not load, the backup is
-- copied back byte for byte. `done` runs in every case.
local function replace_config(updated, backup, temp, done)
    if updated:sub(-1) ~= "\n" then updated = updated .. "\n" end
    pcall(sys.call, "files.write", temp, updated)
    run("cp", { CONFIG_FILE, DATA .. "/" .. backup }, function(_, c0)
        if c0 ~= 0 then done(false); return end
        run("cp", { DATA .. "/" .. temp, CONFIG_FILE }, function(_, c1)
            if c1 ~= 0 then done(false); return end
            run("umbriel", { "config", "validate" }, function(_, c2)
                if c2 ~= 0 then
                    run("cp", { DATA .. "/" .. backup, CONFIG_FILE }, function() done(false) end)
                    return
                end
                after(800, function() done(true) end)
            end)
        end)
    end)
end

-- The presets prism-presets.toml defines, in order, as `{ name, kind }` (border, overlay, cursor).
local function defined_presets()
    local out, name = {}, nil
    for line in tostring(assets.bodies[assets.presets] or ""):gmatch("[^\n]+") do
        local n = line:match('^%s*%[effects%.preset%."([^"]+)"%]%s*$')
        if n then
            name = n
        else
            local k = name and line:match('^%s*kind%s*=%s*"([^"]+)"%s*$')
            if k then out[#out + 1] = { name = name, kind = k }; name = nil end
        end
    end
    return out
end

-- Whether the config already provides every preset this add-on needs, through its own
-- includes (a config that included the per-theme effect.toml files by hand). Adding
-- prism-presets.toml to such a config duplicates the names and validation refuses it; the
-- presets are there all the same, so the add-on can run without its own include line.
local function presets_present(done)
    local wanted = defined_presets()
    if #wanted == 0 then done(false); return end
    local i = 0
    local function next_check()
        i = i + 1
        local w = wanted[i]
        if not w then done(true); return end
        run("umbriel", { "config", "get", "effects.preset." .. w.name .. ".kind" }, function(out, code)
            local got = code == 0 and tostring(out or ""):gsub("^%s+", ""):gsub("%s+$", "") or ""
            if got == w.kind then next_check() else done(false) end
        end)
    end
    next_check()
end

local function ensure_include(done)
    run("cat", { CONFIG_FILE }, function(content, code)
        if code ~= 0 or content == nil then done(false); return end
        if content:find(PRESETS_NAME, 1, true) then done(true); return end
        local updated = insert_include(content)
        if not updated then done(false); return end
        replace_config(updated, "config.toml.before-prism", "config.toml.new", function(ok)
            if ok then done(true); return end
            presets_present(done)
        end)
    end)
end

local function remove_config_include(done)
    run("cat", { CONFIG_FILE }, function(content, code)
        if code ~= 0 or content == nil then done(); return end
        local updated = remove_include(content)
        if updated == content then done(); return end
        replace_config(updated, "config.toml.before-prism-off", "config.toml.off.new", function() done() end)
    end)
end

-- ── installing the files ─────────────────────────────────────────────────────
-- A file whose content is already there is left alone (no write, no copy): a scene woken
-- just to follow a theme change has nothing to reinstall.
local function install(done)
    local jobs = { { src = assets.presets, target = SHADERS .. "/" .. assets.presets } }
    for _, th in ipairs(assets.themes) do
        for _, f in ipairs(th.files) do
            jobs[#jobs + 1] = { src = f.src, target = SHADERS .. "/" .. th.name .. "/" .. f.dst }
        end
    end
    local dirs = { "-p", SHADERS }
    for _, th in ipairs(assets.themes) do
        dirs[#dirs + 1] = SHADERS .. "/" .. th.name
    end
    local function trimmed(t) return (t or ""):gsub("%s+$", "") end
    run("mkdir", dirs, function()
        local i = 0
        local function next_job()
            i = i + 1
            local j = jobs[i]
            if not j then ensure_include(done); return end
            local body = assets.bodies[j.src]
            run("cat", { j.target }, function(out, code)
                if code == 0 and trimmed(out) == trimmed(body) then next_job(); return end
                pcall(sys.call, "files.write", j.src, body)
                run("cp", { DATA .. "/" .. j.src, j.target }, function() next_job() end)
            end)
        end
        next_job()
    end)
end

-- ── syncing the theme's effects ──────────────────────────────────────────────
-- `installing` is true while install() is mid-flight: a stop then waits for its callback
-- (which runs the cleanup once ensure_include has finished), so cleanup never races the
-- include line in.
local active, stopping, ready, stopping_done, on_umb, installing = false, false, false, false, false, false

local function sync_effect(key, wanted, done)
    local finish = done or function() end
    if wanted and stopping then finish(); return end
    run("umbriel", { "config", "get", key }, function(current, code)
        local now = tostring(code == 0 and current or "")
        now = (now:gsub('^["%s]+', ""):gsub('["%s]+$', ""))
        if wanted and stopping then finish(); return end
        if wanted then
            if now ~= wanted then
                run("umbriel", { "config", "set", key, '"' .. wanted .. '"' }, function() finish() end)
            else
                finish()
            end
        elseif now:sub(1, 8) == "vitreus-" then
            run("umbriel", { "config", "unset", key }, function() finish() end)
        else
            finish()
        end
    end)
end

local function cleanup()
    if stopping_done then return end
    stopping_done = true
    active = false
    -- the keeper first (a scene started by the watcher has one), or it would start it again
    run("pkill", { "-f", "vitreus-keep .*/vitreus-prism[.]plm" }, function() end)
    sync_effect("effects.border", nil, function()
        sync_effect("effects.cursor", nil, function()
            remove_config_include(function()
                fact.prism_off_done = true
            end)
        end)
    end)
end

local function sync()
    if not active or stopping then return end
    touch()
    pending = pending + 1
    run("cat", { IRIS_JSON }, function(out, code)
        local text = code == 0 and tostring(out or "") or ""
        local theme = text:match('"theme"%s*:%s*"([^"]+)"')
        local look = tonumber(text:match('"look"%s*:%s*(%d+)') or "")
        local border, cursor
        if look then
            border, cursor = LOOK_BORDER[look], LOOK_CURSOR[look]
        else
            border, cursor = THEME_BORDER[theme or ""], THEME_CURSOR[theme or ""]
        end
        local left = 2
        local function one_done()
            left = left - 1
            if left == 0 then pending = pending - 1; touch() end
        end
        sync_effect("effects.border", border, one_done)
        sync_effect("effects.cursor", cursor, one_done)
    end)
end

local scheduled = false
local function schedule()
    touch()
    if scheduled or not active or stopping then return end
    scheduled = true
    after(350, function()
        scheduled = false
        sync()
    end)
end

-- ── on demand: leaving, and the watcher that starts the scene again ──────────
local function quit_now()
    run("pkill", { "-f", "vitreus-keep .*/vitreus-prism[.]plm" }, function()
        run("pleamar", { "--say", "vitreus-prism", "quit" }, function(_, code)
            if code ~= 0 then
                run("pkill", { "-f", "pleamar --scene .*/vitreus-prism[.]plm" }, function() end)
            end
        end)
    end)
end

local function watcher(done)
    pcall(sys.call, "files.write", "watch.stop", "0")
    run("bin/vitreus-prism-watch", { "--daemon", "--scene", "vitreus-prism.plm", "--data", DATA, "--iris", IRIS_JSON }, function(_, code)
        local ok = code == 0
        watch_ok = ok
        done(ok)
    end)
end

local function start_watcher(tries_left)
    watcher(function(ok)
        if not ok and tries_left > 0 then after(1500, function() start_watcher(tries_left - 1) end) end
    end)
end

local function leave()
    if leave_started or stopping then return end
    leave_started = true
    local mark = activity
    watcher(function(ok)
        if ok and activity == mark and not stopping then
            quit_now()
        else
            leave_started = false
            idle_ticks = 0
        end
    end)
end

local function prism_off_now()
    if stopping then return end
    stopping = true
    pcall(sys.call, "files.write", "watch.stop", "1")
    if ready then
        if installing then
            -- install() is mid-flight: cleaning up now would unset the effects and look for
            -- the include before ensure_include has written it, and the install callback
            -- would then be a no-op (stopping_done latched). Its callback cleans up when
            -- install ends, after ensure_include.
        elseif on_umb then
            cleanup()
        else
            fact.prism_off_done = true
        end
    end
end
on("fact:prism_off", function(v)
    if v == true or v == 1 then prism_off_now() end
end)

for _, role in ipairs({ "ink", "faint", "mint", "mintlo", "minthi", "onmint", "tint", "panel", "deep", "off", "alert" }) do
    on("fact:pal_" .. role .. "_r", schedule)
end
on("fact:look", schedule)

if fact.prism_off == true or fact.prism_off == 1 then prism_off_now() end

after(400, function()
    on_umbriel(function(ok)
        ready = true
        if not ok then
            if stopping then fact.prism_off_done = true end
            return
        end
        on_umb = true
        if stopping then cleanup(); return end
        start_watcher(2)
        installing = true
        install(function(ok)
            installing = false
            if stopping then cleanup(); return end
            if ok then
                active = true
                schedule()
            end
        end)
    end)
end)

every(1000, function()
    if leave_started or not watch_ok or stopping or not ready or pending > 0 or scheduled then
        idle_ticks = 0
        return
    end
    idle_ticks = idle_ticks + 1
    if idle_ticks >= IDLE_TICKS then leave() end
end)
