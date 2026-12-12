-- Settings > Network, the two cards over the VPN's (pages/vpn.plm; the page is still `pg_vpn`): the connection in use, what is going through it, and
-- its address. The connection is the cable's when one is carrying something, Wi-Fi's otherwise; a VPN is the cards below, not this.
--
-- Everything is asked of NetworkManager through nmcli, and only while the page shows: when it opens, when the network service says something changed,
-- and after Apply. The traffic is bin/vitreus-nettraf (a line four times a second from the adapter's own counters), started with the page and stopped
-- when it is left, so nothing runs while nobody looks. nmcli's error text goes to stderr, which `run` does not give back: a failure is explained from
-- its exit code. A change NetworkManager wants a password for is asked by the shell's own password dialog.
return function()
    local trf = require("logic/i18n")()
    local COLS = 40
    local S = {
        dev = nil,          -- the adapter in use, its connection (by UUID: two can share a name) and that one's name
        uuid = nil,
        name = "",
        filled = nil,       -- the connection the fields were last filled from (they are left alone while it is the same: someone may be writing)
        was = nil,          -- what that connection had then: { method, manual, other, addrs, addr, gw, dns, iad, auto }
        proc = nil,         -- the traffic's program, and the adapter it reads
        pdev = nil,
        samples = {},
        reading = false,
        again = false,
        refill = false,     -- ... and the read that waits is to fill the fields again
    }

    local function terse(line)
        local f, cur, i = {}, {}, 1
        while i <= #line do
            local c = line:sub(i, i)
            if c == "\\" then cur[#cur + 1] = line:sub(i + 1, i + 1); i = i + 2
            elseif c == ":" then f[#f + 1] = table.concat(cur); cur = {}; i = i + 1
            else cur[#cur + 1] = c; i = i + 1 end
        end
        f[#f + 1] = table.concat(cur)
        return f
    end
    local function each_line(out, f) for l in (out or ""):gmatch("[^\n]+") do f(l) end end
    -- `KEY:value` lines (nmcli -t on one thing): the key, and the value with its escapes taken out
    local function pairs_of(out)
        local t = {}
        each_line(out, function(l)
            local k, v = l:match("^([^:]+):(.*)$")
            if k then t[#t + 1] = { k, (v:gsub("\\(.)", "%1")) } end
        end)
        return t
    end
    local function nm(args, done) run("nmcli", args, function(out, code) done(out or "", code) end) end
    local function shown() return fact.panel == "settings" and fact.set_page == "pg_vpn" end

    -- ── what is going through it ──
    local function rate(b)
        if b >= 1048576 then return string.format("%.1f MB/s", b / 1048576) end
        if b >= 1024 then return string.format("%.0f KB/s", b / 1024) end
        return string.format("%.0f B/s", b)
    end
    local function on_traf(line)
        local d, u = (line or ""):match("^(%d+)%s+(%d+)")
        d, u = tonumber(d), tonumber(u)
        if not d then return end
        local sm = S.samples
        sm[#sm + 1] = { d = d, u = u }
        while #sm > COLS do table.remove(sm, 1) end
        -- against the busiest column shown, or 64 KB/s: an idle line's trickle does not fill the chart
        local peak = 65536
        for _, v in ipairs(sm) do peak = math.max(peak, v.d, v.u) end
        local m = {}
        for i = 1, COLS do
            local v = sm[i - (COLS - #sm)]          -- the newest at the right end
            m[i] = v and { d = v.d / peak, u = v.u / peak } or { d = 0, u = 0 }
        end
        model.nw_bars = m
        local n, ad, au = 0, 0, 0
        for i = math.max(1, #sm - 3), #sm do n = n + 1; ad = ad + sm[i].d; au = au + sm[i].u end
        text.nw_rate = trf("Down {down}  ·  Up {up}", { down = rate(ad / n), up = rate(au / n) })
        fact.nw_traf = true
    end
    -- the program runs while the page shows and there is an adapter in use, and reads that one
    local function watch_traf()
        local dev = shown() and S.dev or nil
        if dev == S.pdev then return end
        if S.proc then kill(S.proc, "term"); S.proc = nil end
        S.pdev = dev
        S.samples = {}
        model.nw_bars = {}
        text.nw_rate = ""
        fact.nw_traf = false
        if not dev or not dev:match("^[%w._-]+$") then return end
        local mine
        mine = spawn("vitreus-nettraf", { dev }, function(line) if S.proc == mine then on_traf(line) end end,
            function() if S.proc == mine then S.proc = nil; S.pdev = nil end end)
        S.proc = mine
    end

    -- ── reading ──
    local function nothing()
        S.dev, S.uuid, S.name, S.filled, S.was = nil, nil, "", nil, nil
        fact.nw_on = false
        text.nw_title = tr("Not connected")
        text.nw_sub = tr("No cable or Wi-Fi is carrying anything")
        text.nw_a, text.nw_g, text.nw_d = "–", "–", "–"
        watch_traf()
    end

    -- A connection whose address is neither handed out nor written by hand (shared with other machines, link-local, off): that is not this
    -- card's to change, and switching «by hand» on or off here would make it one of the two.
    local function other_words(m) return trf("Its address is set another way ({method}): that is left as it is", { method = m }) end
    local function fill(set, live)
        -- the fields start as what is written in the connection; one whose address is handed out starts as what it was handed, so «by hand» keeps it
        local a, g, d = set["ipv4.addresses"] or "", set["ipv4.gateway"] or "", (set["ipv4.dns"] or ""):gsub("%s", "")
        local m = set["ipv4.method"] or "auto"
        local addrs = {}
        for x in a:gmatch("[^,%s]+") do addrs[#addrs + 1] = x end
        fact.nw_auto = set["connection.autoconnect"] == "yes"
        fact.nw_manual = m == "manual"
        text.nwf_addr = addrs[1] or (live.cidr or "")
        text.nwf_gw = g ~= "" and g or (live.gw or "")
        text.nwf_dns = (d:gsub(",", ", "))
        S.was = { method = m, manual = m == "manual", other = m ~= "manual" and m ~= "auto", addrs = addrs, addr = addrs[1] or "", gw = g, dns = d,
                  iad = set["ipv4.ignore-auto-dns"] == "yes", auto = set["connection.autoconnect"] == "yes" }
        if S.was.other and text.nw_msg == "" then text.nw_msg = other_words(m) end
        S.filled = S.uuid
    end

    local refresh
    local function done_reading()
        S.reading = false
        if S.again then
            local refill = S.refill
            S.again, S.refill = false, false
            refresh(refill)
        end
    end
    refresh = function(refill)
        -- (before anything else: with a read going on, the fields would stay as they were filled before Apply. The read that waits fills
        -- them again as well: the one going on may have asked the connection before the change.)
        if refill then S.filled = nil end
        if S.reading then S.again = true; S.refill = S.refill or refill == true return end
        S.reading = true
        nm({ "-t", "-f", "DEVICE,TYPE,STATE", "device" }, function(out, code)
            if code ~= 0 then nothing(); text.nw_sub = tr("NetworkManager is not answering"); return done_reading() end
            local cable, radio
            each_line(out, function(l)
                local f = terse(l)
                if f[3] == "connected" then
                    if f[2] == "ethernet" then cable = cable or f[1] elseif f[2] == "wifi" then radio = radio or f[1] end
                end
            end)
            local dev = cable or radio
            if not dev then nothing(); return done_reading() end
            nm({ "-t", "-f", "GENERAL.CONNECTION,GENERAL.CON-UUID,CAPABILITIES.SPEED,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS", "device", "show", dev }, function(o2, c2)
                if c2 ~= 0 then nothing(); return done_reading() end
                local live, dns = {}, {}
                for _, kv in ipairs(pairs_of(o2)) do
                    local k, v = kv[1], kv[2]
                    if k == "GENERAL.CONNECTION" then live.name = v
                    elseif k == "GENERAL.CON-UUID" then live.uuid = v
                    elseif k == "CAPABILITIES.SPEED" and v ~= "unknown" then live.speed = v
                    elseif k:find("^IP4%.ADDRESS") and not live.cidr then live.cidr = v
                    elseif k == "IP4.GATEWAY" and v ~= "--" then live.gw = v
                    elseif k:find("^IP4%.DNS") and #dns < 2 then dns[#dns + 1] = v end
                end
                if not live.uuid or live.uuid == "" then nothing(); return done_reading() end
                S.dev, S.uuid, S.name = dev, live.uuid, live.name or dev
                fact.nw_on = true
                text.nw_title = S.name
                text.nw_sub = dev .. "  ·  " .. (dev == cable and (live.speed or "Cable") or "Wi-Fi")
                text.nw_a = live.cidr and (live.cidr:gsub("/%d+$", "")) or "–"
                text.nw_g = live.gw or "–"
                text.nw_d = #dns > 0 and table.concat(dns, ", ") or "–"
                watch_traf()
                if S.filled == S.uuid then return done_reading() end
                nm({ "-t", "-f", "connection.autoconnect,ipv4.method,ipv4.addresses,ipv4.gateway,ipv4.dns,ipv4.ignore-auto-dns", "connection", "show", "uuid", S.uuid }, function(o3, c3)
                    if c3 == 0 then
                        local set = {}
                        for _, kv in ipairs(pairs_of(o3)) do set[kv[1]] = kv[2] end
                        fill(set, live)
                    end
                    done_reading()
                end)
            end)
        end)
    end

    -- ── Apply ──
    local function is_ip(s)
        local a, b, c, d = s:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$")
        if not a then return false end
        for _, n in ipairs({ a, b, c, d }) do if tonumber(n) > 255 then return false end end
        return true
    end
    local function trim(s) return ((s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
    local WHY = {
        [4] = "It was saved, but the connection did not come back up",
        [8] = "NetworkManager is not running",
        [10] = "That connection is no longer there",
    }

    on("nw_apply", function()
        if fact.nw_busy or not S.uuid then return end
        if not S.was or S.filled ~= S.uuid then text.nw_msg = tr("This connection's settings could not be read: nothing was changed") return end
        local uuid, dev, name, was = S.uuid, S.dev, S.name, S.was
        local dns = {}
        for d in text.nwf_dns:gmatch("[^,%s]+") do
            if not is_ip(d) then text.nw_msg = trf("«{dns}» is not a name server's address (four numbers, as 1.1.1.1)", { dns = d }) return end
            dns[#dns + 1] = d
        end
        local dns_s = table.concat(dns, ",")
        -- Only what is not as it was is sent: a connection keeps whatever this card does not show (more addresses than the first, whether
        -- the name servers handed out are used beside its own), and Apply with nothing touched changes nothing.
        local args = { "connection", "modify", "uuid", uuid }
        local changed = false           -- something of the address: the adapter is to take it up
        local function put(k, v) args[#args + 1] = k; args[#args + 1] = v end
        local function ip4(k, v) put("ipv4." .. k, v); changed = true end
        if was.auto ~= fact.nw_auto then put("connection.autoconnect", fact.nw_auto and "yes" or "no") end
        if was.other then
            if was.dns ~= dns_s then ip4("dns", dns_s) end
        elseif fact.nw_manual then
            local addr, gw = trim(text.nwf_addr), trim(text.nwf_gw)
            local ip, bits = addr:match("^([%d.]+)/(%d+)$")
            if not ip then ip, bits = addr, "24" end
            if not is_ip(ip) or tonumber(bits) < 1 or tonumber(bits) > 32 then text.nw_msg = "The address is four numbers and the network's bits, as 192.168.1.50/24" return end
            if gw ~= "" and not is_ip(gw) then text.nw_msg = "The router's address is four numbers, as 192.168.1.1" return end
            addr = ip .. "/" .. bits
            if not was.manual then ip4("method", "manual") end
            if was.addr ~= addr then
                -- the field is the first address: the others the connection has stay behind it
                local all = { addr }
                for i = 2, #was.addrs do all[#all + 1] = was.addrs[i] end
                ip4("addresses", table.concat(all, ","))
            end
            if was.gw ~= gw then ip4("gateway", gw) end
            if was.dns ~= dns_s then ip4("dns", dns_s) end
        else
            -- handed out by the network; name servers written here are used instead of the ones it hands out
            if was.manual then
                ip4("method", "auto")
                if #was.addrs > 0 then ip4("addresses", "") end
                if was.gw ~= "" then ip4("gateway", "") end
            end
            if was.dns ~= dns_s then ip4("dns", dns_s) end
            if changed and was.iad ~= (dns_s ~= "") then ip4("ignore-auto-dns", dns_s ~= "" and "yes" or "no") end
        end
        local function finish(words)
            fact.nw_busy = false
            text.nw_msg = words
            refresh(true)
        end
        if #args == 4 then return finish(trf("Nothing to change for {name}", { name = name })) end
        fact.nw_busy = true
        text.nw_msg = tr("Applying…")
        nm(args, function(_, code)
            if code ~= 0 then return finish(tr(WHY[code] or "NetworkManager did not accept that (it may have wanted your password)")) end
            if not (dev and changed) then return finish(trf("Saved for {name}", { name = name })) end
            -- in use: the new address is put on the adapter without letting go of the connection, or, when that is refused, by connecting again
            nm({ "device", "reapply", dev }, function(_, c2)
                if c2 == 0 then return finish(trf("Applied to {name}", { name = name })) end
                nm({ "--wait", "30", "connection", "up", "uuid", uuid }, function(_, c3)
                    finish(c3 == 0 and trf("Applied to {name}", { name = name }) or tr(WHY[c3] or WHY[4]))
                end)
            end)
        end)
    end)

    -- ── when it is looked at ──
    local function wake()
        if shown() then
            text.nw_msg = ""
            refresh(true)
        else
            watch_traf()        -- (stops it)
        end
    end
    -- (the switch is the scene's own: for a connection set another way it is put back, and the reason said)
    on("fact:nw_manual", function()
        if fact.nw_manual and S.was and S.was.other and S.filled == S.uuid then
            fact.nw_manual = false
            text.nw_msg = other_words(S.was.method)
        end
    end)
    -- (`ui_gen`, vitreus.plm: the panel or the page changed, whoever changed it; `fact:set_page` is not told of a page the logic opened, nor of Settings opened again on the same page)
    on("fact:ui_gen", wake)
    sys.watch("network", function() if shown() and not fact.nw_busy then refresh() end end)
    nothing()
    wake()
end
