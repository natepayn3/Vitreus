-- The desktop Sun Clock's logic. Once a minute it works out where the sun is overhead (the night side on the map follows from that, in night.wgsl), the
-- time, and the day's sunrise, sunset and length where the user is, and it keeps the card's settings, which can be changed from outside
-- (`pleamar --say desktopsun "fact shown true"`).
--
-- The place is the shell's (the one the forecast is for, Settings > Network > Weather), asked of Vitreus when this starts and every ten minutes; until
-- the shell has one to give, it is guessed by IP (ipwho.is, at most once a day, kept in this scene's data folder). Times follow Settings > Clock's 12 or
-- 24 hours. The sun's position is the usual low-precision one (the Astronomical Almanac's, good to about a minute, more than the map can show).
--
-- `desktopsun.json`, in this scene's own folder (~/.local/share/pleamar/desktopsun): what is missing from it is the default below.
--   shown      whether the card is on the desktop
--   gx, gy     the cell of its top left corner on the desktop's 28 x 16 grid (-1: not chosen yet, `position` says)
--   position   one of the nine places, for a card not placed yet
--   monitor    the name of the monitor that shows the card ("": not chosen yet)
--   clarity    the glass: 0 clear, 1 soft, 2 full
--   ip, ip_at  the place guessed by IP, and when
local POSITIONS = { top_left = true, top = true, top_right = true, left = true, center = true, right = true, bottom_left = true, bottom = true, bottom_right = true }
local cfg = { shown = false, position = "top_right", gx = -1, gy = -1, monitor = "", clarity = 1, ip_at = 0 }
local function clampi(v, lo, hi) return math.max(lo, math.min(hi, math.floor(v + 0.5))) end
do
    local ok, saved = pcall(sys.ask, "files.read", "desktopsun.json", "json")
    if ok and type(saved) == "table" then
        for k, v in pairs(cfg) do
            if type(saved[k]) == type(v) then cfg[k] = saved[k] end
        end
        if type(saved.ip) == "table" and tonumber(saved.ip.lat) and tonumber(saved.ip.lon) then cfg.ip = saved.ip end
        cfg.clarity = clampi(cfg.clarity, 0, 2)
        if not POSITIONS[cfg.position] then cfg.position = "top_right" end
    elseif ok and saved == nil then
        pcall(sys.call, "files.write", "desktopsun.json", cfg)
    end
end
local function save() pcall(sys.call, "files.write", "desktopsun.json", cfg) end

fact.where = cfg.position
fact.gx = cfg.gx
fact.gy = cfg.gy
fact.cli = cfg.clarity

local hooks = {}
require("widget_place")({
    scene = "desktopsun", cfg = cfg, save = save,
    moved = function(gx, gy) cfg.gx = gx; cfg.gy = gy end,
    placed = function() if hooks.hole then hooks.hole() end end,
})
fact.shown = cfg.shown

local place_of = { ok = false, lat = 0, lon = 0, name = "", h12 = true }      -- the shell's place and clock, as last asked
local line = { place = "", status = "" }
local state = cfg                                                              -- (the IP guess is kept with the settings)

local RAD = math.pi / 180


local function wrap180(d)
    d = d % 360
    if d > 180 then d = d - 360 end
    return d
end

-- The sun at time t (seconds since 1970, UTC): its declination and the equation of time, in degrees.
local function sun_at(t)
    local n = t / 86400 - 10957.5                          -- days since J2000.0
    local L = (280.460 + 0.9856474 * n) % 360
    local g = ((357.528 + 0.9856003 * n) % 360) * RAD
    local lam = (L + 1.915 * math.sin(g) + 0.020 * math.sin(2 * g)) * RAD
    local eps = (23.439 - 0.0000004 * n) * RAD
    local dec = math.asin(math.sin(eps) * math.sin(lam)) / RAD
    local ra = math.atan2(math.cos(eps) * math.sin(lam), math.cos(lam)) / RAD
    return dec, wrap180(L - ra)
end

local function utc_hours(t)
    local u = os.date("!*t", t)
    return u.hour + u.min / 60 + u.sec / 3600
end

local function clock(t)
    if place_of.h12 == false then return os.date("%H:%M", t) end
    local s = os.date("%I:%M %p", t)
    return (s:gsub("^0", ""))
