-- Vitreus Skwd-wall: headless add-on that runs the Skwd-wall <-> Vitreus bridge.
-- No surface, no icon. While its switch is on:
--   * if Skwd-wall is installed (bin/skwd-wall-check: skwd-walld, skwd-helm,
--     skwd-wall-v2), it makes the bridge systemd user units available and
--     enables them (durable across reboots), so the wallpaper and the
--     colours stay in sync:
--       vitreus-skwd-wall-bridge.service  (wallpaper state -> awww facade)
--       vitreus-skwd-palette-watch.service (colours -> "Skwd-wall" palette)
--   * if Skwd-wall is not installed it starts nothing and records why in
--     skwd-wall.log, so enabling the add-on never mounts an unusable bridge.
-- The wiring is bin/enable's job (units pointing at this add-on's own folder,
-- autostart, keybinds, awww facade), whoever installed it: the switch alone
-- is enough on a bundled copy. When the shell switches it off it sets
-- `skwd_wall_off`; the logic runs bin/disable-cleanup (stops and removes both
-- units, restores autostart and keybinds, removes the awww facade, removes
-- the generated palette, hands the colours back to Iris, refreshes the
-- palette list), then answers `skwd_wall_off_done`.

local ENV = { HOME = sys.ask("env", "HOME") or "" }
for _, name in ipairs({ "XDG_CONFIG_HOME", "XDG_DATA_HOME" }) do
    ENV[name] = sys.ask("env", name)
end
local DATA = sys.ask("files.folder") or "."
local UNITS = { "vitreus-skwd-wall-bridge.service", "vitreus-skwd-palette-watch.service" }
local stopped = false

-- Append, not replace: the last message alone would hide what came before.
-- `run("cat")` trims the trailing newline, so add the separator back.
local function log(msg)
    run("cat", { DATA .. "/skwd-wall.log" }, function(old)
        local prev = tostring(old or "")
        if prev ~= "" and not prev:find("\n$") then prev = prev .. "\n" end
        local line = (tostring(os.date("%Y-%m-%d %H:%M:%S")) or "") .. " " .. tostring(msg) .. "\n"
        pcall(sys.call, "files.write", "skwd-wall.log", prev .. line)
    end)
end

local function start_bridge()
    run("bin/enable", {}, function(_, code)
        if code ~= 0 then
            log("enable failed (code " .. tostring(code) .. ")")
            return
        end
        run("systemctl", { "--user", "enable", "--now", UNITS[1], UNITS[2] }, function(_, code2)
            if code2 ~= 0 then
                log("systemctl --user enable --now failed (code " .. tostring(code2) .. ")")
            end
        end)
    end)
end

local function stop_bridge(done)
    -- disable-cleanup stops and removes both units itself; nothing to do here.
    run("bin/disable-cleanup", {}, function()
        if done then done() end
    end)
end

-- The gate first: no Skwd-wall, no bridge.
run("bin/skwd-wall-check", {}, function(_, code)
    if code ~= 0 then
        log("skwd-wall not installed; bridge not started")
        return
    end
    start_bridge()
end)

on("fact:skwd_wall_off", function()
    if stopped then return end
    stopped = true
    stop_bridge(function()
        fact.skwd_wall_off_done = true
    end)
end)
