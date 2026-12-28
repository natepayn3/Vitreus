-- Pleamar Themes: turn Vitreus's palette (pushed as pal_* facts) into app themes.
-- A Vitreus add-on scene, supervised by vitreus-keep. It only stays up while it
-- has something to do: after a while with the panel closed and nothing changed,
-- the scene leaves, and a small graphics-less watcher (bin/pleamar-themes-watch,
-- Python standard library) starts it again when the shell opens its panel or the
-- palette changes (see "on demand" at the bottom). Without python3 the scene
-- stays running as before, as a daemon of its own.
--
-- Every write is a takeover of a file, so nothing is written blind:
--   * a file the add-on wrote carries its marker and is replaced;
--   * a file it did not write is left alone, unless the entry says `takeover`,
--     and then it is copied to `<file>.pleamar-orig` before the add-on writes;
--     that copy is refreshed on every write over a file that is not ours, so it
--     is the version the person has now, not the one from the first time;
--   * the panel's "Restore originals" puts those copies back (Vitreus stops the
--     scene when the switch goes off, so it cannot run code at that moment).

local E = require("engine")
local catalog = require("catalog")
local templates = require("templates")
local apps = require("apps")

local ROLES = {
    "ink", "faint", "mint", "mintlo", "minthi", "onmint",
    "tint", "panel", "deep", "off", "alert",
}

local ENV = { HOME = sys.ask("env", "HOME") or "" }
for _, name in ipairs({ "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME" }) do
    ENV[name] = sys.ask("env", name)
end
local CONFIG = ENV.XDG_CONFIG_HOME or (ENV.HOME .. "/.config")
local DATA = sys.ask("files.folder") or "."

-- ── on demand ────────────────────────────────────────────────────────────────
-- The scene leaves after IDLE_TICKS seconds with the panel closed and the queue
-- empty; the watcher (bottom of this file) starts it again when it is needed.
local IDLE_TICKS = 20
local idle_ticks, watch_ok, leave_started, watch_tries = 0, false, false, 0
local activity = 0        -- bumped by every change that means "still work to do" (leave() checks it)
local function touch() idle_ticks = 0; activity = activity + 1 end

-- ── the queue: one program at a time, so writes never race ───────────────────
local queue, busy = {}, false
local function next_task()
    local task = table.remove(queue, 1)
    if not task then busy = false; return end
    busy = true
    task(function() next_task() end)
