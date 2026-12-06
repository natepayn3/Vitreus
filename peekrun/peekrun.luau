-- Peek Run's logic: the game itself. The scene (peekrun.plm) draws what is said here and knows none of the rules.
--
-- Peek runs to the right through a level that is made a little ahead of her and forgotten behind her: stretches of ground of different heights,
-- pits between them, ledges in the air, critters walking their stretch (a dust bunny, a robot vacuum, a cucumber that hops) and fish. Landing on
-- a critter flattens it; touching it any other way costs a heart, and so does a pit. Three hearts, and one more for every hundred fish (six at most). The score is how far she got, plus ten a fish
-- (a golden one counts five) and fifteen a critter landed on. Now and then there is something to pick up: catnip makes her big for a
-- while (taller, and a critter then only makes her small again), a star makes her quicker and flattens every critter she touches, and (seldom) a shark makes her one, who bites what
-- is in front of her when X is pressed, or the view clicked. None of them
-- saves her from a pit.
--
-- The land changes every 750 m: meadow, ice (she slides), desert (cactuses), a lava cave (more pools of lava, two on a long stretch, wider pits
-- more often, and some crossed on two narrow ledges that stay where they are), a neon city (more ledges that slide, and robot vacuums) and a
-- wasteland (wider pits, more critters, dead cactuses), and round again.
--
-- Her own music, if there is any (see `music`, below, and peekrun/music.sh, which gets it ready): one song is the game's, and plays unless
-- the land she is in has a song of its own.
--
-- In the way, besides the critters: pools of lava, sprinklers that spout on and off, pits too wide to jump with a ledge
-- sliding across them, and cushions that throw her high. A heart lost comes back by itself, slowly.
--
-- Everything is in tiles: x to the right, y up from the foot of the view, which is 18 wide and 10 high. Peek is said by the middle of her feet.
--
-- The look and the glass are asked of Vitreus when it starts and each time its window gets the keyboard (`get look_v`, as Vetris does);
-- $PEEK_LOOK names a look instead (0 Glass, 1 Retro, 2 UwU, 3 Cyber, 4 Milk, 5 Paper, 6 Doodle), and $PEEK_DEMO=1 has the game play itself (2: with catnip and a star just ahead; 3: with the lands 70 m long; 4: standing still among the things in the way; 5: a shark and two critters just ahead; 6, 7, 8, 9, 0: starting in the ice, the desert, the cave, the city, the wasteland).

local VW = 18
local TITLE, PLAY, PAUSED, OVER = 0, 1, 2, 3
local START = 4                       -- where she stands at first
local HW, PH = 0.3, 1.25              -- half her width, and her height
local GRAV, JUMP, MAXV = 46, 15.5, 7.5
local BIG_S, STAR_S, SHARK_S = 12, 9, 15   -- how long catnip, a star and a shark last, in seconds
local REGEN_S = 24                    -- how long a heart takes to come back
local SLOTS = 8
-- Vitreus's look numbers (`look_v`) as this game's
local LOOKS = { [0] = 0, [1] = 1, [2] = 2, [3] = 3, [4] = 4, [6] = 5, [7] = 6 }
local WAVES = { [0] = "sine", "square", "triangle", "saw", "sine", "triangle", "triangle" }
-- the critters: half as wide, as tall, and how fast each walks
local KIND = { { hw = 0.38, h = 0.85, v = 1.3 }, { hw = 0.5, h = 0.5, v = 2.9 }, { hw = 0.34, h = 1.62, v = 0 } }

