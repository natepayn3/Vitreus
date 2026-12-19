-- Vitreus Palettes: the 22 colour palettes adapted from Noctalia.
-- A headless Vitreus add-on: no pill icon and no panel. While its switch is on it copies
-- the embedded palettes into ~/.config/pleamar/vitreus-palettes/ with `cp -n`, so a file
-- of the same name already there is never overwritten. It needs no compositor hook.
local assets = require("assets")

local ENV = { HOME = sys.ask("env", "HOME") or "" }
ENV.XDG_CONFIG_HOME = sys.ask("env", "XDG_CONFIG_HOME")
local CONFIG = ENV.XDG_CONFIG_HOME or (ENV.HOME .. "/.config")
local DATA = sys.ask("files.folder") or "."
local PALETTES = CONFIG .. "/pleamar/vitreus-palettes"

local function install()
    for name, body in pairs(assets.bodies) do
        pcall(sys.call, "files.write", name, body)
    end
    run("mkdir", { "-p", PALETTES }, function()
        local args = { "-n" }
        for _, name in ipairs(assets.palettes) do
            args[#args + 1] = DATA .. "/" .. name
        end
        args[#args + 1] = PALETTES
        run("cp", args, function() end)
    end)
end

after(400, install)
