-- Vetris's logic: the game itself. The scene (vetris.plm) draws what is said here and knows none of the rules.
--
-- A well ten wide and twenty deep; pieces of four squares fall into it, one at a time, drawn from a bag of the seven shapes (each comes once before
-- any comes again). A full row goes; rows gone at once are worth more, and so is clearing with piece after piece (a run). Every ten rows is a level,
-- and each level falls faster, with no last one: it ends when a new piece has no room. A game starts at the level chosen before it (1 to 15), and each
-- of those has a best score of its own: higher levels are worth more, so they are not compared.
--
-- The look and the glass are asked of Vitreus when it starts and each time its window gets the keyboard (`get look_v`, as Files and View do);
-- $VETRIS_LOOK names a look instead (0 Glass, 1 Retro, 2 UwU, 3 Cyber, 4 Milk, 5 Paper, 6 Doodle), to see them all without changing the theme.

local COLS, ROWS = 10, 20
local TOP_START = 15        -- the highest level a game can start at
local TITLE, PLAY, PAUSED, OVER = 0, 1, 2, 3

-- The seven shapes: the side of the square each turns in, and its four cells as it is born.
local SHAPES = {
    { n = 4, { 0, 1 }, { 1, 1 }, { 2, 1 }, { 3, 1 } },
    { n = 2, { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } },
    { n = 3, { 1, 0 }, { 0, 1 }, { 1, 1 }, { 2, 1 } },
    { n = 3, { 1, 0 }, { 2, 0 }, { 0, 1 }, { 1, 1 } },
    { n = 3, { 0, 0 }, { 1, 0 }, { 1, 1 }, { 2, 1 } },
    { n = 3, { 0, 0 }, { 0, 1 }, { 1, 1 }, { 2, 1 } },
    { n = 3, { 2, 0 }, { 0, 1 }, { 1, 1 }, { 2, 1 } },
}
-- Where a turn that does not fit is tried next: beside, above, further beside.
local KICKS = { { 0, 0 }, { -1, 0 }, { 1, 0 }, { 0, -1 }, { -2, 0 }, { 2, 0 }, { -1, -1 }, { 1, -1 }, { 0, -2 } }
local SHOUT = { "", "DOUBLE", "TRIPLE", "FOURFOLD!" }
local LINE_SCORE = { 100, 300, 500, 800 }
-- Vitreus's look numbers (`look_v`) as this game's
local LOOKS = { [0] = 0, [1] = 1, [2] = 2, [3] = 3, [4] = 4, [6] = 5, [7] = 6 }
local WAVES = { [0] = "sine", "square", "triangle", "saw", "sine", "triangle", "triangle" }

local st = {
    state = TITLE,
    board = {},          -- [row][col], rows 1..20 from the top: 0 or a colour
    bag = {},
    queue = {},          -- the kinds to come
    kind = 0, cells = {}, x = 0, y = 0,
    hold = 0, hold_used = false,
    score = 0, lines = 0, level = 1, run = 0, last_big = false,
    fall = 0,            -- seconds towards the next row
    resting = 0,         -- seconds it has lain on something
    resets = 0,          -- how many times a move put that wait back
    das_dir = 0, das_t = 0,
    clearing = false,
    vx = 0, vy = 0,
    pop_t = 9,
    look = 0, look_fixed = false,
    muted = false,
    grid = true,         -- the well shows its cells' lines
    start = 1,           -- the level the next game starts at, and the one this game did
    from = 1,
    bests = {},          -- the best score from each of them
    speedup = true,      -- each level falls faster (off: every level falls as the one it started at)
    gen = 0,             -- goes up with every game: a timer of an older one does nothing
    test = nil,          -- $VETRIS_TEST (see new_game)
}