local st = {
    state = TITLE,
    cols = {},            -- the height of the ground at each tile (0: a pit)
    ground = {}, plats = {}, fish = {}, foes = {}, items = {}, haz = {}, next_item = 0,
    clock = 0,            -- seconds played
    zone = 750,           -- how long each land is: meadow, ice, desert, the lava cave, the neon city, the wasteland, and round again
    skip = 0,             -- lands skipped in this run
    land0 = 0,            -- the land the run starts in (a test's)
    bio = 0,
    regen = 0,            -- the next heart on its way back, 0 to 1
    gen_x = 0, gen_h = 2, last_pit = true,
    uid = 0,
    cam = 0,
    p = {},               -- Peek
    hearts = 3, max_hearts = 3, fish_n = 0, stomps = 0, far = START, best = 0,
    shown_dist = -1, shown_fish = -1,
    streak = 0, streak_t = 0,
    pop_t = 9,
    look = 0, look_fixed = false,
    muted = false,
    demo = false,
    pad_a = false, pad_x = false, pad_start = false,
}

local function trim(s) return ((s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
local function commas(n)
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function approach(v, to, by)
    if v < to then return math.min(v + by, to) end
    return math.max(v - by, to)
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
function snd.jump() tone({ freq = 330, to = 620, ms = 110, volume = 0.5, release = 60 }) end
function snd.land() tone({ wave = "triangle", freq = 140, to = 90, ms = 50, volume = 0.5, release = 40 }) end
function snd.fish(n) tone({ freq = SCALE[math.min(n, #SCALE)], ms = 70, volume = 0.7, release = 70, duty = 0.3 }) end
function snd.gold() for i, hz in ipairs({ 784, 1047, 1319, 1568 }) do tone({ freq = hz, ms = 80, delay = (i - 1) * 60, volume = 0.75, release = 80 }) end end
function snd.stomp() tone({ wave = "noise", freq = 600, to = 120, ms = 80, volume = 0.6, release = 60 }); tone({ freq = 220, to = 520, ms = 110, volume = 0.6, release = 60 }) end
function snd.hurt() tone({ wave = "saw", freq = 300, to = 110, ms = 220, volume = 0.8, release = 120 }) end
function snd.over() for i, hz in ipairs({ 392, 330, 262, 196, 131 }) do tone({ freq = hz, to = hz * 0.94, ms = 190, delay = (i - 1) * 170, volume = 0.8, release = 150 }) end end
function snd.start() for i, hz in ipairs({ 392, 523, 784 }) do tone({ freq = hz, ms = 80, delay = (i - 1) * 75, volume = 0.7, release = 70 }) end end
function snd.power() for i, hz in ipairs({ 392, 494, 587, 784, 988 }) do tone({ freq = hz, ms = 70, delay = (i - 1) * 55, volume = 0.75, release = 60 }) end end
function snd.star() for i, hz in ipairs({ 659, 784, 1047, 784, 1047, 1319 }) do tone({ freq = hz, ms = 75, delay = (i - 1) * 70, volume = 0.75, release = 60, duty = 0.3 }) end end
function snd.shrink() for i, hz in ipairs({ 587, 440, 330 }) do tone({ freq = hz, ms = 80, delay = (i - 1) * 70, volume = 0.7, release = 60 }) end end
function snd.heal() for i, hz in ipairs({ 523, 784 }) do tone({ wave = "sine", freq = hz, ms = 120, delay = (i - 1) * 110, volume = 0.6, release = 120 }) end end
function snd.boing() tone({ freq = 180, to = 720, ms = 190, volume = 0.75, release = 90 }) end
function snd.bite() tone({ wave = "noise", freq = 1400, to = 200, ms = 70, volume = 0.7, release = 50 }); tone({ wave = "square", freq = 160, to = 70, ms = 120, volume = 0.7, release = 70 }) end
function snd.boom() tone({ wave = "noise", freq = 900, to = 60, ms = 320, volume = 1, release = 260 }); tone({ wave = "saw", freq = 220, to = 40, ms = 260, volume = 0.9, release = 160 }); tone({ wave = "square", freq = 660, to = 1320, ms = 90, delay = 40, volume = 0.5, release = 80 }) end
function snd.shark() for i, hz in ipairs({ 196, 208, 196, 208, 262, 392 }) do tone({ wave = "saw", freq = hz, ms = 90, delay = (i - 1) * 85, volume = 0.7, release = 60 }) end end
function snd.mark() for i, hz in ipairs({ 659, 880 }) do tone({ freq = hz, ms = 90, delay = (i - 1) * 90, volume = 0.6, release = 80 }) end end

-- ── music: her own ──
-- Each land has a song, which comes with the game (songs/, named as the lands are). peekrun/music.sh (run by bin/vitreus-peekrun each time the game is opened) makes them ready to play (music/, beside this) and
-- lists them in music.json, in the game's own folder: { tracks = { { file, name, secs, role }, … }, volume = 0.55 }, a role being a land:
-- "meadow", "ice", "desert", "cave", "city", "wasteland". With no list after a few seconds (the game opened some other way), the songs that
-- come with it are played as they are.
--
-- What plays: the meadow's song as soon as the game is opened, and then coming into a land that has a song starts it, once: if it ends
-- before the land does, there is silence until the next land, and a land with no song leaves what is playing to finish. A pause, the end of a run and a new run in the same land leave what is playing alone (a new run starts the land's song again
-- only if it had ended). M silences it with the rest.
--
-- One song gives way to another by a fade: everything this game sounds goes quiet over a second and a half (there is no turning down one
-- sound alone), then the new song starts and comes in over as long. A song music.sh made ready comes in by itself (`fadein`), so the game's
-- other sounds are back at once; one played as it is comes in with everything else. The songs are read into memory one by one just after the game opens (`music.ready`):
-- reading one takes a moment in which the game would stand still, were it left to the moment the song is first played.
local LANDS = { [0] = "meadow", "ice", "desert", "cave", "city", "wasteland" }
local SONGS = { meadow = "Meadow", ice = "Ice", desert = "Desert", cave = "Lava Cave", city = "Neon City", wasteland = "The Barrens" }
local music = {
    n = 0, by = {}, volume = 0.55,
    cur = nil,            -- the song last started (it may have ended)
    next = nil,           -- the song to start once the one playing has faded, and whether it goes round
    fade = 1,             -- how loud everything is meanwhile, 0 to 1
    said = 1,
    round = false,        -- it goes round and round
    id = nil, since = 0,
    shown = 9,
}

local function music_label(words)
    text.song = words
    music.shown = 0
    fact.songt = 0
end

local function music_playing()
    local t = music.cur
    return music.id ~= nil and t ~= nil and (music.round or (tonumber(t.secs) or 0) <= 0 or os.time() - music.since < t.secs)
end

local function music_start(t, round)
    if music.id then pcall(sound.stop, music.id); music.id = nil end
    music.cur, music.round = t, round
    if not t or st.muted then return end
    local ok, id = pcall(sound.play, t.file, { volume = music.volume, loop = round or nil })
    if not ok then return end
    music.id, music.since = id, os.time()
    music_label(tostring(t.name or ""))
end

-- What should be playing now is, if it is not already. `again`: start it even if it is the song that was last started and has ended.
function music.sync(again)
    if st.muted then return end
    local t = music.by[st.state == TITLE and "meadow" or LANDS[st.bio]]
    if not t then return end                     -- a land with no song: what is playing goes on
    if t == music.cur and (music_playing() or not again) then music.next = nil return end
    -- over what is playing, after a fade; into silence, at once
    if music_playing() then music.next = { t, false } else music.next = nil; music_start(t, false) end
end

-- The list, read again. A song that is playing goes on.
function music.read()
    local ok, m = pcall(sys.ask, "files.read", "music.json", "json")
    if not ok or type(m) ~= "table" or type(m.tracks) ~= "table" then
        -- no list: the second time, the songs that come with the game, as they are
        music.missed = (music.missed or 0) + 1
        if music.missed == 2 and music.n == 0 then
            for role, name in pairs(SONGS) do music.by[role] = { file = "songs/" .. name .. ".ogg", name = name, secs = 0, role = role } end
            fact.tunes = true
            music.ready()
            music.sync(true)
        end
        return
    end
    if type(m.volume) == "number" then music.volume = clamp(m.volume, 0, 1) end
    if #m.tracks == music.n then return end
    music.n = #m.tracks
    local by, playing = {}, music_playing() and music.cur
    for _, t in ipairs(m.tracks) do
        if type(t) == "table" and type(t.file) == "string" and type(t.role) == "string" and t.role ~= "" and not by[t.role] then
            -- (the song playing stays the same record, so that it is known for itself)
            by[t.role] = (playing and (playing.file == t.file or playing.role == t.role)) and playing or t
        end
    end
    music.by = by
    fact.tunes = next(by) ~= nil
    music.ready()
    if not playing then music.sync(true) end
end

-- Every song that may be played, read ahead: one every half second, the meadow's (which plays first) at once.
function music.ready()
    local n = 0
    for _, role in ipairs({ "meadow", "ice", "desert", "cave", "city", "wasteland" }) do
        local t = music.by[role]
        if t and not t.read then
            t.read = true
            if n == 0 then pcall(sound.load, t.file) else after(n * 500, function() pcall(sound.load, t.file) end) end
            n = n + 1
        end
    end
end

function music.hush(on)
    if on then
        if music.id then pcall(sound.stop, music.id); music.id = nil end
        music.cur, music.next = nil, nil
    else
        music.sync(true)
    end
end

function music.tick(dt)
    if music.shown < 5 then
        music.shown = music.shown + dt
        fact.songt = music.shown
    end
    -- the fade: down while a song waits its turn, then it starts, and up again
    if music.next then
        music.fade = math.max(music.fade - dt / 1.5, 0)
        if music.fade == 0 then
            local n = music.next
            music.next = nil
            music_start(n[1], n[2])
            if n[1].fadein == true then music.fade = 1 end
        end
    elseif music.fade < 1 then
        music.fade = math.min(music.fade + dt / 1.5, 1)
    end
    if music.fade ~= music.said then music.said = music.fade; pcall(sound.volume, music.fade * music.fade) end
end

-- The land at a tile: 0 meadow, 1 ice, 2 desert, 3 the lava cave, 4 the neon city, 5 the wasteland.
-- (seven lengths go round: the wasteland, the last, is two of them)
local function biome(x) return math.min((math.floor(math.max(x - START, 0) / st.zone) + st.land0 + st.skip) % 7, 5) end

-- ── what the scene is told ──
local dirty = { ground = true, plats = true, fish = true, items = true, haz = true }
local function show_lists()
    if dirty.ground then model.ground = st.ground; dirty.ground = false end
    if dirty.plats then
        local rows = {}
        for i, l in ipairs(st.plats) do rows[i] = { id = l.id, x = l.x, y = l.y, w = l.w, k = l.k, a = l.a, b = l.b, land = biome(l.x) } end
        model.plats = rows
        dirty.plats = false
    end
    if dirty.haz then
        for _, z in ipairs(st.haz) do z.b = z.b or biome(z.x) end
        model.haz = st.haz
        dirty.haz = false
    end
    if dirty.fish then model.fish = st.fish; dirty.fish = false end
    if dirty.items then model.items = st.items; dirty.items = false end
end

local function score() return math.floor(st.far - START) + 10 * st.fish_n + 15 * st.stomps end

local function show_stats()
    local d = math.floor(st.far - START)
    if d ~= st.shown_dist then st.shown_dist = d; text.dist = tostring(d) end
    if st.fish_n ~= st.shown_fish then st.shown_fish = st.fish_n; text.fishn = tostring(st.fish_n) end
end

local FISH_HEART, MAX_HEARTS = 100, 6

local function shout(words)
    text.pop = words
    st.pop_t = 0
    fact.popt = 0
end

local function set_state(s)
    st.state = s
    fact.state = s
end

local function show_foes()
    local n = 0
    for _, e in ipairs(st.foes) do
        if n >= SLOTS then break end
        if e.x > st.cam - 1.5 and e.x < st.cam + VW + 1.5 and not e.gone then
            fact["ek." .. n] = e.k
            fact["eb." .. n] = e.land or 0
            fact["ex." .. n] = e.x
            fact["ey." .. n] = e.y
            fact["ed." .. n] = e.dir
            fact["es." .. n] = e.dead and math.min(e.dead / 0.12, 1) or 0
            n = n + 1
        end
    end
    for i = n, SLOTS - 1 do fact["ek." .. i] = 0 end
end

local function show_peek()
    local p = st.p
    fact.px, fact.py = p.x, p.y
    fact.cam = st.cam
    fact.pdir = p.dir
    local pose = 0
    if not p.on then pose = p.vy > 0 and 3 or 4
    elseif math.abs(p.vx) > 0.6 then pose = 1 + math.floor(p.step) % 2 end
    fact.pose = pose
    fact.inv = p.inv > 0
    fact.big, fact.bigt = p.big > 0, p.big / BIG_S
    fact.star, fact.start = p.star > 0, p.star / STAR_S
    fact.shark, fact.sharkt = p.shark > 0, p.shark / SHARK_S
    fact.bite = p.bite > 0
    fact.bt = math.min(p.chomp / 0.46, 1)
end

-- Half her width and her height: more of both while she is big.
local function size()
    if st.p.big > 0 then return 0.42, 1.85 end
    return HW, PH
end

-- ── the level, made as she goes ──
local function next_id() st.uid = st.uid + 1; return st.uid end
local function rnd(a, b) return math.random(a, b) end

-- The top of the ground at a tile; a pit has none. (Behind what is remembered, a wall.)
local function top(c)
    local h = st.cols[c]
    if h == nil then return c < st.gen_x and 99 or st.gen_h end
    if h == 0 then return -100 end
    return h
end

-- A fish, unless it would lie on a ledge or in the ground.
local function add_fish(x, y, g)
    for _, l in ipairs(st.plats) do
        if x > l.x - 0.6 and x < l.x + l.w + 0.6 and y > l.y - 1 and y < l.y + 0.45 then return end
    end
    for _, c in ipairs({ math.floor(x - 0.45), math.floor(x + 0.45) }) do
        if st.cols[c] and st.cols[c] > y - 0.5 then return end
    end
    st.fish[#st.fish + 1] = { id = next_id(), x = x, y = y, g = g and 1 or 0 }
    dirty.fish = true
end

-- What a bubble holds: catnip most often, a star less, a shark seldom.
local function pick_item()
    local r = math.random()
    return r < 0.5 and 1 or r < 0.84 and 2 or 3
end

local function add_ground(len, h)
    local x = st.gen_x
    -- how high the ground beside it is (0: a pit): the scene draws a side that is in the air differently
    local prev = st.ground[#st.ground]
    local beside = prev and prev.x + prev.w == x
    if beside then prev.r = h end
    st.ground[#st.ground + 1] = { id = next_id(), x = x, w = len, h = h, b = biome(x), deco = 1, l = beside and prev.h or 0, r = 0, lx = 0, lw = 0 }
    for c = x, x + len - 1 do st.cols[c] = h end
    st.gen_x, st.gen_h = x + len, h
    dirty.ground = true
    return x
end

-- One more piece: a pit and the stretch to land on, or a stretch a step up or down with something on it. It gets harder the further she is:
-- wider pits, more critters, and the quick ones among them.
local function piece()
    local t = clamp((st.gen_x - START) / 420, 0, 1)
    local h = st.gen_h
    -- the cave is the hard one: a pit (of lava) half the time and never a narrow one, a wide one nearly as often as not, shorter ground to land
    -- on, bigger steps, and lava on most of what ground there is
    local land = biome(st.gen_x)
    local cave = land == 3
    -- the city has more ledges that slide; the wasteland wider pits and more critters
    local city, waste = land == 4, land == 5
    -- (the wasteland is mostly pits, and long ones: four wide, as far as she can jump with room to spare)
    if not st.last_pit and math.random() < (cave and 0.5 or waste and 0.85 or city and 0.4 or 0.26 + 0.12 * t) then
        local w = waste and (math.random() < 0.75 and 4 or 3) or cave and rnd(3, 4) or rnd(2, t > 0.45 and 4 or 3)
        local x = st.gen_x
        -- now and then one too wide to jump, and a ledge that slides from one side to the other; in the cave, as often two narrow ledges that
        -- stay where they are, each a little higher than the last
        local wide = x > START + 45 and math.random() < (cave and 0.45 or city and 0.6 or 0.3)
        local stones = wide and cave and math.random() < 0.5
        if wide then w = stones and 7 or rnd(6, 7) end
        for c = x, x + w - 1 do st.cols[c] = 0 end
        st.gen_x = x + w
        st.last_pit = true
        if stones then
            for i = 0, 1 do
                st.plats[#st.plats + 1] = { id = next_id(), x = x + 1.6 + i * 2.7, y = h + 0.5 + i * 0.5, w = 1.2, k = 0, a = 0, b = 0 }
                add_fish(x + 2.2 + i * 2.7, h + 1.3 + i * 0.5, i == 1 and math.random() < 0.25)
            end
            dirty.plats = true
            add_ground(rnd(4, 6), clamp(h + rnd(-1, 1), 1, 4))
            return
        end
        if wide then
            local lw = cave and 1.6 or 2
            st.plats[#st.plats + 1] = { id = next_id(), x = x + 0.3, y = h, w = lw, k = 1, a = x + 0.3, b = x + w - 0.3, spd = (1.1 + 0.5 * t) * ((cave or city) and 1.3 or 1), ph = math.random() * 6 }
            dirty.plats = true
            add_ground(cave and rnd(4, 6) or rnd(4, 7), h)
            return
        end
        if city and math.random() < 0.6 then
            -- the city: a ledge hanging over the pit, a jump up from either side, fish on it
            local lw = math.min(w - 1, 2)
            local lx = x + (w - lw) / 2
            st.plats[#st.plats + 1] = { id = next_id(), x = lx, y = h + 2.1, w = lw, k = 0, a = 0, b = 0 }
            dirty.plats = true
            for i = 0, lw - 1 do add_fish(lx + 0.5 + i, h + 2.8, false) end
        elseif math.random() < 0.65 then
            for i = -1, 1 do add_fish(x + w / 2 + i * 1.4, h + 2.5 - 0.6 * math.abs(i), false) end
        end
        if waste then
            -- a long jump lands level or lower, never higher; and now and then something waits at the far end of where she lands
            local nh = clamp(h + (w == 4 and rnd(-1, 0) or rnd(0, 1)), 1, 4)
            local len = rnd(4, 7)
            local gx = add_ground(len, nh)
            if len >= 6 and math.random() < 0.4 then
                st.foes[#st.foes + 1] = { id = next_id(), k = math.random() < 0.3 and 3 or 1, x = gx + len - 1.5, y = nh, base = nh, dir = -1, lo = gx + len - 2.6, hi = gx + len - 0.7, t = math.random() * 3, land = 5 }
            end
            return
        end
        add_ground(cave and rnd(4, 6) or rnd(4, 7), clamp(h + rnd(-1, 1), 1, 4))
        return
    end
    st.last_pit = false
    local step = rnd(-1, 1)
    if (t > 0.3 and math.random() < 0.25) or (cave and math.random() < 0.4) then step = step * 2 end
    h = clamp(h + step, 1, 4)
    local len = cave and rnd(4, 7) or rnd(4, 9)
    local x = add_ground(len, h)
    if x < START + 10 then return end
    -- (the city is full of robot vacuums: one on nearly every stretch, two on a long one, each keeping to its own half)
    local foe = city and math.random() < 0.9 or math.random() < (0.34 + 0.42 * t) * (cave and 0.6 or 1) + (waste and 0.2 or 0)
    if foe then
        local r, k = math.random(), 1
        if city then k = r < 0.12 and 3 or 2
        elseif x > START + 40 and r < 0.2 + 0.12 * t then k = 3
        elseif x > START + 70 and r < 0.45 + 0.25 * t then k = 2 end
        local span = len
        if city and k == 2 and len >= 7 then
            local mid = x + len / 2
            st.foes[#st.foes + 1] = { id = next_id(), k = 2, x = mid + 1 + math.random() * (len / 2 - 2), y = h, base = h, dir = 1, lo = mid + 0.3, hi = x + len - 0.7, t = math.random() * 3, land = land }
            span = len / 2 + 0.4          -- (the first keeps to the near half)
        end
        local ex = x + 1.2 + math.random() * (span - 2.4)
        st.foes[#st.foes + 1] = { id = next_id(), k = k, x = ex, y = h, base = h, dir = -1, lo = x + 0.7, hi = x + span - 0.7, t = math.random() * 3, land = land }
    end
    local r = math.random()
    -- or something on the ground in the way: a pool of lava, a sprinkler (two on a long stretch), or a cushion with fish high over it
    if cave then
        -- the cave: a pool of lava on most stretches, two with a tile and a half between them on a long one
        if not foe and len >= 5 and math.random() < 0.8 then
            if len >= 7 then
                for i = 0, 1 do st.haz[#st.haz + 1] = { id = next_id(), k = 1, x = x + 1.2 + i * 3.1, y = h, w = 1.6 } end
                st.ground[#st.ground].lx, st.ground[#st.ground].lw = 1.2, -1.6      -- (two: see ground.wgsl)
            else
                local w = 1.6 + math.random() * 0.9
                local lx = 1.3 + math.random() * (len - 2.6 - w)
                st.haz[#st.haz + 1] = { id = next_id(), k = 1, x = x + lx, y = h, w = w }
                st.ground[#st.ground].lx, st.ground[#st.ground].lw = lx, w
            end
            st.ground[#st.ground].deco = 0
            dirty.ground, dirty.haz = true, true
        end
    elseif not foe and len >= 5 and x > START + 18 and math.random() < 0.36 + 0.2 * t then
        local k = math.random()
        if k < 0.4 and (biome(x) == 2 or waste) then
            -- the desert has a cactus where the others have lava (and the wasteland a dead one)
            st.haz[#st.haz + 1] = { id = next_id(), k = 4, x = x + rnd(2, len - 3) + 0.5, y = h, w = 0 }
        elseif k < 0.4 and land ~= 0 then
            -- (never in the meadow: it gets a sprinkler or a cushion instead)
            local w = 1.6 + math.random() * 0.9
            local lx = 1.3 + math.random() * (len - 2.6 - w)
            st.haz[#st.haz + 1] = { id = next_id(), k = 1, x = x + lx, y = h, w = w }
            -- (over the ice it is a bed of icicles standing on the ground, not a pool let into it)
            if land ~= 1 then st.ground[#st.ground].lx, st.ground[#st.ground].lw = lx, w end
            st.ground[#st.ground].deco = 0          -- nothing grows beside lava
            dirty.ground = true
        elseif k < 0.75 or x < START + 50 then
            local sx = x + rnd(2, len - 3) + 0.5
            st.haz[#st.haz + 1] = { id = next_id(), k = 2, x = sx, y = h, w = 0 }
            if len >= 8 and sx + 3 < x + len - 2 then st.haz[#st.haz + 1] = { id = next_id(), k = 2, x = sx + 3, y = h, w = 0 } end
        else
            local cx = x + rnd(2, len - 3) + 0.5
            st.haz[#st.haz + 1] = { id = next_id(), k = 3, x = cx, y = h, w = 0 }
            for i = 0, 2 do add_fish(cx, h + 3.3 + i * 1.05, i == 2 and math.random() < 0.3) end
            r = 1
        end
        dirty.haz = true
    end
    local ledge = r < (city and 0.75 or 0.32) and len >= 5
    -- the city is built upwards: most of its ledges have a second one over them, a jump higher and further on, and half of those slide
    local upper = ledge and city and h <= 3 and len >= 6 and math.random() < 0.7
    -- something to pick up, now and then: over the ground, or over the ledge if there is one
    if x > START + 30 and x > st.next_item then
        st.next_item = x + rnd(45, 80)
        st.items[#st.items + 1] = { id = next_id(), x = x + rnd(1, len - 2) + 0.5, y = h + (upper and 6.2 or ledge and 4.2 or 1.9), k = pick_item() }
        dirty.items = true
    end
    if ledge then
        local w = upper and rnd(2, 3) or rnd(2, 4)
        local lx = upper and x + 1 or x + rnd(1, len - w)
        if upper then
            local uw = 2
            local ux = math.min(lx + w + rnd(0, 1), x + len - uw)
            local uy = h + 4.2
            if math.random() < 0.5 and x + len - 0.5 - (ux - 0.5) > uw + 1.5 then
                st.plats[#st.plats + 1] = { id = next_id(), x = ux, y = uy, w = uw, k = 1, a = ux - 0.5, b = x + len - 0.5, spd = 1.2, ph = math.random() * 6 }
            else
                st.plats[#st.plats + 1] = { id = next_id(), x = ux, y = uy, w = uw, k = 0, a = 0, b = 0 }
                for i = 0, 1 do add_fish(ux + 0.5 + i, uy + 0.7, i == 1 and math.random() < 0.3) end
            end
        end
        st.plats[#st.plats + 1] = { id = next_id(), x = lx, y = h + 2.1, w = w, k = 0, a = 0, b = 0 }
        dirty.plats = true
        local gold = math.random() < 0.14
        local n = w >= 4 and 3 or 2
        local gap = (w - 1) / (n - 1)
        for i = 0, n - 1 do add_fish(lx + 0.5 + i * gap, h + 2.1 + 0.7, gold and i == n - 1) end
    elseif r < 0.7 then
        local n = math.min(rnd(2, 4), math.floor((len - 1.4) / 1.5) + 1)
        local fx = x + (len - (n - 1) * 1.5) / 2
        for i = 0, n - 1 do add_fish(fx + i * 1.5, h + 0.75, false) end
    end
end

local function extend()
    while st.gen_x < st.cam + VW + 6 do piece() end
end

-- What she has left behind is forgotten.
local function forget()
    local edge = st.cam - 3
    while st.ground[1] and st.ground[1].x + st.ground[1].w < edge do
        local g = table.remove(st.ground, 1)
        for c = g.x, g.x + g.w - 1 do st.cols[c] = nil end
        dirty.ground = true
    end
    while st.plats[1] and math.max(st.plats[1].x + st.plats[1].w, st.plats[1].b) < edge do table.remove(st.plats, 1); dirty.plats = true end
    while st.fish[1] and st.fish[1].x < edge do table.remove(st.fish, 1); dirty.fish = true end
    while st.foes[1] and st.foes[1].hi < edge do table.remove(st.foes, 1) end
    while st.items[1] and st.items[1].x < edge do table.remove(st.items, 1); dirty.items = true end
    while st.haz[1] and st.haz[1].x + st.haz[1].w < edge do table.remove(st.haz, 1); dirty.haz = true end
end

-- A world from nothing: the start of a run, or (easy mode, `from` tiles further on) the start of the land she ran out of hearts in, with what
-- she has eaten and how far she got kept.
local function new_world(from)
    local at = from or 0
    st.cols, st.ground, st.plats, st.fish, st.foes, st.items, st.haz = {}, {}, {}, {}, {}, {}, {}
    st.regen = 0
    if not from then
        st.clock, st.bio, st.skip = 0, 0, 0
        fact.bio = 0
    end
    st.next_item = at + START + rnd(30, 50)
    st.gen_x, st.gen_h, st.last_pit = at - 4, 2, true
    st.cam = at
    add_ground(START + 12 + 4, 2)
    st.p = { x = at + START, y = 2, vx = 0, vy = 0, dir = 1, on = true, coy = 0, buf = 0, rising = false, inv = 0, big = 0, star = 0, shark = 0, bite = 0, bite_cd = 0, chomp = 9, step = 0, safe_x = at + START, safe_y = 2, prev_y = 2 }
    if from then st.hearts = st.max_hearts else st.hearts, st.max_hearts, st.fish_n, st.stomps, st.far = 3, 3, 0, 0, START end
    st.streak, st.streak_t = 0, 0
    st.shown_dist, st.shown_fish = -1, -1
    dirty.ground, dirty.plats, dirty.fish, dirty.items, dirty.haz = true, true, true, true, true
    extend()
    show_lists()
    show_foes()
    show_peek()
    show_stats()
    fact.hearts = st.hearts
    fact.hmax = st.max_hearts
    fact.regen = 0
    if not from then fact.clock, fact.nite = 0, 0 end
    fact.newbest = false
end

local function save()
    pcall(sys.call, "files.write", "peekrun.json", { best = st.best, easy = st.easy })
end

-- Easy mode, out of hearts: she is back where the land she is in began (the wasteland, two lengths long: where its first began), with
-- all her hearts, and the run goes on.
local function again()
    local n = math.floor(math.max(st.p.x - START, 0) / st.zone)
    if n > 0 and biome(START + (n - 0.5) * st.zone) == biome(st.p.x) then n = n - 1 end
    new_world(n * st.zone)
    st.p.inv = 2
    st.bio = biome(st.p.x)
    fact.bio = st.bio
    shout("TRY AGAIN")
    snd.shrink()
end

local function game_over()
    set_state(OVER)
    local s = score()
    fact.newbest = s > st.best and s > 0
    text.final = commas(s) .. " points · " .. st.fish_n .. " fish · " .. math.floor(st.far - START) .. " m"
    if s > st.best and not st.demo then st.best = s; save() end
    text.best = commas(st.best)
    snd.over()
end

-- A heart lost. With none left the run is over; else she is safe for a moment.
local function lose_heart()
    st.hearts = st.hearts - 1
    st.regen = 0
    fact.hearts = st.hearts
    emit("hurt")
    snd.hurt()
    st.p.inv = 1.6
    if st.hearts <= 0 then
        if st.easy and not st.demo then again() else game_over() end
        return false
    end
    return true
end

-- Something hurt her, from `from_x`: big, she is small again and that is all; else a heart. She is thrown back from it. Not while she blinks, and
-- not with a star. False when that was the last heart.
local function hit(from_x)
    local p = st.p
    if p.inv > 0 or p.star > 0 then return true end
    if p.big > 0 or p.shark > 0 then
        -- big, or a shark: she is herself again, and that is all (big goes first)
        if p.big > 0 then p.big = 0 else p.shark = 0 end
        p.inv = 1.2
        emit("hurt")
        snd.shrink()
    elseif not lose_heart() then
        return false
    end
    p.vy, p.on = 9, false
    p.vx = (p.x < from_x) and -5.5 or 5.5
    return true
end

-- As a shark, a bite: for a moment whatever critter is just in front of her goes (see `foes`), and she lunges at it.
local function bite()
    local p = st.p
    if st.state ~= PLAY or p.shark <= 0 or p.bite_cd > 0 then return end
    p.bite, p.bite_cd, p.chomp = 0.32, 0.55, 0
    p.vx = clamp(p.vx + p.dir * 4, -11, 11)
    fact.bite = true
    emit("chomp")
    snd.bite()
end

local function new_game()
    new_world()
    set_state(PLAY)
    st.bio = biome(st.p.x)
    fact.bio = st.bio
    snd.start()
    music.sync(true)
end

local function pause() if st.state == PLAY then set_state(PAUSED) end end
local function go()
    if st.state == PAUSED then set_state(PLAY)
    elseif st.state == TITLE or st.state == OVER then new_game() end
end
on("start", go)
on("snap", function() bite() end)
on("reset", new_game)
on("easy", function()
    if st.state ~= TITLE then return end
    st.easy = not st.easy
    fact.easy = st.easy
    save()
end)

local typed = ""
on("key_down", function(name)
    local k = #name == 1 and name:lower() or name
    if k == "q" then emit("bye") return end
    if k == "m" then st.muted = not st.muted; fact.muted = st.muted; music.hush(st.muted); return end
    if k == "Return" or k == "KP_Enter" then go() return end
    if k == "r" then new_game() return end
    if k == "p" or k == "Escape" then
        if st.state == PLAY then pause() elseif st.state == PAUSED then go() end
        return
    end
    if st.state ~= PLAY then
        if k == "space" and st.state ~= OVER then go() end
        return
    end
    -- typed while playing, n y a: on to the next land. The ground already made stays as it is; what comes after is the new land's
    typed = (typed .. k):sub(-3)
    if typed == "nya" then typed = ""; local was = biome(st.p.x); repeat st.skip = st.skip + 1 until biome(st.p.x) ~= was end
    if k == "space" or k == "Up" or k == "w" or k == "z" then st.p.buf = 0.12 end
    if k == "x" or k == "f" or k == "j" then bite() end
end)

on("blur", pause)

-- ── every frame ──
-- The hands: which way, whether jump is held, from the keys and a game controller. In the demo the game's own: always right, and a jump when
-- there is a pit or a critter just ahead.
local function hands()
    local p = st.p
    if st.still then return 0, false end
    if st.demo then
        local ahead = false
        for d = 0, 2 do if top(math.floor(p.x + 0.4 + d * 0.5)) ~= p.y and top(math.floor(p.x + 0.4 + d * 0.5)) < p.y - 0.5 then ahead = true end end
        if top(math.floor(p.x + 0.8)) > p.y then ahead = true end
        for _, e in ipairs(st.foes) do
            if not e.dead and e.x > p.x and e.x - p.x < 1.9 and math.abs(e.y - p.y) < 2 then ahead = true end
        end
        for _, z in ipairs(st.haz) do
            if z.k == 1 and z.x - p.x < 0.7 and z.x + z.w > p.x then ahead = true end
            if (z.k == 2 or z.k == 4) and z.x - p.x < 1.4 and z.x > p.x then ahead = true end
        end
        if p.shark > 0 then
            for _, e in ipairs(st.foes) do
                if not e.dead and e.x > p.x and e.x - p.x < 1.7 and math.abs(e.y - p.y) < 1.5 then bite(); ahead = false end
            end
        end
        if ahead and p.on then p.buf = 0.1 end
        return 1, true
    end
    local l, r = held("Left") or held("a"), held("Right") or held("d")
    local dir = (r and 1 or 0) - (l and 1 or 0)
    local jump = held("space") or held("Up") or held("w") or held("z")
    local ok, g = pcall(pad, 1)
    if ok and g then
        if math.abs(g.lx or 0) > 0.3 then dir = g.lx > 0 and 1 or -1 end
        if g.right then dir = 1 elseif g.left then dir = -1 end
        if g.a and not st.pad_a then p.buf = 0.12 end
        st.pad_a = g.a == true
        if (g.x or g.b) and not st.pad_x then bite() end
        st.pad_x = (g.x or g.b) == true
        jump = jump or st.pad_a
    end
    return dir, jump
end

-- A fall into a pit: a heart, and back to the last ground she stood on.
local function fell()
    local p = st.p
    if not lose_heart() then return end
    p.x, p.y, p.vx, p.vy = math.max(p.safe_x, st.cam + 0.6), p.safe_y, 0, 0
    p.on = true
end

-- The ledges that slide go on, and carry her if she stands on one.
local function slide()
    local p = st.p
    for _, l in ipairs(st.plats) do
        if l.k == 1 then
            local nx = l.a + (l.b - l.a - l.w) * (0.5 - 0.5 * math.cos(st.clock * l.spd + l.ph))
            if p.ride == l and p.on then p.x = p.x + (nx - l.x) end
            l.x = nx
            dirty.plats = true
        end
    end
end

-- How high a sprinkler spouts now, 0 to 1 (the scene works out the same from `clock`).
local function spout(z)
    local ph = (st.clock + z.id * 0.37) % 3
    return clamp(ph / 0.15, 0, 1) * clamp((1.3 - ph) / 0.15, 0, 1)
end

-- What is on the ground: lava stepped in and a sprinkler's jet hurt; a cushion throws her up.
local function ground_things()
    local p = st.p
    local hw, ph = size()
    for _, z in ipairs(st.haz) do
        local on_it = p.on and math.abs(p.y - z.y) < 0.01
        if z.k == 1 then
            if on_it and p.x > z.x + 0.15 and p.x < z.x + z.w - 0.15 and not hit(p.x + p.dir) then return end
        elseif z.k == 2 then
            local lv = spout(z)
            if lv > 0.3 and math.abs(p.x - z.x) < hw + 0.2 and p.y < z.y + 3 * lv and p.y + 1 > z.y and not hit(z.x) then return end
        elseif z.k == 4 then
            if math.abs(p.x - z.x) < hw + 0.2 and p.y < z.y + 1.25 and p.y + ph > z.y and not hit(z.x) then return end
        elseif on_it and math.abs(p.x - z.x) < 0.55 + hw * 0.5 then
            p.vy, p.on, p.rising, p.coy = 21, false, false, 0
            fact.bid = z.id
            emit("boing")
            snd.boing()
        end
    end
end

local function step(dt, dir, jump)
    local p = st.p
    local HW = size()
    local MAXV = (p.star > 0 or p.big > 0) and MAXV * 1.2 or MAXV
    -- running
    -- on ice (the ground's, not a ledge's) she is slow to start and slower to stop
    local icy = p.on and not p.ride and biome(p.x) == 1
    if dir ~= 0 then
        p.vx = approach(p.vx, dir * MAXV, (icy and 15 or p.on and 55 or 34) * dt)
        p.dir = dir
    else
        p.vx = approach(p.vx, 0, (icy and 5 or p.on and 48 or 10) * dt)
    end
    -- jumping: asked a little early or a little late still counts, and letting go cuts it short
    p.buf = math.max(p.buf - dt, 0)
    p.coy = p.on and 0.09 or math.max(p.coy - dt, 0)
    if p.buf > 0 and p.coy > 0 then
        p.vy, p.on, p.coy, p.buf, p.rising = JUMP, false, 0, 0, true
        emit("jumped")
        snd.jump()
    end
    if p.rising and not jump and p.vy > 0 then p.vy = p.vy * 0.45; p.rising = false end
    if p.vy <= 0 then p.rising = false end
    p.vy = math.max(p.vy - GRAV * dt, -26)

    -- sideways, up to a wall (and the left edge of the view)
    local nx = p.x + p.vx * dt
    if nx < st.cam + 0.45 then nx = st.cam + 0.45; p.vx = math.max(p.vx, 0) end
    if p.vx > 0 then
        local c = math.floor(nx + HW)
        if top(c) > p.y + 0.02 then nx = c - HW - 0.001; p.vx = 0 end
    elseif p.vx < 0 then
        local c = math.floor(nx - HW)
        if top(c) > p.y + 0.02 then nx = c + 1 + HW + 0.001; p.vx = 0 end
    end
    p.x = nx

    -- down, onto the ground or a ledge (a ledge only from above)
    p.prev_y = p.y
    local ny = p.y + p.vy * dt
    local was_on, fell_at = p.on, p.vy
    p.on = false
    p.ride = nil
    if p.vy <= 0 then
        local floor_y = math.max(top(math.floor(p.x - HW)), top(math.floor(p.x + HW)))
        local on_ground = ny <= floor_y
        if on_ground then ny = floor_y end
        for _, l in ipairs(st.plats) do
            if p.x + HW > l.x and p.x - HW < l.x + l.w and p.y >= l.y - 0.001 and ny <= l.y then ny = l.y; on_ground = false; p.on = true; p.ride = l end
        end
        if on_ground then
            p.on = true
            local c = math.floor(p.x)
            if top(c) == ny and c + 0.5 > st.cam + 0.6 then p.safe_x, p.safe_y = c + 0.5, ny end
        end
        if p.on then
            p.vy = 0
            if not was_on and fell_at < -9 then emit("land"); snd.land() end
        end
    end
    p.y = ny
    if p.on then p.step = p.step + math.abs(p.vx) * dt * 1.5 end
    if p.y < -2.5 then fell() end
end

local function foes(dt)
    local p = st.p
    local hw, ph = size()
    for i = #st.foes, 1, -1 do
        local e = st.foes[i]
        local kd = KIND[e.k]
        if e.dead then
            e.dead = e.dead + dt
            if e.dead > 0.5 then table.remove(st.foes, i) end
        elseif e.x < st.cam + VW + 2 then
            if e.k == 3 then
                e.t = e.t + dt
                e.y = e.base + math.abs(math.sin(e.t * 2.4)) * 2.2
                e.dir = math.abs(math.cos(e.t * 2.4))
            else
                e.x = e.x + e.dir * kd.v * dt
                if e.x < e.lo then e.x, e.dir = e.lo, 1 elseif e.x > e.hi then e.x, e.dir = e.hi, -1 end
            end
            local reach = (e.x - p.x) * p.dir
            if p.bite > 0 and reach > -0.4 and reach < hw + kd.hw + 1.5 and e.y < p.y + ph + 0.3 and e.y + kd.h > p.y - 0.3 then e.caught = true end
            if e.caught then
                -- bitten: it goes as the jaws shut, wherever she is by then (till then it is in her mouth, and cannot hurt her)
                if p.chomp < 0.22 then continue end
                e.dead, e.gone = 0, true
                st.stomps = st.stomps + 1
                fact.sx, fact.sy = e.x, e.y + kd.h * 0.5
                emit("boom")
                snd.boom()
            elseif math.abs(p.x - e.x) < hw + kd.hw and p.y < e.y + kd.h and p.y + ph > e.y then
                if p.star > 0 then
                    -- with a star, a touch is enough
                    e.dead = 0
                    st.stomps = st.stomps + 1
                    fact.sx, fact.sy = e.x, e.y + 0.2
                    emit("stomp")
                    snd.stomp()
                elseif p.vy < -0.5 and p.prev_y >= e.y + kd.h * 0.45 then
                    -- landed on it: it goes flat, and she bounces (higher with jump held)
                    e.dead = 0
                    local high = st.demo or held("space") or held("Up") or held("w") or st.pad_a
                    p.vy, p.rising = high and 14 or 9.5, false
                    st.stomps = st.stomps + 1
                    fact.sx, fact.sy = e.x, e.y + 0.2
                    emit("stomp")
                    snd.stomp()
                elseif not hit(e.x) then
                    return
                end
            end
        end
    end
end

local function eat()
    local p = st.p
    local hw, ph = size()
    for i = #st.items, 1, -1 do
        local it = st.items[i]
        if math.abs(it.x - p.x) < hw + 0.5 and it.y > p.y - 0.5 and it.y < p.y + ph + 0.5 then
            table.remove(st.items, i)
            dirty.items = true
            if it.k == 1 then p.big = BIG_S; snd.power(); shout("CATNIP!")
            elseif it.k == 2 then p.star = STAR_S; snd.star(); shout("STAR!")
            else p.shark = SHARK_S; snd.shark(); shout("SHARK!  X or click to bite") end
            show_peek()
            emit("power")
        end
    end
    for i = #st.fish, 1, -1 do
        local f = st.fish[i]
        if math.abs(f.x - p.x) < hw + 0.32 and f.y > p.y - 0.3 and f.y < p.y + ph + 0.3 then
            table.remove(st.fish, i)
            dirty.fish = true
            fact.gx, fact.gy = f.x, f.y
            local had = st.fish_n
            st.streak = st.streak_t > 0 and st.streak + 1 or 1
            st.streak_t = 1.2
            if f.g == 1 then
                st.fish_n = st.fish_n + 5
                emit("gold")
                snd.gold()
                shout("GOLDEN FISH  +5")
            else
                st.fish_n = st.fish_n + 1
                snd.fish(st.streak)
            end
            -- every hundred fish is one more heart to have, and it comes full (six at most: the room over the view)
            if math.floor(st.fish_n / FISH_HEART) > math.floor(had / FISH_HEART) and st.max_hearts < MAX_HEARTS then
                st.max_hearts = st.max_hearts + 1
                st.hearts = st.hearts + 1
                fact.hmax, fact.hearts = st.max_hearts, st.hearts
                emit("healed")
                snd.star()
                shout(FISH_HEART .. " FISH  +1 HEART")
            end
            emit("got")
        end
    end
end

on("frame", function(dt)
    music.tick(dt)
    if st.pop_t < 1.4 then
        st.pop_t = st.pop_t + dt
        fact.popt = st.pop_t
    end
    -- a game controller's Start does what Enter does
    local ok, g = pcall(pad, 1)
    if ok and g then
        if g.start and not st.pad_start then if st.state == PLAY then pause() else go() end end
        st.pad_start = g.start == true
        if st.state ~= PLAY then st.pad_a = g.a == true end
    end
    if st.state ~= PLAY then return end

    local p = st.p
    local dir, jump = hands()
    -- in small steps, so a long frame does not carry her through a ledge
    local left = dt
    while left > 0 and st.state == PLAY do
        local h = math.min(left, 1 / 120)
        st.clock = st.clock + h
        slide()
        step(h, dir, jump)
        if st.state == PLAY then foes(h) end
        left = left - h
    end
    if st.state ~= PLAY then show_peek(); show_foes(); return end
    p.inv = math.max(p.inv - dt, 0)
    p.big = math.max(p.big - dt, 0)
    p.star = math.max(p.star - dt, 0)
    p.shark = math.max(p.shark - dt, 0)
    p.bite = math.max(p.bite - dt, 0)
    p.bite_cd = math.max(p.bite_cd - dt, 0)
    p.chomp = p.chomp + dt
    st.streak_t = math.max(st.streak_t - dt, 0)
    ground_things()
    if st.state ~= PLAY then show_peek(); return end
    eat()
    -- a heart lost comes back, slowly
    if st.hearts < st.max_hearts then
        st.regen = st.regen + dt / REGEN_S
        if st.regen >= 1 then
            st.regen = 0
            st.hearts = st.hearts + 1
            fact.hearts = st.hearts
            emit("healed")
            snd.heal()
        end
    end
    fact.regen = st.regen
    local land = biome(p.x)
    if land ~= st.bio then
        st.bio = land
        fact.bio = land
        shout(({ [0] = "MEADOW", "ICE", "DESERT", "LAVA CAVE", "NEON CITY", "THE BARRENS" })[land])
        snd.mark()
        music.sync(true)
    end
    fact.clock = st.clock

    -- the view follows her, and never goes back
    local want = p.x - 6
    if want > st.cam then st.cam = st.cam + (want - st.cam) * (1 - math.exp(-dt * 9)) end
    if p.x > st.far then
        local before = math.floor((st.far - START) / 100)
        st.far = p.x
        local now = math.floor((st.far - START) / 100)
        if now > before then shout(now * 100 .. " m"); snd.mark() end
        fact.nite = 0.5 - 0.5 * math.cos((st.far - START) / 240 * 2 * math.pi)
    end
    extend()
    forget()
    show_lists()
    show_foes()
    show_peek()
    show_stats()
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
on("focus", music.read)

-- ── starting ──
math.randomseed(os.time())
do
    local ok, saved = pcall(sys.ask, "files.read", "peekrun.json", "json")
    if ok and type(saved) == "table" and type(saved.best) == "number" then st.best = saved.best end
    st.easy = ok and type(saved) == "table" and saved.easy == true
    fact.easy = st.easy
    text.best = commas(st.best)
end
new_world()
-- her music: what is ready now, and (it may still be being made ready) what there is a little later
music.read()
for i = 1, 20 do after(i * 3000, music.read) end
run("printenv", { "PEEK_LOOK" }, function(out, code)
    local v = tonumber(trim(out))
    if code == 0 and v then st.look_fixed = true; st.look = clamp(math.floor(v), 0, 6); fact.look = st.look end
    ask_theme()
end)
run("printenv", { "PEEK_DEMO" }, function(out, code)
    local v = code == 0 and trim(out)
    if v == "3" then st.zone = 70 end           -- 3: the lands only 70 m long, to see all three
    if v == "6" or v == "7" or v == "8" or v == "9" then st.land0 = tonumber(v) - 5 end
    if v == "0" then st.land0 = 5 end
    if v and #v == 1 and v >= "0" and v <= "9" then
        st.demo = true
        st.muted = true                         -- a test is not to be heard
        fact.muted = true
        new_game()
        -- 5: a shark just ahead, and two critters to bite
        if v == "5" then
            st.items = { { id = next_id(), x = START + 3, y = 3.0, k = 3 } }
            st.next_item = START + 60
            dirty.items = true
            for i, ex in ipairs({ START + 7.5, START + 10.5 }) do
                st.foes[#st.foes + 1] = { id = next_id(), k = i, x = ex, y = 2, base = 2, dir = -1, lo = ex - 0.6, hi = ex + 0.6, t = 0 }
            end
        end
        -- 4: she stands still among one of each thing that is in the way, to look at them
        if v == "4" then
            st.still = true
            st.haz = { { id = 901, k = 1, x = START + 1.5, y = 2, w = 2.2 }, { id = 902, k = 2, x = START + 5.5, y = 2, w = 0 }, { id = 903, k = 3, x = START + 8, y = 2, w = 0 },
                       { id = 904, k = 4, x = START + 10.5, y = 2, w = 0 }, { id = 905, k = 2, x = START + 12.5, y = 2, w = 0 } }
            st.ground[1].lx, st.ground[1].lw, st.ground[1].deco = START + 1.5 - st.ground[1].x, 2.2, 0
            dirty.haz, dirty.ground = true, true
        end
        -- 2: catnip and a star just ahead, to see them without running up to them
        if v == "2" then
            st.items = { { id = next_id(), x = START + 6.5, y = 3.0, k = 1 }, { id = next_id(), x = START + 14.5, y = 3.0, k = 2 } }
            st.next_item = START + 60
            dirty.items = true
        end
    end
end)