end

local function span(sec)
    local m = math.floor(sec / 60 + 0.5)
    local h = math.floor(m / 60)
    m = m % 60
    if h == 0 then return m .. " min" end
    if m == 0 then return h .. " h" end
    return h .. " h " .. m .. " min"
end

-- Sunrise and sunset (seconds) of the local day that holds t, at lat, lon; or nil and why (the sun never sets, or never rises).
local function rise_set(t, lat, lon)
    local l = os.date("*t", t)
    local noon_local = os.time({ year = l.year, month = l.month, day = l.day, hour = 12, min = 0, sec = 0 })
    local dec, eot = sun_at(noon_local)
    -- the sun crosses the meridian when the local apparent time is noon: 12 - lon/15 - eot/15 hours UTC, on the day nearest to local noon
    local want = 12 - lon / 15 - eot / 15
    local diff = (want - utc_hours(noon_local)) % 24
    if diff > 12 then diff = diff - 24 end
    local noon = noon_local + diff * 3600
    local c = (math.sin(-0.833 * RAD) - math.sin(lat * RAD) * math.sin(dec * RAD)) / (math.cos(lat * RAD) * math.cos(dec * RAD))
    if c > 1 then return nil, nil, "night" end
    if c < -1 then return nil, nil, "day" end
    local h = math.acos(c) / RAD / 15 * 3600            -- half the day, in seconds
    return noon - h, noon + h, nil
end

local function place()
    if place_of.ok then return place_of.lat, place_of.lon, nil end
    if state.ip then return tonumber(state.ip.lat), tonumber(state.ip.lon), state.ip.city end
    return nil
end

local function update_line()
    local a, b = line.place or "", line.status or ""
    text.t_line = (a ~= "" and b ~= "") and (a .. "  ·  " .. b) or (a .. b)
end

local function update()
    local t = os.time()
    local dec, eot = sun_at(t)
    fact.sun_lat = dec
    fact.sun_lon = wrap180(15 * (12 - utc_hours(t)) - eot)
    text.t_now = clock(t)

    local lat, lon, city = place()
    if not lat or not lon then
        fact.me_ok = false
        line.place = "Finding where you are…"
        line.status = ""
        text.t_rise, text.t_set, text.t_len = "–", "–", "–"
        update_line()
        return
    end
    fact.me_lat, fact.me_lon, fact.me_ok = lat, lon, true
    local name = (place_of.name or ""):gsub("^Automatic · ", "")      -- the shell's name for the place ("Automatic · <city>" when found by IP)
    if not place_of.ok or name == "" then name = city or "Here" end
    line.place = name

    local rise, set, polar = rise_set(t, lat, lon)
    if polar == "day" then
        text.t_rise, text.t_set, text.t_len = "–", "–", "24 h"
        line.status = "The sun does not set today"
        fact.is_day = true
    elseif polar == "night" then
        text.t_rise, text.t_set, text.t_len = "–", "–", "0 h"
        line.status = "The sun does not rise today"
        fact.is_day = false
    else
        text.t_rise, text.t_set, text.t_len = clock(rise), clock(set), span(set - rise)
        if t < rise then
            line.status = "Sunrise in " .. span(rise - t)
            fact.is_day = false
        elseif t < set then
            line.status = "Sunset in " .. span(set - t)
            fact.is_day = true
        else
            local r2 = rise_set(t + 86400, lat, lon)
            line.status = r2 and ("Sunrise in " .. span(r2 - t)) or "Night"
            fact.is_day = false
        end
    end
    update_line()
end

-- The place by IP, only when the shell has none to give (the weather never ran, or found nothing). Once a day at most.
local function guess_place()
    if place_of.ok then return end
    if state.ip and os.time() - state.ip_at < 86400 then return end
    local okf, folder = pcall(sys.ask, "files.folder")
    if not okf or type(folder) ~= "string" then return end
    run("curl", { "-s", "-L", "--max-time", "10", "-o", folder .. "/ip.json", "https://ipwho.is/" }, function(_, code)
        if code ~= 0 then return end
        local okr, r = pcall(sys.ask, "files.read", "ip.json", "json")
        if okr and type(r) == "table" and r.success and tonumber(r.latitude) and tonumber(r.longitude) then
            state.ip = { lat = tonumber(r.latitude), lon = tonumber(r.longitude), city = tostring(r.city or "Here") }
            state.ip_at = os.time()
            save()
            update()
        end
    end)