local function trim(s) return ((s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function commas(n)
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

-- ── sound: tones made on the spot, in the look's voice ──
local function tone(t)
    if st.muted then return end
    t.wave = t.wave or WAVES[st.look] or "sine"
    t.volume = (t.volume or 1) * 0.22
    pcall(sound.tone, t)
end
local SCALE = { 523, 587, 659, 784, 880, 1047, 1175, 1319, 1568 }
local snd = {}
function snd.move() tone({ freq = 320, ms = 22, volume = 0.35, release = 20 }) end
function snd.turn() tone({ freq = 520, to = 660, ms = 45, volume = 0.5, release = 30 }) end
function snd.land() tone({ wave = "triangle", freq = 150, to = 90, ms = 70, volume = 0.9, release = 60 }) end
function snd.drop() tone({ wave = "noise", freq = 700, to = 90, ms = 110, volume = 0.7, release = 90 }); tone({ wave = "triangle", freq = 120, to = 60, ms = 130, release = 90 }) end
function snd.hold() tone({ freq = 440, to = 330, ms = 70, volume = 0.5, release = 40 }) end
function snd.clear(n, run)
    local at = math.min(run, 4)
    for i = 1, n + 2 do tone({ freq = SCALE[math.min(at + i, #SCALE)], ms = 85, delay = (i - 1) * 62, volume = 0.75, release = 80, duty = 0.3 }) end
    if n >= 4 then tone({ wave = "noise", freq = 1800, to = 300, ms = 260, volume = 0.45, release = 220 }) end
end
function snd.level() for i, hz in ipairs({ 523, 659, 784, 1047, 1319 }) do tone({ freq = hz, ms = 95, delay = 260 + (i - 1) * 80, volume = 0.8, release = 90 }) end end
function snd.over() for i, hz in ipairs({ 392, 330, 262, 196, 131 }) do tone({ freq = hz, to = hz * 0.94, ms = 190, delay = (i - 1) * 170, volume = 0.8, release = 150 }) end end
function snd.start() for i, hz in ipairs({ 392, 523, 784 }) do tone({ freq = hz, ms = 80, delay = (i - 1) * 75, volume = 0.7, release = 70 }) end end

-- ── what the scene is told ──
local function show_board()
    local rows = {}
    for r = 1, ROWS do
        local row = st.board[r]
        for c = 1, COLS do rows[#rows + 1] = { c = row[c] } end
    end
    model.cells = rows
end

local function show_stats()
    text.score = commas(st.score)
    local waiting = st.state == TITLE or st.state == OVER
    text.level = tostring(st.level)
    text.lines = tostring(st.lines)
    -- (waiting for a game: the best from the level chosen for it)
    text.best = commas(waiting and (st.bests[st.start] or 0) or math.max(st.bests[st.from] or 0, st.score))
end

local function fits(cells, x, y)
    for i = 1, 4 do
        local cx, cy = x + cells[i][1], y + cells[i][2]
        if cx < 0 or cx >= COLS or cy >= ROWS then return false end
        if cy >= 0 and st.board[cy + 1][cx + 1] ~= 0 then return false end
    end
    return true
end

local function landing()
    local y = st.y
    while fits(st.cells, st.x, y + 1) do y = y + 1 end
    return y
end

local function show_piece()
    for i = 1, 4 do
        fact["pbx." .. (i - 1)] = st.cells[i][1]
        fact["pby." .. (i - 1)] = st.cells[i][2]
    end
    fact.pk = st.kind
    fact.gx = st.x
    fact.gy = landing()
end

local function show_queue()
    for i = 1, 3 do fact["nk." .. (i - 1)] = st.queue[i] or 0 end
    fact.hk = st.hold
    fact.hused = st.hold_used
end

local function shout(words, big)
    text.pop = words
    fact.popbig = big == true
    st.pop_t = 0
    fact.popt = 0
end

local function set_state(s)
    st.state = s
    fact.state = s
end

-- ── the bag ──
local function draw_kind()
    if #st.bag == 0 then
        st.bag = { 1, 2, 3, 4, 5, 6, 7 }
        for i = 7, 2, -1 do
            local j = math.random(i)
            st.bag[i], st.bag[j] = st.bag[j], st.bag[i]
        end
    end
    return table.remove(st.bag)
end

local function fill_queue()
    while #st.queue < 4 do st.queue[#st.queue + 1] = draw_kind() end
end

local function save()
    local bests = {}
    for l, b in pairs(st.bests) do bests[tostring(l)] = b end
    pcall(sys.call, "files.write", "vetris.json", { best = st.bests[1] or 0, bests = bests, start = st.start, speedup = st.speedup, grid = st.grid })
end
local function save_best()
    if st.score > (st.bests[st.from] or 0) then
        st.bests[st.from] = st.score
        save()
    end
end

local function game_over()
    set_state(OVER)
    fact.newbest = st.score > (st.bests[st.from] or 0)
    text.final = commas(st.score) .. " points · level " .. st.level
    save_best()
    show_stats()
    snd.over()
end

-- A new piece at the top, in the middle. With no room for it, the game is over.
local function spawn(kind)
    local sh = SHAPES[kind]
    st.kind = kind
    st.cells = {}
    for i = 1, 4 do st.cells[i] = { sh[i][1], sh[i][2] } end
    st.x = math.floor((COLS - sh.n) / 2)
    st.y = (kind == 1) and -1 or 0
    st.fall, st.resting, st.resets = 0, 0, 0
    st.vx, st.vy = st.x, st.y
    fact.vx, fact.vy = st.vx, st.vy
    fact.pon = true
    show_piece()
    if not fits(st.cells, st.x, st.y) then
        game_over()
        return false
    end
    return true
end

local function next_piece()
    fill_queue()
    local kind = table.remove(st.queue, 1)
    fill_queue()
    st.hold_used = false
    show_queue()
    spawn(kind)
end

local function level_of(lines) return st.from + math.floor(lines / 10) end
-- Seconds a row: a little under one at first, a twentieth by level 13, and past level 20 the piece is at the bottom at once.
local function fall_time()
    local l = (st.speedup and st.level or st.from) - 1
    return math.max((0.8 - l * 0.007), 0.05) ^ l
end

-- The piece becomes part of the pile; full rows flash, then go.
local function settle(dropped)
    for i = 1, 4 do
        local cx, cy = st.x + st.cells[i][1], st.y + st.cells[i][2]
        if cy >= 0 then st.board[cy + 1][cx + 1] = st.kind end
    end
    fact.pon = false
    local full = {}
    for r = 1, ROWS do
        local all = true
        for c = 1, COLS do if st.board[r][c] == 0 then all = false; break end end
        if all then full[#full + 1] = r end
    end
    -- the pile near the top warns
    local highest = ROWS + 1
    for r = 1, ROWS do
        for c = 1, COLS do if st.board[r][c] ~= 0 then highest = math.min(highest, r) end end
    end
    if #full == 0 then
        st.run = 0
        fact.danger = highest <= 6
        show_board()
        if not dropped then emit("landed"); snd.land() end
        next_piece()
        return
    end
    local n = #full
    st.run = st.run + 1
    local gain = LINE_SCORE[n] * st.level
    if n == 4 and st.last_big then gain = math.floor(gain * 1.5) end
    if st.run > 1 then gain = gain + 50 * (st.run - 1) * st.level end
    st.last_big = n == 4
    st.score = st.score + gain
    local before = st.level
    st.lines = st.lines + n
    st.level = level_of(st.lines)
    for i = 0, 3 do fact["cr." .. i] = full[i + 1] and (full[i + 1] - 1) or -1 end
    for _, r in ipairs(full) do for c = 1, COLS do st.board[r][c] = 8 end end
    show_board()
    show_stats()
    for i = 1, n do emit("clr." .. (i - 1)) end
    emit("cleared")
    snd.clear(n, st.run)
    local words = SHOUT[n]
    if st.run > 1 then words = (words ~= "" and (words .. " ") or "") .. "RUN ×" .. st.run end
    if words ~= "" then shout(words, n == 4) end
    st.clearing = true
    local gen = st.gen
    after(190, function()
        if gen ~= st.gen then return end
        for i = #full, 1, -1 do table.remove(st.board, full[i]) end
        for _ = 1, n do
            local row = {}
            for c = 1, COLS do row[c] = 0 end
            table.insert(st.board, 1, row)
        end
        for i = 0, 3 do fact["cr." .. i] = -1 end
        fact.danger = (highest + n) <= 6
        show_board()
        st.clearing = false
        if st.level > before then
            emit("levelup")
            snd.level()
            local held_gen = st.gen
            after(520, function() if held_gen == st.gen and st.state == PLAY then shout("LEVEL " .. st.level, true) end end)
        end
        next_piece()
    end)
end

-- ── what the hands do ──
local function moved()
    -- a move while it lies on something gives it a little longer, fifteen times at most
    if st.resting > 0 and st.resets < 15 then st.resting = 0; st.resets = st.resets + 1 end
    show_piece()
end

local function shift(dx)
    if fits(st.cells, st.x + dx, st.y) then
        st.x = st.x + dx
        moved()
        snd.move()
        return true
    end
    return false
end

local function turn(dir)
    if st.kind == 2 then return end
    local n = SHAPES[st.kind].n
    local to = {}
    for i = 1, 4 do
        local cx, cy = st.cells[i][1], st.cells[i][2]
        if dir > 0 then to[i] = { n - 1 - cy, cx } else to[i] = { cy, n - 1 - cx } end
    end
    for _, k in ipairs(KICKS) do
        if fits(to, st.x + k[1], st.y + k[2]) then
            st.cells = to
            st.x, st.y = st.x + k[1], st.y + k[2]
            st.vx = st.x
            if k[2] ~= 0 then st.vy = st.y end
            moved()
            snd.turn()
            return
        end
    end
end

local function drop()
    local to = landing()
    local minx, maxx, miny = 9, 0, 9
    for i = 1, 4 do
        minx = math.min(minx, st.cells[i][1]); maxx = math.max(maxx, st.cells[i][1]); miny = math.min(miny, st.cells[i][2])
    end
    fact.sx = st.x + minx
    fact.sw = maxx - minx + 1
    fact.sy0 = math.max(st.y + miny, 0)
    fact.sy1 = to + miny + 1
    st.score = st.score + 2 * (to - st.y)
    st.y = to
    st.vx, st.vy = st.x, st.y
    fact.vx, fact.vy = st.vx, st.vy
    emit("dropped")
    snd.drop()
    show_stats()
    settle(true)
end

local function hold()
    if st.hold_used then return end
    local was = st.hold
    st.hold = st.kind
    st.hold_used = true
    snd.hold()
    if was == 0 then
        fill_queue()
        local kind = table.remove(st.queue, 1)
        fill_queue()
        show_queue()
        spawn(kind)
    else
        show_queue()
        spawn(was)
    end
end

local function new_game()
    st.gen = st.gen + 1
    st.board = {}
    for r = 1, ROWS do
        st.board[r] = {}
        for c = 1, COLS do st.board[r][c] = 0 end
    end
    st.bag, st.queue = {}, {}
    st.hold, st.hold_used = 0, false
    st.from = st.start
    st.score, st.lines, st.level, st.run, st.last_big = 0, 0, st.from, 0, false
    st.clearing = false
    st.das_dir, st.das_t = 0, 0
    fact.danger = false
    fact.newbest = false
    for i = 0, 3 do fact["cr." .. i] = -1 end
    -- $VETRIS_TEST, to see the rare moments without playing up to them: 1 is a well one long piece away from four rows (and that piece first),
    -- 2 a well filled almost to the top
    if st.test == 1 then
        for r = ROWS - 3, ROWS do for c = 1, COLS - 1 do st.board[r][c] = 1 + (r + c) % 7 end end
        st.queue = { 1 }
    elseif st.test == 2 then
        for r = 4, ROWS do for c = 1, COLS do st.board[r][c] = ((c + r) % 5 == 0) and 0 or (1 + (r * 3 + c) % 7) end end
    end
    show_board()
    set_state(PLAY)
    show_stats()
    snd.start()
    next_piece()
end

local function pause()
    if st.state == PLAY then set_state(PAUSED) end
end

local function go()
    if st.state == PAUSED then set_state(PLAY)
    elseif st.state == TITLE or st.state == OVER then new_game() end
end

on("start", go)

-- Start over, whatever was going on (a best score made so far is kept).
local function reset()
    save_best()
    new_game()
end
on("reset", reset)

-- Whether the fall speeds up with the levels. The levels are still counted, and still worth more.
local function toggle_speed()
    st.speedup = not st.speedup
    fact.speedup = st.speedup
    save()
    if st.state == PLAY then shout(st.speedup and "SPEED-UP ON" or "SPEED-UP OFF", false) end
end
on("speed_toggle", toggle_speed)

-- The level the next game starts at, chosen while none is being played.
local function step_start(d)
    if st.state ~= TITLE and st.state ~= OVER then return end
    local to = math.max(1, math.min(TOP_START, st.start + (tonumber(d) or 0)))
    if to == st.start then return end
    st.start = to
    fact.startl = to
    if st.state == TITLE then st.level = to end
    snd.move()
    show_stats()
    save()
end
on("start_step", step_start)

local function toggle_grid()
    st.grid = not st.grid
    fact.grid = st.grid
    save()
end
on("grid_toggle", toggle_grid)

on("key_down", function(name)
    local k = #name == 1 and name:lower() or name
    if k == "q" then emit("bye") return end
    if k == "m" then st.muted = not st.muted; fact.muted = st.muted; return end
    if k == "Return" or k == "KP_Enter" then go() return end
    if k == "r" then reset() return end
    if k == "f" then toggle_speed() return end
    if k == "g" then toggle_grid() return end
    if k == "p" or k == "Escape" then
        if st.state == PLAY then pause() elseif st.state == PAUSED then go() end
        return
    end
    if st.state == TITLE or st.state == OVER then
        if k == "Left" or k == "a" then step_start(-1) return end
        if k == "Right" or k == "d" then step_start(1) return end
    end
    if st.state ~= PLAY or st.clearing then
        if st.state ~= PLAY and k == "space" and st.state ~= OVER then go() end
        return
    end
    if k == "Left" or k == "a" then st.das_dir, st.das_t = -1, 0; shift(-1)
    elseif k == "Right" or k == "d" then st.das_dir, st.das_t = 1, 0; shift(1)
    elseif k == "Up" or k == "x" or k == "w" then turn(1)
    elseif k == "z" or k == "Control_L" then turn(-1)
    elseif k == "space" then drop()
    elseif k == "c" or k == "Shift_L" or k == "Shift_R" then hold()
    end
end)

on("blur", pause)

-- ── every frame: the fall, a key held, and the piece easing to where it is ──
local DAS, ARR = 0.16, 0.033          -- a key held: the wait before it repeats, and how often
local LOCK = 0.5                      -- how long a piece may lie before it settles
on("frame", function(dt)
    if st.pop_t < 1.4 then
        st.pop_t = st.pop_t + dt
        fact.popt = st.pop_t
    end
    if st.state ~= PLAY or st.clearing or st.kind == 0 then return end

    -- left or right held
    local l, r = held("Left") or held("a"), held("Right") or held("d")
    local dir = (l and not r) and -1 or (r and not l) and 1 or 0
    if dir == 0 or dir ~= st.das_dir then
        st.das_dir, st.das_t = dir, 0
    else
        st.das_t = st.das_t + dt
        while st.das_t >= DAS + ARR do
            st.das_t = st.das_t - ARR
            if not shift(dir) then break end
        end
    end

    -- the fall: its own pace, or twenty times it (never slower than 30 rows a second) with Down held
    local per = fall_time()
    local soft = held("Down") or held("s")
    if soft then per = math.min(per / 20, 1 / 30) end
    st.fall = st.fall + dt
    local fell = false
    while st.fall >= per and fits(st.cells, st.x, st.y + 1) do
        st.fall = st.fall - per
        st.y = st.y + 1
        fell = true
        if soft then st.score = st.score + 1 end
    end
    if fell then
        st.resting = 0
        fact.gy = landing()
        if soft then show_stats() end
    end
    if not fits(st.cells, st.x, st.y + 1) then
        st.fall = 0
        st.resting = st.resting + dt
        if st.resting >= LOCK then
            st.vx, st.vy = st.x, st.y
            fact.vx, fact.vy = st.vx, st.vy
            settle(false)
            return
        end
    end

    -- drawn a little behind where it is, catching up
    local kx, ky = 1 - math.exp(-dt * 34), 1 - math.exp(-dt * 26)
    st.vx = st.vx + (st.x - st.vx) * kx
    st.vy = st.vy + (st.y - st.vy) * ky
    if math.abs(st.x - st.vx) < 0.004 then st.vx = st.x end
    if math.abs(st.y - st.vy) < 0.004 then st.vy = st.y end
    fact.vx, fact.vy = st.vx, st.vy
end)

-- ── the theme, asked of Vitreus ──
local GLASS = { gop = "glass_op", gclear = "glass_clear", gmilk = "glass_milk", gsmoke = "glass_smoke", grim = "glass_rim" }
local function ask_theme()
    if not st.look_fixed then
        run("pleamar", { "--say", "vitreus", "get look_v" }, function(out, code)
            local v = code == 0 and out and tonumber(out:match("%-?%d+"))
            if v and v >= 0 then st.look = LOOKS[v] or 0; fact.look = st.look end
        end)
    end
    run("pleamar", { "--say", "vitreus", "get glass_obs" }, function(out, code)
        if code == 0 and out then fact.obs = out:match("true") ~= nil end
    end)
    for mine, theirs in pairs(GLASS) do
        run("pleamar", { "--say", "vitreus", "get " .. theirs }, function(out, code)
            local v = code == 0 and out and tonumber(out:match("%-?[%d%.]+"))
            if v then fact[mine] = v end
        end)
    end
end
on("focus", ask_theme)

-- ── starting ──
math.randomseed(os.time())
do
    local ok, saved = pcall(sys.ask, "files.read", "vetris.json", "json")
    if ok and type(saved) == "table" and type(saved.best) == "number" and saved.best > 0 then st.bests[1] = saved.best end
    if ok and type(saved) == "table" and type(saved.bests) == "table" then
        for l = 1, TOP_START do
            local b = saved.bests[tostring(l)]
            if type(b) == "number" then st.bests[l] = math.max(b, st.bests[l] or 0) end
        end
    end
    if ok and type(saved) == "table" and type(saved.start) == "number" then st.start = math.max(1, math.min(TOP_START, math.floor(saved.start))) end
    st.level = st.start
    fact.startl = st.start
    if ok and type(saved) == "table" and saved.speedup == false then st.speedup = false end
    fact.speedup = st.speedup
    if ok and type(saved) == "table" and saved.grid == false then st.grid = false end
    fact.grid = st.grid
end
for r = 1, ROWS do
    st.board[r] = {}
    for c = 1, COLS do st.board[r][c] = 0 end
end
show_board()
show_stats()
run("printenv", { "VETRIS_LOOK" }, function(out, code)
    local v = tonumber(trim(out))
    if code == 0 and v then st.look_fixed = true; st.look = math.max(0, math.min(6, math.floor(v))); fact.look = st.look end
    ask_theme()
end)
run("printenv", { "VETRIS_TEST" }, function(out, code) if code == 0 then st.test = tonumber(trim(out)) end end)
