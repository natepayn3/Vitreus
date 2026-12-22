-- Regression tests for the Vitreus Prism add-on (addons/vitreus-prism/vitreus-prism.luau).
-- Run with: lua5.4 addons/vitreus-prism/tests/test_prism.lua   (from the repository root)
-- Covers: review point 1 (nothing outside Umbriel), 2 (undo on switch-off), 5 (shape by `look`).
local here = "addons/vitreus-prism/vitreus-prism.luau"
local root = os.tmpname(); os.remove(root); os.execute("mkdir -p '" .. root .. "'")
local HOME, DATA = root .. "/home", root .. "/data"
local CFG = HOME .. "/.config/umbriel/config.toml"
local failed = 0
local function check(name, cond, extra)
    if cond then print("ok   " .. name) else failed = failed + 1; print("FAIL " .. name .. (extra and (" -- " .. tostring(extra)) or "")) end
end
local function write(path, text)
    os.execute("mkdir -p '" .. path:match("^(.*)/[^/]*$") .. "'")
    local f = assert(io.open(path, "w")); f:write(text); f:close()
end
local function read(path) local f = io.open(path, "r"); if not f then return nil end local t = f:read("*a"); f:close(); return t end

-- the fake Pleamar: `run` records the commands, `after` queues the timers, `on` keeps the handlers
cmds, timers, handlers, state = {}, {}, {}, {}
PRESETS = {}                -- config keys a config already defines through its own includes
ENV = {}
function run(cmd, args, cb)
    cmds[#cmds+1] = cmd .. " " .. table.concat(args or {}, " ")
    local out, code = "", 0
    if cmd == "mkdir" then os.execute("mkdir -p " .. table.concat(args, " ")); code = 0
    elseif cmd == "cat" then out, code = read(args[1]) or "", read(args[1]) and 0 or 1
    elseif cmd == "cp" then os.execute("cp '" .. args[1] .. "' '" .. args[2] .. "'"); code = 0
    elseif cmd == "umbriel" and args[1] == "--version" then out, code = "umbriel 1.1.0", 0
    elseif cmd == "umbriel" and args[1] == "config" and args[2] == "get" then
        local v = state[args[3]] or PRESETS[args[3]]
        out, code = v or "", v and 0 or 1
    elseif cmd == "umbriel" and args[1] == "config" and args[2] == "set" then state[args[3]] = args[4]; code = 0
    elseif cmd == "umbriel" and args[1] == "config" and args[2] == "unset" then state[args[3]] = nil; code = 0
    elseif cmd == "umbriel" and args[1] == "config" and args[2] == "validate" then code = (ENV.FAKE_VALIDATE_FAIL or os.getenv("FAKE_VALIDATE_FAIL")) and 1 or 0
    end
    if cb then cb(out, code) end
end
function after(ms, fn) timers[#timers+1] = fn end
function on(name, fn) handlers[name] = fn end
local function drive() while #timers > 0 do local f = table.remove(timers); f() end end
fact = {}
sys = {
    ask = function(kind, name) if kind == "env" then return ENV[name] or os.getenv(name) end if kind == "files.folder" then return DATA end end,
    call = function(kind, name, body) if kind == "files.write" then write(DATA .. "/" .. name, body); return true end end,
}
package.path = "addons/vitreus-prism/?.lua;" .. package.path
package.preload["assets"] = function() return dofile("addons/vitreus-prism/assets.luau") end
local assets = require("assets")
local function load()
    cmds, timers, handlers, state = {}, {}, {}, {}
    fact = {}
    dofile(here)
end

-- 1. outside an Umbriel session: nothing at all (even when a desktop name says umbriel)
os.execute("mkdir -p '" .. HOME .. "/.config/umbriel'")
write(CFG, '[include]\nfiles = [\n  "shaders/presets.toml",\n]\n')
local before = read(CFG)
ENV.XDG_CURRENT_DESKTOP = "umbriel"; ENV.XDG_SESSION_DESKTOP = "umbriel"; ENV.DESKTOP_SESSION = "umbriel"
ENV.UMBRIEL_SOCKET = ""
ENV.HOME = HOME; ENV.XDG_CONFIG_HOME = HOME .. "/.config"; ENV.XDG_DATA_HOME = HOME .. "/.local/share"
load(); drive()
check("S1 no command without UMBRIEL_SOCKET", #cmds == 0, table.concat(cmds, " | "))
check("S1 config untouched without UMBRIEL_SOCKET", read(CFG) == before)
check("S1 no shader folder without UMBRIEL_SOCKET", not io.open(HOME .. "/.config/umbriel/shaders/vitreus-window/x", "r"))

-- 2. on Umbriel (UMBRIEL_SOCKET set, whatever the desktop name): the include goes in, and the switch-off takes it out again
ENV.XDG_CURRENT_DESKTOP = "Hyprland"; ENV.XDG_SESSION_DESKTOP = "Hyprland"; ENV.DESKTOP_SESSION = "hyprland"
ENV.UMBRIEL_SOCKET = "/run/user/1000/umbriel-wayland-0.sock"
write(HOME .. "/.local/share/pleamar/vitreus/iris.json", '{"theme":"custom-owo","look":9}')
load(); drive()
check("S2 the include line is added", (read(CFG) or ""):find("prism-presets.toml", 1, true) ~= nil)
check("S2 the border follows the shape, not the id", state["effects.border"] == '"vitreus-uwu-border"', state["effects.border"])
check("S2 the cursor follows the UwU shape", state["effects.cursor"] == '"vitreus-uwu-cursor"', state["effects.cursor"])
local saved = read(CFG)
handlers["fact:prism_off"](true); drive()
check("S2 the include line is removed on switch-off", (read(CFG) or ""):find("prism-presets.toml", 1, true) == nil, read(CFG))
check("S2 the config comes back byte for byte", read(CFG) == before, read(CFG))
check("S2 the backup is kept", io.open(DATA .. "/config.toml.before-prism-off", "r") ~= nil)
check("S2 the shell is told it is done", fact.prism_off_done == true)
check("S2 its own effects are unset", state["effects.border"] == nil and state["effects.cursor"] == nil)

-- 2. a validation that fails puts the old config back
load(); drive()
handlers["fact:prism_off"](true); drive()
ENV.FAKE_VALIDATE_FAIL = "1"
load(); drive()
local kept = read(CFG)
handlers["fact:prism_off"](true); drive()
check("S2 a failed validation restores the config", read(CFG) == kept, read(CFG))
ENV.FAKE_VALIDATE_FAIL = nil

-- 2b. an [include] with another key but no files array stays valid
write(CFG, '[include]\noptional = true\n')
load(); drive()
local mixed = read(CFG) or ""
check("S2 inserts files after another [include] key", mixed == '[include]\nfiles = ["shaders/vitreus-window/prism-presets.toml"]\noptional = true\n', mixed)
check("S2 keeps the border active after the insert", state["effects.border"] == '"vitreus-uwu-border"', state["effects.border"])
handlers["fact:prism_off"](true); drive()
check("S2 removes the inserted entry again", read(CFG) == '[include]\nfiles = []\noptional = true\n' or (read(CFG) or ""):find('optional = true', 1, true) ~= nil, read(CFG))
check("S2 leaves no preset token after removal", (read(CFG) or ""):find("prism-presets.toml", 1, true) == nil, read(CFG))

-- 2c. a single-quoted entry is removed on switch-off too
write(CFG, "[include]\nfiles = ['shaders/vitreus-window/prism-presets.toml', 'base.toml']\n")
load(); drive()
handlers["fact:prism_off"](true); drive()
check("S2 removes a single-quoted include", (read(CFG) or "") == "[include]\nfiles = ['base.toml']\n", read(CFG))

-- 2d. the config already defines every preset through its own includes (the old per-theme
-- effect.toml files): the combined include is refused as duplicate, the old config stays
-- untouched, and the add-on still becomes active and follows the theme
local function offered_presets()
    local p, name = {}, nil
    for line in assets.bodies[assets.presets]:gmatch("[^\n]+") do
        local n = line:match('^%s*%[effects%.preset%."([^"]+)"%]%s*$')
        if n then
            name = n
        else
            local k = name and line:match('^%s*kind%s*=%s*"([^"]+)"%s*$')
            if k then p["effects.preset." .. name .. ".kind"] = k; name = nil end
        end
    end
    return p
end
ENV.FAKE_VALIDATE_FAIL = "1"
write(HOME .. "/.local/share/pleamar/vitreus/iris.json", '{"theme":"cyber","look":10}')
write(CFG, '[include]\nfiles = [\n  "shaders/vitreus-window/uwu/effect.toml",\n  "shaders/vitreus-window/cyber/effect.toml",\n]\n')
PRESETS = offered_presets()
local old = read(CFG)
load(); drive()
check("S2d the old config is left untouched", read(CFG) == old, read(CFG))
check("S2d no include line is added", not (read(CFG) or ""):find("prism-presets.toml", 1, true))
check("S2d the add-on is active and sets the border", state["effects.border"] == '"vitreus-cyber-border"', state["effects.border"])
handlers["fact:prism_off"](true); drive()
check("S2d switch-off leaves the old includes alone", read(CFG) == old, read(CFG))
check("S2d switch-off unsets its own effects", state["effects.border"] == nil and state["effects.cursor"] == nil)
ENV.FAKE_VALIDATE_FAIL = nil
PRESETS = {}

-- 2e. only some of the presets exist: the add-on does not pretend to be ready
ENV.FAKE_VALIDATE_FAIL = "1"
write(CFG, '[include]\nfiles = [\n  "shaders/vitreus-window/uwu/effect.toml",\n]\n')
local partial_cfg = read(CFG)
local all_presets = offered_presets()
PRESETS = {}
for k, v in pairs(all_presets) do if k:find("vitreus-uwu-", 1, true) then PRESETS[k] = v end end
load(); drive()
check("S2e a partial set leaves the config untouched", read(CFG) == partial_cfg, read(CFG))
check("S2e a partial set does not set effects", state["effects.border"] == nil and state["effects.cursor"] == nil)
ENV.FAKE_VALIDATE_FAIL = nil
PRESETS = {}

-- 2f. the border clocks: UwU and Cyber animate their border and overlay; the other
-- three shaders do not read umbriel_time, so they stay static and request no frames
local function border_setting(name, key)
    local body = assets.bodies[assets.presets]
    local s = body:find('[effects.preset."' .. name .. '"]', 1, true)
    if not s then return nil end
    local e = body:find('\n[effects.preset.', s + 1, true) or (#body + 1)
    local block = body:sub(s, e - 1)
    return block:match(key .. '%s*=%s*"([^"]+)"') or block:match(key .. '%s*=%s*(%a+)')
end
check("S2f UwU and Cyber borders animate", border_setting("vitreus-uwu-border", "animated") == "true" and border_setting("vitreus-cyber-border", "animated") == "true")
check("S2f Proxy, Retro and Paper borders stay static", border_setting("vitreus-proxy-border", "animated") == "false" and border_setting("vitreus-retro-border", "animated") == "false" and border_setting("vitreus-paper-border", "animated") == "false")

print(failed == 0 and "all ok" or (failed .. " failed"))
os.exit(failed == 0 and 0 or 1)
