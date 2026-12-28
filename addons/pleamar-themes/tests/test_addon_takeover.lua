-- Integration test for pleamarthemes.luau: the apps that take over a file.
-- Run with: lua5.4 tests/test_addon_takeover.lua
local E = dofile("engine.luau")

local root = os.tmpname()
os.remove(root)
os.execute("mkdir -p '" .. root .. "'")
local home = root .. "/home"
local data = root .. "/data"
local xdg = home .. "/.config"
local cache = home .. "/.cache"
local gimp = xdg .. "/GIMP/3.2/gimp.css"
local steam = home .. "/.steam/steam/steamui/skins/Material-Theme/css/main/colors/matugen.css"
local pywal = cache .. "/wal/colors.json"

local function shq(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end
local function write(path, text)
    os.execute("mkdir -p " .. shq(path:match("^(.*)/[^/]*$") or "."))
    local f = assert(io.open(path, "w"))
    f:write(text)
    f:close()
end
local function read(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local t = f:read("*a"); f:close(); return t
end

local fixture = {
    ink = "#fef6f1", faint = "#f5f9fa", mint = "#fff2ea", mintlo = "#ffd2b7",
    minthi = "#fff6f0", onmint = "#10161a", tint = "#204d5c", panel = "#296377",
    deep = "#122a33", off = "#51727d", alert = "#ebc3b7", wink = "#fef6f1",
}
fact = {}
for role, hex in pairs(fixture) do
    local r, g, b = E.hex_to_rgb(hex)
    fact["pal_" .. role .. "_r"] = r
    fact["pal_" .. role .. "_g"] = g
    fact["pal_" .. role .. "_b"] = b
end
text = {}

local store = {
    ["settings.json"] = { apps = { gimp = true, steam = true, pywalfox = true } },
}
sys = {
    ask = function(what, arg)
        if what == "env" then
            local env = {
                HOME = home, XDG_CONFIG_HOME = xdg,
                XDG_CACHE_HOME = cache, XDG_DATA_HOME = home .. "/.local/share",
                XDG_STATE_HOME = home .. "/.local/state",
            }
            return env[arg]
        end
        if what == "files.folder" then return data end
        if what == "files.read" then
            if store[arg] == nil then error("no file " .. tostring(arg)) end
            return store[arg]
        end
        error("unexpected ask: " .. tostring(what))
    end,
    call = function(what, name, value)
        assert(what == "files.write")
        if type(value) == "table" then store[name] = value
        else write(data .. "/" .. name, value) end
    end,
}

local listings = {
    [xdg .. "/GIMP"] = "3.2\n",
    [home .. "/.steam/steam/steamui/skins"] = "Material-Theme\n",
}

run = function(program, args, cb)
    local out, code = "", 0
    if program == "mkdir" then
        os.execute("mkdir -p " .. shq(args[2]))
    elseif program == "cp" then
        os.execute("cp " .. shq(args[1]) .. " " .. shq(args[2]))
        code = read(args[2]) ~= nil and 0 or 1
    elseif program == "mv" then
        os.execute("mv " .. shq(args[1]) .. " " .. shq(args[2]))
        code = read(args[2]) ~= nil and 0 or 1
    elseif program == "rm" then
        os.execute("rm -f " .. shq(args[2]))
    elseif program == "cat" then
        local f = io.open(args[1], "r")
        if f then out = f:read("*a") or ""; f:close(); code = 0 else out = ""; code = 1 end
    elseif program == "ls" then
        if listings[args[1]] then out = listings[args[1]] else code = 1 end
    elseif program == "pywalfox" then
        code = 0
    elseif program == "date" then
        out = "05\n"
    elseif program == "awww" then
        out = "image: /tmp/wall.jpg\n"
    elseif program == "kitty" then
        code = 0
    elseif program == "busctl" then
        code = 0
    elseif program == "pkill" then
        code = 0
    elseif program == "bin/pleamar-themes-watch" then
        code = 0
    elseif program == "bin/pleamar-prompt-nudge" then
        code = 0
    elseif program == "pleamar" then
        code = 0
    else
        error("unexpected run: " .. tostring(program))
    end
    if cb then cb(out, code) end
end

local handlers = {}
on = function(name, fn) handlers[name] = fn end
after = function(_, fn) fn() end
every = function() end
require = function(name) return dofile(name .. ".luau") end

-- The files the add-on is allowed to take over, and one it is not.
write(gimp, "foreign gimp\n")
write(steam, "foreign steam\n")
write(pywal, '{"special": {"background": "#123456"}}\n')
write(xdg .. "/kitty/themes/pleamar.conf", "foreign kitty\n")

dofile("pleamarthemes.luau")

local failures = 0
local function check(what, cond)
    if not cond then failures = failures + 1; print("FAIL " .. what) end
end

check("gimp taken over", (read(gimp) or ""):find("pleamar-theme-engine", 1, true) ~= nil)
check("gimp backup kept", read(gimp .. ".pleamar-orig") == "foreign gimp\n")
check("steam taken over", (read(steam) or ""):find("pleamar-theme-engine", 1, true) ~= nil)
check("steam backup kept", read(steam .. ".pleamar-orig") == "foreign steam\n")
check("pywalfox taken over", (read(pywal) or ""):find('"__engine"', 1, true) ~= nil)
check("pywalfox backup kept", read(pywal .. ".pleamar-orig") == '{"special": {"background": "#123456"}}\n')
-- Pywalfox derives its own light mode from a pywal file: color0 dark, color7/15 light.
local pytext = read(pywal) or ""
local c0 = pytext:match('"color0":%s*"([^"]+)"')
local c7 = pytext:match('"color7":%s*"([^"]+)"')
local c15 = pytext:match('"color15":%s*"([^"]+)"')
check("pywalfox color0 is dark", c0 and E.luminance(c0) < 100)
check("pywalfox color7 is light", c7 and E.luminance(c7) > 180)
check("pywalfox color15 is light", c15 and E.luminance(c15) > 180)
check("kitty still foreign", read(xdg .. "/kitty/themes/pleamar.conf") == "foreign kitty\n")

-- A second pass over an already-owned file must not touch the backup.
handlers["fact:pal_ink_r"](0.97)
check("backup untouched on rewrite", read(gimp .. ".pleamar-orig") == "foreign gimp\n")
check("gimp still ours", (read(gimp) or ""):find("pleamar-theme-engine", 1, true) ~= nil)

-- Restore puts the originals back.
handlers["restore_originals"]()
check("gimp restored", read(gimp) == "foreign gimp\n")
check("gimp backup consumed", read(gimp .. ".pleamar-orig") == nil)
check("steam restored", read(steam) == "foreign steam\n")
check("pywalfox restored", read(pywal) == '{"special": {"background": "#123456"}}\n')
check("kitty untouched by restore", read(xdg .. "/kitty/themes/pleamar.conf") == "foreign kitty\n")
check("restore says so", (text.notice or ""):find("Originals restored", 1, true) ~= nil)
--  The three that had something of the person's are switched off too: otherwise the next palette change would write
--  over what has just been put back.
check("pywalfox off after restore", fact.app_pywalfox == false)
check("gimp off after restore", fact.app_gimp == false)
check("steam off after restore", fact.app_steam == false)

-- Nothing to restore where there was no original: only our own file goes.
os.execute("rm -f " .. shq(pywal) .. " " .. shq(pywal .. ".pleamar-orig"))
fact.app_pywalfox = 1                       -- back on: it is off after a restore now
handlers["fact:app_pywalfox"](1)
check("pywalfox written fresh", (read(pywal) or ""):find('"__engine"', 1, true) ~= nil)
check("pywalfox no backup when fresh", read(pywal .. ".pleamar-orig") == nil)
handlers["restore_originals"]()
check("pywalfox removed when it had no original", read(pywal) == nil)

-- A foreign file written again after our copy was taken: the copy follows it, or Restore gives back an older one.
write(gimp, "foreign gimp again\n")
fact.app_gimp = 1
handlers["fact:app_gimp"](1)
check("gimp written again", (read(gimp) or ""):find("pleamar-theme-engine", 1, true) ~= nil)
check("backup refreshed", read(gimp .. ".pleamar-orig") == "foreign gimp again\n")
handlers["restore_originals"]()
check("restore gives the newer foreign file", read(gimp) == "foreign gimp again\n")

os.execute("rm -rf " .. shq(root))
if failures > 0 then
    print(failures .. " failure(s)"); os.exit(1)
end
print("pleamarthemes.luau (takeover): all checks passed")
