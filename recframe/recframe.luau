-- RecFrame's logic. The region comes in REC_FRAME, worked out by logic/capture_power.luau: "x y w h  sx sy  left top right bottom", the region in
-- this surface's plane, where the surface is on the desktop (to turn a region carried here back into the desktop's plane, which wf-recorder takes),
-- and the monitor's edges in this plane. The buttons are bin/vitreus-rec's commands. The frame quits once the recording has ended (`vitreus-rec`
-- seen running at least once, or 8 s without it: a recording that never started).
local rec = '"$HOME/.config/pleamar/shells/vitreus/bin/vitreus-rec"'
local sx, sy = 0, 0

local function quit() run("pleamar", { "--say", "recframe", "quit" }, function() end) end

run("sh", { "-c", 'printf "%s" "$REC_FRAME"' }, function(out)
    local n = {}
    for v in (out or ""):gmatch("%-?%d+") do n[#n + 1] = tonumber(v) end
    if #n < 4 then quit() return end
    fact.rx, fact.ry, fact.rw, fact.rh = n[1], n[2], n[3], n[4]
    sx, sy = n[5] or 0, n[6] or 0
    -- without edges (an older caller), the region cannot be carried off where it is
    fact.el, fact.et = n[7] or n[1], n[8] or n[2]
    fact.er, fact.eb = n[9] or (n[1] + n[3]), n[10] or (n[2] + n[4])
    fact.ready = true
end)

local seen, waited = false, 0
every(1000, function()
    run("sh", { "-c", "pgrep -x 'wf-recorder|vitreus-rec' > /dev/null" }, function(_, code)
        if code == 0 then seen = true return end
        waited = waited + 1
        if seen or waited >= 8 then quit() end
    end)
end)

on("stop", function()
    fact.ready = false
    run("sh", { "-c", rec .. " stop" }, function()
        after(250, quit)
    end)
end)

-- Paused or not is what vitreus-rec says it did: a pause asked of a recording that is not going on (still starting) changes nothing.
on("pause_toggle", function()
    local what = fact.paused and "resume" or "pause"
    run("sh", { "-c", rec .. " " .. what }, function(_, code)
        if code == 0 then fact.paused = (what == "pause") end
    end)
end)

-- Carried (only while paused: the grip is not there otherwise): the same size, in the desktop's plane, noted for vitreus-rec, whose next piece starts there.
on("moved", function()
    if not fact.paused then return end
    local g = string.format("%d,%d %dx%d", math.floor(fact.rx + sx + 0.5), math.floor(fact.ry + sy + 0.5), fact.rw, fact.rh)
    run("sh", { "-c", 'printf "%s\\n" "$1" > "${XDG_RUNTIME_DIR:-/tmp}/vitreus-rec/geom"', "sh", g }, function() end)
end)