end
local function enqueue(task)
    queue[#queue + 1] = task
    if not busy then next_task() end
end

local function dirname(path)
    return path:match("^(.*)/[^/]*$") or "."
end

-- ── what the person chose, kept in the add-on's own data folder ─────────────
local function default_settings()
    local out = {}
    for _, app in ipairs(apps) do out[app.id] = not app.off end
    return out
end

-- The variant the apps get: the theme's own, by the hour, or forced.
local MODES = { "theme", "auto", "light", "dark" }
local mode_index = 1

local settings = default_settings()
local frame_bg = false           -- opt-in: Umbriel's frame fill (accent_secondary) = the window background
local ok_saved, saved = pcall(sys.ask, "files.read", "settings.json", "json")
if ok_saved and type(saved) == "table" then
    if type(saved.apps) == "table" then
        for _, app in ipairs(apps) do
            if type(saved.apps[app.id]) == "boolean" then settings[app.id] = saved.apps[app.id] end
        end
    end
    for i, name in ipairs(MODES) do
        if saved.mode == name then mode_index = i end
    end
    if type(saved.frame_bg) == "boolean" then frame_bg = saved.frame_bg end
end
for _, app in ipairs(apps) do
    fact["app_" .. app.id] = settings[app.id] and 1 or 0
end
fact.mode_k = mode_index - 1
fact.frame_bg = frame_bg and 1 or 0

local function save_settings()
    pcall(sys.call, "files.write", "settings.json", { apps = settings, mode = MODES[mode_index], frame_bg = frame_bg })
end
save_settings()      -- (the file is created on first start, so the choices are visible)

-- ── the palette ─────────────────────────────────────────────────────────────
-- Vitreus keeps the live palette in palette.json. A scene restarted by
-- vitreus-keep (or reloaded while editing) would otherwise keep the defaults
-- from addon.plm until the next theme change: the panel would look washed out
-- and the app themes would be written with the wrong colours.
local SHELL_PALETTE = (ENV.XDG_DATA_HOME or (ENV.HOME .. "/.local/share")) .. "/pleamar/vitreus/palette.json"
local SHELL_IRIS = (ENV.XDG_DATA_HOME or (ENV.HOME .. "/.local/share")) .. "/pleamar/vitreus/iris.json"
local ROLE_SET = {}
for _, role in ipairs(ROLES) do ROLE_SET[role] = true end

-- The palette's wider set and its terminal's colours: the shell keeps them in the same file. It cannot send
-- them as facts (a scene declares its facts one by one), so they are read from here. A palette that names
-- none leaves them empty and nothing changes.
local WIDE, TERMINAL = {}, nil

-- Reads the shell's palette file. `with_facts` also takes the eleven roles from it and sets them as facts: what
-- a scene restarted by vitreus-keep does, so it does not draw the defaults until the next theme change.
local function read_shell_palette(with_facts, done)
    run("cat", { SHELL_PALETTE }, function(out)
        local o = tostring(out or "")
        local found = false
        WIDE, TERMINAL = {}, nil
        local ok, whole = false, nil
        if type(json) == "table" and type(json.decode) == "function" then ok, whole = pcall(json.decode, o) end
        if ok and type(whole) == "table" then
            for k, v in pairs(whole) do
                if type(v) == "string" and not ROLE_SET[k] and k ~= "wink" then WIDE[k] = v end
            end
            if type(whole.terminal) == "table" then TERMINAL = whole.terminal end
        end
        if with_facts then
            for role, hex in o:gmatch('"([%w_]+)"%s*:%s*"(#%x+)"') do
                if ROLE_SET[role] then
                    local r, g, b = E.hex_to_rgb(hex)
                    fact["pal_" .. role .. "_r"] = r
                    fact["pal_" .. role .. "_g"] = g
                    fact["pal_" .. role .. "_b"] = b
                    found = true
                end
            end
        end
        done(found)
    end)
end

local function seed_palette(done) read_shell_palette(true, done) end

-- The shell's `look` fact for add-ons: 0 Glass, 1 Retro, 2 UwU, 3 Cyber, 4 Milkbox/Paper, 5 Proxy,
-- 7 Doodle (the panel's pencil wobbles while look < 4.5). The shell sends it on theme changes; a scene
-- woken by the watcher (or started before the shell pushes it) reads the theme's own number from iris.json.
local LOOK_OF = { retro = 1, uwu = 2, cyber = 3, milk = 4, proxy = 5, paper = 4, doodle = 7 }
local LOOK_NUM = { [8] = 1, [9] = 2, [10] = 3, [11] = 4, [12] = 5, [13] = 4, [14] = 7 }
local function seed_look()
    run("cat", { SHELL_IRIS }, function(out)
        local text_iris = tostring(out or "")
        local n = tonumber(text_iris:match('"look"%s*:%s*(%d+)'))
        local v = n and LOOK_NUM[n] or LOOK_OF[text_iris:match('"theme"%s*:%s*"([^"%s]+)"') or ""]
        if v then fact.look = v end
    end)
end

local function build_palette()
    local raw = {}
    for _, role in ipairs(ROLES) do
        local r = fact["pal_" .. role .. "_r"]
        local g = fact["pal_" .. role .. "_g"]
        local b = fact["pal_" .. role .. "_b"]
        if r and g and b then raw[role] = E.rgb_to_hex(r, g, b) end
    end
    for k, v in pairs(WIDE) do raw[k] = v end          -- what the palette named besides the eleven, as it comes
    if TERMINAL then raw.terminal = TERMINAL end       -- and its terminal's colours
    if raw.tint and raw.ink then
        raw.wink = E.luminance(raw.tint) > 0.45 * 255 and "#f7f4fb" or raw.ink
    end
    return raw
end

-- ── finding what is installed ───────────────────────────────────────────────
-- GIMP keeps its user files under ~/.config/GIMP/<version>/, and which versions
-- exist depends on what the person installed: read the folder, never guess.
local function find_gimp_version(done)
    run("ls", { CONFIG .. "/GIMP" }, function(out, code)
        if code ~= 0 then done(nil); return end
        local best, best_score
        for _, name in ipairs(E.parse_lines(out)) do
            local major, minor = name:match("^(%d+)%.(%d+)$")
            if major then
                local score = tonumber(major) * 1000 + tonumber(minor)
                if not best_score or score > best_score then best, best_score = name, score end
            end
        end
        done(best)
    end)
end

-- Steam's Material skin lives inside Steam's own folder; only take it over when
-- the skin is actually installed.
local function find_steam_skin(done)
    run("ls", { ENV.HOME .. "/.steam/steam/steamui/skins" }, function(out, code)
        if code ~= 0 then done(nil); return end
        for _, name in ipairs(E.parse_lines(out)) do
            if name == "Material-Theme" then done("Material-Theme"); return end
        end
        done(nil)
    end)
end

-- Zen keeps Firefox's layout: ~/.zen/<profile>/ with prefs.js inside. Write the
-- CSS into that profile's chrome/ folder, where Zen reads it.
--  The profile Zen itself opens: `profiles.ini` says which one is the default (`[ProfileN]` with `Default=1`).
--  Without it, the first folder with a `prefs.js` is taken, which picks the wrong one for anyone with two.
local function zen_from_ini(root, done)
    run("cat", { root .. "/profiles.ini" }, function(out, code)
        if code ~= 0 then done(nil); return end
        local cur, sect, found = {}, nil, nil
        local function flush()
            if sect and sect:match("^Profile") and cur.Default == "1" and cur.Path and cur.Path ~= "" then
                found = found or cur.Path
            end
            cur = {}
        end
        for line in (out .. "\n"):gmatch("([^\n]*)\n") do
            local head = line:match("^%s*%[([^%]]+)%]")
            if head then flush(); sect = head
            else
                local k, v = line:match("^%s*([%w_%.]+)%s*=%s*(.-)%s*$")
                if k then cur[k] = v end
            end
        end
        flush()
        if not found then done(nil); return end
        local profile = found:match("^/") and found or (root .. "/" .. found)
        run("cat", { profile .. "/prefs.js" }, function(_, pcode) done(pcode == 0 and profile or nil) end)
    end)
end

local function find_zen_profile(done)
    local roots = { ENV.HOME .. "/.zen", CONFIG .. "/zen" }
    local r = 0
    local function next_root()
        r = r + 1
        local root = roots[r]
        if not root then done(nil); return end
        run("ls", { root }, function(out, code)
            if code ~= 0 then next_root(); return end
            zen_from_ini(root, function(from_ini)
                if from_ini then done(from_ini); return end
                local names = E.parse_lines(out)
                local i = 0
                local function next_profile()
                    i = i + 1
                    local name = names[i]
                    if not name then next_root(); return end
                    run("ls", { root .. "/" .. name }, function(pout, pcode)
                        if pcode == 0 then
                            for _, entry in ipairs(E.parse_lines(pout)) do
                                if entry == "prefs.js" then done(root .. "/" .. name); return end
                            end
                        end
                        next_profile()
                    end)
                end
                next_profile()
            end)
        end)
    end
    next_root()
end

-- Discord itself takes no themes: the mods for it do, each from a `themes` folder
-- of its own. A mod's folder is there once it has been started, and only those are
-- written: `ls` on each, and the ones that answer are the ones installed.
local DISCORD = {
    { "discord_vencord", CONFIG .. "/Vencord" },
    { "discord_vencord_flatpak", ENV.HOME .. "/.var/app/com.discordapp.Discord/config/Vencord" },
    { "discord_equicord", CONFIG .. "/Equicord" },
    { "discord_vesktop", CONFIG .. "/vesktop" },
    { "discord_vesktop_flatpak", ENV.HOME .. "/.var/app/dev.vencord.Vesktop/config/vesktop" },
    { "discord_equibop", CONFIG .. "/equibop" },
    { "discord_betterdiscord", CONFIG .. "/BetterDiscord" },
}
local function find_discord(found, done)
    local i = 0
    local function step()
        i = i + 1
        local mod = DISCORD[i]
        if not mod then done(found); return end
        run("ls", { mod[2] }, function(_, code)
            if code == 0 then found[mod[1]] = mod[2] end
            step()
        end)
    end
    step()
end

-- Obsidian keeps its snippets inside each vault, and its own obsidian.json says where the vaults are. Only a vault
-- that answers with its `.obsidian` folder is written: one on a drive that is not mounted is left out, not made anew.
local OBSIDIAN = {
    CONFIG .. "/obsidian/obsidian.json",
    ENV.HOME .. "/.var/app/md.obsidian.Obsidian/config/obsidian/obsidian.json",
}
local function find_obsidian(found, done)
    local paths, seen, vaults = {}, {}, {}
    local function check(i)
        local path = paths[i]
        if not path then
            if #vaults > 0 then found.obsidian_vaults = vaults end
            done(found)
            return
        end
        run("ls", { path .. "/.obsidian" }, function(_, code)
            if code == 0 then vaults[#vaults + 1] = path end
            check(i + 1)
        end)
    end
    local function read(i)
        if not OBSIDIAN[i] then table.sort(paths); check(1); return end
        run("cat", { OBSIDIAN[i] }, function(out, code)
            local ok, conf = false, nil
            if code == 0 then ok, conf = pcall(json.decode, out) end
            if ok and type(conf) == "table" and type(conf.vaults) == "table" then
                for _, vault in pairs(conf.vaults) do
                    local path = type(vault) == "table" and vault.path
                    if type(path) == "string" and path:sub(1, 1) == "/" and not seen[path] then
                        seen[path] = true
                        paths[#paths + 1] = path
                    end
                end
            end
            read(i + 1)
        end)
    end
    read(1)
end

-- Ghostty reads its files again when it is asked over D-Bus. `--auto-start=no`:
-- without it, asking a Ghostty that is not running would open one. Not SIGUSR2:
-- a Ghostty from before 1.2 does not know it, and would be closed by it.
local function reload_ghostty(done)
    run("busctl", { "--user", "--auto-start=no", "call", "com.mitchellh.ghostty", "/com/mitchellh/ghostty",
        "org.gtk.Actions", "Activate", "sava{sv}", "reload-config", "0", "0" }, function() done() end)
end

-- Telegram keeps its data in ~/.local/share/TelegramDesktop (native) or the
-- Flatpak's data dir; the theme file itself is ours, so the probe only has to
-- say the app exists. The user loads the file once; Telegram watches it.
local function find_telegram(done)
    local dirs = {
        (ENV.XDG_DATA_HOME or (ENV.HOME .. "/.local/share")) .. "/TelegramDesktop",
        ENV.HOME .. "/.var/app/org.telegram.desktop/.local/share/TelegramDesktop",
    }
    local i = 0
    local function step()
        i = i + 1
        if not dirs[i] then done(nil); return end
        run("ls", { dirs[i] }, function(_, code)
            if code == 0 then done("telegram"); return end
            step()
        end)
    end
    step()
end

-- Spicetify keeps its themes under ~/.config/spicetify/Themes; the probe only
-- has to say it is installed. `spicetify apply` re-injects the theme.
local function find_spicetify(done)
    run("ls", { CONFIG .. "/spicetify" }, function(_, code)
        done(code == 0 and "spicetify" or nil)
    end)
end

-- Nimbra's settings live in $XDG_DATA_HOME/nimbra/settings.json; the probe
-- only has to say the file exists. The merge itself runs only when Nimbra
-- is not running (bin/pleamar-nimbra-merge checks), and takes effect on
-- the next launch: Nimbra reads settings.json once at startup.
local function find_nimbra(done)
    run("ls", { (ENV.XDG_DATA_HOME or (ENV.HOME .. "/.local/share")) .. "/nimbra/settings.json" },
        function(_, code) done(code == 0 and "nimbra" or nil) end)
end

local function detect(done)
    find_gimp_version(function(version)
        find_steam_skin(function(skin)
            find_zen_profile(function(profile)
                find_discord({
                    gimp_version = version,
                    steam_skin = skin,
                    zen_profile = profile,
                }, function(found)
                    find_telegram(function(telegram)
                        found.telegram = telegram
                        find_spicetify(function(spicetify)
                            found.spicetify = spicetify
                            find_nimbra(function(nimbra)
                                found.nimbra = nimbra
                                find_obsidian(found, function(f)
                                --  Availability for the panel: an app with a probe
                                --  shows greyed out (and refuses the press) until
                                --  its probe succeeds. Apps without a probe are
                                --  always available: they write their own files.
                                fact.avail_gimp = f.gimp_version ~= nil and 1 or 0
                                fact.avail_steam = f.steam_skin ~= nil and 1 or 0
                                fact.avail_zen = f.zen_profile ~= nil and 1 or 0
                                fact.avail_obsidian = f.obsidian_vaults ~= nil and 1 or 0
                                fact.avail_telegram = f.telegram ~= nil and 1 or 0
                                fact.avail_spicetify = f.spicetify ~= nil and 1 or 0
                                fact.avail_nimbra = f.nimbra ~= nil and 1 or 0
                                local discord = false
                                for _, mod in ipairs(DISCORD) do
                                    if f[mod[1]] then discord = true end
                                end
                                fact.avail_discord = discord and 1 or 0
                                --  An app that was on but is gone now turns off
                                --  instead of showing an on switch that writes
                                --  nothing.
                                for _, id in ipairs({ "gimp", "steam", "zen", "discord", "obsidian", "telegram", "spicetify", "nimbra" }) do
                                    if fact["avail_" .. id] == 0 and settings[id] then
                                        settings[id] = false
                                        fact["app_" .. id] = 0
                                        save_settings()
                                    end
                                end
                                done(f)
                            end)
                        end)
                    end)
                end)
            end)
        end)
    end)
    end)
end

-- ── writing ────────────────────────────────────────────────────────────────
-- Write one file atomically (a temporary name, then mv), but only after asking
-- what is there: a foreign file is never replaced without a backup.
--  `done` is told whether the file was written: a program that reloads the app is
--  only worth telling when its file actually changed.
local function write_target(item, target, done)
    run("mkdir", { "-p", dirname(target) }, function()
        run("cat", { target }, function(existing, code)
            local present = code == 0
            local ours = present and item.marker and existing:find(item.marker, 1, true) ~= nil

            local function put()
                local name = item.id .. ".tmp"
                if not pcall(sys.call, "files.write", name, item.content) then done(false); return end
                run("cp", { DATA .. "/" .. name, target .. ".pleamar-tmp" }, function(_, cpcode)
                    if cpcode ~= 0 then done(false); return end
                    run("mv", { target .. ".pleamar-tmp", target }, function() done(true) end)
                end)
            end

            if present and ours then
                -- nothing changed since the last write: no write, and no reload of the app either.
                -- (pleamar trims what a program wrote at its end: the trailing newline is not compared)
                local function trimmed(t) return (t or ""):gsub("%s+$", "") end
                if trimmed(existing) == trimmed(item.content) then done(false); return end
                put(); return
            end
            if not present then put(); return end
            if not item.takeover then done(false); return end
            local backup = target .. ".pleamar-orig"
            --  A foreign file may have been written again since our copy was taken (pywal, or the person): the copy
            --  has to be this one, or Restore puts back a file older than the one that was there. It is the only copy
            --  of the person's file, so it goes through a temporary name too: an interrupted copy leaves the old one.
            run("cp", { target, backup .. ".pleamar-tmp" }, function(_, bcode)
                if bcode ~= 0 then done(false); return end
                run("mv", { backup .. ".pleamar-tmp", backup }, function(_, mcode)
                    if mcode ~= 0 then done(false); return end
                    put()
                end)
            end)
        end)
    end)
end

--  Nimbra's settings.json holds every preference, so it is never replaced:
--  the rendered theme goes to a scratch file and bin/pleamar-nimbra-merge
--  merges only theme_colors/custom_colors into the existing file, and only
--  when Nimbra is not running. The theme takes effect on the next launch.
local function merge_nimbra(item, target, done)
    if not pcall(sys.call, "files.write", "nimbra-theme.json", item.content) then
        done(false)
        return
    end
    run("bin/pleamar-nimbra-merge", { DATA .. "/nimbra-theme.json", target }, function(_, code)
        done(code == 0)
    end)
end

local function write_item(item)
    local last = #item.outputs
    for i, target in ipairs(item.outputs) do
        enqueue(function(done)
            if item.id == "nimbra" then
                merge_nimbra(item, target, done)
                return
            end
            write_target(item, target, function(wrote)
                --  kitty reads its theme once, when it starts: `kitty @ set-colors` makes the windows that are
                --  open read it again, so the colours change without closing one. It needs `allow_remote_control`
                --  in kitty.conf; without it (or with no kitty running) the command says so and nothing else
                --  happens. Only after a write: reloading a file nobody touched is noise.
                if wrote and i == last and item.reload == "kitty" then
                    run("kitty", { "@", "set-colors", "--all", target }, function() done() end)
                    return
                end
                if wrote and i == last and item.reload == "ghostty" then reload_ghostty(done); return end
                --  Spicetify re-injects the theme into Spotify; `apply` restarts
                --  Spotify, so only after a real write, like kitty.
                if wrote and i == last and item.reload == "spicetify" then
                    run("spicetify", { "apply" }, function() done() end)
                    return
                end
                --  The prompt is re-read on every redraw, but an idle shell never redraws:
                --  nudge shells that sourced prompt/pleamar-prompt.zsh through their FIFO
                --  watch (`zle -F`), so the prompt repaints and picks up the new colours
                --  on the spot. Only after a write, and only with `oh-my-posh enable reload`.
                if wrote and i == last and item.id == "oh_my_posh_theme" then
                    run("bin/pleamar-prompt-nudge", {}, function() done() end)
                    return
                end
                done()
            end)
        end)
    end
end

-- Put every original back: the copy first, and where there was none, remove the
-- file only if it is the add-on's own.
--  The copy goes back only if the file still wears the add-on's mark: a file the
--  person has edited since is theirs, and their work is not overwritten (that one
--  is counted in `kept`, so the panel can say so).
local function restore_plan(plan, done)
    local todo = {}
    for _, item in ipairs(plan) do
        if item.takeover then
            for _, target in ipairs(item.outputs) do
                todo[#todo + 1] = { target = target, marker = item.marker, reload = item.reload }
            end
        end
    end
    local i, kept = 0, 0
    --  Pywalfox keeps its own copy of the theme in Firefox: giving colors.json back is not enough, it has to read
    --  it again (`update`), or Firefox keeps the colours the add-on wrote until something else reloads it.
    local function after_job(job, step)
        if job.reload == "pywalfox" then
            run("pywalfox", { "update" }, function() step() end)
            return
        end
        if job.reload == "ghostty" then reload_ghostty(step); return end
        step()
    end
    local function step()
        i = i + 1
        local job = todo[i]
        if not job then done(kept); return end
        local backup = job.target .. ".pleamar-orig"
        run("cat", { backup }, function(_, code)
            if code ~= 0 then
                run("cat", { job.target }, function(existing, tcode)
                    if tcode == 0 and job.marker and existing:find(job.marker, 1, true) then
                        run("rm", { "-f", job.target }, function() after_job(job, step) end)
                    else
                        step()
                    end
                end)
                return
            end
            run("cat", { job.target }, function(existing, tcode)
                if tcode == 0 and job.marker and not existing:find(job.marker, 1, true) then
                    kept = kept + 1
                    step()
                    return
                end
                run("mv", { backup, job.target }, function() after_job(job, step) end)
            end)
        end)
    end
    step()
end

--  Which apps replaced a file of the person's (the catalog says `takeover`): those are the only ones with a copy set
--  aside, and the only ones where switching the app off can give something back.
local function takes_over(id)
    for _, item in ipairs(catalog) do
        if item.takeover and item.app == id then return true end
    end
    return false
end

--  Put the files of the apps named in `ids` (a set) back as they were, and say how many copies had to be kept
--  because the person had edited them. Every app goes into the plan: `E.plan` leaves out the ones whose switch is
--  off, and one of those is exactly the app being restored.
local function restore_apps(ids, done)
    local raw = build_palette()
    if not raw.ink then done(0, "No palette yet."); return end
    local palette = E.Palette.new(raw)
    detect(function(found)
        local all = {}
        for _, app in ipairs(apps) do all[app.id] = true end
        local plan = E.plan(catalog, templates, palette, {
            env = ENV, config_dir = DATA, enabled = all, detect = found,
        })
        local only = {}
        for _, item in ipairs(plan) do
            if ids[item.app] then only[#only + 1] = item end
        end
        enqueue(function(next)
            restore_plan(only, function(kept) done(kept); next() end)
        end)
    end)
end

-- ── which variant ──────────────────────────────────────────────────────────
-- `theme` follows the palette (Paper is light, Glass is dark); `auto` is light
-- from 07:00 to 19:59 and dark the rest of the day; `light` and `dark` force
-- it, so the shell can stay light while the apps go dark.
local DAY_FROM, DAY_TO = 7, 19

local function resolve_mode(done)
    local chosen = MODES[mode_index]
    if chosen == "light" or chosen == "dark" then done(chosen); return end
    if chosen == "theme" then done(nil); return end
    run("date", { "+%H" }, function(out)
        local hour = tonumber(tostring(out or ""):match("(%d+)"))
        if not hour then done(nil); return end
        done(hour >= DAY_FROM and hour < DAY_TO and "light" or "dark")
    end)
end

-- ── applying ───────────────────────────────────────────────────────────────
local generation = 0

local function apply()
    touch()
    generation = generation + 1
    local mine = generation
    local raw = build_palette()
    if not raw.ink then return end
    resolve_mode(function(forced)
        if mine ~= generation then return end
        local palette = E.Palette.new(raw, forced)
        enqueue(function(next)
            run("awww", { "query" }, function(out)
                if mine ~= generation then next(); return end
                local image = out:match("image:%s*(%S+)") or ""
                --  The wallpaper goes into Pywalfox's theme. Without `awww` (or with nothing set) the template gets
                --  an empty picture: the theme is written without it and nobody is told, so say it once here.
                if image == "" and settings["pywalfox"] then
                    text.notice = "Pywalfox: no wallpaper (awww) — the theme goes without it."
                end
                detect(function(found)
                    if mine ~= generation then next(); return end
                    local plan = E.plan(catalog, templates, palette, {
                        env = ENV, config_dir = DATA, image = image,
                        enabled = settings, detect = found,
                    })
                    local frame_bg_hex = frame_bg and palette:token("background", "default", "hex_stripped") or nil
                    local reload_pywalfox = nil
                    for _, item in ipairs(plan) do
                        if item.id == "umbriel" and frame_bg_hex then
                            -- opt-in "Frame fill": the window frame fill (slot 0.25) takes the window background
                            item.content = item.content:gsub('(accent_secondary%s*=%s*"#)[%x]+(")', "%1" .. frame_bg_hex .. "FF%2")
                        end
                        write_item(item)
                        if item.reload == "pywalfox" then reload_pywalfox = palette.active end
                    end
                    if reload_pywalfox then
                        -- Pywalfox's own light/dark switch, so Firefox follows this mode
                        -- instead of the hour. Its pywal file stays dark-shaped either way.
                        --  Then `update`, which is what carries the colours: the switch alone only
                        --  tells Firefox which side of the theme to use, so without it Firefox keeps
                        --  the palette it last read and a colour change never reaches it.
                        enqueue(function(step)
                            run("pywalfox", { reload_pywalfox }, function()
                                run("pywalfox", { "update" }, function() step() end)
                            end)
                        end)
                    end
                    next()
                end)
            end)
        end)
    end)
end

local function schedule()
    touch()
    generation = generation + 1
    local mine = generation
    -- The facts only carry the eleven roles; the wider set and the terminal's colours come from the file,
    -- re-read here so a palette change reaches them too.
    after(250, function()
        if mine == generation then
            read_shell_palette(false, function() if mine == generation then apply() end end)
        end
    end)
end

-- ── the panel ──────────────────────────────────────────────────────────────
-- Which copy of the scene is on the panel's monitor: the one whose
-- `screen.K.name` is the name the shell sent (`slot_mon`). Without this the
-- panel would draw on every monitor of the same size.
local function find_monitor()
    local name = text.slot_mon or ""
    local any = false
    for k = 0, 3 do
        local here = name ~= "" and text["screen." .. k .. ".name"] == name
        if fact["mon_c" .. k] ~= here then fact["mon_c" .. k] = here end
        any = any or here
    end
    if fact.mon_known ~= any then fact.mon_known = any end
end
-- A stale `slot_open true` can arrive when the watcher replays what it saved while the scene was down
-- (the panel may have been closed again while the scene was starting). Ask the shell: if its panel is
-- not open, close ours too.
local function verify_open()
    run("pleamar", { "--say", "vitreus", "get ax_open" }, function(out)
        local said = tostring(out or ""):gsub("%s+$", "")
        if said ~= "true" and said ~= "1" and (fact.slot_open == true or fact.slot_open == 1) then
            fact.slot_open = false
        end
    end)
end
on("fact:slot_open", function(value)
    if value == true or value == 1 then touch(); verify_open() end
    find_monitor()
end)
on("text:slot_mon", function()
    if fact.slot_open == true or fact.slot_open == 1 then touch() end
    find_monitor()
end)

on("fact:frame_bg", function(value)
    touch()
    local on = value == true or value == 1
    if frame_bg == on then return end
    frame_bg = on
    save_settings()
    schedule()
end)

on("fact:mode_k", function(value)
    local index = math.floor((tonumber(value) or 0) + 0.5) + 1
    if not MODES[index] or index == mode_index then return end
    mode_index = index
    save_settings()
    schedule()
end)
-- Auto only turns over at 07:00 and 19:00; a check every ten minutes is plenty.
every(600000, function()
    if MODES[mode_index] == "auto" then schedule() end
end)

--  Apps whose switch only means something when the app is installed: turning
--  one on without the app present leaves the switch off, like Vitreus's own
--  settings do with a missing program. Other apps write their own files, so
--  they can be switched on before anything is installed.
local function probe_present(id, done)
    if id == "telegram" then
        local dirs = {
            (ENV.XDG_DATA_HOME or (ENV.HOME .. "/.local/share")) .. "/TelegramDesktop",
            ENV.HOME .. "/.var/app/org.telegram.desktop/.local/share/TelegramDesktop",
        }
        local i = 0
        local function step()
            i = i + 1
            if not dirs[i] then done(false); return end
            run("ls", { dirs[i] }, function(_, code)
                if code == 0 then done(true); return end
                step()
            end)
        end
        step()
        return
    end
    if id == "spicetify" then
        run("ls", { CONFIG .. "/spicetify" }, function(_, code)
            done(code == 0)
        end)
        return
    end
    done(true)
end

for _, app in ipairs(apps) do
    on("fact:app_" .. app.id, function(value)
        touch()
        local on = value == true or value == 1
        if settings[app.id] == on then return end
        if on then
            --  Apps with a probe stay off when the app is not installed,
            --  instead of saving a switch that writes nothing. probe_present
            --  covers Telegram and Spicetify; the rest use the avail facts
            --  set by the last detect run.
            local function enable()
                settings[app.id] = true
                save_settings()
                schedule()
            end
            if app.id == "telegram" or app.id == "spicetify" then
                probe_present(app.id, function(present)
                    if not present then
                        fact["app_" .. app.id] = 0
                        text.notice = app.label .. " is not installed; switch stays off."
                        return
                    end
                    enable()
                end)
                return
            end
            if fact["avail_" .. app.id] == 0 then
                fact["app_" .. app.id] = 0
                text.notice = app.label .. " is not installed; switch stays off."
                return
            end
            enable()
            return
        end
        settings[app.id] = false
        save_settings()
        --  Switched off: the add-on stops writing this app. For the five that own what the app reads
        --  (GIMP, Steam, Pywalfox, Ghostty, Obsidian) that also means giving the file back: "off" has to mean it is theirs again, or
        --  the panel says off while the app still wears our colours. The others only have a file the add-on
        --  owns by name and the app points at, so there is nothing to give back and the last one stays.
        if not takes_over(app.id) then
            text.notice = app.label .. " off: stops writing it; its colours stay."
            return
        end
        restore_apps({ [app.id] = true }, function(kept, err)
            if err then
                text.notice = app.label .. " off. " .. err
            elseif kept > 0 then
                text.notice = app.label .. " off; a file you edited was left."
            else
                text.notice = app.label .. " off and its original is back."
            end
        end)
    end)
end

-- The X in the drawer's title bar is the shell's, but while the panel is out the scene is above the shell: its own
-- `close_hit` zone takes the press and asks the shell to shut the panel. `fact ax_open false` and not `emit
-- ax_toggle`: an outside set fact fires the shell's own `on("fact:ax_open")`, and `ax_toggle` toggles the FIRST
-- add-on with a drawer in the pill, not necessarily this one.
on("close_me", function()
    run("pleamar", { "--say", "vitreus", "fact ax_open false" }, function() end)
end)

on("restore_originals", function()
    touch()
    local ids = {}
    for _, app in ipairs(apps) do ids[app.id] = true end
    restore_apps(ids, function(kept, err)
        if err then text.notice = err; return end
        --  The five that had something of the person's are switched off too, or the next palette change writes over
        --  what has just been put back and the button would be undone a second later.
        local off = 0
        for _, app in ipairs(apps) do
            if takes_over(app.id) and settings[app.id] then
                settings[app.id] = false
                fact["app_" .. app.id] = false
                off = off + 1
            end
        end
        if off > 0 then save_settings() end
        if kept > 0 then
            text.notice = "Originals restored; an edited file was left."
        else
            text.notice = off > 0 and "Originals restored and those apps switched off."
                or "Originals restored."
        end
    end)
end)

for _, role in ipairs(ROLES) do
    on("fact:pal_" .. role .. "_r", schedule)
end

-- ── on demand: leaving, and the watcher that starts the scene again ──────────
-- The watcher keeps the scene's `pleamar --say` socket while the scene is down:
-- when the shell opens the panel (`slot_open`, `slot_mon`...) or a palette fact
-- arrives, it replays the lines to the scene it has just started. It wakes it too
-- when palette.json changes or Auto crosses 07:00 / 19:00. The shell's switch
-- going off writes `watch.stop` = 1 (stop_fact) and the watcher leaves.
--
-- Watcher's --daemon only exits 0 once a watcher holds the lock (this one or the
-- one already running), so the code tells "there is one to start us again" from
-- "python3 is missing or it failed". The scene only leaves when that is true; it
-- checks again right before leaving (and starts one if it had gone).

-- The keeper first (Vitreus starts the scene under vitreus-keep), or it starts the scene again.
local function quit_now()
    run("pkill", { "-f", "vitreus-keep .*/pleamarthemes[.]plm" }, function()
        run("pleamar", { "--say", "pleamarthemes", "quit" }, function(_, code)
            if code ~= 0 then
                -- (the say did not reach the socket: no keeper left and nobody else to stop it)
                run("pkill", { "-f", "pleamar --scene .*/pleamarthemes[.]plm" }, function() end)
            end
        end)
    end)
end

-- The programs run in the scene's folder (pleamar), so the add-on's own folder is the cwd here.
local function watcher(done)
    -- (stop file 0 first: a watcher left over from a stop finds it and goes)
    pcall(sys.call, "files.write", "watch.stop", "0")
    run("bin/pleamar-themes-watch", { "--daemon", "--scene", "pleamarthemes.plm", "--data", DATA, "--palette", SHELL_PALETTE }, function(_, code)
        local ok = code == 0
        watch_ok = ok
        done(ok)
    end)
end

local function start_watcher(tries_left)
    watcher(function(ok)
        -- (one more try soon; without python3 the scene stays up as it always did)
        if not ok and tries_left > 0 then after(1500, function() start_watcher(tries_left - 1) end) end
    end)
end

local function leave()
    if leave_started then return end
    leave_started = true
    local mark = activity
    -- Make sure a watcher is there before going: if none is (or python3 is gone), stay up instead.
    watcher(function(ok)
        -- Ready to leave only if nothing has happened meanwhile (a palette change or the panel opening
        -- during the watcher's round trip is not thrown away).
        if ok and activity == mark then
            quit_now()
        else
            leave_started = false
            idle_ticks = 0
        end
    end)
end

on("fact:themes_off", function(value)
    if value ~= true and value ~= 1 then return end
    pcall(sys.call, "files.write", "watch.stop", "1")
    after(900, function() fact.themes_off_done = true end)
end)

every(1000, function()
    if leave_started or not watch_ok or fact.slot_open == true then idle_ticks = 0 return end
    if busy then idle_ticks = 0 return end
    idle_ticks = idle_ticks + 1
    if idle_ticks >= IDLE_TICKS then leave() end
end)

start_watcher(2)
seed_look()
seed_palette(function() after(800, apply) end)
