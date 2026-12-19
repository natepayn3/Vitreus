-- Regression test for the Vitreus Palettes add-on (addons/vitreus-palettes/vitreus-palettes.luau).
-- Run with: lua5.4 addons/vitreus-palettes/tests/test_palettes.lua   (from the repository root)
-- Covers: review point 3 (the palettes are their own add-on, cp -n).
local root = os.tmpname(); os.remove(root); os.execute("mkdir -p '" .. root .. "'")
local HOME, DATA = root .. "/home", root .. "/data"
local PAL = HOME .. "/.config/pleamar/vitreus-palettes"
cmds = {}
ENV = {}
function run(cmd, args, cb)
    cmds[#cmds+1] = cmd .. " " .. table.concat(args or {}, " ")
    if cmd == "mkdir" then os.execute("mkdir -p " .. table.concat(args, " "))
    elseif cmd == "cp" then os.execute("cp -n " .. table.concat(args, " ")) end
    if cb then cb("", 0) end
end
function after(_, fn) fn() end
function on() end
fact = {}
sys = {
    ask = function(kind, name) if kind == "env" then return ENV[name] or os.getenv(name) end if kind == "files.folder" then return DATA end end,
    call = function(kind, name, body) if kind == "files.write" then
        os.execute("mkdir -p '" .. DATA .. "'")
        local f = assert(io.open(DATA .. "/" .. name, "w")); f:write(body); f:close(); return true end end,
}
package.path = "addons/vitreus-palettes/?.lua;" .. package.path
package.preload["assets"] = function() return dofile("addons/vitreus-palettes/assets.luau") end
local assets = require("assets")
ENV.HOME = HOME; ENV.XDG_CONFIG_HOME = HOME .. "/.config"
os.execute("mkdir -p '" .. PAL .. "'")
local f = assert(io.open(PAL .. "/cyberpunk.toml", "w")); f:write("mine\n"); f:close()
dofile("addons/vitreus-palettes/vitreus-palettes.luau")
local count = tonumber(io.popen("ls '" .. PAL .. "' | wc -l"):read("*a"))
local mine = assert(io.open(PAL .. "/cyberpunk.toml", "r")):read("*a")
print((count == 22 and "ok  " or "FAIL") .. " 22 palettes copied (got " .. tostring(count) .. ")")
print((mine == "mine\n" and "ok  " or "FAIL") .. " the file already there is left alone")
print((table.concat(cmds, " "):find("%-n") ~= nil and "ok  " or "FAIL") .. " cp -n is used")
