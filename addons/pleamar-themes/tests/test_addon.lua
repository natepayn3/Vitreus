-- Integration test for pleamarthemes.luau with fake Pleamar APIs: the defaults.
-- Run with: lua5.4 tests/test_addon.lua
local E = dofile("engine.luau")

local root = os.tmpname()
os.remove(root)
os.execute("mkdir -p '" .. root .. "'")
local home = root .. "/home"
local data = root .. "/data"
local xdg = home .. "/.config"
local cache = home .. "/.cache"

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

-- fake Pleamar globals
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
local calls = {}
fake_ax_open = "true"

local store = {}
sys = {
    ask = function(what, arg, fmt)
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
    [xdg .. "/vesktop"] = "settings\nthemes\n",
    [home .. "/.zen"] = "work.default\n",
    [home .. "/My Notes/.obsidian"] = "app.json\n",
    [home .. "/work/.obsidian"] = "app.json\n",
    [home .. "/.zen/work.default"] = "prefs.js\nchrome\n",
}

run = function(program, args, cb)
    local out, code = "", 0
    calls[#calls + 1] = program .. " " .. table.concat(args or {}, " ")
    if program == "mkdir" then
        os.execute("mkdir -p " .. shq(args[2]))
    elseif program == "cp" then
        code = os.execute("cp " .. shq(args[1]) .. " " .. shq(args[2])) and 0 or 1
        code = code == true and 0 or code
    elseif program == "mv" then
        code = os.execute("mv " .. shq(args[1]) .. " " .. shq(args[2])) and 0 or 1
        code = code == true and 0 or code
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
        write(root .. "/kitty-reload", args[3] .. " " .. args[4] .. "\n")
        code = 0
    elseif program == "busctl" then
        write(root .. "/ghostty-reload", table.concat(args, " ") .. "\n")
        code = 0
    elseif program == "pkill" then
        code = 0
    elseif program == "bin/pleamar-themes-watch" then
        code = 0
    elseif program == "bin/pleamar-prompt-nudge" then
        code = 0
    elseif program == "pleamar" then
        if args and args[#args] and tostring(args[#args]):match("get ax_open") then out = fake_ax_open end
        code = 0
    else
        error("unexpected run: " .. tostring(program))
    end
    if cb then cb(out, code) end
end

-- obsidian.json as the add-on sees it once decoded: two vaults that are there, and one on a drive that is not.
json = { decode = function(s)
    if s ~= "vaults\n" then error("not json") end
    return { vaults = { a = { path = home .. "/My Notes" }, b = { path = home .. "/work" }, c = { path = home .. "/gone" } } }
end }
write(xdg .. "/obsidian/obsidian.json", "vaults\n")

local handlers = {}
local every_handlers = {}
on = function(name, fn) handlers[name] = fn end
after = function(_, fn) fn() end
every = function(ms, fn) every_handlers[ms] = fn end
require = function(name) return dofile(name .. ".luau") end

-- Foreign files the add-on must not touch without a switch: kitty has no
-- marker, GIMP and Pywalfox are off by default.
write(xdg .. "/kitty/themes/pleamar.conf", "foreign kitty\n")
write(xdg .. "/GIMP/3.2/gimp.css", "foreign gimp\n")
write(home .. "/.steam/steam/steamui/skins/Material-Theme/css/main/colors/matugen.css", "foreign steam\n")
write(cache .. "/wal/colors.json", '{"special": {"background": "#123456"}}\n')
write(home .. "/.zen/work.default/prefs.js", "// zen profile\n")
write(home .. "/.local/share/pleamar/vitreus/iris.json", '{"look":12,"theme":"proxy"}')

dofile("pleamarthemes.luau")

local failures = 0
local function check(what, cond)
    if not cond then failures = failures + 1; print("FAIL " .. what) end
end

check("kitty marker guard", read(xdg .. "/kitty/themes/pleamar.conf") == "foreign kitty\n")
check("neovim written", (read(xdg .. "/nvim/lua/pleamar.lua") or ""):find("pleamar-theme-engine", 1, true) ~= nil)
check("btop written", (read(xdg .. "/btop/themes/pleamar.theme") or ""):find("pleamar-theme-engine", 1, true) ~= nil)
check("gimp off, original kept", read(xdg .. "/GIMP/3.2/gimp.css") == "foreign gimp\n")
check("gimp off, no backup", read(xdg .. "/GIMP/3.2/gimp.css.pleamar-orig") == nil)
check("steam off, original kept", read(home .. "/.steam/steam/steamui/skins/Material-Theme/css/main/colors/matugen.css") == "foreign steam\n")
check("pywalfox off, pywal kept", read(cache .. "/wal/colors.json") == '{"special": {"background": "#123456"}}\n')
check("gtk no longer written", read(xdg .. "/gtk-3.0/pleamar.css") == nil)
check("zen chrome written", (read(home .. "/.zen/work.default/chrome/userChrome.css") or ""):find("pleamar-theme-engine", 1, true) ~= nil)
check("zen content written", (read(home .. "/.zen/work.default/chrome/userContent.css") or ""):find("pleamar-theme-engine", 1, true) ~= nil)
check("no noctalia path", read(cache .. "/noctalia/zen-browser/pleamar-userChrome.css") == nil)
-- Discord: only the mods that are installed (here Vesktop) get the theme.
check("vesktop written", (read(xdg .. "/vesktop/themes/pleamar.theme.css") or ""):find("pleamar-theme-engine", 1, true) ~= nil)
check("no theme for a mod that is not there", read(xdg .. "/Vencord/themes/pleamar.theme.css") == nil)
check("zed written", (read(xdg .. "/zed/themes/pleamar.json") or ""):find('"appearance": "dark"', 1, true) ~= nil)
check("limusic written", (read(xdg .. "/limusic/matugen.css") or ""):find("html.matugen-theme.dark {", 1, true) ~= nil)
check("obsidian starts off", read(home .. "/work/.obsidian/snippets/pleamar.css") == nil)
check("ghostty starts off", read(xdg .. "/ghostty/themes/pleamar") == nil and read(root .. "/ghostty-reload") == nil)
check("settings written", store["settings.json"] ~= nil and store["settings.json"].apps.gimp == false)
check("gimp fact off", fact.app_gimp == 0)
check("kitty fact on", fact.app_kitty == 1)
check("look seeded from iris.json (Proxy = 5)", fact.look == 5)
check("frame fill off by default", fact.frame_bg == 0)

-- The mode: Theme follows the palette, Light and Dark force one variant.
local theme_path = xdg .. "/opencode/themes/pleamar.json"
local function theme_bg()
    return (read(theme_path) or ""):match('"background":%s*"([^"]+)"')
end
check("theme mode follows the palette", theme_bg() ~= nil and E.luminance(theme_bg()) < 100)
handlers["fact:mode_k"](2)   -- 0 Theme, 1 Auto, 2 Light, 3 Dark
check("light forced", theme_bg() ~= nil and E.luminance(theme_bg()) > 150)
check("mode saved", store["settings.json"].mode == "light")
handlers["fact:mode_k"](3)
check("dark forced", theme_bg() ~= nil and E.luminance(theme_bg()) < 100)
check("mode saved dark", store["settings.json"].mode == "dark")
handlers["fact:mode_k"](0)
check("back to the palette", theme_bg() ~= nil and E.luminance(theme_bg()) < 100)

-- Switching an app off in the panel persists the choice and stops its writes.
handlers["fact:app_kitty"](0)
check("kitty switched off", store["settings.json"].apps.kitty == false)
check("kitty file untouched after off", read(xdg .. "/kitty/themes/pleamar.conf") == "foreign kitty\n")

-- kitty reads its theme once: after a write a running one is told to read it again, every window.
-- A file that is not the add-on's is never written, so there is nothing to reload.
os.execute("rm -f " .. shq(root .. "/kitty-reload"))
handlers["fact:app_kitty"](0)
handlers["fact:app_kitty"](1)
check("no reload for a file it did not write", read(root .. "/kitty-reload") == nil)
os.execute("rm -f " .. shq(xdg .. "/kitty/themes/pleamar.conf"))
handlers["fact:app_kitty"](0)
handlers["fact:app_kitty"](1)
check("kitty told to reload after a write",
    (read(root .. "/kitty-reload") or ""):find("--all .*kitty/themes/pleamar.conf") ~= nil)
handlers["fact:app_kitty"](0)    -- off again: the Zen case below needs a switch that turns on

-- Ghostty: told to read its files again after a write, never started by it; off takes the colours away again.
handlers["fact:app_ghostty"](1)
check("ghostty written", (read(xdg .. "/ghostty/themes/pleamar") or ""):find("\npalette = 15=#%x%x%x%x%x%x\n") ~= nil)
check("ghostty told to reload", (read(root .. "/ghostty-reload") or ""):find("%-%-auto%-start=no .*reload%-config") ~= nil)
os.execute("rm -f " .. shq(root .. "/ghostty-reload"))
handlers["fact:app_ghostty"](0)
check("ghostty off: the file goes", read(xdg .. "/ghostty/themes/pleamar") == nil)
check("ghostty off: told to reload", read(root .. "/ghostty-reload") ~= nil)

-- Obsidian: every vault that is there gets the snippet, one that is not is not made; off takes them away again.
handlers["fact:app_obsidian"](1)
local snippet = "/.obsidian/snippets/pleamar.css"
check("obsidian: both vaults", read(home .. "/My Notes" .. snippet) ~= nil and read(home .. "/work" .. snippet) ~= nil)
check("obsidian: a vault that is not there is left alone", os.execute("test ! -e " .. shq(home .. "/gone")) and true)
handlers["fact:app_obsidian"](0)
check("obsidian off: the snippets go", read(home .. "/My Notes" .. snippet) == nil and read(home .. "/work" .. snippet) == nil)

-- Two Zen profiles: the one `profiles.ini` marks Default=1 is written to, not the first folder listed.
listings[home .. "/.zen"] = "work.default\npersonal.default\n"
listings[home .. "/.zen/personal.default"] = "prefs.js\nchrome\n"
write(home .. "/.zen/personal.default/prefs.js", "// second profile\n")
write(home .. "/.zen/profiles.ini",
    "[Profile0]\nName=work\nPath=work.default\nDefault=0\n\n"
    .. "[Profile1]\nName=personal\nPath=personal.default\nDefault=1\n")
os.execute("rm -f " .. shq(home .. "/.zen/work.default/chrome/userChrome.css"))
handlers["fact:app_kitty"](1)    -- a write cycle: every enabled app is written again
check("zen writes the default profile profiles.ini names",
    (read(home .. "/.zen/personal.default/chrome/userChrome.css") or ""):find("pleamar-theme-engine", 1, true) ~= nil)
check("zen skips the first folder", read(home .. "/.zen/work.default/chrome/userChrome.css") == nil)

-- Frame fill (opt-in): off, accent_secondary is the palette's secondary; on, the window background.
local function umbriel_colours()
    local t = read(xdg .. "/umbriel/pleamar.toml") or ""
    return t:match('background = "#(%x+)"'), t:match('accent_secondary = "#(%x+)"')
end
local bg0, acc0 = umbriel_colours()
check("frame fill off: accent_secondary is not the background", bg0 ~= nil and acc0 ~= nil and acc0 ~= bg0)
handlers["fact:frame_bg"](1)
local bg1, acc1 = umbriel_colours()
check("frame fill on: accent_secondary is the window background", bg1 ~= nil and acc1 == bg1)
check("frame fill saved", store["settings.json"].frame_bg == true)

-- Nothing changed: a palette fact that leaves the palette the same does not rewrite files or reload apps.
local before_unchanged = #calls
handlers["fact:pal_ink_r"](fact.pal_ink_r)
local rewrote = false
for i = before_unchanged + 1, #calls do
    local c = calls[i]
    if c:match("^cp ") or c:match("^mv ") or c:match("^kitty ") or c:match("^pywalfox ") then rewrote = true end
end
check("unchanged palette does not rewrite or reload", not rewrote)

-- A stale slot_open true (replayed by the watcher after the panel was closed meanwhile) is closed again.
fact.slot_open = true
handlers["fact:slot_open"](true)
check("slot_open true stays while the shell panel is open", fact.slot_open == true)
fake_ax_open = "false"
fact.slot_open = true
handlers["fact:slot_open"](true)
check("stale slot_open true closes when the shell panel is not open", fact.slot_open == false)
fake_ax_open = "true"

-- On demand: the watcher is started at load, the stop fact tells it to leave, and the scene
-- leaves after 20 quiet ticks with the panel closed, not while the panel is open.
local function called(prog)
    for _, c in ipairs(calls) do
        if c:sub(1, #prog) == prog then return true end
    end
    return false
end
check("watcher launched at load", called("bin/pleamar-themes-watch --daemon"))
check("watcher told the palette file", called("bin/pleamar-themes-watch --daemon --scene pleamarthemes.plm --data " .. data .. " --palette "))
check("stop file cleared at load", read(data .. "/watch.stop") == "0")
handlers["fact:themes_off"](true)
check("stop fact writes watch.stop", read(data .. "/watch.stop") == "1")
check("stop fact says it is done", fact.themes_off_done == true)
local tick = every_handlers[1000]
check("idle tick registered", tick ~= nil)
fact.slot_open = true
for _ = 1, 25 do tick() end
check("no leave while the panel is open", not called("pkill -f vitreus-keep"))
fact.slot_open = false
for _ = 1, 19 do tick() end
check("no leave before the idle time", not called("pkill -f vitreus-keep"))
tick()
check("leaves after 20 quiet ticks", called("pkill -f vitreus-keep .*/pleamarthemes[.]plm"))
check("asks the scene to quit after the keeper", called("pleamar --say pleamarthemes quit"))

os.execute("rm -rf " .. shq(root))
if failures > 0 then
    print(failures .. " failure(s)"); os.exit(1)
end
print("pleamarthemes.luau: all checks passed")
