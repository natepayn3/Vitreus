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
local function install(done)
    for name, body in pairs(assets.bodies) do
        pcall(sys.call, "files.write", name, body)
    end
    local dirs = { "-p", SHADERS }
    for _, th in ipairs(assets.themes) do
        dirs[#dirs + 1] = SHADERS .. "/" .. th.name
    end
    run("mkdir", dirs, function()
        local ti, fi = 1, 0
        local function next_file()
            local th = assets.themes[ti]
            if not th then
                run("cp", { DATA .. "/" .. assets.presets, SHADERS .. "/" .. assets.presets }, function()
                    ensure_include(done)
                end)
                return
            end
            fi = fi + 1
            local f = th.files[fi]
            if not f then ti, fi = ti + 1, 0; next_file(); return end
            run("cp", { DATA .. "/" .. f.src, SHADERS .. "/" .. th.name .. "/" .. f.dst }, function()
                next_file()
            end)
        end
        next_file()
    end)
end

-- ── syncing the theme's effects ──────────────────────────────────────────────
local active, stopping, ready, stopping_done = false, false, false, false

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
        sync_effect("effects.border", border)
        sync_effect("effects.cursor", cursor)
    end)
end

local scheduled = false
local function schedule()
    if scheduled or not active or stopping then return end
    scheduled = true
    after(350, function()
        scheduled = false
        sync()
    end)
end

on("fact:prism_off", function(v)
    if v ~= true or stopping then return end
    stopping = true
    if ready then
        if active then cleanup() else fact.prism_off_done = true end
    end
end)

for _, role in ipairs({ "ink", "faint", "mint", "mintlo", "minthi", "onmint", "tint", "panel", "deep", "off", "alert" }) do
    on("fact:pal_" .. role .. "_r", schedule)
end
on("fact:look", schedule)

after(400, function()
    on_umbriel(function(ok)
        if not ok or stopping then
            ready = true
            if stopping then fact.prism_off_done = true end
            return
        end
        install(function(ok)
            ready = true
            if stopping then
                cleanup()
                return
            end
            if ok then
                active = true
                schedule()
            end
        end)
    end)
end)