end


-- The shell's place and clock: asked of Vitreus (they are its weather's, and Settings > Clock's).
local function ask_place()
    run("pleamar", { "--say", "vitreus", "get wx_loc_ok", "get wx_lat", "get wx_lon", "get wx_name", "get ck_12h" }, function(out, code)
        if code ~= 0 or not out then return end
        local r = {}
        for l in (out .. "\n"):gmatch("([^\n]*)\n") do r[#r + 1] = (l:gsub("^%s+", ""):gsub("%s+$", ""):gsub('^"(.*)"$', "%1")) end
        if #r < 5 or r[1]:sub(1, 1) == "?" then return end
        place_of.ok = r[1] == "true" and tonumber(r[2]) ~= nil and tonumber(r[3]) ~= nil
        place_of.lat, place_of.lon = tonumber(r[2]) or 0, tonumber(r[3]) or 0
        place_of.name = r[4] or ""
        place_of.h12 = r[5] ~= "false"
        update()
    end)
end

-- Only while it is shown is anything worked out or asked.
local ticking = false
local function tick()
    if not fact.shown then ticking = false return end
    update()
    after((60 - os.date("*t").sec) * 1000 + 50, tick)            -- on the minute, so it turns over with the bar's clock
end
local function wake()
    if not fact.shown then return end
    ask_place()
    if not ticking then ticking = true; tick() end
    after(15000, guess_place)
end
every(600000, function() if fact.shown then ask_place() end end)
every(3600000, function() if fact.shown then guess_place() end end)

on("fact:shown", function(v) cfg.shown = v and true or false; save(); wake() end)
on("fact:where", function(v) if POSITIONS[v] then cfg.position = v; save() end end)
on("fact:gx", function(v) if type(v) == "number" then cfg.gx = v; save() end end)
on("fact:gy", function(v) if type(v) == "number" then cfg.gy = v; save() end end)
on("fact:cli", function(v) if type(v) == "number" then cfg.clarity = clampi(v, 0, 2); save() end end)
update()
after(1500, wake)

-- Whether Vitreus has its glass off, and which theme it has (it tells this when they change; asked at start, and again for when Vitreus starts later).
local function ask_obs()
    run("pleamar", { "--say", "vitreus", "get glass_obs" }, function(out, code)
        if code == 0 and out then fact.obs = out:match("true") ~= nil end
    end)
end
local function ask_look()
    run("pleamar", { "--say", "vitreus", "get look_w" }, function(out, code)
        if code ~= 0 or not out then return end
        local v = tonumber(out:match("%-?%d+"))
        if v and v >= 0 then fact.look = v end
    end)
end
ask_obs(); ask_look()
after(4000, function() ask_obs(); ask_look() end)
run("pleamar", { "--say", "vitreus", "emit pal_push" }, function() end)
after(1500, function() run("pleamar", { "--say", "vitreus", "emit pal_push" }, function() end) end)

-- Where the card is, told to the shell (`text hole_sun`) so that the window manager's desktop-click zone leaves a hole there (logic/desk_holes.luau).
do
    local sent, waiting = nil, false
    local function tell()
        local l = ""
        local w, h = tonumber(fact.hw) or 0, tonumber(fact.hh) or 0
        local name = text.mon_name
        if fact.shown and name and name ~= "" and w > 1 and h > 1 then
            l = string.format("%s|%d,%d,%d,%d", name, math.floor(fact.hx + 0.5), math.floor(fact.hy + 0.5), math.floor(w + 0.5), math.floor(h + 0.5))
        end
        if sent == l then return end
        sent = l
        run("pleamar", { "--say", "vitreus", "text hole_sun " .. l }, function() end)
    end
    local function soon()
        if waiting then return end
        waiting = true
        after(300, function() waiting = false; tell() end)
    end
    hooks.hole = soon
    for _, v in ipairs({ "hx", "hy", "hw", "hh", "shown" }) do on("fact:" .. v, soon) end
    on("text:mon_name", soon)
    after(2500, tell)
end
