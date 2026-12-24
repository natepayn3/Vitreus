-- The About page of the settings (System): the build this shell runs from, how things stand with it (the hero card: `about_st` and its
-- headline), what is new, and how to update it. Vitreus is a git
-- checkout in its config folder, so its build is that commit plus pleamar's version. Checking is a `git fetch`,
-- updating is `git reset --hard` to the remote's tip (edits to tracked files are first saved as a patch in .git), and after it the shell is started again
-- the way the Bar page does it: a command left running on its own (`setsid`) that asks this one to quit and opens the
-- scene afresh (after the pull, `install.sh --refresh` sets up what the new version needs). ssh is told not to ask for anything, so a fetch that needs a passphrase fails instead of hanging.
return function(key, with_dirs)
    local A = { busy = false, dir = nil, src = nil, shell_behind = 0, pl_behind = 0 }
    -- A reload of this logic (an update rewrites it) leaves the scene's facts as they were: a check cut off in the middle would stay "Checking…" for good.
    fact.about_busy = false
    local trf = require("logic/i18n")()
    -- The line under the headline; with none, the card spreads out (`about_noted`). The old words stay while they fade.
    local function note(t)
        fact.about_noted = t ~= ""
        if t ~= "" then text.about_note = t end
    end
    -- How things stand, for the page's hero card: 0 not looked yet, 1 looking, 2 up to date, 3 updates ready, 4 updating, 5 restarting, 6 it failed.
    local ST = { unknown = 0, looking = 1, current = 2, ready = 3, updating = 4, restarting = 5, failed = 6 }
    local st_now = ST.unknown
    local function headline()
        local n = math.floor(tonumber(fact.about_behind) or 0)
        text.about_head = ({ [0] = tr("Ready to check"), tr("Looking for updates…"), tr("You're up to date"),
            n == 1 and tr("1 update ready") or trf("{n} updates ready", { n = n }), tr("Updating…"), tr("Restarting…"), tr("That didn't work") })[st_now]
    end
    -- Its three parts: Vitreus, pleamar and the add-ons, each with its version or how much waits for it. `A.known`: the last check got an answer.
    local function parts()
        local function part(t, version, n)
            local k = 0
            if st_now == ST.looking then k = 1
            elseif st_now == ST.updating then k = (n or 0) > 0 and 1 or 2
            elseif A.known then k = n > 0 and 3 or 2 end
            local d = k == 3 and (n == 1 and tr("1 update waiting") or trf("{n} updates waiting", { n = n })) or version
            return { t = t, d = d ~= "" and d or "…", k = k }
        end
        model.about_parts = {
            part("Vitreus", (A.short or "") .. (A.day and (" · " .. A.day) or ""), A.shell_behind or 0),
            part("pleamar", A.pl_version or "", A.pl_behind or 0),
            part(tr("Add-ons"), A.addon_count and trf("{n} bundled", { n = A.addon_count }) or "", A.addons_behind or 0),
        }
    end
    local function stand(s)
        st_now = s
        fact.about_st = s
        if s == ST.failed then A.known = false end
        headline()
        parts()
    end
    -- The count too: kept from before the reload, with busy cleared, it lit Update & restart with nothing left to fetch (the reload an update's
    -- own reset sets off did that). Not known until the next check.
    fact.about_behind = -1
    note("")
    fact.about_warned = false
    fact.about_restarting = false
    stand(ST.unknown)
    -- pleamar's source folders that matter to this shell: pleamar itself, and pleamar-wm when it is installed (a pleamar-alone install has no pleamar-wm, and nothing to tell about it). (The
    -- installer, `pleamar-update`, also keeps Marea's source, another shell: nothing of Vitreus's to be told about.)
    local COUNT_URL = "https://github.com/natepayn3/Vitreus/releases/latest/download/updated"
    local RESTART = [[
P="$1"; L="$2"
export PATH="$HOME/.local/bin:$PATH"
pleamar --say vitreus quit >/dev/null 2>&1
i=0
while pgrep -f "^([^ ]*/)?pleamar --scene $P" >/dev/null && [ $i -lt 15 ]; do sleep 0.2; i=$((i+1)); done
pkill -f "^([^ ]*/)?pleamar --scene $P"
pkill -f "^([^ ]*/)?pleamar --scene .*/vitreus/desktop"  # the desktop widgets restart with the shell (their keepers start them again)
# and the add-ons that are running, the shell's own and the person's: an update has just rewritten their files under them, and a scene read
# again in place keeps the surfaces it was started with (one that went from a copy per monitor to a single panel kept all its copies, #62)
pkill -f "^([^ ]*/)?pleamar --scene .*/vitreus/addons/"
pkill -f "^([^ ]*/)?pleamar --scene .*/pleamar/vitreus-addons/"
sleep 0.3
[ "$(stat -c %s "$L" 2>/dev/null || echo 0)" -gt 1048576 ] && mv -f "$L" "$L.1"
# under its keeper when there is one (bin/vitreus-keep): a keeper already looking after it starts it again itself
command -v vitreus-keep >/dev/null 2>&1 && exec vitreus-keep "$P" "$L"
exec pleamar --scene "$P" --no-hud >>"$L" 2>&1
]]
    local SSH = "core.sshCommand=ssh -o BatchMode=yes -o ConnectTimeout=15 -o ServerAliveInterval=5 -o ServerAliveCountMax=3"

    local function busy(b, msg, patience, st)
        A.busy = b
        stand(st)
        fact.about_busy = b
        if msg then note(msg) end
        -- A network command that hangs (a connection that stalls instead of failing, on a flaky network) must not leave the page
        -- busy for good, so after a while it lets go of it: the page is usable again, and a late answer only fills in its text.
        A.gen = (A.gen or 0) + 1
        if b then
            local mine = A.gen
            after(patience or 45000, function()
                if A.gen == mine and A.busy then
                    A.busy = false
                    fact.about_busy = false
                    stand(ST.failed)
                    note(tr("That took too long and was given up on. Check the network and try again."))
                end
            end)
        end
    end

    local function git(args, cb)
        local full = { "-C", A.dir, "-c", SSH }
        for _, a in ipairs(args) do full[#full + 1] = a end
        run("git", full, cb)
    end

    -- The same, in one of pleamar's source folders (the ones `pleamar-update` keeps).
    local function git_in(repo, args, cb)
        local full = { "-C", A.src .. "/" .. repo, "-c", SSH }
        for _, a in ipairs(args) do full[#full + 1] = a end
        run("git", full, cb)
    end

    -- Is version a ("0.3.11") newer than b ("0.3.9")? Numbers, part by part: as text, 0.3.9 would come out ahead.
    local function newer(a, b)
        local x, y = {}, {}
        for n in a:gmatch("%d+") do x[#x + 1] = tonumber(n) end
        for n in b:gmatch("%d+") do y[#y + 1] = tonumber(n) end
        for i = 1, math.max(#x, #y) do
            local p, q = x[i] or 0, y[i] or 0
            if p ~= q then return p > q end
        end
        return false
    end

    local function lines(out)
        local t = {}
        for l in (out or ""):gmatch("[^\n]+") do t[#t + 1] = l end
        return t
    end

    -- The hero's second line: the version, and how long ago the last check that got an answer was (kept, so it survives a restart).
    local function when()
        local ago
        if A.checked then
            local s = math.max(0, os.time() - A.checked)
            local m, h, d = math.floor(s / 60), math.floor(s / 3600), math.floor(s / 86400)
            ago = m < 1 and tr("checked just now") or h < 1 and trf("checked {n} min ago", { n = m }) or d < 1 and trf("checked {n} h ago", { n = h })
                or d == 1 and tr("checked yesterday") or trf("checked {n} days ago", { n = d })
        end
        ago = ago or tr("not checked yet")
        text.about_when = ago:sub(1, 1):upper() .. ago:sub(2)      -- (a line of its own: it starts with a capital)
    end
    local function checked_now()
        A.checked = os.time()
        pcall(sys.call, "files.write", "update-checked.json", { at = A.checked })
        when()
    end

    -- What Update would replace: tracked files changed here and commits the remote does not have. Not counted: the bundled add-ons (their own
    -- updater rewrites them) and the `screens:` line the Lock screen page keeps. It only matters when the shell itself is behind (nothing else resets it).
    local function own_changes()
        if A.shell_behind <= 0 then fact.about_warned = false; return end
        run("grep", { "-oE", "^\\[[a-z0-9-]+\\]", A.dir .. "/addons/bundled.toml" }, function(names)
            local args = { "diff", "HEAD", "--numstat", "-I^        screens: ", "-I^    surface [{]", "--", "." }
            for id in (names or ""):gmatch("%[([%w%-]+)%]") do args[#args + 1] = ":(exclude)addons/" .. id end
            git(args, function(out)
                git({ "rev-list", "--count", "@{u}..HEAD" }, function(ahead)
                    local f, c = #lines(out), tonumber(lines(ahead)[1] or "") or 0
                    local said = {}
                    if f > 0 then
                        said[#said + 1] = f == 1 and tr("You changed 1 of the shell's files. Updating replaces it; your changes are saved as a patch in .git first.")
                            or trf("You changed {n} of the shell's files. Updating replaces them; your changes are saved as a patch in .git first.", { n = f })
                    end
                    if c > 0 then
                        said[#said + 1] = c == 1 and tr("1 commit here isn't on GitHub: push it first, or updating drops it.")
                            or trf("{n} commits here aren't on GitHub: push them first, or updating drops them.", { n = c })
                    end
                    text.about_warn = table.concat(said, " ")
                    fact.about_warned = #said > 0
                end)
            end)
        end)
    end

    -- What is new: what is waiting (the shell's changes, then pleamar's, then the add-ons'), or, with nothing waiting, this version's latest.
    local function news()
        local list = { "log", "--no-merges", "--format=%cd%x09%s", "--date=format:" .. tr("%b %d"), "-9" }
        local function rows(out, who, into)
            for _, l in ipairs(lines(out)) do
                local d, s = l:match("^([^\t]*)\t(.*)$")
                if d then into[#into + 1] = { t = (who and who .. " · " or "") .. s, d = d } end
            end
        end
        local function show(r)
            while #r > 8 do table.remove(r) end
            model.about_news = r
        end
        local waiting = (tonumber(fact.about_behind) or 0) > 0
        local function with(range) local a = { table.unpack(list) }; if range then a[#a + 1] = range end; return a end
        if not waiting then
            return git(with(), function(out) local r = {}; rows(out, nil, r); show(r) end)
        end
        git(with("HEAD..@{u}"), function(out)
            git_in("pleamar", with("HEAD..@{u}"), function(pout)
                local r = {}
                rows(out, nil, r)
                rows(pout, "pleamar", r)
                for _, l in ipairs(A.addon_lines or {}) do r[#r + 1] = { t = l, d = tr("add-on") } end
                show(r)
            end)
        end)
    end

    -- This shell's commit, its branch, whether there is anything of yours not committed, and pleamar's version.
    local function read_build()
        git({ "log", "-1", "--format=%h%n%cd%n%s", "--date=format:" .. tr("%b %d, %Y") }, function(out, code)
            local l = lines(out)
            if code ~= 0 or #l < 3 then
                text.about_commit = tr("not a git checkout")
                text.about_date = ""
                text.about_sub = ""
                return
            end
            A.short = l[1]
            A.day = l[2]:match("^(.-),? %d%d%d%d$") or l[2]      -- the day without its year
            when()
            parts()
            text.about_date = l[2]
            text.about_sub = l[3]
            git({ "rev-parse", "--abbrev-ref", "HEAD" }, function(b)
                local branch = lines(b)[1] or ""
                git({ "status", "--porcelain", "--untracked-files=no" }, function(st)
                    local dirty = #lines(st) > 0
                    text.about_commit = l[1] .. (branch ~= "" and (" · " .. branch) or "") .. (dirty and (" · " .. tr("local changes")) or "")
                end)
            end)
        end)
        run("pleamar", { "--version" }, function(out)
            text.about_pl = lines(out)[1] or tr("unknown")
            A.pl_version = (out or ""):match("pleamar (%d[%d%.]*)")
            parts()
        end)
        run("grep", { "-cE", "^\\[", A.dir .. "/addons/bundled.toml" }, function(out)
            A.addon_count = tonumber(lines(out)[1] or "")
            parts()
        end)
    end

    local function check(after)
        if A.busy then return end
        busy(true, "", nil, ST.looking)
        git({ "fetch", "--quiet" }, function(_, code)
            if code ~= 0 then
                fact.about_behind = -1
                fact.about_warned = false          -- nothing known to be waiting: the notice and the list of it go too
                news()
                return busy(false, tr("Couldn't reach the remote. Is there a network, and an ssh key that needs no passphrase?"), nil, ST.failed)
            end
            git({ "rev-list", "--count", "HEAD..@{u}" }, function(behind, c1)
                git({ "rev-list", "--count", "@{u}..HEAD" }, function(ahead, c2)
                    local n = tonumber(lines(behind)[1] or "")
                    local m = tonumber(lines(ahead)[1] or "") or 0
                    if c1 ~= 0 or n == nil then
                        fact.about_behind = -1
                        return busy(false, tr("This branch doesn't follow a remote one, so there is nothing to check."), nil, ST.failed)
                    end
                    A.shell_behind = n
                    -- Then pleamar itself: its source folders, fetched and counted the same way.
                    A.pl_behind = 0
                    local repos = { "pleamar" }
                    local pl_unreachable = false
                    local function repo(i)
                        local r = repos[i]
                        if not r then
                            -- The source folder being current says nothing about the program that runs: that one only changes when
                            -- `pleamar-update` builds it. So the version it reports is also compared with the one the source holds.
                            run("pleamar", { "--version" }, function(vout)
                                run("grep", { "-m1", "^version", A.src .. "/pleamar/Cargo.toml" }, function(gout)
                                    local have = (vout or ""):match("pleamar (%d[%d%.]*)")
                                    local src = (gout or ""):match('"(%d[%d%.]*)"')
                                    local unbuilt = have ~= nil and src ~= nil and newer(src, have)
                                    local waiting = A.pl_behind
                                    if unbuilt and waiting == 0 then waiting = 1 end
                                    -- The bundled add-ons live in their own repositories: a newer release of one counts as an update too.
                                    run("vitreus-sync-addons", { "newer" }, function(aout)
                                    local newer_addons = lines(aout)
                                    A.addons_behind = #newer_addons
                                    A.addon_lines = newer_addons
                                    fact.about_behind = A.shell_behind + waiting + A.addons_behind
                                    A.pl_behind = waiting
                                    A.known = true
                                    -- The list on the card says how much waits for each part: here, only what it does not.
                                    local notes = {}
                                    if unbuilt then notes[#notes + 1] = trf("pleamar {v} is downloaded but not installed yet.", { v = src }) end
                                    if A.shell_behind > 0 and waiting > 0 then
                                        notes[#notes + 1] = tr("Both have updates: press Update & restart twice (pleamar first, then the shell).")
                                    end
                                    if pl_unreachable then notes[#notes + 1] = tr("Couldn't reach pleamar's source to look for newer ones.") end
                                    local some = fact.about_behind > 0
                                    busy(false, table.concat(notes, " "), nil, some and ST.ready or ST.current)
                                    checked_now()
                                    own_changes()
                                    news()
                                    if some then fact.about_news_open = true end
                                    if after then after() end
                                    end)
                                end)
                            end)
                            return
                        end
                        git_in(r, { "fetch", "--quiet" }, function(_, fc)
                            if fc ~= 0 then
                                if r == "pleamar" then pl_unreachable = true end
                                return repo(i + 1)
                            end
                            git_in(r, { "rev-list", "--count", "HEAD..@{u}" }, function(o, rc)
                                local k = tonumber(lines(o)[1] or "")
                                if rc == 0 and k then A.pl_behind = A.pl_behind + k end
                                repo(i + 1)
                            end)
                        end)
                    end
                    run("which", { "pleamar-wm" }, function(_, c)
                        if c == 0 then repos[#repos + 1] = "pleamar-wm" end
                        repo(1)
                    end)
                end)
            end)
        end)
    end

    local function restart()
        with_dirs(function(d)
            note(tr("Your windows stay as they are."))
            fact.about_busy = true
            stand(ST.restarting)
            run("setsid", { "-f", "sh", "-c", RESTART, "sh", d.conf .. "/vitreus.plm", d.data .. "/vitreus.log" }, function() end)
        end)
    end

    on("about_check", function() check() end)
    -- The page came into view: a look of its own when the last one is not known, failed or is half an hour old.
    on("about_open", function()
        when()
        if A.busy or A.restarting or not A.dir then return end
        if st_now == ST.unknown or st_now == ST.failed or os.time() - (A.checked or 0) > 1800 then return check() end
        own_changes()
    end)
    -- System packages: the scene has opened the dashboard on its System tab, which puts the updater away as it changes; it is opened once that is past.
    on("about_pkgs_open", function()
        after(350, function() fact.aup_open = true; emit("aur_check") end)
    end)
    every(60000, when)
    table.insert(lang_hooks, function() headline(); parts(); when(); own_changes(); news() end)
    -- Restart does not wait for a check or an update to finish (or to hang): it is the way out of one, and it only guards
    -- against being pressed twice.
    on("about_restart", function()
        if A.restarting then return end
        A.restarting = true
        fact.about_restarting = true
        restart()
    end)
    -- `resume`: the second half of an update that pleamar's own restart cut in two. pleamar is built by then, so only the
    -- Vitreus step is left, and it must not depend on the "pleamar has updates" count (which is 0 by now).
    local function do_update(resume)
        if resume then A.pl_behind = 0 end
        if A.busy or (not resume and (fact.about_behind or 0) <= 0) then return end
        -- pleamar first, then Vitreus (`pleamar-update` pulls its source and builds it, which takes minutes): the newest
        -- Vitreus files may need the newest pleamar, so they are only pulled once it is in place, and the shell is
        -- only started again after both. If pleamar fails, Vitreus is left as it was.
        local update_shell
        local function pleamar_first()
            if A.pl_behind <= 0 then return update_shell() end
            busy(true, tr("Updating pleamar: building it, this takes a few minutes…"), 1800000, ST.updating)
            -- Installing the new pleamar makes the running one start again by itself (it watches its own binary), which ends this
            -- logic before the Vitreus step below. So the step is left written down, and the shell that starts again carries it out.
            pcall(sys.call, "files.write", "update-pending.json", { pending = true })
            -- Every build of pleamar-wm rewrites its Cargo.lock (it records pleamar's version, which upstream commits only now
            -- and then). `pleamar-update` takes a repo with changes as "yours" and does not pull it, so the same updates
            -- would be offered for ever. That file is a build artifact: put it back first.
            local function clean_lock(i)
                local r = ({ "pleamar", "pleamar-wm" })[i]
                if not r then
                    return run("pleamar-update", {}, function(_, code)
                        -- Not cleared here: pleamar's own restart may land any moment now and cut this chain, and the shell that
                        -- starts again must still find the Vitreus step written down. It is cleared once that step is past.
                        if code ~= 0 then
                            pcall(sys.call, "files.write", "update-pending.json", { pending = false })
                            return busy(false, tr("Couldn't update pleamar. Try `pleamar-update` in a terminal to see why."), nil, ST.failed)
                        end
                        A.pl_behind = 0
                        update_shell()
                    end)
                end
                git_in(r, { "checkout", "--", "Cargo.lock" }, function() clean_lock(i + 1) end)
            end
            clean_lock(1)
        end
        update_shell = function()
        busy(true, tr("The shell starts again by itself when it is done."), nil, ST.updating)
        if A.shell_behind <= 0 then
            pcall(sys.call, "files.write", "update-pending.json", { pending = false })
            if (A.addons_behind or 0) <= 0 then return restart() end
            -- Only add-ons are behind: no pull, but install.sh --refresh fetches their newest releases.
            return run("setsid", { "-w", "sh", A.dir .. "/install.sh", "--refresh" }, function() restart() end)
        end
        -- Which monitors show the bar and the lock screen is kept in the `screens:` line of each scene (the Bar and Lock
        -- screen pages write it, and the choice itself is in bar.json / the lock screen's settings). A line changed that way
        -- is a change of the working tree, and git will not pull over a file it finds changed. So the stock lines are put
        -- back for the pull and the chosen ones written again after it, which is what install.sh does too.
        local BAR_FILE, LOCK_FILE = "/vitreus.plm", "/lockscreen/lockscreen.plm"
        local function screens_in(src, which)
            for line in (src or ""):gmatch("[^\n]+") do
                if which == "bar" then
                    if line:match("^    surface {") then return line:match("screens:%s*([^;]*);") end
                else
                    local v = line:match("^        screens:%s*(.-)%s*$")
                    if v then return v end
                end
            end
        end
        local function plausible(v) return type(v) == "string" and v ~= "" and v:match('^[%w%._%-", ]+$') ~= nil end
        local function write_screens(bar, lock, cb)
            local steps = {}
            if plausible(bar) then
                steps[#steps + 1] = { "-i", "-E", "/^    surface \\{/s/screens: [^;]*;/screens: " .. bar .. ";/", A.dir .. BAR_FILE }
            end
            if plausible(lock) then
                steps[#steps + 1] = { "-i", "-E", "/^        screens: /s/screens: .*/screens: " .. lock .. "/", A.dir .. LOCK_FILE }
            end
            local function nxt(i)
                if not steps[i] then return cb() end
                run("sed", steps[i], function() nxt(i + 1) end)
            end
            nxt(1)
        end
        local function read_file(rel, cb) run("grep", { "-s", "", A.dir .. rel }, function(out) cb(out or "") end) end
        read_file(BAR_FILE, function(bar_now)
            read_file(LOCK_FILE, function(lock_now)
                git({ "show", "HEAD:vitreus.plm" }, function(bar_head)
                    git({ "show", "HEAD:lockscreen/lockscreen.plm" }, function(lock_head)
                        local bar_mine, lock_mine = screens_in(bar_now, "bar"), screens_in(lock_now, "lock")
                        local bar_stock, lock_stock = screens_in(bar_head, "bar"), screens_in(lock_head, "lock")
                        -- The bar's line is not kept: the scene is always one copy per monitor (`screens: each`, the choice is in bar.json), and an old line
                        -- that names one monitor, put into the new file, leaves out `$screen` and the scene does not load.
                        local bar_changed = false
                        local lock_changed = lock_mine ~= nil and lock_stock ~= nil and lock_mine ~= lock_stock
                        write_screens(bar_changed and bar_stock or nil, lock_changed and lock_stock or nil, function()
                            -- Update means the folder becomes exactly what main is: whatever was changed or committed here is
                            -- overwritten, on purpose (only the screens choice is kept, put into the new files before they replace the old ones).
                            git({ "fetch", "--quiet" }, function(_, fcode)
                            -- Count my updates (About): one download of an empty file on the latest GitHub release, whose public download count is
                            -- then how many update. Nothing is sent with it. Left running on its own (`setsid -f`) so the restart does not cut it off.
                            if fcode == 0 and (fact.about_count == true or fact.about_count == 1) then
                                run("setsid", { "-f", "curl", "-fsSL", "-o", "/dev/null", "-m", "15", COUNT_URL }, function() end)
                            end
                            -- The scene reloads itself the moment its file is saved, so the stock `screens:` line must never be on disk,
                            -- not even for the moment between the reset and writing the chosen one: the new files with the chosen lines are
                            -- made first (in .git) and moved over the reset ones in the same command.
                            local keep = [[
cd "$1" || exit 1
g=$(git rev-parse --git-dir) || exit 1
# The reset below throws away edits to tracked files: keep them as a patch first (git apply it to get them back).
git diff --quiet HEAD 2> /dev/null || git diff HEAD > "$g/vitreus-local-changes-$(date +%Y%m%d-%H%M%S).patch" 2> /dev/null
if [ -n "$2" ]; then git show @{u}:vitreus.plm | sed -E "/^    surface \{/s/screens: [^;]*;/screens: $2;/" > "$g/keep-bar" || exit 1; fi
if [ -n "$3" ]; then git show @{u}:lockscreen/lockscreen.plm | sed -E "/^        screens: /s/screens: .*/screens: $3/" > "$g/keep-lock" || exit 1; fi
git reset --hard --quiet @{u} || exit 1
[ -n "$2" ] && mv "$g/keep-bar" vitreus.plm
[ -n "$3" ] && mv "$g/keep-lock" lockscreen/lockscreen.plm
# The rest is left to a command of its own: the reset has just rewritten this logic, and the scene reads it again at once, which ends
# whatever it was waiting for. Waiting here for the refresh and then restarting from here left the shell running unrestarted.
setsid -f sh -c "$4" sh "$1" "$5" "$6" "$7" </dev/null >/dev/null 2>&1
exit 0]]
                            -- After the pull: what this version needs besides it (new helpers, autostart lines, binds) is what install.sh does
                            -- without questions or sudo (--refresh); it also says which packages are missing, and the shell tells you once it is
                            -- back, since only you can install those. Then the restart.
                            local after_pull = [[
out=$(sh "$1/install.sh" --refresh 2>/dev/null)
m=$(printf '%s\n' "$out" | sed -n 's/^.*vitreus-missing: *//p' | head -n 1)
case "$m" in
  ""|*[!A-Za-z0-9._+\ -]*) ;;
  *) setsid -f sh -c 'o=$(busctl --user status org.freedesktop.Notifications 2>/dev/null | sed -n "s/^PID=//p"); i=0
     while [ $i -lt 120 ]; do sleep 1; i=$((i+1)); n=$(busctl --user status org.freedesktop.Notifications 2>/dev/null | sed -n "s/^PID=//p"); [ -n "$n" ] && [ "$n" != "$o" ] && break; done
     sleep 3; notify-send -a Vitreus "Vitreus updated" "Some features need packages: sudo pacman -S $1"' sh "$m" </dev/null >/dev/null 2>&1 ;;
esac
exec sh -c "$2" sh "$3" "$4"]]
                            -- Cleared before the reset, not after: the reload the reset sets off ends this logic, and a mark left behind
                            -- would have every start after it carry out the "rest of the update" again, a restart each time.
                            pcall(sys.call, "files.write", "update-pending.json", { pending = false })
                            run("setsid", { "-w", "sh", "-c", keep, "sh", A.dir, (bar_changed and plausible(bar_mine)) and bar_mine or "", (lock_changed and plausible(lock_mine)) and lock_mine or "",
                                after_pull, RESTART, A.dir .. "/vitreus.plm", A.data .. "/vitreus.log" }, function(_, rcode)
                                if rcode ~= 0 then
                                    return busy(false, tr("Couldn't update: couldn't reach the remote. Check the network and try again."), nil, ST.failed)
                                end
                                -- (usually not reached: the reset has reloaded this logic by now. Ten minutes: the refresh fetches the add-ons'
                                -- releases too, and Update must not come back while it runs)
                                busy(true, tr("The shell starts again by itself when it is done."), 600000, ST.updating)
                            end)
                            end)
                        end)
                    end)
                end)
            end)
        end)
        end
        pleamar_first()
    end
    -- Count my updates (About): on unless switched off, kept in count-updates.json.
    do
        local ok, saved = pcall(sys.ask, "files.read", "count-updates.json", "json")
        fact.about_count = not (ok and type(saved) == "table" and saved.on == false)
    end
    on("about_count_toggle", function()
        local on_now = not (fact.about_count == true or fact.about_count == 1)
        fact.about_count = on_now
        pcall(sys.call, "files.write", "count-updates.json", { on = on_now })
    end)
    on("about_update", function() do_update() end)
    -- The dashboard's SHELL chip (pages/systab.plm): the first press arms it, a second within four seconds is About's Update & restart.
    fact.about_armed = false
    on("about_badge", function()
        if A.busy then return end
        if fact.about_armed == true or fact.about_armed == 1 then
            fact.about_armed = false
            return do_update()
        end
        fact.about_armed = true
        A.arm = (A.arm or 0) + 1
        local mine = A.arm
        after(4000, function() if A.arm == mine then fact.about_armed = false end end)
    end)

    -- A quiet check in the background (a minute and a half after the shell starts, then every six hours): when the remote has commits this
    -- checkout does not, ONE critical notification says so and lists what is new (the commits' subjects, newest first). It is sent once
    -- for each new tip of the remote (kept in update-notified.json), so waiting does not repeat it. Nothing is said when the network is down.
    local function esc(t) return (t:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end
    local function announce()
        if A.busy or not A.dir then return end
        git({ "fetch", "--quiet" }, function(_, code)
            if code ~= 0 then return end
            git({ "rev-parse", "@{u}" }, function(head, c0)
                local tip = lines(head)[1]
                if c0 ~= 0 or not tip or not tip:match("^%x+$") then return end
                local ok, saved = pcall(sys.ask, "files.read", "update-notified.json", "json")
                if ok and type(saved) == "table" and saved.tip == tip then return end
                local function tell(subs)
                    if #subs == 0 then return end
                    local body, shown = {}, math.min(#subs, 6)
                    for i = 1, shown do body[i] = "• " .. esc(subs[i]) end
                    if #subs > shown then body[#body + 1] = "…and " .. (#subs - shown) .. " more" end
                    body[#body + 1] = ""
                    body[#body + 1] = tr("Update it in Settings › Update.")
                    pcall(sys.call, "files.write", "update-notified.json", { tip = tip })
                    run("notify-send", { "-u", "critical", "-a", "Vitreus", tr("Vitreus update available"), table.concat(body, "\n") }, function() end)
                end
                git({ "log", "--no-merges", "--format=%s", "HEAD..@{u}" }, function(out, c1)
                    if c1 ~= 0 then return end
                    local subs = lines(out)
                    if #subs > 0 then return tell(subs) end
                    -- only merges: say what they say rather than nothing
                    git({ "log", "--format=%s", "HEAD..@{u}" }, function(out2, c2)
                        if c2 == 0 then tell(lines(out2)) end
                    end)
                end)
            end)
        end)
    end
    after(90000, announce)
    every(6 * 3600 * 1000, announce)

    with_dirs(function(d)
        A.dir = d.conf
        A.data = d.data
        A.src = (d.data:gsub("/vitreus$", "/src"))
        do
            local ok, saved = pcall(sys.ask, "files.read", "update-checked.json", "json")
            if ok and type(saved) == "table" and tonumber(saved.at) then A.checked = tonumber(saved.at) end
        end
        read_build()
        news()
        -- The count the dashboard's SHELL chip shows comes from a check: one quietly a minute after the start, then every six hours (beside the
        -- notification's own fetch below). A check that cannot reach the remote leaves the count unknown, and the chip hidden.
        after(60000, function() if not A.busy then check() end end)
        every(6 * 3600 * 1000, function() if not A.busy then check() end end)
        -- An update that was cut short by pleamar starting again (see do_update): the Vitreus half is done now, then the restart.
        local ok, saved = pcall(sys.ask, "files.read", "update-pending.json", "json")
        if ok and type(saved) == "table" and saved.pending == true then
            pcall(sys.call, "files.write", "update-pending.json", { pending = false })
            pcall(sys.call, "files.write", "update-trace.json", { step = "resumed", behind = "checking" })
            check(function()
                pcall(sys.call, "files.write", "update-trace.json", { step = "checked", shell_behind = A.shell_behind, busy = A.busy })
                do_update(true)
            end)
        end
    end)
end
