-- Vitreus Prism: the Vitreus themes' extras for Umbriel.
-- A headless Vitreus add-on: no pill icon and no panel. While its switch is on it
--   * installs the 22 palettes adapted from Noctalia into ~/.config/pleamar/vitreus-palettes
--     (cp -n: a palette file of the same name already there is left alone);
--   * installs the window border + inner overlay shaders of the five shaped themes, and the
--     UwU cursor trail, into ~/.config/umbriel/shaders/vitreus-window/<theme>/;
--   * writes their preset definitions (shaders/vitreus-window/prism-presets.toml) and adds
--     that file once to [include] files in ~/.config/umbriel/config.toml. The old config is
--     kept in this add-on's data folder (config.toml.before-prism) and `umbriel config
--     validate` decides: if the edited config would not load, the old one is put back;
--   * syncs Umbriel's effects with the active theme (iris.json): effects.border to
--     vitreus-<theme>-border, and on UwU effects.cursor to vitreus-uwu-cursor. Values the
--     add-on did not choose itself (not beginning `vitreus-`) are never touched; on a theme
--     without a preset (Glass, Milkbox, Doodle) its own vitreus-* values are unset.
-- Turning the switch off stops the sync; the installed files stay (the README lists them).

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
local PALETTES = CONFIG .. "/pleamar/vitreus-palettes"

local BORDER_PRESETS = {
    uwu = "vitreus-uwu-border",
    proxy = "vitreus-proxy-border",
    retro = "vitreus-retro-border",
    cyber = "vitreus-cyber-border",
    paper = "vitreus-paper-border",
}
local CURSOR_PRESETS = { uwu = "vitreus-uwu-cursor" }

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
        return s:sub(1, contentStart - 1) .. '\nfiles = ["' .. PRESETS_NAME .. '"]' .. s:sub(contentStart)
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

local function ensure_include(done)
    run("cat", { CONFIG_FILE }, function(content, code)
        if code ~= 0 or content == nil then done(); return end
        if content:find(PRESETS_NAME, 1, true) then done(); return end
        local updated = insert_include(content)
        if not updated then done(); return end
        if updated:sub(-1) ~= "\n" then updated = updated .. "\n" end
        pcall(sys.call, "files.write", "config.toml.new", updated)
        run("cp", { CONFIG_FILE, DATA .. "/config.toml.before-prism" }, function(_, c0)
            if c0 ~= 0 then done(); return end
            run("cp", { DATA .. "/config.toml.new", CONFIG_FILE }, function(_, c1)
                if c1 ~= 0 then done(); return end
                run("umbriel", { "config", "validate" }, function(_, c2)
                    if c2 ~= 0 then
                        run("cp", { DATA .. "/config.toml.before-prism", CONFIG_FILE }, function() done() end)
                        return
                    end
                    after(800, done)
                end)
            end)
        end)
    end)
end

-- ── installing the files ─────────────────────────────────────────────────────
local function install(done)
    for name, body in pairs(assets.bodies) do
        pcall(sys.call, "files.write", name, body)
    end
    local dirs = { "-p", PALETTES, SHADERS }
    for _, th in ipairs(assets.themes) do
        dirs[#dirs + 1] = SHADERS .. "/" .. th.name
    end
    run("mkdir", dirs, function()
        local pal = { "-n" }
        for _, name in ipairs(assets.palettes) do
            pal[#pal + 1] = DATA .. "/" .. name
        end
        pal[#pal + 1] = PALETTES
        run("cp", pal, function()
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
    end)
end

-- ── syncing the theme's effects ──────────────────────────────────────────────
local function sync_effect(key, wanted)
    run("umbriel", { "config", "get", key }, function(current, code)
        local now = tostring(code == 0 and current or "")
        now = (now:gsub('^["%s]+', ""):gsub('["%s]+$', ""))
        if wanted then
            if now ~= wanted then
                run("umbriel", { "config", "set", key, '"' .. wanted .. '"' }, function() end)
            end
        elseif now:sub(1, 8) == "vitreus-" then
            run("umbriel", { "config", "unset", key }, function() end)
        end
    end)
end

local function sync()
    run("cat", { IRIS_JSON }, function(out, code)
        local theme = code == 0 and tostring(out or ""):match('"theme"%s*:%s*"([^"]+)"') or nil
        sync_effect("effects.border", BORDER_PRESETS[theme or ""])
        sync_effect("effects.cursor", CURSOR_PRESETS[theme or ""])
    end)
end

local scheduled = false
local function schedule()
    if scheduled then return end
    scheduled = true
    after(350, function()
        scheduled = false
        sync()
    end)
end

for _, role in ipairs({ "ink", "faint", "mint", "mintlo", "minthi", "onmint", "tint", "panel", "deep", "off", "alert" }) do
    on("fact:pal_" .. role .. "_r", schedule)
end
on("fact:look", schedule)
every(600000, function() end)

after(400, function()
    install(function() schedule() end)
end)
